local wow = require("tests.helpers.wow")

-- Round 16 (Ben, Dec 25): what a craft costs and brings. Transmute: Arcanite (1 Thorium Bar,
-- 1 Arcane Crystal -> 1 Arcanite Bar), with prices shaped like Ben's saved data of Dec 25.
describe("round 16: craft cost and profit", function()
	local ns, env, db, now
	local THORIUM, CRYSTAL, ARCANITE = 12359, 12363, 12360

	local function Arcanite()
		return ns.CraftPrice.Recipe({ { THORIUM, 1 }, { CRYSTAL, 1 } }, ARCANITE, 1)
	end

	before_each(function()
		now = 1798218772 -- Dec 25, 17:12 UTC: Ben's searches on the Buy side
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Craft.lua",
			"CraftPlan.lua", "CraftInfo.lua" }, function(e)
			e.VendorFloorDB = {}
			e.UnitName = function() return "Tester" end
			e.GetRealmName = function() return "Forever" end
			e.MenuUtil = nil
			e.time = function() return now end
			e.C_Item.GetItemCount = function() return 0 end
			e.C_TradeSkillUI = { GetRecipeSchematic = function()
				return { outputItemID = ARCANITE, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
					{ reagents = { { itemID = THORIUM } }, quantityRequired = 1 },
					{ reagents = { { itemID = CRYSTAL } }, quantityRequired = 1 },
				} }
			end }
		end)
		ns.test.Init()
		db = ns.db
		env.items[THORIUM] = { name = "Thorium Bar", ilvl = 50, sell = 600, stack = 20 }
		env.items[CRYSTAL] = { name = "Arcane Crystal", ilvl = 60, sell = 10000, stack = 20 }
		env.items[ARCANITE] = { name = "Arcanite Bar", ilvl = 55, sell = 4000, stack = 20 }
		local scan = 1798183030 -- the full scan of 07:17
		-- the full scan saved them under the item key with the item level; one older price check
		-- of the Arcane Crystal under the key without it (the item's data was not loaded then)
		db.lows = {
			["12359:50:0:0"] = { 2339, scan },
			["12363:60:0:0"] = { 141457, scan },
			["12363:0:0:0"] = { 142075, 1798107129 },
			["12360:55:0:0"] = { 257399, scan },
		}
		-- Ben's own sales of Arcanite Bars: 17 of 18 sold, the last one for 25g
		db.sales = { [ARCANITE] = { price = 250000, priceAt = now - 3600, firstN = 17, expired = 1, posts = 18 } }
		-- round 17: saved keys like these are merged into one key per item once, at login
		ns.MigratePriceKeys(db, true)
	end)

	it("before a fresh search: the full scan's prices, the freshest key, no own sale price or sell rate", function()
		local r = Arcanite()
		assert.is_true(r.priced)
		assert.equal(2339, r.parts[1].unit)
		assert.equal("low", r.parts[1].src)
		assert.equal(141457, r.parts[2].unit) -- not the older 142075 under the other key
		assert.equal(143796, r.cost)
		assert.equal(257399, r.gross)
		assert.equal("ah", r.route)
		assert.equal(100733, math.floor(r.profit + 0.5)) -- 257399 x 0.95 - 143796
	end)

	it("after the Buy side's searches: the cheapest listings, the numbers Auctionator shows", function()
		ns.NoteLowest(THORIUM, 2352)
		ns.NoteLowest(CRYSTAL, 161595)
		ns.NoteLowest(ARCANITE, 250499)
		local r = Arcanite()
		assert.equal("listing", r.parts[2].src)
		assert.equal(163947, r.cost) -- 16g 39s 47c
		assert.equal(250499, r.sale)
		assert.equal(12525, math.floor(r.cut + 0.5)) -- 5% of the sale, once
		assert.equal(74027, math.floor(r.profit + 0.5)) -- 7g 40s 27c
		-- the profession window, the crafting tab and the plan agree
		local info = ns.CraftInfo.Read(1)
		assert.equal(163947, info.cost)
		assert.equal(74027, info.profit)
		db.minProfit = 1
		db.recipes = { ["Tester-Forever"] = { Alchemy = { list = {
			{ id = 17187, name = "Transmute: Arcanite", out = ARCANITE, qty = 1, r = { { THORIUM, 1 }, { CRYSTAL, 1 } } },
		} } } }
		ns.craftDirty = true
		local c = ns.CraftResults()[1]
		assert.equal(163947, c.cost)
		assert.equal(74027, math.floor(c.profit + 0.5))
		assert.equal(250499, ns.CraftPlan.ProductPrice(ARCANITE))
	end)

	it("an older reading never replaces a newer one, and readings end after 3 days", function()
		ns.NoteLowest(CRYSTAL, 161595)
		ns.NoteLowest(CRYSTAL, 100000, now - 60)
		assert.equal(161595, (ns.Lowest(CRYSTAL)))
		now = now + 3 * 86400
		assert.is_nil(ns.Lowest(CRYSTAL))
	end)

	it("a checked listing notes the cheapest auction of someone else", function()
		ns.RecordListing(CRYSTAL, { { 150000, 1, true }, { 161595, 3 }, { 170000, 10 } })
		assert.equal(161595, (ns.Lowest(CRYSTAL)))
	end)

	it("counts every reagent with its quantity, and a merchant reagent at the cheaper price", function()
		env.items[1] = { name = "Herb", stack = 20 }
		env.items[2] = { name = "Ore", stack = 20 }
		env.items[3] = { name = "Crystal Vial", stack = 20 }
		env.items[9] = { name = "Elixir", stack = 20, sell = 10 }
		ns.NoteLowest(1, 300)
		ns.NoteLowest(2, 120)
		ns.NoteLowest(3, 80)
		ns.NoteLowest(9, 5000)
		db.vendorBuy = { [3] = 50 }
		local r = ns.CraftPrice.Recipe({ { 1, 2 }, { 2, 3 }, { 3, 4 } }, 9, 1)
		assert.equal(3, #r.parts)
		assert.equal(600 + 360 + 200, r.cost)
		assert.equal("vendor", r.parts[3].src)
		assert.equal(200, r.parts[3].sub)
		assert.equal(5000 * 0.95 - 1160, r.profit)
	end)

	it("a multi-output recipe counts every result, the cut once", function()
		env.items[1] = { name = "Silk Cloth", stack = 20 }
		env.items[9] = { name = "Bolt of Silk Cloth", stack = 20, sell = 0 }
		ns.NoteLowest(1, 100)
		ns.NoteLowest(9, 500)
		local r = ns.CraftPrice.Recipe({ { 1, 4 } }, 9, 2.5) -- 2 to 3 per craft
		assert.equal(400, r.cost)
		assert.equal(1250, r.sale)
		-- round 18: the sale after the cut in whole copper, rounded down (as Auctionator counts)
		assert.equal(63, r.cut)
		assert.equal(1187, r.revenue)
		assert.equal(787, r.profit)
	end)

	it("sells to a merchant when that pays more than the auction house after the cut, without a cut", function()
		env.items[1] = { name = "Herb", stack = 20 }
		env.items[9] = { name = "Elixir", stack = 20, sell = 1000 }
		ns.NoteLowest(1, 100)
		ns.NoteLowest(9, 1050) -- 997.5 after the cut
		local r = ns.CraftPrice.Recipe({ { 1, 1 } }, 9, 1)
		assert.equal("vendor", r.route)
		assert.equal(0, r.cut)
		assert.equal(900, r.profit)
	end)

	it("a missing reagent price leaves the profit out", function()
		env.items[9] = { name = "Elixir", stack = 20 }
		ns.NoteLowest(9, 1000)
		local r = ns.CraftPrice.Recipe({ { 77, 1 } }, 9, 1)
		assert.is_false(r.priced)
		assert.is_nil(r.profit)
	end)

	it("the breakdown names each reagent, the product, the cut and the profit", function()
		ns.NoteLowest(THORIUM, 2352)
		ns.NoteLowest(CRYSTAL, 161595)
		ns.NoteLowest(ARCANITE, 250499)
		local lines = {}
		local tip = {
			AddLine = function(_, a) lines[#lines + 1] = a end,
			AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. " | " .. b end,
		}
		ns.CraftPrice.AddBreakdown(tip, Arcanite())
		local text = table.concat(lines, "\n")
		assert.truthy(text:find("Thorium Bar | 1 × ", 1, true))
		assert.truthy(text:find("Arcane Crystal | 1 × ", 1, true))
		assert.truthy(text:find("cheapest listing, just now", 1, true))
		assert.truthy(text:find("Auction house cut (5%)", 1, true))
		assert.truthy(text:find("Sale after the cut", 1, true))
		assert.truthy(text:find("Profit:", 1, true))
	end)
end)
