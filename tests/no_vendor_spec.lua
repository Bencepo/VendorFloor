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

	it("remembers items a merchant refused", function()
		load(nil)
		assert.equal(900, (ns.VendorPrice(7001)))
		db.noVendor[7001] = true
		assert.equal(0, (ns.VendorPrice(7001)))
		assert.equal(0, (ns.VendorPrice("|cff1eff00|Hitem:7001::::::::|h[Odd Trinket]|h|r")))
	end)
end)
