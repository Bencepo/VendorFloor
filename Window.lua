-- VendorFloor: Window: building the frame (BuildUI), text windows, opening the window.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local GetItemInfo = ns.GetItemInfo
local floor, min, max = math.floor, math.min, math.max
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)
-- from Core.lua
local L, Money, ParseMoney, PlainMoney, ROW_HEIGHT, SetStatus = ns.L, ns.Money, ns.ParseMoney, ns.PlainMoney, ns.ROW_HEIGHT, ns.SetStatus
local buy, craft, full, queue, scan = ns.buy, ns.craft, ns.full, ns.queue, ns.scan
-- from Finds.lua
local Ignore, SetMinProfit = ns.Ignore, ns.SetMinProfit
-- from Buy.lua
local CancelQuote, Select = ns.CancelQuote, ns.Select
-- from FullScan.lua
local FullTick, StopCraftScan = ns.FullTick, ns.StopCraftScan
-- from UI.lua
local AHT, C, Flat, FlatButton, FlatToggle, PlaceWindow = ns.AHT, ns.C, ns.Flat, ns.FlatButton, ns.FlatToggle, ns.PlaceWindow
local StopAll = ns.StopAll

-- Lists and tools, shown in the menu window (Settings.lua) next to the settings: { label, open, icon }.
ns.MENU_ENTRIES = {
	{ L["Watchlist"], function() if ns.ToggleWishlist then ns.ToggleWishlist() end end, "eye" },
	{ L["Ignore list"], function() if ns.ToggleIgnoreList then ns.ToggleIgnoreList() end end, "ban" },
	{ L["Hidden on the Sell tab"], function() if ns.ToggleSellHidden then ns.ToggleSellHidden() end end, "ban" },
	{ L["Disenchant basket"], function() if ns.ToggleBasket then ns.ToggleBasket() end end, "basket" },
	{ L["Statistics"], function() ns.ShowInfo(L["Statistics"], ns.StatsLines()) end, "chart" },
	{ L["Your auctions"], function() ns.ShowInfo(L["Your auctions"], nil, function() return ns.SalesLines and ns.SalesLines() or {} end) end, "gavel" },
	{ L["Your disenchants"], function() ns.ShowInfo(L["Your disenchants"], nil, ns.DeLines) end, "sparkle" },
	{ L["Export for the website"], function() ns.ShowExport() end, "export" },
	{ L["Purchase log"], function() if ns.ShowCopy then ns.ShowCopy(L["VendorFloor: purchase log"], ns.Diagnose(buy.deal)) end end, "file" },
	{ L["How it works"], function() if ns.ShowIntro then ns.ShowIntro(true) end end, "help" },
}

