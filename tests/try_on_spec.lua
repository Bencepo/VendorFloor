local wow = require("tests.helpers.wow")

-- Ctrl + left-click in the Buy side's search opens the dressing room and does nothing else (2.2).
describe("Ctrl-click to try on", function()
	local ns, env, S, down, tried, done, asked

	local OWL = "|cff1eff00|Hitem:2078::::::::13:1488::1:1:12920:1:28:5254:::::|h[Northern Shortsword of the Owl]|h|r"
	local function Key(id, level, suffix) return { itemID = id, itemLevel = level or 0, itemSuffix = suffix or 0, battlePetSpeciesID = 0 } end

	local function Load(noBinding)
		down, tried, done, asked = nil, {}, {}, 0
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			e.IsModifiedClick = not noBinding and function(action) return action == "DRESSUP" and down == "ctrl" end
			e.IsControlKeyDown = function() return down == "ctrl" end
			e.IsShiftKeyDown = function() return down == "shift" end
			e.DressUpItemLink = function(link) tried[#tried + 1] = link end
		end)
		ns.test.Init()
		env.items[2078] = { name = "Northern Shortsword", classID = 2, equipLoc = "INVTYPE_WEAPON" }
		env.items[2589] = { name = "Linen Cloth", classID = 7 }
		env.items[4500] = { name = "Traveler's Backpack", classID = 1, equipLoc = "INVTYPE_BAG" }
		env.items[12001] = { name = "Onyx Ring", classID = 4, equipLoc = "INVTYPE_FINGER" }
		S = ns.shop
		local AH = env.C_AuctionHouse
		for _, name in ipairs({ "SendSearchQuery", "SendBrowseQuery", "SearchForItemKeys", "PlaceBid", "StartCommoditiesPurchase" }) do
			AH[name] = function() asked = asked + 1 end
		end
		S.Open = function(r) done[#done + 1] = { "open", r.id } end
		S.SetQty = function(n) done[#done + 1] = { "qty", n } end
		ns.ShowCard = function(o) done[#done + 1] = { "card", o.id } end
		ns.RefreshWindow = function() done[#done + 1] = { "pick" } end
	end
	before_each(function() Load() end)

	local function Result(id, name, key) return { result = { id = id, name = name, key = key or Key(id) } } end
	local function OnlyTried(link)
		assert.same({ link }, tried)
		assert.same({}, done)
		assert.equal(0, asked)
		assert.is_nil(S.pick)
	end

	it("tries on a search result and opens nothing", function()
		down = "ctrl"
		S.RowClick(Result(2078, "Northern Shortsword"), "LeftButton")
		OnlyTried((select(2, env.GetItemInfo(2078))))
	end)

	it("takes the link a variant's auctions came with, else the learned bonus IDs", function()
		down = "ctrl"
		local key = Key(2078, 18, 14315)
		S.dpsLinks[S.KeyString(key)] = OWL
		S.RowClick(Result(2078, "Northern Shortsword of the Owl", key), "LeftButton")
		OnlyTried(OWL)
		S.dpsLinks[S.KeyString(key)] = nil
		ns.Variants.Learn(key, OWL)
		S.RowClick(Result(2078, "Northern Shortsword of the Owl", key), "LeftButton")
		assert.equal(2, #tried)
		assert.is_truthy(tried[2]:find("|Hitem:2078::::::::13:1488::1:1:12920:1:28:5254", 1, true))
		assert.is_truthy(tried[2]:find("|h[Northern Shortsword of the Owl]|h", 1, true))
	end)

	it("tries on an auction's own link and does not pick the auction", function()
		down = "ctrl"
		S.sel = { id = 2078, name = "Northern Shortsword of the Owl", key = Key(2078, 18, 14315) }
		S.RowClick({ listing = { link = OWL, unit = 100, qty = 1 } }, "LeftButton")
		OnlyTried(OWL)
	end)

	it("does nothing with what the dressing room cannot show", function()
		down = "ctrl"
		for _, id in ipairs({ 2589, 4500, 12001, 99999 }) do S.RowClick(Result(id, "x"), "LeftButton") end
		S.sel = { id = 2589, name = "Linen Cloth", key = Key(2589), commodity = true }
		S.listings = { { unit = 10, qty = 5 } }
		S.RowClick({ listing = S.listings[1] }, "LeftButton")
		S.RowClick({}, "LeftButton") -- a shopping list's heading
		OnlyTried(nil)
	end)

	it("works while the item's data is not loaded", function()
		down = "ctrl"
		ns.GetItemInfo = function() end
		S.RowClick(Result(2078, "Northern Shortsword"), "LeftButton")
		OnlyTried("|cffffffff|Hitem:2078|h[Northern Shortsword]|h|r")
	end)

	it("asks for the Ctrl key when the client knows no modified clicks", function()
		Load(true)
		down = "ctrl"
		S.RowClick(Result(2078, "Northern Shortsword"), "LeftButton")
		assert.equal(1, #tried)
	end)

	it("leaves plain, Shift and right clicks as they were", function()
		local row = Result(2078, "Northern Shortsword")
		S.RowClick(row, "LeftButton")
		down = "shift"
		S.RowClick(row, "LeftButton")
		down = "ctrl"
		S.RowClick(row, "RightButton")
		assert.same({ { "open", 2078 }, { "open", 2078 }, { "card", 2078 } }, done)
		done, down = {}, nil
		S.sel = { id = 2078, name = "Northern Shortsword", key = Key(2078) }
		local a = { link = OWL, unit = 100, qty = 1 }
		S.RowClick({ listing = a }, "LeftButton")
		assert.equal(a, S.pick)
		assert.same({ { "pick" } }, done)
		S.sel = { id = 2589, name = "Linen Cloth", key = Key(2589), commodity = true }
		S.listings = { { unit = 10, qty = 5 } }
		S.RowClick({ listing = S.listings[1] }, "LeftButton")
		assert.same({ "qty", 5 }, done[2])
		assert.same({}, tried)
	end)
end)
