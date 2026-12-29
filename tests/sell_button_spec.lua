local wow = require("tests.helpers.wow")

-- The steps with the sell button at merchants can be switched off in the settings.
describe("sell button at merchants", function()
	local ns, env, fire, made, bags

	local function Frame()
		local f = { shown = true, scripts = {} }
		return setmetatable(f, { __index = function(_, k)
			if k == "SetShown" then return function(_, on) f.shown = on and true or false end end
			if k == "Show" then return function() f.shown = true end end
			if k == "Hide" then return function() f.shown = false end end
			if k == "IsShown" then return function() return f.shown end end
			if k == "SetScript" then return function(_, name, fn) f.scripts[name] = fn end end
			return function() return wow.stub end
		end })
	end

	before_each(function()
		made, bags = {}, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Trade.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = { BagIndex = { ReagentBag = 5 } }
			e.CreateFrame = function() local f = Frame(); made[#made + 1] = f; return f end
			e.MerchantFrame = Frame()
			e.hooksecurefunc = function(t, name, hook)
				if type(t) ~= "table" then return end
				local orig = t[name]
				t[name] = function(...) local r = orig(...); hook(...); return r end
			end
			e.C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end,
				GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
				UseContainerItem = function() end,
				PickupContainerItem = function() end,
			}
		end)
		ns.FlatButton = nil
		local events = made[#made] -- Trade.lua's event frame is the last one created
		fire = function(event) events.scripts.OnEvent(events, event) end
		ns.db = { bought = { [7000] = { units = 2, cost = 600 } } }
		env.items[7000] = { name = "Plain Cloth", sell = 500 }
		bags[1] = { itemID = 7000, stackCount = 2 }
		ns.SetDB(ns.db)
		-- the panel itself is DayBar.lua's (tests/snipe_spec.lua)
		ns.DayBar = { Merchant = function()
			local p = Frame()
			p.Update = function(self, units, sold) self.shown = self.on and (units > 0 or sold > 0) or false end
			return p
		end }
	end)

	it("a purchase of the Buy side handed to the merchant leaves its books, bought back it returns", function()
		local lots, out, back = { [7000] = true }, 0, 0
		ns.HistoryKey = function(id) return id end
		ns.Paid = {
			Keeps = function() return false end,
			InBags = function() return { [7000] = 2 } end,
			Out = function(key, n) out = out + n return lots[key] and { units = n, cost = 100 * n } end,
			Back = function(_, gone, n) back = back + n gone.units = gone.units - n end,
		}
		fire("MERCHANT_SHOW")
		bags[2], bags[1] = bags[1], nil -- moved, not sold
		fire("BAG_UPDATE_DELAYED")
		assert.equal(0, out)
		env.C_Container.UseContainerItem(0, 2)
		bags[2] = nil
		fire("BAG_UPDATE_DELAYED")
		assert.equal(2, out)
		bags[1] = { itemID = 7000, stackCount = 2 }
		fire("BAG_UPDATE_DELAYED")
		assert.equal(2, back)
		fire("BAG_UPDATE_DELAYED")
		assert.same({ 2, 2 }, { out, back })
	end)

	it("shows by default, also for settings saved before the option existed", function()
		fire("MERCHANT_SHOW")
		assert.is_true(ns.tradeTest.SellButton():IsShown())
		fire("MERCHANT_CLOSED")
		assert.is_false(ns.tradeTest.SellButton():IsShown())
	end)

	it("stays away with nothing to sell, and until the merchant closes after a sale", function()
		bags[1] = nil
		fire("MERCHANT_SHOW")
		assert.is_false(ns.tradeTest.SellButton():IsShown())
		fire("MERCHANT_CLOSED")
		bags[1] = { itemID = 7000, stackCount = 2 }
		fire("MERCHANT_SHOW")
		assert.is_true(ns.tradeTest.SellButton():IsShown())
		env.C_Container.UseContainerItem(0, 1)
		bags[1] = nil
		fire("BAG_UPDATE_DELAYED")
		assert.is_true(ns.tradeTest.SellButton():IsShown())
		fire("MERCHANT_CLOSED")
		fire("MERCHANT_SHOW")
		assert.is_false(ns.tradeTest.SellButton():IsShown())
	end)

	it("stays away while switched off", function()
		ns.db.sellButton = false
		fire("MERCHANT_SHOW")
		assert.is_nil(ns.tradeTest.SellButton())
	end)

	it("follows the setting while a merchant is open, and only then", function()
		ns.SetSellButton(true)
		assert.is_nil(ns.tradeTest.SellButton())
		fire("MERCHANT_SHOW")
		ns.SetSellButton(false)
		assert.is_false(ns.tradeTest.SellButton():IsShown())
		ns.SetSellButton(true)
		assert.is_true(ns.tradeTest.SellButton():IsShown())
	end)

	it("still counts sales while switched off", function()
		env.items[7000] = { name = "Plain Cloth", sell = 500 }
		ns.db.sellButton = false
		ns.db.bought[7000] = { units = 2, cost = 600 }
		bags[1] = { itemID = 7000, stackCount = 2 }
		local sale
		ns.RecordSale = function(...) sale = { ... } end
		fire("MERCHANT_SHOW")
		env.C_Container.UseContainerItem(0, 1)
		bags[1] = nil
		fire("BAG_UPDATE_DELAYED")
		assert.same({ 7000, 2, 1000 }, sale)
	end)
end)

