local wow = require("tests.helpers.wow")

-- Price sharing in game (Comm.lua): messages, other players' prices and finds, sending rules.
describe("price sharing in game", function()
	local ns, env, Comm, sent, today

	local function B(n) return ns.Comm.B36(n) end

	before_each(function()
		sent = {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Export.lua", "Community.lua", "Comm.lua" }, function(e)
			e.VendorFloorDB = {}
			e.GetRealmName = function() return "" end
			e.UnitFullName = function() return "Bencepo", "Balachnie" end
			e.UnitName = function() return "Bencepo" end
			e.GetCurrentRegionName = function() return "EU" end
			e.UnitFactionGroup = function() return "Horde" end
			e.Ambiguate = function(name) return (name:gsub("%-.*$", "")) end
			e.InCombatLockdown = function() return false end
			e.IsInInstance = function() return false end
			e.GetChannelName = function(name) return name == "VendorFloorHorde" and 5 or 0 end
			e.JoinTemporaryChannel = function() end
			e.C_ChatInfo = { RegisterAddonMessagePrefix = function() end,
				SendAddonMessage = function(prefix, msg, kind, id) sent[#sent + 1] = { prefix, msg, kind, id }; return 0 end }
		end)
		ns.test.Init()
		Comm = ns.Comm
		Comm.Reset()
		ns.db.peerShare = true
		today = math.floor(os.time() / 86400)
		for id, name in pairs({ [2589] = "Linen Cloth", [2592] = "Wool Cloth", [4338] = "Mageweave Cloth", [2770] = "Copper Ore" }) do
			env.items[id] = { name = name, sell = 10, stack = 20 }
		end
		env.items[1234] = { name = "Old Sword", sell = 500, equipLoc = "INVTYPE_WEAPON", classID = 2 }
	end)

	local function price(sender, id, m, l, day)
		Comm.OnMessage("1P" .. B(day or today) .. " " .. B(id) .. "," .. B(m) .. "," .. B(l), sender)
	end

	it("encodes numbers in base 36 and packs messages of at most 250 characters", function()
		assert.equal("0", B(0))
		assert.equal("zz", B(1295))
		assert.equal(1295, tonumber(B(1295), 36))
		local entries = {}
		for i = 1, 100 do entries[i] = B(100000 + i) .. "," .. B(123456789) .. "," .. B(98765432) end
		local out = Comm.Pack("1P" .. B(today) .. " ", entries, {})
		assert.is_true(#out > 1)
		local count = 0
		for _, m in ipairs(out) do
			assert.is_true(#m <= 250)
			assert.equal("1P", m:sub(1, 2))
			for _ in m:gmatch("%w+,%w+,%w+") do count = count + 1 end
		end
		assert.equal(100, count)
	end)

	it("uses a shared price only from 3 players, as the median of their prices", function()
		price("Ann-Balachnie", 2589, 100, 80)
		price("Bob-Balachnie", 2589, 120, 90)
		assert.is_nil(ns.PeerPrice(2589))
		price("Cid-Balachnie", 2589, 110, 70)
		assert.same({ 110, 80, 3 }, { ns.PeerPrice(2589) })
		-- the community price prefers it to the shipped data
		assert.same({ 110, 80, 3 }, { ns.CommunityPrice(2589) })
	end)

	it("keeps one price per player, the newest", function()
		price("Ann-Balachnie", 2589, 100, 80, today - 1)
		price("Ann-Balachnie", 2589, 300, 250, today)
		price("Ann-Balachnie", 2589, 50, 40, today - 2)
		price("Bob-Balachnie", 2589, 300, 200)
		assert.is_nil(ns.PeerPrice(2589)) -- still 2 players
		price("Cid-Balachnie", 2589, 300, 260)
		assert.equal(300, (ns.PeerPrice(2589)))
	end)

	it("leaves out prices far from the median", function()
		price("Ann-Balachnie", 2592, 100, 90)
		price("Bob-Balachnie", 2592, 110, 90)
		price("Cid-Balachnie", 2592, 105, 90)
		price("Dan-Balachnie", 2592, 99999999, 99999999)
		assert.same({ 105, 90, 3 }, { ns.PeerPrice(2592) })
	end)

	it("ignores its own messages, gear, old days, other versions and broken entries", function()
		for _, who in ipairs({ "Bencepo-Balachnie", "Ann-Balachnie", "Bob-Balachnie" }) do price(who, 4338, 100, 90) end
		assert.is_nil(ns.PeerPrice(4338)) -- own message not counted
		for _, who in ipairs({ "Ann-Balachnie", "Bob-Balachnie", "Cid-Balachnie" }) do price(who, 1234, 100, 90) end
		assert.is_nil(ns.PeerPrice(1234))
		for _, who in ipairs({ "Ann-Balachnie", "Bob-Balachnie", "Cid-Balachnie" }) do price(who, 2770, 100, 90, today - 10) end
		assert.is_nil(ns.PeerPrice(2770))
		Comm.OnMessage("2P" .. B(today) .. " " .. B(2770) .. ",2s,2s", "Dan-Balachnie")
		Comm.OnMessage("1P" .. B(today) .. " " .. B(2770) .. ",10,zz", "Dan-Balachnie") -- low above median
		Comm.OnMessage("1Pzzzz " .. B(2770) .. ",10,10", "Dan-Balachnie")
		assert.is_nil(ns.db.peers["Balachnie (EU)|Horde"].p[2770])
	end)

	it("takes no more than 400 entries from one player in 10 minutes", function()
		for batch = 0, 19 do
			local entries = {}
			for i = 1, 25 do entries[i] = B(10000 + batch * 25 + i) .. ",a,a" end
			Comm.OnMessage("1P" .. B(today) .. " " .. table.concat(entries, " "), "Spam-Balachnie")
		end
		local n = 0
		for _ in pairs(ns.db.peers["Balachnie (EU)|Horde"].p) do n = n + 1 end
		assert.equal(400, n)
	end)

	it("stores players only as a salted token, not by name", function()
		price("Ann-Balachnie", 2589, 100, 80)
		local list = ns.db.peers["Balachnie (EU)|Horde"].p[2589]
		assert.is_string(list[1])
		assert.is_nil(list[1]:find("Ann"))
		assert.is_string(ns.db.peerSalt)
	end)

	it("lists items other players find, from 2 players, for quick rounds", function()
		Comm.OnMessage("1F " .. B(2770) .. ",5 " .. B(2592) .. ",9", "Ann-Balachnie")
		Comm.OnMessage("1F " .. B(2770) .. ",3 " .. B(1234) .. ",9", "Bob-Balachnie")
		Comm.OnMessage("1F " .. B(1234) .. ",3", "Cid-Balachnie")
		assert.same({ 2770 }, ns.PeerHot()) -- gear is never taken
		local list = {}
		assert.equal(1, ns.CommunityHot(list, {}))
		assert.equal(2770, list[1].id)
		assert.is_true(list[1].community)
	end)

	it("gives a new character quick rounds from shared finds", function()
		local ids = { 2589, 2592, 4338, 2770, 2771 }
		env.items[2771] = { name = "Tin Ore", sell = 10, stack = 20 }
		local msg = {}
		for i, id in ipairs(ids) do msg[i] = B(id) .. ",4" end
		Comm.OnMessage("1F " .. table.concat(msg, " "), "Ann-Balachnie")
		Comm.OnMessage("1F " .. table.concat(msg, " "), "Bob-Balachnie")
		ns.test.handlers.AUCTION_HOUSE_SHOW()
		assert.is_true(ns.test.StartQuick())
		assert.equal(1, ns.test.Scan().quick)
	end)

	it("receives nothing while sharing is off", function()
		ns.db.peerShare = false
		price("Ann-Balachnie", 2589, 100, 80)
		assert.is_nil(ns.db.peers)
		assert.same({}, ns.PeerHot())
	end)

	it("sends its own prices on the faction channel, spaced out, never in combat", function()
		Comm.Join()
		ns.ShareSide("Horde")
		ns.ShareRecord(ns.PlainKey(2589), 120, 100)
		ns.ShareRecord(ns.PlainKey(1234), 999, 900) -- gear: not recorded, not sent
		Comm.Pump() -- the request for prices goes first
		assert.equal("1Q", sent[1][2])
		assert.same({ "VendorFloor", "CHANNEL", 5 }, { sent[1][1], sent[1][3], sent[1][4] })
		env.InCombatLockdown = function() return true end
		Comm.Pump()
		assert.equal(1, #sent)
		env.InCombatLockdown = function() return false end
		Comm.Pump() -- too soon after the last message
		assert.equal(1, #sent)
		Comm.Reset()
		Comm.Join()
		ns.ShareRecord(ns.PlainKey(2592), 50, 40)
		Comm.Pump() -- "1Q" again after the reset
		local now = os.time
		env.time = function() return now() + 3 end
		Comm.Pump() -- top finds (none) then prices
		local msg = sent[#sent][2]
		assert.equal("1P" .. B(today) .. " " .. B(2592) .. "," .. B(50) .. "," .. B(40), msg)
		env.time = now
	end)

	it("sends nothing while sharing is off", function()
		ns.db.peerShare = false
		Comm.Join()
		ns.ShareSide("Horde")
		ns.ShareRecord(ns.PlainKey(2589), 120, 100)
		Comm.Pump()
		assert.equal(0, #sent)
	end)

	it("answers a request only when fewer than two players answered already", function()
		ns.ShareSide("Horde")
		ns.ShareRecord(ns.PlainKey(2589), 120, 100)
		Comm.Join()
		Comm.Pump() -- own "1Q"
		local now = os.time
		Comm.OnMessage("1Q", "New-Balachnie")
		Comm.OnMessage("1S", "Ann-Balachnie")
		Comm.OnMessage("1S", "Bob-Balachnie")
		env.time = function() return now() + 20 end
		local q = Comm.Queue()
		for i = #q, 1, -1 do q[i] = nil end
		Comm.Pump()
		for _, m in ipairs(Comm.Queue()) do assert.not_equal("1S", m) end
		env.time = now
	end)

	it("queues no answer while it cannot send (combat, instance) (#68)", function()
		ns.ShareSide("Horde")
		ns.ShareRecord(ns.PlainKey(2589), 120, 100)
		Comm.Join()
		Comm.Pump() -- own "1Q"
		local now = os.time
		Comm.OnMessage("1Q", "New-Balachnie")
		env.time = function() return now() + 20 end
		env.IsInInstance = function() return true end
		local q = Comm.Queue()
		for i = #q, 1, -1 do q[i] = nil end
		Comm.Pump()
		assert.is_nil(Comm.Queue()[1])
		env.time, env.IsInInstance = now, function() return false end
	end)

	it("lets the player switch sharing on and off", function()
		ns.db.peerShare = nil
		ns.SetPeerShare(true)
		assert.is_true(ns.db.peerShare)
		assert.is_true(ns.db.peerAsked)
		ns.SetPeerShare(false)
		assert.is_false(ns.db.peerShare)
	end)

	it("prunes old entries", function()
		price("Ann-Balachnie", 2589, 100, 80, today - 6)
		ns.db.peers["Balachnie (EU)|Horde"].p[2589][4] = today - 8
		Comm.Prune()
		assert.is_nil(ns.db.peers["Balachnie (EU)|Horde"])
	end)

	it("counts the players sharing now and in the last 7 days", function()
		assert.same({ 0, 0 }, { ns.PeerCounts() })
		price("Ann-Balachnie", 2589, 100, 80)
		price("Bob-Balachnie", 2589, 110, 90)
		price("Ann-Balachnie", 2592, 50, 40) -- same player twice
		Comm.OnMessage("1Q", "New-Balachnie") -- asks, sends no prices yet
		price("Bencepo-Balachnie", 4338, 10, 10) -- own message
		local online, week = ns.PeerCounts()
		assert.equal(3, online)
		assert.equal(3, week) -- at least the players online
		price("Old-Balachnie", 2770, 10, 10, today - 8) -- too old for the store
		assert.equal(4, (ns.PeerCounts())) -- but heard now
		ns.db.peerShare = false
		assert.same({ 0, 0 }, { ns.PeerCounts() })
	end)
end)
