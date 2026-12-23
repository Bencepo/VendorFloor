local wow = require("tests.helpers.wow")

-- Auctionator history import (#97): its days into VendorFloor's own Market Flips history, read only.
describe("Auctionator history import (#97)", function()
	local ns, env, db, atr, timers
	local DAY0 = 18262 * 86400 -- Auctionator's day 0 (1 Jan 2020, here at UTC midnight)
	local today -- VendorFloor's day number of today

	-- Auctionator's database: per item h (highest low), l (lowest low, when below h), a (available).
	local function entry(rows)
		local e = { h = {}, l = {}, a = {}, m = 0 }
		for vfDay, r in pairs(rows) do
			local day = tostring(vfDay - 18262)
			e.h[day] = r[2] or r[1]
			if r[2] then e.l[day] = r[1] end
			e.a[day] = r[3]
		end
		return e
	end

	local function deepcopy(t)
		if type(t) ~= "table" then return t end
		local c = {}
		for k, v in pairs(t) do c[k] = deepcopy(v) end
		return c
	end

	before_each(function()
		atr, timers = {}, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			-- Auctionator's own GetPriceHistory (Source/Database/Mixin.lua), newest day first
			local base = { db = atr }
			function base:GetPriceHistory(key)
				local it = self.db[key]
				if not it then return {} end
				local out, days = {}, {}
				for d in pairs(it.h) do days[#days + 1] = d end
				table.sort(days, function(a, b) return b < a end)
				for _, d in ipairs(days) do
					out[#out + 1] = { rawDay = d, minSeen = it.l[d] or it.h[d], maxSeen = it.h[d], available = it.a and it.a[d] }
				end
				return out
			end
			e.Auctionator = { Database = base, Constants = { SCAN_DAY_0 = DAY0 }, State = { CurrentRealm = "Testrealm" } }
			e.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
		end)
		ns.test.Init()
		db = ns.db
		today = math.floor(os.time() / 86400)
		env.items[100] = { name = "Silk Cloth", classID = 7 }
		env.items[200] = { name = "Sword", classID = 2 }
	end)

	local function run()
		local done
		local ok, why = ns.ImportAuctionator(function(items, days) done = { items, days } end)
		while #timers > 0 do table.remove(timers, 1)() end
		return ok, why, done
	end

	it("copies daily lows and listed amounts into the price history", function()
		atr["100"] = entry({ [today - 2] = { 900, 1000, 40 }, [today - 1] = { 1100, nil, 55 }, [today] = { 950, 1200, 60 } })
		local ok, _, done = run()
		assert.is_true(ok)
		assert.same({ 1, 3 }, done)
		local e = db.marketHistory[ns.PlainKey(100)]
		assert.same({ [today - 2] = 900, [today - 1] = 1100, [today] = 950 }, e.days)
		assert.same({ [today - 2] = 40, [today - 1] = 55, [today] = 60 }, e.units)
		assert.equal(3, e.scans)
		assert.equal(today, e.lastDay)
		assert.is_true(db.marketDays[today - 2])
		-- 3 days: ready as a flip history of VendorFloor's own
		local st = ns.Market:GetStats(db, ns.PlainKey(100))
		assert.is_true(st.ready)
		assert.equal(950, st.marketValue)
		assert.equal(1, db.atrImport.items)
		assert.equal(3, db.atrImport.days)
		assert.equal("Testrealm", db.atrImport.realm)
	end)

	it("keeps VendorFloor's own reading of a day both have", function()
		ns.Market:RecordObservation(db, ns.PlainKey(100), 1500, today * 86400 + 100, 9)
		atr["100"] = entry({ [today - 1] = { 900, nil, 40 }, [today] = { 950, nil, 60 } })
		run()
		local e = db.marketHistory[ns.PlainKey(100)]
		assert.equal(1500, e.days[today])
		assert.equal(9, e.units[today])
		assert.equal(900, e.days[today - 1])
		assert.equal(2, e.scans) -- 1 own reading, 1 imported day
		-- a second import adds nothing
		local _, _, done = run()
		assert.same({ 0, 0 }, done)
		assert.equal(2, e.scans)
	end)

	it("skips gear, pets, other keys and days past the history's retention", function()
		atr["200"] = entry({ [today] = { 5000 } })
		atr["g:200:60"] = entry({ [today] = { 5000 } })
		atr["p:42"] = entry({ [today] = { 5000 } })
		atr["100"] = entry({ [today - 40] = { 700 }, [today] = { 800 } })
		run()
		assert.is_nil(db.marketHistory[ns.PlainKey(200)])
		assert.same({ [today] = 800 }, db.marketHistory[ns.PlainKey(100)].days)
		assert.equal(1, db.atrImport.items)
	end)

	it("writes nothing into Auctionator's data", function()
		atr["100"] = entry({ [today - 1] = { 900, 1000, 40 }, [today] = { 950, nil, 60 } })
		local before = deepcopy(atr)
		run()
		assert.same(before, atr)
	end)

	it("goes into your faction house's history while the neutral one is loaded (#63)", function()
		ns.SwitchHouse("neutral")
		atr["100"] = entry({ [today] = { 800 } })
		run()
		assert.is_nil(db.marketHistory[ns.PlainKey(100)])
		assert.equal(800, db.houses.faction.marketHistory[ns.PlainKey(100)].days[today])
		ns.SwitchHouse("faction")
		assert.equal(800, db.marketHistory[ns.PlainKey(100)].days[today])
	end)

	it("runs over several frames for a large database, one import at a time", function()
		for id = 1001, 1900 do
			env.items[id] = { name = "Item " .. id, classID = 7 }
			atr[tostring(id)] = entry({ [today] = { id } })
		end
		assert.is_true(ns.ImportAuctionator())
		assert.equal(1, #timers) -- the rest waits for the next frame
		assert.is_true(ns.ImportingAuctionator())
		assert.same({ false, "running" }, { ns.ImportAuctionator() })
		while #timers > 0 do table.remove(timers, 1)() end
		assert.is_false(ns.ImportingAuctionator())
		assert.equal(900, db.atrImport.items)
	end)

	it("does not start without Auctionator or with Market Flips off", function()
		db.marketSettings.enabled = false
		assert.same({ false, "off" }, { ns.ImportAuctionator() })
		db.marketSettings.enabled = true
		env.Auctionator = nil
		assert.is_false(ns.CanImportAuctionator())
		assert.same({ false, "none" }, { ns.ImportAuctionator() })
		assert.is_nil(db.atrImport)
	end)
end)
