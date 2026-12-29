-- Columns of the main list (UI.lua ns.LayoutColumns): Your auctions has widths of its own, the texts never touch.
local wow = require("tests.helpers.wow")

describe("list columns", function()
	local function Cell()
		return { SetWidth = function(self, w) self.w = w end, ClearAllPoints = function() end,
			SetPoint = function(self, _, x) self.x = x end }
	end
	it("keep air between two amounts, on every page", function()
		local ns = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e) e.VendorFloorDB = {} end)
		local cells, row = {}, {}
		for _, k in ipairs({ "qty", "profit", "unit", "value", "price" }) do cells[k], row[k] = Cell(), Cell() end
		local old = ns.ui
		ns.ui = { modern = true, hdrCells = cells, rows = { row } }
		for _, auctions in ipairs({ true, false }) do
			ns.LayoutColumns(auctions)
			local left
			for _, k in ipairs({ "qty", "profit", "unit", "value", "price" }) do
				if left then assert.is_true(left - row[k].x >= 14) end
				left = row[k].x - row[k].w
			end
		end
		ns.LayoutColumns(true)
		assert.equal(150, cells.unit.w)
		ns.ui = old
	end)
end)
