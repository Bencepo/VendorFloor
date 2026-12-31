-- VendorFloor: Disenchanting: material table, learned results, disenchant value of an item.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local GetItemInfo = ns.GetItemInfo
local floor, min, max = math.floor, math.min, math.max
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
-- up to item level, { dust, avg. count }, { essence, avg. count }, shard[, measured]
-- measured: units per disenchant of green armor { dust, essence, shard }, from Ben's own
-- disenchants (#84; item levels 41-45: 173, 46-50: 140); they replace the formula below for
-- green armor. Weapons keep the formula (too few recorded).
-- Where Forever differs from the Classic table (#178; counts from Tradebook's community records,
-- commit 1298d75, recorded by base item level):
-- weaponEss: green weapons of item level 21-30 give Greater Magic Essence, never Astral Essence
--   (21-25: 54 disenchants, 41 with essence; 26-30: 24, 19 with essence; Astral in none); armor does give it.
-- share: { more common, rarer, shard } instead of 75%, 20%, 4%: at 21-25 a shard in 39 of 400 green armor
--   (10%, 95% interval 7-13%) and 5 of 54 weapons, essence in 65 of 400 armor, dust in 8 of 54 weapons.
-- blue: { dust, essence } avg. count: blue gear of item level 16-20 is split like green gear, with more
--   units (dust 3-4, essence 2-3): 1 shard in 21 disenchants (9 armor, 12 weapons). The sample shows the
--   materials and counts; the shares are those of green gear, as it is too small to measure them.
-- Item level 61+: mostly 2-3 essences, 2.5 on average (104 units in 41 hits).
local DE_ROWS = {
	{ 15, { DUST.strange, 1.5 }, { ESS.lmagic, 1.5 }, nil },
	{ 20, { DUST.strange, 2.5 }, { ESS.gmagic, 1.5 }, SHARD.sglim, blue = { 3.5, 2.5 } },
	{ 25, { DUST.strange, 5 }, { ESS.lastral, 1.5 }, SHARD.sglim,
		weaponEss = { ESS.gmagic, 1.5 }, share = { 0.75, 0.15, 0.10 } },
	{ 30, { DUST.soul, 1.5 }, { ESS.gastral, 1.5 }, SHARD.lglim, weaponEss = { ESS.gmagic, 1.5 } },
	{ 35, { DUST.soul, 3.5 }, { ESS.lmystic, 1.5 }, SHARD.sglow },
	{ 40, { DUST.vision, 1.5 }, { ESS.gmystic, 1.5 }, SHARD.lglow },
	{ 45, { DUST.vision, 3.5 }, { ESS.lnether, 1.5 }, SHARD.srad, { 2.65, 0.237, 0.064 } },
	{ 50, { DUST.dream, 1.5 }, { ESS.gnether, 1.5 }, SHARD.lrad, { 1.16, 0.30, 0.043 } },
	{ 55, { DUST.dream, 3.5 }, { ESS.leternal, 1.5 }, SHARD.sbril },
	{ 60, { DUST.illusion, 1.5 }, { ESS.geternal, 1.5 }, SHARD.lbril },
	{ 65, { DUST.illusion, 3.5 }, { ESS.geternal, 2.5 }, SHARD.lbril },
}
local SHARD_CHANCE = 0.04 -- green items: a shard in about 3-5% of cases

-- Conservative values (#84; Ben lost gold on thin margins at the dust price of the moment):
local DE_CAP, DE_CAP_UNTIL = 5, 10 -- at most 5 of an item in the basket until 10 own disenchants of it or its kind
local PRIOR, PRIOR_KIND = 10, 5    -- the table counts as 10 own disenchants, as 5 once its kind has results of its own
local DEPTH_FLOOR = 0.5            -- materials far beyond what the market holds near its low: down to half
local DEPOSIT_HOURS = 24           -- hours of the longest post, without the Sell tab's setting

-- The price keys of all disenchant materials (Prices.lua keeps their listing depth).
ns.deMatKeys = {}

-- The value of one unit of a material, step by step (nil without any price):
-- low: the current low (without one, 90% of the usual price or your sold price); capped: never
-- above the usual price (#84: the dust price of one day must not carry a buy); value: never above
-- the price your own sales got. What does not sell is posted again: your sell rate counts in the
-- deposits (DepositLoss), not in the price (#84).
local function MatParts(itemID, live)
	-- materials are sold again: value them at what a sale has to beat (the low price), not the median
	local pk = PlainKey(itemID)
	local liveItem = live and live[pk]
	local low = (liveItem and (liveItem.low or ListingLow(liveItem.a))) or PriceLow(pk)
	local usual = MarketValue(pk)
	local sold = ns.SoldPrice and ns.SoldPrice(itemID)
	low = low or (usual and usual * 0.9) or sold -- without any listing: your own sold price
	if not low then return nil end
	local capped = usual and usual < low and usual or low
	local value = sold and sold < capped and sold or capped
	if ns.ResalePrice then value = ns.ResalePrice(value, itemID) end -- yours ran out unsold at more
	return low, capped, value
end

local function MatValue(itemID, live)
	if matCache[itemID] ~= nil then return matCache[itemID] or nil end
	local _, _, value = MatParts(itemID, live)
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
for id in pairs(DE_MATS) do ns.deMatKeys[PlainKey(id)] = true end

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
			if info and info.isLocked and info.itemID and DeGear(info.itemID) then
				return info.itemID, "locked", info.hyperlink
			end
		end
	end
	if not before then return nil end
	local now = BagCounts()
	for id, count in pairs(before) do
		if (now[id] or 0) < count and not mats[id] and DeGear(id) then return id, "gone" end
	end
end

local deLoot -- loot of a disenchant whose item is not known yet: { mats, before, at }

-- One you had bought to sell leaves the books of the Buy side (Targets.lua): by its link, else the variant that
-- is missing from the bags since the cast.
local function BookOut(id, link, before, mats)
	local P = ns.Paid
	if not P then return end
	local key = link and P.KeyOf(id, link)
	if not link and before then
		local now = P.InBags() or {}
		for k, n in pairs(before) do
			if tonumber(tostring(k):match("^%d+")) == id and (now[k] or 0) < n then key = k break end
		end
	end
	local snipe = not key and db.bought and db.bought[id] and not (db.deBasket and db.deBasket[id])
	if not (key or snipe) then return end
	local value = 0
	for mat, n in pairs(mats) do
		local pk = ns.PlainKey and ns.PlainKey(mat)
		value = value + (pk and ns.MarketValue and (ns.MarketValue(pk)) or 0) * n * (ns.AH_CUT or 0.95)
	end
	if snipe then return ns.SnipeToDe(id, floor(value + 0.5)) end
	P.Book(key, P.Out(key, 1), value)
end

local function Learn(id, mats, how, link, paid)
	BookOut(id, link, paid, mats)
	local itemKey, kindKey = LearnKeys(id)
	AddLearned(itemKey, mats)
	AddLearned(kindKey, mats)
	deLoot = nil
	if ns.SetDeLootWatch then ns.SetDeLootWatch(false) end
	DeDebug("recorded %s (%s)", select(2, GetItemInfo(id)) or id, how)
end

local function RecordDisenchant()
	local before, paid = deCast and deCast.bags, deCast and deCast.paid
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
	local id, how, link = FindTarget(before, mats)
	if id then
		Learn(id, mats, how, link, paid)
	else
		deLoot = { mats = mats, before = before, paid = paid, at = GetTime() }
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
	local id, how, link = FindTarget(deLoot.before, deLoot.mats)
	if id then Learn(id, deLoot.mats, how, link, deLoot.paid) end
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
				deCast = { at = GetTime(), bags = BagCounts(), spell = a4, paid = ns.Paid and ns.Paid.InBags() or nil }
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

-- Own disenchants of an item: of the item itself, or of its kind when there are more of those.
local function OwnCount(itemID)
	if not db.deLearn then return 0 end
	local itemKey, kindKey = LearnKeys(itemID)
	local a, b = db.deLearn[itemKey], kindKey and db.deLearn[kindKey]
	return max(a and a.n or 0, b and b.n or 0)
end

-- How many more of this item may be bought for disenchanting: nil without a limit (10 own
-- disenchants of it or its kind), else what is left of 5 after the basket (bought, not yet
-- disenchanted); plus the basket count and the own disenchants, for the reason shown.
local function DeCapLeft(item)
	local id = ItemID(item)
	if not id then return nil end
	local own = OwnCount(id)
	if own >= DE_CAP_UNTIL then return nil end
	local held = db.deBasket and db.deBasket[id] or 0
	return max(DE_CAP - held, 0), held, own
end
ns.DeCapLeft = DeCapLeft

-- Items a buy of n more would put in the basket (capped as above), at least 1.
function ns.DePlanned(item, n)
	local id = ItemID(item)
	local held = id and db.deBasket and db.deBasket[id] or 0
	local left = DeCapLeft(id)
	n = max(n or 1, 1)
	if left then n = min(n, max(left, 0)) end
	return max(held + n, 1)
end

-- Expected materials of one disenchant from the table: { [itemID] = units }; nil when the item
-- is not green or blue gear, or its dust or essence (blue gear above item level 20 and up to 15:
-- its shard) has no price.
local function TableMats(quality, classID, level, live)
	local row
	for _, r in ipairs(DE_ROWS) do
		if level <= r[1] then
			row = r
			break
		end
	end
	row = row or DE_ROWS[#DE_ROWS]
	local blue = quality == 3 and row.blue
	if quality ~= 2 and not blue then
		local shard = row[4] or SHARD.sglim
		return MatValue(shard, live) and { [shard] = 1 } or nil
	end
	local dust, ess = row[2], classID == 2 and row.weaponEss or row[3]
	if not (MatValue(dust[1], live) and MatValue(ess[1], live)) then return nil end
	local measured = classID == 4 and not blue and row[5]
	if measured then
		return { [dust[1]] = measured[1], [ess[1]] = measured[2], [row[4]] = measured[3] }
	end
	-- green armor: 75% dust, 20% essence; weapons the other way round; plus a small chance of a
	-- shard (none below item level 16: 80% dust, 20% essence)
	local pDust, pEss, pShard = 0.75, 0.20, SHARD_CHANCE
	if row.share then pDust, pEss, pShard = row.share[1], row.share[2], row.share[3] end
	if not row[4] then pDust = 0.80 end
	if classID == 2 then pDust, pEss = pEss, pDust end
	local m = { [dust[1]] = pDust * (blue and blue[1] or dust[2]) }
	m[ess[1]] = (m[ess[1]] or 0) + pEss * (blue and blue[2] or ess[2])
	if row[4] then m[row[4]] = (m[row[4]] or 0) + pShard end
	return m
end

-- What the market holds of a material near its low price (units), or nil without a listing.
local function MatDepth(itemID, live)
	local pk = PlainKey(itemID)
	local it = live and live[pk]
	if it and it.a then return ns.ListingDepth(it.a, it.low or ListingLow(it.a), (MarketValue(pk))) end
	return ns.LowDepth and ns.LowDepth(pk) or nil
end

-- units of a material against depth: 1 within it, then linearly down to DEPTH_FLOOR at 3 times it
local function DepthFactor(units, depth)
	if not depth or units <= depth then return 1 end
	if depth <= 0 then return DEPTH_FLOOR end
	return max(DEPTH_FLOOR, 1 - (1 - DEPTH_FLOOR) * (units / depth - 1) / 2)
end

-- The deposit of one unit of a material for a 24 h auction: the game's own sum (kept for the
-- session once the auction house gave it), else 15% of the vendor price per 12 h; nil when unknown.
local depositCache = {}
-- dur: the post duration (1, 2, 3 = 2, 8, 24 h on WoW Forever); default the one the Sell tab posts
-- with (round 18, Ben: weigh against the 2 h deposit you actually pay, not 24 h)
local function MatDeposit(itemID, dur)
	dur = dur or (ns.SellDuration and ns.SellDuration(itemID)) or 1
	local ck = itemID * 4 + dur
	local d = depositCache[ck]
	if d then return d end
	local api = C_AuctionHouse and C_AuctionHouse.CalculateCommodityDeposit
	if api then
		local ok, v = pcall(api, itemID, dur, 1)
		if ok and type(v) == "number" and not (issecretvalue and issecretvalue(v)) and v >= 0 then
			depositCache[ck] = v
			return v
		end
	end
	local hours = (ns.SellHours and ns.SellHours(dur)) or DEPOSIT_HOURS
	local sell = select(11, GetItemInfo(itemID))
	if type(sell) == "number" and sell > 0 then return sell * 0.15 * hours / 12 end
	return nil
end

-- The deposits lost per unit sold (#84, relisting): what does not sell is posted again, so a unit
-- that sells in rate of its posts costs 1/rate - 1 lost deposits (rate at least 30%; without a sell
-- rate of your own, one deposit).
local MIN_RATE, NO_RATE = 0.3, 0.5
local function DepositLoss(itemID)
	local d = MatDeposit(itemID)
	if not d then return 0 end
	local rate = ns.SellRate and ns.SellRate(itemID)
	rate = rate and min(max(rate, MIN_RATE), 1) or NO_RATE
	return d * (1 / rate - 1)
end

-- Expected materials of one disenchant, the table blended with your own results: { [itemID] = units }.
-- The table counts as 10 own disenchants (5 once its kind has results of its own): 3 of your
-- own move it by a quarter, 30 by three quarters. A few lucky shards must not make an item look
-- several times more valuable.
local function ExpectedMats(id, quality, classID, level, live)
	local tbl = TableMats(quality, classID, level, live)
	local learned = Learned(id)
	if learned and not LearnedValue(learned, live) then learned = nil end
	if not learned then return tbl, tbl end
	local own = {}
	for mid, qty in pairs(learned.m) do own[mid] = qty / learned.n end
	if not tbl then return own, nil, learned.n end
	local _, kindKey = LearnKeys(id)
	local kind = kindKey and db.deLearn and db.deLearn[kindKey]
	local w = kind and kind.n >= LEARN_KIND and PRIOR_KIND or PRIOR
	local n, m = learned.n, {}
	for mid, qty in pairs(tbl) do m[mid] = qty * w / (n + w) end
	for mid, qty in pairs(own) do m[mid] = (m[mid] or 0) + qty * n / (n + w) end
	return m, tbl, n, w
end

-- What disenchanting one of these items brings, or nil: the expected materials at their value
-- (MatValue), after the auction house cut, less the deposits lost on posting them.
-- planned: the items the buy would put in the basket (default: the basket's own and this one);
-- materials beyond what the market holds near its low price count for less (#84).
-- detail: also return the breakdown of the value (DeBreakdown).
local function DeValue(item, live, planned, detail)
	local _, _, quality, itemLevel, minLevel, _, _, _, _, _, _, classID = GetItemInfo(item)
	if not (quality and (classID == 2 or classID == 4)) or (quality ~= 2 and quality ~= 3) then return nil end
	local id = ItemID(item)
	if not CanDisenchant(id) then return nil end
	local level = itemLevel and itemLevel > 0 and itemLevel or (max(minLevel or 1, 1) + 5)
	local mats, tbl, n, w = ExpectedMats(id, quality, classID, level, live)
	if not mats then return nil end
	planned = planned or ((id and db.deBasket and db.deBasket[id] or 0) + 1)
	local value, deposits, priced = 0, 0, false
	local b = detail and { table = 0, own = 0, usual = 0, sold = 0, depth = 0, n = n, w = w, planned = planned }
	for mid, qty in pairs(mats) do
		local price = MatValue(mid, live)
		if price then
			priced = true
			local f = DepthFactor(qty * planned, MatDepth(mid, live))
			value = value + qty * price * f
			deposits = deposits + qty * DepositLoss(mid)
			if b then
				-- each step as the change it makes, so that the lines add up to the value
				local low, capped, sold = MatParts(mid, live)
				local base = (tbl and tbl[mid] or 0) * low
				b.table, b.own = b.table + base, b.own + qty * low - base
				b.usual, b.sold = b.usual + qty * (capped - low), b.sold + qty * (sold - capped)
				b.depth = b.depth + qty * price * (f - 1)
			end
		end
	end
	if not priced then return nil end
	local net = max(value * AH_CUT - deposits, 0)
	if b then
		b.cut, b.deposit, b.net = -value * (1 - AH_CUT), -deposits, net
		if not tbl then b.table, b.own = b.own, 0 end -- your own results only: they are the start
	end
	return net, b
end

-- What disenchanting one of these items brings, or nil (see DeValue).
local function DisenchantValue(item, live, planned)
	return (DeValue(item, live, planned))
end

-- The value of DisenchantValue as steps, for the tooltip (nil when there is none):
-- { table = materials at the current low (the table's, or your own results without a table),
--   own = change by blending in your own n disenchants (the table counting as w),
--   usual, sold, depth, cut, deposit = the changes of each step (0 or below; deposits include
--   relisting what does not sell),
--   net = the value, planned = items the depth step assumed }
function ns.DeBreakdown(item, live, planned)
	local _, b = DeValue(item, live, planned, true)
	return b
end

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
ns.UnitDeposit = MatDeposit -- one unit, the Sell tab's duration (Craft.lua: the vendor level of a product; Sell.lua)
