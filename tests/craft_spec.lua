local wow = require("tests.helpers.wow")

describe("Crafting tab professions", function()
	local ns, env

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "Craft.lua" }, function(e)
			e.UnitName = function() return "Tester" end
			e.GetRealmName = function() return "Forever" end
			e.MenuUtil = nil
		end)
		env.items[100] = { name = "Potion", sell = 0 }
		env.items[200] = { name = "Shirt", sell = 0 }
		env.items[1] = { name = "Herb" }
		env.items[2] = { name = "Cloth" }
		local prices = { [100] = 1000, [200] = 2000, [1] = 10, [2] = 20 }
		ns.PlainKey = function(id) return id end
		ns.LowValue = function(id) return prices[id] end
		ns.db = { minProfit = 1, recipes = { ["Tester-Forever"] = {
			Alchemy = { list = { { id = 1, name = "Potion", out = 100, qty = 1, r = { { 1, 2 } } } } },
			Tailoring = { list = { { id = 2, name = "Shirt", out = 200, qty = 1, r = { { 2, 3 } } } } },
		} } }
		ns.craftDirty = true
	end)

	local function profs(list)
		local out = {}
		for _, c in ipairs(list) do out[#out + 1] = c.prof end
		table.sort(out)
		return table.concat(out, ",")
	end

	it("shows every profession by default", function()
		assert.are.equal("Alchemy,Tailoring", profs(ns.CraftResults()))
		assert.is_true(ns.CraftProfOn("Alchemy"))
		assert.are.equal("Alchemy,Tailoring", table.concat(ns.CraftProfessions(true), ","))
	end)

	it("leaves out professions switched off, and brings them back", function()
		ns.SetCraftProf("Tailoring", false)
		assert.is_false(ns.CraftProfOn("Tailoring"))
		assert.are.equal("Alchemy", profs(ns.CraftResults()))
		assert.are.equal("Alchemy", table.concat(ns.CraftProfessions(true), ","))
		assert.are.equal("Alchemy,Tailoring", table.concat(ns.CraftProfessions(), ","))

		ns.SetCraftProf("Alchemy", false)
		assert.are.equal(0, #ns.CraftResults())

		ns.SetCraftProf("Tailoring", true)
		ns.SetCraftProf("Alchemy", true)
		assert.are.equal("Alchemy,Tailoring", profs(ns.CraftResults()))
		assert.is_nil(ns.db.craftOff["Tester-Forever"])
	end)

	it("keeps the choice per character", function()
		ns.SetCraftProf("Alchemy", false)
		assert.is_true(ns.db.craftOff["Tester-Forever"].Alchemy)
		assert.is_nil(ns.db.craftOff["Other-Forever"])
	end)
end)
