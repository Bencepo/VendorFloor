-- The shared settings toolkit Libs/BencepoUI (the same file in every Bencepo addon).

local wow = require("tests.helpers.wow")

-- Frames for the popups: scripts are kept and run, Show and Hide fire OnShow and OnHide, texts are
-- kept; every other method (a name in capitals) does nothing. frames[name] holds the named ones,
-- frames.all every one made with CreateFrame.
local function FrameMock(env)
	local frames = { all = {} }
	local methods = {}
	local function new(name)
		local f = setmetatable({ scripts = {}, shown = true, text = "" }, { __index = function(_, k)
			if methods[k] then return methods[k] end
			if type(k) == "string" and k:match("^%u") then return function() end end
		end })
		if name then frames[name] = f end
		return f
	end
	function methods.CreateTexture() return new() end
	function methods.CreateFontString() return new() end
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
	function methods.SetText(f, t) f.text = t end
	function methods.GetText(f) return f.text end
	function methods.GetStringWidth() return 0 end
	function methods.GetStringHeight() return 0 end
	function methods.GetWidth() return 0 end
	function methods.GetHeight() return 0 end
	env.CreateFrame = function(_, name)
		local f = new(name)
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
	it("is minor 21", function()
		local _, minor = Load()
		assert.are.equal(21, minor)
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
		local UI, env, frames, colour, picks, dones

		before_each(function()
			local ui, _, e, fr = Load(true)
			UI, env, frames = ui, e, fr
			local win = UI:CreateWindow({ name = "Test", addon = "VendorFloor", accent = { 1, 0, 0, 1 } })
			colour, picks, dones = { 0.2, 0.4, 0.6 }, 0, 0
			local swatch = win:Swatch(16, -10, "Accent colour", nil,
				function() return colour end,
				function(c) colour, picks = c, picks + 1 end,
				function() dones = dones + 1 end)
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
		end)

		it("Cancel puts the old colour back", function()
			local f = frames.BencepoUIColorPicker
			f.presets[1].scripts.OnClick(f.presets[1])
			f.cancelButton.scripts.OnClick(f.cancelButton)
			assert.is_false(f.shown)
			assert.are.same({ 0.2, 0.4, 0.6 }, colour)
			assert.are.equal(2, picks)
			assert.are.equal(1, dones)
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
end)
