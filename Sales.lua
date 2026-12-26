-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Own auction sales: what you post (hooked from the auction house, works with any auction addon),
-- when a buyer is found and what expires. From this VendorFloor learns how fast an item
-- sells, at what price it really sold, and how often it sells at all. Disenchant materials
-- and crafted items are then valued at the price that sold, times the share that sells.
-- Sales and expiries are read from the mailbox, also those while you were offline.

local _, ns = ...
local ipairs, next, pairs, pcall, select, setmetatable, type, wipe =
	ipairs, next, pairs, pcall, select, setmetatable, type, wipe
local floor, max, min = math.floor, math.max, math.min
local format = string.format
local tremove, tsort = table.remove, table.sort
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local GetItemInfo = ns.GetItemInfo

local KEEP = 3 * 86400   -- posted auctions are forgotten after this (longest duration is 24 h)
local FRESH = 3 * 86400  -- a sold price counts this long
local MIN_ENDED = 3      -- ended auctions needed before the sell rate counts
local MAIL_DAYS = 30
local SEEN_KEEP = (MAIL_DAYS + 1) * 86400
local SALE_MAIL_OFFSET = MAIL_DAYS * 86400 + 3600
local DAY_KEEP = 30      -- days of units sold kept per item
local RATE_DAYS = 7      -- units per day: the average over the last 7 days
local RATE_MIN_DAYS = 3  -- ... once you have posted the item for 3 days

local function Day(t) return floor(t / 86400) end

-- db.sales[itemID] = { posts, units, sold = buyer messages, firstN = auctions with a sale,
--   firstSum = seconds from posting to the first buyer (summed), expired, price, priceAt,
--   from = day of the first post since units per day are kept, days = { [day] = units sold } }
local function Entry(id)
	db.sales = db.sales or {}
	local e = db.sales[id]
	if not e then
		e = { posts = 0, units = 0, sold = 0, firstN = 0, firstSum = 0, expired = 0 }
		db.sales[id] = e
	end
	return e
end

local function Secret(v) return issecretvalue and issecretvalue(v) end

local function CleanNum(v)
	if type(v) == "number" and not Secret(v) then return v end
end

local function PositiveNum(v)
	if type(v) == "number" and not Secret(v) and v > 0 then return v end
end

local function CleanStr(v)
	if type(v) == "string" and not Secret(v) then return v end
end

