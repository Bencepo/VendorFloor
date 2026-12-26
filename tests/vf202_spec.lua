local wow = require("tests.helpers.wow")

-- 2.0.2: exact items for random suffixes (shift-click and Sell), own prices, the search in your
-- auctions and the search groups.
describe("2.0.2", function()
	local ns, env, bags, results, sent, browse, terms

	local function Key(id, level, suffix) return { itemID = id, itemLevel = level, itemSuffix = suffix, battlePetSpeciesID = 0 } end
	local function Link(id, name) return ("|cff1eff00|Hitem:%d::::::::13:1488::1:1:12920|h[%s]|h|r"):format(id, name) end
	local names = { [101] = "Huntsman's Cape of the Knight", [102] = "Huntsman's Cape of the Owl" }

	before_each(function()
		bags, results, sent, browse, terms = {}, {}, {}, {}, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua",
			"SellRows.lua", "Search.lua", "BuyKit.lua", "Groups.lua" }, function(e)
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
		env.items[900] = { name = "Huntsman's Cape", sell = 100, classID = 4, subclassID = 1, equipLoc = "INVTYPE_CLOAK", minLevel = 8 }
		env.items[901] = { name = "Gladius", sell = 200, classID = 2, subclassID = 7, equipLoc = "INVTYPE_WEAPON", minLevel = 7 }
		local AH = env.C_AuctionHouse
		AH.GetItemKeyFromItem = function() return Key(900, 13, 101) end
		AH.GetItemKeyInfo = function(k) return { itemName = names[k.itemSuffix] or "Huntsman's Cape", quality = 2 } end
		AH.GetNumItemSearchResults = function() return #results end
		AH.GetItemSearchResultInfo = function(_, i) return results[i] end
		AH.SendSearchQuery = function(key) sent[#sent + 1] = key end
		AH.SendBrowseQuery = function(q) terms[#terms + 1] = q.searchString end
		AH.GetBrowseResults = function() return browse end
		AH.HasFullBrowseResults = function() return true end
	end)

	local function CapeRow()
		bags[1] = { itemID = 900, stackCount = 1, hyperlink = Link(900, names[101]), iconFileID = 1 }
		return ns.SellScan()[1]
	end

	it("a suffix item's row has its own key and full name: no price of the plain item", function()
		ns.db.lowDays = { ["900:0:0:0"] = { [math.floor(os.time() / 86400)] = 5000 } }
		local row = CapeRow()
		assert.equal(names[101], row.name)
		assert.is_true(row.variant)
		assert.equal(101, row.itemKey.itemSuffix)
		assert.is_nil(ns.SellPlan(row).robust)
	end)

	it("the Sell search leaves other suffixes out and says when none is on sale", function()
		local row = CapeRow()
		ns.ahOpen = true
		assert.is_true(ns.SellSearch(row))
		results = { { buyoutAmount = 50, quantity = 1, itemKey = Key(900, 13, 102), itemLink = Link(900, names[102]) } }
		ns.sellTest.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", Key(900, 13, 101))
		assert.is_nil(ns.sell.lows[row.key].low)
		assert.truthy(ns.sideStatus.sell:find("none on sale", 1, true))
		assert.is_true(ns.SellSearch(row))
		results[2] = { buyoutAmount = 900, quantity = 1, itemKey = Key(900, 13, 101), itemLink = Link(900, names[101]) }
		ns.sellTest.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", Key(900, 13, 101))
		assert.equal(900, ns.sell.lows[row.key].low)
	end)

	it("shift-click: a suffix link searches the full name, a plain item opens by its ID", function()
		local exact, byID = {}, {}
		ns.ahOpen, ns.ui = true, { IsVisible = function() return true end }
		env.IsShiftKeyDown = function() return true end
		env.GetMouseButtonClicked = function() return "LeftButton" end
		env.GetCurrentKeyBoardFocus = function() return nil end
		env.ChatFrameUtil, env.ChatEdit_GetActiveWindow = false, false
		env.items[2589] = { name = "Linen Cloth", classID = 7 }
		ns.BuySearchExact = function(id, name, base) exact = { id, name, base } end
		ns.BuyOpenNamed = function(id, name, key) byID = { id, name, key } end
		assert.is_true(ns.ShiftSearch(Link(900, names[101])))
		assert.same({ 900, names[101], "Huntsman's Cape" }, exact)
		assert.is_true(ns.ShiftSearch(2589))
		assert.same({ 2589, "Linen Cloth" }, byID)
		local key = Key(900, 13, 101)
		assert.is_true(ns.ShiftSearch(Link(900, names[101]), key))
		assert.equal(key, byID[3])
	end)

	it("the Buy search filters to the suffix, falls back to the base name and says none on sale", function()
		ns.ahOpen = true
		ns.ShowBuyTab = function() end
		ns.RefreshWindow = function() end
		ns.BuySearchExact(900, names[101], "Huntsman's Cape")
		assert.equal(names[101], terms[#terms])
		ns.BuyTabs.Search = ns.BuyTabs.Search or {}
		local S = ns.shop
		browse = { { itemKey = Key(900, 13, 102), totalQuantity = 1, minPrice = 50 } }
		S.events.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.equal("Huntsman's Cape", terms[#terms])
		S.events.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.equal(0, #S.results)
		assert.truthy(ns.sideStatus.shop:find("none on sale", 1, true))
		ns.BuySearchExact(900, names[101], "Huntsman's Cape")
		browse[2] = { itemKey = Key(900, 13, 101), totalQuantity = 1, minPrice = 80 }
		S.events.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.equal(101, sent[#sent].itemSuffix)
	end)

	it("counts and clears your own prices", function()
		ns.SellSetPrice(900, 500)
		ns.SellSetPrice(901, 700)
		assert.equal(2, ns.SellOwnCount())
		ns.SellClearPrices()
		assert.equal(0, ns.SellOwnCount())
	end)

	it("finds your auctions by name and jumps between them", function()
		ns.own = { rows = { { name = "Linen Cloth" }, { name = "Feral Blade of the Monkey" }, { name = "Rusted Blade" } } }
		ns.ROWS = 12
		local F = ns.OwnFind
		F.Set("blade")
		assert.same({ 2, 3 }, F.list)
		F.Jump(1)
		assert.equal(2, F.at)
		F.Jump(1)
		assert.equal(1, F.at)
		F.Set("")
		assert.same({}, F.list)
	end)

	it("a search group prices an item at vendor price x the low quarter of the ratios", function()
		local G = ns.Groups
		local group = G.Save(nil, { name = "", text = "of the Monkey", type = "1h", min = 1, max = 10 })
		assert.is_true(G.Matches(group, 901, "Gladius of the Monkey"))
		assert.is_false(G.Matches(group, 901, "Gladius of the Owl"))
		assert.is_false(G.Matches(group, 900, "Huntsman's Cape of the Monkey"))
		local list = {}
		for i, price in ipairs({ 600, 800, 1000, 4000 }) do
			list[i] = { key = Key(901, 12, i), name = "Gladius of the Monkey", low = price }
		end
		assert.equal(4, G.Sample(group, list))
		-- ratios 3, 4, 5, 20: the low quarter is 3
		assert.equal(3, (G.Ratio(group)))
		bags[1] = { itemID = 901, stackCount = 1, hyperlink = Link(901, "Gladius of the Monkey"), iconFileID = 1 }
		local row = ns.SellScan()[1]
		row.deposit = 10
		local p = ns.SellPlan(row)
		assert.equal("group", p.rule)
		assert.equal(600, p.price)
		assert.is_false(p.hold)
		-- your own price goes above the group
		ns.SellSetPrice(901, 999)
		assert.equal("yours", ns.SellPlan(row).rule)
		ns.SellSetPrice(901, nil)
		-- below (vendor price + deposit) / 0.95: vendor it
		row.deposit = 500
		p = ns.SellPlan(row)
		assert.equal("group", p.vendor)
		assert.is_true(p.hold)
		G.Delete(group)
		assert.equal(0, #G.All())
	end)
end)