-- The menu look of the main window (every style but "blizzard"): logo and name in a header, the
-- tabs as a segmented control, Menu and Close as round buttons, Scan / Full scan / Continuous and
-- the filters in two rows above the list, a large buy button at the bottom. Inside the auction
-- house it covers the auction house's own frame (PlaceWindow).
function ns.LayoutModern(f)
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (UI and UI.RoundButton and UI.SkinAHTabs and UI.HeaderShade) then return end
	local body, HEAD = f.body, AHT.head
	f.T = { bg = C.bg, panel = C.panel, line = C.line, well = C.well, text = C.text, muted = C.muted, accent = C.gold }
	f.art = UI:Art("VendorFloor")
	f.modern = true

	-- header: logo and name in the middle, Menu and Close as round buttons on the right
	local head = CreateFrame("Frame", nil, f)
	head:SetPoint("TOPLEFT", 1, -1)
	head:SetPoint("TOPRIGHT", -1, -1)
	head:SetHeight(HEAD - 1)
	-- inside the auction house the header moves the whole auction house (BencepoUI 28, one spot
	-- shared with other addons), right-click puts it back; on its own it moves this window as before
	if UI.AHStartDrag then
		head:EnableMouse(true)
		head:RegisterForDrag("LeftButton")
		head:SetScript("OnDragStart", function()
			if f.embedded then UI:AHStartDrag() else f:StartMoving() end
		end)
		head:SetScript("OnDragStop", function()
			if f.embedded then UI:AHStopDrag() return end
			local stop = f:GetScript("OnDragStop")
			if stop then stop(f) end
		end)
		head:SetScript("OnMouseUp", function(_, button)
			if button == "RightButton" and f.embedded then UI:AHReset() end
		end)
	end
	local shade = head:CreateTexture(nil, "BACKGROUND")
	shade:SetAllPoints()
	local line = head:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
	line:SetHeight(1)
	line:SetPoint("BOTTOMLEFT")
	line:SetPoint("BOTTOMRIGHT")
	-- with a background colour of the player's own the header is near black behind the name and the
	-- buttons and fades into that colour below, without a line (UI:HeaderShade); without one it runs
	-- from the background up to the panel colour as before. Repainted at once when the look changes.
	local lookTheme = ns.lookTheme or {}
	UI:OnLook(shade, function()
		local look = lookTheme.look
		local own = type(look) == "table" and type(look.bg) == "table"
		line:SetShown(not own)
		if own then
			shade:SetColorTexture(0, 0, 0, 0)
			return
		end
		shade:SetColorTexture(1, 1, 1, 1)
		if not (CreateColor and pcall(shade.SetGradient, shade, "VERTICAL", CreateColor(C.bg[1], C.bg[2], C.bg[3], 1), CreateColor(C.panel[1], C.panel[2], C.panel[3], 1))) then
			shade:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 1)
		end
	end)
	UI:HeaderShade(f, lookTheme, { dark = HEAD - 1, soft = 40, inset = 1 })
	local name = head:CreateFontString(nil, "OVERLAY")
	UI:TitleFont(name, "VendorFloor", 20, "GameFontNormalLarge")
	name:SetTextColor(C.text[1], C.text[2], C.text[3])
	name:SetText("VendorFloor")
	-- logo and name on the left, the side switch next to them (#119 1a, the approved picture)
	local logo = head:CreateTexture(nil, "ARTWORK")
	logo:SetTexture("Interface\\AddOns\\VendorFloor\\Icons\\logo")
	logo:SetSize(36, 36)
	logo:SetPoint("LEFT", head, "LEFT", 14, -1)
	name:SetPoint("LEFT", logo, "RIGHT", 10, 1)
	local glow = UI:ArtTex(head, f.art, "glow", "BACKGROUND", 90, { C.gold[1], C.gold[2], C.gold[3], 0.22 })
	glow:SetPoint("CENTER", logo, "CENTER")
	-- inside the auction house its own close button stays (in our look, UI:SkinCloseButton):
	-- closing the auction house from addon code taints the game's panels. Away from it, our own.
	local closeBtn = UI:RoundButton(f, "close", 28, CLOSE or "Close", nil, function() f:Hide() end)
	closeBtn:SetPoint("RIGHT", head, "RIGHT", -12, 0)
	-- above the header, which takes the mouse for dragging (round 11: the X did not close the window)
	closeBtn:SetFrameLevel(head:GetFrameLevel() + 5)
	f.closeRound = closeBtn
	local menu = UI:RoundButton(f, "gear", 28, L["Menu"], L["Settings, lists and tools."], function() ns.ToggleSettings() end)
	menu:SetPoint("RIGHT", head, "RIGHT", -48, 0)
	-- above the header, which takes the mouse for dragging the auction house
	menu:SetFrameLevel(head:GetFrameLevel() + 5)
	f.menuBtn:Hide()
	f.menuRound = menu -- the first steps point at it (Intro.lua)
	-- Full scan in the header, between the sharing pill and the gear (Ben, Dec 24; round 8, design A: a
	-- round button like the gear): one click runs the full scan (ns.StartFull, FullScan.lua: throttle
	-- rule, reading in batches per frame); a gold ring fills while it runs, a dim ring shows the time
	-- left of the 15 minutes' cooldown; the tooltip says the state
	f.fullRound = ns.BuildFullRound(f, UI)
	f.fullRound:SetPoint("RIGHT", menu, "LEFT", -8, 0)
	f.fullRound:SetFrameLevel(head:GetFrameLevel() + 5)
	f.close:Hide()
	f.mhead = head
	-- Buy | Profit | Sell right of the name (#119), above the header like the round buttons; it and
	-- the "Scan running" text get the room left between the name and the round buttons, so no text
	-- is cut in a narrow window (the name goes first, then the icons, then the larger font)
	f.side:SetParent(head)
	f.side:SetFrameLevel(head:GetFrameLevel() + 5)
	local function LayoutHeader()
		local w = head:GetWidth() or 0
		if w <= 0 then return end
		local nameW = name:GetStringWidth() or 0
		local left = 14 + 36 + 10 + nameW + 18
		-- the round buttons: close, gear and Full scan (round 8: a round button like the gear, 28 + 8)
		local room = w - left - 84 - (f.fullRound:GetWidth() + 8)
		name:SetShown(room >= 220)
		if not name:IsShown() then
			left = 14 + 36 + 14
			room = w - left - 84 - (f.fullRound:GetWidth() + 8)
		end
		f.side:ClearAllPoints()
		f.side:SetPoint("LEFT", head, "LEFT", left, 0)
		f.side:Fit(32, max(room - 20, 120))
		f.side:MarkRoom(room - f.side:GetWidth())
	end
	head:SetScript("OnSizeChanged", LayoutHeader)
	f:HookScript("OnShow", LayoutHeader)
	ns.LayoutHeader = LayoutHeader

	-- a symbol in front of a button's text, in the colour of its text
	local function addIcon(b, icon, color)
		local fs = b:GetFontString()
		local ic = b:CreateTexture(nil, "ARTWORK")
		ic:SetTexture(f.art .. icon)
		ic:SetSize(14, 14)
		fs:ClearAllPoints()
		fs:SetPoint("CENTER", 9, 0)
		ic:SetPoint("RIGHT", fs, "LEFT", -6, 0)
		b:SetScript("OnMouseDown", function(self) if self:IsEnabled() then fs:SetPoint("CENTER", 9, -1) end end)
		b:SetScript("OnMouseUp", function() fs:SetPoint("CENTER", 9, 0) end)
		local restyle = b.Restyle
		function b:Restyle()
			restyle(self)
			local c = color and color(self) or (self.on and C.gold or C.text)
			ic:SetVertexColor(c[1], c[2], c[3], 1)
		end
		b:Restyle()
		b.icon = ic
		return ic
	end
	-- a row of controls centred in the window: a holder frame as wide as its content
	local function row(y)
		local r = CreateFrame("Frame", nil, body)
		r:SetHeight(26)
		r:SetPoint("TOP", body, "TOP", 0, y)
		return r
	end

	-- row 1: the tabs, in the same look as the buttons under them (ns.LayoutTabs places them)
	local tabsRow = row(-10)
	local TAB_ICONS = { vendor = "coin", de = "sparkle", flips = "flame", sell = "bag", craft = "layers", wish = "eye",
		auctions = "gavel", stats = "chart" }
	-- the tabs read as tabs, the buttons under them as buttons: no boxes, larger text, the open
	-- tab in gold with a gold line under it, all on one thin line across the row
	local baseLine = tabsRow:CreateTexture(nil, "BACKGROUND")
	baseLine:SetHeight(1)
	baseLine:SetPoint("BOTTOMLEFT", tabsRow, "BOTTOMLEFT", -10, -3)
	baseLine:SetPoint("BOTTOMRIGHT", tabsRow, "BOTTOMRIGHT", 10, -3)
	baseLine:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
	for mode, tab in pairs(f.tabs) do
		tab:SetParent(tabsRow)
		tab:SetHeight(28)
		addIcon(tab, TAB_ICONS[mode] or "list")
		local fs = tab:GetFontString()
		local path, size = fs:GetFont()
		if path then fs:SetFont(path, (size or 12) + 2, "") end
		tab.icon:SetSize(16, 16)
		fs:SetText(tab.label .. " (88)") -- room for the count
		tab.segWidth = math.ceil(fs:GetStringWidth() + 44)
		fs:SetText(tab.label)
		tab.under = tab:CreateTexture(nil, "ARTWORK")
		tab.under:SetHeight(2)
		tab.under:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 6, -3)
		tab.under:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", -6, -3)
		tab.under:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
		local restyle = tab.Restyle
		function tab:Restyle()
			restyle(self)
			Flat(self, { 0, 0, 0, 0 }, { 0, 0, 0, 0 })
			local c = self.on and C.gold or (self.hover and C.text or C.muted)
			fs:SetTextColor(c[1], c[2], c[3])
			if self.icon then self.icon:SetVertexColor(c[1], c[2], c[3], 1) end
			self.under:SetShown(self.on and true or false)
		end
		tab:Restyle()
	end
	f.segment = tabsRow

	-- row 2: Scan, Full scan, Continuous
	local btnRow = row(-44)
	addIcon(f.scan, "scan")
	addIcon(f.full, "layers")
	local loopLabel = L["Continuous"]
	addIcon(f.loop, "infinity", function(self) return self.checked and C.gold or C.muted end)
	function f.loop:SetChecked(v)
		self.checked = v and true or false
		self:SetText(loopLabel)
		self:SetOn(self.checked)
	end
	f.loop:SetChecked(db.loop)
	local x = 0
	for _, b in ipairs({ f.scan, f.full, f.loop }) do
		b:ClearAllPoints()
		b:SetHeight(26)
		local w = b:GetFontString():GetStringWidth()
		if b == f.full then
			-- wide enough for the countdown text too ("Full scan (14:59)")
			local was = b:GetText()
			b:SetText(L["Full scan (%s)"]:format("14:59"))
			w = math.max(w, b:GetFontString():GetStringWidth())
			b:SetText(was)
		end
		b:SetWidth(math.max(110, math.ceil(w + 44)))
		b:SetPoint("LEFT", btnRow, "LEFT", x, 0)
		x = x + b:GetWidth() + 8
	end
	btnRow:SetWidth(x - 8)
	-- the Sell side's button alone in the middle of the same row (#113)
	addIcon(f.sellBtn, "search")
	f.sellBtn:ClearAllPoints()
	f.sellBtn:SetHeight(26)
	f.sellBtn:SetText(L["Search"])
	local sw = f.sellBtn:GetFontString():GetStringWidth()
	f.sellBtn:SetWidth(math.max(110, math.ceil(sw + 44)))
	f.sellBtn:SetPoint("CENTER", btnRow, "CENTER", 0, 0)

	-- row 3: the filters, centred
	local filterRow = row(-78)
	x = 0
	for _, box in ipairs({ f.profit, f.net }) do
		box:ClearAllPoints()
		box.label:ClearAllPoints()
		box.label:SetPoint("LEFT", filterRow, "LEFT", x, 0)
		box.label:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
		box:SetSize(70, 24)
		box:SetPoint("LEFT", box.label, "RIGHT", 6, 0)
		x = x + math.ceil(box.label:GetStringWidth()) + 6 + 70 + 16
	end
	addIcon(f.pct, "chart")
	addIcon(f.editWish, "eye")
	addIcon(f.flipSearch, "search")
	addIcon(f.sellDur, "clock")
	local shared = 0
	for _, b in ipairs({ f.pct, f.editWish, f.flipSearch }) do
		b:ClearAllPoints()
		b:SetHeight(24)
		b:SetWidth(math.max(120, math.ceil(b:GetFontString():GetStringWidth() + 44)))
		b:SetPoint("LEFT", filterRow, "LEFT", x, 0)
		-- the watchlist button and the item check take turns (one tab each): one place for both
		if b == f.pct then x = x + b:GetWidth() + 8 else shared = math.max(shared, b:GetWidth()) end
	end
	x = x + shared + 8
	filterRow:SetWidth(x - 8)
	-- the Sell side has only the post duration in this row: in the middle (#113)
	f.sellDur:ClearAllPoints()
	f.sellDur:SetHeight(24)
	f.sellDur:SetWidth(math.max(120, math.ceil(f.sellDur:GetFontString():GetStringWidth() + 44)))
	f.sellDur:SetPoint("CENTER", body, "TOP", 0, -78 - 13)

	-- the progress bar across the width, under the filters
	f.bar:ClearAllPoints()
	f.bar:SetPoint("TOPLEFT", body, "TOPLEFT", 12, -110)
	f.bar:SetPoint("TOPRIGHT", body, "TOPRIGHT", -12, -110)

	-- the list across the whole width
	f.catInset:Hide()
	f.listInset:ClearAllPoints()
	f.listInset:SetPoint("TOPLEFT", 8, -(AHT.top - 30))
	f.listInset:SetPoint("BOTTOMRIGHT", -8, AHT.bottom - 4)
	f.hdrCells.name:GetParent():ClearAllPoints()
	f.hdrCells.name:GetParent():SetPoint("TOPLEFT", 9, -(AHT.top - 27))
	f.hdrCells.name:GetParent():SetPoint("RIGHT", body, "RIGHT", -27, 0)
	for _, c in pairs(f.hdrCells) do
		Flat(c, { 0, 0, 0, 0 }, { 0, 0, 0, 0 })
		c.text:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
	end
	for i, r in ipairs(f.rows) do
		r:SetPoint("TOPLEFT", 12, -AHT.top - (i - 1) * ROW_HEIGHT)
		r:SetPoint("RIGHT", body, "RIGHT", -28, 0)
	end
	f.scrollBar:SetPoint("TOPRIGHT", body, "TOPRIGHT", -11, -AHT.top)
	f.scrollBar:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -11, AHT.bottom + 2)
	f.scrollBar:SetWidth(8)
	f.empty:SetPoint("TOPLEFT", 32, -AHT.top - 14)

	-- footer: lines on the left, Share and a large buy button on the right
	f.action:SetSize(300, 32)
	f.action:ClearAllPoints()
	f.action:SetPoint("BOTTOMRIGHT", -12, 12)
	f.share:SetHeight(32)
	addIcon(f.share, "export")
	f.share:SetWidth(math.ceil(f.share:GetFontString():GetStringWidth() + 44))
	f.summary:SetPoint("BOTTOMLEFT", 14, 48)
	f.ledger:SetPoint("BOTTOMLEFT", 14, 30)
	f.status:SetPoint("BOTTOMLEFT", 14, 12)
	-- the list's "8–18 of 19" left of the scroll bar, so the bar does not cover it (round 8)
	f.count:ClearAllPoints()
	f.count:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -26, AHT.bottom + 2)
	f.count:SetJustifyH("RIGHT")
	-- the auction house's money display is covered: the gold on hand above the buy button
	f.gold = body:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	f.gold:SetPoint("BOTTOMRIGHT", f.action, "TOPRIGHT", 0, 6)
	local function showGold() f.gold:SetText(UI:Coins(GetMoney and GetMoney() or 0, 14)) end
	f:HookScript("OnShow", showGold)
	f:RegisterEvent("PLAYER_MONEY")
	f:HookScript("OnEvent", function(_, event) if event == "PLAYER_MONEY" then showGold() end end)
	ns.LayoutTabs(f.tabs)

	-- inside the auction house: its portrait, frame edge and close button hidden while ours shows,
	-- and its tabs at the bottom in our look
	local function blizzParts()
		local a = AuctionHouseFrame
		return a and { a.PortraitContainer, a.portrait, a.PortraitFrame, a.NineSlice, a.TitleContainer } or {}
	end
	f:HookScript("OnShow", function()
		closeBtn:SetShown(not AHT.Embedded())
		if not AHT.Embedded() then return end
		for _, p in pairs(blizzParts()) do
			if p.SetAlpha then p:SetAlpha(0) end
		end
		UI:SkinAHTabs(f.T, AHT.tab)
		UI:SkinCloseButton(AuctionHouseFrame.CloseButton or AuctionHouseFrameCloseButton, f.T, f.art)
	end)
	f:HookScript("OnHide", function()
		for _, p in pairs(blizzParts()) do
			if p.SetAlpha then p:SetAlpha(1) end
		end
		UI:UnskinAHTabs(AHT.tab)
		UI:UnskinCloseButton(AuctionHouseFrame and (AuctionHouseFrame.CloseButton or AuctionHouseFrameCloseButton))
	end)
