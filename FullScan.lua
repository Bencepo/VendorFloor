-- VendorFloor: Full scan (every auction at once), price check of the crafting tab.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
ns.loadedAt = GetTime()
local AH = C_AuctionHouse
local GetItemInfo = ns.GetItemInfo
local floor, min, max = math.floor, math.min, math.max
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)
-- from Core.lua
local CharKey, CommodityReady, FULL_COOLDOWN, FULL_PER_TICK, FULL_REUSE, FULL_WAIT, L = ns.CharKey, ns.CommodityReady, ns.FULL_COOLDOWN, ns.FULL_PER_TICK, ns.FULL_REUSE, ns.FULL_WAIT, ns.L
local Print, SORTS, Send, SetStatus, buy, craft = ns.Print, ns.SORTS, ns.Send, ns.BuyStatus, ns.buy, ns.craft
local deals, full, order, queue, queued, scan = ns.deals, ns.full, ns.order, ns.queue, ns.queued, ns.scan
-- from Finds.lua
local Alert, Confirm, DealKey, IsCommodity = ns.Alert, ns.Confirm, ns.DealKey, ns.IsCommodity
local IsIgnored, RemoveDeal, SaveFinds, SortDeals, Watch, Worth = ns.IsIgnored, ns.RemoveDeal, ns.SaveFinds, ns.SortDeals, ns.Watch, ns.Worth
-- from Prices.lua
local PlainKey, StoreLow, StorePrice, matCache = ns.PlainKey, ns.StoreLow, ns.StorePrice, ns.matCache

---------------------------------------------------------------------------
-- Full scan: every auction of the auction house at once (allowed every 15 minutes).
-- Each auction comes with its buyout, so the finds need no check: bid-only auctions,
-- own auctions and auctions above the vendor price are simply left out.
---------------------------------------------------------------------------

