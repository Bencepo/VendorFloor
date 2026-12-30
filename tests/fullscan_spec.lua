local wow = require("tests.helpers.wow")

-- The full scan (every auction at once): continuous mode, a list from another addon,
-- an unanswered request.
describe("full scan", function()
	local ns, env, T, db, replicated, requests, ready

	before_each(function()
		replicated, requests, ready = 0, 0, true
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			e.C_AuctionHouse = {
				MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
				ReplicateItems = function() requests = requests + 1 end,
				GetNumReplicateItems = function() return replicated end,
				IsThrottledMessageSystemReady = function() return ready end,
			}
		end)
		T = ns.test
		T.Init()
		db = ns.db
		T.handlers.AUCTION_HOUSE_SHOW()
	end)

	it("starts from the button and asks the auction house once", function()
		T.StartFull()
		assert.is_true(T.Full().active)
		assert.equal("waiting", T.Full().phase)
		assert.equal(1, requests)
	end)

	it("the click wins over a running scan", function()
		T.Scan().active = true
		T.StartFull()
		assert.equal(1, requests)
		assert.is_false(T.Scan().active)
		assert.is_true(T.Full().active)
	end)

	it("waits until a running search is answered", function()
		ready = false
		T.StartFull()
		assert.equal(0, requests)
		assert.equal("sending", T.Full().phase)
		env.now = 1
		T.FullTick(env.now)
		assert.equal(0, requests)
		assert.equal("run", (ns.FullRoundState()))
		ready = true
		env.now = 2
		T.FullTick(env.now)
		assert.equal(0, requests) -- never without a click
		assert.equal("again", (ns.FullRoundState()))
		T.StartFull()
		assert.equal(1, requests)
		assert.equal("waiting", T.Full().phase)
	end)

	it("lets the other searches go on when no second click comes", function()
		db.lastFull, ready = 1000, false
		T.StartFull()
		env.now = 13
		T.FullTick(env.now)
		assert.is_false(T.Full().active)
		assert.is_false(ns.FullFirst())
		assert.equal(1000, db.lastFull)
	end)

	it("the mouse on the button keeps the line free, for a few seconds", function()
		local sent = 0
		ns.FullHover(true)
		ns.Send(function() sent = sent + 1 end)
		ns.FlushSend()
		assert.equal(0, sent)
		env.now = 7
		ns.FlushSend()
		assert.equal(1, sent)
	end)

	it("nothing else goes out before the request is answered", function()
		local sent = 0
		T.StartFull()
		ns.Send(function() sent = sent + 1 end)
		env.now = 1
		ns.Tick()
		assert.equal(0, sent)
		replicated = 500
		T.handlers.REPLICATE_ITEM_LIST_UPDATE()
		ns.Tick()
		assert.equal(1, sent)
	end)

	it("notes when each step was reached", function()
		T.StartFull()
		replicated, env.now = 500, 4
		T.handlers.REPLICATE_ITEM_LIST_UPDATE()
		env.now = 6.5
		T.FullTick(env.now)
		assert.equal("sent 0.0, answer 4.0, list complete 6.5", table.concat(ns.fullTimes, ", "))
	end)

	it("gives up after 10 seconds without an answer, the next click asks anew", function()
		-- Ben, Dec 30: two requests without an answer, the third got through at once
		T.StartFull()
		env.now = 9
		T.FullTick(env.now)
		assert.equal("run", (ns.FullRoundState()))
		env.now = 11
		T.FullTick(env.now)
		assert.is_false(T.Full().active)
		assert.equal("ready", (ns.FullRoundState()))
		-- it comes after all: noted for the log
		ns.ReadForeignFull = function() end
		env.now = 14
		T.handlers.REPLICATE_ITEM_LIST_UPDATE()
		assert.matches("an answer after all, 3 s after giving up", table.concat(db.fullLog, "\n"))
		T.StartFull()
		assert.equal(2, requests)
		assert.equal("run", (ns.FullRoundState()))
	end)

	it("never takes the list of its own last scan for an answer", function()
		ns.fullListRead, replicated = 500, 500
		T.StartFull()
		env.now = 7
		T.FullTick(env.now)
		assert.equal("waiting", T.Full().phase)
	end)

	it("a dropped request asks for another click at once", function()
		T.StartFull()
		T.handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED()
		env.now = 1
		T.FullTick(env.now)
		assert.equal(1, requests)
		assert.equal("again", (ns.FullRoundState()))
		T.StartFull()
		assert.equal(2, requests)
	end)

	it("is never started by continuous mode", function()
		db.loop, db.tab, db.lastFull = true, "vendor", nil
		pcall(T.NextRound)
		assert.equal(0, requests)
		assert.is_false(T.Full().active)
	end)

	it("reads the list of a full scan another addon started", function()
		replicated = 500
		T.handlers.REPLICATE_ITEM_LIST_UPDATE()
		assert.is_true(T.Full().active)
		assert.equal("arriving", T.Full().phase)
		assert.equal(0, requests)
	end)

	it("ignores a late list of its own scan", function()
		db.lastFull = env.time() - 60
		replicated = 500
		T.handlers.REPLICATE_ITEM_LIST_UPDATE()
		assert.is_false(T.Full().active)
	end)

	it("takes a new list at once when its event does not come", function()
		replicated = 300
		T.StartFull()
		env.now = 2
		T.FullTick(env.now)
		assert.equal("waiting", T.Full().phase)
		replicated, env.now = 500, 3
		T.FullTick(env.now)
		assert.equal("arriving", T.Full().phase)
	end)

	it("never reads its own last list again after a /reload", function()
		db.fullRead, replicated = 500, 500
		T.StartFull()
		env.now = 9
		T.FullTick(env.now)
		assert.equal("waiting", T.Full().phase)
	end)

	it("keeps what a scan went through over a /reload", function()
		T.StartFull()
		env.now = 11
		T.FullTick(env.now)
		local log = table.concat(db.fullLog, "\n")
		assert.matches("request 1 sent", log)
		assert.matches("no answer after 11 s", log)
		assert.is_number(db.fullAsked)
	end)

	it("reads a list already there when the auction house stays silent", function()
		replicated = 500
		T.StartFull()
		env.now = 7
		T.FullTick(env.now)
		assert.equal("waiting", T.Full().phase) -- the answer may still come
		env.now = 9
		T.FullTick(env.now)
		assert.equal("arriving", T.Full().phase)
	end)

	it("frees the 15 minutes again when the auction house never answers", function()
		db.lastFull = 1000
		T.StartFull()
		assert.is_true(db.lastFull > 1000)
		env.now = 11
		T.FullTick(env.now)
		assert.is_false(T.Full().active)
		assert.is_nil(T.Full().phase)
		assert.equal(1000, db.lastFull)
		assert.matches("did not answer", ns.statusText)
	end)

	it("frees the 15 minutes again when the auction house closes before the answer (#68)", function()
		db.lastFull = 1000
		T.StartFull()
		assert.equal("waiting", T.Full().phase)
		T.handlers.AUCTION_HOUSE_CLOSED()
		assert.equal(1000, db.lastFull)
		assert.is_nil(T.Full().phase) -- /vf debug no longer shows it as waiting
		ready = false -- not even sent yet
		T.handlers.AUCTION_HOUSE_SHOW()
		T.StartFull()
		assert.equal("sending", T.Full().phase)
		T.handlers.AUCTION_HOUSE_CLOSED()
		assert.equal(1000, db.lastFull)
	end)

	it("keeps the 15 minutes used once the list is arriving", function()
		db.lastFull = 1000
		T.StartFull()
		T.Full().phase = "arriving" -- the list has started to come
		T.handlers.AUCTION_HOUSE_CLOSED()
		assert.is_true(db.lastFull > 1000)
	end)
end)

describe("disenchant casts", function()
	it("without spell names only Disenchant itself counts", function()
		local ns = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			e.C_Spell = false
			e.InCombatLockdown = function() return false end
		end)
		local T = ns.test
		assert.is_true(T.IsDisenchantCast(13262))
		assert.is_false(T.IsDisenchantCast(133))
		assert.is_false(T.IsDisenchantCast(nil))
	end)
end)

describe("chat lines with positional specifiers", function()
	it("match like plain %s", function()
		local ns = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Sales.lua" }, function(e)
			e.VendorFloorDB = {}
		end)
		local P = ns.salesTest.Pattern
		assert.equal("Linen Cloth", ("Auction of Linen Cloth (1) sold."):match(P("Auction of %1$s (1) sold.")))
		assert.equal("Linen Cloth", ("Auction of Linen Cloth sold."):match(P("Auction of %s sold.")))
	end)
end)
