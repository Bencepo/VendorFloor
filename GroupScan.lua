-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Buy > Groups from the full scan (Ben, Dec 27): the scan keeps what is on sale in a form the groups
-- can read, and the ticked groups are evaluated from it once the Groups tab shows, never before.
--
-- Gear is kept by its name: Forever writes a random suffix as a bonus ID in the auction's link, so the
-- scan's own price keys do not tell "of the Owl" from "of the Bear" (Variants.lua); the name does.
-- Everything else is kept as a ladder of its cheapest prices.
--
-- Nothing is bought from the scan: picking a find reads its auctions, and only those can be bought.
-- The auction house wants the item key of a variant. Its suffix number comes from what earlier group
-- searches learned (db.suffixText); without it, or when that key finds nothing, the other keys the item
-- can have are tried (c.keys, G.Check).

local _, ns = ...
local GetItemInfo = ns.GetItemInfo
local floor, min = math.floor, math.min
local ipairs, pairs, tonumber, type = ipairs, pairs, tonumber, type
local tsort = table.sort
local L = ns.L
local AH = C_AuctionHouse
local db
ns.ShareDB(function(value) db = value end)

local G = ns.Groups
local X = { done = {} } -- done: group -> evaluated from the scan X.time
G.Scan = X

X.MAX_AGE = 3600 -- an older scan is not evaluated any more
local STEPS = 25 -- prices kept of a material, cheapest first
local OFFERS = 6 -- the same for a piece of gear: enough for "3 listings below the group price"
local WEAPON = 2
local KEEP = { [0] = true, [3] = true, [5] = true, [7] = true } -- consumables, gems, reagents, trade goods

---------------------------------------------------------------------------
-- What the full scan hands over (FullScan.lua)
---------------------------------------------------------------------------

function X.Begin()
	X.building = { gear = {}, mats = {}, ids = {} }
	for _, group in ipairs(db and db.groups or {}) do
		for _, id in ipairs(group.ids or {}) do X.building.ids[id] = true end
	end
end

-- Puts units at a price into a flat ladder { unit, units, unit, units, ... }, cheapest first.
local function Put(ladder, unit, units, most)
	local n = #ladder
	local at = n + 1
	while at > 1 and ladder[at - 2] >= unit do at = at - 2 end
	if ladder[at] == unit then
		ladder[at + 1] = ladder[at + 1] + units
		return
	end
	if at > 2 * most then return end
	table.insert(ladder, at, units)
	table.insert(ladder, at, unit)
	if #ladder > 2 * most then ladder[#ladder], ladder[#ladder - 1] = nil, nil end
end

-- One auction of a piece of gear (every one of the scan: kept short).
function X.Record(itemID, key, link, name, unit, count, own)
	local b = X.building
	if not b or own then return end
	local shown = link and link:match("|h%[(.-)%]|h")
	if shown and shown ~= "" then name = shown end
	if not name then return end
	local level = key and key.itemLevel or 0
	local item = b.gear[itemID]
	if not item then
		item = {}
		b.gear[itemID] = item
	end
	unit = floor(unit)
	local uid = level .. ":" .. name
	local e = item[uid]
	if not e then
		item[uid] = { level = level, name = name, link = link, low = unit, qty = count, ladder = { unit, count } }
		return
	end
	e.qty = e.qty + count
	if unit < e.low then e.low, e.link = unit, link end
	Put(e.ladder, unit, count, OFFERS)
end

