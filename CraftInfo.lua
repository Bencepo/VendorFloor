-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Crafting info in the game's profession window, next to the reagents of the recipe shown:
-- "To Craft" (the reagents at VendorFloor's prices), "Profit" (what the product brings after the
-- auction house cut, minus that) and "Search", which opens VendorFloor's Buy side with exactly the
-- reagents still missing in your bags. Prices: VendorFloor's own (Prices.lua, merchant prices of
-- Craft.lua) first, Auctionator only where VendorFloor has none.
-- Taint: only hooksecurefunc on the profession frame and frames of our own as its children; no
-- field or global of the game is written.

local _, ns = ...
local ipairs, pcall, setmetatable, type = ipairs, pcall, setmetatable, type
local floor, max = math.floor, math.max

local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local AH_CUT = 0.95

local Info = {}
ns.CraftInfo = Info

local function Atr(itemID)
	local db = ns.db
	if db and db.useAuctionator == false then return nil end
	local pk = ns.PlainKey and ns.PlainKey(itemID)
	local v = pk and ns.AuctionatorValue and ns.AuctionatorValue(pk)
	return type(v) == "number" and v > 0 and v or nil
end

-- One unit of a reagent: VendorFloor's price (the cheaper of auction house and merchant), else
-- Auctionator's.
function Info.Unit(itemID)
	local v = ns.CraftReagentCost and ns.CraftReagentCost(nil, itemID)
	return v or Atr(itemID)
end

-- One unit of the product after the auction house cut (or at a merchant), else Auctionator's price
-- after the cut.
function Info.Value(itemID)
	local v = ns.CraftProductValue and ns.CraftProductValue(itemID)
	if v then return v end
	local a = Atr(itemID)
	return a and a * AH_CUT or nil
end

local function Count(itemID)
	local get = C_Item and C_Item.GetItemCount
	if not get then return 0 end
	local ok, n = pcall(get, itemID)
	return ok and type(n) == "number" and n or 0
end

