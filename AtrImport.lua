-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Auctionator history import (#97): copies Auctionator's price history of the realm you are on
-- into VendorFloor's own Market Flips history once, so VendorFloor keeps its days without
-- Auctionator. Read only: Auctionator decodes that realm itself at login (Auctionator.Database);
-- each item comes from its own Auctionator.Database:GetPriceHistory(). Nothing is written back.
-- Plain items only: gear and pets have their own keys there and are skipped, as in Prices.lua.
-- A day VendorFloor already has keeps VendorFloor's reading; Auctionator fills the others.
-- Into your faction house's data (#63): Auctionator does not tell the houses apart.

local _, ns = ...
local floor, tonumber, type, pairs, ipairs, pcall = math.floor, tonumber, type, pairs, ipairs, pcall
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local BATCH = 400 -- items per frame, so a large Auctionator database does not freeze the game
local DAY = 86400

local job -- the import that runs, nil when none

local function Num(v)
	if type(v) == "number" and v == v and v > 0 and v < math.huge then return v end
end

-- Auctionator's database of this realm and its day zero, or nil when it is not there in the
-- shape this reads.
local function Source()
	local A = _G["Auctionator"]
	if type(A) ~= "table" then return nil end
	local base = A.Database
	if type(base) ~= "table" or type(base.db) ~= "table" or type(base.GetPriceHistory) ~= "function" then return nil end
	local day0 = type(A.Constants) == "table" and Num(A.Constants.SCAN_DAY_0)
	if not day0 then return nil end
	return base, day0, A
end

function ns.CanImportAuctionator()
	return Source() ~= nil
end

local function Gear(id)
	local classID = C_Item and C_Item.GetItemInfoInstant and select(6, C_Item.GetItemInfoInstant(id))
	return classID == 2 or classID == 4
end

-- The data of your faction house: the usual fields, or the stash while the neutral one is loaded.
local function FactionData()
	if db.house == "neutral" then
		db.houses = type(db.houses) == "table" and db.houses or {}
		db.houses.faction = type(db.houses.faction) == "table" and db.houses.faction or {}
		return db.houses.faction
	end
	return db
end

-- One item: its Auctionator days into the history. Returns the days added.
local function ImportItem(base, key, id, j)
	local ok, rows = pcall(base.GetPriceHistory, base, key)
	if not (ok and type(rows) == "table") then return 0 end
	local pk = ns.PlainKey(id)
	local entry = j.history[pk]
	local Days, added = ns.Days, 0
	if type(entry) == "table" then entry.days, entry.units = Days.Open(entry.days), Days.Open(entry.units) end
	for _, r in ipairs(rows) do
		local raw = type(r) == "table" and tonumber(r.rawDay)
		local price = raw and Num(r.minSeen)
		if price then
			-- Auctionator's days start at local midnight; the middle of the day lands on the same
			-- VendorFloor day (UTC) for any time zone within 12 hours
			local d = floor((j.day0 + raw * DAY + DAY / 2) / DAY)
			if d > j.cutoff and d <= j.today then
				if type(entry) ~= "table" or type(entry.days) ~= "table" then
					entry = { days = {}, scans = 0, lastDay = d }
					j.history[pk] = entry
				end
				if entry.days[d] == nil then
					entry.days[d] = floor(price + 0.5)
					added = added + 1
					j.marketDays[d] = true
					if not Num(entry.lastDay) or d > entry.lastDay then entry.lastDay = d end
					local units = Num(r.available)
					if units then
						entry.units = type(entry.units) == "table" and entry.units or {}
						if entry.units[d] == nil then entry.units[d] = floor(units) end
					end
				end
			end
		end
	end
	if added > 0 then
		-- an imported day counts as a reading, so the history is ready from 3 days
		entry.scans = (Num(entry.scans) or 0) + added
	end
	if type(entry) == "table" then entry.days, entry.units = Days.Close(entry.days), Days.Close(entry.units) end
	return added
end

local function Finish(j)
	job = nil
	db.atrImport = { at = time(), items = j.items, days = j.days, realm = j.realm }
	if ns.Market then ns.Market:Prune(db) end
	if ns.matCache then wipe(ns.matCache) end
	if j.onDone then j.onDone(j.items, j.days) end
end

local function Step(j)
	if job ~= j then return end
	local n = 0
	while n < BATCH do
		local key = j.keys[j.i]
		if key == nil then return Finish(j) end
		j.i = j.i + 1
		local id = tonumber(key)
		if id and id > 0 and floor(id) == id and not Gear(id) then
			local added = ImportItem(j.base, key, id, j)
			if added > 0 then j.items, j.days = j.items + 1, j.days + added end
		end
		n = n + 1
	end
	if C_Timer and C_Timer.After then
		C_Timer.After(0, function() Step(j) end)
	else
		Step(j)
	end
end

-- Starts the import. onDone(items, days) runs when it has finished. Returns false and the
-- reason ("running", "off", "none") when it cannot start.
function ns.ImportAuctionator(onDone)
	if not db then return false, "none" end
	if job then return false, "running" end
	if not (ns.Market and ns.Market:EnsureDB(db)) then return false, "none" end
	if db.marketSettings.enabled == false then return false, "off" end
	local base, day0, A = Source()
	if not base then return false, "none" end
	local target = FactionData()
	target.marketHistory = type(target.marketHistory) == "table" and target.marketHistory or {}
	target.marketDays = type(target.marketDays) == "table" and target.marketDays or {}
	local today = ns.Market:GetDayIndex()
	local keys = {}
	for key in pairs(base.db) do
		if type(key) == "string" or type(key) == "number" then keys[#keys + 1] = key end
	end
	local state = A and A.State
	local realm = type(state) == "table" and type(state.CurrentRealm) == "string" and state.CurrentRealm
		or (GetRealmName and GetRealmName()) or nil
	job = {
		base = base, day0 = day0, keys = keys, i = 1, items = 0, days = 0, onDone = onDone, realm = realm,
		history = target.marketHistory, marketDays = target.marketDays,
		today = today, cutoff = today - db.marketSettings.retentionDays,
	}
	Step(job)
	return true
end

function ns.ImportingAuctionator() return job ~= nil end
