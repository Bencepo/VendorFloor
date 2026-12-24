-- VendorFloor: the window's two sides, Buy and Sell (#113). A switch in the header shows one of
-- them; each keeps its tab, selection, scroll position and status line, and a Buy scan runs on
-- while Sell is shown. Also the Sell side's button and its statistics page.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local ceil, max, min = math.ceil, math.max, math.min
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)
-- from Core.lua
local L, ROW_HEIGHT = ns.L, ns.ROW_HEIGHT
local buy, craft, full, queue, scan = ns.buy, ns.craft, ns.full, ns.queue, ns.scan

-- tab -> side; the Sell side's pages all show as db.tab "sell" (Auctions.lua: ns.SellPage)
local SIDE_OF = {}
for side, list in pairs(ns.SIDE_TABS) do
	for _, tab in ipairs(list) do SIDE_OF[tab] = side end
end
local offsets = { buy = 0, sell = 0 } -- the scroll position each side had
local charDB                          -- VendorFloorCharDB: the side, per character

function ns.SideOf(tab) return SIDE_OF[tab] or "buy" end

-- The side shown: "buy" or "sell".
function ns.Side() return db and db.tab == "sell" and "sell" or "buy" end

-- The Sell side's page: "sell" (your bags), "auctions" (your auctions) or "stats" (Auctions.lua:
-- ns.SetSellPage).
function ns.SellPage() return ns.sell and ns.sell.page or "sell" end

-- The Buy side's tab, also while Sell is shown: a scan and continuous mode always read for it.
function ns.BuyTab()
	local tab = db and db.tab
	if SIDE_OF[tab] ~= "buy" then tab = db and db.buyTab end
	if SIDE_OF[tab] ~= "buy" or (tab == "flips" and not ns.FlipsOn()) then tab = "vendor" end
	return tab
end

-- Something of the Buy side is under way: a scan, checks, a full scan, a price check, a purchase,
-- or continuous mode waiting for its next round.
function ns.BuyRunning()
	return (scan.active or scan.nextAt or full.active or craft.active or queue[1] or buy.state) and true or false
end

-- Shows a side. Nothing is rebuilt: the other side's controls are hidden, its state stays.
function ns.SetSide(side)
	if side ~= "sell" then side = "buy" end
	if not db or ns.Side() == side then return end
	local old = ns.Side()
	offsets[old] = ns.offset
	if old == "buy" then
		db.buyTab = db.tab
		-- a purchase waiting for its click is let go: the key buys nothing on the Sell side
		local st = buy.state
		if st == "item_ready" or st == "commodity_ready" or st == "quote_ok" then
			if st == "quote_ok" and ns.CancelQuote then ns.CancelQuote() end
			ns.ResetBuy(L["Switched to Sell: the purchase waiting for its click was let go."])
		end
		db.tab = "sell"
	else
		db.tab = ns.BuyTab()
	end
	ns.offset = offsets[side] or 0
	if charDB then charDB.side = side end
	ns.statusText = ns.sideStatus[side] or ""
	if ns.ui then
		ns.ui.status:SetText(ns.statusText)
		ns.LayoutTabs()
		ns.UpdateSideControls()
	end
	ns.RefreshWindow()
end

function ns.ToggleSide() ns.SetSide(ns.Side() == "sell" and "buy" or "sell") end

-- Key binding "Switch Buy / Sell" (Bindings.xml).
function VendorFloor_ToggleSide() ns.ToggleSide() end

-- At ADDON_LOADED, after db.tab is checked: the side of this character, Buy on first use.
function ns.InitSide()
	if type(VendorFloorCharDB) ~= "table" then VendorFloorCharDB = {} end
	charDB = VendorFloorCharDB
	if SIDE_OF[db.tab] == "buy" then db.buyTab = db.tab end
	db.tab = charDB.side == "sell" and "sell" or ns.BuyTab()
end

---------------------------------------------------------------------------
-- Controls of each side
---------------------------------------------------------------------------

-- The Buy side's scan controls and filters are hidden on Sell; its own button takes the scan
-- button's place, except on the statistics page.
function ns.UpdateSideControls()
	local f = ns.ui
	if not f then return end
	local onSell = ns.Side() == "sell"
	for _, w in ipairs({ f.scan, f.full, f.loop, f.profit, f.net, f.pct, f.profit.label, f.net.label }) do
		w:SetShown(not onSell)
	end
	if f.side then f.side:Update() end
	ns.UpdateSellButton()
