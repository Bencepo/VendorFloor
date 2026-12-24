-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Price sharing in game (opt-in: first steps, a question at the auction house, Settings >
-- Community prices): VendorFloor players of one faction exchange the auction prices they saw
-- over a hidden addon channel. No website, no server. Only what a player saw on their own faction's auction house is sent (item,
-- median, low, day) plus their most frequent finds; others' data is never passed on.
--
--   ns.PeerPrice(itemID) -> median, low, players (nil below MIN_SENDERS players)
--   ns.PeerHot() -> item IDs other players find most often (2 or more players each)
--   ns.CommOwnPrice(itemID, median, low): called for every price of your own scans
--   ns.PeerNoVendor(itemID) -> true when NO_VENDOR_SENDERS players saw a merchant refuse it
--   ns.CommNoVendor(itemID): a merchant just refused the item (sent at once)
--   ns.PeerCounts() -> players heard in the last ONLINE_WINDOW seconds, players with prices
--     or finds in the last PRICE_DAYS days (both 0 while sharing is off)
--
-- Messages (prefix "VendorFloor", channel "VendorFloorHorde" / "VendorFloorAlliance"),
-- numbers in base 36, never longer than 250 characters:
--   1P<day> id,median,low id,median,low ...   prices seen on that day (days since 1970)
--   1F id,count id,count ...                   finds of the last 14 days
--   1N id id ...                               items a merchant refused this player (#65)
--   1Q                                        a player who just joined asks for prices
--   1S                                        "I answer that request" (two answers are enough)

local _, ns = ...
local L = ns.L
local floor, min, max, random = math.floor, math.min, math.max, math.random
local tconcat, tsort = table.concat, table.sort
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local PREFIX = "VendorFloor"
local MAX_LEN = 250
local SEND_GAP = 2.5           -- seconds between two own messages
local BACKOFF = 10             -- seconds to wait after the game refused a message
local ITEM_RESEND = 6 * 3600   -- an item's price is sent again at most every 6 hours
local OUT_PER_HOUR = 600       -- own prices sent per hour at most
local FIND_EVERY = 30 * 60     -- own top finds are sent every 30 minutes (never a live find)
local FIND_TOP = 40
local ANSWER_ITEMS = 150       -- prices in an answer to a request
local ANSWER_GAP = 10 * 60     -- answer at most one request in this time
local PRICE_DAYS = 7           -- other players' prices are kept and used this many days
local FIND_DAYS = 14
local PER_ITEM = 8             -- players kept per item
local MIN_SENDERS = 3          -- a shared price counts from this many players
local HOT_SENDERS = 2          -- a shared find counts from this many players
local NO_VENDOR_SENDERS = 3    -- a shared merchant refusal counts from this many players
local NO_VENDOR_DAYS = 90      -- shared refusals are kept this many days (resent every 30 minutes)
local NO_VENDOR_TOP = 100      -- own refused items sent at most
local NO_VENDOR_NEW = NO_VENDOR_TOP -- refused items new from one player taken per day
local IN_WINDOW, IN_PER_SENDER = 600, 400 -- entries taken from one player per 10 minutes
local JOIN_DELAY = 15          -- seconds after entering the world before joining (General & Co. first)
local ONLINE_WINDOW = 35 * 60  -- a player counts as sharing now when heard in this time (finds go every 30 min)
local MAX_PRICE, MAX_ID, MAX_COUNT = 10000000000, 2147483647, 100000

local Comm = {}
ns.Comm = Comm

local chan          -- name of the joined channel
local nextSend, budgetHour, budgetUsed = 0, 0, 0
local nextFinds = 0
local sendQueue = {}   -- messages waiting to go out
local outbox = {}      -- itemID -> { median, low }: own prices not sent yet
local sentAt = {}      -- itemID -> time the price was last sent
local inCount = {}     -- token -> { windowStart, entries }
local noVendorNew = {} -- token -> { day, refused items new from this player }
local answerAt, answersHeard, lastAnswer = nil, 0, -ANSWER_GAP
local asked = false
local priceCache, hotCache, hotAt = {}, nil, -1
local heard = {}       -- token -> time of the player's last message (this session only)
local weekCount, weekAt = 0, -1

local function Now() return time() end
local function Today() return floor(time() / 86400) end
local function Enabled() return db ~= nil and db.peerShare == true end

---------------------------------------------------------------------------
-- Encoding
---------------------------------------------------------------------------

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function B36(n)
	n = floor(n)
	if n <= 0 then return "0" end
	local t = {}
	while n > 0 do
		local r = n % 36
		t[#t + 1] = DIGITS:sub(r + 1, r + 1)
		n = floor(n / 36)
	end
	return tconcat(t):reverse()
end
Comm.B36 = B36

local function Num(s, limit)
	local n = tonumber(s, 36)
	if not n or n < 1 or n > limit or n ~= floor(n) then return nil end
	return n
end

-- Splits entries into messages of at most MAX_LEN characters, each starting with head.
local function Pack(head, entries, out)
	local parts, len = {}, #head
	for _, e in ipairs(entries) do
		if len + 1 + #e > MAX_LEN and parts[1] then
			out[#out + 1] = head .. tconcat(parts, " ")
			parts, len = {}, #head
		end
		parts[#parts + 1] = e
		len = len + 1 + #e
	end
	if parts[1] then out[#out + 1] = head .. tconcat(parts, " ") end
	return out
end
Comm.Pack = Pack

-- An item ID the game does not know (GetItemInfoInstant returns nil) is no real item.
local function IsItem(id)
	if not (C_Item and C_Item.GetItemInfoInstant) then return true end
	return C_Item.GetItemInfoInstant(id) ~= nil
end

-- Weapons and armour differ by item level and suffix: never shared (Community.lua).
local IsGear = ns.IsGearInstant

-- Entries in a message body (separated by spaces).
local function Words(body)
	local n = 0
	for _ in body:gmatch("%S+") do n = n + 1 end
	return n
end

---------------------------------------------------------------------------
-- Other players' data, kept per realm and faction (db.peers[key]). A player is kept only as
-- a short token: a hash of the character name with a random salt of this installation.
---------------------------------------------------------------------------

local function Token(sender)
	if not db.peerSalt then db.peerSalt = B36(random(1, 2147483646)) .. B36(time()) end
	local s, h = db.peerSalt .. sender, 5381
	for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483647 end
	return B36(h)
end
Comm.Token = Token

local function Store(create)
	local key = ns.RealmFactionKey and ns.RealmFactionKey()
	if not key or not db then return nil end
	if not db.peers then
		if not create then return nil end
		db.peers = {}
	end
	local st = db.peers[key]
	if not st and create then
		st = { p = {}, f = {}, n = {} }
		db.peers[key] = st
	end
	if st and not st.n and create then st.n = {} end -- stores from 1.6 and 1.7
	return st
end

-- Flat list per item: token, a, b, day, token, a, b, day, ... One entry per player, the
-- newest wins; beyond PER_ITEM players the oldest entry goes.
local function Put(list, tok, a, b, day)
	local oldest, oldestDay
	for i = 1, #list, 4 do
		if list[i] == tok then
			if day >= list[i + 3] then list[i + 1], list[i + 2], list[i + 3] = a, b, day end
			return
		end
		if not oldestDay or list[i + 3] < oldestDay then oldest, oldestDay = i, list[i + 3] end
	end
	if #list / 4 >= PER_ITEM then
		if day < oldestDay then return end
		list[oldest], list[oldest + 1], list[oldest + 2], list[oldest + 3] = tok, a, b, day
	else
		list[#list + 1], list[#list + 2], list[#list + 3], list[#list + 4] = tok, a, b, day
	end
end

-- Takes up to n entries from one player; false once the player sent too much.
local function Allow(tok, n)
	local now = Now()
	local c = inCount[tok]
	if not c or now - c[1] >= IN_WINDOW then
		c = { now, 0 }
		inCount[tok] = c
	end
	if c[2] + n > IN_PER_SENDER then return false end
	c[2] = c[2] + n
	return true
end

-- A refused item not known from this player yet: at most NO_VENDOR_NEW a day (an honest
-- player sends at most NO_VENDOR_TOP and resends the same ones).
local function AllowNoVendor(list, tok, today)
	for i = 1, #list, 4 do
		if list[i] == tok then return true end
	end
	local c = noVendorNew[tok]
	if not c or c[1] ~= today then
		c = { today, 0 }
		noVendorNew[tok] = c
	end
	if c[2] >= NO_VENDOR_NEW then return false end
	c[2] = c[2] + 1
	return true
end

local function Me(sender)
	local name = Ambiguate and Ambiguate(sender, "none") or sender:match("^[^%-]+")
	return name == (UnitName and UnitName("player"))
end

local function Median(list)
	local n = #list
	if n == 0 then return nil end
	tsort(list)
	if n % 2 == 1 then return list[(n + 1) / 2] end
	return floor((list[n / 2] + list[n / 2 + 1]) / 2 + 0.5)
end

local function QueueAnswer()
	local now = Now()
	if answerAt or now - lastAnswer < ANSWER_GAP then return end
	local own = db.share and ns.RealmFactionKey and db.share[ns.RealmFactionKey() or ""]
	if not (own and next(own.items or {})) then return end
	answerAt, answersHeard = now + random(3, 15), 0
end

function Comm.OnMessage(text, sender)
	if not Enabled() or type(text) ~= "string" or type(sender) ~= "string" or #text > 255 then return end
	if (issecretvalue and (issecretvalue(text) or issecretvalue(sender))) or Me(sender) then return end
	if text:sub(1, 1) ~= "1" then return end -- another protocol version
	local kind = text:sub(2, 2)
	heard[Token(sender)] = Now()
	if kind == "Q" then return QueueAnswer() end
	if kind == "S" then
		if answerAt then answersHeard = answersHeard + 1 end
		return
	end
	local st = Store(true)
	if not st then return end
	local tok, today = Token(sender), Today()
	if kind == "P" then
		local d, body = text:match("^1P(%w+) (.+)$")
		local day = d and tonumber(d, 36)
		if not day or day > today + 1 or day <= today - PRICE_DAYS then return end
		local n = Words(body)
		if n > 40 or not Allow(tok, n) then return end
		local got = 0
		for id, m, l in body:gmatch("(%w+),(%w+),(%w+)") do
			id, m, l = Num(id, MAX_ID), Num(m, MAX_PRICE), Num(l, MAX_PRICE)
			if id and m and l and l <= m and not IsGear(id) then
				st.p[id] = st.p[id] or {}
				Put(st.p[id], tok, m, l, day)
				priceCache[id] = nil
				got = got + 1
			end
		end
		if got > 0 then Comm.Received(tok, got) end
	elseif kind == "F" then
		local body = text:match("^1F (.+)$")
		if not body then return end
		local n = Words(body)
		if n > 40 or not Allow(tok, n) then return end
		for id, c in body:gmatch("(%w+),(%w+)") do
			id, c = Num(id, MAX_ID), Num(c, MAX_COUNT)
			if id and c and not IsGear(id) then
				st.f[id] = st.f[id] or {}
				Put(st.f[id], tok, c, 0, today)
			end
		end
		hotCache = nil
	elseif kind == "N" then
		local body = text:match("^1N (.+)$")
		if not body then return end
		local n = Words(body)
		if n > 60 or not Allow(tok, n) then return end
		for id in body:gmatch("%w+") do
			id = Num(id, MAX_ID)
			if id and IsItem(id) and AllowNoVendor(st.n[id] or {}, tok, today) then
				st.n[id] = st.n[id] or {}
				Put(st.n[id], tok, 1, 0, today)
			end
		end
	end
end

-- Refused at a merchant by NO_VENDOR_SENDERS or more players (last 90 days).
function ns.PeerNoVendor(id)
	if not Enabled() or type(id) ~= "number" then return false end
	local st = Store(false)
	local list = st and st.n and st.n[id]
	if not list then return false end
	local oldest, players = Today() - NO_VENDOR_DAYS + 1, 0
	for i = 1, #list, 4 do
		if list[i + 3] >= oldest then players = players + 1 end
	end
	return players >= NO_VENDOR_SENDERS
end

-- Median of the newest price of each player (last 7 days), outliers outside 0.25x to 4x of
-- it left out. Needs MIN_SENDERS players before and after the cut.
function ns.PeerPrice(id)
	if not Enabled() or type(id) ~= "number" then return nil end
	local c = priceCache[id]
	if c ~= nil then
		if c == false then return nil end
		return c[1], c[2], c[3]
	end
	local st = Store(false)
	local list = st and st.p[id]
	local result = false ---@type table|false
	if list then
		local oldest = Today() - PRICE_DAYS + 1
		local meds = {}
		for i = 1, #list, 4 do
			if list[i + 3] >= oldest then meds[#meds + 1] = { list[i + 1], list[i + 2] } end
		end
		if #meds >= MIN_SENDERS then
			local ms = {}
			for i, v in ipairs(meds) do ms[i] = v[1] end
			local mid = Median(ms)
			local keepM, keepL = {}, {}
			for _, v in ipairs(meds) do
				if v[1] >= mid / 4 and v[1] <= mid * 4 then
					keepM[#keepM + 1], keepL[#keepL + 1] = v[1], v[2]
				end
			end
			if #keepM >= MIN_SENDERS then
				local m, n = Median(keepM) or 0, #keepM
				result = { m, min(Median(keepL) or m, m), n }
			end
		end
	end
	priceCache[id] = result
	if result then return result[1], result[2], result[3] end
	return nil
end

-- Today's sharing for the header pill (Ben's option 1, Dec 24): the players whose prices came in
-- today (as tokens) and how many prices, kept in db.peerToday = { day, players = { token = true },
-- prices }, a new day starts empty.
local function TodayLog()
	if not db then return nil end
	local t, d = db.peerToday, Today()
	if type(t) ~= "table" or t.day ~= d or type(t.players) ~= "table" then
		t = { day = d, players = {}, prices = 0 }
		db.peerToday = t
	end
	return t
end

function Comm.Received(tok, n)
	local t = TodayLog()
	if not t then return end
	t.players[tok] = true
	t.prices = (t.prices or 0) + (n or 0)
	if ns.UpdateSharePill then ns.UpdateSharePill() end
	if ns.API then ns.API.PricesChanged() end
end

-- on: sharing switched on; players: distinct players with prices today; prices: prices received
-- today; sentAt: time() of your last price message (nil: none yet).
function ns.ShareToday()
	if not Enabled() then return false, 0, 0, db and db.peerSentAt or nil end
	local t = TodayLog()
	local n = 0
	for _ in pairs(t and t.players or {}) do n = n + 1 end
	return true, n, t and t.prices or 0, db.peerSentAt
end

-- Players sharing now (heard in the last ONLINE_WINDOW seconds) and players with prices or
-- finds of the last PRICE_DAYS days on this realm and faction (counted once a minute).
function ns.PeerCounts()
	if not Enabled() then return 0, 0 end
	local now, online = Now(), 0
	for tok, at in pairs(heard) do
		if now - at <= ONLINE_WINDOW then online = online + 1 else heard[tok] = nil end
	end
	if now - weekAt >= 60 then
		weekAt = now
		local st, seen, n = Store(false), {}, 0
		if st then
			local oldest = Today() - PRICE_DAYS + 1
			for _, part in ipairs({ st.p, st.f }) do
				for _, list in pairs(part) do
					for i = 1, #list, 4 do
						local tok = list[i]
						if list[i + 3] >= oldest and not seen[tok] then seen[tok], n = true, n + 1 end
					end
				end
			end
		end
		weekCount = n
	end
	return online, max(weekCount, online)
end

local function ByHot(a, b)
	if a[2] ~= b[2] then return a[2] > b[2] end
	if a[3] ~= b[3] then return a[3] > b[3] end
	return a[1] < b[1]
end

-- Items found by HOT_SENDERS or more players (last 14 days), most players first.
function ns.PeerHot()
	if not Enabled() then return {} end
	local now = Now()
	if hotCache and now - hotAt < 60 then return hotCache end
	local st, rows = Store(false), {}
	if st then
		local oldest = Today() - FIND_DAYS + 1
		for id, list in pairs(st.f) do
			local players, total = 0, 0
			for i = 1, #list, 4 do
				if list[i + 3] >= oldest then players, total = players + 1, total + list[i + 1] end
			end
			if players >= HOT_SENDERS then rows[#rows + 1] = { id, players, total } end
		end
	end
	tsort(rows, ByHot)
	hotCache, hotAt = {}, now
	for i = 1, min(#rows, 200) do hotCache[i] = rows[i][1] end
	return hotCache
end

-- Drops entries older than their window and items left empty (at login).
function Comm.Prune()
	if not (db and type(db.peers) == "table") then return end
	local today = Today()
	for key, st in pairs(db.peers) do
		for kind, days in pairs({ p = PRICE_DAYS, f = FIND_DAYS, n = NO_VENDOR_DAYS }) do
			for id, list in pairs(st[kind] or {}) do
				local keep = {}
				for i = 1, #list, 4 do
					if list[i + 3] > today - days then
						keep[#keep + 1], keep[#keep + 2], keep[#keep + 3], keep[#keep + 4] = list[i], list[i + 1], list[i + 2], list[i + 3]
					end
				end
				st[kind][id] = keep[1] and keep or nil
			end
		end
		if not (next(st.p or {}) or next(st.f or {}) or next(st.n or {})) then db.peers[key] = nil end
	end
	wipe(priceCache)
	hotCache = nil
end

---------------------------------------------------------------------------
-- Sending: own prices only, at most every SEND_GAP seconds, never in combat or instances.
---------------------------------------------------------------------------

-- Called for every price VendorFloor stores from your own faction's auction house.
function ns.CommOwnPrice(id, median, low)
	if not Enabled() or type(id) ~= "number" then return end
	outbox[id] = { median, low }
end

local function OwnStore()
	local key = ns.RealmFactionKey and ns.RealmFactionKey()
	return key and db.share and db.share[key]
end

local function FindCounts(own)
	local rows, oldest = {}, Today() - FIND_DAYS + 1
	for id, f in pairs(own and own.finds or {}) do
		local n = 0
		for day, c in pairs(f) do if day >= oldest and type(c) == "number" then n = n + c end end
		if n > 0 then rows[#rows + 1] = { id, min(n, MAX_COUNT) } end
	end
	tsort(rows, function(a, b)
		if a[2] ~= b[2] then return a[2] > b[2] end
		return a[1] < b[1]
	end)
	return rows
end

local function QueueFinds(own)
	local rows, entries = FindCounts(own), {}
	for i = 1, min(#rows, FIND_TOP) do entries[i] = B36(rows[i][1]) .. "," .. B36(rows[i][2]) end
	Pack("1F ", entries, sendQueue)
end

-- Own refused items (learned at a merchant, db.noVendor), lowest item IDs first.
local function QueueNoVendor()
	local ids = {}
	for id in pairs(db.noVendor or {}) do
		if type(id) == "number" and id >= 1 and id <= MAX_ID then ids[#ids + 1] = id end
	end
	if not ids[1] then return end
	tsort(ids)
	local entries = {}
	for i = 1, min(#ids, NO_VENDOR_TOP) do entries[i] = B36(ids[i]) end
	Pack("1N ", entries, sendQueue)
end

-- A merchant refused an item: tell the others right away.
function ns.CommNoVendor(id)
	if not Enabled() or type(id) ~= "number" or id < 1 or id > MAX_ID then return end
	sendQueue[#sendQueue + 1] = "1N " .. B36(id)
end

local function PriceEntry(id, v)
	local m = min(floor(v[1] + 0.5), MAX_PRICE)
	local l = min(floor(v[2] + 0.5), m)
	if m < 1 or l < 1 then return nil end
	return B36(id) .. "," .. B36(m) .. "," .. B36(l)
end

-- Own prices of today not sent within ITEM_RESEND: items with finds first, then the dearest.
local function QueueOutbox(now)
	if now - budgetHour >= 3600 then budgetHour, budgetUsed = now, 0 end
	local left = OUT_PER_HOUR - budgetUsed
	if left <= 0 or not next(outbox) then return end
	local own, hot = OwnStore(), {}
	for _, r in ipairs(FindCounts(own)) do hot[r[1]] = r[2] end
	local ids = {}
	for id, v in pairs(outbox) do
		if sentAt[id] and now - sentAt[id] < ITEM_RESEND then
			outbox[id] = nil
		else
			ids[#ids + 1] = { id, hot[id] or 0, v[1] }
		end
	end
	tsort(ids, function(a, b)
		if a[2] ~= b[2] then return a[2] > b[2] end
		if a[3] ~= b[3] then return a[3] > b[3] end
		return a[1] < b[1]
	end)
	local entries = {}
	for i = 1, min(#ids, left, 60) do
		local id = ids[i][1]
		local e = PriceEntry(id, outbox[id])
		if e then entries[#entries + 1] = e end
		outbox[id], sentAt[id] = nil, now
	end
	budgetUsed = budgetUsed + #entries
	Pack("1P" .. B36(Today()) .. " ", entries, sendQueue)
end

-- Answer to a request: own prices of today and yesterday (newest first), then top finds.
local function QueueAnswerData()
	local own = OwnStore()
	if not own then return end
	local today, byDay = Today(), {}
	for id, it in pairs(own.items or {}) do
		for day = today, today - 1, -1 do
			local v = it.d and it.d[day]
			if v then
				byDay[day] = byDay[day] or {}
				local t = byDay[day]
				t[#t + 1] = { id, v }
				break
			end
		end
	end
	sendQueue[#sendQueue + 1] = "1S"
	local left = ANSWER_ITEMS
	for day = today, today - 1, -1 do
		local rows = byDay[day] or {}
		tsort(rows, function(a, b)
			if a[2][1] ~= b[2][1] then return a[2][1] > b[2][1] end
			return a[1] < b[1]
		end)
		local entries = {}
		for i = 1, min(#rows, left) do
			local e = PriceEntry(rows[i][1], rows[i][2])
			if e then entries[#entries + 1] = e end
		end
		left = left - #entries
		Pack("1P" .. B36(day) .. " ", entries, sendQueue)
	end
	QueueFinds(own)
	QueueNoVendor()
end

local function ChannelName()
	local side = UnitFactionGroup and UnitFactionGroup("player")
	if side ~= "Horde" and side ~= "Alliance" then return nil end
	return "VendorFloor" .. side
end

local function ChannelID()
	if not chan then return nil end
	local id = GetChannelName and GetChannelName(chan)
	if type(id) == "number" and id > 0 then return id end
	return nil
end

local function CanSend()
	if InCombatLockdown and InCombatLockdown() then return false end
	if IsInInstance and IsInInstance() then return false end
	return ChannelID() ~= nil
end

local function SendNow(msg)
	local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, "CHANNEL", ChannelID())
	-- current clients return a result code (0: sent), older ones true or nothing
	if not ok or result == false or (type(result) == "number" and result ~= 0) then return false end
	return true
end

-- Runs every second.
function Comm.Pump()
	if not Enabled() or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
	local now = Now()
	if answerAt and now >= answerAt then
		-- in combat or an instance the answer would wait and go out stale with the next ones
		if answersHeard < 2 and CanSend() then QueueAnswerData() end
		answerAt, lastAnswer = nil, now
	end
	if not asked and ChannelID() then
		asked = true
		sendQueue[#sendQueue + 1] = "1Q"
	end
	if now < nextSend or not CanSend() then return end
	if not sendQueue[1] then
		if now >= nextFinds then
			nextFinds = now + FIND_EVERY
			QueueFinds(OwnStore())
			QueueNoVendor()
		end
		if not sendQueue[1] then QueueOutbox(now) end
	end
	local msg = sendQueue[1]
	if not msg then return end
	if SendNow(msg) then
		if msg:sub(1, 2) == "1P" then db.peerSentAt = now end
		table.remove(sendQueue, 1)
		nextSend = now + SEND_GAP
	else
		nextSend = now + BACKOFF
	end
end

---------------------------------------------------------------------------
-- The channel: joined with a delay after login, removed from every chat window, left
-- when sharing is turned off.
---------------------------------------------------------------------------

local function HideChannel(name)
	local remove = _G["ChatFrame_RemoveChannel"]
	for i = 1, tonumber(_G["NUM_CHAT_WINDOWS"]) or 10 do
		local frame = _G["ChatFrame" .. i]
		if frame then
			if remove then
				pcall(remove, frame, name)
			elseif frame.RemoveChannel then
				pcall(frame.RemoveChannel, frame, name)
			end
		end
	end
end

local function Join()
	if not Enabled() or not JoinTemporaryChannel then return end
	local name = ChannelName()
	if not name then return end
	chan = name
	if not ChannelID() then pcall(JoinTemporaryChannel, name) end
	HideChannel(name)
	if C_Timer then C_Timer.After(2, function() HideChannel(name) end) end
end

local function Leave()
	if chan and LeaveChannelByName then pcall(LeaveChannelByName, chan) end
	chan, asked = nil, false
	wipe(sendQueue)
	wipe(outbox)
	answerAt = nil
end

function ns.SetPeerShare(on)
	if not db then return end
	db.peerShare = on and true or false
	db.peerAsked = true
	if on then Join() else Leave() end
	wipe(priceCache)
	hotCache = nil
	if ns.UpdateSharePill then ns.UpdateSharePill() end
end

-- The question asked once at the auction house. BencepoUI's popup, not StaticPopupDialogs: the
-- game's popup frames are shared, and a dialog shown from addon code tainted Blizzard code that
-- read them later (Escape, the character frame; #115). Closing it without an answer (the x,
-- Escape) counts as No: nothing is shared, and the settings can turn it on.
local function AskPeers()
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (UI and UI.Confirm) then return end
	UI:Confirm(ns.ui and ns.ui.T, {
		title = "VendorFloor", key = "peers", width = 420,
		text = L["VendorFloor: share auction prices with other VendorFloor players of your faction?\n\nYou send the prices you see on your auction house and get theirs, so quick rounds start with the items that bring gold. Only item prices: no gold, purchases or ledger. Others see your character name as the sender, as with any addon message.\n\nYou can change this at any time in the settings."],
		accept = YES, cancel = NO,
		onAccept = function() ns.SetPeerShare(true) end,
		onCancel = function() ns.SetPeerShare(false) end,
	})
end
Comm.AskPeers = AskPeers

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("CHAT_MSG_ADDON")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:SetScript("OnEvent", function(_, event, prefix, text, channel, sender)
	if event == "CHAT_MSG_ADDON" then
		if prefix == PREFIX and channel == "CHANNEL" then pcall(Comm.OnMessage, text, sender) end
	elseif event == "PLAYER_ENTERING_WORLD" then
		local fresh = prefix or text -- isInitialLogin, isReloadingUi
		if fresh then
			if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
			pcall(Comm.Prune)
		end
		if C_Timer then C_Timer.After(fresh and JOIN_DELAY or 3, Join) end
	elseif event == "AUCTION_HOUSE_SHOW" then
		-- ask once, not before the first steps were seen
		if db and db.peerShare == nil and not db.peerAsked and db.introSeen and C_Timer then
			C_Timer.After(1, function()
				if db.peerShare == nil then AskPeers() end
			end)
		end
	end
end)
if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(1, function() pcall(Comm.Pump) end) end

-- for the tests
function Comm.Reset()
	chan, nextSend, budgetHour, budgetUsed, nextFinds = nil, 0, 0, 0, 0
	answerAt, answersHeard, lastAnswer, asked = nil, 0, -ANSWER_GAP, false
	wipe(sendQueue)
	wipe(outbox)
	wipe(sentAt)
	wipe(inCount)
	wipe(noVendorNew)
	wipe(priceCache)
	wipe(heard)
	weekCount, weekAt = 0, -1
	hotCache = nil
end
Comm.Join = Join
Comm.Queue = function() return sendQueue end
Comm.QueueNoVendor = QueueNoVendor
