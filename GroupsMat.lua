-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Material groups (Buy > Groups, stage 1 of Ben's concept, Dec 26): a list of items and/or a trade
-- category, with a limit per unit: the robust value (ns.Robust: median of the daily lows) less a
-- percentage, and/or a fixed price. A find is the units of others at or below the limit, the
-- cheapest first, up to the group's maximum; one click buys them (the game's quote is confirmed
-- with a second click, as for every commodity). Texts: VFG2: (Groups.lua).

local _, ns = ...
local G = ns.Groups
local M = {}
G.Mat = M

local GetItemInfo = ns.GetItemInfo
local floor, max, min = math.floor, math.max, math.min
local ipairs, pairs, tonumber, type = ipairs, pairs, tonumber, type
local tsort, tremove = table.sort, table.remove
local L = ns.L
local AH = C_AuctionHouse
local db -- the saved variables, set at ADDON_LOADED
ns.ShareDB(function(value) db = value end)

M.DEFAULT_PCT = 15
M.LITTLE_DAYS = 3  -- under this many days of daily lows the usual price counts, marked "little data"
M.MAX_OPEN = 60    -- items of a category opened per run
M.TRADE = 7        -- Trade Goods
M.bought = {}      -- itemID -> units bought through a material group this session
M.INFO_TRIES = 4   -- times 0.2 s a search waits for the item's data
M.PIPE = 3         -- commodity searches under way at once, as the throttle lets them out
M.ITEM_WAIT = 3    -- seconds without an answer: asked once more,
M.RETRY_WAIT = 2   -- and skipped after this many more
local VOLUME_DAYS = 14

local function Money(v) return ns.Money(v) end

---------------------------------------------------------------------------
-- The find rule
---------------------------------------------------------------------------

-- The value of one unit: the robust value; under three days of daily lows the usual price. Returns
-- value, little data, days. nil without any price history.
function M.Value(id)
	local pk = ns.PlainKey(id)
	local v, days, from = ns.Robust.Value(pk)
	if from == "lows" and days < M.LITTLE_DAYS then
		local usual = ns.MarketValue(pk)
		if usual then v = floor(usual + 0.5) end
	end
	if not v or v <= 0 then return nil end
	if ns.ResalePrice then v = ns.ResalePrice(v, id) end -- yours ran out unsold at more
	return v, days < M.LITTLE_DAYS, days
end

-- The percent under value of a group; nil: only the fixed price counts.
-- The field under the buttons counts for every group; a group's own percentage when it is higher.
function M.Pct(group)
	if not group.pct and group.cap then return nil end
	return max(group.pct or 0, M.Below())
end

-- The field's value. Until it is set: 15, or what the least strict group has, so that nothing changes.
function M.Below()
	if not db then return M.DEFAULT_PCT end
	if not tonumber(db.groupMatPct) then
		local least = M.DEFAULT_PCT
		for _, g in ipairs(db.groups or {}) do if g.kind == "mat" and g.pct then least = min(least, g.pct) end end
		db.groupMatPct = least
	end
	return db.groupMatPct
end

-- Every material find on hand is worked out again; from the full scan also those it left out so far.
function M.SetBelow(value)
	value = tonumber(value)
	if not (value and db) then return end
	db.groupMatPct = min(max(floor(value), 0), 90)
	local done = {}
	local function Again(list)
		for _, c in ipairs(list or {}) do
			if c.mat and c.ladder and not done[c] then
				done[c] = true
				local plan = M.Plan(c.group, c.id, c.ladder)
				if plan then M.Fill(c, plan) else c.units = 0 end
			end
		end
	end
	Again(G.result and G.result.list)
	for _, list in pairs(G.found) do Again(list) end
	local at = {}
	M.setAt = at
	local function Scan()
		if M.setAt ~= at or not (G.Scan and G.result and G.result.scan) or G.run then return end
		for group in pairs(G.Scan.done) do if G.IsMat(group) then G.Scan.done[group] = nil end end
		G.Scan.Check()
	end
	if C_Timer and type(C_Timer.After) == "function" then C_Timer.After(0.8, Scan) end
	if ns.RefreshWindow then ns.RefreshWindow() end
end

-- The most a unit may cost: value less the percentage and/or the fixed price (the lower), and with
-- a percentage never so much that the flip (after the cut and the deposit) pays under the group's
-- minimum profit. nil: no limit can be told (a percentage without a value): no find.
function M.Limit(group, id, value)
	local pct, cap = M.Pct(group), tonumber(group.cap)
	if not pct then return cap end
	if not value then return nil end
	local limit = floor(value * (100 - pct) / 100)
	if cap then limit = min(limit, cap) end
	local deposit = floor(ns.UnitDeposit and ns.UnitDeposit(id) or 0)
	limit = min(limit, floor(value * (ns.AH_CUT or 0.95)) - deposit - (tonumber(group.minProfit) or 0))
	return limit > 0 and limit or nil
end

