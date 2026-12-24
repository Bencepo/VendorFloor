local wow = require("tests.helpers.wow")

-- Smart posting (#87, answers 1a-5a): post what sells during the duration, a floor per item,
-- and "Post next". Nothing posts without a click on the button.
describe("Sell tab: smart posting (#87)", function()
	local ns, env, db, AH, bags, sent, posts, S, shift

	local function Bag(slot, id, count)
		bags[slot] = { itemID = id, stackCount = count, hyperlink = "item:" .. id, iconFileID = 1 }
	end

	local function Row(id)
		for _, r in ipairs(ns.SellScan()) do if r.id == id then return r end end
	end

	before_each(function()
		bags, sent, posts, shift = {}, {}, {}, false
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua" },
			function(e)
				e.VendorFloorDB = {}
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
				rawset(e.Enum, "ItemCommodityStatus", { Unknown = 0, Item = 1, Commodity = 2 })
				e.C_Container = {
					GetContainerNumSlots = function(bag) return bag == 0 and 8 or 0 end,
					GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
				}
				e.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot, id = bags[slot] and bags[slot].itemID } end }
				e.IsShiftKeyDown = function() return shift end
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
		rawset(AH, "SendSearchQuery", function(key) sent[#sent + 1] = key end)
		rawset(AH, "IsThrottledMessageSystemReady", function() return true end)
		rawset(AH, "CalculateCommodityDeposit", function(_, dur, qty) return 10 * dur * qty end)
		rawset(AH, "CalculateItemDeposit", function(_, dur) return 500 * dur end)
		rawset(AH, "GetAvailablePostCount", function() return 999 end)
		rawset(AH, "PostCommodity", function(loc, dur, qty, unit) posts[#posts + 1] = { "commodity", loc, dur, qty, unit } end)
		rawset(AH, "PostItem", function(loc, dur, qty, bid, buyout) posts[#posts + 1] = { "item", loc, dur, qty, bid, buyout } end)
		ns.ahOpen = true
		env.items[7000] = { name = "Silk Cloth", quality = 1, sell = 150, stack = 200 }
		env.items[7001] = { name = "Iron Ore", quality = 1, sell = 0, stack = 200 }
		env.items[7002] = { name = "Bronze Sword", quality = 2, sell = 900, stack = 1, classID = 2 }
		env.items[7004] = { name = "Linen Cloth", quality = 1, sell = 0, stack = 200 }
	end)

	it("posts what you sell during the duration, from your own sales (1a, 2a)", function()
		Bag(1, 7001, 200)
		Bag(2, 7002, 1)
		local perDay = 12
		ns.SoldPerDay = function(id) return id == 7001 and perDay or nil end
		local r = Row(7001)
		S.lows[r.key] = { low = 4500 }
		local p = ns.SellPlan(r)
		assert.equal(12, p.post) -- 24 h: one day
		assert.equal(200, p.units)
		assert.equal("yours", p.perDayFrom)
		db.sellDuration = 2
		assert.equal(4, ns.SellPlan(r).post) -- 8 h: a third of a day
		db.sellDuration = 1
		assert.equal(1, ns.SellPlan(r).post) -- 2 h: a twelfth of a day
		db.sellDuration = nil -- 24 h by default
		perDay = 0.2
		assert.equal(1, ns.SellPlan(r).post) -- at least one
		perDay = 0
		assert.equal(1, ns.SellPlan(r).post)
		perDay = 500
		assert.equal(200, ns.SellPlan(r).post) -- at most what is in the bags
		-- items post one per click as before
		local sword = Row(7002)
		S.lows[sword.key] = { low = 20000 }
		assert.equal(1, ns.SellPlan(sword).post)
	end)

	it("without your own sales, a quarter of what others list near the low (1a fallback)", function()
		Bag(1, 7001, 200)
		local r = Row(7001)
		S.lows[r.key] = { low = 4500 }
		assert.is_nil(ns.SellPlan(r).perDay)
		assert.equal(200, ns.SellPlan(r).post) -- nothing known: the whole stack, as before
		S.lows[r.key].near = 90
		local p = ns.SellPlan(r)
		assert.equal("market", p.perDayFrom)
		assert.equal(23, p.post) -- 22.5 a day, rounded up
	end)

	it("the button posts what sells now, Shift-click the whole stack (3a)", function()
		Bag(1, 7001, 200)
		ns.SoldPerDay = function() return 40 end
		local r = Row(7001)
		S.lows[r.key] = { low = 4500 }
		S.sel = r
		local text, enabled = ns.SellActionState()
		assert.truthy(text:find("^Post 40 of 200 at"))
		assert.is_true(enabled)
		assert.equal(0, #posts) -- nothing posts on its own
		ns.SellAction()
		assert.same({ "commodity", posts[1][2], 3, 40, 4400 }, posts[1])
		ns.sellTest.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 1)
		db.sellPostNext = false
		S.sel = r
		S.lows[r.key] = { low = 4500 }
		shift = true
		ns.SellAction()
		assert.same({ "commodity", posts[2][2], 3, 200, 4400 }, posts[2])
	end)

	it("the tooltip says how much goes now and why", function()
		Bag(1, 7001, 200)
		ns.SoldPerDay = function() return 40 end
		local r = Row(7001)
		S.lows[r.key] = { low = 4500 }
		local lines = {}
		local tt = {
			AddLine = function(_, text) lines[#lines + 1] = text end,
			AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. " = " .. b end,
		}
		ns.SellTip(tt, r)
		local all = table.concat(lines, "\n")
		assert.truthy(all:find("Post now = 40 of 200", 1, true))
		assert.truthy(all:find("Shift-click the button: post all 200.", 1, true))
		assert.truthy(all:find("After cut and deposit (40×)", 1, true))
	end)

	it("the floor: 80% of the market value when that is above the break-even (4a)", function()
		Bag(1, 7001, 10)
		local r = Row(7001)
		db.prices = { [ns.PlainKey(7001)] = { 5000, 5000, 5000 } }
		S.lows[r.key] = { low = 3000 }
		local p = ns.SellPlan(r)
		assert.equal(4000, p.floor)
		assert.equal("market", p.floorBy)
		assert.equal(2900, p.price)
		assert.is_true(p.hold)
		assert.truthy(ns.SellHoldText(p):find("80% of the market value", 1, true))
		S.sel = r
		local text, enabled = ns.SellActionState()
		assert.equal("Hold: below the floor", text)
		assert.is_false(enabled)
		assert.is_false(ns.SellPost(r))
		assert.equal(0, #posts)
		-- the low back above the floor: it posts
		S.lows[r.key] = { low = 4500 }
		assert.is_false(ns.SellPlan(r).hold)
	end)

	it("your own floor per item replaces the default, Shift-right-click asks for it", function()
		Bag(1, 7001, 10)
		local r = Row(7001)
		db.prices = { [ns.PlainKey(7001)] = { 5000, 5000, 5000 } }
		S.lows[r.key] = { low = 3000 }
		local asked
		env.LibStub = function() return { Confirm = function(_, _, o) asked = o end } end
		shift = true
		ns.SellClick({ sell = r }, "RightButton")
		assert.equal("sellFloor", asked and asked.key)
		assert.equal(0, #sent) -- no search, no post
		ns.SellSetFloor(7001, 2550)
		local p = ns.SellPlan(r)
		assert.equal(2600, p.floor) -- whole silver, up
		assert.equal("yours", p.floorBy)
		assert.is_false(p.hold) -- 2900 is above your floor
		ns.SellSetFloor(7001, 3500)
		p = ns.SellPlan(r)
		assert.is_true(p.hold)
		assert.truthy(ns.SellHoldText(p):find("your floor", 1, true))
		ns.SellSetFloor(7001, nil)
		assert.equal("market", ns.SellPlan(r).floorBy)
		-- your own price still posts (#96, 4a)
		ns.SellSetPrice(7001, 3000)
		assert.is_true(ns.SellPost(r))
	end)

	it("Post next selects the next item that is not held and searches it, the post takes a click (5a)", function()
		Bag(1, 7000, 20) -- Silk Cloth
		Bag(2, 7004, 20) -- Linen Cloth: held below its floor
		Bag(3, 7001, 20) -- Iron Ore
		ns.SoldPerDay = function() return 100 end
		local rows = ns.SellScan()
		assert.same({ 7001, 7004, 7000 }, { rows[1].id, rows[2].id, rows[3].id }) -- by name
		local ore, linen = Row(7001), Row(7004)
		db.prices = { [ns.PlainKey(7004)] = { 9000, 9000, 9000 } }
		S.lows[linen.key] = { low = 1000 }
		S.lows[ore.key] = { low = 4500 }
		S.sel = ore
		ns.SellAction()
		assert.equal(1, #posts)
		ns.sellTest.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 1)
		assert.equal(7000, S.sel.id) -- Linen Cloth skipped
		assert.equal(1, #sent)
		assert.equal(7000, sent[1].itemID)
		assert.equal(1, #posts) -- nothing more posted
		-- the last item: nothing after it
		S.search = nil -- as if answered
		S.lows[S.sel.key] = { low = 4500 }
		ns.SellPlan(S.sel)
		ns.SellAction()
		ns.sellTest.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 1)
		assert.is_nil(S.sel)
		assert.equal(2, #posts)
		assert.equal(1, #sent)
	end)

	it("Post next can be switched off", function()
		Bag(1, 7001, 20)
		Bag(2, 7000, 20)
		db.sellPostNext = false
		local ore = Row(7001)
		S.lows[ore.key] = { low = 4500 }
		S.sel = ore
		ns.SellAction()
		ns.sellTest.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 1)
		assert.equal(ore, S.sel)
		assert.equal(0, #sent)
	end)
end)
