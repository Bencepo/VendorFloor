-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Extras of the Sell side's rows (2.0.2): your own price as a gold pill with a pencil (click: edit)
-- and an x (clear), "Clear all" in the footer, and the search in Your auctions (the list stays
-- whole, matches are lit, the arrows jump between them).

local _, ns = ...
local floor, max, min, ceil = math.floor, math.max, math.min, math.ceil
local ipairs = ipairs
local L = ns.L
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local CLOSE_TEX = "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\close"
local CHEVRON = "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\chevron_down"
local ART = "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\"
local PENCIL = "Interface\\Buttons\\UI-GuildButton-PublicNote-Up"

local function Tip(frame, title, text)
	frame:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(title)
		if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
end

---------------------------------------------------------------------------
-- The gold pill of a price you set
---------------------------------------------------------------------------

local function MakePill(row)
	local C = ns.C
	local b = CreateFrame("Button", nil, row)
	b:SetHeight(18)
	b:SetFrameLevel(row:GetFrameLevel() + 2)
	b.rim = ns.Pill(b, ART, "BACKGROUND", 0)
	b.fill = ns.Pill(b, ART, "BACKGROUND", 1)
	local pencil = b:CreateTexture(nil, "ARTWORK")
	pencil:SetSize(12, 12)
	pencil:SetPoint("LEFT", 6, 0)
	pencil:SetTexture(PENCIL)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.text:SetPoint("LEFT", pencil, "RIGHT", 4, 0)
	b.text:SetWordWrap(false)
	b.x = CreateFrame("Button", nil, b)
	b.x:SetSize(14, 14)
	b.x:SetPoint("RIGHT", -4, 0)
	local mark = b.x:CreateTexture(nil, "ARTWORK")
	mark:SetSize(9, 9)
	mark:SetPoint("CENTER")
	mark:SetTexture(CLOSE_TEX)
	mark:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
	b.x:SetScript("OnClick", function() if b.item then ns.SellSetPrice(ns.OwnKey(b.item), nil) end end)
	Tip(b.x, L["Clear your price"])
	b:SetScript("OnClick", function() if b.item then ns.SellAskPrice(b.item) end end)
	Tip(b, L["Your price"], L["Click to change it."])
	return b
end

local function ShowPill(row, s)
	local key = s and not s.auctionID and db and db.sellPrices and ns.OwnKey(s)
	local own = key and db.sellPrices[key]
	local b = row.ownPill
	if not own then
		if b and b:IsShown() then
			b:Hide()
			row.name:SetPoint("RIGHT", row.price, "LEFT", -6, 0)
		end
		return
	end
	if not b then
		b = MakePill(row)
		row.ownPill = b
	end
	b.item = s
	row.price:SetText("")
	b.text:SetText(ns.Money(own))
	local w = ceil((b.text:GetStringWidth() or 0) + 42)
	b:SetWidth(w)
	b:ClearAllPoints()
	b:SetPoint("RIGHT", row.price, "RIGHT", 4, 0)
	b.rim:Place(0, 0, w, 18)
	b.rim:Color(ns.C.gold, 0.9)
	b.fill:Place(1, 1, w - 2, 16)
	b.fill:Color(ns.C.well, 1)
	b:Show()
	-- the name ends before the pill, however far it reaches into its column
	row.name:SetPoint("RIGHT", b, "LEFT", -6, 0)
end

-- The tag before a price that is not the exact live low (Sell.lua ns.SellSourceTag): a text of its
-- own left of the amount, so the amount is never cut; the name ends before it.
local function ShowTag(row, s)
	local tag = s and not s.auctionID and ns.SellSourceTag(s.plan)
	local fs = row.srcTag
	if not tag then
		if fs and fs:IsShown() then
			fs:Hide()
			if not (row.ownPill and row.ownPill:IsShown()) then row.name:SetPoint("RIGHT", row.price, "LEFT", -6, 0) end
		end
		return
	end
	if not fs then
		fs = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		row.srcTag = fs
	end
	fs:SetText(tag)
	fs:ClearAllPoints()
	local wide = row.price:GetStringWidth()
	fs:SetPoint("RIGHT", row.price, "RIGHT", -(ceil(type(wide) == "number" and wide or 0) + 5), 0)
	fs:Show()
	row.name:SetPoint("RIGHT", fs, "LEFT", -6, 0)
