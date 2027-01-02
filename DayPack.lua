-- VendorFloor: the price history by day, packed into short strings (memory).
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- A day table { [day number] = value } costs 400 to 1500 bytes and the garbage collector walks through every one of
-- them; 90,000 of them were most of the saved data. Packed, the same days are one string of 10 to 110 bytes:
--   width (1 character, "1" to "8"), first day (3 digits), then per day, oldest first: day - first day (1 digit),
--   value (width digits)
-- A digit is one character of "#" (0) to "[" (56): no quote, backslash or | that the saved file would have to escape.
-- Packed are db.lowDays[pk], db.prices[pk] and .days / .units of db.marketHistory[pk], of both auction houses.
--
-- Both forms are valid at any time: the game saves only at logout, a migration can stop anywhere, and days that do
-- not fit (a value that is no whole number from 1) stay a table. So nobody reads or writes those tables directly:
--   for day, v in Days.Each(h)  Days.Get(h, day)  Days.Newest(h)  Days.Is(h)
--   h = Days.Set(h, day, v)     h = Days.Since(h, from, to)     Days.Open(h) ... Days.Close(h)
-- In the saved file the packed days are not single strings but a few long ones (db.dayBundle, Days.Save and Days.Load):
-- Lua 5.1 loads at most 262,144 different constants from one file, and one more loses ALL saved data. Jan 2: 200,000
-- with everything plain, 274,000 with every packed string on its own, 171,000 bundled. Never save them unbundled.
-- db.dayPack: nil = to be packed (once, in slices after login), 1 = packed, "unpack" = being unpacked,
-- "off" = unpacked by the owner (/vf history unpack) and left so.

local _, ns = ...
local floor, byte, char, sub, sort = math.floor, string.byte, string.char, string.sub, table.sort
local type, pairs, ipairs, next = type, pairs, ipairs, next
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local Days = {}
ns.Days = Days

local BASE, ZERO = 57, 35
local HEAD = 4             -- characters before the first day
local MAX_WIDTH = 8        -- 57^8 is far below 2^53: every value is exact
local LIMIT, SHIFT = {}, {} -- width -> first value that does not fit; what the ZEROs of its digits add up to
for w = 1, MAX_WIDTH do
	LIMIT[w] = BASE ^ w
	SHIFT[w] = (SHIFT[w - 1] or 0) * BASE + ZERO
end

