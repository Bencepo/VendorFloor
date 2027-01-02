-- VendorFloor: the Sell side's statistics page (#119, Ben's approved sketch): a period pill, the
-- balance per way of trading (Snipe, Groups, Crafting; Ben, Dec 28), profit per day as bars and the
-- best items, from VendorFloor's own ledger (Trade.lua: db.days, db.total, db.fliptotal,
-- db.crafttotal; Targets.lua: db.groupBook.log).
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value)
	db = value
	-- the first day the group and crafting books were read: the tooltips say what only counts from it
	if type(db) == "table" then db.balanceSince = db.balanceSince or date("%Y-%m-%d") end
end)
local L = ns.L

local DAY = 86400
local PERIODS = { today = 1, week = 7, month = 30 } -- days; "all" takes every day kept
local Stats = {}
ns.Stats = Stats

---------------------------------------------------------------------------
-- Numbers
---------------------------------------------------------------------------

local function Key(t) return date("%Y-%m-%d", t) end

-- What came through your groups per day, read from the group book: { [day] = { spent, sold, cost,
-- buys, sales, it = { [itemID] = { net, n } } } }. Market Flips (group "rest") is left out: the
-- Market Flips fields of db.days already hold it.
local booked = {}
local function GroupDays()
	local log = db and type(db.groupBook) == "table" and type(db.groupBook.log) == "table" and db.groupBook.log or nil
	if not log then return {} end
	local n = #log
	if booked.log == log and booked.n == n and booked.last == log[n] then return booked.days end
	local days = {}
	for i = 1, n do
		local kind, t, group, id, units, cost, value = tostring(log[i]):match("^(%a+);(%d+);([^;]*);(%d+);(%d+);(%d+);(%d+)")
		if kind and group ~= "rest" then
			local key = date("%Y-%m-%d", tonumber(t))
			local d = days[key]
			if not d then
				d = { spent = 0, sold = 0, cost = 0, buys = 0, sales = 0, out = 0, lost = 0, dep = 0, it = {} }
				days[key] = d
			end
			cost, value, id = tonumber(cost) or 0, tonumber(value) or 0, tonumber(id) or 0
			if kind == "buy" then
				d.spent, d.buys = d.spent + cost, d.buys + 1
			elseif kind == "sold" and (tonumber(units) or 0) > 0 then
				d.sold, d.cost, d.sales = d.sold + value, d.cost + cost, d.sales + 1
				local e = d.it[id] or { net = 0, n = 0 }
				d.it[id] = e
				e.net, e.n = e.net + value - cost, e.n + 1
			elseif kind == "fee" then
				d.dep = d.dep + cost
				local e = d.it[id] or { net = 0, n = 0 }
				d.it[id] = e
				e.net = e.net - cost
			elseif kind == "out" then
				-- given to a merchant or disenchanted: what it cost counts, else a group looks better than it is
				d.sold, d.cost = d.sold + value, d.cost + cost
				d.out, d.lost = d.out + (tonumber(units) or 0), d.lost + cost - value
				local e = d.it[id] or { net = 0, n = 0 }
				d.it[id] = e
				e.net = e.net + value - cost
			end
		end
	end
	booked.log, booked.n, booked.last, booked.days = log, n, log[n], days
	return days
end

-- Net of one day: vendor finds sold minus their cost and lost deposits, Market Flips sold (after the 5% cut) minus
-- their cost and lost deposits, crafted goods minus their materials, and g (GroupDays) of that day.
local function DayNet(d, g)
	local net = g and g.sold - g.cost - g.dep or 0
	if not d then return net end
	return net + (d.sold or 0) - (d.soldCost or 0) - (d.deposits or 0) + (d.fSold or 0) - (d.fCost or 0) - (d.fDep or 0)
		+ (d.cSold or 0) - (d.cCost or 0)
end
Stats.DayNet = DayNet

local function Row() return { spent = 0, sold = 0, cost = 0, dep = 0, buys = 0, sales = 0, out = 0, lost = 0 } end

local function Into(row, spent, sold, cost, buys, sales, dep)
	row.spent, row.sold, row.cost = row.spent + (spent or 0), row.sold + (sold or 0), row.cost + (cost or 0)
	row.buys, row.sales, row.dep = row.buys + (buys or 0), row.sales + (sales or 0), row.dep + (dep or 0)
end

-- Sums the days of a list of keys into one table. snipe, groups, craft, de: the rows of the balance, each
-- sale in exactly one of them (Market Flips are the group Market Flips).
local function Sum(keys)
	local s = { net = 0, sold = 0, sales = 0, bought = 0, fBuys = 0, vBuys = 0, fProfit = 0, fCost = 0, items = {},
		snipe = Row(), groups = Row(), craft = Row(), de = Row() }
	local days, groups = db and db.days or {}, GroupDays()
	local function Item(id, net, n, flip)
		local t = s.items[id]
		if not t then
			t = { id = id, net = 0, n = 0 }
			s.items[id] = t
		end
		t.net, t.n = t.net + net, t.n + n
		if flip then t.f = true end
	end
	for _, k in ipairs(keys) do
		local d, g = days[k], groups[k]
		s.net = s.net + DayNet(d, g)
		if d then
			s.sold = s.sold + (d.sold or 0) + (d.fSold or 0) + (d.cSold or 0)
			s.sales = s.sales + (d.sales or 0) + (d.fSales or 0) + (d.cSales or 0)
			s.bought = s.bought + (d.spent or 0) + (d.fSpent or 0) + (d.deSpent or 0) + (d.cSpent or 0)
			s.vBuys, s.fBuys = s.vBuys + (d.buys or 0), s.fBuys + (d.fBuys or 0)
			s.fProfit = s.fProfit + (d.fSold or 0) - (d.fCost or 0) - (d.fDep or 0)
			s.fCost = s.fCost + (d.fCost or 0)
			Into(s.snipe, d.spent, d.sold, d.soldCost, d.buys, d.sales, d.deposits)
			-- to disenchant: no sales (nobody can tell which dust came from where), only the estimate
			Into(s.de, d.deSpent, nil, nil, d.deBuys)
			s.de.value = (s.de.value or 0) + (d.deValue or 0)
			Into(s.groups, d.fSpent, d.fSold, d.fCost, d.fBuys, d.fSales, d.fDep)
			Into(s.craft, d.cSpent, d.cSold, d.cCost, d.cBuys, d.cSales)
			for id, e in pairs(d.it or {}) do Item(id, e.net or 0, e.n or 0, e.f) end
		end
		if g then
			s.sold, s.sales, s.bought = s.sold + g.sold, s.sales + g.sales, s.bought + g.spent
			Into(s.groups, g.spent, g.sold, g.cost, g.buys, g.sales, g.dep)
			s.groups.out, s.groups.lost = s.groups.out + g.out, s.groups.lost + g.lost
			for id, e in pairs(g.it) do Item(id, e.net, e.n) end
		end
	end
	return s
