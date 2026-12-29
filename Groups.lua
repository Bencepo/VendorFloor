-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Groups (2.0.2, Buy > Groups): a name filter, an item type and a level range, e.g. one-hand
-- weapons "of the Monkey", level 1-10, and an optional minimum profit. "Search group" reads what is
-- on sale. The group's ratio is the low quarter (25th percentile) of believable auction house value
-- ÷ vendor price over the items found; an item's group price is its vendor price x that ratio.
-- What is listed below its group price is a candidate to buy, one click per purchase; it shows when it
-- also keeps the margins (the group's minimum profit, and the percent below the group price:
-- db.groupBelow, or the group's own pct). Sorted by a click on a column (db.groupSort). The Sell side
-- posts your own items of a group at the group price, and they go to the vendor below (vendor price +
-- deposit) / 0.95. No built-in groups: you make them or import a text (VFG1:).
--
-- "Only useful combinations" (on by default): a suffix counts as a find and a sample when a class
-- that wears or wields the item wants its stats, when you sold that suffix on that kind of item in
-- the last 14 days (G.Demand), or when the group's filter names the suffix. Some combinations are
-- never a find (G.Never), whatever else says so.
-- At most 3 comparable listings may be below a group price: with more, the price goes down to the 4th
-- cheapest of them (never below the floor). Ticked groups are
-- searched together. Substitutes (the same suffix on the same kind of item within 3 levels) cap what
-- a suffix item can be sold for, and price it on the Sell side when it is not on offer itself.

local _, ns = ...
local GetItemInfo = ns.GetItemInfo
local floor, ceil, max, abs, min = math.floor, math.ceil, math.max, math.abs, math.min
local ipairs, pairs, select, tonumber, type = ipairs, pairs, select, tonumber, type
local tsort, tremove = table.sort, table.remove
local wipe = wipe
local L = ns.L
local AH = C_AuctionHouse
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value)
	db = value
	-- the finds start with the most profit an hour (2.0.2): a column clicked before that is forgotten once
	if db and db.groupSortNew ~= 2 then db.groupSort, db.groupSortNew = nil, 2 end
end)

-- found: group -> its candidates of the last search; result: the last run, merged; listed: units on
-- offer per item name; session: lows read this session; miss: items opened without a fitting variant;
-- bids: purchases sent and not confirmed
local G = { found = {}, comps = {}, cache = {}, items = {}, session = {}, miss = {}, seen = {}, bids = {} }
ns.Groups = G

G.MIN_SAMPLES = 3   -- fewer items: no group price
G.KEEP_DAYS = 14    -- samples older than this are left out
local MAX_PAGES = 40
local MAX_DRILL = 30  -- item searches per run for the variants of gear the item list does not name
G.PLAIN_KEEP = 14 * 86400 -- how long an item seen without a suffix counts as one that never has any
local MISS_KEEP = 1800 -- an item without a fitting variant is not opened again for this long
local SCAN_FRESH = 900 -- a full scan this young tells which items to open first
local BELOW_OK = 3     -- listings below a group price that are still fine; with more it goes down
local SIMILAR_LEVELS, SIMILAR_MIN = 3, 3
local WIDE_LEVELS = 5    -- the wider steps of the reference search (G.Similar)
local LOW_FRESH = 2 * 86400 -- a stored low this young counts as on offer
local ANSWER_WAIT = 20   -- seconds a browse query may take before it is sent once more
G.ITEM_WAIT = 4          -- the same for one item's search; after the second time the item is skipped
local CACHE_KEEP = 300   -- browse and item results answer another group search this long
local NAME_TRIES = 60
G.NAME_STILL = 10        -- ... and as soon as this many looks in a row brought no new one
local CUT = ns.AH_CUT or 0.95

function G.All()
	if not db then return {} end
	db.groups = db.groups or {}
	return db.groups
end

