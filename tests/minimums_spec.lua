local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- Ben, Dec 27: the minimum profit is set for each kind of find on its own; the window's fields
-- follow the tab.
describe("minimum profit per kind", function()
	local ns, env, frames

	local function Load(style)
		local files = {}
		local inCore = false
		for line in io.lines("VendorFloor.toc") do
			line = line:gsub("%s+$", ""):gsub("\\", "/")
			if line == "Core.lua" then inCore = true end
			if line:match("%.lua$") and (not inCore or line == "VendorFloor.lua") then files[#files + 1] = line end
			if line == "VendorFloor.lua" then inCore = false end
		end
		ns, env = wow.Load("VendorFloor", files, function(e)
			e.LibStub, e.strmatch = false, string.match
			frames = FrameMock(e)
			local m = frames.methods
			function m.SetPoint(f, point, ...)
				f.points = f.points or {}
				for i = #f.points, 1, -1 do if f.points[i][1] == point then table.remove(f.points, i) end end
				f.points[#f.points + 1] = { point, ... }
			end
			function m.ClearAllPoints(f) f.points = {} end
			function m.SetWidth(f, w) f.w = w end
			function m.SetSize(f, w, h) f.w, f.h = w, h end
			function m.GetWidth(f) return f.w or 0 end
			function m.GetHeight(f) return f.h or 0 end
			function m.SetParent(f, p) f.parent = p end
			function m.GetStringWidth(f) return #tostring(f.text or "") * 6 end
			function m.GetFontString(f)
				f.fs = f.fs or m.CreateFontString(f)
				return f.fs
			end
			-- scales and corners: a point on UIParent's bottom left is in the frame's own units
			function m.SetScale(f, s) f.scale = s end
			function m.GetScale(f) return f.scale or 1 end
			function m.GetEffectiveScale(f) return (f.scale or 1) * (f.parent and m.GetEffectiveScale(f.parent) or 1) end
			local function At(f)
				for _, p in ipairs(f.points or {}) do
					if p[1] == "TOPLEFT" and p[3] == "BOTTOMLEFT" then return p[4], p[5] end
				end
				return 100, 900
			end
			function m.GetLeft(f) return (At(f)) end
			function m.GetTop(f) return (select(2, At(f))) end
			function m.HasFocus(f) return f.focus == true end
			function m.Focus(f)
				f.focus = true
				f.scripts.OnEditFocusGained(f)
			end
			function m.ClearFocus(f)
				if not f.focus then return end
				f.focus = false
				f.scripts.OnEditFocusLost(f)
			end
			function m.Type(f, text)
				f.text = text
				f.scripts.OnTextChanged(f, true)
			end
			function m.IsVisible(f) return f.shown end
			function m.GetNormalTexture(f) f.nt = f.nt or m.CreateTexture(f) return f.nt end
			function m.GetPushedTexture(f) f.pt = f.pt or m.CreateTexture(f) return f.pt end
			function m.GetHighlightTexture(f) f.ht = f.ht or m.CreateTexture(f) return f.ht end
			local create = e.CreateFrame
			e.CreateFrame = function(...)
				local f = create(...)
				f.Left, f.Middle, f.Right = false, false, false
				f.ScrollUpButton, f.ScrollDownButton = false, false
				return f
			end
			e.UIParent.w, e.UIParent.h = 2000, 1100
			e.AuctionHouseFrame = { IsShown = function() return false end }
			e.AuctionHouseFrameCloseButton = false
			e.GetCursorPosition = function() return 0, 0 end
			e.VendorFloorDB = { style = style, minProfit = 500, minPercent = 25, minNet = 700, deMargin = 20 }
			e.Enum = { BagIndex = { ReagentBag = 5 } }
			e.GetBindingKey = function() return nil end
			e.GetMoney = function() return 0 end
		end)
		ns.test.Init()
		ns.BuildUI()
		return ns.ui
	end

	it("starts every kind with the minimums that counted for all of them", function()
		Load("logo")
		local G = ns.GetMin
		-- Snipe shows the minimum for the whole find and per unit (Ben, Dec 29); disenchanting
		-- keeps its margin and starts on its own page with 1s 50c (Dec 29)
		assert.same({ 10, 0, 500 }, { G("vendor", "unit"), G("vendor", "pct"), G("vendor", "net") })
		assert.same({ 150, 10, 0 }, { G("de", "unit"), G("de", "pct"), G("de", "net") })
		assert.is_nil(ns.db.minSlot)
		assert.same({ 5000, 30, 700 }, { G("flips", "unit"), G("flips", "pct"), G("flips", "net") })
		assert.same({ 0, 0, 500 }, { G("craft", "unit"), G("craft", "pct"), G("craft", "net") })
		-- only once
		ns.SetMin("de", "unit", 0)
		ns.SplitMins()
		assert.equal(0, G("de", "unit"))
	end)

	it("judges each find by its own kind", function()
		Load("logo")
		for _, what in ipairs({ "unit", "pct", "net" }) do
			ns.SetMin("vendor", what, 0)
			ns.SetMin("de", what, 0)
		end
		ns.SetMin("de", "unit", 50)
		assert.is_true(ns.Worth(120, 100))
		assert.is_false(ns.Worth(120, 100, "de"))
		ns.SetMin("de", "unit", 0)
		ns.SetMin("vendor", "pct", 30)
		assert.is_false(ns.Worth(120, 100))
		assert.is_true(ns.Worth(120, 100, "de"))
		ns.SetMin("vendor", "pct", 0)
		ns.SetMin("vendor", "net", 100)
		assert.is_true(ns.test.Shown({ price = 100, vendor = 120, profit = 200 })) -- 10 units
		assert.is_false(ns.Reaches("vendor", 20, 4))
		assert.is_true(ns.Reaches("vendor", 20, 5))
		-- 2 copper each are no find, however many there are (Ben, Dec 29)
		ns.SetMin("vendor", "unit", 10)
		assert.is_false(ns.test.Shown({ price = 100, vendor = 102, count = 200, profit = 400 }))
		assert.is_true(ns.test.Shown({ price = 100, vendor = 115, count = 40, profit = 600 }))
		assert.equal(100, ns.GetMin("vendor", "net"))
		assert.is_false(ns.test.Shown({ price = 100, vendor = 120, profit = 60 }))
	end)

	for _, style in ipairs({ "logo", "slate" }) do
		it(style .. ": the fields show and change the tab's own values", function()
			local f = Load(style)
			local db = ns.db
			db.minPercent, db.minNet = 25, 700
			f:Show()
			local function Tab(t)
				db.tab = t
				ns.Refresh()
			end
			ns.SetSide("buy")
			Tab("vendor")
			assert.same({ "10c", "25%", "5s" }, { f.profit.text, f.pct.text, f.net.text })
			Tab("craft")
			assert.same({ "off", "off", "5s" }, { f.profit.text, f.pct.text, f.net.text })
			f.pct:Focus()
			assert.equal("0", f.pct.text)
			f.pct:Type("15%")
			-- a big find switches the tab while you type: the value still goes to crafting
			Tab("vendor")
			f.pct:Type("10")
			f.pct:ClearFocus()
			assert.equal(10, db.craftMinPercent)
			assert.equal(25, db.minPercent)
			assert.equal("25%", f.pct.text)
			-- unreadable: back to the value from before
			f.net:Focus()
			f.net:Type("9")
			f.net:Type("9x")
			f.net:ClearFocus()
			assert.equal(500, db.minProfit)
			-- the other sides have none
			assert.is_true(f.profit.shown)
			Tab("vendor")
			assert.is_true(f.net.shown)
			ns.SetSide("shop")
			assert.is_false(f.net.shown)
		end)
	end

end)
