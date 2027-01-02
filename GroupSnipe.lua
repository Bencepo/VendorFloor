-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Group finds on Snipe (Ben, Jan 2, sketch vf_snipe_gruppenfunde): while the round reads the whole item list, gear
-- your groups look for shows up, too, when it is cheap enough. After a full scan each group prices its items once as if
-- their cheapest auction cost next to nothing (Groups.lua Finish -> SG.Collect; the auctions after it are counted as
-- ever), and the highest price that would still be a find is
-- kept by item and suffix number. Reading a list row then costs one look into that table, no query.
--
-- Vendor finds go first: a group find is only looked at after them, SG.ROUND a round (each check is a query of its
-- own). The rules are those of Buy > Groups (margins, limit per suffix, held back), the purchase goes into the books of
-- its group, never into Snipe's: it is posted again, no merchant gets it. Off unless db.snipeGroups.
--
-- A find: d.mode = "group", d.c = its row as Buy > Groups knows it, d.vendor = what a sale leaves after the cut and the
-- deposits (so d.profit = d.vendor - price, as everywhere); d.c.price = what it should sell for.
-- Weapons: the scan's key has no suffix number, the rows of the list do (SG.Collect looks it up).

local _, ns = ...
local floor, min = math.floor, math.min
local ipairs, pairs, type = ipairs, pairs, type
local L, Money = ns.L, ns.Money
local G = ns.Groups
local db
ns.ShareDB(function(value) db = value end)

local SG = { ROUND = 3, AGE = 7200, AGAIN = 90 }
ns.SnipeGroups = SG

local now, nextBuild = nil, nil -- { at = time of the full scan, house, by = { [item ID] = { [suffix number] = row } } }
local round, looked = -1, 0

function SG.On()
	return db ~= nil and db.snipeGroups == true and ns.FeatureOn("buy") and type(db.groups) == "table" and db.groups[1] ~= nil
end

-- The prices in use, nil without any or when they are too old.
function SG.Prices()
	if not (now and SG.On()) or now.house ~= (db.house or "faction") or time() - now.at > SG.AGE then return nil end
	return now
end

-- Switched on or off on the page. On: the groups are priced anew from the full scan, when there is one.
function SG.Set(on)
	db.snipeGroups = on and true or nil
	now, nextBuild = nil, nil
	if on and G.Scan then wipe(G.Scan.done) end
	ns.FindsChanged()
end

---------------------------------------------------------------------------
-- The prices, from the evaluation of a full scan
---------------------------------------------------------------------------

-- The highest price at which c still is a find; nil: none.
function SG.Limit(c)
	local low, high = 1, floor(c.price or 0)
	if high < 1 or not G.Passes(c, low) then return nil end
	while low < high do
		local mid = floor((low + high + 1) / 2)
		if G.Passes(c, mid) then low = mid else high = mid - 1 end
	end
	return low
end

local KEPT = { "id", "name", "suffix", "price", "vendor", "brings", "deposit", "tries", "leads", "group", "quality", "link", "icon", "level", "own" }

