local wow = require("tests.helpers.wow")

-- Ben, Dec 29: "Duskwoven Turban of Shadow Wrath", 11g 78s paid, was to be disenchanted for 91s: "that must
-- never happen". Every way to a merchant or a disenchant, over many prices.
describe("never at a loss without proof", function()
	local ns, env, bags, fails, cap, ratio, robust
	local ID, NAME = 10061, "Turban of Shadow Wrath"
	local function Link(name) return "|cff1eff00|Hitem:" .. ID .. "|h[" .. name .. "]|h|r" end

	before_each(function()
		bags, fails, cap, ratio, robust = {}, 0, nil, nil, nil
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
		ns.SellHistory = function() return { fails = fails, limit = nil } end
		local real = ns.RobustPrice
		ns.RobustPrice = function(id, o)
			if robust == nil then return real(id, o) end
			if o.low then return o.low, "listing", nil, robust, 4, "lows" end
			return robust, "robust", nil, robust, 4, "lows"
		end
	end)

	local function Plan(low, fees)
		ns.db.sellHist = { [ID .. ":" .. NAME] = { id = ID, name = NAME, log = {}, fees = fees, feeN = 2, feesAt = env.time() } }
		ns.sell.lows.t = low and { low = low, list = { { low, 1 } } } or { list = {} }
		return ns.SellPlan({ key = "t", id = ID, count = 1, deposit = 383, name = NAME, variant = true, link = Link(NAME),
			itemKey = { itemID = ID, itemLevel = 51, itemSuffix = 5, battlePetSpeciesID = 0 } })
	end

	it("holds or posts it at every price, whatever other data says", function()
		ns.Paid.Add(ID, NAME, 1, 117783)
		local seen = 0
		for _, value in ipairs({ 0, 8000, 60000, 104909, 200000 }) do
			robust = value > 0 and value or nil
			for _, c in ipairs({ 0, 5000, 9000, 50000 }) do
				cap = c > 0 and c or nil
				for _, r in ipairs({ 0, 1, 1.2, 5 }) do
					ratio = r > 0 and r or nil
					for _, low in ipairs({ 0, 100, 7000, 8000, 9500, 50000, 124386, 300000 }) do
						for _, f in ipairs({ 0, 1, 2 }) do
							fails = f
							local p = Plan(low > 0 and low or nil, 766)
							assert.is_nil(p.vendor)
							assert.is_nil(p.deOut)
							-- never posted below what it cost either
							assert.is_true(not p.price or p.hold or p.price >= p.breakEven)
							seen = seen + 1
						end
					end
				end
			end
		end
		assert.is_true(seen > 1900)
	end)

	it("one cheap listing is no reason, however often it ran out, while its usual price is higher", function()
		ns.Paid.Add(ID, NAME, 1, 117783)
		robust, fails = 104909, 9
		local p = Plan(8000, 766)
		assert.is_nil(p.vendor)
		assert.is_true(p.hold)
		assert.is_true(p.kept > 100000)
		local _, price = ns.SellColumns({ key = "t", id = ID, count = 1, deposit = 383, name = NAME, variant = true, link = Link(NAME),
			itemKey = { itemID = ID, itemLevel = 51, itemSuffix = 5, battlePetSpeciesID = 0 } })
		assert.truthy(price:find("below cost", 1, true))
	end)

	it("is given up with proof: three tries, and even the usual price brings no more", function()
		ns.Paid.Add(ID, NAME, 1, 12000)
		robust = 8000
		fails = 2
		assert.is_nil(Plan(8000).vendor)
		fails = 3
		local p = Plan(8000)
		assert.is_truthy(p.vendor)
		assert.equal(9132, p.deOut)
		-- the deposits lost are as much as the loss
		fails, robust = 0, 14000
		assert.equal("fees", Plan(14000, 2900).vendor)
	end)

	it("the merchant's button and the basket leave the variant bought to sell alone", function()
		ns.db.bought = { [ID] = { units = 1, cost = 7000 } }
		ns.db.deBasket = { [ID] = 1 }
		bags[1] = { itemID = ID, stackCount = 1, hyperlink = Link(NAME) }
		ns.Paid.Add(ID, NAME, 1, 117783)
		assert.equal(0, ns.SellableUnits())
		assert.equal(0, #ns.basketTest.Contents())
		bags[2] = { itemID = ID, stackCount = 1, hyperlink = Link("Turban of the Bear") }
		assert.equal(1, ns.SellableUnits())
		assert.equal(2, ns.basketTest.Contents()[1].slot)
		-- a name that is not there yet: not touched
		bags[2].hyperlink = nil
		assert.equal(0, ns.SellableUnits())
	end)

	it("the cheapest bag items count what you paid", function()
		ns.Paid.Add(ID, NAME, 1, 117783)
		local it = ns.Cheap.Value({ id = ID, link = Link(NAME), count = 1, quality = 2, classID = 4 })
		assert.equal(117783, it.value)
		assert.equal("paid", it.source)
		assert.is_true(ns.Cheap.Warns(it))
	end)
end)
