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
		for _, tab in ipairs({ "buy", "profit", "sell", "flips", "alerts", "share", "look" }) do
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
		assert.are.equal(4, paged)
		assert.truthy(win.tabs[3].pages and win.tabs[3].pages.bags)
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
