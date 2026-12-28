local wow = require("tests.helpers.wow")

-- Follow-up to the review in issue #68.
describe("crafting tab status line (#68)", function()
	it("names recipes without prices only when their number changes", function()
		local ns = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
		end)
		ns.test.Init()
		local miss = 3
		ns.CraftResults = function() return {}, miss end
		ns.ui = wow.stub
		ns.db.tab = "craft"
		ns.Refresh()
		assert.matches("^3 recipes have no prices yet", ns.statusText)
		ns.SetStatus("Scan stopped.")
		ns.Refresh()
		assert.equal("Scan stopped.", ns.statusText)
		miss = 4
		ns.Refresh()
		assert.matches("^4 recipes have no prices yet", ns.statusText)
		-- the line belongs to the crafting tab and leaves with it
		ns.db.tab = "wish"
		ns.Refresh()
		assert.equal("", ns.statusText)
		ns.db.tab = "craft"
		ns.Refresh()
		assert.matches("^4 recipes have no prices yet", ns.statusText)
	end)
end)

describe("one character key for recipes and the price check (#68)", function()
	it("finds the saved recipes while the realm name is empty", function()
		local realm = "Forever"
		local ns = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			e.UnitName = function() return "Bencepo" end
			e.GetRealmName = function() return realm end
		end)
		ns.test.Init()
		ns.test.handlers.AUCTION_HOUSE_SHOW()
		assert.equal("Bencepo-Forever", ns.CharKey())
		ns.db.recipes = { ["Bencepo-Forever"] = { Alchemy = { list = { { out = 118, r = { { 2447, 1 } } } } } } }
		realm = "" -- as on Forever right after login
		assert.equal("Bencepo-Forever", ns.CharKey())
		assert.is_true(ns.StartCraftScan())
		assert.equal(2, #ns.craft.list)
	end)

	it("the price check looks up only what no scan of the last half hour priced; a second click all", function()
		local ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e) e.VendorFloorDB = {} end)
		ns.test.Init()
		ns.ahOpen = true
		env.C_AuctionHouse.SendSearchQuery = function() end
		ns.db.recipes = { [ns.CharKey()] = { Alchemy = { list = { { out = 118, r = { { 2447, 1 }, { 765, 1 } } } } } } }
		local now = env.time()
		ns.db.buyNow = { [118] = { 100, now - 60 }, [2447] = { 5, now - 3600 } }
		env.now = 100
		assert.is_true(ns.StartCraftScan())
		assert.same({ 2447, 765 }, ns.craft.list)
		ns.StopCraftScan()
		ns.db.lastFull = now - 60 -- the full scan saw everything on sale
		assert.is_false(ns.StartCraftScan())
		assert.truthy(ns.craftDirty)
		env.now = 103
		assert.is_true(ns.StartCraftScan())
		assert.equal(3, #ns.craft.list)
		ns.StopCraftScan()
		ns.db.loop, env.now = true, 104
		assert.is_false(ns.StartCraftScan())
		assert.is_false(ns.StartCraftScan())
	end)
end)

describe("own auctions by the posted item's name (#68)", function()
	it("records a post with the suffix and before the item data is cached", function()
		local ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Sales.lua" }, function(e)
			e.VendorFloorDB = {}
		end)
		ns.test.Init()
		env.C_Item.GetItemName = function(loc) return loc.name end
		ns.salesTest.OnPost({ id = 4000, name = "Bracers of the Bear" }, 1, 5000) -- 4000: not cached
		local open = ns.db.open[#ns.db.open]
		assert.equal(4000, open.id)
		assert.equal("Bracers of the Bear", open.name)
	end)
end)

