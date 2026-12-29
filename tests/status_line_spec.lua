-- The status line (Core.lua, ns.FitStatus): too long, it loses its last sentences, never ends in "...".
local wow = require("tests.helpers.wow")

describe("status line", function()
	local ns, text
	before_each(function()
		ns = wow.Load("VendorFloor", { "Core.lua" })
		local size = 10
		text = nil
		ns.ui = { status = {
			GetFont = function() return "f", size, "" end,
			SetFont = function(_, _, s) size = s end,
			SetText = function(_, t) text = t end,
			GetWidth = function() return 200 end,
			GetStringWidth = function() return #text * size * 0.5 end,
			GetParent = function() return nil end,
		} }
	end)

	it("keeps a message that fits", function()
		ns.FitStatus("Scanned: 1 items.")
		assert.equal("Scanned: 1 items.", text)
		assert.is_nil(ns.ui.statusFull)
	end)

	it("drops whole sentences and keeps the full text for the tooltip", function()
		local full = "Vendor it: sells at vendor price (44s). After the cut a post gains nothing."
		ns.FitStatus(full)
		assert.equal("Vendor it: sells at vendor price (44s).", text)
		assert.equal(full, ns.ui.statusFull)
	end)
end)
