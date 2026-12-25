local wow = require("tests.helpers.wow")

-- The category tree on the Buy side (Ben, Dec 25): the arrow opens or closes, a click selects (or
-- deselects) without a search; the search runs on the Search button, Enter or a double-click.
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

	it("the arrow opens and closes a category, never selects or searches", function()
		S.TreeToggle(S.weapons)
		assert.is_true(S.expanded["1"])
		assert.is_nil(S.node)
		assert.is_nil(S.picked)
		S.TreeToggle(S.weapons)
		assert.is_false(S.expanded["1"])
		S.TreeToggle(S.swords) -- a leaf has no arrow: nothing
		assert.is_nil(S.expanded["1.1"])
		assert.is_nil(S.node)
		Flush()
		assert.equal(0, sent)
		assert.is_nil(S.inflight)
	end)

	it("a click on a row selects it without a query and does not open it", function()
		S.TreeClick(S.weapons, "LeftButton")
		assert.equal(S.weapons, S.node)
		assert.is_true(S.picked)
		assert.is_nil(S.expanded["1"])
		S.TreeToggle(S.weapons)
		S.TreeClick(S.swords, "LeftButton")
		assert.equal(S.swords, S.node)
		-- closing its parent with the arrow keeps the sub-category selected
		S.TreeToggle(S.weapons)
		assert.is_false(S.expanded["1"])
		assert.equal(S.swords, S.node)
		assert.equal("Weapons › Swords", S.Crumb(S.node))
		Flush()
		assert.equal(0, sent)
		assert.is_nil(S.inflight)
	end)

	it("a second click on the selected row deselects it", function()
		S.TreeClick(S.swords, "LeftButton")
		assert.equal(S.swords, S.node)
		S.TreeClick(S.swords, "LeftButton")
		assert.is_nil(S.node)
		assert.is_nil(S.picked)
		Flush()
		assert.equal(0, sent)
	end)

	it("a double-click selects and searches with that category", function()
		-- the game sends OnClick for the first click, OnDoubleClick for the second
		S.TreeClick(S.swords, "LeftButton")
		S.TreeDoubleClick(S.swords)
		assert.equal(S.swords, S.node)
		assert.is_nil(S.expanded["1"])
		Flush()
		assert.equal(1, sent)
		assert.same({ { classID = 2, subClassID = 7 } }, queries[1].itemClassFilters)
	end)

	it("a double-click on the row selected before still searches it", function()
		S.TreeClick(S.weapons, "LeftButton")
		S.TreeClick(S.weapons, "LeftButton") -- first click of the double-click deselects
		S.TreeDoubleClick(S.weapons)
		assert.equal(S.weapons, S.node)
		Flush()
		assert.equal(1, sent)
		assert.same({ { classID = 2 } }, queries[1].itemClassFilters)
	end)

	it("Search after a selection uses the category filter, with or without a term", function()
		S.TreeClick(S.swords, "LeftButton")
		Flush()
		assert.equal(0, sent)
		S.Search("")
		assert.is_nil(S.picked)
		Flush()
		assert.equal(1, sent)
		assert.same({ { classID = 2, subClassID = 7 } }, queries[1].itemClassFilters)
		assert.equal("", queries[1].searchString)
		S.inflight = nil -- the first answer is in
		S.Search("Blade")
		Flush()
		assert.equal(2, sent)
		assert.same({ { classID = 2, subClassID = 7 } }, queries[2].itemClassFilters)
		assert.equal("Blade", queries[2].searchString)
	end)

	it("the search history keeps the category of a search", function()
		local got
		ns.AddRecentSearch = function(text, f) got = { text = text, cat = f.cat } end
		S.TreeClick(S.swords, "LeftButton")
		S.Search("Blade")
		assert.same({ text = "Blade", cat = "1.1" }, got)
	end)

	it("right-click drops the category", function()
		S.TreeClick(S.swords, "LeftButton")
		S.TreeClick(S.swords, "RightButton")
		assert.is_nil(S.node)
		assert.is_nil(S.picked)
	end)
end)
