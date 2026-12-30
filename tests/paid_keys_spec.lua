local wow = require("tests.helpers.wow")

-- The books of what you paid find every purchase again: plain gear under its item ID, a suffix under
-- "id:name", also when it was bought before the item's data was there (Dec 30).
describe("purchases in the books", function()
	local ns, env

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		ns.test.Init()
		env.items[7] = { name = "Rageclaw Cloak", sell = 95, classID = 4 }
	end)

	local function Link(id, name) return "|cff1eff00|Hitem:" .. id .. "::::::::|h[" .. name .. "]|h|r" end

	it("keeps plain gear you bought to sell again", function()
		ns.Paid.Add(7, "Rageclaw Cloak", 1, 500)
		assert.is_true(ns.Paid.Keeps(7, Link(7, "Rageclaw Cloak")))
		assert.is_true(ns.Paid.Keeps(7, nil))
		assert.is_false(ns.Paid.Keeps(7, Link(7, "Rageclaw Cloak of the Monkey")))
	end)

	it("keeps a suffix bought before the item's data was there, under its own name", function()
		env.items[9] = nil
		ns.Paid.Add(9, "Bandit Cinch of the Monkey", 1, 700)
		assert.is_nil(ns.db.paid[9])
		env.items[9] = { name = "Bandit Cinch", sell = 80, classID = 4 }
		assert.is_true(ns.Paid.Keeps(9, Link(9, "Bandit Cinch of the Monkey")))
		assert.equal("9:Bandit Cinch of the Monkey", ns.Paid.KeyOf(9, Link(9, "Bandit Cinch of the Monkey")))
		assert.is_false(ns.Paid.Keeps(9, Link(9, "Bandit Cinch of the Bear")))
	end)

	it("moves a plain item bought before its data was there to its item ID", function()
		env.items[9] = nil
		ns.Paid.Add(9, "Bandit Cinch", 1, 700)
		env.items[9] = { name = "Bandit Cinch", sell = 80, classID = 4 }
		ns.Paid.Add(9, "Bandit Cinch", 1, 900)
		assert.equal(9, ns.Paid.KeyOf(9, Link(9, "Bandit Cinch")))
		assert.is_nil(ns.db.paid["9:Bandit Cinch"])
		local lots = ns.db.paid[9]
		assert.equal(2, #lots)
		assert.equal(1600, lots[1][2] + lots[2][2])
	end)
end)

-- Before 2.1 minProfit was the profit per unit; since, it is that of the whole find (Dec 30).
describe("the per-unit minimum after the update", function()
	local ns

	before_each(function()
		ns = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = { minProfit = 300 } -- saved by a version before 2.1
		end)
		ns.test.Init()
	end)

	it("is taken over at login from a database before 2.1", function()
		assert.equal(300, ns.db.minEach)
		assert.equal(300, ns.db.minProfit)
	end)

	it("takes the old minimum per unit over", function()
		ns.db.minEach = 10
		ns.KeepUnitMin(500)
		assert.equal(500, ns.db.minEach)
	end)

	it("leaves a database without one alone", function()
		ns.db.minEach = 10
		ns.KeepUnitMin(nil)
		assert.equal(10, ns.db.minEach)
	end)
end)
