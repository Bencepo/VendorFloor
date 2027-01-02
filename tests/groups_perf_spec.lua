local wow = require("tests.helpers.wow")

-- Ben: searching all 25 groups took the frame rate to 0 ("insecure scripts exceeded execution
-- limit"). The run is priced in slices: here the game's clock moves 0.05 ms per unit of work.
describe("group search, 25 groups over 2000 results", function()
	it("never does more than the budget of work in one frame, and finishes", function()
		local timers, H = {}, { queries = 0 }
		local ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua",
			"Sell.lua", "SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua" }, function(e)
			e.VendorFloorDB = {}
			rawset(e, "Enum", { AuctionHouseFilter = {}, BagIndex = { ReagentBag = 5 },
				ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 } })
		end)
		ns.test.Init()
		local G = ns.Groups
		ns.ahOpen = true
		local suffixes = { "of the Monkey", "of the Bear", "of the Eagle", "of the Tiger", "of the Wolf" }
		for id = 1, 400 do
			env.items[id] = { name = "Blade " .. id, sell = 200 + id, classID = 2, subclassID = 7,
				equipLoc = "INVTYPE_WEAPON", minLevel = 1 + id % 30, ilvl = 1 + id % 30 }
		end
		local browse, names = {}, {}
		for i = 1, 2000 do
			local id, s = 1 + i % 400, 1 + i % 5
			local key = { itemID = id, itemLevel = 1 + id % 30, itemSuffix = i, battlePetSpeciesID = 0 }
			browse[i] = { itemKey = key, totalQuantity = 1, minPrice = 100 + (i * 37) % 5000 }
			names[i] = "Blade " .. id .. " " .. suffixes[s]
		end
		local AH = env.C_AuctionHouse
		AH.SendBrowseQuery = function() H.queries = H.queries + 1 end
		AH.HasFullBrowseResults = function() return true end
		AH.GetBrowseResults = function() return browse end
		AH.GetItemKeyInfo = function(k) return { itemName = names[k.itemSuffix], quality = 2 } end
		local groups = {}
		for i = 1, 25 do
			groups[i] = G.Save(nil, { name = "G" .. i, text = suffixes[1 + i % 5], type = "1h", min = 1 + i % 5, max = 30,
				useful = false })
		end
		env.debugprofilestop = function() return G.work * 0.05 end
		env.C_Timer = { After = function(s, fn) if s == 0 then timers[#timers + 1] = fn end end }

		assert.is_true(G.Search(groups))
		local worst, frames = 0, 0
		local function Frame(fn)
			local before, clock = G.work, os.clock()
			fn()
			frames = frames + 1
			worst = math.max(worst, G.work - before)
			return (os.clock() - clock) * 1000
		end
		local slowest = Frame(function() G.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end)
		while timers[1] do
			local fn = table.remove(timers, 1)
			slowest = math.max(slowest, Frame(fn))
		end
		assert.is_nil(G.job)
		assert.is_nil(G.run)
		assert.truthy(G.result and #G.result.list > 0)
		-- 4 ms at 0.05 ms a unit
		assert.is_true(worst <= 81, "work units in one frame: " .. worst)
		assert.is_true(frames > 100)
		print(("\n[perf] 25 groups, 2000 results: %d frames, at most %d work units, slowest %.1f ms, %d finds"):format(
			frames, worst, slowest, #G.result.list))
	end)
end)
