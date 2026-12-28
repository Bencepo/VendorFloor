local wow = require("tests.helpers.wow")

-- Ben, Dec 28: the sales statistics play a part in the Sell price where nobody else lists the item.
describe("the Sell price and what sells", function()
	local ns, env, factor

	before_each(function()
		factor = 0.9
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua",
			"SellRows.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		ns.test.Init()
		env.items[7] = { name = "Gloves", sell = 100, classID = 4, subclassID = 1, equipLoc = "INVTYPE_HAND", minLevel = 30, ilvl = 35, quality = 2 }
		ns.Groups = nil
		ns.RobustPrice = function(_, o)
			if o.low then return o.low, "listing", nil, 1000, 9, "lows" end
			return 1000, "robust", nil, 1000, 9, "lows"
		end
	end)

	local function Plan(low)
		ns.Groups = { IsGear = function() return false end, Similar = function() end, For = function() end, Describes = function() end,
			Learn = { Factor = function() return factor end } }
		ns.sell.lows.k = low and { low = low, list = {} } or nil
		return ns.SellPlan({ id = 7, name = "Gloves", key = "k", count = 1, deposit = 10 })
	end

	it("nobody lists it: the price takes the factor and is not held for it", function()
		local p = Plan()
		assert.equal(900, p.price)
		assert.equal(0.9, p.learnt)
		factor = 0.8
		p = Plan()
		assert.equal(800, p.price)
		assert.is_falsy(p.hold)
		factor = 1.1
		assert.equal(1100, Plan().price)
		factor = 1
		assert.is_nil(Plan().learnt)
	end)

	it("a current low of the item decides alone", function()
		local p = Plan(950)
		assert.is_nil(p.learnt)
		assert.equal("low", p.rule)
	end)

	it("a purchase worth less than you paid: tried at the break-even while nobody else lists it", function()
		ns.Paid.Add(7, "Gloves", 1, 1900)
		factor = 1
		local p = Plan()
		assert.equal(p.breakEven, p.price)
		assert.equal(1000, p.raised)
		assert.is_falsy(p.hold)
		assert.is_true(Plan(950).hold and true or false) -- somebody lists it lower: held as before
		ns.SellHistory = function() return { limit = 1500 } end
		ns.ResalePrice = function(price) return price end
		assert.is_true(Plan().hold)
	end)
end)
