-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- The disenchant basket: items bought on the disenchant tab wait in the bags until they are
-- disenchanted. One button (on the mail window, or its key binding) disenchants the next one:
-- one click per item, no cursor, no searching the bags. Every disenchant is still your own
-- click or key press, as the game requires.

local _, ns = ...
local ipairs, next, pairs, pcall, select, setmetatable, wipe =
	ipairs, next, pairs, pcall, select, setmetatable, wipe
local format = string.format
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })

local TITLE = "VendorFloor"
local CHAT_PREFIX = "|cff33ff99VendorFloor:|r "
local DISENCHANT = 13262
local BUTTON_NAME = "VendorFloorBasketButton"
local BINDING_CLICK = "CLICK " .. BUTTON_NAME .. ":LeftButton"

local spellNameCache
local function SpellName()
	if spellNameCache then return spellNameCache end
	if C_Spell and C_Spell.GetSpellName then
		local name = C_Spell.GetSpellName(DISENCHANT)
		if name then
			spellNameCache = name
			return name
		end
	end
	if GetSpellInfo then
		local name = GetSpellInfo(DISENCHANT)
		if name then
			spellNameCache = name
			return name
		end
	end
	return L["Disenchant"]
end

local DEFAULT_BAGS = { 0, 1, 2, 3, 4 }
local function Bags() return ns.BAGS or DEFAULT_BAGS end

local leftScratch = {}
local snipeScratch = {}
local inBagsScratch = {}
local targetBuf = {}

-- Goes through the basket items in the bags, at most as many as were bought: fn(bag, slot, itemID, info)
-- for each; true from fn ends it. No table per slot.
local function Walk(fn)
	local basket, bought = db and db.deBasket, ns.Better and db and db.bought
	if not (basket and next(basket) or bought and next(bought)) then return end
	local CC = C_Container
	local getSlots = CC and CC.GetContainerNumSlots
	local getInfo = CC and CC.GetContainerItemInfo
	if not (getSlots and getInfo) then return end
	wipe(leftScratch)
	wipe(snipeScratch)
	for itemID, n in pairs(basket or {}) do leftScratch[itemID] = n end
	local canDE = ns.CanDisenchant
	for _, bag in ipairs(Bags()) do
		for slot = 1, getSlots(bag) or 0 do
			local info = getInfo(bag, slot)
			local itemID = info and info.itemID
			if itemID and (leftScratch[itemID] or 0) > 0 and not info.isLocked
				and (not canDE or canDE(itemID))
				-- another variant of the same item, bought to be sold: never disenchanted by this button
				and not (ns.Paid and ns.Paid.Keeps(itemID, info.hyperlink)) then
				leftScratch[itemID] = leftScratch[itemID] - 1
				if fn(bag, slot, itemID, info) then return end
			elseif itemID and bought and bought[itemID] and not info.isLocked and (info.stackCount or 1) == 1
				and (snipeScratch[itemID] or 0) < bought[itemID].units and (not canDE or canDE(itemID))
				and not (ns.Paid and ns.Paid.Keeps(itemID, info.hyperlink)) then
				-- bought on Snipe for a merchant, but its materials bring more (Better.lua)
				local way = ns.Better.Slot(info, true, bag, slot)
				if way and way.kind == "de" then
					snipeScratch[itemID] = (snipeScratch[itemID] or 0) + 1
					if fn(bag, slot, itemID, info) then return end
				end
			end
		end
	end
end

