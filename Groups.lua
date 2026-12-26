-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Groups (2.0.2, Buy > Groups): a name filter, an item type and a level range, e.g. one-hand
-- weapons "of the Monkey", level 1-10, and an optional minimum profit. "Search group" reads what is
-- on sale. The group's ratio is the low quarter (25th percentile) of believable auction house value
-- ÷ vendor price over the items found; an item's group price is its vendor price x that ratio.
-- What is listed below its group price is a candidate to buy, one click per purchase. The Sell side
-- posts your own items of a group at the group price, and they go to the vendor below (vendor price +
-- deposit) / 0.95. No built-in groups: you make them or import a text (VFG1:).

local _, ns = ...
local GetItemInfo = ns.GetItemInfo
local floor, ceil, max = math.floor, math.ceil, math.max
local ipairs, pairs, select, tonumber, type = ipairs, pairs, select, tonumber, type
local tsort, tremove = table.sort, table.remove
local wipe = wipe
local L = ns.L
local AH = C_AuctionHouse
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local G = { found = {} } -- found: group -> its candidates of the last search
ns.Groups = G

G.MIN_SAMPLES = 3   -- fewer items: no group price
G.KEEP_DAYS = 14    -- samples older than this are left out
local MAX_PAGES = 40
local MAX_DRILL = 100 -- item searches for the variants of gear the item list does not name
local ANSWER_WAIT = 30
local NAME_TRIES = 10
local CUT = ns.AH_CUT or 0.95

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
			-- variants read from one item's auctions share its key: their own low, kept by name
			local value = not e.drilled and select(4, ns.RobustPrice(id, { pk = pk, low = false })) or e.low
			if e.drilled then pk = pk .. ":" .. e.name end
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
--
-- The auction house is asked for the group's type and levels without a name: it does not find a
-- suffix ("of the Monkey") as a search text. The name is matched here. Where the item list does not
-- tell variants apart, each fitting piece of gear is searched and its auctions' own names decide.
---------------------------------------------------------------------------

local function Status(msg)
	ns.ShopStatus(msg)
	if ns.RefreshWindow then ns.RefreshWindow() end
end

local function After(s, fn)
	if C_Timer and C_Timer.After then C_Timer.After(s, fn) end
end

function G.Query(group)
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
		itemClassFilters = G.Filters(group.type),
		sorts = ns.SORTS,
	}
end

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

-- What of the items found is listed below its group price, the most profitable first.
-- profit: the group price after the 5 % cut minus the listing price.
function G.Candidates(group, list, ratio)
	local out = {}
	if not ratio then return out end
	for _, e in ipairs(list) do
		local id = e.key.itemID
		local vendor = select(11, GetItemInfo(id)) or 0
		if vendor > 0 and e.low and e.low > 0 and G.Matches(group, id, e.name) then
			local price = floor(vendor * ratio)
			local profit = floor(price * CUT) - e.low
			local least = tonumber(group.minProfit) or 0
			if e.low < price and (least <= 0 or profit >= least) then
				out[#out + 1] = { key = e.key, id = id, name = e.name, unit = e.low, qty = e.qty or 1, price = price, profit = profit,
					link = e.link, drilled = e.drilled, icon = e.icon, commodity = e.commodity, level = select(5, GetItemInfo(id)),
					usual = ns.shop and ns.shop.Usual and ns.shop.Usual(e.key, id) or nil }
			end
		end
	end
	tsort(out, function(x, y)
		if x.profit ~= y.profit then return x.profit > y.profit end
		return x.name < y.name
	end)
	return out
end

