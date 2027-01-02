local wow = require("tests.helpers.wow")

-- Dec 25 (Ben): the round Full scan button showed no progress, only a bit of the ring now and then.
-- A whole scan is simulated here: the share rises from 0 to the end without going back, and the
-- button gets it several times a second (round 21: the pill of design D fills with it).
describe("full scan progress on the Full scan pill", function()
	local ns, env, T, clock
	local N = 400
	local loaded

	-- a frame of our own for the button: methods record their last call
	local function Fake()
		local o = { calls = {} }
		return setmetatable(o, { __index = function(t, k)
			return function(_, ...)
				t.calls[k] = { ... }
				if k == "CreateTexture" or k == "CreateFontString" then return Fake() end
				if k == "IsMouseOver" then return false end
			end
		end })
	end

	before_each(function()
		clock, loaded = 0, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			e.CreateFrame = function() return Fake() end
			-- every call is five milliseconds later: reading and evaluating take several frames
			e.debugprofilestop = function() clock = clock + 5; return clock end
			e.C_AuctionHouse = {
				MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
				ReplicateItems = function() end,
				GetNumReplicateItems = function() return N end,
				IsThrottledMessageSystemReady = function() return true end,
				GetReplicateItemLink = function() return nil end,
				-- auction i: item 7000 + i; every odd item has no data until it is loaded
				GetReplicateItemInfo = function(i)
					local id = 7000 + i
					local all = i % 2 == 0 or loaded[id] == true
					return nil, nil, 1, 1, true, 1, 0, 0, 0, 500, 0, false, nil, "Seller", nil, 0, id, all
				end,
			}
		end)
		for i = 0, N - 1 do env.items[7000 + i] = { name = "Item " .. i, sell = 1000, stack = 20, equipLoc = "" } end
		env.now = 5000 -- GetTime(): seconds since the computer started
		T = ns.test
		T.Init()
		T.handlers.AUCTION_HOUSE_SHOW()
	end)

	it("rises from 0 to the end without going back and fills the pill several times a second", function()
		local f = Fake()
		f.art = "art/"
		local b = ns.BuildFullPill(f, nil)
		local onUpdate = b.calls.SetScript and b.calls.SetScript[2]
		assert.is_function(onUpdate)
		rawset(b, "tick", 0) -- the fake frame answers unknown fields with a function
		local paints = {}
		local paint = b.Paint
		b.Paint = function(self)
			paint(self)
			paints[#paints + 1] = { at = env.now, state = self.state, share = self.share }
		end

		ns.db.fullRead = N -- the last scan: the share is counted from the start, while the list still arrives
		T.StartFull()
		T.handlers.REPLICATE_ITEM_LIST_UPDATE()
		local full = T.Full()
		local shares, seen, t0 = {}, {}, nil
		local ticks = 0
		while full.active and ticks < 2000 do
			env.now = env.now + 0.05 -- one frame
			ticks = ticks + 1
			if full.phase == "loading" then
				-- the client loads 20 items per frame
				local n = 0
				for i = 1, N - 1, 2 do
					if not loaded[7000 + i] and n < 20 then loaded[7000 + i] = true; n = n + 1 end
				end
				for id in pairs(loaded) do if full.pend and full.pend[id] then full.ready[id] = true end end
			end
			T.FullTick(env.now)
			onUpdate(b, 0.05)
			if full.active then
				local state, v = ns.FullRoundState()
				if state == "run" and v then
					t0 = t0 or env.now
					shares[#shares + 1] = v
					seen[full.phase] = true
				end
			end
		end
		assert.is_false(full.active)
		assert.is_true(seen.arriving and seen.loading and seen.finishing)

		-- monotonic, from 0 up to nearly 1, with many values in between
		assert.is_true(shares[1] < 0.3)
		assert.is_true(shares[#shares] >= 0.97)
		local distinct, last = 0, -1
		for _, v in ipairs(shares) do
			assert.is_true(v >= last, "the share went back")
			assert.is_true(v <= 1)
			if v > last then distinct = distinct + 1 end
			last = v
		end
		assert.is_true(distinct >= 8)

		-- the pill: at least 4 paints a second while running, its fill never going back
		local runCalls, lastShare = 0, -1
		for _, c in ipairs(paints) do
			if c.at >= t0 and c.state == "run" then
				runCalls = runCalls + 1
				assert.is_true(c.share >= lastShare, "the fill went back")
				lastShare = c.share
			end
		end
		local seconds = math.max(ticks * 0.05 - (t0 - 5000), 0.05)
		assert.is_true(runCalls / seconds >= 4, ("only %d paints in %.2f s"):format(runCalls, seconds))
		-- right after the end: full, with the tick
		b:Paint()
		assert.equal("done", b.state)
		assert.equal(1, b.share)
		assert.equal("Full scan done", b.label)
	end)
end)
