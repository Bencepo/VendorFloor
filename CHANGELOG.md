# Changelog

## Unreleased

- Snipe: "Min. profit per find" counts the whole find instead of one unit, because one click buys all of it. 40 leather at 15c each are a find worth 6s. Finds of several units show the profit of each below their total.
- Item card: right-click an item on Snipe, Sell, Groups, Crafting or in a search. It shows what is left of it at the auction house, disenchanted or at a merchant, the best way first, next to what you paid, deposits lost, prices and your own sales.
- Today (Settings > General > Lists and tools, or /vf today): what is worth doing now, the most gold first: posting, finds, crafting for your stock, merchant, disenchanting. A click leads there.
- Crafting: keep a stock. Right-click a recipe and set how many you always want to have. The list shows "2 / 10", and the prompt suggests what is missing.
- Statistics: what you bought through your groups and then gave to a merchant or disenchanted counts with its loss. Before, a group looked better than it was.
- Sniping goes on by itself when something interrupts it, such as changing the window's size. Only Stop, the pause button or leaving the auction house ends it.
- What you bought to sell and then gave to a merchant or disenchanted no longer counts as gold tied up in unsold gear. Bought back, it counts again with what you paid. What you paid is kept for 90 days instead of 30.
- Snipe: today's purchases are one line with their number and profit. A click opens the last five, the rest scrolls. The room goes to the find.
- Groups: a limit for the gold tied up in unsold gear of one suffix ("Max. per suffix", off until you set it). Finds that would go over it wait under Held back until something sells.
- Sell: something you paid for is no longer given up to a merchant or to be disenchanted at a loss, unless the deposits it lost are already as much, or it ran out three times and even its usual price would not bring more.
- Sell: the price column says what is going on: "1 already listed", "below cost", "below usual price", or what a merchant or disenchanting brings.
- The merchant's sell button and the disenchant basket never take a variant of an item that you bought to sell again. The cheapest bag items count what you paid.
- Groups: a long list shows its first 30 finds, in the order you sort by. A line below them opens all.
- Snipe: the find at the top is always the one with the highest profit, however you sort the list below it.
- Snipe is about one thing: auctions below what a vendor pays. Every round looks for them, half as many again as before.
- Your auctions: "Check for undercuts" asks for 50 items at once and searches one by one only those somebody offers for less. With 100 auctions that is a few seconds instead of minutes. One click is enough: it waits until your auctions and their items are known, so no result gets lost any more.
- Sniping goes on while you are on Buy or Sell: a small square window shows its best find with the buy button. Drag it anywhere, change its size at the corner, pause or close it (Settings > Snipe switches it off for good). It rests on Buy > Groups and Buy > Crafting.
- Sniping steps aside at once when you search, post or check on the Sell side, instead of making you wait for the end of its round. It goes on 8 seconds after the last thing you did there.
- Gear to disenchant has a list of its own, Buy > Groups > Disenchant. Every full scan fills it: price, what the materials bring, profit, with a minimum profit of its own next to it (it starts at 1s 50c). The live price is checked before you buy, and purchases go to the disenchant basket.
- Sell > Statistics shows disenchanting in a row of its own: what you spent and what the materials were worth, as an estimate that is not part of the sum.
- Settings: tidied up. A minimum profit stands only where its finds are (Snipe, Groups, Crafting), Market Flips with its own minimums is a page of Buying, and watchlist, statistics and your auctions are no longer listed a second time under "Lists and tools".
- Groups: a find is valued with the identical ones left after you bought one. A buyer takes the cheapest of them, so yours counts with no more than the next one's price: with three of a kind far below their value none is a find any more, unless the next one is dear enough. The tooltip shows how many there are and from which price.
- Groups: a full scan fills them completely again. The game forgets the data of many items seconds after a scan, and those were left out; VendorFloor now keeps what it read.
- Sell: of a piece of gear one goes up at a time (Settings > Sell). The others wait until it sold or ran out: more at once do not sell faster and only cost their deposits. A price of your own still posts them all.
- Sell: an auction cancelled near its end counts as one that did not sell, and whether giving up pays is checked from the second one on.
- Groups: a find you already have one of goes into "Held back" (before: two). Where your gear of a slot takes much longer to sell than the rest, a find has to earn up to three times the minimum profit; the tooltip says so.
- Groups: evaluating a full scan no longer slows the game down. Missing item data is asked for in small portions, the window is not redrawn for every step, and the list of finds is drawn about four times as fast.
- Sell: "vendor it" and "disenchant it" now also come when posting again no longer pays: yours ran out at least 3 times, and the deposits until a sale would cost more than a sale brings on top. That includes items held back because you paid more for them.
- Sell: every "vendor it" is checked against disenchanting, and an item is never posted when disenchanting brings more than a sale. For characters with Enchanting; this check did not work before.
- Sell: an item is no longer held for being below 80 % of its market value when yours sold lately at about that price.
- Groups: the list of a live search follows the ticks. Untick a category and its finds leave the list, tick it again and they are back, without a new search.
- Groups: weapons are found again. A live search asks for weapons and armor separately (asked together, the auction house left the weapons out), and the evaluation of a full scan waits for items the game has to load first instead of leaving them out. Suffixes missing from an item's name are told by its link.
- Groups: a group with many suffixes or items shows finds again. Every suffix with at least 5 known prices has a value of its own, and only auctions a buyer would take instead (the same suffix, the same kind of item, at most 5 item levels apart) lower a find's price. Before, all auctions of the group counted, and in a large group there were always dozens of cheaper ones.
- At a merchant: the steps of the day (Mail, Vendor, Post, Snipe) stand next to the window, with one button that sells what you bought and a line that says where to go next. It replaces "Sell purchases" and only shows while there is something to sell.
- Full scan: while the auction house takes its time, the list of an earlier scan is no longer read in place of the new one after 15 seconds.
- Groups: senseless combinations are left out even when the group names the suffix: leather "of the Knight", "of the Champion" or "of the Defender", "of the Channeler", "of the Hierophant", "of Defense" and "of Nature's Wrath" anywhere, "of the Elder" on leather, mail, plate and shields, strength on daggers and bows, tank and paladin stats on staves, and armour of a type the class no longer wears at that level. Two sales of your own bring a combination back.
- Sell: gear nobody else lists is no longer offered at the bare break-even. Its price lies between what similar items ask and what your gear of that kind really brought, and at least covers the deposits until it sells and your minimum profit.
- Full scan: a new list is read at once, even when the game does not report it, and the list of the last scan is never taken for a new one after a /reload.
- Sell: VendorFloor counts the deposits you lose on an item. Once they eat up what a sale would still earn, or leave less of it than the minimum profit you set in Buy > Groups, it tells you to disenchant the item or sell it to a merchant instead of posting it again. The tooltip shows the sum and the limit.
- Your auctions: the columns have more air between them, and headers stand exactly above their amounts.
- Small windows (Mailbox, lists, groups) show a simpler logo that stays readable at their size.
- Buy and Sell can be switched off (Settings > General > Features), for those who only want to snipe. Nothing saved is lost.
- Sell > Statistics: what the day brought, per Snipe, Groups and Crafting: spent, sold and profit, and what you earned in all, for today, the week, the month or all time. Profit counts what sold, against what those pieces cost; unsold stock is shown on hover. Groups and crafting count from this version on. The four tiles above the chart made way for it.
- Groups: categories on top. Weapons, Armor, Cloaks & jewelry, Materials, Consumables and Other, each with one tick for everything in it; VendorFloor sorts your groups into them. Open a category to see its groups and folders.
- Groups: a button next to "Select all" closes all categories and folders at once, and opens them again.
- Groups: filled by the full scan. Open Buy > Groups after a full scan and all your groups are evaluated from it, without a search. Ticks are optional: they limit the list to what you ticked, and a click on a group or folder shows only its finds (again: all). Nothing is worked out before you open the tab. The live price is still checked before every purchase, and "Search live" asks the auction house as before.
- Full scan: a click on it goes before everything else. Searches under way make room, and nothing else is sent until the auction house has answered. The request only goes out straight from a click, because the auction house ignores a later one; the mouse on the button already holds other searches back. Should the answer fail to come, the chat says so, and the button says "Click again" after 45 seconds. While it waits, it shows the seconds, on every page. The Sell scan, the check of your auctions and your own searches go on afterwards.
- Groups: the margins sit in one row under the buttons: the least profit in silver, and how far gear and materials have to be below their price in percent. They count for every group; a group's own value counts when it is higher.
- Groups learn what sells: they estimate the hours in the auction house until a sale, from your own auctions of the item, of its slot and of all your gear. The tooltip shows what the estimate rests on.
- Groups: "Cheaper" counts the other auctions below the group value, and each of them lowers it by 5 % (30 % at most, never under the cheapest of them). From the fourth on, the fourth cheapest is the start. The auction you buy does not count. The same price is used when you sell.
- Sell: an item that was in the auction house for 24 hours in all without a sale is offered 30 % below the lowest price you asked, and again after every further 24 hours, never below the break-even. The groups count with that lower price too.
- Cancelling works while the Profit scan runs in continuous mode: a cancel goes before every search, and the line stays free for the next click.
- Sell > Statistics: the new view "What sells" shows which slots, suffixes and goods of yours sell well or badly, as the share of auctions sold or the hours in the auction house a sale takes. Coloured only where the difference is clear.
- Sell: the summary line stays on one line and no longer runs into the list, and "Clear all" is exactly as wide as the two buttons under it.
- Prices learn from your sales: an item that takes you longer to sell than your average gets a lower group price (down to 20 % less), one that sold quickly at least twice a slightly higher one (up to 10 %). The Sell tab does the same where nobody else lists the item. The tooltip says so.
- The break-even on Sell knows what you paid on the Buy side too (Search, Groups and the offer to buy cheaper listings): buying more at a higher price raises it. Counted from this version on.
- Watchlist and Market Flips moved into Buy > Groups; their tabs under Profit are gone. The watchlist is the first category: each item keeps its own limit, add and remove items right in the list, your entries and the alert sound stay. Market Flips at the end takes what none of your groups covers (recipes, bags, pets) and lies far below its usual lowest price, to buy and post again: no grey items, gear only if you sold it before; filled by the full scan, the best 20 finds, one per item.
- Sell: a purchase nobody else lists is offered at your break-even instead of being held when similar items are worth less.
- Groups: a find's tooltip shows what decides: buy now, sell for, profit, what a vendor pays and how soon it sells. Hold Shift to see how the price comes about and what you sold.
- Fixed: "Buy anyway" for a price far over the usual was blocked by the game. The yes now allows that item, the next click on the button buys it.
- Buy: the auctions of an item no longer show its name in the colours of the list before.
- Sell: something you crafted follows a cheaper listing as long as that covers the materials, the deposit and the cut. It used to stay at the price counted with when you made it.
- Sell: what ran out unsold no longer goes far below the others. While somebody still lists the item, yours goes at most 5 % under that price, or as far as your own undercut setting says, so you do not pull the market price down. Without another listing it still comes down step by step.
- Groups hold back what does not sell: a find of which 3 of yours ran out unsold since the last sale, or of which you already have 2, goes into "Held back" below the list. It is never selected on its own and makes no sound; open the line to see and buy it anyway.
- Groups: symbols under the name of a find show what you have of it: in the bags, in the auction house, run out unsold.
- Groups: the column "Per hour" (the profit per hour in the auction house) sorts the finds: what brings the most gold per hour in the auction house comes first. The hours stand below it.
- Buy: opening an item no longer waits for the check of your auctions to end; the check steps back and goes on afterwards. An item without auctions is known after 4 to 8 seconds instead of up to half a minute, and the status line says what a search waits for.
- Continuous mode rests while Buy > Groups is on screen: no crafting price check or round gets in the way of a purchase. It goes on when you leave the page. A price check you started yourself lets every search of the Buy side go first.
- Crafting: the price check uses the full scan. It only looks up what no scan or search of the last 30 minutes priced; right after a full scan there is nothing left to do. A second click looks everything up anyway.
- Sell: gear and everything else have a duration of their own, 2 hours for both unless you change it. Two buttons above the list change them; the deposit in every price follows.
- Snipe: what VendorFloor is about has a page of its own now, the first one. The best find stands large on top with its buy button, one button starts and stops the search. Crafting is a tab of Buy.
- Sniping rests while you are on Buy > Groups or Buy > Crafting and goes on afterwards.
- Snipe has one minimum, the profit per unit. The minimums in percent, per find and per bag slot are gone, also where they were set before. Gear to disenchant always needs 10 % on top, as its value is an estimate.
- Snipe: the best find is larger, and the bar on top shows how long until the next round and what today brought. Without a find, the page lists what you bought today with its profit. The least profit sits at the bottom.
- Big finds moved to the Snipe page: a tick and the profit from which a find is shown at once, right where you snipe. Only that profit counts now; the second rule, "50 % below its value", is gone.
- While you have something to post, a bar at the bottom of the Snipe page shows the steps of your day, Mail, Vendor, Post and Snipe, with a button that takes you to Sell. Settings > General > Features switches it off.
- A mailbox of its own: sold, bought, expired and cancelled auctions at a glance, with the profit of every sale. One click collects all of it, or one kind, as fast as the server answers. Letters and C.O.D. are never touched, "Blizzard mail" shows the usual window. The settings switch it off.
- The switch on top shows how many finds are waiting on Snipe, also while you are on Buy or Sell. The mark is green while the search runs.
- Buy has four tabs instead of seven: Search, Groups, Crafting and Waylaid. Your recent searches, favourites and shopping lists stand under the search box until you search; the x in the box brings them back. Right-click a list to edit it.
- Sell: identical items get one price. The break-even is the average of all you hold of an item, in your bags and in the auction house, and the next one goes up at the price of the one already up.
- Sell: when the only listing of an item asks an unrealistic price, it shows in grey brackets as the current low, and your item gets a price it is worth, at least the break-even, instead of "hold".
- Sell: "Scan all" selects an item again after you went through the whole list. Everything skipped or held counted as done for the session, so nothing was selected.
- Buy: an item opened from Sell, Snipe, Groups or Crafting (Shift-click) shows a Back button that takes you there again.
- Buy: above an item's auctions you see its price of the last days; a click opens the price history.
- Unrealistic prices: when the only auction of an item asks far more than it is worth, the Sell side no longer matches it ("Rageclaw Cloak of the Beast": 25g for a cloak worth under 1g). Similar items, your group or the market value price it instead; the tooltip shows the price that was ignored. The same goes for crafting profits.
- Sell: armour and weapons without a current low no longer say "vendor" when the only listing was ignored as far too cheap. Similar items price them, else the "no offers" price.
- Groups: weapons with random suffixes are found now. The auction house names the suffix of armour in its list, but not that of weapons; those are opened one by one, up to 30 per search, the likely ones first.
- Groups: after every search, and in continuous mode after every round, the first find is selected and the buy button is ready for it; also when you click another group or folder. A find you click during a search stays selected.
- Sales were counted twice (once more after the gold was taken from the mail), and the second count marked another auction of the same item as sold. Sell rates, units sold per day, price steps after unsold auctions and the demand shown for groups are right now, and older data is corrected once at login.
- Settings in six tabs: Scanning, Flips and Limits are pages of Profit, Look and Alerts are pages of General, and the new tab Hidden leads to everything you ignored or hid.
- The look "Auction house (Blizzard)" is gone; players who used it get the default look.
- One key for everything: the key binding and the macro click the main button on screen, on every page: buy, search, post, skip, cancel an auction, and also collect at the mailbox and sell at a merchant. A greyed button does nothing. The macro is called "VF Main Button" now (/vf click); a "VF Buy" macro is renamed and stays on your action bar, /vf buy still works.
- Lists on the Buy side (groups, finds, shopping lists, Waylaid and so on) have a scroll bar when they are longer than the window.
- Groups: many groups at once are priced faster.
- Buy: with continuous mode running on the Profit side, items can be opened and bought at once. Its checks and rounds wait while you have an item open and go on 15 seconds after your last click.
- Profit: the minimum profit is set for each kind on its own (Vendor, Disenchant, Market Flips, Crafting): per unit, in percent and net per find. The fields in the window belong to the open tab, a right-click on one opens all of them under Settings > Profit. Your values so far are kept.
- Groups: a blue or epic item is worth no more than its own usual price (daily lows of at least 2 days), so items that always sit cheap in the auction house are no longer shown as finds. New item type for rings, necklaces, trinkets and off-hand items.
- Performance: opening the auction house on the Sell tab and searching there stalls the game much less (similar items are looked up faster, and old values are computed anew over several frames).
- Buy: "Available" is no longer cut, recent chips are as wide as their text and no longer overlap, the price history shows item names instead of numbers, and Shopping lists, Price history and Waylaid keep the same side margin as the other tabs.
- Tooltips no longer stay on screen after their row is gone (another page, the window or the auction house closed).
- Shopping lists: Delete removes the list the question names, also when another list was clicked meanwhile.
- Buy: an amount changed while the price is still being asked drops that price, and a purchase you confirmed before picking something else is counted for the right item and amount.
- Sell: a price warning from the auction house that you cancel no longer counts the auction as posted, and the button stays waiting while the question is open.
- Sell: a sale mail that stays in the inbox no longer marks a second, not yet paid auction of the same item as sold.
- Your auctions: an item with a random suffix is compared only with auctions of the same suffix.
- Sell: the summary line above the buttons is readable in full ("Clear all" moved above "Scan all"), and the offer to buy cheaper listings follows the selected item.
- Sell > Statistics: the list, buttons and texts behind it no longer shine through.
- The auction house's own money display no longer shines through at the bottom left.
- Watchlist, ignore list and hidden items: items the game has not loaded yet get their name and icon once they arrive, instead of "item:12363" and a question mark.
- "How it works" switches to the Profit side first; the tour no longer lies over the Buy and Sell pages.
- Sell: selling times in the tooltip are translated.
- Settings export: "Start on", "Open VendorFloor with the auction house" and the settings for big purchases are included.
- Groups: what a group search sees on sale is kept (lowest price per item, level and suffix, also per day), so the Sell side prices the same and similar items from it later, after a reload too. A listing a later search no longer finds stops counting as on offer.
- Sell: the tooltip shows how long an item took to sell on average, for each random suffix on its own; the history of an item is kept for 180 days.
- Sell: the scan on opening the tab (and "Scan all") asks for the prices of all items in one query instead of one by one. Searched one by one are only items where that is not enough, and always the one you are about to post.
- Groups: item names in the finds list are shown in full, with the suffix on a line of its own.
- Groups: a search no longer leaves out most of what is on sale. The game loads the names of thousands of listings too slowly, and those without one in time were dropped (9 of 10 in a large search); names are now put together from the item and its suffix. The search is also much faster at its end.
- Groups: an auction of yours that sells or runs out no longer stops a running search ("Search stopped by another search").
- Buttons: the text stays centred after a click.
- Sell: how often an item was posted without selling now counts. When two of your auctions of it ran out unsold (random suffixes each on their own, copies posted together count once), the next proposal is 5 % below that price, and again after two more, never below the break-even or the vendor level. A sale clears it, a cancel does not count, and your own price is left alone. The tooltip shows how often it was posted, sold, ran out and was cancelled.
- The same history counts everywhere a resale price is used: Your auctions (an undercut is cancelled sooner where yours ran out before), group and material prices, Market Flips, the "Buy below" offer, crafting profits and disenchant materials.
- Your own auctions, also those of your other characters, no longer count as the current low: the Sell tab reads your auctions before its first scan.
- Sell: copies of one item are one row, also when their links differ ("Gleaming Claymore of the Monkey" came as two rows of two).
- Groups: the time left grows while the auction house does not answer, the line says when results are being evaluated, and items nobody offers any more no longer hold up the search. Menu > Purchase log shows where a run's time went.
- Your auctions: items with a random suffix show their full name ("... of the Owl") in their own quality's colour.
- Your auctions: the button is greyed for every selected auction that is not worth cancelling (kept, matched, the lowest, none other, not checked); Shift-click cancels it all the same.
- Your auctions: an auction that sold or ran out is no longer reported as "Cancelled"; it says "Sold" or "Expired". "Cancel next" scrolls to the auction it takes.
- Groups: material searches run up to three at once, an empty answer is taken at once and a missing one after 3 s, so a few items no longer take a minute or more. The progress line counts materials as well, and its time left follows the real speed.
- Sell: the market value only holds an item back ("hold") when it rests on daily lows of at least 3 days; with fewer, the current low is taken. The tooltip says when it is not used yet.
- Sell: the row selected after "Scan all" stays the first of the whole list when new prices sort it, with the list scrolled to the top.
- Groups: a material search no longer hangs on the first item and gives up. A query the auction house drops is sent again, item data is loaded before the search, and an item that stays unanswered is asked once more, then skipped (the status says how many).
- Groups: the status line shows the progress of a search, "Groups 42 % · 3/14 · about 20 s left", for gear and material groups.
- Groups: when a search has finished, the first find of the list is selected and the buy button is ready; each purchase moves on to the next one (one click each). A find you click while the search runs stays selected; continuous mode only selects when nothing is.
- Groups: blue and epic gear. A group can name the qualities it takes (new "Quality" button in the editor, `q=3` or `q=2-4` in the group text; without it any quality, as before; older versions do not read a text with `q=`). "Only useful combinations" judges blue and epic items by their own stats. Prices are compared within one quality only, on both sides: a blue is never priced from greens or the other way round, and similar items are of the same quality. Gear nobody offers and nothing compares with is proposed at 5 × (blue) or 10 × (epic) the vendor price at least, green 3 × as before.
- Sell: when "Scan all" (also the scan on opening the tab) is done, the top item of the list is selected and scrolled into view, so the button goes through all of them, one click each. A row you click during the scan stays selected. After a post or a skip the next row is taken, a held one too (its button skips it), from the top again behind the last one; then "All items done".
- Groups: material groups. A list of items and/or a trade category, bought by the unit: a find is what others list at or below the value (median of the daily lows) less a percentage, or at most a fixed price, up to a number of units per item, optionally only in markets with enough on offer. Profit is counted after the 5 % cut. One click buys the cheapest units up to the limit (with the game's usual confirmation); a quote above the limit is refused. New editor (New group > Materials), own columns, texts to share as VFG2: / VFGS2: (older versions ask for an update).
- Sell: no offers never means "vendor it". Gear nobody else lists is no longer sent to the vendor because of a cheaper similar item or similar items' prices ("Sage's Robe of the Eagle"): a similar item lowers a price at most to the vendor level, one that itself sits under its own break-even does not count, and without a listing of your own item the price is the similar items' middle one or the "no offers" price. A current low that pays less than the vendor still says vendor.
- Sell: the "Skip · vendor it" button's tooltip says why no purchase of cheaper listings is offered.
- Sell: the text of the big button and of the one above it is centred, a long one gets a smaller font.
- Your auctions: item names are in their quality's colour.
- Groups: "Select all" ticks every group of the list (of the class filter, when one is on), a second click unticks them.
- Groups: the class filter chips are optional now and off by default (Settings > Buying > Show class filter).
- Sell: where a row says "vendor it", a button above can offer to buy the cheaper listings of exactly this item first, when that pays clearly more than the vendor (at least 1g and a quarter of the cost, little to buy, and something says it sells at that price). It opens Buy > Search with those listings marked; every purchase is your click.
- Your auctions: an item listed several times is offered for cancelling again. The game shows equal auctions as one row, and the deposits of all of them were held against the cancel of one, so it said "keep". Each auction is now judged on its own.
- Sell: "Scan all" (also when the tab opens) goes through the items in the order of the list as it is sorted, and follows a change of the sort from the next item on.
- Sell: an item's own current low that pays is matched: no more "Vendor it", cheaper similar item or market value against it (a random suffix staff listed at 1g 50s was sent to the vendor). A flip purchase is posted at it from its break-even on, anything else above the vendor level. Only your own price wins over it.
- Groups: "of the Tiger" counts for hunters too (melee weapons).
- The resize grip at the bottom right shows and works on every tab (it lay under the Buy side and the statistics page).
- Groups: finds show as they arrive, without clicking the group or folder again. A search started on groups that are not on screen switches to them.
- Your auctions: after a cancel the next auction of the list is selected, one worth cancelling first (behind the last one, the one before it), and scrolled into view. The selection stays through refreshes and re-sorting.
- Groups: a new list. Compact (the default): one line per group with tick box, class icon, suffix chip, levels and finds. Classic: folder bands and class colours. Choose under Settings > Buying > Groups list look. New continuous finds glow and are marked "NEW".
- Groups: delete quickly. An x appears on the row under the mouse (a folder asks "Keep groups" or "Delete all"; Shift-click skips the question). "Delete (n)" removes the ticked groups, "Delete all (n)" removes everything after a question and offers the export first.
- Your auctions: an undercut is only worth cancelling when staying is expected to lose clearly more than the deposits of cancelling and posting again (and with little time left only when much is listed below yours). Others show "keep": a copper no longer counts. "Cancel next undercut", the red row and the summary follow this; the tooltip shows gap, cheaper units, deposits and time left. On a kept auction the cancel button is greyed: a click does nothing, Shift-click cancels it anyway. After the last cancel worth doing the selection moves to the next auction, greyed too.
- Groups: held-in-off-hand items with strength, agility or attack power ("Orb of the Bear") and off-hand weapons of pure strength are never a find, and druid groups take no physical suffix on one-handed or off-hand weapons, only on two-handed ones.
- Sell: the list no longer collapses to a single nameless row while bags change or an item is posted.
- Sell: item names appear at once again; loading similar items no longer crowds out your own.
- Sell: a row that was searched and can be posted at an auction house price has a thin gold edge on its left.
- Groups: the "Min. below group price" field shows its number in full (0 to 90, the % beside it).
- Groups: "Continuous" searches the ticked groups again and again, with a pause between the rounds (Settings, 30 s by default). New finds play the find sound and stay on top until clicked. It waits while you buy, the Profit side scans or "Scan all" runs, and stops with the auction house. Nothing is bought without your click.
- The window can be resized: drag the grip at its bottom right (70 % to 160 %); everything keeps its proportions, double-click resets. In the auction house the whole auction house window grows with it while VendorFloor's tab is open. With TransmogSweep installed both share one size.
- For other addons: `VendorFloorAPI.GetDisenchantValue(item)` gives the expected disenchant value of an item.
- Shift + left-click on an item (chat links, bags, VendorFloor's lists) searches it on the Buy side while VendorFloor is open at the auction house: its name goes into the search box, and the search runs from there. With the chat box or another input focused, shift-click works as before.
- Random-suffix items ("… of the Knight") are searched and priced as exactly that item: shift-click finds them, and the Sell side no longer compares them with other suffixes or the plain item. "None on sale" when there is none.
- Your own price on the Sell tab is a gold pill: click to change it, x to clear it. "Clear all" in the footer (asks first).
- Your auctions: a search box. The list stays whole, matches are highlighted and the arrows jump between them.
- Groups (Buy > Groups): name filter, item type, level range and an optional minimum profit, e.g. one-hand weapons "of the Monkey", level 1–10. "Search group" lists what is on sale below the group price (vendor price × the group's ratio) with price, group price and profit; one click per purchase. On the Sell side your items of a group are posted at the group price.
- Groups can be exported and imported as text (VFG1:). There are no built-in groups.
- Groups: share many at once. "Export set" puts the ticked groups (or all) into one line (VFGS1:); "Import" lists them, adds the new ones and asks before replacing yours of the same name.
- Groups: "Only useful combinations" follows Forever's suffixes and what sells. A suffix passes when a class that can use the item wants it, when you sold that suffix on that kind of item in the last 14 days, or when the group's filter names it. The classic two-stat suffixes (of the Eagle, Owl, Whale, Wolf, Falcon, Boar, Gorilla) need your own sales or their name in the filter. The find's tooltip says why it passed. Spirit no longer passes on plate.
- Groups: folders. Collapsible rows with a tick box for all groups inside; move a group with a right-click or the Folder field; rename, export or delete a folder. An imported set (VFGS1:) lands in a folder with the set's name.
- Sell: "Scan all" next to the big button searches every item of the list, one after the other, and can be stopped. The Sell tab also does this when it opens (Settings > Selling, on by default).
- Sell: the list no longer comes up empty when the game refuses every item (e.g. with the auction house closed).
- Sell: the selection stays when the list reloads; when the selected item is gone, the next one is selected.
- Sell: gear no longer goes to the vendor just because the cheapest of loosely similar items sits at the vendor price.
- Your auctions: click a column header to sort (name, your price, lowest other, undercut by, time left, quantity); the sort is remembered and works with the search.
- Sell: click a column header to sort your bags (name, price, current low, break-even, after cut, quantity); the sort is remembered, and "Post next" follows it.
- Groups: click a column to sort the finds (item, level, price, group price, below, profit; profit by default, remembered).
- Groups: the selected find is highlighted like on the Sell and Profit tabs; after a purchase the find below it in your sorting is selected and checked, ready for the next click. A new search keeps your selection while that find is still offered at the same price.
- Groups: overlapping searches share their results: overlapping level ranges are asked once, and what was read in the last 5 minutes is reused. The status line says how many queries were reused.
- Groups: at most 3 listings below a group price; with more, the price goes down to the 4th cheapest of them (never below the floor). A new "Below" column counts them.
- Groups: the tooltip of a find shows price, group price and how it is formed, the similar-item cap, floor, deposit and profit after the 5 % cut and deposit.
- Groups: searching many groups no longer freezes the game: the results are priced a little each frame.
- Groups: "Min. below group price" (%, 20 by default) hides small margins; a group can have its own value (pct= in its text). The status line says how many are shown and how many are below the margin.
- Sell: a price that is not the current low of exactly this item or your own carries a tag (sim, grp, mkt, cap, tgt, sold, ~ for an older low); the tooltip names the rule and the reference item.
- Sell and Groups: a similar item only counts when everyone who would wear yours can use it (no axe prices for a staff).
- Sell: no offers no longer means "vendor" for gear. The search for similar items widens in steps (level ±3, ±5, same stats, any suffix of the same kind); with nothing to compare, a "new" price of at least 3 × the vendor price is proposed. The vendor only when similar items are about at the vendor price, or yours rarely sell.
- Your own price now belongs to the exact item: a random-suffix variant has its own. Prices set before stay with the plain item.
- Your auctions: with identical items posted, your own are recognised, not shown as other sellers' or as undercuts.
- Your auctions: a stack is counted once, no longer each unit at the price of the whole auction.
- Checking your auctions for undercuts stops a running Profit scan; continuous mode goes on afterwards.
- Groups: tick several and search them in one run; an item that fits two of them is listed once. Names have their quality colour, and the search asks once per level range, with its progress shown.
- Groups: a bought or sold-out row leaves the list once the auction house confirms it, and the next one is selected (never bought).
- Groups: "Only useful combinations" (on by default) leaves out suffixes no wearer wants, e.g. strength on cloth. A group can be set to a class and then only takes what it can equip; "of the Bear|of the Beast" matches either.
- Sell: your own price comes first, then the current low of exactly this item; a group price no longer replaces it. An item that is not on offer is priced from similar ones (same suffix and kind, 3 levels around, at least 3), and a cheaper similar item caps the price. The tooltip names them.
- Sell: fixed prices of other suffixes of an item leaking into its own. "After cut" is now price less the 5 % cut; the deposit is named in the tooltip.
- Profit > Crafting: recipes whose product the game had not loaded yet now get their icon and quality colour (and their merchant price) as soon as it arrives.
- Profit > Crafting: the summary line is no longer cut off next to "Ignored recipes".
- The status line about recipes without prices no longer stays on the Watchlist and other tabs.
- Neutral auction house: the daily lows are kept apart from your faction's, and a full scan of one house no longer shows as the other's auction price in tooltips.
- Crafting plan: two quick purchases of one reagent no longer skip the next reagent.
- Status line: a long message ends with a whole sentence, the full text is in its tooltip; a message about an item in your bags no longer stays under Your auctions.
- Groups: the number of items of a material group is no longer cut.
- Less stutter on the Sell side: prices of similar items are kept and worked out over several frames.
- Settings window: Cancel in the colour picker no longer saves a colour, and imported looks keep working without a reload; the version shows only once.

## 2.0.1

- Statistics, Best items: names instead of "item:12345" while the game is still loading an item.
- Waylaid: the Merchant's Favor progress has its own line and is no longer cut off; other one-line texts shrink reliably.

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
