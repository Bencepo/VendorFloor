-- VendorFloor: Scanning: browse rounds, quick and watchlist rounds, urgent checks during the browse.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local AH = C_AuctionHouse
local min, max = math.min, math.max
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)
-- from Core.lua
local BrowseQuery, FULL_COOLDOWN, L, MAX_CHECKS, NO_OFFER_KEEP, Print = ns.BrowseQuery, ns.FULL_COOLDOWN, ns.L, ns.MAX_CHECKS, ns.NO_OFFER_KEEP, ns.Print
local Send, SetStatus, buy, deals, full = ns.Send, ns.BuyStatus, ns.buy, ns.deals, ns.full
local noOffer, order, pendingInfo, queue, queued, scan = ns.noOffer, ns.order, ns.pendingInfo, ns.queue, ns.queued, ns.scan
-- from Finds.lua
local DealKey, Enqueue, IsCommodity, IsGear, IsIgnored = ns.DealKey, ns.Enqueue, ns.IsCommodity, ns.IsGear, ns.IsIgnored
local RemoveDeal, SaveFinds, VendorPrice, newFinds = ns.RemoveDeal, ns.SaveFinds, ns.VendorPrice, ns.newFinds

---------------------------------------------------------------------------
-- Scan: the whole auction house item list, page by page
---------------------------------------------------------------------------

-- Where a round's time goes, for /vf debug (Ben, Jan 2: sniping has to get faster): db.roundLog, the last 60 rounds.
-- checks without an answer and their seconds ("silent"), the pages read, the whole round.
local round = {}
function ns.RoundNote(what, secs)
	round[what] = (round[what] or 0) + 1
	round[what .. "S"] = (round[what .. "S"] or 0) + (secs or 0)
end
local function RoundStart()
	wipe(round)
	round.at = GetTime()
end
local function RoundLog()
	if not (round.at and db) then return end
	ns.Sources.Done(scan.src, GetTime() - round.at, scan.seen or 0, round.partial)
	local log = type(db.roundLog) == "table" and db.roundLog or {}
	db.roundLog = log
	log[#log + 1] = ("%s %s %.1f s: %d checks, %d finds, %d gone before the check, %d without answer (%.1f s), %d auctions"):format(date("%d.%m. %H:%M:%S"),
		scan.src or (scan.quick == 1 and "quick" or "whole"), GetTime() - round.at, round.check or 0, round.find or 0, round.lost or 0, round.silent or 0, round.silentS or 0, scan.seen or 0)
	while #log > 200 do table.remove(log, 1) end
	round.at = nil
end

-- The next query of a part of the list (Sources.lua). false: none left.
local function PartNext()
	local p = scan.part ---@type any
	local q = table.remove(p.todo, 1)
	if not q then return false end
	p.q, p.more, scan.rows, scan.lastRow, scan.lastAt = q, nil, 0, nil, GetTime()
	Send(function() AH.SendBrowseQuery(BrowseQuery(q)) end)
	ns.UpdateProgress()
	return true
end

-- A class without auctions may not answer at all: on with the next one.
function ns.PartTick(now)
	local p = scan.part ---@type any
	if scan.paused or not ns.sentAt or ns.pendingSend or (scan.rows or 0) > 0 or now - ns.sentAt <= ns.Sources.WAIT then return false end
	ns.sentAt = nil
	ns.Sources.Empty(p.q)
	if not PartNext() then ns.FinishScan() end
	return true
end

-- part: only that part of the list (Sources.lua); nil: all of it.
ns.StartScan = function(part)
	if not ns.ahOpen then
		Print(L["The auction house must be open."])
		return
	end
	if buy.state or full.active then return end
	local todo = part and ns.Sources.Queries(part)
	if not (todo and todo[1]) then part = nil end
	scan.active, scan.seen, scan.nextAt, scan.lastAt, scan.probe = true, 0, nil, GetTime(), nil
	scan.part = part and { part = part, todo = todo } or nil
	ns.Sources.Start(part and part.key or "whole")
	scan.paused, scan.urgent, scan.resumeAt, scan.partial, scan.checked = false, nil, nil, false, 0
	scan.round = scan.round + 1
	RoundStart()
	if db.loop and ns.Snipe then ns.Snipe.on = true end
	ns.tries = 0
	wipe(queue)
	wipe(queued)
	wipe(pendingInfo)
	local now = GetTime()
	for _, d in ipairs(order) do
		if not (d.fullAt and now - d.fullAt < FULL_COOLDOWN) then
			d.stale = not part or ns.Sources.Holds(part, d.id)
		end
	end
	scan.quick, scan.rows = 0, 0
	if not (part and PartNext()) then Send(function() AH.SendBrowseQuery(BrowseQuery()) end) end
	SetStatus(L["Scanning …"])
	ns.FindsChanged()
