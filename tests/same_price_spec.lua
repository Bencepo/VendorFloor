local wow = require("tests.helpers.wow")

-- Ben, Dec 25 (21:12): with several auctions of an item at one price VendorFloor bought the first
-- and moved on to the next item. Every auction at that price counts now; each purchase is still
-- one click.
describe("several auctions at the same price", function()
	local ns, env, T, db, AH
	local sent, rows

	local timers
	local function RunTimers()
		local due = timers
		timers = {}
		for _, fn in ipairs(due) do fn() end
	end
	local function Key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
		end)
		T = ns.test
		T.Init()
		db = ns.db
		db.tab, db.minProfit, db.minPercent, db.minSlot, db.bigOn = "vendor", 100, 0, 0, false
		env.now = 100
		-- timers run when the test says so (RunTimers): some re-arm themselves
		timers = {}
		env.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
		env.GetMoney = function() return 10000000 end
		ns.RecordBuy, ns.WishBought = function() end, function() end
		sent = { search = {}, bids = {} }
		rows = {}
		AH = env.C_AuctionHouse
		AH.IsThrottledMessageSystemReady = function() return true end
		AH.SendSearchQuery = function(key) sent.search[#sent.search + 1] = key.itemID end
		AH.GetItemKeyInfo = function() return { isCommodity = false } end
		AH.GetNumItemSearchResults = function() return #rows end
		AH.GetNumCommoditySearchResults = function() return 0 end
		AH.GetItemSearchResultInfo = function(_, i) return rows[i] end
		AH.HasSearchResults = function() return false end
		AH.PlaceBid = function(id) sent.bids[#sent.bids + 1] = id end
		local function Fake(t)
			return setmetatable(t or {}, {
				__index = function(self, k)
					local f = Fake()
					rawset(self, k, f)
					return f
				end,
				__call = function() end,
			})
		end
		local tabs = {}
		for _, mode in ipairs({ "vendor", "de", "flips", "sell", "craft", "wish", "auctions", "stats" }) do tabs[mode] = Fake({ label = mode }) end
		T.SetUI(Fake({ IsVisible = function() return true end, IsShown = function() return true end, tabs = tabs, hdrCells = {} }))
		T.handlers.AUCTION_HOUSE_SHOW()
		timers = {} -- the tab set-up after the show is not part of these tests
	end)

	describe("Profit side, single items", function()
		local d
		before_each(function()
			-- a bag: does not stack, the game groups equal auctions into one row
			env.items[7201] = { name = "Silk Pack", quality = 1, classID = 1, sell = 300, stack = 1 }
			d = { k = "7201:0:0:0", key = Key(7201), id = 7201, name = "Silk Pack", mode = "vendor", vendor = 300, price = 100 }
			T.AddDeal(d)
		end)

		local function Answer() T.handlers.ITEM_SEARCH_RESULTS_UPDATED(Key(7201)) end
		local function Bought(id) T.handlers.AUCTION_HOUSE_PURCHASE_COMPLETED(id) RunTimers() end

		it("counts every auction of a grouped row and stays on the item after a purchase", function()
			rows = { { auctionID = 11, buyoutAmount = 100, quantity = 3 } }
			ns.Verify(d, "buy")
			Answer()
			assert.equal("item_ready", T.Buy().state)
			assert.equal(1, T.Buy().qty)              -- one purchase is one auction
			assert.equal(3, d.count)                  -- three at that price
			env.VendorFloor_BuyNext()
			assert.same({ 11 }, sent.bids)
			rows = { { auctionID = 11, buyoutAmount = 100, quantity = 2 } }
			Bought(11)
			assert.equal("verifying", T.Buy().state)  -- the same item again, not the next find
			assert.equal(d, T.Buy().deal)
			Answer()
			assert.equal("item_ready", T.Buy().state) -- the row's ID stands for the next auction
			env.VendorFloor_BuyNext()                 -- one click per purchase
			assert.same({ 11, 11 }, sent.bids)
			rows = { { auctionID = 12, buyoutAmount = 100, quantity = 1 } }
			Bought(11)
			Answer()
			assert.equal("item_ready", T.Buy().state)
			env.VendorFloor_BuyNext()
			assert.same({ 11, 11, 12 }, sent.bids)
			rows = {}
			Bought(12)
			assert.is_nil(T.Buy().state)              -- all bought: the find is done
		end)

		it("separate auctions at the same price: the next click buys the next one", function()
			rows = { { auctionID = 21, buyoutAmount = 100, quantity = 1 }, { auctionID = 22, buyoutAmount = 100, quantity = 1 } }
			ns.Verify(d, "buy")
			Answer()
			assert.equal(2, d.count)
			env.VendorFloor_BuyNext()
			rows = { { auctionID = 22, buyoutAmount = 100, quantity = 1 } }
			Bought(21)
			Answer()
			assert.equal("item_ready", T.Buy().state)
			assert.equal(22, T.Buy().auctionID)
			assert.same({ 21 }, sent.bids)            -- nothing bought without the click
		end)

	end)

	it("Profit side, stackable goods: every unit at or below the price, over several rows", function()
		env.items[7301] = { name = "Herb", quality = 1, classID = 7, sell = 300, stack = 20 }
		local list = { { unitPrice = 100, quantity = 2 }, { unitPrice = 100, quantity = 3 }, { unitPrice = 350, quantity = 5 } }
		AH.GetNumCommoditySearchResults = function() return #list end
		AH.GetCommoditySearchResultInfo = function(_, i) return list[i] end
		local d = { k = "7301:0:0:0", key = Key(7301), id = 7301, mode = "vendor", vendor = 300, commodity = true }
		local offer = T.CommodityOffer(d, 1000000)
		assert.equal(5, offer.count)
		assert.equal(500, offer.cost)
	end)

	describe("Buy side", function()
		local S
		before_each(function()
			S = ns.shop
			env.items[5764] = { name = "Green Silk Pack", quality = 2, classID = 1, sell = 1000, stack = 1 }
		end)

		it("a row of equal auctions: one auction per click, the next after a fresh read", function()
			S.sel = { id = 5764, key = Key(5764), name = "Green Silk Pack", commodity = false }
			S.inflight = "listing"
			rows = { { auctionID = 41, buyoutAmount = 6698, quantity = 3, itemLink = "item:5764" } }
			S.ReadListings(false)
			local text, enabled = S.ButtonState()
			assert.truthy(text:find("^Buy for "))   -- one auction, not "Buy 3× for" one auction's price
			assert.is_true(enabled)
			S.Action()
			assert.same({ 41 }, sent.bids)
			assert.equal(2, S.listings[1].qty)        -- the rest of the row stays
			text, enabled = S.ButtonState()
			assert.equal("Buying …", text)
			assert.is_false(enabled)                  -- waits for the fresh listing
			S.events.AUCTION_HOUSE_PURCHASE_COMPLETED(41)
			assert.same({ 1, 6698 }, { ns.Paid.Of(5764, 5) }) -- the break-even on Sell knows it
			assert.same({ 5764 }, sent.search)        -- read again
			rows = { { auctionID = 42, buyoutAmount = 6698, quantity = 2, itemLink = "item:5764" } }
			S.ReadListings(false)
			enabled = select(2, S.ButtonState())
			assert.is_true(enabled)
			S.Action()
			assert.same({ 41, 42 }, sent.bids)
		end)

		-- Ben, Dec 30: 75 Practice Locks, the list started anew after every other purchase
		local function Three()
			S.sel = { id = 5764, key = Key(5764), name = "Green Silk Pack", commodity = false }
			S.inflight = "listing"
			rows = { { auctionID = 61, buyoutAmount = 100, quantity = 2, itemLink = "item:5764" },
				{ auctionID = 62, buyoutAmount = 100, quantity = 1, itemLink = "item:5764" },
				{ auctionID = 63, buyoutAmount = 120, quantity = 1, itemLink = "item:5764" } }
			S.ReadListings(false)
			S.listOffset = 1
		end

		it("goes on with the other rows at that price without a search, never with a dearer one", function()
			Three()
			S.Action()
			S.Action()                                -- at once: another seller, the same price
			assert.same({ 61, 62 }, sent.bids)
			assert.is_false(select(2, S.ButtonState())) -- one of 61's row is left: cheaper than 63
			S.Action()
			assert.same({ 61, 62 }, sent.bids)
			S.events.AUCTION_HOUSE_PURCHASE_COMPLETED(61)
			assert.same({}, sent.search)              -- 62 is still on its way
			S.events.AUCTION_HOUSE_PURCHASE_COMPLETED(62)
			assert.same({ 5764 }, sent.search)
		end)

		it("keeps the rows and the place in the list while it reads again", function()
			Three()
			S.Action()
			S.Action()
			S.events.AUCTION_HOUSE_PURCHASE_COMPLETED(61)
			S.events.AUCTION_HOUSE_PURCHASE_COMPLETED(62)
			assert.equal(2, #S.listings)
			assert.equal(1, S.listOffset)
			assert.is_falsy(S.loading)
			assert.is_false(select(2, S.ButtonState()))
			rows = { { auctionID = 64, buyoutAmount = 100, quantity = 1, itemLink = "item:5764" },
				{ auctionID = 63, buyoutAmount = 120, quantity = 1, itemLink = "item:5764" } }
			S.events.ITEM_SEARCH_RESULTS_UPDATED(Key(5764))
			assert.equal(1, S.listOffset)
			S.Action()
			assert.same({ 61, 62, 64 }, sent.bids)
			S.events.AUCTION_HOUSE_PURCHASE_COMPLETED(64)
			assert.same({ 5764 }, sent.search)        -- the next row is ready: no search
			assert.is_true(select(2, S.ButtonState()))
		end)

		it("reads the listing again when the confirmation does not come", function()
			S.sel = { id = 5764, key = Key(5764), name = "Green Silk Pack", commodity = false }
			S.inflight = "listing"
			rows = { { auctionID = 51, buyoutAmount = 6698, quantity = 2, itemLink = "item:5764" } }
			S.ReadListings(false)
			S.Action()
			env.now = env.now + 4
			S.Tick(env.now)
			assert.same({ 5764 }, sent.search)
		end)

		it("stackable goods: a click on a row takes the rows after it at the same price too", function()
			S.sel = { id = 1, name = "Runecloth", commodity = true }
			local a = { unit = 900, qty = 3, own = 0 }
			S.listings = { a, { unit = 900, qty = 4, own = 0 }, { unit = 1000, qty = 2, own = 0 } }
			S.RowClick({ listing = a })
			assert.equal(7, S.qty)
		end)
	end)
end)
