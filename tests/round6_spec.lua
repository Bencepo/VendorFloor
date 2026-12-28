local wow = require("tests.helpers.wow")

-- Ben's sixth round (Dec 24, 17:50): the Waylaid writs and crates from Wowhead (WaylaidStatic.lua),
-- crate tooltips read again once their data arrives, the Full scan button in the header and the
-- tooltip that follows the row under the cursor after a scroll.
describe("round 6 (Dec 24)", function()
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

	local WAYLAID = { "Lists.lua", "Tooltip.lua", "BuyKit.lua", "Shopping.lua", "History.lua", "WaylaidStatic.lua", "WaylaidData.lua", "WaylaidRoute.lua" }

	describe("the Wowhead table", function()
		local S
		before_each(function()
			Load(WAYLAID)
			S = ns.WaylaidStatic
		end)

		it("holds all 150 writs with item, amount, reputation by rank and source", function()
			local n = 0
			local repOf = { J = 175, E = 225, A = 300 }
			for id = 264011, 264160 do
				local d = S.WRITS[id]
				assert.is_table(d, "writ " .. id)
				n = n + 1
				assert.is_string(d.item)
				assert.is_true(d.count >= 1)
				assert.equal(repOf[d.rank], d.rep)
				-- round 8: Elixir of Ogre's Strength is quest 94004 (Wowhead), the rest item ID - 169800
				assert.equal(id == 264011 and 94004 or id - 169800, d.quest)
				assert.is_string(d.zone)
				assert.is_true(d.once)
				assert.is_string(S.sources[d.src])
				assert.is_nil(d.favor)
			end
			assert.equal(150, n)
			assert.equal(4380, S.WRITS[264036].itemID)
			assert.equal("Big Bronze Bomb", S.WRITS[264036].item)
		end)

		it("holds the 30 crates with their bundles, favor and source, and the sealed writs apart", function()
			local n = 0
			for id, d in pairs(S.CRATES) do
				n = n + 1
				assert.truthy(id >= 248682 and id <= 248713)
				assert.truthy(d.name:find("^Waylaid Crate: "))
				assert.is_true(#d.bundles >= 2)
				for _, b in ipairs(d.bundles) do
					assert.truthy(type(b[1]) == "string" or type(b[1]) == "number")
					assert.is_true(b[2] > 0)
				end
				assert.is_true(d.favor >= 5)
				assert.equal(0, d.rep)
				assert.is_string(S.sources[d.src])
			end
			assert.equal(30, n)
			assert.same({ { 14047, 40, "Runecloth" }, { 4304, 20, "Thick Leather" }, { 8170, 20, "Rugged Leather" } }, S.CRATES[248698].bundles)
			assert.equal(40, S.CRATES[248711].favor)
			assert.equal("Expert", S.SEALED[262889])
		end)
	end)

	describe("Waylaid with the table", function()
		local W
		before_each(function()
			Load(WAYLAID, function(e)
				e.items[14047] = { name = "Runecloth", stack = 20 }
				e.items[4380] = { name = "Big Bronze Bomb", stack = 20 }
				e.C_CurrencyInfo = {}
				e.C_QuestLog = { GetNumQuestLogEntries = function() return 0 end }
			end)
			W = ns.Waylaid
			W.DB().names = { Runecloth = 14047 }
			W.SeedStatic() -- again, now that the mock knows the name (the game resolves it on its own)
		end)

		it("knows every writ and crate before any quest is accepted, without 'amount unknown'", function()
			local w = W.DB()
			local writ = w.crates["i:264036"]
			assert.equal("writ", writ.kind)
			assert.equal("wowhead", writ.source)
			assert.is_nil(writ.amountUnknown)
			assert.same({ id = 4380, name = "Big Bronze Bomb", need = 1 }, writ.options[1].mats[1])
			assert.equal("Journeyman", writ.tier)
			local favor, rep, est = W.Gives(writ)
			assert.is_nil(favor)
			assert.equal(175, rep)
			assert.is_nil(est)
			local crate = w.crates["i:248698"]
			assert.equal("crate", crate.kind)
			assert.equal(3, #crate.options)
			assert.equal(14047, crate.options[1].mats[1].id)
			assert.equal(20, (W.Gives(crate)))
			assert.is_nil(w.crates["i:262888"])
		end)

		it("keeps what the game showed and takes only the missing numbers from the table", function()
			local w = W.DB()
			-- a writ read from its tooltip by an older version: amount unknown
			w.crates["i:264036"] = { key = "i:264036", id = 264036, kind = "writ", source = "tooltip", amountUnknown = true,
				name = "Craftsman's Writ: Big Bronze Bomb", options = { { mats = { { id = 4380, name = "Big Bronze Bomb", need = 1 } } } } }
			W.SeedStatic(w)
			local c = w.crates["i:264036"]
			assert.equal("tooltip", c.source)
			assert.is_nil(c.amountUnknown)
			assert.equal("wowhead", c.countSrc)
			assert.equal(175, c.rep)
			-- an own turn-in wins over Wowhead's number
			w.repOf["i:264036"] = { 150, 1 }
			local _, rep = W.Gives(c)
			assert.equal(150, rep)
		end)

		it("plans with writs and crates from the table", function()
			W.listings[4380] = { a = { { 500, 10 } }, at = os.time() }  -- Big Bronze Bomb
			W.listings[264036] = { a = { { 100, 2 } }, at = os.time() } -- the writ itself
			local plan = W.Plan({ kind = "rep", missing = 300, writs = true, crateCost = true })
			assert.equal("Craftsman's Writ: Big Bronze Bomb", plan.steps[1].c.name)
			-- round 8: each writ's quest can be done once
			assert.equal(1, plan.steps[1].times)
			assert.equal(600, plan.total)
			assert.equal(175, plan.achieved)
			W.listings[14047] = { a = { { 10, 1000 } }, at = os.time() }
			W.listings[248698] = { a = { { 50, 5 } }, at = os.time() }
			plan = W.Plan({ kind = "favor", missing = 40, crates = true, crateCost = true })
			assert.equal("Waylaid Crate: Artisan Textiles", plan.steps[1].c.name)
			assert.equal(2, plan.steps[1].times)
			assert.equal(2 * (400 + 50), plan.total)
		end)

		it("reads 'Writ' as a whole word and plans no sealed writ", function()
			assert.is_false(W.IsWritName("Elegant Writing Tool"))
			assert.is_false(W.IsCrateName("Elegant Writing Tool"))
			assert.is_true(W.IsWritName("Craftsman's Writ: Soul Pouch"))
			assert.is_true(W.IsSealed(262890))
			assert.is_false(W.LearnItem(262890, "Sealed Artisan's Writ", true))
		end)

		it("asks for each crate's data a few times and reads it when it arrives", function()
			local asked = {}
			rawset(env, "C_Item", { RequestLoadItemDataByID = function(id) asked[id] = (asked[id] or 0) + 1 end })
			for _ = 1, 6 do W.RequestCrateData() end
			assert.equal(W.LOAD_TRIES, asked[248698])
			assert.is_nil(asked[264036]) -- writs name their item in their name: nothing to load
			-- the Use line arrives: the tooltip wins over the table
			rawset(env, "C_TooltipInfo", { GetItemByID = function()
				return { lines = { { leftText = "Waylaid Crate: Artisan Textiles" }, { leftText = "Use: Fill the crate with any bundle from the following list:\n - 40 Runecloth" } } }
			end })
			env.items[248698] = { name = "Waylaid Crate: Artisan Textiles" }
			rawset(env, "C_Timer", { After = function(_, fn) fn() end })
			W.OnItemData(248698)
			local c = W.DB().crates["i:248698"]
			assert.equal("tooltip", c.source)
			assert.equal(1, #c.options)
			assert.equal(20, c.favor) -- the tooltip names no favor: Wowhead's stays
		end)

		it("gives a full scan's auctions of a watched item to the planner", function()
			ns.WaylaidFullItem(14047, { { 30, 20 }, { 12, 40 }, { 5, 10, true } })
			local l = W.listings[14047]
			assert.same({ { 12, 40 }, { 30, 20 } }, l.a)
			assert.equal("full", W.PriceInfo(14047).src)
			ns.WaylaidFullItem(99999, { { 1, 1 } })
			assert.is_nil(W.listings[99999])
		end)
	end)

	describe("the Full scan button", function()
		local T, requests, ready
		before_each(function()
			requests, ready = 0, true
			Load(nil, function(e)
				e.C_AuctionHouse = {
					MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
					ReplicateItems = function() requests = requests + 1 end,
					GetNumReplicateItems = function() return 0 end,
					IsThrottledMessageSystemReady = function() return ready end,
				}
			end)
			T = ns.test
			T.handlers.AUCTION_HOUSE_SHOW()
		end)

		it("is ready, runs, then waits out the 15 minutes", function()
			db.lastFull = nil
			assert.equal("ready", ns.FullRoundState())
			ready = false
			T.StartFull()
			assert.equal(0, requests) -- a search is still under way: not sent yet
			assert.equal("run", ns.FullRoundState())
			ready = true
			env.now = 1
			T.StartFull()
			assert.equal(1, requests)
			-- dropped: another click sends it again
			T.handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED()
			env.now = 2
			T.StartFull()
			assert.equal(2, requests)
			T.Full().active = false
			local state, left = ns.FullRoundState()
			assert.equal("wait", state)
			assert.is_true(left > 0 and left <= 15 * 60)
			db.lastFull = env.time() - 15 * 60
			assert.equal("ready", ns.FullRoundState())
		end)

		it("shows the share of auctions read while reading", function()
			db.lastFull = nil
			T.StartFull()
			local full = T.Full()
			full.phase, full.count, full.index = "reading", 200, 50
			local state, fr = ns.FullRoundState()
			assert.equal("run", state)
			-- round 7: reading is the first 80 % (loading item data and evaluating follow)
			assert.is_true(math.abs(fr - 0.2) < 1e-9)
		end)
	end)

	describe("tooltips follow the row under the cursor", function()
		before_each(function() Load() end)

		local function Row(over, shown)
			local r = { entered = 0 }
			function r:IsShown() return shown ~= false end
			function r:IsMouseOver() return over end
			function r:GetScript(name)
				if name == "OnEnter" then return function(self) self.entered = self.entered + 1 end end
			end
			return r
		end

		it("enters the row now under the cursor and hides the tooltip off the rows", function()
			local owner, hidden, shown = nil, 0, true
			rawset(env, "GameTooltip", {
				GetOwner = function() return owner end,
				Hide = function() hidden = hidden + 1 end,
				IsShown = function() return shown end,
			})
			local a, b = Row(false), Row(true)
			owner = a
			ns.Rehover({ a, b })
			assert.equal(1, hidden)
			assert.equal(1, b.entered)
			assert.equal(0, a.entered)
			-- scrolled off the list: no row under the cursor
			b = Row(false)
			owner = a
			ns.Rehover({ a, b })
			assert.equal(2, hidden)
			assert.equal(0, b.entered)
			-- someone else's tooltip stays
			owner = {}
			ns.Rehover({ a, Row(false) })
			assert.equal(2, hidden)
		end)
	end)
end)
