local wow = require("tests.helpers.wow")

-- The list of a full scan takes up to half a minute to arrive: the auctions already there are read meanwhile.
describe("full scan, read while the list arrives", function()
	local ns, env, T, there, offset, filled, looked, loads

	local N = 3000

	before_each(function()
		there, offset, filled, looked, loads = 0, 0, N, {}, true
		local clock = 0
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			e.debugprofilestop = function() clock = clock + 1; return clock end
			e.C_AuctionHouse = {
				MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
				ReplicateItems = function() end,
				GetNumReplicateItems = function() return there end,
				IsThrottledMessageSystemReady = function() return true end,
				GetReplicateItemLink = function() return nil end,
				-- auction i: one of 50 items, 1 to 7 units for 5s (the vendor pays 10s each)
				GetReplicateItemInfo = function(i)
					if i >= there or i >= filled then return nil end
					looked[i] = (looked[i] or 0) + 1
					local n = i + offset
					return nil, nil, n % 7 + 1, 1, true, 1, 0, 0, 0, 500, 0, false, nil, "Seller", nil, 0, 7000 + n % 50,
						loads or n % 3 > 0
				end,
			}
		end)
		for i = 0, 49 do env.items[7000 + i] = { name = "Item " .. i, sell = 1000, stack = 20, equipLoc = "" } end
		T = ns.test
		T.Init()
		T.handlers.AUCTION_HOUSE_SHOW()
	end)

	local function Frames(n, each)
		for i = 1, n do
			env.now = env.now + 0.05
			if each then each(i) end
			if T.Full().active then T.FullTick(env.now) end
		end
	end

	local function Start(n)
		T.StartFull()
		there = n
		T.handlers.REPLICATE_ITEM_LIST_UPDATE()
	end

	-- units and profit of every find
	local function Finds()
		local out = {}
		for _, d in ipairs(T.Deals()) do out[d.id] = d.count .. " " .. d.profit end
		return out
	end

	-- what has to come out: the list as it is at the end
	local function Expected()
		local units, out = {}, {}
		for i = offset, offset + there - 1 do units[i % 50] = (units[i % 50] or 0) + i % 7 + 1 end
		local sum = {}
		for i = offset, offset + there - 1 do
			local c = i % 7 + 1
			sum[i % 50] = (sum[i % 50] or 0) + (1000 - 500 / c) * c
		end
		for k, n in pairs(units) do out[7000 + k] = n .. " " .. sum[k] end
		return out
	end

	local function SameFinds()
		local want, got = Expected(), Finds()
		for id, text in pairs(want) do
			local n, profit = text:match("^(%S+) (%S+)$")
			local m, gain = (got[id] or "0 0"):match("^(%S+) (%S+)$")
			assert.equal(tonumber(n), tonumber(m))
			assert.near(tonumber(profit), tonumber(gain), 0.01)
		end
	end

	it("has read most of it once the list is complete, each auction once", function()
		Start(500)
		Frames(40, function(i) if i % 5 == 0 and there < N then there = there + 500 end end)
		assert.equal("arriving", T.Full().phase)
		assert.equal(N, T.Full().index)
		Frames(200)
		assert.is_false(T.Full().active)
		SameFinds()
		for i = 0, N - 1 do assert.is_true(looked[i] <= (i % 500 == 0 and 3 or 1)) end
	end)

	it("waits at an auction that is not filled yet and reads it later", function()
		filled = 700
		Start(1000)
		Frames(30)
		assert.equal(700, T.Full().index)
		filled = N
		Frames(200)
		assert.is_false(T.Full().active)
		SameFinds()
	end)

	it("reads from the start when the auctions changed places", function()
		Start(1000)
		Frames(30)
		assert.equal(1000, T.Full().index)
		offset = 11
		there = 2000
		Frames(300)
		assert.is_false(T.Full().active)
		SameFinds()
		assert.matches("the list changed while it arrived", table.concat(ns.db.fullLog, "\n"))
	end)

	it("reads from the start when the list gets shorter", function()
		Start(2000)
		Frames(30)
		assert.is_true(T.Full().index > 600)
		offset, there = 11, 600
		Frames(300)
		assert.is_false(T.Full().active)
		SameFinds()
	end)

	it("auctions without their item data are read later, none twice", function()
		loads = false
		Start(1000)
		Frames(30)
		assert.is_true(T.Full().pendN > 0)
		loads = true
		Frames(200)
		assert.is_false(T.Full().active)
		SameFinds()
	end)

	it("waits two seconds for \"all info\" once the list is complete, no longer six", function()
		loads = false -- never comes for a third of them
		Start(1000)
		local ended
		Frames(300, function() if not T.Full().active then ended = ended or env.now end end)
		assert.is_true(ended < 5) -- the list counts as complete after 2 s
		SameFinds()
	end)

	it("counts the share against the last full scan, without one the button waits", function()
		Start(1000)
		Frames(25)
		assert.is_nil(ns.FullFraction())
		T.handlers.AUCTION_HOUSE_CLOSED()
		T.handlers.AUCTION_HOUSE_SHOW()
		ns.db.lastFull, ns.db.fullRead, there = 0, 2000, 0
		Start(1000)
		Frames(25)
		assert.near(0.4, ns.FullFraction(), 0.001) -- half of it, and reading is 80 %
		assert.equal(2000, ns.FullTotal())
	end)

	it("the auction house closing meanwhile ends it", function()
		Start(1000)
		Frames(5)
		T.handlers.AUCTION_HOUSE_CLOSED()
		Frames(5)
		assert.is_false(T.Full().active)
		assert.equal(0, #T.Deals())
	end)
end)
