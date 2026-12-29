-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- The list of search groups on Buy > Groups, in one of two looks (db.groupLook, Ben's designs C and A):
-- "compact" (default): one line per group with tick box, class icon, short name, suffix chip,
-- levels and finds, optional class filter chips on top (db.groupClassChips); "classic": folder bands, class colours, group name in
-- full. Both: zebra rows, the selected look of the Sell and Profit lists, an x on hover to delete.
--
-- A row: { cells = { name, finds }, indent, folder, open, selected, button = { check, onClick, tip },
-- del = { onClick, tip }, onClick(row, mouseButton), tip(row) }; a group also class, short, suffix,
-- levels, count (finds, nil before a search) and new (a new continuous find); a folder also label.
-- A category (cat, both looks): label, icon (the library's art), size (its groups), count, open, off
-- (nothing in it ticked: shown muted).

local _, ns = ...
local max, min, ceil, floor = math.max, math.min, math.ceil, math.floor
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })

local WHITE = "Interface\\Buttons\\WHITE8X8"
local CHECK = "Interface\\Buttons\\UI-CheckBox-Check"
local CLASS_ICONS = "Interface\\TargetingFrame\\UI-Classes-Circles"
local HEIGHTS = { compact = { folder = 24, group = 24, cat = 34 }, classic = { folder = 30, group = 28, cat = 36 } }
local CHIP_H = 18
local FOLD_W = 24
local RED = { 1, 0.42, 0.37 }

local function Art(name)
	local ui = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	local path = ui and ui.Art and ui:Art("VendorFloor")
	return type(path) == "string" and (path .. name) or nil
end

local function ClassColor(class)
	local colors = rawget(_G, "RAID_CLASS_COLORS")
	local c = class and type(colors) == "table" and colors[class]
	if c then return { c.r, c.g, c.b } end
end

local function TextWidth(fs)
	local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs.GetStringWidth and fs:GetStringWidth()
	return type(w) == "number" and w or 0
end

local function Gradient(tex, from, to)
	tex:SetTexture(WHITE)
	if CreateColor and tex.SetGradient and pcall(tex.SetGradient, tex, "HORIZONTAL",
		CreateColor(from[1], from[2], from[3], from[4]), CreateColor(to[1], to[2], to[3], to[4])) then return end
	tex:SetVertexColor(from[1], from[2], from[3], from[4])
end

local function ShowTip(owner, lines)
	if not (lines and lines[1]) then return end
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(lines[1], 1, 1, 1)
	for k = 2, #lines do GameTooltip:AddLine(lines[k], 0.8, 0.8, 0.8, true) end
	GameTooltip:Show()
end

local function Over(frame) return frame.IsMouseOver and frame:IsMouseOver() and true or false end

