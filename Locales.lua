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
ns.GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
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