-- Basket items in the bags: list of { bag, slot, id, link }.
local function Contents()
	local list = {}
	Walk(function(bag, slot, itemID, info)
		list[#list + 1] = { bag = bag, slot = slot, id = itemID, link = info.hyperlink }
	end)
	return list
end

local counted = 0
local function CountOne() counted = counted + 1 end
local function CountContents()
	counted = 0
	Walk(CountOne)
	return counted
end

-- The first one, without looking at the remaining slots.
local found
local function TakeFirst(bag, slot, itemID, info)
	targetBuf.bag, targetBuf.slot, targetBuf.id, targetBuf.link = bag, slot, itemID, info.hyperlink
	found = targetBuf
	return true
end
local function FirstContent()
	found = nil
	Walk(TakeFirst)
	return found
end

-- A unit leaves the basket when it is no longer in the bags or the mail: disenchanted
-- (with the button, by hand or by another addon), sold or traded.
local function Prune()
	local basket = db and db.deBasket
	if not (basket and next(basket)) then return end
	wipe(inBagsScratch)
	local CC = C_Container
	local getSlots = CC and CC.GetContainerNumSlots
	local getInfo = CC and CC.GetContainerItemInfo
	if getSlots and getInfo then
		for _, bag in ipairs(Bags()) do
			for slot = 1, getSlots(bag) or 0 do
				local info = getInfo(bag, slot)
				local itemID = info and info.itemID
				if itemID then
					inBagsScratch[itemID] = (inBagsScratch[itemID] or 0) + (info.stackCount or 1)
				end
			end
		end
	end
	local debought = db.debought
	for itemID, n in pairs(basket) do
		local keep = (inBagsScratch[itemID] or 0) + ((debought and debought[itemID]) or 0)
		if keep <= 0 then
			basket[itemID] = nil
		elseif keep < n then
			basket[itemID] = keep
		end
	end
	wipe(inBagsScratch)
end

---------------------------------------------------------------------------
-- The button (secure: casting needs a click or key press)
---------------------------------------------------------------------------

local button

local function Clear()
	if not button or InCombatLockdown() then return end
	button:SetAttribute("type", nil)
	button:SetAttribute("spell", nil)
	button:SetAttribute("target-bag", nil)
	button:SetAttribute("target-slot", nil)
	button.target = nil
end

local function ClearNextFrame()
	C_Timer.After(0, Clear)
end

-- Out of combat right before the click: aim the button at the next basket item.
-- Aimed on press and on release alike: which of the two casts depends on the source
-- (mouse, key binding, /click macro) and the client, the game casts only once.
-- A spell with a bag slot as target, not a macro: a macro cannot run inside a /click macro.
local function Aim(self)
	if InCombatLockdown() then return end
	local target = FirstContent()
	if not target then
		Clear()
		return
	end
	self.target = target
	self:SetAttribute("type", "spell")
	self:SetAttribute("spell", SpellName())
	self:SetAttribute("target-bag", target.bag)
	self:SetAttribute("target-slot", target.slot)
end

-- Can this character disenchant? (Enchanting learned, Disenchant in the spell book)
local ENCHANTING_SKILL_LINE = 333
local knowsDeCache

local function HasEnchantingIndex(index)
	return index and select(7, GetProfessionInfo(index)) == ENCHANTING_SKILL_LINE
end

local function KnowsDisenchant()
	if knowsDeCache ~= nil then return knowsDeCache end
	local knows = false
	-- the spell book API differs between clients: take whichever this one has
	local spellBook = C_SpellBook
	if spellBook and spellBook.IsSpellInSpellBook and spellBook.IsSpellInSpellBook(DISENCHANT) then
		knows = true
	elseif GetProfessions and GetProfessionInfo then
		local p1, p2, p3, p4, p5 = GetProfessions()
		if HasEnchantingIndex(p1) or HasEnchantingIndex(p2) or HasEnchantingIndex(p3)
			or HasEnchantingIndex(p4) or HasEnchantingIndex(p5) then
			knows = true
		end
	end
	if not knows then
		-- a lookup by name only finds spells in the spell book (Forever may use its own spell ID)
		local name = SpellName()
		if (C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(name))
			or (GetSpellInfo and GetSpellInfo(name)) then
			knows = true
		end
	end
	knowsDeCache = knows
	return knows
end

-- The basket window: shown when new basket items arrive in the bags, or when opened by hand
-- (menu entry or key binding). Hidden again when it is empty, unless opened by hand, or with x.
local holder
local state = { manual = false, auto = false, last = 0, shownCount = nil }

local function SavePosition()
	if not (db and holder) then return end
	local point, _, relPoint, x, y = holder:GetPoint(1)
	if point then db.basketPos = { point, relPoint, x, y } end
end

-- Not in combat (a /reload in combat fires PLAYER_LOGIN there): the secure button is then
-- made at PLAYER_REGEN_ENABLED, which also ends in Create().
local function Create()
	if button then return button end
	if InCombatLockdown() then return nil end
	holder = CreateFrame("Frame", "VendorFloorBasketFrame", UIParent, "BackdropTemplate")
	holder:SetSize(190, 56)
	holder:SetFrameStrata("MEDIUM")
	holder:SetClampedToScreen(true)
	holder:SetMovable(true)
	holder:EnableMouse(true)
	holder:RegisterForDrag("LeftButton")
	holder:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end)
	holder:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		-- with Edit Mode's Snap on it snaps like in Edit Mode (grid, screen, other frames)
		local UI = LibStub and LibStub("BencepoUI-1.0", true)
		if UI and UI.Snap then UI:Snap(self) end
		SavePosition()
	end)
	if ns.Flat then ns.Flat(holder) end
	local pos = db and db.basketPos
	if pos then
		holder:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
	else
		holder:SetPoint("CENTER", UIParent, "CENTER", 320, 80)
	end
	local title = holder:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	title:SetPoint("TOPLEFT", 8, -6)
	title:SetText(L["Disenchant basket"])
	local close = CreateFrame("Button", nil, holder)
	close:SetSize(16, 16)
	close:SetPoint("TOPRIGHT", -4, -3)
	local x = close:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	x:SetPoint("CENTER")
	x:SetText("x")
	close:SetFontString(x)
	close:SetScript("OnClick", function()
		state.manual, state.auto = false, false
		ns.UpdateBasket()
	end)

	local make = ns.FlatButton
	if make then
		button = make(holder, 174, 24, "primary", BUTTON_NAME, "SecureActionButtonTemplate")
	else
		button = CreateFrame("Button", BUTTON_NAME, holder, "SecureActionButtonTemplate, UIPanelButtonTemplate")
		button:SetSize(174, 24)
	end
	button:SetPoint("BOTTOM", 0, 8)
	button:RegisterForClicks("AnyUp", "AnyDown")
	-- cast on release for every source: a /click macro sends a release, whatever the
	-- "cast on key down" setting says
	button:SetAttribute("useOnKeyDown", false)
	button:SetText(L["Disenchant (%d)"]:format(0))
	state.shownCount = 0
	button:SetScript("PreClick", Aim)
	button:SetScript("PostClick", ClearNextFrame)
	button:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(TITLE)
		GameTooltip:AddLine(L["Disenchants the next item you bought on the disenchant tab: one click per item."], 1, 1, 1, true)
		local list = Contents()
		if list[1] then
			GameTooltip:AddLine(" ")
			local shown = {}
			for _, e in ipairs(list) do
				local entry = shown[e.id]
				if entry then
					entry.n = entry.n + 1
				else
					shown[e.id] = { link = e.link, n = 1 }
				end
			end
			local lines = 0
			for _, e in pairs(shown) do
				lines = lines + 1
				if lines > 12 then break end
				GameTooltip:AddLine(format("%s ×%d", e.link or "?", e.n))
			end
		end
		local key = GetBindingKey and GetBindingKey(BINDING_CLICK)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(key and L["Key: %s"]:format(key) or L["Tip: set a key for it under Key Bindings > AddOns > VendorFloor."],
			0.6, 0.6, 0.6, true)
		GameTooltip:Show()
	end)
	button:HookScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
	ns.TipGone(button)
	holder:Hide()
	-- the game's Edit Mode: shown there (for a character who can disenchant) and placed with
	-- BencepoUI's mover like the game's own frames; afterwards shown as before
	local UI = LibStub and LibStub("BencepoUI-1.0", true)
	if UI and UI.EditMode then
		UI:EditMode(holder, { addon = "VendorFloor",
			onEnter = function()
				if InCombatLockdown() or not KnowsDisenchant() then return false end
				holder:Show()
			end,
			onExit = function()
				if not InCombatLockdown() then holder:SetShown((state.manual or state.auto) and KnowsDisenchant()) end
			end,
			onMoved = SavePosition })
	end
	return button
