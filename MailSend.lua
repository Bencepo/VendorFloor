-- VendorFloor: the Send page of the mailbox window (2.2; Ben, Dec 30). Left the characters of your own
-- (logged in once, or named by the game) and the last recipients, the one you write to most often chosen
-- already; right the letter. The subject fills itself from the gold and the items as long as none was typed.
--
-- More than 12 items: the game holds 12 per letter. While you compose, at most 11 lie in its slots, so a
-- right-click in the bags always finds a free one; the rest waits in S.queue. At sending each letter is
-- filled up to 12 from the queue, the next one goes out only after the server has confirmed the last.
-- Nothing is ever sent again by itself: a refusal or a missing answer ends the run and keeps the rest.
--
-- Sending is always your click: gold to somebody who is not your own character, C.O.D. and an unknown
-- recipient ask once more. The key and the macro never press this button (no ns.GoldButton here).
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local L = ns.L
local Kit = ns.Kit
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local S = {}
ns.MailSend = S
S.SLOTS = 12      -- items per letter
S.ANSWER = 10     -- seconds to wait for the server's answer to a letter
S.GAP = 0.3       -- between two letters: the game's own window clears its fields after each
S.LOG = 40        -- letters remembered
S.RECENT = 6      -- recipients listed below your characters
S.SUBJECT = 64    -- the longest subject the game takes
S.ROWS = 3        -- letters shown at once in the grid
S.queue = {}      -- items beyond the game's slots: { id, name, link, icon, count }

-- A value the game hides from addons counts as missing.
---@return any
local function Clean(v)
	if issecretvalue and issecretvalue(v) then return nil end
	return v
end

---------------------------------------------------------------------------
-- Names
---------------------------------------------------------------------------

-- "Arne-Smith" and "Arne Smith" are the same character: chat and mail do not agree on it.
local function Norm(name)
	return ((tostring(name or ""):lower():gsub("[%-%s]+", " "):gsub("^ ", ""):gsub(" $", "")))
end
S.Norm = Norm

-- Your full name. On Forever UnitName's second value is the surname, not a realm.
function S.Me()
	local unit = type(UnitNameUnmodified) == "function" and UnitNameUnmodified or UnitName
	local first, second = unit("player")
	local name, surname = Clean(first), Clean(second)
	if type(name) ~= "string" or name == "" then return nil end
	if type(surname) == "string" and surname ~= "" and surname ~= (GetRealmName and GetRealmName()) then return name .. " " .. surname end
	return name
end

local function Faction() return UnitFactionGroup and Clean((UnitFactionGroup("player"))) or nil end

-- Notes the character that is logged in.
function S.Remember()
	local name = S.Me()
	if not (db and name) or name == "Unknown" then return end
	db.chars = type(db.chars) == "table" and db.chars or {}
	db.chars[Norm(name)] = { name = name, class = UnitClass and select(2, UnitClass("player")) or nil,
		level = UnitLevel and UnitLevel("player") or nil, faction = Faction() }
end

-- Characters of this account the game itself suggests as recipients: so they are in the list before
-- VendorFloor has seen them logged in. Once per session.
local asked = false
function S.AskGame()
	local ask = rawget(_G, "GetAutoCompleteResults")
	if asked or not db or type(ask) ~= "function" then return end
	asked = true
	local own = {}
	for _, key in ipairs({ "LE_AUTOCOMPLETE_PRIORITY_ACCOUNT_CHARACTER", "LE_AUTOCOMPLETE_PRIORITY_ACCOUNT_CHARACTER_SAME_REALM" }) do
		local v = rawget(_G, key)
		if type(v) == "number" then own[v] = true end
	end
	if not next(own) then return end
	db.chars = type(db.chars) == "table" and db.chars or {}
	for b = 97, 122 do
		local ok, list = pcall(ask, string.char(b), 20, 1, true, rawget(_G, "AUTOCOMPLETE_FLAG_ALL") or 0xffffffff, 0)
		for _, r in ipairs(ok and type(list) == "table" and list or {}) do
			local name = type(r) == "table" and Clean(r.name)
			if type(name) == "string" and own[r.priority] and not db.chars[Norm(name)] then db.chars[Norm(name)] = { name = name } end
		end
	end
end

-- Class and level of characters VendorFloor has not seen logged in yet, from what other addons know of them
-- (Ben, Dec 31: five of his seven stood there white and without a level): Bonanza's list (first name and
-- surname apart, class, level), Syndicator's API (class and faction, no level). Only gaps are filled, the
-- login puts its own data over it.
function S.Borrow()
	if not (db and type(db.chars) == "table") then return end
	local function Fill(name, class, level, faction)
		local c = type(name) == "string" and db.chars[Norm(name)]
		if not c then return end
		c.class = c.class or type(class) == "string" and class or nil
		c.level = c.level or tonumber(level)
		c.faction = c.faction or type(faction) == "string" and faction or nil
	end
	local rested = rawget(_G, "BonanzaRested")
	for _, o in pairs(type(rested) == "table" and type(rested.chars) == "table" and rested.chars or {}) do
		if type(o) == "table" and type(o.name) == "string" then
			Fill(type(o.realm) == "string" and o.realm ~= "" and o.name .. " " .. o.realm or o.name, o.class, o.level)
		end
	end
	pcall(function()
		local api = rawget(_G, "Syndicator").API
		for _, key in ipairs(api.GetAllCharacters()) do
			local d = api.GetByCharacterFullName(key).details
			if type(d) == "table" then Fill(d.character, d.className, nil, d.faction) end
		end
	end)
