local wow = require("tests.helpers.wow")

-- Sell tab (#96): flip purchases per item and the break-even below which an item is held.
describe("Sell tab: flip purchases and break-even (#96)", function()
	local ns, env, db

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua" },
			function(e)
				e.VendorFloorDB = {}
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			end)
		ns.test.Init()
		db = ns.db
		env.items[7000] = { name = "Silk Cloth", quality = 1, sell = 150, stack = 200 }
		env.items[7001] = { name = "Iron Ore", quality = 1, sell = 0, stack = 200 }
	end)

	it("keeps each flip purchase per item: units, price paid and market value", function()
		-- 3 units for 9000 worth 28500 after the cut (market value 10000 each)
		ns.RecordBuy(7000, 3, 9000, 28500, "flips")
		ns.RecordBuy(7000, 1, 5000, 9500, "flips")
		local f = db.flipBought[7000]
		assert.equal(4, f.units)
		assert.equal(14000, f.cost)
		assert.equal(38000, f.value)
		local units, paid, mv = ns.FlipHolding(7000)
		assert.equal(4, units)
		assert.equal(3500, paid)
		assert.equal(10000, mv)
		-- the vendor purchases stay apart
		assert.is_nil(db.bought[7000])
		assert.is_nil(ns.FlipHolding(7001))
	end)

	it("a flip breaks even when the price paid and the deposit come back after the cut", function()
		ns.RecordBuy(7000, 4, 14000, 38000, "flips")
		-- 3500 per unit, 400 deposit for 4 units: (14000 + 400) / 4 / 0.95 = 3789.47
		local price, basis = ns.BreakEven(7000, 400, 4)
		assert.equal(3790, price)
		assert.equal("flip", basis)
		assert.is_true(ns.SellHold(3789, price))
		assert.is_false(ns.SellHold(3790, price))
	end)

	it("other items break even at what a vendor pays, plus the deposit", function()
		-- 150 per unit at a vendor, 60 deposit for 2 units: (300 + 60) / 2 / 0.95 = 189.47
		local price, basis = ns.BreakEven(7000, 60, 2)
		assert.equal(190, price)
		assert.equal("vendor", basis)
		-- nothing from a vendor and no deposit: anything sells above it
		assert.equal(0, (ns.BreakEven(7001, 0, 5)))
		assert.equal(2, (ns.BreakEven(7001, 1, 1))) -- 1 / 0.95, rounded up
	end)

	it("an item the merchant refused breaks even at the deposit only (#56)", function()
		db.noVendor = { [7000] = true }
		assert.equal(64, (ns.BreakEven(7000, 60, 1)))
	end)
end)
