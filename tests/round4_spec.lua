local wow = require("tests.helpers.wow")

-- Ben's fourth round of in-game findings (Dec 24, 17:04): the DPS of "of Healing" variants, the
-- Waylaid goal planner in one click, the fast scan without crates, sorting a grouped search, every
-- reagent of a recipe, the rarity gem and the sharing pill.
describe("round 4 (Dec 24)", function()
	local ns, env, db

	local function Load(extra, setup)
		local files = { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua" }
		for _, f in ipairs(extra or {}) do files[#files + 1] = f end
		ns, env = wow.Load("VendorFloor", files, function(e)
			e.VendorFloorDB = {}
			e.VendorFloorCharDB = {}
			e.Enum = { BagIndex = { ReagentBag = 5 } }
			if setup then setup(e) end
		end)
		ns.test.Init()
		db = ns.db
	end

	-- A clock for C_Timer.After: run() fires the timers in time order, moving env.now.
	local function Clock()
		local timers = {}
		local c = {}
		function c.After(delay, fn) timers[#timers + 1] = { at = env.now + (delay or 0), fn = fn, n = #timers } end
		function c.run(limit)
			for _ = 1, limit or 2000 do
				if not timers[1] then return end
				table.sort(timers, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.n < b.n end)
				local t = table.remove(timers, 1)
				env.now = math.max(env.now, t.at)
				t.fn()
			end
		end
		return c
	end

	describe("DPS of random-suffix variants", function()
		before_each(function() Load() end)

		it("a weapon variant shows \"?\" until an auction's link is read, then the result keeps it", function()
			rawset(env, "DPS_TEMPLATE", "(%s damage per second)")
			env.items[2075] = { name = "Northern Shortsword", classID = 2, minLevel = 15 }
			rawset(env, "C_TooltipInfo", {
				GetHyperlink = function(link)
					if link:find("1061", 1, true) then
						return { lines = { { leftText = "Northern Shortsword of Healing" }, { leftText = "(5.2 damage per second)" } } }
					end
					return { lines = { { leftText = "Northern Shortsword" }, { leftText = "(9.1 damage per second)" } } }
				end,
			})
			local S = ns.shop
			local key = { itemID = 2075, itemLevel = 20, itemSuffix = 14311, battlePetSpeciesID = 0 }
			local r = { key = key, id = 2075, qty = 1, unit = 500 }
			assert.is_true(S.Facts(r))
			assert.is_nil(r.dps)
			assert.is_true(r.dpsUnknown)
			S.results = { r }
			-- its auctions: the item search answers with each auction's own link
			local AH = env.C_AuctionHouse
			AH.GetNumCommoditySearchResults = function() return 0 end
			AH.GetNumItemSearchResults = function() return 1 end
			AH.GetItemSearchResultInfo = function()
				return { auctionID = 1, buyoutAmount = 500, quantity = 1,
					itemLink = "|cff1eff00|Hitem:2075::::::1061:999:20|h[Northern Shortsword of Healing]|h|r" }
			end
			S.sel = { key = key, id = 2075, classID = 2, name = "Northern Shortsword of Healing" }
			S.ReadListings(false)
			assert.equal(5.2, S.sel.dps)
			assert.equal(5.2, r.dps)
			assert.is_nil(r.dpsUnknown)
			-- the next search (or session) shows it at once
			local again = { key = key, id = 2075, qty = 1, unit = 500 }
			S.Facts(again)
			assert.equal(5.2, again.dps)
		end)

		it("/vf debug dps prints the key, the built link, both tooltips and the cache", function()
			rawset(env, "DPS_TEMPLATE", "(%s damage per second)")
			rawset(env, "C_TooltipInfo", {
				GetHyperlink = function() return { lines = { { leftText = "Sword" }, { leftText = "(9.1 damage per second)" } } } end,
				GetItemKey = function() return { lines = { { leftText = "Sword of Healing" }, { leftText = "(9.1 damage per second)" } } } end,
			})
			local out = {}
			ns.Print = function(msg) out[#out + 1] = msg end
			local key = { itemID = 2075, itemLevel = 20, itemSuffix = 14311, battlePetSpeciesID = 0 }
			ns.shop.sel = { key = key, id = 2075, classID = 2, name = "Sword of Healing", dpsUnknown = true }
			ns.shop.listings = {}
			env.SlashCmdList.VENDORFLOOR("debug dps")
			-- round 5: the full output goes to the copy window and the saved log, the chat gets one line
			assert.equal(1, #out)
			local all = table.concat(ns.debugLast.lines, "\n")
			assert.truthy(all:find("itemSuffix=14311", 1, true))
			assert.truthy(all:find("item:2075::::::14311", 1, true))
			assert.truthy(all:find("item key tooltip DPS: 9.1", 1, true))
			assert.truthy(all:find("open its auctions", 1, true))
			assert.truthy(all:find("cached:", 1, true))
		end)
	end)

	describe("Waylaid goal planner", function()
		local W
		before_each(function()
			Load({ "Lists.lua", "Tooltip.lua", "BuyKit.lua", "Shopping.lua", "History.lua", "WaylaidData.lua", "WaylaidRoute.lua", "Waylaid.lua" }, function(e)
				e.items[14047] = { name = "Runecloth", stack = 20 }
				e.items[8170] = { name = "Rugged Leather", stack = 20 }
				e.C_CurrencyInfo = {}
				e.C_QuestLog = { GetNumQuestLogEntries = function() return 0 end }
			end)
			W = ns.Waylaid
			W.DB().names = { Runecloth = 14047, ["Rugged Leather"] = 8170 }
		end)

		it("counts the crate's own price and takes crates from the bags first", function()
			local w = W.DB()
			-- A: cheap materials, dear crate; B: dearer materials, cheap crate
			w.crates["i:1"] = { key = "i:1", id = 1, kind = "crate", name = "A", favor = 10, options = { { mats = { { id = 14047, name = "Runecloth", need = 10 } } } } }
			w.crates["i:2"] = { key = "i:2", id = 2, kind = "crate", name = "B", favor = 10, options = { { mats = { { id = 8170, name = "Rugged Leather", need = 10 } } } } }
			W.listings[14047] = { a = { { 100, 1000 } }, at = os.time() }
			W.listings[8170] = { a = { { 150, 1000 } }, at = os.time() }
			W.listings[1] = { a = { { 2000, 5 } }, at = os.time() }
			W.listings[2] = { a = { { 300, 5 } }, at = os.time() }
			-- without crate prices A looks cheaper (1000 < 1500); with them B is (1800 < 3000)
			local plain = W.Plan({ kind = "favor", missing = 10, crates = true })
			assert.equal("A", plain.steps[1].c.name)
			local plan = W.Plan({ kind = "favor", missing = 20, crates = true, crateCost = true })
			assert.equal("B", plan.steps[1].c.name)
			assert.equal(2, plan.steps[1].times)
			assert.equal(2 * (300 + 1500), plan.total)
			assert.equal(2, plan.crates[2])
			assert.equal(600, plan.steps[1].crateCost)
			-- one A in the bags: it costs only its materials now and comes first
			W.bagCounts = { [1] = 1 }
			plan = W.Plan({ kind = "favor", missing = 20, crates = true, crateCost = true, bags = true })
			assert.equal("A", plan.steps[1].c.name)
			assert.equal(1, plan.steps[1].times)
			assert.equal(1, plan.bagsUsed[1])
			assert.equal(1000 + 1800, plan.total)
			-- a crate without any price and none in the bags is left out
			W.bagCounts = {}
			W.listings[1], W.listings[2] = nil, nil
			plan = W.Plan({ kind = "favor", missing = 20, crates = true, crateCost = true })
			assert.is_nil(plan.steps[1])
			assert.equal(20, plan.short)
		end)

		it("one click: looks the crates up, reads them, prices crates and materials and plans, no second click", function()
			local clock = Clock()
			rawset(env, "C_Timer", { After = clock.After })
			env.items[90001] = { name = "Waylaid Crate: Apprentice Herbs", stack = 1 }
			env.items[90002] = { name = "Waylaid Crate: Artisan Ore", stack = 1 }
			env.items[2447] = { name = "Peacebloom", stack = 20 }
			env.items[2770] = { name = "Copper Ore", stack = 20 }
			rawset(env, "C_TooltipInfo", { GetItemByID = function(id)
				-- "20 Peacebloom": a plain line, Peacebloom not loaded yet (the lenient read takes it)
				if id == 90001 then return { lines = { { leftText = "Waylaid Crate: Apprentice Herbs" }, { leftText = "20 Peacebloom" }, { leftText = "Rewards 10 Merchant's Favor" } } } end
				if id == 90002 then return { lines = { { leftText = "Waylaid Crate: Artisan Ore" }, { leftText = "Requires 10 Copper Ore" }, { leftText = "Rewards 10 Merchant's Favor" } } } end
			end })
			local AH = env.C_AuctionHouse
			AH.IsThrottledMessageSystemReady = function() return true end
			AH.HasFullBrowseResults = function() return true end
			local names = { [90001] = "Waylaid Crate: Apprentice Herbs", [90002] = "Waylaid Crate: Artisan Ore", [2447] = "Peacebloom", [2770] = "Copper Ore" }
			AH.GetItemKeyInfo = function(key) return names[key.itemID] and { itemName = names[key.itemID] } end
			local browse, items = {}, {}
			local results = {}
			local function Fire(event, a1) clock.After(0.2, function() W.test.OnEvent(nil, event, a1) end) end
			AH.SendBrowseQuery = function(q)
				browse[#browse + 1] = q.searchString
				if q.searchString == "Waylaid" then
					results = { { itemKey = { itemID = 90001 }, minPrice = 500, totalQuantity = 3 },
						{ itemKey = { itemID = 90002 }, minPrice = 900, totalQuantity = 2 } }
				elseif q.searchString == "Peacebloom" then
					results = { { itemKey = { itemID = 2447 }, minPrice = 20, totalQuantity = 100 } }
				else
					results = {}
				end
				Fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
			end
			AH.GetBrowseResults = function() return results end
			local comm = { [2447] = { { 20, 100 } }, [2770] = { { 40, 100 } } }
			local crate = { [90001] = { { 500, 1 }, { 600, 1 }, { 700, 1 } }, [90002] = { { 900, 1 }, { 950, 1 } } }
			AH.SendSearchQuery = function(key)
				items[#items + 1] = key.itemID
				if comm[key.itemID] then Fire("COMMODITY_SEARCH_RESULTS_UPDATED", key.itemID) else Fire("ITEM_SEARCH_RESULTS_UPDATED", key) end
			end
			AH.GetNumCommoditySearchResults = function(id) return comm[id] and #comm[id] or 0 end
			AH.GetCommoditySearchResultInfo = function(id, i) local e = comm[id][i] return { unitPrice = e[1], quantity = e[2] } end
			AH.GetNumItemSearchResults = function(key) return crate[key.itemID] and #crate[key.itemID] or 0 end
			AH.GetItemSearchResultInfo = function(key, i) local e = crate[key.itemID][i] return { buyoutAmount = e[1], quantity = e[2] } end
			ns.ahOpen = true
			local w = W.DB()
			w.names["Copper Ore"] = 2770 -- the mock cannot look Copper Ore up by name; Peacebloom stays unknown
			w.goal = { kind = "favor", amount = 30 }
			w.use.bags = false
			assert.is_nil(next(w.crates))
			local done
			assert.is_true(W.RunGoal({ kind = "favor", missing = 30, crates = true, writs = false, crateCost = true }, function(p) done = p end))
			assert.truthy(W.Progress())
			clock.run()
			assert.is_nil(W.fast)
			assert.is_nil(W.Progress())
			assert.same({ "Waylaid", "Peacebloom" }, browse) -- the look-up, then Peacebloom's item ID by its name
			assert.truthy(w.crates["i:90001"])
			assert.truthy(w.crates["i:90002"])
			assert.equal(2447, w.names["Peacebloom"])
			-- crates and materials priced in one queue
			table.sort(items)
			assert.same({ 2447, 2770, 90001, 90002 }, items)
			-- per crate: Herbs 500 + 20 x 20 = 900, Ore 900 + 10 x 40 = 1300; then the next Herbs 1000, 1100
			assert.truthy(done)
			assert.equal(30, done.achieved)
			assert.equal(1, #done.steps)
			assert.equal("Waylaid Crate: Apprentice Herbs", done.steps[1].c.name)
			assert.equal(900 + 1000 + 1100, done.total)
			assert.truthy(W.status:find("Cheapest way", 1, true))
			-- a second click soon after: nothing looked up again, nothing searched again
			browse, items = {}, {}
			W.RunGoal({ kind = "favor", missing = 30, crates = true, writs = false, crateCost = true }, function(p) done = p end)
			clock.run()
			assert.same({}, browse)
			assert.same({}, items)
			assert.equal(3000, done.total)
		end)

		it("Fast scan with no crate known learns them from the auction house first", function()
			local clock = Clock()
			rawset(env, "C_Timer", { After = clock.After })
			env.items[90002] = { name = "Waylaid Crate: Artisan Ore", stack = 1 }
			env.items[2770] = { name = "Copper Ore", stack = 20 }
			W.DB().names["Copper Ore"] = 2770
			rawset(env, "C_TooltipInfo", { GetItemByID = function(id)
				if id == 90002 then return { lines = { { leftText = "Waylaid Crate: Artisan Ore" }, { leftText = "Requires 10 Copper Ore" } } } end
			end })
			local AH = env.C_AuctionHouse
			AH.IsThrottledMessageSystemReady = function() return true end
			AH.HasFullBrowseResults = function() return true end
			AH.GetItemKeyInfo = function(key) if key.itemID == 90002 then return { itemName = "Waylaid Crate: Artisan Ore" } end end
			AH.SendBrowseQuery = function() clock.After(0.2, function() W.test.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end) end
			AH.GetBrowseResults = function() return { { itemKey = { itemID = 90002 }, minPrice = 900, totalQuantity = 1 } } end
			local items = {}
			AH.SendSearchQuery = function(key)
				items[#items + 1] = key.itemID
				clock.After(0.2, function() W.test.OnEvent(nil, "COMMODITY_SEARCH_RESULTS_UPDATED", key.itemID) end)
			end
			AH.GetNumCommoditySearchResults = function(id) return id == 2770 and 1 or 0 end
			AH.GetCommoditySearchResultInfo = function() return { unitPrice = 40, quantity = 50 } end
			AH.GetNumItemSearchResults = function() return 0 end
			ns.ahOpen = true
			local offered
			W.OfferMaterials = function(_, mats) offered = mats end
			W.FastScanKind("crate")
			clock.run()
			-- round 12: the crate's price comes from the one browse look-up, no item search; its material
			-- after the player agrees
			assert.same({}, items)
			assert.truthy(W.status:find("1 of 1 on sale", 1, true))
			assert.equal(900, W.PriceInfo(90002).unit)
			assert.equal(1, #offered)
			W.FastScanMaterials(offered)
			clock.run()
			assert.same({ 2770 }, items)
			assert.truthy(W.status:find("1 of 1 scanned", 1, true))
			assert.equal(40, W.PriceInfo(2770).unit)
		end)

		it("says why when crates are on sale but their tooltips name no material", function()
			W.unread[90003] = { name = "Waylaid Crate: Odd", lines = { "Odd text" } }
			local text = W.NothingKnownText(true, false)
			assert.truthy(text:find("/vf debug waylaid", 1, true))
		end)
	end)

	describe("sorting a grouped search (shopping list, Waylaid crates)", function()
		before_each(function() Load() end)

		it("Cheapest each sorts every group by copper and stays on the tab", function()
			local S = ns.shop
			local opened = 0
			local show = ns.ShowBuyTab
			ns.ShowBuyTab = function(...) opened = opened + 1 return show(...) end
			local out = {
				{ header = "Waylaid", n = 3, terms = 1 },
				{ id = 3, name = "C", unit = 900, qty = 1, key = { itemID = 3 } },
				{ id = 1, name = "A", unit = 50, qty = 1, key = { itemID = 1 } },
				{ id = 2, name = "B", unit = 300, qty = 1, key = { itemID = 2 } },
				{ header = "Writ", n = 1, terms = 2 },
				{ id = 4, name = "D", unit = 10, qty = 1, key = { itemID = 4 } },
				{ header = "Nothing", n = 0, terms = 3 },
			}
			S.batch = { name = "Waylaid crates", terms = {}, i = 4, out = out }
			S.results = out
			S.sort = { key = "name", desc = false }
			S.SortBy("unit")
			assert.equal(0, opened)
			assert.equal(out, S.results)
			local order = {}
			for _, e in ipairs(S.results) do order[#order + 1] = e.header or e.name end
			assert.same({ "Writ", "D", "Waylaid", "A", "B", "C", "Nothing" }, order)
			S.SortBy("unit") -- again: dearest first
			order = {}
			for _, e in ipairs(S.results) do order[#order + 1] = e.header or e.name end
			assert.same({ "Waylaid", "C", "B", "A", "Writ", "D", "Nothing" }, order)
		end)
	end)

	describe("profession window search", function()
		before_each(function()
			Load({ "Craft.lua", "CraftInfo.lua" }, function(e)
				e.items[11083] = { name = "Soul Dust", stack = 20 }
				e.items[10940] = { name = "Strange Dust", stack = 20 }
				e.items[10938] = { name = "Lesser Magic Essence", stack = 20 }
				e.Enum.CraftingReagentType = { Basic = 1, Modifying = 2 }
				e.C_TradeSkillUI = { GetRecipeSchematic = function()
					return { outputItemID = nil, reagentSlotSchematics = {
						{ reagents = { { itemID = 10940 } }, quantityRequired = 3, reagentType = 1, required = true },
						{ reagents = { { itemID = 10938 } }, quantityRequired = 2, reagentType = 1, required = true },
						-- a basic slot the client marks not required: it is still a reagent of the recipe
						{ reagents = { { itemID = 11083 } }, quantityRequired = 1, reagentType = 1, required = false },
						-- a real optional reagent stays out
						{ reagents = { { itemID = 999 } }, quantityRequired = 1, reagentType = 2, required = false },
					} }
				end }
				e.C_Item.GetItemCount = function(id) return id == 11083 and 4 or 0 end
			end)
		end)

		it("searches every reagent, the ones in the bags marked \"in bags (n)\"", function()
			local r = ns.CraftInfo.Read(1)
			assert.equal(3, #r.reagents)
			local terms = ns.CraftInfo.Terms(r)
			local first = terms[1].filters.product and 2 or 1 -- round 12: the product first, when it has a name
			assert.equal(first + 2, #terms)
			assert.equal("Strange Dust", terms[first].term)
			assert.equal(3, terms[first].filters.qty)
			assert.equal("Soul Dust", terms[first + 2].term)
			assert.is_nil(terms[first + 2].filters.qty)
			assert.equal("in bags (4)", terms[first + 2].filters.note)
		end)
	end)

	describe("rarity gem", function()
		before_each(function() Load(nil, function(e) require("tests.helpers.frames").FrameMock(e) end) end)

		it("takes the game's quality colours, read every time", function()
			local calls = 0
			rawset(env.C_Item, "GetItemQualityColor", function(q)
				calls = calls + 1
				if q == 3 then return 0, 0.44, 0.87 end
				return 1, 1, 1
			end)
			local g = ns.shop.Gem(nil, 16)
			g:SetQuality(3)
			assert.same({ 0, 0.44, 0.87 }, g.rgb)
			assert.equal(3, g.q)
			assert.truthy(calls >= 1)
			rawset(env, "ITEM_QUALITY3_DESC", "Rare")
			assert.equal("|cff0070deRare or better|r", ns.shop.RarityText(4))
		end)
	end)

	describe("sharing pill", function()
		before_each(function() Load({ "Export.lua", "Community.lua", "Comm.lua" }) end)

		it("counts the players and prices received today; off when sharing is off", function()
			db.peerShare = false
			local on = ns.ShareToday()
			assert.is_false(on)
			db.peerShare = true
			ns.Comm.Received("tokA", 12)
			ns.Comm.Received("tokB", 3)
			ns.Comm.Received("tokA", 5)
			local _, players, prices = ns.ShareToday()
			assert.equal(2, players)
			assert.equal(20, prices)
			-- a new day starts empty
			db.peerToday.day = db.peerToday.day - 1
			_, players, prices = ns.ShareToday()
			assert.equal(0, players)
			assert.equal(0, prices)
		end)
	end)
end)
