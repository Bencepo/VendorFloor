# Changelog

## Unreleased

### New

- **Groups: weapons and blue items by their own price**. A weapon, a blue or an epic is valued by what this very item usually costs (from 3 days of prices on), no longer by the low end of its whole group. That low end is about the vendor price for weapons, so good weapons and blue items hardly ever showed up. Wild asking prices do not count: the price has to be steady, and the value is at most what most items of its kind cost. The tooltip says where the value comes from.
- **Snipe: group finds**. Switch on "Group finds" at the bottom of the Snipe page, and gear your groups look for shows there, too, when a round finds it cheap enough. It goes by the prices of your last full scan (up to 2 hours). Vendor finds go first, and purchases count for Buy > Groups. Off by default.
- **Groups: the full scan keeps prices per suffix**, so "of the Monkey" and "of the Owl" of one item have their own price history without a live search.
- **Groups learn from what your sales bring**: when your sales brought less than the finds were counted with, new finds are counted lower. It starts after 30 finished purchases, and details like slot, suffix or item only count once they foretold your sales better. The tooltip shows it.
- **Groups: "Max. per suffix" counts for gear without a suffix, too**: a single piece that costs more waits under Held back.
- **Sell: a lone high price is not followed**. When the only others ask more than 1.5 times what you counted on when you bought a piece, yours goes up at 1.2 times that, and lower after tries that ran out. Far above it hardly anything sells.
- **Sell: slower steps down**. Gear nobody else lists gets 10% cheaper after every third try that ran out, no longer 25% after each one. Faster cuts sold no better.
- **Sell: more patience**. Gear goes to a merchant or the disenchanter for lack of buyers after five tries at the earliest, no longer two. What you bought in Groups is posted at least once first, at the price you counted on.
- **Sell: lost deposits no longer make you give up**. They are gone either way; only whether another try pays decides.
- **Search: a button resets everything**: text, category, level, rarity and the other filters in one click. It shows while something is set.
- **The export for the website is gone**: the numbers are on Sell > Statistics. A right-click on the minimap button opens it, also away from the auction house.
- **Groups: weapons "of Stamina" are never a find**, whatever the group says. Nobody buys them.
- **Groups: dear gear needs more room**. From 2g on a piece has to be at least 38% below its group price: with less it tied up much gold and earned little. Weapons and blue items valued by their own price are left out of that.
- **Groups: the profit counts the deposits of every try**, as many as your own pieces took until they were gone, no longer just one.
- **Groups: "of the Gorilla" counts as sought after** by shamans and paladins.
- **Faster sniping**: the quick round asks for 200 items in a few seconds, no longer one by one: the 100 that paid off best every time, the others on your lists in turn. Continuous sniping reads the auction house in parts and comes back most often to those that bring you finds. The pause between rounds can be set to 0 (Settings > Snipe).
- **Fewer frame drops**: buying in Groups, opening the auction house, posting, the full scan, collecting mail and the Snipe page do far less work per frame. The full scan does not take longer for it.
- **Faster full scan**: the auctions are read while the list still arrives, no longer only after it. That saves about a third of the time. Thanks to rpearson-catdevnull.
- **Price history takes half the memory**: it is packed once, in the background after login. The saved file gets smaller, too. `/vf history unpack` turns it back, needed before going back to an older version.

### Fixed

