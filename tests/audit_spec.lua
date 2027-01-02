local wow = require("tests.helpers.wow")
-- Logic audit of Jan 2: what should hold; each failed on 40eb3b4.
describe("audit: Sell", function()
	local ns, env, hist, robust, PK
	local ID, NAME = 10061, "Turban of Shadow Wrath"
	before_each(function()
		hist, robust = { fails = 0 }, nil
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Basket.lua", "Sales.lua",
			"Sell.lua", "SellRows.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		ns.test.Init()
		env.items[ID] = { name = "Turban", sell = 19000, classID = 4, subclassID = 1, equipLoc = "INVTYPE_HEAD", minLevel = 46, ilvl = 51, quality = 2 }
		ns.Groups = { IsGear = function() return 4 end, For = function() end, MinProfit = function() return 2500 end, Similar = function() end,
			Describes = function() end, Quality = function() return 2 end, TypicalRatio = function() return 2 end,
			Learn = { Of = function() return 9 end, Factor = function() return 1 end } }
		ns.SellHistory = function() return hist end
	end)
	local function Row() return { key = "t", id = ID, count = 1, deposit = 950, name = NAME, variant = true,
		itemKey = { itemID = ID, itemLevel = 51, itemSuffix = 5, battlePetSpeciesID = 0 } } end
	local function Plan(low, lows)
		PK = ns.DealKey(Row().itemKey)
		ns.db.lowDays = { [PK] = {} }
		for ago, v in pairs(lows or {}) do ns.db.lowDays[PK][math.floor(env.time() / 86400) - ago] = v end
		ns.sell.lows.t = low and { low = low, list = { { low, 1 } } } or { list = {} }
		return ns.SellPlan(Row())
	end
	local function Buy(days, cost, counted)
		local at = env.time() - days * 86400
		ns.Paid.Add(ID, NAME, 1, cost, at, 1)
		ns.db.groupBook = { names = {}, last = 1, fees = true, log = { "buy;" .. at .. ";1;" .. ID .. ";1;" .. cost .. ";" .. counted .. ";8.0;" .. NAME } }
	end

	it("a find counted at twice its cost is posted once before the merchant gets it", function()
		Buy(1, 19000, 38000) -- at the merchant's price: nothing to lose but deposits
		local lows = { [3] = 19069, [2] = 19066, [1] = 19065 }
		local p = Plan(19064, lows)
		assert.is_nil(p.vendor)
		assert.is_falsy(p.hold)
		assert.equal(38000, p.price)
		assert.equal("counted", p.rule)
		-- it ran out: now the merchant
		hist = { fails = 1, log = { { "expired", 38000, env.time(), env.time() - 7200 } } }
		assert.is_truthy(Plan(19064, lows).vendor)
		-- a try of before this purchase does not count
		hist = { fails = 1, log = { { "expired", 38000, env.time() - 2 * 86400, env.time() - 2 * 86400 - 7200 } } }
		assert.equal("counted", Plan(19064, lows).rule)
	end)

	it("after three days and ten tries one dear day does not hold it any longer", function()
		env.items[ID].sell = 7000
		Buy(3.6, 37751, 50513)
		hist = { fails = 10, failed = 38300, limit = 36385, lowest = 38300 }
		local p = Plan(23900, { [3] = 30200, [2] = 96907, [1] = 34800, [0] = 23900 })
		assert.is_falsy(p.hold)
	end)
end)

describe("audit: Groups", function()
	local ns, env, G
	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Sales.lua", "Sell.lua", "SellRows.lua", "BuyKit.lua",
			"Groups.lua", "GroupsMat.lua", "GroupScan.lua", "GroupLearn.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			e.debugprofilestop = function() end
		end)
		ns.test.Init()
		G = ns.Groups
		for i = 1, 6 do env.items[i] = { name = "Helm" .. i, sell = 1000, classID = 4, subclassID = 3, equipLoc = "INVTYPE_HEAD", minLevel = 40, ilvl = 45, quality = 2 } end
		ns.db.suffixText = { locale = "enUS", text = { [14307] = " of the Tiger" } }
	end)

	it("a low the fresh full scan no longer found does not cap a price", function()
		local now = env.time()
		ns.db.lows = { ["2:45:14307:0"] = { 800, now - 86400 } } -- yesterday's bargain, sold since
		G.Scan.current = { time = now, house = "faction", mats = {}, rest = {}, gear = {
			[2] = { a = { level = 45, name = "Helm2 of the Tiger", low = 4000, qty = 1, ladder = { 4000, 1 } } } } }
		assert.equal(4000, (G.Cap({ id = 1, level = 45, num = 14307, suffix = " of the Tiger" })))
	end)

	it("a blue nobody lists is asked at its own steady price, as Groups counts it", function()
		for i = 1, 6 do env.items[i].quality = 3 end
		local today, now = math.floor(env.time() / 86400), env.time()
		ns.db.lowDays, ns.db.lows = { ["1:45:0:0"] = {} }, {}
		for d = 1, 5 do ns.db.lowDays["1:45:0:0"][today - d] = 10000 end
		for i = 2, 6 do ns.db.lows[i .. ":45:0:0"] = { 40000, now } ns.db.lowDays[i .. ":45:0:0"] = { [today] = 40000 } end
		local key = { itemID = 1, itemLevel = 45, itemSuffix = 0, battlePetSpeciesID = 0 }
		local value, _, leads = G.OwnValue(1, key, "Helm1")
		assert.equal(10000, value)
		assert.is_true(leads)
		ns.sell.lows.b = { list = {} }
		local p = ns.SellPlan({ key = "b", id = 1, count = 1, name = "Helm1", itemKey = key, deposit = 50 })
		assert.is_true(p.price <= 15000, "asked: " .. tostring(p.price) .. " by " .. tostring(p.rule))
	end)
end)