-- What each full scan went through, kept over a /reload (db.fullLog, newest last; /vf debug shows the end):
-- the first try of a session was gone from the log by the time anyone looked (Ben, Dec 29).
local FULL_LOG = 60
function ns.FullLog(fmt, ...)
	ns.Log("full scan: " .. fmt, ...)
	if not db then return end
	db.fullLog = type(db.fullLog) == "table" and db.fullLog or {}
	local ok, text = pcall(string.format, fmt, ...)
	local log = db.fullLog
	log[#log + 1] = date("%d.%m. %H:%M:%S") .. "  " .. (ok and text or fmt)
	while #log > FULL_LOG do table.remove(log, 1) end
end

-- Who else asks the auction house: another addon's full scan uses up the 15 minutes, and any query
-- while ours waits may cost its answer. Ours does not count (ns.fullAsking).
local function Asker()
	for name in (debugstack and tostring(debugstack(3)) or ""):gmatch("AddOns[/\\]([^/\\]+)") do
		if name ~= "VendorFloor" then return name end
	end
	return "VendorFloor or the game"
end
if hooksecurefunc and type(AH) == "table" then
	for _, name in ipairs({ "ReplicateItems", "SendBrowseQuery", "SendSearchQuery", "SendSellSearchQuery", "SearchForItemKeys", "RequestMoreBrowseResults", "QueryOwnedAuctions" }) do
		if type(AH[name]) == "function" then
			hooksecurefunc(AH, name, function()
				if ns.fullAsking then return end
				local waiting = full.active and full.phase == "waiting"
				if name ~= "ReplicateItems" and not waiting then return end
				if waiting then
					full.others = (full.others or 0) + 1
					if full.others > 5 then return end
				end
				ns.FullLog("%s asked by %s%s", name, Asker(), waiting and (" while ours waits, %.1f s"):format(GetTime() - full.t0) or "")
			end)
		end
	end
end

ns.FullReady = function()
	return time() - (db.lastFull or 0) >= FULL_COOLDOWN
end

local function FullWait()
	return max(FULL_COOLDOWN - (time() - (db.lastFull or 0)), 0)
end

-- The item key the auction house uses for this item: gear by item level and suffix,
-- everything else by item ID alone.
local function KeyFor(itemID, link, equipLoc)
	local make = AH.MakeItemKey
	local plain = make and make(itemID) or { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	if equipLoc == nil then equipLoc = select(9, GetItemInfo(link or itemID)) end
	if not (link and equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" and make) then
		return plain, nil
	end
	local level = ns.GetDetailedItemLevelInfo and ns.GetDetailedItemLevelInfo(link)
	local suffix = tonumber(link:match("item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d+)")) or 0
	return make(itemID, level or 0, suffix), plain
end

local function BeginFull(phase)
	if phase == "arriving" then ns.fullWarm = nil end
	if buy.purpose == "check" then wipe(buy) end
	ns.pendingSend, ns.sentAt = nil, nil
	wipe(full)
	full.active, full.phase, full.t0 = true, phase, GetTime()
	full.began = full.t0
	full.items, full.player, full.keys = {}, UnitName("player"), {}
	full.links = {}
	full.pend, full.pendIds, full.pendN, full.ready = {}, {}, 0, {}
	full.index, full.cursor, full.sweepAt, full.probes, full.expect = 0, 1, 0, {}, db.fullRead
	full.prevLast = db.lastFull
	db.lastFull = time()
	if ns.API then ns.API.Begin() end
	if ns.Groups and ns.Groups.Scan then ns.Groups.Scan.Begin() end
end

-- Ask the auction house for every auction (counts the tries: a dropped one is sent again).
-- The seconds since the click at which each step was reached, for /vf debug: "sent 0.0, answer 4.1, ..."
-- (kept after the scan, until the next one).
local function Mark(step)
	if step == "sent" then ns.fullTimes = {} end
	local t = ns.fullTimes
	if t then t[#t + 1] = ("%s %.1f"):format(step, GetTime() - (full.began or GetTime())) end
end
ns.FullMark = Mark

-- The request itself; how: "click" or "by itself".
local function Ask(how, now)
	ns.FullLog("request (%s): %d auctions there before, the last request %s, %.0f s after loading, %.0f s after the auction house opened", how,
		AH.GetNumReplicateItems and AH.GetNumReplicateItems() or 0, db.fullAsked and ("%d s ago"):format(time() - db.fullAsked) or "not known",
		now - (ns.loadedAt or now), now - (ns.openedAt or now))
	db.fullAsked, ns.fullLost = time(), nil
	ns.fullAsking = true
	AH.ReplicateItems()
	ns.fullAsking = nil
end

-- Straight from a click. The tries after an unanswered one: ns.WarmTick.
local function SendFull(now)
	full.phase, full.t0, full.sends = "waiting", now, (full.sends or 0) + 1
	if full.sends == 1 or not ns.fullTimes then Mark("sent") else Mark("sent again") end
	-- the list there before the request: the client keeps it over a /reload (Ben, Dec 28)
	full.before = AH.GetNumReplicateItems and AH.GetNumReplicateItems() or 0
	Ask("click", now)
end

-- The line was busy at the click (a search still under way) and is free now. The request then goes out by itself
-- (FullTick; Ben, Dec 31: "the scan by hand must always override the sniper", until then it took a second click).
-- Started only by a click (Ben, Dec 28); after a long break ns.WarmTick asks again (Dec 30). One without an answer
-- ends after FULL_WAIT, the button is ready again.
function ns.FullAgain()
	return full.active and full.phase == "sending" and AH.IsThrottledMessageSystemReady() or false
end

-- The click on Full scan wins over every search under way (Ben, Dec 27: it took long to start). Those it
-- answers itself end (search groups, Waylaid's fast scan); the Sell side's scan, the check of your
-- auctions and a search of yours go on once it is done.
local function MakeWay()
	local G, W, S = ns.Groups, ns.Waylaid, ns.shop
	if G and G.StopRun then G.StopRun(L["Stopped: the full scan goes first."]) end
	if W and W.fast then
		W.fast.onDone = nil
		W.Finish(L["Stopped: the full scan goes first."])
	end
	-- a query of the Buy side that has not gone out yet waits again
	if S and S.inflight and S.inflight ~= "ext" and ns.pendingSend and ns.pendingSend == S.sentFn and not S.pending then
		S.pending, S.pendingAt, S.inflight = { kind = S.inflight, fn = S.sentFn }, GetTime(), nil
	end
	if ns.SellMakeWay then ns.SellMakeWay() end
	if ns.OwnMakeWay then ns.OwnMakeWay() end
end

-- A purchase sent to the auction house: its answer is waited for.
local PAID = { confirming = true, bought = true }
local WANT = 15 -- seconds a click on Full scan is remembered during a purchase

-- Every tick: the full scan clicked during a purchase starts once that is done.
function ns.FullWantTick(now)
	if not ns.fullWant then return end
	if not ns.ahOpen or full.active or now - ns.fullWant > WANT then
		ns.fullWant = nil
		return ns.UpdateFullButton()
	end
	if not PAID[buy.state] then ns.StartFull() end
end

ns.StartFull = function()
	if not ns.ahOpen then
		Print(L["The auction house must be open."])
		return
	end
	if full.active then
		if ns.FullAgain() then
			full.sends, full.began = 0, GetTime()
			SendFull(full.began)
			SetStatus(L["Full scan: waiting for the auction house, one click is enough. This can take up to a minute."])
			ns.UpdateFullButton()
		end
		return
	end
	if not ns.FullReady() then
		SetStatus(L["The full scan is available every 15 minutes."])
		return
	end
	-- a find open or waiting for its click never holds up the full scan: the click on Full scan wins and lets it go
	-- (Ben, Dec 25 big finds, Dec 31 all). Only a purchase already sent finishes first, then the scan starts by itself.
	if buy.state and buy.purpose ~= "check" then
		if PAID[buy.state] then
			ns.fullWant = GetTime()
			SetStatus(L["Full scan: starts right after the purchase."])
			ns.UpdateFullButton()
			return
		end
		if buy.state == "quote_ok" or buy.state == "quoting" then ns.CancelQuote() end
		wipe(buy)
		ns.pendingSend, ns.sentAt = nil, nil
	end
	ns.fullWant = nil
	if craft.active then ns.StopCraftScan() end
	-- the click wins over a running scan (continuous mode picks up again afterwards)
	if scan.active then ns.StopScan() end
	wipe(queue)
	wipe(queued)
	MakeWay()
	-- The request is one of the auction house's throttled messages: sent while a search is
	-- still under way it is dropped without an answer. Send it now if the line is free,
	-- otherwise the button asks for another click as soon as it is.
	BeginFull("sending")
	if AH.IsThrottledMessageSystemReady() then
		SendFull(GetTime())
		SetStatus(L["Full scan: waiting for the auction house, one click is enough. This can take up to a minute."])
	else
		ns.FullLog("a search was still under way at the click")
		SetStatus(L["Full scan: waiting for the auction house, one click is enough. This can take up to a minute."])
	end
	ns.Refresh()
end

-- No answer (Ben, Dec 29 and 30: 14 requests in his log). Up to 95 minutes after the last request each was
-- answered within 0.2 s; after 3 hours and more none was, until another one 43, 112 and 675 s after the first.
-- So the auction house seems to need a while after a long break. Meanwhile the other searches go on, and the
-- request goes out again at these seconds after the first one; a click sends it at once.
local WARM = { 20, 32, 44, 56, 70, 85, 100, 120, 150 }

function ns.WarmTick(now)
	local w = ns.fullWarm
	if not w or not ns.ahOpen or full.active then return end
	if w.sent and (AH.GetNumReplicateItems() or 0) ~= w.before then return ns.WarmAnswer() end
	local at = WARM[w.i]
	if not at then
		if now - w.sent < 5 then return end
		ns.fullWarm = nil
		local msg = L["Full scan: the auction house did not answer. Click \"Full scan\" to try again."]
		ns.FullLog("given up after %.0f s", now - w.at)
		SetStatus(msg)
		Print(msg)
		return ns.UpdateFullButton()
	end
	if now - w.at < at or buy.state and buy.purpose ~= "check" or craft.active or not AH.IsThrottledMessageSystemReady() then return end
	w.i, w.sent, w.before = w.i + 1, now, AH.GetNumReplicateItems() or 0
	Ask("by itself", now)
end

-- The answer to one of those tries: on with the scan, as after a click.
function ns.WarmAnswer()
	local w = ns.fullWarm
	if not (w and w.sent) or full.active or buy.state and buy.purpose ~= "check" then return false end
	local now = GetTime()
	ns.FullLog("answer to the request sent by itself after %.1f s, %.0f s after the first click", now - w.sent, now - w.at)
	if craft.active then ns.StopCraftScan() end
	if scan.active then ns.StopScan() end
	wipe(queue)
	wipe(queued)
	MakeWay()
	BeginFull("arriving")
	ns.fullWarm = nil
	full.count, full.stableAt = AH.GetNumReplicateItems(), now
	Mark("sent")
	ns.Refresh()
	return true
end

-- A full scan started by another addon (its full scan or autoscan) uses up the
-- auction house's 15 minutes: the auction house then ignores ours. Its list is read instead.
function ns.ReadForeignFull()
	if not ns.ahOpen or full.active or scan.active or (buy.state and buy.purpose ~= "check") then return end
	if not ns.FullReady() then return end -- the list of our own scan, arriving late
	BeginFull("arriving")
	full.count, full.stableAt = AH.GetNumReplicateItems(), GetTime()
	SetStatus(L["Full scan: waiting for the auction house, one click is enough. This can take up to a minute."])
	ns.Refresh()
end

-- One auction of the list, collected by item. Returns false, itemID when its item data has not
-- loaded yet (third value true: nothing at this place of the list). Every auction with a buyout
-- is kept: the vendor tab needs the cheap ones, the disenchant and crafting tabs the usual price
-- of all of them.
-- lenient: also read an auction without "all info". For part of a full scan the client never
-- sets it, although buyout, count and item are there (only details such as the seller are
-- missing); those auctions are read once waiting stops paying off.
local function FullRecord(index, lenient)
	local listed, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID, hasAll = AH.GetReplicateItemInfo(index)
	if not itemID then return true, nil, true end
	if not hasAll and not lenient then return false, itemID end
	if not buyout or buyout <= 0 or IsIgnored(itemID) then return true end
	local link = AH.GetReplicateItemLink and AH.GetReplicateItemLink(index)
	local name, itemLink, _, _, _, _, _, stack, equipLoc, icon, sell = GetItemInfo(link or itemID)
	if not name then return false, itemID end
	local vendor = sell or 0
	count = max(floor(count or 1), 1)
	-- an item that does not stack is one per auction; a commodity auction can hold more than
	-- one stack, so its count is kept (#68)
	if stack == 1 then count = 1 end
	local unit = buyout / count
	if unit < 1 then return true end
	-- the item key of plain items depends on the item only: made once per scan, not per auction
	local gear = link and equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE"
	-- (that of a piece of gear on its link: most gear auctions repeat a link of this scan)
	local cache, by = full.keys, itemID ---@type any, any
	if gear then cache, by = full.links, link end
	local cached = cache and cache[by]
	local key, plain, pk
	if cached then
		key, plain, pk = cached[1], cached[2], cached[3]
	else
		key, plain = KeyFor(itemID, link, equipLoc)
		pk = DealKey(key)
		-- a random-suffix variant's link teaches its bonus IDs (Variants.lua: DPS in the Buy side)
		if gear and ns.Variants then ns.Variants.Harvest(itemID, link, key and key.itemLevel) end
		if cache then cache[by] = { key, plain, pk } end
	end
	local it = full.items[pk]
	if not it then
		it = { key = key, plainKey = plain, id = itemID, vendor = vendor, name = name, link = link or itemLink,
			icon = icon, a = {} }
		full.items[pk] = it
	end
	-- checked once per item at its first auction below the sell price, also when an earlier
	-- auction of the item lay above it (Blinding Powder came back that way)
	if it.vendor > unit and not it.vendorChecked then
		it.vendorChecked = true
		if ns.NoVendor(itemID) then it.vendor = 0 end
	end
	it.a[#it.a + 1] = { unit, count, owner and owner == full.player or nil }
	if ns.API then ns.API.Record(pk, key, itemID, link or itemLink, unit, count, owner and owner == full.player) end
	-- gear by its name, for the search groups (GroupScan.lua)
	if gear and ns.Groups and ns.Groups.Scan then
		-- band 0 and 1: under 2 hours left, it may just run out before the next scan
		local band = AH.GetReplicateItemTimeLeft and AH.GetReplicateItemTimeLeft(index)
		ns.KeepItemInfo(itemID)
		-- the list's own name can tell the suffix when the link does not (Ben, Dec 29)
		if type(listed) == "string" and #listed > #name and listed:sub(1, #name) == name then name = listed end
		ns.Groups.Scan.Record(itemID, key, link, name, unit, count, owner and owner == full.player, type(band) == "number" and band <= 1, hasAll)
	end
	return true
end

local FULL_CHECK = 10 -- auctions between two looks at the clock

-- Read the waiting auctions of one item again. Every auction is tried: gear variants of one
-- item load one by one, so one auction still waiting says nothing about the others.
-- stop: debugprofilestop time (nil: no limit). A commodity can have thousands of auctions: the rest of
-- them waits for the next frame (list.at: the next one to read, list.kept: how many still wait). true: all tried.
function ns.FullRetry(itemID, stop)
	local list = full.pend and full.pend[itemID]
	if not list then return true end
	local write, n, lenient = list.kept or 0, #list, full.lenient
	for j = list.at or 1, n do
		local idx = list[j]
		if FullRecord(idx, lenient) then
			full.pendN = full.pendN - 1
		else
			write = write + 1
			list[write] = idx
		end
		if stop and j < n and j % FULL_CHECK == 0 and debugprofilestop() >= stop then
			list.at, list.kept = j + 1, write
			return false
		end
	end
	for j = write + 1, n do list[j] = nil end
	list.at, list.kept = nil, nil
	if write == 0 then full.pend[itemID] = nil end
	return true
end


-- Evaluating the list runs over several frames (phase "finishing", FullTick): 1. the prices of
-- every item, 2. the finds per tab, each within a frame budget; then the finds go into the lists
-- (FinishLists). A large auction house no longer freezes the game for seconds at the end.
local function BeginFinish()
	local total = 0
	for _ in pairs(full.items or {}) do total = total + 1 end
	full.phase, full.fin = "finishing", { stage = 1, found = {}, wish = {}, total = total, done = 0 }
	full.keys, full.links = nil, nil
	wipe(matCache)
	SetStatus(L["Full scan: evaluating %d auctions …"]:format(full.count or 0))
	ns.UpdateProgress()
end

-- 1. today's usual price of one item (for disenchant materials and crafting)
local function PriceItem(pk, it)
	local med, low, rawMed, units = ns.ListingSummary(it.a)
	if med then
		it.low = low
		StorePrice(pk, med)
		StoreLow(pk, low, med, it.a)
		if ns.Market and rawMed then ns.Market:RecordObservation(db, pk, rawMed, nil, units) end
		-- the price you would pay now (crafting, round 16): plain items only
		if not it.plainKey and (it.key and (it.key.itemSuffix or 0) == 0 and (it.key.battlePetSpeciesID or 0) == 0) then
			ns.NoteLowest(it.id, ns.LowestOf(it.a), nil, it.a)
		end
	end
	-- Waylaid crates, writs and their materials get the whole ladder (WaylaidData.lua), as after a fast
	-- scan; gear (a writ's crafted armour) with every item key of the item merged
	if ns.WaylaidFullItem then ns.WaylaidFullItem(it.id, it.a) end
	if not it.plainKey and ns.Groups and ns.Groups.Scan then ns.Groups.Scan.Item(it.id, it.a) end
end

-- 2. the finds of one item, per tab
local function JudgeItem(fin, pk, it)
	local found = fin.found
	local function add(target, unit, count)
		local k = DealKey(it.key)
		local g = found[k]
		if not g then
			g = { k = k, key = it.key, plainKey = it.plainKey, id = it.id, vendor = target, price = unit, count = 0,
				profit = 0, listed = 0, name = it.name, link = it.link, icon = it.icon, mode = "vendor", pk = pk }
			found[k] = g
		end
		g.count, g.profit, g.listed = g.count + count, g.profit + (target - unit) * count, g.listed + 1
		if unit < g.price then g.price = unit end
	end
	-- far below its own usual price (once the tab Market Flips): for Market Flips of Buy > Groups. The
	-- whole listing decides which auctions count (#95, next price level); the
	-- cheapest one against the market value first, so most items skip the plan
	if ns.FeatureOn("buy") and ns.FlipsOn() then
		local stats = ns.FlipStats(pk)
		local cheapest = nil
		for _, x in ipairs(it.a) do
			if not x[3] and (not cheapest or x[1] < cheapest) then cheapest = x[1] end
		end
		if stats and stats.ready and cheapest and ns.Market:JudgeFlipFast(db, stats, cheapest) then
			-- items that are no flips (grey, soulbound, quest, unique) only now, after the price:
			-- the rule may read the tooltip; a limited item plans at most what you may still carry
			local block, cap = ns.FlipBlock(it.id)
			if not block then
				-- how many to buy: volume, kind of item, thin market, cheap share (round 20)
				local plan = ns.FlipPlanWith(pk, stats, it.a, cap)
				if plan.ok and ns.Groups and ns.Groups.Scan then ns.Groups.Scan.Flip(it, plan, stats.days) end
			end
		end
	end
	local want = db.wishlist and db.wishlist[it.id]
	for _, x in ipairs(it.a) do
		local unit, count, own = x[1], x[2], x[3]
		if not own then
			if it.vendor > 0 and Worth(it.vendor, unit) then add(it.vendor, unit, count) end
			if want and unit <= want.max and unit < (fin.wish[it.id] or math.huge) then fin.wish[it.id] = unit end
		end
	end
end

-- Steps 1 and 2 over every item, until stop (debugprofilestop time; nil: no limit). true: done.
local function FinishSteps(stop)
	local fin, items = full.fin, full.items
	if not (fin and items) then return false end
	local step = fin.stage == 1 and PriceItem or nil
	while fin.stage <= 2 do
		local pk, work = fin.cursor, 0
		while true do
			local it
			pk, it = next(items, pk)
			if pk == nil then break end
			if step then step(pk, it) else JudgeItem(fin, pk, it) end
			work = work + 10 + #it.a
			fin.done = (fin.done or 0) + 1 -- the button's share (ns.FullFraction)
			-- 20 items or fewer: one alone can have thousands of auctions to sort
			if stop and work >= 200 then
				work = 0
				if debugprofilestop() >= stop then
					fin.cursor = pk
					return false
				end
			end
		end
		fin.stage, fin.cursor, step = fin.stage + 1, nil, nil
	end
	return true
end

-- Reading an auction makes the game tell of the list again, up to 2,000 times a frame: nobody here needs that while
-- the scan reads. On again once it is done; opening the auction house switches all its events on anyway.
function ns.ListEvents(on)
	local ev = ns.events
	if ev then pcall(on and ev.RegisterEvent or ev.UnregisterEvent, ev, "REPLICATE_ITEM_LIST_UPDATE") end
end

-- 3. into the lists
local function FinishLists()
	ns.ListEvents(true)
	Mark("done")
	ns.FullLog("done after %.0f s (%d auctions)", GetTime() - (full.began or GetTime()), full.count or 0)
	full.active, full.phase = false, nil
	local found, wish = full.fin.found, full.fin.wish
	full.fin = nil
	local now, n, new, newWish = GetTime(), 0, 0, 0
	full.doneAt = now -- the Full scan pill shows "done" for a few seconds (UI.lua ns.FullRoundState)
	for k, g in pairs(found) do
		g.commodity = IsCommodity(g.key) == true
		g.fullAt, g.stale = now, false
		local shows = ns.Shown(g) -- what the minimum hides is not counted
		if shows then n = n + 1 end
		Watch(g.id)
		local d = deals[k]
		if d then
			d.price, d.count, d.profit, d.listed, d.fullAt, d.stale = g.price, g.count, g.profit, g.listed, now, false
			d.vendor, d.mode, d.pk = g.vendor, g.mode, g.pk
			d.plainKey = d.plainKey or g.plainKey
		else
			Confirm(g, true)
			if shows then new = new + 1 end
		end
	end
	-- the full list is complete: what it did not show is gone
	for i = #order, 1, -1 do
		local d = order[i]
		if not found[d.k] and d ~= buy.deal then RemoveDeal(d, true) end
	end
	full.items = nil
	ns.craftDirty = true
	-- kept for the next visit: until the next full scan is allowed the finds come from here
	SortDeals()
	SaveFinds()
	SetStatus(L["Full scan done: %d auctions, %d finds for Snipe."]:format(full.count or 0, n))
	-- watched items within their limit that were not there, or dearer, at the last scan
	local seen = {}
	for id, unit in pairs(wish) do
		if unit < (full.wishSeen and full.wishSeen[id] or math.huge) then newWish = newWish + 1 end
		seen[id] = unit
	end
	full.wishSeen = seen
	if newWish > 0 then
		Print(L["Watchlist: %d items within your price limit."]:format(newWish))
		Alert("wish")
	end
	if new > 0 then
		Print(L["%d new finds for Snipe (%d in all)."]:format(new, n))
		Alert()
	end
	if db.loop then scan.nextAt = GetTime() + 5 end
	ns.Refresh()
	if ns.API then ns.API.Done(full.count) end
	if ns.Groups and ns.Groups.Scan then ns.Groups.Scan.Done() end
end

local function FinishFull(failed)
	if failed then
		full.active, full.phase = false, nil
		-- an unanswered request did not use up the auction house's 15 minutes: allow a retry
		db.lastFull = full.prevLast
		ns.fullLost = GetTime() -- VendorFloor.lua: an answer after all goes to the log
		ns.FullLog("no answer after %.0f s", GetTime() - (full.t0 or GetTime()))
		-- in the chat too: the pages do not all show the status line (Ben, Dec 28: "nothing happened")
		local msg = L["Full scan: the auction house needs a moment after a long break. It starts by itself, usually within two minutes."]
		SetStatus(msg)
		if not ns.fullWarm then
			ns.fullWarm = { at = full.began or GetTime(), i = 1 }
			Print(msg)
		end
		-- a late answer to this one counts, too
		ns.fullWarm.sent, ns.fullWarm.before = full.t0 or GetTime(), full.before or 0
		ns.Refresh()
		return
	end
	-- all at once (tests; FullTick evaluates over several frames instead)
	BeginFinish()
	FinishSteps(nil)
	FinishLists()
end

---------------------------------------------------------------------------
-- Price check for the crafting tab: one search per reagent and product of your
-- recipes, their current median price goes into the price history.
---------------------------------------------------------------------------

local CRAFT_WAIT, CRAFT_TIMEOUT = 0.35, 2.5

local function CraftItems()
	local mine = db.recipes and db.recipes[CharKey()]
	local seen, list = {}, {}
	local function add(id)
		if id and not seen[id] then
			seen[id] = true
			list[#list + 1] = id
		end
	end
	for prof, p in pairs(mine or {}) do
		for _, rec in ipairs(prof ~= "?" and (not ns.CraftProfOn or ns.CraftProfOn(prof)) and p.list or {}) do
			add(rec.out)
			for _, r in ipairs(rec.r) do
				-- reagents a merchant sells are not looked up on the auction house
				if not (db.vendorBuy and db.vendorBuy[r[1]]) then add(r[1]) end
			end
		end
	end
	return list
end

local function StopCraftScan(msg)
	wipe(craft)
	if msg then SetStatus(msg) end
end

local function ReadCraftPrice(id)
	local key = AH.MakeItemKey and AH.MakeItemKey(id)
	local a = {}
	local n = AH.GetNumCommoditySearchResults and AH.GetNumCommoditySearchResults(id) or 0
	for i = 1, n do
		local info = AH.GetCommoditySearchResultInfo(id, i)
		-- commodity results count your own units (numOwnerItems) instead of flagging them
		if info and info.unitPrice then
			local q = (info.quantity or 0) - ns.OwnUnits(info)
			if q > 0 then a[#a + 1] = { info.unitPrice, q } end
		end
	end
	if not a[1] and key then
		local mine = ns.OwnInResults and ns.OwnInResults(key) or {}
		for i = 1, (AH.GetNumItemSearchResults(key) or 0) do
			local info = AH.GetItemSearchResultInfo(key, i)
			if i == 1 and info and info.itemLink and ns.Variants then ns.Variants.Learn(key, info.itemLink) end
			if info and info.buyoutAmount and info.buyoutAmount > 0 and not info.containsOwnerItem
				and (mine[i] or 0) < (info.quantity or 1) then
				local unit, q = ns.ItemResultUnit(info.itemLink or id, info.buyoutAmount, (info.quantity or 1) - (mine[i] or 0))
				a[#a + 1] = { unit, q }
			end
		end
	end
	local med, low, rawMed, units = ns.ListingSummary(a)
	if med then
		local pk = PlainKey(id)
		StorePrice(pk, med)
		StoreLow(pk, low, med, a)
		ns.NoteLowest(id, ns.LowestOf(a), nil, a)
		if ns.Market and rawMed then ns.Market:RecordObservation(db, pk, rawMed, nil, units) end
		wipe(matCache)
		craft.found = craft.found + 1
	end
end

local function CraftTick(now)
	if ns.craftStepping or not craft.active then return end
	ns.craftStepping = true
	if craft.cur then
		if ns.pendingSend then
			ns.craftStepping = false
			return
		end
		local id, key = craft.cur, craft.key
		local ready = CommodityReady(id)
			or (key and AH.HasSearchResults(key) and (AH.HasFullItemSearchResults(key) or (AH.GetItemSearchResultsQuantity(key) or 0) > 0))
		if ready and now - craft.t > CRAFT_WAIT then
			ReadCraftPrice(id)
			craft.cur = nil
		elseif now - craft.t > CRAFT_TIMEOUT then
			craft.cur = nil -- no auctions of it right now
		else
			ns.craftStepping = false
			return
		end
	end
	while true do
		craft.i = craft.i + 1
		local id = craft.list[craft.i]
		if not id then
			local found = craft.found
			local total = #craft.list
			StopCraftScan(L["Price check done: %d of %d items on the auction house."]:format(found, total))
			ns.craftDirty = true
			if db.loop then scan.nextAt = GetTime() + db.interval end
			ns.craftStepping = false
			ns.Refresh()
			return
		end
		local key = AH.MakeItemKey and AH.MakeItemKey(id)
		if key then
			craft.cur, craft.key, craft.t = id, key, now
			craft.sent = function() AH.SendSearchQuery(key, SORTS, true) end
			Send(craft.sent)
			ns.UpdateProgress()
			break
		end
	end
	ns.craftStepping = false
end

-- A query of the Buy side goes first: the item asked for now is asked again after it.
function ns.CraftYield()
	if not craft.active then return end
	if craft.cur then craft.cur, craft.i = nil, craft.i - 1 end
	if craft.sent and ns.pendingSend == craft.sent then ns.pendingSend = nil end
end

-- What a price check still has to look up (Ben, Dec 28: "simplifications, synergies"): the full scan and
-- every other search leave the cheapest price of an item (db.buyNow); one younger than CRAFT_FRESH is not asked
-- again. What a full scan that young did not show is not on sale. Second: how many were left out.
local CRAFT_FRESH, CRAFT_AGAIN = 30 * 60, 10
local function CraftMissing(list)
	local now = time()
	if now - (db.lastFull or 0) < CRAFT_FRESH then return {}, #list end
	local out = {}
	for _, id in ipairs(list) do
		local e = type(db.buyNow) == "table" and db.buyNow[id]
		if not (e and now - (e[2] or 0) < CRAFT_FRESH) then out[#out + 1] = id end
	end
	return out, #list - #out
end

ns.StartCraftScan = function()
	if not ns.ahOpen or buy.state or full.active or scan.active then return false end
	local list = CraftItems()
	if not list[1] then
		SetStatus(L["Open each profession window once so VendorFloor can read your recipes."])
		return false
	end
	local all, known = list, select(2, CraftMissing(list))
	list = CraftMissing(all)
	if not list[1] then
		-- a second click within a few seconds looks everything up all the same (never continuous mode)
		if db.loop or GetTime() - (ns.craftAsked or -CRAFT_AGAIN) >= CRAFT_AGAIN then
			ns.craftAsked, ns.craftDirty = GetTime(), true
			SetStatus(db.loop and L["All %d prices are from the last 30 minutes."]:format(known)
				or L["All %d prices are from the last 30 minutes. Click again to look them up anyway."]:format(known))
			ns.Refresh()
			return false
		end
		list, known = all, 0
	end
	ns.craftAsked = nil
	wipe(craft)
	craft.active, craft.list, craft.i, craft.found = true, list, 0, 0
	scan.nextAt = nil
	SetStatus(known > 0 and L["Price check: %d reagents and products, %d known already …"]:format(#list, known)
		or L["Price check: %d reagents and products …"]:format(#list))
	ns.Refresh()
	CraftTick(GetTime())
	return true
end

local CLICK_WAIT = 12
function ns.CancelFull()
	full.active, full.phase = false, nil
	db.lastFull = full.prevLast
	SetStatus("")
	ns.Refresh()
end

-- One auction in PROBE_EVERY read ahead is looked at again once the list is complete.
local PROBE_EVERY = 500

local function Sign(index)
	local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = AH.GetReplicateItemInfo(index)
	return ("%s:%s:%s"):format(tostring(itemID), tostring(count), tostring(buyout))
end

-- The next auctions of the list, until stop (debugprofilestop time; nil: FULL_PER_TICK of them).
-- arriving: more are still to come; one that is not filled yet is left for the next frame.
local function ReadSome(stop, arriving)
	local limit = stop and full.count or min(full.index + FULL_PER_TICK, full.count)
	local i = full.index
	while i < limit do
		local ok, itemID, empty = FullRecord(i)
		if empty and arriving then break end
		if arriving and ok and i % PROBE_EVERY == 0 then full.probes[i] = Sign(i) end -- (not one still without its data)
		local pend = full.pend
		if not ok and itemID and pend then
			-- waiting auctions are kept by item: the client reports items, not auctions
			local list = pend[itemID]
			if not list then
				list = {}
				pend[itemID] = list
				full.pendIds[#full.pendIds + 1] = itemID
				if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
			end
			list[#list + 1] = i
			full.pendN = full.pendN + 1
		end
		i = i + 1
		if stop and i % FULL_CHECK == 0 and debugprofilestop() >= stop then break end
	end
	full.index = i
end

-- The waiting auctions: those the client reported, then a sweep over the rest.
local function LoadSome(stop, now)
	-- 1. items the client just reported
	for id in pairs(full.ready) do
		if ns.FullRetry(id, stop) then full.ready[id] = nil end
		if stop and debugprofilestop() >= stop then break end
	end
	-- 2. a sweep over the rest, item by item within the frame budget, then a short pause
	if now - full.sweepAt >= 0.2 and not (stop and debugprofilestop() >= stop) then
		local ids, pend = full.pendIds, full.pend
		local c, checked = full.cursor, 0
		local limit = stop and #ids + 1 or 200
		while checked < limit do
			if c > #ids then
				local w = 0 -- one pass done: drop the items read meanwhile
				for j = 1, #ids do
					local id = ids[j]
					if pend[id] then w = w + 1; ids[w] = id end
				end
				for j = w + 1, #ids do ids[j] = nil end
				c, full.sweepAt = 1, now
				break
			end
			if pend[ids[c]] and not ns.FullRetry(ids[c], stop) then break end -- goes on here
			c, checked = c + 1, checked + 1
			if stop and debugprofilestop() >= stop then break end
		end
		full.cursor = c
	end
end

-- The list takes up to half a minute to arrive, and an auction keeps its place from the start (2,400 looked at
-- in three scans of 410,000, none had moved). So they are read while the others arrive.
local function ReadAhead(now)
	if not debugprofilestop then return end -- no frame budget: read once the list is complete
	if not full.quiet then
		full.quiet = true
		ns.ListEvents(false) -- the length is asked for every frame (FullTick)
	end
	local stop = debugprofilestop() + 10
	ReadSome(stop, true)
	if full.pendN > 0 and debugprofilestop() < stop then LoadSome(stop, now) end
end

-- Should the list change while it arrives after all, what was read ahead is thrown away.
local function ReadAgain()
	ns.FullLog("the list changed while it arrived, reading from the start (%d read ahead)", full.index)
	full.items, full.keys, full.links = {}, {}, {}
	full.pend, full.pendIds, full.pendN, full.ready = {}, {}, 0, {}
	full.index, full.cursor, full.sweepAt, full.probes = 0, 1, 0, {}
	if ns.API then ns.API.Begin() end
	if ns.Groups and ns.Groups.Scan then ns.Groups.Scan.Begin() end
end

local function Moved()
	for index, sign in pairs(full.probes) do
		if Sign(index) ~= sign then return true end
	end
	return false
end

-- How many auctions there are. While the list arrives its length is not known: at least as many as the last
-- full scan had.
function ns.FullTotal()
	return max(full.count or 0, full.phase == "arriving" and full.expect or 0)
end

-- The share of the list read so far (0 to 1); nil while it arrives and there was no full scan before.
function ns.FullReadShare()
	if full.phase ~= "reading" and not (full.phase == "arriving" and full.expect) then return nil end
	local total = ns.FullTotal()
	return total > 0 and min((full.index or 0) / total, 1) or 0
end

local function FullTick(now)
	if full.phase == "sending" then
		-- a search was still under way at the click, or the auction house dropped the request: it goes out as soon as
		-- the line is free; when it never is, the other searches go on after a while
		if AH.IsThrottledMessageSystemReady() then
			SendFull(now)
			ns.UpdateFullButton()
		elseif now - full.t0 > CLICK_WAIT then
			ns.CancelFull()
		end
	elseif full.phase == "waiting" then
		-- no answer: the auction house may have ignored the request because another addon ran a
		-- full scan within the last 15 minutes. Its list is still there: read that one.
		local n = AH.GetNumReplicateItems()
		-- (never the list our own scan before this one read: its prices are old)
		-- (after a /reload too: db.fullRead)
		local own = ns.fullListRead or db.fullRead
		if n and n > 0 and full.before and n ~= full.before then
			-- the answer came without its event: the list is another one than at the request
			full.phase, full.count, full.stableAt = "arriving", n, now
			ns.fullWarm = nil
			ns.FullMark("answer without event")
			ns.FullLog("answer without event after %.1f s (%d auctions)", now - full.t0, n)
		elseif now - full.t0 > FULL_REUSE and n and n > 0 and n ~= own then
			full.phase, full.count, full.stableAt = "arriving", n, now
			ns.fullWarm = nil
			ns.FullMark("list of before")
			ns.FullLog("no answer, reading the list that was there (%d auctions)", n)
		elseif now - full.t0 > FULL_WAIT then
			FinishFull(true)
			return
		end
	elseif full.phase == "arriving" then
		-- the list arrives in parts: it is complete once it has stopped growing for two seconds
		local n = AH.GetNumReplicateItems()
		if n ~= full.count then
			if n < full.index then ReadAgain() end
			full.count, full.stableAt = n, now
		elseif now - full.stableAt > 2 then
			if Moved() then ReadAgain() end
			full.ahead = full.index > 0
			full.phase, full.uiAt = "reading", 0
			ns.ListEvents(false)
			ns.fullListRead, db.fullRead = full.count, full.count
			Mark("list complete")
			ns.FullLog("%d auctions there after %.1f s, %d of them read", full.count or 0, now - (full.began or now), full.index)
			return
		end
		ReadAhead(now)
		if now - (full.uiAt or 0) < 0.1 then return end
		SetStatus(L["Full scan: reading %d of %d auctions …"]:format(full.index, full.count))
		full.uiAt = now
	elseif full.phase == "reading" then
		ReadSome(debugprofilestop and (debugprofilestop() + 10))
		if full.index >= full.count then
			full.phase, full.loadT, full.progressT, full.cursor, full.sweepAt = "loading", now, now, 1, 0
			Mark("read")
			full.pendStart = full.pendN -- the share of item data loaded counts from here
			SetStatus(L["Full scan: reading %d of %d auctions …"]:format(full.index, full.count))
			full.uiAt = now
			ns.UpdateProgress()
		elseif now - (full.uiAt or 0) >= 0.1 then
			SetStatus(L["Full scan: reading %d of %d auctions …"]:format(full.index, full.count))
			full.uiAt = now
			ns.UpdateProgress()
		end
		return
	elseif full.phase == "loading" then
		-- Items the client had not loaded yet. Items it reports as loaded are read at once,
		-- the rest is swept in turns (some auctions get their data without an event).
		-- A client with an empty item cache (fresh install, or a client language played for the
		-- first time: the cache is per language) has to load almost every item: keep waiting as
		-- long as items keep arriving, up to 3 minutes.
		if full.pendN <= 0 then
			BeginFinish()
			return
		end
		local before = full.pendN
		local stop = debugprofilestop and (debugprofilestop() + 8)
		LoadSome(stop, now)
		if full.pendN < before then full.progressT = now end
		local left = full.pendN
		local idle = now - full.progressT
		if (idle >= 2 or now - full.loadT >= (full.ahead and 2 or 6)) and not full.lenient then
			-- two seconds without progress (or six seconds of loading; two when most were read while the list arrived and
			-- had their time; the seller comes with "all info", without it an own auction looks like another's): the rest has its item data but not "all info", which
			-- for these auctions never comes. Read them with what is there (next sweeps).
			full.lenient, full.cursor, full.sweepAt, full.progressT = true, 1, 0, now
			idle = 0
		end
		-- the last few auctions whose item never loads do not hold up the whole scan
		local stuck = idle >= 20 or (idle >= 4 and left <= max(20, (full.count or 0) * 0.005))
		if left > 0 and now - full.loadT < 180 and not stuck then
			if now - (full.uiAt or 0) >= 0.1 then
				SetStatus(L["Full scan: loading item data (%d left) …"]:format(left))
				full.uiAt = now
				ns.UpdateProgress()
			end
		else
			BeginFinish()
			return
		end
		return
	elseif full.phase == "finishing" then
		if FinishSteps(debugprofilestop and (debugprofilestop() + 8)) then FinishLists() end
		return
	end
	ns.UpdateProgress()
end


-- Shared with the files loaded after this one.
ns.CraftTick = CraftTick
ns.FinishFull = FinishFull
ns.FullTick = FullTick
ns.FullWait = FullWait
ns.ReadCraftPrice = ReadCraftPrice
ns.StopCraftScan = StopCraftScan
