local wow = require("tests.helpers.wow")

-- Ben, Dec 26: of 24,373 rows 21,759 never got a name and were left out, after a minute of waiting.
describe("groups: names of the item list", function()
	local ns, env, G, AH, asked, browse, timers, known, SUFFIX

	before_each(function()
		asked, browse, timers, known = 0, {}, {}, {}
		SUFFIX = { [11] = " of the Monkey", [12] = " of the Owl", [13] = " of the Bear" }
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua",
			"Sell.lua", "SellRows.lua", "Auctions.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua" }, function(e)
			e.VendorFloorDB = {}
			rawset(e, "Enum", { AuctionHouseFilter = {}, BagIndex = { ReagentBag = 5 } })
			e.C_Timer = { After = function(s, fn) timers[#timers + 1] = { at = e.now + s, fn = fn } end }
		end)
		ns.test.Init()
		G, AH = ns.Groups, env.C_AuctionHouse
		ns.ahOpen = true
		ns.RefreshWindow = function() end
		for id = 1, 200 do
			env.items[id] = { name = "Blade " .. id, sell = 200, classID = 2, subclassID = 7, equipLoc = "INVTYPE_WEAPON",
				minLevel = 10, ilvl = 15, quality = 2 }
		end
		for i = 0, 599 do
			browse[i + 1] = { itemKey = { itemID = 1 + i % 200, itemLevel = 15, itemSuffix = 11 + math.floor(i / 200), battlePetSpeciesID = 0 },
				totalQuantity = 1, minPrice = 500 }
		end
		AH.IsThrottledMessageSystemReady = function() return true end
		AH.SendBrowseQuery = function() end
		AH.HasFullBrowseResults = function() return true end
		AH.GetBrowseResults = function() return browse end
		-- the game answers for a key only on the second time of asking
		AH.GetItemKeyInfo = function(k)
			asked = asked + 1
			local uid = k.itemID .. ":" .. k.itemSuffix
			if not known[uid] then known[uid] = true return nil end
			return { itemName = "Blade " .. k.itemID .. SUFFIX[k.itemSuffix], quality = 2 }
		end
	end)

	local function Advance(s)
		local stop = env.now + s
		while true do
			table.sort(timers, function(a, b) return a.at < b.at end)
			if not timers[1] or timers[1].at > stop then break end
			local t = table.remove(timers, 1)
			env.now = math.max(env.now, t.at)
			t.fn()
		end
		env.now = stop
	end

	local function Run()
		local g = G.Save(nil, { name = "M", text = "of the Monkey", type = "1h", min = 0, max = 0, useful = false })
		local run
		G.Search(g)
		run = G.run
		G.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
		Advance(3)
		return run
	end

	it("learns a suffix from a few rows and names all the others with it", function()
		local run = Run()
		assert.is_nil(G.run)
		assert.equal(0, #run.unnamed)
		assert.is_true(asked <= 30, "asked " .. asked)
		assert.equal(" of the Monkey", ns.db.suffixText.text[11])
		local names = {}
		local monkeys = 0
		for _, e in ipairs(run.list) do
			names[e.name] = true
			if e.name:find("Monkey", 1, true) then monkeys = monkeys + 1 end
		end
		assert.equal(200, monkeys)
		assert.is_true(#run.list <= 210) -- the others only where they were asked
		assert.is_true(names["Blade 1 of the Monkey"] and names["Blade 200 of the Monkey"])
	end)

	it("a number that stands for another text now is learned anew, no row keeps the old one", function()
		ns.db.suffixText = { locale = "enUS", text = { [11] = " of the Whale", [12] = " of the Owl", [13] = " of the Bear" } }
		local run = Run()
		assert.equal(" of the Monkey", ns.db.suffixText.text[11])
		local wrong, right = 0, 0
		for _, e in ipairs(run.list) do if e.name:find("Whale", 1, true) then wrong = wrong + 1 end end
		for _, e in ipairs(run.list) do if e.name:find("Monkey", 1, true) then right = right + 1 end end
		assert.same({ 0, 200 }, { wrong, right })
	end)

	it("keeps what the scan saw, by level and suffix, but no price that may be your own", function()
		browse[7].containsOwnerItem = true
		Run()
		local today = math.floor(os.time() / 86400)
		assert.equal(500, ns.db.lows["1:15:11:0"][1])
		assert.equal(500, ns.db.lows["1:15:12:0"][1]) -- a suffix no group wants prices similar items later
		assert.equal(500, ns.db.lowDays["200:15:13:0"][today])
		assert.is_nil(ns.db.lows["7:15:11:0"])
		ns.db.lowDays["9:1:1:0"] = { [today - 40] = 5 }
		ns.db.lowDays["8:1:1:0"] = { [today - 40] = 5, [today - 1] = 6 }
		ns.PruneDB()
		assert.is_nil(ns.db.lowDays["9:1:1:0"])
		assert.same({ [today - 1] = 6 }, ns.db.lowDays["8:1:1:0"])
	end)

	it("a stored low the last search no longer saw is not on offer any more", function()
		Run()
		local what = { id = 2, level = 15, num = 11, suffix = " of the Monkey" }
		local function Listed(at)
			ns.db.lows["1:16:11:0"] = { 7, at }
			G.Forget()
			for _, e in ipairs(G.Substitutes(what)) do
				if e.id == 1 and e.level == 16 then return e.listed or "gone" end
			end
		end
		assert.equal("gone", Listed(os.time() - 3600))
		assert.equal(7, Listed(os.time() + 1))
	end)

	it("stops waiting for names that never come", function()
		AH.GetItemKeyInfo = function() return nil end
		G.Search(G.Save(nil, { name = "M", text = "of the Monkey", type = "1h", min = 0, max = 0, useful = false }))
		G.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
		Advance(3)
		assert.is_nil(G.run)
	end)

	-- Ben, Dec 30: 28 groups for blue items without a text fitted every name, all rows were loaded
	it("a group for a quality alone loads item by item in portions and keeps only that quality", function()
		local there, most, asks = {}, 0, 0
		browse = {}
		AH.GetBrowseResults = function() return browse end
		for id = 1001, 4000 do
			env.items[id] = { name = "Ring " .. id, sell = 200, classID = 4, subclassID = 0, equipLoc = "INVTYPE_FINGER", minLevel = 30, ilvl = 35,
				quality = id % 100 == 0 and 3 or 2 }
			browse[#browse + 1] = { itemKey = { itemID = id, itemLevel = 35, itemSuffix = 0, battlePetSpeciesID = 0 }, totalQuantity = 1, minPrice = 500 }
		end
		for i = 0, 5999 do -- green ones with a suffix, their items not loaded
			browse[#browse + 1] = { itemKey = { itemID = 1001 + i % 3000, itemLevel = 35, itemSuffix = 11 + i % 3, battlePetSpeciesID = 0 }, totalQuantity = 1, minPrice = 500 }
		end
		ns.db.suffixText = { locale = "enUS", text = { [11] = SUFFIX[11], [12] = SUFFIX[12], [13] = SUFFIX[13] } }
		AH.GetItemKeyInfo = function(k) return { itemName = "Ring " .. k.itemID .. (SUFFIX[k.itemSuffix] or ""), quality = 2 } end
		env.C_Item.IsItemDataCachedByID = function(id) return there[id] == true end
		env.C_Item.RequestLoadItemDataByID = function(id)
			asks = asks + 1
			env.C_Timer.After(0.1, function() there[id] = true end)
		end
		local step, at = 0, -1
		local load = env.C_Item.RequestLoadItemDataByID
		env.C_Item.RequestLoadItemDataByID = function(id)
			if env.now ~= at then at, step = env.now, 0 end
			step = step + 1
			most = math.max(most, step)
			load(id)
		end
		G.Search(G.Save(nil, { name = "Blue", text = "", type = "a:0", min = 0, max = 0, qmin = 3, qmax = 3, useful = false }))
		local run = G.run
		G.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
		Advance(8)
		assert.is_nil(G.run)                       -- done within seconds
		assert.is_true(most <= 200, "at once " .. most)
		assert.is_true(asks <= 3000, "asked " .. asks)
		local blue = 0
		for _, e in ipairs(run.list) do if e.quality == 3 and (e.key.itemSuffix or 0) == 0 then blue = blue + 1 end end
		assert.equal(30, blue)
		assert.is_true(#run.list <= 60, "rows " .. #run.list) -- of 9,000: the green ones go no further
	end)

	it("an auction of yours that ran out does not throw out the search on its way", function()
		local sent, ready, mine = 0, false, 0
		AH.IsThrottledMessageSystemReady = function() return ready end
		AH.SendBrowseQuery = function() sent = sent + 1 end
		AH.QueryOwnedAuctions = function() mine = mine + 1 end
		G.Search(G.Save(nil, { name = "M", text = "of the Monkey", type = "1h", min = 0, max = 0, useful = false }))
		ns.ownTest.OnEvent(nil, "AUCTION_CANCELED", 77)
		ready = true
		ns.FlushSend()
		assert.same({ 1, 0 }, { sent, mine })
		Advance(1)
		assert.equal(1, mine)
		assert.is_truthy(G.run)
	end)
end)
