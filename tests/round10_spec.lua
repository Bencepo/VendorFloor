local wow = require("tests.helpers.wow")

-- Ben's tenth round (Dec 24): VendorFloor's start page wins over Auctionator, a real Fast scan, routes
-- without the gold slider (the densest cluster within a cost band), NPC places, the empty crate a
-- Forged Delivery Receipt needs.
describe("round 10 (Dec 24)", function()
	local ns, env, db

	local function Load(extra, setup)
		local files = { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua" }
		for _, f in ipairs(extra or {}) do files[#files + 1] = f end
		ns, env = wow.Load("VendorFloor", files, function(e)
			e.VendorFloorDB = {}
			e.VendorFloorCharDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			if setup then setup(e) end
		end)
		ns.test.Init()
		db = ns.db
	end

	local WAYLAID = { "Lists.lua", "Tooltip.lua", "BuyKit.lua", "Shopping.lua", "History.lua", "WaylaidStatic.lua", "WaylaidData.lua", "WaylaidRoute.lua", "Waylaid.lua" }

	describe("the start page wins over other addons' tabs", function()
		local timers, selected, F
		before_each(function()
			Load({ "Trade.lua", "Sales.lua", "Sell.lua", "Auctions.lua" })
			timers = {}
			rawset(env, "C_Timer", { After = function(delay, fn) timers[#timers + 1] = { delay = delay, fn = fn } end })
			F = ns.StartForce
			selected = 0
			F.Select = function() selected = selected + 1 end
		end)

		-- the timers of the forcing only (the window's own Open timers need the real game)
		local function RunForce(upTo)
			for _, t in ipairs(timers) do
				if t.fn == F.Apply and t.delay <= upTo then
					env.now = t.delay
					t.fn()
				end
			end
		end

		it("selects VendorFloor's tab again after another addon selected its own", function()
			db.startTab = "sell"
			env.now = 0
			ns.test.handlers.AUCTION_HOUSE_SHOW()
			assert.equal(1, selected)
			-- Auctionator selects its tab in its own show handler: not the player's mouse
			F.OtherClicked({ IsMouseOver = function() return false end })
			assert.is_false(F.stopped)
			RunForce(0.2)
			assert.equal(3, selected) -- right away, on the next frame and 0.2 s later
			assert.equal("sell", ns.Side())
		end)

		it("never fights a click of the player, nor acts after half a second", function()
			db.startTab = "auctions"
			env.now = 0
			ns.test.handlers.AUCTION_HOUSE_SHOW()
			assert.equal(1, selected)
			F.OtherClicked({ IsMouseOver = function() return true end })
			assert.is_true(F.stopped)
			RunForce(0.2)
			assert.equal(1, selected)
			-- a late timer (1 s after the show) does nothing either
			F.stopped, F.at = false, 0
			env.now = 1
			F.Apply()
			assert.equal(1, selected)
			assert.is_true(F.stopped)
		end)

		it("only forces with Start on set or Open VendorFloor switched on", function()
			env.now = 0
			ns.test.handlers.AUCTION_HOUSE_SHOW()
			RunForce(0.2)
			assert.equal(0, selected) -- Last used and the switch off: the game decides
			db.openVF = true
			timers = {}
			ns.test.handlers.AUCTION_HOUSE_SHOW()
			RunForce(0.2)
			assert.equal(3, selected)
		end)
	end)

	describe("routes and receipts", function()
		local W
		before_each(function()
			Load(WAYLAID, function(e) e.UnitFactionGroup = function() return "Horde" end end)
			W = ns.Waylaid
			W.ResetZonePos()
			-- only our test writs
			for k in pairs(W.DB().crates) do W.DB().crates[k] = nil end
		end)

		local function Writ(key, itemID, zone, x, y)
			local c = { key = key, quest = true, name = "Craftsman's Writ: " .. key, kind = "writ", source = "quest", rep = 175,
				options = { { mats = { { id = itemID, name = key, need = 1 } } } }, zone = zone, npc = "NPC " .. key, npcX = x, npcY = y }
			W.DB().crates[key] = c
			return c
		end

		it("picks the denser cluster near you within the cost band", function()
			-- cheapest set: A (Wetlands), C (Tanaris), B (Arathi) = 3000; the band allows 3750
			Writ("A", 9001, "Wetlands")
			Writ("B", 9002, "Arathi Highlands")
			Writ("C", 9003, "Tanaris")
			Writ("D", 9004, "Wetlands")
			Writ("E", 9005, "Tanaris")
			W.listings[9001] = { a = { { 1000, 5 } }, at = os.time() }
			W.listings[9002] = { a = { { 1200, 5 } }, at = os.time() }
			W.listings[9003] = { a = { { 800, 5 } }, at = os.time() }
			W.listings[9004] = { a = { { 1500, 5 } }, at = os.time() }
			W.listings[9005] = { a = { { 5000, 5 } }, at = os.time() }
			local o = { kind = "rep", missing = 525, writs = true, crateCost = false, start = W.ZonePos("Wetlands"), route = true }
			local plan = W.Plan(o)
			local picked = {}
			for _, s in ipairs(plan.steps) do picked[s.c.key] = true end
			assert.is_true(picked.A and picked.B and picked.D)
			assert.is_nil(picked.C)
			assert.equal(3700, plan.total)
			assert.is_true(plan.total <= plan.routeBudget)
			assert.equal(3000, plan.cheapest)
			assert.same({ "Wetlands", "Arathi Highlands" }, plan.route)
			assert.truthy(plan.routeLength > 0)
			-- standing in Tanaris, Tanaris's two writs would be the nearer cluster, but they cost far more
			-- than the band allows: not taken
			o.start = W.ZonePos("Tanaris")
			plan = W.Plan(o)
			picked = {}
			for _, s in ipairs(plan.steps) do picked[s.c.key] = true end
			assert.is_nil(picked.E)
		end)

		it("takes two turn-ins in one zone over a cheaper pair in two zones, within the band", function()
			local cands = {
				{ key = "x1", zone = "Wetlands", pos = W.ZonePos("Wetlands"), cost = 100, gives = 100 },
				{ key = "x2", zone = "Wetlands", pos = W.ZonePos("Wetlands"), cost = 110, gives = 100 },
				{ key = "y1", zone = "Badlands", pos = W.ZonePos("Badlands"), cost = 90, gives = 100 },
				{ key = "z1", zone = "Silithus", pos = { "K", 0.42, 0.84 }, cost = 80, gives = 100 },
			}
			local keep, budget, cheapest = W.RouteChoose(cands, 200, W.ZonePos("Wetlands"))
			assert.equal(170, cheapest) -- z1 and y1, on two continents
			assert.equal(170 * 1.25, budget)
			assert.same({ x1 = true, x2 = true }, keep) -- 210: one stop where you stand, within the band
			-- a band too narrow for it: the next nearest pair
			W.ROUTE_BAND = 0.15
			keep = W.RouteChoose(cands, 200, W.ZonePos("Wetlands"))
			W.ROUTE_BAND = 0.25
			assert.same({ x1 = true, y1 = true }, keep)
		end)

		it("uses the turn-in NPC's place in the zone", function()
			rawset(env, "C_Map", { GetMapRectOnMap = function(map)
				if map == 1437 then return 0.5, 0.6, 0.4, 0.5 end -- Wetlands
			end })
			W.ResetZonePos()
			local p = W.NpcPos("Wetlands", 50, 37.8)
			assert.equal("E", p[1])
			assert.is_true(math.abs(p[2] - 0.55) < 1e-9)
			assert.is_true(math.abs(p[3] - 0.4378) < 1e-9)
			-- Wowhead's coordinates are in the table for the writs
			local n = 0
			for _, d in pairs(ns.WaylaidStatic.WRITS) do if d.x and d.y then n = n + 1 end end
			assert.is_true(n >= 120)
		end)

		it("counts the cheapest empty crate for each Forged Delivery Receipt", function()
			local w = W.DB()
			w.crates["i:1"] = { key = "i:1", id = 70001, name = "Waylaid Crate: Cheap", kind = "crate", options = {}, favor = 5 }
			w.crates["i:2"] = { key = "i:2", id = 70002, name = "Waylaid Crate: Dear", kind = "crate", options = {}, favor = 20 }
			W.listings[70001] = { a = { { 300, 10 } }, at = os.time() }
			W.listings[70002] = { a = { { 900, 10 } }, at = os.time() }
			local plan = W.Plan({ kind = "rep", missing = 100, writs = true, crateCost = true, haveFavor = 30 })
			assert.equal(2, plan.receipts)
			local receipt
			for _, s in ipairs(plan.steps) do if s.receipt then receipt = s end end
			assert.equal(600, receipt.cost)
			assert.equal(600, plan.total)
			assert.equal(2, plan.crates[70001])
			assert.is_nil(plan.crates[70002])
			local line
			for _, e in ipairs(plan.buy) do if e.id == 70001 then line = e end end
			assert.equal(2, line.count)
			assert.equal(600, line.total)
			assert.equal(70001, plan.empty[1].id)
			-- the rows: the receipts with their cost, the empty crate under them
			local rows = W.uiTest.PlanRows(plan, "rep")
			local hit
			for i, r in ipairs(rows) do
				if r.cells[1] == "Forged Delivery Receipts" then
					hit = i
					assert.equal(ns.Kit.Money(600), r.cells[4])
				end
			end
			assert.truthy(hit)
			assert.equal("Waylaid Crate: Cheap", rows[hit + 1].cells[1])
			assert.is_true(rows[hit + 1].guide)
		end)

		it("lists an empty crate to search when none has a price", function()
			W.DB().crates["i:1"] = { key = "i:1", id = 70001, name = "Waylaid Crate: Cheap", kind = "crate", options = {}, favor = 5 }
			local plan = W.Plan({ kind = "rep", missing = 100, writs = true, crateCost = true, haveFavor = 30 })
			assert.is_nil(plan.receipts)
			assert.equal(70001, plan.noPrice[1].id)
			assert.is_true(plan.noPrice[1].crate)
		end)
	end)

	describe("Fast scan", function()
		it("queues every item, the ones without a recent price first", function()
			Load(WAYLAID)
			local W = ns.Waylaid
			W.listings[2] = { a = { { 10, 1 } }, at = os.time() }
			local order = W.ScanOrder({ { id = 2, name = "fresh" }, { id = 3, name = "stale" }, { id = 4, name = "stale too" } })
			assert.equal(3, #order)
			assert.equal(3, order[1].id)
			assert.equal(4, order[2].id)
			assert.equal(2, order[3].id)
		end)
	end)
end)
