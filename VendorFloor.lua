-- VendorFloor: Entry point: the clock (Tick), events, slash commands and test hooks.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local ADDON, ns = ...
local AH = C_AuctionHouse
local floor, max = math.floor, math.max
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)
-- from Core.lua
local BUY_SILENT, CACHE_WAIT, CHECK_TIMEOUT, L, MARKET_DAYS, Money = ns.BUY_SILENT, ns.CACHE_WAIT, ns.CHECK_TIMEOUT, ns.L, ns.MARKET_DAYS, ns.Money
local NO_OFFER_KEEP, ParseMoney, Print, SEND_TIMEOUT, Send, SetStatus = ns.NO_OFFER_KEEP, ns.ParseMoney, ns.Print, ns.SEND_TIMEOUT, ns.Send, ns.BuyStatus
local Shown, TABS, buy, craft, deals, defaults = ns.Shown, ns.TABS, ns.buy, ns.craft, ns.deals, ns.defaults
local full, noOffer, order, pendingBuys, pendingInfo, queue = ns.full, ns.noOffer, ns.order, ns.pendingBuys, ns.pendingInfo, ns.queue
local queued, scan, triedBids = ns.queued, ns.scan, ns.triedBids
-- from Finds.lua
local Confirm, Evaluate, IsIgnored, Process = ns.Confirm, ns.Evaluate, ns.IsIgnored, ns.Process
local RemoveDeal, SortDeals, VendorPrice, Worth = ns.RemoveDeal, ns.SortDeals, ns.VendorPrice, ns.Worth
-- from Scan.lua
local ContinueScan, FinishScan, StartQuick = ns.ContinueScan, ns.FinishScan, ns.StartQuick
-- from Buy.lua
local CancelQuote, CommodityOffer, FinishCheck, ReadCommodity, ReadItem = ns.CancelQuote, ns.CommodityOffer, ns.FinishCheck, ns.ReadCommodity, ns.ReadItem
-- from Prices.lua
local ListingLow, ListingQuantile, Today, matCache = ns.ListingLow, ns.ListingQuantile, ns.Today, ns.matCache
-- from Disenchant.lua
local AddLearned, IsDisenchantCast, ItemID = ns.AddLearned, ns.IsDisenchantCast, ns.ItemID
-- from FullScan.lua
local CraftTick, FinishFull, FullTick, ReadCraftPrice, StopCraftScan = ns.CraftTick, ns.FinishFull, ns.FullTick, ns.ReadCraftPrice, ns.StopCraftScan
-- from UI.lua
local AHT, PlaceWindow = ns.AHT, ns.PlaceWindow
-- from Window.lua
local BuildUI, ShowWindow = ns.BuildUI, ns.ShowWindow
-- from Settings.lua
local RegisterSettings = ns.RegisterSettings

---------------------------------------------------------------------------
-- Clock: send queries, time-outs, the check queue, continuous mode
---------------------------------------------------------------------------

