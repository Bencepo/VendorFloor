local wow = require("tests.helpers.wow")

-- Ben, Dec 26: opening the Sell tab searched 40 items one by one, for a minute.
describe("Sell tab: one query for all items", function()
	local ns, env, AH, S, bags, sent, keys, browse, owned
	local function Link(id, name) return "|cff1eff00|Hitem:" .. id .. ":::::::1:30|h[" .. name .. "]|h|r" end

	before_each(function()
		bags, sent, keys, browse, owned = {}, {}, nil, {}, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua",
			"Sell.lua", "Auctions.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			e.C_Timer = { After = function() end }
			e.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot, id = bags[slot] and bags[slot].itemID } end }
			e.C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and 60 or 0 end,
				GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
			}
		end)
		ns.test.Init()
		AH, S = env.C_AuctionHouse, ns.sell
		AH.GetItemKeyFromItem = function(loc) return { itemID = loc.id, itemLevel = 20, itemSuffix = 0, battlePetSpeciesID = 0 } end
		AH.GetItemCommodityStatus = function() return 1 end
		AH.IsSellItemValid = function() return true end
		AH.IsThrottledMessageSystemReady = function() return true end
		AH.SearchForItemKeys = function(k) keys = k end
		AH.SendSearchQuery = function(k) sent[#sent + 1] = k.itemID end
		AH.HasFullBrowseResults = function() return true end
		AH.GetBrowseResults = function() return browse end
		AH.GetNumOwnedAuctions = function() return #owned end
		AH.GetOwnedAuctionInfo = function(i) return owned[i] end
		AH.GetNumItemSearchResults = function() return 0 end
		AH.CalculateItemDeposit = function() return 10 end
		ns.ahOpen = true
		for i = 1, 40 do
			local id = 100 + i
			env.items[id] = { name = ("Blade %02d"):format(i), quality = 2, sell = 100, classID = 2, subclassID = 7, ilvl = 20,
				equipLoc = "INVTYPE_WEAPON" }
			bags[i] = { itemID = id, stackCount = 1, hyperlink = Link(id, env.items[id].name), iconFileID = 1 }
			browse[i] = { itemKey = { itemID = id, itemLevel = 20, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 1000 + i, totalQuantity = 2 }
		end
		ns.SellScan()
	end)

	local function Answer() ns.sellTest.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end
	local function Low(id)
		for _, r in ipairs(S.rows) do if r.id == id then return S.lows[r.key] end end
	end

	it("40 items take one query, then only the row to post is searched", function()
		ns.SellScanAll(true)
		assert.equal(40, #keys)
		Answer()
		assert.same({}, sent)
		assert.equal(1007, Low(107).low)
		ns.SellScanTick()
		assert.is_nil(S.all)
		assert.same({ S.sel.id }, sent)
		assert.is_false(S.search.auto or false)
	end)

	it("searches one by one where your own auction may be the lowest", function()
		browse[3].containsOwnerItem = true -- not in the list of yours
		browse[4].containsOwnerItem = true
		owned[1] = { auctionID = 1, itemKey = browse[4].itemKey, quantity = 1, buyoutAmount = 5000, status = 0 } -- dearer than the lowest
		owned[2] = { auctionID = 2, itemKey = browse[5].itemKey, quantity = 1, buyoutAmount = browse[5].minPrice, status = 0 }
		ns.SellScanAll(true)
		Answer()
		assert.is_nil(Low(103))
		assert.equal(1004, Low(104).low)
		assert.is_nil(Low(105))
		ns.SellScanTick()
		assert.same({ 103 }, sent)
	end)

	it("an item missing from the answer has no offers", function()
		table.remove(browse, 9)
		ns.SellScanAll(true)
		Answer()
		assert.is_nil(Low(109).low)
		assert.equal(0, Low(109).units)
	end)

	it("goes one by one without an answer, with an empty one and with another search's", function()
		for _, how in ipairs({ "none", "empty", "foreign" }) do
			env.wipe(S.lows)
			S.all, S.search, sent, env.now = nil, nil, {}, 0
			ns.SellScanAll(true)
			if how == "none" then
				env.now = 5
			else
				local list = browse
				browse = how == "empty" and {} or { { itemKey = { itemID = 9 }, minPrice = 1 } }
				Answer()
				browse = list
				-- a page of another search: ours still comes, until the wait is over
				if how == "foreign" then
					ns.SellScanTick()
					assert.equal(0, #sent)
					env.now = 5
				end
			end
			ns.SellScanTick()
			assert.equal(1, #sent, how)
			assert.is_nil(S.all.quick)
		end
	end)

	it("never posts at a price of the quick look", function()
		ns.SellScanAll(true)
		Answer()
		S.all = nil
		local posted = 0
		AH.PostItem = function() posted = posted + 1 end
		S.sel = S.rows[5]
		ns.SellPost(S.sel)
		assert.equal(0, posted)
		assert.same({ S.rows[5].id }, sent)
	end)

	-- Ben, Dec 31: "it never scans all, it starts at 12 of 20"
	it("asks again what got no answer, says how many are missing and what came at once", function()
		local timers = {}
		env.C_Timer.After = function(_, fn) timers[#timers + 1] = fn end
		local function TimeOut() local t = timers timers = {} for _, fn in ipairs(t) do fn() end end
		browse[3].containsOwnerItem, browse[4].containsOwnerItem = true, true
		ns.SellScanAll(true)
		Answer()
		ns.SellScanTick()
		assert.equal("38 of 40 priced at once. Now the rest: 1 of 2 …", ns.sideStatus.sell)
		assert.equal(103, S.search.id)
		TimeOut()
		ns.SellScanTick()
		assert.equal(104, S.search.id)
		ns.sellTest.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 104 })
		ns.SellScanTick()
		assert.same({ 103, 104, 103 }, sent) -- once more
		assert.truthy(ns.sideStatus.sell:find("2 of 2", 1, true))
		TimeOut()
		ns.SellScanTick()
		assert.is_nil(S.all)
		assert.truthy(ns.sideStatus.sell:find("Scanned: 39 of 40", 1, true))
	end)

	it("the line keeps the result of the scan while the row to post is searched", function()
		ns.SellScanAll(true)
		Answer()
		ns.SellScanTick()
		assert.equal("Scanned: 40 items.", ns.sideStatus.sell)
		assert.is_true(S.search.summary)
	end)
end)
