-- The shared settings toolkit Libs/BencepoUI (the same file in every Bencepo addon): the parts
-- that run without frames.

local wow = require("tests.helpers.wow")

-- LibStub and the toolkit alone (false: the mock would answer the missing LibStub with its stub;
-- strmatch is the game's alias that LibStub uses)
local function Load()
	local _, env = wow.Load("VendorFloor", { "Libs/LibStub/LibStub.lua", "Libs/BencepoUI/BencepoUI.lua" },
		function(e) e.LibStub, e.strmatch = false, string.match end)
	return env.LibStub("BencepoUI-1.0")
end

-- the coin parts of a UI:Coins text, without the icon markup: "12g 34s"
local function Plain(text)
	return (text:gsub("|TInterface\\MoneyFrame\\UI%-(%a)%a+Icon:[^|]*|t", function(l) return l:lower() end))
end

describe("BencepoUI", function()
	it("is minor 20", function()
		local _, minor = Load()
		assert.are.equal(20, minor)
	end)

	it("UI:Coins shows the two largest parts, copper only below one gold", function()
		local UI = Load()
		assert.are.equal("12g 34s", Plain(UI:Coins(123456)))
		assert.are.equal("12g 0s", Plain(UI:Coins(120005)))
		assert.are.equal("12g", Plain(UI:Coins(120000)))
		assert.are.equal("3s 5c", Plain(UI:Coins(305)))
		assert.are.equal("0c", Plain(UI:Coins(0)))
		assert.are.equal("0c", Plain(UI:Coins(nil)))
	end)

	it("UI:Coins keeps the minus sign of a loss", function()
		local UI = Load()
		assert.are.equal("-5c", Plain(UI:Coins(-5)))
		assert.are.equal("-3s 5c", Plain(UI:Coins(-305)))
		assert.are.equal("-12g 34s", Plain(UI:Coins(-123456)))
	end)
end)
