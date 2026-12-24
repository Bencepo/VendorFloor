-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Waylaid Crates and Craftsman's Writs (#101, #119): what they ask for, what they give, what they
-- cost, and the goal planner. VendorFloor's own code and data; nothing is taken from any other
-- addon. Ben's answers:
-- 12a  the requirements are read at runtime from the game: the crate and writ items' tooltips
--      (C_TooltipInfo) and the delivery quests in the quest log, cached in db.waylaid.crates,
--      with the source named on the row. A crate never seen is unknown until then.
-- 13a  cashback (the quest's money) and pouches (the average of what the player's opened pouches
--      held) are learned from the player's own turn-ins; until then the net cost shows "–".
-- 14a  the current Merchant's Favor is read from the game; the goal comes from the planner (30).
-- 15a  the fast scan searches the materials of the crates shown, one item search at a time
--      through VendorFloor's query sending (ns.Send); it waits while the Profit scan holds.
-- 16a  a hint line for delivery quests in the log not shown before.
-- Legacy talents (Performance Bonus, Diplomat, Bartering) are read from the spell book when the
-- game has them there, else set by the player. Their numbers come from the community guides
-- (estimates, to be checked in game), as does the Forged Delivery Receipt (15 favor -> 50 rep).

local _, ns = ...
local floor, max, min = math.floor, math.max, math.min
local tsort = table.sort
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local AH = C_AuctionHouse
local GetItemInfo = ns.GetItemInfo
-- older (Classic) API by name: the annotations do not know it or mark it deprecated
local function Legacy(name) return _G[name] end

local W = {}
ns.Waylaid = W

