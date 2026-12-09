-- VendorFloor: Disenchanting: material table, learned results, disenchant value of an item.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local GetItemInfo = ns.GetItemInfo
local min, max = math.min, math.max
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)
-- from Core.lua
local AH_CUT, L, Money = ns.AH_CUT, ns.L, ns.Money
-- from Prices.lua
local ListingLow, PriceLow, MarketValue, PlainKey, matCache = ns.ListingLow, ns.PriceLow, ns.MarketValue, ns.PlainKey, ns.matCache

---------------------------------------------------------------------------
-- Disenchanting: expected materials of green and blue weapons and armor by item level,
-- after the Classic tables (Forever may differ), valued at the materials' usual price.
---------------------------------------------------------------------------

local DUST = { strange = 10940, soul = 11083, vision = 11137, dream = 11176, illusion = 16204 }
local ESS = { lmagic = 10938, gmagic = 10939, lastral = 10998, gastral = 11082, lmystic = 11134, gmystic = 11135,
	lnether = 11174, gnether = 11175, leternal = 16202, geternal = 16203 }
local SHARD = { sglim = 10978, lglim = 11084, sglow = 11138, lglow = 11139, srad = 11177, lrad = 11178,
	sbril = 14343, lbril = 14344 }

-- Disenchant table (Classic, as in WoW Forever): what an item gives depends on its item
-- level, not on the level required to equip it. Guides list the required level because the
-- item level is rarely shown; for most items it is 5 below the item level, but not for all
-- (dungeon drops, quest rewards, items without a level requirement), so the item level is used.
-- up to item level, { dust, avg. count }, { essence, avg. count }, shard
local DE_ROWS = {
	{ 15, { DUST.strange, 1.5 }, { ESS.lmagic, 1.5 }, nil },
	{ 20, { DUST.strange, 2.5 }, { ESS.gmagic, 1.5 }, SHARD.sglim },
	{ 25, { DUST.strange, 5 }, { ESS.lastral, 1.5 }, SHARD.sglim },
	{ 30, { DUST.soul, 1.5 }, { ESS.gastral, 1.5 }, SHARD.lglim },
	{ 35, { DUST.soul, 3.5 }, { ESS.lmystic, 1.5 }, SHARD.sglow },
	{ 40, { DUST.vision, 1.5 }, { ESS.gmystic, 1.5 }, SHARD.lglow },
	{ 45, { DUST.vision, 3.5 }, { ESS.lnether, 1.5 }, SHARD.srad },
	{ 50, { DUST.dream, 1.5 }, { ESS.gnether, 1.5 }, SHARD.lrad },
	{ 55, { DUST.dream, 3.5 }, { ESS.leternal, 1.5 }, SHARD.sbril },
	{ 60, { DUST.illusion, 1.5 }, { ESS.geternal, 1.5 }, SHARD.lbril },
	{ 65, { DUST.illusion, 3.5 }, { ESS.geternal, 2 }, SHARD.lbril },
}
local SHARD_CHANCE = 0.04 -- green items: a shard in about 3-5% of cases

local function MatValue(itemID, live)
	if matCache[itemID] ~= nil then return matCache[itemID] or nil end
	-- materials are sold again: value them at what a sale has to beat (the low price), not the median
	local pk = PlainKey(itemID)
	local liveItem = live and live[pk]
	local value = (liveItem and (liveItem.low or ListingLow(liveItem.a))) or PriceLow(pk)
	if not value then
		local med = MarketValue(pk)
		value = med and med * 0.9
	end
	-- your own sales: the price that really sold, and how much of what you post sells at all
	-- one odd listing (a material nobody undercuts, posted at 100 times its price) must not
	-- inflate every disenchant value: above three times the usual price, the usual price counts
	local usual, days = MarketValue(pk)
	if value and usual and days >= 2 and value > usual * 3 then value = usual end
	local sold = ns.SoldPrice and ns.SoldPrice(itemID)
	if sold and (not value or sold < value) then value = sold end
	local rate = ns.SellRate and ns.SellRate(itemID)
	if value and rate then value = value * max(rate, 0.3) end
	matCache[itemID] = value or false
	return value
end

---------------------------------------------------------------------------
-- Learned disenchant results: every disenchant the player does is recorded (item and
-- materials), and once there are enough of them they are blended into the table above.
-- db.deLearn[key] = { n = disenchants, m = { [material itemID] = units } }
-- keys: "i<itemID>" per item, "b<quality>:<classID>:<item level>" per kind of item.
---------------------------------------------------------------------------

