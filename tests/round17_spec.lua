local wow = require("tests.helpers.wow")

-- Round 17 (Ben, Dec 25): one price key per plain item across the addon, and the Sell side's
-- outlier rules for the craft product value. Entries shaped like Ben's saved data of Dec 25:
-- the Arcane Crystal under "12363:0:0:0" (Auctionator import, item not loaded yet) and
-- "12363:60:0:0" (the full scan).
describe("round 17: one price key per item, believable craft prices", function()
	local ns, env, db, now, today
	local THORIUM, CRYSTAL, ARCANITE, SWORD = 12359, 12363, 12360, 2078

	before_each(function()
		now = 1798218772
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua",
			"Sell.lua", "Craft.lua", "CraftPlan.lua", "CraftInfo.lua", "Export.lua", "Community.lua", "Comm.lua" }, function(e)
			e.VendorFloorDB = {}
			e.UnitName = function() return "Tester" end
			e.GetRealmName = function() return "Forever" end
			e.UnitFullName = function() return "Tester", "Forever" end
			e.GetCurrentRegionName = function() return "EU" end
			e.UnitFactionGroup = function() return "Horde" end
			e.Ambiguate = function(name) return (name:gsub("%-.*$", "")) end
			e.MenuUtil = nil
			e.time = function() return now end
			e.C_Item.GetItemCount = function() return 0 end
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			rawset(e.Enum, "ItemCommodityStatus", { Unknown = 0, Item = 1, Commodity = 2 })
		end)
		ns.test.Init()
		db = ns.db
		today = math.floor(now / 86400)
		env.items[THORIUM] = { name = "Thorium Bar", ilvl = 50, sell = 600, stack = 20, classID = 7 }
		env.items[CRYSTAL] = { name = "Arcane Crystal", ilvl = 60, sell = 10000, stack = 20, classID = 7 }
		env.items[ARCANITE] = { name = "Arcanite Bar", ilvl = 55, sell = 4000, stack = 20, classID = 7 }
		env.items[SWORD] = { name = "Northern Shortsword", ilvl = 18, sell = 300, classID = 2, equipLoc = "INVTYPE_WEAPON" }
	end)

	describe("key normalisation", function()
		it("writes and reads a plain item under one key, whatever level the game's item key carries", function()
			assert.equal("12363:0:0:0", ns.DealKey({ itemID = CRYSTAL, itemLevel = 60, itemSuffix = 0, battlePetSpeciesID = 0 }))
			assert.equal("12363:0:0:0", ns.DealKey({ itemID = CRYSTAL, itemLevel = 0 }))
			assert.equal("flips|12363:0:0:0", ns.DealKey({ itemID = CRYSTAL, itemLevel = 60 }, "flips"))
			assert.equal("12363:0:0:0", ns.PlainKey(CRYSTAL))
			-- written under the loaded key, read under the plain one
			ns.RecordListing({ itemID = CRYSTAL, itemLevel = 60, itemSuffix = 0, battlePetSpeciesID = 0 },
				{ { 150000, 3 }, { 152000, 10 } })
			assert.is_not_nil(ns.LowValue(ns.PlainKey(CRYSTAL)))
			assert.is_nil(db.lows["12363:60:0:0"])
			assert.equal(150000, (VendorFloorAPI or env.VendorFloorAPI).GetPrice(CRYSTAL))
		end)

		it("keeps the level of weapons and armour, suffixes, battle pets and unknown items", function()
			assert.equal("2078:18:0:0", ns.DealKey({ itemID = SWORD, itemLevel = 18 }))
			assert.equal("2078:18:14315:0", ns.DealKey({ itemID = SWORD, itemLevel = 18, itemSuffix = 14315 }))
			assert.equal("82800:25:0:1234", ns.DealKey({ itemID = 82800, itemLevel = 25, battlePetSpeciesID = 1234 }))
			assert.equal("999999:40:0:0", ns.DealKey({ itemID = 999999, itemLevel = 40 })) -- the client does not know it
		end)

		it("normalises keys given as text", function()
			assert.equal("12363:0:0:0", ns.NormKey("12363:60:0:0"))
			assert.equal("wish|12363:0:0:0", ns.NormKey("wish|12363:60:0:0"))
			assert.equal("2078:18:0:0", ns.NormKey("2078:18:0:0"))
			assert.equal("2078:18:14315:0", ns.NormKey("2078:18:14315:0"))
			assert.equal("i123", ns.NormKey("i123"))
		end)
	end)

	describe("the migration", function()
		local D1, D2, D3 = 20809, 20810, 20811

		local function Ben()
			db.prices = {
				["12363:0:0:0"] = { [D3] = 148999 },
				["12363:60:0:0"] = { [D1] = 166299, [D2] = 144795, [D3] = 141557 },
				["2078:18:0:0"] = { [D3] = 900 },
			}
			db.lows = {
				["12363:0:0:0"] = { 142075, 1798107129 },
				["12363:60:0:0"] = { 141457, 1798183071 },
				["12359:50:0:0"] = { 2339, 1798183030 },
			}
			db.lowDays = { ["12363:60:0:0"] = { [D2] = 138031, [D3] = 141457 }, ["12363:0:0:0"] = { [D3] = 140000 } }
			db.marketHistory = {
				["12363:0:0:0"] = { days = { [D1] = 150000, [D2] = 139000 }, scans = 18, lastDay = D2, units = { [D2] = 40 } },
				["12363:60:0:0"] = { days = { [D2] = 140000, [D3] = 141000 }, scans = 39, lastDay = D3, units = { [D2] = 55, [D3] = 30 } },
			}
			db.houses = { neutral = { marketHistory = {
				["12363:0:0:0"] = { days = { [D1] = 1 }, scans = 1, lastDay = D1 },
				["12363:60:0:0"] = { days = { [D2] = 2 }, scans = 1, lastDay = D2 },
			} } }
			db.lastFinds = { at = now, list = { { pk = "12363:60:0:0", k = "flips|12363:60:0:0" } } }
		end

		it("merges duplicates: the newest values, histories by date without duplicates", function()
			Ben()
			local n = ns.MigratePriceKeys(db, true)
			-- 12363 in prices, lows, lowDays, marketHistory and the neutral house's marketHistory
			assert.equal(5, n.keys)
			assert.equal(5, n.merged)
			assert.equal(1, n.renamed) -- 12359:50 had no twin
			for _, t in ipairs({ db.prices, db.lows, db.lowDays, db.marketHistory, db.houses.neutral.marketHistory }) do
				assert.is_nil(t["12363:60:0:0"])
				assert.is_not_nil(t["12363:0:0:0"])
			end
			-- prices by day: the day in both keeps the entry whose newest day is later (equal: the kept one)
			assert.same({ [D1] = 166299, [D2] = 144795, [D3] = 148999 }, db.prices["12363:0:0:0"])
			assert.equal(900, db.prices["2078:18:0:0"][D3]) -- gear untouched
			-- the newer latest low
			assert.same({ 141457, 1798183071 }, db.lows["12363:0:0:0"])
			assert.same({ 2339, 1798183030 }, db.lows["12359:0:0:0"])
			-- the lowest of a day
			assert.same({ [D2] = 138031, [D3] = 140000 }, db.lowDays["12363:0:0:0"])
			local mh = db.marketHistory["12363:0:0:0"]
			assert.same({ [D1] = 150000, [D2] = 139000, [D3] = 141000 }, mh.days)
			assert.same({ [D2] = 55, [D3] = 30 }, mh.units)
			assert.equal(57, mh.scans)
			assert.equal(D3, mh.lastDay)
			assert.same({ [D1] = 1, [D2] = 2 }, db.houses.neutral.marketHistory["12363:0:0:0"].days)
			assert.equal("12363:0:0:0", db.lastFinds.list[1].pk)
			assert.equal("flips|12363:0:0:0", db.lastFinds.list[1].k)
		end)

		it("runs once", function()
			Ben()
			assert.is_not_nil(ns.MigratePriceKeys(db, true))
			assert.equal(ns.PRICE_KEYS_VERSION, db.priceKeys)
			db.lows["12363:60:0:0"] = { 1, now }
			assert.is_nil(ns.MigratePriceKeys(db))
			assert.is_not_nil(db.lows["12363:60:0:0"])
		end)

		it("runs at login before anything reads the prices", function()
			local saved
			ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua" }, function(e)
				e.VendorFloorDB = { lows = { ["12363:0:0:0"] = { 142075, now - 100 }, ["12363:60:0:0"] = { 141457, now - 50 } } }
				e.time = function() return now end
				saved = e
			end)
			env.items[CRYSTAL] = { name = "Arcane Crystal", ilvl = 60, classID = 7 }
			ns.test.Init()
			assert.same({ ["12363:0:0:0"] = { 141457, now - 50 } }, saved.VendorFloorDB.lows)
		end)
	end)

	describe("shared prices", function()
		it("are sent and received by item ID: older versions' messages find the merged key's item", function()
			db.peerShare = true
			ns.Comm.Reset()
			local B = ns.Comm.B36
			-- what an older version sends: item ID, median, low (no price key on the wire)
			for _, who in ipairs({ "Ann-Forever", "Bob-Forever", "Cid-Forever" }) do
				ns.Comm.OnMessage("1P" .. B(today) .. " " .. B(CRYSTAL) .. "," .. B(150000) .. "," .. B(140000), who)
			end
			local med = ns.PeerPrice(CRYSTAL)
			assert.equal(150000, med)
			local _, usual = (VendorFloorAPI or env.VendorFloorAPI).GetPrice(CRYSTAL)
			assert.equal(150000, usual)
		end)
	end)

	describe("the craft product", function()
		local function Lows(id, values)
			local t = {}
			for i, v in ipairs(values) do t[today - #values + i] = v end
			db.lowDays = db.lowDays or {}
			db.lowDays[ns.PlainKey(id)] = t
		end

		it("ignores a troll listing below half the market value and takes the next listing", function()
			Lows(ARCANITE, { 250000, 255000, 248000, 252000 })
			-- someone lists one bar at 2g; the next listings are normal
			ns.RecordListing(ARCANITE, { { 20000, 1 }, { 249000, 4 }, { 251000, 10 } })
			local gross, net, route, src, _, info = ns.CraftPrice.Product(ARCANITE)
			assert.equal("ah", route)
			assert.equal(249000, gross)
			assert.equal(249000 * 0.95, net)
			assert.equal("listing", src)
			assert.equal(20000, info.ignored)
			-- in the breakdown
			local r = ns.CraftPrice.Recipe({ { THORIUM, 1 } }, ARCANITE, 1)
			local lines = {}
			ns.CraftPrice.AddBreakdown({ AddLine = function(_, t) lines[#lines + 1] = t end,
				AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. " " .. b end }, r)
			local found = false
			for _, l in ipairs(lines) do if l:find("Ignored: a listing at", 1, true) then found = true end end
			assert.is_true(found)
		end)

		it("without the next listings, a troll low gives the market value", function()
			Lows(ARCANITE, { 250000, 255000, 248000 })
			ns.NoteLowest(ARCANITE, 20000) -- a browse result: the cheapest price only
			local gross, _, _, src, _, info = ns.CraftPrice.Product(ARCANITE)
			assert.equal(250000, gross)
			assert.equal("robust", src)
			assert.equal(20000, info.ignored)
		end)

		it("is valued at the merchant price when the auction house brings no more after cut and deposit", function()
			-- Arcanite Bar's merchant price 40s; listed at 42s: 10 % above is 44s
			Lows(ARCANITE, { 4300, 4200, 4250 })
			ns.RecordListing(ARCANITE, { { 4200, 20 }, { 4300, 5 } })
			local gross, net, route, src, _, info = ns.CraftPrice.Product(ARCANITE)
			assert.equal("vendor", route)
			assert.equal(4000, gross)
			assert.equal(4000, net)
			assert.equal("vendor", src)
			assert.equal(4200, info.ahValue)
			local r = ns.CraftPrice.Recipe({ { THORIUM, 1 } }, ARCANITE, 1)
			local lines = {}
			ns.CraftPrice.AddBreakdown({ AddLine = function(_, t) lines[#lines + 1] = t end,
				AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. " " .. b end }, r)
			local found = false
			for _, l in ipairs(lines) do if l:find("no more than a merchant pays", 1, true) then found = true end end
			assert.is_true(found)
			-- well above the vendor level: the auction house
			db.lowDays = nil
			ns.RecordListing(ARCANITE, { { 9000, 20 } })
			assert.equal("ah", select(3, ns.CraftPrice.Product(ARCANITE)))
		end)

		it("a reagent passes over a lone unit far below the market value, never a stack", function()
			Lows(CRYSTAL, { 140000, 142000, 141000 })
			ns.RecordListing(CRYSTAL, { { 50000, 1 }, { 139000, 6 } })
			local unit, src, _, skipped = ns.CraftPrice.Reagent(CRYSTAL)
			assert.equal(139000, unit)
			assert.equal("listing", src)
			assert.equal(50000, skipped)
			-- a stack at that price is real supply: you do buy the cheap one
			ns.RecordListing(CRYSTAL, { { 50000, 5 }, { 139000, 6 } })
			unit, _, _, skipped = ns.CraftPrice.Reagent(CRYSTAL)
			assert.equal(50000, unit)
			assert.is_nil(skipped)
			-- a cheap listing above half the market value is simply the price
			ns.RecordListing(CRYSTAL, { { 90000, 1 }, { 139000, 6 } })
			assert.equal(90000, (ns.CraftPrice.Reagent(CRYSTAL)))
		end)
	end)

	it("the Sell side and the craft product use the one shared helper", function()
		local calls = {}
		local real = ns.RobustPrice
		ns.RobustPrice = function(id, o)
			calls[#calls + 1] = id
			return real(id, o)
		end
		assert.equal(ns.Robust.Value, ns.SellMarket.Robust)
		assert.equal(ns.Robust.Plausible, ns.SellMarket.PlausibleLow)
		assert.equal(ns.Robust.VendorLimit, ns.SellMarket.VendorLimit)
		ns.RecordListing(ARCANITE, { { 250000, 3 } })
		ns.CraftPrice.Product(ARCANITE)
		assert.equal(ARCANITE, calls[1])
		ns.SellPlan({ id = ARCANITE, key = "x", count = 1, commodity = true })
		assert.equal(ARCANITE, calls[2])
		-- the same answer for the same item
		local v1 = real(ARCANITE)
		assert.equal(250000, v1)
	end)

	it("keeps the next listings of a read with the cheapest price, never the own ones", function()
		ns.RecordListing(CRYSTAL, { { 100, 2, true }, { 150, 1 }, { 150, 2 }, { 170, 4 }, { 160, 1 }, { 180, 1 }, { 190, 1 } })
		local low, _, ladder = ns.Lowest(CRYSTAL)
		assert.equal(150, low)
		assert.same({ 150, 3, 160, 1, 170, 4, 180, 1 }, ladder)
		-- a browse reading with the same cheapest price keeps it, another price drops it
		ns.NoteLowest(CRYSTAL, 150)
		assert.is_not_nil(select(3, ns.Lowest(CRYSTAL)))
		ns.NoteLowest(CRYSTAL, 140)
		assert.is_nil(select(3, ns.Lowest(CRYSTAL)))
	end)
end)
