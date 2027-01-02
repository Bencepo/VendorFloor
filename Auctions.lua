-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Your auctions on the Sell tab (#97): the "Your auctions" switch lists them instead of your bags.
-- "Check for undercuts" (one click on the big button) searches each of your auctioned items once,
-- one after another, and shows which auctions other players undercut, by how much and by whom
-- (when the game names them). Undercut means cheaper than yours (#119): at the same price yours is
-- matched, and on WoW Forever the newest auction at the lowest price sells first, so the tooltip
-- says how many others match it and, for single auctions, how many of them are newer.
-- An undercut is worth cancelling only when staying is expected to lose clearly more than the
-- deposits of cancelling and posting again (ns.OwnVerdict, Ben, Dec 26); else "keep".
-- Cancelling is one click on the button per auction, never automatic: the selected one, else the
-- next undercut one. After a cancel the next auction of the list is selected (PassSelection).
-- The button and the tooltip show the deposit you lose. A cancelled Market Flips post's deposit comes off the flip profit.
-- With a selected auction whose verdict is not "cancel" (keep, matched, lowest, not checked) the
-- button is greyed (Ben, Dec 26): only Shift-click cancels it.
-- "Cancelled" is said only of an auction whose cancel we sent (own.sent); one that sold or ran out
-- is reported as that (Fate).
-- Speed (Dec 25, "cancelling hangs"): C_AuctionHouse.CancelAuction needs a hardware event (#hwevent), so
-- it is sent only from the click, never later from an event. A cancel confirmed by AUCTION_CANCELED
-- removes its row at once and selects the next auction; nothing is read or checked again
-- (the former QueryOwnedAuctions after each cancel held the throttle, so the next click's cancel was
-- dropped and the button waited 10 s). A click while the throttle is busy sends nothing and says so;
-- the button comes back on AUCTION_HOUSE_THROTTLED_SYSTEM_READY (or a poll every 0.5 s). A dropped cancel frees its
-- row at once for the next click.

local _, ns = ...
local GetItemInfo = ns.GetItemInfo
local floor, max, min = math.floor, math.max, math.min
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
-- must not bring them back; the value is the auctions its row held then, a grouped row comes back
-- with fewer); busyAt: when a click found the throttle busy; ids, posted: your auction IDs and posts
-- of this visit; units: price per unit of your commodity auctions as a search showed it; stale: posted since your auctions were last asked for
-- sent: cancels we called this visit, by auction ID; ended: "sold"/"expired" by auction ID; notes:
-- the game's sale and expiry messages (by item name); heard: sale messages with the time of day, also from
-- before the visit
local own = { sent = {}, ended = {}, notes = {}, heard = {}, rows = {}, sold = {}, results = {}, sel = nil, check = nil, cancelling = nil, read = false,
	inflight = {}, gone = {}, busyAt = nil, released = {}, ids = {}, posted = {}, units = {}, stale = false }
ns.own = own

local function Secret(v) return issecretvalue and issecretvalue(v) end
local function Num(v) if type(v) == "number" and not Secret(v) then return v end end
local function Str(v) if type(v) == "string" and not Secret(v) and v ~= "" then return v end end

function ns.OwnBusy() return own.check ~= nil or own.cancelling ~= nil end

local function Refresh() if ns.RefreshWindow then ns.RefreshWindow() end end

-- Asks the auction house for your auctions; OWNED_AUCTIONS_UPDATED brings them.
function ns.OwnQuery()
	-- Sell switched off: your auctions are not asked for
	if not (ns.ahOpen and AH and AH.QueryOwnedAuctions and ns.FeatureOn("sell")) then return false end
	-- the queue holds one query: never in place of another. Every auction of yours that ran out asked for
	-- the list and threw out a group search on its way ("Search stopped by another search", Ben, Dec 26)
	if ns.pendingSend and C_Timer and C_Timer.After then
		own.stale = true
		if not own.later then
			own.later = true
			C_Timer.After(0.5, function()
				own.later = nil
				if own.stale then ns.OwnQuery() end
			end)
		end
		return true
	end
	ns.Send(function() AH.QueryOwnedAuctions(ns.SORTS) end)
	own.stale, own.queriedAt = false, GetTime()
	return true
end

-- Your own auctions are known (or were asked for and did not come within OWN_WAIT): until then a
-- search cannot tell all of them from other players'. Asks for them once a visit. The Sell tab's
-- scan starts after it (Ben, Dec 26: his own auction was the "current low").
local OWN_WAIT = 3
function ns.OwnKnown()
	if own.read or not (AH and AH.QueryOwnedAuctions) then return true end
	if not own.firstAt then
		if ns.pendingSend then return false end -- the queue holds one query: never in place of another
		if not ns.OwnQuery() then return true end
		own.firstAt = GetTime()
	end
	return GetTime() - own.firstAt >= OWN_WAIT
end

---------------------------------------------------------------------------
-- Which of the listed auctions are yours (2.0.2, Ben: with identical items posted, some of his own
-- showed as other sellers' and as undercuts). The game's flag is not enough: a row of an item that
-- does not stack holds several equal auctions under one auction ID, so your own list is counted by
-- variant and buyout and taken off the rows.
---------------------------------------------------------------------------

local function Variant(key)
	if type(key) ~= "table" then return nil end
	return Num(key.itemID), Num(key.itemSuffix) or 0, Num(key.itemLevel) or 0
end

local function SameVariant(a, b)
	local ida, sa, la = Variant(a)
	local idb, sb, lb = Variant(b)
	return ida ~= nil and ida == idb and sa == sb and (la == 0 or lb == 0 or la == lb)
end

-- A post of yours went up (Sell.lua): counts until your auctions are read again, and after.
function ns.OwnPosted(row, buyout)
	own.stale = true
	if row and not row.commodity and row.itemKey and buyout then
		own.posted[#own.posted + 1] = { key = row.itemKey, buyout = buyout, name = row.variant and row.name or nil, at = GetTime() }
	end
end

-- Cancelled this visit and still listed: hidden, unless the grouped row now holds fewer auctions.
local function Gone(aid, qty)
	local at = own.gone[aid]
	return at ~= nil and (at == math.huge or qty >= at)
end

-- Your active auctions of this variant: buyout -> how many, from the game's list and the posts of
-- this visit (the larger of both: the list can be behind). name: a variant's full name; one item key
-- can hold several variants, and the key of a listed one can lack the suffix.
-- A post counts by itself only until the list has been read again well after it: then the list knows, also when
-- it sold or ran out while the auction house stayed open.
local POST_KNOWN = 30
local function StillPosted(p) return not (p.at and own.readAt and own.readAt - p.at > POST_KNOWN) end

-- The list read once for everyone who asks in the same moment, by item ID: with 88 auctions up and 45 pieces of gear
-- in the bags every redraw and every look of the day bar read each auction 45 times (4,500 reads a second, Jan 2).
-- age: how old it may be (0: only within this frame). Dropped by every event that changes the list (ns.OwnStale).
local snap
function ns.OwnStale() snap = nil end
local function Listed(age)
	local n, now = AH.GetNumOwnedAuctions and Num(AH.GetNumOwnedAuctions()) or 0, GetTime()
	if snap and snap.n == n and now - snap.at <= age then return snap end
	local s = { n = n, at = now, by = {} }
	snap = s
	for i = 1, n do
		local info = AH.GetOwnedAuctionInfo(i) or {}
		local aid, buyout = Num(info.auctionID), Num(info.buyoutAmount)
		if aid then own.ids[aid] = true end
		local key = info.itemKey ---@type any
		local id = type(key) == "table" and Num(key.itemID)
		if id and buyout and Num(info.status) ~= SOLD then
			local list = s.by[id] or {}
			s.by[id] = list
			list[#list + 1] = { key = key, buyout = buyout, aid = aid, qty = Num(info.quantity) or 1, name = ns.LinkName(Str(info.itemLink)) }
		end
	end
	return s
end

local function OwnByPrice(key, name, age)
	local listed, posted = {}, {}
	local function Same(other, called)
		if name and called and called ~= "" then
			local a, b = Num(other and other.itemSuffix) or 0, Num(key.itemSuffix) or 0
			if called ~= name then return false end
			if type(other) == "table" and other.itemID == key.itemID and (a == 0 or b == 0) then return true end
		end
		return SameVariant(other, key)
	end
	for _, x in ipairs(Listed(age or 0).by[key.itemID] or {}) do
		if Same(x.key, x.name) and not (x.aid and Gone(x.aid, x.qty)) then listed[x.buyout] = (listed[x.buyout] or 0) + x.qty end
	end
	for _, p in ipairs(own.posted) do
		if StillPosted(p) and Same(p.key, p.name) then posted[p.buyout] = (posted[p.buyout] or 0) + 1 end
	end
	for buyout, n in pairs(posted) do listed[buyout] = max(listed[buyout] or 0, n) end
	return listed
end

-- Your active auctions of a Sell row's item: the lowest buyout and how many (nil, 0: none or a commodity).
-- Asked for every row at each redraw: the list is walked again after a second or a post.
local ups, UP_AGE = {}, 10
function ns.OwnUp(row)
	if row.commodity or type(row.itemKey) ~= "table" or not AH then return nil, 0 end
	local s, posts = Listed(UP_AGE), #own.posted
	-- (a post of this visit stops counting by itself after a while: looked at each second)
	local sec = posts > 0 and floor(GetTime()) or 0
	if ups.at ~= s or ups.posts ~= posts or ups.sec ~= sec then ups = { at = s, posts = posts, sec = sec } end
	local e = ups[row.key]
	if not e then
		local low, n = nil, 0
		for buyout, count in pairs(OwnByPrice(row.itemKey, row.variant and row.name or nil, UP_AGE)) do
			low, n = min(low or buyout, buyout), n + count
		end
		e = { low, n }
		ups[row.key] = e
	end
	return e[1], e[2]
end

-- Every active auction of yours: fn(id, full name or nil, units). Before the list was read this visit the
-- posts VendorFloor remembers that can still be running.
function ns.OwnCounts(fn)
	local n = AH and AH.GetNumOwnedAuctions and Num(AH.GetNumOwnedAuctions()) or 0
	if n == 0 and not own.read then
		local db = ns.db
		for _, o in ipairs(db and type(db.open) == "table" and db.open or {}) do
			if o.id and not o.hit and time() < (o.at or 0) + (ns.SellHours(o.dur or 1) or 2) * 3600 then fn(o.id, o.name, o.qty or 1) end
		end
		return
	end
	local listed, names = {}, {}
	for i = 1, n do
		local info = AH.GetOwnedAuctionInfo(i)
		local id = info and type(info.itemKey) == "table" and Num(info.itemKey.itemID)
		local aid = info and Num(info.auctionID)
		local qty = info and Num(info.quantity) or 1
		if info and id and Num(info.status) ~= SOLD and not (aid and Gone(aid, qty)) then
			local name = ns.LinkName(Str(info.itemLink))
			local key = id .. "|" .. (name or "") .. "|" .. (Num(info.buyoutAmount) or 0)
			listed[key], names[key] = (listed[key] or 0) + qty, { id, name }
		end
	end
	-- the posts of this visit the list does not hold yet
	local posted = {}
	for _, p in ipairs(own.posted) do
		if StillPosted(p) then
			local id = Num(p.key.itemID)
			local name = p.name or id and ns.GetItemInfo(id) or nil
			local key = (id or 0) .. "|" .. (name or "") .. "|" .. (p.buyout or 0)
			posted[key], names[key] = (posted[key] or 0) + 1, names[key] or { id, name }
		end
	end
	for key, count in pairs(posted) do listed[key] = max(listed[key] or 0, count) end
	for key, count in pairs(listed) do
		if names[key][1] then fn(names[key][1], names[key][2], count) end
	end
end

local function Flagged(info)
	if info.containsOwnerItem then return true end
	if info.auctionID and own.ids[info.auctionID] then return true end
	for _, name in ipairs(type(info.owners) == "table" and info.owners or {}) do
		if not Secret(name) and name == "player" then return true end
	end
	return false
end

-- The lowest buyout of your own active auctions of a variant, or nil (none, or not known yet).
function ns.OwnLowest(key, name)
	local low
	for buyout in pairs(type(key) == "table" and OwnByPrice(key, name) or {}) do
		if not low or buyout < low then low = buyout end
	end
	return low
end

-- For the item search results of one key: how many auctions of each row are yours (by index), those
-- of your other characters included. name: the variant searched for, where the key does not tell it.
-- read: the results when the caller has read them already (false: an empty row).
function ns.OwnInResults(key, name, read)
	local left, mine, rows = OwnByPrice(key, name), {}, {}
	for i = 1, (read and #read or AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(key) or 0) do
		rows[i] = read and (read[i] or nil) or not read and AH.GetItemSearchResultInfo(key, i) or nil
	end
	-- first the rows the game (or the auction ID) marks as holding yours
	for i, info in pairs(rows) do
		local buyout, qty = Num(info.buyoutAmount), Num(info.quantity) or 1
		if buyout and Flagged(info) then
			local n = qty
			if (Num(info.totalNumberOfOwners) or 1) > 1 then n = min(qty, max(left[buyout] or qty, 1)) end
			mine[i] = n
			left[buyout] = max((left[buyout] or 0) - n, 0)
		elseif ns.AccountOnly(info) then
			mine[i] = qty
		end
	end
	-- then what of your list none of them showed
	for i, info in pairs(rows) do
		local buyout, qty = Num(info.buyoutAmount), Num(info.quantity) or 1
		local called = name and ns.LinkName(Str(info.itemLink))
		if buyout and not mine[i] and (left[buyout] or 0) > 0 and not (called and called ~= "" and called ~= name) then
			mine[i] = min(qty, left[buyout])
			left[buyout] = left[buyout] - mine[i]
		end
	end
	return mine
end

-- Opens a page of the Sell side; your auctions are read again when that page opens.
function ns.SetSellPage(page)
	if page ~= "auctions" and page ~= "stats" then page = nil end
	if sell.page == page then return end
	sell.page = page
	own.sel = nil
	ns.offset = 0
	-- the last message belongs to the page left (a verdict on a bag item under Your auctions)
	if ns.SellBusy and not ns.SellBusy() then ns.SellStatus("") end
	if page == "auctions" then ns.OwnQuery() end
	if ns.Refresh then ns.Refresh() end
end

---------------------------------------------------------------------------
-- Your auctions
---------------------------------------------------------------------------

local function IsCommodity(id, key)
	local info = key and AH.GetItemKeyInfo and AH.GetItemKeyInfo(key)
	if type(info) == "table" and type(info.isCommodity) == "boolean" then return info.isCommodity end
	return (select(8, GetItemInfo(id)) or 1) > 1
end

-- The price per unit of an owned commodity auction. WoW Forever's buyoutAmount there is the whole
-- auction (Ben: every unit was valued at the total, and that times the quantity). Only your own
-- post of this item at exactly that amount per unit says otherwise.
local function Near(a, b) return math.abs(a - b) <= max(1, b * 0.01) end
function ns.OwnUnit(id, buyout, qty)
	if not buyout or (qty or 1) <= 1 then return buyout end
	local each, perUnit = buyout / qty, false
	for _, o in ipairs(ns.db and ns.db.open or {}) do
		if o.id == id and o.unit then
			if Near(each, o.unit) then return floor(each + 0.5) end
			perUnit = perUnit or Near(buyout, o.unit)
		end
	end
	return perUnit and buyout or floor(each + 0.5)
end

-- The item a search looks for: the item ID of a commodity, the item key otherwise, and the name of
-- a variant its key does not tell apart.
local function SearchKey(row)
	if row.commodity then return "c" .. row.id end
	local key = ns.DealKey and ns.DealKey(row.itemKey) or ("i" .. row.id)
	-- (always with the name where the key has no suffix: whether that is a variant is known only once the
	-- item's data is there, and the results must stay with their row then; Ben, Dec 29)
	return (Num(row.itemKey.itemSuffix) or 0) == 0 and row.name and key .. "|" .. row.name or key
end

local function ByName(a, b)
	if a.name ~= b.name then return (a.name or "") < (b.name or "") end
	return a.auctionID < b.auctionID
end

-- The sort picked on a column header (db.ownSort, UI.lua ns.SortBy): what each column shows. A row
-- without a value there comes last either way.
local OWN_SORT = {
	name = function(r) return (r.name or ""):lower() end,
	price = function(r) return r.unit end,
	value = function(r) local state, low = ns.OwnState(r) return state and low or nil end, -- lowest other
	-- undercut by: worth cancelling before kept (each by the gap), then matched (0), the lowest (-1)
	unit = function(r)
		local state, _, gap = ns.OwnState(r)
		if state == "under" then return ns.OwnVerdict(r) == "cancel" and 1e12 + gap or gap end
		return state == "matched" and 0 or state == "lowest" and -1 or nil
	end,
	-- time left: seconds, else the middle of the game's band
	profit = function(r)
		local s = r.timeLeftSeconds
		if s and s > 0 then return s end
		return r.timeLeft and ({ 900, 4500, 25200, 64800 })[r.timeLeft + 1] or nil
	end,
	qty = function(r) return r.qty end,
}

local function SortOwn()
	local s = ns.db and ns.db.ownSort
	local get = s and OWN_SORT[s.key]
	if not (s and get) then return tsort(own.rows, ByName) end
	local value = {}
	for _, r in ipairs(own.rows) do value[r] = get(r) end
	tsort(own.rows, function(a, b)
		local x, y = value[a], value[b]
		if x == y then return ByName(a, b) end
		if x == nil or y == nil then return x ~= nil end
		if s.desc then return x > y end
		return x < y
	end)
end

-- The rows in the order of the list, as a copy.
local function Order()
	SortOwn()
	local order = {}
	for i, r in ipairs(own.rows) do order[i] = r end
	return order
end

-- Scrolls a row of your auctions into view.
local function Reveal(row)
	if sell.page ~= "auctions" or (ns.db and ns.db.tab ~= "sell") then return end
	for i, r in ipairs(own.rows) do
		if r == row then
			local offset, rows = ns.offset or 0, ns.ROWS or #own.rows
			if i <= offset then ns.offset = i - 1
			elseif i > offset + rows then ns.offset = i - rows end
			return
		end
	end
end

-- The selected auction is gone after its cancel: the next one worth cancelling is selected (from the
-- top again behind the last one). None left: the next one in the list, behind the last one the one
-- before it, with the button greyed. "order" is the list as it was.
local function PassSelection(order, gone)
	local listed, at = {}, nil
	for _, r in ipairs(own.rows) do listed[r.auctionID] = r end
	for i, r in ipairs(order) do if r.auctionID == gone.auctionID then at = i end end
	local function Free(i)
		local r = listed[order[i].auctionID]
		if r and r.auctionID ~= gone.auctionID and not own.inflight[r.auctionID] then return r end
	end
	local nextRow, worth
	for i = (at or #order) + 1, #order do
		local r = Free(i)
		if r then
			nextRow = nextRow or r
			if ns.OwnVerdict(r) == "cancel" then worth = r break end
		end
	end
	for i = 1, (at or 1) - 1 do
		if worth then break end
		local r = Free(i)
		if r and ns.OwnVerdict(r) == "cancel" then worth = r end
	end
	nextRow = worth or nextRow
	if not nextRow then
		for i = (at or 1) - 1, 1, -1 do
			nextRow = Free(i)
			if nextRow then break end
		end
	end
	own.sel = nextRow
	if nextRow then
		SortOwn()
		Reveal(nextRow)
	end
end

-- The units of one auction of a row, what one click cancels: a commodity row is one auction. A row
-- of an item that does not stack holds several equal auctions under one auction ID (row.qty = how
-- many), so there it is one unit (Ben, Dec 26: the deposits of all of them were held against the
-- cancel of one, and no cancel was ever offered for an item listed several times).
local function PerAuction(row)
	local qty = row.qty or 1
	if row.commodity then return qty end
	return (select(3, ns.ItemResultUnit(row.id, row.unit or 0, qty)))
end

-- Reads your active auctions into own.rows (sold ones wait for their mail and are left out).
-- The name, link and quality of an owned auction as the game's tooltip shows them (Ben, Dec 26:
-- rows were white and without their suffix). The item ID only knows the base item, which is white
-- for random-suffix gear: the auction's own link (and its item key) name the variant. The link's
-- bracket can be empty ("[]", item data not loaded, Ben, Dec 25) or the base name, so link and key
-- are asked and a name other than the base one wins; so does the higher quality.
local wantName = {}

local function Want(id)
	wantName[id] = true
	if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
end

local function OwnItem(info, id)
	local link, key = Str(info.itemLink), info.itemKey
	local base = Str((GetItemInfo(id)))
	local names, quality = {}, nil
	local function Named(n)
		n = Str(n)
		if not n then return end
		n = n:gsub("|cn[^:]*:", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		if n ~= "" then names[#names + 1] = n end
	end
	local function Rank(q)
		q = Num(q)
		if q and (not quality or q > quality) then quality = q end
	end
	if link then
		Named(ns.LinkName(link))
		Named((GetItemInfo(link)))
		local tips = rawget(_G, "C_TooltipInfo")
		-- the first name other than the base item's wins: with one the tooltip (the dearest question) has nothing to add
		local told = false
		for _, n in ipairs(names) do told = told or base ~= nil and n ~= base end
		if not told and tips and tips.GetHyperlink then
			local ok, data = pcall(tips.GetHyperlink, link)
			local line = ok and type(data) == "table" and data.lines and data.lines[1]
			if line then Named(line.leftText) end
		end
		Rank(ns.ItemQuality(link, id))
	end
	local keyInfo = key and AH.GetItemKeyInfo and AH.GetItemKeyInfo(key)
	if keyInfo then
		Named(keyInfo.itemName)
		Rank(keyInfo.quality)
	end
	if not quality then Rank(ns.ItemQuality(nil, id)) end
	local name
	for _, n in ipairs(names) do
		if n ~= base then name = n break end
	end
	local variant = type(key) == "table" and (Num(key.itemSuffix) or 0) ~= 0
	-- not there yet: read again when the item's data arrives
	if not quality or not (name or base) or (variant and not name) then Want(id) end
	name = name or base
	local shown = link
	local data = link and link:match("(|H.-|h)%[.-%]|h")
	if data and name then
		if quality and ns.QualityRGB(quality) then
			shown = ns.Coloured(data .. "[" .. name .. "]|h", quality)
		else
			shown = link:gsub("|h%[.-%]|h", function() return "|h[" .. name .. "]|h" end, 1)
		end
	elseif not link or link:find("%[%]") then
		shown = select(2, GetItemInfo(id))
	end
	return shown, name
end

---------------------------------------------------------------------------
-- Sold or run out, not cancelled
---------------------------------------------------------------------------

local NOTE_AGE = 60 -- a sale or expiry message counts for the auction that leaves within this time

local function Pattern(text)
	if type(text) ~= "string" then return nil end
	return "^" .. text:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$"
end
local SOLD_LINE, EXPIRED_LINE = Pattern(ERR_AUCTION_SOLD_S), Pattern(ERR_AUCTION_EXPIRED_S)

-- A message of the game: the chat line and the notification can both tell of one sale.
local LIST_AFTER = 1 -- seconds from a sale's message to the question for your auctions
local asking = false

-- A sale was told: the list of your auctions has it, with its gold (Ben, Dec 30: "in the mail" did not
-- grow with every sale; it waited for the next question for the list, whenever that came).
local function AskAfterSale()
	if asking or not (ns.ahOpen and C_Timer and C_Timer.After) then return end
	asking = true
	C_Timer.After(LIST_AFTER, function()
		asking = false
		ns.OwnQuery()
	end)
end

-- The time of a sale told in the last hour for this item, used once; nil when none was.
local function Heard(name)
	for i = #own.heard, 1, -1 do if time() - own.heard[i].at > 3600 then table.remove(own.heard, i) end end
	for i, h in ipairs(own.heard) do if h.name == name then return table.remove(own.heard, i).at end end
end

local function Note(source, kind, name, auctionID)
	if auctionID then own.ended[auctionID] = kind end
	if not name then return end
	local now = GetTime()
	for _, n in ipairs(own.notes) do
		if n.source ~= source and not n.twice and n.kind == kind and n.name == name and now - n.at < 1 then
			n.twice = true
			if auctionID then n.used = true end
			return
		end
	end
	if kind == "sold" then
		own.heard[#own.heard + 1] = { name = name, at = time() }
		AskAfterSale()
	end
	own.notes[#own.notes + 1] = { source = source, kind = kind, name = name, at = now, used = auctionID ~= nil }
end

-- "sold", "expired" or nil for an auction that left the list. byName false: the message of an
-- item's name is not taken (another auction of that name is still listed, the sale may be its).
local function Fate(row, byName)
	local kind = own.ended[row.auctionID]
	if kind then return kind end
	if byName ~= false then
		for _, n in ipairs(own.notes) do
			if not n.used and n.name == row.name and GetTime() - n.at < NOTE_AGE then
				n.used = true
				return n.kind
			end
		end
	end
	local s = row.timeLeftSeconds
	if s and s > 0 and row.readAt and GetTime() - row.readAt >= s then return "expired" end
end

-- A sale the owned list does not show (the whole auction, or qty units of it): its gold is on the way all
-- the same. Kept in db.ownSold with its amount, so it still counts after a /reload or the next visit.
local function AddSold(row, qty, at)
	local aid = qty and row.auctionID .. ":" .. (row.qty or 0) or row.auctionID
	for _, x in ipairs(own.sold) do if x.auctionID == aid then return end end
	qty = qty or row.qty or 1
	local x = { auctionID = aid, id = row.id, qty = qty, amount = (row.unit or 0) * qty, link = row.link, name = row.name, seen = at or time() }
	if ns.SoldRecord and not ns.SoldRecord(x) then return end
	own.sold[#own.sold + 1] = x
end

-- What was up when your auctions were last read, against the list of a new visit: what sold in between
-- and is in no list any more. Only within the hour its mail takes.
local function SoldMeanwhile(listed, soldIDs)
	local saved = ns.db and ns.db.ownUp
	local last = type(saved) == "table" and saved[ns.CharKey()]
	if type(last) ~= "table" then return end
	for aid, u in pairs(last.rows or {}) do
		local row = { auctionID = aid, id = u.id, name = u.name, link = u.link, unit = u.unit, qty = u.qty }
		local now = listed[aid]
		if now and u.commodity and (now.qty or 1) < u.qty then
			local at = Heard(u.name) or (time() - (last.at or 0) < 3600 and last.at)
			if at then AddSold(row, u.qty - now.qty, at) end
		elseif not now and not soldIDs[aid] then
			local at = Heard(u.name)
			if at then AddSold(row, nil, at) end
		end
	end
end

local function KeepUp(rows)
	local db = ns.db
	if not db then return end
	db.ownUp = type(db.ownUp) == "table" and db.ownUp or {}
	local out = {}
	for _, r in ipairs(rows) do out[r.auctionID] = { id = r.id, name = r.name, link = r.link, unit = r.unit, qty = r.qty, commodity = r.commodity or nil } end
	db.ownUp[ns.CharKey()] = { at = time(), rows = out }
end

local function ReportEnd(row, kind)
	own.ended[row.auctionID] = kind
	if kind == "sold" then AddSold(row) end
	ns.SellStatus((kind == "sold" and L["Sold: %s."] or L["Expired: %s."]):format(row.link or row.name))
end

local function ReadOwned()
	-- the list as it was, should the selected auction turn out to be cancelled
	local was = own.sel
	local order = was and Order()
	local ours = was and (own.inflight[was.auctionID] or own.released[was.auctionID])
	local rows, keep, first, parts = own.rows, {}, not own.read, {}
	for _, r in ipairs(rows) do keep[r.auctionID] = r end
	wipe(rows)
	-- sold auctions: their gold is in the mail (the summary bar, round 8; round 9: only from the sale
	-- until its mail arrives, ns.SoldRecord in AuctionsSum.lua)
	local soldSeen = {}
	for _, x in ipairs(own.sold) do soldSeen[x.auctionID] = x.seen end
	wipe(own.sold)
	local soldIDs = {}
	local taken = {}
	local posts = ns.OpenPosts and ns.OpenPosts() or nil
	local n = AH.GetNumOwnedAuctions and AH.GetNumOwnedAuctions() or 0
	for i = 1, n do
		local info = AH.GetOwnedAuctionInfo(i) or {}
		local auctionID = Num(info.auctionID)
		local key = info.itemKey
		local id = type(key) == "table" and Num(key.itemID)
		local status = Num(info.status)
		if auctionID and id and status == SOLD and not soldIDs[auctionID] then
			local qty = max(Num(info.quantity) or 1, 1)
			soldIDs[auctionID] = qty
			local buyout = Num(info.buyoutAmount)
			local commodity = IsCommodity(id, key)
			-- the price per unit the auction had while on sale tells whether the sold one's buyout is per
			-- unit or the whole sale (round 9: a stack's total times its quantity was counted)
			local ref = keep[auctionID] and keep[auctionID].unit
			if not ref then
				for _, r in pairs(keep) do if r.id == id and r.unit then ref = r.unit break end end
			end
			ref = ref or (commodity and ns.OwnUnit(id, buyout, qty)) or nil
			local x = {
				auctionID = auctionID, id = id, qty = qty,
				amount = ns.SoldAmount and ns.SoldAmount(buyout, qty, commodity, ref) or (buyout or 0),
				left = Num(info.timeLeftSeconds), seen = soldSeen[auctionID] or time(),
			}
			x.link, x.name = OwnItem(info, id)
			x.name = x.name or ("item:" .. id)
			if not soldSeen[auctionID] then Heard(x.name) end -- that message was this one's
			if not ns.SoldRecord or ns.SoldRecord(x) then own.sold[#own.sold + 1] = x end
		end
	end
	-- sales no list shows any more, from this visit or an earlier one
	for _, x in ipairs(ns.SoldKept and ns.SoldKept(soldIDs) or {}) do own.sold[#own.sold + 1] = x end
	for i = 1, n do
		local info = AH.GetOwnedAuctionInfo(i) or {}
		local auctionID = Num(info.auctionID)
		local key = info.itemKey
		local id = type(key) == "table" and Num(key.itemID)
		local status = Num(info.status)
		local gone = auctionID and Gone(auctionID, Num(info.quantity) or 1)
		if auctionID and not gone then own.gone[auctionID] = nil end
		if auctionID then own.ids[auctionID] = true end
		if auctionID and id and status ~= SOLD and not gone then
			local r = keep[auctionID] or {}
			local qty = max(Num(info.quantity) or 1, 1)
			-- a part of a stack sold: the auction stays up with fewer units, the gold of the others is on its way
			if r.commodity and r.unit and (r.qty or 0) > qty then
				parts[#parts + 1] = { row = { auctionID = auctionID, id = id, qty = r.qty, unit = r.unit, link = r.link, name = r.name }, n = r.qty - qty }
			end
			local buyout = Num(info.buyoutAmount)
			r.auctionID, r.id, r.itemKey, r.qty = auctionID, id, key, qty
			r.commodity = IsCommodity(id, key)
			-- an owned commodity auction carries the whole amount (ns.OwnUnit), an item auction its buyout
			r.unit = nil
			if buyout and r.commodity then
				r.unit = own.units[auctionID] or ns.OwnUnit(id, buyout, qty)
			elseif buyout then
				r.unit = floor(ns.ItemResultUnit(Str(info.itemLink) or id, buyout, qty) + 0.5)
			end
			local link, name = OwnItem(info, id)
			r.link, r.name = link, name or r.name or ("item:" .. id)
			r.icon = select(10, GetItemInfo(id))
			r.readAt = GetTime()
			r.timeLeft, r.timeLeftSeconds = Num(info.timeLeft), Num(info.timeLeftSeconds)
			r.key = "a" .. auctionID
			ns.KeepItemInfo(id) -- the client forgets it again, at the latest with the next full scan
			local base = GetItemInfo(id)
			-- not known yet what it is: the check waits for it a moment
			local keyInfo = AH.GetItemKeyInfo and AH.GetItemKeyInfo(key)
			r.unknown = not base or not name or (AH.GetItemKeyInfo ~= nil and keyInfo == nil) or nil
			if r.unknown then Want(id) end
			r.variantName = (not r.commodity and (Num(key.itemSuffix) or 0) == 0 and base and name and name ~= base) and name or nil
			r.skey = SearchKey(r)
			r.flip = ns.FlipHolding and ns.FlipHolding(id) or nil
			-- the deposit, from the record of the post (Sales.lua), when VendorFloor saw it
			local o = ns.OpenPostFor and ns.OpenPostFor(id, r.unit, taken, PerAuction(r), r.name, posts)
			if o then taken[o] = true end
			r.deposit = o and o.deposit or nil
			rows[#rows + 1] = r
		end
	end
	tsort(rows, ByName)
	own.read, own.readAt = true, GetTime()
	-- auctions that left without a cancel of ours: say when they sold or ran out
	local listed = {}
	for _, r in ipairs(rows) do listed[r.auctionID] = r end
	for _, p in ipairs(parts) do
		Heard(p.row.name)
		AddSold(p.row, p.n)
	end
	if first then SoldMeanwhile(listed, soldIDs) end
	KeepUp(rows)
	for aid, r in pairs(keep) do
		if soldIDs[aid] then own.ended[aid] = "sold" end
		if not listed[aid] and not own.gone[aid] and not (own.inflight[aid] or own.released[aid]) then
			local kind = Fate(r)
			if kind then ReportEnd(r, kind) end
		end
	end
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
		if soldIDs[aid] then own.ended[aid] = "sold" end
		if ns.OwnCancelled then ns.OwnCancelled(aid) end
		own.released[aid] = nil
	end
	if own.sel then
		local found
		for _, r in ipairs(rows) do if r.auctionID == own.sel.auctionID then found = r end end
		if found then
			own.sel = found
		elseif ours and own.sel == was then
			PassSelection(order, was)
		else
			own.sel = nil -- sold or expired: no other auction is picked for you
		end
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
-- Is an undercut worth a cancel? (Ben, Dec 26: a copper is not)
---------------------------------------------------------------------------

local WORTH = 1.5      -- the expected loss of staying has to be this many times the cost of cancelling
local TINY = 1         -- a gap up to this (copper) is never worth it
local SHORT = 2 * 3600 -- with less time left the auction is kept, unless much is listed below it
local LARGE = 3        -- "much": this many times your quantity

local function Short(row)
	local s = row.timeLeftSeconds
	if s and s > 0 then return s < SHORT end
	return row.timeLeft ~= nil and row.timeLeft <= 1
end

-- "cancel" or "keep" for an undercut auction (else nil), and what it rests on: gap (per unit),
-- qty (units of one auction), units (others' listed below your price), before (those of them
-- that count: at most qty), loss (gap x before), cost (the deposit lost, the game's cancel cost and the deposit of
-- posting again; nil when unknown), short (little time left).
function ns.OwnVerdict(row)
	local state, _, gap = ns.OwnState(row)
	if state ~= "under" then return nil end
	local units = 0
	for _, lv in ipairs(own.results[row.skey].levels or {}) do
		if lv[1] < row.unit then units = units + (lv[2] or 1) end
	end
	local qty = PerAuction(row)
	units = max(units, 1)
	local one = ns.UnitDeposit and ns.UnitDeposit(row.id, ns.SellDuration and ns.SellDuration(row.id))
	local fresh = one and floor(one * qty + 0.5)
	local lost = row.deposit or fresh
	local cost
	if lost then
		local ok, game = false, nil
		if AH.GetCancelCost then ok, game = pcall(AH.GetCancelCost, row.auctionID) end
		cost = lost + (fresh or lost) + (ok and Num(game) or 0)
	end
	local v = { gap = gap, qty = qty, units = units, before = min(units, qty), cost = cost, short = Short(row) }
	v.loss = gap * v.before
	-- at this price yours ran out before: staying is worth less, the loss alone has to cover the cost
	v.unsold = ns.ResalePrice and select(2, ns.ResalePrice(row.unit, ns.HistoryKey(row.id, row.name))) and true or false
	local worth = gap > TINY and v.loss > (v.unsold and 1 or WORTH) * (cost or 0) and (not v.short or units >= LARGE * qty)
	return worth and "cancel" or "keep", v
end

-- Undercut auctions: those worth cancelling, and those kept.
local function Counts()
	local cancel, keep = 0, 0
	for _, r in ipairs(own.rows) do
		local v = ns.OwnVerdict(r)
		if v == "cancel" then cancel = cancel + 1 elseif v == "keep" then keep = keep + 1 end
	end
	return cancel, keep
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
				if info.auctionID and (Num(info.numOwnerItems) or 0) > 0 then
					for _, r in ipairs(own.rows) do
						if r.commodity and r.auctionID == info.auctionID then r.unit, own.units[r.auctionID] = unit, unit end
					end
				end
				local others = n - ns.OwnUnits(info)
				if others > 0 then
					a[#a + 1] = { unit, others }
					if #a == 1 then seller = Readable(info.owners) end
				end
			end
		end
	else
		local best
		local mine = ns.OwnInResults(q.key, q.name)
		for i = 1, (AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(q.key) or 0) do
			local info = AH.GetItemSearchResultInfo(q.key, i) or {}
			local buyout, n = Num(info.buyoutAmount), Num(info.quantity) or 1
			n = n - (mine[i] or 0)
			-- one item key can hold several variants: only this one's name (as on the Sell list)
			local have = q.name and ns.LinkName(Str(info.itemLink))
			if buyout and n > 0 and not (have and have ~= "" and have ~= q.name) then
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

local NextSearch, QuickSend

local function Answered(q)
	local check = own.check
	if not check or check.q ~= q then return end
	check.q = nil
	local a, seller = ReadAnswer(q)
	own.results[q.skey] = { low = a[1] and a[1][1] or nil, seller = seller, at = GetTime(), levels = a, commodity = q.commodity }
	-- a variant's listing is not the price of the key it shares with the others
	if a[1] and ns.RecordListing and not q.name then ns.RecordListing(q.commodity and q.id or q.key, a) end
	check.done = check.done + 1
	-- the next search right away: ns.Send waits for the throttle, no fixed gap (Dec 25)
	NextSearch(check)
end

-- What you do on the Sell side goes first (Ben, 2.0.2; Dec 29 for every search there, before they waited for
-- the end of the round): a running round stops with its item checks. True when continuous mode is on:
-- then the next round comes REST seconds after your last search, post or check (Scan.lua NextRound).
local REST = 8
local function StopProfit()
	local buy, scan, craft, S = ns.buy or {}, ns.scan or {}, ns.craft or {}, ns.shop
	local running = scan.active or craft.active or (ns.queue and ns.queue[1]) or buy.purpose == "check" or (S and S.resume)
	if not running then return false end
	if craft.active and ns.StopCraftScan then ns.StopCraftScan() end
	if buy.purpose == "check" then wipe(buy) end
	if ns.queue then wipe(ns.queue) end
	if ns.queued then wipe(ns.queued) end
	if S then S.resume = nil end
	if ns.StopScan then ns.StopScan() end
	if ns.BuyStatus then ns.BuyStatus(L["Paused while you sell."]) end
	return ns.db and ns.db.loop and true or false
end

-- The same for a search of the Sell list. False when nothing was stopped (no continuous mode, a full scan).
function ns.SnipePause()
	if not (ns.db and ns.db.loop) or ns.full and ns.full.active or not ns.BuyScanHolds() then return false end
	StopProfit()
	ns.scan.nextAt = GetTime() + REST
	return true
end

-- You did something on the Sell side: the next round comes a little later.
function ns.SnipeRest()
	local scan = ns.scan
	if ns.db and ns.db.loop and scan and scan.nextAt then scan.nextAt = max(scan.nextAt, GetTime() + REST) end
end

local function Resume(wanted)
	if wanted and ns.ahOpen and ns.db and ns.db.loop and ns.scan then ns.scan.nextAt = GetTime() + REST end
end

local function Finish(check, text)
	if own.check ~= check then return end
	own.check = nil
	Resume(check.resume)
	local cancel, keep = Counts()
	local without = 0
	for _, r in ipairs(own.rows) do if not own.results[r.skey] then without = without + 1 end end
	ns.FullLog("check of your auctions: %d items in %.0f s, %d settled at once, %d searched, %d answered; %d to cancel, %d kept, %d of %d without a result",
		check.asked or 0, GetTime() - (check.began or GetTime()), (check.asked or 0) - #check.list, min(check.i, #check.list), check.done, cancel, keep, without, #own.rows)
	-- the first one worth cancelling, from the whole list, comes into view
	if cancel > 0 and not own.sel then
		SortOwn()
		for _, r in ipairs(own.rows) do
			if ns.OwnVerdict(r) == "cancel" then Reveal(r) break end
		end
	end
	ns.SellStatus(text or (cancel + keep > 0 and L["Check done: %d worth cancelling, %d undercut but kept."]:format(cancel, keep)
		or L["Check done: none of your auctions undercut."]))
	Refresh()
end

---------------------------------------------------------------------------
-- The quick look (Ben, Dec 29: 102 auctions one by one took minutes): one query for up to 50 items gives the
-- lowest price of each, yours included. Nobody below yours: done. Searched one by one are only those with
-- a lower price, with several prices of your own, or whose key does not tell the suffix.
---------------------------------------------------------------------------

local QUICK = { MOST = 50, LEAST = 3, WAIT = 4, UNSENT = 12 } -- as in Sell.lua
local LOAD_WAIT = 3 -- seconds a check waits for the data of your items

-- The price all your auctions of an item stand at; nil when they differ or it cannot be told.
local function OnePrice(skey)
	local price
	for _, r in ipairs(own.rows) do
		if r.skey == skey then
			if not r.unit or price and price ~= r.unit then return nil end
			price = r.unit
		end
	end
	return price
end

local function QuickKnows(q)
	if q.commodity then return true end
	return not (q.name and (q.key.itemSuffix or 0) == 0) and (not ns.StackOf or ns.StackOf(q.id) <= 1)
end

local function IsHit(q, k)
	if type(k) ~= "table" or k.itemID ~= q.id then return false end
	if q.commodity then return true end
	local a, b = q.key.itemLevel or 0, k.itemLevel or 0
	return (q.key.itemSuffix or 0) == (k.itemSuffix or 0) and (a == 0 or b == 0 or a == b)
end

-- One by one from here on, with what is left.
local function QuickEnd(check)
	check.quick, check.fn = nil, nil
	NextSearch(check)
end

QuickSend = function(check)
	local k = check.quick
	k.keys, k.items, k.ids, k.sent = {}, {}, {}, false
	while k.todo[1] and #k.keys < QUICK.MOST do
		local q = table.remove(k.todo, 1)
		k.keys[#k.keys + 1], k.items[#k.items + 1], k.ids[q.id] = q.key, q, true
	end
	if not k.keys[1] then return QuickEnd(check) end
	local turn = {}
	k.turn = turn
	check.fn = function()
		if own.check ~= check or k.turn ~= turn then return end
		k.sent = true
		AH.SearchForItemKeys(k.keys, ns.SORTS)
		if C_Timer and C_Timer.After then
			C_Timer.After(QUICK.WAIT, function() if own.check == check and k.turn == turn and check.quick == k then QuickEnd(check) end end)
		end
	end
	ns.SellStatus(L["Checking your auctions: %d of %d …"]:format(k.total - #k.todo, k.total))
	ns.Send(check.fn)
	if C_Timer and C_Timer.After then
		C_Timer.After(QUICK.UNSENT, function()
			if own.check == check and k.turn == turn and check.quick == k and not k.sent then QuickEnd(check) end
		end)
	end
	Refresh()
end

local function QuickAnswered()
	local check = own.check
	local k = check and check.quick or nil
	if not (check and k and k.sent) then return end
	local list = AH.GetBrowseResults and AH.GetBrowseResults() or {}
	-- the last page of the round that stepped aside, not our answer: ours still comes (Ben, Dec 29: it took a
	-- second click). Without it QUICK.WAIT ends the look.
	if not list[1] then return end
	for _, b in ipairs(list) do
		if not (type(b.itemKey) == "table" and k.ids[b.itemKey.itemID]) then
			ns.Log("check: %d results of another search left out", #list)
			return
		end
	end
	if AH.HasFullBrowseResults and AH.HasFullBrowseResults() == false and AH.RequestMoreBrowseResults then
		return ns.Send(AH.RequestMoreBrowseResults)
	end
	k.turn = nil
	local done = {}
	for _, q in ipairs(k.items) do
		local low
		for _, b in ipairs(list) do
			local price = IsHit(q, b.itemKey) and Num(b.minPrice) or nil
			if price and price > 0 and (not low or price < low) then low = floor(price) end
		end
		local mine = OnePrice(q.skey)
		if low and mine and low >= mine then
			own.results[q.skey] = { at = GetTime(), levels = {}, commodity = q.commodity, quick = true }
			done[q] = true
		end
	end
	for i = #check.list, 1, -1 do if done[check.list[i]] then table.remove(check.list, i) end end
	NextSearch(check)
end

NextSearch = function(check)
	if own.check ~= check then return end
	if not ns.ahOpen then return Finish(check, L["The auction house must be open."]) end
	-- the full scan goes first, and so does an item you open on the Buy side: on with it afterwards
	local scanning = ns.full and ns.full.active
	if scanning or ns.shop and ns.shop.Asking and ns.shop.Asking() or ns.Snipe and ns.Snipe.Mini.Buying() then
		if check.waits or not (C_Timer and C_Timer.After) then return end
		check.waits = true
		if scanning then ns.SellStatus(L["Waiting for the full scan …"]) end
		C_Timer.After(1, function() check.waits = nil NextSearch(check) end)
		return
	end
	if check.quick then return QuickSend(check) end
	check.i = check.i + 1
	local q = check.list[check.i]
	if not q then return Finish(check) end
	check.q = q
	check.fn = function() AH.SendSearchQuery(q.key, ns.SORTS, true) end
	ns.Send(check.fn)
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

-- The check of your auctions ends (Sell switched off).
function ns.OwnStop()
	if own.check then Finish(own.check, L["Check stopped."]) end
end

-- The quick look under way is asked again.
local function QuickAgain(check)
	local k = check.quick
	if not (k and k.turn) then return end
	for i, q in ipairs(k.items) do table.insert(k.todo, i, q) end
	k.turn, k.items, k.sent = nil, {}, false
end

-- The full scan starts: the item asked for now is asked again after it.
function ns.OwnMakeWay()
	local check = own.check
	if not (check and (check.q or check.quick)) then return end
	QuickAgain(check)
	if check.q then check.q, check.i = nil, check.i - 1 end
	if C_Timer and C_Timer.After then C_Timer.After(1, function() NextSearch(check) end) end
end

-- An item is opened on the Buy side while the check runs (Ben, Dec 28: "the search takes minutes"): the check
-- steps back and goes on once that item was read. False while a cancel is on its way.
function ns.OwnYield()
	local check = own.check
	if own.cancelling then return false end
	if not check then return true end
	if check.fn and ns.pendingSend == check.fn then ns.pendingSend = nil end
	QuickAgain(check)
	if check.q then check.q, check.i = nil, check.i - 1 end
	NextSearch(check)
	return true
end

-- Starts the check of all your auctions; a click while it runs stops it.
function ns.OwnCheck()
	if own.check then return Finish(own.check, L["Check stopped."]) end
	if not ns.ahOpen then ns.SellStatus(L["The auction house must be open."]) return false end
	if ns.Snipe then ns.Snipe.Mini.Release() end
	local buy, full = ns.buy or {}, ns.full or {}
	if (buy.state and buy.purpose ~= "check") or full.active or sell.search or sell.posting then
		if ns.BuyScanHolds and ns.BuyScanHolds() then
			ns.SellWait(ns.OwnCheck, nil, L["Sniping: the check waits until the round is done."])
		else
			ns.SellStatus(L["Busy: try again once the scan, the checks or the purchase are done."])
		end
		return false
	end
	if not own.read or own.stale then
		Resume(StopProfit())
		ns.OwnQuery()
		own.checkAt = GetTime() -- it starts by itself once they are read (ReadNow)
		ns.SellStatus(L["Reading your auctions …"])
		return false
	end
	-- items whose data has not come yet could be asked for as the wrong thing and their answers get lost ("the
	-- first check ran for nothing", Ben, Dec 29): read again until they are known, LOAD_WAIT seconds at most
	local open = 0
	for _, r in ipairs(own.rows) do if r.unknown then open = open + 1 end end
	if open > 0 and C_Timer and C_Timer.After and GetTime() - (own.loadAt or GetTime()) < LOAD_WAIT then
		own.loadAt = own.loadAt or GetTime()
		if not own.loading then
			own.loading = true
			ns.Log("check: waiting for the data of %d auctions", open)
			C_Timer.After(0.3, function()
				own.loading = nil
				if not ns.ahOpen or sell.page ~= "auctions" then own.loadAt = nil return end
				ReadOwned()
				ns.OwnCheck()
			end)
		end
		ns.SellStatus(L["Reading your auctions …"])
		return true
	end
	own.loadAt = nil
	-- results are kept for this visit: items checked in the last RECHECK_AGE seconds are left out,
	-- unless every item was (then a click checks all of them again)
	local list, seen, all = {}, {}, {}
	local now = GetTime()
	for _, r in ipairs(own.rows) do
		if not seen[r.skey] then
			seen[r.skey] = true
			local key = r.commodity and (AH.MakeItemKey and AH.MakeItemKey(r.id)) or r.itemKey
			if key then
				local q = { skey = r.skey, key = key, id = r.id, commodity = r.commodity, name = r.variantName }
				all[#all + 1] = q
				local res = own.results[r.skey]
				if not (res and res.at and now - res.at < RECHECK_AGE) then list[#list + 1] = q end
			end
		end
	end
	if not all[1] then ns.SellStatus(L["You have no auctions to check."]) return false end
	if not list[1] then list = all end
	own.check = { list = list, i = 0, done = 0, resume = StopProfit(), asked = #list, began = GetTime() }
	if type(AH.SearchForItemKeys) == "function" and #list >= QUICK.LEAST then
		local todo = {}
		for _, q in ipairs(list) do if QuickKnows(q) and OnePrice(q.skey) then todo[#todo + 1] = q end end
		if #todo >= QUICK.LEAST then own.check.quick = { todo = todo, total = #todo } end
	end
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

local function Ready()
	return not AH.IsThrottledMessageSystemReady or AH.IsThrottledMessageSystemReady() ~= false
end

-- A cancel goes before every search (Ben, Dec 27: with the Profit scan in continuous mode the line was
-- busy at each click, and the scan took it again the moment it was free). While this holds, ns.Send's
-- queue waits (Core.lua FlushSend): from the mouse on the button, a click that found the line busy, and
-- a cancel sent, for a few seconds.
local HOLD_CLICK, HOLD_NEXT, HOLD_HOVER = 6, 3, 8
local function Hold(seconds) own.holdUntil = max(own.holdUntil or 0, GetTime() + seconds) end

function ns.CancelFirst()
	return ns.ahOpen and own.holdUntil ~= nil and GetTime() < own.holdUntil or false
end

local function SetCancelling()
	own.cancelling = next(own.inflight) and select(2, next(own.inflight)) or nil
end

local function InFlight(row) return row and own.inflight[row.auctionID] ~= nil end

-- Why a plain click of the button leaves this row alone, else nil: its verdict ("keep"), or its
-- state ("matched", "lowest", "unchecked"). Only an undercut worth it is cancelled without Shift.
local function Held(row)
	local verdict = ns.OwnVerdict(row)
	if verdict == "cancel" then return nil end
	return verdict or ns.OwnState(row) or "unchecked"
end

-- The same for the selected auction, for the greyed button and its tooltip.
function ns.OwnHeld()
	if own.sel and not InFlight(own.sel) then return Held(own.sel) end
end

-- The next auction worth cancelling, in the order of the list (behind the selected one first), and
-- how many there are; cancels on their way are left out.
local function NextUnder()
	local first, behind, n, past = nil, nil, 0, false
	for _, r in ipairs(own.rows) do
		if not InFlight(r) and ns.OwnVerdict(r) == "cancel" then
			n = n + 1
			first = first or r
			if past then behind = behind or r end
		end
		if r == own.sel then past = true end
	end
	return behind or first, n
end

-- The mouse is on the big button and its click would cancel.
function ns.OwnHover()
	if sell.page ~= "auctions" or not (ns.db and ns.db.tab == "sell") or own.check then return end
	if own.sel and not InFlight(own.sel) and not Held(own.sel) or not own.sel and NextUnder() then Hold(HOLD_HOVER) end
end

-- Gives up on a cancel without an answer (or dropped): its row can be cancelled again by a click.
local function Release(c, text, dropped)
	if own.inflight[c.row.auctionID] ~= c then return end
	own.inflight[c.row.auctionID] = nil
	SetCancelling()
	ns.Log("cancel %s: %s", tostring(c.row.name), dropped and "dropped" or "no answer")
	-- no answer is not "not cancelled": stacks are often cancelled without a matching event. The
	-- owned list is asked for again; if the auction is gone it counts as cancelled (ReadOwned)
	if dropped then
		-- the auction house dropped it: certainly not cancelled, the row is selected again
		if not own.sel then own.sel = c.row end
	else
		own.released[c.row.auctionID] = GetTime()
		own.holdUntil = nil -- the question for the list goes out now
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
		if ok and can == false then
			ns.Log("cancel %s: the game says it cannot be cancelled", tostring(row.name))
			ns.SellStatus(L["This auction cannot be cancelled."])
			return false
		end
	end
	-- the throttle busy: a cancel sent now is dropped. Nothing can send it later (no hardware event
	-- then), so the click says so; a second click a moment later sends anyway (the throttle can stay
	-- "not ready" after a purchase, Core.lua), and a drop then frees the row at once.
	local now = GetTime()
	-- busySince: the first of these clicks. The ready event and the poll take busyAt away, not this, else
	-- the second click would be a first one again
	if own.busySince and now - own.busySince > 15 then own.busySince = nil end
	if not Ready() and not (own.busySince and now - own.busySince >= 1) then
		own.busySince = own.busySince or now
		Hold(HOLD_CLICK)
		ns.Log("cancel %s: line busy, waiting for the next click", tostring(row.name))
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
	ns.Log("cancel %s: sent, auction %s, line %s", tostring(row.name), tostring(row.auctionID), Ready() and "free" or "busy")
	own.busyAt, own.busySince = nil, nil
	Hold(HOLD_CLICK)
	local c = { row = row, at = now }
	own.inflight[row.auctionID] = c
	own.sent[row.auctionID] = c
	SetCancelling()
	-- the auction being cancelled is the selected one: its place says which one comes next
	own.sel = row
	Reveal(row) -- "Cancel next" takes it from the whole list, also out of view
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
	-- not ours (it sold, ran out, or something else cancelled it): the list tells what it is
	if not own.sent[auctionID] then return ns.OwnQuery() end
	local c = own.inflight[auctionID]
	local row = c and c.row
	if not row then
		for _, r in ipairs(own.rows) do if r.auctionID == auctionID then row = r end end
	end
	own.inflight[auctionID] = nil
	SetCancelling()
	ns.Log("cancel: auction %d confirmed", auctionID)
	-- nothing left to cancel: the searches go on at once
	if NextUnder() then own.holdUntil = GetTime() + HOLD_NEXT else own.holdUntil = nil end
	local was = row or own.sent[auctionID].row
	local other = false
	for _, r in ipairs(own.rows) do
		if r.auctionID ~= auctionID and r.name == was.name then other = true end
	end
	local kind = Fate(was, not other)
	if kind then
		own.gone[auctionID] = math.huge
		ReportEnd(was, kind)
		for i, r in ipairs(own.rows) do
			if r == was then
				local order = own.sel == was and Order()
				table.remove(own.rows, i)
				if order then PassSelection(order, was) end
				break
			end
		end
		return Refresh()
	end
	if not row then
		own.gone[auctionID] = math.huge
		return
	end
	local order = own.sel == row and Order()
	-- (a single stack of an item is one auction: its whole row goes)
	local grouped = (row.qty or 1) > PerAuction(row)
	own.gone[auctionID] = grouped and row.qty or math.huge
	for i, p in ipairs(own.posted) do
		if p.buyout == row.unit and SameVariant(p.key, row.itemKey) then table.remove(own.posted, i) break end
	end
	-- the post is over: out of the open posts, and a flip's deposit off the flip profit (#97, 7a)
	local lost = ns.CancelledPost and ns.CancelledPost(row.id, row.unit, row.name) or row.deposit
	if grouped then
		row.qty = row.qty - 1
		ns.OwnQuery()
	else
		for i, r in ipairs(own.rows) do
			if r == row then
				table.remove(own.rows, i)
				-- the next one is selected: the next click cancels it (no new read or check)
				if order then PassSelection(order, row) end
				break
			end
		end
	end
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
	local lowText = not state and "–" or low and Money(low) or own.results[row.skey].quick and "≥ " .. Money(row.unit) or L["none"]
	local gapText = "–"
	if state == "under" then
		-- coin colours and a small red arrow (Ben, Dec 24), not the whole number in red; the word
		-- is the verdict
		if ns.OwnVerdict(row) == "cancel" then
			gapText = Money(gap) .. " " .. ns.MARK.loss .. " |cffff7066" .. L["cancel"] .. "|r"
		else
			gapText = Money(gap) .. " |cffe0c060" .. L["keep"] .. "|r"
		end
	elseif state == "matched" then
		gapText = "|cffe0c060" .. ((newer or 0) > 0 and L["matched, %d newer"]:format(newer) or L["matched"]) .. "|r"
	elseif state == "lowest" then
		gapText = "|cff6cc58c" .. L["lowest"] .. "|r"
	end
	return (row.flip and FLIP_ICON or "") .. ns.ColouredName(row.link, row.name, row.id), row.unit and Money(row.unit) or "–", lowText, gapText,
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
			local verdict, v = ns.OwnVerdict(row)
			if v then
				tt:AddDoubleLine(L["Cheaper units listed"], tostring(v.units), 0.7, 0.7, 0.7, 1, 1, 1)
				Line(L["Expected loss if it stays"], v.loss)
				if v.cost then Line(L["Deposits to cancel and post again"], v.cost)
				else tt:AddDoubleLine(L["Deposits to cancel and post again"], "–", 0.7, 0.7, 0.7, 1, 1, 1) end
				tt:AddDoubleLine(L["Time left"], TimeLeft(row), 0.7, 0.7, 0.7, 1, 1, 1)
				if verdict == "cancel" then
					tt:AddLine(L["Cancel: staying loses clearly more than the deposits."], 1, 0.44, 0.4, true)
				elseif v.short and v.units < LARGE * v.qty then
					tt:AddLine(L["Keep: little time left and not much listed below yours."], 0.88, 0.75, 0.38, true)
				else
					tt:AddLine(L["Keep: cancelling costs about as much as staying, or more."], 0.88, 0.75, 0.38, true)
				end
			end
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
	elseif own.results[row.skey].quick then
		tt:AddLine(L["Nobody asks less than you."], 0.25, 1, 0.25, true)
	else
		tt:AddLine(L["No auctions by other players."], 0.25, 1, 0.25, true)
	end
	local h = ns.SellHistory and ns.SellHistory(ns.HistoryKey(row.id, row.name))
	if h then
		tt:AddDoubleLine(L["Your auctions of it"], ns.HistoryText(h), 0.7, 0.7, 0.7, 1, 1, 1)
		local speed = ns.SellSpeed(h)
		if speed then tt:AddDoubleLine(L["Sold after, on average"], speed, 0.7, 0.7, 0.7, 1, 1, 1) end
		if h.stale and row.unit and row.unit > h.limit then
			tt:AddLine(L["%d hours in the auction house without a sale: time for a much lower price, %s."]:format(h.stale, Money(h.limit)), 1, 0.82, 0, true)
		elseif h.limit and row.unit and row.unit > h.limit then
			tt:AddLine(L["Yours ran out unsold at %s: at this price it will probably not sell."]:format(Money(h.failed)), 1, 0.82, 0, true)
		end
	end
	local deposit, cost = CancelCost(row)
	if deposit then Line(L["Deposit lost by cancelling"], deposit, 1, 0.35, 0.35)
	else tt:AddDoubleLine(L["Deposit lost by cancelling"], L["unknown (posted before VendorFloor kept it)"], 0.7, 0.7, 0.7, 1, 1, 1) end
	if cost and cost > 0 then Line(L["Cancel cost (game)"], cost, 1, 0.35, 0.35) end
	tt:AddLine(L["Click: select (again: deselect). The button cancels one worth cancelling (Shift-click: any); then post it again from your bags."], 0.7, 0.7, 0.7, true)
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
	if own.cancelling and not ns.OwnHeld() then
		-- one on its way: the button stays usable for the next one (never the same one twice)
		local _, n = NextUnder()
		if row then n = n + ((ns.OwnVerdict(row) == "cancel") and 0 or 1) end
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
	if own.sel and not InFlight(own.sel) then
		if Held(own.sel) and not (IsShiftKeyDown and IsShiftKeyDown()) then return false end
		return ns.OwnCancel(own.sel)
	end
	if own.check and not own.cancelling then return ns.OwnCheck() end
	local row = NextUnder()
	if row then return ns.OwnCancel(row) end
	if own.cancelling then return false end -- nothing more to cancel: wait for the answer
	return ns.OwnCheck()
end

function ns.OwnRefresh()
	SortOwn()
	for _, r in ipairs(own.rows) do
		r.flip = ns.FlipHolding and ns.FlipHolding(r.id) or nil
	end
	return own.rows, Counts()
end

---------------------------------------------------------------------------
-- Events of our own frame
---------------------------------------------------------------------------

local readDue = false
local CHECK_WAITS = 10 -- seconds a click on Check waits for the list of your auctions

local function ReadNow()
	readDue = false
	ReadOwned()
	local asked = own.checkAt
	own.checkAt = nil
	if asked and GetTime() - asked < CHECK_WAITS and sell.page == "auctions" and not own.check then ns.OwnCheck() end
	if sell.page == "auctions" then Refresh() end
end

local function OnEvent(_, event, arg, second, third)
	if event == "OWNED_AUCTIONS_UPDATED" or event == "AUCTION_CANCELED" or event == "AUCTION_HOUSE_AUCTION_CREATED" or event == "AUCTION_HOUSE_CLOSED" then ns.OwnStale() end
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
		-- not a late answer for another suffix of the same item (as on the Sell list)
		if q and not q.commodity and type(arg) == "table" and arg.itemID == q.id
			and (not arg.itemSuffix or not q.key.itemSuffix or arg.itemSuffix == q.key.itemSuffix) then Answered(q) end
	elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
		QuickAnswered()
	elseif event == "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" then
		local kinds = Enum and Enum.AuctionHouseNotification or {}
		local kind = Num(arg) and (arg == (kinds.AuctionSold or 4) and "sold" or arg == (kinds.AuctionExpired or 5) and "expired")
		if kind then
			local name = Str(second)
			if name and name:find("%%s") then name = nil end
			Note("notice", kind, name, Num(third))
		end
	elseif event == "CHAT_MSG_SYSTEM" then
		local msg = Str(arg)
		if msg then
			local sold = SOLD_LINE and msg:match(SOLD_LINE)
			local expired = not sold and EXPIRED_LINE and msg:match(EXPIRED_LINE)
			if sold or expired then Note("chat", sold and "sold" or "expired", sold or expired) end
		end
	elseif event == "AUCTION_CANCELED" then
		Cancelled(arg)
	elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
		if own.cancelling then Dropped() end
		-- the question for your auctions may have been the one: ask again before the next check
		if own.queriedAt and GetTime() - own.queriedAt <= DROP_WINDOW then own.stale = true end
	elseif event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT"
		or event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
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
		if Num(arg) then own.ids[arg] = true end
		own.stale = true
		if sell.page == "auctions" then ns.OwnQuery() end
	elseif event == "AUCTION_HOUSE_CLOSED" then
		own.check, own.cancelling, own.read, own.busyAt, readDue = nil, nil, false, nil, false
		own.firstAt, own.holdUntil, own.busySince, own.readAt = nil, nil, nil, nil
		wipe(own.released)
		wipe(own.rows)
		wipe(own.sold)
		wipe(own.inflight)
		wipe(own.gone)
		wipe(own.ids)
		wipe(own.posted)
		wipe(own.units)
		own.stale = false
		wipe(own.sent)
		wipe(own.ended)
		wipe(own.notes)
		wipe(own.results) -- undercut results count for one visit
		own.sel = nil
	end
end

if CreateFrame then
	local frame = CreateFrame("Frame")
	for _, e in ipairs({ "OWNED_AUCTIONS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED",
		"AUCTION_CANCELED", "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_CLOSED",
		"AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
		"AUCTION_HOUSE_THROTTLED_MESSAGE_SYSTEM_READY", "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT",
		"ITEM_KEY_ITEM_INFO_RECEIVED", "CHAT_MSG_SYSTEM", "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" }) do
		pcall(frame.RegisterEvent, frame, e)
	end
	frame:SetScript("OnEvent", OnEvent)
end

-- For the automated tests; unused in the game.
ns.ownTest = { OnEvent = OnEvent, ReadNow = ReadNow }
