-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Own auction sales: what you post (hooked from the auction house, works with any auction addon),
-- when a buyer is found and what expires. From this VendorFloor learns how fast an item
-- sells, at what price it really sold, and how often it sells at all. Disenchant materials
-- and crafted items are then valued at the price that sold, times the share that sells.
-- Sales and expiries are read from the mailbox, also those while you were offline.

local _, ns = ...
local ipairs, next, pairs, pcall, select, setmetatable, type, wipe =
	ipairs, next, pairs, pcall, select, setmetatable, type, wipe
local abs, floor, max, min = math.abs, math.floor, math.max, math.min
local tremove, tsort, tconcat = table.remove, table.sort, table.concat
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local GetItemInfo = ns.GetItemInfo

local KEEP = 3 * 86400   -- posted auctions are forgotten after this (longest duration is 24 h)
local FRESH = 3 * 86400  -- a sold price counts this long
local MIN_ENDED = 3      -- ended auctions needed before the sell rate counts
local MAIL_DAYS = 30
local SEEN_KEEP = (MAIL_DAYS + 1) * 86400
-- The countdown of a sale's mail runs from the sale, though the mail comes an hour later (Ben's data, Jan 1: with that
-- hour taken off too, half of his 2 h auctions had sold before they were posted; the auction house's own sale times
-- were 60 minutes later in 46 of 49 cases).
local SALE_MAIL_OFFSET = MAIL_DAYS * 86400
local EARLY = 900        -- a mail's sale time is about right: this much before the post is still that post
local DAY_KEEP = 30      -- days of units sold kept per item
local RATE_DAYS = 7      -- units per day: the average over the last 7 days
local RATE_MIN_DAYS = 3  -- ... once you have posted the item for 3 days

local function Day(t) return floor(t / 86400) end

-- db.sales[itemID] = { posts, units, sold = buyer messages, firstN = auctions with a sale,
--   firstSum = seconds from posting to the first buyer (summed), expired, price, priceAt,
--   from = day of the first post since units per day are kept, days = { [day] = units sold } }
local function Entry(id)
	db.sales = db.sales or {}
	local e = db.sales[id]
	if not e then
		e = { posts = 0, units = 0, sold = 0, firstN = 0, firstSum = 0, expired = 0 }
		db.sales[id] = e
	end
	return e
end

local function Secret(v) return issecretvalue and issecretvalue(v) end

local function CleanNum(v)
	if type(v) == "number" and not Secret(v) then return v end
end

local function PositiveNum(v)
	if type(v) == "number" and not Secret(v) and v > 0 then return v end
end

local function CleanStr(v)
	if type(v) == "string" and not Secret(v) then return v end
end

---------------------------------------------------------------------------
-- One history per item, a random suffix its own (Ben, Dec 26: how often an item is posted decides
-- whether its price has to come down). db.sellHist[key] = { id, name, pk, posted, sold, expired,
-- cancelled (auctions), lastSold, took = seconds from posting to the buyer (summed over tookN sales), at, log = { { kind, unit price, when, posted at }, ... } }.
-- key: ns.HistoryKey, the same as of your own prices (ns.OwnKey). db.sales stays what it was: units
-- per day, the first buyer and the sell rate per item ID, all suffixes together.
--
-- Everything that values an item for resale asks ns.ResalePrice: the Sell proposal, Your auctions,
-- group prices and material values, Market Flips, the buy-below offer, craft products and disenchant
-- materials. The rule: only an auction that ran out counts as a failure (a cancel does not). The
-- second-lowest price of the failures since your last sale (at most FAIL_DAYS old) was too high
-- twice: the resale price is at most that less STEP. Two more failures there lower it again, a sale
-- clears it. Copies posted together at one price are one try.
---------------------------------------------------------------------------

local STEP, FAILS, FAIL_DAYS, TOGETHER = 0.05, 2, 14, 3600
local LOG, HIST_KEEP = 20, 180 * 86400
local LATE = 0.75 -- the share of its time after which a cancelled auction counts as one that ran out
local suffixKeys -- price key of a suffix item -> history key, built when asked for

-- The item ID of a plain item, "ID:full name" of a variant; nil while the item's data is not loaded.
function ns.HistoryKey(id, name)
	local base = id and GetItemInfo(id)
	if not base then return nil end
	if name and name ~= "" and name ~= base then return id .. ":" .. name end
	return id
end

-- The time in the auction house (Ben, Dec 27): h.air = seconds listed in all, h.airSold = sales in them
-- (GroupLearn.lua: how long a sale takes). Copies listed at the same time count once (h.airTo = counted
-- up to). Since the last sale: h.airNew = seconds, h.airLow = the lowest price asked. Every AIR_TIME of
-- them without a sale brings the price down hard, to AIR_CUT of the lowest one asked: h.airLimit, with
-- h.airFailed that price and h.airAt the last time it ran out.
local AIR_TIME, AIR_CUT, SOLD_LEAST = 24 * 3600, 0.7, 900
local function Listed(h, kind, price, at, from)
	if kind == "posted" or not (at and from) then return end
	local more = max(at - max(from, h.airTo or 0), 0)
	h.airTo = max(h.airTo or 0, at)
	if kind == "sold" then
		h.air, h.airSold = (h.air or 0) + max(more, SOLD_LEAST), (h.airSold or 0) + 1
		h.airNew, h.airLow, h.airLimit, h.airFailed, h.airSteps, h.airAt = nil, nil, nil, nil, nil, nil
		return
	end
	h.air, h.airNew = (h.air or 0) + more, (h.airNew or 0) + more
	if price then h.airLow = min(h.airLow or price, price) end
	if kind == "expired" then h.airAt = at end
	local steps = floor(h.airNew / AIR_TIME)
	if steps > (h.airSteps or 0) and h.airLow then
		h.airSteps, h.airFailed = steps, h.airLow
		h.airLimit = max(floor(min(h.airLow, h.airLimit or h.airLow) * AIR_CUT), 1)
	end
end

-- Once: late cancels of the 2 h posts before they were marked.
function ns.MarkLateCancels()
	if not db or db.lateCancels then return end
	db.lateCancels = 1
	for _, h in pairs(type(db.sellHist) == "table" and db.sellHist or {}) do
		for _, x in ipairs(h.log or {}) do
			local up = x[1] == "cancelled" and x[3] and x[4] and x[3] - x[4] or 0
			if up >= LATE * 7200 and up <= 7500 then x[5], h.late = true, true end
		end
	end
end

