-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Round 13 (Ben, Dec 25): the search history is a tab of the Buy side of its own, right after
-- Search, instead of chips next to the Search button; and the Buy search box suggests while typing.
-- - Tab "Search history": term, filters and time of each search (Shopping.lua keeps them,
--   ns.AddRecentSearch); a click runs it again on the Search tab, a right-click removes it,
--   "Clear history" empties it (after a question).
-- - Suggestions (ns.SearchSuggest(box), from Search.lua's BuildSearch): matching history terms
--   first, then item names, the same list as the watchlist's item field (Lists.lua Suggest and its
--   name index). 0.15 s after the last key, at most 8; Up/Down choose, Enter takes, Esc closes.

local _, ns = ...
local floor = math.floor
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local Kit = ns.Kit

local H = {}
ns.SearchHistory = H
H.MAX_SUGGEST = 8
H.DELAY = 0.15
H.MIN_CHARS = 2

local ui

local function Shop() return ns.Shopping end
local function List() local S = Shop() return S and S.History() or {} end

-- "just now", "5 min ago", "3 h ago", "2 days ago"; "–" without a time (searches of older versions).
function H.Age(at, now)
	if type(at) ~= "number" then return "–" end
	local sec = math.max((now or time()) - at, 0)
	if sec < 90 then return L["just now"] end
	if sec < 5400 then return L["%d min ago"]:format(floor(sec / 60 + 0.5)) end
	if sec < 129600 then return L["%d h ago"]:format(floor(sec / 3600 + 0.5)) end
	return L["%d days ago"]:format(floor(sec / 86400 + 0.5))
end

-- The last part of a category path ("Armor\1Cloth" -> "Cloth").
local function CatName(path)
	if type(path) ~= "string" then return nil end
	return path:match("([^\1]+)$")
end

