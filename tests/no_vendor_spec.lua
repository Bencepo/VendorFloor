local wow = require("tests.helpers.wow")

-- Items merchants refuse although the game reports a sell price (#56).
describe("items merchants refuse", function()
	local ns, env, db

	local function load(tooltipText)
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			e.ITEM_UNSELLABLE = "No sell price"
			e.C_TooltipInfo = { GetItemByID = function(id)
				if id == 7001 and tooltipText then return { lines = { { leftText = "Odd Trinket" }, { leftText = tooltipText } } } end
				return { lines = { { leftText = "Item" } } }
			end }
		end)
		ns.test.Init()
		db = ns.db
		env.items[7000] = { name = "Plain Cloth", sell = 500 }
		env.items[7001] = { name = "Odd Trinket", sell = 900 }
	end

	it("keeps the sell price of normal items", function()
		load("No sell price")
		assert.equal(500, (ns.VendorPrice(7000)))
		assert.is_false(ns.NoVendor(7000))
	end)

	it("treats an item whose tooltip says No sell price as worth nothing to a merchant", function()
		load("No sell price")
		assert.is_true(ns.NoVendor(7001))
		assert.equal(0, (ns.VendorPrice(7001)))
		assert.is_false(ns.Worth(ns.VendorPrice(7001), 100))
	end)

	it("reads no tooltip for a browse price at or above the sell price", function()
		load("No sell price")
		local reads = 0
		local get = env.C_TooltipInfo.GetItemByID
		env.C_TooltipInfo.GetItemByID = function(id) reads = reads + 1 return get(id) end
		assert.equal(900, (ns.VendorPrice(7001, 900))) -- not a vendor find at this price anyway
		assert.equal(900, (ns.VendorPrice(7001, 5000)))
		assert.equal(0, reads)
		assert.equal(0, (ns.VendorPrice(7001, 899))) -- below it: the tooltip decides
		assert.equal(1, reads)
	end)

	it("remembers items a merchant refused", function()
		load(nil)
		assert.equal(900, (ns.VendorPrice(7001)))
		db.noVendor[7001] = true
		assert.equal(0, (ns.VendorPrice(7001)))
		assert.equal(0, (ns.VendorPrice("|cff1eff00|Hitem:7001::::::::|h[Odd Trinket]|h|r")))
	end)
end)

