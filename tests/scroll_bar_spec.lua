local wow = require("tests.helpers.wow")

-- The scroll bar of the Buy side's lists (Ben, Dec 27).
describe("scroll bar of the lists", function()
	local ns, height, values

	before_each(function()
		ns = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Lists.lua", "BuyKit.lua", "Groups.lua", "GroupList.lua" }, function(e)
			require("tests.helpers.frames").FrameMock(e)
			local create = e.CreateFrame
			e.CreateFrame = function(kind, ...)
				local f = create(kind, ...)
				rawset(f, "GetHeight", function() return height end)
				rawset(f, "GetWidth", function() return 300 end)
				if kind == "Slider" then
					rawset(f, "SetMinMaxValues", function(_, _, last) values.last = last end)
					rawset(f, "SetValue", function(self, v) values.at = v self.scripts.OnValueChanged(self, v) end)
				end
				return f
			end
			e.VendorFloorDB = {}
		end)
		ns.test.Init()
		height, values = 226, {}
	end)

	it("shows only while there is more than fits, follows the wheel and scrolls the list", function()
		local t = ns.Kit.Table(nil, { { title = "Item" } }, 20)
		local rows = {}
		for i = 1, 10 do rows[i] = { cells = { "row " .. i } } end
		t:SetRows(rows)
		assert.is_false(t.bar:IsShown())
		assert.equal(0, t.barRoom)
		for i = 11, 25 do rows[i] = { cells = { "row " .. i } } end
		t:SetRows(rows)
		assert.is_true(t.bar:IsShown())
		assert.equal(ns.Kit.BAR_W, t.barRoom)
		assert.equal(15, values.last)
		t:Scroll(-1)
		assert.equal(2, values.at)
		t.bar:SetValue(9)
		assert.equal(9, t.offset)
	end)

	it("the group list has it too", function()
		local t = ns.GroupList(nil)
		local rows = {}
		for i = 1, 40 do rows[i] = { cells = { "group " .. i }, name = "group " .. i } end
		t:SetRows(rows)
		assert.is_true(t.bar:IsShown())
		t.bar:SetValue(values.last)
		assert.equal(values.last, t.offset)
		t:SetRows({ rows[1] })
		assert.is_false(t.bar:IsShown())
		assert.equal(0, t.offset)
	end)
end)
