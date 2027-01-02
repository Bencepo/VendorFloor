-- VendorFloor: Price history: daily medians, low prices, usual (market) value per price key.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local AH = C_AuctionHouse
local floor = math.floor
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)
-- from Core.lua
local MARKET_DAYS = ns.MARKET_DAYS
-- from Finds.lua
local DealKey = ns.DealKey
-- from DayPack.lua: every day table is read and written through it (a table or a packed string)
local Days = ns.Days

---------------------------------------------------------------------------
-- Prices: the usual price of an item is the median of its daily median prices
-- (last 14 days), each daily value the median unit price of all its auctions.
---------------------------------------------------------------------------

local function MedianOf(list)
	if not list[1] then return nil end
	table.sort(list)
	local n = #list
	if n % 2 == 1 then return list[(n + 1) / 2] end
	return (list[n / 2] + list[n / 2 + 1]) / 2
end

-- Single-sort summary of an auction list (own auctions left out):
-- returns weighted median (0.5), weighted low (0.1), and unweighted median (for MarketHistory).
function ns.ListingSummary(a)
	local list = ns.qScratch
	local n, total = 0, 0
	for _, x in ipairs(a) do
		if not x[3] and type(x[1]) == "number" and x[1] > 0 then
			n = n + 1
			list[n] = x
			total = total + (x[2] or 1)
		end
	end
	for i = n + 1, #list do list[i] = nil end
	if n == 0 or total == 0 then return nil, nil, nil end
	table.sort(list, ns.CmpListingPrice)
	local lowCut, medCut = total * 0.1, total * 0.5
	local run, low, med = 0, nil, nil
	for i = 1, n do
		local x = list[i]
		run = run + (x[2] or 1)
		if not low and run >= lowCut then low = x[1] end
		if run >= medCut then
			med = x[1]
			break
		end
	end
	low = low or list[n][1]
	med = med or list[n][1]
	local rawMed = (n % 2 == 1) and list[(n + 1) / 2][1] or ((list[n / 2][1] + list[n / 2 + 1][1]) / 2)
	return med, low, rawMed, total
end

-- The unit price at which share (0..1) of the listed units is reached, weighted by count,
-- own auctions left out. a: auctions { unit, count, own }. Also returns how many auctions count.
local function ListingQuantile(a, share)
	local list = ns.qScratch
	local n, total = 0, 0
	for _, x in ipairs(a) do
		if not x[3] then
			n = n + 1
			list[n] = x
			total = total + x[2]
		end
	end
	for i = n + 1, #list do list[i] = nil end
	if total == 0 then return nil, 0 end
	table.sort(list, ns.CmpListingPrice)
	local run, cut = 0, total * share
	for i = 1, n do
		local x = list[i]
		run = run + x[2]
		if run >= cut then return x[1], n end
	end
	return list[n][1], n
end

-- ListingQuantile(a, 0.5) is the median. ListingLow: what the cheapest tenth of the listed
-- units costs, the price to buy at and about the price a sale has to beat.
local function ListingLow(a) return (ListingQuantile(a, 0.1)) end

-- Day number (days since 1970) as the key of the price history: short in the saved file.
local function Today() return floor(time() / 86400) end

local matCache = {} -- itemID -> value of a disenchant material (false: none); cleared on new prices

local function StorePrice(pk, value)
	db.prices = db.prices or {}
	local h, today = db.prices[pk], Today()
	local had = Days.Get(h, today)
	value = floor(value + 0.5)
	if value ~= had then
		h = Days.Set(h, today, value)
		if not had then h = Days.Keep(h, MARKET_DAYS) end
		db.prices[pk] = h
	end
	if ns.API then ns.API.PricesChanged() end
end

