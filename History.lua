-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- The Price history tab of the Buy side (#119 item 3): per item a small chart of the daily low
-- and median price and a table of the days, from VendorFloor's own history only:
-- db.prices[pk][day] (the daily median, also filled by the Auctionator import of #97),
-- db.marketHistory[pk] (Market Flips: medians and the units listed per day) and
-- db.lowDays[pk][day] (the lowest price of each day, Prices.lua).
-- ns.ShowPriceHistory(itemID) opens an item here (e.g. from the Search tab).

local _, ns = ...
local floor, max = math.floor, math.max
local tremove, tinsert = table.remove, table.insert
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local Kit = ns.Kit
local GetItemInfo = ns.GetItemInfo

local H = {}
ns.History = H
H.DAYS = 21
H.MAX_RECENT = 8

local ui
local current -- itemID shown

local function Today() return floor(time() / 86400) end

local function DayName(day)
	local t = day * 86400 + 43200
	return date and tostring(date("%a %d.%m.", t)) or tostring(day)
end

-- { [day] = { low, median, units } } of the last H.DAYS days, and the days in order.
function H.Series(id)
	local db = ns.db
	local pk = ns.PlainKey and ns.PlainKey(id)
	local out, days = {}, {}
	if not (db and pk) then return out, days end
	local from = Today() - H.DAYS + 1
	local function put(day, field, v)
		day = tonumber(day)
		if not day or day < from or type(v) ~= "number" then return end
		local d = out[day]
		if not d then
			d = {}
			out[day] = d
			days[#days + 1] = day
		end
		if field == "median" and d.median then return end -- VendorFloor's own daily median first
		d[field] = v
	end
	for day, v in ns.Days.Each(db.prices and db.prices[pk]) do put(day, "median", v) end
	local mh = db.marketHistory and db.marketHistory[pk]
	if type(mh) == "table" then
		for day, v in ns.Days.Each(mh.days) do put(day, "median", v) end
		for day, v in ns.Days.Each(mh.units) do put(day, "units", v) end
	end
	for day, v in ns.Days.Each(db.lowDays and db.lowDays[pk]) do put(day, "low", v) end
	table.sort(days)
	return out, days
end

local function Remember(id)
	local db = ns.db
	if not db then return end
	db.historyRecent = type(db.historyRecent) == "table" and db.historyRecent or {}
	local r = db.historyRecent
	for i = #r, 1, -1 do if r[i] == id then tremove(r, i) end end
	tinsert(r, 1, id)
	for i = #r, H.MAX_RECENT + 1, -1 do r[i] = nil end
end

---------------------------------------------------------------------------
-- The chart: bars for the median (muted gold), a gold line with dots for the low
---------------------------------------------------------------------------

local function Chart(parent)
	local c = Kit.Panel(parent, ns.C.well)
	c.bars, c.dots, c.lines = {}, {}, {}
	c.axis = Kit.Text(c, { color = ns.C.muted })
	c.axis:SetPoint("TOPLEFT", 8, -6)
	function c:Draw(series, days)
		local w, h = self:GetWidth() - 20, self:GetHeight() - 34
		local top = 0
		for _, day in ipairs(days) do
			local d = series[day]
			top = max(top, d.median or 0, d.low or 0)
		end
		Kit.Fit(self.axis, top > 0 and L["Top: %s"]:format(Kit.Money(top)) or "")
		local n = H.DAYS
		local step = w / n
		local from = Today() - n + 1
		local gold, dim = ns.C.gold, ns.C.goldDim
		local prev
		for i = 1, n do
			local day = from + i - 1
			local d = series[day]
			local bar = self.bars[i]
			if not bar then
				bar = CreateFrame("Button", nil, self)
				bar.tex = bar:CreateTexture(nil, "ARTWORK")
				bar.tex:SetTexture("Interface\\Buttons\\WHITE8X8")
				bar.tex:SetPoint("BOTTOMLEFT")
				bar.tex:SetPoint("BOTTOMRIGHT")
				bar:SetScript("OnEnter", function(b)
					if not b.d then return end
					GameTooltip:SetOwner(b, "ANCHOR_TOP")
					GameTooltip:SetText(DayName(b.day), 1, 1, 1)
					GameTooltip:AddDoubleLine(L["Low"], Kit.Money(b.d.low), 0.8, 0.8, 0.8, 1, 1, 1)
					GameTooltip:AddDoubleLine(L["Median"], Kit.Money(b.d.median), 0.8, 0.8, 0.8, 1, 1, 1)
					if b.d.units then GameTooltip:AddDoubleLine(L["Listed"], tostring(b.d.units), 0.8, 0.8, 0.8, 1, 1, 1) end
					GameTooltip:Show()
				end)
				bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
				ns.TipGone(bar)
				self.bars[i] = bar
			end
			bar:ClearAllPoints()
			bar:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", 10 + (i - 1) * step + step * 0.15, 10)
			bar:SetSize(max(step * 0.7, 2), h)
			bar.d, bar.day = d, day
			local med = d and d.median
			bar.tex:SetHeight(med and top > 0 and max(med / top * h, 1) or 1)
			local col = day == Today() and gold or dim
			bar.tex:SetVertexColor(col[1], col[2], col[3], med and (day == Today() and 0.9 or 1) or 0.25)
			-- the low as a dot, joined to the day before
			local dot = self.dots[i]
			if not dot then
				dot = self:CreateTexture(nil, "OVERLAY")
				dot:SetTexture("Interface\\Buttons\\WHITE8X8")
				dot:SetSize(5, 5)
				self.dots[i] = dot
			end
			local low = d and d.low
			dot:SetShown(low ~= nil and top > 0)
			local x, y
			if low and top > 0 then
				x, y = 10 + (i - 0.5) * step, 10 + low / top * h
				dot:ClearAllPoints()
				dot:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
				dot:SetVertexColor(gold[1], gold[2], gold[3], 1)
			end
			local line = self.lines[i]
			if not line and self.CreateLine then
				line = self:CreateLine(nil, "OVERLAY")
				line:SetThickness(1.5)
				line:SetColorTexture(gold[1], gold[2], gold[3], 0.8)
				self.lines[i] = line
			end
			if line then
				if x and prev then
					line:SetStartPoint("BOTTOMLEFT", self, prev[1], prev[2])
					line:SetEndPoint("BOTTOMLEFT", self, x, y)
					line:Show()
				else
					line:Hide()
				end
			end
			prev = x and { x, y } or nil
		end
	end
	return c
end

---------------------------------------------------------------------------
-- The tab
---------------------------------------------------------------------------

-- Names the client has not loaded: asked for, and the tab drawn again when they arrive.
local waiting = {}
local loader = CreateFrame("Frame")
loader:SetScript("OnEvent", function(self, _, id)
	if not waiting[id] then return end
	waiting[id] = nil
	if not next(waiting) then self:UnregisterEvent("GET_ITEM_INFO_RECEIVED") end
	if H.Refresh then H.Refresh() end
end)

local function ItemName(id)
	local name = GetItemInfo(id)
	if not name and not waiting[id] and C_Item and C_Item.RequestLoadItemDataByID then
		waiting[id] = true
		loader:RegisterEvent("GET_ITEM_INFO_RECEIVED")
		C_Item.RequestLoadItemDataByID(id)
	end
	return name
end

local function Refresh()
	if not (ui and ui.root:IsVisible() and ns.db) then return end
	local db = ns.db
	-- recently viewed
	local recent = type(db.historyRecent) == "table" and db.historyRecent or {}
	Kit.LayChips(ui.chipBar, ui.chips, recent, "id", function(id) return ItemName(id) or ("#" .. id) end)
	ui.body:SetShown(current ~= nil)
	ui.empty:SetShown(current == nil)
	if not current then return end
	ItemName(current)
	local name, link, _, _, _, _, _, _, _, icon = GetItemInfo(current)
	ui.icon:SetTexture(icon or (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(current)) or 134400)
	Kit.Fit(ui.name, link or name or ("#" .. current))
	local pk = ns.PlainKey and ns.PlainKey(current)
	local usual = pk and ns.MarketValue and (ns.MarketValue(pk))
	local low = pk and ns.LowValue and ns.LowValue(pk)
	Kit.Fit(ui.summary, L["Usual price %s · latest low %s"]:format(Kit.Money(usual), Kit.Money(low)))
	local series, days = H.Series(current)
	ui.chart:Draw(series, days)
	local rows = {}
	for i = #days, 1, -1 do
		local d = series[days[i]]
		rows[#rows + 1] = { cells = { DayName(days[i]), Kit.Money(d.low), Kit.Money(d.median), d.units and tostring(d.units) or "–" } }
	end
	ui.table:SetRows(rows)
	ui.table:SetEmpty(L["No price history for this item yet: a full scan, a search or the fast scan adds a day."])
end
H.Refresh = Refresh

function ns.ShowPriceHistory(id)
	id = tonumber(id)
	if not id then return end
	current = id
	Remember(id)
	if ns.ShowBuyTab then ns.ShowBuyTab("Price history") end
	Refresh()
end

-- The strip above an item's auctions (2.1, sketch VF-Tabs-Tagesknopf-Bilanz): its price as a small line, the
-- usual price and the latest low; a click opens the price history. strip:SetItem(itemID).
function ns.HistoryStrip(parent)
	local C = ns.C
	local W, HIGH = 150, 26
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b:SetHeight(44)
	ns.Flat(b, C.panel, C.line)
	b.lines = {}
	b.text = Kit.Text(b, { template = "GameFontHighlight" })
	b.text:SetPoint("TOPLEFT", W + 28, -7)
	b.text:SetPoint("RIGHT", -10, 0)
	b.hint = Kit.Text(b, { color = C.muted })
	b.hint:SetPoint("BOTTOMLEFT", W + 28, 7)
	b.hint:SetPoint("RIGHT", -10, 0)
	b:SetScript("OnEnter", function(self) ns.Flat(self, C.panel, C.gold) end)
	b:SetScript("OnLeave", function(self) ns.Flat(self, C.panel, C.line) end)
	b:SetScript("OnClick", function(self) ns.ShowPriceHistory(self.id) end)
	local at -- when it was read
	-- the days' medians, else their lows, as one line
	local function Draw(self, series, days)
		local low, high, points = nil, nil, {}
		for _, day in ipairs(days) do
			local v = series[day].median or series[day].low
			if v then
				points[#points + 1] = { day, v }
				low, high = math.min(low or v, v), max(high or v, v)
			end
		end
		local first, span = days[1] or 0, max((days[#days] or 0) - (days[1] or 0), 1)
		local range = max((high or 0) - (low or 0), 1)
		local function At(p) return 12 + (p[1] - first) / span * W, 9 + (p[2] - low) / range * HIGH end
		for i = 1, max(#points - 1, #self.lines) do
			local line = self.lines[i]
			if points[i + 1] then
				if not line and self.CreateLine then
					line = self:CreateLine(nil, "ARTWORK")
					line:SetThickness(1.5)
					line:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
					self.lines[i] = line
				end
				if line then
					line:SetStartPoint("BOTTOMLEFT", self, At(points[i]))
					line:SetEndPoint("BOTTOMLEFT", self, At(points[i + 1]))
					line:Show()
				end
			elseif line then
				line:Hide()
			end
		end
		return #points
	end
	function b:SetItem(id)
		local now = GetTime()
		-- the list is drawn often: the history is read again only for another item or after a while
		if id == self.id and at and now - at < 5 then return end
		self.id, at = id, now
		local pk = ns.PlainKey and ns.PlainKey(id)
		local series, days = H.Series(id)
		local n = Draw(self, series, days)
		Kit.Fit(self.text, L["Usual price %s · latest low %s"]:format(Kit.Money(pk and ns.MarketValue and (ns.MarketValue(pk)) or nil),
			Kit.Money(pk and ns.LowValue and ns.LowValue(pk) or nil)))
		Kit.Fit(self.hint, n > 0 and L["Click: the price history of the last %d days."]:format(H.DAYS) or L["No price history yet. It grows with every scan and search."])
	end
	b:Hide()
	return b
end

local function Take()
	local text = ui.box:GetText() or ""
	local id = ns.ItemFromText and ns.ItemFromText(text) or tonumber(text:match("item:(%d+)") or text)
	if id then
		ui.box:SetText("")
		ui.box:ClearFocus()
		ns.ShowPriceHistory(id)
	elseif ns.Print then
		ns.Print(L["Item not found: try its full name, or shift-click it."])
	end
end

local function Build(parent)
	ui = { root = CreateFrame("Frame", nil, parent) }
	local root = ui.root
	root:SetPoint("TOPLEFT", 16, 0)
	root:SetPoint("BOTTOMRIGHT", -16, 0)
	local box = Kit.Edit(root, 240)
	box:SetPoint("TOPLEFT", 0, -6)
	if ns.ItemSuggest then ns.ItemSuggest(box) end
	ns.linkBoxes = ns.linkBoxes or {}
	ns.linkBoxes[box] = true
	box:SetScript("OnEnterPressed", function(self)
		if ns.ItemFieldEnter then ns.ItemFieldEnter(self, Take) else Take() end
	end)
	Kit.Tip(box, L["Item"], L["Type a name or shift-click an item, then Enter."])
	ui.box = box
	local show = ns.FlatButton(root, 80, 24)
	show:SetPoint("LEFT", box, "RIGHT", 8, 0)
	show:SetText(L["Show"])
	show:SetScript("OnClick", Take)
	local bar = CreateFrame("Frame", nil, root)
	bar:SetPoint("LEFT", show, "RIGHT", 16, 0)
	bar:SetPoint("RIGHT", root, "RIGHT", 0, 0)
	bar:SetHeight(24)
	ui.chipBar = bar
	ui.chips = {}
	for i = 1, H.MAX_RECENT do
		local chip = ns.FlatButton(bar, 80, 22)
		chip:SetScript("OnClick", function(self) ns.ShowPriceHistory(self.id) end)
		ui.chips[i] = chip
	end
	local body = CreateFrame("Frame", nil, root)
	body:SetPoint("TOPLEFT", 0, -40)
	body:SetPoint("BOTTOMRIGHT", 0, 0)
	ui.body = body
	local iconT = body:CreateTexture(nil, "ARTWORK")
	iconT:SetSize(32, 32)
	iconT:SetPoint("TOPLEFT", 0, 0)
	ui.icon = iconT
	local name = Kit.Text(body, { template = "GameFontNormalLarge" })
	name:SetPoint("TOPLEFT", iconT, "TOPRIGHT", 10, 0)
	name:SetPoint("RIGHT", body, "RIGHT", -10, 0)
	ui.name = name
	local summary = Kit.Text(body, { color = ns.C.muted })
	summary:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
	summary:SetPoint("RIGHT", body, "RIGHT", -10, 0)
	ui.summary = summary
	local title = Kit.Title(body, L["Last %d days"]:format(H.DAYS), 13)
	title:SetPoint("TOPLEFT", 0, -40)
	title:SetPoint("TOPRIGHT", 0, -40)
	local chart = Chart(body)
	chart:SetPoint("TOPLEFT", 0, -64)
	chart:SetPoint("TOPRIGHT", 0, -64)
	chart:SetHeight(150)
	ui.chart = chart
	local legend = Kit.Text(body, { color = ns.C.muted, justify = "RIGHT" })
	legend:SetPoint("TOPRIGHT", chart, "TOPRIGHT", -8, -6)
	legend:SetText(Kit.Hex(ns.C.gold) .. "●|r " .. L["Low"] .. "   " .. Kit.Hex(ns.C.goldDim) .. "■|r " .. L["Median"])
	local tbl = Kit.Table(body, {
		{ title = L["Day"] },
		{ title = L["Low"], width = 120, justify = "RIGHT" },
		{ title = L["Median"], width = 120, justify = "RIGHT" },
		{ title = L["Listed"], width = 90, justify = "RIGHT" },
	}, 24)
	tbl:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", 0, -10)
	tbl:SetPoint("BOTTOMRIGHT", 0, 0)
	ui.table = tbl
	local empty = Kit.Text(root, { template = "GameFontHighlight", justify = "CENTER", color = ns.C.muted, wrap = true })
	empty:SetPoint("LEFT", 40, 0)
	empty:SetPoint("RIGHT", -40, 0)
	empty:SetText(L["Pick an item above to see its daily low and median price from VendorFloor's own history."])
	ui.empty = empty
	root:SetScript("OnShow", Refresh)
	return root
end

Kit.Register("Price history", {
	label = L["Price history"], icon = "chart", sub = true, -- a page of Search (2.1)
	Build = Build,
	Show = function() if ui then Refresh() end end,
	Hide = function() end,
})