-- Width and first day (less ZERO, so that adding a day's character gives the day); nil: not one of ours.
local function Head(s)
	local w, a, b, c = byte(s, 1, HEAD)
	w = (w or 48) - 48
	if not c or w < 1 or w > MAX_WIDTH or #s <= HEAD or (#s - HEAD) % (w + 1) ~= 0 then return nil end
	return w, ((a - ZERO) * BASE + b - ZERO) * BASE + c - ZERO - ZERO
end

-- The value written at position p with width w.
local function Value(s, p, w)
	if w == 4 then
		local a, b, c, d = byte(s, p, p + 3)
		return ((a * BASE + b) * BASE + c) * BASE + d - SHIFT[4]
	elseif w == 3 then
		local a, b, c = byte(s, p, p + 2)
		return (a * BASE + b) * BASE + c - SHIFT[3]
	end
	local v = 0
	for i = p, p + w - 1 do v = v * BASE + byte(s, i) end
	return v - SHIFT[w]
end

local function Digits(v, w)
	if w == 4 then
		local b, c = floor(v / 57), floor(v / 3249)
		local d = floor(v / 185193)
		return char(d + ZERO, c - d * 57 + ZERO, b - c * 57 + ZERO, v - b * 57 + ZERO)
	elseif w == 3 then
		local b, c = floor(v / 57), floor(v / 3249)
		return char(c + ZERO, b - c * 57 + ZERO, v - b * 57 + ZERO)
	end
	local out = ""
	for _ = 1, w do
		local up = floor(v / BASE)
		out, v = char(v - up * BASE + ZERO) .. out, up
	end
	return out
end

-- A day's character and its value in one string: what a new reading adds.
local function Tail(d, v, w)
	if w == 4 then
		local b, c, e = floor(v / 57), floor(v / 3249), floor(v / 185193)
		return char(d, e + ZERO, c - e * 57 + ZERO, b - c * 57 + ZERO, v - b * 57 + ZERO)
	elseif w == 3 then
		local b, c = floor(v / 57), floor(v / 3249)
		return char(d, c + ZERO, b - c * 57 + ZERO, v - b * 57 + ZERO)
	end
	return char(d) .. Digits(v, w)
end

local function Whole(v, low) return type(v) == "number" and v >= low and v < LIMIT[MAX_WIDTH] and v % 1 == 0 end

---------------------------------------------------------------------------
-- Reading
---------------------------------------------------------------------------

function Days.Is(h) return type(h) == "table" or type(h) == "string" end

-- The loop over a packed string: its place is kept here, so one loop at a time (never one inside another).
local at, first, width = 0, 0, 0
local function NextWide(s)
	local p = at
	local d = byte(s, p)
	if not d then return nil end
	at = p + width + 1
	return first + d, Value(s, p + 1, width)
end
local function Next3(s)
	local p = at
	local d, a, b, c = byte(s, p, p + 3)
	if not d then return nil end
	at = p + 4
	return first + d, (a * 57 + b) * 57 + c - 115745 -- SHIFT[3]
end
local function Next4(s)
	local p = at
	local d, a, b, c, e = byte(s, p, p + 4)
	if not d then return nil end
	at = p + 5
	return first + d, ((a * 57 + b) * 57 + c) * 57 + e - 6597500 -- SHIFT[4]
end
assert(SHIFT[3] == 115745 and SHIFT[4] == 6597500)
local function Nothing() end

-- for day, value in Days.Each(h): either form (a packed one oldest day first), nothing for nil.
function Days.Each(h)
	if type(h) == "table" then return next, h end
	if type(h) ~= "string" then return Nothing end
	local w, base = Head(h)
	if not (w and base) then return Nothing end
	at, first, width = HEAD + 1, base, w
	return w == 4 and Next4 or w == 3 and Next3 or NextWide, h
end

function Days.Get(h, day)
	if type(h) == "table" then return h[day] end
	if type(h) ~= "string" then return nil end
	local w, base = Head(h)
	if not w then return nil end
	local want = day - base
	for p = #h - w, HEAD + 1, -w - 1 do -- mostly the newest is asked for
		local d = byte(h, p)
		if d == want then return Value(h, p + 1, w) end
		if d < want then return nil end
	end
	return nil
end

-- The newest day and its value; nil without one.
function Days.Newest(h)
	if type(h) == "string" then
		local w, base = Head(h)
		if not w then return nil end
		local p = #h - w
		return base + byte(h, p), Value(h, p + 1, w)
	end
	local last
	if type(h) == "table" then
		for d in pairs(h) do if type(d) == "number" and (not last or d > last) then last = d end end
	end
	return last, last and h[last]
end

---------------------------------------------------------------------------
-- Packing
---------------------------------------------------------------------------

-- A new table with the same days.
function Days.Unpack(s)
	local t = {}
	for d, v in Days.Each(s) do t[d] = v end
	return t
end

-- The packed form of a day table, read back and compared with it; nil when it does not fit (then the table stays).
local order, parts = {}, {}
function Days.Pack(t)
	local n, top = 0, 0
	for d, v in pairs(t) do
		if not (Whole(d, 0) and Whole(v, 1)) then return nil end
		n = n + 1
		order[n] = d
		if v > top then top = v end
	end
	for i = #order, n + 1, -1 do order[i] = nil end
	if n == 0 then return nil end
	sort(order)
	local base, w = order[1], 1
	if base >= LIMIT[3] or order[n] - base >= BASE then return nil end
	while top >= LIMIT[w] do w = w + 1 end
	for i = 1, n do parts[i + 1] = char(order[i] - base + ZERO) .. Digits(t[order[i]], w) end
	for i = #parts, n + 2, -1 do parts[i] = nil end
	parts[1] = w .. Digits(base, 3)
	local s = table.concat(parts)
	for d, v in Days.Each(s) do
		if t[d] ~= v then return nil end
		n = n - 1
	end
	return n == 0 and s or nil
end

-- Are new days written packed? Only once everything stored is (an older version cannot read them).
local function On() return db and db.dayPack == 1 end

-- For several changes at once: a table to change (a copy when h is packed), then the form to store.
function Days.Open(h) return type(h) == "string" and Days.Unpack(h) or h end
function Days.Close(h) return On() and type(h) == "table" and Days.Pack(h) or h end

-- Writes one day and returns what to store: db.lowDays[pk] = Days.Set(db.lowDays[pk], day, v). A table stays one.
-- from (optional): with a day that was not there yet, the days before it go (as Days.Since).
function Days.Set(h, day, v, from)
	local on = On()
	if type(h) == "string" and on and Whole(v, 1) then
		-- the usual case, a later reading of the newest day or the day after it: only the end changes
		local w, base = Head(h)
		if w and v < LIMIT[w] then
			local d, last = day - base, byte(h, #h - w)
			if d == last then return sub(h, 1, -w - 2) .. Tail(d, v, w) end
			if d > last and d < BASE + ZERO and d % 1 == 0 then
				local a = HEAD + 1
				if from and base + byte(h, a) < from then
					repeat a = a + w + 1 until a > #h or base + byte(h, a) >= from
					return sub(h, 1, HEAD) .. sub(h, a) .. Tail(d, v, w)
				end
				return h .. Tail(d, v, w)
			end
		end
	end
	if from and h and Days.Get(h, day) == nil then h = Days.Since(h, from) end
	if type(h) == "table" then
		h[day] = v
		return h
	end
	h = type(h) == "string" and Days.Unpack(h) or {}
	h[day] = v
	return on and Days.Pack(h) or h
end

-- Only the days from .. to (either may be nil); nil when none is left. Changes a table in place (keys that are no
-- day number go too), returns the string to store for a packed one.
function Days.Since(h, from, to)
	if type(h) == "string" then
		local w, base = Head(h)
		if not w then return nil end
		local a, b = HEAD + 1, #h - w
		while from and a <= b and base + byte(h, a) < from do a = a + w + 1 end
		while to and a <= b and base + byte(h, b) > to do b = b - w - 1 end
		if a > b then return nil end
		if a == HEAD + 1 and b == #h - w then return h end
		return sub(h, 1, HEAD) .. sub(h, a, b + w)
	end
	if type(h) ~= "table" then return nil end
	for d in pairs(h) do
		if type(d) ~= "number" or from and d < from or to and d > to then h[d] = nil end
	end
	return next(h) ~= nil and h or nil
end

-- At most keep days: the oldest go. The second result: did any go?
function Days.Keep(h, keep)
	if type(h) == "string" then
		local w = Head(h)
		local over = w and (#h - HEAD) / (w + 1) - keep or 0
		if over <= 0 then return h, false end
		return sub(h, 1, HEAD) .. sub(h, HEAD + 1 + over * (w + 1)), true
	end
	local n = 0
	for d in pairs(h) do
		n = n + 1
		order[n] = d
	end
	if n > keep then
		for i = #order, n + 1, -1 do order[i] = nil end
		sort(order)
		for i = 1, n - keep do h[order[i]] = nil end
	end
	return h, n > keep
end

---------------------------------------------------------------------------
-- The migration (and the way back): in slices of BUDGET ms a frame, never in combat and never while a scan, a check
-- or a purchase runs. It walks the live tables and goes over them again until a whole round changed nothing, so it
-- may stop anywhere (logout, other auction house, new entries) and simply goes on. Only then db.dayPack is set.
---------------------------------------------------------------------------

Days.DELAY, Days.BUDGET, Days.BATCH = 20, 4, 10
local PLAIN, MARKET = { "lowDays", "prices" }, "marketHistory"
local job

local function Clock()
	local t = debugprofilestop and debugprofilestop()
	return type(t) == "number" and t or nil
end

local function Busy()
	if InCombatLockdown and InCombatLockdown() == true then return true end
	if not ns.ahOpen then return false end
	local scan, buy, G, S = ns.scan, ns.buy, ns.Groups, ns.shop
	return scan and (scan.active or scan.nextAt) or buy and buy.state or ns.full and ns.full.active or ns.queue and ns.queue[1]
		or ns.craft and ns.craft.active or G and (G.job or G.run) or ns.SellBusy and ns.SellBusy() or S and S.Quiet and S.Quiet() or false
end

-- The form an entry gets; nil: it stays as it is.
local function Turned(h, pack)
	if pack then return type(h) == "table" and Days.Pack(h) or nil end
	return type(h) == "string" and Head(h) and Days.Unpack(h) or nil
end

local function Tables()
	local list = {}
	local function Add(t)
		if type(t) ~= "table" then return end
		for _, f in ipairs(PLAIN) do if type(t[f]) == "table" then list[#list + 1] = { t[f] } end end
		if type(t[MARKET]) == "table" then list[#list + 1] = { t[MARKET], market = true } end
	end
	Add(db)
	for _, stash in pairs(type(db.houses) == "table" and db.houses or {}) do Add(stash) end
	return list
end

-- (New entries can reorder a table under way, so a round can pass one over. That does no harm: it is read as it is,
-- and one left packed after "unpack" goes into the bundle, which an older version leaves alone.)
-- One entry. Returns false at the end of a round that changed nothing.
local function One(j)
	local e = j.list[j.i]
	if not e then
		if j.turned == 0 then return false end
		j.total = j.total + j.turned
		j.list, j.i, j.key, j.turned = Tables(), 1, nil, 0
		return true
	end
	local t = e[1]
	if j.key ~= nil and t[j.key] == nil then j.key = nil end -- gone meanwhile: next() needs a key that is there
	local key, h = next(t, j.key)
	j.key = key
	if key == nil then
		j.i = j.i + 1
	elseif not e.market then
		local new = Turned(h, j.pack)
		if new then t[key], j.turned = new, j.turned + 1 end
	elseif type(h) == "table" then
		local days, units = Turned(h.days, j.pack), Turned(h.units, j.pack)
		if days then h.days, j.turned = days, j.turned + 1 end
		if units then h.units, j.turned = units, j.turned + 1 end
	end
	return true
end

local function Done(j)
	job = nil
	db.dayPack = j.pack and 1 or "off"
	if ns.Log then ns.Log(("price history %s: %d entries"):format(j.pack and "packed" or "unpacked", j.total)) end
	if j.say then
		ns.Print(j.pack and "Price history packed." or "Price history unpacked. Now log out or /reload so the game saves it.")
	end
end

local function Go()
	local j = job
	if not j then return end
	if Busy() then return C_Timer.After(1, Go) end
	local from = Clock()
	repeat
		for _ = 1, Days.BATCH do
			if not One(j) then return Done(j) end
		end
	until from and Clock() - from >= Days.BUDGET
	C_Timer.After(0, Go)
end

-- Packs (or unpacks) what is still in the other form. say: tell in chat when it is done.
local function Start(pack, say)
	job = { pack = pack, say = say, list = Tables(), i = 1, turned = 0, total = 0 }
	Go()
end

-- After login: what is left to do, an interrupted way back included.
function Days.Resume()
	if not db or job or not (Clock() and C_Timer and type(C_Timer.After) == "function") then return end
	if db.dayPack == nil then
		Start(true)
	elseif db.dayPack == "unpack" then
		Start(false, true)
	end
end

-- /vf history pack | unpack. Unpack before going back to a version older than this file: that one drops packed days.
function Days.Command(arg)
	if not db then return end
	if arg ~= "pack" and arg ~= "unpack" then
		local mode = db.dayPack
		return ns.Print("price history: " .. (mode == 1 and "packed" or mode == "off" and "unpacked" or mode == "unpack" and "being unpacked" or "being packed")
			.. " (/vf history pack, /vf history unpack)")
	end
	local pack = arg == "pack"
	db.dayPack = not pack and "unpack" or nil
	ns.Print((pack and "Packing" or "Unpacking") .. " the price history. It pauses in combat and while a scan runs. Wait for the message that it is done.")
	local running = job
	if running then -- the other way from here on; its timer goes on
		running.pack, running.say, running.list, running.i, running.key, running.turned, running.total = pack, true, Tables(), 1, nil, 0, 0
	else
		Start(pack, true)
	end
end

---------------------------------------------------------------------------
-- The saved file: db.dayBundle[house] = { lowDays = { chunk, ... }, prices = ..., marketHistory = ... }, each chunk
-- CHUNK entries "key!packed days!" (marketHistory: "key!scans!last day!days!units or -!"). Written at logout, taken
-- apart at login. By house, not in the house's tables: an older version neither knows nor moves it, so after one
-- the days of both are put together (ns.dayMerge, Prices.lua). Tables are not bundled, they stay where they are.
---------------------------------------------------------------------------

local CHUNK = 400

local function Houses()
	local list = { [db.house or "faction"] = db }
	for house, stash in pairs(type(db.houses) == "table" and db.houses or {}) do
		if type(stash) == "table" and list[house] == nil then list[house] = stash end
	end
	return list
end

-- The entry as text; nil: it is saved as it is.
local function Line(field, pk, h)
	if type(pk) ~= "string" or pk:find("[^%d:%-]") or pk == "" then return nil end
	if field ~= MARKET then return type(h) == "string" and Head(h) and pk .. "!" .. h .. "!" or nil end
	if type(h) ~= "table" or type(h.days) ~= "string" or not Head(h.days) or not (Whole(h.scans, 0) and Whole(h.lastDay, 0)) then return nil end
	if h.units ~= nil and not (type(h.units) == "string" and Head(h.units)) then return nil end
	for k in pairs(h) do if k ~= "days" and k ~= "units" and k ~= "scans" and k ~= "lastDay" then return nil end end
	return ("%s!%.0f!%.0f!%s!%s!"):format(pk, h.scans, h.lastDay, h.days, h.units or "-")
end

function Days.Save()
	if not db then return end
	local all = type(db.dayBundle) == "table" and db.dayBundle or {} -- there only when Load did not run: kept
	for house, t in pairs(Houses()) do
		for _, field in ipairs({ "lowDays", "prices", MARKET }) do
			local lines, chunks, gone = {}, {}, {}
			for pk, h in pairs(type(t[field]) == "table" and t[field] or {}) do
				local line = Line(field, pk, h)
				if line then
					lines[#lines + 1], gone[#gone + 1] = line, pk
					if #lines == CHUNK then chunks[#chunks + 1], lines = table.concat(lines), {} end
				end
			end
			if lines[1] then chunks[#chunks + 1] = table.concat(lines) end
			if chunks[1] then
				local b = type(all[house]) == "table" and all[house] or {}
				all[house], b[field] = b, type(b[field]) == "table" and b[field] or {}
				for _, c in ipairs(chunks) do b[field][#b[field] + 1] = c end
				db.dayBundle = all
				for _, pk in ipairs(gone) do t[field][pk] = nil end
			end
		end
	end
end

-- First thing after the saved variables are there (ADDON_LOADED).
function Days.Load()
	local all = db and db.dayBundle
	if type(all) ~= "table" then return end
	local houses = Houses()
	for house, b in pairs(all) do
		local t = houses[house]
		if not t then
			t = {}
			db.houses = type(db.houses) == "table" and db.houses or {}
			db.houses[house] = t
		end
		for _, field in ipairs({ "lowDays", "prices", MARKET }) do
			local chunks = type(b) == "table" and type(b[field]) == "table" and b[field] or {}
			if chunks[1] and type(t[field]) ~= "table" then t[field] = {} end
			local into = t[field]
			local function Put(pk, h)
				into[pk] = into[pk] == nil and h or ns.dayMerge[field](into[pk], h)
			end
			for _, chunk in ipairs(chunks) do
				if field == MARKET then
					for pk, scans, last, days, units in chunk:gmatch("([^!]+)!(%d+)!(%d+)!([^!]+)!([^!]+)!") do
						Put(pk, { days = days, units = units ~= "-" and units or nil, scans = tonumber(scans), lastDay = tonumber(last) })
					end
				else
					for pk, h in chunk:gmatch("([^!]+)!([^!]+)!") do Put(pk, h) end
				end
			end
		end
	end
	db.dayBundle = nil
end

if CreateFrame then
	local login = CreateFrame("Frame")
	login:RegisterEvent("PLAYER_LOGIN")
	login:RegisterEvent("PLAYER_LOGOUT") -- also at /reload, before the file is written
	login:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_LOGOUT" then return Days.Save() end
		if C_Timer and type(C_Timer.After) == "function" then C_Timer.After(Days.DELAY, Days.Resume) end
	end)
end
