-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- The realm's name, your own auction prices for sharing in game (Comm.lua) and the minimap button.
-- The ledger export for the website went in Jan 2027: the numbers are on Sell > Statistics.

local _, ns = ...
local next, pairs, pcall, select, setmetatable, tonumber, tostring, type =
	next, pairs, pcall, select, setmetatable, tonumber, tostring, type
local floor, huge = math.floor, math.huge

local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local TITLE = "VendorFloor"

local function ChatPrint(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99VendorFloor:|r " .. msg)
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

---------------------------------------------------------------------------
-- Own prices for sharing in game (Comm.lua)
---------------------------------------------------------------------------
-- Prices are kept per realm and faction for sharing, only from your own faction's auction
-- house (the auctioneer belongs to your faction; the neutral auction houses are left out).
-- db.share["Realm|Faction"] = { items = { [itemID] = { d = { [day] = { median, low } }, n = readings } },
--                               finds = { [itemID] = { [day] = finds } } }
-- Only plain items (no gear, no suffix variants, no pets). 14 days are kept. Comm.lua sends
-- them to other players when price sharing is on; nothing else reads them.

local SHARE_DAYS = 14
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

-- "Realm (EU)|Faction" of this character, the key of shared prices too (nil when unknown).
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

-- Left-click: settings, like every Bencepo addon. Right-click: Sell > Statistics.
local function MinimapClick(button)
	if button == "RightButton" then
		ns.ToggleStats()
	elseif ns.ToggleSettings then
		ns.ToggleSettings()
	end
end

local function RowProfit(row)
	return row and floor(ns.LedgerProfit(row)) or 0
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
	tip:AddLine(L["Right-click: statistics"], 0.6, 0.8, 1)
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
