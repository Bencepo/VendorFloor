local wow = require("tests.helpers.wow")

-- Sources.lua (Ben, Jan 2): continuous mode reads the list in parts, the ones that bring finds more often.
describe("parts of the item list", function()
	local ns, env, T, db, AH, S, asked, page

	local function Key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end
	local function Result(id, price) return { itemKey = Key(id), minPrice = price, totalQuantity = 1 } end
	local function Answer(rows)
		page = rows or {}
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
	end
	local function Finish(rows) -- answers every query of the part
		local n = 0
		while T.Scan().active and n < 40 do Answer(rows) n = n + 1 end
		return n
	end

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e) e.VendorFloorDB = {} end)
		T, S = ns.test, ns.Sources
		T.Init()
		db = ns.db
		db.tab, db.minProfit, db.minEach, db.bigOn = "vendor", 100, 0, false
		env.now = 5000
		asked, page = {}, {}
		AH = env.C_AuctionHouse
		AH.IsThrottledMessageSystemReady = function() return true end
		AH.SendBrowseQuery = function(q)
			local f = q.itemClassFilters[1]
			asked[#asked + 1] = f and (f.classID .. ":" .. (f.subClassID or "")) or "all"
		end
		AH.SearchForItemKeys = function() asked[#asked + 1] = "keys" end
		AH.SendSearchQuery = function(key) asked[#asked + 1] = "check " .. key.itemID end
		AH.HasFullBrowseResults = function() return true end
		AH.GetBrowseResults = function() return page end
		AH.GetItemKeyInfo = function() return { isCommodity = false } end
		AH.GetNumItemSearchResults = function() return 0 end
		AH.HasSearchResults = function() return false end
		T.handlers.AUCTION_HOUSE_SHOW()
		asked = {}
	end)

	it("reads the whole list first, then the parts, every one within its time", function()
		ns.NextRound()
		assert.same({ "all" }, asked)
		Finish({ Result(1, 5) })
		local seen = {}
		for _ = 1, 40 do
			env.now = env.now + 10
			ns.NextRound()
			seen[T.Scan().src] = true
			Finish({ Result(1, 5) })
		end
		for _, part in ipairs(S.PARTS) do assert.is_true(seen[part.key]) end
		assert.is_nil(seen.whole)
	end)

	it("asks one class a query and leaves out empty ones for an hour", function()
		ns.StartScan(S.PARTS[1])
		assert.equal(#S.PARTS[1], Finish({}))
		for _, q in ipairs(asked) do assert.truthy(q:match("^%d+:%d*$")) end
		asked = {}
		ns.StartScan(S.PARTS[2])
		assert.same({ "2:" }, asked)
		Finish({ Result(1, 5) })
		asked = {}
		ns.StartScan(S.PARTS[1]) -- all its classes empty: the whole list instead of nothing
		assert.same({ "all" }, asked)
	end)

	it("goes on when a class does not answer at all", function()
		ns.StartScan(S.PARTS[1])
		env.now = env.now + 2
		T.Tick()
		assert.equal(1, #asked)
		env.now = env.now + 1.5
		T.Tick()
		assert.equal(2, #asked)
	end)

	it("checks a strong find before the next class is asked", function()
		env.items[70] = { name = "Cheap Ore", quality = 1, classID = 7, sell = 900 }
		ns.StartScan(S.PARTS[1])
		Answer({ Result(70, 50) })
		assert.same({ "0:", "check 70" }, asked)
		T.handlers.ITEM_SEARCH_RESULTS_UPDATED(Key(70)) -- gone
		assert.same({ "0:", "check 70", "1:" }, asked)
		assert.is_true(T.Scan().active)
	end)

	it("only takes finds of its own classes for gone", function()
		env.items[71] = { name = "Ore", quality = 1, classID = 7, sell = 900 }
		env.items[72] = { name = "Sword", quality = 1, classID = 2, subclassID = 7, sell = 900 }
		for _, id in ipairs({ 71, 72 }) do
			T.AddDeal({ k = id .. ":0:0:0", id = id, name = "x", vendor = 900, price = 50, count = 1, profit = 850, listed = 1, mode = "vendor", key = Key(id) })
		end
		ns.StartScan(S.PARTS[2])
		Finish({ Result(1, 5) })
		assert.equal(1, #T.Deals())
		assert.equal(71, T.Deals()[1].id)
	end)

	it("a part that brings finds comes up more often", function()
		S.Start("whole") S.Done("whole", 40, 10000)
		local count = {}
		for _ = 1, 60 do
			local part = S.Next(false)
			count[part.key] = (count[part.key] or 0) + 1
			S.Start(part.key)
			if part.key == "mail" then S.Found({ id = 1, profit = 9000 }) end
			env.now = env.now + 8
			S.Done(part.key, 8, 3000)
		end
		for _, key in ipairs({ "cloth", "leather", "armor", "weapons" }) do assert.is_true(count.mail > 2 * count[key]) end
	end)

	it("a whole list broken off does not count as read and comes again after one part", function()
		ns.NextRound()
		assert.equal("whole", T.Scan().src)
		ns.StopScan() -- another tab, a full scan
		for _ = 1, 3 do -- never twice in a row, however often it is broken off
			assert.is_not.equal("quick", S.Next(true).key)
			ns.NextRound()
			assert.is_not.equal("whole", T.Scan().src)
			Finish({ Result(1, 5) })
			ns.NextRound()
			assert.equal("whole", T.Scan().src)
			ns.StopScan()
		end
		S.Forget() -- the auction house closed meanwhile: a part first, too
		ns.NextRound()
		assert.is_not.equal("whole", T.Scan().src)
		Finish({ Result(1, 5) })
		ns.NextRound()
		assert.equal("whole", T.Scan().src)
		Finish({ Result(1, 5) })
		env.now = env.now + S.WHOLE - 60
		assert.truthy(S.Next(false))
		env.now = env.now + 61
		assert.is_nil(S.Next(false))
	end)

	it("a whole list read only in part does not count as read", function()
		S.Start("whole") S.Done("whole", 20, 5000, true)
		assert.truthy(S.Next(true))
		S.Start("cloth") S.Done("cloth", 9, 3000)
		assert.is_nil(S.Next(true))
	end)

	it("the parts are left alone when they miss rows, and trusted for a day when they do not", function()
		S.Start("whole") S.Done("whole", 40, 10000)
		for _, p in ipairs(S.PARTS) do S.Done(p.key, 8, 1000) end
		assert.is_false(S.On())
		db.sourcesOff = nil
		S.Forget()
		S.Start("whole") S.Done("whole", 40, 10000)
		for _, p in ipairs(S.PARTS) do S.Done(p.key, 8, 1700) end
		assert.is_true(S.On())
		assert.truthy(db.sourceOk)
		S.Forget() -- the next visit starts with the parts
		assert.truthy(S.Next(false))
	end)

	it("keeps what became of a find", function()
		S.Start("goods")
		local d = { id = 5, profit = 300, foundAt = env.now, mode = "vendor" }
		S.Found(d)
		env.now = env.now + 4
		S.Ended(d, "bought")
		S.Ended(d, "gone")
		local e = db.findLog[1]
		assert.same({ 5, "goods", "bought", 4 }, { e.id, e.src, e.out, e.s })
		assert.truthy(table.concat(S.Lines(), "\n"):find("source goods: 0 rounds, [%d.]+ new finds/s, [%d.]+ s to read, finds 1 %(bought 1, gone 0%), profit 300 c"))
	end)
end)
