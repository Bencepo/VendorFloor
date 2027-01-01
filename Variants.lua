-- VendorFloor: the links of random-suffix variants ("of Healing", "of the Owl"), so their weapon DPS
-- shows in the Buy side's results without opening each item's auctions.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- What Ben's /vf debug dps showed (Dec 24, 17:27): Forever writes the suffix of a variant as a
-- bonus ID in the item link, not as the link's suffix field, and the item key's itemSuffix is yet
-- another ID (the suffix's name entry):
--   item key   2078 / level 18 / itemSuffix 14315  "Northern Shortsword of Healing"
--   auction    item:2078::::::::13:1488::1:1:12920:1:28:5254:::::   (DPS 5.9, the right one)
--   item key   2078 / level 18 / itemSuffix 14314  "Northern Shortsword of Magic"
--   auction    item:2078::::::::13:1488::1:1:12917:1:28:5254:::::   (DPS 5.9)
-- Fields after the item ID: enchant, four gems, suffix, unique ID (all empty), link level (13),
-- specialization (1488), modifiers mask (empty), item context (1), number of bonus IDs (1), the
-- bonus IDs (12920), number of modifiers (1), modifier type and value pairs (28, 5254).
--
-- So every real auction link VendorFloor sees teaches which bonus IDs a suffix has: item searches
-- (item key and link side by side) and the full scan (link only: the suffix is told by the name,
-- "Northern Shortsword of Healing" minus the item's own name). A result row with a learned suffix
-- gets a link built the same way, and its tooltip gives the DPS.
--
-- The key: in Classic the stats of a random suffix grow with the item level, so one suffix name has
-- other bonus IDs on other levels. The map is kept per item key (exact), per suffix and item level,
-- and per suffix alone; a key that has seen two different bonus lists is marked mixed and not used.
-- Lookups go from exact to loose: item, suffix + level, suffix name + level, suffix, suffix name.
--
-- db.suffixBonus = {
--   item  = { ["itemID:level:suffixID"] = entry, ["itemID:level:of Healing"] = entry },
--   id    = { ["suffixID:level"] = entry, ["suffixID"] = entry },
--   name  = { ["of Healing:level"] = entry, ["of Healing"] = entry },
--   mixed = { ["id:14315"] = true, ... },      -- keys that saw two different bonus lists
--   mods  = { [itemID] = "level:spec:mask:context|modifiers" }, -- the item's own link fields
--   n     = number of item entries (the table starts again past ITEM_MAX)
-- }
-- entry = "level:spec:mask:context|numBonus:bonus...|numModifiers:type:value...", for 12920 above:
-- "13:1488::1|1:12920|1:28:5254".

local _, ns = ...
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local V = {}
ns.Variants = V

local ITEM_MAX = 6000
local seen = {}      -- link bodies harvested this session (the full scan sees each variant often)
local baseName = {}  -- itemID -> the item's own name (no suffix), this session

local function Map()
	if not db then return nil end
	local m = db.suffixBonus
	if type(m) ~= "table" then
		m = {}
		db.suffixBonus = m
	end
	for _, k in ipairs({ "item", "id", "name", "mixed", "mods" }) do
		if type(m[k]) ~= "table" then m[k] = {} end
	end
	m.n = tonumber(m.n) or 0
	return m
end
V.Map = Map

-- The fields of a link after the item ID: level, spec, mask, context, the bonus list and the
-- modifiers. nil for a link without bonus IDs (plain items: nothing to learn).
-- Returns id, pre ("level:spec:mask:context"), bonus ("n:b1:..."), mods ("n:t:v..." or "").
local HEAD = "^(%d+)" .. (":[^:]*"):rep(7) .. ":([^:]*):([^:]*):([^:]*):([^:]*):([^:]*):?(.*)$"
function V.Parse(link)
	if type(link) ~= "string" or (issecretvalue and issecretvalue(link)) then return nil end
	local body = link:match("item:([^|]+)")
	if not body then return nil end
	local id, level, spec, mask, ctx, nb, rest = body:match(HEAD)
	nb = tonumber(nb)
	if not (id and nb and nb > 0) then return nil end
	local bonus, pos = tostring(nb), 1
	for _ = 1, nb do
		local v, p = rest:match("^(%-?%d+):?()", pos)
		if not v then return nil end
		bonus, pos = bonus .. ":" .. v, p
	end
	local mods = ""
	local nm, p = rest:match("^(%d+):?()", pos)
	nm = tonumber(nm)
	if nm then
		mods, pos = tostring(nm), p
		for _ = 1, nm * 2 do
			local v, q = rest:match("^(%-?%d+):?()", pos)
			if not v then break end
			mods, pos = mods .. ":" .. v, q
		end
	end
	return tonumber(id), level .. ":" .. spec .. ":" .. mask .. ":" .. ctx, bonus, mods, body
end

local function Split(entry)
	local pre, bonus, mods = entry:match("^([^|]*)|([^|]*)|?(.*)$")
	return pre, bonus, mods
end

-- The suffix text of a link by its bonus IDs, for a link whose name does not tell it (Ben, Dec 29): one bonus ID
-- belongs to one suffix (4,613 learned entries of his, none with two). nil: not learned, or no suffix.
local textOf -- bonus list -> "of the Tiger"
local function TextOfBonus(m, bonus)
	if not textOf then
		textOf = {}
		for key, entry in pairs(m.item) do
			local text = key:match("^%d+:%d+:(%D.*)$")
			local _, list = Split(entry)
			if text and list then textOf[list] = text end
		end
	end
	return bonus and textOf[bonus]
end
function V.TextOf(link)
	local id, _, bonus = V.Parse(link)
	local m = id and Map()
	if not m then return nil end
	return TextOfBonus(m, bonus)
end

-- What the name of a variant adds to the item's own name ("of Healing"), or nil.
function V.SuffixText(id, fullName)
	if type(fullName) ~= "string" or (issecretvalue and issecretvalue(fullName)) then return nil end
	local base = baseName[id]
	if not base then
		base = ns.GetItemInfo and ns.GetItemInfo(id)
		if type(base) ~= "string" then return nil end
		baseName[id] = base
	end
	if #fullName > #base + 1 and fullName:sub(1, #base + 1) == base .. " " then return fullName:sub(#base + 2) end
	return nil
end

-- The suffix of an item key ("of the Monkey"), for a search result: the auction house names such a row by the item
-- alone (Ben, Dec 31: nine times "Feral Harness"). name: the row's name, when it has the suffix after all. Else the first line of
-- the key's own tooltip (in the client's language), else what the auctions seen so far taught. One suffix ID has
-- one text, on every item. nil: a plain item, or not known.
local keyText = {} -- itemSuffix -> text
local keyTried = {} -- itemSuffix -> when it was not known: asked again a second later (names load late)
function V.KeyText(key, name)
	if type(key) ~= "table" or not key.itemID then return nil end
	local suffix = tonumber(key.itemSuffix) or 0
	local text = V.SuffixText(key.itemID, name) or keyText[suffix]
	if suffix == 0 or text then return text end
	local now = GetTime()
	if keyTried[suffix] and now - keyTried[suffix] < 1 then return nil end
	keyTried[suffix] = now
	local tips = rawget(_G, "C_TooltipInfo")
	if type(tips) == "table" and tips.GetItemKey then
		local ok, data = pcall(tips.GetItemKey, key.itemID, tonumber(key.itemLevel) or 0, suffix)
		local line = ok and type(data) == "table" and type(data.lines) == "table" and data.lines[1]
		text = line and V.SuffixText(key.itemID, line.leftText)
	end
	if not text then
		local m, entry = Map(), V.Entry(key)
		local _, bonus = Split(entry or "")
		text = m and TextOfBonus(m, bonus) or nil
	end
	keyText[suffix] = text
	return text
end

-- Keeps an entry under a loose key; a different bonus list under the same key marks it mixed.
local function PutLoose(m, kind, key, entry, bonus)
	local t = m[kind]
	local old = t[key]
	if old and old ~= entry then
		local _, oldBonus = Split(old)
		if oldBonus ~= bonus then m.mixed[kind .. ":" .. key] = true end
	end
	t[key] = entry
end

local function PutItem(m, key, entry)
	if not m.item[key] then
		m.n = m.n + 1
		if m.n > ITEM_MAX then
			m.item, m.n = {}, 1
		end
	end
	m.item[key] = entry
end

local function Learn(m, id, level, suffix, text, pre, bonus, mods)
	local entry = pre .. "|" .. bonus .. "|" .. mods
	level = tonumber(level) or 0
	if suffix and suffix ~= 0 then
		PutItem(m, id .. ":" .. level .. ":" .. suffix, entry)
		PutLoose(m, "id", suffix .. ":" .. level, entry, bonus)
		PutLoose(m, "id", tostring(suffix), entry, bonus)
	end
	if text then
		if textOf then textOf[bonus] = text end
		PutItem(m, id .. ":" .. level .. ":" .. text, entry)
		PutLoose(m, "name", text .. ":" .. level, entry, bonus)
		PutLoose(m, "name", text, entry, bonus)
	end
	m.mods[id] = pre .. "|" .. mods
	V.version = (V.version or 0) + 1
end

-- An auction's link next to its item key (item searches, the Buy side's listings).
function V.Learn(key, link)
	if type(key) ~= "table" or not key.itemID then return false end
	local id, pre, bonus, mods = V.Parse(link)
	local m = id and Map()
	if not m then return false end
	local suffix = tonumber(key.itemSuffix) or 0
	local text = V.SuffixText(id, link:match("%[(.-)%]"))
	if suffix == 0 and not text then return false end
	Learn(m, id, key.itemLevel, suffix, text, pre, bonus, mods)
	return true
