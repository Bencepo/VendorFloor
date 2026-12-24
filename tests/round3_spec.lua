local wow = require("tests.helpers.wow")

-- Ben's third round of in-game findings (Dec 24): the DPS of "of Healing" variants, one meaning
-- for the arrows, the Waylaid tab without crates, the crafting info next to Auctionator's and the
-- merchant reagents in the profession window.
describe("round 3 (Dec 24)", function()
	local ns, env, db

	local function Load(extra, setup)
		local files = { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua" }
		for _, f in ipairs(extra or {}) do files[#files + 1] = f end
		ns, env = wow.Load("VendorFloor", files, function(e)
			e.VendorFloorDB = {}
			e.VendorFloorCharDB = {}
			e.Enum = { BagIndex = { ReagentBag = 5 } }
			if setup then setup(e) end
		end)
		ns.test.Init()
		db = ns.db
	end

	describe("DPS of random-suffix variants", function()
		before_each(function() Load() end)

		it("never takes GetItemStats for a variant: it answers with the base item's DPS", function()
			rawset(env, "DPS_TEMPLATE", "(%s damage per second)")
			-- the game: GetItemStats gives the base sword's 9.1 for every link
			rawset(env.C_Item, "GetItemStats", function() return { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 9.1 } end)
			rawset(env, "C_TooltipInfo", {
				GetItemByID = function() return { lines = { { leftText = "Northern Shortsword" }, { leftText = "(9.1 damage per second)" } } } end,
				GetItemKey = function(_, _, suffix)
					local dps = suffix == 1234 and "5.2" or "8.7"
					return { lines = { { leftText = "Northern Shortsword" }, { leftText = "(" .. dps .. " damage per second)" } } }
				end,
			})
			local healing = { itemID = 2075, itemLevel = 20, itemSuffix = 1234, battlePetSpeciesID = 0 }
			local owl = { itemID = 2075, itemLevel = 20, itemSuffix = 99, battlePetSpeciesID = 0 }
			local plain = ns.shop.ReadDps(2075, "item:2075")
			local a = ns.shop.ReadDps(2075, "item:2075", ns.shop.VariantLink(healing), healing)
			local b = ns.shop.ReadDps(2075, "item:2075", ns.shop.VariantLink(owl), owl)
			assert.equal(9.1, plain)
			assert.equal(5.2, a)
			assert.equal(8.7, b)
			assert.are_not.equal(a, b)
		end)

		it("falls back to the variant link's tooltip and waits while the tooltip is not loaded", function()
			rawset(env, "DPS_TEMPLATE", "(%s damage per second)")
			local loaded = false
			rawset(env, "C_TooltipInfo", {
				GetHyperlink = function()
					if not loaded then return { lines = { { leftText = "Retrieving item information" } } } end
					return { lines = { { leftText = "Sword" }, { leftText = "(4.4 damage per second)" } } }
				end,
			})
			local key = { itemID = 3000, itemLevel = 0, itemSuffix = 7, battlePetSpeciesID = 0 }
			assert.is_nil(ns.shop.ReadDps(3000, "item:3000", ns.shop.VariantLink(key), key))
			loaded = true
			assert.equal(4.4, ns.shop.ReadDps(3000, "item:3000", ns.shop.VariantLink(key), key))
		end)
	end)

	describe("arrows: one meaning", function()
		before_each(function() Load() end)

		it("has exactly two arrows: green up and red down", function()
			assert.equal(ns.MARK.up, ns.MARK.cheaper)
			assert.equal(ns.MARK.up, ns.MARK.gain)
			assert.equal(ns.MARK.down, ns.MARK.dearer)
			assert.equal(ns.MARK.down, ns.MARK.loss)
			assert.is_nil(ns.MARK.over)
			-- up: the texture flipped (top 32, bottom 0) in green; down: not flipped, in red
			assert.truthy(ns.MARK.up:find(":32:0:108:197:140|t", 1, true))
			assert.truthy(ns.MARK.down:find(":0:32:230:92:80|t", 1, true))
		end)

		it("cheaper than usual: up; normal up to the tolerance: none; over it: down", function()
			assert.equal(10, ns.USUAL_TOLERANCE)
			assert.equal("cheaper", ns.PriceMark(99, 100))
			assert.is_nil(ns.PriceMark(100, 100))
			assert.is_nil(ns.PriceMark(110, 100))
			assert.equal("dearer", ns.PriceMark(111, 100))
			assert.is_nil(ns.PriceMark(50, nil))
			assert.is_nil(ns.PriceMark(50, 0))
		end)

		it("profit up, loss down, zero nothing", function()
			assert.equal(ns.Money(5) .. " " .. ns.MARK.up, ns.Gain(5))
			assert.equal("-" .. ns.Money(5) .. " " .. ns.MARK.down, ns.Gain(-5))
			assert.equal(ns.Money(0), ns.Gain(0))
		end)

		it("no code uses an arrow kind that is gone", function()
			for _, f in ipairs({ "Search.lua", "Waylaid.lua", "Tooltip.lua", "Auctions.lua", "Sell.lua", "Stats.lua", "UI.lua", "CraftInfo.lua" }) do
				local text = assert(io.open(f)):read("*a")
				assert.is_nil(text:find("MARK.over", 1, true), f)
				assert.is_nil(text:find('"over")', 1, true), f)
			end
		end)
	end)

	describe("Waylaid without crates known", function()
		local W
		before_each(function()
			Load({ "Lists.lua", "Tooltip.lua", "BuyKit.lua", "Shopping.lua", "History.lua", "WaylaidData.lua", "Waylaid.lua" }, function(e)
				e.items[14047] = { name = "Runecloth", stack = 20 }
				e.items[90001] = { name = "Waylaid Supplies: Runecloth", stack = 1 }
				e.C_CurrencyInfo = {}
				e.C_QuestLog = { GetNumQuestLogEntries = function() return 0 end }
			end)
			W = ns.Waylaid
		end)

		it("switches each kind on unless the player switched it off", function()
			db.waylaid = { use = { crates = true } } -- saved by an older version: no writs key
			local w = W.DB()
			assert.is_true(w.use.writs)
			assert.is_true(w.use.cash)
			w.use.writs = false
			assert.is_false(W.DB().use.writs)
		end)

		it("learns a crate seen before by name, from its tooltip", function()
			db.itemNames = { locale = "enUS", names = { [90001] = "Waylaid Supplies: Runecloth", [14047] = "Runecloth" } }
			rawset(env, "C_TooltipInfo", { GetItemByID = function(id)
				if id == 90001 then return { lines = { { leftText = "Waylaid Supplies: Runecloth" }, { leftText = "Requires 40 Runecloth" } } } end
			end })
			W.LearnAll(true)
			local c = W.DB().crates["i:90001"]
			assert.truthy(c)
			assert.equal(40, c.options[1].mats[1].need)
			assert.is_nil(W.DB().crates["i:14047"])
		end)

		it("reads the modern quest objective text 0/20 Copper Bar", function()
			env.items[3577] = { name = "Gold Bar", stack = 20 }
			rawset(env, "C_QuestLog", {
				GetNumQuestLogEntries = function() return 2 end,
				GetInfo = function(i)
					if i == 1 then return { title = "Azeroth Commerce Authority", isHeader = true } end
					return { title = "Gold for the Authority", questID = 777 }
				end,
				GetQuestObjectives = function() return { { type = "item", text = "0/20 Gold Bar", numRequired = 20 } } end,
			})
			W.LearnAll(true)
			local c = W.DB().crates["q:777"]
			assert.truthy(c)
			assert.equal("Gold Bar", c.options[1].mats[1].name)
			assert.equal(20, c.options[1].mats[1].need)
		end)

		it("with the auction house open, Search for this goal looks the crates and writs up", function()
			W.DB().goal = { kind = "favor", amount = 100 }
			ns.ahOpen = true
			local got
			ns.BuySearchList = function(terms) got = terms end
			W.SearchGoal()
			assert.truthy(got)
			assert.equal("Waylaid", got[1].term)
			assert.equal("Craftsman's Writ", got[2].term)
		end)

		it("says what to do when both kinds are switched off", function()
			local w = W.DB()
			w.goal = { kind = "favor", amount = 100 }
			w.use.crates, w.use.writs = false, false
			W.SearchGoal()
			assert.truthy(W.status:find("switched off", 1, true))
		end)

		it("a crate in the Buy side's search results is learned", function()
			rawset(env, "C_TooltipInfo", { GetItemByID = function()
				return { lines = { { leftText = "Waylaid Supplies: Runecloth" }, { leftText = "Requires 40 Runecloth" } } }
			end })
			ns.WaylaidSeen(90001, "Waylaid Supplies: Runecloth")
			assert.truthy(W.DB().crates["i:90001"])
		end)
	end)

	describe("profession window", function()
		local Info
		-- anything a frame method may return: indexable, callable, adds up to 0
		local any
		any = setmetatable({}, {
			__index = function() return any end,
			__call = function() return any end,
			__add = function() return 0 end, __sub = function() return 0 end,
			__mul = function() return 0 end, __div = function() return 0 end,
		})
		-- a minimal frame: points, shown, position, children and regions
		local function Frame(o)
			o = o or {}
			local f = { points = {}, shown = o.shown ~= false, kids = {}, regions = {}, bottom = o.bottom, left = o.left, name = o.name, w = o.w or 260 }
			function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
			function f:ClearAllPoints() self.points = {} end
			function f:IsShown() return self.shown end
			function f:Show() self.shown = true end
			function f:Hide() self.shown = false end
			function f:GetBottom() return self.bottom end
			function f:GetLeft() return self.left end
			function f:GetName() return self.name end
			function f:GetChildren() return (table.unpack or unpack)(self.kids) end
			function f:GetRegions() return (table.unpack or unpack)(self.regions) end
			function f:GetObjectType() return "Frame" end
			function f:GetWidth() return self.w end
			function f:SetWidth(w) self.w = w end
			function f:GetFrameLevel() return 1 end
			setmetatable(f, { __index = function() return function() return any end end })
			return f
		end

		before_each(function()
			Load({ "Craft.lua", "CraftInfo.lua" }, function(e)
				e.items[2589] = { name = "Linen Cloth", stack = 20, sell = 13 }
				e.items[2320] = { name = "Coarse Thread", stack = 20, sell = 2 }
				e.items[2996] = { name = "Bolt of Linen Cloth", stack = 20, sell = 40 }
				e.C_TradeSkillUI = { GetRecipeSchematic = function()
					return { outputItemID = 2996, quantityMin = 1, quantityMax = 1,
						reagentSlotSchematics = { { reagents = { { itemID = 2589 } }, quantityRequired = 2 },
							{ reagents = { { itemID = 2320 } }, quantityRequired = 1 } } }
				end }
				e.C_Item.GetItemCount = function() return 0 end
			end)
			Info = ns.CraftInfo
			ns.PriceLow = function() return nil end
		end)

		it("marks a merchant reagent: green up when the auction house is cheaper, red down when not", function()
			db.vendorBuy = { [2320] = 10 }
			ns.MarketValue = function(pk) if pk == ns.PlainKey(2320) then return 6 end end
			local mark, ah, vendor = Info.VendorMark(2320)
			assert.equal("cheaper", mark)
			assert.equal(6, ah)
			assert.equal(10, vendor)
			ns.MarketValue = function(pk) if pk == ns.PlainKey(2320) then return 25 end end
			assert.equal("dearer", (Info.VendorMark(2320)))
			-- no merchant price: no mark
			assert.is_nil((Info.VendorMark(2589)))
		end)

		it("To Craft counts the cheaper source, Auctionator only as the auction price fallback", function()
			db.vendorBuy = { [2320] = 10 }
			ns.MarketValue = function(pk) if pk == ns.PlainKey(2589) then return 50 end end
			ns.AuctionatorValue = function(pk) if pk == ns.PlainKey(2320) then return 4 end end
			local r = Info.Read(1)
			assert.equal(104, r.cost) -- 2 x 50 + 1 x 4 (Auctionator's 4 beats the merchant's 10)
			assert.equal("ah", r.reagents[2].src)
			ns.AuctionatorValue = function() return nil end
			r = Info.Read(1)
			assert.equal(110, r.cost)
			assert.equal("vendor", r.reagents[2].src)
		end)

		it("goes under Auctionator's block, never on top of it", function()
			rawset(env, "CreateFrame", function() return Frame() end)
			local reagents = Frame({ bottom = 300, left = 20 })
			local atrText = { GetObjectType = function() return "FontString" end, GetText = function() return "To Craft: 1g" end }
			local atr = Frame({ bottom = 250, left = 20 })
			atr.regions = { atrText }
			local form = Frame()
			form.Reagents = reagents
			form.kids = { atr }
			Info.Build(form)
			Info.Place()
			local p = Info.Panel()
			assert.equal(atr, p.points[1][2])
			assert.equal("BOTTOMLEFT", p.points[1][3])
			-- without Auctionator: under the reagents (or the optional reagents when lower)
			atr.shown = false
			form.OptionalReagents = Frame({ bottom = 280, left = 20 })
			Info.Place()
			assert.equal(form.OptionalReagents, p.points[1][2])
		end)

		it("finds Auctionator's frame by its name too", function()
			local form = Frame()
			local named = Frame({ name = "AuctionatorCraftingInfoProfessionsFrame" })
			form.kids = { named, Frame({ name = "SomethingElse" }) }
			local others = Info.Others(form)
			assert.equal(1, #others)
			assert.equal(named, others[1])
		end)
	end)
end)
