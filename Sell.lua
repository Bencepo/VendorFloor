-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Sell tab (#96): what you hold to post on the auction house, and the lowest price that
-- brings back what it cost (the break-even). Below it an item is held, not dumped.

local _, ns = ...
local GetItemInfo = ns.GetItemInfo
local select = select
local ceil, floor, max = math.ceil, math.floor, math.max
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local AH_CUT = ns.AH_CUT or 0.95 -- what a sale brings after the 5% cut

-- A Market Flips purchase still to sell: units, the price paid per unit and the market value
-- per unit when it was bought (before the cut). nil when VendorFloor bought none of it as a flip.
function ns.FlipHolding(id)
	local f = db and db.flipBought and db.flipBought[id]
	if not (f and (f.units or 0) > 0) then return nil end
	return f.units, floor((f.cost or 0) / f.units + 0.5), floor((f.value or 0) / f.units / AH_CUT + 0.5)
end

-- What a vendor pays for one unit; 0 when the merchant refused it (#56).
local function VendorPrice(id)
	local sell = select(11, GetItemInfo(id)) or 0
	if sell > 0 and ns.NoVendor and ns.NoVendor(id, true) then return 0 end
	return sell
end

-- The lowest unit price at which posting `units` of the item loses nothing: after the cut it
-- brings back the deposit and, for a flip purchase, the price paid, otherwise what a vendor
-- pays (no point posting what the vendor takes for more). Returns the price and its basis:
-- "flip" or "vendor".
function ns.BreakEven(id, deposit, units)
	units = max(floor(units or 1), 1)
	local _, paid = ns.FlipHolding(id)
	local unit, basis = paid, "flip"
	if not unit then unit, basis = VendorPrice(id), "vendor" end
	local need = unit * units + max(deposit or 0, 0)
	if need <= 0 then return 0, basis end
	return ceil(need / units / AH_CUT), basis
end

-- Held, not posted: the price is below the break-even.
function ns.SellHold(price, breakEven)
	return (price or 0) < (breakEven or 0)
end
