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
			if row.nameX then row.name:SetPoint("RIGHT", row, "RIGHT", row.nameX, 0) else row.name:SetPoint("RIGHT", row.price, "LEFT", -6, 0) end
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

-- A small line under an amount of the Sell list, the amount moved up for it: what the price comes from, why the
-- current low does not count (Sell.lua ns.SellPriceNote, ns.SellLowNote).
local NOTE_UP, NOTE_DOWN = 6, -7
local function ShowNote(row, key, text, strong)
	local at, notes = row[key], row.notes
	local fs = notes and notes[key]
	if not text and not (fs and fs:IsShown()) then return end
	local x = row.colX and row.colX[key] or -6
	at:ClearAllPoints()
	at:SetPoint("RIGHT", x, text and NOTE_UP or 0)
	if not text then return fs:Hide() end
	if not fs then
		fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		local font, _, flags = fs:GetFont()
		if font then fs:SetFont(font, 10, flags) end
		fs:SetJustifyH("RIGHT")
		fs:SetWordWrap(false)
		row.notes = notes or {}
		row.notes[key] = fs
	end
	local C = ns.C and ns.C.muted
	if strong then fs:SetTextColor(0.88, 0.71, 0.35) elseif C then fs:SetTextColor(C[1], C[2], C[3]) end
	fs:ClearAllPoints()
	fs:SetPoint("RIGHT", x, NOTE_DOWN)
	fs:SetWidth(at:GetWidth())
	ns.FitLine(fs, text)
	fs:Show()
end

local function ShowNotes(row, s)
	local p = s and not s.auctionID and s.plan
	local search = ns.sell and ns.sell.search
	local asking = search and search.auto and search.row == s -- "…" in place of the price
	local pill = row.ownPill and row.ownPill:IsShown()
	if p and not (asking or pill) then ShowNote(row, "price", ns.SellPriceNote(p)) else ShowNote(row, "price") end
	ShowNote(row, "value", p and ns.SellLowNote(p) or nil)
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

