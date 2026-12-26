local wow = require("tests.helpers.wow")

-- Ben, Dec 26: "Acrobatic Staff of the Beast" said "vendor" with a live low of 1g 50s 0c and a
-- break-even of 89s 39c.
describe("Sell tab: a live low that pays", function()
	local ns, env

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua",
			"Sell.lua", "SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		ns.test.Init()
		env.items[3185] = { name = "Acrobatic Staff", quality = 2, sell = 8088, classID = 2, subclassID = 10,
			equipLoc = "INVTYPE_2HWEAPON", minLevel = 34, ilvl = 34 }
		ns.Groups.Similar = function() end
		ns.Groups.Describes = function() return { id = 3185 } end
		ns.Groups.Cap = function() return 8500, { name = "Staff of the Beast" }, 2 end -- a cheaper substitute
	end)

	local function Plan(low, variant)
		local row = { key = "staff", id = 3185, count = 1, deposit = 404, name = "Acrobatic Staff of the Beast",
			variant = variant, itemKey = { itemID = 3185, itemLevel = 34, itemSuffix = 14331, battlePetSpeciesID = 0 } }
		ns.sell.lows[row.key] = { low = low, list = { { low, 1 } }, units = 1, auctions = 1, at = 0 }
		return ns.SellPlan(row)
	end

	it("is matched: 1g 50s, 1g 42s 50c after the cut, not the vendor", function()
		for _, variant in ipairs({ true, false }) do
			local p = Plan(15000, variant or nil)
			assert.equal(8939, p.breakEven)
			assert.equal(15000, p.price)
			assert.equal("low", p.rule)
			assert.is_nil(p.vendor)
			assert.is_false(p.hold)
			assert.equal(14250, math.floor(p.price * ns.AH_CUT * p.post + 0.5))
		end
	end)

	it("beats the history, your sell rate and a market value at the vendor level", function()
		ns.db.lowDays = ns.db.lowDays or {}
		ns.db.lowDays["3185:34:14331:0"] = { [math.floor(os.time() / 86400)] = 8500 }
		ns.db.sales = { [3185] = { firstN = 0, expired = 20, posts = 20, sold = 0, units = 0 } }
		local p = Plan(15000)
		assert.equal(15000, p.price)
		assert.is_nil(p.vendor)
		assert.is_false(p.hold)
	end)

	it("a flip purchase needs its break-even only", function()
		ns.db.flipBought = { [3185] = { units = 1, cost = 8100, value = 20000 } }
		local p = Plan(9000, true)
		assert.equal(9000, p.price)
		assert.equal("low", p.rule)
		assert.is_false(p.hold)
	end)

	it("your own price still wins, and a low that does not pay changes nothing", function()
		local p = Plan(8900, true) -- under the break-even
		assert.are_not.equal("low", p.rule)
		ns.db.sellPrices = { [ns.OwnKey({ id = 3185, variant = true, name = "Acrobatic Staff of the Beast" })] = 20000 }
		p = Plan(15000, true)
		assert.equal(20000, p.price)
		assert.equal("yours", p.rule)
	end)
end)
