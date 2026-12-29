local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- Ben, Dec 26: the grip at the bottom right scales the whole window; nothing is laid out again.

describe("the window's size", function()
	local ns, env, frames, ah, cursor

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
			e.GetCursorPosition = function() return cursor[1], cursor[2] end
			e.VendorFloorDB = { style = style }
			e.Enum = { BagIndex = { ReagentBag = 5 } }
			e.GetBindingKey = function() return nil end
			e.GetMoney = function() return 0 end
		end)
		ns.test.Init()
		ns.BuildUI()
		return ns.ui
	end

	before_each(function() cursor = { 0, 0 } end)

	-- every anchor and size but the window's own and the auction house's (those are its place)
	local function Layout(f)
		local out = {}
		for i, o in ipairs(frames.objs) do
			if o ~= f and o ~= ah then
				local parts = { tostring(o.w), tostring(o.h), tostring(o.shown), tostring(o.scale) }
				for _, p in ipairs(o.points or {}) do
					local t = {}
					for k = 1, 5 do t[k] = tostring(p[k]) end
					parts[#parts + 1] = table.concat(t, " ")
				end
				out[i] = table.concat(parts, "|")
			end
		end
		return out
	end

	for _, style in ipairs({ "logo", "slate" }) do
		it(style .. ", on its own: the layout is the same at every scale", function()
			local f = Load(style)
			f.w, f.h = 800, 600
			if f.mhead then f.mhead.w = 800 ns.LayoutHeader() end
			f:Show()
			local before = Layout(f)
			for _, s in ipairs({ 0.7, 1.25, 1.6, 1 }) do
				ns.db.winScale = s
				ns.WinScale.Apply()
				if f.mhead then ns.LayoutHeader() end
				assert.equal(s, f:GetScale())
				assert.same(before, Layout(f), "at " .. s)
				assert.equal(800, f.w)
			end
		end)
	end

	it("clamps to 0.7..1.6 and to the screen", function()
		local f = Load("logo")
		f.w, f.h = 800, 600
		f.parent = env.UIParent
		ns.db.winScale = 9
		ns.WinScale.Apply()
		assert.equal(1.6, f:GetScale())
		ns.db.winScale = 0.1
		ns.WinScale.Apply()
		assert.equal(0.7, f:GetScale())
		env.UIParent.h = 720
		ns.db.winScale = 1.6
		ns.WinScale.Apply()
		assert.equal(1.2, f:GetScale())
	end)

	it("drag: the top left stays, the size is saved; double-click: back to 1", function()
		local f = Load("logo")
		f.w, f.h = 800, 600
		f.parent = env.UIParent
		f:Show()
		local x, y = f:GetLeft() * f:GetScale(), f:GetTop() * f:GetScale()
		f.grip.scripts.OnMouseDown(f.grip, "LeftButton")
		cursor = { 200, -150 }
		f.grip.scripts.OnUpdate(f.grip)
		assert.equal(1.25, f:GetScale())
		assert.is_true(math.abs(f:GetLeft() * 1.25 - x) < 0.001)
		assert.is_true(math.abs(f:GetTop() * 1.25 - y) < 0.001)
		f.grip.scripts.OnMouseUp(f.grip)
		assert.equal(1.25, ns.db.winScale)
		f.grip.scripts.OnDoubleClick(f.grip)
		assert.equal(1, f:GetScale())
		assert.is_nil(ns.db.winScale)
	end)

	-- BencepoUI alone, with an auction house of 800 x 540 on a screen of 2000 x 1100
	local function Lib()
		local _, e = wow.Load("VendorFloor", { "Libs/LibStub/LibStub.lua", "Libs/BencepoUI/BencepoUI.lua" }, function(e)
			e.LibStub, e.strmatch = false, string.match
			frames = FrameMock(e)
			local m = frames.methods
			function m.SetPoint(f, ...) f.pt = { ... } end
			function m.ClearAllPoints(f) f.pt = nil end
			function m.GetWidth(f) return f.w or 0 end
			function m.GetHeight(f) return f.h or 0 end
			function m.SetScale(f, s) f.scale = s end
			function m.GetScale(f) return f.scale or 1 end
			function m.GetEffectiveScale(f) return f.scale or 1 end
			function m.GetLeft(f) return f.pt and f.pt[4] or 100 end
			function m.GetTop(f) return f.pt and f.pt[5] or 900 end
			e.UIParent.w, e.UIParent.h, e.UIParent.scale = 2000, 1100, 1
			e.GetCursorPosition = function() return cursor[1], cursor[2] end
		end)
		ah = e.CreateFrame("Frame", "AuctionHouseFrame")
		ah.w, ah.h = 800, 540
		e.AuctionHouseFrame = ah
		return e.LibStub("BencepoUI-1.0"), e
	end

	it("in the auction house: its frame is scaled while a tab shows, then given back", function()
		local UI = Lib()
		local vf = { winScale = 1.3 }
		UI:AHScaleShare(vf, "winScale")
		UI:AHScaleHold("vf", true)
		assert.equal(1.3, ah.scale)
		UI:AHScaleHold("vf", false)
		assert.equal(1, ah.scale)
		-- no saved size: the auction house is never touched
		vf.winScale, ah.scale = nil, 0.9
		UI:AHScaleHold("vf", true)
		assert.equal(0.9, ah.scale)
	end)

	it("two addons: one size, never applied twice, whichever tab event comes first", function()
		local UI = Lib()
		local vf, ts = { winScale = 1.25 }, {}
		UI:AHScaleShare(vf, "winScale")
		UI:AHScaleShare(ts, "winScale")
		assert.equal(1.25, ts.winScale)
		ah.scale = 0.8 -- its own scale before ours
		UI:AHScaleHold("vf", true)
		UI:AHScaleHold("ts", true) -- shows before the other one hides
		assert.equal(1, ah.scale)
		UI:AHScaleHold("vf", false)
		assert.equal(1, ah.scale)
		UI:AHScaleHold("ts", false) -- and the other way round
		assert.equal(0.8, ah.scale)
		UI:AHScaleHold("vf", true)
		assert.equal(1, ah.scale)
	end)

	it("the newest size counts, also when the other addon was off; reset holds too", function()
		local UI = Lib()
		local vf, ts = { winScale = 1.5, winScaleAt = 10 }, { winScale = 0.8, winScaleAt = 20 }
		UI:AHScaleShare(vf, "winScale")
		UI:AHScaleShare(ts, "winScale")
		assert.equal(0.8, vf.winScale)
		UI = Lib()
		vf, ts = { winScale = 1.5, winScaleAt = 10 }, { winScaleAt = 20 }
		UI:AHScaleShare(vf, "winScale")
		UI:AHScaleShare(ts, "winScale")
		assert.is_nil(vf.winScale)
	end)

	it("the shared grip: drag saves for all, the corner stays, double-click resets", function()
		local UI, e = Lib()
		local vf, ts = {}, {}
		UI:AHScaleShare(vf, "winScale")
		UI:AHScaleShare(ts, "winScale")
		local tab = e.CreateFrame("Frame")
		local g = UI:AHGrip(tab, { 1, 1, 1 })
		UI:AHScaleHold(tab, true)
		g.scripts.OnMouseDown(g, "LeftButton")
		cursor = { 200, -135 }
		g.scripts.OnUpdate(g)
		g.scripts.OnMouseUp(g)
		assert.equal(1.25, ah.scale)
		assert.equal(1.25, vf.winScale)
		assert.equal(1.25, ts.winScale)
		assert.is_true(math.abs(ah.pt[4] * 1.25 - 100) < 0.001)
		assert.is_true(math.abs(ah.pt[5] * 1.25 - 900) < 0.001)
		g.scripts.OnDoubleClick(g)
		assert.equal(1, ah.scale)
		assert.is_nil(vf.winScale)
		assert.is_nil(ts.winScale)
	end)

	it("VendorFloor's tab hands the auction house to the library", function()
		local f = Load("logo")
		local calls = {}
		env.LibStub = function() return { AHScaleHold = function(_, owner, on) calls[#calls + 1] = { owner, on } end } end
		f.embedded, f.shown = true, true
		ns.WinScale.Apply()
		assert.same({ "VendorFloor", true }, calls[#calls])
		f.shown = false
		ns.WinScale.Apply()
		assert.same({ "VendorFloor", false }, calls[#calls])
	end)
end)
