-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- First steps: four small callouts, one after the other, each with an arrow to the part
-- of the window it explains (Scan button, result list, action button, menu). The last one
-- asks to turn on price sharing in game. Shown the first time the VendorFloor tab opens;
-- Menu > How it works shows them again.

local _, ns = ...
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })

local W = 250

-- target: which part of the window; side: where the callout sits relative to it.
local STEPS = {
	{ target = "scan", side = "below", title = "Snipe",
		text = "Start sniping: VendorFloor keeps looking for auctions below what a vendor pays or their materials are worth." },
	{ target = "list", side = "below", title = "Check",
		text = "The best find stands on top, the next ones in this list. Click one: VendorFloor checks it against the live auctions." },
	{ target = "action", side = "above", title = "Buy",
		text = "Click this button to buy. Purchases come by mail: Collect purchases at the mailbox, Sell purchases at a merchant." },
	{ target = "menu", side = "belowright", title = "Share prices", share = true,
		text = "Turn on price sharing: VendorFloor players of your faction swap the auction prices they see, so your quick rounds start with the items that bring gold right now. The more players share, the better it works for everyone. Only item prices, no gold or purchases. Settings > Prices switches it off again." },
}

local box, step
local paused -- the step hidden while another side is shown

local function Target(ui, name)
	local S = ns.Snipe
	if S and S.panel and name ~= "menu" then return name == "scan" and S.go or name == "action" and S.best or S.list end
	if name == "scan" then return ui.scan end
	if name == "action" then return ui.action end
	if name == "menu" then return ui.menuRound or ui.menuBtn end -- the menu look hides menuBtn
	return ui.rows and ui.rows[1] or ui.body
end

-- Arrow: the game's tutorial arrow where it exists, else a plain arrow texture.
local function SetArrow(tex, down)
	local atlas = down and "NPE_ArrowDown" or "NPE_ArrowUp"
	if tex.SetAtlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
		tex:SetAtlas(atlas)
		tex:SetTexCoord(0, 1, 0, 1)
	else
		tex:SetTexture("Interface\\Buttons\\UI-MicroStream-Yellow")
		if down then tex:SetTexCoord(0, 1, 0, 1) else tex:SetTexCoord(0, 1, 1, 0) end
	end
end

local function Build(ui)
	local C = ns.C
	box = CreateFrame("Frame", nil, ui, "BackdropTemplate")
	ns.Flat(box, C.bg, C.gold)
	box:SetWidth(W)
	box:SetFrameStrata("DIALOG")
	box:SetFrameLevel(60)
	box:SetClampedToScreen(true)
	box:EnableMouse(true)

	box.count = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	box.count:SetPoint("TOPRIGHT", -32, -10)

	box.title = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	box.title:SetPoint("TOPLEFT", 12, -10)
	box.title:SetTextColor(unpack(C.gold))

	box.text = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	box.text:SetPoint("TOPLEFT", box.title, "BOTTOMLEFT", 0, -6)
	box.text:SetWidth(W - 24)
	box.text:SetJustifyH("LEFT")
	box.text:SetSpacing(2)

	box.next = ns.FlatButton(box, 80, 22, "primary")
	box.next:SetPoint("BOTTOMRIGHT", -10, 10)
	box.next:SetScript("OnClick", function() ns.IntroNext() end)

	box.later = ns.FlatButton(box, 80, 22)
	box.later:SetPoint("RIGHT", box.next, "LEFT", -6, 0)
	box.later:SetText(L["Not now"])
	box.later:SetScript("OnClick", function()
		if ns.db then ns.db.peerAsked = true end -- no question at the auction house; the settings still have it
		ns.IntroDone()
	end)

	box.skip = ns.FlatButton(box, 20, 18)
	box.skip:SetPoint("TOPRIGHT", -6, -6)
	box.skip:SetText("x")
	box.skip:SetScript("OnClick", function() ns.IntroDone() end)

	box.arrow = box:CreateTexture(nil, "OVERLAY")
	box.arrow:SetSize(32, 32)
	box:Hide()
end

local function ShowStep(i)
	local ui = ns.ui
	local s = STEPS[i]
	if not (ui and s) then return end
	local target = Target(ui, s.target)
	if not target then return end
	step = i
	box.title:SetText(L[s.title])
	box.text:SetText(L[s.text])
	box.count:SetText(("%d/%d"):format(i, #STEPS))
	box.next:SetText(s.share and L["Turn on"] or i < #STEPS and L["Next"] or L["Got it"])
	box.later:SetShown(s.share and true or false)
	box:SetHeight(10 + 14 + 6 + math.max(box.text:GetStringHeight() or 0, 42) + 12 + 22 + 10)

	box:ClearAllPoints()
	box.arrow:ClearAllPoints()
	if s.side == "belowright" then
		-- the arrow, 40 from the box's right edge, under the middle of the target
		box:SetPoint("TOPRIGHT", target, "BOTTOMRIGHT", 40 - (target:GetWidth() or 80) / 2, -22)
		box.arrow:SetPoint("BOTTOM", box, "TOPRIGHT", -40, -6)
		SetArrow(box.arrow, false)
	elseif s.side == "above" then
		box:SetPoint("BOTTOMRIGHT", target, "TOPRIGHT", 0, 30)
		box.arrow:SetPoint("TOP", box, "BOTTOMRIGHT", -40, 2)
		SetArrow(box.arrow, true)
	else
		box:SetPoint("TOPLEFT", target, "BOTTOMLEFT", 0, -22)
		box.arrow:SetPoint("BOTTOM", box, "TOPLEFT", 40, -6)
		SetArrow(box.arrow, false)
	end
	box:Show()
end

function ns.IntroNext()
	if step and STEPS[step].share and ns.SetPeerShare then ns.SetPeerShare(true) end
	if step and step < #STEPS then ShowStep(step + 1) else ns.IntroDone() end
end

function ns.IntroDone()
	if ns.db then ns.db.introSeen = true end
	step, paused = nil, nil
	if box then box:Hide() end
end

-- The callouts point at the Profit side: on Buy and Sell they are put away until it shows again
-- (ns.UpdateSideControls).
function ns.IntroSide()
	if ns.Side() ~= "buy" then
		if box and box:IsShown() then
			paused = step
			box:Hide()
		end
	elseif paused then
		local i = paused
		paused = nil
		ShowStep(i)
	elseif ns.ui and ns.ui:IsShown() then
		ns.ShowIntro()
	end
end

-- force: show it again (menu), on the Profit side. Without: only until the player has finished or
-- closed it, and only once that side shows.
function ns.ShowIntro(force)
	local ui = ns.ui
	if not ui or not ns.db then return end
	if not force and ns.db.introSeen then return end
	if ns.Side and ns.Side() ~= "buy" then
		if not force then return end
		ns.SetSide("buy")
	end
	paused = nil
	if not box then Build(ui) end
	ShowStep(1)
end
