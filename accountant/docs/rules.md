# General opinions and rules

Things we just decided. Levels are for a max level of 60. (s) = you can change it in the settings.

What the guild should keep. It says **Reserve it** and is never in **Best to sell**:

- what raiders use: flasks, free action potions, mongoose, wizard oil, raid food and so on. the list is in `Prices.lua`
- hard to get materials for those: black lotus, blackmouth oil, arcanite
- the recipes that make them
- mithril spurs
- blue or better recipes and materials of item level 50 and up
- enchanting formulas of item level 50 and up in any color
- blue or better gear for level 50 and up
- other consumables from level 50
- gear upgrades from level 50 or blue
- quest items, raid drops and keys. right-click one on **Sort bank** to change that
- not cloth, leather, common bars or stone

What goes to a vendor. It says **Vendor it!** whatever the auction house price is:

- anything gray
- white or green stuff the game itself calls junk
- junk that stacks stays. it's probably for a quest or a reputation
- lockboxes stay
- anything a vendor sells for gold: food, drinks, dye, thread, recipes
- Auctionator has to know it from a vendor you visited
- limited stock and blue or better don't count
- scrolls of agility, intellect, protection, spirit, stamina and strength
- raid and quest stuff stays, even if a vendor sells it

What vendors won't take, like craftsman's writs, never says **Vendor it!** and has an empty vendor column. We go by the game's own tooltip.

Everything else goes where it makes more:

- an auction counts after the cut and the deposits it will likely lose
- **Vendor...?** is when a vendor pays up to 20% (s) less. one lost deposit can eat that

What to disenchant:

- green, blue and purple gear if the materials bring more than a vendor or an auction
- with none at the auction house it only has to beat the vendor
- with the price low right now it has to beat the usual price too
- **DE** is when you get something the guild keeps at least half of the time
- those are dream dust, illusion dust, greater eternal essence, brilliant shards and nexus crystals
- **DE + Sell** is for the rest
- your own stuff is always **DE + Sell**
- the chances are from the original game and go by item level
- green weapons of 21 to 30 give greater magic essence in Forever
- there's no advice for blues up to 20 because Forever changed them
- gear for raiders still says **Reserve it**
- crafted wands can't be disenchanted
- you can turn it off (s)

What's best to sell:

- vendor stuff goes first because that's sure money
- after that it's little use to the guild and good money
- use is 1 to 5. each point counts as much as four times the money
- good money is what a sale brings or what a vendor pays, weighed by the chance that it sells ([expected value](https://en.wikipedia.org/wiki/Expected_value))
- three full stacks in the bank make it one point less useful
- gear is more useful when more members near its level can wear it
- the usual price is the middle one of the last 14 days ([median](https://en.wikipedia.org/wiki/Median)). it needs 3 of them
- until then it's the lower one of TSM's market value and historical price
- 30% below the usual price means wait
- crates and writs that are cheap to fill go up
- **DE + Sell** counts for what the materials bring
- **DE** isn't in there
- on **My bank** only the money counts

Which price it uses:

- the same realistic price everywhere
- that's the cheapest one at the auction house
- it's the usual price if the cheapest one is above that
- it's TSM's average of real sales if that's higher than the usual price
- it's the usual price if nobody has one up
- **Auction it** fills in that price per item before the cut
- it checks the live price first and goes down if somebody is cheaper
- the neutral auction house only goes by its own lowest price

The cheapest one comes from the first of these that you have:

1. your own search from the last hour
2. today's Auctionator scan
3. Blizzard's hourly data
4. TSM. it only gets new prices when you log in or `/reload`
5. an older scan or search

You can put Auctionator or TSM first (s).

Sales per day come from Blizzard's data for your auction house. Without that it's TSM's average for your region.

Undercutting:

- it matches the lowest price (s). the newest auction sells first at the same price
- set a percentage to go below it. it takes off at most 1g (s) an item
- it never undercuts yourself
- more than 3 times (s) the normal price gets a warning
- it lists for the time that likely loses the least in deposits
- it lists longer if that costs under 1% of the sale
- the neutral auction house has to pay 10% and 1g more
- it also has to sell at least one a day there

What counts as bait:

- a few units at least 20% (s) below both the next price and the normal one
- a few is 5% (s) of what others have up. at least 1
- up to 5 (s) units at 30% (s) below the normal price. at most a third of what's up
- anything below half the normal price when there's nothing to compare it with
- more than 3 times (s) what a vendor asks for something vendors always have. needs Auctionator
- things no vendor buys back say **No price** then. arrows for example
- you get a warning if there's a big gap, fewer than 10 up and no history

When somebody undercuts you:

- up to 5% (s) is fine if yours still sells 7 times out of 10 (s)
- more than 25% (s) is a lot
- wait if it still sells 3 times out of 10 (s)
- wait if it has under 2 hours left
- relist if not
- cancel and vendor it if relisting likely won't bring more than a vendor
- disenchant it if that's more

When somebody matches you, relist only if yours likely won't sell and going first again is worth more than the deposit. The game doesn't say who listed first. What's at your price when you list counts as older.

When nobody is cheaper, cancel and vendor it if:

- a vendor pays more than the sale and the deposit you'd get back
- it likely won't sell and a vendor pays the same or more

Whose money, whose credit:

- whatever you take out of the bank is for sale until you untrack it (s)
- the guild pays the cut and the lost deposits
- you can pay lost deposits yourself (s). it's per guild and only for new ones
- the guild gets the cheaper auction when you both sell the same item
- whoever put it in the bank first gets the credit
- something crafted by a guild member is always theirs
- `/sweaty donor` beats all of that

What counts on the leaderboard:

- what sold counts for what it made
- the rest counts for today's price
- gold counts minus what they took out
- repairs don't count. a withdrawal with copper in it is a repair
- the same amount out and back in within the hour doesn't count
- taking your own stuff back doesn't count

The bank is worth today's auction house price before the cut. It's the vendor price if that's higher.