describe("full scan auction counts (#68)", function()
	it("keeps the count of a commodity auction above one stack, one unit for items that do not stack", function()
		local auctions = {
			{ 8000, 200, 1000 }, -- 200 dust for 1000: 5 each, although a stack holds 20
			{ 8001, 3, 900 }, -- an item that does not stack: one per auction
		}
		local ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			local clock = 0
			e.debugprofilestop = function() clock = clock + 1; return clock end
			e.C_AuctionHouse = {
				MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
				ReplicateItems = function() end,
				GetNumReplicateItems = function() return #auctions end,
				IsThrottledMessageSystemReady = function() return true end,
				GetReplicateItemLink = function() return nil end,
				GetReplicateItemInfo = function(i)
					local a = auctions[i + 1]
					return nil, nil, a[2], 1, true, 1, 0, 0, 0, a[3], 0, false, nil, "Seller", nil, 0, a[1], true
				end,
			}
		end)
		env.items[8000] = { name = "Dust", sell = 1, stack = 20, equipLoc = "" }
		env.items[8001] = { name = "Ring", sell = 1, stack = 1, equipLoc = "" }
		local T = ns.test
		T.Init()
		T.handlers.AUCTION_HOUSE_SHOW()
		T.StartFull()
		T.handlers.REPLICATE_ITEM_LIST_UPDATE()
		local full = T.Full()
		for _ = 1, 10 do
			if full.phase == "loading" or full.phase == "finishing" then break end
			env.now = env.now + 3
			T.FullTick(env.now)
		end
		local got = {}
		for _, it in pairs(full.items) do got[it.id] = it.a[1] end
		assert.same({ 5, 200 }, { got[8000][1], got[8000][2] })
		assert.same({ 900, 1 }, { got[8001][1], got[8001][2] })
	end)
end)

describe("disenchant basket after a /reload in combat (#68)", function()
	it("makes its secure button only once combat is over", function()
		local combat, made, onEvent = true, 0, nil
		local function Frame(_, name)
			if name == "VendorFloorBasketFrame" then made = made + 1 end
			return setmetatable({}, { __index = function(_, k)
				if k == "SetScript" then
					return function(_, script, fn) if script == "OnEvent" then onEvent = fn end end
				end
				return function() return wow.stub end
			end })
		end
		local ns = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Basket.lua" }, function(e)
			e.VendorFloorDB = {}
			e.InCombatLockdown = function() return combat end
			e.CreateFrame = Frame
		end)
		local basketEvent = onEvent -- Basket.lua is loaded last
		ns.test.Init()
		onEvent = basketEvent
		onEvent(nil, "PLAYER_LOGIN")
		assert.equal(0, made)
		onEvent(nil, "BAG_UPDATE_DELAYED")
		assert.equal(0, made)
		combat = false
		onEvent(nil, "PLAYER_REGEN_ENABLED")
		assert.equal(1, made)
	end)
end)

describe("refused items in the full scan", function()
	it("drops Blinding Powder although its first auction lay above the sell price", function()
		local auctions = {
			{ 5530, 1, 200 }, -- above the sell price: no refusal check here before the fix
			{ 5530, 20, 2000 }, -- 1s each, below the sell price of 1s 25c
		}
		local ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			local clock = 0
			e.debugprofilestop = function() clock = clock + 1; return clock end
			e.C_AuctionHouse = {
				MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
				ReplicateItems = function() end,
				GetNumReplicateItems = function() return #auctions end,
				IsThrottledMessageSystemReady = function() return true end,
				GetReplicateItemLink = function() return nil end,
				GetReplicateItemInfo = function(i)
					local a = auctions[i + 1]
					return nil, nil, a[2], 1, true, 1, 0, 0, 0, a[3], 0, false, nil, "Seller", nil, 0, a[1], true
				end,
			}
		end)
		env.items[5530] = { name = "Blinding Powder", sell = 125, stack = 20, equipLoc = "" }
		local T = ns.test
		T.Init()
		T.handlers.AUCTION_HOUSE_SHOW()
		T.StartFull()
		T.handlers.REPLICATE_ITEM_LIST_UPDATE()
		local full = T.Full()
		for _ = 1, 10 do
			if full.phase == "loading" or full.phase == "finishing" then break end
			env.now = env.now + 3
			T.FullTick(env.now)
		end
		local it
		for _, x in pairs(full.items) do if x.id == 5530 then it = x end end
		assert.equal(2, #it.a)
		assert.equal(0, it.vendor)
	end)

	it("does not restore a saved Blinding Powder find", function()
		local ns = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
		end)
		ns.test.Init()
		ns.db.lastFinds = { at = os.time(), list = { { k = "5530:34:0:0", id = 5530, mode = "vendor", vendor = 125,
			price = 115, count = 20, profit = 200, name = "Blinding Powder" },
			{ k = "8000:0:0:0", id = 8000, mode = "vendor", vendor = 10, price = 5, count = 20, profit = 100, name = "Dust" } } }
		ns.test.handlers.AUCTION_HOUSE_SHOW()
		local n = 0
		for _, d in ipairs(ns.test.Deals()) do
			n = n + 1
			assert.is_not.equal(5530, d.id)
		end
		assert.equal(1, n)
	end)
end)

