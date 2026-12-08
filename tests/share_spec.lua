local wow = require("tests.helpers.wow")

-- Own prices kept per realm and faction from your own faction's auction house (sent by
-- Comm.lua when price sharing in game is on).
describe("own prices for sharing", function()
	local ns, env, T, db
	local DAY = 86400

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Export.lua" }, function(e)
			e.VendorFloorDB = {}
			e.GetRealmName = function() return "Test Realm" end
			e.UnitFactionGroup = function() return "Horde" end
		end)
		T = ns.test
		T.Init()
		db = ns.db
		env.items[2589] = { name = "Linen Cloth", stack = 20 }
		env.items[2592] = { name = "Wool Cloth", stack = 20 }
		env.items[1234] = { name = "Old Sword", equipLoc = "INVTYPE_WEAPON", classID = 2 }
		env.items[2073] = { name = "Dwarven Hatchet", classID = 2 } -- no equip slot known yet
		ns.ShareSide("Horde")
	end)

	local function list(...) local a = {} for _, p in ipairs({ ... }) do a[#a + 1] = { p, 1 } end return a end

	it("keeps prices per realm and faction while your faction's auction house is open", function()
		ns.RecordListing(2589, list(100, 110, 120))
		local st = db.share["Test Realm|Horde"]
		assert.is_table(st)
		local it = st.items[2589]
		assert.equal(1, it.n)
		local day = math.floor(os.time() / DAY)
		assert.is_table(it.d[day])
		assert.is_true(it.d[day][2] <= it.d[day][1])
	end)

	it("records nothing at a neutral auction house", function()
		ns.ShareSide(false)
		env.AuctionHouseFrame = { IsShown = function() return true end }
		env.UnitFactionGroup = function(unit) if unit == "npc" then return nil end return "Horde" end
		ns.RecordListing(2589, list(100, 110, 120))
		assert.is_nil(db.share)
	end)

	it("finds the side again after a /reload at the open auction house", function()
		ns.ShareSide(false)
		env.AuctionHouseFrame = { IsShown = function() return true end }
		ns.RecordListing(2589, list(100, 110, 120))
		assert.is_table(db.share["Test Realm|Horde"].items[2589])
	end)

	it("leaves out gear and suffix variants", function()
		ns.RecordListing(1234, list(5000))
		ns.RecordListing("2073:15:0:0", list(700))
		ns.RecordListing("2592:25:1234:0", list(300))
		assert.is_nil(db.share and db.share["Test Realm|Horde"] and next(db.share["Test Realm|Horde"].items))
	end)

	it("drops days older than 14 days", function()
		local today = math.floor(os.time() / DAY)
		db.share = { ["Test Realm|Horde"] = { items = {
			[2589] = { d = { [today] = { 120, 100 }, [today - 20] = { 9999, 9999 } }, n = 2 },
		}, finds = { [4306] = { [today - 20] = 3 } } } }
		ns.SharePrune()
		assert.is_nil(db.share["Test Realm|Horde"].items[2589].d[today - 20])
		assert.is_nil(db.share["Test Realm|Horde"].finds[4306])
	end)

	it("counts new finds, not watchlist or flips", function()
		ns.LearnFind({ id = 4306, mode = "vendor", price = 10, vendor = 50 }, "found")
		ns.LearnFind({ id = 4306, mode = "vendor", price = 10, vendor = 50 }, "found")
		ns.LearnFind({ id = 777, mode = "flips" }, "found")
		local f = db.share["Test Realm|Horde"].finds
		local day = math.floor(os.time() / DAY)
		assert.equal(2, f[4306][day])
		assert.is_nil(f[777])
	end)

	it("takes the realm from UnitFullName when GetRealmName is empty (Forever)", function()
		env.GetRealmName = function() return "" end
		env.GetNormalizedRealmName = function() return "" end
		env.UnitFullName = function() return "Bencepo", "Balachnie" end
		env.GetCurrentRegionName = function() return "EU" end
		ns.RecordListing(2589, list(100, 110, 120))
		assert.is_table(db.share["Balachnie (EU)|Horde"])
		assert.equal("Balachnie (EU)|Horde", ns.RealmFactionKey())
	end)
end)
