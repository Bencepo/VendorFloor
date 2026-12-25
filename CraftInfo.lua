-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Crafting info in the game's profession window, next to the reagents of the recipe shown:
-- "To Craft" (the reagents at VendorFloor's prices), "Profit" (what the product brings after the
-- auction house cut, minus that) and "Search", which opens VendorFloor's Buy side with the product
-- (to compare buying it ready-made, round 12) and the reagents, the ones in your bags marked. Prices: VendorFloor's own (Prices.lua, merchant prices of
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

-- The two prices of a reagent: the auction house (VendorFloor's low or usual price, Auctionator only
-- when VendorFloor has none) and the merchant (VendorFloor's merchant prices: read at a merchant's
-- window, Craft.lua ns.VendorBuyPrice). Either may be nil.
function Info.Sources(itemID)
	local pk = ns.PlainKey and ns.PlainKey(itemID)
	local ah = pk and ((ns.PriceLow and ns.PriceLow(pk)) or (ns.MarketValue and ns.MarketValue(pk))) or nil
	if not ah then ah = Atr(itemID) end
	local vendor = ns.VendorBuyPrice and ns.VendorBuyPrice(itemID) or nil
	return ah, vendor
end

-- One unit of a reagent: the cheaper source (auction house or merchant) and which one it is.
function Info.Unit(itemID)
	local ah, vendor = Info.Sources(itemID)
	if ah and vendor then
		if vendor <= ah then return vendor, "vendor" end
		return ah, "ah"
	end
	if vendor then return vendor, "vendor" end
	if ah then return ah, "ah" end
	return nil
end

-- A merchant reagent's mark (#round 3): "cheaper" when the auction house is cheaper than the
-- merchant (green up), "dearer" when it costs more (red down), nil when equal or unknown.
function Info.VendorMark(itemID)
	local ah, vendor = Info.Sources(itemID)
	if not (ah and vendor) then return nil, ah, vendor end
	if ah < vendor then return "cheaper", ah, vendor end
	if ah > vendor then return "dearer", ah, vendor end
	return nil, ah, vendor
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
		-- every slot the recipe needs: a basic slot, or any slot not marked optional (a client that
		-- types a basic reagent differently must not lose it); optional and finishing slots stay out
		if first and first.itemID and (basic or slot.required ~= false) then
			local need = slot.quantityRequired or 1
			local e = { id = first.itemID, need = need, have = Count(first.itemID) }
			e.unit, e.src = Info.Unit(first.itemID)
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

-- A reagent's name: the client, else the names VendorFloor kept from earlier sessions (its data is
-- asked for, so the next read has it).
local function ReagentName(id)
	local name = ns.GetItemInfo and ns.GetItemInfo(id)
	if not name and C_Item and C_Item.GetItemNameByID then
		local ok, n = pcall(C_Item.GetItemNameByID, id)
		if ok and type(n) == "string" and n ~= "" then name = n end
	end
	if not name then
		local c = ns.db and ns.db.itemNames
		name = type(c) == "table" and type(c.names) == "table" and c.names[id] or nil
		if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
	end
	return name
end
Info.ReagentName = ReagentName