end

ns.StopScan = function(msg)
	scan.active, scan.nextAt, scan.probe, scan.part = false, nil, nil, nil
	scan.paused, scan.urgent, scan.resumeAt, scan.partial = false, nil, nil, false
	ns.pendingSend, ns.sentAt = nil, nil
	if msg then SetStatus(msg) end
	ns.FindsChanged()
end

-- The quick round asks for many items at once (Ben, Jan 2; his log: 30 checks one by one took 16.6 s, a query is
-- answered every 0.55 s): C_AuctionHouse.SearchForItemKeys for EACH items a query, MOST in all. The cheapest price of
-- each comes back like a page of the item list; only what lies below the merchant's price is checked.
ns.PROBE = { MOST = 200, EACH = 50, WAIT = 4, EMPTY = 0.6 }

local function ProbeNext()
	local p = scan.probe
	local keys = {}
	while p.todo[1] and #keys < ns.PROBE.EACH do keys[#keys + 1] = table.remove(p.todo, 1) end
	scan.lastAt = GetTime()
	if not keys[1] then
		-- a find of an asked item that did not come back below the price: looked at once more by itself
		for _, d in ipairs(order) do
			if d.stale and p.ids[d.id] and not queued[d.k] then
				queued[d.k] = d
				Enqueue(d)
			end
		end
		scan.partial = true -- nothing is known about the other finds
		return ns.FinishScan()
	end
	p.sent, p.answeredAt = false, nil
	Send(function()
		p.sent = true
		AH.SearchForItemKeys(keys, ns.SORTS)
	end)
	ns.UpdateProgress()
end

function ns.ProbeAnswer()
	local p = scan.probe
	if not p.sent then return end
	local list = AH.GetBrowseResults and AH.GetBrowseResults() or {}
	-- a late page of another search is never the answer, ours still comes
	for _, b in ipairs(list) do
		if not (type(b.itemKey) == "table" and p.ids[b.itemKey.itemID]) then return end
	end
	if not list[1] then return end
	if AH.HasFullBrowseResults and AH.HasFullBrowseResults() == false then
		p.answeredAt = nil
		return Send(AH.RequestMoreBrowseResults)
	end
	ns.sentAt, ns.tries = nil, 0
	ns.Process(list)
	ProbeNext()
end

-- None of the items on offer: no list comes. On with the next ones.
function ns.ProbeTick(now)
	local p = scan.probe
	if not p.sent or not ns.sentAt then return false end
	if now - ns.sentAt > ns.PROBE.WAIT or p.answeredAt and now - p.answeredAt > ns.PROBE.EMPTY then
		ns.sentAt = nil
		ProbeNext()
		return true
	end
	return false
end

