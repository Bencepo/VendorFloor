-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Texts: English is the source. L["..."] returns its key, so every text is written in English
-- where it is used. Translations (Locales.xxXX.lua, loaded right after this file) replace
-- entries on their client language; missing ones stay English.

local _, ns = ...

-- Item info lives in C_Item on current clients. The global is only a fallback for
-- clients without it, so the deprecated name is read in this one place.
---@diagnostic disable-next-line: deprecated
local gameInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

-- The client forgets item data soon when thousands of items were read (Ben, Dec 29: of 6,643 variants a full scan
-- had read, the search groups got 381 a few seconds later; loaded again they were gone again). What is needed after
-- a scan is kept for the session: ns.KeepItemInfo(itemID) while the data is there, then ns.GetItemInfo(itemID) has it.
local kept = {}
ns.itemKept = kept
function ns.GetItemInfo(item)
	local t = kept[item]
	if t then return unpack(t, 1, 18) end
	return gameInfo(item)
end
-- true: kept; false: not loaded (asking makes the game load it).
function ns.KeepItemInfo(id)
	if kept[id] then return true end
	local t = { gameInfo(id) }
	if t[1] == nil then return false end
	kept[id] = t
	return true
end
---@diagnostic disable-next-line: deprecated
ns.GetDetailedItemLevelInfo = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo

local L = setmetatable({}, { __index = function(_, key) return key end })
ns.L = L
-- Coin letters in amounts, as the game client writes them (English g/s/c, German g/s/k,
-- Russian з/с/м, ...). A translation may set its own after this file. The English letters
-- are always read as well (ParseMoney).
local function CoinSymbol(name, default)
	local value = _G[name]
	if type(value) == "string" and value:match("%S") then return value end
	return default
end
ns.GOLD = CoinSymbol("GOLD_AMOUNT_SYMBOL", "g")
ns.SILVER = CoinSymbol("SILVER_AMOUNT_SYMBOL", "s")
ns.COPPER = CoinSymbol("COPPER_AMOUNT_SYMBOL", "c")
