local wow = require("tests.helpers.wow")

-- Ben, Jan 1: no weapon and no blue item for days. Their groups' low quarter was the vendor price, or far below
-- what the item itself costs. They are valued by their own daily lows now.
describe("groups: weapons and blues by their own price", function()
	local ns, env, G, db, today

	local function Item(id, name, quality, classID, sub, loc)
		env.items[id] = { name = name, quality = quality, sell = 1000, classID = classID, subclassID = sub, equipLoc = loc, minLevel = 30, ilvl = 35 }
	end

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua",
			"Sell.lua", "SellRows.lua", "Search.lua", "Lists.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua", "GroupsMat.lua",
			"GroupScan.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			require("tests.helpers.frames").FrameMock(e)
		end)
		ns.test.Init()
		G, db = ns.Groups, ns.db
		today = math.floor(env.time() / 86400)
		db.lowDays = {}
		db.suffixText = { locale = "enUS", text = { [11] = " of the Monkey", [12] = " of the Owl" } }
		Item(1, "Axe", 2, 2, 0, "INVTYPE_WEAPON")
		Item(2, "Blue Axe", 3, 2, 0, "INVTYPE_WEAPON")
		Item(3, "Vest", 2, 4, 2, "INVTYPE_CHEST")
		Item(4, "Cheap Axe", 2, 2, 0, "INVTYPE_WEAPON")
	end)

	local function Row(id, name, low, suffix)
		return { key = { itemID = id, itemLevel = 35, itemSuffix = suffix or 0, battlePetSpeciesID = 0 }, name = name, low = low, qty = 1 }
	end

	local function Days(id, suffix, ...)
		local days = {}
		for i, v in ipairs({ ... }) do days[today - i + 1] = v end
		db.lowDays[ns.DealKey(Row(id, "", 1, suffix).key)] = days
	end

	-- others of its kind, five and more: what most of them cost (here up to the ratio top)
	local function Group(type, q, top)
		local g = G.Save(nil, { name = "G", text = "", type = type, min = 0, max = 0, useful = false, qmin = q, qmax = q })
		for i = 1, 8 do g.samples["9" .. i .. ":35:0:0"] = { ratio = i <= 2 and 1 or top or 20, at = env.time(), q = q or 2, sx = "" } end
		return g
	end

	it("a weapon above its group's low quarter is a find below its own price", function()
		local group = Group("1h")
		local list = { Row(1, "Axe of the Monkey", 1500, 11), Row(4, "Cheap Axe of the Monkey", 900, 11) }
		assert.same({}, G.Candidates(group, { list[1] }, 1, 5))
		Days(1, 11, 1500, 3000, 3200, 2900)
		local c = G.Candidates(group, list, 1, 5)[1]
		assert.equal("Axe of the Monkey", c.name)
		assert.is_true(c.leads)
		assert.equal(2950, c.market)
		assert.equal(2950, c.price) -- the cheap axe next to it is another weapon: no rival
	end)

	it("the next one of the same item still limits the price", function()
		local group = Group("1h")
		Days(1, 11, 3000, 3000, 3200)
		local row = Row(1, "Axe of the Monkey", 1500, 11)
		row.ladder = { { 1500, 1 }, { 2000, 1 } }
		assert.equal(2000, G.Candidates(group, { row }, 1, 5)[1].price)
	end)

	it("a row that names no suffix number gets the price of its suffix, never the mixed one", function()
		Days(1, 0, 100, 100, 100)
		Days(1, 11, 3000, 3000, 3200)
		local key = Row(1, "", 1).key
		assert.same({ 3000, 3, true }, { G.OwnValue(1, key, "Axe of the Monkey") })
		assert.is_nil((G.OwnValue(1, key, "Axe of the Owl")))
		assert.is_nil((G.OwnValue(1, key, "Axe of Unknown")))
	end)

	it("fantasy prices: wild from day to day, or far above its kind", function()
		local list = { Row(1, "Axe of the Monkey", 90000, 11) }
		Days(1, 11, 90000, 251000, 82000, 239000, 183000, 90000)
		assert.same({}, G.Candidates(Group("1h"), list, 1, 5))
		-- steady, but three quarters of its kind cost up to 4 x vendor
		Days(1, 11, 200000, 200000, 200000)
		assert.same({}, G.Candidates(Group("1h", 2, 4), list, 1, 5))
		list[1].low = 2000
		local c = G.Candidates(Group("1h", 2, 4), list, 1, 5)[1]
		assert.equal(4000, c.price)
		assert.equal(200000, c.market)
		-- too few others to tell
		assert.same({}, G.Candidates(G.Save(nil, { name = "E", text = "", type = "1h", min = 0, max = 0, useful = false }), list, 1, 5))
	end)

	it("a blue needs no group price; with two days only capped", function()
		local group = Group("1h", 3)
		local row = Row(2, "Blue Axe", 5000)
		Days(2, 0, 5000, 9000, 9500)
		assert.equal(9000, G.Candidates(group, { row }, nil, 1)[1].price)
		Days(2, 0, 9000, 9500)
		assert.same({}, G.Candidates(group, { row }, nil, 1))
		assert.same({}, G.Candidates(group, { row }, 4, 5)) -- the group's value, as before
	end)

	it("green armour stays with its group's value", function()
		local group = Group("a:2")
		Days(3, 11, 9000, 9000, 9000)
		assert.same({}, G.Candidates(group, { Row(3, "Vest of the Monkey", 1500, 11) }, 1, 5))
		assert.equal(2000, G.Candidates(group, { Row(3, "Vest of the Monkey", 1500, 11) }, 2, 5)[1].price)
	end)

	it("the full scan stores the low of each suffix once", function()
		local e = { level = 35 }
		G.Scan.Store(Row(1, "Axe of the Monkey", 1500), e)
		assert.equal(1500, db.lowDays["1:35:11:0"][ns.test.Today and ns.test.Today() or today])
		assert.is_true(e.stored)
		G.Scan.Store(Row(1, "Axe", 900), {})
		assert.is_nil(db.lowDays["1:35:0:0"])
	end)
end)
