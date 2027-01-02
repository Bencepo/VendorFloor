-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Buy > Groups from the full scan (Ben, Dec 27): the scan keeps what is on sale in a form the groups
-- can read, and the groups (the ticked ones, all when none is
-- ticked) are evaluated from it once the Groups tab shows, never before.
--
-- Gear is kept by its name: Forever writes a random suffix as a bonus ID in the auction's link, so the
-- scan's own price keys do not tell "of the Owl" from "of the Bear" (Variants.lua); the name does.
-- Everything else is kept as a ladder of its cheapest prices.
--
-- Nothing is bought from the scan: picking a find reads its auctions, and only those can be bought.
-- The auction house wants the item key of a variant. Its suffix number comes from what earlier group
-- searches learned (db.suffixText); without it, or when that key finds nothing, the other keys the item
-- can have are tried (c.keys, G.Check).

local _, ns = ...
local GetItemInfo = ns.GetItemInfo
local floor, min, max = math.floor, math.min, math.max
local ipairs, pairs, tonumber, type = ipairs, pairs, tonumber, type
local tsort = table.sort
local L = ns.L
local AH = C_AuctionHouse
local db
ns.ShareDB(function(value) db = value end)

local G = ns.Groups
local X = { done = {} } -- done: group -> evaluated from the scan X.time
G.Scan = X

X.MAX_AGE = 3600 -- an older scan is not evaluated any more
local STEPS = 25 -- prices kept of a material, cheapest first
local OFFERS = 6 -- the same for a piece of gear: enough for "3 listings below the group price"
local WEAPON = 2
local KEEP = { [0] = true, [3] = true, [5] = true, [7] = true } -- consumables, gems, reagents, trade goods

---------------------------------------------------------------------------
-- What the full scan hands over (FullScan.lua)
---------------------------------------------------------------------------

function X.Begin()
	X.building = nil
	if not ns.FeatureOn("buy") then return end
	X.building = { gear = {}, mats = {}, ids = {}, rest = {}, names = {}, rows = {}, told = 0 }
	for id in pairs(db and db.wishlist or {}) do X.building.ids[id] = true end
	for _, group in ipairs(db and db.groups or {}) do
		for _, id in ipairs(group.ids or {}) do X.building.ids[id] = true end
	end
end

-- Puts units at a price into a flat ladder { unit, units, unit, units, ... }, cheapest first.
local function Put(ladder, unit, units, most)
	local n = #ladder
	local at = n + 1
	while at > 1 and ladder[at - 2] >= unit do at = at - 2 end
	if ladder[at] == unit then
		ladder[at + 1] = ladder[at + 1] + units
		return
	end
	if at > 2 * most then return end
	table.insert(ladder, at, units)
	table.insert(ladder, at, unit)
	if #ladder > 2 * most then ladder[#ladder], ladder[#ladder - 1] = nil, nil end
end

