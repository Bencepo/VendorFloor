-- The shared settings toolkit Libs/BencepoUI (the same file in every Bencepo addon).

local wow = require("tests.helpers.wow")

-- Frames for the popups (tests/helpers/frames.lua).
local FrameMock = require("tests.helpers.frames").FrameMock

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
	it("is minor 39", function()
		local _, minor = Load()
		assert.are.equal(39, minor)
	end)

	it("SettingsApply fills an existing table in place, so controls bound to it keep working (minor 36)", function()
		local UI = Load()
		local look = { opacity = 0.5, noBg = true }
		local db = { look = look }
		UI:SettingsApply(db, { look = { opacity = 0.8 } }, { "look" })
		assert.are.equal(look, db.look)
		assert.are.same({ opacity = 0.8 }, look)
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

		it("UI:Confirm: formatted text, own labels, accept hands over the data (minor 30)", function()
			local got = {}
			local f = UI:Confirm(nil, { title = "ProfCD", text = "Forget %s?", args = { "Alt" }, accept = "Yes", cancel = "No",
				data = { name = "Alt" }, onAccept = function(d, t) got[#got + 1] = { "ok", d, t } end,
				onCancel = function(d) got[#got + 1] = { "cancel", d } end })
			assert.is_true(f.shown)
			assert.are.equal("Forget Alt?", f.text.text)
			assert.are.equal("ProfCD", f.title.text)
			assert.are.equal("Yes", f.okButton.text)
			assert.are.equal("No", f.cancelButton.text)
			assert.is_false(f.well.shown)
			f.okButton.scripts.OnClick(f.okButton)
			assert.is_false(f.shown)
			assert.are.same({ { "ok", { name = "Alt" }, nil } }, got)
			assert.truthy(table.concat(env.UISpecialFrames, " "):find(f.name or "BencepoUIConfirm1", 1, true))
		end)

		it("UI:Confirm: cancel, the x and Escape cancel once; no callback after accept (minor 30)", function()
			local cancels, accepts = 0, 0
			local o = { text = "Unlink?", data = 7, onAccept = function() accepts = accepts + 1 end,
				onCancel = function(d) assert.are.equal(7, d) cancels = cancels + 1 end }
			local f = UI:Confirm(nil, o)
			f.cancelButton.scripts.OnClick(f.cancelButton)
			assert.are.equal(1, cancels)
			f = UI:Confirm(nil, o)
			f:Hide() -- Escape through UISpecialFrames
			assert.are.equal(2, cancels)
			f = UI:Confirm(nil, o)
			f.okButton.scripts.OnClick(f.okButton)
			f:Hide()
			assert.are.equal(2, cancels)
			assert.are.equal(1, accepts)
		end)

		it("UI:Confirm: an edit box with its default; Enter accepts with the text, Escape cancels (minor 30)", function()
			local text, cancels = nil, 0
			local f = UI:Confirm(nil, { text = "Name of the character:", edit = { default = "Bob", max = 12 },
				onAccept = function(_, t) text = t end, onCancel = function() cancels = cancels + 1 end })
			assert.is_true(f.well.shown)
			assert.are.equal("Bob", f.eb.text)
			f.eb.text = "Alice"
			f.eb.scripts.OnEnterPressed(f.eb)
			assert.are.equal("Alice", text)
			assert.is_false(f.shown)
			f = UI:Confirm(nil, { text = "Again", edit = {}, onCancel = function() cancels = cancels + 1 end })
			assert.are.equal("", f.eb.text)
			f.eb.scripts.OnEscapePressed(f.eb)
			assert.are.equal(1, cancels)
			assert.is_false(f.shown)
		end)

		it("UI:Confirm: the same key takes the open one's place, other questions open alongside (minor 30)", function()
			local cancels = 0
			local function ask(key, who)
				return UI:Confirm(nil, { key = key, text = who, onCancel = function() cancels = cancels + 1 end })
			end
			local a = ask("link", "A")
			local b = ask("link", "B")
			assert.are.equal(a, b)
			assert.are.equal("B", a.text.text)
			assert.are.equal(0, cancels)
			local c = ask("forget", "C")
			assert.are_not.equal(a, c)
			assert.is_true(a.shown and c.shown)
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
			assert.is_nil(look.accent) -- Cancel: none picked, as before (minor 36)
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
			assert.are.equal(24, crest.headFade.h) -- no tabs, no compact: the compact header (minor 39)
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

		it("the header shade lies above the backdrop's centre (BACKGROUND 0), the glow above it (minor 27)", function()
			for _, compact in ipairs({ false, 38 }) do
				local w = UI:CreateWindow({ name = "Own", addon = "VendorFloor", theme = theme, compact = compact or nil })
				for _, t in ipairs({ w.headBar, w.headFade }) do
					assert.are.equal("BACKGROUND", t.layer)
					assert.is_true(t.sub > 0)
				end
				local glow
				for _, t in ipairs(w.made) do if t.tex and t.tex:match("glow$") then glow = t end end
				assert.is_true(glow.sub > w.headBar.sub)
			end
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

	describe("Edit Mode (minor 27)", function()
		local UI, env, frames, events, manager

		before_each(function()
			local ui, _, e, fr = Load(true)
			UI, env, frames = ui, e, fr
			events = {}
			manager = { snap = true, active = false, registeredSystemFrames = {} }
			function manager:IsSnapEnabled() return self.snap end
			function manager:IsEditModeActive() return self.active end
			env.EditModeManagerFrame = manager
			env.hooksecurefunc = function() end
			env.EventRegistry = { RegisterCallback = function(_, name, fn) events[name] = fn end }
			env.InCombatLockdown = function() return false end
			-- a screen of 1000 x 600 at scale 1
			env.UIParent.GetWidth = function() return 1000 end
			env.UIParent.GetHeight = function() return 600 end
			env.UIParent.GetEffectiveScale = function() return 1 end
		end)

		-- a frame of 100 x 40 whose top left is at x, y (bottom-left origin), as after a drag
		local function Frame(x, y)
			local f = env.CreateFrame("Frame", nil, env.UIParent)
			f.x, f.y = x, y
			function f.GetLeft(o) return o.x end
			function f.GetRight(o) return o.x + 100 end
			function f.GetTop(o) return o.y end
			function f.GetBottom(o) return o.y - 40 end
			function f.GetEffectiveScale() return 1 end
			function f.GetFrameLevel() return 5 end
			function f.IsMovable() return true end
			function f.StartMoving(o) o.moving = true end
			function f.StopMovingOrSizing(o) o.moving = false end
			function f.SetPoint(o, ...) o.point = { ... } end
			return f
		end

		local function Drag(h)
			h.mover.scripts.OnDragStart(h.mover)
			h.mover.scripts.OnDragStop(h.mover)
		end

		it("shows a named mover while Edit Mode is open, and calls the addon on enter and exit", function()
			local log = {}
			local f = Frame(100, 300)
			local h = UI:EditMode(f, { addon = "TrinketDock", onEnter = function() log[#log + 1] = "enter" end,
				onExit = function() log[#log + 1] = "exit" end })
			assert.is_false(h.mover.shown)
			assert.are.equal("TrinketDock", h.mover.label.text)
			events["EditMode.Enter"]()
			assert.is_true(h.mover.shown)
			events["EditMode.Exit"]()
			assert.is_false(h.mover.shown)
			assert.are.same({ "enter", "exit" }, log)
		end)

		it("no mover when onEnter says there is nothing to place", function()
			local h = UI:EditMode(Frame(100, 300), { addon = "SwingCast", onEnter = function() return false end })
			events["EditMode.Enter"]()
			assert.is_false(h.mover.shown)
		end)

		it("a frame made while Edit Mode is open shows its mover at once", function()
			manager.active = true
			local h = UI:EditMode(Frame(100, 300), { addon = "Bonanza", label = "Bonanza: card" })
			assert.is_true(h.mover.shown)
			assert.are.equal("Bonanza: card", h.mover.label.text)
		end)

		it("a drag moves the frame and anchors it by its top left; Snap puts it on the screen's centre line", function()
			local moved
			local f = Frame(445, 320) -- centre 495, 300: 5 px off the vertical centre line, on the other
			local h = UI:EditMode(f, { addon = "SwingCast", onMoved = function(fr, edge) moved = { fr, edge } end })
			events["EditMode.Enter"]()
			Drag(h)
			assert.are.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 450, 320 }, f.point)
			assert.are.equal(f, moved[1])
			assert.is_nil(moved[2])
			manager.snap = false
			Drag(h)
			assert.are.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 445, 320 }, f.point)
		end)

		it("snaps flush to the game's Edit Mode frames and tells which edge", function()
			local other = Frame(700, 200)
			function other.IsVisible() return true end
			manager.registeredSystemFrames = { other }
			local moved
			local f = Frame(705, 248) -- 8 px above the other frame's top (200)
			local h = UI:EditMode(f, { addon = "Bonanza", onMoved = function(_, edge) moved = edge end })
			events["EditMode.Enter"]()
			Drag(h)
			assert.are.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 700, 240 }, f.point)
			assert.are.equal("BOTTOM", moved)
		end)

		it("snaps to Edit Mode's grid while it is shown", function()
			manager.Grid = { gridSpacing = 100 }
			function manager.Grid.IsShown() return true end
			function manager.Grid.GetCenter() return 500, 300 end
			function manager.Grid.GetEffectiveScale() return 1 end
			function manager.Grid.GetWidth() return 1000 end
			function manager.Grid.GetHeight() return 600 end
			local f = Frame(193, 397) -- left 7 px off the line at 200, top 3 px off the line at 400
			local h = UI:EditMode(f, { addon = "ProcFlare" })
			events["EditMode.Enter"]()
			Drag(h)
			assert.are.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 200, 400 }, f.point)
		end)

		it("UI:Snap snaps a frame moved by the addon itself, also outside Edit Mode", function()
			local f = Frame(445, 320)
			assert.is_nil(UI:Snap(f))
			assert.are.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 450, 320 }, f.point)
			manager.snap = false
			f.x = 445
			UI:Snap(f)
			assert.are.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 445, 320 }, f.point)
		end)

		it("frames snapped by UI:Snap are targets for each other while shown", function()
			local a = Frame(700, 200)
			function a.IsVisible() return true end
			UI:Snap(a)
			assert.are.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 700, 200 }, a.point)
			local b = Frame(705, 248)
			assert.are.equal("BOTTOM", UI:Snap(b))
			assert.are.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 700, 240 }, b.point)
			function a.IsVisible() return false end
			b.x, b.y = 705, 248
			assert.is_nil(UI:Snap(b))
			assert.are.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 705, 248 }, b.point)
		end)

		it("snaps to the grid outside Edit Mode too, where the grid has no position of its own", function()
			manager.Grid = { gridSpacing = 100 }
			function manager.Grid.IsShown() return true end
			function manager.Grid.GetCenter() return nil end
			function manager.Grid.GetEffectiveScale() return 1 end
			local f = Frame(193, 397)
			UI:Snap(f)
			assert.are.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 200, 400 }, f.point)
		end)

		it("h:StartDrag and h:StopDrag drag like the mover (for more handles of the addon)", function()
			local moved
			local f = Frame(445, 320)
			local h = UI:EditMode(f, { addon = "ProcFlare", onMoved = function() moved = true end })
			events["EditMode.Enter"]()
			h:StartDrag()
			assert.is_true(f.moving)
			h:StopDrag()
			assert.is_false(f.moving)
			assert.is_true(moved)
			assert.are.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 450, 320 }, f.point)
		end)

		it("does nothing in combat", function()
			local f = Frame(445, 300)
			local h = UI:EditMode(f, { addon = "ProcFlare" })
			events["EditMode.Enter"]()
			env.InCombatLockdown = function() return true end
			Drag(h)
			assert.is_nil(f.point)
			assert.is_nil(f.moving)
		end)

		it("a click selects it and opens the frame's own size; Edit Mode's end closes it", function()
			local size = 100
			local f = Frame(100, 300)
			local h = UI:EditMode(f, { addon = "ProcFlare", sliders = {
				{ "Size", 50, 200, 10, function() return size end, function(v) size = v end } } })
			events["EditMode.Enter"]()
			h.mover.scripts.OnMouseUp(h.mover, "LeftButton")
			assert.is_true(h.panel.shown)
			assert.are.same({ 1, 0.82, 0, 1 }, h.mover.edge) -- selected: Edit Mode's yellow
			local slider
			for _, o in ipairs(frames.all) do if o.parent == h.panel and o.scripts.OnValueChanged then slider = o end end
			slider.scripts.OnValueChanged(slider, 150)
			assert.are.equal(150, size)
			events["EditMode.Exit"]()
			assert.is_false(h.panel.shown)
			assert.are.same({ 0.35, 0.65, 1, 1 }, h.mover.edge)
		end)

		it("choices are dropdown rows above the sliders; a choice refreshes the sliders (minor 29)", function()
			local size, preset = 100, "big"
			local sizes = { small = 60, big = 160 }
			local f = Frame(100, 300)
			local h = UI:EditMode(f, { addon = "SwingCast",
				choices = { { "Preset", { { "small", "Small" }, { "big", "Big" } },
					function() return preset end,
					function(v) preset, size = v, sizes[v] end, nil, "Custom" } },
				sliders = { { "Size", 50, 200, 10, function() return size end, function(v) size, preset = v, nil end } } })
			events["EditMode.Enter"]()
			h.mover.scripts.OnMouseUp(h.mover, "LeftButton")
			assert.is_true(h.panel.shown)
			-- one dropdown row (48) above the slider (46)
			assert.are.equal(34 + 14 + 48 + 46, h.panel.h)
			local drop, slider
			for _, o in ipairs(frames.all) do
				if o.parent == h.panel and o.scripts.OnValueChanged then slider = o end
				if o.parent == h.panel and o.scripts.OnClick and o.made and o.made[1].text == "Big" then drop = o end
			end
			assert.is_truthy(drop)
			-- pick "Small" from the open list: the slider shows the preset's size
			drop.scripts.OnClick(drop)
			local row
			for _, o in ipairs(frames.all) do if o.value == "small" and o.scripts.OnClick then row = o end end
			row.scripts.OnClick(row)
			assert.are.equal("small", preset)
			assert.are.equal("Small", drop.made[1].text)
			assert.are.equal("60", slider.made[1].text)
			-- a size of its own matches no preset: the caller's text
			slider.scripts.OnValueChanged(slider, 120)
			h.panel:Refresh()
			assert.are.equal("Custom", drop.made[1].text)
		end)

		it("h:Refresh redraws an open panel from its get functions (minor 30)", function()
			local size = 100
			local h = UI:EditMode(Frame(100, 300), { addon = "SwingCast", sliders = {
				{ "Size", 50, 200, 10, function() return size end, function(v) size = v end } } })
			h:Refresh() -- no panel yet: nothing to do
			events["EditMode.Enter"]()
			h.mover.scripts.OnMouseUp(h.mover, "LeftButton")
			local slider
			for _, o in ipairs(frames.all) do if o.parent == h.panel and o.scripts.OnValueChanged then slider = o end end
			size = 170
			h:Refresh()
			assert.are.equal("170", slider.made[1].text)
		end)

		it("without choices the panel is as before: sliders only, same height (minor 29)", function()
			local h = UI:EditMode(Frame(100, 300), { addon = "ProcFlare", sliders = {
				{ "Size", 50, 200, 10, function() return 100 end, function() end } } })
			events["EditMode.Enter"]()
			h.mover.scripts.OnMouseUp(h.mover, "LeftButton")
			assert.are.equal(34 + 14 + 46, h.panel.h)
		end)

		it("without sliders a click selects it, no panel", function()
			local h = UI:EditMode(Frame(100, 300), { addon = "VendorFloor" })
			events["EditMode.Enter"]()
			h.mover.scripts.OnMouseUp(h.mover, "LeftButton")
			assert.is_nil(h.panel)
		end)
	end)

	describe("auction house tabs and window (minor 28)", function()
		local UI, env, hooks

		before_each(function()
			local ui, _, e = Load(true)
			UI, env = ui, e
			hooks = {}
			env.hooksecurefunc = function(name, fn) hooks[name] = fn end
			env.InCombatLockdown = function() return false end
			env.PanelTemplates_SelectTab = function() end
			env.UpdateUIPanelPositions = function() end
			env.UIParent.GetEffectiveScale = function() return 1 end
			env.time = function() return 100 end
		end)

		local function Tab(selected)
			local tab = env.CreateFrame("Button")
			tab.Text = env.CreateFrame("Frame")
			function tab.Text.SetPoint(o, ...) o.point = { ... } end
			tab.LeftActive = env.CreateFrame("Frame")
			tab.LeftActive.shown = selected
			function tab.GetRegions() return end
			return tab
		end

		it("keeps the tab text centred while skinned, and puts the game's offsets back", function()
			local sel, other = Tab(true), Tab(false)
			env.AuctionHouseFrame = { Tabs = { sel, other } }
			UI:SkinAHTabs({ bg = { 0, 0, 0 }, panel = { 0, 0, 0 }, line = { 0, 0, 0 }, accent = { 1, 1, 1 } }, sel)
			assert.are.same({ "CENTER", sel, "CENTER", 0, 0 }, sel.Text.point)
			-- the game selects the tab again and moves the text down: the hook centres it
			sel.Text:SetPoint("CENTER", sel, "CENTER", 0, -3)
			hooks.PanelTemplates_SelectTab(sel)
			assert.are.same({ "CENTER", sel, "CENTER", 0, 0 }, sel.Text.point)
			UI:UnskinAHTabs()
			assert.are.same({ "CENTER", sel, "CENTER", 0, -3 }, sel.Text.point)
			assert.are.same({ "CENTER", other, "CENTER", 0, 2 }, other.Text.point)
			-- not skinned: the hook leaves the game's offset alone
			hooks.PanelTemplates_DeselectTab(other)
			assert.are.same({ "CENTER", other, "CENTER", 0, 2 }, other.Text.point)
		end)

		-- the auction house, 800 x 500, placed by the game at its top left 36, 484 (bottom-left origin)
		local function AH()
			local f = env.CreateFrame("Frame", "AuctionHouseFrame", env.UIParent)
			f.l, f.t = 36, 484
			f.point = { "TOPLEFT", "UIParent", "TOPLEFT", 36, -116 }
			function f.GetLeft(o) return o.l end
			function f.GetRight(o) return o.l + 800 end
			function f.GetTop(o) return o.t end
			function f.GetBottom(o) return o.t - 500 end
			function f.GetEffectiveScale() return 1 end
			function f.GetPoint(o) return (table.unpack or unpack)(o.point) end
			function f.SetPoint(o, ...)
				o.point = { ... }
				if o.point[3] == "BOTTOMLEFT" then o.l, o.t = o.point[4], o.point[5] end
			end
			function f.IsMovable(o) return o.movable end
			function f.SetMovable(o, v) o.movable = v end
			function f.StartMoving(o) o.moving = true end
			function f.StopMovingOrSizing(o) o.moving = false end
			function f.GetFrameLevel() return 1 end
			env.AuctionHouseFrame = f
			return f
		end

		-- the game places the auction house (its panel manager), then our hook runs
		local function GamePlaces(f)
			f.point, f.l, f.t = { "TOPLEFT", "UIParent", "TOPLEFT", 36, -116 }, 36, 484
			hooks.UpdateUIPanelPositions(f)
		end

		it("a drag saves the spot for every registered addon, and the game's placing is undone", function()
			local f = AH()
			local vf, ts = {}, {}
			UI:AHMovable(vf, "ahPos")
			UI:AHMovable(ts, "ahPos")
			UI:AHStartDrag()
			assert.is_true(f.moving)
			f.l, f.t = 203, 397 -- dropped there; Snap is off (no Edit Mode)
			UI:AHStopDrag()
			assert.are.same({ x = 203, y = 397, t = 100 }, vf.ahPos)
			assert.are.same(vf.ahPos, ts.ahPos)
			GamePlaces(f)
			assert.are.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 203, 397 }, f.point)
		end)

		it("the newest save wins, also for an addon registered later", function()
			AH()
			local old, new = { ahPos = { x = 10, y = 400, t = 50 } }, { ahPos = { x = 300, y = 450, t = 90 } }
			UI:AHMovable(old, "ahPos")
			UI:AHMovable(new, "ahPos")
			assert.are.same({ x = 300, y = 450, t = 90 }, old.ahPos)
		end)

		it("right-click on a handle puts it back at the game's place, for every addon", function()
			local f = AH()
			local vf, ts = { ahPos = { x = 203, y = 397, t = 90 } }, {}
			UI:AHMovable(vf, "ahPos")
			UI:AHMovable(ts, "ahPos")
			GamePlaces(f)
			assert.are.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 203, 397 }, f.point)
			local head = UI:AHHandle(env.CreateFrame("Frame"))
			head.scripts.OnMouseUp(head, "RightButton")
			assert.are.same({ "TOPLEFT", "UIParent", "TOPLEFT", 36, -116 }, f.point)
			assert.is_true(vf.ahPos.reset)
			assert.is_true(ts.ahPos.reset)
			GamePlaces(f)
			assert.are.same({ "TOPLEFT", "UIParent", "TOPLEFT", 36, -116 }, f.point)
		end)

		it("stays where it is dropped, also with Edit Mode's Snap on (minor 32)", function()
			local f = AH()
			local vf = {}
			UI:AHMovable(vf, "ahPos")
			local snapped = 0
			UI.Snap = function() snapped = snapped + 1 end
			UI:AHStartDrag()
			f.l, f.t = 211, 401
			UI:AHStopDrag()
			assert.are.equal(0, snapped)
			assert.are.same({ x = 211, y = 401, t = 100 }, vf.ahPos)
		end)

		it("does nothing in combat", function()
			local f = AH()
			local vf = { ahPos = { x = 203, y = 397, t = 90 } }
			UI:AHMovable(vf, "ahPos")
			env.InCombatLockdown = function() return true end
			UI:AHStartDrag()
			assert.is_nil(f.moving)
			GamePlaces(f)
			assert.are.same({ "TOPLEFT", "UIParent", "TOPLEFT", 36, -116 }, f.point)
		end)
	end)
	describe("toasts (minor 31)", function()
		local UI, env, played

		before_each(function()
			local ui, _, e = Load(true)
			UI, env = ui, e
			played = {}
			UI.PlaySound = function(_, pick) played[#played + 1] = pick end
			env.InCombatLockdown = function() return false end
			env.hooksecurefunc = function() end
			env.EventRegistry = { RegisterCallback = function() end }
			env.EditModeManagerFrame = { IsEditModeActive = function() return false end }
			local make = env.CreateFrame
			env.CreateFrame = function(...)
				local f = make(...)
				f.GetFrameLevel = function() return 1 end
				return f
			end
		end)

		local function click(f, button) f.scripts.OnMouseUp(f, button or "LeftButton") end

		it("shows title, coloured lines, icon and plays its sound", function()
			local f = UI:Toast(nil, { addon = "ProfCD", title = "Cooldowns ready", icon = 136243, sound = "kit:UI_BNET_TOAST",
				lines = { "Alchemy: Transmute", { "Tailoring: Mooncloth", 1, 0, 0 } } })
			assert.is_true(f:IsShown())
			assert.are.equal("Cooldowns ready", f.title.text)
			assert.are.equal("Alchemy: Transmute\n|cffff0000Tailoring: Mooncloth|r", f.body.text)
			assert.is_true(f.icon:IsShown())
			assert.are.equal(136243, f.icon.tex)
			assert.are.same({ "kit:UI_BNET_TOAST" }, played)
			-- one plain line, no icon
			local g = UI:Toast(nil, { addon = "ProfCD", title = "Done", text = "Ready" })
			assert.are.equal("Ready", g.body.text)
			assert.is_false(g.icon:IsShown())
			assert.is_nil(UI:Toast(nil, { title = "no addon" }))
		end)

		it("caps the lines at maxLines and ends with +N more", function()
			local lines = {}
			for i = 1, 15 do lines[i] = "cd " .. i end
			local f = UI:Toast(nil, { addon = "ProfCD", title = "Digest", lines = lines })
			local shown = {}
			for l in (f.body.text .. "\n"):gmatch("(.-)\n") do shown[#shown + 1] = l end
			assert.are.equal(8, #shown)
			assert.are.equal("cd 7", shown[7])
			assert.are.equal("+8 more", shown[8])
			f = UI:Toast(nil, { addon = "ProfCD", title = "Digest", lines = lines, maxLines = 15 })
			assert.is_nil(f.body.text:find("more", 1, true))
			f = UI:Toast(nil, { addon = "ProfCD", title = "Digest", lines = lines, maxLines = 3, more = "und %d weitere" })
			assert.are.equal("cd 1\ncd 2\nund 13 weitere", f.body.text)
		end)

		it("a left click runs onClick and closes; true keeps it; a right click only closes", function()
			local log = {}
			local o = { addon = "ProfCD", title = "x", data = "Alt",
				onClick = function(data, button) log[#log + 1] = data .. button end,
				onClose = function(data) log[#log + 1] = "close " .. data end }
			local f = UI:Toast(nil, o)
			click(f)
			assert.is_false(f:IsShown())
			assert.are.same({ "AltLeftButton", "close Alt" }, log)
			log = {}
			o.onClick = function() log[#log + 1] = "kept" return true end
			f = UI:Toast(nil, o)
			click(f)
			assert.is_true(f:IsShown())
			click(f, "RightButton")
			assert.is_false(f:IsShown())
			assert.are.same({ "kept", "close Alt" }, log)
		end)

		it("goes after its duration, not while the mouse is over it; 0 stays", function()
			local f = UI:Toast(nil, { addon = "ProfCD", title = "x", duration = 5 })
			f.scripts.OnEnter(f)
			f.scripts.OnUpdate(f, 10)
			assert.is_true(f:IsShown())
			f.scripts.OnLeave(f)
			f.scripts.OnUpdate(f, 4.8)
			assert.is_true(f:IsShown()) -- fading
			f.scripts.OnUpdate(f, 0.3)
			assert.is_false(f:IsShown())
			local g = UI:Toast(nil, { addon = "ProfCD", title = "y", duration = 0 })
			g.scripts.OnUpdate(g, 1000)
			assert.is_true(g:IsShown())
			-- the default is 8 seconds
			local h = UI:Toast(nil, { addon = "ProfCD", title = "z" })
			h.scripts.OnUpdate(h, 7.9)
			assert.is_true(h:IsShown())
			h.scripts.OnUpdate(h, 0.2)
			assert.is_false(h:IsShown())
		end)

		it("shows at most 4 per addon; more wait and follow; CloseToasts ends them all", function()
			local closes = 0
			local shown = {}
			for i = 1, 6 do
				shown[i] = UI:Toast(nil, { addon = "ProfCD", title = "t" .. i, duration = 0, onClose = function() closes = closes + 1 end })
			end
			assert.is_nil(shown[5])
			local list, waiting = UI:Toasts("ProfCD")
			assert.are.equal(4, #list)
			assert.are.equal(2, waiting)
			-- another addon has its own four
			assert.truthy(UI:Toast(nil, { addon = "VendorFloor", title = "v" }))
			UI:CloseToast(shown[2])
			list, waiting = UI:Toasts("ProfCD")
			assert.are.equal(4, #list)
			assert.are.equal(1, waiting)
			assert.are.equal("t5", list[4].title.text)
			UI:CloseToasts("ProfCD")
			list, waiting = UI:Toasts("ProfCD")
			assert.are.equal(0, #list)
			assert.are.equal(0, waiting)
			assert.are.equal(5, closes) -- t1 to t5; t6 went without showing
			assert.are.equal(1, #(UI:Toasts("VendorFloor")))
		end)

		it("the same key takes the shown or waiting one's place", function()
			local closes = 0
			local a = UI:Toast(nil, { addon = "ProfCD", key = "digest", title = "old", duration = 0, onClose = function() closes = closes + 1 end })
			UI:Toast(nil, { addon = "ProfCD", title = "other", duration = 0 })
			local b = UI:Toast(nil, { addon = "ProfCD", key = "digest", title = "new", duration = 0 })
			local list = UI:Toasts("ProfCD")
			assert.are.equal(2, #list)
			assert.are.equal(b, list[1])
			assert.are.equal("new", list[1].title.text)
			assert.are.equal(0, closes)
			assert.truthy(a) -- its frame may be reused for b
			for i = 1, 2 do UI:Toast(nil, { addon = "ProfCD", title = "fill" .. i, duration = 0 }) end
			UI:Toast(nil, { addon = "ProfCD", key = "late", title = "late 1", duration = 0 })
			UI:Toast(nil, { addon = "ProfCD", key = "late", title = "late 2", duration = 0 })
			local _, waiting = UI:Toasts("ProfCD")
			assert.are.equal(1, waiting)
			UI:CloseToast(list[1])
			assert.are.equal("late 2", UI:Toasts("ProfCD")[4].title.text)
		end)

		it("each addon's anchor is moved in Edit Mode and kept in its saved variables", function()
			local db = { toastPos = { 120, 500 } }
			local a = UI:ToastAnchor({ addon = "ProfCD", db = db, key = "toastPos" })
			assert.are.equal(a, UI:ToastAnchor({ addon = "ProfCD" }))
			assert.are.equal("ProfCD: toasts", a.edit.mover.label.text)
			a.GetLeft = function() return 300.4 end
			a.GetTop = function() return 420.6 end
			a.edit.o.onMoved(a)
			assert.are.same({ 300, 421 }, db.toastPos)
			-- shown in Edit Mode as a sample, hidden after it
			a.edit.o.onEnter()
			assert.is_true(a:IsShown())
			a.edit.o.onExit()
			assert.is_false(a:IsShown())
		end)
	end)

	describe("errors (minor 32)", function()
		local UI, env, handler, prev, regs, combat, now

		before_each(function()
			local ui, _, e = Load(true)
			UI, env = ui, e
			handler, prev, regs, combat, now = nil, {}, {}, false, 1000
			env.issecretvalue = false
			env.BugGrabber = false
			env.GetTime = function() return now end
			env.InCombatLockdown = function() return combat end
			env.time = function() return 500 end
			env.C_AddOns = { GetAddOnMetadata = function(a) return a == "VendorFloor" and "2.0.1" or "1.0" end }
			env.GetBuildInfo = function() return "12.0.7", "65000", "", 120007 end
			env.GetLocale = function() return "enGB" end
			env.debugstack = function() return "Interface/AddOns/Other/x.lua:1: in function <x>" end
			env.geterrorhandler = function() return function(msg) prev[#prev + 1] = msg end end
			env.seterrorhandler = function(fn) handler = fn end
			env.EventRegistry = { RegisterCallback = function(_, ev, fn) regs[ev] = fn end }
		end)

		local VF = "Interface/AddOns/VendorFloor/Sell.lua:12: attempt to index a nil value"

		it("keeps the addon's own errors, counted, and passes every error on", function()
			local sv = {}
			UI:CatchErrors("VendorFloor", sv)
			handler(VF)
			handler(VF)
			handler("Interface/AddOns/Other/a.lua:3: boom")
			assert.are.same({ VF, VF, "Interface/AddOns/Other/a.lua:3: boom" }, prev)
			assert.are.equal(1, #sv.errors)
			assert.are.equal(2, sv.errors[1].n)
			assert.are.equal("2.0.1", sv.errors[1].ver)
		end)

		it("finds the addon in the stack, and a path into Libs/ only when nothing else follows", function()
			local vf, pf = {}, {}
			UI:CatchErrors("VendorFloor", vf)
			UI:CatchErrors("ProcFlare", pf)
			env.debugstack = function()
				return "Interface\\AddOns\\ProcFlare\\Libs\\BencepoUI\\BencepoUI.lua:5: in function <x>\n"
					.. "Interface\\AddOns\\VendorFloor\\Window.lua:9: in function <y>"
			end
			handler("bad argument #1 to 'SetPoint'")
			assert.are.equal(1, #vf.errors)
			assert.are.equal(0, #pf.errors)
			env.debugstack = function() return "Interface/AddOns/ProcFlare/Libs/BencepoUI/BencepoUI.lua:5: in x" end
			handler("another")
			assert.are.equal(1, #pf.errors)
		end)

		it("keeps the last 10 distinct ones, newest first", function()
			local sv = {}
			UI:CatchErrors("VendorFloor", sv)
			for i = 1, 12 do
				now = now + 1
				handler("Interface/AddOns/VendorFloor/a.lua:" .. i .. ": e")
			end
			assert.are.equal(10, #sv.errors)
			assert.truthy(sv.errors[1].msg:find(":12:", 1, true))
			now = now + 1
			handler("Interface/AddOns/VendorFloor/a.lua:5: e")
			assert.truthy(sv.errors[1].msg:find(":5:", 1, true))
			assert.are.equal(10, #sv.errors)
		end)

		it("stops catching above 10 errors a second, but still passes them on", function()
			local sv = {}
			UI:CatchErrors("VendorFloor", sv)
			for i = 1, 15 do handler("Interface/AddOns/VendorFloor/a.lua:" .. i .. ": e") end
			assert.are.equal(10, #sv.errors)
			assert.are.equal(15, #prev)
		end)

		it("never reads a secret value", function()
			local sv = {}
			UI:CatchErrors("VendorFloor", sv)
			env.issecretvalue = function(v) return v == VF end
			handler(VF)
			assert.are.equal(0, #sv.errors)
			assert.are.same({ VF }, prev)
		end)

		it("tells the addon once per session, after combat", function()
			local sv, told = {}, {}
			UI:CatchErrors("VendorFloor", sv, { onError = function(e, first) told[#told + 1] = { e.msg, first } end })
			combat = true
			handler(VF)
			assert.are.equal(0, #told)
			combat = false
			UI.errState.frame.scripts.OnEvent(UI.errState.frame, "PLAYER_REGEN_ENABLED")
			handler(VF)
			assert.are.same({ { VF, true }, { VF, false } }, told)
		end)

		it("with BugGrabber: its callback, not a handler of ours", function()
			local sv = {}
			local objs = { ["table: 1"] = { message = VF, stack = "Interface/AddOns/VendorFloor/Sell.lua:12: in x" } }
			env.BugGrabber = { GetErrorByID = function(_, id) return objs[id] end }
			UI:CatchErrors("VendorFloor", sv)
			assert.is_nil(handler)
			regs["BugGrabber.BugGrabbed"](nil, "table: 1")
			assert.are.equal(1, #sv.errors)
			assert.are.equal(VF, sv.errors[1].msg)
		end)

		it("ADDON_ACTION_BLOCKED for the addon is kept (without BugGrabber)", function()
			local sv = {}
			UI:CatchErrors("VendorFloor", sv)
			local f = UI.errState.frame
			f.scripts.OnEvent(f, "ADDON_ACTION_BLOCKED", "VendorFloor", "PlaceAuctionBid()")
			f.scripts.OnEvent(f, "ADDON_ACTION_BLOCKED", "Other", "CastSpell()")
			assert.are.equal(1, #sv.errors)
			assert.truthy(sv.errors[1].msg:find("PlaceAuctionBid", 1, true))
		end)

		it("each error keeps the last 15 steps; the report shows versions, errors and steps", function()
			local sv = {}
			UI:CatchErrors("VendorFloor", sv)
			for i = 1, 17 do UI:Trail("VendorFloor", "step " .. i) end
			handler(VF)
			handler(VF)
			local e = sv.errors[1]
			assert.are.equal(15, #e.trail)
			assert.truthy(e.trail[1]:find("step 3$"))
			local r = UI:ErrorReport("VendorFloor")
			assert.truthy(r:find("VendorFloor 2.0.1", 1, true))
			assert.truthy(r:find("WoW 12.0.7 (65000, 120007), enGB", 1, true))
			assert.truthy(r:find("x2, last", 1, true))
			assert.truthy(r:find(VF, 1, true))
			assert.truthy(r:find("step 17", 1, true))
			UI:ClearErrors("VendorFloor")
			assert.are.equal(0, #sv.errors)
			assert.truthy(UI:ErrorReport("VendorFloor"):find("No errors caught", 1, true))
		end)
	end)

	describe("what's new and settings strings (minor 32)", function()
		local UI, env

		before_each(function()
			local ui, _, e = Load()
			UI, env = ui, e
			env.C_EncodingUtil = false
		end)

		it("what's new: not on the first run, once per version, never in a dev checkout", function()
			local v = "2.0.1"
			env.C_AddOns = { GetAddOnMetadata = function() return v end }
			local sv = {}
			assert.is_false(UI:WhatsNewDue("VendorFloor", sv))
			assert.is_false(UI:WhatsNewDue("VendorFloor", sv))
			v = "2.0.2"
			assert.is_true(UI:WhatsNewDue("VendorFloor", sv))
			assert.is_false(UI:WhatsNewDue("VendorFloor", sv))
			v = "@project-version@"
			assert.is_false(UI:WhatsNewDue("VendorFloor", sv))
			assert.are.equal("2.0.2", sv.whatsNewSeen)
		end)

		local data = { on = true, off = false, n = 12.5, neg = -3, name = "a:b \"c\"\n|cff00ff00x|r",
			list = { 1, 2, { deep = "yes" } }, [7] = "seven" }

		it("the plain string goes there and back, with prefix and checksum", function()
			local s = UI:Export("VendorFloor", data, 2)
			assert.truthy(s:match("^BUI1:VendorFloor:s[%w%+/=]+:%x%x%x%x%x%x%x%x$"))
			local back, ver = UI:Import("VendorFloor", "  " .. s:sub(1, 20) .. "\n" .. s:sub(21) .. " ", 2)
			assert.are.same(data, back)
			assert.are.equal(2, ver)
		end)

		it("refuses other addons, newer formats, damaged and empty strings", function()
			local s = UI:Export("VendorFloor", data, 3)
			assert.are.same({ nil, "newer", 3 }, { UI:Import("VendorFloor", s, 2) })
			local t = UI:Export("TrinketDock", data, 1)
			assert.are.same({ nil, "foreign", "TrinketDock" }, { UI:Import("VendorFloor", t, 2) })
			local body = s:match("^BUI1:VendorFloor:(.-):")
			local bad = s:gsub(body, body:sub(1, 10) .. (body:sub(11, 11) == "A" and "B" or "A") .. body:sub(12), 1)
			assert.are.equal("broken", select(2, UI:Import("VendorFloor", bad, 3)))
			assert.are.equal("broken", select(2, UI:Import("VendorFloor", "hello", 3)))
			assert.are.equal("empty", select(2, UI:Import("VendorFloor", " \n", 3)))
		end)

		it("uses C_EncodingUtil where the client has it", function()
			local calls = 0
			env.C_EncodingUtil = {
				SerializeCBOR = function(v) calls = calls + 1; return v end,
				DeserializeCBOR = function(v) return v end,
				CompressString = function(v) return v end,
				DecompressString = function(v) return v end,
				EncodeBase64 = function() return "QUJD" end,
				DecodeBase64 = function() return { v = 1, a = "VendorFloor", d = { x = 1 } } end,
			}
			local s = UI:Export("VendorFloor", { x = 1 }, 1)
			assert.truthy(s:match("^BUI1:VendorFloor:cQUJD:"))
			assert.are.equal(1, calls)
			assert.are.same({ x = 1 }, (UI:Import("VendorFloor", s, 1)))
			env.C_EncodingUtil = false
			assert.are.equal("codec", select(2, UI:Import("VendorFloor", s, 1)))
		end)

		it("pick, diff and apply only the listed settings", function()
			local db = { a = 1, b = "x", list = { 1, 2 }, history = { 9 } }
			local keys = { { "a", "Size" }, "b", "list", "missing" }
			local pick = UI:SettingsPick(db, keys)
			assert.are.same({ a = 1, b = "x", list = { 1, 2 } }, pick)
			pick.list[1] = 5
			assert.are.equal(1, db.list[1])
			local new = { a = 2, b = "x", list = { 1, 2, 3 }, history = {}, missing = true }
			assert.are.same({
				{ key = "a", label = "Size", now = "1", new = "2" },
				{ key = "list", label = "list", now = "2 entries", new = "3 entries" },
				{ key = "missing", label = "missing", now = "-", new = "true" },
			}, UI:SettingsDiff(db, new, keys))
			assert.are.equal(3, UI:SettingsApply(db, { a = 2, b = 7, list = { 3 }, missing = true, history = {} }, keys))
			assert.are.same({ a = 2, b = "x", list = { 3 }, history = { 9 }, missing = true }, db)
		end)
	end)

	describe("tabs, shared windows and the popup queue (minor 33)", function()
		local UI, env, frames

		before_each(function()
			local ui, _, e, fr = Load(true)
			UI, env, frames = ui, e, fr
			env.InCombatLockdown = function() return false end
			env.UnitName = function() return "Ben" end
			env.GetRealmName = function() return "Forever" end
			env.C_AddOns = { GetAddOnMetadata = function() return "2.0.0" end }
		end)

		it("routes sections into tabs, all open, and remembers the shown tab", function()
			local db = {}
			local win = UI:CreateWindow({ name = "Tabbed", addon = "VendorFloor", tabs = true, db = db, solid = true })
			local t1 = win:Tab("a", "Alpha", "bell")
			local banner = win:Banner(40)
			local s1 = win:Section("one", "One", 60)
			local t2 = win:Tab("b", "Beta", "sound")
			local s2 = t2:Section("two", "Two", 30)
			assert.truthy(t1 and t2 and banner)
			assert.is_true(s1.open)
			assert.is_false(s2.open)
			assert.are.equal(t1, win.shownTab)
			win:SelectTab("b")
			assert.are.equal("b", db.uiTab)
			assert.is_true(s2.open)
			assert.is_false(s1.open)
			assert.are.equal(t1, win:Tab("a"))
			local footer = win:Footer({ actions = { { "Go", function() end, nil, "play", primary = true } } })
			assert.truthy(footer)
			local again = UI:CreateWindow({ name = "Tabbed2", addon = "VendorFloor", tabs = true, db = db })
			again:Tab("a", "Alpha")
			local tb = again:Tab("b", "Beta")
			assert.are.equal(tb, again.shownTab)
		end)

		it("splits a tab into pages (minor 34): sections per page, the page remembered, height per page", function()
			local db = {}
			env.UIParent.GetHeight = function() return 2000 end
			local win = UI:CreateWindow({ name = "Paged", addon = "VendorFloor", tabs = true, db = db, solid = true })
			win:Tab("a", "Alpha", "bell")
			local early = win:Section("early", "Early", 40)
			local pages = win:Tab("a"):SubTabs({ { "p1", "One", "bag" }, { "p2", "Two" }, { key = "p3", label = "Three" } })
			assert.are.equal(pages.p1, pages[1])
			assert.are.equal(pages.p3, pages[3])
			-- what the tab held goes into the first page
			assert.are.equal(pages.p1, early.page)
			local s2 = pages.p2:Section("big", "Big", 300)
			-- tab:Page picks the page for win:Section
			win:Tab("a"):Page("p3")
			local s3 = win:Section("three", "Three", 20)
			local b3 = win:Banner(10)
			assert.are.equal(pages.p3, s3.page)
			assert.are.equal(b3, pages.p3.sections[1])
			win:Tab("b", "Beta")
			local sb = win:Section("beta", "Beta", 50)
			win:SelectTab("a")
			assert.is_true(early.open)
			assert.is_false(s2.open)
			assert.is_true(win.tabs[1].switch.shown)
			win:SelectPage("a", "p2")
			assert.are.equal("p2", db.uiPage.a)
			assert.is_true(s2.open)
			assert.is_false(early.open)
			assert.is_false(sb.open)
			-- the tallest page sets the height: its sections, the switch, the chrome (no footer here)
			assert.are.equal(8 + 28 + 300 + 8 + 40 + 84 + 54 + 1, win.h)
			-- on another tab the switch hides; ShowSection finds tab and page
			win:SelectTab("b")
			assert.is_false(win.tabs[1].switch.shown)
			assert.are.equal(s3, win:ShowSection("three"))
			assert.are.equal("p3", db.uiPage.a)
			assert.is_true(s3.open)
			-- a click on a segment selects its page
			local seg
			for _, f in ipairs(frames.all) do
				if f.parent == win.tabs[1].switch and not seg then seg = f end
			end
			seg.scripts.OnClick(seg)
			assert.are.equal("p1", db.uiPage.a)
			assert.is_true(early.open)
			-- a new window opens the remembered page
			local again = UI:CreateWindow({ name = "Paged2", addon = "VendorFloor", tabs = true, db = db })
			again:Tab("a", "Alpha")
			local p = again:Tab("a"):SubTabs({ { "p1", "One" }, { "p2", "Two" }, { "p3", "Three" } })
			assert.are.equal(p.p1, again.tabs[1].shownPage)
		end)

		it("registers an addon: error toast once, report, what's new queue, export and import", function()
			local sv = { whatsNewSeen = "1.0.0" }
			local db = { size = 10, sound = "a", list = { 1 }, optPos = { 1, 2 } }
			UI:Register("VendorFloor", { sv = sv, bugUrl = "https://example.invalid/new",
				whatsNew = { { "p", "Intro" }, { "h", "New" }, { 1, "A **thing**" }, { 2, "nested `x`" } },
				share = { version = 1, db = function() return db end, defaults = { size = 1, sound = "x", list = {}, optPos = {} },
					after = function() db.applied = true end, reload = false } })
			-- the queue starts a few seconds after the loading screen
			local due
			env.C_Timer = { After = function(_, fn) due = fn end }
			frames.all[#frames.all] = frames.all[#frames.all]
			UI.popupQueue.frame.scripts.OnEvent(UI.popupQueue.frame, "PLAYER_ENTERING_WORLD")
			due()
			local news = frames.BencepoUINewsVendorFloor
			assert.truthy(news and news.shown)
			assert.are.equal("2.0.0", sv.whatsNewSeen)
			news:Hide()
			-- report window
			local bug = UI:ShowBugReport("VendorFloor")
			assert.truthy(bug.box.text:find("No errors caught", 1, true))
			-- export, then import the same string into changed settings
			local ex = UI:ShowExport("VendorFloor")
			local text = ex.box.text
			assert.truthy(text:match("^BUI1:VendorFloor:"))
			db.size, db.list = 20, { 1, 2, 3 }
			local im = UI:ShowImport("VendorFloor")
			im.paste.eb:SetText(text)
			im.parse()
			assert.are.equal(2, #im.rowsList)
			assert.are.equal("1 setting changes \194\183 1 list is replaced", im.countText)
			im.accept()
			assert.are.equal(10, db.size)
			assert.is_true(db.applied)
			assert.are.same({ 1, 2 }, db.optPos)
			-- refused strings say why
			im = UI:ShowImport("VendorFloor")
			im.paste.eb:SetText(text:gsub("VendorFloor", "ProcFlare"))
			im.parse()
			assert.truthy(im.errText:find("ProcFlare", 1, true))
		end)

		it("offers the import on a new character, Skip never asks again", function()
			local sv = {}
			local applied
			local function reg()
				UI:Register("VendorFloor", { sv = sv, offer = {
					has = function() return false end,
					sources = function() return { { "Alt-Forever", "Alt" } } end,
					data = function(k) return { from = k } end,
					rows = function(d) return { { label = "Profile", now = "Default", new = d.from } } end,
					apply = function(d) applied = d end, reload = false } })
			end
			reg()
			env.C_Timer = { After = function(_, fn) fn() end }
			UI.popupQueue.frame.scripts.OnEvent(UI.popupQueue.frame, "PLAYER_ENTERING_WORLD")
			local f = frames.BencepoUIImportVendorFloor
			assert.truthy(f and f.shown and f.offer)
			assert.are.equal("Alt-Forever", f.source)
			f.accept()
			assert.are.same({ from = "Alt-Forever" }, applied)
			assert.is_nil(sv.offerSkip)
			f = UI:ShowImport("VendorFloor", { offer = true })
			f:Hide()
			assert.is_true(sv.offerSkip["Ben-Forever"])
		end)
	end)
	describe("header buttons keep their distance from the logo (minor 35)", function()
		local UI, env

		-- frames with a real width and names measured at 15.5 px a letter (Cinzel 22 in game) (the mock answers 0)
		local function Measuring(e)
			local made = e.CreateFrame
			e.CreateFrame = function(...)
				local f = made(...)
				local idx = getmetatable(f).__index
				f.SetWidth = function(o, w)
					o.w = w
					local h = o.scripts.OnSizeChanged
					if h then h(o, w, o.h) end
				end
				f.GetWidth = function(o) return o.w or 0 end
				f.CreateFontString = function(o, ...)
					local fs = idx(o, "CreateFontString")(o, ...)
					fs.GetStringWidth = function(s) return #(s.text or "") * 15.5 end
					return fs
				end
				f.SetPoint = function(o, p, rel, rp, x, y)
					o.pt = { p, rel, rp, x, y }
				end
				return f
			end
		end

		before_each(function()
			local ui, _, e = Load(true)
			UI, env = ui, e
			Measuring(env)
		end)

		local function LeftButtons(frames, win)
			local list = {}
			for _, f in ipairs(frames) do
				if f.parent == win and f.pt and f.pt[1] == "LEFT" and f.pt[3] == "TOPLEFT" then list[#list + 1] = f end
			end
			table.sort(list, function(a, b) return a.pt[4] < b.pt[4] end)
			return list
		end

		-- the logo's left edge: the window's centre minus name / 2 - 25 + 10 + 40 + 3 (its ring)
		local function Check(title, width, n)
			local all = {}
			local made = env.CreateFrame
			env.CreateFrame = function(...)
				local f = made(...)
				all[#all + 1] = f
				return f
			end
			local win = UI:CreateWindow({ name = "Head" .. title .. n, title = title, addon = "VendorFloor", tabs = true,
				width = width, site = n == 3 and "https://example.org" or nil })
			local W = win:GetWidth()
			local crest = W / 2 - (#title * 15.5 / 2 + 28)
			local list = LeftButtons(all, win)
			assert.are.equal(n, #list)
			local last = list[#list]
			local size = win.headButtonSize
			assert.truthy(size >= 22)
			assert.truthy(last.pt[4] + size + UI.HEAD_GAP <= crest + 0.001)
			-- the name stays clear of the close button on the right
			assert.truthy(W / 2 + 25 + #title * 15.5 / 2 + UI.HEAD_GAP <= W - 14 - size + 0.001)
			return win, size, list
		end

		it("full size with room, smaller when short, the window wider only for a very long name", function()
			local win, size = Check("Short", 470, 3)
			assert.are.equal(30, size)
			assert.are.equal(470, win:GetWidth())
			-- TransmogSweep in Ben's screenshot: the compass touched the logo
			win, size = Check("TransmogSweep", 470, 3)
			assert.truthy(size < 30)
			assert.are.equal(470, win:GetWidth())
			-- two buttons still fit at full size, only closer to the edge
			win, size = Check("TransmogSweep", 470, 2)
			assert.are.equal(470, win:GetWidth())
			assert.are.equal(30, size)
			win = Check("AVeryLongAddonNameIndeed", 470, 3)
			assert.truthy(win:GetWidth() > 470)
		end)

		it("fits again when the window gets narrower", function()
			local win = Check("TransmogSweep", 600, 3)
			assert.are.equal(30, win.headButtonSize)
			win:SetWidth(470)
			assert.truthy(win.headButtonSize < 30)
		end)
	end)
end)
