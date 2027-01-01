local wow = require("tests.helpers.wow")

-- Ben, Dec 31: "7 days are too long for tied-up capital, go down to 3".
describe("tied-up capital", function()
	local ns, env, bags, fails, cap, ratio, robust, lowest
	local ID, NAME = 10061, "Turban of Shadow Wrath"
	local function Link(name) return "|cff1eff00|Hitem:" .. ID .. "|h[" .. name .. "]|h|r" end

	before_each(function()
		bags, fails, cap, ratio, robust, lowest = {}, 0, nil, nil, nil, nil
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Basket.lua", "Sales.lua",
			"Sell.lua", "SellRows.lua", "Tooltip.lua", "Cheapest.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			e.C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end,
				GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
				GetContainerItemID = function(bag, slot) return bag == 0 and bags[slot] and bags[slot].itemID or nil end,
				UseContainerItem = function() end, PickupContainerItem = function() end,
			}
		end)
		ns.test.Init()
		env.items[ID] = { name = "Turban", sell = 7661, classID = 4, subclassID = 1, equipLoc = "INVTYPE_HEAD", minLevel = 46, ilvl = 51, quality = 2 }
		ns.KnowsDisenchant = function() return true end
		ns.HasEnchanting = function() return true end
		ns.DisenchantValue = function() return 9132 end
		ns.Groups = { IsGear = function() return 4 end, For = function() end, MinProfit = function() return 5000 end,
			Similar = function() if ratio then return ratio, { { name = "x", level = 50, value = ratio * 7661, vendor = 7661 } }, 1 end end,
			Describes = function() return cap and {} or nil end, Cap = function() return cap, { name = "y", level = 50, value = cap }, 1 end,
			Quality = function() return 2 end, TypicalRatio = function() return 2 end,
			Learn = { Of = function() return 9 end, Factor = function() return 1 end } }
		ns.SellHistory = function() return { fails = fails, limit = nil, lowest = lowest } end
		local real = ns.RobustPrice
		ns.RobustPrice = function(id, o)
			if robust == nil then return real(id, o) end
			if o.low then return o.low, "listing", nil, robust, 4, "lows" end
			return robust, "robust", nil, robust, 4, "lows"
		end
	end)

	local PK
	local function Row() return { key = "t", id = ID, count = 1, deposit = 383, name = NAME, variant = true, link = Link(NAME),
		itemKey = { itemID = ID, itemLevel = 51, itemSuffix = 5, battlePetSpeciesID = 0 } } end
	-- lows: { [days ago] = price }
	local function Plan(low, lows)
		PK = ns.DealKey(Row().itemKey)
		ns.db.lowDays = { [PK] = {} }
		for ago, v in pairs(lows or {}) do ns.db.lowDays[PK][math.floor(env.time() / 86400) - ago] = v end
		ns.sell.lows.t = low and { low = low, list = { { low, 1 } } } or { list = {} }
		return ns.SellPlan(Row())
	end
	local function Buy(days, cost) ns.Paid.Add(ID, NAME, 1, cost, env.time() - days * 86400) end

	it("goes up at the low when every day since the purchase was below cost", function()
		Buy(3, 50000)
		robust = 40000
		local p = Plan(30000, { [3] = 50000, [2] = 32000, [1] = 31000, [0] = 30000 })
		assert.is_false(p.hold)
		assert.is_nil(p.vendor)
		assert.equal(30000, p.price)
		assert.equal("low", p.fell)
		assert.equal(50000 - 28500, p.loss)
		assert.equal(50000, p.cost) -- the real numbers stay in the columns
		assert.is_true(p.breakEven > 50000)
		assert.truthy(ns.SellPriceNote(p):find("at a loss of", 1, true))
	end)

	it("is held before 3 days, with one good day, or with the purchase as the only low", function()
		robust = 40000
		Buy(2, 50000)
		assert.is_true(Plan(30000, { [1] = 31000, [0] = 30000 }).hold)
		ns.db.paid = nil
		Buy(3, 50000)
		assert.is_true(Plan(30000, { [2] = 32000, [1] = 90000, [0] = 30000 }).hold)
		assert.is_true(Plan(30000, { [3] = 50000, [0] = 30000 }).hold)
	end)

	it("nobody else lists it and three ran out: down step by step, no merchant yet", function()
		Buy(3, 117783)
		fails, lowest = 3, 124400
		local p = Plan(nil, {})
		assert.equal("tries", p.fell)
		assert.is_nil(p.vendor)
		assert.is_false(p.hold)
		assert.is_true(p.price <= 105740 and p.price > 100000)
		lowest = p.price
		assert.is_true(Plan(nil, {}).price < lowest)
		-- after two tries: still at its break-even
		fails, lowest = 2, 124400
		assert.is_nil(Plan(nil, {}).fell)
	end)

	it("a low worth less than disenchanting: disenchant it", function()
		Buy(4, 50000)
		robust = 9000
		local p = Plan(8000, { [2] = 8100, [1] = 8000, [0] = 8000 })
		assert.equal("low", p.fell)
		assert.is_truthy(p.vendor)
		assert.equal(9132, p.deOut)
		assert.is_nil((ns.SellRestock(Row())))
	end)

	it("a price of your own stays", function()
		Buy(5, 50000)
		ns.db.sellPrices = { [ID .. ":" .. NAME] = 90000 }
		local p = Plan(30000, { [2] = 30000, [1] = 30000, [0] = 30000 })
		assert.equal(90000, p.price)
		assert.is_nil(p.fell)
	end)

	it("the hold below the usual price ends after 3 days with a lower low", function()
		robust = 100000
		assert.is_true(Plan(60000, { [2] = 100000, [1] = 60000, [0] = 60000 }).hold)
		local p = Plan(60000, { [2] = 61000, [1] = 60000, [0] = 60000 })
		assert.is_false(p.hold)
		assert.equal(60000, p.price)
		assert.truthy(p.opened)
	end)

	-- Ben, Jan 1: 6 of 164 posts above 1.5 times the price a piece was bought for were sold
	describe("a lone high price", function()
		local function Counted(price, days)
			local at = env.time() - (days or 0) * 86400
			ns.db.groupBook = { names = {}, last = 1, fees = true, log = { "buy;" .. at .. ";1;" .. ID .. ";1;20000;" .. price .. ";8.0;" .. NAME } }
			Buy(days or 0, 20000)
		end

		it("is not matched: the piece asks 1.2 times what it was counted with", function()
			Counted(30000)
			local p = Plan(60000)
			assert.equal(36000, p.price)
			assert.equal(60000, p.topped)
			assert.is_false(p.hold)
			assert.equal("below a lone high price", (ns.SellPriceNote(p)))
			assert.equal(45000, Plan(45000).price) -- up to 1.5 times it is matched
		end)

		it("goes further down after tries, also below the counted price", function()
			Counted(30000)
			ns.SellHistory = function() return { fails = 2, failed = 31000, limit = 25000, lowest = 31000 } end
			assert.equal(25000, Plan(60000).price)
			ns.FeesLost = function() return 90000, 7 end -- lost at the high price: no reason to give it up now
			assert.is_nil(Plan(60000).vendor)
		end)

		it("a price near the counted one is enough, whatever it usually costs", function()
			Counted(30000)
			robust = 45000
			assert.is_false(Plan(27000).hold)
			ns.db.groupBook.log = {}
			assert.is_true(Plan(27000).hold) -- under 80 % of 45000
		end)

		it("keeps the price when yours sold there, without a purchase, and never goes below the cost", function()
			Counted(30000)
			ns.SellHistory = function() return { fails = 0, price = 55000 } end
			assert.equal(60000, Plan(60000).price)
			ns.SellHistory = function() return { fails = 0 } end
			ns.db.paid = nil
			assert.equal(60000, Plan(60000).price)
			Counted(10000)
			local p = Plan(60000)
			assert.equal(p.breakEven, p.price)
			ns.db.groupBook.log[1] = ns.db.groupBook.log[1]:gsub("^buy;%d+", "buy;" .. (env.time() - 15 * 86400))
			assert.is_nil(ns.GroupBook.Target(ID, NAME)) -- too old
		end)
	end)
end)
