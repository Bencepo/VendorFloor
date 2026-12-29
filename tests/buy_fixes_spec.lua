local wow = require("tests.helpers.wow")

describe("Buy side: purchases and tooltips", function()
	local ns, env, S, calls

	before_each(function()
		calls = { cancel = 0, confirm = {}, said = {} }
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB, e.VendorFloorCharDB = false, {}
			e.GetMoney = function() return 1e9 end
		end)
		ns.test.Init()
		S = ns.shop
		ns.ahOpen = true
		ns.RefreshWindow = function() end
		env.C_AuctionHouse.StartCommoditiesPurchase = function() end
		env.C_AuctionHouse.CancelCommoditiesPurchase = function() calls.cancel = calls.cancel + 1 end
		env.C_AuctionHouse.ConfirmCommoditiesPurchase = function(id, qty) calls.confirm[#calls.confirm + 1] = { id, qty } end
		S.sel = { id = 1, name = "Runecloth", key = { itemID = 1 }, commodity = true }
		S.listings = { { unit = 100, qty = 50, own = 0 } }
		S.qty = 2
	end)

	it("an amount changed while the price is under way lets that price go", function()
		S.Action()
		assert.equal("quoting", S.buying)
		S.SetQty(9)
		assert.equal(1, calls.cancel)
		assert.is_nil(S.buying)
		S.events.COMMODITY_PRICE_UPDATED(100, 200)
		assert.is_nil(S.buying)
	end)

	it("a purchase is reported with what was confirmed, not with what is picked when it arrives", function()
		local bought, opened = {}, 0
		ns.OnShopBought = function(id, qty) bought = { id, qty } end
		S.Action()
		S.events.COMMODITY_PRICE_UPDATED(100, 200)
		S.Action()
		assert.same({ { 1, 2 } }, calls.confirm)
		S.sel = { id = 2, name = "Silk", key = { itemID = 2 }, commodity = true }
		S.qty = 7
		S.Open = function() opened = opened + 1 end
		S.events.COMMODITY_PURCHASE_SUCCEEDED()
		assert.same({ 1, 2 }, bought)
		assert.equal(0, opened)
	end)

	it("a hidden frame takes its tooltip along, and a row off screen gets none", function()
		local owner, hidden = nil, 0
		env.GameTooltip = { GetOwner = function() return owner end, Hide = function() hidden = hidden + 1 end,
			IsShown = function() return false end }
		local hooks = {}
		local f = { HookScript = function(_, k, fn) hooks[k] = fn end }
		ns.TipGone(f)
		hooks.OnHide(f)
		assert.equal(0, hidden)
		owner = f
		hooks.OnHide(f)
		assert.equal(1, hidden)
		local entered = 0
		local row = { IsShown = function() return true end, IsVisible = function() return false end,
			IsMouseOver = function() return true end, GetScript = function() return function() entered = entered + 1 end end }
		owner = nil
		ns.Rehover({ row })
		assert.equal(0, entered)
	end)
end)
