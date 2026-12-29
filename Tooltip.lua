-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- VendorFloor's values in item tooltips (#119 item 4, Ben's answer 8a: on by default, each line can
-- be switched off in Settings > Tooltip): vendor price, the most recent auction price with its age
-- and the disenchant value (on every character, round 13: Ben, Dec 25), in this order (round 8); also the
-- best value of a bag stack and your watchlist limit.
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

local function Try(fn, ...)
	if not fn then return nil end
	local ok, v = pcall(fn, ...)
	if ok then return v end
	return nil
end

-- "2 h" / "12 min" / "3 d": the age of the auction value.
local function Age(at)
	local sec = math.max((time() - (at or time())), 0)
	if sec < 90 then return L["just now"] end
	if sec < 5400 then return L["%d min ago"]:format(math.floor(sec / 60 + 0.5)) end
	if sec < 129600 then return L["%d h ago"]:format(math.floor(sec / 3600 + 0.5)) end
	return L["%d days ago"]:format(math.floor(sec / 86400 + 0.5))
end

-- The most recent auction price of an item and when it was seen: this session's full scan
-- (API.lua), else the latest low of a full scan or a search (db.lows). Nil when none was seen.
local function LatestScan(pk)
	local c = ns.API and ns.API.Here()
	local e = c and c.entries and c.entries[pk]
	local l = ns.db and ns.db.lows and ns.db.lows[pk]
	if e and e.minBuyout and not (l and l[2] and l[2] > (c.time or 0)) then return e.minBuyout, c.time end
	if l and l[1] then return l[1], l[2] end
	return nil
end
ns.TooltipLatest = LatestScan

-- The game redraws an item tooltip while it shows and on every item data event for it, and other
-- addons fill hidden tooltips for whole lists of items (SpikeSpotter, Dec 25: 1.5-3.5 ms in every
-- frame of an item data burst). The disenchant value and a bag stack's best value are kept per link
-- (and slot) for CACHE_KEEP seconds; the cheap lines are read every time.
local CACHE_KEEP, CACHE_MAX = 5, 400
local cache, cached = {}, 0
local function Cached(key, now, fn, ...)
	local e = cache[key]
	if e and now - e.at < CACHE_KEEP then return e.v end
	if not e then
		if cached >= CACHE_MAX then wipe(cache) cached = 0 end
		e = {}
		cache[key] = e
		cached = cached + 1
	end
	e.v, e.at = Try(fn, ...), now
	return e.v
end

-- Round 8 (Ben: "the rest only confuses"): Vendor, then Auction (only the most recent scan value,
-- with its age), then Disenchant. The bag stack's best value and the
-- watchlist limit follow. The usual price, the stack price and the market value are no longer shown.
local function AddLines(tip, link)
	local db = ns.db
	if not (db and db.tooltip and ns.Money) then return end
	if type(link) ~= "string" then return end
	if issecretvalue and issecretvalue(link) then return end -- hidden from addons
	local id = tonumber(link:match("item:(%d+)"))
	if not id then return end
	local pk = ns.PlainKey and ns.PlainKey(id)
	local vendor
	if On(db, "vendor") then
		local sell = select(11, GetItemInfo(link))
		if type(sell) == "number" and sell > 0 then vendor = sell end
	end
	local auction, auctionAt
	if pk and On(db, "auction") then auction, auctionAt = LatestScan(pk) end
	-- green and blue gear, on every character (round 13, Ben: also without Enchanting, e.g. to sell it
	-- to an enchanter or mail it to one): the expected value of its disenchant results, which never
	-- depends on the player's skill (Disenchant.lua DeValue)
	local now = GetTime and GetTime() or 0
	local de = On(db, "de") and ns.DisenchantValue and Cached(link, now, ns.DisenchantValue, link) or nil
	local want = ns.FeatureOn("buy") and db.wishlist and db.wishlist[id] -- the watchlist is part of Buy
	-- a bag stack: which of its values counts (#100, the cheapest bag items)
	local best
	if On(db, "best") and ns.FeatureOn("sell") and ns.CheapSlot and ns.Cheap then
		local bag, slot = SlotOf(tip)
		best = bag and Cached(bag .. ":" .. slot .. ":" .. link, now, ns.CheapSlot, bag, slot)
		if not (best and best.value) then best = nil end
	end
	if not (vendor or auction or de or want or best) then return end
	tip:AddLine("VendorFloor", GOLD[1], GOLD[2], GOLD[3])
	if vendor then tip:AddDoubleLine(L["Vendor"], ns.Money(vendor), 0.8, 0.8, 0.8, 1, 1, 1) end
	if auction then
		tip:AddDoubleLine(L["Auction"] .. " |cff999999(" .. Age(auctionAt) .. ")|r", ns.Money(auction), 0.8, 0.8, 0.8, 1, 1, 1)
	end
	if de then tip:AddDoubleLine(L["Disenchant"], "~" .. ns.Money(de), 0.8, 0.8, 0.8, 1, 1, 1) end
	if best then tip:AddDoubleLine(L["Worth most as"], ns.Cheap.ValueText(best), 0.8, 0.8, 0.8, 1, 1, 1) end
	if want then tip:AddDoubleLine(L["Watchlist limit"], ns.Money(want.max), 0.8, 0.8, 0.8, 1, 1, 1) end
end
ns.TooltipAddLines = AddLines -- for the tests

-- The lines Settings > Tooltip switches: { key, label, help }. Switches of lines that went in round 8
-- (usual, low, stack) stay in db.tipOff unused.
ns.TOOLTIP_LINES = {
	{ "vendor", L["Vendor"], L["What a merchant pays for one."] },
	{ "auction", L["Auction"], L["The most recent auction price VendorFloor saw (your last full scan or search) and how old it is."] },
	{ "de", L["Disenchant"], L["Green and blue gear: what disenchanting one brings, also on characters without Enchanting."] },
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
