local wow = require("tests.helpers.wow")

-- #100: the cheapest bag items: which value counts, what is left out, the ignore list.
describe("cheapest bag items", function()
	local ns, env, db, Cheap
	local bags -- bags[bag][slot] = { id, count, bound, quest, noValue }

	local function put(bag, slot, it) bags[bag] = bags[bag] or {} bags[bag][slot] = it end

	before_each(function()
		bags = {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Tooltip.lua", "Cheapest.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			e.C_TooltipInfo = { GetItemByID = function() return { lines = { { leftText = "Item" } } } end }
			e.ERR_INV_FULL = "Inventory is full."
			e.C_Container = {
				GetContainerNumSlots = function(bag) return bags[bag] and 4 or 0 end,
				GetContainerItemInfo = function(bag, slot)
					local it = bags[bag] and bags[bag][slot]
					if not it then return nil end
					return { itemID = it.id, stackCount = it.count or 1, isBound = it.bound or false,
						hasNoValue = it.noValue or false, iconFileID = 1 }
				end,
				GetContainerItemQuestInfo = function(bag, slot)
					local it = bags[bag] and bags[bag][slot]
					return { isQuestItem = it and it.quest or false }
				end,
				GetContainerItemID = function(bag, slot)
					local it = bags[bag] and bags[bag][slot]
					return it and it.id
				end,
			}
		end)
		ns.test.Init()
		db = ns.db
		Cheap = ns.Cheap
		env.items[100] = { name = "Linen Cloth", sell = 10, stack = 20, classID = 7 }
		env.items[200] = { name = "Green Bracers", sell = 500, quality = 2, classID = 4 }
		env.items[300] = { name = "Hearthstone", sell = 0, classID = 15 }
		env.items[400] = { name = "Quest Letter", sell = 0, classID = 12 }
		env.items[500] = { name = "Bound Ring", sell = 2000, quality = 2, classID = 4 }
		env.items[600] = { name = "Odd Thing", sell = 0, classID = 15 }
		env.items[700] = { name = "Rare Sword", sell = 50000, quality = 3, classID = 2 }
		ns.HasEnchanting = function() return false end
	end)

	local function price(id, value)
		db.prices = db.prices or {}
		db.prices[ns.PlainKey(id)] = { [1] = value, [2] = value, [3] = value }
	end

	-- Ben, Jan 2: ADDON_ACTION_BLOCKED DeleteCursorItem from the question's button
	describe("delete", function()
		local asked, deleted, stack
		before_each(function()
			asked, deleted = {}, 0
			put(0, 1, { id = 100, count = 20 })
			put(0, 2, { id = 100, count = 5 })
			stack = { id = 100, bag = 0, slot = 1, count = 20, value = 50000, vendor = 50000, source = "vendor" }
			env.C_Container.PickupContainerItem = function() end
			env.CursorHasItem = function() return true end
			env.ClearCursor = function() end
			env.DeleteCursorItem = function() deleted = deleted + 1 end
			env.LibStub = function() return { Confirm = function(_, _, o) asked[#asked + 1] = o end } end
		end)

		it("asks, never deletes from the question, deletes with the next click, once", function()
			Cheap.Delete(stack)
			assert.equal(1, #asked)
			asked[1].onAccept()
			assert.equal(0, deleted)
			Cheap.Delete(stack)
			assert.equal(1, deleted)
			local now = env.GetTime()
			env.GetTime = function() return now + 1 end
			Cheap.Delete(stack)
			assert.equal(1, deleted)
			assert.equal(2, #asked)
		end)

		it("a yes counts for that stack only and runs out", function()
			Cheap.Delete(stack)
			asked[1].onAccept()
			Cheap.Delete({ id = 100, bag = 0, slot = 2, count = 5, value = 50000, source = "vendor" })
			assert.equal(0, deleted)
			assert.equal(2, #asked)
			Cheap.Delete(stack) -- the click on the other stack took the yes back
			assert.equal(3, #asked)
			asked[3].onAccept()
			local now = env.GetTime()
			env.GetTime = function() return now + 61 end
			Cheap.Delete(stack)
			assert.equal(0, deleted)
		end)

		it("a cheap stack goes with one click, a double-click takes no second one", function()
			local now = 1000
			env.GetTime = function() return now end
			local gone
			Cheap.Delete({ id = 100, bag = 0, slot = 1, count = 20, value = 200, vendor = 200 }, function(ok) gone = ok end)
			assert.equal(1, deleted)
			assert.is_true(gone)
			local next = { id = 100, bag = 0, slot = 2, count = 5, value = 50, vendor = 50 }
			now = now + 0.1
			Cheap.Delete(next)
			assert.equal(1, deleted)
			now = now + 0.3
			Cheap.Delete(next)
			assert.equal(2, deleted)
			assert.equal(0, #asked)
		end)

		it("rare, quest, unpriced and dearer stacks ask, also when a lower value was picked", function()
			assert.is_false(Cheap.Asks({ value = 2000, vendor = 2000, quality = 2 }))
			assert.is_true(Cheap.Asks({ value = 2001, vendor = 2001 }))
			assert.is_true(Cheap.Asks({ value = 10, vendor = 10, quality = 3 }))
			assert.is_true(Cheap.Asks({ value = 10, vendor = 10, quest = true }))
			assert.is_true(Cheap.Asks({}))
			assert.is_true(Cheap.Asks({ value = 10, vendor = 10, market = 90000, chosen = true }))
		end)

		it("a stack that moved is not deleted", function()
			Cheap.Delete(stack)
			asked[1].onAccept()
			put(0, 1, { id = 700 })
			Cheap.Delete(stack)
			assert.equal(0, deleted)
		end)
	end)

	describe("valuation", function()
		it("takes the vendor price when nothing better is known", function()
			local it = Cheap.Value({ id = 100, count = 20, classID = 7 })
			assert.equal(200, it.vendor)
			assert.equal("vendor", it.source)
			assert.equal(200, it.value)
		end)

		it("takes the market price after the auction house cut when it is higher", function()
			price(100, 100)
			local it = Cheap.Value({ id = 100, count = 20, classID = 7 })
			assert.equal(1900, it.market) -- 100 x 0.95 x 20
			assert.equal("market", it.source)
			assert.equal(1900, it.value)
		end)

		it("keeps the vendor price when the market brings less after the cut", function()
			price(100, 10) -- 9.5 after the cut, the vendor pays 10
			local it = Cheap.Value({ id = 100, count = 20, classID = 7 })
			assert.equal("vendor", it.source)
			assert.equal(200, it.value)
		end)

		it("never counts the market for soulbound items", function()
			price(500, 100000)
			local it = Cheap.Value({ id = 500, count = 1, classID = 4, quality = 2, bound = true })
			assert.is_nil(it.market)
			assert.equal("vendor", it.source)
		end)

		it("counts disenchanting only for characters with Enchanting", function()
			ns.DisenchantValue = function() return 3000 end
			local it = Cheap.Value({ id = 200, count = 1, classID = 4, quality = 2 })
			assert.is_nil(it.de)
			assert.equal("vendor", it.source)
			ns.HasEnchanting = function() return true end
			it = Cheap.Value({ id = 200, count = 1, classID = 4, quality = 2 })
			assert.equal(3000, it.de)
			assert.equal("de", it.source)
			assert.equal(3000, it.value)
		end)

		it("does not count disenchanting for items that are not green or blue gear", function()
			ns.HasEnchanting = function() return true end
			ns.DisenchantValue = function() return 3000 end
			local it = Cheap.Value({ id = 100, count = 20, classID = 7, quality = 1 })
			assert.is_nil(it.de)
		end)

		it("keeps a stack without any value, with no source", function()
			local it = Cheap.Value({ id = 600, count = 1, classID = 15 })
			assert.is_nil(it.value)
			assert.is_nil(it.source)
		end)

		it("explains which value counts", function()
			price(100, 100)
			local it = Cheap.Value({ id = 100, count = 20, classID = 7 })
			local why = Cheap.Why(it)
			local marked = {}
			for _, l in ipairs(why) do if l[3] then marked[#marked + 1] = l[1] end end
			assert.same({ "Market" }, marked)
			assert.truthy(Cheap.ValueText(it):find("(Market)", 1, true))
		end)
	end)

	describe("skip rules", function()
		it("leaves out quest items by default", function()
			assert.is_nil(Cheap.Value({ id = 400, count = 1, classID = 12, quest = true }))
			db.cheapQuest = true
			assert.truthy(Cheap.Value({ id = 400, count = 1, classID = 12, quest = true }))
		end)

		it("leaves out soulbound items without vendor value by default", function()
			local it = { id = 300, count = 1, classID = 15, bound = true }
			assert.is_nil(Cheap.Value(it))
			assert.equal("bound", it.skip)
			db.cheapBound = true
			assert.truthy(Cheap.Value({ id = 300, count = 1, classID = 15, bound = true }))
		end)

		it("keeps soulbound items a merchant buys", function()
			assert.truthy(Cheap.Value({ id = 500, count = 1, classID = 4, quality = 2, bound = true }))
		end)

		it("treats an item the game marks as worthless as without vendor value", function()
			local it = { id = 500, count = 1, classID = 4, quality = 2, bound = true, noValue = true }
			assert.is_nil(Cheap.Value(it))
			assert.equal("bound", it.skip)
		end)
	end)

	describe("ignore list and the bag scan", function()
		before_each(function()
			put(0, 1, { id = 100, count = 20 })
			put(0, 2, { id = 200 })
			put(0, 3, { id = 300, bound = true })
			put(1, 1, { id = 400, quest = true })
			put(1, 2, { id = 600 })
		end)

		it("lists the stacks cheapest first, unknown values last", function()
			local list = Cheap.Scan()
			local ids = {}
			for i, it in ipairs(list) do ids[i] = it.id end
			assert.same({ 100, 200, 600 }, ids)
			assert.equal(100, Cheap.Cheapest(list).id)
		end)

		it("leaves out ignored items until the ignore list is cleared", function()
			Cheap.Ignore({ id = 100, name = "Linen Cloth" })
			assert.equal("Linen Cloth", db.cheapIgnore[100])
			assert.equal(200, Cheap.Cheapest().id)
			db.cheapIgnore = {}
			assert.equal(100, Cheap.Cheapest().id)
		end)

		it("names the cheapest stack on Inventory is full, with a link, once per pause", function()
			local lines = {}
			env.DEFAULT_CHAT_FRAME.AddMessage = function(_, msg) lines[#lines + 1] = msg end
			assert.is_true(Cheap.OnUIError("Inventory is full."))
			assert.equal(1, #lines)
			assert.truthy(lines[1]:find("Linen Cloth", 1, true))
			assert.truthy(lines[1]:find("|Haddon:VendorFloor:cheapest|h", 1, true))
			assert.is_false(Cheap.OnUIError("Inventory is full.")) -- too soon
			env.now = 100
			assert.is_false(Cheap.OnUIError("Something else."))
			db.cheapChat = false
			assert.is_false(Cheap.OnUIError("Inventory is full."))
		end)

		it("warns before deleting rare items or valuable stacks", function()
			assert.is_false(Cheap.Warns({ quality = 1, value = 200 }))
			assert.is_true(Cheap.Warns({ quality = 3, value = 1 }))
			assert.is_true(Cheap.Warns({ quality = 1, value = 10001 })) -- default 100 silver
			db.cheapWarn = 500
			assert.is_false(Cheap.Warns({ quality = 1, value = 10001 }))
		end)

		it("sells only while a merchant is open", function()
			local used
			env.C_Container.UseContainerItem = function(bag, slot) used = { bag, slot } end
			local it = Cheap.Scan()[1]
			assert.is_false(Cheap.Sell(it))
			assert.is_nil(used)
		end)
	end)
	it("window helpers: badge per source, sort by worth, name or amount, free slots", function()
		assert.equal("Vendor", (Cheap.Badge({ source = "vendor" })))
		assert.equal("Market", (Cheap.Badge({ source = "market" })))
		assert.equal("Disenchant", (Cheap.Badge({ source = "de" })))
		assert.equal("Soulbound", (Cheap.Badge({ bound = true })))
		assert.is_nil(Cheap.Badge({}))
		local list = { { id = 1, name = "B", value = 30, count = 1 }, { id = 2, name = "A", value = 10, count = 5 }, { id = 3, name = "C", count = 2 } }
		local function ids() local o = {} for i, it in ipairs(list) do o[i] = it.id end return o end
		Cheap.view.key, Cheap.view.desc = "value", false
		Cheap.Sorted(list)
		assert.same({ 2, 1, 3 }, ids())
		Cheap.view.key = "name"
		Cheap.Sorted(list)
		assert.same({ 2, 1, 3 }, ids())
		Cheap.view.key, Cheap.view.desc = "count", true
		Cheap.Sorted(list)
		assert.same({ 2, 3, 1 }, ids())
		Cheap.view.key, Cheap.view.desc = "value", false
		put(0, 1, { id = 100 })
		env.C_Container.GetContainerNumFreeSlots = function(bag) return bags[bag] and 3 or 0 end
		local free, total = Cheap.Slots()
		assert.equal(3, free)
		assert.equal(4, total)
		local cols = Cheap.Columns(640)
		assert.is_true(cols.name[2] < cols.qty[1])
		assert.is_true(cols.as[2] <= cols.buttons[1])
	end)
end)
