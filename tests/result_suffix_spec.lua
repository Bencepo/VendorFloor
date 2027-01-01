local wow = require("tests.helpers.wow")

-- Ben, Dec 31: nine rows "Feral Harness" in the results, told apart by nothing: the suffix stands under the name
describe("the suffix of a search result", function()
	local ns, env, V, S
	local function Key(suffix, id) return { itemID = id or 15311, itemLevel = 17, itemSuffix = suffix, battlePetSpeciesID = 0 } end

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Variants.lua", "Search.lua" }, function(e)
			e.VendorFloorDB = {}
			e.items[15311] = { name = "Feral Harness", stack = 1 }
			e.items[9973] = { name = "Emerald Leggings", stack = 1 }
		end)
		ns.test.Init()
		V, S = ns.Variants, ns.shop
	end)

	it("comes from the key's tooltip, once per suffix, and holds for every item", function()
		local asked = 0
		rawset(env, "C_TooltipInfo", { GetItemKey = function(_, _, suffix)
			asked = asked + 1
			return { lines = { { leftText = "Feral Harness " .. (suffix == 14311 and "of the Monkey" or "of the Tiger") } } }
		end })
		assert.same({ "Feral Harness", "of the Monkey" }, { S.NameParts({ key = Key(14311), name = "Feral Harness" }) })
		assert.equal("Feral Harness of the Tiger", S.FullName({ key = Key(14312), name = "Feral Harness" }))
		assert.equal("of the Monkey", V.KeyText(Key(14311, 9973), "Emerald Leggings"))
		assert.equal(2, asked)
	end)

	it("else from the auctions seen before", function()
		V.Learn(Key(14311), "|Hitem:15311::::::::16:1488::1:1:12721:1:28:5254:::::|h[Feral Harness of the Monkey]|h")
		assert.equal("of the Monkey", V.KeyText(Key(14311), "Feral Harness"))
	end)

	it("a name that has it already is split; a plain item has none", function()
		assert.same({ "Feral Harness", "of the Bear" }, { S.NameParts({ key = Key(14999), name = "Feral Harness of the Bear" }) })
		assert.same({ "Feral Harness" }, { S.NameParts({ key = Key(0), name = "Feral Harness" }) })
	end)
end)