end

local function BuildUI()
	if ns.ui then return end
	-- style "blizzard": the main window looks like the auction house's own (red buttons, insets);
	-- every other style draws it flat in its colours (UI.lua ns.STYLES)
	local blizz = db.style == "blizzard"
	ns.blizzardSkin = blizz
	-- the menu look (every style but Blizzard's): a header of its own, filters in a row, so the list
	-- starts lower and the footer is a bit taller
	if not blizz then AHT.top, AHT.bottom, AHT.head = 160, 70, 56 end
	local f = CreateFrame("Frame", "VendorFloorFrame", UIParent, "BackdropTemplate")
	f:SetSize(580, 222 + ns.ROWS * ROW_HEIGHT)
	f:SetFrameStrata("HIGH")
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) if not self.embedded then self:StartMoving() end end)
	f:SetScript("OnDragStop", function(self)
		if self.embedded then return end
		self:StopMovingOrSizing()
		ns.SaveSolo(self)
	end)
	f:EnableMouseWheel(true)
	f:SetScript("OnMouseWheel", function(_, delta)
		ns.offset = ns.offset - delta * 3
		ns.RenderRows()
	end)
	f:SetScript("OnHide", function()
		if buy.state == "quoting" or buy.state == "quote_ok" then CancelQuote() end
		StopAll(L["Scan stopped."])
		wipe(buy)
		scan.nextAt = nil
	end)

	-- body: everything but the title row of the detached window. Inside the auction house
	-- it fills the window like Blizzard's own tabs: buttons on top, categories on the
	-- left, the result list with column headers on the right, the buy button bottom right.
	local body = CreateFrame("Frame", nil, f)
	---@diagnostic disable-next-line: undefined-field, param-type-mismatch
	body:SetAllPoints(f)
	body:SetScript("OnSizeChanged", function()
		AHT.Layout(f)
		if ns.ui and ns.ui:IsShown() then ns.Refresh() end
	end)
	f.body = body
	local LEFT_W, LIST_X = 150, 160

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 12, -9)
	title:SetText("VendorFloor")
	title:SetTextColor(unpack(C.gold))
	local version = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	version:SetPoint("LEFT", title, "RIGHT", 6, -1)
	version:SetText(ns.VERSION)
	local head = f:CreateTexture(nil, "ARTWORK")
	head:SetColorTexture(unpack(C.line))
	head:SetHeight(1)
	head:SetPoint("TOPLEFT", 1, -30)
	head:SetPoint("TOPRIGHT", -1, -30)
	f.title, f.version, f.head = title, version, head
	-- dark inset behind the list, like the auction house's result lists
	local function Inset()
		local ok, inset
		if blizz then ok, inset = pcall(CreateFrame, "Frame", nil, body, "InsetFrameTemplate") end
		if not ok or not inset then
			inset = CreateFrame("Frame", nil, body, "BackdropTemplate")
			if blizz then Flat(inset, { 0, 0, 0, 0.35 }, { 0.3, 0.3, 0.3, 0.8 }) else Flat(inset, C.well, C.line) end
		end
		inset:SetFrameLevel(body:GetFrameLevel())
		return inset
	end
	local catInset = Inset()
	f.catInset = catInset
	catInset:SetPoint("TOPLEFT", 0, -46)
	catInset:SetPoint("BOTTOMRIGHT", body, "BOTTOMLEFT", LEFT_W, AHT.bottom - 4)
	local listInset = Inset()
	f.listInset = listInset
	listInset:SetPoint("TOPLEFT", LIST_X - 4, -46)
	listInset:SetPoint("BOTTOMRIGHT", 0, AHT.bottom - 4)

	-- column headers of the result list like Blizzard's (relabelled per tab in ns.ListHeader);
	-- a click sorts by that column
	local COLS = { { "qty", 44 }, { "profit", 96 }, { "unit", 88 }, { "value", 100 }, { "price", 100 } }
	local hdr = CreateFrame("Frame", nil, body)
	hdr:SetPoint("TOPLEFT", LIST_X - 1, -49)
	hdr:SetPoint("RIGHT", body, "RIGHT", -25, 0)
	hdr:SetHeight(22)
	local TABS_TEX = "Interface\\FriendsFrame\\WhoFrame-ColumnTabs"
	local function HeaderCell(key, alignRight)
		local c = CreateFrame("Button", nil, hdr, "BackdropTemplate")
		c:SetHeight(22)
		if blizz then
			local l = c:CreateTexture(nil, "BACKGROUND")
			l:SetTexture(TABS_TEX)
			l:SetTexCoord(0, 0.078125, 0, 0.75)
			l:SetSize(5, 22)
			l:SetPoint("TOPLEFT")
			local r = c:CreateTexture(nil, "BACKGROUND")
			r:SetTexture(TABS_TEX)
			r:SetTexCoord(0.90625, 0.96875, 0, 0.75)
			r:SetSize(4, 22)
			r:SetPoint("TOPRIGHT")
			local m = c:CreateTexture(nil, "BACKGROUND")
			m:SetTexture(TABS_TEX)
			m:SetTexCoord(0.078125, 0.90625, 0, 0.75)
			m:SetPoint("TOPLEFT", l, "TOPRIGHT")
			m:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT")
			c:SetHighlightTexture("Interface\\PaperDollInfoFrame\\UI-Character-Tab-Highlight", "ADD")
		else
			Flat(c, C.panel, C.line)
			local hl = c:CreateTexture(nil, "HIGHLIGHT")
			hl:SetAllPoints()
			hl:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.12)
		end
		c.text = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		c.arrow = c:CreateTexture(nil, "OVERLAY")
		c.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
		c.arrow:SetSize(9, 8)
		c.arrow:Hide()
		if alignRight then
			c.text:SetPoint("RIGHT", -8, 0)
			c.arrow:SetPoint("RIGHT", c.text, "LEFT", -3, 0)
		else
			c.text:SetPoint("LEFT", 26, 0)
			c.arrow:SetPoint("LEFT", c.text, "RIGHT", 3, 0)
		end
		c:SetScript("OnClick", function() ns.SortBy(key) end)
		return c
	end
	f.hdr, f.hdrCells = {}, {}
	local prevCell
	for _, col in ipairs(COLS) do
		local c = HeaderCell(col[1], true)
		c:SetWidth(col[2])
		if prevCell then c:SetPoint("RIGHT", prevCell, "LEFT", 0, 0) else c:SetPoint("RIGHT", hdr, "RIGHT", 0, 0) end
		f.hdr[col[1]], f.hdrCells[col[1]], prevCell = c.text, c, c
	end
	local nameCell = HeaderCell("name", false)
	nameCell:SetPoint("LEFT", hdr, "LEFT", 0, 0)
	nameCell:SetPoint("RIGHT", prevCell, "LEFT", 0, 0)
	f.hdr.name, f.hdrCells.name = nameCell.text, nameCell
	f.hdr.name:SetText(L["Name"])
	f.COLS = COLS

	local close = FlatButton(f, 22, 20)
	close:SetPoint("TOPRIGHT", -6, -5)
	close:SetText("x")
	close:SetScript("OnClick", function() f:Hide() end)
	f.close = close

	f.scan = FlatButton(body, 80, 22)
	f.scan:SetPoint("TOPLEFT", LIST_X, -12)
	f.scan:SetScript("OnClick", function()
		if craft.active then
			StopCraftScan(L["Scan stopped."])
			scan.nextAt = nil
			ns.Refresh()
		elseif scan.active or scan.nextAt or buy.purpose == "check" or (queue[1] and not buy.state) then
			StopAll(L["Scan stopped."])
		elseif db.tab == "craft" then
			ns.StartCraftScan()
		else
			ns.StartScan()
		end
	end)

	-- full scan: every auction at once, allowed every 15 minutes
	f.full = FlatButton(body, 116, 22)
	f.full:SetPoint("LEFT", f.scan, "RIGHT", 6, 0)
	f.full:SetScript("OnClick", function() ns.StartFull() end)
	f.full:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(L["Full scan"])
		GameTooltip:AddLine(L["Reads every auction at once: complete, without checking each item."], 1, 1, 1, true)
		GameTooltip:AddLine(L["The full scan is available every 15 minutes."], 0.7, 0.7, 0.7, true)
		GameTooltip:Show()
	end)
	f.full:HookScript("OnLeave", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)

	-- the Sell side's button in the scan button's place (#113): Search on Sell (Your auctions checks
	-- with its big button, #119); the Buy side's scan keeps running behind it (Sides.lua)
	f.sellBtn = FlatButton(body, 110, 22)
	f.sellBtn:SetPoint("TOPLEFT", LIST_X, -12)
	f.sellBtn:SetText(L["Search"])
	f.sellBtn:SetScript("OnClick", function() ns.SellButtonClick() end)
	f.sellBtn:Hide()

	local loop = FlatToggle(body, L["Continuous"], 116)
	loop:SetPoint("LEFT", f.full, "RIGHT", 6, 0)
	loop:SetChecked(db.loop)
	loop:SetScript("OnClick", function(self)
		db.loop = self:GetChecked() and true or false
		if not db.loop then scan.nextAt = nil end
	end)
	f.loop = loop

	f.count = body:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	f.count:SetPoint("BOTTOMRIGHT", -6, AHT.bottom + 2)

	-- Money input fields on the left (min. profit per unit, min. net profit): the list follows while
	-- you type; Enter or clicking elsewhere keeps the value, Escape undoes it.
	-- get(): stored copper; set(copper, typing): store it; floorAt: the smallest value kept.
	local function MoneyInput(y, label, get, set, floorAt, tooltip)
		local box = CreateFrame("EditBox", nil, body, "InputBoxTemplate, BackdropTemplate")
		box:SetFontObject("GameFontHighlight")
		box:SetSize(LEFT_W - 28, 20)
		box:SetPoint("TOPLEFT", blizz and 16 or 10, y)
		box:SetAutoFocus(false)
		box:SetMaxLetters(16)
		box:SetText(PlainMoney(get()))
		if not blizz then -- a flat field in the style's colours instead of Blizzard's frame
			for _, part in ipairs({ box.Left, box.Middle, box.Right }) do if part then part:Hide() end end
			Flat(box, C.well, C.line)
			box:SetTextInsets(6, 6, 0, 0)
		end
		box:SetScript("OnEditFocusGained", function(self)
			self.before = get()
			self:RegisterEvent("GLOBAL_MOUSE_DOWN")
		end)
		-- every readable value is taken and saved at once (text set by the addon is the stored value, a no-op)
		box:SetScript("OnTextChanged", function(self)
			local copper = ParseMoney(self:GetText())
			if copper and max(floor(copper), floorAt) ~= get() then set(copper, true) end
		end)
		-- a WoW input field keeps the keyboard when you click elsewhere: any click outside ends the input
		box:SetScript("OnEvent", function(self)
			if self:HasFocus() and not self:IsMouseOver() then self:ClearFocus() end
		end)
		box:SetScript("OnEnterPressed", function(self)
			if not ParseMoney(self:GetText()) then
				SetStatus(L["Amount not recognised. Examples: 50%s, 5%s, 1%s 20%s"]:format(ns.COPPER, ns.SILVER, ns.GOLD, ns.SILVER))
			end
			self:ClearFocus()
		end)
		box:SetScript("OnEscapePressed", function(self)
			if self.before and self.before ~= get() then set(self.before, true) end
			self.before = nil
			self:ClearFocus()
		end)
		box:SetScript("OnEditFocusLost", function(self)
			self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
			-- text left unreadable ("50k"): back to the value from before the input, not the part
			-- taken while typing ("50")
			if self.before and not ParseMoney(self:GetText()) and self.before ~= get() then
				set(self.before, true)
			end
			self.before = nil
			self:SetText(PlainMoney(get()))
		end)
		box:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			tooltip()
			GameTooltip:AddLine(L["Examples: 50%s, 5%s, 1%s 20%s. The list follows as you type."]:format(ns.COPPER, ns.SILVER, ns.GOLD, ns.SILVER), 0.7, 0.7, 0.7, true)
			GameTooltip:Show()
		end)
		box:SetScript("OnLeave", function(self)
			if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
		end)
		local text = body:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		text:SetPoint("BOTTOMLEFT", box, "TOPLEFT", -4, 3)
		text:SetText(label)
		box.label = text
		return box
	end

	-- Minimum profit per unit: how far below the vendor price an auction must be
	f.profit = MoneyInput(-176, L["Min. profit/unit"], function() return db.minProfit end, SetMinProfit, 1, function()
		GameTooltip:AddLine(L["Minimum profit per unit"])
		GameTooltip:AddLine(db.tab == "de" and L["Estimated profit per item from disenchanting: what its materials bring at auction house prices, minus the price."]
			or db.tab == "flips" and L["Estimated profit per unit when posted again at the usual price, after the auction house cut."]
			or L["How far below the vendor price an auction must be."], 1, 1, 1, true)
	end)
	-- Minimum net profit: what a find must bring with all its units together (0: off)
	f.net = MoneyInput(-218, L["Min. net profit"], function() return db.minNet or 0 end, ns.SetMinNet, 0, function()
		GameTooltip:AddLine(L["Minimum net profit"])
		GameTooltip:AddLine(L["Hides finds whose net profit, all units together, is lower. 0 turns it off."], 1, 1, 1, true)
	end)

	-- tabs: one list per kind of find, never mixed
	f.tabs = {}
	local labels = { vendor = L["Vendor"], de = L["Disenchant"], flips = L["Market Flips"], sell = L["Sell"], craft = L["Crafting"], wish = L["Watchlist"],
		auctions = L["Your auctions"], stats = L["Statistics"] }
	local nav = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("auctionhouse-nav-button")
	-- a category button like the auction house's list on the left (its atlas when the client has it)
	local function NavButton()
		if not nav or not blizz then return FlatButton(body, LEFT_W - 12, 22) end
		local b = CreateFrame("Button", nil, body)
		b:SetSize(LEFT_W - 12, 22)
		b:SetNormalAtlas("auctionhouse-nav-button")
		b:SetHighlightAtlas("auctionhouse-nav-button-highlight")
		b.sel = b:CreateTexture(nil, "ARTWORK")
		b.sel:SetAtlas("auctionhouse-nav-button-select")
		b.sel:SetAllPoints()
		b.sel:Hide()
		local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		fs:SetPoint("LEFT", 10, 0)
		fs:SetPoint("RIGHT", -6, 0)
		fs:SetJustifyH("LEFT")
		b:SetFontString(fs)
		function b:SetOn(on)
			self.sel:SetShown(on)
			fs:SetFontObject(on and "GameFontHighlightSmall" or "GameFontNormalSmall")
		end
		return b
	end
	-- the Sell side's pages (#113): your bags, your auctions, the statistics
	for _, page in ipairs(ns.SIDE_TABS.sell) do
		local tab = NavButton()
		tab.label = labels[page]
		tab:SetScript("OnClick", function()
			ns.cueClick = GetTime()
			ns.SetSellPage(page)
		end)
		f.tabs[page] = tab
	end
	for _, mode in ipairs(ns.SIDE_TABS.buy) do
		local tab = NavButton()
		tab.label = labels[mode]
		tab:SetScript("OnClick", function()
			db.tab, ns.offset = mode, 0
			ns.cueClick = GetTime()
			if ns.selected and (ns.selected.mode or "vendor") ~= mode then ns.selected = nil end
			-- a find of another tab still waiting for its buy click is let go: it would keep
			-- the Scan button grey and continuous mode waiting on a tab that does not show it
			local st = buy.state
			if buy.deal and (buy.deal.mode or "vendor") ~= mode
				and (st == "item_ready" or st == "commodity_ready" or st == "quote_ok") then
				if st == "quote_ok" then CancelQuote() end
				ns.ResetBuy(L["Tab changed: the purchase waiting on the other tab was let go."])
				return
			end
			ns.Refresh()
		end)
		f.tabs[mode] = tab
	end
	ns.LayoutTabs(f.tabs)

	-- minimum profit in percent: click for more, right-click for less
	local PRESETS = { 0, 5, 10, 15, 20, 25, 35, 50 }
	local pct = FlatButton(body, LEFT_W - 12, 22)
	pct:SetPoint("TOPLEFT", 6, -246)
	pct:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	local function ShowPct()
		local v = db.minPercent or 0
		pct:SetText(v > 0 and L["Min. profit %d%%"]:format(v) or L["Min. profit: any"])
		pct:SetOn(v > 0)
	end
	pct:SetScript("OnClick", function(self, button)
		local v, i = db.minPercent or 0, 1
		for k, p in ipairs(PRESETS) do if p <= v then i = k end end
		if button == "RightButton" then
			i = PRESETS[i] == v and i - 1 or i
			if i < 1 then i = 1 end
		else
			i = min(i + 1, #PRESETS)
		end
		db.minPercent = PRESETS[i]
		ShowPct()
		ns.Refresh()
		if GameTooltip:GetOwner() == self then self:GetScript("OnEnter")(self) end
	end)
	pct:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(L["Minimum profit in percent"])
		GameTooltip:AddLine(L["Finds below this profit (in percent of the price) are hidden, also the ones already listed."], 1, 1, 1, true)
		GameTooltip:AddLine(L["Click: more. Right-click: less."], 0.7, 0.7, 0.7)
		GameTooltip:Show()
	end)
	pct:SetScript("OnLeave", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	ShowPct()
	f.pct, f.ShowPct = pct, ShowPct

	-- watchlist and ignore list: windows of their own (Lists.lua)
	f.editWish = FlatButton(body, LEFT_W - 12, 22)
	f.editWish:SetPoint("TOPLEFT", 6, -280)
	f.editWish:SetText(L["Edit watchlist"])
	f.editWish:SetScript("OnClick", function() if ns.ToggleWishlist then ns.ToggleWishlist() end end)
	-- Market Flips: check one item (Lists.lua), in the same place on the Market Flips tab (#95)
	f.flipSearch = FlatButton(body, LEFT_W - 12, 22)
	f.flipSearch:SetPoint("TOPLEFT", 6, -280)
	f.flipSearch:SetText(L["Check an item"])
	f.flipSearch:SetScript("OnClick", function() if ns.ToggleFlipSearch then ns.ToggleFlipSearch() end end)
	f.flipSearch:Hide()
	-- Sell tab: the duration of the posts, a click for the next one (#96)
	f.sellDur = FlatButton(body, LEFT_W - 12, 22)
	f.sellDur:SetPoint("TOPLEFT", 6, -134) -- under the Sell side's three tabs
	function f.sellDur:Update() self:SetText(L["Post for %d h"]:format(ns.SellHours())) end
	f.sellDur:SetScript("OnClick", function(self)
		db.sellDuration = ns.SellDuration() % 3 + 1
		self:Update()
		ns.Refresh()
	end)
	f.sellDur:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(L["Duration of your posts"])
		GameTooltip:AddLine(L["2, 8 or 24 hours. Longer posts cost a higher deposit. Click for the next one."], 1, 1, 1, true)
		GameTooltip:Show()
	end)
	f.sellDur:SetScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
	f.sellDur:Update()
	f.sellDur:Hide()

	-- scroll bar of the result list, like Blizzard's
	local okSb, sb
	if blizz then okSb, sb = pcall(CreateFrame, "Slider", "VendorFloorScrollBar", body, "UIPanelScrollBarTemplate") end
	if not okSb or not sb then
		-- flat: a thin track with a thumb in the accent colour
		sb = CreateFrame("Slider", nil, body, "BackdropTemplate")
		sb:SetOrientation("VERTICAL")
		Flat(sb, C.well, C.line)
		sb:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
		local thumb = sb:GetThumbTexture()
		thumb:SetSize(10, 24)
		thumb:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 0.9)
	end
	sb:SetPoint("TOPRIGHT", body, "TOPRIGHT", -5, -AHT.top - 16)
	sb:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -5, AHT.bottom + 14)
	sb:SetWidth(16)
	sb:SetMinMaxValues(0, 0)
	sb:SetValueStep(1)
	if sb.SetObeyStepOnDrag then sb:SetObeyStepOnDrag(true) end
	sb.scrollStep = 3
	sb:SetScript("OnValueChanged", function(self, v)
		if self.updating then return end
		v = floor(v + 0.5)
		if v ~= ns.offset then
			ns.offset = v
			ns.RenderRows()
		end
	end)
	f.scrollBar = sb

	-- Menu: opens the VendorFloor window with settings, lists and tools (Settings.lua)
	local menuBtn = FlatButton(body, 80, 22)
	menuBtn:SetPoint("TOPRIGHT", -4, -12)
	menuBtn:SetText(L["Menu"])
	menuBtn:SetScript("OnClick", function() ns.ToggleSettings() end)
	f.menuBtn = menuBtn

	-- progress bar under the buttons
	f.bar = CreateFrame("StatusBar", nil, body)
	f.bar:SetPoint("LEFT", loop, "RIGHT", 12, 0)
	f.bar:SetPoint("RIGHT", menuBtn, "LEFT", -12, 0)
	f.bar:SetHeight(16)
	if blizz then
		f.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
		f.bar:SetStatusBarColor(0.85, 0.65, 0.15)
	else
		f.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
		f.bar:SetStatusBarColor(C.gold[1], C.gold[2], C.gold[3], 0.85)
	end
	f.bar:SetMinMaxValues(0, 1)
	f.bar.bg = f.bar:CreateTexture(nil, "BACKGROUND")
	f.bar.bg:SetAllPoints()
	f.bar.bg:SetColorTexture(0, 0, 0, 0.6)
	f.bar.text = f.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.bar.text:SetPoint("CENTER", 0, 0)
	local font = f.bar.text:GetFont()
	if font then f.bar.text:SetFont(font, 11, "OUTLINE") end
	f.bar:Hide()

	f.rows = {}
	for i = 1, AHT.maxRows do
		local row = CreateFrame("Button", nil, body)
		row:SetHeight(ROW_HEIGHT)
		row:SetPoint("TOPLEFT", LIST_X, -AHT.top - (i - 1) * ROW_HEIGHT)
		row:SetPoint("RIGHT", body, "RIGHT", -26, 0)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		if i % 2 == 0 then
			local zebra = row:CreateTexture(nil, "BACKGROUND", nil, -1)
			zebra:SetAllPoints()
			zebra:SetColorTexture(1, 1, 1, 0.025)
		end
		local hl = row:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		-- red wash for an auction of yours that someone undercut (Your auctions, Ben Dec 2026)
		row.alert = row:CreateTexture(nil, "BACKGROUND", nil, -1)
		row.alert:SetAllPoints()
		row.alert:SetColorTexture(0.85, 0.2, 0.2, 0.22)
		row.alert:Hide()
		row.mark = row:CreateTexture(nil, "BACKGROUND")
		row.mark:SetAllPoints()
		if blizz then
			hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
			hl:SetBlendMode("ADD")
			hl:SetAlpha(0.5)
			row.mark:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
			row.mark:SetBlendMode("ADD")
			row.mark:SetVertexColor(1, 0.82, 0.3, 0.6)
		else
			hl:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.10)
			row.mark:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.22)
		end
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(ROW_HEIGHT - 2, ROW_HEIGHT - 2)
		row.icon:SetPoint("LEFT", 2, 0)
		row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		local rx, last = -6, nil
		for _, col in ipairs(COLS) do
			local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetPoint("RIGHT", rx, 0)
			fs:SetWidth(col[2])
			fs:SetJustifyH("RIGHT")
			fs:SetWordWrap(false)
			row[col[1]], last = fs, fs
			rx = rx - col[2]
		end
		row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
		row.name:SetPoint("RIGHT", last, "LEFT", -6, 0)
		row.name:SetJustifyH("LEFT")
		row.name:SetWordWrap(false)
		row:SetScript("OnClick", function(self, button)
			if self.sell then
				ns.SellClick(self, button)
				return
			end
			-- crafting tab (CraftPlan.lua): click asks how many to craft, right-click opens the ignore menu
			if self.craft then
				if ns.CraftClick then ns.CraftClick(self, button) end
				return
			end
			if not self.deal then return end
			if button ~= "RightButton" and IsAltKeyDown() then
				-- Alt+click: everything about this find plus the purchase log, to copy into a bug report
				ns.ShowCopy(L["VendorFloor: bug report"], ns.Diagnose(self.deal))
				return
			end
			if button ~= "RightButton" then
				Select(self.deal, true)
				return
			end
			local d = self.deal
			-- a small menu instead of hiding at once: a stray right-click hid items for good
			if MenuUtil and MenuUtil.CreateContextMenu then
				MenuUtil.CreateContextMenu(self, function(_, root)
					root:CreateTitle(d.name or ("item:" .. d.id))
					root:CreateButton(L["Hide this item"], function() Ignore(d) end)
					if d.mode ~= "wish" then
						root:CreateButton(L["Add to watchlist"], function() if ns.WishPrefill then ns.WishPrefill(d.id, d.price) end end)
					end
				end)
			elseif IsShiftKeyDown() then
				Ignore(d)
			else
				SetStatus(L["Shift + right-click hides an item."])
			end
		end)
		row:SetScript("OnEnter", function(self)
			if self.sell then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetHyperlink(self.sell.link or ("item:" .. self.sell.id))
				ns.SellTip(GameTooltip, self.sell)
				GameTooltip:Show()
				return
			end
			local c = self.craft
			if c then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetHyperlink(c.link or ("item:" .. c.out))
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine(L["%s: %s"]:format(c.prof, c.recipe or ""), 0.88, 0.66, 0.23)
				for _, r in ipairs(c.parts) do
					local name = GetItemInfo(r.id) or ("item:" .. r.id)
					GameTooltip:AddDoubleLine(("%d× %s"):format(r.qty, name), ("%s (%s)"):format(Money(r.unit * r.qty),
						r.src == "ah" and L["AH"] or L["merchant"]), 1, 1, 1, 1, 1, 1)
				end
				GameTooltip:AddDoubleLine(L["Reagents"], Money(c.cost), 0.7, 0.7, 0.7, 1, 1, 1)
				GameTooltip:AddDoubleLine(c.route == "ah" and L["Sells on the AH for (after cut)"] or L["A merchant pays"], Money(c.revenue), 0.7, 0.7, 0.7, 1, 1, 1)
				GameTooltip:AddDoubleLine(L["Profit"], Money(c.profit), 0.25, 1, 0.25, 0.25, 1, 0.25)
				GameTooltip:AddLine(L["Click: how many to craft, then buy the reagents. Right-click: ignore, or show ignored recipes."], 0.7, 0.7, 0.7, true)
				GameTooltip:Show()
				return
			end
			local d = self.deal
			if not d then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetHyperlink(d.link or ("item:" .. d.id))
			GameTooltip:AddLine(" ")
			if d.mode == "de" then
				GameTooltip:AddLine(L["Disenchanting brings about %s (estimate)"]:format(Money(d.vendor or 0)), 0.88, 0.66, 0.23)
				ns.AddDeBreakdown(GameTooltip, d)
				local n = ns.DeLearnedCount(d.link or d.id)
				GameTooltip:AddLine(n and L["Disenchant table blended with your own %d disenchants of this item."]:format(n)
					or L["Based on the general disenchant table (your own results count from 3 disenchants)."], 0.7, 0.7, 0.7, true)
				local left, held, own = ns.DeCapLeft(d.id)
				if left then
					GameTooltip:AddLine(L["At most 5 in the disenchant basket until you have disenchanted 10 of this item or its kind (%d so far). In the basket: %d, may still buy: %d."]
						:format(own, held, left), 1, 0.55, 0.4, true)
				end
			elseif d.mode == "flips" then
				ns.FlipLines(d, function(text, r, g, b) GameTooltip:AddLine(text, r, g, b, true) end)
			end
			if d.count and (d.mode or "vendor") ~= "vendor" then
				GameTooltip:AddLine(L["Below that: %d×, total profit %s"]:format(d.count, Money(d.profit or 0)), 0.25, 1, 0.25)
			elseif d.count then
				GameTooltip:AddLine(L["Below vendor price: %d×, total profit %s"]:format(d.count, Money(d.profit or 0)), 0.25, 1, 0.25)
			else
				GameTooltip:AddLine(L["Profit per unit %s, units not counted yet"]:format(Money(d.profit or 0)), 0.25, 1, 0.25)
			end
			GameTooltip:AddLine(L["Listed on the AH: %d"]:format(d.listed or 0), 0.7, 0.7, 0.7)
			GameTooltip:AddLine(L["Click: buy. Right-click: hide or add to the watchlist. Alt+click: bug report."], 0.7, 0.7, 0.7, true)
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", function(self)
			if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
		end)
		f.rows[i] = row
	end

	f.empty = body:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	f.empty:SetPoint("TOPLEFT", LIST_X + 20, -AHT.top - 14)
	f.empty:SetPoint("RIGHT", body, "RIGHT", -20, 0)
	f.empty:SetJustifyH("LEFT")
	f.empty:SetSpacing(3)

	f.action = FlatButton(body, 260, 24, "primary")
	f.action:SetPoint("BOTTOMRIGHT", -4, 6)
	f.action:SetScript("OnClick", function(self)
		-- crafting tab: choose the professions to show; else the next buying step
		if db.tab == "craft" then
			if ns.CraftProfMenu then ns.CraftProfMenu(self) end
			return
		end
		-- Sell tab: search the current low, or post the selected item (one post per click)
		if db.tab == "sell" then
			ns.SellAction()
			return
		end
		VendorFloor_BuyNext()
	end)

	f.share = FlatButton(body, 70, 24)
	f.share:SetPoint("RIGHT", f.action, "LEFT", -8, 0)
	f.share:SetText(L["Share"])
	f.share:SetScript("OnClick", function()
		if ns.ShowCopy and ns.ShareText then
			ns.ShowCopy(L["Share your results: Ctrl+C, then paste it anywhere"], ns.ShareText())
		end
	end)
	f.share:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(L["Share"])
		GameTooltip:AddLine(L["Today's and all-time profit as a short text to copy, e.g. for Discord. For a share image: Menu > Export for the website."], 1, 1, 1, true)
		GameTooltip:Show()
	end)
	f.share:SetScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)

	f.ledger = body:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	f.ledger:SetPoint("BOTTOMLEFT", 6, 30)
	f.ledger:SetPoint("RIGHT", f.share, "LEFT", -12, 0)
	f.ledger:SetJustifyH("LEFT")
	f.ledger:SetWordWrap(false)
	f.ledger:SetText(ns.LedgerLine and ns.LedgerLine() or "")
	-- the session and all-time results on hover
	local ledgerHit = CreateFrame("Frame", nil, body)
	ledgerHit:SetAllPoints(f.ledger)
	ledgerHit:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(L["Today"])
		GameTooltip:AddLine(L["What today's purchases bring over their price at the vendor, the moment you buy them."], 1, 1, 1, true)
		if ns.SessionLine then GameTooltip:AddLine(ns.SessionLine(), 1, 1, 1, true) end
		if ns.TotalLine then GameTooltip:AddLine(ns.TotalLine(), 1, 1, 1, true) end
		GameTooltip:Show()
	end)
	ledgerHit:SetScript("OnLeave", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)

	f.summary = body:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	f.summary:SetPoint("BOTTOMLEFT", 6, 48)
	f.summary:SetPoint("RIGHT", f.share, "LEFT", -12, 0)
	f.summary:SetJustifyH("LEFT")
	f.summary:SetWordWrap(false)

	-- price sharing: how many VendorFloor players of the faction share right now
	f.peers = body:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	f.peers:SetPoint("BOTTOMRIGHT", f.share, "BOTTOMLEFT", -12, 6) -- same row as the status line
	f.peers:SetJustifyH("RIGHT")
	f.peers:SetWordWrap(false)
	local peersHit = CreateFrame("Button", nil, body)
	peersHit:SetAllPoints(f.peers)
	peersHit:SetScript("OnEnter", function(self)
		local online, week = 0, 0
		if ns.PeerCounts then online, week = ns.PeerCounts() end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(L["Share prices in game"])
		if db.peerShare then
			GameTooltip:AddLine(L["VendorFloor players of your faction who sent prices or finds: %d in the last 35 minutes, %d in the last 7 days. A shared price counts from 3 players: the more share, the better it works."]:format(online, week), 1, 1, 1, true)
		else
			GameTooltip:AddLine(L["Off. Click to open the settings: Community prices > \"Share prices in game\"."], 1, 1, 1, true)
		end
		GameTooltip:Show()
	end)
	peersHit:SetScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
	peersHit:SetScript("OnClick", function() if ns.ToggleSettings then ns.ToggleSettings() end end)

	f.status = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.status:SetPoint("BOTTOMLEFT", 6, 12)
	f.status:SetPoint("RIGHT", f.peers, "LEFT", -12, 0)
	f.status:SetJustifyH("LEFT")
	f.status:SetWordWrap(false)
	f.status:SetText(ns.statusText)



	local elapsed, second = 0, 0
	f:SetScript("OnUpdate", function(_, dt)
		elapsed, second = elapsed + dt, second + dt
		if second >= 1 then
			second = 0
			ns.UpdateFullButton()
			if ns.UpdatePeers then ns.UpdatePeers() end
		end
		if elapsed >= 0.1 then
			elapsed = 0
			ns.Tick()
		elseif full.active and (full.phase == "reading" or full.phase == "loading" or full.phase == "finishing") then
			FullTick(GetTime())
		end
	end)

	ns.blizzardSkin = false
	ns.BuildSides(f) -- the Buy | Profit | Sell switch (Sides.lua)
	if not blizz then ns.LayoutModern(f) end
	if ns.BuildStats then ns.BuildStats(f) end -- the Sell side's statistics page (Stats.lua)
	if ns.BuildShop then ns.BuildShop(f) end   -- the Buy side (Search.lua)
	f:Hide()
	ns.ui = f
	ns.UpdateSideControls()
	if ns.UpdatePeers then ns.UpdatePeers() end
	f:HookScript("OnShow", function() if ns.ShowIntro then ns.ShowIntro() end end)
