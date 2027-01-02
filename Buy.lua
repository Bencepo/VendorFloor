-- VendorFloor: Checking and buying a find: real auctions, offers, quotes, purchases.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local AH = C_AuctionHouse
local floor, min = math.floor, math.min
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)
-- from Core.lua
local CommodityReady, L, Money, Print, SORTS, Send = ns.CommodityReady, ns.L, ns.Money, ns.Print, ns.SORTS, ns.Send
local SetStatus, Shown, View, buy, craft, deals = ns.BuyStatus, ns.Shown, ns.View, ns.buy, ns.craft, ns.deals
local full, keyStyle, noOffer, pendingBuys, queue, queued = ns.full, ns.keyStyle, ns.noOffer, ns.pendingBuys, ns.queue, ns.queued
local order, scan, triedBids = ns.order, ns.scan, ns.triedBids
-- from Finds.lua
local Confirm, DealKey, RemoveDeal, SaveFinds = ns.Confirm, ns.DealKey, ns.RemoveDeal, ns.SaveFinds
local SortDeals, VendorPrice = ns.SortDeals, ns.VendorPrice
-- from Scan.lua
local RoundDone = ns.RoundDone

---------------------------------------------------------------------------
-- Checking and buying: read the item's real auctions first
---------------------------------------------------------------------------

local function CancelQuote()
	if AH.CancelCommoditiesPurchase then pcall(AH.CancelCommoditiesPurchase) end
end

ns.ResetBuy = function(msg)
	wipe(buy)
	if msg then SetStatus(msg) end
	-- after buying, scanning goes on almost at once
	if db.loop and ns.ahOpen and ns.ui and ns.ui:IsShown() and not queue[1] then scan.nextAt = GetTime() + min(db.interval or 1, 1) end
	ns.FindsChanged()
end

