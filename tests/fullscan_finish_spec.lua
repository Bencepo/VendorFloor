local wow = require("tests.helpers.wow")

-- The end of a full scan is evaluated over several frames (phase "finishing").
describe("full scan evaluation", function()
	local ns, env, T, clock
	local N = 100

	before_each(function()
		clock = 0
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			-- every call is five milliseconds later: the frame budget runs out after a few items
			e.debugprofilestop = function() clock = clock + 5; return clock end
			e.C_AuctionHouse = {
				MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
				ReplicateItems = function() end,
				GetNumReplicateItems = function() return N end,
				IsThrottledMessageSystemReady = function() return true end,
				GetReplicateItemLink = function() return nil end,
				-- auction i: item 7000 + i, one unit for 5s (the vendor pays 10s)
				GetReplicateItemInfo = function(i)
					return nil, nil, 1, 1, true, 1, 0, 0, 0, 500, 0, false, nil, "Seller", nil, 0, 7000 + i, true
				end,
			}
		end)
		for i = 0, N - 1 do env.items[7000 + i] = { name = "Item " .. i, sell = 1000, stack = 20, equipLoc = "" } end
		T = ns.test
		T.Init()
		T.handlers.AUCTION_HOUSE_SHOW()
	end)

	local function ToFinishing()
		T.StartFull()
		T.handlers.REPLICATE_ITEM_LIST_UPDATE()
		local full = T.Full()
		for _ = 1, 10 do
			if full.phase == "finishing" then break end
			env.now = env.now + 3
			T.FullTick(env.now)
		end
		return full
	end

	it("spreads the evaluation over several ticks and ends with every find", function()
		local full = ToFinishing()
		assert.equal("finishing", full.phase)
		T.FullTick(env.now)
		assert.is_true(full.active) -- not done after one tick
		local ticks = 1
		while full.active and ticks < 100 do
			T.FullTick(env.now)
			ticks = ticks + 1
		end
		assert.is_false(full.active)
		assert.is_true(ticks > 2)
		assert.equal(N, #T.Deals())
		assert.truthy(ns.db.prices["7000:0:0:0"])
	end)

	it("stops cleanly when the auction house closes during the evaluation", function()
		local full = ToFinishing()
		T.FullTick(env.now)
		T.handlers.AUCTION_HOUSE_CLOSED()
		T.FullTick(env.now)
		assert.is_false(full.active)
		assert.is_nil(full.fin)
	end)

	it("reads the waiting auctions of one item over several frames and misses none", function()
		T.StartFull()
		local full, asked = T.Full(), {}
		local list = {}
		for i = 0, N - 1 do list[#list + 1] = i end
		-- one item with a hundred auctions; every third has no complete data yet
		local complete = false
		env.C_AuctionHouse.GetReplicateItemInfo = function(i)
			asked[i] = (asked[i] or 0) + 1
			return nil, nil, 1, 1, true, 1, 0, 0, 0, 500, 0, false, nil, "Seller", nil, 0, 7000, complete or i % 3 ~= 0
		end
		full.pend, full.pendN = { [7000] = list }, N
		local tries = 1
		while not ns.FullRetry(7000, clock + 20) and tries < 100 do tries = tries + 1 end
		assert.is_true(tries > 1 and tries < 100)
		for i = 0, N - 1 do assert.equal(1, asked[i]) end
		assert.equal(34, full.pendN)
		assert.equal(34, #full.pend[7000])
		complete = true
		while not ns.FullRetry(7000, clock + 20) do end
		assert.equal(0, full.pendN)
		assert.is_nil(full.pend[7000])
		assert.equal(N, #full.items["7000:0:0:0"].a)
	end)
end)
