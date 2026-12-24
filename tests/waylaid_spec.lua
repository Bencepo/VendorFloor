local wow = require("tests.helpers.wow")

-- Waylaid tab, Shopping lists, Price history and tooltip lines (#101, #119).
describe("Buy side tabs (#119)", function()
	local ns, env, db, W

	local function Load()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Lists.lua", "Tooltip.lua",
			"BuyKit.lua", "Shopping.lua", "History.lua", "WaylaidData.lua", "WaylaidRoute.lua" },
			function(e)
				e.VendorFloorDB = {}
				e.VendorFloorCharDB = {}
				e.items[14047] = { name = "Runecloth", stack = 20 }
				e.items[8170] = { name = "Rugged Leather", stack = 20 }
			end)
		ns.test.Init()
		db = ns.db
		W = ns.Waylaid
		-- the mock cannot look items up by name: the names the game would resolve
		W.DB().names = { Runecloth = 14047, ["Rugged Leather"] = 8170 }
	end

	before_each(Load)

	it("registers the three tabs for the Buy side", function()
		assert.is_table(ns.BuyTabs["Shopping lists"])
		assert.is_table(ns.BuyTabs["Price history"])
		assert.is_function(ns.BuyTabs["Price history"].Build)
		assert.same({ "Shopping lists", "Price history" }, ns.BuyTabOrder)
	end)

	it("reads the ways to fill a crate, its favor and reputation from tooltip lines", function()
		local options, favor, rep = W.ParseLines({
			"|cffffffffRequires 40 Runecloth|r",
			"Or 20 Rugged Leather.",
			"Rewards 20 Merchant's Favor",
			"250 reputation",
			"Some flavour text.",
		})
		assert.equal(2, #options)
		assert.same({ id = 14047, name = "Runecloth", need = 40 }, options[1].mats[1])
		assert.same({ id = 8170, name = "Rugged Leather", need = 20 }, options[2].mats[1])
		assert.equal(20, favor)
		assert.equal(250, rep)
	end)

	it("reads the × sign, name-first counts and quest objective texts", function()
		assert.equal(40, (W.test.Material(W.Clean("40\195\151 Runecloth"))))
		local n, name = W.test.Material("Runecloth x40")
		assert.equal(40, n)
		assert.equal("Runecloth", name)
		n, name = W.test.Material("Runecloth: 12/40")
		assert.equal(40, n)
		assert.equal("Runecloth", name)
		-- a plain "number name" line counts only when the name is a known item
		assert.is_nil((W.ParseLines({ "3 days left" })[1]))
	end)

	it("prices a way to fill from the fast scan listing, cheapest units first", function()
		W.listings[14047] = { a = { { 50, 30 }, { 80, 100 } }, at = os.time() }
		local cost, est, short = W.Cost(14047, 40)
		assert.equal(30 * 50 + 10 * 80, cost)
		assert.is_falsy(est)
		assert.equal(0, short)
		-- 30 units already planned: the next ones cost more
		assert.equal(40 * 80, (W.Cost(14047, 40, 30)))
	end)

	it("plans the cheapest crates per favor first until the goal is met", function()
		local w = W.DB()
		w.crates["i:1"] = { key = "i:1", id = 1, kind = "crate", name = "Cheap", favor = 20, options = { { mats = { { id = 14047, name = "Runecloth", need = 10 } } } } }
		w.crates["i:2"] = { key = "i:2", id = 2, kind = "crate", name = "Dear", favor = 20, options = { { mats = { { id = 8170, name = "Rugged Leather", need = 10 } } } } }
		W.listings[14047] = { a = { { 100, 20 } }, at = os.time() }
		W.listings[8170] = { a = { { 150, 100 } }, at = os.time() }
		local plan = W.Plan({ kind = "favor", missing = 60, crates = true })
		-- two Cheap (the listing holds 20 Runecloth), then Dear: a 3rd Cheap is not listed now
		assert.equal(60, plan.achieved)
		assert.equal(2, #plan.steps)
		assert.equal("Cheap", plan.steps[1].c.name)
		assert.equal(2, plan.steps[1].times)
		assert.equal(1, plan.steps[2].times)
		assert.equal(2 * 1000 + 1500, plan.total)
		assert.equal(20, plan.mats[14047])
	end)

	it("counts Performance Bonus as its expected value and cashback when asked", function()
		local w = W.DB()
		w.talents.perf = 2
		w.crates["i:1"] = { key = "i:1", id = 1, kind = "crate", name = "Cheap", favor = 20, options = { { mats = { { id = 14047, name = "Runecloth", need = 10 } } } } }
		w.cash["i:1"] = { 300, 1 }
		W.listings[14047] = { a = { { 100, 1000 } }, at = os.time() }
		local favor = W.Gives(w.crates["i:1"])
		assert.equal(22, favor)
		local plan = W.Plan({ kind = "favor", missing = 22, crates = true, cash = true })
		assert.equal(1000 - 300, plan.total)
	end)

	it("learns cashback and reputation from a delivery turn-in", function()
		local w = W.DB()
		w.crates["q:77"] = { key = "q:77", quest = 77, kind = "crate", name = "Delivery", options = {} }
		env.UnitFactionGroup = function() return "Horde" end
		W.OnTurnIn(77, 1250)
		assert.equal(1250, W.Avg(w.cash, "q:77"))
		W.OnFactionMessage("Your Durotar Supply and Logistics reputation has increased by 75.")
		assert.equal(75, W.Avg(w.repOf, "q:77"))
	end)

	it("exports and imports a shopping list in its own format", function()
		local S = ns.Shopping
		local l = S.Save("Raid", { { term = "Runecloth", exact = true, minLevel = 10, maxLevel = 60, quality = 2, maxPrice = 6100, qty = 40, id = 14047 },
			{ term = "Major Healing Potion" } })
		local text = S.Export(l)
		assert.truthy(text:find("^VFSL1:Raid%^"))
		local name, items = S.Import(text)
		assert.equal("Raid", name)
		assert.same(l.items, items)
		assert.is_nil((S.Import("VFSL9:Later^x")))
		assert.is_nil((S.Import("something else")))
	end)

	it("keeps recent searches newest first, without doubles", function()
		ns.AddRecentSearch("Runecloth")
		ns.AddRecentSearch("Thorium Ore")
		ns.AddRecentSearch("Runecloth")
		assert.same({ "Runecloth", "Thorium Ore" }, db.recentSearches)
	end)

	it("builds the price history from the daily medians and the daily lows", function()
		local pk = ns.PlainKey(14047)
		local today = math.floor(os.time() / 86400)
		db.prices = { [pk] = { [today] = 120, [today - 1] = 110, [today - 40] = 99 } }
		db.lowDays = { [pk] = { [today] = 90 } }
		local series, days = ns.History.Series(14047)
		assert.same({ today - 1, today }, days)
		assert.equal(90, series[today].low)
		assert.equal(120, series[today].median)
	end)

	it("records the lowest price of each day", function()
		local pk = ns.PlainKey(14047)
		ns.StoreLow(pk, 200)
		ns.StoreLow(pk, 150)
		ns.StoreLow(pk, 180)
		local today = math.floor(os.time() / 86400)
		assert.equal(150, db.lowDays[pk][today])
	end)
	it("fast scan: a material known only by name is found by a name search, then priced", function()
		local timers = {}
		rawset(env, "C_Timer", { After = function(_, fn) timers[#timers + 1] = fn end })
		local AH = env.C_AuctionHouse
		AH.IsThrottledMessageSystemReady = function() return true end
		local browse, item = {}, {}
		AH.SendBrowseQuery = function(q) browse[#browse + 1] = q end
		AH.SendSearchQuery = function(key) item[#item + 1] = key end
		AH.GetBrowseResults = function() return { { itemKey = { itemID = 4304 } } } end
		AH.GetItemKeyInfo = function(key) if key.itemID == 4304 then return { itemName = "Thick Leather" } end end
		AH.GetNumCommoditySearchResults = function() return 0 end
		AH.GetNumItemSearchResults = function() return 0 end
		local w = W.DB()
		w.crates["i:9"] = { key = "i:9", id = 9, kind = "crate", name = "Leather crate", favor = 10,
			options = { { mats = { { name = "Thick Leather", need = 5 } } } } }
		local rows = W.Rows("crate")
		local mats = W.Materials(rows)
		assert.equal(1, #mats)
		assert.is_nil(mats[1].id)
		ns.ahOpen = true
		W.FastScan(mats)
		assert.equal(1, #browse)
		assert.equal("Thick Leather", browse[1].searchString)
		W.test.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
		assert.equal(4304, w.names["Thick Leather"])
		-- the next step searches the same material as an item
		for _, fn in ipairs(timers) do fn() end
		assert.equal(1, #item)
		assert.equal(4304, item[1].itemID)
		W.StopFast()
	end)

	it("a click on a material without an item ID searches its exact name", function()
		local got
		ns.BuySearchItem = function() error("no item ID") end
		ns.BuySearchTerm = function(term, f) got = { term, f.exact } end
		ns.Kit.OpenListings(nil, "Thick Leather")
		assert.same({ "Thick Leather", true }, got)
	end)
end)