end

function S.Own(name) return db ~= nil and type(db.chars) == "table" and db.chars[Norm(name)] ~= nil end

---------------------------------------------------------------------------
-- Who you write to
---------------------------------------------------------------------------

function S.Log(to)
	if not (db and to and to ~= "") then return end
	db.mailLog = type(db.mailLog) == "table" and db.mailLog or {}
	local log = db.mailLog
	log[#log + 1] = { to = to, from = S.Me(), at = time() }
	while #log > S.LOG do table.remove(log, 1) end
end

-- Letters per recipient, { [norm] = { name, n, at } }: this character's own ones, or everybody's.
local function Counts(mine)
	local me, out = Norm(S.Me()), {}
	for _, x in ipairs(db and type(db.mailLog) == "table" and db.mailLog or {}) do
		local key = Norm(x.to)
		local char = type(db.chars) == "table" and db.chars[key]
		local foreign = char and char.faction and Faction() and char.faction ~= Faction()
		if key ~= me and not foreign and (not mine or Norm(x.from) == me) then
			local c = out[key] or { name = x.to, n = 0, at = 0 }
			c.name, c.n, c.at = x.to, c.n + 1, max(c.at, x.at or 0)
			out[key] = c
		end
	end
	return out
end

-- The recipient chosen when the page opens: the one this character writes to most often (a tie: the
-- latest), else the whole account's, else your only other character.
function S.Favourite()
	for _, mine in ipairs({ true, false }) do
		local best
		for _, c in pairs(Counts(mine)) do
			if not best or c.n > best.n or c.n == best.n and c.at > best.at then best = c end
		end
		if best then return best.name end
	end
	local chars = S.Chars()
	return #chars == 1 and chars[1].name or nil
end

-- Your other characters of this faction, the most used first.
function S.Chars()
	local me, side, counts, out = Norm(S.Me()), Faction(), Counts(false), {}
	for key, c in pairs(db and type(db.chars) == "table" and db.chars or {}) do
		if key ~= me and not c.hidden and not (c.faction and side and c.faction ~= side) then
			out[#out + 1] = { key = key, name = c.name, class = c.class, level = c.level, n = counts[key] and counts[key].n or 0 }
		end
	end
	table.sort(out, function(a, b)
		if a.n ~= b.n then return a.n > b.n end
		if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
		return a.name < b.name
	end)
	return out
end

-- The last recipients who are not your own characters, the latest first.
function S.Recent()
	local out = {}
	for key, c in pairs(Counts(false)) do if not S.Own(key) then out[#out + 1] = c end end
	table.sort(out, function(a, b)
		if a.at ~= b.at then return a.at > b.at end
		return a.name < b.name
	end)
	while #out > S.RECENT do out[#out] = nil end
	return out
end

-- Friends and guild, { [norm] = name }.
local function Contacts()
	local out = {}
	local function Add(name) name = Clean(name) if type(name) == "string" and name ~= "" then out[Norm(name)] = name end end
	pcall(function()
		for i = 1, tonumber(C_FriendList.GetNumFriends()) or 0 do
			local info = C_FriendList.GetFriendInfoByIndex(i)
			Add(info and info.name)
		end
	end)
	pcall(function()
		for i = 1, min(tonumber((GetNumGuildMembers())) or 0, 1000) do Add((GetGuildRosterInfo(i))) end
	end)
	return out
end

-- Somebody you know: a character of yours, a friend, the guild, or written to before.
function S.Known(name)
	local key = Norm(name)
	return S.Own(key) or Counts(false)[key] ~= nil or Contacts()[key] ~= nil
end

local function ClassIcon(class) return class and "Interface\\Icons\\ClassIcon_" .. class or nil end
-- { r, g, b } of a class; nil: the list's own text colour.
local function ClassColor(class)
	local colors = rawget(_G, "RAID_CLASS_COLORS")
	local c = class and type(colors) == "table" and colors[class]
	return c and { c.r, c.g, c.b } or nil
end
local PERSON = "Interface\\Icons\\INV_Letter_15"

-- Suggestions for the recipient field: yours, the last ones, friends and guild, then the game's own.
function S.Suggest(text)
	local key, out, seen = Norm(text), {}, { [Norm(S.Me())] = true }
	if key == "" then return out end
	local function Add(name, icon)
		local n = Norm(name)
		if #out < 8 and not seen[n] and (n:find(key, 1, true) == 1 or n:find(" " .. key, 1, true)) then
			seen[n] = true
			out[#out + 1] = { name = name, icon = icon or PERSON }
		end
	end
	for _, c in ipairs(S.Chars()) do Add(c.name, ClassIcon(c.class)) end
	for _, c in ipairs(S.Recent()) do Add(c.name) end
	local others = {}
	for _, name in pairs(Contacts()) do others[#others + 1] = name end
	table.sort(others)
	for _, name in ipairs(others) do Add(name) end
	return out
end

---------------------------------------------------------------------------
-- The items
---------------------------------------------------------------------------

local InBrackets = ns.LinkName
local function ItemString(link) return type(link) == "string" and link:match("item:[^|]+") or nil end
-- the same kind of stack: item ID, name (a random suffix is only in it) and size
local function Key(id, name, count) return id .. "|" .. (name or "") .. "|" .. count end

-- What lies in slot i of the game's letter, or nil.
local function Slot(i)
	local name, itemID, icon, count = GetSendMailItem(i)
	local id = Clean(itemID)
	if not id then return nil end
	local link = GetSendMailItemLink and Clean(GetSendMailItemLink(i)) or nil
	return { slot = i, id = id, name = InBrackets(link) or Clean(name), link = link, icon = icon, count = Clean(count) or 1 }
end

local function Slots()
	local out = {}
	for i = 1, S.SLOTS do out[#out + 1] = Slot(i) end
	return out
end

local function FreeSlot()
	for i = 1, S.SLOTS do if not Slot(i) then return i end end
end

-- Everything to be sent: the game's slots, then the queue.
function S.Items()
	local out = Slots()
	for _, e in ipairs(S.queue) do out[#out + 1] = e end
	return out
end

local function EachStack(fn)
	local last = Enum and Enum.BagIndex and tonumber(Enum.BagIndex.ReagentBag) or 5
	for bag = 0, last do
		for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.itemID and fn(info, bag, slot) then return end
		end
	end
end

-- An item right-clicked twice, or gone from the bags: never more entries than there are such stacks.
local function Prune()
	if #S.queue == 0 then return false end
	local stacks = {}
	EachStack(function(info)
		local key = Key(info.itemID, InBrackets(info.hyperlink), info.stackCount or 1)
		stacks[key] = (stacks[key] or 0) + 1
	end)
	local function Use(e)
		local key = Key(e.id, e.name, e.count)
		stacks[key] = (stacks[key] or 0) - 1
		return stacks[key] >= 0
	end
	for _, e in ipairs(Slots()) do Use(e) end
	local kept, dropped = {}, false
	for _, e in ipairs(S.queue) do if Use(e) then kept[#kept + 1] = e else dropped = true end end
	S.queue = kept
	return dropped
end

-- After every change of the letter: the 12th item moves into the queue, so the next one finds room.
local had, syncing = {}, false
function S.Sync()
	if S.job or syncing or not S.on then return end
	syncing = true
	local list = Slots()
	if #list >= S.SLOTS then
		local e = list[#list]
		for _, x in ipairs(list) do if not had[x.slot] then e = x end end
		ClickSendMailItemButton(e.slot, true)
		if CursorHasItem and CursorHasItem() then ClearCursor() end
		if not Slot(e.slot) then
			e.slot = nil
			S.queue[#S.queue + 1] = e
		end
	end
	if Prune() then S.said = L["That item is in the letter already."] end
	had = {}
	for _, x in ipairs(Slots()) do had[x.slot] = true end
	syncing = false
	S.Changed()
end

function S.Remove(e)
	if S.job then return end
	if e.slot then
		ClickSendMailItemButton(e.slot, true)
		if CursorHasItem and CursorHasItem() then ClearCursor() end
		had[e.slot] = nil
	else
		for i, x in ipairs(S.queue) do if x == e then table.remove(S.queue, i) break end end
	end
	S.said = nil
	S.Changed()
end

-- An item dropped from the cursor.
function S.Drop()
	if S.job or not (CursorHasItem and CursorHasItem()) then return false end
	local i = FreeSlot()
	if i then ClickSendMailItemButton(i) end
	return true
end

---------------------------------------------------------------------------
-- Gold, subject, postage
---------------------------------------------------------------------------

-- The gold field: a plain number means gold ("5" = 5g), else "5g 20s". nil: not understood.
function S.ReadGold(text)
	text = (text or ""):gsub("%s+$", ""):gsub("^%s+", "")
	if text == "" then return 0 end
	local plain = tonumber((text:gsub(",", ".")))
	if plain then return plain >= 0 and floor(plain * 10000 + 0.5) or nil end
	return ns.ParseMoney(text)
end

-- An amount without colours, for a subject.
function S.Coins(copper)
	local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
	local out = {}
	if g > 0 then out[#out + 1] = g .. ns.GOLD end
	if s > 0 then out[#out + 1] = s .. ns.SILVER end
	if c > 0 or #out == 0 then out[#out + 1] = c .. ns.COPPER end
	return table.concat(out, " ")
end

-- Cut to n bytes, never inside a letter.
local function Cut(text, n)
	if #text <= n then return text end
	while n > 0 and (text:byte(n + 1) or 0) >= 128 and (text:byte(n + 1) or 0) < 192 do n = n - 1 end
	return (text:sub(1, n):gsub("%s+$", ""))
end

function S.Auto(items, money, body)
	local kinds, by = {}, {}
	for _, e in ipairs(items) do
		local name = e.name or ("item " .. e.id)
		local k = by[e.id .. "|" .. name]
		if not k then
			k = { name = name, count = 0 }
			by[e.id .. "|" .. name], kinds[#kinds + 1] = k, k
		end
		k.count = k.count + e.count
	end
	local gold = money > 0 and S.Coins(money) or nil
	if #kinds == 0 then return gold or Cut((body or ""):match("^%s*([^\r\n]*)") or "", 40) end
	local tail = kinds[1].count > 1 and (" (%d)"):format(kinds[1].count) or ""
	local more = #kinds > 1 and "%s" .. L[" and %d more"]:format(#kinds - 1) or "%s"
	local head = gold and gold .. " + " or ""
	local room = S.SUBJECT - #head - #tail - (#more - 2)
	return head .. more:format(Cut(kinds[1].name, max(room, 8)) .. tail)
end

-- The subject of letter i of n with these items.
local function Subject(typed, i, n, items, money, body)
	if typed and typed ~= "" then
		local tail = n > 1 and (" (%d/%d)"):format(i, n) or ""
		return Cut(typed, S.SUBJECT - #tail) .. tail
	end
	return S.Auto(items, money, body)
end

-- What all letters cost: the game prices the one in its slots, by its items.
function S.Postage(count)
	local price = GetSendMailPrice and tonumber(Clean(GetSendMailPrice())) or 0
	return floor(price / max(#Slots(), 1)) * max(count, 1)
end

---------------------------------------------------------------------------
-- The draft
---------------------------------------------------------------------------

local function Trim(s) return (s or ""):match("^%s*(.-)%s*$") end

-- The letter as it stands: { to, gold, cod, items, letters, body, typed, reason (why it cannot go) }.
function S.Draft()
	local p = S.page
	local d = { to = Trim(p.to:GetText()), body = Trim(p.body:GetText()), typed = S.typed and Trim(p.subject:GetText()) or nil, items = S.Items() }
	local amount = S.ReadGold(p.gold:GetText())
	d.cod = S.codOn and (amount or 0) or 0
	d.gold = S.codOn and 0 or amount or 0
	d.letters = max(ceil(#d.items / S.SLOTS), 1)
	d.postage = S.Postage(#d.items)
	if d.to == "" then d.reason = L["Choose who it is for."]
	elseif Norm(d.to) == Norm(S.Me()) then d.reason = L["You cannot write to yourself."]
	elseif not amount then d.reason = L["Amount not recognised. Examples: 5 (gold), 5%s 20%s"]:format(ns.GOLD, ns.SILVER)
	elseif S.codOn and #d.items == 0 then d.reason = L["C.O.D. needs an item in the letter."]
	elseif S.codOn and d.cod == 0 then d.reason = L["Enter what the recipient has to pay."]
	elseif S.codOn and d.letters > 1 then d.reason = L["C.O.D. works with at most %d items."]:format(S.SLOTS)
	elseif #d.items == 0 and d.gold == 0 and d.body == "" then d.reason = L["Right-click items in your bags, or enter gold or a message."]
	elseif GetMoney and (GetMoney() or 0) < d.gold + d.postage then d.reason = L["Not enough gold for the letter and its postage."]
	elseif ns.Mailbox.Running() then d.reason = L["Collecting your mail first."] end
	return d
end

-- The question before a letter that could hurt, or nil.
local function Question(d)
	if S.unsure then return L["No answer last time. Send again?"] end
	if d.cod > 0 then return L["Send, %s to pay?"]:format(S.Coins(d.cod)) end
	if S.Own(d.to) then return nil end
	if d.gold > 0 then return L["Send %s to %s?"]:format(S.Coins(d.gold), d.to) end
	if not S.Known(d.to) then return L["Send to %s?"]:format(d.to) end
end

local function Signature(d) return table.concat({ Norm(d.to), d.gold, d.cod, #d.items, S.unsure and 1 or 0 }, "|") end

function S.Click()
	if S.job then return S.Stop(L["Stopped. What is left is still here."]) end
	local d = S.Draft()
	if d.reason then return S.Changed() end
	local q, sign = Question(d), Signature(d)
	if q and S.asked ~= sign then
		S.asked = sign
		return S.Changed()
	end
	S.Send(d)
end

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------

local driver = CreateFrame("Frame")
driver:Hide()

function S.Send(d)
	S.asked, S.said, S.unsure, S.failedAt = nil, nil, nil, nil
	S.job = { to = d.to, gold = d.gold, cod = d.cod, body = d.body, typed = d.typed, i = 1, n = d.letters, phase = "fill", at = 0, tries = 0 }
	driver:Show()
	S.Changed()
	S.Step()
end

function S.Stop(msg)
	local j = S.job
	if not j then return end
	-- a letter on its way when you stop: its answer still counts
	S.open = j.phase == "sent" and j or nil
	S.job, S.said = nil, msg
	driver:Hide()
	if S.on then S.Sync() end
end

-- Puts the queue's next item into the letter: true (in), false (not yet), or nil and why.
local function Fill(j, now)
	local w = j.wait
	if w then
		local x = Slot(w.slot)
		if x and x.id == w.e.id then
			table.remove(S.queue, 1)
			j.wait, j.tries = nil, 0
			return true
		end
		if now - w.at < 1.5 then return false end
		j.wait, j.tries = nil, j.tries + 1
		if j.tries >= 3 then return nil, L["%s could not be attached."]:format(w.e.name or "?") end
	end
	local e, bagAt, slotAt, locked = S.queue[1], nil, nil, false
	local want, exact = Key(e.id, e.name, e.count), ItemString(e.link)
	EachStack(function(info, bag, slot)
		if Key(info.itemID, InBrackets(info.hyperlink), info.stackCount or 1) ~= want then return end
		if info.isLocked then locked = true return end
		if not bagAt or ItemString(info.hyperlink) == exact then bagAt, slotAt = bag, slot end
		return exact ~= nil and ItemString(info.hyperlink) == exact
	end)
	if not (bagAt and slotAt) then
		j.lockAt = j.lockAt or now
		if locked and now - j.lockAt < 3 then return false end -- the server is still busy with it
		return nil, L["%s is no longer in your bags."]:format(e.name or "?")
	end
	j.lockAt = nil
	local free = FreeSlot()
	ClearCursor()
	C_Container.PickupContainerItem(bagAt, slotAt)
	ClickSendMailItemButton(free)
	if CursorHasItem and CursorHasItem() then ClearCursor() end
	j.wait = { e = e, slot = free, at = now }
	return Slot(free) ~= nil and Fill(j, now) or false
end

local function Deliver(j, now)
	local items = Slots()
	local first = j.i == 1
	local gold, cod, body = first and j.gold or 0, first and j.cod or 0, first and j.body or ""
	if (GetMoney and GetMoney() or 0) < gold + (GetSendMailPrice and GetSendMailPrice() or 0) then
		return S.Stop(L["Not enough gold for the letter and its postage."])
	end
	SetSendMailMoney(gold)
	SetSendMailCOD(cod)
	j.phase, j.sentAt, j.err = "sent", now, nil
	S.lastTo = first and j.to or nil
	SendMail(j.to, Subject(j.typed, j.i, j.n, items, gold, body), body)
	-- the hook below noted the name: a further letter of the same run is not one more letter to them
	if not first then S.lastTo = nil end
	S.Changed()
end

function S.Step()
	local j = S.job
	if not j then return driver:Hide() end
	local now = GetTime()
	if now < j.at then return end
	if j.phase == "sent" then
		if now - j.sentAt > S.ANSWER then
			S.unsure = true
			S.Stop(L["No answer from the mailbox. Check what arrived before you send again."])
		end
		return
	end
	-- the last letter's items have to be out of the slots first
	if j.clear then
		if #Slots() > 0 and now < j.clear then return end
		j.clear = nil
	end
	while #S.queue > 0 and FreeSlot() do
		local ok, why = Fill(j, now)
		if ok == nil then return S.Stop(why) end
		if not ok then return end
	end
	Deliver(j, now)
end
driver:SetScript("OnUpdate", S.Step)

-- The server has taken the letter.
function S.Sent()
	if S.lastTo then S.Log(S.lastTo) S.lastTo = nil end
	local j = S.job or S.open
	if not (j and j.phase == "sent") then return end
	local late = j ~= S.job
	S.open, S.unsure, had = nil, nil, {}
	-- its gold and message are gone: never a second time
	if j.i == 1 then
		S.page.gold:SetText("")
		S.page.body:SetText("")
		S.codOn = false
	end
	if #S.queue > 0 and not late then
		j.i, j.phase = j.i + 1, "fill"
		j.at = GetTime() + S.GAP
		j.clear = j.at + 2
		return S.Changed()
	end
	S.job = nil
	driver:Hide()
	if #S.queue == 0 then
		S.typed = false
		S.page.subject:SetText("")
	end
	S.said = j.n > 1 and L["%d letters sent to %s."]:format(j.i, j.to) or L["Sent to %s."]:format(j.to)
	S.sentAt = GetTime()
	S.Changed()
end

function S.Failed()
	local j = S.job
	if not (j and j.phase == "sent") then return end
	S.lastTo, S.failedAt = nil, GetTime()
	j.phase = "failed"
	S.Stop(j.err or L["The letter was not sent."])
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------

local LIST, LABEL, SIZE = 196, 64, 32 -- the list's width, the labels' and an item's

local function Hint(box, text)
	local fs = Kit.Text(box, { color = ns.C.muted })
	fs:SetPoint("LEFT", 8, 0)
	fs:SetText(text)
	function box:PaintHint() fs:SetShown((self:GetText() or "") == "" and not self:HasFocus()) end
	box:HookScript("OnEditFocusGained", function() fs:Hide() end)
	box:HookScript("OnEditFocusLost", box.PaintHint)
	return fs
end

local function Label(page, text, y)
	local fs = Kit.Text(page, { color = ns.C.muted, width = LABEL - 6 })
	fs:SetPoint("TOPLEFT", LIST + 12, y - 6)
	Kit.Fit(fs, text)
end

local function ItemButton(page, i)
	local b = CreateFrame("Button", nil, page.grid, "BackdropTemplate")
	b:SetSize(SIZE, SIZE)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetPoint("TOPLEFT", 1, -1)
	b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	b.count = Kit.Text(b, { template = "NumberFontNormalSmall", justify = "RIGHT" })
	b.count:SetPoint("BOTTOMRIGHT", -2, 2)
	b:SetScript("OnClick", function(self)
		if S.Drop() then return end
		if self.e then S.Remove(self.e) end
	end)
	b:SetScript("OnReceiveDrag", S.Drop)
	b:SetScript("OnMouseWheel", function(_, delta) S.Scroll(delta) end)
	b:SetScript("OnEnter", function(self)
		if not self.e then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if not (self.e.link and pcall(GameTooltip.SetHyperlink, GameTooltip, self.e.link)) then GameTooltip:SetText(self.e.name or "?", 1, 1, 1) end
		GameTooltip:AddLine(L["Click: take it out of the letter."], 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	ns.TipGone(b)
	page.items[i] = b
end

function S.Scroll(delta)
	S.offset = max(min((S.offset or 0) - delta, ceil((#S.Items() + 1) / S.SLOTS) - S.ROWS), 0)
	S.Changed()
end

function S.Build(parent)
	if S.page then return S.page end
	local C = ns.C
	local page = CreateFrame("Frame", nil, parent)
	page:SetAllPoints()
	page:Hide()
	S.page = page

	page.list = Kit.Table(page, { { title = L["Your characters"], head = "CENTER" } }, 34)
	page.list:SetPoint("TOPLEFT")
	page.list:SetPoint("BOTTOMLEFT")
	page.list:SetWidth(LIST)

	local x = LIST + 12 + LABEL
	local width = ns.Mailbox.W - 24 - x
	local function Field(y, w)
		local box = Kit.Edit(page, w or width)
		box:SetPoint("TOPLEFT", x, y)
		box:HookScript("OnTextChanged", function(_, user) if user then S.Typed(box) end end)
		return box
	end
	Label(page, L["To"], 0)
	page.to = Field(0)
	Hint(page.to, L["Name, or choose one on the left"])
	page.to:SetScript("OnEnterPressed", function(box)
		if box.suggest and box.suggest:IsShown() then box.suggest:Take() end
		box:ClearFocus()
	end)
	page.to:SetScript("OnTabPressed", function() page.subject:SetFocus() end)
	if ns.SuggestBox then ns.SuggestBox(page.to, { source = S.Suggest, names = true, delay = 0.1, onTake = function() S.Typed(page.to) end }) end
	Label(page, L["Subject"], -30)
	page.subject = Field(-30)
	page.subject:SetMaxLetters(S.SUBJECT)
	Hint(page.subject, L["Fills itself from gold and items"])
	page.subject:SetScript("OnEnterPressed", page.subject.ClearFocus)
	page.subject:SetScript("OnTabPressed", function() page.body:SetFocus() end)

	-- the items: one line per letter
	Label(page, L["Items"], -62)
	page.count = Kit.Text(page, { color = C.muted, width = width })
	page.count:SetPoint("TOPLEFT", x, -68)
	page.grid = CreateFrame("Frame", nil, page)
	page.grid:SetPoint("TOPLEFT", LIST + 12, -86)
	-- as wide as the fields above and below
	local wide = ns.Mailbox.W - 24 - LIST - 12
	local step = (wide - SIZE) / (S.SLOTS - 1)
	page.grid:SetSize(wide, S.ROWS * (SIZE + 3))
	page.items = {}
	for i = 1, S.SLOTS * S.ROWS do
		ItemButton(page, i)
		page.items[i]:SetPoint("TOPLEFT", ((i - 1) % S.SLOTS) * step, -floor((i - 1) / S.SLOTS) * (SIZE + 3))
	end

	-- gold, or what the recipient has to pay
	local go = ns.FlatButton(page, 230, 36, "primary")
	go:SetPoint("BOTTOMRIGHT")
	go:SetScript("OnClick", S.Click)
	if ns.CentreText then ns.CentreText(go) end
	page.go = go
	page.status = Kit.Text(page, { color = C.muted, wrap = true })
	page.status:SetPoint("BOTTOMLEFT", LIST + 12, 0)
	page.status:SetPoint("RIGHT", go, "LEFT", -10, 0)
	page.status:SetHeight(36)
	page.gold = Kit.Edit(page, 130)
	page.gold:SetPoint("BOTTOMLEFT", x, 48)
	page.gold:HookScript("OnTextChanged", function(_, user) if user then S.Typed(page.gold) end end)
	page.gold:SetScript("OnEnterPressed", page.gold.ClearFocus)
	Hint(page.gold, ("5%s 20%s"):format(ns.GOLD, ns.SILVER))
	page.goldLabel = Kit.Text(page, { color = C.muted, width = LABEL - 6 })
	page.goldLabel:SetPoint("BOTTOMLEFT", LIST + 12, 54)
	page.goldLabel:SetText(L["Gold"])
	page.pay = ns.Segmented(page, { { key = "send", label = L["Send it"] }, { key = "cod", label = L["C.O.D."] } },
		function() return S.codOn and "cod" or "send" end, function(key)
			if S.job then return end
			S.codOn = key == "cod"
			S.Changed()
		end, function(tt)
			tt:AddLine(L["C.O.D."])
			tt:AddLine(L["The recipient has to pay this amount to get the items."], 1, 1, 1, true)
		end)
	page.pay:SetPoint("LEFT", page.gold, "RIGHT", 10, 0)

	-- the message
	Label(page, L["Message"], -196)
	local well = Kit.Panel(page, C.well)
	well:SetPoint("TOPLEFT", x, -196)
	well:SetPoint("BOTTOMRIGHT", 0, 82)
	well:EnableMouse(true)
	local scroll = CreateFrame("ScrollFrame", nil, well)
	scroll:SetPoint("TOPLEFT", 8, -6)
	scroll:SetPoint("BOTTOMRIGHT", -8, 6)
	local body = CreateFrame("EditBox", nil, scroll)
	body:SetMultiLine(true)
	body:SetAutoFocus(false)
	body:SetFontObject("GameFontHighlight")
	body:SetWidth(width - 16)
	body:SetMaxLetters(500)
	body:SetScript("OnEscapePressed", body.ClearFocus)
	body:SetScript("OnTextChanged", function(_, user) if user then S.Typed(body) end end)
	-- the line you write on stays in view
	body:SetScript("OnCursorChanged", function(_, _, y, _, h)
		y = -y
		local at, room = scroll:GetVerticalScroll(), scroll:GetHeight()
		if y < at then scroll:SetVerticalScroll(y) elseif y + h > at + room then scroll:SetVerticalScroll(y + h - room) end
	end)
	scroll:SetScrollChild(body)
	well:SetScript("OnMouseDown", function() body:SetFocus() end)
	page.body = body
	return page
end

-- A field was typed in.
function S.Typed(box)
	if box == S.page.subject then S.typed = Trim(box:GetText()) ~= "" end
	S.said, S.asked = nil, nil
	S.Changed()
end

function S.To(name)
	if S.job then return end
	S.page.to:SetText(name)
	S.page.to:ClearFocus()
	S.Typed(S.page.to)
end

local function People(to)
	local rows, key = {}, Norm(to)
	local muted = ns.C.muted
	for _, c in ipairs(S.Chars()) do
		local names = rawget(_G, "LOCALIZED_CLASS_NAMES_MALE")
		local class = c.class and type(names) == "table" and names[c.class] or c.class
		rows[#rows + 1] = { icon = ClassIcon(c.class) or PERSON, cells = { c.level and c.name .. " (" .. floor(c.level) .. ")" or c.name },
			colors = { ClassColor(c.class) }, selected = c.key == key,
			onClick = function(_, button)
				if button == "RightButton" then
					db.chars[c.key].hidden = true
					S.Changed()
				else
					S.To(c.name)
				end
			end,
			tip = function() return { c.name, class or L["Your character"], c.n > 0 and L["Letters lately: %d"]:format(c.n) or L["No letter lately."], L["Right-click: take it off this list."] } end }
	end
	local recent = S.Recent()
	if #rows == 0 then rows[1] = { wide = true, dim = true, cells = { L["A character shows here after its first login."] }, colors = { muted } } end
	if #recent > 0 then
		rows[#rows + 1] = { wide = true, center = true, cells = { L["Written to lately"] }, colors = { muted } }
		for _, c in ipairs(recent) do
			rows[#rows + 1] = { icon = PERSON, cells = { c.name }, selected = Norm(c.name) == key, onClick = function() S.To(c.name) end }
		end
	end
	return rows
end

-- Draws the page; the subject follows as long as none was typed.
function S.Changed()
	local page = S.page
	if not (page and S.on) then return end
	local C, j, d = ns.C, S.job, S.Draft()
	if not S.typed and not (j and j.phase == "sent") then
		local first = {}
		for i = 1, min(#d.items, S.SLOTS) do first[i] = d.items[i] end
		page.subject:SetText(S.Auto(first, d.gold, d.body))
	end
	page.list:SetRows(People(d.to))
	for _, box in ipairs({ page.to, page.subject, page.gold }) do box:PaintHint() box:SetEnabled(not j) end
	page.body:SetEnabled(not j)
	page.pay:Update()

	local offset = min(S.offset or 0, max(ceil((#d.items + 1) / S.SLOTS) - S.ROWS, 0))
	S.offset = offset
	for i, b in ipairs(page.items) do
		local e = d.items[offset * S.SLOTS + i]
		b.e = e
		ns.Flat(b, C.well, C.line)
		b.icon:SetShown(e ~= nil)
		if e then b.icon:SetTexture(e.icon or 134400) end
		b.count:SetText(e and e.count > 1 and e.count or "")
		b:SetAlpha(e and 1 or 0.6)
	end
	local n = #d.items
	Kit.Fit(page.count, n == 0 and L["Right-click them in your bags. More than %d go out in several letters."]:format(S.SLOTS)
		or d.letters > 1 and L["%d items in %d letters"]:format(n, d.letters) or n == 1 and L["1 item"] or L["%d items"]:format(n))

	local q = S.asked and S.asked == Signature(d) and Question(d) or nil
	page.go:SetText(j and L["Stop"] or q or d.letters > 1 and L["Send %d letters"]:format(d.letters) or L["Send"])
	page.go:SetEnabled(j ~= nil or d.reason == nil)
	local cost = L["Postage"] .. " " .. ns.Money(d.postage)
	page.status:SetText(j and (j.n > 1 and L["Letter %d of %d …"]:format(j.i, j.n) or L["Sending …"]) or S.said or d.reason or cost)
end

---------------------------------------------------------------------------
-- The visit
---------------------------------------------------------------------------

function S.Show(on)
	S.on = on and true or false
	if S.page then S.page:SetShown(S.on) end
	-- only while this holds does a right-click in the bags attach an item
	if SetSendMailShowing then SetSendMailShowing(S.on) end
	if not S.on then return end
	if S.page.to:GetText() == "" then S.page.to:SetText(S.Favourite() or "") end
	S.said = nil
	S.Sync()
end

-- A reply to a letter (MailLetter.lua).
function S.Reply(to, subject)
	S.page.to:SetText(to)
	S.typed = true
	S.page.subject:SetText(Cut(subject:find("^RE: ") and subject or "RE: " .. subject, S.SUBJECT))
	ns.Mailbox.ShowPage("send")
	S.page.body:SetFocus()
end

-- The mailbox was closed: the game has emptied its slots, the draft goes with them.
function S.Closed()
	S.job, S.open, S.asked, S.said, S.unsure, S.lastTo, S.codOn, S.typed = nil, nil, nil, nil, nil, nil, false, false
	S.queue, had, S.on, S.offset = {}, {}, false, 0
	driver:Hide()
	if SetSendMailShowing then SetSendMailShowing(false) end
	if S.page then
		S.page:Hide()
		for _, box in ipairs({ S.page.to, S.page.subject, S.page.gold, S.page.body }) do box:SetText("") end
	end
end

function S.OnEvent(event, _, msg)
	if not db then return end
	if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_LEVEL_UP" then S.Remember()
	elseif event == "MAIL_SHOW" then S.Remember() S.AskGame() S.Borrow()
	elseif event == "MAIL_SEND_SUCCESS" then S.Sent()
	elseif event == "MAIL_FAILED" then S.Failed()
	elseif event == "UI_ERROR_MESSAGE" then
		msg = Clean(msg)
		if type(msg) ~= "string" then return end
		if S.job and S.job.phase == "sent" then S.job.err = msg
		elseif S.failedAt and GetTime() - S.failedAt < 0.5 then S.said, S.failedAt = msg, nil S.Changed() end
	elseif S.on then
		S.Sync()
	end
end
local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "MAIL_SHOW", "MAIL_SEND_INFO_UPDATE", "MAIL_SEND_SUCCESS", "MAIL_FAILED",
	"UI_ERROR_MESSAGE", "BAG_UPDATE_DELAYED", "PLAYER_MONEY" }) do pcall(events.RegisterEvent, events, e) end
events:SetScript("OnEvent", function(_, ...) S.OnEvent(...) end)

-- Letters sent with the game's own window or another addon count, too, for who you write to most.
if type(hooksecurefunc) == "function" and type(SendMail) == "function" then
	pcall(hooksecurefunc, "SendMail", function(to) if not S.job and type(to) == "string" then S.lastTo = Trim(to) end end)
end
