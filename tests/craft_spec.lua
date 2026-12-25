local wow = require("tests.helpers.wow")

describe("Crafting tab professions", function()
	local ns, env

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "Core.lua", "Craft.lua" }, function(e)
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

describe("Crafting tab duplicates", function()
	local ns, env

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "Core.lua", "Craft.lua" }, function(e)
			e.UnitName = function() return "Tester" end
			e.GetRealmName = function() return "Forever" end
		end)
		env.items[100] = { name = "Potion", sell = 0 }
		env.items[1] = { name = "Herb" }
		ns.PlainKey = function(id) return id end
		ns.LowValue = function(id) return ({ [100] = 1000, [1] = 10 })[id] end
		local potion = { id = 7, name = "Potion", out = 100, qty = 1, r = { { 1, 2 } } }
		ns.db = { minProfit = 1, recipes = { ["Tester-Forever"] = {
			Alchemy = { list = { potion } },
			["?"] = { list = { { id = 7, name = "Potion", out = 100, qty = 1, r = { { 1, 2 } } } } },
			Cooking = { list = { { id = 7, name = "Potion", out = 100, qty = 1, r = { { 1, 2 } } } } },
		} } }
		ns.craftDirty = true
	end)

	it("lists each recipe once, and drops the nameless profession of older versions", function()
		local list = ns.CraftResults()
		assert.are.equal(1, #list)
		assert.is_nil(ns.db.recipes["Tester-Forever"]["?"])
	end)
end)

describe("Reading recipes", function()
	local ns
	it("moves a recipe out of other professions when its own profession is read", function()
		ns = wow.Load("VendorFloor", { "Locales.lua", "Core.lua", "Craft.lua" }, function(e)
			e.UnitName = function() return "Tester" end
			e.GetRealmName = function() return "Forever" end
			e.time = function() return 1 end
			e.C_TradeSkillUI = {
				GetAllRecipeIDs = function() return { 7 } end,
				GetRecipeInfo = function() return { learned = true, name = "Potion" } end,
				GetRecipeSchematic = function()
					return { outputItemID = 100, reagentSlotSchematics = { { reagents = { { itemID = 1 } }, quantityRequired = 2 } } }
				end,
				GetBaseProfessionInfo = function() return { professionName = "Alchemy" } end,
			}
		end)
		ns.db = { recipes = { ["Tester-Forever"] = {
			["?"] = { list = { { id = 7, out = 100, qty = 1, r = { { 1, 2 } } } } },
			Cooking = { list = { { id = 7, out = 100, qty = 1, r = { { 1, 2 } } }, { id = 8, out = 101, qty = 1, r = { { 1, 1 } } } } },
		} } }
		ns.ScanRecipes()
		local mine = ns.db.recipes["Tester-Forever"]
		assert.are.equal(1, #mine.Alchemy.list)
		assert.is_nil(mine["?"])
		assert.are.equal(1, #mine.Cooking.list)
		assert.are.equal(8, mine.Cooking.list[1].id)
	end)

	it("leaves your recipes alone while a linked or guild profession is open (#68)", function()
		local linked, guild = true, false
		ns = wow.Load("VendorFloor", { "Locales.lua", "Core.lua", "Craft.lua" }, function(e)
			e.UnitName = function() return "Tester" end
			e.GetRealmName = function() return "Forever" end
			e.time = function() return 1 end
			e.C_TradeSkillUI = {
				GetAllRecipeIDs = function() return { 7 } end,
				GetRecipeInfo = function() return { learned = true, name = "Potion" } end,
				GetRecipeSchematic = function()
					return { outputItemID = 100, reagentSlotSchematics = { { reagents = { { itemID = 1 } }, quantityRequired = 2 } } }
				end,
				GetBaseProfessionInfo = function() return { professionName = "Alchemy" } end,
				IsTradeSkillLinked = function() return linked end,
				IsTradeSkillGuild = function() return guild end,
			}
		end)
		ns.db = { recipes = {} }
		ns.ScanRecipes()
		assert.is_nil(ns.db.recipes["Tester-Forever"])
		linked, guild = false, true
		ns.ScanRecipes()
		assert.is_nil(ns.db.recipes["Tester-Forever"])
		guild = false
		ns.ScanRecipes()
		assert.are.equal(1, #ns.db.recipes["Tester-Forever"].Alchemy.list)
	end)
end)

describe("Crafting reagent costs", function()
	local ns, env

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "Core.lua", "Craft.lua" }, function(e)
			e.UnitName = function() return "Tester" end
			e.GetRealmName = function() return "Forever" end
		end)
		env.items[200] = { name = "Shirt", sell = 0 }
		env.items[2] = { name = "Cloth" }
		env.items[2321] = { name = "Fine Thread", sell = 25 }
		ns.PlainKey = function(id) return id end
		ns.prices = { [200] = 5000, [2] = 100 }
		ns.LowValue = function(id) return ns.prices[id] end
		ns.db = { minProfit = 1, recipes = { ["Tester-Forever"] = {
			Tailoring = { list = { { id = 2, name = "Shirt", out = 200, qty = 1, r = { { 2, 3 }, { 2321, 2 } } } } },
		} } }
		ns.craftDirty = true
	end)

	local function thread(list)
		for _, part in ipairs(list[1].parts) do
			if part.id == 2321 then return part end
		end
	end

	it("counts merchant reagents at the merchant price before a merchant was visited", function()
		local list = ns.CraftResults()
		assert.are.equal(1, #list)
		local p = thread(list)
		assert.are.equal(100, p.unit)
		assert.are.equal("vendor", p.src)
		assert.are.equal(500, list[1].cost)
	end)

	it("takes the auction house when it is cheaper", function()
		ns.prices[2321] = 60
		local p = thread(ns.CraftResults())
		assert.are.equal(60, p.unit)
		assert.are.equal("low", p.src) -- the auction house: its low price
	end)

	it("keeps the merchant price when the auction house is dearer", function()
		ns.prices[2321] = 150
		local p = thread(ns.CraftResults())
		assert.are.equal(100, p.unit)
		assert.are.equal("vendor", p.src)
	end)

	it("prefers the price read at a merchant over the estimate", function()
		ns.db.vendorBuy = { [2321] = 90 }
		assert.are.equal(90, thread(ns.CraftResults()).unit)
	end)
end)
