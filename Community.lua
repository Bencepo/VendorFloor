-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Community prices: what other VendorFloor players of your faction share in game (Comm.lua,
-- when price sharing is on).
--   ns.CommunityPrice(itemID) -> median, low, players (nil without enough data)
--   ns.CommunityHot(list, seen, isIgnored): quick round candidates from the items other
--   players find most often, after your own hot items.

local _, ns = ...
local select, type = select, type
local min = math.min

local COMMUNITY_HOT = 40 -- at most this many community items per quick round list
local SCORE = 500 -- below your own hot items (1000 +), above the plain watch list

-- Weapons and armour differ by item level and suffix: never shared, never a community item.
-- Read without item data (GetItemInfoInstant); Comm.lua uses the same one.
local function IsGear(id)
	local equipLoc, classID
	if C_Item and C_Item.GetItemInfoInstant then
		equipLoc, _, classID = select(4, C_Item.GetItemInfoInstant(id))
	end
	if classID == 2 or classID == 4 then return true end
	return equipLoc ~= nil and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE"
end
ns.IsGearInstant = IsGear

-- Shared prices come from your faction's auction house: not used at the neutral one (#63).
local function Neutral() return ns.AtNeutralHouse and ns.AtNeutralHouse() end

function ns.CommunityPrice(itemID)
	if type(itemID) ~= "number" or not ns.PeerPrice or Neutral() then return nil end
	return ns.PeerPrice(itemID)
end

function ns.CommunityHot(list, seen, isIgnored)
	if Neutral() then return 0 end
	local hot = ns.PeerHot and ns.PeerHot() or {}
	local added = 0
	for i = 1, #hot do
		if added >= COMMUNITY_HOT then break end
		local id = hot[i]
		if not seen[id] and not (isIgnored and isIgnored(id)) and not IsGear(id) then
			seen[id] = true
			list[#list + 1] = { id = id, score = SCORE - min(i, SCORE - 1), community = true }
			added = added + 1
		end
	end
	return added
end
