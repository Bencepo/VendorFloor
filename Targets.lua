-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Target prices (Ben, Dec 24): the sale price VendorFloor counted with when you bought a Market
-- Flip or started crafts from the crafting tab. The Sell tab proposes it later, so a purchase is
-- not sold below the price its profit was worked out with.
-- db.targets[itemID] = { { kind, qty, buy, target, t }, ... }: kind "flip" or "craft", qty units
-- still covered, buy the price paid (flip) or the reagent cost (craft) per unit, target the sale
-- price per unit before the 5% cut, t the time it was set. Flips stay until sold or 7 days, crafts
-- until that many were posted or 48 hours.

local _, ns = ...
local floor, max, min = math.floor, math.max, math.min
local ipairs, pairs, tonumber, type, tremove = ipairs, pairs, tonumber, type, table.remove
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
local T = { LIFE = { flip = 7 * 86400, craft = 48 * 3600 } }
ns.Targets = T
ns.ShareDB(function(value)
	db = value
	if T.Prune then T.Prune() end
end)

local function Now() return time() end

-- The live entries of an item, oldest first; expired ones are dropped on the way.
local function List(id, now)
	local all = db and db.targets
	local list = all and all[id]
	if type(list) ~= "table" then return nil end
	now = now or Now()
	for i = #list, 1, -1 do
		local e = list[i]
		local life = type(e) == "table" and T.LIFE[e.kind]
		if not (life and (e.qty or 0) > 0 and (e.target or 0) > 0 and now - (e.t or 0) < life) then tremove(list, i) end
	end
	if not list[1] then
		all[id] = nil
		return nil
	end
	return list
end

-- Remembers the target of qty units of itemID. kind "flip" or "craft"; buy and target per unit
-- (target before the cut).
function T.Set(id, kind, qty, buy, target, now)
	if not (db and id and T.LIFE[kind]) then return end
	qty = floor(tonumber(qty) or 0)
	target = floor((tonumber(target) or 0) + 0.5)
	if qty <= 0 or target <= 0 then return end
	db.targets = db.targets or {}
	local list = List(id, now) or {}
	db.targets[id] = list
	list[#list + 1] = { kind = kind, qty = qty, buy = floor((tonumber(buy) or 0) + 0.5), target = target, t = now or Now() }
end

-- The target of an item: the sale price per unit (before the cut) of its live entries, weighted by
-- their units, and the units covered, the kind of the newest entry ("flip" or "craft") and the
-- price paid or reagent cost per unit. nil without a live entry.
function T.Get(id, now)
	local list = List(id, now)
	if not list then return nil end
	local units, sum, buy = 0, 0, 0
	for _, e in ipairs(list) do
		units, sum, buy = units + e.qty, sum + e.target * e.qty, buy + (e.buy or 0) * e.qty
	end
	return floor(sum / units + 0.5), units, list[#list].kind, floor(buy / units + 0.5)
end

-- qty units of itemID are done with (sold, or posted for crafts): taken off the oldest entries
-- first. kind: only entries of that kind (nil: any).
function T.Consume(id, qty, kind, now)
	local list = List(id, now)
	qty = floor(tonumber(qty) or 0)
	if not list or qty <= 0 then return end
	local i = 1
	while qty > 0 and list[i] do
		local e = list[i]
		if not kind or e.kind == kind then
			local take = min(e.qty, qty)
			e.qty, qty = e.qty - take, qty - take
			if e.qty <= 0 then tremove(list, i) else i = i + 1 end
		else
			i = i + 1
		end
	end
	if not list[1] then db.targets[id] = nil end
end

-- Drops every expired entry (at login).
function T.Prune(now)
	if not (db and type(db.targets) == "table") then return end
	local ids = {}
	for id in pairs(db.targets) do ids[#ids + 1] = id end
	for _, id in ipairs(ids) do List(id, now) end
end

-- The sale price a flip purchase was counted with: its value after the cut per unit, back to the
-- price before the cut.
function T.FromNet(value, qty)
	qty = max(floor(tonumber(qty) or 1), 1)
	return (tonumber(value) or 0) / qty / (ns.AH_CUT or 0.95)
end
