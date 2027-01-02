-- VendorFloor: Where a round looks: the whole item list cut into parts, and which one is next.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Ben, Jan 2: "above all the sniper has to get faster". The auction house answers a query every 0.55 to 0.7 s whatever
-- we do, and the whole list has 60 pages: 40 s. Goods are only a sixth of its rows but brought 40 of his last 100
-- purchases, gear is the rest. So continuous mode reads the list in parts (ns.Sources.PARTS) and takes the one next
-- where the most finds wait for the time it takes: new finds per second there x (seconds since it was read)^2 / seconds
-- to read it, which keeps the wait until a find is seen short. The quick round (Scan.lua) is one of them.
-- No part waits longer than CAP. The whole list is still read now and then: an item no part covers shows there, and its
-- rows are compared with those of the parts. Too few: the parts are left alone for a day.

local _, ns = ...
local AH = C_AuctionHouse
local ipairs, type, min, max = ipairs, type, math.min, math.max
local db
ns.ShareDB(function(value) db = value end)
local scan = ns.scan

local S = { CAP = 240, WHOLE = 1200, COVER = 0.93, KEEP = 0.97, EMPTY = 3600, WAIT = 3, LOG = 300, TRUST = 1800 }
ns.Sources = S

-- { key, classes as queries of their own (never two classes in one: docs/notes/groups.md, Dec 29), guess = new finds per
-- second to start with, from his purchases until today, secs = seconds it takes }
S.PARTS = {
	{ key = "goods", guess = 0.012, secs = 11, { 0 }, { 1 }, { 7 }, { 5 }, { 15 }, { 9 }, { 12 }, { 13 }, { 6 }, { 11 }, { 3 }, { 8 }, { 10 }, { 14 }, { 16 }, { 17 }, { 18 }, { 19 } },
	{ key = "weapons", guess = 0.001, secs = 5, { 2 } },
	{ key = "cloth", guess = 0.002, secs = 9, { 4, 1 } },
	{ key = "leather", guess = 0.002, secs = 7, { 4, 2 } },
	{ key = "mail", guess = 0.0015, secs = 6, { 4, 3 } },
	{ key = "armor", guess = 0.0015, secs = 8, { 4, 4 }, { 4, 0 }, { 4, 6 }, { 4, 5 }, { 4, 7 }, { 4, 8 }, { 4, 9 }, { 4, 10 }, { 4, 11 } },
}
local QUICK = { key = "quick", guess = 0.01, secs = 3 }
local at = {}      -- key -> GetTime() of its last start in this visit ("whole": only once it was read to its end)
local wholeAt      -- start of a whole list that has not come to its end (yet); kept when the auction house closes
local rows = {}    -- key -> { rows, at } as read last
local empty = {}   -- "class:sub" -> when it had no auctions

local function Book(part)
	db.sources = type(db.sources) == "table" and db.sources or {}
	local b = db.sources[part.key]
	if type(b) ~= "table" then
		b = { f = part.guess * S.TRUST, g = S.TRUST, c = part.secs, n = 0 } -- finds, seconds they came in, seconds to read
		db.sources[part.key] = b
	end
	return b
end

local function PartOf(id)
	local get = C_Item and C_Item.GetItemInfoInstant
	local class, sub = nil, nil
	if get then class, sub = select(6, get(id)) end
	if not class then return nil end
	for _, part in ipairs(S.PARTS) do
		for _, q in ipairs(part) do
			if q[1] == class and (not q[2] or q[2] == sub) then return part end
		end
	end
	return nil
end

-- Can the list be read in parts? Not for a day after the parts missed rows.
function S.On()
	return type(AH.SearchForItemKeys) == "function" and not (db.sourcesOff and time() - db.sourcesOff < 86400)
end

-- The next one: "quick", a part, or nil: the whole list. quick: may the quick round run now.
function S.Next(quick)
	local now = GetTime()
	-- the first round of a visit only reads the whole list while no comparison of the last day stands behind the parts
	if not at.whole and db.sourceOk and time() - db.sourceOk < 86400 then at.whole = now end
	local due = now - (at.whole or -S.WHOLE) >= S.WHOLE
	-- one that was broken off (window closed, full scan) comes again, but after a part: else it could start over for ever
	if due and not wholeAt then return nil end
	local best, most
	for i = quick and not due and 0 or 1, #S.PARTS do
		local part = i == 0 and QUICK or S.PARTS[i]
		local b, age = Book(part), now - (at[part.key] or -S.CAP)
		local score = b.f / max(b.g, 1) * age * age / max(b.c, 1)
		if age >= S.CAP then score = 1e6 + age end
		if not most or score > most then best, most = part, score end
	end
	return best
end

