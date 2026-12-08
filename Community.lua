-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Community prices: live from other players in game (Comm.lua, when sharing is on) and
-- from CommunityData.lua (what VendorFloor players shared on bencepo.github.io/vendorfloor/share,
-- shipped with each release). Only the realm and faction of the character are read.
--   ns.CommunityPrice(itemID) -> median, low, submissions (nil without data)
--   ns.CommunityHot(list, seen, isIgnored): quick round candidates from the items other
--   players find most often, after your own hot items. A new character gets quick rounds
--   from the first visit to the auction house.

local _, ns = ...
local select, tonumber, type = select, tonumber, type
local min = math.min

local COMMUNITY_HOT = 40 -- at most this many community items per quick round list
local SCORE = 500 -- below your own hot items (1000 +), above the plain watch list

local loadedKey, prices, hot

local function IsGear(id)
	local equipLoc, classID
	if C_Item and C_Item.GetItemInfoInstant then
		equipLoc, _, classID = select(4, C_Item.GetItemInfoInstant(id))
	end
	if classID == 2 or classID == 4 then return true end
	return equipLoc ~= nil and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE"
end

local function Load()
	local key = ns.RealmFactionKey and ns.RealmFactionKey()
	if not key then return false end
	if key == loadedKey then return true end
	loadedKey, prices, hot = key, {}, {}
	local data = ns.CommunityData
	local entry = type(data) == "table" and data.vfp == 1 and type(data.realms) == "table" and data.realms[key]
	if type(entry) ~= "table" then return true end
	if type(entry.items) == "string" then
		for id, m, l, n in entry.items:gmatch("(%d+),(%d+),(%d+),(%d+)") do
			prices[tonumber(id)] = { tonumber(m), tonumber(l), tonumber(n) }
		end
	end
	if type(entry.hot) == "string" then
		for id in entry.hot:gmatch("%d+") do hot[#hot + 1] = tonumber(id) end
	end
	return true
end

function ns.CommunityPrice(itemID)
	if type(itemID) ~= "number" then return nil end
	if ns.PeerPrice then
		local m, l, n = ns.PeerPrice(itemID)
		if m then return m, l, n end
	end
	if not Load() then return nil end
	local p = prices[itemID]
	if not p then return nil end
	return p[1], p[2], p[3]
end

function ns.CommunityHot(list, seen, isIgnored)
	if not Load() then return 0 end
	-- live finds of other players first, then the shipped list
	local merged, dup = {}, {}
	local peer = ns.PeerHot and ns.PeerHot() or {}
	for _, src in ipairs({ peer, hot }) do
		for i = 1, #src do
			local id = src[i]
			if not dup[id] then
				dup[id] = true
				merged[#merged + 1] = id
			end
		end
	end
	local added = 0
	for i = 1, #merged do
		if added >= COMMUNITY_HOT then break end
		local id = merged[i]
		if not seen[id] and not (isIgnored and isIgnored(id)) and not IsGear(id) then
			seen[id] = true
			list[#list + 1] = { id = id, score = SCORE - min(i, SCORE - 1), community = true }
			added = added + 1
		end
	end
	return added
end

-- for the tests
function ns.CommunityReset() loadedKey, prices, hot = nil, nil, nil end