-- The best TOP items every time, the other 700 or so in turn: all of them come up within a few rounds.
ns.PROBE.TOP = 100
local turn = 0
local function InTurn(list)
	local top, most = ns.PROBE.TOP, ns.PROBE.MOST
	if #list <= most then return list end
	local out, rest = {}, #list - top
	for i = 1, top do out[i] = list[i] end
	for _ = top + 1, most do
		out[#out + 1] = list[top + 1 + turn % rest]
		turn = turn + 1
	end
	return out
end

local function StartProbe(list)
	list = InTurn(list)
	local keys, ids, hot = {}, {}, 0
	for _, c in ipairs(list) do
		if #keys >= ns.PROBE.MOST then break end
		local key = AH.MakeItemKey and (c.level and AH.MakeItemKey(c.id, c.level, c.suffix) or AH.MakeItemKey(c.id))
		if key then
			keys[#keys + 1], ids[c.id] = key, true
			if c.hot then hot = hot + 1 end
			VendorPrice(c.id) -- asks for its data now, so it is there when the answer comes
		end
	end
	if not keys[1] then return false end
	scan.active, scan.seen, scan.nextAt = true, 0, nil
	scan.paused, scan.urgent, scan.resumeAt, scan.partial, scan.checked = false, nil, nil, false, 0
	scan.quick = 1
	scan.probe, scan.part = { todo = keys, ids = ids }, nil
	ns.Sources.Start("quick")
	if db.loop and ns.Snipe then ns.Snipe.on = true end
	ns.tries = 0
	wipe(pendingInfo)
	for _, d in ipairs(order) do d.stale = ids[d.id] == true end
	RoundStart()
	SetStatus(L["Quick round: checking %d items, %d of them paid off before …"]:format(#keys, hot))
	ProbeNext()
	ns.FindsChanged()
	return true
end
local function CanProbe() return type(AH.SearchForItemKeys) == "function" end

-- Quick round: the items found below vendor price most often instead of the whole item list. Without
-- SearchForItemKeys one search each.
local function StartQuick()
	if not ns.ahOpen or buy.state or full.active then return false end
	-- candidates: { id, score, key (gear: the variant bought before) }
	local list, seen = {}, {}
	for itemID, h in pairs(db.hot or {}) do
		local score = ns.HotScore(h)
		if score > 0 and not IsIgnored(itemID) and (h.mode or "vendor") == "vendor" then
			seen[itemID] = true
			if IsGear(itemID) then
				for _, ks in ipairs(h.keys or {}) do
					local level, suffix = ks:match("(%-?%d+):(%-?%d+)")
					list[#list + 1] = { id = itemID, score = score + 1000, level = tonumber(level), suffix = tonumber(suffix), hot = true }
				end
			else
				list[#list + 1] = { id = itemID, score = score + 1000, hot = true }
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
	if CanProbe() then return StartProbe(list) end
	local now, hot = GetTime(), 0
	for i = 1, min(#list, 40) do -- a quick round checks 40 items, those that paid off first
		local c = list[i]
		local vendor, name, link, icon = VendorPrice(c.id)
		local key = AH.MakeItemKey and (c.level and AH.MakeItemKey(c.id, c.level, c.suffix) or AH.MakeItemKey(c.id))
		if vendor and vendor > 0 and key then
			local k = DealKey(key)
			local skip = noOffer[k]
			if not (skip and now - skip.at < NO_OFFER_KEEP / 3) then
				local d = deals[k] or { k = k }
				d.key, d.id, d.vendor, d.mode = key, c.id, vendor, "vendor"
				d.name, d.link, d.icon, d.dropped = name, link, icon, nil
				d.price = d.price or vendor
				d.browsePrice = d.browsePrice or vendor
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
	RoundStart()
	SetStatus(L["Quick round: checking %d items, %d of them paid off before …"]:format(#queue, hot))
	ns.FindsChanged()
	ns.PumpCheck()
	return true
end

-- Continuous mode goes on while another side is shown (#113): quick rounds and the whole item list in turn.
-- Gear for disenchanting comes from the full scan (Buy > Groups > Disenchant). The crafting tab has no rounds (2.1: the full scan prices it). It never starts a full scan: the
-- auction house ignores a full scan that does not come from a click or a key, so the full scan
-- button only lights up. A search, post or check of the Sell side goes first: the round waits.
ns.NextRound = function()
	if ns.SellBusy and ns.SellBusy() then
		scan.nextAt = GetTime() + 1
		return
	end
	scan.rounds = (scan.rounds or 0) + 1
	-- asking for 200 items at once takes some 3 s, the whole item list 40: the best items before every list
	if CanProbe() then
		-- what brings the most finds per second comes up the most (Sources.lua)
		if ns.Sources.On() then
			local part = ns.Sources.Next(true)
			if part and part.key == "quick" then
				if StartQuick() then return end
				part = ns.Sources.Next(false)
			end
			return ns.StartScan(part)
		end
		if scan.rounds % 2 == 1 and StartQuick() then return end
		return ns.StartScan()
	end
	if scan.rounds % 3 ~= 0 and ((ns.quickMiss or 0) < 2 or scan.rounds % 12 == 1) and StartQuick() then
		-- quick rounds cost one query per item like any check; after two quick rounds without a
		-- find they pause and only come back every 12th round, the whole item list is read instead
		return
	else
		ns.StartScan()
	end
end

local function RoundDone()
	RoundLog()
	if scan.quick == 1 then
		ns.quickMiss = (scan.quickHits or 0) > 0 and 0 or (ns.quickMiss or 0) + 1
		scan.quickHits, scan.quick = 0, 0
	end
	local n = (newFinds.vendor or 0) + (newFinds.group or 0)
	wipe(newFinds)
	SetStatus(L["Round done: %d items read, %d new finds."]:format(scan.seen, n))
	if n > 0 then
		Print(L["New finds: %d."]:format(n)) -- the sound came with the find itself (Finds.lua Confirm)
	end
	if db.loop then scan.nextAt = GetTime() + db.interval end
end

local function FinishScan()
	local partial, urgentChecked = scan.partial, scan.checked or 0
	local key = scan.part and scan.part.part.key or "weapons"
	if not partial and key == "weapons" and ns.SnipeGroups then ns.SnipeGroups.Told() end -- all weapons of the list were read
	scan.active, ns.sentAt, scan.probe, scan.part = false, nil, nil, nil
	round.partial = partial
	scan.paused, scan.urgent, scan.resumeAt, scan.partial = false, nil, nil, false
	if partial then
		for _, d in ipairs(order) do d.stale = false end
	else
		local removed = false
		for i = #order, 1, -1 do
			local d = order[i]
			if d.stale and d ~= buy.deal then
				ns.FindGone(d)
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
		ns.FindsChanged()
		ns.PumpCheck()
	else
		RoundDone()
		ns.FindsChanged()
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
		local p = scan.part
		if p and (scan.rows or 0) == 0 then ns.Sources.Empty(p.q) end
		if p and p.todo[1] then
			-- strong finds of this class first, then the next class
			p.more = true
			if not ns.UrgentPause() then PartNext() end
			return
		end
		FinishScan()
	elseif not ns.UrgentPause() then
		AskMore()
	end
end

-- Strong finds are checked while the item list is read, not after it: a find read at the
-- start of a long scan could be gone by the time the whole list is through. After a page
-- with a candidate at or above the minimum profit, the
-- browse pauses (it keeps what it read: queue, stale marks), up to URGENT_MAX of these
-- candidates are checked like after a scan, then the browse asks for its next page.
-- (helpers in ns: the main chunk is at Lua's limit of 200 locals)
ns.URGENT_MAX = 5      -- urgent checks per pause
ns.RESUME_WAIT = 2     -- seconds the resumed browse may take to answer before the scan ends

-- true when the browse was paused for urgent checks (the next page is asked for later).
function ns.UrgentPause()
	local left = MAX_CHECKS - (scan.checked or 0)
	if scan.paused or scan.probe or not db or left <= 0 then return false end
	local list = nil
	for _, d in ipairs(queue) do
		-- each candidate is looked at once per round
		if d.urgentRound ~= scan.round and not d.dropped and d.vendor and d.mode ~= "group" -- (those wait for the end)
			and ns.Reaches(d.mode, d.vendor - (d.browsePrice or d.price or d.vendor), d.listed) then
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
	if scan.part and scan.part.more then
		scan.resumeAt = nil -- a query of its own, nothing to go on with
		PartNext()
		return
	end
	AskMore()
end

-- A browse event during or after a pause. true: the event is not to be read as a page.
-- The first answer after resuming shows whether the client kept the browse results across
-- the item searches; without them the scan ends with what was read so far.
function ns.BrowseAnswer(added)
	if scan.paused then
		ns.Log("browse event during the item checks: ignored")
		return true
	end
	if not scan.resumeAt then return false end
	scan.resumeAt = nil
	-- a further page: the list goes on (asking for the whole list makes 30,000 rows anew, 16 MB, Jan 2)
	local results = type(added) == "table" and added[1] and added or AH.GetBrowseResults()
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
