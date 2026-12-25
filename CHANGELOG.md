# Changelog

## Unreleased

VendorFloor 2.0: a new look for every window, menu and settings in one window, buying with one key, new filters and settings, and fixes for taint, the watchlist, the ledger, the full scan, shared merchant refusals and the crafting tab.

### New

- Big finds at once (Ben: Profit sniping is about speed): a vendor find (below what a merchant pays; disenchant, flips, crafting and the watchlist wait for the round as before) with a profit of 25 silver or more, or priced at least 50 % below the value it is judged by (with at least 5 silver profit), is checked before the other candidates of the round and shown the moment its check confirms it: on top of the Vendor list, selected, with the find sound, the taskbar flash and a chat line, and the buy button ready for your one click (no second search). The round waits meanwhile and goes on where it stopped once you buy it, click another find, or after 20 seconds without a click; several big ones in a round come biggest first. VendorFloor still never buys on its own. Settings > Profit > Big finds: "Show big finds at once", "Big find: profit from" (25 s) and "or at least this far below its value" (50 %).
- Settings reorganised: a new first tab General (pages Auction house: Start on, Open VendorFloor, Small tab; Tooltip: "Values in item tooltips" above its lines), "Ask before buying far over usual" moved to Profit > Limits, Selling keeps the Sell tab, Bags and the purchases to sell, Sharing is now Prices (community prices, Auctionator and its history import, which moved from Flips), and the Minimap button moved to Look > General. Under Alerts each switch sits next to its sound.
- Target prices: VendorFloor remembers the sale price it counted with when you buy a Market Flip (7 days or until sold) or start crafts from the Crafting tab (48 hours or until posted). The Sell tab proposes that price, never below the break-even; when the market is lower it says "Market below your target" with a red arrow and leaves the decision to you.
- Crafting tab: click a recipe to choose how many to craft (suggested: about one day of sales of the product). The product opens first on the Buy side with "Buy ready-made: x, craft: y", so you can compare buying it with crafting it: buy it, or click "Skip: buy reagents" (bought ready-made in part, the reagents count only the crafts still missing). Then the missing reagents open one after the other, each bought with your click. Right-click opens a small menu: "Ignore this recipe" and "Ignored recipes (n)".
- Ignored recipes have a place of their own: the button "Ignored recipes (n)" on the crafting tab, always shown at the right end of the footer above Share (also with none ignored), where it covers neither the summary nor the status line, opens a list with each recipe's product icon, name and profession, "Restore" on each row and "Restore all". The Professions menu and the right-click menu open it too.
- Buy side, Search history tab, right after Search: every search with its term, filters (category, exact, level, rarity, usable) and when it ran. Click one to run it again on the Search tab, right-click to remove it, "Clear history" empties it. The recent searches no longer sit next to the Search button.
- Buy side, search box: suggestions while you type, your earlier searches first, then item names (the same list as the watchlist's item field). Up/Down choose, Enter takes one and searches it, Esc closes; Enter without a choice searches what you typed.
- Every extra window in VendorFloor's chosen style and window look: the watchlist, the ignore list, hidden on the Sell tab, ignored recipes, the item check for flips, the copy and info windows and the export have the header with the logo, the style's colours, buttons and fields, and follow opacity and background colour at once. With the style "Auction house (Blizzard)" they keep the game's frames.
- Item tooltip: the disenchant value of green and blue gear now shows on every character, also without Enchanting (Settings > General > Tooltip still turns it off).
- Buy side, category tree: the arrow at the right of a category (a little larger now) opens or closes it, nothing else. A click on a category or sub-category selects it as the search filter, in the accent colour and as a small chip next to the Search button, without searching yet: type a term and press Search or Enter, or press Search with an empty box to browse the category. A click on the selected row, a right-click or a click on the chip removes the filter. A double-click selects and searches at once. Closing a category keeps the sub-category inside it selected.
- Other addons can use VendorFloor's full scan and prices through `VendorFloorAPI` (see docs/API.md); TransmogSweep, Bonanza and ProfCD do, and update when a new scan or new prices arrive.
- Cheapest bag items (#100), for full bags: Menu > "Cheapest bag items", a key binding (Key bindings > AddOns > VendorFloor) or the link in the chat line below.
  - Your bag stacks, cheapest first, each valued with VendorFloor's own prices: vendor price, auction value after the 5% cut (not for soulbound items; Auctionator's prices where you use them) and, for characters with Enchanting, the disenchant value of green and blue gear. The highest value you can actually get counts; the row says which one, its tooltip shows all of them.
  - Sell (one click per stack, only at an open merchant), Delete (always asks first; an extra warning for rare items and better or stacks worth more than a limit you set) and Ignore ("Show ignored" brings them back).
  - Quest items and soulbound items without a vendor price are left out (Settings > Bags lists them if you want).
  - "Inventory is full": a chat line names your cheapest stack, with a link that opens the list (Settings > Bags, on by default).
  - Tooltip line "Worth most as" for stacks in your bags (Settings > Tooltip).
- Settings in tabs (BencepoUI 33): General, Buying, Profit, Selling, Flips, Alerts, Prices and Look. A centred header with the logo next to the name, What's new, Report a bug and Website as round buttons, and Export and Import at the bottom. Sections inside a tab are always open; the window opens on the tab you used last; a tab taller than the screen scrolls.
- Report a bug (round bug button in the settings header): a window with the link for a new issue and a report to copy: version, game client, language, the errors this addon caught (with how often) and its last steps. "Clear errors" empties the list.
- When this addon causes a Lua error, a small message says so once per error and session (never in combat); a click opens the report.
- What's new: after an update, once per version, a window lists the changes of that version. Switch "Show after an update" in it; the round sparkle button in the settings header opens it any time.
- Share settings: Export gives your settings as one line of text, Import takes such a line and shows each change ("setting: now -> new") before anything is applied. Window positions, histories and records are not part of it.
- Shared toolkit updated to BencepoUI 35: the round buttons in the settings header (What's new, Report a bug, Website) keep at least 14 px from the logo; with a long name they move closer to the edge and get a little smaller instead of touching it, the close button takes the same size.
- Long tabs in pages, picked with a small switch under the tabs: General (Auction house, Tooltip) and Selling (Sell tab, Bags). Each page fits without scrolling, the window opens on the page you used last, and the window is no longer as tall as the whole tab.
- Buy side, Waylaid tab (#101, #119): Waylaid Crates | Craftsman's Writs | Goal planner, VendorFloor's own code and prices.
  - Each writ's quest can be done once (since the Dec 8 hotfix): the planner takes every writ at most once and leaves out the ones you have done (the game's quest log, else your own turn-ins), so it picks many different writs, cheapest per reputation first. A writ done shows "done" in the list.
  - Where to hand in: every writ's NPC and zone (Wowhead's guide) and the faction camp for crates, in the row's tooltip, the writ list and the plan. The buy list is grouped by turn-in place, in the order of the route.
  - Writ routes: "Plan a short route" (on by default): among the writs that reach your goal for at most a quarter more than the cheapest plan, the turn-ins closest together near you are taken, then the stops are ordered as a route from where you stand (nearest first, then shortened): "1. Wetlands, 2. Arathi Highlands, …" in the buy list, and under the plan the stops with about how many zones of travel. The route goes by the turn-in NPCs' places in their zones (Wowhead's map data for 126 of 150 writs; the zone's centre for the rest). The total stays the real cost.
  - Net cost: the money a turn-in gives back comes off the cost. Craftsman's Writs give a Coin Pouch: until your own turn-in tells its value, the middle of the amounts players reported on Wowhead is used (24 of 150 writs; it varies with your level), marked with ~. Crates: the money a turn-in pays where Wowhead has it (4 of 30). Forged Delivery Receipts give no money. The planner uses the net cost with "Count cashback" on.
  - Forged Delivery Receipts cost an empty crate each: the planner counts the cheapest Waylaid Crate it can find (your bags first, else the auction house or a merchant) and puts it on the buy list under the receipts. Receipts are ranked with the writs by their cost per reputation.
  - Fast scan on the Crates and Writs pages starts a fresh price round with one auction house search per page ("Waylaid" for crates, "Craftsman's Writ" for writs), read page by page until the auction house has given every match: every crate or writ on sale gets its lowest price at once ("page 2, 31 of 150 on sale" with a bar), the ones not listed count as not on sale, without a search of their own (150 writs: one query plus its pages instead of 150 searches). Only when the auction house did not answer completely are the missing ones without a recent price searched one by one. Prices from it say "browse scan" in the tooltips (the cheapest auction; buying several still reads the item's auctions). Afterwards it asks whether to scan their materials too ("Also scan materials (n)": the ones without a recent price). The Goal planner scans the materials of the crates and writs it plans with.
  - Your reputation with Azeroth Commerce Authority / Durotar Supply and Logistics is read by the faction's ID, also with its header collapsed.
  - One row per crate or writ: materials, cost, cost per Merchant's Favor (sorted cheapest first) and net cost after cashback and pouches (a switch). A click opens every way to fill it, with listed and needed counts, price per unit, total, the "Best option" and the difference for the others. A click on a material opens its listings.
  - Every Waylaid Crate (30) and Craftsman's Writ (150) is known from the start, with what it asks for and what it gives, from Wowhead's data: you see the cost and the reputation before you accept a writ's quest. What your game shows wins: the items' tooltips, the delivery quests in your log and your own turn-ins (cashback, pouch value, favor and reputation). Each row's tooltip names where its requirements and its rewards come from (Wowhead, the item's tooltip, the quest log, your turn-ins). Sealed Journeyman's, Expert's and Artisan's Writs are random writs in a container and are not planned.
  - Merchant's Favor x / goal with a bar and the cost to the goal, a hint line for new delivery quests, "Fast scan" (one search for every crate or writ on sale; it waits while the Profit scan runs) and "Buy materials for best option".
  - Goal planner: an amount of Merchant's Favor or a reputation rank (Azeroth Commerce Authority / Durotar Supply and Logistics), what you have and what is missing, switches for crates, writs, cashback, the items in your bags and "Plan a short route", the cheapest steps first from what is listed now, crafting where it is cheaper than buying, Forged Delivery Receipts (15 favor -> 50 rep), total and cost per unit, "Save as shopping list" and "Buy materials". Legacy talents (Performance Bonus, Diplomat, Bartering) are read from the game where it tells, else set with a click; their numbers come from the community guides (estimates).
- Full scan button in the header, between the sharing pill and the gear: a pill reading "Full scan" with the scan symbol, in the accent colour while ready. One click reads every auction at once, as Auctionator's full scan does, in batches without freezing the game; while it runs the accent fills the pill from left to right with the share in its text ("Full scan 42 %", full only when it is done), for 5 seconds after the end it is full with a tick ("Full scan done"), and during the 15 minutes' wait a dim fill and "Full scan 12:34" show the time left. It updates the prices, the variants' DPS and the Waylaid prices. The tooltip shows the state, how far it is, the last full scan and the time left. In a narrow window the pill takes a smaller font first, so the sharing pill keeps its place in the header.
- Buy side, Shopping lists tab (#119): named lists of search terms with a price limit, level range, quality, exact name and quantity; search a whole list in one go; recent searches as chips (right-click keeps one as a favourite); import and export as a text of VendorFloor's own (VFSL1).
- Buy side, Price history tab (#119): a chart of the last 21 days (median as bars, the day's low as a line) and a table of the days, from VendorFloor's own price history. VendorFloor now keeps the lowest price of each day too.
- Tooltip lines (#119): Vendor, Auction (the most recent auction price VendorFloor saw, from your last full scan or search, with its age) and Disenchant (only for characters with Enchanting), in this order, on by default; Settings > Tooltip switches each line. No other auction lines (usual price, low, stack price, market value): they only confused.
- Three sides: Buy | Profit | Sell (#119). The switch sits next to the name in the header, the sharing pill right of it ("5 sharing": players whose prices came in today; a click opens Settings > Prices). The Full scan pill shows how far a full scan is; the gold "Scan running" dot and the footer's "Sharing prices: N players online" line are gone, the status line takes the whole footer row up to Share. In the style "Auction house (Blizzard)" the sharing pill sits in that footer row, left of Share.
  - Buy is the auction house itself: the game's own categories on the left (expand with a click, scroll with the wheel), a search box with your recent searches as chips (right-click a chip to remove it), the game's filters (level range, usable only, exact match, rarity). Results show what is on sale, VendorFloor's usual price ("–" without history) and the cheapest price each, with a small green arrow when below usual; every column sorts with a click. Click an item for its auctions, cheapest first.
  - Buying: a single auction per click ("Buy for 12g 40s", the cheapest is picked, click another row to buy that one), or stackable goods by amount ("Buy 5 for 12g 40s"; a click on a row takes every unit up to that price): the first click gets the price, the second confirms it. A question in VendorFloor's own popup comes only when the price per unit is far over the usual price (Settings > Profit > Limits > "Ask before buying far over usual", +50% by default, 0 never asks).
  - A search on Buy pauses a running Profit scan and starts it again a moment later; it waits for a Profit check or purchase in progress.
  - Profit is the former Buy side, unchanged: Vendor, Disenchant, Market Flips, Crafting, Watchlist with Scan, Full scan and Continuous. Players who update stay on it; a fresh install opens on Buy.
  - Keys: "Next side" (Buy, Profit, Sell) and one key per side. "Buy next find" works on Profit only.
  - Shopping lists, Price history and Waylaid are tabs of the Buy side.
- Sell › Statistics is new: Today, Week, Month or All; net profit with the change against the period before, what you sold, what you bought (flips and vendor finds), the average margin per flip, profit per day as bars (weeks for Month, months for All; hover for the day and the net) and your five best items. Export ledger on the page. Flip sales are counted per day from this version on.
- Sell tab: right-click an item > "Hide from this list" to hide it there for good. Menu > "Hidden on the Sell tab" shows it again.
- Settings > General > Auction house > "Start on": the side and page VendorFloor shows when you open the auction house: Last used (as before), Buy > Search, Profit, Sell > Sell or Sell > Your auctions. VendorFloor's tab is selected even when another addon (Auctionator) selects its own as the auction house opens; a click of yours on another tab right away is never undone.
- Settings > General > Auction house > "Open VendorFloor when the auction house opens": VendorFloor's tab also with Start on at Last used (then on the page you had open).
- Sell > Your auctions: a summary bar above the list. On sale (all your open auctions at your price), In the mail (auctions that sold, their gold on its way after the 5% cut) and the total, a bar in gold and green for both, how many auctions expire within the hour and when the next mail comes. Hover an amount for the items behind it.
- Your auctions: an auction someone undercut has a red row, so it stands out at a glance.
- Menu and settings are one window: "Menu" (or /vf menu) opens it. Your buy key, lists and tools (watchlist, ignore list, basket, statistics, your auctions and disenchants, export, purchase log, how it works) are on top and the settings in sections below.
- Buy with one key: the top of that window shows your key for "Buy next find" (or that none is set yet), a button that says where to set it and "Create buy macro". That makes a "VF Buy" macro (/vf buy) and puts it on your cursor for an action bar. Each press checks or buys the next find.
- /vf as a short command:
  - /vf alone shows or hides VendorFloor at the auction house.
  - /vf menu (or /vf settings) opens the menu.
  - /vfloor and /vendorfloor still work.
- Settings > Appearance > Style: Logo (gold, the default), Slate (blue grey), Graphite, Copper or Auction house (Blizzard). It applies after reloading the interface; VendorFloor offers to reload.
- Appearance > window look:
  - opacity and background colour of the addon's windows, applied at once (the settings window keeps its own colours and stays solid);
  - the background can be switched off entirely; the texts then get an outline so they stay readable;
  - an accent colour of your own, applied after a reload;
  - Reset look.
- New: Settings > Profit > "Minimum net profit (silver)" hides finds whose net profit, all units together, is lower (off by default). It works next to the minimum profit per unit and per bag slot. The same value can be typed into the new "Min. net profit" field in the auction house window, below "Min. profit/unit".
- The Profit column is split in two: "Per unit" (profit per unit; with several price levels the average) and "Net profit" (all units together). Both sort with a click on the header. The crafting tab shows "Per item" next to the profit per craft. Thanks, user_ca09ncaifdyo4ji5.
- New: Settings > Market Flips > "Market value window (days)" sets how many recent days the market value is the median of, from 7 to 14 (default 14, as before). After a patch that moves prices, a shorter window follows the new prices sooner. It applies to Auctionator's price history too. Thanks, BKMorpheus.
- New: Settings > Selling > Purchases > "Sell button at merchants" switches off the "Sell purchases" button next to the merchant window (on by default). Sales still count in the ledger, whether you sell by hand or with another addon. Thanks, BKMorpheus.
- Pick the sound for finds, watchlist finds and the ready cue (Settings > Alerts). Choose game sounds, or your own through SharedMedia addons; picking one plays it. Long lists scroll with the mouse wheel.
- Your auctions: VendorFloor now records how many units of an item you sell per day (from the sale mails) and shows it after 3 days ("sells about 4.3 a day"). Smart posting will build on it.
- Disenchant finds are valued more carefully:
  - They need a margin of their own on top of the minimum profit: Settings > Profit > "Disenchant: minimum margin in percent" (20% by default, 0 turns it off).
  - Materials count at their cheapest listing, never above their usual price, after their sell rate.
  - The deposits of material auctions that expire come off the value.
  - Materials beyond what the market holds near its low price count for less, down to half at three times that.
  - The disenchant table weighs less against your own results (5 disenchants instead of 10) once 5 of the same kind are recorded.
- At most 5 of an item in the disenchant basket until you have disenchanted 10 of it or of its kind. The units column shows what may still be bought ("2/7×"), the tooltip and the chat say why a purchase stops.
- Green armor of item level 41-50 is valued by recorded disenchants instead of the general table (at 41-45 about a fifth less Lesser Nether Essence and more Small Radiant Shards; 46-50 nearly unchanged).
- The tooltip of a disenchant find shows how its value comes about: the materials at the current low, each deduction with its amount (usual price, your sold price, sell rate, market depth, auction house cut, deposits), then the value, the price and the margin.
- Market Flips look at the whole listing, not only the cheapest auction. A flip sells only below the cheapest auction left once it is bought, so auctions count only when they lie clearly below the next price level (or the market value, if that is lower), and the profit counts that price. When the whole listing sits at its low, as after a price drop, there is no flip. The tooltip of a flip shows the next price level and the rules that kept it.
- Market Flips: "Check an item" on the Market Flips tab checks one item on demand. Type its name, shift-click it or enter its ID: VendorFloor searches its auctions and shows whether it is a flip, with the same breakdown as the tooltip (market value, next price level, the rules that keep or drop it, where the market value comes from). A flip is also listed on the tab.
- Settings > Market Flips: "Minimum days of price history" (5 by default, 3 to 14) keeps out thin markets, and "Grey items" (off by default) lets poor items be flips again.
- Market Flips count only what the market takes. A flip counts and buys only as many units as sell in 3 days: your own sales of the item per day where you sell it, else 10% of the units other players list on a day (recorded in the price history from now on). Units, profit and net profit count only those, the cheapest first. The tooltip says how many sell a day and from what. Settings > Market Flips > "Count what sells in (days)" sets the days (1 to 7).
- Market Flips follow a falling market. The market value is the lower of the usual median and the median of the last 3 days, so an old price the market has left no longer makes flips. The tooltip says when prices are falling. It applies to Auctionator's price history too.
- Market Flips skip thin listings: a listing needs at least 3 auctions by other players (Settings > Market Flips > "Minimum auctions by other players", 1 to 10).
- Market Flips no longer come from Auctionator's latest price alone. Without days of price history (VendorFloor's own or Auctionator's), the minimum days rule keeps the item out; the market value still shows in tooltips.
- Buy | Sell: a switch in the header shows the buying side (Vendor, Disenchant, Market Flips, Crafting, Watchlist) or the selling side (Sell, Your auctions, Statistics).
  - Each side keeps its tab, selection, scroll position and status line; switching back and forth changes nothing else.
  - A Buy scan, continuous mode included, keeps running while Sell is shown; a pulsing gold dot next to the switch says so. A Sell search or check waits until the scan stops, then goes out by itself.
  - On the Sell side the buy key buys nothing ("Switch to Buy to buy finds."); a purchase waiting for its click is let go when you switch.
  - Statistics shows the Market Flips totals and your auctions' sales in the window, as in Menu > Statistics.
  - Key binding "Switch Buy / Sell" (Key bindings > AddOns > VendorFloor). The side is remembered per character; Buy on first use.
- New Sell tab: post your items on the auction house from VendorFloor.
  - It lists everything in your bags the auction house takes, your Market Flips purchases first (flame icon).
  - Click an item to search its current low. The button then posts it at the suggested price: all units of a stackable good in one post, other items one per click. Nothing is ever posted without your click.
  - Suggested price for flips: the market value when bought, at most 10% above the current low; with the low above the market value, at the low. Other items: the current low, or the market value when nothing is listed. On WoW Forever the newest auction at the lowest price sells first, so a post at the current low needs no undercut.
  - Hold, don't dump: below the break-even (what you paid, or the vendor price, plus deposit and the 5% cut) the price shows "hold" in red and the button stays off. The tooltip shows the market value, current low, deposit, break-even, the price and the rule that set it.
  - Right-click an item for your own price. It is kept for that item until you clear it, and it posts even below the break-even.
  - Settings > Sell tab: duration (2, 8 or 24 hours as on WoW Forever, 24 by default, also on the tab), undercut (off by default; one step or a percent if you want one) and how far above the current low a flip may go.
  - Market Flips purchases you sell on the auction house now count in Statistics: "Market Flips" shows what they sold for after the cut and the profit, less the deposits of flip posts that expired. Read from the auction mail, so only after you open the mailbox. The vendor ledger stays as it was.
  - Everything you have of an item goes up: a commodity in one auction of its whole quantity (all your stacks), other items one auction per click, the button staying on the item ("Post 1 of 12") until every copy is posted. The tooltip still shows what you sell per day and what others list near the low.
  - A floor per item: by default the higher of the break-even and 80% of the market value. Below it the item shows "hold" in red with the reason. Shift-right-click an item (or its right-click menu) sets your own floor.
  - Post next (Settings > Sell tab, on by default): after a post, the next item in the list that is not held is selected and its current low searched. Posting it still takes your click.
  - The tooltip of an item shows how many you sell per day (from your sale mails, after 3 days) and, after its search, how many units other players list near the low.
  - "Your auctions" (a tab of the Sell side) shows your running auctions: your price per unit, the lowest price of other players, by how much you are undercut and the time left. Undercut means someone is cheaper than you. At the same price yours shows "matched" in yellow, and the tooltip says how many others sell at that price; for single items also how many of them are newer (those sell first). Your own and your warband's listings do not count.
  - The big button reads "Check for undercuts": it searches each of your items once, one after another, and marks the undercut auctions in red with the seller on mouseover. Then it reads "Cancel next undercut (n)" and cancels them one per click. Select an auction and the button cancels that one instead; click it again to deselect. Nothing is ever cancelled on its own. It shows the deposit you lose; a cancelled post of a Market Flips purchase takes its deposit off the flip profit.
- Settings > Prices > Auctionator > "Import Auctionator history" copies Auctionator's price history of the realm you are on (daily lows and listed amounts) into VendorFloor's own, so Market Flips keep their days without Auctionator. Days VendorFloor already has keep its own reading; Auctionator's data is only read. The note next to the button shows when it ran and how many items and days it took.
- Disenchant values count materials that do not sell at once as posted again: the full price, less the deposits of the extra posts (by your sell rate, at least 30%), instead of the price times your sell rate. The market depth now counts the listings up to the usual price, not only those near the low.
- Buy side search: the results show the required level (Lvl) and, for weapons, the DPS, read from the game and kept per item; both columns sort with a click, as in the game's auction house. The DPS column appears when a result is a weapon.
- Buy side search: right-click the rarity filter or the results header for a list of rarities, each in its item quality colour; the filter button shows the one picked in that colour too. Picking one runs the shown search again.
- Waylaid, Goal planner: "Find the cheapest way" works it out in one click, on the Goal planner itself, with a progress bar: it looks up the Waylaid crates and Craftsman's Writs on sale, reads what each asks for from its tooltip, prices the crates and the materials worth it in one queue of searches (the cheapest candidates from the prices known, plus the ones not priced yet) and shows the cheapest plan, talents counted. The plan now buys the crate or writ too (from your bags first, with "Use items in your bags"). Prices read are kept for the session, so a second click is instant. "Buy materials" opens the listings of the crates and materials; every purchase stays one click.
- Crafting info in the game's profession window, under the reagents of the recipe shown (and under Auctionator's own crafting lines when you use Auctionator, so the two never overlap; long texts get a smaller font instead of being cut): "To Craft" (the reagents at VendorFloor's prices, each from the cheaper source, auction house or merchant), "Profit" (what the product brings after the auction house cut, minus that, or "(no price data)") and "Search", which opens VendorFloor's Buy side with the product first (marked "Product" with what crafting one costs, to compare it with buying it ready-made, e.g. Bolt of Mageweave with Mageweave Cloth) and every reagent, one group each. VendorFloor's own prices first, Auctionator's only where it has none. The auction house must be open for the search; until then the button is greyed and its tooltip says so.
- Profession window: reagents a merchant sells get a small arrow next to them: green up when the auction house is cheaper than the merchant, red down when the merchant is. The tooltip shows both prices. Merchant prices come from merchants you have visited (VendorFloor reads them when a merchant window is open), auction prices from VendorFloor's own history, Auctionator's only where VendorFloor has none.
- Cheapest bag items: pick which value counts for an item. A click on the badge (Vendor, Market, Disenchant) goes to the next value, right-click back to automatic (the highest). The choice is kept per item and changes the order, so an item you keep for the auction house never comes up as cheap by its vendor price. A gold dot on the badge marks your own choice.
- A pill in the header next to the scan dot shows how many players shared prices with you today ("4 sharing", soft green dot). Its tooltip: players today, prices received today and your last send. With sharing off it reads "Sharing off"; a click opens Settings > Prices.
- Market Flips buy a sensible number of units. Recipes, gear and other items that do not stack: 1, unless your own sales show more than one a day. Stackable goods: what sells in the "Count what sells in" days, never more than the cheap units. A thin market (fewer days of listing counts than the minimum days, or under 5 units listed on a usual day) gets at most 1. When more than half of the listing lies below the market value, the market value is probably out of date: half the units and the confidence one step lower; at 80 % or more it is no flip. The tooltip says why, for example "Buy 1 of 9: recipes rarely sell more than one." or "Cheap units 9 of 11 listed".

### Look

- Prices in VendorFloor's windows and tooltip lines keep their gold, silver and copper colours everywhere (Buy, Profit, Sell, Waylaid, Shopping lists, Price history, Statistics, Cheapest bag items, tooltips); the number itself is never grey, green or red. Next to it at most one small arrow, always with the same meaning: green up = cheaper than usual (or a profit), no arrow = normal (up to 10% over the usual price), red down = more expensive than usual (or a loss).
- Buy side search: the rarity filter is one gem in the quality colour, no text (click: next rarity, right-click: the list; tooltip "Uncommon or better"). The colours are the game's own quality colours, read when shown; the list shows the gems too.
- Buy side search: the number columns are narrower, right-aligned and in the small font, so item names fit on one line where the window allows.
- Buy side: the footer is laid out cleanly: your gold sits left of the amount box and the Buy button, the Profit side's Share button and ledger no longer show through the Buy side.

- Cheapest bag items has a window in VendorFloor's own look (Ben's approved sketch): the logo and name in the header; tiles for free bag slots (red when none are free), the cheapest stack and whether a merchant is open; sortable columns Item, Qty, Worth and As with a badge for where the value comes from (Vendor, Market, Disenchant, Soulbound); Sell, Delete and Ignore on each row; "Show ignored (n)", a hint and a Settings button (opens Settings > Bags) at the bottom.
- The Menu button in the window header shows a gear, as in TransmogSweep, instead of three lines.
- The logo in the game (header of the windows) is round now, without the dark square corners, so it fits every background colour.
- Window look (BencepoUI 23): with a bright background colour (white, silver grey, yellow) the result list, the header bar and the round Menu and Close buttons stay dark enough for their texts and icons to stand out. The settings window keeps the style's own colours completely, frame lines included.
- Window look (BencepoUI 24): the round Menu and Close buttons have no discs any more. With a bright background colour the header bar stays dark instead, so the name and the icons stay readable. A new background colour applies at once everywhere (the header bar and the auction house tabs included), no reload needed.
- Window look (BencepoUI 25): with a background colour of your own the header is near black behind the logo, the name, Menu and Close, and fades into your colour towards the list, without a hard edge.
- Auction house close button (BencepoUI 26): only the X, light grey and in the accent colour on hover, without the ring around it.
- Disenchant basket in the game's Edit Mode (BencepoUI 27): it shows there for a character who can disenchant, with a mover named VendorFloor; drag it, and with Snap on it snaps to Edit Mode's grid and to other frames. Afterwards it shows or hides as before.
- Window header on a bright background colour (BencepoUI 27): the dark gradient behind the name now lies above the window's background, so it shows.
- Disenchant basket: with Edit Mode's Snap on (Esc > Edit Mode), it now also snaps when you drag it outside Edit Mode: to the grid when it is switched on, the screen's edges and centre lines, and other frames.
- Auction house tabs (menu look): the text of the selected tab now sits in the middle like on the other tabs; before, the game moved it down (BencepoUI 28).
- Auction house window: drag it by VendorFloor's header, or by the game's title bar, to move the whole auction house; it opens at that spot next time. It stays where you drop it, without snapping (also with Edit Mode's Snap on). Right-click the header (or `/vf reset`) puts it back at the game's place. TransmogSweep uses the same spot (BencepoUI 28).
- Shared toolkit updated to BencepoUI 29 (choices as dropdown rows in the Edit Mode panel, for SwingCast's strip presets later); no visible change here.
- Shared toolkit updated to BencepoUI 30 (a confirm dialog in the popup look, for ProfCD's questions later; Edit Mode panels can be redrawn by the addon); no visible change here.
- The VendorFloor tab in the auction house, its menu and the settings window take their colours from the logo: warm black and gold, flat buttons, list and scroll bar. The style "Auction house (Blizzard)" keeps the old look of Blizzard's auction house.
- The main window in the menu look covers the auction house's frame with a header of its own:
  - logo, name, the tabs as a segmented control, and Menu and Close as round buttons;
  - Scan / Full scan / Continuous in one row, with the filters in a row under it;
  - the list across the full width;
  - your gold above a large buy button.
  - Appearance > Style "Auction house (Blizzard)" keeps the old window.
- Main window:
  - logo and name centred in the header;
  - the tabs in their own row, with Scan / Full scan / Continuous and the filters in centred rows and the progress bar across the width under them;
  - the auction house tabs at the bottom take the window's look.
- The tabs (Vendor, Disenchant, Crafting, Watchlist) look like tabs now: no boxes, larger text, and the open tab in gold with a gold line under it. They stand apart from the Scan, Full scan and Continuous buttons below.
- Symbols on Scan, Full scan, Continuous (lit while on), Share, the percent filter, Edit watchlist and on every tab. Your gold shows with coin icons.
- The VendorFloor window (Menu) has a new look:
  - the logo large at the top, with the name in Cinzel;
  - Report a bug, Ko-fi and the website as round buttons;
  - your buy key as a key cap;
  - lists and tools as tiles with icons;
  - sections with icons, and switches instead of tick boxes.
- The settings window is grouped in sections that open and close with a click on their heading (all closed at first). The window only gets as tall as the open sections, and remembers which ones you opened.
- Settings layout:
  - Section titles are centred.
  - The options of a section are centred from top to bottom, and with one column also from left to right.
  - Switch labels and slider bars always stay inside their section, with a smaller font or a second line where needed.
  - Dropdowns stay inside the window (a long choice uses a smaller font) and show a chevron.
- No text in the windows is cut off any more: buttons, tiles and dropdowns grow or wrap to fit their text.
- Shared settings window (BencepoUI 20): simpler and faster code, no visible change.
- Shared settings window (BencepoUI 21): the colour boxes of the window look (background and accent colour) open a small colour picker in the addon's look, with 16 presets and a hex field, instead of the game's. The prompt to reload after a style or accent change is a small window in the same look.
- Window look (BencepoUI 22): a background colour of your own now also colours the result list and the header bar, darker than the frame so the texts stay readable. The style prompt (Settings > Appearance > Style) is the toolkit's own reload prompt now, and the colour picker offers a light silver grey instead of a second blue.
- Simpler code in VendorFloor itself: unused internals removed, repeated code shared, the saved settings read the same way in every file. No visible change.

### Fixes

- Sell > Your auctions: a stack (scrolls and the like) that was cancelled without a matching answer no longer comes back as the selected row: VendorFloor asks for your auctions again and drops it once it is gone.

- Sell > Your auctions: no more empty names ("[]") for items whose data was still loading, and the "Auction house busy …" button comes back by itself (VendorFloor listened for a misspelt ready event; the auction house's ready signal now also speeds up the full scan and queued searches).

- Big finds never hold up the full scan: during a full scan no round runs, and a click on Full scan lets a big find that waits for its click go.
- Sell > Your auctions, cancelling undercut auctions was slow or hung (Ben, Dec 25): after each cancel VendorFloor read your auctions again, which kept the auction house busy, so the next cancel was dropped and the button showed "Cancelling …" for 10 seconds. Now a cancel removes its row as soon as the game confirms it and selects the next undercut auction, so the next click cancels it at once; nothing is read or checked again. You can click for the next one while a cancel is on its way (never the same one twice). When the auction house is busy the click says so and the button is ready again a moment later; a cancel the auction house dropped or did not answer within 5 seconds can be clicked again at once. Still one click per cancel: the game only lets a click cancel an auction.
- Your auctions, Check for undercuts: the searches follow each other as fast as the auction house allows (no 1 s pause between items), results stay for the visit and a second check searches only items not checked in the last two minutes (all of them when every item was). Bursts of owned-auction updates are read once.
- Several auctions of an item at the same price: VendorFloor bought the first and moved on to the next item. On Profit a find now counts every auction at its price (the game lists equal auctions of an item that does not stack as one row), so after a purchase it stays on the item and the next click buys the next auction, within the flip plan's quantity; stackable goods buy every unit at or below the price. On Buy, a row of equal auctions keeps the rest after a purchase (the button says "Buy for" one auction's price, not "Buy 3×"), reads the listing again and the next click buys the next one; a click on a row of stackable goods takes the rows after it at the same price too. Still one click per purchase.
- Auctions are posted for 2 hours by default (was 24): the lowest deposit, for quick sales. A duration you picked yourself stays.
- Fix: the Full scan button showed no progress, only a bit of its ring now and then. It now fills with the real progress (auctions read, item data loaded, auctions evaluated), ten times a second, and never goes back.

- Prices of items that do not stack (round 18, Ben: Green Silk Pack showed "24, 66s 98c, 2s 79c each"): the game groups equal auctions of such an item into one row, the count is the number of auctions and the buyout the price of one of them. VendorFloor divided the buyout by that count. Now only a real stack divides its buyout; the Buy side's listings, price checks, the Sell tab's search, your auctions' undercut check, the crafting price check and Waylaid's searches all show the price of one bag.
- Sell tab, "Vendor it": a low read live this session at least twice the vendor price now wins over a price history at the vendor level, and "Post next" stops at an item whose Vendor it rests on stored prices only and searches it first. The break-even on the vendor price counts the deposit of the duration you post with (2 h, 8 h or 24 h, Settings > Selling), also before the search; the crafting product's vendor level uses the same deposit instead of always 24 h.
- Sell tab: an item valued at the vendor price ("Vendor it") no longer stops the list. Its button reads "Skip · vendor it": a click leaves the item in your bags for the merchant, passes it by for the rest of the session and selects and searches the next item, as after a post. The same for an item held below its floor or break-even: the button reads "Hold · next" instead of a greyed "Hold: below the floor", a click posts nothing, passes the item by for the session and goes on to the next one (the reason stays in the status line and the tooltip).
- Crafting numbers now match Auctionator's for the same listings (Enchanted Lute 1s 54c / 79c, Minor Wizard Oil 3s / 76c): merchant prices are read again on WoW Forever (its merchant API is C_MerchantFrame.GetItemInfo, so no merchant price was ever kept and Simple Wood was estimated at 36c instead of 38c), Auctionator's merchant prices are used when VendorFloor has not seen the merchant itself (Maple Seed 1s 80c instead of its 1s 89c listing), and the sale after the 5 % cut is counted in whole copper, rounded down (2s 46c brings 2s 33c, not 2s 33.7c). The breakdown says where a merchant price comes from.
- Scan API: `GetScanInfo()` also tells how many auctions a full scan left out (`missing`); other addons such as TransmogSweep take a scan with a few missing auctions instead of refusing it.
- One price key per item (round 17, Ben: craft prices were fixed, the rest of the addon not yet). The game gives a plain item's key its item level only once the item is loaded, so the same Arcane Crystal was saved as "12363:0:0:0" and "12363:60:0:0" and every part of VendorFloor could read the older one. Now every item that is no weapon or armour is saved and read under one key (level 0): price history, latest lows, daily lows, Market Flips history, the other auction house's data and the finds kept for the next login. Weapons and armour keep their item level (one item can be on sale at several levels).
  - Once after the update, the duplicates are merged: daily values by day (a day in both keeps the lower low, the larger number of listed units), the newer latest low, the reading counts added. On Ben's data: 2,725 items were saved twice (2,717 in the Market Flips history, 4 in the price history, 4 in the latest lows); none afterwards.
  - Disenchant values, item tooltips, the Sell tab, the cheapest bag items, Market Flips, Waylaid prices, crafting and VendorFloorAPI.GetPrice all read the merged key. Shared prices were already sent by item ID; nothing changes for players with older versions.
- Crafting: the product is valued by the Sell tab's rules (round 17, Ben: "the same filter as for the sale price"). A troll listing below half the market value (median of the daily lows of the last 14 days) is ignored and the next listing at or above that line counts, else the market value; the breakdown says "Ignored: a listing at …". When the auction house would bring no more than a merchant after the cut and deposit (up to 10 % above the merchant price), the product is valued at the merchant price, and the breakdown shows the auction house price next to it.
  - Reagents still cost what you would pay now, the cheapest listing. Only a single unit far below the market value (under half) is passed over, since one unit does not price a craft and such a lone listing is usually gone before you get there; a stack at that price counts. The breakdown names the unit passed over.
  - The Sell tab and the crafting product use one shared function for this (ns.RobustPrice), so both always agree.

- Crafting costs and profits add up (round 16, Ben: "To Craft" and "Profit" under Transmute: Arcanite did not match). The profession window, the crafting tab and its plan now count with one function and one price basis, the price you would pay now: the cheapest listing of someone else that VendorFloor saw in the last 3 days (full scan, checks and now also the Buy side's searches and listings), else the latest low price, the usual price, shared prices or Auctionator's. A reagent costs that or the merchant price, whichever is cheaper (never what is in your bags). To Craft = every reagent's quantity × its price; Profit = the product's price × results per craft, less the 5% cut once, minus To Craft (or what a merchant pays, when that is more).
  - Before, the product was valued at your own last sale price times your sell rate (Arcanite: 25g × 17/18), a different basis than the reagents, and a search on the Buy side did not update the prices, so an 11-hour-old scan counted.
  - Hover "To Craft" or "Profit" in the profession window (or a row of the crafting tab) for the breakdown: each reagent with quantity × price = subtotal and where its price comes from (with its age), the product, the auction house cut, the sale after the cut and the profit.

- Sell tab: the proposed prices are believable again. Malachite and Scorpid Stinger were proposed at 1 silver, where nobody buys them: every price was rounded to whole silver with 1 silver as the least. Prices are now in copper (WoW Forever takes them), so Scorpid Stinger goes up at its low of 20 copper. Items the auction house sells at about the vendor price (up to 10% above it, or below what brings back the vendor price after the 5% cut and the deposit) show "Vendor it" with the vendor price instead of an auction house price, like Malachite at 15 copper; only your own sales above that (at least 5 sold, two thirds of your ended auctions) allow the auction house at your last sale price. The market value behind a proposal is the median of the daily lows of the last 14 days, a day far below the others left out; a current low under half of it (a single troll or mistake listing) is ignored and shown as such, never matched. An item of which under a fifth of your auctions sold is "slow": Vendor it as well. The default floor is 80% of that market value. The row's tooltip says why: market value, the outlier ignored, the vendor price and the auction house price left out. Settings > Selling > Undercut "One step" is now 1 copper.
- Crafting tab: no Lua error ("Cannot anchor to a region dependent on it") from the Ignored recipes button; it now sits right next to Share.
- Fix: short stutters while crafting (SpikeSpotter, 16-31 ms a second after each craft): the crafting tab read every learned recipe again after each craft. It now reads the list when the profession window opens, when you switch professions, when the number of recipes changes or when you learn a recipe. The To Craft / Profit lines under the reagents are worked out once per recipe click and once per burst of bag changes instead of three to four times, the disenchant basket reads the bags once per burst, and the disenchant value in item tooltips is kept for a few seconds instead of being worked out on every redraw of the tooltip.
- Fix: VendorFloor took 40-90 ms per frame for a minute while the auction house loaded item data (SpikeSpotter). The Buy side's search results went through every row and redrew the whole window for each item data event, also for items not in the list (bags, tooltips, other addons). Now only an item a row waits for counts, the rows are read once 0.2 s later (at most about 4 ms per frame) and only the list is redrawn; the window's own refresh runs at most every 0.2 s, the Waylaid pages once per burst.
- Fix: the VendorFloor window on its own (the button of the profession window) did not close with its X, jumped to the top-right corner of the screen and ignored Esc. The X works, Esc closes it, and it opens where you left it, else next to the profession window, always on the screen.
- Fix: Waylaid Goal planner: the route under the plan showed empty boxes instead of arrows (the game font has none): a small chevron now. Long item names in the buy list ("Potion of Demon Sla…") and the note under the plan are never cut: smaller font, else a second line.
- Fix: Sell > Your auctions, In the mail showed far too much (258 g with 5 g on sale). The game keeps sold auctions in your list after their mail arrived; they came back on every visit as new sales. A sale now counts only from the sale until its mail arrives (sale + 1 hour) or is in your mailbox; each sold auction once, and a stack's sale no longer counted times its quantity.
- Fix: Waylaid, Craftsman's Writs: costs that looked guessed. The cost under each row now says where it comes from (full scan, fast scan, vendor, crafted with its age); a recipe that makes a stack (200 shots) counts the whole craft, not 1/200 of it; a merchant price at or below the item's sell price is never used (a merchant never sells that cheap). The per column shows the cost per 100 reputation (per point it was below a copper, "0c").
- Goal planner, buy list: each crate or writ with its materials indented under it (a thin guide line, a smaller font, the count for the planned number of that crate). Crates have no place header (they all go to the faction camp); writs are grouped under the route's stops. Short names ("Apprentice Herbs") with the full name in the tooltip: nothing is cut.

- Fix: Waylaid, Goal planner: switching Merchant's Favor | Reputation made the game stutter. The plan is kept while nothing changes (prices, turn-ins, switches) and works it out with far fewer steps; the names seen before are read once per session. The reputation goal is a compact row like the favor amount.
- Fix: Sell > Your auctions: the status lines were cut ("… Che…", "Cancelled: … Deposit lo…") and the scroll bar covered "8–18 of 19". The lines are shorter and keep their whole text, the counter sits left of the scroll bar.

- Fix: Buy side search: random-suffix variants ("of the Owl", "of Healing" …) showed the base item's DPS. The item key's suffix is the suffix's name, not the random property of the item, so neither the item key's preview nor the game's item stats show the variant's damage. A variant's DPS now comes only from an auction's own link: the row shows "?" (its tooltip says why) until VendorFloor has seen one auction of that suffix: Forever writes the suffix as a bonus ID in the item link ("of Healing" on a level 18 item: bonus 12920), which every item search and every full scan now learns, so the other variants of the same suffix and level show their real DPS without being opened. /vf debug dps prints what VendorFloor sees for the row under the mouse, including the learned link. Its usual price comes from its own price key; without one it shows "–".
- Fix: Waylaid: the Goal planner said "No crates or writs known yet: … click Search for this goal again". Every Waylaid page now reads your bags, quest log and the crates seen before by name (also among the items VendorFloor has prices for); quest objectives in the form "0/20 Copper Bar" are read too; a crate or writ in the Buy side's search results is learned at once. With nothing known, "Find the cheapest way" and "Fast scan" look up the crates and writs on sale themselves, wait for their data and read them; a crate whose tooltip names a material not loaded yet ("20 Peacebloom") is read too. When nothing can be read the message says why; /vf debug waylaid prints the crates known and the tooltips it could not read. Crates and Writs are on unless you switch them off.
- Fix: Buy side search: right-clicking the rarity filter opened the list, but a left-click on an entry did not pick it. The list now lies above everything, a left-click picks the rarity and runs the search again, a click outside or Escape closes it.
- Fix: Waylaid Crates and Writs pages: "Fast scan" said "No materials to scan" with no crate known. It now learns the crates or writs first (bags, quest log, names seen before and the auction house), then searches their materials.
- Fix: Buy side search: sorting a grouped search (a shopping list, the Waylaid crate search) did nothing. A click on a column (e.g. "Cheapest each") now sorts the rows of every group by that column, the groups by their first row, and stays on the tab shown.
- Fix: profession window, Search: only the reagents you were missing were searched (Enchant Chest - Minor Stats: Soul Dust was left out because it was in your bags). Every reagent of the recipe is searched now, one group each; a reagent you have enough of says "in bags (n)" in its group. A basic reagent slot the client marks as not required is no longer skipped, and a reagent whose name the client has not loaded uses the name kept from earlier sessions.
- Fix: the settings window let the game show through slightly; it is fully opaque now, only the addon's own windows take the window opacity.

- Fix: the sort arrow in the column headers of the Buy side (and its tabs' tables) showed as an empty box: the font has no arrow characters. It is a texture arrow now.
- Fix: Waylaid's search did not work. The fast scan waited for a running Profit scan that never stopped (continuous mode); it now pauses the Profit scan as a Buy search does and starts it again afterwards. Materials the game had not loaded yet were skipped by the fast scan and a click on them did nothing: the fast scan now finds them by their exact name, and a click searches the name. Listings the game already held were never read (no event comes for them). "Buy materials for best option" now also searches before anything has a price.
- Fix: Settings > Buying: the second and later rows of the "Lists and tools" tiles lay over the "Continuous mode" switch and the "Scan rounds" slider. The block now takes the height of all its rows.
- Fix: Settings > Selling > Bags: long switch texts ran into the slider column, over "Delete: warn above", and the "Cheapest bag items" button sat on the slider. Switch texts and slider titles now stay in their column in every section (smaller font, then two lines), the button has a line of its own. "Post next" no longer touches the Undercut dropdown above it.
- Fix: collecting purchases from the mail sometimes left items behind in opened mails. New mail arriving during collection shifted the mail order, VendorFloor counted a take that had not happened, and the item lost its mark. A take now counts only when the item has really left the mail.
- Fix: Blinding Powder showed up as a vendor find again after a full scan when its first auction lay above the sell price. Saved finds of refused items are no longer restored.
- Fix: the Menu button in the window header works again (the header, which drags the auction house, lay over it).
- Closing the auction house with VendorFloor's own close button tainted the game's panels. Esc was blocked with "tried to call the protected function SpellStopCasting()", and the character window showed a Lua error. The auction house's own close button now stays, drawn in VendorFloor's round look.
- The settings toolkit no longer taints the game's popups and Escape menu, which caused blocked actions such as stopping a cast or opening the spellbook.
- Esc was again blocked with "tried to call the protected function SpellStopCasting()", and opening the character window showed a Lua error from its health and power bars, both blamed on VendorFloor (#115). VendorFloor's three yes/no questions (share prices, forget purchases, reset flip history) used the game's shared popups, and "Set key binding" opened the game's options from addon code; both tainted the game's own code for the rest of the session. The questions now use VendorFloor's own popup (closing the price sharing question without an answer counts as No), and "Set key binding" says where to set the key in the game's options instead of opening them.
- "Open" under Options > AddOns > VendorFloor no longer closes the game's options from addon code (a taint risk, as with the auction house close button before). The VendorFloor settings open on top; the game's options stay open behind them.
- A watchlist find follows the watchlist. Removing an item, completing it or adding it again with a lower limit now takes its finds out of the list at once. Before, the next click could still buy every unit below the old limit.
- "Hide" in the ignore list window takes the item's current finds out of the list, as "Ignore" on a row does.
- The item name suggestions in the watchlist, ignore list and Market Flips "Check an item" fields find every item VendorFloor has a price for, also items the game has not loaded yet: those load in the background while you type, a few at a time, and join the list as they arrive. Names are kept between sessions, and typing a full name (any case) is enough. The suggestions also offer the ignore list, purchases and disenchant basket while the watchlist is still empty.
- Switching Market Flips off or clearing the flip history lets go of a flip waiting for its Buy click.
- The ledger books a merchant sale only for the units VendorFloor bought. Selling a stack with some of your own on top no longer counts their income as profit.
- When several items go to a merchant at once ("Sell purchases" or a junk seller addon) and one is refused, VendorFloor no longer guesses which one and marks a sellable item as refused.
- Sell button: items other players report as refused by merchants are sold anyway; the merchant decides. If it refuses, VendorFloor learns that as before. Shared refusals still keep an item out of the vendor finds.
- Shared merchant refusals:
  - an item now needs three other VendorFloor players (was two) before it is no longer listed as a vendor find;
  - item numbers the game does not know are ignored, and at most 100 new refused items a day are taken from one player.
- Closing the auction house while a full scan is still waiting for its answer no longer locks "Full scan" for 15 minutes.
- `/vf debug` no longer shows a full scan that has ended or was cancelled by closing the auction house as still waiting. The full scan itself already gave up after 90 seconds without an answer, with the "click again" message.
- The full scan counts every unit of a commodity auction that holds more than one stack. Before, it counted one stack only, so the unit price of such an auction came out too high in the price history and material values.
- The "Full scan" button is wide enough for its countdown ("Full scan (11:49)"); the text no longer runs over its edge.
- Your own auctions are recorded by the posted item's full name (with suffixes such as "of the Bear"), also when its item data was not loaded yet. Some posts were missed before, so sell rates and last sale prices were based on fewer auctions.
- Opening another player's profession from a chat link (or a guild profession) no longer replaces your own saved recipes in the crafting tab.
- The crafting tab's price check uses the same character key as the saved recipes. When the game reported no realm name, it could say "Open each profession window once" although your recipes were saved.
- Crafting tab: the note "N recipes have no prices yet" appears only when that number changes, so it no longer replaces other messages in the status line (such as "Scan stopped.") on every refresh.
- Disenchant basket: after a /reload in combat its button is made once combat is over, so the game cannot block setting it up.
- A VendorFloor window opened from a profession window moves into the auction house tab when you open the auction house.
- In the menu look, the price sharing step of "How it works" points at the round Menu button.
- How it works: step 1 no longer says the lists are on the left (in the menu look the tabs are on top). It now reads "Pick a list (vendor, disenchant or crafting), then press Scan."
- Market Flips no longer list items you cannot resell in bulk: unique items, soulbound items, items that start a quest and quest items. An item you may carry only a few of ("Unique (5)") counts only as many as you may still carry, and none once you carry them all. Unique-Equipped items stay flips. The tooltip of a flip lists these rules.
- Fix: Waylaid: crates were not read ("184 crates or writs found, but their tooltips name no material"). A crate lists its bundles in one "Use:" line with line breaks and the game's new quality colour codes; each bundle ("- 40 Runecloth", "- 20 Thick Leather" …) is now read as one way to fill the crate, and the planner takes the cheapest. Crate tooltips name no favor: until your own turn-in tells it, the favor comes from the crate's rank (community guides: 5/10/15/20, crafted bundles twice that), shown with "~".
- Fix: Waylaid: Craftsman's Writs were not read. A writ asks for the item in its name ("Craftsman's Writ: Big Bronze Bomb"); the amount comes from its quest in your log ("0/5 Big Bronze Bomb") and is remembered for the next writ of that item; before that it counts as 1, marked "amount unknown". Writs give reputation by rank (estimate). Goal planner and Fast scan use both.
- Every /vf debug command writes its full output into a window you can copy from (Ctrl+A, Ctrl+C) and keeps the last 500 lines with the time in the saved variables; the chat shows one line. /vf debug log opens the saved lines.

- Fix: Waylaid: crates stayed "unread" (only "Requires Level" in their tooltip): the bundle list shows only once the item and its use spell are loaded. VendorFloor now asks the game for each crate's data and reads the tooltip again when it arrives (a few tries); until then Wowhead's bundle list stands in.
- Fix: Waylaid: "Elegant Writing Tool" counted as a writ. Only the word "Writ" counts now.
- Fix: Waylaid: the goal planner gave nothing to buy. Almost every material had no item ID, so nothing could be priced. Every writ's item and every crate material now comes with its item ID (150 writs, all crate bundles); an item still unknown is found by its name. The plan then works from the prices VendorFloor already has (the last full scan, the latest low prices, shared prices, the usual price).
- Waylaid goal planner: Merchant's Favor is planned with Waylaid Crates, reputation with Craftsman's Writs (crates give no reputation, writs no favor; the favor you have still turns into Forged Delivery Receipts). The result is a buy list: item, amount, price each, total, where the price comes from and a Buy button per line (opens its listings with the amount set). "Buy all" steps through the list: the next item opens after each purchase, every purchase stays your click, the button skips to the next. Items without a price are listed with "no price — search" and the plan goes on with the rest; an empty plan always says why.
- Fix: Waylaid: the writ scan was slow and after the Fast scan only 6 of 150 writs had a price. Prices now come first from VendorFloor's own data; only items without a price of the last 24 hours are searched, stackable goods several at once, gear one by one, crates and writs on sale first. With a full scan of the last 24 hours nothing is looked up again and it is done in seconds. The status shows "12 of 40 priced" with a bar. A full scan now prices every Waylaid item, also writ items that are gear, and the prices are kept across a reload.
- Fix: Craftsman's Writs showed "favor unknown". Writs give reputation only: the row shows "+225 reputation · rep only", and the price column is per reputation on the Writs page.
- Fix: the tooltip stayed on the old row when you scrolled a list with the mouse wheel. It now follows the row under the cursor, and goes when no row is under it any more (Buy search results and listings, Waylaid, Shopping lists, Price history, Profit and Sell lists, lists of the menu, Cheapest bag items).

### Translations

- Russian and German texts completed.
- German: the new texts are translated.
- Russian: the new texts are translated.
- Russian: the texts for the market value window and the sell button setting are translated; the Russian translation is complete again. Thanks, Nafancheg (#67).
- The style names (Settings > Appearance > Style) can be translated now.

## 1.9.0

- Market Flips use Auctionator's price history. With "Prices from Auctionator" on, VendorFloor reads the lowest price of each day Auctionator scanned and takes the median of the last 14 days as the market value, from 3 days on. If you have scanned with Auctionator for weeks, Market Flips work from the first visit with that history, not just with the price of a single scan. VendorFloor uses whichever history covers more days, its own or Auctionator's (a tie keeps its own); the tooltip of a flip says which one and how many days. Disenchant materials and the crafting tab still use Auctionator's latest price. Gear is still left out. Thanks, BKMorpheus.
- Russian and German: the new texts are translated.
- Russian: the texts for the price sharing status line, the neutral and faction auction house and the buy summaries are translated; the Russian translation is complete again. Thanks, Nafancheg (#66).

## 1.8.0

- New: the line under the list shows how many VendorFloor players of your faction share prices right now ("Sharing prices: 4 players online"). Its tooltip adds the players of the last 7 days; with sharing off it says so and a click opens the settings.
- Fixed: Blinding Powder was listed as a vendor find, although merchants refuse it. VendorFloor now knows it in advance. Thanks, Warclak (#65).
- New: items a merchant refused are shared with price sharing in game. When two VendorFloor players of your faction had an item refused, it is no longer listed as a vendor find for anyone, before you buy it. Only the item is sent, as with prices. Thanks, Warclak (#65).
- Statistics: watchlist purchases and Market Flips now count. Menu > Statistics and the ledger tooltip show their buys and spending next to the disenchant purchases, apart from the vendor profit (watchlist items are yours to keep and are never sold to a merchant). Counting starts with this update; earlier watchlist purchases were not recorded. Thanks, Norajs-code (#64).

## 1.7.0

- New: prices from Auctionator. With Auctionator installed, VendorFloor uses its latest auction prices (at most 3 days old) for items it has no prices of its own for yet: Market Flips show from the first day instead of after 3 days of history, and disenchant materials and the crafting tab get values without a VendorFloor scan. VendorFloor's own prices always come first; gear is left out, because Auctionator's item price does not tell item levels apart. Settings > Community prices > "Prices from Auctionator" switches it off. Thanks, Knightlife66 (#62).
- Fixed: the neutral auction houses (Booty Bay, Gadgetzan, Everlook) and your faction's auction house mixed their data. Each now keeps its own price history, latest finds and full scan time, so finds from Stormwind no longer show in Booty Bay and the prices of one do not count for the other. Prices shared by other players come from your faction's auction house and are not used at the neutral one. Prices collected before this update count as your faction's. Thanks, Knightlife66 (#63).
- Russian: the texts for price sharing in game and for prices from Auctionator are translated. Thanks, Nafancheg (#60).

## 1.6.0

- New: share prices in game. VendorFloor players of one faction exchange the auction prices they see over a hidden addon channel, live, without the website: quick rounds start with the items other players find right now, and a new character has prices from the first visit. Only with your consent: VendorFloor asks once at the auction house, and Settings > Community prices > "Share prices in game" switches it on or off. Sent are item prices (item, price, day) and your most frequent finds, never a live find, gold, purchases or the ledger; others see your character name as the sender, as with any addon message. A shared price counts from 3 players, prices far from the others are left out, and each player only sends what they saw themselves. Pauses in combat and instances.
- First steps: a fourth step asks to turn on price sharing ("Turn on" or "Not now"); players who already know the first steps are asked once at the auction house.
- Removed: Menu > Share price data and the community prices shipped with each release. Hardly anyone used the website upload; sharing in game replaces it.
- Fixed: items that merchants refuse although the game reports a sell price could be listed as vendor finds. VendorFloor now skips items whose tooltip says "No sell price", and when a merchant refuses a bought item ("The merchant doesn't want that item.") it remembers the item and never lists it as a vendor find again. The sell button no longer counts such items either. Thanks for the report.
- Fixed: the amount examples in tooltips and messages mixed coin letters ("50м, 5s, 1g 20s" on a Russian client). All of them now use your client's coin letters. Thanks, Nafancheg (#54).
- Fixed: the separator dot in the summary line, the scan progress, the crafting tab and the watchlist showed as a square in fonts without it (for example the Russian client). It is now a semicolon. Thanks, Nafancheg (#54).
- Disenchant tab: the minimum profit tooltip explains that it is the estimated profit per item from disenchanting, not the distance to the vendor price, and the summary line says "estimated profit", so the forecast is not taken for money already made. The same on the Market Flips tab. Thanks, Nafancheg (#54).

## 1.5.0

- VendorFloor now speaks your language: German (Deutsch) and Russian (Русский), following your game client's language. Russian translation by Nafancheg, thank you! Texts not yet translated stay English.
- Amounts in your client's coin letters: VendorFloor shows and reads them, for example "1g 20s 50k" in German and "1з 20с 50м" in Russian; "g", "s" and "c" always work too.
- The addon list shows VendorFloor's description in German and Russian.
- Watchlist and ignore list: buttons grow with their text and long input labels are cut off, so longer translations no longer run over the window edge or into the next field.
- More languages welcome, no coding needed: see "Languages" on the addon page or CONTRIBUTING.md on GitHub.
- Smoother full scan: the end of a full scan (prices and finds of every item) is now spread over several frames instead of freezing the game for a moment on a large auction house. Item data loading uses less of each frame as well (#49).
- Faster full scan reading: the item key of plain items is made once per item instead of once per auction (#49).
- Finds are saved at most every 2 seconds (and when the auction house closes or you log out) instead of after every single check (#49).

## 1.4.0

- Fixed: with "Units per purchase" set, a valid quote for stackable goods could be cancelled with "The price has risen meanwhile" because of the minimum profit per bag slot. The quote now follows the same rule as the check (#49).
- Fixed: buying part of a stackable find (units per purchase, spending limit) removed the whole find from the list. The rest now stays and is checked again on the next click (#49).
- Fixed: amounts like "1.5g" were read as 5 gold and "-5g" as 5 gold. Decimals are read correctly now; negative amounts and text left over (for example "1g 20" or "50k") are refused instead of half-read; the minimum profit field then goes back to its value from before the input (#49).
- Fixed: a cheaper auction of a disenchant item already in the list did not move to the front, so the more expensive one was checked first (#49).
- Fixed: a query dropped by the auction house is sent again at most three times (#49).
- Starting a full scan ends a running price check of the crafting tab, so the two no longer compete for the auction house (#49).
- Watch list entries without a find for 60 days are removed from the saved variables (#49).
- Fixed: checking finds could stop with the Lua error "invalid order function for sorting" when finds restored from the last session were mixed with new ones (#49).
- Fixed: one overpriced listing of a disenchant material could inflate every disenchant value (for example Greater Magic Essence stored at 44g made low-level greens worth ~50g). A material's low price more than three times its usual price is now replaced by the usual price. Thanks for the report (#44).
- Fixed: the enchanter's wand Baguette branchonirique (new in Forever) is no longer listed as a disenchant find; it cannot be disenchanted (#44).
- Crafting costs count reagents that merchants sell (thread, dyes, vials, flux, salt, spices and others) at the merchant price from the start, not only after a visit to that merchant; the auction house is taken only when it is cheaper. Until a merchant window has shown the exact price, it is estimated from the sell price.
- Fixed: recipes appeared twice in the crafting tab. Older versions kept recipes read before the profession name was known under a nameless profession as well; those copies are removed, and a recipe read for one profession is taken out of any other.
- New: choose the professions of the crafting tab. Its button "Professions (2 of 3)" lists the professions of your character with a checkbox each; unticked ones leave the list and the price check ("Prices" no longer looks up their reagents and products). Saved per character.
- New: watchlist alert. When a watched item turns up within your price limit, VendorFloor plays a sound of its own (on the Master channel, so it is heard with game sounds turned down) and flashes the taskbar if that is on. It has its own minute, so an alert for a vendor find just before never swallows it. On by default, switch: Settings > Alerts > "Watchlist alert".
- The line under the list shows today's result: "Today: +X from Y buys", what today's purchases bring over their price, right after buying instead of only once sold. The session and all-time figures are in its tooltip. The Share text uses the same number.
- Disenchant values are fresher: before each disenchant scan, VendorFloor checks the prices of disenchant materials older than 15 minutes, instead of relying on the last full scan. Thanks to laming for the report.
- The disenchant tooltip says that values are shown after the 5% auction house cut.
- The export windows have a "Website link" button: it shows the page to paste the export on, ready to copy.

## 1.3.1

- Fixed: disenchant values could be far off. They now follow the item level, as the game does, instead of the level required to equip the item; dungeon drops, quest rewards and items without a level requirement were often valued with the wrong materials.
- Fixed: a few lucky shards among your own disenchants could make an item look several times more valuable. Your own results are now blended with the disenchant table, weighted by how many disenchants there are, instead of replacing it after 3.
- Fixed: low-level blue items (item level 15 and below) now have a disenchant value (Small Glimmering Shard); low-level greens use 80% dust, 20% essence.

## 1.3.0

- New: Menu > Share price data. VendorFloor keeps the auction prices it sees on your realm and faction (your own faction's auction house only, plain items, last 14 days) and shows them as text to copy. Paste it at bencepo.github.io/vendorfloor/share to share them with other players, only if you agree there. The addon itself sends nothing. No character names, gold or purchases are in it.
- New: community prices. Quick rounds also check the items other VendorFloor players on your realm and faction find most often, after your own: a new character gets quick rounds from the first visit to the auction house. The data comes with each release, from what players shared on the website.
- New: Settings > Limits > "Max price per purchase" (off by default, 10 silver to 1,000 gold). Finds whose cheapest purchase costs more are hidden and never offered to buy; stackable goods are bought only up to that price. Thanks to laming for the suggestion.
- New: Settings > Limits > "Units per purchase (stackable goods)" (default: all). Buys at most that many units of stackable goods per click instead of every unit below the price. Single auctions are sold whole by the auction house and stay as they are. Thanks to laming.
- Faster sniping: a find whose item data was still loading when it was read is now checked as soon as the data arrives, not after the whole item list.
- Fixed: the website export showed no realm on Forever (the realm is now taken from your character name).

## 1.2.3

- Faster sniping: a find above your minimum profit is checked the moment it is read, not after the whole item list. The progress bar no longer shows 'Checking 0%' while auctions are still being read.
- Code cleanup, no change in behaviour.

## 1.2.2

- Fixed: full scans dropped a large part of the auction house. For roughly a quarter of all auctions the client never marks the data as complete, although price, amount and item are there; VendorFloor waited for it, gave up after 20 seconds and left those auctions out. They are now read with the data that is there, so full scans see every auction again, find more and price items better.
- Fixed: "Loading item data" in full scans took one to two minutes. It now ends a few seconds after reading (about 12 seconds for 320,000 auctions in testing). Every waiting auction is tried again, not only the first one of each item.

## 1.2.1

- New: Settings > Market Flips > "Enable Market Flips" (on by default). Turned off, VendorFloor is the plain vendor and disenchant sniper again: no flip checks while scanning, no price history, no Market Flips tab and no market value in tooltips. The history already kept stays for when it is turned on again. Thanks to maltundra for the suggestion.
- Faster checks with Market Flips on: vendor, disenchant and watchlist finds are always checked before flips, so flips no longer use up a round's checks first.
- Faster continuous mode: a find checked within the last 90 seconds whose cheapest price and listed amount have not changed is not searched again; a search without an answer gives up after 1.2 instead of 2 seconds; quick rounds pause after two rounds without a find (the whole item list is read instead) and are tried again every 12th round.
- Faster full scan while item data loads: waiting auctions are kept by item and read as soon as the client reports the item; the last few auctions whose item never loads no longer hold up the scan for 20 seconds.
- Lower CPU while scanning: the market value of an item is computed once per new price reading instead of for every browse result and window refresh.
- Settings window: "More from Bencepo" button in the footer links to all Bencepo addons (BencepoUI 6).

## 1.2.0

- New tab "Market Flips": auctions far below their usual price, to buy and post again on the auction house. The usual price (market value) is the median of up to 14 days of VendorFloor's own price history (one value per day, other players' auctions only); the profit shown is net, after the 5% auction house cut. An item needs at least 3 days and 3 price readings before it can be a flip; until then the empty tab says how many days of history there are. Full scans, scans and checks all add to the history, kept for 21 days. The prices VendorFloor already saw before this version start the history, so flips can show from the first day.
- Settings > Market Flips: minimum discount below the market value (default 30%), minimum net profit per unit (default 50 silver), the market value in item tooltips (with "Values in item tooltips") and "Reset flip history".
- Flip purchases are collected from the mail like the others but never offered to a merchant by "Sell". As always, nothing is bought on its own: every purchase is your click or key.
- The ready sound (Check or Buy clickable) is louder and clearer: the ready-check tone on the Master channel, so it is heard even with game sounds turned down.
- Fixed: switching tabs while a find of the other tab was ready to buy kept the Scan button grey and continuous mode waiting. That purchase is now let go when the tab changes, and scanning goes on.
- New "Share" button next to the buy button: today's and all-time profit as a short text to copy, for Discord or chat, with the link to the addon. The tooltip points to Menu > Export for the website for a share image.
- Fixed (Market Flips & scanning): item checks no longer pass ItemKey tables into price history (existing bad keys are scrubbed on load); commodity quotes now enforce `minDiscountPct`, `minPercent` and `minSlot`; scanning on one tab no longer wipes finds from another tab; browse timeout retries work properly; `MarketHistory` rejects invalid/sub-copper prices and aligns its 14-day window.
- Fixed (Mail, Selling, Lists, Tooltips, Export, Sales): mail collection strictly skips C.O.D. and non-purchase mails, counts only general bag slots (avoiding loops with a reagent bag) and confirms receipt before decrementing DE tracking; bulk vendor sales no longer drop delayed batches from the ledger; Shift-click into the Ignore List works even before opening the Watchlist; item tooltips guard forbidden tooltips and skip work when disabled; JSON export no longer overflows 32-bit integers on large gold totals; auction sales deduplication handles identical batch mails reliably.
- Lower CPU, memory and idle overhead: full scans compute quantiles in a single sort with zero-alloc flip filtering and batched saves; scrolling and scan progress avoid full UI rebuilds; `GLOBAL_MOUSE_DOWN`, disenchant tracking and AH events are only active when needed; stale `prices`, `lows` and `hot` entries are pruned on login; shared settings window updated to BencepoUI 5.
- Faster scans, checks, crafting price lookups and full scans: queries now send immediately when the auction house throttle is ready and flush on `AUCTION_HOUSE_THROTTLED_MESSAGE_SYSTEM_READY` instead of polling every 0.1 s; check rounds pipeline straight from one result to the next without per-page/per-check UI rebuilds; crafting price lookups advance directly on search-result events; full-scan reading and item-data loading now run per frame within a 10 ms frame budget instead of a fixed 400 auctions per 0.1 s tick.
- Faster mail collection: taking purchases from the mailbox is now event-driven (`MAIL_INBOX_UPDATE` / `MAIL_SUCCESS`) at up to ~20 items/sec instead of a fixed 0.4 s wait between items, skips full inbox rescans while collecting, tracks inbox position in O(N) with early-exit on attachment count, retries a stalled take once and stops immediately on `ERR_INV_FULL`.
- Alert sound and taskbar flash now only trigger for new vendor or disenchant finds, not for Market Flips or watchlist-only finds.

## 1.1.0

- First steps: the first time the VendorFloor tab opens, three small callouts point one after the other at the Scan button, the result list and the buy button (Next, Next, Got it). The x skips them; Menu > How it works shows them again.

## 1.0.9

- New: a short sound each time the Check or Buy button becomes clickable, so you no longer wait for the chat summary. It stays quiet right after your own click or a tab change. On by default, switch: Settings > Alerts > "Sound when ready to click" (thanks kanegasi, #27).

## 1.0.8

- The shared settings window (BencepoUI 4): the hint in its title row ("drag to move …") no longer runs into the title and version; it is shortened or left out when there is no room.

## 1.0.7

- The minimap button opens the settings with a left-click, like the other Bencepo addons. Right-click shows the ledger for the website (the totals are in Menu > Statistics).
- The settings window (BencepoUI) is now one version for all Bencepo addons: "Report a bug" sits in a footer of its own, and every settings window looks and works the same, whichever addon loads first.

## 1.0.6

- Disenchant values follow new material prices at once: a check or a crafting price lookup that finds dust, essences or shards at a new price now updates the disenchant tab right away instead of after the next full scan.
- Crafting prices leave your own commodity auctions out (they could pull the usual price of a reagent towards your own listing).
- The minimum profit filters the list at once, in both directions: raise it and finds below it hide, lower it and they come back (they were dropped until the next scan before). The input field saves the new value while you type, without Enter, and a click anywhere else ends the input; Escape undoes the change. The crafting tab and the percent slider in the settings follow at once too.
- Not enough gold no longer stops scanning: a find you cannot afford (or that the spending limit or free bag slots stop) is let go at once with a note in the status line, and continuous mode goes on. The find stays in the list; stackable goods were dropped from it before. A find ready to buy that nobody clicks is let go after 20 seconds in continuous mode too.
- Purchases confirmed only by the chat line now count for quick rounds too, like all other purchases.
- English only: the German translation is removed, VendorFloor shows the same English texts on every client.
- The minimap tooltip points to the settings instead of a chat command.
- Code cleanup, no change in how VendorFloor scans or buys.

## 1.0.5

- The disenchant basket works from a macro: `/click VendorFloorBasketButton` disenchants the next basket item, whatever the "cast on key down" setting says. The button now casts Disenchant on the bag slot directly instead of running a macro of its own.

## 1.0.4

- New icon in the addon list and on the minimap button, part of the new Bencepo logo family.

## 1.0.3

- "Internal auction error" no longer stops a purchase. WoW Forever's auction house sends it with purchases that go through: VendorFloor now waits two seconds for the confirmation, takes the red line off the screen, and counts the purchase as failed only if no confirmation comes.
- A purchase the auction house really refuses (e.g. the auction was sold a moment before) is not the end: VendorFloor tries the next auction of the same item at once.
- Hot deals: a find checked in the last 15 seconds is bought on the first click, without searching again. The auction keeps its price, so you never pay more; if it was sold meanwhile, the next auction of the item is tried.
- Faster buying: VendorFloor goes on the moment the auction house confirms a purchase instead of waiting. A single auction bought needs no new search, and the next find is ready at once when it was checked in the last 15 seconds: one click per purchase.
- Finds that turn out gone are skipped on the way.
- An empty answer from the auction house is asked once more before a find counts as gone.
- Alt+click on a find: a bug report to copy, with the find, the purchase state and the purchase log.
- Quick rounds learn from finds and purchases: items found often, above all those whose finds were gone again within two minutes (someone else was faster), and items that earned you the most are checked first (fading over 30 days), gear included, in the exact variants you bought before. Purchases from before this version count too: they come from the ledger kept for the website.
- Continuous mode goes on one second after a purchase instead of five, and the pause between rounds can be set down to one second.
- Menu > Purchase log: what happened during the last purchases, ready to copy into a bug report (Report a bug in the settings).
- Checks no longer hang ("Checking 3 of 4"): a scan whose next page never comes ends after 8 seconds, a find made ready to buy is let go after 20 seconds without a click, and a watchdog frees the check queue after 30 seconds without progress.
- A find whose auctions the auction house keeps refusing as gone is dropped after three tries instead of being tried auction by auction.

## 1.0.2

- "Your auctions" counts again: sales and expired auctions are now read from the mailbox (the invoice of each sale, the "Auction expired" mail), since the game hides the chat lines about them from addons. Statistics update when you open the mailbox, and sales made while you were offline count too. Each mail is counted once.

## 1.0.1

- Fixed Lua errors "attempt to index local 'msg' (a secret string value)": the game now hides some chat and error lines from addons. VendorFloor skips those instead of reading them. Purchases are still recorded through the auction house events; sales and expired auctions were no longer counted until 1.0.2.

## 1.0.0

- VendorFloor is now a tab of the auction house window, next to Buy, Sell and Auctions, instead of a separate window beside it. The tab is added with LibAHTab, the library Auctionator uses too: the tabs of all addons stay visible in one row, and Blizzard's tab list is left alone (changing it would taint your bags).
- Laid out like the auction house's own tabs: scan buttons on top, the lists (Vendor, Disenchant, Crafting) and the profit filters on the left like Blizzard's categories, the result list with column headers (price, value, profit, quantity) on the right, the buy button bottom right. Blizzard buttons, input field and insets, title in the window's title bar. Your gold stays visible below it.
- Column headers in Blizzard's style; click one to sort by name, price, value, profit or quantity, click again to reverse. The buy button follows the order shown.
- The menu opens as Blizzard's context menu and no longer slides under the list.
- Watchlist: a fourth list for items you want at or below a price of your own, optionally up to a number of units (done, it leaves the list). Add items in Menu > Watchlist or "Edit watchlist" (shift-click an item into the field). "Scan" on this list searches each watched item; normal and full scans fill it too. Watchlist purchases are collected from the mail but never sold to a merchant.
- Name suggestions while typing (from the third letter) in the watchlist and ignore list: items VendorFloor has seen in the auction house, your purchases and your bags. Up/Down to choose, Tab or Enter to take one. The list is built in small steps so the game does not stutter.
- Ignore list as a window (Menu > Ignore list): every hidden item with a button to show it again, or all at once; items can be hidden by name there too. No chat command needed any more.
- Scroll bar on the result list.
- Spending limit per session and bag slots to keep free (settings, both off by default). Purchases still in the mail count as taken slots until you visit the mailbox.
- Right-click on a find opens a small menu: hide the item, or add it to the watchlist with its price filled in. Before, a right-click hid the item at once.
- Settings: minimap button on or off, and "Forget unsold purchases" (with a confirmation).
- `/vfloor help` only lists the three commands left (`/vfloor`, `buy`, `options`); everything else is in the window. The old commands still work.
- "Your disenchants" and "Your auctions" show item names instead of bare item IDs: items the game has not loaded yet are requested and the window fills in. Both windows in Blizzard's dialog look.
- Optional: disenchant value, latest auction price and watchlist limit in item tooltips (settings, off by default).
- New setting "Small tab": the VendorFloor tab only as wide as its text, so more addon tabs fit in one row. Until you set it, it follows Auctionator's "Small tabs".
- The auction house opens on the tab you used last: leave it on VendorFloor and it is there right away next time.
- Away from the auction house (crafting button in a profession window) VendorFloor still opens as a window of its own.
- No longer tied to Auctionator: works with any or no other auction addon.
- The "Craft profits" button sits above the profession window now. Below it, it could cover the "Create" button so that only "Create All" worked.

## 0.9.3

- Full scan works again. The request went out while a search was still under way, and the auction house drops such a request without an answer. VendorFloor now sends it once the auction house is free and sends it again if it is dropped.
- The full scan button can be clicked while a scan is running: the click stops the scan, continuous mode picks up again after the full scan.
- When a full scan cannot start, the status line says why.

## 0.9.2

- Full scan fixed for real: the auction house only answers a full scan started by a click. Continuous mode started it on its own, so the request was silently ignored and the scan hung on "waiting". Continuous mode now leaves the full scan to you: the button lights up when one is allowed. An unanswered full scan no longer blocks the button for 15 minutes.
- Merchant sales are only counted for items you sell (right-click or drop on the merchant), not for items split, moved or destroyed while the merchant is open.
- Mail collection also uses the free slots of the reagent bag.
- Disenchant purchases are counted down correctly when collected from the mail.
- Own-auction chat lines with positional placeholders (other client languages) are recognised.
- Ledger page: losing days hang below the zero line in the share image; the "Fastest sellers" bars match their labels.
- Several guards against missing game APIs and early calls.

## 0.9.1

- Full scan works next to Auctionator again. The auction house allows one full scan every 15 minutes for everyone: when Auctionator (its full scan or autoscan) had just used it, the auction house ignored VendorFloor's request and the full scan waited 10 minutes for nothing. VendorFloor now reads the auction list of any full scan that arrives, also one Auctionator started, and gives up after 90 seconds instead of 10 minutes.
- New "Report a bug" button in the settings window: shows the link to the issue page, ready to copy with Ctrl+C.

## 0.9.0

- Settings in a window of their own instead of a page in the game's options: drag it anywhere, it stays open while you play and every change applies at once. Open it from the menu (Settings) or with `/vfloor options`; Options > AddOns > VendorFloor only points to it.

## 0.8.6

- Brighter icon that stays readable on the round minimap button.

## 0.8.5

- New icon: a gold coin in a sniper reticle, for the minimap button and the addon list.

## 0.8.4

- Less work outside the auction house: casting spells no longer reads the bags (only Disenchant does, and not in combat); looting no longer rescans the bags for the purchase tracker or an empty disenchant basket. Sales at a merchant are still counted.
- The window redraws at most ten times a second while item data loads during a scan, and its buttons no longer rebuild their frame on every hover.
- Closing the auction house now also ends a running scan, check or quote and frees the full scan's auction list.

## 0.8.3

- Full scans on a client with an empty item cache (a fresh install, or a client language you play for the first time: the cache is kept per language) found almost nothing, because most items had not loaded within 30 seconds. The scan now asks for each item once and keeps waiting as long as items keep arriving, up to 3 minutes.
- Normal scans also pick up items whose data arrives later.

## 0.8.2

- The disenchant basket is its own small window now, not a button on the mail window. It only appears for characters that can disenchant, and only when new disenchant purchases arrive in your bags, or when you open it by hand (Menu > Disenchant basket). It closes when it is empty or with its x, and you can drag it anywhere.

## 0.8.1

- Removed fallbacks for old clients (bags, addon info) and the spare minimap button that was only used without LibDBIcon.
- Code check with LuaLS and the WoW API annotations runs with every change.

## 0.8.0

- Disenchant basket: items bought on the disenchant tab go into a basket. At the mailbox a "Disenchant basket" button appears below "Collect purchases": each click disenchants the next item, no cursor, no searching the bags. It also works on a key (Key Bindings > AddOns > VendorFloor), anywhere, not only at the mailbox. Every disenchant is still one click or key press. In combat the button does nothing.
- Vendor purchases that land in the reagent bag (profession bag) when collected from the mail are now sold at the merchant like the rest.
- An auction the auction house refuses to sell ("Internal auction error") is no longer offered again and again: each auction is bid on once, then the next one is checked.

## 0.7.0

- First release out of beta.
- While a full scan runs, the window says what is happening and that the first finds appear in about a minute, instead of an empty list.
- The progress bar shows "loading item data" in the second half of a full scan instead of "waiting for the auction house".
- "1 find" and "1 craft with profit" instead of "1 finds" and "1 crafts"; no stray comma before the profession list.
- The disenchant tab explains where its values come from (WoW Forever tables and your own results).
- New addon description in the addon list and in addon managers.

## 0.6.4-beta

- Now also on Wago Addons.
- Own minimap and addon list icon.
- Own auctions: a buyer or an expiry is counted for the oldest auction without a buyer yet, so expired auctions are no longer missed after a sale.
- Automated tests (busted) for prices, minimum profit, disenchant values and own auctions run with every change.

## 0.6.3-beta

- Minimum profit in percent right in the window: click for more, right-click for less. It also hides finds that are already listed.
- New Menu button: statistics, your disenchants, your auctions, export and settings, without chat commands.
- Wands made by enchanters are no longer offered as disenchant finds; an item the game refuses to disenchant is remembered and hidden too.
- The saved finds follow every quick scan, check and purchase, not only the full scan: the next visit no longer starts with finds that are long gone, and new finds from quick scans are kept.
- Every checked item updates its stored price (median and cheapest listings), so prices stay fresh between full scans.
- The tooltip of a disenchant find says whether its value comes from your own disenchants or from the general table.

## 0.6.2-beta

- VendorFloor learns from your own disenchants: it records what each item gave you, and after 3 disenchants of an item (or 5 of the same kind and item level) it values finds by your real results instead of the general table.
- New command /vfloor de shows your recorded disenchant results.
- VendorFloor records your own auctions (also when posted with Auctionator): how long until a buyer is found, the price that sold and how many expire. Disenchant materials and crafted items are valued at the price that really sold and by the share that sells. /vfloor sales shows it.

## 0.6.1-beta

- Much faster buying of gear finds (disenchant tab, gear in the vendor tab): a purchase check that gets no answer gives up after 5 instead of 15 seconds, tries the plain item key right away, and remembers per item which key works.
- Each tab scans for itself: "Scan" on the disenchant tab reads only green and blue weapons and armor, the vendor tab only looks for vendor finds (lighter on the frame rate). The crafting tab gets a "Prices" button: one search per reagent and product of your recipes, the current price goes into the price history. Continuous mode follows the tab shown; full scans still fill every tab.
- Realistic material prices: disenchant values and crafting use the price of the cheapest listings (the price a sale has to beat, or the price you buy at) instead of the median, which was too optimistic (a shard valued at 25s that sells for 22s).
- Disenchant values now follow the WoW Forever table: rows by the level required to equip the item (not its item level), the same row for green and blue items, a shard chance of about 4% for greens. Before, the Classic table by item level gave values one band too high or too low.
- Disenchant finds are grouped by item: all levels and suffixes of an item are one row (they disenchant the same). Buying tries the cheapest variant first, then the next.
- Disenchant finds show their disenchant value ("DE ~13s 19c") instead of a vendor price in the list, the status line and chat.
- Items bought on the disenchant tab can be taken out of the mail with "Collect purchases" as well.
- Removed the market tab and posting: too many questionable finds and checks. Price history stays (disenchant materials, crafting).
- Disenchant tab between full scans: normal scans and quick rounds also find gear below its disenchant value (with the prices stored by earlier full scans).
- The finds of the last full scan (up to an hour old) are back when you open the auction house again, so the tabs are not empty until the next full scan is allowed. They are checked when you click them.
- At most 150 checks per round, the most promising first; the rest follow in the next round.
- Sound and taskbar flash once per round (at most once a minute) instead of per find; the check counter counts up correctly.
- Quieter chat: no line per find any more, one line per round with the new finds per tab (sound and taskbar flash stay).

## 0.6.0-beta

- New tab **Crafting**: which of your learned recipes make a profit right now. Product value: auction house after the 5% cut or a merchant, whichever is more; reagents: auction house or merchant, whichever is cheaper. Recipes are read when a profession window is open (a "Craft profits" button there opens the tab), merchant prices of reagents when a merchant window is open, auction prices come from full scans. `/vfloor craft` lists the best ten in chat.

## 0.5.0-beta

- Three tabs, never mixed: **Vendor** (below what a merchant pays), **Market** (far below the usual price, to sell again on the auction house) and **Disenchant** (green and blue weapons and armor below what disenchanting them brings).
- Price history: every full scan stores the usual price of each item (median, last 14 days). The market tab uses it; it gets better with every day of full scans.
- Disenchant values after the Classic disenchant tables, with the materials at their usual price (an estimate: WoW Forever may differ).
- Posting: in the market tab a "Post" button puts the next item bought there on the auction house for 24 hours, just under its usual price and never below cost plus the minimum profit. One auction per click. Sales come from the seller mails and go into the ledger.
- Minimum profit in percent and per bag slot (whole auction), for all tabs: `/vfloor percent 20`, `/vfloor slot 10s`, also in the settings.
- Quick rounds: items found below vendor price before are kept on a watch list; continuous mode checks the most frequent of them one by one (two quick rounds, then one full item list), and runs a full scan whenever one is allowed. `/vfloor quick` starts one by hand.
- Taskbar flash on new finds while the game is in the background (`/vfloor flash`, settings).
- New look: flat dark window in the colours of the web page, gold accents, flat buttons (also at the mailbox and merchant), a "Continuous" switch, zebra rows and a clearer progress bar. Larger text throughout; the buy button shows its amounts in dark text so they stay readable on gold.
- Fix: single items (e.g. bags) could show hundreds of units for one auction, with a unit price below 1 copper and a huge fake profit. Units per auction are now capped at the stack size, and prices below 1 copper per unit are ignored.
- Fixed: the "Sell purchases" button at a merchant (and "Collect purchases" at the mailbox) could appear as an empty red bar without its text until the bags changed.
- Minimap button (LibDBIcon, so minimap button collectors can take it): left-click opens the ledger export (at the auction house: the window), right-click prints the totals, the tooltip shows today's and the total profit. Drag to move, `/vfloor minimap` hides or shows it. VendorFloor also appears in the game's addon menu next to the minimap.
- Continuous mode: between two rounds the scan button shows "Stop (12)" with the seconds to the next round, so it is clear the loop is running. While a round, the checks or the loop run, the button stays pressed in. A click stops it.
- Fixed: the arrow between auction and vendor price showed as an empty box.
- Progress bar shows its text: percent of the full scan, "checking 12 of 40 (30 %)", or the auctions read so far.
- Fixed: after a purchase the round could stop with "Bought." and a half-full bar, because the auction house kept reporting that it was not ready for the next query. Such a query is now sent anyway after 10 seconds. `/vfloor debug` prints the internal state if it still happens.
- Sales by other addons count: bought items sold at a merchant in any way (for example by an addon that sells grey items automatically) now go into the ledger. VendorFloor counts them from the bags.
- Faster checks: a check waits 3 instead of 6 seconds for an answer, and a find that stays silent twice (sold out meanwhile) is skipped for 30 minutes instead of being checked every round.
- Fewer useless checks: an item checked without a buyout below the vendor price (for example one with bid-only auctions) is skipped for 30 minutes, unless a cheaper listing appears.

## 0.4.0-beta

- Ledger per day and per item: spending, sales and real profit per calendar day (last 120 days), and per item how many were bought and sold and how long they waited until the sale.
- `/vfloor export`: the ledger as text to copy into the new web page https://bencepo.github.io/vendorfloor/ (profit per day, best items, holding time). Nothing is uploaded; the page runs in your browser.
- LevelTrail, if installed, shows your VendorFloor profit next to your gold curve and per play session.

## 0.3.0-beta

- Full scan: reads every auction of the auction house at once (allowed every 15 minutes). Each auction comes with its buyout, so finds appear complete and without checking each item. Between full scans the normal rounds keep running.
- Collect purchases: a button at the mailbox takes the items VendorFloor bought out of the auction house mail.
- Sell purchases: a button at a merchant sells them, at most as many as VendorFloor bought, so items of your own stay.
- Ledger counts sales and the profit they really made, profit per hour and what is still to sell. `/vfloor stats` shows the totals, `/vfloor forget` clears the purchases still to sell.
- Progress bar for full scans and checks, and a summary line with the cost and profit of the whole list.

## 0.2.2-beta

- Faster checking: results the auction house already holds are read at once instead of after a 15 second wait.
- Fewer lost finds: a check without an answer is tried again later instead of dropping the find, and several variants of one item (e.g. "of the Bear", "of the Monkey") whose data is still loading are all kept.
- Stackable goods appear in the list right after the scan; the check then counts the units below vendor price ("?×" until then).
- Single items are checked first, best potential profit first.

## 0.2.1-beta

- Fixed: the window failed to open with "attempt to index upvalue 'L'" when the texts file had not been loaded. VendorFloor now falls back to English texts.

## 0.2.0-beta.2

- English interface; German when the game client is German.
- Key binding "Buy next find" (Options > Keybindings > AddOns) and `/vfloor buy`: each press checks or buys the best find.
- Stackable goods are checked before they are listed, so the list shows how many units are really below vendor price.
- Each row shows the total profit and the number of units.
- Right-click a find to hide that item for good. `/vfloor ignore list` and `/vfloor ignore clear`.
- Settings under Options > AddOns > VendorFloor: alert sound, continuous mode, pause between rounds, minimum profit.
- Session ledger in the window (buys, spent, vendor value, profit) and `/vfloor stats` for totals since install.
- The version is shown in the window title and in `/vfloor help`.
- The list is cleared when the auction house closes, since prices change in the meantime.

## 0.1.0-beta

- First release. Finds auction house listings priced below vendor value and buys them on click.
- Only auctions with a buyout price are listed; bid-only auctions are ignored.
- Adjustable minimum profit per unit (`/vfloor profit`).
- Interface currently in German.
