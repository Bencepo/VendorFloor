# VendorFloor scan API (version 1)

VendorFloor shares its auction house data with other addons through the global `VendorFloorAPI`.
Your addon can use VendorFloor's full scan instead of running its own, and VendorFloor tells you
when a new scan or new prices are there.

Add `## OptionalDeps: VendorFloor` to your .toc and check that the table is there:

```lua
local VF = VendorFloorAPI
if VF and VF.version >= 1 then
	-- ...
end
```

The contract only grows: names, arguments and returns of version 1 stay as they are.

## Functions

### `VF.GetScanInfo()`

Returns `nil` when no full scan finished in this session. Otherwise it returns
`{ time = epoch seconds, count = auctions in the list, keys = entries, complete = bool, missing = n }`.
`complete` is false when some auctions were left out because their item data never loaded; `missing`
says how many (0 for a complete scan). VendorFloor stops waiting for the last half percent of a big
auction house, so a scan with a few missing auctions is normal: decide by `missing / count`, not by
`complete` alone.

### `VF.IterateScan(fn, filter)`

Calls `fn(e)` once for each entry of the last full scan of this session and returns how many entries
it visited (0 without a scan). `filter` is optional: `{ classID = 2 }` or `{ classID = { 2, 4 } }`.

Each entry `e` stands for one item key (item ID, item level, suffix, pet species):

| field | meaning |
| --- | --- |
| `itemID`, `itemLevel`, `itemSuffix`, `battlePetSpeciesID` | the auction house item key |
| `link` | the item link of one real auction, the cheapest one (bonus IDs, transmog source) |
| `minBuyout` | the cheapest buyout per unit, in copper |
| `quantity` | the units listed in total |
| `classID`, `subClassID` | the item class (`C_Item.GetItemInfoInstant`) |

The entries are VendorFloor's own tables: read them, do not change them. The loop never yields.
With many entries (a full scan can have tens of thousands), spread your own work over frames.

Only auctions with a buyout are summed. Your own auctions are left out, and so are items on
VendorFloor's ignore list. The summary is in memory only. It is not saved and is empty after a
reload until the next full scan.

### `VF.GetPrice(itemOrLink)`

Takes an item ID or an item link. For weapons and armour, pass a link: the item level and suffix
choose the item key. Returns `low, usual, source, age`:

- `low`: the current lowest price per unit. It comes from this session's full scan, or else from
  VendorFloor's latest low (up to 3 days old), or else from prices other VendorFloor players shared.
- `usual`: VendorFloor's usual price (median of the daily prices of the last two weeks), or the
  shared median price when VendorFloor has no history of the item.
- `source`: `"scan"`, `"history"` or `"shared"`, the place `low` came from. Without a `low` it is
  the place `usual` came from. It is `nil` when VendorFloor knows nothing about the item.
- `age`: seconds since `low` was seen (`nil` for shared prices).

### `VF.GetDisenchantValue(itemLinkOrID)`

The expected value of disenchanting one of these items, in copper: the value VendorFloor's item
tooltip shows (expected materials from its table and your own disenchants, at current material
prices, after the auction house cut and the deposits). It does not depend on the character's
Enchanting skill.

Returns `nil` when the item cannot be disenchanted (only green and blue weapons and armour can),
when its item data is not loaded yet (the call requests it: ask again later) or when no material
price is known. Added after the first version 1, so check that it is there:

```lua
local value = VF.GetDisenchantValue and VF.GetDisenchantValue(link)
```

The value changes with the material prices: ask again on `"PricesUpdated"`.

### `VF.RegisterCallback(owner, event, fn)` / `VF.UnregisterCallback(owner, event)`

`owner` is any value (your addon's table or name). Each owner has one function per event.
`UnregisterCallback(owner)` without an event removes all callbacks of the owner.

| event | arguments | when |
| --- | --- | --- |
| `"ScanDone"` | `info` (as `GetScanInfo()`) | one frame after a full scan's summary is complete |
| `"ScanProgress"` | `done, total` (auctions) | while a full scan is read, at most 5 times a second. Reading starts while the list still arrives: until it is complete `total` is an estimate (the length of the last full scan, or more) |
| `"PricesUpdated"` | none | after a full scan, after a batch of shared prices, after price checks; at most once per 5 seconds |

Every callback runs inside `pcall`. An error in your callback never stops VendorFloor or the other
addons. With `/run VendorFloorDB.apiDebug = true` VendorFloor writes the first error of each owner
and event to the chat.

## Example

```lua
local VF = VendorFloorAPI
if VF then
	VF.RegisterCallback("MyAddon", "ScanDone", function(info)
		VF.IterateScan(function(e)
			-- e.link, e.minBuyout, e.quantity ...
		end, { classID = { 2, 4 } })
	end)
	if VF.GetScanInfo() then
		-- a scan from earlier in this session is already there
	end
end
```
