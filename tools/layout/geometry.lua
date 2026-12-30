-- A frame mock that knows where things are: anchors, sizes and text widths are worked out as the game does
-- it, so a page can be measured and drawn outside the game (pages.lua, draw.py).
local G = {}

local FONTS = { GameFontNormalSmall = 10, GameFontHighlightSmall = 10, GameFontDisableSmall = 10, GameFontNormalLarge = 16, GameFontHighlightLarge = 16,
	GameFontNormalHuge = 20, NumberFontNormalSmall = 12, NumberFontNormal = 14 }

function G.New(env, widths)
	local version, count = 0, 0
	local all = {}
	local M = {}
	local function Dirty() version = version + 1 end

	local function Plain(text)
		text = tostring(text or "")
		text = text:gsub("|T[^|]*:(%d+):(%d+)[^|]*|t", "\1"):gsub("|T[^|]*|t", "\1"):gsub("|A[^|]*|a", "\1")
		return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H[^|]*|h", ""):gsub("|h", ""):gsub("|n", "\n"))
	end
	G.Plain = Plain
	local function Measure(f, text)
		local size = f.size or 12
		local most, w = 0, 0
		for ch in Plain(text or f.text):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
			if ch == "\n" then most, w = math.max(most, w), 0
			elseif ch == "\1" then w = w + 13
			else w = w + (widths[ch] or 0.55) * size end
		end
		return math.max(most, w)
	end

	local new
	local function Lines(f, w)
		if not f.wrap or not w or w <= 0 then return 1 + select(2, Plain(f.text):gsub("\n", "")) end
		local n = 0
		for part in (Plain(f.text) .. "\n"):gmatch("(.-)\n") do n = n + math.max(1, math.ceil(Measure(f, part) / w - 0.02)) end
		return math.max(1, n)
	end

	-- { left, right, top, bottom } with y growing upwards
	local AT = { LEFT = { 0, 0.5 }, RIGHT = { 1, 0.5 }, TOP = { 0.5, 1 }, BOTTOM = { 0.5, 0 }, CENTER = { 0.5, 0.5 },
		TOPLEFT = { 0, 1 }, TOPRIGHT = { 1, 1 }, BOTTOMLEFT = { 0, 0 }, BOTTOMRIGHT = { 1, 0 } }
	local Rect
	local function Axis(f, i, natural)
		local lo, hi, mid
		for _, p in ipairs(f.points) do
			local rel = p.rel or f.parent or env.UIParent
			local r = rel ~= f and Rect(rel)
			if r then
				local a, b = AT[p.rp][i], AT[p.p][i]
				local v = (i == 1 and r[1] + (r[2] - r[1]) * a + p.x) or (i == 2 and r[4] + (r[3] - r[4]) * a + p.y)
				if b == 0 then lo = lo or v elseif b == 1 then hi = hi or v else mid = mid or v end
			end
		end
		if lo and hi then return lo, hi end
		local size = natural
		-- an edge and a middle: the frame's own size counts, else the middle gives it
		if lo and mid and size <= 0 then return lo, 2 * mid - lo end
		if hi and mid and size <= 0 then return 2 * mid - hi, hi end
		if lo then return lo, lo + size end
		if hi then return hi - size, hi end
		if mid then return mid - size / 2, mid + size / 2 end
	end
	function Rect(f)
		if f == env.UIParent then return { 0, 1920, 1080, 0 } end
		if type(f) ~= "table" or not f.points then return nil end
		if f.rv == version then return f.rect end
		if f.busy then return nil end
		f.busy = true
		local w, h = f.w or 0, f.h or 0
		if f.otype == "FontString" and w <= 0 then w = Measure(f) end
		local l, r = Axis(f, 1, w)
		if f.otype == "FontString" and h <= 0 then h = (f.size or 12) * 1.0 * Lines(f, l and r - l) end
		local b, t = Axis(f, 2, h)
		f.busy = nil
		f.rect = l and b and { l, r, t, b } or nil
		f.rv = version
		return f.rect
	end
	G.Rect, G.Measure, G.Lines = Rect, Measure, Lines

	function M.SetPoint(f, p, a, b, c, d)
		local rel, rp, x, y
		if type(a) == "number" then x, y = a, b
		else
			rel, rp, x, y = a, b, c, d
			if type(b) == "number" then rp, x, y = nil, b, c end
		end
		if type(rel) == "string" then rel = env[rel] end
		if type(rel) == "table" and not rel.points and rel ~= env.UIParent then rel = nil end
		for i = #f.points, 1, -1 do if f.points[i].p == p then table.remove(f.points, i) end end
		f.points[#f.points + 1] = { p = p, rel = rel, rp = type(rp) == "string" and rp or p, x = tonumber(x) or 0, y = tonumber(y) or 0 }
		Dirty()
	end
	function M.ClearAllPoints(f) f.points = {} Dirty() end
	function M.SetAllPoints(f, rel)
		rel = type(rel) == "table" and rel or nil
		f.points = { { p = "TOPLEFT", rel = rel, rp = "TOPLEFT", x = 0, y = 0 }, { p = "BOTTOMRIGHT", rel = rel, rp = "BOTTOMRIGHT", x = 0, y = 0 } }
		Dirty()
	end
	function M.GetNumPoints(f) return #f.points end
	function M.GetPoint(f, i) local p = f.points[i or 1] if p then return p.p, p.rel or f.parent, p.rp, p.x, p.y end end
	local function Sized(f)
		Dirty()
		if f.scripts.OnSizeChanged and not f.sizing then
			f.sizing = true
			f.scripts.OnSizeChanged(f, f:GetWidth(), f:GetHeight())
			f.sizing = nil
		end
	end
	function M.SetSize(f, w, h) if f.w ~= w or f.h ~= h then f.w, f.h = w, h or w Sized(f) end end
	function M.SetWidth(f, w) if f.w ~= w then f.w = w Sized(f) end end
	function M.SetHeight(f, h) if f.h ~= h then f.h = h Sized(f) end end
	function M.GetWidth(f) local r = Rect(f) return r and r[2] - r[1] or f.w or 0 end
	function M.GetHeight(f) local r = Rect(f) return r and r[3] - r[4] or f.h or 0 end
	function M.GetSize(f) return f:GetWidth(), f:GetHeight() end
	function M.GetLeft(f) local r = Rect(f) return r and r[1] end
	function M.GetRight(f) local r = Rect(f) return r and r[2] end
	function M.GetTop(f) local r = Rect(f) return r and r[3] end
	function M.GetBottom(f) local r = Rect(f) return r and r[4] end
	function M.GetCenter(f) local r = Rect(f) if r then return (r[1] + r[2]) / 2, (r[3] + r[4]) / 2 end end
	function M.GetStringWidth(f) return Measure(f) end
	function M.GetUnboundedStringWidth(f) return Measure(f) end
	function M.GetWrappedWidth(f) return Measure(f) end
	function M.GetStringHeight(f) return (f.size or 12) * Lines(f, f:GetWidth()) end
	function M.GetNumLines(f) return Lines(f, f:GetWidth()) end
	function M.SetFont(f, path, size) f.font, f.size = path, tonumber(size) or 12 Dirty() end
	function M.GetFont(f) return f.font or "Fonts\\FRIZQT__.TTF", f.size or 12, "" end
	function M.SetFontObject(f, o) f.size = FONTS[o] or 12 f.muted = type(o) == "string" and o:find("Disable") Dirty() end
	function M.SetJustifyH(f, j) f.jh = j end
	function M.SetJustifyV(f, j) f.jv = j end
	function M.GetJustifyH(f) return f.jh or "CENTER" end
	function M.SetWordWrap(f, on) f.wrap = on and true or false Dirty() end
	function M.SetTextColor(f, r, g, b) f.color = type(r) == "number" and { r, g, b } or f.color end
	M.SetVertexColor = function(f, r, g, b, a) f.vc = { r, g, b, a or 1 } end
	function M.SetColorTexture(f, r, g, b, a) f.vc, f.solid = { r, g, b, a or 1 }, true end
	function M.SetTexture(f, t) f.tex = t end
	function M.SetGradient(f, _, a, b)
		if type(a) == "table" and type(b) == "table" and a.r and b.r then f.vc = { (a.r + b.r) / 2, (a.g + b.g) / 2, (a.b + b.b) / 2, ((a.a or 1) + (b.a or 1)) / 2 } end
	end
	function M.GetTexture(f) return f.tex end
	function M.SetBackdropColor(f, r, g, b, a) f.bgc = { r, g, b, a or 1 } end
	function M.SetBackdropBorderColor(f, r, g, b, a) f.edge = { r, g, b, a or 1 } end
	function M.SetAlpha(f, a) f.alpha = a end
	function M.GetAlpha(f) return f.alpha or 1 end
	function M.SetText(f, t)
		if f.otype == "Button" or f.otype == "CheckButton" then f:GetFontString():SetText(t) return end
		f.text = t == nil and "" or tostring(t)
		Dirty()
		if f.scripts.OnTextChanged then f.scripts.OnTextChanged(f, false) end
	end
	function M.SetFormattedText(f, ...) f:SetText(string.format(...)) end
	function M.GetText(f) if f.fs then return f.fs.text end return f.text end
	function M.SetFontString(f, fs) f.fs = fs end
	function M.GetFontString(f)
		if not f.fs then
			f.fs = f:CreateFontString()
			f.fs:SetPoint("CENTER")
		end
		return f.fs
	end
	function M.SetNumeric() end
	function M.GetNumber(f) return tonumber(f.text) or 0 end
	function M.SetTextInsets(f, l, r) f.insets = { l, r } end
	function M.HasFocus() return false end
	function M.IsShown(f) return f.shown end
	function M.IsVisible(f)
		local p = f
		while p and p ~= env.UIParent do
			if not p.shown then return false end
			p = p.parent
		end
		return true
	end
	local function Tell(f, what)
		if f.scripts[what] then f.scripts[what](f) end
		for _, c in ipairs(f.children) do if c.shown then Tell(c, what) end end
	end
	function M.Show(f) if not f.shown then f.shown = true if f:IsVisible() then Tell(f, "OnShow") end end end
	function M.Hide(f) if f.shown then local v = f:IsVisible() f.shown = false if v then Tell(f, "OnHide") end end end
	function M.SetShown(f, on) if on then f:Show() else f:Hide() end end
	function M.SetEnabled(f, on)
		on = on and true or false
		if (f.enabled ~= false) == on then return end
		f.enabled = on
		local s = f.scripts[on and "OnEnable" or "OnDisable"]
		if s then s(f) end
	end
	function M.Enable(f) f:SetEnabled(true) end
	function M.Disable(f) f:SetEnabled(false) end
	function M.IsEnabled(f) return f.enabled ~= false end
	function M.SetChecked(f, on) f.checked = on and true or false end
	function M.GetChecked(f) return f.checked or false end
	function M.SetValue(f, v) f.value = v if f.scripts.OnValueChanged then f.scripts.OnValueChanged(f, v) end end
	function M.GetValue(f) return f.value or 0 end
	function M.SetMinMaxValues(f, a, b) f.lo, f.hi = a, b end
	function M.GetMinMaxValues(f) return f.lo or 0, f.hi or 1 end
	function M.GetParent(f) return f.parent end
	function M.SetParent(f, p)
		f.parent = p
		if type(p) == "table" and p.children then p.children[#p.children + 1] = f end
		Dirty()
	end
	function M.SetFrameLevel(f, n) f.level = n end
	function M.GetFrameLevel(f) return f.level or (f.parent and f.parent.GetFrameLevel and f.parent:GetFrameLevel() or 0) + 1 end
	function M.SetFrameStrata(f, s) f.strata = s end
	function M.GetFrameStrata(f) return f.strata or "MEDIUM" end
	function M.GetScale() return 1 end
	function M.GetEffectiveScale() return 1 end
	function M.GetVerticalScroll(f) return f.scroll or 0 end
	function M.GetVerticalScrollRange() return 0 end
	function M.SetVerticalScroll(f, v) f.scroll = v end
	function M.SetScrollChild(f, c) c:SetParent(f) f.clip = true c.points = { { p = "TOPLEFT", rel = f, rp = "TOPLEFT", x = 0, y = 0 } } Dirty() end
	function M.IsMouseOver() return false end
	function M.SetScript(f, k, fn) f.scripts[k] = fn end
	function M.GetScript(f, k) return f.scripts[k] end
	function M.HookScript(f, k, fn)
		local old = f.scripts[k]
		f.scripts[k] = function(...) if old then old(...) end fn(...) end
	end
	function M.GetName(f) return f.name end
	function M.GetObjectType(f) return f.otype end
	function M.IsObjectType(f, k) return f.otype == k end
	function M.GetChildren(f) return unpack(f.children) end
	function M.GetRegions(f) return unpack(f.regions) end
	function M.GetOwner() return nil end
	for _, k in ipairs({ "Normal", "Pushed", "Highlight", "Checked", "Disabled", "Thumb" }) do
		M["Get" .. k .. "Texture"] = function(f)
			local key = "tex" .. k
			if not rawget(f, key) then
				f[key] = f:CreateTexture()
				if k ~= "Normal" then f[key].shown = false end
			end
			return f[key]
		end
	end
	function M.CreateFontString(f, name, layer, template)
		local o = new("FontString", f, name)
		o.size, o.wrap, o.layer = FONTS[template] or 12, true, layer
		o.muted = type(template) == "string" and template:find("Disable") and true or nil
		o.gold = type(template) == "string" and template:find("Normal") and true or nil
		f.regions[#f.regions + 1] = o
		return o
	end
	function M.CreateTexture(f, name, layer, _, sub)
		local o = new("Texture", f, name)
		o.layer, o.sub = layer or "ARTWORK", sub or 0
		f.regions[#f.regions + 1] = o
		return o
	end
	M.CreateMaskTexture, M.CreateLine = M.CreateTexture, M.CreateTexture

	function new(kind, parent, name)
		count = count + 1
		local f = setmetatable({ otype = kind, parent = parent, name = name, points = {}, scripts = {}, children = {}, regions = {}, shown = true, text = "", n = count },
			{ __index = function(_, k)
				if M[k] then return M[k] end
				if type(k) == "string" and k:match("^%u") and not k:match("^Left$") and not k:match("^Right$") and not k:match("^Middle$") and k ~= "TitleText"
					and k ~= "ScrollUpButton" and k ~= "ScrollDownButton" and k ~= "ScrollBar" and k ~= "NineSlice" and k ~= "Text" then return function() end end
			end })
		all[#all + 1] = f
		return f
	end
	env.UIParent = new("Frame")
	env.UIParent.w, env.UIParent.h = 1920, 1080
	env.CreateFrame = function(kind, name, parent)
		local f = new(kind or "Frame", parent, name)
		if parent and parent.children then parent.children[#parent.children + 1] = f end
		if name then env[name] = f end
		return f
	end
	env.CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a, GetRGB = function() return r, g, b end } end
	G.all, G.env = all, env
	return M
end

return G
