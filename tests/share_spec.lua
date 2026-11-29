local wow = require("tests.helpers.wow")
local unpack = table.unpack or unpack

-- Menu > Share price data: prices kept per realm and faction from your own faction's
-- auction house, and the export (format vfp 1) for bencepo.github.io/vendorfloor/share.
describe("share price data", function()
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

	it("exports the median of the daily prices, the low and the readings", function()
		local today = math.floor(os.time() / DAY)
		db.share = { ["Test Realm|Horde"] = { items = {
			[2589] = { d = { [today] = { 120, 100 }, [today - 1] = { 100, 90 }, [today - 2] = { 110, 95 }, [today - 20] = { 9999, 9999 } }, n = 7 },
			[2592] = { d = { [today] = { 50, 80 } }, n = 1 },
		}, finds = { [4306] = { [today] = 3, [today - 1] = 2 }, [14047] = { [today] = 7 } } } }
		local data = ns.BuildShare()
		assert.equal(1, data.vfp)
		assert.equal("Test Realm", data.realm)
		assert.equal("Horde", data.faction)
		assert.equal(os.date("!%Y-%m-%d"), data.date)
		assert.same({ { 2589, 110, 95, 7 }, { 2592, 50, 50, 1 } }, { { unpack(data.items[1]) }, { unpack(data.items[2]) } })
		assert.same({ 14047, 7 }, { unpack(data.hot[1]) })
		assert.same({ 4306, 5 }, { unpack(data.hot[2]) })
		-- the day older than 14 days is gone
		assert.is_nil(db.share["Test Realm|Horde"].items[2589].d[today - 20])
		local json = ns.ShareJson(data)
		assert.truthy(json:match('^{"vfp":1,"addon":"[%w%.%-]+","realm":"Test Realm","faction":"Horde","date":"%d%d%d%d%-%d%d%-%d%d","items":%[%[2589,110,95,7%],%[2592,50,50,1%]%],"hot":%[%[14047,7%],%[4306,5%]%]}$'))
	end)

	it("counts new finds for the top finds list", function()
		ns.LearnFind({ id = 4306, mode = "vendor", price = 10, vendor = 50 }, "found")
		ns.LearnFind({ id = 4306, mode = "vendor", price = 10, vendor = 50 }, "found")
		ns.LearnFind({ id = 777, mode = "flips" }, "found")
		local data = ns.BuildShare()
		assert.same({ 4306, 2 }, { unpack(data.hot[1]) })
		assert.equal(1, #data.hot)
	end)

	it("takes the realm from UnitFullName when GetRealmName is empty (Forever)", function()
		env.GetRealmName = function() return "" end
		env.GetNormalizedRealmName = function() return "" end
		env.UnitFullName = function() return "Bencepo", "Balachnie" end
		env.GetCurrentRegionName = function() return "EU" end
		ns.RecordListing(2589, list(100, 110, 120))
		assert.is_table(db.share["Balachnie (EU)|Horde"])
		local data = ns.BuildShare()
		assert.equal("Balachnie (EU)", data.realm)
	end)

	it("explains an empty export instead of making one", function()
		local data, why = ns.BuildShare()
		assert.is_nil(data)
		assert.truthy(why:find("Test Realm"))
	end)
end)
