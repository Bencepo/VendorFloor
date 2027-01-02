-- VendorFloor: public scan API for other addons (VendorFloorAPI, docs/API.md).
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- VendorFloor's full scan is the data base of every addon that needs auction house data (Ben,
-- Dec 24): one summary per item key of the last full scan of this session, VendorFloor's prices,
-- and callbacks when a new scan or new prices are there.
-- The summary is built while FullScan.lua reads its auctions (ns.API.Record, one entry per item
-- key: cheapest buyout per unit, total quantity, one real auction link). It lives in memory only,
-- for the session: the saved variables are big enough already.

local _, ns = ...
local floor, max = math.floor, math.max
local pairs, pcall, type, tostring = pairs, pcall, type, tostring
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local PRICES_GAP = 5         -- "PricesUpdated" at most once per this many seconds
local PROGRESS_GAP = 0.2     -- "ScanProgress" at most once per this many seconds
local PROGRESS_EVERY = 250   -- auctions between two looks at the clock for "ScanProgress"
local EVENTS = { ScanDone = true, ScanProgress = true, PricesUpdated = true }

local Core = {
	current = nil,  -- the last complete summary: { entries = { pk = e }, keys, count, time, complete }
	building = nil, -- the summary of the full scan under way
	callbacks = { ScanDone = {}, ScanProgress = {}, PricesUpdated = {} },
	reported = {},  -- owner|event -> true: an error already told in chat
	errors = 0,     -- callback errors this session
	lastPrices = nil, pricesDue = false, progressAt = 0,
}
ns.API = Core

local function After(delay, fn)
	if C_Timer and C_Timer.After then
		C_Timer.After(delay, fn)
	else
		fn()
	end
end

-- Calls every callback of event, each one protected: an error in one consumer never breaks
-- VendorFloor or the other consumers. Told once per owner and event in chat with
-- VendorFloorDB.apiDebug on.
function Core.Fire(event, ...)
	local list = Core.callbacks[event]
	if not list or next(list) == nil then return end
	local owners, n = {}, 0 -- a copy: a callback may register or unregister
	for owner in pairs(list) do
		n = n + 1
		owners[n] = owner
	end
	for i = 1, n do
		local owner = owners[i]
		local fn = list[owner]
		if fn then
			local ok, err = pcall(fn, ...)
			if not ok then
				Core.errors = Core.errors + 1
				local key = tostring(owner) .. "|" .. event
				if db and db.apiDebug and not Core.reported[key] then
					Core.reported[key] = true
					local msg = ("API: a %s callback of %s failed: %s"):format(event, tostring(owner), tostring(err))
					if ns.Print then ns.Print(msg) end
				end
			end
		end
	end
end

-- "PricesUpdated", at most once per PRICES_GAP seconds (later requests wait for the gap).
function Core.RequestPrices()
	if Core.pricesDue then return end
	Core.pricesDue = true
	local wait = Core.lastPrices and max(Core.lastPrices + PRICES_GAP - GetTime(), 0) or 0
	After(wait, function()
		Core.pricesDue = false
		Core.lastPrices = GetTime()
		Core.Fire("PricesUpdated")
	end)
end

-- Prices.lua (a price stored) and Comm.lua (a batch of shared prices). During a full scan the
-- end of the scan tells it once (Core.Done).
function Core.PricesChanged()
	if ns.full and ns.full.active then return end
	Core.RequestPrices()
end

-- FullScan.lua: a full scan starts (also one of another addon read by VendorFloor).
function Core.Begin()
	Core.building = { entries = {}, keys = 0, read = 0 }
	Core.progressAt = 0
end

-- FullScan.lua: one auction read (pk: VendorFloor's price key of its item key; unit: buyout per
-- unit; own: your own auction, read but left out of the summary).
function Core.Record(pk, key, itemID, link, unit, count, own)
	local b = Core.building
	if not b then return end
	b.read = b.read + 1
	if b.read % PROGRESS_EVERY == 0 then
		local now = GetTime()
		if now - Core.progressAt >= PROGRESS_GAP then
			Core.progressAt = now
			local full = ns.full
			Core.Fire("ScanProgress", full and full.index or b.read, full and ns.FullTotal() or b.read)
		end
	end
	if own or type(pk) ~= "string" or type(unit) ~= "number" then return end
	unit = max(floor(unit + 0.5), 1)
	count = count or 1
	local e = b.entries[pk]
	if not e then
		local classID, subClassID
		if C_Item and C_Item.GetItemInfoInstant then
			classID, subClassID = select(6, C_Item.GetItemInfoInstant(itemID))
		end
		key = type(key) == "table" and key or {}
		e = {
			itemID = itemID, itemLevel = key.itemLevel or 0, itemSuffix = key.itemSuffix or 0,
			battlePetSpeciesID = key.battlePetSpeciesID or 0, link = link, minBuyout = unit, quantity = count,
			classID = classID, subClassID = subClassID,
		}
		b.entries[pk] = e
		b.keys = b.keys + 1
		return
	end
	e.quantity = e.quantity + count
	if unit < e.minBuyout then
		e.minBuyout = unit
		if link then e.link = link end
	elseif not e.link then
		e.link = link
	end
end

