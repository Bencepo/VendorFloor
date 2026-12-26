-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Two small windows in Blizzard's look, opened from the menu: the watchlist (items you
-- want at or below a price of your own) and the ignore list (items hidden with a
-- right-click). Both replace chat commands.

local _, ns = ...
local ipairs, pairs, pcall, select, setmetatable, tonumber, tostring, type, wipe =
	ipairs, pairs, pcall, select, setmetatable, tonumber, tostring, type, wipe
local floor, max, min = math.floor, math.max, math.min
local tsort = table.sort

local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local GetItemInfo = ns.GetItemInfo
local C_Container, C_Item = C_Container, C_Item

local ROW_H, ROWS = 24, 10

local function Money(copper)
	return ns.Money and ns.Money(copper) or tostring(floor(copper or 0))
end

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99VendorFloor:|r " .. msg)
end

---------------------------------------------------------------------------
-- Name suggestions while typing: items VendorFloor has seen (auction prices and their history,
-- purchases, lists) and items in your bags. The game cannot search items by name and knows the
-- name of an item only once its data is loaded, so (#120):
-- - names of items not loaded yet come from db.itemNames (names kept from earlier sessions, in the
--   client's language), so they are found right after login;
-- - the rest are loaded in the background while an item field has the focus, a few per tick, and
--   each goes into the index (and db.itemNames) as its data arrives; an open list follows.
---------------------------------------------------------------------------

local index, byId, indexAt = {}, {}, 0
local MAX_SUGGEST, MIN_CHARS = 8, 3
local DEFAULT_BAGS = { 0, 1, 2, 3, 4 }
local LOAD_PER_TICK, LOAD_TICK = 20, 0.25 -- item data asked for at most 20 per quarter second
local building -- ids still to add while the index is built, a slice per frame
local missing, asked = {}, {} -- ids without a name yet (a queue) and the ones asked for
local focused, arrived = {}, nil -- item fields with the focus; refresh of open lists pending
local seenIds = {}
local innerScratch = {}

---@param a table
---@param b table
local function ByLower(a, b) return a.lower < b.lower end

-- Names kept from earlier sessions, for this client language only.
local function NameCache()
	local db = ns.db
	if not db then return nil end
	local loc = GetLocale and GetLocale() or "enUS"
	local c = db.itemNames
	if type(c) ~= "table" or c.locale ~= loc or type(c.names) ~= "table" then
		c = { locale = loc, names = {} }
		db.itemNames = c
	end
	return c.names
end

local function AddToIndex(id, name, link, icon)
	if byId[id] or type(name) ~= "string" or name == "" then return false end
	if not icon and C_Item and C_Item.GetItemIconByID then icon = C_Item.GetItemIconByID(id) end
	local it = { id = id, name = name, lower = name:lower(), link = link, icon = icon }
	index[#index + 1] = it
	byId[id] = it
	return true
end

local function AnyFocus()
	for box in pairs(focused) do
		if box:HasFocus() then return true end
		focused[box] = nil
	end
	return false
end

local loader
-- Asks for the data of the items still without a name, a few per tick, while an item field has
-- the focus; stops when none is focused or nothing is missing.
local function LoadMissing()
	if loader or not (C_Item and C_Item.RequestLoadItemDataByID and C_Timer and C_Timer.NewTicker) then return end
	loader = C_Timer.NewTicker(LOAD_TICK, function()
		if not missing[1] or not AnyFocus() then
			loader:Cancel()
			loader = nil
			return
		end
		for _ = 1, LOAD_PER_TICK do
			local id = table.remove(missing)
			if not id then break end
			if not byId[id] and not asked[id] then
				asked[id] = true
				C_Item.RequestLoadItemDataByID(id)
			end
		end
	end)
end

-- List windows (watchlist, ignore list, hidden on the Sell tab) whose rows wait for an item's data:
-- asked once per item, the shown windows filled again when it arrives.
local listWindows, wanted, refill = {}, {}, false

local function WantItem(id)
	if wanted[id] ~= nil or not (C_Item and C_Item.RequestLoadItemDataByID) then return end
	wanted[id] = true
	C_Item.RequestLoadItemDataByID(id)
end

local function FillWindows()
	refill = false
	for _, w in ipairs(listWindows) do
		if w:IsShown() then w:Fill() end
	end
end

-- An item's data arrived: into the index and the name cache; open lists refresh once.
local function Arrived(id, success)
	id = tonumber(id)
	if id and wanted[id] and success ~= false then
		wanted[id] = false
		if not refill and C_Timer and C_Timer.After then
			refill = true
			C_Timer.After(0.2, FillWindows)
		end
	end
	if not (id and asked[id]) then return end
	asked[id] = nil
	if success == false then return end
	local name, link, _, _, _, _, _, _, _, icon = GetItemInfo(id)
	if not AddToIndex(id, name, link, icon) then return end
	local cache = NameCache()
	if cache then cache[id] = name end
	if arrived or not (C_Timer and C_Timer.After) then return end
	arrived = true
	C_Timer.After(0.3, function()
		arrived = nil
		for box, list in pairs(focused) do
			if type(list) == "table" and box:HasFocus() then list:Update() end
		end
	end)
end

if CreateFrame then
	local events = CreateFrame("Frame")
	pcall(events.RegisterEvent, events, "ITEM_DATA_LOAD_RESULT")
	pcall(events.RegisterEvent, events, "GET_ITEM_INFO_RECEIVED")
	events:SetScript("OnEvent", function(_, _, id, success) Arrived(id, success) end)
end

-- Built once and kept for a few minutes, a slice per frame: thousands of auction prices
-- at once made the game stutter while typing.
local function BuildIndex(onDone)
	if building or (#index > 0 and GetTime() - indexAt < 300) then
		if not building then LoadMissing() end
		return
	end
	local db, ids = ns.db, {}
	wipe(seenIds)
	local function add(id) id = tonumber(id) if id and not seenIds[id] then seenIds[id] = true ids[#ids + 1] = id end end
	if db then
		-- by name: a list not made yet (nil) would end an ipairs over the lists at that point
		for _, key in ipairs({ "wishlist", "ignore", "bought", "debought", "deBasket" }) do
			local t = db[key]
			if type(t) == "table" then
				for id in pairs(t) do add(id) end
			end
		end
	end
	local slots = C_Container and C_Container.GetContainerNumSlots
	local getItemID = C_Container and C_Container.GetContainerItemID
	if slots and getItemID then
		for _, bag in ipairs(ns.BAGS or DEFAULT_BAGS) do
			for slot = 1, slots(bag) or 0 do add(getItemID(bag, slot)) end
		end
	end
	-- every item with a price: the scanned lows, the usual prices and the Market Flips history
	if db then
		for _, key in ipairs({ "lows", "prices", "marketHistory" }) do
			local t = db[key]
			if type(t) == "table" then
				for pk in pairs(t) do add((type(pk) == "string" and pk or tostring(pk)):match("(%d+):")) end
			end
		end
	end
	-- names of items no longer seen anywhere leave the cache
	local cache = NameCache()
	for id in pairs(cache or {}) do
		if not seenIds[id] then cache[id] = nil end
	end
	wipe(seenIds)
	wipe(index)
	wipe(byId)
	wipe(missing)
	building = { ids = ids, at = 1 }
	local ticker
	ticker = C_Timer.NewTicker(0, function()
		local b = building
		if not b then ticker:Cancel() return end
		for i = b.at, min(b.at + 199, #b.ids) do
			local id = b.ids[i]
			local name, link, _, _, _, _, _, _, _, icon = GetItemInfo(id)
			if name then
				AddToIndex(id, name, link, icon)
				if cache and cache[id] ~= name then cache[id] = name end
			elseif cache and cache[id] then
				AddToIndex(id, cache[id])
			else
				missing[#missing + 1] = id
			end
		end
		b.at = b.at + 200
		if b.at > #b.ids then
			ticker:Cancel()
			building, indexAt = nil, GetTime()
			LoadMissing()
			if onDone then onDone() end
		end
	end)
end

-- Item ID from a link, a number or a name: the client's own, else the index (any case).
local function ItemID(text)
	text = strtrim(text or "")
	if text == "" then return nil end
	local id = tonumber(text:match("item:(%d+)") or text)
	if id then return id end
	local _, link = GetItemInfo(text)
	id = link and tonumber(link:match("item:(%d+)"))
	if id then return id end
	local lower = text:lower()
	for _, it in ipairs(index) do
		if it.lower == lower then return it.id end
	end
	local cache = NameCache()
	for cid, name in pairs(cache or {}) do
		if type(name) == "string" and name:lower() == lower then return tonumber(cid) end
	end
	return nil
end

-- Matches for the typed text: names starting with it first, then names containing it.
local function Matches(text)
	text = strtrim(text or ""):lower()
	if #text < MIN_CHARS or text:find("|H") then return {} end
	local first = {}
	wipe(innerScratch)
	for _, it in ipairs(index) do
		local at = it.lower:find(text, 1, true)
		if at == 1 then first[#first + 1] = it elseif at then innerScratch[#innerScratch + 1] = it end
	end
	tsort(first, ByLower)
	if #first < MAX_SUGGEST then
		if innerScratch[1] then
			tsort(innerScratch, ByLower)
			for i = 1, min(#innerScratch, MAX_SUGGEST - #first) do
				first[#first + 1] = innerScratch[i]
			end
		end
	else
		for i = #first, MAX_SUGGEST + 1, -1 do first[i] = nil end
	end
	wipe(innerScratch)
	return first
end

local SUGGEST_BACKDROP = {
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true,
	tileSize = 16,
	edgeSize = 16,
	insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

-- Attaches a suggestion list to an item field. Up/Down choose, Tab or Enter take one, Esc closes.
-- o (round 13, the Buy side's search box): source(text) -> items { name, link, icon, sub } instead
-- of the item names, delay (seconds after the last key, default 0.2), noPreselect (nothing chosen
-- until Up/Down or the mouse: Enter then runs the box's own action), onTake(item) after a pick.
local function Suggest(box, o)
	o = o or {}
	local source, delay = o.source or Matches, o.delay or 0.2
	local list = CreateFrame("Frame", nil, box, "BackdropTemplate")
	-- in VendorFloor's style colours (round 13), the game's tooltip look with the Blizzard style
	local modern = ns.DialogModern and ns.DialogModern() and ns.C and ns.Flat
	if modern then
		ns.Flat(list, ns.C.panel, ns.C.line)
	else
		list:SetBackdrop(SUGGEST_BACKDROP)
		list:SetBackdropColor(0, 0, 0, 0.95)
	end
	list:SetPoint("TOPLEFT", box, "BOTTOMLEFT", -6, 0)
	list:SetWidth(260)
	list:SetFrameStrata("FULLSCREEN_DIALOG")
	list:Hide()
	list.rows, list.items, list.sel = {}, {}, o.noPreselect and 0 or 1
	for i = 1, MAX_SUGGEST do
		local b = CreateFrame("Button", nil, list)
		b:SetHeight(18)
		b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 18)
		b:SetPoint("RIGHT", list, "RIGHT", -6, 0)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(16, 16)
		b.icon:SetPoint("LEFT")
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.text:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
		b.text:SetPoint("RIGHT")
		b.text:SetJustifyH("LEFT")
		b.text:SetWordWrap(false)
		b.hl = b:CreateTexture(nil, "BACKGROUND")
		b.hl:SetAllPoints()
		if modern then
			local g = ns.C.goldDim
			b.hl:SetColorTexture(g[1], g[2], g[3], 1)
		else
			b.hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
			b.hl:SetBlendMode("ADD")
		end
		b.hl:Hide()
		b:SetScript("OnEnter", function() list:Select(i) end)
		b:SetScript("OnClick", function() list:Take(i) end)
		list.rows[i] = b
	end
	function list:Select(i)
		self.sel = i
		for j, b in ipairs(self.rows) do b.hl:SetShown(j == i) end
	end
	function list:Take(i)
		local it = self.items[i or self.sel]
		if not it then return false end
		box.picking = true
		box:SetText(o.source and it.name or it.link or it.name)
		box.picking = false
		self:Hide()
		if o.onTake then o.onTake(it) end
		return true
	end
	function list:Update()
		self.items = source(box:GetText())
		for i, b in ipairs(self.rows) do
			local it = self.items[i]
			if it then
				b.icon:SetTexture(it.icon or 134400)
				b.text:SetText(it.link or it.name)
				b:Show()
			else
				b:Hide()
			end
		end
		self:SetHeight(12 + #self.items * 18)
		self:SetShown(#self.items > 0 and box:HasFocus())
		self:Select(o.noPreselect and 0 or 1)
	end
	-- matches once typing pauses, not on every key
	box:HookScript("OnTextChanged", function(_, user)
		if not user or box.picking then return end
		list.pending = (list.pending or 0) + 1
		local n = list.pending
		C_Timer.After(delay, function() if n == list.pending and box:HasFocus() then list:Update() end end)
	end)
	box:HookScript("OnEscapePressed", function() list:Hide() end)
	box:HookScript("OnEditFocusGained", function()
		focused[box] = list
		BuildIndex(function() if box:HasFocus() then list:Update() end end)
	end)
	box:HookScript("OnEditFocusLost", function() C_Timer.After(0.2, function() if not box:HasFocus() then list:Hide() end end) end)
	box:HookScript("OnTabPressed", function() if list:IsShown() then list:Take() end end)
	box:HookScript("OnArrowPressed", function(_, key)
		if not list:IsShown() then return end
		if key == "UP" then list:Select(max(o.noPreselect and 0 or 1, list.sel - 1)) elseif key == "DOWN" then list:Select(min(#list.items, list.sel + 1)) end
	end)
	box:SetAltArrowKeyMode(false)
	box.suggest = list
	return list
end

-- Enter in an item field: takes the chosen suggestion first, else runs the action.
local function OnEnter(box, action)
	if box.suggest and box.suggest:IsShown() and box.suggest:Take() then return end
	action()
end

---------------------------------------------------------------------------
-- A list window: title, optional top area, rows with icon, text, detail and a remove button
---------------------------------------------------------------------------

local DIALOG_BACKDROP = {
	bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
	edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
	tile = true,
	tileSize = 32,
	edgeSize = 32,
	insets = { left = 11, right = 12, top = 12, bottom = 11 },
}

-- The extra windows (lists, item check, copy text, info, export, ignored recipes) in VendorFloor's
-- own look (round 13, Ben: "every extra window should match its parent addon"): with a VendorFloor
-- style a BencepoUI window with the compact header (logo and name), the style's colours (ns.C,
-- the same tables as the main window), the window look's opacity and background live through the
-- library's paint, the accent from the style; with the style "Auction house (Blizzard)" the game's
-- own frame, as the auction house window then has. w.dy: how much lower the content starts than
-- under the game's title bar, so one layout serves both.
local HEAD_H = 40
local function Modern()
	local db = ns.db
	return not (db and db.style == "blizzard")
end
ns.DialogModern = Modern

local function LibUI() return _G.LibStub and _G.LibStub("BencepoUI-1.0", true) end

-- The header title: "VendorFloor: " left out (the logo stands next to it), a smaller font until it
-- fits between the logo and the close button (texts are never cut).
local function TitleProxy(w, fs, width)
	local proxy = { raw = "" }
	function proxy:SetText(text)
		self.raw = text or ""
		local shown = tostring(self.raw):gsub("^VendorFloor:%s*", "")
		if shown ~= "" then shown = shown:sub(1, 1):upper() .. shown:sub(2) end
		fs:SetText(shown)
		local font, _, flags = fs:GetFont()
		local size = 15
		local room = width - 2 * (HEAD_H - 14 + 8) - 2 * 40
		if font then
			fs:SetFont(font, size, flags)
			while (fs:GetStringWidth() or 0) > room and size > 10 do
				size = size - 1
				fs:SetFont(font, size, flags)
			end
		end
	end
	function proxy:GetText() return self.raw end
	w.headTitleProxy = proxy
	return proxy
end

local function DialogWindow(name, width, height)
	local UI, C = LibUI(), ns.C
	local w
	if Modern() and UI and type(UI.CreateWindow) == "function" and C then
		local dy = HEAD_H + 6 - 30
		w = UI:CreateWindow({ name = name, addon = "VendorFloor", title = "VendorFloor", compact = HEAD_H,
			width = width, height = height + dy, theme = C, accent = C.gold })
		w.modern, w.dy = true, dy
		w.title = w.headTitle and TitleProxy(w, w.headTitle, width) or w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		w:SetScript("OnDragStop", w.StopMovingOrSizing)
		return w
	end
	local ok
	ok, w = pcall(CreateFrame, "Frame", name, UIParent, "BasicFrameTemplateWithInset")
	if not ok or not w then
		w = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
		w:SetBackdrop(DIALOG_BACKDROP)
		local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -4, -4)
	end
	w.dy = 0
	w:SetSize(width, height)
	w:SetFrameStrata("DIALOG")
	w:SetClampedToScreen(true)
	w:SetMovable(true)
	w:EnableMouse(true)
	w:RegisterForDrag("LeftButton")
	w:SetScript("OnDragStart", w.StartMoving)
	w:SetScript("OnDragStop", w.StopMovingOrSizing)
	local titleText = type(w.TitleText) == "table" and w.TitleText or nil
	w.title = titleText or w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	if not titleText then w.title:SetPoint("TOP", 0, -16) end
	tinsert(UISpecialFrames, name) -- Escape closes it
	return w
end

-- A button of an extra window: VendorFloor's flat button in its styles, the game's in the Blizzard one.
local function DialogButton(parent, width, height)
	if Modern() and ns.FlatButton then return ns.FlatButton(parent, width, height) end
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(width, height)
	return b
end

-- An input field in the style's colours (the game's frame in the Blizzard style).
local function StyleBox(box)
	local C = ns.C
	if not (Modern() and C and ns.Flat) then return box end
	for _, part in ipairs({ box.Left, box.Middle, box.Right }) do if type(part) == "table" and part.Hide then part:Hide() end end
	ns.Flat(box, C.well, C.line)
	box:SetTextInsets(6, 6, 0, 0)
	box:HookScript("OnEditFocusGained", function(self) ns.Flat(self, C.well, C.gold) end)
	box:HookScript("OnEditFocusLost", function(self) ns.Flat(self, C.well, C.line) end)
	return box
end

-- A button as wide as its text needs (translations are often longer), at least minWidth.
local function FitButton(button, minWidth)
	local fs = button.GetFontString and button:GetFontString()
	local textWidth = fs and fs.GetStringWidth and fs:GetStringWidth()
	if type(textWidth) ~= "number" then textWidth = 0 end
	button:SetWidth(max(minWidth, floor(textWidth + 20)))
	return button:GetWidth()
end

local function ListWindow(name, title, topHeight)
	local w = DialogWindow(name, 420, 70 + topHeight + ROWS * ROW_H)
	w:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
	w:SetToplevel(true)
	w.title:SetText(title)

	w.offset, w.rows, w.items = 0, {}, {}
	local top = -30 - w.dy - topHeight
	for i = 1, ROWS do
		local row = CreateFrame("Frame", nil, w)
		row:SetHeight(ROW_H)
		row:SetPoint("TOPLEFT", 14, top - (i - 1) * ROW_H)
		row:SetPoint("RIGHT", w, "RIGHT", -14, 0)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(ROW_H - 4, ROW_H - 4)
		row.icon:SetPoint("LEFT", 2, 0)
		row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		row.remove = DialogButton(row, 70, 20)
		row.remove:SetPoint("RIGHT", 0, 0)
		row.remove:SetText(L["Remove"])
		FitButton(row.remove, 70)
		row.remove:SetScript("OnClick", function()
			if row.removeFn then
				row.removeFn()
			elseif row.id and w.RemoveItem then
				w:RemoveItem(row.id)
			else
				return
			end
			w:Fill()
			if ns.RefreshWindow then ns.RefreshWindow() end
		end)
		row.detail = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.detail:SetPoint("RIGHT", row.remove, "LEFT", -8, 0)
		row.detail:SetJustifyH("RIGHT")
		row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
		row.text:SetPoint("RIGHT", row.detail, "LEFT", -6, 0)
		row.text:SetJustifyH("LEFT")
		row.text:SetWordWrap(false)
		row:EnableMouse(true)
		row:SetScript("OnEnter", function(self)
			if not self.id then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetHyperlink("item:" .. self.id)
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", function(self)
			if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
		end)
		ns.TipGone(row)
		w.rows[i] = row
	end
	w.empty = w:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	w.empty:SetPoint("TOPLEFT", 20, top - 8)
	w.empty:SetPoint("RIGHT", w, "RIGHT", -20, 0)
	w.empty:SetJustifyH("LEFT")
	w.count = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	w.count:SetPoint("BOTTOMLEFT", 16, 14)
	w:EnableMouseWheel(true)
	w:SetScript("OnMouseWheel", function(self, delta)
		self.offset = self.offset - delta * 3
		self:Render()
	end)

	function w:Render()
		local items = self.items or {}
		self.offset = max(0, min(self.offset, max(#items - ROWS, 0)))
		for i, row in ipairs(self.rows) do
			local it = items[i + self.offset]
			row.id = it and it.id
			row.removeFn = it and it.remove or nil
			if it then
				-- an entry without item (an ignored recipe whose product is unknown) shows its own text and icon
				local link, icon, text
				if it.id then
					_, link, _, _, _, _, _, _, _, icon = GetItemInfo(it.id)
					icon = icon or it.icon or (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(it.id))
				end
				text = link or it.text
				if it.id and not link then
					WantItem(it.id)
					local cache = not text and NameCache()
					text = text or cache and cache[it.id] or (wanted[it.id] and L["Loading…"])
				end
				row.icon:SetTexture(icon or it.icon or 134400)
				row.text:SetText(text or ("item:" .. tostring(it.id)))
				row.detail:SetText(it.detail or "")
				row:Show()
			else
				row:Hide()
			end
		end
		self.empty:SetShown(#items == 0)
		self.count:SetText(#items > ROWS and L["%d–%d of %d"]:format(self.offset + 1, min(self.offset + ROWS, #items), #items)
			or "")
		ns.Rehover(self.rows)
	end

	-- items: { id, text, detail, icon, remove = function }; id nil: no item tooltip
	function w:Fill()
		self.items = self:Items()
		self:Render()
	end
	listWindows[#listWindows + 1] = w
	w:HookScript("OnShow", function(self) self:Fill() end)
	w:Hide()
	return w
end

local function ByName(list)
	for i = 1, #list do
		local it = list[i]
		it.lower = (it.text or ""):lower()
	end
	tsort(list, ByLower)
	return list
end

local function InputBox(parent, width, label)
	local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	box:SetSize(width, 22)
	box:SetAutoFocus(false)
	box:SetFontObject("GameFontHighlight")
	local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	fs:SetPoint("BOTTOMLEFT", box, "TOPLEFT", -4, 2)
	-- a long label (translations) is cut off instead of running into the next field
	fs:SetWidth(width + 4)
	fs:SetJustifyH("LEFT")
	fs:SetWordWrap(false)
	fs:SetText(label)
	box:SetScript("OnEscapePressed", box.ClearFocus)
	return StyleBox(box)
end

---------------------------------------------------------------------------
-- Ignore list
---------------------------------------------------------------------------

local ignoreWin

function ns.ToggleIgnoreList()
	if not ignoreWin then
		ignoreWin = ListWindow("VendorFloorIgnoreFrame", L["VendorFloor: ignore list"], 58)
		ignoreWin.empty:SetText(L["No hidden items. Right-click a find in the list to hide that item."])
		function ignoreWin:RemoveItem(id)
			local db = ns.db
			if db and db.ignore then db.ignore[id] = nil end
		end
		function ignoreWin:Items()
			local db, list = ns.db, {}
			if db and db.ignore then
				for id, name in pairs(db.ignore) do
					list[#list + 1] = { id = id, text = type(name) == "string" and name or GetItemInfo(id) }
				end
			end
			return ByName(list)
		end
		local box = InputBox(ignoreWin, 260, L["Item (shift-click, name or ID)"])
		box:SetPoint("TOPLEFT", 22, -54 - ignoreWin.dy)
		Suggest(box)
		local hide = DialogButton(ignoreWin, 90, 22)
		hide:SetPoint("LEFT", box, "RIGHT", 8, 0)
		hide:SetText(L["Hide"])
		FitButton(hide, 90)
		local function Hide()
			local db, id = ns.db, ItemID(box:GetText())
			if not db then return end
			if not id then
				Print(L["Item not recognised. Shift-click it into the field, or type its exact name or ID."])
				return
			end
			db.ignore = db.ignore or {}
			db.ignore[id] = GetItemInfo(id) or true
			-- its finds leave the list now, as with "Ignore" on a row
			if ns.DropFinds then ns.DropFinds(id) end
			box:SetText("")
			box:ClearFocus()
			ignoreWin:Fill()
			if ns.RefreshWindow then ns.RefreshWindow() end
		end
		hide:SetScript("OnClick", Hide)
		box:SetScript("OnEnterPressed", function() OnEnter(box, Hide) end)
		ignoreWin.box = box
		local clear = DialogButton(ignoreWin, 120, 22)
		clear:SetPoint("BOTTOMRIGHT", -14, 10)
		clear:SetText(L["Show all again"])
		clear:SetScript("OnClick", function()
			local db = ns.db
			if db then db.ignore = {} end
			ignoreWin:Fill()
			if ns.RefreshWindow then ns.RefreshWindow() end
		end)
	end
	ignoreWin:SetShown(not ignoreWin:IsShown())
end

-- Hidden on the Sell tab (Ben, Dec 2026): items you never want to post, hidden by right-click on
-- the Sell tab. Kept apart from the ignore list, which is about finds.
local sellHiddenWin
function ns.ToggleSellHidden()
	if not sellHiddenWin then
		sellHiddenWin = ListWindow("VendorFloorSellHiddenFrame", L["VendorFloor: hidden on the Sell tab"], 30)
		sellHiddenWin.empty:SetText(L["Nothing hidden. Right-click an item on the Sell tab to hide it there."])
		function sellHiddenWin:RemoveItem(id)
			local db = ns.db
			if db and db.sellHidden then db.sellHidden[id] = nil end
			if ns.SellScan then ns.SellScan() end
			if ns.RefreshWindow then ns.RefreshWindow() end
		end
		function sellHiddenWin:Items()
			local db, list = ns.db, {}
			if db and db.sellHidden then
				for id, name in pairs(db.sellHidden) do
					list[#list + 1] = { id = id, text = type(name) == "string" and name or GetItemInfo(id) }
				end
			end
			return ByName(list)
		end
		local clear = DialogButton(sellHiddenWin, 120, 22)
		clear:SetPoint("BOTTOMRIGHT", -14, 10)
		clear:SetText(L["Show all again"])
		FitButton(clear, 120)
		clear:SetScript("OnClick", function()
			local db = ns.db
			if db then db.sellHidden = {} end
			sellHiddenWin:Fill()
			if ns.SellScan then ns.SellScan() end
			if ns.RefreshWindow then ns.RefreshWindow() end
		end)
	end
	if not sellHiddenWin:IsShown() then sellHiddenWin:Fill() end
	sellHiddenWin:SetShown(not sellHiddenWin:IsShown())
end

---------------------------------------------------------------------------
-- Watchlist: itemID -> { max = copper per unit, qty = units still wanted (0: any), name }
---------------------------------------------------------------------------

local wishWin
local flipWin -- the item check of the Market Flips tab (below)

local function WishDetail(want)
	local text = L["up to %s"]:format(Money(want.max))
	if (want.qty or 0) > 0 then text = text .. "; " .. L["%d× wanted"]:format(want.qty) end
	return text
end

-- After a watchlist purchase: count down the units still wanted; done when none are left.
function ns.WishBought(itemID, qty, mode)
	local db = ns.db
	if mode ~= "wish" or not (db and db.wishlist and db.wishlist[itemID]) then return end
	local want = db.wishlist[itemID]
	if (want.qty or 0) <= 0 then return end
	want.qty = want.qty - (qty or 1)
	if want.qty <= 0 then
		db.wishlist[itemID] = nil
		if ns.DropFinds then ns.DropFinds(itemID, "wish") end
		Print(L["Watchlist: %s complete, removed from the list."]:format(select(2, GetItemInfo(itemID)) or want.name or itemID))
	end
	if wishWin and wishWin:IsShown() then wishWin:Fill() end
end

-- Shift-click on an item puts its link into the focused item field.
local itemBox
local function InsertLink(link)
	if not link then return end
	-- item fields of the Buy side's tabs (Shopping.lua, History.lua)
	for box in pairs(ns.linkBoxes or {}) do
		if box:HasFocus() then
			box:SetText(link)
			return true
		end
	end
	if itemBox and itemBox:HasFocus() then
		itemBox:SetText(link)
		return true
	end
	local ib = ignoreWin and ignoreWin.box
	if ib and ib:HasFocus() then
		ib:SetText(link)
		return true
	end
	local cb = flipWin and flipWin.box
	if cb and cb:HasFocus() then
		cb:SetText(link)
		return true
	end
end
if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", InsertLink) end
if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", InsertLink) end

function ns.ToggleWishlist()
	if not wishWin then
		wishWin = ListWindow("VendorFloorWishlistFrame", L["VendorFloor: watchlist"], 58)
		wishWin.empty:SetText(L["Nothing watched yet. Shift-click an item into the field above, set your price limit and click \"Add\"."])
		function wishWin:RemoveItem(id)
			local db = ns.db
			if db and db.wishlist then db.wishlist[id] = nil end
			if ns.DropFinds then ns.DropFinds(id, "wish") end
		end
		function wishWin:Items()
			local db, list = ns.db, {}
			if db and db.wishlist then
				for id, want in pairs(db.wishlist) do
					list[#list + 1] = { id = id, text = want.name or GetItemInfo(id), detail = WishDetail(want) }
				end
			end
			return ByName(list)
		end
		itemBox = InputBox(wishWin, 170, L["Item (shift-click, name or ID)"])
		itemBox:SetPoint("TOPLEFT", 22, -54 - wishWin.dy)
		Suggest(itemBox)
		local priceBox = InputBox(wishWin, 90, L["Max. price/unit"])
		wishWin.priceBox = priceBox
		priceBox:SetPoint("LEFT", itemBox, "RIGHT", 12, 0)
		local qtyBox = InputBox(wishWin, 40, L["Units"])
		qtyBox:SetPoint("LEFT", priceBox, "RIGHT", 12, 0)
		qtyBox:SetNumeric(true)
		local add = DialogButton(wishWin, 64, 22)
		add:SetPoint("LEFT", qtyBox, "RIGHT", 8, 0)
		add:SetText(L["Add"])
		-- a longer button text (translations) widens the window instead of running over its edge
		local addWidth = FitButton(add, 64)
		if type(addWidth) == "number" then wishWin:SetWidth(max(420, 356 + addWidth)) end
		add:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(L["Add to watchlist"])
			GameTooltip:AddLine(L["Price per unit, e.g. 50%s or 1%s 20%s. Units: how many you want in total, empty for any number."]:format(ns.SILVER or "s", ns.GOLD or "g", ns.SILVER or "s"), 1, 1, 1, true)
			GameTooltip:Show()
		end)
		add:SetScript("OnLeave", function(self)
			if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
		end)
		ns.TipGone(add)
		local function Add()
			local db = ns.db
			if not db then return end
			local id = ItemID(itemBox:GetText())
			local price = ns.ParseMoney and ns.ParseMoney(priceBox:GetText())
			if not id then
				Print(L["Item not recognised. Shift-click it into the field, or type its exact name or ID."])
				return
			end
			if not price or price < 1 then
				Print(L["Amount not recognised. Examples: 50%s, 5%s, 1%s 20%s"]:format(ns.COPPER or "c", ns.SILVER or "s", ns.GOLD or "g", ns.SILVER or "s"))
				return
			end
			db.wishlist = db.wishlist or {}
			db.wishlist[id] = { max = price, qty = tonumber(qtyBox:GetText()) or 0, name = GetItemInfo(id) }
			-- finds under an earlier limit go; the next round finds the item under this one
			if ns.DropFinds then ns.DropFinds(id, "wish") end
			itemBox:SetText("")
			priceBox:SetText("")
			qtyBox:SetText("")
			itemBox:ClearFocus()
			priceBox:ClearFocus()
			qtyBox:ClearFocus()
			wishWin:Fill()
			if ns.RefreshWindow then ns.RefreshWindow() end
		end
		add:SetScript("OnClick", Add)
		itemBox:SetScript("OnEnterPressed", function() OnEnter(itemBox, Add) end)
		priceBox:SetScript("OnEnterPressed", Add)
		qtyBox:SetScript("OnEnterPressed", Add)
	end
	wishWin:SetShown(not wishWin:IsShown())
end

-- From a find's right-click menu: the watchlist with the item and its price filled in.
function ns.WishPrefill(itemID, price)
	if not itemID then return end
	if not wishWin then ns.ToggleWishlist() end
	wishWin:Show()
	local _, link = GetItemInfo(itemID)
	itemBox:SetText(link or tostring(itemID))
	wishWin.priceBox:SetText(price and ns.PlainMoney and ns.PlainMoney(price) or "")
	wishWin.priceBox:SetFocus()
end

---------------------------------------------------------------------------
-- Market Flips item check (#95): one item against its market value, with the breakdown
---------------------------------------------------------------------------

-- The result lines ({ text, r, g, b }) as one text with colour codes.
local function ColourLines(lines)
	local out = {}
	for i, line in ipairs(lines) do
		out[i] = ("|cff%02x%02x%02x%s|r"):format(floor(line[2] * 255 + 0.5), floor(line[3] * 255 + 0.5), floor(line[4] * 255 + 0.5), line[1])
	end
	return table.concat(out, "\n\n")
end
ns.ColourLines = ColourLines

local function ShowFlipResult(d, text)
	if not flipWin then return end
	local _, link, _, _, _, _, _, _, _, icon = GetItemInfo(d and d.id or 0)
	flipWin.item:SetText(link or (d and d.name) or "")
	flipWin.icon:SetTexture(icon or (d and d.icon) or nil)
	flipWin.icon:SetShown(d ~= nil)
	flipWin.result:SetText(text)
end

-- From Buy.lua: the result of a search sent by the check.
function ns.OnFlipSearch(d, lines)
	if flipWin and flipWin:IsShown() and flipWin.id == d.id then ShowFlipResult(d, ColourLines(lines)) end
end

function ns.ToggleFlipSearch()
	if not flipWin then
		flipWin = DialogWindow("VendorFloorFlipCheckFrame", 440, 320)
		flipWin:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
		flipWin:SetToplevel(true)
		flipWin.title:SetText(L["VendorFloor: check an item for a flip"])
		local box = InputBox(flipWin, 260, L["Item (shift-click, name or ID)"])
		box:SetPoint("TOPLEFT", 22, -54 - flipWin.dy)
		Suggest(box)
		flipWin.box = box
		local check = DialogButton(flipWin, 90, 22)
		check:SetPoint("LEFT", box, "RIGHT", 8, 0)
		check:SetText(L["Check"])
		FitButton(check, 90)
		flipWin.icon = flipWin:CreateTexture(nil, "ARTWORK")
		flipWin.icon:SetSize(20, 20)
		flipWin.icon:SetPoint("TOPLEFT", 18, -88 - flipWin.dy)
		flipWin.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		flipWin.icon:Hide()
		flipWin.item = flipWin:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		flipWin.item:SetPoint("LEFT", flipWin.icon, "RIGHT", 6, 0)
		flipWin.item:SetPoint("RIGHT", flipWin, "RIGHT", -18, 0)
		flipWin.item:SetJustifyH("LEFT")
		flipWin.item:SetWordWrap(false)
		flipWin.result = flipWin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		flipWin.result:SetPoint("TOPLEFT", 18, -116 - flipWin.dy)
		flipWin.result:SetPoint("BOTTOMRIGHT", -18, 14)
		flipWin.result:SetJustifyH("LEFT")
		flipWin.result:SetJustifyV("TOP")
		local function Check()
			local id = ItemID(box:GetText())
			flipWin.id = id
			box:ClearFocus()
			local started, lines, message = ns.SearchFlip(id)
			local d = id and { id = id }
			if started then
				ShowFlipResult(d, L["Checking the auction house …"])
			elseif lines then
				ShowFlipResult(d, ColourLines(lines))
			else
				ShowFlipResult(nil, message or "")
			end
		end
		check:SetScript("OnClick", Check)
		box:SetScript("OnEnterPressed", function() OnEnter(box, Check) end)
		ShowFlipResult(nil, L["Type an item name, shift-click an item or enter its ID, then click Check. VendorFloor searches its auctions and shows whether it is a flip and which rule keeps or drops it. A flip is listed on the Market Flips tab."])
	end
	flipWin:SetShown(not flipWin:IsShown())
	if flipWin:IsShown() then flipWin.box:SetFocus() end
end

---------------------------------------------------------------------------
-- A text to copy (Ctrl+C), e.g. the purchase log for a bug report
---------------------------------------------------------------------------

local copyWin
function ns.ShowCopy(title, text, hintText)
	if not copyWin then
		local w = DialogWindow("VendorFloorCopyFrame", 560, 400)
		w:SetPoint("CENTER")
		local hint = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		hint:SetPoint("BOTTOMLEFT", 16, 12)
		w.hint = hint
		local sf = CreateFrame("ScrollFrame", nil, w, "UIPanelScrollFrameTemplate")
		sf:SetPoint("TOPLEFT", 16, -32 - w.dy)
		sf:SetPoint("BOTTOMRIGHT", -34, 30)
		local box = CreateFrame("EditBox", nil, sf)
		box:SetMultiLine(true)
		box:SetFontObject("GameFontHighlightSmall")
		box:SetWidth(500)
		box:SetAutoFocus(false)
		box:SetScript("OnEscapePressed", function() w:Hide() end)
		-- read-only: typing puts the text back
		box:SetScript("OnTextChanged", function(b, user) if user then b:SetText(w.text or "") b:HighlightText() end end)
		sf:SetScrollChild(box)
		w.box = box
		copyWin = w
	end
	copyWin.title:SetText(title)
	copyWin.hint:SetText(hintText or L["Ctrl+C copies the text. Paste it into your bug report."])
	copyWin.text = text ~= "" and text or L["Nothing logged yet. Buy something first."]
	copyWin.box:SetText(copyWin.text)
	copyWin:Show()
	copyWin.box:SetFocus()
	copyWin.box:HighlightText()
end

-- The list window and its button helper, for the cheapest bag items (Cheapest.lua, #100).
ns.ListWindow = ListWindow
-- The extra windows in VendorFloor's look (round 13): Window.lua's info, Export.lua, CraftPlan.lua.
ns.DialogWindow, ns.DialogButton, ns.StyleBox = DialogWindow, DialogButton, StyleBox
ns.FitButton = FitButton

-- For the Buy side's search box (SearchHistory.lua): the item name matches and the index behind them.
ns.ItemMatches, ns.ItemIndexBuild = Matches, BuildIndex
ns.SuggestBox = Suggest -- an item field of another file (GroupsMat.lua)
-- For the Buy side's tabs: item from a typed text, the suggestion list, Enter in an item field.
ns.ItemFromText = ItemID
ns.ItemSuggest = Suggest
ns.ItemFieldEnter = OnEnter

-- For the automated tests; unused in the game.
ns.listsTest = { BuildIndex = BuildIndex, ItemID = ItemID, Matches = Matches, Arrived = Arrived,
	Focus = function(box, list) focused[box] = list or true end, missing = missing, index = index }
