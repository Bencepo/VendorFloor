-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- What sells and what does not (Ben, Dec 27: "the groups have to learn it"): how many hours in the auction
-- house a sale of yours takes, from your own auctions (Sales.lua keeps the hours: h.air, h.airSold).
--
-- Not the share of auctions that sold: posted for 2 hours, most gear runs out a few times before it sells
-- (Ben's first day: 30 of the 56 items that sold had run out before). Hours do not depend on the duration.
--
-- One item alone is rarely seen often enough, so an estimate starts from all your gear (or materials),
-- moves a little by the slot and then by the item itself, more the more sales and hours it has. The suffix
-- and the kind of item are counted for the tooltip only: checked on Ben's auctions (Dec 28, the hours after
-- Dec 27 predicted from those before), the item's own history told more than the average, slot next to
-- nothing, suffix and kind made it worse.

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
N.WEIGHT = { all = 1, slot = 16, item = 2 } -- sales the wider estimate counts as
N.FAST, N.FAIR = 6, 12 -- hours: three dots below the first, two below the second
-- Prices (Ben, Dec 28: "the sales statistics should play a part in the prices"): an item that takes longer
-- than your average is priced lower, a quicker one a little higher. POWER softens it: twice the hours is
-- 16 % less. Never under LEAST or over MOST of the price without it.
N.POWER, N.LEAST, N.MOST = 0.25, 0.8, 1.1
local KEEP = 20 -- seconds the counts are kept
local SLOT = { INVTYPE_ROBE = "INVTYPE_CHEST" }

local index, indexAt, factors = {}, -KEEP, {} -- key -> { sold, hours }; "id:name" -> price factor
local slotKept = {} -- item ID -> N.SlotFactor, as long as the index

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
	index, indexAt, factors, slotKept = {}, GetTime(), {}, {}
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

-- What your sales bring of what a find was counted with (Ben, Jan 1: "my sales have to improve the purchases"; his
-- first 249 brought 89 %). From the books of the groups (Targets.lua db.groupBook.log): each purchase, first in first out,
-- with its sale after the cut, or what giving it up brought.
-- Which estimate counts is measured, not assumed: at every purchase each level of LEVELS says what it will bring, at
-- its end that is compared. Checked on Ben's data: all gear together foretold later sales better than no learning,
-- slot, suffix, group and item no better than that. So a level counts only from DEALS_FROM ended purchases on and
-- when its error was smaller than that of the level before it: by GAIN, a finer one by FINER.
-- Only ever lower, at most to BRINGS_LEAST: a price above the counted one is the market's, not yours.
N.DEALS_FROM, N.GAIN, N.FINER, N.DEAL_WEIGHT, N.BRINGS_LEAST = 30, 0.99, 0.95, 8, 0.8
N.LEVELS = { "slot", "suffix", "group", "item" } -- each drawn towards "all" by DEAL_WEIGHT purchases
local RATIO_LEAST, RATIO_MOST, DEAL_CUT = 0.3, 1.5, 0.95
local deals

local function DealKeys(id, name, group)
	local _, suffix, _, slot = Keys(id, name)
	return { slot = slot, suffix = suffix, group = group and "g:" .. group or nil, item = "i:" .. id .. ":" .. name }
end

local function Expect(keys)
	local all = deals.sums.all
	local out = { none = 1, all = (all[1] + N.DEAL_WEIGHT) / (all[2] + N.DEAL_WEIGHT) }
	for _, level in ipairs(N.LEVELS) do
		local e = keys[level] and deals.sums[keys[level]]
		out[level] = e and (e[1] + N.DEAL_WEIGHT * out.all) / (e[2] + N.DEAL_WEIGHT) or out.all
	end
	return out
end

