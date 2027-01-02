local wow = require("tests.helpers.wow")

-- Ben, Dec 26: how often an item is posted without a sale decides whether its price comes down.
describe("sale history", function()
	local ns, env, now
	local KEY = "3185:Acrobatic Staff of the Beast"
	local NAME = "Acrobatic Staff of the Beast"

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua",
			"Sell.lua", "Auctions.lua", "AuctionsSum.lua", "SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua",
			"GroupsMat.lua", "Craft.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		ns.test.Init()
		now = os.time()
		env.time = function() return now end
		env.items[3185] = { name = "Acrobatic Staff", quality = 2, sell = 8088, classID = 2, subclassID = 10,
			equipLoc = "INVTYPE_2HWEAPON", minLevel = 34, ilvl = 34 }
		env.items[2589] = { name = "Linen Cloth", quality = 1, sell = 13, classID = 7, stack = 200 }
		ns.Groups.Similar = function() end
		ns.Groups.Cap = function() end
		env.C_AuctionHouse.CalculateItemDeposit = function() return 404 end
		env.C_AuctionHouse.CalculateCommodityDeposit = function() return 1 end
	end)

	local function Post(price, name)
		env.C_Item.GetItemName = function() return name or NAME end
		env.C_AuctionHouse.GetItemKeyFromItem = function() return { itemID = 3185, itemLevel = 34, itemSuffix = 14331, battlePetSpeciesID = 0 } end
		ns.salesTest.OnPost({ id = 3185 }, 1, price, 1, false)
	end
	-- the mail of an auction that ends now
	local function Mail(m)
		m.days = 30
		env.mails = { m }
		ns.salesTest.ScanMail()
	end
	local function RanOut(name) Mail({ subject = "Auction expired: " .. (name or NAME), money = 0 }) end
	local function Fail(price, name)
		Post(price, name)
		now = now + 7200
		RanOut(name)
	end
	local function Sale(price)
		Post(price)
		now = now + 7200
		env.mails = { { subject = "Auction successful: " .. NAME, money = price, days = 30, invoice = { "seller", NAME, "x", price, price, 0, 0, 0, 0, 0, 1 } } }
		ns.salesTest.ScanMail()
	end
	local function Plan(low, extra)
		local row = { key = "staff", id = 3185, count = 1, deposit = 404, name = NAME, variant = true,
			itemKey = { itemID = 3185, itemLevel = 34, itemSuffix = 14331, battlePetSpeciesID = 0 } }
		for k, v in pairs(extra or {}) do row[k] = v end
		ns.sell.lows[row.key] = { low = low, list = { { low, 1 } }, units = 1, auctions = 1, at = 0 }
		return ns.SellPlan(row), row
	end

	it("a Snipe purchase posted instead of sold to a merchant: ran out it is still there, sold it counts for Snipe once", function()
		ns.RecordBuy(3185, 1, 7000, 8088, "vendor", NAME)
		Fail(20000)
		assert.equal(1, ns.db.bought[3185].units)
		assert.equal(1, ns.SnipeToPost(3185))
		Sale(20000)
		assert.is_nil(ns.db.bought[3185])
		assert.same({ 19000, 7000 }, { ns.db.total.sold, ns.db.total.soldCost })
		Sale(20000) -- one of your own: no sale of Snipe
		assert.equal(19000, ns.db.total.sold)
	end)

	it("a Buy side purchase of the same item is never booked as Snipe's", function()
		ns.RecordBuy(3185, 1, 7000, 8088, "vendor", NAME)
		ns.Paid.Add(3185, NAME, 1, 12000)
		Sale(20000)
		assert.equal(1, ns.db.bought[3185].units)
		assert.equal(0, ns.db.total.sold)
	end)

	it("nobody else lists it: 15 % less after each try, down to a margin, and anew after a sale", function()
		local function Alone()
			local row = { key = "staff", id = 3185, count = 1, deposit = 404, name = NAME, variant = true,
				itemKey = { itemID = 3185, itemLevel = 34, itemSuffix = 14331, battlePetSpeciesID = 0 } }
			ns.sell.lows[row.key] = { list = {}, units = 0, auctions = 0, at = 0 }
			return ns.SellPlan(row)
		end
		ns.RobustPrice = function(_, o)
			if o.low then return o.low, "listing", nil, 60000, 9, "lows" end
			return 60000, "robust", nil, 60000, 9, "lows"
		end
		ns.Paid.Add(3185, NAME, 1, 20000)
		local first = Alone().price
		assert.is_true(first > 50000)
		local margin = math.ceil((20000 * 1.1 + 404) / 0.95)
		local want, asked = first, {}
		for i = 1, 8 do
			local p = Alone()
			asked[i] = p.price
			assert.is_true(math.abs(p.price - math.max(want, margin)) <= 2, i .. ": " .. p.price .. " / " .. want)
			assert.is_falsy(p.hold)
			assert.is_nil(p.vendor)
			assert.equal(i > 1 and (i - 1) % 3 == 0, p.stepped or false)
			Fail(p.price)
			if i % 3 == 0 then want = math.floor(p.price * 0.9) end -- 10 % less after every third try
		end
		assert.is_true(asked[3] == asked[1] and asked[4] < asked[3])
		-- somebody lists it: as before, by the market
		assert.is_nil(Plan(55000).stepped)
		-- never without a margin
		Fail(margin + 100) Fail(margin + 100) Fail(margin + 100)
		assert.is_true(math.abs(Alone().price - margin) <= 2)
		-- what ran out below the margin already is not asked more for
		Fail(21500)
		assert.is_true(Alone().price <= 21500)
		-- sold: from the start again
		Sale(asked[6])
		ns.Paid.Add(3185, NAME, 1, 20000)
		assert.is_nil(Alone().stepped)
	end)

	it("the only other one asks far more than it is worth: no big step, 5 % under what ran out", function()
		ns.RobustPrice = function(_, o)
			if o.low == 250000 then return 60000, "lows", nil, 60000, 9, "lows", nil, 250000 end
			if o.low then return o.low, "listing", nil, 60000, 9, "lows" end
			return 60000, "lows", nil, 60000, 9, "lows"
		end
		ns.Paid.Add(3185, NAME, 1, 20000)
		Fail(60000)
		now = now + 7200
		Fail(58000)
		local p = Plan(250000)
		assert.equal(250000, p.tooHigh)
		assert.is_falsy(p.stepped)
		assert.is_falsy(p.hold)
		assert.is_true(p.price >= 54000 and p.price <= 57000, tostring(p.price))
	end)

	it("a sale mail counts once, also after its gold was taken", function()
		env.AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"
		Post(20000)
		now = now + 60
		Post(20000)
		now = now + 3600
		local mail = { subject = "Auction successful: " .. NAME, money = 19000, days = 30 + 1 / 48,
			invoice = { "seller", NAME, "x", 20000, 20000, 0, 0, 0, 0, 0, 1 } }
		env.mails = { mail }
		ns.salesTest.ScanMail()
		mail.money = 0
		for _ = 1, 2 do ns.salesTest.ScanMail() end
		assert.equal(1, ns.db.sellHist[KEY].sold)
		assert.equal(1, ns.db.sales[3185].sold)
		assert.is_nil(ns.db.open[2].hit)
		assert.equal(1, #ns.SoldMails(0))
	end)

	it("takes the sales counted twice out of older data, once", function()
		local db = ns.db
		db.saleMailFix = nil
		env.AUCTION_SOLD_MAIL_SUBJECT, env.AUCTION_EXPIRED_MAIL_SUBJECT = "Auction successful: %s", "Auction expired: %s"
		db.itemNames = { names = { [2589] = "Linen Cloth" } }
		db.seenMail = {
			["Auction successful: Linen Cloth (20)|900|3000000"] = { n = 1, at = now },
			["Auction successful: Linen Cloth (20)|0|3000000"] = { n = 1, at = now },
			["Auction successful: Linen Cloth (5)|250|3000100"] = { n = 1, at = now },
			["Auction successful: Linen Cloth (5)|0|3000101"] = { n = 1, at = now },
			["Auction expired: Linen Cloth (20)|0|3000200"] = { n = 3, at = now },
		}
		db.sales = { [2589] = { posts = 6, units = 90, sold = 4, firstN = 4, firstSum = 4000, expired = 1, days = { [20800] = 50 } } }
		db.sellHist = { [2589] = { id = 2589, sold = 2, posted = 2, expired = 0, cancelled = 0,
			log = { { "sold", 45, 10000, 9000 }, { "sold", 45, 10000, 14000 } } } }
		ns.FixDoubleSales()
		local e = db.sales[2589]
		assert.same({ 2, 2, 2000, 3, 25 }, { e.sold, e.firstN, e.firstSum, e.expired, e.days[20800] })
		assert.equal(1, db.sellHist[2589].sold)
		assert.equal(1, #db.sellHist[2589].log)
		ns.FixDoubleSales()
		assert.equal(2, e.sold)
	end)

	it("goes down a step after two tries that ran out, again after two more, and a sale clears it", function()
		Fail(15000)
		assert.equal(15000, Plan(15000).price)
		Fail(15000)
		local p = Plan(15000)
		assert.equal(14250, p.price)
		assert.equal(15000, p.lowered)
		assert.is_false(p.hold)
		Fail(14250)
		assert.equal(14250, Plan(15000).price)
		Fail(14250)
		-- others still ask 15000: not more than 5 % under them (Ben, Dec 28), lower only without them
		p = Plan(15000)
		assert.equal(14250, p.price)
		assert.equal(14250, p.lead)
		ns.db.sellUnder = 10
		assert.equal(13500, Plan(15000).price)
		ns.db.sellUnder = "step"
		assert.equal(14999, Plan(15000).price)
		ns.db.sellUnder = nil
		assert.equal(13537, (ns.ResalePrice(15000, KEY)))
		assert.equal(13537, Plan(14000).price)
		assert.equal(12000, Plan(12000).price) -- a market already below it is matched
		Sale(13537)
		local h = ns.SellHistory(KEY)
		assert.same({ 5, 1, 4, 0 }, { h.posted, h.sold, h.expired, h.cancelled })
		assert.equal(13537, h.price)
		assert.equal("2.0 h", ns.SellSpeed(h))
		assert.equal(15000, Plan(15000).price)
	end)

	it("never goes below the break-even, the vendor level or your floor, and leaves your own price", function()
		Fail(9100)
		Fail(9100)
		ns.db.sellHist[KEY].fees = 0 -- (the lost deposits end it otherwise: fees_spec.lua)
		local p = Plan(9100)
		assert.equal(8939, p.breakEven)
		assert.equal(8939, p.price)
		assert.is_false(p.hold)
		ns.db.sellFloors = { [3185] = 9050 }
		assert.equal(9050, Plan(9100).price)
		ns.db.sellFloors, ns.db.sellPrices = nil, { [KEY] = 20000 }
		p = Plan(9100)
		assert.equal(20000, p.price)
		assert.is_nil(p.lowered)
	end)

	it("counts copies posted together once, no cancel, nothing older than 14 days, each suffix alone", function()
		Post(15000) Post(15000)
		now = now + 7200
		RanOut()
		now = now + 700
		RanOut()
		assert.equal(1, ns.SellHistory(KEY).fails)
		for _ = 1, 3 do
			Post(15000)
			now = now + 1800
			ns.CancelledPost(3185, 15000, NAME)
		end
		assert.equal(3, ns.SellHistory(KEY).cancelled)
		assert.equal(15000, Plan(15000).price)
		Fail(15000, "Acrobatic Staff of the Owl")
		assert.equal(15000, Plan(15000).price)
		Fail(15000)
		assert.equal(14250, Plan(15000).price)
		now = now + 15 * 86400
		assert.equal(15000, Plan(15000).price)
	end)

	it("a cancel near the end counts as one that ran out (Ben, Dec 29)", function()
		for i = 1, 2 do
			Post(15000)
			now = now + 6900
			ns.CancelledPost(3185, 15000, NAME)
			assert.equal(i, ns.SellHistory(KEY).fails)
			now = now + 4000
		end
		assert.equal(14250, ns.SellHistory(KEY).limit)
		-- those of before are marked once
		local h = ns.db.sellHist[KEY]
		h.late = nil
		for _, x in ipairs(h.log) do x[5] = nil end
		assert.equal(0, ns.SellHistory(KEY).fails)
		ns.db.lateCancels = nil
		ns.MarkLateCancels()
		assert.equal(2, ns.SellHistory(KEY).fails)
	end)

	it("price test: odd item IDs keep the price, even ones go down, both noted in the journal", function()
		ns.Paid.Add(3185, NAME, 1, 9000)
		local function Plan0()
			local _, row = Plan(nil)
			return ns.SellPlan(row)
		end
		local first = Plan0().price
		for _ = 1, 3 do Fail(first) end
		assert.is_nil(Plan0().arm) -- off unless switched on
		assert.is_true(Plan0().price < first)
		ns.db.priceTest = now - 100
		local p = Plan0()
		assert.equal("hold", p.arm)
		assert.equal(first, p.price)
		assert.equal("step", ns.SellMarket.Arm({ id = 3184 }, { basis = "flip" }))
		ns.db.sellLog = { ("sold;3185;10000;%d;%d;0;similar+hold;1;8088;x"):format(now, now), ("expired;3184;9000;%d;%d;0;market+step;1;8088;x"):format(now, now),
			("sold;3185;10000;%d;%d;0;similar+hold;1;8088;x"):format(now, now - 500) }
		local by = ns.SellMarket.TestResult()
		assert.same({ 1, 1, 9500 }, by.hold)
		assert.same({ 1, 0, -404 }, by.step)
	end)

	it("lowers the price of gear nobody offers as well", function()
		local function New()
			local p, row = Plan(nil)
			ns.sell.lows[row.key] = { low = nil, list = {}, units = 0, auctions = 0, at = 0 }
			return ns.SellPlan(row), p
		end
		local first = New().price
		Fail(first) Fail(first)
		assert.equal(first, New().price)
		Fail(first)
		assert.equal(math.floor(first * 0.9), New().price)
	end)

	it("cancels an undercut sooner where yours ran out before", function()
		local row = { auctionID = 1, id = 3185, name = NAME, qty = 1, unit = 15000, skey = "s", deposit = 404, timeLeftSeconds = 5 * 3600 }
		ns.UnitDeposit = function() return 404 end
		env.C_AuctionHouse.GetCancelCost = function() return 0 end
		ns.own.results.s = { low = 14000, levels = { { 14000, 1 } } }
		assert.equal("keep", (ns.OwnVerdict(row)))
		Fail(15000) Fail(15000)
		assert.equal("cancel", (ns.OwnVerdict(row)))
	end)

	it("counts for flips, materials and crafts, but not for the market value itself", function()
		local function Cloth()
			env.C_Item.GetItemName = function() return "Linen Cloth" end
			ns.salesTest.OnPost({ id = 2589 }, 20, 100, 1, true)
			now = now + 7200
			RanOut("Linen Cloth")
		end
		Cloth() Cloth()
		local pk, today = ns.PlainKey(2589), math.floor(os.time() / 86400)
		assert.equal(2589, ns.HistoryKeyOf(pk))
		assert.equal(95, (ns.ResalePrice(100, 2589)))
		ns.db.lowDays = { [pk] = { [today] = 100, [today - 1] = 100, [today - 2] = 100 } }
		assert.equal(95, (ns.Groups.Mat.Value(2589)))
		ns.db.lows = { [pk] = { 100, os.time() } }
		assert.equal(95, (ns.CraftPrice.Product(2589)))
		ns.Market.GetStats = function() return { ready = true, marketValue = 100, days = 9, scans = 9 } end
		assert.equal(95, ns.FlipStats(pk).marketValue)
		assert.equal(100, ns.FlipStats(pk, true).marketValue)
		-- a suffix item by the key it was posted with
		Post(15000)
		assert.equal(KEY, ns.HistoryKeyOf("3185:34:14331:0"))
		assert.is_nil(ns.HistoryKeyOf("3185:34:99:0"))
	end)

	-- Ben's data, Jan 1: half of his 2 h auctions had "sold" up to an hour before they were posted
	it("sales booked an hour too early are moved once, with the hours and the tries after them", function()
		local now = env.time()
		local at = now - 20000
		ns.db.saleTimeFix = nil
		ns.db.sellHist = { [77] = { id = 77, name = "Belt", sold = 2, expired = 1, air = 900 + 5000, airSold = 2, lastSold = at - 1800, log = {
			{ "sold", 100, at - 1800, at }, { "expired", 100, at + 1000, at - 6200 }, { "sold", 100, at - 50000, at - 55000 } } } }
		ns.db.sellLog = { "sold;77;100;" .. at - 1800 .. ";" .. at .. ";0;low;1;50;Belt", "sold;77;100;" .. at - 50000 .. ";" .. at - 55000 .. ";0;low;1;50;Belt",
			"expired;77;100;" .. at .. ";" .. at - 7200 .. ";0;low;1;50;Belt" }
		ns.FixSaleTimes()
		ns.FixSaleTimes()
		local h = ns.db.sellHist[77]
		assert.equal(at + 1800, h.log[1][3])
		assert.equal(at - 50000, h.log[3][3]) -- an hour later is past its 2 h: left
		assert.equal(at + 1800, h.lastSold)
		assert.equal(1800 + 5000, h.air)
		assert.equal(0, ns.SellHistory(77).fails) -- ran out before the sale, not after it
		assert.equal("sold;77;100;" .. at + 1800 .. ";" .. at .. ";0;low;1;50;Belt", ns.db.sellLog[1])
		assert.truthy(ns.db.sellLog[2]:find(";" .. at - 50000 .. ";", 1, true))
		assert.truthy(ns.db.sellLog[3]:find(";" .. at .. ";", 1, true))
	end)

	-- Ben's data, Jan 1: some mails were booked to another post of the same item
	it("a mail goes to the post its time and price fit, not to the oldest", function()
		env.AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"
		local first = now
		Post(30000)
		now = first + 3600
		Post(20000)
		now = first + 4000
		Post(20000)
		now = first + 20000
		-- read at once: the third sold, the first two ran out
		env.mails = {
			{ subject = "Auction expired: " .. NAME, money = 0, days = 30 - (now - first - 3600 - 7200) / 86400 },
			{ subject = "Auction successful: " .. NAME, money = 19000, days = 30 - (now - first - 7800) / 86400,
				invoice = { "seller", NAME, "x", 20000, 20000, 0, 0, 0, 0, 0, 1 } },
			{ subject = "Auction expired: " .. NAME, money = 0, days = 30 - (now - first - 7200) / 86400 },
		}
		ns.salesTest.ScanMail()
		local h, ran = ns.db.sellHist[KEY], {}
		for _, x in ipairs(h.log) do if x[1] == "expired" then ran[#ran + 1] = { x[2], x[3] - x[4] } end end
		table.sort(ran, function(a, b) return a[1] < b[1] end)
		assert.equal(1, h.sold)
		assert.equal(2, #ran)
		assert.equal(20000, ran[1][1])
		assert.equal(30000, ran[2][1])
		assert.is_true(math.abs(ran[1][2] - 7200) <= 60 and math.abs(ran[2][2] - 7200) <= 60)
	end)
end)
