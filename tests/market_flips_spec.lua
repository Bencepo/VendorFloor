local wow = require("tests.helpers.wow")

local DAY = 86400
local NOW = 20000 * DAY + 3600 -- a fixed day, an hour after midnight UTC

-- Market Flips: price history, market value and the flip check (MarketHistory.lua).
describe("Market Flips history", function()
	local ns, M, db

	before_each(function()
		ns = wow.Load("VendorFloor", { "MarketHistory.lua" })
		M = ns.Market
		db = {}
		M:EnsureDB(db)
		db.marketSettings.minDays = 3 -- the other rules; the minimum days has tests of its own
	end)

	-- one reading per day, `days` days ending today
	local function record(key, prices)
		for i, p in ipairs(prices) do M:RecordObservation(db, key, p, NOW - (#prices - i) * DAY) end
	end

	it("is not ready with fewer than 3 days", function()
		record("1:0:0:0", { 10000, 10000 })
		local st = M:GetStats(db, "1:0:0:0", NOW)
		assert.is_false(st.ready)
		assert.equal(2, st.days)
		assert.is_true(st.neededDays > 0)
		local r = M:EvaluateFlip(db, "1:0:0:0", 1000, NOW)
		assert.is_false(r.ready)
		assert.is_nil(r.qualifying)
	end)

	it("needs 3 readings too, not just 3 days", function()
		db.marketHistory.x = { days = { [20000] = 100, [19999] = 100, [19998] = 100 }, scans = 2, lastDay = 20000 }
		local st = M:GetStats(db, "x", NOW)
		assert.is_false(st.ready)
		assert.equal(1, st.neededScans)
	end)

	it("knows nothing of an unknown item", function()
		local st = M:GetStats(db, "nothing", NOW)
		assert.is_false(st.ready)
		assert.equal(3, st.neededDays)
	end)

	it("with 3 days is ready, with market value and net profit after the 5% cut", function()
		record("1:0:0:0", { 10000, 12000, 11000 })
		local st = M:GetStats(db, "1:0:0:0", NOW)
		assert.is_true(st.ready)
		assert.equal(11000, st.marketValue)
		assert.equal("Low", st.confidence)
		local r = M:EvaluateFlip(db, "1:0:0:0", 4000, NOW)
		assert.is_true(r.ready)
		assert.equal(6450, r.netProfit)
		assert.equal(10450, r.netValue)
		assert.is_true(r.qualifying) -- 63.6% below, 64s 50c net
	end)

	it("applies minimum discount and minimum net profit", function()
		record("1:0:0:0", { 10000, 10000, 10000 })
		-- 20% below: under the default 30%
		assert.is_false(M:EvaluateFlip(db, "1:0:0:0", 8000, NOW).qualifying)
		db.marketSettings.minDiscountPct, db.marketSettings.minNetProfit = 15, 1000
		assert.is_true(M:EvaluateFlip(db, "1:0:0:0", 8000, NOW).qualifying) -- 15s net
		db.marketSettings.minNetProfit = 2000
		assert.is_false(M:EvaluateFlip(db, "1:0:0:0", 8000, NOW).qualifying) -- 15s < 20s
	end)

	it("keeps the lowest reading of a day and counts every reading", function()
		M:RecordObservation(db, "k", 500, NOW)
		M:RecordObservation(db, "k", 300, NOW + 60)
		M:RecordObservation(db, "k", 900, NOW + 120)
		local e = db.marketHistory.k
		assert.equal(300, e.days[20000])
		assert.equal(3, e.scans)
	end)

	it("outlier prices do not corrupt the median market value", function()
		record("1:0:0:0", { 10000, 10200, 9900, 9800, 10100, 999999999, 1 })
		local st = M:GetStats(db, "1:0:0:0", NOW)
		assert.is_true(st.ready)
		assert.equal(10000, st.marketValue)
		-- and within a listing, a single absurd auction does not move the day's value
		M:RecordListings(db, "2:0:0:0", { { 100, 5 }, { 110, 1 }, { 120, 1 }, { 5000000, 1 } }, NOW)
		assert.equal(115, db.marketHistory["2:0:0:0"].days[20000])
	end)

	it("leaves own auctions out of a listing", function()
		M:RecordListings(db, "3:0:0:0", { { 50, 1, true }, { 200, 1 }, { 220, 1 }, { 240, 1 } }, NOW)
		assert.equal(220, db.marketHistory["3:0:0:0"].days[20000])
		M:RecordListings(db, "4:0:0:0", { { 50, 1, true } }, NOW)
		assert.is_nil(db.marketHistory["4:0:0:0"])
	end)

	it("uses only the last 14 days for the market value", function()
		local prices = {}
		for i = 1, 20 do prices[i] = i <= 6 and 99999 or 1000 end -- the old days were expensive
		record("1:0:0:0", prices)
		assert.equal(1000, M:GetStats(db, "1:0:0:0", NOW).marketValue)
	end)

	it("uses the market value window from the settings (7 to 14 days)", function()
		local prices = {}
		for i = 1, 14 do prices[i] = i <= 7 and 5000 or 1000 end -- prices fell a week ago
		record("1:0:0:0", prices)
		local st = M:GetStats(db, "1:0:0:0", NOW)
		assert.equal(14, st.days)
		db.marketSettings.windowDays = 7
		st = M:GetStats(db, "1:0:0:0", NOW)
		assert.equal(1000, st.marketValue)
		assert.equal(7, st.days)
		assert.equal(7, M:HistoryDays(db, NOW))
		db.marketSettings.windowDays = 2
		assert.equal(7, M:WindowDays(db))
		db.marketSettings.windowDays = 99
		assert.equal(14, M:WindowDays(db))
	end)

	it("Prune removes entries and days older than the retention", function()
		record("old", { 100, 100, 100 })
		M:RecordObservation(db, "mixed", 100, NOW - 30 * DAY)
		M:RecordObservation(db, "mixed", 200, NOW)
		db.marketHistory.old.lastDay = 20000 - 22
		db.marketHistory.junk = "not a table"
		M:Prune(db, NOW)
		assert.is_nil(db.marketHistory.old)
		assert.is_nil(db.marketHistory.junk)
		assert.is_nil(db.marketHistory.mixed.days[20000 - 30])
		assert.equal(200, db.marketHistory.mixed.days[20000])
		assert.is_nil(db.marketDays[20000 - 30])
		assert.is_true(db.marketDays[20000])
	end)

	it("Prune keeps entries within a shorter retention, never below 3 days", function()
		db.marketSettings.retentionDays = 1
		record("k", { 100, 100, 100 })
		M:Prune(db, NOW)
		assert.is_not_nil(db.marketHistory.k.days[20000 - 2])
	end)

	it("ignores secret and invalid values", function()
		ns = wow.Load("VendorFloor", { "MarketHistory.lua" }, function(e)
			e.issecretvalue = function(v) return v == "secret" or v == 777 end
		end)
		M = ns.Market
		M:RecordObservation(db, "secret", 100, NOW)
		M:RecordObservation(db, "k", 777, NOW)
		M:RecordObservation(db, "k", -5, NOW)
		M:RecordObservation(db, "k", "100", NOW)
		M:RecordObservation(db, nil, 100, NOW)
		assert.is_nil(next(db.marketHistory))
		assert.is_nil(M:EvaluateFlip(db, "k", 777, NOW))
	end)

	it("counts the days of history for the empty tab", function()
		assert.equal(0, M:HistoryDays(db, NOW))
		record("a", { 1, 1 })
		M:RecordObservation(db, "b", 1, NOW)
		assert.equal(2, M:HistoryDays(db, NOW))
	end)

	it("Reset clears the history", function()
		record("a", { 1, 1, 1 })
		M:Reset(db)
		assert.is_nil(next(db.marketHistory))
		assert.equal(0, M:HistoryDays(db, NOW))
	end)

	it("starts once from the daily prices kept before 1.2", function()
		db.prices = { ["9:0:0:0"] = { [19998] = 100, [19999] = 120, [20000] = 110 } }
		M:SeedFromPrices(db)
		local st = M:GetStats(db, "9:0:0:0", NOW)
		assert.is_true(st.ready)
		assert.equal(110, st.marketValue)
		db.prices["9:0:0:0"][20000] = 1
		db.marketHistory = {}
		M:SeedFromPrices(db) -- only once
		assert.is_nil(next(db.marketHistory))
	end)

	it("repairs broken settings", function()
		local d = { marketSettings = { minDiscountPct = "x", showTooltip = false } }
		M:EnsureDB(d)
		assert.equal(30, d.marketSettings.minDiscountPct)
		assert.equal(5000, d.marketSettings.minNetProfit)
		assert.equal(21, d.marketSettings.retentionDays)
		assert.is_false(d.marketSettings.showTooltip)
		assert.is_nil(M:EnsureDB(nil))
	end)

	it("rejects NaN, infinity, and sub-half-copper prices without mutating history or marketDays", function()
		local nan = 0 / 0
		M:RecordObservation(db, "k", nan, NOW)
		M:RecordObservation(db, "k", math.huge, NOW)
		M:RecordObservation(db, "k", -math.huge, NOW)
		M:RecordObservation(db, "k", 0.2, NOW)
		M:RecordListings(db, "k", { { nan, 1 }, { math.huge, 1 }, { 0.2, 5 } }, NOW)
		assert.is_nil(next(db.marketHistory))
		assert.is_nil(next(db.marketDays))

		db.prices = { ["8:0:0:0"] = { [20000] = 0.2, [19999] = nan, [19998] = math.huge } }
		M:SeedFromPrices(db)
		assert.is_nil(db.marketHistory["8:0:0:0"])
		assert.is_nil(next(db.marketDays))
	end)

	it("aligns GetStats to strictly 14 days matching HistoryDays", function()
		-- day nowDay - 14 is outside the 14-day window (nowDay - 13 .. nowDay)
		M:RecordObservation(db, "edge", 99999, NOW - 14 * DAY)
		M:RecordObservation(db, "edge", 1000, NOW - 2 * DAY)
		M:RecordObservation(db, "edge", 1000, NOW - 1 * DAY)
		M:RecordObservation(db, "edge", 1000, NOW)
		local st = M:GetStats(db, "edge", NOW)
		assert.is_true(st.ready)
		assert.equal(3, st.days)
		assert.equal(1000, st.marketValue)
		assert.equal(3, M:HistoryDays(db, NOW))
	end)

	it("JudgeFlipFast matches JudgeFlip and aligns netProfit with netValue", function()
		record("1:0:0:0", { 10001, 10001, 10001 })
		local st = M:GetStats(db, "1:0:0:0", NOW)
		local q, nv, np, disc = M:JudgeFlipFast(db, st, 4000.5)
		local full = M:JudgeFlip(db, st, 4000.5)
		assert.equal(full.qualifying, q)
		assert.equal(full.netValue, nv)
		assert.equal(full.netProfit, np)
		assert.equal(full.discountPct, disc)
		assert.equal(math.floor(nv - 4000.5), np)
		assert.is_false(M:JudgeFlipFast(db, st, 0 / 0))
		assert.is_false(M:JudgeFlipFast(db, st, math.huge))
	end)

	it("Prune clamps retentionDays to [3, 90] and removes future-dated days", function()
		db.marketSettings.retentionDays = 999
		M:RecordObservation(db, "fut", 100, NOW)
		db.marketHistory.fut.days[20005] = 500
		db.marketHistory.fut.lastDay = 20005
		db.marketDays[20005] = true
		M:Prune(db, NOW)
		assert.equal(90, db.marketSettings.retentionDays)
		assert.is_nil(db.marketHistory.fut.days[20005])
		assert.equal(20000, db.marketHistory.fut.lastDay)
		assert.is_nil(db.marketDays[20005])
	end)
end)

describe("Market Flips rules (#95)", function()
	local ns, M, db

	before_each(function()
		ns = wow.Load("VendorFloor", { "MarketHistory.lua" })
		M = ns.Market
		db = {}
		M:EnsureDB(db)
		db.marketSettings.minListings = 1 -- short listings below; the minimum auctions has tests of its own
	end)

	local function stats(value, days)
		return { ready = true, marketValue = value, days = days, scans = days }
	end

	it("needs 5 days of price history by default, set from 3 to 14", function()
		assert.equal(5, db.marketSettings.minDays)
		assert.is_false(db.marketSettings.greyItems)
		local ok, _, _, _, why = M:JudgeFlipFast(db, stats(10000, 4), 3000)
		assert.is_false(ok)
		assert.equal("days", why)
		assert.is_true((M:JudgeFlipFast(db, stats(10000, 5), 3000)))
		db.marketSettings.minDays = 1
		M:EnsureDB(db)
		assert.equal(3, db.marketSettings.minDays)
		db.marketSettings.minDays = 99
		assert.equal(14, M:MinDays(db))
	end)

	it("names the rule that drops a flip", function()
		local s = stats(10000, 7)
		assert.equal("discount", select(5, M:JudgeFlipFast(db, s, 9000)))
		db.marketSettings.minDiscountPct = 10
		assert.equal("net", select(5, M:JudgeFlipFast(db, s, 9000))) -- 500 net, 5000 needed
		assert.is_nil(select(5, M:JudgeFlipFast(db, s, 3000)))
	end)

	it("makes no flip on Auctionator's latest price alone (#95)", function()
		local s = { ready = true, marketValue = 10000, days = 0, scans = 0, source = "Auctionator" }
		assert.is_false((M:JudgeFlipFast(db, s, 3000)))
		assert.equal("days", select(5, M:JudgeFlipFast(db, s, 3000)))
	end)

	it("needs 3 auctions by other players by default, set from 1 to 10", function()
		db.marketSettings.minListings = nil
		M:EnsureDB(db)
		assert.equal(3, db.marketSettings.minListings)
		local list = { { 20000, 5 }, { 60000, 1 }, { 1000, 9, true } }
		local plan = M:PlanFlip(db, stats(67000, 14), list)
		assert.is_false(plan.ok)
		assert.equal("listings", plan.why) -- the own auction does not count
		list[#list + 1] = { 61000, 1 }
		assert.is_true(M:PlanFlip(db, stats(67000, 14), list).ok)
		db.marketSettings.minListings = 0
		assert.equal(1, M:MinListings(db))
		db.marketSettings.minListings = 50
		assert.equal(10, M:MinListings(db))
	end)

	it("counts only what the market takes (volume) and the cheapest of it", function()
		assert.equal(3, db.marketSettings.volumeDays)
		local list = { { 10000, 4 }, { 12000, 6 }, { 60000, 10 } }
		local plan = M:PlanFlip(db, stats(67000, 14), list, nil, 7)
		assert.is_true(plan.ok)
		assert.equal(7, plan.units)
		assert.equal(10000 * 4 + 12000 * 3, plan.cost)
		assert.equal(12000, plan.maxUnit)
		assert.equal(60000, plan.next)
		assert.equal(7, plan.volume)
		-- the cheapest level alone fills it
		plan = M:PlanFlip(db, stats(67000, 14), list, nil, 3)
		assert.equal(3, plan.units)
		assert.equal(10000, plan.maxUnit)
		assert.equal("volume", M:PlanFlip(db, stats(67000, 14), list, nil, 0).why)
		assert.equal(10, M:PlanFlip(db, stats(67000, 14), list).units)
	end)

	it("records the units other players list per day and takes their median", function()
		local pk = "7000:0:0:0"
		local now = 20000 * DAY + 3600
		M:RecordListings(db, pk, { { 1000, 30 }, { 1200, 20 }, { 900, 99, true } }, now - 2 * DAY)
		M:RecordListings(db, pk, { { 1000, 10 } }, now - DAY)
		M:RecordListings(db, pk, { { 1000, 70 } }, now - DAY) -- the largest reading of the day
		M:RecordListings(db, pk, { { 1000, 40 } }, now)
		local e = db.marketHistory[pk]
		assert.equal(50, e.units[19998])
		assert.equal(70, e.units[19999])
		assert.equal(50, M:ListedPerDay(db, pk, now))
		M:Prune(db, now)
		assert.equal(3, #(function() local t = {} for d in pairs(e.units) do t[#t + 1] = d end return t end)())
	end)

	it("follows a falling market: the market value is at most the median of the last 3 days", function()
		local pk = "7001:0:0:0"
		local now = 20000 * DAY + 3600
		for i, v in ipairs({ 10000, 10000, 10000, 10000, 10000, 4000, 4500, 5000 }) do
			M:RecordObservation(db, pk, v, now - (8 - i) * DAY)
		end
		local st = M:GetStats(db, pk, now)
		assert.equal(4500, st.marketValue)
		assert.equal(10000, st.windowValue)
		assert.is_true(st.trend)
		-- a rising market keeps the window median
		pk = "7002:0:0:0"
		for i, v in ipairs({ 10000, 10000, 10000, 12000, 12000, 12000 }) do
			M:RecordObservation(db, pk, v, now - (6 - i) * DAY)
		end
		st = M:GetStats(db, pk, now)
		assert.equal(11000, st.marketValue)
		assert.is_nil(st.trend)
	end)

	it("finds no flip when the whole listing sits at its low (Arcane Wine)", function()
		local plan = M:PlanFlip(db, stats(6700, 14), { { 1200, 300 }, { 1200, 213 } })
		assert.is_false(plan.ok)
		assert.equal("level", plan.why)
		assert.is_true(plan.flat)
		-- one auction alone has nothing above it either
		assert.is_false(M:PlanFlip(db, stats(6700, 14), { { 1200, 5 } }).ok)
	end)

	it("buys the cheap levels clearly below the next price level and sells at it", function()
		local list = { { 60000, 10 }, { 11000, 5 }, { 10000, 5 }, { 5000, 1, true } }
		local plan = M:PlanFlip(db, stats(67000, 14), list)
		assert.is_true(plan.ok)
		assert.equal(11000, plan.maxUnit) -- 1g and 1g 10s, not the 6g level
		assert.equal(60000, plan.next)
		assert.equal(60000, plan.resale) -- below the market value of 6g 70s
		assert.equal(57000, plan.net)
		assert.equal(10, plan.units)
		assert.equal(105000, plan.cost)
		assert.equal(60000, list[1][1]) -- the listing is left as it was
	end)

	it("sells at the market value when the next price level lies above it", function()
		local plan = M:PlanFlip(db, stats(10000, 14), { { 3000, 2 }, { 20000, 1 } })
		assert.is_true(plan.ok)
		assert.equal(10000, plan.resale)
		assert.equal(9500, plan.net)
		assert.equal(2, plan.units)
	end)

	it("drops a level that is not clearly below the next one", function()
		-- 3g and 4g, next 4g 50s: 4g is only 11% below 4g 50s, 3g is 25% below 4g; both fail at 30%
		local plan = M:PlanFlip(db, stats(100000, 14), { { 30000, 1 }, { 40000, 1 }, { 45000, 1 } })
		assert.is_false(plan.ok)
		assert.equal("level", plan.why)
		assert.is_nil(plan.flat)
		-- with 2g instead of 3g: 2g is 50% below 4g
		plan = M:PlanFlip(db, stats(100000, 14), { { 20000, 1 }, { 40000, 1 }, { 45000, 1 } })
		assert.is_true(plan.ok)
		assert.equal(20000, plan.maxUnit)
		assert.equal(40000, plan.resale)
	end)

	it("buys at most cap units, whole price levels only (#95)", function()
		local list = { { 10000, 2 }, { 20000, 3 }, { 60000, 10 } }
		local plan = M:PlanFlip(db, stats(67000, 14), list, 4)
		-- 1g ×2 fits; 2g ×3 would make 5, and 1 of it left at 2g would undercut the resale
		assert.is_true(plan.ok)
		assert.equal(10000, plan.maxUnit)
		assert.equal(20000, plan.next)
		assert.equal(2, plan.units)
		assert.equal(4, plan.cap)
		assert.equal(5, M:PlanFlip(db, stats(67000, 14), list, 5).units)
		-- one auction above the cap: nothing to buy
		assert.is_false(M:PlanFlip(db, stats(67000, 14), { { 10000, 3 }, { 60000, 1 } }, 2).ok)
	end)

	it("gives the reason of the cheapest auction when it fails against the market value", function()
		local plan = M:PlanFlip(db, stats(10000, 4), { { 3000, 1 }, { 9000, 1 } })
		assert.is_false(plan.ok)
		assert.equal("days", plan.why)
	end)
end)

describe("Market Flips in VendorFloor", function()
	local ns, env, T, db

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua" }, function(e)
			e.VendorFloorDB = {}
			e.time = function() return NOW end
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		T = ns.test
		T.Init()
		db = ns.db
		db.marketSettings.minDays = 3 -- histories of 3 days below; the minimum days has tests of its own
		db.marketSettings.minListings = 1 -- and short listings
		env.items[7000] = { name = "Silk Cloth", quality = 1, ilvl = 30, minLevel = 0, classID = 7, sell = 150, stack = 20 }
	end)

	it("switching flips off lets go of a flip waiting for its buy click (#68)", function()
		local d = { k = "7000:0:0:0", id = 7000, vendor = 9500, price = 3000, mode = "flips", name = "Silk Cloth" }
		T.AddDeal(d)
		ns.queue[1] = d
		local buy = T.Buy()
		buy.state, buy.deal = "item_ready", d
		ns.SetFlips(false)
		assert.is_nil(buy.state)
		assert.equal(0, #T.Deals())
		assert.is_nil(ns.queue[1])
	end)

	it("sets up the history on load", function()
		assert.is_table(db.marketHistory)
		assert.equal(30, db.marketSettings.minDiscountPct)
	end)

	it("keeps the Market Flips tab after a reload", function()
		db.tab = "flips"
		T.Init()
		assert.equal("flips", db.tab)
		db.tab = "nonsense"
		T.Init()
		assert.equal("vendor", db.tab)
	end)

	it("a check adds a reading to the history", function()
		ns.RecordListing(7000, { { 1000, 20 }, { 1100, 5 } })
		local pk = ns.PlainKey(7000)
		assert.equal(1050, db.marketHistory[pk].days[20000])
	end)

	it("a full scan lists auctions far below the market value as flips", function()
		local pk = ns.PlainKey(7000)
		db.marketHistory[pk] = { days = { [19997] = 10000, [19998] = 10000, [19999] = 10000 }, scans = 3, lastDay = 19999, units = { [19997] = 10, [19998] = 10, [19999] = 10 } }
		local full = T.Full()
		full.items = { [pk] = { key = { itemID = 7000, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 },
			plainKey = pk, id = 7000, vendor = 150, name = "Silk Cloth",
			a = { { 3000, 2 }, { 3500, 1 }, { 9000, 4 }, { 10000, 10 }, { 2000, 5, true } } } }
		T.FinishFull(false)
		local flip
		for _, d in ipairs(T.Deals()) do if d.mode == "flips" then flip = d end end
		assert.is_not_nil(flip)
		assert.equal(3, flip.count) -- 3000 ×2 and 3500 ×1; 9000 is only 10% below, the own auction is left out
		assert.equal(3000, flip.price)
		-- they sell below the next price level, 9000, not at the market value of 10000 (#95)
		assert.equal(8550, flip.vendor)
		assert.equal(9000, flip.flipNext)
		assert.equal(3500, flip.flipMax)
		assert.equal((8550 - 3000) * 2 + (8550 - 3500), flip.profit)
		assert.is_true(T.Shown(flip))
		-- the full scan's listing became today's reading
		assert.is_not_nil(db.marketHistory[pk].days[20000])
		-- a stricter setting hides it at once
		db.marketSettings.minDiscountPct = 80
		assert.is_false(T.Shown(flip))
	end)

	it("checks flip auctions against the market value, not the vendor price", function()
		local pk = ns.PlainKey(7000)
		db.marketHistory[pk] = { days = { [19997] = 10000, [19998] = 10000, [19999] = 10000 }, scans = 3, lastDay = 19999 }
		local d = { mode = "flips", key = { itemID = 7000, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, vendor = 9500 }
		assert.is_true(T.Fits(d, d.vendor, 4000))
		assert.is_false(T.Fits(d, d.vendor, 9000))
	end)

	it("says how many days of history are missing on the empty tab", function()
		db.tab = "flips"
		local hint = ns.FlipHint()
		assert.truthy(hint:find("at least 3 days", 1, true))
		assert.truthy(hint:find("has 0 so far", 1, true))
		for i = 0, 2 do ns.Market:RecordObservation(db, "x", 100, NOW - i * DAY) end
		assert.is_nil(ns.FlipHint())
		db.tab = "vendor"
		assert.is_nil(ns.FlipHint())
	end)

	it("leaves grey items out of a full scan unless allowed (#95)", function()
		env.items[7001] = { name = "Broken Button", quality = 0, ilvl = 1, minLevel = 0, classID = 15, sell = 1, stack = 1 }
		local pk = ns.PlainKey(7001)
		db.marketHistory[pk] = { days = { [19997] = 10000, [19998] = 10000, [19999] = 10000 }, scans = 3, lastDay = 19999 }
		local function scanIt()
			local full = T.Full()
			full.items = { [pk] = { key = { itemID = 7001, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 },
				plainKey = pk, id = 7001, vendor = 1, name = "Broken Button", a = { { 1000, 1 }, { 10000, 1 } } } }
			T.FinishFull(false)
			for _, d in ipairs(T.Deals()) do if d.mode == "flips" then return d end end
		end
		assert.is_nil(scanIt())
		assert.is_false(ns.FlipFast(pk, 1000))
		db.marketSettings.greyItems = true
		assert.is_not_nil(scanIt())
	end)

	it("a check of a commodity flip counts only the auctions below the next price level (#95)", function()
		local pk = ns.PlainKey(7000)
		db.marketHistory[pk] = { days = { [19997] = 100000, [19998] = 100000, [19999] = 100000 }, scans = 3, lastDay = 19999, units = { [19997] = 30, [19998] = 30, [19999] = 30 } } -- 9 sell in 3 days
		local rows = { { unitPrice = 30000, quantity = 4, numOwnerItems = 0 }, { unitPrice = 60000, quantity = 3, numOwnerItems = 0 },
			{ unitPrice = 90000, quantity = 20, numOwnerItems = 0 } }
		local AH = env.C_AuctionHouse
		AH.GetNumCommoditySearchResults = function() return #rows end
		AH.GetCommoditySearchResultInfo = function(_, i) return rows[i] end
		local d = { k = "flips|" .. pk, pk = pk, id = 7000, vendor = 95000, price = 30000, mode = "flips", commodity = true }
		local offer = T.CommodityOffer(d)
		assert.equal(7, offer.count) -- 3g and 6g, both clearly below 9g
		assert.equal(60000, d.flipMax)
		assert.equal(85500, d.vendor)
		assert.equal(90000, d.flipNext)
		-- the whole listing at its low: nothing to buy
		rows = { { unitPrice = 30000, quantity = 500, numOwnerItems = 0 } }
		assert.is_nil(T.CommodityOffer(d))
		assert.is_true(d.flipFlat)
		assert.equal("level", d.flipWhy)
	end)

	describe("volume cap and falling markets (#95)", function()
		local pk

		before_each(function()
			pk = ns.PlainKey(7000)
			db.marketHistory[pk] = { days = { [19997] = 10000, [19998] = 10000, [19999] = 10000 }, scans = 3, lastDay = 19999,
				units = { [19997] = 10, [19998] = 10, [19999] = 10 } }
		end)

		local function scanIt(a)
			local full = T.Full()
			full.items = { [pk] = { key = { itemID = 7000, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 },
				plainKey = pk, id = 7000, vendor = 150, name = "Silk Cloth", a = a } }
			T.FinishFull(false)
			for _, d in ipairs(T.Deals()) do if d.mode == "flips" then return d end end
		end

		local function lines(d)
			local out = {}
			ns.FlipLines(d, function(text) out[#out + 1] = text end)
			return table.concat(out, "\n")
		end

		it("a full scan counts only what sells in 3 days, the cheapest first", function()
			-- 10 units listed a day (today 17): 1 a day, 3 in 3 days
			local d = scanIt({ { 3000, 2 }, { 3500, 3 }, { 9000, 4 }, { 10000, 8 } })
			assert.is_not_nil(d)
			assert.equal(3, d.count) -- 3000 ×2 and one of the 3500
			assert.equal(3, d.flipUnits)
			assert.equal(1, d.flipPerDay)
			assert.equal("listed", d.flipVolumeSource)
			assert.equal((8550 - 3000) * 2 + (8550 - 3500), d.profit)
			assert.equal(17, db.marketHistory[pk].units[20000])
			assert.truthy(lines(d):find("Buy 3 of 5: the market takes about 1.0 a day (10% of the units listed on a day), 3-day window.", 1, true))
		end)

		it("uses your own sales of the item where you sell it", function()
			ns.SoldPerDay = function(id) return id == 7000 and 2 or nil end
			assert.equal(6, (ns.FlipVolume(pk)))
			assert.equal("sales", select(3, ns.FlipVolume(pk)))
			db.marketSettings.volumeDays = 1
			assert.equal(2, (ns.FlipVolume(pk)))
			ns.SoldPerDay = function() return 0 end
			assert.equal(1, (ns.FlipVolume(pk))) -- 1 a day from the listings
			db.marketHistory[pk].units = nil
			assert.is_nil(ns.FlipVolume(pk))
		end)

		it("a check of a commodity flip buys no more than the volume", function()
			local rows = { { unitPrice = 3000, quantity = 2, numOwnerItems = 0 }, { unitPrice = 3500, quantity = 5, numOwnerItems = 0 },
				{ unitPrice = 9000, quantity = 20, numOwnerItems = 0 } }
			local AH = env.C_AuctionHouse
			AH.GetNumCommoditySearchResults = function() return #rows end
			AH.GetCommoditySearchResultInfo = function(_, i) return rows[i] end
			local d = { k = "flips|" .. pk, pk = pk, id = 7000, vendor = 9500, price = 3000, mode = "flips", commodity = true }
			local offer = T.CommodityOffer(d)
			assert.equal(3, offer.count)
			assert.equal(2 * 3000 + 3500, offer.cost)
			assert.equal(3, d.flipUnits)
		end)

		it("a falling market lowers the market value and says so", function()
			local h = db.marketHistory[pk]
			h.days = { [19995] = 10000, [19996] = 10000, [19997] = 10000, [19998] = 6000, [19999] = 6000 }
			h.scans = 5
			local r = ns.Flip(pk, 1000)
			assert.equal(6000, r.marketValue)
			assert.is_true(r.trend)
			local d = { pk = pk, price = 1000, mode = "flips" }
			assert.truthy(lines(d):find("Prices are falling", 1, true))
			assert.is_nil(scanIt({ { 5000, 2 }, { 9000, 4 } })) -- 5000 is not 30% below 6000
		end)
	end)

	describe("items that are no flips (#95)", function()
		local tips, unique, owned
		local pk

		before_each(function()
			env.ITEM_UNIQUE, env.ITEM_UNIQUE_MULTIPLE = "Unique", "Unique (%d)"
			env.ITEM_LIMIT_CATEGORY, env.ITEM_STARTS_QUEST = "Unique: %s (%d)", "This Item Begins a Quest"
			tips, unique, owned = {}, {}, {}
			env.C_TooltipInfo = { GetItemByID = function(id)
				local lines = { { leftText = env.items[id] and env.items[id].name } }
				for _, text in ipairs(tips[id] or {}) do lines[#lines + 1] = { leftText = text } end
				return { lines = lines }
			end }
			env.C_Item.GetItemUniquenessByID = function(id) return unique[id] == true end
			env.C_Item.GetItemCount = function(id) return owned[id] or 0 end
			pk = ns.PlainKey(7000)
			db.marketHistory[pk] = { days = { [19997] = 100000, [19998] = 100000, [19999] = 100000 }, scans = 3, lastDay = 19999, units = { [19997] = 10, [19998] = 10, [19999] = 10 } }
		end)

		local list = { { 30000, 1 }, { 30000, 1 }, { 30000, 1 }, { 90000, 5 } }

		it("drops unique items from the tooltip", function()
			tips[7000] = { "Unique" }
			assert.equal("unique", ns.FlipBlock(7000))
			local plan = ns.FlipPlan(pk, list)
			assert.is_false(plan.ok)
			assert.equal("unique", plan.why)
			assert.is_false(ns.FlipFast(pk, 30000))
			assert.equal("unique", select(5, ns.FlipFast(pk, 30000)))
		end)

		it("drops unique items from C_Item.GetItemUniquenessByID until the tooltip is loaded", function()
			unique[7000] = true
			env.C_TooltipInfo.GetItemByID = function() return { lines = {} } end
			assert.equal("unique", ns.FlipBlock(7000))
			-- the tooltip loaded and shows no carry limit: it decides
			env.C_TooltipInfo.GetItemByID = function() return { lines = { { leftText = "Silk Cloth" } } } end
			assert.is_nil(ns.FlipBlock(7000))
		end)

		it("keeps Unique-Equipped items", function()
			tips[7000] = { "Unique-Equipped", "Unique-Equipped: Embellished (2)" }
			assert.is_nil(ns.FlipBlock(7000))
			assert.equal(3, ns.FlipPlan(pk, list).units)
		end)

		it("buys a Unique (N) item only up to what you may still carry", function()
			tips[7000] = { "Unique (5)" }
			owned[7000] = 3
			local why, cap = ns.FlipBlock(7000)
			assert.is_nil(why)
			assert.equal(2, cap)
			local d = { k = "flips|" .. pk, pk = pk, id = 7000, vendor = 95000, price = 30000, mode = "flips", commodity = true }
			local rows = { { unitPrice = 30000, quantity = 1, numOwnerItems = 0 }, { unitPrice = 40000, quantity = 1, numOwnerItems = 0 },
				{ unitPrice = 90000, quantity = 5, numOwnerItems = 0 } }
			local AH = env.C_AuctionHouse
			AH.GetNumCommoditySearchResults = function() return #rows end
			AH.GetCommoditySearchResultInfo = function(_, i) return rows[i] end
			local offer = T.CommodityOffer(d)
			assert.equal(2, offer.count)
			assert.equal(2, d.flipCap)
			assert.equal(40000, d.flipMax)
		end)

		it("skips a limited item you carry as many of as you may", function()
			tips[7000] = { "Unique: Drums (2)" }
			owned[7000] = 2
			assert.equal("carried", ns.FlipBlock(7000))
			assert.equal("carried", ns.FlipPlan(pk, list).why)
		end)

		it("drops items that start a quest, quest items and soulbound items", function()
			tips[7000] = { "This Item Begins a Quest" }
			assert.equal("quest", ns.FlipBlock(7000))
			env.items[7002] = { name = "Lost Letter", quality = 1, ilvl = 1, minLevel = 0, classID = 12, sell = 0, stack = 1 }
			assert.equal("quest", ns.FlipBlock(7002))
			env.items[7003] = { name = "Tribal Token", quality = 1, ilvl = 1, minLevel = 0, classID = 15, sell = 0, stack = 1, bindType = 4 }
			assert.equal("quest", ns.FlipBlock(7003))
			env.items[7004] = { name = "Bound Ring", quality = 3, ilvl = 60, minLevel = 0, classID = 4, sell = 100, stack = 1, bindType = 1 }
			assert.equal("soulbound", ns.FlipBlock(7004))
			assert.equal("soulbound on pickup", ns.FlipWhyText("soulbound"))
		end)

		it("leaves limited items out of a full scan", function()
			local function scanIt()
				local full = T.Full()
				full.items = { [pk] = { key = { itemID = 7000, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 },
					plainKey = pk, id = 7000, vendor = 150, name = "Silk Cloth", a = list } }
				T.FinishFull(false)
				for _, d in ipairs(T.Deals()) do if d.mode == "flips" then return d end end
			end
			tips[7000] = { "Unique (2)" }
			owned[7000] = 0
			-- 3 at 3g are more than the 2 you may carry, and one left at 3g would undercut you
			assert.is_nil(scanIt())
			list[3] = { 50000, 1 }
			local d = scanIt()
			list[3] = { 30000, 1 }
			assert.is_not_nil(d)
			assert.equal(2, d.count)
			assert.equal(2, d.flipCap)
		end)
	end)

	describe("the item check on the Market Flips tab (#95)", function()
		local pk, rows, results, sent
		local AH

		before_each(function()
			pk = ns.PlainKey(7000)
			db.marketHistory[pk] = { days = { [19997] = 100000, [19998] = 100000, [19999] = 100000 }, scans = 3, lastDay = 19999, units = { [19997] = 30, [19998] = 30, [19999] = 30 } } -- 9 sell in 3 days
			AH = env.C_AuctionHouse
			rows, sent = {}, 0
			AH.GetNumCommoditySearchResults = function() return #rows end
			AH.GetCommoditySearchResultInfo = function(_, i) return rows[i] end
			AH.SendSearchQuery = function() sent = sent + 1 end
			results = {}
			ns.OnFlipSearch = function(d, lines) results[#results + 1] = { d = d, lines = lines } end
			ns.ahOpen = true
		end)

		local function text(lines)
			local out = {}
			for i, line in ipairs(lines) do out[i] = line[1] end
			return table.concat(out, "\n")
		end

		it("searches the item and lists a flip with its breakdown", function()
			assert.is_true(ns.SearchFlip(7000))
			assert.equal(1, sent)
			rows = { { unitPrice = 30000, quantity = 4, numOwnerItems = 0 }, { unitPrice = 90000, quantity = 20, numOwnerItems = 0 } }
			T.handlers.COMMODITY_SEARCH_RESULTS_UPDATED(7000)
			assert.equal(1, #results)
			local all = text(results[1].lines)
			assert.truthy(all:find("^Flip: 4×"))
			assert.truthy(all:find("Next price level on the auction house", 1, true))
			assert.truthy(all:find("Kept by:", 1, true))
			assert.truthy(all:find("Dropped by:", 1, true))
			local listed
			for _, d in ipairs(T.Deals()) do if d.mode == "flips" and d.id == 7000 then listed = d end end
			assert.is_not_nil(listed)
			assert.is_nil(listed.search)
			assert.is_nil(T.Buy().state)
		end)

		it("says which rule drops an item that is no flip", function()
			assert.is_true(ns.SearchFlip(7000))
			rows = { { unitPrice = 30000, quantity = 500, numOwnerItems = 0 } }
			T.handlers.COMMODITY_SEARCH_RESULTS_UPDATED(7000)
			local all = text(results[1].lines)
			assert.truthy(all:find("^No flip: no price level far enough above it%."))
			assert.truthy(all:find("The whole listing sits at one price", 1, true))
			assert.truthy(all:find("Market value", 1, true))
			-- a price not below the market value
			assert.is_true(ns.SearchFlip(7000))
			rows = { { unitPrice = 120000, quantity = 2, numOwnerItems = 0 }, { unitPrice = 130000, quantity = 2, numOwnerItems = 0 } }
			T.handlers.COMMODITY_SEARCH_RESULTS_UPDATED(7000)
			all = text(results[2].lines)
			assert.truthy(all:find("^No flip: not far enough below the market value%."))
			assert.truthy(all:find("is not below it", 1, true))
			-- no auctions at all
			assert.is_true(ns.SearchFlip(7000))
			rows = {}
			T.handlers.COMMODITY_SEARCH_RESULTS_UPDATED(7000)
			assert.truthy(text(results[3].lines):find("^No flip: no auctions"))
		end)

		it("answers at once for an item that is never a flip or has no market value", function()
			env.ITEM_UNIQUE = "Unique"
			env.C_TooltipInfo = { GetItemByID = function(id)
				return { lines = { { leftText = env.items[id].name }, id == 7000 and { leftText = "Unique" } or nil } }
			end }
			local started, lines = ns.SearchFlip(7000)
			assert.is_false(started)
			assert.equal("No flip: unique.", lines[1][1])
			assert.equal(0, sent)
			env.items[7005] = { name = "Rare Ore", quality = 1, ilvl = 1, minLevel = 0, classID = 7, sell = 10, stack = 200 }
			started, lines = ns.SearchFlip(7005)
			assert.is_false(started)
			assert.truthy(lines[1][1]:find("no market value yet", 1, true))
			assert.equal(0, sent)
		end)

		it("does not start while the auction house is closed or busy", function()
			ns.ahOpen = false
			local started, lines, message = ns.SearchFlip(7000)
			assert.is_false(started)
			assert.is_nil(lines)
			assert.equal("The auction house must be open.", message)
			ns.ahOpen = true
			T.Buy().state = "item_ready"
			started, lines, message = ns.SearchFlip(7000)
			assert.is_false(started)
			assert.truthy(message:find("Busy", 1, true))
			T.Buy().state = nil
			assert.is_false((ns.SearchFlip(nil)))
			assert.equal(0, sent)
		end)

		it("reports no auctions when the search gets no answer twice", function()
			assert.is_true(ns.SearchFlip(7000))
			local d = T.Buy().deal
			ns.FinishCheck(d, false)
			assert.equal(0, #results)
			ns.FinishCheck(d, false)
			assert.equal(1, #results)
			assert.truthy(results[1].lines[1][1]:find("^No flip: no auctions"))
		end)
	end)

	it("flip purchases are collected from the mail but never sold to a merchant", function()
		ns.RecordBuy(7000, 3, 9000, 28500, "flips")
		assert.is_nil(db.bought[7000])
		assert.equal(3, db.debought[7000])
		assert.equal(9000, db.fliptotal.spent)
		assert.is_nil(db.deBasket[7000])
	end)
end)
