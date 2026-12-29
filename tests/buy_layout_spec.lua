local wow = require("tests.helpers.wow")
local frames = require("tests.helpers.frames")

describe("Buy tabs: chips and columns", function()
	local ns, env, asked, mock

	before_each(function()
		asked = {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Lists.lua",
			"BuyKit.lua", "Shopping.lua", "History.lua" }, function(e)
			e.VendorFloorDB, e.VendorFloorCharDB = {}, {}
			e.C_Item.RequestLoadItemDataByID = function(id) asked[#asked + 1] = id end
			mock = frames.FrameMock(e)
		end)
		ns.test.Init()
		-- 7 px a letter, every frame 300 px wide
		mock.methods.GetStringWidth = function(f) return 7 * #(f.text or "") end
		mock.methods.GetWidth = function() return 300 end
		mock.methods.SetWidth = function(f, w) f.w = w end
		mock.methods.IsVisible = function(f) return f.shown end
		mock.methods.GetFontString = function(f) return f end
	end)

	local function Chips(field)
		local out = {}
		for _, f in ipairs(mock.all) do
			if f[field] ~= nil and f.shown then out[#out + 1] = f end
		end
		return out
	end

	it("keeps the listing's \"Available\" column wide enough", function()
		local col = ns.shop.Columns(800, false, true).qty
		assert.is_true(col[2] - col[1] >= 70)
		col = ns.shop.Columns(800, false, false).qty
		assert.equal(52, col[2] - col[1])
	end)

	it("shows recent search chips as wide as their text, and only those that fit the line", function()
		ns.db.favSearches = {}
		ns.db.recentSearches = { "Huntsman's Cape of the Knight", "Silk", "Runecloth Bag of the Whale" }
		ns.BuyTabs["Shopping lists"].Build(env.CreateFrame("Frame"))
		ns.BuyTabs["Shopping lists"].Show()
		local chips = Chips("term")
		assert.equal(2, #chips) -- the third does not fit behind the first two
		assert.equal("Silk", chips[2].term)
		for _, c in ipairs(chips) do assert.is_true(c.w >= 7 * #c.term) end
	end)

	it("asks for an unknown item's name and draws the recent chip again when it is there", function()
		ns.db.historyRecent = { 12363 }
		ns.BuyTabs["Price history"].Build(env.CreateFrame("Frame"))
		ns.BuyTabs["Price history"].Show()
		assert.same({ 12363 }, asked)
		local chip = Chips("id")[1]
		assert.equal("#12363", chip.text)
		env.items[12363] = { name = "Arcane Crystal" }
		for _, f in ipairs(mock.all) do
			if f.scripts.OnEvent then f.scripts.OnEvent(f, "GET_ITEM_INFO_RECEIVED", 12363) end
		end
		assert.equal("Arcane Crystal", chip.text)
	end)
end)