-- Once: sales booked from the mail stood an hour too early (SALE_MAIL_OFFSET). Moved: those an hour later still
-- within the 2 h they were posted for (8 h and 24 h where the journal knows it). With them the hours listed until a
-- sale and the time of the last one: tries that ran out before a sale counted as tries since.
local EARLY_BY = 3600
function ns.FixSaleTimes()
	if not db or db.saleTimeFix then return end
	db.saleTimeFix = 1
	for _, h in pairs(type(db.sellHist) == "table" and db.sellHist or {}) do
		local last
		for _, x in ipairs(h.log or {}) do
			if x[1] == "sold" and x[3] and x[4] then
				if x[3] - x[4] <= 7200 - EARLY_BY then
					local was = max(x[3] - x[4], SOLD_LEAST)
					x[3] = x[3] + EARLY_BY
					if h.airSold then h.air = (h.air or 0) + max(x[3] - x[4], SOLD_LEAST) - was end
				end
				last = max(last or 0, x[3])
			end
		end
		if last and h.lastSold and last > h.lastSold and last - h.lastSold <= EARLY_BY then h.lastSold = last end
	end
	local hours = { 2, 8, 24 }
	for i, line in ipairs(type(db.sellLog) == "table" and db.sellLog or {}) do
		local head, at, posted, mid, dur, tail = tostring(line):match("^(sold;%d+;%d+;)(%d+);(%d+);([^;]*;[^;]*;)(%d+)(;.*)$")
		if head and tonumber(at) - tonumber(posted) <= (hours[tonumber(dur)] or 2) * 3600 - EARLY_BY then
			db.sellLog[i] = head .. ("%d"):format(tonumber(at) + EARLY_BY) .. ";" .. posted .. ";" .. mid .. dur .. tail
		end
	end
end

-- Once: the hours from the history kept so far.
function ns.CountAirTime()
	if not db or db.airTime then return end
	db.airTime = 1
	for _, h in pairs(type(db.sellHist) == "table" and db.sellHist or {}) do
		local log = {}
		for i, x in ipairs(h.log or {}) do log[i] = x end
		tsort(log, function(a, b) return (a[3] or 0) < (b[3] or 0) end)
		for _, x in ipairs(log) do Listed(h, x[1], x[2], x[3], x[4]) end
	end
end

-- The journal (Ben, Dec 27: which items sell well, fast or badly): one line for each auction that
-- ended, for looking at what sells (slot, price, competition, time of day). h.log keeps 20 entries per
-- item only. db.sellLog[i] = "kind;id;price;at;posted at;low when posted;rule;duration;vendor price;name"
local JOURNAL = 5000
function ns.Journal(kind, o, price, at)
	if kind == "posted" or not o.id then return end
	db.sellLog = type(db.sellLog) == "table" and db.sellLog or {}
	local log = db.sellLog
	log[#log + 1] = tconcat({ kind, o.id, price or 0, at or 0, o.at or 0, o.low or 0, o.rule or "", o.dur or 0,
		select(11, GetItemInfo(o.id)) or 0, o.name or "" }, ";")
	if #log > JOURNAL + 200 then
		local keep = {}
		for i = #log - JOURNAL + 1, #log do keep[#keep + 1] = log[i] end
		db.sellLog = keep
	end
end

