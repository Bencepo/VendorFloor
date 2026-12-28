-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- What sells and what does not (Ben, Dec 27: "the groups have to learn it"): how many hours in the auction
-- house a sale of yours takes, from your own auctions (Sales.lua keeps the hours: h.air, h.airSold).
--
-- Not the share of auctions that sold: posted for 2 hours, most gear runs out a few times before it sells
-- (Ben's first day: 30 of the 56 items that sold had run out before). Hours do not depend on the duration.
--
-- One item alone is rarely seen often enough, so an estimate rests on wider ones: all your gear (or
-- materials), then the slot, the suffix, the suffix on that kind of item, then the item itself. Each step
-- counts more the more sales and hours it has; little data stays close to the step before it.

local _, ns = ...
local floor, max, min = math.floor, math.max, math.min
local ipairs, pairs, type = ipairs, pairs, type
local L = ns.L
local db
ns.ShareDB(function(value) db = value end)

local G = ns.Groups
local N = {}
G.Learn = N

N.START = { gear = 10, mat = 3 } -- hours a sale takes while nothing at all is known
N.WEIGHT = { all = 1, slot = 4, suffix = 4, kind = 3, item = 2 } -- sales the wider estimate counts as
N.FAST, N.FAIR = 6, 12 -- hours: three dots below the first, two below the second
-- Prices (Ben, Dec 28: "the sales statistics should play a part in the prices"): an item that takes longer
-- than your average is priced lower, a quicker one a little higher. POWER softens it: twice the hours is
-- 16 % less. Never under LEAST or over MOST of the price without it.
N.POWER, N.LEAST, N.MOST = 0.25, 0.8, 1.1
local KEEP = 20 -- seconds the counts are kept
local SLOT = { INVTYPE_ROBE = "INVTYPE_CHEST" }

local index, indexAt, factors = {}, -KEEP, {} -- key -> { sold, hours }; "id:name" -> price factor

local function Pool(id) return G.IsGear(id) and "gear" or "mat" end

local function Add(key, sold, hours)
	local e = index[key]
	if not e then
		e = { sold = 0, hours = 0 }
		index[key] = e
	end
	e.sold, e.hours = e.sold + sold, e.hours + hours
end

local function Keys(id, name)
	local pool = Pool(id)
	local kind = pool == "gear" and G.kit.DemandKind(id) or nil
	local entry = kind and G.kit.SuffixEntry(name)
	local suffix = entry and entry.name
	local slot
	if kind then
		-- all weapons of the same hands are one slot
		local loc = G.facts.Instant(id)
		slot = "l:" .. (kind:match("^w:") and kind or tostring(SLOT[loc] or loc))
	end
	return pool, suffix and "s:" .. suffix or nil, kind and "k:" .. (suffix or "") .. ":" .. kind or nil, slot
end

local function Index()
	if GetTime() - indexAt < KEEP then return index end
	index, indexAt, factors = {}, GetTime(), {}
	for key, h in pairs(db and type(db.sellHist) == "table" and db.sellHist or {}) do
		local hours, sold = (h.air or 0) / 3600, h.airSold or 0
		if h.id and (hours > 0 or sold > 0) then
			local pool, suffix, kind, slot = Keys(h.id, h.name)
			Add(pool, sold, hours)
			if slot then Add(slot, sold, hours) end
			if suffix then Add(suffix, sold, hours) end
			if kind then Add(kind, sold, hours) end
			Add("i:" .. tostring(key), sold, hours)
		end
	end
	return index
end

function N.Forget() indexAt = -KEEP end

-- Hours until a sale of this item, and what it rests on: { item, kind, suffix, all = { sold, hours } or nil,
-- known = your own auctions of it, or of its suffix tell something }. Third: the hours of the average.
function N.Of(id, name)
	local idx = Index()
	local pool, suffix, kind, slot = Keys(id, name)
	local key = ns.HistoryKey and ns.HistoryKey(id, name) or id
	local why = { pool = pool, all = idx[pool], suffix = suffix and idx[suffix], kind = kind and idx[kind],
		slot = slot and idx[slot],
		item = idx["i:" .. tostring(key)] }
	local rate = 1 / N.START[pool] -- sales an hour
	local average = rate
	for _, step in ipairs({ "all", "slot", "suffix", "kind", "item" }) do
		local e = why[step] ---@type any
		local w = N.WEIGHT[step]
		if step == "item" then why.before = 1 / rate end -- the hours without the item itself
		if e and step == "suffix" then
			-- next to the slot, not instead of it: how much quicker or slower than the average it is
			rate = rate * (e.sold + w) / (e.hours + w / average) / average
		elseif e then
			rate = (e.sold + w) / (e.hours + w / rate)
		end
		if step == "all" then average = rate end
	end
	why.known = (why.item or why.kind or why.suffix) and true or false
	return 1 / rate, why, 1 / average
end

-- What your sales make of a price: 0.92 = 8 % lower, because it takes longer than your average. 1 while
-- nothing is known of it, its suffix or its slot.
function N.Factor(id, name)
	Index()
	local key = tostring(id) .. ":" .. tostring(name)
	local f = factors[key]
	if not f then
		local hours, why, average = N.Of(id, name)
		-- one quick sale of the item is luck, no reason to ask more
		if not why.item or why.item.sold < 2 then hours = max(hours, why.before) end
		f = (why.known or why.slot) and min(max((average / hours) ^ N.POWER, N.LEAST), N.MOST) or 1
		f = floor(f * 100 + 0.5) / 100
		factors[key] = f
	end
	return f
end

-- The tooltip's line for it, nil when it changes nothing.
function N.FactorText(f)
	if not f or f == 1 then return nil end
	local pct = floor(math.abs(f - 1) * 100 + 0.5)
	return f < 1 and L["%d%% lower: yours of this kind sell slower than your average."]:format(pct)
		or L["%d%% higher: yours of this kind sell faster than your average."]:format(pct)
end

-- The estimate of a find, kept on it while the counts are.
function N.Hours(c)
	Index()
	if c.learnAt ~= indexAt then
		c.hours, c.learned = N.Of(c.id, c.name)
		c.learnAt = indexAt
	end
	return c.hours, c.learned
end

function N.Dots(hours, known)
	if not known then return 0 end
	return hours < N.FAST and 3 or hours < N.FAIR and 2 or 1
end

local ART = "|TInterface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\%s:8:8:0:0:64:64:0:64:0:64:%d:%d:%d|t"

local function Hours(hours) return max(floor(hours + 0.5), 1) end

-- "●●○ ~8 h" for the table and the tooltip.
function N.Text(c)
	local hours, why = N.Hours(c)
	local n, gold = N.Dots(hours, why.known), ns.C and ns.C.gold or { 0.88, 0.7, 0.35 }
	local out = ""
	for i = 1, 3 do
		local on = i <= n
		local c1 = on and gold or { 0.45, 0.4, 0.3 }
		out = out .. ART:format(on and "circle" or "ring", floor(c1[1] * 255), floor(c1[2] * 255), floor(c1[3] * 255))
	end
	return out .. " " .. (why.known and L["~%d h"]:format(Hours(hours)) or L["new"])
end

-- The tooltip's lines, added through pair(label, value).
function N.Lines(c, pair)
	local hours, why = N.Hours(c)
	local function Line(label, e)
		if e then pair(label, L["%d sold in %d h"]:format(e.sold, Hours(e.hours))) end
	end
	Line(L["Yours of this item"], why.item)
	local suffix = c.suffix and c.suffix:gsub("^ ", "") or nil
	local sub = select(7, ns.GetItemInfo(c.id))
	if sub == "" then sub = nil end
	if why.kind then
		Line(L["Yours: %s"]:format(suffix and sub and suffix .. ", " .. sub or suffix or sub or "?"), why.kind)
	elseif suffix then
		Line(L["Yours: %s"]:format(suffix), why.suffix)
	end
	Line(why.pool == "gear" and L["All your gear"] or L["All your materials"], why.all)
	pair(L["Expected to sell in"], L["about %d h in the auction house"]:format(Hours(hours)))
end
