local wow = require("tests.helpers.wow")

-- Dec 25 (Ben's SpikeSpotter log, 18:17-18:18): VendorFloor 16-31 ms one second after crafts
-- (TRADE_SKILL_LIST_UPDATE: every learned recipe's schematic read again), 1.5-3.5 ms in every frame of
-- an item data burst (tooltips redrawn: the disenchant value priced each time) and bag events while
-- crafting. Event counts against work done.
describe("Dec 25 frame spikes", function()
	local ns, env
	local function clock() return os.clock() * 1000 end

	local function Load(files, setup)
		ns, env = wow.Load("VendorFloor", files, function(e)
			e.VendorFloorDB = { tooltip = true }
			e.VendorFloorCharDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			e.debugprofilestop = clock
			if setup then setup(e) end
		end)
		ns.test.Init()
	end

	-- timers run when the test says so (the game's next frames)
	local pending
	local function FakeTimers()
		pending = {}
		rawset(env, "C_Timer", { After = function(_, fn) pending[#pending + 1] = fn end, NewTicker = function() end })
	end
	local function RunTimers()
		local run = pending
		pending = {}
		for _, fn in ipairs(run) do fn() end
	end

	describe("recipe list while crafting", function()
		local RECIPES, schematics, ids, prof

		local function Setup(e)
			RECIPES, schematics, prof = 300, 0, "Tailoring"
			ids = {}
			for i = 1, RECIPES do ids[i] = i end
			e.C_TradeSkillUI = {
				GetAllRecipeIDs = function() local t = {} for i, v in ipairs(ids) do t[i] = v end return t end,
				GetRecipeInfo = function(id) return { name = "Recipe " .. id, learned = true } end,
				GetRecipeSchematic = function(id)
					schematics = schematics + 1
					return { outputItemID = 5000 + id, quantityMin = 1, quantityMax = 1,
						reagentSlotSchematics = { { reagents = { { itemID = 2589 } }, quantityRequired = 2 } } }
				end,
				GetBaseProfessionInfo = function() return { professionName = prof } end,
				IsTradeSkillLinked = function() return false end,
				IsTradeSkillGuild = function() return false end,
			}
		end

		it("50 crafts read the list once, not 50 times", function()
			Load({ "Locales.lua", "VendorFloor.lua", "Craft.lua" }, Setup)
			FakeTimers()
			local OnEvent = ns.craftTest.OnEvent
			OnEvent(nil, "TRADE_SKILL_SHOW")
			env.now = 1
			RunTimers()
			assert.equal(RECIPES, schematics) -- the opening reads it
			local t0 = clock()
			for n = 1, 50 do
				-- each craft: a few list updates, then a second later the timer
				for _ = 1, 4 do OnEvent(nil, "TRADE_SKILL_LIST_UPDATE") end
				env.now = 1 + n * 1.5
				RunTimers()
			end
			local ms = clock() - t0
			print(("\n[perf] 50 crafts (200 TRADE_SKILL_LIST_UPDATE, %d recipes): %d schematic reads, %.1f ms"):format(
				RECIPES, schematics - RECIPES, ms))
			assert.equal(RECIPES, schematics)
		end)

		it("reads again for a new recipe count, another profession, a learned recipe or after 10 minutes", function()
			Load({ "Locales.lua", "VendorFloor.lua", "Craft.lua" }, Setup)
			FakeTimers()
			local OnEvent = ns.craftTest.OnEvent
			local function Update(event)
				OnEvent(nil, event or "TRADE_SKILL_LIST_UPDATE")
				env.now = env.now + 1.5
				RunTimers()
			end
			Update("TRADE_SKILL_SHOW")
			local reads = schematics
			ids[#ids + 1] = RECIPES + 1 -- the list arrives in parts
			Update()
			assert.is_true(schematics > reads)
			reads = schematics
			prof = "Alchemy"
			Update()
			assert.is_true(schematics > reads)
			reads = schematics
			Update("NEW_RECIPE_LEARNED")
			assert.is_true(schematics > reads)
			reads = schematics
			Update()
			assert.equal(reads, schematics)
			env.now = env.now + 601
			Update()
			assert.is_true(schematics > reads)
		end)

		it("a window still loading (no profession name) is read again on the next update", function()
			Load({ "Locales.lua", "VendorFloor.lua", "Craft.lua" }, Setup)
			FakeTimers()
			local OnEvent = ns.craftTest.OnEvent
			prof = ""
			OnEvent(nil, "TRADE_SKILL_SHOW")
			env.now = 2
			RunTimers()
			assert.equal(0, schematics)
			prof = "Tailoring"
			OnEvent(nil, "TRADE_SKILL_LIST_UPDATE")
			env.now = 4
			RunTimers()
			assert.equal(RECIPES, schematics)
		end)
	end)

	describe("item tooltips", function()
		it("a tooltip redrawn 1000 times prices the disenchant value once per 5 seconds", function()
			Load({ "Locales.lua", "VendorFloor.lua", "Tooltip.lua" })
			local priced = 0
			ns.DisenchantValue = function()
				priced = priced + 1
				for _ = 1, 2000 do math.sqrt(priced) end -- some work, as the real one does
				return 1234
			end
			local tip = { AddLine = function() end, AddDoubleLine = function() end }
			local link = "|cff1eff00|Hitem:6359::::::::|h[Green Bracers]|h|r"
			local t0 = clock()
			for n = 1, 1000 do
				env.now = n * 0.01 -- 10 s in all
				ns.TooltipAddLines(tip, link)
			end
			local ms = clock() - t0
			print(("\n[perf] 1000 tooltip redraws of one item: %d disenchant valuations, %.1f ms"):format(priced, ms))
			assert.is_true(priced <= 3)
		end)

		it("another item is priced at once", function()
			Load({ "Locales.lua", "VendorFloor.lua", "Tooltip.lua" })
			local seen = {}
			ns.DisenchantValue = function(link) seen[#seen + 1] = link return 100 end
			local tip = { AddLine = function() end, AddDoubleLine = function() end }
			ns.TooltipAddLines(tip, "|Hitem:1::::::::|h[A]|h")
			ns.TooltipAddLines(tip, "|Hitem:2::::::::|h[B]|h")
			ns.TooltipAddLines(tip, "|Hitem:1::::::::|h[A]|h")
			assert.equal(2, #seen)
		end)
	end)

	describe("disenchant basket and bag events", function()
		it("a burst of BAG_UPDATE_DELAYED reads the bags once", function()
			local reads = 0
			Load({ "Locales.lua", "VendorFloor.lua", "Disenchant.lua", "Basket.lua" }, function(e)
				e.C_Container = {
					GetContainerNumSlots = function() reads = reads + 1 return 20 end,
					GetContainerItemInfo = function() return nil end,
				}
				e.InCombatLockdown = function() return false end
			end)
			FakeTimers()
			ns.db.deBasket = { [6359] = 1 }
			for _ = 1, 40 do ns.basketTest.OnEvent(nil, "BAG_UPDATE_DELAYED") end
			assert.equal(0, reads)
			RunTimers()
			local perBurst = reads
			assert.is_true(perBurst > 0)
			for _ = 1, 40 do ns.basketTest.OnEvent(nil, "BAG_UPDATE_DELAYED") end
			RunTimers()
			print(("\n[perf] 2 bursts of 40 BAG_UPDATE_DELAYED: %d bag reads (one per burst)"):format(reads / perBurst))
			assert.equal(perBurst * 2, reads)
		end)

		it("without a basket the bags are not read at all", function()
			local reads = 0
			Load({ "Locales.lua", "VendorFloor.lua", "Disenchant.lua", "Basket.lua" }, function(e)
				e.C_Container = {
					GetContainerNumSlots = function() reads = reads + 1 return 20 end,
					GetContainerItemInfo = function() return nil end,
				}
				e.InCombatLockdown = function() return false end
			end)
			FakeTimers()
			ns.db.deBasket = {}
			for _ = 1, 40 do ns.basketTest.OnEvent(nil, "BAG_UPDATE_DELAYED") end
			RunTimers()
			assert.equal(0, reads)
		end)
	end)
end)
