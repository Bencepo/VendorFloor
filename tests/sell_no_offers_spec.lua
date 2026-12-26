local wow = require("tests.helpers.wow")

-- Ben, Dec 26 (screenshot): three gear rows said "vendor". "Sage's Robe of the Eagle" had no other
-- auction at all: a cheaper similar item, itself under its own break-even, had dragged it there.
describe("Sell tab: no offers never means vendor", function()
	local ns, env, G

	local function Item(id, name, sell, level)
		env.items[id] = { name = name, quality = 2, sell = sell, classID = 4, subclassID = 1, equipLoc = "INVTYPE_ROBE",
			minLevel = level, ilvl = level }
	end

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua",
			"Sell.lua", "SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		ns.test.Init()
		G = ns.Groups
		-- vendor prices that give the break-evens of the screenshot (no deposit here)
		Item(9001, "Elder's Robe", 3102, 30) -- 32s 66c
		Item(9002, "Sage's Robe", 2263, 30)  -- 23s 83c
		Item(9003, "Stone Hammer", 12133, 30) -- 1g 27s 72c
		env.items[9003].classID, env.items[9003].subclassID, env.items[9003].equipLoc = 2, 5, "INVTYPE_2HWEAPON"
	end)

	local function Row(id, name, count, low)
		local row = { key = "r" .. id, id = id, count = count, name = name, variant = true, deposit = 0,
			itemKey = { itemID = id, itemLevel = 30, itemSuffix = 100, battlePetSpeciesID = 0 } }
		if low then ns.sell.lows[row.key] = { low = low, list = { { low, 1 } }, units = 1, auctions = 1, at = 0 } end
		return row
	end

	local function Offer(id, name, level, low)
		G.session[id .. ":" .. level] = { id = id, level = level, name = name, low = low }
		G.Forget()
	end

	it("Sage's Robe: a similar item under its own break-even is no cap, the row is posted", function()
		Offer(9001, "Elder's Robe of the Eagle", 30, 2959)
		local p = ns.SellPlan(Row(9002, "Sage's Robe of the Eagle", 2))
		assert.equal(2383, p.breakEven)
		assert.is_nil(p.low)
		assert.is_nil(p.vendor)
		assert.is_false(p.hold)
		assert.equal("new", p.rule)
		assert.equal(3 * 2263, p.price)
	end)

	it("Elder's Robe and Stone Hammer: a low that pays less than the vendor stays vendor", function()
		-- 29s 59c brings 28s 11c after the cut, the vendor pays 31s 2c
		local p = ns.SellPlan(Row(9001, "Elder's Robe of the Eagle", 1, 2959))
		assert.equal(3266, p.breakEven)
		assert.equal("market", p.vendor)
		-- 1g 15s 52c brings 1g 9s 74c, the vendor pays 1g 21s 33c
		p = ns.SellPlan(Row(9003, "Stone Hammer of Agility", 1, 11552))
		assert.equal(12772, p.breakEven)
		assert.equal("market", p.vendor)
		assert.is_true(math.floor(11552 * 0.95) < 12133)
	end)

	local function Capped(cap, low)
		G.Cap = function() return cap, { name = "Cheap Robe of the Eagle", level = 30, listed = cap, value = cap }, 1 end
		return ns.SellPlan(Row(9002, "Sage's Robe of the Eagle", 1, low))
	end

	it("a cap lowers a price but never under the vendor level, and never decides for the vendor", function()
		-- no listing of its own: the cap at the vendor level does not price it
		local p = Capped(2158)
		assert.is_nil(p.vendor)
		assert.equal("new", p.rule)
		assert.equal(3 * 2263, p.price)
		-- above the vendor level it lowers the price
		p = Capped(3000)
		assert.equal("substitute", p.rule)
		assert.equal(3000, p.price)
		assert.is_nil(p.vendor)
		-- an old low of its own: lowered to the vendor level, not under it
		ns.LowValue = function() return 5000 end
		p = Capped(2158)
		assert.equal("substitute", p.rule)
		assert.equal(2490, p.price) -- 10 % over the vendor price
		assert.is_nil(p.vendor)
		assert.is_false(p.hold)
	end)

	it("no listing, a worthless cap, similar items above the vendor level: their median", function()
		G.Similar = function() return 1.5, { { value = 3000, vendor = 2000 }, { value = 4000, vendor = 2000 },
			{ value = 5000, vendor = 2000 } }, 1 end
		local p = Capped(2000)
		assert.equal("similar", p.rule)
		assert.equal(4526, p.price)
		assert.is_nil(p.vendor)
	end)

	it("price history at the vendor level does not send unlisted gear to the vendor", function()
		local row = Row(9002, "Sage's Robe of the Eagle", 1)
		ns.db.lowDays = { [ns.DealKey(row.itemKey)] = { [math.floor(env.time() / 86400)] = 2300 } }
		local p = ns.SellPlan(row)
		assert.is_nil(p.vendor)
		assert.is_false(p.hold)
		assert.equal("new", p.rule)
	end)
end)
