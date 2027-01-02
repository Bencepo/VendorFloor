-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Cheapest bag items (#100): the least valuable stacks in your bags, to sell or delete when the
-- bags are full. Each stack is valued with VendorFloor's own data only: the vendor price, the usual
-- auction price after the auction house cut (Prices.lua; Auctionator through the read-only access
-- VendorFloor already has) and, for gear you can disenchant, the disenchant value (Disenchant.lua).
-- The highest of these that you can actually get counts, and the list says which one.
-- Selling takes a click at an open merchant. Deleting is one click per stack; rare, quest, unpriced and
-- dearer stacks ask first (Cheap.Asks; Ben, Jan 2: three clicks per stack took too long).

local _, ns = ...
local ipairs, pcall, select, setmetatable, tonumber, tostring, type = ipairs, pcall, select, setmetatable, tonumber, tostring, type
local floor, max = math.floor, math.max
local tsort = table.sort

local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
if ns.ShareDB then ns.ShareDB(function(value) db = value end) end
-- from Core.lua
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local GetItemInfo = ns.GetItemInfo
local AH_CUT = ns.AH_CUT or 0.95

local DEFAULT_BAGS = { 0, 1, 2, 3, 4 }
local QUEST_CLASS = 12 -- item class "Quest"
local RARE = 3 -- item quality from which deleting warns
local WARN_SILVER = 20 -- default: deleting a stack worth more than this asks first
local CHAT_GAP = 15 -- seconds between two "bags full" chat lines
local LINK = "addon:VendorFloor:cheapest"

local Cheap = {}
ns.Cheap = Cheap

-- Source keys and their labels.
Cheap.LABEL = { vendor = L["Vendor"], market = L["Market"], de = L["Disenchant"], paid = L["Paid"] }

local function Money(copper)
	return ns.Money and ns.Money(copper) or tostring(floor(copper or 0))
end

local function Print(msg)
	if ns.Print then ns.Print(msg) else DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99VendorFloor:|r " .. msg) end
end

-- A value the game may hide from addons (secret) counts as unknown.
local function Plain(v)
	if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
	return v
end

local function Try(fn, ...)
	if not fn then return nil end
	local ok, v = pcall(fn, ...)
	if ok then return v end
	return nil
end

-- Settings (nil means the default).
function Cheap.ChatOn() return not db or db.cheapChat ~= false end
function Cheap.WarnAbove() return ((db and tonumber(db.cheapWarn)) or WARN_SILVER) * 100 end
local function SkipQuest() return not (db and db.cheapQuest == true) end
local function SkipBound() return not (db and db.cheapBound == true) end
local function Ignored(id) return db and db.cheapIgnore and db.cheapIgnore[id] and true or false end

-- The usual auction price of one unit, VendorFloor's own first, then Auctionator's (gear never).
local function MarketPrice(id)
	local pk = ns.PlainKey and Try(ns.PlainKey, id)
	if not pk then return nil end
	local v = ns.MarketValue and Try(ns.MarketValue, pk)
	if not v and ns.AuctionatorHistory then v = Try(ns.AuctionatorHistory, pk) end
	if not v and ns.AuctionatorValue then v = Try(ns.AuctionatorValue, pk) end
	if type(v) ~= "number" or v <= 0 then return nil end
	return v
end

-- Why a stack is left out, or nil. it: { id, quest, bound, vendor }
function Cheap.SkipReason(it)
	if Ignored(it.id) then return "ignored" end
	if it.quest and SkipQuest() then return "quest" end
	if it.bound and (it.vendor or 0) <= 0 and SkipBound() then return "bound" end
	return nil
end

-- What this stack was bought for (Buy side by its full name, Market Flips by item), or nil.
function Cheap.Paid(it, count)
	local cost = 0
	local name = ns.LinkName(it.link) or it.name
	local key = ns.HistoryKey and Try(ns.HistoryKey, it.id, name)
	if key and ns.Paid then cost = select(2, ns.Paid.Of(key, count)) or 0 end
	local flips, each = nil, nil
	if ns.FlipHolding then flips, each = ns.FlipHolding(it.id) end
	if flips then cost = max(cost, each * min(flips, count)) end
	return cost > 0 and floor(cost + 0.5) or nil
end

-- Values one stack. it: { id, link, count, quality, classID, bound, quest, noValue }
-- Fills it.vendor, it.market, it.de (all for the whole stack, nil when unknown or not possible),
-- it.value (the highest) and it.source ("vendor", "market", "de" or nil). Returns it, or nil
-- when the stack is left out (it.skip says why).
function Cheap.Value(it)
	local count = max(it.count or 1, 1)
	local item = it.link or it.id
	local sell
	if not it.noValue then
		sell = ns.VendorPrice and Try(ns.VendorPrice, item)
		if sell == nil then sell = select(11, GetItemInfo(item)) end
	end
	it.vendor = type(sell) == "number" and sell > 0 and sell * count or nil
	it.skip = Cheap.SkipReason(it)
	if it.skip then return nil end
	-- the auction house takes no soulbound item
	local unit = not it.bound and MarketPrice(it.id)
	it.market = unit and floor(unit * AH_CUT * count + 0.5) or nil
	-- disenchanting: green and blue gear, for characters with Enchanting
	local de
	if (it.classID == 2 or it.classID == 4) and (it.quality == 2 or it.quality == 3)
		and ns.HasEnchanting and ns.HasEnchanting() and (not ns.CanDisenchant or ns.CanDisenchant(it.id)) then
		de = ns.DisenchantValue and Try(ns.DisenchantValue, item, nil, 1)
	end
	it.de = type(de) == "number" and de > 0 and floor(de * count + 0.5) or nil
	-- what you paid for it: a purchase for 12g is no cheap item because its materials bring 91s (Ben, Dec 29)
	it.paid = Cheap.Paid(it, count)
	it.value, it.source, it.chosen = nil, nil, nil
	for _, key in ipairs({ "vendor", "market", "de", "paid" }) do -- a tie keeps the surer value
		local v = it[key]
		if v and (not it.value or v > it.value) then it.value, it.source = v, key end
	end
	-- the player's own choice for this item (Ben, Dec 24), where that value exists: an item kept for
	-- the auction house counts at its auction value and never moves up the list on its vendor price
	local own = Cheap.Chosen(it.id)
	if own and it[own] then it.value, it.source, it.chosen = it[own], own, true end
	return it
end

-- The value the player picked for an item ID ("vendor", "market", "de"), or nil (the highest counts).
function Cheap.Chosen(id)
	local t = db and db.cheapValueOf
	local v = t and (t[id] or t[tostring(id)])
	return (v == "vendor" or v == "market" or v == "de") and v or nil
end

-- Picks which value counts for an item (nil: back to the highest). Saved per item ID.
function Cheap.Choose(id, key)
	if not (db and id) then return end
	if key ~= "vendor" and key ~= "market" and key ~= "de" then key = nil end
	db.cheapValueOf = db.cheapValueOf or {}
	db.cheapValueOf[id] = key
end

-- The next value for the badge's click: the values this stack has, in order, then automatic again.
function Cheap.NextChoice(it)
	local have = {}
	for _, key in ipairs({ "vendor", "market", "de" }) do if it[key] then have[#have + 1] = key end end
	if #have == 0 then return nil end
	local cur = it.chosen and it.source or nil
	if not cur then
		-- from automatic to the first value that is not the automatic one
		for _, key in ipairs(have) do if key ~= it.source then return key end end
		return nil
	end
	for i, key in ipairs(have) do
		if key == cur then return have[i + 1] end -- after the last one: nil, automatic
	end
	return nil
end

-- Known values first, cheapest first; then the stacks without any value.
local function ByValue(a, b)
	if (a.value ~= nil) ~= (b.value ~= nil) then return a.value ~= nil end
	if a.value and a.value ~= b.value then return a.value < b.value end
	if (a.name or "") ~= (b.name or "") then return (a.name or "") < (b.name or "") end
	if a.bag ~= b.bag then return (a.bag or 0) < (b.bag or 0) end
	return (a.slot or 0) < (b.slot or 0)
end
Cheap.ByValue = ByValue

-- One bag slot as a stack to value, or nil when empty or hidden from addons.
function Cheap.ReadSlot(bag, slot)
	local CC = C_Container
	if not (CC and CC.GetContainerItemInfo) then return nil end
	local info = Try(CC.GetContainerItemInfo, bag, slot)
	if type(info) ~= "table" then return nil end
	local id = Plain(info.itemID)
	if type(id) ~= "number" then return nil end
	local link = Plain(info.hyperlink)
	local name, _, quality, _, _, _, _, _, _, icon, _, classID = GetItemInfo(link or id)
	local q = CC.GetContainerItemQuestInfo and Try(CC.GetContainerItemQuestInfo, bag, slot)
	local quest = classID == QUEST_CLASS or (type(q) == "table" and (Plain(q.isQuestItem) or Plain(q.questID)) and true) or false
	return {
		bag = bag, slot = slot, id = id, link = type(link) == "string" and link or nil, name = name,
		icon = Plain(info.iconFileID) or icon, count = Plain(info.stackCount) or 1,
		quality = Plain(info.quality) or quality, classID = classID,
		bound = Plain(info.isBound) and true or false, quest = quest, noValue = Plain(info.hasNoValue) and true or false,
	}
end

-- Every stack in your bags that is not left out, valued and sorted.
function Cheap.Scan()
	local list = {}
	local CC = C_Container
	if not (CC and CC.GetContainerNumSlots) then return list end
	for _, bag in ipairs(ns.BAGS or DEFAULT_BAGS) do
		for slot = 1, Try(CC.GetContainerNumSlots, bag) or 0 do
			local it = Cheap.ReadSlot(bag, slot)
			if it and Cheap.Value(it) then list[#list + 1] = it end
		end
	end
	tsort(list, ByValue)
	return list
end

-- The cheapest stack with a known value, or nil.
function Cheap.Cheapest(list)
	list = list or Cheap.Scan()
	local first = list[1]
	return first and first.value and first or nil
end

-- One stack in a bag slot (for the item tooltip), or nil.
function ns.CheapSlot(bag, slot)
	local it = Cheap.ReadSlot(bag, slot)
	return it and Cheap.Value(it)
end

-- The value and where it comes from, as one text: "1g 20s (Disenchant)".
function Cheap.ValueText(it)
	if not it.value then return "|cff808080" .. L["No value known"] .. "|r" end
	return ("%s%s (%s)"):format(it.source == "de" and "~" or "", Money(it.value), Cheap.LABEL[it.source])
end

-- Why that value counts: one line per value, the counting one marked.
function Cheap.Why(it)
	local lines = {}
	for _, key in ipairs({ "vendor", "market", "de", "paid" }) do
		local v = it[key]
		if v then lines[#lines + 1] = { Cheap.LABEL[key], (key == "de" and "~" or "") .. Money(v), key == it.source } end
	end
	if it.bound then lines[#lines + 1] = { L["Soulbound: not for the auction house"] } end
	if it.chosen then
		lines[#lines + 1] = { L["Your choice for this item counts. Click the badge to change it."] }
	elseif it.value then
		lines[#lines + 1] = { L["The highest value you can get counts."] }
	else
		lines[#lines + 1] = { L["VendorFloor knows no price for it: no vendor price, no auction price, no disenchant value."] }
	end
	return lines
end

---------------------------------------------------------------------------
-- Actions: sell (one click at an open merchant), delete (one click, dear ones ask), ignore
---------------------------------------------------------------------------

local merchantOpen = false

-- Is the stack still where the list saw it?
local function StillThere(it)
	local CC = C_Container
	local id = CC and CC.GetContainerItemID and Try(CC.GetContainerItemID, it.bag, it.slot)
	return Plain(id) == it.id
end

function Cheap.Sell(it)
	if not merchantOpen then
		Print(L["Open a merchant to sell."])
		return false
	end
	if not (it.vendor and StillThere(it)) then return false end
	C_Container.UseContainerItem(it.bag, it.slot)
	return true
end

-- Does deleting this stack need the warning line?
function Cheap.Warns(it)
	return (it.quality or 0) >= RARE
		or max(it.vendor or 0, it.market or 0, it.de or 0, it.value or 0, it.paid or 0) > Cheap.WarnAbove()
end

-- Does deleting this stack ask first? All others go with one click.
function Cheap.Asks(it)
	return not it.value or it.quest or Cheap.Warns(it) or false
end

local function DeleteNow(it)
	if not StillThere(it) then
		Print(L["That stack has moved. Nothing was deleted."])
		return false
	end
	local CC = C_Container
	if ClearCursor then ClearCursor() end
	CC.PickupContainerItem(it.bag, it.slot)
	if CursorHasItem and not CursorHasItem() then return false end
	DeleteCursorItem()
	return true
end

-- The game refuses DeleteCursorItem from the question's button (ADDON_ACTION_BLOCKED, Ben, Jan 2; the
-- same as StartCommoditiesPurchase on Dec 28, Search.lua Guarded). So the yes is kept for this very
-- stack for a short while, and the next click on its trash button deletes.
local OK_TIME = 60 -- seconds a yes counts
local deleteOk -- { id, bag, slot, count, link, at }
local DOUBLE_CLICK = 0.25 -- seconds: the next stack moves under the mouse, a double-click must not take it too
local deletedAt

local function Confirmed(it)
	local ok = deleteOk
	return ok and GetTime() - ok.at <= OK_TIME and ok.id == it.id and ok.bag == it.bag and ok.slot == it.slot
		and ok.count == it.count and ok.link == it.link or false
end

-- onDone(gone): gone is true when the stack was deleted
function Cheap.Delete(it, onDone)
	local now = GetTime()
	if deletedAt and now - deletedAt < DOUBLE_CLICK then return end
	local yes = Confirmed(it) or not Cheap.Asks(it)
	deleteOk = nil -- a yes counts once, and never after a click on another stack
	if yes then
		local gone = DeleteNow(it)
		if gone then deletedAt = now end
		if onDone then onDone(gone) end
		return
	end
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (UI and UI.Confirm) then return end
	local text = L["Delete %s ×%d? This cannot be undone."]:format(it.link or it.name or ("item:" .. it.id), it.count or 1)
		.. "\n" .. L["Value: %s"]:format(Cheap.ValueText(it))
	if Cheap.Warns(it) then
		text = text .. "\n\n|cffff4040" .. ((it.quality or 0) >= RARE and L["Warning: this item is rare or better."]
			or L["Warning: this stack is worth more than %s."]:format(Money(Cheap.WarnAbove()))) .. "|r"
	end
	text = text .. "\n\n" .. L["After Yes, click the trash button of this stack once more."]
	UI:Confirm(ns.ui and ns.ui.T, {
		title = "VendorFloor", key = "vfCheapDelete", text = text, width = 380,
		accept = YES, cancel = NO,
		onAccept = function()
			deleteOk = { id = it.id, bag = it.bag, slot = it.slot, count = it.count, link = it.link, at = GetTime() }
			Print(L["Confirmed: click the trash button once more to delete %s."]:format(it.link or it.name or ("item:" .. it.id)))
		end,
	})
end

function Cheap.Ignore(it)
	if not db then return end
	db.cheapIgnore = db.cheapIgnore or {}
	db.cheapIgnore[it.id] = it.name or true
end

---------------------------------------------------------------------------
-- The window (Ben's approved sketch, Dec 2026): compact header with the logo, three tiles (free
-- slots, cheapest stack, merchant), a sortable list with a source badge and Sell, Delete and Ignore
-- on each row, and a footer with "Show ignored", a hint and Settings. BencepoUI compact window in
-- the theme and window look of the VendorFloor window, like the Statistics page.
---------------------------------------------------------------------------

local win
local ROWS, ROW_H = 9, 34
local RED = { 0.894, 0.416, 0.353 }
local GREEN = { 0.435, 0.812, 0.478 }
local PURPLE = { 0.655, 0.482, 1 }
local GREY = { 0.48, 0.48, 0.48 }
local view = { key = "value", desc = false } -- the list's sort
Cheap.view = view

local function UIlib() return _G.LibStub and _G.LibStub("BencepoUI-1.0", true) end

local function Coins(copper)
	local UI = UIlib()
	if UI and UI.Coins then return UI:Coins(copper, 12) end
	return Money(copper)
end

local function QualityRGB(q)
	local get = C_Item and C_Item.GetItemQualityColor
	if type(q) == "number" and get then
		local ok, r, g, b = pcall(get, q)
		if ok and type(r) == "number" then return r, g, b end
	end
	local t = ns.C and ns.C.text or { 1, 1, 1 }
	return t[1], t[2], t[3]
end

-- The badge of a stack: where its value comes from, Soulbound for a bound stack without one.
function Cheap.Badge(it)
	local C = ns.C or {}
	if it.source == "vendor" then return Cheap.LABEL.vendor, C.muted or GREY end
	if it.source == "market" then return Cheap.LABEL.market, C.gold or { 0.88, 0.66, 0.23 } end
	if it.source == "de" then return Cheap.LABEL.de, PURPLE end
	if it.source == "paid" then return Cheap.LABEL.paid, C.gold or { 0.88, 0.66, 0.23 } end
	if it.bound then return L["Soulbound"], GREY end
	return nil
end

-- Sort: by worth (the default, cheapest first; stacks without a value last), name or amount.
local SORTS = {
	value = ByValue,
	name = function(a, b)
		if (a.name or "") ~= (b.name or "") then return (a.name or "") < (b.name or "") end
		return ByValue(a, b)
	end,
	count = function(a, b)
		if (a.count or 1) ~= (b.count or 1) then return (a.count or 1) < (b.count or 1) end
		return ByValue(a, b)
	end,
}
function Cheap.Sorted(list)
	local cmp = SORTS[view.key] or ByValue
	tsort(list, function(a, b)
		if view.desc then return cmp(b, a) end
		return cmp(a, b)
	end)
	return list
end

-- Free and total slots of the bags.
function Cheap.Slots()
	local CC = C_Container
	local free, total = 0, 0
	if not CC then return 0, 0 end
	for _, bag in ipairs(ns.BAGS or DEFAULT_BAGS) do
		total = total + (Try(CC.GetContainerNumSlots, bag) or 0)
		free = free + (Try(CC.GetContainerNumFreeSlots, bag) or 0)
	end
	return free, total
end

local function IgnoredCount()
	local n = 0
	for _ in pairs(db and db.cheapIgnore or {}) do n = n + 1 end
	return n
end

local function RowTooltip(row)
	local it = row.entry
	if not it then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	if GameTooltip.SetBagItem then GameTooltip:SetBagItem(it.bag, it.slot) else GameTooltip:SetHyperlink(it.link or ("item:" .. it.id)) end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(L["Why this value"], 0.88, 0.66, 0.23)
	for _, line in ipairs(Cheap.Why(it)) do
		if line[2] then
			local c = line[3] and 1 or 0.7
			GameTooltip:AddDoubleLine((line[3] and "> " or "") .. line[1], line[2], c, c, c, c, c, c)
		else
			GameTooltip:AddLine(line[1], 0.7, 0.7, 0.7, true)
		end
	end
	GameTooltip:Show()
end

local function Tip(frame, title, text)
	frame:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(title)
		local line = type(text) == "function" and text() or text
		if line then GameTooltip:AddLine(line, 1, 1, 1, true) end
		GameTooltip:Show()
	end)
	frame:HookScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
	ns.TipGone(frame)
end

-- A small button with an outline and an art icon (Delete red, Ignore muted).
local function IconButton(parent, icon, color, border)
	local C = ns.C
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b:SetSize(30, 24)
	ns.Flat(b, { 0, 0, 0, 0 }, border)
	local UI = UIlib()
	local art = UI and UI.Art and UI:Art("VendorFloor") or "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\"
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetTexture(art .. icon)
	b.icon:SetSize(14, 14)
	b.icon:SetPoint("CENTER")
	b.icon:SetVertexColor(color[1], color[2], color[3], 1)
	b:SetScript("OnEnter", function(self) ns.Flat(self, C.goldDim, border) end)
	b:SetScript("OnLeave", function(self) ns.Flat(self, { 0, 0, 0, 0 }, border) end)
	return b
end

local function Tile(parent, title)
	local C = ns.C
	local t = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	ns.Flat(t, C.panel, C.line)
	t:SetHeight(54)
	t.title = t:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	t.title:SetPoint("TOP", 0, -9)
	t.title:SetText(title:upper())
	t.title:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
	t.value = t:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	t.value:SetPoint("TOP", t.title, "BOTTOM", 0, -5)
	return t
end

-- Column spans { left, right } in a row of width w: icon, item, qty, worth, as, buttons.
local function Columns(w)
	local btn = 170
	local r = w - 10 - btn
	local as = { r - 92, r }
	r = as[1] - 8
	local worth = { r - 96, r }
	r = worth[1] - 8
	local qty = { r - 44, r }
	r = qty[1] - 8
	return { name = { 46, r }, qty = qty, worth = worth, as = as, buttons = { w - 10 - btn, w - 10 } }
end
Cheap.Columns = Columns

local function MakeRow(list, i)
	local C = ns.C
	local row = CreateFrame("Button", nil, list, "BackdropTemplate")
	row:SetHeight(ROW_H)
	row:SetPoint("TOPLEFT", 1, -1 - (i - 1) * ROW_H)
	row:SetPoint("RIGHT", list, "RIGHT", -1, 0)
	row.line = row:CreateTexture(nil, "BORDER")
	row.line:SetHeight(1)
	row.line:SetPoint("BOTTOMLEFT")
	row.line:SetPoint("BOTTOMRIGHT")
	row.line:SetColorTexture(C.line[1], C.line[2], C.line[3], 0.6)
	row.hl = row:CreateTexture(nil, "HIGHLIGHT")
	row.hl:SetAllPoints()
	row.hl:SetColorTexture(1, 0.85, 0.4, 0.06)
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(26, 26)
	row.icon:SetPoint("LEFT", 10, 0)
	row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)
	row.qty = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.qty:SetJustifyH("RIGHT")
	row.qty:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
	row.worth = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.worth:SetJustifyH("RIGHT")
	-- the badge says which value counts; a click picks the next value (Vendor, Market, Disenchant,
	-- then automatic again), right-click goes back to automatic; a gold dot marks the player's choice
	row.badge = CreateFrame("Button", nil, row, "BackdropTemplate")
	row.badge:SetHeight(18)
	row.badge:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row.badge.text = row.badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.badge.text:SetPoint("CENTER")
	row.badge.pin = row.badge:CreateTexture(nil, "OVERLAY")
	row.badge.pin:SetTexture((UIlib() and UIlib().Art and UIlib():Art("VendorFloor") or "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\") .. "circle")
	row.badge.pin:SetSize(7, 7)
	row.badge.pin:SetPoint("CENTER", row.badge, "TOPRIGHT", -1, -1)
	row.badge.pin:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
	row.badge.pin:Hide()
	row.badge:SetScript("OnClick", function(_, button)
		local it = row.entry
		if not it then return end
		Cheap.Choose(it.id, button ~= "RightButton" and Cheap.NextChoice(it) or nil)
		win:Fill()
		if GameTooltip:GetOwner() == row.badge then row.badge:GetScript("OnEnter")(row.badge) end
	end)
	row.badge:SetScript("OnEnter", function(self)
		local it = row.entry
		if not it then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(L["Which value counts"])
		for _, key in ipairs({ "vendor", "market", "de" }) do
			if it[key] then
				local on = key == it.source
				local c = on and 1 or 0.7
				GameTooltip:AddDoubleLine((on and "> " or "") .. Cheap.LABEL[key], (key == "de" and "~" or "") .. Money(it[key]), c, c, c, c, c, c)
			end
		end
		GameTooltip:AddLine(it.chosen and L["Your choice for this item (gold dot)."] or L["Automatic: the highest value counts."], 0.7, 0.7, 0.7, true)
		GameTooltip:AddLine(L["Click: next value. Right-click: automatic."], 1, 1, 1, true)
		GameTooltip:Show()
	end)
	row.badge:SetScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
	ns.TipGone(row.badge)
	-- Ignore, Delete, Sell from the right
	row.ignore = IconButton(row, "ban", C.muted, C.line)
	row.ignore:SetPoint("RIGHT", -10, 0)
	Tip(row.ignore, L["Ignore"], L["Never list this item again. \"Show ignored\" below brings it back."])
	row.ignore:SetScript("OnClick", function()
		if row.entry then
			Cheap.Ignore(row.entry)
			win:Fill()
		end
	end)
	row.delete = IconButton(row, "trash", RED, { 0.541, 0.227, 0.188, 1 })
	row.delete:SetPoint("RIGHT", row.ignore, "LEFT", -6, 0)
	Tip(row.delete, L["Delete"], function()
		return L["One click deletes the stack. Rare items, quest items, stacks without a known value and those worth more than %s ask first."]:format(Money(Cheap.WarnAbove()))
	end)
	row.delete:SetScript("OnClick", function()
		if row.entry then Cheap.Delete(row.entry, function(gone) win:Deleted(gone and row.entry) end) end
	end)
	row.sell = ns.FlatButton(row, 70, 24, "primary")
	row.sell:SetText(L["Sell"])
	row.sell:SetWidth(math.max(70, math.ceil(row.sell:GetFontString():GetStringWidth() + 24)))
	row.sell:SetPoint("RIGHT", row.delete, "LEFT", -6, 0)
	row.sell:SetMotionScriptsWhileDisabled(true)
	Tip(row.sell, L["Sell"], L["Sells the stack to the open merchant: one click, one sale."])
	row.sell:SetScript("OnClick", function()
		if row.entry then Cheap.Sell(row.entry) end
	end)
	row:SetScript("OnClick", function()
		local it = row.entry
		if it and ns.ShiftSearch then ns.ShiftSearch(it.link or it.id) end
	end)
	row:SetScript("OnEnter", RowTooltip)
	row:SetScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
	ns.TipGone(row)
	return row
end

local function PlaceRow(row, cols)
	local function at(fs, span)
		fs:ClearAllPoints()
		fs:SetPoint("LEFT", row, "LEFT", span[1], 0)
		fs:SetWidth(math.max(span[2] - span[1], 10))
	end
	at(row.name, cols.name)
	at(row.qty, cols.qty)
	at(row.worth, cols.worth)
	row.badge:ClearAllPoints()
	row.badge:SetPoint("CENTER", row, "LEFT", (cols.as[1] + cols.as[2]) / 2, 0)
end

local function FillRow(row, it)
	local C = ns.C
	row.entry = it
	row.icon:SetTexture(it.icon or 134400)
	row.name:SetText(it.name or it.link or ("item:" .. it.id))
	row.name:SetTextColor(QualityRGB(it.quality))
	row.qty:SetText("×" .. (it.count or 1))
	row.worth:SetText(it.value and ((it.source == "de" and "~" or "") .. Coins(it.value)) or "—")
	row.worth:SetTextColor(C.text[1], C.text[2], C.text[3])
	local label, color = Cheap.Badge(it)
	row.badge:SetShown(label ~= nil)
	row.badge.pin:SetShown(it.chosen and true or false)
	if label and color then
		row.badge.text:SetText(label)
		row.badge.text:SetTextColor(color[1], color[2], color[3])
		row.badge:SetWidth(math.ceil(row.badge.text:GetStringWidth() + 16))
		ns.Flat(row.badge, { 0, 0, 0, 0 }, { color[1], color[2], color[3], 1 })
	end
	row.sell:SetEnabled(merchantOpen and it.vendor ~= nil)
	row:Show()
end

local function Build()
	local UI = UIlib()
	local C = ns.C
	if not (UI and UI.CreateWindow) then return end
	win = UI:CreateWindow({
		name = "VendorFloorCheapestFrame", addon = "VendorFloor", title = L["Cheapest bag items"],
		compact = 52, width = 680, height = 52 + 80 + 26 + ROWS * ROW_H + 2 + 54,
		theme = C, accent = C.gold, db = db, posKey = "cheapPoint",
	})
	local top = -52
	-- tiles
	local tiles = CreateFrame("Frame", nil, win)
	tiles:SetPoint("TOPLEFT", 16, top - 12)
	tiles:SetPoint("TOPRIGHT", -16, top - 12)
	tiles:SetHeight(54)
	win.slotsTile = Tile(tiles, L["Free slots"])
	win.cheapTile = Tile(tiles, L["Cheapest stack"])
	win.merchTile = Tile(tiles, L["Merchant"])
	local list3 = { win.slotsTile, win.cheapTile, win.merchTile }
	tiles:SetScript("OnSizeChanged", function(self, w)
		local tw = (w - 20) / 3
		for i, t in ipairs(list3) do
			t:ClearAllPoints()
			t:SetPoint("TOPLEFT", self, "TOPLEFT", (i - 1) * (tw + 10), 0)
			t:SetWidth(tw)
		end
	end)
	-- column headers
	local list = CreateFrame("Frame", nil, win, "BackdropTemplate")
	list:SetPoint("TOPLEFT", 16, top - 80 - 26)
	list:SetPoint("TOPRIGHT", -16, top - 80 - 26)
	list:SetHeight(ROWS * ROW_H + 2)
	ns.Flat(list, C.well, C.line)
	win.list = list
	local head = CreateFrame("Frame", nil, win)
	head:SetPoint("BOTTOMLEFT", list, "TOPLEFT", 0, 2)
	head:SetPoint("BOTTOMRIGHT", list, "TOPRIGHT", 0, 2)
	head:SetHeight(22)
	head.cells = {}
	for _, h in ipairs({ { "name", L["Item"], "name" }, { "qty", L["Qty"], "count" }, { "worth", L["Worth"], "value" }, { "as", L["As"] } }) do
		local c = CreateFrame("Button", nil, head)
		c:SetHeight(22)
		c.text = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		c.text:SetAllPoints()
		c.text:SetText(h[2]:upper())
		c.text:SetJustifyH(h[1] == "name" and "LEFT" or h[1] == "as" and "CENTER" or "RIGHT")
		c.text:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
		-- a texture arrow: the font has no arrow glyphs
		c.arrow = c:CreateTexture(nil, "OVERLAY")
		c.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
		c.arrow:SetSize(9, 8)
		c.arrow:Hide()
		c.col, c.sortKey = h[1], h[3]
		if c.sortKey then
			c:SetScript("OnClick", function(self)
				if view.key == self.sortKey then view.desc = not view.desc else view.key, view.desc = self.sortKey, false end
				win:Fill()
			end)
		end
		head.cells[#head.cells + 1] = c
	end
	win.head = head
	win.rows = {}
	for i = 1, ROWS do win.rows[i] = MakeRow(list, i) end
	win.empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	win.empty:SetPoint("LEFT", 30, 0)
	win.empty:SetPoint("RIGHT", -30, 0)
	win.empty:SetText(L["Nothing to show: your bags hold only skipped items, or none."])
	win.offset, win.items = 0, {}
	list:EnableMouseWheel(true)
	list:SetScript("OnMouseWheel", function(_, delta)
		win.offset = win.offset - delta * 3
		win:Render()
	end)
	list:SetScript("OnSizeChanged", function() if win:IsShown() then win:Render() end end)
	-- footer
	local foot = win:CreateTexture(nil, "ARTWORK")
	foot:SetHeight(1)
	foot:SetPoint("BOTTOMLEFT", 1, 46)
	foot:SetPoint("BOTTOMRIGHT", -1, 46)
	foot:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
	local shown = ns.FlatButton(win, 140, 26)
	shown:SetPoint("BOTTOMLEFT", 16, 10)
	shown:SetScript("OnClick", function()
		if db then db.cheapIgnore = {} end
		win:Fill()
	end)
	Tip(shown, L["Show ignored"], L["Lists the items you ignored again."])
	win.shownBtn = shown
	local settings = ns.FlatButton(win, 100, 26)
	settings:SetText(L["Settings"])
	settings:SetWidth(math.max(100, math.ceil(settings:GetFontString():GetStringWidth() + 28)))
	settings:SetPoint("BOTTOMRIGHT", -16, 10)
	settings:SetScript("OnClick", function() if ns.ShowSettingsTab then ns.ShowSettingsTab("sell", "cheapest") end end)
	Tip(settings, L["Settings"], L["Opens the Bags settings: the chat line, quest and soulbound items, the delete warning."])
	local hint = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hint:SetPoint("LEFT", shown, "RIGHT", 12, 0)
	hint:SetPoint("RIGHT", settings, "LEFT", -12, 0)
	hint:SetJustifyH("CENTER")
	hint:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
	hint:SetText(L["Hover a row: why this value counts."])
	win.hint = hint

	function win:Fill()
		self.items = Cheap.Sorted(Cheap.Scan())
		self:Render()
	end

	-- After a delete: the row goes at once, without valuing every stack again; the bag update reads the
	-- bags. Should the game have refused, no bag update comes: read them a second later.
	function win:Deleted(it)
		if not self:IsShown() then return end
		if not it then self:Fill() return end
		for i, x in ipairs(self.items or {}) do
			if x == it then table.remove(self.items, i) break end
		end
		self:Render()
		if C_Timer and C_Timer.After then
			C_Timer.After(1, function() if win:IsShown() then win:Fill() end end)
		end
	end

	function win:Render()
		local w = self.list:GetWidth() or 0
		if w <= 0 then return end
		local cols = Columns(w)
		for _, c in ipairs(self.head.cells) do
			local span = cols[c.col]
			c:ClearAllPoints()
			c:SetPoint("LEFT", self.head, "LEFT", span[1], 0)
			c:SetWidth(span[2] - span[1])
			local on = c.sortKey and c.sortKey == view.key
			c.arrow:ClearAllPoints()
			c.arrow:SetShown(on and true or false)
			if on then
				local tw = c.text:GetStringWidth() or 0
				c.arrow:SetTexCoord(0, 0.5625, view.desc and 0 or 1, view.desc and 1 or 0)
				if c.col == "name" then c.arrow:SetPoint("LEFT", c, "LEFT", tw + 4, 0) else c.arrow:SetPoint("RIGHT", c, "RIGHT", -tw - 4, 0) end
			end
		end
		local items = self.items or {}
		self.offset = max(0, math.min(self.offset, max(#items - ROWS, 0)))
		for i, row in ipairs(self.rows) do
			local it = items[i + self.offset]
			PlaceRow(row, cols)
			if it then FillRow(row, it) else row.entry = nil row:Hide() end
		end
		self.empty:SetShown(#items == 0)
		ns.Rehover(self.rows)
		-- tiles
		local free, total = Cheap.Slots()
		local tc = free == 0 and RED or C.text
		self.slotsTile.value:SetText(("%d / %d"):format(free, total))
		self.slotsTile.value:SetTextColor(tc[1], tc[2], tc[3])
		local low
		for _, it in ipairs(items) do
			if it.value and (not low or it.value < low) then low = it.value end
		end
		self.cheapTile.value:SetText(low and Coins(low) or "—")
		self.cheapTile.value:SetTextColor(C.text[1], C.text[2], C.text[3])
		local mc = merchantOpen and GREEN or GREY
		self.merchTile.value:SetText(merchantOpen and L["Open"] or L["Closed"])
		self.merchTile.value:SetTextColor(mc[1], mc[2], mc[3])
		self.shownBtn:SetText(L["Show ignored (%d)"]:format(IgnoredCount()))
		self.shownBtn:SetWidth(math.max(140, math.ceil(self.shownBtn:GetFontString():GetStringWidth() + 28)))
		self.shownBtn:SetEnabled(IgnoredCount() > 0)
	end

	win:HookScript("OnShow", function(self) self:Fill() end)
end

function ns.ToggleCheapest(show)
	if not win then Build() end
	if not win then return end
	if show == nil then show = not win:IsShown() end
	win:SetShown(show)
end

-- Key binding (Bindings.xml)
function VendorFloor_Cheapest() ns.ToggleCheapest() end
BINDING_NAME_VENDORFLOOR_CHEAPEST = L["Cheapest bag items"]

-- An entry in the menu (Menu > Lists and tools).
if type(ns.MENU_ENTRIES) == "table" then
	ns.MENU_ENTRIES[#ns.MENU_ENTRIES + 1] = { L["Cheapest bag items"], function() ns.ToggleCheapest() end, "trash" }
end

---------------------------------------------------------------------------
-- "Inventory is full": a chat line with the cheapest stack and a link that opens the list
---------------------------------------------------------------------------

local lastChat
function Cheap.ChatLine(it)
	local open = "|cff33ff99|H" .. LINK .. "|h[" .. L["Show cheapest items"] .. "]|h|r"
	return L["Bags full. Cheapest: %s ×%d, %s. %s"]:format(it.link or it.name or ("item:" .. it.id), it.count or 1,
		Cheap.ValueText(it), open)
end

function Cheap.OnUIError(msg)
	-- Sell switched off: no bag reading by itself (the list still opens from its menu entry)
	if not (db and Cheap.ChatOn() and ns.FeatureOn("sell")) or msg == nil or (issecretvalue and issecretvalue(msg)) then return false end
	if not (ERR_INV_FULL and msg == ERR_INV_FULL) then return false end
	local now = GetTime()
	if lastChat and now - lastChat < CHAT_GAP then return false end
	local it = Cheap.Cheapest()
	if not it then return false end
	lastChat = now
	Print(Cheap.ChatLine(it))
	return true
end

-- A click on the link: the game hands addon links to EventRegistry ("SetItemRef").
local function OnLink(link)
	if type(link) == "string" and link:sub(1, #LINK) == LINK then ns.ToggleCheapest(true) end
end
if EventRegistry and EventRegistry.RegisterCallback then
	EventRegistry:RegisterCallback("SetItemRef", function(_, link) OnLink(link) end, Cheap)
elseif hooksecurefunc and _G["SetItemRef"] then -- by name: older clients only
	hooksecurefunc("SetItemRef", OnLink)
end

if CreateFrame then
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "MERCHANT_SHOW", "MERCHANT_CLOSED", "BAG_UPDATE_DELAYED", "UI_ERROR_MESSAGE" }) do
		pcall(events.RegisterEvent, events, event)
	end
	events:SetScript("OnEvent", function(_, event, _, msg)
		if event == "UI_ERROR_MESSAGE" then
			Cheap.OnUIError(msg)
			return
		end
		if event == "MERCHANT_SHOW" then
			merchantOpen = true
		elseif event == "MERCHANT_CLOSED" then
			merchantOpen = false
		end
		if win and win:IsShown() then win:Fill() end
	end)
end

---------------------------------------------------------------------------
-- Settings > Bags (built with the settings window)
---------------------------------------------------------------------------

-- Two columns as in the other sections: the switches on the left (labels kept in their column),
-- the slider on the right with its label above the bar, the button on a line of its own below.
function ns.CheapSettings(w)
	local sec = w:Section("cheapest", L["Bags"], 118, "trash")
	local Check = ns.SettingsCheck or function(s, ...) return s:Check(...) end
	local Slider = ns.SettingsSlider or function(s, ...) return s:Slider(...) end
	Check(sec, 16, -8, L["Name the cheapest stack when bags are full"],
		L["On \"Inventory is full\", a chat line names your cheapest bag stack, with a link that opens the list."],
		function() return Cheap.ChatOn() end, function(v) db.cheapChat = v and true or false end)
	Check(sec, 16, -36, L["List quest items"], L["Off by default: quest items are left out of the cheapest items."],
		function() return db.cheapQuest == true end, function(v) db.cheapQuest = v or nil end)
	Check(sec, 16, -64, L["List soulbound items without vendor price"],
		L["Off by default: soulbound items no merchant buys (a hearthstone, class items) are left out."],
		function() return db.cheapBound == true end, function(v) db.cheapBound = v or nil end)
	Slider(sec, 270, -8, L["Delete: ask above"], 0, 1000, 10, function() return tonumber(db.cheapWarn) or WARN_SILVER end,
		function(v) db.cheapWarn = v end,
		L["Deleting a stack worth more than this asks first, as do rare items and better. Cheaper ones go with one click."], 190,
		function(v) return v .. " s" end)
	sec:Button(L["Cheapest bag items"], 190, function() ns.ToggleCheapest(true) end,
		L["Opens the list of your cheapest bag stacks."], "trash"):SetPoint("TOPLEFT", 16, -92)
	ns.cheapSection = sec
end
