-- Minimal World of Warcraft environment for running addon files outside the game.
-- Every unknown global is a "stub": any field of it and any call on it returns the stub
-- again, so frames, events and settings calls at load time do nothing. Tests set what they
-- need (items, chat strings, saved variables) before loading.

local M = {}

local stub
stub = setmetatable({}, {
	__index = function() return stub end,
	__call = function() return stub end,
	__newindex = function() end,
})
M.stub = stub

-- items[id] = { name, quality, ilvl, minLevel, classID, subclassID, sell, stack, equipLoc }
-- Returns the 17 values of the game's GetItemInfo, in its order.
local function ItemInfo(items, item)
	local id = type(item) == "number" and item or tonumber(tostring(item or ""):match("item:(%d+)"))
	local it = id and items[id]
	if not it then return nil end
	local link = "|cff1eff00|Hitem:" .. id .. "::::::::|h[" .. it.name .. "]|h|r"
	return it.name, link, it.quality or 1, it.ilvl or 1, it.minLevel or 1, "", "", it.stack or 1,
		it.equipLoc or "", 0, it.sell or 0, it.classID or 15, it.subclassID or 0, it.bindType or 0,
		it.expansion or 0, it.setID, it.reagent or false
end

-- VendorFloor.lua is the last of the core modules (Core.lua ... VendorFloor.lua in the .toc):
-- a test that names it loads all of them, in .toc order.
function M.Expand(files)
	local core = {}
	local inCore = false
	for line in io.lines("VendorFloor.toc") do
		line = line:gsub("%s+$", "")
		if line == "Core.lua" then inCore = true end
		if inCore then core[#core + 1] = line end
		if line == "VendorFloor.lua" then break end
	end
	local out = {}
	for _, file in ipairs(files) do
		if file == "VendorFloor.lua" then
			for _, c in ipairs(core) do out[#out + 1] = c end
		else
			out[#out + 1] = file
			if file == "Groups.lua" then out[#out + 1] = "GroupsEdit.lua" end -- its second part
		end
	end
	return out
end

-- Loads the addon files (in order) into a fresh environment. Returns ns and the environment.
function M.Load(addon, files, setup)
	local env, items = {}, {}
	env._G = env
	env.items = items
	local function info(item) return ItemInfo(items, item) end
	env.GetItemInfo = info
	env.C_Item = { GetItemInfo = info, GetItemID = function(loc) return loc and loc.id end,
		GetItemInfoInstant = function(item)
			local id = type(item) == "number" and item or tonumber(tostring(item or ""):match("item:(%d+)"))
			local it = id and items[id]
			if not it then return nil end
			return id, "", "", it.equipLoc or "", 0, it.classID or 15, it.subclassID or 0
		end }
	env.C_AuctionHouse = setmetatable({
		MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
	}, { __index = function() return stub end })
	env.GetLocale = function() return "enUS" end
	env.time, env.date = os.time, os.date
	env.GetBuildInfo = function() return "1.0.0", "1", "Nov 1 2026", 16001 end
	-- test time: starts at 0 and only moves when a test sets env.now
	env.now = 0
	env.GetTime = function() return env.now end
	env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
	env.tinsert, env.tremove = table.insert, table.remove
	env.unpack = unpack or table.unpack
	env.print = function() end
	env.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
	env.SlashCmdList = {}
	env.UISpecialFrames = {}
	env.ERR_AUCTION_SOLD_S = "A buyer has been found for your auction of %s."
	env.AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
	env.mails = {}
	env.GetInboxNumItems = function() return #env.mails end
	env.GetInboxHeaderInfo = function(i)
		local m = env.mails[i]
		return nil, nil, "Auction House", m.subject, m.money, 0, m.days
	end
	env.GetInboxInvoiceInfo = function(i)
		local inv = env.mails[i].invoice
		if inv then return (table.unpack or unpack)(inv) end
	end
	env.issecretvalue = function() return false end
	env.ERR_AUCTION_EXPIRED_S = "Your auction of %s has expired."
	env.ERR_CANT_BE_DISENCHANTED = "Item cannot be disenchanted"
	env.ERR_AUCTION_WON_S = "You won an auction for %s"
	env.INVTYPE_NON_EQUIP_IGNORE = "Non-equippable"
	-- The game runs Lua 5.1, where ipairs reads the table itself. From 5.3 on it goes through
	-- __index: a loop over the stub would never end (the CI's busted image runs 5.4).
	if not setfenv then
		local function Next(t, i)
			local v = rawget(t, i + 1)
			if v ~= nil then return i + 1, v end
		end
		env.ipairs = function(t) return Next, t, 0 end
	end
	if setup then setup(env) end
	-- Unknown globals (frames, Blizzard tables) are the stub, so loading works without a
	-- full game API. Each one is recorded in env.missing: a test can check that the code
	-- under test did not read a global it should have defined itself.
	env.missing = {}
	setmetatable(env, { __index = function(_, k)
		local v = _G[k]
		if v ~= nil then return v end
		rawset(env.missing, k, true)
		return stub
	end })
	local ns = {}
	for _, file in ipairs(M.Expand(files)) do
		local chunk
		if setfenv then -- Lua 5.1, like the game
			chunk = assert(loadfile(file))
			setfenv(chunk, env)
		else
			chunk = assert(loadfile(file, "t", env))
		end
		chunk(addon, ns)
	end
	return ns, env
end

return M
