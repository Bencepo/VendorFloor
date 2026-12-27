local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- The whole settings window, built with the real toolkit (Libs/BencepoUI) and every core module.
-- A wrapper that calls itself (Settings.lua Check/Slider, Dec 2026) or any other error while the
-- window is built fails here instead of in the game.
describe("settings window", function()
	local ns, env, frames

	local function Load()
		-- every file of the .toc, in its order (the libraries too)
		local files = {}
		local inCore = false -- Core.lua ... VendorFloor.lua come in through VendorFloor.lua (helpers/wow.lua)
		for line in io.lines("VendorFloor.toc") do
			line = line:gsub("%s+$", ""):gsub("\\", "/")
			if line == "Core.lua" then inCore = true end
			if line:match("%.lua$") and (not inCore or line == "VendorFloor.lua") then files[#files + 1] = line end
			if line == "VendorFloor.lua" then inCore = false end
		end
		ns, env = wow.Load("VendorFloor", files,
			function(e)
				e.LibStub, e.strmatch = false, string.match
				frames = FrameMock(e)
				e.VendorFloorDB = {}
				e.Enum = { BagIndex = { ReagentBag = 5 } }
				e.GetBindingKey = function() return nil end
			end)
		ns.test.Init()
	end

	it("builds every tab without an error", function()
		Load()
		local ok, err = pcall(ns.ToggleSettings)
		assert.is_true(ok, tostring(err))
		local win = frames.VendorFloorSettingsFrame
		assert.truthy(win)
		-- opaque: nothing of the game shows through the settings (the style's 0.97 is for the addon's windows)
		assert.equal(1, win.bgc[4])
		for _, tab in ipairs({ "general", "buy", "profit", "sell", "share", "hidden" }) do
			ok, err = pcall(win.SelectTab, win, tab)
			assert.is_true(ok, tostring(err))
		end
		-- every page of a split tab (BencepoUI 34), each with its sections
		local paged = 0
		for _, tab in ipairs(win.tabs) do
			for _, page in ipairs(tab.pages or {}) do
				ok, err = pcall(win.SelectPage, win, tab.key, page.key)
				assert.is_true(ok, tostring(err))
				assert.are.equal(page, tab.shownPage)
				assert.truthy(#page.sections > 0, tab.key .. "/" .. page.key .. " is empty")
				for _, sec in ipairs(page.sections) do assert.is_true(sec.open) end
				paged = paged + 1
			end
		end
		assert.are.equal(6, #win.tabs)
		assert.are.equal(10, paged)
		-- menu audit (Dec 25): General (Auction house, Tooltip) first, Selling keeps Sell tab and Bags
		assert.are.equal("general", win.tabs[1].key)
		assert.truthy(win.tabs[1].pages.ah and win.tabs[1].pages.tooltip)
		assert.truthy(win.tabs[4].pages and win.tabs[4].pages.sell and win.tabs[4].pages.bags)
		assert.is_nil(win.tabs[4].pages.ah)
	end)

	it("moves a saved page of the old Selling tab to General (menu audit)", function()
		Load()
		local db = env.VendorFloorDB
		db.uiTab, db.uiPage = "sell", { sell = "tooltip" }
		assert.is_true(pcall(ns.ToggleSettings))
		local win = frames.VendorFloorSettingsFrame
		assert.are.equal("general", db.uiTab)
		assert.are.equal("general", win.shownTab.key)
		assert.are.equal("tooltip", win.shownTab.shownPage.key)
		assert.is_nil(db.uiPage.sell)
		-- the minimap switch on General > Look
		assert.truthy(win:ShowSection("general"))
		assert.are.equal("look", win.shownTab.shownPage.key)
	end)

	it("opens the new place of a tab saved with the old order (Dec 27)", function()
		Load()
		env.VendorFloorDB.uiTab = "flips"
		assert.is_true(pcall(ns.ToggleSettings))
		local win = frames.VendorFloorSettingsFrame
		assert.are.equal("profit", win.shownTab.key)
		assert.are.equal("flips", win.shownTab.shownPage.key)
	end)

	it("opens the Prices tab from the sharing pill", function()
		Load()
		assert.is_true(pcall(ns.ShowSettingsTab, "share"))
		assert.are.equal("share", frames.VendorFloorSettingsFrame.shownTab.key)
	end)

	it("opens a tab on a section", function()
		Load()
		local ok, err = pcall(ns.ShowSettingsTab, "sell", "cheapest")
		assert.is_true(ok, tostring(err))
		local win = frames.VendorFloorSettingsFrame
		assert.are.equal("sell", win.shownTab.key)
		assert.are.equal("bags", win.shownTab.shownPage.key)
	end)
end)

-- The rarity list of the Buy side (Ben, Dec 24): a left-click on an entry picks it, Escape closes it.
describe("rarity menu", function()
	it("a left-click on an entry picks that rarity and closes the list", function()
		local files, inCore = {}, false
		for line in io.lines("VendorFloor.toc") do
			line = line:gsub("%s+$", ""):gsub("\\", "/")
			if line == "Core.lua" then inCore = true end
			if line:match("%.lua$") and (not inCore or line == "VendorFloor.lua") then files[#files + 1] = line end
			if line == "VendorFloor.lua" then inCore = false end
		end
		local frames
		local ns, env = wow.Load("VendorFloor", files, function(e)
			e.LibStub, e.strmatch = false, string.match
			frames = FrameMock(e)
			e.VendorFloorDB = {}
			e.Enum = { BagIndex = { ReagentBag = 5 } }
		end)
		ns.test.Init()
		local S = ns.shop
		local anchor = env.CreateFrame("Button")
		S.RarityMenu(anchor)
		local m = frames.VendorFloorRarityMenu
		assert.truthy(m)
		assert.is_true(m.shown)
		assert.truthy(table.concat(env.UISpecialFrames, " "):find("VendorFloorRarityMenu", 1, true))
		m.rows[3].scripts.OnClick(m.rows[3], "LeftButton")
		assert.equal(3, S.rarity)
		assert.is_false(m.shown)
		-- a click outside closes it too
		S.RarityMenu(anchor)
		assert.is_true(m.shown)
		m.catcher.scripts.OnClick(m.catcher, "LeftButton")
		assert.is_false(m.shown)
	end)
end)
