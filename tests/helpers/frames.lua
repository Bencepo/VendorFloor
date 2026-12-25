-- A frame mock for tests that build windows (shared by bencepoui_spec and settings_window_spec).

local M = {}

-- Frames for the popups: scripts are kept and run, Show and Hide fire OnShow and OnHide, texts are
-- kept, so are the parent, the backdrop and line colours, a texture's file, colour and tint; every other method (a
-- name in capitals) does nothing. frames[name] holds the named ones, frames.all every one made with
-- CreateFrame, frames.objs every frame, texture and font string, f.made what f created.
function M.FrameMock(env)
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
	methods.CreateFontString = child
	function methods.CreateTexture(f, _, layer, _, sub)
		local o = child(f)
		o.layer, o.sub = layer, sub or 0
		return o
	end
	function methods.SetDrawLayer(f, layer, sub) f.layer, f.sub = layer, sub or 0 end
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
	function methods.SetFrameLevel(f, n) f.level = n end
	function methods.GetFrameLevel(f) return f.level or 1 end
	env.UIParent = new()
	env.CreateFrame = function(_, name, parent)
		local f = new(name)
		f.parent = parent
		frames.all[#frames.all + 1] = f
		return f
	end
	frames.methods = methods -- a test may make a method keep what it is given (round 22)
	return frames
end

return M
