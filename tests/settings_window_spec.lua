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
		for _, tab in ipairs({ "buy", "profit", "sell", "flips", "alerts", "share", "look" }) do
			ok, err = pcall(win.SelectTab, win, tab)
			assert.is_true(ok, tostring(err))
		end
	end)

	it("opens a tab on a section", function()
		Load()
		local ok, err = pcall(ns.ShowSettingsTab, "sell", "bags")
		assert.is_true(ok, tostring(err))
	end)
end)