end

function ns.UpdateBasket()
	if not button or InCombatLockdown() then return end
	local n = CountContents()
	if n > state.last then state.auto = true end -- new basket items arrived in the bags
	if n == 0 then state.auto = false end
	state.last = n
	if state.shownCount ~= n then
		state.shownCount = n
		button:SetText(L["Disenchant (%d)"]:format(n))
	end
	button:SetEnabled(n > 0)
	holder:SetShown((state.manual or state.auto) and KnowsDisenchant())
end

-- Menu entry: open or close the basket by hand.
function ns.ToggleBasket()
	if InCombatLockdown() then return end
	Create()
	if holder:IsShown() then
		state.manual, state.auto = false, false
	else
		state.manual = true
		if not KnowsDisenchant() then
			if ns.Print then ns.Print(L["This character cannot disenchant."])
			else DEFAULT_CHAT_FRAME:AddMessage(CHAT_PREFIX .. L["This character cannot disenchant."]) end
		end
	end
	ns.UpdateBasket()
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LOGIN", "MAIL_CLOSED", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_DISABLED",
	"PLAYER_REGEN_ENABLED", "LOOT_CLOSED", "SPELLS_CHANGED", "SKILL_LINES_CHANGED" }) do
	pcall(events.RegisterEvent, events, event)
