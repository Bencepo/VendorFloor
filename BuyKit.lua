-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Small widgets for the Buy side's tabs (Waylaid, Shopping lists, Price history, #119): centred
-- Cinzel titles with fading lines, pills, switches, a flat edit box, a table with an icon column,
-- sortable headers and a mouse wheel, and a text that never gets cut (it shrinks instead).
-- Everything in VendorFloor's colours (ns.C) through ns.Flat and ns.FlatButton.
--
-- The tabs register through ns.BuyTabs[name] = { Build = fn(parent), Show = fn, Hide = fn }; the
-- Buy side (Window.lua / Sides.lua) gives each Build an empty frame filling the list area.

local _, ns = ...
local floor, max, min = math.floor, math.max, math.min
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })

ns.BuyTabs = ns.BuyTabs or {}
ns.BuyTabOrder = ns.BuyTabOrder or {}

local Kit = {}
ns.Kit = Kit

local WHITE = "Interface\\Buttons\\WHITE8X8"
local ZEBRA = { 1, 1, 1, 0.035 }
local function C() return ns.C or {} end
local function UI() return _G.LibStub and _G.LibStub("BencepoUI-1.0", true) end

function Kit.Register(name, tab)
	if not ns.BuyTabs[name] then ns.BuyTabOrder[#ns.BuyTabOrder + 1] = name end
	ns.BuyTabs[name] = tab
end

function Kit.Color(fs, c)
	if c then fs:SetTextColor(c[1], c[2], c[3], c[4] or 1) end
end

-- A text; o: template, color, justify, width, size, title (Cinzel), wrap.
function Kit.Text(parent, o)
	o = o or {}
	local fs = parent:CreateFontString(nil, "OVERLAY", o.template or "GameFontHighlightSmall")
	if o.title then
		local ui = UI()
		if ui and ui.TitleFont then ui:TitleFont(fs, "VendorFloor", o.size or 13, "GameFontNormal") end
	elseif o.size then
		local font = fs:GetFont()
		if font then fs:SetFont(font, o.size, "") end
	end
	fs:SetJustifyH(o.justify or "LEFT")
	fs:SetWordWrap(o.wrap and true or false)
	if o.width then fs:SetWidth(o.width) end
	Kit.Color(fs, o.color or C().text)
	return fs
end

-- Sets a text and shrinks the font until it fits its width (texts are never cut, Ben's rule).
function Kit.Fit(fs, text, minSize)
	if ns.Fitted(fs, text or "", minSize or 8) then return end
	fs:SetText(text or "")
	local font, size, flags = fs:GetFont()
	fs.vfSize = fs.vfSize or size
	if font and fs.vfSize and size ~= fs.vfSize then fs:SetFont(font, fs.vfSize, flags) size = fs.vfSize end
	local w = fs:GetWidth()
	if not (font and size and w and w > 0) then return end
	-- the unbounded width: GetStringWidth of a cut line can stop at the room's edge
	while ((fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth()) > w + 0.5 and size > (minSize or 8) do
		size = size - 1
		fs:SetFont(font, size, flags)
	end
	ns.Fitted(fs, text or "", minSize or 8, font, size, w)
end

local function Fade(tex, toRight, c)
	tex:SetTexture(WHITE)
	local a, b = CreateColor and CreateColor(c[1], c[2], c[3], 0), CreateColor and CreateColor(c[1], c[2], c[3], 0.7)
	if a and tex.SetGradient then
		pcall(tex.SetGradient, tex, "HORIZONTAL", toRight and a or b, toRight and b or a)
	else
		tex:SetColorTexture(c[1], c[2], c[3], 0.5)
	end
end

-- A centred section title in Cinzel with a fading line on each side.
function Kit.Title(parent, text, size)
	local f = CreateFrame("Frame", nil, parent)
	f:SetHeight(20)
	local fs = Kit.Text(f, { title = true, size = size or 13, justify = "CENTER", color = C().gold })
	fs:SetPoint("CENTER")
	fs:SetText(text)
	local left, right = f:CreateTexture(nil, "ARTWORK"), f:CreateTexture(nil, "ARTWORK")
	left:SetHeight(1)
	right:SetHeight(1)
	left:SetPoint("LEFT", 8, 0)
	left:SetPoint("RIGHT", fs, "LEFT", -10, 0)
	right:SetPoint("LEFT", fs, "RIGHT", 10, 0)
	right:SetPoint("RIGHT", -8, 0)
	Fade(left, true, C().gold or { 1, 1, 1 })
	Fade(right, false, C().gold or { 1, 1, 1 })
	f.text = fs
	return f
end

-- A flat panel.
function Kit.Panel(parent, bg)
	local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	ns.Flat(f, bg or C().panel, C().line)
	return f
end

-- A pill of choices: Kit.Pill(parent, { "A", "B" }, function(i) end); :Select(i), .sel.
function Kit.Pill(parent, labels, onSelect, height)
	local f = Kit.Panel(parent, C().well)
	height = height or 26
	f:SetHeight(height)
	f.buttons = {}
	local x = 3
	for i, label in ipairs(labels) do
		local b = CreateFrame("Button", nil, f, "BackdropTemplate")
		local fs = Kit.Text(b, { template = "GameFontHighlight", justify = "CENTER" })
		fs:SetPoint("CENTER")
		fs:SetText(label)
		local w = floor(fs:GetStringWidth() + 28)
		b:SetSize(w, height - 6)
		b:SetPoint("LEFT", x, 0)
		x = x + w + 2
		b.fs = fs
		b:SetScript("OnClick", function() f:Select(i, true) end)
		b:SetScript("OnEnter", function() if f.sel ~= i then Kit.Color(fs, C().gold) end end)
		b:SetScript("OnLeave", function() if f.sel ~= i then Kit.Color(fs, C().text) end end)
		f.buttons[i] = b
	end
	f:SetWidth(x + 1)
	function f:Select(i, user)
		self.sel = i
		for j, b in ipairs(self.buttons) do
			ns.Flat(b, j == i and C().gold or C().well, j == i and C().gold or C().well)
			Kit.Color(b.fs, j == i and C().dark or C().text)
		end
		if user and onSelect then onSelect(i) end
	end
	f:Select(1)
	return f
end

-- A switch with its label on the left: Kit.Switch(parent, label, get, set, tip, width).
function Kit.Switch(parent, label, get, set, tip, width)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width or 200, 22)
	local track = CreateFrame("Frame", nil, b, "BackdropTemplate")
	track:SetSize(34, 18)
	track:SetPoint("RIGHT")
	local knob = track:CreateTexture(nil, "OVERLAY")
	knob:SetSize(14, 14)
	knob:SetTexture(WHITE)
	local fs = Kit.Text(b, { template = "GameFontHighlight" })
	fs:SetPoint("LEFT")
	fs:SetPoint("RIGHT", track, "LEFT", -8, 0)
	b.label = fs
	function b:Update()
		local on = get() and true or false
		ns.Flat(track, on and C().gold or C().well, on and C().gold or C().line)
		knob:ClearAllPoints()
		knob:SetPoint(on and "RIGHT" or "LEFT", on and -2 or 2, 0)
		local c = on and { 1, 0.97, 0.9 } or C().muted
		knob:SetVertexColor(c[1], c[2], c[3], 1)
		Kit.Fit(fs, label)
	end
	b:SetScript("OnClick", function(self)
		set(not get())
		self:Update()
	end)
	if tip then Kit.Tip(b, label, tip) end
	b:SetScript("OnShow", b.Update)
	b:Update()
	return b
end

-- A tooltip on a frame: lines is a string, a list or a function returning a list.
function Kit.Tip(frame, title, lines)
	frame:HookScript("OnEnter", function(self)
		local list = type(lines) == "function" and lines(self) or lines
		if not (title or list) then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if title then GameTooltip:SetText(title, 1, 1, 1) end
		if type(list) == "string" then list = { list } end
		for _, line in ipairs(list or {}) do GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true) end
		GameTooltip:Show()
	end)
	frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
	ns.TipGone(frame)
end

-- A list row's line at the bottom (color) and its light under the mouse.
function Kit.RowLines(r, color)
	r.sep = r:CreateTexture(nil, "BORDER")
	r.sep:SetTexture(WHITE)
	r.sep:SetHeight(1)
	r.sep:SetPoint("BOTTOMLEFT")
	r.sep:SetPoint("BOTTOMRIGHT")
	r.sep:SetVertexColor(color[1], color[2], color[3], 0.6)
	r.hl = r:CreateTexture(nil, "HIGHLIGHT")
	r.hl:SetAllPoints()
	r.hl:SetTexture(WHITE)
	r.hl:SetVertexColor(1, 0.85, 0.4, 0.06)
end

-- Lays values out as chips on one line, each as wide as its text; one that does not fit is left out.
-- text(value) is a chip's text, the value goes into chip[field].
function Kit.LayChips(bar, chips, values, field, text)
	local x, room, n = 0, bar:GetWidth(), 0
	for _, v in ipairs(values) do
		local chip = chips[n + 1]
		if not chip then break end
		chip:SetText(text(v))
		local w = chip:GetFontString():GetStringWidth() + 20
		if x + w <= room then
			n = n + 1
			chip[field] = v
			chip:SetWidth(w)
			chip:ClearAllPoints()
			chip:SetPoint("LEFT", bar, "LEFT", x, 0)
			x = x + w + 6
			chip:Show()
		end
	end
	for i = n + 1, #chips do chips[i]:Hide() end
end

-- A flat edit box.
function Kit.Edit(parent, width, numeric)
	local box = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
	box:SetSize(width or 160, 24)
	box:SetAutoFocus(false)
	box:SetFontObject("GameFontHighlight")
	box:SetTextInsets(8, 8, 0, 0)
	if numeric then box:SetNumeric(true) end
	ns.Flat(box, C().well, C().line)
	box:SetScript("OnEscapePressed", box.ClearFocus)
	box:SetScript("OnEditFocusGained", function(self) ns.Flat(self, C().well, C().gold) end)
	box:HookScript("OnEditFocusLost", function(self) ns.Flat(self, C().well, C().line) end)
	return box
end

-- An icon button with the BencepoUI art (falls back to a text button).
function Kit.IconButton(parent, icon, title, tip, onClick, size)
	local ui = UI()
	if ui and ui.RoundButton then
		-- RoundButton reads the theme and art from its parent: a child frame of the window has
		-- neither, so lend it the window's (or build them from our colours).
		if not parent.T then
			local w = ns.ui
			local c = C()
			parent.T = w and w.T or { bg = c.bg, panel = c.panel, line = c.line, well = c.well,
				text = c.text, muted = c.muted, accent = c.gold }
			parent.art = parent.art or (w and w.art) or ui:Art("VendorFloor")
		end
		local b = ui:RoundButton(parent, icon, size or 22, title, tip, onClick)
		if b then return b end
	end
	local b = ns.FlatButton(parent, size or 22, size or 22)
	b:SetText(title and title:sub(1, 1) or "?")
	b:SetScript("OnClick", onClick)
	return b
end

-- A colour code for a text.
function Kit.Hex(c)
	return ("|cff%02x%02x%02x"):format(floor(c[1] * 255), floor(c[2] * 255), floor(c[3] * 255))
end
Kit.GREEN = { 0.45, 0.85, 0.45, 1 }
Kit.RED = { 0.85, 0.42, 0.38, 1 } -- muted red: differences, warnings

function Kit.Money(copper)
	if not copper then return "–" end
	return ns.Money and ns.Money(floor(copper + 0.5)) or tostring(floor(copper))
end

-- Kept for older callers: amounts are always shown in coin colours now (Ben, Dec 24).
Kit.Plain = Kit.Money

---------------------------------------------------------------------------
-- A table: Kit.Table(parent, cols, rowH). cols: { title, width (nil: the rest), justify, sort }.
-- t:SetRows(rows): each row { cells = { text, ... }, subs = { small text, ... }, icon, indent,
-- colors = { [i] = color }, subColors, tint (background), selected, onClick(row, button), tip(row),
-- enter(frame) (draws the tooltip itself, instead of tip), wide (the first cell over the whole line), dim (paler),
-- struck (a line through the first cell, the icon grey) }.
-- t.onSort(key) is called by a click on a column with a sort key; t:SetSort(key, desc).
---------------------------------------------------------------------------

-- A thin scroll bar at a list's right edge, in the look of the Profit list's: shown only while there
-- is more than fits. bar:Update(top, last offset, offset, rows shown, rows) returns the room it takes.
Kit.BAR_W = 12
function Kit.ScrollBar(t)
	local bar = CreateFrame("Slider", nil, t, "BackdropTemplate")
	bar:SetOrientation("VERTICAL")
	bar:SetWidth(8)
	ns.Flat(bar, C().well, C().line)
	bar:SetThumbTexture(WHITE)
	local thumb, g = bar:GetThumbTexture(), C().gold or { 1, 0.82, 0 }
	thumb:SetVertexColor(g[1], g[2], g[3], 0.9)
	bar:SetMinMaxValues(0, 0)
	bar:SetValueStep(1)
	if bar.SetObeyStepOnDrag then bar:SetObeyStepOnDrag(true) end
	bar:SetScript("OnValueChanged", function(self, v)
		if self.updating then return end
		v = floor(v + 0.5)
		if v ~= t.offset then
			t.offset = v
			t:Render()
		end
	end)
	bar:EnableMouseWheel(true)
	bar:SetScript("OnMouseWheel", function(_, delta) t:Scroll(delta) end)
	bar:Hide()
	function bar:Update(top, last, offset, shown, total)
		if last <= 0 then
			self:Hide()
			return 0
		end
		self.updating = true -- also while the range changes: that can move the value
		self:ClearAllPoints()
		self:SetPoint("TOPRIGHT", t, "TOPRIGHT", -3, -top - 2)
		self:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -3, 3)
		local height = max((t:GetHeight() or 0) - top - 5, 0)
		thumb:SetSize(8, max(floor(height * shown / max(total, 1)), 24))
		self:SetMinMaxValues(0, last)
		self:SetValue(offset)
		self:Show()
		self.updating = false
		return Kit.BAR_W
	end
	return bar
