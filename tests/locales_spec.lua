-- Translation files (Locales.xxXX.lua): each one loads only on its client language, keeps every
-- format placeholder of its English key and is listed in the .toc right after Locales.lua.

local function LocaleFiles()
	local files = {}
	local p = io.popen("ls Locales.*.lua 2>/dev/null")
	for f in p:lines() do files[#files + 1] = f end
	p:close()
	return files
end

-- the placeholders in order (%d, %s, %.1f, ...); "%%" is a literal percent sign
local function Placeholders(s)
	local out = {}
	-- no space flag: "5% chance" in a text that is never formatted is a percent sign, not "% c"
	for spec in s:gsub("%%%%", ""):gmatch("%%[%-%+#0]*%d*%.?%d*[cdiouxXeEfgGqs]") do out[#out + 1] = spec end
	return table.concat(out, " ")
end

-- runs a translation file with GetLocale answering locale; returns the translated table
local function Run(file, locale)
	local L = setmetatable({}, { __index = function(_, key) return key end })
	local ns = { L = L }
	local env = setmetatable({ GetLocale = function() return locale end }, { __index = _G })
	local f = assert(io.open(file, "r"))
	local code = f:read("*a")
	f:close()
	local chunk
	if setfenv then -- Lua 5.1
		chunk = assert(loadstring(code, file))
		setfenv(chunk, env)
	else -- Lua 5.2+ (CI)
		chunk = assert(load(code, file, "t", env))
	end
	chunk("VendorFloor", ns)
	return rawget(ns, "L") and ns.L
end

describe("translations", function()
	local files = LocaleFiles()

	it("exist", function()
		assert.is_true(#files > 0)
	end)

	for _, file in ipairs(files) do
		local locale = file:match("^Locales%.(%a%a%a%a)%.lua$")
		describe(file, function()
			it("is named after a client language", function()
				assert.is_not_nil(locale)
			end)

			it("is listed in the .toc right after Locales.lua", function()
				local prev, found
				for line in io.lines("VendorFloor.toc") do
					line = line:gsub("%s+$", "")
					if line == file then found = prev end
					if line ~= "" and not line:match("^#") then
						if not line:match("^Locales%.") then prev = line end
						if line == "Locales.lua" then prev = "Locales.lua" end
					end
				end
				assert.equal("Locales.lua", found)
			end)

			it("changes nothing on other client languages", function()
				local L = Run(file, locale == "enUS" and "deDE" or "enUS")
				assert.is_nil(next(L))
			end)

			it("keeps every placeholder of its key", function()
				local L = Run(file, locale)
				local n = 0
				for key, value in pairs(L) do
					n = n + 1
					assert.equal(Placeholders(key), Placeholders(value), key)
				end
				assert.is_true(n > 0)
			end)
		end)
	end
end)

describe("German amounts", function()
	local wow = require("tests.helpers.wow")
	local T

	local function Load(locale)
		local ns = wow.Load("VendorFloor", { "Locales.lua", "Locales.deDE.lua", "MarketHistory.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			e.GetLocale = function() return locale end
		end)
		T = ns.test
		return ns
	end

	it("reads k as copper on German clients, c still works", function()
		local ns = Load("deDE")
		assert.equal("k", ns.COPPER)
		assert.equal(50, T.ParseMoney("50k"))
		assert.equal(50, T.ParseMoney("50c"))
		assert.equal(12050, T.ParseMoney("1g 20s 50k"))
	end)

	it("reads and shows the client's coin letters (Russian з/с/м)", function()
		local ns = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua" }, function(e)
			e.VendorFloorDB = {}
			e.GetLocale = function() return "ruRU" end
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			e.GOLD_AMOUNT_SYMBOL, e.SILVER_AMOUNT_SYMBOL, e.COPPER_AMOUNT_SYMBOL = "з", "с", "м"
		end)
		T = ns.test
		assert.equal(12050, T.ParseMoney("1з 20с 50м"))
		assert.equal(12050, T.ParseMoney("1g 20s 50c"))
		assert.equal(150, T.ParseMoney("1.5с"))
		assert.is_nil(T.ParseMoney("50k"))
		assert.equal("1з 20с 50м", ns.PlainMoney(12050))
		assert.is_truthy(ns.Money(12050):find("1з", 1, true))
		assert.equal("1з 20с", ns.PlainGold(12050))
	end)

	it("reads French two-letter coins (po, pa, pc)", function()
		local ns = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			e.GOLD_AMOUNT_SYMBOL, e.SILVER_AMOUNT_SYMBOL, e.COPPER_AMOUNT_SYMBOL = "po", "pa", "pc"
		end)
		assert.equal(12050, ns.test.ParseMoney("1po 20pa 50pc"))
		assert.equal(12050, ns.test.ParseMoney("1g 20s 50c"))
	end)

	it("still refuses k on other clients", function()
		local ns = Load("enUS")
		assert.equal("c", ns.COPPER)
		assert.is_nil(T.ParseMoney("50k"))
		assert.equal(50, T.ParseMoney("50c"))
	end)
end)

describe("translation template", function()
	-- the string literals that follow `prefix` in text, as written (escapes kept)
	local function Literals(text, prefix)
		local found, pos = {}, 1
		while true do
			local s, e = text:find(prefix, pos, true)
			if not s then break end
			local i, buf = e + 1, {}
			while i <= #text do
				local c = text:sub(i, i)
				if c == "\\" then
					buf[#buf + 1] = text:sub(i, i + 1)
					i = i + 2
				elseif c == '"' then
					break
				else
					buf[#buf + 1] = c
					i = i + 1
				end
			end
			found[table.concat(buf)] = true
			pos = i + 1
		end
		return found
	end

	local function Read(file)
		local f = assert(io.open(file, "r"))
		local text = f:read("*a")
		f:close()
		return text
	end

	it("has every text of the code (run python3 tools/locales.py)", function()
		local template = Literals(Read("tools/Locales.template.lua"), '\t["')
		local p = io.popen("ls *.lua")
		for file in p:lines() do
			if not file:match("^Locales%.") then
				for key in pairs(Literals(Read(file), 'L["')) do
					assert.is_true(template[key] ~= nil, file .. ": " .. key)
				end
			end
		end
		p:close()
	end)

	-- #173, Nafancheg: a text looked up through a variable is not seen by the tool and missing in the template
	it("looks no text up through a variable, but for the two lists the tool reads itself", function()
		local allowed = { ["Finds.lua"] = { "L[e[2]]" }, ["Waylaid.lua"] = { "L[t.name]" } }
		local p = io.popen("ls *.lua")
		for file in p:lines() do
			if not file:match("^Locales") then
				local n = 0
				for line in Read(file):gmatch("[^\n]+") do
					n = n + 1
					for _, known in ipairs(allowed[file] or {}) do
						line = line:gsub("%f[%w_]" .. known:gsub("%p", "%%%0"), "")
					end
					assert.is_nil(line:match('%f[%w_]L%[[^"]'), file .. ": " .. n .. ": " .. line)
				end
			end
		end
		p:close()
		local template = Read("tools/Locales.template.lua")
		for _, text in ipairs({ "Raid warning", "No sound", "Performance Bonus" }) do
			assert.truthy(template:find('["' .. text .. '"]', 1, true), text)
		end
	end)
end)
