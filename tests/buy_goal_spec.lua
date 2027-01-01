local wow = require("tests.helpers.wow")

-- How many to buy of an item that does not stack (2.2, Ben, Dec 30: 75 Practice Locks): one click per
-- auction, the button counts along and stops at the number.
describe("amount to buy of single items", function()
	local ns, env, S, rows, bids, searches, status

	local function Key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end
	local function Row(id, price, n) return { auctionID = id, buyoutAmount = price, quantity = n or 1, itemLink = "item:6712" } end

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e) e.VendorFloorDB = {} end)
		ns.test.Init()
		env.now, rows, bids, searches = 100, {}, {}, 0
		env.C_Timer = { After = function() end }
		env.GetMoney = function() return 10000000 end
		env.items[6712] = { name = "Practice Lock", quality = 1, classID = 7, sell = 100, stack = 1 }
		local AH = env.C_AuctionHouse
		AH.IsThrottledMessageSystemReady = function() return true end
		AH.SendSearchQuery = function() searches = searches + 1 end
		AH.GetItemKeyInfo = function() return { itemName = "Practice Lock", isCommodity = false } end
		AH.GetNumItemSearchResults = function() return #rows end
		AH.GetNumCommoditySearchResults = function() return 0 end
		AH.GetItemSearchResultInfo = function(_, i) return rows[i] end
		AH.PlaceBid = function(id) bids[#bids + 1] = id end
		ns.ahOpen = true
		S = ns.shop
		S.sel = { id = 6712, key = Key(6712), name = "Practice Lock" }
	end)
	local function Read(list)
		rows, S.inflight = list, "listing"
		S.ReadListings(false)
	end
	local function Bought(id) S.events.AUCTION_HOUSE_PURCHASE_COMPLETED(id) end
	local function Button() return S.ButtonState() end

	it("is off at 1: the button stays as it was", function()
		Read({ Row(1, 420), Row(2, 420) })
		assert.is_nil(S.Goal())
		assert.truthy(Button():find("^Buy for "))
	end)

	it("counts confirmed purchases and stops at the number, however fast the clicks", function()
		Read({ Row(1, 420), Row(2, 420), Row(3, 420), Row(4, 420) })
		S.SetQty(3)
		assert.truthy(Button():find("^Buy 1 of 3 for "))
		for _ = 1, 6 do S.Action() end
		assert.same({ 1, 2, 3 }, bids)
		assert.equal(0, S.Goal().got)           -- nothing confirmed yet
		assert.is_false(select(2, Button()))
		Bought(1) Bought(2) Bought(3)
		assert.equal(3, S.Goal().got)
		assert.equal(1260, S.Goal().spent)
		assert.equal("3 bought", (Button()))
		S.Action()
		assert.equal(3, #bids)
		S.SetQty(1)                             -- a new number starts anew
		assert.is_nil(S.Goal())
		assert.is_true(select(2, Button()))
	end)

	it("goes on over a fresh read of the auctions", function()
		Read({ Row(1, 420, 5) })
		S.SetQty(4)
		S.Action()
		Bought(1)
		assert.equal(1, searches)
		Read({ Row(9, 420, 4) })
		assert.truthy(Button():find("^Buy 2 of 4 for "))
	end)

	it("a purchase somebody else was faster with does not count", function()
		Read({ Row(1, 420), Row(2, 420), Row(3, 420) })
		S.SetQty(2)
		S.Action()
		S.Action()
		Bought(2)
		assert.is_false(select(2, Button()))
		env.now = env.now + 6
		S.Tick(env.now)
		assert.equal(1, searches)               -- looks how it is now
		Read({ Row(3, 420) })
		assert.truthy(Button():find("^Buy 2 of 2 for "))
		S.Action()
		assert.same({ 1, 2, 3 }, bids)
	end)

	it("asks for a second click when the next one is over 10 % dearer than the first", function()
		Read({ Row(1, 400), Row(2, 440), Row(3, 441), Row(4, 480) })
		S.SetQty(4)
		S.Action()
		S.Action()                              -- 440: 10 %, still fine
		S.Action()
		assert.same({ 1, 2 }, bids)
		S.Action()                              -- a fast click right after it does not run through
		assert.same({ 1, 2 }, bids)
		env.now = env.now + 1
		S.Action()
		assert.same({ 1, 2, 3 }, bids)
		S.Action()                              -- 480 is within 10 % of what was allowed
		assert.same({ 1, 2, 3, 4 }, bids)
	end)

	it("says when fewer are for sale and still buys those", function()
		Read({ Row(1, 400), Row(2, 400) })
		S.SetQty(75)
		assert.truthy(ns.sideStatus.shop:find("^Only 2 for sale"))
		S.Action()
		assert.same({ 1 }, bids)
	end)

	it("takes the amount of a craft or a Waylaid list, and another item starts anew", function()
		ns.ShopOpenItem(6712, 5)
		Read({ Row(1, 400) })
		assert.equal(5, S.Goal().n)
		S.Open({ id = 6712, key = Key(6712), name = "Practice Lock" })
		assert.is_nil(S.goal)
		assert.equal(1, S.qty)
	end)

	it("never counts for stackable goods", function()
		ns.ShopOpenItem(6712, 5)
		S.sel.commodity = true
		assert.is_nil(S.Goal())
	end)
end)
