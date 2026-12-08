-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- /vfloor export: the ledger as JSON in a window, ready to copy (Ctrl+C) and paste
-- into the web page bencepo.github.io/vendorfloor. The export itself is not sent anywhere.

local _, ns = ...
local getmetatable, ipairs, next, pairs, pcall, select, setmetatable, tonumber, tostring, type =
	getmetatable, ipairs, next, pairs, pcall, select, setmetatable, tonumber, tostring, type
local floor, huge, max, min = math.floor, math.huge, math.max, math.min
local format = string.format
local tconcat, tsort = table.concat, table.sort

local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local TITLE = "VendorFloor"
local SITE = "bencepo.github.io/vendorfloor"

local function ChatPrint(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99VendorFloor:|r " .. msg)
end

local ARR_MT = { __arr = true }
local function A(t) return setmetatable(t or {}, ARR_MT) end

local function EscapeChar(c)
	if c == '"' then return '\\"'
	elseif c == "\\" then return "\\\\"
	elseif c == "\n" then return "\\n"
	else return format("\\u%04x", c:byte()) end
end

local function enc(v, out)
	local t = type(v)
	if t == "nil" then out[#out + 1] = "null"
	elseif t == "boolean" then out[#out + 1] = v and "true" or "false"
	elseif t == "number" then
		if v ~= v or v == huge or v == -huge then out[#out + 1] = "null"
		elseif v == floor(v) then out[#out + 1] = format("%.0f", v)
		else out[#out + 1] = (format("%.2f", v):gsub("0+$", ""):gsub("%.$", "")) end
	elseif t == "string" then
		out[#out + 1] = '"' .. v:gsub('[%c"\\]', EscapeChar) .. '"'
	elseif t == "table" then
		local n = #v
		local mt = getmetatable(v)
		local isArr = n > 0 or (mt and mt.__arr) or false
		if isArr then for k in pairs(v) do if type(k) ~= "number" then isArr = false break end end end
		if isArr then
			out[#out + 1] = "["
			for i = 1, n do if i > 1 then out[#out + 1] = "," end enc(v[i], out) end
			out[#out + 1] = "]"
		else
			out[#out + 1] = "{"
			local first = true
			for k, val in pairs(v) do
				if not first then out[#out + 1] = "," end
				first = false
				enc(tostring(k), out) out[#out + 1] = ":" enc(val, out)
			end
			out[#out + 1] = "}"
		end
	else
		out[#out + 1] = "null"
	end
end

function ns.JsonEncode(v)
	local out = {}
	enc(v, out)
	return tconcat(out)
end

local EXPORT_BACKDROP = {
	bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	edgeSize = 16,
	insets = { left = 4, right = 4, top = 4, bottom = 4 },
}
local EXPORT_HINT = L["Press Ctrl+C, then paste it at %s (\"Website link\" above). Esc closes."]:format(SITE)

local exportFrame
local function showExport(text, summary, hint, url)
	if not exportFrame then
		local win = CreateFrame("Frame", "VendorFloorExportFrame", UIParent, "BackdropTemplate")
		win:SetSize(560, 360)
		win:SetPoint("CENTER")
		win:SetFrameStrata("DIALOG")
		win:SetClampedToScreen(true)
		win:SetMovable(true)
		win:EnableMouse(true)
		win:RegisterForDrag("LeftButton")
		win:SetScript("OnDragStart", win.StartMoving)
		win:SetScript("OnDragStop", win.StopMovingOrSizing)
		if win.SetBackdrop then
			win:SetBackdrop(EXPORT_BACKDROP)
		end
		win.title = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		win.title:SetPoint("TOPLEFT", 14, -12)
		win.title:SetText(TITLE)
		win.info = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		win.info:SetPoint("TOPLEFT", 14, -30)
		win.info:SetPoint("RIGHT", -40, 0)
		win.info:SetJustifyH("LEFT")
		local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -2, -2)
		-- addons cannot open a browser: the button shows the page link selected for Ctrl+C
		local link = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
		link:SetSize(110, 22)
		link:SetPoint("RIGHT", close, "LEFT", -4, 0)
		link:SetText(L["Website link"])
		link:SetScript("OnClick", function()
			local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
			if UI and win.url then
				UI:ShowLink(nil, L["Website link"], win.url, L["Press Ctrl+C, then paste it in your browser."])
			end
		end)
		win.link = link
		local scroll = CreateFrame("ScrollFrame", "VendorFloorExportScroll", win, "UIPanelScrollFrameTemplate")
		scroll:SetPoint("TOPLEFT", 14, -64)
		scroll:SetPoint("BOTTOMRIGHT", -34, 14)
		local edit = CreateFrame("EditBox", nil, scroll)
		edit:SetMultiLine(true)
		edit:SetAutoFocus(false)
		edit:SetFontObject(ChatFontNormal)
		edit:SetWidth(500)
		edit:SetMaxLetters(0)
		edit:SetScript("OnEscapePressed", function() win:Hide() end)
		-- keep the text unchanged and selected so Ctrl+C always copies everything
		edit:SetScript("OnTextChanged", function(self, user)
			if user and win.text then self:SetText(win.text) self:HighlightText() end
		end)
		edit:SetScript("OnMouseUp", function(self) self:HighlightText() end)
		scroll:SetScrollChild(edit)
		win.edit = edit
		tinsert(UISpecialFrames, "VendorFloorExportFrame")
		exportFrame = win
	end
	exportFrame.text = text
	exportFrame.url = url or ("https://" .. SITE .. "/")
	exportFrame.info:SetText((summary or "") .. "\n" .. (hint or EXPORT_HINT))
	exportFrame.edit:SetText(text)
	exportFrame:Show()
	exportFrame.edit:SetFocus()
	exportFrame.edit:HighlightText()
end

-- Realm name: on Forever GetRealmName() and GetNormalizedRealmName() can be empty while
-- UnitFullName("player") has it.
local function NonEmpty(v)
	if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) or v == "" then return nil end
	return v
end

function ns.RealmName()
	return NonEmpty(GetRealmName and GetRealmName())
		or NonEmpty(GetNormalizedRealmName and GetNormalizedRealmName())
		or NonEmpty(UnitFullName and select(2, UnitFullName("player")))
end

local MAX_ITEMS = 150

---@param a table
---@param b table
local function ByItemProfit(a, b) return (a.sold - a.soldCost) > (b.sold - b.soldCost) end

local function buildExport()
	local db = ns.db
	local ledger = VendorFloor_Ledger()
	if not db or not ledger then return nil end
	local days = A()
	local keys = {}
	for k in pairs(ledger.days) do keys[#keys + 1] = k end
	tsort(keys)
	for i = 1, #keys do
		local k = keys[i]
		local d = ledger.days[k]
		days[i] = { d = k, buys = d.buys, spent = d.spent, sold = d.sold, soldCost = d.soldCost }
	end
	local items = {}
	if db.items then
		for id, it in pairs(db.items) do
			items[#items + 1] = { id = id, name = it.name, buys = it.buys or 0, units = it.units or 0, spent = it.spent or 0,
				value = it.value or 0, soldUnits = it.soldUnits or 0, sold = it.sold or 0, soldCost = floor(it.soldCost or 0),
				heldSec = it.heldSec and floor(it.heldSec) or nil, heldUnits = it.heldUnits }
		end
		tsort(items, ByItemProfit)
	end
	local top = A()
	for i = 1, min(#items, MAX_ITEMS) do top[i] = items[i] end
	local name, realm = UnitName("player"), ns.RealmName() or ""
	return { vendorFloor = 1, version = ns.VERSION, date = date("%Y-%m-%d %H:%M"), ts = time(),
		char = { name = name, realm = realm }, minProfit = db.minProfit,
		total = { buys = ledger.buys, spent = ledger.spent, sold = ledger.sold, soldCost = ledger.soldCost,
			profit = ledger.profit, unsoldUnits = ledger.unsoldUnits, unsoldValue = ledger.unsoldValue },
		days = days, items = top, disenchant = db.detotal }
end

function ns.ShowExport()
	local ok, data = pcall(buildExport)
	if not ok or not data then
		ChatPrint(L["Export failed: %s"]:format(tostring(data)))
		return
	end
	local json = ns.JsonEncode(data)
	local summary = L["%d buys, profit %s, still to sell %s"]:format(data.total.buys,
		ns.Money(data.total.profit), ns.Money(data.total.unsoldValue))
	showExport(json, summary)
end

---------------------------------------------------------------------------
-- Community prices: Menu > Share price data
---------------------------------------------------------------------------
-- Prices are kept per realm and faction for sharing, only from your own faction's auction
-- house (the auctioneer belongs to your faction; the neutral auction houses are left out).
-- db.share["Realm|Faction"] = { items = { [itemID] = { d = { [day] = { median, low } }, n = readings } },
--                               finds = { [itemID] = { [day] = finds } } }
-- Only plain items (no gear, no suffix variants, no pets). 14 days are kept.
-- The export goes to bencepo.github.io/vendorfloor/share; the addon does not send it.

local SHARE_DAYS = 14
local SHARE_SITE = "bencepo.github.io/vendorfloor/share"
local SHARE_MAX_ITEMS, SHARE_MAX_HOT = 20000, 500
local MAX_PRICE, MAX_COUNT = 10000000000, 100000
local shareSide -- "Alliance" or "Horde" while your own faction's auction house is open

local function Plain(v)
	return type(v) == "number" and not (issecretvalue and issecretvalue(v)) and v == v and v > 0 and v < huge
end

local function ShareDay() return floor(time() / 86400) end

local function Faction(unit)
	local f = UnitFactionGroup and UnitFactionGroup(unit)
	if type(f) ~= "string" or (issecretvalue and issecretvalue(f)) then return nil end
	if f == "Alliance" or f == "Horde" then return f end
	return nil
end

-- Forever has realms of the same name in different regions: the region goes into the
-- realm sent ("Balachnie (EU)").
local function ShareKey(side)
	local realm = ns.RealmName()
	if not realm then return nil end
	local region = GetCurrentRegionName and GetCurrentRegionName()
	if type(region) == "string" and not (issecretvalue and issecretvalue(region)) and region:match("^%u%u%u?$") then
		realm = realm .. " (" .. region .. ")"
	end
	return realm .. "|" .. side, realm
end

local function ShareStore(create)
	local db = ns.db
	if not (db and shareSide) then return nil end
	local key = ShareKey(shareSide)
	if not key then return nil end
	db.share = db.share or (create and {}) or nil
	if not db.share then return nil end
	local st = db.share[key]
	if not st and create then
		st = { items = {}, finds = {} }
		db.share[key] = st
	end
	return st
end

-- Weapons and armor, also for items not in the client's cache yet (GetItemInfoInstant
-- needs no item data). Their prices differ by item level and suffix.
local function IsGear(id)
	local equipLoc, classID
	if C_Item.GetItemInfoInstant then
		equipLoc, _, classID = select(4, C_Item.GetItemInfoInstant(id))
	else
		equipLoc, _, _, classID = select(9, C_Item.GetItemInfo(id))
	end
	if classID == 2 or classID == 4 then return true end
	return equipLoc ~= nil and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE"
end

-- "Realm (EU)|Faction" of this character, the key of CommunityData.lua too (nil when unknown).
function ns.RealmFactionKey()
	local side = Faction("player")
	return side and (ShareKey(side)) or nil
end

-- Called with every price VendorFloor stores (full scans, checks, crafting price lookups).
function ns.ShareRecord(pk, median, low)
	if not shareSide and AuctionHouseFrame and AuctionHouseFrame:IsShown() then
		local me = Faction("player") -- after a /reload at the open auction house
		shareSide = me and Faction("npc") == me and me or nil
	end
	if not shareSide or type(pk) ~= "string" or not Plain(median) or not Plain(low) then return end
	local id, suffix, pet = pk:match("^(%d+):%-?%d+:(%-?%d+):(%d+)$")
	id = tonumber(id)
	if not id or suffix ~= "0" or pet ~= "0" or IsGear(id) then return end
	local st = ShareStore(true)
	if not st then return end
	local it = st.items[id]
	if not it then
		it = { d = {}, n = 0 }
		st.items[id] = it
	end
	local m, l = floor(median + 0.5), floor(low + 0.5)
	it.d[ShareDay()] = { m, l < m and l or m }
	it.n = (it.n or 0) + 1
	if ns.CommOwnPrice then ns.CommOwnPrice(id, m, l < m and l or m) end
end

-- Called for every new find (not watchlist or flips).
function ns.ShareFind(itemID)
	if not shareSide or type(itemID) ~= "number" then return end
	local st = ShareStore(true)
	if not st then return end
	local f = st.finds[itemID] or {}
	local day = ShareDay()
	f[day] = (f[day] or 0) + 1
	st.finds[itemID] = f
end

local function Median(list)
	tsort(list)
	local n = #list
	if n == 0 then return nil end
	if n % 2 == 1 then return list[(n + 1) / 2] end
	return floor((list[n / 2] + list[n / 2 + 1]) / 2 + 0.5)
end

-- Drops days older than 14 days, and items, finds and realms left empty.
function ns.SharePrune()
	local db = ns.db
	if not (db and type(db.share) == "table") then return end
	local oldest = ShareDay() - SHARE_DAYS + 1
	for key, st in pairs(db.share) do
		local any = false
		for id, it in pairs(st.items or {}) do
			for day in pairs(it.d or {}) do if day < oldest then it.d[day] = nil end end
			if next(it.d or {}) then any = true else st.items[id] = nil end
		end
		for id, f in pairs(st.finds or {}) do
			for day in pairs(f) do if day < oldest then f[day] = nil end end
			if next(f) then any = true else st.finds[id] = nil end
		end
		if not any then db.share[key] = nil end
	end
end

local function ByCountDesc(a, b)
	if a[2] ~= b[2] then return a[2] > b[2] end
	return a[1] < b[1]
end

local function ByID(a, b) return a[1] < b[1] end

-- The export (format vfp 1) for the realm and faction of this character, or nil and a reason.
function ns.BuildShare()
	local side = Faction("player")
	local key, realm
	if side then key, realm = ShareKey(side) end
	if not key then return nil, L["Your realm or faction is not known yet. Try again in a moment."] end
	ns.SharePrune()
	local st = ns.db and ns.db.share and ns.db.share[key]
	if not st then return nil, L["No prices for %s (%s) yet. Scan your faction's auction house with VendorFloor first."]:format(realm, side) end
	local oldest = ShareDay() - SHARE_DAYS + 1
	local rows = {}
	for id, it in pairs(st.items or {}) do
		local meds, lows = {}, {}
		for day, v in pairs(it.d or {}) do
			if day >= oldest and Plain(v[1]) and Plain(v[2]) then meds[#meds + 1], lows[#lows + 1] = v[1], v[2] end
		end
		local m, l = Median(meds), Median(lows)
		if m and l and not IsGear(id) then
			m, l = min(m, MAX_PRICE), min(l, m)
			if l >= 1 then rows[#rows + 1] = { id, m, l, min(max(it.n or 1, 1), MAX_COUNT) } end
		end
	end
	if #rows > SHARE_MAX_ITEMS then
		tsort(rows, function(a, b) return ByCountDesc({ a[1], a[4] }, { b[1], b[4] }) end)
		for i = #rows, SHARE_MAX_ITEMS + 1, -1 do rows[i] = nil end
	end
	tsort(rows, ByID)
	local hot = {}
	for id, f in pairs(st.finds or {}) do
		local n = 0
		for day, c in pairs(f) do if day >= oldest and Plain(c) then n = n + c end end
		if n > 0 then hot[#hot + 1] = { id, min(n, MAX_COUNT) } end
	end
	tsort(hot, ByCountDesc)
	for i = #hot, SHARE_MAX_HOT + 1, -1 do hot[i] = nil end
	if #rows == 0 and #hot == 0 then
		return nil, L["No prices for %s (%s) yet. Scan your faction's auction house with VendorFloor first."]:format(realm, side)
	end
	local items, hots = A(), A()
	for i = 1, #rows do items[i] = A(rows[i]) end
	for i = 1, #hot do hots[i] = A(hot[i]) end
	local version = ns.VERSION
	if type(version) ~= "string" or not version:match("^[%w%.%-]+$") or #version > 20 then version = "dev" end
	return { vfp = 1, addon = version, realm = realm, faction = side, date = date("!%Y-%m-%d"), items = items, hot = hots }
end

-- Fixed key order, as the website shows it.
local function ShareJson(t)
	local out = {}
	local order = { "vfp", "addon", "realm", "faction", "date", "items", "hot" }
	out[1] = "{"
	for i, k in ipairs(order) do
		if i > 1 then out[#out + 1] = "," end
		out[#out + 1] = '"' .. k .. '":' .. ns.JsonEncode(t[k])
	end
	out[#out + 1] = "}"
	return tconcat(out)
end

function ns.ShowShareExport()
	local ok, data, why = pcall(ns.BuildShare)
	if not ok then
		ChatPrint(L["Export failed: %s"]:format(tostring(data)))
		return
	end
	if not data then
		ChatPrint(why)
		return
	end
	local summary = L["%s (%s): %d prices, %d top finds, last 14 days"]:format(data.realm, data.faction, #data.items, #data.hot)
	showExport(ShareJson(data), summary,
		L["Press Ctrl+C, then paste it at %s (\"Website link\" above). The addon does not send this text anywhere."]:format(SHARE_SITE),
		"https://" .. SHARE_SITE .. "/")
end
ns.ShareJson = ShareJson

local shareEvents = CreateFrame("Frame")
shareEvents:RegisterEvent("PLAYER_LOGIN")
shareEvents:RegisterEvent("AUCTION_HOUSE_SHOW")
shareEvents:RegisterEvent("AUCTION_HOUSE_CLOSED")
shareEvents:SetScript("OnEvent", function(_, event)
	if event == "AUCTION_HOUSE_SHOW" then
		local me = Faction("player")
		shareSide = me and Faction("npc") == me and me or nil
	elseif event == "AUCTION_HOUSE_CLOSED" then
		shareSide = nil
	else
		pcall(ns.SharePrune)
	end
end)
ns.ShareSide = function(side) if side ~= nil then shareSide = side or nil end return shareSide end

---------------------------------------------------------------------------
-- Minimap button and addon menu entry
---------------------------------------------------------------------------

-- Minimap icon through LibDataBroker and LibDBIcon (shipped in Libs), so minimap button
-- managers can collect it.
local function MinimapIcon(name, icon, db, onClick, onTooltip)
	local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
	local dbi = LibStub and LibStub("LibDBIcon-1.0", true)
	if not (ldb and dbi) then return nil end
	if db.minimapPos == nil and db.angle then db.minimapPos = db.angle % 360 end
	local obj = ldb:GetDataObjectByName(name) or ldb:NewDataObject(name, {
		type = "launcher", label = name, icon = icon,
		OnClick = function(_, button) onClick(button) end,
		OnTooltipShow = onTooltip,
	})
	if not dbi:IsRegistered(name) then dbi:Register(name, obj, db) end
	return { SetShown = function(_, show) if show then dbi:Show(name) else dbi:Hide(name) end end }
end

local minimapButton

-- Left-click: settings, like every Bencepo addon. Right-click: the ledger for the website.
local function MinimapClick(button)
	if button == "RightButton" then
		ns.ShowExport()
	elseif ns.ToggleSettings then
		ns.ToggleSettings()
	end
end

local function RowProfit(row)
	return row and floor((row.sold or 0) - (row.soldCost or 0)) or 0
end

local function MinimapTooltip(tip)
	tip:AddLine(TITLE .. " " .. (ns.VERSION or ""))
	local db = ns.db
	local t = db and db.total
	if t and ns.Money then
		local today = db.days and db.days[date("%Y-%m-%d")]
		local unsoldValue = 0
		if ns.Unsold then _, unsoldValue = ns.Unsold() end
		tip:AddDoubleLine(L["Profit today"], ns.Money(RowProfit(today)), 1, 1, 1, 1, 1, 1)
		tip:AddDoubleLine(L["Profit total"], ns.Money(RowProfit(t)), 1, 1, 1, 1, 1, 1)
		tip:AddDoubleLine(L["Still to sell"], ns.Money(unsoldValue or 0), 1, 1, 1, 1, 1, 1)
	end
	tip:AddLine(" ")
	tip:AddLine(L["Left-click: settings"], 0.6, 0.8, 1)
	tip:AddLine(L["Right-click: ledger for bencepo.github.io/vendorfloor"], 0.6, 0.8, 1, true)
	tip:AddLine(L["Drag: move. Hide it in the settings."], 0.6, 0.8, 1)
end

local function MinimapSettings()
	if not ns.db then return nil end
	ns.db.minimap = ns.db.minimap or {}
	return ns.db.minimap
end

function ns.ToggleMinimap()
	local st = MinimapSettings()
	if not st then return false end
	st.hide = not st.hide
	if minimapButton then minimapButton:SetShown(not st.hide) end
	return not st.hide
end

local minimapEvents = CreateFrame("Frame")
minimapEvents:RegisterEvent("PLAYER_LOGIN")
minimapEvents:SetScript("OnEvent", function()
	if not ns.db then return end
	local ok, b = pcall(MinimapIcon, TITLE, "Interface\\AddOns\\VendorFloor\\Icons\\minimap",
		MinimapSettings(), MinimapClick, MinimapTooltip)
	if ok then
		minimapButton = b
	else
		ChatPrint("minimap button failed: " .. tostring(b))
	end
end)

function VendorFloor_OnCompartmentClick(_, button)
	MinimapClick(button)
end