-- Your groups between the addon's own (GroupScan.lua G.Own): the watchlist first.
function G.Every()
	local own, out = G.Own, {}
	if own and db then out[1] = own.watch end
	for _, group in ipairs(G.All()) do out[#out + 1] = group end
	if own and db then out[#out + 1] = own.de end
	if own and db and ns.FlipsOn() then out[#out + 1] = own.rest end
	return out
end

-- Those of a list a live search can read: Disenchant and Market Flips come from the full scan only.
G.SCAN_ONLY = { de = true, rest = true }
function G.Live(groups)
	local out = {}
	for _, group in ipairs(groups) do
		if not G.SCAN_ONLY[group.virtual] and not (group.virtual == "watch" and not group.ids[1]) then out[#out + 1] = group end
	end
	return out
end

---------------------------------------------------------------------------
-- Work over frames: all of a group run's processing is one coroutine that gives the frame back
-- after BUDGET ms (25 groups in one frame froze the game). G.Step() marks the end of a work unit.
---------------------------------------------------------------------------

local BUDGET = 4
local sliceAt -- debugprofilestop at the start of this slice; nil outside a job
G.work = 0

local function Clock()
	local t = debugprofilestop and debugprofilestop()
	return type(t) == "number" and t or nil
end

function G.Step()
	G.work = G.work + 1
	if sliceAt and Clock() - sliceAt >= BUDGET then coroutine.yield() end
end
local Step = G.Step

-- Calls into the window or the query queue from a run: never paused there (other code on the way
-- may do work of its own, or sit in a pcall).
local function Outside(fn, ...)
	local at = sliceAt
	sliceAt = nil
	local result = fn(...)
	sliceAt = at
	return result
end

local function Resume(co)
	if G.job ~= co then return end
	sliceAt = Clock()
	local from = sliceAt
	local ok, err = coroutine.resume(co)
	sliceAt = nil
	if from then G.slices, G.slowest = (G.slices or 0) + 1, max(G.slowest or 0, Clock() - from) end
	if not ok then
		G.job, G.run = nil, nil
		if geterrorhandler then geterrorhandler()(err) end
		return
	end
	if coroutine.status(co) == "dead" then
		if G.job == co then G.job = nil end
		return
	end
	C_Timer.After(0, function() Resume(co) end)
end

-- Runs fn in slices; at once where the game's clock or timers are missing (tests).
local function Start(fn)
	if not (Clock() and C_Timer and type(C_Timer.After) == "function") then return fn() end
	G.job = coroutine.create(fn)
	Resume(G.job)
end

---------------------------------------------------------------------------
-- Item types
---------------------------------------------------------------------------

local WEAPON, ARMOR = 2, 4
local ONE_HAND = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true }
local TWO_HAND = { INVTYPE_2HWEAPON = true }
local RANGED = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true }

-- What the game tells of an item never changes: asked once and kept (the similar-item search goes
-- through thousands of them per row). Items not loaded yet are asked again.
G.facts = { inst = {}, info = {}, lower = {}, parsed = {}, has = {}, hasCount = 0, kind = {}, NONE = {}, usable = {}, families = {} }

function G.facts.Instant(id)
	local e = G.facts.inst[id]
	if not e then
		local get = C_Item and C_Item.GetItemInfoInstant
		if not get then return nil end
		local itemID, _, _, loc, _, classID, sub = get(id)
		if not itemID then return nil end
		e = { loc, classID, sub }
		G.facts.inst[id] = e
	end
	return e[1], e[2], e[3]
end

-- name, quality, item level, required level, vendor price; nil while not loaded
function G.facts.Info(id)
	local e = G.facts.info[id]
	if not e then
		local name, _, quality, ilvl, req, _, _, _, _, _, vendor = GetItemInfo(id)
		if not name then return nil end
		e = { name, quality, ilvl, req, vendor }
		G.facts.info[id] = e
	end
	return e[1], e[2], e[3], e[4], e[5]
end

local function ClassName(classID)
	local f = C_Item and C_Item.GetItemClassInfo
	return f and f(classID) or nil
end
local function SubName(classID, sub)
	local f = C_Item and C_Item.GetItemSubClassInfo
	return f and f(classID, sub) or nil
end

-- A material group (GroupsMat.lua): items bought by the unit, not gear.
function G.IsMat(group) return group and group.kind == "mat" or false end

-- The choices of the editor: { key, label }.
function G.Types()
	local list = {
		{ "any", L["Any item"] },
		{ "weapon", L["All weapons"] },
		{ "1h", L["One-hand weapons"] },
		{ "2h", L["Two-hand weapons"] },
		{ "ranged", L["Ranged weapons"] },
	}
	for _, sub in ipairs({ 0, 1, 4, 5, 7, 8, 10, 13, 15, 2, 3, 18, 19, 6 }) do
		local name = SubName(WEAPON, sub)
		if name and name ~= "" then list[#list + 1] = { "w:" .. sub, name } end
	end
	list[#list + 1] = { "armor", ClassName(ARMOR) or L["All armor"] }
	for _, sub in ipairs({ 1, 2, 3, 4, 6 }) do
		local name = SubName(ARMOR, sub)
		if name and name ~= "" then list[#list + 1] = { "a:" .. sub, name } end
	end
	list[#list + 1] = { "cloak", L["Cloaks"] }
	-- rings, necklaces, trinkets and off-hand items
	local misc = SubName(ARMOR, 0)
	if misc and misc ~= "" then list[#list + 1] = { "a:0", misc } end
	return list
end

function G.TypeLabel(key)
	for _, t in ipairs(G.Types()) do if t[1] == key then return t[2] end end
	return L["Any item"]
end

-- The categories on top of the group list (Ben, Dec 27): a handful of boxes to tick instead of dozens of
-- groups. Every group belongs to exactly one, told by its type; one that takes several kinds of
-- items is in "other".
G.CATS = {
	{ key = "watch", label = L["Watchlist"], icon = "eye" },
	{ key = "weapon", label = L["Weapons"], icon = "sword" },
	{ key = "armor", label = L["Armor"], icon = "shirt" },
	{ key = "jewelry", label = L["Cloaks & jewelry"], icon = "sparkle" },
	{ key = "mats", label = L["Materials"], icon = "layers" },
	{ key = "use", label = L["Consumables"], icon = "droplet" },
	{ key = "other", label = L["Other"], icon = "grid" },
	{ key = "de", label = L["Disenchant"], icon = "flame" },
	{ key = "rest", label = L["Market Flips"], icon = "chart" },
}
G.CAT_CLASS = { [0] = "use", [3] = "mats", [5] = "mats", [7] = "mats" } -- by item class, for material groups

function G.Category(group)
	if group.virtual then return group.virtual end
	if G.IsMat(group) then
		local cat
		local function Add(classID)
			local c = classID and (G.CAT_CLASS[classID] or "other")
			if c then cat = (cat == nil or cat == c) and c or "other" end
		end
		if group.trade then Add(group.trade.classID) end
		for _, id in ipairs(group.ids or {}) do
			local _, classID = G.facts.Instant(id)
			Add(classID)
		end
		return cat or "mats"
	end
	local key = group.type or "any"
	if key == "weapon" or key == "1h" or key == "2h" or key == "ranged" or key:find("^w:") then return "weapon" end
	if key == "cloak" or key == "a:0" then return "jewelry" end
	if key == "armor" or key:find("^a:") then return "armor" end
	return "other"
end

-- gear: "any item" means weapons and armour only (a group with a quality)
local function TypeFits(key, id, gear)
	if not key or key == "any" then
		if not gear then return true end
		local _, class = G.facts.Instant(id)
		return class == WEAPON or class == ARMOR
	end
	local equipLoc, classID, sub = G.facts.Instant(id)
	if not classID then return false end
	if key == "weapon" then return classID == WEAPON end
	if key == "1h" then return classID == WEAPON and ONE_HAND[equipLoc] == true end
	if key == "2h" then return classID == WEAPON and TWO_HAND[equipLoc] == true end
	if key == "ranged" then return classID == WEAPON and RANGED[equipLoc] == true end
	if key == "armor" then return classID == ARMOR end
	if key == "cloak" then return classID == ARMOR and equipLoc == "INVTYPE_CLOAK" end
	local kind, n = key:match("^(%a):(%d+)$")
	if kind == "w" then return classID == WEAPON and sub == tonumber(n) end
	-- cloaks count as cloth in the game: not in "Cloth"
	if kind == "a" then return classID == ARMOR and sub == tonumber(n) and equipLoc ~= "INVTYPE_CLOAK" end
	return false
end

G.TypeFits = TypeFits

function G.Filters(key, gear)
	if not key or key == "any" then return gear and { { classID = WEAPON }, { classID = ARMOR } } or {} end
	if key == "armor" then return { { classID = ARMOR } } end
	if key == "cloak" then return { { classID = ARMOR, subClassID = 1 } } end
	local kind, n = key:match("^(%a):(%d+)$")
	if kind then return { { classID = kind == "w" and WEAPON or ARMOR, subClassID = tonumber(n) } } end
	return { { classID = WEAPON } }
end

---------------------------------------------------------------------------
-- Useful combinations: which stats make sense on which item (the classes' equipment rules)
---------------------------------------------------------------------------

local MELEE, CASTER = { str = true, agi = true, ap = true }, { int = true, spi = true, spell = true }
local AGI_INT, AGI_SPI = { agi = true, int = true }, { agi = true, spi = true }
local STR_INT, STR_SPI = { str = true, int = true }, { str = true, spi = true }
-- the hybrids take spell power and healing next to strength (of the Knight), shaman and druid also
-- next to agility and intellect
local HYBRID = { str = true, int = true, spi = true, spell = true, ap = true }
local AGI_HYBRID = { agi = true, int = true, spi = true, spell = true }
-- on plate only the holy paladin casts (intellect and healing), next to of the Knight's strength and
-- spell power: no spirit
local PLATE_HYBRID, HOLY = { str = true, int = true, spell = true, ap = true }, { int = true, spell = true }

local CLASS_STATS = {
	warrior = { MELEE }, rogue = { MELEE },
	paladin = { MELEE, CASTER, STR_INT, STR_SPI, HYBRID },
	hunter = { MELEE, AGI_INT, AGI_SPI },
	shaman = { MELEE, CASTER, STR_INT, AGI_INT, HYBRID, AGI_HYBRID },
	druid = { MELEE, CASTER, HYBRID, AGI_HYBRID },
	priest = { CASTER }, mage = { CASTER }, warlock = { CASTER },
}

-- class (the English file name) -> the armour subclass it wears below and from level 40, and whether
-- it uses shields. Cloaks, rings, necks, trinkets and held-in-off-hand items: every class.
local CLASSES = {
	WARRIOR = { low = 3, high = 4, shield = true }, PALADIN = { low = 3, high = 4, shield = true },
	HUNTER = { low = 2, high = 3 }, SHAMAN = { low = 2, high = 3, shield = true },
	ROGUE = { low = 2, high = 2 }, DRUID = { low = 2, high = 2 },
	PRIEST = { low = 1, high = 1 }, MAGE = { low = 1, high = 1 }, WARLOCK = { low = 1, high = 1 },
}
G.CLASSES = { "DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR" }

-- weapon subclass -> the classes that can use it
local WEAPON_USERS = {
	[0] = "warrior paladin hunter shaman", [1] = "warrior paladin hunter shaman",
	[2] = "warrior rogue hunter", [3] = "warrior rogue hunter",
	[4] = "warrior paladin rogue priest shaman druid", [5] = "warrior paladin shaman druid",
	[6] = "warrior paladin hunter druid", [7] = "warrior paladin hunter rogue mage warlock",
	[8] = "warrior paladin hunter", [10] = "warrior hunter priest shaman mage warlock druid",
	[13] = "warrior hunter rogue shaman druid", [15] = "warrior hunter rogue priest shaman mage warlock druid",
	[16] = "warrior rogue", [18] = "warrior rogue hunter", [19] = "priest mage warlock",
}

-- armour subclass -> the stats that make sense on it; cloaks, rings, necks and trinkets take any
local ARMOR_STATS = {
	[1] = { CASTER },
	[2] = { MELEE, CASTER, AGI_INT, AGI_SPI, STR_INT, HYBRID, AGI_HYBRID },
	[3] = { MELEE, CASTER, AGI_INT, AGI_SPI, STR_INT, STR_SPI, HYBRID, AGI_HYBRID },
	[4] = { MELEE, STR_INT, PLATE_HYBRID, HOLY },
	[6] = { MELEE, CASTER, STR_INT, STR_SPI, HYBRID }, -- shields
}
local HOLDABLE_STATS = { CASTER }

-- The random suffixes of WoW Forever (by the English name after "of" or "of the"). stats: the main
-- stats (stamina and defense left out), for rows without an auction link and for who would buy one as
-- a substitute. who: the classes for which the suffix is competitive; only for them is it "useful" and
-- a find of a group. An empty who is outclassed by Forever's three-stat suffixes (of the Owl by of the
-- Elder, of the Eagle by of the Sorcerer ...) or of no interest: such items still count when prices are
-- compared. "situational": the classic two-stat suffixes, which no spec wants first but which do
-- sell: useful with your own sales (G.Demand) or when a group names them. The rest of the empty ones
-- only when a group names them. kind "cast"/"heal": also on cloth and off-hand items.
-- Stats: wowhead.com/forever/guide/item-suffixes-in-wow-forever, wowforever.be/guides/item-suffixes
-- Who: our reading of those stats; neither page ranks them.
local SUFFIXES = {}
local function Suffix(name, stats, who, kind) SUFFIXES[name] = { name = name, stats = stats, who = who, kind = kind } end
-- physical
Suffix("bandit", "ap agi", "warrior rogue hunter shaman druid")
Suffix("beast", "agi str", "warrior paladin rogue hunter shaman druid")
Suffix("bear", "str", "warrior paladin shaman druid")
Suffix("tiger", "agi str", "warrior paladin rogue hunter shaman druid")
Suffix("monkey", "agi", "rogue hunter druid")
Suffix("strength", "str", "warrior paladin shaman druid")
Suffix("agility", "agi", "rogue hunter shaman druid")
Suffix("power", "ap", "warrior paladin rogue hunter shaman druid")
Suffix("knight", "str spell", "paladin shaman")
-- tank
Suffix("champion", "str", "warrior paladin druid")
Suffix("defender", "spell", "paladin")
Suffix("defense", "", "warrior paladin")
-- casters
Suffix("sorcerer", "int spell", "paladin shaman druid priest mage warlock", "cast")
Suffix("elder", "int spi spell", "paladin shaman druid priest mage", "cast")
Suffix("channeler", "spi spell", "shaman druid priest warlock", "cast")
Suffix("magic", "spell", "shaman druid priest mage warlock", "cast")
Suffix("arcane wrath", "spell", "druid mage", "cast")
Suffix("fiery wrath", "spell", "mage warlock", "cast")
Suffix("frozen wrath", "spell", "mage", "cast")
Suffix("nature's wrath", "spell", "shaman druid", "cast")
Suffix("shadow wrath", "spell", "priest warlock", "cast")
Suffix("holy wrath", "spell", "paladin priest", "cast")
-- healers
Suffix("healing", "spell", "paladin shaman druid priest", "heal")
Suffix("prophet", "int spi spell", "paladin shaman druid priest", "heal")
Suffix("physician", "int spell", "paladin shaman druid priest", "heal")
Suffix("hierophant", "spi spell", "paladin shaman druid priest", "heal")
-- situational: the classic two-stat suffixes
for name, stats in pairs({ owl = "int spi", eagle = "int", whale = "spi", gorilla = "int str", boar = "spi str",
	falcon = "agi int", wolf = "agi spi" }) do
	Suffix(name, stats, "")
	SUFFIXES[name].situational = true
end
-- outclassed or of no interest
for name, stats in pairs({ intellect = "int", spirit = "spi", stamina = "", concentration = "",
	eluding = "agi", regeneration = "" }) do
	Suffix(name, stats, "")
end
for _, school in ipairs({ "arcane", "fire", "frost", "nature", "shadow" }) do
	Suffix(school .. " protection", "", "")
	Suffix(school .. " resistance", "", "")
end

-- The suffix a name ends with, when it is one of the list.
local function SuffixEntry(name)
	local text = (name or ""):lower()
	for _, pattern in ipairs({ " of the (%a+)$", " of (%a+'?%a* wrath)$", " of (%a+ protection)$",
		" of (%a+ resistance)$", " of (%a+)$" }) do
		local found = text:match(pattern)
		if found and SUFFIXES[found] then return SUFFIXES[found] end
	end
end
local STAT_KEYS = { ITEM_MOD_STRENGTH_SHORT = "str", ITEM_MOD_AGILITY_SHORT = "agi", ITEM_MOD_INTELLECT_SHORT = "int",
	ITEM_MOD_SPIRIT_SHORT = "spi", ITEM_MOD_SPELL_POWER_SHORT = "spell", ITEM_MOD_SPELL_HEALING_DONE_SHORT = "spell",
	ITEM_MOD_ATTACK_POWER_SHORT = "ap", ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "spell",
	ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "ap", ITEM_MOD_FERAL_ATTACK_POWER_SHORT = "ap" }

local function Set(text)
	local out = {}
	for word in text:gmatch("%a+") do out[word] = true end
	return out
end

-- The main stats of an item (stamina left out): from its auction link, else from the suffix in its
-- name. nil when neither tells.
function G.Stats(link, name)
	local get = C_Item and C_Item.GetItemStats or rawget(_G, "GetItemStats")
	if link and type(get) == "function" then
		local ok, stats = pcall(get, link)
		if ok and type(stats) == "table" then
			local out, any = {}, false
			for key, stat in pairs(STAT_KEYS) do
				local v = stats[key]
				if v and not (issecretvalue and issecretvalue(v)) and v > 0 then out[stat], any = true, true end
			end
			if any then return out end
		end
	end
	local entry = SuffixEntry(name)
	if entry and entry.stats ~= "" then return Set(entry.stats) end
	return nil
end

---------------------------------------------------------------------------
-- Item quality (2 uncommon, 3 rare, 4 epic). A group can name the qualities it takes (qmin, qmax),
-- and prices are only ever compared within one quality.
---------------------------------------------------------------------------

local FIXED = 3 -- from rare on the item's own stats count, not what its name ends with

-- nil while the item is not loaded.
function G.Quality(id)
	local _, _, quality = GetItemInfo(id)
	return quality
end

-- The main stats of the item itself (its plain link), kept per item; nil when it has none.
local statsOf = {}
function G.ItemStats(id)
	local hit = statsOf[id]
	if hit ~= nil then return hit or nil end
	local _, link = GetItemInfo(id)
	if not link then return nil end
	hit = G.Stats(link) or false
	-- no stats of an item the client has forgotten says nothing about it
	local cached = C_Item and C_Item.IsItemDataCachedByID
	if hit or not cached or cached(id) then statsOf[id] = hit end
	return hit or nil
end

-- The real stats of a blue or epic item (of its auction link, else of the item); nil for others
-- and when the game names none.
local function FixedStats(id, link)
	if (G.Quality(id) or 0) < FIXED then return nil end
	return link and G.Stats(link) or G.ItemStats(id)
end

-- Stats as a suffix of the list would carry them, for the rules of G.Never.
local function AsEntry(stats)
	local list = {}
	for stat in pairs(stats) do list[#list + 1] = stat end
	tsort(list)
	return { stats = table.concat(list, " ") }
end

local function Fits(stats, profiles)
	for _, profile in ipairs(profiles) do
		local all = true
		for stat in pairs(stats) do
			if not profile[stat] then all = false break end
		end
		if all then return true end
	end
	return false
end

-- Can this class equip the item? level: the level the class is at least (a group's "from"), for
-- the mail and plate step at 40. Items that are no gear: yes.
function G.CanUse(class, id, level)
	local rule = CLASSES[class or ""]
	if not rule then return true end
	local equipLoc, classID, sub = G.facts.Instant(id)
	if classID == WEAPON then
		local users = WEAPON_USERS[sub]
		return not users or users:find(class:lower(), 1, true) ~= nil
	end
	if classID ~= ARMOR or equipLoc == "INVTYPE_CLOAK" or equipLoc == "INVTYPE_HOLDABLE" then return true end
	if sub == 6 then return rule.shield == true end
	if sub < 1 or sub > 4 then return true end
	local _, _, _, req = G.facts.Info(id)
	req = req or 0
	return sub <= (max(req, level or 0) >= 40 and rule.high or rule.low)
end

-- A physical suffix: strength, agility or attack power, nothing for casters.
local function Physical(entry)
	local stats = not entry.kind and entry.stats or ""
	return stats:find("str", 1, true) ~= nil or stats:find("agi", 1, true) ~= nil or stats:find("ap", 1, true) ~= nil
end

-- Never a find, whatever the group names or you sold before (Ben, Dec 26): a physical suffix on a
-- held-in-off-hand item, pure strength on an off-hand-only weapon, and for druids any physical
-- suffix on a weapon that is not two-handed (feral druids wield two-handers only).
local function Barred(entry, class, classID, equipLoc)
	if not (entry and Physical(entry)) then return false end
	if equipLoc == "INVTYPE_HOLDABLE" then return true end
	if classID ~= WEAPON then return false end
	if equipLoc == "INVTYPE_WEAPONOFFHAND" and entry.stats == "str" then return true end
	return class == "druid" and equipLoc ~= "INVTYPE_2HWEAPON"
end

function G.Never(id, name, class, link)
	local get = C_Item and C_Item.GetItemInfoInstant
	if not get then return false end
	local _, _, _, equipLoc, _, classID = get(id)
	local entry = SuffixEntry(name)
	-- a blue or epic by its own stats; any item without a suffix by its link's
	local stats = FixedStats(id, link) or not entry and link and G.Stats(link)
	if stats then entry = AsEntry(stats) end
	return Barred(entry, class and class:lower(), classID, equipLoc)
end

local HAND = { INVTYPE_WEAPON = 1, INVTYPE_WEAPONMAINHAND = 1, INVTYPE_WEAPONOFFHAND = 1, INVTYPE_2HWEAPON = 2,
	INVTYPE_RANGED = 3, INVTYPE_RANGEDRIGHT = 3, INVTYPE_THROWN = 3 }

-- Combinations nobody looks for although a class could wear them (Ben, Dec 28), by armour subclass (1 cloth,
-- 2 leather, 3 mail, 4 plate, 6 shield), "cloak", "weapon", "staff"; all = nowhere. From two sources: the lowest listing
-- against the vendor price of 2,500 item and suffix pairs of his realm (what nobody wants lies at 1.0 to 2.0:
-- of the Channeler 1.4 to 2.0 everywhere, of the Hierophant 1.0 to 2.0, of Defense 1.3 to 1.8, of the Elder on mail
-- 1.5; of Shadow Wrath on cloth at 45), and his 434 ended auctions (leather of the Champion 0 of 12 sold, of the Knight
-- 0 of 8, of the Bandit 9 of 25; of the Channeler 1 of 29). Spirit is weak unless intellect comes with it;
-- of Nature's Wrath is a niche (asked for, not sold).
G.fit = { PROOF = 2 } -- PROOF: one sale of a combination no class wants is chance; from this many on it counts
G.fit.NOT_ON = {
	channeler = { all = true }, hierophant = { all = true }, defense = { all = true }, ["nature's wrath"] = { all = true },
	knight = { [2] = true, staff = true }, champion = { [2] = true, staff = true }, defender = { [2] = true, staff = true },
	elder = { [2] = true, [3] = true, [4] = true, [6] = true }, prophet = { [6] = true }, physician = { [2] = true, [6] = true },
	["arcane wrath"] = { [2] = true, weapon = true },
}
function G.fit.Senseless(entry, classID, sub, equipLoc)
	local off = G.fit.NOT_ON[entry.name]
	if off and off.all then return true end
	if classID ~= WEAPON then
		return off ~= nil and off[equipLoc == "INVTYPE_CLOAK" and "cloak" or sub] == true
	end
	if off and (off.weapon or off.staff and sub == 10) then return true end
	-- strength without agility: not on daggers and ranged weapons
	local stats = entry.stats
	return (sub == 15 or HAND[equipLoc] == 3) and stats:find("str", 1, true) ~= nil and not stats:find("agi", 1, true)
end

-- Is the suffix competitive for a class that wears or wields this item (or the class named)? Armour only
-- of the type the class really wears at the item's level: a warrior could put on leather, but does not.
local function Competitive(entry, class, classID, sub, equipLoc, id)
	if G.fit.Senseless(entry, classID, sub, equipLoc) then return false end
	local function For(c)
		if not entry.who:find(c, 1, true) or Barred(entry, c, classID, equipLoc) then return false end
		if classID == WEAPON then
			local users = WEAPON_USERS[sub]
			return not users or users:find(c, 1, true) ~= nil
		end
		if equipLoc == "INVTYPE_HOLDABLE" then return entry.kind ~= nil end
		if equipLoc == "INVTYPE_CLOAK" or sub < 1 or sub > 6 then return true end
		local rule = CLASSES[c:upper()]
		if sub == 6 then return rule.shield == true end
		-- cloth is for casting: no strength or agility on it
		if sub == 1 then return entry.kind ~= nil end
		local _, _, _, req = G.facts.Info(id)
		if not req then return sub == rule.low or sub == rule.high end
		return sub == (req >= 40 and rule.high or rule.low)
	end
	if class then return For(class:lower()) end
	for _, c in ipairs(G.CLASSES) do
		if For(c:lower()) then return true end
	end
	return false
end

---------------------------------------------------------------------------
-- Demand: what you sold. Evidence is a sale of the same suffix on the same kind of item (armour of
-- one type, cloaks, weapons of one hand) within DEMAND_LEVELS levels, in the last DEMAND_DAYS days:
-- the auction mails, and sold auctions whose mail has not been read yet. Neither the price history
-- nor shared prices tell what sold (no sale data; gear is not shared), so they are not evidence.
---------------------------------------------------------------------------

local DEMAND_DAYS, DEMAND_LEVELS, DEMAND_KEEP = 14, 10, 60
G.DEMAND_DAYS = DEMAND_DAYS
local demand, demandAt = nil, 0


local function DemandKind(id)
	local get = C_Item and C_Item.GetItemInfoInstant
	if not get then return nil end
	local _, _, _, loc, _, classID, sub = get(id)
	if classID == WEAPON then return "w:" .. (HAND[loc] or 0) end
	if classID ~= ARMOR then return nil end
	if loc == "INVTYPE_CLOAK" then return "cloak" end
	return "a:" .. tostring(sub)
end

-- suffix -> { { id, kind, level (once known), n }, ... }
local function DemandIndex()
	if demand and (G.job or GetTime() - demandAt < DEMAND_KEEP) then return demand end
	local since = time() - DEMAND_DAYS * 86400
	local sold = ns.SoldSince and ns.SoldSince(since) or {} -- full name -> sales (Sales.lua)
	local bases = {} -- item name without the suffix -> { { suffix, n }, ... }
	for name, n in pairs(sold) do
		local entry = SuffixEntry(name)
		local base = entry and name:match("^(.*) of ")
		if base then
			bases[base] = bases[base] or {}
			table.insert(bases[base], { suffix = entry.name, n = n })
		end
	end
	local index = {}
	if next(bases) then
		for id, base in pairs(db and db.itemNames and db.itemNames.names or {}) do
			local kind = bases[base] and DemandKind(id)
			if kind then
				for _, s in ipairs(bases[base]) do
					index[s.suffix] = index[s.suffix] or {}
					-- one sale counts once, however many items share the name
					table.insert(index[s.suffix], { id = id, kind = kind, n = s.n, of = base .. "|" .. s.suffix })
				end
			end
		end
	end
	demand, demandAt = index, GetTime()
	return index
end

-- How many sales speak for a suffix ("eagle") on this kind of item at this level (0 or nil: any).
function G.Demand(suffix, kind, level)
	local n, counted = 0, {}
	for _, e in ipairs(DemandIndex()[suffix] or {}) do
		if e.kind == kind and not counted[e.of] then
			if not e.level then e.level = select(5, GetItemInfo(e.id)) end
			-- a sold item the client has not loaded: its level does not rule it out
			if not (e.level and level and level > 0) or abs(max(e.level, 1) - level) <= DEMAND_LEVELS then
				n, counted[e.of] = n + e.n, true
			end
		end
	end
	return n
end

-- Sales of a bag row's suffix on its kind of item (the Sell side's buy-below offer).
function G.SellDemand(row)
	local entry = row.variant and SuffixEntry(row.name)
	local kind = entry and DemandKind(row.id)
	return kind and G.Demand(entry.name, kind, select(5, GetItemInfo(row.id))) or 0
end

local function SoldOf(entry, id)
	if entry.who == "" and not entry.situational then return 0 end
	local kind = DemandKind(id)
	return kind and G.Demand(entry.name, kind, select(5, GetItemInfo(id))) or 0
end

-- Does the group's filter name the item's suffix ("of the Eagle", "eagle")?
local function NamesSuffix(group, name)
	local entry = SuffixEntry(name)
	if not entry then return false end
	local lower = name:lower()
	for _, text in ipairs(G.Texts(group.text)) do
		local rest = text:match("^(.*)" .. entry.name .. "$")
		if rest and lower:find(text, 1, true) and (rest == "" or rest == "the " or rest:find("of $") or rest:find("of the $")) then
			return true
		end
	end
	return false
end

-- Named suffixes pass without the check for useful combinations, but only those no class wants first (of the Eagle,
-- of Intellect): naming "of the Knight" for leather is no wish for leather of the Knight (Ben, Dec 28).
function G.fit.Wished(group, name)
	local entry = SuffixEntry(name)
	return entry ~= nil and entry.who == "" and NamesSuffix(group, name)
end

-- Why a suffix item passes the filter: a line for the tooltip, or nil.
function G.Why(c)
	local get = C_Item and C_Item.GetItemInfoInstant
	local entry = SuffixEntry(c.name)
	if not (get and entry) then return nil end
	local _, _, _, equipLoc, _, classID, sub = get(c.id)
	if classID ~= WEAPON and classID ~= ARMOR then return nil end
	local only = c.group and c.group.class
	local classes = {}
	for _, class in ipairs(only and { only } or G.CLASSES) do
		if Competitive(entry, class, classID, sub, equipLoc, c.id) then classes[#classes + 1] = G.ClassName(class) end
	end
	if classes[1] then return L["Competitive for %s"]:format(table.concat(classes, ", ")) end
	local n = SoldOf(entry, c.id)
	if n >= (entry.who == "" and 1 or G.fit.PROOF) then return L["Sells: %d sold in the last %d days"]:format(n, DEMAND_DAYS) end
	if c.group and NamesSuffix(c.group, c.name) then return L["Named in the group's filter"] end
end

-- Does the item suit a class that can use it (or the class named)? A suffix of the list: whether it
-- is competitive there or you sold it there; else the item's stats. Unknown stats and other items: yes.
function G.Useful(id, name, link, class)
	local get = C_Item and C_Item.GetItemInfoInstant
	if not get then return true end
	local _, _, _, equipLoc, _, classID, sub = get(id)
	if classID ~= WEAPON and classID ~= ARMOR then return true end
	local entry = SuffixEntry(name)
	if G.Never(id, name, class, link) then return false end
	local stats = FixedStats(id, link)
	if not stats then
		if entry then return Competitive(entry, class, classID, sub, equipLoc, id) or SoldOf(entry, id) >= (entry.who == "" and 1 or G.fit.PROOF) end
		stats = G.Stats(link, name)
	end
	if not (stats and next(stats)) then return true end
	local own = class and CLASS_STATS[class:lower()]
	if own and not Fits(stats, own) then return false end
	if classID == WEAPON then
		local users = WEAPON_USERS[sub]
		if not users then return true end
		local as = AsEntry(stats)
		for user in users:gmatch("%a+") do
			if Fits(stats, CLASS_STATS[user]) and not Barred(as, user, classID, equipLoc) then return true end
		end
		return false
	end
	if equipLoc == "INVTYPE_CLOAK" then return true end
	if equipLoc == "INVTYPE_HOLDABLE" then return Fits(stats, HOLDABLE_STATS) end
	local profiles = ARMOR_STATS[sub]
	return not profiles or Fits(stats, profiles)
end

-- "of the Bear|of the Monkey": any of them.
local textsOf = {}
function G.Texts(text)
	local out = textsOf[text or ""]
	if out then return out end
	out = {}
	textsOf[text or ""] = out
	for part in (text or ""):lower():gmatch("[^|]+") do
		part = part:match("^%s*(.-)%s*$")
		if part ~= "" then out[#out + 1] = part end
	end
	return out
end

local function HasText(texts, name)
	if not texts[1] then return true end
	-- the same answer for as long as the session: asked for every group, row and redraw
	local by = G.facts.has[texts]
	if not by then
		by = {}
		G.facts.has[texts] = by
	end
	local hit = by[name]
	if hit == nil then
		local lower = G.facts.lower[name]
		if not lower then
			lower = name:lower()
			G.facts.lower[name] = lower
		end
		hit = false
		for _, text in ipairs(texts) do
			if lower:find(text, 1, true) then hit = true break end
		end
		-- group searches see thousands of names: start again rather than grow without end
		G.facts.hasCount = G.facts.hasCount + 1
		if G.facts.hasCount > 20000 then
			G.facts.has, G.facts.lower, G.facts.hasCount = {}, {}, 0
		else
			by[name] = hit
		end
	end
	return hit
end

-- Does an item (ID, full name with suffix, its link where known) belong to a group? nil while its
-- data is not loaded.
function G.Matches(group, id, name, link)
	-- a material group prices no gear and no bag item
	if G.IsMat(group) then return false end
	if not (group and id and name) then return false end
	if not HasText(G.Texts(group.text), name) then return false end
	if not TypeFits(group.type, id, group.qmin) then return false end
	if group.qmin then
		local quality = G.Quality(id)
		if not quality then return nil end
		if quality < group.qmin or quality > (group.qmax or group.qmin) then return false end
	end
	if group.class and not G.CanUse(group.class, id, tonumber(group.min)) then return false end
	if G.Never(id, name, group.class, link) then return false end
	if group.useful ~= false and not G.fit.Wished(group, name) and not G.Useful(id, name, link, group.class) then return false end
	local lo, hi = tonumber(group.min) or 0, tonumber(group.max) or 0
	if lo > 0 or hi > 0 then
		local known, _, _, _, level = GetItemInfo(id)
		if not known then return nil end
		level = max(tonumber(level) or 0, 1) -- no requirement counts as level 1
		if level < max(lo, 1) or (hi > 0 and level > hi) then return false end
	end
	return true
end

---------------------------------------------------------------------------
-- The ratio
---------------------------------------------------------------------------

-- The low quarter (nearest rank: the value a quarter of them do not exceed).
function G.Quarter(list)
	if not list[1] then return nil end
	tsort(list)
	return list[max(1, ceil(#list * 0.25))]
end

-- A sample's quality: kept with it, for an older one asked of its item.
local function SampleQuality(pk, s) return s.q or G.Quality(tonumber(tostring(pk):match("^(%d+)"))) end

-- A group's ratio and the number of samples it rests on (nil with none). quality: only the samples
-- of that quality.
function G.Ratio(group, now, quality)
	local list, oldest = {}, (now or time()) - G.KEEP_DAYS * 86400
	for pk, s in pairs(group.samples or {}) do
		if (s.at or 0) >= oldest and (s.ratio or 0) > 0 and (not quality or SampleQuality(pk, s) == quality) then
			list[#list + 1] = s.ratio
		end
	end
	return G.Quarter(list), #list
end

-- The ratios of a group for one quality, by suffix (Ben, Dec 29): one group holds a dozen suffixes now, and
-- "of the Sorcerer" goes for many times what "of the Elder" does. out[suffix] = { ratio, samples }, out.all for the
-- whole group. On his 214 ended auctions of armour the suffix's own value told what sells (32 % at or below it, 12 %
-- far above), the group's did not.
G.SUFFIX_MIN = 5 -- samples of a suffix for a value of its own; with fewer the group's counts
function G.fit.Ratios(group, quality, now)
	local lists, oldest = { all = {} }, (now or time()) - G.KEEP_DAYS * 86400
	for pk, s in pairs(group.samples or {}) do
		if (s.at or 0) >= oldest and (s.ratio or 0) > 0 and (not quality or SampleQuality(pk, s) == quality) then
			lists.all[#lists.all + 1] = s.ratio
			if s.sx then
				lists[s.sx] = lists[s.sx] or {}
				table.insert(lists[s.sx], s.ratio)
			end
		end
	end
	local out = {}
	for key, list in pairs(lists) do
		if #list >= (key == "all" and G.MIN_SAMPLES or G.SUFFIX_MIN) then out[key] = { G.Quarter(list), #list } end
	end
	return out
end

-- The group that prices an item: the first that fits and has enough samples.
function G.For(id, name, link)
	for _, group in ipairs(db and db.groups or {}) do
		if G.Matches(group, id, name, link) then
			local by = G.fit.Ratios(group, G.Quality(id))
			local r = by[G.fit.Suffix(id, name) or ""] or by.all
			if r then return group, r[1], r[2] end
		end
	end
end

local function Level(key, id)
	local level = key and key.itemLevel or 0
	if level > 0 then return level end
	return select(4, GetItemInfo(id)) or 0
end

-- " of the Knight": what the name adds to the item's own.
local function SuffixOf(id, name)
	local base = GetItemInfo(id)
	if not (base and name) or name:sub(1, #base) ~= base then return nil end
	local suffix = name:sub(#base + 1)
	return suffix ~= "" and suffix or nil
end

local function SlotOf(loc) return loc == "INVTYPE_ROBE" and "INVTYPE_CHEST" or loc end

-- What can replace what: armour of the same type and slot, weapons of the same hand. nil: no gear.
local function KindOf(id)
	if not id then return nil end
	local kind = G.facts.kind[id]
	if kind ~= nil then return kind or nil end
	local loc, classID, sub = G.facts.Instant(id)
	if not classID then return nil end
	if classID == ARMOR then kind = "a:" .. tostring(sub) .. ":" .. tostring(SlotOf(loc))
	elseif classID == WEAPON and HAND[loc] then kind = "w:" .. HAND[loc] end
	G.facts.kind[id] = kind or false
	return kind
end

G.fit.Suffix = SuffixOf
local function OwnId(id, name, level) return id .. ":" .. (name or "") .. ":" .. (level or 0) end

-- What competes with each other: kind of item and suffix.
function G.fit.RivalKey(id, name) return (KindOf(id) or "-") .. "|" .. (G.fit.Suffix(id, name) or "") end

-- What is on sale of a group, each listing as a multiple of its item's vendor price, cheapest first:
-- { r, n (listings at that price), more (units the item list gives no price for), of, q (quality), lv (item level) }.
-- by: the same ones by what competes with each other (G.Rivals).
function G.Comparables(group, list)
	local out = {}
	for _, e in ipairs(list) do
		Step()
		local id = e.key.itemID
		local vendor = select(11, GetItemInfo(id)) or 0
		if vendor > 0 and e.low and e.low > 0 and (list.of == group or G.Matches(group, id, e.name, e.link)) then
			local of, q, lv, key = OwnId(id, e.name, e.key.itemLevel), G.Quality(id), Level(e.key, id), G.fit.RivalKey(id, e.name)
			if e.ladder then
				for _, a in ipairs(e.ladder) do out[#out + 1] = { r = a[1] / vendor, n = a[2], more = 0, of = of, q = q, lv = lv, key = key } end
			else
				-- the item list tells the lowest price only: the other units may cost anything
				out[#out + 1] = { r = e.low / vendor, n = 1, more = (e.qty or 1) - 1, of = of, q = q, lv = lv, key = key }
			end
		end
	end
	tsort(out, function(x, y) return x.r < y.r end)
	out.by = {}
	for _, x in ipairs(out) do
		local same = out.by[x.key] or {}
		out.by[x.key] = same
		same[#same + 1] = x
	end
	return out
end

-- The listings a buyer would take instead of this item: the same suffix on the same kind of item (armour type and
-- slot, weapon hand) within WIDE_LEVELS item levels, cheapest first. Ben, Dec 29: all of the group's counted before;
-- in groups of 300 items with a dozen suffixes about 80 were always cheaper, so no find was left.
function G.Rivals(comps, id, name, level)
	local out = {}
	for _, x in ipairs(comps and comps.by and comps.by[G.fit.RivalKey(id, name)] or {}) do
		if not (x.lv and level) or abs(x.lv - level) <= WIDE_LEVELS then out[#out + 1] = x end
	end
	return out
end

local function Scaled(vendor, r) return floor(vendor * r + 1e-6) end

-- A listing of another quality is no comparison.
local function Comparable(x, quality) return not (quality and x.q) or x.q == quality end

-- How many comparable listings are below a price; second: whether there may be more (see "more").
-- id: the item compared with.
function G.Under(comps, vendor, price, id)
	local n, more, quality = 0, false, id and G.Quality(id)
	for _, x in ipairs(comps or {}) do -- cheapest first
		if Scaled(vendor, x.r) >= price then break end
		if Comparable(x, quality) then
			n = n + x.n
			more = more or x.more > 0
		end
	end
	return n, more
end

-- The other listings below the group value: all of them less the find's own auction.
function G.Cheaper(comps, vendor, full, id)
	local n, more = G.Under(comps, vendor, full, id)
	return max(n - 1, 0), more
end

-- The same item once more (Ben, Dec 29: "with 3 below our price I would not buy 3"): of 17 items he bought twice
-- in the groups, 56g in second copies, 3 pieces had sold. You buy one and post one at a time; a buyer takes the
-- cheapest of identical ones, so yours brings no more than the next one left. own: the find; bought: its cheapest
-- auction. Returns that price and how many are left below limit; nil when none is known.
function G.fit.Twin(comps, vendor, own, limit)
	local bought, price, n = false, nil, 0
	for _, x in ipairs(comps or {}) do -- cheapest first
		if x.of == own then
			local units = x.n
			if not bought then bought, units = true, units - 1 end
			local at = Scaled(vendor, x.r)
			if units > 0 and at < limit then price, n = price or at, n + units end
		end
	end
	return price, n
end

-- The lowest a group price goes: vendor price and deposit after the cut.
function G.Floor(id, vendor)
	local deposit = ns.UnitDeposit and ns.UnitDeposit(id) or 0
	return ceil((vendor + deposit) / CUT)
end

-- The group price of one item: vendor price x ratio, lowered for what is on offer below it. With more
-- than 3 comparable listings below: the 4th cheapest of them. Then UNDER_STEP less for each of them,
-- UNDER_MOST at most (Ben, Dec 27), but never under the cheapest one (that sells first anyway) and
-- never below the floor. own: the find itself, its own auction does not count, you buy it.
-- Returns the price and the price without that rule.
G.UNDER_STEP, G.UNDER_MOST = 0.05, 6
function G.Price(id, vendor, ratio, comps, own)
	local full = floor(vendor * ratio)
	local n, quality = 0, G.Quality(id)
	local first, fourth, bought
	for _, x in ipairs(comps or {}) do -- cheapest first (G.Comparables)
		if Comparable(x, quality) then
			local price, units = Scaled(vendor, x.r), x.n
			if price >= full then break end
			if own and not bought and x.of == own then bought, units = true, units - 1 end
			if units > 0 then
				first, n = first or price, n + units
			end
			if n + (bought and 1 or 0) > BELOW_OK then fourth = fourth or price end
			if fourth and n >= G.UNDER_MOST then break end
		end
	end
	local price = fourth or full
	if n > 0 then price = min(price, max(floor(price * (1 - G.UNDER_STEP * min(n, G.UNDER_MOST)) + 1e-6), first)) end
	return max(price, min(G.Floor(id, vendor), full)), full
end

-- What a flip at the group price earns: after the cut, the deposit and the price paid.
function G.Profit(c, unit)
	if c.de then return c.price - unit end -- its value is after the cut and deposits
	if c.mat then return c.profit end -- all units of the find; nil without a price history
	return floor(c.price * CUT) - (c.deposit or 0) - unit
end

---------------------------------------------------------------------------
-- Substitutes: buyers take another item with the same stats instead. For suffix gear that is the
-- same suffix on the same armour type and slot, or on a weapon of the same hand category, within
-- 3 levels. Their listings cap what the item can be sold for.
---------------------------------------------------------------------------

local simIndex, simIndexAt, capCache, likeCache = nil, 0, {}, {}

function G.Forget()
	G.stale.jobs, G.stale.keys, G.stale.at, G.stale.building = {}, {}, 1, nil -- (a queued Pump finds nothing to do)
	simIndex, capCache, likeCache = nil, {}, {}
end

local function Fresh()
	local c = ns.API and ns.API.Here and ns.API.Here() -- the scan of the auction house you are at
	return c and time() - (c.time or 0) < SCAN_FRESH and c or nil
end

-- Does a low stored at that time still count as on offer? Not once a later group run read the item's
-- listings without it: that auction is gone, and a sold bargain must not cap today's prices.
local function OnOffer(id, at, now)
	local seen = G.scanSeen and G.scanSeen[id]
	return now - at < LOW_FRESH and not (seen and at < seen)
end

-- A stored price key taken apart, once per key (no garbage on a rebuild of the index); false: not
-- the key of an item.
function G.facts.Entry(pk)
	local e = G.facts.parsed[pk]
	if e == nil then
		local id, level, suffix = pk:match("^(%d+):(%d+):(%-?%d+):0$")
		e = id and { id = tonumber(id), level = tonumber(level), pk = pk, num = suffix ~= "0" and tonumber(suffix) or nil } or false
		G.facts.parsed[pk] = e
	end
	return e
end

-- A while after login the stored keys are taken apart in small slices, so the first list of the
-- Sell side does not do all of them in one frame.
G.WARM_DELAY, G.WARM_BATCH = 15, 100
function G.facts.Warm()
	if not (ns.FeatureOn("buy") or ns.FeatureOn("sell")) then return end
	if not (Clock() and C_Timer and type(C_Timer.After) == "function") then return end
	local keys, at = {}, 1
	for pk in pairs(db and db.lows or {}) do keys[#keys + 1] = pk end
	local function Go()
		local from = Clock()
		while keys[at] do
			for i = at, at + G.WARM_BATCH - 1 do
				local e = keys[i] and G.facts.Entry(keys[i])
				if e then KindOf(e.id) end
			end
			at = at + G.WARM_BATCH
			if Clock() - from >= BUDGET / 2 then break end
		end
		if keys[at] then C_Timer.After(0.02, Go) end
	end
	Go()
end

-- The Sell side's caches run out while its list stays open (similar items 30 s, the index 2 min),
-- and computing them again in one frame stalls the game. An entry that is only a little old is
-- therefore used once more and computed anew in slices of BUDGET ms over the next frames; the list
-- is redrawn once when a value changed. Anything older, or never computed, is computed at once.
G.stale = { jobs = {}, keys = {}, at = 1 }

function G.stale.Sliced()
	return Clock() ~= nil and C_Timer ~= nil and type(C_Timer.After) == "function"
end

-- fn returns true when what the list shows changed.
function G.stale.Later(key, fn)
	local q = G.stale
	if not q.Sliced() then return false end
	if not q.jobs[key] then
		q.jobs[key] = fn
		q.keys[#q.keys + 1] = key
	end
	if not q.running then
		q.running = true
		C_Timer.After(0, q.Pump)
	end
	return true
end

function G.stale.Pump()
	local q = G.stale
	if not ns.ahOpen then -- closed: nothing is shown any more, the rest is computed when asked for
		q.jobs, q.keys, q.at, q.running, q.changed, q.building = {}, {}, 1, false, false, nil
		return
	end
	-- an old index is built anew first, so the answers are computed from the new one
	if not G.job then q.Index() end
	if q.building then return C_Timer.After(0, q.Pump) end
	local from = Clock()
	while q.keys[q.at] and not G.job do
		local key = q.keys[q.at]
		local fn = q.jobs[key]
		q.keys[q.at], q.jobs[key], q.at = false, nil, q.at + 1
		local ok, changed = pcall(fn)
		if not ok then
			if geterrorhandler then geterrorhandler()(changed) end
		elseif changed then
			q.changed = true
		end
		if Clock() - from >= BUDGET then break end
	end
	if q.keys[q.at] then return C_Timer.After(G.job and 0.2 or 0, q.Pump) end
	q.keys, q.at, q.running = {}, 1, false
	if q.changed then
		q.changed = false
		if db and db.tab == "sell" and ns.RefreshWindow then ns.RefreshWindow() end
	end
end

-- The stored lows by suffix ID (the item key's suffix is the suffix's name), and the lows of this
-- session and a young full scan by the suffix's text, each by the kind of item. Built in slices,
-- rebuilt every 2 min (tens of thousands of stored lows; not while a group run is being priced).
local function Index()
	if simIndex then
		local age = GetTime() - simIndexAt
		if G.job or age < 120 then return simIndex end
		if age < 900 and G.stale.Sliced() then
			if not G.stale.building then
				G.stale.building = coroutine.create(G.stale.Build)
				C_Timer.After(0, G.stale.BuildStep)
			end
			return simIndex
		end
	end
	return G.stale.Build()
end

G.stale.Index = Index

function G.stale.BuildStep()
	local co = G.stale.building
	if not co then return end
	local outer = sliceAt
	sliceAt = Clock()
	local ok, err = coroutine.resume(co)
	sliceAt = outer
	if not ok then
		G.stale.building = nil
		if geterrorhandler then geterrorhandler()(err) end
	elseif coroutine.status(co) == "dead" then
		G.stale.building = nil
	else
		C_Timer.After(0, G.stale.BuildStep)
	end
end

function G.stale.Build()
	local index = { num = {}, text = {}, all = {} }
	local function Put(t, key, e)
		local list = t[key] or {}
		t[key] = list
		list[#list + 1] = e
	end
	local function Under(t, key)
		t[key] = t[key] or {}
		return t[key]
	end
	-- the keys first: the saved tables may change while the work pauses
	local keys, lows, n, now = {}, {}, 0, time()
	for pk, low in pairs(db and db.lows or {}) do
		n = n + 1
		keys[n], lows[n] = pk, low
	end
	for i = 1, n do
		Step()
		local pk, low = keys[i], lows[i]
		local e = G.facts.Entry(pk)
		local kind = e and KindOf(e.id)
		if kind then
			e.low, e.old = OnOffer(e.id, low[2] or 0, now) and low[1] or nil, low[1]
			if e.num then Put(Under(index.num, e.num), kind, e) end
			Put(index.all, kind, e)
		end
	end
	local function Named(id, level, name, low)
		local kind = KindOf(id)
		if not (kind and name) then return end
		local suffix = name:match(".*( of .+)$")
		local e = { id = id, level = level, low = low }
		if suffix then Put(Under(index.text, suffix), kind, e) end
		Put(index.all, kind, e)
	end
	local session = {}
	for _, e in pairs(G.session) do session[#session + 1] = e end
	for _, e in ipairs(session) do
		Step()
		Named(e.id, e.level, e.name, e.low)
	end
	-- (GroupScan.lua keeps every variant of the scan by its name; the scan's own entries only the
	-- cheapest of an item and level)
	local named = G.Scan and G.Scan.Here()
	if named and time() - named.time < SCAN_FRESH then
		for id, item in pairs(named.gear) do
			for _, e in pairs(item) do
				Step()
				Named(id, e.level, e.name, e.low)
			end
		end
	else
		local scan = Fresh()
		local entries = {}
		for _, e in pairs(scan and scan.entries or {}) do entries[#entries + 1] = e end
		for _, e in ipairs(entries) do
			Step()
			Named(e.itemID, e.itemLevel, e.link and e.link:match("|h%[(.-)%]|h"), e.minBuyout)
		end
	end
	simIndex, simIndexAt = index, GetTime()
	return index
end

-- The entries of an index list within reach of a level (and those without one), in the list's order:
-- most of a list is out of reach, and the rows of the Sell side ask for the same levels again and again.
function G.facts.Near(list, level, reach)
	if not list then return G.facts.NONE end
	local views = list.views
	if not views then
		views = {}
		list.views = views
	end
	local key = level * 1000 + reach
	local view = views[key]
	if not view then
		view = {}
		for i = 1, #list do
			local e = list[i]
			local at = e.level or 0
			if at <= 0 or abs(at - level) <= reach then view[#view + 1] = e end
		end
		views[key] = view
	end
	return view
end

local function Replaces(id, other)
	local loc, classID, sub = G.facts.Instant(id)
	local loc2, classID2, sub2 = G.facts.Instant(other)
	if not (classID and classID2) or classID ~= classID2 then return false end
	if classID == ARMOR then return sub == sub2 and SlotOf(loc) == SlotOf(loc2) end
	if classID ~= WEAPON then return false end
	local hand = HAND[loc]
	if not hand or hand ~= HAND[loc2] then return false end
	-- one hand: a main-hand-only and an off-hand-only weapon do not replace each other
	if hand == 1 then return loc == loc2 or loc == "INVTYPE_WEAPON" or loc2 == "INVTYPE_WEAPON" end
	return true
end

-- The classes that would buy the item: the group's class, else those that can equip it and want its
-- suffix's stats. A substitute has to be something each of them can use (a druid's staff is not
-- replaced by an axe).
local function Wearers(what)
	if what.class then return { what.class } end
	local stats = FixedStats(what.id) or what.suffix and G.Stats(nil, "item" .. what.suffix)
	local all, keen = {}, {}
	for _, class in ipairs(G.CLASSES) do
		if G.CanUse(class, what.id, what.level) then
			all[#all + 1] = class
			if stats and Fits(stats, CLASS_STATS[class:lower()]) then keen[#keen + 1] = class end
		end
	end
	return keen[1] and keen or all
end

-- The main stats of a suffix as one text ("int,spi"); nil when the name does not tell.
local function Family(suffix)
	if not suffix then return nil end
	local out = G.facts.families[suffix]
	if out ~= nil then return out or nil end
	local stats, list = G.Stats(nil, "item" .. suffix), {}
	for stat in pairs(stats or {}) do list[#list + 1] = stat end
	tsort(list)
	out = list[1] and table.concat(list, ",") or false
	G.facts.families[suffix] = out
	return out or nil
end

local asked = {} -- item data requested once per session

-- References the game has not loaded (thousands of them): asked a few at a time, and only while no
-- listed Sell row waits for its own name, so those come first.
local REF_BATCH, REF_DELAY = 20, 0.2
local refq = { list = {}, at = 1 }

local function PumpRefs()
	refq.running = nil
	if not (ns.SellNamesWaiting and ns.SellNamesWaiting()) then
		for _ = 1, REF_BATCH do
			local id = refq.list[refq.at]
			if not id then break end
			refq.at = refq.at + 1
			C_Item.RequestLoadItemDataByID(id)
		end
	end
	if not refq.list[refq.at] then
		refq.list, refq.at = {}, 1
		return
	end
	refq.running = true
	C_Timer.After(REF_DELAY, PumpRefs)
end

local function WantRef(id)
	if asked[id] or not C_Item.RequestLoadItemDataByID then return end
	asked[id] = true
	if not (C_Timer and C_Timer.After) then return C_Item.RequestLoadItemDataByID(id) end
	refq.list[#refq.list + 1] = id
	if not refq.running then
		refq.running = true
		C_Timer.After(0, PumpRefs)
	end
end

-- what: { id, level, num (suffix ID), suffix (" of the Bear"), class (only what it can equip) }. Returns a list of
-- { id, level, name, vendor, value (to price from), listed (on offer now, may be nil) }.
-- step (how wide): 1 (default) the same suffix within 3 levels, 2 within 5, 3 any suffix with the
-- same main stats, 4 any item of the kind, with or without suffix. Always the same armour type and
-- slot (weapons: hand) and the same quality.
function G.Substitutes(what, step)
	step = step or 1
	local out, taken = {}, {}
	if step < 4 and not (what.suffix or (what.num or 0) ~= 0) then return out end
	local family = step == 3 and Family(what.suffix)
	if step == 3 and not family then return out end
	local reach = step == 1 and SIMILAR_LEVELS or WIDE_LEVELS
	local index, wearers = Index(), Wearers(what)
	local kind, mine = KindOf(what.id), G.Quality(what.id)
	if not kind then return out end
	-- an index list holds one kind of item already; only one-hand weapons differ within theirs
	local oneHand = kind == "w:1"
	local by = table.concat(wearers, " ")
	local usable = G.facts.usable[by]
	if not usable then
		usable = {}
		G.facts.usable[by] = usable
	end
	local function Add(e)
		Step()
		if oneHand and not Replaces(what.id, e.id) then return end
		-- before CanUse and GetItemInfo: both make the game load an item it does not have
		local cached = C_Item.IsItemDataCachedByID
		if cached and not ns.itemKept[e.id] and not cached(e.id) then return WantRef(e.id) end
		local name, quality, ilvl, _, vendor = G.facts.Info(e.id)
		local ok = usable[e.id]
		if ok == nil then
			ok = true
			for _, class in ipairs(wearers) do
				if not G.CanUse(class, e.id) then ok = false break end
			end
			if name then usable[e.id] = ok end
		end
		if not ok then return end
		if not name then
			if C_Item.RequestLoadItemDataByID and not asked[e.id] then
				asked[e.id] = true
				C_Item.RequestLoadItemDataByID(e.id)
			end
			return
		end
		if mine and quality ~= mine then return end -- a blue is never priced from greens, nor the other way
		local level = (e.level or 0) > 0 and e.level or ilvl or 0
		if abs(level - what.level) > reach or (vendor or 0) <= 0 then return end
		if e.id == what.id and level == what.level then return end
		local value = e.pk and ns.Robust.Value(e.pk) or e.low or e.old
		if not value or value <= 0 then return end
		local uid = e.id * 1000 + level
		local at = taken[uid]
		if at then
			if e.low and (not at.listed or e.low < at.listed) then at.listed = e.low end
			return
		end
		at = { id = e.id, level = level, name = name .. (step < 3 and what.suffix or e.suffix or ""), vendor = vendor,
			value = value, listed = e.low }
		taken[uid] = at
		out[#out + 1] = at
	end
	if step == 3 then
		local suffixes = {}
		for suffix in pairs(index.text) do suffixes[#suffixes + 1] = suffix end
		tsort(suffixes)
		for _, suffix in ipairs(suffixes) do
			if Family(suffix) == family then
				for _, e in ipairs(G.facts.Near(index.text[suffix][kind], what.level, reach)) do
					e.suffix = suffix
					Add(e)
				end
			end
		end
	elseif step == 4 then
		for _, e in ipairs(G.facts.Near(index.all[kind], what.level, reach)) do Add(e) end
	else
		local text = what.suffix and index.text[what.suffix]
		for _, e in ipairs(G.facts.Near(text and text[kind], what.level, reach)) do Add(e) end
		local num = (what.num or 0) ~= 0 and index.num[what.num]
		for _, e in ipairs(G.facts.Near(num and num[kind], what.level, reach)) do Add(e) end
	end
	return out
end

-- The cheapest believable substitute on offer, scaled to this item by the vendor prices: the price
-- it caps this item at, and the substitute. Below half the median of the offers: left out.
-- paying (the Sell side): a substitute that itself sits at its vendor level or under its own
-- break-even is no reference, its seller would do better at a merchant.
function G.Cap(what, paying, soft)
	local vendor = select(11, GetItemInfo(what.id)) or 0
	if vendor <= 0 then return nil end
	local uid = what.id .. ":" .. what.level .. ":" .. (what.num or 0) .. ":" .. (what.suffix or "") .. ":" .. (what.class or "")
		.. (paying and ":pay" or "")
	local cached = capCache[uid]
	if cached then
		local age = GetTime() - cached.at
		if G.job or age < 30 then return cached.price, cached.ref, cached.count end
		-- the Sell side (paying, soft): the value of a moment ago while it is computed anew
		if (paying or soft) and age < 600 and G.stale.Later("cap:" .. uid, function()
			capCache[uid] = nil
			local price, ref = G.Cap(what, paying)
			return price ~= cached.price or (ref and ref.name) ~= (cached.ref and cached.ref.name)
		end) then
			return cached.price, cached.ref, cached.count
		end
	end
	local offers, ratios = {}, {}
	for _, s in ipairs(G.Substitutes(what)) do
		local pays = s.listed
		if pays and paying then
			local deposit = ns.UnitDeposit and ns.UnitDeposit(s.id, ns.SellDuration and ns.SellDuration(s.id)) or 0
			pays = s.listed > ns.Robust.VendorLimit(s.vendor, math.ceil((s.vendor + deposit) / (ns.AH_CUT or 0.95)))
		end
		if pays then
			offers[#offers + 1] = s
			ratios[#ratios + 1] = s.listed / s.vendor
		end
	end
	tsort(ratios)
	local least = #ratios >= 3 and ratios[ceil(#ratios / 2)] * 0.5 or 0
	local ratio, ref
	for _, s in ipairs(offers) do
		local r = s.listed / s.vendor
		if r >= least and (not ratio or r < ratio) then ratio, ref = r, s end
	end
	local price = ratio and floor(vendor * ratio) or nil
	capCache[uid] = { at = GetTime(), price = price, ref = ref, count = #offers }
	return price, ref, #offers
end

-- A bag row's description for the substitutes; nil without a suffix.
function G.Describes(row)
	if not (row and row.variant and row.id) then return nil end
	local suffix = SuffixOf(row.id, row.name)
	if not suffix then return nil end
	return { id = row.id, suffix = suffix, num = row.itemKey and row.itemKey.itemSuffix or 0,
		level = Level(row.itemKey, row.id), class = G.ClassFor(row.id, row.name, row.link) }
end

function G.SubstituteText(ref)
	return L["Similar: %s, lvl %d, %s"]:format(ref.name, ref.level, ns.Money(ref.listed or ref.value))
end

local function IsGear(id)
	local get = C_Item and C_Item.GetItemInfoInstant
	local classID = get and select(6, get(id))
	return (classID == WEAPON or classID == ARMOR) and classID or nil
end
G.IsGear = IsGear

-- For gear without a listing of its own: the low quarter of value / vendor price of similar items.
-- The search widens step by step (G.Substitutes) until there are 3 references. Returns ratio, the
-- references (cheapest first) and the step.
function G.Similar(row)
	if not (row and row.id and IsGear(row.id)) then return nil end
	local what = G.Describes(row)
	if not what then
		-- a variant whose suffix the name does not tell is not priced like the plain item
		if row.variant then return nil end
		what = { id = row.id, level = Level(row.itemKey, row.id), class = G.ClassFor(row.id, row.name, row.link) }
	end
	local uid = what.id .. ":" .. what.level .. ":" .. (what.num or 0) .. ":" .. (what.suffix or "") .. ":" .. (what.class or "")
	local hit = likeCache[uid]
	if hit and GetTime() - hit.at < 30 then return hit.ratio, hit.refs, hit.step end
	local function Compute()
		local new = { at = GetTime() }
		for step = 1, 4 do
			local refs = G.Substitutes(what, step)
			if #refs >= SIMILAR_MIN then
				local ratios = {}
				for i, r in ipairs(refs) do ratios[i] = r.value / r.vendor end
				tsort(refs, function(x, y) return x.value < y.value end)
				new.ratio, new.refs, new.step = G.Quarter(ratios), refs, step
				break
			end
		end
		likeCache[uid] = new
		return new
	end
	-- only the Sell side asks: the references of a moment ago while they are computed anew
	if not (hit and GetTime() - hit.at < 600 and G.stale.Later("like:" .. uid, function()
		local new = Compute()
		return new.ratio ~= hit.ratio or new.step ~= hit.step or (new.refs and #new.refs) ~= (hit.refs and #hit.refs)
	end)) then
		hit = Compute()
	end
	return hit.ratio, hit.refs, hit.step
end

-- The usual value / vendor price of an item class (weapons, armour): from your own sales, else from
-- the samples of your groups. nil without either.
local typical = {}
function G.TypicalRatio(classID, quality)
	local key = classID .. ":" .. (quality or "")
	local hit = typical[key]
	if hit and GetTime() - hit.at < 30 then return hit.ratio end
	local list = {}
	local function Add(id, ratio)
		if id and IsGear(id) == classID and (not quality or G.Quality(id) == quality) then list[#list + 1] = ratio end
	end
	for id in pairs(db and db.sales or {}) do
		local price = type(id) == "number" and ns.SoldPrice and ns.SoldPrice(id)
		local vendor = price and select(11, GetItemInfo(id)) or 0
		if vendor > 0 then Add(id, price / vendor) end
	end
	if not list[1] then
		for _, group in ipairs(db and db.groups or {}) do
			for pk, sample in pairs(group.samples or {}) do Add(tonumber(pk:match("^(%d+)")), sample.ratio) end
		end
	end
	tsort(list)
	local ratio = list[ceil(#list / 2)]
	typical[key] = { at = GetTime(), ratio = ratio }
	return ratio
end

-- Market Flips (Prices.lua ns.FlipStats): a suffix item's market value is no higher than its
-- cheapest substitute on offer.
function ns.CapStats(pk, stats, soft)
	if not (stats and stats.ready and stats.marketValue) or type(pk) ~= "string" then return stats end
	local id, level, num = pk:match("^(%d+):(%d+):(%-?%d+):0$")
	if not id or num == "0" then return stats end
	id = tonumber(id)
	if not GetItemInfo(id) then return stats end
	local cap, ref = G.Cap({ id = id, num = tonumber(num), level = Level({ itemLevel = tonumber(level) }, id) },
		nil, soft)
	if not cap or cap >= stats.marketValue then return stats end
	local out = {}
	for k, v in pairs(stats) do out[k] = v end
	out.marketValue, out.substitute = cap, ref
	return out
end

-- The class of the first group for a class that the item belongs to.
function G.ClassFor(id, name, link)
	for _, group in ipairs(db and db.groups or {}) do
		if group.class and G.Matches(group, id, name, link) then return group.class end
	end
end

-- Takes what is on sale into the group's samples. list: { { key, name, low }, ... }. Returns how many.
function G.Sample(group, list, now)
	now = now or time()
	group.samples = group.samples or {}
	for pk, s in pairs(group.samples) do
		if (s.at or 0) < now - G.KEEP_DAYS * 86400 then group.samples[pk] = nil end
	end
	local n = 0
	for _, e in ipairs(list) do
		Step()
		local id = e.key.itemID
		local vendor = select(11, GetItemInfo(id)) or 0
		if vendor > 0 and (list.of == group or G.Matches(group, id, e.name, e.link)) then
			local pk = ns.DealKey(e.key)
			-- variants read from one item's auctions share its key: their own low, kept by name
			local value = not e.drilled and select(4, ns.RobustPrice(id, { pk = pk, low = false })) or e.low
			if e.drilled then pk = pk .. ":" .. e.name end
			if value and value > 0 then
				group.samples[pk] = { ratio = value / vendor, at = now, q = G.Quality(id), sx = SuffixOf(id, e.name) or "" }
				n = n + 1
			end
		end
	end
	return n
end

---------------------------------------------------------------------------
-- "Search group": a browse search through the Buy side's queue (Search.lua ns.BuyAsk)
--
-- The auction house is asked for the group's type and levels without a name: it does not find a
-- suffix ("of the Monkey") as a search text. The name is matched here. Where the item list does not
-- tell variants apart, each fitting piece of gear is searched and its auctions' own names decide.
---------------------------------------------------------------------------

local function Status(msg)
	ns.ShopStatus(msg)
	if ns.RefreshWindow then Outside(ns.RefreshWindow) end
end

local function After(s, fn)
	if C_Timer and C_Timer.After then C_Timer.After(s, fn) end
end

function G.Query(group, classes)
	-- every quality, as the Buy search sends them: without any the answer can be empty
	local filters, F = {}, Enum and Enum.AuctionHouseFilter or {}
	for _, q in ipairs({ "PoorQuality", "CommonQuality", "UncommonQuality", "RareQuality", "EpicQuality",
		"LegendaryQuality", "ArtifactQuality" }) do
		if F[q] ~= nil then filters[#filters + 1] = F[q] end
	end
	local lo = tonumber(group.min) or 0
	return {
		searchString = "",
		minLevel = lo > 1 and lo or 0, -- "from 1" keeps items without a level requirement
		maxLevel = tonumber(group.max) or 0,
		filters = filters,
		itemClassFilters = classes or G.Filters(group.type, group.qmin),
		sorts = ns.SORTS,
	}
end

local HIGH = 1e9 -- an open upper level

local function Overlap(x, y) return x.lo <= (y.hi > 0 and y.hi or HIGH) and y.lo <= (x.hi > 0 and x.hi or HIGH) end

-- Is every class of want among those of have? An empty list means every class.
local function Covers(have, want)
	if not have[1] then return true end
	if not want[1] then return false end
	for _, w in ipairs(want) do
		local found = false
		for _, h in ipairs(have) do
			if h.classID == w.classID and (not h.subClassID or h.subClassID == w.subClassID) then found = true end
		end
		if not found then return false end
	end
	return true
end

local function Share(x, y)
	if not x[1] or not y[1] then return true end
	for _, a in ipairs(x) do
		for _, b in ipairs(y) do
			if a.classID == b.classID and (not a.subClassID or not b.subClassID or a.subClassID == b.subClassID) then return true end
		end
	end
	return false
end

-- Each class and subclass once; a whole class takes its subclasses in. Empty: every class.
local function Union(x, y)
	local out = {}
	if not x[1] or not y[1] then return out end
	local all = {}
	for _, f in ipairs(x) do all[#all + 1] = f end
	for _, f in ipairs(y) do all[#all + 1] = f end
	local whole, taken = {}, {}
	for _, f in ipairs(all) do if not f.subClassID then whole[f.classID] = true end end
	for _, f in ipairs(all) do
		local k = f.classID .. ":" .. tostring(f.subClassID)
		if not taken[k] and not (f.subClassID and whole[f.classID]) then
			taken[k] = true
			out[#out + 1] = f
		end
	end
	return out
end

-- The queries of a run: groups of one class (weapons, armour) and level range share one, and so do groups whose ranges
-- overlap and ask for a common class (the levels of both; each group then takes its own).
function G.Queries(groups)
	local list = {}
	for _, group in ipairs(groups) do
		local lo = tonumber(group.min) or 0
		if not G.IsMat(group) then
			-- weapons and armour never in one query (Ben, Dec 29): asked together with single kinds of armour, the
			-- auction house left every weapon out (19,370 rows, none a weapon)
			local by, order = {}, {}
			for _, f in ipairs(G.Filters(group.type, group.qmin)) do
				if not by[f.classID] then
					by[f.classID] = {}
					order[#order + 1] = by[f.classID]
				end
				table.insert(by[f.classID], f)
			end
			if not order[1] then order[1] = {} end -- every class
			for _, classes in ipairs(order) do
				list[#list + 1] = { lo = lo > 1 and lo or 0, hi = tonumber(group.max) or 0, classes = classes }
			end
		elseif group.trade then
			-- a material group's category is asked for like a type; its item list needs no browse search
			list[#list + 1] = { lo = 0, hi = 0, classes = { { classID = group.trade.classID, subClassID = group.trade.subClassID } } }
		end
	end
	local merged = true
	while merged do
		merged = false
		for i = 1, #list do
			for j = #list, i + 1, -1 do
				local x, y = list[i], list[j]
				local a, b = x.classes[1], y.classes[1]
				if (not a or not b or a.classID == b.classID) and ((x.lo == y.lo and x.hi == y.hi) or (Overlap(x, y) and Share(x.classes, y.classes))) then
					x.lo = min(x.lo, y.lo)
					x.hi = (x.hi == 0 or y.hi == 0) and 0 or max(x.hi, y.hi)
					x.classes = Union(x.classes, y.classes)
					tremove(list, j)
					merged = true
				end
			end
		end
	end
	local out = {}
	for i, q in ipairs(list) do out[i] = G.Query({ min = q.lo, max = q.hi }, q.classes) end
	return out
end

-- The rows of an earlier, still young query that asked for at least this one.
function G.Cached(q, keep)
	for i = #G.cache, 1, -1 do
		local c = G.cache[i]
		if GetTime() - c.at >= CACHE_KEEP then
			tremove(G.cache, i)
		elseif GetTime() - c.at < (keep or CACHE_KEEP) and c.lo <= q.minLevel and (c.hi == 0 or (q.maxLevel > 0 and c.hi >= q.maxLevel))
			and Covers(c.classes, q.itemClassFilters) then
			return c.rows
		end
	end
end

local function KeyID(key)
	return key.itemID .. ":" .. (key.itemLevel or 0) .. ":" .. (key.itemSuffix or 0) .. ":" .. (key.battlePetSpeciesID or 0)
end

-- A purchase makes the kept results of that item old.
local function Forget(key)
	if not key then return end
	local id = KeyID(key)
	G.items[id] = nil
	for _, c in ipairs(G.cache) do
		for i = #c.rows, 1, -1 do
			local b = c.rows[i]
			if KeyID(b.itemKey) == id then
				local left = (b.totalQuantity or 1) - 1
				if left < 1 then
					tremove(c.rows, i)
				else
					c.rows[i] = { itemKey = b.itemKey, minPrice = b.minPrice, totalQuantity = left }
				end
			end
		end
	end
end

local function Stop(run, msg)
	if G.run ~= run then return end
	G.run = nil
	ns.BuyAnswered()
	Status(msg)
end

-- Sends the run's query (run.q) through the Buy side's queue: it goes out when the throttle system is
-- ready (ns.Send). Unanswered, it is sent once more; then an item is skipped, a browse query ends
-- the run.
local function Post(run)
	local q = run.q
	run.sent = false
	run.at = (run.at or 0) + 1
	local at = run.at
	local function Send()
		run.sent = true
		q.sends = q.sends + 1
		local n = q.sends
		q.fn()
		local function Over() return G.run ~= run or run.q ~= q or run.at ~= at or q.sends ~= n end
		-- an answer without an event (nothing on sale) is taken after a second, not after the whole wait
		if q.held then
			local function Poll()
				if Over() or q.held(run) then return end
				After(1, Poll)
			end
			After(1, Poll)
		end
		-- the wait for the answer counts from when the query goes out
		After(q.wait, function()
			if Over() then return end
			-- the client can hold an answer that came without an event
			if q.held and q.held(run) then return end
			ns.BuyAnswered()
			if not q.retried then
				q.retried = true
				return Post(run)
			end
			if not q.skip then return Stop(run, L["No answer from the auction house. Search again."]) end
			run.at = run.at + 1
			run.skipped = (run.skipped or 0) + 1
			G.Progress.Answered(run)
			q.skip(run)
		end)
	end
	if not Outside(ns.BuyAsk, Send) then
		G.run = nil
		return Status(L["The auction house must be open."])
	end
	-- another search took the queue's one place before ours went out: say so instead of waiting on
	local function Watch()
		if G.run ~= run or run.at ~= at or run.sent then return end
		if ns.BuyWaiting and not ns.BuyWaiting(Send) then
			if ns.BuyIdle() and (q.lost or 0) < 3 then
				q.lost = (q.lost or 0) + 1
				return Post(run)
			end
			return Stop(run, L["Search stopped by another search."])
		end
		After(2, Watch)
	end
	After(2, Watch)
end

-- skip (an item search): goes on with the next item. held: takes an answer the client already has.
local function Ask(run, fn, skip, held)
	run.q = { fn = fn, skip = skip, held = held, wait = skip and G.ITEM_WAIT or ANSWER_WAIT, sends = 0, drops = 0 }
	return Post(run)
end

-- The throttle dropped a message, maybe ours: ask again (a second answer is not read twice).
local function Dropped(run)
	local q = run.q
	if not q or q.drops >= 3 then return end
	q.drops = q.drops + 1
	ns.BuyAnswered()
	Post(run)
end

---------------------------------------------------------------------------
-- Progress: one line for gear and materials, "Groups 42 % · 3/14 · about 20 s left"
--
-- The work is counted in queries. Each answer moves the share by an equal part of what is left, so
-- it never goes back when the total turns out larger; the total comes from the pages and items of
-- the last run (db.groupEst) until this one knows them.
---------------------------------------------------------------------------

local P = {}
G.Progress = P

do -- (a block: the file is at Lua's limit of locals)
local DEFAULT_PAGES, DEFAULT_ITEMS = 4, 20 -- guesses before a first run told

local function Estimates()
	if not db then return { pages = {}, items = {} } end
	db.groupEst = db.groupEst or {}
	db.groupEst.pages, db.groupEst.items = db.groupEst.pages or {}, db.groupEst.items or {}
	return db.groupEst
end

local function QueryID(q)
	local parts = { q.minLevel or 0, q.maxLevel or 0 }
	for _, f in ipairs(q.itemClassFilters or {}) do parts[#parts + 1] = f.classID .. "." .. tostring(f.subClassID) end
	return table.concat(parts, ":")
end

local function GroupsID(groups)
	local names = {}
	for i, g in ipairs(groups) do names[i] = g.name or "" end
	tsort(names)
	return table.concat(names, "\n")
end

local RECENT = 8 -- the time left goes by this many answers
local HOLD = 4 -- seconds another message stays before the progress is written again

function P.Start(run)
	run.prog = { share = 0, done = 0, at = GetTime(), pages = 0, finished = 0, items = 0, browse = true,
		times = { GetTime() }, began = GetTime(), stage = "lists", stageAt = GetTime(), spent = {}, longest = 0 }
end

-- Where a run's time goes, for the log (Menu > Purchase log): "lists", "reading", "items",
-- "materials", "pricing".
function P.Stage(run, stage)
	local prog, now = run.prog, GetTime()
	if not prog or prog.stage == stage then return end
	prog.spent[prog.stage] = (prog.spent[prog.stage] or 0) + now - prog.stageAt
	prog.stage, prog.stageAt = stage, now
end

function P.Log(run)
	local prog = run.prog
	if not prog then return end
	P.Stage(run, "end")
	local parts = {}
	for _, stage in ipairs({ "lists", "reading", "items", "materials", "pricing" }) do
		parts[#parts + 1] = ("%s %.0f"):format(stage, prog.spent[stage] or 0)
	end
	ns.Log("groups: %d queries in %.0f s (%s), %d skipped, longest wait %.1f s (%s), %d rows read %dx, %d without a name", prog.done, GetTime() - prog.began,
		table.concat(parts, ", "), run.skipped or 0, prog.longest, prog.longestAt or "-",
		#(run.rows or {}), prog.reads or 0, #(run.unnamed or {}))
end

-- The queries still to come, the one under way included.
function P.Left(run)
	local prog, est = run.prog, Estimates()
	local left = 0
	if prog.browse then
		local usual = prog.finished > 0 and ceil(prog.pages / prog.finished) or DEFAULT_PAGES
		for i = run.qi, #run.queries do
			local q = run.queries[i]
			if i == run.qi then
				left = left + max(1, (est.pages[QueryID(q)] or usual) - run.pages)
			elseif not G.Cached(q, run.keep) then
				left = left + (est.pages[QueryID(q)] or usual)
			end
		end
		local items = est.items[GroupsID(run.groups)]
		if not items then
			items = 0
			for _, g in ipairs(run.groups) do
				if G.IsMat(g) then items = items + #(g.ids or {}) + (g.trade and DEFAULT_ITEMS or 0) end
			end
		end
		return left + items
	end
	left = #(run.drill or {}) + (run.drilling and 1 or 0)
	local q = run.matq
	if q then left = left + max(0, #q.all - q.at) + (run.matN or 0) end
	return left
end

-- One query answered or given up; called while it still counts as under way.
function P.Answered(run)
	local prog = run.prog
	if not prog then return end
	local left = max(1, P.Left(run))
	prog.share = prog.share + (1 - prog.share) / left
	local now = GetTime()
	local took = max(0, now - prog.at)
	if took > prog.longest then
		prog.longest, prog.longestAt = took, prog.stage .. " " .. (run.drilling and run.drilling.itemID or prog.done + 1)
	end
	prog.times[#prog.times + 1] = now
	if #prog.times > RECENT + 1 then tremove(prog.times, 1) end
	prog.at, prog.done, prog.left = now, prog.done + 1, left - 1
	if not prog.browse then prog.items = prog.items + 1 end
end

-- A browse query is complete after this many pages.
function P.Pages(run)
	local prog = run.prog
	if not prog then return end
	prog.pages, prog.finished = prog.pages + run.pages, prog.finished + 1
	Estimates().pages[QueryID(run.queries[run.qi])] = run.pages
end

function P.Done(run)
	if run.prog and not run.prog.browse then Estimates().items[GroupsID(run.groups)] = run.prog.items end
end

-- "Groups 42 % · 9/17 · about 20 s left": every query counts (gear, pages, items, materials), the
-- planned ones too. The time comes from the last answers and the wait since: it grows while nothing
-- arrives, and one late answer does not make it forget the wait (Ben, Dec 26: "about 15 s" stood
-- for a minute). While the answers are read and priced no query is under way: it says so.
function P.Text(run)
	local prog = run.prog
	local left = P.Left(run)
	local total = prog.done + left
	local text = L["Groups %d %% · %d/%d"]:format(min(99, floor(prog.share * 100)), min(prog.done + 1, total), total)
	if prog.stage == "reading" or prog.stage == "pricing" then return text .. " · " .. L["evaluating …"] end
	local n = #prog.times - 1
	if prog.done >= 2 and n > 0 and left > 0 then
		local usual = (prog.at - prog.times[1]) / n
		local secs = (GetTime() - prog.times[1]) / n * left - min(max(0, GetTime() - prog.at), usual)
		if secs >= 90 then
			text = text .. " · " .. L["about %d min left"]:format(ceil(secs / 60))
		else
			secs = secs > 20 and ceil(secs / 5) * 5 or max(1, ceil(secs))
			text = text .. " · " .. L["about %d s left"]:format(secs)
		end
	end
	return text
end

-- The progress as the status line, from a step of the run.
function P.Show(run, write)
	run.prog.wrote = P.Text(run)
	write(run.prog.wrote)
end

-- The line between two answers, once a second.
function P.Tick(run)
	if G.run ~= run then return end
	After(1, function() P.Tick(run) end)
	local prog, shown = run.prog, ns.sideStatus and ns.sideStatus.shop
	if not prog.wrote or (prog.stage == "pricing" and #run.groups > 1) then return end
	if P.Left(run) == 0 and prog.stage ~= "reading" and prog.stage ~= "pricing" then return end
	if shown ~= prog.wrote then
		if shown ~= prog.other then prog.other, prog.otherAt = shown, GetTime() end
		if GetTime() - prog.otherAt < HOLD then return end
	end
	local text = P.Text(run)
	if text ~= shown then
		prog.wrote = text
		ns.ShopStatus(text)
		-- the page's own line too: without a redraw it kept the text of the last answer
		if G.page and G.page.status then ns.FitLine(G.page.status, text) end
	end
end
end

local function Uid(c) return c.id .. ":" .. c.name .. ":" .. (c.key.itemLevel or 0) end

-- A find's identity over searches: the exact item (key and variant name) at this price.
local function PickKey(c) return c.own .. ":" .. (c.key.itemSuffix or 0) .. "@" .. c.unit end

local function ByProfit(x, y)
	local a, b = x.profit or 0, y.profit or 0
	if a ~= b then return a > b end
	return x.name < y.name
end

-- How many percent below the group price a row of this group has to be.
local function Percent(v) return v and min(max(floor(v), 0), 90) end

-- The fields under the buttons count for every group; a group's own value when it is higher (Ben, Dec 27).
function G.Below(group)
	return Percent(max(group and tonumber(group.pct) or 0, db and tonumber(db.groupBelow) or 20))
end

function G.MinProfit(group)
	return max(group and tonumber(group.minProfit) or 0, db and tonumber(db.groupMinProfit) or 0)
end

-- silver: what the field holds; empty is none.
function G.SetMinProfit(silver)
	if not db then return end
	db.groupMinProfit = max(floor(tonumber(silver) or 0), 0) * 100
	if G.pick and not G.Passes(G.pick, G.Now(G.pick)) then G.pick = nil end
	G.MarginStatus()
	if ns.RefreshWindow then ns.RefreshWindow() end
end

-- The least profit of one find: more for a slot that sells slowly for you (GroupLearn.lua N.SlotFactor), which is
-- returned second.
function G.LeastProfit(c)
	local least = G.MinProfit(c.group)
	if least <= 0 or not (G.Learn and G.Learn.SlotFactor) then return least, 1 end
	local f = G.Learn.SlotFactor(c.id)
	return floor(least * f + 0.5), f
end

-- Does a candidate keep both margins at this price (nil: the price of the search)?
function G.Passes(c, now)
	if c.group and c.group.virtual == "watch" then return c.units > 0 end -- only your limit counts
	if c.mat then -- its percentage and the group's profit a unit are in its limit; the field: the whole find
		local least = db and tonumber(db.groupMinProfit) or 0
		return c.units > 0 and (least <= 0 or not c.profit or c.profit >= least)
	end
	now = now or c.unit
	if c.de then return G.Own.DePasses(c, now) end
	local least = G.LeastProfit(c)
	if least > 0 and G.Profit(c, now) < least then return false end
	return (c.price - now) * 100 >= G.Below(c.group) * c.price
end

-- What of the items found is listed below its group price, the most profitable first. The margins
-- are applied to what is shown (G.View), so a change of them needs no new search.
-- profit: the group price after the 5 % cut and the deposit, minus the listing price.
-- ratio: one for all, or a function (quality, suffix) -> ratio, samples.
-- What a blue or epic item itself goes for (Ben, Dec 27): each is an item of its own, and many always
-- sit far below what others of their kind cost. The median of its daily lows; nil for greens and with
-- fewer than OWN_DAYS days (then only the group's price is known).
G.OWN_DAYS = 2
function G.OwnValue(id, key)
	if (G.Quality(id) or 0) < FIXED then return nil end
	local value, days, from = ns.Robust.Value(ns.DealKey(key))
	if from == "lows" and days >= G.OWN_DAYS then return value, days end
end

function G.Candidates(group, list, ratio, samples, comps)
	local out = {}
	if not ratio then return out end
	local each = type(ratio) == "function" and ratio
	comps = comps or G.Comparables(group, list)
	for _, e in ipairs(list) do
		Step()
		local id = e.key.itemID
		local vendor = select(11, GetItemInfo(id)) or 0
		if each then ratio, samples = nil, nil end
		if each and vendor > 0 then ratio, samples = each(G.Quality(id), SuffixOf(id, e.name) or "") end
		if ratio and vendor > 0 and e.low and e.low > 0 and (list.of == group or G.Matches(group, id, e.name, e.link)) then
			-- how fast yours of this kind sell (GroupLearn.lua) is part of the group value
			local learnt = G.Learn and G.Learn.Factor(id, e.name) or 1
			local used = ratio * learnt
			local full = floor(vendor * used)
			local own = OwnId(id, e.name, e.key.itemLevel)
			-- only what competes with it; at or above the group value it is no find anyway
			local rivals = e.low < full and G.Rivals(comps, id, e.name, Level(e.key, id)) or {}
			local price = G.Price(id, vendor, used, rivals, own)
			local grouped = price
			local lowered = price < full and G.Under(rivals, vendor, full, id) or nil
			local suffix, cap, ref = SuffixOf(id, e.name), nil, nil
			if suffix and e.low < price then
				cap, ref = G.Cap({ id = id, suffix = suffix, num = e.key.itemSuffix or 0, level = Level(e.key, id),
					class = group.class })
			end
			if cap and cap < price then price = cap else ref, cap = nil, nil end
			local market, days = G.OwnValue(id, e.key)
			if market and market < price then price = market else market = nil end
			-- yours ran out unsold at that price: it is not what you get (Sales.lua)
			local unsold
			if ns.ResalePrice then price, unsold = ns.ResalePrice(price, ns.HistoryKey(id, e.name), G.Floor(id, vendor)) end
			local twin, twins = G.fit.Twin(rivals, vendor, own, price)
			if twin then price = twin end
			if e.low < price then
				local _, _, quality, _, level = GetItemInfo(id)
				local c = { key = e.key, id = id, name = e.name, unit = e.low, qty = e.qty or 1, suffix = suffix,
					price = price, full = full, vendor = vendor, ratio = used, plain = ratio, grouped = grouped, learnt = learnt, group = group, samples = samples,
					comps = rivals, own = own, lowered = lowered, twin = twin, twins = twins,
					floor = G.Floor(id, vendor), deposit = ns.UnitDeposit and floor(ns.UnitDeposit(id) or 0) or 0,
					unsold = unsold and unsold.failed or nil,
					keys = e.keys, cap = cap, substitute = ref, market = market, marketDays = market and days, quality = e.quality or quality, link = e.link, drilled = e.drilled,
					icon = e.icon, commodity = e.commodity, level = level,
					usual = ns.shop and ns.shop.Usual and ns.shop.Usual(e.key, id) or nil }
				c.below, c.more = G.Cheaper(rivals, vendor, full, id)
				c.profit = G.Profit(c, e.low)
				out[#out + 1] = c
			end
		end
	end
	tsort(out, ByProfit)
	return out
end

local drawnAt = 0

-- A status line while a run goes on: the window is redrawn at most 5 times a second.
local function Running(msg)
	ns.ShopStatus(msg)
	if GetTime() - drawnAt < 0.2 and GetTime() >= drawnAt then return end
	drawnAt = GetTime()
	if ns.RefreshWindow then Outside(ns.RefreshWindow) end
end

-- The same while a full scan is evaluated: nothing else changes on screen until the end, so only the line is
-- written (Ben, Dec 29: the redraws took the frame rate to 6).
function G.ScanStatus(msg)
	ns.ShopStatus(msg)
	local p = G.page
	if p and p.status and p.root:IsShown() then ns.FitLine(p.status, msg) end
end

-- A redraw as soon as there is something new to show, at most 5 times a second.
local function Redraw()
	if GetTime() - drawnAt < 0.2 and GetTime() >= drawnAt then return end
	drawnAt = GetTime()
	if ns.RefreshWindow then Outside(ns.RefreshWindow) end
end

-- A run started on groups that are not on screen: the view goes to them, else their finds would
-- only show after a click on one of them.
local function Follow(groups)
	local shown = {}
	for _, g in ipairs(G.folderSel and G.InFolder(G.folderSel) or { G.sel }) do shown[g] = true end
	for _, g in ipairs(groups) do if shown[g] then return end end
	G.sel, G.folderSel = groups[1], nil
end

-- Prices everything that was read: in slices (Start).
local function Finish(run)
	G.Progress.Stage(run, "pricing")
	local merged, taken, counts = {}, {}, {} -- taken: item -> its place in merged
	-- the rows by kind of item (class, subclass, slot): a group looks only at the kinds of its type,
	-- so that a hundred groups are priced about as fast as ten
	local kinds, kindAt = {}, {}
	for _, e in ipairs(run.list) do
		Step()
		local loc, classID, sub = G.facts.Instant(e.key.itemID)
		local kind = tostring(classID) .. ":" .. tostring(sub) .. ":" .. tostring(loc)
		local b = kindAt[kind]
		if not b then
			b = { id = e.key.itemID, list = {} }
			kindAt[kind], kinds[#kinds + 1] = b, b
		end
		b.list[#b.list + 1] = e
		G.session[e.key.itemID .. ":" .. e.name] = { id = e.key.itemID, name = e.name, low = e.low, level = e.key.itemLevel }
	end
	G.Forget()
	for i, group in ipairs(run.groups) do
		if run.scan then
			G.ScanStatus(L["Evaluating your full scan …"] .. " " .. L["%d of %d"]:format(i, #run.groups))
		elseif #run.groups > 1 then
			Running(L["Pricing group %d of %d …"]:format(i, #run.groups))
		end
		-- what belongs to the group, once; the rest works on that
		-- (of: known to belong to the group); the type first, asked once per item
		local list = { of = group }
		for _, b in ipairs(kinds) do
			if not G.IsMat(group) and TypeFits(group.type, b.id, group.qmin) then
				for _, e in ipairs(b.list) do
					Step()
					if G.Matches(group, e.key.itemID, e.name, e.link) then list[#list + 1] = e end
				end
			end
		end
		local ratio, total, found
		if G.IsMat(group) then
			found = G.Mat.Candidates(group, run)
			total = 0
		else
			G.Sample(group, list)
			-- one ratio per quality; the status line tells the one most items have
			local by, most = {}, nil
			for q = 0, 5 do
				local r, n = G.Ratio(group, nil, q)
				by[q] = { n >= G.MIN_SAMPLES and r or nil, n }
				if n > 0 and (not most or n > by[most][2]) then most = q end
			end
			local all, count = G.Ratio(group)
			if count < G.MIN_SAMPLES then all = nil end
			if most then ratio, total = by[most][1], by[most][2] else ratio, total = all, count end
			G.comps[group] = G.Comparables(group, list)
			local own = {} -- quality -> the ratios by suffix
			found = G.Candidates(group, list, function(q, suffix)
				if not (q and by[q]) then return all, count end
				own[q] = own[q] or G.fit.Ratios(group, q)
				local r = own[q][suffix]
				if r then return r[1], r[2] end
				return by[q][1], by[q][2]
			end, total, G.comps[group])
		end
		G.found[group] = found
		counts[group] = { ratio = ratio, total = total }
		for _, c in ipairs(found) do
			Step()
			local at = taken[Uid(c)]
			if not at then
				merged[#merged + 1] = c
				taken[Uid(c)] = #merged
			elseif not G.Passes(merged[at]) and G.Passes(c) then
				merged[at] = c -- another group's margins let it show
			end
		end
		-- what the groups priced so far found is on screen while the others are still priced
		if i < #run.groups and not run.loop and not run.scan then
			local priced = {}
			for j = 1, i do priced[j] = run.groups[j] end
			G.result = { groups = priced, list = merged }
			Redraw()
		end
	end
	tsort(merged, ByProfit)
	G.run = nil
	if run.scan then
		-- from the full scan (GroupScan.lua): the finds of the other ticked groups stay in the list
		G.Scan.Finished(run)
		Status(L["%d finds"]:format(#(G.View(G.sel))) .. " " .. G.Scan.Text())
		Outside(G.SelectFirst)
		-- a tick set meanwhile
		return After(0, G.Scan.Check)
	end
	G.Progress.Done(run)
	G.Progress.Log(run)
	G.result = { groups = run.groups, list = merged, at = time(), all = not G.Ticked()[1] and #run.groups > 1 and #run.groups == #G.Live(G.Every()) }
	G.pick = nil
	if G.loop.on then G.LoopFound(merged) end
	-- the find clicked during the search is selected, its auctions read again; else the first one,
	-- in continuous mode after every round (a click or a purchase puts the next round off, so
	-- nothing you are at changes under your hand)
	for _, c in ipairs(run.picked and merged or {}) do
		if PickKey(c) == run.picked and G.Passes(c) then
			local page = G.page
			if page and page.root:IsShown() then Outside(G.Select, c) else G.pick, G.byHand = c, G.Held(c) and c or nil end
			break
		end
	end
	local msg
	local group = run.groups[1]
	local shown, hidden = G.View(group)
	if #run.groups > 1 then
		msg = L["%d groups: %d shown, %d below the margin."]:format(#run.groups, #shown, hidden)
	elseif G.IsMat(group) then
		msg = L["%s: %d finds below the limit."]:format(group.name, #shown)
	elseif counts[group].total == 0 then
		msg = L["%s: nothing on sale with a vendor price."]:format(group.name)
	elseif not counts[group].ratio then
		msg = L["%s: only %d items known, %d needed for a price."]:format(group.name, counts[group].total, G.MIN_SAMPLES)
	else
		msg = L["%s: %d shown, %d below the margin (ratio %s)."]:format(group.name, #shown, hidden,
			("%.1f×"):format(counts[group].ratio))
	end
	if (run.left or 0) > 0 then msg = msg .. " " .. L["%d items not opened yet: search again."]:format(run.left) end
	if (run.skipped or 0) > 0 then msg = msg .. " " .. L["%d items skipped (no answer)."]:format(run.skipped) end
	-- a tick changed while it ran
	local ran = false
	for _, g in ipairs(run.groups) do ran = ran or g.ticked and true or false end
	if ran then Outside(G.FollowTicks) end
	Outside(G.SelectFirst)
	if run.reused > 0 then msg = msg .. " " .. L["Queries: %d, reused: %d."]:format(run.asked, run.reused) end
	Status(msg)
end

local function Done(run)
	-- already in a slice (all names known, nothing to open): carry on in it
	if G.job and coroutine.running() == G.job then return Finish(run) end
	Start(function() Finish(run) end)
end

local Drill, Read, ReadVariants, DrillQuery

local function MissKey(run, key) return ns.DealKey(key) .. "|" .. run.texts end

-- Did the rows of this run tell the suffix for this item's class (weapons, armour)?
function G.Tells(run, id)
	local _, classID = G.facts.Instant(id)
	return run.tells ~= nil and classID ~= nil and run.tells[classID] or false
end
G.opened = {} -- item ID -> when its auctions were last read for their variants (this session)

-- The next piece of gear whose auctions are read for their variants.
Drill = function(run)
	if G.run ~= run then return end
	local key = tremove(run.drill, 1)
	-- items read a moment ago answer without a new search
	while key do
		Step()
		local hit = G.items[KeyID(key)]
		if not (hit and GetTime() - hit.at < (run.keep or CACHE_KEEP)) then break end
		run.reused, run.drilled = run.reused + 1, run.drilled + 1
		ReadVariants(run, key, hit.list)
		key = tremove(run.drill, 1)
	end
	if not key then
		if run.matq then return G.Mat.Next(run) end
		return Done(run)
	end
	run.drilling = key
	G.Progress.Stage(run, "items")
	run.drilled, run.asked = run.drilled + 1, run.asked + 1
	G.Progress.Show(run, Running)
	DrillQuery(run, key)
end

-- What the game answered for one item, kept for CACHE_KEEP.
local function Auctions(key)
	local mine = ns.OwnInResults and ns.OwnInResults(key) or {}
	local out = {}
	for i = 1, (AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(key) or 0) do
		local info = AH.GetItemSearchResultInfo(key, i)
		if info then
			out[#out + 1] = { buyoutAmount = info.buyoutAmount, quantity = info.quantity, itemLink = info.itemLink,
				mine = mine[i] or (info.containsOwnerItem and info.quantity) or 0 }
		end
	end
	G.items[KeyID(key)] = { at = GetTime(), list = out }
	return out
end

-- The auctions of one item, one entry per variant name (your own left out).
ReadVariants = function(run, key, auctions)
	local byName = {}
	for _, info in ipairs(auctions) do
		local buyout = info.buyoutAmount
		local name = info.itemLink and info.itemLink:match("|h%[(.-)%]|h")
		local n = (info.quantity or 1) - info.mine
		if buyout and buyout > 0 and name and name ~= "" and n > 0 then
			local unit = floor((ns.ItemResultUnit(info.itemLink, buyout, info.quantity)))
			local e = byName[name]
			if not e then
				local _, _, quality, _, _, _, _, _, _, icon = GetItemInfo(key.itemID)
				e = { key = key, name = name, low = unit, qty = 0, link = info.itemLink, drilled = true, commodity = false,
					icon = icon, quality = quality, ladder = {} }
				byName[name] = e
				run.list[#run.list + 1] = e
			end
			e.qty = e.qty + n
			e.ladder[#e.ladder + 1] = { unit, n }
			if unit < e.low then e.low, e.link = unit, info.itemLink end
		end
	end
	local wanted = false
	local base = GetItemInfo(key.itemID)
	for name, e in pairs(byName) do
		-- sold under its own name: this item never has a suffix, it need not be opened again
		if db and base and name == base then
			db.plainGear = db.plainGear or {}
			db.plainGear[key.itemID] = time()
		end
		for _, group in ipairs(run.groups) do
			if G.Matches(group, key.itemID, name, e.link) then wanted = true end
		end
	end
	G.opened[key.itemID] = GetTime()
	if wanted then G.seen[key.itemID] = true else G.miss[MissKey(run, key)] = time() end
end

-- Which gear has to be opened because the item list does not name its variants: the likely ones
-- first (a young full scan saw the name, an earlier search found one), those opened longest ago
-- before the others, then the cheapest against their vendor price; at most MAX_DRILL a run, half of
-- them kept for items not opened yet. Left out: items known to come without a suffix (db.plainGear,
-- two weeks), and items whose cheapest auction is already above the group's price.
local function PlanDrill(run)
	local texts = {}
	local raw = {}
	local gear = {}
	for _, group in ipairs(run.groups) do
		if not G.IsMat(group) then gear[#gear + 1] = group end
	end
	for i, group in ipairs(gear) do
		texts[i], raw[i] = G.Texts(group.text), (group.text or ""):lower()
	end
	run.texts = table.concat(raw, ",")
	local get = C_Item and C_Item.GetItemInfoInstant
	if not get then return end
	local scanned = {}
	local scan = Fresh()
	local entries = {}
	for _, e in pairs(scan and scan.entries or {}) do entries[#entries + 1] = e end
	for _, e in ipairs(entries) do
		Step()
		local name = (e.classID == WEAPON or e.classID == ARMOR) and e.link and e.link:match("|h%[(.-)%]|h")
		if name then
			for _, list in ipairs(texts) do
				if list[1] and HasText(list, name) then scanned[e.itemID] = true end
			end
		end
	end
	local open, plain, ratios = {}, db and db.plainGear or {}, {}
	for _, e in ipairs(run.list) do
		Step()
		local id = e.key.itemID
		local _, classID = G.facts.Instant(id)
		local vendor = select(11, GetItemInfo(id)) or 0
		if (classID == WEAPON or classID == ARMOR) and (e.key.itemSuffix or 0) == 0 and not G.Tells(run, id)
			and not (plain[id] and time() - plain[id] < G.PLAIN_KEEP) then
			for i, group in ipairs(gear) do
				Step()
				local list = texts[i]
				local any = { type = group.type, min = group.min, max = group.max, class = group.class,
					qmin = group.qmin, qmax = group.qmax, useful = false }
				-- the cheap tests first: most items fall out by type and level
				local useful = false
				if list[1] and not HasText(list, e.name) and G.Matches(any, id, e.name) then
					useful = group.useful == false
					for _, text in ipairs(list) do
						useful = useful or G.fit.Wished(group, text) or G.Useful(id, text, nil, group.class)
					end
				end
				-- its cheapest auction, whatever the suffix, is above the group's price: nothing to find
				if useful then
					if ratios[group] == nil then
						local best = 0 -- the suffix that is worth most
						for _, r in pairs(G.fit.Ratios(group, G.Quality(id))) do best = max(best, r[1]) end
						ratios[group] = best > 0 and best or false
					end
					if ratios[group] and vendor > 0 and (e.low or 0) >= vendor * ratios[group] then useful = false end
				end
				if useful then
					local missed = G.miss[MissKey(run, e.key)]
					if not (missed and time() - missed < MISS_KEEP) then
						open[#open + 1] = { key = e.key, rank = scanned[id] and 1 or G.seen[id] and 2 or 3, at = G.opened[id] or 0,
							cheap = (e.low or 0) / max(vendor, 1), n = #open }
					end
					break
				end
			end
		end
	end
	tsort(open, function(x, y)
		if x.rank ~= y.rank then return x.rank < y.rank end
		if x.at ~= y.at then return x.at < y.at end
		if x.cheap ~= y.cheap then return x.cheap < y.cheap end
		return x.n < y.n
	end)
	-- first the known ones up to half the places, then the new ones, then whatever fits
	local new = 0
	for _, o in ipairs(open) do if o.at == 0 then new = new + 1 end end
	local known, taken = MAX_DRILL - min(new, floor(MAX_DRILL / 2)), {}
	for _, o in ipairs(open) do
		if o.at ~= 0 and known > 0 then taken[o], known = true, known - 1 end
	end
	for _, o in ipairs(open) do
		if (taken[o] or o.at == 0) and #run.drill < MAX_DRILL then
			run.drill[#run.drill + 1] = o.key
		else
			run.left = run.left + 1
		end
	end
end

do -- one item's query: its answer, and going on without one (a block: locals)
	local function Skip(run)
		run.drilling = nil
		Drill(run)
	end

	local function Take(run)
		local key = run.drilling
		G.Progress.Answered(run)
		run.sent, run.drilling = false, nil
		run.at = run.at + 1
		ns.BuyAnswered()
		ReadVariants(run, key, Auctions(key))
		return Drill(run)
	end
	G.TakeDrill = Take

	local function Held(run)
		local n = run.drilling and AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(run.drilling)
		if (type(n) ~= "number" or n < 1) and not (n and AH.HasSearchResults and AH.HasSearchResults(run.drilling) == true) then
			return false
		end
		Take(run)
		return true
	end

	DrillQuery = function(run, key)
		Ask(run, function() AH.SendSearchQuery(key, ns.SORTS, true) end, Skip, Held)
	end
end

-- Names without asking for each row (Ben, Dec 26: of 24,373 rows 21,759 had no name after the wait and
-- were left out; the game loads the names of item keys far too slowly). The key's suffix number stands
-- for the suffix's text, so a row's name is the item's own name and that text. The texts are learned
-- from the first rows of each number and kept (db.suffixText, per client language); one row a run
-- checks a known one. A number whose names do not begin with the item's own is asked row by row.
do
	local ASK = 4 -- rows asked per unknown number and look

	local function Learned()
		local loc = GetLocale and GetLocale() or "enUS"
		if type(db.suffixText) ~= "table" or db.suffixText.locale ~= loc then db.suffixText = { locale = loc, text = {} } end
		return db.suffixText.text
	end

	-- Does some group of the run take names with this suffix? true, false, or "name": a group's text
	-- may be in the item's own name.
	local function Wanted(run, num, text)
		local hit = run.wanted[num]
		if hit ~= nil then return hit end
		hit = false
		for _, group in ipairs(run.groups) do
			if not G.IsMat(group) then
				local texts = G.Texts(group.text)
				if HasText(texts, text) then hit = true break end
				for _, t in ipairs(texts) do if not t:find("^of ") then hit = "name" end end
			end
		end
		run.wanted[num] = hit
		return hit
	end

	local function Entry(b, name, info)
		ns.KeepItemInfo(b.itemKey.itemID) -- priced later, when the client may have forgotten it
		local _, _, quality, _, _, _, _, _, _, icon = GetItemInfo(b.itemKey.itemID)
		return { key = b.itemKey, name = name, low = b.minPrice, qty = b.totalQuantity, quality = info and info.quality or quality,
			icon = info and info.iconFileID or icon, commodity = info and info.isCommodity and true or false }
	end

	function G.fit.Cached(id) return ns.itemKept[id] ~= nil or C_Item.IsItemDataCachedByID(id) end

	-- The row's entry; nil: not known yet; false: no group wants it.
	function G.Name(run, b)
		local key = b.itemKey
		local id, num = key.itemID, key.itemSuffix or 0
		run.wanted, run.askedFor, run.odd, run.check = run.wanted or {}, run.askedFor or {}, run.odd or {}, run.check or {}
		local texts = Learned()
		local known = C_Item and C_Item.IsItemDataCachedByID
		local cached = known and G.fit.Cached
		-- gear without a suffix goes by the item's own name; where the rows carry suffixes, one that no
		-- group's text can mean is not loaded
		if num == 0 and G.IsGear(id) then
			if G.Tells(run, id) and not Wanted(run, 0, "") and cached and not cached(id) then return false end
			local base = GetItemInfo(id)
			return base and Entry(b, base) or nil
		end
		local text = num ~= 0 and not run.odd[num] and texts[num] or nil
		local n = run.askedFor[num] or 0
		-- the row that checks a kept text is asked until its answer is there
		if text and n > 0 and run.check[num] ~= b then
			local want = Wanted(run, num, text)
			-- nothing is loaded for an item no group wants; a known one still helps to price similar items
			if not want and cached and not cached(id) then return false end
			local base = GetItemInfo(id)
			if not base then
				if want then return nil end
				return false
			end
			if want then return Entry(b, base .. text) end
			G.session[id .. ":" .. base .. text] = { id = id, name = base .. text, low = b.minPrice, level = key.itemLevel }
			return false
		end
		-- an unknown number: rows whose item is loaded answer sooner
		if num ~= 0 and not run.odd[num] and n >= (cached and not cached(id) and ASK / 2 or ASK) then return nil end
		run.askedFor[num] = n + 1
		if text then run.check[num] = b end
		local info = AH.GetItemKeyInfo and AH.GetItemKeyInfo(key)
		local base = GetItemInfo(id)
		if not (info and info.itemName and base) then return nil end
		if num ~= 0 then
			local rest = info.itemName:sub(1, #base) == base and info.itemName:sub(#base + 1) or ""
			if rest == "" or run.odd[num] then
				run.odd[num], texts[num] = true, nil
			else
				-- the kept text was wrong: every row is named anew, once; wrong again: asked row by row
				if text and text ~= rest then
					run.odd[num] = run.renamed and run.renamed[num] or nil
					run.renamed = run.renamed or {}
					run.renamed[num], run.anew, run.wanted[num] = true, true, nil
				end
				texts[num] = rest
			end
		end
		return Entry(b, info.itemName, info)
	end

	-- What a run saw on sale is kept (Ben, Dec 26): the lowest price of every piece of gear of its types, by
	-- level and suffix, as a full scan keeps it. The Sell side prices the same item and similar ones from
	-- it, after a reload and on later days too (db.lows, and db.lowDays for the 14-day value).
	function G.StoreScan(run)
		if not (ns.StoreLow and ns.DealKey) then return end
		local n, at = 0, time()
		G.scanSeen = G.scanSeen or {}
		for _, b in ipairs(run.rows) do
			Step()
			local price = b.minPrice
			if run.fits[b.itemKey.itemID] then G.scanSeen[b.itemKey.itemID] = at end
			-- (the lowest price may be your own auction's)
			if run.fits[b.itemKey.itemID] and type(price) == "number" and price > 0 and not (b.containsOwnerItem or b.containsAccountItem) then
				ns.StoreLow(ns.DealKey(b.itemKey), price)
				n = n + 1
			end
		end
		run.stored = n
	end

	-- A new look: the unknown numbers may be asked for again.
	function G.NewLook(run)
		for num in pairs(run.askedFor or {}) do
			if not Learned()[num] then run.askedFor[num] = 0 end
		end
	end
end

-- The browse rows with their names; waits a moment for names the client has not loaded yet. Rows
-- of no group's type are left out before anything is loaded for them.
Read = function(run, tries)
	if G.run ~= run then return end
	G.Progress.Stage(run, "reading")
	Start(function()
		local list, missing, variants = run.named or {}, {}, run.variants
		local instant = C_Item and C_Item.GetItemInfoInstant
		run.prog.reads = (run.prog.reads or 0) + 1
		run.tells = run.tells or {}
		if run.prog.reads == 1 then
			for _, b in ipairs(run.rows) do
				Step()
				if (b.itemKey.itemSuffix or 0) ~= 0 then
					variants = true
					local _, classID = G.facts.Instant(b.itemKey.itemID)
					if classID then run.tells[classID] = true end
				end
			end
			run.variants = variants
		end
		G.NewLook(run)
		run.fits = run.fits or {} -- item ID -> some group takes its type (thousands of rows, few items)
		for _, b in ipairs(run.unnamed or run.rows) do
			Step()
			local key = b.itemKey
			local fits = run.fits[key.itemID]
			if fits == nil then
				fits = not instant
				for _, group in ipairs(run.groups) do
					if fits then break end
					fits = not G.IsMat(group) and TypeFits(group.type, key.itemID, group.qmin)
				end
				run.fits[key.itemID] = fits
			end
			if fits then
				local e = G.Name(run, b)
				if e then list[#list + 1] = e elseif e == nil then missing[#missing + 1] = b end
			end
		end
		if run.anew then list, missing, run.unnamed, run.anew = {}, run.rows, nil, nil end
		-- names still come: another look; none came in the last NAME_STILL looks: they never will
		run.still = run.unnamed and #missing >= #run.unnamed and (run.still or 0) + 1 or 0
		run.named, run.unnamed, run.variants = list, missing, variants
		if missing[1] and run.still < G.NAME_STILL and tries < NAME_TRIES and C_Timer and C_Timer.After then
			return C_Timer.After(0.2, function() Read(run, tries + 1) end)
		end
		run.list, run.drill, run.drilled, run.left = list, {}, 0, 0
		G.StoreScan(run)
		run.prog.browse = false
		if ns.FullLog then
			local n = { 0, 0 }
			for _, b in ipairs(run.rows) do
				local _, classID = G.facts.Instant(b.itemKey.itemID)
				if classID == WEAPON then n[1] = n[1] + 1 elseif classID == ARMOR then n[2] = n[2] + 1 end
			end
			ns.FullLog("groups, live: %d weapon rows%s, %d armour rows", n[1], run.tells[WEAPON] and " with suffix" or "", n[2])
		end
		-- a class of gear whose rows carry no suffix, yet a name is asked for: open the items whose own
		-- name lacks it. Forever tells the suffix of armour, never that of weapons (Ben's data, Dec 27).
		PlanDrill(run)
		for _, group in ipairs(run.groups) do
			if G.IsMat(group) then
				G.Mat.Prepare(run)
				break
			end
		end
		Drill(run)
	end)
end

local function Progress(run)
	G.Progress.Show(run, Running)
end

local function AddRows(run, rows)
	for _, b in ipairs(rows) do
		local uid = KeyID(b.itemKey)
		if not run.taken[uid] then
			run.taken[uid] = true
			run.rows[#run.rows + 1] = b
		end
	end
end

-- The next query that no kept result answers; with none left the rows are read.
local function Query(run)
	local q = run.queries[run.qi]
	while q do
		local rows = G.Cached(q, run.keep)
		if not rows then break end
		run.reused = run.reused + 1
		AddRows(run, rows)
		run.qi = run.qi + 1
		q = run.queries[run.qi]
	end
	if not q then
		run.sent = false
		return Read(run, 0)
	end
	run.pages, run.asked = 0, run.asked + 1
	Progress(run)
	Ask(run, function() AH.SendBrowseQuery(q) end)
end

-- One group or a list of them.
function G.Search(what, loop)
	if not (what and ns.FeatureOn("buy")) then return false end
	if not ns.ahOpen then Status(L["The auction house must be open."]) return false end
	local groups = G.Live(what[1] and what or { what })
	if not groups[1] then
		if loop then G.SetContinuous(false) end
		Status(L["Nothing to search live: this list is filled by the full scan."])
		return false
	end
	local run = { groups = groups, queries = G.Queries(groups), qi = 1, pages = 0, rows = {}, taken = {}, asked = 0, reused = 0 }
	G.Progress.Start(run)
	local old = G.run
	G.run, G.job = run, nil
	if loop then
		run.loop, run.keep = true, G.LoopPause()
		G.loop.round, G.loop.nextAt = G.loop.round + 1, nil
	else
		-- a find you clicked while the run before this one was still going; else the new run ends with
		-- its first find selected (Ben, Dec 27)
		run.picked = old and old.picked or nil
		G.pick, G.result = nil, nil
		for _, group in ipairs(groups) do G.found[group] = nil end
	end
	-- continuous mode only with its first round: later you may look at another group
	if not loop or G.loop.round == 1 then Follow(groups) end
	demand = nil -- sales are read anew for each run
	Query(run)
	G.Progress.Tick(run)
	return true
end

function G.OnEvent(_, event, arg)
	if event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then return G.Bought(arg) end
	local run = G.run
	if event == "AUCTION_HOUSE_CLOSED" then
		G.run, G.job, G.pick, G.result = nil, nil, nil, nil
		G.SetContinuous(false)
		wipe(G.found)
		wipe(G.bids)
		wipe(G.cache)
		wipe(G.items)
		return
	end
	if not (run and run.sent) then return end
	local mats = run.matIn and next(run.matIn) ~= nil
	if event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
		if mats then return G.Mat.Dropped(run) end
		return Dropped(run)
	end
	if event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED" then
		return G.Mat and G.Mat.OnResults(run, arg)
	end
	local item = event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED"
	if mats then
		if item then G.Mat.OnResults(run, arg) end
		return
	end
	if item then
		local key = run.drilling
		if not (key and type(arg) == "table" and arg.itemID == key.itemID) then return end
		return G.TakeDrill(run)
	end
	if run.drilling or run.list then return end
	G.Progress.Answered(run)
	run.sent = false
	run.pages = run.pages + 1
	run.at = run.at + 1 -- the timeout of this query is off
	ns.BuyAnswered()
	if AH.HasFullBrowseResults and not AH.HasFullBrowseResults() and run.pages < MAX_PAGES then
		Progress(run)
		return Ask(run, AH.RequestMoreBrowseResults)
	end
	local rows = {}
	for _, b in ipairs(AH.GetBrowseResults and AH.GetBrowseResults() or {}) do
		if type(b.itemKey) == "table" and b.itemKey.itemID then rows[#rows + 1] = b end
	end
	-- only a whole answer stands in for a later query
	if not AH.HasFullBrowseResults or AH.HasFullBrowseResults() then
		local q = run.queries[run.qi]
		G.cache[#G.cache + 1] = { at = GetTime(), lo = q.minLevel, hi = q.maxLevel, classes = q.itemClassFilters, rows = rows }
	end
	AddRows(run, rows)
	G.Progress.Pages(run)
	run.qi = run.qi + 1
	Query(run)
end

if CreateFrame then
	local login = CreateFrame("Frame")
	login:RegisterEvent("PLAYER_LOGIN")
	login:SetScript("OnEvent", function()
		if C_Timer and type(C_Timer.After) == "function" then C_Timer.After(G.WARM_DELAY, G.facts.Warm) end
	end)
	local frame = CreateFrame("Frame")
	for _, e in ipairs({ "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
		"ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED", "COMMODITY_SEARCH_RESULTS_UPDATED",
		"COMMODITY_SEARCH_RESULTS_ADDED", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_CLOSED" }) do
		pcall(frame.RegisterEvent, frame, e)
	end
	frame:SetScript("OnEvent", G.OnEvent)
end

---------------------------------------------------------------------------
-- Continuous mode: the ticked groups searched again and again, a pause between the rounds. It only
-- looks: nothing is ever bought without your click.
---------------------------------------------------------------------------

local LOOP_STEP, LOOP_HOLD = 0.5, 4
G.loop = { on = false, round = 0, seen = {}, new = {} }

function G.LoopPause() return min(max(floor(tonumber(db and db.groupLoopPause) or 30), 5), 600) end

local function FindKey(c) return Uid(c) .. ":" .. tostring(c.unit) end

function G.IsNew(c) return G.loop.on and G.loop.new[FindKey(c)] or false end

-- A click on a row: it has been seen.
function G.LoopSeen(c) G.loop.new[FindKey(c)] = nil end

-- The finds of a round: those not there before are pinned, with the find sound (at most once a minute).
function G.LoopFound(list)
	local fresh, watched = false, false
	for _, c in ipairs(list) do
		local key = FindKey(c)
		if not G.loop.seen[key] and G.Counts(c) then
			G.loop.seen[key], G.loop.new[key] = true, true
			if c.group and c.group.virtual == "watch" then watched = true else fresh = true end
		end
	end
	if fresh and ns.Alert then ns.Alert("find") end
	if watched and ns.Alert then ns.Alert("wish") end
end

-- You select or buy: the round under way ends here, the next one comes after the pause.
function G.LoopYield()
	if G.run and G.run.loop then
		G.run, G.job = nil, nil
		ns.BuyAnswered()
	end
	if G.loop.on then G.loop.nextAt = GetTime() + G.LoopPause() end
end

-- The full scan starts: a search ends here (its groups are filled from the scan), a round of
-- continuous mode comes again after it.
function G.StopRun(msg)
	local run = G.run
	if not run then return end
	if run.loop then return G.LoopYield() end
	G.job = nil
	Stop(run, msg)
end

-- Something else needs the auction house: a round waits.
local function LoopBlocked()
	local S, sell = ns.shop, ns.sell
	if S and S.buying or next(G.bids) then return true end
	if sell and (sell.all or sell.search or sell.posting) then return true end
	if ns.buy and ns.buy.state then return true end
	return ns.ScanActive and ns.ScanActive() or false
end

-- The groups "Search group" would search now.
function G.Chosen()
	local ticked = G.Ticked()
	if ticked[1] then return ticked end
	if G.folderSel then return G.InFolder(G.folderSel) end
	if G.Whole() then return G.Wanted() end
	return { G.sel }
end

-- The countdown in the status line; another message stays readable for a moment first.
local function LoopStatus(msg)
	local now = GetTime()
	local shown = ns.sideStatus and ns.sideStatus.shop
	if shown ~= G.loop.wrote and shown ~= G.loop.other then G.loop.other, G.loop.otherAt = shown, now end
	if G.loop.otherAt and now - G.loop.otherAt < LOOP_HOLD then return end
	if shown == msg then return end
	G.loop.wrote = msg
	Status(msg)
end

function G.LoopStep()
	local loop = G.loop
	if not loop.on then return end
	if not ns.ahOpen then return G.SetContinuous(false) end
	if G.run then
		if G.run.loop and ns.sell and ns.sell.all then G.LoopYield() end
		return
	end
	local now = GetTime()
	loop.nextAt = loop.nextAt or now + G.LoopPause()
	if now < loop.nextAt then
		return LoopStatus(L["Round %d · next in %d s"]:format(loop.round, ceil(loop.nextAt - now)))
	end
	if LoopBlocked() then return LoopStatus(L["Round %d · paused while something else runs"]:format(loop.round)) end
	local groups = G.Chosen()
	if not groups[1] then return G.SetContinuous(false) end
	G.Search(groups, true)
end

local function LoopTimer(id)
	if id ~= G.loop.id or not G.loop.on then return end
	G.LoopStep()
	After(LOOP_STEP, function() LoopTimer(id) end)
end

function G.SetContinuous(on)
	local loop = G.loop
	on = on and true or false
	if on == loop.on or on and not ns.FeatureOn("buy") then return end
	if on and not ns.ahOpen then return Status(L["The auction house must be open."]) end
	if not on then
		if G.run and G.run.loop then
			G.run, G.job = nil, nil
			ns.BuyAnswered()
		end
		loop.on = false
		wipe(loop.seen)
		wipe(loop.new)
		if ns.ahOpen then Status(L["Continuous mode off."]) end
		return
	end
	loop.on, loop.round, loop.id = true, 0, (loop.id or 0) + 1
	loop.nextAt, loop.wrote, loop.other, loop.otherAt = GetTime(), nil, nil, nil
	-- what you already see is not new
	for _, c in ipairs(G.result and G.result.list or {}) do
		if G.Passes(c) then loop.seen[FindKey(c)] = true end
	end
	LoopTimer(loop.id)
end

---------------------------------------------------------------------------
-- Buying: a row opens that item's auctions, the button buys one (Search.lua does the purchase)
---------------------------------------------------------------------------

function G.Select(c)
	if not (c and ns.ahOpen and ns.shop) then return end
	G.LoopYield()
	if G.run then
		-- kept: the run ends with this find selected
		G.pick, G.run.picked, G.byHand = c, PickKey(c), G.Held(c) and c or nil
		return Status(L["Still searching: wait for the search to end."])
	end
	G.pick, G.pickDue = c, nil
	G.byHand = G.Held(c) and c or nil -- clicked among those held back: it stays there
	if G.page then G.page.reveal = true end -- scrolled into view with the next redraw
	ns.shop.Open(c)
end

-- The walk-through: after a run the table's first find is selected, so that the button is ready and
-- every purchase goes on to the next one. With the tab not on screen its auctions are read when it
-- shows.
function G.SelectFirst()
	if G.pick then return end
	if G.folderSel then
		-- the folder shows the finds of one of its groups that ran (as G.Refresh does)
		local ran
		for _, group in ipairs(G.InFolder(G.folderSel)) do
			for _, g in ipairs(G.result and G.result.groups or {}) do ran = ran or (g == group and group or nil) end
		end
		if not ran then return end
		G.sel = ran
	end
	local first = (G.View(G.sel))[1]
	if not first then return end
	local page = G.page
	if page and page.root:IsShown() then
		G.Select(first)
	else
		G.pick, G.pickDue = first, first
	end
end

-- The key binding and the "VF Main Button" macro on the Groups tab: the next step of the find selected, the
-- first find when none is. One press, at most one purchase.
function G.BuyNext()
	local S = ns.shop
	local root = G.page and G.page.root
	-- nothing is bought that you cannot see
	if not (S and ns.ahOpen and root and (root.IsVisible or root.IsShown)(root)) then return end
	if G.run and not G.run.loop then return Status(L["Still searching: wait for the search to end."]) end
	if not G.pick then
		G.SelectFirst()
	elseif S.sel ~= G.pick then
		G.Select(G.pick)
	else
		return G.Buy()
	end
	if ns.RefreshWindow then ns.RefreshWindow() end
end

-- Buy > Groups is on screen (Ben, Dec 28: "Waiting for the crafting price check" while he wanted to buy a
-- find): the Profit side's rounds of continuous mode neither start nor go on; they do once you leave.
function G.OnScreen()
	local root = G.page and G.page.root
	return ns.ahOpen and root ~= nil and (root.IsVisible or root.IsShown)(root) == true
end

-- Every tick: a round under way ends and is due again at once when you leave the page. What you started
-- yourself (no continuous mode) goes on, but lets every query of this side by.
function ns.GroupsHold()
	if not ns.FeatureOn("buy") then return false end
	local crafting = db ~= nil and db.tab == "craft" and ns.ui ~= nil and ns.ui:IsShown() == true
	if not crafting and not G.OnScreen() then return false end
	if db and db.loop then
		local scan = ns.scan
		if ns.craft.active and not crafting then
			ns.StopCraftScan()
			scan.nextAt = GetTime()
		elseif scan.active then
			ns.StopScan()
			scan.nextAt = GetTime()
		end
	end
	return true
end

function G.ShowPage()
	if G.pickDue and G.pickDue == G.pick and not G.run and ns.ahOpen then G.Select(G.pick) end
	G.Refresh()
	-- the full scan is evaluated now, not before (Ben, Dec 27)
	if G.Scan then G.Scan.Check() end
end

-- Is this auction the row's item: the same variant and, where a group tells, still a fitting one.
local function Same(c, a)
	if c.de then return true end -- any of them gives the same materials
	local name = a.link and a.link:match("|h%[(.-)%]|h")
	if c.drilled then return name == c.name end
	if not name then return true end
	if name ~= c.name and c.key and (c.key.itemSuffix or 0) ~= 0 then return false end
	return not c.group or G.Matches(c.group, c.id, name, a.link) ~= false
end

-- The auction the button buys: the cheapest of others, of exactly this variant.
function G.PickFor(c)
	local S = ns.shop
	if not (S and S.sel == c) then return nil end
	for _, a in ipairs(S.listings or {}) do
		if (a.own or 0) == 0 and Same(c, a) then return a end
	end
	return nil
end

local function Reading()
	local S = ns.shop
	return S.loading or S.inflight == "listing" or (S.pending and S.pending.kind == "listing") and true or false
end

-- What GroupsMat.lua takes from the run above.
G.kit = { Stop = Stop, Outside = Outside, Done = Done, Running = Running, KeyID = KeyID, Reading = Reading,
	Start = Start, Finish = Finish, Uid = Uid, ByProfit = ByProfit, SuffixEntry = SuffixEntry, DemandKind = DemandKind } -- and GroupScan.lua

-- The rows the table shows for the group picked: the whole run it was part of, else its own.
function G.Rows(group)
	-- nothing ticked, one group or folder clicked: its own finds out of all
	local only = G.result and G.result.only
	if only then
		for _, g in ipairs(only) do
			if g == group then return only[2] and G.Union(only) or G.found[group] end
		end
		return G.found[group]
	end
	for _, g in ipairs(G.result and G.result.groups or {}) do
		if g == group then return G.result.list end
	end
	return G.found[group]
end

-- The finds of several groups, each item once.
function G.Union(groups)
	local list, taken = {}, {}
	for _, group in ipairs(groups) do
		for _, c in ipairs(G.found[group] or {}) do
			local uid = Uid(c)
			local at = taken[uid]
			if not at then
				list[#list + 1] = c
				taken[uid] = #list
			elseif not G.Passes(list[at]) and G.Passes(c) then
				list[at] = c -- another group's margins let it show
			end
		end
	end
	return list
end

-- Nothing is ticked and the list holds the finds of all groups (Ben, Dec 27: ticks only narrow it).
function G.Whole()
	local r = G.result
	return r ~= nil and r.all and not r.only or false
end

-- Out of all finds only those of these groups; nil: all again. False when the list is not that of all.
function G.Narrow(groups)
	local r = G.result
	if not r then return false end
	-- with ticks only the addon's own lists can be looked at alone, any other click ends that
	local own = groups and #groups == 1 and G.SCAN_ONLY[groups[1].virtual] and G.found[groups[1]] ~= nil
	if not (r.all or own) then
		r.only = nil
		return false
	end
	r.only = groups and groups[1] and groups or nil
	return true
end

-- Held back (Ben, Dec 28: 7 tries unsold and he bought two more): the reason, or nil. GroupLearn.lua G.Stock.
function G.Held(c) return G.Stock and G.Stock.Held(c) or nil end
-- A find to count and to announce.
function G.Counts(c) return G.Passes(c) and not G.Held(c) end
-- The selected find is held back since the purchase (you have enough now): on to the next. at: its place.
function G.Enough(c)
	if G.pick ~= c or G.byHand == c or not G.Held(c) then return false end
	local list, at = (G.View(G.sel)), nil
	for i, x in ipairs(list) do if x == c then at = i end end
	G.pick = nil
	G.AfterPick((G.View(G.sel)), at)
	return true
end

-- The column the rows are sorted by (db.groupSort); the most profit an hour when none was clicked (Ben,
-- Dec 28; before that what sells soonest).
function G.SortState()
	local s = db and db.groupSort
	if s then return s.key, s.desc and true or false end
	return "rate", true
end

local SORT = {
	name = function(c) return c.name:lower() end,
	level = function(c) return c.level end,
	price = function(_, now) return now end,
	group = function(c) return c.price end,
	below = function(c) return c.below or 0 end,
	rate = function(c, now)
		if c.de then return nil end -- its materials sell, not the item
		local profit = not c.mat and now and G.Profit(c, now) or c.mat and c.profit or nil
		return profit and (G.Learn and G.Learn.Rate(c, profit) or profit) or nil
	end,
	profit = function(c, now) return now and G.Profit(c, now) or nil end,
}

-- The rows the table shows: those that keep the margins, sorted; second: how many it hides; third: those
-- held back (G.Held), in the same order. The selected row keeps its place until G.Enough moves on.
function G.View(group)
	local memo = G.drawing -- one redraw asks for it several times
	if memo and memo[1] and memo.group == group then return memo[1], memo[2], memo[3] end
	local shown, hidden, held = G.ViewNow(group)
	if memo then memo.group, memo[1], memo[2], memo[3] = group, shown, hidden, held end
	return shown, hidden, held
end

function G.ViewNow(group)
	local shown, held, value, hidden = {}, {}, {}, 0
	local loop = G.loop.on
	local key, desc = G.SortState()
	local get = SORT[key] or SORT.profit
	-- by each row's own price (G.Check updates it): a purchase under way does not move the
	-- selected row, so the next one after it is the one below it
	for _, c in ipairs(group and G.Rows(group) or {}) do
		if G.Passes(c) then
			local list = G.Held(c) and not (c == G.pick and G.byHand ~= c) and held or shown
			list[#list + 1] = c
			value[c] = get(c, c.unit)
		else
			hidden = hidden + 1
		end
	end
	local function Before(x, y)
		local nx, ny = loop and G.IsNew(x), loop and G.IsNew(y)
		if nx ~= ny then return nx end -- new finds of continuous mode on top until clicked
		local wx, wy = x.group and x.group.virtual == "watch" or false, y.group and y.group.virtual == "watch" or false
		if wx ~= wy then return wx end -- then what you watch
		local a, b = value[x], value[y]
		if a ~= b then
			if a == nil or b == nil then return a ~= nil end
			if desc then return a > b end
			return a < b
		end
		if x.de and y.de and x.profit ~= y.profit then return x.profit > y.profit end
		return x.name < y.name
	end
	tsort(shown, Before)
	tsort(held, Before)
	return shown, hidden, held
end

-- A click on a column: the same one turns around, another starts as the other lists do.
function G.SortBy(key)
	local at, desc = G.SortState()
	if at == key then desc = not desc else desc = key ~= "name" and key ~= "price" and (key ~= "below" or G.sel ~= nil and G.IsMat(G.sel)) end
	db.groupSort = { key = key, desc = desc }
	db.groupSortAsc = nil
	if ns.RefreshWindow then ns.RefreshWindow() end
end

-- The tooltip of a find (Ben, Dec 28, canvas board "VF Groups: tooltip of a find"): what decides the purchase;
-- with Shift held how the price comes about and what you sold.
function G.TipFrame(c, sub)
	---@type table
	local lines = { G.Coloured(c.name, c.quality), shift = true }
	local function Pair(label, value, strong) lines[#lines + 1] = { label, value, strong = strong } end
	local function Gap() lines[#lines + 1] = " " end
	if sub then lines[#lines + 1] = "|cff9d9180" .. sub .. "|r" end
	if G.Stock then G.Stock.Lines(c, lines, Pair, Gap) end
	local shift = IsShiftKeyDown and IsShiftKeyDown() == true
	local function Foot()
		Gap()
		lines[#lines + 1] = "|cff9d9180" .. (shift and L["Click: open its auctions"] or L["Hold Shift: how the price comes about"]) .. "|r"
		return lines
	end
	return shift, Pair, Gap, Foot
end

function G.Tip(c)
	if c.de then return G.Own.DeTip(c) end
	if c.mat then return G.Mat.Tip(c) end
	local Money = ns.Money
	local now = G.Now(c)
	local shift, Pair, Gap, Foot = G.TipFrame(c, G.Why(c))
	if not shift then
		Pair(L["Buy now"], now and Money(now) or L["gone"])
		Pair(L["Sell for"], Money(c.price))
		if now then Pair(L["Profit"], ns.Gain(G.Profit(c, now)), true) end
		if c.twin then Pair(L["The same once more, %d× from"]:format(c.twins), Money(c.twin)) end
		Gap()
		Pair(L["Vendor pays"], Money(c.vendor))
		if G.Learn then Pair(L["Sells in"], G.Learn.Text(c, true)) end
		return Foot()
	end
	local plain = c.plain or c.ratio
	local by = ("%.1f"):format(plain)
	Pair(c.samples and L["Vendor price × %s, from %d items"]:format(by, c.samples) or L["Vendor price × %s"]:format(by), Money(floor(c.vendor * plain)))
	if G.Learn and c.learnt and c.learnt ~= 1 then
		Pair(G.Learn.FactorLabel(c.learnt, c.id, c.name), ("%s%d %%"):format(c.learnt < 1 and "−" or "+", floor(math.abs(c.learnt - 1) * 100 + 0.5)))
	end
	if c.grouped and c.grouped < c.full then
		local n = (c.below or 0) .. (c.more and "+" or "")
		Pair(n == "1" and L["1 cheaper auction of its kind"] or L["%s cheaper auctions of its kind"]:format(n),
			("−%d %%"):format(max(floor((1 - c.grouped / c.full) * 100 + 0.5), 1)))
	end
	local least, times = G.LeastProfit(c)
	if times > 1 then Pair(L["Minimum profit × %s, yours of this slot sell slowly"]:format(("%.1f"):format(times)), Money(least)) end
	if c.substitute then Pair(L["Similar: %s, lvl %d"]:format(c.substitute.name, c.substitute.level), Money(c.cap)) end
	if c.market then Pair(L["Its own lowest prices, %d days"]:format(c.marketDays), Money(c.market)) end
	if c.unsold then Pair(L["Yours ran out unsold at"], Money(c.unsold)) end
	if c.twin then Pair(L["The same once more, %d× from"]:format(c.twins), Money(c.twin)) end
	Pair(L["Sell for"], Money(c.price), true)
	Gap()
	Pair(L["5% cut and deposit"], "−" .. Money(c.price - floor(c.price * CUT) + (c.deposit or 0)))
	Pair(L["Better than the vendor from"], Money(c.floor or G.Floor(c.id, c.vendor)))
	if G.Learn then
		Gap()
		G.Learn.Lines(c, Pair)
	end
	return Foot()
end

local function MarginStatus()
	if not (G.sel and G.Rows(G.sel)) then return end
	local shown, hidden = G.View(G.sel)
	Status(L["%d shown, %d below the margin"]:format(#shown, hidden))
end

G.MarginStatus = MarginStatus

-- The field on the tab: percent below the group price, for every group.
function G.SetBelow(value)
	value = tonumber(value)
	if not value then return end
	db.groupBelow = Percent(value)
	if G.pick and G.pick.group and not G.Passes(G.pick, G.Now(G.pick)) then G.pick = nil end
	MarginStatus()
	if ns.RefreshWindow then ns.RefreshWindow() end
end

local function PlaceIn(list, c)
	for i, x in ipairs(list) do if x == c then return i end end
end

-- The row after a picked one that left the table (never bought).
local function Advance(shown, at)
	local after = at and (shown[at] or shown[at - 1])
	local page = G.page
	if after and page and page.root:IsShown() then G.Select(after) end
end
G.AfterPick = Advance

-- A row that is gone or used up: out of every list; the next one is selected (never bought).
function G.Drop(c, why)
	G.Recount()
	local at = PlaceIn((G.View(G.sel)), c)
	local lists = {}
	if G.result then lists[1] = G.result.list end
	for _, list in pairs(G.found) do lists[#lists + 1] = list end
	for _, list in ipairs(lists) do
		for i = #list, 1, -1 do
			if list[i] == c then tremove(list, i) end
		end
	end
	if G.pick ~= c then return end
	G.pick = nil
	Advance((G.View(G.sel)), at)
	Status(why or (c.mat and L["%s: nothing more to buy under the limit."] or L["%s: none left below the group price."]):format(c.name))
end

-- The fresh auctions against the selected row: its price, units and group price as they are now.
function G.Check(c)
	G.Recount()
	if c and c.mat then return G.Mat.Check(c) end
	local S = ns.shop
	if not (c and S and S.sel == c and G.pick == c and (c.full or c.de)) or Reading() then return end
	for id, b in pairs(G.bids) do
		if b.c == c then
			if GetTime() - b.at < 5 then return end
			G.bids[id] = nil
		end
	end
	if c.de then return G.Own.DeCheck(c) end
	-- the other items as the search found them, this one by its auctions as they are now
	local comps, first = {}, nil
	for _, x in ipairs(c.comps or {}) do
		if x.of ~= c.own then comps[#comps + 1] = x end
	end
	for _, a in ipairs(S.listings or {}) do
		if (a.own or 0) < (a.qty or 1) and Same(c, a) then
			if a.waitAt then return end
			first = first or a
			comps[#comps + 1] = { r = a.unit / c.vendor, n = a.qty - (a.own or 0), more = 0, of = c.own }
		end
	end
	tsort(comps, function(x, y) return x.r < y.r end)
	local price = G.Price(c.id, c.vendor, c.ratio, comps, c.own)
	local grouped = price
	local lowered = price < c.full and G.Under(comps, c.vendor, c.full, c.id) or nil
	if c.cap then price = min(price, c.cap) end
	if c.market then price = min(price, c.market) end
	if ns.ResalePrice then price = ns.ResalePrice(price, ns.HistoryKey(c.id, c.name), G.Floor(c.id, c.vendor)) end
	local twin, twins = G.fit.Twin(comps, c.vendor, c.own, price)
	if twin then price = twin end
	-- a find of the full scan: none of its auctions under this key, the item's next one is tried
	if not first and c.keys and c.keys[2] then
		tremove(c.keys, 1)
		c.key, c.drilled = c.keys[1], c.suffix and true or c.drilled
		return S.Open(c)
	end
	c.keys = nil
	if not first or first.unit >= price then
		return G.Drop(c, first and twin and L["%s: %d more of the same from %s on, yours would not sell for more."]:format(c.name, twins, ns.Money(twin)))
	end
	local at = PlaceIn((G.View(G.sel)), c)
	c.unit, c.price, c.lowered, c.comps, c.grouped = first.unit, price, lowered, comps, grouped
	c.below, c.more = G.Cheaper(comps, c.vendor, c.full, c.id)
	c.twin, c.twins = twin, twins
	c.profit = G.Profit(c, first.unit)
	if G.Passes(c) then
		G.Enough(c)
		return
	end
	-- still below the group price, but no longer by enough: hidden, the next one is selected
	G.pick = nil
	Advance((G.View(G.sel)), at)
	Status(twin and L["%s: %d more of the same from %s on, yours would not sell for more."]:format(c.name, twins, ns.Money(twin))
		or L["%s: now below the margin."]:format(c.name))
end

-- Search.lua: the auctions of an item were read.
function ns.OnListings(r)
	G.Check(r)
end

-- A confirmed purchase: a used up row goes.
function G.Bought(auctionID)
	local b = G.bids[auctionID]
	if not b then return end
	G.bids[auctionID] = nil
	Forget(b.c.key)
	b.c.qty = (b.c.qty or b.per) - b.per
	G.Check(b.c)
	if ns.RefreshWindow then ns.RefreshWindow() end
end

-- The price now once the auctions are read, else the one of the search; nil: none left.
function G.Now(c)
	local S = ns.shop
	if not (S and S.sel == c) or Reading() then return c.unit end
	if c.mat then return c.unit end
	local a = G.PickFor(c)
	return a and a.unit or nil
end

function G.ButtonState()
	local S, c = ns.shop, G.pick
	if not (S and c and S.sel == c) then
		if S and not G.run and G.result and G.result.scan and (G.View(G.sel))[1] then return L["Check price"], true end
		return L["Select an item"], false
	end
	if Reading() then return L["Searching …"], false end
	if c.mat then return G.Mat.ButtonState(c) end
	local a = G.PickFor(c)
	if not a then return L["None for sale"], false end
	if not c.commodity then S.pick = a end
	if S.buying ~= "quote" and S.buying ~= "confirming" then
		if c.de and a.unit >= c.price then return L["Now above what it brings"], false end
		if a.unit >= c.price then return L["Now above the group price"], false end
		if c.group and not G.Passes(c, a.unit) then return L["Below the margin"], false end
	end
	return S.ButtonState()
end

function G.Buy()
	local _, on = G.ButtonState()
	if not on then return end
	local c = G.pick
	if not c or ns.shop.sel ~= c then
		-- "Check price": the find's auctions are read first
		if c then G.Select(c) else G.SelectFirst() end
		return ns.RefreshWindow and ns.RefreshWindow()
	end
	G.LoopYield()
	G.LoopSeen(c)
	if c.mat then return ns.shop.Action() end
	local a = not c.commodity and G.PickFor(c)
	if a and a.auctionID then
		-- remembered for the confirmation; the bid itself may wait for your yes (far over usual)
		local bid = { c = c, per = a.per or a.qty or 1, at = GetTime() }
		G.bids[a.auctionID] = bid
		After(6, function()
			-- no confirmation: read the auctions again
			if G.bids[a.auctionID] == bid then
				G.bids[a.auctionID] = nil
				if G.pick == c and ns.ahOpen and not G.run then ns.shop.Open(c) end
			end
		end)
	end
	ns.shop.Action()
end

---------------------------------------------------------------------------
-- The text of a group, to share and import: VFG1:name=…;text=…;type=…;min=…;max=…;profit=…;pct=…
-- Read by pattern only, never run; anything unknown or out of range is refused.
---------------------------------------------------------------------------

local TAG, MAX_LEN, MAX_NAME, MAX_TEXT = "VFG1", 900, 80, 200
-- material groups: a tag of their own, so an older version says "please update"
local MAT_TAG, MAX_IDS = "VFG2", 100
G.MAX_IDS = MAX_IDS

local function Escape(v)
	return (tostring(v or ""):gsub("[%%;=|~%c]", function(ch) return ("%%%02X"):format(ch:byte()) end))
end

-- under: the set the text is part of; its name already tells the folder.
local function ExportMat(group, under)
	local parts = { "name=" .. Escape(group.name), "kind=mat" }
	if group.ids and group.ids[1] then parts[#parts + 1] = "ids=" .. table.concat(group.ids, ",") end
	local t = group.trade
	if t then parts[#parts + 1] = "trade=" .. t.classID .. (t.subClassID and ":" .. t.subClassID or "") end
	if group.pct then parts[#parts + 1] = "pct=" .. floor(group.pct) end
	if group.cap then parts[#parts + 1] = "cap=" .. floor(group.cap) end
	if group.units then parts[#parts + 1] = "units=" .. floor(group.units) end
	if (group.minVolume or 0) > 0 then parts[#parts + 1] = "minvol=" .. floor(group.minVolume) end
	if (tonumber(group.minProfit) or 0) > 0 then parts[#parts + 1] = "profit=" .. floor(group.minProfit) end
	if group.folder and group.folder ~= under then parts[#parts + 1] = "folder=" .. Escape(group.folder) end
	return MAT_TAG .. ":" .. table.concat(parts, ";")
end

function G.Export(group, under)
	if G.IsMat(group) then return ExportMat(group, under) end
	local parts = { "name=" .. Escape(group.name), "text=" .. Escape(group.text), "type=" .. Escape(group.type or "any"),
		"min=" .. floor(tonumber(group.min) or 0), "max=" .. floor(tonumber(group.max) or 0) }
	parts[#parts + 1] = "useful=" .. (group.useful == false and 0 or 1)
	if group.class then parts[#parts + 1] = "class=" .. group.class end
	if group.qmin then
		local hi = group.qmax or group.qmin
		parts[#parts + 1] = "q=" .. group.qmin .. (hi > group.qmin and "-" .. hi or "")
	end
	if (tonumber(group.minProfit) or 0) > 0 then parts[#parts + 1] = "profit=" .. floor(group.minProfit) end
	if group.pct then parts[#parts + 1] = "pct=" .. floor(group.pct) end
	if group.folder and group.folder ~= under then parts[#parts + 1] = "folder=" .. Escape(group.folder) end
	return TAG .. ":" .. table.concat(parts, ";")
end

function G.ValidType(key)
	if key == "any" or key == "weapon" or key == "1h" or key == "2h" or key == "ranged" or key == "armor" or key == "cloak" then
		return true
	end
	local kind, n = tostring(key):match("^([wa]):(%d%d?)$")
	n = tonumber(n)
	return kind ~= nil and n <= (kind == "w" and 20 or 11)
end

local KNOWN = { name = "text", text = "text", type = "type", min = 100, max = 100, profit = 999999999, pct = 99, useful = 1, class = "class",
	q = "quality", folder = "text" }

local MAT_KNOWN = { name = "text", kind = "kind", ids = "ids", trade = "trade", pct = 99, cap = 999999999,
	units = 999999, minvol = 999999999, profit = 999999999, folder = "text" }

local function ParseIds(text)
	local out, seen = {}, {}
	for part in (text .. ","):gmatch("(.-),") do
		local id = part:match("^%d+$") and tonumber(part)
		if not id or id < 1 or id > 9999999 or #out >= MAX_IDS then return nil end
		if not seen[id] then
			seen[id] = true
			out[#out + 1] = id
		end
	end
	return out
end

local function ParseTrade(text)
	local class, sub = text:match("^(%d%d?):(%d%d?)$")
	class = tonumber(class or text:match("^%d%d?$"))
	if not class then return nil end
	return { classID = class, subClassID = tonumber(sub) }
end

-- The values of a group text, or nil and why not.
function G.Parse(input)
	local bad = L["This is not a VendorFloor group."]
	if type(input) ~= "string" then return nil, bad end
	-- an edit box doubles every "|" pasted into it
	input = input:gsub("||", "|"):gsub("^%s+", ""):gsub("%s+$", "")
	if #input > MAX_LEN then return nil, bad end
	local tag, rest = input:match("^(VFG%d+):(.+)$")
	if not tag then return nil, bad end
	if tag ~= TAG and tag ~= MAT_TAG then return nil, L["This group comes from a newer VendorFloor: please update."] end
	local known = tag == MAT_TAG and MAT_KNOWN or KNOWN
	local v = {}
	for part in (rest .. ";"):gmatch("(.-);") do
		local k, value = part:match("^(%a+)=(.*)$")
		local rule = k and known[k]
		if not rule or v[k] ~= nil then return nil, bad end
		if value:gsub("%%%x%x", ""):find("%", 1, true) then return nil, bad end
		value = value:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
		if rule == "text" then
			-- the text may name alternatives with "|"; a name never holds one
			if #value > (k == "text" and MAX_TEXT or MAX_NAME) or value:find(k == "text" and "%c" or "[|%c]") then return nil, bad end
		elseif rule == "class" then
			if not CLASSES[value] then return nil, bad end
		elseif rule == "type" then
			if not G.ValidType(value) then return nil, bad end
		elseif rule == "quality" then
			local lo, hi = value:match("^([0-5])%-([0-5])$")
			lo = lo or value:match("^[0-5]$")
			if not lo or (hi and hi < lo) then return nil, bad end
			value = { tonumber(lo), tonumber(hi or lo) }
		elseif rule == "kind" then
			if value ~= "mat" then return nil, bad end
		elseif rule == "ids" then
			value = ParseIds(value)
			if not value then return nil, bad end
		elseif rule == "trade" then
			value = ParseTrade(value)
			if not value then return nil, bad end
		else
			local n = value:match("^%d+$") and tonumber(value)
			if not n or n > rule then return nil, bad end
			value = n
		end
		v[k] = value
	end
	if tag == MAT_TAG then
		if v.kind ~= "mat" or not (v.ids or v.trade) then return nil, bad end
		return { kind = "mat", name = v.name or "", ids = v.ids or {}, trade = v.trade, pct = v.pct,
			cap = (v.cap or 0) > 0 and v.cap or nil, units = (v.units or 0) > 0 and v.units or nil,
			minVolume = v.minvol, minProfit = v.profit or 0, folder = v.folder ~= "" and v.folder or nil }
	end
	if not v.type then return nil, bad end
	v.min, v.max = v.min or 0, v.max or 0
	if v.max > 0 and v.max < v.min then return nil, bad end
	return { name = v.name or "", text = v.text or "", type = v.type, min = v.min, max = v.max, minProfit = v.profit or 0,
		useful = v.useful ~= 0, class = v.class, pct = v.pct, qmin = v.q and v.q[1], qmax = v.q and v.q[2],
		folder = v.folder ~= "" and v.folder or nil }
end

function G.Import(input)
	if G.IsSet(input) then
		local set, why = G.ParseSet(input)
		if not set then
			Status(why)
			return nil, why
		end
		G.AskSet(set)
		return set
	end
	local values, err = G.Parse(input)
	if not values then
		Status(err)
		return nil, err
	end
	local group = G.Save(nil, values)
	Status(L["Group imported: %s."]:format(group.name))
	return group
end

---------------------------------------------------------------------------
-- A set of groups in one line, to share: VFGS1:name=…~<group>~<group>…, each group as in VFG1:
-- without the tag. One wrong group and the whole text is refused.
---------------------------------------------------------------------------

local SET_TAG, SET_MAX_LEN, SET_MAX = "VFGS1", 200000, 500
local MAT_SET_TAG = "VFGS2" -- a set with material groups

function G.ExportSet(groups, name)
	local parts, tag = { "name=" .. Escape(name or "") }, SET_TAG
	for _, group in ipairs(groups) do
		parts[#parts + 1] = G.Export(group, name):sub(#TAG + 2) -- both tags are as long
		if G.IsMat(group) then tag = MAT_SET_TAG end
	end
	return tag .. ":" .. table.concat(parts, "~")
end

function G.IsSet(input)
	return type(input) == "string" and input:match("^%s*VFGS%d+:") ~= nil
end

-- { name, groups = { values, ... } }, or nil and why not.
function G.ParseSet(input)
	local bad = L["This is not a VendorFloor group."]
	if type(input) ~= "string" then return nil, bad end
	-- forums wrap long lines
	input = input:gsub("[\r\n\t]", ""):gsub("||", "|"):gsub("^%s+", ""):gsub("%s+$", "")
	if #input > SET_MAX_LEN then return nil, bad end
	local tag, rest = input:match("^(VFGS%d+):(.+)$")
	if not tag then return nil, bad end
	if tag ~= SET_TAG and tag ~= MAT_SET_TAG then return nil, L["This group comes from a newer VendorFloor: please update."] end
	local set
	for part in (rest .. "~"):gmatch("(.-)~") do
		if not set then
			local name = part:match("^name=([^;]*)$")
			if not name or name:gsub("%%%x%x", ""):find("%", 1, true) then return nil, bad end
			name = name:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
			if #name > MAX_NAME or name:find("[|%c]") then return nil, bad end
			set = { name = name, groups = {} }
		else
			local mat = tag == MAT_SET_TAG and (";" .. part .. ";"):find(";kind=mat;", 1, true)
			local values = G.Parse((mat and MAT_TAG or TAG) .. ":" .. part)
			if not values or #set.groups >= SET_MAX then return nil, bad end
			-- the set's name is the folder of its groups, unless a group names its own
			if set.name ~= "" then values.folder = values.folder or set.name end
			set.groups[#set.groups + 1] = values
		end
	end
	if not (set and set.groups[1]) then return nil, bad end
	return set
end

local function Named(name)
	for _, group in ipairs(G.All()) do
		if group.name == name then return group end
	end
end

-- Adds the groups of a set; a name you already have is skipped. Returns the number added and the
-- skipped ones ({ group, values }), for G.ReplaceSet.
function G.AddSet(set)
	local added, skipped, seen, keep, folder = 0, {}, {}, G.sel, G.folderSel
	for _, values in ipairs(set.groups) do
		local name = values.name ~= "" and values.name or G.Describe(values)
		local have = Named(name)
		if not have then
			G.Save(nil, values)
			seen[name], added = true, added + 1
		elseif not seen[name] then
			seen[name] = true
			skipped[#skipped + 1] = { group = have, values = values }
		end
	end
	G.sel, G.folderSel = keep or G.sel, folder
	Status(L["Groups imported: %d, already there: %d."]:format(added, #skipped))
	if ns.RefreshWindow then ns.RefreshWindow() end
	return added, skipped
end

function G.ReplaceSet(skipped)
	local keep, folder = G.sel, G.folderSel
	for _, s in ipairs(skipped) do G.Save(s.group, s.values) end
	G.sel, G.folderSel = keep, folder
	Status(L["Groups replaced: %d."]:format(#skipped))
	if ns.RefreshWindow then ns.RefreshWindow() end
end

local function NameList(names)
	local shown = {}
	for i = 1, math.min(#names, 15) do shown[i] = names[i] end
	if #names > 15 then shown[#shown + 1] = L["and %d more"]:format(#names - 15) end
	return table.concat(shown, "\n")
end

local function Library() return _G.LibStub and _G.LibStub("BencepoUI-1.0", true) end

-- The question before a set is imported, and after it whether to replace what was there already.
function G.AskSet(set)
	local UI = Library()
	if not (UI and UI.Confirm) then return end
	local names = {}
	for i, values in ipairs(set.groups) do names[i] = values.name ~= "" and values.name or G.Describe(values) end
	UI:Confirm(ns.ui and ns.ui.T, {
		title = "VendorFloor", key = "groupSet", width = 440,
		text = L["%s: %d groups"]:format(set.name ~= "" and set.name or L["Groups"], #names) .. "\n\n" .. NameList(names),
		accept = L["Import all"],
		onAccept = function()
			local _, skipped = G.AddSet(set)
			if not skipped[1] then return end
			local have = {}
			for i, s in ipairs(skipped) do have[i] = s.group.name end
			UI:Confirm(ns.ui and ns.ui.T, {
				title = "VendorFloor", key = "groupReplace", width = 440,
				text = L["You already have these groups. Replace them with the imported ones?"] .. "\n\n" .. NameList(have),
				accept = L["Replace"], cancel = L["Keep mine"],
				onAccept = function() G.ReplaceSet(skipped) end,
			})
		end,
	})
end

-- The ticked groups as one text, all of them when none is ticked.
function G.AskExportSet()
	local UI = Library()
	local groups = G.Ticked(true)
	if not groups[1] then groups = G.All() end
	if not (groups[1] and UI and UI.Confirm and ns.ShowCopy) then return end
	local shared = groups[1].folder
	for _, group in ipairs(groups) do if group.folder ~= shared then shared = nil end end
	UI:Confirm(ns.ui and ns.ui.T, {
		title = "VendorFloor", key = "groupExport", width = 440,
		text = L["Export %d groups as one text. Name of the set:"]:format(#groups),
		edit = { default = shared or "" },
		accept = L["Export"],
		onAccept = function(_, name)
			name = G.CleanName(name)
			ns.ShowCopy(L["Export"] .. ": " .. (name ~= "" and name or L["Groups"]), G.ExportSet(groups, name),
				L["Ctrl+C copies the text. Others paste it under Buy > Groups > Import."])
		end,
	})
end

---------------------------------------------------------------------------
-- Creating and deleting
---------------------------------------------------------------------------

function G.Levels(group)
	local lo, hi = tonumber(group.min) or 0, tonumber(group.max) or 0
	if lo <= 0 and hi <= 0 then return L["any level"] end
	if hi <= 0 then return L["level %d and up"]:format(lo) end
	return L["level %d–%d"]:format(max(lo, 1), hi)
end

function G.ClassName(class)
	if not class then return L["Any class"] end
	local names = rawget(_G, "LOCALIZED_CLASS_NAMES_MALE")
	return type(names) == "table" and names[class] or (class:sub(1, 1) .. class:sub(2):lower())
end

local QUALITY = { [0] = L["Poor"], L["Common"], L["Uncommon"], L["Rare"], L["Epic"], L["Legendary"] }

function G.QualityLabel(lo, hi)
	if not lo then return L["Any quality"] end
	if not hi or hi <= lo then return QUALITY[lo] end
	return QUALITY[lo] .. "–" .. QUALITY[hi]
end

function G.Describe(group)
	if G.IsMat(group) then return G.Mat.Describe(group) end
	local text = G.TypeLabel(group.type)
	if group.class then text = G.ClassName(group.class) .. ": " .. text end
	if group.qmin then text = text .. " (" .. G.QualityLabel(group.qmin, group.qmax) .. ")" end
	if (group.text or "") ~= "" then text = text .. " \"" .. group.text:gsub("|", " / ") .. "\"" end
	return text .. ", " .. G.Levels(group)
end

---------------------------------------------------------------------------
-- Folders: a group's folder is a name (group.folder). A folder exists while a group is in it.
-- db.groupFolded[name]: closed in the list.
---------------------------------------------------------------------------

-- A folder name as typed: no "|" or control characters, at most MAX_NAME bytes (whole characters).
function G.CleanName(name)
	name = (name or ""):gsub("||", "|"):gsub("[|%c]", ""):gsub("^%s+", ""):gsub("%s+$", "")
	if #name > MAX_NAME then
		local at = MAX_NAME
		while at > 0 and (name:byte(at + 1) or 0) >= 128 and (name:byte(at + 1) or 0) < 192 do at = at - 1 end
		name = name:sub(1, at)
	end
	return name
end

function G.Folders()
	local out, seen = {}, {}
	for _, g in ipairs(G.All()) do
		if g.folder and not seen[g.folder] then
			seen[g.folder] = true
			out[#out + 1] = g.folder
		end
	end
	return out
end

function G.InFolder(name)
	local out = {}
	for _, g in ipairs(G.All()) do if g.folder == name then out[#out + 1] = g end end
	return out
end

-- Forgets what is kept about folders that are gone.
function G.PruneFolders()
	for name in pairs(db and db.groupFolded or {}) do
		if not G.InFolder(name)[1] then db.groupFolded[name] = nil end
	end
	if G.folderSel and not G.InFolder(G.folderSel)[1] then G.folderSel = nil end
end

function G.Folded(name) return db and db.groupFolded and db.groupFolded[name] or false end

function G.ToggleFolder(name)
	db.groupFolded = db.groupFolded or {}
	db.groupFolded[name] = not db.groupFolded[name] or nil
end

-- The group of a folder whose rows the table shows: one of the last run, else the first.
local function FolderView(name)
	local members = G.InFolder(name)
	for _, g in ipairs(members) do
		for _, searched in ipairs(G.result and G.result.groups or {}) do
			if g == searched then return g, true end
		end
	end
	return members[1], false
end

-- Selects a folder: the buttons above the table then act on it.
function G.SelectFolder(name)
	G.folderSel, G.pick = name, nil
	G.sel = FolderView(name) or G.sel
end

-- name nil or "": to the top level.
function G.MoveTo(group, name)
	name = G.CleanName(name)
	group.folder = name ~= "" and name or nil
	if group.folder and db.groupFolded then db.groupFolded[group.folder] = nil end
	G.PruneFolders()
	if ns.RefreshWindow then ns.RefreshWindow() end
end

-- A name that another folder has puts both together.
function G.RenameFolder(old, new)
	new = G.CleanName(new)
	if new == "" or new == old then return end
	local folded = G.Folded(old)
	for _, g in ipairs(G.InFolder(old)) do g.folder = new end
	if folded then db.groupFolded[new] = true end
	if G.folderSel == old then G.folderSel = new end
	G.PruneFolders()
	if ns.RefreshWindow then ns.RefreshWindow() end
end

-- withGroups: its groups are deleted; else they move to the top level.
function G.DeleteFolder(name, withGroups)
	if withGroups then
		G.DeleteMany(G.InFolder(name))
	else
		for _, g in ipairs(G.InFolder(name)) do g.folder = nil end
	end
	G.PruneFolders()
	if ns.RefreshWindow then ns.RefreshWindow() end
end

function G.TickFolder(name)
	local members, all = G.InFolder(name), true
	for _, g in ipairs(members) do if not g.ticked then all = false end end
	for _, g in ipairs(members) do g.ticked = not all or nil end
	G.TicksChanged()
end

-- Ticks or unticks a list of groups: a category, or a folder's groups in one.
function G.TickAll(list)
	local all = true
	for _, g in ipairs(list) do if not g.ticked then all = false end end
	for _, g in ipairs(list) do g.ticked = not all or nil end
	G.TicksChanged()
end

-- The list of a live search follows the ticks (Ben, Dec 29: cloaks stood in the list with only Weapons ticked,
-- both had been searched): the ticked ones among the groups searched, all of them again without a tick. The
-- list from the full scan does the same through G.Scan.Check.
function G.FollowTicks()
	local r = G.result
	if not r or r.scan or G.run then return end
	r.from = r.from or { groups = r.groups, list = r.list, all = r.all }
	local ticked, on, groups = G.Ticked(), {}, {}
	for _, g in ipairs(ticked) do on[g] = true end
	for _, g in ipairs(r.from.groups) do
		if not ticked[1] or on[g] then groups[#groups + 1] = g end
	end
	r.only, r.groups, r.all = nil, groups, not ticked[1] and r.from.all or false
	r.list = G.Union(groups)
	tsort(r.list, ByProfit)
	local at = groups[1] or ticked[1]
	local shown = false
	for _, g in ipairs(groups[1] and groups or ticked) do shown = shown or g == G.sel end
	if at and not (shown and not G.folderSel) then G.sel, G.folderSel = at, nil end
	local kept = false
	for _, c in ipairs(r.list) do kept = kept or c == G.pick end
	if not kept then
		G.pick = nil
		G.SelectFirst()
	end
end

function G.TicksChanged()
	G.FollowTicks()
	if ns.RefreshWindow then ns.RefreshWindow() end
	if G.Scan then G.Scan.Check() end
end

-- Categories are closed until you open one (db.groupCatOpen).
function G.CatOpen(key) return db and db.groupCatOpen and db.groupCatOpen[key] or false end

function G.ToggleCat(key)
	db.groupCatOpen = db.groupCatOpen or {}
	db.groupCatOpen[key] = not db.groupCatOpen[key] or nil
end

-- Closes or opens every category and every folder in them.
function G.FoldAll(close)
	db.groupCatOpen, db.groupFolded = {}, {}
	if close then
		for _, name in ipairs(G.Folders()) do db.groupFolded[name] = true end
	else
		for _, cat in ipairs(G.CATS) do
			if not G.SCAN_ONLY[cat.key] then db.groupCatOpen[cat.key] = true end
		end
	end
	if ns.RefreshWindow then ns.RefreshWindow() end
end

function G.ExportFolder(name)
	local groups = G.InFolder(name)
	if not (groups[1] and ns.ShowCopy) then return end
	ns.ShowCopy(L["Export"] .. ": " .. name, G.ExportSet(groups, name),
		L["Ctrl+C copies the text. Others paste it under Buy > Groups > Import."])
end

local function AskName(key, text, args, default, accept, fn)
	local UI = Library()
	if not (UI and UI.Confirm) then return end
	UI:Confirm(ns.ui and ns.ui.T, {
		title = "VendorFloor", key = key, width = 400, text = text, args = args,
		edit = { default = default, max = 60 },
		accept = accept,
		onAccept = function(_, name) fn(name) end,
	})
end

function G.AskRenameFolder(name)
	AskName("groupFolderName", L["New name of the folder %s:"], { name }, name, L["Rename"],
		function(new) G.RenameFolder(name, new) end)
end

function G.AskNewFolder(group)
	AskName("groupFolderNew", L["Name of the new folder for %s:"], { group.name }, "", L["Move to folder"],
		function(new)
			if G.CleanName(new) ~= "" then G.MoveTo(group, new) end
		end)
end

-- One question: the folder's groups go too, or move to the top level. Only the "Keep groups" button
-- keeps them: the x and Escape leave everything as it is. quick (Shift-click on the x): no question,
-- the folder goes with its groups.
function G.AskDeleteFolder(name, quick)
	local members = G.InFolder(name)
	if #members == 0 then return end
	if quick then return G.DeleteFolder(name, true) end
	local UI = Library()
	if not (UI and UI.Confirm) then return end
	local popup
	popup = UI:Confirm(ns.ui and ns.ui.T, {
		title = "VendorFloor", key = "groupFolderDelete", width = 400,
		text = L["Delete the folder %s? Groups in it: %d."], args = { name, #members },
		accept = L["Delete all"], cancel = L["Keep groups"],
		onAccept = function() G.DeleteFolder(name, true) end,
		onCancel = function()
			local keep = popup and popup.cancelButton
			if keep and keep.IsMouseOver and keep:IsMouseOver() then G.DeleteFolder(name, false) end
		end,
	})
end

local function Menu(anchor, fill)
	if MenuUtil and MenuUtil.CreateContextMenu then
		MenuUtil.CreateContextMenu(anchor, function(_, root) fill(root) end)
		return true
	end
	return false
end

-- Right-click on a group; without MenuUtil the edit window (it has the Folder field).
function G.GroupMenu(anchor, group)
	local shown = Menu(anchor, function(root)
		root:CreateTitle(group.name)
		local move = root:CreateButton(L["Move to folder"])
		for _, name in ipairs(G.Folders()) do
			if name ~= group.folder then move:CreateButton(name, function() G.MoveTo(group, name) end) end
		end
		move:CreateButton(L["New folder …"], function() G.AskNewFolder(group) end)
		if group.folder then root:CreateButton(L["Move to top"], function() G.MoveTo(group) end) end
		root:CreateButton(L["Edit"], function() G.Edit(group) end)
		root:CreateButton(L["Delete"], function() G.AskDelete(group) end)
	end)
	if not shown then G.Edit(group) end
end

function G.FolderMenu(anchor, name)
	local shown = Menu(anchor, function(root)
		root:CreateTitle(name)
		root:CreateButton(L["Rename"], function() G.AskRenameFolder(name) end)
		root:CreateButton(L["Export"], function() G.ExportFolder(name) end)
		root:CreateButton(L["Delete folder"], function() G.AskDeleteFolder(name) end)
	end)
	if not shown then G.AskRenameFolder(name) end
end

-- Saves a new group or the changes of one. A changed filter starts its samples again.
function G.Save(group, values)
	local new = not group
	group = group or { samples = {} }
	if values.kind == "mat" then
		G.found[group], G.pick, G.result = nil, nil, nil
		group.kind, group.samples = "mat", {}
		-- "none": a version without material groups matches no item with it
		group.text, group.type, group.min, group.max, group.class = "", "none", 0, 0, nil
		group.qmin, group.qmax = nil, nil
		group.ids, group.trade, group.pct, group.cap = values.ids, values.trade, values.pct, values.cap
		group.units, group.minVolume = values.units, values.minVolume
		group.minProfit = tonumber(values.minProfit) or 0
		if values.folder ~= nil then group.folder = values.folder ~= "" and values.folder or nil end
		group.name = values.name ~= "" and values.name or G.Describe(group)
		if new then G.All()[#G.All() + 1] = group end
		G.sel, G.folderSel = group, nil
		G.PruneFolders()
		if ns.RefreshWindow then ns.RefreshWindow() end
		return group
	end
	if G.IsMat(group) then
		group.kind, group.ids, group.trade, group.cap, group.units, group.minVolume = nil, nil, nil, nil, nil, nil
		group.samples = {}
	end
	local useful = values.useful ~= false
	if not new and (group.text ~= values.text or group.type ~= values.type or group.min ~= values.min or group.max ~= values.max
		or (group.useful ~= false) ~= useful or group.class ~= values.class
		or group.qmin ~= values.qmin or group.qmax ~= values.qmax) then
		group.samples = {}
	end
	G.found[group], G.pick, G.result = nil, nil, nil
	group.useful, group.class = useful, values.class
	group.qmin, group.qmax = values.qmin, values.qmin and values.qmax or nil
	group.minProfit = tonumber(values.minProfit) or 0
	-- nil: the folder stays; "": the top level
	if values.folder ~= nil then
		group.folder = values.folder ~= "" and values.folder or nil
	end
	group.pct = Percent(tonumber(values.pct))
	group.text, group.type, group.min, group.max = values.text, values.type, values.min, values.max
	group.name = values.name ~= "" and values.name or G.Describe(group)
	if new then G.All()[#G.All() + 1] = group end
	G.sel, G.folderSel = group, nil
	G.PruneFolders()
	if ns.RefreshWindow then ns.RefreshWindow() end
	return group
end

function G.DeleteMany(list)
	local gone = {}
	for _, g in ipairs(list) do gone[g] = true end
	local groups, any = G.All(), false
	for i = #groups, 1, -1 do
		local g = groups[i]
		if gone[g] then
			tremove(groups, i)
			G.found[g], any = nil, true
		end
	end
	if not any then return end
	if gone[G.sel] then G.sel = nil end
	G.PruneFolders()
	G.pick, G.result = nil, nil
	if G.run then
		G.run = nil
		ns.BuyAnswered()
	end
	if ns.RefreshWindow then ns.RefreshWindow() end
end

function G.Delete(group) G.DeleteMany({ group }) end

local editor

-- A two-digit percent box: small insets so both digits show, the "%" stands outside.
local function PercentBox(box)
	box:SetMaxLetters(2)
	box:SetTextInsets(4, 4, 0, 0)
	box:SetJustifyH("CENTER")
end

-- From its start: a box filled before it has a size can show its text scrolled away.
local function ShowNumber(box, value)
	box:SetText(tostring(value))
	if box.SetCursorPosition then box:SetCursorPosition(0) end
end

local function Field(w, y, label, box)
	local fs = w:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	fs:SetPoint("TOPLEFT", 18, y - 6 - w.dy)
	fs:SetWidth(108)
	fs:SetJustifyH("LEFT")
	ns.FitLine(fs, label)
	box:SetPoint("TOPLEFT", 130, y - w.dy)
end

local function PaintType()
	editor.typeBtn:SetText(G.TypeLabel(editor.type))
	editor.classBtn:SetText(G.ClassName(editor.class))
	editor.qBtn:SetText(G.QualityLabel(editor.qmin, editor.qmax))
end

-- the choices of the quality button (an imported range outside them is kept until another is picked)
local QUALITY_CHOICES = { {}, { 2, 2 }, { 3, 3 }, { 4, 4 }, { 2, 3 }, { 3, 4 }, { 2, 4 } }

local function PaintUseful()
	editor.useful:SetText(editor.usefulOn and L["Only useful combinations: on"] or L["Only useful combinations: off"])
end

-- "Gear | Materials" on top of both editors: the other one opens with the name and folder typed.
function G.KindSwitch(w, mat)
	local function Half(label, x, on)
		local b = ns.DialogButton(w, 100, 22)
		b:SetPoint("TOP", x, -34 - w.dy)
		b:SetText(on and ("|cffffd100" .. label .. "|r") or label)
		if on then
			if b.LockHighlight then b:LockHighlight() end
		else
			b:SetScript("OnClick", function()
				local carry = { name = w.name:GetText(), folder = w.folder:GetText() }
				w:Hide()
				if mat then G.Edit(w.group, carry, "gear") else G.Edit(w.group, carry, "mat") end
			end)
		end
		return b
	end
	return { gear = Half(L["Gear"], -51, not mat), mat = Half(L["Materials"], 51, mat) }
end

local function BuildEditor()
	local w = ns.DialogWindow("VendorFloorGroupFrame", 360, 440)
	w:SetPoint("CENTER", 0, 60)
	local Kit = ns.Kit
	w.switch = G.KindSwitch(w, false)
	w.dy = w.dy + 28 -- the fields below the switch
	w.name = Kit.Edit(w, 210)
	Field(w, -38, L["Name"], w.name)
	w.folder = Kit.Edit(w, 210)
	w.folder:SetMaxLetters(60)
	Field(w, -68, L["Folder"], w.folder)
	Kit.Tip(w.folder, L["Folder"], { L["Groups with the same folder name are listed together. Empty: top level."] })
	w.text = Kit.Edit(w, 210)
	Field(w, -98, L["Name contains"], w.text)
	w.typeBtn = ns.DialogButton(w, 210, 22)
	Field(w, -128, L["Type"], w.typeBtn)
	w.typeBtn:SetScript("OnClick", function(self)
		local types = G.Types()
		if MenuUtil and MenuUtil.CreateContextMenu then
			MenuUtil.CreateContextMenu(self, function(_, root)
				for _, t in ipairs(types) do
					root:CreateButton(t[2], function()
						editor.type = t[1]
						PaintType()
					end)
				end
			end)
			return
		end
		local at = 1
		for i, t in ipairs(types) do if t[1] == editor.type then at = i end end
		editor.type = types[at % #types + 1][1]
		PaintType()
	end)
	w.min = Kit.Edit(w, 60, true)
	Field(w, -158, L["Level from"], w.min)
	w.max = Kit.Edit(w, 60, true)
	w.max:SetPoint("LEFT", w.min, "RIGHT", 30, 0)
	local dash = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	dash:SetPoint("LEFT", w.min, "RIGHT", 10, 0)
	dash:SetText("–")
	w.profit = Kit.Edit(w, 210)
	Field(w, -188, L["Min. profit"], w.profit)
	w.pct = Kit.Edit(w, 50, true)
	PercentBox(w.pct)
	Field(w, -218, L["Min. below price"], w.pct)
	local sign = Kit.Text(w, {})
	sign:SetPoint("LEFT", w.pct, "RIGHT", 4, 0)
	sign:SetText("%")
	w.pctHint = Kit.Text(w, { color = ns.C.muted })
	w.pctHint:SetPoint("LEFT", sign, "RIGHT", 10, 0)
	w.pctHint:SetPoint("RIGHT", w, "RIGHT", -16, 0)
	w.classBtn = ns.DialogButton(w, 210, 22)
	Field(w, -248, L["Class"], w.classBtn)
	w.classBtn:SetScript("OnClick", function(self)
		local list = { "" } -- "": any class
		for _, c in ipairs(G.CLASSES) do list[#list + 1] = c end
		if MenuUtil and MenuUtil.CreateContextMenu then
			MenuUtil.CreateContextMenu(self, function(_, root)
				for _, c in ipairs(list) do
					root:CreateButton(G.ClassName(c ~= "" and c or nil), function()
						editor.class = c ~= "" and c or nil
						PaintType()
					end)
				end
			end)
			return
		end
		local at = 1
		for i, c in ipairs(list) do if c == (editor.class or "") then at = i end end
		local next = list[at % #list + 1]
		editor.class = next ~= "" and next or nil
		PaintType()
	end)
	w.qBtn = ns.DialogButton(w, 210, 22)
	Field(w, -278, L["Quality"], w.qBtn)
	w.qBtn:SetScript("OnClick", function(self)
		local function Take(c)
			editor.qmin, editor.qmax = c[1], c[2]
			PaintType()
		end
		if MenuUtil and MenuUtil.CreateContextMenu then
			MenuUtil.CreateContextMenu(self, function(_, root)
				for _, c in ipairs(QUALITY_CHOICES) do
					root:CreateButton(G.QualityLabel(c[1], c[2]), function() Take(c) end)
				end
			end)
			return
		end
		local at = 1
		for i, c in ipairs(QUALITY_CHOICES) do if c[1] == editor.qmin and c[2] == editor.qmax then at = i end end
		Take(QUALITY_CHOICES[at % #QUALITY_CHOICES + 1])
	end)
	w.useful = ns.DialogButton(w, 324, 22)
	w.useful:SetPoint("TOPLEFT", 18, -308 - w.dy)
	w.useful:SetScript("OnClick", function()
		editor.usefulOn = not editor.usefulOn
		PaintUseful()
	end)
	w.save = ns.DialogButton(w, 110, 24)
	w.save:SetPoint("BOTTOMRIGHT", -16, 16)
	w.save:SetText(L["Save group"])
	w.save:SetScript("OnClick", function()
		G.Save(editor.group, {
			name = (editor.name:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", ""),
			text = (editor.text:GetText() or ""):gsub("||", "|"):gsub("^%s+", ""):gsub("%s+$", ""),
			type = editor.type,
			min = tonumber(editor.min:GetText()) or 0,
			max = tonumber(editor.max:GetText()) or 0,
			minProfit = ns.ParseMoney(editor.profit:GetText() or "") or 0,
			pct = tonumber(editor.pct:GetText()),
			useful = editor.usefulOn,
			class = editor.class,
			qmin = editor.qmin,
			qmax = editor.qmax,
			folder = G.CleanName(editor.folder:GetText()),
		})
		local folder = G.sel and G.sel.folder
		if folder and db.groupFolded then db.groupFolded[folder] = nil end
		if ns.RefreshWindow then ns.RefreshWindow() end
		editor:Hide()
	end)
	w:Hide()
	return w
end

function G.Edit(group, carry, kind)
	if kind == "mat" or (not kind and G.IsMat(group)) then
		if editor then editor:Hide() end
		return G.Mat.Edit(group, carry)
	end
	if G.Mat.editor then G.Mat.editor:Hide() end
	editor = editor or BuildEditor()
	editor.group = group
	editor.title:SetText(group and L["Edit group"] or L["New search group"])
	editor.name:SetText(carry and carry.name or group and group.name or "")
	local folder = group and group.folder or not group and G.folderSel or ""
	editor.folder:SetText(carry and carry.folder or folder)
	editor.text:SetText(((group and group.text or ""):gsub("|", "||")))
	if G.IsMat(group) then group = nil end -- switched to gear: the gear fields start empty
	editor.class = group and group.class or nil
	editor.qmin, editor.qmax = group and group.qmin, group and group.qmax
	editor.type = group and group.type or "1h"
	editor.min:SetText(tostring(group and group.min or 1))
	editor.max:SetText(tostring(group and group.max or 10))
	editor.profit:SetText((group and group.minProfit or 0) > 0 and ns.PlainMoney(group.minProfit) or "")
	ShowNumber(editor.pct, group and group.pct and Percent(tonumber(group.pct)) or "")
	ns.FitLine(editor.pctHint, L["empty: %d %%"]:format(G.Below()))
	PaintType()
	editor.usefulOn = not (group and group.useful == false)
	PaintUseful()
	editor:Show()
end

function G.AskDelete(group)
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (group and UI and UI.Confirm) then return end
	UI:Confirm(ns.ui and ns.ui.T, {
		title = "VendorFloor", key = "groupDelete",
		text = L["Delete the search group %s?"], args = { group.name },
		accept = L["Delete group"],
		onAccept = function() G.Delete(group) end,
	})
end

-- The ticked groups ("n ticked" above the footer): one question.
function G.AskDeleteTicked()
	local UI = Library()
	local list = G.Ticked(true)
	if not (list[1] and UI and UI.Confirm) then return end
	local names = {}
	for i, g in ipairs(list) do
		if i > 10 then names[#names + 1] = "…" break end
		names[#names + 1] = g.name
	end
	UI:Confirm(ns.ui and ns.ui.T, {
		title = "VendorFloor", key = "groupDeleteTicked", width = 400,
		text = L["Delete the ticked search groups (%d)? %s"], args = { #list, table.concat(names, ", ") },
		accept = L["Delete"],
		onAccept = function() G.DeleteMany(list) end,
	})
end

-- "Delete all": always asks (Shift does not skip), and offers the export of everything first.
local wipeWin
function G.AskDeleteAll()
	local n = #G.All()
	if n == 0 or not ns.DialogWindow then return end
	if not wipeWin then
		wipeWin = ns.DialogWindow("VendorFloorGroupWipe", 440, 150)
		wipeWin:SetPoint("CENTER", UIParent, "CENTER", 0, 100)
		wipeWin:SetToplevel(true)
		wipeWin.text = wipeWin:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		wipeWin.text:SetPoint("TOPLEFT", 20, -44 - wipeWin.dy)
		wipeWin.text:SetWidth(400)
		wipeWin.text:SetJustifyH("CENTER")
		wipeWin.text:SetWordWrap(true)
		local function B(label, x, onClick)
			local b = ns.DialogButton(wipeWin, 130, 24)
			b:SetPoint("BOTTOMLEFT", x, 16)
			b:SetText(label)
			b:SetScript("OnClick", onClick)
			local fs = b.GetFontString and b:GetFontString()
			if fs then
				fs:SetWidth(122)
				ns.Kit.Fit(fs, label)
			end
			return b
		end
		wipeWin.export = B(L["Export first"], 17, function()
			wipeWin:Hide()
			if ns.ShowCopy then
				ns.ShowCopy(L["Export set"], G.ExportSet(G.All(), ""),
					L["Ctrl+C copies the text. Others paste it under Buy > Groups > Import."])
			end
		end)
		wipeWin.cancel = B(rawget(_G, "CANCEL") or "Cancel", 155, function() wipeWin:Hide() end)
		wipeWin.ok = B("|cffff6b5e" .. L["Delete all"] .. "|r", 293, function()
			wipeWin:Hide()
			G.DeleteMany({ unpack(G.All()) })
		end)
	end
	wipeWin.title:SetText(L["Delete all"])
	wipeWin.text:SetText(L["Delete all search groups (%d, folders: %d)? This cannot be undone."]:format(n, #G.Folders()))
	wipeWin:Show()
	return wipeWin
end

function G.AskImport()
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (UI and UI.Confirm) then return end
	UI:Confirm(ns.ui and ns.ui.T, {
		title = "VendorFloor", key = "groupImport", width = 440,
		text = L["Paste a group or a set of groups (VFG1:, VFG2:, VFGS1: or VFGS2:)."],
		edit = { default = "" },
		accept = L["Import"],
		onAccept = function(_, text) G.Import(text) end,
	})
end

---------------------------------------------------------------------------
-- The tab (Buy > Groups)
---------------------------------------------------------------------------

local page

local function Button(parent, w, text, onClick, style)
	local b = ns.FlatButton(parent, w, 24, style)
	b:SetText(text)
	if ns.FitButton then ns.FitButton(b, w) end
	b:SetScript("OnClick", onClick)
	return b
end

-- A button under the group list: it keeps its width, a long text gets a smaller font.
local function Label(b, text)
	b:SetText(text)
	local fs = b.GetFontString and b:GetFontString()
	if fs then
		fs:SetWidth(b.width - 8)
		ns.Kit.Fit(fs, text, 7)
	end
end

local function Fixed(parent, w, text, onClick)
	local b = ns.FlatButton(parent, w, 24)
	b.width = w
	Label(b, text)
	b:SetScript("OnClick", onClick)
	return b
end

local LIST_W = 270

local function Build(parent)
	local Kit, C = ns.Kit, ns.C
	local root = CreateFrame("Frame", nil, parent)
	root:SetPoint("TOPLEFT", 16, -12)
	root:SetPoint("BOTTOMRIGHT", -16, 8)
	page = { root = root }

	local list = ns.GroupList(root)
	list:SetPoint("TOPLEFT", 0, 0)
	list:SetPoint("BOTTOMLEFT", 0, 66)
	list:SetWidth(LIST_W)
	list.fixedWidth = LIST_W
	list:SetEmpty(L["No search group yet."])
	page.list = list
	-- the footer: new, import, delete all; above it the export of everything, or what is ticked
	page.new = Fixed(root, 98, L["+ New group"], function() G.Edit(nil) end)
	page.new:SetPoint("BOTTOMLEFT", 0, 6)
	page.import = Fixed(root, 76, L["Import"], G.AskImport)
	page.import:SetPoint("BOTTOMLEFT", 104, 6)
	page.delAll = Fixed(root, 84, L["Delete all (%d)"]:format(0), G.AskDeleteAll)
	page.delAll:SetPoint("BOTTOMLEFT", 186, 6)
	page.ticked = Kit.Text(root, { color = C.gold })
	page.ticked:SetPoint("BOTTOMLEFT", 2, 42)
	page.ticked:SetWidth(70)
	page.exportAll = Fixed(root, LIST_W, L["Export set"], G.AskExportSet)
	page.exportAll:SetPoint("BOTTOMLEFT", 0, 36)
	page.exportSet = Fixed(root, 94, L["Export set"], G.AskExportSet)
	page.exportSet:SetPoint("BOTTOMLEFT", 76, 36)
	page.delTicked = Fixed(root, 94, L["Delete (%d)"]:format(0), G.AskDeleteTicked)
	page.delTicked:SetPoint("BOTTOMLEFT", 176, 36)
	for _, b in ipairs({ page.exportAll, page.exportSet }) do
		Kit.Tip(b, L["Export set"], { L["The ticked groups as one text, all of them when none is ticked."] })
	end

	page.del = Button(root, 80, L["Delete"], function()
		if G.folderSel then G.AskDeleteFolder(G.folderSel) else G.AskDelete(G.sel) end
	end)
	page.del:SetPoint("TOPRIGHT", 0, 0)
	page.export = Button(root, 80, L["Export"], function()
		if G.folderSel then
			G.ExportFolder(G.folderSel)
		elseif G.sel and ns.ShowCopy then ns.ShowCopy(L["Export"] .. ": " .. G.sel.name, G.Export(G.sel)) end
	end)
	page.export:SetPoint("RIGHT", page.del, "LEFT", -6, 0)
	page.edit = Button(root, 80, L["Edit"], function()
		if G.folderSel then G.AskRenameFolder(G.folderSel) elseif G.sel then G.Edit(G.sel) end
	end)
	page.edit:SetPoint("RIGHT", page.export, "LEFT", -6, 0)
	page.title = Kit.Text(root, { template = "GameFontNormal" })
	page.title:SetPoint("TOPLEFT", list, "TOPRIGHT", 12, -5)
	page.title:SetPoint("RIGHT", page.edit, "LEFT", -8, 0)
	page.info = Kit.Text(root, { color = C.muted })
	page.info:SetPoint("TOPLEFT", list, "TOPRIGHT", 12, -30)
	page.info:SetPoint("RIGHT", root, "RIGHT", 0, 0)

	page.items = Kit.Table(root, {
		{ title = L["Item"], sort = "name" },
		{ title = L["Price"], width = 74, justify = "RIGHT", sort = "price" },
		{ title = L["Cheaper"], width = 64, justify = "RIGHT", sort = "below" },
		{ title = L["Profit"], width = 74, justify = "RIGHT", sort = "profit" },
		{ title = L["Per hour"], width = 82, justify = "RIGHT", sort = "rate" },
	}, 34) -- the suffix on a second line under the item's name (Ben, Dec 26, sketch "VF Groups finds" B)
	page.items.onSort = G.SortBy
	page.items.zebra = true
	page.items:SetPoint("TOPLEFT", list, "TOPRIGHT", 12, -48)
	page.items:SetPoint("BOTTOMRIGHT", 0, 84)
	-- material finds have their own columns, with two lines about the picked one below
	page.mats = Kit.Table(root, {
		{ title = L["Item"], sort = "name" },
		{ title = L["Units"], width = 48, justify = "RIGHT", sort = "below" },
		{ title = L["Price / unit"], width = 72, justify = "RIGHT", sort = "price" },
		{ title = L["Value / unit"], width = 72, justify = "RIGHT", sort = "group" },
		{ title = L["Profit"], width = 74, justify = "RIGHT", sort = "profit" },
		{ title = L["Per hour"], width = 82, justify = "RIGHT", sort = "rate" },
	}, 34)
	page.mats.onSort = G.SortBy
	page.mats.zebra = true
	page.mats:SetPoint("TOPLEFT", list, "TOPRIGHT", 12, -48)
	page.mats:SetPoint("BOTTOMRIGHT", 0, 114)
	page.mats:Hide()
	-- gear to disenchant, on its own: what the materials bring, and its one minimum in place of the margins
	page.de = Kit.Table(root, {
		{ title = L["Item"], sort = "name" },
		{ title = L["Price"], width = 84, justify = "RIGHT", sort = "price" },
		{ title = L["Materials"], width = 84, justify = "RIGHT", sort = "group" },
		{ title = L["Profit"], width = 84, justify = "RIGHT", sort = "profit" },
	}, 34)
	page.de.onSort = G.SortBy
	page.de.zebra = true
	page.de:SetPoint("TOPLEFT", list, "TOPRIGHT", 12, -48)
	page.de:SetPoint("BOTTOMRIGHT", 0, 84)
	page.de:Hide()
	page.deMin = { Kit.Text(root, {}), ns.MinBox(root, "unit", "de", 64), Kit.Text(root, { color = C.muted }) }
	page.deMin[1]:SetText(L["Min. profit each"])
	page.deMin[1]:SetPoint("LEFT", list, "BOTTOMRIGHT", 12, -48)
	page.deMin[2]:SetPoint("LEFT", page.deMin[1], "RIGHT", 6, 0)
	page.deMin[3]:SetText(L["and at least %d %%, it is an estimate"]:format(ns.DE_MARGIN))
	page.deMin[3]:SetPoint("LEFT", page.deMin[2], "RIGHT", 8, 0)
	for _, w in ipairs(page.deMin) do w:Hide() end
	page.detail = {}
	for i, y in ipairs({ 98, 84 }) do
		local fs = Kit.Text(root, { color = i == 2 and C.muted or nil })
		fs:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 12, y - 66)
		fs:SetPoint("RIGHT", root, "RIGHT", 0, 0)
		page.detail[i] = fs
	end

	page.buy = Button(root, 190, L["Select an item"], function() G.Buy() end, "primary")
	page.buy:SetPoint("BOTTOMRIGHT", 0, 36)
	page.search = Button(root, 150, L["Search group"], function()
		local groups = G.Chosen()
		if groups[1] then G.Search(groups) end
	end)
	page.search:SetPoint("RIGHT", page.buy, "LEFT", -8, 0)
	page.loop = Kit.Switch(root, L["Continuous"], function() return G.loop.on end, function(v)
		G.SetContinuous(v)
		ns.RefreshWindow()
	end, { L["Searches the ticked groups again and again. New finds play the find sound and stay on top until clicked. Nothing is bought without your click."] }, 130)
	page.loop:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 12, -29)
	-- the margins (Ben, Dec 27): one row under the buttons. They count for every group; a group's own
	-- value when it is higher.
	page.margins = {}
	local function Margin(icon, label, unit, letters, get, set, tip)
		local m = { icon = root:CreateTexture(nil, "ARTWORK"), label = Kit.Text(root, {}), unit = Kit.Text(root, { color = C.muted }),
			box = Kit.Edit(root, 38, true), get = get, text = label }
		m.icon:SetTexture("Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\" .. icon)
		m.icon:SetSize(13, 13)
		m.icon:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
		m.unit:SetText(unit)
		PercentBox(m.box)
		m.box:SetMaxLetters(letters)
		m.box:SetScript("OnTextChanged", function(self, user) if user then set(self:GetText()) end end)
		m.box:SetScript("OnEnterPressed", m.box.ClearFocus)
		m.box:HookScript("OnEditFocusLost", function(self) ShowNumber(self, get()) end)
		Kit.Tip(m.box, label, { tip, L["A group's own value counts when it is higher."] })
		page.margins[#page.margins + 1] = m
		return m.box
	end
	page.profit = Margin("coin", L["Min. profit"], ns.SILVER or "s", 4, function() return floor((db.groupMinProfit or 0) / 100) end,
		G.SetMinProfit, L["In silver, after the cut and the deposit. Finds with less are left out; for materials the whole find counts."])
	page.below = Margin("shirt", L["Gear below"], "%", 2, G.Below, G.SetBelow,
		L["Weapons, armour and jewelry less than this far below the group price are left out."])
	page.matBelow = Margin("layers", L["Materials below"], "%", 2, function() return G.Mat and G.Mat.Below() or 0 end,
		function(v) G.Mat.SetBelow(v) end,
		L["Units less than this far below the market value are not bought."])
	-- spread over the room right of the list; too narrow: without the icons, then smaller (never cut)
	function page:PlaceMargins()
		local room = self.items:GetWidth() or 0
		if room <= 0 then return end
		local font = GameFontHighlightSmall and GameFontHighlightSmall:GetFont()
		local size, icons, used = 12, true, 0
		local function Measure()
			used = 0
			for _, m in ipairs(self.margins) do
				if font then
					m.label:SetFont(font, size, "")
					m.unit:SetFont(font, size, "")
				end
				m.label:SetText(m.text)
				m.w = (icons and 17 or 0) + (m.label:GetStringWidth() or 0) + 5 + 38 + 3 + (m.unit:GetStringWidth() or 0)
				used = used + m.w
			end
			return used + 16 <= room
		end
		if not Measure() then
			icons = false
			while not Measure() and size > 8 do size = size - 1 end
		end
		local gap, x = max((room - used) / (#self.margins - 1), 8), 0
		for _, m in ipairs(self.margins) do
			m.icon:SetShown(icons)
			m.icon:ClearAllPoints()
			m.icon:SetPoint("LEFT", list, "BOTTOMRIGHT", 12 + x, -48)
			m.label:ClearAllPoints()
			m.label:SetPoint("LEFT", list, "BOTTOMRIGHT", 12 + x + (icons and 17 or 0), -48)
			m.box:ClearAllPoints()
			m.box:SetPoint("LEFT", m.label, "RIGHT", 5, 0)
			m.unit:ClearAllPoints()
			m.unit:SetPoint("LEFT", m.box, "RIGHT", 3, 0)
			x = x + m.w + gap
		end
	end
	page.status = Kit.Text(root, {})
	page.status:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 12, -2)
	page.status:SetPoint("RIGHT", root, "RIGHT", 0, 0)
	G.page = page
	root:SetScript("OnShow", G.Refresh)
	G.Refresh()
	return root
end

-- own: without the addon's own two (to export or delete)
function G.Ticked(own)
	local out = {}
	for _, g in ipairs(own and G.All() or G.Every()) do if g.ticked then out[#out + 1] = g end end
	return out
end

-- The groups a full scan is evaluated for: the ticked ones, all of them when none is ticked.
function G.Wanted()
	local ticked = G.Ticked()
	if ticked[1] then return ticked end
	return G.Every() -- a copy: the list changes with every new group
end

-- The name in its item quality's colour.
G.Coloured = ns.Coloured

-- A group as the compact list shows it: its one suffix as a chip ("Tiger"), the name without that
-- word and without its own level range (the level column has it).
function G.ShortName(group)
	local name, suffix = group.name or "", nil
	local function Cut(word)
		local at, to = name:lower():find(word:lower(), 1, true)
		if at then name = name:sub(1, at - 1) .. name:sub(to + 1) end
		return at ~= nil
	end
	local texts = G.Texts(group.text)
	if #texts == 1 then
		local word = texts[1]:match("^of the (.+)$") or texts[1]:match("^of (.+)$")
		if word then
			suffix = word:gsub("(%a)([%w']*)", function(x, y) return x:upper() .. y end)
			if not Cut(texts[1]) then Cut(word) end
		end
	end
	local lo, hi = tonumber(group.min) or 0, tonumber(group.max) or 0
	if hi > 0 then
		local from = max(lo, 1)
		if not Cut(from .. "-" .. hi) then Cut(from .. "–" .. hi) end
	end
	name = name:gsub("%s+", " "):gsub("^[%s%-:]+", ""):gsub("[%s%-:]+$", "")
	if name == "" then name = group.name or "" end
	return name, suffix
end

local function LevelText(group)
	local lo, hi = tonumber(group.min) or 0, tonumber(group.max) or 0
	if hi > 0 then return max(lo, 1) .. "–" .. hi end
	return lo > 0 and (lo .. "+") or ""
end

-- The class filter chips of the compact list (G.filter: nil all, "finds", or a class), with
-- db.groupClassChips only.
local function Chips(groups, hasFinds)
	local have = {}
	for _, g in ipairs(groups) do
		if g.class then have[g.class] = true end
		have[G.IsMat(g) and "mat" or "gear"] = true
	end
	if G.filter and G.filter ~= "finds" and not have[G.filter] then G.filter = nil end
	local chips = {}
	local function Chip(text, key, color)
		chips[#chips + 1] = { text = text, on = G.filter == key, color = color, onClick = function()
			G.filter = key
			page.list.offset = 0
			ns.RefreshWindow()
		end }
	end
	if not groups[1] then return chips end
	Chip(L["All"], nil)
	if hasFinds or G.filter == "finds" then Chip(L["With finds"], "finds") end
	if have.mat and have.gear then
		Chip(L["Materials"], "mat")
		Chip(L["Gear"], "gear")
	end
	local colors = rawget(_G, "RAID_CLASS_COLORS")
	for _, class in ipairs(G.CLASSES) do
		if have[class] then
			local c = type(colors) == "table" and colors[class]
			Chip(G.ClassName(class), class, c and { c.r, c.g, c.b })
		end
	end
	return chips
end

-- The finds of a group that count, as item ids (Uid): kept for a second, or until a price, a purchase or a
-- margin changes them (G.Recount).
G.counting = {}
function G.Recount() G.counting = {} end
function G.Counting(g)
	local list = G.found[g]
	if not list then return nil end
	local sig = tostring(db.groupMinProfit) .. "|" .. tostring(db.groupBelow) .. "|" .. tostring(g.minProfit) .. "|" .. tostring(g.pct)
		.. "|" .. tostring(db.deMinProfit)
	local e = G.counting[g]
	if e and e.list == list and e.size == #list and e.sig == sig and GetTime() - e.at < 1 then return e.ids end
	local ids = {}
	for _, c in ipairs(list) do if G.Counts(c) then ids[#ids + 1] = Uid(c) end end
	G.counting[g] = { list = list, size = #list, sig = sig, at = GetTime(), ids = ids }
	return ids
end

function G.Refresh()
	if not page then return end
	G.drawing = {}
	local ok, err = pcall(G.Draw)
	G.drawing = nil
	if not ok then error(err, 0) end
end

function G.Draw()
	local Kit = ns.Kit
	local groups = G.Every()
	local found = false
	for _, g in ipairs(groups) do if g == G.sel then found = true end end
	if not found then G.sel = G.All()[1] or groups[1] end
	G.PruneFolders()
	local inResult = false
	if G.folderSel then G.sel, inResult = FolderView(G.folderSel) end
	local rows, placed = {}, {}
	local function Count(list)
		local n
		for _, g in ipairs(list) do
			local ids = G.Counting(g)
			if ids then n = (n or 0) + #ids end
		end
		return n
	end
	local function Finds(list)
		local n = Count(list)
		return n and tostring(n) or "–"
	end
	local function IsNew(g)
		if not G.loop.on then return false end
		for _, c in ipairs(G.found[g] or {}) do if G.IsNew(c) and G.Counts(c) then return true end end
		return false
	end
	local hasFinds = (Count(groups) or 0) > 0
	local compact = db.groupLook ~= "classic"
	if not db.groupClassChips then G.filter = nil end
	local chips = compact and db.groupClassChips and Chips(groups, hasFinds) or {}
	local filter = compact and G.filter or nil
	local function Shown(g)
		if not filter then return true end
		if filter == "finds" then return (Count({ g }) or 0) > 0 end
		if filter == "mat" then return G.IsMat(g) end
		if filter == "gear" then return not G.IsMat(g) end
		return g.class == filter
	end
	local function GroupRow(g, indent)
		if not Shown(g) then return end
		local short, suffix = G.ShortName(g)
		local mat = G.IsMat(g)
		rows[#rows + 1] = { cells = { g.name, Finds({ g }), "" }, indent = indent, mat = mat,
			class = g.class, short = short, suffix = suffix, count = Count({ g }), new = IsNew(g),
			levels = mat and G.Mat.ListText(g) or LevelText(g),
			button = { check = g.ticked and true or false,
				tip = { L["Search together"], L["Tick several groups to search them in one run."] },
				onClick = function() g.ticked = not g.ticked or nil G.TicksChanged() end },
			del = { tip = { L["Delete"], L["Shift-click: without asking."] },
				onClick = function()
					if IsShiftKeyDown and IsShiftKeyDown() then G.Delete(g) else G.AskDelete(g) end
				end },
			selected = g == G.sel and not G.folderSel and not G.Whole(),
			onClick = function(_, button)
				-- out of all finds: the first click shows this group's, the second all again
				local again = button ~= "RightButton" and G.result and G.result.only and g == G.sel and not G.folderSel
				G.Narrow(not again and { g } or nil)
				G.sel, G.pick, G.folderSel = g, nil, nil
				if button ~= "RightButton" and not G.run and ns.ahOpen then G.SelectFirst() end
				ns.RefreshWindow()
				if button == "RightButton" then G.GroupMenu(page.list, g) end
			end,
			tip = function() return { g.name, G.Describe(g), L["Right-click: move to a folder, edit or delete."] } end }
	end
	-- a category's groups, once it is open; a folder shows with its groups of this category
	local function Members(list)
		wipe(placed)
		for _, g in ipairs(list) do
			local name = g.folder
			if not name then
				GroupRow(g, 12)
			elseif not placed[name] then
				placed[name] = true
				local members, ticked, shown = {}, 0, false
				for _, m in ipairs(list) do
					if m.folder == name then
						members[#members + 1] = m
						if m.ticked then ticked = ticked + 1 end
						shown = shown or Shown(m)
					end
				end
				local check = ticked == #members ---@type boolean|string
				if not check and ticked > 0 then check = "partial" end
				if shown then
					rows[#rows + 1] = { cells = { ("%s (%d)"):format(name, #members), Finds(members), "" }, indent = 12,
						folder = name, label = name, open = not G.Folded(name),
						button = { check = check,
							tip = { L["Search together"], L["Ticks or unticks all groups in this folder."] },
							onClick = function() G.TickAll(members) end },
						del = { tip = { L["Delete folder"], L["Shift-click: the folder and its groups, without asking."] },
							onClick = function() G.AskDeleteFolder(name, IsShiftKeyDown and IsShiftKeyDown()) end },
						selected = G.folderSel == name,
						onClick = function(_, button)
							if button ~= "RightButton" then G.ToggleFolder(name) end
							if button ~= "RightButton" and G.folderSel == name and G.result and G.result.only then
								G.Narrow(nil)
								G.folderSel, G.pick = nil, nil
							else
								G.Narrow(G.InFolder(name))
								G.SelectFolder(name)
							end
							if button ~= "RightButton" and not G.run and ns.ahOpen then G.SelectFirst() end
							ns.RefreshWindow()
							if button == "RightButton" then G.FolderMenu(page.list, name) end
						end,
						tip = function()
							return { name, L["Click: open or close the folder."], L["Right-click: rename, export or delete."] }
						end }
					if not G.Folded(name) then
						for _, m in ipairs(members) do GroupRow(m, 22) end
					end
				end
			end
		end
	end
	-- out of all finds only those of one group; the second click all again
	local function ShowOnly(g)
		local again = G.result and G.result.only and g == G.sel and not G.folderSel
		G.Narrow(not again and { g } or nil)
		G.sel, G.pick, G.folderSel = g, nil, nil
		if not G.run and ns.ahOpen then G.SelectFirst() end
		ns.RefreshWindow()
	end
	-- the watched items with limit and price now, and the line to add one
	local function WatchRows()
		rows[#rows + 1] = { item = { L["Item"], L["Limit"], L["Now"] }, head = true }
		local items = {}
		for _, id in ipairs(G.Own.watch.ids) do
			items[#items + 1] = { id = id, name = GetItemInfo(id) or db.wishlist[id].name or "item:" .. id }
		end
		tsort(items, function(x, y) return x.name < y.name end)
		for _, x in ipairs(items) do
			local want = db.wishlist[x.id]
			local now, hit = G.Own.Now(x.id)
			rows[#rows + 1] = { item = { x.name, Kit.Money(want.max), now and Kit.Money(now) or "–" }, hit = hit,
				del = { tip = { L["Remove from the watchlist"] }, onClick = function() ns.WishRemove(x.id) end },
				onClick = function()
					for _, c in ipairs(G.found[G.Own.watch] or {}) do
						if c.id == x.id then
							G.Select(c)
							return ns.RefreshWindow()
						end
					end
					ns.WishPrefill(x.id, want.max)
				end,
				tip = function()
					local lines = { x.name, L["Your limit: %s per unit"]:format(ns.Money(want.max)) }
					if (want.qty or 0) > 0 then lines[#lines + 1] = L["%d× wanted"]:format(want.qty) end
					lines[#lines + 1] = L["Click: its auctions when it is within the limit, else change the limit."]
					return lines
				end }
		end
		page.wish = page.wish or ns.WishAdder(page.list)
		rows[#rows + 1] = { widget = page.wish }
	end
	local anyTicked = G.Ticked()[1] ~= nil
	for _, cat in ipairs(G.CATS) do
		local list, ticked, shown = {}, 0, false
		for _, g in ipairs(groups) do
			if G.Category(g) == cat.key then
				list[#list + 1] = g
				if g.ticked then ticked = ticked + 1 end
				shown = shown or Shown(g)
			end
		end
		if shown then
			local check = ticked == #list ---@type boolean|string
			if not check and ticked > 0 then check = "partial" end
			-- the finds of its ticked groups (none ticked at all: of every group); one item that two groups found counts once
			local n, seen
			for _, g in ipairs(list) do
				if (g.ticked or not anyTicked) and G.found[g] then
					n, seen = n or 0, seen or {}
					for _, uid in ipairs(G.Counting(g) or {}) do
						if not seen[uid] then n, seen[uid] = n + 1, true end
					end
				end
			end
			local open = not G.SCAN_ONLY[cat.key] and G.CatOpen(cat.key) or false ---@type boolean?
			local size = cat.key == "watch" and #list[1].ids or #list ---@type integer|string
			if G.SCAN_ONLY[cat.key] then open, size = nil, "" end
			rows[#rows + 1] = { cells = { ("%s (%d)"):format(cat.label, #list), n and tostring(n) or "–", "" }, cat = cat.key,
				icon = cat.icon, label = cat.label, size = size, count = n, open = open, off = anyTicked and ticked == 0,
				button = { check = check, tip = { cat.label, L["Ticks or unticks everything in this category."] },
					onClick = function() G.TickAll(list) end },
				onClick = function()
					if G.SCAN_ONLY[cat.key] then return ShowOnly(list[1]) end
					G.ToggleCat(cat.key)
					ns.RefreshWindow()
				end,
				tip = function()
					if list[1].virtual then return { cat.label, G.Own.Text(list[1]) } end
					return { cat.label, L["Click: show or hide its groups."] }
				end }
			if open and cat.key == "watch" then WatchRows() elseif open then Members(list) end
		end
	end
	-- every group the filter lets through, also those of a closed folder
	local all, every = {}, true
	for _, g in ipairs(groups) do
		if Shown(g) then
			all[#all + 1] = g
			every = every and g.ticked and true or false
		end
	end
	local selectAll = all[1] and { text = every and L["Unselect all"] or L["Select all"], onClick = function()
		for _, g in ipairs(all) do g.ticked = not every or nil end
		G.TicksChanged()
	end } or nil
	-- closes everything while a category is open, else opens everything
	local anyOpen = false
	for _, row in ipairs(rows) do anyOpen = anyOpen or row.cat ~= nil and row.open == true end
	local foldAll = all[1] and { open = anyOpen, onClick = function() G.FoldAll(anyOpen) end,
		tip = anyOpen and { L["Collapse all"], L["Closes all categories and folders."] }
			or { L["Expand all"], L["Opens all categories and folders."] } } or nil
	page.list:SetLook(db.groupLook, chips, selectAll, foldAll)
	local nTicked = #G.Ticked(true)
	Label(page.delAll, "|cffff6b5e" .. L["Delete all (%d)"]:format(#G.All()) .. "|r")
	page.delAll:SetShown(#G.All() > 0)
	page.exportAll:SetShown(#G.All() > 0 and nTicked == 0)
	page.exportSet:SetShown(nTicked > 0)
	page.delTicked:SetShown(nTicked > 0)
	page.ticked:SetShown(nTicked > 0)
	if nTicked > 0 then
		Kit.Fit(page.ticked, L["Ticked: %d"]:format(nTicked), 7)
		Label(page.delTicked, L["Delete (%d)"]:format(nTicked))
	end
	page.list:SetRows(rows)
	local group = G.sel
	for _, b in ipairs({ page.search, page.buy }) do b:SetShown(group ~= nil) end
	-- these act on the group or folder picked: only while you can see it in the list
	local seen = false
	for _, row in ipairs(rows) do seen = seen or row.selected end
	for _, b in ipairs({ page.edit, page.export, page.del }) do b:SetShown(seen) end
	page.edit:SetText(G.folderSel and L["Rename"] or L["Edit"])
	if ns.FitButton then ns.FitButton(page.edit, 80) end
	ns.FitLine(page.status, ns.sideStatus.shop or "")
	page.loop:SetShown(group ~= nil or G.loop.on)
	page.loop:Update()
	for _, m in ipairs(page.margins) do
		if not (m.box.HasFocus and m.box:HasFocus()) then ShowNumber(m.box, m.get()) end
	end
	page:PlaceMargins()
	page.items:SetSort(G.SortState())
	-- which table: materials, gear to disenchant (de), else gear
	local function Materials(on, de)
		page.items:SetShown(not (on or de))
		page.mats:SetShown(on)
		page.de:SetShown(de or false)
		for _, fs in ipairs(page.detail) do fs:SetShown(on) end
		for _, w in ipairs(page.deMin) do w:SetShown(de or false) end
		if not de then return end
		page.deMin[2]:ShowValue()
		for _, m in ipairs(page.margins) do
			for _, w in ipairs({ m.icon, m.label, m.unit }) do w:Hide() end
			m.box:Hide()
		end
	end
	for _, m in ipairs(page.margins) do
		for _, w in ipairs({ m.label, m.unit }) do w:Show() end
		m.box:Show()
	end
	if not group then
		Materials(false)
		ns.FitLine(page.title, L["Search groups"])
		ns.FitLine(page.info, L["A group prices similar items by their vendor price. Add one with + New group."])
		page.items:SetRows({})
		page.items:SetEmpty("")
		return
	end
	local ticked = #G.Ticked()
	if ticked == 0 and G.folderSel then ticked = #G.InFolder(G.folderSel) end
	page.search:SetText((#G.Ticked() > 0 or G.Whole()) and L["Search live"] or ticked > 1 and L["Search %d groups"]:format(ticked) or L["Search group"])
	if ns.FitButton then ns.FitButton(page.search, 150) end
	local run = G.result and G.Rows(group) == G.result.list and #G.result.groups or 1
	ns.FitLine(page.title, run > 1 and L["%d groups searched together"]:format(run) or G.Describe(group))
	local lowered = 0
	for _, c in ipairs(G.Rows(group) or {}) do
		if c.lowered then lowered = lowered + 1 end
	end
	local ratio, n = G.Ratio(group)
	if G.folderSel then
		ns.FitLine(page.title, G.folderSel)
		ns.FitLine(page.info, L["Groups in this folder: %d"]:format(#G.InFolder(G.folderSel)))
		-- only a search that had one of its groups shows here
		if not inResult then group = nil end
	elseif G.result and G.result.scan and G.Rows(group) == G.result.list then
		ns.FitLine(page.title, L["%d finds"]:format(#(G.View(group))) .. " " .. G.Scan.Text())
		ns.FitLine(page.info, L["The live price is checked before you buy."])
	elseif not G.CatOpen(G.Category(group)) and not G.Rows(group) then
		-- closed categories: the group behind them is not what you are looking at
		ns.FitLine(page.title, L["What to look for"])
		ns.FitLine(page.info, L["A full scan fills all categories. Tick some to see only those."])
	elseif G.IsMat(group) then
		if run == 1 then ns.FitLine(page.title, group.name) end
		ns.FitLine(page.info, G.Mat.Rules(group))
	elseif not ratio then
		ns.FitLine(page.info, L["No prices yet: click Search group."])
	elseif n < G.MIN_SAMPLES then
		ns.FitLine(page.info, L["%d items known, %d needed: click Search group."]:format(n, G.MIN_SAMPLES))
	else
		local info = L["Group price: vendor price × %s · %d items"]:format(("%.1f×"):format(ratio), n)
		if lowered > 0 then info = info .. " · " .. L["%d lowered for supply"]:format(lowered) end
		ns.FitLine(page.info, info)
	end
	local items, pickAt = {}, nil
	local view, hidden, held = G.View(group)
	-- the material table when every row is a material find (a mixed run keeps the gear columns)
	local any = view[1] or held[1]
	local deOnly = any == nil and group ~= nil and group.virtual == "de" or any ~= nil and any.de == true
	local mats = any == nil and group ~= nil and G.IsMat(group) and not deOnly or any ~= nil
	for _, c in ipairs(view) do mats, deOnly = mats and c.mat, deOnly and c.de end
	for _, c in ipairs(held) do mats, deOnly = mats and c.mat, deOnly and c.de end
	local first = view[1]
	-- a row is written out once the table shows it: hundreds of finds, a dozen on screen
	local function Fill(row, c, dim)
		local now = G.Now(c)
		local new = G.IsNew(c)
		local name = (new and ("|cff6fdc6f" .. L["NEW"] .. "|r ") or "") .. (c.mat and G.Mat.RowName(c) or G.Coloured(c.name, c.quality))
		local cells, subs
		local suffix = not c.mat and SuffixOf(c.id, c.name)
		if suffix then
			name = (new and ("|cff6fdc6f" .. L["NEW"] .. "|r ") or "") .. G.Coloured(c.name:sub(1, -#suffix - 1), c.quality)
			subs = { (suffix:gsub("^ ", "")) .. (c.level and "  |cff9d9180" .. L["Lv"] .. " " .. c.level .. "|r" or "") }
		elseif not c.mat and c.level then
			subs = { "|cff9d9180" .. L["Lv"] .. " " .. c.level .. "|r" }
		end
		local sells, hours = "–", nil
		if G.Learn and not c.de and not (c.group and c.group.virtual == "watch") then
			local profit = c.mat and c.profit or not c.mat and now and G.Profit(c, now) or nil
			if profit then sells, hours = Kit.Money(G.Learn.Rate(c, profit)), G.Learn.Short(c) end
		end
		if c.mat then
			local value = c.value and Kit.Money(c.value) or "–"
			local profit = c.profit and Kit.Money(c.profit) or "–"
			if mats then
				cells = { name, tostring(c.units), Kit.Money(c.unit), value, profit, sells }
			else
				local kind = c.group and c.group.virtual
				subs = { kind == "watch" and L["watchlist, limit %s"]:format(ns.Money(c.limit))
					or kind == "rest" and L["own price history, %d days"]:format(c.days or 0) or L["%d units"]:format(c.units) }
				if kind == "watch" then profit = "–" end
				if kind and c.units > 1 then name = name .. " ×" .. c.units end
				cells = { name, Kit.Money(c.unit), "–", profit, sells }
			end
		elseif deOnly then
			cells = { name, now and Kit.Money(now) or "–", Kit.Money(c.price), now and Kit.Money(G.Profit(c, now)) or L["gone"] }
		else
			if c.de then subs = { L["to disenchant"] } end
			cells = { name, now and Kit.Money(now) or "–", c.below and c.below .. (c.more and "+" or "") or "–",
				now and Kit.Money(G.Profit(c, now)) or L["gone"], sells }
		end
		-- what you have of it, and the hours under the profit an hour
		local stock = not c.de and G.Stock and G.Stock.Text(c) or ""
		subs = subs or {}
		subs[1] = (subs[1] or "") .. (stock ~= "" and (subs[1] and "   " or "") .. stock or "")
		for i = 2, #cells - 1 do subs[i] = subs[i] or "" end
		subs[#cells] = hours or ""
		row.cells, row.subs, row.subColors, row.dim = cells, subs, { { 0.56, 0.77, 0.56, 1 } }, dim or nil
		row.icon, row.link, row.itemID, row.selected = c.icon, c.link, c.id, G.pick == c
		row.tint, row.glow = new and { 0.3, 0.9, 0.4, 0.1 } or nil, new or nil
		row.onClick = function() G.LoopSeen(c) G.Select(c) ns.RefreshWindow() end
		row.tip = function() return G.Tip(c) end
	end
	local function Put(c, dim)
		items[#items + 1] = setmetatable({}, { __index = function(row, key)
			setmetatable(row, {}) -- once
			Fill(row, c, dim)
			return row[key]
		end })
		if G.pick == c then pickAt = #items end
	end
	for _, c in ipairs(view) do Put(c) end
	if held[1] then
		-- closed until opened; a click selects one of them as any other find
		local open = db.groupHeldOpen and true or false
		items[#items + 1] = { wide = true, open = open, tint = { 0, 0, 0, 0.35 }, colors = { ns.C.gold },
			cells = { L["Held back (%d)"]:format(#held) .. "  |cff9d9180" .. L["you have enough, or yours did not sell"] .. "|r" },
			onClick = function()
				db.groupHeldOpen = not db.groupHeldOpen
				ns.RefreshWindow()
			end }
		if open then for _, c in ipairs(held) do Put(c, true) end end
	end
	Materials(mats and true or false, deOnly and true or false)
	local shownTable = deOnly and page.de or mats and page.mats or page.items
	if shownTable ~= page.items then shownTable:SetSort(G.SortState()) end
	shownTable:SetRows(items)
	-- only once per selection: the player's own scrolling stays
	if page.reveal and pickAt then
		page.reveal = nil
		shownTable:ShowRow(pickAt)
	end
	shownTable:SetEmpty(deOnly and hidden == 0 and (not group.ticked and G.Ticked()[1] and L["Tick Disenchant to fill it from the full scan."]
		or not G.found[group] and L["Run a full scan: it fills by itself."] or L["Nothing below what its materials bring."])
		or not (group and G.Rows(group)) and (#G.Ticked() > 0 and L["Run a full scan or click \"Search live\"."]
		or L["Click Search group."]) or hidden > 0
		and L["%d shown, %d below the margin"]:format(0, hidden)
		or mats and L["Nothing below the limit."] or L["Nothing below the group price."])
	if mats then
		local at = G.pick and G.pick.mat and G.pick or first
		local one, two = "", ""
		if at then one, two = G.Mat.Detail(at) end
		if first then two = two .. "  ·  " .. L["%d finds · profit after the 5%% cut, deposit not counted"]:format(#view) end
		ns.FitLine(page.detail[1], one)
		ns.FitLine(page.detail[2], two)
	end
	local text, on = G.ButtonState()
	page.buy:SetText(text)
	if ns.FitButton then ns.FitButton(page.buy, 190) end
	page.buy:SetEnabled(on)
end

-- Loaded after SearchHistory.lua: its tab comes right after Search history.
ns.Kit.Register("Groups", {
	label = L["Groups"], icon = "grid",
	Build = Build,
	Show = function() G.ShowPage() end,
	Refresh = function() G.Refresh() end,
	Hide = function() end,
})
