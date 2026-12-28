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
-- the sides in the order of the switch and of the "Next side" key: Snipe, Buy, Sell (2.1)
local ORDER = { "buy", "shop", "sell" }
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

-- The side the switch lights: Crafting is a tab of Buy (2.1), though its list is still drawn by the Profit
-- side's code (db.tab "craft", ns.Side() "buy").
function ns.ShownSide() return db and db.tab == "craft" and "shop" or ns.Side() end

-- The Sell side's page: "sell" (your bags), "auctions" (your auctions) or "stats" (Auctions.lua:
-- ns.SetSellPage).
function ns.SellPage() return ns.sell and ns.sell.page or "sell" end

-- The Profit side's tab, also while another side is shown: a scan and continuous mode always
-- read for it.
function ns.BuyTab()
	local tab = db and db.tab
	if tab == "craft" then return tab end
	return ns.SnipeTab()
end
-- The kind the Snipe page was on: "vendor" or "de".
function ns.SnipeTab()
	local tab = db and db.tab
	if tab ~= "vendor" and tab ~= "de" then tab = db and db.buyTab end
	return tab == "de" and "de" or "vendor"
end

-- Something of the Profit side is under way: a scan, checks, a full scan, a price check, a
-- purchase, or continuous mode waiting for its next round.
function ns.BuyRunning()
	return (scan.active or scan.nextAt or full.active or craft.active or queue[1] or buy.state) and true or false
end

-- Whether something reads the auction house now (round 7; the header's "Scan running" mark that
-- showed it went in round 22, the Full scan pill shows the progress): true only while something reads the auction house now: the full scan, a Profit scan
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

