local wow = require("tests.helpers.wow")

-- Sell side and window fixes of the audit (Dec 26).
describe("audit: Sell side", function()
	local ns, env, db, timers, owned

	before_each(function()
		timers, owned = {}, {}
		ns, env = wow.Load("VendorFloor",
			{ "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua", "Auctions.lua",
				"AuctionsSum.lua", "Lists.lua" },
			function(e)
				e.VendorFloorDB = {}
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
				rawset(e.Enum, "AuctionStatus", { Active = 0, Sold = 1 })
				e.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
			end)
		ns.test.Init()
		db = ns.db
		ns.ahOpen = true
		env.items[7000] = { name = "Silk Cloth", quality = 1, sell = 150, stack = 200 }
		env.items[7002] = { name = "Bronze Sword", quality = 2, sell = 900, stack = 1, classID = 2 }
	end)

	it("forgets a post the auction house warned about and you did not confirm", function()
		env.C_Item.GetItemName = function() return "Silk Cloth" end
		ns.salesTest.OnPost({ id = 7000 }, 10, 5, 1, true)
		assert.equal(1, #db.open)
		ns.PostNotSent(7000)
		assert.equal(0, #db.open)
		assert.same({ 0, 0 }, { db.sales[7000].posts, db.sales[7000].units })
		assert.equal(0, db.sellHist[7000].posted)
		assert.equal(0, #db.sellHist[7000].log)
	end)

	it("counts an auction mail for one sale only, however often the inbox is read", function()
		local now = os.time()
		env.time = function() return now end
		local a = { auctionID = 1, name = "Silk Cloth", qty = 5, amount = 500, seen = now - 3700 }
		local b = { auctionID = 2, name = "Silk Cloth", qty = 5, amount = 500, seen = now - 600 }
		ns.SoldRecord(a, now)
		ns.SoldRecord(b, now)
		local mail = { { name = "Silk Cloth", count = 5, arrived = now - 100 } }
		assert.equal(1, ns.SoldFromMail(mail, now))
		assert.equal(0, ns.SoldFromMail(mail, now + 1))
		assert.truthy(ns.SoldDue(b, now))
		-- the second mail beside the first
		mail[2] = { name = "Silk Cloth", count = 5, arrived = now + 3000 }
		assert.equal(1, ns.SoldFromMail(mail, now + 3001))
	end)

	it("checks a variant whose key names no suffix against its own name only", function()
		local AH = env.C_AuctionHouse
		local function Link(name) return "|cff1eff00|Hitem:7002|h[" .. name .. "]|h|r" end
		local key = { itemID = 7002, itemLevel = 20, itemSuffix = 0, battlePetSpeciesID = 0 }
		rawset(AH, "GetNumOwnedAuctions", function() return #owned end)
		rawset(AH, "GetOwnedAuctionInfo", function(i) return owned[i] end)
		rawset(AH, "SendSearchQuery", function() end)
		rawset(AH, "IsThrottledMessageSystemReady", function() return true end)
		owned[1] = { auctionID = 1, itemKey = key, quantity = 1, buyoutAmount = 50000, status = 0,
			itemLink = Link("Bronze Sword of the Bear"), timeLeftSeconds = 20000 }
		ns.SetSellPage("auctions")
		ns.ownTest.ReadNow()
		assert.is_true(ns.OwnCheck())
		local others = { { itemKey = key, itemLink = Link("Bronze Sword of the Owl"), buyoutAmount = 1000, quantity = 1, auctionID = 8 },
			{ itemKey = key, itemLink = Link("Bronze Sword of the Bear"), buyoutAmount = 60000, quantity = 1, auctionID = 9 } }
		rawset(AH, "GetNumItemSearchResults", function() return #others end)
		rawset(AH, "GetItemSearchResultInfo", function(_, i) return others[i] end)
		ns.ownTest.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", key)
		local state, low = ns.OwnState(ns.own.rows[1])
		assert.same({ "lowest", 60000 }, { state, low })
	end)

	it("keeps the post waiting while the warning is asked", function()
		rawset(env.C_Container, "GetContainerNumSlots", function(bag) return bag == 0 and 1 or 0 end)
		rawset(env.C_Container, "GetContainerItemInfo", function()
			return { itemID = 7000, stackCount = 10, hyperlink = "|Hitem:7000|h[Silk Cloth]|h", iconFileID = 1 }
		end)
		ns.SellScan()
		local row = ns.sell.rows[1]
		ns.sell.lows[row.key] = { low = 4500 }
		local asked
		env.LibStub = function() return { Confirm = function(_, _, o) asked = o end } end
		assert.is_true(ns.SellPost(row))
		ns.sellTest.OnEvent(nil, "AUCTION_HOUSE_POST_WARNING")
		for _, fn in ipairs(timers) do fn() end
		assert.truthy(ns.sell.posting)
		asked.onCancel()
		assert.is_nil(ns.sell.posting)
	end)

	it("asks for an item's data for a list window and fills it again", function()
		local requested = {}
		env.C_Item.RequestLoadItemDataByID = function(id) requested[#requested + 1] = id end
		db.style = "blizzard" -- the game's frame: the mock has no settings library
		-- frames that keep their fields and texts (the helper's stub drops every write)
		local made = {}
		local function Frame()
			local f = setmetatable({}, { __index = function(_, k)
				if k == "CreateFontString" or k == "CreateTexture" then return Frame end
				if k == "SetText" then return function(self, t) rawset(self, "value", t) end end
				if k == "IsShown" then return function(self) return rawget(self, "shown") == true end end
				if k == "Show" then return function(self) rawset(self, "shown", true) end end
				if k == "Hide" then return function(self) rawset(self, "shown", false) end end
				if k == "SetShown" then return function(self, v) rawset(self, "shown", v and true or false) end end
				return wow.stub
			end })
			made[#made + 1] = f
			return f
		end
		env.CreateFrame = Frame
		local function Shows(text)
			for _, f in ipairs(made) do if rawget(f, "value") == text then return true end end
			return false
		end
		db.sellHidden = { [12363] = true }
		ns.ToggleSellHidden()
		assert.same({ 12363 }, requested)
		assert.is_true(Shows("Loading…"))
		local before = #timers
		env.items[12363] = { name = "Arcane Crystal", quality = 2, sell = 1000 }
		ns.listsTest.Arrived(12363, true)
		assert.equal(before + 1, #timers)
		timers[#timers]()
		assert.is_true(Shows(select(2, env.GetItemInfo(12363))))
	end)
end)