-- #65: refused items known in advance and shared between players.
describe("refused items known in advance and shared", function()
	local ns, env, db

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Trade.lua", "Export.lua", "Community.lua", "Comm.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			e.GetRealmName = function() return "" end
			e.UnitFullName = function() return "Bencepo", "Balachnie" end
			e.UnitName = function() return "Bencepo" end
			e.GetCurrentRegionName = function() return "EU" end
			e.UnitFactionGroup = function() return "Horde" end
			e.Ambiguate = function(name) return (name:gsub("%-.*$", "")) end
			e.InCombatLockdown = function() return false end
			e.IsInInstance = function() return false end
			e.GetChannelName = function(name) return name == "VendorFloorHorde" and 5 or 0 end
			e.JoinTemporaryChannel = function() end
			e.C_ChatInfo = { RegisterAddonMessagePrefix = function() end, SendAddonMessage = function() return 0 end }
		end)
		ns.test.Init()
		db = ns.db
		ns.Comm.Reset()
		db.peerShare = true
		env.items[5530] = { name = "Blinding Powder", sell = 125, stack = 20 }
		env.items[7001] = { name = "Odd Trinket", sell = 900 }
	end)

	it("never lists Blinding Powder as a vendor find", function()
		assert.equal(0, (ns.VendorPrice(5530)))
	end)

	it("treats an item as refused once three other players report it", function()
		local B = ns.Comm.B36
		ns.Comm.OnMessage("1N " .. B(7001), "Ann-Balachnie")
		assert.equal(900, (ns.VendorPrice(7001)))
		ns.Comm.OnMessage("1N " .. B(7001), "Ann-Balachnie") -- the same player twice still counts once
		assert.equal(900, (ns.VendorPrice(7001)))
		ns.Comm.OnMessage("1N " .. B(7001), "Bob-Balachnie")
		assert.equal(900, (ns.VendorPrice(7001))) -- two are not enough (#68)
		ns.Comm.OnMessage("1N " .. B(7001), "Cat-Balachnie")
		assert.equal(0, (ns.VendorPrice(7001)))
	end)

	it("drops refused item IDs the game does not know (#68)", function()
		local B = ns.Comm.B36
		ns.Comm.OnMessage("1N " .. B(7001) .. " " .. B(424242), "Ann-Balachnie")
		local n = db.peers and select(2, next(db.peers)).n
		assert.is_table(n[7001])
		assert.is_nil(n[424242])
	end)

	it("takes at most 100 refused items new from one player a day (#68)", function()
		local B = ns.Comm.B36
		for id = 20001, 20120 do env.items[id] = { name = "Item " .. id, sell = 10 } end
		for first = 20001, 20120, 40 do
			local ids = {}
			for id = first, first + 39 do ids[#ids + 1] = B(id) end
			ns.Comm.OnMessage("1N " .. table.concat(ids, " "), "Ann-Balachnie")
		end
		local n, kept = select(2, next(db.peers)).n, 0
		for id = 20001, 20120 do if n[id] then kept = kept + 1 end end
		assert.equal(100, kept)
		-- the same items again still count (an honest player resends the same list)
		ns.Comm.OnMessage("1N " .. B(20001), "Ann-Balachnie")
		assert.is_table(n[20001])
		-- another player has a limit of their own
		ns.Comm.OnMessage("1N " .. B(20120), "Bob-Balachnie")
		assert.is_table(n[20120])
	end)

	it("leaves the Sell button to the merchant: shared refusals alone do not stop a sale (#68)", function()
		local B = ns.Comm.B36
		db.bought[7001] = { units = 2, cost = 100 }
		ns.Comm.OnMessage("1N " .. B(7001), "Ann-Balachnie")
		ns.Comm.OnMessage("1N " .. B(7001), "Bob-Balachnie")
		ns.Comm.OnMessage("1N " .. B(7001), "Cat-Balachnie")
		assert.equal(0, (ns.VendorPrice(7001))) -- no vendor find
		assert.equal(1800, select(2, ns.Unsold())) -- still sold at the merchant
		db.noVendor[7001] = true -- refused there: now it counts
		assert.equal(0, select(2, ns.Unsold()))
	end)

	it("ignores shared refusals while price sharing is off", function()
		local B = ns.Comm.B36
		ns.Comm.OnMessage("1N " .. B(7001), "Ann-Balachnie")
		ns.Comm.OnMessage("1N " .. B(7001), "Bob-Balachnie")
		ns.Comm.OnMessage("1N " .. B(7001), "Cat-Balachnie")
		assert.equal(0, (ns.VendorPrice(7001)))
		db.peerShare = false
		assert.equal(900, (ns.VendorPrice(7001)))
	end)

	it("sends an item a merchant refused and the own list with the finds", function()
		ns.CommNoVendor(7001)
		local q = ns.Comm.Queue()
		assert.equal("1N " .. ns.Comm.B36(7001), q[#q])
		db.noVendor[7001] = true
		db.noVendor[5530] = true
		ns.Comm.Reset()
		ns.Comm.QueueNoVendor()
		local found = false
		for _, m in ipairs(ns.Comm.Queue()) do
			if m == "1N " .. ns.Comm.B36(5530) .. " " .. ns.Comm.B36(7001) then found = true end
		end
		assert.is_true(found)
	end)
end)

-- #64: watchlist purchases and Market Flips count in the statistics.
describe("statistics of watchlist and Market Flips purchases", function()
	it("counts them apart in the total line", function()
		local ns = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Trade.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		ns.test.Init()
		ns.RecordBuy(7000, 5, 12000, 0, "wish")
		ns.RecordBuy(7000, 2, 3000, 0, "wish")
		ns.RecordBuy(7002, 1, 5000, 9000, "flips")
		assert.same({ buys = 2, spent = 15000 }, ns.db.wishtotal)
		local line = ns.TotalLine()
		assert.truthy(line:find("Watchlist: 2 buys", 1, true))
		assert.truthy(line:find("Market Flips: 1 buys", 1, true))
		assert.is_nil(ns.db.bought[7000]) -- still never offered to a merchant
	end)
end)
