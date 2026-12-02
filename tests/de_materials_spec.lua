local wow = require("tests.helpers.wow")

-- Before a disenchant scan, VendorFloor refreshes the prices of disenchant materials older
-- than 15 minutes; a regular scan must not value gear at prices from the last full scan.
describe("disenchant material prices", function()
	local ns, env, T, db, searched, browsed, prices

	before_each(function()
		searched, browsed, prices = {}, 0, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			e.C_AuctionHouse = {
				MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
				SendSearchQuery = function(key) searched[#searched + 1] = key.itemID end,
				SendBrowseQuery = function() browsed = browsed + 1 end,
				HasFullCommoditySearchResults = function(id) return prices[id] ~= nil end,
				GetNumCommoditySearchResults = function(id) return prices[id] and 1 or 0 end,
				GetCommoditySearchResultInfo = function(id) return { unitPrice = prices[id], quantity = 20, numOwnerItems = 0 } end,
				HasSearchResults = function() return false end,
				GetNumItemSearchResults = function() return 0 end,
				IsThrottledMessageSystemReady = function() return true end,
			}
		end)
		T = ns.test
		T.Init()
		db = ns.db
		T.handlers.AUCTION_HOUSE_SHOW()
		db.tab = "de"
	end)

	-- answers every material search with a price and steps the check to its end
	local function RunCheck()
		for _ = 1, 60 do
			if not T.Craft().active then return end
			local id = T.Craft().cur
			if id then prices[id] = 18997 end
			env.now = env.now + 2
			T.ClearSent()
			T.CraftTick(env.now)
		end
	end

	it("checks stale material prices first, then scans gear", function()
		T.StartScan()
		assert.is_true(T.Craft().active)
		assert.equal("mats", T.Craft().purpose)
		assert.equal(23, #T.Craft().list)
		assert.equal(0, browsed)
		RunCheck()
		assert.is_false(T.Craft().active == true)
		assert.equal(23, #searched)
		assert.equal(1, browsed)
		assert.is_true(T.Scan().active)
		-- the large radiant shard is now valued at the fresh price
		assert.equal(18997, ns.LowValue(ns.PlainKey(11178)))
	end)

	it("skips the check while all prices are fresh", function()
		T.StartScan()
		RunCheck()
		T.Scan().active = false
		env.now = env.now + 60
		local before = #searched
		T.StartScan()
		assert.equal(before, #searched)
		assert.equal(2, browsed)
	end)

	it("does not search a material without auctions again every round", function()
		T.StartScan()
		for _ = 1, 60 do -- nobody sells anything: every search times out
			if not T.Craft().active then break end
			env.now = env.now + 5
			T.ClearSent()
			T.CraftTick(env.now)
		end
		assert.equal(1, browsed)
		T.Scan().active = false
		local before = #searched
		env.now = env.now + 60
		T.StartScan()
		assert.equal(before, #searched)
		-- after 15 minutes they are searched again
		T.Scan().active = false
		env.now = env.now + 900
		T.StartScan()
		assert.is_true(T.Craft().active)
	end)

	it("the vendor tab does not check materials", function()
		db.tab = "vendor"
		T.StartScan()
		assert.is_false(T.Craft().active == true)
		assert.equal(1, browsed)
	end)
end)
