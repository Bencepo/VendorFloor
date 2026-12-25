local wow = require("tests.helpers.wow")

-- Ben's in-game findings of Dec 24: coin colours with small marks, item variants on the Buy side,
-- the compact rarity label, the goal planner's search, the value per item of the cheapest bag
-- items and the crafting info in the profession window.
describe("round 2 (Dec 24)", function()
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

	describe("money", function()
		before_each(function() Load() end)

		it("keeps the coin colours and puts a small mark next to the amount", function()
			local text = ns.MoneyMark(12345, "cheaper")
			assert.truthy(text:find(ns.Money(12345), 1, true))
			assert.truthy(text:find("chevron_down", 1, true))
			assert.equal(ns.Money(500), ns.MoneyMark(500, nil))
		end)

		it("a profit gets a green up arrow, a loss a minus and a red down arrow, the number its coin colours", function()
			assert.equal(ns.Money(300) .. " " .. ns.MARK.gain, ns.Gain(300))
			assert.equal("-" .. ns.Money(300) .. " " .. ns.MARK.loss, ns.Gain(-300))
			assert.equal(ns.Money(0), ns.Gain(0))
			-- the number itself is never wrapped in green or red
			assert.is_nil(ns.Gain(300):find("|cff6cc58c", 1, true))
		end)

		it("short amounts for tiles keep gold and silver colours", function()
			assert.equal("|cffffd70012g|r |cffc7c7cf34s|r", ns.ShortMoney(123456))
			assert.equal("-|cffc7c7cf5s|r", ns.ShortMoney(-500))
		end)
	end)

	describe("item variants on the Buy side", function()
		before_each(function() Load() end)

		it("a random-suffix variant has its own link", function()
			assert.equal("item:2075::::::1234", ns.shop.VariantLink({ itemID = 2075, itemSuffix = 1234 }))
			assert.is_nil(ns.shop.VariantLink({ itemID = 2075, itemSuffix = 0 }))
		end)

		it("a variant's DPS comes only from an auction's own link, never from the built link (round 4)", function()
			rawset(env, "DPS_TEMPLATE", "(%s damage per second)")
			rawset(env.C_Item, "GetItemStats", function() return {} end)
			rawset(env, "C_TooltipInfo", {
				GetItemByID = function() return { lines = { { leftText = "(9.1 damage per second)" } } } end,
				GetHyperlink = function() return { lines = { { leftText = "(9.0 damage per second)" } } } end,
			})
			assert.equal(9.1, ns.shop.ReadDps(2075, "item:2075"))
			local key = { itemID = 2075, itemLevel = 20, itemSuffix = 1234 }
			assert.is_nil(ns.shop.ReadDps(2075, "item:2075", ns.shop.VariantLink(key), key))
		end)

		it("the usual price of a variant is its own, never the base item's", function()
			ns.MarketValue = function(pk)
				if pk == "2075:0:0:0" then return 3799 end
				if pk == "2075:0:77:0" then return 1200 end
				return nil
			end
			assert.equal(3799, ns.shop.Usual({ itemID = 2075, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, 2075))
			assert.equal(1200, ns.shop.Usual({ itemID = 2075, itemLevel = 0, itemSuffix = 77, battlePetSpeciesID = 0 }, 2075))
			assert.is_nil(ns.shop.Usual({ itemID = 2075, itemLevel = 0, itemSuffix = 1234, battlePetSpeciesID = 0 }, 2075))
		end)

		it("the rarity steps read as \"<Quality> or better\"", function()
			rawset(env, "ITEM_QUALITY2_DESC", "Uncommon")
			assert.truthy(ns.shop.RarityText(3):find("Uncommon or better", 1, true))
		end)
	end)

	describe("cheapest bag items: the value per item", function()
		local Cheap
		before_each(function()
			Load({ "Tooltip.lua", "Cheapest.lua" })
			Cheap = ns.Cheap
			env.items[200] = { name = "Green Bracers", sell = 500, quality = 2, classID = 4 }
			env.items[201] = { name = "Cheap Ore", sell = 300, classID = 7 }
			ns.HasEnchanting = function() return false end
			db.prices = { [ns.PlainKey(200)] = { 100, 100, 100 } }
		end)

		it("counts the highest value until the player picks another, saved per item ID", function()
			local it = Cheap.Value({ id = 200, count = 1, classID = 4, quality = 2 })
			assert.equal("vendor", it.source)
			assert.equal(500, it.value)
			Cheap.Choose(200, "market")
			it = Cheap.Value({ id = 200, count = 1, classID = 4, quality = 2 })
			assert.equal("market", it.source)
			assert.equal(95, it.value)
			assert.is_true(it.chosen)
			assert.equal("market", db.cheapValueOf[200])
		end)

		it("the choice changes the order of the list", function()
			local a = Cheap.Value({ id = 200, count = 1, classID = 4, quality = 2 })
			local b = Cheap.Value({ id = 201, count = 1, classID = 7 })
			assert.is_true(Cheap.ByValue(b, a)) -- 300 before 500
			Cheap.Choose(200, "market")
			a = Cheap.Value({ id = 200, count = 1, classID = 4, quality = 2 })
			assert.is_true(Cheap.ByValue(a, b)) -- 95 before 300
		end)

		it("the badge's click goes through the values, then back to automatic", function()
			local it = Cheap.Value({ id = 200, count = 1, classID = 4, quality = 2 })
			assert.equal("market", Cheap.NextChoice(it))
			Cheap.Choose(200, "market")
			it = Cheap.Value({ id = 200, count = 1, classID = 4, quality = 2 })
			assert.is_nil(Cheap.NextChoice(it))
			Cheap.Choose(200, nil)
			assert.is_nil(db.cheapValueOf[200])
		end)

		it("a choice whose value is missing is left out", function()
			Cheap.Choose(201, "market") -- no auction price
			local it = Cheap.Value({ id = 201, count = 1, classID = 7 })
			assert.equal("vendor", it.source)
			assert.is_nil(it.chosen)
		end)
	end)

	describe("goal planner search", function()
		local W
		before_each(function()
			Load({ "Lists.lua", "Tooltip.lua", "BuyKit.lua", "Shopping.lua", "History.lua", "WaylaidData.lua", "WaylaidRoute.lua", "Waylaid.lua" }, function(e)
				e.items[14047] = { name = "Runecloth", stack = 20 }
				e.C_CurrencyInfo = {}
			end)
			W = ns.Waylaid
			ns.ahOpen = true
		end)

		it("plans from the prices known when the auction house is closed, with no other tab opened", function()
			local w = W.DB()
			w.goal = { kind = "favor", amount = 100 }
			ns.ahOpen = false
			local called = false
			ns.BuySearchList = function() called = true end
			W.SearchGoal()
			assert.is_false(called)
			assert.truthy(W.status:find("auction house must be open", 1, true))
		end)
	end)

	describe("crafting info in the profession window", function()
		before_each(function()
			Load({ "Craft.lua", "CraftInfo.lua" }, function(e)
				e.items[2589] = { name = "Linen Cloth", stack = 20, sell = 13 }
				e.items[2996] = { name = "Bolt of Linen Cloth", stack = 20, sell = 40 }
				e.C_TradeSkillUI = { GetRecipeSchematic = function()
					return { outputItemID = 2996, quantityMin = 1, quantityMax = 1,
						reagentSlotSchematics = { { reagents = { { itemID = 2589 } }, quantityRequired = 2 } } }
				end }
				e.bagCount = {}
				e.C_Item.GetItemCount = function(id) return e.bagCount[id] or 0 end
			end)
		end)

		it("sums the reagents at VendorFloor's prices and names what is missing", function()
			ns.MarketValue = function(pk) if pk == ns.PlainKey(2589) then return 50 end if pk == ns.PlainKey(2996) then return 300 end end
			ns.LowValue = function() return nil end
			env.bagCount[2589] = 1
			local r = ns.CraftInfo.Read(1)
			assert.equal(100, r.cost)
			assert.is_true(r.priced)
			assert.equal(1, #r.missing)
			assert.equal(1, r.missing[1].n)
			-- product: its usual price after the 5% cut (round 16: one price basis, no extra 90%)
			assert.equal(185, r.profit) -- 300 x 0.95 - 100
			local terms = ns.CraftInfo.Terms(r)
			-- round 12: the product first, then the reagents
			assert.is_true(terms[1].filters.product)
			assert.equal(r.out, terms[1].filters.id)
			assert.equal("Linen Cloth", terms[2].term)
			assert.equal(1, terms[2].filters.qty)
		end)

		it("falls back to Auctionator only where VendorFloor has no price", function()
			ns.MarketValue = function() return nil end
			ns.LowValue = function() return nil end
			ns.AuctionatorValue = function(pk) if pk == ns.PlainKey(2589) then return 70 end end
			local r = ns.CraftInfo.Read(1)
			assert.equal(140, r.cost)
			assert.equal(-100, r.profit) -- the product counts at its vendor price (40)
		end)
	end)
end)
