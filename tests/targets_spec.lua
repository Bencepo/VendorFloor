local wow = require("tests.helpers.wow")

-- Target prices (Ben, Dec 24): the sale price a Market Flip or a craft was counted with, proposed
-- on the Sell tab; the crafting tab's clicks (hide, how many to craft, reagents to buy).
describe("Target prices and crafting clicks", function()
	local ns, env, db, AH, bags, posts, S, opened, counts, confirm, timers

	local function Flush()
		local list = timers
		timers = {}
		for _, fn in ipairs(list) do fn() end
	end

	local function Bag(slot, id, count)
		bags[slot] = { itemID = id, stackCount = count, hyperlink = "item:" .. id, iconFileID = 1 }
	end

	local function Row(id)
		for _, r in ipairs(ns.SellScan()) do if r.id == id then return r end end
	end

	before_each(function()
		bags, posts, opened, counts, confirm, timers = {}, {}, {}, {}, nil, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Craft.lua",
			"CraftPlan.lua", "Sell.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			rawset(e.Enum, "ItemCommodityStatus", { Unknown = 0, Item = 1, Commodity = 2 })
			e.UnitName = function() return "Tester" end
			e.GetRealmName = function() return "Forever" end
			e.MenuUtil = nil
			e.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
			e.C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and 8 or 0 end,
				GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
			}
			e.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot, id = bags[slot] and bags[slot].itemID } end }
			local UI = { Confirm = function(_, _, o) confirm = o return {} end }
			e.LibStub = function() return UI end
		end)
		ns.test.Init()
		db = ns.db
		S = ns.sell
		AH = env.C_AuctionHouse
		rawset(AH, "GetItemCommodityStatus", function(loc)
			local it = env.items[loc.id]
			return it and (it.stack or 1) > 1 and 2 or 1
		end)
		rawset(AH, "IsSellItemValid", function() return true end)
		rawset(AH, "SendSearchQuery", function() end)
		rawset(AH, "CalculateCommodityDeposit", function() return 0 end)
		rawset(AH, "GetAvailablePostCount", function() return 999 end)
		rawset(AH, "PostCommodity", function(loc, dur, qty, unit) posts[#posts + 1] = { loc, dur, qty, unit } end)
		rawset(env.C_Item, "GetItemCount", function(id) return counts[id] or 0 end)
		ns.ShopOpenItem = function(id, qty) opened[#opened + 1] = { id, qty } end
		ns.ahOpen = true
		env.items[7000] = { name = "Silk Cloth", quality = 1, sell = 150, stack = 200 }
		env.items[100] = { name = "Elixir", quality = 1, sell = 10, stack = 20 }
		env.items[1] = { name = "Herb", quality = 1, sell = 1, stack = 20 }
		env.items[2] = { name = "Vial", quality = 1, sell = 1, stack = 20 }
		env.items[3] = { name = "Bloom", quality = 1, sell = 1, stack = 20 }
	end)

	describe("Market Flips", function()
		it("a flip purchase keeps its target and the Sell tab proposes it", function()
			Bag(1, 7000, 4)
			-- 4 units for 14000, worth 38000 after the cut: sale price 10000 a unit
			ns.RecordBuy(7000, 4, 14000, 38000, "flips")
			local target, units, kind, paid = ns.Targets.Get(7000)
			assert.equal(10000, target)
			assert.equal(4, units)
			assert.equal("flip", kind)
			assert.equal(3500, paid)
			local r = Row(7000)
			local p = ns.SellPlan(r)
			assert.equal(10000, p.price)
			assert.equal("target", p.rule)
			assert.equal("your target from the purchase", ns.SellRuleText(p))
			-- the market below the target: shown in red, the price stays (no automatic lower post)
			S.lows[r.key] = { low = 3000 } -- under the break-even
			p = ns.SellPlan(r)
			assert.equal(10000, p.price)
			assert.equal(3000, p.below)
			assert.truthy(ns.SellBelowText(p):find("Market below your target", 1, true))
			assert.truthy(ns.SellBelowText(p):find(ns.MARK.loss, 1, true))
			local _, _, low = ns.SellColumns(r)
			assert.truthy(low:find(ns.MARK.loss, 1, true))
			assert.is_false(p.hold)
			-- a low under the target that still pays is matched (Ben, Dec 26)
			S.lows[r.key] = { low = 8000 }
			p = ns.SellPlan(r)
			assert.equal(8000, p.price)
			assert.equal("low", p.rule)
			-- a low above the target is matched
			S.lows[r.key] = { low = 12000 }
			p = ns.SellPlan(r)
			assert.equal(12000, p.price)
			assert.equal("low", p.rule)
			assert.is_nil(p.below)
		end)

		it("break-even is the floor of a target", function()
			Bag(1, 7000, 4)
			-- paid 9000 a unit, counted with a sale price of only 8000: the break-even wins
			ns.RecordBuy(7000, 4, 36000, 30400, "flips")
			local r = Row(7000)
			S.lows[r.key] = { low = 7000 }
			local p = ns.SellPlan(r)
			assert.equal(9474, p.breakEven) -- 9000 / 0.95, whole copper up
			assert.equal(9474, p.price)
			assert.equal("breakeven", p.floorBy)
			assert.is_false(p.hold)
		end)

		it("ends when sold and after 7 days", function()
			ns.RecordBuy(7000, 4, 14000, 38000, "flips")
			ns.RecordFlipSale(7000, 3, 10000)
			assert.equal(1, select(2, ns.Targets.Get(7000)))
			ns.RecordFlipSale(7000, 1, 10000)
			assert.is_nil(ns.Targets.Get(7000))
			ns.RecordBuy(7000, 2, 7000, 19000, "flips")
			assert.is_not_nil(ns.Targets.Get(7000))
			db.targets[7000][1].t = os.time() - 7 * 86400 - 1
			assert.is_nil(ns.Targets.Get(7000))
			assert.is_nil(db.targets[7000])
		end)
	end)

	describe("Crafting tab", function()
		local craft

		before_each(function()
			local prices = { [100] = 5000, [1] = 300, [2] = 100, [3] = 200 }
			ns.PlainKey = function(id) return id end
			ns.LowValue = function(id) return prices[id] end
			ns.FlipVolume = function() return nil end
			db.vendorBuy = { [2] = 50 } -- vials: cheaper at a merchant
			db.minProfit = 1
			db.recipes = { ["Tester-Forever"] = {
				Alchemy = { list = {
					{ id = 11, name = "Elixir", out = 100, qty = 1, r = { { 1, 2 }, { 2, 1 }, { 3, 3 } } },
					{ id = 12, name = "Silk Bolt", out = 7000, qty = 2, r = { { 1, 1 } } },
				} },
			} }
			env.items[7000].sell = 0
			prices[7000] = 2000
			ns.craftDirty = true
			for _, c in ipairs(ns.CraftResults()) do if c.id == 11 then craft = c end end
		end)

		it("a click asks how many; OK opens the reagents for that many minus the bags", function()
			counts[1] = 5 -- 5 herbs in the bags
			ns.CraftClick({ craft = craft }, "LeftButton")
			assert.is_not_nil(confirm)
			assert.equal("Elixir", confirm.title)
			assert.equal("1", confirm.edit.default) -- no sales data yet
			assert.truthy(confirm.text:find("Suggested 1", 1, true))
			confirm.onAccept(nil, "4")
			-- round 12: the product first, compared with crafting it; Skip goes on to the reagents
			assert.same({ { 100, 4 } }, opened)
			assert.equal("Skip: buy reagents", confirm.accept)
			assert.truthy(confirm.text:find("Buy ready-made", 1, true))
			assert.truthy(confirm.text:find("craft:", 1, true))
			confirm.onAccept()
			-- herbs 2 × 4 - 5 = 3, blooms 3 × 4 = 12; vials come from a merchant
			assert.same({ { 100, 4 }, { 1, 3 } }, opened)
			ns.CraftBought(1, 3)
			Flush()
			assert.same({ { 100, 4 }, { 1, 3 }, { 3, 12 } }, opened)
			ns.CraftBought(3, 12)
			Flush()
			assert.equal(3, #opened)
			assert.is_nil(ns.CraftPlan.stepper.list)
		end)

		it("only whole numbers from 1 to 999; a wrong one asks again", function()
			assert.equal(12, ns.CraftPlan.ParseCount(" 12 "))
			assert.is_nil(ns.CraftPlan.ParseCount("0"))
			assert.is_nil(ns.CraftPlan.ParseCount("1000"))
			assert.is_nil(ns.CraftPlan.ParseCount("2.5"))
			ns.CraftClick({ craft = craft }, "LeftButton")
			confirm.onAccept(nil, "abc")
			assert.truthy(confirm.text:find("whole number", 1, true))
			assert.equal(0, #opened)
		end)

		it("suggests about one day of sales of the product", function()
			ns.FlipVolume = function() return 30, 12, "sales" end
			local n, line = ns.CraftPlan.Suggest(craft)
			assert.equal(12, n)
			assert.truthy(line:find("own sales", 1, true))
			ns.FlipVolume = function() return nil end
			ns.API.current = { entries = { [100] = { quantity = 200 } } }
			n, line = ns.CraftPlan.Suggest(craft)
			assert.equal(20, n) -- 10% of 200 listed
			assert.truthy(line:find("last full scan", 1, true))
		end)

		it("the craft's target is proposed on the Sell tab and ends after posting or 48 h", function()
			Bag(1, 100, 4)
			ns.CraftPlan.Start(craft, 4)
			local target, units, kind = ns.Targets.Get(100)
			assert.equal("craft", kind)
			assert.equal(4, units)
			assert.equal(5000, target) -- the low the profit was counted with, before the cut
			local r = Row(100)
			-- under the reagent cost: the target stays, the low is only shown
			S.lows[r.key] = { low = 2 }
			local p = ns.SellPlan(r)
			assert.equal(5000, p.price)
			assert.equal("target", p.rule)
			assert.equal(2, p.below)
			-- a low that pays is matched (Ben, Dec 28, "Moonsight Rifle"), your undercut setting included
			S.lows[r.key] = { low = 4999 }
			p = ns.SellPlan(r)
			assert.equal(4999, p.price)
			assert.equal("low", p.rule)
			assert.is_nil(p.below)
			assert.is_false(p.hold)
			db.sellUnder = "step"
			assert.equal(4998, ns.SellPlan(r).price)
			db.sellUnder = nil
			S.lows[r.key] = {}
			p = ns.SellPlan(r)
			assert.equal(5000, p.price)
			assert.equal("craft", p.basis)
			assert.equal("your target from the crafting tab", ns.SellRuleText(p))
			-- posted: the target is used up
			S.sel = r
			assert.is_true(ns.SellPost(r))
			assert.equal(5000, posts[1][4])
			ns.sellTest.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 1)
			assert.is_nil(ns.Targets.Get(100))
			-- 48 hours
			ns.CraftPlan.Start(craft, 2)
			assert.is_not_nil(ns.Targets.Get(100))
			db.targets[100][1].t = os.time() - 48 * 3600 - 1
			assert.is_nil(ns.Targets.Get(100))
		end)

		it("the product bought ready-made ends the run: no reagents", function()
			ns.CraftPlan.Start(craft, 4)
			assert.same({ { 100, 4 } }, opened)
			assert.is_true(ns.CraftPlan.stepper.list[1].product)
			ns.CraftBought(100, 4)
			Flush()
			assert.equal(1, #opened)
			assert.is_nil(ns.CraftPlan.stepper.list)
		end)

		it("part of the product bought, then Skip: reagents for the crafts still missing", function()
			ns.CraftPlan.Start(craft, 4)
			ns.CraftBought(100, 3) -- 3 of 4 bought ready-made
			ns.CraftPlan.Skip()
			-- one craft left: herbs 2, blooms 3
			assert.same({ { 100, 4 }, { 1, 2 } }, opened)
			ns.CraftBought(1, 2)
			Flush()
			assert.same({ 3, 3 }, opened[3])
		end)

		it("Stop on the product question ends the run", function()
			ns.CraftPlan.Start(craft, 2)
			confirm.onCancel()
			assert.is_nil(ns.CraftPlan.stepper.list)
		end)

		it("Ignore this recipe hides a recipe; the menu shows it again", function()
			assert.equal(2, #ns.CraftResults())
			ns.CraftHide(craft) -- the right-click menu's "Ignore this recipe" (round 11)
			assert.equal(1, #ns.CraftResults())
			assert.equal(12, ns.CraftResults()[1].id)
			assert.equal(1, ns.CraftPlan.HiddenCount())
			assert.is_nil(confirm) -- no prompt on a right-click
			-- the Professions menu lists it under "Hidden recipes (1)"
			local labels, actions = {}, {}
			local function Menu()
				local m = {}
				function m.CreateDivider() end
				function m.CreateButton(_, label, fn)
					labels[#labels + 1], actions[label] = label, fn
					return Menu()
				end
				return m
			end
			ns.CraftHiddenMenu(Menu())
			assert.equal("Ignored recipes (1)", labels[1])
			-- round 12: the entry opens the list window; its row restores the recipe
			local items = ns.CraftPlan.Items()
			assert.equal(1, #items)
			assert.equal("Elixir", items[1].text)
			assert.equal(100, items[1].id) -- the product's item, for its icon and tooltip
			assert.equal("Alchemy", items[1].detail)
			items[1].remove()
			assert.equal(0, ns.CraftPlan.HiddenCount())
			assert.equal(2, #ns.CraftResults())
		end)
	end)
end)