-- Units listed up to the usual price (your own auctions left out; without a usual price above the
-- low, up to 10% above the low): how much the market holds near its low price. Kept for disenchant
-- materials (#84): a buy whose materials go far beyond it brings less than the low price.
local function ListingDepth(a, low, usual)
	if type(a) ~= "table" or not low then return nil end
	local top, n = math.max(low * 1.1, usual or 0), 0
	for _, x in ipairs(a) do
		if not x[3] and type(x[1]) == "number" and x[1] <= top then n = n + (x[2] or 1) end
	end
	return n
end

-- a: the listing, for the depth of a disenchant material (ns.deMatKeys, from Disenchant.lua)
local function StoreLow(pk, value, med, a)
	if not value then return end
	db.lows = db.lows or {}
	local depth = a and ns.deMatKeys and ns.deMatKeys[pk] and ListingDepth(a, value, (ns.MarketValue(pk)))
	-- (written over: a round stores some 30,000 prices, a new table for each was garbage)
	local low = db.lows[pk]
	if low then
		low[1], low[2], low[3] = floor(value + 0.5), time(), depth or nil
	else
		db.lows[pk] = { floor(value + 0.5), time(), depth or nil }
	end
	-- the lowest price of each day, for the Price history tab (History.lua)
	db.lowDays = db.lowDays or {}
	local days, today = db.lowDays[pk], Today()
	local had = Days.Get(days, today)
	if not had or value < had then
		db.lowDays[pk] = Days.Set(days, today, floor(value + 0.5), today - MARKET_DAYS + 1)
	end
	if med and ns.ShareRecord then ns.ShareRecord(pk, med, value) end
end

-- Latest low price of a price key (from the last full scan or price check), or nil.
local function LowValue(pk)
	local l = db.lows and db.lows[pk]
	if l and time() - l[2] < 3 * 86400 then return l[1] end
	return nil
end
ns.LowValue = LowValue

-- Units listed near the low price when it was recorded (disenchant materials only), or nil.
function ns.LowDepth(pk)
	local l = db.lows and db.lows[pk]
	if l and l[3] and time() - l[2] < 3 * 86400 then return l[3] end
	return nil
end

---------------------------------------------------------------------------
-- The price you would pay now (round 16, Ben: crafting costs did not add up): the cheapest
-- listing of someone else, per item ID, with the time it was seen. Written by everything that
-- reads the auction house (full scan, checks, the Buy side's searches and listings) for plain
-- items (no gear, no pets), kept 3 days, per auction house. Keyed by item ID: the game's item key
-- of a plain item carries its item level only once its data is loaded ("12359:0:0:0" and
-- "12359:50:0:0" are the same Thorium Bar), so a price key lookup could find an older price.
---------------------------------------------------------------------------
local NOW_FRESH = 3 * 86400

-- The cheapest listings of others in a list of auctions, flat: { unit1, units1, unit2, units2, ... }
-- by price, at most LADDER prices (units at one price added up). a: rows { unit, units, own } or
-- { unit = , qty = , own = units of yours }. into: a table to reuse. nil when nobody else sells.
local LADDER = 4
function ns.LadderOf(a, into)
	if type(a) ~= "table" then return nil end
	local out = into or {}
	wipe(out)
	local n = 0 -- prices kept
	for _, x in ipairs(a) do
		local unit, units
		if x.unit ~= nil then
			unit, units = x.unit, (x.qty or 1) - (x.own or 0)
		elseif not x[3] then
			unit, units = x[1], x[2] or 1
		end
		if type(unit) == "number" and unit >= 1 and type(units) == "number" and units > 0 then
			unit = floor(unit + 0.5)
			local pos = n + 1
			for i = 1, n do
				local u = out[2 * i - 1]
				if u == unit then pos = -i break end
				if unit < u then pos = i break end
			end
			if pos < 0 then
				out[-2 * pos] = out[-2 * pos] + units
			elseif pos <= LADDER then
				for i = math.min(n, LADDER - 1), pos, -1 do
					out[2 * i + 1], out[2 * i + 2] = out[2 * i - 1], out[2 * i]
				end
				out[2 * pos - 1], out[2 * pos] = unit, units
				n = math.min(n + 1, LADDER)
				out[2 * LADDER + 1], out[2 * LADDER + 2] = nil, nil
			end
		end
	end
	if n == 0 then return nil end
	return out
end

-- unit: the cheapest unit price seen; at: when (default now); a (optional): the whole list of
-- auctions it came from, so the next listings are kept too (ns.LadderOf, round 17: a single troll
-- listing is told from the price you can buy at). A newer reading always wins; a reading without
-- the list keeps the old ladder while the cheapest price is the same.
function ns.NoteLowest(itemID, unit, at, a)
	if not db or type(itemID) ~= "number" or type(unit) ~= "number" or unit < 1 then return end
	if ns.IsGearInstant and ns.IsGearInstant(itemID) then return end
	at = at or time()
	db.buyNow = type(db.buyNow) == "table" and db.buyNow or {}
	local e = db.buyNow[itemID]
	if e and (e[2] or 0) > at then return end
	unit = floor(unit + 0.5)
	-- a browse read notes every row and is read again on each page: update in place, no new table
	if type(e) ~= "table" then
		e = {}
		db.buyNow[itemID] = e
	end
	local ladder = a and ns.LadderOf(a, type(e[3]) == "table" and e[3] or nil)
	if ladder then
		e[3] = ladder
	elseif e[1] ~= unit then
		e[3] = nil
	end
	e[1], e[2] = unit, at
end

-- The cheapest unit price of others in a list of auctions { unit, count, own }, or nil.
function ns.LowestOf(a)
	local best
	for _, x in ipairs(type(a) == "table" and a or {}) do
		if not x[3] and type(x[1]) == "number" and x[1] >= 1 and (not best or x[1] < best) then best = x[1] end
	end
	return best
end

-- The cheapest listing seen in the last 3 days: unit price, when, and the next listings (the
-- flat ladder of ns.LadderOf, nil when only the cheapest price is known); nil without one.
function ns.Lowest(itemID)
	local e = db and type(db.buyNow) == "table" and db.buyNow[itemID]
	if type(e) == "table" and type(e[1]) == "number" and time() - (e[2] or 0) < NOW_FRESH then
		return e[1], e[2], type(e[3]) == "table" and e[3] or nil
	end
	return nil
end

---------------------------------------------------------------------------
-- A believable price (round 14 for the Sell side, round 17 shared with the craft product value,
-- Ben: "the same filter as for the sale price"). One set of rules in ns.Robust:
-- * robust value (R.Value): the median of the daily lows of the last 14 days, days below half of
--   that median left out; without daily lows the usual price.
-- * plausible low (R.Plausible): a low below half the robust value is a troll or mistake listing
--   and is ignored; the cheapest listing at or above that line counts instead.
-- * vendor level (R.VendorLimit): up to 10 % above the merchant price, at least the break-even on
--   it (cut and deposit): the auction house brings no more than a merchant there.
-- * reagents (R.Buyable): what you pay now is the cheapest listing, you do buy the cheap one. Only
--   a listing of a single unit below half the robust value is passed over: one unit does not
--   price a craft (most need several, and the next craft pays the normal price) and such a lone
--   unit is usually a mistake or bait that is gone before you get there. A stack below the line
--   is real supply and counts.
---------------------------------------------------------------------------
-- * fantasy price (R.TooHigh, Ben, Dec 27): the only auction left can cost anything ("Rageclaw Cloak of
--   the Beast" at 25g, worth under 1g). A low over 4 times the robust value of at least 3 days is
--   not matched; the robust value counts. Gear is also judged by similar items (Sell.lua).
local R = { DAYS = 14, OUTLIER = 0.5, VENDOR_SHARE = 1.10, TINY = 1, HIGH = 4, HIGH_DAYS = 3 }
ns.Robust = R

local function Median(list)
	table.sort(list)
	local n = #list
	if n % 2 == 1 then return list[(n + 1) / 2] end
	return (list[n / 2] + list[n / 2 + 1]) / 2
end

-- The robust value of a price key, the number of days it rests on and its source ("lows" or "usual").
local dayValues, kept = {}, {} -- reused: called for every similar item

function R.Value(pk, now)
	local days = pk and db and db.lowDays and db.lowDays[pk]
	wipe(dayValues)
	if days then
		local today = floor((now or time()) / 86400)
		for d, v in Days.Each(days) do
			if type(d) == "number" and d > today - R.DAYS and type(v) == "number" and v > 0 then dayValues[#dayValues + 1] = v end
		end
	end
	if dayValues[1] then
		local med = Median(dayValues)
		wipe(kept)
		for _, v in ipairs(dayValues) do if v >= med * R.OUTLIER then kept[#kept + 1] = v end end
		return floor(Median(kept) + 0.5), #kept, "lows"
	end
	local mv, n = nil, 0
	if pk then mv, n = ns.MarketValue(pk) end
	if mv then return floor(mv + 0.5), n, "usual" end
	return nil, 0
end

-- Entry i of a list of listings: { { unit, units }, ... } or the flat ladder { unit, units, ... }.
local function Entry(list, i)
	if type(list[1]) == "number" then return list[2 * i - 1], list[2 * i] end
	local e = list[i]
	if type(e) == "table" then return e[1] or e.unit, e[2] or e.qty or 1 end
	return nil
end

-- The plausible low: low itself when it is at least half the robust value, else the first listing
-- (cheapest first) that is. Second result: the low left out as an outlier.
function R.Plausible(low, list, robust)
	if not low or not robust then return low end
	local limit = robust * R.OUTLIER
	if low >= limit then return low end
	if type(list) == "table" then
		for i = 1, 200 do
			local unit = Entry(list, i)
			if not unit then break end
			if unit >= limit then return unit, low end
		end
	end
	return nil, low
end

-- Is a low far above what the item went for? Only against daily lows of several days.
function R.TooHigh(low, robust, days, from)
	return low ~= nil and robust ~= nil and from == "lows" and (days or 0) >= R.HIGH_DAYS and low > robust * R.HIGH
end

-- A reagent's price: the cheapest listing, past lone single units below half the robust value.
-- Returns the price (nil: every known listing was such a unit) and the first one passed over.
function R.Buyable(low, list, robust)
	if not low or not robust or type(list) ~= "table" then return low end
	local limit, skipped = robust * R.OUTLIER, nil
	for i = 1, 200 do
		local unit, units = Entry(list, i)
		if not unit then break end
		if unit >= limit or (units or 1) > R.TINY then return unit, skipped end
		skipped = skipped or unit
	end
	if not skipped then return low end
	return nil, skipped
end

-- The highest price that still counts as the vendor price: 10 % above it, at least the break-even.
function R.VendorLimit(vendor, breakEven)
	return math.max(math.ceil(vendor * R.VENDOR_SHARE), breakEven or 0)
end

-- The one believable unit price of an item for the Sell side and the craft product.
-- o (optional): pk (price key, default the plain key), low (the current low; false: none, nil:
-- the cheapest listing seen, ns.Lowest), list (its listings), at, src (the low's source, default
-- "listing"), fallback (a value taken as the robust value when there is none), now.
-- Returns value, source (o.src / "listing", or "lows" / "usual" for the robust value), the
-- ignored outlier low, robust value, its days, its source ("lows" / "usual"), when the low was seen,
-- and the low left out as far too high (then the value is the robust one).
local NO_OPTS = {}
function ns.RobustPrice(itemID, o)
	o = o or NO_OPTS
	local pk = o.pk or (type(itemID) == "number" and ns.PlainKey(itemID)) or nil
	local robust, days, from = R.Value(pk, o.now)
	if not robust and o.fallback then robust, days, from = floor(o.fallback + 0.5), 0, "usual" end
	local low, list, at = o.low, o.list, o.at
	if low == nil and type(itemID) == "number" then low, at, list = ns.Lowest(itemID) end
	if low then
		local v, ignored = R.Plausible(low, list, robust)
		if v and R.TooHigh(v, robust, days, from) then return robust, from, nil, robust, days, from, nil, v end
		if v then return v, o.src or "listing", ignored, robust, days, from, at end
		return robust, from, ignored, robust, days, from
	end
	if robust then return robust, from, nil, robust, days, from end
	return nil, nil, nil, nil, 0
end

-- Prices from a checked item's complete list of auctions (pk: price key, itemKey table, or item ID).
function ns.RecordListing(pk, a)
	if type(pk) == "number" then
		pk = ns.PlainKey(pk)
	elseif type(pk) == "table" then
		pk = DealKey(pk)
	end
	if type(pk) ~= "string" or type(a) ~= "table" or #a == 0 then return end
	local med, low, rawMed, units = ns.ListingSummary(a)
	if not med then return end
	local id, suffix, pet = pk:match("^(%d+):%-?%d+:(%-?%d+):(%-?%d+)$")
	if id and suffix == "0" and pet == "0" then ns.NoteLowest(tonumber(id), ns.LowestOf(a), nil, a) end
	StorePrice(pk, med)
	StoreLow(pk, low, med, a)
	if ns.Market and rawMed then ns.Market:RecordObservation(db, pk, rawMed, nil, units) end
	wipe(matCache) -- disenchant values follow the new price
end

-- Usual price of a price key and on how many days it rests (nil without data).
local function MarketValue(pk)
	local h = db.prices and db.prices[pk]
	if not h then return nil, 0 end
	local list = {}
	for _, v in Days.Each(h) do list[#list + 1] = v end
	return MedianOf(list), #list
end
ns.MarketValue = MarketValue

---------------------------------------------------------------------------
-- Auctionator (optional, Settings > Prices from Auctionator). Never for gear and pets
-- (Auctionator's item ID price does not tell item levels apart).
-- * Latest price: the lowest buyout of Auctionator's last scan, read through its public API,
--   at most ATR_MAX_AGE days old. Values disenchant materials and crafting, and is the
--   market value of a flip while there is no history yet.
-- * Price history: Auctionator keeps the lowest price of each day it scanned (its internal
--   database, the one its own price history tab reads; the public API has no history). The
--   median of these daily lows over the market value window (7 to 14 days) is the market value for
--   Market Flips from 3 days on. Read only; any other layout is ignored, never an error.
---------------------------------------------------------------------------
local ATR_MAX_AGE = 3
local ATR_CALLER = "VendorFloor"
local ATR_TTL = 60 -- seconds an answer is kept: refreshes and browse rounds ask for the same items again
local ATR_MIN_DAYS = 3
local atrCache, atrHist, atrCacheAt = {}, {}, 0 -- itemID -> price / history (false: none)
local atrDays = {}
local atrRecent = {}

local function AuctionatorAPI()
	local A = _G["Auctionator"]
	local api = type(A) == "table" and type(A.API) == "table" and A.API.v1
	if type(api) == "table" and type(api.GetAuctionPriceByItemID) == "function" then return api end
	return nil
end
ns.AuctionatorAPI = AuctionatorAPI

-- Item ID of a plain price key Auctionator can value (no gear, no pets), else nil.
local function AtrItemID(pk)
	if not db or db.useAuctionator == false or type(pk) ~= "string" then return nil end
	if not AuctionatorAPI() then return nil end
	local id, suffix, pet = pk:match("^(%d+):%-?%d+:(%-?%d+):(%-?%d+)$")
	id = tonumber(id)
	if not id or suffix ~= "0" or pet ~= "0" then return nil end
	local classID = C_Item and C_Item.GetItemInfoInstant and select(6, C_Item.GetItemInfoInstant(id))
	if classID == 2 or classID == 4 then return nil end
	local now = GetTime()
	if now - atrCacheAt > ATR_TTL then wipe(atrCache); wipe(atrHist); atrCacheAt = now end
	return id
end

local function AuctionatorValue(pk)
	local id = AtrItemID(pk)
	if not id then return nil end
	local cached = atrCache[id]
	if cached == nil then
		atrCache[id] = false
		local api = AuctionatorAPI()
		if not api then return nil end
		if type(api.GetAuctionAgeByItemID) == "function" then
			local ok, age = pcall(api.GetAuctionAgeByItemID, ATR_CALLER, id)
			if not ok or type(age) ~= "number" or age > ATR_MAX_AGE then return nil end
		end
		local ok, price = pcall(api.GetAuctionPriceByItemID, ATR_CALLER, id)
		if not (ok and type(price) == "number" and price > 0) then return nil end
		cached = price
		atrCache[id] = price
	end
	return cached or nil
end
ns.AuctionatorValue = AuctionatorValue

-- What a merchant asks for one unit, as Auctionator saw it at a merchant (its vendor price cache,
-- read through its API v1; round 18: Simple Wood and Maple Seed cost what Auctionator says, the
-- estimate of four times the sell price was a few copper off). nil when unknown or switched off.
function ns.AuctionatorVendorPrice(itemID)
	if not db or db.useAuctionator == false or type(itemID) ~= "number" then return nil end
	local api = AuctionatorAPI()
	if not (api and type(api.GetVendorPriceByItemID) == "function") then return nil end
	local ok, price = pcall(api.GetVendorPriceByItemID, ATR_CALLER, itemID)
	if ok and type(price) == "number" and price > 0 and not (issecretvalue and issecretvalue(price)) then return price end
	return nil
end

-- Daily lows of an item from Auctionator's database: median and number of days of the last
-- market value window (nil when the newest day is older than ATR_MAX_AGE days).
local function ReadAtrHistory(id)
	local base = _G["Auctionator"].Database
	local entry = type(base) == "table" and type(base.db) == "table" and base.db[tostring(id)]
	if type(entry) ~= "table" or type(entry.h) ~= "table" then return nil end
	local lows = type(entry.l) == "table" and entry.l or {}
	local api = AuctionatorAPI()
	if not api then return nil end
	local okAge, age = false, nil
	if type(api.GetAuctionAgeByItemID) == "function" then okAge, age = pcall(api.GetAuctionAgeByItemID, ATR_CALLER, id) end
	if not okAge or type(age) ~= "number" or age > ATR_MAX_AGE then return nil end
	local newest
	for day in pairs(entry.h) do
		local d = tonumber(day)
		if d and (not newest or d > newest) then newest = d end
	end
	if not newest then return nil end
	local today = newest + age
	local window = (ns.Market and ns.Market:WindowDays(db)) or 14
	local trendDays = ns.Market and ns.Market.TREND_DAYS or 3
	local n, r = 0, 0
	for day, high in pairs(entry.h) do
		local d = tonumber(day)
		if d and d > today - window then
			local v = lows[day]
			if type(v) ~= "number" then v = high end
			if type(v) == "number" and v > 0 then
				n = n + 1; atrDays[n] = v
				if d > today - trendDays then r = r + 1; atrRecent[r] = v end
			end
		end
	end
	for i = #atrDays, n + 1, -1 do atrDays[i] = nil end
	for i = #atrRecent, r + 1, -1 do atrRecent[i] = nil end
	local median = n > 0 and MedianOf(atrDays)
	if not median then return nil end
	-- a falling market (#95): the median of the last days, when lower
	local recent = r > 0 and MedianOf(atrRecent)
	if recent and recent > 0 and recent < median then return floor(recent), n, floor(median) end
	return floor(median), n, nil
end

-- Market value from Auctionator's price history: median, days (nil below ATR_MIN_DAYS days).
local function AuctionatorHistory(pk)
	local id = AtrItemID(pk)
	if not id then return nil end
	local cached = atrHist[id]
	if cached == nil then
		local ok, value, days, windowValue = pcall(ReadAtrHistory, id)
		if ok and value and value > 0 and days >= ATR_MIN_DAYS then
			cached = { value = value, days = days, windowValue = windowValue }
		else
			cached = false
		end
		atrHist[id] = cached
	end
	if not cached then return nil end
	return cached.value, cached.days, cached.windowValue
end
ns.AuctionatorHistory = AuctionatorHistory

-- Low price for valuing (disenchant materials, crafting): VendorFloor's own, else Auctionator's.
local function PriceLow(pk)
	return LowValue(pk) or AuctionatorValue(pk)
end

-- Market Flips stats of a price key, from the longest price history at hand: VendorFloor's
-- own, or Auctionator's when it covers more days of the last two weeks (a tie keeps
-- VendorFloor's). Without either, Auctionator's latest price as the market value.
-- Scratch tables: use the result before the next call.
local atrStats = { ready = true, days = 0, scans = 0, source = "Auctionator" }
local atrHistStats = { ready = true, days = 0, scans = 0, source = "AuctionatorHistory" }
local function RawStats(pk)
	local st = ns.Market and ns.Market:GetStats(db, pk)
	local hv, hdays, hwindow = AuctionatorHistory(pk)
	if hv and not (st and st.ready and (st.days or 0) >= hdays) then
		atrHistStats.marketValue = hv
		atrHistStats.windowValue, atrHistStats.trend = hwindow or hv, hwindow and true or nil
		atrHistStats.days, atrHistStats.scans = hdays, hdays
		atrHistStats.confidence = hdays >= 7 and "High" or hdays >= 4 and "Medium" or "Low"
		return atrHistStats
	end
	if st and st.ready then return st end
	local v = AuctionatorValue(pk)
	if not v then return st end
	atrStats.marketValue = v
	return atrStats
end

-- market: the market value itself (the Sell side), not what you can count on getting for one.
function ns.FlipStats(pk, market)
	local st = RawStats(pk)
	-- suffix gear: never above its cheapest substitute on offer (Groups.lua)
	if ns.CapStats then st = ns.CapStats(pk, st, market) end
	if market or not (st and st.ready and st.marketValue and ns.ResalePrice) then return st end
	-- yours ran out unsold at that price: a flip is not counted with it (Sales.lua)
	local value, unsold = ns.ResalePrice(st.marketValue, ns.HistoryKeyOf(pk))
	if not unsold then return st end
	local out = {}
	for k, v in pairs(st) do out[k] = v end
	out.marketValue = value
	return out
end

---------------------------------------------------------------------------
-- Auction houses: your faction's and the neutral one (Booty Bay, Gadgetzan, Everlook) have
-- their own auctions and prices, so each keeps its own price history, latest finds and full
-- scan time (#63). db.house names the house whose data is in the usual fields; the data of
-- the other one waits in db.houses[house]. Data from before the split counts as your faction's.
---------------------------------------------------------------------------
local HOUSE_FIELDS = { "prices", "lows", "lowDays", "buyNow", "marketHistory", "marketDays", "lastFull", "lastFinds" }

local function Readable(v)
	return type(v) == "string" and not (issecretvalue and issecretvalue(v))
end

-- "faction" or "neutral" for the auction house just opened (nil when it cannot be told).
function ns.HouseOfNpc()
	local me = UnitFactionGroup and UnitFactionGroup("player")
	if not Readable(me) or (me ~= "Alliance" and me ~= "Horde") then return nil end
	if UnitExists and UnitExists("npc") == false then return nil end
	local npc = UnitFactionGroup("npc")
	if npc ~= nil and not Readable(npc) then return nil end
	return npc == me and "faction" or "neutral"
end

-- Loads the data of house into the usual fields; true when it changed.
function ns.SwitchHouse(house)
	if not db or (house ~= "faction" and house ~= "neutral") then return false end
	db.house = db.house or "faction"
	-- once: the daily lows were one table for both houses; they count as your faction's
	if not db.lowDaysByHouse then
		db.lowDaysByHouse = true
		if db.house == "neutral" then
			db.houses = type(db.houses) == "table" and db.houses or {}
			db.houses.faction = type(db.houses.faction) == "table" and db.houses.faction or {}
			db.houses.faction.lowDays, db.lowDays = db.lowDays, nil
		end
	end
	if db.house == house then return false end
	db.houses = type(db.houses) == "table" and db.houses or {}
	local stash, load = {}, type(db.houses[house]) == "table" and db.houses[house] or {}
	for _, f in ipairs(HOUSE_FIELDS) do
		stash[f] = db[f]
		db[f] = load[f]
	end
	db.houses[db.house] = stash
	db.houses[house] = nil
	db.house = house
	wipe(matCache)
	wipe(ns.noOffer)
	if ns.Groups and ns.Groups.Forget then ns.Groups.Forget() end
	ns.craftDirty = true
	if ns.Market then
		ns.Market:EnsureDB(db)
		ns.Market:Prune(db)
	end
	if ns.PruneDB then pcall(ns.PruneDB) end
	return true
end

function ns.AtNeutralHouse() return db ~= nil and db.house == "neutral" end

local function PlainKey(itemID)
	return DealKey(AH.MakeItemKey and AH.MakeItemKey(itemID) or { itemID = itemID })
end
ns.PlainKey = PlainKey

---------------------------------------------------------------------------
-- Once (round 17): the price keys saved before DealKey wrote one key per plain item. Entries of
-- one item under "id:0:0:0" and "id:<level>:0:0" are merged into the first form (ns.NormKey):
--   prices (daily medians):  by day; a day in both takes the entry whose newest day is later
--   lows (latest low):       the newer reading
--   lowDays (lowest of a day), marketHistory days (lowest median of a day): by day, the lower one
--   marketHistory units (largest reading of a day): the larger; scans added; lastDay the later
--   lastFinds: the keys of the finds kept for the next login
-- Applied to the live tables and to the other auction house's stash (db.houses). Returns
-- { keys = items found under more than one key, merged = entries folded away, renamed = keys
-- that only changed their form }.
---------------------------------------------------------------------------
ns.PRICE_KEYS_VERSION = 1

local function NewestDay(h)
	local n = 0
	for d in pairs(h) do if type(d) == "number" and d > n then n = d end end
	return n
end

local function MergeDays(into, from, lower, intoWins)
	if type(from) ~= "table" then return end
	for d, v in pairs(from) do
		local had = into[d]
		if had == nil then
			into[d] = v
		elseif type(v) == "number" and type(had) == "number" then
			if lower == "min" then
				if v < had then into[d] = v end
			elseif lower == "max" then
				if v > had then into[d] = v end
			elseif not intoWins then
				into[d] = v
			end
		end
	end
end

local MERGE = {}
function MERGE.prices(a, b)
	a, b = Days.Open(a), Days.Open(b)
	if type(a) ~= "table" then return b end
	if type(b) ~= "table" then return a end
	MergeDays(a, b, nil, NewestDay(a) >= NewestDay(b))
	return Days.Close(a)
end
function MERGE.lows(a, b)
	if type(a) ~= "table" then return b end
	if type(b) ~= "table" then return a end
	return ((tonumber(b[2]) or 0) > (tonumber(a[2]) or 0)) and b or a
end
function MERGE.lowDays(a, b)
	a, b = Days.Open(a), Days.Open(b)
	if type(a) ~= "table" then return b end
	if type(b) ~= "table" then return a end
	MergeDays(a, b, "min")
	return Days.Close(a)
end
function MERGE.marketHistory(a, b)
	if type(a) ~= "table" then return b end
	if type(b) ~= "table" then return a end
	a.days = Days.Is(a.days) and Days.Open(a.days) or {}
	MergeDays(a.days, Days.Open(b.days), "min")
	a.days = Days.Close(a.days)
	if Days.Is(b.units) then
		a.units = Days.Is(a.units) and Days.Open(a.units) or {}
		MergeDays(a.units, Days.Open(b.units), "max")
		a.units = Days.Close(a.units)
	end
	a.scans = (tonumber(a.scans) or 0) + (tonumber(b.scans) or 0)
	local la, lb = tonumber(a.lastDay), tonumber(b.lastDay)
	a.lastDay = (la and lb and math.max(la, lb)) or la or lb
	return a
end

-- One table of price keys (field: its merge rule). Counts go into n.
local function MigrateTable(t, field, n)
	if type(t) ~= "table" then return end
	local moves, multi = {}, {}
	for pk in pairs(t) do
		local nk = ns.NormKey(pk)
		if nk ~= pk then moves[#moves + 1] = { pk, nk } end
	end
	table.sort(moves, function(x, y) return x[1] < y[1] end) -- the same result on every run
	for _, m in ipairs(moves) do
		local old, nk = m[1], m[2]
		local entry = t[old]
		t[old] = nil
		if t[nk] ~= nil then
			t[nk] = MERGE[field](t[nk], entry)
			n.merged = n.merged + 1
			if not multi[nk] then
				multi[nk] = true
				n.keys = n.keys + 1
			end
		else
			t[nk] = entry
			n.renamed = n.renamed + 1
		end
	end
end

local function MigrateFields(t, n)
	if type(t) ~= "table" then return end
	for field in pairs(MERGE) do MigrateTable(t[field], field, n) end
	local last = type(t.lastFinds) == "table" and t.lastFinds.list
	if type(last) == "table" then
		for _, d in ipairs(last) do
			if type(d) == "table" then d.pk, d.k = ns.NormKey(d.pk), ns.NormKey(d.k) end
		end
	end
end

function ns.MigratePriceKeys(data, force)
	data = data or db
	if type(data) ~= "table" or (not force and (tonumber(data.priceKeys) or 0) >= ns.PRICE_KEYS_VERSION) then return nil end
	local n = { keys = 0, merged = 0, renamed = 0 }
	MigrateFields(data, n)
	if type(data.houses) == "table" then
		for _, stash in pairs(data.houses) do MigrateFields(stash, n) end
	end
	data.priceKeys = ns.PRICE_KEYS_VERSION
	wipe(matCache)
	return n
end


-- Shared with the files loaded after this one.
ns.ListingDepth = ListingDepth
ns.ListingLow = ListingLow
ns.ListingQuantile = ListingQuantile
ns.LowValue = LowValue
ns.MarketValue = MarketValue
ns.PlainKey = PlainKey
ns.PriceLow = PriceLow
ns.StoreLow = StoreLow
ns.StorePrice = StorePrice
ns.Today = Today
ns.dayMerge = MERGE
ns.matCache = matCache