-- purpose "buy": the find was clicked and is to be bought.
-- purpose "check": the round checks whether the find is real.
ns.Verify = function(d, purpose)
	if not ns.ahOpen then return end
	-- a browse paused for urgent checks goes on afterwards (ns.UrgentNext); any other is stopped
	if scan.active and not scan.paused then ns.StopScan() end
	purpose = purpose or "buy"
	if purpose == "buy" then
		scan.nextAt, queued[d.k] = nil, nil
		ns.Unqueue(d, true)
	end
	-- gear from full scans: use the key that worked for this item before
	if d.plainKey and not d.triedPlain and keyStyle[d.id] == "plain" then
		d.key, d.triedPlain = d.plainKey, true
	end
	local chain = buy.chain
	-- a big find shown at once stays one while more of it is bought (BigFind.lua)
	local big = purpose == "buy" and buy.big and buy.deal == d or nil
	wipe(buy)
	buy.state, buy.deal, buy.t, buy.purpose, buy.chain = "verifying", d, GetTime(), purpose, purpose == "buy" and chain or nil
	buy.big = big
	ns.tries = 0
	ns.Log("search %s (%s, key %s:%s:%s)", tostring(d.name), purpose, tostring(d.key and d.key.itemID), tostring(d.key and d.key.itemLevel), tostring(d.key and d.key.itemSuffix))
	Send(function() AH.SendSearchQuery(d.key, SORTS, true) end)
	if purpose == "check" then
		ns.RoundNote("check")
		SetStatus(L["Checking: %s (%d left)"]:format(d.link or d.name or "?", #queue))
		ns.UpdateProgress()
	else
		SetStatus(L["Checking %s …"]:format(d.link or d.name or "?"))
		ns.FindsChanged()
	end
end

-- A check the round makes by itself, under way: it gives way to the player. Not a purchase.
function ns.CheckYields()
	return buy.state == "verifying" and buy.purpose == "check" and buy.deal ~= nil
end

-- Puts that check back in front of the queue, so the auction house is free at once.
function ns.YieldCheck()
	if not ns.CheckYields() then return false end
	table.insert(queue, 1, buy.deal)
	wipe(buy)
	ns.pendingSend, ns.sentAt = nil, nil
	return true
end

function ns.PumpCheck()
	-- an item is open on the Buy side: its purchase comes first (Search.lua S.Quiet)
	if ns.shop and ns.shop.Quiet and ns.shop.Quiet() then return false end
	if ns.pumpingCheck or not ns.ahOpen or buy.state or scan.active or full.active or craft.active then return false end
	ns.pumpingCheck = true
	local started, popped = false, false
	while queue[1] do
		-- a big candidate first, the biggest of them (BigFind.lua), else the queue's order
		local d = ns.TakeBig and ns.TakeBig(queue) or table.remove(queue, 1)
		popped = true
		if not d.dropped then
			scan.checked = (scan.checked or 0) + 1
			ns.Verify(d, "check")
			started = true
			break
		end
	end
	ns.pumpingCheck = false
	if popped and not started and not queue[1] and not scan.active then
		RoundDone()
		ns.FindsChanged()
	end
	return started
end

-- Result of a check: with real offers into the list, without them out of it.
-- offer: { unit = cheapest unit price, count = units below vendor price, profit = total profit }
local function FinishCheck(d, offer)
	if offer == false then
		-- no answer: try once more at the end of the queue, keep what is already listed
		-- An item search without any auctions left sends no answer at all; after the second
		-- silent check the find counts as gone and is skipped like one without a buyout.
		d.retries = (d.retries or 0) + 1
		if d.retries <= 1 then
			queue[#queue + 1] = d
		else
			d.retries = nil
			if d.browsePrice then noOffer[d.k] = { price = d.browsePrice, at = GetTime() } end
			queued[d.k] = nil
		end
		wipe(buy)
		if scan.paused then
			ns.UrgentNext()
			return
		end
		if not queue[1] and not scan.active then
			RoundDone()
			ns.FindsChanged()
		else
			ns.UpdateProgress()
			ns.PumpCheck()
		end
		return
	end
	d.retries = nil
	local changed = false
	if offer then
		noOffer[d.k] = nil
		d.checkedAt = GetTime()
		if scan.quick == 1 then scan.quickHits = (scan.quickHits or 0) + 1 end
		d.price, d.count, d.profit = offer.unit, offer.count, offer.profit
		Confirm(d)
		SortDeals()
		SaveFinds()
		changed = true
		-- a big find is shown at once and the round waits for the player (BigFind.lua)
		if ns.PresentBig and ns.PresentBig(d) then
			queued[d.k] = nil
			return
		end
	else
		if d.browsePrice then noOffer[d.k] = { price = d.browsePrice, at = GetTime() } end
		if not deals[d.k] then ns.RoundNote("lost") end
		if deals[d.k] then
			ns.LearnFind(d, "gone")
			ns.FindGone(d)
			RemoveDeal(d)
			changed = true
		end
	end
	queued[d.k] = nil
	wipe(buy)
	if scan.paused then
		-- urgent check while the browse is paused: a real find is buyable now (the refresh
		-- enables the button and plays the ready sound), then the next urgent check or resume
		if changed then ns.FindsChanged() end
		ns.UrgentNext()
		return
	end
	if not queue[1] and not scan.active then
		RoundDone()
		ns.FindsChanged()
	else
		if changed then ns.FindsChanged() else ns.UpdateProgress() end
		ns.PumpCheck()
	end
end

-- Stackable goods (one price per unit): how many units lie below the vendor price?
-- limit: the gold that may be spent (nil: no limit, for the check).
local function CommodityOffer(d, limit)
	local count, cost, first = 0, 0, nil
	for i = 1, (AH.GetNumCommoditySearchResults and AH.GetNumCommoditySearchResults(d.id) or 0) do
		local info = AH.GetCommoditySearchResultInfo(d.id, i)
		if not info or not info.unitPrice or not ns.Fits(d, d.vendor, info.unitPrice) then break end
		local n = (info.quantity or 0) - (info.numOwnerItems or 0)
		if limit then n = min(n, floor((limit - cost) / info.unitPrice)) end
		-- units per purchase (settings): only when buying, the check counts everything there
		if limit and (db.maxUnits or 0) > 0 then n = min(n, db.maxUnits - count) end
		if n > 0 then
			first = first or info.unitPrice
			count, cost = count + n, cost + n * info.unitPrice
		end
	end
	if count <= 0 then return nil end
	return { unit = first, count = count, cost = cost, profit = count * d.vendor - cost }
end

-- Single items: all auctions with a buyout below the vendor price.
-- Bid-only auctions (buyoutAmount 0) are left out. best: the cheapest of them per unit.
-- rows: the results, read once for everyone (500 auctions read three times were 25 ms at each purchase, Jan 2).
local function ResultRows(key)
	local rows = {}
	for i = 1, AH.GetNumItemSearchResults(key) do rows[i] = AH.GetItemSearchResultInfo(key, i) or false end
	return rows
end

local function ItemOffer(d, rows)
	if d.mode == "group" then return ns.SnipeGroups.Offer(d, rows) end
	local best, count, profit = nil, 0, 0
	local cap = ns.PriceCap()
	local worth = {} -- merchant price by link: equal auctions share it
	for _, info in ipairs(rows) do
		if info and info.auctionID and info.buyoutAmount and info.buyoutAmount > 0 and not info.containsOwnerItem
			and not triedBids[info.auctionID] then
			-- Forever groups equal auctions of an item into one row (round 18): listed = the units of
			-- all of them, quantity = what one purchase brings. Every auction at this price counts, so
			-- after a purchase the find stays and the next click buys the next one (Ben, Dec 25: it
			-- bought one of several at the same price and moved on).
			local unit, listed, quantity = ns.ItemResultUnit(info.itemLink or d.id, info.buyoutAmount, info.quantity)
			-- each auction against its own vendor price
			local link = info.itemLink
			if link and worth[link] == nil then worth[link] = VendorPrice(link) or false end
			local vendor = link and worth[link] or d.vendor
			if vendor and listed > 0 and ns.Fits(d, vendor, unit) then
				count, profit = count + listed, profit + (vendor - unit) * listed
				-- with a max price per purchase, an auction within it beats a cheaper one above it
				local within = not cap or info.buyoutAmount <= cap
				local bestWithin = best and (not cap or best.buyout <= cap)
				if not best or (within and not bestWithin) or (within == bestWithin and unit < best.unit) then
					best = { auctionID = info.auctionID, buyout = info.buyoutAmount, quantity = quantity,
						unit = unit, vendor = vendor, link = info.itemLink, grouped = listed > quantity }
				end
			end
		end
	end
	if not best then return nil end
	return { unit = best.unit, count = count, profit = profit, best = best }
end

-- What stands in the status line when an item is ready for the click.
local function ReadyText(d, b)
	if d.mode == "group" then
		return L["%s for %s, sells at about %s."]:format(b.link or d.link or d.name, Money(b.buyout), Money(d.c.price))
	end
	return L["%s ×%d for %s, vendor pays %s."]:format(b.link or d.link or d.name, b.quantity, Money(b.buyout), Money(b.vendor * b.quantity))
end

-- The complete list of a checked item is a fresh price for it, like in a full scan.
local function RecordCommodityPrices(d)
	if not ns.RecordListing then return end
	local a = {}
	for i = 1, (AH.GetNumCommoditySearchResults and AH.GetNumCommoditySearchResults(d.id) or 0) do
		local info = AH.GetCommoditySearchResultInfo(d.id, i)
		if info and info.unitPrice and info.quantity then
			a[#a + 1] = { info.unitPrice, info.quantity, ns.OwnUnits(info) >= info.quantity or nil }
		end
	end
	ns.RecordListing(d.pk or (d.key and DealKey(d.key)) or d.id, a)
end

local function RecordItemPrices(d, rows)
	if not ns.RecordListing then return end
	local a = {}
	local mine = ns.OwnInResults and ns.OwnInResults(d.key, nil, rows) or {}
	for i, info in ipairs(rows) do
		if i == 1 and info and info.itemLink and ns.Variants then ns.Variants.Learn(d.key, info.itemLink) end
		if info and info.buyoutAmount and info.buyoutAmount > 0 then
			local unit, q = ns.ItemResultUnit(info.itemLink or d.id, info.buyoutAmount, info.quantity)
			a[#a + 1] = { unit, q, (info.containsOwnerItem or (mine[i] or 0) >= (info.quantity or 1)) or nil }
		end
	end
	ns.RecordListing(d.pk or (d.key and DealKey(d.key)) or d.id, a)
end

local function ReadCommodity()
	local d = buy.deal
	pcall(RecordCommodityPrices, d)
	if buy.purpose == "check" then
		FinishCheck(d, CommodityOffer(d))
		return
	end
	local limit, cap = ns.Budget(GetMoney()), ns.PriceCap()
	if cap then limit = min(limit, cap) end
	local offer = CommodityOffer(d, limit)
	if not offer then
		local any = CommodityOffer(d)
		if any then
			-- still there, only not affordable: the find stays, scanning goes on
			d.price, d.count, d.profit = any.unit, any.count, any.profit
			if cap and any.unit > cap then
				ns.ResetBuy(L["%s costs %s per unit, above your max price per purchase. Scanning goes on."]:format(d.link or d.name, Money(any.unit)))
				return
			end
			ns.ResetBuy(L["Not enough gold for %s (%s per unit). Scanning goes on."]:format(d.link or d.name, Money(any.unit)))
			return
		end
		if not buy.chain then ns.LearnFind(d, "gone") end
		ns.FindGone(d)
		RemoveDeal(d)
		ns.Gone(L["Nothing below vendor price any more."])
		return
	end
	d.askedAgain = nil
	-- units below the price that this purchase leaves (units per purchase, spending limit)
	local all = CommodityOffer(d)
	buy.left = all and all.count > offer.count and { count = all.count - offer.count, profit = all.profit - offer.profit } or nil
	buy.state, buy.qty, buy.cost = "commodity_ready", offer.count, offer.cost
	SetStatus(L["%d× %s below vendor price, profit about %s."]:format(offer.count, d.link or d.name, Money(offer.profit)))
	ns.FindsChanged()
end

local function ReadItem()
	local d = buy.deal
	local rows = ResultRows(d.key)
	pcall(RecordItemPrices, d, rows)
	local offer = ItemOffer(d, rows)
	-- the cheapest auction of a check is kept: a click within a few seconds buys it at once
	if offer then d.best, d.bestAt = offer.best, GetTime() else d.best = nil end
	if buy.purpose == "check" then
		FinishCheck(d, offer)
		return
	end
	if not offer then
		if d.plainKey and not d.triedPlain then
			-- the full scan built this key from the item link; the plain item key may be the one in use
			d.key, d.triedPlain = d.plainKey, true
			ns.Verify(d, "buy")
			return
		end
		if not buy.chain then ns.LearnFind(d, "gone") end
		ns.FindGone(d)
		RemoveDeal(d)
		ns.Gone(L["Nothing below vendor price any more."])
		return
	end
	d.askedAgain, d.mine = nil, nil
	local best = offer.best
	ns.Log("offer %s: auction %s, %s for %d", tostring(d.name), tostring(best.auctionID), tostring(best.buyout), best.quantity)
	if d.triedPlain and d.plainKey then keyStyle[d.id] = "plain" end
	d.price, d.count, d.profit = offer.unit, offer.count, offer.profit
	if ns.Budget(GetMoney()) < best.buyout then
		-- not affordable: the find stays, and nothing waits for a click that cannot buy
		ns.ResetBuy(L["Not enough gold for %s (%s). Scanning goes on."]:format(best.link or d.link or d.name, Money(best.buyout)))
		return
	end
	if ns.OverCap(d) then
		-- every auction left costs more than the max price per purchase: hidden, scanning goes on
		ns.ResetBuy(L["%s costs %s, above your max price per purchase. Scanning goes on."]:format(best.link or d.link or d.name, Money(best.buyout)))
		return
	end
	buy.state = "item_ready"
	buy.auctionID, buy.buyout, buy.qty, buy.vendor, buy.link = best.auctionID, best.buyout, best.quantity, best.vendor, best.link
	buy.grouped = best.grouped
	SetStatus(ReadyText(d, best))
	ns.FindsChanged()
end

-- Does the auction house already hold the results of the last query for this find?
-- It sends no event for results it had before, so they are read without one.
ns.ResultsReady = function(d)
	if not d then return false end
	if d.commodity then
		return CommodityReady(d.id)
	end
	return AH.HasSearchResults(d.key) and (AH.HasFullItemSearchResults(d.key) or (AH.GetItemSearchResultsQuantity(d.key) or 0) > 0)
end

ns.ReadResults = function()
	if buy.deal and buy.deal.commodity then ReadCommodity() else ReadItem() end
end

-- The buy button and the key binding. Runs only on a click or key press.
local function Action()
	local state = buy.state
	if not state then
		if ns.selected then ns.Verify(ns.selected) end
		return
	end
	local d = buy.deal
	if state == "item_ready" then
		if GetMoney() < buy.buyout then
			ns.ResetBuy(L["Not enough gold."])
			return
		end
		local stop = ns.Guard(buy.buyout, 1)
		if stop then
			ns.ResetBuy(stop)
			return
		end
		ns.Log("PlaceBid %s @ %s (%s)", tostring(buy.auctionID), tostring(buy.buyout), tostring(d.name))
		ns.ExpectDbError()
		local gold, bid = GetMoney(), buy.auctionID
		AH.PlaceBid(buy.auctionID, buy.buyout)
		-- an auction is bid on once: if it is still listed afterwards, the purchase failed
		-- ("Internal auction error") and the next check moves on instead of offering it again
		triedBids[buy.auctionID] = true
		-- bids never confirmed (refused or failed) are let go after two minutes
		for id, p in pairs(pendingBuys) do
			if GetTime() - p.at > 120 then pendingBuys[id] = nil end
		end
		pendingBuys[buy.auctionID] = { id = d.id, link = buy.link or d.link or d.name, qty = buy.qty, cost = buy.buyout, value = buy.vendor * buy.qty,
			name = d.name, at = GetTime(), mode = d.mode or "vendor", key = d.key, gold = gold, deal = d, c = d.c }
		C_Timer.After(ns.SETTLE, function() ns.SettleBid(bid) end)
		if d.mode == "group" then
			Print(L["Purchase sent: %s for %s (sells at about %s)."]:format(buy.link or d.link or d.name, Money(buy.buyout), Money(d.c.price)))
		else
			Print(L["Purchase sent: %s ×%d for %s (vendor pays %s)."]:format(buy.link or d.link or d.name, buy.qty,
				Money(buy.buyout), Money(buy.vendor * buy.qty)))
		end
		buy.state, buy.t, buy.chain, buy.confirmed, buy.dbErrorAt = "bought", GetTime(), true, nil, nil
		d.mine = true -- gone after this: bought by you, not missed (Snipe.lua ns.FindGone)
	elseif state == "commodity_ready" then
		local stop = ns.Guard(buy.cost or 0, ns.SlotsFor(d.id, buy.qty))
		if stop then
			ns.ResetBuy(stop)
			return
		end
		if AH.StartCommoditiesPurchase then AH.StartCommoditiesPurchase(d.id, buy.qty) end
		buy.state, buy.t = "quoting", GetTime()
	elseif state == "quote_ok" then
		if GetMoney() < (buy.total or 0) then
			CancelQuote()
			ns.ResetBuy(L["Not enough gold."])
			return
		end
		local stop = ns.Guard(buy.total or 0, ns.SlotsFor(d.id, buy.qty))
		if stop then
			CancelQuote()
			ns.ResetBuy(stop)
			return
		end
		if AH.ConfirmCommoditiesPurchase then AH.ConfirmCommoditiesPurchase(d.id, buy.qty) end
		buy.state, buy.t = "confirming", GetTime()
	end
	ns.FindsChanged()
end

local BUSY = { quoting = true, confirming = true, bought = true, failed = true }

-- Hot deals: a find checked a few seconds ago is bought on the button's first click, without a new
-- search. The auction keeps its buyout, so the price cannot have risen; should it be sold
-- by now, the next auction of the item is tried (PurchaseFailed).
-- Stackable goods the same way (Ben, Dec 30: "do we need Check at all?"): the click asks for the quote of what the
-- check counted. The quote names today's price, one above the vendor's is refused (VendorFloor.lua), so an old
-- count can only cost a second search. age: how old the check may be; the button says "Buy" (QUICK), a row only gets
-- an item ready (HOT).
local QUICK, HOT = 120, 15

-- What a click on the button does with a find: "item" or "commodity", units, copper; nil: it needs a search first.
function ns.QuickBuy(d, age)
	age = age or QUICK
	if not d.commodity then
		local b = d.best
		if not b or not d.bestAt or GetTime() - d.bestAt > age or triedBids[b.auctionID] then return nil end
		return "item", b.quantity, b.buyout
	end
	local n = d.count or 0
	if n <= 0 or not d.vendor or not d.profit or not d.checkedAt or GetTime() - d.checkedAt > age then return nil end
	local cost = n * d.vendor - d.profit
	local cap = ns.PriceCap()
	-- limits (gold, max price, units per purchase) need the price ladder of a fresh search
	if cost <= 0 or cost > ns.Budget(GetMoney()) or cap and cost > cap or (db.maxUnits or 0) > 0 and n > db.maxUnits then return nil end
	return "commodity", n, cost
end

-- The mouse on the buy button of a find that can be bought: the round's next query waits up to HOVER seconds, so the
-- auction house is free for the click.
local HOVER = 6
function ns.BuyHover(on) ns.buyHoverAt = on and GetTime() or nil end
function ns.BuyFirst()
	local at = ns.buyHoverAt
	if not at or GetTime() - at > HOVER or not ns.ahOpen or buy.state == "verifying" and buy.purpose == "buy" then return false end
	local d = ns.Snipe and ns.Snipe.shown
	return d ~= nil and deals[d.k] ~= nil and ns.QuickBuy(d) ~= nil
end

local function QuoteNow(d, qty, cost)
	if not (AH.IsThrottledMessageSystemReady and AH.IsThrottledMessageSystemReady()) then return false end
	if scan.active and not scan.paused then ns.StopScan() end
	scan.nextAt, queued[d.k] = nil, nil
	ns.Unqueue(d, true)
	wipe(buy)
	buy.state, buy.deal, buy.t, buy.purpose = "commodity_ready", d, GetTime(), "buy"
	buy.qty, buy.cost, buy.quick = qty, cost, true
	ns.Log("quote at once %s (checked %.1fs ago)", tostring(d.name), GetTime() - d.checkedAt)
	Action()
	return buy.state == "quoting"
end

-- An item checked a moment ago, ready to buy without a new search. Never a purchase by itself: only the button (or key)
-- buys, while it says so (2.1.2: a click on a row bought at once, a player only wanted to look at it).
local function MakeReady(d, age)
	if ns.QuickBuy(d, age) ~= "item" then return false end
	local b = d.best
	wipe(buy)
	buy.state, buy.deal, buy.t, buy.purpose = "item_ready", d, GetTime(), "buy"
	buy.auctionID, buy.buyout, buy.qty, buy.vendor, buy.link = b.auctionID, b.buyout, b.quantity, b.vendor, b.link
	buy.grouped = b.grouped
	ns.Log("ready at once %s (checked %.1fs ago)", tostring(d.name), GetTime() - d.bestAt)
	SetStatus(ReadyText(d, b))
	ns.FindsChanged()
	return true
end

-- What the gold button's click does with a find checked a while ago, just as its text says (ns.BuyButtonState).
local function BuyNow(d)
	local kind, qty, cost = ns.QuickBuy(d, QUICK)
	if kind == "commodity" then return QuoteNow(d, qty, cost) end
	if not (kind and MakeReady(d, QUICK)) then return false end
	Action()
	return buy.state == "bought"
end

-- Picks a find and gets it ready to buy. It buys only with button set: a press of the button (or key) that says "Buy".
local function Select(d, button)
	local state = buy.state
	if BUSY[state] or (state == "verifying" and buy.purpose == "buy") then return end
	if state == "quote_ok" then CancelQuote() end
	if buy.purpose == "check" and buy.deal then
		-- interrupt the round's check: that find is checked again afterwards
		if scan.paused and scan.urgent and buy.deal ~= d then
			table.insert(scan.urgent, 1, buy.deal)
		end
		table.insert(queue, 1, buy.deal)
		ns.pendingSend, ns.sentAt = nil, nil
	end
	local done
	if state ~= "quote_ok" then
		if button then done = BuyNow(d) else done = MakeReady(d, HOT) end
	end
	if done then
		ns.selected = d
		return
	end
	ns.selected = d
	ns.Verify(d, "buy")
end

-- The gold buttons outside the Profit and Sell side's big one, in the order they were built: the key
-- and the macro press the one on screen. when() (optional): whether it is the one to press now.
local goldButtons, goldWhen = {}, {}
function ns.GoldButton(b, when)
	goldButtons[#goldButtons + 1], goldWhen[b] = b, when
	return b
end

local function Press(b)
	if not (b and b:IsVisible() and b:IsEnabled()) or goldWhen[b] and not goldWhen[b]() then return false end
	b:GetScript("OnClick")(b, "LeftButton")
	return true
end

-- Key binding "Main button" and /vf click, the VF Main Button macro (Ben, Dec 27): a press on the main
-- button on screen, whatever it does there: buy, post, skip, check, cancel, search a list, collect at
-- the mailbox, sell at a merchant. Never one that is hidden or greyed. On the Profit side
-- each press does the next step. First press checks the selected (or best) find, the next one buys it.
-- Stackable goods need one press more: quote, then confirm.
function VendorFloor_BuyNext()
	local side = ns.ahOpen and ns.Side and ns.Side() or nil
	-- Buy > Groups: with nothing selected the first press takes the first find
	if side == "shop" and ns.shop and ns.shop.tab == "Groups" and ns.Groups then return ns.Groups.BuyNext() end
	if side == "sell" or side == "buy" and db.tab == "craft" then return Press(ns.ui and ns.ui.action) end
	if side ~= "buy" then
		for _, b in ipairs(goldButtons) do if Press(b) then return end end
		return
	end
	if full.active then return end
	ns.cueClick = GetTime()
	local state = buy.state
	if state == "item_ready" or state == "commodity_ready" or state == "quote_ok" then
		Action()
		return
	end
	if BUSY[state] or (state == "verifying" and buy.purpose == "buy") then return end
	local d = (ns.selected and deals[ns.selected.k] and Shown(ns.selected) and ns.selected) or ns.BestFind(View())
	if d then Select(d, true) end
end

-- A confirmed purchase: more of this find below the vendor price? Else on to the next find.
-- Runs on the confirmation itself, no fixed wait.
function ns.AfterBuy()
	local d = buy.deal
	if not d then return end
	local left = (d.count or 0) - (buy.qty or 1)
	-- a row of several equal auctions: the bought one is gone, the row's ID may stand for the
	-- next of them in the fresh search, so it may be offered again
	if buy.grouped and buy.auctionID then triedBids[buy.auctionID] = nil end
	if not d.commodity and left <= 0 then
		RemoveDeal(d)
		ns.Gone(L["Bought."])
	else
		ns.Verify(d, "buy")
	end
end

-- A find has nothing left to buy. Right after a purchase the next find of the list is
-- checked at once, so the next click buys it (as in TransmogSweep).
function ns.Gone(msg)
	-- after a big find shown at once the round goes on where it stopped, no other find is opened
	local chain = buy.chain and not buy.big
	ns.ResetBuy(msg)
	if not (chain and ns.ahOpen and ns.ui and ns.ui:IsShown()) then return end
	-- off the Snipe page the small window goes on (Snipe.lua), unless the Sell side waits for the line
	local mini = ns.Snipe and ns.Snipe.Mini.Shown()
	if mini and ns.SellBusy and ns.SellBusy() then return end
	local d = ns.BestFind(View(mini and "vendor" or nil))
	if d then
		ns.selected = d
		buy.chain = true -- a find that turns out gone moves on to the next one too
		Select(d)
	end
end

-- Text for a bug report: the find, the state of the purchase and the purchase log.
function ns.Diagnose(d)
	d = d or {}
	local t = {
		("VendorFloor %s, client %s"):format(ns.VERSION or "?", (GetBuildInfo())),
		("find: %s id=%s mode=%s commodity=%s"):format(tostring(d.name), tostring(d.id), tostring(d.mode), tostring(d.commodity)),
		("key: %s:%s:%s plainKey=%s triedPlain=%s"):format(tostring(d.key and d.key.itemID), tostring(d.key and d.key.itemLevel),
			tostring(d.key and d.key.itemSuffix), tostring(d.plainKey ~= nil), tostring(d.triedPlain)),
		("price=%s value=%s count=%s profit=%s"):format(tostring(d.price), tostring(d.vendor), tostring(d.count), tostring(d.profit)),
		("best auction: %s @ %s, checked %s s ago"):format(tostring(d.best and d.best.auctionID), tostring(d.best and d.best.buyout),
			d.bestAt and ("%.1f"):format(GetTime() - d.bestAt) or "-"),
		("purchase: state=%s purpose=%s since %s s, auction=%s confirmed=%s dbError=%s"):format(tostring(buy.state),
			tostring(buy.purpose), buy.t and ("%.0f"):format(GetTime() - buy.t) or "-", tostring(buy.auctionID),
			tostring(buy.confirmed), tostring(buy.dbErrorAt ~= nil)),
		("scan: active=%s queue=%d checked=%s/%s pendingSend=%s full=%s craft=%s loop=%s nextAt=%s"):format(tostring(scan.active),
			#queue, tostring(scan.checked), tostring(scan.checkTotal), tostring(ns.pendingSend ~= nil), tostring(full.active),
			tostring(craft.active), tostring(db.loop), scan.nextAt and ("%.0f"):format(scan.nextAt - GetTime()) or "-"),
		"", "purchase log:",
	}
	for _, line in ipairs(ns.log) do t[#t + 1] = line end
	return table.concat(t, "\n")
end

-- A purchase the auction house refused: the next auction of the same item is tried.
function ns.PurchaseFailed(msg)
	local d = buy.deal
	ns.Log("purchase failed: %s (auction %s)", tostring(msg), tostring(buy.auctionID))
	if d then
		d.mine = nil
		-- the auction house keeps listing auctions that are gone: three refusals and the find is dropped
		d.fails = (d.fails or 0) + 1
		if d.fails >= 3 then
			ns.Log("%s dropped after %d refused auctions", tostring(d.name), d.fails)
			ns.FindGone(d)
			RemoveDeal(d)
			ns.Gone(L["Nothing below vendor price any more."])
			return
		end
	end
	wipe(buy)
	buy.state, buy.deal, buy.t, buy.chain = "failed", d, GetTime(), true
	SetStatus(L["Purchase failed (%s). Trying the next auction …"]:format(msg or "?"))
	ns.FindsChanged()
	C_Timer.After(0.5, function()
		if buy.state == "failed" and buy.deal == d then
			if deals[d.k] then ns.Verify(d, "buy") else ns.Gone() end
		end
	end)
end


-- Drop the finds of an item (id nil: of every item; mode: only that tab's) after a list or
-- setting changed outside the result list. A purchase of one of them waiting for its click is let go; one
-- already under way is left to finish.
function ns.DropFinds(id, mode, msg)
	local ready = buy.state == "item_ready" or buy.state == "commodity_ready" or buy.state == "quote_ok"
	local removed = false
	for i = #order, 1, -1 do
		local d = order[i]
		if (not id or d.id == id) and (not mode or d.mode == mode) and (d ~= buy.deal or not buy.state or ready) then
			queued[d.k] = nil
			RemoveDeal(d, true)
			removed = true
		end
	end
	if not removed then return false end
	SaveFinds()
	local d = buy.deal
	if d and d.dropped and ready then
		if buy.state == "quote_ok" then CancelQuote() end
		ns.ResetBuy(msg)
	end
	return true
end

-- Shared with the files loaded after this one.
ns.CancelQuote = CancelQuote
ns.CommodityOffer = CommodityOffer
ns.FinishCheck = FinishCheck
ns.ReadCommodity = ReadCommodity
ns.ReadItem = ReadItem
ns.Select = Select
ns.BuyAction = Action