-- Item ID of an ID or link (GetItemInfoInstant is not a global on every client)
local function ItemID(item)
	if type(item) == "number" then return item end
	if type(item) ~= "string" then return nil end
	return tonumber(item:match("item:(%d+)")) or tonumber(item)
end
local LEARN_ITEM, LEARN_KIND = 3, 5 -- disenchants needed before the results count
local deCast
-- Every disenchant material: loot made only of these after an item left the bags is a disenchant.
-- (Forever may use its own spell ID for Disenchant, so the spell is not checked.)
local DE_MATS = { [20725] = true, [22445] = true, [22446] = true, [22447] = true, [22448] = true, [22449] = true, [22450] = true }
for _, t in ipairs({ DUST, ESS, SHARD }) do
	for _, id in pairs(t) do DE_MATS[id] = true end
end

-- Disenchant materials whose price is older than 15 minutes and that were not searched in the
-- last 15 minutes (a material without auctions is not searched again every round).
ns.matSearched = {}
function ns.StaleMats(now)
	now = now or GetTime()
	local list, t = {}, time()
	for _, tbl in ipairs({ DUST, ESS, SHARD }) do
		for _, id in pairs(tbl) do
			local l = db.lows and db.lows[PlainKey(id)]
			local searched = ns.matSearched[id]
			if not (l and t - l[2] < 900) and not (searched and now - searched < 900) then list[#list + 1] = id end
		end
	end
	table.sort(list)
	return list
end

local function BagCounts()
	local counts = {}
	local CC = C_Container
	for bag = 0, 4 do
		local slots = CC and CC.GetContainerNumSlots and CC.GetContainerNumSlots(bag) or 0
		for slot = 1, slots do
			local info = CC.GetContainerItemInfo(bag, slot)
			if info and info.itemID then counts[info.itemID] = (counts[info.itemID] or 0) + (info.stackCount or 1) end
		end
	end
	return counts
end

local function LearnKeys(itemID)
	local _, _, quality, itemLevel, _, _, _, _, _, _, _, classID = GetItemInfo(itemID)
	if not quality then return "i" .. itemID end
	return "i" .. itemID, ("b%d:%d:%d"):format(quality, classID or 0, itemLevel or 0)
end

local function AddLearned(key, mats)
	if not key then return end
	db.deLearn = db.deLearn or {}
	local e = db.deLearn[key] or { n = 0, m = {} }
	e.n = e.n + 1
	for id, qty in pairs(mats) do e.m[id] = (e.m[id] or 0) + qty end
	db.deLearn[key] = e
end

-- The disenchanted item is the one missing from the bags when the materials show up.
local function DeDebug(fmt, ...)
	if db and db.deDebug then print("|cffe0a83aVendorFloor DE|r " .. fmt:format(...)) end
end

local function DeGear(id)
	local _, _, quality, _, _, _, _, _, _, _, _, classID = GetItemInfo(id)
	return (quality == 2 or quality == 3 or quality == 4) and (classID == 2 or classID == 4)
end

-- The disenchanted item: the gear item locked in the bags while the loot is open, or the
-- one missing from the bags compared with before the cast.
local function FindTarget(before, mats)
	local CC = C_Container
	for bag = 0, 4 do
		for slot = 1, (CC and CC.GetContainerNumSlots and CC.GetContainerNumSlots(bag) or 0) do
			local info = CC.GetContainerItemInfo(bag, slot)
			if info and info.isLocked and info.itemID and DeGear(info.itemID) then return info.itemID, "locked" end
		end
	end
	if not before then return nil end
	local now = BagCounts()
	for id, count in pairs(before) do
		if (now[id] or 0) < count and not mats[id] and DeGear(id) then return id, "gone" end
	end
end

local deLoot -- loot of a disenchant whose item is not known yet: { mats, before, at }

local function Learn(id, mats, how)
	local itemKey, kindKey = LearnKeys(id)
	AddLearned(itemKey, mats)
	AddLearned(kindKey, mats)
	deLoot = nil
	if ns.SetDeLootWatch then ns.SetDeLootWatch(false) end
	DeDebug("recorded %s (%s)", select(2, GetItemInfo(id)) or id, how)
end

local function RecordDisenchant()
	local before = deCast and deCast.bags
	deCast = nil
	local n = GetNumLootItems and GetNumLootItems() or 0
	local mats, any = {}, false
	for i = 1, n do
		local id = ItemID(GetLootSlotLink(i))
		local _, _, qty = GetLootSlotInfo(i)
		if id then
			if not DE_MATS[id] then
				DeDebug("loot is not from disenchanting (%s)", id)
				return
			end
			mats[id] = (mats[id] or 0) + (qty or 1)
			any = true
		end
	end
	if not any then
		DeDebug("loot window without items (%d slots)", n)
		return
	end
	local id, how = FindTarget(before, mats)
	if id then
		Learn(id, mats, how)
	else
		deLoot = { mats = mats, before = before, at = GetTime() }
		if ns.SetDeLootWatch then ns.SetDeLootWatch(true) end
		DeDebug("materials seen, waiting for the item to leave the bags (snapshot %s)", before and "yes" or "no")
	end
end

-- After the loot is taken the item is gone from the bags.
local function RetryPending()
	if not deLoot then return end
	if GetTime() - deLoot.at > 5 then
		DeDebug("gave up: disenchanted item not found")
		deLoot = nil
		if ns.SetDeLootWatch then ns.SetDeLootWatch(false) end
		return
	end
	local id, how = FindTarget(deLoot.before, deLoot.mats)
	if id then Learn(id, deLoot.mats, how) end
end

local deEvents = CreateFrame("Frame")
for _, event in ipairs({ "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do
	if deEvents.RegisterUnitEvent then
		pcall(deEvents.RegisterUnitEvent, deEvents, event, "player")
	else
		pcall(deEvents.RegisterEvent, deEvents, event)
	end
end
for _, event in ipairs({ "LOOT_READY", "LOOT_OPENED" }) do
	pcall(deEvents.RegisterEvent, deEvents, event)
end
function ns.SetDeLootWatch(on)
	if on then
		pcall(deEvents.RegisterEvent, deEvents, "LOOT_CLOSED")
		pcall(deEvents.RegisterEvent, deEvents, "BAG_UPDATE_DELAYED")
	else
		pcall(deEvents.UnregisterEvent, deEvents, "LOOT_CLOSED")
		pcall(deEvents.UnregisterEvent, deEvents, "BAG_UPDATE_DELAYED")
	end
end
-- Only a Disenchant cast needs the bag snapshot, so other casts (combat!) skip the bag scan.
-- Compared by name: Forever may use a spell ID of its own for it. When the cast cannot be
-- told apart (no name, a hidden value), the snapshot is taken as before.
local DE_SPELL_NAME = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(13262)
local function IsDisenchantCast(spellID)
	if InCombatLockdown() then return false end
	if not spellID then return false end
	-- without spell names (no C_Spell) the spell ID of Disenchant decides
	if not DE_SPELL_NAME then return spellID == 13262 end
	if issecretvalue and issecretvalue(spellID) then return true end
	local ok, name = pcall(C_Spell.GetSpellName, spellID)
	if not ok or name == nil or (issecretvalue and issecretvalue(name)) then return true end
	return name == DE_SPELL_NAME
end

-- UNIT_SPELLCAST_SENT: unit, target, castGUID, spellID; FAILED/INTERRUPTED: unit, castGUID, spellID
deEvents:SetScript("OnEvent", function(_, event, unit, _, a3, a4)
	if event == "LOOT_READY" or event == "LOOT_OPENED" then
		if deLoot then return end
		local fresh = deCast and GetTime() - deCast.at < 15
		DeDebug("%s, cast before: %s", event, fresh and tostring(deCast.spell) or "none")
		if fresh or event == "LOOT_READY" then RecordDisenchant() end
	elseif event == "LOOT_CLOSED" or event == "BAG_UPDATE_DELAYED" then
		RetryPending()
	elseif unit == "player" then
		if event == "UNIT_SPELLCAST_SENT" then
			if IsDisenchantCast(a4) then
				deCast = { at = GetTime(), bags = BagCounts(), spell = a4 }
			end
		elseif deCast then
			local secret = issecretvalue and (issecretvalue(a3) or issecretvalue(deCast.spell))
			if secret or a3 == deCast.spell then
				deCast = nil
			end
		end
	end
end)

-- Average materials per disenchant from the player's own results, or nil if there are too few.
local function Learned(itemID)
	if not db.deLearn then return nil end
	local itemKey, kindKey = LearnKeys(itemID)
	local e = db.deLearn[itemKey]
	if not (e and e.n >= LEARN_ITEM) then
		e = kindKey and db.deLearn[kindKey]
		if not (e and e.n >= LEARN_KIND) then return nil end
	end
	return e
end

-- Gear that cannot be disenchanted: the wands enchanters make (Classic and Forever's own),
-- plus every item the game refused to disenchant for you (learned from the error message).
local NO_DE = { [11287] = true, [11288] = true, [11289] = true, [11290] = true, [249234] = true }
local function CanDisenchant(id)
	return id and not NO_DE[id] and not (db.noDE and db.noDE[id])
end
ns.CanDisenchant = CanDisenchant

-- ns.deTarget: { id, at }: item clicked while the Disenchant cursor was up (expires after 2s)
if C_Container and C_Container.UseContainerItem and hooksecurefunc then
	hooksecurefunc(C_Container, "UseContainerItem", function(bag, slot)
		if SpellIsTargeting and SpellIsTargeting() then
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.itemID then
				ns.deTarget = { id = info.itemID, at = GetTime() }
				if ns.WatchDeError then ns.WatchDeError() end
			end
		end
	end)
end

-- How many of your own disenchants the value of this item is based on (nil: general table).
function ns.DeLearnedCount(item)
	local id = ItemID(item)
	local e = id and Learned(id)
	return e and e.n
end

local function LearnedValue(e, live)
	local value, priced = 0, false
	for id, qty in pairs(e.m) do
		local price = MatValue(id, live)
		if price then
			value = value + qty / e.n * price
			priced = true
		end
	end
	return priced and value or nil
end

-- What disenchanting one of these items brings (after the auction house cut), or nil.
-- Green armor: 75% dust, 20% essence; green weapons the other way round; plus a small
-- chance of a shard (none below item level 16: 80% dust, 20% essence). Blue items: the
-- shard of their row. Your own disenchants are blended in, weighted by how many there are:
-- a few lucky shards must not make an item look several times more valuable.
local function DisenchantValue(item, live)
	local _, _, quality, itemLevel, minLevel, _, _, _, _, _, _, classID = GetItemInfo(item)
	if not (quality and (classID == 2 or classID == 4)) or (quality ~= 2 and quality ~= 3) then return nil end
	local id = ItemID(item)
	if not CanDisenchant(id) then return nil end
	local level = itemLevel and itemLevel > 0 and itemLevel or (max(minLevel or 1, 1) + 5)
	local row
	for _, r in ipairs(DE_ROWS) do
		if level <= r[1] then
			row = r
			break
		end
	end
	row = row or DE_ROWS[#DE_ROWS]
	local value
	if quality == 2 then
		local dust, ess = MatValue(row[2][1], live), MatValue(row[3][1], live)
		if dust and ess then
			local pDust, pEss = 0.75, 0.20
			if not row[4] then pDust = 0.80 end
			if classID == 2 then pDust, pEss = pEss, pDust end
			value = pDust * row[2][2] * dust + pEss * row[3][2] * ess
			local shard = row[4] and MatValue(row[4], live)
			if shard then value = value + SHARD_CHANCE * shard end
		end
	else
		value = MatValue(row[4] or SHARD.sglim, live)
	end
	local learned = id and Learned(id)
	local v = learned and LearnedValue(learned, live)
	if learned and v then
		-- the table counts as 10 disenchants: 3 of your own move the value by a quarter, 30 by three quarters
		value = value and (learned.n * v + 10 * value) / (learned.n + 10) or v
	end
	return value and value * AH_CUT or nil
end
ns.DisenchantValue = DisenchantValue

-- Your recorded disenchants as text lines, most disenchanted first.
function ns.DeLines(limit)
	local list, lines = {}, {}
	for key, e in pairs(db.deLearn or {}) do
		local id = tonumber(key:match("^i(%d+)$"))
		if id then list[#list + 1] = { id = id, e = e } end
	end
	table.sort(list, ns.CmpDeCount)
	if #list == 0 then return { L["No disenchants recorded yet."] } end
	for i = 1, min(#list, limit or #list) do
		local x = list[i]
		local v = LearnedValue(x.e)
		lines[#lines + 1] = L["%s: %d× disenchanted, about %s each"]:format(ns.ItemLink(x.id), x.e.n,
			v and Money(v * AH_CUT) or "?")
	end
	return lines
end


-- Shared with the files loaded after this one.
ns.AddLearned = AddLearned
ns.DisenchantValue = DisenchantValue
ns.IsDisenchantCast = IsDisenchantCast
ns.ItemID = ItemID
