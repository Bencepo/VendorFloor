local wow = require("tests.helpers.wow")

describe("daily lows and the last scan per auction house (#63)", function()
	local ns, T, db

	before_each(function()
		ns = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Community.lua" }, function(e)
			e.VendorFloorDB = {}
		end)
		T = ns.test
		T.Init()
		db = ns.db
	end)

	it("keeps lowDays with their auction house", function()
		ns.RecordListing(2589, { { 100, 1 } })
		local pk = ns.PlainKey(2589)
		assert.is_table(db.lowDays[pk])
		ns.SwitchHouse("neutral")
		assert.is_nil(db.lowDays and db.lowDays[pk])
		ns.SwitchHouse("faction")
		assert.is_table(db.lowDays[pk])
	end)

	it("gives the shared lows of an older version to your faction, also from the neutral house", function()
		db.house, db.lowDaysByHouse, db.lowDays = "neutral", nil, { x = { [1] = 5 } }
		db.houses = { faction = {} }
		ns.SwitchHouse("neutral")
		assert.is_nil(db.lowDays)
		assert.are.same({ x = { [1] = 5 } }, db.houses.faction.lowDays)
	end)

	it("does not take the other house's full scan for this one's prices", function()
		ns.API.current = { house = "neutral", entries = {}, time = 0 }
		assert.is_nil(ns.API.Here())
		ns.SwitchHouse("neutral")
		assert.are.equal(ns.API.current, ns.API.Here())
	end)
end)
