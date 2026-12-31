local wow = require("tests.helpers.wow")

-- Ben's ninth round (Dec 24): values that looked wrong on the writs page and in the summary bar,
-- writ routes, the money back from turn-ins (Wowhead's Coin Pouch reports), the buy list layout.
describe("round 9 (Dec 24)", function()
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

	local WAYLAID = { "Lists.lua", "Tooltip.lua", "BuyKit.lua", "Shopping.lua", "History.lua", "WaylaidStatic.lua", "WaylaidData.lua", "WaylaidRoute.lua", "Waylaid.lua" }

	local function Writ(W, key, itemID, zone, extra)
		local w = W.DB()
		local c = { key = key, quest = true, name = "Craftsman's Writ: " .. key, kind = "writ", source = "quest", rep = 175,
			options = { { mats = { { id = itemID, name = key, need = 1 } } } }, zone = zone, npc = "NPC " .. key }
		for k, v in pairs(extra or {}) do c[k] = v end
		w.crates[key] = c
		return c
	end

	describe("costs", function()
		local W
		before_each(function()
			local files = { "Craft.lua" }
			for _, f in ipairs(WAYLAID) do files[#files + 1] = f end
			Load(files, function(e) e.UnitFactionGroup = function() return "Horde" end end)
			W = ns.Waylaid
			env.items[3385] = { name = "Lesser Mana Potion", quality = 1, sell = 30, stack = 5 }
		end)

		it("never uses the price a merchant pays you", function()
			-- a merchant price at the sell price is no merchant price (a merchant never sells that cheap)
			db.vendorBuy = { [3385] = 30 }
			assert.is_nil(W.MerchantPrice(3385))
			assert.is_nil(W.PriceInfo(3385)) -- nothing else known: no price
			W.listings[3385] = { a = { { 20000, 4 } }, at = os.time(), full = true }
			local p = W.PriceInfo(3385)
			assert.equal(20000, p.unit)
			assert.equal("full", p.src)
			assert.equal(20000, (W.Cost(3385, 1)))
		end)

		it("takes the merchant's price when a merchant sells it cheaper than the auction house", function()
			db.vendorBuy = { [3385] = 120 }
			W.listings[3385] = { a = { { 20000, 4 } }, at = os.time() }
			local p = W.PriceInfo(3385)
			assert.equal(120, p.unit)
			assert.equal("vendor", p.src)
			db.vendorBuy = { [3385] = 30000 }
			assert.equal(20000, W.PriceInfo(3385).unit)
		end)

		it("counts whole crafts: one shot of a 200-shot recipe costs the whole craft", function()
			env.items[8069] = { name = "Crafted Solid Shot", quality = 1, sell = 0, stack = 200 }
			W.listings[2840] = { a = { { 800, 50 } }, at = os.time() }
			db.recipes = { [ns.CharKey()] = { Engineering = { list = { { out = 8069, qty = 200, r = { { 2840, 1 } } } } } } }
			assert.equal(800, (W.CraftCostOf(8069, 1)))
			assert.equal(800, (W.CraftCostOf(8069, 200)))
			assert.equal(1600, (W.CraftCostOf(8069, 201)))
		end)

		it("shows writs per 100 reputation and says where the cost comes from", function()
			Writ(W, "Potion", 3385, "Ashenvale")
			W.listings[3385] = { a = { { 20000, 4 } }, at = os.time(), full = true }
			local rows = W.uiTest.BuildRows("writ")
			local row
			for _, r in ipairs(rows) do if r.cells[1] == "Craftsman's Writ: Potion" then row = r end end
			assert.truthy(row)
			assert.equal(ns.Kit.Money(math.floor(20000 / 175 * 100 + 0.5)), row.cells[4])
			assert.truthy(row.subs[3]:find("full scan", 1, true))
		end)
	end)

	describe("in the mail", function()
		before_each(function()
			Load({ "Sell.lua", "Auctions.lua", "AuctionsSum.lua" }, function(e)
				e.Enum = setmetatable({ AuctionStatus = { Active = 0, Sold = 1 } }, { __index = function() return wow.stub end })
			end)
		end)

		it("counts a sale only from the sale until its mail arrives", function()
			local now = env.time()
			local x = { auctionID = 1, name = "Linen Cloth", qty = 10, amount = 20000, left = 1800 }
			assert.is_true(ns.SoldRecord(x, now))
			assert.equal(now - 1800, x.soldAt)
			assert.equal(now + 1800, ns.SoldDue(x, now))
			assert.is_nil(ns.SoldDue(x, now + 1801)) -- the mail arrived
			-- seen again on a later visit: the sale time stays, it no longer counts
			local again = { auctionID = 1, name = "Linen Cloth", qty = 10, amount = 20000 }
			assert.is_false(ns.SoldRecord(again, now + 4000))
		end)

		it("drops a sale the game says was mailed, and one found in the mailbox", function()
			local now = env.time()
			assert.is_false(ns.SoldRecord({ auctionID = 2, name = "Iron Ore", qty = 2, amount = 1000, left = 0 }, now))
			local a = { auctionID = 3, name = "Silk Cloth", qty = 20, amount = 5000, left = 3000 }
			local b = { auctionID = 4, name = "Silk Cloth", qty = 5, amount = 900, left = 3500 }
			ns.SoldRecord(a, now)
			ns.SoldRecord(b, now)
			ns.own.sold = { a, b }
			-- an old auction mail from before these sales: nothing
			assert.equal(0, ns.SoldFromMail({ { name = "Silk Cloth", count = 20, arrived = now - 86400 } }, now))
			-- the 5 sold arrived: that sale, not the other one
			assert.equal(1, ns.SoldFromMail({ { name = "Silk Cloth", count = 5, arrived = now } }, now))
			assert.is_nil(ns.SoldDue(b, now))
			assert.truthy(ns.SoldDue(a, now))
			local s = ns.OwnSums()
			assert.equal(1, s.mailN)
			assert.equal(4750, s.mail)
		end)

		it("reads each sold auction once and a stack's total only once", function()
			local AH = env.C_AuctionHouse or {}
			rawset(env, "C_AuctionHouse", AH)
			env.items[2589] = { name = "Linen Cloth", quality = 1, sell = 13, stack = 20 }
			local list = {
				{ auctionID = 7, itemKey = { itemID = 2589 }, status = 0, quantity = 20, buyoutAmount = 2000 },
			}
			rawset(AH, "GetNumOwnedAuctions", function() return #list end)
			rawset(AH, "GetOwnedAuctionInfo", function(i) return list[i] end)
			ns.ownTest.ReadNow() -- OWNED_AUCTIONS_UPDATED, read at once (the event is coalesced)
			assert.equal(100, ns.own.rows[1].unit)
			-- sold: the game gives the whole sale as buyout (2000 for 20 at 100), twice in the list
			list = {
				{ auctionID = 7, itemKey = { itemID = 2589 }, status = 1, quantity = 20, buyoutAmount = 2000, timeLeftSeconds = 3000 },
				{ auctionID = 7, itemKey = { itemID = 2589 }, status = 1, quantity = 20, buyoutAmount = 2000, timeLeftSeconds = 3000 },
			}
			ns.ownTest.ReadNow() -- OWNED_AUCTIONS_UPDATED, read at once (the event is coalesced)
			assert.equal(1, #ns.own.sold)
			assert.equal(2000, ns.own.sold[1].amount) -- was 2000 × 20
			assert.equal(1900, ns.OwnSums().mail)
			-- no reference: the amount is the whole sale
			assert.equal(2000, ns.SoldAmount(2000, 20, true, nil))
			assert.equal(2000, ns.SoldAmount(2000, 20, true, 100))
			assert.equal(2000, ns.SoldAmount(100, 20, true, 100))
			assert.equal(5000, ns.SoldAmount(5000, 1, false, nil))
		end)
	end)

	describe("writ routes", function()
		local W
		before_each(function()
			Load(WAYLAID, function(e) e.UnitFactionGroup = function() return "Horde" end end)
			W = ns.Waylaid
			W.ResetZonePos()
		end)

		it("orders the stops nearest first from the player, then shortens the path", function()
			local start = W.ZonePos("Duskwood")
			local order = W.RouteOrder({ "Arathi Highlands", "Duskwood", "Wetlands", "Stranglethorn Vale" }, start)
			assert.same({ "Duskwood", "Stranglethorn Vale", "Wetlands", "Arathi Highlands" }, order)
			-- another continent is far
			assert.is_true(W.Dist(W.ZonePos("Wetlands"), W.ZonePos("Ashenvale")) > W.Dist(W.ZonePos("Wetlands"), W.ZonePos("Stranglethorn Vale")))
			-- round 10: an NPC without a game map rectangle stands at its zone's centre
			assert.same(W.ZonePos("Wetlands"), W.NpcPos("Wetlands", 50, 37.8))
			assert.is_nil(W.NpcPos("Riverglades", 76.8, 54))
		end)

		it("clusters the turn-ins and shows the stops in route order", function()
			Writ(W, "A", 9001, "Wetlands")
			Writ(W, "B", 9002, "Arathi Highlands")
			Writ(W, "C", 9003, "Tanaris") -- a bit cheaper, but on the other continent
			Writ(W, "D", 9004, "Wetlands")
			W.listings[9001] = { a = { { 1000, 5 } }, at = os.time() }
			W.listings[9002] = { a = { { 1200, 5 } }, at = os.time() }
			W.listings[9003] = { a = { { 800, 5 } }, at = os.time() }
			W.listings[9004] = { a = { { 1500, 5 } }, at = os.time() }
			local start = W.ZonePos("Wetlands")
			local o = { kind = "rep", missing = 525, writs = true, crateCost = false, start = start }
			local plan = W.Plan(o)
			local picked = {}
			for _, s in ipairs(plan.steps) do picked[s.c.key] = true end
			assert.is_true(picked.C) -- without a route: the cheapest, wherever
			o.route = true
			plan = W.Plan(o)
			picked = {}
			for _, s in ipairs(plan.steps) do picked[s.c.key] = true end
			assert.is_nil(picked.C)
			assert.is_true(picked.A and picked.B and picked.D)
			assert.same({ "Wetlands", "Arathi Highlands" }, plan.route)
			assert.equal(1000 + 1200 + 1500, plan.total) -- the real cost, without the travel
			local rows = W.uiTest.PlanRows(plan, "rep")
			assert.truthy(rows[1].cells[1]:find("1. Wetlands", 1, true))
			local second
			for _, r in ipairs(rows) do if r.header and r ~= rows[1] then second = r end end
			assert.truthy(second.cells[1]:find("2. Arathi Highlands", 1, true))
			-- the route off: the cheapest, wherever
			o.route = false
			plan = W.Plan(o)
			picked = {}
			for _, s in ipairs(plan.steps) do picked[s.c.key] = true end
			assert.is_true(picked.C)
		end)
	end)

	describe("net cost: the money back", function()
		local W
		before_each(function()
			Load(WAYLAID, function(e) e.UnitFactionGroup = function() return "Horde" end end)
			W = ns.Waylaid
		end)

		it("counts the least a writ's rank pays until pouches of your own tell it", function()
			local c = W.DB().crates["i:264012"] -- Elixir of Wisdom, Journeyman
			assert.equal("Journeyman", c.tier)
			local cash, pouch, est, _, pouchSrc = W.Cashback(c)
			assert.is_nil(cash)
			assert.near(7000, pouch, 0.01)
			assert.is_true(est)
			assert.equal("rank", pouchSrc)
			-- one report of 5 g 8 s from before the hotfix no longer counts for a single writ
			local tiers = {}
			for _, x in pairs(W.DB().crates) do
				if x.kind == "writ" then
					local _, p = W.Cashback(x)
					tiers[x.tier] = tiers[x.tier] or p
					assert.equal(tiers[x.tier], p)
				end
			end
			assert.near(17500, tiers.Expert, 0.01)
			assert.near(42000, tiers.Artisan, 0.01)
			-- your own pouches of the rank win from the third on
			local w = W.DB()
			w.pouch.Journeyman = { 18000, 2 }
			assert.equal("rank", select(5, W.Cashback(c)))
			w.pouch.Journeyman = { 27000, 3 }
			assert.equal(11000, (W.Net(c, 20000)))
			assert.is_nil(select(2, W.Net(c, 20000)))
			-- crates: the money a turn-in pays, where Wowhead has it
			local crate = W.DB().crates["i:248682"]
			assert.equal(250, (W.Cashback(crate)))
		end)

		it("plans with the net cost when Count cashback is on", function()
			W.listings[3383] = { a = { { 20000, 5 } }, at = os.time() }
			local plan = W.Plan({ kind = "rep", missing = 175, writs = true, crateCost = false, cash = true })
			assert.truthy(plan.steps[1])
			local s = plan.steps[1]
			local _, pouch = W.Cashback(s.c)
			assert.equal("i:264012", s.c.key)
			assert.equal(20000 - pouch, s.cost)
		end)
	end)

	describe("writs above your level", function()
		it("stay out of the plan and say so", function()
			local level = 16
			Load(WAYLAID, function(e)
				e.UnitFactionGroup = function() return "Horde" end
				e.UnitLevel = function() return level end
			end)
			local W = ns.Waylaid
			local w, keep = W.DB(), {}
			for key, c in pairs(w.crates) do
				if c.kind == "writ" and c.tier == "Artisan" and not keep.done then keep[key], keep.done = c, true end
			end
			keep.done = nil
			w.crates = keep
			local _, c = next(keep)
			for _, r in ipairs(c.req or {}) do
				for _, m in ipairs(r.mats or r) do if type(m) == "table" and m.id then W.listings[m.id] = { a = { { 100, 99 } }, at = os.time() } end end
			end
			assert.equal(35, W.LevelMissing(c))
			local o = { kind = "rep", missing = 100, writs = true, crateCost = false }
			local plan = W.Plan(o)
			assert.is_nil(plan.steps[1])
			assert.equal(1, plan.tooHigh)
			assert.equal("level", plan.reason)
			assert.truthy(W.PlanEmptyText(plan, o):find("level 35", 1, true))
			level = 35
			assert.is_nil(W.LevelMissing(c))
			assert.equal(0, W.Plan(o).tooHigh)
		end)
	end)

	describe("the buy list layout", function()
		local W
		before_each(function()
			Load(WAYLAID, function(e) e.UnitFactionGroup = function() return "Horde" end end)
			W = ns.Waylaid
		end)

		it("puts each crate's materials indented under it, without a place header", function()
			local w = W.DB()
			w.crates = {}
			w.crates["i:248682"] = { key = "i:248682", id = 248682, name = "Waylaid Crate: Apprentice Herbs", kind = "crate", favor = 5,
				options = { { mats = { { id = 2447, name = "Peacebloom", need = 20 } } } } }
			W.listings[248682] = { a = { { 3000, 10 } }, at = os.time() }
			W.listings[2447] = { a = { { 10, 500 } }, at = os.time() }
			local plan = W.Plan({ kind = "favor", missing = 15, crates = true, crateCost = true })
			assert.equal(3, plan.steps[1].times)
			local rows = W.uiTest.PlanRows(plan, "favor")
			assert.is_nil(rows[1].header)
			assert.equal("Apprentice Herbs", rows[1].cells[1]) -- the short name, the full one in the tooltip
			assert.equal("Waylaid Crate: Apprentice Herbs", rows[1].tip()[1])
			assert.equal("3", rows[1].cells[2])
			assert.equal(22, rows[2].indent)
			assert.is_true(rows[2].small)
			assert.is_true(rows[2].guide)
			assert.equal("Peacebloom", rows[2].cells[1])
			assert.equal("60", rows[2].cells[2]) -- 20 for each of the 3 crates
			assert.equal("Apprentice Herbs", W.ShortName("Waylaid Crate: Apprentice Herbs"))
			assert.equal("Elixir of Wisdom", W.ShortName("Craftsman's Writ: Elixir of Wisdom"))
		end)
	end)
end)