-- The numbers of one recipe: { out, qty, reagents = { { id, need, have, unit } }, cost, priced,
-- value, profit, missing = { { id, n } } }, or nil when the game gives no schematic.
function Info.Read(recipeID)
	local T = C_TradeSkillUI
	if not (recipeID and T and T.GetRecipeSchematic) then return nil end
	local ok, sch = pcall(T.GetRecipeSchematic, recipeID, false)
	if not (ok and type(sch) == "table") then return nil end
	local basicType = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
	local r = { out = sch.outputItemID, reagents = {}, cost = 0, priced = true, missing = {} }
	r.qty = ((sch.quantityMin or 1) + (sch.quantityMax or sch.quantityMin or 1)) / 2
	for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
		local first = slot.reagents and slot.reagents[1]
		local basic = slot.reagentType == nil or (basicType ~= nil and slot.reagentType == basicType)
		if first and first.itemID and basic and slot.required ~= false then
			local need = slot.quantityRequired or 1
			local e = { id = first.itemID, need = need, have = Count(first.itemID), unit = Info.Unit(first.itemID) }
			r.reagents[#r.reagents + 1] = e
			if e.unit then r.cost = r.cost + e.unit * need else r.priced = false end
			if e.have < need then r.missing[#r.missing + 1] = { id = e.id, n = need - e.have } end
		end
	end
	if not r.reagents[1] then r.priced = false end
	local unitValue = r.out and Info.Value(r.out)
	r.value = unitValue and unitValue * r.qty or nil
	r.profit = (r.value and r.priced) and floor(r.value - r.cost + 0.5) or nil
	return r
end

-- The search terms for the reagents still missing: exact names, the amount missing.
function Info.Terms(r)
	local terms = {}
	for _, m in ipairs(r and r.missing or {}) do
		local name = ns.GetItemInfo and ns.GetItemInfo(m.id)
		if name then terms[#terms + 1] = { term = name, filters = { exact = true, qty = m.n, id = m.id } } end
	end
	return terms
end

---------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------

local panel, form

local function Search()
	local r = panel and panel.data
	local terms = Info.Terms(r)
	if not (terms[1] and ns.ahOpen) then return end
	if ns.ShowWindow then ns.ShowWindow() end
	if ns.BuySearchList then ns.BuySearchList(terms, panel.recipeName or L["Reagents"]) end
end

function Info.Update()
	if not (panel and form and form:IsShown()) then return end
	local id = panel.recipeID
	local r = id and Info.Read(id)
	panel.data = r
	if not r then
		panel:Hide()
		return
	end
	panel:Show()
	local Money = ns.Money or tostring
	panel.cost:SetText(L["To Craft:"] .. " " .. (r.priced and Money(floor(r.cost + 0.5)) or L["(no price data)"]))
	panel.profit:SetText(L["Profit:"] .. " " .. (r.profit and (ns.Gain and ns.Gain(r.profit) or Money(r.profit)) or L["(no price data)"]))
	local canSearch = ns.ahOpen and r.missing[1] ~= nil
	panel.search:SetEnabled(canSearch and true or false)
end

local function Tip(self)
	local r = panel.data
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine(L["Search"])
	if not ns.ahOpen then
		GameTooltip:AddLine(L["Open the auction house to search for the missing reagents."], 1, 0.82, 0, true)
	elseif not (r and r.missing[1]) then
		GameTooltip:AddLine(L["You have every reagent of this recipe in your bags."], 1, 1, 1, true)
	else
		GameTooltip:AddLine(L["Opens VendorFloor's Buy side with the reagents you are missing:"], 1, 1, 1, true)
		for _, m in ipairs(r.missing) do
			GameTooltip:AddLine(("%d× %s"):format(m.n, (ns.GetItemInfo and ns.GetItemInfo(m.id)) or ("#" .. m.id)), 0.8, 0.8, 0.8)
		end
	end
	GameTooltip:Show()
end

local function Build(f)
	if panel then return end
	form = f
	local C = ns.C
	panel = CreateFrame("Frame", nil, f)
	panel:SetSize(260, 44)
	local anchor = f.Reagents
	if type(anchor) == "table" and anchor.GetObjectType then
		panel:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
	else
		panel:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 20, 50)
	end
	panel.cost = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.cost:SetPoint("TOPLEFT", 0, 0)
	panel.cost:SetJustifyH("LEFT")
	panel.profit = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.profit:SetPoint("TOPLEFT", panel.cost, "BOTTOMLEFT", 0, -6)
	panel.profit:SetJustifyH("LEFT")
	local search = ns.FlatButton and ns.FlatButton(panel, 80, 22) or CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	search:SetText(L["Search"])
	if search.GetFontString and search:GetFontString() then
		search:SetWidth(max(80, math.ceil(search:GetFontString():GetStringWidth() + 24)))
	end
	search:SetPoint("LEFT", panel.cost, "RIGHT", 12, -9)
	search:SetMotionScriptsWhileDisabled(true)
	search:SetScript("OnClick", Search)
	search:HookScript("OnEnter", Tip)
	search:HookScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
	panel.search = search
	if C and C.muted then panel.cost:SetTextColor(C.text[1], C.text[2], C.text[3]) end
	f:HookScript("OnShow", Info.Update)
end

-- Hooks the profession window's recipe form once it exists (Blizzard_Professions loads on demand).
local hooked = false
function Info.Hook()
	if hooked then return true end
	local pf = rawget(_G, "ProfessionsFrame")
	local page = type(pf) == "table" and pf.CraftingPage
	local f = type(page) == "table" and page.SchematicForm
	if type(f) ~= "table" or type(f.Init) ~= "function" then return false end
	hooked = true
	Build(f)
	hooksecurefunc(f, "Init", function(_, recipeInfo)
		panel.recipeID = type(recipeInfo) == "table" and recipeInfo.recipeID or nil
		panel.recipeName = type(recipeInfo) == "table" and recipeInfo.name or nil
		Info.Update()
	end)
	return true
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "TRADE_SKILL_SHOW", "BAG_UPDATE_DELAYED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do
	pcall(events.RegisterEvent, events, e)
end
events:SetScript("OnEvent", function(_, event)
	if event == "TRADE_SKILL_SHOW" then
		pcall(Info.Hook)
		return
	end
	-- the auction house state (ns.ahOpen) is set by VendorFloor.lua on the same events: a moment later
	if C_Timer and C_Timer.After then C_Timer.After(0, Info.Update) else Info.Update() end
end)