-- Scan.lua tells what starts: key "quick", a part's or "whole".
local gap = 0 -- seconds since it was read before
function S.Start(key)
	local now = GetTime()
	gap = at[key] and min(now - at[key], 600) or 0
	scan.src = key
	if key == "whole" then
		wholeAt = now
	else
		at[key] = now
		if key ~= "quick" then wholeAt = nil end
	end
end

-- The queries of a part still worth asking.
function S.Queries(part)
	local todo, now = {}, time()
	for _, q in ipairs(part) do
		local name = q[1] .. ":" .. (q[2] or "")
		if now - (empty[name] or -S.EMPTY) >= S.EMPTY then todo[#todo + 1] = { classID = q[1], subClassID = q[2], name = name } end
	end
	return todo
end
function S.Empty(q) empty[q.name] = time() end

-- Does this find's item belong to the part that is read (only then its absence says something)?
function S.Holds(part, id) return PartOf(id) == part end

-- A round is over: its time; the rows of parts and whole list are compared.
function S.Done(key, seconds, seen, partial)
	if not (key and db) then return end
	local part = key == "quick" and QUICK or nil
	for _, p in ipairs(S.PARTS) do if p.key == key then part = p end end
	if part then
		local b = Book(part)
		b.f, b.g, b.n = b.f * S.KEEP, b.g * S.KEEP + gap, b.n + 1
		b.c = b.c * 0.8 + min(seconds, 3 * part.secs) * 0.2 -- (a find waiting for its click holds a round)
	end
	if partial or key == "quick" then return end
	if key == "whole" then at.whole, wholeAt = wholeAt or GetTime(), nil end
	rows[key] = { seen, GetTime() }
	local whole, sum = rows.whole, 0
	if not whole or whole[1] < 2000 then return end
	for _, p in ipairs(S.PARTS) do
		local r = rows[p.key]
		if not r or GetTime() - r[2] > S.WHOLE then return end
		sum = sum + r[1]
	end
	db.sourceCover = ("%s parts %d of %d rows"):format(date("%d.%m. %H:%M"), sum, whole[1])
	if sum < whole[1] * S.COVER then
		db.sourcesOff = time()
		ns.Log("parts of the list miss rows (%d of %d): the whole list again for a day", sum, whole[1])
	else
		db.sourceOk = time()
	end
end

---------------------------------------------------------------------------
-- What became of each find (db.findLog, the last LOG): the round that brought it, bought or gone, after how long.
---------------------------------------------------------------------------

function S.Found(d)
	local src = scan.src
	if not (db and src) then return end
	local log = type(db.findLog) == "table" and db.findLog or {}
	db.findLog = log
	local e = { t = time(), id = d.id, src = src, mode = d.mode or "vendor", profit = d.profit or 0 }
	d.note = e
	log[#log + 1] = e
	while #log > S.LOG do table.remove(log, 1) end
	local b = db.sources and db.sources[src]
	if b then b.f = b.f + 1 + min((d.profit or 0) / 2500, 4) end -- 25 silver count like a find more
	ns.RoundNote("find")
end

function S.Ended(d, how)
	local e = d and d.note
	if not e or e.out == "bought" then return end
	e.out, e.s = how, d.foundAt and math.floor((GetTime() - d.foundAt) * 10 + 0.5) / 10 or nil
end

-- For /vf debug: one line per round kind.
function S.Lines()
	local sum, out = {}, {}
	for _, e in ipairs(db and db.findLog or {}) do
		local x = sum[e.src] or { n = 0, bought = 0, gone = 0, profit = 0 }
		sum[e.src] = x
		x.n, x.profit = x.n + 1, x.profit + (e.profit or 0)
		if e.out then x[e.out] = (x[e.out] or 0) + 1 end
	end
	local list = { QUICK }
	for _, p in ipairs(S.PARTS) do list[#list + 1] = p end
	list[#list + 1] = { key = "whole", guess = 0 }
	for _, p in ipairs(list) do
		local b, x = db.sources and db.sources[p.key], sum[p.key] or { n = 0, bought = 0, gone = 0, profit = 0 }
		out[#out + 1] = ("source %s: %d rounds, %.4f new finds/s, %.1f s to read, finds %d (bought %d, gone %d), profit %d c"):format(p.key, b and b.n or 0,
			b and b.f / max(b.g, 1) or 0, b and b.c or 0, x.n, x.bought, x.gone, x.profit)
	end
	out[#out + 1] = "sources: " .. tostring(db.sourceCover) .. (db.sourcesOff and " off since " .. date("%d.%m. %H:%M", db.sourcesOff) or "")
	return out
end

-- The auction house closed: a new visit starts with the whole list.
function S.Forget() at, rows = {}, {} end
