-- VendorFloor: Scanning: browse rounds, quick and watchlist rounds, urgent checks during the browse.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local AH = C_AuctionHouse
local min, max = math.min, math.max
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)
-- from Core.lua
local BrowseQuery, FULL_COOLDOWN, L, MAX_CHECKS, NO_OFFER_KEEP, Print = ns.BrowseQuery, ns.FULL_COOLDOWN, ns.L, ns.MAX_CHECKS, ns.NO_OFFER_KEEP, ns.Print
local Send, SetStatus, buy, craft, deals, full = ns.Send, ns.BuyStatus, ns.buy, ns.craft, ns.deals, ns.full
local noOffer, order, pendingInfo, queue, queued, scan = ns.noOffer, ns.order, ns.pendingInfo, ns.queue, ns.queued, ns.scan
-- from Finds.lua
local Alert, Enqueue, GroupKey, IsCommodity, IsGear, IsIgnored = ns.Alert, ns.Enqueue, ns.GroupKey, ns.IsCommodity, ns.IsGear, ns.IsIgnored
local RemoveDeal, SaveFinds, VendorPrice, newFinds = ns.RemoveDeal, ns.SaveFinds, ns.VendorPrice, ns.newFinds

---------------------------------------------------------------------------
-- Scan: the whole auction house item list, page by page
---------------------------------------------------------------------------

