-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Clicks on the crafting tab (Ben, Dec 24): a right-click opens a small menu (round 11: Ignore this
-- recipe, Show ignored recipes (n) with each one and Show all; the footer's "Ignored (n)" button and
-- Professions > Ignored recipes bring them back too); a left-click asks how many to craft, with a suggestion from the whole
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
	Status(L["Ignored on the crafting tab: %s. The Ignored button below the list brings it back."]:format(c.link or c.name or "?"))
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
end

-- The ignored recipes of this character, by name: { { id, label } ... }.
function P.IgnoredList()
	local h = Hidden() or {}
	local out = {}
	for id, v in pairs(h) do out[#out + 1] = { id = id, label = type(v) == "string" and v or ("#" .. id) } end
	tsort(out, function(a, b) return a.label < b.label end)
	return out
end

-- The ignored recipes as menu entries under root (MenuUtil's description): one per recipe, each
-- shows it again, then Show all.
local function IgnoredEntries(sub)
	for _, e in ipairs(P.IgnoredList()) do
		local id = e.id
		sub:CreateButton(L["Show %s"]:format(e.label), function() ns.CraftShow(id) end)
	end
	sub:CreateDivider()
	sub:CreateButton(L["Show all"], function() ns.CraftShow(nil) end)
end
P.IgnoredEntries = IgnoredEntries

-- The "Ignored recipes (n)" entry of the Professions menu (Craft.lua ns.CraftProfMenu).
function ns.CraftHiddenMenu(root)
	local n = P.HiddenCount()
	if n == 0 then return end
	root:CreateDivider()
	IgnoredEntries(root:CreateButton(L["Ignored recipes (%d)"]:format(n)))
end

-- The right-click menu of a craft row (round 11, Ben: he could not find where to bring recipes back).
function P.FillMenu(root, c)
	root:CreateTitle(c.name or c.recipe or "?")
	root:CreateButton(L["Ignore this recipe"], function() ns.CraftHide(c) end)
	local n = P.HiddenCount()
	if n > 0 then
		IgnoredEntries(root:CreateButton(L["Show ignored recipes (%d)"]:format(n)))
	end
end

function P.Menu(anchor, c)
	if MenuUtil and MenuUtil.CreateContextMenu then
		MenuUtil.CreateContextMenu(anchor, function(_, root) P.FillMenu(root, c) end)
	else
		ns.CraftHide(c) -- no menus in this client: right-click ignores, as before
	end
end

-- The footer's "Ignored (n)" button, only on the crafting tab and with n > 0 (UI.lua RefreshCraft and
-- ns.Refresh). A click lists the ignored recipes, each one shows it again.
function P.UpdateIgnored(show)
	local f = ns.ui
	if not (f and f.summary and f.action) then return end
	local n = show and P.HiddenCount() or 0
	local b = f.ignored
	if not b and n == 0 then return end
	if not b then
		b = ns.FlatButton(f.action:GetParent(), 100, 20)
		-- on the summary's row, right-aligned with the Professions button
		b:SetPoint("RIGHT", f.action, "RIGHT", 0, 0)
		b:SetPoint("BOTTOM", f.summary, "BOTTOM", 0, -3)
		b:SetScript("OnClick", function(self)
			if MenuUtil and MenuUtil.CreateContextMenu then
				MenuUtil.CreateContextMenu(self, function(_, root)
					root:CreateTitle(L["Ignored recipes"])
					IgnoredEntries(root)
				end)
			else
				ns.CraftShow(nil)
			end
		end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(L["Ignored recipes"])
			GameTooltip:AddLine(L["Recipes you ignored with a right-click. Click to show one again, or all."], 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
		f.ignored = b
	end
	b:SetText(L["Ignored (%d)"]:format(n))
	local fs = b.GetFontString and b:GetFontString()
	local w = fs and fs.GetStringWidth and fs:GetStringWidth()
	if type(w) == "number" then b:SetWidth(max(80, floor(w + 0.5) + 20)) end
	b:SetShown(n > 0)
	-- the summary line ends left of the button, never under it
	f.summary:SetPoint("RIGHT", n > 0 and b or f.share, "LEFT", -12, 0)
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
	local pk = ns.PlainKey and ns.PlainKey(c.out)
	local perDay, source
	if pk and ns.FlipVolume then
		local _, d, src = ns.FlipVolume(pk)
		if d and d > 0 then perDay, source = d, src end
	end
	if not perDay and pk and ns.API and ns.API.current then
		local e = ns.API.current.entries and ns.API.current.entries[pk]
		local share = ns.Market and ns.Market.VOLUME_SHARE or 0.1
		if e and (e.quantity or 0) > 0 then perDay, source = e.quantity * share, "scan" end
	end
	if not perDay then return 1, L["Suggested 1: no sales data for this product yet, so start small."] end
	local n = min(max(floor(perDay / max(c.qty or 1, 0.01) + 0.5), 1), P.MAX)
	return n, (SOURCE_TEXT[source] or SOURCE_TEXT.listed):format(n)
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

local function InBags(id)
	local get = C_Item and C_Item.GetItemCount
	return get and (get(id) or 0) or 0
end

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

-- One step after the other, like Waylaid's "Buy all": the first reagent's auctions open with its
-- amount, the next after its purchase.
local stepper = { list = nil, i = 0 }
P.stepper = stepper

function P.Step()
	local list = stepper.list
	if not list then return end
	stepper.i = stepper.i + 1
	local e = list[stepper.i]
	if not e then
		stepper.list = nil
		Status(L["Reagents bought for %s. The Sell tab proposes its target price once crafted."]:format(stepper.name or "?"))
		return
	end
	if ns.ShopOpenItem then ns.ShopOpenItem(e.id, e.left) end
	local msg = L["Reagents %d of %d: %s ×%d. Click Buy on the Search tab; the next one opens after the purchase."]
		:format(stepper.i, #list, Name(e.id), e.left)
	if ns.Print then ns.Print(msg) end
end

-- Search.lua tells every purchase of the Buy side.
function ns.CraftBought(id, qty)
	local e = stepper.list and stepper.list[stepper.i]
	if not (e and e.id == id) then return end
	e.left = e.left - (tonumber(qty) or 1)
	if e.left > 0 then return end
	if C_Timer and C_Timer.After then C_Timer.After(0.8, P.Step) else P.Step() end
end

-- n crafts of c: remember the product's sale price, then the reagents still missing.
function P.Start(c, n)
	-- the target: what the profit was counted with (Craft.lua ProductValue, after the cut) per
	-- product, before the cut; only for products sold on the auction house
	if ns.Targets and c.route == "ah" and (c.qty or 0) > 0 then
		local products = max(floor(n * c.qty + 0.5), 1)
		ns.Targets.Set(c.out, "craft", products, c.cost / c.qty, c.revenue / c.qty / (ns.AH_CUT or 0.95))
	end
	local ah, merchant = P.Needs(c, n)
	local parts = {}
	for _, e in ipairs(merchant) do parts[#parts + 1] = ("%d× %s"):format(e.need, Name(e.id)) end
	if parts[1] and ns.Print then ns.Print(L["Cheaper at a merchant: %s."]:format(tconcat(parts, ", "))) end
	if not ah[1] then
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
	stepper.list, stepper.i, stepper.name = {}, 0, c.name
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
