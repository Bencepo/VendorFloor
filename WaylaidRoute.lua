-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Writ routes (round 9, Ben: "can you work out the best turn-in route, as many turn-ins as possible
-- close together?"). Where each writ zone lies on its continent, the travel between two zones, the
-- travel cost the goal planner adds for a zone not on the route yet, and the order of the stops
-- (nearest neighbour, then 2-opt), starting where the player stands.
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
W.ZONE_GOLD = 10000 -- default "Gold per extra zone": 1 gold for a neighbouring zone

local posCache = {}

-- { cont, x, y } of a zone (by its English name, as in the writ data), or nil.
function W.ZonePos(zone)
	if not zone then return nil end
	local hit = posCache[zone]
	if hit ~= nil then return hit or nil end
	local z = W.ZONES[zone]
	local pos = false ---@type table|false
	if z then
		pos = { z[1], z[2], z[3] }
		local M = C_Map
		if z[4] and M and M.GetMapRectOnMap then
			local ok, minX, maxX, minY, maxY = pcall(M.GetMapRectOnMap, z[4], W.CONTINENT_MAP[z[1]])
			if ok and type(minX) == "number" and type(maxX) == "number" and type(minY) == "number" and type(maxY) == "number"
				and maxX > minX and maxY > minY then
				pos = { z[1], (minX + maxX) / 2, (minY + maxY) / 2 }
			end
		end
	end
	posCache[zone] = pos
	return pos or nil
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

-- What the plan adds for handing in at a zone (copper): nothing on the route already, else the gold
-- per extra zone for each neighbouring zone's distance to the nearest stop (or to the player at the
-- start), at least once. visited: zone -> true; start: the player's place or nil.
function W.TravelCost(zone, visited, start, perZone)
	perZone = perZone or W.ZONE_GOLD
	if not zone then return 0 end
	if visited[zone] then return 0 end
	local p = W.ZonePos(zone)
	if not p then return perZone end
	local best
	if start then best = W.Dist(start, p) end
	for z in pairs(visited) do
		local d = W.Dist(W.ZonePos(z), p)
		if not best or d < best then best = d end
	end
	if not best then return perZone end
	return perZone * max(1, best / W.HOP)
end

local function PathLength(order, start)
	local total, prev = 0, start
	for _, z in ipairs(order) do
		local p = W.ZonePos(z)
		if prev then total = total + W.Dist(prev, p) end
		prev = p or prev
	end
	return total
end

-- The order of the stops: nearest neighbour from the start, then 2-opt on the open path. Returns the
-- zones in order and the route's length (continent map units).
function W.RouteOrder(zones, start)
	local left, order = {}, {}
	for _, z in ipairs(zones) do left[#left + 1] = z end
	local cur = start
	while left[1] do
		local bi, bd = 1, nil
		for i, z in ipairs(left) do
			local d = cur and W.Dist(cur, W.ZonePos(z)) or 0
			if not bd or d < bd or (d == bd and z < left[bi]) then bi, bd = i, d end
		end
		local z = table.remove(left, bi)
		order[#order + 1] = z
		cur = W.ZonePos(z) or cur
	end
	-- 2-opt: reverse a stretch while that makes the path shorter
	local n = #order
	local best = PathLength(order, start)
	local improved, rounds = n > 2, 0
	while improved and rounds < 50 do
		improved, rounds = false, rounds + 1
		for i = 1, n - 1 do
			for j = i + 1, n do
				local trial = {}
				for k = 1, i - 1 do trial[k] = order[k] end
				for k = i, j do trial[k] = order[j - (k - i)] end
				for k = j + 1, n do trial[k] = order[k] end
				local len = PathLength(trial, start)
				if len < best - 1e-9 then order, best, improved = trial, len, true end
			end
		end
	end
	return order, best
end

-- For the tests: forget the cached positions (a new map API mock).
function W.ResetZonePos() posCache = {} end