-- Watchlist round: one search per watched item, checked against your price limit.
function ns.StartWish()
	if not ns.ahOpen or buy.state or full.active then return false end
	scan.mode, scan.quick = "vendor", 0
	scan.round = scan.round + 1
	wipe(queue)
	wipe(queued)
	for id, want in pairs(db.wishlist or {}) do
		local _, name, link, icon = VendorPrice(id)
		local key = AH.MakeItemKey and AH.MakeItemKey(id)
		if key then
			local k = GroupKey(key, "wish")
			local d = deals[k] or { k = k }
			d.key, d.id, d.vendor, d.mode = key, id, want.max, "wish"
			d.name, d.link, d.icon, d.dropped = name or want.name, link, icon, nil
			d.price = d.price or want.max
			d.browsePrice = nil
			d.commodity = IsCommodity(key) == true
			queued[k] = d
			Enqueue(d)
		end
	end
	if not queue[1] then
		SetStatus(L["The watchlist is empty. Add items with \"Edit watchlist\"."])
		ns.Refresh()
		return false
	end
	scan.checkTotal, scan.seen, scan.checked = #queue, 0, 0
	SetStatus(L["Watchlist: checking %d items …"]:format(#queue))
	ns.Refresh()
	ns.PumpCheck()
	return true
end

-- Market Flips: check one item on demand (#95, the item check on the Market Flips tab). Searches
-- its auctions as a flip check; the result goes to ns.OnFlipSearch(d, kind) (Buy.lua) and a flip
-- becomes a find. Returns true when the search is sent, else false and the result lines at once
-- (ns.FlipSearchLines), or false and a message why it cannot start.
function ns.SearchFlip(id)
	id = tonumber(id)
	if not id then return false, nil, L["Item not recognised. Shift-click it into the field, or type its exact name or ID."] end
	if not ns.FlipsOn() then return false, nil, L["Market Flips are switched off (Settings > Profit > Flips)."] end
	local key = AH.MakeItemKey and AH.MakeItemKey(id)
	if not key then return false, nil, L["The auction house must be open."] end
	local k = GroupKey(key, "flips")
	local d = deals[k] or { k = k }
	local _, name, link, icon = VendorPrice(id)
	d.key, d.id, d.mode, d.pk = key, id, "flips", ns.DealKey(key)
	d.name, d.link, d.icon = name or d.name, link or d.link, icon or d.icon
	-- an item that is never a flip, or one without a market value: no search needed
	local block = ns.FlipBlock(id)
	if block then
		d.flipWhy = block
		return false, ns.FlipSearchLines(d, "block")
	end
	local stats = ns.FlipStats(d.pk)
	if not (stats and stats.ready) then return false, ns.FlipSearchLines(d, "history") end
	if not ns.ahOpen then return false, nil, L["The auction house must be open."] end
	if buy.state or full.active or scan.active or craft.active or queue[1] then
		return false, nil, L["Busy: try again once the scan, the checks or the purchase are done."]
	end
	d.dropped, d.browsePrice, d.retries, d.search = nil, nil, nil, true
	d.commodity = IsCommodity(key) == true
	queued[k] = d
	queue[#queue + 1] = d
	ns.PumpCheck()
	return true
end

ns.StartScan = function()
	if not ns.ahOpen then
		Print(L["The auction house must be open."])
		return
	end
	-- the Buy side's tab, also while the Sell side is shown (#113): the Sell side has a button of
	-- its own (Sides.lua), a scan always reads for the Buy side
	local tab = ns.BuyTab and ns.BuyTab() or db.tab
	if tab == "wish" then
		ns.StartWish()
		return
	end
	if buy.state or full.active then return end
	-- the disenchant tab values gear at the materials' prices: refresh those older than 15 minutes first
	if tab == "de" and not craft.active and ns.StartMatCheck and ns.StartMatCheck() then return end
	scan.active, scan.seen, scan.nextAt, scan.lastAt = true, 0, nil, GetTime()
	scan.paused, scan.urgent, scan.resumeAt, scan.partial, scan.checked = false, nil, nil, false, 0
	scan.mode = tab == "de" and "de" or "vendor"
	scan.round = scan.round + 1
	ns.tries = 0
	wipe(queue)
	wipe(queued)
	wipe(pendingInfo)
	local isDe = scan.mode == "de"
	local now = GetTime()
	for _, d in ipairs(order) do
		if isDe == (d.mode == "de") and not (d.fullAt and now - d.fullAt < FULL_COOLDOWN) then
			d.stale = true
		end
	end
	local mode = scan.mode
	scan.quick = 0
	Send(function() AH.SendBrowseQuery(BrowseQuery(mode)) end)
	SetStatus(mode == "de" and L["Scanning green and blue weapons and armor …"] or L["Scanning …"])
	ns.Refresh()
end

ns.StopScan = function(msg)
	scan.active, scan.nextAt = false, nil
	scan.paused, scan.urgent, scan.resumeAt, scan.partial = false, nil, nil, false
	ns.pendingSend, ns.sentAt = nil, nil
	if msg then SetStatus(msg) end
	ns.Refresh()
end

-- Quick round: the items found below vendor price most often, one search each, instead of
-- reading the whole item list. Gear is left out (its auction key depends on level and suffix).
local function StartQuick()
	if not ns.ahOpen or buy.state or full.active then return false end
	scan.mode = "vendor"
	-- candidates: { id, score, key (gear: the variant bought before), mode }
	local list, seen = {}, {}
	for itemID, h in pairs(db.hot or {}) do
		local score = ns.HotScore(h)
		if score > 0 and not IsIgnored(itemID) and h.mode ~= "craft" and h.mode ~= "flips" then
			seen[itemID] = true
			if IsGear(itemID) then
				for _, ks in ipairs(h.keys or {}) do
					local level, suffix = ks:match("(%-?%d+):(%-?%d+)")
					list[#list + 1] = { id = itemID, score = score + 1000, level = tonumber(level), suffix = tonumber(suffix),
						mode = h.mode, hot = true }
				end
			else
				list[#list + 1] = { id = itemID, score = score + 1000, mode = h.mode, hot = true }
			end
		end
	end
	for itemID, w in pairs(db.watch or {}) do
		if not seen[itemID] and not IsIgnored(itemID) then
			seen[itemID] = true
			list[#list + 1] = { id = itemID, score = w.hits or 0 }
		end
	end
	if ns.CommunityHot then ns.CommunityHot(list, seen, IsIgnored) end
	if #list < 5 then return false end
	table.sort(list, ns.CmpScore)
	scan.round = scan.round + 1
	wipe(queue)
	wipe(queued)
	local now, hot = GetTime(), 0
	for i = 1, min(#list, 40) do -- a quick round checks 40 items, those that paid off first
		local c = list[i]
		local vendor, name, link, icon = VendorPrice(c.id)
		local key = AH.MakeItemKey and (c.level and AH.MakeItemKey(c.id, c.level, c.suffix) or AH.MakeItemKey(c.id))
		local mode = c.mode == "de" and "de" or "vendor"
		local value = mode == "de" and ns.DisenchantValue and ns.DisenchantValue(link or c.id) or vendor
		if value and value > 0 and key then
			local k = GroupKey(key, mode)
			local skip = noOffer[k]
			if not (skip and now - skip.at < NO_OFFER_KEEP / 3) then
				local d = deals[k] or { k = k }
				d.key, d.id, d.vendor, d.mode = key, c.id, value, mode
				d.name, d.link, d.icon, d.dropped = name, link, icon, nil
				d.price = d.price or value
				d.browsePrice = d.browsePrice or value
				d.commodity = IsCommodity(key) == true
				queued[k] = d
				Enqueue(d)
				if c.hot then hot = hot + 1 end
			end
		end
	end
	if not queue[1] then return false end
	scan.checkTotal, scan.seen, scan.checked = #queue, 0, 0
	scan.quick = 1
	SetStatus(L["Quick round: checking %d items, %d of them paid off before …"]:format(#queue, hot))
	ns.Refresh()
	ns.PumpCheck()
	return true
end

-- Continuous mode follows the Buy side's tab, also while the Sell side is shown (#113): the
-- vendor tab alternates quick rounds and the whole item list, the disenchant tab reads gear
-- only, the crafting tab checks the prices of its items. It never starts a full scan: the
-- auction house ignores a full scan that does not come from a click or a key, so the full scan
-- button only lights up. A search, post or check of the Sell side goes first: the round waits.
ns.NextRound = function()
	if ns.SellBusy and ns.SellBusy() then
		scan.nextAt = GetTime() + 1
		return
	end
	scan.rounds = (scan.rounds or 0) + 1
	local tab = ns.BuyTab and ns.BuyTab() or db.tab
	if tab == "craft" then
		if not ns.StartCraftScan() then scan.nextAt = GetTime() + db.interval end
	elseif tab == "wish" then
		if not ns.StartWish() then scan.nextAt = GetTime() + db.interval end
	elseif tab == "de" or tab == "flips" then
		ns.StartScan()
	elseif scan.rounds % 3 ~= 0 and ((ns.quickMiss or 0) < 2 or scan.rounds % 12 == 1) and StartQuick() then
		-- quick rounds cost one query per item like any check; after two quick rounds without a
		-- find they pause and only come back every 12th round, the whole item list is read instead
		return
	else
		ns.StartScan()
	end
end

local function RoundDone()
	if scan.quick == 1 then
		ns.quickMiss = (scan.quickHits or 0) > 0 and 0 or (ns.quickMiss or 0) + 1
		scan.quickHits, scan.quick = 0, 0
	end
	local v, e, w, fl = newFinds.vendor or 0, newFinds.de or 0, newFinds.wish or 0, newFinds.flips or 0
	wipe(newFinds)
	SetStatus(L["Round done: %d items read. New: vendor %d, disenchant %d, flips %d."]:format(scan.seen, v, e, fl))
	if v + e + fl > 0 then
		Print(L["New finds: vendor %d, disenchant %d, flips %d."]:format(v, e, fl))
		if v + e > 0 then Alert() end
	end
	if w > 0 then
		Print(L["Watchlist: %d items within your price limit."]:format(w))
		Alert("wish")
	end
	if db.loop then scan.nextAt = GetTime() + db.interval end
end

local function FinishScan()
	local partial, urgentChecked = scan.partial, scan.checked or 0
	scan.active, ns.sentAt = false, nil
	scan.paused, scan.urgent, scan.resumeAt, scan.partial = false, nil, nil, false
	if partial then
		local isDe = scan.mode == "de"
		for _, d in ipairs(order) do
			if isDe == (d.mode == "de") then d.stale = false end
		end
	else
		local removed = false
		for i = #order, 1, -1 do
			local d = order[i]
			if d.stale and d ~= buy.deal then
				RemoveDeal(d, true)
				removed = true
			end
		end
		if removed then SaveFinds() end
	end
	table.sort(queue, ns.CmpQueue)
	-- never more than MAX_CHECKS per round (urgent checks during the browse count too)
	for i = #queue, max(MAX_CHECKS - urgentChecked, 0) + 1, -1 do
		local d = table.remove(queue, i)
		d.queuedRound = nil
		if not deals[d.k] then queued[d.k] = nil end
	end
	scan.checkTotal, scan.checked = #queue, 0
	if queue[1] then
		SetStatus(L["%d items read. Checking %d candidates …"]:format(scan.seen, #queue))
		ns.Refresh()
		ns.PumpCheck()
	else
		RoundDone()
		ns.Refresh()
	end
end

-- Ask for the next page of the browse and show how far it got.
local function AskMore()
	Send(AH.RequestMoreBrowseResults)
	SetStatus(L["Scanning … %d items read, %d finds"]:format(scan.seen, #order + #queue))
	ns.UpdateProgress()
end

local function ContinueScan()
	ns.sentAt, ns.tries = nil, 0
	if AH.HasFullBrowseResults() then
		FinishScan()
	elseif not ns.UrgentPause() then
		AskMore()
	end
end

-- Strong finds are checked while the item list is read, not after it: a find read at the
-- start of a long scan could be gone by the time the whole list is through. After a page
-- with a vendor, disenchant or watchlist candidate at or above the minimum profit, the
-- browse pauses (it keeps what it read: queue, stale marks), up to URGENT_MAX of these
-- candidates are checked like after a scan, then the browse asks for its next page.
-- (helpers in ns: the main chunk is at Lua's limit of 200 locals)
ns.URGENT_MAX = 5      -- urgent checks per pause
ns.RESUME_WAIT = 2     -- seconds the resumed browse may take to answer before the scan ends

-- true when the browse was paused for urgent checks (the next page is asked for later).
function ns.UrgentPause()
	local left = MAX_CHECKS - (scan.checked or 0)
	if scan.paused or not db or left <= 0 then return false end
	local list = nil
	for _, d in ipairs(queue) do
		-- each candidate is looked at once per round; flips wait for the end of the scan
		-- (a big flip does not wait: BigFind.lua)
		if d.urgentRound ~= scan.round and not d.dropped and (d.mode ~= "flips" or ns.BigScore(d)) and d.vendor
			and d.vendor - (d.browsePrice or d.price or d.vendor) >= ns.GetMin(d.mode, "unit") then
			d.urgentRound = scan.round
			list = list or {}
			list[#list + 1] = d
		end
	end
	if not list then return false end
	table.sort(list, ns.CmpQueue)
	for i = #list, min(ns.URGENT_MAX, left) + 1, -1 do list[i] = nil end -- the rest is checked after the scan
	scan.paused, scan.urgent, scan.resumeAt = true, list, nil
	ns.Log("scan paused after %d auctions: checking %d finds at once", scan.seen or 0, #list)
	ns.UrgentNext()
	return true
end

function ns.Unqueue(d, alsoUrgent)
	for i = #queue, 1, -1 do
		if queue[i] == d then table.remove(queue, i) end
	end
	if alsoUrgent and scan.urgent then
		for i = #scan.urgent, 1, -1 do
			if scan.urgent[i] == d then table.remove(scan.urgent, i) end
		end
	end
end

-- The next urgent check of the paused browse; with none left, the browse goes on. Waits
-- while the player buys (or has a ready find): it goes on once that is bought or let go.
function ns.UrgentNext()
	if not scan.paused or buy.state then return end
	if ns.shop and ns.shop.Quiet and ns.shop.Quiet() then return end -- asked again by PauseTick
	local list = scan.urgent
	while list and list[1] do
		local d = table.remove(list, 1)
		ns.Unqueue(d) -- checked now: not again after the scan
		if not d.dropped then
			scan.checked = (scan.checked or 0) + 1
			ns.Verify(d, "check")
			return
		end
	end
	ns.ResumeScan()
end

function ns.ResumeScan()
	local now = GetTime()
	scan.paused, scan.urgent, scan.resumeAt, scan.lastAt = false, nil, now, now
	AskMore()
end

-- A browse event during or after a pause. true: the event is not to be read as a page.
-- The first answer after resuming shows whether the client kept the browse results across
-- the item searches; without them the scan ends with what was read so far.
function ns.BrowseAnswer()
	if scan.paused then
		ns.Log("browse event during the item checks: ignored")
		return true
	end
	if not scan.resumeAt then return false end
	scan.resumeAt = nil
	local results = AH.GetBrowseResults()
	if type(results) ~= "table" or not results[1] then
		ns.Log("scan resume: browse results gone after the item checks, scan ends (%d auctions read)", scan.seen or 0)
		scan.partial = true
		FinishScan()
		return true
	end
	ns.Log("scan resume: browse results kept after the item checks (%d)", #results)
	return false
end

-- Clock of the pause (Tick). true: Tick has nothing else to do.
function ns.PauseTick(now)
	if scan.paused then
		if buy.state then return false end -- a check or the player's purchase runs: Tick handles it
		ns.UrgentNext()
		return true
	end
	if scan.active and scan.resumeAt and not ns.pendingSend and now - max(scan.resumeAt, ns.sentAt or 0) > ns.RESUME_WAIT then
		ns.Log("scan resume: no browse answer within %d s, scan ends (%d auctions read)", ns.RESUME_WAIT, scan.seen or 0)
		scan.resumeAt, scan.partial = nil, true
		FinishScan()
		return true
	end
	return false
end


-- Shared with the files loaded after this one.
ns.ContinueScan = ContinueScan
ns.FinishScan = FinishScan
ns.RoundDone = RoundDone
ns.StartQuick = StartQuick
