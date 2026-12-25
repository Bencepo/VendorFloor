-- VendorFloor: the window's three sides, Buy, Profit and Sell (#113, #119). A switch in the header
-- shows one of them; each keeps its tab, selection, scroll position and status line, and a Profit
-- scan runs on while another side is shown. Also the Sell side's button and the segmented control.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local ceil, floor, max, min = math.ceil, math.floor, math.max, math.min
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)
-- from Core.lua
local L = ns.L
local buy, craft, full, queue, scan = ns.buy, ns.craft, ns.full, ns.queue, ns.scan

-- tab -> side; the Sell side's pages all show as db.tab "sell" (Auctions.lua: ns.SellPage), the Buy
-- side's tabs as "shop" (Search.lua: ns.ShopTab)
local SIDE_OF = {}
for side, list in pairs(ns.SIDE_TABS) do
	for _, tab in ipairs(list) do SIDE_OF[tab] = side end
end
-- the sides in the order of the switch and of the "Next side" key: Buy, Profit, Sell (#119)
local ORDER = { "shop", "buy", "sell" }
local KNOWN = { shop = true, buy = true, sell = true }
ns.SIDE_ORDER = ORDER
local offsets = { buy = 0, sell = 0, shop = 0 } -- the scroll position each side had
local charDB                                  -- VendorFloorCharDB: the side, per character

function ns.SideOf(tab) return SIDE_OF[tab] or "buy" end

-- The side shown: "shop" (Buy), "buy" (Profit) or "sell".
function ns.Side()
	local tab = db and db.tab
	if tab == "sell" or tab == "shop" then return tab end
	return "buy"
end

-- The Sell side's page: "sell" (your bags), "auctions" (your auctions) or "stats" (Auctions.lua:
-- ns.SetSellPage).
function ns.SellPage() return ns.sell and ns.sell.page or "sell" end

-- The Profit side's tab, also while another side is shown: a scan and continuous mode always
-- read for it.
function ns.BuyTab()
	local tab = db and db.tab
	if SIDE_OF[tab] ~= "buy" then tab = db and db.buyTab end
	if SIDE_OF[tab] ~= "buy" or (tab == "flips" and not ns.FlipsOn()) then tab = "vendor" end
	return tab
end

-- Something of the Profit side is under way: a scan, checks, a full scan, a price check, a
-- purchase, or continuous mode waiting for its next round.
function ns.BuyRunning()
	return (scan.active or scan.nextAt or full.active or craft.active or queue[1] or buy.state) and true or false
end

-- What the header's "Scan running" mark shows (round 7, Ben: it stayed after the full scan had
-- finished): true only while something reads the auction house now: the full scan, a Profit scan
-- round, its checks of finds, the crafting price check, the Waylaid fast scan or a search of the Buy
-- side. Not while continuous mode only waits for its next round, nor for a find that waits for its
-- click, nor with the auction house closed. Second value: what runs.
function ns.ScanActive()
	if not ns.ahOpen then return false end
	if full.active then return true, "full" end
	if scan.active then return true, "scan" end
	if craft.active then return true, "craft" end
	if buy.state and buy.purpose == "check" then return true, "check" end
	if queue[1] and not buy.state then return true, "check" end
	local W = ns.Waylaid
	if W and W.fast then return true, "waylaid" end
	local S = ns.shop
	if S and (S.inflight or S.pending) then return true, "buy" end
	return false
end

local SWITCHED = {
	shop = "Switched to Buy: the purchase waiting for its click was let go.",
	sell = "Switched to Sell: the purchase waiting for its click was let go.",
}

-- Shows a side. Nothing is rebuilt: the other sides' controls are hidden, their state stays.
function ns.SetSide(side)
	if not KNOWN[side] then side = "buy" end
	if not db or ns.Side() == side then return end
	local old = ns.Side()
	offsets[old] = ns.offset
	if old == "buy" then
		db.buyTab = db.tab
		-- a purchase waiting for its click is let go: the key buys nothing on the other sides
		local st = buy.state
		if st == "item_ready" or st == "commodity_ready" or st == "quote_ok" then
			if st == "quote_ok" and ns.CancelQuote then ns.CancelQuote() end
			ns.ResetBuy(L[SWITCHED[side]])
		end
	elseif old == "shop" and ns.ShopLeave then
		ns.ShopLeave() -- a quote of the Buy side waiting for its click is let go
	end
	db.tab = side == "buy" and ns.BuyTab() or side
	ns.offset = offsets[side] or 0
	if charDB then charDB.side = side end
	ns.statusText = ns.sideStatus[side] or ""
	if ns.ui then
		ns.FitLine(ns.ui.status, ns.statusText)
		ns.LayoutTabs()
		ns.UpdateSideControls()
	end
	ns.RefreshWindow()