end

---------------------------------------------------------------------------
-- "Clear all" in the footer
---------------------------------------------------------------------------

local function AskClearAll()
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (UI and UI.Confirm) then return end
	UI:Confirm(ns.ui and ns.ui.T, {
		title = "VendorFloor", key = "sellClearAll",
		text = L["Clear all %d prices you set yourself? The suggested prices count again."],
		args = { ns.SellOwnCount() },
		accept = L["Clear all"],
		onAccept = function() ns.SellClearPrices() end,
	})
end
ns.AskClearPrices = AskClearAll

function ns.UpdateClearAll(on)
	local f = ns.ui
	if not (f and f.summary and f.share and ns.SellOwnCount) then return end
	local n = on and ns.SellOwnCount() or 0
	local b = f.clearAll
	if n == 0 then
		if b and b:IsShown() then
			b:Hide()
			f.summary:SetPoint("RIGHT", f.share, "LEFT", -12, 0)
		end
		return
	end
	if not b then
		b = ns.FlatButton(f.share:GetParent(), 160, 18)
		-- anchored to Share only: the summary anchors to this button (#146)
		b:SetPoint("BOTTOMRIGHT", f.share, "TOPRIGHT", 0, 4)
		b:SetScript("OnClick", AskClearAll)
		Tip(b, L["Clear all"], L["Removes every price you set yourself. Asks first."])
		f.clearAll = b
	end
	b:SetText(n == 1 and L["1 price set by you · Clear all"] or L["%d prices set by you · Clear all"]:format(n))
	local fs = b:GetFontString()
	local w = fs and fs.GetStringWidth and fs:GetStringWidth()
	if type(w) == "number" then b:SetWidth(ceil(w) + 20) end
	b:Show()
	f.summary:SetPoint("RIGHT", b, "LEFT", -12, 0)
end

---------------------------------------------------------------------------
-- Search in Your auctions
---------------------------------------------------------------------------

local Find = { text = "", at = 1, list = {}, lit = {} }
ns.OwnFind = Find

local function NameOf(r)
	return ((r.link and r.link:match("|h%[(.-)%]|h")) or r.name or ""):lower()
end

-- The matching rows of your auctions (indexes in the list), and the current one kept in range.
function Find.Update()
	local list, lit = Find.list, Find.lit
	for k in pairs(lit) do lit[k] = nil end
	for i = #list, 1, -1 do list[i] = nil end
	local text = Find.text:lower()
	if text ~= "" then
		for i, r in ipairs(ns.own and ns.own.rows or {}) do
			if NameOf(r):find(text, 1, true) then
				list[#list + 1] = i
				lit[r] = #list
			end
		end
	end
	Find.at = max(1, min(Find.at, #list))
	Find.Paint()
end

function Find.Paint()
	local ui = Find.ui
	if not ui then return end
	ui.count:SetText(Find.text == "" and "" or #Find.list == 0 and L["no match"] or L["%d of %d"]:format(Find.at, #Find.list))
	ui.up:SetEnabled(#Find.list > 1)
	ui.down:SetEnabled(#Find.list > 1)
end

-- Scrolls the current match into the middle of the list.
local function Reveal()
	local i = Find.list[Find.at]
	if i then
		local n = ns.own and #ns.own.rows or 0
		local offset = ns.offset or 0
		if i <= offset or i > offset + ns.ROWS then
			ns.offset = max(0, min(i - floor(ns.ROWS / 2) - 1, n - ns.ROWS))
		end
	end
	if ns.RenderRows then ns.RenderRows() end
end

function Find.Set(text)
	text = text or ""
	if text == Find.text then return end
	Find.text, Find.at = text, 1
	Find.Update()
	Reveal()
end

function Find.Jump(step)
	Find.Update()
	local n = #Find.list
	if n == 0 then return end
	Find.at = (Find.at - 1 + step) % n + 1
	Find.Paint()
	Reveal()
end

local function Arrow(parent, up, onClick)
	local b = ns.FlatButton(parent, 22, 22)
	local t = b:CreateTexture(nil, "OVERLAY")
	t:SetSize(12, 12)
	t:SetPoint("CENTER")
	t:SetTexture(CHEVRON)
	if up then t:SetTexCoord(0, 1, 1, 0) end
	b:SetScript("OnClick", onClick)
	return b
end

local function Build()
	local body = ns.ui and ns.ui.body
	if not body then return nil end
	local ui = CreateFrame("Frame", nil, body)
	ui:SetSize(300, 22)
	-- under the summary bar (AuctionsSum.lua), above the list's header
	ui:SetPoint("TOP", body, "TOP", 0, ns.ui.modern and -108 or -12) -- Blizzard's look: the free row on top
	local box = ns.Kit.Edit(ui, 180)
	box:SetPoint("LEFT", 0, 0)
	box:SetTextInsets(24, 8, 0, 0)
	local glass = box:CreateTexture(nil, "OVERLAY")
	glass:SetSize(12, 12)
	glass:SetPoint("LEFT", 7, 0)
	glass:SetTexture(ART .. "search")
	local hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("LEFT", 24, 0)
	hint:SetText(L["Search your auctions"])
	box:SetScript("OnTextChanged", function(self)
		hint:SetShown(self:GetText() == "")
		Find.Set(self:GetText())
	end)
	box:SetScript("OnEnterPressed", function() Find.Jump(1) end)
	box:SetScript("OnEscapePressed", function(self)
		self:SetText("")
		Find.Set("")
		self:ClearFocus()
	end)
	ui.box = box
	ui.count = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	ui.count:SetPoint("LEFT", box, "RIGHT", 6, 0)
	ui.count:SetWidth(60)
	ui.up = Arrow(ui, true, function() Find.Jump(-1) end)
	ui.up:SetPoint("LEFT", ui.count, "RIGHT", 6, 0)
	ui.down = Arrow(ui, false, function() Find.Jump(1) end)
	ui.down:SetPoint("LEFT", ui.up, "RIGHT", 4, 0)
	Find.ui = ui
	return ui
end

-- Shown on Sell > Your auctions only (UI.lua ns.Refresh).
function Find.Show(on)
	if on and not Find.ui then Build() end
	if not Find.ui then return end
	Find.ui:SetShown(on and true or false)
	if on then Find.Paint() end
end

-- A thin accent edge on a row whose price was searched and can be posted (Sell.lua ns.SellReady).
local function ShowReady(row, s)
	local on = s and ns.SellReady and ns.SellReady(s)
	if on and not row.ready then
		row.ready = row:CreateTexture(nil, "BORDER")
		row.ready:SetPoint("TOPLEFT", 0, -1)
		row.ready:SetPoint("BOTTOMLEFT", 0, 1)
		row.ready:SetWidth(2)
	end
	if not row.ready then return end
	row.ready:SetShown(on and true or false)
	if on then row.ready:SetColorTexture(ns.C.gold[1], ns.C.gold[2], ns.C.gold[3], 0.9) end
end

-- Every row of the list as it is drawn (UI.lua): the pill of your price, the light of a match.
function ns.DecorateRow(row, s)
	ShowReady(row, s)
	ShowPill(row, s)
	ShowTag(row, s)
	local at = s and s.auctionID and Find.lit[s]
	if at and not row.find then
		row.find = row:CreateTexture(nil, "BACKGROUND", nil, 1)
		row.find:SetAllPoints()
	end
	if not row.find then return end
	row.find:SetShown(at and true or false)
	if at then row.find:SetColorTexture(ns.C.gold[1], ns.C.gold[2], ns.C.gold[3], at == Find.at and 0.34 or 0.14) end
end
