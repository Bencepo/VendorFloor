-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Market Flips: a price history of its own per item (one value per day, the lowest daily
-- median seen that day), the market value from it (median of the days of the last two
-- weeks, or of fewer days: Settings > Market Flips > "Market value window") and the check whether an auction lies far enough below it to buy and post again.
-- An item needs at least 3 days and 3 price readings before it can be a flip.
-- db.marketHistory[price key] = { days = { [day number] = unit price }, scans = n, lastDay = day,
--   units = { [day number] = units other players listed (the largest reading of the day) } }
-- days and units may be packed strings: only through ns.Days (DayPack.lua, loaded later: looked up when called).

local _, ns = ...

ns.Market = ns.Market or {}
local Market = ns.Market

Market.MIN_DAYS = 3
Market.MIN_SCANS = 3
Market.MAX_DAYS = 14 -- longest market value window (and the default)
Market.MIN_WINDOW = 7
Market.RETENTION_DAYS = 21
Market.AH_CUT = 0.05
Market.MIN_DAYS_DEFAULT = 5 -- thin markets (#95): days of price history a flip needs (Settings, 3 to 14)
Market.TREND_DAYS = 3 -- a falling market (#95): the market value is at most the median of these last days
Market.VOLUME_SHARE = 0.1 -- without own sales: the market takes about this share of the listed units a day (#95)
Market.VOLUME_DAYS_DEFAULT = 3 -- flips count what sells in this many days (Settings, 1 to 7)
Market.MIN_LISTINGS_DEFAULT = 3 -- auctions by other players a listing needs (Settings, 1 to 10)
-- How many to buy (round 20, Ben: "9 patterns of Living Breastplate is insane"), Market:FlipQty
Market.THIN_LISTED = 5 -- a thin market: fewer units than this listed on a usual day
Market.CHEAP_HALF = 0.5 -- cheap units above this share of the listing: half the units, lower confidence
Market.CHEAP_SKIP = 0.8 -- at or above this share: the market value is out of date, no flip

local floor = math.floor
local max = math.max
local min = math.min
local huge = math.huge

local scratchPrices = {}
-- GetStats per history entry, valid while its day and reading count stay the same: a scan asks
-- for the same items again and again, the window for every listed flip on each refresh.
local statsCache = setmetatable({}, { __mode = "k" })
local NOT_READY = { ready = false, days = 0, scans = 0, neededDays = 3, neededScans = 3 }
local NO_DAYS = {} -- never written to
local scratchRecent = {}

local function ClearArray(t)
	for i = #t, 1, -1 do t[i] = nil end
end

local function IsSecret(v)
	return issecretvalue and issecretvalue(v) or false
end

local function IsFiniteNumber(v)
	return type(v) == "number" and not IsSecret(v) and v == v and v ~= huge and v ~= -huge
end

local function IsValidPrice(v)
	return IsFiniteNumber(v) and v >= 0.5
end

local function ClampWindow(v)
	if not IsFiniteNumber(v) then return Market.MAX_DAYS end
	return min(max(floor(v), Market.MIN_WINDOW), Market.MAX_DAYS)
end

-- Days the market value is the median of (Settings, 7 to 14).
function Market:WindowDays(db)
	local cfg = type(db) == "table" and db.marketSettings
	return ClampWindow(cfg and cfg.windowDays)
end

local function ClampRetention(v)
	if not IsFiniteNumber(v) then return Market.RETENTION_DAYS end
	return min(max(floor(v), Market.MIN_DAYS), 90)
end

local function ClampMinDays(v)
	if not IsFiniteNumber(v) then return Market.MIN_DAYS_DEFAULT end
	return min(max(floor(v), Market.MIN_DAYS), Market.MAX_DAYS)
end

-- Days of price history a flip needs (Settings > Market Flips, 3 to 14).
function Market:MinDays(db)
	local cfg = type(db) == "table" and db.marketSettings
	return ClampMinDays(cfg and cfg.minDays)
end

local function ClampSetting(v, lo, hi, default)
	if not IsFiniteNumber(v) then return default end
	return min(max(floor(v), lo), hi)
end

-- Days of sales a flip counts (Settings > Market Flips, 1 to 7): the volume cap (#95).
function Market:VolumeDays(db)
	local cfg = type(db) == "table" and db.marketSettings
	return ClampSetting(cfg and cfg.volumeDays, 1, 7, Market.VOLUME_DAYS_DEFAULT)
end

-- Auctions by other players a listing needs to hold a flip (Settings > Market Flips, 1 to 10).
function Market:MinListings(db)
	local cfg = type(db) == "table" and db.marketSettings
	return ClampSetting(cfg and cfg.minListings, 1, 10, Market.MIN_LISTINGS_DEFAULT)
end

function Market:GetDayIndex(timestamp)
	local ts = (IsFiniteNumber(timestamp) and timestamp > 0) and timestamp or time()
	return floor(ts / 86400)
end

function Market:EnsureDB(db)
	if type(db) ~= "table" then return nil end
	if type(db.marketHistory) ~= "table" then db.marketHistory = {} end
	if type(db.marketDays) ~= "table" then db.marketDays = {} end -- day number -> true: days with any reading (for the empty-tab hint)
	if type(db.marketSettings) ~= "table" then db.marketSettings = {} end
	local cfg = db.marketSettings
	if not IsFiniteNumber(cfg.minDiscountPct) then cfg.minDiscountPct = 30 end
	if not IsFiniteNumber(cfg.minNetProfit) then cfg.minNetProfit = 5000 end -- 50 silver
	cfg.retentionDays = ClampRetention(cfg.retentionDays)
	cfg.windowDays = ClampWindow(cfg.windowDays)
	if cfg.showTooltip == nil then cfg.showTooltip = true end
	if cfg.enabled == nil then cfg.enabled = true end -- off: no flip checks, no price history, no tab
	cfg.minDays = ClampMinDays(cfg.minDays)
	if cfg.greyItems == nil then cfg.greyItems = false end -- poor (grey) items only on request (#95)
	cfg.volumeDays = self:VolumeDays(db)
	cfg.minListings = self:MinListings(db)
	return db
end

function Market:Reset(db)
	local okDB = self:EnsureDB(db)
	if not okDB then return end
	okDB.marketHistory = {}
	okDB.marketDays = {}
end

function Market:Prune(db, nowTs)
	wipe(statsCache)
	local okDB = self:EnsureDB(db)
	if not okDB then return end
	local nowDay = self:GetDayIndex(nowTs)
	local retention = ClampRetention(okDB.marketSettings.retentionDays)
	okDB.marketSettings.retentionDays = retention
	local cutoffDay = nowDay - retention
	local maxDay = nowDay + 1

	local Days = ns.Days
	for itemKey, entry in pairs(okDB.marketHistory) do
		if type(entry) ~= "table" or not Days.Is(entry.days) then
			okDB.marketHistory[itemKey] = nil
		else
			local lastDay = IsFiniteNumber(entry.lastDay) and entry.lastDay or 0
			if lastDay < cutoffDay then
				okDB.marketHistory[itemKey] = nil
			else
				local remaining, newest = 0, 0
				if type(entry.days) == "string" then -- whole days and prices only: just the ends can be out of date
					entry.days = Days.Since(entry.days, cutoffDay, maxDay)
					newest = Days.Newest(entry.days) or 0
					if newest > 0 then
						remaining = 1
						if not IsFiniteNumber(entry.scans) or entry.scans < 0 then
							remaining = 0
							for _ in Days.Each(entry.days) do remaining = remaining + 1 end
						end
					end
				end
				for dayIdx, val in pairs(type(entry.days) == "table" and entry.days or NO_DAYS) do
					if not IsFiniteNumber(dayIdx) or dayIdx < cutoffDay or dayIdx > maxDay or not IsValidPrice(val) then
						entry.days[dayIdx] = nil
					else
						remaining = remaining + 1
						if dayIdx > newest then newest = dayIdx end
					end
				end
				if type(entry.units) == "string" then
					entry.units = Days.Since(entry.units, cutoffDay, maxDay)
				elseif type(entry.units) == "table" then
					for dayIdx, n in pairs(entry.units) do
						if Days.Get(entry.days, dayIdx) == nil or not IsFiniteNumber(n) or n < 0 then entry.units[dayIdx] = nil end
					end
				elseif entry.units ~= nil then
					entry.units = nil
				end
				if remaining == 0 then
					okDB.marketHistory[itemKey] = nil
				else
					entry.lastDay = newest
					if not IsFiniteNumber(entry.scans) or entry.scans < 0 then entry.scans = remaining end
				end
			end
		end
	end
	for dayIdx in pairs(okDB.marketDays) do
		if not IsFiniteNumber(dayIdx) or dayIdx < cutoffDay or dayIdx > maxDay then okDB.marketDays[dayIdx] = nil end
	end
end

-- Record a single price reading (e.g. the median unit price of a listing).
-- Keeps the lowest reading per calendar day. units (optional): the units other players list in
-- that listing; the largest reading of the day is kept (the volume cap, #95).
function Market:RecordObservation(db, itemKey, unitPrice, nowTs, units)
	local okDB = self:EnsureDB(db)
	if not okDB or not itemKey or IsSecret(itemKey) or type(itemKey) == "table" then return end
	if okDB.marketSettings.enabled == false then return end
	if not IsValidPrice(unitPrice) then return end

	local key = tostring(itemKey)
	local rounded = floor(unitPrice + 0.5)
	if rounded <= 0 then return end

	local dayIdx = self:GetDayIndex(nowTs)
	local entry = okDB.marketHistory[key]
	if type(entry) ~= "table" then
		entry = { days = {}, scans = 0, lastDay = dayIdx }
		okDB.marketHistory[key] = entry
	end

	local Days = ns.Days
	if not Days.Is(entry.days) then entry.days = nil end
	entry.scans = (IsFiniteNumber(entry.scans) and entry.scans or 0) + 1
	if not IsFiniteNumber(entry.lastDay) or dayIdx > entry.lastDay then entry.lastDay = dayIdx end

	local prev = Days.Get(entry.days, dayIdx)
	local isNewDay = prev == nil
	if isNewDay or not IsFiniteNumber(prev) or rounded < prev then
		entry.days = Days.Set(entry.days, dayIdx, rounded)
	end
	okDB.marketDays[dayIdx] = true
	if IsFiniteNumber(units) and units > 0 then
		if not Days.Is(entry.units) then entry.units = nil end
		local had = Days.Get(entry.units, dayIdx)
		if not IsFiniteNumber(had) or units > had then entry.units = Days.Set(entry.units, dayIdx, floor(units)) end
	end

	-- at most MAX_DAYS + 7 days per entry until the next Prune (only check when a new day is added)
	if isNewDay then
		local days = type(entry.days) == "table" and entry.days or NO_DAYS
		for d in pairs(days) do if not IsFiniteNumber(d) then days[d] = nil end end
		local less
		entry.days, less = Days.Keep(entry.days, Market.MAX_DAYS + 7)
		if less and entry.units then -- and the units of the days that went
			local oldest
			for d in Days.Each(entry.days) do if not oldest or d < oldest then oldest = d end end
			entry.units = Days.Since(entry.units, oldest)
		end
	end
end

-- Record from an auction listing: { { unitPrice, quantity, isOwn }, ... }.
-- The median unit price of the other players' auctions resists single outliers.
function Market:RecordListings(db, itemKey, listings, nowTs)
	if type(listings) ~= "table" or #listings == 0 then return end
	ClearArray(scratchPrices)
	for _, row in ipairs(listings) do
		if type(row) == "table" and not row[3] then
			local u = row[1]
			if IsValidPrice(u) then scratchPrices[#scratchPrices + 1] = u end
		end
	end
	local n = #scratchPrices
	if n == 0 then return end
	local units = 0
	for _, row in ipairs(listings) do
		if type(row) == "table" and not row[3] and IsValidPrice(row[1]) and IsFiniteNumber(row[2]) and row[2] > 0 then units = units + row[2] end
	end
	table.sort(scratchPrices)
	local med = (n % 2 == 1) and scratchPrices[(n + 1) / 2] or ((scratchPrices[n / 2] + scratchPrices[n / 2 + 1]) / 2)
	self:RecordObservation(db, itemKey, med, nowTs, units)
end

local function Median(values)
	local n = #values
	if n == 0 then return nil end
	table.sort(values)
	local mid = floor((n + 1) / 2)
	if n % 2 == 1 then return values[mid] end
	return floor((values[mid] + values[mid + 1]) / 2)
end

function Market:GetStats(db, itemKey, nowTs)
	local okDB = self:EnsureDB(db)
	if not okDB or not itemKey or IsSecret(itemKey) then return nil end
	local entry = okDB.marketHistory[tostring(itemKey)]
	if type(entry) ~= "table" or not ns.Days.Is(entry.days) then return NOT_READY end

	local nowDay = self:GetDayIndex(nowTs)
	local window = ClampWindow(okDB.marketSettings.windowDays)
	local cached = statsCache[entry]
	if cached and cached.day == nowDay and cached.n == entry.scans and cached.w == window then return cached.st end
	local st = self:ComputeStats(entry, nowDay, window)
	statsCache[entry] = { day = nowDay, n = entry.scans, w = window, st = st }
	return st
end

function Market:ComputeStats(entry, nowDay, window)
	local minDay = nowDay - ClampWindow(window)
	ClearArray(scratchPrices)
	ClearArray(scratchRecent)
	for dayIdx, val in ns.Days.Each(entry.days) do
		if IsFiniteNumber(dayIdx) and dayIdx > minDay and dayIdx <= nowDay and IsValidPrice(val) then
			scratchPrices[#scratchPrices + 1] = val
			if dayIdx > nowDay - Market.TREND_DAYS then scratchRecent[#scratchRecent + 1] = val end
		end
	end
	local activeDays = #scratchPrices

	local scans = IsFiniteNumber(entry.scans) and entry.scans or 0
	if activeDays < Market.MIN_DAYS or scans < Market.MIN_SCANS then
		return {
			ready = false,
			days = activeDays,
			scans = scans,
			neededDays = max(0, Market.MIN_DAYS - activeDays),
			neededScans = max(0, Market.MIN_SCANS - scans),
		}
	end

	local marketValue = Median(scratchPrices)
	if not marketValue or marketValue <= 0 then return nil end
	-- a falling market (#95): the median of the last days, when lower, so an old median that the
	-- market has left behind does not make flips
	local windowValue, recent = marketValue, Median(scratchRecent)
	if recent and recent > 0 and recent < marketValue then marketValue = recent end

	local confidence = "Low"
	if scans >= 10 and activeDays >= 7 then
		confidence = "High"
	elseif scans >= 5 and activeDays >= 4 then
		confidence = "Medium"
	end
	return { ready = true, marketValue = marketValue, days = activeDays, scans = scans, confidence = confidence,
		windowValue = windowValue, trend = marketValue < windowValue or nil }
end

-- What one unit brings when sold at the market value, after the auction house cut.
function Market:NetValue(marketValue)
	return floor((marketValue or 0) * (1 - Market.AH_CUT))
end

-- Zero-allocation flip check against ready stats: returns qualifying, netValue, netProfit, discountPct
-- and, when it does not qualify, the rule that dropped it: "days", "discount" or "net".
-- Thin markets (#95): a price history needs the minimum days of Settings > Market Flips. Auctionator's
-- latest price alone has no days of history, so it makes no flips on its own (#95, 4a).
function Market:JudgeFlipFast(db, stats, buyoutUnitPrice)
	if not (stats and stats.ready and IsFiniteNumber(stats.marketValue) and stats.marketValue > 0) then return false end
	if not IsFiniteNumber(buyoutUnitPrice) or buyoutUnitPrice <= 0 then return false end
	local netValue = self:NetValue(stats.marketValue)
	local netProfit = floor(netValue - buyoutUnitPrice)
	local discountPct = (stats.marketValue - buyoutUnitPrice) / stats.marketValue * 100
	local cfg = type(db) == "table" and db.marketSettings
	local minDisc = (cfg and IsFiniteNumber(cfg.minDiscountPct)) and cfg.minDiscountPct or 30
	local minNet = (cfg and IsFiniteNumber(cfg.minNetProfit)) and cfg.minNetProfit or 5000
	local why = nil
	if (stats.days or 0) < self:MinDays(db) then
		why = "days"
	elseif discountPct < minDisc then
		why = "discount"
	elseif netProfit < minNet then
		why = "net"
	end
	return why == nil, netValue, netProfit, discountPct, why
end

local planList, planStats = {}, { ready = true }
local function ByUnit(p, q) return p[1] < q[1] end

-- The next price level (#95): a flip is bought to post again, and it sells only below the
-- cheapest auction left once it is bought. So the cheapest auctions of a listing count as a flip
-- only when they lie clearly (minimum discount and net profit) below the next price level above
-- them, or below the market value when that is lower. When the whole listing sits at its low,
-- nothing is left above it: no flip, the market value is out of date.
-- list: { { unit price, units, own }, ... } of one item, in any order (left as it is).
-- Returns a plan: ok, why ("days", "discount", "net", "listings", "volume", "level", "stale"), flat (the whole listing at one price), maxUnit (the dearest unit price to
-- buy), units, cost, next (next price level), resale (the price it sells at), net (per unit after
-- the cut), marketValue and days.
-- cap (optional): the most units to buy (an item you may carry only a few of, #95). Only whole
-- price levels within it count: units left at the same price would undercut the resale.
-- volume (optional): what the market takes in the days of Settings > Market Flips (#95). The plan
-- keeps the cheapest that many units; units and cost count only those (why "volume" below 1).
-- A listing with fewer auctions by other players than Settings > Market Flips asks is a thin
-- market (why "listings").
-- o (optional, round 20): what is known of the item for Market:FlipQty (kind, perDay, source,
-- unitDays, listed). With it the units to buy follow FlipQty instead of volume alone, plan.qty
-- holds its reasons, and a listing mostly below the market value is no flip (why "stale").
function Market:PlanFlip(db, stats, list, cap, volume, o)
	local plan = { ok = false, units = 0, cost = 0 }
	if not (stats and stats.ready and IsFiniteNumber(stats.marketValue) and stats.marketValue > 0) or type(list) ~= "table" then
		plan.why = "days"
		return plan
	end
	plan.marketValue, plan.days = stats.marketValue, stats.days
	ClearArray(planList)
	for _, row in ipairs(list) do
		if type(row) == "table" and not row[3] and IsValidPrice(row[1]) and IsFiniteNumber(row[2]) and row[2] > 0 then
			planList[#planList + 1] = row
		end
	end
	local n = #planList
	if n == 0 then
		plan.why = "discount"
		return plan
	end
	table.sort(planList, ByUnit)
	-- the cheapest auction against the market value: the reason when it fails there already
	local ok, _, _, _, why = self:JudgeFlipFast(db, stats, planList[1][1])
	if not ok then
		plan.why = why
		return plan
	end
	if n < self:MinListings(db) then
		plan.why = "listings"
		ClearArray(planList)
		return plan
	end
	if volume and volume < 1 then
		plan.why = "volume"
		ClearArray(planList)
		return plan
	end
	plan.why = "level"
	planStats.days, planStats.scans, planStats.source = stats.days, stats.scans, stats.source
	-- the most auctions that still lie clearly below the price level left above them
	local within = n - 1 -- the most auctions (cheapest first) whose units fit the cap
	if cap then
		local units = 0
		for i = 1, n - 1 do
			units = units + planList[i][2]
			if units > cap then
				within = i - 1
				break
			end
		end
	end
	plan.cap, plan.volume = cap, volume
	for k = within, 1, -1 do
		local unit, nextUnit = planList[k][1], planList[k + 1][1]
		if nextUnit > unit then
			planStats.marketValue = min(stats.marketValue, nextUnit)
			local fits, net = self:JudgeFlipFast(db, planStats, unit)
			if fits then
				plan.ok, plan.why, plan.maxUnit, plan.next, plan.resale, plan.net = true, nil, unit, nextUnit, planStats.marketValue, net
				local limit = volume
				if o then
					local cheap, supply = 0, 0
					for i = 1, n do
						supply = supply + planList[i][2]
						if i <= k then cheap = cheap + planList[i][2] end
					end
					o.confidence = stats.confidence
					limit, plan.qty = self:FlipQty(db, o, cheap, supply, volume)
					if limit < 1 then
						plan.ok, plan.why, plan.maxUnit, plan.next, plan.resale, plan.net = false, "stale", nil, nil, nil, nil
						break
					end
				end
				for i = 1, k do
					local take = planList[i][2]
					if limit then take = min(take, limit - plan.units) end
					if take <= 0 then break end
					plan.units = plan.units + take
					plan.cost = plan.cost + planList[i][1] * take
					plan.maxUnit = planList[i][1]
				end
				break
			end
		end
	end
	-- nothing above the low: the whole listing sits at one price
	if not plan.ok and plan.why ~= "stale" and planList[n][1] <= planList[1][1] then plan.flat = true end
	ClearArray(planList)
	return plan
end

local LOWER = { High = "Medium", Medium = "Low", Low = "Low" }

-- How many units of a flip to buy (round 20). Explainable and careful:
-- - recipes, gear and other items that do not stack: 1, unless your own sales show more than one a
--   day; then what sells in the days of Settings > Market Flips;
-- - stackable goods: what the market takes in those days (volume, ns.FlipVolume);
-- - a thin market (fewer days of listing counts than the minimum days, or fewer than THIN_LISTED
--   units listed on a usual day; not with your own sales): at most 1;
-- - cheap units above CHEAP_HALF of the listing: half of it and the confidence one step lower; at
--   CHEAP_SKIP or more: 0, the market value is probably out of date;
-- - never more than the cheap units.
-- o: kind ("recipe", "gear", "single", "stack"), perDay, source ("sales", "listed"), unitDays,
-- listed, confidence. cheap: the units below the price level it sells at; supply: all units of
-- other players. Returns the units and the reasons { want, cheap, supply, kind, rule, perDay,
-- source, days, thin ("days", "listed"), unitDays, listed, stale ("half", "skip"), confidence }.
function Market:FlipQty(db, o, cheap, supply, volume)
	local days = self:VolumeDays(db)
	local perDay = IsFiniteNumber(o.perDay) and o.perDay > 0 and o.perDay or nil
	local q = { cheap = cheap, supply = supply, kind = o.kind or "single", perDay = perDay, source = o.source,
		days = days, unitDays = o.unitDays or 0, listed = o.listed }
	local want
	if q.kind == "stack" then
		want, q.rule = volume or 1, "sells"
	elseif o.source == "sales" and perDay and perDay > 1 then
		want, q.rule = max(1, floor(perDay * days)), "sells"
	else
		want, q.rule = 1, q.kind
	end
	if o.source ~= "sales" then
		if q.unitDays < self:MinDays(db) then
			q.thin = "days"
		elseif not (IsFiniteNumber(o.listed) and o.listed >= Market.THIN_LISTED) then
			q.thin = "listed"
		end
	end
	if q.thin then want = min(want, 1) end
	local share = supply > 0 and cheap / supply or 0
	if share >= Market.CHEAP_SKIP then
		q.stale, want = "skip", 0
	elseif share > Market.CHEAP_HALF then
		q.stale, want = "half", max(1, floor(want / 2))
		q.confidence = LOWER[o.confidence or "Low"] or "Low"
	end
	want = max(0, min(want, cheap))
	q.want = want
	return want, q
end

-- The flip check of a unit price against ready stats (GetStats). Separate from EvaluateFlip so
-- a full scan looks up the stats of an item once and checks each of its auctions with them.
function Market:JudgeFlip(db, stats, buyoutUnitPrice)
	if not (stats and stats.ready and IsFiniteNumber(stats.marketValue) and stats.marketValue > 0) then return nil end
	if not IsFiniteNumber(buyoutUnitPrice) or buyoutUnitPrice <= 0 then return nil end
	local qualifying, netValue, netProfit, discountPct = self:JudgeFlipFast(db, stats, buyoutUnitPrice)
	return {
		ready = true,
		qualifying = qualifying,
		marketValue = stats.marketValue,
		netValue = netValue,
		netProfit = netProfit,
		discountPct = discountPct,
		confidence = stats.confidence,
		source = stats.source,
		days = stats.days,
		scans = stats.scans,
		trend = stats.trend,
		windowValue = stats.windowValue,
	}
end

-- stats: optional, looked up already (ns.FlipStats adds Auctionator's price); else GetStats.
function Market:EvaluateFlip(db, itemKey, buyoutUnitPrice, nowTs, stats)
	local okDB = self:EnsureDB(db)
	if not okDB or not IsFiniteNumber(buyoutUnitPrice) or buyoutUnitPrice <= 0 then
		return nil
	end
	stats = stats or self:GetStats(okDB, itemKey, nowTs)
	if not stats then return nil end
	if not stats.ready then return stats end
	return self:JudgeFlip(okDB, stats, buyoutUnitPrice)
end

-- The units other players list on a day, the median over the days of the market value window
-- (#95, the volume cap), or nil before any day has a count; then the number of days with a count.
function Market:ListedPerDay(db, itemKey, nowTs)
	local okDB = self:EnsureDB(db)
	if not okDB or not itemKey or IsSecret(itemKey) then return nil end
	local entry = okDB.marketHistory[tostring(itemKey)]
	if type(entry) ~= "table" or not ns.Days.Is(entry.units) then return nil end
	local nowDay = self:GetDayIndex(nowTs)
	local minDay = nowDay - ClampWindow(okDB.marketSettings.windowDays)
	ClearArray(scratchRecent)
	for dayIdx, n in ns.Days.Each(entry.units) do
		if IsFiniteNumber(dayIdx) and dayIdx > minDay and dayIdx <= nowDay and IsFiniteNumber(n) and n > 0 then
			scratchRecent[#scratchRecent + 1] = n
		end
	end
	local med, n = Median(scratchRecent), #scratchRecent
	ClearArray(scratchRecent)
	return med, n
end

-- Days with any price reading in the market value window: the empty Market Flips tab says how far
-- the history is.
function Market:HistoryDays(db, nowTs)
	local okDB = self:EnsureDB(db)
	if not okDB then return 0 end
	local nowDay, n = self:GetDayIndex(nowTs), 0
	local window = ClampWindow(okDB.marketSettings.windowDays)
	for dayIdx in pairs(okDB.marketDays) do
		if IsFiniteNumber(dayIdx) and dayIdx > nowDay - window and dayIdx <= nowDay then n = n + 1 end
	end
	return n
end

-- Once: the daily median prices VendorFloor kept before 1.2 (db.prices, up to 14 days per
-- item) start the history, so flips show without waiting three days. Each day counts as
-- one reading.
function Market:SeedFromPrices(db)
	local okDB = self:EnsureDB(db)
	if not okDB or okDB.marketSeeded then return end
	okDB.marketSeeded = true
	for pk, h in pairs(okDB.prices or {}) do
		local key = type(pk) == "string" and not pk:find("^table:") and pk or nil
		if key and ns.Days.Is(h) and okDB.marketHistory[key] == nil then
			local entry = { days = {}, scans = 0, lastDay = 0 }
			for dayIdx, val in ns.Days.Each(h) do
				if IsFiniteNumber(dayIdx) and IsValidPrice(val) then
					local rounded = floor(val + 0.5)
					if rounded > 0 then
						entry.days[dayIdx] = rounded
						entry.scans = entry.scans + 1
						if dayIdx > entry.lastDay then entry.lastDay = dayIdx end
						okDB.marketDays[dayIdx] = true
					end
				end
			end
			entry.days = ns.Days.Close(entry.days)
			if entry.scans > 0 then okDB.marketHistory[key] = entry end
		end
	end
end
