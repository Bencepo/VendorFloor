local wow = require("tests.helpers.wow")

-- Ben, Dec 26: the text of the big Sell button and of the one above it sits centred, never cut.
describe("centred button text", function()
	local ns

	before_each(function()
		ns = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua" }, function(e) e.VendorFloorDB = {} end)
		ns.test.Init()
	end)

	local function Button(width)
		local fs = { size = 13 }
		local set = function(k) return function(f, v) f[k] = v end end
		fs.SetJustifyH, fs.SetJustifyV, fs.SetWordWrap, fs.SetWidth = set("h"), set("v"), set("wrap"), set("w")
		function fs.ClearAllPoints(f) f.points = {} end
		function fs.SetPoint(f, p, x, y) f.points[#f.points + 1] = { p, x, y } end
		function fs.SetText(f, t) f.text = t end
		function fs.GetText(f) return f.text end
		function fs.GetFont(f) return "font", f.size, "" end
		function fs.SetFont(f, _, size) f.size = size end
		function fs.GetWidth(f) return f.w end
		function fs.GetStringWidth(f) return #f.text * f.size / 2 end
		local b = { w = width }
		function b.GetFontString() return fs end
		function b.SetText(_, t) fs.text = t end
		function b.GetWidth(f) return f.w end
		function b.SetWidth(f, w) f.w = w end
		function b.HookScript() end
		return b, fs
	end

	it("is centred both ways, and a long text gets a smaller font instead of being cut", function()
		local b, fs = Button(300)
		ns.CentreText(b)
		b:SetText("Skip · vendor it")
		assert.same({ { "CENTER", 0, 0 } }, fs.points)
		assert.same({ "CENTER", "MIDDLE", false, 284, 13 }, { fs.h, fs.v, fs.wrap, fs.w, fs.size })
		b:SetText(("x"):rep(60))
		assert.is_true(fs.size < 13)
		assert.is_true(fs:GetStringWidth() <= 284)
		b:SetText("Post")
		assert.equal(13, fs.size)
	end)

	it("grows with its text up to a limit (the button above)", function()
		local b, fs = Button(200)
		ns.CentreText(b, 420)
		b:SetText(("x"):rep(50))
		assert.equal(50 * 13 / 2 + 24, b.w)
		assert.equal(13, fs.size)
		b:SetText(("x"):rep(80))
		assert.equal(420, b.w)
		assert.is_true(fs:GetStringWidth() <= 404)
	end)
end)
