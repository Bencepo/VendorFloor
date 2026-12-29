local wow = require("tests.helpers.wow")

-- 2.0.2: exact items for random suffixes (shift-click and Sell), own prices, the search in your
-- auctions and the search groups.
describe("2.0.2", function()
	local ns, env, bags, results, sent, browse, terms

	local function Key(id, level, suffix) return { itemID = id, itemLevel = level, itemSuffix = suffix, battlePetSpeciesID = 0 } end
	local function Link(id, name) return ("|cff1eff00|Hitem:%d::::::::13:1488::1:1:12920|h[%s]|h|r"):format(id, name) end
	local names = { [101] = "Huntsman's Cape of the Knight", [102] = "Huntsman's Cape of the Owl" }

	before_each(function()
		bags, results, sent, browse, terms = {}, {}, {}, {}, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua",
			"SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			rawset(e.Enum, "ItemCommodityStatus", { Unknown = 0, Item = 1, Commodity = 2 })
			e.C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end,
				GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
			}
			e.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
		end)
		ns.test.Init()
		env.items[900] = { name = "Huntsman's Cape", sell = 100, classID = 4, subclassID = 1, equipLoc = "INVTYPE_CLOAK", minLevel = 8 }
		env.items[901] = { name = "Gladius", sell = 200, classID = 2, subclassID = 7, equipLoc = "INVTYPE_WEAPON", minLevel = 7 }
		local AH = env.C_AuctionHouse
		AH.GetItemKeyFromItem = function() return Key(900, 13, 101) end
		AH.GetItemKeyInfo = function(k) return { itemName = names[k.itemSuffix] or "Huntsman's Cape", quality = 2 } end
		AH.GetNumItemSearchResults = function() return #results end
		AH.GetItemSearchResultInfo = function(_, i) return results[i] end
		AH.SendSearchQuery = function(key) sent[#sent + 1] = key end
		AH.SendBrowseQuery = function(q) terms[#terms + 1] = q.searchString end
		AH.GetBrowseResults = function() return browse end
		AH.HasFullBrowseResults = function() return true end
	end)

	local function CapeRow()
		bags[1] = { itemID = 900, stackCount = 1, hyperlink = Link(900, names[101]), iconFileID = 1 }
		return ns.SellScan()[1]
	end

	it("a suffix item's row has its own key and full name: no price of the plain item", function()
		ns.db.lowDays = { ["900:0:0:0"] = { [math.floor(os.time() / 86400)] = 5000 } }
		local row = CapeRow()
		assert.equal(names[101], row.name)
		assert.is_true(row.variant)
		assert.equal(101, row.itemKey.itemSuffix)
		assert.is_nil(ns.SellPlan(row).robust)
	end)

	it("the Sell search leaves other suffixes out and says when none is on sale", function()
		local row = CapeRow()
		ns.ahOpen = true
		assert.is_true(ns.SellSearch(row))
		results = { { buyoutAmount = 50, quantity = 1, itemKey = Key(900, 13, 102), itemLink = Link(900, names[102]) } }
		ns.sellTest.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", Key(900, 13, 101))
		assert.is_nil(ns.sell.lows[row.key].low)
		assert.truthy(ns.sideStatus.sell:find("none on sale", 1, true))
		assert.is_true(ns.SellSearch(row))
		results[2] = { buyoutAmount = 900, quantity = 1, itemKey = Key(900, 13, 101), itemLink = Link(900, names[101]) }
		ns.sellTest.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", Key(900, 13, 101))
		assert.equal(900, ns.sell.lows[row.key].low)
	end)

	it("shift-click: a suffix link searches the full name, a plain item opens by its ID", function()
		local exact, byID = {}, {}
		ns.ahOpen, ns.ui = true, { IsVisible = function() return true end }
		env.IsShiftKeyDown = function() return true end
		env.GetMouseButtonClicked = function() return "LeftButton" end
		env.GetCurrentKeyBoardFocus = function() return nil end
		env.ChatFrameUtil, env.ChatEdit_GetActiveWindow = false, false
		env.items[2589] = { name = "Linen Cloth", classID = 7 }
		ns.BuySearchExact = function(id, name, base) exact = { id, name, base } end
		ns.BuyOpenNamed = function(id, name, key) byID = { id, name, key } end
		assert.is_true(ns.ShiftSearch(Link(900, names[101])))
		assert.same({ 900, names[101], "Huntsman's Cape" }, exact)
		assert.is_true(ns.ShiftSearch(2589))
		assert.same({ 2589, "Linen Cloth" }, byID)
		local key = Key(900, 13, 101)
		assert.is_true(ns.ShiftSearch(Link(900, names[101]), key))
		assert.equal(key, byID[3])
	end)

	it("the Buy search filters to the suffix, falls back to the base name and says none on sale", function()
		ns.ahOpen = true
		ns.ShowBuyTab = function() end
		ns.RefreshWindow = function() end
		ns.BuySearchExact(900, names[101], "Huntsman's Cape")
		assert.equal(names[101], terms[#terms])
		ns.BuyTabs.Search = ns.BuyTabs.Search or {}
		local S = ns.shop
		browse = { { itemKey = Key(900, 13, 102), totalQuantity = 1, minPrice = 50 } }
		S.events.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.equal("Huntsman's Cape", terms[#terms])
		S.events.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.equal(0, #S.results)
		assert.truthy(ns.sideStatus.shop:find("none on sale", 1, true))
		ns.BuySearchExact(900, names[101], "Huntsman's Cape")
		browse[2] = { itemKey = Key(900, 13, 101), totalQuantity = 1, minPrice = 80 }
		S.events.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.equal(101, sent[#sent].itemSuffix)
	end)

	it("counts and clears your own prices", function()
		ns.SellSetPrice(900, 500)
		ns.SellSetPrice(901, 700)
		assert.equal(2, ns.SellOwnCount())
		ns.SellClearPrices()
		assert.equal(0, ns.SellOwnCount())
	end)

	it("finds your auctions by name and jumps between them", function()
		ns.own = { rows = { { name = "Linen Cloth" }, { name = "Feral Blade of the Monkey" }, { name = "Rusted Blade" } } }
		ns.ROWS = 12
		local F = ns.OwnFind
		F.Set("blade")
		assert.same({ 2, 3 }, F.list)
		F.Jump(1)
		assert.equal(2, F.at)
		F.Jump(1)
		assert.equal(1, F.at)
		F.Set("")
		assert.same({}, F.list)
	end)

	it("a search group prices an item at vendor price x the low quarter of the ratios", function()
		local G = ns.Groups
		local group = G.Save(nil, { name = "", text = "of the Monkey", type = "1h", min = 1, max = 10 })
		assert.is_true(G.Matches(group, 901, "Gladius of the Monkey"))
		assert.is_false(G.Matches(group, 901, "Gladius of the Owl"))
		assert.is_false(G.Matches(group, 900, "Huntsman's Cape of the Monkey"))
		local list = {}
		for i, price in ipairs({ 600, 800, 1000, 4000 }) do
			list[i] = { key = Key(901, 12, i), name = "Gladius of the Monkey", low = price }
		end
		assert.equal(4, G.Sample(group, list))
		-- ratios 3, 4, 5, 20: the low quarter is 3
		assert.equal(3, (G.Ratio(group)))
		bags[1] = { itemID = 901, stackCount = 1, hyperlink = Link(901, "Gladius of the Monkey"), iconFileID = 1 }
		local row = ns.SellScan()[1]
		row.deposit = 10
		local p = ns.SellPlan(row)
		assert.equal("group", p.rule)
		assert.equal(600, p.price)
		assert.is_false(p.hold)
		-- your own price goes above the group
		ns.SellSetPrice(ns.OwnKey(row), 999)
		assert.equal("yours", ns.SellPlan(row).rule)
		ns.SellSetPrice(ns.OwnKey(row), nil)
		-- below (vendor price + deposit) / 0.95, and nobody lists it: the "no offers" price, not the
		-- vendor
		row.deposit = 500
		p = ns.SellPlan(row)
		assert.equal("new", p.rule)
		assert.is_nil(p.vendor)
		assert.equal(800, p.price) -- vendor price x the usual ratio of your groups' samples
		assert.is_false(p.hold)
		G.Delete(group)
		assert.equal(0, #G.All())
	end)

	it("your own price belongs to one variant; an entry from before stays with the plain item", function()
		ns.db.sellPrices = { [900] = 500 }
		local row = CapeRow()
		assert.equal("900:" .. names[101], ns.OwnKey(row))
		assert.are_not.equal("yours", ns.SellPlan(row).rule)
		ns.SellSetPrice(ns.OwnKey(row), 800)
		assert.equal(800, ns.SellPlan(row).price)
		bags[1] = { itemID = 900, stackCount = 1, hyperlink = Link(900, names[102]), iconFileID = 1 }
		assert.are_not.equal("yours", ns.SellPlan(ns.SellScan()[1]).rule)
		bags[1] = { itemID = 900, stackCount = 1, hyperlink = Link(900, "Huntsman's Cape"), iconFileID = 1 }
		assert.equal(500, ns.SellPlan(ns.SellScan()[1]).price)
		assert.equal(2, ns.SellOwnCount())
	end)

	local function GroupAH()
		local H = { queries = {}, searched = {}, more = 0, full = true }
		ns.ahOpen = true
		local AH = env.C_AuctionHouse
		AH.SendBrowseQuery = function(q) H.queries[#H.queries + 1] = q end
		AH.RequestMoreBrowseResults = function() H.more = H.more + 1 end
		AH.HasFullBrowseResults = function() return H.full end
		AH.SendSearchQuery = function(key) H.searched[#H.searched + 1] = key end
		AH.GetNumCommoditySearchResults = function() return 0 end
		rawset(env.Enum, "AuctionHouseFilter", { PoorQuality = 1, CommonQuality = 2, UncommonQuality = 3 })
		return H
	end

	it("group search asks by type and level without a name, reads every page and filters here", function()
		local H, G = GroupAH(), ns.Groups
		local group = G.Save(nil, { name = "", text = "of the Monkey", type = "1h", min = 1, max = 10 })
		assert.is_true(G.Search(group))
		local q = H.queries[1]
		assert.equal("", q.searchString)
		assert.equal(0, q.minLevel)
		assert.equal(10, q.maxLevel)
		assert.same({ 1, 2, 3 }, q.filters)
		assert.same({ { classID = 2 } }, q.itemClassFilters)
		env.C_AuctionHouse.GetItemKeyInfo = function(k)
			return { itemName = k.itemSuffix == 9 and "Gladius of the Owl" or "Gladius of the Monkey" }
		end
		browse = {}
		for i, price in ipairs({ 300, 800, 1000, 4000 }) do
			browse[i] = { itemKey = Key(901, 7 + i, i), totalQuantity = 1, minPrice = price }
		end
		browse[5] = { itemKey = Key(901, 9, 9), totalQuantity = 1, minPrice = 10 }
		H.full = false
		G.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
		assert.equal(1, H.more)
		H.full = true
		G.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
		assert.equal(0, #H.searched)
		-- ratios 1.5, 4, 5, 20: the low quarter 1.5, group price 300; nothing below it
		assert.equal(1.5, (G.Ratio(group)))
		assert.equal(0, #G.found[group])
		-- with a ratio of 5 (group price 1000): 300 and 800 are candidates, 800 short of the minimum profit
		local list = {}
		for i, b in ipairs(browse) do list[i] = { key = b.itemKey, name = i == 5 and "Gladius of the Owl" or "Gladius of the Monkey", low = b.minPrice } end
		local all = G.Candidates(group, list, 5)
		assert.equal(2, #all)
		assert.equal(950, all[1].price) -- one cheaper than the group value: 5 % less
		assert.equal(597, all[1].profit) -- after the cut and the deposit
		group.minProfit = 200
		local kept = 0
		for _, c in ipairs(G.Candidates(group, list, 5)) do if G.Passes(c) then kept = kept + 1 end end
		assert.equal(1, kept)
	end)

	it("group search opens gear whose variants the item list does not name", function()
		local H, G = GroupAH(), ns.Groups
		local group = G.Save(nil, { name = "", text = "of the Monkey", type = "1h", min = 0, max = 0 })
		env.C_AuctionHouse.GetItemKeyInfo = function() return { itemName = "Gladius" } end
		browse = { { itemKey = Key(901, 12, 0), totalQuantity = 5, minPrice = 100 } }
		G.Search(group)
		G.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
		assert.equal(1, #H.searched)
		results = {}
		for i, price in ipairs({ 100, 800, 900 }) do
			results[i] = { buyoutAmount = price, quantity = 1, itemLink = Link(901, "Gladius of the Monkey") }
		end
		results[4] = { buyoutAmount = 5, quantity = 1, itemLink = Link(901, "Gladius of the Owl") }
		results[5] = { buyoutAmount = 1000, quantity = 2, itemLink = Link(901, "Gladius of the Monkey") }
		G.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", Key(901, 12, 0))
		local _, n = G.Ratio(group)
		assert.equal(1, n)
	end)

	-- Ben, Dec 27: the weapon groups never found anything: the list tells the suffix of armour only, and
	-- the items were opened only when no row of the whole run had one
	it("opens weapons although the armour of the same run tells its suffixes; plain ones only once", function()
		local H, G = GroupAH(), ns.Groups
		env.items[902] = { name = "Vest", sell = 200, classID = 4, subclassID = 2, equipLoc = "INVTYPE_CHEST", minLevel = 8, ilvl = 8 }
		env.items[903] = { name = "Old Blade", sell = 200, classID = 2, subclassID = 7, equipLoc = "INVTYPE_WEAPON", minLevel = 8, ilvl = 8 }
		local w = G.Save(nil, { name = "W", text = "of the Monkey", type = "1h", min = 0, max = 0 })
		local v = G.Save(nil, { name = "V", text = "of the Monkey", type = "a:2", min = 0, max = 0 })
		env.C_AuctionHouse.GetItemKeyInfo = function(k)
			return { itemName = k.itemID == 902 and "Vest of the Monkey" or env.items[k.itemID].name }
		end
		browse = { { itemKey = Key(902, 12, 5), totalQuantity = 1, minPrice = 100 }, { itemKey = Key(902, 12, 0), totalQuantity = 1, minPrice = 90 },
			{ itemKey = Key(901, 12, 0), totalQuantity = 5, minPrice = 100 }, { itemKey = Key(903, 12, 0), totalQuantity = 1, minPrice = 150 } }
		local function Run()
			H.searched, G.cache, G.items, G.miss = {}, {}, {}, {}
			G.Search({ w, v })
			assert.equal(2, #G.run.queries) -- weapons and armour apart
			G.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
			G.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
			for _ = 1, 3 do
				local key = G.run and G.run.drilling
				if not key then break end
				results = key.itemID == 901 and { { buyoutAmount = 300, quantity = 1, itemLink = Link(901, "Gladius of the Monkey") } }
					or { { buyoutAmount = 150, quantity = 1, itemLink = Link(903, "Old Blade") } }
				G.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", key)
			end
			assert.is_nil(G.run)
		end
		Run()
		assert.equal(2, #H.searched) -- the two weapons, not the vest without a suffix
		assert.equal(1, select(2, G.Ratio(w)))
		assert.is_number(ns.db.plainGear[903])
		assert.is_nil(ns.db.plainGear[901])
		Run()
		assert.equal(1, #H.searched)
	end)

	it("a candidate is bought with one click from its own auctions, not above the group price", function()
		local H, G = GroupAH(), ns.Groups
		local bid = {}
		env.C_AuctionHouse.PlaceBid = function(id, cost) bid[#bid + 1] = { id, cost } end
		env.GetMoney = function() return 100000 end
		local c = { key = Key(901, 12, 5), id = 901, name = "Gladius of the Monkey", unit = 100, qty = 1, price = 600, profit = 470 }
		G.Select(c)
		assert.equal(1, #H.searched)
		assert.is_false(select(2, G.ButtonState()))
		results = { { auctionID = 4, buyoutAmount = 100, quantity = 1, itemLink = Link(901, c.name) },
			{ auctionID = 5, buyoutAmount = 700, quantity = 1, itemLink = Link(901, c.name) } }
		ns.shop.events.ITEM_SEARCH_RESULTS_UPDATED(Key(901, 12, 5))
		G.Buy()
		assert.same({ { 4, 100 } }, bid)
		assert.is_false(select(2, G.ButtonState())) -- only the one at 700 is left
		G.Buy()
		assert.equal(1, #bid)
	end)

	it("exports and imports a group as text; anything else is refused", function()
		local G = ns.Groups
		local group = G.Save(nil, { name = "Monkey; 100% = good", text = "of the Monkey", type = "w:7", min = 5, max = 15, minProfit = 500 })
		local text = G.Export(group)
		assert.equal("VFG1:", text:sub(1, 5))
		local v = G.Parse("  " .. text .. " ")
		assert.same({ name = "Monkey; 100% = good", text = "of the Monkey", type = "w:7", min = 5, max = 15, minProfit = 500, useful = true }, v)
		assert.is_not_nil(G.Import(text))
		assert.equal(2, #G.All())
		for _, bad in ipairs({ "", "VFG1:", "VFG2:type=1h", "VFG1:type=xyz", "VFG1:type=1h;min=200", "VFG1:type=1h;min=9;max=2",
			"VFG1:type=1h;evil=1", "VFG1:type=1h;type=2h", "VFG1:type=1h;name=a%7Cr", "VFG1:type=1h;text=%zz",
			"VFG1:type=1h;profit=-5", "os.exit()" }) do
			assert.is_nil((G.Parse(bad)), bad)
		end
	end)
end)
