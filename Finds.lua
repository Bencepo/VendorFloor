-- VendorFloor: Finds: candidates from the browse, the list of confirmed finds, watch list and hot items.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local AH = C_AuctionHouse
local GetItemInfo = ns.GetItemInfo
local floor, min, max = math.floor, math.min, math.max
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)
-- from Core.lua
local FULL_COOLDOWN, L, Money, NO_OFFER_KEEP, Print = ns.FULL_COOLDOWN, ns.L, ns.Money, ns.NO_OFFER_KEEP, ns.Print
local SetStatus, deals, noOffer, order, pendingInfo, queue = ns.BuyStatus, ns.deals, ns.noOffer, ns.order, ns.pendingInfo, ns.queue
local queued, scan = ns.queued, ns.scan

---------------------------------------------------------------------------
-- Finds
---------------------------------------------------------------------------

-- One price key per item (round 17, Ben: plain items had two price keys). The game's item key of a
-- plain item carries its item level only once the item's data is loaded ("12363:0:0:0" and
-- "12363:60:0:0" are the same Thorium Bar), so every key of an item that is no weapon or armour,
-- has no suffix and no battle pet, is written and read with level 0. Weapons and armour keep their
-- level: one item ID can be on sale at several levels (random suffixes, Variants.lua). The item
-- class is read from the client's item table (GetItemInfoInstant needs no loaded data), cached.
-- An item the client does not know keeps its key as it is (nothing is merged on a guess).
local keepsLevel = {} -- itemID -> true (weapon or armour, or unknown to the client) / false
local function KeepsLevel(id)
	local g = keepsLevel[id]
	if g == nil then
		local classID = C_Item and C_Item.GetItemInfoInstant and select(6, C_Item.GetItemInfoInstant(id))
		if classID == nil then return true end -- unknown to the client: kept, asked again next time
		g = classID == 2 or classID == 4
		keepsLevel[id] = g
	end
	return g
end
ns.KeepsLevel = KeepsLevel

-- Finds of the disenchant tab get their own keys, so one item can be in two tabs.
local function DealKey(key, mode)
	local id, level, suffix, pet = key.itemID or 0, key.itemLevel or 0, key.itemSuffix or 0, key.battlePetSpeciesID or 0
	if level ~= 0 and suffix == 0 and pet == 0 and not KeepsLevel(id) then level = 0 end
	local k = id .. ":" .. level .. ":" .. suffix .. ":" .. pet
	if mode and mode ~= "vendor" then k = mode .. "|" .. k end
	return k
end

-- A price key as text ("12363:60:0:0", also "flips|12363:60:0:0") in the one form DealKey writes.
-- Anything else comes back unchanged.
function ns.NormKey(pk)
	if type(pk) ~= "string" then return pk end
	local mode, id, level, rest = pk:match("^(%a*|?)(%d+):(%-?%d+):(0:0)$")
	if not id or level == "0" or KeepsLevel(tonumber(id)) then return pk end
	return mode .. id .. ":0:" .. rest
end

-- Disenchant finds are grouped by item: every level and suffix of an item disenchants
-- the same. The variants (their auction keys, cheapest first) are tried one by one.
local function GroupKey(key, mode)
	if mode == "de" then return "de|" .. (key.itemID or 0) end
	return DealKey(key, mode)
end

-- Items that are no flips (#95), whatever their price. Returns the rule that drops the item (nil:
-- none) and, for an item you may carry only a few of, how many more you may carry.
--   "grey"       poor items, unless Settings > Market Flips > "Grey items" is on: thin markets
--   "soulbound"  soulbound on pickup; "quest": starts a quest, or a quest item
--   "unique"     Unique: you may carry only one, so a buy of several fails after the first
--   "carried"    Unique (N): you carry N already
-- Unique-Equipped items stay flips: you may carry many and equip one.
-- key: price key, auction key or item ID.
local carryInfo = {} -- item ID -> { limit, quest }, read once per session from the tooltip
local carryPatterns -- "Unique (%d)" and "Unique: %s (%d)" (ITEM_UNIQUE_MULTIPLE, ITEM_LIMIT_CATEGORY) as patterns

local function CarryPattern(fmt)
	if type(fmt) ~= "string" then return nil end
	fmt = fmt:gsub("([%(%)%.%-%+%*%?%[%]%^%$])", "%%%1"):gsub("%%d", "(%%d+)"):gsub("%%s", ".-")
	return "^" .. fmt .. "$"
end

