-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Target prices (Ben, Dec 24): the sale price VendorFloor counted with when you bought a Market
-- Flip or started crafts from the crafting tab. The Sell tab proposes it later, so a purchase is
-- not sold below the price its profit was worked out with.
-- db.targets[itemID] = { { kind, qty, buy, target, t }, ... }: kind "flip" or "craft", qty units
-- still covered, buy the price paid (flip) or the reagent cost (craft) per unit, target the sale
-- price per unit before the 5% cut, t the time it was set. Flips stay until sold or 7 days, crafts
-- until that many were posted or 48 hours.

local _, ns = ...
local floor, max, min = math.floor, math.max, math.min
local ipairs, pairs, tonumber, type, tremove = ipairs, pairs, tonumber, type, table.remove
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
local T = { LIFE = { flip = 7 * 86400, craft = 48 * 3600 } }
ns.Targets = T
ns.ShareDB(function(value)
	db = value
	if T.Prune then T.Prune() end
	if ns.Paid then ns.Paid.Prune() end
end)

local function Now() return time() end

-- The live entries of an item, oldest first; expired ones are dropped on the way.
local function List(id, now)
	local all = db and db.targets
	local list = all and all[id]
	if type(list) ~= "table" then return nil end
	now = now or Now()
	for i = #list, 1, -1 do
		local e = list[i]
		local life = type(e) == "table" and T.LIFE[e.kind]
		if not (life and (e.qty or 0) > 0 and (e.target or 0) > 0 and now - (e.t or 0) < life) then tremove(list, i) end
	end
	if not list[1] then
		all[id] = nil
		return nil
	end
	return list
end