-- The units on offer on a usual day (median of the last 14 days of the price history); nil when the
-- history holds none.
function M.Volume(id)
	local h = db and db.marketHistory and db.marketHistory[ns.PlainKey(id)]
	local units = h and h.units
	if type(units) ~= "table" then return nil end
	local list, today = {}, floor(time() / 86400)
	for day, n in pairs(units) do
		if type(day) == "number" and day > today - VOLUME_DAYS and type(n) == "number" then list[#list + 1] = n end
	end
	if not list[1] then return nil end
	tsort(list)
	local n = #list
	if n % 2 == 1 then return list[(n + 1) / 2] end
	return floor((list[n / 2] + list[n / 2 + 1]) / 2)
end

local function Listed(ladder)
	local n = 0
	for _, e in ipairs(ladder) do n = n + e[2] end
	return n
end

-- What of an item to buy. ladder: { { unit, units of others }, ... } cheapest first. Returns nil (no
-- find) or { units, cost, unit (average), first, steps, next (the first price above the limit),
-- value, little, days, limit, profit (nil without a value) }.
function M.Plan(group, id, ladder)
	if not (ladder and ladder[1]) then return nil end
	if group.virtual then return G.Own.Plan(group, id, ladder) end -- the watchlist, "Everything else"
	local value, little, days = M.Value(id)
	local limit = M.Limit(group, id, value)
	if not limit then return nil end
	if (group.minVolume or 0) > 0 and (M.Volume(id) or Listed(ladder)) < group.minVolume then return nil end
	return M.Take(ladder, limit, group.units and group.units - (M.bought[id] or 0) or math.huge, value, little, days)
end

-- The cheapest units of a ladder up to a limit, at most want of them, as a plan (above); nil: none.
function M.Take(ladder, limit, want, value, little, days)
	local units, cost, steps, after = 0, 0, {}, nil
	for _, e in ipairs(ladder) do
		local unit, n = e[1], e[2]
		if unit > limit then after = unit break end
		local take = min(n, want - units)
		if take > 0 then
			units, cost = units + take, cost + take * unit
			steps[#steps + 1] = { unit, take }
		end
	end
	if units < 1 then return nil end
	return { units = units, cost = cost, unit = floor(cost / units + 0.5), first = steps[1][1], steps = steps,
		next = after, value = value, little = little, days = days, limit = limit,
		profit = value and floor(value * units * (ns.AH_CUT or 0.95)) - cost or nil }
end

-- What one click buys of a find: its cheapest units, no more than the money, this session's
-- spending limit, the max price per purchase and the free bag slots allow. Returns units, cost and
-- what stopped it at none.
function M.Affordable(c)
	local money = GetMoney and GetMoney() or math.huge
	if type(money) ~= "number" then money = math.huge end
	local budget = ns.Budget and ns.Budget(money) or money
	local cap = ns.PriceCap and ns.PriceCap()
	local most = math.huge
	local keep = db and db.keepSlots or 0
	local free = keep > 0 and ns.FreeSlots and ns.FreeSlots()
	if free then
		local stack = select(8, GetItemInfo(c.id)) or 1
		most = max(free - keep, 0) * max(stack, 1)
	end
	local n, cost = 0, 0
	for _, e in ipairs(c.steps or {}) do
		local unit, take = e[1], min(e[2], most - n)
		take = min(take, floor((budget - cost) / unit))
		if cap then take = min(take, floor((cap - cost) / unit)) end
		if take <= 0 then break end
		n, cost = n + take, cost + take * unit
	end
	local why
	if n == 0 then
		why = most <= 0 and L["Bags almost full"] or cap and c.first > cap and L["Above your max price"] or L["Not enough gold."]
	end
	return n, cost, why
end

---------------------------------------------------------------------------
-- A find as a row
---------------------------------------------------------------------------

local function Fill(c, plan)
	c.units, c.qty, c.below = plan.units, plan.units, plan.units
	c.cost, c.unit, c.first, c.steps, c.next = plan.cost, plan.unit, plan.first, plan.steps, plan.next
	c.value, c.price, c.little, c.days, c.limit = plan.value, plan.value, plan.little, plan.days, plan.limit
	c.profit = plan.profit
end
M.Fill = Fill

local function Names(c)
	local name, link, quality, _, _, _, _, _, _, icon = GetItemInfo(c.id)
	if name then c.name, c.link, c.quality, c.icon = name, link, quality, icon end
end

function M.Candidate(group, id, ladder)
	local plan = M.Plan(group, id, ladder)
	if not plan then return nil end
	local c = { mat = true, group = group, id = id, key = AH.MakeItemKey and AH.MakeItemKey(id) or { itemID = id },
		name = "item:" .. id, own = "mat:" .. id, commodity = true, ladder = ladder }
	Names(c)
	Fill(c, plan)
	return c
end

local function IsInTrade(group, id)
	local t = group.trade
	if not t then return false end
	local get = C_Item and C_Item.GetItemInfoInstant
	if not get then return false end
	local _, _, _, _, _, classID, sub = get(id)
	return classID == t.classID and (not t.subClassID or sub == t.subClassID)
end

M.IsInTrade = IsInTrade

-- The finds of one group from what the run read (run.ladders), the best first.
function M.Candidates(group, run)
	if group.virtual == "rest" then return G.Own.Rest(group, run) end
	local out, taken = {}, {}
	local function Add(id)
		G.Step()
		if taken[id] then return end
		taken[id] = true
		local c = M.Candidate(group, id, run.ladders[id])
		if c then out[#out + 1] = c end
	end
	for _, id in ipairs(group.ids or {}) do Add(id) end
	for _, id in ipairs(run.matq and run.matq.all or {}) do
		if IsInTrade(group, id) then Add(id) end
	end
	tsort(out, function(x, y)
		local a, b = x.profit or 0, y.profit or 0
		if a ~= b then return a > b end
		return x.name < y.name
	end)
	return out, taken
end

---------------------------------------------------------------------------
-- The run: after the gear part, one item search per material (Groups.lua's run and query queue)
---------------------------------------------------------------------------

-- The item's data and its key's: asking for them loads them (the first run of a session).
local function Known(id, key)
	local info = GetItemInfo(id)
	local keyInfo = not AH.GetItemKeyInfo or AH.GetItemKeyInfo(key)
	return info and keyInfo and true or false
end

-- The item IDs a run has to read: every group's own list, then what the browse results hold of the
-- groups' categories and may be cheap enough (at most MAX_OPEN).
function M.Prepare(run)
	local q = { at = 0, all = {} }
	local taken = {}
	local function Add(id)
		if taken[id] then return false end
		taken[id] = true
		q.all[#q.all + 1] = id
		if not Known(id, AH.MakeItemKey and AH.MakeItemKey(id) or { itemID = id }) and C_Item
			and C_Item.RequestLoadItemDataByID then
			C_Item.RequestLoadItemDataByID(id)
		end
		return true
	end
	local mats = {}
	for _, group in ipairs(run.groups) do
		if G.IsMat(group) then
			mats[#mats + 1] = group
			for _, id in ipairs(group.ids or {}) do Add(id) end
		end
	end
	local open = {}
	for _, b in ipairs(run.rows) do
		local id = b.itemKey.itemID
		for _, group in ipairs(mats) do
			G.Step()
			if not taken[id] and IsInTrade(group, id) then
				local limit = M.Limit(group, id, (M.Value(id)))
				local volume = M.Volume(id) or b.totalQuantity or 0
				if limit and (b.minPrice or 0) > 0 and b.minPrice <= limit and volume >= (group.minVolume or 0) then
					open[#open + 1] = { id = id, rank = b.minPrice / limit }
					break
				end
			end
		end
	end
	tsort(open, function(x, y)
		if x.rank ~= y.rank then return x.rank < y.rank end
		return x.id < y.id
	end)
	for i, o in ipairs(open) do
		if i <= M.MAX_OPEN then Add(o.id) else run.left = (run.left or 0) + 1 end
	end
	run.matq, run.ladders = q, {}
	-- under way by item ID, their number, those to send again
	run.matIn, run.matN, run.matRetry = {}, 0, {}
end

-- The listings of an item as the game holds them: { { unit, units of others }, ... } cheapest first.
function M.ReadLadder(id, key)
	local units = {}
	local function Put(unit, n)
		if unit and unit > 0 and n > 0 then units[unit] = (units[unit] or 0) + n end
	end
	local nc = AH.GetNumCommoditySearchResults and AH.GetNumCommoditySearchResults(id) or 0
	if nc > 0 then
		for i = 1, nc do
			local info = AH.GetCommoditySearchResultInfo(id, i)
			if info and info.unitPrice and info.quantity then
				local own = ns.OwnUnits(info)
				Put(info.unitPrice, info.quantity - own)
			end
		end
	else
		local mine = ns.OwnInResults and ns.OwnInResults(key) or {}
		for i = 1, (AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(key) or 0) do
			local info = AH.GetItemSearchResultInfo(key, i)
			if info and info.buyoutAmount and info.buyoutAmount > 0 then
				local unit, n, per = ns.ItemResultUnit(info.itemLink or id, info.buyoutAmount, info.quantity)
				Put(floor(unit), n - (mine[i] or (info.containsOwnerItem and info.quantity) or 0) * (per or 1))
			end
		end
	end
	local out = {}
	for unit, n in pairs(units) do out[#out + 1] = { unit, n } end
	tsort(out, function(x, y) return x[1] < y[1] end)
	return out
end

local function Store(key, ladder)
	G.items[G.kit.KeyID(key)] = { at = GetTime(), ladder = ladder }
end

-- One search per material, up to PIPE commodities at once (one after the other took 60 to 90 s for
-- 14 items): the Buy side's queue is freed as soon as a search went out, so the next one follows as
-- the throttle allows. A record per search under way in run.matIn[itemID].
local POLL, EMPTY_AFTER, GAP = 0.5, 1, 0.1

local function Later(s, fn)
	if C_Timer and type(C_Timer.After) == "function" then C_Timer.After(s, fn) end
end

local function UnderWay(run, r) return G.run == run and run.matIn[r.id] == r end

local function Free(run, r)
	run.matIn[r.id] = nil
	run.matN = run.matN - 1
	if r.alone then run.matAlone = false end
	if run.matSending == r then
		run.matSending = nil
		ns.BuyAnswered()
	end
	run.sent = run.matN > 0
end

local function Take(run, r)
	G.Progress.Answered(run)
	Free(run, r)
	local ladder = M.ReadLadder(r.id, r.key)
	run.ladders[r.id] = ladder
	Store(r.key, ladder)
	M.Next(run)
end

-- Has the client the answer? Also an empty one, which may come without an event.
local function Arrived(r)
	local c = AH.GetNumCommoditySearchResults and AH.GetNumCommoditySearchResults(r.id)
	local i = AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(r.key)
	if (type(c) == "number" and c > 0) or (type(i) == "number" and i > 0) then return true end
	if AH.HasFullCommoditySearchResults and AH.HasFullCommoditySearchResults(r.id) == true then return true end
	return AH.HasSearchResults ~= nil and AH.HasSearchResults(r.key) == true
end

local function Again(run, r)
	r.gen = r.gen + 1 -- the wait of the last send is off
	run.matRetry[#run.matRetry + 1] = r
	M.Next(run)
end

local function Send(run, r)
	run.matSending = r
	local gen = r.gen
	local function go()
		if not (UnderWay(run, r) and r.gen == gen) then return ns.BuyAnswered() end
		if run.matSending == r then run.matSending = nil end
		local at = GetTime()
		run.sent = true
		AH.SendSearchQuery(r.key, ns.SORTS, true)
		ns.BuyAnswered() -- the queue is free for the next one
		run.matOrder = (run.matOrder or 0) + 1
		r.out, r.order = true, run.matOrder
		local function Poll()
			if not (UnderWay(run, r) and r.gen == gen) then return end
			local waited = GetTime() - at
			if waited >= EMPTY_AFTER and Arrived(r) then return Take(run, r) end
			if waited < (r.retried and M.RETRY_WAIT or M.ITEM_WAIT) - 0.01 then return Later(POLL, Poll) end
			if not r.retried then
				r.retried = true
				return Again(run, r)
			end
			run.skipped = (run.skipped or 0) + 1
			G.Progress.Answered(run)
			Free(run, r)
			M.Next(run)
		end
		Later(POLL, Poll)
		Later(GAP, function() if G.run == run then M.Next(run) end end)
	end
	if not G.kit.Outside(ns.BuyAsk, go) then return G.kit.Stop(run, L["The auction house must be open."]) end
	-- another search took the queue's one place before ours went out
	local function Watch()
		if not (UnderWay(run, r) and r.gen == gen and run.matSending == r) then return end
		if ns.BuyWaiting and not ns.BuyWaiting(go) then
			if ns.BuyIdle() and (r.lost or 0) < 3 then
				r.lost, run.matSending = (r.lost or 0) + 1, nil
				return Again(run, r)
			end
			return G.kit.Stop(run, L["Search stopped by another search."])
		end
		Later(2, Watch)
	end
	Later(2, Watch)
end

-- Waits a moment for the item's data, then searches.
function M.Open(run, r, waited)
	if not UnderWay(run, r) then return end
	if not Known(r.id, r.key) and waited < M.INFO_TRIES and C_Timer and type(C_Timer.After) == "function" then
		if waited == 0 and C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(r.id) end
		return C_Timer.After(0.2, function() M.Open(run, r, waited + 1) end)
	end
	run.asked = run.asked + 1
	G.Progress.Stage(run, "materials")
	G.Progress.Show(run, G.kit.Running)
	return Send(run, r)
end

local function Commodity(key)
	local info = AH.GetItemKeyInfo and AH.GetItemKeyInfo(key)
	return not (info and info.isCommodity == false)
end

-- Sends what may go out next: a search to repeat, else the next material (from a young earlier
-- answer without one); with none left or under way the run is priced.
function M.Next(run)
	if G.run ~= run or run.matDone or run.matSending then return end
	local again = tremove(run.matRetry, 1)
	while again and not UnderWay(run, again) do again = tremove(run.matRetry, 1) end
	if again then return Send(run, again) end
	local q = run.matq
	while run.matN < M.PIPE and not run.matAlone do
		G.Step()
		local id = q.all[q.at + 1]
		if not id then break end
		local key = AH.MakeItemKey and AH.MakeItemKey(id) or { itemID = id }
		local hit = G.items[G.kit.KeyID(key)]
		if hit and hit.ladder and GetTime() - hit.at < (run.keep or 300) then
			q.at = q.at + 1
			run.ladders[id] = hit.ladder
			run.reused = run.reused + 1
		else
			-- what does not stack goes alone
			local alone = not Commodity(key)
			if alone and run.matN > 0 then return end
			q.at = q.at + 1
			local r = { id = id, key = key, gen = 0, alone = alone }
			run.matIn[id], run.matN, run.matAlone, run.matSending = r, run.matN + 1, alone, r
			return M.Open(run, r, 0)
		end
	end
	if run.matN == 0 and not q.all[q.at + 1] then
		run.matDone = true
		return G.kit.Done(run)
	end
end

-- The throttle dropped a message, maybe one of ours: the last one sent goes again.
function M.Dropped(run)
	local last
	for _, r in pairs(run.matIn) do
		if r.out and (not last or r.order > last.order) then last = r end
	end
	if not last or (last.drops or 0) >= 3 then return end
	last.drops = (last.drops or 0) + 1
	last.out = nil
	Again(run, last)
end

-- A search answer (commodity: the item ID; else the item key). true when it was ours.
function M.OnResults(run, arg)
	local id = type(arg) == "table" and arg.itemID or arg
	local r = run.matIn and run.matIn[id]
	if not (r and r.out) then return false end
	Take(run, r)
	return true
end

---------------------------------------------------------------------------
-- Buying
---------------------------------------------------------------------------

local function Reading() return G.kit.Reading() end

local function Quoting()
	local b = ns.shop and ns.shop.buying
	return b == "quoting" or b == "quote" or b == "confirming"
end

-- The auctions of the picked row were read: its units, price and profit as they are now.
function M.Check(c)
	local S = ns.shop
	if not (c and S and S.sel == c and G.pick == c) or Reading() then return end
	local ladder = {}
	for _, a in ipairs(S.listings or {}) do
		local n = a.qty - min(a.own or 0, a.qty)
		if n > 0 then ladder[#ladder + 1] = { a.unit, n } end
	end
	tsort(ladder, function(x, y) return x[1] < y[1] end)
	Store(c.key, ladder)
	local plan = M.Plan(c.group, c.id, ladder)
	if not plan then return G.Drop(c) end
	Fill(c, plan)
	Names(c)
	if not Quoting() then
		local n = M.Affordable(c)
		S.qty = max(n, 1)
	end
end

function M.ButtonState(c)
	local S = ns.shop
	if not Quoting() then
		local n, _, why = M.Affordable(c)
		if n == 0 then return why, false end
		S.qty = n
		-- what does not stack: one auction a click, never one above the limit
		if c.commodity == false and S.pick and S.pick.unit > c.limit then return L["None for sale"], false end
	end
	return S.ButtonState()
end

-- Every purchase through a material row counts against the group's maximum.
function ns.GroupBought(r, qty)
	if not (r and r.mat) then return end
	M.bought[r.id] = (M.bought[r.id] or 0) + qty
	if r.group and r.group.virtual == "watch" and ns.WishBought then ns.WishBought(r.id, qty, "wish") end
end

-- The game's quote for a material row: refused when it is above the limit (on average or for the
-- next unit) or above what the listings read said (they are gone: the dearer ones may be above it).
function ns.QuoteRefused(r, qty, unit, total, estimate)
	if not (r and r.mat and r.limit) then return false end
	if G.page and not G.page.root:IsShown() then return false end
	return (total or 0) > r.limit * qty or (unit or 0) > r.limit or (estimate ~= nil and (total or 0) > estimate)
end

---------------------------------------------------------------------------
-- Texts
---------------------------------------------------------------------------

function M.TradeName(trade)
	if not trade then return L["None"] end
	local get = C_Item and (trade.subClassID and C_Item.GetItemSubClassInfo or C_Item.GetItemClassInfo)
	local name = get and get(trade.classID, trade.subClassID)
	return type(name) == "string" and name ~= "" and name or ("%d:%s"):format(trade.classID, tostring(trade.subClassID or "*"))
end

local function What(group)
	local parts = {}
	local n = #(group.ids or {})
	if n > 0 then parts[#parts + 1] = L["%d items"]:format(n) end
	if group.trade then parts[#parts + 1] = M.TradeName(group.trade) end
	return table.concat(parts, " + ")
end

local function LimitText(group)
	local parts = {}
	local pct = M.Pct(group)
	if pct then parts[#parts + 1] = L["−%d%% under value"]:format(pct) end
	if group.cap then parts[#parts + 1] = L["at most %s each"]:format(Money(group.cap)) end
	return table.concat(parts, " · ")
end

-- The rules of a group in one line.
function M.Rules(group)
	if group.virtual then return G.Own.Text(group) end
	local text = LimitText(group)
	if group.units then text = text .. " · " .. L["max. %d per item"]:format(group.units) end
	if (group.minVolume or 0) > 0 then text = text .. " · " .. L["min. %d listed"]:format(group.minVolume) end
	return text
end

function M.Describe(group)
	if group.virtual then return group.name end
	return L["Materials"] .. ": " .. What(group)
end

-- The short text of the group list, at the right of the name.
function M.ListText(group)
	local pct = M.Pct(group)
	return What(group) .. " " .. (pct and ("−%d%%"):format(pct) or ("≤ " .. Money(group.cap)))
end

local function Steps(c)
	local parts = {}
	for i, e in ipairs(c.steps) do
		if i > 6 then parts[#parts + 1] = "…" break end
		parts[#parts + 1] = ("%d × %s"):format(e[2], Money(e[1]))
	end
	local text = L["Cheapest first: %s"]:format(table.concat(parts, " · "))
	if c.next then text = text .. " · " .. L["next %s is above the limit"]:format(Money(c.next)) end
	return text
end

local function ValueText(c)
	if c.group and c.group.virtual == "rest" then return L["usual lowest price of %d days"]:format(c.days or 0) end
	if not c.value then return L["no price history: only the fixed price counts"] end
	if c.little then return L["value = usual price, little data (%d days)"]:format(c.days) end
	return L["value = median of daily lows, %d days"]:format(c.days)
end

-- The two lines under the table for a find.
function M.Detail(c)
	if c.group and c.group.virtual then
		local one = c.group.virtual == "watch" and L["%s · your limit %s per unit"]:format(c.name, Money(c.limit))
			or L["%s · usual lowest price %s (%d days)"]:format(c.name, Money(c.value), c.days or 0)
		return one, c.next and L["next auction %s"]:format(Money(c.next)) or L["no other auction"]
	end
	return L["%s · %d units at or below %s"]:format(c.name, c.units, Money(c.limit)) .. " · " .. ValueText(c), Steps(c)
end

function M.Tip(c)
	if c.group and c.group.virtual then return M.OwnTip(c) end
	---@type (string|string[])[]
	local lines = { G.Coloured(c.name, c.quality) }
	local function Pair(label, value) lines[#lines + 1] = { label, value } end
	Pair(L["Units"], tostring(c.units))
	Pair(L["Price / unit"], Money(c.unit))
	Pair(L["Limit"], Money(c.limit))
	if c.value then
		Pair(L["Value / unit"], Money(c.value))
		Pair(L["Profit after 5% cut"], ns.Gain(c.profit))
	end
	lines[#lines + 1] = ValueText(c)
	lines[#lines + 1] = Steps(c)
	if G.Learn then G.Learn.Lines(c, Pair) end
	lines[#lines + 1] = L["Click: open its auctions; the button buys them, the cheapest first."]
	return lines
end

-- A watched item or one of "Everything else": the game's own tooltip, then only what decides.
function M.OwnTip(c)
	---@type table
	local lines = { G.Coloured(c.name, c.quality), link = c.link or ("item:" .. c.id) }
	local function Pair(label, value) lines[#lines + 1] = { label, value } end
	local watch = c.group.virtual == "watch"
	Pair(c.units > 1 and L["Price now, %d units"]:format(c.units) or L["Price now"], Money(c.unit))
	if watch then
		Pair(L["Your limit"], Money(c.limit))
	else
		Pair(L["Usual lowest price, %d days"]:format(c.days or 0), Money(c.value))
	end
	Pair(L["Next auction"], c.next and Money(c.next) or L["None"])
	if not watch then
		Pair(L["Profit after 5% cut"], ns.Gain(c.profit))
		local why = G.Learn and select(2, G.Learn.Hours(c))
		local own = why and why.item
		Pair(L["Yours of this item"], own and L["%d sold in %d h"]:format(own.sold, max(floor(own.hours + 0.5), 1)) or L["never listed"])
	end
	lines[#lines + 1] = L["Click: open its auctions; the button buys them, the cheapest first."]
	return lines
end

-- The row's name: with a grey mark while there is little price history.
function M.RowName(c)
	Names(c)
	local name = G.Coloured(c.name, c.quality)
	if c.little then name = name .. " |cff9d9180(" .. L["little data"] .. ")|r" end
	return name
end

---------------------------------------------------------------------------
-- The editor
---------------------------------------------------------------------------

local editor

-- Trade categories to pick from: none, all trade goods, its kinds, gems and reagents.
local function Trades()
	local list = { false, { classID = M.TRADE } }
	for sub = 0, 20 do
		local get = C_Item and C_Item.GetItemSubClassInfo
		local name = get and get(M.TRADE, sub)
		if type(name) == "string" and name ~= "" then list[#list + 1] = { classID = M.TRADE, subClassID = sub } end
	end
	list[#list + 1] = { classID = 3 }
	list[#list + 1] = { classID = 5 }
	return list
end

-- An item from what was typed or shift-clicked: a link, an ID or a name the game knows.
function M.ItemFrom(text)
	text = (text or ""):gsub("||", "|"):gsub("^%s+", ""):gsub("%s+$", "")
	if text == "" then return nil end
	local id = tonumber(text:match("item:(%d+)")) or tonumber(text:match("^%d+$"))
	if id then return id end
	local _, link = GetItemInfo(text)
	id = link and tonumber(link:match("item:(%d+)"))
	if id then return id end
	local lower = text:lower()
	for _, it in ipairs(ns.ItemMatches and ns.ItemMatches(text) or {}) do
		if (it.name or ""):lower() == lower then
			return tonumber(it.id) or tonumber((it.link or ""):match("item:(%d+)"))
		end
	end
end

local function PaintItems()
	local rows = {}
	for i, id in ipairs(editor.ids) do
		local name, link, quality, _, _, _, _, _, _, icon = GetItemInfo(id)
		local value = M.Value(id)
		rows[i] = { cells = { name and G.Coloured(name, quality) or ("item:" .. id), value and Money(value) or "–", "" },
			icon = icon, link = link, itemID = id,
			button = { text = "×", onClick = function() tremove(editor.ids, i) PaintItems() end,
				tip = { L["Remove"] } } }
	end
	editor.items:SetRows(rows)
	editor.items:SetEmpty(L["No items yet: add one below or pick a category."])
end

function M.AddItem(text)
	local id = M.ItemFrom(text)
	if not id then
		editor.note:SetText(L["Unknown item: shift-click it, or type its ID."])
		return false
	end
	for _, have in ipairs(editor.ids) do if have == id then return true end end
	if #editor.ids >= G.MAX_IDS then
		editor.note:SetText(L["At most %d items in a group."]:format(G.MAX_IDS))
		return false
	end
	editor.ids[#editor.ids + 1] = id
	if not GetItemInfo(id) and C_Item and C_Item.RequestLoadItemDataByID then
		C_Item.RequestLoadItemDataByID(id)
		if C_Timer and C_Timer.After then C_Timer.After(0.5, function() if editor:IsShown() then PaintItems() end end) end
	end
	editor.note:SetText("")
	editor.add:SetText("")
	PaintItems()
	return true
end

-- The editor's fields as a group's values.
local function Values()
	local function Num(box)
		local n = tonumber(box:GetText())
		return n and n > 0 and floor(n) or nil
	end
	local ids = {}
	for i, id in ipairs(editor.ids) do ids[i] = id end
	local pct = tonumber(editor.pct:GetText())
	local cap = ns.ParseMoney(editor.cap:GetText() or "")
	local group = editor.group
	return { kind = "mat", name = (editor.name:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", ""),
		ids = ids, trade = editor.trade, pct = pct and min(max(floor(pct), 0), 99) or nil,
		cap = cap and cap > 0 and cap or nil, units = Num(editor.units), minVolume = Num(editor.minvol),
		minProfit = group and group.minProfit or 0, folder = G.CleanName(editor.folder:GetText()) }
end

local function Field(w, y, label, box, x)
	local fs = w:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	fs:SetPoint("TOPLEFT", 18, y - 6 - w.dy)
	fs:SetWidth(128)
	fs:SetJustifyH("LEFT")
	ns.FitLine(fs, label)
	box:SetPoint("TOPLEFT", x or 150, y - w.dy)
end

local function Build()
	local w = ns.DialogWindow("VendorFloorMatFrame", 380, 500)
	w:SetPoint("CENTER", 0, 40)
	local Kit = ns.Kit
	w.switch = G.KindSwitch(w, true)
	w.name = Kit.Edit(w, 212)
	Field(w, -66, L["Name"], w.name)
	w.folder = Kit.Edit(w, 212)
	w.folder:SetMaxLetters(60)
	Field(w, -96, L["Folder"], w.folder)
	w.items = Kit.Table(w, {
		{ title = L["Item"] },
		{ title = L["Value"], width = 84, justify = "RIGHT" },
		{ title = "", width = 40 },
	}, 24)
	w.items:SetPoint("TOPLEFT", 18, -126 - w.dy)
	w.items:SetSize(344, 148)
	w.add = Kit.Edit(w, 270)
	w.add:SetPoint("TOPLEFT", 18, -280 - w.dy)
	Kit.Tip(w.add, L["Add an item"], { L["Shift-click an item, or type its name or ID, then Enter."] })
	ns.linkBoxes = ns.linkBoxes or {}
	ns.linkBoxes[w.add] = true
	if ns.SuggestBox then ns.SuggestBox(w.add, { noPreselect = true, onTake = function(it) M.AddItem(it.link or it.name) end }) end
	w.addBtn = ns.DialogButton(w, 68, 24)
	w.addBtn:SetPoint("TOPRIGHT", -18, -280 - w.dy)
	w.addBtn:SetText(L["Add"])
	w.addBtn:SetScript("OnClick", function() M.AddItem(w.add:GetText()) end)
	w.add:SetScript("OnEnterPressed", function(self) M.AddItem(self:GetText()) end)
	w.tradeBtn = ns.DialogButton(w, 212, 22)
	Field(w, -310, L["Category"], w.tradeBtn)
	local function PaintTrade() w.tradeBtn:SetText(M.TradeName(editor.trade)) end
	w.PaintTrade = PaintTrade
	w.tradeBtn:SetScript("OnClick", function(self)
		local list = Trades()
		if MenuUtil and MenuUtil.CreateContextMenu then
			MenuUtil.CreateContextMenu(self, function(_, root)
				for _, t in ipairs(list) do
					root:CreateButton(M.TradeName(t or nil), function()
						editor.trade = t or nil
						PaintTrade()
					end)
				end
			end)
			return
		end
		local at = 1
		for i, t in ipairs(list) do
			if editor.trade and t and t.classID == editor.trade.classID and t.subClassID == editor.trade.subClassID then at = i end
		end
		editor.trade = list[at % #list + 1] or nil
		PaintTrade()
	end)
	w.pct = Kit.Edit(w, 50, true)
	w.pct:SetMaxLetters(2)
	w.pct:SetTextInsets(4, 4, 0, 0)
	w.pct:SetJustifyH("CENTER")
	Field(w, -340, L["% under value"], w.pct)
	w.pctHint = Kit.Text(w, { color = ns.C.muted })
	w.pctHint:SetPoint("LEFT", w.pct, "RIGHT", 8, 0)
	w.pctHint:SetPoint("RIGHT", w, "RIGHT", -16, 0)
	w.cap = Kit.Edit(w, 212)
	Field(w, -370, L["Fixed max. / unit"], w.cap)
	Kit.Tip(w.cap, L["Fixed max. / unit"], { L["A price per unit, e.g. 4s 50c. With a percentage too, the lower one counts."] })
	w.units = Kit.Edit(w, 80, true)
	Field(w, -400, L["Max. units per item"], w.units)
	w.minvol = Kit.Edit(w, 80, true)
	Field(w, -430, L["Min. listed units"], w.minvol)
	w.note = Kit.Text(w, { color = ns.C.muted })
	w.note:SetPoint("BOTTOMLEFT", 18, 44)
	w.note:SetPoint("RIGHT", w, "RIGHT", -18, 0)
	w.cancel = ns.DialogButton(w, 100, 24)
	w.cancel:SetPoint("BOTTOMLEFT", 16, 14)
	w.cancel:SetText(rawget(_G, "CANCEL") or "Cancel")
	w.cancel:SetScript("OnClick", function() w:Hide() end)
	w.save = ns.DialogButton(w, 120, 24)
	w.save:SetPoint("BOTTOMRIGHT", -16, 14)
	w.save:SetText(L["Save group"])
	w.save:SetScript("OnClick", function() M.SaveEditor() end)
	w.export = ns.DialogButton(w, 100, 24)
	w.export:SetPoint("RIGHT", w.save, "LEFT", -8, 0)
	w.export:SetText(L["Export"])
	w.export:SetScript("OnClick", function()
		local v = Values()
		if not (ns.ShowCopy and (v.ids[1] or v.trade)) then return end
		if v.name == "" then v.name = M.Describe(v) end
		v.folder = v.folder ~= "" and v.folder or nil
		ns.ShowCopy(L["Export"] .. ": " .. v.name, G.Export(v), L["Ctrl+C copies the text. Others paste it under Buy > Groups > Import."])
	end)
	w:Hide()
	return w
end

function M.SaveEditor()
	local values = Values()
	if not (values.ids[1] or values.trade) then
		editor.note:SetText(L["Add an item or pick a category first."])
		return
	end
	G.Save(editor.group, values)
	local folder = G.sel and G.sel.folder
	if folder and db.groupFolded then db.groupFolded[folder] = nil end
	if ns.RefreshWindow then ns.RefreshWindow() end
	editor:Hide()
end

-- group nil: a new one. carry (from the Gear/Materials switch): name and folder typed so far.
function M.Edit(group, carry)
	editor = editor or Build()
	M.editor = editor
	editor.group = group
	local mat = G.IsMat(group) and group or nil
	editor.title:SetText(group and L["Edit group"] or L["New search group"])
	editor.name:SetText(carry and carry.name or group and group.name or "")
	editor.folder:SetText(carry and carry.folder or group and group.folder or not group and G.folderSel or "")
	editor.ids = {}
	for i, id in ipairs(mat and mat.ids or {}) do editor.ids[i] = id end
	editor.trade = mat and mat.trade or nil
	editor.pct:SetText(mat and mat.pct and tostring(mat.pct) or "")
	editor.cap:SetText(mat and mat.cap and ns.PlainMoney(mat.cap) or "")
	editor.units:SetText(mat and mat.units and tostring(mat.units) or "")
	editor.minvol:SetText(mat and (mat.minVolume or 0) > 0 and tostring(mat.minVolume) or "")
	ns.FitLine(editor.pctHint, L["empty: %d %%, or only the fixed price"]:format(M.DEFAULT_PCT))
	editor.add:SetText("")
	editor.note:SetText("")
	editor.PaintTrade()
	PaintItems()
	editor:Show()
end