describe("merchant sales in the ledger (#68)", function()
	local ns, env, fire, bags

	before_each(function()
		bags = {}
		local made = {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Trade.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = { BagIndex = { ReagentBag = 5 } }
			e.ERR_VENDOR_NOT_INTERESTED = "The merchant doesn't want that item."
			e.CreateFrame = function()
				local f = { scripts = {} }
				setmetatable(f, { __index = function(_, k)
					if k == "SetScript" then return function(_, name, fn) f.scripts[name] = fn end end
					return function() return wow.stub end
				end })
				made[#made + 1] = f
				return f
			end
			e.hooksecurefunc = function(t, name, hook)
				if type(t) ~= "table" then return end
				local orig = t[name]
				t[name] = function(...) local r = orig(...); hook(...); return r end
			end
			e.C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end,
				GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
				UseContainerItem = function() end,
				PickupContainerItem = function() end,
			}
		end)
		ns.FlatButton = nil
		local events = made[#made]
		fire = function(event, msg) events.scripts.OnEvent(events, event, nil, msg) end
		ns.test.Init()
		env.items[7000] = { name = "Plain Cloth", sell = 500 }
		env.items[7001] = { name = "Odd Trinket", sell = 900 }
	end)

	it("books income only for the units bought, like their cost", function()
		ns.RecordBuy(7000, 5, 1000, 2500)
		ns.RecordSale(7000, 20, 10000) -- the 5 bought and 15 of your own in one stack
		assert.equal(2500, ns.db.total.sold)
		assert.equal(1000, ns.db.total.soldCost)
		assert.is_nil(ns.db.bought[7000])
	end)

	it("learns a refusal when one item was handed over", function()
		bags[1] = { itemID = 7001, stackCount = 1 }
		fire("MERCHANT_SHOW")
		env.C_Container.UseContainerItem(0, 1)
		fire("UI_ERROR_MESSAGE", env.ERR_VENDOR_NOT_INTERESTED)
		assert.is_true(ns.db.noVendor[7001])
	end)

	it("learns nothing when several items were handed over in the same frame", function()
		bags[1] = { itemID = 7000, stackCount = 1 }
		bags[2] = { itemID = 7001, stackCount = 1 }
		fire("MERCHANT_SHOW")
		env.C_Container.UseContainerItem(0, 1)
		env.C_Container.UseContainerItem(0, 2)
		fire("UI_ERROR_MESSAGE", env.ERR_VENDOR_NOT_INTERESTED)
		assert.is_nil(ns.db.noVendor and ns.db.noVendor[7000])
		assert.is_nil(ns.db.noVendor and ns.db.noVendor[7001])
	end)
end)
