local wow = require("tests.helpers.wow")

-- 2.0.2 (Ben, Dec 27): what sells and what does not, and a hard price cut after a day in the auction house.
describe("learning what sells", function()
	local ns, env, G, N, H

	local function Item(id, name, classID, sub, loc)
		env.items[id] = { name = name, sell = 100, classID = classID, subclassID = sub, equipLoc = loc, minLevel = 30, ilvl = 35, quality = 2 }
	end
	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua",
			"SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua", "GroupsMat.lua", "GroupScan.lua", "GroupLearn.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		ns.test.Init()
		G, N = ns.Groups, ns.Groups.Learn
		Item(501, "Ranger Cloak", 4, 1, "INVTYPE_CLOAK")
		Item(502, "Bandit Cloak", 4, 1, "INVTYPE_CLOAK")
		Item(701, "Silk Cloth", 7, 5, "")
		ns.db.sellHist = {}
	end)

	-- log: { kind, price, end hour, start hour }
	local T0
	local function Hist(id, name, log)
		T0 = env.time() - 100 * 3600
		local h = { id = id, name = name, posted = 0, sold = 0, expired = 0, cancelled = 0, log = {} }
		for i, x in ipairs(log) do
			h[x[1]] = h[x[1]] + 1
			h.log[i] = { x[1], x[2], T0 + x[3] * 3600, T0 + x[4] * 3600 }
			if x[1] == "sold" then h.lastSold = T0 + x[3] * 3600 end
		end
		ns.db.sellHist[ns.HistoryKey(id, name)] = h
		for _, x in pairs(ns.db.sellHist) do x.air, x.airSold, x.airTo, x.airNew, x.airLow, x.airSteps, x.airLimit = nil, nil, nil, nil, nil, nil, nil end
		ns.db.airTime = nil
		ns.CountAirTime()
		N.Forget()
		return h
	end

	it("counts the hours listed, copies posted together once", function()
		H = Hist(501, "Ranger Cloak of the Bear", { { "expired", 1000, 2, 0 }, { "expired", 1000, 2, 0 }, { "expired", 900, 5, 3 }, { "sold", 800, 7, 6 } })
		assert.equal(5 * 3600, H.air)
		assert.equal(1, H.airSold)
		assert.is_nil(H.airNew) -- a sale starts it anew
	end)

	it("a day in all without a sale brings the price down 30 %, each further day again", function()
		local log = {}
		for i = 1, 11 do log[i] = { "expired", i == 5 and 900 or 1000, i * 3, i * 3 - 2 } end
		Hist(501, "Ranger Cloak of the Bear", log) -- 22 h
		local key = "501:Ranger Cloak of the Bear"
		assert.is_nil(ns.SellHistory(key).stale)
		log[12] = { "expired", 1000, 36, 34 }
		Hist(501, "Ranger Cloak of the Bear", log)
		H = ns.SellHistory(key)
		assert.equal(24, H.stale)
		assert.equal(630, H.limit)
		local price, h = ns.ResalePrice(5000, key, 100)
		assert.equal(630, price)
		assert.equal(900, h.failed)
		assert.equal(700, (ns.ResalePrice(5000, key, 700))) -- never below the break-even
		-- two hours more at the lower price: not lowered again
		log[13] = { "expired", 630, 39, 37 }
		Hist(501, "Ranger Cloak of the Bear", log)
		assert.equal(630, ns.SellHistory(key).airLimit)
		log[14] = { "expired", 630, 63, 40 }
		Hist(501, "Ranger Cloak of the Bear", log)
		assert.equal(441, ns.SellHistory(key).limit)
		log[15] = { "sold", 441, 66, 65 }
		Hist(501, "Ranger Cloak of the Bear", log)
		assert.is_nil(ns.SellHistory(key).limit)
	end)

	it("the hours are counted once from the history, then with each auction", function()
		H = Hist(501, "Ranger Cloak of the Bear", { { "expired", 1000, 2, 0 } })
		ns.CountAirTime()
		assert.equal(2 * 3600, H.air)
	end)

	it("an estimate rests on the item's own auctions; a little on the slot, not on the suffix", function()
		Item(505, "Loose Belt", 4, 1, "INVTYPE_WAIST")
		Hist(505, "Loose Belt of the Beast", { { "sold", 1000, 2, 0 }, { "sold", 1000, 4, 2 }, { "sold", 1000, 6, 4 } })
		local log = {}
		for i = 1, 10 do log[i] = { "expired", 1000, i * 2, i * 2 - 2 } end
		Hist(501, "Ranger Cloak of the Bear", log)
		local cloak, why = N.Of(502, "Bandit Cloak of the Bear") -- never had one
		assert.is_false(why.known)
		assert.equal(cloak, (N.Of(502, "Bandit Cloak of the Beast"))) -- the suffix changes nothing
		local own, mine, average = N.Of(501, "Ranger Cloak of the Bear")
		assert.is_true(mine.known)
		assert.is_true(own > cloak and cloak > average)
		assert.is_true((N.Of(505, "Loose Belt of the Beast")) < average)
		assert.equal(0, N.Dots(5, false))
		assert.equal(3, N.Dots(5, true))
		assert.equal(1, N.Dots(17, true))
	end)

	it("the finds that sell soonest come first; the tooltip says why", function()
		Hist(501, "Ranger Cloak of the Beast", { { "sold", 1000, 1, 0 }, { "sold", 1000, 2, 1 }, { "sold", 1000, 3, 2 } })
		local log = {}
		for i = 1, 10 do log[i] = { "expired", 1000, i * 2, i * 2 - 2 } end
		Hist(501, "Ranger Cloak of the Bear", log)
		local group = G.Save(nil, { name = "A", text = "", type = "cloak", min = 0, max = 0 })
		local function Find(name, unit)
			return { id = 501, name = name, unit = unit, price = 1000, full = 1000, vendor = 100, ratio = 10, group = group, deposit = 0, qty = 1 }
		end
		local slow, fast = Find("Ranger Cloak of the Bear", 100), Find("Ranger Cloak of the Beast", 500)
		G.found[group], G.sel = { slow, fast }, group
		local shown, _, held = G.View(group)
		assert.same({ { fast }, { slow } }, { shown, held }) -- 10 tries unsold: held back
		local text = ""
		env.IsShiftKeyDown = function() return true end
		for _, l in ipairs(G.Tip(slow)) do if type(l) == "table" then text = text .. l[1] .. "=" .. l[2] .. ";" end end
		assert.truthy(text:find("0 sold in 20 h", 1, true))
		assert.truthy(text:find("All your gear=3 sold in 23 h", 1, true))
	end)

	it("a slot that sells slowly for you needs a higher minimum profit", function()
		Item(601, "Shoulders", 4, 1, "INVTYPE_SHOULDER")
		Item(602, "Boots", 4, 1, "INVTYPE_FEET")
		local group = G.Save(nil, { name = "A", text = "", type = "a:1", min = 0, max = 0 })
		ns.db.groupMinProfit, ns.db.groupBelow = 1000, 0
		local slow = { id = 601, name = "Shoulders", unit = 1000, price = 3200, full = 3200, vendor = 100, group = group, deposit = 0 }
		assert.same({ 1000, 1 }, { G.LeastProfit(slow) }) -- nothing known
		ns.db.sellHist = { [601] = { id = 601, name = "Shoulders", air = 200 * 3600, airSold = 6, log = {} },
			[602] = { id = 602, name = "Boots", air = 200 * 3600, airSold = 40, log = {} } }
		N.Forget()
		local least, times = G.LeastProfit(slow)
		assert.is_true(times > 1.5 and times <= 3)
		assert.equal(math.floor(1000 * times + 0.5), least)
		assert.is_false(G.Passes(slow)) -- earns 2040
		slow.id = 602
		assert.is_true(G.Passes(slow))
	end)

	it("holds back a find that would tie up more gold in its suffix than the limit", function()
		ns.OwnCounts = function() end
		local group = G.Save(nil, { name = "A", text = "", type = "cloak", min = 0, max = 0 })
		local function Find(name, unit) return { id = 501, name = name, unit = unit, price = 90000, full = 90000, vendor = 100, group = group, deposit = 0, qty = 1 } end
		local bear, owl = Find("Ranger Cloak of the Bear", 30000), Find("Ranger Cloak of the Owl", 30000)
		ns.Paid.Add(502, "Bandit Cloak of the Bear", 1, 80000)
		assert.is_nil(G.Held(bear)) -- off
		ns.db.groupTied = 10
		assert.same({ "tied", 80000, 100000 }, { G.Stock.Held(bear) })
		assert.is_nil(G.Held(owl))
		-- a piece without a suffix counts alone
		assert.is_nil(G.Held(Find("Ranger Cloak", 100000)))
		local dear, alone = Find("Ranger Cloak", 100001), false
		assert.same({ "tied", 0, 100000 }, { G.Stock.Held(dear) })
		for _, line in ipairs(G.Tip(dear)) do alone = alone or type(line) == "string" and line:find("for one piece", 1, true) ~= nil end
		assert.is_true(alone)
		G.SetTied(11)
		assert.is_nil(G.Held(bear)) -- 11g are allowed
		G.SetTied(10)
		local said = false
		for _, line in ipairs(G.Tip(bear)) do said = said or type(line) == "string" and line:find("tied up in this suffix", 1, true) ~= nil end
		assert.is_true(said)
		-- a day old and no longer there (a merchant took it): not tied up; sold: neither
		ns.db.paid["502:Bandit Cloak of the Bear"][1][3] = env.time() - 90000
		env.now = (env.now or 0) + 5
		assert.is_nil(G.Held(bear))
		G.SetTied("")
		assert.equal(0, ns.db.groupTied)
	end)

	-- Ben, Dec 31: not bought again after two sales below cost, for two weeks
	it("holds back what sold below its cost twice in a row", function()
		Hist(501, "Ranger Cloak of the Bear", { { "sold", 1000, 90, 88 } })
		local h = ns.db.sellHist["501:Ranger Cloak of the Bear"]
		local group = G.Save(nil, { name = "A", text = "", type = "cloak", min = 0, max = 0 })
		local bear = { id = 501, name = "Ranger Cloak of the Bear", unit = 100, price = 1000, full = 1000, vendor = 100, ratio = 10,
			group = group, deposit = 0, qty = 1 }
		local function Held()
			env.now = (env.now or 0) + 5
			return { G.Stock.Held(bear) }
		end
		h.losses = 1
		assert.same({}, Held())
		h.losses = 2
		assert.same({ "loss", 2 }, Held())
		assert.truthy(table.concat({ G.Tip(bear)[3] }):find("your last 2 sales", 1, true) or G.Tip(bear)[2]:find("your last 2 sales", 1, true))
		h.lastSold = env.time() - 15 * 86400
		assert.same({}, Held())
	end)

	-- Ben, Dec 28: "Nobles Brand of Agility", 7 tries unsold, bought twice more
	it("holds back what ran out three times or what you have already, never the watchlist", function()
		local function Log(n) local log = {} for i = 1, n do log[i] = { "expired", 1000, i * 3, i * 3 - 2 } end return log end
		Hist(501, "Ranger Cloak of the Bear", Log(3))
		Hist(501, "Ranger Cloak of the Owl", Log(2))
		local bags, posted = {}, {}
		env.C_Container = { GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end,
			GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end }
		ns.OwnCounts = function(fn) for _, x in ipairs(posted) do fn(x[1], x[2], x[3]) end end
		local group = G.Save(nil, { name = "A", text = "", type = "cloak", min = 0, max = 0 })
		local function Find(name, unit)
			return { id = 501, name = name, unit = unit, price = 1000, full = 1000, vendor = 100, ratio = 10, group = group, deposit = 0, qty = 1 }
		end
		local bear, owl, eagle = Find("Ranger Cloak of the Bear", 100), Find("Ranger Cloak of the Owl", 200), Find("Ranger Cloak of the Eagle", 300)
		G.found[group], G.sel = { bear, owl, eagle }, group
		assert.same({ "tries", 3 }, { G.Stock.Held(bear) })
		assert.is_nil(G.Held(owl))
		local shown, hidden, held = G.View(group)
		assert.same({ 2, 0, 1 }, { #shown, hidden, #held })
		assert.equal(bear, held[1])
		assert.is_false(G.Counts(bear))
		assert.truthy(G.Stock.Text(bear):find("hourglass.-3|r"))
		assert.truthy(table.concat({ G.Tip(bear)[3] }):find("Held back: 3 of yours ran out unsold", 1, true) or G.Tip(bear)[2]:find("Held back", 1, true))
		-- another suffix does not count; one in the bags or in the auction house is enough
		posted[1] = { 501, "Ranger Cloak of the Monkey", 1 }
		env.now = (env.now or 0) + 5
		assert.is_nil(G.Held(eagle))
		bags[1] = { itemID = 501, stackCount = 1, hyperlink = "|Hitem:501|h[Ranger Cloak of the Eagle]|h" }
		env.now = env.now + 5
		assert.same({ "stock", 1 }, { G.Stock.Held(eagle) })
		posted[2] = { 501, "Ranger Cloak of the Eagle", 1 }
		env.now = env.now + 5
		assert.same({ "stock", 2 }, { G.Stock.Held(eagle) })
		-- bought: in the mail until it reaches the bags, never counted twice
		posted, bags = {}, {}
		env.now = env.now + 5
		G.Stock.Bought(501, "Ranger Cloak of the Eagle", 1)
		assert.same({ 0, 1, 0 }, { G.Stock.Of(eagle) })
		bags[1] = { itemID = 501, stackCount = 1, hyperlink = "|Hitem:501|h[Ranger Cloak of the Eagle]|h" }
		env.now = env.now + 5
		assert.same({ 1, 0, 0 }, { G.Stock.Of(eagle) })
		-- the selected find keeps its place, then the next one is taken
		G.pick = eagle
		local went
		G.AfterPick = function(list, at) went = { #list, at } end
		G.Stock.Bought(501, "Ranger Cloak of the Eagle", 1)
		assert.is_nil(G.pick)
		assert.is_not_nil(went)
		-- the watchlist goes by your limit alone
		-- to disenchant: only the basket's limit counts, not what you hold or failed to sell
		local de = { id = 501, name = "Ranger Cloak of the Bear", de = true }
		ns.DeCapLeft = function() return 2, 3, 0 end
		assert.is_nil(G.Held(de))
		ns.DeCapLeft = function() return 0, 5, 0 end
		assert.same({ "basket", 5 }, { G.Held(de), (select(2, G.Stock.Held(de))) })
		assert.is_nil(G.Held({ id = 501, name = "Ranger Cloak of the Bear", mat = true, units = 1, group = { virtual = "watch" } }))
	end)

	it("sorts by the profit an hour in the auction house", function()
		Hist(501, "Ranger Cloak of the Beast", { { "sold", 1000, 1, 0 }, { "sold", 1000, 2, 1 }, { "sold", 1000, 3, 2 } })
		Hist(501, "Ranger Cloak of the Bear", { { "expired", 1000, 20, 0 }, { "expired", 1000, 45, 21 } })
		local group = G.Save(nil, { name = "A", text = "", type = "cloak", min = 0, max = 0 })
		local function Find(name, unit)
			return { id = 501, name = name, unit = unit, price = 1000, full = 1000, vendor = 100, ratio = 10, group = group, deposit = 0, qty = 1 }
		end
		local slow, fast = Find("Ranger Cloak of the Bear", 100), Find("Ranger Cloak of the Beast", 500)
		G.found[group], G.sel = { slow, fast }, group
		assert.same({ "rate", true }, { G.SortState() })
		assert.equal(fast, G.View(group)[1]) -- 450 in 4 h before 850 in over 20 h
		assert.is_true(N.Rate(fast, 450) > N.Rate(slow, 850))
		G.SortBy("profit")
		assert.equal(slow, G.View(group)[1])
	end)

	it("keeps a journal of ended auctions and what the items are", function()
		ns.Journal("posted", { id = 501 }, 100, 5)
		ns.Journal("sold", { id = 501, at = 100, low = 900, rule = "low", dur = 1, name = "Ranger Cloak of the Bear" }, 890, 4000)
		assert.same({ "sold;501;890;4000;100;900;low;1;100;Ranger Cloak of the Bear" }, ns.db.sellLog)
		for i = 1, 5300 do ns.Journal("expired", { id = 501, name = "x" }, i, i) end
		assert.is_true(#ns.db.sellLog <= 5200)
		assert.truthy(ns.db.sellLog[#ns.db.sellLog]:find("^expired;501;5300;"))
		ns.db.sellHist = { ["501:x"] = { id = 501 } }
		ns.db.sales = { [701] = {}, [999] = {} }
		env.C_Timer = { After = function() end }
		ns.FillFacts()
		assert.equal("4;1;INVTYPE_CLOAK;30;2;100;35;Ranger Cloak", ns.db.itemFacts[501])
		assert.truthy(ns.db.itemFacts[701])
		assert.is_nil(ns.db.itemFacts[999])
	end)

	it("materials: the field counts for every group, the finds follow it at once", function()
		local days, today = {}, math.floor(os.time() / 86400)
		for d = 0, 3 do days[today - d] = 100 end
		ns.db.lowDays = { [ns.PlainKey(701)] = days }
		local g = G.Save(nil, { kind = "mat", name = "Cloth", ids = { 701 }, pct = 10 })
		assert.equal(10, G.Mat.Below()) -- nothing changes until you set it
		local c = G.Mat.Candidate(g, 701, { { 70, 5 }, { 85, 10 } })
		G.found[g], G.sel = { c }, g
		assert.equal(15, c.units)
		G.Mat.SetBelow("20")
		assert.equal(5, c.units)
		G.Mat.SetBelow("40")
		assert.equal(0, #(G.View(g)))
		G.Mat.SetBelow("5") -- the group's own 10 is higher
		assert.equal(10, G.Mat.Pct(g))
		assert.equal(15, c.units)
		G.SetMinProfit("50") -- the whole find earns less
		assert.equal(0, #(G.View(g)))
	end)

	it("the price follows: slower kinds lower, quicker ones a little higher, softened and capped", function()
		Item(503, "Tiger Gloves", 4, 1, "INVTYPE_HAND")
		assert.equal(1, N.Factor(501, "Ranger Cloak of the Bear")) -- nothing known yet
		local bear, tiger = {}, {}
		for i = 1, 12 do bear[i] = { "expired", 1000, i * 3, i * 3 - 2 } end
		for i = 1, 12 do tiger[i] = { "sold", 1000, i * 3, i * 3 - 1 } end
		Hist(501, "Ranger Cloak of the Bear", bear)
		Hist(503, "Tiger Gloves of the Tiger", tiger)
		local slow, quick = N.Factor(501, "Ranger Cloak of the Bear"), N.Factor(503, "Tiger Gloves of the Tiger")
		assert.is_true(slow < 0.95 and slow >= N.LEAST)
		assert.is_true(quick > 1 and quick <= N.MOST)
		-- one quick sale more of another item adds nothing to what its kind says
		Item(504, "Lucky Belt", 4, 1, "INVTYPE_WAIST")
		Hist(504, "Lucky Belt", { { "sold", 1000, 1, 0 } })
		assert.is_true(N.Of(504, "Lucky Belt") < select(2, N.Of(504, "Lucky Belt")).before)
		local _, why, average = N.Of(504, "Lucky Belt")
		assert.equal(math.floor(math.min((average / why.before) ^ N.POWER, N.MOST) * 100 + 0.5) / 100, N.Factor(504, "Lucky Belt"))
		-- the slot alone tells something of a suffix never sold
		local other = N.Factor(502, "Bandit Cloak of the Owl")
		assert.is_true(other < 1)
		assert.equal(1, N.Factor(701, "Silk Cloth"))
		assert.is_nil(N.FactorText(1))
		assert.equal("Yours of it sell slower: −10 %", N.FactorText(0.9, 501, "Ranger Cloak of the Bear"))
		assert.equal("Your gear of this slot sells slower: −10 %", N.FactorText(0.9, 502, "Bandit Cloak of the Owl"))
		-- a find's group value
		local list = { { key = { itemID = 501, itemLevel = 35, itemSuffix = 7 }, name = "Ranger Cloak of the Bear", low = 100, qty = 1 } }
		local group = { name = "x", samples = {} }
		list.of = group
		local c = G.Candidates(group, list, 10, 9, {})[1]
		assert.equal(math.floor(1000 * slow), c.full)
		assert.equal(10, c.plain)
		assert.equal(slow, c.learnt)
	end)

	-- Ben, Jan 1: "my sales have to improve the purchases"
	describe("what sales bring of the counted price", function()
		local NAME = { [501] = "Ranger Cloak of the Bear", [502] = "Bandit Cloak of the Bear" }
		local at
		before_each(function()
			at = env.time() - 90000
			ns.db.groupBook = { fees = true, last = 1, names = { [1] = "A / Cloaks" }, log = {} }
		end)
		local function Deal(id, share, kind, last)
			at = at + 10
			local log = ns.db.groupBook.log
			log[#log + 1] = ("buy;%d;1;%d;1;500;1000;%s;%s"):format(at, id, last or "8.0", NAME[id])
			log[#log + 1] = ("fee;%d;1;%d;1;5;0;;%s"):format(at, id, NAME[id])
			log[#log + 1] = ("%s;%d;1;%d;1;500;%d;;%s"):format(kind or "sold", at + 5, id, math.floor(1000 * 0.95 * share + 0.5), NAME[id])
		end

		it("nothing with few sales, then the share they brought; at most 20 % less, never more", function()
			for _ = 1, 30 do Deal(501, 0.9) end
			assert.equal(1, (N.Brings(501, NAME[501])))
			for _ = 1, 60 do Deal(501, 0.9) end
			local share, n = N.Brings(502, NAME[502])
			assert.is_true(share >= 0.9 and share <= 0.91)
			assert.equal(90, n)
			for _ = 1, 400 do Deal(501, 0.4, "out") end
			assert.equal(0.8, (N.Brings(501, NAME[501])))
			ns.db.groupBook.log = {}
			for _ = 1, 90 do Deal(501, 1.3) end
			assert.equal(1, (N.Brings(501, NAME[501])))
		end)

		it("an item counts for itself once that foretold its sales better", function()
			for _ = 1, 60 do Deal(501, 1) Deal(502, 0.8) end
			assert.is_true(N.Level() ~= "all")
			assert.is_true(N.Brings(501, NAME[501], { folder = "A", name = "Cloaks" }) > N.Brings(502, NAME[502], { folder = "A", name = "Cloaks" }) + 0.1)
		end)

		it("does not learn from its own correction, and the book keeps it", function()
			-- counted 1000 after 10 % off: the price before was 1111
			for _ = 1, 90 do Deal(501, 1, nil, "8.0*0.90") end
			local share = N.Brings(501, NAME[501])
			assert.is_true(share >= 0.9 and share <= 0.91)
			assert.equal(1111, (ns.GroupBook.Target(501, NAME[501])))
			ns.GroupBook.Bought({ group = { name = "Cloaks" }, price = 900, brings = 0.9 }, 501, NAME[501], 1, 500)
			local log = ns.db.groupBook.log
			assert.truthy(log[#log]:find(";500;900;[%d.]+%*0.90;Ranger"))
		end)

		it("the profit falls with it, the margin goes by the counted price", function()
			ns.db.groupBelow, ns.db.groupMinProfit = 30, 0
			local group = { name = "Cloaks" }
			local c = { id = 501, name = NAME[501], group = group, unit = 690, price = 890, brings = 0.89, deposit = 0 }
			assert.equal(155, G.Profit(c, 690))
			assert.is_true(G.Passes(c)) -- 31 % below 1000, 22 % below 890
			c.brings = nil
			assert.is_false(G.Passes(c))
		end)
	end)

	-- Ben, Jan 1: the profit counted one deposit, his pieces lost 2.4 until they were gone
	it("counts the deposits of all tries, by time and not by the order of the lines", function()
		local log = {}
		ns.db.groupBook = { fees = true, last = 1, names = {}, log = log }
		rawset(ns, "UnitDeposit", function() return 100 end)
		assert.equal(N.TRIES, N.Tries())
		assert.equal(1, select(2, G.Deposits(701))) -- no gear
		for i = 1, 30 do
			log[#log + 1] = ("buy;%d;1;501;1;1000;3000;2.0;Ranger Cloak of Agility"):format(i * 1000)
			log[#log + 1] = ("sold;%d;1;501;1;1000;3000;;Ranger Cloak of Agility"):format(i * 1000 + 900)
		end
		for i = 1, 30 do -- the past's deposits come last
			for k = 1, 4 do log[#log + 1] = ("fee;%d;1;501;1;100;0;;Ranger Cloak of Agility"):format(i * 1000 + k * 100) end
		end
		env.now = (env.now or 0) + 1000
		assert.equal(4, N.Tries())
		assert.equal(400, (G.Deposits(501)))
	end)

	it("dear gear needs more room, not what is valued by its own price", function()
		ns.db.groupBelow, ns.db.groupMinProfit = 20, 0
		local c = { id = 501, name = "Ranger Cloak of Agility", price = 30000, unit = 20000, units = 1, group = {} }
		assert.is_false(G.Passes(c))
		assert.is_true(G.Passes(c, 18500))
		c.leads = true
		assert.is_true(G.Passes(c))
		c.leads, c.price, c.unit = nil, 25000, 19000
		assert.is_true(G.Passes(c)) -- below 2g your own percentage counts
	end)
end)
