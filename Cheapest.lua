-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Cheapest bag items (#100): the least valuable stacks in your bags, to sell or delete when the
-- bags are full. Each stack is valued with VendorFloor's own data only: the vendor price, the usual
-- auction price after the auction house cut (Prices.lua; Auctionator through the read-only access
-- VendorFloor already has) and, for gear you can disenchant, the disenchant value (Disenchant.lua).
-- The highest of these that you can actually get counts, and the list says which one.
-- Selling takes a click at an open merchant; deleting always asks first (BencepoUI's UI:Confirm).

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
local WARN_SILVER = 100 -- default: deleting a stack worth more than this warns too
local CHAT_GAP = 15 -- seconds between two "bags full" chat lines
local LINK = "addon:VendorFloor:cheapest"

local Cheap = {}
ns.Cheap = Cheap

-- Source keys and their labels.
Cheap.LABEL = { vendor = L["Vendor"], market = L["Market"], de = L["Disenchant"] }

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
	it.value, it.source = nil, nil
	for _, key in ipairs({ "vendor", "market", "de" }) do -- a tie keeps the surer value
		local v = it[key]
		if v and (not it.value or v > it.value) then it.value, it.source = v, key end
	end
	return it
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
	for _, key in ipairs({ "vendor", "market", "de" }) do
		local v = it[key]
		if v then lines[#lines + 1] = { Cheap.LABEL[key], (key == "de" and "~" or "") .. Money(v), key == it.source } end
	end
	if it.bound then lines[#lines + 1] = { L["Soulbound: not for the auction house"] } end
	if it.value then
		lines[#lines + 1] = { L["The highest value you can get counts."] }
	else
		lines[#lines + 1] = { L["VendorFloor knows no price for it: no vendor price, no auction price, no disenchant value."] }
	end
	return lines
end

---------------------------------------------------------------------------
-- Actions: sell (one click at an open merchant), delete (always asks), ignore
---------------------------------------------------------------------------

local merchantOpen = false
function Cheap.MerchantOpen() return merchantOpen end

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
	return (it.quality or 0) >= RARE or (it.value or 0) > Cheap.WarnAbove()
end

local function DeleteNow(it)
	if not StillThere(it) then
		Print(L["That stack has moved. Nothing was deleted."])
		return
	end
	local CC = C_Container
	if ClearCursor then ClearCursor() end
	CC.PickupContainerItem(it.bag, it.slot)
	if CursorHasItem and not CursorHasItem() then return end
	DeleteCursorItem()
end

function Cheap.Delete(it, onDone)
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (UI and UI.Confirm) then return end
	local text = L["Delete %s ×%d? This cannot be undone."]:format(it.link or it.name or ("item:" .. it.id), it.count or 1)
		.. "\n" .. L["Value: %s"]:format(Cheap.ValueText(it))
	if Cheap.Warns(it) then
		text = text .. "\n\n|cffff4040" .. ((it.quality or 0) >= RARE and L["Warning: this item is rare or better."]
			or L["Warning: this stack is worth more than %s."]:format(Money(Cheap.WarnAbove()))) .. "|r"
	end
	UI:Confirm(ns.ui and ns.ui.T, {
		title = "VendorFloor", key = "vfCheapDelete", text = text, width = 380,
		accept = L["Delete"],
		onAccept = function()
			DeleteNow(it)
			if onDone then onDone() end
		end,
	})
end

function Cheap.Ignore(it)
	if not db then return end
	db.cheapIgnore = db.cheapIgnore or {}
	db.cheapIgnore[it.id] = it.name or true
end

---------------------------------------------------------------------------
-- The list window: the same list window as the other lists (Lists.lua), with Sell, Delete and
-- Ignore on each row
---------------------------------------------------------------------------

local win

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

local function ButtonTip(button, text)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(text, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
end

local function Build()
	win = ns.ListWindow("VendorFloorCheapestFrame", L["VendorFloor: cheapest bag items"], 26)
	win:SetWidth(620)
	win.empty:SetText(L["Nothing to show: your bags hold only skipped items, or none."])
	win.status = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	win.status:SetPoint("TOPLEFT", 20, -34)
	win.status:SetPoint("RIGHT", win, "RIGHT", -20, 0)
	win.status:SetJustifyH("LEFT")
	local fit = ns.FitButton or function(b, w) b:SetWidth(w) return w end
	for _, row in ipairs(win.rows) do
		row.remove:SetText(L["Ignore"])
		fit(row.remove, 60)
		ButtonTip(row.remove, L["Never list this item again. \"Show ignored again\" below brings it back."])
		row.delete = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
		row.delete:SetSize(60, 20)
		row.delete:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
		row.delete:SetText(L["Delete"])
		fit(row.delete, 60)
		ButtonTip(row.delete, L["Deletes the stack after you confirm. Nothing is ever deleted on its own."])
		row.delete:SetScript("OnClick", function()
			if row.entry then Cheap.Delete(row.entry, function() if win:IsShown() then win:Fill() end end) end
		end)
		row.sell = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
		row.sell:SetSize(60, 20)
		row.sell:SetPoint("RIGHT", row.delete, "LEFT", -4, 0)
		row.sell:SetText(L["Sell"])
		fit(row.sell, 60)
		ButtonTip(row.sell, L["Sells the stack to the open merchant: one click, one sale."])
		row.sell:SetScript("OnClick", function()
			if row.entry then Cheap.Sell(row.entry) end
		end)
		row.detail:ClearAllPoints()
		row.detail:SetPoint("RIGHT", row.sell, "LEFT", -8, 0)
		row:SetScript("OnEnter", RowTooltip)
	end
	function win:Items()
		local list = {}
		for i, it in ipairs(Cheap.Scan()) do
			list[i] = {
				id = it.id, text = it.name, entry = it,
				detail = ("%d×  %s"):format(it.count or 1, Cheap.ValueText(it)),
				remove = function() Cheap.Ignore(it) end,
			}
		end
		return list
	end
	local render = win.Render
	function win:Render()
		render(self)
		for i, row in ipairs(self.rows) do
			local item = self.items[i + self.offset]
			local entry = item and item.entry or nil
			row.entry = entry
			if entry then row.sell:SetEnabled(merchantOpen and entry.vendor ~= nil) end
		end
		self.status:SetText(merchantOpen and L["Merchant open: Sell sells one stack per click."]
			or L["Open a merchant to sell. Hover a row to see why its value counts."])
	end
	local clear = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
	clear:SetSize(140, 22)
	clear:SetPoint("BOTTOMRIGHT", -14, 10)
	clear:SetText(L["Show ignored again"])
	fit(clear, 140)
	clear:SetScript("OnClick", function()
		if db then db.cheapIgnore = {} end
		win:Fill()
	end)
end

function ns.ToggleCheapest(show)
	if not ns.ListWindow then return end
	if not win then Build() end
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
	if not (db and Cheap.ChatOn()) or msg == nil or (issecretvalue and issecretvalue(msg)) then return false end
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

function ns.CheapSettings(w)
	local sec = w:Section("cheapest", L["Bags"], 86, "trash")
	sec:Check(16, -8, L["Name the cheapest stack when bags are full"],
		L["On \"Inventory is full\", a chat line names your cheapest bag stack, with a link that opens the list."],
		function() return Cheap.ChatOn() end, function(v) db.cheapChat = v and true or false end)
	sec:Check(16, -32, L["List quest items"], L["Off by default: quest items are left out of the cheapest items."],
		function() return db.cheapQuest == true end, function(v) db.cheapQuest = v or nil end)
	sec:Check(16, -56, L["List soulbound items without vendor price"],
		L["Off by default: soulbound items no merchant buys (a hearthstone, class items) are left out."],
		function() return db.cheapBound == true end, function(v) db.cheapBound = v or nil end)
	sec:Slider(270, -8, L["Delete: warn above"], 0, 1000, 10, function() return tonumber(db.cheapWarn) or WARN_SILVER end,
		function(v) db.cheapWarn = v end,
		L["Deleting a stack worth more than this shows a warning line, as do rare items and better."], 190,
		function(v) return v .. " s" end)
	sec:Button(L["Cheapest bag items"], 190, function() ns.ToggleCheapest(true) end,
		L["Opens the list of your cheapest bag stacks."], "trash"):SetPoint("TOPLEFT", 270, -50)
end
