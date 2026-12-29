local wow = require("tests.helpers.wow")

-- Ben, Dec 28: the summary ran into the list, "Clear all" was not as wide as the buttons under it.
describe("the Sell footer", function()
	local ns, made

	-- 7 px a letter at size 12
	local function Font(width)
		local fs = { size = 12, text = "" }
		function fs.SetText(_, t) fs.text = t end
		function fs.GetFont() return "f", fs.size, "" end
		function fs.SetFont(_, _, size) fs.size = size end
		function fs.SetWidth(_, w) width = w end
		function fs.GetWidth() return width end
		function fs.GetStringWidth() return #fs.text * 7 * fs.size / 12 end
		function fs.SetWordWrap(_, on) fs.wrap = on end
		return fs
	end

	before_each(function()
		made = nil
		ns = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Sell.lua", "SellRows.lua" }, function(e) e.VendorFloorDB = {} end)
		ns.test.Init()
	end)

	it("keeps the summary on one line: smaller, then without the hint", function()
		local text = "36 items to post, 0 of them Market Flips. Click one for its current low."
		ns.ui = { summary = Font(600) }
		ns.FitSummary(text)
		assert.equal(text, ns.ui.summary.text)
		assert.equal(12, ns.ui.summary.size)
		ns.ui = { summary = Font(300) }
		ns.FitSummary(text)
		assert.equal("36 items to post, 0 of them Market Flips.", ns.ui.summary.text)
		assert.equal(12, ns.ui.summary.size)
		assert.is_false(ns.ui.summary.wrap)
	end)

	it("Clear all spans Share and Scan all, its text fits", function()
		local fs = Font(0)
		ns.FlatButton = function()
			made = { points = {}, SetPoint = function(b, p, to, rel, x, y) b.points[p] = { to, rel, x, y } end, SetScript = function() end,
				HookScript = function() end, Show = function() end, Hide = function() end, SetText = function(_, t) fs.text = t end,
				GetFontString = function() return fs end, GetWidth = function() return 192 end }
			return made
		end
		ns.SellOwnCount = function() return 1 end
		ns.ui = { summary = Font(300), action = {}, scanAll = {}, share = { GetParent = function() end } }
		ns.UpdateClearAll(true)
		assert.same({ ns.ui.share, "TOPLEFT", 0, 4 }, made.points.BOTTOMLEFT)
		assert.same({ ns.ui.scanAll, "TOPRIGHT", 0, 4 }, made.points.BOTTOMRIGHT)
		assert.is_true(fs.text:find("Clear all") ~= nil)
		assert.is_true(fs:GetStringWidth() <= 180.5)
	end)
end)
