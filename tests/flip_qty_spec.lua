local wow = require("tests.helpers.wow")

local DAY = 86400

-- Round 20: how many units of a flip to buy (Market:FlipQty). Ben, Dec 25: the Market Flips side
-- offered 9 "Pattern: Living Breastplate" because their price was too low.
describe("Market Flips: units to buy (round 20)", function()
	local ns, M, db

	before_each(function()
		ns = wow.Load("VendorFloor", { "MarketHistory.lua" })
		M = ns.Market
		db = {}
		M:EnsureDB(db)
	end)

	local function o(t)
		t.unitDays = t.unitDays or 7
		t.listed = t.listed or 30
		return t
	end

	it("buys 1 recipe, gear or item that does not stack", function()
		for _, kind in ipairs({ "recipe", "gear", "single" }) do
			local want, q = M:FlipQty(db, o({ kind = kind, perDay = 3.3, source = "listed" }), 9, 40, 9)
			assert.equal(1, want)
			assert.equal(kind, q.rule)
			assert.equal(9, q.cheap)
		end
	end)

	it("buys more than 1 recipe only when your own sales show more than one a day", function()
		assert.equal(1, (M:FlipQty(db, o({ kind = "recipe", perDay = 1, source = "sales" }), 9, 40, 3)))
		local want, q = M:FlipQty(db, o({ kind = "recipe", perDay = 1.5, source = "sales" }), 9, 40, 4)
		assert.equal(4, want) -- 1.5 a day, 3 days
		assert.equal("sells", q.rule)
		-- never more than the cheap units
		assert.equal(2, (M:FlipQty(db, o({ kind = "recipe", perDay = 5, source = "sales" }), 2, 40, 15)))
	end)

	it("caps a commodity at what sells in the sell window", function()
		local want, q = M:FlipQty(db, o({ kind = "stack", perDay = 4, source = "listed" }), 60, 400, 12)
		assert.equal(12, want) -- 4 a day, 3 days, of 60 cheap units
		assert.equal("sells", q.rule)
		assert.is_nil(q.thin)
		assert.is_nil(q.stale)
		-- and never more than the cheap units
		assert.equal(5, (M:FlipQty(db, o({ kind = "stack", perDay = 4, source = "listed" }), 5, 400, 12)))
	end)

	it("takes 1 in a thin market and says why", function()
		local want, q = M:FlipQty(db, o({ kind = "stack", perDay = 4, source = "listed", unitDays = 2 }), 60, 400, 12)
		assert.equal(1, want)
		assert.equal("days", q.thin)
		want, q = M:FlipQty(db, o({ kind = "stack", perDay = 0.3, source = "listed", listed = 3 }), 60, 400, 1)
		assert.equal(1, want)
		assert.equal("listed", q.thin)
		-- your own sales are history enough
		want, q = M:FlipQty(db, o({ kind = "stack", perDay = 4, source = "sales", unitDays = 0, listed = 2 }), 60, 400, 12)
		assert.equal(12, want)
		assert.is_nil(q.thin)
	end)

	it("lowers confidence and units when most of the listing is cheap, skips it when nearly all is", function()
		local want, q = M:FlipQty(db, o({ kind = "stack", perDay = 4, source = "listed", confidence = "High" }), 60, 100, 12)
		assert.equal(6, want) -- 60 % cheap: half of 12
		assert.equal("half", q.stale)
		assert.equal("Medium", q.confidence)
		want, q = M:FlipQty(db, o({ kind = "stack", perDay = 4, source = "listed", confidence = "Low" }), 80, 100, 12)
		assert.equal(0, want)
		assert.equal("skip", q.stale)
	end)

	it("PlanFlip skips a listing mostly below the market value (why stale)", function()
		local stats = { ready = true, marketValue = 17420, days = 6, scans = 64, confidence = "High" }
		local list = {}
		for _ = 1, 9 do list[#list + 1] = { 9800, 1 } end
		list[#list + 1] = { 25000, 1 }
		list[#list + 1] = { 26000, 1 }
		local plan = M:PlanFlip(db, stats, list, nil, 9, o({ kind = "recipe", perDay = 3.3, source = "listed" }))
		assert.is_false(plan.ok)
		assert.equal("stale", plan.why)
		assert.is_nil(plan.flat)
		assert.equal(9, plan.qty.cheap)
		assert.equal(11, plan.qty.supply)
		-- without o the plan is as before: the volume alone
		plan = M:PlanFlip(db, stats, list, nil, 9)
		assert.is_true(plan.ok)
		assert.equal(9, plan.units)
	end)
end)

describe("Market Flips: Pattern: Living Breastplate (Ben's data, Dec 25)", function()
	local ns, env, T, db
	local TODAY = 20812
	local NOW = TODAY * DAY + 18 * 3600
	local pk

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua" }, function(e)
			e.VendorFloorDB = {}
			e.time = function() return NOW end
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		T = ns.test
		T.Init()
		db = ns.db
		-- Ben's settings
		db.marketSettings.windowDays, db.marketSettings.minDays, db.marketSettings.minNetProfit = 7, 5, 2000
		env.items[15771] = { name = "Pattern: Living Breastplate", quality = 3, ilvl = 60, minLevel = 0, classID = 9, sell = 2500, stack = 1 }
		pk = ns.PlainKey(15771)
		-- db.marketHistory["15771:0:0:0"] from his SavedVariables (the market value window's days)
		db.marketHistory[pk] = { scans = 64, lastDay = TODAY,
			days = { [20807] = 10042, [20808] = 39900, [20809] = 8000, [20810] = 49800, [20811] = 24799, [20812] = 7475 },
			units = { [20807] = 18, [20808] = 37, [20809] = 35, [20810] = 32, [20811] = 41, [20812] = 13 } }
	end)

	local function scanIt(a)
		local full = T.Full()
		full.items = { [pk] = { key = { itemID = 15771, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 },
			plainKey = pk, id = 15771, vendor = 2500, name = "Pattern: Living Breastplate", a = a } }
		T.FinishFull(false)
		for _, d in ipairs(T.Deals()) do if d.mode == "flips" then return d end end
	end

	local function lines(d)
		local out = {}
		ns.FlipLines(d, function(text) out[#out + 1] = text end)
		return table.concat(out, "\n")
	end

	local function listing(cheap, dear)
		local a = {}
		for i = 1, cheap do a[#a + 1] = { 9790 + i, 1 } end
		for i = 1, dear do a[#a + 1] = { 25000 + i, 1 } end
		return a
	end

	it("the old volume: 33 listed a day x 10 % x 3 days = 9", function()
		local volume, perDay, source = ns.FlipVolume(pk)
		assert.equal(9, volume)
		assert.equal("listed", source)
		assert.is_true(math.abs(perDay - 3.3) < 1e-9)
	end)

	it("buys 1 of 9 now: recipes rarely sell more than one", function()
		local d = scanIt(listing(9, 22))
		assert.is_not_nil(d)
		assert.equal(1, d.count)
		assert.equal(1, d.flipUnits)
		assert.equal("recipe", d.flipQty.rule)
		local all = lines(d)
		assert.truthy(all:find("Buy 1 of 9: recipes rarely sell more than one.", 1, true))
		assert.is_nil(all:find("Thin market", 1, true))
	end)

	it("is no flip when 9 of 11 listed lie below the market value", function()
		assert.is_nil(scanIt(listing(9, 2)))
		local plan = ns.FlipPlan(pk, listing(9, 2))
		assert.is_false(plan.ok)
		assert.equal("stale", plan.why)
		local out = {}
		ns.FlipQtyLines(plan.qty, function(text) out[#out + 1] = text end)
		assert.truthy(table.concat(out, "\n"):find("Cheap units 9 of 11 listed", 1, true))
		assert.truthy(ns.FlipWhyText("stale"):find("out of date", 1, true))
	end)

	it("half the cheap units, lower confidence: one recipe stays one, the tooltip says so", function()
		local d = scanIt(listing(9, 7)) -- 9 of 16: 56 %
		assert.is_not_nil(d)
		assert.equal(1, d.count)
		assert.equal("half", d.flipQty.stale)
		local all = lines(d)
		assert.truthy(all:find("Cheap units 9 of 16 listed", 1, true))
		assert.truthy(all:find("confidence is one step lower", 1, true))
	end)
end)

describe("Market Flips: commodities and thin markets (round 20)", function()
	local ns, env, T, db, pk
	local NOW = 20000 * DAY + 3600

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua" }, function(e)
			e.VendorFloorDB = {}
			e.time = function() return NOW end
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		T = ns.test
		T.Init()
		db = ns.db
		db.marketSettings.minDays, db.marketSettings.minListings = 3, 1
		env.items[7000] = { name = "Silk Cloth", quality = 1, ilvl = 30, minLevel = 0, classID = 7, sell = 150, stack = 20 }
		pk = ns.PlainKey(7000)
	end)

	local function offer(rows)
		local AH = env.C_AuctionHouse
		AH.GetNumCommoditySearchResults = function() return #rows end
		AH.GetCommoditySearchResultInfo = function(_, i) return rows[i] end
		local d = { k = "flips|" .. pk, pk = pk, id = 7000, vendor = 9500, price = 3000, mode = "flips", commodity = true }
		return T.CommodityOffer(d), d
	end

	it("caps a commodity at its sell-through", function()
		db.marketHistory[pk] = { days = { [19997] = 10000, [19998] = 10000, [19999] = 10000 }, scans = 3, lastDay = 19999,
			units = { [19997] = 40, [19998] = 40, [19999] = 40 } }
		local o, d = offer({ { unitPrice = 3000, quantity = 30, numOwnerItems = 0 }, { unitPrice = 9000, quantity = 100, numOwnerItems = 0 } })
		assert.equal(12, o.count) -- 4 a day (10 % of 40), 3 days, of 30 cheap
		assert.equal(12, d.flipUnits)
		assert.equal("sells", d.flipQty.rule)
		local out = {}
		ns.FlipLines({ pk = pk, price = 3000, mode = "flips", flipQty = d.flipQty }, function(text) out[#out + 1] = text end)
		assert.truthy(table.concat(out, "\n"):find("Buy 12 of 30: the market takes about 4.0 a day", 1, true))
	end)

	it("takes 1 in a thin market", function()
		db.marketHistory[pk] = { days = { [19997] = 10000, [19998] = 10000, [19999] = 10000 }, scans = 3, lastDay = 19999,
			units = { [19997] = 3, [19998] = 2, [19999] = 4 } }
		local o, d = offer({ { unitPrice = 3000, quantity = 2, numOwnerItems = 0 }, { unitPrice = 9000, quantity = 3, numOwnerItems = 0 } })
		assert.equal(1, o.count)
		assert.equal("listed", d.flipQty.thin)
		local out = {}
		ns.FlipQtyLines(d.flipQty, function(text) out[#out + 1] = text end)
		assert.truthy(table.concat(out, "\n"):find("Thin market: about 3 units listed a day, so at most 1.", 1, true))
	end)

	it("lowers the confidence when most of the listing is cheap", function()
		db.marketHistory[pk] = { days = { [19994] = 10000, [19995] = 10000, [19996] = 10000, [19997] = 10000, [19998] = 10000,
			[19999] = 10000, [19993] = 10000 }, scans = 12, lastDay = 19999,
			units = { [19997] = 100, [19998] = 100, [19999] = 100 } }
		local o, d = offer({ { unitPrice = 3000, quantity = 30, numOwnerItems = 0 }, { unitPrice = 9000, quantity = 20, numOwnerItems = 0 } })
		assert.equal(15, o.count) -- 30 a day x 3 = 90, 30 cheap; 60 % cheap: half of 30
		assert.equal("half", d.flipQty.stale)
		assert.equal("Medium", d.flipQty.confidence)
		local out = {}
		ns.FlipLines({ pk = pk, price = 3000, mode = "flips", flipQty = d.flipQty }, function(text) out[#out + 1] = text end)
		assert.truthy(table.concat(out, "\n"):find("(confidence: Medium)", 1, true))
	end)
end)
