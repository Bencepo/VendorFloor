-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Search groups (2.0.2, Sell > Groups): a name filter, an item type and a level range, e.g.
-- one-hand weapons "of the Monkey", level 1-10. "Search group" reads what is on sale and keeps one
-- sample per item variant: its believable auction house value divided by its vendor price. The
-- group's ratio is the low quarter (25th percentile) of these; each of your items in the group is
-- priced at its own vendor price x the ratio, and goes to the vendor below (vendor price +
-- deposit) / 0.95: unsold, only the deposit is lost.

local _, ns = ...
local GetItemInfo = ns.GetItemInfo
local floor, ceil, max = math.floor, math.ceil, math.max
local ipairs, pairs, select, tonumber, type = ipairs, pairs, select, tonumber, type
local tsort, tremove = table.sort, table.remove
local L = ns.L
local AH = C_AuctionHouse
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local G = {}
ns.Groups = G

G.MIN_SAMPLES = 3   -- fewer items: no group price
G.KEEP_DAYS = 14    -- samples older than this are left out
local MAX_PAGES = 20
local ANSWER_WAIT = 30
local NAME_TRIES = 5

function G.All()
	if not db then return {} end
	db.groups = db.groups or {}
	return db.groups
end

---------------------------------------------------------------------------
-- Item types
---------------------------------------------------------------------------

local WEAPON, ARMOR = 2, 4
local ONE_HAND = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true }
local TWO_HAND = { INVTYPE_2HWEAPON = true }
local RANGED = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true }

local function ClassName(classID)
	local f = C_Item and C_Item.GetItemClassInfo
	return f and f(classID) or nil
end
local function SubName(classID, sub)
	local f = C_Item and C_Item.GetItemSubClassInfo
	return f and f(classID, sub) or nil
end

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
	return list
end

function G.TypeLabel(key)
	for _, t in ipairs(G.Types()) do if t[1] == key then return t[2] end end
	return L["Any item"]
end

local function TypeFits(key, id)
	if not key or key == "any" then return true end
	local get = C_Item and C_Item.GetItemInfoInstant
	if not get then return false end
	local _, _, _, equipLoc, _, classID, sub = get(id)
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

function G.Filters(key)
	if not key or key == "any" then return {} end
	if key == "armor" then return { { classID = ARMOR } } end
	if key == "cloak" then return { { classID = ARMOR, subClassID = 1 } } end
	local kind, n = key:match("^(%a):(%d+)$")
	if kind then return { { classID = kind == "w" and WEAPON or ARMOR, subClassID = tonumber(n) } } end
	return { { classID = WEAPON } }
end

-- Does an item (ID, full name with suffix) belong to a group? nil while its data is not loaded.
function G.Matches(group, id, name)
	if not (group and id and name) then return false end
	local text = (group.text or ""):lower()
	if text ~= "" and not name:lower():find(text, 1, true) then return false end
	if not TypeFits(group.type, id) then return false end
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