-- All auctions of an item that is no gear: a = { { unit, units, own }, ... } in any order.
function X.Item(itemID, a)
	local b = X.building
	if not b then return end
	local _, classID = G.facts.Instant(itemID)
	if not (KEEP[classID] or b.ids[itemID]) then return end
	local at, units = {}, {}
	for _, x in ipairs(a) do
		if not x[3] then
			local unit = floor(x[1])
			if not units[unit] then at[#at + 1] = unit end
			units[unit] = (units[unit] or 0) + x[2]
		end
	end
	if not at[1] then return end
	tsort(at)
	local ladder = {}
	for i = 1, min(#at, STEPS) do ladder[#ladder + 1], ladder[#ladder + 2] = at[i], units[at[i]] end
	b.mats[itemID] = ladder
end

-- The scan is complete.
function X.Done()
	local b = X.building
	X.building = nil
	if not b then return end
	b.time, b.house, b.ids = time(), db.house or "faction", nil
	X.current = b
	-- one frame later: the scan's own end comes first
	if C_Timer and type(C_Timer.After) == "function" then C_Timer.After(0, X.Check) else X.Check() end
end

-- The scan the groups can use: of the auction house you are at, and not too old.
function X.Here()
	local c = X.current
	if not c or c.house ~= (db and db.house or "faction") or time() - c.time > X.MAX_AGE then return nil end
	return c
end

---------------------------------------------------------------------------
-- Evaluating
---------------------------------------------------------------------------

-- Suffix text ("of the Owl") -> the number the auction house gives it, from what the searches learned.
local function SuffixNumbers()
	local t = db.suffixText
	local out = {}
	if type(t) ~= "table" or type(t.text) ~= "table" or t.locale ~= (GetLocale and GetLocale() or "enUS") then return out end
	for num, text in pairs(t.text) do
		text = type(text) == "string" and text:gsub("^%s+", "")
		if text and text ~= "" then out[text] = tonumber(num) end
	end
	return out
end

-- The item keys a variant can have, the likeliest first. Weapons come without a suffix number in the
-- auction house's lists, armour with it.
local function Keys(id, level, num, classID)
	local make = AH.MakeItemKey
	local function Key(suffix, lvl)
		return make and make(id, lvl, suffix) or { itemID = id, itemLevel = lvl or 0, itemSuffix = suffix or 0, battlePetSpeciesID = 0 }
	end
	local keys = {}
	if num and classID ~= WEAPON then keys[1] = Key(num, level) end
	keys[#keys + 1] = Key(0, level)
	if num and classID == WEAPON then keys[#keys + 1] = Key(num, level) end
	keys[#keys + 1] = make and make(id) or Key(0, 0)
	return keys
end

local function Entry(id, e, numbers)
	local base, _, quality, _, _, _, _, _, _, icon = GetItemInfo(id)
	if not base then return nil end
	local _, classID = G.facts.Instant(id)
	local suffix = e.name ~= base and e.name:sub(1, #base) == base and e.name:sub(#base + 1):gsub("^%s+", "") or nil
	local keys = Keys(id, e.level, suffix and numbers[suffix], classID)
	local ladder = {}
	for i = 1, #e.ladder, 2 do ladder[#ladder + 1] = { e.ladder[i], e.ladder[i + 1] } end
	return { key = keys[1], keys = keys, name = e.name, low = e.low, qty = e.qty, link = e.link, ladder = ladder,
		quality = quality, icon = icon, commodity = false,
		-- the key does not tell the variant: the name of each auction does
		drilled = suffix ~= nil and (keys[1].itemSuffix or 0) == 0 }
end

-- Evaluates groups from the scan, in slices, as a search does with what it read.
function X.Run(groups)
	local scan = X.Here()
	if not (scan and groups[1]) or G.run then return false end
	local run = { groups = groups, scan = scan.time, rows = {}, queries = {}, qi = 1, pages = 0, asked = 0, reused = 0, list = {},
		ladders = {}, matq = { at = 0, all = {} } }
	G.run, G.job = run, nil
	ns.ShopStatus(L["Evaluating your full scan …"])
	G.kit.Start(function()
		local numbers = SuffixNumbers()
		local gear, mats = {}, false
		for _, group in ipairs(groups) do
			if G.IsMat(group) then mats = true else gear[#gear + 1] = group end
		end
		if gear[1] then
			for id, item in pairs(scan.gear) do
				G.Step()
				local fits = false
				for _, group in ipairs(gear) do
					if G.TypeFits(group.type, id, group.qmin) then fits = true break end
				end
				if fits then
					for _, e in pairs(item) do
						G.Step()
						run.list[#run.list + 1] = Entry(id, e, numbers)
					end
				end
			end
		end
		if mats then
			for id, flat in pairs(scan.mats) do
				G.Step()
				local ladder = {}
				for i = 1, #flat, 2 do ladder[#ladder + 1] = { flat[i], flat[i + 1] } end
				run.ladders[id] = ladder
				run.matq.all[#run.matq.all + 1] = id
			end
		end
		G.kit.Finish(run)
	end)
	return true
end

-- Groups.lua Finish: these groups are evaluated.
function X.Finished(run)
	for _, group in ipairs(run.groups) do X.done[group] = true end
	X.Merge()
end

-- The table's list: the finds of every ticked group evaluated from this scan, each item once.
function X.Merge()
	local groups, list, taken = {}, {}, {}
	for _, group in ipairs(G.Ticked()) do
		if X.done[group] and G.found[group] then
			groups[#groups + 1] = group
			for _, c in ipairs(G.found[group]) do
				local uid = G.kit.Uid(c)
				local at = taken[uid]
				if not at then
					list[#list + 1] = c
					taken[uid] = #list
				elseif not G.Passes(list[at]) and G.Passes(c) then
					list[at] = c -- another group's margins let it show
				end
			end
		end
	end
	tsort(list, G.kit.ByProfit)
	G.result = { groups = groups, list = list, scan = X.time, at = time() }
	local shown, kept = false, false
	for _, group in ipairs(groups) do shown = shown or group == G.sel end
	if groups[1] and (not shown or G.folderSel) then G.sel, G.folderSel = groups[1], nil end
	for _, c in ipairs(list) do kept = kept or c == G.pick end
	if not kept then G.pick = nil end
end

-- Does the list on screen stand for the ticks as they are?
local function Current(ticked)
	local r = G.result
	if not (r and r.scan == X.time) or #r.groups ~= #ticked then return false end
	local have = {}
	for _, group in ipairs(r.groups) do have[group] = true end
	for _, group in ipairs(ticked) do if not have[group] then return false end end
	return true
end

function X.Text()
	local age = floor((time() - (X.time or time())) / 60)
	return age < 1 and L["from your full scan just now"] or L["from your full scan %d min ago"]:format(age)
end

-- Called when the Groups tab shows, when a scan ends and when a tick changes: evaluates the ticked
-- groups the scan was not evaluated for yet. Not while the tab is hidden (Ben), a search runs or
-- continuous mode is on; the list of a search made after the scan stays.
function X.Check()
	local root = G.page and G.page.root
	if not (ns.ahOpen and root and (root.IsVisible or root.IsShown)(root)) or G.run or G.loop.on then return end
	if ns.full and ns.full.active then return end
	local scan = X.Here()
	local r = G.result
	if not scan or r and not r.scan and (r.at or 0) >= scan.time then return end
	if X.time ~= scan.time then
		X.time = scan.time
		wipe(X.done)
		G.result, G.pick = nil, nil
		wipe(G.found)
	end
	local ticked, missing = G.Ticked(), {}
	for _, group in ipairs(ticked) do
		if not (X.done[group] and G.found[group]) then missing[#missing + 1] = group end
	end
	if missing[1] then return X.Run(missing) end
	if not Current(ticked) then
		if ticked[1] then X.Merge() else G.result, G.pick = nil, nil end
		G.SelectFirst()
		if ns.RefreshWindow then ns.RefreshWindow() end
	end
end
