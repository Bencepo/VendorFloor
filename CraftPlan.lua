-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Clicks on the crafting tab (Ben, Dec 24): a right-click opens a small menu (Ignore this recipe,
-- Ignored recipes (n)); the ignored recipes are listed in a window of their own (round 12), opened by
-- the tab's "Ignored recipes (n)" button, that menu and Professions > Ignored recipes; a left-click asks how many to craft, with a suggestion from the whole
-- market, then opens the reagents still missing on the Buy side one after the other (each purchase
-- stays the player's click) and remembers the product's sale price for the Sell tab (Targets.lua).

local _, ns = ...
local floor, max, min = math.floor, math.max, math.min
local ipairs, next, pairs, setmetatable, tonumber, tostring, type =
	ipairs, next, pairs, setmetatable, tonumber, tostring, type
local tconcat, tsort, wipe = table.concat, table.sort, wipe
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local GetItemInfo = ns.GetItemInfo

local P = { MAX = 999 }
ns.CraftPlan = P

local function DB() return ns.db end
local function Status(msg)
	if ns.SetStatus then ns.SetStatus(msg) end
	if ns.RefreshWindow then ns.RefreshWindow() end
end
local function Name(id) return (GetItemInfo(id)) or ("item:" .. id) end

---------------------------------------------------------------------------
-- Hidden recipes, per character
---------------------------------------------------------------------------

local function Hidden(create)
	local db = DB()
	if not db then return nil end
	local char = ns.CharKey()
	if create then
		db.craftHidden = db.craftHidden or {}
		db.craftHidden[char] = db.craftHidden[char] or {}
	end
	return db.craftHidden and db.craftHidden[char]
end
P.Hidden = Hidden

function P.HiddenCount()
	local n = 0
	for _ in pairs(Hidden() or {}) do n = n + 1 end
	return n
end

function ns.CraftHide(c)
	if not (c and c.id) then return end
	Hidden(true)[c.id] = c.recipe or c.name or true
	ns.craftDirty = true
	Status(L["Ignored on the crafting tab: %s. \"Ignored recipes\" next to the summary brings it back."]:format(c.link or c.name or "?"))
end

-- id nil: every hidden recipe of this character.
function ns.CraftShow(id)
	local h = Hidden()
	if not h then return end
	if id then h[id] = nil else for k in pairs(h) do h[k] = nil end end
	local db = DB()
	if not next(h) then db.craftHidden[ns.CharKey()] = nil end
	ns.craftDirty = true
	if ns.RefreshWindow then ns.RefreshWindow() end
	if P.win and P.win:IsShown() then P.win:Fill() end
end

-- The recipe as VendorFloor read it from the profession window: its profession and product.
local function RecipeOf(id)
	local db = DB()
	local mine = db and db.recipes and db.recipes[ns.CharKey()]
	for prof, p in pairs(mine or {}) do
		for _, rec in ipairs(type(p) == "table" and p.list or {}) do
			if rec.id == id then return rec, prof end
		end
	end
	return nil, nil
end

-- The ignored recipes of this character, by name: { { id, label, prof, out } ... }.
function P.IgnoredList()
	local h = Hidden() or {}
	local out = {}
	for id, v in pairs(h) do
		local rec, prof = RecipeOf(id)
		local label = type(v) == "string" and v or (rec and rec.name) or ("#" .. id)
		out[#out + 1] = { id = id, label = label, prof = prof, out = rec and rec.out }
	end
	tsort(out, function(a, b) return a.label < b.label end)
	return out
end

-- The list window of the ignored recipes (round 12, Ben: still no place to see and change them):
-- Lists.lua's window, one row per recipe (product icon, name, profession) with Restore, and
-- Restore all. Opened by the crafting tab's "Ignored recipes (n)" button, the Professions menu and
-- the right-click menu of a craft row.
function P.Items()
	local list = {}
	local icon = C_Item and C_Item.GetItemIconByID
	for _, e in ipairs(P.IgnoredList()) do
		local id = e.id
		list[#list + 1] = { id = e.out, text = e.label, detail = e.prof or "", icon = e.out and icon and icon(e.out) or nil,
			remove = function() ns.CraftShow(id) end }
	end
	return list
end

local function FitWidth(button, minWidth)
	local fs = button.GetFontString and button:GetFontString()
	local tw = fs and fs.GetStringWidth and fs:GetStringWidth()
	if type(tw) == "number" then button:SetWidth(max(minWidth, floor(tw + 24))) end
end

function P.Window()
	if P.win or not ns.ListWindow then return P.win end
	local w = ns.ListWindow("VendorFloorIgnoredRecipesFrame", L["VendorFloor: ignored recipes"], 46)
	w.empty:SetText(L["No ignored recipes."])
	-- the row's button brings the recipe back
	for _, row in ipairs(w.rows) do
		row.remove:SetText(L["Restore"])
		FitWidth(row.remove, 70)
	end
	function w:Items() return P.Items() end
	local all = ns.DialogButton and ns.DialogButton(w, 110, 22) or CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
	all:SetSize(110, 22)
	all:SetPoint("TOPRIGHT", -16, -34 - (w.dy or 0))
	all:SetText(L["Restore all"])
	FitWidth(all, 110)
	all:SetScript("OnClick", function() ns.CraftShow(nil) end)
	w.restoreAll = all
	-- how to ignore one: left of Restore all, wraps instead of being cut
	local hint = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hint:SetPoint("TOPLEFT", 18, -36 - (w.dy or 0))
	hint:SetPoint("RIGHT", all, "LEFT", -10, 0)
	hint:SetJustifyH("LEFT")
	hint:SetWordWrap(true)
	hint:SetText(L["Right-click a recipe in the list to ignore it."])
	w.hint = hint
	local render = w.Render
	function w:Render()
		render(self)
		self.restoreAll:SetEnabled(#(self.items or {}) > 0)
	end
	P.win = w
	return w
end

function ns.ToggleIgnoredRecipes()
	local w = P.Window()
	if not w then return end
	if w:IsShown() then w:Hide() else w:Show() end
end

function ns.ShowIgnoredRecipes()
	local w = P.Window()
	if not w then return end
	if w:IsShown() then w:Fill() else w:Show() end
end

-- The "Ignored recipes (n)" entry of the Professions menu (Craft.lua ns.CraftProfMenu): opens the list.
function ns.CraftHiddenMenu(root)
	root:CreateDivider()
	root:CreateButton(L["Ignored recipes (%d)"]:format(P.HiddenCount()), function() ns.ShowIgnoredRecipes() end)
end

-- The right-click menu of a craft row.
function P.FillMenu(root, c)
	root:CreateTitle(c.name or c.recipe or "?")
	if ns.ShowCard then root:CreateButton(L["Item card"], function() ns.ShowCard({ id = c.out, name = c.name, link = c.link }) end) end
	local keep = P.Keep(c)
	root:CreateButton(keep and L["Stock: always %d"]:format(keep) or L["Keep a stock"], function() P.AskKeep(c) end)
	root:CreateButton(L["Ignore this recipe"], function() ns.CraftHide(c) end)
	root:CreateButton(L["Ignored recipes (%d)"]:format(P.HiddenCount()), function() ns.ShowIgnoredRecipes() end)
end

-- MenuUtil is in Forever's client (1.60.1: Chattynator and Questie call it without a check); without
-- it the right-click ignores at once and says in chat where it comes back.
function P.Menu(anchor, c)
	if MenuUtil and MenuUtil.CreateContextMenu then
		MenuUtil.CreateContextMenu(anchor, function(_, root) P.FillMenu(root, c) end)
	else
		ns.CraftHide(c)
		if DEFAULT_CHAT_FRAME then
			DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99VendorFloor:|r " ..
				L["Ignored %s. Restore it in \"Ignored recipes\" on the crafting tab."]:format(c.link or c.name or c.recipe or "?"))
		end
	end
end

-- The crafting tab's "Ignored recipes (n)" button (round 12): always shown on that tab, n may be 0,
-- on the summary's row at its right end (the summary ends left of it, never under it). Round 11 put
-- it over the gold above the buy button, where Ben could not see it. A click opens the list.
function P.UpdateIgnored(show)
	local f = ns.ui
	if not (f and f.summary and f.share) then return end
	local b = f.ignored
	if not b and not show then return end
	if not b then
		b = ns.FlatButton(f.share:GetParent(), 120, 18)
		-- round 13 (Ben's screenshot: in the middle of the footer, over the sharing line): at the
		-- right end, above Share and flush with its right edge, so neither the summary nor
		-- "Sharing prices" lies under it. Anchored to Share only: the summary anchors to this
		-- button, so the button must never depend on the summary (#146, "Cannot anchor to a region
		-- dependent on it").
		b:SetPoint("BOTTOMRIGHT", f.share, "TOPRIGHT", 0, 4)
		b:SetScript("OnClick", function() ns.ToggleIgnoredRecipes() end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(L["Ignored recipes"])
			GameTooltip:AddLine(L["Recipes you ignored with a right-click. Click to see them and restore one, or all."], 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
		f.ignored = b
	end
	b:SetText(L["Ignored recipes (%d)"]:format(P.HiddenCount()))
	local fs = b.GetFontString and b:GetFontString()
	local w = fs and fs.GetStringWidth and fs:GetStringWidth()
	if type(w) == "number" then b:SetWidth(max(100, floor(w + 0.5) + 20)) end
	b:SetShown(show and true or false)
	f.summary:SetPoint("RIGHT", show and b or f.share, "LEFT", -12, 0)
end

local function InBags(id)
	local get = C_Item and C_Item.GetItemCount
	return get and (get(id) or 0) or 0
end

---------------------------------------------------------------------------
-- How many to craft: about one day of sales of the product
---------------------------------------------------------------------------

local SOURCE_TEXT = {
	sales = L["Suggested %d: about one day of your own sales."],
	listed = L["Suggested %d: about one day of sales (10%% of the units listed a day)."],
	scan = L["Suggested %d: about one day of sales (10%% of the units in the last full scan)."],
}

-- The suggested number of crafts and its line for the prompt. Units the market takes a day:
-- your own sales of the product, else 10% of the units listed a day (price history), else 10% of
-- the units in this session's full scan. Divided by the products per craft, 1 to 999.
function P.Suggest(c)
	local short, have, keep = P.Short(c)
	if short and short > 0 then
		short = min(short, P.MAX)
		return short, L["Suggested %d: you have %d of the %d you want in stock."]:format(short, have, keep)
	end
	local pk = ns.PlainKey and ns.PlainKey(c.out)
	local perDay, source
	if pk and ns.FlipVolume then
		local _, d, src = ns.FlipVolume(pk)
		if d and d > 0 then perDay, source = d, src end
	end
	local scan = not perDay and pk and ns.API and ns.API.Here()
	if scan then
		local e = scan.entries and scan.entries[pk]
		local share = ns.Market and ns.Market.VOLUME_SHARE or 0.1
		if e and (e.quantity or 0) > 0 then perDay, source = e.quantity * share, "scan" end
	end
	if not perDay then return 1, L["Suggested 1: no sales data for this product yet, so start small."] end
	local n = min(max(floor(perDay / max(c.qty or 1, 0.01) + 0.5), 1), P.MAX)
	return n, (SOURCE_TEXT[source] or SOURCE_TEXT.listed):format(n)
end

---------------------------------------------------------------------------
-- A stock per recipe (Ben, Dec 29): db.craftKeep[char][recipe ID] = products you always want to have, counted
-- over bags, mail and auction house. The crafting tab shows "2 of 10", the prompt suggests what is missing.
---------------------------------------------------------------------------

function P.Keep(c)
	local db = DB()
	local mine = db and type(db.craftKeep) == "table" and db.craftKeep[ns.CharKey()]
	return c and c.id and mine and mine[c.id] or nil
end

function P.SetKeep(c, n)
	local db = DB()
	if not (db and c and c.id) then return end
	db.craftKeep = type(db.craftKeep) == "table" and db.craftKeep or {}
	local char = ns.CharKey()
	local mine = db.craftKeep[char] or {}
	mine[c.id] = n and n > 0 and n or nil
	db.craftKeep[char] = next(mine) and mine or nil
	if ns.RefreshWindow then ns.RefreshWindow() end
end

-- The products you have.
function P.Have(c)
	local stock = ns.Groups and ns.Groups.Stock
	if not stock then return InBags(c.out) end
	local here, mail, up = stock.Of({ id = c.out, name = c.name, mat = true })
	return here + mail + up
end

-- Crafts missing to the stock, the products you have, the stock; nil without one set.
function P.Short(c)
	local keep = P.Keep(c)
	if not keep then return nil end
	local have = P.Have(c)
	return max(math.ceil((keep - have) / max(c.qty or 1, 0.01) - 1e-9), 0), have, keep
end

-- The recipes with something missing: { { c, crafts, have, keep } ... }, the most gold first. Only recipes with a
-- profit: a stock is never a reason to craft at a loss.
function P.ShortList()
	local list = {}
	local db = DB()
	if not (db and type(db.craftKeep) == "table" and db.craftKeep[ns.CharKey()] and ns.CraftResults) then return list end
	for _, c in ipairs((ns.CraftResults())) do
		local crafts, have, keep = P.Short(c)
		if crafts and crafts > 0 then list[#list + 1] = { c = c, crafts = crafts, have = have, keep = keep } end
	end
	tsort(list, function(a, b) return a.c.profit * a.crafts > b.c.profit * b.crafts end)
	return list
end

-- Behind the recipe's name: "2 / 10", in gold while something is missing.
function P.StockText(c)
	local short, have, keep = P.Short(c)
	if not short then return "" end
	return ("  |cff%s%d / %d|r"):format(short > 0 and "e0b45a" or "8fc48f", have, keep)
end

function P.AskKeep(c, again)
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (UI and UI.Confirm) then return end
	local text = L["How many of it do you always want to have, in your bags, the mail and the auction house? 0: no stock."]
	if again then text = L["Enter a whole number from 0 to 999."] .. "\n" .. text end
	UI:Confirm(ns.ui and ns.ui.T, {
		title = c.name or c.recipe or "VendorFloor", key = "craftKeep", text = text,
		edit = { default = tostring(P.Keep(c) or 10), max = 3 }, accept = L["Save"],
		onAccept = function(_, typed)
			local n = tonumber((tostring(typed or "")):match("^%s*(%d+)%s*$"))
			if n then P.SetKeep(c, n) else P.AskKeep(c, true) end
		end,
	})
end

-- A whole number from 1 to 999, else nil.
function P.ParseCount(text)
	local n = tonumber((tostring(text or "")):match("^%s*(%d+)%s*$"))
	if n and n >= 1 and n <= P.MAX then return n end
	return nil
end

---------------------------------------------------------------------------
-- The reagents to buy, and the product's target
---------------------------------------------------------------------------

-- The reagents for n crafts minus what the bags hold: { { id, need, src } ... } for the auction
-- house, and the ones a merchant sells cheaper apart (merchant).
function P.Needs(c, n)
	local ah, merchant = {}, {}
	for _, r in ipairs(c.parts or {}) do
		local need = r.qty * n - InBags(r.id)
		if need > 0 then
			local e = { id = r.id, need = need, src = r.src }
			if r.src == "vendor" then merchant[#merchant + 1] = e else ah[#ah + 1] = e end
		end
	end
	return ah, merchant
end

-- One step after the other, like Waylaid's "Buy all": the product first (round 12, Ben: compare
-- buying it ready-made with crafting it), then the first reagent's auctions open with its amount,
-- the next after its purchase. Each purchase stays the player's click on the Search tab.
local stepper = { list = nil, i = 0 }
P.stepper = stepper

local function Money(c) return ns.Money and ns.Money(c) or tostring(floor(c or 0)) end

-- What one product costs on the auction house now, on the same basis as the craft's numbers
-- (Craft.lua ns.CraftPrice.AH: the cheapest listing, else the low or usual price); nil when unknown.
function P.ProductPrice(id)
	if id and ns.CraftPrice then return (ns.CraftPrice.AH(id)) end
	local api = rawget(_G, "VendorFloorAPI")
	if not (id and type(api) == "table" and api.GetPrice) then return nil end
	local ok, low, usual = pcall(api.GetPrice, id)
	if not ok then return nil end
	return tonumber(low) or tonumber(usual)
end

-- "Buy ready-made: x, craft: y" for the product step.
function P.CompareText(c, n, products)
	local unit = P.ProductPrice(c.out)
	local craft = (c.cost or 0) * n
	local ready = unit and Money(unit * products) or L["see the listings"]
	return L["Buy ready-made: %s, craft: %s (reagents for %d crafts)."]:format(ready, Money(craft), n)
end

local function CloseAsk()
	local f = stepper.popup
	stepper.popup = nil
	if f and f.Hide then
		stepper.closing = true
		f:Hide()
		stepper.closing = nil
	end
end

---------------------------------------------------------------------------
-- Crafted goods and what their materials cost (Ben, Dec 28: the balance on the statistics page)
-- db.craftStock[product itemID] = { { units, cost, t }, ... }, oldest first, for 30 days: opened by
-- the first reagent bought in a run (or at once when nothing has to be bought), at the calculation's
-- reagent cost, then corrected by what the reagents really cost. Sales from the mail take from it.
---------------------------------------------------------------------------

local STOCK_LIFE = 30 * 86400

local function Stock(id, now)
	local db = DB()
	local lots = db and db.craftStock and db.craftStock[id]
	if not lots then return nil end
	while lots[1] and (now - (lots[1].t or 0) > STOCK_LIFE or (lots[1].units or 0) <= 0) do table.remove(lots, 1) end
	if not lots[1] then
		db.craftStock[id] = nil
		return nil
	end
	return lots
end

local function Arm(job)
	local db = DB()
	if not (db and job) or job.lot or job.units <= 0 then return end
	local now = time()
	db.craftStock = db.craftStock or {}
	local lots = Stock(job.out, now) or {}
	db.craftStock[job.out] = lots
	job.lot = { units = job.units, cost = floor(job.unit * job.units + 0.5), t = now }
	lots[#lots + 1] = job.lot
end

-- Search.lua: a purchase outside a group. Counts when it is the reagent the run is waiting for.
function P.Record(id, qty, cost)
	local e = stepper.list and stepper.list[stepper.i]
	if not (e and e.id == id and not e.done and not e.product and cost and (qty or 0) > 0) then return end
	if ns.RecordCraftBuy then ns.RecordCraftBuy(cost) end
	local job = stepper.job
	if not job then return end
	Arm(job)
	local price = job.price[id]
	if job.lot and price then
		-- the units the run needed, at the price paid instead of the calculated one
		job.lot.cost = max(floor(job.lot.cost + (cost / qty - price) * min(qty, e.left) + 0.5), 0)
	end
end

-- Sales.lua: qty units of itemID sold at unit copper each, posted at postedAt. Returns how many of
-- them were crafted through a run and what they cost, and books them.
function P.Sold(id, qty, unit, postedAt)
	qty = floor(tonumber(qty) or 0)
	if qty <= 0 or not (unit and unit > 0) then return 0, 0 end
	local lots = Stock(id, time())
	local taken, cost, i = 0, 0, 1
	while lots and lots[i] and taken < qty do
		local lot = lots[i]
		-- an auction posted before the run cannot hold what the run made
		if postedAt and postedAt < lot.t then
			i = i + 1
		else
			local n = min(lot.units, qty - taken)
			local part = floor(lot.cost / lot.units * n + 0.5)
			lot.units, lot.cost, taken, cost = lot.units - n, max(lot.cost - part, 0), taken + n, cost + part
			if lot.units <= 0 then table.remove(lots, i) else i = i + 1 end
		end
	end
	if lots and not lots[1] then DB().craftStock[id] = nil end
	if taken > 0 and ns.RecordCraftSale then
		ns.RecordCraftSale(id, floor(unit * taken * (ns.AH_CUT or 0.95) + 0.5), cost)
	end
	return taken, cost
end

local function Done(msg)
	stepper.list = nil
	CloseAsk()
	Status(msg)
end

-- A reagent run under way ends (Buy switched off).
function P.Abort()
	if stepper.list then Done(L["Stopped."]) end
end

-- The product step's question: skip to the reagents, or stop.
local function AskProduct(e)
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (UI and UI.Confirm) then return end
	stepper.popup = UI:Confirm(ns.ui and ns.ui.T, {
		title = Name(e.id), key = "craftProduct",
		text = L["Product: %s ×%d."]:format(Name(e.id), e.left) .. "\n" .. stepper.compare .. "\n"
			.. L["Buy it on the Search tab, or skip it and buy the reagents."],
		accept = L["Skip: buy reagents"], cancel = L["Stop"],
		onAccept = function() stepper.popup = nil P.Skip() end,
		onCancel = function()
			if stepper.closing then return end
			stepper.popup = nil
			if stepper.list then Done(L["Stopped."]) end
		end,
	})
end

function P.Step()
	local list = stepper.list
	if not list then return end
	stepper.i = stepper.i + 1
	local e = list[stepper.i]
	if not e then
		Done(L["Reagents bought for %s. The Sell tab proposes its target price once crafted."]:format(stepper.name or "?"))
		return
	end
	if ns.ShopOpenItem then ns.ShopOpenItem(e.id, e.left) end
	if e.product then
		if ns.Print then ns.Print(L["Product: %s ×%d."]:format(Name(e.id), e.left) .. " " .. stepper.compare) end
		AskProduct(e)
		return
	end
	local reagents = #list - (list[1] and list[1].product and 1 or 0)
	local at = stepper.i - (list[1] and list[1].product and 1 or 0)
	local msg = L["Reagents %d of %d: %s ×%d. Click Buy on the Search tab; the next one opens after the purchase."]
		:format(at, reagents, Name(e.id), e.left)
	if ns.Print then ns.Print(msg) end
end

-- The product step skipped: the reagents for the products still missing (some may have been bought
-- ready-made meanwhile).
function P.Skip()
	local e = stepper.list and stepper.list[stepper.i]
	if not (e and e.product) then return end
	CloseAsk()
	local c = stepper.c
	local crafts = c and max(math.ceil(e.left / max(c.qty or 1, 0.01) - 1e-9), 0) or 0
	if crafts < stepper.n and c then
		local ah = P.Needs(c, crafts)
		for i = #stepper.list, stepper.i + 1, -1 do stepper.list[i] = nil end
		for _, r in ipairs(ah) do stepper.list[#stepper.list + 1] = { id = r.id, left = r.need } end
		local job = stepper.job
		if job then
			job.units = floor(crafts * (c.qty or 1) + 0.5)
			if not ah[1] then Arm(job) end
		end
	end
	P.Step()
end

-- Search.lua tells every purchase of the Buy side.
function ns.CraftBought(id, qty)
	local e = stepper.list and stepper.list[stepper.i]
	-- e.done: the next step is already on its way; a second purchase must not skip one
	if not (e and e.id == id) or e.done then return end
	e.left = e.left - (tonumber(qty) or 1)
	if e.left > 0 then return end
	e.done = true
	if e.product then
		-- every product bought ready-made: no reagents needed
		return Done(L["Bought %s ready-made: no reagents needed."]:format(Name(e.id)))
	end
	if C_Timer and C_Timer.After then C_Timer.After(0.8, P.Step) else P.Step() end
end

-- n crafts of c: remember the product's sale price, then the product and the reagents still missing.
function P.Start(c, n)
	-- the target: what the profit was counted with (Craft.lua ProductValue, after the cut) per
	-- product, before the cut; only for products sold on the auction house
	local products = max(floor(n * (c.qty or 1) + 0.5), 1)
	if ns.Targets and c.route == "ah" and (c.qty or 0) > 0 then
		ns.Targets.Set(c.out, "craft", products, c.cost / c.qty, c.gross or (c.revenue / c.qty / (ns.AH_CUT or 0.95)))
	end
	local job
	stepper.job = nil
	if c.out and c.route == "ah" and (c.qty or 0) > 0 and c.cost then
		job = { out = c.out, units = products, unit = c.cost / c.qty, price = {} }
		for _, r in ipairs(c.parts or {}) do job.price[r.id] = r.unit end
	end
	local ah, merchant = P.Needs(c, n)
	local parts = {}
	for _, e in ipairs(merchant) do parts[#parts + 1] = ("%d× %s"):format(e.need, Name(e.id)) end
	if parts[1] and ns.Print then ns.Print(L["Cheaper at a merchant: %s."]:format(tconcat(parts, ", "))) end
	if not ah[1] then
		Arm(job)
		stepper.list = nil
		Status(L["Everything for %d× %s is in your bags or sold by a merchant."]:format(n, c.name or "?"))
		return ah
	end
	if not ns.ahOpen then
		stepper.list = nil
		wipe(parts)
		for _, e in ipairs(ah) do parts[#parts + 1] = ("%d× %s"):format(e.need, Name(e.id)) end
		Status(L["Open the auction house to buy: %s."]:format(tconcat(parts, ", ")))
		return ah
	end
	CloseAsk()
	stepper.list, stepper.i, stepper.name, stepper.c, stepper.n = {}, 0, c.name, c, n
	stepper.compare = P.CompareText(c, n, products)
	stepper.job = job
	if c.out then stepper.list[1] = { id = c.out, left = products, product = true } end
	for _, e in ipairs(ah) do stepper.list[#stepper.list + 1] = { id = e.id, left = e.need } end
	P.Step()
	return ah
end

-- Left click on a craft row: the prompt with the suggestion; OK searches the reagents.
function P.Ask(c, again)
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (UI and UI.Confirm) then return end
	local n, line = P.Suggest(c)
	local text = line .. "\n" .. L["How many crafts? (1 to 999)"]
	if again then text = L["Enter a whole number from 1 to 999."] .. "\n" .. text end
	UI:Confirm(ns.ui and ns.ui.T, {
		title = c.name or c.recipe or "VendorFloor", key = "craftCount",
		text = text,
		edit = { default = tostring(n), max = 3 },
		accept = L["Search reagents"],
		onAccept = function(_, typed)
			local count = P.ParseCount(typed)
			if count then P.Start(c, count) else P.Ask(c, true) end
		end,
	})
end

-- The crafting tab's rows (Window.lua): left click asks, right click opens the menu.
function ns.CraftClick(frame, button)
	local c = frame and frame.craft
	if not c then return end
	if button == "RightButton" then return P.Menu(frame, c) end
	P.Ask(c)
end
