local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- Ben's thirteenth round (Dec 25): the Ignored recipes button at the footer's right end, every
-- extra window in VendorFloor's chosen look, the search history as a Buy tab of its own, suggestions
-- in the Buy search box, and the disenchant value in the tooltip on every character.
describe("round 13 (Dec 25)", function()
	local ns, env, frames, db

	-- every file of the .toc with the real toolkit (as settings_window_spec.lua)
	local function Load(saved, setup)
		local files, inCore = {}, false
		for line in io.lines("VendorFloor.toc") do
			line = line:gsub("%s+$", ""):gsub("\\", "/")
			if line == "Core.lua" then inCore = true end
			if line:match("%.lua$") and (not inCore or line == "VendorFloor.lua") then files[#files + 1] = line end
			if line == "VendorFloor.lua" then inCore = false end
		end
		ns, env = wow.Load("VendorFloor", files, function(e)
			e.LibStub, e.strmatch = false, string.match
			frames = FrameMock(e)
			e.VendorFloorDB = saved or {}
			e.Enum = { BagIndex = { ReagentBag = 5 } }
			e.GetBindingKey = function() return nil end
			if setup then setup(e) end
		end)
		ns.test.Init()
		db = ns.db
	end

	local function UI() return env.LibStub("BencepoUI-1.0") end

	describe("extra windows in VendorFloor's look", function()
		it("take the chosen style: compact header with the logo, the style's colours", function()
			Load({ style = "slate" })
			ns.ToggleWishlist()
			local w = frames.VendorFloorWishlistFrame
			assert.truthy(w)
			assert.is_true(w.modern)
			assert.truthy(w.headTitle) -- BencepoUI's compact header: logo and name
			assert.equal("Watchlist", w.headTitle.text) -- "VendorFloor: " left out next to the logo
			-- the slate background (UI.lua STYLE_COLORS), not the game's frame
			assert.near(0.059, w.bgc[1], 0.001)
			assert.near(0.094, w.bgc[3], 0.001)
			-- the content moves under the taller header
			assert.equal(16, w.dy)
		end)

		it("every extra window is built the same way", function()
			Load({ style = "copper" })
			ns.ToggleIgnoreList()
			ns.ToggleSellHidden()
			ns.ToggleFlipSearch()
			ns.ShowCopy("VendorFloor: purchase log", "x")
			ns.ShowIgnoredRecipes()
			ns.ShowInfo("Statistics", { "a" })
			for _, name in ipairs({ "VendorFloorIgnoreFrame", "VendorFloorSellHiddenFrame", "VendorFloorFlipCheckFrame",
				"VendorFloorCopyFrame", "VendorFloorIgnoredRecipesFrame", "VendorFloorInfoFrame" }) do
				local w = frames[name]
				assert.truthy(w, name)
				assert.is_true(w.modern, name)
				assert.near(0.067, w.bgc[1], 0.001, name) -- copper background
			end
			assert.equal("Statistics", frames.VendorFloorInfoFrame.title:GetText())
		end)

		it("a change of the window look reaches an open extra window at once", function()
			Load({ style = "logo" })
			ns.ToggleWishlist()
			local w = frames.VendorFloorWishlistFrame
			local before = w.bgc[4]
			local look = UI():Look(db)
			look.opacity = 0.4
			UI():SetLook(look)
			assert.truthy(w.bgc[4] < before)
			assert.near(0.97 * 0.4, w.bgc[4], 0.01)
		end)

		it("the Blizzard style keeps the game's frame", function()
			Load({ style = "blizzard" })
			ns.ToggleWishlist()
			local w = frames.VendorFloorWishlistFrame
			assert.truthy(w)
			assert.is_nil(w.modern)
			assert.equal(0, w.dy)
		end)
	end)

	describe("the Ignored recipes button", function()
		it("sits above Share at the footer's right end, anchored to Share only", function()
			Load({})
			local share = env.CreateFrame("Button")
			local summary = env.CreateFrame("Frame")
			local sumPoints, bPoints = {}, {}
			summary.SetPoint = function(_, ...) sumPoints[#sumPoints + 1] = { ... } end
			share.GetParent = function() return env.UIParent end
			ns.ui = { summary = summary, share = share }
			local real = ns.FlatButton
			ns.FlatButton = function(...)
				local b = real(...)
				b.SetPoint = function(_, ...) bPoints[#bPoints + 1] = { ... } end
				return b
			end
			ns.CraftPlan.UpdateIgnored(true)
			ns.FlatButton = real
			assert.equal(1, #bPoints)
			assert.same({ "BOTTOMRIGHT", share, "TOPRIGHT", 0, 4 }, bPoints[1])
			for _, p in ipairs(bPoints) do assert.are_not.equal(summary, p[2]) end
			-- the summary ends left of the button
			assert.equal(ns.ui.ignored, sumPoints[#sumPoints][2])
		end)
	end)

	describe("search history tab", function()
		local S, H
		before_each(function()
			Load({})
			S, H = ns.Shopping, ns.SearchHistory
		end)

		it("comes right after Search", function()
			assert.equal("Search history", ns.BuyTabOrder[1])
			ns.shop.MakeTabs()
			assert.equal("Search", ns.shop.TABS[1].key)
			assert.equal("Search history", ns.shop.TABS[2].key)
		end)

		it("keeps term, filters and time, the newest first, and the same search once", function()
			env.now = 1000
			ns.AddRecentSearch("Runecloth", { exact = true, minLevel = "10", maxLevel = "", quality = 2, usable = false })
			ns.AddRecentSearch("Silk", {})
			ns.AddRecentSearch("runecloth", { exact = true, minLevel = 10, quality = 2 })
			local h = S.History()
			assert.equal(2, #h)
			assert.equal("runecloth", h[1].term)
			assert.same({ exact = true, minLevel = 10, quality = 2 }, h[1].f)
			assert.equal("Silk", h[2].term)
			assert.is_nil(h[2].f)
			assert.equal(env.time(), h[1].at)
			assert.truthy(H.FilterText(h[1].f):find("exact", 1, true))
		end)

		it("a click runs the search again on the Search tab with its filters", function()
			ns.AddRecentSearch("Thorium Ore", { exact = true, minLevel = 40, maxLevel = 50, quality = 2, usable = true })
			local ran
			ns.shop.Search = function(text) ran = text end
			local tab
			ns.ShowBuyTab = function(name) tab = name end
			local rows = H.Rows()
			rows[1].onClick(rows[1], "LeftButton")
			assert.equal("Search", tab)
			assert.equal("Thorium Ore", ran)
			assert.is_true(ns.shop.exact)
			assert.equal("40", ns.shop.minLevel)
			assert.equal("50", ns.shop.maxLevel)
			assert.equal(3, ns.shop.rarity)
			assert.is_true(ns.shop.usable)
		end)

		it("a right-click removes one entry, Clear history all of them", function()
			ns.AddRecentSearch("A", {})
			ns.AddRecentSearch("B", {})
			ns.AddRecentSearch("C", {})
			local rows = H.Rows()
			rows[2].onClick(rows[2], "RightButton") -- B
			assert.equal(2, #S.History())
			assert.equal("C", S.History()[1].term)
			assert.equal("A", S.History()[2].term)
			for _, t in ipairs(db.recentSearches) do assert.are_not.equal("B", t) end
			H.Clear()
			assert.equal(0, #S.History())
			assert.equal(0, #db.recentSearches)
		end)

		it("the recent searches of older versions start the history", function()
			Load({ recentSearches = { "Old one", "Older" } })
			local h = ns.Shopping.History()
			assert.equal(2, #h)
			assert.equal("Old one", h[1].term)
			assert.is_nil(h[1].at)
			assert.equal("–", ns.SearchHistory.Age(h[1].at))
		end)

		it("the Search tab no longer shows recent searches next to its button", function()
			assert.is_nil(ns.shop.chips)
		end)
	end)

	describe("search box suggestions", function()
		local H
		before_each(function()
			Load({})
			H = ns.SearchHistory
		end)

		it("history first (starting with the text, then containing it), then item names, no doubles", function()
			ns.AddRecentSearch("Mageweave Cloth", {})
			ns.AddRecentSearch("Bolt of Mageweave", {})
			ns.AddRecentSearch("Silk Cloth", {})
			local items = { { name = "Mageweave Bag", id = 1 }, { name = "Mageweave Cloth", id = 4338 } }
			local out = H.Suggestions("mage", items)
			assert.equal("Mageweave Cloth", out[1].name)
			assert.is_true(out[1].history)
			assert.equal("Bolt of Mageweave", out[2].name)
			assert.is_true(out[2].history)
			assert.equal("Mageweave Bag", out[3].name)
			assert.is_nil(out[3].history)
			assert.equal(3, #out) -- Mageweave Cloth only once
		end)

		it("at most 8, nothing for one letter", function()
			local items = {}
			for i = 1, 6 do ns.AddRecentSearch("Linen " .. i, {}) end
			for i = 1, 6 do items[i] = { name = "Linen item " .. i } end
			local out = H.Suggestions("lin", items)
			assert.equal(8, #out)
			for i = 1, 6 do assert.is_true(out[i].history) end
			assert.same({}, H.Suggestions("l", items))
		end)

		it("is attached to the Buy search box: Enter without a choice searches the typed text", function()
			local box = env.CreateFrame("EditBox")
			box.GetWidth = function() return 300 end
			local searched
			box:SetScript("OnEnterPressed", function() searched = "typed" end)
			local list = ns.SearchSuggest(box)
			assert.truthy(list)
			assert.equal(0, list.sel) -- nothing chosen until Up/Down or the mouse
			box.scripts.OnEnterPressed(box)
			assert.equal("typed", searched)
			-- a chosen suggestion is taken and searched
			local ran
			ns.shop.Search = function(t) ran = t end
			list.items = { { name = "Bolt of Mageweave", history = true } }
			list.shown = true
			list:Select(1)
			box.scripts.OnEnterPressed(box)
			assert.equal("Bolt of Mageweave", ran)
			assert.equal("Bolt of Mageweave", box.text)
		end)
	end)

	describe("tooltip disenchant value", function()
		it("shows on a character without Enchanting", function()
			Load({ tooltip = true }, function(e)
				e.IsPlayerSpell = function() return false end
				e.IsSpellKnown = function() return false end
			end)
			ns.DisenchantValue = function() return 1234 end
			local lines = {}
			local tip = {
				AddLine = function(_, t) lines[#lines + 1] = t end,
				AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. " = " .. b end,
			}
			ns.TooltipAddLines(tip, "|cff1eff00|Hitem:6359::::::::|h[Green Bracers]|h|r")
			local found = false
			for _, l in ipairs(lines) do if l:find("^Disenchant = ") then found = true end end
			assert.is_true(found)
			-- the switch in Settings > General > Tooltip still turns it off
			db.tipOff = { de = true }
			lines = {}
			ns.TooltipAddLines(tip, "|cff1eff00|Hitem:6359::::::::|h[Green Bracers]|h|r")
			for _, l in ipairs(lines) do assert.is_nil(l:find("^Disenchant")) end
		end)
	end)
end)
