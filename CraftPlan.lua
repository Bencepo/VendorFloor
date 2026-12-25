-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Clicks on the crafting tab (Ben, Dec 24): a right-click hides a recipe (Professions > Hidden
-- recipes shows it again); a left-click asks how many to craft, with a suggestion from the whole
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
	Status(L["Hidden on the crafting tab: %s. Professions > Hidden recipes shows it again."]:format(c.link or c.name or "?"))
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

-- The "Hidden recipes (n)" entry of the Professions menu (Craft.lua ns.CraftProfMenu).
function ns.CraftHiddenMenu(root)
	local h = Hidden()
	local n = P.HiddenCount()
	if not h or n == 0 then return end
	root:CreateDivider()
	local sub = root:CreateButton(L["Hidden recipes (%d)"]:format(n))
	local ids = {}
	for id in pairs(h) do ids[#ids + 1] = id end
	tsort(ids, function(a, b) return tostring(h[a]) < tostring(h[b]) end)
	for _, id in ipairs(ids) do
		local label = type(h[id]) == "string" and h[id] or ("#" .. id)
		sub:CreateButton(L["Show %s"]:format(label), function() ns.CraftShow(id) end)
	end
	sub:CreateDivider()
	sub:CreateButton(L["Show all"], function() ns.CraftShow(nil) end)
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

-- The crafting tab's rows (Window.lua): left click asks, right click hides.
function ns.CraftClick(frame, button)
	local c = frame and frame.craft
	if not c then return end
	if button == "RightButton" then return ns.CraftHide(c) end
	P.Ask(c)
end