end

-- "Search" (the current low of the item clicked) on Sell, "Check" (all your auctions for
-- undercuts) on Your auctions; lit while it runs or waits for the Buy scan.
function ns.UpdateSellButton()
	local b, sell = ns.ui and ns.ui.sellBtn, ns.sell
	if not (b and sell) then return end
	b:SetShown(ns.Side() == "sell" and ns.SellPage() ~= "stats")
	if not b:IsShown() then return end
	if ns.SellPage() == "auctions" then
		local on = ns.OwnChecking()
		b:SetText(on and L["Stop"] or L["Check"])
		b:SetEnabled(true)
		b:SetOn(on or (sell.pending ~= nil and sell.pending.fn == ns.OwnCheck))
	else
		b:SetText(L["Search"])
		b:SetEnabled(sell.sel ~= nil and not sell.search and not sell.posting)
		b:SetOn(sell.search ~= nil or (sell.pending ~= nil and sell.pending.fn == ns.SellSearch))
	end
end

function ns.SellButtonClick()
	if ns.SellPage() == "auctions" then ns.OwnCheck() else ns.SellSearch(ns.sell.sel) end
	ns.RefreshWindow()
end

---------------------------------------------------------------------------
-- The switch: a segmented control in the logo's colours
---------------------------------------------------------------------------

-- A pill from three pieces of the library's pill (64x32, round ends of 16): any width, round ends.
local function Pill(parent, art, layer, sub)
	local p = { parent:CreateTexture(nil, layer, nil, sub), parent:CreateTexture(nil, layer, nil, sub), parent:CreateTexture(nil, layer, nil, sub) }
	local coords = { { 0, 0.25 }, { 0.25, 0.75 }, { 0.75, 1 } }
	for i, t in ipairs(p) do
		t:SetTexture(art .. "pill")
		t:SetTexCoord(coords[i][1], coords[i][2], 0, 1)
	end
	local pill = {}
	function pill.Place(_, x, y, w, h)
		local cap = h / 2
		for _, t in ipairs(p) do t:ClearAllPoints() t:SetHeight(h) end
		p[1]:SetWidth(cap)
		p[1]:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
		p[3]:SetWidth(cap)
		p[3]:SetPoint("TOPLEFT", parent, "TOPLEFT", x + w - cap, -y)
		p[2]:SetPoint("TOPLEFT", p[1], "TOPRIGHT")
		p[2]:SetPoint("BOTTOMRIGHT", p[3], "BOTTOMLEFT")
	end
	function pill.Color(_, c, a)
		for _, t in ipairs(p) do t:SetVertexColor(c[1], c[2], c[3], a or 1) end
	end
	return pill
end

local SLIDE = 0.12 -- seconds the gold thumb takes to the other side; the content switches at once