-- FullScan.lua: the full scan is done (count: auctions in the list). The summary becomes the
-- current one; "ScanDone" one frame later, then "PricesUpdated".
function Core.Done(count)
	local b = Core.building
	if not b then return end
	Core.building = nil
	local full = ns.full
	b.count = count or b.read
	b.time = time()
	-- auctions left out because their item data never loaded (FullScan.lua stops waiting for the
	-- last 0.5 %): complete is false then, missing tells how many (contract 1, grown Dec 25)
	b.missing = full and max(full.pendN or 0, 0) or 0
	b.complete = b.missing == 0
	b.house = db and db.house or "faction"
	Core.current = b
	local total = b.count
	After(0, function()
		Core.Fire("ScanProgress", total, total)
		Core.Fire("ScanDone", Core.Info())
	end)
	Core.RequestPrices()
end

-- The last scan, only while its auction house is the one whose prices are loaded (#63).
function Core.Here()
	local c = Core.current
	if c and db and (c.house or "faction") ~= (db.house or "faction") then return nil end
	return c
end

function Core.Info()
	local c = Core.current
	if not c then return nil end
	return { time = c.time, count = c.count, keys = c.keys, complete = c.complete, missing = c.missing or 0 }
end

-- The price key of an item ID or an item link, the same as FullScan.lua's (gear by item level
-- and suffix, everything else by item ID). Returns pk, itemID.
local function KeyOf(item)
	local AH = C_AuctionHouse
	local make = AH and AH.MakeItemKey
	local id, link
	if type(item) == "number" then
		id = item
	elseif type(item) == "string" then
		id = tonumber(item:match("item:(%-?%d+)"))
		link = item
	end
	if not id then return nil end
	local key
	if link and make then
		local equipLoc = C_Item and C_Item.GetItemInfoInstant and select(4, C_Item.GetItemInfoInstant(link))
		if equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" then
			local level = ns.GetDetailedItemLevelInfo and ns.GetDetailedItemLevelInfo(link)
			local suffix = tonumber(link:match("item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d+)")) or 0
			key = make(id, level or 0, suffix)
		end
	end
	key = key or (make and make(id)) or { itemID = id }
	return ns.DealKey(key), id
end
Core.KeyOf = KeyOf

function Core.Price(item)
	if not db then return nil end
	local pk, id = KeyOf(item)
	if not pk then return nil end
	local usual = ns.MarketValue and ns.MarketValue(pk) or nil
	local sharedMed, sharedLow
	if ns.CommunityPrice then sharedMed, sharedLow = ns.CommunityPrice(id) end
	usual = usual or sharedMed
	local c = Core.Here()
	local e = c and c.entries[pk]
	if c and e then return e.minBuyout, usual, "scan", max(time() - c.time, 0) end
	local l = db.lows and db.lows[pk]
	if l and ns.LowValue and ns.LowValue(pk) then return l[1], usual, "history", max(time() - (l[2] or 0), 0) end
	if sharedLow then return sharedLow, usual, "shared", nil end
	if usual then return nil, usual, ns.MarketValue(pk) and "history" or "shared", nil end
	return nil
end

-- The expected value of one disenchant of an item (ID or link) in copper, as the item tooltip
-- shows it (Disenchant.lua: table, own results, material prices); nil when it cannot be
-- disenchanted, its data is not loaded yet or no material price is known.
function Core.DisenchantValue(item)
	if not (db and ns.DisenchantValue) then return nil end
	if type(item) ~= "number" and type(item) ~= "string" then return nil end
	local value = ns.DisenchantValue(item)
	return value and floor(value + 0.5) or nil
end

-- Classes to visit: nil (all) or a set from { classID = n or { n, ... } }.
local function ClassSet(filter)
	local want = type(filter) == "table" and filter.classID
	if want == nil or want == false then return nil end
	local set = {}
	if type(want) == "table" then
		for _, v in pairs(want) do set[v] = true end
	else
		set[want] = true
	end
	return set
end

---------------------------------------------------------------------------
-- The public table. Contract version 1 (docs/API.md): other addons build on it, so names,
-- arguments and returns only ever grow.
---------------------------------------------------------------------------
VendorFloorAPI = {
	version = 1,

	GetScanInfo = function()
		return Core.Info()
	end,

	IterateScan = function(fn, filter)
		local c = Core.current
		if not c or type(fn) ~= "function" then return 0 end
		local set, n = ClassSet(filter), 0
		for _, e in pairs(c.entries) do
			if not set or set[e.classID] then
				n = n + 1
				fn(e)
			end
		end
		return n
	end,

	GetPrice = function(itemOrLink)
		return Core.Price(itemOrLink)
	end,

	GetDisenchantValue = function(itemLinkOrID)
		return Core.DisenchantValue(itemLinkOrID)
	end,

	RegisterCallback = function(owner, event, fn)
		if owner == nil or not EVENTS[event] or type(fn) ~= "function" then return false end
		Core.callbacks[event][owner] = fn
		return true
	end,

	UnregisterCallback = function(owner, event)
		if owner == nil then return end
		if event == nil then
			for _, list in pairs(Core.callbacks) do list[owner] = nil end
		elseif Core.callbacks[event] then
			Core.callbacks[event][owner] = nil
		end
	end,
}
