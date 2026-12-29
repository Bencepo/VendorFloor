local wow = require("tests.helpers.wow")

-- Ben, Dec 26: "Gleaming Claymore of the Monkey": two rows of two, and his own auction as current low.
describe("Sell tab: one row per item, your own auctions are no low", function()
	local ns, env, bags, results, owned, sent, AH
	local NAME = "Gleaming Claymore of the Monkey"
	local function Link(tail, name) return "|cff1eff00|Hitem:15248:::::::" .. tail .. "|h[" .. (name or NAME) .. "]|h|r" end
	local function Key(suffix) return { itemID = 15248, itemLevel = 34, itemSuffix = suffix or 0, battlePetSpeciesID = 0 } end

	before_each(function()
		bags, results, owned, sent = {}, {}, {}, 0
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua",
			"Sell.lua", "Auctions.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			e.C_Timer = { After = function() end }
			e.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot, id = 15248 } end }
			e.C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and 16 or 0 end,
				GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
			}
		end)
		ns.test.Init()
		env.items[15248] = { name = "Gleaming Claymore", quality = 2, sell = 900, classID = 2, subclassID = 8,
			equipLoc = "INVTYPE_2HWEAPON", ilvl = 34, minLevel = 29 }
		AH = env.C_AuctionHouse
		AH.GetItemKeyFromItem = function() return Key() end
		AH.GetItemCommodityStatus = function() return 1 end
		AH.IsSellItemValid = function() return true end
		AH.IsThrottledMessageSystemReady = function() return true end
		AH.SendSearchQuery = function() sent = sent + 1 end
		AH.QueryOwnedAuctions = function() end
		AH.GetNumOwnedAuctions = function() return #owned end
		AH.GetOwnedAuctionInfo = function(i) return owned[i] end
		AH.GetNumItemSearchResults = function() return #results end
		AH.GetItemSearchResultInfo = function(_, i) return results[i] end
		AH.CalculateItemDeposit = function() return 100 end
		ns.ahOpen = true
	end)

	local function Bag(slot, link) bags[slot] = { itemID = 15248, stackCount = 1, hyperlink = link, iconFileID = 1 } end

	it("copies with different links are one row, and each of them can be posted", function()
		Bag(1, Link("111:30:1:0:1:1:77:0"))
		Bag(2, Link("222:30:1:0:3:1:77:0"))
		Bag(3, Link("111:30:1:0:1:1:77:0"))
		Bag(4, Link("333:30:1:0:3:1:77:0"))
		Bag(5, Link("444:30:1:0:3:1:88:0", "Gleaming Claymore of the Owl"))
		local rows = ns.SellScan()
		assert.equal(2, #rows)
		assert.equal(4, rows[1].count)
		ns.sell.sel = rows[1]
		bags[1], bags[3] = nil, nil
		rows = ns.SellScan()
		assert.equal(2, rows[1].count)
		assert.equal(rows[1], ns.sell.sel)
		assert.is_true(ns.SellSearch(rows[1])) -- finds the copy that is left
	end)

	it("a row keeps its search, its skip and the selection when its name arrives", function()
		Bag(1, Link("111:30:1:0:1:1:77:0", ""))
		local row = ns.SellScan()[1]
		ns.sell.sel, ns.sell.handled[row.key], ns.sell.lows[row.key] = row, true, { low = 5 }
		bags[1].hyperlink = Link("111:30:1:0:1:1:77:0")
		local rows = ns.SellScan()
		assert.equal(1, #rows)
		assert.equal(rows[1], ns.sell.sel)
		assert.is_true(ns.sell.handled[rows[1].key])
		assert.equal(5, ns.sell.lows[rows[1].key].low)
	end)

	local function Search()
		Bag(1, Link("111:30:1:0:1:1:77:0"))
		local row = ns.SellScan()[1]
		ns.SellSearch(row, true)
		ns.sellTest.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", Key())
		return ns.sell.lows[row.key]
	end

	it("leaves out own auctions the game does not mark, also with another suffix in the owned key", function()
		owned[1] = { auctionID = 7, itemKey = Key(14331), itemLink = Link("9:30"), quantity = 1, buyoutAmount = 2899, status = 0 }
		results[1] = { auctionID = 70, buyoutAmount = 2899, quantity = 1, itemLink = Link("9:30") }
		results[2] = { auctionID = 71, buyoutAmount = 3500, quantity = 1, itemLink = Link("8:30") }
		local s = Search()
		assert.equal(3500, s.low)
		assert.equal(2899, s.ownLow)
	end)

	it("another player at your price still counts, another character of yours does not", function()
		owned[1] = { auctionID = 7, itemKey = Key(), itemLink = Link("9:30"), quantity = 1, buyoutAmount = 2899, status = 0 }
		results[1] = { auctionID = 70, buyoutAmount = 2899, quantity = 2, itemLink = Link("9:30") }
		assert.equal(2899, Search().low)
		owned[1] = nil
		results[1] = { auctionID = 70, buyoutAmount = 2899, quantity = 2, itemLink = Link("9:30"), containsAccountItem = true, totalNumberOfOwners = 1 }
		assert.is_nil(Search().low)
	end)

	it("the scan on opening the tab waits for your auctions, at most 3 s", function()
		assert.is_false(ns.OwnKnown())
		env.now = 2
		assert.is_false(ns.OwnKnown())
		env.now = 3
		assert.is_true(ns.OwnKnown())
		ns.own.firstAt, env.now = 3, 3
		ns.ownTest.ReadNow()
		assert.is_true(ns.OwnKnown())
	end)
end)
