-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Crafting: which of your learned recipes make a profit right now?
-- Recipes are read when a profession window is open (the game only offers them then) and
-- kept per character. Prices come from VendorFloor's full scans (usual price) and from
-- merchants (what a merchant sells a reagent for, read when a merchant window is open).
-- Profit = what the product brings (auction house after the 5% cut, or a merchant,
-- whichever is more) minus the reagents (auction house or merchant, whichever is cheaper).

local _, ns = ...
local ipairs, next, pairs, pcall, select, setmetatable, type =
	ipairs, next, pairs, pcall, select, setmetatable, type
local floor, max, min = math.floor, math.max, math.min
local format = string.format
local tsort = table.sort

local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local GetItemInfo = ns.GetItemInfo
local TITLE = "VendorFloor"
local CHAT_PREFIX = "|cff33ff99VendorFloor:|r "
local AH_CUT = 0.95

local CharKey = ns.CharKey -- the same key as the price check of the crafting tab (FullScan.lua)

---------------------------------------------------------------------------
-- Recipes (profession window open)
---------------------------------------------------------------------------

local function ScanRecipes()
	local db = ns.db
	local T = C_TradeSkillUI
	if not (db and T and T.GetAllRecipeIDs and T.GetRecipeInfo and T.GetRecipeSchematic) then return end
	-- another player's profession (a link in chat) or the guild's: not this character's recipes
	if (T.IsTradeSkillLinked and T.IsTradeSkillLinked()) or (T.IsTradeSkillGuild and T.IsTradeSkillGuild()) then return end
	local ids = T.GetAllRecipeIDs()
	if type(ids) ~= "table" or #ids == 0 then return end
	local prof = "?"
	if T.GetBaseProfessionInfo then
		local info = T.GetBaseProfessionInfo()
		if type(info) == "table" then
			prof = (info.professionName ~= "" and info.professionName) or (info.parentProfessionName ~= "" and info.parentProfessionName) or prof
		end
	end
	if not prof or prof == "" or prof == "?" then return end
	local basicType = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
	local list = {}
	for _, id in ipairs(ids) do
		local info = T.GetRecipeInfo(id)
		if type(info) == "table" and info.learned then
			local ok, sch = pcall(T.GetRecipeSchematic, id, false)
			if ok and type(sch) == "table" and sch.outputItemID then
				local slots = sch.reagentSlotSchematics
				if slots and slots[1] then
					local reagents = {}
					for _, slot in ipairs(slots) do
						local r = slot.reagents and slot.reagents[1]
						local basic = slot.reagentType == nil or (basicType ~= nil and slot.reagentType == basicType)
						if r and r.itemID and basic and (slot.required ~= false) then
							reagents[#reagents + 1] = { r.itemID, slot.quantityRequired or 1 }
						end
					end
					if reagents[1] then
						local qty = ((sch.quantityMin or 1) + (sch.quantityMax or sch.quantityMin or 1)) / 2
						list[#list + 1] = { id = id, name = info.name, out = sch.outputItemID, qty = qty, r = reagents }
					end
				end
			end
		end
	end
	if not list[1] then return end
	db.recipes = db.recipes or {}
	local char = CharKey()
	db.recipes[char] = db.recipes[char] or {}
	local mine = db.recipes[char]
	mine[prof] = { at = time(), list = list }
	-- a recipe belongs to one profession: drop it from the others (older versions stored
	-- recipes under "?" or under the wrong profession when the window was still loading)
	local ownIDs = {}
	for _, rec in ipairs(list) do ownIDs[rec.id] = true end
	for other, p in pairs(mine) do
		if other ~= prof then
			local kept = {}
			for _, rec in ipairs(p.list or {}) do
				if not ownIDs[rec.id] then kept[#kept + 1] = rec end
			end
			if kept[1] and other ~= "?" and other ~= "" then p.list = kept else mine[other] = nil end
		end
	end
	ns.craftDirty = true
	if ns.RefreshWindow then ns.RefreshWindow() end
	return true
end

ns.ScanRecipes = ScanRecipes

---------------------------------------------------------------------------
-- Merchant prices of reagents (merchant window open)
---------------------------------------------------------------------------

-- One merchant slot: price, stack size, how many are left (-1: unlimited), costs more than gold.
-- Round 18: WoW Forever has C_MerchantFrame.GetItemInfo and no GetMerchantItemInfo, so no merchant
-- price was ever kept (db.vendorBuy stayed empty) and every reagent was estimated.
local function MerchantSlot(i)
	local CM = C_MerchantFrame
	if CM and CM.GetItemInfo then
		local ok, info = pcall(CM.GetItemInfo, i)
		if ok and type(info) == "table" then
			return info.price, info.stackCount, info.numAvailable, info.hasExtendedCost
		end
		return nil
	end
	---@diagnostic disable-next-line: deprecated
	local legacy = _G["GetMerchantItemInfo"]
	if type(legacy) == "function" then
		local _, _, price, quantity, numAvailable, _, _, extendedCost = legacy(i)
		return price, quantity, numAvailable, extendedCost
	end
	return nil
end

local function ScanMerchant()
	local db = ns.db
	if not (db and GetMerchantNumItems and GetMerchantItemID) then return end
	local vendorBuy = db.vendorBuy
	if not vendorBuy then
		vendorBuy = {}
		db.vendorBuy = vendorBuy
	end
	local changed = false
	for i = 1, GetMerchantNumItems() do
		local price, quantity, numAvailable, extendedCost = MerchantSlot(i)
		-- only unlimited items for gold
		if type(price) == "number" and price > 0 and not extendedCost and (numAvailable or -1) < 0 then
			local itemID = GetMerchantItemID(i)
			if itemID then
				local unit = price / max(quantity or 1, 1)
				if vendorBuy[itemID] ~= unit then
					vendorBuy[itemID] = unit
					changed = true
				end
			end
		end
	end
	if changed then ns.craftDirty = true end
end

---------------------------------------------------------------------------
-- Profit
---------------------------------------------------------------------------

-- Reagents every trade goods or profession merchant sells for gold, without limit. Until a
-- merchant window has shown the exact price, it is taken as four times the sell price
-- (what merchants charge for these goods), so crafts count them from the start.
local MERCHANT_REAGENTS = {
	[2320] = true, [2321] = true, [4291] = true, [8343] = true, [14341] = true, -- threads
	[2324] = true, [2604] = true, [2605] = true, [2325] = true, [4340] = true, [4341] = true,
	[4342] = true, [6260] = true, [6261] = true, [10290] = true, -- bleach, dyes
	[3371] = true, [3372] = true, [8925] = true, [18256] = true, -- vials
	[2880] = true, [3466] = true, -- flux
	[4289] = true, [2678] = true, [2692] = true, [3713] = true, [159] = true, [1179] = true, -- salt, spices, drinks
	[4470] = true, [11291] = true, [6217] = true, [4399] = true, [4400] = true, -- wood, copper rod, stocks
	[2928] = true, [2930] = true, [5173] = true, [8923] = true, [8924] = true, -- poison reagents
}

-- Merchant price of one unit and how it is known: "read" at a merchant, "auctionator" (what
-- Auctionator saw at a merchant), "estimate" (four times the sell price, known merchant reagents).
function ns.VendorBuyPrice(itemID)
	local db = ns.db
	local known = db and db.vendorBuy and db.vendorBuy[itemID]
	if known then return known, "read" end
	local atr = ns.AuctionatorVendorPrice and ns.AuctionatorVendorPrice(itemID)
	if atr then return atr, "auctionator" end
	if not MERCHANT_REAGENTS[itemID] then return nil end
	local sell = select(11, GetItemInfo(itemID))
	if sell and sell > 0 then return sell * 4, "estimate" end
	return nil
end

---------------------------------------------------------------------------
-- What a craft costs and brings (round 16, Ben: the numbers did not add up). One function for the
-- profession window (CraftInfo.lua), the crafting tab and its plan (CraftPlan.lua), so they agree.
--
-- One price basis, the price you would pay now on the auction house:
--   1. the cheapest listing seen in the last 3 days (ns.Lowest: full scan, checks, Buy searches);
--   2. older data without it: the latest low price (cheapest tenth of the units, 3 days);
--   3. the usual price; 4. shared prices; 5. Auctionator's latest price.
-- A reagent costs that or the merchant price, whichever is cheaper (never the bags). The product
-- sells for that, after the 5% cut, or to a merchant when that pays more.
-- To Craft = sum of quantity x unit price; Profit = sale price x results per craft x 0.95 - To Craft.
---------------------------------------------------------------------------

local CP = { CUT = AH_CUT }
ns.CraftPrice = CP

-- The price keys of a product or reagent: the plain key (round 17: one key per plain item, see
-- Finds.lua DealKey), for weapons and armour also the key with the item's own level.
function CP.Keys(itemID)
	local out, seen = {}, {}
	local function add(k)
		if k ~= nil and not seen[k] then seen[k] = true out[#out + 1] = k end
	end
	add(ns.PlainKey and ns.PlainKey(itemID))
	if ns.KeepsLevel and ns.KeepsLevel(itemID) then
		add(itemID .. ":0:0:0")
		local lvl = select(4, GetItemInfo(itemID))
		if type(lvl) == "number" and lvl > 0 then add(itemID .. ":" .. lvl .. ":0:0") end
	end
	return out
end

-- The key the robust value is read from: the first of CP.Keys with a price history.
function CP.PriceKey(itemID)
	local keys = CP.Keys(itemID)
	local db = ns.db
	for _, k in ipairs(keys) do
		if db and ((db.lowDays and db.lowDays[k]) or (db.prices and db.prices[k])) then return k end
	end
	return keys[1]
end

-- The auction house price of one unit: price, source ("listing", "low", "usual", "shared",
-- "auctionator") and when it was seen (nil when unknown).
function CP.AH(itemID)
	if type(itemID) ~= "number" then return nil end
	if ns.Lowest then
		local v, at = ns.Lowest(itemID)
		if v then return v, "listing", at end
	end
	local keys = CP.Keys(itemID)
	local db = ns.db
	local best, bestAt
	for _, k in ipairs(keys) do
		local low = ns.LowValue and ns.LowValue(k)
		if low then
			local l = db and db.lows and db.lows[k]
			local t = type(l) == "table" and l[2] or 0
			if not best or t > bestAt then best, bestAt = low, t end
		end
	end
	if best then return best, "low", bestAt > 0 and bestAt or nil end
	for _, k in ipairs(keys) do
		local usual = ns.MarketValue and ns.MarketValue(k)
		if usual then return usual, "usual" end
	end
	if ns.CommunityPrice then
		local med, low = ns.CommunityPrice(itemID)
		if low or med then return low or med, "shared" end
	end
	for _, k in ipairs(keys) do
		local a = ns.AuctionatorValue and ns.AuctionatorValue(k)
		if type(a) == "number" and a > 0 then return a, "auctionator" end
	end
	return nil
end

-- What a merchant pays for one unit; 0 when the merchant refused it (#56).
local function MerchantPays(itemID)
	local sell = select(11, GetItemInfo(itemID)) or 0
	if sell > 0 and ns.NoVendor and ns.NoVendor(itemID, true) then return 0 end
	return sell
end

-- One unit of a reagent: unit price, source ("vendor" or the auction house source), when the
-- auction house price was seen and the listing passed over (ns.Robust R.Buyable: a lone single
-- unit far below the robust value). The merchant wins a tie.
function CP.Reagent(itemID)
	local ah, src, at = CP.AH(itemID)
	local skipped
	if ah and src == "listing" and ns.Robust then
		local _, _, list = ns.Lowest(itemID)
		local robust = ns.Robust.Value(CP.PriceKey(itemID))
		local v
		v, skipped = ns.Robust.Buyable(ah, list, robust)
		if not v then
			ah, src, at = robust, "robust", nil
		elseif v ~= ah then
			ah = v
		end
	end
	local vendor, how = ns.VendorBuyPrice(itemID)
	if vendor and (not ah or vendor <= ah) then return vendor, "vendor", nil, nil, how end
	if ah then return ah, src, at, skipped end
	return nil
end

-- One unit of the product (round 17: the Sell side's rules, ns.RobustPrice): the auction house
-- price you would pay now, a troll listing below half the robust value ignored (the next listing at
-- or above that line, else the robust value); no more than the vendor level (10 % above the
-- merchant price, at least the break-even on it after the cut and the deposit of the Sell tab's duration): the merchant.
-- Returns the sale price before the cut (gross), what it brings (net: after the cut, or the
-- merchant's price), the route ("ah" or "vendor"), the source, when, and the details
-- { ignored = outlier left out, ahValue = the auction house price when a merchant pays as much,
-- limit = the vendor level, robust = the robust value }.
function CP.Product(itemID)
	local ah, src, at = CP.AH(itemID)
	local info = {}
	if ah and ns.RobustPrice then
		local list = src == "listing" and select(3, ns.Lowest(itemID)) or nil
		local v, vsrc, ignored, robust, days, from, vat, high = ns.RobustPrice(itemID, { pk = CP.PriceKey(itemID), low = ah, list = list, at = at, src = src })
		info.ignored, info.robust, info.tooHigh = ignored, robust, high
		if v then
			ah, at = v, vat
			src = (vsrc == "lows" and "robust") or vsrc
			-- gear whose only auctions ask a fantasy price brings what similar items do
			local fantasy, worth
			if ns.SellMarket then fantasy, worth = ns.SellMarket.Fantasy({ id = itemID }, ah, nil, robust, days, from) end
			if fantasy then info.tooHigh, ah, at, src = ah, worth, nil, "usual" end
		end
	end
	-- yours ran out unsold at that price (Sales.lua)
	if ah and ns.ResalePrice then
		local unsold
		ah, unsold = ns.ResalePrice(ah, itemID)
		info.unsold = unsold and unsold.failed or nil
	end
	local vendor = MerchantPays(itemID)
	if vendor > 0 then
		local deposit = ns.UnitDeposit and ns.UnitDeposit(itemID) or 0
		local breakEven = math.ceil((vendor + deposit) / AH_CUT)
		info.limit = ns.Robust and ns.Robust.VendorLimit(vendor, breakEven) or breakEven
		if not ah or ah <= info.limit then
			info.ahValue = ah
			return vendor, vendor, "vendor", "vendor", nil, info
		end
	end
	if ah then return ah, ah * AH_CUT, "ah", src, at, info end
	return nil
end

-- The numbers of one craft. reagents: { { itemID, quantity } ... }; out: the product's item ID;
-- qty: results per craft (the average for a range). cache (optional): { [itemID] = { ... } } for
-- many recipes in a row. Returns { parts = { { id, qty, unit, src, at, sub } }, cost, priced,
-- out, qty, gross, net, route, src, at, sale (gross x qty), cut (5% of it), revenue, profit }.
function CP.Recipe(reagents, out, qty, cache)
	local r = { parts = {}, cost = 0, priced = true, out = out, qty = qty or 1 }
	for _, rg in ipairs(reagents or {}) do
		local id, n = rg[1], rg[2] or 1
		local c = cache and cache[id]
		if not c then
			c = { CP.Reagent(id) }
			if cache then cache[id] = c end
		end
		local unit = c[1]
		local part = { id = id, qty = n, unit = unit, src = c[2], at = c[3], skipped = c[4], how = c[5], sub = unit and unit * n or nil }
		r.parts[#r.parts + 1] = part
		if part.sub then r.cost = r.cost + part.sub else r.priced = false end
	end
	if not r.parts[1] then r.priced = false end
	if out then
		local key = "out:" .. out
		local p = cache and cache[key]
		if not p then
			p = { CP.Product(out) }
			if cache then cache[key] = p end
		end
		r.gross, r.net, r.route, r.src, r.at = p[1], p[2], p[3], p[4], p[5]
		local info = p[6] or {}
		r.unsold = info.unsold
		r.tooHigh = info.tooHigh
		r.ignored, r.ahValue, r.vendorLimit, r.robust = info.ignored, info.ahValue, info.limit, info.robust
	end
	if r.gross then
		r.sale = r.gross * r.qty
		-- the sale after the cut in whole copper, rounded down (round 18: as Auctionator counts, never
		-- more than the mail brings; 246c sells for 233c, not 233.7c)
		r.revenue = r.route == "ah" and floor(r.sale * AH_CUT + 1e-6) or r.net * r.qty
		r.cut = r.route == "ah" and r.sale - r.revenue or 0
	end
	if r.revenue and r.priced then r.profit = r.revenue - r.cost end
	return r
end

local HOW_TEXT = { auctionator = L["merchant price seen by Auctionator"], estimate = L["merchant price estimated (4 × sell price)"] }

local SRC_TEXT = {
	listing = L["cheapest listing"], low = L["low price of a scan"], usual = L["usual price"], shared = L["shared prices"],
	robust = L["median of the daily lows"],
	auctionator = L["Auctionator"], vendor = L["merchant"],
}

-- "cheapest listing, 2 h ago" and the like.
function CP.SourceText(src, at)
	local text = SRC_TEXT[src] or L["no price"]
	if not at then return text end
	local sec = max(time() - at, 0)
	local ago
	if sec < 90 then
		ago = L["just now"]
	elseif sec < 5400 then
		ago = L["%d min ago"]:format(floor(sec / 60 + 0.5))
	elseif sec < 129600 then
		ago = L["%d h ago"]:format(floor(sec / 3600 + 0.5))
	else
		ago = L["%d days ago"]:format(floor(sec / 86400 + 0.5))
	end
	return L["%s, %s"]:format(text, ago)
end

-- The breakdown of CP.Recipe's result in a tooltip: each reagent (quantity x price = subtotal, its
-- source), To Craft, the product, the auction house cut, the sale after it and the profit.
function CP.AddBreakdown(tip, r)
	if not (tip and r) then return end
	local Money = ns.Money or tostring
	local function M(c) return c and Money(floor(c + 0.5)) or "–" end
	local function Name(id) return GetItemInfo(id) or (ns.CraftInfo and ns.CraftInfo.ReagentName and ns.CraftInfo.ReagentName(id)) or ("item:" .. id) end
	local function Qty(n) return (n == floor(n)) and tostring(n) or format("%.1f", n) end
	for _, p in ipairs(r.parts or {}) do
		tip:AddDoubleLine(Name(p.id), p.unit and ("%s × %s = %s"):format(Qty(p.qty), M(p.unit), M(p.sub)) or L["(no price data)"],
			1, 1, 1, 1, 1, 1)
		if p.unit then tip:AddLine("   " .. (p.src == "vendor" and HOW_TEXT[p.how] or CP.SourceText(p.src, p.at)), 0.6, 0.6, 0.6) end
		if p.skipped then tip:AddLine("   " .. L["Passed over: a single unit at %s"]:format(M(p.skipped)), 0.6, 0.6, 0.6) end
	end
	tip:AddDoubleLine(L["To Craft:"], r.priced and M(r.cost) or L["(no price data)"], 1, 0.82, 0, 1, 1, 1)
	if r.out then
		tip:AddLine(" ")
		tip:AddDoubleLine(Name(r.out), r.gross and ("%s × %s = %s"):format(Qty(r.qty), M(r.gross), M(r.sale)) or L["(no price data)"],
			1, 1, 1, 1, 1, 1)
		if r.gross then tip:AddLine("   " .. CP.SourceText(r.src, r.at), 0.6, 0.6, 0.6) end
		if r.ignored then
			tip:AddLine("   " .. L["Ignored: a listing at %s, below half the market value %s"]:format(M(r.ignored), M(r.robust)), 0.6, 0.6, 0.6)
		end
		if r.tooHigh then
			tip:AddLine("   " .. L["Ignored as unrealistic: %s, far above what it is worth."]:format(M(r.tooHigh)), 0.6, 0.6, 0.6)
		end
		if r.unsold then tip:AddLine("   " .. L["Lowered: yours ran out unsold at %s."]:format(M(r.unsold)), 0.6, 0.6, 0.6) end
		if r.route == "vendor" and r.ahValue then
			tip:AddLine("   " .. L["Auction house %s: no more than a merchant pays after the cut and deposit"]:format(M(r.ahValue)), 0.6, 0.6, 0.6)
		end
		if r.route == "ah" then
			tip:AddDoubleLine(L["Auction house cut (5%)"], "-" .. M(r.cut), 0.8, 0.8, 0.8, 1, 1, 1)
			tip:AddDoubleLine(L["Sale after the cut"], M(r.revenue), 0.8, 0.8, 0.8, 1, 1, 1)
		elseif r.route == "vendor" then
			tip:AddDoubleLine(L["A merchant pays"], M(r.revenue), 0.8, 0.8, 0.8, 1, 1, 1)
		end
	end
	local profit = r.profit and floor(r.profit + 0.5)
	tip:AddDoubleLine(L["Profit:"], profit and (ns.Gain and ns.Gain(profit) or Money(profit)) or L["(no price data)"], 1, 0.82, 0, 1, 1, 1)
end

-- Kept for the other files: one reagent unit (price, source), one product unit after the cut (or
-- the merchant's price) and its route.
local function ReagentCost(_, itemID)
	local unit, src = CP.Reagent(itemID)
	if not unit then return nil end
	return unit, src == "vendor" and "vendor" or "ah"
end

local function ProductValue(itemID)
	local _, net, route = CP.Product(itemID)
	return net, route
end

-- Craft results, best first; results.char marks the character they belong to.
local results, missing = {}, 0

-- Items the client had not loaded when the results were built (name, link and merchant price are
-- unknown then): their data is asked for, and the results are built again when it arrives.
local waiting = {}
local events = CreateFrame("Frame")
local ITEM_EVENTS = { "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT" }

local function Await(id)
	if not id or waiting[id] or GetItemInfo(id) then return end
	if not (C_Item and C_Item.RequestLoadItemDataByID) then return end
	if not next(waiting) then
		for _, event in ipairs(ITEM_EVENTS) do pcall(events.RegisterEvent, events, event) end
	end
	waiting[id] = true
	C_Item.RequestLoadItemDataByID(id)
end

local function Arrived(id, success)
	if not waiting[id] then return end
	waiting[id] = nil
	if not next(waiting) then
		for _, event in ipairs(ITEM_EVENTS) do pcall(events.UnregisterEvent, events, event) end
	end
	if success == false then return end
	ns.craftDirty = true
	ns.refreshSoon = true -- one redraw per tick, however many items arrive
end

---@param a table
---@param b table
local function byProfit(a, b) return a.profit > b.profit end

-- All recipes of this character with a positive profit, best first. Each result carries the
-- numbers of CraftPrice.Recipe (parts, cost, gross, cut, revenue, profit), so the tab, its tooltip
-- and the plan show what the profession window shows.
function ns.CraftResults()
	local char = CharKey()
	if not ns.craftDirty and results.char == char then return results, missing end
	ns.craftDirty = false
	results, missing = { char = char }, 0
	local db = ns.db
	local mine = db and db.recipes and db.recipes[char]
	if not mine then return results, missing end
	local Min = ns.GetMin or function(_, _) return 0 end
	local minUnit, minPct, minNet = Min("craft", "unit"), Min("craft", "pct"), Min("craft", "net")
	local off = db.craftOff and db.craftOff[char]
	local hidden = db.craftHidden and db.craftHidden[char] -- right-click on a row (CraftPlan.lua)
	local cache = {}
	-- "?": recipes an older version kept without a profession name; they are also stored
	-- under their own profession and only doubled the list
	mine["?"], mine[""] = nil, nil
	local seen = {}
	for prof, p in pairs(mine) do
		local recList = not (off and off[prof]) and p.list
		if recList then
			for _, rec in ipairs(recList) do
				local dup = rec.id and (seen[rec.id] or (hidden and hidden[rec.id]))
				if rec.id then seen[rec.id] = true end
				if not dup then
					Await(rec.out)
					for _, rg in ipairs(rec.r) do Await(rg[1]) end
					local r = CP.Recipe(rec.r, rec.out, rec.qty, cache)
					if not r.profit then
						missing = missing + 1
					elseif r.profit >= max(minNet, 1) and r.profit >= minUnit * max(r.qty or 1, 1)
						and r.profit * 100 >= minPct * r.cost then
						local name, link, _, _, _, _, _, _, _, icon = GetItemInfo(rec.out)
						-- the icon is known without the item's data
						if not icon and C_Item and C_Item.GetItemIconByID then icon = C_Item.GetItemIconByID(rec.out) end
						r.id, r.prof, r.recipe, r.name, r.link, r.icon = rec.id, prof, rec.name, name or rec.name, link, icon
						results[#results + 1] = r
					end
				end
			end
		end
	end
	tsort(results, byProfit)
	return results, missing
end

local function HasProfession(mine)
	if not mine then return false end
	for prof in pairs(mine) do
		if prof ~= "" and prof ~= "?" then return true end
	end
	return false
end

-- Professions of this character with recipes read; onlyShown leaves out the ones switched off.
function ns.CraftProfessions(onlyShown)
	local db = ns.db
	local char = CharKey()
	local mine = db and db.recipes and db.recipes[char]
	local off = onlyShown and db.craftOff and db.craftOff[char]
	local names = {}
	if mine then
		for prof in pairs(mine) do
			if prof ~= "" and prof ~= "?" and not (off and off[prof]) then names[#names + 1] = prof end
		end
		tsort(names)
	end
	return names
end

-- Is this profession shown in the crafting tab (and its items price-checked)? Per character.
function ns.CraftProfOn(prof)
	local db = ns.db
	local off = db and db.craftOff and db.craftOff[CharKey()]
	return not (off and off[prof])
end

function ns.SetCraftProf(prof, on)
	local db = ns.db
	if not db then return end
	local char = CharKey()
	db.craftOff = db.craftOff or {}
	local off = db.craftOff[char] or {}
	off[prof] = (not on) or nil
	db.craftOff[char] = next(off) and off or nil
	ns.craftDirty = true
	if ns.RefreshWindow then ns.RefreshWindow() end
end

-- Fallback where the client has no MenuUtil: a small panel with one checkbox per profession.
local profPanel

local function ProfPanel(anchor)
	if not profPanel then
		profPanel = CreateFrame("Frame", nil, anchor, "BackdropTemplate")
		profPanel:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 16,
			insets = { left = 4, right = 4, top = 4, bottom = 4 } })
		profPanel:SetBackdropColor(0, 0, 0, 0.92)
		profPanel:SetFrameStrata("DIALOG")
		profPanel:SetFixedFrameStrata(true)
		profPanel:SetFrameLevel(50)
		profPanel.checks = {}
		anchor:HookScript("OnHide", function() profPanel:Hide() end)
	end
	local names = ns.CraftProfessions()
	for i, prof in ipairs(names) do
		local c = profPanel.checks[i]
		if not c then
			c = CreateFrame("CheckButton", nil, profPanel, "UICheckButtonTemplate")
			c:SetSize(24, 24)
			c:SetPoint("TOPLEFT", 8, -8 - (i - 1) * 24)
			c.label = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			c.label:SetPoint("LEFT", c, "RIGHT", 2, 0)
			c:SetScript("OnClick", function(self) ns.SetCraftProf(self.prof, self:GetChecked()) end)
			profPanel.checks[i] = c
		end
		c.prof = prof
		c.label:SetText(prof)
		c:SetChecked(ns.CraftProfOn(prof))
		c:Show()
	end
	for i = #names + 1, #profPanel.checks do profPanel.checks[i]:Hide() end
	-- the ignored recipes' list (CraftPlan.lua), as in the menu
	local ign = profPanel.ignored
	if not ign then
		ign = CreateFrame("Button", nil, profPanel, "UIPanelButtonTemplate")
		ign:SetHeight(22)
		ign:SetPoint("BOTTOMLEFT", 8, 8)
		ign:SetPoint("BOTTOMRIGHT", -8, 8)
		ign:SetScript("OnClick", function() if ns.ShowIgnoredRecipes then ns.ShowIgnoredRecipes() end end)
		profPanel.ignored = ign
	end
	local n = ns.CraftPlan and ns.CraftPlan.HiddenCount() or 0
	ign:SetText(L["Ignored recipes (%d)"]:format(n))
	profPanel:ClearAllPoints()
	profPanel:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, 2)
	profPanel:SetSize(200, 16 + #names * 24 + 28)
	return profPanel
end

-- The "Professions" button of the crafting tab: tick the professions to show.
function ns.CraftProfMenu(anchor)
	local names = ns.CraftProfessions()
	if not names[1] then return end
	if MenuUtil and MenuUtil.CreateContextMenu then
		MenuUtil.CreateContextMenu(anchor, function(_, root)
			root:CreateTitle(L["Show professions"])
			for _, prof in ipairs(names) do
				root:CreateCheckbox(prof, function() return ns.CraftProfOn(prof) end, function()
					ns.SetCraftProf(prof, not ns.CraftProfOn(prof))
					-- keep the menu open for the next tick
					---@diagnostic disable-next-line: undefined-global
					return MenuResponse and MenuResponse.Refresh
				end)
			end
			if ns.CraftHiddenMenu then ns.CraftHiddenMenu(root) end -- hidden recipes (CraftPlan.lua)
		end)
		return
	end
	local panel = ProfPanel(anchor)
	panel:SetShown(not panel:IsShown())
end

-- Chat output for /vfloor craft.
function ns.PrintCraft()
	if not ns.FeatureOn("buy") then return ns.FeatureOffLine("buy") end
	local list, miss = ns.CraftResults()
	local out = DEFAULT_CHAT_FRAME
	local db = ns.db
	if not HasProfession(db and db.recipes and db.recipes[CharKey()]) then
		out:AddMessage(CHAT_PREFIX .. L["Open each profession window once so VendorFloor can read your recipes."])
		return
	end
	out:AddMessage(CHAT_PREFIX .. L["%d crafts with profit (%d recipes without prices yet):"]:format(#list, miss))
	for i = 1, min(#list, 10) do
		local c = list[i]
		out:AddMessage(format("  %s: %s %s > %s, +%s", c.prof, c.link or c.name, ns.Money(c.cost), ns.Money(c.revenue),
			ns.Money(c.profit)))
	end
end

---------------------------------------------------------------------------
-- Events and the button in the profession window
---------------------------------------------------------------------------

local button

local function AddButton()
	local parent = ProfessionsFrame or TradeSkillFrame
	if button or not parent or not ns.FlatButton then return end
	button = ns.FlatButton(parent, 150, 24, "primary")
	-- above the window, never near "Create" / "Create All": below it the button lay over them,
	-- because the window's frame reaches further down than its art
	button:SetPoint("BOTTOMRIGHT", parent, "TOPRIGHT", parent == TradeSkillFrame and -34 or 0, 4)
	button:SetText(L["Craft profits"])
	button:SetScript("OnClick", function()
		ScanRecipes()
		if ns.OpenTab then ns.OpenTab("craft") else ns.PrintCraft() end
	end)
	button:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(TITLE)
		GameTooltip:AddLine(L["Shows which of your learned recipes make a profit, with prices from VendorFloor's full scans and from merchants."], 1, 1, 1, true)
		GameTooltip:Show()
	end)
	button:HookScript("OnLeave", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
end

for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED", "MERCHANT_SHOW", "MERCHANT_UPDATE" }) do
	pcall(events.RegisterEvent, events, event)
end
-- Crafting fires TRADE_SKILL_LIST_UPDATE after every craft, and the full read (a schematic per learned
-- recipe) took 16-31 ms each time (SpikeSpotter, Dec 25). The list only changes when the window
-- opens, the profession or the number of recipes changes, or a recipe is learned: the same list
-- (profession and count) is read again only after RESCAN_AFTER seconds.
local RESCAN_AFTER = 600
local pending, force = false, false
local lastSig, lastAt
local function RecipeSig()
	local T = C_TradeSkillUI
	if not (T and T.GetAllRecipeIDs) then return nil end
	local ok, ids = pcall(T.GetAllRecipeIDs)
	if not ok or type(ids) ~= "table" then return nil end
	local prof = ""
	if T.GetBaseProfessionInfo then
		local okP, info = pcall(T.GetBaseProfessionInfo)
		if okP and type(info) == "table" then prof = tostring(info.professionName or info.parentProfessionName or "") end
	end
	return prof .. "#" .. #ids
end
local function RunPendingScan()
	pending = false
	local sig, now = RecipeSig(), GetTime()
	if not force and sig and sig == lastSig and lastAt and now - lastAt < RESCAN_AFTER then return end
	local ok, read = pcall(ScanRecipes)
	-- only a list that was read counts: a window still loading is read again on its next update
	if ok and read then force, lastSig, lastAt = false, sig, now end
end
local function OnEvent(_, event, arg1, arg2)
	if event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then return Arrived(arg1, arg2) end
	if not ns.db then return end
	if event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
		pcall(ScanMerchant)
		return
	end
	if not ns.FeatureOn("buy") then
		if button then button:Hide() end
		return
	end
	if event == "TRADE_SKILL_SHOW" then
		pcall(AddButton)
		if button then button:Show() end
	end
	if event ~= "TRADE_SKILL_LIST_UPDATE" then force = true end
	-- the list arrives in parts: read it once it has settled
	if not pending then
		pending = true
		C_Timer.After(1, RunPendingScan)
	end
end
events:SetScript("OnEvent", OnEvent)

-- Buy switched off or on again (Sides.lua): the button and the panel in the profession window.
function ns.CraftFeature(on)
	if on and ProfessionsFrame then pcall(AddButton) end
	if button then button:SetShown(on) end
	if ns.CraftInfo then ns.CraftInfo.Update() end
end
ns.craftTest = { OnEvent = OnEvent, Reset = function() lastSig, lastAt, pending, force = nil, nil, false, false end }

-- Shared with the files loaded after this one (CraftInfo.lua: the panel in the profession window).
ns.CraftReagentCost, ns.CraftProductValue = ReagentCost, ProductValue
ns.ScanMerchant = ScanMerchant
