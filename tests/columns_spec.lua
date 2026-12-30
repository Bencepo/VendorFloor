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
		row.SetHeight = function(self, h) self.h = h end
		row.SetPoint = function(self, _, _, y) self.y = y end
		row.name = { SetPoint = function() end }
		local old = ns.ui
		ns.ui = { modern = true, hdrCells = cells, rows = { row }, body = { GetHeight = function() end } }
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
		-- the Sell list has room for a note under the price, the other lists keep their rows
		local rows = {}
		for i = 1, 24 do
			rows[i] = setmetatable({ Hide = function() end, y = 0 }, { __index = row })
			for k in pairs(cells) do rows[i][k] = Cell() end
		end
		ns.ui.rows = rows
		ns.ui.body.GetHeight = function() return 160 + 70 + 330 end
		ns.LayoutColumns(false, true)
		assert.equal(32, rows[2].h)
		assert.equal(-32, rows[2].y - rows[1].y)
		local few = ns.ROWS
		ns.LayoutColumns(true)
		assert.equal(22, rows[2].h)
		assert.equal(-22, rows[2].y - rows[1].y)
		assert.is_true(ns.ROWS > few)
		ns.ui = old
	end)
end)
