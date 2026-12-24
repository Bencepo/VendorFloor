-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Your auctions on the Sell tab (#97): the "Your auctions" switch lists them instead of your bags.
-- "Check" (one click) searches each of your auctioned items once, one after another, and shows
-- which auctions other players undercut, by how much and by whom (when the game names them).
-- Cancelling is one click on the button per auction, never automatic; the button and the tooltip
-- show the deposit you lose. A cancelled Market Flips post's deposit comes off the flip profit.

local _, ns = ...
local GetItemInfo = ns.GetItemInfo
local floor, max = math.floor, math.max
local ipairs, pcall, select, type, wipe = ipairs, pcall, select, type, wipe
local tsort = table.sort

local AH = C_AuctionHouse
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local Money = ns.Money or tostring
local sell = ns.sell

local SEARCH_WAIT = 8 -- seconds without an answer: that item is skipped
local CHECK_GAP = 1   -- seconds between two searches of a check
local CANCEL_WAIT = 10
local SOLD = Enum and Enum.AuctionStatus and Enum.AuctionStatus.Sold or 1

-- rows: your active auctions; results: per item the lowest price of other players and who;
-- check: the check that runs; cancelling: the cancel sent and not confirmed yet
local own = { rows = {}, results = {}, sel = nil, check = nil, cancelling = nil, read = false }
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
	if page ~= "auctions" and page ~= "stats" then page = nil end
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
local function ReadOwned()
	local rows, keep = own.rows, {}
	for _, r in ipairs(rows) do keep[r.auctionID] = r end
	wipe(rows)
	local taken = {}
	for i = 1, (AH.GetNumOwnedAuctions and AH.GetNumOwnedAuctions() or 0) do
		local info = AH.GetOwnedAuctionInfo(i) or {}
		local auctionID = Num(info.auctionID)
		local key = info.itemKey
		local id = type(key) == "table" and Num(key.itemID)
		local status = Num(info.status)
		if auctionID and id and status ~= SOLD then
			local r = keep[auctionID] or {}
			local qty = max(Num(info.quantity) or 1, 1)
			local buyout = Num(info.buyoutAmount)
			r.auctionID, r.id, r.itemKey, r.qty = auctionID, id, key, qty
			r.commodity = IsCommodity(id)
			-- an owned commodity auction carries its price per unit, an item auction its buyout
			r.unit = buyout and (r.commodity and buyout or floor(buyout / qty + 0.5)) or nil
			r.link = Str(info.itemLink) or select(2, GetItemInfo(id))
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
	if own.sel then
		local found
		for _, r in ipairs(rows) do if r.auctionID == own.sel.auctionID then found = r end end
		own.sel = found
	end
	return rows
end

-- An auction's state against the last check: "under" (someone is cheaper), "lowest", or nil
-- (not checked yet). Then the lowest other price, the gap and the seller (may be nil).
function ns.OwnState(row)
	local res = own.results[row.skey]
	if not res then return nil end
	if res.low and row.unit and res.low < row.unit then return "under", res.low, row.unit - res.low, res.seller end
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
				local unit = floor(buyout / max(n, 1))
				a[#a + 1] = { unit, n }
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
	own.results[q.skey] = { low = a[1] and a[1][1] or nil, seller = seller, at = GetTime() }
	if a[1] and ns.RecordListing then ns.RecordListing(q.commodity and q.id or q.key, a) end
	check.done = check.done + 1
	Refresh()
	if C_Timer and C_Timer.After then
		C_Timer.After(CHECK_GAP, function() if own.check == check then NextSearch(check) end end)
	else
		NextSearch(check)
	end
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
			ns.SellWait(ns.OwnCheck, nil, L["The Buy scan is running: the check waits until it stops."])
		else
			ns.SellStatus(L["Busy: try again once the scan, the checks or the purchase are done."])
		end
		return false
	end
	if not own.read then
		ns.OwnQuery()
		ns.SellStatus(L["Reading your auctions … click Check again in a moment."])
		return false
	end
	local list, seen = {}, {}
	for _, r in ipairs(own.rows) do
		if not seen[r.skey] then
			seen[r.skey] = true
			local key = r.commodity and (AH.MakeItemKey and AH.MakeItemKey(r.id)) or r.itemKey
			if key then list[#list + 1] = { skey = r.skey, key = key, id = r.id, commodity = r.commodity } end
		end
	end
	if not list[1] then ns.SellStatus(L["You have no auctions to check."]) return false end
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

function ns.OwnCancel(row)
	row = row or own.sel
	if not row or own.cancelling then return false end
	if not ns.ahOpen then ns.SellStatus(L["The auction house must be open."]) return false end
	if AH.CanCancelAuction then
		local ok, can = pcall(AH.CanCancelAuction, row.auctionID)
		if ok and can == false then ns.SellStatus(L["This auction cannot be cancelled."]) return false end
	end
	local c = { row = row, at = GetTime() }
	own.cancelling = c
	AH.CancelAuction(row.auctionID)
	ns.SellStatus(L["Cancelling %s …"]:format(row.link or row.name))
	if C_Timer and C_Timer.After then
		C_Timer.After(CANCEL_WAIT, function()
			if own.cancelling == c then
				own.cancelling = nil
				Refresh()
			end
		end)
	end
	Refresh()
	return true
end

local function Cancelled(auctionID)
	local c = own.cancelling
	local row = c and c.row
	if not row or row.auctionID ~= auctionID then
		row = nil
		for _, r in ipairs(own.rows) do if r.auctionID == auctionID then row = r end end
	end
	if c and c.row == row then own.cancelling = nil end
	if not row then return end
	-- the post is over: out of the open posts, and a flip's deposit off the flip profit (#97, 7a)
	local lost = ns.CancelledPost and ns.CancelledPost(row.id, row.unit) or row.deposit
	for i, r in ipairs(own.rows) do
		if r == row then table.remove(own.rows, i) break end
	end
	if own.sel == row then own.sel = nil end
	ns.SellStatus(lost and lost > 0 and L["Cancelled: %s. Deposit lost: %s. Post it again from your bags."]:format(row.link or row.name, Money(lost))
		or L["Cancelled: %s. Post it again from your bags."]:format(row.link or row.name))
	ns.OwnQuery()
	Refresh()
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

-- The columns: your price, lowest other price, undercut by (red), time left, units.
function ns.OwnColumns(row)
	local state, low, gap = ns.OwnState(row)
	local lowText = not state and "–" or low and Money(low) or L["none"]
	local gapText = state == "under" and ("|cffff5555" .. Money(gap) .. "|r") or state == "lowest" and ("|cff6cc58c" .. L["lowest"] .. "|r") or "–"
	return (row.flip and FLIP_ICON or "") .. (row.link or row.name), row.unit and Money(row.unit) or "–", lowText, gapText,
		TimeLeft(row), row.qty .. "×"
end

function ns.OwnTip(tt, row)
	local state, low, gap, seller = ns.OwnState(row)
	local function Line(label, amount, r, g, b)
		if amount then tt:AddDoubleLine(label, Money(amount), 0.7, 0.7, 0.7, r or 1, g or 1, b or 1) end
	end
	tt:AddLine(" ")
	if row.flip then tt:AddLine(L["Market Flips purchase: %d still to sell"]:format(row.flip), 0.88, 0.66, 0.23) end
	Line(L["Your price per unit"], row.unit)
	if not state then
		tt:AddLine(L["Not checked yet: click Check."], 0.7, 0.7, 0.7, true)
	elseif low then
		Line(L["Lowest price of other players"], low)
		if state == "under" then
			Line(L["Undercut by"], gap, 1, 0.35, 0.35)
			if seller then tt:AddDoubleLine(L["By"], seller, 0.7, 0.7, 0.7, 1, 1, 1) end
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
	tt:AddLine(L["Click: select. The button cancels it; then post it again from your bags."], 0.7, 0.7, 0.7, true)
end

function ns.OwnClick(frame)
	local row = frame and frame.sell
	if not row then return end
	own.sel = row
	Refresh()
end

-- The button: cancel the selected auction (one click each), with the deposit you lose.
function ns.OwnActionState()
	local row = own.sel
	if own.cancelling then return L["Cancelling …"], false end
	if not row then return L["Click an auction"], false end
	local deposit, cost = CancelCost(row)
	local lose = (deposit or 0) + (cost or 0)
	if deposit or cost then return L["Cancel (lose %s)"]:format(Money(lose)), true end
	return L["Cancel (deposit lost)"], true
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

local function OnEvent(_, event, arg)
	if event == "OWNED_AUCTIONS_UPDATED" then
		ReadOwned()
		if sell.page == "auctions" then Refresh() end
	elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
		local q = own.check and own.check.q
		if q and q.commodity and q.id == arg then Answered(q) end
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
		local q = own.check and own.check.q
		if q and not q.commodity and type(arg) == "table" and arg.itemID == q.id then Answered(q) end
	elseif event == "AUCTION_CANCELED" then
		Cancelled(arg)
	elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
		if sell.page == "auctions" then ns.OwnQuery() end
	elseif event == "AUCTION_HOUSE_CLOSED" then
		own.check, own.cancelling, own.read = nil, nil, false
		wipe(own.rows)
		own.sel = nil
	end
end

if CreateFrame then
	local frame = CreateFrame("Frame")
	for _, e in ipairs({ "OWNED_AUCTIONS_UPDATED", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED",
		"AUCTION_CANCELED", "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_CLOSED" }) do
		pcall(frame.RegisterEvent, frame, e)
	end
	frame:SetScript("OnEvent", OnEvent)
end

-- For the automated tests; unused in the game.
ns.ownTest = { OnEvent = OnEvent }
