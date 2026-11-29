local wow = require("tests.helpers.wow")

-- Community prices (CommunityData.lua): prices and quick round items for the realm and
-- faction of the character.
describe("community prices", function()
	local ns, env, T

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "CommunityData.lua", "VendorFloor.lua", "Export.lua", "Community.lua" }, function(e)
			e.VendorFloorDB = {}
			e.GetRealmName = function() return "" end
			e.UnitFullName = function() return "Bencepo", "Balachnie" end
			e.GetCurrentRegionName = function() return "EU" end
			e.UnitFactionGroup = function() return "Horde" end
		end)
		T = ns.test
		T.Init()
		ns.CommunityData = { vfp = 1, updated = "x", realms = {
			["Balachnie (EU)|Horde"] = { items = "2589,75,26,4;2592,279,196,3", hot = "4338,1234,2589,2592,2770,2771,2772" },
			["Balachnie (EU)|Alliance"] = { items = "2589,999,900,9", hot = "9999" },
		} }
		ns.CommunityReset()
		for id, name in pairs({ [4338] = "Mageweave Cloth", [2589] = "Linen Cloth", [2592] = "Wool Cloth",
			[2770] = "Copper Ore", [2771] = "Tin Ore", [2772] = "Iron Ore" }) do
			env.items[id] = { name = name, sell = 100, stack = 20 }
		end
		env.items[1234] = { name = "Old Sword", sell = 500, equipLoc = "INVTYPE_WEAPON", classID = 2 }
	end)

	it("reads the prices of its own realm and faction", function()
		assert.same({ 75, 26, 4 }, { ns.CommunityPrice(2589) })
		assert.same({ 279, 196, 3 }, { ns.CommunityPrice(2592) })
		assert.is_nil(ns.CommunityPrice(9999))
	end)

	it("adds the community's top finds after what is already listed, without gear", function()
		local list, seen = {}, { [2589] = true }
		local n = ns.CommunityHot(list, seen, function(id) return id == 2771 end)
		assert.equal(4, n)
		local ids = {}
		for i, c in ipairs(list) do ids[i] = c.id end
		assert.same({ 4338, 2592, 2770, 2772 }, ids)
		assert.is_true(list[1].score > list[2].score)
	end)

	it("gives a new character quick rounds from the first visit", function()
		T.handlers.AUCTION_HOUSE_SHOW()
		assert.is_true(T.StartQuick())
		assert.equal(1, T.Scan().quick)
	end)

	it("does nothing without data for the realm", function()
		ns.CommunityData = { vfp = 1, realms = {} }
		ns.CommunityReset()
		assert.is_nil(ns.CommunityPrice(2589))
		assert.equal(0, ns.CommunityHot({}, {}))
	end)
end)