end

function Kit.Table(parent, cols, rowH)
	local t = Kit.Panel(parent, C().panel)
	rowH = rowH or 34
	t.cols, t.rowH, t.offset, t.data, t.lines = cols, rowH, 0, {}, {}
	t.top = 25 -- where the rows start; t:HideHead(): right at the top
	local head = CreateFrame("Frame", nil, t)
	head:SetPoint("TOPLEFT", 1, -1)
	head:SetPoint("TOPRIGHT", -1, -1)
	head:SetHeight(24)
	local hline = head:CreateTexture(nil, "ARTWORK")
	hline:SetTexture(WHITE)
	hline:SetHeight(1)
	hline:SetPoint("BOTTOMLEFT")
	hline:SetPoint("BOTTOMRIGHT")
	local lc = C().line or { 0.3, 0.3, 0.3, 1 }
	hline:SetVertexColor(lc[1], lc[2], lc[3], 1)
	t.head, t.heads = head, {}
	function t:HideHead()
		head:Hide()
		self.top = 1
	end

	-- column x positions from the widths (one column without width takes the rest)
	function t:Columns()
		local width = self:GetWidth() - 2 - (self.barRoom or 0)
		local fixed, flex = 0, 0
		for _, c in ipairs(cols) do
			if c.width then fixed = fixed + c.width else flex = flex + 1 end
		end
		local rest = max(width - fixed - 16, 60) / max(flex, 1)
		local x, out = 8, {}
		for i, c in ipairs(cols) do
			local w = c.width or rest
			out[i] = { x = x, w = w - 8 }
			x = x + w
		end
		return out
	end

	for i, c in ipairs(cols) do
		local b = CreateFrame("Button", nil, head)
		b:SetHeight(24)
		local fs = Kit.Text(b, { template = "GameFontNormalSmall", justify = c.head or c.justify or "LEFT", color = C().muted })
		fs:SetAllPoints()
		b.fs = fs
		-- the sort arrow is a texture: the font has no arrow glyphs (they showed as an empty box)
		b.arrow = b:CreateTexture(nil, "OVERLAY")
		b.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
		b.arrow:SetSize(9, 8)
		b.arrow:Hide()
		if c.sort then
			b:SetScript("OnClick", function() if t.onSort then t.onSort(c.sort) end end)
			b:SetScript("OnEnter", function() Kit.Color(fs, C().gold) end)
			b:SetScript("OnLeave", function() t:PaintHeads() end)
		end
		t.heads[i] = b
	end

	function t:SetSort(key, desc)
		self.sortKey, self.sortDesc = key, desc
		self:PaintHeads()
	end

	function t:PaintHeads()
		for i, c in ipairs(cols) do
			local b = self.heads[i]
			local on = c.sort and c.sort == self.sortKey
			-- the sorted column keeps room for its arrow: the title gets smaller, the arrow never lies on it
			local room = on and 13 or 0
			local right = (c.justify or "LEFT") == "RIGHT"
			b.fs:ClearAllPoints()
			b.fs:SetPoint(right and "RIGHT" or "LEFT", b, right and "RIGHT" or "LEFT", 0, 0)
			b.fs:SetWidth(max((b:GetWidth() or 0) - room, 10))
			Kit.Fit(b.fs, (c.title or ""):upper())
			Kit.Color(b.fs, on and C().gold or C().muted)
			b.arrow:ClearAllPoints()
			b.arrow:SetShown(on and true or false)
			if on then
				local tw = math.min(b.fs:GetStringWidth() or 0, math.max((b:GetWidth() or 0) - 12, 0))
				-- the texture points down: flipped for an ascending sort
				b.arrow:SetTexCoord(0, 0.5625, self.sortDesc and 0 or 1, self.sortDesc and 1 or 0)
				b.arrow:SetVertexColor(C().gold[1], C().gold[2], C().gold[3], 1)
				if (c.justify or "LEFT") == "RIGHT" then
					b.arrow:SetPoint("RIGHT", b, "RIGHT", -tw - 4, 0)
				elseif c.justify == "CENTER" then
					b.arrow:SetPoint("LEFT", b, "CENTER", tw / 2 + 4, 0)
				else
					b.arrow:SetPoint("LEFT", b, "LEFT", tw + 4, 0)
				end
			end
		end
	end

	local function Line(i)
		local r = CreateFrame("Button", nil, t)
		r:SetHeight(rowH)
		r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		r.bg = r:CreateTexture(nil, "BACKGROUND")
		r.bg:SetAllPoints()
		r.bg:SetTexture(WHITE)
		-- row.selected: the same look as the selected row of the Sell and Profit lists
		r.mark = r:CreateTexture(nil, "BACKGROUND", nil, 1)
		r.mark:SetAllPoints()
		r.mark:Hide()
		Kit.RowLines(r, lc)
		r.icon = r:CreateTexture(nil, "ARTWORK")
		r.icon:SetSize(rowH - 12, rowH - 12)
		-- a thin guide line left of an indented row (round 9: crate materials under their crate)
		r.guide = r:CreateTexture(nil, "BORDER")
		r.guide:SetTexture(WHITE)
		r.guide:SetWidth(1)
		r.guideTick = r:CreateTexture(nil, "BORDER")
		r.guideTick:SetTexture(WHITE)
		r.guideTick:SetHeight(1)
		r.chev = r:CreateTexture(nil, "ARTWORK")
		r.chev:SetSize(10, 10)
		r.cells, r.subs = {}, {}
		for j, c in ipairs(cols) do
			local fs = Kit.Text(r, { template = "GameFontHighlight", justify = c.justify or "LEFT" })
			local sub = Kit.Text(r, { template = "GameFontHighlightSmall", justify = c.justify or "LEFT", color = C().muted })
			r.cells[j], r.subs[j] = fs, sub
		end
		r:SetScript("OnClick", function(self, button)
			if self.row and button == "LeftButton" and ns.ShiftSearch and ns.ShiftSearch(self.row.link or self.row.itemID) then return end
			if self.row and self.row.onClick then self.row.onClick(self.row, button) end
		end)
		r:SetScript("OnEnter", function(self)
			local row = self.row
			if row and row.enter then return row.enter(self) end -- a tooltip of its own
			local lines = row and row.tip and row.tip(row)
			if not lines then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			-- lines.shift: other lines while Shift is held (built anew when it changes)
			if lines.shift then pcall(self.RegisterEvent, self, "MODIFIER_STATE_CHANGED") end
			for k, line in ipairs(lines) do
				if type(line) == "table" then
					local label = line.strong and 1 or 0.8
					GameTooltip:AddDoubleLine(line[1], line[2], label, label, label, 1, 1, 1)
				elseif k == 1 then
					GameTooltip:SetText(line, 1, 1, 1)
				else
					GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true)
				end
			end
			GameTooltip:Show()
		end)
		r:SetScript("OnEvent", function(self)
			if GameTooltip:GetOwner() == self then self:GetScript("OnEnter")(self) else pcall(self.UnregisterEvent, self, "MODIFIER_STATE_CHANGED") end
		end)
		r:SetScript("OnLeave", function(self)
			pcall(self.UnregisterEvent, self, "MODIFIER_STATE_CHANGED")
			GameTooltip:Hide()
		end)
		ns.TipGone(r)
		r:SetScript("OnMouseWheel", function(_, delta) t:Scroll(delta) end)
		t.lines[i] = r
		return r
	end

	function t:Visible() return max(floor((self:GetHeight() - self.top - 1) / rowH), 1) end

	function t:Scroll(delta)
		local maxOff = max(#self.data - self:Visible(), 0)
		self.offset = min(max(self.offset - delta * 2, 0), maxOff)
		self:Render()
	end
	t:EnableMouseWheel(true)
	t:SetScript("OnMouseWheel", function(self, delta) self:Scroll(delta) end)

	-- Scrolls just so far that data row i is visible.
	function t:ShowRow(i)
		local n = self:Visible()
		local off = min(max(self.offset, i - n), i - 1)
		if off ~= self.offset then
			self.offset = off
			self:Render()
		end
	end

	function t:SetRows(rows)
		self.data = rows or {}
		self.offset = min(self.offset, max(#self.data - self:Visible(), 0))
		self:Render()
	end

	function t:Render()
		local n = self:Visible()
		self.bar = self.bar or Kit.ScrollBar(self)
		self.barRoom = self.bar:Update(self.top, #self.data - n, self.offset, n, #self.data)
		local pos = self:Columns()
		for i, b in ipairs(self.heads) do
			b:ClearAllPoints()
			-- head = "CENTER" of the only column with a title: over the whole table, whatever the rows' own alignment
			local whole = cols[i].head == "CENTER"
			b:SetPoint("LEFT", head, "LEFT", whole and 0 or pos[i].x, 0)
			b:SetWidth(whole and self:GetWidth() - 2 or pos[i].w)
		end
		self:PaintHeads()
		local lineW = self:GetWidth() - 2 - self.barRoom
		for i = 1, max(n, #self.lines) do
			local row = i <= n and self.data[self.offset + i]
			local r = self.lines[i] or (row and Line(i))
			if r then
				r.row = row or nil
				if row then
					r:ClearAllPoints()
					r:SetPoint("TOPLEFT", self, "TOPLEFT", 1, -self.top - (i - 1) * rowH)
					r:SetWidth(lineW)
					if r.SetAlpha then r:SetAlpha(row.dim and 0.7 or 1) end
					local tint = row.tint
					-- t.zebra: every second data row a shade lighter
					if not tint and self.zebra and (self.offset + i) % 2 == 0 then tint = ZEBRA end
					r.bg:SetVertexColor(tint and tint[1] or 0, tint and tint[2] or 0, tint and tint[3] or 0, tint and (tint[4] or 1) or 0)
					-- row.glow: a soft green light from the left (a new find)
					if row.glow and not r.glow then
						r.glow = r:CreateTexture(nil, "BORDER")
						r.glow:SetPoint("TOPLEFT")
						r.glow:SetPoint("BOTTOMRIGHT", r, "BOTTOM")
						Fade(r.glow, false, { 0.3, 0.95, 0.4 })
						r.glow:SetAlpha(0.45)
					end
					if r.glow then r.glow:SetShown(row.glow and true or false) end
					if row.selected then ns.PaintMark(r.mark) end
					r.mark:SetShown(row.selected and true or false)
					local indent = row.indent or 0
					r.chev:SetShown(row.open ~= nil)
					if row.open ~= nil then
						local ui = UI()
						r.chev:SetTexture(ui and (ui:Art("VendorFloor") .. (row.open and "chevron_down" or "chevron_right")) or nil)
						r.chev:SetVertexColor(C().muted[1], C().muted[2], C().muted[3], 1)
						r.chev:ClearAllPoints()
						r.chev:SetPoint("LEFT", pos[1].x - 2, 0)
					end
					local ix = pos[1].x + 12 + indent
					-- row.guide: a vertical line through the row and a short tick to its icon
					local gx = pos[1].x + 12 + floor(indent / 2)
					r.guide:SetShown(row.guide and true or false)
					r.guideTick:SetShown(row.guide and true or false)
					if row.guide then
						local gc = C().goldDim or C().muted or lc
						r.guide:ClearAllPoints()
						r.guide:SetPoint("TOPLEFT", r, "TOPLEFT", gx, 0)
						r.guide:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", gx, 0)
						r.guide:SetVertexColor(gc[1], gc[2], gc[3], 0.8)
						r.guideTick:ClearAllPoints()
						r.guideTick:SetPoint("LEFT", r, "LEFT", gx, 0)
						r.guideTick:SetWidth(max(ix - gx - 3, 2))
						r.guideTick:SetVertexColor(gc[1], gc[2], gc[3], 0.8)
					end
					local small = row.small and true or false
					local iconSize = small and rowH - 18 or rowH - 12
					r.icon:SetSize(iconSize, iconSize)
					r.icon:SetShown(row.icon ~= nil)
					if row.icon then
						r.icon:SetTexture(row.icon)
						r.icon:ClearAllPoints()
						r.icon:SetPoint("LEFT", ix, 0)
						r.icon:SetDesaturated(row.struck and true or false)
						ix = ix + iconSize + 6
					end
					for j = 1, #cols do
						local fs, sub = r.cells[j], r.subs[j]
						local x, w = pos[j].x, pos[j].w
						if j == 1 then w, x = w - (ix - x), ix end
						if j == 1 and row.wide then w = lineW - x - 8 end -- one text over the whole line
						if j == 1 and row.center then x, w = 8, lineW - 16 end -- a heading between the rows
						if j == 1 then fs:SetJustifyH(row.center and "CENTER" or cols[1].justify or "LEFT") end
						local hasSub = row.subs and row.subs[j] and row.subs[j] ~= ""
						fs:ClearAllPoints()
						sub:ClearAllPoints()
						fs:SetPoint("LEFT", r, "LEFT", x, hasSub and 6 or 0)
						fs:SetWidth(max(w, 10))
						sub:SetPoint("LEFT", r, "LEFT", x, -7)
						sub:SetWidth(max(w, 10))
						-- row.small: the font two points smaller (Kit.Fit starts from vfSize)
						if not fs.vfBase then
							local _, size = fs:GetFont()
							fs.vfBase = fs.vfSize or size
						end
						if fs.vfBase then fs.vfSize = small and fs.vfBase - 2 or fs.vfBase end
						fs:SetWordWrap(false)
						fs:SetHeight(0)
						Kit.Fit(fs, row.cells[j] or "", 7)
						-- still too wide at the smallest size (round 10, "Potion of Demon Sla…"): two lines
						-- where the row has no small text under it, never cut
						-- (the unbounded width: a cut text can measure as wide as its room)
						if not hasSub and ((fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth()) > max(w, 10) + 0.5 then
							fs:SetWordWrap(true)
							if fs.SetMaxLines then fs:SetMaxLines(2) end
							fs:SetHeight(rowH - 4)
						end
						Kit.Color(fs, row.colors and row.colors[j] or C().text)
						Kit.Fit(sub, hasSub and row.subs[j] or "", 7)
						Kit.Color(sub, row.subColors and row.subColors[j] or C().muted)
					end
					if row.struck and not r.strike then
						r.strike = r:CreateTexture(nil, "OVERLAY")
						r.strike:SetTexture(WHITE)
						r.strike:SetHeight(1)
						r.strike:SetVertexColor(C().muted[1], C().muted[2], C().muted[3], 0.9)
						r.strike:SetPoint("LEFT", r.cells[1], "LEFT", 0, 0)
					end
					if r.strike then
						r.strike:SetShown(row.struck and true or false)
						r.strike:SetWidth(max(min(r.cells[1]:GetStringWidth() or 0, r.cells[1]:GetWidth() or 0), 1))
					end
					-- a button at the end of the line (row.button = { text, onClick, tip, enabled }), in the
					-- last column (keep it without title and about 64 wide for it)
					local bt = row.button
					if bt and not r.btn and ns.FlatButton then
						r.btn = ns.FlatButton(r, 56, 22)
						r.btn:SetScript("OnClick", function(btn)
							local cur = btn:GetParent().row
							if cur and cur.button and cur.button.onClick then cur.button.onClick(cur) end
						end)
						r.btn:SetScript("OnEnter", function(btn)
							local cur = btn:GetParent().row
							local tip = cur and cur.button and cur.button.tip
							if not tip then return end
							GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
							GameTooltip:SetText(tip[1] or "", 1, 1, 1)
							for k = 2, #tip do GameTooltip:AddLine(tip[k], 0.8, 0.8, 0.8, true) end
							GameTooltip:Show()
						end)
						r.btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
						ns.TipGone(r.btn)
					end
					if r.btn then
						r.btn:SetShown(bt ~= nil)
						if bt then
							local last = pos[#cols]
							r.btn:ClearAllPoints()
							r.btn:SetPoint("LEFT", r, "LEFT", last.x, 0)
							r.btn:SetWidth(max(min(last.w, 72), 40))
							r.btn:SetText(bt.text or "")
							Kit.Fit(r.btn:GetFontString(), bt.text or "")
							r.btn:SetEnabled(bt.enabled ~= false)
							-- bt.check (true/false): the button is a tick box
							if bt.check ~= nil and not r.btn.mark then
								r.btn.mark = r.btn:CreateTexture(nil, "OVERLAY")
								r.btn.mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
								r.btn.mark:SetSize(22, 22)
								r.btn.mark:SetPoint("CENTER")
							end
							if r.btn.mark then r.btn.mark:SetShown(bt.check == true) end
							-- "partial": a small square, some but not all are ticked
							if bt.check == "partial" and not r.btn.part then
								r.btn.part = r.btn:CreateTexture(nil, "OVERLAY")
								r.btn.part:SetTexture(WHITE)
								r.btn.part:SetSize(10, 10)
								r.btn.part:SetPoint("CENTER")
								local g = C().gold or { 1, 0.82, 0 }
								r.btn.part:SetVertexColor(g[1], g[2], g[3], 1)
							end
							if r.btn.part then r.btn.part:SetShown(bt.check == "partial") end
						end
					end
					r:Show()
				else
					r:Hide()
				end
			end
		end
		if self.empty then self.empty:SetShown(#self.data == 0) end
		ns.Rehover(self.lines)
	end

	-- The text shown while the table has no rows.
	function t:SetEmpty(text)
		if not self.empty then
			self.empty = Kit.Text(self, { template = "GameFontHighlight", justify = "CENTER", color = C().muted, wrap = true })
			self.empty:SetPoint("LEFT", 30, 0)
			self.empty:SetPoint("RIGHT", -30, 0)
		end
		self.empty:SetText(text)
		self.empty:SetShown(#self.data == 0)
	end

	t:SetScript("OnSizeChanged", function(self) self:Render() end)
	return t
end

-- Opens an item's listings on the Search tab (the Buy side), else names it in the chat. Without an
-- item ID (an item the client has not loaded yet) the Search tab searches its exact name. qty: the
-- amount set for a commodity (the purchase stays the player's click).
function Kit.OpenListings(id, name, qty)
	if id and ns.BuySearchItem then
		ns.BuySearchItem(id, qty, name)
	elseif name and ns.BuySearchTerm then
		ns.BuySearchTerm(name, { exact = true })
	elseif ns.Print then
		ns.Print(L["Search the auction house for %s."]:format(name or (id and ns.ItemLink and ns.ItemLink(id)) or "?"))
	end
end
