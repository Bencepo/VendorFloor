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
	local h = db.prices[pk]
	if not h then
		h = {}
		db.prices[pk] = h
	end
	local today = Today()
	local isNew = h[today] == nil
	h[today] = floor(value + 0.5)
	if ns.API then ns.API.PricesChanged() end
	if isNew then
		local keys = ns.pScratch
		wipe(keys)
		for d in pairs(h) do keys[#keys + 1] = d end
		if #keys > MARKET_DAYS then
			table.sort(keys)
			for i = 1, #keys - MARKET_DAYS do h[keys[i]] = nil end
		end
	end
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
	db.lows[pk] = { floor(value + 0.5), time(), depth or nil }
	-- the lowest price of each day, for the Price history tab (History.lua)
	db.lowDays = db.lowDays or {}
	local days = db.lowDays[pk]
	if not days then
		days = {}
		db.lowDays[pk] = days
	end
	local today = Today()
	if not days[today] or value < days[today] then
		if days[today] == nil then
			for d in pairs(days) do
				if d <= today - MARKET_DAYS then days[d] = nil end
			end
		end
		days[today] = floor(value + 0.5)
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

-- unit: the cheapest unit price seen; at: when (default now). A newer reading always wins.
function ns.NoteLowest(itemID, unit, at)
	if not db or type(itemID) ~= "number" or type(unit) ~= "number" or unit < 1 then return end
	if ns.IsGearInstant and ns.IsGearInstant(itemID) then return end
	at = at or time()
	db.buyNow = type(db.buyNow) == "table" and db.buyNow or {}
	local e = db.buyNow[itemID]
	if e and (e[2] or 0) > at then return end
	-- a browse read notes every row and is read again on each page: update in place, no new table
	if type(e) == "table" then
		e[1], e[2] = floor(unit + 0.5), at
	else
		db.buyNow[itemID] = { floor(unit + 0.5), at }
	end
end

-- The cheapest unit price of others in a list of auctions { unit, count, own }, or nil.
function ns.LowestOf(a)
	local best
	for _, x in ipairs(type(a) == "table" and a or {}) do
		if not x[3] and type(x[1]) == "number" and x[1] >= 1 and (not best or x[1] < best) then best = x[1] end
	end
	return best
end

-- The cheapest listing seen in the last 3 days: unit price and when, or nil.
function ns.Lowest(itemID)
	local e = db and type(db.buyNow) == "table" and db.buyNow[itemID]
	if type(e) == "table" and type(e[1]) == "number" and time() - (e[2] or 0) < NOW_FRESH then return e[1], e[2] end
	return nil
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
	if id and suffix == "0" and pet == "0" then ns.NoteLowest(tonumber(id), ns.LowestOf(a)) end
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
	for _, v in pairs(h) do list[#list + 1] = v end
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
function ns.FlipStats(pk)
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

---------------------------------------------------------------------------
-- Auction houses: your faction's and the neutral one (Booty Bay, Gadgetzan, Everlook) have
-- their own auctions and prices, so each keeps its own price history, latest finds and full
-- scan time (#63). db.house names the house whose data is in the usual fields; the data of
-- the other one waits in db.houses[house]. Data from before the split counts as your faction's.
---------------------------------------------------------------------------
local HOUSE_FIELDS = { "prices", "lows", "buyNow", "marketHistory", "marketDays", "lastFull", "lastFinds" }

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
ns.matCache = matCache