function ns.GroupList(parent)
	local Kit, C = ns.Kit, ns.C
	local t = Kit.Panel(parent, C.panel)
	t.look, t.offset, t.data, t.lines, t.chips, t.chipData = "compact", 0, {}, {}, {}, {}
	local lc = C.line or { 0.3, 0.3, 0.3, 1 }

	local headName = Kit.Text(t, { template = "GameFontNormalSmall", color = C.muted })
	headName:SetPoint("TOPLEFT", 9, -7)
	local headFinds = Kit.Text(t, { template = "GameFontNormalSmall", color = C.muted, justify = "RIGHT" })
	headFinds:SetPoint("TOPRIGHT", -9, -7)

	local function Width()
		local w = t:GetWidth()
		if type(w) ~= "number" or w <= 0 then w = t.fixedWidth or 270 end
		return w
	end

	local function Chip(i)
		local b = t.chips[i]
		if b then return b end
		b = CreateFrame("Button", nil, t, "BackdropTemplate")
		ns.Flat(b, C.well, C.line)
		b.fs = Kit.Text(b, { justify = "CENTER" })
		b.fs:SetPoint("CENTER", 0, 0)
		b:SetScript("OnClick", function(self) if self.chip and self.chip.onClick then self.chip.onClick() end end)
		t.chips[i] = b
		return b
	end

	-- The button at the head's right end that closes or opens everything: two chevrons, up or down.
	local function FoldButton()
		local b = CreateFrame("Button", nil, t, "BackdropTemplate")
		b:SetSize(FOLD_W, CHIP_H)
		b:SetPoint("TOPRIGHT", t, "TOPRIGHT", -5, -5)
		ns.Flat(b, C.well, C.line)
		b.marks = {}
		for i = 1, 2 do
			local tex = b:CreateTexture(nil, "ARTWORK")
			tex:SetTexture(Art("chevron_down"))
			tex:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
			tex:SetSize(10, 10)
			tex:SetPoint("CENTER", 0, i == 1 and 2.5 or -2.5)
			b.marks[i] = tex
		end
		b:SetScript("OnClick", function()
			if not t.foldAll then return end
			t.foldAll.onClick()
			if Over(b) then ShowTip(b, t.foldAll and t.foldAll.tip) end
		end)
		b:SetScript("OnEnter", function(self)
			ns.Flat(self, C.well, C.gold)
			ShowTip(self, t.foldAll and t.foldAll.tip)
		end)
		b:SetScript("OnLeave", function(self)
			ns.Flat(self, C.well, C.line)
			GameTooltip:Hide()
		end)
		ns.TipGone(b)
		return b
	end

	-- The head's height: the column titles (classic) or the filter chips, on as many lines as needed.
	local function Head()
		local classic = t.look == "classic"
		headName:SetShown(classic)
		headFinds:SetShown(classic)
		if classic then
			headName:SetText(L["Group"]:upper())
			headFinds:SetText(L["Finds"]:upper())
		end
		local x, y, width, shown = 5, 5, Width(), 0
		if t.foldAll then
			t.fold = t.fold or FoldButton()
			-- up: a click closes everything
			local top, bottom = 0, 1
			if t.foldAll.open then top, bottom = 1, 0 end
			for _, tex in ipairs(t.fold.marks) do tex:SetTexCoord(0, 1, top, bottom) end
		end
		if t.fold then t.fold:SetShown(t.foldAll ~= nil) end
		-- "Select all" leads the head: before the chips (compact), above the column titles (classic)
		local all = {}
		all[1] = t.selectAll
		if not classic then
			for _, chip in ipairs(t.chipData) do all[#all + 1] = chip end
		end
		local top = classic and t.selectAll and -(CHIP_H + 12) or -7
		headName:SetPoint("TOPLEFT", 9, top)
		headFinds:SetPoint("TOPRIGHT", -9, top)
		for i, chip in ipairs(all) do
			local b = Chip(i)
			b.chip, shown = chip, i
			b.fs:SetText(chip.text)
			local w = ceil(max(TextWidth(b.fs), 4 * #chip.text) + 12)
			-- the first line leaves room for the button at its end
			local right = width - 5 - (t.foldAll and y == 5 and FOLD_W + 3 or 0)
			if x + w > right and x > 5 then x, y = 5, y + CHIP_H + 3 end
			b:SetSize(w, CHIP_H)
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", t, "TOPLEFT", x, -y)
			local color = chip.color or C.text
			if chip.on then
				ns.Flat(b, C.gold, C.gold)
				b.fs:SetTextColor((C.dark or C.bg)[1], (C.dark or C.bg)[2], (C.dark or C.bg)[3])
				b.fs:SetShadowOffset(0, 0) -- dark text on gold needs none
			else
				ns.Flat(b, C.well, C.line)
				b.fs:SetTextColor(color[1], color[2], color[3])
				b.fs:SetShadowOffset(1, -1)
			end
			b:Show()
			x = x + w + 3
		end
		for i = shown + 1, #t.chips do t.chips[i]:Hide() end
		if classic then return t.selectAll and 24 + CHIP_H + 5 or 24 end
		return shown > 0 and y + CHIP_H + 4 or 1
	end

	local function RowHeight(row)
		local h = HEIGHTS[t.look] or HEIGHTS.compact
		if row.item then return row.head and 20 or 26 end
		if row.widget then return 34 end
		return row.cat and h.cat or row.folder and h.folder or h.group
	end

	local function Line(i)
		local r = CreateFrame("Button", nil, t)
		r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		r.bg = r:CreateTexture(nil, "BACKGROUND")
		r.bg:SetAllPoints()
		r.bg:SetTexture(WHITE)
		r.band = r:CreateTexture(nil, "BACKGROUND", nil, 1)
		r.band:SetAllPoints()
		r.mark = r:CreateTexture(nil, "BACKGROUND", nil, 2)
		r.mark:SetAllPoints()
		Kit.RowLines(r, lc)
		r.chev = r:CreateTexture(nil, "ARTWORK")
		r.chev:SetSize(10, 10)
		r.icon = r:CreateTexture(nil, "ARTWORK")
		r.name = Kit.Text(r, { template = "GameFontHighlight" })
		r.sub = Kit.Text(r, { color = C.muted, justify = "RIGHT" })
		r.chip = CreateFrame("Frame", nil, r, "BackdropTemplate")
		ns.Flat(r.chip, C.well, C.line)
		r.chip.fs = Kit.Text(r.chip, { justify = "CENTER" })
		r.chip.fs:SetPoint("CENTER", 0, 0)
		-- the finds badge, glowing while it holds a new continuous find
		r.glow = r:CreateTexture(nil, "BORDER")
		r.glow:SetTexture(Art("glow") or WHITE)
		if r.glow.SetBlendMode then r.glow:SetBlendMode("ADD") end
		r.glow:SetVertexColor(0.35, 0.95, 0.45, 0.7)
		r.badgeBg = r:CreateTexture(nil, "BORDER", nil, 1)
		r.badgeBg:SetTexture(WHITE)
		r.badge = Kit.Text(r, { justify = "CENTER" })

		r.tick = CreateFrame("Button", nil, r, "BackdropTemplate")
		r.tick:SetSize(14, 14)
		ns.Flat(r.tick, C.well, C.line)
		r.tick.mark = r.tick:CreateTexture(nil, "OVERLAY")
		r.tick.mark:SetTexture(CHECK)
		r.tick.mark:SetSize(20, 20)
		r.tick.mark:SetPoint("CENTER")
		r.tick.part = r.tick:CreateTexture(nil, "OVERLAY")
		r.tick.part:SetTexture(WHITE)
		r.tick.part:SetSize(7, 7)
		r.tick.part:SetPoint("CENTER")
		r.tick.part:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)

		r.del = CreateFrame("Button", nil, r, "BackdropTemplate")
		r.del:SetSize(16, 16)
		ns.Flat(r.del, C.well, RED)
		r.del.x = r.del:CreateTexture(nil, "OVERLAY")
		r.del.x:SetSize(10, 10)
		r.del.x:SetPoint("CENTER")
		r.del.x:SetTexture(Art("close") or "Interface\\Buttons\\UI-StopButton")
		r.del.x:SetVertexColor(RED[1], RED[2], RED[3], 1)
		r.del:Hide()

		local function Hover()
			local row = r.row
			r.del:SetShown(row and row.del and (Over(r) or Over(r.del)) and true or false)
		end
		r.tick:SetScript("OnClick", function()
			local row = r.row
			if row and row.button and row.button.onClick then row.button.onClick(row) end
		end)
		r.tick:SetScript("OnEnter", function(self) ShowTip(self, r.row and r.row.button and r.row.button.tip) end)
		r.tick:SetScript("OnLeave", function() GameTooltip:Hide() Hover() end)
		r.del:SetScript("OnClick", function()
			local row = r.row
			if row and row.del then row.del.onClick(row) end
		end)
		r.del:SetScript("OnEnter", function(self)
			self:Show()
			ShowTip(self, r.row and r.row.del and r.row.del.tip)
		end)
		r.del:SetScript("OnLeave", function() GameTooltip:Hide() Hover() end)
		r:SetScript("OnClick", function(self, button)
			if self.row and self.row.onClick then self.row.onClick(self.row, button) end
		end)
		r:SetScript("OnEnter", function(self)
			self.del:SetShown(self.row and self.row.del and true or false)
			ShowTip(self, self.row and self.row.tip and self.row.tip(self.row))
		end)
		r:SetScript("OnLeave", function() GameTooltip:Hide() Hover() end)
		r:SetScript("OnMouseWheel", function(_, delta) t:Scroll(delta) end)
		ns.TipGone(r)
		ns.TipGone(r.tick)
		ns.TipGone(r.del)
		t.lines[i] = r
		return r
	end

	local function Left(region, r, x)
		region:ClearAllPoints()
		region:SetPoint("LEFT", r, "LEFT", x, 0)
	end

	-- The finds badge: its right edge at right, returns the room it takes.
	local function Badge(r, row, right)
		local text = row.count and tostring(row.count) or "–"
		r.badge:SetWidth(0)
		r.badge:SetText(text)
		local w = ceil(max(TextWidth(r.badge) + 8, 7 * #text + 6, 22))
		r.badge:SetWidth(w)
		Left(r.badge, r, right - w)
		Left(r.badgeBg, r, right - w)
		r.badgeBg:SetSize(w, 14)
		local some = (tonumber(row.count) or 0) > 0
		r.badgeBg:SetShown(some)
		r.badgeBg:SetVertexColor(C.goldDim and C.goldDim[1] or 0.17, C.goldDim and C.goldDim[2] or 0.13,
			C.goldDim and C.goldDim[3] or 0.08, 1)
		Kit.Color(r.badge, row.new and { 0.45, 1, 0.55 } or some and C.gold or C.muted)
		r.glow:SetShown(row.new and true or false)
		if row.new then
			r.glow:ClearAllPoints()
			r.glow:SetPoint("CENTER", r.badge, "CENTER", 0, 0)
			r.glow:SetSize(w + 22, 30)
		end
		r.badge:Show()
		return w
	end

	local function Name(fs, text, room, height, color)
		fs:SetWordWrap(false)
		fs:SetHeight(0)
		fs:SetWidth(max(room, 20))
		Kit.Fit(fs, text, 9)
		if TextWidth(fs) > room + 0.5 then
			fs:SetWordWrap(true)
			if fs.SetMaxLines then fs:SetMaxLines(2) end
			fs:SetHeight(height - 2)
		end
		Kit.Color(fs, color)
	end

	-- A category: tick, icon, name with the number of its groups, finds and the arrow at the edge.
	local function PaintCat(r, row, width)
		r:SetHeight(RowHeight(row))
		r.bg:SetVertexColor(1, 1, 1, 0)
		r.band:SetTexture(WHITE)
		r.band:SetVertexColor(0.165, 0.129, 0.075, row.open and 1 or 0.55)
		for _, part in ipairs({ r.band, r.tick, r.chev, r.icon }) do part:Show() end
		for _, part in ipairs({ r.mark, r.del, r.chip, r.sub, r.badge, r.badgeBg, r.glow }) do part:Hide() end
		r.tick.mark:SetShown(row.button.check == true)
		r.tick.part:SetShown(row.button.check == "partial")
		Left(r.tick, r, 8)
		local color = row.off and C.muted or C.gold
		r.icon:SetTexture(Art(row.icon))
		r.icon:SetTexCoord(0, 1, 0, 1)
		r.icon:SetVertexColor(color[1], color[2], color[3], 1)
		r.icon:SetSize(16, 16)
		Left(r.icon, r, 30)
		r.chev:SetShown(row.open ~= nil)
		r.chev:SetTexture(Art(row.open and "chevron_down" or "chevron_right"))
		r.chev:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 1)
		Left(r.chev, r, width - 18)
		local right = width - 24
		right = right - Badge(r, row, right) - 6
		Left(r.name, r, 53)
		local muted = ("|cff%02x%02x%02x"):format(floor(C.muted[1] * 255), floor(C.muted[2] * 255), floor(C.muted[3] * 255))
		Name(r.name, row.label .. "  " .. muted .. row.size .. "|r", right - 53, RowHeight(row), row.off and C.muted or C.text)
	end

	-- A watched item: name, your limit and the price now (green within the limit); head: the titles over
	-- them; a widget (the line to add one) fills its row.
	local function PaintItem(r, row, width, even)
		r:SetHeight(RowHeight(row))
		r.bg:SetVertexColor(1, 1, 1, even and not row.head and 0.035 or 0)
		for _, part in ipairs({ r.band, r.tick, r.chev, r.icon, r.mark, r.del, r.chip, r.sub, r.badge, r.badgeBg, r.glow }) do part:Hide() end
		if row.widget then
			r.name:SetText("")
			row.widget:SetFrameLevel(r:GetFrameLevel() + 2)
			row.widget:ClearAllPoints()
			row.widget:SetPoint("TOPLEFT", r, "TOPLEFT", 30, -4)
			row.widget:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -6, 4)
			row.widget:Show()
			t.widget, t.widgetOn = row.widget, true
			return
		end
		if not r.limit then
			r.limit, r.now = Kit.Text(r, { justify = "RIGHT" }), Kit.Text(r, { justify = "RIGHT" })
		end
		Left(r.del, r, width - 18)
		if Over(r) then r.del:SetShown(row.del ~= nil) end
		local right = width - 22
		for i, fs in ipairs({ r.now, r.limit }) do
			local text = row.item[i == 1 and 3 or 2]
			fs:SetWidth(62)
			Kit.Fit(fs, text, 8)
			Kit.Color(fs, row.head and C.muted or i == 1 and (row.hit and { 0.44, 0.81, 0.48 } or C.muted) or C.text)
			Left(fs, r, right - 62)
			fs:Show()
			right = right - 66
		end
		Left(r.name, r, 30)
		Name(r.name, row.item[1], right - 30, RowHeight(row), row.head and C.muted or C.text)
	end

	local function Paint(r, row, width, even)
		if r.limit then
			r.limit:Hide()
			r.now:Hide()
		end
		if row.item or row.widget then return PaintItem(r, row, width, even) end
		if row.cat then return PaintCat(r, row, width) end
		local classic, height = t.look == "classic", RowHeight(row)
		r:SetHeight(height)
		r.bg:SetVertexColor(1, 1, 1, even and 0.035 or 0)
		r.band:SetShown(row.folder ~= nil)
		if row.folder then
			if classic then
				Gradient(r.band, { 0.227, 0.173, 0.086, 1 }, { 0.149, 0.118, 0.071, 1 })
			else
				r.band:SetTexture(WHITE)
				r.band:SetVertexColor(0.165, 0.129, 0.075, 1)
			end
		end
		if row.selected then ns.PaintMark(r.mark) end
		r.mark:SetShown(row.selected and true or false)
		r.del:Hide()
		if Over(r) then r.del:SetShown(row.del ~= nil) end

		-- the right side, from the edge: x, then (classic) tick and finds, (compact) finds and levels
		local right = width - 2
		Left(r.del, r, right - 16)
		right = right - 20
		local x = 6 + (row.indent or 0)
		r.tick:SetShown(row.button ~= nil)
		if row.button then
			r.tick.mark:SetShown(row.button.check == true)
			r.tick.part:SetShown(row.button.check == "partial")
			if classic then
				Left(r.tick, r, right - 14)
				right = right - 20
			else
				Left(r.tick, r, x)
				x = x + 19
			end
		end
		r.chev:SetShown(row.folder ~= nil)
		if row.folder then
			r.chev:SetTexture(Art(row.open and "chevron_down" or "chevron_right"))
			r.chev:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
			Left(r.chev, r, x)
			x = x + 15
		end
		local color = ClassColor(row.class)
		local iconSize = classic and (row.folder and 16 or 18) or 14
		local icon = false
		if row.folder then
			if classic then
				r.icon:SetTexture(Art("layers"))
				r.icon:SetTexCoord(0, 1, 0, 1)
				r.icon:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
				icon = true
			end
		else
			local coords = rawget(_G, "CLASS_ICON_TCOORDS")
			local at = row.class and type(coords) == "table" and coords[row.class]
			if at then
				r.icon:SetTexture(CLASS_ICONS)
				r.icon:SetTexCoord(at[1], at[2], at[3], at[4])
				r.icon:SetVertexColor(1, 1, 1, 1)
			else
				-- any class; a material group
				r.icon:SetTexture(Art(row.mat and "layers" or "users"))
				r.icon:SetTexCoord(0, 1, 0, 1)
				r.icon:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 1)
			end
			icon = true
		end
		r.icon:SetShown(icon)
		if icon then
			r.icon:SetSize(iconSize, iconSize)
			Left(r.icon, r, x)
			x = x + iconSize + 5
		end

		r.chip:Hide()
		r.sub:Hide()
		r.badge:Hide()
		r.badgeBg:Hide()
		r.glow:Hide()
		if row.folder then
			if classic then
				right = right - Badge(r, { count = row.cells[2] }, right) - 6
			else
				local n = tonumber(row.cells[2])
				if n then
					r.sub:SetWidth(0)
					r.sub:SetText(L["Finds: %d"]:format(n))
					local w = ceil(max(TextWidth(r.sub), 40))
					r.sub:SetWidth(w)
					Left(r.sub, r, right - w)
					r.sub:Show()
					right = right - w - 6
				end
			end
			Left(r.name, r, x)
			Name(r.name, classic and row.cells[1] or row.label or row.cells[1], right - x, height, C.gold)
			return
		end

		right = right - Badge(r, row, right) - 4
		if not classic and row.levels and row.levels ~= "" then
			-- "2 items" of a material group needs more room than "21-35"
			local w = 36
			if row.mat then
				r.sub:SetWidth(0)
				r.sub:SetText(row.levels)
				w = min(max(ceil(TextWidth(r.sub)) + 1, 36), 64)
			end
			r.sub:SetWidth(w)
			Kit.Fit(r.sub, row.levels, 8)
			Left(r.sub, r, right - w)
			r.sub:Show()
			right = right - w - 3
		end
		local chipW = 0
		if not classic and row.suffix then
			r.chip.fs:SetText(row.suffix)
			chipW = ceil(max(TextWidth(r.chip.fs), 5 * #row.suffix) + 8)
			Kit.Color(r.chip.fs, color or C.gold)
			r.chip:SetSize(chipW, 15)
		end
		local text = classic and row.cells[1] or row.short or row.cells[1]
		local room = right - x - (chipW > 0 and chipW + 4 or 0)
		Left(r.name, r, x)
		Name(r.name, text, room, height, classic and color or C.text)
		if chipW > 0 then
			Left(r.chip, r, x + min(ceil(TextWidth(r.name)) + 5, room + 4))
			r.chip:Show()
		end
	end

	-- the last offset that still fills the list
	local function MaxOffset(avail)
		local used = 0
		for i = #t.data, 1, -1 do
			used = used + RowHeight(t.data[i])
			if used > avail then return i end
		end
		return 0
	end

	local function Room(top)
		local h = t:GetHeight()
		if type(h) ~= "number" or h <= 0 then h = t.fixedHeight or 400 end
		return h - top - 1
	end

	function t:Render()
		local top, width = Head(), Width() - 2
		local avail = Room(top)
		local last = MaxOffset(avail)
		self.offset = min(max(self.offset, 0), last)
		self.bar = self.bar or Kit.ScrollBar(self)
		width = width - self.bar:Update(top, last, self.offset, #self.data - last, #self.data)
		local y, n = 0, 0
		self.widgetOn = false
		for i = self.offset + 1, #self.data do
			local row = self.data[i]
			local h = RowHeight(row)
			if y + h > avail then break end
			n = n + 1
			local r = self.lines[n] or Line(n)
			r.row = row
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", self, "TOPLEFT", 1, -top - y)
			r:SetWidth(width)
			Paint(r, row, width, i % 2 == 0)
			r:Show()
			y = y + h
		end
		-- only when its row is out of sight: hiding it would take the cursor out of its field
		if self.widget and not self.widgetOn then self.widget:Hide() end
		for i = n + 1, #self.lines do
			self.lines[i].row = nil
			self.lines[i]:Hide()
		end
		if self.empty then self.empty:SetShown(#self.data == 0) end
		if ns.Rehover then ns.Rehover(self.lines) end
	end

	function t:Scroll(delta)
		self.offset = self.offset - delta * 2
		self:Render()
	end

	function t:SetRows(rows)
		self.data = rows or {}
		self:Render()
	end

	-- look: "compact" or "classic"; chips: { { text, on, color, onClick } } (compact only);
	-- selectAll: { text, onClick }, or nil without groups; foldAll: { open (something is), onClick, tip }
	function t:SetLook(look, chips, selectAll, foldAll)
		self.look = look == "classic" and "classic" or "compact"
		self.chipData, self.selectAll, self.foldAll = chips or {}, selectAll, foldAll
	end

	function t:SetEmpty(text)
		if not self.empty then
			self.empty = Kit.Text(self, { template = "GameFontHighlight", justify = "CENTER", color = C.muted, wrap = true })
			self.empty:SetPoint("LEFT", 20, 0)
			self.empty:SetPoint("RIGHT", -20, 0)
		end
		self.empty:SetText(text)
		self.empty:SetShown(#self.data == 0)
	end

	t:EnableMouseWheel(true)
	t:SetScript("OnMouseWheel", function(self, delta) self:Scroll(delta) end)
	t:SetScript("OnSizeChanged", function(self) self:Render() end)
	return t
end
