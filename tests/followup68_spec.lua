local wow = require("tests.helpers.wow")

-- Follow-up to the review in issue #68.
describe("crafting tab status line (#68)", function()
	it("names recipes without prices only when their number changes", function()
		local ns = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
		end)
		ns.test.Init()
		local miss = 3
		ns.CraftResults = function() return {}, miss end
		ns.ui = wow.stub
		ns.db.tab = "craft"
		ns.Refresh()
		assert.matches("^3 recipes have no prices yet", ns.statusText)
		ns.SetStatus("Scan stopped.")
		ns.Refresh()
		assert.equal("Scan stopped.", ns.statusText)
		miss = 4
		ns.Refresh()
		assert.matches("^4 recipes have no prices yet", ns.statusText)
	end)
end)

describe("one character key for recipes and the price check (#68)", function()
	it("finds the saved recipes while the realm name is empty", function()
		local realm = "Forever"
		local ns = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			e.UnitName = function() return "Bencepo" end
			e.GetRealmName = function() return realm end
		end)
		ns.test.Init()
		ns.test.handlers.AUCTION_HOUSE_SHOW()
		assert.equal("Bencepo-Forever", ns.CharKey())
		ns.db.recipes = { ["Bencepo-Forever"] = { Alchemy = { list = { { out = 118, r = { { 2447, 1 } } } } } } }
		realm = "" -- as on Forever right after login
		assert.equal("Bencepo-Forever", ns.CharKey())
		assert.is_true(ns.StartCraftScan())
		assert.equal(2, #ns.craft.list)
	end)
end)

describe("own auctions by the posted item's name (#68)", function()
	it("records a post with the suffix and before the item data is cached", function()
		local ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Sales.lua" }, function(e)
			e.VendorFloorDB = {}
		end)
		ns.test.Init()
		env.C_Item.GetItemName = function(loc) return loc.name end
		ns.salesTest.OnPost({ id = 4000, name = "Bracers of the Bear" }, 1, 5000) -- 4000: not cached
		local open = ns.db.open[#ns.db.open]
		assert.equal(4000, open.id)
		assert.equal("Bracers of the Bear", open.name)
	end)
end)
