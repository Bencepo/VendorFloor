local wow = require("tests.helpers.wow")

-- Ben, Dec 26: a row held at the vendor price offers to buy the cheaper listings of exactly this
-- item, but only when that pays.
describe("Sell tab: buy below a vendor verdict", function()
	local ns, env, db, AH, bags, S, today, opened, marked

	local function Row()
		for _, r in ipairs(ns.SellScan()) do if r.id == 7000 then return r end end
	end

	-- listings of others { unit, units }, cheapest first
	local function Answer(list)
		ns.SellSearch(Row())
		rawset(AH, "GetNumCommoditySearchResults", function() return #list end)
		rawset(AH, "GetCommoditySearchResultInfo", function(_, i)
			return { unitPrice = list[i][1], quantity = list[i][2], numOwnerItems = 0 }
		end)
		ns.sellTest.OnEvent(nil, "COMMODITY_SEARCH_RESULTS_UPDATED", 7000)
		local row = Row()
		ns.SellPlan(row)
		return row
	end

	-- daily lows of the last days
	local function Lows(value)
		db.lowDays = { [ns.PlainKey(7000)] = { [today - 2] = value, [today - 1] = value, [today] = value } }
	end

	before_each(function()
		bags, opened, marked = {}, nil, nil
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua",
			"Sell.lua", "SellRows.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			rawset(e.Enum, "ItemCommodityStatus", { Unknown = 0, Item = 1, Commodity = 2 })
			e.C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end,
				GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
			}
			e.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
		end)
		ns.test.Init()
		db, S, AH = ns.db, ns.sell, env.C_AuctionHouse
		today = math.floor(env.time() / 86400)
		env.items[7000] = { name = "Silk Cloth", quality = 1, sell = 10000, stack = 200 }
		bags[1] = { itemID = 7000, stackCount = 4, hyperlink = "item:7000", iconFileID = 1 }
		AH.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end
		AH.GetItemCommodityStatus = function() return 2 end
		AH.SendSearchQuery = function() end
		AH.IsThrottledMessageSystemReady = function() return true end
		AH.CalculateCommodityDeposit = function(_, _, qty) return 10 * qty end
		ns.ahOpen = true
		ns.BuySearchItem = function(id) opened = id end
		ns.BuyMark = function(id, below) marked = { id, below } end
	end)

	it("offers it when it pays, with the right numbers, and opens the search", function()
		Lows(20000)
		local row = Answer({ { 10500, 3 }, { 20000, 50 } })
		assert.equal("market", row.plan.vendor)
		S.sel = row
		assert.equal("Skip · vendor it", (ns.SellActionState()))
		local o = ns.SellRestock(row)
		-- 7 posted at 19000 after the cut, 31500 paid, 70 deposits, against 4 x 10000 at the vendor
		assert.same({ 20000, 3, 31500, 70, 7 * 19000 - 31500 - 70 - 40000 },
			{ o.target, o.units, o.cost, o.deposit, o.extra })
		assert.equal("lows", o.evidence)
		assert.truthy(ns.SellRestockText(o):find("Buy 3 below · sell at " .. ns.Money(20000), 1, true))
		assert.truthy(ns.SellRestockText(o):find(ns.Gain(o.extra), 1, true))
		assert.is_true(ns.SellRestockClick(row))
		assert.equal(7000, opened)
		assert.same({ 7000, 20000 }, marked)
		assert.equal(row.key, S.restock)
		assert.is_nil(S.lows[row.key])
		-- the purchases are done: the low is the target now, and the row is posted at it
		row = Answer({ { 20000, 50 } })
		assert.is_nil(row.plan.vendor)
		assert.equal(20000, row.plan.price)
		assert.is_nil(ns.SellRestock(row))
	end)

	it("no offer for a small gain", function()
		Lows(12000) -- 7 x 11400 - 31500 - 70 is less than 1g over 4 x 10000
		local row = Answer({ { 10500, 3 }, { 12000, 50 } })
		local o, why, extra, need = ns.SellRestock(row)
		assert.is_nil(o)
		assert.equal("gain", why)
		assert.equal(10000, need)
		assert.is_true(extra < need)
		assert.equal("No buy offer: gain too small (" .. ns.Gain(extra) .. ", needed " .. ns.Money(need) .. ").",
			ns.SellRestockWhy(row, why, extra, need))
	end)

	it("no offer when too much would have to be bought", function()
		Lows(20000)
		local row = Answer({ { 10500, 13 }, { 20000, 50 } }) -- more than 3 x 4
		local o, why, n, most = ns.SellRestock(row)
		assert.is_nil(o)
		assert.same({ "toomany", 13, 12 }, { why, n, most })
		assert.equal("No buy offer: too many to buy (13 units, at most 12).", ns.SellRestockWhy(row, why, n, most))
		assert.is_not_nil(ns.SellRestock(Answer({ { 10500, 12 }, { 20000, 50 } })))
	end)

	it("no offer without a value, or with a target above it", function()
		local row = Answer({ { 10500, 3 }, { 20000, 50 } })
		-- this search's low is the only value: nothing says it sells
		assert.same({ nil, "noevidence", 20000 }, { ns.SellRestock(row) })
		Lows(15000)
		row = Answer({ { 10500, 3 }, { 20000, 50 } })
		assert.same({ nil, "above", 20000, 15000 }, { ns.SellRestock(row) })
		assert.truthy(ns.SellRestockWhy(row, "above", 20000, 15000):find(ns.Money(20000), 1, true))
	end)

	it("no offer without evidence of a sale", function()
		Lows(20000)
		local row = Answer({ { 10500, 3 }, { 20000, 50 } })
		-- only one day of lows (this search's), no sale of yours
		row.plan.robustDays = 1
		assert.same({ nil, "noevidence", 20000 }, { ns.SellRestock(row) })
	end)

	it("says why there is no offer: nothing below, nothing above the vendor level, slow, unsearched", function()
		Lows(20000)
		local row = Answer({ { 20000, 50 } })
		row.plan.vendor, row.plan.hold, row.plan.vendorPrice, row.plan.rule = "market", true, 10000, "vendor"
		assert.same({ nil, "nobelow" }, { ns.SellRestock(row) })
		row = Answer({ { 10500, 3 } })
		assert.same({ nil, "notarget" }, { ns.SellRestock(row) })
		row.plan.slow = 0.1
		assert.same({ nil, "slow" }, { ns.SellRestock(row) })
		row.plan.slow, row.plan.vendor = nil, "substitute"
		assert.same({ nil, "substitute" }, { ns.SellRestock(row) })
		row.plan.vendor = "market"
		S.lows[row.key] = nil
		assert.same({ nil, "unsearched" }, { ns.SellRestock(row) })
		for _, why in ipairs({ "slow", "substitute", "unsearched", "variant", "novalue", "notarget", "nobelow" }) do
			assert.truthy(ns.SellRestockWhy(row, why):find("^No buy offer"), why)
		end
	end)
end)
