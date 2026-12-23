-- The shared settings toolkit Libs/BencepoUI (the same file in every Bencepo addon).

local wow = require("tests.helpers.wow")

-- Frames for the popups: scripts are kept and run, Show and Hide fire OnShow and OnHide, texts are
-- kept, so are the parent, the backdrop and line colours, a texture's file, colour and tint; every other method (a
-- name in capitals) does nothing. frames[name] holds the named ones, frames.all every one made with
-- CreateFrame, frames.objs every frame, texture and font string, f.made what f created.
local function FrameMock(env)
	local frames = { all = {}, objs = {} }
	local methods = {}
	local function new(name)
		local f = setmetatable({ scripts = {}, shown = true, text = "" }, { __index = function(_, k)
			if methods[k] then return methods[k] end
			if type(k) == "string" and k:match("^%u") then return function() end end
		end })
		if name then frames[name] = f end
		frames.objs[#frames.objs + 1] = f
		return f
	end
	local function child(f)
		local o = new()
		f.made = f.made or {}
		f.made[#f.made + 1] = o
		return o
	end
	methods.CreateTexture, methods.CreateFontString = child, child
	function methods.SetScript(f, k, fn) f.scripts[k] = fn end
	function methods.GetScript(f, k) return f.scripts[k] end
	function methods.HookScript(f, k, fn)
		local old = f.scripts[k]
		f.scripts[k] = function(...) if old then old(...) end fn(...) end
	end
	function methods.IsShown(f) return f.shown end
	function methods.Show(f)
		if f.shown then return end
		f.shown = true
		if f.scripts.OnShow then f.scripts.OnShow(f) end
	end
	function methods.Hide(f)
		if not f.shown then return end
		f.shown = false
		if f.scripts.OnHide then f.scripts.OnHide(f) end
	end
	function methods.SetSize(f, w, h) f.w, f.h = w, h end
	function methods.SetHeight(f, h) f.h = h end
	function methods.SetShown(f, on) if on then f:Show() else f:Hide() end end
	function methods.GetThumbTexture(f)
		f.thumb = f.thumb or new()
		return f.thumb
	end
	function methods.SetBackdropColor(f, r, g, b, a) f.bgc = { r, g, b, a } end
	function methods.SetBackdropBorderColor(f, r, g, b, a) f.edge = { r, g, b, a } end
	function methods.SetVertexColor(f, r, g, b, a) f.vc = { r, g, b, a } end
	function methods.SetColorTexture(f, r, g, b, a) f.ct = { r, g, b, a } end
	function methods.SetTexture(f, t) f.tex = t end
	function methods.SetGradient(f, o, low, high) f.grad = { o, low, high } end
	env.CreateColor = function(r, g, b, a) return { r, g, b, a } end
	function methods.SetText(f, t) f.text = t end
	function methods.GetText(f) return f.text end
	function methods.GetStringWidth() return 0 end
	function methods.GetStringHeight() return 0 end
	function methods.GetWidth() return 0 end
	function methods.GetHeight() return 0 end
	function methods.GetParent(f) return f.parent end
	env.UIParent = new()
	env.CreateFrame = function(_, name, parent)
		local f = new(name)
		f.parent = parent
		frames.all[#frames.all + 1] = f
		return f
	end
	return frames
end

-- LibStub and the toolkit alone (false: the mock would answer the missing LibStub with its stub;
-- strmatch is the game's alias that LibStub uses)
local function Load(withFrames)
	local frames
	local _, env = wow.Load("VendorFloor", { "Libs/LibStub/LibStub.lua", "Libs/BencepoUI/BencepoUI.lua" },
		function(e)
			e.LibStub, e.strmatch = false, string.match
			if withFrames then
				frames = FrameMock(e)
				e.reloads = 0
				e.ReloadUI = function() e.reloads = e.reloads + 1 end
			end
		end)
	local UI, minor = env.LibStub("BencepoUI-1.0")
	return UI, minor, env, frames
end

-- the coin parts of a UI:Coins text, without the icon markup: "12g 34s"
local function Plain(text)
	return (text:gsub("|TInterface\\MoneyFrame\\UI%-(%a)%a+Icon:[^|]*|t", function(l) return l:lower() end))
end

describe("BencepoUI", function()
	it("is minor 26", function()
		local _, minor = Load()
		assert.are.equal(26, minor)
	end)

	it("UI:Coins shows the two largest parts, copper only below one gold", function()
		local UI = Load()
		assert.are.equal("12g 34s", Plain(UI:Coins(123456)))
		assert.are.equal("12g 0s", Plain(UI:Coins(120005)))
		assert.are.equal("12g", Plain(UI:Coins(120000)))
		assert.are.equal("3s 5c", Plain(UI:Coins(305)))
		assert.are.equal("0c", Plain(UI:Coins(0)))
		assert.are.equal("0c", Plain(UI:Coins(nil)))
	end)

	it("UI:Coins keeps the minus sign of a loss", function()
		local UI = Load()
		assert.are.equal("-5c", Plain(UI:Coins(-5)))
		assert.are.equal("-3s 5c", Plain(UI:Coins(-305)))
		assert.are.equal("-12g 34s", Plain(UI:Coins(-123456)))
	end)

	it("a window needs opts.addon (minor 21)", function()
		local UI = Load(true)
		assert.has_error(function() UI:CreateWindow({ name = "NoAddon" }) end)
		assert.truthy(UI:CreateWindow({ name = "WithAddon", addon = "VendorFloor" }))
	end)

	describe("popups of its own (minor 21)", function()
		local UI, env, frames, colour, picks, dones, lastOk

		before_each(function()
			local ui, _, e, fr = Load(true)
			UI, env, frames = ui, e, fr
			local win = UI:CreateWindow({ name = "Test", addon = "VendorFloor", accent = { 1, 0, 0, 1 } })
			colour, picks, dones = { 0.2, 0.4, 0.6 }, 0, 0
			local swatch = win:Swatch(16, -10, "Accent colour", nil,
				function() return colour end,
				function(c) colour, picks = c, picks + 1 end,
				function(ok) dones, lastOk = dones + 1, ok end)
			swatch.scripts.OnClick(swatch)
		end)

		it("the colour picker opens with the old colour and shows a preset at once", function()
			local f = frames.BencepoUIColorPicker
			assert.is_true(f.shown)
			assert.are.equal("336699", f.eb.text)
			f.presets[5].scripts.OnClick(f.presets[5])
			assert.are.equal(1, picks)
			assert.are.same({ 0.640, 0.208, 0.933 }, colour)
			assert.are.equal("a335ee", f.eb.text)
		end)

		it("OK keeps the picked colour", function()
			local f = frames.BencepoUIColorPicker
			f.presets[1].scripts.OnClick(f.presets[1])
			f.okButton.scripts.OnClick(f.okButton)
			assert.is_false(f.shown)
			assert.are.same({ 0.878, 0.706, 0.353 }, colour)
			assert.are.equal(1, picks)
			assert.are.equal(1, dones)
			assert.is_true(lastOk)
		end)

		it("Cancel puts the old colour back", function()
			local f = frames.BencepoUIColorPicker
			f.presets[1].scripts.OnClick(f.presets[1])
			f.cancelButton.scripts.OnClick(f.cancelButton)
			assert.is_false(f.shown)
			assert.are.same({ 0.2, 0.4, 0.6 }, colour)
			assert.are.equal(2, picks)
			assert.are.equal(1, dones)
			assert.is_false(lastOk)
		end)

		it("Escape and the close button cancel too; nothing picked, nothing set", function()
			local f = frames.BencepoUIColorPicker
			f:Hide() -- Escape: the game hides the frames in UISpecialFrames
			assert.are.equal(0, picks)
			assert.are.equal(1, dones)
			assert.truthy(table.concat(env.UISpecialFrames, " "):find("BencepoUIColorPicker", 1, true))
		end)

		it("the hex field takes any colour while typing; Enter keeps it", function()
			local f = frames.BencepoUIColorPicker
			f.eb.text = "#00ff0"
			f.eb.scripts.OnTextChanged(f.eb, true)
			assert.are.equal(0, picks)
			f.eb.text = "#00ff00"
			f.eb.scripts.OnTextChanged(f.eb, true)
			assert.are.same({ 0, 1, 0 }, colour)
			f.eb.scripts.OnEnterPressed(f.eb)
			assert.is_false(f.shown)
			assert.are.same({ 0, 1, 0 }, colour)
			assert.are.equal(1, picks)
		end)

		it("UI:AskReload shows its own prompt: Yes reloads, No closes", function()
			UI:AskReload()
			local f = frames.BencepoUIReloadPopup
			assert.is_true(f.shown)
			f.noButton.scripts.OnClick(f.noButton)
			assert.is_false(f.shown)
			assert.are.equal(0, env.reloads)
			UI:AskReload()
			f.yesButton.scripts.OnClick(f.yesButton)
			assert.are.equal(1, env.reloads)
		end)

		it("UI:AskReload asks in the addon's own words when given (minor 22)", function()
			UI:AskReload(nil, "Den neuen Stil jetzt laden?")
			local f = frames.BencepoUIReloadPopup
			assert.are.equal("Den neuen Stil jetzt laden?", f.text.text)
			f:Hide()
			UI:AskReload()
			assert.matches("Reload now%?$", f.text.text)
		end)

		it("the accent colour asks for a reload after OK on a new colour, not after Cancel", function()
			local look = {}
			local theme = UI:ApplyStyle({ accent = { 1, 0, 0, 1 } }, nil, look)
			local w = UI:CreateWindow({ name = "Look", addon = "VendorFloor", theme = theme })
			w:WindowLook(look, -10, true)
			local swatches = {}
			for _, f in ipairs(frames.all) do
				if f.w == 30 and f.h == 18 then swatches[#swatches + 1] = f end
			end
			local accent = swatches[#swatches] -- background, then accent
			local p = frames.BencepoUIColorPicker
			accent.scripts.OnClick(accent)
			p.presets[3].scripts.OnClick(p.presets[3])
			p.cancelButton.scripts.OnClick(p.cancelButton)
			assert.are.same({ 1, 0, 0 }, look.accent)
			assert.is_nil(frames.BencepoUIReloadPopup)
			accent.scripts.OnClick(accent)
			p.presets[3].scripts.OnClick(p.presets[3])
			p.okButton.scripts.OnClick(p.okButton)
			assert.are.same({ 1.000, 0.550, 0.100 }, look.accent)
			assert.is_true(frames.BencepoUIReloadPopup.shown)
		end)

		it("has a light silver grey instead of the second blue (minor 22)", function()
			local f = frames.BencepoUIColorPicker
			assert.are.equal("c7ccd1", f.presets[7].hex)
		end)

		it("UI:PickColor without withAlpha: no opacity slider, no alpha passed", function()
			local f = frames.BencepoUIColorPicker
			f:Hide()
			local got
			UI:PickColor(nil, "Swing", { 1, 0.5, 0 }, function(r, g, b, a) got = { r, g, b, a } end)
			assert.is_true(f.shown)
			assert.is_false(f.alphaRow.shown)
			assert.are.equal(170, f.h)
			f.presets[1].scripts.OnClick(f.presets[1])
			assert.are.same({ 0.878, 0.706, 0.353 }, got)
		end)

		it("UI:PickColor with withAlpha: the slider changes the opacity live, Cancel puts it back", function()
			local f = frames.BencepoUIColorPicker
			f:Hide()
			local got, done = nil, 0
			UI:PickColor(nil, "Background", { 0, 0, 0, 0.5 }, function(r, g, b, a) got = { r, g, b, a } end,
				function() done = done + 1 end, true)
			assert.is_true(f.alphaRow.shown)
			assert.are.equal(200, f.h)
			assert.are.equal("50 %", f.alphaValue.text)
			f.slider.scripts.OnValueChanged(f.slider, 80)
			assert.are.same({ 0, 0, 0, 0.8 }, got)
			f.presets[1].scripts.OnClick(f.presets[1])
			assert.are.same({ 0.878, 0.706, 0.353, 0.8 }, got)
			f.cancelButton.scripts.OnClick(f.cancelButton)
			assert.are.same({ 0, 0, 0, 0.5 }, got)
			assert.are.equal(1, done)
		end)

		it("UI:PickColor with withAlpha: OK keeps colour and opacity", function()
			local f = frames.BencepoUIColorPicker
			f:Hide()
			local got
			UI:PickColor(nil, "Background", { 0, 0, 0 }, function(r, g, b, a) got = { r, g, b, a } end, nil, true)
			assert.are.equal("100 %", f.alphaValue.text) -- no alpha given: fully opaque
			f.slider.scripts.OnValueChanged(f.slider, 42) -- steps of 5
			assert.are.same({ 0, 0, 0, 0.4 }, got)
			f.okButton.scripts.OnClick(f.okButton)
			assert.are.same({ 0, 0, 0, 0.4 }, got)
		end)

		it("touches neither the game's popups nor its colour picker", function()
			UI:AskReload()
			local f = frames.BencepoUIColorPicker
			f.presets[2].scripts.OnClick(f.presets[2])
			f.cancelButton.scripts.OnClick(f.cancelButton)
			assert.is_nil(env.missing.StaticPopupDialogs)
			assert.is_nil(env.missing.StaticPopup_Show)
			assert.is_nil(env.missing.ColorPickerFrame)
		end)
	end)

	describe("background colour of the window look (minor 22)", function()
		local UI, env, frames, look, theme, panel, well

		local function near(want, got)
			for i = 1, 3 do assert.is_true(math.abs(want[i] - got[i]) < 1e-6, ("%d: %s ~= %s"):format(i, want[i], got[i])) end
		end
		-- contrast as WCAG counts it (relative luminance, gamma 2.2)
		local function Y(c) return 0.2126 * c[1] ^ 2.2 + 0.7152 * c[2] ^ 2.2 + 0.0722 * c[3] ^ 2.2 end
		local function contrast(a, b)
			local x, y = Y(a), Y(b)
			if x < y then x, y = y, x end
			return (x + 0.05) / (y + 0.05)
		end

		before_each(function()
			local ui, _, e, fr = Load(true)
			UI, env, frames = ui, e, fr
			look = {}
			theme = UI:Theme({ 1, 0, 0, 1 }, "slate", look)
			panel = { theme.panel[1], theme.panel[2], theme.panel[3] }
			well = { theme.well[1], theme.well[2], theme.well[3] }
		end)

		it("reaches panels and wells, darker than the frame, and goes back without it", function()
			look.bg = { 0.5, 0.2, 0.1 }
			UI:SetLook(look)
			near({ 0.5, 0.2, 0.1 }, theme.bg)
			near({ 0.35, 0.14, 0.07 }, theme.panel)
			near({ 0.175, 0.07, 0.035 }, theme.well)
			look.bg = nil
			UI:SetLook(look)
			near(panel, theme.panel)
			near(well, theme.well)
		end)

		it("keeps texts and icons readable on a bright colour (minor 23, header bars minor 24)", function()
			local colours = { white = { 1, 1, 1 }, silver = { 0.780, 0.800, 0.820 }, yellow = { 1, 1, 0 },
				gold = { 0.878, 0.706, 0.353 }, red = { 1, 0, 0 }, green = { 0, 1, 0 }, cyan = { 0, 1, 1 },
				grey = { 0.5, 0.5, 0.5 } }
			for _, style in ipairs({ "logo", "slate", "graphite" }) do
				local lk = {}
				local T = UI:Theme({ 1, 0, 0, 1 }, style, lk)
				for name, c in pairs(colours) do
					lk.bg = c
					UI:SetLook(lk)
					local what = style .. " " .. name
					assert.is_true(contrast(T.text, T.panel) >= 7, what .. ": text on a panel")
					assert.is_true(contrast(T.muted, T.panel) >= 3, what .. ": icons on a panel")
					assert.is_true(contrast(T.muted, T.well) >= 4.5, what .. ": icons on a well")
					assert.is_true(contrast(T.text, T.head) >= 7, what .. ": the name on the header bar")
					assert.is_true(contrast(T.muted, T.head) >= 4.5, what .. ": icons on the header (minor 25)")
					assert.is_true(Y(T.head) <= 0.01 + 1e-9, what .. ": the header is near black")
					if Y(c) > 0.4 then -- a bright frame: wells stand out dark
						assert.is_true(contrast(T.well, T.bg) >= 4.5, what .. ": a well on the frame")
					end
				end
			end
			look.bg = { 1, 1, 0 }
			UI:SetLook(look)
			assert.is_true(theme.panel[1] > 0 and theme.panel[3] == 0) -- the hue stays
		end)

		it("solid settings windows keep the style's panel and well", function()
			local addonWin = UI:CreateWindow({ name = "Own", addon = "VendorFloor", theme = theme })
			local settings = UI:CreateWindow({ name = "Settings", addon = "VendorFloor", theme = theme, solid = true })
			local own = addonWin:Button("A", 80, function() end)
			local set = settings:Button("B", 80, function() end)
			look.bg = { 0.6, 0, 0 }
			UI:SetLook(look)
			near({ 0.42, 0, 0 }, own.bgc)
			near(panel, set.bgc)
			assert.are.same(panel, { theme.panel.base[1], theme.panel.base[2], theme.panel.base[3] })
			assert.are.same(well, { theme.well.base[1], theme.well.base[2], theme.well.base[3] })
			assert.is_nil(frames.BencepoUIColorPicker)
		end)

		it("solid settings windows keep frame lines in the style's colours (minor 23)", function()
			look.bg = { 0.8, 0, 0 } -- set before the window is built, as after a reload
			UI:SetLook(look)
			local bg = { theme.bg.base[1], theme.bg.base[2], theme.bg.base[3] }
			local settings = UI:CreateWindow({ name = "Settings", addon = "VendorFloor", theme = theme, solid = true })
			local banner = settings:Banner(80)
			near(bg, banner.bgc)
			near(bg, banner.edge) -- the banner's frame line: no red line around the top block
			assert.is_nil(settings.headBar) -- no header bar either
		end)

		it("round buttons have no disc (minor 24)", function()
			local win = UI:CreateWindow({ name = "Own", addon = "VendorFloor", theme = theme })
			local b = UI:RoundButton(win, "gear", 22)
			for _, t in ipairs(b.made) do assert.is_nil((t.tex or ""):match("circle$")) end
			assert.are.equal(2, #b.made) -- ring and icon
		end)

		it("a game close button shows only the X: light grey, accent on hover (minor 26)", function()
			local button = env.CreateFrame("Button")
			button.GetFrameLevel = function() return 5 end
			UI:SkinCloseButton(button, theme, "Art\\")
			local skin = frames.all[#frames.all]
			assert.are.equal(button, skin.parent)
			assert.are.equal(1, #skin.made) -- the X alone, no ring
			local x = skin.made[1]
			assert.are.equal("Art\\close", x.tex)
			near(theme.muted, x.vc)
			button.scripts.OnEnter(button)
			near(theme.accent, x.vc)
			button.scripts.OnLeave(button)
			near(theme.muted, x.vc)
		end)

		it("theme.head: the background colour, near black (minor 24, 25)", function()
			near({ theme.bg.base[1], theme.bg.base[2], theme.bg.base[3] }, theme.head)
			look.bg = { 0.15, 0.03, 0.03 } -- dark: taken as it is
			UI:SetLook(look)
			near({ 0.15, 0.03, 0.03 }, theme.head)
			look.bg = { 1, 1, 1 }
			UI:SetLook(look)
			assert.is_true(Y(theme.head) <= 0.01 + 1e-9)
			assert.is_true(contrast(theme.text, theme.head) >= 7)
			look.bg = nil
			UI:SetLook(look)
			near({ theme.bg.base[1], theme.bg.base[2], theme.bg.base[3] }, theme.head)
		end)

		it("windows that follow the look get a dark header fading into a background colour of their own (minor 24, 25)", function()
			local crest = UI:CreateWindow({ name = "Own", addon = "VendorFloor", theme = theme })
			local compact = UI:CreateWindow({ name = "Small", addon = "VendorFloor", theme = theme, compact = 38 })
			assert.are.equal(0, crest.headBar.ct[4]) -- no colour: nothing changes
			assert.are.equal(37, compact.headBar.h)
			assert.are.equal(24, compact.headFade.h) -- then it fades into the background colour
			assert.are.equal(36, crest.headFade.h)
			look.bg = { 1, 1, 1 }
			UI:SetLook(look) -- live, no reload
			for _, w in ipairs({ crest, compact }) do
				near(theme.head, w.headBar.ct)
				assert.is_true(math.abs(w.headBar.ct[4] - 0.97) < 1e-6)
				local g = w.headFade.grad -- dark at the top, gone at the bottom: no hard edge
				assert.are.equal("VERTICAL", g[1])
				near(theme.head, g[3])
				assert.is_true(math.abs(g[3][4] - 0.97) < 1e-6)
				assert.are.equal(0, g[2][4])
			end
			look.opacity = 0.5
			UI:SetLook(look)
			assert.is_true(math.abs(crest.headBar.ct[4] - 0.485) < 1e-6)
			look.noBg = true
			UI:SetLook(look)
			assert.are.equal(0, crest.headBar.ct[4]) -- background off: the bar goes with it
		end)

		it("UI:OnLook paints at once and again after every look change (minor 24)", function()
			local tex, seen = {}, {}
			UI:OnLook(tex, function(t) seen[#seen + 1] = { t, theme.bg[1] } end)
			assert.are.equal(1, #seen)
			look.bg = { 0.2, 0.1, 0.1 }
			UI:SetLook(look)
			assert.are.equal(2, #seen)
			assert.are.equal(tex, seen[2][1])
			assert.is_true(math.abs(seen[2][2] - 0.2) < 1e-6)
		end)

		it("a switch's knob takes a new background colour live (minor 24)", function()
			local win = UI:CreateWindow({ name = "Own", addon = "VendorFloor", theme = theme })
			local sw = win:Check(16, -60, "On", nil, function() return true end, function() end)
			look.bg = { 0.4, 0.1, 0.6 }
			UI:SetLook(look)
			near({ 0.4, 0.1, 0.6 }, sw.made[2].vc)
		end)

		it("WindowLook with noOpacity: no background colour, a saved one goes (minor 23)", function()
			local function shown(text)
				for _, o in ipairs(frames.objs) do if o.text == text then return true end end
				return false
			end
			local lk = { bg = { 1, 1, 1 } }
			local T = UI:Theme({ 1, 0, 0, 1 }, "logo", lk)
			local settings = UI:CreateWindow({ name = "Settings", addon = "VendorFloor", theme = T, solid = true })
			local sec = settings:Section("look", "Appearance", 40)
			sec:WindowLook(lk, nil, true)
			assert.is_false(shown("Background colour"))
			assert.is_true(shown("Accent colour"))
			assert.is_true(shown("Reset look"))
			assert.is_nil(lk.bg)
			assert.are.same({ T.well.base[1], T.well.base[2], T.well.base[3] }, { T.well[1], T.well[2], T.well[3] })
			assert.are.equal(84, sec.h)
			local own = { bg = { 1, 1, 1 } }
			local T2 = UI:Theme({ 1, 0, 0, 1 }, "logo", own)
			local win2 = UI:CreateWindow({ name = "Settings2", addon = "VendorFloor", theme = T2, solid = true })
			win2:Section("look", "Appearance", 40):WindowLook(own)
			assert.is_true(shown("Background colour"))
			assert.are.same({ 1, 1, 1 }, own.bg)
		end)
	end)
end)
