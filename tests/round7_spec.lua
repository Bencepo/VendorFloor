local wow = require("tests.helpers.wow")

-- Ben's seventh round (Dec 24, 20:19): the goal planner gave nothing to buy (almost every Waylaid
-- material had no item ID), the writ scan was slow (6 of 150 priced), writs showed "favor unknown",
-- the Full scan button was not recognisable and "Scan running" stayed after the full scan.
describe("round 7 (Dec 24)", function()
	local ns, env, db

	local function Load(extra, setup)
		local files = { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua" }
		for _, f in ipairs(extra or {}) do files[#files + 1] = f end
		ns, env = wow.Load("VendorFloor", files, function(e)
			e.VendorFloorDB = {}
			e.VendorFloorCharDB = {}
			if setup then setup(e) end
		end)
		ns.test.Init()
		db = ns.db
	end

	local function Clock()
		local timers = {}
		local c = {}
		function c.After(delay, fn) timers[#timers + 1] = { at = env.now + (delay or 0), fn = fn, n = #timers } end
		function c.run(limit)
			for _ = 1, limit or 4000 do
				if not timers[1] then return end
				table.sort(timers, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.n < b.n end)
				local t = table.remove(timers, 1)
				env.now = math.max(env.now, t.at)
				t.fn()
			end
		end
		return c
	end

	local WAYLAID = { "Lists.lua", "Tooltip.lua", "BuyKit.lua", "Shopping.lua", "History.lua", "WaylaidStatic.lua", "WaylaidData.lua", "WaylaidRoute.lua", "Waylaid.lua" }

	-- A low price as a full scan stores it (Prices.lua StoreLow), recorded now.
	local function Low(id, price)
		db.lows = db.lows or {}
		db.lows[ns.PlainKey(id)] = { price, env.time() }
	end

	describe("item IDs in the Wowhead table", function()
		local S
		before_each(function()
			Load(WAYLAID)
			S = ns.WaylaidStatic
		end)

		it("has the item ID of every writ's item and of every crate material", function()
			local n = 0
			for id, d in pairs(S.WRITS) do
				assert.is_number(d.itemID, "writ " .. id .. " " .. d.item)
				n = n + 1
			end
			assert.equal(150, n)
			local mats = 0
			for id, d in pairs(S.CRATES) do
				for _, b in ipairs(d.bundles) do
					assert.is_number(b[1], "crate " .. id)
					assert.is_string(b[3], "crate " .. id)
					mats = mats + 1
				end
			end
			assert.is_true(mats >= 60)
		end)

		it("matches the names (Classic IDs, Forever's renamed items from Wowhead)", function()
			local W = ns.Waylaid
			assert.equal(2770, W.StaticId("Copper Ore"))
			assert.equal(2589, W.StaticId("Linen Cloth"))
			assert.equal(14047, W.StaticId("Runecloth"))
			assert.equal(2775, W.StaticId("Silver Ore"))
			assert.equal(2772, W.StaticId("Iron Ore"))
			assert.equal(10050, W.StaticId("Mageweave Bag"))
			assert.equal(5996, W.StaticId("Draught of Water Breathing"))
			assert.equal(3388, W.StaticId("Lesser Troll's Blood Elixir"))
			assert.equal(246948, W.StaticId("Distilled Firewater"))
			-- the six IDs the game named in Ben's debug
			for id, name in pairs({ [4380] = "Big Bronze Bomb", [3827] = "Mana Potion", [4852] = "Flash Bomb",
				[7964] = "Solid Sharpening Stone", [10050] = "Mageweave Bag", [21340] = "Soul Pouch" }) do
				assert.equal(id, W.StaticId(name))
			end
		end)

		it("seeds every writ and crate material with its ID, and resolves names through the table", function()
			local W = ns.Waylaid
			local w = W.DB()
			local journeyman = w.crates["i:248687"]
			assert.same({ 2775, 2772 }, { journeyman.options[1].mats[1].id, journeyman.options[2].mats[1].id })
			assert.equal("Silver Ore", journeyman.options[1].mats[1].name)
			local writ = w.crates["i:264023"] -- Silver Skeleton Key, "(nil)" in Ben's debug
			assert.is_number(writ.options[1].mats[1].id)
			-- a crate read from its tooltip before (material by name only) gets the ID too
			assert.equal(2770, W.Resolve("Copper Ore"))
		end)
	end)

	describe("pricing and the goal planner", function()
		local W
		before_each(function()
			Load(WAYLAID, function(e)
				e.C_CurrencyInfo = {}
				e.C_QuestLog = { GetNumQuestLogEntries = function() return 0 end }
			end)
			W = ns.Waylaid
			W.DB().use.bags = false
		end)

		it("uses VendorFloor's price data before any live search", function()
			assert.is_true(W.NeedsLive(2775))
			Low(2775, 120)
			assert.is_false(W.NeedsLive(2775))
			assert.equal("low", W.PriceInfo(2775).src)
			-- an old low price needs a search again
			db.lows[ns.PlainKey(2775)][2] = env.time() - 2 * 86400
			assert.is_true(W.NeedsLive(2775))
			-- a full scan of the last 24 h: an item it did not see is not on sale, no search
			db.lastFull = env.time() - 3600
			assert.is_false(W.NeedsLive(2775))
			-- the look-up's cheapest price of a crate with several on sale is no whole listing
			db.lastFull = nil
			W.listings[248687] = { a = { { 500, 1 } }, at = env.time(), browse = true }
			assert.is_true(W.NeedsLive(248687))
			W.listings[248687].exact = true
			assert.is_false(W.NeedsLive(248687))
		end)

		it("a full scan feeds the Waylaid items, gear with every item key merged, kept after a reload", function()
			db.lastFull = env.time()
			ns.WaylaidFullItem(264036, { { 900, 1 } })            -- the writ itself
			ns.WaylaidFullItem(7284, { { 3000, 1 }, { 2500, 1, true } }) -- Red Whelp Gloves, own auction left out
			ns.WaylaidFullItem(7284, { { 2000, 1 } })            -- the same gloves, another item level
			assert.equal(2000, W.PriceInfo(7284).unit)
			assert.equal(2, W.PriceInfo(7284).listed)
			assert.equal("full", W.PriceInfo(7284).src)
			W.listings = {} -- a reload: the saved listing stands in
			assert.equal(2000, W.PriceInfo(7284).unit)
			assert.equal(900, W.PriceInfo(264036).unit)
		end)

		it("plans a favor goal with crates and gives a buy list from price data", function()
			Low(248687, 300)   -- Waylaid Crate: Journeyman Ore (10 favor)
			Low(2775, 50)      -- 10 Silver Ore = 500
			Low(2772, 40)      -- 20 Iron Ore = 800
			Low(264036, 100)   -- a writ: no favor, never in a favor plan
			Low(4380, 10)
			local plan = W.Plan({ kind = "favor", missing = 10, crates = true, writs = true, crateCost = true })
			assert.truthy(plan.steps[1])
			for _, s in ipairs(plan.steps) do assert.equal("crate", s.c.kind) end
			assert.truthy(plan.buy[1])
			local byId = {}
			for _, e in ipairs(plan.buy) do byId[e.id] = e end
			assert.is_true(byId[248687].crate)
			assert.equal(1, byId[248687].count)
			assert.equal(300, byId[248687].total)
			assert.equal(10, byId[2775].count)
			assert.equal(500, byId[2775].total)
			assert.equal(50, byId[2775].unit)
			assert.equal("low", byId[2775].src)
			assert.is_nil(byId[264036])
		end)

		it("plans a reputation goal with writs (crates give no reputation)", function()
			Low(264036, 100)  -- Craftsman's Writ: Big Bronze Bomb, 175 rep
			Low(4380, 500)
			Low(248687, 1)    -- a dirt cheap crate: still no reputation
			Low(2775, 1)
			local plan = W.Plan({ kind = "rep", missing = 175, crates = true, writs = true, crateCost = true })
			assert.truthy(plan.steps[1])
			for _, s in ipairs(plan.steps) do assert.equal("writ", s.c.kind) end
			local ids = {}
			for _, e in ipairs(plan.buy) do ids[e.id] = e.count end
			assert.equal(1, ids[264036])
			assert.equal(1, ids[4380])
			assert.is_nil(ids[248687])
		end)

		it("lists what has no price and still plans with the rest; an empty plan says why", function()
			Low(248687, 300)
			Low(2775, 50)
			Low(2772, 40)
			local plan = W.Plan({ kind = "favor", missing = 30, crates = true, crateCost = true })
			assert.truthy(plan.steps[1])
			assert.truthy(plan.noPrice[1]) -- the other crates have no price
			-- nothing priced at all
			db.lows = {}
			plan = W.Plan({ kind = "favor", missing = 30, crates = true, crateCost = true })
			assert.is_nil(plan.steps[1])
			assert.equal("noprice", plan.reason)
			assert.truthy(W.PlanEmptyText(plan, { kind = "favor" }):find("No price", 1, true))
			plan = W.Plan({ kind = "rep", missing = 30, writs = false, crateCost = true })
			assert.equal("off", plan.reason)
			assert.truthy(W.PlanEmptyText(plan, { kind = "rep" }):find("Writs", 1, true))
		end)

		it("the planner's click searches nothing when a full scan of the last 24 h has the prices", function()
			local clock = Clock()
			rawset(env, "C_Timer", { After = clock.After })
			local AH = env.C_AuctionHouse
			local sent = 0
			AH.IsThrottledMessageSystemReady = function() return true end
			AH.SendBrowseQuery = function() sent = sent + 1 end
			AH.SendSearchQuery = function() sent = sent + 1 end
			ns.ahOpen = true
			db.lastFull = env.time() - 600
			Low(248687, 300)
			Low(2775, 50)
			Low(2772, 40)
			local done
			assert.is_true(W.RunGoal({ kind = "favor", missing = 10, crates = true, writs = true, crateCost = true }, function(p) done = p end))
			clock.run()
			assert.equal(0, sent)
			assert.is_nil(W.fast)
			assert.truthy(done and done.steps[1])
			assert.truthy(W.status:find("priced", 1, true))
		end)

		it("searches the crates, then the materials after asking, stackable goods several at once", function()
			local clock = Clock()
			rawset(env, "C_Timer", { After = clock.After })
			local AH = env.C_AuctionHouse
			AH.IsThrottledMessageSystemReady = function() return true end
			AH.HasFullBrowseResults = function() return true end
			AH.SendBrowseQuery = function() clock.After(0.1, function() W.test.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end) end
			AH.GetBrowseResults = function() return {} end
			local inflight, most, searched = 0, 0, {}
			AH.GetItemKeyInfo = function() return { isCommodity = true } end
			AH.SendSearchQuery = function(key)
				searched[#searched + 1] = key.itemID
				inflight = inflight + 1
				most = math.max(most, inflight)
				clock.After(1, function()
					inflight = inflight - 1
					W.test.OnEvent(nil, "COMMODITY_SEARCH_RESULTS_UPDATED", key.itemID)
				end)
			end
			AH.GetNumCommoditySearchResults = function() return 1 end
			AH.GetCommoditySearchResultInfo = function() return { unitPrice = 30, quantity = 500 } end
			AH.GetNumItemSearchResults = function() return 0 end
			ns.ahOpen = true
			-- every crate but the Journeyman Ore one priced from the data
			local w = W.DB()
			for _, c in pairs(w.crates) do
				if c.kind == "crate" then
					Low(c.id, 100)
					for _, opt in ipairs(c.options) do
						for _, m in ipairs(opt.mats) do Low(m.id, 5) end
					end
				end
			end
			db.lows[ns.PlainKey(2775)], db.lows[ns.PlainKey(2772)] = nil, nil
			local offered
			W.OfferMaterials = function(_, mats) offered = mats end
			W.FastScanKind("crate")
			assert.truthy(W.Progress())
			clock.run()
			assert.is_nil(W.fast)
			-- round 12: one browse look-up for every crate, none on sale in its complete answer: no item
			-- search, each one not on sale; their materials without a recent price are offered afterwards
			local n = 0
			for _, c in pairs(w.crates) do if c.kind == "crate" and c.id then n = n + 1 end end
			assert.equal(0, #searched)
			assert.truthy(W.status:find(("0 of %d on sale (auction house queries: 1)"):format(n), 1, true))
			assert.same({ 2772, 2775 }, (function()
				local ids = {}
				for _, m in ipairs(offered) do ids[#ids + 1] = m.id end
				table.sort(ids)
				return ids
			end)())
			W.FastScanMaterials(offered)
			clock.run()
			local last = { searched[#searched - 1], searched[#searched] }
			table.sort(last)
			assert.same({ 2772, 2775 }, last)
			assert.is_true(most >= 2) -- stackable goods several at once
			assert.equal(30, W.PriceInfo(2775).unit)
		end)
	end)

	describe("writ rows", function()
		it("show reputation only, never 'favor unknown'", function()
			Load(WAYLAID, function(e)
				e.C_CurrencyInfo = {}
				e.C_QuestLog = { GetNumQuestLogEntries = function() return 0 end }
			end)
			local W = ns.Waylaid
			local rows = W.uiTest.BuildRows("writ")
			assert.truthy(rows[1])
			for _, r in ipairs(rows) do
				assert.is_nil(r.subs[1]:find("favor unknown", 1, true))
				assert.truthy(r.subs[1]:find("rep only", 1, true))
			end
		end)
	end)

	describe("ns.ScanActive (the former Scan running mark)", function()
		local T
		before_each(function()
			Load(WAYLAID, function(e)
				e.C_AuctionHouse = {
					MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
					ReplicateItems = function() end,
					GetNumReplicateItems = function() return 0 end,
					IsThrottledMessageSystemReady = function() return true end,
				}
			end)
			T = ns.test
			T.handlers.AUCTION_HOUSE_SHOW()
		end)

		it("shows while the full scan runs and goes when it is done, also with continuous mode waiting", function()
			assert.is_false(ns.ScanActive())
			db.lastFull = nil
			T.StartFull()
			assert.is_true((ns.ScanActive()))
			local full = T.Full()
			full.active, full.phase = false, nil
			ns.scan.nextAt = env.now + 5 -- continuous mode waits for its next round
			assert.is_false(ns.ScanActive())
			ns.scan.nextAt = nil
		end)

		it("shows while the Waylaid fast scan runs and goes when it finishes or the auction house closes", function()
			local W = ns.Waylaid
			W.fast = { inflight = {}, ids = {}, i = 0, done = 0 }
			assert.is_true((ns.ScanActive()))
			W.Finish("")
			assert.is_nil(W.fast)
			assert.is_false(ns.ScanActive())
			ns.scan.active = true
			assert.is_true((ns.ScanActive()))
			ns.ahOpen = false
			assert.is_false(ns.ScanActive())
			ns.scan.active = false
		end)

		it("shows the full scan's share without standing at 100 % before the end", function()
			db.lastFull = nil
			T.StartFull()
			local full = T.Full()
			full.phase, full.count, full.index = "reading", 100, 100
			local _, fr = ns.FullRoundState()
			assert.is_true(fr <= 0.8)
			full.phase, full.pendN = "loading", 40
			_, fr = ns.FullRoundState()
			assert.is_true(fr >= 0.8 and fr < 0.96)
			full.pendN = 0
			_, fr = ns.FullRoundState()
			assert.is_true(fr < 1)
			full.phase = "finishing"
			_, fr = ns.FullRoundState()
			assert.is_true(fr < 1)
		end)
	end)
end)