- Cheapest bag items: Delete works again, and one click is enough. Only rare and quest items, stacks without a known value and those worth more than 20 silver (Settings > Bags) ask first; after Yes you click the trash button once more.
- Snipe: the text next to the ring at the top stands in the middle.
- Snipe: the next finds no longer lie over "Bought today". They keep room for two rows, the open purchases scroll. Thanks to rpearson-catdevnull.
- Crafting: "Craft profits" in the profession window opens the recipes again when Snipe was on screen. Thanks to rpearson-catdevnull.
- Sell: gear no mail ever came for, such as after the realm went down, no longer stays on the books as held. A day later it is booked as sold when the game had told of the sale, else it is only taken off. A mail that still comes is not counted twice.
- Sell: after three days and three tries a single dear day no longer keeps a piece held that is listed below its cost.
- Sell: blue items and weapons nobody else lists are priced by their own steady price, not by similar items.
- Groups: an auction the latest full scan no longer found does not cap the price of similar items any more.
- Statistics: lost deposits of what you bought in Groups come off the Groups profit, also those of the past.
- Sales read from the mail were booked an hour too early. Tries that ran out just before a sale counted as tries since, and the time a sale takes came out too short. Past sales are corrected.
- Sell: what you just bought in Groups no longer counts as the current low of others, which showed it as "below cost" until the next search.
- Sell: a piece is no longer held for the usual price when the current low is near what you counted on when you bought it.
- Sales and auctions that ran out are booked to the post they belong to when several of one item were up.
- Deposits lost on a piece you have sold no longer count against the next one.
- Search: weapons without a suffix, like blue ones, show their DPS again.
- Search: a search or a clicked item no longer waits forever when another page of results came in at that moment. What you ask for goes first, and a search the auction house dropped goes out again by itself.

## 2.2.0

### New

- **Worth more than the merchant pays**: what you bought on Snipe is no longer sold to a merchant when disenchanting or the auction house brings clearly more. The merchant's panel lists those items with the better way and how much more it brings; the x sells one there all the same. A find on Snipe says it before you buy.

- **Alone in the auction house**: a piece of gear nobody else lists gets 25% cheaper after every try that ran out, until it sells. A margin is always left. Not when the only other auction asks far more: then yours goes down in small steps.

- **Mailbox: send and read letters**. Your characters stand in a list, the one you write to most is chosen already. The subject fills itself from the gold and the items. Attach as much as you like: more than 12 items go out in several letters by themselves. Letters open right in the window, with reply, return and delete.

- **Missed finds stay in sight**: a find on Snipe that is gone before you could buy it stays in the list for 30 seconds, struck through, below the ones you can buy. So you see that sniping works, even when others are faster. Settings > Snipe switches it off.

- **Profit of the week and of all time**: two more lines under "Bought today" on Snipe, for everyone who likes to see the number go up. Off by default: Settings > Snipe > Show week and all time.

- **One click less on Snipe**: the button says "Buy" or "Get quote" right away instead of "Check", because every find was checked when it was found. An item takes one click, stackable goods two.

- **Your scan goes first**: a click on Full scan always wins over sniping. One click is enough, also while a search is still under way or a find is open. Only a purchase already sent finishes first, then the scan starts by itself.

- **One sound per find**: it plays the moment the find is there, not again at the end of the round. The ready sound is left for purchases you started.

- **Buy 75 of them**: set an amount for goods that do not stack, too. Every auction is still one click, the button counts along ("Buy 13 of 75") and stops when you have them. When the next one is clearly dearer than the first, it asks for a second click.

- **Disenchant shows how many**: the list has a "Units" column now, the auctions that are worth it at your minimum profit.

- **Sell sorts by what you can do**: sorted by price, the goods to post stand on top. Below them the rest by kind: already listed, below usual price, below cost, disenchant, vendor.

- **Sell says where a price comes from**: under it stands in small what it follows, such as "like similar items", "usual price" or "2 tries unsold", in place of short tags like "sim" and "mkt". The same under a current low that does not count ("too high, ignored").

- **The right amount from the profession window**: Search there, click a reagent, and the amount you still need is filled in, less what is in your bags. Shopping lists with amounts do the same.

- **Which one is it?** Results on Buy show the suffix, such as "of the Monkey", under the name. Before, the same name could stand there many times.

- **Try it on**: Ctrl-click an item in the search on Buy, in the results or among its auctions, and the dressing room shows it on your character.

- **No gold tied up for long**: what you bought to sell again is no longer held for weeks as "below cost". Three days after the purchase, when the market has stayed below it or yours ran out three times, Sell offers it at today's price, or says merchant or disenchant when that brings more. The loss stands under the price, and nothing goes out without your click. The hold "below usual price" ends after three days, too.

- **No second mistake**: Groups holds an item back for two weeks when your last two sales of it brought less than they cost.

- **Easier to read**: the small page switch in the settings has larger, brighter text, and none of the shadow that blurred the selected page. The main buttons lost that shadow, too.

### Waylaid

