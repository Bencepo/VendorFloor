local wow = require("tests.helpers.wow")

-- Your faction's and the neutral auction house keep their own prices, finds and full scan
-- time (#63).
describe("auction houses kept apart", function()
	local ns, env, T, db
	local npcFaction

	before_each(function()
		npcFaction = "Horde"
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Community.lua" }, function(e)
			e.VendorFloorDB = {}
			e.GetRealmName = function() return "Test Realm" end
			e.UnitFactionGroup = function(unit)
				if unit == "npc" then return npcFaction end
				return "Horde"
			end
		end)
		T = ns.test
		T.Init()
		db = ns.db
		env.items[2589] = { name = "Linen Cloth", stack = 20 }
	end)

	local function list(...) local a = {} for _, p in ipairs({ ... }) do a[#a + 1] = { p, 1 } end return a end

	it("tells the neutral auction house from your faction's", function()
		assert.equal("faction", ns.HouseOfNpc())
		npcFaction = nil
		assert.equal("neutral", ns.HouseOfNpc())
		npcFaction = "Alliance"
		assert.equal("neutral", ns.HouseOfNpc())
	end)

	it("keeps prices, finds and the full scan time per auction house", function()
		ns.RecordListing(2589, list(100, 110, 120))
		db.lastFull = 1000
		db.lastFinds = { at = 1, list = {} }
		local factionPrice = ns.MarketValue(ns.PlainKey(2589))
		assert.is_number(factionPrice)

		assert.is_true(ns.SwitchHouse("neutral"))
		assert.is_true(ns.AtNeutralHouse())
		assert.is_nil(ns.MarketValue(ns.PlainKey(2589)))
		assert.is_nil(db.lastFull)
		assert.is_nil(db.lastFinds)
		assert.is_table(db.marketHistory) -- ready for new readings

		ns.RecordListing(2589, list(500, 510, 520))
		local neutralPrice = ns.MarketValue(ns.PlainKey(2589))
		assert.is_true(neutralPrice > factionPrice)

		assert.is_true(ns.SwitchHouse("faction"))
		assert.equal(factionPrice, ns.MarketValue(ns.PlainKey(2589)))
		assert.equal(1000, db.lastFull)
		assert.is_table(db.lastFinds)

		assert.is_false(ns.SwitchHouse("faction"))
		assert.is_true(ns.SwitchHouse("neutral"))
		assert.equal(neutralPrice, ns.MarketValue(ns.PlainKey(2589)))
	end)

	it("switches when the neutral auction house opens", function()
		ns.RecordListing(2589, list(100, 110, 120))
		npcFaction = nil
		T.handlers.AUCTION_HOUSE_SHOW()
		assert.equal("neutral", db.house)
		assert.is_nil(ns.MarketValue(ns.PlainKey(2589)))
		T.handlers.AUCTION_HOUSE_CLOSED()
		npcFaction = "Horde"
		T.handlers.AUCTION_HOUSE_SHOW()
		assert.equal("faction", db.house)
		assert.is_number(ns.MarketValue(ns.PlainKey(2589)))
	end)

	it("uses no community prices at the neutral auction house", function()
		ns.PeerHot = function() return { 2589 } end
		local l, seen = {}, {}
		assert.equal(1, ns.CommunityHot(l, seen))
		ns.SwitchHouse("neutral")
		assert.equal(0, ns.CommunityHot({}, {}))
	end)
end)
