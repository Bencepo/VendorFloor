local wow = require("tests.helpers.wow")

-- Ben, Dec 27: with continuous mode on the Profit side nothing could be bought on the Buy side; its
-- checks followed each other without a gap and held the button and the auction house.
describe("the Buy side while the Profit side runs by itself", function()
	local ns, env, S, searched, bids, listed

	local function Key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end
	local function Deal(id) return { k = "vendor|" .. id, id = id, key = Key(id), name = "Find " .. id, mode = "vendor", vendor = 500, price = 50 } end

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua", "Auctions.lua" },
			function(e)
				e.VendorFloorDB = { tab = "vendor", loop = true, interval = 1 }
				e.VendorFloorCharDB = { side = "shop" }
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			end)
		ns.test.Init()
		S = ns.shop
		searched, bids, listed = {}, {}, {}
		env.now = 100
		env.GetMoney = function() return 1000000 end
		local AH = env.C_AuctionHouse
		AH.IsThrottledMessageSystemReady = function() return true end
		AH.SendSearchQuery = function(key) searched[#searched + 1] = key.itemID end
		AH.HasSearchResults = function() return false end
		AH.GetNumOwnedAuctions = function() return 0 end
		AH.GetNumCommoditySearchResults = function() return 0 end
		AH.GetNumItemSearchResults = function(key) return key.itemID == 7 and #listed or 0 end
		AH.GetItemSearchResultInfo = function(_, i) return listed[i] end
		AH.PlaceBid = function(id) bids[#bids + 1] = id end
		ns.ahOpen = true
		ns.SetSide("shop")
		listed = { { auctionID = 11, buyoutAmount = 900, quantity = 1 }, { auctionID = 12, buyoutAmount = 950, quantity = 1 } }
	end)

	local function Queue()
		for id = 1, 3 do ns.queue[id] = Deal(id) end
		ns.PumpCheck()
		assert.equal("check", ns.buy.purpose)
		assert.same({ 1 }, searched)
	end
	local function Open()
		S.Open({ id = 7, key = Key(7), name = "Sword", commodity = false })
		env.now = env.now + 1
		ns.Tick()
		if S.inflight then S.ReadListings(false) end
	end

	it("opens an item at once although checks are waiting, and buys it", function()
		Queue()
		Open()
		assert.equal(7, searched[2])
		assert.is_nil(ns.buy.state)
		assert.equal(1, ns.queue[1].id) -- the check that gave way is the next one again
		local text, on = S.ButtonState()
		assert.is_true(on, text)
		-- the ticks in between start no check
		for _ = 1, 5 do
			env.now = env.now + 1
			ns.Tick()
		end
		assert.is_nil(ns.buy.state)
		S.Action()
		assert.same({ 11 }, bids)
	end)

	it("goes on with the checks when you have done nothing for a while; a click still wins", function()
		Queue()
		Open()
		env.now = env.now + 16
		ns.Tick()
		assert.equal("check", ns.buy.purpose)
		assert.equal(1, searched[3])
		local _, on = S.ButtonState()
		assert.is_true(on)
		S.Action()
		assert.same({ 11 }, bids)
		assert.is_nil(ns.buy.state)
		assert.is_true(S.Quiet())
	end)

	it("a Profit purchase still holds the button, the other sides hold nothing back", function()
		Open()
		ns.buy.state, ns.buy.purpose, ns.buy.deal = "item_ready", "buy", Deal(1)
		local _, on = S.ButtonState()
		assert.is_false(on)
		assert.is_false(ns.YieldCheck())
		ns.buy.state = nil
		assert.is_true(S.Quiet())
		ns.SetSide("buy")
		assert.is_false(S.Quiet())
	end)

	it("the next round waits for you too", function()
		Open()
		local rounds = 0
		ns.NextRound = function() rounds = rounds + 1 end
		ns.scan.nextAt = env.now
		ns.Tick()
		assert.equal(0, rounds)
		env.now = env.now + 16
		ns.scan.nextAt = env.now
		ns.Tick()
		assert.equal(1, rounds)
	end)
end)
