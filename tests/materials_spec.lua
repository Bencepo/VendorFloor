local wow = require("tests.helpers.wow")

-- Ben, Dec 26: material groups (Buy > Groups), stage 1.
describe("material groups", function()
	local ns, env, G, M, books, sent, H

	local FILES = { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua",
		"SellRows.lua", "Lists.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua", "GroupsMat.lua", "Sales.lua" }

	before_each(function()
		ns, env = wow.Load("VendorFloor", FILES, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			rawset(e.Enum, "ItemCommodityStatus", { Unknown = 0, Item = 1, Commodity = 2 })
			rawset(e.Enum, "AuctionHouseFilter", { PoorQuality = 1, CommonQuality = 2 })
			require("tests.helpers.frames").FrameMock(e)
		end)
		ns.test.Init()
		G, M = ns.Groups, ns.Groups.Mat
		for id, name in pairs({ [11175] = "Greater Nether Essence", [11174] = "Lesser Nether Essence",
			[14047] = "Runecloth" }) do
			env.items[id] = { name = name, sell = 100, classID = 7, subclassID = id == 14047 and 5 or 12, stack = 20 }
		end
		env.GetMoney = function() return 10000000 end
		ns.ahOpen = true
		books, sent, H = {}, {}, { browse = 0 }
		local AH = env.C_AuctionHouse
		AH.SendSearchQuery = function(key) sent[#sent + 1] = key.itemID end
		AH.SendBrowseQuery = function() H.browse = H.browse + 1 end
		AH.HasFullBrowseResults = function() return true end
		AH.GetBrowseResults = function() return H.rows or {} end
		AH.GetNumCommoditySearchResults = function(id) return books[id] and #books[id] or 0 end
		AH.GetCommoditySearchResultInfo = function(id, i)
			local e = books[id][i]
			return { unitPrice = e[1], quantity = e[2], numOwnerItems = e[3] or 0, auctionID = i }
		end
		AH.GetNumItemSearchResults = function() return 0 end
		ns.RefreshWindow = function() end
	end)

	-- daily lows: n days at this price
	local function Value(id, price, n)
		local pk, today = ns.PlainKey(id), math.floor(os.time() / 86400)
		ns.db.lowDays = ns.db.lowDays or {}
		ns.db.lowDays[pk] = {}
		for i = 0, (n or 5) - 1 do ns.db.lowDays[pk][today - i] = price end
	end

	local function Mat(values)
		local v = { kind = "mat", name = "M", ids = { 11175 }, pct = 15, minProfit = 0 }
		for k, x in pairs(values or {}) do v[k] = x end
		return G.Save(nil, v)
	end

	describe("the find rule", function()
		it("takes the units at or below value less the percentage, the cheapest first", function()
			Value(11175, 1000)
			local plan = M.Plan(Mat(), 11175, { { 800, 4 }, { 850, 2 }, { 851, 5 } })
			assert.equal(6, plan.units)
			assert.equal(4 * 800 + 2 * 850, plan.cost)
			assert.equal(817, plan.unit)
			assert.equal(850, plan.limit)
			assert.equal(851, plan.next)
			assert.equal(math.floor(1000 * 6 * 0.95) - 4900, plan.profit)
		end)

		it("stops at the maximum per item, less what was bought", function()
			Value(11175, 1000)
			local group = Mat({ units = 5 })
			local plan = M.Plan(group, 11175, { { 700, 3 }, { 800, 9 } })
			assert.equal(5, plan.units)
			assert.equal(3 * 700 + 2 * 800, plan.cost)
			M.bought[11175] = 4
			assert.equal(1, M.Plan(group, 11175, { { 700, 3 } }).units)
			M.bought[11175] = 5
			assert.is_nil(M.Plan(group, 11175, { { 700, 3 } }))
		end)

		it("finds nothing without a robust value, and only with a percentage needs one", function()
			assert.is_nil(M.Plan(Mat(), 11175, { { 1, 100 } }))
			local capped = M.Plan(Mat({ pct = false, cap = 500 }), 11175, { { 400, 2 }, { 600, 2 } })
			assert.equal(2, capped.units)
			assert.is_nil(capped.profit)
			assert.is_nil(M.Plan(Mat({ cap = 500 }), 11175, { { 400, 2 } }))
		end)

		it("takes the lower of the two limits and keeps the minimum profit per unit", function()
			Value(11175, 1000)
			assert.equal(600, M.Limit(Mat({ cap = 600 }), 11175, 1000))
			assert.equal(850, M.Limit(Mat({ cap = 900 }), 11175, 1000))
			-- 950 after the cut, 200 to earn
			assert.equal(750 - math.floor(ns.UnitDeposit(11175)), M.Limit(Mat({ minProfit = 200 }), 11175, 1000))
		end)

		it("marks little data and takes the usual price then", function()
			Value(11175, 1000, 2)
			local today = math.floor(os.time() / 86400)
			ns.db.prices = { [ns.PlainKey(11175)] = { [today] = 2000, [today - 1] = 2000 } }
			local value, little = M.Value(11175)
			assert.equal(2000, value)
			assert.is_true(little)
			Value(11175, 1000, 3)
			value, little = M.Value(11175)
			assert.equal(1000, value)
			assert.is_false(little)
		end)

		it("needs the minimum units on offer (median of the history, else what is listed)", function()
			Value(11175, 1000)
			local group = Mat({ minVolume = 100 })
			assert.is_nil(M.Plan(group, 11175, { { 700, 99 } }))
			assert.truthy(M.Plan(group, 11175, { { 700, 100 } }))
			local today = math.floor(os.time() / 86400)
			ns.db.marketHistory = { [ns.PlainKey(11175)] = { units = { [today] = 500, [today - 1] = 300, [today - 2] = 200 } } }
			assert.truthy(M.Plan(group, 11175, { { 700, 3 } }))
		end)

		it("buys no more than money, spending limit, max price and bags allow", function()
			Value(11175, 1000)
			local group = Mat()
			local c = M.Candidate(group, 11175, { { 700, 30 }, { 800, 30 } })
			assert.equal(60, (M.Affordable(c)))
			env.GetMoney = function() return 700 * 30 + 800 * 2 + 5 end
			assert.equal(32, (M.Affordable(c)))
			env.GetMoney = function() return 10 end
			local n, _, why = M.Affordable(c)
			assert.equal(0, n)
			assert.truthy(why)
			env.GetMoney = function() return 10000000 end
			ns.db.maxPrice = 7000
			assert.equal(10, (M.Affordable(c)))
			ns.db.maxPrice = 0
			ns.db.keepSlots = 2
			env.C_Container = { GetContainerNumFreeSlots = function(bag) return bag == 0 and 3 or 0 end }
			assert.equal(20, (M.Affordable(c)))
		end)

		it("refuses a quote above the limit or above what was read", function()
			local r = { mat = true, id = 11175, limit = 850 }
			assert.is_false(ns.QuoteRefused(r, 10, 800, 8000, 8000))
			assert.is_true(ns.QuoteRefused(r, 10, 800, 8200, 8000))
			assert.is_true(ns.QuoteRefused(r, 10, 860, 8600, 9000))
			assert.is_true(ns.QuoteRefused(r, 10, 800, 8600, nil))
			assert.is_false(ns.QuoteRefused({ id = 1 }, 10, 9999, 99999, 1))
		end)
	end)

	it("prices no gear and no bag item with a material group", function()
		Value(11175, 1000)
		local g = Mat()
		assert.is_false(G.Matches(g, 11175, "Greater Nether Essence"))
		assert.is_nil(G.For(11175, "Greater Nether Essence"))
		assert.equal("none", g.type)
		assert.same({}, G.Queries({ g }))
	end)

	local function Answer(id)
		G.OnEvent(nil, "COMMODITY_SEARCH_RESULTS_UPDATED", id)
	end

	it("searches one item after the other and lists the finds; a young answer is reused", function()
		Value(11175, 1000)
		Value(11174, 500)
		books[11175] = { { 800, 4 }, { 800, 1, 1 }, { 900, 2 } }
		books[11174] = { { 499, 3 } }
		local g = Mat({ ids = { 11175, 11174 } })
		G.Search(g)
		assert.same({ 11175 }, sent)
		Answer(11175)
		assert.same({ 11175, 11174 }, sent)
		Answer(11174)
		assert.is_nil(G.run)
		assert.equal(1, #G.found[g])
		local c = G.found[g][1]
		assert.equal(4, c.units) -- your own unit at 800 is left out
		assert.equal("Greater Nether Essence", c.name)
		assert.is_true(G.Passes(c))
		assert.equal(c.profit, G.Profit(c, c.unit))
		assert.equal(1, #(G.View(g)))
		G.Search(g)
		assert.equal(2, #sent)
		assert.equal(1, #G.found[g])
	end)

	it("asks a category by browsing and opens what may be cheap enough", function()
		Value(14047, 500)
		Value(11175, 1000)
		books[14047] = { { 300, 40 } }
		H.rows = { { itemKey = { itemID = 14047 }, minPrice = 300, totalQuantity = 40 },
			{ itemKey = { itemID = 11175 }, minPrice = 100, totalQuantity = 4 },
			{ itemKey = { itemID = 11174 }, minPrice = 100, totalQuantity = 4 } }
		local g = Mat({ ids = {}, trade = { classID = 7, subClassID = 5 } })
		G.Search(g)
		assert.equal(1, H.browse)
		G.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
		assert.same({ 14047 }, sent)
		Answer(14047)
		assert.equal(1, #G.found[g])
		assert.equal(40, G.found[g][1].units)
	end)

	it("opens a find's auctions, sets the amount and re-checks them; a bought out row goes", function()
		Value(11175, 1000)
		books[11175] = { { 800, 4 }, { 840, 2 }, { 900, 7 } }
		local g = Mat()
		G.Search(g)
		Answer(11175)
		local c = G.found[g][1]
		G.sel = g
		G.Select(c)
		assert.equal(c, ns.shop.sel)
		ns.shop.inflight = "listing"
		ns.shop.ReadListings(false)
		assert.equal(6, c.units)
		assert.equal(6, ns.shop.qty)
		local text, on = G.ButtonState()
		assert.is_true(on)
		assert.truthy(text:find("Buy 6", 1, true))
		-- bought: the game's answer counts, the cheap units are gone
		ns.GroupBought(c, 6)
		assert.equal(6, M.bought[11175])
		books[11175] = { { 900, 7 } }
		ns.shop.inflight = "listing"
		ns.shop.ReadListings(false)
		assert.equal(0, #G.found[g])
		assert.is_nil(G.pick)
	end)

	it("does its work in slices: never more than the budget in one frame", function()
		local ids, timers = {}, {}
		for i = 1, 100 do
			local id = 20000 + i
			ids[i] = id
			env.items[id] = { name = "Mat " .. i, sell = 1, classID = 7, subclassID = 5, stack = 20 }
			Value(id, 1000)
			books[id] = {}
			for k = 1, 50 do books[id][k] = { 500 + k, 2 } end
		end
		local groups = {}
		for i = 1, 10 do groups[i] = Mat({ name = "G" .. i, ids = ids }) end
		env.debugprofilestop = function() return G.work * 0.05 end
		env.C_Timer = { After = function(s, fn) if s == 0 then timers[#timers + 1] = fn end end }
		G.Search(groups)
		local worst = 0
		local function Frame(fn)
			local before = G.work
			fn()
			worst = math.max(worst, G.work - before)
		end
		local i = 0
		while G.run do
			Frame(function()
				if timers[1] then
					table.remove(timers, 1)()
				else
					i = i + 1
					Answer(sent[i])
				end
			end)
		end
		while timers[1] do Frame(table.remove(timers, 1)) end
		assert.is_nil(G.job)
		assert.equal(100, #G.result.list)
		assert.is_true(worst <= 81, "work units in one frame: " .. worst)
	end)

	describe("VFG2 texts", function()
		local TEXT = "VFG2:name=Transmute: Arcanite;kind=mat;ids=12363,12359;pct=10;units=5;folder=Materials"

		it("round trip", function()
			local v = assert(G.Parse(TEXT))
			assert.same({ 12363, 12359 }, v.ids)
			assert.equal(10, v.pct)
			assert.equal(5, v.units)
			local g = G.Save(nil, v)
			assert.equal(TEXT, G.Export(g))
			local all = G.Save(nil, { kind = "mat", name = "A;b", ids = {}, trade = { classID = 7, subClassID = 5 },
				cap = 450, units = 3, minVolume = 9, minProfit = 2, folder = "F" })
			local again = assert(G.Parse(G.Export(all)))
			assert.same({ classID = 7, subClassID = 5 }, again.trade)
			assert.is_nil(again.pct)
			assert.equal(450, again.cap)
			assert.equal(9, again.minVolume)
			assert.equal(2, again.minProfit)
			assert.equal("A;b", again.name)
			assert.equal("F", again.folder)
		end)

		it("goes into sets as VFGS2, gear groups stay VFG1 and VFGS1", function()
			local mat = G.Save(nil, assert(G.Parse(TEXT)))
			local gear = G.Save(nil, { name = "Cloaks", text = "", type = "cloak", min = 0, max = 0, folder = "Materials" })
			assert.equal("VFG1:", G.Export(gear):sub(1, 5))
			assert.equal("VFGS1:", G.ExportSet({ gear }, "x"):sub(1, 6))
			local text = G.ExportSet({ mat, gear }, "Materials")
			assert.equal("VFGS2:", text:sub(1, 6))
			assert.is_nil(text:find("folder=", 1, true))
			local set = assert(G.ParseSet(text))
			assert.equal("mat", set.groups[1].kind)
			assert.equal("cloak", set.groups[2].type)
			assert.equal("Materials", set.groups[1].folder)
			assert.is_nil(G.ParseSet((text:gsub("^VFGS2", "VFGS1"))))
		end)

		it("says please update for what is newer, and refuses bad material texts", function()
			-- the rule an older version follows with VFG2: any other tag asks for an update
			local v, why = G.Parse("VFG3:name=x;kind=mat;ids=1")
			assert.is_nil(v)
			assert.truthy(why:find("update", 1, true))
			assert.is_nil(G.ParseSet("VFGS3:name=x~name=a;type=cloak"))
			for _, bad in ipairs({ "VFG2:name=x", "VFG2:kind=mat", "VFG2:kind=mat;ids=a", "VFG2:kind=mat;ids=1,,2",
				"VFG2:kind=gear;ids=1", "VFG2:kind=mat;ids=1;type=1h", "VFG2:kind=mat;trade=x",
				"VFG1:type=1h;kind=mat", "VFG2:kind=mat;ids=1;pct=100" }) do
				assert.is_nil((G.Parse(bad)), bad)
			end
		end)
	end)

	it("edits a material group and switches between the two editors", function()
		Value(11175, 1000)
		local g = Mat({ units = 20 })
		-- the frame mock's buttons have no font string
		local fit = ns.Kit.Fit
		ns.Kit.Fit = function(fs, ...) if fs then return fit(fs, ...) end end
		G.Edit(g)
		local editor = M.editor
		assert.truthy(editor)
		assert.same({ 11175 }, editor.ids)
		assert.is_true(M.AddItem("item:11174"))
		assert.is_false(M.AddItem("no such thing"))
		editor.cap:SetText("9s")
		M.SaveEditor()
		assert.same({ 11175, 11174 }, g.ids)
		assert.equal(900, g.cap)
		assert.equal(15, g.pct)
		assert.equal(20, g.units)
	end)

	it("shows material finds in their own table and the group in both looks", function()
		Value(11175, 1000)
		books[11175] = { { 800, 4 } }
		for _, look in ipairs({ "compact", "classic" }) do
			ns.db.groups, G.found, G.result, G.items = {}, {}, nil, {}
			ns.shop.inflight = nil -- the first find's auctions, opened by the run before
			ns.db.groupLook = look
			local g = Mat()
			ns.BuyTabs.Groups.Build(env.CreateFrame("Frame"))
			local mats, gear, list
			G.page.mats.SetRows = function(_, rows) mats = rows end
			G.page.items.SetRows = function(_, rows) gear = rows end
			G.page.list.SetRows = function(_, rows) list = rows end
			G.sel = g
			G.Search(g)
			Answer(11175)
			G.Refresh()
			assert.equal(1, #mats)
			assert.equal("4", mats[1].cells[2])
			assert.equal(0, gear and #gear or 0)
			assert.equal("mats", list[1].cat)
			assert.equal(1, #list)
			ns.db.groupCatOpen = { mats = true }
			G.Refresh()
			assert.is_true(list[2].mat)
			assert.truthy(list[2].levels:find("15%%"))
			ns.db.groupCatOpen = nil
		end
	end)
end)
