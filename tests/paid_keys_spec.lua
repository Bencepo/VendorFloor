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
		ns.Paid.Add(9, "Bandit Cinch", 1, 300)
		env.items[9] = { name = "Bandit Cinch", sell = 80, classID = 4 }
		assert.is_false(ns.Paid.Keeps(9, Link(9, "Bandit Cinch of the Bear")))
		assert.is_true(ns.Paid.Keeps(9, Link(9, "Bandit Cinch of the Monkey")))
		assert.equal("9:Bandit Cinch of the Monkey", ns.Paid.KeyOf(9, Link(9, "Bandit Cinch of the Monkey")))
		assert.same({ 1, 700 }, { ns.Paid.Of("9:Bandit Cinch of the Monkey", 1) })
		assert.same({ 1, 300 }, { ns.Paid.Of(9, 5) }) -- the plain one stays under the item ID
	end)

	it("books a plain item bought before its data was there under its item ID at once", function()
		env.items[9] = nil
		ns.Paid.Add(9, "Bandit Cinch", 1, 700)
		assert.same({ 1, 700 }, { ns.Paid.Of(9, 5) })
	end)
end)