local function Done(run)
	G.run = nil
	local group, list = run.group, run.list
	G.Sample(group, list)
	local ratio, total = G.Ratio(group)
	if total < G.MIN_SAMPLES then ratio = nil end
	local found = G.Candidates(group, list, ratio)
	G.found[group] = found
	if G.pick then G.pick = nil end
	if total == 0 then
		Status(L["%s: nothing on sale with a vendor price."]:format(group.name))
	elseif not ratio then
		Status(L["%s: only %d items known, %d needed for a price."]:format(group.name, total, G.MIN_SAMPLES))
	else
		Status(L["%s: %d below the group price (ratio %s)."]:format(group.name, #found, ("%.1f×"):format(ratio)))
	end
end

local Drill

-- The next piece of gear whose auctions are read for their variants.
Drill = function(run)
	if G.run ~= run then return end
	local key = tremove(run.drill, 1)
	if not key then return Done(run) end
	run.drilling = key
	Status(L["Searching the group %s: %d items to open …"]:format(run.group.name, #run.drill + 1))
	Ask(run, function() AH.SendSearchQuery(key, ns.SORTS, true) end)
end

-- The auctions of one item, one entry per variant name (your own left out).
local function ReadVariants(run, key)
	local mine = ns.OwnInResults and ns.OwnInResults(key) or {}
	local byName = {}
	for i = 1, (AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(key) or 0) do
		local info = AH.GetItemSearchResultInfo(key, i)
		local buyout = info and info.buyoutAmount
		local name = info and info.itemLink and info.itemLink:match("|h%[(.-)%]|h")
		local n = info and (info.quantity or 1) - (mine[i] or (info.containsOwnerItem and info.quantity) or 0) or 0
		if info and buyout and buyout > 0 and name and name ~= "" and n > 0 then
			local unit = floor((ns.ItemResultUnit(info.itemLink, buyout, info.quantity)))
			local e = byName[name]
			if not e then
				e = { key = key, name = name, low = unit, qty = 0, link = info.itemLink, drilled = true, commodity = false,
					icon = select(10, GetItemInfo(key.itemID)) }
				byName[name] = e
				run.list[#run.list + 1] = e
			end
			e.qty = e.qty + n
			if unit < e.low then e.low, e.link = unit, info.itemLink end
		end
	end
end

-- The browse rows with their names; waits a moment for names the client has not loaded yet.
local function Read(run, rows, tries)
	if G.run ~= run then return end
	local list, missing, variants = {}, false, false
	for _, b in ipairs(rows) do
		local key = b.itemKey
		if type(key) == "table" and key.itemID then
			if (key.itemSuffix or 0) ~= 0 then variants = true end
			local info = AH.GetItemKeyInfo and AH.GetItemKeyInfo(key)
			if info and info.itemName and GetItemInfo(key.itemID) then
				list[#list + 1] = { key = key, name = info.itemName, low = b.minPrice, qty = b.totalQuantity,
					icon = info.iconFileID, commodity = info.isCommodity and true or false }
			else
				missing = true
			end
		end
	end
	if missing and tries < NAME_TRIES and C_Timer and C_Timer.After then
		return After(0.5, function() Read(run, rows, tries + 1) end)
	end
	run.list, run.drill = list, {}
	-- no row carries a suffix, yet a name is asked for: open the gear whose own name lacks it
	local text = (run.group.text or ""):lower()
	if text ~= "" and not variants then
		local any = { type = run.group.type, min = run.group.min, max = run.group.max }
		local get = C_Item and C_Item.GetItemInfoInstant
		for _, e in ipairs(list) do
			local classID = get and select(6, get(e.key.itemID))
			if (classID == 2 or classID == 4) and #run.drill < MAX_DRILL and not e.name:lower():find(text, 1, true)
				and G.Matches(any, e.key.itemID, e.name) then
				run.drill[#run.drill + 1] = e.key
			end
		end
	end
	Drill(run)
end

function G.Search(group)
	if not group then return false end
	if not ns.ahOpen then Status(L["The auction house must be open."]) return false end
	local run = { group = group, pages = 0 }
	G.run = run
	G.found[group], G.pick = nil, nil
	Status(L["Searching the group %s …"]:format(group.name))
	Ask(run, function() AH.SendBrowseQuery(G.Query(group)) end)
	return true
end

function G.OnEvent(_, event, arg)
	local run = G.run
	if event == "AUCTION_HOUSE_CLOSED" then
		G.run, G.pick = nil, nil
		wipe(G.found)
		return
	end
	if not (run and run.sent) then return end
	if event == "ITEM_SEARCH_RESULTS_UPDATED" then
		local key = run.drilling
		if not (key and type(arg) == "table" and arg.itemID == key.itemID) then return end
		run.sent, run.drilling = false, nil
		run.at = run.at + 1
		ns.BuyAnswered()
		ReadVariants(run, key)
		return Drill(run)
	end
	if run.drilling or run.list then return end
	run.sent = false
	run.pages = run.pages + 1
	run.at = run.at + 1 -- the timeout of this query is off
	ns.BuyAnswered()
	if AH.HasFullBrowseResults and not AH.HasFullBrowseResults() and run.pages < MAX_PAGES then
		Status(L["Searching the group %s …"]:format(run.group.name))
		return Ask(run, AH.RequestMoreBrowseResults)
	end
	Read(run, AH.GetBrowseResults and AH.GetBrowseResults() or {}, 0)
end

if CreateFrame then
	local frame = CreateFrame("Frame")
	for _, e in ipairs({ "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
		"ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_CLOSED" }) do
		pcall(frame.RegisterEvent, frame, e)
	end
	frame:SetScript("OnEvent", G.OnEvent)
end

---------------------------------------------------------------------------
-- Buying: a row opens that item's auctions, the button buys one (Search.lua does the purchase)
---------------------------------------------------------------------------

function G.Select(c)
	if not (c and ns.ahOpen and ns.shop) then return end
	G.pick = c
	ns.shop.Open(c)
end

-- The auction the button buys: the cheapest of others, of exactly this variant.
function G.PickFor(c)
	local S = ns.shop
	if not (S and S.sel == c) then return nil end
	for _, a in ipairs(S.listings or {}) do
		local name = a.link and a.link:match("|h%[(.-)%]|h")
		if (a.own or 0) == 0 and (not c.drilled or name == c.name) then return a end
	end
	return nil
end

local function Reading()
	local S = ns.shop
	return S.loading or S.inflight == "listing" or (S.pending and S.pending.kind == "listing") and true or false
end

-- The price now once the auctions are read, else the one of the search; nil: none left.
function G.Now(c)
	local S = ns.shop
	if not (S and S.sel == c) or Reading() then return c.unit end
	local a = G.PickFor(c)
	return a and a.unit or nil
end

function G.ButtonState()
	local S, c = ns.shop, G.pick
	if not (S and c and S.sel == c) then return L["Select an item"], false end
	if Reading() then return L["Searching …"], false end
	local a = G.PickFor(c)
	if not a then return L["None for sale"], false end
	if not c.commodity then S.pick = a end
	if a.unit >= c.price and S.buying ~= "quote" and S.buying ~= "confirming" then return L["Now above the group price"], false end
	return S.ButtonState()
end

function G.Buy()
	local _, on = G.ButtonState()
	if on then ns.shop.Action() end
end

---------------------------------------------------------------------------
-- The text of a group, to share and import: VFG1:name=…;text=…;type=…;min=…;max=…;profit=…
-- Read by pattern only, never run; anything unknown or out of range is refused.
---------------------------------------------------------------------------

local TAG, MAX_LEN, MAX_NAME = "VFG1", 600, 80

local function Escape(v)
	return (tostring(v or ""):gsub("[%%;=|%c]", function(ch) return ("%%%02X"):format(ch:byte()) end))
end

function G.Export(group)
	local parts = { "name=" .. Escape(group.name), "text=" .. Escape(group.text), "type=" .. Escape(group.type or "any"),
		"min=" .. floor(tonumber(group.min) or 0), "max=" .. floor(tonumber(group.max) or 0) }
	if (tonumber(group.minProfit) or 0) > 0 then parts[#parts + 1] = "profit=" .. floor(group.minProfit) end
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

local KNOWN = { name = "text", text = "text", type = "type", min = 100, max = 100, profit = 999999999 }

-- The values of a group text, or nil and why not.
function G.Parse(input)
	local bad = L["This is not a VendorFloor group."]
	if type(input) ~= "string" then return nil, bad end
	input = input:gsub("^%s+", ""):gsub("%s+$", "")
	if #input > MAX_LEN then return nil, bad end
	local tag, rest = input:match("^(VFG%d+):(.+)$")
	if not tag then return nil, bad end
	if tag ~= TAG then return nil, L["This group comes from a newer VendorFloor: please update."] end
	local v = {}
	for part in (rest .. ";"):gmatch("(.-);") do
		local k, value = part:match("^(%a+)=(.*)$")
		local rule = k and KNOWN[k]
		if not rule or v[k] ~= nil then return nil, bad end
		if value:gsub("%%%x%x", ""):find("%", 1, true) then return nil, bad end
		value = value:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
		if rule == "text" then
			if #value > MAX_NAME or value:find("[|%c]") then return nil, bad end
		elseif rule == "type" then
			if not G.ValidType(value) then return nil, bad end
		else
			local n = value:match("^%d+$") and tonumber(value)
			if not n or n > rule then return nil, bad end
			value = n
		end
		v[k] = value
	end
	if not v.type then return nil, bad end
	v.min, v.max = v.min or 0, v.max or 0
	if v.max > 0 and v.max < v.min then return nil, bad end
	return { name = v.name or "", text = v.text or "", type = v.type, min = v.min, max = v.max, minProfit = v.profit or 0 }
end

function G.Import(input)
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
	G.found[group], G.pick = nil, nil
	group.minProfit = tonumber(values.minProfit) or 0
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
	G.found[group], G.pick = nil, nil
	if G.run and G.run.group == group then
		G.run = nil
		ns.BuyAnswered()
	end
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
	local w = ns.DialogWindow("VendorFloorGroupFrame", 360, 260)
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
	w.profit = Kit.Edit(w, 100)
	Field(w, -158, L["Min. profit"], w.profit)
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
			minProfit = ns.ParseMoney(editor.profit:GetText() or "") or 0,
		})
		editor:Hide()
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
	editor.profit:SetText((group and group.minProfit or 0) > 0 and ns.PlainMoney(group.minProfit) or "")
	PaintType()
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

function G.AskImport()
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (UI and UI.Confirm) then return end
	UI:Confirm(ns.ui and ns.ui.T, {
		title = "VendorFloor", key = "groupImport", width = 440,
		text = L["Paste a group someone exported (VFG1:...)."],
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

local function Build(parent)
	local Kit, C = ns.Kit, ns.C
	local root = CreateFrame("Frame", nil, parent)
	root:SetPoint("TOPLEFT", 16, -12)
	root:SetPoint("BOTTOMRIGHT", -16, 8)
	page = { root = root }

	local list = Kit.Table(root, { { title = L["Group"] }, { title = L["Finds"], width = 56, justify = "RIGHT" } }, 26)
	list:SetPoint("TOPLEFT", 0, 0)
	list:SetPoint("BOTTOMLEFT", 0, 68)
	list:SetWidth(190)
	list:SetEmpty(L["No search group yet."])
	page.list = list
	page.new = Button(root, 190, L["+ New group"], function() G.Edit(nil) end)
	page.new:SetPoint("BOTTOMLEFT", 0, 36)
	page.import = Button(root, 190, L["Import"], G.AskImport)
	page.import:SetPoint("BOTTOMLEFT", 0, 6)

	page.del = Button(root, 80, L["Delete"], function() G.AskDelete(G.sel) end)
	page.del:SetPoint("TOPRIGHT", 0, 0)
	page.export = Button(root, 80, L["Export"], function()
		if G.sel and ns.ShowCopy then ns.ShowCopy(L["Export"] .. ": " .. G.sel.name, G.Export(G.sel)) end
	end)
	page.export:SetPoint("RIGHT", page.del, "LEFT", -6, 0)
	page.edit = Button(root, 80, L["Edit"], function() if G.sel then G.Edit(G.sel) end end)
	page.edit:SetPoint("RIGHT", page.export, "LEFT", -6, 0)
	page.title = Kit.Text(root, { template = "GameFontNormal" })
	page.title:SetPoint("TOPLEFT", list, "TOPRIGHT", 12, -5)
	page.title:SetPoint("RIGHT", page.edit, "LEFT", -8, 0)
	page.info = Kit.Text(root, { color = C.muted })
	page.info:SetPoint("TOPLEFT", list, "TOPRIGHT", 12, -30)
	page.info:SetPoint("RIGHT", root, "RIGHT", 0, 0)

	page.items = Kit.Table(root, {
		{ title = L["Item"] },
		{ title = L["Lv"], width = 34, justify = "RIGHT" },
		{ title = L["Price"], width = 92, justify = "RIGHT" },
		{ title = L["Group price"], width = 92, justify = "RIGHT" },
		{ title = L["Profit"], width = 104, justify = "RIGHT" },
	}, 28)
	page.items:SetPoint("TOPLEFT", list, "TOPRIGHT", 12, -48)
	page.items:SetPoint("BOTTOMRIGHT", 0, 68)

	page.buy = Button(root, 190, L["Select an item"], function() G.Buy() end, "primary")
	page.buy:SetPoint("BOTTOMRIGHT", 0, 36)
	page.search = Button(root, 130, L["Search group"], function() if G.sel then G.Search(G.sel) end end)
	page.search:SetPoint("RIGHT", page.buy, "LEFT", -8, 0)
	page.status = Kit.Text(root, {})
	page.status:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 12, -60)
	page.status:SetPoint("RIGHT", root, "RIGHT", 0, 0)
	G.page = page
	root:SetScript("OnShow", G.Refresh)
	G.Refresh()
	return root
end

function G.Refresh()
	if not page then return end
	local Kit = ns.Kit
	local groups = G.All()
	local found = false
	for _, g in ipairs(groups) do if g == G.sel then found = true end end
	if not found then G.sel = groups[1] end
	local rows = {}
	for _, g in ipairs(groups) do
		rows[#rows + 1] = { cells = { g.name, G.found[g] and tostring(#G.found[g]) or "–" },
			tint = g == G.sel and { 1, 0.85, 0.4, 0.14 } or nil,
			onClick = function() G.sel, G.pick = g, nil ns.RefreshWindow() end,
			tip = function() return { g.name, G.Describe(g) } end }
	end
	page.list:SetRows(rows)
	local group = G.sel
	for _, b in ipairs({ page.edit, page.export, page.del, page.search, page.buy }) do b:SetShown(group ~= nil) end
	ns.FitLine(page.status, ns.sideStatus.shop or "")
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
		ns.FitLine(page.info, L["Group price: vendor price × %s · %d items"]:format(("%.1f×"):format(ratio), n))
	end
	local items = {}
	for _, c in ipairs(G.found[group] or {}) do
		local now = G.Now(c)
		local profit = now and floor(c.price * CUT) - now
		items[#items + 1] = { cells = { c.link or c.name, tostring(c.level or "–"), now and Kit.Money(now) or "–",
				Kit.Money(c.price), profit and ns.Gain(profit) or L["gone"] },
			icon = c.icon, link = c.link, tint = G.pick == c and { 1, 0.85, 0.4, 0.14 } or nil,
			onClick = function() G.Select(c) ns.RefreshWindow() end,
			tip = function() return { c.name, L["Click: open its auctions; the button buys one."] } end }
	end
	page.items:SetRows(items)
	page.items:SetEmpty(G.found[group] and L["Nothing below the group price."] or L["Click Search group."])
	local text, on = G.ButtonState()
	page.buy:SetText(text)
	if ns.FitButton then ns.FitButton(page.buy, 190) end
	page.buy:SetEnabled(on)
end

-- Loaded after SearchHistory.lua: its tab comes right after Search history.
ns.Kit.Register("Groups", {
	label = L["Groups"], icon = "grid",
	Build = Build,
	Show = function() G.Refresh() end,
	Refresh = function() G.Refresh() end,
	Hide = function() end,
})
