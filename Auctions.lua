-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Your auctions on the Sell tab (#97): the "Your auctions" switch lists them instead of your bags.
-- "Check for undercuts" (one click on the big button) searches each of your auctioned items once,
-- one after another, and shows which auctions other players undercut, by how much and by whom
-- (when the game names them). Undercut means cheaper than yours (#119): at the same price yours is
-- matched, and on WoW Forever the newest auction at the lowest price sells first, so the tooltip
-- says how many others match it and, for single auctions, how many of them are newer.
-- Cancelling is one click on the button per auction, never automatic: the selected one, else the
-- next undercut one. The button and the tooltip show the deposit you lose. A cancelled Market Flips post's deposit comes off the flip profit.
-- Speed (Dec 25, "cancelling hangs"): C_AuctionHouse.CancelAuction needs a hardware event (#hwevent), so
-- it is sent only from the click, never later from an event. A cancel confirmed by AUCTION_CANCELED
-- removes its row at once and selects the next undercut auction; nothing is read or checked again
-- (the former QueryOwnedAuctions after each cancel held the throttle, so the next click's cancel was
-- dropped and the button waited 10 s). A click while the throttle is busy sends nothing and says so;
-- the button comes back on AUCTION_HOUSE_THROTTLED_SYSTEM_READY (or a poll every 0.5 s). A dropped cancel frees its
-- row at once for the next click.

local _, ns = ...
local GetItemInfo = ns.GetItemInfo
local floor, max = math.floor, math.max
local ipairs, next, pairs, pcall, select, type, wipe = ipairs, next, pairs, pcall, select, type, wipe
local tsort = table.sort

local AH = C_AuctionHouse
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local Money = ns.Money or tostring
local sell = ns.sell

local SEARCH_WAIT = 8  -- seconds without an answer: that item is skipped
local CANCEL_WAIT = 5  -- seconds without AUCTION_CANCELED: the row is free for another click
local DROP_WINDOW = 2  -- a drop this soon after our cancel counts as our cancel's
local RECHECK_AGE = 120 -- a check searches again only items not checked within this many seconds
local READ_DELAY = 0.2 -- OWNED_AUCTIONS_UPDATED often comes in bursts: one read after the last
local SOLD = Enum and Enum.AuctionStatus and Enum.AuctionStatus.Sold or 1

-- rows: your active auctions; results: per item the lowest price of other players and who;
-- check: the check that runs; inflight: cancels sent and not confirmed yet, by auction ID;
-- cancelling: one of them (nil when none); gone: auctions cancelled this visit (a late owned list
-- must not bring them back); busyAt: when a click found the throttle busy
local own = { rows = {}, sold = {}, results = {}, sel = nil, check = nil, cancelling = nil, read = false,
	inflight = {}, gone = {}, busyAt = nil, released = {} }
ns.own = own

local function Secret(v) return issecretvalue and issecretvalue(v) end
local function Num(v) if type(v) == "number" and not Secret(v) then return v end end
local function Str(v) if type(v) == "string" and not Secret(v) and v ~= "" then return v end end

function ns.OwnBusy() return own.check ~= nil or own.cancelling ~= nil end

local function Refresh() if ns.RefreshWindow then ns.RefreshWindow() end end

-- Asks the auction house for your auctions; OWNED_AUCTIONS_UPDATED brings them.
function ns.OwnQuery()
	if not (ns.ahOpen and AH and AH.QueryOwnedAuctions) then return false end
	ns.Send(function() AH.QueryOwnedAuctions(ns.SORTS) end)
	return true
end

-- Opens a page of the Sell side; your auctions are read again when that page opens.
function ns.SetSellPage(page)
	if page ~= "auctions" and page ~= "stats" and page ~= "groups" then page = nil end
	if sell.page == page then return end
	sell.page = page
	own.sel = nil
	ns.offset = 0
	if page == "auctions" then ns.OwnQuery() end
	if ns.Refresh then ns.Refresh() end
end

---------------------------------------------------------------------------
-- Your auctions
---------------------------------------------------------------------------

local function IsCommodity(id)
	return (select(8, GetItemInfo(id)) or 1) > 1
end

-- The item a search looks for: the item ID of a commodity, the item key otherwise.
local function SearchKey(row)
	if row.commodity then return "c" .. row.id end
	return ns.DealKey and ns.DealKey(row.itemKey) or ("i" .. row.id)
end

local function ByName(a, b)
	if a.name ~= b.name then return (a.name or "") < (b.name or "") end
	return a.auctionID < b.auctionID
end

-- Reads your active auctions into own.rows (sold ones wait for their mail and are left out).
-- An owned auction's link can come with an empty name ("[]") while the item's data is not loaded
-- yet (Ben, Dec 25): use the name once known, else ask for the item and read again when it arrives.
local wantName = {}
local function OwnLink(info, id)
	local l = Str(info.itemLink)
	if l and l:find("%[%]") then
		local name = GetItemInfo(id)
		if name then
			l = l:gsub("%[%]", "[" .. name:gsub("%%", "%%%%") .. "]", 1)
		else
			l = nil
			wantName[id] = true
			if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
		end
	end
	return l or select(2, GetItemInfo(id))
end

local function ReadOwned()
	local rows, keep = own.rows, {}
	for _, r in ipairs(rows) do keep[r.auctionID] = r end
	wipe(rows)
	-- sold auctions: their gold is in the mail (the summary bar, round 8; round 9: only from the sale
	-- until its mail arrives, ns.SoldRecord in AuctionsSum.lua)
	local soldSeen = {}
	for _, x in ipairs(own.sold) do soldSeen[x.auctionID] = x.seen end
	wipe(own.sold)
	local soldIDs = {}
	local taken = {}
	local n = AH.GetNumOwnedAuctions and AH.GetNumOwnedAuctions() or 0
	for i = 1, n do
		local info = AH.GetOwnedAuctionInfo(i) or {}
		local auctionID = Num(info.auctionID)
		local key = info.itemKey
		local id = type(key) == "table" and Num(key.itemID)
		local status = Num(info.status)
		if auctionID and id and status == SOLD and not soldIDs[auctionID] then
			soldIDs[auctionID] = true
			local qty = max(Num(info.quantity) or 1, 1)
			local buyout = Num(info.buyoutAmount)
			local commodity = IsCommodity(id)
			-- the price per unit the auction had while on sale tells whether the sold one's buyout is per
			-- unit or the whole sale (round 9: a stack's total times its quantity was counted)
			local ref = keep[auctionID] and keep[auctionID].unit
			if not ref then
				for _, r in pairs(keep) do if r.id == id and r.unit then ref = r.unit break end end
			end
			local x = {
				auctionID = auctionID, id = id, qty = qty,
				amount = ns.SoldAmount and ns.SoldAmount(buyout, qty, commodity, ref) or (buyout or 0),
				link = OwnLink(info, id), name = GetItemInfo(id) or ("item:" .. id),
				left = Num(info.timeLeftSeconds), seen = soldSeen[auctionID] or time(),
			}
			if not ns.SoldRecord or ns.SoldRecord(x) then own.sold[#own.sold + 1] = x end
		end
	end
	for i = 1, n do
		local info = AH.GetOwnedAuctionInfo(i) or {}
		local auctionID = Num(info.auctionID)
		local key = info.itemKey
		local id = type(key) == "table" and Num(key.itemID)
		local status = Num(info.status)
		if auctionID and id and status ~= SOLD and not own.gone[auctionID] then
			local r = keep[auctionID] or {}
			local qty = max(Num(info.quantity) or 1, 1)
			local buyout = Num(info.buyoutAmount)
			r.auctionID, r.id, r.itemKey, r.qty = auctionID, id, key, qty
			r.commodity = IsCommodity(id)
			-- an owned commodity auction carries its price per unit, an item auction its buyout
			r.unit = buyout and (r.commodity and buyout or floor(ns.ItemResultUnit(Str(info.itemLink) or id, buyout, qty) + 0.5)) or nil
			r.link = OwnLink(info, id)
			r.name = GetItemInfo(id) or r.name or ("item:" .. id)
			r.icon = select(10, GetItemInfo(id))
			r.timeLeft, r.timeLeftSeconds = Num(info.timeLeft), Num(info.timeLeftSeconds)
			r.key = "a" .. auctionID
			r.skey = SearchKey(r)
			r.flip = ns.FlipHolding and ns.FlipHolding(id) or nil
			-- the deposit, from the record of the post (Sales.lua), when VendorFloor saw it
			local o = ns.OpenPostFor and ns.OpenPostFor(id, r.unit, taken)
			if o then taken[o] = true end
			r.deposit = o and o.deposit or nil
			rows[#rows + 1] = r
		end
	end
	tsort(rows, ByName)
	own.read = true
	-- a cancel whose AUCTION_CANCELED never matched (stacks such as scrolls, Ben, Dec 25) but whose
	-- auction is no longer listed is done: out of the list instead of being selected again
	local present = {}
	for i = 1, n do
		local info = AH.GetOwnedAuctionInfo(i)
		local aid = info and Num(info.auctionID)
		if info and aid and Num(info.status) ~= SOLD then present[aid] = true end
	end
	local done = {}
	for aid in pairs(own.inflight) do if not present[aid] then done[#done + 1] = aid end end
	for aid, at in pairs(own.released) do
		if not present[aid] then done[#done + 1] = aid end
		if GetTime() - at > 30 then own.released[aid] = nil end
	end
	for _, aid in ipairs(done) do
		own.released[aid] = nil
		if ns.OwnCancelled then ns.OwnCancelled(aid) end
	end
	if own.sel then
		local found
		for _, r in ipairs(rows) do if r.auctionID == own.sel.auctionID then found = r end end
		own.sel = found
	end
	return rows
end

-- Of the other players' auctions at your price: how many (units of a commodity, auctions of an
-- item) and, for items, how many are newer than yours (more time left; an estimate, as if posted
-- for the same duration). Commodities do not tell: newer is nil.
local function Matched(res, row)
	local n, newer = 0, (not res.commodity) and 0 or nil
	for _, lv in ipairs(res.levels or {}) do
		if lv[1] == row.unit then
			n = n + (res.commodity and lv[2] or 1)
			if newer then
				local secs, band = lv[3], lv[4]
				if (secs and row.timeLeftSeconds and secs > row.timeLeftSeconds + 60)
					or (not (secs and row.timeLeftSeconds) and band and row.timeLeft and band > row.timeLeft) then
					newer = newer + 1
				end
			end
		end
	end
	return n, newer
end

-- An auction's state against the last check: "under" (someone is cheaper), "matched" (others at
-- the same price, none cheaper), "lowest", or nil (not checked yet). Then the lowest other price,
-- the gap and the seller (may be nil); for "matched" also how many others and how many newer.
function ns.OwnState(row)
	local res = own.results[row.skey]
	if not res then return nil end
	if res.low and row.unit and res.low < row.unit then return "under", res.low, row.unit - res.low, res.seller end
	if res.low and row.unit and res.low == row.unit then
		local n, newer = Matched(res, row)
		return "matched", res.low, 0, res.seller, n, newer
	end
	return "lowest", res.low, 0, res.seller
end

---------------------------------------------------------------------------
-- Check: one search per item, one after another (a click on "Check", never on its own)
---------------------------------------------------------------------------

local function Readable(list)
	if type(list) ~= "table" then return nil end
	local name = Str(list[1])
	return name
end

-- Lowest price of other players in the search answer, the units listed by them and who sells
-- at the lowest price. Your own auctions and those of your warband are not counted.
local function ReadAnswer(q)
	local a, seller = {}, nil
	if q.commodity then
		for i = 1, (AH.GetNumCommoditySearchResults and AH.GetNumCommoditySearchResults(q.id) or 0) do
			local info = AH.GetCommoditySearchResultInfo(q.id, i) or {}
			local unit, n = Num(info.unitPrice), Num(info.quantity)
			if unit and n then
				local others = n - (Num(info.numOwnerItems) or 0)
				local warbandOnly = info.containsAccountItem == true and (Num(info.totalNumberOfOwners) or 1) <= 1
				if others > 0 and not warbandOnly then
					a[#a + 1] = { unit, others }
					if #a == 1 then seller = Readable(info.owners) end
				end
			end
		end
	else
		local best
		for i = 1, (AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(q.key) or 0) do
			local info = AH.GetItemSearchResultInfo(q.key, i) or {}
			local buyout, n = Num(info.buyoutAmount), Num(info.quantity) or 1
			if buyout and not info.containsOwnerItem and not info.containsAccountItem then
				local unit
				unit, n = ns.ItemResultUnit(Str(info.itemLink) or q.id, buyout, n)
				unit = floor(unit)
				a[#a + 1] = { unit, n, Num(info.timeLeftSeconds), Num(info.timeLeft) }
				if not best or unit < best then best, seller = unit, Readable(info.owners) end
			end
		end
		tsort(a, function(x, y) return x[1] < y[1] end)
	end
	return a, seller
end

local NextSearch

local function Answered(q)
	local check = own.check
	if not check or check.q ~= q then return end
	check.q = nil
	local a, seller = ReadAnswer(q)
	own.results[q.skey] = { low = a[1] and a[1][1] or nil, seller = seller, at = GetTime(), levels = a, commodity = q.commodity }
	if a[1] and ns.RecordListing then ns.RecordListing(q.commodity and q.id or q.key, a) end
	check.done = check.done + 1
	-- the next search right away: ns.Send waits for the throttle, no fixed gap (Dec 25)
	NextSearch(check)
end

local function Finish(check, text)
	if own.check ~= check then return end
	own.check = nil
	local under = 0
	for _, r in ipairs(own.rows) do if ns.OwnState(r) == "under" then under = under + 1 end end
	ns.SellStatus(text or (under > 0 and L["Check done: %d of your auctions undercut."]:format(under)
		or L["Check done: none of your auctions undercut."]))
	Refresh()
end

NextSearch = function(check)
	if own.check ~= check then return end
	if not ns.ahOpen then return Finish(check, L["The auction house must be open."]) end
	check.i = check.i + 1
	local q = check.list[check.i]
	if not q then return Finish(check) end
	check.q = q
	ns.Send(function() AH.SendSearchQuery(q.key, ns.SORTS, true) end)
	ns.SellStatus(L["Checking your auctions: %d of %d …"]:format(check.i, #check.list))
	if C_Timer and C_Timer.After then
		C_Timer.After(SEARCH_WAIT, function()
			if own.check == check and check.q == q then
				check.q = nil
				NextSearch(check)
			end
		end)
	end
	Refresh()
end

-- Starts the check of all your auctions; a click while it runs stops it.
function ns.OwnCheck()
	if own.check then return Finish(own.check, L["Check stopped."]) end
	if not ns.ahOpen then ns.SellStatus(L["The auction house must be open."]) return false end
	local buy, full, scan, craft = ns.buy or {}, ns.full or {}, ns.scan or {}, ns.craft or {}
	if buy.state or full.active or scan.active or craft.active or (ns.queue and ns.queue[1]) or sell.search or sell.posting then
		if ns.BuyScanHolds and ns.BuyScanHolds() then
			ns.SellWait(ns.OwnCheck, nil, L["The Profit scan is running: the check waits until it stops."])
		else
			ns.SellStatus(L["Busy: try again once the scan, the checks or the purchase are done."])
		end
		return false
	end
	if not own.read then
		ns.OwnQuery()
		ns.SellStatus(L["Reading your auctions … click Check for undercuts again in a moment."])
		return false
	end
	-- results are kept for this visit: items checked in the last RECHECK_AGE seconds are left out,
	-- unless every item was (then a click checks all of them again)
	local list, seen, all = {}, {}, {}
	local now = GetTime()
	for _, r in ipairs(own.rows) do
		if not seen[r.skey] then
			seen[r.skey] = true
			local key = r.commodity and (AH.MakeItemKey and AH.MakeItemKey(r.id)) or r.itemKey
			if key then
				local q = { skey = r.skey, key = key, id = r.id, commodity = r.commodity }
				all[#all + 1] = q
				local res = own.results[r.skey]
				if not (res and res.at and now - res.at < RECHECK_AGE) then list[#list + 1] = q end
			end
		end
	end
	if not all[1] then ns.SellStatus(L["You have no auctions to check."]) return false end
	if not list[1] then list = all end
	own.check = { list = list, i = 0, done = 0 }
	NextSearch(own.check)
	return true
end

function ns.OwnChecking() return own.check ~= nil end

---------------------------------------------------------------------------
-- Cancel: one click on the button per auction (a hardware event)
---------------------------------------------------------------------------

-- The deposit lost by cancelling: VendorFloor's record of the post, and what the game says it
-- costs (nil when it does not say).
local function CancelCost(row)
	local ok, v = false, nil
	if AH.GetCancelCost then ok, v = pcall(AH.GetCancelCost, row.auctionID) end
	return row.deposit, ok and Num(v) or nil
end
ns.OwnCancelCost = CancelCost

local function Ready()
	return not AH.IsThrottledMessageSystemReady or AH.IsThrottledMessageSystemReady() ~= false
end

local function SetCancelling()
	own.cancelling = next(own.inflight) and select(2, next(own.inflight)) or nil
end

local function InFlight(row) return row and own.inflight[row.auctionID] ~= nil end

-- The next undercut auction, in the order of the list, and how many there are; cancels on their way
-- are left out.
local function NextUnder()
	local first, n = nil, 0
	for _, r in ipairs(own.rows) do
		if not InFlight(r) and ns.OwnState(r) == "under" then
			n = n + 1
			first = first or r
		end
	end
	return first, n
end

-- Gives up on a cancel without an answer (or dropped): its row can be cancelled again by a click.
local function Release(c, text, dropped)
	if own.inflight[c.row.auctionID] ~= c then return end
	own.inflight[c.row.auctionID] = nil
	SetCancelling()
	-- no answer is not "not cancelled": stacks are often cancelled without a matching event. The
	-- owned list is asked for again; if the auction is gone it counts as cancelled (ReadOwned)
	if dropped then
		-- the auction house dropped it: certainly not cancelled, the row is selected again
		if not own.sel then own.sel = c.row end
	else
		own.released[c.row.auctionID] = GetTime()
		if ns.OwnQuery then ns.OwnQuery() end
	end
	ns.SellStatus(text)
	Refresh()
end

-- Sends one cancel. Only from a click (CancelAuction needs a hardware event).
function ns.OwnCancel(row)
	row = row or own.sel
	if not row or InFlight(row) then return false end
	if not ns.ahOpen then ns.SellStatus(L["The auction house must be open."]) return false end
	if AH.CanCancelAuction then
		local ok, can = pcall(AH.CanCancelAuction, row.auctionID)
		if ok and can == false then ns.SellStatus(L["This auction cannot be cancelled."]) return false end
	end
	-- the throttle busy: a cancel sent now is dropped. Nothing can send it later (no hardware event
	-- then), so the click says so; a second click a moment later sends anyway (the throttle can stay
	-- "not ready" after a purchase, Core.lua), and a drop then frees the row at once.
	local now = GetTime()
	if not Ready() and not (own.busyAt and now - own.busyAt >= 1) then
		local first = not own.busyAt
		own.busyAt = own.busyAt or now
		-- the ready event may not come (or under another name): look again every 0.5 s and give
		-- the button back once the line is free, or after 1 s, when a click sends anyway
		if first and C_Timer and C_Timer.After then
			local function poll()
				if not own.busyAt then return end
				if Ready() or GetTime() - own.busyAt >= 1 then
					own.busyAt = nil
					if sell.page == "auctions" then
						ns.SellStatus(L["Ready: click to cancel."])
						Refresh()
					end
					return
				end
				C_Timer.After(0.5, poll)
			end
			C_Timer.After(0.5, poll)
		end
		ns.SellStatus(L["The auction house is busy: click again in a moment."])
		Refresh()
		return false
	end
	own.busyAt = nil
	local c = { row = row, at = now }
	own.inflight[row.auctionID] = c
	SetCancelling()
	-- the next click goes to the next auction straight away
	if own.sel == row then own.sel = nil end
	AH.CancelAuction(row.auctionID)
	ns.SellStatus(L["Cancelling %s …"]:format(row.link or row.name))
	if C_Timer and C_Timer.After then
		C_Timer.After(CANCEL_WAIT, function()
			Release(c, L["No answer to the cancel of %s: click to try again."]:format(row.link or row.name))
		end)
	end
	Refresh()
	return true
end

local function Cancelled(auctionID)
	if type(auctionID) ~= "number" then return end
	local c = own.inflight[auctionID]
	local row = c and c.row
	if not row then
		for _, r in ipairs(own.rows) do if r.auctionID == auctionID then row = r end end
	end
	own.inflight[auctionID] = nil
	SetCancelling()
	own.gone[auctionID] = true
	if not row then return end
	-- the post is over: out of the open posts, and a flip's deposit off the flip profit (#97, 7a)
	local lost = ns.CancelledPost and ns.CancelledPost(row.id, row.unit) or row.deposit
	for i, r in ipairs(own.rows) do
		if r == row then table.remove(own.rows, i) break end
	end
	-- the next undercut auction is selected: the next click cancels it (no new read or check)
	if own.sel == row or not own.sel then own.sel = (NextUnder()) end
	-- short, so the status line keeps it whole (round 8: it was cut); posting again is in the row's tooltip
	ns.SellStatus(lost and lost > 0 and L["Cancelled: %s. Deposit lost: %s."]:format(row.link or row.name, Money(lost))
		or L["Cancelled: %s."]:format(row.link or row.name))
	Refresh()
end

ns.OwnCancelled = function(aid) return Cancelled(aid) end

-- A throttled message was dropped: our cancel's if one went out just before and has no answer yet.
local function Dropped()
	local now, last = GetTime(), nil
	for _, c in pairs(own.inflight) do
		if now - c.at <= DROP_WINDOW and (not last or c.at > last.at) then last = c end
	end
	if last then
		Release(last, L["The auction house was busy: click again to cancel %s."]:format(last.row.link or last.row.name), true)
	end
end

---------------------------------------------------------------------------
-- The rows on the tab
---------------------------------------------------------------------------

local BANDS = { L["< 30 min"], L["30 min – 2 h"], L["2 – 12 h"], L["> 12 h"] }

local function TimeLeft(row)
	local s = row.timeLeftSeconds
	if s and s > 0 then
		if s >= 3600 then return L["%d h"]:format(floor(s / 3600)) end
		return L["%d min"]:format(max(floor(s / 60), 1))
	end
	return row.timeLeft and BANDS[row.timeLeft + 1] or "–"
end

local FLIP_ICON = "|TInterface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\flame:14:14|t "

-- The columns: your price, lowest other price, undercut by (red arrow) or matched (yellow), time left, units.
function ns.OwnColumns(row)
	local state, low, gap, _, _, newer = ns.OwnState(row)
	local lowText = not state and "–" or low and Money(low) or L["none"]
	local gapText = "–"
	if state == "under" then
		-- coin colours and a small red arrow (Ben, Dec 24), not the whole number in red
		gapText = Money(gap) .. " " .. ns.MARK.loss
	elseif state == "matched" then
		gapText = "|cffe0c060" .. ((newer or 0) > 0 and L["matched, %d newer"]:format(newer) or L["matched"]) .. "|r"
	elseif state == "lowest" then
		gapText = "|cff6cc58c" .. L["lowest"] .. "|r"
	end
	return (row.flip and FLIP_ICON or "") .. (row.link or row.name), row.unit and Money(row.unit) or "–", lowText, gapText,
		TimeLeft(row), row.qty .. "×"
end

function ns.OwnTip(tt, row)
	local state, low, gap, seller, matched, newer = ns.OwnState(row)
	local function Line(label, amount, r, g, b)
		if amount then tt:AddDoubleLine(label, Money(amount), 0.7, 0.7, 0.7, r or 1, g or 1, b or 1) end
	end
	tt:AddLine(" ")
	if row.flip then tt:AddLine(L["Market Flips purchase: %d still to sell"]:format(row.flip), 0.88, 0.66, 0.23) end
	Line(L["Your price per unit"], row.unit)
	if not state then
		tt:AddLine(L["Not checked yet: click Check for undercuts."], 0.7, 0.7, 0.7, true)
	elseif low then
		Line(L["Lowest price of other players"], low)
		if state == "under" then
			Line(L["Undercut by"], gap, 1, 0.35, 0.35)
			if seller then tt:AddDoubleLine(L["By"], seller, 0.7, 0.7, 0.7, 1, 1, 1) end
		elseif state == "matched" then
			tt:AddLine((row.commodity and L["Matched: %d units by others at the same price."]
				or L["Matched: %d other auctions at the same price."]):format(matched or 0), 0.88, 0.75, 0.38, true)
			if newer and newer > 0 then
				tt:AddLine(L["%d of them newer (estimated from the time left): at the same price the newest sells first. Posting yours again makes it the newest."]:format(newer), 0.7, 0.7, 0.7, true)
			elseif newer then
				tt:AddLine(L["None of them newer: yours sells first at this price."], 0.25, 1, 0.25, true)
			else
				tt:AddLine(L["At the same price the newest auction sells first; the game does not say when these were posted."], 0.7, 0.7, 0.7, true)
			end
		else
			tt:AddLine(L["Yours is the lowest price."], 0.25, 1, 0.25, true)
		end
	else
		tt:AddLine(L["No auctions by other players."], 0.25, 1, 0.25, true)
	end
	local deposit, cost = CancelCost(row)
	if deposit then Line(L["Deposit lost by cancelling"], deposit, 1, 0.35, 0.35)
	else tt:AddDoubleLine(L["Deposit lost by cancelling"], L["unknown (posted before VendorFloor kept it)"], 0.7, 0.7, 0.7, 1, 1, 1) end
	if cost and cost > 0 then Line(L["Cancel cost (game)"], cost, 1, 0.35, 0.35) end
	tt:AddLine(L["Click: select (again: deselect). The button cancels it; then post it again from your bags."], 0.7, 0.7, 0.7, true)
end

function ns.OwnClick(frame)
	local row = frame and frame.sell
	if not row then return end
	own.sel = own.sel ~= row and row or nil
	Refresh()
end

-- The big button (#119): "Check for undercuts" by default; while it runs, stops it. With undercut
-- auctions found: "Cancel next undercut (n)". With an auction selected: cancels that one, with the
-- deposit you lose. One cancel per click.
function ns.OwnActionState()
	local row = own.sel
	if row and InFlight(row) then row = nil end
	if own.busyAt and not row and not own.check then row = (NextUnder()) end
	if own.busyAt then
		-- a click found the throttle busy: the button waits for AUCTION_HOUSE_THROTTLED_MESSAGE_SYSTEM_READY
		-- (still clickable: a second click sends anyway)
		return L["Auction house busy …"], row ~= nil
	end
	if own.cancelling then
		-- one on its way: the button stays usable for the next one (never the same one twice)
		local _, n = NextUnder()
		if row then n = n + ((ns.OwnState(row) == "under") and 0 or 1) end
		if n > 0 then return L["Cancelling … (next: %d)"]:format(n), true end
		return L["Cancelling …"], false
	end
	if row then
		local deposit, cost = CancelCost(row)
		local lose = (deposit or 0) + (cost or 0)
		if deposit or cost then return L["Cancel (lose %s)"]:format(Money(lose)), true end
		return L["Cancel (deposit lost)"], true
	end
	if own.check then return L["Stop the check (%d of %d)"]:format(own.check.i, #own.check.list), true end
	local _, n = NextUnder()
	if n > 0 then return L["Cancel next undercut (%d)"]:format(n), true end
	return L["Check for undercuts"], true
end

function ns.OwnAction()
	if own.sel and not InFlight(own.sel) then return ns.OwnCancel(own.sel) end
	if own.check and not own.cancelling then return ns.OwnCheck() end
	local row = NextUnder()
	if row then return ns.OwnCancel(row) end
	if own.cancelling then return false end -- nothing more to cancel: wait for the answer
	return ns.OwnCheck()
end

function ns.OwnRefresh()
	local under = 0
	for _, r in ipairs(own.rows) do
		r.flip = ns.FlipHolding and ns.FlipHolding(r.id) or nil
		if ns.OwnState(r) == "under" then under = under + 1 end
	end
	return own.rows, under
end

---------------------------------------------------------------------------
-- Events of our own frame
---------------------------------------------------------------------------

local readDue = false

local function ReadNow()
	readDue = false
	ReadOwned()
	if sell.page == "auctions" then Refresh() end
end

local function OnEvent(_, event, arg)
	if event == "OWNED_AUCTIONS_UPDATED" then
		-- coalesced: one read READ_DELAY after the first of a burst
		if not (C_Timer and C_Timer.After) then return ReadNow() end
		if readDue then return end
		readDue = true
		C_Timer.After(READ_DELAY, function() if readDue then ReadNow() end end)
	elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
		local q = own.check and own.check.q
		if q and q.commodity and q.id == arg then Answered(q) end
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
		local q = own.check and own.check.q
		if q and not q.commodity and type(arg) == "table" and arg.itemID == q.id then Answered(q) end
	elseif event == "AUCTION_CANCELED" then
		Cancelled(arg)
	elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
		if own.cancelling then Dropped() end
	elseif event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then
		if arg and wantName[arg] then
			wantName[arg] = nil
			if not readDue and C_Timer and C_Timer.After then
				readDue = true
				C_Timer.After(READ_DELAY, function() if readDue then ReadNow() end end)
			end
		end
	elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_SYSTEM_READY" then
		if own.busyAt then
			own.busyAt = nil
			if sell.page == "auctions" then
				ns.SellStatus(L["Ready: click to cancel."])
				Refresh()
			end
		end
	elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
		if sell.page == "auctions" then ns.OwnQuery() end
	elseif event == "AUCTION_HOUSE_CLOSED" then
		own.check, own.cancelling, own.read, own.busyAt, readDue = nil, nil, false, nil, false
		wipe(own.released)
		wipe(own.rows)
		wipe(own.sold)
		wipe(own.inflight)
		wipe(own.gone)
		wipe(own.results) -- undercut results count for one visit
		own.sel = nil
	end
end

if CreateFrame then
	local frame = CreateFrame("Frame")
	for _, e in ipairs({ "OWNED_AUCTIONS_UPDATED", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED",
		"AUCTION_CANCELED", "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_CLOSED",
		"AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
		"AUCTION_HOUSE_THROTTLED_MESSAGE_SYSTEM_READY", "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT" }) do
		pcall(frame.RegisterEvent, frame, e)
	end
	frame:SetScript("OnEvent", OnEvent)
end

-- For the automated tests; unused in the game.
ns.ownTest = { OnEvent = OnEvent, ReadNow = ReadNow }