-- The tooltip decides once it is loaded: it tells a carry limit ("Unique", "Unique (N)", "Unique:
-- name (N)") from an equip limit ("Unique-Equipped ..."). Until then C_Item.GetItemUniquenessByID
-- stands in, not kept, so the tooltip is asked again next time.
local function ReadCarry(id)
	local c = carryInfo[id]
	if c then return c end
	c = {}
	local TI = C_TooltipInfo
	local ok, data = false, nil
	if TI and TI.GetItemByID then ok, data = pcall(TI.GetItemByID, id) end
	if not (ok and type(data) == "table" and type(data.lines) == "table" and #data.lines > 0) then
		local CI = C_Item
		if CI and CI.GetItemUniquenessByID then
			local got, isUnique = pcall(CI.GetItemUniquenessByID, id)
			if got and isUnique == true then c.limit = 1 end
		end
		return c
	end
	if not carryPatterns then
		carryPatterns = {}
		carryPatterns[#carryPatterns + 1] = CarryPattern(ITEM_UNIQUE_MULTIPLE)
		carryPatterns[#carryPatterns + 1] = CarryPattern(ITEM_LIMIT_CATEGORY)
	end
	for _, line in ipairs(data.lines) do
		local text = line.leftText
		if type(text) == "string" and not (issecretvalue and issecretvalue(text)) then
			if text == ITEM_UNIQUE then
				c.limit = 1
			elseif text == ITEM_STARTS_QUEST then
				c.quest = true
			else
				for _, pattern in ipairs(carryPatterns) do
					local n = tonumber(text:match(pattern))
					if n and n > 0 then c.limit = n break end
				end
			end
		end
	end
	carryInfo[id] = c
	return c
end

local function Owned(id)
	local count = C_Item and C_Item.GetItemCount
	if type(count) ~= "function" then return 0 end
	local ok, n = pcall(count, id, true)
	return ok and type(n) == "number" and n or 0
end

local function FlipBlock(key)
	local id = key
	if type(key) == "table" then id = key.itemID elseif type(key) == "string" then id = tonumber(key:match("^(%d+)")) end
	if type(id) ~= "number" then return nil end
	local name, _, quality, _, _, _, _, _, _, _, _, classID, _, bindType = GetItemInfo(id)
	if not name then return nil end
	if quality == 0 and not (db and type(db.marketSettings) == "table" and db.marketSettings.greyItems) then return "grey" end
	if bindType == 1 then return "soulbound" end
	if bindType == 4 or classID == 12 then return "quest" end
	local c = ReadCarry(id)
	if c.quest then return "quest" end
	if c.limit == 1 then return "unique" end
	if c.limit then
		local left = c.limit - Owned(id)
		if left <= 0 then return "carried" end
		return nil, left
	end
	return nil
end
ns.FlipBlock = FlipBlock

-- The text of a rule that keeps a listing from being a flip (Market:PlanFlip, FlipBlock).
function ns.FlipWhyText(why)
	if why == "days" then return L["too few days of price history"] end
	if why == "discount" then return L["not far enough below the market value"] end
	if why == "net" then return L["too little net profit"] end
	if why == "level" then return L["no price level far enough above it"] end
	if why == "listings" then return L["too few auctions by other players"] end
	if why == "volume" then return L["too few sell a day"] end
	if why == "stale" then return L["most of the listing lies below the market value, which is probably out of date"] end
	if why == "grey" then return L["grey quality"] end
	if why == "soulbound" then return L["soulbound on pickup"] end
	if why == "quest" then return L["starts a quest or quest item"] end
	if why == "unique" then return L["unique"] end
	if why == "carried" then return L["you carry as many as you may"] end
	return nil
end

-- Market Flips (MarketHistory.lua): the flip check of a price key (or auction key) at a unit
-- price, or nil without history. Its fields: qualifying, marketValue, netValue, netProfit, ...
function ns.Flip(key, unit)
	if not (ns.Market and db and key and type(unit) == "number") or not ns.FlipsOn() then return nil end
	if type(key) == "table" then key = DealKey(key) end
	return ns.Market:EvaluateFlip(db, key, unit, nil, ns.FlipStats(key)) -- own history, else Auctionator's price (Prices.lua)
end

-- The flip plan of a whole listing of one item (Market:PlanFlip: the next price level), or nil
-- with flips off and without a market value; a plan with ok false and the rule for items that
-- are no flips (FlipBlock). A limited item's plan holds at most what you may still carry.
-- list: { { unit price, units, own }, ... }
function ns.FlipPlan(key, list)
	if not (ns.Market and db and key) or not ns.FlipsOn() then return nil end
	local why, cap = FlipBlock(key)
	if why then return { ok = false, why = why, units = 0, cost = 0 } end
	if type(key) == "table" then key = DealKey(key) end
	local stats = ns.FlipStats(key)
	if not (stats and stats.ready) then return nil end
	return ns.FlipPlanWith(key, stats, list, cap)
end

-- The kind of an item for the units to buy (round 20, Market:FlipQty): "recipe" (item class 9),
-- "gear" (weapons, armour), "single" (does not stack, or no item info yet) or "stack".
function ns.FlipKind(id)
	if type(id) ~= "number" then return "single" end
	local name, _, _, _, _, _, _, stack, _, _, _, classID = GetItemInfo(id)
	if not name then return "single" end
	if classID == 9 then return "recipe" end
	if classID == 2 or classID == 4 then return "gear" end
	if not (type(stack) == "number" and stack > 1) then return "single" end
	return "stack"
end

-- The flip plan of a listing with ready stats (ns.FlipPlan, the full scan): the volume (#95) and
-- what is known of the item decide how many units to buy (round 20, plan.qty).
function ns.FlipPlanWith(pk, stats, list, cap)
	if type(pk) == "table" then pk = DealKey(pk) end
	local volume, perDay, source = ns.FlipVolume(pk)
	local listed, unitDays = ns.Market:ListedPerDay(db, pk)
	local o = { kind = ns.FlipKind(tonumber(tostring(pk):match("^(%d+)"))), perDay = perDay, source = source,
		listed = listed, unitDays = unitDays or 0 }
	local plan = ns.Market:PlanFlip(db, stats, list, cap, volume, o)
	plan.perDay, plan.volumeSource = perDay, source
	return plan
end

-- The volume cap of Market Flips (#95): how many units the market takes in the days of
-- Settings > Market Flips. Per day: your own sales of the item (ns.SoldPerDay) when you sell
-- some, else a share (Market.VOLUME_SHARE) of the units other players list on a day, the median
-- of the history. Returns the units, the units per day and the source ("sales" or "listed"),
-- or nil before anything is known.
function ns.FlipVolume(pk)
	if not (ns.Market and db and pk) then return nil end
	if type(pk) == "table" then pk = DealKey(pk) end
	local id = tonumber(tostring(pk):match("^(%d+)"))
	local perDay, source = id and ns.SoldPerDay and ns.SoldPerDay(id), "sales"
	if not (type(perDay) == "number" and perDay > 0) then
		local listed = ns.Market:ListedPerDay(db, pk)
		perDay, source = listed and listed * ns.Market.VOLUME_SHARE, "listed"
	end
	if not (perDay and perDay > 0) then return nil end
	return max(1, floor(perDay * ns.Market:VolumeDays(db))), perDay, source
end

-- Market Flips switched on (Settings > Market Flips). Off, VendorFloor is the plain vendor
-- sniper: no flip checks while scanning, no price history, no Market Flips tab.
function ns.FlipsOn()
	return not (db and type(db.marketSettings) == "table" and db.marketSettings.enabled == false)
end

-- Zero-allocation flip check: returns qualifying, netValue, netProfit, discountPct.
function ns.FlipFast(key, unit)
	if not (ns.Market and db and key and type(unit) == "number") or not ns.FlipsOn() then return false end
	local pk = type(key) == "table" and DealKey(key) or key
	local stats = ns.FlipStats(pk)
	if not (stats and stats.ready) then return false end
	local qualifying, netValue, netProfit, discountPct, why = ns.Market:JudgeFlipFast(db, stats, unit)
	-- the item's rules only for a price that passes: the browse reads thousands of items (tooltips)
	if qualifying then
		local block = FlipBlock(key)
		if block then return false, netValue, netProfit, discountPct, block end
	end
	return qualifying, netValue, netProfit, discountPct, why
end

-- The breakdown of a flip (#95): market value, next price level, the rules that keep or drop it
-- and where the market value comes from. add(text, r, g, b) per line. For a flip find's tooltip
-- and the item check (ns.SearchFlip); d.price is the unit price looked at. false: no market value.
function ns.FlipLines(d, add)
	local r = d and d.price and ns.Flip(d.pk or d.key, d.price)
	if not (r and r.ready) then return false end
	if (r.discountPct or 0) >= 0.5 then
		-- sells at the next price level when that lies below the market value
		local sells = d.flipResale and ns.Market:NetValue(d.flipResale) or r.netValue
		add(L["Market value %s, %d%% below it. Sells for about %s after the 5%% cut."]:format(
			Money(r.marketValue), floor(r.discountPct + 0.5), Money(sells)), 0.88, 0.66, 0.23)
	else
		add(L["Market value %s. The cheapest auction, %s, is not below it."]:format(Money(r.marketValue), Money(d.price)), 0.88, 0.66, 0.23)
	end
	if d.flipNext then
		add(L["Next price level on the auction house: %s. Counted at %s, the lower of it and the market value."]:format(
			Money(d.flipNext), Money(d.flipResale or d.flipNext)), 0.88, 0.66, 0.23)
	end
	if r.trend and r.windowValue then
		add(L["Prices are falling: the market value is the median of the last %d days, below the median of the whole window (%s)."]:format(
			ns.Market.TREND_DAYS, Money(r.windowValue)), 1, 0.82, 0)
	end
	if d.flipQty then
		ns.FlipQtyLines(d.flipQty, add)
	elseif d.flipPerDay then
		add(L["Sells about %s a day (%s): at most %d units count, what sells in %d days."]:format(
			d.flipPerDay >= 10 and tostring(floor(d.flipPerDay + 0.5)) or ("%.1f"):format(d.flipPerDay),
			d.flipVolumeSource == "sales" and L["your own sales"] or L["10% of the units listed on a day"],
			d.flipUnits or 0, ns.Market:VolumeDays(db)), 0.88, 0.66, 0.23)
	end
	local cfg = db.marketSettings or {}
	add(L["Kept by: at least %d days of price history, %d auctions by other players, %d%% below the price it sells at, %s net profit per unit."]:format(
		ns.Market:MinDays(db), ns.Market:MinListings(db), cfg.minDiscountPct or 30, Money(cfg.minNetProfit or 5000)), 0.7, 0.7, 0.7)
	add(cfg.greyItems and L["Dropped by: soulbound on pickup, starts a quest or quest item, unique."]
		or L["Dropped by: grey quality, soulbound on pickup, starts a quest or quest item, unique."], 0.7, 0.7, 0.7)
	if d.flipCap then
		add(L["Carry limit: you may carry %d more, so at most that many count."]:format(d.flipCap), 1, 0.55, 0.4)
	end
	if r.source == "Auctionator" then
		add(L["Market value from Auctionator's latest price: VendorFloor has no price history of this item yet, so it makes no flips on its own."], 0.7, 0.7, 0.7)
	elseif r.source == "AuctionatorHistory" then
		add(L["Market value from Auctionator's price history: median of its daily lows, %d days (confidence: %s)."]:format(r.days,
			L[r.confidence or "Low"]), 0.7, 0.7, 0.7)
	else
		add(L["Price history: %d days, %d readings (confidence: %s)."]:format(r.days, r.scans,
			L[d.flipQty and d.flipQty.confidence or r.confidence or "Low"]), 0.7, 0.7, 0.7)
	end
	return true
end

-- The reasons for the units of a flip (round 20, Market:FlipQty) as tooltip lines: how many of
-- the cheap units to buy and why, a thin market, a listing mostly below the market value.
function ns.FlipQtyLines(q, add)
	local function per(v) return v >= 10 and tostring(floor(v + 0.5)) or ("%.1f"):format(v) end
	local gold, warn = { 0.88, 0.66, 0.23 }, { 1, 0.55, 0.4 }
	if (q.want or 0) > 0 then
		local text
		if q.rule == "recipe" then
			text = L["Buy %d of %d: recipes rarely sell more than one."]:format(q.want, q.cheap)
		elseif q.rule == "gear" then
			text = L["Buy %d of %d: gear rarely sells more than one."]:format(q.want, q.cheap)
		elseif q.rule == "single" then
			text = L["Buy %d of %d: items that do not stack rarely sell more than one."]:format(q.want, q.cheap)
		elseif q.perDay then
			text = L["Buy %d of %d: the market takes about %s a day (%s), %d-day window."]:format(q.want, q.cheap,
				per(q.perDay), q.source == "sales" and L["your own sales"] or L["10% of the units listed on a day"], q.days)
		else
			text = L["Buy %d of %d: no sales known yet."]:format(q.want, q.cheap)
		end
		add(text, gold[1], gold[2], gold[3])
	end
	if q.thin == "days" then
		add(L["Thin market: only %d days of listing counts, so at most 1."]:format(q.unitDays or 0), warn[1], warn[2], warn[3])
	elseif q.thin == "listed" then
		add(L["Thin market: about %d units listed a day, so at most 1."]:format(floor(q.listed or 0)), warn[1], warn[2], warn[3])
	end
	if q.stale then
		add(L["Cheap units %d of %d listed: the market value may be out of date."]:format(q.cheap, q.supply), warn[1], warn[2], warn[3])
		if q.stale == "half" then
			add(L["So only half of them, and the confidence is one step lower."], warn[1], warn[2], warn[3])
		else
			add(L["Too many of them: no flip."], warn[1], warn[2], warn[3])
		end
	end
end

-- The result of an item check (ns.SearchFlip) as lines { text, r, g, b }, the verdict first.
-- kind: "flip" (listed as a find), "none" (auctions, but no flip), "empty" (no auctions),
-- "history" (no market value yet) or "block" (an item that is never a flip, d.flipWhy).
function ns.FlipSearchLines(d, kind)
	local lines = {}
	local function add(text, r, g, b) lines[#lines + 1] = { text, r or 1, g or 1, b or 1 } end
	if kind == "flip" then
		add(L["Flip: %d× at up to %s, net profit %s in all. It is on the Market Flips tab unless your filters hide it."]:format(
			d.count or 0, Money(d.flipMax or d.price or 0), Money(d.profit or 0)), 0.25, 1, 0.25)
	elseif kind == "empty" then
		add(L["No flip: no auctions with a buyout right now."], 1, 0.35, 0.35)
		return lines
	elseif kind == "history" then
		local stats = ns.FlipStats(d.pk)
		add(L["No flip: no market value yet. It needs %d days of price history and has %d."]:format(
			ns.Market:MinDays(db), stats and stats.days or 0), 1, 0.35, 0.35)
		return lines
	else
		add(L["No flip: %s."]:format(ns.FlipWhyText(d.flipWhy) or L["no auction to buy"]), 1, 0.35, 0.35)
		if kind == "block" then return lines end
		if d.flipFlat then add(L["The whole listing sits at one price: there is no higher price level to sell at."], 1, 0.82, 0) end
	end
	ns.FlipLines(d, add)
	return lines
end

local function AddVariant(d, key, price)
	d.variants = d.variants or {}
	local dk = DealKey(key)
	for _, v in ipairs(d.variants) do
		if v.dk == dk then
			if price >= v.price then return end
			v.price = price
			if v == d.variants[1] or price >= d.variants[1].price then return end
			table.sort(d.variants, ns.CmpVariantPrice)
			d.key, d.vi, d.triedPlain = d.variants[1].key, 1, nil
			return
		end
	end
	d.variants[#d.variants + 1] = { dk = dk, key = key, price = price }
	table.sort(d.variants, ns.CmpVariantPrice)
	d.key, d.vi, d.triedPlain = d.variants[1].key, 1, nil
end

-- The next variant of a grouped find to search, after the current one had nothing.
local function NextVariant(d)
	if not (d.variants and (d.vi or 1) < #d.variants) then return false end
	d.vi = (d.vi or 1) + 1
	d.key, d.triedPlain = d.variants[d.vi].key, nil
	return true
end

-- The current finds are kept in the saved variables after every change (full scan, quick
-- scan, check, purchase), so the next visit starts with what is really still there.
-- Many changes come in quick succession (every confirmed check): they are only marked here and
-- written by ns.FlushFinds (Tick, at most every 2 seconds; closing the auction house; logout).
local function SaveFinds()
	ns.findsDirty = true
end

function ns.FlushFinds()
	if not ns.findsDirty then return end
	ns.findsDirty, ns.findsAt = false, GetTime()
	if not (db and ns.ahOpen) then return end
	local keep = {}
	for _, g in ipairs(order) do
		keep[#keep + 1] = { k = g.k, pk = g.pk, key = g.key, plainKey = g.plainKey, id = g.id, vendor = g.vendor, price = g.price,
			count = g.count, profit = g.profit, listed = g.listed, name = g.name, link = g.link, icon = g.icon,
			mode = g.mode, commodity = g.commodity, variants = g.variants, vi = 1 }
	end
	db.lastFinds = { at = time(), list = keep }
end

local function RemoveDeal(d, noSave)
	d.dropped = true
	deals[d.k] = nil
	for i = #order, 1, -1 do
		if order[i] == d then table.remove(order, i) end
	end
	if ns.selected == d then ns.selected = nil end
	if not noSave then SaveFinds() end
end

-- Best total profit first.
local function SortDeals()
	table.sort(order, ns.CmpDealProfit)
end

-- Vendor price per unit; nil while the item data is still loading.
-- Items a merchant refuses although the game reports a sell price (#56). Learned at the
-- merchant ("The merchant doesn't want that item.", saved in db.noVendor) and read from the
-- item tooltip where it says "No sell price". Checked only for items with a sell price.
-- Items known to be refused although they have a sell price and no "No sell price" line:
-- caught before anyone buys them (#65).
local KNOWN_NO_VENDOR = {
	[5530] = true, -- Blinding Powder
}
local tooltipNoSell = {} -- item ID -> true/false, once per session
-- own: without other players' shared refusals (the Sell button lets the merchant decide).
local function NoVendor(id, own)
	id = tonumber(id) or (type(id) == "string" and tonumber(id:match("item:(%d+)")))
	if not id then return false end
	if KNOWN_NO_VENDOR[id] then return true end
	if db and db.noVendor and db.noVendor[id] then return true end
	-- refused at a merchant by other VendorFloor players (price sharing in game, #65)
	if not own and ns.PeerNoVendor and ns.PeerNoVendor(id) then return true end
	local known = tooltipNoSell[id]
	if known ~= nil then return known end
	local TI = C_TooltipInfo
	if not (TI and TI.GetItemByID and type(ITEM_UNSELLABLE) == "string") then return false end
	local ok, data = pcall(TI.GetItemByID, id)
	if not (ok and type(data) == "table" and type(data.lines) == "table" and #data.lines > 0) then return false end
	local found = false
	for _, line in ipairs(data.lines) do
		local text = line.leftText
		if text ~= nil and not (issecretvalue and issecretvalue(text)) and text == ITEM_UNSELLABLE then
			found = true
			break
		end
	end
	tooltipNoSell[id] = found
	return found
end

-- price (optional, a browse price): an item at or above its sell price cannot be a vendor find,
-- so its tooltip is not read (the browse reads thousands of items).
local function VendorPrice(item, price)
	local name, link, _, _, _, _, _, _, _, icon, sell = GetItemInfo(item)
	if not name then return nil end
	sell = sell or 0
	if sell > 0 and not (price and price >= sell) and NoVendor(item) then sell = 0 end
	return sell, name, link, icon
end

-- Units per auction, capped at the item's stack size. Some auction house versions report
-- grouped or listed counts for single items (a bag "830×" for one buyout), which turned
-- one auction above the vendor price into hundreds of fake units below it.
-- Item classes that never stack (bags, weapons, armour, recipes, battle pets): their stack size is
-- 1 also while the item data has not loaded yet.
local SINGLE_CLASS = { [1] = true, [2] = true, [4] = true, [9] = true, [17] = true }

-- The stack size of an item (1 for a class that never stacks), nil when unknown.
local function StackOf(item)
	local stack = select(8, GetItemInfo(item))
	if type(stack) == "number" and stack > 0 then return stack end
	local classID = C_Item and C_Item.GetItemInfoInstant and select(6, C_Item.GetItemInfoInstant(item))
	if classID and SINGLE_CLASS[classID] then return 1 end
	return nil
end

local function Units(item, quantity)
	quantity = max(floor(quantity or 1), 1)
	local stack = StackOf(item)
	if stack and quantity > stack then quantity = stack end
	return quantity
end

-- Your own auctions never count as an offer of others (Ben, Dec 26). A search result listed only by
-- another character of your account:
function ns.AccountOnly(info)
	return info.containsAccountItem == true and info.containsOwnerItem ~= true and (tonumber(info.totalNumberOfOwners) or 1) <= 1
end

-- How many units of a commodity search result are yours, your other characters' included.
function ns.OwnUnits(info)
	if ns.AccountOnly(info) then return info.quantity or 0 end
	return info.numOwnerItems or (info.containsOwnerItem and info.quantity) or 0
end

-- One item (not commodity) search result in units (round 18, Ben: Green Silk Pack showed "24,
-- 66s 98c, 2s 79c each"): Forever groups equal auctions of an item that does not stack into one row,
-- quantity = the number of auctions, buyoutAmount = the price of one of them. Only a real stack
-- (stack size above 1) divides its buyout. Returns the price per unit, the units listed and the
-- units one purchase (PlaceBid on that row) brings.
local function ItemResultUnit(item, buyout, quantity)
	quantity = max(floor(tonumber(quantity) or 1), 1)
	local per = Units(item, quantity)
	return buyout / per, quantity, per
end

local function IsIgnored(itemID)
	return db.ignore and db.ignore[itemID] and true or false
end

-- The minimums of each kind of find (Ben, Dec 27: set for each kind on its own): the profit per unit
-- (copper), in percent, and net per find (copper), 0 = off. The names are the saved keys; vendor
-- keeps the ones that once counted for every kind. Market Flips keep unit and pct with their other
-- settings (pct: the discount below the market value). A craft's find is one craft, its unit one of
-- the items it makes.
ns.MIN_ORDER = { "vendor", "de", "flips", "craft" }
ns.MINS = {
	vendor = { unit = "minProfit", pct = "minPercent", net = "minNet" },
	de = { unit = "deMinProfit", pct = "deMargin", net = "deMinNet" },
	flips = { unit = "minNetProfit", pct = "minDiscountPct", net = "flipMinNet", market = true },
	craft = { unit = "craftMinProfit", pct = "craftMinPercent", net = "craftMinNet" },
	big = { unit = "bigProfit" }, -- from which profit a find is a big one (BigFind.lua)
}

local function MinPlace(mode, what)
	local kind = ns.MINS[mode or "vendor"] or ns.MINS.vendor
	if kind.market and what ~= "net" then
		return type(db.marketSettings) == "table" and db.marketSettings or nil, kind[what]
	end
	return db, kind[what]
end

function ns.GetMin(mode, what)
	local at, key = MinPlace(mode, what)
	return at and tonumber(at[key]) or 0
end

-- Once: the minimums that counted for every kind become the start values of each kind, so the
-- lists stay as they were.
function ns.SplitMins()
	if db.minsSplit then return end
	db.minsSplit = true
	db.deMinProfit, db.deMinNet = db.minProfit, db.minNet
	db.deMargin = max(db.deMargin or 0, db.minPercent or 0)
	db.flipMinNet = db.minNet
	-- crafting compared the profit of a whole craft
	db.craftMinProfit, db.craftMinPercent, db.craftMinNet = 0, 0, db.minProfit
end

-- Once (2.1, Ben, Dec 28: "are there still things in the background that have to go?"): the Snipe page shows
-- one minimum per kind, the profit per unit. The others filtered on unseen: percent, net per find and profit
-- per bag slot are off for vendor and disenchant finds. Disenchanting is an estimate and keeps a fixed margin
-- (ns.DE_MARGIN), said in the field's tooltip. Crafting and "Everything else" keep all of theirs.
ns.DE_MARGIN = 10
function ns.DropHiddenMins()
	if db.minsOne then return end
	db.minsOne = true
	db.minPercent, db.minNet, db.deMinNet, db.minSlot, db.minSlotSilver = 0, 0, 0, 0, 0
	db.deMargin = ns.DE_MARGIN
end

-- Is buying at unit worth it against target (what one unit brings)? The minimum per unit,
-- the minimum in percent of the price and, with count, the minimum for the whole auction
-- (one auction takes one bag slot). Per unit and percent are those of the kind of find (mode).
local function Worth(target, unit, count, mode)
	local gain = target - unit
	if unit < 1 or gain < max(ns.GetMin(mode, "unit"), 1) then return false end
	local pct = ns.GetMin(mode, "pct")
	if pct > 0 and gain / unit * 100 < pct then return false end
	if count and (db.minSlot or 0) > 0 and gain * count < db.minSlot then return false end
	return true
end
ns.Worth = Worth

-- Worth it for this find: watchlist finds only need to stay within your price limit, the one
-- on the watchlist now (the item may have left it or got a lower limit since it was found).
function ns.Fits(d, target, unit, count)
	if d and d.mode == "wish" then
		local want = db.wishlist and db.wishlist[d.id]
		return want ~= nil and unit >= 1 and unit <= min(target, want.max or 0)
	end
	if d and d.mode == "flips" then
		-- a checked listing: up to the dearest auction below the next price level (#95)
		if d.flipMax then return unit <= d.flipMax end
		return ns.FlipFast(d.pk or d.key, unit) and true or false
	end
	return Worth(target, unit, count, d and d.mode)
end

-- Max price per purchase (settings): nil when off.
function ns.PriceCap()
	local cap = db and db.maxPrice or 0
	return cap > 0 and cap or nil
end

-- Does the cheapest purchase of this find cost more than the max price? Stackable goods can
-- be bought unit by unit, so their unit price counts; single items cost their whole buyout
-- (known after a check, else the unit price as the lowest it can be).
function ns.OverCap(d)
	local cap = ns.PriceCap()
	if not (cap and d and d.price) then return false end
	local cost = d.price
	if not d.commodity and d.best and d.best.buyout then cost = d.best.buyout end
	return cost > cap
end

-- Steps of the two sliders in the settings (copper; units). 0: off.
ns.MAX_PRICE_STEPS = { 0, 1000, 2000, 5000, 10000, 20000, 50000, 100000, 200000, 500000, 1000000, 2000000, 5000000, 10000000 }
ns.MAX_UNIT_STEPS = { 0, 1, 2, 5, 10, 20, 50, 100, 200, 500, 1000 }

-- Index of the step closest to v (for the sliders), 0-based.
function ns.StepIndex(steps, v)
	local best, bestDiff = 0, math.huge
	for i, s in ipairs(steps) do
		local diff = math.abs(s - (v or 0))
		if diff < bestDiff then best, bestDiff = i - 1, diff end
	end
	return best
end

-- Spending limit and free bag slots (settings). Purchases arrive by mail: the slots they
-- will take count from the purchase on until the mailbox has been visited.
function ns.Budget(money)
	local limit = (db.spendLimit or 0) * 10000
	if limit <= 0 then return money end
	return max(0, min(money, limit - (ns.session and ns.session.allSpent or 0)))
end

function ns.FreeSlots()
	local free = 0
	local get = C_Container and C_Container.GetContainerNumFreeSlots
	if not get then return nil end
	for _, bag in ipairs(ns.BAGS or { 0, 1, 2, 3, 4 }) do free = free + (get(bag) or 0) end
	return free - (ns.mailSlots or 0)
end

-- nil when the purchase may go ahead, else the reason why not.
function ns.Guard(cost, slots)
	local cap = ns.PriceCap()
	if cap and cost > cap then
		return L["Above your max price per purchase (%s). Change it in the settings."]:format(Money(cap))
	end
	if (db.spendLimit or 0) > 0 and cost > ns.Budget(cost) then
		return L["Spending limit of this session reached (%s). Change it in the settings."]:format(Money(db.spendLimit * 10000))
	end
	local free = (db.keepSlots or 0) > 0 and ns.FreeSlots()
	if free and free - (slots or 1) < db.keepSlots then
		return L["Bags almost full: %d slots free (purchases in the mail counted), %d to keep free."]:format(max(free, 0), db.keepSlots)
	end
end

-- Bag slots an amount of an item takes.
function ns.SlotsFor(item, qty)
	local stack = select(8, GetItemInfo(item)) or 1
	return math.ceil(max(qty or 1, 1) / max(stack, 1))
end

local function IsGear(item)
	local equipLoc = select(9, GetItemInfo(item))
	return equipLoc ~= nil and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE"
end

-- Watch list: items that were found below the vendor price, with how often. Quick rounds
-- check the most frequent of them one by one instead of reading the whole item list.
local function Watch(itemID)
	if not itemID or IsGear(itemID) then return end
	db.watch = db.watch or {}
	local w = db.watch[itemID] or { hits = 0 }
	w.hits, w.last = w.hits + 1, time()
	db.watch[itemID] = w
end

-- Hot items: what your purchases really earned, per item, with the auction keys bought
-- (gear differs by item level and suffix). Quick rounds check these first.
-- db.hot[itemID] = { profit = copper, buys, last = time, keys = { "level:suffix", ... } }
local function HotEntry(itemID, key, mode)
	db.hot = db.hot or {}
	local h = db.hot[itemID] or { profit = 0, buys = 0, keys = {} }
	h.last, h.mode = time(), mode or h.mode
	if key then
		local ks = (key.itemLevel or 0) .. ":" .. (key.itemSuffix or 0)
		local known = false
		for _, k in ipairs(h.keys) do known = known or k == ks end
		if not known then
			table.insert(h.keys, 1, ks)
			h.keys[4] = nil -- the three variants seen last
		end
	end
	db.hot[itemID] = h
	return h
end

function ns.LearnBuy(itemID, key, cost, value, mode)
	if not itemID or mode == "wish" or mode == "flips" then return end -- quick rounds cannot check flips
	local h = HotEntry(itemID, key, mode)
	h.profit, h.buys = h.profit + max((value or 0) - (cost or 0), 0), h.buys + 1
end

-- Finds teach more than purchases: an item found often, and above all one whose find is
-- gone again within two minutes (someone else bought it), is where the big profits are.
-- kind "found": a new find; "gone": a find vanished without your purchase.
function ns.LearnFind(d, kind)
	if not (d and d.id) or d.mode == "wish" or d.mode == "flips" then return end
	local h = HotEntry(d.id, d.key, d.mode or "vendor")
	if kind == "found" then
		if ns.ShareFind then ns.ShareFind(d.id) end
		h.finds = (h.finds or 0) + 1
		h.findProfit = (h.findProfit or 0) + max(d.profit or ((d.vendor or 0) - (d.price or 0)), 0)
	elseif kind == "gone" and d.foundAt and GetTime() - d.foundAt < 120 then
		h.fast = (h.fast or 0) + 1
	end
end

-- Weight of a hot item: what you earned (gold, purchases), how often it was found and what
-- the finds were worth, and most of all how often a find was gone within two minutes.
-- It fades over 30 days without news.
function ns.HotScore(h)
	local age = (time() - (h.last or 0)) / 86400
	if age > 30 then return 0 end
	local gold = (h.profit or 0) / 10000 * 2 + (h.findProfit or 0) / 10000
	return (gold + (h.buys or 0) + (h.finds or 0) * 0.5 + (h.fast or 0) * 3) * (1 - age / 30)
end

-- Once: the hot items are seeded from the ledger kept for the website (db.items: buys,
-- spent and vendor value per item), so the purchases made before this version count too.
-- Gear variants come from the auction prices VendorFloor saw for that item (db.lows).
function ns.SeedHot()
	if db.hotSeeded then return end
	db.hotSeeded = true
	db.hot = db.hot or {}
	local variants = {}
	for pk in pairs(db.lows or {}) do
		local id, level, suffix = tostring(pk):match("^(%d+):(%-?%d+):(%-?%d+)")
		id = tonumber(id)
		if id then
			variants[id] = variants[id] or {}
			if #variants[id] < 3 and (tonumber(level) or 0) > 0 then variants[id][#variants[id] + 1] = level .. ":" .. suffix end
		end
	end
	local now = time()
	for id, it in pairs(db.items or {}) do
		local id2 = tonumber(id)
		if id2 and (it.buys or 0) > 0 and not db.hot[id2] then
			db.hot[id2] = { profit = max((it.value or 0) - (it.spent or 0), 0), buys = it.buys, last = now,
				keys = variants[id2] or {}, mode = "vendor" }
		end
	end
end

-- Sounds the player can pick for each alert (Settings > Alerts): BencepoUI's list of game sounds
-- by SOUNDKIT name, every sound registered with LibSharedMedia (SharedMedia addons, your own files),
-- or none. A pick is "kit:NAME", "lsm:Name" or "none"; all but SharedMedia's names are translated.
function ns.SoundChoices()
	local list = _G.LibStub("BencepoUI-1.0"):SoundChoices()
	for _, e in ipairs(list) do
		if e[1]:sub(1, 4) ~= "lsm:" then e[2] = L[e[2]] end
	end
	return list
end
-- Plays a pick; fallback (a SOUNDKIT name) when the pick is gone (SharedMedia addon removed).
-- (played here, not through BencepoUI's PlaySound: the tests count this file's PlaySound calls)
function ns.PlayPick(pick, fallback, channel)
	pick = pick or ("kit:" .. fallback)
	if pick == "none" then return end
	local kind, name = pick:match("^(%a+):(.+)$")
	if kind == "lsm" then
		local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
		local file = LSM and LSM:Fetch("sound", name, true)
		if file then PlaySoundFile(file, channel or "Master") return end
		name = fallback
	end
	local id = SOUNDKIT and (SOUNDKIT[name] or SOUNDKIT[fallback])
	if id then PlaySound(id, channel or "Master") end
end

-- Sound and taskbar flash for new finds: once per round, at most once a minute.
-- Watchlist finds ("wish") have a sound, a switch and a minute of their own, so a vendor
-- alert just before never swallows the item you are waiting for.
local lastAlert = {}
-- now: a big find (BigFind.lua), played at once whatever the minute says.
local function Alert(kind, now)
	kind = kind or "find"
	local wish = kind == "wish"
	if wish and not db.wishSound then return end
	if not now and GetTime() - (lastAlert[kind] or 0) < 60 then return end
	lastAlert[kind] = GetTime()
	if wish then
		-- on the Master channel like the ready sound: heard even with game sounds turned down
		ns.PlayPick(db.wishSoundPick, "ALARM_CLOCK_WARNING_3", "Master")
	elseif db.sound then
		ns.PlayPick(db.findSoundPick, "RAID_WARNING", "SFX")
	end
	if db.flash and FlashClientIcon then FlashClientIcon() end
end

-- Short sound the moment the action button becomes clickable (Check, Buy, Get quote).
-- Quiet right after the player's own click or a tab change (they are looking at the
-- button already) and when the window has just opened.
function ns.ReadyCue(enabled)
	local vis = ns.ui and ns.ui:IsVisible() and true or false
	local was, wasVis = ns.cueReady, ns.cueVisible
	ns.cueReady, ns.cueVisible = enabled and true or false, vis
	if not enabled or was or not vis or not wasVis or not db.readySound then return end
	if GetTime() - (ns.cueClick or 0) < 2 then return end
	-- the ready-check tone on the Master channel: heard even with game sounds turned down
	ns.PlayPick(db.readySoundPick, "READY_CHECK", "Master")
end

-- Stackable goods sell at a fixed price per unit; single items can be bid-only.
-- nil when the item data is not there yet.
local function IsCommodity(key)
	local info = AH.GetItemKeyInfo and AH.GetItemKeyInfo(key)
	if info == nil then return nil end
	return info.isCommodity and true or false
end

-- Messages about a disenchant find name its disenchant value instead of the vendor price.
local function DeText(d, text)
	if d and d.mode == "de" then return (text:gsub("vendor pays %%s", "disenchanting brings about %%s")) end
	if d and d.mode == "wish" then return (text:gsub("vendor pays %%s", "your limit %%s")) end
	if d and d.mode == "flips" then return (text:gsub("vendor pays %%s", "sells for about %%s after the cut")) end
	return text
end

-- Take the find into the list and announce it.
local newFinds = {} -- new finds per tab since the last round summary

local function Confirm(d, quiet)
	if d.dropped or deals[d.k] then return end
	deals[d.k] = d
	order[#order + 1] = d
	if quiet then return end
	-- No chat line per find: the round ends with one line of counts (and the window lists them).
	local mode = d.mode or "vendor"
	if mode == "vendor" then Watch(d.id) end
	newFinds[mode] = (newFinds[mode] or 0) + 1
	d.foundAt = GetTime()
	if ns.LearnFind then ns.LearnFind(d, "found") end
end

-- Every candidate is checked against its real auctions before it is listed: an item
-- may have bid-only auctions, and for stackable goods the check counts how many units
-- lie below the vendor price. Once per round.
local function Enqueue(d)
	if d.queuedRound == scan.round then return end
	d.queuedRound = scan.round
	queue[#queue + 1] = d
end

-- A browse result as a candidate of one tab (target: what one unit brings in that tab).
local function AddCandidate(result, mode, target, id, name, link, icon)
	local key, price = result.itemKey, result.minPrice
	local k = GroupKey(key, mode)
	local d = deals[k] or queued[k]
	if not d then
		d = { k = k }
		queued[k] = d
	end
	if d.fullAt and GetTime() - d.fullAt < FULL_COOLDOWN then
		d.stale = false -- seen and counted by the last full scan: no check needed
		return
	end
	-- Checked before without a buyout below the target (bid-only auctions show their bid
	-- as the browse price): skip it until a cheaper listing appears or the entry expires.
	local skip = noOffer[k]
	if skip and price >= skip.price and GetTime() - skip.at < NO_OFFER_KEEP and not deals[k] then
		queued[k] = nil
		return
	end
	-- Listed and checked within the last 90 seconds, same cheapest price and amount listed:
	-- nothing has changed, so continuous mode does not search it again every round.
	if deals[k] and mode ~= "de" and d.checkedAt and GetTime() - d.checkedAt < 90
		and price == d.browsePrice and (result.totalQuantity or 0) == (d.listed or 0) then
		d.stale = false
		return
	end
	if mode == "de" and d.queuedRound == scan.round then
		-- another level or suffix of an item already in this round's group
		AddVariant(d, key, price)
		d.listed = (d.listed or 0) + (result.totalQuantity or 0)
		if price < (d.browsePrice or price) then d.browsePrice = price end
		return
	end
	d.browsePrice, d.mode = price, mode
	d.key, d.id, d.vendor, d.listed = key, id, target, result.totalQuantity or 0
	d.pk = DealKey(key)
	if mode == "de" then
		d.variants = nil
		AddVariant(d, key, price)
	end
	d.name, d.link, d.icon, d.stale, d.dropped = name, link, icon, false, nil
	d.commodity = IsCommodity(key) == true
	if d.commodity then
		-- Stackable goods always sell at a fixed price: listed at once with the browse price,
		-- the check later only counts the units below the target.
		d.price = price
		if not d.count then d.profit = target - price end
		Confirm(d)
	else
		-- Single items can be bid-only auctions: listed only once the check finds a buyout.
		d.price = d.price or price
	end
	Enqueue(d)
end

-- One browse result, for both auction tabs: below the vendor price and below its
-- disenchant value.
local function Evaluate(result)
	local key = result.itemKey
	local id, price = key.itemID, result.minPrice
	if IsIgnored(id) then return end
	local vendor, name, link, icon = VendorPrice(id, price)
	if vendor == nil then
		pendingInfo[id] = pendingInfo[id] or {}
		table.insert(pendingInfo[id], result)
		if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
		return
	end
	-- each tab scans for itself: the vendor tab only for vendor finds, the disenchant tab only for gear
	if scan.mode ~= "de" then
		if vendor > 0 and Worth(vendor, price) then AddCandidate(result, "vendor", vendor, id, name, link, icon) end
		return -- the watchlist and Market Flips: Buy > Groups (Ben, Dec 28)
	end
	if ns.DisenchantValue then
		local de = ns.DisenchantValue(link or id)
		if de and Worth(de, price, nil, "de") then AddCandidate(result, "de", de, id, name, link, icon) end
	end
end

local function Process(results)
	if type(results) ~= "table" then return end
	for _, result in ipairs(results) do
		local key = result.itemKey
		if key and key.itemID and result.minPrice and result.minPrice > 0 then
			scan.seen = scan.seen + 1
			Evaluate(result)
		end
	end
end

-- Set the minimum distance to the vendor price (copper per unit). The list follows at once
-- (Shown filters it); finds below the minimum stay known and come back when it is lowered.
-- typing: true while the value comes from the input field, whose text is left alone.
local function SetMinProfit(copper, typing)
	db.minProfit = max(floor(copper), 1)
	db.minProfitSilver = floor(db.minProfit / 100)
	if ns.ShowMins and not typing then ns.ShowMins() end
	SetStatus(L["Minimum profit per unit: %s"]:format(Money(db.minProfit)))
	ns.Refresh()
end

-- Set the minimum net profit of a find, all its units together (copper; 0: off). Like
-- SetMinProfit a filter on the list; typing: the value comes from the input field.
local function SetMinNet(copper, typing)
	db.minNet = max(floor(copper), 0)
	if ns.ShowMins and not typing then ns.ShowMins() end
	SetStatus(db.minNet > 0 and L["Minimum net profit: %s"]:format(Money(db.minNet)) or L["Minimum net profit: off"])
	ns.Refresh()
end

-- Set one minimum of a kind of find ("unit", "pct", "net"); a filter on the list like the two above.
function ns.SetMin(mode, what, value, typing)
	value = max(floor(value), 0)
	if what == "pct" then value = min(value, mode == "flips" and 95 or 999) end
	if (mode or "vendor") == "vendor" and what == "unit" then return SetMinProfit(value, typing) end
	local at, key = MinPlace(mode, what)
	if not at then return end
	at[key] = value
	if mode == "craft" then ns.craftDirty = true end
	if ns.ShowMins and not typing then ns.ShowMins() end
	if mode == "big" then
		SetStatus(value > 0 and L["Big finds from %s profit."]:format(Money(value)) or L["Big finds: off"])
	elseif what == "pct" then
		SetStatus(L["Minimum profit in percent: %d%%"]:format(value))
	elseif what == "net" then
		SetStatus(value > 0 and L["Minimum net profit: %s"]:format(Money(value)) or L["Minimum net profit: off"])
	else
		SetStatus(L["Minimum profit per unit: %s"]:format(Money(value)))
	end
	ns.Refresh()
end

-- Hide an item for good (right-click on a row).
local function Ignore(d)
	db.ignore = db.ignore or {}
	db.ignore[d.id] = d.name or true
	RemoveDeal(d, true)
	for i = #order, 1, -1 do
		local other = order[i]
		if other.id == d.id then RemoveDeal(other, true) end
	end
	SaveFinds()
	Print(L["Hidden: %s. Settings > Hidden brings it back."]:format(d.link or d.name or d.id))
	ns.Refresh()
end

---------------------------------------------------------------------------
-- Ledger (Trade.lua keeps it): the window's line follows every change
---------------------------------------------------------------------------

ns.OnLedgerChanged = function()
	if ns.ui and ns.LedgerLine then ns.ui.ledger:SetText(ns.LedgerLine()) end
end


-- Shared with the files loaded after this one.
ns.AddVariant = AddVariant
ns.Alert = Alert
ns.Confirm = Confirm
ns.DeText = DeText
ns.DealKey = DealKey
ns.Enqueue = Enqueue
ns.Evaluate = Evaluate
ns.GroupKey = GroupKey
ns.Ignore = Ignore
ns.IsCommodity = IsCommodity
ns.IsGear = IsGear
ns.IsIgnored = IsIgnored
ns.NoVendor = NoVendor
ns.NextVariant = NextVariant
ns.Process = Process
ns.RemoveDeal = RemoveDeal
ns.SaveFinds = SaveFinds
ns.SetMinProfit = SetMinProfit
ns.SetMinNet = SetMinNet
ns.SortDeals = SortDeals
ns.Units = Units
ns.ItemResultUnit = ItemResultUnit
ns.StackOf = StackOf
ns.VendorPrice = VendorPrice
ns.Watch = Watch
ns.Worth = Worth
ns.newFinds = newFinds