-- The suffix numbers of a text; Stamina, Spirit and Intellect have two. The scan's rows of weapons carry none (GroupScan.lua
-- Keys), the auction house's list does: purchases on Snipe show it since Dec 6, and 4,300 weapon rows of a group search.
local function Numbers(suffix)
	local known, out = type(db.suffixText) == "table" and db.suffixText or {}, {}
	if type(known.text) ~= "table" or known.locale ~= (GetLocale and GetLocale() or "enUS") then return out end
	local want = suffix:match("^%s*(.-)%s*$")
	for num, text in pairs(known.text) do
		if type(text) == "string" and text:match("^%s*(.-)%s*$") == want and (tonumber(num) or 0) ~= 0 then out[#out + 1] = tonumber(num) end
	end
	return out
end

-- From Groups.lua Finish, in its slices: list = the items of the group on sale; ratio, samples, comps as for its finds.
function SG.Collect(run, group, list, ratio, samples, comps)
	if not (run.scan and SG.On()) then return end
	if not nextBuild or nextBuild.at ~= run.scan then nextBuild = { at = run.scan, house = db.house or "faction", by = {} } end
	local new, numbers = { of = group }, {}
	for _, e in ipairs(list) do
		G.Step()
		new[#new + 1] = { key = e.key, name = e.name, low = 1, qty = 1, quality = e.quality, link = e.link, icon = e.icon, commodity = false }
	end
	for _, c in ipairs(G.Candidates(group, new, ratio, samples, comps)) do
		G.Step()
		local limit = SG.Limit(c)
		if limit then
			-- a suffix whose number is not known yet: its row could not be told from the others
			if c.suffix then
				numbers[c.suffix] = numbers[c.suffix] or Numbers(c.suffix)
				if (c.key.itemSuffix or 0) ~= 0 and not numbers[c.suffix][1] then numbers[c.suffix][1] = c.key.itemSuffix end
			end
			local of, w = nextBuild.by[c.id] or {}, { limit = limit, ilvl = c.key.itemLevel or 0, commodity = false }
			nextBuild.by[c.id] = of
			for _, field in ipairs(KEPT) do w[field] = c[field] end
			for _, num in ipairs(c.suffix and numbers[c.suffix] or { 0 }) do
				if not of[num] or of[num].limit < limit then of[num] = w end
			end
		end
	end
end

-- After the first whole list, for /vf debug: do its weapon rows carry their suffix?
function SG.Told()
	local p = now
	if not p or p.told or not p.weapons then return end
	p.told = true
	if ns.FullLog then ns.FullLog("group finds on Snipe: %d weapon rows of the list looked up, %d with suffix", p.weapons, p.suffixes or 0) end
end

-- From GroupScan.lua X.Finished: all groups of that run are priced.
function SG.Done(scan)
	if nextBuild and nextBuild.at == scan then now = nextBuild end
	if ns.Snipe and ns.Snipe.panel and ns.Snipe.panel:IsShown() then ns.findsSoon = true end
end

-- Every few seconds (ns.Tick): a full scan not evaluated yet is, also with Buy > Groups not on screen.
local tickAt = 0
function SG.Tick(at)
	if at - tickAt < 3 and at >= tickAt then return end
	tickAt = at
	if not (SG.On() and ns.ahOpen) or G.run then return end
	local scan = G.Scan.Here()
	if scan and not (now and now.at == scan.time) then G.Scan.Check() end
end

---------------------------------------------------------------------------
-- The round
---------------------------------------------------------------------------

-- Is the group still one that counts (ticked, or none is)?
local function Counts(group)
	local ticked = G.Ticked()
	for _, g in ipairs(ticked[1] and ticked or db.groups) do if g == group then return true end end
	return false
end

-- A row of the item list at or below the limit of w.
local function Candidate(result, w)
	local key, price, scan, deals, queued = result.itemKey, result.minPrice, ns.scan, ns.deals, ns.queued
	if w.ilvl > 0 and (key.itemLevel or 0) > 0 and w.ilvl ~= key.itemLevel or ns.IsIgnored(w.id) then return end
	local vendor = ns.DealKey(key, "vendor")
	if deals[vendor] or queued[vendor] then return end -- a certain profit already
	local k = ns.DealKey(key, "group")
	local d = deals[k]
	if d and d.checkedAt and GetTime() - d.checkedAt < SG.AGAIN and price == d.browsePrice and (result.totalQuantity or 0) == (d.listed or 0) then
		d.stale = false
		return
	end
	local skip = ns.noOffer[k]
	if queued[k] or skip and price >= skip.price and GetTime() - skip.at < ns.NO_OFFER_KEEP and not d then return end
	if round ~= scan.round then round, looked = scan.round, 0 end
	if looked >= SG.ROUND and not d then return end
	local c = { unit = price, key = key, qty = 1 }
	for field, v in pairs(w) do c[field] = v end
	if not Counts(c.group) or G.Held(c) then return end
	looked = looked + 1
	d = d or { k = k }
	d.mode, d.key, d.pk, d.id, d.c, d.commodity = "group", key, ns.DealKey(key), w.id, c, false
	d.name, d.link, d.icon, d.stale, d.dropped = w.name, d.link or w.link, w.icon, false, nil
	d.browsePrice, d.listed, d.price = price, result.totalQuantity or 0, d.price or price
	d.vendor = G.Profit(c, 0)
	queued[k] = d
	ns.Enqueue(d)
end

-- The rows of a page (Finds.lua Process), after the vendor finds among them.
function SG.Look(results)
	local p = SG.Prices()
	if not p then return end
	local by = p.by
	for _, r in ipairs(results) do
		local key = r.itemKey
		local of = key and by[key.itemID]
		if of then
			if not p.told and G.IsGear(key.itemID) == 2 then
				p.weapons = (p.weapons or 0) + 1
				if (key.itemSuffix or 0) ~= 0 then p.suffixes = (p.suffixes or 0) + 1 end
			end
			local w = of[key.itemSuffix or 0]
			if w and r.minPrice and r.minPrice > 0 and r.minPrice <= w.limit then Candidate(r, w) end
		end
	end
end

-- Is this auction the item we mean? With a suffix number the key tells it; without one the other suffixes of the
-- item stand in the same list.
local function Same(c, key, link)
	if (key.itemSuffix or 0) ~= 0 or not link then return true end
	local name = ns.LinkName(link)
	if name and name ~= "" and name ~= c.name then return false end
	return not (ns.Variants and ns.Variants.TextOf and ns.Variants.TextOf(link))
end

-- Its auctions were read (Buy.lua ItemOffer): the cheapest one, when it still is a find. One at a time: you sell one at
-- a time, and the next identical auction caps what yours brings.
function SG.Offer(d, rows)
	local c, list = d.c, {}
	for _, info in ipairs(rows) do
		if info and info.auctionID and (info.buyoutAmount or 0) > 0 and not info.containsOwnerItem and not ns.triedBids[info.auctionID]
			and Same(c, d.key, info.itemLink) then
			local unit, listed, quantity = ns.ItemResultUnit(info.itemLink or d.id, info.buyoutAmount, info.quantity)
			if listed > 0 then
				list[#list + 1] = { auctionID = info.auctionID, buyout = info.buyoutAmount, quantity = quantity, unit = unit, link = info.itemLink, more = listed > quantity }
			end
		end
	end
	table.sort(list, function(a, b) return a.unit < b.unit end)
	local best = list[1]
	if not best then return nil end
	c.full = c.full or c.price -- as the scan had it
	local twin = best.more and best.unit or list[2] and list[2].unit
	c.price = twin and min(c.full, floor(twin * (c.brings or 1) + 1e-6)) or c.full
	c.unit = best.unit
	if best.unit >= c.price or not G.Passes(c, best.unit) or G.Held(c) then return nil end
	c.profit = G.Profit(c, best.unit)
	d.vendor, d.link, best.vendor = c.profit + best.unit, best.link or d.link, c.profit + best.unit
	c.link = d.link
	return { unit = best.unit, count = 1, profit = c.profit, best = best }
end

-- Core.lua Shown: what you hold or have enough of by now is no find any more.
function SG.Shown(d)
	return SG.On() and (ns.buy.deal == d or not G.Held(d.c))
end

---------------------------------------------------------------------------
-- Bought; how many there were (db.snipeGroupDays[day] = { found, bought, spent, profit })
---------------------------------------------------------------------------

local function Today()
	db.snipeGroupDays = type(db.snipeGroupDays) == "table" and db.snipeGroupDays or {}
	local days, today = db.snipeGroupDays, floor(time() / 86400)
	for day in pairs(days) do if day < today - 30 then days[day] = nil end end
	days[today] = days[today] or { found = 0, bought = 0, spent = 0, profit = 0 }
	return days[today]
end

function SG.Found() local t = Today() t.found = t.found + 1 end

-- A confirmed purchase (VendorFloor.lua ns.RecordPending): into the books as one of Buy > Groups.
function SG.Bought(p)
	local c = p.c
	if not c then return end
	ns.shop.Record(c, c.id, c.name, p.qty, p.cost)
	local t = Today()
	t.bought, t.spent, t.profit = t.bought + 1, t.spent + (p.cost or 0), t.profit + (c.profit or 0)
	G.Recount()
	ns.findsSoon = true
end

---------------------------------------------------------------------------
-- Texts
---------------------------------------------------------------------------

-- Behind the status line: how old the prices are, or what is missing.
function SG.Line()
	if not SG.On() then return nil end
	local p = SG.Prices()
	if p then return L["group prices from %s"]:format(date("%H:%M", p.at)) end
	if G.run and G.run.scan then return L["pricing your groups …"] end
	return L["no group finds without a new full scan"]
end

function SG.Tip(owner, d)
	local c = d.c
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetHyperlink(d.link or ("item:" .. d.id))
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(L["A find of your group %s"]:format(c.group and c.group.name or "?"), 1, 0.82, 0)
	GameTooltip:AddDoubleLine(L["Sells at about"], Money(c.price), 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:AddDoubleLine(L["Expected profit"], Money(d.profit or 0), 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:AddLine(L["Not certain: you post it again on the auction house. After the cut and the deposits; your books count it for Buy > Groups."], 0.7, 0.7, 0.7, true)
	GameTooltip:Show()
end

function SG.ChipTip(owner)
	GameTooltip:SetOwner(owner, "ANCHOR_TOP")
	GameTooltip:AddLine(L["Group finds"])
	GameTooltip:AddLine(L["Gear your groups look for also shows here when a round finds it cheap enough, by the prices of your last full scan (up to 2 hours). Vendor finds go first."], 1, 1, 1, true)
	local t = type(db.snipeGroupDays) == "table" and db.snipeGroupDays[floor(time() / 86400)]
	if t then GameTooltip:AddLine(L["Today: %d found, %d bought"]:format(t.found, t.bought), 1, 0.82, 0) end
	GameTooltip:AddLine(L["Click: on or off."], 0.7, 0.7, 0.7, true)
	GameTooltip:Show()
end
