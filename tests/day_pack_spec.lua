local wow = require("tests.helpers.wow")

-- The price history by day as packed strings (DayPack.lua): nothing may be lost or changed, in no form and at no moment.
describe("packed price history", function()
	local DAY = 20820
	local ns, env, Days, db, timers, clock, slow

	local function Copy(t)
		if type(t) ~= "table" then return t end
		local out = {}
		for k, v in pairs(t) do out[k] = Copy(v) end
		return out
	end

	local function Start(saved)
		timers, clock, slow = {}, 0, 0
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "BuyKit.lua", "History.lua" }, function(e)
			e.VendorFloorDB = saved
			e.time = function() return DAY * 86400 + 3600 end
			e.UnitFactionGroup = function() return "Horde" end
			e.InCombatLockdown = function() return env and env.combat or false end
			e.debugprofilestop = function() clock = clock + slow return clock end
			e.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end, NewTicker = function() return {} end }
		end)
		ns.test.Init()
		Days, db, timers = ns.Days, ns.db, {}
	end

	-- Runs the timers, at most n of them; returns how many ran.
	local function Run(n)
		local ran = 0
		while timers[1] and ran < (n or 10000) do
			table.remove(timers, 1)()
			ran = ran + 1
		end
		return ran
	end

	-- What the game does at logout and login.
	local function Reload()
		ns.test.handlers.PLAYER_LOGOUT()
		Days.Save()
		local saved = Copy(env.VendorFloorDB)
		Start(Copy(saved))
		return saved -- the file
	end

	local function Market(from, n, price)
		local e = { days = {}, units = {}, scans = n * 3, lastDay = from + n - 1 }
		for d = from, from + n - 1 do e.days[d], e.units[d] = price + d % 7, 5 + d % 3 end
		return e
	end

	local function Data(items)
		local t = { lowDays = {}, prices = {}, marketHistory = {} }
		for i = 1, items do
			local pk = i .. ":0:0:0"
			t.lowDays[pk], t.prices[pk] = {}, {}
			for d = DAY - i % 10, DAY do t.lowDays[pk][d] = i * 37 + d % 5 end
			for d = DAY - i % 13, DAY, 2 do t.prices[pk][d] = i * i * 91 + d % 11 + 1 end
			if next(t.prices[pk]) == nil then t.prices[pk][DAY] = 5 end
			t.marketHistory[pk] = Market(DAY - i % 15, i % 15 + 1, i * 53 + 1)
		end
		return t
	end

	local function SameDays(want, have, what)
		if want == nil then return assert.is_nil(have, what) end
		local n = 0
		for d, v in pairs(want) do
			assert.equal(v, Days.Get(have, d), what)
			n = n + 1
		end
		for d, v in Days.Each(have) do
			assert.equal(want[d], v, what)
			n = n - 1
		end
		assert.equal(0, n, what)
	end

	local function Same(want, have)
		for _, f in ipairs({ "lowDays", "prices" }) do
			for pk, h in pairs(want[f]) do SameDays(h, have[f][pk], f .. " " .. pk) end
			for pk in pairs(have[f]) do assert.is_truthy(want[f][pk], pk) end
		end
		for pk, e in pairs(want.marketHistory) do
			local p = have.marketHistory[pk]
			SameDays(e.days, p.days, pk)
			SameDays(e.units, p.units, pk)
			assert.equal(e.scans, p.scans)
			assert.equal(e.lastDay, p.lastDay)
		end
		for pk in pairs(have.marketHistory) do assert.is_truthy(want.marketHistory[pk], pk) end
	end

	-- Entries by form: tables, strings.
	local function Forms(t)
		local tables, strings = 0, 0
		local function Count(h)
			if type(h) == "table" then tables = tables + 1 elseif type(h) == "string" then strings = strings + 1 end
		end
		for _, f in ipairs({ "lowDays", "prices" }) do for _, h in pairs(t[f] or {}) do Count(h) end end
		for _, e in pairs(t.marketHistory or {}) do
			Count(e.days)
			Count(e.units)
		end
		return tables, strings
	end

	before_each(function() Start({}) end)

	it("packs and unpacks every width exactly, and keeps what does not fit as it is", function()
		for _, top in ipairs({ 1, 56, 57, 3248, 3249, 185192, 185193, 10556000, 10556001, 601692056, 601692057, 99999999999 }) do
			local t = { [DAY - 20] = top, [DAY - 3] = 1, [DAY] = math.max(top - 1, 1) }
			local s = Days.Pack(t)
			assert.is_string(s)
			assert.is_nil(s:find("[\"\\|!%c\128-\255]"))
			assert.same(t, Days.Unpack(s))
			SameDays(t, s)
			local day, v = Days.Newest(s)
			assert.equal(DAY, day)
			assert.equal(t[DAY], v)
			assert.is_nil(Days.Get(s, DAY - 1))
			assert.is_nil(Days.Get(s, DAY + 1))
			assert.is_nil(Days.Get(s, DAY - 21))
		end
		for _, t in ipairs({ {}, { [DAY] = 1.5 }, { [DAY] = 0 }, { [DAY] = -1 }, { [DAY] = "5" }, { x = 5 }, { [DAY + 0.5] = 5 },
			{ [DAY] = 1e15 }, { [DAY] = math.huge }, { [1] = 5, [DAY] = 5 }, { [DAY] = true } }) do
			assert.is_nil(Days.Pack(t))
		end
	end)

	it("writes, trims and keeps days the same way in both forms", function()
		db.dayPack = 1
		math.randomseed(5)
		for _ = 1, 60 do
			local plain, packed = {}, nil
			for d = DAY - 90, DAY do
				for _ = 1, math.random(0, 3) do
					local v, at = math.random(1, 9) * 10 ^ math.random(0, 9), d - (math.random(9) == 1 and 2 or 0)
					local from = math.random(2) == 1 and d - 13 or nil
					if from and plain[at] == nil then for x in pairs(plain) do if x < from then plain[x] = nil end end end
					plain[at] = v
					packed = Days.Set(packed, at, v, from)
				end
				if math.random(4) == 1 then
					local _, less = Days.Keep(plain, 9)
					local less2
					if packed then packed, less2 = Days.Keep(packed, 9) end
					if packed then assert.equal(less, less2) end
				end
				if math.random(6) == 1 then
					packed = Days.Since(packed, d - 20, d - 1)
					if not Days.Since(plain, d - 20, d - 1) then assert.is_nil(packed) end
				end
				if packed then
					SameDays(plain, packed)
					if d - (Days.Each(packed)(packed) or d) < 56 then assert.is_string(packed) end
				end
			end
		end
	end)

	it("packs everything once, of both auction houses, in slices, and then writes packed", function()
		local want, other = Data(300), Data(90)
		local saved = Copy(want)
		saved.houses = { neutral = Copy(other) }
		Start(saved)
		slow = 3 -- a look at the clock: two batches a slice
		Days.Resume()
		assert.is_true(Run() > 50)
		assert.equal(1, db.dayPack)
		assert.equal(0, (Forms(db)))
		assert.equal(0, (Forms(db.houses.neutral)))
		Same(want, db)
		Same(other, db.houses.neutral)
		Days.Resume() -- once
		assert.equal(0, #timers)
		ns.StorePrice("9999:0:0:0", 120)
		ns.StoreLow("9999:0:0:0", 100)
		ns.StoreLow("9999:0:0:0", 90)
		ns.StoreLow("9999:0:0:0", 95)
		ns.Market:RecordObservation(db, "9999:0:0:0", 110, nil, 7)
		assert.is_string(db.lowDays["9999:0:0:0"])
		assert.equal(90, Days.Get(db.lowDays["9999:0:0:0"], DAY))
		assert.equal(120, (ns.MarketValue("9999:0:0:0")))
		assert.equal(110, Days.Get(db.marketHistory["9999:0:0:0"].days, DAY))
		assert.equal(7, Days.Get(db.marketHistory["9999:0:0:0"].units, DAY))
	end)

	it("may stop anywhere: mixed forms are read, saved and finished after the next login", function()
		local want, other = Data(200), Data(60)
		local saved = Copy(want)
		saved.houses = { neutral = Copy(other) }
		Start(saved)
		for _ = 1, 4 do
			slow = 5
			Days.Resume()
			Run(20)
			local tables, strings = Forms(db)
			assert.is_true(tables > 0 and strings > 0)
			assert.is_nil(db.dayPack)
			Same(want, db)
			Same(other, db.houses.neutral)
			Reload()
			Same(want, db)
			Same(other, db.houses.neutral)
		end
		Days.Resume()
		Run()
		assert.equal(1, db.dayPack)
		Same(want, db)
	end)

	it("goes on with the right tables when the auction house is changed or entries come and go under way", function()
		local want, other = Data(150), Data(80)
		local saved = Copy(want)
		saved.houses = { neutral = Copy(other) }
		Start(saved)
		slow = 5
		Days.Resume()
		Run(7)
		ns.SwitchHouse("neutral")
		for i = 1, 150 do -- new entries reorder the table, others go
			local pk = (5000 + i) .. ":0:0:0"
			ns.StoreLow(pk, i)
			other.lowDays[pk] = { [DAY] = i }
			if i <= 40 then db.lowDays[i .. ":0:0:0"], other.lowDays[i .. ":0:0:0"] = nil, nil end
			Run(1)
		end
		Run()
		assert.equal(1, db.dayPack)
		assert.equal(0, (Forms(db)))
		assert.equal(0, (Forms(db.houses.faction)))
		Same(other, db)
		Same(want, db.houses.faction)
		ns.SwitchHouse("faction")
		Same(want, db)
	end)

	it("waits in combat and while a scan or a purchase runs", function()
		Start(Copy(Data(50)))
		env.combat = true
		Days.Resume()
		Run(5)
		assert.equal(0, select(2, Forms(db)))
		env.combat = false
		ns.ahOpen = true
		ns.scan.active = true
		Run(5)
		assert.equal(0, select(2, Forms(db)))
		ns.scan.active = false
		ns.buy.state = "quoting"
		Run(5)
		assert.equal(0, select(2, Forms(db)))
		ns.buy.state = nil
		ns.ahOpen = false
		Run()
		assert.equal(1, db.dayPack)
	end)

	it("goes back with /vf history unpack, also over a reload, and stays there until /vf history pack", function()
		local want, other = Data(200), Data(70)
		local saved = Copy(want)
		saved.houses = { neutral = Copy(other) }
		Start(saved)
		Days.Resume()
		Run()
		assert.equal(1, db.dayPack)
		slow = 5
		env.SlashCmdList.VENDORFLOOR("history unpack")
		Run(10)
		assert.equal("unpack", db.dayPack)
		Reload()
		Days.Resume()
		Run()
		assert.equal("off", db.dayPack)
		assert.equal(0, select(2, Forms(db)))
		assert.equal(0, select(2, Forms(db.houses.neutral)))
		Same(want, db)
		Same(other, db.houses.neutral)
		ns.StoreLow("9999:0:0:0", 100)
		assert.is_table(db.lowDays["9999:0:0:0"])
		want.lowDays["9999:0:0:0"] = { [DAY] = 100 }
		local file = Reload() -- exactly what the older version knows
		assert.is_nil(file.dayBundle)
		assert.same(want.lowDays, file.lowDays)
		assert.same(want.prices, file.prices)
		assert.same(want.marketHistory, file.marketHistory)
		Days.Resume()
		assert.equal(0, #timers)
		env.SlashCmdList.VENDORFLOOR("history pack")
		Run()
		assert.equal(1, db.dayPack)
		assert.equal(0, (Forms(db)))
		Same(want, db)
	end)

	it("saves the packed days in a few long strings (262,144 constants a file) and takes them apart again", function()
		local want = Data(900)
		want.lowDays["77:0:0:0"] = { [DAY] = 1.5 } -- stays a table, in the file too
		Start(Copy(want))
		Days.Resume()
		Run()
		Same(want, db)
		local file = Reload()
		assert.equal(0, select(2, Forms(file)))
		assert.same({ ["77:0:0:0"] = { [DAY] = 1.5 } }, file.lowDays)
		assert.equal(3, #file.dayBundle.faction.lowDays)
		assert.is_nil(db.dayBundle)
		Same(want, db)
	end)

	it("loses nothing when an older version ran in between without unpacking", function()
		local want = Data(100)
		Start(Copy(want))
		Days.Resume()
		Run()
		local file = Reload()
		-- the older version starts with an empty history and writes plain days
		file.lowDays["5:0:0:0"] = { [DAY] = 1 }
		file.prices["5000:0:0:0"] = { [DAY] = 44 }
		file.marketHistory["5:0:0:0"] = { days = { [DAY] = 2 }, units = { [DAY] = 900 }, scans = 1, lastDay = DAY }
		want.lowDays["5:0:0:0"][DAY] = 1
		want.prices["5000:0:0:0"] = { [DAY] = 44 }
		local e = want.marketHistory["5:0:0:0"]
		e.days[DAY], e.units[DAY], e.scans = 2, 900, e.scans + 1
		Start(file)
		Same(want, db)
	end)

	it("keeps a bundle that was not taken apart", function()
		local want = Data(30)
		Start(Copy(want))
		Days.Resume()
		Run()
		Days.Save()
		ns.StoreLow("9999:0:0:0", 100) -- written after it
		Days.Save()
		Days.Load()
		want.lowDays["9999:0:0:0"] = { [DAY] = 100 }
		Same(want, db)
	end)

	it("prunes packed days like plain ones", function()
		local old = { lowDays = {}, prices = {}, marketHistory = {} }
		for i = 1, 60 do
			local pk = i .. ":0:0:0"
			old.lowDays[pk], old.prices[pk] = {}, {}
			for d = DAY - 40 + i % 30, DAY - i % 25 do old.lowDays[pk][d], old.prices[pk][d] = i, i + 1 end
			old.marketHistory[pk] = Market(DAY - 50 + i % 30, 20 + i % 15, i)
		end
		Start({})
		local plain, packed = Copy(old), Copy(old)
		plain.marketSettings, packed.marketSettings = { retentionDays = 21 }, { retentionDays = 21 }
		for _, f in ipairs({ "lowDays", "prices" }) do for pk, h in pairs(packed[f]) do packed[f][pk] = Days.Pack(h) or h end end
		for _, e in pairs(packed.marketHistory) do e.days, e.units = Days.Pack(e.days), Days.Pack(e.units) end
		for _, t in ipairs({ plain, packed }) do
			ns.SetDB(t)
			ns.PruneDB()
			ns.Market:Prune(t)
		end
		assert.is_true(next(plain.lowDays) ~= nil and next(plain.marketHistory) ~= nil)
		Same(plain, packed)
	end)

	it("gives every reader the same answer from both forms", function()
		local want = Data(40)
		Start(Copy(want))
		local function Answers()
			local out = {}
			for i = 1, 40 do
				local pk = i .. ":0:0:0"
				out[#out + 1] = { { ns.Robust.Value(pk) }, { ns.MarketValue(pk) }, ns.Market:GetStats(db, pk), { ns.Market:ListedPerDay(db, pk) }, { ns.History.Series(i) } }
			end
			return out
		end
		local before = Answers()
		Days.Resume()
		Run()
		assert.equal(1, db.dayPack)
		assert.same(before, Answers())
	end)

	it("merges doubled price keys in any form", function()
		Start({})
		db.dayPack = 1
		local a, b = { [DAY - 1] = 5, [DAY] = 9 }, { [DAY - 2] = 7, [DAY] = 4 }
		local merged = ns.dayMerge.lowDays(Days.Pack(a), Copy(b))
		SameDays({ [DAY - 2] = 7, [DAY - 1] = 5, [DAY] = 4 }, merged)
		assert.is_string(merged)
	end)
end)
