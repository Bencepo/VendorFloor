local wow = require("tests.helpers.wow")

-- Ben, Dec 28: buying more of an item at a higher price raises its break-even.
describe("what you paid on the Buy side", function()
	local ns, env

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		ns.test.Init()
		env.items[7] = { name = "Gloves", sell = 95 }
	end)

	it("raises the break-even with each dearer purchase, a cheaper one lowers it", function()
		assert.equal(100, (ns.BreakEven(7, 0, 1, 7, 1)))
		ns.Paid.Add(7, "Gloves", 1, 950)
		local price, basis, unit, paid = ns.BreakEven(7, 0, 1, 7, 1)
		assert.same({ 1000, "flip", 950, 950 }, { price, basis, unit, paid })
		ns.Paid.Add(7, "Gloves", 1, 1900)
		assert.equal(1500, (ns.BreakEven(7, 0, 1, 7, 2)))
		-- a third one you had anyway counts at the vendor price
		assert.equal(math.ceil((950 + 1900 + 95) / 3 / 0.95), (ns.BreakEven(7, 0, 1, 7, 3)))
		-- only one left in the bags: the last bought
		assert.equal(2000, (ns.BreakEven(7, 0, 1, 7, 1)))
	end)

	it("the book of the groups: what was bought through one and what it brought", function()
		local group = { name = "Belts", folder = "Rogue" }
		local row = { id = 7, name = "Gloves of the Bear", group = group, price = 3000 }
		ns.shop.Record(row, 7, row.name, 1, 1900)
		ns.shop.Record({ id = 7, name = "Gloves" }, 7, "Gloves", 1, 100) -- no group: not in it
		assert.equal(1, group.uid)
		local book = ns.db.groupBook
		assert.equal("Rogue / Belts", book.names[1])
		assert.equal(1, #book.log)
		assert.truthy(book.log[1]:find("^buy;%d+;1;7;1;1900;3000;[%d.]*;Gloves of the Bear$"))
		group.name = "Belts 2"
		ns.shop.Record(row, 7, row.name, 1, 2100)
		assert.equal("Rogue / Belts 2", book.names[1])
		ns.Paid.Take("7:Gloves of the Bear", 1, function(uid, n, cost) ns.GroupBook.Sold(uid, 7, row.name, n, cost, 3000) end)
		assert.truthy(book.log[3]:find("^sold;%d+;1;7;1;1900;2850;;Gloves of the Bear$"))
	end)

	it("averages with Market Flips of the item", function()
		ns.db.flipBought = { [7] = { units = 1, cost = 950, value = 3000 } }
		ns.Paid.Add(7, "Gloves", 1, 1900)
		assert.equal(1500, (ns.BreakEven(7, 0, 1, 7, 2)))
	end)

	it("a suffix keeps its own book; sales and 90 days clear it", function()
		ns.Paid.Add(7, "Gloves of the Bear", 1, 1900)
		assert.equal(100, (ns.BreakEven(7, 0, 1, 7, 1)))
		assert.equal(2000, (ns.BreakEven(7, 0, 1, "7:Gloves of the Bear", 1)))
		ns.Paid.Take("7:Gloves of the Bear", 1)
		assert.is_nil(ns.db.paid["7:Gloves of the Bear"])
		ns.Paid.Add(7, "Gloves", 20, 2000)
		ns.Paid.Take(7, 5)
		assert.same({ 15, 1500 }, { ns.Paid.Of(7, 100) })
		assert.equal(15, (ns.Paid.Of(7, 100, env.time() + 60 * 86400)))
		assert.equal(0, (ns.Paid.Of(7, 100, env.time() + 91 * 86400)))
	end)

	it("what left for a merchant is out of the books, bought back it returns with its cost", function()
		ns.Paid.Add(7, "Gloves", 3, 3000, 1000, 5)
		ns.db.paid[7][1][3] = env.time()
		local gone = ns.Paid.Out(7, 2)
		assert.same({ 1, 1000 }, { ns.Paid.Of(7, 9) })
		ns.Paid.Back(7, gone, 1)
		assert.same({ 2, 2000 }, { ns.Paid.Of(7, 9) })
		assert.equal(5, ns.db.paid[7][1][4])
		ns.Paid.Out(7, 50)
		assert.is_nil(ns.db.paid[7])
		assert.is_nil(ns.Paid.Out(7, 1))
	end)

	it("the auction bought is no longer the current low of the item", function()
		local key = { itemID = 7, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
		local pk = ns.DealKey(key)
		ns.db.lows = { [pk] = { 1900, env.time() } }
		ns.shop.Record({ id = 7, name = "Gloves", key = key }, 7, "Gloves", 1, 2500) -- a dearer one: the low is still there
		assert.truthy(ns.db.lows[pk])
		ns.shop.Record({ id = 7, name = "Gloves", key = key }, 7, "Gloves", 1, 1900)
		assert.is_nil(ns.db.lows[pk])
	end)

	it("a new book of the groups takes no lost deposits from the old log", function()
		ns.db.groupBook = nil
		ns.shop.Record({ id = 7, name = "Gloves", group = { name = "Belts" }, price = 3000 }, 7, "Gloves", 1, 1900)
		assert.is_true(ns.db.groupBook.fees)
	end)
end)
