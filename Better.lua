-- VendorFloor: worth more than the merchant pays (2.2; Ben, Dec 29): what Snipe bought below the vendor price goes to
-- a merchant, unless disenchanting or the auction house brings clearly more. Then the merchant's button leaves it, the
-- disenchant basket takes it or Sell posts it, and it counts there (Trade.lua, Sales.lua, Disenchant.lua).
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local floor, max, min = math.floor, math.max, math.min
local L = ns.L
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

-- The least it has to bring over the merchant: share of the vendor price and copper, both. The auction house more, for
-- it can take days or fail; and only with evidence: sold before, or daily lows of DAYS days, and a sale within HOURS.
local B = { DE_SHARE = 0.10, DE_LEAST = 500, AH_SHARE = 0.25, AH_LEAST = 2000, DAYS = 3, HOURS = 24, TRIES = 2, FRESH = 30 }
ns.Better = B
local seen = {}

function B.Forget() seen = {} end

local function NameOf(link)
	local name = type(link) == "string" and (link:match("|h%[(.-)%]|h") or not link:find("item:") and link) or nil
	return name ~= "" and name or nil
end
local function Key(id, link) return id .. ":" .. (NameOf(link) or ns.GetItemInfo(id) or "") end

-- What the auction house leaves per unit, with the hours until a sale; nil without evidence.
local function Auction(o, vendor)
	if not (ns.FeatureOn("sell") and ns.Card) then return nil end
	-- the cheapest listing below the merchant's price is the find itself: bought, it is no competitor
	local lows, pk = db.lows, o.pk
	local low = lows and pk and lows[pk]
	local hide = low and low[1] < vendor
	if hide then lows[pk] = nil end
	local ok, d = pcall(ns.Card.Data, o)
	if hide then
		lows[pk] = low
		if ok and d.mine then ns.SellPlan(d.row) end -- the Sell list's own row was used: its plan as it was
	end
	local p = ok and d and d.plan
	if not (p and p.price) or p.vendor or p.hold or p.waits then return nil end
	local h = p.history
	local days = p.robustFrom == "lows" and (p.robustDays or 0) >= B.DAYS
	if not (days or d.sold > 0) or h and (h.fails or 0) >= B.TRIES then return nil end
	for _, w in ipairs(d.ways) do
		if w.kind == "ah" and w.hours and w.hours < B.HOURS then
			-- never more than what the evidence says
			local known = days and p.robust or h and h.price
			if not known then return nil end
			return floor(min(w.price, known) * (ns.AH_CUT or 0.95) - (w.lost or 0)), w.hours
		end
	end
end

-- o: { id, link (or name), key (the auction house's item key), pk (price key), commodity, bound }. Returns the better
-- way { kind = "de"|"ah", more (over the merchant, per unit), net, hours } or nil. wait: nil too while the similar items
-- are not read yet (Groups.lua G.stale) instead of reading them at once.
function B.Of(o, wait)
	if not (db and o and o.id) then return nil end
	local key = Key(o.id, o.link)
	local s = seen[key]
	if s and GetTime() - s.at < B.FRESH then return s.way or nil end
	local vendor = ns.VendorPrice(o.id) or 0
	if vendor <= 0 then return nil end
	local G = ns.Groups
	if wait and G and G.stale and not G.stale.Ready() then return nil end
	local link = type(o.link) == "string" and o.link:find("item:") and o.link or nil
	local way
	local gear = ns.IsGear and ns.IsGear(o.id)
	if gear and ns.KnowsDisenchant and ns.KnowsDisenchant() and (not ns.CanDisenchant or ns.CanDisenchant(o.id)) then
		local net = floor(ns.DisenchantValue(link or o.id) or 0)
		if net - vendor >= max(vendor * B.DE_SHARE, B.DE_LEAST) then way = { kind = "de", net = net, more = net - vendor } end
	end
	if not o.bound then
		local name = NameOf(o.link)
		local net, hours = Auction({ id = o.id, name = name, link = link, key = o.key, pk = o.pk, commodity = o.commodity }, vendor)
		if net and net - vendor >= max(vendor * B.AH_SHARE, B.AH_LEAST) and not (way and way.net >= net) then
			way = { kind = "ah", net = net, more = net - vendor, hours = hours }
		end
	end
	seen[key] = { at = GetTime(), way = way or false }
	return way
end

-- The better way of a purchase in the bags, nil when it goes to the merchant: no better one, or you said so (B.Give).
-- bag, slot: for the auction house's key, which names the suffix (its prices are stored by it).
function B.Slot(info, wait, bag, slot)
	local id = info and info.itemID
	if not (id and db and db.bought and db.bought[id]) then return nil end
	local given = db.snipeGive
	if given and given[Key(id, info.hyperlink)] then return nil end
	local item
	local AH = C_AuctionHouse
	if bag and AH and AH.GetItemKeyFromItem and ItemLocation and ItemLocation.CreateFromBagAndSlot then
		local ok, k = pcall(function() return AH.GetItemKeyFromItem(ItemLocation:CreateFromBagAndSlot(bag, slot)) end)
		if ok and type(k) == "table" and type(k.itemID) == "number" then item = k end
	end
	return B.Of({ id = id, link = info.hyperlink, key = item, bound = info.isBound }, wait)
end

-- To the merchant all the same (the x at the merchant), until none of the item is left.
function B.Give(id, link)
	db.snipeGive = type(db.snipeGive) == "table" and db.snipeGive or {}
	db.snipeGive[Key(id, link)] = true
end

function B.Prune()
	for key in pairs(db and type(db.snipeGive) == "table" and db.snipeGive or {}) do
		if not (db.bought and db.bought[tonumber(key:match("^%d+"))]) then db.snipeGive[key] = nil end
	end
end

-- The line for a find; n: its units.
function B.Text(way, n)
	local more = ns.Money(way.more * max(n or 1, 1))
	if way.kind == "de" then return L["Disenchanting brings %s more"]:format(more) end
	return L["The auction house brings %s more, in about %d h"]:format(more, max(floor(way.hours + 0.5), 1))
end