-- Buy | Sell, built once with the window. Placed in the left column (Blizzard's look) or in the
-- header (the menu look, ns.LayoutModern).
function ns.BuildSides(f)
	local C = ns.C
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	local art = UI and UI.Art and UI:Art("VendorFloor") or "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\"
	local sw = CreateFrame("Button", nil, f.body)
	sw:SetPoint("TOPLEFT", 6, -12)
	sw:RegisterForClicks("LeftButtonUp")
	local rim, track, thumb = Pill(sw, art, "BACKGROUND", 0), Pill(sw, art, "BACKGROUND", 1), Pill(sw, art, "ARTWORK", 0)
	local segs = {}
	for i, side in ipairs({ "buy", "sell" }) do
		local s = { side = side }
		s.icon = sw:CreateTexture(nil, "OVERLAY")
		s.icon:SetTexture(art .. (side == "buy" and "coin" or "bag"))
		s.icon:SetSize(14, 14)
		s.text = sw:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		s.text:SetText(side == "buy" and L["Buy"] or L["Sell"])
		segs[i] = s
	end
	-- the "Buy scan running" mark: a gold dot right of the switch, pulsing, on the Sell side only
	local mark = CreateFrame("Frame", nil, sw)
	mark:SetSize(8, 8)
	mark:SetPoint("LEFT", sw, "RIGHT", 6, 0)
	local dot = mark:CreateTexture(nil, "OVERLAY")
	dot:SetAllPoints()
	dot:SetTexture(art .. "circle")
	dot:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
	local pulse = mark:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local fade = pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(1)
	fade:SetToAlpha(0.25)
	fade:SetDuration(0.8)
	mark:SetScript("OnShow", function() pulse:Play() end)
	mark:SetScript("OnHide", function() pulse:Stop() end)
	mark:Hide()

	local segW, h, hover = 0, 24, nil
	local thumbX, fromX, toX, slideAt = 0, 0, 0, nil
	local function Paint()
		local cur = ns.Side()
		for _, s in ipairs(segs) do
			local c = s.side == cur and C.dark or (hover == s.side and C.text or C.muted)
			s.text:SetTextColor(c[1], c[2], c[3])
			s.icon:SetVertexColor(c[1], c[2], c[3], 1)
		end
		rim:Color(C.line)
		track:Color(C.well)
		thumb:Color(C.gold)
	end
	local function PlaceThumb(x)
		thumbX = x
		thumb:Place(x, 2, segW - 4, h - 4)
	end
	-- sizes itself to its texts (each segment as wide as the wider one); height 24 or 28. Within
	-- maxW (Blizzard's left column): without the icons, then in the small font if need be.
	function sw:Fit(height, maxW)
		h = height or h
		local icons = true
		for _, s in ipairs(segs) do s.text:SetFontObject("GameFontHighlight") end
		local function Widest()
			local w = 0
			for _, s in ipairs(segs) do w = max(w, s.text:GetStringWidth()) end
			return ceil(w + (icons and 20 or 0) + 24)
		end
		segW = Widest()
		if maxW and segW * 2 > maxW then
			icons = false
			segW = Widest()
		end
		if maxW and segW * 2 > maxW then
			for _, s in ipairs(segs) do s.text:SetFontObject("GameFontHighlightSmall") end
			segW = Widest()
		end
		self:SetSize(segW * 2, h)
		rim:Place(0, 0, segW * 2, h)
		track:Place(1, 1, segW * 2 - 2, h - 2)
		for i, s in ipairs(segs) do
			local tw = s.text:GetStringWidth() + (icons and 20 or 0)
			s.icon:SetShown(icons)
			s.icon:ClearAllPoints()
			s.icon:SetPoint("LEFT", self, "LEFT", (i - 1) * segW + (segW - tw) / 2, 0)
			s.text:ClearAllPoints()
			if icons then
				s.text:SetPoint("LEFT", s.icon, "RIGHT", 6, 0)
			else
				s.text:SetPoint("CENTER", self, "LEFT", (i - 0.5) * segW, 0)
			end
		end
		PlaceThumb(ns.Side() == "sell" and segW + 2 or 2)
		toX, slideAt = thumbX, nil
	end
	local function SegAt()
		local x = GetCursorPosition() / sw:GetEffectiveScale() - (sw:GetLeft() or 0)
		return x < segW and "buy" or "sell"
	end
	-- runs only while the thumb slides or the mouse is over the switch (the hovered segment lights up)
	local function OnUpdate(self)
		if slideAt then
			local t = min((GetTime() - slideAt) / SLIDE, 1)
			t = 1 - (1 - t) * (1 - t) -- ease out
			PlaceThumb(fromX + (toX - fromX) * t)
			if t >= 1 then slideAt = nil end
		end
		local over = self:IsMouseOver()
		if over then
			local at = SegAt()
			if at ~= hover then hover = at Paint() end
		end
		if not slideAt and not over then self:SetScript("OnUpdate", nil) end
	end
	function sw:Update()
		local x = ns.Side() == "sell" and segW + 2 or 2
		if x ~= toX then
			fromX, toX, slideAt = thumbX, x, GetTime()
			self:SetScript("OnUpdate", OnUpdate)
		end
		Paint()
		ns.UpdateSideMark()
	end
	function ns.UpdateSideMark()
		mark:SetShown(ns.Side() == "sell" and ns.BuyRunning())
	end
	sw:SetScript("OnClick", function() ns.SetSide(SegAt()) end)
	sw:SetScript("OnEnter", function(self)
		self:SetScript("OnUpdate", OnUpdate)
		hover = SegAt()
		Paint()
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(L["Buy | Sell"])
		GameTooltip:AddLine(L["Buying and selling side by side: each side keeps its tab, list and status line. A Buy scan keeps running while Sell is shown."], 1, 1, 1, true)
		local key = GetBindingKey and GetBindingKey("VENDORFLOOR_SIDE")
		GameTooltip:AddLine(key and L["Key: %s"]:format(key) or L["A key for it: Key bindings, section AddOns > VendorFloor."], 0.7, 0.7, 0.7, true)
		if ns.Side() == "sell" and ns.BuyRunning() then GameTooltip:AddLine(L["The Buy scan is running."], C.gold[1], C.gold[2], C.gold[3]) end
		GameTooltip:Show()
	end)
	sw:SetScript("OnLeave", function(self)
		hover = nil
		Paint()
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	sw:Fit(24, 138) -- Blizzard's left column; the menu look fits it again in its header
	Paint()
	f.side = sw

	-- the statistics page: the lines of Menu > Statistics and of your auctions, in the list area,
	-- scrolled by the window's scroll bar and mouse wheel like the list
	local stats = CreateFrame("ScrollFrame", nil, f.body)
	stats:SetPoint("TOPLEFT", f.rows[1], "TOPLEFT", 8, 18)
	stats:SetPoint("BOTTOMRIGHT", f.body, "BOTTOMRIGHT", -30, ns.AHT.bottom + 4)
	local content = CreateFrame("Frame", nil, stats)
	content:SetSize(1, 1)
	stats:SetScrollChild(content)
	local text = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	text:SetPoint("TOPLEFT", 0, -4)
	text:SetJustifyH("LEFT")
	text:SetJustifyV("TOP")
	text:SetSpacing(4)
	stats.content, stats.text = content, text
	stats:Hide()
	f.stats = stats
end

---------------------------------------------------------------------------
-- The statistics page
---------------------------------------------------------------------------

local statsAt -- when the page's text was last built: at most every 2 seconds
local NONE = {}

-- Shows the page instead of the list (or the list again).
function ns.ShowStats(on)
	local f = ns.ui
	if not (f and f.stats) or (f.stats:IsShown() and true or false) == on then return end
	if on then statsAt = nil end
	f.stats:SetShown(on)
	f.hdrCells.name:GetParent():SetShown(not on)
	f.action:SetShown(not on)
	if on then
		for _, row in ipairs(f.rows) do row:Hide() end
		f.empty:Hide()
	end
end

function ns.RefreshStats()
	local f = ns.ui
	local p = f.stats
	local now = GetTime()
	if not statsAt or now - statsAt >= 2 then
		statsAt = now
		local C = ns.C
		local lines = ns.StatsLines()
		lines[#lines + 1] = ""
		lines[#lines + 1] = ("|cff%02x%02x%02x%s|r"):format(C.gold[1] * 255, C.gold[2] * 255, C.gold[3] * 255, L["Your auctions"])
		for _, line in ipairs(ns.SalesLines and ns.SalesLines() or {}) do lines[#lines + 1] = line end
		p.text:SetText(table.concat(lines, "\n"))
	end
	local w = max(p:GetWidth(), 1)
	p.content:SetWidth(w)
	p.text:SetWidth(w)
	p.content:SetHeight(p.text:GetStringHeight() + 10)
	ns.cachedView, ns.cachedCraft, ns.cachedSell, ns.cachedStats = NONE, false, false, true
	f.summary:SetText("")
	ns.RenderStats()
end

-- Scrolls by rows like the list (ns.offset), with the same scroll bar and mouse wheel.
function ns.RenderStats()
	local f = ns.ui
	local p = f and f.stats
	if not p then return end
	local steps = ceil(max(p.content:GetHeight() - p:GetHeight(), 0) / ROW_HEIGHT)
	ns.offset = max(min(ns.offset, steps), 0)
	p:SetVerticalScroll(min(ns.offset * ROW_HEIGHT, p:GetVerticalScrollRange()))
	f.count:SetText("")
	ns.UpdateScroll(steps + ns.ROWS)
end