-- The deposit of a post: lost when it expires or is cancelled. Shown before a cancel (#97); for a
-- Market Flips purchase it comes off the flip profit then (#96, #97).
local function PostDeposit(loc, qty, duration, commodity, id)
	if not (duration and C_AuctionHouse) then return nil end
	local AH = C_AuctionHouse
	local fn = commodity and AH.CalculateCommodityDeposit or AH.CalculateItemDeposit
	if not fn then return nil end
	local ok, v
	if commodity then ok, v = pcall(fn, id, duration, qty or 1) else ok, v = pcall(fn, loc, duration, qty or 1) end
	return ok and PositiveNum(v) or nil
end

local function OnPost(loc, qty, unit, duration, commodity)
	if not (db and loc and C_Item and C_Item.GetItemID) then return end
	local id = C_Item.GetItemID(loc)
	if not id then return end
	-- the name of the item itself: with its suffix ("of the Bear") as in the mails, and
	-- there even while the item's data is not cached (#68); GetItemInfo is the fallback
	local name = C_Item.GetItemName and CleanStr(C_Item.GetItemName(loc)) or GetItemInfo(id)
	if not name then return end
	local u = PositiveNum(unit)
	local unitVal = u and floor(u + 0.5) or nil
	local e = Entry(id)
	e.posts = e.posts + 1
	e.units = e.units + (qty or 1)
	e.from = e.from or Day(time())
	db.open = db.open or {}
	db.open[#db.open + 1] = { id = id, name = name, unit = unitVal, at = time(), deposit = PostDeposit(loc, qty, duration, commodity, id), qty = commodity and qty or nil }
end

if C_AuctionHouse and hooksecurefunc then
	if C_AuctionHouse.PostCommodity then
		hooksecurefunc(C_AuctionHouse, "PostCommodity", function(loc, duration, qty, unit)
			pcall(OnPost, loc, qty, unit, duration, true)
		end)
	end
	if C_AuctionHouse.PostItem then
		hooksecurefunc(C_AuctionHouse, "PostItem", function(loc, duration, qty, _, buyout)
			qty = qty or 1
			pcall(OnPost, loc, qty, buyout and buyout / max(qty, 1), duration, false)
		end)
	end
end

-- "Auction expired: %s" -> Lua pattern with one capture
local function Pattern(fmt)
	if type(fmt) ~= "string" then return nil end
	-- "%s" and positional "%1$s" both become the capture
	local p = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%%d+%%%$s", "(.+)"):gsub("%%%%s", "(.+)")
	return "^" .. p .. "$"
end

-- The oldest posted auction of this name, preferring one without a buyer yet: a sold
-- auction stays listed until it ends, but a new buyer or an expiry belongs to the next one.
local function Oldest(name)
	local open = db.open
	if not open then return nil end
	local first, firstI
	for i, o in ipairs(open) do
		if o.name == name then
			if not o.hit then return o, i end
			if not first then first, firstI = o, i end
		end
	end
	return first, firstI
end

local function Purge()
	local now = time()
	local open = db.open
	if open then
		local w, n = 0, 0
		for i, o in ipairs(open) do
			n = i
			if now - o.at < KEEP then
				w = w + 1
				open[w] = o
			end
		end
		for i = w + 1, n do open[i] = nil end
	else
		db.open = {}
	end
	local oldest = Day(now) - DAY_KEEP
	for _, e in pairs(db.sales or {}) do
		if type(e) == "table" and type(e.days) == "table" then
			for day in pairs(e.days) do
				if type(day) ~= "number" or day < oldest then e.days[day] = nil end
			end
		end
	end
	local seenMail = db.seenMail
	if type(seenMail) == "table" then
		for key, entry in pairs(seenMail) do
			local at = type(entry) == "table" and entry.at or entry
			if type(at) ~= "number" or now - at > SEEN_KEEP then
				seenMail[key] = nil
			end
		end
	end
end

-- A sale or an expiry, matched to the oldest posted auction of that name.
local function Sold(name, unit, at, qty)
	local o = Oldest(name)
	if not o then return end
	local e = Entry(o.id)
	local saleAt = at or time()
	e.sold = e.sold + 1
	-- units sold per day (#87: how much to post at once)
	if qty and qty > 0 then
		local day = Day(saleAt)
		e.days = e.days or {}
		e.days[day] = (e.days[day] or 0) + qty
		if not e.from or day < e.from then e.from = day end
	end
	if not o.hit then
		o.hit = true
		e.firstN = e.firstN + 1
		e.firstSum = e.firstSum + max(0, saleAt - o.at)
	end
	unit = (type(unit) == "number" and unit > 0) and unit or o.unit
	if unit and unit > 0 and saleAt >= (e.priceAt or 0) then
		e.price, e.priceAt = unit, saleAt
	end
	-- a Market Flips purchase sold: into the Market Flips totals (Trade.lua, #96)
	if ns.RecordFlipSale then ns.RecordFlipSale(o.id, qty or 1, unit) end
end

-- The open post of an auction of yours (#97): same item, the same unit price first, oldest first;
-- posts in taken are skipped (already matched to another auction). Of several commodity posts at
-- that price the one of qty units goes first: each stack has its own deposit.
function ns.OpenPostFor(id, unit, taken, qty)
	local open = db and db.open
	if not open then return nil end
	local any, same
	for _, o in ipairs(open) do
		if o.id == id and not (taken and taken[o]) then
			if unit and o.unit == unit then
				if not qty or o.qty == qty then return o end
				same = same or o
			end
			any = any or o
		end
	end
	return same or any
end

-- An auction of yours was cancelled (#97): its post is over. Returns the deposit lost (nil when
-- unknown); a Market Flips post's deposit comes off the flip profit (7a).
function ns.CancelledPost(id, unit)
	local o = ns.OpenPostFor(id, unit)
	if not o then return nil end
	for i, x in ipairs(db.open) do
		if x == o then tremove(db.open, i) break end
	end
	if o.deposit and ns.RecordFlipDeposit then ns.RecordFlipDeposit(o.id, o.deposit) end
	return o.deposit
end

local function Expired(name)
	local o, i = Oldest(name)
	if not o then return end
	local e = Entry(o.id)
	if not o.hit then e.expired = e.expired + 1 end
	-- a flip post that expired lost its deposit (#96)
	if o.deposit and ns.RecordFlipDeposit then ns.RecordFlipDeposit(o.id, o.deposit) end
	tremove(db.open, i)
end

-- Sales and expiries are read from the mailbox: the chat lines about them are hidden from
-- addons now (secret values). Each sale sends a mail with an invoice (item, amount, price),
-- each expiry a mail "Auction expired: <item>". Mails stay in the inbox for a while, so
-- each one is counted once (key: subject, money, expiry bucket and per-bucket count).
local EXPIRED_SUBJECT = Pattern(AUCTION_EXPIRED_MAIL_SUBJECT)

local function ResolveMailKey(seenMail, prefix, bucket)
	local k = prefix .. bucket
	if seenMail[k] then return k end
	local kPrev = prefix .. (bucket - 1)
	if seenMail[kPrev] then return kPrev end
	local kNext = prefix .. (bucket + 1)
	if seenMail[kNext] then return kNext end
	return k
end

local seenThisPass = {}

local function ScanMail()
	if not (db and db.open and db.open[1] and GetInboxNumItems and GetInboxHeaderInfo) then return end
	local seenMail = db.seenMail
	if not seenMail then
		seenMail = {}
		db.seenMail = seenMail
	end
	local now = time()
	wipe(seenThisPass)
	for i = 1, GetInboxNumItems() do
		local _, _, _, subject, money, _, daysLeft = GetInboxHeaderInfo(i)
		subject = CleanStr(subject)
		daysLeft = subject and CleanNum(daysLeft)
		if subject and daysLeft then
			local m = CleanNum(money) or 0
			local expires = now + floor(daysLeft * 86400)
			local bucket = floor(expires / 600)
			local key = ResolveMailKey(seenMail, subject .. "|" .. m .. "|", bucket)
			local occ = (seenThisPass[key] or 0) + 1
			seenThisPass[key] = occ
			local prev = seenMail[key]
			local prevCount = type(prev) == "table" and (prev.n or 1) or (prev and 1 or 0)
			if occ > prevCount then
				local invoiceType, itemName, bid, buyout, count
				if GetInboxInvoiceInfo then
					invoiceType, itemName, _, bid, buyout, _, _, _, _, _, count = GetInboxInvoiceInfo(i)
				end
				itemName = invoiceType == "seller" and CleanStr(itemName)
				if itemName then
					seenMail[key] = { n = occ, at = now }
					local price = PositiveNum(bid) or PositiveNum(buyout)
					local qty = PositiveNum(count)
					local unit = price and qty and floor(price / qty + 0.5) or nil
					-- the money mail goes out about an hour after the sale
					Sold(itemName, unit, expires - SALE_MAIL_OFFSET, qty)
				else
					local expiredName = EXPIRED_SUBJECT and subject:match(EXPIRED_SUBJECT)
					if expiredName then
						seenMail[key] = { n = occ, at = now }
						Expired(expiredName)
					end
				end
			end
		end
	end
	wipe(seenThisPass)
end

-- Your sales read from the mail since a time, by the item's full name (Groups: what sells).
-- db.seenMail keys are "subject|money|expiry / 600"; the sale was about MAIL_DAYS before the
-- mail expires. Returns a list of { name, n }.
function ns.SoldMails(since)
	local out = {}
	local sold = Pattern(AUCTION_SOLD_MAIL_SUBJECT)
	if not (sold and db and db.seenMail) then return out end
	for key, entry in pairs(db.seenMail) do
		local subject, bucket = key:match("^(.*)|%d+|(%d+)$")
		local name = subject and subject:match(sold)
		if name and tonumber(bucket) * 600 - SALE_MAIL_OFFSET >= since then
			out[#out + 1] = { name = (name:gsub(" %(%d+%)$", "")), n = type(entry) == "table" and entry.n or 1 }
		end
	end
	return out
end

local events = CreateFrame("Frame")
events:RegisterEvent("MAIL_INBOX_UPDATE")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LOGIN" then
		if db then Purge() end
	else
		pcall(ScanMail)
	end
end)

-- Unit price your last sale of this item went for (recent), or nil.
function ns.SoldPrice(id)
	local e = db and db.sales and db.sales[id]
	if e and e.price and time() - (e.priceAt or 0) < FRESH then return e.price end
end

-- Share of your ended auctions of this item that found a buyer, or nil if too few ended.
function ns.SellRate(id)
	local e = db and db.sales and db.sales[id]
	if not e then return nil end
	local ended = e.firstN + e.expired
	if ended < MIN_ENDED then return nil end
	return e.firstN / ended
end

-- Units of this item you sell per day: the average over the last 7 days (fewer while you have
-- posted it for less than that), or nil before 3 days. now: for the tests.
function ns.SoldPerDay(id, now)
	local e = db and db.sales and db.sales[id]
	if not (e and e.from) then return nil end
	local today = Day(now or time())
	local span = min(today - e.from + 1, RATE_DAYS)
	if span < RATE_MIN_DAYS then return nil end
	local units = 0
	for day, n in pairs(e.days or {}) do
		if day > today - span and day <= today then units = units + n end
	end
	return units / span
end

local function Duration(sec)
	if sec < 3600 then return format("%d min", max(floor(sec / 60 + 0.5), 1)) end
	return format("%.1f h", sec / 3600)
end

---@param a table
---@param b table
local function ByPosts(a, b) return a.e.posts > b.e.posts end

function ns.SalesLines(limit)
	local sales = db and db.sales
	if not sales or not next(sales) then
		return { L["No own auctions recorded yet. They are recorded from now on when you post."] }
	end
	local list, lines = {}, {}
	for id, e in pairs(sales) do list[#list + 1] = { id = id, e = e } end
	tsort(list, ByPosts)
	local itemLink = ns.ItemLink
	for i = 1, min(#list, limit or #list) do
		local x = list[i]
		local e = x.e
		local ended = e.firstN + e.expired
		lines[i] = L["%s: posted %d×, sold %d of %d ended, first buyer after %s, last price %s"]:format(
			itemLink and itemLink(x.id) or select(2, GetItemInfo(x.id)) or x.id, e.posts, e.firstN, ended,
			e.firstN > 0 and Duration(e.firstSum / e.firstN) or "–",
			e.price and ns.Money(e.price) or "–")
		local perDay = ns.SoldPerDay(x.id)
		if perDay then lines[i] = lines[i] .. L[", sells about %.1f a day"]:format(perDay) end
	end
	return lines
end

function ns.PrintSales()
	for _, line in ipairs(ns.SalesLines(15)) do ns.Print(line) end
end

-- For the automated tests; unused in the game.
ns.salesTest = { Pattern = Pattern, OnPost = OnPost, ScanMail = ScanMail, Purge = Purge, Sold = Sold }