end

-- The next side: Buy, Profit, Sell, Buy ...
function ns.ToggleSide()
	local cur = ns.Side()
	for i, side in ipairs(ORDER) do
		if side == cur then return ns.SetSide(ORDER[i % #ORDER + 1]) end
	end
end

-- Key bindings (Bindings.xml): "Next side" and one key per side.
function VendorFloor_ToggleSide() ns.ToggleSide() end
function VendorFloor_SideBuy() ns.SetSide("shop") end
function VendorFloor_SideProfit() ns.SetSide("buy") end
function VendorFloor_SideSell() ns.SetSide("sell") end

-- At ADDON_LOADED, after db.tab is checked: the side of this character. A saved "buy" is the
-- Profit side (it was called Buy in #118); a fresh install opens on Buy, the auction house search,
-- an update without a saved side on Profit (#119 2).
function ns.InitSide()
	if type(VendorFloorCharDB) ~= "table" then VendorFloorCharDB = {} end
	charDB = VendorFloorCharDB
	if SIDE_OF[db.tab] == "buy" then db.buyTab = db.tab end
	local side = charDB.side
	if not KNOWN[side] then side = ns.freshInstall and "shop" or "buy" end
	db.tab = side == "buy" and ns.BuyTab() or side
end

-- Where the auction house opens (Settings > General > Auction house, "Start on", db.startTab; Ben,
-- Dec 24: Sell > Sell to sell quickly). "last" (or nothing) keeps the side and page used last.
ns.START_TABS = {
	{ "last", L["Last used"] },
	{ "search", L["Buy > Search"] },
	{ "profit", L["Profit"] },
	{ "sell", L["Sell > Sell"] },
	{ "auctions", L["Sell > Your auctions"] },
}
local START_KNOWN = {}
for _, e in ipairs(ns.START_TABS) do START_KNOWN[e[1]] = true end

function ns.StartTab()
	local v = db and db.startTab
	return START_KNOWN[v] and v or "last"
end

-- At AUCTION_HOUSE_SHOW, once, before the window is drawn.
function ns.ApplyStartTab()
	local v = ns.StartTab()
	if v == "last" then return end
	if v == "search" then
		if ns.ShowBuyTab then ns.ShowBuyTab("Search") else ns.SetSide("shop") end
	elseif v == "profit" then
		ns.SetSide("buy")
	else
		ns.SetSide("sell")
		if ns.SetSellPage then ns.SetSellPage(v == "auctions" and "auctions" or "sell") end
	end
end

-- VendorFloor's tab wins when the auction house opens (round 10, Ben: Auctionator still took it over).
-- With "Start on" set, or with "Open VendorFloor when the auction house opens" (db.openVF), our tab
-- is selected right after the show, again on the next frame and 0.2 s later (Auctionator selects its
-- own tab in its AUCTION_HOUSE_SHOW handler), only within the first 0.5 s and never after a click of
-- the player on another tab. Selecting goes through LibAHTab (ns.ShowWindow), no Blizzard global.
local Force = { WINDOW = 0.5, at = nil, stopped = true }
ns.StartForce = Force

function ns.ForceWanted()
	return db ~= nil and (ns.StartTab() ~= "last" or db.openVF == true)
end

-- The real selection (replaced in the tests).
function Force.Select()
	db.hidden = false
	if ns.ShowWindow then ns.ShowWindow() end
end

function Force.Apply()
	if Force.stopped or not Force.at or not ns.ahOpen then return end
	if (GetTime() - Force.at) > Force.WINDOW then
		Force.stopped = true
		return
	end
	local ok, err = pcall(Force.Select)
	if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- A click on another tab: the player's own (the mouse is on it) ends the forcing for this visit.
function Force.OtherClicked(tab)
	if Force.stopped then return end
	if tab and tab.IsMouseOver and tab:IsMouseOver() then Force.stopped = true end
end

-- At AUCTION_HOUSE_SHOW.
function ns.ForceStart()
	if not ns.ForceWanted() then
		Force.stopped = true
		return
	end
	Force.at, Force.stopped = GetTime(), false
	Force.Apply()
	if C_Timer and C_Timer.After then
		C_Timer.After(0, Force.Apply)
		C_Timer.After(0.2, Force.Apply)
	end
end

---------------------------------------------------------------------------
-- Controls of each side
---------------------------------------------------------------------------

-- The Profit side's scan controls and filters are hidden on the other sides; Sell's own button
-- takes the scan button's place, except on the statistics page; Buy covers the area with its own
-- panel (Search.lua).
function ns.UpdateSideControls()
	local f = ns.ui
	if not f then return end
	local onProfit = ns.Side() == "buy"
	for _, w in ipairs({ f.scan, f.full, f.loop, f.profit, f.net, f.pct, f.profit.label, f.net.label }) do
		w:SetShown(onProfit)
	end
	if f.side then f.side:Update() end
	if ns.ShowShop then ns.ShowShop(ns.Side() == "shop") end
	ns.UpdateSellButton()
end

-- "Search" (the current low of the item clicked) on Sell; lit while it runs or waits for the Buy
-- scan. Your auctions has none: its big button checks for undercuts (#119).
function ns.UpdateSellButton()
	local b, sell = ns.ui and ns.ui.sellBtn, ns.sell
	if not (b and sell) then return end
	b:SetShown(ns.Side() == "sell" and ns.SellPage() == "sell")
	if not b:IsShown() then return end
	b:SetText(L["Search"])
	b:SetEnabled(sell.sel ~= nil and not sell.search and not sell.posting)
	b:SetOn(sell.search ~= nil or (sell.pending ~= nil and sell.pending.fn == ns.SellSearch))
end

function ns.SellButtonClick()
	if ns.SellPage() == "sell" then ns.SellSearch(ns.sell.sel) end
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
	function pill.Show(_, on) for _, t in ipairs(p) do t:SetShown(on) end end
	return pill
end
ns.Pill = Pill

local SLIDE = 0.12 -- seconds the gold thumb takes to the other side; the content switches at once

-- A segmented control of its own (#119): keys, labels and icons; get() the key shown, set(key) on
-- a click. Used by the side switch and by the statistics period. Returns the frame; :Fit(h, maxW)
-- sizes it to its texts, :Update() moves the thumb.
function ns.Segmented(parent, items, get, set, tip)
	local C = ns.C
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	local art = UI and UI.Art and UI:Art("VendorFloor") or "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\"
	local sw = CreateFrame("Button", nil, parent)
	sw:RegisterForClicks("LeftButtonUp")
	local rim, track, thumb = Pill(sw, art, "BACKGROUND", 0), Pill(sw, art, "BACKGROUND", 1), Pill(sw, art, "ARTWORK", 0)
	local segs, n = {}, #items
	for i, it in ipairs(items) do
		local s = { key = it.key }
		if it.icon then
			s.icon = sw:CreateTexture(nil, "OVERLAY")
			s.icon:SetTexture(art .. it.icon)
			s.icon:SetSize(14, 14)
		end
		s.text = sw:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		s.text:SetText(it.label)
		segs[i] = s
	end
	local segW, h, hover = 0, 24, nil
	local thumbX, fromX, toX, slideAt = 0, 0, 0, nil
	local function Index(key)
		for i, s in ipairs(segs) do if s.key == key then return i end end
		return 1
	end
	local function Paint()
		local cur = get()
		for _, s in ipairs(segs) do
			local c = s.key == cur and C.dark or (hover == s.key and C.text or C.muted)
			s.text:SetTextColor(c[1], c[2], c[3])
			if s.icon then s.icon:SetVertexColor(c[1], c[2], c[3], 1) end
		end
		rim:Color(C.line)
		track:Color(C.well)
		thumb:Color(C.gold)
	end
	local function PlaceThumb(x)
		thumbX = x
		thumb:Place(x, 2, segW - 4, h - 4)
	end
	-- each segment as wide as the widest text; within maxW without the icons, then in the small font
	function sw:Fit(height, maxW)
		h = height or h
		local icons = true
		for _, s in ipairs(segs) do s.text:SetFontObject("GameFontHighlight") end
		local function Widest()
			local w = 0
			for _, s in ipairs(segs) do w = max(w, s.text:GetStringWidth() + ((icons and s.icon) and 20 or 0)) end
			return ceil(w + 24)
		end
		segW = Widest()
		if maxW and segW * n > maxW then
			icons = false
			segW = Widest()
		end
		if maxW and segW * n > maxW then
			for _, s in ipairs(segs) do s.text:SetFontObject("GameFontHighlightSmall") end
			segW = Widest()
		end
		self:SetSize(segW * n, h)
		rim:Place(0, 0, segW * n, h)
		track:Place(1, 1, segW * n - 2, h - 2)
		for i, s in ipairs(segs) do
			local withIcon = icons and s.icon
			local tw = s.text:GetStringWidth() + (withIcon and 20 or 0)
			if s.icon then
				s.icon:SetShown(withIcon and true or false)
				s.icon:ClearAllPoints()
				s.icon:SetPoint("LEFT", self, "LEFT", (i - 1) * segW + (segW - tw) / 2, 0)
			end
			s.text:ClearAllPoints()
			if withIcon then
				s.text:SetPoint("LEFT", s.icon, "RIGHT", 6, 0)
			else
				s.text:SetPoint("CENTER", self, "LEFT", (i - 0.5) * segW, 0)
			end
		end
		PlaceThumb((Index(get()) - 1) * segW + 2)
		toX, slideAt = thumbX, nil
		Paint()
	end
	local function SegAt()
		local x = GetCursorPosition() / sw:GetEffectiveScale() - (sw:GetLeft() or 0)
		local i = min(max(floor(x / max(segW, 1)) + 1, 1), n)
		return segs[i].key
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
		local x = (Index(get()) - 1) * segW + 2
		if x ~= toX then
			fromX, toX, slideAt = thumbX, x, GetTime()
			self:SetScript("OnUpdate", OnUpdate)
		end
		Paint()
	end
	sw:SetScript("OnClick", function() set(SegAt()) end)
	sw:SetScript("OnEnter", function(self)
		self:SetScript("OnUpdate", OnUpdate)
		hover = SegAt()
		Paint()
		if tip then
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			tip(GameTooltip)
			GameTooltip:Show()
		end
	end)
	sw:SetScript("OnLeave", function(self)
		hover = nil
		Paint()
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	sw:Fit(24)
	return sw
end

-- The sharing pill in the header (Ben's option 1, Dec 24): a soft green dot and "<n> sharing", n the
-- players whose prices came in today through price sharing (Comm.lua ns.ShareToday). Sharing off: a
-- grey dot and "Sharing off". A click opens Settings > Prices; the tooltip has the numbers.
local SOFT_GREEN = { 0.45, 0.85, 0.45 }
function ns.BuildSharePill(parent, art)
	local C = ns.C
	local pill = CreateFrame("Button", nil, parent)
	pill:SetHeight(18)
	local bg = pill:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetTexture(art .. "pill")
	bg:SetVertexColor(C.well[1], C.well[2], C.well[3], 0.9)
	local dot = pill:CreateTexture(nil, "OVERLAY")
	dot:SetSize(7, 7)
	dot:SetPoint("LEFT", 9, 0)
	dot:SetTexture(art .. "circle")
	local text = pill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	text:SetPoint("LEFT", dot, "RIGHT", 5, 0)
	text:SetWordWrap(false)
	pill.text = text
	local fits = true
	function pill:Paint()
		local on, players = false, 0
		if ns.ShareToday then on, players = ns.ShareToday() end
		local c = on and SOFT_GREEN or C.muted
		dot:SetVertexColor(c[1], c[2], c[3], on and 0.9 or 0.6)
		text:SetText(on and L["%d sharing"]:format(players) or L["Sharing off"])
		local tc = on and C.text or C.muted
		text:SetTextColor(tc[1], tc[2], tc[3])
		self:SetWidth(ceil(text:GetStringWidth()) + 30)
	end
	function pill:Place(anchor, room)
		fits = room and true or false
		self:ClearAllPoints()
		self:SetPoint("LEFT", anchor, "RIGHT", 10, 0)
		self:SetShown(fits)
	end
	pill:SetScript("OnClick", function() if ns.ShowSettingsTab then ns.ShowSettingsTab("share") end end)
	pill:SetScript("OnEnter", function(self)
		local on, players, prices, sentAt = false, 0, 0, nil
		if ns.ShareToday then on, players, prices, sentAt = ns.ShareToday() end
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(L["Price sharing"])
		if on then
			GameTooltip:AddDoubleLine(L["Players today"], tostring(players), 1, 1, 1, 1, 1, 1)
			GameTooltip:AddDoubleLine(L["Prices received today"], tostring(prices), 1, 1, 1, 1, 1, 1)
			local ago = sentAt and math.max(time() - sentAt, 0)
			local when = not ago and L["not yet"] or ago < 90 and L["just now"] or ago < 5400 and L["%d min ago"]:format(floor(ago / 60 + 0.5))
				or L["%d h ago"]:format(floor(ago / 3600 + 0.5))
			GameTooltip:AddDoubleLine(L["Your last send"], when, 1, 1, 1, 1, 1, 1)
		else
			GameTooltip:AddLine(L["Sharing is off: you neither send nor receive prices."], 1, 1, 1, true)
		end
		GameTooltip:AddLine(L["Click: Settings > Prices."], 0.7, 0.7, 0.7, true)
		GameTooltip:Show()
	end)
	pill:SetScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
	-- the count changes as prices come in (Comm.lua calls this) and with the day; a slow ticker too
	function ns.UpdateSharePill() pill:Paint() end
	if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(30, function() if pill:IsVisible() then pill:Paint() end end) end
	pill:Paint()
	return pill
end

-- Buy | Profit | Sell, built once with the window. Placed in the left column (Blizzard's look) or
-- in the header next to the name (the menu look, ns.LayoutModern).
function ns.BuildSides(f)
	local C = ns.C
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	local art = UI and UI.Art and UI:Art("VendorFloor") or "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\"
	local sw = ns.Segmented(f.body, {
		{ key = "shop", label = L["Buy"], icon = "basket" },
		{ key = "buy", label = L["Profit"], icon = "coin" },
		{ key = "sell", label = L["Sell"], icon = "bag" },
	}, ns.Side, ns.SetSide, function(tt)
		tt:AddLine(L["Buy | Profit | Sell"])
		tt:AddLine(L["Buy: the auction house, searched by category or name. Profit: the finds below vendor price, disenchant value and market value. Sell: your bags, your auctions and the statistics. Each side keeps its tab, list and status line; a Profit scan keeps running on the other sides."], 1, 1, 1, true)
		local key = GetBindingKey and GetBindingKey("VENDORFLOOR_SIDE")
		tt:AddLine(key and L["Next side: %s"]:format(key) or L["Keys for it: Key bindings, section AddOns > VendorFloor."], 0.7, 0.7, 0.7, true)
		if ns.Side() ~= "buy" and ns.BuyRunning() then tt:AddLine(L["The Profit scan is running."], C.gold[1], C.gold[2], C.gold[3]) end
	end)
	sw:SetPoint("TOPLEFT", 6, -12)
	-- the "Scan running" mark: a gold dot right of the switch, pulsing, with its text where there is
	-- room; shown while something reads the auction house (ns.ScanActive), on every side
	local mark = CreateFrame("Frame", nil, sw)
	mark:SetSize(8, 8)
	mark:SetPoint("LEFT", sw, "RIGHT", 10, 0)
	local dot = mark:CreateTexture(nil, "OVERLAY")
	dot:SetSize(8, 8)
	dot:SetPoint("LEFT")
	dot:SetTexture(art .. "circle")
	dot:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
	local label = mark:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	label:SetPoint("LEFT", dot, "RIGHT", 6, 0)
	label:SetText(L["Scan running"])
	label:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
	label:Hide()
	local pulse = mark:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local fade = pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(1)
	fade:SetToAlpha(0.35)
	fade:SetDuration(0.8)
	mark:SetScript("OnShow", function() pulse:Play() end)
	mark:SetScript("OnHide", function() pulse:Stop() end)
	mark:Hide()
	local pill = ns.BuildSharePill(sw, art)
	-- the menu look gives the room it has (ns.LayoutHeader). The sharing pill comes first (round 21,
	-- Ben: it stays in the header), after the mark's dot; the "Scan running" words only where there
	-- is room left for them too.
	local lastRoom
	local function ShareNeed() return pill:GetWidth() + 14 end
	-- whether the sharing pill fits into room (with the dot of a running scan in front of it)
	function sw:ShareFits(room)
		return room == nil or room - (mark:IsShown() and 18 or 0) >= ShareNeed()
	end
	function sw:MarkRoom(room)
		lastRoom = room
		local w = ceil(label:GetStringWidth()) + 14
		local share = self:ShareFits(room)
		local rest = room and (room - (share and ShareNeed() or 0))
		label:SetShown(rest == nil or rest >= w + 10)
		mark:SetWidth(label:IsShown() and w or 8)
		pill:Place(mark:IsShown() and mark or sw, share)
	end
	local update = sw.Update
	function sw:Update()
		update(self)
		ns.UpdateSideMark()
	end
	function ns.UpdateSideMark()
		local on = ns.ScanActive()
		if mark:IsShown() ~= on then
			mark:SetShown(on)
			-- the dot takes room: the menu look lays its header out again (the Full scan pill may
			-- go compact for the sharing pill)
			if ns.LayoutHeader and lastRoom ~= nil then ns.LayoutHeader() else sw:MarkRoom(lastRoom) end
		end
	end
	sw:Fit(24, 138) -- Blizzard's left column; the menu look fits it again in its header
	sw:MarkRoom(0)
	f.side, f.sideMark = sw, mark
end
