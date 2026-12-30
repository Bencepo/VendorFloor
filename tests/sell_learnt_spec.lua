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
		-- also after it ran out there (Ben, Dec 29, "Duskwoven Turban of Shadow Wrath"): held it never sells
		ns.SellHistory = function() return { limit = 950, failed = 1000, fails = 3 } end
		ns.ResalePrice = function(price, _, least)
			local to = math.max(950, least)
			if to >= price then return price end
			return to, { failed = 1000 }
		end
		p = Plan()
		assert.is_falsy(p.hold)
		assert.is_nil(p.vendor)
		assert.equal(p.breakEven, p.price)
		assert.is_true(Plan(950).hold and true or false)
		-- until the deposits lost are as much as giving it up costs
		ns.FeesLost = function() return 1850, 9 end
		assert.equal("fees", Plan().vendor)
	end)

	it("the only listing asks a fantasy price: it is shown, and yours is offered at what it is worth, not held", function()
		-- "Cutthroat's Cape of the Channeler": listed at 73s, paid 17s, it ran out unsold before
		ns.Paid.Add(7, "Gloves", 1, 1700)
		factor = 1
		local worth, asked = 1000, 7300
		ns.RobustPrice = function() return worth, "robust", nil, worth, 9, "lows", nil, asked end
		ns.SellHistory = function() return { limit = 1500 } end
		ns.ResalePrice = function(price) return price end
		local p = Plan()
		assert.equal(7300, p.tooHigh)
		assert.is_falsy(p.hold)
		assert.equal(p.breakEven, p.price)
		assert.equal(1000, p.raised)
		local row = { id = 7, name = "Gloves", key = "k", count = 1, deposit = 10 }
		local _, price, low = ns.SellColumns(row)
		assert.is_nil(price:find("hold", 1, true))
		assert.truthy(low:find("73", 1, true), low)
		assert.equal("too high, ignored", ns.SellLowNote(p))
		-- worth more than the break-even: that price
		worth, asked = 4000, 20000
		p = Plan()
		assert.equal(4000, p.price)
		assert.is_nil(p.raised)
		-- your own floor still holds it
		worth, asked = 1000, 7300
		ns.db.sellFloors = { [7] = 5000 }
		assert.is_true(Plan().hold)
	end)

	describe("identical items", function()
		local up, count
		before_each(function()
			factor = 1
			up, count = nil, 0
			ns.OwnUp = function() return up, count end
			ns.Paid.Add(7, "Gloves", 1, 1200)
			ns.Paid.Add(7, "Gloves", 1, 1800)
		end)

		it("the break-even is the average of all held, also once the first one is up", function()
			ns.Groups = nil
			local row = { id = 7, name = "Gloves", key = "k", count = 2, deposit = 0 }
			local both = ns.SellPlan(row).breakEven
			assert.equal(math.ceil(1500 / 0.95), both)
			row.count, up, count = 1, 2000, 1
			assert.equal(both, ns.SellPlan(row).breakEven)
		end)

		it("one at a time: the next waits while one is up, not with a price of your own or the switch off", function()
			ns.IsGearInstant = function(id) return id == 7 end
			ns.sell.lows.k = { low = 3000, list = {} }
			local row = { id = 7, name = "Gloves", key = "k", count = 2, deposit = 10 }
			ns.sell.rows, ns.sell.sel = { row }, row
			assert.is_nil(ns.SellPlan(row).waits)
			assert.is_true(ns.SellReady(row))
			up, count = 3000, 1
			local p = ns.SellPlan(row)
			assert.equal(1, p.waits)
			assert.is_falsy(p.hold)
			assert.is_false(ns.SellReady(row))
			assert.equal("One is up · next", (ns.SellActionState()))
			assert.truthy(select(2, ns.SellColumns(row)):find("already listed", 1, true))
			ns.ahOpen = true
			assert.is_false(ns.SellPost(row))
			ns.SellSkip(row)
			assert.is_nil(ns.sell.handled.k) -- free again once yours is gone
			up, count = nil, 0
			assert.is_nil(ns.SellPlan(row).waits)
			up, count = 3000, 1
			ns.db.sellPrices = { [7] = 3500 }
			assert.is_nil(ns.SellPlan(row).waits)
			ns.db.sellPrices, ns.db.sellOne = nil, false
			assert.is_nil(ns.SellPlan(row).waits)
		end)

		it("the next one takes the price of the one that is up", function()
			up, count = 2000, 1
			local p = Plan()
			assert.equal(2000, p.price)
			assert.equal("same", p.rule)
			assert.is_falsy(p.hold)
			-- others ask more: still the same price; others ask less: the market counts and the old one is named
			assert.equal(2000, Plan(3000).price)
			up = 4000
			p = Plan(3000)
			assert.equal(3000, p.price)
			assert.equal(4000, p.other)
			-- yours is below the break-even
			up = 1000
			p = Plan()
			assert.is_true(p.price >= p.breakEven)
			assert.equal(1000, p.other)
		end)
	end)
end)
