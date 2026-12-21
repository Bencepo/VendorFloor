-- VendorFloor: Window: building the frame (BuildUI), text windows, opening the window.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local GetItemInfo = ns.GetItemInfo
local floor, min, max = math.floor, math.min, math.max
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)
-- from Core.lua
local L, Money, ParseMoney, PlainMoney, ROW_HEIGHT, SetStatus = ns.L, ns.Money, ns.ParseMoney, ns.PlainMoney, ns.ROW_HEIGHT, ns.SetStatus
local TABS, buy, craft, full, queue, scan = ns.TABS, ns.buy, ns.craft, ns.full, ns.queue, ns.scan
-- from Finds.lua
local Ignore, SetMinProfit = ns.Ignore, ns.SetMinProfit
-- from Buy.lua
local CancelQuote, Select = ns.CancelQuote, ns.Select
-- from FullScan.lua
local FullTick, StopCraftScan = ns.FullTick, ns.StopCraftScan
-- from UI.lua
local AHT, C, Flat, FlatButton, FlatToggle, PlaceWindow = ns.AHT, ns.C, ns.Flat, ns.FlatButton, ns.FlatToggle, ns.PlaceWindow
local StopAll = ns.StopAll

local function BuildUI()
	if ns.ui then return end
	-- style "blizzard": the main window looks like the auction house's own (red buttons, insets);
	-- every other style draws it flat in its colours (UI.lua ns.STYLES)
	local blizz = db.style == "blizzard"
	ns.blizzardSkin = blizz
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
		local point, _, relPoint, x, y = self:GetPoint(1)
		db.point = { point, relPoint, x, y }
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
		local ok, inset = false, nil
		if blizz then ok, inset = pcall(CreateFrame, "Frame", nil, body, "InsetFrameTemplate") end
		if not ok or not inset then
			inset = CreateFrame("Frame", nil, body, "BackdropTemplate")
			if blizz then Flat(inset, { 0, 0, 0, 0.35 }, { 0.3, 0.3, 0.3, 0.8 }) else Flat(inset, C.well, C.line) end
		end
		inset:SetFrameLevel(body:GetFrameLevel())
		return inset
	end
	local catInset = Inset()
	catInset:SetPoint("TOPLEFT", 0, -46)
	catInset:SetPoint("BOTTOMRIGHT", body, "BOTTOMLEFT", LEFT_W, AHT.bottom - 4)
	local listInset = Inset()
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
		box:SetPoint("TOPLEFT", 16, y)
		box:SetAutoFocus(false)
		box:SetMaxLetters(16)
		box:SetText(PlainMoney(get()))
		if not blizz then -- a flat field in the style's colours instead of Blizzard's frame
			for _, part in ipairs({ box.Left, box.Middle, box.Right }) do if part then part:Hide() end end
			Flat(box, C.well, C.line)
			box:SetTextInsets(6, 6, 0, 0)
			box:SetPoint("TOPLEFT", 10, y)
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
	local labels = { vendor = L["Vendor"], de = L["Disenchant"], flips = L["Market Flips"], craft = L["Crafting"], wish = L["Watchlist"] }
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
	for _, mode in ipairs(TABS) do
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

	-- scroll bar of the result list, like Blizzard's
	local okSb, sb = false, nil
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

	-- menu: everything that used to need a chat command
	local menuBtn = FlatButton(body, 80, 22)
	menuBtn:SetPoint("TOPRIGHT", -4, -12)
	menuBtn:SetText(L["Menu"])
	f.menuBtn = menuBtn
	local menu = CreateFrame("Frame", nil, f, "BackdropTemplate")
	if blizz then
		menu:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
		menu:SetBackdropColor(0, 0, 0, 0.92)
	else
		Flat(menu, C.bg, C.gold)
	end
	menu:SetFrameStrata("DIALOG")
	menu:SetFixedFrameStrata(true) -- keep DIALOG when the panel moves into the auction house window
	menu:SetFrameLevel(50)
	menu:SetPoint("TOPRIGHT", menuBtn, "BOTTOMRIGHT", 0, -2)
	menu:Hide()
	local entries = {
		{ L["Statistics"], function() ns.ShowInfo(L["Statistics"], ns.StatsLines()) end },
		{ L["Your disenchants"], function() ns.ShowInfo(L["Your disenchants"], nil, ns.DeLines) end },
		{ L["Your auctions"], function() ns.ShowInfo(L["Your auctions"], nil, function() return ns.SalesLines and ns.SalesLines() or {} end) end },
		{ L["Export for the website"], function() ns.ShowExport() end },
		{ L["Disenchant basket"], function() if ns.ToggleBasket then ns.ToggleBasket() end end },
		{ L["Watchlist"], function() if ns.ToggleWishlist then ns.ToggleWishlist() end end },
		{ L["Ignore list"], function() if ns.ToggleIgnoreList then ns.ToggleIgnoreList() end end },
		{ L["Purchase log"], function() if ns.ShowCopy then ns.ShowCopy(L["VendorFloor: purchase log"], ns.Diagnose(buy.deal)) end end },
		{ L["How it works"], function() if ns.ShowIntro then ns.ShowIntro(true) end end },
		{ L["Settings"], function() ns.ToggleSettings() end },
	}
	for i, e in ipairs(entries) do
		local b = FlatButton(menu, 190, 24)
		b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 28)
		b:SetText(e[1])
		b:SetScript("OnClick", function()
			menu:Hide()
			e[2]()
		end)
	end
	menu:SetSize(202, 12 + #entries * 28 - 4)
	menuBtn:SetScript("OnClick", function(self)
		-- Blizzard's own context menu where the client has it, else a small list of buttons
		if MenuUtil and MenuUtil.CreateContextMenu then
			MenuUtil.CreateContextMenu(self, function(_, root)
				for _, e in ipairs(entries) do root:CreateButton(e[1], function() e[2]() end) end
			end)
		else
			menu:SetShown(not menu:IsShown())
		end
	end)
	f:HookScript("OnHide", function() menu:Hide() end)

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
				GameTooltip:AddLine(L["After the 5% auction house cut, materials at their cheapest listings (refreshed before each disenchant scan)."], 0.7, 0.7, 0.7, true)
				local n = ns.DeLearnedCount(d.link or d.id)
				GameTooltip:AddLine(n and L["Disenchant table blended with your own %d disenchants of this item."]:format(n)
					or L["Based on the general disenchant table (your own results count from 3 disenchants)."], 0.7, 0.7, 0.7, true)
			elseif d.mode == "flips" then
				local r = ns.Flip(d.pk or d.key, d.price)
				if r and r.ready then
					GameTooltip:AddLine(L["Market value %s, %d%% below it. Sells for about %s after the 5%% cut."]:format(
						Money(r.marketValue), floor(r.discountPct + 0.5), Money(r.netValue)), 0.88, 0.66, 0.23, true)
					if r.source == "Auctionator" then
						GameTooltip:AddLine(L["Market value from Auctionator (its lowest price of the last scan): VendorFloor has no price history of this item yet."], 0.7, 0.7, 0.7, true)
					elseif r.source == "AuctionatorHistory" then
						GameTooltip:AddLine(L["Market value from Auctionator's price history: median of its daily lows, %d days (confidence: %s)."]:format(r.days,
							L[r.confidence or "Low"]), 0.7, 0.7, 0.7, true)
					else
						GameTooltip:AddLine(L["Price history: %d days, %d readings (confidence: %s)."]:format(r.days, r.scans,
							L[r.confidence or "Low"]), 0.7, 0.7, 0.7, true)
					end
				end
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
	f:Hide()
	ns.ui = f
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
	if ns.statusText == "" then SetStatus(L["Ready. \"Scan\" reads the auction house item list."]) end
	if ns.ui.embedded and AHT.tab then AHT.Lib():SetSelected(AHT.ID) else ns.ui:Show() end
	ns.Refresh()
end
ns.ShowWindow = ShowWindow

function ns.RefreshWindow()
	if ns.ui and ns.ui:IsShown() then ns.Refresh() end
end

-- Open the window on a tab (the crafting button in the profession window uses it).
function ns.OpenTab(mode)
	db.tab, ns.offset = mode, 0
	ShowWindow()
end


-- Shared with the files loaded after this one.
ns.BuildUI = BuildUI
ns.ShowWindow = ShowWindow