function ns.Tick()
	local now = GetTime()
	if ns.findsDirty and now - (ns.findsAt or 0) >= 2 then ns.FlushFinds() end
	-- at most every 0.2 s: item data during a scan sets it hundreds of times a second (round 11)
	if ns.refreshSoon and now - (ns.refreshAt or -1) >= 0.2 then
		ns.refreshSoon, ns.findsSoon, ns.refreshAt = false, false, now
		ns.Refresh()
	end
	if ns.findsSoon and now - (ns.refreshAt or -1) >= 0.2 then
		ns.findsSoon, ns.refreshAt = false, now
		ns.FindsChanged()
	end
	if ns.big then ns.BigTick() end -- a big find shown at once: done? (BigFind.lua)
	if full.active then
		FullTick(now)
		ns.FlushSend() -- what waited for the scan's request (ns.FullFirst)
		return
	end
	ns.WarmTick(now)
	ns.FullWantTick(now)
	if ns.Snipe then ns.Snipe.KeepOn(now) end
	if ns.SnipeGroups then ns.SnipeGroups.Tick(now) end
	-- Watchdog: checks waiting and nothing happened for 30 s. The state goes to the purchase
	-- log, then whatever holds the queue is let go.
	local groups = ns.GroupsHold and ns.GroupsHold() or false
	if queue[1] and not groups and not scan.active and not craft.active and now - (ns.logAt or now) > 30 and now - (ns.dogAt or 0) > 30 then
		ns.dogAt = now
		ns.Log("watchdog: queue stuck, state=%s pendingSend=%s sentAt=%s scan=%s", tostring(buy.state),
			tostring(ns.pendingSend ~= nil), ns.sentAt and ("%.0f"):format(now - ns.sentAt) or "-", tostring(scan.active))
		if buy.state ~= "quote_ok" and buy.state ~= "confirming" then wipe(buy) end
		if ns.pendingSend and now - (ns.pendingAt or now) > 10 then ns.pendingSend = nil end
		return
	end
	if ns.pendingSend then
		-- The throttle can stay "not ready" after a purchase; send anyway after a while.
		-- A dropped query comes back through AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED.
		ns.FlushSend()
		return
	end
	-- a query of the Buy side goes before the crafting tab's price check, which goes on afterwards
	if craft.active and not (ns.shop and ns.shop.Asking()) then
		CraftTick(now)
		return
	end
	-- a search of the Buy side under way: the Profit scan and its checks wait (#119 4a, Search.lua)
	if ns.shop and ns.shop.Tick(now) then return end
	if ns.PauseTick(now) then return end
	if scan.probe and ns.ProbeTick(now) or scan.part and ns.PartTick(now) then return end
	if scan.active and not scan.paused and ns.sentAt and now - ns.sentAt > SEND_TIMEOUT then
		if ns.tries < 3 and ns.lastSend then
			ns.tries = ns.tries + 1
			ns.sentAt = nil
			Send(ns.lastSend)
		elseif (scan.seen or 0) > 0 or queue[1] then
			ns.Log("scan ended: no response after %d retries (%d auctions read)", ns.tries, scan.seen or 0)
			FinishScan()
		else
			ns.StopScan(L["The auction house is not responding. Scan stopped."])
		end
		return
	end
	-- Browse stall without an in-flight query: finish the scan cleanly so collected candidates are checked.
	if scan.active and not scan.paused and not buy.state and not ns.sentAt and now - (scan.lastAt or now) > 8 then
		ns.Log("scan ended: no more pages for %.0f s (%d auctions read)", now - scan.lastAt, scan.seen or 0)
		FinishScan()
		return
	end
	local state = buy.state
	-- Watchdog: a find made ready to buy is let go after 20 s without a click, and anything
	-- else that has not moved for 20 s is reset, so the checks of the round, and in continuous
	-- mode the next round, go on (a browse paused for urgent checks resumes).
	if state and (queue[1] or db.loop or scan.paused) and (not scan.active or scan.paused) then
		local waiting = state == "item_ready" or state == "commodity_ready"
		if (waiting and now - (buy.t or now) > 20) or (not waiting and state ~= "quote_ok" and state ~= "confirming"
			and now - (buy.t or now) > 20 and now - (ns.logAt or 0) > 20) then
			ns.Log("watchdog: %s for %s let go after %.0f s", tostring(state), tostring(buy.deal and buy.deal.name), now - (buy.t or now))
			wipe(buy)
			ns.pendingSend, ns.sentAt = nil, nil
			if db.loop and not queue[1] then scan.nextAt = now + 1 end
			ns.FindsChanged()
			return
		end
	end
	if not state and not scan.active and queue[1] and not groups then
		ns.PumpCheck()
		return
	end
	-- A check reads held results quickly. A purchase waits longer for fresh ones, so an
	-- auction bought a moment ago is not offered again from old results.
	local wait = buy.purpose == "check" and CACHE_WAIT or 2.5
	if state == "verifying" and ns.sentAt and now - ns.sentAt > wait and ns.ResultsReady(buy.deal) then
		ns.ReadResults()
		return
	end
	if state == "verifying" and buy.purpose == "check" and ns.EmptyAnswer(now) then
		if ns.ResultsReady(buy.deal) then return ns.ReadResults() end -- held results come without an event
		ns.RoundNote("silent", now - ns.sentAt)
		FinishCheck(buy.deal, false)
	elseif state == "verifying" and not ns.pendingSend and now - buy.t > BUY_SILENT then
		-- No answer to a purchase check: the auction house sends none for a search without
		-- results. Gear from a full scan gets a second try with the plain item key, then it is gone.
		local d = buy.deal
		if d and not d.askedAgain then
			-- an empty answer is asked once more before the item counts as gone
			d.askedAgain = true
			ns.Log("no answer for %s, asking again", tostring(d.name))
			ns.Verify(d, "buy")
		elseif d and d.plainKey and not d.triedPlain then
			d.key, d.triedPlain = d.plainKey, true
			ns.Verify(d, "buy")
		else
			if d then
				if not buy.chain then ns.LearnFind(d, "gone") end
				ns.FindGone(d)
				RemoveDeal(d)
			end
			ns.Gone(L["Nothing below vendor price any more."])
		end
	elseif state == "verifying" and now - buy.t > SEND_TIMEOUT then
		ns.ResetBuy(L["No answer while checking."])
	elseif state == "bought" and not buy.confirmed and now - buy.t > 1 and ns.Charged(pendingBuys[buy.auctionID]) then
		-- no confirmation, but the gold is gone: bought
		ns.FullLog("purchase confirmed by the gold paid, not by the auction house")
		buy.confirmed = true
		ns.RecordPending(buy.auctionID)
		ns.AfterBuy()
	elseif state == "bought" and buy.dbErrorAt and not buy.confirmed and now - buy.dbErrorAt > 2 then
		-- "Internal auction error" and no confirmation after it: this time it was real
		ns.ShowError(ERR_AUCTION_DATABASE_ERROR)
		ns.PurchaseFailed(ERR_AUCTION_DATABASE_ERROR)
	elseif state == "bought" and not buy.confirmed and not buy.dbErrorAt and now - buy.t > 2 then
		ns.Verify(buy.deal, "buy") -- no confirmation event: look whether it is still listed
	elseif state == "quoting" and buy.quick and now - buy.t > 4 then
		CancelQuote()
		ns.Verify(buy.deal, "buy")
	elseif (state == "quoting" or state == "confirming") and now - buy.t > 12 then
		CancelQuote()
		ns.ResetBuy(L["No answer from the auction house."])
	elseif state == "quote_ok" and now - buy.t > 10 then
		CancelQuote()
		ns.ResetBuy(L["Quote expired."])
	end
	-- a Sell search or check that waited for the Buy scan (#113)
	if ns.SellPendingTick then ns.SellPendingTick() end
	if scan.nextAt and not scan.active and not buy.state and not queue[1] and now >= scan.nextAt
		and not groups and not (ns.shop and ns.shop.Quiet()) then
		scan.nextAt = nil
		ns.NextRound()
	end
end


---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

-- Scrub corrupted non-string/table keys and prune stale entries on login.
function ns.PruneDB()
	if ns.Better then ns.Better.Prune() end
	if not db then return end
	local now = time()
	local priceCutoff = Today() - MARKET_DAYS
	if type(db.prices) == "table" then
		for pk, h in pairs(db.prices) do
			if type(pk) ~= "string" or pk:find("^table:") or type(h) ~= "table" then
				db.prices[pk] = nil
			else
				local kept = false
				for d, v in pairs(h) do
					if type(d) ~= "number" or d <= priceCutoff or type(v) ~= "number" or v <= 0 then
						h[d] = nil
					else
						kept = true
					end
				end
				if not kept then db.prices[pk] = nil end
			end
		end
	end
	local lowCutoff = now - 3 * 86400
	if type(db.lows) == "table" then
		for pk, l in pairs(db.lows) do
			if type(pk) ~= "string" or pk:find("^table:") or type(l) ~= "table" or type(l[2]) ~= "number" or l[2] < lowCutoff then
				db.lows[pk] = nil
			end
		end
	end
	-- the daily lows of items not seen for as long as they count (group searches keep thousands)
	if type(db.lowDays) == "table" then
		for pk, days in pairs(db.lowDays) do
			local kept = false
			for d in pairs(type(days) == "table" and days or {}) do
				if type(d) == "number" and d > priceCutoff then kept = true else days[d] = nil end
			end
			if not kept then db.lowDays[pk] = nil end
		end
	end
	if type(db.buyNow) == "table" then
		for id, e in pairs(db.buyNow) do
			if type(id) ~= "number" or type(e) ~= "table" or type(e[2]) ~= "number" or e[2] < lowCutoff then db.buyNow[id] = nil end
		end
	end
	local watchCutoff = now - 60 * 86400
	if type(db.watch) == "table" then
		for id, w in pairs(db.watch) do
			if type(w) ~= "table" or (type(w.last) == "number" and w.last < watchCutoff) then db.watch[id] = nil end
		end
	end
	local hotCutoff = now - 30 * 86400
	if type(db.hot) == "table" then
		for id, h in pairs(db.hot) do
			if type(h) ~= "table" or type(h.last) ~= "number" or h.last < hotCutoff then
				db.hot[id] = nil
			end
		end
	end
	if type(db.marketHistory) == "table" then
		for pk in pairs(db.marketHistory) do
			if type(pk) ~= "string" or pk:find("^table:") then
				db.marketHistory[pk] = nil
			end
		end
	end
end

-- Events only needed while the auction house is open (unregistered on close to avoid idle/combat overhead).
ns.AH_EVENTS = {
	AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = true,
	AUCTION_HOUSE_BROWSE_RESULTS_ADDED = true,
	REPLICATE_ITEM_LIST_UPDATE = true,
	AUCTION_HOUSE_BROWSE_FAILURE = true,
	AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED = true,
	AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED = true,
	AUCTION_HOUSE_THROTTLED_MESSAGE_SYSTEM_READY = true,
	AUCTION_HOUSE_THROTTLED_SYSTEM_READY = true, -- the event's real name (Forever 1.60.1, SpikeSpotter log)
	GET_ITEM_INFO_RECEIVED = true,
	ITEM_DATA_LOAD_RESULT = true,
	COMMODITY_SEARCH_RESULTS_UPDATED = true,
	COMMODITY_SEARCH_RESULTS_ADDED = true,
	ITEM_SEARCH_RESULTS_UPDATED = true,
	ITEM_SEARCH_RESULTS_ADDED = true,
	COMMODITY_PRICE_UPDATED = true,
	COMMODITY_PRICE_UNAVAILABLE = true,
	COMMODITY_PURCHASE_SUCCEEDED = true,
	COMMODITY_PURCHASE_FAILED = true,
	AUCTION_HOUSE_SHOW_ERROR = true,
	UI_ERROR_MESSAGE = true,
}

local handlers = {}

function handlers.ADDON_LOADED(name)
	if name ~= ADDON then return end
	ns.freshInstall = type(VendorFloorDB) ~= "table" -- a fresh install opens on the Buy side (#119 2)
	if ns.freshInstall then VendorFloorDB = {} end
	ns.SetDB(VendorFloorDB)
	for key, value in pairs(defaults) do
		if db[key] == nil then db[key] = value end
	end
	db.ignore = db.ignore or {}
	db.noVendor = db.noVendor or {}
	db.total = db.total or { buys = 0, spent = 0, value = 0 }
	db.total.sold, db.total.soldCost = db.total.sold or 0, db.total.soldCost or 0
	db.bought = db.bought or {}  -- itemID -> { units, cost }: bought and not sold yet
	pcall(ns.ApplyStyle)
	-- one price key per plain item (round 17): the old duplicates merged once, before pruning
	if ns.MigratePriceKeys then
		local ok, err = pcall(ns.MigratePriceKeys, db)
		if not ok then Print(tostring(err)) end
	end
	pcall(ns.PruneDB)
	pcall(ns.SeedHot)
	if db.deBasket == nil then
		-- the disenchant basket starts with the disenchant purchases still in the mail
		db.deBasket = {}
		for itemID, n in pairs(db.debought or {}) do db.deBasket[itemID] = n end
	end
	ns.SplitMins()
	ns.DropHiddenMins()
	ns.StartDeMin()
	db.perf, db.fullperf = nil, nil -- timing logs of test builds
	local known = false
	for _, mode in ipairs(TABS) do known = known or db.tab == mode end
	if not known then db.tab = "vendor" end
	if ns.InitSide then ns.InitSide() end -- Buy or Sell, per character (#113)
	if ns.Market then
		local ok, err = pcall(function()
			ns.Market:EnsureDB(db)
			ns.Market:SeedFromPrices(db)
			ns.Market:Prune(db)
		end)
		if not ok then Print(tostring(err)) end
	end
	ns.db = db
	-- the whole auction house moves by its header; one spot shared with other Bencepo addons
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if UI and UI.AHMovable then pcall(UI.AHMovable, UI, db, "ahPos") end
	if UI and UI.AHScaleShare then pcall(UI.AHScaleShare, UI, db, "winScale") end -- and one size
	if ns.events then pcall(ns.events.UnregisterEvent, ns.events, "ADDON_LOADED") end
	local ok, err = pcall(RegisterSettings)
	if not ok then Print(tostring(err)) end
end

-- The finds as last seen (full scan, quick scans and checks; up to an hour old), so the tabs
-- are not empty until the next full scan is allowed. Each is checked again when clicked.
local function RestoreFinds()
	local last = db.lastFinds
	if not (last and last.list and time() - (last.at or 0) < 3600) then return end
	local age = time() - last.at
	local n = 0
	for _, g in ipairs(last.list) do
		local refused = g.mode == "vendor" and ns.NoVendor and ns.NoVendor(g.id)
		if not deals[g.k] and not IsIgnored(g.id) and not refused and (g.mode or "vendor") == "vendor" then
			local d = {}
			for field, value in pairs(g) do d[field] = value end
			d.fullAt, d.stale = GetTime() - age, false
			Confirm(d, true)
			n = n + 1
		end
	end
	if n > 0 then
		SortDeals()
		SetStatus(L["%d finds from the full scan %d min ago. They are checked when you click them."]:format(n, floor(age / 60)))
	end
end

function handlers.AUCTION_HOUSE_SHOW()
	ns.ahOpen, ns.openedAt = true, GetTime()
	if ns.SetAHEvents then ns.SetAHEvents(true) end
	-- your faction's and the neutral auction house keep their own prices and finds (#63)
	local switched = ns.SwitchHouse and ns.SwitchHouse(ns.HouseOfNpc())
	pcall(RestoreFinds)
	-- a side switched off since (imported settings): not shown
	if not ns.SideOn(ns.ShownSide()) then ns.SetSide("buy") end
	-- the side and page chosen in Settings > Start on, before the window is drawn
	if ns.ApplyStartTab then ns.ApplyStartTab() end
	if switched then
		Print(ns.AtNeutralHouse() and L["Neutral auction house: prices and finds of its own."]
			or L["Your faction's auction house: prices and finds of its own."])
	end
	-- the auction house opens on the tab used last; wait for Blizzard to set up its own tab first
	local function Open()
		if not ns.ahOpen or not AHT.Embedded() then return end
		BuildUI()
		AHT.CreateTab()
		-- shown on its own (opened from a profession window): it becomes the auction house tab
		if not db.hidden and not (ns.ui:IsShown() and ns.ui.embedded) then ShowWindow() end
	end
	C_Timer.After(0, Open)
	C_Timer.After(0.3, Open) -- once more, should the auction house switch to its own tab late
	-- VendorFloor's tab wins over other addons' tabs (round 10): Start on, or "Open VendorFloor"
	if ns.ForceStart then ns.ForceStart() end
end

function handlers.AUCTION_HOUSE_CLOSED()
	ns.FlushFinds()
	ns.ahOpen = false
	if ns.SetAHEvents then ns.SetAHEvents(false) end
	StopCraftScan()
	ns.fullWarm = nil
	if full.active then ns.FullLog("auction house closed in phase %s", tostring(full.phase)) end
	-- a full scan not sent or not answered yet did not use up the 15 minutes (as in FinishFull)
	if full.active and (full.phase == "sending" or full.phase == "waiting") then db.lastFull = full.prevLast end
	-- the full scan's auction list can be large: let it go
	full.active, full.items, full.pend, full.pendIds, full.ready = false, nil, nil, nil, nil
	full.keys, full.links, full.fin, full.phase = nil, nil, nil, nil
	if buy.state == "quote_ok" or buy.state == "quoting" then CancelQuote() end
	wipe(buy)
	ns.pendingSend, ns.sentAt = nil, nil
	scan.active, scan.nextAt, scan.probe, scan.part = false, nil, nil, nil
	ns.Sources.Forget()
	scan.paused, scan.urgent, scan.resumeAt, scan.partial = false, nil, nil, false
	if ns.Snipe then
		ns.Snipe.Mini.Reset()
		ns.Snipe.on, ns.Snipe.back = nil, nil
	end
	if ns.ui then ns.ui:Hide() end
	-- prices change while the auction house is closed: start the next visit empty
	for _, d in ipairs(order) do d.dropped = true end
	wipe(deals)
	wipe(order)
	ns.selected = nil
	wipe(queue)
	wipe(queued)
	wipe(pendingInfo)
	wipe(triedBids)
	local now = GetTime()
	for k, v in pairs(noOffer) do
		if now - v.at >= NO_OFFER_KEEP then noOffer[k] = nil end
	end
end

function handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
	if not scan.active or scan.paused and ns.BrowseAnswer() then return end
	if scan.probe then return ns.ProbeAnswer() end
	-- the whole list so far: after a pause for checks the next page comes this way. The rows read already are left out
	-- (they were all judged again at every pause, 150 ms, Jan 2).
	local list = AH.GetBrowseResults()
	if ns.BrowseAnswer(list) then return end
	scan.lastAt = GetTime()
	local read, new = scan.rows or 0, list
	if type(list) == "table" then
		local last = list[read] and list[read].itemKey -- still the same list?
		if last and last.itemID == scan.lastRow then
			new = {}
			for i = read + 1, #list do new[#new + 1] = list[i] end
		end
		scan.rows = #list
		scan.lastRow = list[1] and list[#list].itemKey.itemID
	end
	Process(new)
	ContinueScan()
end

function handlers.AUCTION_HOUSE_BROWSE_RESULTS_ADDED(added)
	if not scan.active or ns.BrowseAnswer(added) then return end
	if scan.probe then return ns.ProbeAnswer() end
	scan.lastAt = GetTime()
	if type(added) == "table" and added[1] then
		scan.rows, scan.lastRow = (scan.rows or 0) + #added, added[#added].itemKey.itemID
	end
	Process(added)
	ContinueScan()
end

function handlers.REPLICATE_ITEM_LIST_UPDATE()
	if ns.fullLost and not full.active then
		ns.FullLog("an answer after all, %.0f s after giving up (%d auctions)", GetTime() - ns.fullLost, AH.GetNumReplicateItems() or 0)
		ns.fullLost = nil
	end
	if full.active and full.phase == "waiting" then
		full.phase, full.count, full.stableAt = "arriving", AH.GetNumReplicateItems(), GetTime()
		ns.fullWarm = nil
		ns.FullMark("answer")
		ns.FullLog("answer after %.1f s (%d auctions)", GetTime() - (full.t0 or GetTime()), full.count or 0)
	elseif ns.WarmAnswer() then
		return
	elseif not full.active and not craft.active then
		ns.ReadForeignFull()
	end
end

function handlers.AUCTION_HOUSE_BROWSE_FAILURE()
	if scan.active then ns.StopScan(L["The auction house rejected the query."]) end
end

function handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_SYSTEM_READY()
	if not ns.ahOpen then return end
	if full.active and full.phase == "sending" then
		ns.UpdateFullButton() -- the line is free
		return
	end
	if ns.pendingSend then
		ns.FlushSend()
		return
	end
	if craft.active and not craft.cur then
		CraftTick(GetTime())
		return
	end
	if not buy.state then
		if scan.paused then ns.UrgentNext()
		elseif not scan.active and queue[1] then ns.PumpCheck() end
	end
end
handlers.AUCTION_HOUSE_THROTTLED_SYSTEM_READY = handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_SYSTEM_READY

-- The auction house answered a message. With results their event follows at once (SpikeSpotter log, Jan 1); for an item
-- with no auctions left nothing follows, and each such check waited 1.2 s, twice (ns.EmptyAnswer).
function handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED()
	if buy.state == "verifying" and buy.purpose == "check" and not ns.pendingSend and ns.sentAt then
		buy.answeredAt = buy.answeredAt or GetTime()
	elseif scan.probe and scan.probe.sent then
		scan.probe.answeredAt = scan.probe.answeredAt or GetTime()
	end
end

-- Is the check under way over without results? An answer may belong to another message, so the second try waits
-- longer; without any answer CHECK_TIMEOUT counts as before.
function ns.EmptyAnswer(now)
	if ns.pendingSend or not ns.sentAt then return false end
	if now - ns.sentAt > CHECK_TIMEOUT then return true end
	local wait = ns.EMPTY_WAIT[(buy.deal and buy.deal.retries or 0) > 0 and 2 or 1]
	return buy.answeredAt ~= nil and now - buy.answeredAt > wait
end

function handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED()
	-- the full scan request was dropped: it goes out again (three tries)
	if full.active and full.phase == "waiting" and (full.sends or 0) < 3 and GetTime() - full.t0 < 10 then
		full.phase, full.t0 = "sending", GetTime()
		ns.FullLog("request dropped by the auction house")
		return
	end
	-- our last query again: at most three times (the drop may also be another addon's message)
	local tries = (ns.dropResends or 0) + 1
	-- Waylaid's Fast scan too (round 12): its browse look-up must not wait for the timeout
	local waylaid = ns.Waylaid and ns.Waylaid.fast
	-- and a search of the Buy side (groups ask again themselves)
	local shop = ns.shop
	local search = shop and shop.inflight and shop.inflight ~= "ext" and shop.sentFn == ns.lastSend
	if ns.lastSend and tries <= 3 and (scan.active or buy.state == "verifying" or craft.active or waylaid or search) then
		Send(ns.lastSend, true)
		ns.dropResends = tries
	end
end

function handlers.GET_ITEM_INFO_RECEIVED(id, success)
	if full.active and full.pend and full.pend[id] then full.ready[id] = true end
	local results = pendingInfo[id]
	if not results then return end
	pendingInfo[id] = nil
	if success and VendorPrice(id) ~= nil then
		local before = #queue
		for _, result in ipairs(results) do Evaluate(result) end
		ns.findsSoon = true -- hundreds of items can arrive during a scan: one refresh per tick
		-- new candidates while the browse waits for nothing: check strong ones now. With a
		-- request in flight, the ContinueScan of its answer picks them up.
		if #queue > before and scan.active and not scan.paused and not ns.pendingSend and not ns.sentAt then
			ns.UrgentPause()
		end
	end
end

handlers.ITEM_DATA_LOAD_RESULT = handlers.GET_ITEM_INFO_RECEIVED

function handlers.COMMODITY_SEARCH_RESULTS_UPDATED(id)
	if buy.state == "verifying" and buy.deal and buy.deal.id == id then
		buy.deal.commodity = true
		ReadCommodity()
	elseif craft.active and craft.cur == id and not ns.pendingSend then
		ReadCraftPrice(id)
		craft.cur = nil
		CraftTick(GetTime())
	end
end
handlers.COMMODITY_SEARCH_RESULTS_ADDED = handlers.COMMODITY_SEARCH_RESULTS_UPDATED

function handlers.ITEM_SEARCH_RESULTS_UPDATED(key)
	if buy.state == "verifying" and buy.deal and type(key) == "table" and key.itemID == buy.deal.id then
		buy.deal.commodity = false
		ReadItem()
	elseif craft.active and craft.cur and not ns.pendingSend and type(key) == "table" and key.itemID == craft.cur then
		ReadCraftPrice(craft.cur)
		craft.cur = nil
		CraftTick(GetTime())
	end
end
handlers.ITEM_SEARCH_RESULTS_ADDED = handlers.ITEM_SEARCH_RESULTS_UPDATED

-- A confirmed item purchase: into the ledger, the watchlist and the hot items.
function ns.RecordPending(auctionID)
	local p = pendingBuys[auctionID]
	if not p then return end
	pendingBuys[auctionID] = nil
	ns.Sources.Ended(p.deal, "bought")
	if p.mode == "group" then return ns.SnipeGroups.Bought(p) end
	-- the cheapest listing is yours now: below the merchant's price it says nothing about what the item sells for
	local pk = p.mode == "vendor" and type(p.key) == "table" and ns.DealKey(p.key)
	if pk and db.lows and db.lows[pk] and db.lows[pk][1] * (p.qty or 1) <= (p.value or 0) then db.lows[pk] = nil end
	if ns.Better then ns.Better.Forget() end
	ns.RecordBuy(p.id, p.qty, p.cost, p.value, p.mode, p.link)
	ns.WishBought(p.id, p.qty, p.mode)
	ns.LearnBuy(p.id, p.key, p.cost, p.value, p.mode)
end

-- Was a purchase paid for (Ben, Dec 31: "Purchase sent" in the chat, and it never came under Bought today)? The gold
-- is down by exactly its price, or by that of all purchases still without a confirmation.
function ns.Charged(p)
	if not (p and p.gold) then return false end
	local down, all = p.gold - GetMoney(), 0
	if down <= 0 then return false end
	for _, x in pairs(pendingBuys) do
		if x.at >= p.at then all = all + x.cost end
	end
	return down == p.cost or down == all
end

-- Some seconds after a bid without a confirmation: booked when the gold is gone, else said in the chat, and the find
-- shows as missed. The bid is still remembered: a confirmation that comes later books it all the same.
ns.SETTLE = 5
function ns.SettleBid(auctionID)
	local p = pendingBuys[auctionID]
	if not p then return end
	if ns.Charged(p) then
		ns.FullLog("purchase confirmed by the gold paid, not by the auction house")
		return ns.RecordPending(auctionID)
	end
	ns.FullLog(("purchase not confirmed after %d s, gold before %d, now %d, price %d"):format(ns.SETTLE, p.gold or 0, GetMoney(), p.cost))
	Print(L["Not bought: %s. Somebody was faster, you paid nothing."]:format(p.link or p.name or "?"))
	local d = p.deal
	if d and not ns.deals[d.k] then
		d.mine = nil
		ns.FindGone(d)
		ns.FindsChanged()
	end
end

function handlers.AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID)
	ns.Log("purchase completed %s", tostring(auctionID))
	if buy.state == "bought" and buy.auctionID == auctionID then
		buy.confirmed = true
		C_Timer.After(0.2, function() if buy.state == "bought" and buy.confirmed and buy.auctionID == auctionID then ns.AfterBuy() end end)
	end
	ns.RecordPending(auctionID)
end

-- In case the client has no purchase event: the "You won an auction for ..." line.
local WON_PATTERN = ERR_AUCTION_WON_S and ("^" .. ERR_AUCTION_WON_S:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$")
function handlers.CHAT_MSG_SYSTEM(msg)
	if not next(pendingBuys) then return end
	if not (WON_PATTERN and msg) or issecretvalue and issecretvalue(msg) then return end -- secret: hidden from addons
	local name = msg:match(WON_PATTERN)
	if not name then return end
	for auctionID, p in pairs(pendingBuys) do
		if p.name == name and GetTime() - p.at < 60 then
			ns.RecordPending(auctionID)
			return
		end
	end
end

function handlers.COMMODITY_PRICE_UPDATED(_, total)
	if buy.state ~= "quoting" then return end
	local d = buy.deal
	if not d then
		CancelQuote()
		ns.ResetBuy()
		return
	end
	local qty = buy.qty or 0
	-- per unit as in the check
	local ok = total and qty > 0 and ns.Fits(d, d.vendor, total / qty)
	if ok then
		buy.state, buy.total, buy.t = "quote_ok", total, GetTime()
		SetStatus(L["Quote: %d× for %s, vendor pays %s."]:format(qty, Money(total), Money(qty * d.vendor)))
		ns.FindsChanged()
	elseif buy.quick then
		-- asked with the count of an earlier check: fewer are left, a search counts anew
		CancelQuote()
		ns.Verify(d, "buy")
	else
		CancelQuote()
		ns.ResetBuy(L["The price has risen meanwhile. Not bought."])
	end
end

function handlers.COMMODITY_PRICE_UNAVAILABLE()
	if buy.state == "quoting" and buy.quick and buy.deal then return ns.Verify(buy.deal, "buy") end
	if buy.state == "quoting" then ns.ResetBuy(L["No quote received."]) end
end

function handlers.COMMODITY_PURCHASE_SUCCEEDED()
	if buy.state ~= "confirming" then return end
	local d = buy.deal
	if not d then
		ns.ResetBuy()
		return
	end
	Print(L["Bought: %s ×%d for %s (vendor pays %s)."]:format(d.link or d.name, buy.qty, Money(buy.total),
		Money(buy.qty * d.vendor)))
	ns.RecordBuy(d.id, buy.qty, buy.total or 0, buy.qty * d.vendor, d.mode or "vendor", d.link or d.name)
	ns.WishBought(d.id, buy.qty, d.mode)
	ns.LearnBuy(d.id, d.key, buy.total or 0, buy.qty * d.vendor, d.mode or "vendor")
	ns.Sources.Ended(d, "bought")
	if buy.left then
		-- only part of it bought: the rest stays in the list, the next click checks it again
		d.count, d.profit = buy.left.count, buy.left.profit
	else
		RemoveDeal(d)
	end
	buy.chain = true
	ns.Gone(L["Bought."])
end

-- An item purchase the auction house refused ("Internal auction error" and the like).
ns.AUCTION_ERRORS = {}
-- "Internal auction error" is left out: Forever's auction house sends it with purchases that
-- go through. It counts only if no confirmation follows within 2 seconds (Tick).
for _, key in ipairs({ "ERR_ITEM_NOT_FOUND", "ERR_AUCTION_HIGHER_BID", "ERR_AUCTION_MIN_BID",
	"ERR_AUCTION_BID_OWN", "ERR_NOT_ENOUGH_MONEY" }) do
	if _G[key] then ns.AUCTION_ERRORS[_G[key]] = true end
end
function handlers.UI_ERROR_MESSAGE(_, msg)
	if issecretvalue and issecretvalue(msg) then return end
	if not msg then return end
	if ns.deTarget and ERR_CANT_BE_DISENCHANTED and msg == ERR_CANT_BE_DISENCHANTED then
		if GetTime() - ns.deTarget.at <= 2 and db then
			db.noDE = db.noDE or {}
			db.noDE[ns.deTarget.id] = true
		end
		ns.deTarget = nil
		if not ns.ahOpen and ns.events then pcall(ns.events.UnregisterEvent, ns.events, "UI_ERROR_MESSAGE") end
		return
	end
	if buy.state ~= "bought" then return end
	if msg == ERR_AUCTION_DATABASE_ERROR then
		buy.dbErrorAt = buy.dbErrorAt or GetTime()
		ns.Log("internal auction error after bid %s", tostring(buy.auctionID))
	elseif ns.AUCTION_ERRORS[msg] then
		ns.PurchaseFailed(msg)
	end
end

-- the auction house's own error channel (the red message in its window)
function handlers.AUCTION_HOUSE_SHOW_ERROR(err)
	ns.Log("AH error %s", tostring(err))
	local dbError = Enum and Enum.AuctionHouseError and Enum.AuctionHouseError.DatabaseError or 10
	if buy.state ~= "bought" then return end
	if err == dbError then
		buy.dbErrorAt = buy.dbErrorAt or GetTime()
	else
		-- any other auction house error after our bid (e.g. 4: the auction is gone): next auction at once
		ns.PurchaseFailed(("auction house error %s"):format(tostring(err)))
	end
end

function handlers.COMMODITY_PURCHASE_FAILED()
	ns.Log("commodity purchase failed")
	if buy.state == "confirming" or buy.state == "quoting" then ns.ResetBuy(L["Purchase failed."]) end
end

-- Finds changed in the last two seconds are saved before the game writes the saved variables.
function handlers.PLAYER_LOGOUT()
	ns.FlushFinds()
end

-- the mailbox was visited: purchases in the mail no longer count as taken bag slots
function handlers.MAIL_CLOSED()
	ns.mailSlots = 0
end

local events = CreateFrame("Frame")
ns.events = events
for event in pairs(handlers) do
	if not ns.AH_EVENTS[event] then
		pcall(events.RegisterEvent, events, event)
	end
end
function ns.SetAHEvents(on)
	for event in pairs(ns.AH_EVENTS) do
		if on then
			pcall(events.RegisterEvent, events, event)
		elseif event ~= "UI_ERROR_MESSAGE" or not ns.deTarget then
			pcall(events.UnregisterEvent, events, event)
		end
	end
end
function ns.WatchDeError()
	pcall(events.RegisterEvent, events, "UI_ERROR_MESSAGE")
	if C_Timer and C_Timer.After then
		C_Timer.After(2.1, function()
			if ns.deTarget and GetTime() - ns.deTarget.at >= 2 then
				ns.deTarget = nil
				if not ns.ahOpen then pcall(events.UnregisterEvent, events, "UI_ERROR_MESSAGE") end
			end
		end)
	end
end
events:SetScript("OnEvent", function(_, event, ...)
	local handler = handlers[event]
	if handler then ns.Timed(event, handler, ...) end
end)

---------------------------------------------------------------------------
-- Key binding and /vf (also /vfloor, /vendorfloor)
---------------------------------------------------------------------------

BINDING_HEADER_VENDORFLOOR = "VendorFloor"
BINDING_NAME_VENDORFLOOR_BUYNEXT = L["Main button (buy, post, cancel)"]
BINDING_NAME_VENDORFLOOR_SIDE = L["Next side (Snipe, Buy, Sell)"]
BINDING_NAME_VENDORFLOOR_SIDE_BUY = L["Show the Buy side"]
BINDING_NAME_VENDORFLOOR_SIDE_PROFIT = L["Show the Snipe page"]
BINDING_NAME_VENDORFLOOR_SIDE_SELL = L["Show the Sell side"]

local function Help()
	Print(L["VendorFloor %s: everything is in the auction house tab and its menu."]:format(ns.VERSION))
	for _, line in ipairs({
		L["/vf – show or hide VendorFloor at the auction house"],
		L["/vf click – click the main button on screen: buy, post, cancel (also a key binding)"],
		L["/vf menu – settings, lists and tools (also /vf settings)"],
	}) do
		DEFAULT_CHAT_FRAME:AddMessage("  " .. line)
	end
end

-- Every /vf debug command (round 5, Ben: the chat lines could not be copied): its lines go to
-- VendorFloorDB.debugLog (the last DEBUG_MAX lines, with the time) and into a copyable window
-- (Lists.lua ns.ShowCopy: Ctrl+A, Ctrl+C); the chat gets one line.
local DEBUG_MAX = 500
function ns.DebugCapture(title, fn)
	local lines, orig = {}, ns.Print
	ns.Print = function(msg) lines[#lines + 1] = tostring(msg) end
	local ok, err = pcall(fn)
	ns.Print = orig
	if not ok then lines[#lines + 1] = "error: " .. tostring(err) end
	local log = type(db.debugLog) == "table" and db.debugLog or {}
	local stamp = date and date("%H:%M:%S") or ""
	log[#log + 1] = stamp .. " /vf " .. title
	for _, line in ipairs(lines) do log[#log + 1] = stamp .. " " .. line end
	if #log > DEBUG_MAX then
		local keep = {}
		for i = #log - DEBUG_MAX + 1, #log do keep[#keep + 1] = log[i] end
		log = keep
	end
	db.debugLog = log
	ns.debugLast = { title = title, lines = lines }
	if ns.ShowCopy then ns.ShowCopy("VendorFloor /vf " .. title, table.concat(lines, "\n")) end
	local first = (lines[1] or title):gsub("\n.*", "")
	if #first > 90 then first = first:sub(1, 87) .. "..." end
	;(orig or Print)(("%s (%d lines, full output in the window; /vf debug log shows the saved log)"):format(first, #lines))
	return lines
end

-- /vf debug log: the saved debug lines of this and earlier sessions in the copy window.
function ns.ShowDebugLog()
	local log = type(db.debugLog) == "table" and db.debugLog or {}
	if ns.ShowCopy then ns.ShowCopy("VendorFloor debug log", log[1] and table.concat(log, "\n") or "No debug output yet. Type /vf debug dps or /vf debug waylaid.") end
end

-- /vf debug: the state of the scans and the query sending.
local function DebugState()
	ns.Print(("scan.active=%s round=%d seen=%d queue=%d checkTotal=%s buy.state=%s purpose=%s pending=%s throttleReady=%s full.active=%s phase=%s nextAt=%s ah=%s"):format(
		tostring(scan.active), scan.round or 0, scan.seen or 0, #queue, tostring(scan.checkTotal), tostring(buy.state),
		tostring(buy.purpose), tostring(ns.pendingSend ~= nil), tostring(AH.IsThrottledMessageSystemReady()),
		tostring(full.active), tostring(full.phase), tostring(scan.nextAt and floor(scan.nextAt - GetTime())), tostring(ns.ahOpen)))
	-- waiting: only while a full scan runs ("-" after it ended or the auction house closed)
	ns.Print(("full: sends=%s waiting=%s replicate=%s lastFull=%ss ago"):format(tostring(full.sends),
		full.active and full.t0 and (floor(GetTime() - full.t0) .. "s") or "-", tostring(AH.GetNumReplicateItems and AH.GetNumReplicateItems()),
		tostring(db.lastFull and time() - db.lastFull)))
	local t = ns.fullTimes
	if t and t[1] then
		ns.Print("full, seconds after the click: " .. table.concat(t, ", ") .. (full.active and (", now %.1f"):format(GetTime() - (full.began or GetTime())) or ""))
	end
	-- the last searches of the Buy side: seconds after the click
	for _, s in ipairs(ns.shop and ns.shop.times or {}) do ns.Print("search: " .. table.concat(s, ", ")) end
	-- the last tries, also those before a /reload
	local log = type(db.fullLog) == "table" and db.fullLog or {}
	for i = max(#log - 14, 1), #log do ns.Print("full log: " .. log[i]) end
	for _, line in ipairs(ns.Sources.Lines()) do ns.Print(line) end
	-- where the time of the rounds goes, and VendorFloor's own slow moments
	for name, lines in pairs({ round = db.roundLog, slow = db.slowLog }) do
		for i = max(#lines - 19, 1), #lines do ns.Print(name .. ": " .. lines[i]) end
	end
end

SLASH_VENDORFLOOR1 = "/vf"
SLASH_VENDORFLOOR2 = "/vfloor"
SLASH_VENDORFLOOR3 = "/vendorfloor"
SlashCmdList.VENDORFLOOR = function(msg)
	local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
	_G.LibStub("BencepoUI-1.0"):Trail("VendorFloor", "/vf " .. (msg or ""))
	local num, money = tonumber(arg), ParseMoney(arg)
	if cmd == "profit" and money then
		local mode = ns.MinMode() or "vendor"
		ns.SetMin(mode, mode == "vendor" and "net" or "unit", money)
		if mode == "vendor" then
			Print(L["Minimum profit per find: %s"]:format(Money(ns.GetMin(mode, "net"))))
		else
			Print(L["Minimum profit per unit: %s"]:format(Money(ns.GetMin(mode, "unit"))))
		end
	elseif cmd == "interval" and num then
		db.interval = max(floor(num), 0)
		Print(L["Pause between rounds: %d seconds"]:format(db.interval))
	elseif cmd == "sound" then
		db.sound = not db.sound
		Print(L["Alert sound: %s"]:format(db.sound and L["on"] or L["off"]))
	elseif cmd == "click" or cmd == "buy" then
		VendorFloor_BuyNext()
	elseif cmd == "ignore" and arg == "clear" then
		wipe(db.ignore)
		Print(L["Ignore list cleared."])
	elseif cmd == "ignore" then
		local names = {}
		for id, name in pairs(db.ignore) do names[#names + 1] = type(name) == "string" and name or tostring(id) end
		table.sort(names)
		Print(#names > 0 and L["Ignore list: %s"]:format(table.concat(names, ", ")) or L["The ignore list is empty."])
	elseif cmd == "stats" then
		Print(ns.TotalLine())
	elseif cmd == "flash" then
		db.flash = not db.flash
		Print(L["Taskbar flash: %s"]:format(db.flash and L["on"] or L["off"]))
	elseif cmd == "craft" then
		ns.PrintCraft()
	elseif cmd == "today" then
		ns.ToggleToday()
	elseif cmd == "sales" then
		ns.PrintSales()
	elseif cmd == "de" and arg == "debug" then
		db.deDebug = not db.deDebug
		Print("disenchant debug: " .. (db.deDebug and "on" or "off"))
	elseif cmd == "de" then
		for _, line in ipairs(ns.DeLines(15)) do Print(line) end
	elseif cmd == "pricetest" then -- (Sell.lua M.Arm)
		if arg == "on" or arg == "off" then db.priceTest = arg == "on" and (db.priceTest or time()) or nil end
		if not db.priceTest then return Print("price test: off (/vf pricetest on)") end
		Print("price test since " .. date("%d.%m. %H:%M", db.priceTest) .. " (/vf pricetest off)")
		for arm, t in pairs(ns.SellMarket.TestResult()) do
			Print(("%s: %d ended, %d sold (%.0f%%), %.0fs per post"):format(arm == "hold" and "price kept" or "10% cheaper",
				t[1], t[2], t[1] > 0 and t[2] / t[1] * 100 or 0, t[1] > 0 and t[3] / t[1] / 100 or 0))
		end
	elseif cmd == "quick" then
		if not StartQuick() then Print(L["A quick round needs at least 5 items that were worth buying before."]) end
	elseif cmd == "debug" and arg == "log" then
		ns.ShowDebugLog()
	elseif cmd == "debug" and arg == "dps" then
		ns.DebugCapture("debug dps", function() if ns.ShopDebugDps then ns.ShopDebugDps() end end)
	elseif cmd == "debug" and arg == "waylaid" then
		ns.DebugCapture("debug waylaid", function() if ns.Waylaid and ns.Waylaid.Debug then ns.Waylaid.Debug() end end)
	elseif cmd == "debug" then
		ns.DebugCapture("debug", DebugState)
	elseif cmd == "minimap" then
		Print(ns.ToggleMinimap() and L["Minimap button shown."] or L["Minimap button hidden."])
	elseif cmd == "full" then
		ns.StartFull()
	elseif cmd == "forget" then
		ns.ForgetPurchases()
		Print(L["Tracked purchases cleared."])
	elseif cmd == "reset" then
		db.point, db.soloPoint = nil, nil
		local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
		if UI and UI.AHReset then UI:AHReset() end
		if ns.ui and ns.ui:IsShown() then PlaceWindow() end
		Print(L["Window position reset."])
	elseif cmd == "menu" or cmd == "options" or cmd == "settings" or cmd == "config" then
		ns.ToggleSettings()
	elseif cmd == "" or cmd == "show" then
		if not ns.ahOpen then
			Print(L["The auction house must be open."])
		elseif ns.ui and ns.ui:IsShown() then
			if ns.ui.embedded then
				db.hidden = true
				if AuctionHouseFrameBuyTab then AuctionHouseFrameBuyTab:Click() else ns.ui:Hide() end
			else
				db.hidden = true
				ns.ui:Hide()
			end
		else
			db.hidden = false
			ShowWindow()
		end
	else
		Help()
	end
end

-- For the automated tests (tests/*_spec.lua, run with busted outside the game); unused in the game.
ns.test = {
	Init = function() handlers.ADDON_LOADED(ADDON) end,
	StartQuick = function() return StartQuick() end,
	ParseMoney = ParseMoney, ListingMedian = function(a) return ListingQuantile(a, 0.5) end, ListingLow = ListingLow, Worth = Worth,
	Shown = Shown, ItemID = ItemID, AddLearned = AddLearned, ClearCache = function() wipe(matCache) end,
	IsDisenchantCast = IsDisenchantCast, StartFull = function() ns.StartFull() end, NextRound = function() ns.NextRound() end,
	FullTick = FullTick, Full = function() return full end, Scan = function() return scan end, handlers = handlers,
	SetUI = function(u) ns.ui = u end, FinishFull = function(failed) FinishFull(failed) end,
	Deals = function() return order end, Fits = function(...) return ns.Fits(...) end,
	Buy = function() return buy end, StartScan = function() ns.StartScan() end, FinishScan = function() FinishScan() end,
	StartCraftScan = function() return ns.StartCraftScan() end, Craft = function() return craft end,
	Tick = ns.Tick, CommodityOffer = CommodityOffer, AddDeal = function(d) Confirm(d, true) end,
	ClearSent = function() ns.pendingSend, ns.sentAt = nil, nil end,
	CraftTick = function(now) CraftTick(now) end,
}