-- A short text of an entry's filters.
function H.FilterText(f)
	if type(f) ~= "table" then return "" end
	local parts = {}
	if f.cat then parts[#parts + 1] = CatName(f.cat) end
	if f.exact then parts[#parts + 1] = L["exact"] end
	if f.minLevel or f.maxLevel then parts[#parts + 1] = L["level %s–%s"]:format(f.minLevel or "1", f.maxLevel or "∞") end
	if f.quality then
		local S = Shop()
		local q = S and S.QUALITIES and S.QUALITIES[f.quality]
		parts[#parts + 1] = type(q) == "string" and q or tostring(f.quality)
	end
	if f.usable then parts[#parts + 1] = L["Usable only"] end
	return table.concat(parts, " · ")
end

-- The category node of a saved path, or nil (the tree is read from the game when missing).
local function FindNode(path)
	local S = ns.shop
	if not (S and type(path) == "string") then return nil end
	if not (S.nodes and S.nodes[1]) and S.ReadCategories then S.nodes = S.ReadCategories() end
	local function walk(list)
		for _, n in ipairs(list or {}) do
			if n.path == path then return n end
			if n.children then
				local hit = walk(n.children)
				if hit then return hit end
			end
		end
	end
	return walk(S.nodes)
end

-- Runs an entry again on the Search tab: its term, filters and category.
function H.Run(e)
	if type(e) ~= "table" or type(e.term) ~= "string" then return end
	local S, f = ns.shop, e.f or {}
	if ns.ShowBuyTab then ns.ShowBuyTab("Search") end
	if not S then return end
	S.batch, S.maxPrice = nil, nil
	if S.ApplyFilters then S.ApplyFilters({ exact = f.exact, minLevel = f.minLevel, maxLevel = f.maxLevel, quality = f.quality }) end
	S.usable = f.usable and true or false
	S.node = f.cat and FindNode(f.cat) or nil
	if S.PaintFilters then S.PaintFilters() end
	if S.box then S.box:SetText(e.term) end
	S.Search(e.term)
end

function H.Remove(i)
	local S = Shop()
	if S then S.RemoveHistory(i) end
	H.Refresh()
	if ns.RefreshShop then ns.RefreshShop() end -- the start page of Search
end

function H.Clear()
	local S = Shop()
	if S then S.ClearHistory() end
	H.Refresh()
	if ns.RefreshShop then ns.RefreshShop() end
end

-- From Shopping.lua after each new search.
function H.Changed() if ui and ui.root:IsVisible() then H.Refresh() end end

---------------------------------------------------------------------------
-- Suggestions for the search box
---------------------------------------------------------------------------

-- History terms for the typed text (starting with it first, then containing it), then item names
-- (Lists.lua's index: starting with it, then containing it), without doubles, at most 8.
-- items: optional list of item matches (for the tests); else ns.ItemMatches.
function H.Suggestions(text, items)
	text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local lower = text:lower()
	local out, seen = {}, {}
	if #lower < H.MIN_CHARS or lower:find("|H", 1, true) then return out end
	local inner = {}
	for _, e in ipairs(List()) do
		local term = type(e) == "table" and e.term
		if type(term) == "string" and not seen[term:lower()] then
			local at = term:lower():find(lower, 1, true)
			if at == 1 then
				seen[term:lower()] = true
				out[#out + 1] = { name = term, history = true, sub = H.FilterText(e.f) }
			elseif at then
				seen[term:lower()] = true
				inner[#inner + 1] = { name = term, history = true, sub = H.FilterText(e.f) }
			end
		end
		if #out >= H.MAX_SUGGEST then break end
	end
	for _, it in ipairs(inner) do
		if #out >= H.MAX_SUGGEST then break end
		out[#out + 1] = it
	end
	if #out < H.MAX_SUGGEST then
		items = items or (ns.ItemMatches and ns.ItemMatches(text)) or {}
		for _, it in ipairs(items) do
			if #out >= H.MAX_SUGGEST then break end
			local key = type(it.name) == "string" and it.name:lower()
			if key and not seen[key] then
				seen[key] = true
				out[#out + 1] = { name = it.name, icon = it.icon, id = it.id }
			end
		end
	end
	return out
end

local HISTORY_ICON = "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\clock"

-- Attaches the suggestion list to the Buy search box. Enter with a suggestion chosen (Up/Down or
-- the mouse) searches that one; without, the typed text as before.
function ns.SearchSuggest(box)
	if not ns.ItemSuggest then return nil end
	local list = ns.ItemSuggest(box, {
		delay = H.DELAY, noPreselect = true,
		source = function(text)
			local out = H.Suggestions(text)
			for _, it in ipairs(out) do if it.history then it.icon = HISTORY_ICON end end
			return out
		end,
		onTake = function(it)
			box:ClearFocus()
			if ns.shop and ns.shop.Search then ns.shop.Search(it.name) end
		end,
	})
	if not list then return nil end
	list:SetWidth(box:GetWidth() + 12)
	local enter = box:GetScript("OnEnterPressed")
	box:SetScript("OnEnterPressed", function(self)
		if list:IsShown() and list.sel and list.sel > 0 and list:Take() then return end
		list:Hide()
		if enter then enter(self) end
	end)
	-- names of items not loaded yet are asked for while the box has the focus (as in the watchlist)
	if ns.listsTest and ns.listsTest.Focus then ns.listsTest.Focus(box, list) end
	return list
end

---------------------------------------------------------------------------
-- The tab
---------------------------------------------------------------------------

local function Rows()
	local rows, now = {}, time()
	for i, e in ipairs(List()) do
		rows[#rows + 1] = {
			cells = { e.term or "?", H.FilterText(e.f), H.Age(e.at, now) },
			colors = { nil, ns.C and ns.C.muted, ns.C and ns.C.muted },
			onClick = function(_, button)
				if button == "RightButton" then H.Remove(i) else H.Run(e) end
			end,
			tip = function()
				return { e.term or "?", L["Click: search again on the Search tab."], L["Right-click: remove from the history."] }
			end,
		}
	end
	return rows
end

function H.Refresh()
	if not ui then return end
	local n = #List()
	ui.table:SetRows(Rows())
	ui.table:SetEmpty(L["No searches yet. What you search on the Search tab shows here."])
	ui.clear:SetEnabled(n > 0)
	Kit.Fit(ui.count, n == 1 and L["1 search"] or L["%d searches"]:format(n))
end

local function Build(parent)
	local root = CreateFrame("Frame", nil, parent)
	root:SetPoint("TOPLEFT", 16, -12)
	root:SetPoint("BOTTOMRIGHT", -16, 8)
	ui = { root = root }
	local title = Kit.Title(root, L["Search history"])
	title:SetPoint("TOPLEFT", 0, 0)
	title:SetPoint("TOPRIGHT", 0, 0)
	local t = Kit.Table(root, {
		{ title = L["Search term"] },
		{ title = L["Filters"], width = 240 },
		{ title = L["When"], width = 110, justify = "RIGHT" },
	}, 28)
	t:SetPoint("TOPLEFT", 0, -28)
	t:SetPoint("BOTTOMRIGHT", 0, 40)
	ui.table = t
	local clear = ns.FlatButton(root, 130, 28)
	clear:SetPoint("BOTTOMRIGHT", 0, 4)
	clear:SetText(L["Clear history"])
	if ns.FitButton then ns.FitButton(clear, 130) end
	clear:SetScript("OnClick", function()
		local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
		if UI and UI.Confirm then
			UI:Confirm(ns.ui and ns.ui.T, { title = "VendorFloor", key = "vfHistoryClear",
				text = L["Clear the whole search history?"], accept = YES, cancel = NO, onAccept = H.Clear })
		else
			H.Clear()
		end
	end)
	Kit.Tip(clear, L["Clear history"], L["Removes every search of the history. Favourites stay."])
	ui.clear = clear
	local count = Kit.Text(root, { color = ns.C and ns.C.muted })
	count:SetPoint("BOTTOMLEFT", 2, 12)
	count:SetPoint("RIGHT", clear, "LEFT", -12, 0)
	ui.count = count
	local hint = Kit.Text(root, { color = ns.C and ns.C.muted, justify = "RIGHT" })
	hint:SetPoint("BOTTOMRIGHT", clear, "BOTTOMLEFT", -12, 8)
	hint:SetPoint("LEFT", count, "LEFT", 90, 0)
	Kit.Fit(hint, L["Click: search again. Right-click: remove."])
	ui.hint = hint
	root:SetScript("OnShow", H.Refresh)
	H.Refresh()
	return root
end

-- Registered before the Shopping lists tab (the .toc loads this file first): right after Search.
Kit.Register("Search history", {
	label = L["Search history"], icon = "clock", sub = true, -- a page of Search (2.1)
	Build = Build,
	Show = function() H.Refresh() end,
	Hide = function() end,
})

-- For the tests.
H.Rows = Rows
