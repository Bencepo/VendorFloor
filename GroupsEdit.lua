-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Groups, the second part of Groups.lua (which was over Lua's comfort of locals): a group as text (export,
-- import, sets), the folders and ticks, the menus, the window to edit a group and the questions before deleting.

local _, ns = ...
local floor, max = math.floor, math.max
local tsort, tremove = table.sort, table.remove
local L, G = ns.L, ns.Groups
local ByProfit, Status, Percent, CLASSES = G.kit.ByProfit, G.kit.Status, G.kit.Percent, G.kit.CLASSES
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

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

-- Saves a new group or the changes of one. A changed filter takes its samples anew (G.FillNow).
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
	if not next(group.samples or {}) then G.FillSoon() end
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

-- What the tab (Groups.lua) uses of it.
G.edit = { FolderView = FolderView, PercentBox = PercentBox, ShowNumber = ShowNumber }

---------------------------------------------------------------------------
-- Comparison prices for a group that has none (Ben, Dec 30: he deleted his groups and imported them again, and
-- everything they had learned was gone). The prices were never the group's: what scans and searches saw is in
-- db.lows and db.lowDays, by item. A new, imported or changed group takes the ones that fit it from there.
-- Only weapons whose suffix no key tells are not in there: G.Sample keeps those in db.gearNamed.
---------------------------------------------------------------------------

G.FILL = { WAIT = 0.2, LOOKS = 25, LOADS = 200, BUDGET = 3 }

-- [price key] = the time it was seen
local function StoredKeys()
	local at, cut = {}, time() - G.KEEP_DAYS * 86400
	for pk, days in pairs(db.lowDays or {}) do
		local last
		for d in pairs(days) do if type(d) == "number" and (not last or d > last) then last = d end end
		if last and last * 86400 >= cut then at[pk] = last * 86400 end
	end
	for pk, l in pairs(db.lows or {}) do if (l[2] or 0) >= cut then at[pk] = l[2] end end
	for pk, l in pairs(db.gearNamed or {}) do
		if (l[2] or 0) >= cut then at[pk] = l[2] else db.gearNamed[pk] = nil end
	end
	return at
end

function G.FillNow()
	local F, groups = G.FILL, {}
	F.soon = nil
	if not (db and ns.FeatureOn("buy")) or F.running then return end
	for _, g in ipairs(G.All()) do
		if not G.IsMat(g) and not (g.filled and next(g.samples or {})) then groups[#groups + 1] = g end
	end
	if not groups[1] then return end
	F.running = true
	local clock = debugprofilestop
	local sliced = C_Timer and type(C_Timer.After) == "function" and type(clock) == "function" and type(clock()) == "number"
	local from = sliced and clock() or 0
	local function Pause()
		if sliced and clock() - from >= F.BUDGET then coroutine.yield(0) end
	end
	local texts = db.suffixText
	texts = texts and texts.locale == (GetLocale and GetLocale() or "enUS") and texts.text or {}

	local co = coroutine.create(function()
		local fits, open, variant = {}, {}, {}
		for pk, at in pairs(StoredKeys()) do
			Pause()
			local id, num, name = pk:match("^(%d+):%-?%d+:(%-?%d+):0:?(.*)$")
			id = tonumber(id)
			if id then
				if num ~= "0" then variant[id] = true end
				if fits[id] == nil then
					local list = {}
					for _, g in ipairs(groups) do
						if G.TypeFits(g.type, id, true) then list[#list + 1] = g end
					end
					fits[id] = list[1] and list or false
				end
				if fits[id] then open[#open + 1] = { pk = pk, id = id, num = tonumber(num), name = name ~= "" and name or nil, at = at } end
			end
		end
		local info = C_Item and C_Item.GetItemInfo or ns.GetItemInfo
		for look = 1, F.LOOKS do
			local left, asked, loads = {}, {}, 0
			for _, e in ipairs(open) do
				Pause()
				local base, _, _, _, _, _, _, _, _, _, vendor = ns.GetItemInfo(e.id)
				if base then
					ns.KeepItemInfo(e.id)
					-- a key without a suffix of an item that has some mixes all of them
					local text = e.num ~= 0 and texts[e.num] or e.num == 0 and not variant[e.id] and "" or nil
					local name = e.name or text and base .. text
					if name and (vendor or 0) > 0 then
						local value
						for _, g in ipairs(fits[e.id]) do
							if not (g.samples and g.samples[e.pk]) and G.Matches(g, e.id, name) then
								if not value then
									local l = db.lows and db.lows[e.pk]
									value = e.name and db.gearNamed[e.pk][1]
										or select(4, ns.RobustPrice(e.id, { pk = e.pk, low = false })) or l and l[1] or 0
								end
								if value > 0 then
									g.samples = g.samples or {}
									g.samples[e.pk] = { ratio = value / vendor, at = e.at, q = G.Quality(e.id), sx = name:sub(#base + 1) }
								end
							end
						end
					end
				else
					left[#left + 1] = e
					if loads < F.LOADS and not asked[e.id] then
						asked[e.id], loads = true, loads + 1
						info(e.id) -- asks the client for it
					end
				end
			end
			open = left
			if not open[1] or not sliced or look == F.LOOKS then break end
			coroutine.yield(F.WAIT)
		end
	end)
	local function Go()
		if sliced then from = clock() end
		local ok, wait = coroutine.resume(co)
		if ok and coroutine.status(co) ~= "dead" then
			C_Timer.After(wait or 0, Go)
			return
		end
		F.running = nil
		if not ok then
			if geterrorhandler then geterrorhandler()(wait) end
			return
		end
		local n = 0
		for _, g in ipairs(groups) do g.filled = true end -- once for a group; a changed filter starts without samples
		for _, g in ipairs(groups) do for _ in pairs(g.samples or {}) do n = n + 1 end end
		if ns.FullLog then ns.FullLog("groups: %d comparison prices from the stored ones for %d groups", n, #groups) end
		G.Recount()
		if ns.RefreshWindow then ns.RefreshWindow() end
		-- groups that came while it ran
		if F.again then F.again = nil G.FillSoon() end
	end
	Go()
end

-- A set brings dozens of groups in one go: once for all of them.
function G.FillSoon()
	local F = G.FILL
	if not (C_Timer and type(C_Timer.After) == "function") then return end
	if F.running then F.again = true return end
	if F.soon then return end
	F.soon = true
	C_Timer.After(0.1, G.FillNow)
end