end

-- Every day with something booked, oldest first.
local function AllKeys()
	local seen, keys = {}, {}
	for k in pairs(db and db.days or {}) do seen[k] = true end
	for k in pairs(GroupDays()) do seen[k] = true end
	for k in pairs(seen) do keys[#keys + 1] = k end
	table.sort(keys)
	return keys
end

-- The day keys of the period, ending today (offset periods back), oldest first.
local function Keys(period, now, back)
	local n = PERIODS[period]
	if not n then return AllKeys() end
	local keys = {}
	local last = now - (back or 0) * n * DAY
	for i = n - 1, 0, -1 do keys[#keys + 1] = Key(last - i * DAY) end
	return keys
end

local function ByNet(a, b)
	if a.net ~= b.net then return a.net > b.net end
	return a.id < b.id
end

-- What one row shows: nil (the page's "–") where nothing was bought or nothing was sold. Profit is
-- the sales minus what the pieces sold had cost, never minus the period's spending.
local function Finish(row)
	local sold = row.sales > 0 or row.sold > 0
	return { spent = row.spent > 0 and row.spent or nil, sold = sold and row.sold or nil,
		profit = (sold or row.dep > 0) and row.sold - row.cost - row.dep or nil,
		buys = row.buys, sales = row.sales, dep = row.dep, out = row.out > 0 and row.out or nil, lost = row.out > 0 and row.lost or nil, value = row.spent > 0 and row.value or nil }
end

-- What is bought and not sold yet, whatever the period: units and what they cost.
function Stats.Stock(now)
	now = now or time()
	local r = { snipe = { units = 0, cost = 0 }, de = { units = 0, cost = 0 }, groups = { units = 0, cost = 0 }, craft = { units = 0, cost = 0 } }
	local function Put(x, units, cost)
		x.units, x.cost = x.units + (units or 0), x.cost + (cost or 0)
	end
	for _, b in pairs(db and db.bought or {}) do Put(r.snipe, b.units, b.cost) end
	for _, n in pairs(db and db.deBasket or {}) do Put(r.de, n, 0) end
	for _, f in pairs(db and db.flipBought or {}) do Put(r.groups, f.units, f.cost) end
	local life = ns.Paid and ns.Paid.LIFE or 30 * DAY
	for _, lots in pairs(db and db.paid or {}) do
		for _, lot in ipairs(lots) do
			if lot[4] and lot[4] ~= "rest" and now - (lot[3] or 0) <= life then Put(r.groups, lot[1], lot[2]) end
		end
	end
	for _, lots in pairs(db and db.craftStock or {}) do
		for _, lot in ipairs(lots) do
			if now - (lot.t or 0) <= life then Put(r.craft, lot.units, lot.cost) end
		end
	end
	return r
end

-- Everything the page shows for a period: "today", "week", "month" or "all".
function Stats.Data(period, now)
	now = now or time()
	local cur = Sum(Keys(period, now))
	local r = { period = period, net = cur.net, sold = cur.sold, sales = cur.sales, bought = cur.bought,
		fBuys = cur.fBuys, vBuys = cur.vBuys, since = db and db.balanceSince }
	local days = PERIODS[period]
	r.partial = not days or (r.since ~= nil and Key(now - (days - 1) * DAY) < r.since)
	if period == "all" and db then
		-- all time: the totals, which go back further than the 120 days kept per day; the group book
		-- and the numbers of purchases and sales are what the kept days give
		local t, f, c, de = db.total or {}, db.fliptotal or {}, db.crafttotal or {}, db.detotal or {}
		local snipe, groups, craft = Row(), Row(), Row()
		Into(snipe, t.spent, t.sold, t.soldCost, cur.snipe.buys, cur.snipe.sales, t.deposits)
		Into(groups, f.spent, f.sold, f.soldCost, cur.groups.buys, cur.groups.sales, f.deposits)
		for _, g in pairs(GroupDays()) do
			Into(groups, g.spent, g.sold, g.cost, nil, nil, g.dep)
			groups.out, groups.lost = groups.out + g.out, groups.lost + g.lost
		end
		Into(craft, c.spent, c.sold, c.soldCost, cur.craft.buys, cur.craft.sales)
		cur.snipe, cur.groups, cur.craft = snipe, groups, craft
		-- older purchases have no estimate: the value only when the days kept hold all of them
		if (de.spent or 0) > cur.de.spent then cur.de.value = nil end
		cur.de.spent = max(de.spent or 0, cur.de.spent)
		r.net, r.sold, r.bought = 0, 0, 0
		for _, row in ipairs({ snipe, groups, craft }) do
			r.net = r.net + row.sold - row.cost - row.dep
			r.sold, r.bought = r.sold + row.sold, r.bought + row.spent
		end
		r.bought = r.bought + cur.de.spent
		r.vBuys, r.fBuys = t.buys or 0, f.buys or 0
		local cost = f.soldCost or 0
		r.margin = cost > 0 and ((f.sold or 0) - cost - (f.deposits or 0)) / cost * 100 or nil
	else
		local prev = Sum(Keys(period, now, 1))
		r.prev = prev.net
		r.margin = cur.fCost > 0 and cur.fProfit / cur.fCost * 100 or nil
	end
	r.rows = { snipe = Finish(cur.snipe), groups = Finish(cur.groups), craft = Finish(cur.craft), de = Finish(cur.de) }
	for _, row in pairs(r.rows) do
		if row.profit then r.earned = (r.earned or 0) + row.profit end
	end
	-- the bars: days for Today and Week (the last 7), weeks for Month, months for All
	local bars, booking = {}, GroupDays()
	if period == "today" or period == "week" then
		for i = 6, 0, -1 do
			local t = now - i * DAY
			bars[#bars + 1] = { label = date("%a", t), tip = date("%A, %Y-%m-%d", t), net = DayNet(db and db.days and db.days[Key(t)], booking[Key(t)]), now = i == 0 }
		end
	elseif period == "month" then
		for w = 4, 0, -1 do
			local keys = {}
			for i = 6, 0, -1 do keys[#keys + 1] = Key(now - (w * 7 + i) * DAY) end
			local first = now - (w * 7 + 6) * DAY
			bars[#bars + 1] = { label = date("%d %b", first), tip = L["Week from %s"]:format(date("%Y-%m-%d", first)), net = Sum(keys).net, now = w == 0 }
		end
	else
		local months, order = {}, {}
		for _, k in ipairs(AllKeys()) do
			local m = k:sub(1, 7)
			if not months[m] then
				months[m] = 0
				order[#order + 1] = m
			end
			months[m] = months[m] + DayNet(db.days and db.days[k], booking[k])
		end
		table.sort(order)
		local thisMonth = date("%Y-%m", now)
		for i = max(#order - 5, 1), #order do
			local m = order[i]
			local y, mo = m:match("(%d+)-(%d+)")
			local t = time({ year = tonumber(y) or 2026, month = tonumber(mo) or 1, day = 15, hour = 12 })
			bars[#bars + 1] = { label = date("%b", t), tip = date("%B %Y", t), net = months[m], now = m == thisMonth }
		end
	end
	r.bars = bars
	-- best items by net in the period
	local list = {}
	for _, t in pairs(cur.items) do
		if t.net > 0 then list[#list + 1] = t end
	end
	table.sort(list, ByNet)
	for i = #list, 6, -1 do list[i] = nil end
	r.best = list
	return r
end

---------------------------------------------------------------------------
-- What sells (Ben's approved sketch, Dec 28): your ended auctions by slot, suffix and kind of goods
---------------------------------------------------------------------------

local Sells = { CACHE = 20, LEAST = 6, Z = 1.28, view = {} } -- LEAST: different items before a group is judged
Stats.Sells = Sells
local SAME_SLOT = { INVTYPE_ROBE = "INVTYPE_CHEST", INVTYPE_WEAPONMAINHAND = "INVTYPE_WEAPON",
	INVTYPE_WEAPONOFFHAND = "INVTYPE_WEAPON", INVTYPE_RANGEDRIGHT = "INVTYPE_RANGED", INVTYPE_THROWN = "INVTYPE_RANGED" }

-- The items of your sales by name: { class, subclass, slot } (Sales.lua keeps them in db.itemFacts).
local function Facts()
	local by = {}
	for _, text in pairs(db and type(db.itemFacts) == "table" and db.itemFacts or {}) do
		local class, sub, loc, name = text:match("^(%d*);(%d*);([^;]*);[^;]*;[^;]*;[^;]*;[^;]*;(.*)$")
		if name then by[name] = { tonumber(class), tonumber(sub), loc } end
	end
	return by
end

-- Slot and suffix of a piece of gear, or the kind of goods. The suffix as the name spells it.
function Sells.Kind(name, facts)
	local G = ns.Groups
	local entry = G and G.kit and G.kit.SuffixEntry and G.kit.SuffixEntry(name)
	local base, suffix = name, nil
	if entry then
		base = name:sub(1, #name - #entry.name):gsub(" of the $", ""):gsub(" of $", "")
		suffix = name:sub(-#entry.name)
	end
	local f = facts[base] or facts[name]
	if not f then return nil, suffix, nil, suffix ~= nil end
	if f[1] == 2 or f[1] == 4 then
		local loc = SAME_SLOT[f[3]] or f[3]
		local text = _G[loc]
		return type(text) == "string" and text ~= "" and text or loc, suffix, nil, true
	end
	local sub, class = C_Item and C_Item.GetItemSubClassInfo, C_Item and C_Item.GetItemClassInfo
	local text
	if (f[1] == 7 or f[1] == 0) and f[2] and sub then text = sub(f[1], f[2]) end
	if not text and f[1] and class then text = class(f[1]) end
	return nil, nil, text or L["Other"], false
end

-- One group's items { [name] = { sold, weight } } -> share (or sales an hour), and whether it is really
-- above or below the average: the spread is taken over items, not auctions, because one item posted ten
-- times says little about its kind.
local function Judge(items, average)
	local S, N, m = 0, 0, 0
	for _, x in pairs(items) do S, N, m = S + x[1], N + x[2], m + 1 end
	if N <= 0 then return nil end
	local p, v = S / N, 0
	for _, x in pairs(items) do v = v + (x[1] - p * x[2]) ^ 2 end
	local r = { p = p, sold = S, all = N, items = m, mark = 0 }
	if average and m >= Sells.LEAST then
		local wide = Sells.Z * math.sqrt(v * m / (m - 1)) / N
		r.mark = p - wide > average and 1 or p + wide < average and -1 or 0
	end
	return r
end
Sells.Judge = Judge

-- mode "share": auctions sold of those that ended in the period; "hours": hours in the auction house a
-- sale, since the history began. Returns { slot, suffix, goods } = { list = rows, average, items }.
function Sells.Data(mode, period, now)
	now = now or time()
	local sum, facts = { slot = {}, suffix = {}, goods = {} }, Facts()
	local all = { gear = {}, goods = {} }
	local function Put(t, name, sold, weight)
		local x = t[name]
		if not x then
			x = { 0, 0 }
			t[name] = x
		end
		x[1], x[2] = x[1] + sold, x[2] + weight
	end
	local function Add(name, sold, weight)
		local slot, suffix, goods, gear = Sells.Kind(name, facts)
		if not (slot or suffix or goods) then return end
		Put(all[gear and "gear" or "goods"], name, sold, weight)
		for what, label in pairs({ slot = slot or false, suffix = suffix or false, goods = goods or false }) do
			if label then
				local t = sum[what]
				t[label] = t[label] or {}
				Put(t[label], name, sold, weight)
			end
		end
	end
	if mode == "hours" then
		for _, h in pairs(db and type(db.sellHist) == "table" and db.sellHist or {}) do
			if h.name and (h.air or 0) > 0 then Add(h.name, h.airSold or 0, h.air / 3600) end
		end
	else
		local since = PERIODS[period] and now - PERIODS[period] * DAY or 0
		for _, m in ipairs(ns.SoldMails and ns.SoldMails(since) or {}) do Add(m.name, m.n, m.n) end
		for _, m in ipairs(ns.ExpiredMails and ns.ExpiredMails(since) or {}) do Add(m.name, 0, m.n) end
	end
	local out = { mode = mode }
	for what, t in pairs(sum) do
		local avg = Judge(all[what == "goods" and "goods" or "gear"])
		local list = {}
		for label, items in pairs(t) do
			local r = Judge(items, avg and avg.p)
			if r then
				r.label, r.of = label, items
				list[#list + 1] = r
			end
		end
		out[what] = { list = list, average = avg and avg.p }
	end
	return out
end

-- The n groups with the most to tell, the best first.
function Sells.Top(list, n)
	local top = {}
	for i, r in ipairs(list) do top[i] = r end
	table.sort(top, function(a, b)
		if a.all ~= b.all then return a.all > b.all end
		return a.label < b.label
	end)
	for i = #top, n + 1, -1 do top[i] = nil end
	table.sort(top, function(a, b)
		if a.p ~= b.p then return a.p > b.p end
		return a.label < b.label
	end)
	return top
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------

-- amounts in coin colours (Ben, Dec 24); a profit or loss gets a small arrow, never a coloured number
-- Item names the client does not have yet: asked for once, the page redrawn once when they come.
local asked, waiting, redraw, events = {}, {}, false, nil

local function Arrived(_, _, id)
	if not (id and waiting[id]) then return end
	waiting[id] = nil
	if redraw then return end
	redraw = true
	C_Timer.After(0.2, function()
		redraw = false
		ns.RefreshStats(true)
	end)
end

local function ItemName(id)
	local name = (ns.GetItemInfo and ns.GetItemInfo(id)) or (db.items and db.items[id] and db.items[id].name)
	if name then return name end
	if not asked[id] and C_Item and C_Item.RequestLoadItemDataByID and C_Timer and C_Timer.After then
		asked[id], waiting[id] = true, true
		if not events then
			events = CreateFrame("Frame")
			pcall(events.RegisterEvent, events, "GET_ITEM_INFO_RECEIVED")
			pcall(events.RegisterEvent, events, "ITEM_DATA_LOAD_RESULT")
			events:SetScript("OnEvent", Arrived)
		end
		C_Item.RequestLoadItemDataByID(id)
	end
	return L["Loading…"]
end

local function Gold(copper) return ns.ShortMoney and ns.ShortMoney(copper) or tostring(floor(copper / 10000)) .. "g" end
local function Signed(copper)
	if not ns.MARK or copper == 0 then return Gold(copper) end
	return Gold(copper) .. " " .. (copper > 0 and ns.MARK.gain or ns.MARK.loss)
end

-- A centred title in Cinzel with a fading line on each side (#117 look).
function ns.FadeTitle(parent, text)
	local C = ns.C
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetHeight(18)
	local fs = holder:CreateFontString(nil, "OVERLAY")
	if UI and UI.TitleFont then UI:TitleFont(fs, "VendorFloor", 13, "GameFontNormal") else fs:SetFontObject("GameFontNormal") end
	fs:SetText(text)
	fs:SetTextColor(C.text[1], C.text[2], C.text[3])
	fs:SetPoint("CENTER")
	local function Line(side)
		local t = holder:CreateTexture(nil, "ARTWORK")
		t:SetHeight(1)
		t:SetColorTexture(1, 1, 1, 1)
		local a, b = 0, 0.9
		if side == "LEFT" then
			t:SetPoint("LEFT", holder, "LEFT", 14, 0)
			t:SetPoint("RIGHT", fs, "LEFT", -12, 0)
		else
			t:SetPoint("LEFT", fs, "RIGHT", 12, 0)
			t:SetPoint("RIGHT", holder, "RIGHT", -14, 0)
			a, b = b, a
		end
		if not (CreateColor and pcall(t.SetGradient, t, "HORIZONTAL", CreateColor(C.gold[1], C.gold[2], C.gold[3], a * 0.6), CreateColor(C.gold[1], C.gold[2], C.gold[3], b * 0.6))) then
			t:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
		end
	end
	Line("LEFT")
	Line("RIGHT")
	holder.text = fs
	return holder
end

local function Panel(parent)
	local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	ns.Flat(p, ns.C.panel, ns.C.line)
	return p
end

local RED = { 0.85, 0.36, 0.33 }
local GREEN, PLAIN = { 0.5, 0.77, 0.42 }, { 0.63, 0.54, 0.36 }

-- The three cards of "What sells": a bar per slot, suffix or kind of goods, the average as a line.
function Sells.Build(page)
	page.cards = {}
	for i, c in ipairs({ { "slot", L["Gear by slot"] }, { "suffix", L["Gear by suffix"] }, { "goods", L["Goods"] } }) do
		local card = Panel(page)
		card.what, card.rows = c[1], {}
		card.title = ns.FadeTitle(card, c[2])
		card.title:SetPoint("TOPLEFT", 0, -10)
		card.title:SetPoint("TOPRIGHT", 0, -10)
		card.empty = card:CreateFontString(nil, "OVERLAY", "GameFontDisable")
		card.empty:SetPoint("LEFT", 12, 0)
		card.empty:SetPoint("RIGHT", -12, 0)
		card.empty:SetText(L["Nothing ended in this period yet."])
		card:Hide()
		page.cards[i] = card
	end
end

local ROW = 23
local function CardRow(card, i)
	local r = card.rows[i]
	if r then return r end
	local C = ns.C
	r = CreateFrame("Frame", nil, card)
	r:SetHeight(ROW)
	r:SetPoint("TOPLEFT", 12, -36 - (i - 1) * ROW)
	r:SetPoint("RIGHT", card, "RIGHT", -12, 0)
	r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.name:SetPoint("LEFT", 0, 0)
	r.name:SetJustifyH("LEFT")
	r.name:SetWordWrap(false)
	r.value = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.value:SetPoint("RIGHT", 0, 0)
	r.value:SetJustifyH("RIGHT")
	r.track = r:CreateTexture(nil, "BACKGROUND")
	r.track:SetHeight(8)
	r.track:SetColorTexture(C.well[1], C.well[2], C.well[3], 1)
	r.fill = r:CreateTexture(nil, "ARTWORK")
	r.fill:SetHeight(8)
	r.fill:SetPoint("LEFT", r.track, "LEFT", 0, 0)
	r.line = r:CreateTexture(nil, "OVERLAY")
	r.line:SetSize(1, 14)
	r.line:SetColorTexture(C.text[1], C.text[2], C.text[3], 1)
	r:EnableMouse(true)
	r:SetScript("OnEnter", function(self) Sells.Tip(self) end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	card.rows[i] = r
	return r
end

local function Shown(mode, p)
	if mode ~= "hours" then return ("%d %%"):format(floor(p * 100 + 0.5)) end
	if p <= 0 then return "–" end
	return L["%s h"]:format(1 / p < 10 and ("%.1f"):format(1 / p) or tostring(floor(1 / p + 0.5)))
end

function Sells.Tip(row)
	local r, mode = row.data, row.mode
	if not r then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:AddLine(r.label)
	if mode == "hours" then
		GameTooltip:AddLine(L["%d sold in %d h"]:format(r.sold, floor(r.all + 0.5)), 1, 1, 1)
	else
		GameTooltip:AddLine(L["%d of %d auctions sold"]:format(r.sold, r.all), 1, 1, 1)
	end
	GameTooltip:AddLine(L["%d different items"]:format(r.items), 1, 1, 1)
	GameTooltip:AddLine(r.mark > 0 and L["Sells better than your average."] or r.mark < 0 and L["Sells worse than your average."]
		or r.items < Sells.LEAST and L["Too few items to judge."] or L["No clear difference to your average."], 1, 0.82, 0, true)
	-- its best and its worst item, with enough behind them
	local best, worst
	for name, x in pairs(r.of) do
		if x[2] >= 3 then
			local p = x[1] / x[2]
			if not best or p > best.p or p == best.p and name < best.name then best = { name = name, p = p } end
			if not worst or p < worst.p or p == worst.p and name < worst.name then worst = { name = name, p = p } end
		end
	end
	if best and worst and best.name ~= worst.name then
		GameTooltip:AddDoubleLine(L["Best: %s"]:format(best.name), Shown(mode, best.p), 0.7, 0.7, 0.7, 1, 1, 1)
		GameTooltip:AddDoubleLine(L["Worst: %s"]:format(worst.name), Shown(mode, worst.p), 0.7, 0.7, 0.7, 1, 1, 1)
	end
	GameTooltip:Show()
end

local function Dot(c, text)
	return ("|TInterface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\circle:8:8:0:0:64:64:0:64:0:64:%d:%d:%d|t %s"):format(
		floor(c[1] * 255), floor(c[2] * 255), floor(c[3] * 255), text)
end

function Sells.Legend()
	return Dot(GREEN, L["better"]) .. "   " .. Dot(PLAIN, L["average or too little data"]) .. "   " .. Dot(RED, L["worse"])
		.. "   |  " .. L["your average"]
end

function Sells.Draw(page)
	local w, h = page:GetWidth() or 0, page:GetHeight() or 0
	if w <= 0 or h <= 0 then return end
	local mode = db.sellsMode == "hours" and "hours" or "share"
	local key = mode .. ":" .. (mode == "share" and db.statsPeriod or "")
	local view = Sells.view
	if view.key ~= key or GetTime() - (view.at or 0) > Sells.CACHE then
		view.key, view.at, view.data = key, GetTime(), Sells.Data(mode, db.statsPeriod)
	end
	local cw = (w - 32 - 20) / 3
	local n = max(floor((h - 48 - 60 - 36 - 8) / ROW), 1)
	for i, card in ipairs(page.cards) do
		card:ClearAllPoints()
		card:SetPoint("TOPLEFT", page, "TOPLEFT", 16 + (i - 1) * (cw + 10), -48)
		card:SetPoint("BOTTOM", page, "BOTTOM", 0, 60)
		card:SetWidth(cw)
		local part = view.data[card.what]
		local top = Sells.Top(part.list, n)
		local most = part.average or 0
		for _, r in ipairs(top) do most = max(most, r.p) end
		local names = floor((cw - 24) * 0.38)
		local room = max(cw - 24 - names - 8 - 44, 10)
		for k, r in ipairs(top) do
			local row = CardRow(card, k)
			row.data, row.mode = r, mode
			row.name:SetWidth(names)
			ns.FitLine(row.name, r.label)
			row.value:SetText(Shown(mode, r.p))
			row.track:SetPoint("LEFT", names + 8, 0)
			row.track:SetWidth(room)
			local c = r.mark > 0 and GREEN or r.mark < 0 and RED or PLAIN
			row.fill:SetWidth(max(most > 0 and r.p / most * room or 0, 0.01))
			row.fill:SetShown(r.p > 0)
			row.fill:SetColorTexture(c[1], c[2], c[3], 1)
			row.line:ClearAllPoints()
			row.line:SetPoint("CENTER", row.track, "LEFT", most > 0 and (part.average or 0) / most * room or 0, 0)
			row.line:SetShown(part.average ~= nil)
			row:Show()
		end
		for k = #top + 1, #card.rows do card.rows[k]:Hide() end
		card.empty:SetShown(#top == 0)
	end
end

---------------------------------------------------------------------------
-- The balance (Ben's approved sketch, Dec 28: "what the day brought")
---------------------------------------------------------------------------

local Balance = { ROW = 23, HEAD = 26, TOTAL = 28 }
Balance.HEIGHT = Balance.HEAD + 4 * Balance.ROW + Balance.TOTAL - 1
local HEADS = { today = L["Today"], week = L["Week"], month = L["Month"], all = L["All time"] }
local EARNED = { today = L["Earned today"], week = L["Earned this week"], month = L["Earned this month"], all = L["Earned in all"] }
local VS = { today = L["vs yesterday"], week = L["vs last week"], month = L["vs last month"] }

-- An amount of the table: "–" without data, copper only below one silver, a loss with its arrow.
local function Amount(copper)
	if not copper then return "–" end
	local text = math.abs(copper) < 100 and ns.Money and ns.Money(copper) or Gold(copper)
	if copper < 0 and ns.MARK then text = text .. " " .. ns.MARK.loss end
	return text
end

local function Icon(name)
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	return UI and UI.Art and (UI:Art("VendorFloor") .. name) or ("Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\" .. name)
end

-- The hover of a row: bought, sold, what is still there, and what the row does not count.
function Balance.Tip(key, r, stock)
	local row, st = r.rows[key], stock[key]
	if key == "de" then
		local lines = { L["Disenchant"], { L["Purchases"], tostring(row.buys) },
			{ L["Materials (estimate)"], Amount(row.value) }, { L["Still to disenchant"], tostring(st.units) } }
		lines[#lines + 1] = L["Bought under Buy > Groups > Disenchant. The materials are an estimate from the day of the purchase and not part of the sum below: which sale came from which item cannot be told."]
		if r.partial and r.since then lines[#lines + 1] = L["Counted from this version on (%s)."]:format(r.since) end
		return lines
	end
	local name = key == "snipe" and L["Snipe"] or key == "groups" and L["Groups"] or L["Crafting"]
	local lines = { name,
		{ L["Purchases"], tostring(row.buys) }, { L["Sales"], tostring(row.sales) } }
	if row.dep > 0 then lines[#lines + 1] = { L["Lost deposits"], Amount(row.dep) } end
	if (row.out or 0) > 0 then lines[#lines + 1] = { L["Given up: %d pieces, lost"]:format(row.out), Amount(floor(row.lost + 0.5)) } end
	if st.units > 0 then
		lines[#lines + 1] = { L["Unsold: %d pieces, cost"]:format(st.units), Amount(floor(st.cost + 0.5)) }
	else
		lines[#lines + 1] = L["Nothing unsold."]
	end
	if key == "snipe" then
		lines[#lines + 1] = L["Sold: at a merchant."]
	elseif key == "groups" then
		lines[#lines + 1] = L["Purchases from your groups, the watchlist and Market Flips. Sales: auctions, read from the mail, and what you gave to a merchant or disenchanted."]
	else
		lines[#lines + 1] = L["Materials bought after clicking a recipe. Sales: crafted goods you auctioned, against the materials; those you already had count at their price when you started."]
	end
	if r.partial and r.since and key ~= "snipe" then lines[#lines + 1] = L["Counted from this version on (%s)."]:format(r.since) end
	if r.period == "all" then lines[#lines + 1] = L["Numbers of purchases and sales: the last 120 days."] end
	return lines
end

local function TotalTip(self)
	local r = self.data
	if not r then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText(EARNED[r.period], 1, 1, 1)
	GameTooltip:AddLine(L["Net after the 5% auction house cut and deposits"], 0.8, 0.8, 0.8, true)
	if r.margin then GameTooltip:AddDoubleLine(L["Margin, avg. per flip"], ("%d%%"):format(floor(r.margin + 0.5)), 0.8, 0.8, 0.8, 1, 1, 1) end
	if r.period == "all" then
		GameTooltip:AddLine(L["Snipe and flips: all time. Groups and crafting: what has been kept since this version."], 0.8, 0.8, 0.8, true)
	end
	GameTooltip:Show()
end

function Balance.Build(page)
	local Kit = ns.Kit
	if not Kit then return end
	local C = ns.C
	local cols = { { title = L["Today"] }, { title = L["Spent"], width = 130, justify = "RIGHT" },
		{ title = L["Sold"], width = 130, justify = "RIGHT" }, { title = L["Profit"], width = 130, justify = "RIGHT" } }
	local t = Kit.Table(page, cols, Balance.ROW)
	t:SetHeight(Balance.HEAD + 4 * Balance.ROW)
	local total = Kit.Panel(page)
	total:SetHeight(Balance.TOTAL)
	total:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, 1)
	total:SetPoint("TOPRIGHT", t, "BOTTOMRIGHT", 0, 1)
	total.label = Kit.Text(total, { template = "GameFontNormal", color = C.text })
	total.label:SetPoint("LEFT", 10, 0)
	total.value = Kit.Text(total, { template = "GameFontNormalLarge", justify = "RIGHT", color = C.text })
	total.value:SetPoint("RIGHT", -10, 0)
	total.vs = Kit.Text(total, { template = "GameFontHighlightSmall", color = C.muted })
	total.vs:SetPoint("LEFT", total.label, "RIGHT", 12, 0)
	total:EnableMouse(true)
	total:SetScript("OnEnter", TotalTip)
	total:SetScript("OnLeave", function() GameTooltip:Hide() end)
	page.balance, page.total = t, total
end

function Balance.Draw(page, r)
	local t, total = page.balance, page.total
	if not t then return end
	local C = ns.C
	local width = max((page:GetWidth() or 0) - 32, 100)
	t:ClearAllPoints()
	t:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -46)
	t:SetWidth(width)
	for i = 2, 4 do t.cols[i].width = min(130, floor(width / 4.5)) end
	t.cols[1].title = HEADS[r.period]
	local stock = Stats.Stock()
	local rows = {}
	for _, e in ipairs({ { "snipe", L["Snipe"], ns.SNIPE_ICON or Icon("target") }, { "groups", L["Groups"], Icon("grid") },
		{ "craft", L["Crafting"], Icon("layers") }, { "de", L["Disenchant"], Icon("flame") } }) do
		local key, d = e[1], r.rows[e[1]]
		local sold = Amount(d.sold)
		if d.value then sold = "|cff9d9180~|r " .. Amount(d.value) end
		rows[#rows + 1] = { key = key, icon = e[3], cells = { e[2], Amount(d.spent), sold, Amount(d.profit) },
			tip = function() return Balance.Tip(key, r, stock) end }
	end
	t:SetRows(rows)
	for _, line in ipairs(t.lines) do
		if line.icon then
			line.icon:SetSize(14, 14)
			line.icon:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
		end
	end
	total.data = r
	total.label:SetText(EARNED[r.period])
	total.value:SetText(Amount(r.earned))
	local vs = ""
	if r.earned and r.prev and r.prev ~= 0 then
		local pct = floor((r.earned - r.prev) / abs(r.prev) * 100 + 0.5)
		vs = ("%s%d%% %s"):format(pct >= 0 and "+" or "", pct, VS[r.period])
	end
	total.vs:SetText(vs)
end
Stats.Balance = Balance

function ns.BuildStats(f)
	if f.stats then return end
	local C = ns.C
	local page = CreateFrame("Frame", nil, f.body, "BackdropTemplate")
	if f.modern then
		page:SetPoint("TOPLEFT", f.body, "TOPLEFT", 1, -44)
		page:SetPoint("BOTTOMRIGHT", f.body, "BOTTOMRIGHT", -1, 1)
	else
		page:SetPoint("TOPLEFT", f.listInset, "TOPLEFT", 0, 0)
		page:SetPoint("BOTTOMRIGHT", f.body, "BOTTOMRIGHT", 0, 0)
	end
	page:SetFrameLevel(f.body:GetFrameLevel() + 30)
	ns.Flat(page, C.bg, { 0, 0, 0, 0 })
	page:EnableMouse(true)
	page:EnableMouseWheel(true)
	page:SetScript("OnMouseWheel", function() end)
	page:Hide()
	f.stats = page
	if not (PERIODS[db.statsPeriod] or db.statsPeriod == "all") then db.statsPeriod = "week" end

	-- the period pill, centred
	local pill = ns.Segmented(page, {
		{ key = "today", label = L["Today"] }, { key = "week", label = L["Week"] },
		{ key = "month", label = L["Month"] }, { key = "all", label = L["All"] },
	}, function() return db.statsPeriod end, function(key)
		db.statsPeriod = key
		page.pill:Update()
		ns.RefreshStats(true)
	end)
	pill:SetPoint("TOP", page, "TOP", 0, -10)
	pill:Fit(28)
	page.pill = pill

	-- the two views (left) and what "What sells" measures (right)
	local function Changed() ns.RefreshStats(true) end
	page.views = ns.Segmented(page, { { key = "gold", label = L["Gold"] }, { key = "sells", label = L["What sells"] } },
		function() return db.statsView == "sells" and "sells" or "gold" end, function(key)
			db.statsView = key
			page.views:Update()
			Changed()
		end)
	page.views:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -10)
	page.mode = ns.Segmented(page, { { key = "share", label = L["Share sold"] }, { key = "hours", label = L["Hours"] } },
		function() return db.sellsMode == "hours" and "hours" or "share" end, function(key)
			db.sellsMode = key
			page.mode:Update()
			Changed()
		end)
	page.mode:SetPoint("TOPRIGHT", page, "TOPRIGHT", -16, -10)
	Sells.Build(page)

	Balance.Build(page)

	-- profit per day (left) and best items (right)
	local chart, best = Panel(page), Panel(page)
	page.chart, page.best = chart, best
	chart.title = ns.FadeTitle(chart, L["Profit per day"])
	chart.title:SetPoint("TOPLEFT", 0, -10)
	chart.title:SetPoint("TOPRIGHT", 0, -10)
	chart.bars = {}
	chart.empty = chart:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	chart.empty:SetPoint("CENTER")
	chart.empty:SetText(L["No sales in this period yet."])
	best.title = ns.FadeTitle(best, L["Best items"])
	best.title:SetPoint("TOPLEFT", 0, -10)
	best.title:SetPoint("TOPRIGHT", 0, -10)
	best.rows = {}
	for i = 1, 5 do
		local r = CreateFrame("Frame", nil, best)
		r:SetHeight(40)
		r:SetPoint("TOPLEFT", 12, -36 - (i - 1) * 42)
		r:SetPoint("RIGHT", best, "RIGHT", -12, 0)
		r.icon = r:CreateTexture(nil, "ARTWORK")
		r.icon:SetSize(26, 26)
		r.icon:SetPoint("LEFT", 0, 0)
		r.net = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		r.net:SetPoint("RIGHT", 0, 0)
		r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 1)
		r.name:SetPoint("RIGHT", r.net, "LEFT", -8, 0)
		r.name:SetJustifyH("LEFT")
		r.name:SetWordWrap(false)
		r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -2)
		r.line = r:CreateTexture(nil, "BACKGROUND")
		r.line:SetHeight(1)
		r.line:SetPoint("BOTTOMLEFT", 0, -1)
		r.line:SetPoint("BOTTOMRIGHT", 0, -1)
		r.line:SetColorTexture(C.line[1], C.line[2], C.line[3], 0.6)
		r:EnableMouse(true)
		r:SetScript("OnEnter", function(self)
			if not self.id then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			pcall(GameTooltip.SetItemByID, GameTooltip, self.id)
			GameTooltip:Show()
		end)
		r:SetScript("OnLeave", function() GameTooltip:Hide() end)
		best.rows[i] = r
	end
	best.empty = best:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	best.empty:SetPoint("CENTER")
	best.empty:SetText(L["Nothing sold yet."])

	-- footer
	local foot = page:CreateTexture(nil, "ARTWORK")
	foot:SetHeight(1)
	foot:SetPoint("BOTTOMLEFT", 0, 48)
	foot:SetPoint("BOTTOMRIGHT", 0, 48)
	foot:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
	local note = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	note:SetPoint("BOTTOMLEFT", 16, 18)
	note:SetText(L["Profit counts what sold, against what those pieces cost. Unsold stock is listed on hover."])
	note:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
	note:SetPoint("RIGHT", page, "RIGHT", -16, 0)
	note:SetJustifyH("LEFT")
	page.note = note

	page:SetScript("OnSizeChanged", function() ns.RefreshStats(true) end)
end

-- Places the panels under the balance for the page's size; the best items show as many rows as fit,
-- five in a window of the usual size.
local function Layout(page)
	local w = page:GetWidth() or 0
	if w <= 0 then return end
	local pad, gap = 16, 10
	local top = -46 - Balance.HEIGHT - 8
	local cw = floor((w - pad * 2 - gap) * 0.56)
	page.chart:ClearAllPoints()
	page.chart:SetPoint("TOPLEFT", page, "TOPLEFT", pad, top)
	page.chart:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", pad, 56)
	page.chart:SetWidth(cw)
	page.best:ClearAllPoints()
	page.best:SetPoint("TOPLEFT", page.chart, "TOPRIGHT", gap, 0)
	page.best:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -pad, 56)
end

local function PlaceBest(best)
	local room = (best:GetHeight() or 0) - 36
	local pitch, fit = 42, #best.rows
	if room > -36 then
		pitch = max(34, min(42, floor(room / #best.rows)))
		fit = max(floor(room / pitch), 0)
	end
	for i, row in ipairs(best.rows) do
		row:SetHeight(pitch - 2)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 12, -36 - (i - 1) * pitch)
		row:SetPoint("RIGHT", best, "RIGHT", -12, 0)
	end
	return fit
end

local function Bar(chart, i)
	local b = chart.bars[i]
	if b then return b end
	local C = ns.C
	b = CreateFrame("Frame", nil, chart)
	b.fill = b:CreateTexture(nil, "ARTWORK")
	b.fill:SetPoint("BOTTOMLEFT")
	b.fill:SetPoint("BOTTOMRIGHT")
	b.value = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.value:SetPoint("BOTTOM", b.fill, "TOP", 0, 3)
	b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.label:SetPoint("TOP", b, "BOTTOM", 0, -6)
	b.label:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
	b:EnableMouse(true)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(self.tip or "")
		GameTooltip:AddLine(L["Net: %s"]:format(ns.Money(self.net or 0)), 1, 1, 1)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	chart.bars[i] = b
	return b
end

local function DrawChart(chart, bars)
	local C = ns.C
	local w, h = chart:GetWidth() or 0, chart:GetHeight() or 0
	local n = #bars
	local top = 0
	for _, b in ipairs(bars) do top = max(top, abs(b.net)) end
	for i = n + 1, #chart.bars do chart.bars[i]:Hide() end
	chart.empty:SetShown(top == 0)
	if n == 0 or w <= 0 then return end
	local base, plotH = 30, max(h - 30 - 36 - 16, 20) -- room for labels below, title and values above
	local slot = (w - 24) / n
	local bw = min(44, max(slot - 14, 6))
	for i, info in ipairs(bars) do
		local b = Bar(chart, i)
		b:ClearAllPoints()
		b:SetSize(bw, plotH)
		b:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", 12 + (i - 0.5) * slot - bw / 2, base)
		local hh = top > 0 and max(abs(info.net) / top * plotH, info.net ~= 0 and 2 or 0) or 0
		b.fill:SetHeight(max(hh, 0.01))
		b.fill:SetShown(hh > 0)
		local c = info.net < 0 and RED or (info.now and C.gold or { C.gold[1] * 0.62, C.gold[2] * 0.62, C.gold[3] * 0.55 })
		b.fill:SetColorTexture(c[1], c[2], c[3], 1)
		b.value:SetText(info.net ~= 0 and Gold(info.net) or "")
		b.label:SetText(info.label)
		b.label:SetWidth(slot)
		b.tip, b.net = info.tip, info.net
		b:Show()
	end
end

function ns.RefreshStats(force)
	local f = ns.ui
	local page = f and f.stats
	if not page then return end
	ns.cachedView, ns.cachedCraft, ns.cachedSell, ns.cachedStats = {}, false, false, true
	f.summary:SetText("")
	if not page:IsShown() then return end
	local now = GetTime()
	if not force and page.at and now - page.at < 2 then return end
	page.at = now
	-- the switches keep their room next to the period pill, which only counts where a period does
	local sells = db.statsView == "sells"
	local side = ((page:GetWidth() or 0) - (page.pill:GetWidth() or 0)) / 2 - 24
	page.views:Fit(28, side > 60 and side or nil)
	page.mode:Fit(28, side > 60 and side or nil)
	page.views:Update()
	page.mode:Update()
	page.mode:SetShown(sells)
	page.pill:SetShown(not (sells and db.sellsMode == "hours"))
	if page.balance then
		page.balance:SetShown(not sells)
		page.total:SetShown(not sells)
	end
	page.chart:SetShown(not sells)
	page.best:SetShown(not sells)
	for _, card in ipairs(page.cards) do card:SetShown(sells) end
	ns.FitLine(page.note, sells and Sells.Legend() or L["Profit counts what sold, against what those pieces cost. Unsold stock is listed on hover."])
	if sells then
		page.pill:Update()
		Sells.Draw(page)
		return
	end
	local r = Stats.Data(db.statsPeriod or "week")
	Layout(page)
	page.pill:Update()
	Balance.Draw(page, r)
	DrawChart(page.chart, r.bars)
	local best = page.best
	local fit = PlaceBest(best)
	for i, row in ipairs(best.rows) do
		local e = i <= fit and r.best[i] or nil
		row.id = e and e.id
		if e then
			local name = ItemName(e.id)
			row.icon:SetTexture((C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(e.id)) or 134400)
			row.name:SetText(name)
			row.sub:SetText(e.f and (e.n == 1 and L["1 flip"] or L["%d flips"]:format(e.n)) or (e.n == 1 and L["1 stack"] or L["%d stacks"]:format(e.n)))
			row.net:SetText(Signed(e.net))
		end
		row:SetShown(e ~= nil)
	end
	best.empty:SetShown(r.best[1] == nil)
end

-- Shows the page instead of the list (or the list again).
function ns.ShowStats(on)
	local f = ns.ui
	if not (f and f.stats) or (f.stats:IsShown() and true or false) == on then return end
	f.stats:SetShown(on)
	-- the page's background is a little see-through (window look): what lies under it is hidden
	local under = { f.action, f.share, f.gold, f.summary, f.ledger, f.status, f.count, f.listInset,
		f.hdrCells and f.hdrCells.name:GetParent(), f.scrollBar }
	if f.sharePill and f.sharePill:GetParent() == f.body then under[#under + 1] = f.sharePill end -- Blizzard's look
	for _, w in pairs(under) do w:SetShown(not on) end
	if on then
		for _, row in ipairs(f.rows or {}) do row:Hide() end
		if f.empty then f.empty:Hide() end
		ns.RefreshStats(true)
	end
end

-- The window on Sell > Statistics, from anywhere (minimap button, right-click). Away from the auction
-- house a second call closes it.
function ns.ToggleStats()
	if not (ns.db and ns.OpenTab) then return end
	if not ns.SideOn("sell") then return ns.FeatureOffLine("sell") end
	local f = ns.ui
	if f and f:IsShown() and not f.embedded and ns.Side() == "sell" and ns.SellPage() == "stats" then
		f:Hide()
		return
	end
	ns.SetSellPage("stats")
	ns.OpenTab("sell")
end

-- The list's scroll calls (UI.lua): the page does not scroll.
function ns.RenderStats()
	local f = ns.ui
	if not f then return end
	f.count:SetText("")
	ns.UpdateScroll(ns.ROWS)
end