-- What the items of your sales are, by item ID: "class;subclass;slot;level;quality;vendor price;item
-- level;name". The saved file alone then tells belts from robes. A few items at a time; those the
-- client does not know yet are asked for and come in a later pass.
function ns.FillFacts(pass)
	if not (db and C_Timer and C_Timer.After) then return end
	db.itemFacts = type(db.itemFacts) == "table" and db.itemFacts or {}
	local facts, ids, seen = db.itemFacts, {}, {}
	local function Want(id)
		if type(id) == "number" and not facts[id] and not seen[id] then seen[id], ids[#ids + 1] = true, id end
	end
	for _, h in pairs(type(db.sellHist) == "table" and db.sellHist or {}) do Want(h.id) end
	for id in pairs(type(db.sales) == "table" and db.sales or {}) do Want(id) end
	local i = 0
	local function Some()
		for _ = 1, 40 do
			i = i + 1
			local id = ids[i]
			if not id then
				if (pass or 1) < 5 and ids[1] then C_Timer.After(20, function() ns.FillFacts((pass or 1) + 1) end) end
				return
			end
			local name, _, quality, ilvl, level, _, _, _, loc, _, sell, classID, sub = GetItemInfo(id)
			if name then
				facts[id] = tconcat({ classID or "", sub or "", loc or "", level or 0, quality or 0, sell or 0, ilvl or 0, name }, ";")
			elseif C_Item and C_Item.RequestLoadItemDataByID then
				pcall(C_Item.RequestLoadItemDataByID, id)
			end
		end
		C_Timer.After(0.2, Some)
	end
	Some()
end

-- The deposits lost on what you hold (Ben, Dec 28: once they eat up the profit, posting has to end):
-- h.fees = copper lost by posts that ran out or were cancelled, h.feeN = how many, h.feesAt = the last.
-- A sale takes its share along; a purchase with none left of the item starts anew (ns.FeesFresh).
-- Before this was counted: the posts in the log since the last sale, at the deposit of a 2 h post.
local FEE_DAYS = 14
local function Units(id, key)
	local n, get = 0, C_Item and C_Item.GetItemCount
	for _, x in ipairs(db.open or {}) do
		-- a sold post stays in the list for days: of gear nothing is left in it
		if x.id == id and (x.key or ns.HistoryKey(x.id, x.name)) == key and not (x.hit and ns.IsGearInstant and ns.IsGearInstant(id)) then
			n = n + (x.qty or 1)
		end
	end
	return n + (get and tonumber((get(id))) or 0)
end
local function Fees(h)
	if h.fees then return end
	local n, now = 0, time()
	for _, x in ipairs(h.log or {}) do
		if (x[1] == "expired" or x[1] == "cancelled") and (x[3] or 0) > (h.lastSold or 0) and now - (x[3] or 0) < 3 * 86400 then n = n + 1 end
	end
	local one = n > 0 and h.id and ns.UnitDeposit and ns.UnitDeposit(h.id, 1) or 0
	h.fees, h.feeN, h.feesAt = floor(n * one + 0.5), n, now
end
local function Fee(kind, h, o, at)
	Fees(h)
	if kind == "sold" then
		local held = max(Units(o.id, o.key or ns.HistoryKey(o.id, o.name)), o.qty or 1)
		local stay = 1 - (o.qty or 1) / held
		h.fees, h.feeN = floor(h.fees * stay + 0.5), floor((h.feeN or 0) * stay + 0.5)
	elseif (kind == "expired" or kind == "cancelled") and o.deposit then
		h.fees, h.feeN, h.feesAt = h.fees + o.deposit, (h.feeN or 0) + 1, max(h.feesAt or 0, at)
	end
end
-- Lost per unit of the units held, and over how many posts; 0 without any.
function ns.FeesLost(key, held)
	local h = key and db and type(db.sellHist) == "table" and db.sellHist[key]
	if not h then return 0, 0 end
	Fees(h)
	if time() - (h.feesAt or 0) > FEE_DAYS * 86400 then return 0, 0 end
	return floor(h.fees / max(held or 1, 1) + 0.5), h.feeN or 0
end
-- A purchase of an item: with none left, what was lost on the last ones is over (sold to a merchant, disenchanted).
function ns.FeesFresh(id, key)
	local h = key and db and type(db.sellHist) == "table" and db.sellHist[key]
	if h and Units(id, key) == 0 then h.fees, h.feeN = 0, 0 end
end

-- kind: "posted", "sold", "expired", "cancelled"; o: the open post (key, id, name, unit, at).
local function Remember(kind, o, price, at)
	local key = o.key or ns.HistoryKey(o.id, o.name)
	if not key then return end
	db.sellHist = type(db.sellHist) == "table" and db.sellHist or {}
	local h = db.sellHist[key]
	if not h then
		h = { id = o.id, name = o.name, posted = 0, sold = 0, expired = 0, cancelled = 0, log = {} }
		-- what was counted before there was a history; gear's old counts mix its suffixes
		local e = db.sales and db.sales[o.id]
		if e and key == o.id and not (ns.IsGearInstant and ns.IsGearInstant(o.id)) then
			h.posted, h.sold, h.expired = e.posts or 0, e.firstN or 0, e.expired or 0
		end
		db.sellHist[key] = h
	end
	Fee(kind, h, o, at)
	h[kind] = (h[kind] or 0) + 1
	h.at = max(h.at or 0, at)
	if kind == "sold" and o.at and at >= o.at then h.took, h.tookN = (h.took or 0) + at - o.at, (h.tookN or 0) + 1 end
	if o.pk and h.pk ~= o.pk then h.pk, suffixKeys = o.pk, nil end
	if kind == "sold" and at >= (h.lastSold or 0) then h.lastSold, h.price = at, price or h.price end
	-- cancelled when most of its time was over: nobody bought it, a try like one that ran out (Ben, Dec 29)
	local late = kind == "cancelled" and o.at and at - o.at >= LATE * (ns.SellHours and ns.SellHours(o.dur or 1) or 2) * 3600 or nil
	if late then h.late = true end
	h.log[#h.log + 1] = { kind, price, at, o.at, late }
	ns.Journal(kind, o, price, at)
	Listed(h, kind, price, at, o.at)
	while #h.log > LOG do tremove(h.log, 1) end
	if ns.matCache then wipe(ns.matCache) end -- disenchant materials are valued by it too
end

-- The history of an item: its record with rate (share of the ended auctions that sold, from 3 on),
-- fails (tries that ran out since the last sale), failed (the price that was too high twice) and
-- limit (the most to ask now), lowest (the lowest price that ran out since then), atLowest (so many tries at it), or nil. key: ns.HistoryKey.
function ns.SellHistory(key, now)
	local h = key and db and type(db.sellHist) == "table" and db.sellHist[key]
	if not h then return nil end
	now = now or time()
	local ended = (h.sold or 0) + (h.expired or 0)
	h.rate = ended >= MIN_ENDED and h.sold / ended or nil
	h.fails, h.failed, h.limit, h.stale, h.lowest, h.atLowest = 0, nil, nil, nil, nil, nil
	-- a day in the auction house without a sale: the price comes down hard
	local function Stale()
		if h.airLimit and h.airLimit < (h.limit or math.huge) and now - (h.airAt or h.airTo or 0) < FAIL_DAYS * 86400 then
			h.limit, h.failed, h.stale = h.airLimit, h.airFailed, floor(h.airNew / 3600)
		end
		return h
	end
	if (h.expired or 0) == 0 and not h.late then return Stale() end
	local tries = {}
	for _, x in ipairs(h.log or {}) do
		if (x[1] == "expired" or x[5]) and x[2] and x[3] > (h.lastSold or 0) and now - x[3] < FAIL_DAYS * 86400 then
			local same = false
			for _, t in ipairs(tries) do
				if t[1] == x[2] and x[4] and t[2] and abs(t[2] - x[4]) < TOGETHER then same = true end
			end
			if not same then tries[#tries + 1] = { x[2], x[4] } end
		end
	end
	h.fails = #tries
	for _, t in ipairs(tries) do h.lowest = min(h.lowest or t[1], t[1]) end
	local n = 0
	for _, t in ipairs(tries) do if t[1] <= h.lowest * 1.02 then n = n + 1 end end
	h.atLowest = #tries > 0 and n or nil
	if #tries >= FAILS then
		tsort(tries, function(a, b) return a[1] < b[1] end)
		h.failed = tries[FAILS][1]
		h.limit = max(floor(h.failed * (1 - STEP) + 1e-6), 1)
	end
	return Stale()
end

-- What an item can be counted to sell for, given price: no more than its history allows, never
-- below least (the break-even and the vendor level). Second result: the history when it lowered it.
function ns.ResalePrice(price, key, least)
	local h = price and ns.SellHistory(key)
	if not (h and h.limit and price > h.limit) then return price end
	local to = max(h.limit, least or 1)
	if to >= price then return price end
	return to, h
end

-- The history key of a price key ("ID:level:suffix:pet"); a suffix only once you posted one.
function ns.HistoryKeyOf(pk)
	local id, suffix = tostring(pk):match("^(%d+):%-?%d+:(%-?%d+):")
	if not id then return nil end
	if suffix == "0" then return tonumber(id) end
	if not suffixKeys then
		suffixKeys = {}
		for key, h in pairs(db and type(db.sellHist) == "table" and db.sellHist or {}) do
			if h.pk then suffixKeys[h.pk] = key end
		end
	end
	return suffixKeys[pk]
end

-- "5 posted, 2 sold, 2 ran out, 1 cancelled" for the tooltips.
function ns.HistoryText(h)
	return L["%d posted, %d sold, %d ran out, %d cancelled"]:format(h.posted or 0, h.sold or 0, h.expired or 0, h.cancelled or 0)
end

-- The deposit of a post: lost when it expires or is cancelled. Shown before a cancel (#97); for a
-- Market Flips purchase it comes off the flip profit then (#96, #97).
local function PostDeposit(loc, qty, duration, commodity, id)
	if not (duration and C_AuctionHouse) then return nil end
	local AH = C_AuctionHouse
	local fn = commodity and AH.CalculateCommodityDeposit or AH.CalculateItemDeposit
	if not fn then return nil end
	local ok, v
	if commodity then ok, v = pcall(fn, id, duration, qty or 1) else ok, v = pcall(fn, loc, duration, qty or 1) end
	return ok and PositiveNum(v) or nil
end

local lastPost -- the post recorded last, for ns.PostNotSent

local function OnPost(loc, qty, unit, duration, commodity)
	if not (db and loc and C_Item and C_Item.GetItemID) then return end
	local id = C_Item.GetItemID(loc)
	if not id then return end
	-- the name of the item itself: with its suffix ("of the Bear") as in the mails, and
	-- there even while the item's data is not cached (#68); GetItemInfo is the fallback
	local name = C_Item.GetItemName and CleanStr(C_Item.GetItemName(loc)) or GetItemInfo(id)
	if not name then return end
	local u = PositiveNum(unit)
	local unitVal = u and floor(u + 0.5) or nil
	local e = Entry(id)
	e.units = e.units + (qty or 1)
	e.from = e.from or Day(time())
	db.open = db.open or {}
	local o = { id = id, name = name, unit = unitVal, at = time(), char = ns.CharKey and ns.CharKey() or nil, deposit = PostDeposit(loc, qty, duration, commodity, id), qty = commodity and qty or nil }
	o.key = ns.HistoryKey(id, name)
	-- bought on Snipe for a merchant and posted instead (Better.lua): its sale counts for Snipe (Trade.lua)
	local paid = db.paid and db.paid[o.key]
	if not paid and ns.SnipeToPost and (not ns.FlipHolding or (ns.FlipHolding(id) or 0) == 0) then
		local n = min(ns.SnipeToPost(id), qty or 1)
		if n > 0 then o.snipe, o.of = n, qty or 1 end
	end
	local info = ns.postInfo
	if info then o.low, o.rule, o.dur, ns.postInfo = info.low, info.rule, info.dur, nil end
	if not commodity and ns.DealKey and C_AuctionHouse.GetItemKeyFromItem then
		local ok, k = pcall(C_AuctionHouse.GetItemKeyFromItem, loc)
		if ok and type(k) == "table" and CleanNum(k.itemID) and (CleanNum(k.itemSuffix) or 0) ~= 0 then o.pk = ns.DealKey(k) end
	end
	db.open[#db.open + 1] = o
	Remember("posted", o, unitVal, o.at)
	e.posts = e.posts + 1
	lastPost = { o = o, units = qty or 1 }
end

-- The auction house warned about the price of the post just made and you did not confirm it: the
-- hooks below ran already, so it is taken out of the open posts, the counts and the history.
function ns.PostNotSent(id)
	local last = lastPost
	local open = db and db.open
	if not (last and open and last.o.id == id and open[#open] == last.o) then return end
	lastPost, open[#open] = nil, nil
	local e, o = Entry(id), last.o
	e.posts, e.units = max(e.posts - 1, 0), max(e.units - last.units, 0)
	local h = db.sellHist and db.sellHist[o.key or ns.HistoryKey(o.id, o.name)]
	if not h then return end
	h.posted = max((h.posted or 0) - 1, 0)
	for i = #h.log, 1, -1 do
		if h.log[i][1] == "posted" and h.log[i][3] == o.at then
			tremove(h.log, i)
			break
		end
	end
end

if C_AuctionHouse and hooksecurefunc then
	if C_AuctionHouse.PostCommodity then
		hooksecurefunc(C_AuctionHouse, "PostCommodity", function(loc, duration, qty, unit)
			pcall(OnPost, loc, qty, unit, duration, true)
		end)
	end
	if C_AuctionHouse.PostItem then
		hooksecurefunc(C_AuctionHouse, "PostItem", function(loc, duration, qty, _, buyout)
			qty = qty or 1
			pcall(OnPost, loc, qty, buyout and buyout / max(qty, 1), duration, false)
		end)
	end
end

-- "Auction expired: %s" -> Lua pattern with one capture
local function Pattern(fmt)
	if type(fmt) ~= "string" then return nil end
	-- "%s" and positional "%1$s" both become the capture
	local p = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%%d+%%%$s", "(.+)"):gsub("%%%%s", "(.+)")
	return "^" .. p .. "$"
end

-- The oldest posted auction of this name, preferring one without a buyer yet: a sold
-- auction stays listed until it ends, but a new buyer or an expiry belongs to the next one.
local function Oldest(name)
	local open = db.open
	if not open then return nil end
	local first, firstI
	for i, o in ipairs(open) do
		if o.name == name then
			if not o.hit then return o, i end
			if not first then first, firstI = o, i end
		end
	end
	return first, firstI
end

-- The post a mail tells of (Ben's data, Jan 1: with several posts of one item some mails were booked to another post of
-- it, with its price; a 2 h post that "sold" after 8 h). One that ran out at `at` was posted its hours before; one sold
-- at `at` was up then, of several the one at that price. Nothing fits (after the realm was down auctions run longer): the
-- oldest, as before.
local function PostAt(name, kind, at, unit)
	local best, bestI, score
	for i, o in ipairs(at and db.open or {}) do
		if o.name == name and o.at and not (o.hit and (kind == "sold" or ns.IsGearInstant and ns.IsGearInstant(o.id))) then
			local ends, s = o.at + (ns.SellHours and ns.SellHours(o.dur or 1) or 2) * 3600, nil
			if kind == "expired" then
				if abs(ends - at) <= EARLY then s = abs(ends - at) + (o.hit and EARLY or 0) end
			elseif at >= o.at - EARLY and at <= ends + EARLY then
				s = (unit and o.unit and abs(o.unit - unit) > 1) and 1 or 0 -- several alike: the oldest
			end
			if s and (not score or s < score) then best, bestI, score = o, i, s end
		end
	end
	if best then return best, bestI end
	return Oldest(name)
end

local function Purge()
	local now = time()
	local open = db.open
	if open then
		local w, n = 0, 0
		for i, o in ipairs(open) do
			n = i
			if now - o.at < KEEP or ns.Lost.Waiting(o, now) then
				w = w + 1
				open[w] = o
			end
		end
		for i = w + 1, n do open[i] = nil end
	else
		db.open = {}
	end
	local oldest = Day(now) - DAY_KEEP
	for _, e in pairs(db.sales or {}) do
		if type(e) == "table" and type(e.days) == "table" then
			for day in pairs(e.days) do
				if type(day) ~= "number" or day < oldest then e.days[day] = nil end
			end
		end
	end
	for key, h in pairs(type(db.sellHist) == "table" and db.sellHist or {}) do
		if type(h) ~= "table" or now - (h.at or 0) > HIST_KEEP then db.sellHist[key], suffixKeys = nil, nil end
	end
	local seenMail = db.seenMail
	if type(seenMail) == "table" then
		for key, entry in pairs(seenMail) do
			local at = type(entry) == "table" and entry.at or entry
			if type(at) ~= "number" or now - at > SEEN_KEEP then
				seenMail[key] = nil
			end
		end
	end
end

-- A sale or an expiry, matched to the oldest posted auction of that name.
-- Returns what the units sold had cost, nil unless the cost of all of them is known (Mailbox.lua).
local function Sold(name, unit, at, qty)
	local o = PostAt(name, "sold", at, unit)
	if not o then return end
	local e = Entry(o.id)
	local saleAt = at or time()
	local price = (type(unit) == "number" and unit > 0) and unit or o.unit
	if not o.hit then
		Remember("sold", o, price, saleAt)
	else -- another buyer of the same auction: it still sells
		local h = ns.SellHistory(o.key or ns.HistoryKey(o.id, o.name))
		if h and saleAt > (h.lastSold or 0) then h.lastSold, h.price = saleAt, price end
	end
	e.sold = e.sold + 1
	-- units sold per day (#87: how much to post at once)
	if qty and qty > 0 then
		local day = Day(saleAt)
		e.days = e.days or {}
		e.days[day] = (e.days[day] or 0) + qty
		if not e.from or day < e.from then e.from = day end
	end
	if not o.hit then
		o.hit = true
		e.firstN = e.firstN + 1
		e.firstSum = e.firstSum + max(0, saleAt - o.at)
	end
	unit = (type(unit) == "number" and unit > 0) and unit or o.unit
	if unit and unit > 0 and saleAt >= (e.priceAt or 0) then
		e.price, e.priceAt = unit, saleAt
	end
	-- a Market Flips purchase sold: into the Market Flips totals (Trade.lua, #96)
	local flips = ns.FlipHolding and ns.FlipHolding(o.id) or 0
	local held = db.flipBought and db.flipBought[o.id]
	local known, spent = min(qty or 1, flips), 0
	if held and known > 0 then spent = held.cost / held.units * known end
	if ns.GroupBook and held and flips > 0 then
		local n = min(qty or 1, flips)
		ns.GroupBook.Sold("rest", o.id, o.name, n, held.cost / held.units * n, unit)
	end
	if ns.RecordFlipSale then ns.RecordFlipSale(o.id, qty or 1, unit) end
	-- then what the crafting tab's runs made (CraftPlan.lua): each unit sold counts once
	local rest = (qty or 1) - min(qty or 1, flips)
	if ns.CraftPlan and ns.CraftPlan.Sold then
		local made, cost = ns.CraftPlan.Sold(o.id, rest, unit, o.at)
		rest, known, spent = rest - made, known + made, spent + (cost or 0)
	end
	-- then what Snipe bought: at the merchant's price or above, booked like a sale to one
	local of = o.of or o.qty or o.snipe or 1
	o.of = o.snipe and of or nil
	if ns.SnipeSold then
		local n, cost = ns.SnipeSold(o, rest, unit)
		rest, known, spent = rest - n, known + n, spent + cost
	end
	-- the units sold are gone from the post, whoever they were booked for: their deposit is not lost
	if o.snipe then
		o.gone = (o.gone or 0) + (qty or 1)
		o.snipe = max(min(o.snipe, of - o.gone), 0)
	end
	-- what was neither comes off your other purchases (Targets.lua)
	if ns.Paid then ns.Paid.Take(o.key or ns.HistoryKey(o.id, o.name), rest, function(group, units, cost)
		ns.GroupBook.Sold(group, o.id, o.name, units, cost, unit)
		known, spent = known + units, spent + cost
	end) end
	-- sales below what they cost, in a row: Buy > Groups stops buying it (GroupLearn.lua S.Held)
	local h = known > 0 and unit and unit > 0 and db.sellHist and db.sellHist[o.key or ns.HistoryKey(o.id, o.name)]
	if h then h.losses = unit * known * (ns.AH_CUT or 0.95) < spent and (h.losses or 0) + 1 or nil end
	return known >= (qty or 1) and spent or nil
end

-- The open post of an auction of yours (#97): same item, the same unit price first, oldest first;
-- posts in taken are skipped (already matched to another auction). Of several commodity posts at
-- that price the one of qty units goes first: each stack has its own deposit. name: only posts of
-- this variant (its full name), when there is one.
function ns.OpenPostFor(id, unit, taken, qty, name, index)
	local open = db and db.open
	if not open then return nil end
	open = index and (index[id] or {}) or open
	if name then
		local named = false
		for _, o in ipairs(open) do if o.id == id and o.name == name and not (taken and taken[o]) then named = true end end
		if not named then name = nil end
	end
	local any, same
	for _, o in ipairs(open) do
		if o.id == id and not (taken and taken[o]) and not (name and o.name ~= name) then
			if unit and o.unit == unit then
				if not qty or o.qty == qty then return o end
				same = same or o
			end
			any = any or o
		end
	end
	return same or any
end

-- The open posts by item ID, for a caller that asks for many (Auctions.lua: 88 auctions against 454 posts).
function ns.OpenPosts()
	local by = {}
	for _, o in ipairs(db and db.open or {}) do
		local list = by[o.id] or {}
		by[o.id] = list
		list[#list + 1] = o
	end
	return by
end

-- A post that ran out or was cancelled lost its deposit (#96): the share of the Snipe units in it comes off the
-- Snipe profit, only the rest can be a Market Flips deposit (Trade.lua).
local function LostDeposit(o)
	if not o.deposit then return end
	local snipe = ns.RecordSnipeDeposit and ns.RecordSnipeDeposit(o) or 0
	if ns.RecordFlipDeposit then ns.RecordFlipDeposit(o.id, o.deposit - snipe) end
	if ns.GroupBook then ns.GroupBook.Fee(o.key or ns.HistoryKey(o.id, o.name), o.id, o.name, o.deposit - snipe) end
end

-- An auction of yours was cancelled (#97): its post is over. Returns the deposit lost (nil when
-- unknown); a Snipe or Market Flips post's deposit comes off that profit (7a).
function ns.CancelledPost(id, unit, name)
	local o = ns.OpenPostFor(id, unit, nil, nil, name)
	if not o then return nil end
	if not o.hit then Remember("cancelled", o, o.unit, time()) end
	for i, x in ipairs(db.open) do
		if x == o then tremove(db.open, i) break end
	end
	LostDeposit(o)
	return o.deposit
end

local function Expired(name, at)
	local o, i = PostAt(name, "expired", at)
	if not o then return end
	local e = Entry(o.id)
	if not o.hit then
		Remember("expired", o, o.unit, at or time())
		e.expired = e.expired + 1
	end
	LostDeposit(o)
	tremove(db.open, i)
end

-- Sales and expiries are read from the mailbox: the chat lines about them are hidden from
-- addons now (secret values). Each sale sends a mail with an invoice (item, amount, price),
-- each expiry a mail "Auction expired: <item>". Mails stay in the inbox for a while, so
-- each one is counted once (key: subject, money, expiry bucket and per-bucket count).
local EXPIRED_SUBJECT = Pattern(AUCTION_EXPIRED_MAIL_SUBJECT)

local function ResolveMailKey(seenMail, prefix, bucket)
	local k = prefix .. bucket
	if seenMail[k] then return k end
	local kPrev = prefix .. (bucket - 1)
	if seenMail[kPrev] then return kPrev end
	local kNext = prefix .. (bucket + 1)
	if seenMail[kNext] then return kNext end
	return k
end

-- A sale mail whose gold was taken stays in the inbox for a moment with 0 gold, so its key is a new
-- one: it was counted a second time, for nearly every sale (Ben's data, Dec 27: 1,454 sales, 1,417
-- of them twice). The occ-th such mail is one already counted when as many with gold were.
local function Emptied(seenMail, subject, bucket, occ)
	local counted, prefix = 0, subject .. "|"
	for key, entry in pairs(seenMail) do
		if key:sub(1, #prefix) == prefix then
			local money, b = key:sub(#prefix + 1):match("^(%d+)|(%d+)$")
			if money and money ~= "0" and abs(tonumber(b) - bucket) <= 1 then
				counted = counted + (type(entry) == "table" and entry.n or 1)
			end
		end
	end
	return occ <= counted
end

-- Once: takes the sales counted twice out of the counts. How many there were tells the share of the
-- sale mails with a twin of 0 gold; the mails of the last month tell the first buyers and expiries.
function ns.FixDoubleSales()
	if not db or db.saleMailFix then return end
	db.saleMailFix = 1
	local seen, sold = db.seenMail, Pattern(AUCTION_SOLD_MAIL_SUBJECT)
	local expired = Pattern(AUCTION_EXPIRED_MAIL_SUBJECT)
	if not (type(seen) == "table" and sold and expired) then return end
	local mails, twins, byName = 0, 0, {}
	local paid = {} -- subject -> { bucket = n }
	for key, entry in pairs(seen) do
		local subject, money, bucket = key:match("^(.*)|(%d+)|(%d+)$")
		local name = subject and subject:match(sold)
		local ran = subject and not name and subject:match(expired)
		local n = type(entry) == "table" and entry.n or 1
		if name and money ~= "0" then
			mails = mails + n
			paid[subject] = paid[subject] or {}
			paid[subject][tonumber(bucket)] = (paid[subject][tonumber(bucket)] or 0) + n
		end
		if ran or name and money ~= "0" then
			local plain = (name or ran):gsub(" %(%d+%)$", "")
			local c = byName[plain] or { sold = 0, expired = 0 }
			byName[plain] = c
			if name then c.sold = c.sold + n else c.expired = c.expired + n end
		end
	end
	for key, entry in pairs(seen) do
		local subject, bucket = key:match("^(.*)|0|(%d+)$")
		local p, b = subject and paid[subject], tonumber(bucket)
		if p and (p[b] or p[b - 1] or p[b + 1]) then
			twins = twins + (type(entry) == "table" and entry.n or 1)
			seen[key] = { n = type(entry) == "table" and entry.n or 1, at = type(entry) == "table" and entry.at or entry, twin = true }
		end
	end
	if twins == 0 or mails == 0 then return end
	local times = 1 + min(twins / mails, 1)
	local names = type(db.itemNames) == "table" and db.itemNames.names or {}
	for id, e in pairs(db.sales or {}) do
		e.sold = floor((e.sold or 0) / times + 0.5)
		for day, n in pairs(e.days or {}) do e.days[day] = max(floor(n / times + 0.5), 1) end
		local c = byName[GetItemInfo(id) or names[id] or ""]
		if c and (e.firstN or 0) > c.sold then
			if c.sold > 0 then e.firstSum = floor((e.firstSum or 0) / e.firstN * c.sold) else e.firstSum = 0 end
			e.firstN = c.sold
		end
		if c then e.expired = max(e.expired or 0, c.expired) end
	end
	-- a sale before its own post is the second count, which went to the next auction of that name
	for _, h in pairs(type(db.sellHist) == "table" and db.sellHist or {}) do
		for i = #(h.log or {}), 1, -1 do
			local x = h.log[i]
			if x[1] == "sold" and x[4] and x[3] < x[4] - EARLY then
				tremove(h.log, i)
				h.sold = max((h.sold or 0) - 1, 0)
			end
		end
	end
	suffixKeys = nil
	if ns.Log then ns.Log("sales counted twice taken out: %d of %d mails", twins, mails) end
end

---------------------------------------------------------------------------
-- Auctions without a mail (Ben, Jan 2: the realm was down on Dec 31 from about 16:05 to 19:00; of 28 pieces up then no
-- mail ever came, neither sold nor expired, and they stayed on the books as held). Only gear bought to sell again, only
-- when its latest post ended W.WAIT ago and it is nowhere: not in the bags, the bank, the mail or up. Then
--   the game had told of its sale (db.ownSold): booked as sold at your price. Its mail, should it still come, is not
--     counted again (db.soldAhead);
--   else: off the books without a sale (db.vanished), and back on them when a mail tells of it or it turns up.
-- The notice alone proves nothing: after that restart a piece "sold" at 16:00 came back unsold at 19:41.
-- Checked after the whole inbox was read.
---------------------------------------------------------------------------
local W = { WAIT = 86400, KEEP = 32 * 86400, SAME = 6 * 3600, HOLD = 14 * 86400 }
ns.Lost = W

local function EndOf(o) return (o.at or 0) + (ns.SellHours and ns.SellHours(o.dur or 1) or 2) * 3600 end

-- The latest post of its item, without any result since?
local function Silent(o)
	if o.hit or not o.key or not (ns.IsGearInstant and ns.IsGearInstant(o.id)) then return false end
	for _, x in ipairs(db.open) do if x ~= o and x.key == o.key and (x.at or 0) > o.at then return false end end
	local h = type(db.sellHist) == "table" and db.sellHist[o.key]
	for _, x in ipairs(h and h.log or {}) do
		if x[1] ~= "posted" and (x[3] or 0) > o.at then return false end
	end
	return true
end

-- Kept beyond KEEP until it is settled.
function W.Waiting(o, now)
	return now - (o.at or 0) < W.HOLD and type(db.paid) == "table" and db.paid[o.key or 0] ~= nil and Silent(o)
end

-- Where your pieces are, by full name: bags (any item) and the attachments of this mailbox.
local function Around()
	local have = {}
	local function Saw(link)
		local name = link and ns.LinkName(link)
		if name and name ~= "" then have[name] = true end
	end
	local CC = C_Container
	for _, bag in ipairs(CC and CC.GetContainerNumSlots and ns.BAGS or {}) do
		for slot = 1, CC.GetContainerNumSlots(bag) or 0 do
			local info = CC.GetContainerItemInfo(bag, slot)
			if info then Saw(info.hyperlink) end
		end
	end
	for i = 1, GetInboxItemLink and GetInboxNumItems() or 0 do
		for a = 1, type(ATTACHMENTS_MAX_RECEIVE) == "number" and ATTACHMENTS_MAX_RECEIVE or 16 do Saw(GetInboxItemLink(i, a)) end
	end
	for _, u in pairs(type(db.ownUp) == "table" and db.ownUp or {}) do
		for _, x in pairs(u.rows or {}) do if x.name then have[x.name] = true end end
	end
	return have
end

-- In the bank by its item ID (any suffix of it: better to wait than to take off too much)?
local function Banked(id)
	local count = C_Item and C_Item.GetItemCount or GetItemCount
	if not count then return false end
	local all, bags = CleanNum(count(id, true)), CleanNum(count(id))
	return (all or 0) > (bags or 0)
end

-- This character posted it, and its auctions were read after that post ended.
local function Mine(o)
	local me = ns.CharKey and ns.CharKey()
	local up = me and type(db.ownUp) == "table" and db.ownUp[me]
	if not up or (up.at or 0) < EndOf(o) then return false end
	if o.char then return o.char == me end
	return next(up.rows or {}) ~= nil -- posts of before Jan 2 do not say who
end

-- The notice of the game that it sold, not followed by a mail.
local function Notice(o)
	for _, r in pairs(type(db.ownSold) == "table" and db.ownSold or {}) do
		if type(r) == "table" and r.id == o.id and r.name == o.name and not r.mail and not r.booked and (r.amount or 0) > 0
			and (r.qty or 1) == 1 and (not r.char or not ns.CharKey or r.char == ns.CharKey())
			and r.at >= o.at - EARLY and r.at <= EndOf(o) + EARLY and abs(r.amount - (o.unit or 0)) <= 1 then return r end
	end
end

local function Drop(list, keep)
	for i = #list, 1, -1 do if not keep(list[i]) then tremove(list, i) end end
end

-- A mail of a piece taken off the books: as if nothing had happened, the mail then does its work.
local function BackFor(name)
	for i, x in ipairs(type(db.vanished) == "table" and db.vanished or {}) do
		if x.name == name then
			tremove(db.vanished, i)
			ns.Paid.Back(x.key, x.gone, 1)
			if x.o then db.open[#db.open + 1] = x.o end
			return
		end
	end
end

-- The mail of a sale booked without it: returns its entry, which is used up.
local function Ahead(name, unit, at)
	for i, x in ipairs(type(db.soldAhead) == "table" and db.soldAhead or {}) do
		if x.name == name and abs(x.at - at) <= W.SAME and (not unit or abs(x.unit - unit) <= 1) then return tremove(db.soldAhead, i) end
	end
end

function W.Check(now)
	now = now or time()
	if not (db and type(db.open) == "table" and ns.Paid and type(db.paid) == "table" and GetInboxNumItems) then return end
	local shown, total = GetInboxNumItems()
	if total and total > (shown or 0) then return end -- more mails are waiting
	db.soldAhead = type(db.soldAhead) == "table" and db.soldAhead or {}
	db.vanished = type(db.vanished) == "table" and db.vanished or {}
	Drop(db.soldAhead, function(x) return now - x.t < W.KEEP end)
	Drop(db.vanished, function(x) return now - x.t < W.KEEP end)
	local have, todo = Around(), {}
	for i = #db.vanished, 1, -1 do
		local x = db.vanished[i]
		if have[x.name] and not db.paid[x.key] then -- not one bought since
			tremove(db.vanished, i)
			ns.Paid.Back(x.key, x.gone, 1)
			ns.Print(L["Turned up again, back on your books: %s"]:format(x.name))
		end
	end
	for _, o in ipairs(db.open) do
		if db.paid[o.key or 0] and now - EndOf(o) >= W.WAIT and not have[o.name] and Silent(o) and Mine(o) and not Banked(o.id) then todo[#todo + 1] = o end
	end
	local sold, gone = {}, {}
	for _, o in ipairs(todo) do
		local r = Notice(o)
		if r then
			r.booked = now
			local cost = ns.salesTest.Sold(o.name, r.amount, r.at, 1)
			db.soldAhead[#db.soldAhead + 1] = { name = o.name, unit = r.amount, at = r.at, t = now, cost = cost }
			sold[#sold + 1] = o.name
		else
			local key = o.key
			local out = ns.Paid.Out(key, 1)
			for i, x in ipairs(db.open) do if x == o then tremove(db.open, i) break end end
			if out then
				db.vanished[#db.vanished + 1] = { name = o.name, key = key, gone = out, o = o, t = now }
				gone[#gone + 1] = o.name
			end
		end
	end
	if sold[1] then ns.Print(L["Sold, but no mail came. Booked at your price: %s"]:format(tconcat(sold, ", "))) end
	if gone[1] then ns.Print(L["Neither sold nor back, no mail came. Taken off your books: %s"]:format(tconcat(gone, ", "))) end
	if (sold[1] or gone[1]) and ns.Log then ns.Log("auctions without a mail: %d booked as sold, %d taken off", #sold, #gone) end
	return #sold, #gone
end

-- Some seconds after the last reading of the inbox, never while it is being emptied.
local due
local function CheckSoon()
	if due or not (C_Timer and C_Timer.After) then return end
	due = true
	C_Timer.After(5, function()
		due = nil
		if ns.Mailbox and ns.Mailbox.Running and ns.Mailbox.Running() then return CheckSoon() end
		if not (MailFrame and MailFrame.IsShown and MailFrame:IsShown()) then return end -- closed: the inbox reads as empty
		local ok, err = pcall(W.Check)
		if not ok and ns.Log then ns.Log("auctions without a mail: %s", tostring(err)) end
	end)
end

-- One mail that cannot be booked must not stop those after it.
local function Book(fn, ...)
	local ok, cost = pcall(fn, ...)
	if ok then return cost end
	if ns.Log then ns.Log("mail not booked: %s", tostring(cost)) end
end

local seenThisPass = {}

local function ScanMail()
	CheckSoon()
	if not (db and db.open and db.open[1] and GetInboxNumItems and GetInboxHeaderInfo) then return end
	local seenMail = db.seenMail
	if not seenMail then
		seenMail = {}
		db.seenMail = seenMail
	end
	local now = time()
	wipe(seenThisPass)
	for i = 1, GetInboxNumItems() do
		local _, _, _, subject, money, _, daysLeft = GetInboxHeaderInfo(i)
		subject = CleanStr(subject)
		daysLeft = subject and CleanNum(daysLeft)
		if subject and daysLeft then
			local m = CleanNum(money) or 0
			local expires = now + floor(daysLeft * 86400)
			local bucket = floor(expires / 600)
			local key = ResolveMailKey(seenMail, subject .. "|" .. m .. "|", bucket)
			local occ = (seenThisPass[key] or 0) + 1
			seenThisPass[key] = occ
			local prev = seenMail[key]
			local prevCount = type(prev) == "table" and (prev.n or 1) or (prev and 1 or 0)
			if occ > prevCount then
				local invoiceType, itemName, bid, buyout, count
				if GetInboxInvoiceInfo then
					invoiceType, itemName, _, bid, buyout, _, _, _, _, _, count = GetInboxInvoiceInfo(i)
				end
				itemName = invoiceType == "seller" and CleanStr(itemName)
				if itemName and m == 0 and Emptied(seenMail, subject, bucket, occ) then
					seenMail[key] = { n = occ, at = now, twin = true }
				elseif itemName then
					seenMail[key] = { n = occ, at = now }
					local price = PositiveNum(bid) or PositiveNum(buyout)
					local qty = PositiveNum(count)
					local unit = price and qty and floor(price / qty + 0.5) or nil
					local early = Ahead(itemName, unit, expires - SALE_MAIL_OFFSET)
					if not early then BackFor(itemName) end
					local cost = early and early.cost or not early and Book(Sold, itemName, unit, expires - SALE_MAIL_OFFSET, qty) or nil
					local before = type(prev) == "table" and prev.cost
					if cost and (occ == 1 or before) then seenMail[key].cost = (before or 0) + cost end
				else
					local expiredName = EXPIRED_SUBJECT and subject:match(EXPIRED_SUBJECT)
					if expiredName then
						seenMail[key] = { n = occ, at = now }
						BackFor(expiredName)
						Book(Expired, expiredName, expires - MAIL_DAYS * 86400)
					end
				end
			end
		end
	end
	wipe(seenThisPass)
end

-- What the item sold in mail i had cost, nil when not known (equal mails share one entry: the average).
function ns.MailCost(i)
	if not (db and type(db.seenMail) == "table") then return nil end
	local _, _, _, subject, money, _, daysLeft = GetInboxHeaderInfo(i)
	subject = CleanStr(subject)
	daysLeft = subject and CleanNum(daysLeft)
	if not daysLeft then return nil end
	local bucket = floor((time() + floor(daysLeft * 86400)) / 600)
	local e = db.seenMail[ResolveMailKey(db.seenMail, subject .. "|" .. (CleanNum(money) or 0) .. "|", bucket)]
	return type(e) == "table" and e.cost and e.cost / max(e.n or 1, 1) or nil
end

-- Your sales read from the mail since a time, by the item's full name (Groups: what sells).
-- db.seenMail keys are "subject|money|expiry / 600"; the sale was about MAIL_DAYS before the
-- mail expires. Returns a list of { name, n }.
function ns.SoldMails(since)
	local out = {}
	local sold = Pattern(AUCTION_SOLD_MAIL_SUBJECT)
	if not (sold and db and db.seenMail) then return out end
	for key, entry in pairs(db.seenMail) do
		local subject, bucket = key:match("^(.*)|%d+|(%d+)$")
		local name = subject and subject:match(sold)
		if name and tonumber(bucket) * 600 - SALE_MAIL_OFFSET >= since and not (type(entry) == "table" and entry.twin) then
			out[#out + 1] = { name = (name:gsub(" %(%d+%)$", "")), n = type(entry) == "table" and entry.n or 1 }
		end
	end
	return out
end

-- Your auctions that ran out, from the mail: { name, n } as ns.SoldMails.
function ns.ExpiredMails(since)
	local out = {}
	if not (EXPIRED_SUBJECT and db and type(db.seenMail) == "table") then return out end
	for key, entry in pairs(db.seenMail) do
		local subject, bucket = key:match("^(.*)|%d+|(%d+)$")
		local name = subject and subject:match(EXPIRED_SUBJECT)
		if name and tonumber(bucket) * 600 - MAIL_DAYS * 86400 >= since then
			out[#out + 1] = { name = (name:gsub(" %(%d+%)$", "")), n = type(entry) == "table" and entry.n or 1 }
		end
	end
	return out
end

-- What you sold since a time, by the item's full name: from the mail, the sale history and sales
-- whose mail has not been read yet. The first two tell of the same sales: the larger one counts.
function ns.SoldSince(since)
	local sold = {}
	for _, m in ipairs(ns.SoldMails and ns.SoldMails(since) or {}) do sold[m.name] = (sold[m.name] or 0) + m.n end
	for _, h in pairs(db and type(db.sellHist) == "table" and db.sellHist or {}) do
		local n = 0
		for _, x in ipairs(h.log or {}) do if x[1] == "sold" and x[3] >= since then n = n + 1 end end
		if h.name and n > (sold[h.name] or 0) then sold[h.name] = n end
	end
	for _, r in pairs(db and db.ownSold or {}) do
		if type(r) == "table" and not r.done and r.name and (r.at or 0) >= since then sold[r.name] = (sold[r.name] or 0) + 1 end
	end
	return sold
end

-- The inbox tells of every take two or three times: read once a frame. While the mailbox collects only the books are
-- kept that closely (a new mail must be counted before its gold is taken), the sums and the count once a second.
ns.inboxReaders = ns.inboxReaders or {} -- (Trade.lua is loaded before this file)
local readers, reading, readAt = ns.inboxReaders, false, nil
function ns.InboxRead()
	reading = false
	pcall(ScanMail)
	local now = GetTime()
	if ns.Mailbox and ns.Mailbox.Running() and readAt and now - readAt < 1 then return end
	readAt = now
	for _, fn in ipairs(readers) do pcall(fn) end
end
-- Before a take: a mail must be in the books before its gold is out (an emptied one shows 0).
function ns.InboxNow() if reading then ns.InboxRead() end end
local function InboxSoon()
	if reading then return end
	if not (C_Timer and C_Timer.After) then return ns.InboxRead() end
	reading = true
	C_Timer.After(0, function() if reading then ns.InboxRead() end end)
end
ns.InboxSoon = InboxSoon

local events = CreateFrame("Frame")
events:RegisterEvent("MAIL_INBOX_UPDATE")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LOGIN" then
		if db then
			ns.FixDoubleSales()
			ns.FixSaleTimes()
			if ns.GroupBook then ns.GroupBook.BackFees() end
			ns.CountAirTime()
			ns.MarkLateCancels()
			if C_Timer and C_Timer.After then C_Timer.After(15, function() ns.FillFacts() end) end
			Purge()
		end
	else
		InboxSoon()
	end
end)

-- Unit price your last sale of this item went for (recent), or nil.
function ns.SoldPrice(id)
	local e = db and db.sales and db.sales[id]
	if e and e.price and time() - (e.priceAt or 0) < FRESH then return e.price end
end

-- Share of your ended auctions of this item that found a buyer, or nil if too few ended.
function ns.SellRate(id)
	local e = db and db.sales and db.sales[id]
	if not e then return nil end
	local ended = e.firstN + e.expired
	if ended < MIN_ENDED then return nil end
	return e.firstN / ended
end

-- Units of this item you sell per day: the average over the last 7 days (fewer while you have
-- posted it for less than that), or nil before 3 days. now: for the tests.
function ns.SoldPerDay(id, now)
	local e = db and db.sales and db.sales[id]
	if not (e and e.from) then return nil end
	local today = Day(now or time())
	local span = min(today - e.from + 1, RATE_DAYS)
	if span < RATE_MIN_DAYS then return nil end
	local units = 0
	for day, n in pairs(e.days or {}) do
		if day > today - span and day <= today then units = units + n end
	end
	return units / span
end

local Duration
function ns.SellSpeed(h)
	if h and (h.tookN or 0) > 0 then return Duration(h.took / h.tookN) end
end

Duration = function(sec)
	if sec < 3600 then return L["%d min"]:format(max(floor(sec / 60 + 0.5), 1)) end
	-- the translated "%d h" with one decimal
	return (L["%d h"]:gsub("%%d", "%%.1f")):format(sec / 3600)
end

---@param a table
---@param b table
local function ByPosts(a, b) return a.e.posts > b.e.posts end

function ns.SalesLines(limit)
	local sales = db and db.sales
	if not sales or not next(sales) then
		return { L["No own auctions recorded yet. They are recorded from now on when you post."] }
	end
	local list, lines = {}, {}
	for id, e in pairs(sales) do list[#list + 1] = { id = id, e = e } end
	tsort(list, ByPosts)
	local itemLink = ns.ItemLink
	for i = 1, min(#list, limit or #list) do
		local x = list[i]
		local e = x.e
		local ended = e.firstN + e.expired
		lines[i] = L["%s: posted %d×, sold %d of %d ended, first buyer after %s, last price %s"]:format(
			itemLink and itemLink(x.id) or select(2, GetItemInfo(x.id)) or x.id, e.posts, e.firstN, ended,
			e.firstN > 0 and Duration(e.firstSum / e.firstN) or "–",
			e.price and ns.Money(e.price) or "–")
		local perDay = ns.SoldPerDay(x.id)
		if perDay then lines[i] = lines[i] .. L[", sells about %.1f a day"]:format(perDay) end
	end
	return lines
end

function ns.PrintSales()
	for _, line in ipairs(ns.SalesLines(15)) do ns.Print(line) end
end

-- For the automated tests; unused in the game.
ns.salesTest = { Pattern = Pattern, OnPost = OnPost, ScanMail = ScanMail, Purge = Purge, Sold = Sold }
