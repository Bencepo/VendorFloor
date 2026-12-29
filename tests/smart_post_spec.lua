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

	-- round 8 (Ben: with many of an item only a few went up): everything is posted
	it("posts the whole quantity of a commodity, whatever it sells per day", function()
		Bag(1, 7001, 200)
		Bag(2, 7001, 150)
		ns.SoldPerDay = function() return 12 end
		local r = Row(7001)
		S.lows[r.key] = { low = 4500 }
		local p = ns.SellPlan(r)
		assert.equal(350, p.units)
		assert.equal(350, p.post)
		S.sel = r
		local text, enabled = ns.SellActionState()
		assert.truthy(text:find("^Post 350× at"))
		assert.is_true(enabled)
		assert.equal(0, #posts) -- nothing posts on its own
		ns.SellAction()
		assert.same({ "commodity", posts[1][2], 1, 350, 4500 }, posts[1])
	end)

	it("posts every copy of an item, one auction per click, staying on the item until all are up", function()
		Bag(1, 7002, 1)
		Bag(2, 7002, 1)
		Bag(3, 7002, 1)
		local r = Row(7002)
		assert.equal(3, r.count)
		S.lows[r.key] = { low = 20000 }
		S.sel = r
		assert.truthy((ns.SellActionState()):find("^Post 1 of 3 at"))
		for i = 1, 3 do
			assert.is_true(ns.SellPost(r))
			assert.equal(i, #posts)
			assert.equal(1, posts[i][4])
			ns.sellTest.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 1)
			if i < 3 then
				assert.equal(r, S.sel) -- still on it, same price, no new search
				assert.equal(3 - i, r.count)
				assert.equal(20000, S.lows[r.key].low)
			end
		end
		assert.equal(0, #sent)
	end)

	it("the tooltip says that everything goes", function()
		Bag(1, 7001, 200)
		local r = Row(7001)
		S.lows[r.key] = { low = 4500 }
		local lines = {}
		local tt = {
			AddLine = function(_, text) lines[#lines + 1] = text end,
			AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. " = " .. b end,
		}
		ns.SellTip(tt, r)
		local all = table.concat(lines, "\n")
		assert.truthy(all:find("Posts all 200 in one auction.", 1, true))
		assert.truthy(all:find("After cut and deposit (200×)", 1, true))
	end)

	it("the floor: 80% of the market value when that is above the break-even (4a)", function()
		Bag(1, 7001, 10)
		local r = Row(7001)
		db.prices = { [ns.PlainKey(7001)] = { 5000, 5000, 5000 } }
		-- a floor needs daily lows of 3 days
		db.lowDays = {}
		for pk, v in pairs(db.prices) do
			local day = math.floor(env.time() / 86400)
			db.lowDays[pk] = { [day] = v[1], [day - 1] = v[1], [day - 2] = v[1] }
		end
		S.lows[r.key] = { low = 3000 }
		local p = ns.SellPlan(r)
		assert.equal(4000, p.floor)
		assert.equal("market", p.floorBy)
		assert.equal(3000, p.price)
		assert.is_true(p.hold)
		assert.truthy(ns.SellHoldText(p):find("80% of the market value", 1, true))
		S.sel = r
		local text, enabled = ns.SellActionState()
		-- round 22: the held row's button goes on to the next item (SellPost itself still refuses)
		assert.equal("Hold · next", text)
		assert.is_true(enabled)
		assert.is_false(ns.SellPost(r))
		assert.equal(0, #posts)
		-- the low back above the floor: it posts
		S.lows[r.key] = { low = 4500 }
		assert.is_false(ns.SellPlan(r).hold)
	end)

	-- Ben, Dec 26: "Spiked Club of the Monkey" was held against a market value from 2 days
	it("the market value holds nothing back on fewer than 3 days of daily lows", function()
		env.items[7005] = { name = "Spiked Club of the Monkey", quality = 2, sell = 610, stack = 1, classID = 2 }
		rawset(AH, "CalculateItemDeposit", function() return 90 end)
		rawset(AH, "CalculateCommodityDeposit", function() return 30 end)
		Bag(1, 7005, 1)
		local r = Row(7005)
		local day = math.floor(env.time() / 86400)
		db.lowDays = { [ns.PlainKey(7005)] = { [day] = 4805, [day - 1] = 4805 } }
		S.lows[r.key] = { low = 2410, near = 16 }
		local p = ns.SellPlan(r)
		assert.equal(4805, p.robust)
		assert.equal(2, p.robustDays)
		assert.equal(674, p.breakEven)
		assert.equal(2410, p.price)
		assert.equal("low", p.rule)
		assert.is_false(p.hold)
		local lines = {}
		local tt = { AddLine = function() end, AddDoubleLine = function(_, a) lines[#lines + 1] = a end }
		ns.SellTip(tt, r)
		assert.truthy(table.concat(lines, "\n"):find("(daily lows, 2 days, not used yet)", 1, true))
		db.lowDays[ns.PlainKey(7005)][day - 2] = 4805
		p = ns.SellPlan(r)
		assert.equal("market", p.floorBy)
		assert.is_true(p.hold)
	end)

	it("your own floor per item replaces the default, Shift-right-click asks for it", function()
		Bag(1, 7001, 10)
		local r = Row(7001)
		db.prices = { [ns.PlainKey(7001)] = { 5000, 5000, 5000 } }
		-- a floor needs daily lows of 3 days
		db.lowDays = {}
		for pk, v in pairs(db.prices) do
			local day = math.floor(env.time() / 86400)
			db.lowDays[pk] = { [day] = v[1], [day - 1] = v[1], [day - 2] = v[1] }
		end
		S.lows[r.key] = { low = 3000 }
		local asked
		env.LibStub = function() return { Confirm = function(_, _, o) asked = o end } end
		shift = true
		ns.SellClick({ sell = r }, "RightButton")
		assert.equal("sellFloor", asked and asked.key)
		assert.equal(0, #sent) -- no search, no post
		ns.SellSetFloor(7001, 2550)
		local p = ns.SellPlan(r)
		assert.equal(2550, p.floor) -- copper prices (round 14)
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

	it("Post next selects the next item of the list, a held one too, the post takes a click", function()
		Bag(1, 7000, 20) -- Silk Cloth
		Bag(2, 7004, 20) -- Linen Cloth: held below its floor
		Bag(3, 7001, 20) -- Iron Ore
		ns.SoldPerDay = function() return 100 end
		local rows = ns.SellScan()
		assert.same({ 7001, 7004, 7000 }, { rows[1].id, rows[2].id, rows[3].id }) -- by name
		local ore, linen = Row(7001), Row(7004)
		db.prices = { [ns.PlainKey(7004)] = { 9000, 9000, 9000 } }
		-- a floor needs daily lows of 3 days
		db.lowDays = {}
		for pk, v in pairs(db.prices) do
			local day = math.floor(env.time() / 86400)
			db.lowDays[pk] = { [day] = v[1], [day - 1] = v[1], [day - 2] = v[1] }
		end
		S.lows[linen.key] = { low = 6000 } -- below the floor (7200), no outlier (round 14: not under half of 9000)
		S.lows[ore.key] = { low = 4500 }
		S.sel = ore
		ns.SellAction()
		assert.equal(1, #posts)
		ns.sellTest.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 1)
		assert.equal(7004, S.sel.id) -- held Linen Cloth is stopped at, its button skips it
		assert.equal(1, #sent)
		assert.equal(7004, sent[1].itemID)
		assert.equal(1, #posts) -- nothing more posted
		S.search = nil -- as if answered
		assert.equal("Hold · next", (ns.SellActionState()))
		ns.SellAction()
		assert.equal(7000, S.sel.id)
		-- the last item: the ore is posted and the linen skipped, nothing is left
		S.search = nil
		S.lows[S.sel.key] = { low = 4500 }
		ns.SellPlan(S.sel)
		ns.SellAction()
		ns.sellTest.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 1)
		assert.is_nil(S.sel)
		assert.equal(2, #posts)
		assert.equal(2, #sent)
		assert.truthy(ns.sideStatus.sell:find("All items done", 1, true))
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