W.FAVOR = "Merchant's Favor"
W.FACTIONS = { Alliance = "Azeroth Commerce Authority", Horde = "Durotar Supply and Logistics" }
-- reputation needed from the start of Neutral (the game's absolute values)
W.RANKS = {
	{ key = "friendly", at = 3000 }, { key = "honored", at = 9000 },
	{ key = "revered", at = 21000 }, { key = "exalted", at = 42000 },
}
W.RECEIPT_FAVOR, W.RECEIPT_REP = 15, 50 -- Forged Delivery Receipt, community guides (estimate)
W.TALENTS = {
	{ key = "perf", name = "Performance Bonus", ranks = 3, per = 0.05 }, -- chance per rank for +100% favor
	{ key = "diplomat", name = "Diplomat", ranks = 5, per = 0.02 },      -- reputation gains per rank
	{ key = "barter", name = "Bartering", ranks = 2, per = 0.05 },       -- vendor prices per rank
}
-- words in an item name that make it worth reading as a crate or writ (the requirements decide)
W.CRATE_WORDS = { "Waylaid", "Writ", "Supplies", "Shipment", "Crate", "Delivery" }
W.POUCH_WORDS = { "Pouch", "Purse", "Satchel", "Coffer", "Strongbox" }
W.STALE = 86400 -- a price from data older than a day is shown with "~"
-- What a turn-in gives when neither the tooltip nor an own turn-in told it yet (round 5: Forever's
-- crate tooltips name no favor, so every crate was left out of the plan). Community guides
-- (rankedboost, games.gg, Dec 2026): crates 5/10/15/20 favor by rank, crafted bundles (Fabrics,
-- Ingots, Parts) twice that; writs 175/225/300 reputation. Shown as estimates ("~").
W.RANKS_WORDS = { "Apprentice", "Journeyman", "Expert", "Artisan" }
W.CRATE_FAVOR = { Apprentice = 5, Journeyman = 10, Expert = 15, Artisan = 20 }
W.CRAFTED_WORDS = { "Fabric", "Ingot", "Parts" }
W.WRIT_REP = { Journeyman = 175, Expert = 225, Artisan = 300 }
W.WRIT_PREFIX = "Craftsman's Writ:"

W.listings = {} -- itemID -> { a = { { unit, units } ... } cheapest first, at = time() } (this session)
W.fast = nil    -- the fast scan under way

local function Now() return time and time() or 0 end

function W.DB()
	local db = ns.db
	if not db then return nil end
	local w = db.waylaid
	if type(w) ~= "table" then
		w = {}
		db.waylaid = w
	end
	for _, k in ipairs({ "crates", "cash", "pouch", "pouchOf", "repOf", "favorOf", "seenQuests", "talents", "names", "questNeed" }) do
		if type(w[k]) ~= "table" then w[k] = {} end
	end
	w.goal = type(w.goal) == "table" and w.goal or { kind = "favor", amount = 30, rank = 3 }
	-- each switch on unless the player switched it off (a table saved by an older version could lack
	-- a key, and a missing key read as off: Crates or Writs were off for no reason)
	w.use = type(w.use) == "table" and w.use or {}
	for _, k in ipairs({ "crates", "writs", "cash", "bags" }) do
		if w.use[k] == nil then w.use[k] = true end
	end
	if w.netCost == nil then w.netCost = true end
	return w
end

local function Secret(v) return issecretvalue and issecretvalue(v) end

-- A tooltip or quest text without colour codes and textures, × written as x; nil if hidden.
local function Clean(s)
	if type(s) ~= "string" or Secret(s) then return nil end
	-- colour codes: |cAARRGGBB and Forever's quality colours by index (|cnIQ1:) or name (|cn...:)
	s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", ""):gsub("|T.-|t", "")
		:gsub("|H.-|h", ""):gsub("|h", ""):gsub("\195\151", "x")
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end
W.Clean = Clean

local function HasWord(name, words)
	if type(name) ~= "string" then return false end
	for _, w in ipairs(words) do
		if name:find(w, 1, true) then return true end
	end
	return false
end
function W.IsCrateName(name) return HasWord(name, W.CRATE_WORDS) end
function W.IsPouchName(name) return HasWord(name, W.POUCH_WORDS) end
function W.IsWritName(name) return type(name) == "string" and name:find("Writ", 1, true) ~= nil end

-- Item ID of a material name: the client, VendorFloor's name index, the names seen in crates.
-- often: called on every redraw, so a name not found is tried again only after a while.
local missed = {}
function W.Resolve(name, often)
	if type(name) ~= "string" or name == "" then return nil end
	local w = W.DB()
	if w and w.names[name] then return w.names[name] end
	local now = GetTime and GetTime() or 0
	if often and missed[name] and now - missed[name] < 30 then return nil end
	missed[name] = now
	local tries = { name }
	if name:sub(-2) == "es" then tries[#tries + 1] = name:sub(1, -3) end
	if name:sub(-1) == "s" then tries[#tries + 1] = name:sub(1, -2) end
	for _, n in ipairs(tries) do
		local id = ns.ItemFromText and ns.ItemFromText(n)
		if not id then
			local _, link = GetItemInfo(n)
			id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
		end
		if id then
			if w then w.names[name] = id end
			return id
		end
	end
	return nil
end

-- Reads requirement lines. Returns the ways to fill (each { mats = { { id, name, need } } }), the
-- favor and the reputation the lines name. Lines naming a material are alternatives (Ben's
-- picture: 40 Runecloth or 20 Thick Leather), except quest objectives (see ScanQuests).
local EXPLICIT = {
	"^[Rr]equires?:?%s+(%d+)%s*x?%s+(.-)%.?$",
	"^[Oo]r:?%s+(%d+)%s*x?%s+(.-)%.?$",
	"^[%-%*]?%s*(%d+)%s*x%s*(.-)%.?$",
	-- a crate's bundle list (Ben's /vf debug waylaid, Dec 24): "- 40 Runecloth"
	"^%-%s*(%d+)%s+(.-)%.?$",
}
local function Material(text)
	for _, p in ipairs(EXPLICIT) do
		local n, name = text:match(p)
		if n then return tonumber(n), name, true end
	end
	local name, n = text:match("^[%-%*]?%s*(.-)%s*x%s*(%d+)%.?$")
	if name and name ~= "" then return tonumber(n), name, true end
	name, n = text:match("^(.-):%s*%d+%s*/%s*(%d+)$")
	if name then return tonumber(n), name, true end
	n, name = text:match("^(%d+)%s+(%a[%a%s'%-]+)%.?$")
	if n then return tonumber(n), name, false end
	return nil
end

-- Words that make a "number name" line no material ("3 days left", "1 Charge"): for lenient reads.
local NOT_MATERIAL = { "day", "hour", "min", "sec", "charge", "yard", "level", "slot", "stack", "use", "sell", "durability" }
local function LooksLikeMaterial(name)
	if not name:match("^%u") then return false end
	local low = name:lower()
	for _, w in ipairs(NOT_MATERIAL) do
		if low:find("^" .. w) or low:find(" " .. w) then return false end
	end
	return true
end

-- lenient (the tooltip of an item named as a crate or writ): a "40 Runecloth" line counts even when
-- the client has not loaded Runecloth yet (Ben, Dec 24: crates from the auction house stayed unknown
-- because their materials were not loaded); the item ID is found later by its name.
function W.ParseLines(lines, lenient)
	local options, favor, rep, seen = {}, nil, nil, {}
	-- a crate's "Use:" line holds the whole bundle list with embedded line breaks (Ben, Dec 24:
	-- "Use: Fill the crate with any bundle from the following list:|cnIQ1:\n - 40 Runecloth\n ..."):
	-- each line of it is read on its own; every bundle is one way to fill the crate (OR)
	local split = {}
	for _, raw in ipairs(lines) do
		if type(raw) == "string" and not Secret(raw) and raw:find("\n", 1, true) then
			for part in (raw .. "\n"):gmatch("([^\n]*)\n") do split[#split + 1] = part end
		else
			split[#split + 1] = raw
		end
	end
	for _, raw in ipairs(split) do
		local text = Clean(raw)
		if text and text ~= "" then
			local f = text:match("(%d+)%s+" .. W.FAVOR) or text:match(W.FAVOR .. "[:%s]+%+?(%d+)")
			if f then favor = tonumber(f) end
			local r = text:match("(%d+)%s+[Rr]eputation") or text:match("[Rr]eputation[:%s]+%+?(%d+)")
			if r then rep = tonumber(r) end
			if not (f or r) then
				local n, name, explicit = Material(text)
				name = name and name:gsub("^%s+", ""):gsub("%s+$", "")
				if n and n > 0 and name and name ~= "" and #name <= 60 and not seen[name] then
					local id = W.Resolve(name)
					if id or explicit or (lenient and LooksLikeMaterial(name)) then
						seen[name] = true
						options[#options + 1] = { mats = { { id = id, name = name, need = n } } }
					end
				end
			end
		end
	end
	return options, favor, rep
end

---------------------------------------------------------------------------
-- Learning crates: item tooltips (bags, any tooltip shown) and the quest log
---------------------------------------------------------------------------

local function TooltipLines(id)
	local T = C_TooltipInfo
	if not (T and T.GetItemByID) then return nil end
	local ok, data = pcall(T.GetItemByID, id)
	if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
	local out = {}
	for i, line in ipairs(data.lines) do
		if i > 1 then
			out[#out + 1] = line.leftText
			if line.rightText and line.rightText ~= "" then out[#out + 1] = line.rightText end
		end
	end
	return out
end

local readAt = {} -- itemID -> GetTime() of the last read (each item at most every 30 s)

-- Reads a crate or writ item (by ID) and keeps it when its tooltip names materials.
-- force: read again now (the goal planner and the fast scan, after asking for the item's data).
W.unread = {} -- itemID -> the tooltip lines of a crate or writ that named no material (/vf debug waylaid)
function W.LearnItem(id, name, force)
	local w = W.DB()
	if not (w and id) then return false end
	local now = GetTime and GetTime() or 0
	if not force and readAt[id] and now - readAt[id] < 30 then return false end
	name = name or GetItemInfo(id)
	if not W.IsCrateName(name) then return false end
	local lines = TooltipLines(id)
	if not (lines and lines[1]) then return false end -- not loaded yet: tried again next time
	readAt[id] = now
	local options, favor, rep = W.ParseLines(lines, true) ---@type table|nil, number|nil, number|nil
	local kind = W.IsWritName(name) and "writ" or "crate"
	local amountUnknown
	-- a writ's tooltip names no material: the item to make is in its name (Ben, Dec 24:
	-- "Craftsman's Writ: Big Bronze Bomb", "This Item Begins a Quest")
	if not (options and options[1]) and kind == "writ" then options, amountUnknown = W.WritOptions(name) end
	if not (options and options[1]) then
		W.unread[id] = { name = name, lines = lines }
		return false
	end
	W.unread[id] = nil
	local key = "i:" .. id
	local c = w.crates[key] or {}
	c.key, c.id, c.name, c.options, c.source, c.seen = key, id, name, options, "tooltip", Now()
	c.kind = kind
	c.amountUnknown = amountUnknown or nil
	c.tier = W.Tier(name, lines) or c.tier
	c.favor, c.rep = favor or c.favor, rep or c.rep
	w.crates[key] = c
	return true
end

-- The rank of a crate or writ: a rank word in its name ("Waylaid Crate: Artisan Textiles") or a
-- tooltip line of its own ("Journeyman" under a writ's name).
function W.Tier(name, lines)
	for _, word in ipairs(W.RANKS_WORDS) do
		if type(name) == "string" and name:find(word, 1, true) then return word end
	end
	for _, raw in ipairs(lines or {}) do
		local text = Clean(raw)
		for _, word in ipairs(W.RANKS_WORDS) do
			if text == word then return word end
		end
	end
	return nil
end

-- The item a writ asks for, from its name ("Craftsman's Writ: Big Bronze Bomb" -> Big Bronze Bomb).
function W.WritProduct(name)
	if type(name) ~= "string" then return nil end
	local p = name:sub(1, #W.WRIT_PREFIX) == W.WRIT_PREFIX and name:sub(#W.WRIT_PREFIX + 1) or name:match("Writ:%s*(.+)$")
	p = p and p:gsub("^%s+", ""):gsub("%s+$", "")
	return p ~= "" and p or nil
end

-- A writ's one way to fill: its item, as many as an earlier quest of the same item asked for
-- (db.waylaid.questNeed, from the quest log), else 1 with amountUnknown = true.
function W.WritOptions(name)
	local product = W.WritProduct(name)
	if not product then return nil end
	local w = W.DB()
	local need = w and tonumber(w.questNeed[product])
	return { { mats = { { id = W.Resolve(product), name = product, need = need or 1 } } } }, not need
end

-- A writ read before its amount was known gets it once a quest of the same item was in the log.
function W.WritUpdate(c)
	if not (c and c.amountUnknown and c.kind == "writ") then return end
	local w = W.DB()
	local m = c.options and c.options[1] and c.options[1].mats and c.options[1].mats[1]
	local need = m and w and tonumber(w.questNeed[m.name])
	if need then m.need, c.amountUnknown = need, nil end
end

-- Tooltip.lua calls this for every item tooltip: crates and writs are learned on sight.
function ns.WaylaidTooltip(link)
	if type(link) ~= "string" or Secret(link) then return end
	local id = tonumber(link:match("item:(%d+)"))
	local name = link:match("%[(.-)%]")
	if id and W.IsCrateName(name) and ns.db then W.LearnItem(id, name) end
end

-- Crates and writs in the bags (read when the tab is shown) and the bag count of each.
W.bagCounts = {}
function W.ScanBags()
	local CC = C_Container
	if not (CC and CC.GetContainerNumSlots and CC.GetContainerItemInfo) then return end
	local counts = {}
	for _, bag in ipairs(ns.BAGS or { 0, 1, 2, 3, 4 }) do
		for slot = 1, tonumber(CC.GetContainerNumSlots(bag)) or 0 do
			local info = CC.GetContainerItemInfo(bag, slot)
			local id = info and info.itemID
			if id and not Secret(id) then
				local name = GetItemInfo(id)
				if W.IsCrateName(name) then
					W.LearnItem(id, name)
					counts[id] = (counts[id] or 0) + (info.stackCount or 1)
				end
			end
		end
	end
	W.bagCounts = counts
end

-- Crates and writs VendorFloor has seen before by name (db.itemNames: names kept from earlier
-- sessions, filled from auction prices, purchases and lists): each is read from its tooltip, so a
-- crate seen once in the auction house is known without being in the bags.
function W.SeedFromNames()
	local db = ns.db
	local c = db and db.itemNames
	local names = type(c) == "table" and type(c.names) == "table" and c.names or nil
	local w = W.DB()
	if not (names and w) then return end
	for id, name in pairs(names) do
		id = tonumber(id)
		if id and not w.crates["i:" .. id] and W.IsCrateName(name) then W.LearnItem(id, name) end
	end
end

-- Crates and writs among the items VendorFloor has prices for (db.prices keys), only those whose
-- data the client holds already (no load is asked for thousands of items): once per session.
local seededPrices
function W.SeedFromPrices()
	local db = ns.db
	local w = W.DB()
	if seededPrices or not (db and w and type(db.prices) == "table") then return end
	seededPrices = true
	local cached = C_Item and C_Item.IsItemDataCachedByID
	if not cached then return end
	local seen = {}
	for pk in pairs(db.prices) do
		local id = type(pk) == "string" and tonumber(pk:match("^(%d+)"))
		if id and not seen[id] then
			seen[id] = true
			local ok, has = pcall(cached, id)
			if ok and has and not w.crates["i:" .. id] then
				local name = GetItemInfo(id)
				if W.IsCrateName(name) then W.LearnItem(id, name) end
			end
		end
	end
end

-- An item seen in the Buy side's search results (Search.lua): a crate or writ is learned at once.
function ns.WaylaidSeen(id, name)
	if id and ns.db and W.IsCrateName(name) and not (W.DB().crates["i:" .. id]) then W.LearnItem(id, name) end
end

-- Everything VendorFloor can learn now: the bags, the quest log, the names seen before. Every
-- Waylaid page and "Search for this goal" call it (the Goal page used to read nothing, so a player
-- who went straight to it had no crates at all); at most every 2 s unless forced.
local learnedAt
function W.LearnAll(force)
	local now = GetTime and GetTime() or 0
	if not force and learnedAt and now - learnedAt < 2 then return W.lastFresh or {} end
	learnedAt = now
	W.ScanBags()
	W.SeedFromNames()
	W.SeedFromPrices()
	W.lastFresh = W.ScanQuests()
	return W.lastFresh
end

-- How many crates and writs are known, and of the kinds switched on.
function W.KnownCount(o)
	local w = W.DB()
	local all, on = 0, 0
	for _, c in pairs(w and w.crates or {}) do
		all = all + 1
		if (c.kind == "crate" and o.crates) or (c.kind == "writ" and o.writs) then on = on + 1 end
	end
	return all, on
end

local function QuestTitle(i)
	local Q = C_QuestLog
	if Q and Q.GetInfo then
		local info = Q.GetInfo(i)
		if info then return info.title, info.isHeader, info.questID end
		return nil
	end
	local logTitle = Legacy("GetQuestLogTitle")
	if logTitle then
		local title, _, _, isHeader, _, _, _, questID = logTitle(i)
		return title, isHeader, questID
	end
	return nil
end

local function QuestObjectives(questID, index)
	local out = {}
	local Q = C_QuestLog
	if Q and Q.GetQuestObjectives then
		local ok, list = pcall(Q.GetQuestObjectives, questID)
		if ok and type(list) == "table" then
			for _, o in ipairs(list) do
				if o.type == "item" then out[#out + 1] = { text = o.text, need = o.numRequired } end
			end
			return out
		end
	end
	if GetNumQuestLeaderBoards and GetQuestLogLeaderBoard then
		for j = 1, GetNumQuestLeaderBoards(index) or 0 do
			local text, kind = GetQuestLogLeaderBoard(j, index)
			if kind == "item" then out[#out + 1] = { text = text } end
		end
	end
	return out
end

local function IsFactionHeader(header)
	for _, name in pairs(W.FACTIONS) do
		if header == name then return true end
	end
	return false
end

-- Delivery quests in the log: quests asking for items under the two factions' headers or with a
-- crate word in the title. All objectives together are one way to fill. Returns the new ones.
function W.ScanQuests()
	local w = W.DB()
	if not w then return {} end
	local n = (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetNumQuestLogEntries())
		or (Legacy("GetNumQuestLogEntries") and Legacy("GetNumQuestLogEntries")()) or 0
	local header, fresh, inLog = nil, {}, {}
	for i = 1, tonumber(n) or 0 do
		local title, isHeader, questID = QuestTitle(i)
		if isHeader then
			header = title
		elseif questID and type(title) == "string" and (IsFactionHeader(header) or W.IsCrateName(title)) then
			local mats = {}
			for _, o in ipairs(QuestObjectives(questID, i)) do
				local text = Clean(o.text)
				local name, need
				if text then name, need = text:match("^(.-):%s*%d+%s*/%s*(%d+)") end
				-- the modern client writes "0/20 Copper Bar" (Classic: "Copper Bar: 0/20")
				if not name and text then need, name = text:match("^%d+%s*/%s*(%d+)%s+(.+)$") end
				if not name and text then need, name = text:match("^(%d+)%s*x?%s+(.+)$") end
				if name then
					mats[#mats + 1] = { id = W.Resolve(name), name = name, need = tonumber(o.need or need) or 1 }
					-- the amount a writ of this item asks for, for the writ items read before (round 5)
					if tonumber(o.need or need) then w.questNeed[name] = tonumber(o.need or need) end
				end
			end
			if mats[1] then
				local key = "q:" .. questID
				local c = w.crates[key] or {}
				c.key, c.quest, c.name, c.options, c.source, c.seen = key, questID, title, { { mats = mats } }, "quest", Now()
				c.kind = W.IsWritName(title) and "writ" or "crate"
				w.crates[key] = c
				inLog[questID] = true
				if not w.seenQuests[questID] then fresh[#fresh + 1] = title end
			end
		end
	end
	W.questsInLog = inLog
	return fresh
end

-- The delivery quests shown in the hint line are marked as seen.
function W.MarkQuestsSeen()
	local w = W.DB()
	if not w then return end
	for questID in pairs(W.questsInLog or {}) do w.seenQuests[questID] = true end
end

---------------------------------------------------------------------------
-- What the game says about you: favor, reputation, Legacy talents
---------------------------------------------------------------------------

function W.Favor()
	local CI = C_CurrencyInfo
	local w = W.DB()
	if CI and w and w.favorCurrency and CI.GetCurrencyInfo then
		local info = CI.GetCurrencyInfo(w.favorCurrency)
		if info and type(info.quantity) == "number" then return info.quantity end
	end
	if CI and CI.GetCurrencyListSize and CI.GetCurrencyListInfo then
		for i = 1, CI.GetCurrencyListSize() or 0 do
			local info = CI.GetCurrencyListInfo(i)
			if info and info.name == W.FAVOR and type(info.quantity) == "number" then
				local link = CI.GetCurrencyListLink and CI.GetCurrencyListLink(i)
				local cid = type(link) == "string" and tonumber(link:match("currency:(%d+)"))
				if w and cid then w.favorCurrency = cid end
				return info.quantity
			end
		end
	end
	-- an item rather than a currency on some clients
	local id = W.Resolve(W.FAVOR)
	if id and C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id, true) end
	return nil
end

function W.FactionName()
	local group = UnitFactionGroup and UnitFactionGroup("player")
	return W.FACTIONS[group or ""] or W.FACTIONS.Alliance
end

-- { name, value (from the start of Neutral), standing } of the commerce faction, or nil.
function W.Rep()
	local want = W.FactionName()
	local R = C_Reputation
	local numFn, infoFn = Legacy("GetNumFactions"), Legacy("GetFactionInfo")
	local num = (R and R.GetNumFactions and R.GetNumFactions()) or (numFn and numFn()) or 0
	for i = 1, num do
		if R and R.GetFactionDataByIndex then
			local d = R.GetFactionDataByIndex(i)
			if d and d.name == want then return { name = want, value = d.currentStanding, standing = d.reaction } end
		elseif infoFn then
			local name, _, standing, _, _, value = infoFn(i)
			if name == want then return { name = want, value = value, standing = standing } end
		end
	end
	return nil
end

-- Rank of a Legacy talent: from the spell book when the game has it there ("game"), else the
-- player's own setting ("manual").
function W.Talent(key)
	local t
	for _, x in ipairs(W.TALENTS) do if x.key == key then t = x end end
	if not t then return 0, "manual" end
	local ok, rank = pcall(function()
		local S = C_Spell
		local info = S and S.GetSpellInfo and S.GetSpellInfo(t.name)
		local id = info and info.spellID
		local known = Legacy("IsPlayerSpell")
		if not (type(id) == "number" and known and known(id) == true) then return nil end
		local sub = S.GetSpellSubtext and S.GetSpellSubtext(id)
		return tonumber(type(sub) == "string" and sub:match("(%d+)")) or 1
	end)
	if ok and rank then return min(rank, t.ranks), "game" end
	local w = W.DB()
	return min(tonumber(w and w.talents[key]) or 0, t.ranks), "manual"
end

function W.FavorFactor() return 1 + W.Talent("perf") * 0.05 end        -- expected value
function W.RepFactor() return 1 + W.Talent("diplomat") * 0.02 end
function W.VendorFactor() return 1 - W.Talent("barter") * 0.05 end

---------------------------------------------------------------------------
-- Learning from turn-ins: cashback, favor, reputation, pouches (13a)
---------------------------------------------------------------------------

local function AddSample(t, key, value)
	local s = t[key]
	if type(s) ~= "table" then
		s = { 0, 0 }
		t[key] = s
	end
	s[1], s[2] = s[1] + value, s[2] + 1
end
function W.Avg(t, key)
	local s = t and t[key]
	if type(s) == "table" and s[2] and s[2] > 0 then return s[1] / s[2] end
	return nil
end

local turnIn -- { key, at, favor } while a delivery turn-in is being read

local function CrateOfTurnIn(questID)
	local w = W.DB()
	if not w then return nil end
	if w.crates["q:" .. questID] then return "q:" .. questID end
	-- a crate item that left the bags with this turn-in
	for id, n in pairs(W.bagCounts or {}) do
		local now = C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id) or n
		if now < n and w.crates["i:" .. id] then return "i:" .. id end
	end
	return nil
end

function W.OnTurnIn(questID, money)
	local w = W.DB()
	if not (w and questID) then return end
	local key = CrateOfTurnIn(questID)
	if not key then return end
	if type(money) == "number" and not Secret(money) then AddSample(w.cash, key, money) end
	turnIn = { key = key, at = GetTime(), favor = W.lastFavor }
	if C_Timer and C_Timer.After then
		C_Timer.After(1.5, function()
			local t = turnIn
			if not t or t.key ~= key then return end
			local f = W.Favor()
			if f and t.favor and f > t.favor then AddSample(w.favorOf, key, f - t.favor) end
			W.lastFavor = f
			C_Timer.After(2, function() if turnIn == t then turnIn = nil end end)
		end)
	end
	W.ScanBags()
end

local FACTION_PATTERN
local function RepGain(msg)
	if not FACTION_PATTERN then
		local fmt = Legacy("FACTION_STANDING_INCREASED")
		if type(fmt) ~= "string" then fmt = "Your %s reputation has increased by %d." end
		FACTION_PATTERN = "^" .. fmt:gsub("%%%d?%$?s", "(.+)"):gsub("%%%d?%$?d", "(%%d+)"):gsub("%.$", "%%.?") .. "$"
	end
	local name, n = msg:match(FACTION_PATTERN)
	return name, tonumber(n)
end

function W.OnFactionMessage(msg)
	local w = W.DB()
	if not (w and turnIn and type(msg) == "string") or Secret(msg) then return end
	local name, n = RepGain(msg)
	if n and name == W.FactionName() then AddSample(w.repOf, turnIn.key, n) end
end

function W.OnLoot(msg)
	local w = W.DB()
	if not (w and turnIn and type(msg) == "string") or Secret(msg) then return end
	local id, name = msg:match("|Hitem:(%d+).-%[(.-)%]")
	if id and W.IsPouchName(name) then w.pouchOf[turnIn.key] = tonumber(id) end
end

-- Opening a pouch: money and items of its loot (items at their usual price).
local opening
if C_Container and C_Container.UseContainerItem and hooksecurefunc then
	hooksecurefunc(C_Container, "UseContainerItem", function(bag, slot)
		local w = W.DB()
		local id = C_Container.GetContainerItemID and C_Container.GetContainerItemID(bag, slot)
		if not (w and id) or Secret(id) then return end
		for _, pid in pairs(w.pouchOf) do
			if pid == id then
				opening = { id = id, at = GetTime(), money = GetMoney and GetMoney() or 0, items = 0 }
				return
			end
		end
	end)
end

function W.UsualPrice(id)
	local pk = ns.PlainKey and ns.PlainKey(id)
	if not pk then return nil end
	return (ns.MarketValue and (ns.MarketValue(pk))) or (ns.LowValue and ns.LowValue(pk)) or nil
end

function W.OnLootOpened()
	if not (opening and GetTime() - opening.at < 3) then opening = nil return end
	local value = 0
	for i = 1, (GetNumLootItems and GetNumLootItems() or 0) do
		local link = GetLootSlotLink and GetLootSlotLink(i)
		local id = type(link) == "string" and not Secret(link) and tonumber(link:match("item:(%d+)"))
		if id then
			local _, _, qty = GetLootSlotInfo(i)
			value = value + (W.UsualPrice(id) or 0) * (tonumber(qty) or 1)
		end
	end
	opening.items = value
end

function W.OnLootClosed()
	local o = opening
	opening = nil
	if not (o and GetTime() - o.at < 30) then return end
	local function done()
		local w = W.DB()
		local money = max((GetMoney and GetMoney() or 0) - o.money, 0)
		if w and money + o.items > 0 then AddSample(w.pouch, o.id, money + o.items) end
	end
	if C_Timer and C_Timer.After then C_Timer.After(0.5, done) else done() end
end

-- Cashback and pouch value of one turn-in of a crate: cash (nil until learned), pouch (or 0).
function W.Cashback(c)
	local w = W.DB()
	if not w then return nil, nil end
	local cash = W.Avg(w.cash, c.key)
	local pid = w.pouchOf[c.key]
	local pouch = pid and W.Avg(w.pouch, pid) or nil
	return cash, pouch
end

-- The guides' favor and reputation for a crate or writ by its rank (base values), or nil.
function W.Estimate(c)
	local tier = c.tier or W.Tier(c.name)
	if not tier then return nil, nil end
	if c.kind == "writ" then return nil, W.WRIT_REP[tier] end
	local favor = W.CRATE_FAVOR[tier]
	if favor then
		for _, word in ipairs(W.CRAFTED_WORDS) do
			if type(c.name) == "string" and c.name:find(word, 1, true) then favor = favor * 2 break end
		end
	end
	return favor, nil
end

-- What a crate gives: favor (learned turn-ins win over the tooltip, the tooltip over the guides'
-- estimate) and reputation. The third value is true when an estimate was used.
function W.Gives(c)
	local w = W.DB()
	if not w then return nil, nil end
	local estFavor, estRep = W.Estimate(c)
	local base = c.favor or estFavor
	local learnedRep = W.Avg(w.repOf, c.key)
	local baseRep = c.rep or estRep
	local rep = learnedRep or (baseRep and baseRep * W.RepFactor())
	-- learned favor already holds the talent's bonus when it fired; the tooltip's is the base
	local learned = W.Avg(w.favorOf, c.key)
	local fav = learned or (base and base * W.FavorFactor())
	local est = (not learned and not c.favor and estFavor ~= nil) or (not learnedRep and not c.rep and estRep ~= nil)
	return fav, rep, est or nil
end

---------------------------------------------------------------------------
-- Prices: the listing from the fast scan, else VendorFloor's history; vendor when cheaper
---------------------------------------------------------------------------

-- { unit, listed, at, src, est } for one material.
function W.PriceInfo(id)
	if not id then return nil end
	local vendor = ns.VendorBuyPrice and ns.VendorBuyPrice(id)
	vendor = vendor and vendor * W.VendorFactor()
	local l = W.listings[id]
	local out
	if l and l.a[1] then
		local units = 0
		for _, e in ipairs(l.a) do units = units + e[2] end
		out = { unit = l.a[1][1], listed = units, at = l.at, src = "listing", ladder = l.a }
	else
		local pk = ns.PlainKey and ns.PlainKey(id)
		local low = pk and ns.LowValue and ns.LowValue(pk)
		local rec = low and ns.db and ns.db.lows and ns.db.lows[pk]
		if low then
			out = { unit = low, at = rec and rec[2], src = "low" }
		else
			local usual = pk and ns.MarketValue and (ns.MarketValue(pk))
			if usual then out = { unit = usual, src = "usual", est = true } end
		end
	end
	if vendor and (not out or vendor < out.unit) then out = { unit = vendor, src = "vendor", vendor = true } end
	if out and out.at and Now() - out.at > W.STALE then out.est = true end
	return out
end

-- Cost of n more units after `skip` were taken already (the listing cheapest first; the vendor
-- or the last price for the rest). Returns cost, estimated, short (units beyond the listing).
function W.Cost(id, n, skip)
	local p = W.PriceInfo(id)
	if not p then return nil end
	if not p.ladder then return p.unit * n, p.est, 0 end
	local vendor = ns.VendorBuyPrice and ns.VendorBuyPrice(id)
	vendor = vendor and vendor * W.VendorFactor()
	local cost, left, pass, last = 0, n, skip or 0, p.unit
	for _, e in ipairs(p.ladder) do
		if left <= 0 then break end
		if vendor and vendor <= e[1] then break end
		local avail = e[2] - pass
		if avail > 0 then
			local take = min(avail, left)
			cost, left = cost + take * e[1], left - take
			pass = 0
		else
			pass = -avail
		end
		last = e[1]
	end
	local short = 0
	if left > 0 then
		cost = cost + left * (vendor or last)
		if not vendor then short = left end
	end
	return cost, p.est or short > 0, short
end

-- What crafting one costs (a recipe of this character, its reagents at their prices), or nil.
function W.CraftCost(id)
	local db = ns.db
	local mine = db and db.recipes and ns.CharKey and db.recipes[ns.CharKey()]
	if type(mine) ~= "table" then return nil end
	for _, p in pairs(mine) do
		for _, rec in ipairs(type(p) == "table" and p.list or {}) do
			if rec.out == id and type(rec.r) == "table" then
				---@type number|nil
				local cost = 0
				for _, r in ipairs(rec.r) do
					local c = W.Cost(r[1], r[2])
					if not c then cost = nil break end
					cost = cost + c
				end
				if cost then return cost / max(rec.qty or 1, 1) end
			end
		end
	end
	return nil
end

-- One way to fill a crate: total cost, listed units, estimated, and per material
-- { id, name, need, cost, unit, listed, craft }. used: units already taken per material.
function W.OptionCost(opt, used, bags)
	---@type number, boolean|nil, number, table
	local total, est, listed, mats = 0, false, 0, {}
	local short = 0
	for _, m in ipairs(opt.mats) do
		local need = m.need
		local fromBags = 0
		if bags and m.id and (bags[m.id] or 0) > 0 then
			fromBags = min(bags[m.id], need)
		end
		local buyN = need - fromBags
		---@type number|nil, boolean|nil, boolean|nil
		local cost, e, crafted = 0, false, nil
		if buyN > 0 then
			if not m.id then return nil end
			local s
			cost, e, s = W.Cost(m.id, buyN, used and used[m.id] or 0)
			short = short + (s or 0)
			local craft = W.CraftCost(m.id)
			if craft and (not cost or craft * buyN < cost) then cost, e, crafted = craft * buyN, false, true end
			if not cost then return nil end
		end
		local p = m.id and W.PriceInfo(m.id)
		listed = listed + (p and p.listed or 0)
		total = total + cost
		est = est or e
		mats[#mats + 1] = { id = m.id, name = m.name, need = need, cost = cost, unit = buyN > 0 and cost / buyN or 0,
			listed = p and p.listed, fromBags = fromBags, craft = crafted, est = e }
	end
	return total, est, listed, mats, short
end

-- Rows of the Crates or Writs view: one per known crate of that kind with its options priced.
function W.Rows(kind)
	local w = W.DB()
	local out = {}
	if not w then return out end
	for _, c in pairs(w.crates) do
		if c.kind == kind then
			W.WritUpdate(c)
			local favor, rep, givesEst = W.Gives(c)
			local r = { c = c, favor = favor, rep = rep, givesEst = givesEst, options = {} }
			for _, opt in ipairs(c.options or {}) do
				-- an item that was not loaded when the crate was read may be known by now
				for _, m in ipairs(opt.mats or {}) do
					if not m.id and m.name then m.id = W.Resolve(m.name, true) end
				end
				local total, est, listed, mats = W.OptionCost(opt)
				r.options[#r.options + 1] = { opt = opt, cost = total, est = est, listed = listed, mats = mats }
				if total and (not r.cost or total < r.cost) then r.cost, r.est, r.best = total, est, #r.options end
			end
			r.perFavor = r.cost and favor and favor > 0 and r.cost / favor or nil
			local cash, pouch = W.Cashback(c)
			r.cash, r.pouch = cash, pouch
			r.net = r.cost and cash and (r.cost - cash - (pouch or 0)) or nil
			out[#out + 1] = r
		end
	end
	return out
end

-- Every material of the given rows (for the fast scan and the shopping list).
function W.Materials(rows, bestOnly)
	local ids, seen = {}, {}
	for _, r in ipairs(rows) do
		for i, o in ipairs(r.options) do
			if not bestOnly or i == r.best then
				for _, m in ipairs(o.opt.mats) do
					-- a material known only by name too: the fast scan finds its item by name
					local key = m.id or m.name
					if key and not seen[key] then
						seen[key] = true
						ids[#ids + 1] = { id = m.id, name = m.name, need = m.need }
					end
				end
			end
		end
	end
	return ids
end

-- The newest price reading behind the shown rows (for "updated … ago").
function W.PricesAt()
	local at
	for _, l in pairs(W.listings) do if not at or l.at > at then at = l.at end end
	local full = ns.db and ns.db.lastFull
	if full and full > 0 and (not at or full > at) then at = full end
	return at
end

---------------------------------------------------------------------------
-- Fast scan (15a): one item search per material, through ns.Send, one after the other
---------------------------------------------------------------------------

local function Busy()
	local buy, full, scan, craft = ns.buy or {}, ns.full or {}, ns.scan or {}, ns.craft or {}
	return (buy.state or full.active or scan.active or craft.active or (ns.queue and ns.queue[1])
		or (ns.SellBusy and ns.SellBusy())) and true or false
end
W.Busy = Busy

local SEARCH_WAIT = 6
local HELD_WAIT = 0.8 -- an item's listings the client already holds come without an event
local STEP_WAIT = 0.1 -- between two queries (the throttle of ns.Send decides the rest)
local FRESH = 600     -- a listing read this long ago is not searched again by the goal planner
local BROWSE_KEEP = 300 -- the crates and writs on sale are looked up again after this
local READ_WAIT = 3   -- seconds the item data of the crates found may take to arrive
local MAX_PAGES = 4   -- browse pages read per term
local NextSearch

W.crateAH = {}   -- itemID -> { min, qty, at } of a crate or writ on sale (the browse answer)
W.browsedAt = {} -- term -> time() of the last look-up (this session)

local function Finish(msg)
	local f = W.fast
	W.fast = nil
	W.status = msg
	if ns.BuyAnswered then ns.BuyAnswered() end
	if f and f.onDone then pcall(f.onDone, f) end
	if W.OnChange then W.OnChange() end
end

local function ReadAnswer(cur)
	local a = {}
	if cur.commodity then
		for i = 1, (AH.GetNumCommoditySearchResults and AH.GetNumCommoditySearchResults(cur.id) or 0) do
			local info = AH.GetCommoditySearchResultInfo(cur.id, i)
			local unit, qty = info and info.unitPrice, info and info.quantity
			if info and type(unit) == "number" and type(qty) == "number" then
				local mine = tonumber(info.numOwnerItems) or 0
				if qty - mine > 0 then a[#a + 1] = { unit, qty - mine } end
			end
		end
	else
		for i = 1, (AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(cur.key) or 0) do
			local info = AH.GetItemSearchResultInfo(cur.key, i)
			local buyout, qty = info and info.buyoutAmount, info and info.quantity or 1
			if info and type(buyout) == "number" and not info.containsOwnerItem then
				a[#a + 1] = { floor(buyout / max(qty, 1)), qty }
			end
		end
	end
	tsort(a, function(x, y) return x[1] < y[1] end)
	return a
end

local function Next()
	if C_Timer and C_Timer.After then C_Timer.After(STEP_WAIT, NextSearch) else NextSearch() end
end

local function Answered(cur, commodity)
	local f = W.fast
	if not (f and f.cur == cur) then return end
	f.cur = nil
	if ns.BuyAnswered then ns.BuyAnswered() end
	cur.commodity = commodity
	local a = ReadAnswer(cur)
	W.listings[cur.id] = { a = a, at = Now() }
	if a[1] and ns.RecordListing then pcall(ns.RecordListing, commodity and cur.id or cur.key, a) end
	f.done = f.done + 1
	if W.OnChange then W.OnChange() end
	Next()
end

-- A material known only by its name (its item not loaded yet): the browse answer gives its item ID.
local function NameOf(key)
	local info = AH.GetItemKeyInfo and AH.GetItemKeyInfo(key)
	local name = info and info.itemName
	if not name then name = (GetItemInfo(key.itemID)) end
	return type(name) == "string" and not Secret(name) and name or nil
end

local function Browsed(cur)
	local f = W.fast
	if not (f and f.cur == cur) then return end
	f.cur = nil
	if ns.BuyAnswered then ns.BuyAnswered() end
	local want = cur.name:lower()
	local found
	for _, b in ipairs(AH.GetBrowseResults and AH.GetBrowseResults() or {}) do
		local key = type(b) == "table" and b.itemKey or nil
		local name = type(key) == "table" and key.itemID and NameOf(key)
		if key and name then
			local n = name:lower()
			if n == want or n .. "s" == want or n .. "es" == want then
				found = key.itemID
				break
			end
		end
	end
	if found then
		local w = W.DB()
		if w then w.names[cur.name] = found end
		cur.m.id = found
		f.i = f.i - 1 -- the same material again, now as an item search
	end
	Next()
end

-- The answer of a look-up of crates and writs on sale ("Waylaid", "Writ"): every result named as one
-- is kept with its price (its tooltip is read in the next step, once its data is there); more pages
-- are asked for while the auction house has them.
local function LearnBrowsed(cur)
	local f = W.fast
	if not (f and f.cur == cur) then return end
	f.cur = nil
	if ns.BuyAnswered then ns.BuyAnswered() end
	W.browsedAt[cur.learn] = Now()
	local load = C_Item and C_Item.RequestLoadItemDataByID
	for _, b in ipairs(AH.GetBrowseResults and AH.GetBrowseResults() or {}) do
		local key = type(b) == "table" and b.itemKey or nil
		local id = type(key) == "table" and key.itemID
		if id and not Secret(id) then
			local name = NameOf(key)
			if not name and load then pcall(load, id) end
			if not name or W.IsCrateName(name) then
				f.found[id] = { name = name, key = key }
				local unit, qty = tonumber(b.minPrice), tonumber(b.totalQuantity) or 1
				if unit and unit > 0 then
					W.crateAH[id] = { unit, qty, Now() }
					local l = W.listings[id]
					-- the cheapest one as a listing of one unit until its own search reads them all
					if not l or l.browse or Now() - l.at > FRESH then W.listings[id] = { a = { { unit, 1 } }, at = Now(), browse = true } end
				end
			end
		end
	end
	local full = not AH.HasFullBrowseResults or AH.HasFullBrowseResults()
	if not full and (cur.page or 1) < MAX_PAGES and AH.RequestMoreBrowseResults then
		table.insert(f.ids, f.i + 1, { learn = cur.learn, more = true, page = (cur.page or 1) + 1 })
	end
	if W.OnChange then W.OnChange() end
	Next()
end

-- Sends one query through the Buy side's queue (a Profit scan pauses for it, Search.lua), else
-- straight; the wait for its answer starts when it goes out.
local function Ask(f, cur, send)
	local function go()
		if not (W.fast == f and f.cur == cur) then
			if ns.BuyAnswered then ns.BuyAnswered() end
			return
		end
		cur.sent = true
		send()
		if not (C_Timer and C_Timer.After) then return end
		if not cur.browse then
			C_Timer.After(HELD_WAIT, function()
				if not (W.fast == f and f.cur == cur) then return end
				local nc = AH.GetNumCommoditySearchResults and AH.GetNumCommoditySearchResults(cur.id) or 0
				local ni = AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(cur.key) or 0
				if nc > 0 then Answered(cur, true) elseif ni > 0 then Answered(cur, false) end
			end)
		end
		C_Timer.After(SEARCH_WAIT, function()
			if W.fast == f and f.cur == cur then
				f.cur = nil
				if ns.BuyAnswered then ns.BuyAnswered() end
				NextSearch()
			end
		end)
	end
	if C_Timer and C_Timer.After then
		-- never sent (a search on the Search tab took its place in the queue): on with the next one
		C_Timer.After(30, function()
			if W.fast == f and f.cur == cur and not cur.sent then
				f.cur = nil
				NextSearch()
			end
		end)
	end
	if ns.BuyAsk and ns.BuyAsk(go) then return end
	ns.Send(go)
end

-- The share of the work done (0 to 1) of the run under way, or nil: the look-up of crates and writs
-- is the first 25 %, reading them the next 10 %, the prices the rest.
function W.Progress()
	local f = W.fast
	if not f then return nil end
	if f.phase == "learn" then return 0.25 * min(f.i / max(f.learnN or 1, 1), 1) end
	if f.phase == "read" then return 0.3 end
	local n = #f.ids - (f.priceFrom or 0)
	if n <= 0 then return 1 end
	return 0.35 + 0.65 * min(max(f.i - (f.priceFrom or 0) - 1, 0) / n, 1)
end

-- After the look-up: the crates and writs found are read from their tooltips (their data is asked
-- for and may take a moment), then f.build adds the searches of their prices to the queue.
local function Expand(f)
	f.phase = "read"
	W.status = L["Reading the crates and writs found …"]
	if W.OnChange then W.OnChange() end
	local started = GetTime and GetTime() or 0
	local function try()
		if W.fast ~= f then return end
		local waiting = false
		for id, e in pairs(f.found) do
			if not e.done then
				local name = e.name or (e.key and NameOf(e.key)) or GetItemInfo(id)
				e.name = name
				if name and not W.IsCrateName(name) then
					e.done = true
				elseif name and W.LearnItem(id, name, true) then
					e.done, f.learned = true, (f.learned or 0) + 1
				elseif name and W.unread[id] then
					e.done = true -- loaded, but its tooltip names no material we can read
				else
					waiting = true
				end
			end
		end
		local now = GetTime and GetTime() or 0
		if waiting and C_Timer and C_Timer.After and now - started < READ_WAIT then
			C_Timer.After(0.25, try)
			return
		end
		f.phase = "price"
		f.priceFrom = f.i
		local more = f.build and f.build(f) or {}
		for _, m in ipairs(more) do f.ids[#f.ids + 1] = m end
		NextSearch()
	end
	try()
end

NextSearch = function()
	local f = W.fast
	if not f then return end
	if not ns.ahOpen then return Finish(L["The auction house must be open."]) end
	if not ns.BuyAsk and Busy() then
		W.status = L["Fast scan waits for the scan to stop …"]
		if W.OnChange then W.OnChange() end
		if C_Timer and C_Timer.After then C_Timer.After(1, NextSearch) end
		return
	end
	f.i = f.i + 1
	local m = f.ids[f.i]
	if not m then
		return Finish(f.doneText and f.doneText(f) or L["Fast scan done: %d of %d materials priced."]:format(f.done, #f.ids))
	end
	if m.expand then return Expand(f) end
	if m.learn then
		f.phase = "learn"
		local cur = { learn = m.learn, page = m.page, browse = true }
		f.cur = cur
		W.status = L["Looking for Waylaid crates and writs on sale …"]
		if W.OnChange then W.OnChange() end
		if m.more then
			Ask(f, cur, function() AH.RequestMoreBrowseResults() end)
		else
			local query = { searchString = m.learn, sorts = ns.SORTS, filters = {}, itemClassFilters = {} }
			Ask(f, cur, function() AH.SendBrowseQuery(query) end)
		end
		return
	end
	if not m.id then m.id = W.Resolve(m.name) end
	if not m.id then
		-- not loaded yet: find its item ID with a search by its exact name
		if f.tried[m] or not m.name then return NextSearch() end
		f.tried[m] = true
		local cur = { name = m.name, m = m, browse = true }
		f.cur = cur
		W.status = L["Fast scan: %s (%d of %d) …"]:format(m.name, f.i, #f.ids)
		if W.OnChange then W.OnChange() end
		local F = Enum and Enum.AuctionHouseFilter or {}
		local query = { searchString = m.name, sorts = ns.SORTS, filters = { F.ExactMatch }, itemClassFilters = {} }
		Ask(f, cur, function() AH.SendBrowseQuery(query) end)
		return
	end
	local key = AH.MakeItemKey and AH.MakeItemKey(m.id)
	if not key then return NextSearch() end
	local cur = { id = m.id, key = key }
	f.cur = cur
	local n, of = f.i - (f.priceFrom or 0), #f.ids - (f.priceFrom or 0)
	W.status = L["Fast scan: %s (%d of %d) …"]:format(m.name or (GetItemInfo(m.id)) or tostring(m.id), n, of)
	if W.OnChange then W.OnChange() end
	Ask(f, cur, function() AH.SendSearchQuery(key, ns.SORTS, true) end)
end

-- Starts a run. ids: the searches to do now; o (optional): { learn = { terms }, build = fn(f) ->
-- more searches after the look-up and the reading, onDone = fn(f), doneText = fn(f) -> text }.
local function Start(ids, o)
	o = o or {}
	local list = {}
	for _, term in ipairs(o.learn or {}) do list[#list + 1] = { learn = term } end
	local learnN = #list
	if o.build then list[#list + 1] = { expand = true } end
	for _, m in ipairs(ids) do list[#list + 1] = m end
	W.fast = { ids = list, i = 0, done = 0, tried = {}, found = {}, learnN = learnN, build = o.build, onDone = o.onDone,
		doneText = o.doneText, phase = learnN > 0 and "learn" or "price", priceFrom = (not o.build) and 0 or nil, goal = o.goal }
	NextSearch()
end

function W.FastScan(ids)
	if W.fast then return end
	if not ns.ahOpen then
		W.status = L["The auction house must be open."]
		if W.OnChange then W.OnChange() end
		return
	end
	if not ids[1] then
		W.status = L["No materials to scan."]
		if W.OnChange then W.OnChange() end
		return
	end
	Start(ids)
end

function W.StopFast() if W.fast then Finish(L["Fast scan stopped."]) end end

-- The terms of the look-up of crates and writs on sale, for the kinds switched on, unless looked
-- up in the last BROWSE_KEEP seconds (the session's cache).
local function LearnTerms(crates, writs, force)
	local terms = {}
	local function add(term)
		if force or not W.browsedAt[term] or Now() - W.browsedAt[term] > BROWSE_KEEP then terms[#terms + 1] = term end
	end
	if crates then add("Waylaid") end
	if writs then add("Writ") end
	return terms
end
W.LearnTerms = LearnTerms

-- Searches for a list of { id, name, need }: no doubles, none read in the last `fresh` seconds.
local function Fresh(id, fresh)
	local l = id and W.listings[id]
	return l and not l.browse and Now() - l.at < fresh
end
local function AddSearch(list, seen, id, name, need, fresh)
	local key = id or name
	if not key or seen[key] or Fresh(id, fresh) then return end
	seen[key] = true
	list[#list + 1] = { id = id, name = name, need = need }
end

-- Every material of the known crates of a kind (the Crates and Writs pages' "Fast scan", Ben, Dec 24:
-- it said "No materials to scan" with no crate known: it now learns them first).
function W.FastScanKind(kind)
	if W.fast then return end
	if not ns.ahOpen then
		W.status = L["The auction house must be open."]
		if W.OnChange then W.OnChange() end
		return
	end
	W.LearnAll(true)
	local terms = LearnTerms(kind == "crate", kind == "writ", true)
	Start({}, {
		learn = terms,
		build = function()
			local list, seen = {}, {}
			for _, m in ipairs(W.Materials(W.Rows(kind))) do AddSearch(list, seen, m.id, m.name, m.need, 60) end
			return list
		end,
		doneText = function(f)
			local n = #f.ids - (f.priceFrom or 0)
			if n == 0 then return W.NothingKnownText(kind == "crate", kind == "writ") end
			return L["Fast scan done: %d of %d materials priced."]:format(f.done, n)
		end,
	})
end

-- What to say when no crate or writ could be read (none on sale, or tooltips without materials).
function W.NothingKnownText(crates, writs)
	local w = W.DB()
	local known = 0
	for _, c in pairs(w and w.crates or {}) do
		if (c.kind == "crate" and crates) or (c.kind == "writ" and writs) then known = known + 1 end
	end
	if known > 0 then return L["Every material is priced already (read in the last minutes)."] end
	local unread = 0
	for _ in pairs(W.unread) do unread = unread + 1 end
	if unread > 0 then
		return L["%d crates or writs found, but their tooltips name no material VendorFloor can read. Type /vf debug waylaid and send the lines."]:format(unread)
	end
	return L["No Waylaid crates or Craftsman's Writs on sale right now, none in your bags and no delivery quest in your log."]
end

-- The crates worth pricing for a goal: by their cost per favor (or reputation) from the prices known
-- now (history, the listings, the crate's own price on sale), the cheapest PLAN_TYPES, plus up to
-- PLAN_UNKNOWN whose cost is not known yet (they may be the cheapest). Returns the searches: the
-- crate items and their materials, none read in the last FRESH seconds.
local PLAN_TYPES, PLAN_UNKNOWN = 6, 3
function W.PlanTargets(o)
	local w = W.DB()
	local known, unknown = {}, {}
	for _, c in pairs(w and w.crates or {}) do
		if (c.kind == "crate" and o.crates) or (c.kind == "writ" and o.writs) then
			W.WritUpdate(c)
			local favor, rep = W.Gives(c)
			local gives = o.kind == "rep" and ((rep or 0) + (favor or 0) / W.RECEIPT_FAVOR * W.RECEIPT_REP) or favor
			if gives and gives > 0 and c.options and c.options[1] then
				local crate = 0 ---@type number|nil
				if c.id and not c.quest and not (o.bags and (W.bagCounts[c.id] or 0) > 0) then
					local p = W.PriceInfo(c.id)
					crate = p and p.unit or nil
				end
				local best
				for _, opt in ipairs(c.options) do
					local cost = W.OptionCost(opt, nil, nil)
					if cost and (not best or cost < best) then best = cost end
				end
				if crate and best then
					known[#known + 1] = { c = c, per = (crate + best) / gives }
				elseif c.quest or W.crateAH[c.id] or (W.bagCounts[c.id] or 0) > 0 then
					unknown[#unknown + 1] = { c = c } -- on sale, in the bags or a quest: price it
				end
			end
		end
	end
	tsort(known, function(a, b) return a.per < b.per end)
	local list, seen = {}, {}
	local function add(c)
		if c.id and not c.quest then AddSearch(list, seen, c.id, c.name, 1, FRESH) end
		for _, opt in ipairs(c.options or {}) do
			for _, m in ipairs(opt.mats or {}) do
				if not m.id and m.name then m.id = W.Resolve(m.name) end
				AddSearch(list, seen, m.id, m.name, m.need, FRESH)
			end
		end
	end
	for i = 1, min(#known, PLAN_TYPES) do add(known[i].c) end
	for i = 1, min(#unknown, PLAN_UNKNOWN) do add(unknown[i].c) end
	return list
end

-- The goal planner's one click (Ben, Dec 24): looks up the crates and writs on sale, reads what they
-- ask for, prices the crates and materials worth it in one queue and plans the cheapest way, all in
-- one go with a progress bar. o: the planner's options (Waylaid.lua GoalOptions). onDone(plan).
function W.RunGoal(o, onDone)
	if W.fast then return false end
	W.LearnAll(true)
	local function Plan()
		local plan = W.Plan(o)
		W.lastPlan = plan
		if onDone then onDone(plan) end
		return plan
	end
	if not ns.ahOpen then
		Plan()
		W.status = L["The auction house must be open to look up the crates and prices: planned from the prices known."]
		if W.OnChange then W.OnChange() end
		return false
	end
	Start({}, {
		goal = true,
		learn = LearnTerms(o.crates, o.writs),
		build = function() return W.PlanTargets(o) end,
		doneText = function(f)
			local plan = Plan()
			if not plan.steps[1] then return W.NothingKnownText(o.crates, o.writs) end
			local unit = o.kind == "rep" and L["rep"] or L["favor"]
			return L["Cheapest way: %s for %d %s (%d prices read)."]:format(ns.Money and ns.Money(floor(plan.total + 0.5)) or tostring(plan.total),
				floor(plan.achieved + 0.5), unit, f.done)
		end,
	})
	return true
end

-- /vf debug waylaid: the crates and writs known and the ones whose tooltip could not be read.
function W.Debug()
	local P = ns.Print or print
	local w = W.DB()
	local n = 0
	for key, c in pairs(w and w.crates or {}) do
		n = n + 1
		local opts = {}
		for _, opt in ipairs(c.options or {}) do
			local parts = {}
			for _, m in ipairs(opt.mats or {}) do parts[#parts + 1] = ("%dx %s (%s)"):format(m.need or 0, tostring(m.name), tostring(m.id)) end
			opts[#opts + 1] = table.concat(parts, " + ")
		end
		local p = c.id and W.PriceInfo(c.id)
		local gf, gr, est = W.Gives(c)
		P(("waylaid %s: %s [%s, %s, %s] favor=%s rep=%s gives=%s/%s%s%s price=%s | %s"):format(key, tostring(c.name), tostring(c.kind), tostring(c.source),
			tostring(c.tier), tostring(c.favor), tostring(c.rep), gf and ("%.1f"):format(gf) or "-", gr and ("%d"):format(gr) or "-",
			est and " (estimate)" or "", c.amountUnknown and " amount unknown" or "", tostring(p and p.unit), table.concat(opts, " OR ")))
	end
	for id, u in pairs(W.unread) do
		P(("waylaid unread %d %s:"):format(id, tostring(u.name)))
		for i, line in ipairs(u.lines or {}) do
			if i > 20 then break end
			P("   " .. tostring(line):gsub("|", "||"))
		end
	end
	local terms = {}
	for t, at in pairs(W.browsedAt) do terms[#terms + 1] = ("%s %ds ago"):format(t, Now() - at) end
	P(("waylaid: %d known, looked up: %s, run: %s"):format(n, terms[1] and table.concat(terms, ", ") or "never",
		W.fast and (W.fast.phase .. " " .. W.fast.i .. "/" .. #W.fast.ids) or "none"))
end

---------------------------------------------------------------------------
-- Goal planner: the cheapest turn-ins first, one at a time, from what is listed now on
---------------------------------------------------------------------------

-- One more crate item for a turn-in: from the bags (free, o.bags) or bought (W.Cost of the next one
-- after `used`). Returns cost, fromBags, short (beyond what is listed), estimated; nil when the crate
-- has no price and none is in the bags. A delivery quest (no item) costs nothing.
local function CrateCost(c, o, used, bagCrates)
	if not c.id or c.quest then return 0, false, 0, false end
	if o.bags and (bagCrates[c.id] or 0) > 0 then return 0, true, 0, false end
	local cost, est, short = W.Cost(c.id, 1, used[c.id] or 0)
	if not cost then return nil end
	return cost, false, short or 0, est
end
W.CrateCost = CrateCost

-- o: { kind = "favor" | "rep", missing = n, crates, writs, cash, bags, crateCost }. crateCost: the
-- crate or writ item is bought too (the goal planner: "what is cheapest to buy, crate and
-- materials", Ben, Dec 24); a crate without a price and none in the bags is left out then. Returns
-- { steps = { { c, times, gives, cost, crateCost, crates } }, total, achieved, short,
--   mats = { id -> n }, crates = { id -> n to buy }, bagsUsed = { id -> n }, bagsValue, receipts }.
function W.Plan(o)
	local w = W.DB()
	local plan = { steps = {}, total = 0, achieved = 0, mats = {}, crates = {}, bagsUsed = {}, bagsValue = 0 }
	if not w or (o.missing or 0) <= 0 then return plan end
	local bags = {}
	local used = {}
	local entries = {}
	for _, c in pairs(w.crates) do
		if (c.kind == "crate" and o.crates) or (c.kind == "writ" and o.writs) then
			W.WritUpdate(c)
			local favor, rep = W.Gives(c)
			local gives
			if o.kind == "favor" then
				gives = favor
			else
				gives = (rep or 0) + (favor or 0) / W.RECEIPT_FAVOR * W.RECEIPT_REP * W.RepFactor()
			end
			if gives and gives > 0 then
				entries[#entries + 1] = { c = c, gives = gives }
				-- a material read by name before its item was known: its ID may be known by now
				for _, opt in ipairs(c.options or {}) do
					for _, m in ipairs(opt.mats or {}) do
						if not m.id and m.name then m.id = W.Resolve(m.name, true) end
					end
				end
			end
		end
	end
	if o.bags and C_Item and C_Item.GetItemCount then
		for _, e in ipairs(entries) do
			for _, opt in ipairs(e.c.options or {}) do
				for _, m in ipairs(opt.mats) do
					if m.id and not bags[m.id] then bags[m.id] = C_Item.GetItemCount(m.id) or 0 end
				end
			end
		end
	end
	local bagCrates = {}
	if o.crateCost and o.bags then
		for id, n in pairs(W.bagCounts or {}) do bagCrates[id] = n end
	end
	local left = o.missing
	-- reputation: the favor you have turns into receipts first, for free
	if o.kind == "rep" and (o.haveFavor or 0) >= W.RECEIPT_FAVOR then
		local n = floor(o.haveFavor / W.RECEIPT_FAVOR)
		local rep = n * W.RECEIPT_REP * W.RepFactor()
		plan.receipts = n
		plan.steps[#plan.steps + 1] = { receipt = true, times = n, gives = rep, cost = 0 }
		left = left - rep
		plan.achieved = plan.achieved + rep
	end
	local byKey = {}
	for _ = 1, 500 do
		if left <= 0 then break end
		local best
		for _, e in ipairs(entries) do
			local cash, pouch = W.Cashback(e.c)
			---@type number|nil, boolean|nil, number|nil, boolean|nil
			local crate, crateBags, crateShort, crateEst = 0, false, 0, false
			if o.crateCost then crate, crateBags, crateShort, crateEst = CrateCost(e.c, o, used, bagCrates) end
			for _, opt in ipairs(crate and e.c.options or {}) do
				local cost, est, _, mats, short = W.OptionCost(opt, used, bags)
				if cost then
					cost = cost + crate
					local net = cost
					if o.cash and cash then net = cost - cash - (pouch or 0) end
					local per = net / e.gives
					-- what is listed now first; beyond the listing only when nothing else is left
					local late = (short or 0) + (crateShort or 0) > 0
					if not best or (best.late and not late) or (late == best.late and per < best.per) then
						best = { e = e, opt = opt, cost = cost, net = net, per = per, mats = mats, est = est or crateEst, late = late,
							crate = crate, crateBags = crateBags }
					end
				end
			end
		end
		if not best then break end
		local cid = best.e.c.id
		if o.crateCost and cid and not best.e.c.quest then
			if best.crateBags then
				bagCrates[cid] = bagCrates[cid] - 1
				plan.bagsUsed[cid] = (plan.bagsUsed[cid] or 0) + 1
			else
				used[cid] = (used[cid] or 0) + 1
				plan.crates[cid] = (plan.crates[cid] or 0) + 1
			end
		end
		for _, m in ipairs(best.mats) do
			if m.id then
				if m.fromBags > 0 then
					bags[m.id] = bags[m.id] - m.fromBags
					plan.bagsUsed[m.id] = (plan.bagsUsed[m.id] or 0) + m.fromBags
					plan.bagsValue = plan.bagsValue + m.fromBags * ((W.PriceInfo(m.id) or {}).unit or 0)
				end
				local buyN = m.need - m.fromBags
				if buyN > 0 then
					used[m.id] = (used[m.id] or 0) + buyN
					plan.mats[m.id] = (plan.mats[m.id] or 0) + buyN
				end
			end
		end
		local key = best.e.c.key .. "#" .. tostring(best.opt)
		local s = byKey[key]
		if not s then
			s = { c = best.e.c, opt = best.opt, times = 0, gives = 0, cost = 0, crateCost = 0, crates = 0 }
			byKey[key] = s
			plan.steps[#plan.steps + 1] = s
		end
		s.times, s.gives, s.cost = s.times + 1, s.gives + best.e.gives, s.cost + best.net
		if best.crate and best.crate > 0 then s.crateCost, s.crates = s.crateCost + best.crate, s.crates + 1 end
		s.est = s.est or best.est
		plan.total = plan.total + best.net
		plan.achieved = plan.achieved + best.e.gives
		left = left - best.e.gives
	end
	plan.short = left > 0 and left or nil
	return plan
end

-- What is still missing for the goal: missing, have, target (favor or reputation).
function W.GoalNeed()
	local w = W.DB()
	local g = w and w.goal or { kind = "favor", amount = 30 }
	if g.kind == "rep" then
		local rep = W.Rep()
		local rank = W.RANKS[g.rank or 3] or W.RANKS[3]
		local have = rep and rep.value or 0
		return max(rank.at - have, 0), have, rank.at, rep ~= nil
	end
	local have = W.Favor()
	W.lastFavor = have or W.lastFavor
	local target = tonumber(g.amount) or 30
	return max(target - (have or 0), 0), have, target, have ~= nil
end

---------------------------------------------------------------------------
-- Events (an own frame: the handlers table of VendorFloor.lua stays as it is)
---------------------------------------------------------------------------

local function OnEvent(_, event, a1, a2, a3)
	if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
		local f = W.fast
		if f and f.cur and f.cur.id == a1 then Answered(f.cur, true) end
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
		local f = W.fast
		if f and f.cur and type(a1) == "table" and a1.itemID == f.cur.id then Answered(f.cur, false) end
	elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
		local f = W.fast
		if f and f.cur and f.cur.browse and f.cur.sent then
			if f.cur.learn then LearnBrowsed(f.cur) else Browsed(f.cur) end
		end
	elseif event == "QUEST_TURNED_IN" then
		W.OnTurnIn(a1, a3)
	elseif event == "CHAT_MSG_COMBAT_FACTION_CHANGE" then
		W.OnFactionMessage(a1)
	elseif event == "CHAT_MSG_LOOT" then
		W.OnLoot(a1)
	elseif event == "LOOT_OPENED" then
		W.OnLootOpened()
	elseif event == "LOOT_CLOSED" then
		W.OnLootClosed()
	elseif event == "QUEST_ACCEPTED" or event == "QUEST_LOG_UPDATE" then
		if W.shown and W.OnChange then W.OnChange() end
	elseif event == "AUCTION_HOUSE_CLOSED" then
		if W.fast then Finish("") end
	end
	local _ = a2
end

if CreateFrame then
	local frame = CreateFrame("Frame")
	for _, e in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "QUEST_TURNED_IN",
		"CHAT_MSG_COMBAT_FACTION_CHANGE", "CHAT_MSG_LOOT", "LOOT_OPENED", "LOOT_CLOSED", "QUEST_ACCEPTED",
		"AUCTION_HOUSE_CLOSED" }) do
		pcall(frame.RegisterEvent, frame, e)
	end
	frame:SetScript("OnEvent", OnEvent)
end

-- For the automated tests; unused in the game.
W.test = { OnEvent = OnEvent, Material = Material, RepGain = RepGain }