-- A group's ratio and the number of samples it rests on (nil with none).
function G.Ratio(group, now)
	local list, oldest = {}, (now or time()) - G.KEEP_DAYS * 86400
	for _, s in pairs(group.samples or {}) do
		if (s.at or 0) >= oldest and (s.ratio or 0) > 0 then list[#list + 1] = s.ratio end
	end
	return G.Quarter(list), #list
end

-- The group that prices an item: the first that fits and has enough samples.
function G.For(id, name)
	for _, group in ipairs(db and db.groups or {}) do
		if G.Matches(group, id, name) then
			local ratio, n = G.Ratio(group)
			if ratio and n >= G.MIN_SAMPLES then return group, ratio, n end
		end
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
		local id = e.key.itemID
		local vendor = select(11, GetItemInfo(id)) or 0
		if vendor > 0 and G.Matches(group, id, e.name) then
			local pk = ns.DealKey(e.key)
			local value = select(4, ns.RobustPrice(id, { pk = pk, low = false })) or e.low
			if value and value > 0 then
				group.samples[pk] = { ratio = value / vendor, at = now }
				n = n + 1
			end
		end
	end
	return n
end

---------------------------------------------------------------------------
-- "Search group": a browse search through the Buy side's queue (Search.lua ns.BuyAsk)
---------------------------------------------------------------------------

local function Status(msg)
	ns.SellStatus(msg)
	if ns.RefreshWindow then ns.RefreshWindow() end
end

local function After(s, fn)
	if C_Timer and C_Timer.After then C_Timer.After(s, fn) end
end

local function Query(group, text)
	return {
		searchString = text,
		minLevel = tonumber(group.min) or 0,
		maxLevel = tonumber(group.max) or 0,
		filters = {},
		itemClassFilters = G.Filters(group.type),
		sorts = ns.SORTS,
	}
end

local Read

local function Ask(run, fn)
	run.sent = false
	run.at = (run.at or 0) + 1
	local at = run.at
	local ok = ns.BuyAsk(function()
		run.sent = true
		fn()
		-- the wait for the answer counts from when the query goes out
		After(ANSWER_WAIT, function()
			if G.run == run and run.at == at then
				G.run = nil
				ns.BuyAnswered()
				Status(L["No answer from the auction house. Search again."])
			end
		end)
	end)
	if not ok then
		G.run = nil
		return Status(L["The auction house must be open."])
	end
end

local function Done(run, list)
	G.run = nil
	local n = G.Sample(run.group, list)
	local ratio, total = G.Ratio(run.group)
	if not ratio then
		Status(L["%s: nothing on sale with a vendor price."]:format(run.group.name))
	elseif total < G.MIN_SAMPLES then
		Status(L["%s: only %d items known, %d needed for a price."]:format(run.group.name, total, G.MIN_SAMPLES))
	else
		Status(L["%s: %d items on sale, group ratio %s."]:format(run.group.name, n, ("%.1f×"):format(ratio)))
	end
end

-- The browse rows with their names; waits a moment for names the client has not loaded yet.
Read = function(run, rows, tries)
	if G.run ~= run then return end
	local list, missing = {}, false
	for _, b in ipairs(rows) do
		local key = b.itemKey
		if type(key) == "table" and key.itemID then
			local info = AH.GetItemKeyInfo and AH.GetItemKeyInfo(key)
			if info and info.itemName and GetItemInfo(key.itemID) then
				list[#list + 1] = { key = key, name = info.itemName, low = b.minPrice }
			else
				missing = true
			end
		end
	end
	if missing and tries < NAME_TRIES and C_Timer and C_Timer.After then
		return After(1, function() Read(run, rows, tries + 1) end)
	end
	-- the auction house may not match a suffix by name: then everything of the type and level
	if not run.all and (run.group.text or "") ~= "" then
		local found = false
		for _, e in ipairs(list) do
			if G.Matches(run.group, e.key.itemID, e.name) then found = true break end
		end
		if not found then
			run.all, run.pages = true, 0
			return Ask(run, function() AH.SendBrowseQuery(Query(run.group, "")) end)
		end
	end
	Done(run, list)
end

function G.Search(group)
	if not group then return false end
	if not ns.ahOpen then Status(L["The auction house must be open."]) return false end
	local run = { group = group, pages = 0 }
	G.run = run
	Status(L["Searching the group %s …"]:format(group.name))
	Ask(run, function() AH.SendBrowseQuery(Query(group, group.text or "")) end)
	return true
end

function G.OnEvent(_, event)
	local run = G.run
	if event == "AUCTION_HOUSE_CLOSED" then
		G.run = nil
		return
	end
	if not (run and run.sent) then return end
	run.sent = false
	run.pages = run.pages + 1
	run.at = run.at + 1 -- the timeout of this query is off
	ns.BuyAnswered()
	if AH.HasFullBrowseResults and not AH.HasFullBrowseResults() and run.pages < MAX_PAGES then
		return Ask(run, AH.RequestMoreBrowseResults)
	end
	Read(run, AH.GetBrowseResults and AH.GetBrowseResults() or {}, 0)
end

if CreateFrame then
	local frame = CreateFrame("Frame")
	for _, e in ipairs({ "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_CLOSED" }) do
		pcall(frame.RegisterEvent, frame, e)
	end
	frame:SetScript("OnEvent", G.OnEvent)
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

function G.Describe(group)
	local text = G.TypeLabel(group.type)
	if (group.text or "") ~= "" then text = text .. " \"" .. group.text .. "\"" end
	return text .. ", " .. G.Levels(group)
end

-- Saves a new group or the changes of one. A changed filter starts its samples again.
function G.Save(group, values)
	local new = not group
	group = group or { samples = {} }
	if not new and (group.text ~= values.text or group.type ~= values.type or group.min ~= values.min or group.max ~= values.max) then
		group.samples = {}
	end
	group.text, group.type, group.min, group.max = values.text, values.type, values.min, values.max
	group.name = values.name ~= "" and values.name or G.Describe(group)
	if new then G.All()[#G.All() + 1] = group end
	G.sel = group
	if ns.RefreshWindow then ns.RefreshWindow() end
	return group
end

function G.Delete(group)
	for i, g in ipairs(G.All()) do
		if g == group then tremove(G.All(), i) break end
	end
	if G.sel == group then G.sel = nil end
	if ns.RefreshWindow then ns.RefreshWindow() end
end

local editor

local function Field(w, y, label, box)
	local fs = w:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	fs:SetPoint("TOPLEFT", 18, y - 6 - w.dy)
	fs:SetText(label)
	box:SetPoint("TOPLEFT", 130, y - w.dy)
end

local function PaintType()
	editor.typeBtn:SetText(G.TypeLabel(editor.type))
end

local function BuildEditor()
	local w = ns.DialogWindow("VendorFloorGroupFrame", 360, 230)
	w:SetPoint("CENTER", 0, 60)
	local Kit = ns.Kit
	w.name = Kit.Edit(w, 210)
	Field(w, -38, L["Name"], w.name)
	w.text = Kit.Edit(w, 210)
	Field(w, -68, L["Name contains"], w.text)
	w.typeBtn = ns.DialogButton(w, 210, 22)
	Field(w, -98, L["Type"], w.typeBtn)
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
	Field(w, -128, L["Level from"], w.min)
	w.max = Kit.Edit(w, 60, true)
	w.max:SetPoint("LEFT", w.min, "RIGHT", 30, 0)
	local dash = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	dash:SetPoint("LEFT", w.min, "RIGHT", 10, 0)
	dash:SetText("–")
	w.save = ns.DialogButton(w, 110, 24)
	w.save:SetPoint("BOTTOMRIGHT", -16, 16)
	w.save:SetText(L["Save group"])
	w.save:SetScript("OnClick", function()
		G.Save(editor.group, {
			name = (editor.name:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", ""),
			text = (editor.text:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", ""),
			type = editor.type,
			min = tonumber(editor.min:GetText()) or 0,
			max = tonumber(editor.max:GetText()) or 0,
		})
		editor:Hide()
	end)
	w.del = ns.DialogButton(w, 110, 24)
	w.del:SetPoint("BOTTOMLEFT", 16, 16)
	w.del:SetText(L["Delete group"])
	w.del:SetScript("OnClick", function()
		local group = editor.group
		local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
		if not (group and UI and UI.Confirm) then return end
		editor:Hide()
		UI:Confirm(ns.ui and ns.ui.T, {
			title = "VendorFloor", key = "groupDelete",
			text = L["Delete the search group %s?"], args = { group.name },
			accept = L["Delete group"],
			onAccept = function() G.Delete(group) end,
		})
	end)
	w:Hide()
	return w
end

function G.Edit(group)
	editor = editor or BuildEditor()
	editor.group = group
	editor.title:SetText(group and L["Edit group"] or L["New search group"])
	editor.name:SetText(group and group.name or "")
	editor.text:SetText(group and group.text or "")
	editor.type = group and group.type or "1h"
	editor.min:SetText(tostring(group and group.min or 1))
	editor.max:SetText(tostring(group and group.max or 10))
	editor.del:SetShown(group ~= nil)
	PaintType()
	editor:Show()
end

---------------------------------------------------------------------------
-- The tab
---------------------------------------------------------------------------

-- Your items of a group, each with its price as the Sell tab posts it.
function G.BagRows(group)
	local out = {}
	for _, r in ipairs(ns.SellScan and ns.SellScan() or {}) do
		if G.Matches(group, r.id, r.name) then
			local p = ns.SellPlan(r)
			local vendor = select(11, GetItemInfo(r.id)) or 0
			out[#out + 1] = { row = r, plan = p, level = select(5, GetItemInfo(r.id)) or 0, vendor = vendor,
				loss = p.post > 0 and floor(p.postDeposit / p.post + 0.5) or p.postDeposit }
		end
	end
	return out
end

-- "Post next": the Sell page on the first item of the group that is not held, its low searched.
-- Posting it takes the next click on the button.
function G.PostNext(group)
	for _, e in ipairs(G.BagRows(group)) do
		if not ns.sell.handled[e.row.key] and not e.plan.hold then
			ns.SetSellPage("sell")
			ns.sell.sel = e.row
			ns.SellSearch(e.row)
			return e.row
		end
	end
	Status(L["%s: nothing in your bags to post."]:format(group.name))
end

local page

local function Build()
	local f = ns.ui
	local body = f and f.body
	if not body then return nil end
	local Kit, C = ns.Kit, ns.C
	page = CreateFrame("Frame", nil, body, "BackdropTemplate")
	if f.modern then
		page:SetPoint("TOPLEFT", body, "TOPLEFT", 1, -44)
		page:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -1, 1)
	else
		page:SetPoint("TOPLEFT", f.listInset, "TOPLEFT", 0, 0) -- beside the tabs on the left
		page:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
	end
	page:SetFrameLevel(body:GetFrameLevel() + 30)
	ns.Flat(page, C.bg, { 0, 0, 0, 0 })
	page:EnableMouse(true)
	page:EnableMouseWheel(true)
	page:SetScript("OnMouseWheel", function() end)

	page.list = Kit.Table(page, { { title = L["Group"] }, { title = L["Items"], width = 46, justify = "RIGHT" } }, 26)
	page.list:SetPoint("TOPLEFT", 10, -8)
	page.list:SetPoint("BOTTOMLEFT", 10, 64)
	page.list:SetWidth(170)
	page.list:SetEmpty(L["No search group yet."])
	page.new = ns.FlatButton(page, 170, 24)
	page.new:SetPoint("BOTTOMLEFT", 10, 34)
	page.new:SetText(L["+ New group"])
	page.new:SetScript("OnClick", function() G.Edit(nil) end)

	page.title = Kit.Text(page, { template = "GameFontNormal" })
	page.title:SetPoint("TOPLEFT", page.list, "TOPRIGHT", 12, -2)
	page.edit = ns.FlatButton(page, 70, 20)
	page.edit:SetPoint("TOPRIGHT", -10, -6)
	page.edit:SetText(L["Edit"])
	page.edit:SetScript("OnClick", function() if G.sel then G.Edit(G.sel) end end)
	page.title:SetPoint("RIGHT", page.edit, "LEFT", -8, 0)
	page.info = Kit.Text(page, { color = C.muted })
	page.info:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -6)
	page.info:SetPoint("RIGHT", page, "RIGHT", -10, 0)

	page.items = Kit.Table(page, {
		{ title = L["Item"] },
		{ title = L["Lv"], width = 34, justify = "RIGHT" },
		{ title = L["Vendor"], width = 68, justify = "RIGHT" },
		{ title = L["Floor"], width = 68, justify = "RIGHT" },
		{ title = L["Price"], width = 72, justify = "RIGHT" },
		{ title = L["Loss"], width = 56, justify = "RIGHT" },
	}, 26)
	page.items:SetPoint("TOPLEFT", page.list, "TOPRIGHT", 12, -44)
	page.items:SetPoint("BOTTOMRIGHT", -10, 64)

	page.search = ns.FlatButton(page, 130, 24, "primary")
	page.search:SetPoint("BOTTOMRIGHT", -10, 34)
	page.search:SetText(L["Search group"])
	page.search:SetScript("OnClick", function() if G.sel then G.Search(G.sel) end end)
	page.post = ns.FlatButton(page, 110, 24)
	page.post:SetPoint("RIGHT", page.search, "LEFT", -8, 0)
	page.post:SetText(L["Post next"])
	page.post:SetScript("OnClick", function() if G.sel then G.PostNext(G.sel) end end)

	page.status = Kit.Text(page, {})
	page.status:SetPoint("BOTTOMLEFT", 10, 10)
	page.status:SetPoint("RIGHT", page, "RIGHT", -10, 0)
	page:Hide()
	G.page = page
	return page
end

function G.Refresh()
	ns.cachedView, ns.cachedCraft, ns.cachedSell, ns.cachedStats = {}, false, false, true
	if not (page and ns.ui) then return end
	local Kit = ns.Kit
	local groups = G.All()
	local found = false
	for _, g in ipairs(groups) do if g == G.sel then found = true end end
	if not found then G.sel = groups[1] end
	local rows = {}
	for _, g in ipairs(groups) do
		local _, n = G.Ratio(g)
		rows[#rows + 1] = { cells = { g.name, tostring(n) }, tint = g == G.sel and { 1, 0.85, 0.4, 0.14 } or nil,
			onClick = function() G.sel = g ns.RefreshWindow() end,
			tip = function() return { g.name, G.Describe(g) } end }
	end
	page.list:SetRows(rows)
	local group = G.sel
	page.edit:SetShown(group ~= nil)
	page.search:SetShown(group ~= nil)
	page.post:SetShown(group ~= nil)
	ns.FitLine(page.status, ns.sideStatus.sell or "")
	if not group then
		ns.FitLine(page.title, L["Search groups"])
		ns.FitLine(page.info, L["A group prices similar items by their vendor price. Add one with + New group."])
		page.items:SetRows({})
		page.items:SetEmpty("")
		return
	end
	ns.FitLine(page.title, G.Describe(group))
	local ratio, n = G.Ratio(group)
	if not ratio then
		ns.FitLine(page.info, L["No prices yet: click Search group."])
	elseif n < G.MIN_SAMPLES then
		ns.FitLine(page.info, L["%d items known, %d needed: click Search group."]:format(n, G.MIN_SAMPLES))
	else
		ns.FitLine(page.info, L["Ratio %s of vendor price · %d items · floor (vendor + deposit) ÷ 0.95"]:format(("%.1f×"):format(ratio), n))
	end
	local items = {}
	for _, e in ipairs(G.BagRows(group)) do
		local r, p = e.row, e.plan
		local price = not p.price and "–" or p.vendor and L["Vendor it"] or p.hold and L["hold"] or Kit.Money(p.price)
		items[#items + 1] = { cells = { r.link or r.name, tostring(e.level), Kit.Money(e.vendor), Kit.Money(p.floor or p.breakEven),
			price, Kit.Money(e.loss) }, icon = r.icon, itemID = r.id, link = r.link,
			tip = function() return { r.name, { L["Set by"], ns.SellRuleText(p) or "–" }, { L["Loss if unsold (deposit)"], Kit.Money(e.loss) } } end }
	end
	page.items:SetRows(items)
	page.items:SetEmpty(L["Nothing of this group in your bags."])
end

-- Shown on Sell > Groups only (UI.lua ns.Refresh).
function G.Show(on)
	if on and not page then Build() end
	if not page then return end
	page:SetShown(on and true or false)
end