-- One auction of a piece of gear (every one of the scan: kept short).
function X.Record(itemID, key, link, name, unit, count, own, short, complete)
	local b = X.building
	if not b or own then return end
	-- the same link (and name) again, as most auctions of a scan: its row is known
	local known = link and b.rows[link]
	if known and known[1] == name and known[2].level == (key and key.itemLevel or 0) then
		local e = known[2]
		unit = floor(unit)
		e.qty = e.qty + count
		if short then e.short = (e.short or 0) + count end
		if unit < e.low then e.low, e.link = unit, link end
		Put(e.ladder, unit, count, OFFERS)
		return
	end
	local given = name
	local shown = ns.LinkName(link)
	if shown and shown ~= "" and not (name and #name > #shown and name:sub(1, #shown) == shown) then name = shown end
	if not name then return end
	X.Tell(b, itemID, link, name, shown, complete)
	-- a name without its suffix: the link's bonus IDs tell it (once per link and scan)
	if link then
		local full = b.names[link]
		if full == nil then
			local V = ns.Variants
			local text = V and V.TextOf and not V.SuffixText(itemID, name) and V.TextOf(link)
			full = text and name .. " " .. text or false
			b.names[link] = full
			if full then b.told = b.told + 1 end
		end
		name = full or name
	end
	local level = key and key.itemLevel or 0
	local item = b.gear[itemID]
	if not item then
		item = {}
		b.gear[itemID] = item
		-- a blue or epic item goes by its own stats: read while the client has them
		if (G.Quality(itemID) or 0) >= 3 then G.ItemStats(itemID) end
	end
	unit = floor(unit)
	local uid = level .. ":" .. name
	local e = item[uid]
	if not e then
		e = { level = level, name = name, link = link, low = unit, qty = count, ladder = { unit, count }, short = short and count or nil }
		item[uid] = e
		if link then b.rows[link] = { given, e } end
		return
	end
	if link then b.rows[link] = { given, e } end
	e.qty = e.qty + count
	if short then e.short = (e.short or 0) + count end
	if unit < e.low then e.low, e.link = unit, link end
	Put(e.ladder, unit, count, OFFERS)
end

-- Where the suffixes of a scan come from, for /vf debug (Ben, Dec 29: 360 of 2,766 armour rows had one): per
-- distinct link whether the auction was complete, whether it has bonus IDs, and which name told the suffix. Of
-- items whose suffixes were learned, three links without one are kept word for word.
function X.Tell(b, itemID, link, name, shown, complete)
	local t = b.tell
	if not t then
		t = { seen = {}, links = 0, whole = 0, bonus = 0, link = 0, list = 0, none = 0, random = {}, samples = {} }
		b.tell = t
		for key in pairs(db and type(db.suffixBonus) == "table" and db.suffixBonus.item or {}) do
			t.random[tonumber(key:match("^%d+")) or 0] = true
		end
	end
	if not link or not t.random[itemID] or t.seen[link] then return end
	t.seen[link] = true
	t.links = t.links + 1
	if complete then t.whole = t.whole + 1 end
	local V = ns.Variants
	local bonus = V.Parse(link) ~= nil
	if bonus then t.bonus = t.bonus + 1 end
	if V.SuffixText(itemID, shown) then t.link = t.link + 1
	elseif V.SuffixText(itemID, name) then t.list = t.list + 1
	else
		t.none = t.none + 1
		if #t.samples < 3 then t.samples[#t.samples + 1] = (complete and "complete " or "incomplete ") .. link:gsub("|", "!") end
	end
end

function X.TellLog(b)
	local t = b.tell
	if not (t and ns.FullLog) then return end
	ns.FullLog("suffixes: %d links of items with random suffixes, %d complete, %d with bonus IDs, suffix in the link's name %d, in the list's name %d, none %d",
		t.links, t.whole, t.bonus, t.link, t.list, t.none)
	for _, s in ipairs(t.samples) do ns.FullLog("without a suffix: %s", s) end
	b.tell = nil
end

-- Others' auctions of an item by unit price: the prices, lowest first, and [price] = units.
local function Ladder(a)
	local at, units = {}, {}
	for _, x in ipairs(a) do
		if not x[3] then
			local unit = floor(x[1])
			if not units[unit] then at[#at + 1] = unit end
			units[unit] = (units[unit] or 0) + x[2]
		end
	end
	tsort(at)
	return at, units
end

-- All auctions of an item that is no gear: a = { { unit, units, own }, ... } in any order.
function X.Item(itemID, a)
	local b = X.building
	if not b then return end
	local _, classID = G.facts.Instant(itemID)
	if not (KEEP[classID] or b.ids[itemID]) then return end
	local at, units = Ladder(a)
	if not at[1] then return end
	local ladder = b.mats[itemID]
	if ladder then -- gear on the watchlist: another item level of it
		for _, unit in ipairs(at) do Put(ladder, unit, units[unit], STEPS) end
		return
	end
	ladder = {}
	for i = 1, min(#at, STEPS) do ladder[#ladder + 1], ladder[#ladder + 2] = at[i], units[at[i]] end
	b.mats[itemID] = ladder
end

-- An item far below its own usual price (FullScan.lua, the Market Flips check): plan = what to buy of it
-- (Market:PlanFlip). Kept for Market Flips; of an item with several keys the better one.
function X.Flip(it, plan, days)
	local b = X.building
	if not b then return end
	local base = GetItemInfo(it.id)
	local shown = ns.LinkName(it.link) or it.name
	if base and shown and shown ~= base then return end -- "of the Bear": its prices mix all suffixes
	local gain = plan.net * plan.units - plan.cost -- net: a unit after the cut
	local old = b.rest[it.id]
	if old and old.gain >= gain then return end
	local at, units = Ladder(it.a)
	local ladder = {}
	for i = 1, min(#at, STEPS) do ladder[i] = { at[i], units[at[i]] } end
	b.rest[it.id] = { key = it.key, name = base or it.name, link = it.link, gain = gain, limit = plan.maxUnit, value = plan.resale,
		units = plan.units, days = days or 0, ladder = ladder }
end

-- The scan is complete.
---------------------------------------------------------------------------
-- What sells on the whole market (Ben, Dec 27): two full scans of one session, 10 minutes to 2 hours
-- apart. A cheap offer of the first that is gone in the second was bought or cancelled. Offers that
-- could have run out are left out, and a new offer of the same item counts against one gone (posted
-- again). Only for comparing kinds of items, not a sales figure.
-- db.flow["slot;subclass;suffix;level/10;quality"] or [item ID] = { offer hours, gone, gone less new, pairs }
---------------------------------------------------------------------------

X.FLOW_MIN, X.FLOW_MAX = 600, 7200
X.COMPARE_MS = 4 -- a frame

-- Offers of a that b has no more, and of b that a did not have; prices past the end of a full ladder
-- are not known. Also the units looked at.
local function Gone(a, b, most)
	local gone, new, units = 0, 0, 0
	local function End(l) return l and #l >= 2 * most and l[#l - 1] or math.huge end
	local last = min(End(a), End(b))
	local at = {}
	for i = 1, b and #b or 0, 2 do if b[i] <= last then at[b[i]] = b[i + 1] end end
	for i = 1, #a, 2 do
		if a[i] <= last then
			units = units + a[i + 1]
			gone = gone + max(a[i + 1] - (at[a[i]] or 0), 0)
			at[a[i]] = max((at[a[i]] or 0) - a[i + 1], 0)
		end
	end
	for _, n in pairs(at) do new = new + n end
	return gone, new, units
end
X.Gone = Gone

function X.FlowKey(id, name)
	local _, _, quality, _, level, _, _, _, loc, _, _, _, sub = ns.GetItemInfo(id)
	if not loc then return nil end
	local entry = G.kit.SuffixEntry(name)
	return ("%s;%d;%s;%d;%d"):format(loc:gsub("^INVTYPE_", ""), sub or 0, entry and entry.name or "", floor((level or 0) / 10), quality or 0)
end

function X.Compare(a, b)
	local dt = a and a.time and b.time - a.time
	if not (db and dt and dt >= X.FLOW_MIN and dt <= X.FLOW_MAX and a.house == b.house) then return end
	if not (C_Timer and type(C_Timer.After) == "function") then return end
	db.flow = type(db.flow) == "table" and db.flow or {}
	local flow, hours = db.flow, dt / 3600
	local function Count(key, x, y, most, short)
		local gone, new, units = Gone(x, y, most)
		gone = max(gone - (short or 0), 0)
		local f = flow[key]
		if not f then
			f = { 0, 0, 0, 0 }
			flow[key] = f
		end
		f[1], f[2], f[3], f[4] = f[1] + units * hours, f[2] + gone, f[3] + max(gone - new, 0), f[4] + 1
	end
	local id, item = next(a.gear)
	local mat, ladder = next(a.mats)
	local function Some()
		if db.house and db.house ~= a.house then return end
		local t0 = debugprofilestop and debugprofilestop()
		local stop = type(t0) == "number" and t0 + X.COMPARE_MS
		for _ = 1, 150 do
			if id then
				local now = b.gear[id]
				for uid, e in pairs(item or {}) do
					local key = X.FlowKey(id, e.name)
					if key then Count(key, e.ladder, now and now[uid] and now[uid].ladder, OFFERS, e.short) end
				end
				id, item = next(a.gear, id)
			elseif mat then
				Count(mat, ladder, b.mats[mat], STEPS)
				mat, ladder = next(a.mats, mat)
			else
				return
			end
			if stop and debugprofilestop() >= stop then break end
		end
		C_Timer.After(0, Some)
	end
	C_Timer.After(1, Some)
end

function X.Done()
	local b = X.building
	X.building = nil
	if not (b and ns.FeatureOn("buy")) then return end
	X.TellLog(b)
	b.time, b.house, b.ids, b.names, b.rows = time(), db.house or "faction", nil, nil, nil
	local before = X.current
	X.current = b
	X.Compare(before, b)
	-- one frame later: the scan's own end comes first
	if C_Timer and type(C_Timer.After) == "function" then C_Timer.After(0, X.Check) else X.Check() end
end

-- The scan the groups can use: of the auction house you are at, and not too old.
function X.Here()
	local c = X.current
	if not c or c.house ~= (db and db.house or "faction") or time() - c.time > X.MAX_AGE then return nil end
	return c
end

---------------------------------------------------------------------------
-- Three groups of the addon's own (Ben, Dec 28: they took over the tabs Watchlist and Market Flips):
-- "watch", first in the list: your items, each at its own limit (db.wishlist); "rest", last: what no
-- group covers, judged by the item's own price history; "de", before it: gear cheaper than what disenchanting
-- it brings (Ben, Dec 29: it was half of the Snipe page and is no sniping, the finds come from the full scan and
-- wait). They are material groups to the rest of the
-- code (c.mat), but not in db.groups: no export, no delete. Their ticks are in db.groupTicks.
---------------------------------------------------------------------------

local O = { MOST = 20 } -- finds of Market Flips
G.Own = O

local function Ticks()
	if type(db.groupTicks) ~= "table" then
		-- once: with ticks set, both join in, as their tabs did
		local any = false
		for _, group in ipairs(db.groups or {}) do any = any or group.ticked and true end
		db.groupTicks = any and { watch = true, rest = true } or {}
	end
	if not db.groupTickDe then
		-- once, as above: with ticks set it joins in, else its finds would stay away unseen
		local any = next(db.groupTicks) ~= nil
		for _, group in ipairs(db.groups or {}) do any = any or group.ticked and true end
		db.groupTickDe = true
		db.groupTicks.de = any or nil
	end
	return db.groupTicks
end

local META = {
	__index = function(t, k)
		if k == "ticked" then return db and Ticks()[rawget(t, "virtual")] or nil end
		if k == "ids" then return O.Ids(t) end
	end,
	__newindex = function(t, k, v)
		if k == "ticked" then Ticks()[t.virtual] = v and true or nil else rawset(t, k, v) end
	end,
}
O.watch = setmetatable({ virtual = "watch", kind = "mat", type = "none", name = L["Watchlist"], samples = {}, minProfit = 0 }, META)
O.rest = setmetatable({ virtual = "rest", kind = "mat", type = "none", name = L["Market Flips"], samples = {}, minProfit = 0 }, META)

O.de = setmetatable({ virtual = "de", kind = "mat", type = "none", name = L["Disenchant"], samples = {}, minProfit = 0 }, META)

function O.Ids(group)
	local ids = {}
	if group.virtual == "watch" then
		for id in pairs(db and db.wishlist or {}) do ids[#ids + 1] = id end
		tsort(ids)
	end
	return ids
end

function O.Text(group)
	if group.virtual == "watch" then return L["Your items, each up to its own limit."] end
	if group.virtual == "de" then
		return L["Green and blue gear that costs less than the materials it disenchants into (an estimate after the cut and deposits). Filled by every full scan; purchases go to the disenchant basket."]
	end
	return L["Buy cheap, post again: what none of your groups covers (recipes, bags, pets), far below its usual lowest price. Run a full scan, buy here, then post it under Sell. The best %d finds; no grey items, gear only if you sold it before."]:format(O.MOST)
end

-- What to buy of an item (GroupsMat.lua M.Plan).
function O.Plan(group, id, ladder)
	local M = G.Mat
	if group.virtual == "watch" then
		local want = db.wishlist and db.wishlist[id]
		if not (want and want.max) then return nil end
		return M.Take(ladder, want.max, (want.qty or 0) > 0 and want.qty or math.huge, (M.Value(id)))
	end
	local e = O.specs and O.specs[id]
	if not e then return nil end
	local plan = M.Take(ladder, e.limit, e.units, e.value, nil, e.days)
	if not plan then return nil end
	-- it sells below the cheapest auction left: the check of the scan again with that price
	local value = min(e.value, plan.next or e.value)
	if not ns.Market:JudgeFlipFast(db, { ready = true, marketValue = value, days = e.days }, plan.first) then return nil end
	plan.days = e.lowDays or e.days
	plan.value, plan.profit = value, floor(value * plan.units * (ns.AH_CUT or 0.95)) - plan.cost
	return plan
end

-- What an item is really on sale for: the median of its lowest prices on the days before today (Ben, Dec 28:
-- "wild items": the usual price of all listings counts fantasy prices too, Eternal Wraps "worth" 25g stood
-- there for 10g every day). At least LOW_DAYS days, most of them close together; nil else.
O.LOW_DAYS, O.STEADY = 3, 0.7
function O.Usual(key)
	local days = type(db.lowDays) == "table" and db.lowDays[ns.DealKey(key)]
	if type(days) ~= "table" then return nil end
	local today, list = floor(time() / 86400), {}
	for day, unit in pairs(days) do
		if type(day) == "number" and day < today and day > today - 14 and type(unit) == "number" and unit > 0 then list[#list + 1] = unit end
	end
	local n = #list
	if n < O.LOW_DAYS then return nil end
	tsort(list)
	local mid = n % 2 == 1 and list[(n + 1) / 2] or floor((list[n / 2] + list[n / 2 + 1]) / 2)
	local near = 0
	for _, unit in ipairs(list) do if unit >= mid * 0.6 and unit <= mid * 1.6 then near = near + 1 end end
	if near < n * O.STEADY then return nil end
	return mid, n
end

-- Something people buy: never grey, weapons and armour only when you have sold that item yourself (three
-- of four pieces of gear run out unsold, and what sells is what the groups look for).
function O.Wanted(id)
	local _, _, quality, _, _, _, _, _, _, _, _, classID = GetItemInfo(id)
	if not quality or quality == 0 then return false end
	if classID ~= 2 and classID ~= 4 then return true end
	local h = type(db.sellHist) == "table" and db.sellHist[id]
	return h and (h.sold or 0) > 0 or false
end

-- Does one of your groups look for this item? Its price counts then, ticked or not.
function O.Covered(id, name, link)
	for _, group in ipairs(db.groups or {}) do
		if G.IsMat(group) then
			for _, x in ipairs(group.ids or {}) do if x == id then return true end end
			if G.Mat.IsInTrade(group, id) then return true end
		elseif G.TypeFits(group.type, id, group.qmin) and G.Matches(group, id, name, link) then
			return true
		end
	end
	return false
end

-- The finds of Market Flips: only from the full scan, one per item, the most profitable ones.
function O.Rest(group, run)
	local out, scan = {}, X.Here()
	if not (run.scan and scan) then return out end
	O.specs = scan.rest or {}
	for id, e in pairs(O.specs) do
		G.Step()
		local usual, days = O.Usual(e.key)
		if usual then
			e.resale = e.resale or e.value -- as the scan planned it
			e.value, e.days, e.lowDays = min(e.resale, usual), e.days, days
		end
		if usual and O.Wanted(id) and not (db.wishlist and db.wishlist[id]) and not (db.ignore and db.ignore[id]) and not O.Covered(id, e.name, e.link) then
			local c = G.Mat.Candidate(group, id, e.ladder)
			if c and c.profit >= ns.GetMin("flips", "net") then
				c.key = e.key or c.key
				out[#out + 1] = c
			end
		end
	end
	tsort(out, G.kit.ByProfit)
	for i = #out, O.MOST + 1, -1 do out[i] = nil end
	return out
end

-- The value of one: with as many as would lie in the basket then, more materials than the market takes near its
-- low count for less.
local function Worth(id, link, units)
	local planned = ns.DePlanned(id, units)
	return ns.DisenchantValue(link or id, nil, planned) or link and ns.DisenchantValue(id, nil, planned) or nil
end

-- The finds of Disenchant: rows of gear (one auction a click) whose value is what disenchanting brings.
-- All that bring anything; the least profit is applied to what is shown (O.DePasses).
function O.De(group, run)
	local out, scan = {}, X.Here()
	if not (run.scan and scan and ns.DisenchantValue) then return out end
	local numbers = O.SuffixNumbers()
	for id, item in pairs(scan.gear) do
		G.Step()
		local quality = G.Quality(id)
		if (quality == 2 or quality == 3) and not (db.ignore and db.ignore[id]) then
			for _, e in pairs(item) do
				G.Step()
				local value = Worth(id, e.link, 1)
				if value and e.low < value then
					local n = 0
					for i = 1, #e.ladder, 2 do if e.ladder[i] < value then n = n + e.ladder[i + 1] end end
					if n > 1 then value = Worth(id, e.link, n) or value end
					local row = e.low < value and O.Entry(id, e, numbers)
					if row then
						local c = { de = true, group = group, id = id, key = row.key, keys = row.keys, name = row.name, link = row.link,
							icon = row.icon, quality = quality, level = select(5, GetItemInfo(id)), unit = e.low, qty = e.qty, offers = e.ladder,
							price = floor(value), vendor = select(11, GetItemInfo(id)) or 0, commodity = false,
							own = "de:" .. id .. ":" .. row.name, suffix = row.name ~= GetItemInfo(id) and G.fit.Suffix(id, row.name) or nil }
						c.profit = c.price - c.unit
						out[#out + 1] = c
					end
				end
			end
		end
	end
	tsort(out, G.kit.ByProfit)
	return out
end

-- The one field of its page (per item) and the margin every estimate needs.
function O.DePasses(c, now) return ns.Worth(c.price, now or c.unit, "de") end

-- How many of it are worth buying: the auctions at a price that passes the page's minimum. Second: the scan
-- keeps only the cheapest prices, there may be more.
function O.DeUnits(c)
	local n, all, offers = 0, 0, c.offers or {}
	for i = 1, #offers, 2 do
		all = all + offers[i + 1]
		if O.DePasses(c, offers[i]) then n = n + offers[i + 1] end
	end
	return n, not c.read and n == all and (c.qty or 0) > all
end

-- Its auctions were read: any of this item will do, they all give the same materials.
function O.DeCheck(c)
	local S, first, waits, offers = ns.shop, nil, false, {}
	for _, a in ipairs(S.listings or {}) do
		if (a.own or 0) < (a.qty or 1) then
			waits = waits or a.waitAt ~= nil
			first = first or a
			offers[#offers + 1], offers[#offers + 2] = a.unit, (a.qty or 1) - (a.own or 0)
		end
	end
	if first then c.offers, c.read = offers, true end
	if waits then return end
	if not first and c.keys and c.keys[2] then -- the item's next key, as for other finds of the scan
		table.remove(c.keys, 1)
		c.key = c.keys[1]
		return S.Open(c)
	end
	c.keys = nil
	c.price = floor(Worth(c.id, c.link, 1) or 0)
	if not first or first.unit >= c.price then return G.Drop(c, L["%s: none left below what its materials bring."]:format(c.name)) end
	local at
	for i, x in ipairs((G.View(G.sel))) do if x == c then at = i end end
	c.unit, c.profit = first.unit, c.price - first.unit
	if G.Passes(c) then
		G.Enough(c)
		return
	end
	G.pick = nil
	G.AfterPick((G.View(G.sel)), at)
	ns.ShopStatus(L["%s: now below the margin."]:format(c.name))
end

function O.DeTip(c)
	local Money = ns.Money
	local shift, Pair, Gap, Foot = G.TipFrame(c)
	local now = G.Now(c)
	local b = ns.DeBreakdown(c.link or c.id, nil, ns.DePlanned(c.id, 1))
	if not shift or not b then
		Pair(L["Buy now"], now and Money(now) or L["gone"])
		Pair(L["Materials (estimate)"], Money(c.price))
		if now then Pair(L["Profit"], ns.Gain(c.price - now), true) end
		Gap()
		Pair(L["Vendor pays"], Money(c.vendor))
		local left, held = ns.DeCapLeft(c.id)
		held = held or db.deBasket and db.deBasket[c.id] or 0
		if held > 0 then Pair(L["In your disenchant basket"], left and ("%d / %d"):format(held, held + left) or tostring(held)) end
		return Foot()
	end
	local function Line(label, amount, always)
		amount = floor(amount + 0.5)
		if amount ~= 0 or always then Pair(label, amount < 0 and "−" .. Money(-amount) or Money(amount)) end
	end
	Line(b.n and b.w and L["Disenchant table at the current low"] or L["Materials at the current low"], b.table, true)
	if b.n and b.w then Line(L["Your own %d disenchants (the table counts as %d)"]:format(b.n, b.w), b.own, true) end
	Line(L["Not above the usual price"], b.usual)
	Line(L["Not above your own sold price"], b.sold)
	Line(L["More than the market holds near its low (%d items)"]:format(b.planned), b.depth)
	Line(L["Auction house cut (5%)"], b.cut, true)
	Line(L["Deposits until the materials sell (relisting)"], b.deposit)
	Pair(L["Materials (estimate)"], Money(c.price), true)
	return Foot()
end

-- The lowest price known of a watched item, and whether it is within the limit.
function O.Now(id)
	local unit = ns.Lowest and ns.Lowest(id)
	local want = db.wishlist and db.wishlist[id]
	return unit, unit ~= nil and want ~= nil and unit <= (want.max or 0)
end

-- A purchase of one of their finds, for the ledger: Market Flips is bought to post again (the Sell
-- side proposes the price it was counted with), the watchlist to keep. True when it was counted here.
function O.Record(c, qty, cost)
	local kind = c and (c.mat or c.de) and c.group and c.group.virtual
	if not kind then return false end
	if kind == "de" then
		ns.RecordBuy(c.id, qty, cost, floor((c.price or 0) * qty), "de", c.link or c.name)
		return true
	end
	if kind == "rest" then
		ns.RecordBuy(c.id, qty, cost, floor((c.value or 0) * qty * (ns.AH_CUT or 0.95)), "flips")
		return true
	end
	ns.RecordBuy(c.id, qty, cost, 0, "wish")
	return false -- what you paid still counts if you sell it after all
end

---------------------------------------------------------------------------
-- Evaluating
---------------------------------------------------------------------------

-- Suffix text ("of the Owl") -> the number the auction house gives it, from what the searches learned.
local function SuffixNumbers()
	local t = db.suffixText
	local out = {}
	if type(t) ~= "table" or type(t.text) ~= "table" or t.locale ~= (GetLocale and GetLocale() or "enUS") then return out end
	for num, text in pairs(t.text) do
		text = type(text) == "string" and text:gsub("^%s+", "")
		if text and text ~= "" then out[text] = tonumber(num) end
	end
	return out
end

-- The item keys a variant can have, the likeliest first. Weapons come without a suffix number in the
-- auction house's lists, armour with it.
local function Keys(id, level, num, classID)
	local make = AH.MakeItemKey
	local function Key(suffix, lvl)
		return make and make(id, lvl, suffix) or { itemID = id, itemLevel = lvl or 0, itemSuffix = suffix or 0, battlePetSpeciesID = 0 }
	end
	local keys = {}
	if num and classID ~= WEAPON then keys[1] = Key(num, level) end
	keys[#keys + 1] = Key(0, level)
	if num and classID == WEAPON then keys[#keys + 1] = Key(num, level) end
	keys[#keys + 1] = make and make(id) or Key(0, 0)
	return keys
end

local function Entry(id, e, numbers)
	local base, _, quality, _, _, _, _, _, _, icon = GetItemInfo(id)
	if not base then return nil end
	local _, classID = G.facts.Instant(id)
	local suffix = e.name ~= base and e.name:sub(1, #base) == base and e.name:sub(#base + 1):gsub("^%s+", "") or nil
	local keys = Keys(id, e.level, suffix and numbers[suffix], classID)
	local ladder = {}
	for i = 1, #e.ladder, 2 do ladder[#ladder + 1] = { e.ladder[i], e.ladder[i + 1] } end
	return { key = keys[1], keys = keys, name = e.name, low = e.low, qty = e.qty, link = e.link, ladder = ladder,
		quality = quality, icon = icon, commodity = false,
		-- the key does not tell the variant: the name of each auction does
		drilled = suffix ~= nil and (keys[1].itemSuffix or 0) == 0 }
end

O.Entry, O.SuffixNumbers = Entry, SuffixNumbers

-- The lowest price of a variant, under the key a live search keeps it (Ben, Jan 1): the scan's own price keys mix all
-- suffixes, so only live group searches fed the daily lows a weapon or blue with a suffix is valued by. Once per
-- scan, and not from an older one: a live search may have told a newer price since.
X.STORE_AGE = 600
function X.Store(row, e)
	e.stored = true
	local suffix = G.fit.Suffix(row.key.itemID, row.name)
	local key = suffix and G.SuffixKey(row.key.itemID, e.level, suffix)
	if key then ns.StoreLow(ns.DealKey(key), row.low) end
end

-- Evaluates groups from the scan, in slices, as a search does with what it read.
function X.Run(groups)
	local scan = X.Here()
	if not (scan and groups[1]) or G.run then return false end
	local run = { groups = groups, scan = scan.time, rows = {}, queries = {}, qi = 1, pages = 0, asked = 0, reused = 0, list = {},
		ladders = {}, matq = { at = 0, all = {} } }
	G.run, G.job = run, nil
	G.slices, G.slowest, run.began = 0, 0, GetTime()
	ns.ShopStatus(L["Evaluating your full scan …"])
	return X.Load(run)
end

-- The items of the scan the game has no data of any more: without it an item has no name, level or vendor
-- price and was left out without a word (Ben, Dec 29: 8 items of 40 were left of a cloth group a quarter of an
-- hour after the scan). They are asked for first; it goes on when nothing new comes for LOAD_STILL looks.
X.LOAD_STILL, X.LOAD_WAIT, X.LOAD_BATCH = 20, 0.1, 50
function X.Load(run)
	local scan, get = X.current, C_Item and C_Item.RequestLoadItemDataByID
	local cached = C_Item and C_Item.IsItemDataCachedByID
	local timer = C_Timer and type(C_Timer.After) == "function"
	-- which ones: in slices, thousands of items times all groups (Ben, Dec 29: gone through anew every 0.2 s
	-- in one go, and all asked for at once, it took the frame rate to 6)
	G.kit.Start(function()
		local list = {}
		for id in pairs(scan and scan.gear or {}) do
			G.Step()
			-- (asking for the info makes the game load an item it does not have)
			local have = ns.itemKept[id] ~= nil
			if not have and (not cached or cached(id)) then have = ns.KeepItemInfo(id) end
			if not have then
				for _, group in ipairs(run.groups) do
					if group.virtual == "de" or not G.IsMat(group) and G.TypeFits(group.type, id, group.qmin) then
						list[#list + 1] = id
						break
					end
				end
			end
		end
		if not list[1] or not get then return X.After(function() X.Evaluate(run, #list) end) end
		run.waited = #list
		if not timer then
			for _, id in ipairs(list) do get(id) end
			return X.Evaluate(run, #list)
		end
		X.After(function() X.Wait(run, list, {}, 1, 0) end)
	end)
	return true
end

-- On the next frame, outside the slice that ends here.
function X.After(fn)
	if C_Timer and type(C_Timer.After) == "function" then C_Timer.After(0, fn) else fn() end
end

-- A batch at a time: open = asked for and not there yet, at = the next one of list to ask for.
function X.Wait(run, list, open, at, still)
	if G.run ~= run then return end
	local cached, left = C_Item.IsItemDataCachedByID, {}
	for _, id in ipairs(open) do
		-- kept at once: a moment later the client may have forgotten it again
		local have = (not cached or cached(id)) and ns.KeepItemInfo(id)
		if not have then left[#left + 1] = id end
	end
	still = #left < #open and 0 or still + 1
	-- ones that never come do not hold up the others
	local gone = run.gone or 0
	if still >= X.LOAD_STILL then gone, left, still = gone + #left, {}, 0 end
	run.gone = gone
	while list[at] and #left < 2 * X.LOAD_BATCH and at <= (run.batch or 0) + X.LOAD_BATCH do
		C_Item.RequestLoadItemDataByID(list[at])
		left[#left + 1], at = list[at], at + 1
	end
	run.batch = at - 1
	if not left[1] then return X.Evaluate(run, gone) end
	G.ScanStatus(L["Evaluating your full scan …"])
	C_Timer.After(X.LOAD_WAIT, function() X.Wait(run, list, left, at, still) end)
end

function X.Evaluate(run, missing)
	if G.run ~= run then return false end
	run.loadedAt = GetTime()
	local groups, scan = run.groups, X.current
	G.kit.Start(function()
		local numbers = SuffixNumbers()
		local gear, mats, lost = {}, false, 0
		local fresh = time() - scan.time <= X.STORE_AGE
		for _, group in ipairs(groups) do
			if G.IsMat(group) then mats = true else gear[#gear + 1] = group end
		end
		if gear[1] then
			for id, item in pairs(scan.gear) do
				G.Step()
				local fits = false
				for _, group in ipairs(gear) do
					if G.TypeFits(group.type, id, group.qmin) then fits = true break end
				end
				if fits then
					for _, e in pairs(item) do
						G.Step()
						local row = Entry(id, e, numbers)
						if row then
							run.list[#run.list + 1] = row
							if fresh and not e.stored then X.Store(row, e) end
						else
							lost = lost + 1
						end
					end
				end
			end
		end
		if gear[1] and ns.FullLog then
			local n = { 0, 0, 0, 0 }
			for _, e in ipairs(run.list) do
				G.Step()
				local _, classID = G.facts.Instant(e.key.itemID)
				local at = classID == WEAPON and 1 or 3
				n[at] = n[at] + 1
				if G.fit.Suffix(e.key.itemID, e.name) then n[at + 1] = n[at + 1] + 1 end
			end
			ns.FullLog("groups, from the scan: %d weapon rows (%d with suffix), %d armour rows (%d with suffix), %d names by bonus ID, %d items loaded late, %d missing, %d rows lost",
				n[1], n[2], n[3], n[4], scan.told or 0, (run.waited or 0) - missing, missing, lost)
		end
		if mats then
			for id, flat in pairs(scan.mats) do
				G.Step()
				local ladder = {}
				for i = 1, #flat, 2 do ladder[#ladder + 1] = { flat[i], flat[i + 1] } end
				run.ladders[id] = ladder
				run.matq.all[#run.matq.all + 1] = id
			end
		end
		G.kit.Finish(run)
	end)
	return true
end

-- Groups.lua Finish: these groups are evaluated.
function X.Finished(run)
	for _, group in ipairs(run.groups) do X.done[group] = true end
	if ns.SnipeGroups then ns.SnipeGroups.Done(run.scan) end
	if ns.FullLog and run.began then
		ns.FullLog("groups, from the scan: %d groups in %.1f s, %.1f s of it waiting for items, %d slices, the slowest %.0f ms", #run.groups,
			GetTime() - run.began, (run.loadedAt or run.began) - run.began, G.slices or 0, G.slowest or 0)
	end
	X.Merge()
end

-- The table's list: the finds of every group evaluated from this scan that counts (G.Wanted).
function X.Merge()
	local groups = {}
	for _, group in ipairs(G.Wanted()) do
		if X.done[group] and G.found[group] then groups[#groups + 1] = group end
	end
	local list = G.Union(groups)
	tsort(list, G.kit.ByProfit)
	G.result = { groups = groups, list = list, scan = X.time, at = time(), all = G.Ticked()[1] == nil }
	local shown, kept = false, false
	for _, group in ipairs(groups) do shown = shown or group == G.sel end
	if groups[1] and (not shown or G.folderSel) then G.sel, G.folderSel = groups[1], nil end
	for _, c in ipairs(list) do kept = kept or c == G.pick end
	if not kept then G.pick = nil end
end

-- Does the list on screen stand for the ticks as they are?
local function Current(ticked)
	local r = G.result
	if r and (r.all or false) ~= (G.Ticked()[1] == nil) then return false end
	if not (r and r.scan == X.time) or #r.groups ~= #ticked then return false end
	local have = {}
	for _, group in ipairs(r.groups) do have[group] = true end
	for _, group in ipairs(ticked) do if not have[group] then return false end end
	return true
end

function X.Text()
	local age = floor((time() - (X.time or time())) / 60)
	return age < 1 and L["from your full scan just now"] or L["from your full scan %d min ago"]:format(age)
end

-- Called when the Groups tab shows, when a scan ends and when a tick changes: evaluates the ticked
-- groups (all when none is ticked) the scan was not evaluated for yet. Not while the tab is hidden (Ben), a search runs or
-- continuous mode is on; the list of a search made after the scan stays.
function X.Check()
	local root = G.page and G.page.root
	if not ns.FeatureOn("buy") then return end
	-- (also hidden while Snipe shows group finds: GroupSnipe.lua)
	local seen = root and (root.IsVisible or root.IsShown)(root) or ns.SnipeGroups and ns.SnipeGroups.On()
	if not (ns.ahOpen and seen) or G.run or G.loop.on then return end
	if ns.full and ns.full.active then return end
	local scan = X.Here()
	local r = G.result
	if not scan or r and not r.scan and (r.at or 0) >= scan.time then return end
	if X.time ~= scan.time then
		X.time = scan.time
		wipe(X.done)
		G.result, G.pick = nil, nil
		wipe(G.found)
	end
	local ticked, missing = G.Wanted(), {}
	for _, group in ipairs(ticked) do
		if not (X.done[group] and G.found[group]) then missing[#missing + 1] = group end
	end
	if missing[1] then return X.Run(missing) end
	if not Current(ticked) then
		if ticked[1] then X.Merge() else G.result, G.pick = nil, nil end
		G.SelectFirst()
		ns.RefreshWindow()
	end
end