function ns.UpdateClearAll(on)
	local f = ns.ui
	if not (f and f.summary and f.share and ns.SellOwnCount) then return end
	local n = on and ns.SellOwnCount() or 0
	local b = f.clearAll
	if n == 0 then
		if b then b:Hide() end
		return
	end
	if not b then
		b = ns.FlatButton(f.share:GetParent(), 160, 18)
		-- exactly as wide as Share and "Scan all" under it (Ben, Dec 28). Both hang on the big button
		-- only, never on the summary, which anchors to this button (#146)
		b:SetPoint("BOTTOMLEFT", f.share, "TOPLEFT", 0, 4)
		b:SetPoint("BOTTOMRIGHT", f.scanAll or f.share, "TOPRIGHT", 0, 4)
		b:SetScript("OnClick", AskClearAll)
		Tip(b, L["Clear all"], L["Removes every price you set yourself. Asks first."])
		f.clearAll = b
	end
	b:Show()
	b:SetText("")
	local fs = b:GetFontString()
	local text = n == 1 and L["1 price set by you · Clear all"] or L["%d prices set by you · Clear all"]:format(n)
	local room = (b:GetWidth() or 0) - 12
	if fs and room > 40 then
		fs:SetWidth(room)
		if fs.SetWordWrap then fs:SetWordWrap(false) end
		ns.FitLine(fs, text)
	else
		b:SetText(text)
	end
end

-- The summary line of the Sell side runs above the footer's buttons, so it ends at what stands in
-- its own row (Clear all, the buy offer, the gold on hand), not at Share further down: there it was
-- cut ("... Click one for its current l..."). off: the other sides, as built (Window.lua).
function ns.PlaceSummary(on)
	local f = ns.ui
	if not (f and f.summary and f.share) then return end
	if not (on or f.summaryPlaced) then return end
	f.summaryPlaced = on or nil
	local x = f.modern and 14 or 6
	f.summary:ClearAllPoints()
	f.summary:SetPoint("BOTTOMLEFT", x, 48)
	f.summary:SetWordWrap(false)
	if not on then
		f.summary:SetPoint("RIGHT", f.share, "LEFT", -12, 0)
		return
	end
	local right = f.clearAll and f.clearAll:IsShown() and f.clearAll or f.restock and f.restock:IsShown() and f.restock
	if right then
		f.summary:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT", -12, 0)
	elseif f.gold then
		f.summary:SetPoint("BOTTOMRIGHT", f.gold, "BOTTOMLEFT", -12, -2)
	else
		f.summary:SetPoint("BOTTOMRIGHT", f.body, "BOTTOMRIGHT", -12, 48)
	end
end

-- The summary on one line, whole: a second line would run up into the list (Ben, Dec 28). A text that
-- does not fit in a readable size first loses its last sentence (the hint), then gets smaller.
function ns.FitSummary(text)
	local fs = ns.ui and ns.ui.summary
	if not fs then return end
	fs:SetWordWrap(false)
	ns.FitLine(fs, text)
	while fs.GetFont do
		local _, size = fs:GetFont()
		if type(size) ~= "number" or size >= 10 then break end
		local shorter = text:match("^(.+[%.!%?]) .+$")
		if not shorter then break end
		text = shorter
		ns.FitLine(fs, text)
	end
end

---------------------------------------------------------------------------
-- Vendor verdict: buy the cheap listings of exactly this item when that pays (Ben, Dec 26)
---------------------------------------------------------------------------

local CUT = 0.95
local MIN_EXTRA, MIN_SHARE = 10000, 0.25 -- extra gain over the vendor: 1g and a quarter of the cost
local MAX_AUCTIONS, OWN_TIMES = 5, 3     -- at most 5 auctions (items) or 3 times your own units
local MIN_DAYS = 3                       -- daily lows are evidence from 3 days on, not from this search alone

-- What speaks for a sale at target: "sales" (yours), "suffix" (sales of this suffix) or "lows" (the
-- robust value of the daily lows).
local function Evidence(row, p, target)
	local sold = not row.variant and ns.SoldPrice and ns.SoldPrice(row.id)
	if sold and sold >= target then return "sales", sold end
	-- the row's own history, its suffix included (Sales.lua)
	local h = ns.SellHistory and row.name and ns.SellHistory(ns.OwnKey(row))
	if h and h.price and h.price >= target and time() - (h.lastSold or 0) < 14 * 86400 then return "sales", h.price end
	local n = ns.Groups and ns.Groups.SellDemand(row) or 0
	if n > 0 then return "suffix", n end
	if p.robustFrom == "lows" and (p.robustDays or 0) >= MIN_DAYS and p.robust >= target then return "lows", p.robust, p.robustDays end
end

-- For a row held at the vendor price: what buying the cheaper listings of others brings, or nil
-- and why not (ns.SellRestockWhy has the texts). target: the next price above them that is over the
-- vendor level and at most the robust value (without one: the similar items' value); units, cost,
-- deposit (of all you would post), extra (over selling your own units to the vendor), evidence.
function ns.SellRestock(row)
	if not ns.FeatureOn("buy") then return nil end -- the buying happens on Buy
	if not row then return nil end
	local p = row.plan or ns.SellPlan(row)
	local vendor = p.vendorPrice
	if not (p.vendor and p.hold and p.rule ~= "yours" and vendor and vendor > 0) then return nil end
	if p.vendor == "fees" or p.vendor == "odds" then return nil, "fees" end
	if p.deOut then return nil, "de" end
	if p.fell then return nil end -- given up at a loss: not the time to buy more of it
	if p.slow or p.vendor == "slow" then return nil, "slow" end
	if p.vendor == "substitute" then return nil, "substitute" end
	local s = ns.sell.lows[row.key]
	if not (s and s.list) or s.quick then return nil, "unsearched" end
	if not s.list[1] then return nil, "nobelow" end
	-- a variant whose key names no suffix: its listings and prices are not its own
	if row.variant and not (row.itemKey and (row.itemKey.itemSuffix or 0) ~= 0) then return nil, "variant" end
	local value = p.robust
	if not value and ns.Groups then
		local ratio = ns.Groups.Similar(row)
		value = ratio and floor(vendor * ratio)
	end
	if not value then return nil, "novalue" end
	local limit = ns.SellMarket.VendorLimit(vendor, p.basis == "vendor" and p.breakEven or nil)
	local target, units, cost = nil, 0, 0
	for _, e in ipairs(s.list) do
		if e[1] > limit and e[1] >= p.breakEven then target = e[1] break end
		units, cost = units + e[2], cost + e[1] * e[2]
	end
	if not target then return nil, "notarget" end
	if units == 0 then return nil, "nobelow" end
	if target > value then return nil, "above", target, value end
	if ns.ResalePrice and row.name then
		local _, unsold = ns.ResalePrice(target, ns.OwnKey(row))
		if unsold then return nil, "unsold", unsold.failed end
	end
	local own = row.count or 1
	local most = row.commodity and OWN_TIMES * own or max(OWN_TIMES * own, MAX_AUCTIONS)
	if units > most then return nil, "toomany", units, most end
	local one = ns.UnitDeposit and ns.UnitDeposit(row.id, ns.SellDuration(row.id)) or 0
	local deposit = floor(one * (units + own) + 0.5)
	local extra = (units + own) * floor(target * CUT) - cost - deposit - own * vendor
	local need = max(MIN_EXTRA, ceil(cost * MIN_SHARE))
	if extra < need then return nil, "gain", extra, need end
	local kind, n, days = Evidence(row, p, target)
	if not kind then return nil, "noevidence", target end
	return { target = target, units = units, cost = cost, deposit = deposit, extra = extra,
		evidence = kind, n = n, days = days }
end

-- The one line of the "Skip · vendor it" tooltip that says why no purchase is offered.
function ns.SellRestockWhy(row, why, a, b)
	if why == "fees" then return L["No buy offer: too many deposits lost on it."] end
	if why == "de" then return L["No buy offer: disenchanting brings more."] end
	if why == "slow" then return L["No buy offer: slow seller, under a fifth of your ended auctions sold."] end
	if why == "substitute" then return L["No buy offer: a similar item on offer is too cheap."] end
	if why == "unsearched" then return L["No buy offer yet: click the item to search its current low."] end
	if why == "variant" then return L["No buy offer: its listings cannot be told apart from other variants."] end
	if why == "novalue" then return L["No buy offer: no believable target, too little price data."] end
	if why == "notarget" then return L["No buy offer: nothing is listed above the vendor level to sell at."] end
	if why == "above" then
		return L["No buy offer: no believable target, the next listing (%s) is above the usual value (%s)."]
			:format(ns.Money(a), ns.Money(b))
	end
	if why == "unsold" then return L["No buy offer: yours ran out unsold at %s."]:format(ns.Money(a)) end
	if why == "nobelow" then return L["No buy offer: no listings below a believable target."] end
	if why == "toomany" then
		local text = row.commodity and L["No buy offer: too many to buy (%d units, at most %d)."]
			or L["No buy offer: too many to buy (%d auctions, at most %d)."]
		return text:format(a, b)
	end
	if why == "gain" then return L["No buy offer: gain too small (%s, needed %s)."]:format(ns.Gain(a), ns.Money(b)) end
	if why == "noevidence" then return L["No buy offer: nothing shows that it sells at %s."]:format(ns.Money(a)) end
end

-- The tooltip of the big button while it says "Skip · vendor it" and no purchase is offered above.
local function SkipTip(self)
	self.skipTip = false
	if not (db and db.tab == "sell" and ns.SellPage() == "sell") then return end
	local row = ns.sell.sel
	if not row or ns.SellActionState() ~= L["Skip · vendor it"] then return end
	local offer, why, a, b = ns.SellRestock(row)
	local line = not offer and why and ns.SellRestockWhy(row, why, a, b)
	if not line then return end
	self.skipTip = true
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:AddLine(L["Skip · vendor it"])
	GameTooltip:AddLine(line, 1, 1, 1, true)
	GameTooltip:AddLine(L["Shift-click the item to search it in Buy yourself."], 0.7, 0.7, 0.7, true)
	GameTooltip:Show()
end

function ns.SellRestockText(o)
	return L["Buy %d below · sell at %s"]:format(o.units, ns.Money(o.target)) .. "  " .. ns.Gain(o.extra)
end

-- Opens Buy > Search for exactly this item with the listings below the target marked. Nothing is
-- bought: each purchase is a click there. The row is searched again when you are back on Sell.
function ns.SellRestockClick(row)
	local o = ns.SellRestock(row)
	if not o then return false end
	if not ns.ahOpen then ns.SellStatus(L["The auction house must be open."]) return false end
	ns.sell.restock = row.key
	ns.sell.lows[row.key] = nil
	if row.commodity or not row.itemKey then ns.BuySearchItem(row.id)
	else ns.BuyOpenNamed(row.id, row.name, row.itemKey) end
	if ns.BuyMark then ns.BuyMark(row.id, o.target) end
	return true
end

local function RestockTip(self)
	local o = self.offer
	if not o then return end
	local function Line(label, text) GameTooltip:AddDoubleLine(label, text, 0.7, 0.7, 0.7, 1, 1, 1) end
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:AddLine(L["Buy the cheaper listings first"])
	Line(L["Target price per unit"], ns.Money(o.target))
	Line(L["Units to buy"], tostring(o.units))
	Line(L["Cost"], ns.Money(o.cost))
	Line(L["Deposits to post everything"], ns.Money(o.deposit))
	Line(L["Gain over selling to the vendor"], ns.Gain(o.extra))
	local why = o.evidence == "sales" and L["Your last sale: %s."]:format(ns.Money(o.n))
		or o.evidence == "suffix" and L["Sales of this suffix in the last 14 days: %d."]:format(o.n)
		or L["Daily lows of %d days: %s."]:format(o.days or 0, ns.Money(o.n))
	GameTooltip:AddLine(why, 0.7, 0.7, 0.7, true)
	GameTooltip:AddLine(L["Opens Buy > Search with these listings marked. Every purchase is your click."], 1, 1, 1, true)
	GameTooltip:Show()
end

-- The button above "Skip · vendor it", only while the offer pays.
function ns.UpdateRestock(on)
	local f = ns.ui
	if not (f and f.action and f.share and ns.SellRestock) then return end
	if not f.action.vfSkipTip then
		f.action.vfSkipTip = true
		f.action:HookScript("OnEnter", SkipTip)
	end
	-- the row under the button changed with the mouse still on it
	if f.action.skipTip and GameTooltip:GetOwner() == f.action then
		GameTooltip:Hide()
		SkipTip(f.action)
	end
	local row = on and ns.sell.sel or nil
	local o = row and ns.SellRestock(row)
	local b = f.restock
	if not o then
		if b then b:Hide() end
		return
	end
	if not b then
		b = ns.FlatButton(f.share:GetParent(), 200, 18)
		b:SetPoint("BOTTOMRIGHT", f.action, "TOPRIGHT", 0, 4)
		b:SetScript("OnClick", function(self) ns.SellRestockClick(self.row) end)
		b:HookScript("OnEnter", RestockTip)
		b:HookScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
		ns.CentreText(b, 420)
		f.restock = b
	end
	b.row, b.offer = row, o
	b:SetText(ns.SellRestockText(o))
	b:Show()
end

---------------------------------------------------------------------------
-- Search in Your auctions
---------------------------------------------------------------------------

local Find = { text = "", at = 1, list = {}, lit = {} }
ns.OwnFind = Find

local function NameOf(r)
	return (ns.LinkName(r.link) or r.name or ""):lower()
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
	-- the field stays in the middle; what belongs to a search shows right of it while there is one
	for _, part in ipairs({ ui.count, ui.up, ui.down }) do part:SetShown(Find.text ~= "") end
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
	ui:SetSize(180, 22)
	-- under the summary bar (AuctionsSum.lua), above the list's header
	ui:SetPoint("TOP", body, "TOP", 0, ns.ui.modern and -101 or -12) -- Blizzard's look: the free row on top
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
	ShowNotes(row, s)
	local at = s and s.auctionID and Find.lit[s]
	if at and not row.find then
		row.find = row:CreateTexture(nil, "BACKGROUND", nil, 1)
		row.find:SetAllPoints()
	end
	if not row.find then return end
	row.find:SetShown(at and true or false)
	if at then row.find:SetColorTexture(ns.C.gold[1], ns.C.gold[2], ns.C.gold[3], at == Find.at and 0.34 or 0.14) end
end