-- Remembers the target of qty units of itemID. kind "flip" or "craft"; buy and target per unit
-- (target before the cut).
function T.Set(id, kind, qty, buy, target, now)
	if not (db and id and T.LIFE[kind]) then return end
	qty = floor(tonumber(qty) or 0)
	target = floor((tonumber(target) or 0) + 0.5)
	if qty <= 0 or target <= 0 then return end
	db.targets = db.targets or {}
	local list = List(id, now) or {}
	db.targets[id] = list
	list[#list + 1] = { kind = kind, qty = qty, buy = floor((tonumber(buy) or 0) + 0.5), target = target, t = now or Now() }
end

-- The target of an item: the sale price per unit (before the cut) of its live entries, weighted by
-- their units, and the units covered, the kind of the newest entry ("flip" or "craft") and the
-- price paid or reagent cost per unit. nil without a live entry.
function T.Get(id, now)
	local list = List(id, now)
	if not list then return nil end
	local units, sum, buy = 0, 0, 0
	for _, e in ipairs(list) do
		units, sum, buy = units + e.qty, sum + e.target * e.qty, buy + (e.buy or 0) * e.qty
	end
	return floor(sum / units + 0.5), units, list[#list].kind, floor(buy / units + 0.5)
end

-- qty units of itemID are done with (sold, or posted for crafts): taken off the oldest entries
-- first. kind: only entries of that kind (nil: any).
function T.Consume(id, qty, kind, now)
	local list = List(id, now)
	qty = floor(tonumber(qty) or 0)
	if not list or qty <= 0 then return end
	local i = 1
	while qty > 0 and list[i] do
		local e = list[i]
		if not kind or e.kind == kind then
			local take = min(e.qty, qty)
			e.qty, qty = e.qty - take, qty - take
			if e.qty <= 0 then tremove(list, i) else i = i + 1 end
		else
			i = i + 1
		end
	end
	if not list[1] then db.targets[id] = nil end
end

-- Drops every expired entry (at login).
function T.Prune(now)
	if not (db and type(db.targets) == "table") then return end
	local ids = {}
	for id in pairs(db.targets) do ids[#ids + 1] = id end
	for _, id in ipairs(ids) do List(id, now) end
end

-- The sale price a flip purchase was counted with: its value after the cut per unit, back to the
-- price before the cut.
function T.FromNet(value, qty)
	qty = max(floor(tonumber(qty) or 1), 1)
	return (tonumber(value) or 0) / qty / (ns.AH_CUT or 0.95)
end

---------------------------------------------------------------------------
-- What you paid on the Buy side (Ben, Dec 28: "buying more of an item at a higher price should raise its
-- break-even"): Search, Groups and the buy offer of the Sell tab. Market Flips keep their own book.
-- db.paid[history key] = { { units, cost, time }, ... }, oldest first, for 90 days (30 until Dec 29:
-- what does not sell for a month must not lose its cost, or a merchant would get it at a loss).
---------------------------------------------------------------------------

local P = { LIFE = 90 * 86400, MOST = 30 }
ns.Paid = P

local function Lots(key, now)
	local all = db and db.paid
	local lots = type(all) == "table" and key and all[key]
	if type(lots) ~= "table" then return nil end
	now = now or Now()
	while lots[1] and (now - (lots[1][3] or 0) > P.LIFE or (lots[1][1] or 0) <= 0 or #lots > P.MOST) do tremove(lots, 1) end
	if not lots[1] then
		all[key] = nil
		return nil
	end
	return lots
end

-- The key of an item in the books, or nil. HistoryKey needs the item's data: a purchase booked before it was
-- there stands under the item ID with its name in lot[5], and moves to its variant's key once that is known.
local function Find(id, name)
	local paid = db and type(db.paid) == "table" and db.paid
	if not (paid and id) then return nil end
	if name == "" then name = nil end
	local key = ns.HistoryKey and ns.HistoryKey(id, name)
	if key == nil then return paid[id] and id or nil end -- the item's data is not there yet
	local plain = paid[id]
	if key ~= id and type(plain) == "table" then
		local moved
		for i = #plain, 1, -1 do
			if plain[i][5] == name then
				moved = moved or paid[key] or {}
				local lot = tremove(plain, i)
				lot[5] = nil
				moved[#moved + 1] = lot
			end
		end
		if moved then
			table.sort(moved, function(a, b) return (a[3] or 0) < (b[3] or 0) end)
			paid[key] = moved
			if not plain[1] then paid[id] = nil end
		end
	end
	return paid[key] and key or nil
end
P.Find = Find

function P.Add(id, name, units, cost, now, group)
	if not (db and id) then return end
	if name and name:find("^item:") then name = nil end -- its data was not there yet
	if name == "" then name = nil end
	local key = ns.HistoryKey and ns.HistoryKey(id, name)
	-- without the item's data: under the item ID, the name kept for Find, which moves a variant's lots later
	local tag = not key and name or nil
	key = key or id
	units, cost = floor(tonumber(units) or 0), tonumber(cost) or 0
	if units <= 0 or cost <= 0 then return end
	if ns.FeesFresh then ns.FeesFresh(id, key) end
	db.paid = type(db.paid) == "table" and db.paid or {}
	local lots = Lots(key, now) or {}
	db.paid[key] = lots
	lots[#lots + 1] = { units, cost, now or Now(), group, tag } -- group: its number (ns.GroupBook)
end

-- The purchases behind the units held: the newest first (older ones may be used up or sold to a
-- merchant). Returns units and what they cost, 0 without any.
function P.Of(key, held, now)
	local units, cost = 0, 0
	local lots = Lots(key, now) or {}
	for i = #lots, 1, -1 do
		local take = min(lots[i][1], (held or 1) - units)
		if take <= 0 then break end
		units, cost = units + take, cost + lots[i][2] / lots[i][1] * take
	end
	return units, cost
end

-- The times of the first and the last purchase behind the units held (the newest lots, as in P.Of); nil without any.
function P.When(key, held, now)
	local lots, left, first, last = Lots(key, now) or {}, held or 1, nil, nil
	for i = #lots, 1, -1 do
		if left <= 0 then break end
		local t = lots[i][3] or 0
		first, last, left = min(first or t, t), max(last or t, t), left - lots[i][1]
	end
	return first, last
end

-- Is this piece of gear one you bought to sell again (Ben, Dec 29: "that must never happen")? By its full name:
-- several variants share an item ID, and the lists of what goes to a merchant or is disenchanted go by the ID. A
-- name not known yet counts as yes when any variant of the ID was bought.
function P.Keeps(id, link)
	if not (db and type(db.paid) == "table" and id) then return false end
	local name = ns.LinkName(link)
	if name == "" then name = nil end
	if name then return Find(id, name) ~= nil end
	if db.paid[id] then return true end
	local start = id .. ":"
	for key in pairs(db.paid) do
		if type(key) == "string" and key:sub(1, #start) == start then return true end
	end
	return false
end

-- fn(name, units, cost, time) for each purchase of a variant ("id:name") still in the books.
function P.Each(fn)
	for key, lots in pairs(db and type(db.paid) == "table" and db.paid or {}) do
		local id, name = tostring(key):match("^(%d+):(.+)$")
		if name and type(lots) == "table" then
			for _, lot in ipairs(lots) do fn(name, lot[1] or 0, lot[2] or 0, lot[3] or 0, tonumber(id)) end
		end
	end
end

-- units sold: off the oldest purchases. sold(group, units, cost): told of each part bought through a group.
function P.Take(key, units, sold)
	local lots = Lots(key)
	units = floor(tonumber(units) or 0)
	while lots and lots[1] and units > 0 do
		local lot = lots[1]
		local take = min(lot[1], units)
		local cost = lot[2] / lot[1] * take
		if sold and lot[4] then sold(lot[4], take, cost) end
		lot[2], lot[1], units = lot[2] - cost, lot[1] - take, units - take
		if lot[1] <= 0 then tremove(lots, 1) end
	end
	if lots and not lots[1] then db.paid[key] = nil end
end

-- What of your purchases is in the bags: [key] = units. nil without purchases (or without bags to read).
function P.InBags()
	local CC = C_Container
	if not (db and type(db.paid) == "table" and next(db.paid) and CC and CC.GetContainerNumSlots and CC.GetContainerItemInfo) then return nil end
	local have = {}
	for _, bag in ipairs(ns.BAGS or { 0, 1, 2, 3, 4 }) do
		for slot = 1, CC.GetContainerNumSlots(bag) or 0 do
			local info = CC.GetContainerItemInfo(bag, slot)
			local key = info and info.itemID and P.KeyOf(info.itemID, info.hyperlink)
			if key then have[key] = (have[key] or 0) + (info.stackCount or 1) end
		end
	end
	return have
end

-- The key of an item in the bags when it is in the books; a name that is not there yet: nil.
function P.KeyOf(id, link)
	return Find(id, ns.LinkName(link))
end

-- Units that went to a merchant or were disenchanted leave the books, else they would count as gold tied up and
-- as the cost of the next one (Ben, Dec 29). Returns what P.Back needs when it is bought back.
function P.Out(key, units)
	local lots = Lots(key)
	units = floor(tonumber(units) or 0)
	if not lots or units <= 0 then return nil end
	local had, first = 0, lots[1]
	for _, lot in ipairs(lots) do had = had + lot[1] end
	units = min(units, had)
	local gone, cost, left = { units = units, time = first[3], group = first[4] }, 0, units
	for _, lot in ipairs(lots) do
		local take = min(lot[1], left)
		cost, left = cost + lot[2] / lot[1] * take, left - take
	end
	gone.cost, gone.had, gone.parts = cost, units, {}
	P.Take(key, units, function(group, n, c) gone.parts[#gone.parts + 1] = { group, n, c } end)
	return gone
end

-- More of the same went.
function P.Join(old, more)
	old.units, old.cost, old.had = old.units + more.units, old.cost + more.cost, old.had + more.had
	for _, part in ipairs(more.parts) do old.parts[#old.parts + 1] = part end
end

-- What went for good: its loss (or gain) into the books of the groups it came from. unit: what one brought.
function P.Book(key, gone, unit)
	if not (gone and gone.units > 0 and gone.had > 0) then return end
	local id, name = tostring(key):match("^(%d+):?(.*)$")
	for _, part in ipairs(gone.parts) do
		local n = floor(part[2] * gone.units / gone.had + 0.5)
		if n > 0 then ns.GroupBook.Out(part[1], tonumber(id), name ~= "" and name or ns.GetItemInfo(tonumber(id)), n, part[3] / part[2] * n, (unit or 0) * n) end
	end
end

function P.Back(key, gone, units)
	units = min(units, gone.units)
	if units <= 0 then return end
	local cost = gone.cost / gone.units * units
	db.paid = type(db.paid) == "table" and db.paid or {}
	db.paid[key] = db.paid[key] or {}
	tinsert(db.paid[key], 1, { units, cost, gone.time, gone.group })
	gone.units, gone.cost = gone.units - units, gone.cost - cost
end

function P.Prune(now)
	if not (db and type(db.paid) == "table") then return end
	local keys = {}
	for key in pairs(db.paid) do keys[#keys + 1] = key end
	for _, key in ipairs(keys) do Lots(key, now) end
end

---------------------------------------------------------------------------
-- What came through which group (Ben, Dec 28; the page showing it comes later): db.groupBook.log[i] =
--   "buy;time;group;item;units;cost;counted sale price per unit;counted hours to a sale[*what your sales made of the price];name"
--   "sold;time;group;item;units;cost;income after the cut;;name"
--   "out;time;group;item;units;cost;income;;name" (Dec 29: given to a merchant, or disenchanted: what its materials bring)
--   "fee;time;group;item;units;deposit;0;;name" (Jan 1: a post of it ran out or was cancelled, its deposit is lost)
-- group: the number in group.uid (a name may change), "watch" or "rest" for the addon's own groups;
-- db.groupBook.names[group] = its latest name.
---------------------------------------------------------------------------

local B = { MOST = 12000 } -- lost deposits are two thirds of the lines: about a month of his trading
ns.GroupBook = B

local function Line(...)
	local log = db.groupBook.log
	log[#log + 1] = table.concat({ ... }, ";")
	if #log > B.MOST + 200 then
		local keep = {}
		for i = #log - B.MOST + 1, #log do keep[#keep + 1] = log[i] end
		db.groupBook.log = keep
	end
end

local function Book()
	if not db then return nil end
	if type(db.groupBook) ~= "table" then db.groupBook = {} end
	local b = db.groupBook
	-- a new book has every deposit in it from the start: nothing to add from the old log (B.BackFees)
	if type(b.log) ~= "table" then b.fees = true end
	b.log, b.names, b.last = type(b.log) == "table" and b.log or {}, type(b.names) == "table" and b.names or {}, b.last or 0
	return b
end

-- The number of a find's group, given at its first purchase; nil for a row without a group.
function B.Of(row)
	local group = row and row.group
	if type(group) ~= "table" then return nil end
	local book = Book()
	if not book then return nil end
	local uid = group.virtual or group.uid
	if not uid then
		book.last = book.last + 1
		uid = book.last
		group.uid = uid
	end
	book.names[uid] = (group.folder and group.folder .. " / " or "") .. (group.name or "?")
	return uid
end

function B.Bought(row, id, name, units, cost)
	local uid = B.Of(row)
	if not uid then return nil end
	local learn = ns.Groups and ns.Groups.Learn
	local hours = learn and learn.Of(id, name)
	Line("buy", Now(), uid, id, units, floor(cost + 0.5), floor(row.price or row.value or 0),
		-- "8.0*0.89": what your sales so far made of the counted price (GroupLearn.lua N.Brings)
		(hours and ("%.1f"):format(hours) or "") .. ((row.brings or 1) < 1 and ("*%.2f"):format(row.brings) or ""),
		name or "")
	return uid
end

function B.Out(uid, id, name, units, cost, income)
	if not Book() then return end
	Line("out", Now(), uid, id, units, floor(cost + 0.5), floor((income or 0) + 0.5), "", name or "")
end

-- A post that ran out or was cancelled: the deposit goes to the group the piece came from (Ben, Jan 1: 40g of lost
-- deposits stood nowhere, a quarter of what his groups seemed to earn). Market Flips count theirs in Trade.lua.
function B.Fee(key, id, name, deposit)
	local lot = key and ns.Paid and (db and type(db.paid) == "table" and db.paid[key] or {})[1]
	local uid = lot and lot[4]
	if not uid or uid == "rest" or (deposit or 0) <= 0 or not Book() then return end
	Line("fee", Now(), uid, id, 1, floor(deposit + 0.5), 0, "", name or "")
end

-- Once: the deposits lost before they were booked, from the log of ended auctions (Sales.lua ns.Journal; 5 % of the
-- vendor price for 2 h) and the purchases and sales of the same piece by their times.
local HOURS = { 2, 8, 24 }
function B.BackFees()
	local b = db and type(db.groupBook) == "table" and db.groupBook or nil
	if not b or b.fees or type(b.log) ~= "table" then return end
	b.fees = true
	local held = {} -- "id;name" -> { { from, to or nil, group }, ... } oldest first
	for _, text in ipairs(b.log) do
		local kind, t, group, id, units, name = tostring(text):match("^(%a+);(%d+);([^;]*);(%d+);(%d+);[^;]*;[^;]*;[^;]*;(.*)$")
		if kind and group ~= "rest" then
			local key = id .. ";" .. name
			local list = held[key] or {}
			held[key] = list
			for _ = 1, min(tonumber(units) or 0, 200) do
				if kind == "buy" then
					list[#list + 1] = { tonumber(t), nil, group }
				elseif kind == "sold" or kind == "out" then
					for _, x in ipairs(list) do
						if not x[2] then x[2] = tonumber(t) break end
					end
				end
			end
		end
	end
	local lines = {}
	for _, text in ipairs(type(db.sellLog) == "table" and db.sellLog or {}) do
		local kind, id, at, posted, dur, vendor, name = tostring(text):match("^(%a+);(%d+);%d+;(%d+);(%d+);[^;]*;[^;]*;(%d+);(%d+);(.*)$")
		if kind == "expired" or kind == "cancelled" then
			for _, x in ipairs(held[id .. ";" .. name] or {}) do
				if x[1] <= tonumber(posted) and (not x[2] or x[2] > tonumber(posted)) then
					local lost = floor(tonumber(vendor) * 0.05 * (HOURS[tonumber(dur)] or 2) / 2 + 0.5)
					if lost > 0 then lines[#lines + 1] = table.concat({ "fee", at, x[3], id, 1, lost, 0, "", name }, ";") end
					break
				end
			end
		end
	end
	for _, line in ipairs(lines) do b.log[#b.log + 1] = line end
end

-- The price the latest purchase of a piece for a group was counted with, and when; nil after TARGET_DAYS days.
B.TARGET_DAYS = 14
local targets = {}
function B.Target(id, name)
	local log = db and type(db.groupBook) == "table" and db.groupBook.log or nil
	if type(log) ~= "table" or not (id and name) then return nil end
	if targets.log ~= log or targets.n ~= #log or targets.last ~= log[#log] then
		targets = { log = log, n = #log, last = log[#log], by = {} }
		for _, text in ipairs(log) do
			local t, item, value, last, full = tostring(text):match("^buy;(%d+);[^;]*;(%d+);%d+;%d+;(%d+);([^;]*);(.*)$")
			if t and tonumber(value) > 0 then
				-- without what your sales made of it: the Sell rules (M.Topped) are measured against the market's price
				targets.by[item .. ":" .. full] = { floor(tonumber(value) / (tonumber(last:match("%*([%d.]+)$")) or 1) + 0.5), tonumber(t) }
			end
		end
	end
	local hit = targets.by[id .. ":" .. name]
	if hit and Now() - hit[2] <= B.TARGET_DAYS * 86400 then return hit[1], hit[2] end
end

function B.Sold(uid, id, name, units, cost, unit)
	if not Book() then return end
	Line("sold", Now(), uid, id, units, floor(cost + 0.5), floor((unit or 0) * units * (ns.AH_CUT or 0.95) + 0.5), "", name or "")
end
