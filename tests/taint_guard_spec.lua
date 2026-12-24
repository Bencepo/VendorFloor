-- Guards against taint (#115): VendorFloor must not write Blizzard globals or tables, must not
-- leak globals, and must not call what makes the game's own code run tainted later (Escape menu,
-- character frame). Checks the source of every addon file in the .toc and what loading them does.

local wow = require("tests.helpers.wow")

-- the addon's own files, in .toc order (Libs are the shared BencepoUI and third-party libraries)
local function AddonFiles()
	local files = {}
	for line in io.lines("VendorFloor.toc") do
		line = line:gsub("%s+$", "")
		if line:match("%.lua$") and not line:match("^#") and not line:match("^Libs[/\\]") then
			files[#files + 1] = line
		end
	end
	return files
end

-- for wow.Load: it expands VendorFloor.lua into the core modules (Core.lua ... VendorFloor.lua)
local function LoadList()
	local out, inCore = {}, false
	for _, file in ipairs(AddonFiles()) do
		if file == "Core.lua" then inCore = true end
		if not inCore or file == "VendorFloor.lua" then out[#out + 1] = file end
		if file == "VendorFloor.lua" then inCore = false end
	end
	return out
end

local function Setup(e)
	e.VendorFloorDB = {}
	e.Enum = { BagIndex = { ReagentBag = 5 } }
end

-- the code without comments and without the texts in quotes
local function Code(file)
	local f = assert(io.open(file, "r"))
	local src = f:read("*a")
	f:close()
	src = src:gsub("%-%-%[(=*)%[.-%]%1%]", "")
	local out = {}
	for line in (src .. "\n"):gmatch("([^\n]*)\n") do
		line = line:gsub('\\"', ""):gsub("\\'", ""):gsub('"[^"]*"', '""'):gsub("'[^']*'", "''")
		out[#out + 1] = (line:gsub("%-%-.*$", ""))
	end
	return table.concat(out, "\n")
end

-- Blizzard names whose use from addon code taints the game's own code
local FORBIDDEN = {
	"StaticPopupDialogs", "StaticPopup_Show", "StaticPopup_Hide",
	"UIPanelWindows", "ShowUIPanel", "HideUIPanel", "CloseSpecialWindows", "CloseAllWindows",
	"SettingsPanel", "OpenToCategory", "InterfaceOptionsFrame_OpenToCategory",
	"ToggleGameMenu", "GameMenuFrame", "SetPropagateKeyboardInput",
	"setglobal",
}

-- globals the addon may define (the .toc, Bindings.xml and the slash command need them)
local OWN = {
	VendorFloorDB = true, VendorFloorAPI = true, VendorFloor_BuyNext = true, VendorFloor_Ledger = true,
	VendorFloor_OnCompartmentClick = true,
	SLASH_VENDORFLOOR1 = true, SLASH_VENDORFLOOR2 = true, SLASH_VENDORFLOOR3 = true,
	BINDING_HEADER_VENDORFLOOR = true, BINDING_NAME_VENDORFLOOR_BUYNEXT = true,
	VendorFloorCharDB = true, VendorFloor_ToggleSide = true, BINDING_NAME_VENDORFLOOR_SIDE = true,
	VendorFloor_Cheapest = true, BINDING_NAME_VENDORFLOOR_CHEAPEST = true,
	VendorFloor_SideBuy = true, VendorFloor_SideProfit = true, VendorFloor_SideSell = true,
	BINDING_NAME_VENDORFLOOR_SIDE_BUY = true, BINDING_NAME_VENDORFLOOR_SIDE_PROFIT = true, BINDING_NAME_VENDORFLOOR_SIDE_SELL = true,
	["BINDING_NAME_CLICK VendorFloorBasketButton:LeftButton"] = true,
}

describe("Taint guard (#115)", function()
	it("no addon file uses the Blizzard functions and tables that spread taint", function()
		local hits = {}
		for _, file in ipairs(AddonFiles()) do
			local code = Code(file)
			for _, name in ipairs(FORBIDDEN) do
				if code:find("%f[%w_]" .. name .. "%f[^%w_]") then hits[#hits + 1] = file .. ": " .. name end
			end
		end
		assert.are.same({}, hits)
	end)

	it("no addon file writes to a Blizzard table through _G or a field of a Blizzard global", function()
		local hits = {}
		for _, file in ipairs(AddonFiles()) do
			local n = 0
			for line in (Code(file) .. "\n"):gmatch("([^\n]*)\n") do
				n = n + 1
				-- _G[...] = or _G.Name = (reading _G is fine)
				if line:match("_G%s*%[[^%]]*%]%s*=[^=]") or line:match("_G%.[%w_]+%s*=[^=]") then
					local name = line:match('_G%s*%[%s*""%s*%.%.%s*([%w_]+)') -- "BINDING_NAME_" .. NAME
					if name ~= "BINDING_CLICK" then hits[#hits + 1] = file .. ":" .. n end
				end
			end
		end
		assert.are.same({}, hits)
	end)

	it("loading every addon file defines only VendorFloor's own globals", function()
		local before
		local _, env = wow.Load("VendorFloor", LoadList(), function(e)
			Setup(e)
			e.StaticPopupDialogs = {}
			e.UIPanelWindows = {}
			before = {}
			for k in pairs(e) do before[k] = true end
			before.missing = true
		end)
		local leaked = {}
		for k in pairs(env) do
			if not before[k] and not OWN[k] then leaked[#leaked + 1] = tostring(k) end
		end
		table.sort(leaked)
		assert.are.same({}, leaked)
		assert.is_nil(next(env.StaticPopupDialogs))
		assert.is_nil(next(env.UIPanelWindows))
		for _, name in ipairs(env.UISpecialFrames) do
			assert.truthy(tostring(name):match("^VendorFloor"), tostring(name))
		end
	end)

	it("the questions are BencepoUI popups, and the key binding button only says where", function()
		local confirms, printed = {}, {}
		local ns = wow.Load("VendorFloor", LoadList(), function(e)
			Setup(e)
			e.LibStub = function()
				return { Confirm = function(_, _, o) confirms[#confirms + 1] = o return o end }
			end
			e.DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) printed[#printed + 1] = msg end }
		end)
		ns.OpenKeyBindings()
		assert.are.equal(1, #printed)
		assert.truthy(printed[1]:find("AddOns > VendorFloor", 1, true))
		local shared
		ns.SetPeerShare = function(on) shared = on end
		ns.Comm.AskPeers()
		local o = confirms[#confirms]
		assert.are.equal("peers", o.key)
		o.onCancel()
		assert.is_false(shared)
		o.onAccept()
		assert.is_true(shared)
	end)
end)
