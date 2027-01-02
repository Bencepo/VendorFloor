local wow = require("tests.helpers.wow")

-- Ben, Dec 26: gear groups take blue and epic items too. A group's q=, the real stats of blue and
-- epic items, prices compared within one quality only, the "no offers" price per quality.
describe("groups: item quality", function()
	local ns, env, G
	local stats

	local function Item(id, name, quality, classID, sub, loc, sell, level)
		env.items[id] = { name = name, quality = quality, sell = sell or 200, classID = classID, subclassID = sub,
			equipLoc = loc, minLevel = level or 30, ilvl = level or 30 }
	end

	before_each(function()
		stats = {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua",
			"Sell.lua", "SellRows.lua", "Search.lua", "Lists.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua", "GroupsMat.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			require("tests.helpers.frames").FrameMock(e)
		end)
		ns.test.Init()
		G = ns.Groups
		env.C_Item.GetItemStats = function(link)
			return stats[tonumber(link:match("item:(%d+)"))] or {}
		end
	end)

	local INT = { ITEM_MOD_INTELLECT_SHORT = 12, ITEM_MOD_SPIRIT_SHORT = 6, ITEM_MOD_STAMINA_SHORT = 9 }
	local AGI = { ITEM_MOD_AGILITY_SHORT = 11, ITEM_MOD_STAMINA_SHORT = 7 }
	local STR = { ITEM_MOD_STRENGTH_SHORT = 11 }

	local function Staff(id, name, quality, st)
		Item(id, name, quality, 2, 10, "INVTYPE_2HWEAPON")
		stats[id] = st
	end

	it("q= is read and written, a text without it stays as it was", function()
		local text = "VFG1:name=Blue;text=;type=any;min=30;max=39;useful=1;class=MAGE;q=3"
		local v = G.Parse(text)
		assert.equal(3, v.qmin)
		assert.equal(3, v.qmax)
		assert.equal(text, G.Export(G.Save(nil, v)))
		v = G.Parse("VFG1:name=x;text=;type=any;min=0;max=0;useful=1;q=2-4")
		assert.same({ 2, 4 }, { v.qmin, v.qmax })
		assert.truthy(G.Export(G.Save(nil, v)):find(";q=2-4", 1, true))
		v = G.Parse("VFG1:name=x;type=1h")
		assert.is_nil(v.qmin)
		assert.is_nil(G.Export(G.Save(nil, v)):find("q=", 1, true))
		for _, bad in ipairs({ "q=4-2", "q=9", "q=", "q=2-", "q=blue" }) do
			assert.is_nil(G.Parse("VFG1:name=x;type=1h;" .. bad), bad)
		end
	end)

	it("a group's quality decides what belongs to it; 'any item' is then gear only", function()
		Staff(1, "Blue Staff", 3, INT)
		Staff(2, "Green Staff", 2, INT)
		Staff(3, "Epic Staff", 4, INT)
		Item(4, "Blue Stone", 3, 7, 1, "")
		local blue = { type = "any", qmin = 3, qmax = 3 }
		assert.is_true(G.Matches(blue, 1, "Blue Staff"))
		assert.is_false(G.Matches(blue, 2, "Green Staff"))
		assert.is_false(G.Matches(blue, 3, "Epic Staff"))
		assert.is_false(G.Matches(blue, 4, "Blue Stone"))
		local all = { type = "any" }
		for id, name in pairs({ "Blue Staff", "Green Staff", "Epic Staff", "Blue Stone" }) do
			assert.is_true(G.Matches(all, id, name), name)
		end
		assert.same({ { classID = 2 }, { classID = 4 } }, G.Query({ type = "any", qmin = 3 }).itemClassFilters)
		assert.same({}, G.Query({ type = "any" }).itemClassFilters)
	end)

	it("a blue staff with Intellect suits a caster, not a warrior; blue mail with Agility a warrior", function()
		Staff(1, "Staff of the Archmage", 3, INT)
		local function Group(class, type) return { type = type or "any", class = class, qmin = 3, qmax = 3 } end
		assert.is_true(G.Matches(Group("MAGE"), 1, "Staff of the Archmage"))
		assert.is_false(G.Matches(Group("WARRIOR"), 1, "Staff of the Archmage"))
		Item(2, "Scale Vest", 3, 4, 3, "INVTYPE_CHEST")
		stats[2] = AGI
		assert.is_true(G.Matches(Group("WARRIOR", "a:3"), 2, "Scale Vest"))
		assert.is_false(G.Matches(Group("MAGE"), 2, "Scale Vest")) -- a mage wears no mail
		-- the real stats count, not what the name ends with
		Item(3, "Band of the Eagle", 3, 4, 3, "INVTYPE_CHEST")
		stats[3] = STR
		assert.is_true(G.Matches(Group("WARRIOR", "a:3"), 3, "Band of the Eagle"))
	end)

	it("never a find, on the stats too: strength off-hand items, physical one-handers for druids", function()
		Item(1, "Glowing Orb", 3, 4, 0, "INVTYPE_HOLDABLE")
		stats[1] = STR
		assert.is_false(G.Matches({ type = "any", qmin = 3 }, 1, "Glowing Orb"))
		Item(2, "Fang", 3, 2, 15, "INVTYPE_WEAPON")
		stats[2] = AGI
		assert.is_true(G.Matches({ type = "any", class = "ROGUE", qmin = 3 }, 2, "Fang"))
		assert.is_false(G.Matches({ type = "any", class = "DRUID", qmin = 3, useful = false }, 2, "Fang"))
	end)

	-- Ben, Jan 1: Ribsplitter of Stamina came through a blue group without "Only useful combinations"
	it("weapons of Stamina are never a find, in no group and no quality; armour of Stamina may be", function()
		Item(1, "Ribsplitter", 3, 2, 0, "INVTYPE_WEAPON")
		Item(2, "Rune Sword", 2, 2, 8, "INVTYPE_2HWEAPON")
		Item(3, "Rune Vest", 2, 4, 3, "INVTYPE_CHEST")
		for _, text in ipairs({ "", "of Stamina" }) do
			assert.is_false(G.Matches({ type = "any", useful = false, text = text }, 1, "Ribsplitter of Stamina"))
			assert.is_false(G.Matches({ type = "any", useful = false, text = text }, 2, "Rune Sword of Stamina"))
			assert.is_true(G.Matches({ type = "any", useful = false, text = text }, 3, "Rune Vest of Stamina"))
		end
		assert.is_true(G.Matches({ type = "any", useful = false }, 1, "Ribsplitter of Agility"))
	end)

	local function Entry(id, name, price)
		return { key = { itemID = id, itemLevel = 30, itemSuffix = 0, battlePetSpeciesID = 0 }, name = name, low = price, qty = 1 }
	end

	it("a blue is priced from blues only, a green from greens only", function()
		local list = {}
		for i, price in ipairs({ 1000, 1200, 1400, 1600 }) do
			Staff(10 + i, "Blue " .. i, 3, INT)
			list[#list + 1] = Entry(10 + i, "Blue " .. i, price)
		end
		for i = 1, 6 do
			Staff(20 + i, "Green " .. i, 2, INT)
			list[#list + 1] = Entry(20 + i, "Green " .. i, 200 + i)
		end
		local group = G.Save(nil, { name = "S", text = "", type = "2h", min = 0, max = 0, class = "MAGE" })
		G.Sample(group, list)
		local blue, nb = G.Ratio(group, nil, 3)
		local green, ng = G.Ratio(group, nil, 2)
		assert.equal(4, nb)
		assert.equal(6, ng)
		assert.equal(5, blue) -- the low quarter of 5, 6, 7, 8
		assert.truthy(green < 1.1)
		-- six cheap greens do not lower a blue's price
		local comps = G.Comparables(group, list)
		assert.equal(1000, (G.Price(11, 200, 5, comps)))
		assert.equal(0, (G.Under(comps, 200, 1000, 11)))
		assert.equal(6, (G.Under(comps, 200, 1000)))
		assert.equal(5, select(2, G.For(11, "Blue 1")))
	end)

	it("a blue is worth no more than it itself goes for", function()
		local list, today = {}, math.floor(env.time() / 86400)
		for i, price in ipairs({ 1000, 4000, 5000, 6000, 7000 }) do
			Staff(10 + i, "Blue " .. i, 3, INT)
			list[#list + 1] = Entry(10 + i, "Blue " .. i, price)
		end
		local group = G.Save(nil, { name = "S", text = "", type = "2h", min = 0, max = 0 })
		local lowDays = env.VendorFloorDB.lowDays or {}
		env.VendorFloorDB.lowDays = lowDays
		local key = ns.DealKey(list[1].key)
		local function Find() return G.Candidates(group, list, 20, 5)[1] end
		assert.equal(4000, Find().price)
		-- always on sale at about that price: no find
		lowDays[key] = { [today] = 1000, [today - 1] = 1000, [today - 2] = 1050 }
		assert.is_nil(Find())
		-- usually 2000: a find up to that, not up to the group's 4000
		lowDays[key] = { [today] = 1000, [today - 1] = 2000, [today - 2] = 2100 }
		local c = Find()
		assert.equal(2000, c.price)
		assert.equal(2000, c.market)
		-- one day tells nothing
		lowDays[key] = { [today] = 1000 }
		assert.equal(4000, Find().price)
	end)

	it("similar items are of the same quality", function()
		Staff(1, "Blue Staff", 3, INT)
		for i = 1, 3 do
			Staff(10 + i, "Other Blue " .. i, 3, INT)
			Staff(20 + i, "Green " .. i, 2, INT)
			G.session[(10 + i) .. ":30"] = { id = 10 + i, level = 30, name = "Other Blue " .. i, low = 4000 }
			G.session[(20 + i) .. ":30"] = { id = 20 + i, level = 30, name = "Green " .. i, low = 300 }
		end
		G.Forget()
		local ratio, refs, step = G.Similar({ id = 1, name = "Blue Staff", itemKey = { itemID = 1, itemLevel = 30, itemSuffix = 0 } })
		assert.equal(20, ratio)
		assert.equal(3, #refs)
		assert.equal(4, step)
	end)

	it("without references: a new price per quality, higher for epic, never the vendor", function()
		local function Plan(id, quality)
			Staff(id, "Lonely " .. id, quality, INT)
			return ns.SellPlan({ key = "r" .. id, id = id, count = 1, name = "Lonely " .. id, deposit = 0,
				itemKey = { itemID = id, itemLevel = 30, itemSuffix = 0, battlePetSpeciesID = 0 } })
		end
		for quality, times in pairs({ [2] = 3, [3] = 5, [4] = 10 }) do
			local p = Plan(30 + quality, quality)
			assert.equal("new", p.rule)
			assert.equal(times * 200, p.price)
			assert.is_nil(p.vendor)
		end
	end)

	it("the editor shows the quality and keeps it on save", function()
		local fit = ns.Kit.Fit
		ns.Kit.Fit = function(fs, ...) if fs then return fit(fs, ...) end end
		local group = G.Save(nil, G.Parse("VFG1:name=Blue;type=any;min=30;max=39;q=3-4"))
		G.Edit(group)
		local frame = env.VendorFloorGroupFrame
		assert.truthy(frame)
		frame.save:GetScript("OnClick")(frame.save)
		assert.same({ 3, 4 }, { group.qmin, group.qmax })
	end)
end)
