local wow = require("tests.helpers.wow")

-- Ben, Dec 28: the deposits lost on an item are counted; once they eat up the profit or the minimum profit
-- of Buy > Groups, posting it again is no longer proposed.
describe("lost deposits", function()
	local ns, env, bags, knows

	before_each(function()
		bags, knows = 1, false
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua",
			"SellRows.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		ns.test.Init()
		env.C_Item = env.C_Item or {}
		env.C_Item.GetItemCount = function() return bags end
		env.items[7] = { name = "Gloves", sell = 100, classID = 4, subclassID = 1, equipLoc = "INVTYPE_HAND", minLevel = 30, ilvl = 35, quality = 2 }
		ns.RobustPrice = function(_, o)
			if o.low then return o.low, "listing", nil, 1000, 9, "lows" end
			return 1000, "robust", nil, 1000, 9, "lows"
		end
		ns.KnowsDisenchant = function() return knows end
		ns.DisenchantValue = function() return 300 end
	end)

	local least
	local function Plan(own)
		ns.Groups = { IsGear = function() return false end, Similar = function() end, For = function() end, Describes = function() end,
			MinProfit = function() return least or 0 end }
		ns.db.sellPrices = own and { [7] = own } or nil
		ns.sell.lows.k = { low = 1000, list = {} }
		return ns.SellPlan({ id = 7, name = "Gloves", key = "k", count = 1, deposit = 10 })
	end
	local function Lost(fees, posts)
		ns.db.sellHist = { [7] = { id = 7, name = "Gloves", log = {}, fees = fees, feeN = posts, feesAt = env.time() } }
	end

	it("stays a post while a sale still earns more", function()
		least = nil
		Lost(400, 4)
		local p = Plan()
		assert.equal(1000, p.price)
		assert.is_falsy(p.vendor)
		assert.equal(400, p.fees)
		assert.equal(850, p.feeLimit) -- 950 after the cut less 100 from the vendor
	end)

	it("ends once they reach what a sale earns", function()
		least = nil
		Lost(850, 9)
		local p = Plan()
		assert.equal("fees", p.vendor)
		assert.is_true(p.hold)
		assert.equal(100, p.price)
		assert.matches("Vendor it", ns.SellHoldText(p))
	end)

	-- Ben, Dec 29: "Duskwoven Turban of Shadow Wrath", up at its break-even
	it("an expensive purchase with no profit left is not thrown out for a few deposits", function()
		least = nil
		ns.Paid.Add(7, "Gloves", 1, 930) -- a sale earns 20, giving it up loses 830
		Lost(20, 2)
		local p = Plan()
		assert.is_falsy(p.vendor)
		assert.same({ 830, "loss" }, { p.feeLimit, p.feeBy })
	end)

	it("a good profit goes on until less than the minimum profit would be left", function()
		least = 200 -- a sale earns 850
		Lost(649, 3)
		assert.is_falsy(Plan().vendor)
		Lost(650, 3)
		local p = Plan()
		assert.equal("fees", p.vendor)
		assert.equal("left", p.feeBy)
		assert.matches("minimum profit of", ns.SellHoldText(p))
	end)

	it("a small profit may lose the minimum profit once", function()
		least = 500
		Lost(500, 3)
		knows = true
		local p = Plan()
		assert.equal("margin", p.feeBy)
		assert.equal(300, p.deOut)
		assert.matches("Disenchant it", ns.SellHoldText(p))
		Lost(499, 3)
		assert.is_falsy(Plan().vendor)
	end)

	it("an expensive purchase goes on until the deposits cost as much as giving it up", function()
		least = 200
		ns.Paid.Add(7, "Gloves", 1, 500) -- 400 lost at the vendor, 450 earned by a sale
		Lost(399, 4)
		local p = Plan()
		assert.is_falsy(p.vendor)
		assert.same({ 400, "loss" }, { p.feeLimit, p.feeBy })
		Lost(400, 4)
		assert.equal("fees", Plan().vendor)
		assert.matches("giving it up costs", ns.SellHoldText(Plan()))
		knows = true -- disenchanting brings 300: what the minimum profit leaves room for
		assert.same({ 250, "left" }, { Plan().feeLimit, Plan().feeBy })
	end)

	describe("giving up", function()
		local low, hours
		local function Give(o)
			ns.Groups = { IsGear = function() return false end, Similar = function() end, For = function() end, Describes = function() end,
				MinProfit = function() return 0 end, Learn = { Of = function() return hours end, Factor = function() return 1 end } }
			ns.db.sellPrices = o.own and { [7] = o.own } or nil
			local log = {}
			for i = 1, o.fails or 0 do log[i] = { "expired", low, env.time() - i * 9000, env.time() - i * 9000 - 7200 } end
			ns.db.sellHist = { [7] = { id = 7, name = "Gloves", log = log, expired = o.fails or 0, sold = 0, fees = 0, feeN = 0, feesAt = env.time(),
				price = o.sold, lastSold = o.sold and env.time() - 90000 } }
			ns.sell.lows.k = { low = low, list = { { low, 1 } } }
			return ns.SellPlan({ id = 7, name = "Gloves", key = "k", count = o.count or 1, deposit = 10, depositDur = 1 })
		end
		before_each(function() low, hours = 1000, 20 end)

		it("compares the deposits until a sale with what a sale brings on top", function()
			assert.is_falsy(Give({ fails = 5 }).vendor) -- 90 in deposits against 850
			hours = 200 -- 100 posts: 990
			assert.is_falsy(Give({ fails = 1 }).vendor)
			local p = Give({ fails = 2 })
			assert.same({ "odds", 100, 990 }, { p.vendor, p.price, p.odds })
			assert.matches("Vendor it", ns.SellHoldText(p))
			hours = 120 -- 60 posts: 590 for one, 890 for the average of two
			assert.is_falsy(Give({ fails = 3 }).vendor)
			assert.equal("odds", Give({ fails = 3, count = 2 }).vendor)
			assert.equal(900, Give({ fails = 3, count = 2, own = 900 }).price)
		end)

		it("disenchants instead when that brings more, only with Enchanting", function()
			hours, knows = 200, true
			local p = Give({ fails = 3 })
			assert.same({ "odds", 300, 300 }, { p.vendor, p.price, p.deOut })
			assert.matches("Disenchant it", ns.SellHoldText(p))
			ns.DisenchantValue = function() return 960 end
			p = Give({})
			assert.same({ "de", 960 }, { p.vendor, p.price })
			knows = false
			assert.is_falsy(Give({}).vendor)
		end)

		it("a held purchase too: what was paid does not count", function()
			ns.Paid.Add(7, "Gloves", 1, 5000)
			local p = Give({ fails = 3 })
			assert.is_true(p.hold)
			assert.is_falsy(p.vendor)
			hours = 200
			assert.equal("odds", Give({ fails = 3 }).vendor)
		end)

		it("no 80 % floor near your own last sale", function()
			ns.RobustPrice = function(_, o) return o.low, "listing", nil, 2000, 9, "lows" end
			ns.FlipStats = nil
			assert.is_true(ns.SellMarket.SoldNear({ price = 950, history = { price = 1000, lastSold = env.time() } }))
			assert.is_falsy(ns.SellMarket.SoldNear({ price = 890, history = { price = 1000, lastSold = env.time() } }))
			assert.is_falsy(ns.SellMarket.SoldNear({ price = 950, history = { price = 1000, lastSold = env.time() - 15 * 86400 } }))
		end)
	end)

	it("a price of your own stays", function()
		least = nil
		Lost(5000, 9)
		assert.equal(1200, Plan(1200).price)
	end)

	it("counts what ran out or was cancelled, per unit held; a purchase with none left starts anew", function()
		ns.db.open = { { id = 7, name = "Gloves", unit = 1000, at = env.time(), deposit = 30, key = 7 } }
		ns.CancelledPost(7, 1000, "Gloves")
		assert.equal(30, (ns.FeesLost(7, 1)))
		assert.equal(15, (ns.FeesLost(7, 2)))
		ns.Paid.Add(7, "Gloves", 1, 500)
		assert.equal(30, (ns.FeesLost(7, 1))) -- one is still in the bags
		bags = 0
		ns.Paid.Add(7, "Gloves", 1, 500)
		assert.equal(0, (ns.FeesLost(7, 1)))
	end)

	it("estimates once what was lost before it was counted", function()
		local now = env.time()
		ns.UnitDeposit = function() return 12 end
		ns.db.sellHist = { [7] = { id = 7, name = "Gloves", lastSold = now - 500, log = {
			{ "expired", 1000, now - 900, now - 1000 }, { "sold", 1000, now - 500, now - 600 },
			{ "expired", 1000, now - 300, now - 400 }, { "expired", 1000, now - 100, now - 200 } } } }
		local lost, posts = ns.FeesLost(7, 1)
		assert.same({ 24, 2 }, { lost, posts })
	end)

	it("without competition: between what similar ones ask and what yours brought, never at the bare break-even", function()
		env.items[8] = { name = "Vest", sell = 21542, classID = 4, subclassID = 1, equipLoc = "INVTYPE_CHEST", minLevel = 60, ilvl = 65, quality = 2 }
		local refs = {}
		for i, r in ipairs({ 1.86, 1.96, 4.06, 4.06, 10 }) do refs[i] = { name = "Robe", level = 65, value = 21542 * r, vendor = 21542 } end
		local sold = 2.19
		ns.Groups = { IsGear = function() return 4 end, Quality = function() return 2 end, For = function() end, Describes = function() end,
			TypicalRatio = function() return sold end, Similar = function() return 1.96, refs, 3 end, MinProfit = function() return 2000 end,
			Learn = { Factor = function() return 1 end, Of = function() return 10 end } }
		ns.RobustPrice = function() return nil, nil, nil, nil, 0, nil end
		ns.sell.lows.v = { low = 258504, list = {} }
		ns.Paid.Add(8, "Vest", 1, 43700)
		local row = { id = 8, name = "Vest", key = "v", count = 1, deposit = 539 }
		local p = ns.SellPlan(row)
		assert.equal("similar", p.rule)
		assert.is_true(p.price > 63000 and p.price < 66000) -- vendor price x sqrt(4.06 x 2.19)
		assert.is_falsy(p.hold)
		sold = 1 -- yours bring little: the break-even, four more deposits and the minimum profit
		refs[3].value, refs[4].value = 21542 * 1.96, 21542 * 1.96
		p = ns.SellPlan(row)
		assert.is_true(p.price >= p.breakEven + 2000 + 4 * 539)
	end)
end)