- Costs include the crate or writ itself, with a breakdown in the tooltip. Thanks, Nafancheg (#177).
- Materials in your bags are counted and the missing amount is filled in for you; what several best options need adds up. Thanks, Nafancheg (#177).
- Crates, writs, materials and places appear in the language of your client. On Russian clients the fast scan and the bag counts work now. Thanks, Nafancheg (#176).

### Fixed

- Snipe: a purchase the auction house does not confirm is counted all the same when the gold was paid. When somebody was faster, the chat says so and the find shows as missed. Before, "Purchase sent" was the last you heard of it.
- Sell: Scan all asks an item again when the auction house gave no answer, and says how many are missing. Before, such an item counted as scanned. The line below now tells how many prices came at once and how many are left.
- Statistics take the lost deposits of Snipe purchases you put in the auction house (ran out or cancelled) off the Snipe profit.
- Russian is complete: 113 new texts, and 169 revised or added after testing in the game. Thanks, Nafancheg (#170).
- Waylaid: when the turn-ins give back more than they cost, the plan and the lists show it as a profit, not as a minus.
- Waylaid: the money from a writ's Coin Pouch is now a careful estimate for every writ, by its rank, instead of single reports for a few. The planner shows what you pay first and what comes back later.
- Waylaid: the planner leaves out writs your character is too low for (Expert from level 20, Artisan from level 35), and remembers finished writs for each character.
- Waylaid: no more boxes in place of signs on Russian clients, short names in the planner. Reported by Nafancheg (#170).
- Translations: 19 texts were always shown in English, such as the first steps and the names of the sounds. Thanks, Nafancheg (#173).

## 2.1.3

- Fixed: disenchant values follow WoW Forever's drops. Green weapons of item level 21-30 give Greater Magic Essence, blue gear of item level 16-20 dust and essence instead of a sure shard, green gear of item level 21-25 more shards, item level 61 and up more essence. Thanks, Nafancheg (#178).

## 2.1.2

VendorFloor 2.1 for everyone: everything new is listed under 2.1.0 below. 2.1.0 and 2.1.1 were betas.

### Fixed

- Snipe: a click on a find in the list no longer buys it. It only selects the find and checks it; a purchase needs a press of the button (or key) while it says "Buy".
- Sell: a purchase nobody else lists is no longer held as "below cost" after it ran out unsold. It goes up at your break-even again.
- Full scan: after a long break the auction house does not answer at first. One click is enough now: VendorFloor asks again by itself for up to two and a half minutes, and the other searches go on meanwhile.
- Your auctions: "In the mail" follows every sale at once. Parts of a stack count, too, and sales that left the auction house's list stay counted after closing it or a /reload.
- Buying many of an item that does not stack: the list stays where it is instead of starting anew after a purchase, and other auctions at the same price go first, without a wait.
- Groups: a live search with a group that names only a quality (all blue rings, for example) no longer stays at "evaluating" for minutes.
- Groups: a new, imported or changed group starts with the prices VendorFloor has already seen. Deleting your groups and importing them again no longer costs what they had learned.
- Russian: the translation is complete, 433 more texts. Thanks, Nafancheg (#170).
- Gear without a suffix that you bought to sell again was handed to the merchant or put in the disenchant basket.
- An item with a suffix bought before its data had loaded was booked as the plain item, so its price paid was lost.

## 2.1.0

VendorFloor 2.1: a page just for sniping, groups that tell you what is worth buying, and a Sell side that knows what you paid. If something goes wrong, please tell us (Settings > Report a bug).

### New

- **Snipe**, the first page now: auctions below what a merchant pays, the best one large on top with its buy button. It goes on while you are on Buy or Sell, in a small window with the same button. "Min. profit per find" counts all units one click buys, "per unit" keeps out goods that earn next to nothing apiece.
- **Groups** (Buy > Groups): name what you want, such as one-hand weapons "of the Monkey", level 1-30, or a list of materials. A full scan or a live search shows what is on sale clearly below its value, learned from prices and from your own sales. Categories, folders, export and import as text, blue and epic gear, a limit for the gold tied up in one suffix.
- **Disenchant** has a list of its own in Groups, filled by every full scan.
- **Item card**: right-click an item in any list. What is left of it at the auction house, disenchanted or at a merchant, next to what you paid and your own sales.
- **Today** (Settings > General, or `/vf today`): what is worth doing now, the most gold first.
- **Sell** knows what you paid, the deposits you lost and how often an item ran out unsold, and sets the price by it. It says when a merchant or disenchanting brings more, and never gives up something you bought at a loss without good reason.
- **Your auctions**: the check for undercuts takes seconds with 100 auctions, and cancels are offered only where they pay.
- **Mailbox**: sold, bought, expired and cancelled auctions at a glance with the profit of every sale, collected with one click.
- **Statistics**: what each day brought from Snipe, Groups and Crafting, and which goods, slots and suffixes sell.
- **Crafting**: set a stock for a recipe, and VendorFloor tells you how many are missing.

### Where things went

- Profit is called Snipe. Crafting is a tab of Buy, and the watchlist and Market Flips are categories in Buy > Groups. Your entries and limits are kept.
- Buy has four tabs: Search, Groups, Crafting and Waylaid. Search history and shopping lists are under the search box.
- Snipe has two minimums, per find and per unit. Those in percent and per bag slot are gone.
- Settings have six tabs. The look "Auction house (Blizzard)" is gone; who used it gets the default look.

### Also new

- The window can be resized at its bottom right corner.
- One key or macro clicks the main button of every page.
- Shift-click an item to search for it.
- Click a column header to sort Sell and Your auctions.
- Buy and Sell can be switched off for those who only want to snipe.
- For other addons: `VendorFloorAPI.GetDisenchantValue(item)`.

### Fixed

- Sales were counted twice, so the sell rates shown were too high. Existing numbers are corrected.
- Items with a random suffix are compared only with the same suffix, never with other variants or the plain item.
- Your own auctions, also those of your other characters, no longer count as the lowest price of others.
- An auction that sold or ran out is no longer reported as cancelled.
- A full scan starts at once with your click and no longer slows the game down while it is evaluated.
- Cancelling and buying work while the search runs in continuous mode.
- "Buy anyway" for a price far over the usual was blocked by the game.
- Texts that were cut off, tooltips that stayed on screen, item numbers instead of names.

## 2.0.1

- Fixed: a click on a find in the Profit list could buy it at once. A click now only selects the find and checks it; a purchase needs a press of the button (or key) while it says "Buy".

## 2.0.0

VendorFloor 2.0: VendorFloor becomes a full auction house addon. Three sides, Buy, Profit and Sell, a Waylaid tab with a goal planner, shopping lists, price history, statistics, cheapest bag items, a new look, and many fixes.

### Buy

- The Buy side is the auction house itself: the game's categories, a search box with suggestions, the game's filters (level, usable, exact match, rarity), and results with what is on sale, the usual price and the cheapest price. Click an item for its auctions, cheapest first. A fresh install opens here.
- Buying: one auction per click, or stackable goods by amount ("Buy 5 for 12g 40s"). A question comes only when the price is far over the usual price.
- Search history: every search with its filters; click to run it again.
- Shopping lists: named lists of search terms with price limit, level, quality and quantity. Search a whole list in one go; import and export as text.
- Price history: a chart of the last 21 days and a table of the days.
- Waylaid: Waylaid Crates, Craftsman's Writs and a Goal planner. Every crate and writ with what it asks for and gives, the cost per Merchant's Favor or per reputation, and the net cost after cashback and coin pouches. The planner finds the cheapest way to an amount of favor or a reputation rank, takes each writ once, groups the turn-ins into a short route and buys the materials one click at a time. Legacy talents count. Replaces WaylaidCost.

### Profit

- The former Buy side (Vendor, Disenchant, Market Flips, Crafting, Watchlist) with Scan, Full scan and Continuous.
- Big finds at once: a vendor find with a large profit is checked first and shown the moment it is confirmed, with sound, ready for your click.
- Full scan button in the header with its progress; it updates prices, weapon DPS and Waylaid prices.
- Market Flips are stricter: the whole listing is looked at, falling markets are followed, thin listings are skipped, and only as many units as sell in a few days are bought. New settings for the minimum days, auctions and the market value window (thanks, BKMorpheus). "Check an item" checks one item on demand.
- Disenchant finds are valued more carefully: their own margin, materials at what they really sell for, deposits counted, at most 5 of an item until you know its results.
- Crafting: click a recipe to choose how many to craft; compare buying the product ready-made with crafting it, then buy the missing reagents one after the other. Ignore recipes with a right-click.
- Crafting info in the game's profession window: what the reagents cost, the profit, and a Search button. Merchant reagents show whether the auction house or the merchant is cheaper.
- Profit column in two: per unit and net (thanks, user_ca09ncaifdyo4ji5). New "Minimum net profit" filter.

### Sell

- Sell tab: everything in your bags the auction house takes, your flips first. Click to search the current low, then post with one click; on WoW Forever the newest auction at the lowest price sells first, so no undercut is needed. Below your break-even or floor an item is held. Flips and crafts remember the price you counted with. "Post next" goes on to the next item.
- Your auctions: your running auctions with the lowest price of others; undercut ones in red. "Check for undercuts", then cancel them one click each. A summary bar shows what is on sale and what is in the mail.
- Statistics: today, week, month or all; net profit, sold, bought, margin per flip, profit per day and your five best items.
- Cheapest bag items: for full bags, your stacks cheapest first by vendor, auction or disenchant value, with Sell, Delete and Ignore. "Inventory is full" names your cheapest stack in chat.
- The "Sell purchases" button at merchants can be switched off (thanks, BKMorpheus).

### General

- Item tooltips: Vendor, Auction (the latest price with its age) and Disenchant, each switchable.
- Settings in tabs: General, Buying, Profit, Selling, Flips, Alerts, Prices and Look, long tabs in pages, with Export and Import at the bottom.
- Menu and settings in one window. Buy with one key: set the "Buy next find" key or create a buy macro.
- Choose the sounds for finds, watchlist finds and the ready cue, including SharedMedia sounds.
- Choose the side and page VendorFloor opens on.
- Import Auctionator's price history once, so Market Flips keep their days without Auctionator.
- Other addons (TransmogSweep, Bonanza, ProfCD) use VendorFloor's full scan and prices.
- Share settings: Export gives your settings as one line of text; Import shows every change before anything is applied.
- What's new: after an update a window lists the changes once; the sparkle button in the settings header opens it any time.
- Report a bug: the bug button in the settings header gives the link for a new issue and a report to copy (version, client, the errors the addon caught). When the addon causes a Lua error, a small message says so once (never in combat).
- Window look: opacity, background colour (or none) and an accent colour of your own.
- Commands: /vf shows or hides VendorFloor at the auction house, /vf menu opens the menu.

### Look

- Every window in VendorFloor gold (styles Logo, Slate, Graphite, Copper; "Auction house (Blizzard)" keeps the game's look): its own header with the logo, the sides as a switch, symbols on the buttons.
- Amounts always in gold, silver and copper colours, with at most one small arrow: green up for cheaper than usual or a profit, red down for more expensive or a loss.
- Drag the header (or the game's title bar) to move the whole auction house; right-click the header puts it back.
- The disenchant basket appears in Edit Mode and snaps.
- No text is cut off any more.

### Translations

- German and Russian are complete for 2.0. Thanks, Nafancheg, for the Russian translation.

### Fixes

- No more taint: the game's popups and Escape menu stay untouched (no more blocked actions).
- No more short stutters while the auction house loads item data or after crafting.
- Prices of items that do not stack are no longer divided by the number of auctions.
- One price per item: duplicate price records are merged once after the update.
- Crafting costs and profits add up, on one price basis, with a breakdown in the tooltip. Merchant prices are read on WoW Forever again.
- Sell tab: prices in copper instead of whole silver; items worth only the vendor price say "Vendor it".
- Your auctions: cancelling is fast, "In the mail" counts each sale once, no empty names.
- Several auctions of an item at the same price can be bought one after the other.
- Auctions are posted for 2 hours by default (lowest deposit).
- The window opened from the profession window closes with its X and Esc.
- Waylaid: costs name their source, and the planner no longer makes the game stutter.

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