---------------------------------------------------------------------------
-- Sides switched off (Settings > General > Features; Ben, Dec 28: "so that people can use only our core
-- feature"). The switch leaves them out and nothing lands on them; nothing saved is touched.
---------------------------------------------------------------------------

local FEATURE_OF = { shop = "buy", sell = "sell" } -- side -> feature; the Snipe side ("buy") has none
local NAMES = { buy = L["Buy"], sell = L["Sell"], mail = L["Mailbox"] }

function ns.SideOn(side)
	local key = FEATURE_OF[side]
	return not key or ns.FeatureOn(key)
end

-- The one chat line for a command that asks for something switched off.
function ns.FeatureOffLine(key)
	ns.Print(L["%s is switched off: Settings > General > Features."]:format(NAMES[key] or key))
end

-- What has to stop or come back when a feature is switched: key -> function(on).
ns.FEATURE_APPLY = {
	mail = function() if ns.MailboxChanged then ns.MailboxChanged() end end,
	buy = function(on)
		if ns.CraftFeature then ns.CraftFeature(on) end
		if on then return end
		if ns.Groups then
			ns.Groups.SetContinuous(false)
			ns.Groups.StopRun()
		end
		if ns.ShopOff then ns.ShopOff() end
		if ns.CraftPlan then ns.CraftPlan.Abort() end
		if ns.craft.active then ns.StopCraftScan() end
		if ns.Waylaid and ns.Waylaid.fast then ns.Waylaid.StopFast() end
	end,
	sell = function(on)
		if ns.shop then ns.shop.from = nil end -- no Back button to Sell
		if ns.SellOff and not on then ns.SellOff() end
		if ns.OwnStop and not on then ns.OwnStop() end
	end,
}

function ns.ApplyFeature(key)
	local apply = ns.FEATURE_APPLY[key]
	if apply then apply(ns.FeatureOn(key)) end
	if not ns.SideOn(ns.ShownSide()) then ns.SetSide("buy") end
	local f = ns.ui
	if f then
		if f.side then f.side.Relayout() end
		ns.UpdateSideControls()
		if ns.DayBar then ns.DayBar.Update() end
	end
	ns.RefreshWindow()
end

-- The one setter.
function ns.SetFeature(key, on)
	if not db then return end
	local was = ns.FeatureOn(key)
	db[ns.FeatureKey(key)] = on and true or false
	if was ~= ns.FeatureOn(key) then ns.ApplyFeature(key) end
end

-- Shows a side. Nothing is rebuilt: the other sides' controls are hidden, their state stays.
function ns.SetSide(side)
	if not KNOWN[side] then side = "buy" end
	if not ns.SideOn(side) then return end
	local crafting = db and db.tab == "craft"
	if not db or ns.Side() == side and not (crafting and side == "buy") then return end
	local old = ns.Side()
	offsets[old] = ns.offset
	if old == "buy" then
		if not crafting then db.buyTab = db.tab end
		-- a purchase waiting for its click is let go: the key buys nothing on the other sides
		local st = buy.state
		if st == "item_ready" or st == "commodity_ready" or st == "quote_ok" then
			if st == "quote_ok" and ns.CancelQuote then ns.CancelQuote() end
			ns.ResetBuy(L[SWITCHED[side] or SWITCHED.shop])
		end
	elseif old == "shop" and ns.ShopLeave then
		ns.ShopLeave() -- a quote of the Buy side waiting for its click is let go
	end
	db.tab = side == "buy" and ns.SnipeTab() or side
	ns.offset = offsets[side] or 0
	if charDB then charDB.side = side end
	ns.statusText = ns.sideStatus[side] or ""
	if ns.ui then
		ns.FitStatus(ns.statusText)
		ns.LayoutTabs()
		ns.UpdateSideControls()
	end
	ns.RefreshWindow()
end

-- Buy > Crafting (2.1): from any side.
function ns.ShowCraft()
	if not db or db.tab == "craft" or not ns.FeatureOn("buy") then return end
	ns.SetSide("shop") -- lets a purchase waiting for its click go
	if ns.ShopLeave then ns.ShopLeave() end
	db.tab, ns.offset = "craft", 0
	ns.statusText = ns.sideStatus.buy or ""
	if ns.ui then
		ns.FitStatus(ns.statusText)
		ns.LayoutTabs()
		ns.UpdateSideControls()
	end
	ns.RefreshWindow()
end

-- The next side: Snipe, Buy, Sell, Snipe ... (those switched on)
function ns.ToggleSide()
	local cur = ns.ShownSide()
	for i, side in ipairs(ORDER) do
		if side == cur then
			for step = 1, #ORDER - 1 do
				local other = ORDER[(i + step - 1) % #ORDER + 1]
				if ns.SideOn(other) then return ns.SetSide(other) end
			end
		end
	end
end

local function Bound(side)
	if not ns.SideOn(side) then return ns.FeatureOffLine(FEATURE_OF[side]) end
	ns.SetSide(side)
end

-- Key bindings (Bindings.xml): "Next side" and one key per side.
function VendorFloor_ToggleSide()
	if not (ns.SideOn("shop") or ns.SideOn("sell")) then return ns.Print(L["Buy and Sell are switched off: Settings > General > Features."]) end
	ns.ToggleSide()
end
function VendorFloor_SideBuy() Bound("shop") end
function VendorFloor_SideProfit() ns.SetSide("buy") end
function VendorFloor_SideSell() Bound("sell") end

-- At ADDON_LOADED, after db.tab is checked: the side of this character. A saved "buy" is the
-- Snipe side (it was called Buy in #118, then Profit); without a saved side it opens there too: that is
-- what VendorFloor is about (2.1).
function ns.InitSide()
	if type(VendorFloorCharDB) ~= "table" then VendorFloorCharDB = {} end
	charDB = VendorFloorCharDB
	if db.tab == "vendor" or db.tab == "de" then db.buyTab = db.tab end
	local side = charDB.side
	-- a side switched off: Snipe, and the character's saved side stays for when it is on again
	if not KNOWN[side] or not ns.SideOn(side) then side = "buy" end
	db.tab = side == "buy" and ns.SnipeTab() or side
end

-- Where the auction house opens (Settings > General > Auction house, "Start on", db.startTab; Ben,
-- Dec 24: Sell > Sell to sell quickly). "last" (or nothing) keeps the side and page used last.
ns.START_TABS = {
	{ "last", L["Last used"] },
	{ "search", L["Buy > Search"] },
	{ "profit", L["Snipe"] },
	{ "sell", L["Sell > Sell"] },
	{ "auctions", L["Sell > Your auctions"] },
}
-- the side each of them opens on
ns.START_SIDES = { search = "shop", sell = "sell", auctions = "sell" }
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
	if ns.START_SIDES[v] and not ns.SideOn(ns.START_SIDES[v]) then v = "profit" end
	if v == "search" then
		if ns.ShowBuyTab then ns.ShowBuyTab("Search", true) else ns.SetSide("shop") end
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
	local crafting = db ~= nil and db.tab == "craft"
	-- (without Snipe.lua, loaded only after a full restart of the game: the old controls)
	local old = ns.Snipe == nil and ns.Side() == "buy"
	f.scan:SetShown(crafting or old)
	f.full:SetShown(false) -- the pill in the header
	f.loop:SetShown(old and not crafting) -- the Snipe page's Start
	if ns.ShowMins then ns.ShowMins() end
	if f.side then f.side:Update() end
	-- first what goes, then what comes: each covers the window's own parts while it shows
	local snipe = ns.Side() == "buy" and not crafting
	if ns.ShowSnipe and not snipe then ns.ShowSnipe(false) end
	if ns.ShowShop then ns.ShowShop(ns.Side() == "shop") end
	if ns.ShowSnipe and snipe then ns.ShowSnipe(true) end
	if ns.ShowCraftTabs then ns.ShowCraftTabs(crafting) end
	ns.UpdateSellButton()
	if ns.IntroSide then ns.IntroSide() end
end

-- "Search" (the current low of the item clicked) on Sell; lit while it runs or waits for the Buy
-- scan. Your auctions has none: its big button checks for undercuts (#119).
-- "Scan all" left of the big button on the Sell list; "Stop" while it runs.
local function UpdateScanAll()
	local f, sell = ns.ui, ns.sell
	local b = f and f.scanAll
	if not (b and sell) then return end
	local on = ns.Side() == "sell" and ns.SellPage() == "sell"
	b:SetShown(on)
	if f.share then
		f.share:ClearAllPoints()
		f.share:SetPoint("RIGHT", on and b or f.action, "LEFT", -8, 0)
	end
	if not on then return end
	b:SetHeight(f.action:GetHeight() or 24)
	b:SetText(sell.all and L["Stop"] or L["Scan all"])
	if b.icon then b.icon:SetTexture((f.art or "") .. (sell.all and "stop" or "scan")) end
	local fs = b:GetFontString()
	b:SetWidth(math.max(90, math.ceil((fs and fs:GetStringWidth() or 0) + 44)))
	b:SetEnabled(sell.all ~= nil or (ns.ahOpen and sell.rows[1] ~= nil) or false)
	-- "Clear all" above spans both buttons: its text fits their width of now
	if f.clearAll and f.clearAll:IsShown() and ns.UpdateClearAll then ns.UpdateClearAll(true) end
end

function ns.ScanAllClick()
	if ns.sell.all then ns.SellStopScan() else ns.SellScanAll() end
end

function ns.UpdateSellButton()
	UpdateScanAll()
	local b, sell = ns.ui and ns.ui.sellBtn, ns.sell
	if not (b and sell) then return end
	b:SetShown(ns.Side() == "sell" and ns.SellPage() == "sell")
	if not b:IsShown() then return end
	b:SetText(L["Search"])
	local searching = sell.search and not sell.search.auto
	b:SetEnabled(sell.sel ~= nil and not searching and not sell.posting)
	b:SetOn(searching and true or (sell.pending ~= nil and sell.pending.fn == ns.SellSearch))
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

-- Snipe's mark: a coin between the corners of a sight (sketch VF-Snipe-Tab, B)
ns.SNIPE_ICON = "Interface\\AddOns\\VendorFloor\\Icons\\snipe"
-- The finds of the Snipe page, whichever side shows (ns.Refresh counts them).
function ns.SnipeCount()
	local c = ns.tabCounts or {}
	return (ns.KindOn("vendor") and c.vendor or 0) + (ns.KindOn("de") and c.de or 0)
end

local SLIDE = 0.12 -- seconds the gold thumb takes to the other side; the content switches at once

-- A segmented control of its own (#119): keys, labels and icons; get() the key shown, set(key) on
-- a click. Used by the side switch and by the statistics period. Returns the frame; :Fit(h, maxW)
-- sizes it to its texts, :Update() moves the thumb.
-- An item with keep = true keeps its icon in a narrow window, where the others lose theirs; with one,
-- each segment is as wide as its own text. tex: its icon's file; live(): the icon is green while true;
-- on(): false leaves the item out; with one item left there is no control at all (1 px wide, self.none).
-- count(): a number behind the label, none at 0 (2.1, sketch VF-Snipe-Tab: finds seen from Buy and Sell).
function ns.Segmented(parent, items, get, set, tip)
	local C = ns.C
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	local art = UI and UI.Art and UI:Art("VendorFloor") or "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\"
	local sw = CreateFrame("Button", nil, parent)
	sw:RegisterForClicks("LeftButtonUp")
	local rim, track, thumb = Pill(sw, art, "BACKGROUND", 0), Pill(sw, art, "BACKGROUND", 1), Pill(sw, art, "ARTWORK", 0)
	local segs, own = {}, false
	for i, it in ipairs(items) do
		local s = { key = it.key, on = it.on, keep = it.keep, live = it.live, count = it.count, x = 0, w = 0, badgeW = 0 }
		own = own or it.keep == true
		if it.icon or it.tex then
			s.icon = sw:CreateTexture(nil, "OVERLAY")
			s.icon:SetTexture(it.tex or art .. it.icon)
			s.icon:SetSize(14, 14)
		end
		s.text = sw:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		s.text:SetText(it.label)
		if it.count then
			s.badge = CreateFrame("Frame", nil, sw)
			s.badge.pill = Pill(s.badge, art, "ARTWORK", 0)
			s.badge.text = s.badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			s.badge.text:SetPoint("CENTER", 0, 0)
			s.badge.text:SetShadowOffset(0, 0)
			s.badge:Hide()
		end
		segs[i] = s
	end
	local h, hover = 24, nil
	local fitH, fitMax -- the last Fit's
	local thumbX, thumbW, fromX, toX, slideAt = 0, 0, 0, 0, nil
	local fromW, toW = 0, 0
	local vis = segs -- the items shown (on)
	local function Cur()
		local key = get()
		for _, s in ipairs(vis) do if s.key == key then return s end end
		return vis[1]
	end
	local function Paint()
		local cur = get()
		for _, s in ipairs(segs) do
			local on = s.key == cur
			local c = on and C.dark or (hover == s.key and C.text or C.muted)
			s.text:SetTextColor(c[1], c[2], c[3])
			-- dark text on gold needs no shadow (Ben, Dec 28); the light one keeps the game's
			s.text:SetShadowOffset(on and 0 or 1, on and 0 or -1)
			local live = not on and s.live and s.live()
			if s.icon then
				local ic = live and ns.Kit.GREEN or c
				s.icon:SetVertexColor(ic[1], ic[2], ic[3], 1)
			end
			if s.badge then
				local bg, fg = on and C.dark or live and ns.Kit.GREEN or C.gold, on and C.gold or C.dark
				s.badge.pill:Color(bg)
				s.badge.text:SetTextColor(fg[1], fg[2], fg[3])
			end
		end
		rim:Color(C.line)
		track:Color(C.well)
		thumb:Color(C.gold)
	end
	local function PlaceThumb(x, w)
		thumbX, thumbW = x, w
		thumb:Place(x, 2, w - 4, h - 4)
	end
	-- the numbers as they are now; true when one takes another width than before
	local function Count()
		local changed = false
		for _, s in ipairs(segs) do
			if s.badge then
				local c = s.count() or 0
				s.badge.text:SetText(c > 99 and "99+" or tostring(c))
				-- one and two digits take the same room: the switch does not jump with every find
				local w = c <= 0 and 0 or max(22, ceil(s.badge.text:GetStringWidth() + 12))
				if w ~= s.badgeW then s.badgeW, changed = w, true end
			end
		end
		return changed
	end
	-- each segment as wide as the widest text (own: as its own); within maxW without the icons (own: the
	-- kept one stays at first), then in the small font
	function sw:Fit(height, maxW)
		fitH, fitMax = height, maxW
		h = height or h
		Count()
		vis = {}
		for _, s in ipairs(segs) do
			local shown = not s.on or s.on()
			if shown then vis[#vis + 1] = s end
		end
		self.none = #vis < 2
		for _, s in ipairs(segs) do
			local shown = not self.none and (not s.on or s.on() == true)
			s.text:SetShown(shown)
			if s.icon then s.icon:SetShown(shown) end
			if s.badge and not shown then s.badge:Hide() end
		end
		rim:Show(not self.none)
		track:Show(not self.none)
		thumb:Show(not self.none)
		self:EnableMouse(not self.none)
		if self.none then
			self:SetSize(1, h)
			return
		end
		for _, s in ipairs(vis) do s.text:SetFontObject("GameFontHighlight") end
		local icons = "all"
		local function HasIcon(s) return s.icon ~= nil and (icons == "all" or icons == "keep" and s.keep == true) end
		local function Content(s) return s.text:GetStringWidth() + (HasIcon(s) and 20 or 0) + (s.badgeW > 0 and s.badgeW + 6 or 0) end
		local function Measure()
			local widest, total = 0, 0
			for _, s in ipairs(vis) do widest = max(widest, Content(s)) end
			for _, s in ipairs(vis) do
				s.w = ceil((own and Content(s) or widest) + 24)
				s.x = total
				total = total + s.w
			end
			return total
		end
		local total = Measure()
		for _, mode in ipairs(own and { "keep", "none" } or { "none" }) do
			if maxW and total > maxW then
				icons = mode
				total = Measure()
			end
		end
		if maxW and total > maxW then
			for _, s in ipairs(vis) do s.text:SetFontObject("GameFontHighlightSmall") end
			total = Measure()
		end
		self:SetSize(total, h)
		rim:Place(0, 0, total, h)
		track:Place(1, 1, total - 2, h - 2)
		for _, s in ipairs(vis) do
			local withIcon = HasIcon(s)
			local left = s.x + (s.w - Content(s)) / 2
			if s.icon then
				s.icon:SetShown(withIcon)
				s.icon:ClearAllPoints()
				s.icon:SetPoint("LEFT", self, "LEFT", left, 0)
			end
			s.text:ClearAllPoints()
			if withIcon then
				s.text:SetPoint("LEFT", s.icon, "RIGHT", 6, 0)
			elseif s.badgeW > 0 then
				s.text:SetPoint("LEFT", self, "LEFT", left, 0)
			else
				s.text:SetPoint("CENTER", self, "LEFT", s.x + s.w / 2, 0)
			end
			if s.badge then
				s.badge:SetShown(s.badgeW > 0)
				if s.badgeW > 0 then
					s.badge:SetSize(s.badgeW, 16)
					s.badge:ClearAllPoints()
					s.badge:SetPoint("LEFT", s.text, "RIGHT", 6, 0)
					s.badge.pill:Place(0, 0, s.badgeW, 16)
				end
			end
		end
		local cur = Cur()
		PlaceThumb(cur.x + 2, cur.w)
		toX, toW, slideAt = thumbX, thumbW, nil
		Paint()
	end
	function sw:Refit() self:Fit(fitH, fitMax) end
	local function SegAt()
		local x = GetCursorPosition() / sw:GetEffectiveScale() - (sw:GetLeft() or 0)
		for i = #vis, 2, -1 do if x >= vis[i].x then return vis[i].key end end
		return vis[1].key
	end
	-- runs only while the thumb slides or the mouse is over the switch (the hovered segment lights up)
	local function OnUpdate(self)
		if slideAt then
			local t = min((GetTime() - slideAt) / SLIDE, 1)
			t = 1 - (1 - t) * (1 - t) -- ease out
			PlaceThumb(fromX + (toX - fromX) * t, fromW + (toW - fromW) * t)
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
		-- a number that came or went changes the width: laid out again (Relayout: with what sits next to it)
		if fitH and Count() then
			if self.Relayout then self.Relayout() else self:Fit(fitH, fitMax) end
		end
		if self.none then return end
		local cur = Cur()
		if cur.x + 2 ~= toX then
			fromX, fromW, toX, toW, slideAt = thumbX, thumbW, cur.x + 2, cur.w, GetTime()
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
	function pill:Paint()
		local on, players = false, 0
		if ns.ShareToday then on, players = ns.ShareToday() end
		local c = on and SOFT_GREEN or C.muted
		dot:SetVertexColor(c[1], c[2], c[3], on and 0.9 or 0.6)
		text:SetText(on and L["%d sharing"]:format(players) or L["Sharing off"])
		local tc = on and C.text or C.muted
		text:SetTextColor(tc[1], tc[2], tc[3])
		local w = ceil(text:GetStringWidth()) + 30
		if self:GetWidth() ~= w then
			self:SetWidth(w)
			-- a longer count needs more room: the menu look lays its header out again
			if self.laidOut and ns.LayoutHeader then ns.LayoutHeader() end
		end
	end
	-- point, relative point and offsets on anchor; fits false hides it
	function pill:Place(anchor, point, rel, x, y, fits)
		self:ClearAllPoints()
		self:SetPoint(point, anchor, rel, x, y)
		self:SetShown(fits and true or false)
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
		{ key = "buy", label = L["Snipe"], tex = ns.SNIPE_ICON, keep = true, count = ns.SnipeCount,
			live = function() return ns.Snipe ~= nil and ns.Snipe.Running() and not ns.Snipe.Resting() end },
		{ key = "shop", label = L["Buy"], icon = "basket", on = function() return ns.SideOn("shop") end },
		{ key = "sell", label = L["Sell"], icon = "bag", on = function() return ns.SideOn("sell") end },
	}, ns.ShownSide, ns.SetSide, function(tt)
		if ns.SideOn("shop") and ns.SideOn("sell") then
			tt:AddLine(L["Snipe | Buy | Sell"])
			tt:AddLine(L["Snipe: auctions below what a vendor pays or their materials are worth. Buy: search, groups to sell again, crafting, Waylaid. Sell: your bags, your auctions and the statistics."], 1, 1, 1, true)
		else
			local other = ns.SideOn("shop") and "shop" or "sell"
			tt:AddLine(L["Snipe"] .. " | " .. NAMES[FEATURE_OF[other]])
			tt:AddLine(L["Snipe: auctions below what a vendor pays or their materials are worth."], 1, 1, 1, true)
			tt:AddLine(other == "shop" and L["Buy: search, groups to sell again, crafting, Waylaid."]
				or L["Sell: your bags, your auctions and the statistics."], 1, 1, 1, true)
		end
		local key = GetBindingKey and GetBindingKey("VENDORFLOOR_SIDE")
		tt:AddLine(key and L["Next side: %s"]:format(key) or L["Keys for it: Key Bindings > AddOns > VendorFloor."], 0.7, 0.7, 0.7, true)
		if ns.Side() ~= "buy" and ns.BuyRunning() then tt:AddLine(L["Sniping goes on."], C.gold[1], C.gold[2], C.gold[3]) end
	end)
	sw:SetPoint("TOPLEFT", 6, -12)
	local pill = ns.BuildSharePill(sw, art)
	-- Where the sharing pill sits (round 22, Ben: the "Scan running" mark went, the Full scan pill
	-- shows the progress): in the menu look right of the switch, in the header; ns.LayoutHeader keeps
	-- room for it before the name and the switch's icons, so it always shows. Blizzard's look has no
	-- header (the scan buttons sit right of the switch): there it takes the footer's place left of
	-- Share, where the old "Sharing prices" line was.
	function sw:ShareNeed() return ceil(pill:GetWidth()) + 10 end
	-- whether the pill fits into room (nil: no limit)
	function sw:ShareFits(room) return room == nil or room >= self:ShareNeed() end
	function sw:PlaceShare(room)
		pill:SetParent(self)
		pill.laidOut = true
		-- without a switch the pill takes its place
		if self.none then
			pill:Place(self, "LEFT", "LEFT", 0, 0, self:ShareFits(room))
		else
			pill:Place(self, "LEFT", "RIGHT", 10, 0, self:ShareFits(room))
		end
		if f.status and f.share then f.status:SetPoint("RIGHT", f.share, "LEFT", -12, 0) end
	end
	function sw:ShareInFooter()
		pill:SetParent(f.body)
		pill.laidOut = nil
		pill:Place(f.share, "BOTTOMRIGHT", "BOTTOMLEFT", -12, 3, true)
		if f.status then f.status:SetPoint("RIGHT", pill, "LEFT", -12, 0) end
	end
	-- a segment that came or went: laid out again (the menu look puts its header's layout here)
	sw.Relayout = function() sw:Refit() end
	sw:Fit(24, 138) -- Blizzard's left column; the menu look fits it again in its header
	if f.share then sw:ShareInFooter() else sw:PlaceShare(nil) end
	f.side, f.sharePill = sw, pill
end
