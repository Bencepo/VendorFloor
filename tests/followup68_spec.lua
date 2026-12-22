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
