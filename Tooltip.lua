-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- VendorFloor's values in item tooltips (#119 item 4, Ben's answer 8a: on by default, each line can
-- be switched off in Settings > Tooltip): the auction value (usual price), the vendor price, the
-- disenchant value (only for characters with Enchanting) and the price of the stack under the
-- mouse; also the latest low auction price, the Market Flips market value and your watchlist limit.
-- Hooked only through TooltipDataProcessor (or HookScript on older clients), never by replacing.

local _, ns = ...
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })

local GOLD = { 0.88, 0.66, 0.23 }
local GetItemInfo = ns.GetItemInfo
local DISENCHANT_SPELL = 13262

-- A line is on unless switched off (db.tipOff[key] = true).
local function On(db, key) return not (db.tipOff and db.tipOff[key]) end

local function HasEnchanting()
	for _, name in ipairs({ "IsPlayerSpell", "IsSpellKnown" }) do
		local fn = _G[name] -- by name: the older API, without the deprecation note
		if fn then
			local ok, known = pcall(fn, DISENCHANT_SPELL)
			if ok and known then return true end
		end
	end
	return false
end
ns.HasEnchanting = HasEnchanting -- also for the cheapest bag items (Cheapest.lua)

-- The bag slot under the mouse (bag, slot), or nil.
local function SlotOf(tip)
	local owner = tip.GetOwner and tip:GetOwner()
	if not (owner and owner.GetBagID and owner.GetID) then return nil end
	local ok, bag, slot = pcall(function() return owner:GetBagID(), owner:GetID() end)
	if not (ok and type(bag) == "number" and type(slot) == "number") then return nil end
	return bag, slot
end

-- How many items the bag slot under the mouse holds, or nil.
local function StackOf(tip)
	local owner = tip.GetOwner and tip:GetOwner()
	if not (owner and owner.GetBagID and owner.GetID and C_Container and C_Container.GetContainerItemInfo) then return nil end
	local ok, info = pcall(function() return C_Container.GetContainerItemInfo(owner:GetBagID(), owner:GetID()) end)
	local n = ok and info and info.stackCount
	if type(n) ~= "number" or (issecretvalue and issecretvalue(n)) then return nil end
	return n
end

local function Try(fn, ...)
	if not fn then return nil end
	local ok, v = pcall(fn, ...)
	if ok then return v end
	return nil
end

local function AddLines(tip, link)
	local db = ns.db
	if not (db and db.tooltip and ns.Money) then return end
	if type(link) ~= "string" then return end
	if issecretvalue and issecretvalue(link) then return end -- hidden from addons
	local id = tonumber(link:match("item:(%d+)"))
	if not id then return end
	local pk = ns.PlainKey and ns.PlainKey(id)
	local de = On(db, "de") and HasEnchanting() and Try(ns.DisenchantValue, link) or nil -- green and blue gear
	local low = pk and On(db, "low") and Try(ns.LowValue, pk) or nil
	local usual = pk and On(db, "usual") and Try(ns.MarketValue, pk) or nil
	local vendor
	if On(db, "vendor") then
		local sell = select(11, GetItemInfo(link))
		if type(sell) == "number" and sell > 0 then vendor = sell end
	end
	local stack = On(db, "stack") and StackOf(tip)
	if not (stack and stack > 1 and (usual or low)) then stack = nil end
	-- Market Flips: the market value once its history is ready (3 days, 3 readings)
	local st
	local market = ns.Market
	if market and pk and db.marketSettings and db.marketSettings.showTooltip and ns.FlipsOn() then
		local ok, v = pcall(market.GetStats, market, db, pk)
		if ok and v and v.ready then st = v end
	end
	local want = db.wishlist and db.wishlist[id]
	-- a bag stack: which of its values counts (#100, the cheapest bag items)
	local best
	if On(db, "best") and ns.CheapSlot and ns.Cheap then
		local bag, slot = SlotOf(tip)
		best = bag and Try(ns.CheapSlot, bag, slot)
		if not (best and best.value) then best = nil end
	end
	if not (de or low or st or want or usual or vendor or best) then return end
	tip:AddLine("VendorFloor", GOLD[1], GOLD[2], GOLD[3])
	if usual then tip:AddDoubleLine(L["Auction value"], ns.Money(usual), 0.8, 0.8, 0.8, 1, 1, 1) end
	-- coin colours; below the usual price a green up arrow, over it (plus the tolerance) a red down one
	if low then tip:AddDoubleLine(L["Auction house (low)"], ns.MoneyMark(low, ns.PriceMark(low, usual)), 0.8, 0.8, 0.8, 1, 1, 1) end
	if stack then
		tip:AddDoubleLine(L["Stack of %d"]:format(stack), ns.Money((usual or low) * stack), 0.8, 0.8, 0.8, 1, 1, 1)
	end
	if vendor then tip:AddDoubleLine(L["Vendor price"], ns.Money(vendor), 0.8, 0.8, 0.8, 1, 1, 1) end
	if de then tip:AddDoubleLine(L["Disenchant value"], "~" .. ns.Money(de), 0.8, 0.8, 0.8, 1, 1, 1) end
	if st then
		tip:AddDoubleLine(L["Market value"], ns.Money(st.marketValue), 0.8, 0.8, 0.8, 1, 1, 1)
		tip:AddDoubleLine(L["Price history"], L["%d days, %d readings"]:format(st.days, st.scans), 0.8, 0.8, 0.8, 1, 1, 1)
	end
	if best then tip:AddDoubleLine(L["Worth most as"], ns.Cheap.ValueText(best), 0.8, 0.8, 0.8, 1, 1, 1) end
	if want then tip:AddDoubleLine(L["Watchlist limit"], ns.Money(want.max), 0.8, 0.8, 0.8, 1, 1, 1) end
end

-- The lines Settings > Tooltip switches: { key, label, help }.
ns.TOOLTIP_LINES = {
	{ "usual", L["Auction value"], L["The usual price: the median of VendorFloor's daily prices."] },
	{ "low", L["Auction house (low)"], L["The latest low price VendorFloor saw (last 3 days)."] },
	{ "stack", L["Stack price"], L["The auction value of the whole stack under the mouse in your bags."] },
	{ "vendor", L["Vendor price"], L["What a merchant pays for one."] },
	{ "de", L["Disenchant value"], L["Green and blue gear, only for characters with Enchanting."] },
	{ "best", L["Worth most as"], L["For a stack in your bags: the highest value you can get for it (vendor, market or disenchant), as in the cheapest bag items."] },
}

local function OnTooltipItem(tip)
	if not (ns.db and ns.db.tooltip) then return end
	if not tip or (tip.IsForbidden and tip:IsForbidden()) or not tip.GetItem then return end
	local _, link = tip:GetItem()
	AddLines(tip, link)
	if ns.WaylaidTooltip then ns.WaylaidTooltip(link) end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnTooltipItem)
else
	for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
		if tip then tip:HookScript("OnTooltipSetItem", OnTooltipItem) end
	end
end