-- The search terms for the product and every reagent of the recipe, in its order (Ben, Dec 24: a reagent in the bags,
-- Soul Dust, was left out): exact names, the amount still missing; a reagent you have enough of is
-- searched too and its group says "in bags (n)".
--
-- The product comes first (round 12, Ben: Bolt of Mageweave with Mageweave Cloth, to compare buying
-- it ready-made with crafting it): its group says "Product" and what crafting one costs.
function Info.Terms(r)
	local terms = {}
	local product = r and r.out and ReagentName(r.out)
	if product then
		local note = L["Product"]
		if r.priced and (r.qty or 0) > 0 and ns.Money then
			note = L["Product · crafting one costs %s"]:format(ns.Money(floor(r.cost / r.qty + 0.5)))
		end
		terms[1] = { term = product, filters = { exact = true, id = r.out, note = note, product = true } }
	end
	for _, e in ipairs(r and r.reagents or {}) do
		local name = ReagentName(e.id)
		if name then
			local short = max((e.need or 1) - (e.have or 0), 0)
			local f = { exact = true, qty = short > 0 and short or nil, id = e.id }
			if short == 0 then f.note = L["in bags (%d)"]:format(e.have or 0) end
			terms[#terms + 1] = { term = name, filters = f }
		end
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

-- Frames of other addons in the recipe form (read only): Auctionator draws its own "To Craft" and
-- "Profit" lines under the reagents (Ben, Dec 24: both blocks were drawn on top of each other). A
-- shown child that is not ours and has an Auctionator name, or a text line naming a craft price.
local function IsOthers(fr)
	if fr == panel or not (fr.IsShown and fr:IsShown()) then return false end
	local name = fr.GetName and fr:GetName()
	if type(name) == "string" and name:find("^Auctionator") then return true end
	for _, region in ipairs({ fr:GetRegions() }) do
		if region.GetObjectType and region:GetObjectType() == "FontString" then
			local text = region:GetText()
			if type(text) == "string" and not (issecretvalue and issecretvalue(text))
				and (text:find(L["To Craft:"], 1, true) or text:find("To Craft", 1, true)) then
				return true
			end
		end
	end
	return false
end

function Info.Others(f)
	local out = {}
	if not (f and f.GetChildren) then return out end
	for _, child in ipairs({ f:GetChildren() }) do
		if IsOthers(child) then out[#out + 1] = child end
	end
	local named = rawget(_G, "AuctionatorCraftingInfoProfessionsFrame")
	if type(named) == "table" and named ~= panel and named.IsShown and named:IsShown() then
		local dup = false
		for _, o in ipairs(out) do dup = dup or o == named end
		if not dup then out[#out + 1] = named end
	end
	return out
end

local function Bottom(fr)
	if not (fr and fr.IsShown and fr:IsShown() and fr.GetBottom) then return nil end
	local ok, b = pcall(fr.GetBottom, fr)
	return ok and type(b) == "number" and b or nil
end

-- Our block goes under everything in the reagents column: the reagents, the optional and finishing
-- reagents when shown, and Auctionator's block when it is there; left edge in line with the reagents.
function Info.Place()
	if not (panel and form) then return end
	local f = form
	local base = type(f.Reagents) == "table" and f.Reagents.GetObjectType and f.Reagents or nil
	local stack = {}
	for _, k in ipairs({ "Reagents", "OptionalReagents", "FinishingReagents" }) do
		local fr = f[k]
		if type(fr) == "table" and fr.GetObjectType and fr.IsShown and fr:IsShown() then stack[#stack + 1] = fr end
	end
	local others = Info.Others(f)
	for _, o in ipairs(others) do stack[#stack + 1] = o end
	-- the lowest one on screen; before the first layout (no positions yet) Auctionator's block, else
	-- the last shown reagent block
	local lowest, low = nil, nil
	for _, fr in ipairs(stack) do
		local b = Bottom(fr)
		if b and (not low or b < low) then lowest, low = fr, b end
	end
	lowest = lowest or others[1] or stack[#stack]
	panel:ClearAllPoints()
	if lowest then
		local dx = 0
		local bl, ll = base and base.GetLeft and base:GetLeft(), lowest.GetLeft and lowest:GetLeft()
		if type(bl) == "number" and type(ll) == "number" then dx = bl - ll end
		panel:SetPoint("TOPLEFT", lowest, "BOTTOMLEFT", dx, -10)
	else
		panel:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 20, 50)
	end
	panel.below = lowest
end

-- The reagent slots the game shows (read only): { slot, itemID } per basic reagent slot.
local function Slots(f)
	local out = {}
	local groups = type(f) == "table" and type(f.reagentSlots) == "table" and f.reagentSlots or {}
	for _, list in pairs(groups) do
		for _, slot in ipairs(type(list) == "table" and list or {}) do
			local sch = slot.reagentSlotSchematic
			if not sch and slot.GetReagentSlotSchematic then
				local ok, v = pcall(slot.GetReagentSlotSchematic, slot)
				sch = ok and v or nil
			end
			local first = type(sch) == "table" and sch.reagents and sch.reagents[1]
			if first and first.itemID and slot.IsShown and slot:IsShown() then out[#out + 1] = { slot = slot, id = first.itemID } end
		end
	end
	return out
end

local function MarkTip(self)
	local ah, vendor = Info.Sources(self.itemID)
	local Money = ns.Money or tostring
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine((ns.GetItemInfo and ns.GetItemInfo(self.itemID)) or L["Reagent"])
	GameTooltip:AddDoubleLine(L["Auction house"], ah and Money(floor(ah + 0.5)) or "–", 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:AddDoubleLine(L["Merchant"], vendor and Money(floor(vendor + 0.5)) or "–", 0.8, 0.8, 0.8, 1, 1, 1)
	if ah and vendor then
		GameTooltip:AddLine(ah < vendor and L["Cheaper at the auction house: To Craft counts that price."]
			or L["Cheaper at the merchant: To Craft counts the merchant price."], 1, 1, 1, true)
	end
	GameTooltip:Show()
end

-- A small arrow next to each reagent a merchant sells: green up, the auction house is cheaper; red
-- down, the merchant is. Own frames only, anchored to the game's slot.
function Info.Marks()
	if not panel then return end
	panel.marks = panel.marks or {}
	local used = 0
	for _, s in ipairs(Slots(form)) do
		local mark = Info.VendorMark(s.id)
		local m = mark and ns.MARK and ns.MARK[mark]
		if m then
			used = used + 1
			local b = panel.marks[used]
			if not b then
				b = CreateFrame("Frame", nil, panel)
				b:SetSize(14, 14)
				b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				b.text:SetPoint("CENTER")
				b:EnableMouse(true)
				b:SetScript("OnEnter", MarkTip)
				b:SetScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
				panel.marks[used] = b
			end
			b.itemID = s.id
			b.text:SetText(m)
			b:ClearAllPoints()
			local slot = s.slot
			local name = slot.Name
			if type(name) == "table" and name.GetStringWidth then
				b:SetPoint("LEFT", name, "LEFT", (name:GetStringWidth() or 0) + 4, 0)
			elseif type(slot.Button) == "table" then
				b:SetPoint("CENTER", slot.Button, "TOPRIGHT", -2, -2)
			else
				b:SetPoint("RIGHT", slot, "RIGHT", -2, 0)
			end
			if slot.GetFrameLevel then b:SetFrameLevel(slot:GetFrameLevel() + 5) end
			b:Show()
		end
	end
	for i = used + 1, #panel.marks do panel.marks[i]:Hide() end
end

local function Fit(fs, text)
	if ns.Kit and ns.Kit.Fit then ns.Kit.Fit(fs, text, 8) else fs:SetText(text) end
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
	Info.Place()
	panel:Show()
	local Money = ns.Money or tostring
	-- the texts fit their width (smaller font), never cut
	panel.cost:SetWidth(panel:GetWidth() - panel.search:GetWidth() - 12)
	panel.profit:SetWidth(panel:GetWidth())
	Fit(panel.cost, L["To Craft:"] .. " " .. (r.priced and Money(floor(r.cost + 0.5)) or L["(no price data)"]))
	Fit(panel.profit, L["Profit:"] .. " " .. (r.profit and (ns.Gain and ns.Gain(r.profit) or Money(r.profit)) or L["(no price data)"]))
	local canSearch = ns.ahOpen and r.reagents[1] ~= nil
	panel.search:SetEnabled(canSearch and true or false)
	Info.Marks()
end

-- Auctionator and the game lay out after Init: place again a moment later.
function Info.Later()
	if C_Timer and C_Timer.After then
		C_Timer.After(0, Info.Update)
		C_Timer.After(0.3, Info.Update)
	end
end

local function Tip(self)
	local r = panel.data
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine(L["Search"])
	if not ns.ahOpen then
		GameTooltip:AddLine(L["Open the auction house to search for the missing reagents."], 1, 0.82, 0, true)
	elseif not (r and r.reagents[1]) then
		GameTooltip:AddLine(L["This recipe needs no reagents."], 1, 1, 1, true)
	else
		GameTooltip:AddLine(L["Opens VendorFloor's Buy side with the product and every reagent of this recipe, one group each:"], 1, 1, 1, true)
		local product = r.out and ReagentName(r.out)
		if product then GameTooltip:AddLine(("%s · %s"):format(product, L["Product"]), 1, 0.82, 0) end
		for _, e in ipairs(r.reagents) do
			local name = ReagentName(e.id) or ("#" .. e.id)
			local short = max((e.need or 1) - (e.have or 0), 0)
			if short > 0 then
				GameTooltip:AddLine(("%d× %s"):format(short, name), 0.8, 0.8, 0.8)
			else
				GameTooltip:AddLine(("%s · %s"):format(name, L["in bags (%d)"]:format(e.have or 0)), 0.55, 0.55, 0.55)
			end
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
	panel:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 20, 50) -- placed under the reagents in Info.Place
	panel.cost = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.cost:SetPoint("TOPLEFT", 0, 0)
	panel.cost:SetJustifyH("LEFT")
	panel.profit = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.profit:SetPoint("TOPLEFT", panel.cost, "BOTTOMLEFT", 0, -6)
	panel.profit:SetJustifyH("LEFT")
	panel.cost:SetWordWrap(false)
	panel.profit:SetWordWrap(false)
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
	f:HookScript("OnShow", function() Info.Update() Info.Later() end)
end

Info.Build = Build -- for the tests (the game builds through Info.Hook)
function Info.Panel() return panel end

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
		Info.Later()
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
