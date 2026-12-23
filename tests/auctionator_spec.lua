local wow = require("tests.helpers.wow")

-- Prices from Auctionator (#62): a fallback where VendorFloor has no price of its own.
describe("Auctionator prices", function()
	local ns, env, db, atr

	before_each(function()
		atr = { prices = {}, ages = {}, db = {} }
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "MarketHistory.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Auctionator = { API = { v1 = {
				GetAuctionPriceByItemID = function(caller, id)
					assert(caller == "VendorFloor")
					return atr.prices[id]
				end,
				GetAuctionAgeByItemID = function(_, id) return atr.ages[id] end,
			} }, Database = { db = atr.db } }
		end)
		ns.test.Init()
		db = ns.db
	end)

	local function key(id) return ns.PlainKey(id) end

	-- Auctionator's database entry: daily lows (l, only when below h) and highs (h) by day.
	local function history(id, lows, today)
		today = today or 1000
		local e = { h = {}, l = {}, m = lows[#lows] }
		for i, v in ipairs(lows) do
			local day = tostring(today - #lows + i)
			e.h[day] = v * 2
			e.l[day] = v
		end
		atr.db[tostring(id)] = e
		atr.prices[id], atr.ages[id] = lows[#lows], 0
	end

	it("is used where VendorFloor has no price", function()
		atr.prices[100], atr.ages[100] = 5000, 1
		assert.equal(5000, ns.PriceLow(key(100)))
		local st = ns.FlipStats(key(100))
		assert.is_true(st.ready)
		assert.equal(5000, st.marketValue)
		assert.equal("Auctionator", st.source)
	end)

	it("never replaces VendorFloor's own low price", function()
		atr.prices[100], atr.ages[100] = 5000, 0
		ns.StoreLow(key(100), 3000)
		assert.equal(3000, ns.PriceLow(key(100)))
	end)

	it("skips prices older than 3 days, unknown ages and gear", function()
		atr.prices[100], atr.ages[100] = 5000, 4
		assert.is_nil(ns.PriceLow(key(100)))
		atr.prices[101] = 5000
		assert.is_nil(ns.PriceLow(key(101)))
		env.items[102] = { classID = 2 }
		atr.prices[102], atr.ages[102] = 5000, 0
		assert.is_nil(ns.PriceLow(key(102)))
	end)

	it("can be switched off", function()
		atr.prices[100], atr.ages[100] = 5000, 0
		db.useAuctionator = false
		assert.is_nil(ns.PriceLow(key(100)))
		assert.is_nil(ns.AuctionatorValue(key(100)))
	end)

	it("makes no flip on Auctionator's latest price alone (#95)", function()
		atr.prices[100], atr.ages[100] = 100000, 0
		local r = ns.Flip(key(100), 20000)
		assert.is_true(r.ready)
		assert.equal(100000, r.marketValue)
		assert.equal("Auctionator", r.source)
		assert.is_false(r.qualifying)
		assert.equal("days", select(5, ns.Market:JudgeFlipFast(ns.db, ns.FlipStats(key(100)), 20000)))
	end)

	it("follows a falling market in Auctionator's history: the median of the last 3 days (#95)", function()
		history(100, { 10000, 10000, 10000, 10000, 10000, 4000, 4000, 5000 })
		local st = ns.FlipStats(key(100))
		assert.equal(4000, st.marketValue)
		assert.equal(10000, st.windowValue)
		assert.is_true(st.trend)
		history(100, { 10000, 10000, 10000, 12000, 12000, 12000 })
		env.now = env.now + 61 -- past the cache of Auctionator answers
		st = ns.FlipStats(key(100))
		assert.equal(11000, st.marketValue)
		assert.is_nil(st.trend)
	end)

	it("does nothing without Auctionator", function()
		env.Auctionator = nil
		assert.is_nil(ns.AuctionatorAPI())
		assert.is_nil(ns.PriceLow(key(100)))
	end)

	it("uses the median of Auctionator's daily lows as the market value", function()
		history(100, { 9000, 10000, 11000, 30000, 2000 })
		local st = ns.FlipStats(key(100))
		assert.is_true(st.ready)
		assert.equal("AuctionatorHistory", st.source)
		assert.equal(10000, st.marketValue)
		assert.equal(5, st.days)
		assert.equal("Medium", st.confidence)
		local r = ns.Flip(key(100), 3000)
		assert.is_true(r.qualifying)
		assert.equal("AuctionatorHistory", r.source)
	end)

	it("counts a day without a separate low at its high", function()
		history(100, { 10000, 10000, 10000 })
		atr.db["100"].l["999"] = nil
		atr.db["100"].h["999"] = 16000
		assert.equal(10000, ns.FlipStats(key(100)).marketValue)
	end)

	it("only counts the last 14 days", function()
		local lows = {}
		for i = 1, 20 do lows[i] = i <= 6 and 99000 or 10000 end
		history(100, lows)
		local st = ns.FlipStats(key(100))
		assert.equal(14, st.days)
		assert.equal(10000, st.marketValue)
	end)

	it("needs 3 days of history, else takes the latest price", function()
		history(100, { 8000, 9000 })
		local st = ns.FlipStats(key(100))
		assert.equal("Auctionator", st.source)
		assert.equal(9000, st.marketValue)
	end)

	it("skips a history whose newest day is too old", function()
		history(100, { 10000, 10000, 10000 })
		atr.ages[100] = 5
		assert.is_nil(ns.AuctionatorHistory(key(100)))
	end)

	it("prefers the longer history, VendorFloor's on a tie", function()
		history(100, { 10000, 10000, 10000, 10000 })
		local entry = { days = {}, scans = 9, lastDay = 0 }
		local today = ns.Market:GetDayIndex()
		for i = 0, 2 do entry.days[today - i] = 50000 end
		ns.Market:EnsureDB(db).marketHistory[key(100)] = entry
		assert.equal("AuctionatorHistory", ns.FlipStats(key(100)).source)
		entry.days[today - 3] = 50000
		entry.scans = 10
		assert.equal(50000, ns.FlipStats(key(100)).marketValue)
	end)

	it("ignores an unknown database layout", function()
		atr.db["100"] = { h = "broken" }
		atr.prices[100], atr.ages[100] = 7000, 0
		assert.is_nil(ns.AuctionatorHistory(key(100)))
		assert.equal(7000, ns.FlipStats(key(100)).marketValue)
		env.Auctionator.Database = nil
		assert.is_nil(ns.AuctionatorHistory(key(100)))
	end)

	it("leaves the history alone when switched off", function()
		history(100, { 10000, 10000, 10000 })
		db.useAuctionator = false
		assert.is_nil(ns.AuctionatorHistory(key(100)))
	end)
end)