end
-- Crafting, looting and the mail fire BAG_UPDATE_DELAYED many times in a row: one bag read a
-- quarter second after the first of a burst (SpikeSpotter, Dec 25). Nothing to do without a basket.
local bagDue = false
local function BagsChanged()
	bagDue = false
	if not db then return end
	-- while the mail is open, items arrive one by one: pruning waits until it is closed
	if not (MailFrame and MailFrame:IsShown()) then Prune() end
	Create()
	ns.UpdateBasket()
end
local function OnEvent(_, event)
	if event == "PLAYER_LOGIN" or event == "SPELLS_CHANGED" or event == "SKILL_LINES_CHANGED" then
		knowsDeCache = nil
	end
	if not db then return end
	if event == "BAG_UPDATE_DELAYED" then
		if not (db.deBasket and next(db.deBasket)) and not (holder and holder:IsShown()) then return end
		if bagDue then return end
		if C_Timer and C_Timer.After then
			bagDue = true
			C_Timer.After(0.25, BagsChanged)
		else
			BagsChanged()
		end
		return
	end
	if event == "PLAYER_LOGIN" then
		Create()
		if not InCombatLockdown() then Prune() end
		state.last = CountContents() -- items already in the bags at login do not open the window
		return
	elseif event == "PLAYER_REGEN_DISABLED" then
		-- the bags may change in combat: no click may hit an item it was not aimed at
		Clear()
		return
	elseif event == "MAIL_CLOSED" then
		Prune()
	end
	Create()
	ns.UpdateBasket()
end
events:SetScript("OnEvent", OnEvent)
ns.KnowsDisenchant = KnowsDisenchant -- Sell.lua (Dec 29: it was never shared, so Sell never said "disenchant")
ns.BasketContents = Contents
ns.basketTest = { OnEvent = OnEvent, Contents = Contents } -- for the tests; unused in the game

_G["BINDING_NAME_" .. BINDING_CLICK] = L["Disenchant next basket item"]
