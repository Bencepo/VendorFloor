local wow = require("tests.helpers.wow")

-- Ben, Dec 28: what the day brought, per Snipe, Groups and Crafting (Sell > Statistics).
describe("the daily balance", function()
	local ns, env, db, Stats

	local function Load()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "CraftPlan.lua", "Sales.lua",
			"Sell.lua", "SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua", "GroupsMat.lua", "Stats.lua" }, function(e)
			e.VendorFloorDB = {}
			e.LibStub = false
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			local mock = require("tests.helpers.frames").FrameMock(e)
			mock.methods.SetWidth = function(f, w) f.w = w end
			mock.methods.GetFontString = function(f) f.fs = f.fs or f:CreateFontString() return f.fs end
			mock.methods.GetWidth = function(f) return f.w or 0 end
			mock.methods.GetHeight = function(f) return f.h or 0 end
		end)
		ns.test.Init()
		db, Stats = ns.db, ns.Stats
	end

	before_each(Load)

	local function Today() return env.date("%Y-%m-%d") end

	it("shows nothing as 0: every number is missing until something was booked", function()
		local r = Stats.Data("today")
		for _, key in ipairs({ "snipe", "groups", "craft" }) do
			assert.is_nil(r.rows[key].spent)
			assert.is_nil(r.rows[key].sold)
			assert.is_nil(r.rows[key].profit)
		end
		assert.is_nil(r.earned)
	end)

	it("Snipe: profit against the cost of what sold; disenchant buys have a row of their own", function()
		ns.RecordBuy(7, 4, 4000, 6000, "vendor")
		ns.RecordSale(7, 1, 1500)
		ns.RecordBuy(8, 1, 700, 900, "de")
		local r = Stats.Data("today")
		assert.same({ spent = 4000, sold = 1500, profit = 500, buys = 1, sales = 1, dep = 0 }, r.rows.snipe)
		-- the row of its own: what was spent and the estimate, never a profit
		assert.same({ spent = 700, buys = 1, sales = 0, dep = 0, value = 900 }, r.rows.de)
		assert.equal(4700, r.bought)
		assert.is_nil(r.rows.groups.spent)
		assert.equal(500, r.earned)
		local stock = Stats.Stock()
		assert.same({ units = 3, cost = 3000 }, stock.snipe)
		assert.equal(1, stock.de.units)
		db.detotal.spent = 5000 -- purchases from before the days were kept: no estimate for all of them
		assert.is_nil(Stats.Data("all").rows.de.value)
		assert.equal(5000, Stats.Data("all").rows.de.spent)
	end)

	it("Groups: the group book and the Market Flips, a flip only once", function()
		local row = { group = { name = "Cloth" }, value = 500 }
		ns.shop.Record(row, 30, "Silk", 10, 2000)
		ns.GroupBook.Sold(1, 30, "Silk", 4, 800, 400) -- 4 × 400 × 0.95
		-- "Everything else": booked in the log and in the flip fields
		ns.GroupBook.Bought({ group = { virtual = "rest", name = "Everything else" } }, 40, "Pet", 1, 1000)
		ns.RecordBuy(40, 1, 1000, 3000, "flips")
		ns.GroupBook.Sold("rest", 40, "Pet", 1, 1000, 2000)
		ns.RecordFlipSale(40, 1, 2000)
		ns.RecordBuy(41, 1, 500, 900, "flips")
		ns.RecordFlipDeposit(41, 50)
		local r = Stats.Data("week")
		local g = r.rows.groups
		assert.equal(3500, g.spent)
		assert.equal(1520 + 1900, g.sold)
		assert.equal(1520 - 800 + 1900 - 1000 - 50, g.profit)
		assert.equal(2, g.sales)
		assert.equal(g.profit, r.earned)
		assert.equal(g.profit, r.net)
		assert.equal(g.profit, r.bars[#r.bars].net)
		assert.equal(30, r.best[2].id)
	end)

	local craft = { out = 50, qty = 1, route = "ah", cost = 600, gross = 2000, name = "Elixir",
		parts = { { id = 1, qty = 2, unit = 100, src = "ah" }, { id = 2, qty = 1, unit = 400, src = "vendor" } } }

	local function Run(n)
		ns.ahOpen = true
		ns.ShopOpenItem = function() end
		ns.CraftPlan.ProductPrice = function() return nil end
		ns.CraftPlan.Start(craft, n)
		ns.CraftPlan.Skip()
	end

	it("Crafting: reagents bought in a run, sold products against what they cost", function()
		Run(2)
		assert.is_nil(db.craftStock) -- nothing bought yet: nothing made
		ns.shop.Record({}, 1, "Herb", 4, 520) -- 130 each instead of 100
		assert.same({ 2, 1320 }, { db.craftStock[50][1].units, db.craftStock[50][1].cost })
		local at = env.time()
		assert.equal(1, ns.CraftPlan.Sold(50, 1, 2000, at))
		local r = Stats.Data("today")
		assert.same({ spent = 520, sold = 1900, profit = 1900 - 660, buys = 1, sales = 1, dep = 0 }, r.rows.craft)
		assert.same({ units = 1, cost = 660 }, Stats.Stock().craft)
		assert.equal(1240, db.days[Today()].it[50].net)
	end)

	it("Crafting: an auction posted before the run is not taken; a purchase outside a run counts nowhere", function()
		ns.shop.Record({}, 1, "Herb", 4, 520)
		assert.is_nil(db.days)
		Run(1)
		ns.shop.Record({}, 1, "Herb", 2, 200)
		assert.equal(0, ns.CraftPlan.Sold(50, 1, 2000, env.time() - 3600))
		assert.is_nil(Stats.Data("today").rows.craft.sold)
	end)

	it("a sale from the mail lands in one row: the crafted one does not use up a group purchase", function()
		Run(1)
		ns.shop.Record({}, 1, "Herb", 2, 200)
		ns.shop.Record({ group = { name = "Potions" }, value = 900 }, 50, "Elixir", 1, 800)
		db.open = { { id = 50, name = "Elixir", unit = 2000, qty = 1, at = env.time() } }
		env.AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"
		env.GetInboxNumItems = function() return 1 end
		env.GetInboxHeaderInfo = function() return nil, nil, "x", "Auction successful: Elixir", 1900, 0, 29.99 end
		env.GetInboxInvoiceInfo = function() return "seller", "Elixir", "p", 2000, 2000, 0, 0, 0, 0, 0, 1 end
		ns.salesTest.ScanMail()
		local r = Stats.Data("today")
		assert.equal(1900, r.rows.craft.sold)
		assert.is_nil(r.rows.groups.sold)
		assert.equal(1, Stats.Stock().groups.units)
	end)

	it("follows the period; All takes the totals", function()
		local now = env.time()
		local function key(ago) return env.date("%Y-%m-%d", now - ago * 86400) end
		db.days = { [key(0)] = { sold = 500, soldCost = 300, spent = 300, sales = 1 }, [key(3)] = { cSold = 900, cCost = 400, cSales = 1 },
			[key(20)] = { fSold = 2000, fCost = 1000, fSales = 1 } }
		db.total = { sold = 9000, soldCost = 4000, spent = 6000 }
		assert.equal(200, Stats.Data("today", now).earned)
		assert.equal(700, Stats.Data("week", now).earned)
		assert.equal(1700, Stats.Data("month", now).earned)
		local all = Stats.Data("all", now)
		assert.equal(5000, all.rows.snipe.profit)
		assert.equal(6000, all.rows.snipe.spent)
		assert.is_true(all.partial)
	end)

	it("builds the page: four rows with symbols and the earned line, following the period", function()
		ns.RecordBuy(7, 1, 1000, 1500, "vendor")
		ns.RecordSale(7, 1, 400)
		local f = { body = env.CreateFrame("Frame"), modern = true, summary = env.CreateFrame("Frame") }
		ns.ui = f
		db.statsPeriod = "today"
		ns.BuildStats(f)
		local page = f.stats
		page.w, page.h = 796, 449
		page:Show()
		ns.RefreshStats(true)
		local rows = page.balance.data
		assert.equal(4, #rows)
		assert.equal("Snipe", rows[1].cells[1])
		assert.equal("–", rows[2].cells[2])
		assert.is_truthy(rows[1].cells[4]:find("6s", 1, true))
		assert.equal("Today", page.balance.cols[1].title)
		assert.equal("Earned today", page.total.label.text)
		for _, row in ipairs(rows) do
			assert.is_truthy(row.icon)
			assert.is_truthy(row.tip()[1])
		end
		page.total.scripts.OnEnter(page.total)
		db.statsPeriod = "week"
		ns.RefreshStats(true)
		assert.equal("Week", page.balance.cols[1].title)
		assert.equal("Earned this week", page.total.label.text)
		db.statsView = "sells"
		ns.RefreshStats(true)
		assert.is_false(page.balance:IsShown())
		assert.is_false(page.total:IsShown())
	end)

	it("Groups: deposits lost come off the profit; what was before is booked once from the log", function()
		local now = env.time()
		ns.db.paid = { ["9:Vest of the Owl"] = { { 1, 1000, now, 3 } }, ["8:Ring"] = { { 1, 1000, now, "rest" } } }
		ns.GroupBook.Fee("9:Vest of the Owl", 9, "Vest of the Owl", 40)
		ns.GroupBook.Fee("8:Ring", 8, "Ring", 40) -- Market Flips count theirs themselves
		ns.GroupBook.Fee("7:None", 7, "None", 40)
		local r = Stats.Data("today")
		assert.equal(40, r.rows.groups.dep)
		assert.equal(-40, r.net)

		db.groupBook = { names = {}, last = 3, log = {
			"buy;" .. now - 900 .. ";3;9;1;1000;3000;8.0;Vest of the Owl",
			"sold;" .. now - 300 .. ";3;9;1;1000;2850;;Vest of the Owl" } }
		local function Ended(kind, posted, name) return ("%s;9;3000;%d;%d;0;low;1;2000;%s"):format(kind, now, posted, name) end
		db.sellLog = { Ended("expired", now - 800, "Vest of the Owl"), Ended("cancelled", now - 700, "Vest of the Owl"),
			Ended("sold", now - 600, "Vest of the Owl"), Ended("expired", now - 1000, "Vest of the Owl"), -- before the purchase
			Ended("expired", now - 200, "Vest of the Owl"), Ended("expired", now - 800, "Vest of the Bear") }
		ns.GroupBook.BackFees()
		ns.GroupBook.BackFees()
		assert.equal(4, #db.groupBook.log)
		assert.equal(200, Stats.Data("today").rows.groups.dep)
	end)
end)