end

-- The price sharing line under the list, refreshed every second while the tab is open.
function ns.UpdatePeers()
	local f = ns.ui
	if not (f and f.peers) then return end
	local text
	if not db.peerShare then
		text = L["Price sharing off"]
	else
		local online = ns.PeerCounts and ns.PeerCounts() or 0
		text = online == 0 and L["Sharing prices: no one else online yet"]
			or online == 1 and L["Sharing prices: 1 player online"]
			or L["Sharing prices: %d players online"]:format(online)
	end
	if f.peers:GetText() ~= text then f.peers:SetText(text) end
end

-- A simple text window (statistics, your disenchants, your auctions).
local info
-- Item link for a text line; an item the client has not loaded yet is requested and the
-- open info window filled again once it arrives (else bare item IDs stayed in the list).
function ns.ItemLink(id)
	local link = select(2, GetItemInfo(id))
	if link then return link end
	ns.infoMissing = true
	if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
	return "item " .. tostring(id)
end

function ns.ShowInfo(titleText, lines, builder, attempt)
	if builder then
		ns.infoMissing = false
		lines = builder()
		if ns.infoMissing and (attempt or 0) < 5 then
			C_Timer.After(1, function()
				if info and info:IsShown() and info.title:GetText() == titleText then ns.ShowInfo(titleText, nil, builder, (attempt or 0) + 1) end
			end)
		end
	end
	if not info then
		info = CreateFrame("Frame", "VendorFloorInfoFrame", UIParent, "BackdropTemplate")
		info:SetSize(500, 400)
		info:SetPoint("CENTER")
		info:SetFrameStrata("DIALOG")
		if db.style == "blizzard" then info:SetBackdrop(AHT.dialog) else Flat(info, C.bg, C.gold) end
		info:SetMovable(true)
		info:EnableMouse(true)
		info:RegisterForDrag("LeftButton")
		info:SetScript("OnDragStart", info.StartMoving)
		info:SetScript("OnDragStop", info.StopMovingOrSizing)
		info.title = info:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
		info.title:SetPoint("TOPLEFT", 20, -18)
		local close = CreateFrame("Button", nil, info, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -6, -6)
		local sf = CreateFrame("ScrollFrame", nil, info, "UIPanelScrollFrameTemplate")
		sf:SetPoint("TOPLEFT", 20, -44)
		sf:SetPoint("BOTTOMRIGHT", -38, 18)
		local content = CreateFrame("Frame", nil, sf)
		content:SetSize(430, 10)
		sf:SetScrollChild(content)
		info.text = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		info.text:SetPoint("TOPLEFT")
		info.text:SetWidth(430)
		info.text:SetJustifyH("LEFT")
		info.text:SetSpacing(4)
		info.content = content
		tinsert(UISpecialFrames, "VendorFloorInfoFrame")
	end
	info.title:SetText(titleText)
	info.text:SetText(table.concat(lines, "\n"))
	info.content:SetHeight(info.text:GetStringHeight() + 10)
	info:Show()
