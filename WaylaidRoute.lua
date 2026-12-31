-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Writ routes (round 9, Ben: "can you work out the best turn-in route, as many turn-ins as possible
-- close together?"). Where each writ zone and turn-in NPC lies on its continent, the travel between
-- two places, the choice of a dense cluster of turn-ins within a cost band (round 10, W.RouteChoose)
-- and the order of the stops (nearest neighbour, then 2-opt), starting where the player stands.
--
-- Positions: the game's map API first (C_Map.GetMapRectOnMap of the zone on its continent map: the
-- zone's centre, cached), else the table below (the zone's centre on the continent map, 0..1, read
-- off the Classic continent maps; good enough to tell near from far). Both use the continent map's
-- units, so they mix. Flight paths are not known to the addon: the distance is the measure.

local _, ns = ...
local W = ns.Waylaid
local max, sqrt = math.max, math.sqrt

-- continent map IDs (Classic): Kalimdor, Eastern Kingdoms
W.CONTINENT_MAP = { K = 1414, E = 1415 }

-- zone name -> { continent, x, y, uiMapID }
W.ZONES = {
	-- Eastern Kingdoms
	["Alterac Mountains"] = { "E", 0.45, 0.32, 1416 },
	["Arathi Highlands"] = { "E", 0.55, 0.38, 1417 },
	["Badlands"] = { "E", 0.58, 0.62, 1418 },
	["Blasted Lands"] = { "E", 0.60, 0.85, 1419 },
	["Tirisfal Glades"] = { "E", 0.42, 0.21, 1420 },
	["Silverpine Forest"] = { "E", 0.37, 0.30, 1421 },
	["Western Plaguelands"] = { "E", 0.50, 0.25, 1422 },
	["Eastern Plaguelands"] = { "E", 0.60, 0.22, 1423 },
	["Hillsbrad Foothills"] = { "E", 0.43, 0.37, 1424 },
	["The Hinterlands"] = { "E", 0.58, 0.30, 1425 },
	["Dun Morogh"] = { "E", 0.46, 0.55, 1426 },
	["Searing Gorge"] = { "E", 0.50, 0.62, 1427 },
	["Burning Steppes"] = { "E", 0.52, 0.67, 1428 },
	["Elwynn Forest"] = { "E", 0.45, 0.71, 1429 },
	["Deadwind Pass"] = { "E", 0.54, 0.79, 1430 },
	["Duskwood"] = { "E", 0.47, 0.78, 1431 },
	["Loch Modan"] = { "E", 0.55, 0.54, 1432 },
	["Redridge Mountains"] = { "E", 0.55, 0.71, 1433 },
	["Stranglethorn Vale"] = { "E", 0.45, 0.89, 1434 },
	["Swamp of Sorrows"] = { "E", 0.59, 0.77, 1435 },
	["Westfall"] = { "E", 0.40, 0.76, 1436 },
	["Wetlands"] = { "E", 0.53, 0.46, 1437 },
	["Stormwind City"] = { "E", 0.45, 0.68, 1453 },
	["Ironforge"] = { "E", 0.47, 0.56, 1455 },
	["Undercity"] = { "E", 0.43, 0.23, 1458 },
	-- Kalimdor
	["Teldrassil"] = { "K", 0.42, 0.12, 1438 },
	["Darkshore"] = { "K", 0.46, 0.22, 1439 },
	["Ashenvale"] = { "K", 0.49, 0.37, 1440 },
	["Thousand Needles"] = { "K", 0.56, 0.72, 1441 },
	["Stonetalon Mountains"] = { "K", 0.40, 0.43, 1442 },
	["Desolace"] = { "K", 0.38, 0.53, 1443 },
	["Feralas"] = { "K", 0.38, 0.68, 1444 },
	["Dustwallow Marsh"] = { "K", 0.65, 0.62, 1445 },
	["Tanaris"] = { "K", 0.62, 0.82, 1446 },
	["Azshara"] = { "K", 0.68, 0.32, 1447 },
	["Felwood"] = { "K", 0.50, 0.27, 1448 },
	["Un'Goro Crater"] = { "K", 0.52, 0.82, 1449 },
	["Moonglade"] = { "K", 0.53, 0.15, 1450 },
	["Silithus"] = { "K", 0.42, 0.84, 1451 },
	["Winterspring"] = { "K", 0.62, 0.20, 1452 },
	["Durotar"] = { "K", 0.65, 0.45, 1411 },
	["Mulgore"] = { "K", 0.48, 0.60, 1412 },
	["The Barrens"] = { "K", 0.57, 0.52, 1413 },
	["Orgrimmar"] = { "K", 0.63, 0.40, 1454 },
	["Thunder Bluff"] = { "K", 0.47, 0.57, 1456 },
	["Darnassus"] = { "K", 0.40, 0.11, 1457 },
	-- Forever's own zone: no Classic map; its place between Felwood and Winterspring
	["Mount Hyjal"] = { "K", 0.57, 0.27 },
	-- Riverglades: no position known (Forever's new zone), counted as one zone away from anywhere
}

W.HOP = 0.12       -- the distance of a neighbouring zone on the continent map
W.CROSS = 0.6      -- a boat or zeppelin between the continents, in the same units (about 5 zones)
-- "Plan a short route" (round 10, replaces the gold per extra zone): writ sets up to this much dearer
-- than the cheapest set that reaches the goal may be taken when their turn-ins lie closer together
W.ROUTE_BAND = 0.25

local posCache, rectCache = {}, {}

-- The zone's rectangle on its continent map from the game: cont, minX, maxX, minY, maxY (or nil).
function W.ZoneRect(zone)
	if not zone then return nil end
	local hit = rectCache[zone]
	if hit ~= nil then
		if not hit then return nil end
		return hit[1], hit[2], hit[3], hit[4], hit[5]
	end
	local z = W.ZONES[zone]
	local r = false ---@type table|false
	local M = C_Map
	if z and z[4] and M and M.GetMapRectOnMap then
		local ok, minX, maxX, minY, maxY = pcall(M.GetMapRectOnMap, z[4], W.CONTINENT_MAP[z[1]])
		if ok and type(minX) == "number" and type(maxX) == "number" and type(minY) == "number" and type(maxY) == "number"
			and maxX > minX and maxY > minY then
			r = { z[1], minX, maxX, minY, maxY }
		end
	end
	rectCache[zone] = r
	if not r then return nil end
	return r[1], r[2], r[3], r[4], r[5]
end

-- { cont, x, y } of a zone (by its English name, as in the writ data), or nil.
function W.ZonePos(zone)
	if not zone then return nil end
	local hit = posCache[zone]
	if hit ~= nil then return hit or nil end
	local z = W.ZONES[zone]
	local pos = false ---@type table|false
	if z then
		pos = { z[1], z[2], z[3] }
		local cont, minX, maxX, minY, maxY = W.ZoneRect(zone)
		if cont then pos = { cont, (minX + maxX) / 2, (minY + maxY) / 2 } end
	end
	posCache[zone] = pos
	return pos or nil
end

-- Where an NPC stands on the continent map: its place in the zone (x, y 0-100, Wowhead's map data)
-- through the game's zone rectangle; the zone's centre when either is missing.
function W.NpcPos(zone, x, y)
	if type(x) == "number" and type(y) == "number" then
		local cont, minX, maxX, minY, maxY = W.ZoneRect(zone)
		if cont then return { cont, minX + x / 100 * (maxX - minX), minY + y / 100 * (maxY - minY) } end
	end
	return W.ZonePos(zone)
end

-- Where the player stands, { cont, x, y } on the continent map, or nil.
function W.PlayerPos()
	local M = C_Map
	if M and M.GetBestMapForUnit and M.GetPlayerMapPosition and M.GetMapRectOnMap then
		local ok, map = pcall(M.GetBestMapForUnit, "player")
		if ok and type(map) == "number" then
			local okP, p = pcall(M.GetPlayerMapPosition, map, "player")
			local px, py
			if okP and p then
				if p.GetXY then px, py = p:GetXY() else px, py = p.x, p.y end
			end
			if type(px) == "number" and type(py) == "number" then
				for cont, cmap in pairs(W.CONTINENT_MAP) do
					local okR, minX, maxX, minY, maxY = pcall(M.GetMapRectOnMap, map, cmap)
					if okR and type(minX) == "number" and type(maxX) == "number" and type(minY) == "number" and type(maxY) == "number"
						and maxX > minX and maxY > minY and maxX - minX < 0.999 then
						return { cont, minX + px * (maxX - minX), minY + py * (maxY - minY) }
					end
				end
			end
		end
	end
	local zone = GetRealZoneText and GetRealZoneText()
	if type(zone) == "string" and not (issecretvalue and issecretvalue(zone)) then return W.ZonePos(zone) end
	return nil
end

-- The travel between two places (continent map units; another continent adds the boat or zeppelin).
function W.Dist(a, b)
	if not (a and b) then return W.HOP end
	if a[1] ~= b[1] then return W.CROSS + 2 * W.HOP end
	local dx, dy = a[2] - b[2], a[3] - b[3]
	return sqrt(dx * dx + dy * dy)
end

local function PathLength(order, start, posOf)
	local total, prev = 0, start
	for _, z in ipairs(order) do
		local p = posOf(z)
		if prev then total = total + W.Dist(prev, p) end
		prev = p or prev
	end
	return total
end

-- The order of the stops: nearest neighbour from the start, then 2-opt on the open path (quick: no
-- 2-opt, for comparing candidates). posOf(stop) gives a stop's place (default: the zone's centre).
-- Returns the stops in order and the route's length (continent map units).
function W.RouteOrder(zones, start, posOf, quick)
	posOf = posOf or W.ZonePos
	local left, order = {}, {}
	for _, z in ipairs(zones) do left[#left + 1] = z end
	local cur = start
	while left[1] do
		local bi, bd = 1, nil
		for i, z in ipairs(left) do
			local d = cur and W.Dist(cur, posOf(z)) or 0
			if not bd or d < bd or (d == bd and z < left[bi]) then bi, bd = i, d end
		end
		local z = table.remove(left, bi)
		order[#order + 1] = z
		cur = posOf(z) or cur
	end
	local n = #order
	local best = PathLength(order, start, posOf)
	if quick then return order, best end
	-- 2-opt: reverse a stretch while that makes the path shorter
	local improved, rounds = n > 2, 0
	while improved and rounds < 50 do
		improved, rounds = false, rounds + 1
		for i = 1, n - 1 do
			for j = i + 1, n do
				local trial = {}
				for k = 1, i - 1 do trial[k] = order[k] end
				for k = i, j do trial[k] = order[j - (k - i)] end
				for k = j + 1, n do trial[k] = order[k] end
				local len = PathLength(trial, start, posOf)
				if len < best - 1e-9 then order, best, improved = trial, len, true end
			end
		end
	end
	return order, best
end

-- The place of a stop: the middle of the turn-in NPCs handed in there (each { cont, x, y }), else
-- the zone's centre.
function W.StopPos(zone, points)
	local n, sx, sy, cont = 0, 0, 0, nil
	for _, p in ipairs(points or {}) do
		if p and (not cont or p[1] == cont) then
			cont = p[1]
			sx, sy, n = sx + p[2], sy + p[3], n + 1
		end
	end
	if n > 0 then return { cont, sx / n, sy / n } end
	return W.ZonePos(zone)
end

-- "Plan a short route" (round 10, Ben: no gold per zone; the dense cluster of turn-ins near you
-- within a reasonable price). cands: { { key, zone, pos, cost, gives } } (each turn-in once, its cost
-- priced alone); need: the reputation still missing; start: the player's place or nil.
-- 1. the cheapest set that reaches the goal (cheapest per reputation first) sets the budget: its cost
--    plus W.ROUTE_BAND; 2. from each zone as a seed, a cluster grows by the nearest zone (ties: the
--    zone with more reputation to give) until its cheapest turn-ins reach the goal within the budget;
--    3. the cluster whose stops make the shortest route from the start wins (ties: the cheaper).
-- Returns { [key] = true } of the turn-ins to plan with, the budget and the cheapest cost.
function W.RouteChoose(cands, need, start)
	local function per(c) return c.cost / max(c.gives, 1) end
	local function Pick(list)
		local sorted = {}
		for _, c in ipairs(list) do sorted[#sorted + 1] = c end
		table.sort(sorted, function(a, b)
			local pa, pb = per(a), per(b)
			if pa ~= pb then return pa < pb end
			return tostring(a.key) < tostring(b.key)
		end)
		local got, cost, keys = 0, 0, {}
		for _, c in ipairs(sorted) do
			if got >= need then break end
			got, cost = got + c.gives, cost + c.cost
			keys[#keys + 1] = c
		end
		return keys, cost, got >= need
	end
	local all, baseCost, reached = Pick(cands)
	local chosen = {}
	for _, c in ipairs(all) do chosen[c.key] = true end
	if not reached or not all[1] then return chosen, baseCost, baseCost end
	local budget = baseCost + math.abs(baseCost) * W.ROUTE_BAND
	-- the zones: their turn-ins, their place (the middle of their NPCs) and the reputation they give
	local zones, byZone = {}, {}
	for _, c in ipairs(cands) do
		local z = c.zone or ("?" .. tostring(c.key))
		local e = byZone[z]
		if not e then
			e = { zone = z, list = {}, points = {}, gives = 0 }
			byZone[z] = e
			zones[#zones + 1] = e
		end
		e.list[#e.list + 1] = c
		e.points[#e.points + 1] = c.pos
		e.gives = e.gives + c.gives
	end
	table.sort(zones, function(a, b) return a.zone < b.zone end)
	for _, e in ipairs(zones) do e.pos = W.StopPos(e.zone, e.points) end
	local best
	for _, seed in ipairs(zones) do
		local cluster, inC, list = { seed }, { [seed] = true }, {}
		for _, c in ipairs(seed.list) do list[#list + 1] = c end
		while true do
			local keys, cost, ok = Pick(list)
			if ok and cost <= budget + 1e-6 then
				-- the stops actually used, in route order from the start
				local used, usedSet, points = {}, {}, {}
				for _, c in ipairs(keys) do
					local z = c.zone or ("?" .. tostring(c.key))
					if not usedSet[z] then
						usedSet[z] = true
						used[#used + 1] = z
						points[z] = {}
					end
					points[z][#points[z] + 1] = c.pos
				end
				local _, len = W.RouteOrder(used, start, function(z) return W.StopPos(z, points[z]) end, true)
				if not best or len < best.len - 1e-9 or (math.abs(len - best.len) <= 1e-9 and cost < best.cost) then
					best = { keys = keys, len = len, cost = cost }
				end
				break
			end
			-- the nearest zone not in the cluster yet
			local nz, nd
			for _, e in ipairs(zones) do
				if not inC[e] then
					local d
					for _, m in ipairs(cluster) do
						local dm = W.Dist(m.pos, e.pos)
						if not d or dm < d then d = dm end
					end
					if not nz or d < nd - 1e-9 or (math.abs(d - nd) <= 1e-9 and e.gives > nz.gives) then nz, nd = e, d end
				end
			end
			if not nz then break end
			cluster[#cluster + 1], inC[nz] = nz, true
			for _, c in ipairs(nz.list) do list[#list + 1] = c end
		end
	end
	if not best then return chosen, budget, baseCost end
	chosen = {}
	for _, c in ipairs(best.keys) do chosen[c.key] = true end
	return chosen, budget, baseCost
end

-- The route in words: the first stops joined by a small arrow (the game font has no arrow sign, Ben's
-- screenshot showed boxes: a chevron texture instead), "+n" for the rest.
-- Only the text changes. Route geometry, zone grouping and sort keys keep the catalog names.
local zoneNames = {}
function W.DisplayZone(zone)
	if not zone then return nil end
	if zoneNames[zone] then return zoneNames[zone] end
	local z = W.ZONES[zone]
	local id = z and z[4]
	if zone == "Mount Hyjal" then id = 2482 elseif zone == "Riverglades" then id = 2548 end
	if id and C_Map and C_Map.GetMapInfo then
		local ok, info = pcall(C_Map.GetMapInfo, id)
		if ok and type(info) == "table" and type(info.name) == "string" and info.name ~= "" then
			zoneNames[zone] = info.name
			return info.name
		end
	end
	local locale = ns.WaylaidLocale
	return locale and locale.zones and locale.zones[id] or zone
end

W.ROUTE_SHOWN = 4
function W.RouteText(route, sep)
	sep = sep or " > "
	local parts = {}
	for i, z in ipairs(route or {}) do
		if i > W.ROUTE_SHOWN then
			parts[#parts] = parts[#parts] .. " +" .. (#route - W.ROUTE_SHOWN)
			break
		end
		parts[#parts + 1] = W.DisplayZone(z)
	end
	return table.concat(parts, sep)
end

-- About how far the route is, in neighbouring zones (at least 1 when there is more than one stop).
function W.RouteZones(len)
	if not len or len <= 0 then return 0 end
	return max(1, math.floor(len / W.HOP + 0.5))
end

-- For the tests: forget the cached positions (a new map API mock).
function W.ResetZonePos() posCache, rectCache = {}, {} end
