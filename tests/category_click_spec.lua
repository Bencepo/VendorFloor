local wow = require("tests.helpers.wow")

-- The category tree on the Buy side (Ben, Dec 24): a click opens or closes a category or picks a
-- leaf, without a search; the search runs on the Search button, Enter or a double-click.
describe("Buy side category tree", function()
	local ns, env, S, sent, queries

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua", "Auctions.lua" },
			function(e)
				e.VendorFloorDB = { tab = "vendor" }
				e.VendorFloorCharDB = { side = "shop" }
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			end)
		ns.test.Init()
		ns.ahOpen = true
		S = ns.shop
		sent, queries = 0, {}
		env.C_AuctionHouse.SendBrowseQuery = function(q)
			sent = sent + 1
			queries[#queries + 1] = q
		end
		local weapons = { name = "Weapons", path = "1", depth = 0, filters = { { classID = 2 } } }
		local swords = { name = "Swords", path = "1.1", depth = 1, parent = weapons, filters = { { classID = 2, subClassID = 7 } } }
		weapons.children = { swords }
		S.nodes = { weapons }
		S.weapons, S.swords = weapons, swords
		env.now = 10
	end)

	local function Flush()
		env.now = env.now + 1
		ns.Tick()
	end

	it("a click on a category opens and closes it without a query", function()
		S.TreeClick(S.weapons, "LeftButton")
		assert.is_true(S.expanded["1"])
		assert.is_nil(S.node)
		S.TreeClick(S.weapons, "LeftButton")
		assert.is_false(S.expanded["1"])
		Flush()
		assert.equal(0, sent)
		assert.is_nil(S.inflight)
	end)

	it("a click on a leaf picks it without a query; closing its parent keeps it picked", function()
		S.TreeClick(S.weapons, "LeftButton")
		S.TreeClick(S.swords, "LeftButton")
		assert.equal(S.swords, S.node)
		assert.is_true(S.picked)
		S.TreeClick(S.weapons, "LeftButton")
		assert.is_false(S.expanded["1"])
		assert.equal(S.swords, S.node)
		assert.equal("Weapons › Swords", S.Crumb(S.node))
		Flush()
		assert.equal(0, sent)
	end)

	it("a double-click searches the category and keeps it open", function()
		S.TreeDoubleClick(S.weapons)
		assert.is_true(S.expanded["1"])
		assert.equal(S.weapons, S.node)
		Flush()
		assert.equal(1, sent)
		assert.same({ { classID = 2 } }, queries[1].itemClassFilters)
	end)

	it("Search runs the category picked", function()
		S.TreeClick(S.weapons, "LeftButton")
		S.TreeClick(S.swords, "LeftButton")
		Flush()
		assert.equal(0, sent)
		S.Search("")
		assert.is_nil(S.picked)
		Flush()
		assert.equal(1, sent)
		assert.same({ { classID = 2, subClassID = 7 } }, queries[1].itemClassFilters)
	end)

	it("right-click drops the category", function()
		S.TreeClick(S.swords, "LeftButton")
		S.TreeClick(S.swords, "RightButton")
		assert.is_nil(S.node)
		assert.is_nil(S.picked)
	end)
end)
