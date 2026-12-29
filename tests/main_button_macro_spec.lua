local wow = require("tests.helpers.wow")

-- The macro of the main button (Ben, Dec 27): called "VF Buy" before, renamed in place.
describe("main button macro", function()
	it("renames the old macro once, never one the player changed", function()
		local macros = {}
		local ns = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Settings.lua" }, function(e)
			e.VendorFloorDB = {}
			e.InCombatLockdown = function() return false end
			e.GetMacroIndexByName = function(name)
				for i, m in ipairs(macros) do if m[1] == name then return i end end
				return 0
			end
			e.GetMacroInfo = function(i) return macros[i][1], nil, macros[i][2] end
			e.EditMacro = function(i, name, _, body) macros[i] = { name, body } end
		end)
		macros[1] = { "VF Buy", "/vf buy\n/cry" }
		ns.RenameBuyMacro()
		assert.equal("VF Buy", macros[1][1])
		macros[1] = { "VF Buy", "/vf buy" }
		ns.RenameBuyMacro()
		assert.same({ "VF Main Button", "/vf click" }, macros[1])
	end)
end)
