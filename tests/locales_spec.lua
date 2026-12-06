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
	for spec in s:gsub("%%%%", ""):gmatch("%%[%-%+ #0]*%d*%.?%d*[cdiouxXeEfgGqs]") do out[#out + 1] = spec end
	return table.concat(out, " ")
end

-- runs a translation file with GetLocale answering locale; returns the translated table
local function Run(file, locale)
	local L = setmetatable({}, { __index = function(_, key) return key end })
	local ns = { L = L }
	local env = setmetatable({ GetLocale = function() return locale end }, { __index = _G })
	local chunk = assert(loadfile(file))
	setfenv(chunk, env)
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
