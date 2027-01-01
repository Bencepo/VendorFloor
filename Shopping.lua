-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- The Shopping lists tab of the Buy side (#119 item 1 and 2, Ben's answer 7a): named lists of
-- search terms with filters (price limit, level range, quality, exact name, quantity), one list
-- searched in one go, recent searches and favourites with one click to repeat, and an own
-- import/export text with a version tag. Our own code and format; nothing from other addons.
--
-- db.shopLists = { { name = "...", items = { { term, exact, minLevel, maxLevel, quality, maxPrice, qty, id } } } }
-- db.recentSearches = { "term", ... } (newest first), db.favSearches = { [term] = true }
-- db.searchHistory = { { term, at, f = { exact, minLevel, maxLevel, quality, usable, cat } }, ... }
-- (newest first, round 13: the Buy side's Search history tab, SearchHistory.lua)
--
-- The Search tab (Buy side) runs the searches: ns.BuySearchList(list of { term, filters }) when it
-- has one, else ns.BuySearchTerm(term, filters) per term. It reports its own searches through
-- ns.AddRecentSearch(term).

local _, ns = ...
local floor, max, min = math.floor, math.max, math.min
local tconcat, tremove, tinsert = table.concat, table.remove, table.insert
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local Kit = ns.Kit

local S = {}
ns.Shopping = S

S.TAG = "VFSL1"
S.MAX_RECENT = 12
S.MAX_HISTORY = 40
S.QUALITIES = {}
for i, name in ipairs({ "Poor", "Common", "Uncommon", "Rare", "Epic" }) do
	S.QUALITIES[i - 1] = _G["ITEM_QUALITY" .. (i - 1) .. "_DESC"] or name -- the client's own names
end

local ui
local sel = 1

local function DB()
	local db = ns.db
	if not db then return nil end
	if type(db.shopLists) ~= "table" then db.shopLists = {} end
	if type(db.recentSearches) ~= "table" then db.recentSearches = {} end
	if type(db.favSearches) ~= "table" then db.favSearches = {} end
	if type(db.searchHistory) ~= "table" then
		-- the recent searches of older versions start the history, without a time
		db.searchHistory = {}
		for i, term in ipairs(db.recentSearches) do
			if type(term) == "string" then db.searchHistory[i] = { term = term } end
		end
	end
	return db
end
S.DB = DB

function S.Lists() local db = DB() return db and db.shopLists or {} end

-- Saves a list under a name (a list of that name is replaced); returns it.
function S.Save(name, items)
	local lists = S.Lists()
	for i, l in ipairs(lists) do
		if l.name == name then
			l.items = items
			sel = i
			return l
		end
	end
	local l = { name = name, items = items or {} }
	lists[#lists + 1] = l
	sel = #lists
	if ui and ui.root:IsVisible() then S.Refresh() end
	return l
end

-- The filters of an item for the Search tab.
function S.Filters(it)
	return { exact = it.exact or nil, minLevel = it.minLevel, maxLevel = it.maxLevel, quality = it.quality,
		maxPrice = it.maxPrice, qty = it.qty, id = it.id }
end

-- A short text of an item's filters.
function S.FilterText(it)
	local parts = {}
	if it.exact then parts[#parts + 1] = L["exact"] end
	if it.minLevel or it.maxLevel then parts[#parts + 1] = L["level %s–%s"]:format(it.minLevel or "1", it.maxLevel or "∞") end
	if it.quality then parts[#parts + 1] = S.QUALITIES[it.quality] or tostring(it.quality) end
	return tconcat(parts, " · ")
end

-- The filters an entry of the search history keeps (only those set).
local HISTORY_KEYS = { "exact", "minLevel", "maxLevel", "quality", "usable", "cat" }
local function HistoryFilters(filters)
	if type(filters) ~= "table" then return nil end
	local f, any = {}, false
	for _, k in ipairs(HISTORY_KEYS) do
		local v = filters[k]
		-- quality 0 (poor) is the lowest rarity, i.e. no filter
		if v == "" or v == false or (k == "quality" and (tonumber(v) or 0) <= 0) then v = nil end
		if k == "minLevel" or k == "maxLevel" then v = tonumber(v) end
		if v ~= nil then f[k], any = v, true end
	end
	return any and f or nil
end
S.HistoryFilters = HistoryFilters

-- The same search: same term (any case) and the same filters.
local function SameSearch(e, term, f)
	if type(e) ~= "table" or type(e.term) ~= "string" or e.term:lower() ~= term:lower() then return false end
	local a, b = e.f or {}, f or {}
	for _, k in ipairs(HISTORY_KEYS) do if a[k] ~= b[k] then return false end end
	return true
end

-- A search was run: on top of the recent searches (the chips here, the term only) and of the
-- search history (term, filters, time). filters: the Search tab's (exact, minLevel, maxLevel,
-- quality, usable, cat = the category's path).
function ns.AddRecentSearch(term, filters)
	local db = DB()
	if not db or type(term) ~= "string" then return end
	term = term:gsub("^%s+", ""):gsub("%s+$", "")
	if term == "" then return end
	local r = db.recentSearches
	for i = #r, 1, -1 do if r[i] == term then tremove(r, i) end end
	tinsert(r, 1, term)
	for i = #r, S.MAX_RECENT + 1, -1 do r[i] = nil end
	local h, f = db.searchHistory, HistoryFilters(filters)
	for i = #h, 1, -1 do if SameSearch(h[i], term, f) then tremove(h, i) end end
	tinsert(h, 1, { term = term, at = time and time() or nil, f = f })
	for i = #h, S.MAX_HISTORY + 1, -1 do h[i] = nil end
	if ui and ui.root:IsVisible() then S.Refresh() end
	if ns.SearchHistory and ns.SearchHistory.Changed then ns.SearchHistory.Changed() end
end

-- The search history, newest first.
function S.History()
	local db = DB()
	return db and db.searchHistory or {}
end

-- Removes one entry of the history; its term leaves the recent searches when no other entry has it.
function S.RemoveHistory(i)
	local db = DB()
	if not db then return end
	local h = db.searchHistory
	local e = h[i]
	if not e then return end
	tremove(h, i)
	local still = false
	for _, o in ipairs(h) do if o.term == e.term then still = true break end end
	if not still then
		local r = db.recentSearches
		for k = #r, 1, -1 do if r[k] == e.term then tremove(r, k) end end
	end
	if ui and ui.root:IsVisible() then S.Refresh() end
end

-- Empties the history and the recent searches (the favourites stay).
function S.ClearHistory()
	local db = DB()
	if not db then return end
	db.searchHistory = {}
	db.recentSearches = {}
	if ui and ui.root:IsVisible() then S.Refresh() end
end

local function SearchOne(term, filters)
	-- the Search tab reports the search itself, with its filters (round 13: once, not twice)
	if not ns.BuySearchTerm then ns.AddRecentSearch(term, filters) end
	if ns.BuySearchTerm then
		ns.BuySearchTerm(term, filters)
	elseif filters and filters.id and ns.BuySearchItem then
		ns.BuySearchItem(filters.id)
	elseif ns.Print then
		ns.Print(L["Search the auction house for %s."]:format(term))
	end
end
S.SearchOne = SearchOne

-- Searches a whole list in one go (results grouped per term on the Search tab).
function S.SearchList(l, amountFor)
	if not (l and l.items and l.items[1]) then return end
	if ns.BuySearchList then
		local terms = {}
		for _, it in ipairs(l.items) do terms[#terms + 1] = { term = it.term, filters = S.Filters(it) } end
		ns.BuySearchList(terms, l.name, amountFor)
		return
	end
	SearchOne(l.items[1].term, S.Filters(l.items[1]))
	if #l.items > 1 and ns.Print then
		local rest = {}
		for i = 2, #l.items do rest[#rest + 1] = l.items[i].term end
		ns.Print(L["Also on the list: %s"]:format(tconcat(rest, ", ")))
	end
end

-- Shows a list on this tab and, with search, searches it.
function S.Open(l, search, amountFor)
	for i, x in ipairs(S.Lists()) do if x == l then sel = i end end
	if ns.ShowBuyTab then ns.ShowBuyTab("Shopping lists") end
	if ui and ui.root:IsVisible() then S.Refresh() end
	if search then S.SearchList(l, amountFor) end
end

---------------------------------------------------------------------------
-- Import and export: one line per list,
-- VFSL1:<name>^<term>;exact;lvl=10-60;q=2;max=6100;qty=40^<term>...
-- (^ and ; inside names are dropped; the version tag says how to read the rest)
---------------------------------------------------------------------------

local function Safe(s) return (tostring(s or ""):gsub("[%^;\n\r|]", " ")) end

function S.Export(l)
	local parts = { S.TAG .. ":" .. Safe(l.name) }
	for _, it in ipairs(l.items or {}) do
		local f = { Safe(it.term) }
		if it.exact then f[#f + 1] = "exact" end
		if it.minLevel or it.maxLevel then f[#f + 1] = ("lvl=%s-%s"):format(it.minLevel or "", it.maxLevel or "") end
		if it.quality then f[#f + 1] = "q=" .. it.quality end
		if it.maxPrice then f[#f + 1] = "max=" .. floor(it.maxPrice) end
		if it.qty then f[#f + 1] = "qty=" .. floor(it.qty) end
		if it.id then f[#f + 1] = "id=" .. it.id end
		parts[#parts + 1] = tconcat(f, ";")
	end
	return tconcat(parts, "^")
end

-- Returns name, items or nil and an error text.
function S.Import(text)
	if type(text) ~= "string" then return nil, L["Nothing to import."] end
	text = text:gsub("^%s+", ""):gsub("%s+$", "")
	local tag, rest = text:match("^(VFSL%d+):(.*)$")
	if not tag then return nil, L["This is not a VendorFloor shopping list."] end
	if tag ~= S.TAG then return nil, L["This list comes from a newer VendorFloor: please update."] end
	local fields = {}
	for part in (rest .. "^"):gmatch("(.-)%^") do fields[#fields + 1] = part end
	local name = fields[1] ~= "" and fields[1] or L["Imported list"]
	local items = {}
	for i = 2, #fields do
		local f = {}
		for x in (fields[i] .. ";"):gmatch("(.-);") do f[#f + 1] = x end
		local term = f[1] and f[1]:gsub("^%s+", ""):gsub("%s+$", "")
		if term and term ~= "" then
			local it = { term = term }
			for j = 2, #f do
				local k, v = f[j]:match("^(%a+)=?(.*)$")
				if k == "exact" then
					it.exact = true
				elseif k == "lvl" then
					local a, b = v:match("^(%d*)%-(%d*)$")
					it.minLevel, it.maxLevel = tonumber(a), tonumber(b)
				elseif k == "q" then
					it.quality = tonumber(v)
				elseif k == "max" then
					it.maxPrice = tonumber(v)
				elseif k == "qty" then
					it.qty = tonumber(v)
				elseif k == "id" then
					it.id = tonumber(v)
				end
			end
			items[#items + 1] = it
		end
	end
	if not items[1] then return nil, L["The list has no search terms."] end
	return name, items
end

---------------------------------------------------------------------------
-- The tab
---------------------------------------------------------------------------

local function Ask(text, default, onAccept)
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (UI and UI.Confirm) then return end
	UI:Confirm(ns.ui and ns.ui.T, { title = "VendorFloor", key = "vfShop", text = text, width = 420,
		edit = { default = default or "" }, onAccept = function(_, value) onAccept(value) end })
end

local function Current() return S.Lists()[sel] end

local function ListRows()
	local rows = {}
	for i, l in ipairs(S.Lists()) do
		rows[#rows + 1] = {
			cells = { l.name }, subs = { L["%d search terms"]:format(#(l.items or {})) },
			tint = i == sel and { 1, 0.85, 0.4, 0.08 } or nil,
			colors = { i == sel and ns.C.gold or nil },
			onClick = function() sel = i S.Refresh() end,
		}
	end
	return rows
end

local function ItemRows(l)
	local rows = {}
	for i, it in ipairs(l and l.items or {}) do
		rows[#rows + 1] = {
			cells = { it.term, S.FilterText(it), it.maxPrice and Kit.Money(it.maxPrice) or "–", it.qty and tostring(it.qty) or "–" },
			icon = it.id and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(it.id) or nil,
			onClick = function(_, button)
				if button == "RightButton" then
					tremove(l.items, i)
					S.Refresh()
				else
					SearchOne(it.term, S.Filters(it))
				end
			end,
			tip = function() return { it.term, L["Click: search this term."], L["Right-click: remove it from the list."] } end,
		}
	end
	return rows
end

function S.NewList()
	Ask(L["Name of the new list:"], "", function(name)
		if not name or name == "" then return end
		S.Open(S.Save(name, {}))
	end)
end

---------------------------------------------------------------------------
-- The start page of Search (2.1, sketch VF-Tabs-Tagesknopf-Bilanz): recent searches with the favourites on
-- top, the lists, and the way to the price history, in the place of the results while there are none
---------------------------------------------------------------------------

local function Toggle(term)
	local db = DB()
	if not (db and term) then return end
	db.favSearches[term] = not db.favSearches[term] or nil
	S.Refresh()
	if ns.RefreshShop then ns.RefreshShop() end
end
S.ToggleFavourite = Toggle

-- Favourites first (by name), then the search history; a favourite is not repeated below.
function S.HomeRecent()
	local db, rows = DB(), {}
	if not db then return rows end
	local H = ns.SearchHistory
	local muted, favs = ns.C and ns.C.muted, {}
	for term in pairs(db.favSearches) do favs[#favs + 1] = term end
	table.sort(favs)
	for _, term in ipairs(favs) do
		rows[#rows + 1] = {
			cells = { "|TInterface\\COMMON\\FavoritesIcon:12|t " .. term, "" },
			onClick = function(_, button) if button == "RightButton" then Toggle(term) else SearchOne(term) end end,
			tip = function() return { term, L["Click: search again."], L["Right-click: no favourite any more."] } end,
		}
	end
	for i, e in ipairs(S.History()) do
		local filters = H and H.FilterText(e.f) or ""
		if not (db.favSearches[e.term] and filters == "") then
			rows[#rows + 1] = {
				cells = { (e.term or "?") .. (filters ~= "" and "  |cff9c8f78" .. filters .. "|r" or ""), H and H.Age(e.at) or "" },
				colors = { nil, muted },
				onClick = function(_, button)
					if button == "RightButton" then
						if IsControlKeyDown and IsControlKeyDown() then Toggle(e.term) elseif H then H.Remove(i) end
					elseif H then
						H.Run(e)
					else
						SearchOne(e.term)
					end
				end,
				tip = function()
					return { e.term or "?", L["Click: search again."], L["Right-click: remove from the history."], L["Ctrl + right-click: keep as a favourite."] }
				end,
			}
		end
	end
	return rows
end

function S.HomeLists()
	local rows = {}
	local muted, gold = ns.C and ns.C.muted, ns.C and ns.C.gold
	for _, l in ipairs(S.Lists()) do
		local n = #(l.items or {})
		rows[#rows + 1] = {
			cells = { l.name, n == 1 and L["1 item"] or L["%d items"]:format(n) }, colors = { nil, muted },
			-- an empty list has nothing to search: it opens to be filled
			onClick = function(_, button) if button == "RightButton" or n == 0 then S.Open(l) else S.SearchList(l) end end,
			tip = function() return { l.name, n > 0 and L["Click: search every term of the list."] or L["Click: open it and add search terms."], L["Right-click: open the list to edit it."] } end,
		}
	end
	rows[#rows + 1] = { cells = { "+ " .. L["New list"], "" }, colors = { gold }, onClick = function() S.NewList() end }
	return rows
end

function ns.BuildSearchHome(parent)
	local C = ns.C
	local home = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	home:SetAllPoints()
	ns.Flat(home, C.bg, { 0, 0, 0, 0 })
	home:EnableMouse(true)
	home:SetFrameLevel(parent:GetFrameLevel() + 5)
	-- the way to the price history without a search
	local strip = ns.FlatButton(home, 100, 40)
	strip:SetPoint("BOTTOMLEFT")
	strip:SetPoint("BOTTOMRIGHT")
	strip:SetText(L["Price history: click an item in the results, or here to look one up"])
	strip:SetScript("OnClick", function() ns.ShowBuyTab("Price history") end)
	home.strip = strip
	local function Card(title, all, tip, tab)
		local t = Kit.Table(home, { { title = title, head = "CENTER" }, { title = "", width = 92, justify = "RIGHT" } }, 28)
		t.zebra = true
		local b = ns.FlatButton(t, 40, 18)
		b:SetText(all)
		b:SetWidth(math.ceil(b:GetFontString():GetStringWidth() + 18))
		b:SetPoint("TOPRIGHT", -4, -4)
		b:SetFrameLevel(t:GetFrameLevel() + 5)
		b:SetScript("OnClick", function() ns.ShowBuyTab(tab) end)
		Kit.Tip(b, all, tip)
		t.all = b
		return t
	end
	home.recent = Card(L["Recent"], L["All"], L["The whole search history, with filters and times. Clear it there."], "Search history")
	home.lists = Card(L["Lists"], L["Edit"], L["Your shopping lists: add and remove terms, rename, delete, import and export."], "Shopping lists")
	home.recent:SetPoint("TOPLEFT")
	home.recent:SetPoint("BOTTOMLEFT", strip, "TOPLEFT", 0, 10)
	home.lists:SetPoint("TOPRIGHT")
	home.lists:SetPoint("BOTTOMRIGHT", strip, "TOPRIGHT", 0, 10)
	function home:Refresh()
		local w = max(floor(((parent:GetWidth() or 0) - 10) / 2), 120)
		self.recent:SetWidth(w)
		self.lists:SetWidth(w)
		if ns.FitLine then
			local fs = strip:GetFontString()
			fs:SetWidth(max((parent:GetWidth() or 0) - 24, 100))
			ns.FitLine(fs, L["Price history: click an item in the results, or here to look one up"])
		end
		self.recent:SetRows(S.HomeRecent())
		self.recent:SetEmpty(L["No searches yet."])
		self.lists:SetRows(S.HomeLists())
	end
	home:Hide()
	return home
end

function S.Refresh()
	if not (ui and ui.root:IsVisible() and ns.db) then return end
	local lists = S.Lists()
	sel = min(max(sel, 1), max(#lists, 1))
	ui.lists:SetRows(ListRows())
	ui.lists:SetEmpty(L["No lists yet: make one with +."])
	local l = Current()
	Kit.Fit(ui.name.text, l and l.name or L["Shopping lists"])
	ui.items:SetRows(ItemRows(l))
	ui.items:SetEmpty(l and L["Add search terms above: a name, or shift-click an item."] or L["Make a list first."])
	ui.add:SetEnabled(l ~= nil)
	ui.search:SetEnabled(l ~= nil and l.items and l.items[1] ~= nil)
	ui.quality:SetText(ui.q and S.QUALITIES[ui.q] or L["Any quality"])
	ui.exact:SetChecked(ui.isExact)
	-- recent searches and favourites as chips: favourites first
	local db = DB()
	if not db then return end
	local terms, seen = {}, {}
	for term in pairs(db.favSearches) do terms[#terms + 1] = term seen[term] = true end
	table.sort(terms)
	for _, term in ipairs(db.recentSearches) do if not seen[term] then terms[#terms + 1] = term end end
	Kit.LayChips(ui.chipBar, ui.chips, terms, "term", function(term)
		return (db.favSearches[term] and "|TInterface\\COMMON\\FavoritesIcon:12|t " or "") .. term
	end)
	ui.noRecent:SetShown(terms[1] == nil)
end

local function AddTerm()
	local l = Current()
	if not l then return end
	local text = ui.term:GetText() or ""
	local id = ns.ItemFromText and ns.ItemFromText(text)
	local term = text:match("%[(.-)%]") or text
	term = term:gsub("^%s+", ""):gsub("%s+$", "")
	if term == "" then return end
	local it = { term = term, exact = ui.isExact or nil, id = id, quality = ui.q,
		minLevel = tonumber(ui.minL:GetText()), maxLevel = tonumber(ui.maxL:GetText()),
		maxPrice = ns.ParseMoney and ns.ParseMoney(ui.price:GetText() or "") or nil, qty = tonumber(ui.qty:GetText()) }
	if it.maxPrice == 0 then it.maxPrice = nil end
	l.items[#l.items + 1] = it
	for _, b in ipairs({ ui.term, ui.minL, ui.maxL, ui.price, ui.qty }) do b:SetText("") end
	S.Refresh()
end

local function Labelled(parent, label, width, numeric)
	local box = Kit.Edit(parent, width, numeric)
	local fs = Kit.Text(parent, { color = ns.C.muted, width = width })
	fs:SetPoint("BOTTOMLEFT", box, "TOPLEFT", 2, 2)
	Kit.Fit(fs, label)
	return box
end

local function Build(parent)
	ui = { root = CreateFrame("Frame", nil, parent) }
	local root = ui.root
	root:SetPoint("TOPLEFT", 16, 0)
	root:SetPoint("BOTTOMRIGHT", -16, 0)
	ns.linkBoxes = ns.linkBoxes or {}
	-- left: the lists
	local left = Kit.Panel(root, ns.C.panel)
	left:SetPoint("TOPLEFT", 0, 0)
	left:SetPoint("BOTTOMLEFT", 0, 40)
	left:SetWidth(220)
	local title = Kit.Title(left, L["Lists"], 14)
	title:SetPoint("TOPLEFT", 0, -8)
	title:SetPoint("TOPRIGHT", 0, -8)
	local lists = Kit.Table(left, { { title = L["Name"], head = "CENTER" } }, 36)
	lists:SetPoint("TOPLEFT", 6, -34)
	lists:SetPoint("BOTTOMRIGHT", -6, 40)
	ui.lists = lists
	local tools = {
		{ "list", L["New list"], L["Makes a new, empty list."], S.NewList },
		{ "file", L["Rename"], L["Renames the list shown."], function()
			local l = Current()
			if l then Ask(L["New name:"], l.name, function(name) if name and name ~= "" then l.name = name S.Refresh() end end) end
		end },
		{ "copy", L["Import"], L["Paste a list someone exported (VFSL1:...)."], function()
			Ask(L["Paste the list:"], "", function(text)
				local name, items = S.Import(text)
				if name then S.Save(name, items) S.Refresh() elseif ns.Print then ns.Print(items) end
			end)
		end },
		{ "export", L["Export"], L["Shows the list as a text to copy and share."], function()
			local l = Current()
			if l and ns.ShowCopy then ns.ShowCopy(L["Export"] .. ": " .. l.name, S.Export(l)) end
		end },
		{ "trash", L["Delete"], L["Deletes the list shown."], function()
			local l = Current()
			if not l then return end
			local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
			if UI and UI.Confirm then
				UI:Confirm(ns.ui and ns.ui.T, { title = "VendorFloor", key = "vfShopDel", text = L["Delete the list \"%s\"?"]:format(l.name),
					accept = YES, cancel = NO, onAccept = function()
					-- the list the question names, whichever is picked by now
					for i, x in ipairs(S.Lists()) do
						if x == l then tremove(S.Lists(), i) break end
					end
					S.Refresh()
				end })
			end
		end },
	}
	for i, t in ipairs(tools) do
		local b = Kit.IconButton(left, t[1], t[2], t[3], t[4], 24)
		b:SetPoint("BOTTOM", left, "BOTTOM", (i - 3) * 34, 8)
	end
	-- right: the list's terms
	local right = CreateFrame("Frame", nil, root)
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", 12, 0)
	right:SetPoint("BOTTOMRIGHT", 0, 40)
	local name = Kit.Title(right, "", 15)
	name:SetPoint("TOPLEFT", 0, -8)
	name:SetPoint("TOPRIGHT", 0, -8)
	ui.name = name
	local term = Labelled(right, L["Search term or item"], 200)
	term:SetPoint("TOPLEFT", 0, -52)
	if ns.ItemSuggest then ns.ItemSuggest(term) end
	ns.linkBoxes[term] = true
	ui.term = term
	local minL = Labelled(right, L["Level"], 44, true)
	minL:SetPoint("LEFT", term, "RIGHT", 10, 0)
	local maxL = Kit.Edit(right, 44, true)
	maxL:SetPoint("LEFT", minL, "RIGHT", 4, 0)
	local price = Labelled(right, L["Max price"], 90)
	price:SetPoint("LEFT", maxL, "RIGHT", 10, 0)
	Kit.Tip(price, L["Max price"], L["Per unit, e.g. 1g 20s. Empty: no limit."])
	local qty = Labelled(right, L["Quantity"], 54, true)
	qty:SetPoint("LEFT", price, "RIGHT", 10, 0)
	ui.minL, ui.maxL, ui.price, ui.qty = minL, maxL, price, qty
	local quality = ns.FlatButton(right, 104, 24)
	quality:SetPoint("TOPLEFT", term, "BOTTOMLEFT", 0, -8)
	quality:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	quality:SetScript("OnClick", function(_, button)
		if button == "RightButton" then ui.q = nil
		elseif ui.q == nil then ui.q = 0
		elseif ui.q >= 4 then ui.q = nil
		else ui.q = ui.q + 1 end
		S.Refresh()
	end)
	Kit.Tip(quality, L["Quality"], L["Click: next quality. Right-click: any quality."])
	ui.quality = quality
	local exact = ns.FlatToggle(right, L["Exact name"], 110)
	exact:SetPoint("LEFT", quality, "RIGHT", 8, 0)
	exact:HookScript("OnClick", function(self) ui.isExact = self.GetChecked and self:GetChecked() or nil end)
	ui.exact = exact
	local add = ns.FlatButton(right, 90, 24)
	add:SetPoint("LEFT", exact, "RIGHT", 8, 0)
	add:SetText(L["Add"])
	add:SetScript("OnClick", AddTerm)
	ui.add = add
	term:SetScript("OnEnterPressed", function(self)
		if ns.ItemFieldEnter then ns.ItemFieldEnter(self, AddTerm) else AddTerm() end
	end)
	local items = Kit.Table(right, {
		{ title = L["Search term"] },
		{ title = L["Filters"], width = 160 },
		{ title = L["Max price"], width = 100, justify = "RIGHT" },
		{ title = L["Quantity"], width = 70, justify = "RIGHT" },
	}, 30)
	items:SetPoint("TOPLEFT", 0, -118)
	items:SetPoint("BOTTOMRIGHT", 0, 0)
	ui.items = items
	-- footer: recent searches and the big button
	local search = ns.FlatButton(root, 150, 28, "primary")
	search:SetPoint("BOTTOMRIGHT", 0, 4)
	search:SetText(L["Search list"])
	search:SetScript("OnClick", function() S.SearchList(Current()) end)
	Kit.Tip(search, L["Search list"], L["Searches every term of the list in one go. Every purchase stays one click."])
	ui.search = ns.GoldButton(search)
	local recent = Kit.Text(root, { color = ns.C.muted })
	recent:SetPoint("BOTTOMLEFT", 2, 12)
	recent:SetText(L["Recent:"])
	local bar = CreateFrame("Frame", nil, root)
	bar:SetPoint("LEFT", recent, "RIGHT", 8, 0)
	bar:SetPoint("RIGHT", search, "LEFT", -12, 0)
	bar:SetHeight(24)
	ui.chipBar = bar
	ui.noRecent = Kit.Text(bar, { color = ns.C.muted })
	ui.noRecent:SetPoint("LEFT")
	ui.noRecent:SetText(L["none yet"])
	ui.chips = {}
	for i = 1, 10 do
		local chip = ns.FlatButton(bar, 80, 22)
		chip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		chip:SetScript("OnClick", function(self, button)
			local db = DB()
			if not db then return end
			if button == "RightButton" then
				Toggle(self.term)
			else
				SearchOne(self.term)
			end
		end)
		Kit.Tip(chip, nil, function(self) return { self.term, L["Click: search again."], L["Right-click: keep as a favourite (or drop it)."] } end)
		ui.chips[i] = chip
	end
	root:SetScript("OnShow", S.Refresh)
	return root
end

Kit.Register("Shopping lists", {
	label = L["Shopping lists"], icon = "list", sub = true, -- a page of Search (2.1)
	Build = Build,
	Show = function() if ui then S.Refresh() end end,
	Hide = function() end,
})
