local wow = require("tests.helpers.wow")

-- Shift + left-click on an item searches it on the Buy side (2.0.2).
describe("Shift-click search", function()
	local ns, hook, shown, shift, mouse, focus, chat, items, terms

	before_each(function()
		hook, shown, shift, mouse, focus, chat, items, terms = nil, true, true, "LeftButton", nil, nil, {}, {}
		ns = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua" }, function(e)
			e.HandleModifiedItemClick = function() end
			e.hooksecurefunc = function(a, b) if a == "HandleModifiedItemClick" then hook = b end end
			e.IsShiftKeyDown = function() return shift end
			e.GetMouseButtonClicked = function() return mouse end
			e.GetCurrentKeyBoardFocus = function() return focus end
			e.ChatEdit_GetActiveWindow = function() return chat end
			e.ChatFrameUtil = false
		end)
		ns.ahOpen = true
		ns.ui = { IsVisible = function() return shown end }
		ns.BuySearchItem = function(id) items[#items + 1] = id end
		ns.BuySearchTerm = function(term, f) terms[#terms + 1] = { term, f.exact } end
	end)

	local function Link(id, suffix, name)
		return ("|cff1eff00|Hitem:%d::::::%s:|h[%s]|h|r"):format(id, suffix or "", name or "Linen Cloth")
	end

	it("hooks the game's modified item click and searches the item", function()
		assert.is_function(hook)
		hook(Link(2589))
		assert.same({ 2589 }, items)
		assert.is_true(ns.ShiftSearch(2592))
		assert.same({ 2589, 2592 }, items)
	end)

	it("searches a random suffix item by its full name", function()
		hook(Link(15248, 604, "Sword of the Monkey"))
		assert.same({}, items)
		assert.same({ { "Sword of the Monkey", true } }, terms)
	end)

	it("leaves the click alone without shift, on a right-click, in an edit box, or when not on screen", function()
		shift = false
		assert.is_false(ns.ShiftSearch(2589))
		shift, mouse = true, "RightButton"
		assert.is_false(ns.ShiftSearch(2589))
		mouse, focus = "LeftButton", {}
		assert.is_false(ns.ShiftSearch(2589))
		focus, chat = nil, {}
		assert.is_false(ns.ShiftSearch(2589))
		chat, shown = nil, false
		assert.is_false(ns.ShiftSearch(2589))
		shown, ns.ahOpen = true, false
		assert.is_false(ns.ShiftSearch(2589))
		assert.same({}, items)
	end)
end)