local function Ended(deal, ratio)
	ratio = min(max(ratio, RATIO_LEAST), RATIO_MOST)
	if deals.sums.all[2] >= N.DEAL_WEIGHT then
		deals.tested = deals.tested + 1
		for level, said in pairs(deal.said) do deals.errors[level] = (deals.errors[level] or 0) + (ratio - said) ^ 2 end
	end
	local function Into(key)
		local e = deals.sums[key] or { 0, 0 }
		deals.sums[key] = e
		e[1], e[2] = e[1] + ratio, e[2] + 1
	end
	Into("all")
	for _, key in pairs(deal.keys) do Into(key) end
end

-- Reads the lines added since the last time.
local function Deals()
	local book = db and type(db.groupBook) == "table" and db.groupBook or nil ---@type any
	local log = book and type(book.log) == "table" and book.log or nil ---@type any
	if not log then return nil end
	if not deals or deals.log ~= log or #log < deals.read then
		deals = { log = log, read = 0, sums = { all = { 0, 0 } }, errors = {}, tested = 0, open = {} }
	end
	for i = deals.read + 1, #log do
		local kind, group, id, units, value, last, name = tostring(log[i]):match("^(%a+);%d+;([^;]*);(%d+);(%d+);%d+;(%d+);([^;]*);(.*)$")
		id, units, value = tonumber(id), tonumber(units) or 0, tonumber(value) or 0
		-- Market Flips and the watchlist count with other prices; only gear
		if kind and kind ~= "fee" and group ~= "rest" and group ~= "watch" and units > 0 and G.IsGear(id) then
			local key = id .. ":" .. name
			local list = deals.open[key] or {}
			deals.open[key] = list
			if kind == "buy" and value > 0 then
				-- the value as it was without this learning, else it would learn from itself
				local brings = tonumber(last:match("%*([%d.]+)$")) or 1
				local keys = DealKeys(id, name, book.names and (book.names[tonumber(group)] or book.names[group]) or group)
				local said = Expect(keys)
				for _ = 1, min(units, 50) do list[#list + 1] = { value = value / brings, keys = keys, said = said } end
			elseif kind == "sold" or kind == "out" then
				for _ = 1, min(units, #list) do
					local deal = table.remove(list, 1)
					Ended(deal, value / units / DEAL_CUT / deal.value)
				end
			end
		end
	end
	deals.read = #log
	return deals
end

-- The level that foretold best so far, nil while there are too few or none beats "no learning".
function N.Level()
	local d = Deals()
	if not d or d.tested < N.DEALS_FROM or d.errors.all > d.errors.none * N.GAIN then return nil, d end
	local best, least = "all", d.errors.all * N.FINER
	for _, level in ipairs(N.LEVELS) do
		if d.errors[level] < least then best, least = level, d.errors[level] end
	end
	return best, d
end

-- The share of the counted price a find really brings, 1 while nothing is known; second and third: how many ended
-- purchases it rests on, the level.
function N.Brings(id, name, group)
	local level, d = N.Level()
	if not (level and d and id and name) or not G.IsGear(id) then return 1 end
	local said = Expect(DealKeys(id, name, type(group) == "table" and (group.folder and group.folder .. " / " or "") .. (group.name or "?") or nil))[level]
	return floor(min(max(said, N.BRINGS_LEAST), 1) * 100 + 0.5) / 100, d.sums.all[2], level
end

-- The posts of a piece that ran out before it was gone, on average over your ended purchases of gear; N.TRIES while
-- there are too few. By time, not by the order of the lines: the lost deposits of the past were added later
-- (Targets.lua B.BackFees). Worked out anew at most every TRIES_KEEP seconds, from the last TRIES_LINES lines.
N.TRIES, N.TRIES_MOST = 2, 8
local TRIES_KEEP, TRIES_LINES = 600, 3000
local ORDER = { buy = 1, fee = 2, sold = 3, out = 3 }
local tries = {}
function N.Tries()
	local book = db and type(db.groupBook) == "table" and db.groupBook or nil ---@type any
	local log = book and type(book.log) == "table" and book.log or nil ---@type any
	if not log then return N.TRIES end
	local now = GetTime()
	if tries.log == log and (tries.lines == #log or now - tries.at < TRIES_KEEP) then return tries.value end
	local events = {}
	for i = max(#log - TRIES_LINES + 1, 1), #log do
		local kind, at, group, id, units, name = tostring(log[i]):match("^(%a+);(%d+);([^;]*);(%d+);(%d+);%d+;%d+;[^;]*;(.*)$")
		id = tonumber(id)
		if kind and ORDER[kind] and group ~= "rest" and group ~= "watch" and G.IsGear(id) then
			events[#events + 1] = { kind = kind, at = tonumber(at) or 0, i = i, units = min(tonumber(units) or 0, 50), key = id .. ":" .. name }
		end
	end
	table.sort(events, function(a, b)
		if a.at ~= b.at then return a.at < b.at end
		if ORDER[a.kind] ~= ORDER[b.kind] then return ORDER[a.kind] < ORDER[b.kind] end
		return a.i < b.i
	end)
	local open, ended, lost = {}, 0, 0
	for _, e in ipairs(events) do
		local list = open[e.key] or {} -- the lost posts of each piece not gone yet, oldest first
		open[e.key] = list
		if e.kind == "buy" then
			for _ = 1, e.units do list[#list + 1] = 0 end
		elseif e.kind == "fee" then
			if list[1] then list[1] = list[1] + 1 end
		else
			for _ = 1, min(e.units, #list) do ended, lost = ended + 1, lost + table.remove(list, 1) end
		end
	end
	tries.log, tries.lines, tries.at = log, #log, now
	tries.value = ended >= N.DEALS_FROM and min(max(lost / ended, 1), N.TRIES_MOST) or N.TRIES
	return tries.value
end

local STEPS = { "all", "slot", "item" }
-- Hours until a sale of this item, and what it rests on: { item, kind, suffix, all = { sold, hours } or nil,
-- known = your own auctions of it tell something }. Third: the hours of the average.
function N.Of(id, name)
	local idx = Index()
	local pool, suffix, kind, slot = Keys(id, name)
	local key = ns.HistoryKey and ns.HistoryKey(id, name) or id
	local why = { pool = pool, all = idx[pool], suffix = suffix and idx[suffix], kind = kind and idx[kind],
		slot = slot and idx[slot],
		item = idx["i:" .. tostring(key)] }
	local rate = 1 / N.START[pool] -- sales an hour
	local average = rate
	for _, step in ipairs(STEPS) do
		local e = why[step] ---@type any
		local w = N.WEIGHT[step]
		if step == "item" then why.before = 1 / rate end -- the hours without the item itself
		if e then rate = (e.sold + w) / (e.hours + w / rate) end
		if step == "all" then average = rate end
	end
	why.known = why.item ~= nil
	return 1 / rate, why, 1 / average
end

-- How much more a find of a slot has to earn when yours of that slot take clearly longer to sell than your average
-- (Ben, Dec 29: shoulders took 30 h a sale, all his gear 9 h): 1 = no more, at most N.SLOT_MOST. The slot's hours are
-- drawn towards the average by N.SLOT_WEIGHT sales, so a few unsold ones do not count.
N.SLOT_WEIGHT, N.SLOT_FROM, N.SLOT_MOST = 4, 1.5, 3
function N.SlotFactor(id)
	local idx = Index()
	local known = slotKept[id]
	if known then return known end
	local function Keep(f) slotKept[id] = f return f end
	local pool, _, _, slot = Keys(id)
	local all, own = idx[pool], slot and idx[slot] ---@type any, any
	if pool ~= "gear" or not (all and own) or all.sold < 10 then return Keep(1) end
	local average = all.hours / all.sold
	local f = (own.hours + N.SLOT_WEIGHT * average) / (own.sold + N.SLOT_WEIGHT) / average
	return Keep(f >= N.SLOT_FROM and min(floor(f * 10 + 0.5) / 10, N.SLOT_MOST) or 1)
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

-- Where it comes from: the item's own sales, or (never one of it sold or listed) your gear of its slot.
function N.FactorLabel(f, id, name)
	local own = select(2, N.Of(id, name)).item ~= nil
	if f < 1 then return own and L["Yours of it sell slower"] or L["Your gear of this slot sells slower"] end
	return own and L["Yours of it sell faster"] or L["Your gear of this slot sells faster"]
end

-- The tooltip's line for it on the Sell tab, nil when it changes nothing.
function N.FactorText(f, id, name)
	if not f or f == 1 then return nil end
	return ("%s: %s%d %%"):format(N.FactorLabel(f, id, name), f < 1 and "−" or "+", floor(math.abs(f - 1) * 100 + 0.5))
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

-- "●●○ ~8 h" for the table ("new" for an item you never had) and, always with the hours, the tooltip.
function N.Text(c, always)
	local hours, why = N.Hours(c)
	local n, gold = N.Dots(hours, why.known), ns.C and ns.C.gold or { 0.88, 0.7, 0.35 }
	local out = ""
	for i = 1, 3 do
		local on = i <= n
		local c1 = on and gold or { 0.45, 0.4, 0.3 }
		out = out .. ART:format(on and "circle" or "ring", floor(c1[1] * 255), floor(c1[2] * 255), floor(c1[3] * 255))
	end
	return out .. " " .. ((why.known or always) and L["~%d h"]:format(Hours(hours)) or L["new"])
end

-- Profit an hour in the auction house: at least one hour, so a guess of minutes makes no fortune.
function N.Rate(c, profit) return floor(profit / Hours((N.Hours(c))) + 0.5) end

function N.Short(c)
	local hours, why = N.Hours(c)
	return why.known and L["~%d h"]:format(Hours(hours)) or L["new"]
end

-- The tooltip's lines, added through pair(label, value).
function N.Lines(c, pair)
	local _, why = N.Hours(c)
	local function Line(label, e)
		if e then pair(label, L["%d sold in %d h"]:format(e.sold, Hours(e.hours))) end
	end
	if why.item then Line(L["Yours of this item"], why.item) else pair(L["Yours of this item"], L["never listed"]) end
	local suffix = c.suffix and c.suffix:gsub("^ ", "") or nil
	local sub = select(7, ns.GetItemInfo(c.id))
	if sub == "" then sub = nil end
	if why.kind then
		Line(L["Yours: %s"]:format(suffix and sub and suffix .. ", " .. sub or suffix or sub or "?"), why.kind)
	elseif suffix then
		Line(L["Yours: %s"]:format(suffix), why.suffix)
	end
	Line(why.pool == "gear" and L["All your gear"] or L["All your materials"], why.all)
end

---------------------------------------------------------------------------
-- What you have of a find already, and the brake (Ben, Dec 28: he bought two "Nobles Brand of Agility" for
-- 2g each, 7 of his had run out unsold): a find is held back when S.TRIES of yours ran out since the last
-- sale (14 days, Sales.lua h.fails) or you hold S.KEEP of the same piece in bags, mail and auction house.
-- Also when the last S.LOSSES sales in a row brought less than they cost, for S.LOSS_DAYS (Ben, Dec 31).
-- Never the watchlist (your own limit); goods that stack only by the tries (their group limits the units).
---------------------------------------------------------------------------

local S = { TRIES = 3, KEEP = 1, FRESH = 2, LOSSES = 2, LOSS_DAYS = 14 } -- KEEP: 2 until Dec 29 (one at a time is posted, ns.SellWaits)
G.Stock = S
local bags, ah, held, tied, builtAt = {}, {}, {}, nil, -math.huge
local sent = {} -- purchases of this session on their way: key -> { n, in the bags before, at }

local Name = ns.LinkName

-- By "id:full name" and by id alone.
local function Count(t, id, name, n)
	t[id] = (t[id] or 0) + n
	name = name or ns.GetItemInfo(id)
	if name then t[id .. ":" .. name] = (t[id .. ":" .. name] or 0) + n end
end

local function Build()
	if GetTime() - builtAt < S.FRESH then return end
	builtAt = GetTime()
	bags, ah, held, tied = {}, {}, {}, nil
	local CC = C_Container
	local slots, read = CC and CC.GetContainerNumSlots, CC and CC.GetContainerItemInfo
	if slots and read then
		for _, bag in ipairs(ns.BAGS or { 0, 1, 2, 3, 4 }) do
			for slot = 1, tonumber(slots(bag)) or 0 do
				local info = read(bag, slot)
				local id = type(info) == "table" and info.itemID
				if type(id) == "number" then Count(bags, id, Name(info.hyperlink), tonumber(info.stackCount) or 1) end
			end
		end
	end
	if ns.OwnCounts then ns.OwnCounts(function(id, name, n) Count(ah, id, name, n) end) end
end

local function Key(c) return c.commodity ~= false and c.mat and c.id or c.id .. ":" .. (c.name or "") end

-- Units in the bags, on their way in the mail, in the auction house.
function S.Of(c)
	Build()
	local key = Key(c)
	local here, mail, s = bags[key] or 0, 0, sent[key]
	if s then
		if GetTime() - s.at > 3600 then sent[key] = nil else mail = min(max(s.n - (here - s.had), 0), s.n) end
	end
	return here, mail, ah[key] or 0
end

function S.Bought(id, name, n)
	G.Recount()
	builtAt = -math.huge
	Build()
	for _, key in ipairs({ id, id .. ":" .. (name or "") }) do
		local s = sent[key]
		if not s or GetTime() - s.at > 3600 then
			s = { n = 0, had = bags[key] or 0 }
			sent[key] = s
		end
		s.n, s.at = s.n + n, GetTime()
	end
	held, tied = {}, nil
	if G.pick then G.Enough(G.pick) end
end

local function Record(c)
	local key = ns.HistoryKey and ns.HistoryKey(c.id, c.name)
	return key and ns.SellHistory and ns.SellHistory(key) or nil
end

-- What you paid for unsold gear, per suffix (Ben, Dec 29: 52g in 7 pieces of Shadow Wrath after a day). A
-- purchase of the last day counts in full (it may still be in the mail), an older one while you hold it: the
-- books do not see what went to a merchant or was disenchanted.
S.TIED_FRESH = 86400
function S.Tied(suffix)
	Build()
	if not tied then
		tied = {}
		local now = time()
		if ns.Paid then
			ns.Paid.Each(function(name, units, cost, at, id)
				if units <= 0 then return end
				local count = units
				if now - at > S.TIED_FRESH then
					local key = id .. ":" .. name
					local here, mail, up = S.Of({ id = id, name = name })
					tied[key] = tied[key] or here + mail + up -- left for older purchases of it
					count = min(units, tied[key])
					tied[key] = tied[key] - count
				end
				tied[#tied + 1] = { name, cost / units * count }
			end)
		end
	end
	local sum = tied[suffix]
	if not sum then
		sum = 0
		for _, x in ipairs(tied) do if x[1]:sub(-#suffix) == suffix then sum = sum + x[2] end end
		tied[suffix] = sum
	end
	return sum
end

-- The limit in copper (db.groupTied, gold; 0 = off) and what is tied up, when this find would go over it. A piece
-- without a suffix (most blues) counts alone (Ben, Jan 1: finds of 50g with 120g in hand): 0 tied up, its price decides.
function S.Over(c)
	local limit = (db and tonumber(db.groupTied) or 0) * 10000
	if limit <= 0 or c.mat or c.de then return nil end
	local suffix = G.fit.Suffix(c.id, c.name)
	local sum = suffix and S.Tied(suffix) or 0
	if sum + (c.unit or 0) <= limit then return nil end
	return limit, sum
end

-- "tries", "loss", "stock", "basket" or "tied" with the number behind it, or nil.
function S.Held(c)
	if not c or not c.id or c.group and c.group.virtual == "watch" then return nil end
	if c.de then -- to disenchant: only the basket's limit counts
		local left, basket = ns.DeCapLeft(c.id)
		if left == 0 then return "basket", basket end
		return nil
	end
	Build()
	local key = Key(c)
	local h = held[key]
	if h == nil then
		h = false
		local r = Record(c)
		if r and (r.fails or 0) >= S.TRIES then
			h = { "tries", r.fails }
		elseif r and (r.losses or 0) >= S.LOSSES and time() - (r.lastSold or 0) < S.LOSS_DAYS * 86400 then
			h = { "loss", r.losses }
		elseif not c.mat or c.commodity == false then
			local here, mail, up = S.Of(c)
			if here + mail + up >= S.KEEP then h = { "stock", here + mail + up } end
		end
		held[key] = h
	end
	if h then return h[1], h[2] end
	local limit, sum = S.Over(c)
	if limit then return "tied", sum, limit end
	return nil
end

local STOCK_ART = "|TInterface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\%s:10:10:0:0:64:64:0:64:0:64:%d:%d:%d|t |cff%02x%02x%02x%d|r"
local PLAIN, BAD = { 201, 189, 162 }, { 224, 112, 90 }

-- Bag, gavel and hourglass with their numbers, for the line under the name.
function S.Text(c)
	local here, mail, up = S.Of(c)
	local r = Record(c)
	local fails = r and r.fails or 0
	local out = {}
	local function Symbol(art, n, color)
		if n > 0 then
			local x, y, z = color[1], color[2], color[3]
			out[#out + 1] = STOCK_ART:format(art, x, y, z, x, y, z, n)
		end
	end
	Symbol("bag", here + mail, PLAIN)
	Symbol("gavel", up, PLAIN)
	Symbol("hourglass", fails, fails >= S.TRIES and BAD or PLAIN)
	return table.concat(out, "  ")
end

-- The tooltip's lines for it.
function S.Lines(c, lines, pair, gap)
	local why, n, limit = S.Held(c)
	if why == "tied" and not G.fit.Suffix(c.id, c.name) then
		lines[#lines + 1] = "|cffe0705a" .. L["Held back: costs more than your limit of %s for one piece"]:format(ns.Money(limit or 0)) .. "|r"
	elseif why == "tied" then
		lines[#lines + 1] = "|cffe0705a" .. L["Held back: with this one more than %s would be tied up in this suffix (now %s)"]:format(ns.Money(limit or 0), ns.Money(floor(n or 0))) .. "|r"
	elseif why then
		lines[#lines + 1] = "|cffe0705a" .. (why == "tries" and L["Held back: %d of yours ran out unsold"]
			or why == "loss" and L["Held back: your last %d sales of it brought less than they cost"]
			or why == "basket" and L["Held back: %d in the basket, disenchant some first to see what they bring"] or L["Held back: you have %d already"]):format(n) .. "|r"
	end
	if c.de then return why and gap() end
	local here, mail, up = S.Of(c)
	local r = Record(c)
	if not (why or here + mail + up > 0) then return end
	gap()
	if here > 0 then pair(L["In your bags"], tostring(here)) end
	if mail > 0 then pair(L["On its way in the mail"], tostring(mail)) end
	if up > 0 then pair(L["Yours in the auction house"], tostring(up)) end
	if r and (r.fails or 0) > 0 and (r.airNew or 0) > 0 then pair(L["Listed since the last sale"], L["%d h"]:format(Hours(r.airNew / 3600))) end
	gap()
end
