Sells guild bank items on the auction house, keeps the books, pays the guild back. For World of Warcraft Forever.

**What it does**

- tracks everything you take out of the guild bank to sell
- ranks what's best to sell: good money, little use to the guild
- knows what raiders need, and never offers to sell it
- lists it, or sells it to a vendor, whichever pays more. junk and what vendors sell anyway goes straight to a vendor
- says when gear is worth more disenchanted, and if the guild should keep the materials or sell them
- says how much less a vendor pays than the auction house, for everything in the bank
- matches the lowest price, because at the same price the newest auction sells first. undercutting is a setting
- highlights undercut auctions, with a button to cancel and relist
- skips bait prices
- uses the price addons you already have, and picks the most relevant price
- books sales, cuts, deposits and lost deposits from your mail
- sells your own items too, and keeps them out of the guild's numbers
- shows what you owe the guild, and pays it
- writes a receipt for Discord: what sold, what's listed, what's in the bank, who donated it
- has a leaderboard for Discord: whose items made the most, who gave the most
- sorts the bank, one tab at a time. paint squares to say what goes where
- keeps reserved squares out of selling and sorting
- shows what each bank tab is worth, also the ones you can't take from
- shows the last known bank inventory when you're somewhere else

**How**

1. Open the guild bank. Click Grab 'n sell next to an item. Putting it back undoes it.
2. Open the auction house. Click Sell all queued, then Post for each item.
3. Open your mail. Sales are booked by themselves.
4. Open the guild bank. Ledger > Pay the homies. If the guild owes you, it's Gimmie ma money.

What we keep, vendor or call bait, all of it: https://github.com/0xVANISHED/sweaty-guild-accountant#general-opinions-and-rules

Protected bank tabs are never touched. Pick them in the settings, under Data. A tab named "reserve" is protected from the start.

**Prerequisites**

- a guild with a bank, and permission to withdraw
- optional: DaylightUI, for its look
- optional: WaylaidCost, to rank waylaid crates and writs by what they cost to fill

**Where prices come from**

Have one of these? It uses it. Have more? It picks the most relevant price out of all of them, for every item.

- Auctionator: prices from your own scans. Scan once so there are some
- TSM (TradeSkillMaster) with its desktop app: prices without scanning
- a Blizzard API key: prices from Blizzard, every hour. Needs Windows and the version from GitHub

**Commands**

- /sweaty: open the window
- /sweaty report today, 24h, 48h, 72h, week, all or leaderboard: Discord report

Source and issues: https://github.com/0xVANISHED/sweaty-guild-accountant
