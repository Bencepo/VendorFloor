local wow = require("tests.helpers.wow")

-- Round 21 (Ben, Dec 25, design D of the canvas board VFFullScan): the Full scan button in the
-- header is a pill of 138 x 28 px reading "Full scan". Running: the accent fills it from the left
-- with "Full scan 42 %" in the text; cooldown: a dim fill and "Full scan 12:34"; done: full, with a
-- tick. It sits between the sharing pill and the gear.
describe("Round 21: the Full scan pill", function()
	local ns, env, db, T

	-- frames and regions that keep what they are given: text, size, points, shown, texture
	local function Fake()
		local o = { calls = {}, points = {}, shown = true }
		function o.SetText(self, t) self.txt = t end
		function o.GetText(self) return self.txt end
		function o.GetStringWidth(self) return #(self.txt or "") * 6 end
		function o.SetWidth(self, w) self.w = w end
		function o.GetWidth(self) return self.w or 0 end
		function o.SetSize(self, w, h) self.w, self.h = w, h end
		function o.SetPoint(self, ...) self.points[#self.points + 1] = { ... } end
		function o.ClearAllPoints(self) self.points = {} end
		function o.Show(self) self.shown = true end
		function o.Hide(self) self.shown = false end
		function o.IsShown(self) return self.shown end
		function o.SetTexture(self, t) self.tex = t end
		function o.SetTexCoord(self, ...) self.coord = { ... } end
		function o.SetVertexColor(self, ...) self.color = { ... } end
		function o.SetEnabled(self, on) self.enabled = on end
		return setmetatable(o, { __index = function(t, k)
			return function(_, ...)
				t.calls[k] = { ... }
				if k == "CreateTexture" or k == "CreateFontString" then return Fake() end
				if k == "IsMouseOver" then return false end
			end
		end })
	end

	-- the filled width: the shown pieces of the fill
	local function Filled(b)
		local w = 0
		for _, t in ipairs(b.fill) do if t.shown then w = w + t.w end end
		return w
	end

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			e.CreateFrame = function() return Fake() end
			e.C_AuctionHouse = {
				ReplicateItems = function() end,
				IsThrottledMessageSystemReady = function() return true end,
			}
		end)
		env.now = 5000
		T = ns.test
		T.Init()
		db = ns.db
		T.handlers.AUCTION_HOUSE_SHOW()
	end)

	local function Pill()
		local f = Fake()
		f.art = "art/"
		return ns.BuildFullPill(f, nil)
	end

	it("is 138 x 28 px and reads Full scan in the accent colour while ready", function()
		db.lastFull = nil
		local b = Pill()
		assert.equal(138, b.w)
		assert.equal(28, b.h)
		assert.equal("ready", b.state)
		assert.equal("Full scan", b.text.txt)
		assert.equal("art/scan", b.icon.tex)
		assert.equal(0, Filled(b))
		assert.is_true(b.enabled)
		local ac = ns.C.gold
		assert.same({ ac[1], ac[2], ac[3] }, { b.text.calls.SetTextColor[1], b.text.calls.SetTextColor[2], b.text.calls.SetTextColor[3] })
	end)

	it("fills from the left as far as the scan is: 0 %, 42 % and 100 % of the inside", function()
		db.lastFull = nil
		local b = Pill()
		T.StartFull()
		local full = T.Full()
		full.phase, full.count = "reading", 1000
		-- reading is the first 80 % of the share: 0.42 / 0.8 of the auctions read gives 42 %
		full.index = 0
		b:Paint()
		assert.equal("run", b.state)
		assert.equal(0, Filled(b))
		assert.equal("Full scan 0 %", b.text.txt)
		full.index = 525
		b:Paint()
		assert.equal("Full scan 42 %", b.text.txt)
		assert.equal(math.floor(136 * 0.42 + 0.5), Filled(b)) -- the inside: 138 - 2 px rim
		-- the round left end comes first; the right end only when full
		assert.is_true(b.fill[1].shown and b.fill[2].shown)
		assert.is_false(b.fill[3].shown)
		assert.is_false(b.enabled)
		-- done: full, a tick instead of the scan icon
		full.active = false
		full.doneAt = env.now
		b:Paint()
		assert.equal("done", b.state)
		assert.equal(136, Filled(b))
		assert.is_true(b.fill[3].shown)
		assert.equal("Full scan done", b.text.txt)
		assert.truthy(b.icon.tex:find("Check", 1, true))
		-- 5 seconds later: the cooldown
		env.now = env.now + 6
		b:Paint()
		assert.equal("wait", b.state)
	end)

	it("shows the time left and a dim fill for the part of the 15 minutes gone", function()
		local b = Pill()
		db.lastFull = env.time() - (15 * 60 - (12 * 60 + 34)) -- 12:34 left
		b:Paint()
		assert.equal("wait", b.state)
		assert.equal("Full scan 12:34", b.text.txt)
		local gone = 1 - (12 * 60 + 34) / 900
		assert.equal(math.floor(136 * gone + 0.5), Filled(b))
		assert.is_true(b.fill[1].color[4] < 0.2) -- dim
		assert.is_false(b.enabled)
	end)

	it("never cuts its text: a longer text makes it wider; compact uses only what it needs", function()
		local b = Pill()
		assert.equal(138, b.w) -- "Full scan 59:59" at 6 px a letter fits into 138
		local L = ns.L
		rawset(L, "Full scan %s", "A much longer translation of Full scan %s")
		b:Measure()
		assert.is_true(b.w > 138)
		assert.is_true(b.w >= #("A much longer translation of Full scan 100 %") * 6 + 14 + 6)
		rawset(L, "Full scan %s", nil)
		b:SetCompact(true)
		assert.is_true(b.w < 138)
		assert.is_true(b.w >= #("Full scan 59:59") * 6 + 14 + 6)
		b:SetCompact(false)
		assert.equal(138, b.w)
	end)

	it("sits between the sharing pill and the gear in the header", function()
		local src = assert(io.open("Window.lua")):read("*a")
		assert.truthy(src:find('f.fullPill:SetPoint("RIGHT", menu, "LEFT", -8, 0)', 1, true))
		assert.truthy(src:find('menu:SetPoint("RIGHT", head, "RIGHT", -48, 0)', 1, true))
		-- the sharing pill stays in the header, after the side switch and the scan mark (Sides.lua)
		local sides = assert(io.open("Sides.lua")):read("*a")
		assert.truthy(sides:find('self:SetPoint("LEFT", anchor, "RIGHT", 10, 0)', 1, true))
	end)
end)
