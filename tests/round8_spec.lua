local wow = require("tests.helpers.wow")

-- Ben's eighth round (Dec 24, 21:07): the goal planner proposed one writ 94 times (each writ's quest
-- can be done once), turn-in places, the reputation not read from the game, a spike on switching
-- Favor | Reputation, tooltip lines, posting all of an item on the Sell side, the Full scan as a
-- round button (design A) and the summary bar on Sell > Your auctions.
describe("round 8 (Dec 24)", function()
	local ns, env, db

	local function Load(extra, setup)
		local files = { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua" }
		for _, f in ipairs(extra or {}) do files[#files + 1] = f end
		ns, env = wow.Load("VendorFloor", files, function(e)
			e.VendorFloorDB = {}
			e.VendorFloorCharDB = {}
			if setup then setup(e) end
		end)
		ns.test.Init()
		db = ns.db
	end

	local WAYLAID = { "Lists.lua", "Tooltip.lua", "BuyKit.lua", "Shopping.lua", "History.lua", "WaylaidStatic.lua", "WaylaidData.lua", "WaylaidRoute.lua", "Waylaid.lua" }

	-- A writ of our own (not in the Wowhead table): item, price, zone.
	local function Writ(W, key, itemID, zone, extra)
		local w = W.DB()
		local c = { key = key, id = nil, quest = true, name = "Craftsman's Writ: " .. key, kind = "writ", source = "quest", rep = 175,
			options = { { mats = { { id = itemID, name = key, need = 1 } } } }, zone = zone, npc = "NPC " .. key }
		for k, v in pairs(extra or {}) do c[k] = v end
		w.crates[key] = c
		return c
	end

	describe("the goal planner", function()
		local W
		before_each(function()
			Load(WAYLAID, function(e)
				e.UnitFactionGroup = function() return "Horde" end
			end)
			W = ns.Waylaid
		end)

		it("takes each writ once and leaves out writs already done", function()
			W.listings[4380] = { a = { { 500, 50 } }, at = os.time() } -- Big Bronze Bomb: plenty listed
			local plan = W.Plan({ kind = "rep", missing = 5000, writs = true, crateCost = false })
			assert.equal(1, #plan.steps)
			assert.equal("Craftsman's Writ: Big Bronze Bomb", plan.steps[1].c.name)
			assert.equal(1, plan.steps[1].times) -- was 94 times
			assert.equal(1, plan.mats[4380])
			assert.is_true(plan.short > 0)
			-- the quest done (the game knows): out of the plan
			local quest = ns.WaylaidStatic.WRITS[264036].quest
			rawset(env, "C_QuestLog", { IsQuestFlaggedCompleted = function(q) return q == quest end })
			plan = W.Plan({ kind = "rep", missing = 5000, writs = true, crateCost = false })
			assert.is_nil(plan.steps[1])
			-- or your own turn-in recorded by VendorFloor
			rawset(env, "C_QuestLog", { IsQuestFlaggedCompleted = function() return false end })
			assert.is_false(W.WritDone(W.DB().crates["i:264036"]))
			W.DB().writDone["i:264036"] = true
			assert.is_true(W.WritDone(W.DB().crates["i:264036"]))
		end)

		it("picks many different writs, cheapest per reputation first", function()
			Writ(W, "A", 9001, "Wetlands")
			Writ(W, "B", 9002, "Duskwood")
			Writ(W, "C", 9003, "Tanaris")
			W.listings[9001] = { a = { { 300, 20 } }, at = os.time() }
			W.listings[9002] = { a = { { 100, 20 } }, at = os.time() }
			W.listings[9003] = { a = { { 200, 20 } }, at = os.time() }
			local plan = W.Plan({ kind = "rep", missing = 525, writs = true, crateCost = false })
			assert.equal(3, #plan.steps)
			assert.equal("Craftsman's Writ: B", plan.steps[1].c.name)
			assert.equal("Craftsman's Writ: C", plan.steps[2].c.name)
			assert.equal("Craftsman's Writ: A", plan.steps[3].c.name)
			for _, s in ipairs(plan.steps) do assert.equal(1, s.times) end
		end)

		it("prefers fewer turn-in places and groups the buy list by place", function()
			Writ(W, "X", 9001, "Wetlands")
			Writ(W, "Y", 9002, "Duskwood")
			Writ(W, "Z", 9003, "Wetlands")
			W.listings[9001] = { a = { { 900, 5 } }, at = os.time() }
			W.listings[9002] = { a = { { 1000, 5 } }, at = os.time() }
			W.listings[9003] = { a = { { 1400, 5 } }, at = os.time() }
			local o = { kind = "rep", missing = 350, writs = true, crateCost = false }
			local plan = W.Plan(o)
			assert.equal("Craftsman's Writ: Y", plan.steps[2].c.name) -- cheaper, but a second place
			assert.equal(2, plan.places)
			o.places = true
			plan = W.Plan(o)
			assert.equal("Craftsman's Writ: X", plan.steps[1].c.name)
			assert.equal("Craftsman's Writ: Z", plan.steps[2].c.name) -- 4 silver more (within the band), one place
			assert.equal(1, plan.places)
			assert.equal(2300, plan.total) -- the real cost
			for _, e in ipairs(plan.buy) do assert.equal("Wetlands", e.zone) end
			-- two places: the buy list follows the order of the visits
			Writ(W, "Q", 9004, "Duskwood")
			W.listings[9004] = { a = { { 100, 5 } }, at = os.time() }
			o.missing = 525
			plan = W.Plan(o)
			local zones = {}
			for _, e in ipairs(plan.buy) do zones[#zones + 1] = e.zone end
			-- Q first (cheapest), then Y at the same place beats X at a second one
			assert.same({ "Duskwood", "Duskwood", "Wetlands" }, zones)
			-- the rows: one header per place, its items under it
			local rows = W.uiTest.PlanRows(plan, "rep")
			-- (round 9: numbered route stops, each writ with its item indented under it)
			assert.is_true(rows[1].header)
			assert.truthy(rows[1].cells[1]:find("1. Duskwood", 1, true))
			assert.is_nil(rows[2].header)
			assert.equal("Q", rows[2].cells[1])
			assert.is_true(rows[3].guide)
			assert.equal("Y", rows[4].cells[1])
			assert.is_true(rows[6].header)
			assert.truthy(rows[6].cells[1]:find("2. Wetlands", 1, true))
		end)

		it("knows where every writ and crate is handed in", function()
			local n = 0
			for id, d in pairs(ns.WaylaidStatic.WRITS) do
				assert.is_string(d.zone, "writ " .. id)
				n = n + 1
			end
			assert.equal(150, n)
			local c = W.DB().crates["i:264011"]
			local npc, zone = W.TurnIn(c)
			assert.equal("Sos'mol", npc)
			assert.equal("Alterac Mountains", zone)
			local crate = W.DB().crates["i:248698"]
			assert.equal("The Barrens", select(2, W.TurnIn(crate))) -- Horde: the camp at Crossroads
			assert.is_nil(W.TurnInCap(crate))
			assert.equal(1, W.TurnInCap(c))
		end)

		it("reuses its plan while nothing changed (no replan on switching Favor | Reputation)", function()
			W.listings[4380] = { a = { { 500, 50 } }, at = os.time() }
			local favor = { kind = "favor", missing = 30, crates = true, writs = true, crateCost = true }
			local rep = { kind = "rep", missing = 3000, crates = true, writs = true, crateCost = true }
			W.planBuilt = 0
			W.CachedPlan(favor)
			W.CachedPlan(rep)
			W.CachedPlan(favor)
			W.CachedPlan(rep)
			assert.equal(2, W.planBuilt)
			W.SetListing(4380, { { 400, 50 } }) -- a new price: planned again
			W.CachedPlan(rep)
			assert.equal(3, W.planBuilt)
			-- and a plan of all 180 entries prices each one only a few times (lazy greedy)
			local calls = 0
			local cost = W.OptionCost
			W.OptionCost = function(...) calls = calls + 1 return cost(...) end
			for i = 1, 40 do
				Writ(W, "W" .. i, 9100 + i, "Zone " .. (i % 5))
				W.listings[9100 + i] = { a = { { 100 + i, 5 } }, at = os.time() }
			end
			W.Plan({ kind = "rep", missing = 7000, writs = true, crateCost = false, places = true })
			W.OptionCost = cost
			assert.is_true(calls < 400, "OptionCost calls: " .. calls)
		end)

		it("reads the reputation by the faction's ID", function()
			rawset(env, "C_Reputation", {
				GetFactionDataByID = function(id)
					if id == 2587 then return { name = "Durotar Supply and Logistics", currentStanding = 5000, reaction = 5 } end
				end,
				GetNumFactions = function() return 0 end,
			})
			local rep = W.Rep()
			assert.equal(5000, rep.value)
			W.DB().goal = { kind = "rep", rank = 3 }
			local missing, have, target, known = W.GoalNeed()
			assert.equal(16000, missing)
			assert.equal(5000, have)
			assert.equal(21000, target)
			assert.is_true(known)
		end)
	end)

	describe("item tooltips", function()
		before_each(function()
			Load({ "Tooltip.lua" }, function(e)
				e.IsPlayerSpell = function() return false end
				e.IsSpellKnown = function() return false end
			end)
			env.items[2589] = { name = "Linen Cloth", quality = 1, sell = 13, stack = 20 }
			db.tooltip = true
		end)

		local function Lines(link)
			local lines = {}
			local tip = {
				AddLine = function(_, t) lines[#lines + 1] = t end,
				AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. " = " .. b end,
			}
			ns.TooltipAddLines(tip, link)
			return lines
		end

		it("shows Vendor, then only the latest auction price with its age, nothing else of the auction", function()
			local pk = ns.PlainKey(2589)
			db.prices = { [pk] = { 9000, 9000, 9000 } } -- a usual price: no longer shown
			db.lows = { [pk] = { 120, env.time() - 7200 } }
			local lines = Lines("|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r")
			assert.equal("VendorFloor", lines[1])
			assert.truthy(lines[2]:find("^Vendor = "))
			assert.truthy(lines[3]:find("^Auction ", 1))
			assert.truthy(lines[3]:find("2 h ago", 1, true))
			assert.truthy(lines[3]:find(ns.Money(120), 1, true))
			assert.equal(3, #lines)
			for _, l in ipairs(lines) do
				assert.is_nil(l:find("usual", 1, true))
				assert.is_nil(l:find("(low)", 1, true))
				assert.is_nil(l:find("Stack of", 1, true))
			end
		end)

		it("puts Disenchant after Auction and keeps the switches in step", function()
			rawset(env, "IsPlayerSpell", function() return true end)
			ns.DisenchantValue = function() return 500 end
			db.lows = { [ns.PlainKey(2589)] = { 120, env.time() } }
			local lines = Lines("|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r")
			assert.truthy(lines[2]:find("^Vendor"))
			assert.truthy(lines[3]:find("^Auction"))
			assert.truthy(lines[4]:find("^Disenchant"))
			local keys = {}
			for _, l in ipairs(ns.TOOLTIP_LINES) do keys[#keys + 1] = l[1] end
			assert.same({ "vendor", "auction", "de", "best" }, keys)
			db.tipOff = { auction = true, usual = true } -- an old switch stays harmless
			lines = Lines("|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r")
			for _, l in ipairs(lines) do assert.is_nil(l:find("^Auction")) end
		end)
	end)

	describe("Sell > Your auctions: the summary bar", function()
		before_each(function() Load({ "Sell.lua", "Auctions.lua", "AuctionsSum.lua" }, function(e)
			e.Enum = setmetatable({ AuctionStatus = { Active = 0, Sold = 1 } }, { __index = function() return wow.stub end })
		end) end)

		it("sums what is on sale, what is in the mail (after the cut) and the total", function()
			local now = env.time()
			local own = {
				rows = {
					{ name = "Silk Cloth", unit = 1000, qty = 20, timeLeftSeconds = 1800 },
					{ name = "Bronze Sword", unit = 50000, qty = 1, timeLeftSeconds = 40000 },
					{ name = "Dream Dust", unit = 3000, qty = 5, timeLeft = 0 },
				},
				sold = {
					{ name = "Linen Cloth", qty = 10, amount = 20000, seen = now - 600 },
					{ name = "Iron Ore", qty = 2, amount = 10000, left = 300 },
				},
			}
			local s = ns.OwnSums(own)
			assert.equal(20000 + 50000 + 15000, s.sale)
			assert.equal(3, s.saleN)
			assert.equal(2, s.expiring) -- 30 min left, and the shortest band
			assert.equal(19000 + 9500, s.mail)
			assert.equal(2, s.mailN)
			assert.equal(300, s.mailIn)
			assert.equal(s.sale + s.mail, s.total)
			assert.equal(50000, s.saleItems[1].amount) -- the largest first
		end)

		it("keeps sold auctions from the owned list for the mail", function()
			local AH = env.C_AuctionHouse or {}
			rawset(env, "C_AuctionHouse", AH)
			rawset(AH, "GetNumOwnedAuctions", function() return 2 end)
			rawset(AH, "GetOwnedAuctionInfo", function(i)
				if i == 1 then return { auctionID = 1, itemKey = { itemID = 7000 }, status = 0, quantity = 1, buyoutAmount = 5000 } end
				return { auctionID = 2, itemKey = { itemID = 7000 }, status = 1, quantity = 1, buyoutAmount = 8000 }
			end)
			env.items[7000] = { name = "Bronze Sword", quality = 2, sell = 900, stack = 1, classID = 2 }
			ns.ownTest.OnEvent(nil, "OWNED_AUCTIONS_UPDATED")
			assert.equal(1, #ns.own.rows)
			assert.equal(1, #ns.own.sold)
			local s = ns.OwnSums()
			assert.equal(5000, s.sale)
			assert.equal(7600, s.mail)
		end)
	end)

	describe("the Full scan round button", function()
		-- a frame of our own for the button: methods record their last call
		local function Fake()
			local o = { calls = {} }
			return setmetatable(o, { __index = function(t, k)
				return function(_, ...)
					t.calls[k] = { ... }
					if k == "CreateTexture" or k == "CreateFontString" then return Fake() end
					if k == "IsMouseOver" then return false end
				end
			end })
		end

		before_each(function()
			Load({ "Lists.lua" }, function(e)
				e.CreateFrame = function() return Fake() end
			end)
		end)

		it("has no text, a gold ring while running and a dim ring for the time left", function()
			local f = Fake()
			f.art = "art/"
			local b = ns.BuildFullRound(f, nil)
			assert.is_nil(rawget(b, "text"))
			assert.is_nil(rawget(b, "SetCompact"))
			assert.equal(0.5, b:RingShare("run", 0.5))
			assert.equal(0.5, b:RingShare("wait", 450))
			assert.is_nil(b:RingShare("ready"))
			env.now = 5000 -- GetTime() counts from the computer's start: the ring needs a start above 0
			db.lastFull = env.time() - 600 -- 5 minutes left
			b:Paint()
			assert.equal("wait", b.state)
			assert.truthy(b.ring.calls.SetCooldown)
			assert.is_false(b.ring.calls.SetReverse[1])
			db.lastFull = nil
			b:Paint()
			assert.equal("ready", b.state)
			assert.truthy(b.ring.calls.Hide)
		end)
	end)
end)
