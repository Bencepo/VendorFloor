local wow = require("tests.helpers.wow")

-- Ben: names on the Sell tab came very slowly; a searched row ready to post is marked.
describe("sell names and ready rows", function()
	local ns, env, S, bags, requests, timers, redraws

	local function Item(id, name)
		env.items[id] = { name = name, sell = 100, classID = 2, subclassID = 7, equipLoc = "INVTYPE_WEAPON", minLevel = 8 }
	end
	local function Fire()
		local t = timers
		timers = {}
		for _, f in ipairs(t) do f() end
	end

	before_each(function()
		bags, requests, timers, redraws = {}, {}, {}, 0
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua",
			"SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			e.C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end,
				GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
			}
		end)
		env.C_Item.RequestLoadItemDataByID = function(id) requests[#requests + 1] = id end
		env.C_Timer = { After = function(_, f) timers[#timers + 1] = f end,
			NewTicker = function() return { Cancel = function() end } end }
		ns.test.Init()
		S = ns.sell
		ns.db.tab = "sell"
		ns.RefreshWindow = function() redraws = redraws + 1; ns.SellScan() end
		for slot, id in ipairs({ 901, 902 }) do
			bags[slot] = { itemID = id, stackCount = 1, iconFileID = 1,
				hyperlink = "|cff1eff00|Hitem:" .. id .. "::::::::|h[]|h|r" }
		end
		timers = {}
	end)

	it("asks for each item once and redraws once after the data arrives", function()
		ns.SellScan()
		ns.SellScan()
		assert.same({ 901, 902 }, requests)
		assert.is_true(ns.SellNamesWaiting())
		Item(901, "Axe")
		Item(902, "Bow")
		ns.sellTest.OnEvent(nil, "ITEM_DATA_LOAD_RESULT", 901)
		ns.sellTest.OnEvent(nil, "GET_ITEM_INFO_RECEIVED", 902)
		ns.sellTest.OnEvent(nil, "GET_ITEM_INFO_RECEIVED", 555)
		assert.equal(1, #timers)
		Fire()
		assert.equal(1, redraws)
		assert.equal("Axe", S.rows[1].name)
		-- the bag link still without a name: the row's name is shown
		assert.equal("Axe", (ns.SellColumns(S.rows[1])))
	end)

	it("marks only searched rows with an auction house price", function()
		Item(901, "Axe")
		ns.SellScan()
		local row = S.rows[1]
		row.plan = { price = 500, rule = "low" }
		assert.is_false(ns.SellReady(row))
		S.lows[row.key] = {}
		assert.is_true(ns.SellReady(row))
		row.plan.vendor = "market"
		assert.is_false(ns.SellReady(row))
		row.plan.vendor, row.plan.hold = nil, true
		assert.is_false(ns.SellReady(row))

		local shown
		local nothing = function() end
		local tex = setmetatable({ SetShown = function(_, v) shown = v end }, { __index = function() return nothing end })
		local fake = { CreateTexture = function() return tex end }
		ns.C = ns.C or { gold = { 1, 0.8, 0 } }
		row.plan.hold = nil
		ns.SellPriceNote = nothing
		local text = setmetatable({}, { __index = function() return nothing end })
		fake.name, fake.price = text, text
		ns.DecorateRow(fake, row)
		assert.is_true(shown)
		row.plan.hold = true
		ns.DecorateRow(fake, row)
		assert.is_false(shown)
	end)

	it("loads unknown reference items a few at a time, after the listed rows", function()
		Item(901, "Axe")
		ns.SellScan()
		env.C_Item.IsItemDataCachedByID = function(id) return id == 901 end
		ns.db.lows = {}
		for id = 1001, 1050 do
			Item(id, "Ref " .. id)
			ns.db.lows[id .. ":8:0:0"] = { 500, os.time() }
		end
		requests, timers = {}, {}
		ns.Groups.Forget()
		ns.Groups.Substitutes({ id = 901, level = 8 }, 4)
		assert.equal(0, #requests)
		-- 902 still loads: nothing else is asked
		Fire()
		assert.equal(0, #requests)
		env.now = 10
		Fire()
		assert.equal(20, #requests)
		Fire()
		Fire()
		assert.equal(50, #requests)
		assert.equal(0, #timers)
	end)

	it("keeps the percent below the group price between 0 and 90", function()
		ns.Groups.SetBelow("99")
		assert.equal(90, ns.Groups.Below())
		assert.equal(90, ns.Groups.Below({ pct = 95 }))
		ns.Groups.SetBelow("5")
		assert.equal(12, ns.Groups.Below({ pct = "12.7" }))
		assert.equal(5, ns.Groups.Below({ pct = 3 })) -- the higher one counts
	end)
end)