end

function ns.StatsLines()
	local lines = {}
	if ns.TotalLine then lines[#lines + 1] = ns.TotalLine() end
	if ns.LedgerLine then lines[#lines + 1] = ns.LedgerLine() end
	if ns.SessionLine then lines[#lines + 1] = ns.SessionLine() end
	return lines
end

local function ShowWindow()
	BuildUI()
	if AHT.Embedded() then AHT.CreateTab() end
	PlaceWindow()
	if ns.sideStatus.buy == "" then ns.BuyStatus(L["Ready. \"Scan\" reads the auction house item list."]) end
	if ns.ui.embedded and AHT.tab then AHT.Lib():SetSelected(AHT.ID) else ns.ui:Show() end
	ns.Refresh()
end
ns.ShowWindow = ShowWindow

function ns.RefreshWindow()
	if ns.ui and ns.ui:IsShown() then ns.Refresh() end
end

-- Open the window on a tab (the crafting button in the profession window uses it).
function ns.OpenTab(mode)
	if ns.SideOf(mode) ~= ns.Side() then ns.SetSide(ns.SideOf(mode)) end
	db.tab, ns.offset = mode, 0
	ShowWindow()
end


-- Shared with the files loaded after this one.
ns.BuildUI = BuildUI
ns.ShowWindow = ShowWindow
