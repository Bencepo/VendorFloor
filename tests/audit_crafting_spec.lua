local wow = require("tests.helpers.wow")

describe("crafting tab: items the client had not loaded", function()
	local ns, env, asked, registered

	before_each(function()
		asked, registered = {}, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "Core.lua", "Craft.lua" }, function(e)
			e.UnitName = function() return "Tester" end
			e.GetRealmName = function() return "Forever" end
			e.C_Item.RequestLoadItemDataByID = function(id) asked[#asked + 1] = id end
			e.C_Item.GetItemIconByID = function(id) return 1000 + id end
			e.CreateFrame = function()
				local f = {}
				function f:RegisterEvent(ev) registered[ev] = self end
				function f:UnregisterEvent(ev) registered[ev] = nil end
				function f:SetScript(_, fn) self.fn = fn end
				return f
			end
		end)
		env.items[1] = { name = "Herb" }
		ns.PlainKey = function(id) return id end
		ns.LowValue = function(id) return id == 100 and 1000 or 10 end
		ns.db = { minProfit = 1, recipes = { ["Tester-Forever"] = {
			Alchemy = { list = { { id = 1, name = "Potion", out = 100, qty = 1, r = { { 1, 2 } } } } },
		} } }
		ns.craftDirty = true
	end)

	it("shows the icon at once, asks for the data and builds the row again when it arrives", function()
		local list = ns.CraftResults()
		assert.are.equal(1100, list[1].icon)
		assert.is_nil(list[1].link)
		assert.are.same({ 100 }, asked)

		env.items[100] = { name = "Potion", sell = 0, link = "|cff1eff00[Potion]|r" }
		local frame = registered.ITEM_DATA_LOAD_RESULT
		frame.fn(frame, "ITEM_DATA_LOAD_RESULT", 100, true)
		assert.is_true(ns.craftDirty)
		assert.is_true(ns.refreshSoon)
		assert.is_nil(registered.ITEM_DATA_LOAD_RESULT)
		assert.is_string(ns.CraftResults()[1].link)
	end)
end)

describe("crafting plan: two purchases before the next step", function()
	it("goes one step on, not two", function()
		local timers = {}
		local ns = wow.Load("VendorFloor", { "Locales.lua", "Core.lua", "CraftPlan.lua" }, function(e)
			e.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
		end)
		local stepper = ns.CraftPlan.stepper
		stepper.list, stepper.i = { { id = 1, left = 1 }, { id = 2, left = 1 } }, 1
		ns.CraftBought(1, 1)
		ns.CraftBought(1, 1)
		assert.are.equal(1, #timers)
	end)
end)
