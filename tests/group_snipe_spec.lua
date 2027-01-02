local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- Finds of Buy > Groups on the Snipe page (Ben, Jan 2, sketch vf_snipe_gruppenfunde).
describe("group finds on Snipe", function()
	local ns, env, G, X, SG, auctions, sent, bids
	local TEXT = { [11] = " of the Owl", [12] = " of the Bear", [13] = " of the Tiger", [14] = " of the Monkey", [15] = " of the Eagle", [16] = " of the Boar" }

	local function Item(id, name, sell, classID, sub, loc, quality)
		env.items[id] = { name = name, sell = sell, classID = classID, subclassID = sub, equipLoc = loc, minLevel = 10, ilvl = 15, quality = quality or 2 }
	end
	local function Link(id, name) return ("|cff1eff00|Hitem:%d::::::::13:1488::1:1:%d|h[%s]|h|r"):format(id, 0, name) end

	before_each(function()
		auctions, sent, bids = {}, {}, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua",
			"SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua", "GroupsMat.lua", "GroupScan.lua", "GroupLearn.lua", "GroupSnipe.lua", "Lists.lua" }, function(e)
			e.VendorFloorDB = { tab = "vendor", minProfit = 0, snipeGroups = true }
			e.strtrim = function(text) return (text:gsub("^%s+", ""):gsub("%s+$", "")) end
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			FrameMock(e)
			e.GetMoney = function() return 10000000 end
		end)
		ns.test.Init()
		G, X, SG = ns.Groups, ns.Groups.Scan, ns.SnipeGroups
		local AH = env.C_AuctionHouse
		AH.MakeItemKey = function(id, level, suffix) return { itemID = id, itemLevel = level or 0, itemSuffix = suffix or 0, battlePetSpeciesID = 0 } end
		AH.GetItemKeyInfo = function() return { isCommodity = false } end
		AH.GetNumItemSearchResults = function() return #auctions end
		AH.GetItemSearchResultInfo = function(_, i) return auctions[i] end
		AH.PlaceBid = function(id, price) bids[#bids + 1] = { id, price } end
		ns.db.suffixText = { locale = "enUS", text = TEXT }
		for i = 1, 8 do Item(500 + i, "Cloak" .. i, 1000, 4, 1, "INVTYPE_CLOAK") end
		Item(601, "Gladius", 2000, 2, 7, "INVTYPE_WEAPON")
		ns.ahOpen = true
		ns.db.groupMinProfit, ns.db.groupBelow = 500, 20
		G.Save(nil, { name = "Cloaks", text = "", type = "cloak", min = 0, max = 0, useful = false })
		G.Save(nil, { name = "Swords", text = "", type = "1h", min = 0, max = 0, useful = false })
	end)

	local function FullScan()
		X.Begin()
		for i = 1, 8 do X.Record(500 + i, { itemLevel = 15 }, Link(500 + i, "Cloak" .. i .. " of the Bear"), "Cloak" .. i, 5000 + i * 10, 1) end
		for i, s in ipairs({ "Owl", "Bear", "Tiger", "Monkey", "Eagle", "Boar" }) do
			X.Record(601, { itemLevel = 15 }, Link(601, "Gladius of the " .. s), "Gladius", 9000 + i, 1)
		end
		X.Done()
	end
	local function Row(id, suffix, price) return { itemKey = { itemID = id, itemLevel = 15, itemSuffix = suffix, battlePetSpeciesID = 0 }, minPrice = price, totalQuantity = 1 } end
	local function Queue() local n = {} for _, d in ipairs(ns.queue) do n[#n + 1] = d.mode .. " " .. d.id end return table.concat(n, ", ") end
	local function Auction(id, price, name) return { auctionID = id, buyoutAmount = price, quantity = 1, itemLink = Link(501, name or "Cloak1 of the Bear") } end
	local function Check(d)
		ns.buy.state, ns.buy.deal, ns.buy.purpose, ns.buy.t = "verifying", d, "check", 0
		ns.ReadItem()
	end

	it("a full scan prices the groups without their page; cheap ones of a list are queued, others not", function()
		FullScan()
		local w = SG.Prices().by[501][12]
		assert.is_true(w.limit > 1500 and w.limit <= 5020 * 0.8, tostring(w.limit))
		assert.is_true(G.Passes(w, w.limit))
		assert.is_false(G.Passes(w, w.limit + 1))
		ns.Process({ Row(501, 12, w.limit + 1), Row(501, 11, 100 + 1000), Row(502, 12, 2000) })
		assert.equal("group 502", Queue())
	end)

	it("weapons are told by the suffix number of the list, which the scan's own key lacks", function()
		FullScan()
		local of = SG.Prices().by[601]
		assert.is_nil(of[0])
		assert.equal("Gladius of the Bear", of[12].name)
		ns.Process({ Row(601, 0, 3000), Row(601, 12, 3000) })
		assert.equal("group 601", Queue())
		assert.equal(12, ns.queue[1].key.itemSuffix)
		SG.Told()
		assert.matches("2 weapon rows of the list looked up, 1 with suffix", ns.db.fullLog[#ns.db.fullLog])
	end)

	it("a suffix with two numbers is known by both, one without a number is left out", function()
		ns.db.suffixText.text = { [12] = " of the Bear", [22] = "of the Bear" }
		FullScan()
		local of = SG.Prices().by[601]
		assert.equal(of[12], of[22])
		for num, w in pairs(of) do assert.equal("Gladius of the Bear", w.name, num) end
	end)

	it("below the merchant's price it is a vendor find, and those go first", function()
		FullScan()
		ns.Process({ Row(503, 12, 2000) })
		ns.Process({ Row(501, 12, 500) })
		assert.equal("group 503, vendor 501", Queue())
		table.sort(ns.queue, ns.CmpQueue)
		assert.equal("vendor 501, group 503", Queue())
	end)

	it("at most SG.ROUND a round", function()
		FullScan()
		local page = {}
		for i = 1, 8 do page[i] = Row(500 + i, 12, 2000) end
		ns.Process(page)
		assert.equal(SG.ROUND, #ns.queue)
		for _, d in ipairs(ns.queue) do ns.queued[d.k] = nil end
		for i = #ns.queue, 1, -1 do ns.queue[i] = nil end
		ns.scan.round = ns.scan.round + 1
		ns.Process({ page[7] })
		assert.equal("group 507", Queue())
	end)

	it("is found, bought by the click and booked for its group, not for Snipe", function()
		FullScan()
		ns.Process({ Row(501, 12, 2000) })
		local d = ns.queue[1]
		auctions = { Auction(71, 2000), Auction(72, 5010) }
		Check(d)
		assert.is_truthy(ns.deals[d.k])
		assert.equal(1, d.count)
		assert.equal(G.Profit(d.c, 2000), d.profit)
		assert.same({ d }, ns.View("vendor"))
		assert.same({}, bids)
		ns.Select(d, true)
		assert.same({ { 71, 2000 } }, bids)
		ns.RecordPending(71)
		assert.matches("^buy;%d+;%d+;501;1;2000;%d+;.*;Cloak1 of the Bear$", ns.db.groupBook.log[1])
		assert.is_truthy(ns.Paid.Find(501, "Cloak1 of the Bear"))
		assert.is_nil(next(ns.db.bought or {}))
		assert.is_nil(next(ns.db.hot or {}))
		assert.equal(1, ns.db.snipeGroupDays[math.floor(env.time() / 86400)].bought)
		-- you have one on its way now: no more of it
		assert.equal("stock", G.Held(d.c))
		ns.queued[d.k], ns.deals[d.k] = nil, nil
		for i = #ns.queue, 1, -1 do ns.queue[i] = nil end
		ns.Process({ Row(501, 12, 1900) })
		assert.equal("", Queue())
	end)

	it("the next identical auction caps it, your own and another suffix never count", function()
		FullScan()
		ns.Process({ Row(501, 12, 2000) })
		local d = ns.queue[1]
		auctions = { Auction(71, 2000), Auction(72, 2100) }
		Check(d)
		assert.is_nil(ns.deals[d.k])
		local own = Auction(73, 1500)
		own.containsOwnerItem = true
		auctions = { own }
		assert.is_nil(SG.Offer(d, auctions))
		d.key = { itemID = 501, itemLevel = 15, itemSuffix = 0 }
		auctions = { Auction(74, 2000, "Cloak1 of the Owl") }
		assert.is_nil(SG.Offer(d, auctions))
	end)

	it("off, or with prices too old, the round finds vendor finds only", function()
		FullScan()
		local real = env.time
		local at = real()
		env.time = function() return at + SG.AGE + 60 end
		ns.Process({ Row(501, 12, 2000) })
		assert.equal("", Queue())
		env.time = real
		ns.db.snipeGroups = nil
		ns.Process({ Row(501, 12, 2000) })
		assert.equal("", Queue())
		ns.db.snipeGroups = true
		ns.Process({ Row(501, 12, 2000) })
		assert.equal("group 501", Queue())
	end)

	it("switched on after the scan, the scan is evaluated again", function()
		ns.db.snipeGroups = nil
		FullScan()
		SG.Set(true)
		assert.is_nil(SG.Prices())
		SG.Tick(100)
		assert.is_truthy(SG.Prices())
	end)
end)
