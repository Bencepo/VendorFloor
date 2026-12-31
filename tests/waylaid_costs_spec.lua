local wow = require("tests.helpers.wow")

describe("Waylaid costs and purchases", function()
	local ns, env, W, w, shop, ah, bags, crate, potion, lock

	local function price(id, copper, count)
		W.SetListing(id, { { copper, count or 1 } })
	end

	local function find(rows, id)
		for _, row in ipairs(rows) do
			if row.itemID == id then return row end
		end
		error("missing row for " .. id)
	end

	local function show(c)
		W.uiTest.view.open[c.key] = true
		local rows, data = W.uiTest.BuildRows(c.kind)
		for _, r in ipairs(data) do
			if r.c == c then return r, rows end
		end
		error("missing " .. c.key)
	end

	local function line(row, key)
		for _, pair in ipairs(row.tip()) do
			if type(pair) == "table" and pair[1] == key then return pair[2] end
		end
	end

	local function only(c)
		w.crates = { [c.key] = c }
	end

	before_each(function()
		bags = {}
		ns, env = wow.Load("VendorFloor", {
			"Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Lists.lua", "Tooltip.lua", "BuyKit.lua",
			"Shopping.lua", "History.lua", "WaylaidStatic.lua", "WaylaidData.lua", "WaylaidRoute.lua", "Waylaid.lua",
		}, function(e)
			e.VendorFloorDB, e.VendorFloorCharDB = {}, {}
			e.UnitFactionGroup = function() return "Alliance" end
			e.C_Item.GetItemCount = function(id) return bags[id] or 0 end
		end)
		ns.test.Init()
		W, shop, ah = ns.Waylaid, ns.shop, env.C_AuctionHouse
		w = W.DB()
		crate, potion, lock = w.crates["i:248686"], w.crates["i:264013"], w.crates["i:264033"]
		w.crates = { [crate.key] = crate, [potion.key] = potion, [lock.key] = lock }
		env.items[2453] = { name = "Bruiseweed", stack = 20 }
		env.items[3385] = { name = "Lesser Mana Potion", stack = 5 }
		env.items[6712] = { name = "Practice Lock", stack = 1 }
		ns.ShowBuyTab, ns.RefreshWindow = function() end, function() end
		ah.GetItemKeyInfo = function(k)
			local item = env.items[k.itemID]
			return item and { itemName = item.name, isCommodity = item.stack > 1 }
		end
		ah.GetNumItemSearchResults, ah.GetNumCommoditySearchResults = function() return 0 end, function() return 0 end
		ah.StartCommoditiesPurchase, ah.ConfirmCommoditiesPurchase, ah.PlaceBid = error, error, error
	end)

	it("includes the crate once, including in the comparison between alternatives", function()
		price(crate.id, 4500)
		price(2453, 200, 10)
		price(3820, 300, 10)
		crate.wowCash = 500
		local r, rows = show(crate)
		assert.equal(6500, r.cost)
		assert.equal(650, r.perFavor)
		assert.equal(6000, r.net)
		local parent, other = find(rows, crate.id), find(rows, 3820)
		assert.equal(ns.Money(6500), parent.cells[3])
		assert.truthy(line(parent, "Waylaid Crate"):find(ns.Money(4500), 1, true))
		assert.equal(ns.Money(2000), line(parent, "Materials"))
		assert.equal(ns.Money(3000), other.cells[3])
		assert.equal(ns.Money(750), other.cells[4])
		assert.equal(ns.Money(7500), line(other, "Total"))
	end)

	-- Ben, Dec 31: "-10g 86s" on a plan that earns that much
	it("shows a turn-in that gives back more than it costs as a profit, not as a minus", function()
		price(crate.id, 4500)
		price(2453, 200, 10)
		price(3820, 300, 10)
		crate.wowCash = 8000
		local r, rows = show(crate)
		assert.equal(-1500, r.net)
		local cell = find(rows, crate.id).cells[5]
		assert.truthy(cell:find("+" .. ns.Money(1500), 1, true))
		assert.truthy(cell:find(ns.MARK.gain, 1, true))
		assert.is_nil(cell:find("-" .. ns.Money(1500), 1, true))
		assert.equal(ns.Money(0), W.NetMoney(-0.2))
		assert.equal(ns.Money(1500), W.NetMoney(1500))
	end)

	it("uses total cost per 100 reputation and keeps unpriced writs last in either direction", function()
		price(potion.id, 997)
		price(3385, 30)
		price(6712, 100)
		for _, key in ipairs({ "per", "cost" }) do
			W.uiTest.view.sort = key
			for _, desc in ipairs({ true, false }) do
				W.uiTest.view.desc = desc
				local _, data = W.uiTest.BuildRows("writ")
				assert.equal(potion, data[1].c)
				assert.near(1027 * 100 / 175, data[1].perGain, 0.00001)
				assert.is_nil(data[2].cost)
				assert.is_nil(data[2].net)
				assert.is_nil(data[2].perGain)
			end
		end
		price(lock.id, 50)
		assert.equal(lock, select(2, W.uiTest.BuildRows("writ"))[1].c)
	end)

	it("charges no acquisition cost for a delivery already in the quest log", function()
		local c = { key = "q:1", quest = 1, kind = "writ", name = "Delivery", options = potion.options }
		only(c)
		price(3385, 30)
		assert.equal(30, show(c).cost)
	end)

	it("uses the freshest crate price and marks an old estimate", function()
		price(crate.id, 3200)
		price(2453, 100, 10)
		W.listings[crate.id].at = env.time() - W.STALE - 5
		assert.is_true(show(crate).est)
		W.crateAH[crate.id] = { 4500, 3, env.time() }
		assert.equal(5500, show(crate).cost)
	end)

	it("skips a writ and potion already carried, respecting Use items in your bags", function()
		only(potion)
		W.bagCounts[potion.id], bags[3385] = 1, 2
		local r, rows = show(potion)
		assert.equal(0, r.cost)
		local mat = find(rows, 3385)
		assert.truthy(mat.subs[1]:find("1/1", 1, true))
		mat.onClick()
		W.BuyBest({ r })
		assert.is_nil(shop.sel)
		assert.is_nil(shop.batch)
		local plan = W.Plan({ kind = "rep", missing = 175, writs = true, crateCost = true, bags = true })
		assert.equal(0, plan.total)
		assert.is_nil(find(W.uiTest.PlanRows(plan, "rep"), 3385).button)
		w.use.bags = false
		price(potion.id, 997)
		price(3385, 30)
		assert.equal(1027, show(potion).cost)
		mat.onClick()
		assert.equal(1, shop.qty)
	end)

	it("uses the same missing units in the list, best option and plan", function()
		only(crate)
		price(crate.id, 3000)
		price(2453, 100, 10)
		bags[2453] = 6
		local r, rows = show(crate)
		assert.equal(3400, r.cost)
		W.BuyBest({ r })
		assert.equal(4, shop.qty)
		local plan = W.Plan({ kind = "favor", missing = 10, crates = true, crateCost = true, bags = true })
		assert.equal(r.cost, plan.total)
		assert.equal(4, plan.mats[2453])
		local mat = find(W.uiTest.PlanRows(plan, "favor"), 2453)
		assert.equal("4", mat.cells[2])
		shop.Back()
		mat.button.onClick()
		assert.equal(4, shop.qty)
		local version = W.planVersion
		bags[2453] = 10
		W.test.OnEvent(nil, "BAG_UPDATE_DELAYED")
		assert.is_true(W.planVersion > version)
		shop.Back()
		find(rows, 2453).onClick()
		assert.is_nil(shop.sel)
	end)

	it("shows the shortfall even before prices arrive, using bag slots if the count API is missing", function()
		only(crate)
		price(crate.id, 3000)
		crate.options = { { mats = { { id = 2453, name = "Bruiseweed", need = 10 } } } }
		env.C_Item.GetItemCount = nil
		env.C_Container = {
			GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
			GetContainerItemInfo = function(_, slot) return { itemID = 2453, stackCount = 2 * slot } end,
		}
		W.ScanBags()
		local r, rows = show(crate)
		assert.is_nil(r.cost)
		local mat = find(rows, 2453)
		assert.truthy(mat.subs[1]:find("6/10", 1, true))
		mat.onClick()
		assert.equal(4, shop.qty)
		local plan = W.Plan({ kind = "favor", missing = 10, crates = true, crateCost = true, bags = true })
		assert.equal(2453, plan.noPrice[1].id)
		assert.equal(4, plan.noPrice[1].count)
	end)

	it("uses a more recent price ladder after a reload and keeps a newer full scan", function()
		price(2453, 10, 10)
		w.prices[2453].at = env.time() - 90
		W.listings[2453] = nil
		ns.db.buyNow = { [2453] = { 2065, env.time() - 60, { 2065, 2, 2066, 6 } } }
		assert.equal(16526, (W.Cost(2453, 8)))
		W.SetListing(2453, { { 1000, 8 } }, true)
		assert.equal(8000, (W.Cost(2453, 8)))
	end)

	it("allocates held units only once across repeated turn-ins", function()
		only(crate)
		price(crate.id, 3000, 3)
		price(2453, 36, 100)
		bags[2453] = 17
		local p = W.Plan({ kind = "favor", missing = 30, crates = true, crateCost = true, bags = true })
		assert.equal(13, p.mats[2453])
		assert.equal(9000 + 13 * 36, p.total)
		assert.equal("13", find(W.uiTest.PlanRows(p, "favor"), 2453).cells[2])
	end)

	it("sets the material and quantity before rendering and limits price clicks only for supplies", function()
		bags[2453] = 6
		local first, box
		shop.box = { SetText = function(_, text) box = text end }
		shop.ShowTerm("Old search")
		ns.RefreshWindow = function() if shop.sel and not first then first = shop.qty end end
		local _, rows = show(crate)
		find(rows, 2453).onClick()
		assert.equal(4, first)
		assert.equal("Bruiseweed", box)
		assert.equal(2453, shop.results[1].id)
		ah.GetNumCommoditySearchResults = function() return 2 end
		ah.GetCommoditySearchResultInfo = function(_, i) return { unitPrice = 100 * i, quantity = i == 1 and 2 or 40 } end
		shop.inflight = "listing"
		shop.events.COMMODITY_SEARCH_RESULTS_UPDATED(2453)
		assert.equal(600, (shop.CommodityCost(shop.qty)))
		assert.equal(600, show(crate).matCost)
		shop.RowClick({ listing = shop.listings[1] }, "LeftButton")
		assert.equal(2, shop.qty)
		shop.RowClick({ listing = shop.listings[2] }, "LeftButton")
		assert.equal(4, shop.qty)
		shop.SetQty(7)
		assert.equal(7, shop.qty)
		ns.BuySearchItem(2453)
		assert.equal(1, shop.qty)
		shop.ReadListings(false, true)
		shop.RowClick({ listing = shop.listings[2] }, "LeftButton")
		assert.equal(42, shop.qty)
	end)

	it("rechecks the chosen material by ID in a multi-item search", function()
		price(2453, 100, 10)
		price(3385, 30)
		bags[2453] = 6
		local herb, mana = show(crate), show(potion)
		W.BuyBest({ herb, mana })
		assert.is_table(shop.batch)
		bags[2453] = 7
		shop.RowClick({ result = { id = 2453, name = "Bruiseweed", key = ah.MakeItemKey(2453) } }, "LeftButton")
		assert.equal(3, shop.qty)
		shop.Back()
		bags[3385] = 1
		shop.RowClick({ result = { id = 3385, name = "Lesser Mana Potion", key = ah.MakeItemKey(3385) } }, "LeftButton")
		assert.is_nil(shop.sel)
	end)

	it("replaces a stale scan with other sellers' listings and distinguishes a timeout from an empty reply", function()
		price(lock.id, 399)
		w.prices[6712] = { at = env.time() - 5400, full = true, a = { { 65, 1 } } }
		local r, rows = show(lock)
		assert.equal(464, r.cost)
		find(rows, 6712).onClick()
		local lots = { { 10, 1, true }, { 1514, 19 }, { 1515, 10 } }
		ah.GetNumItemSearchResults = function() return #lots end
		ah.GetItemSearchResultInfo = function(_, i)
			return { buyoutAmount = lots[i][1], quantity = lots[i][2], containsOwnerItem = lots[i][3], auctionID = i }
		end
		shop.inflight = "listing"
		shop.events.ITEM_SEARCH_RESULTS_UPDATED(ah.MakeItemKey(6712))
		assert.equal(1913, show(lock).cost)
		W.listings[6712] = nil
		lots = {}
		shop.ReadListings(false)
		assert.equal(1913, show(lock).cost)
		shop.inflight = "listing"
		shop.events.ITEM_SEARCH_RESULTS_UPDATED(ah.MakeItemKey(6712))
		assert.is_nil(show(lock).cost)
	end)

	it("ignores variants and subtracts own commodity units", function()
		ns.WaylaidSearchListings({ id = 2453, key = { itemSuffix = 1 } }, { { unit = 5, qty = 20 } })
		assert.is_nil(W.Listing(2453))
		ns.WaylaidSearchListings({ id = 2453 }, { { unit = 1, qty = 3, own = 3 }, { unit = 22, qty = 10, own = 4 }, { unit = 30, qty = 10 } })
		assert.equal(252, (W.Cost(2453, 10)))
	end)

	it("counts a writ's items that do not stack as an amount to buy (2.2)", function()
		price(lock.id, 399)
		price(6712, 100, 5)
		lock.options = { { mats = { { id = 6712, name = "Practice Lock", need = 3 } } } }
		bags[6712] = 1
		local _, rows = show(lock)
		find(rows, 6712).onClick()
		ah.GetNumItemSearchResults = function() return 5 end
		ah.GetItemSearchResultInfo = function(_, i) return { buyoutAmount = 100, quantity = 1, auctionID = i } end
		shop.inflight = "listing"
		shop.events.ITEM_SEARCH_RESULTS_UPDATED(ah.MakeItemKey(6712))
		assert.equal(2, shop.Goal().n)
		assert.equal(("Buy %d of %d for %s"):format(1, 2, ns.Money(100)), (shop.ButtonState()))
		ns.BuySearchItem(6712)
		assert.is_nil(shop.goal)
		assert.is_nil(shop.requested)
	end)

	it("keeps the longer listing while the cheapest price is the same", function()
		W.SetListing(2453, { { 10, 1 }, { 11, 1 }, { 12, 1 }, { 13, 1 }, { 14, 50 } }, true)
		W.listings[2453].at = env.time() - 60
		ns.db.buyNow = { [2453] = { 10, env.time(), { 10, 1, 11, 1, 12, 1, 13, 1 } } }
		assert.equal(10 + 11 + 12 + 13 + 14 * 6, (W.Cost(2453, 10)))
		ns.db.buyNow[2453] = { 9, env.time(), { 9, 20 } }
		assert.equal(90, (W.Cost(2453, 10)))
	end)

	it("adds up a material several best options need", function()
		price(2453, 100, 100)
		local function row(need) return { best = 1, options = { { opt = { mats = { { id = 2453, name = "Bruiseweed", need = need } } } } } } end
		bags[2453] = 4
		W.BuyBest({ row(20), row(10) })
		assert.equal(26, shop.qty)
	end)

	it("shows short names for crates without a price, and the receipt's empty crate as any crate", function()
		local plan = { steps = {}, bagsUsed = {}, noPrice = { { id = crate.id, name = "Waylaid Crate: Journeyman Herbs", count = 1, crate = true },
			{ id = crate.id, name = "Waylaid Crate (empty, for a receipt)", count = 2, crate = true, any = true } } }
		env.items[crate.id] = { name = "Waylaid Crate: Journeyman Herbs", stack = 1 }
		local rows = W.uiTest.PlanRows(plan, "favor")
		assert.equal("Journeyman Herbs", rows[1].cells[1])
		assert.equal("Waylaid Crate: Journeyman Herbs", rows[1].tip()[1])
		assert.equal("Waylaid Crate (empty, for a receipt)", rows[2].cells[1])
	end)

	it("names an item the client has not loaded in the search box", function()
		local box
		shop.box = { SetText = function(_, text) box = text end }
		env.items[2453] = nil
		ah.GetItemKeyInfo = function() end
		ns.Kit.OpenListings(2453, "Bruiseweed", 4)
		assert.equal("Bruiseweed", box)
	end)
end)