end

-- An auction's link alone (the full scan, every auction): cheap for links without bonus IDs and
-- for a variant seen before this session. level: the item level of the link (the scan reads it).
function V.Harvest(itemID, link, level)
	if type(link) ~= "string" or not link:find("|h[", 1, true) then return false end
	local id, pre, bonus, mods, body = V.Parse(link)
	if not (id and body) or seen[body] then return false end
	seen[body] = true
	local m = Map()
	local text = m and V.SuffixText(itemID or id, link:match("%[(.-)%]"))
	if not text then return false end
	Learn(m, itemID or id, level, nil, text, pre, bonus, mods)
	return true
end

-- The learned entry for an item key (and the row's name, for the full scan's name map), and how it
-- was found; nil while the suffix is not learned.
function V.Entry(key, name)
	local m = Map()
	if not (m and type(key) == "table" and key.itemID) then return nil end
	local id, level, suffix = key.itemID, tonumber(key.itemLevel) or 0, tonumber(key.itemSuffix) or 0
	local text = V.SuffixText(id, name)
	local tries = {}
	if suffix ~= 0 then tries[#tries + 1] = { "item", id .. ":" .. level .. ":" .. suffix } end
	if text then tries[#tries + 1] = { "item", id .. ":" .. level .. ":" .. text } end
	if suffix ~= 0 then tries[#tries + 1] = { "id", suffix .. ":" .. level } end
	if text then tries[#tries + 1] = { "name", text .. ":" .. level } end
	if suffix ~= 0 then tries[#tries + 1] = { "id", tostring(suffix) } end
	if text then tries[#tries + 1] = { "name", text } end
	for _, t in ipairs(tries) do
		local e = m[t[1]][t[2]]
		if e and not m.mixed[t[1] .. ":" .. t[2]] then return e, t[1] .. " " .. t[2] end
	end
	return nil
end

-- The link of a variant the way Forever writes it, from the learned bonus IDs (nil while unknown).
-- The item's own link fields (level, spec, context, modifiers) win when one of its links was seen.
function V.Link(key, name)
	local entry, how = V.Entry(key, name)
	if not entry then return nil end
	local pre, bonus, mods = Split(entry)
	local m = Map()
	local own = m and m.mods[key.itemID]
	if own then
		local p, md = own:match("^([^|]*)|(.*)$")
		if p then pre, mods = p, md end
	end
	local link = "item:" .. key.itemID .. "::::::::" .. pre .. ":" .. bonus
	if mods and mods ~= "" then link = link .. ":" .. mods end
	return link, how
end

-- Lines for /vf debug dps: how many suffixes are known and the entries of one suffix.
function V.DebugLines(key, name)
	local m = Map()
	local out = {}
	if not m then return out end
	local ni, nl, nn, nx = 0, 0, 0, 0
	for _ in pairs(m.item) do ni = ni + 1 end
	for _ in pairs(m.id) do nl = nl + 1 end
	for _ in pairs(m.name) do nn = nn + 1 end
	for _ in pairs(m.mixed) do nx = nx + 1 end
	out[#out + 1] = ("  suffix map: %d item, %d suffix, %d name entries, %d mixed"):format(ni, nl, nn, nx)
	local suffix = type(key) == "table" and tonumber(key.itemSuffix) or 0
	local text = type(key) == "table" and V.SuffixText(key.itemID, name)
	local keys = {}
	for k in pairs(m.id) do
		if suffix ~= 0 and (k == tostring(suffix) or k:find("^" .. suffix .. ":")) then keys[#keys + 1] = "id " .. k end
	end
	for k in pairs(m.name) do
		if text and k:sub(1, #text) == text then keys[#keys + 1] = "name " .. k end
	end
	table.sort(keys)
	for _, k in ipairs(keys) do
		local kind, rest = k:match("^(%a+) (.*)$")
		out[#out + 1] = ("    %s = %s%s"):format(k, tostring(m[kind][rest]), m.mixed[kind .. ":" .. rest] and " (mixed)" or "")
	end
	return out
end

-- For the automated tests; unused in the game.
V.test = { seen = seen, baseName = baseName }
