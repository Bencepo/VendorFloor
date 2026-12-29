local wow = require("tests.helpers.wow")

-- Ben, Dec 26: hunters have melee weapons too, and there are melee builds.
describe("groups: hunter melee and other melee builds", function()
	local ns, env, G

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua",
			"SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		ns.test.Init()
		G = ns.Groups
		local function Item(id, name, sub, loc)
			env.items[id] = { name = name, sell = 500, classID = 2, subclassID = sub, equipLoc = loc, minLevel = 20 }
		end
		Item(1, "Pike", 6, "INVTYPE_2HWEAPON")
		Item(2, "Dirk", 15, "INVTYPE_WEAPON")
		Item(3, "Stave", 10, "INVTYPE_2HWEAPON")
		Item(4, "Hatchet", 0, "INVTYPE_WEAPONOFFHAND")
		Item(5, "Hammer", 4, "INVTYPE_WEAPON")
		Item(6, "Kris", 15, "INVTYPE_WEAPONOFFHAND")
	end)

	local function Matches(class, typ, id, suffix)
		return G.Matches({ class = class, type = typ, useful = true }, id, env.items[id].name .. " " .. suffix) == true
	end

	it("a hunter group takes melee weapons with agility and attack power", function()
		assert.is_true(Matches("HUNTER", "2h", 1, "of the Monkey"))
		assert.is_true(Matches("HUNTER", "1h", 2, "of the Bandit"))
		assert.is_true(Matches("HUNTER", "1h", 4, "of the Tiger"))
		assert.is_false(Matches("HUNTER", "2h", 3, "of the Eagle"))
		assert.is_false(Matches("HUNTER", "1h", 5, "of Agility")) -- hunters wield no maces
	end)

	it("shaman and paladin one-handers pass with strength, rogue and warrior keep the off-hand", function()
		for _, class in ipairs({ "SHAMAN", "PALADIN" }) do
			assert.is_true(Matches(class, "1h", 5, "of the Bear"), class)
			assert.is_true(Matches(class, "1h", 5, "of Strength"), class)
			assert.is_true(Matches(class, "1h", 5, "of the Tiger"), class)
		end
		assert.is_true(Matches("SHAMAN", "1h", 5, "of Agility"))
		assert.is_true(Matches("ROGUE", "1h", 6, "of the Monkey"))
		assert.is_true(Matches("WARRIOR", "1h", 4, "of the Tiger"))
	end)
end)
