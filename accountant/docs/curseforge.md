## _"Do your guild members often dump all kinds of shit in your bank? one raptor meat… one silver bar… well now your specific autism you didn't know existed can KICK IN and GET TO WORK!"_

# **Sells guild bank items on the auction house, keeps the books, pays the guild back. (designed specifically for Forever)**

**What it does:**

*   tracks everything you take out of the guild bank to sell
*   ranks what's best to sell, by good money or little use to the guild (not quest mats or raid items)
*   uses the price addons you already have: Auctionator, TSM, a Blizzard API key, or any mix. it picks the most relevant price out of all of them
*   list on AH or sell to a vendor, whichever pays more. if something you listed is better off at a vendor, it tells you to cancel and vendor it
*   says what's worth more disenchanted, and if the guild should keep the materials or sell them
*   matches the lowest price, and skips bait prices!
*   highlights undercut auctions, with a button to cancel and relist
*   books sales, cuts, deposits and lost deposits from your mail. so when you sell something from the guild, the fees are taken out of the profit price for you
*   shows what you owe the guild, and pays it in a ledger so nothing gets mixed up
*   sells your own stuff too, and keeps it out of the guild's books. or donate it to the guild with one button
*   does the same for your own bank, on a page of its own
*   keeps a separate ledger for every guild, with backup and restore. also a backup of everything, just for you
*   writes a receipt for Discord: what sold, what's listed, what's in the bank, who donated it
*   has a leaderboard for Discord: who gave the most, and in what way: gold, stuff that sold, stuff the guild keeps (just for guildies)
*   makes both for today, the last few days or all time. also for Google Sheets, or as CSV
*   sorts the bank, one tab at a time. paint squares to say what goes where
*   shows what each bank tab is worth, also the ones you can't take from
*   shows how long everything has been sitting in the bank
*   shows the last known bank inventory when you're somewhere else

**How you use it:**

1.  Open the guild bank. Click Grab 'n sell next to an item. Putting it back undoes it.
2.  Open the auction house. Click Auction it next to an item, or Sell all queued and then Post for each one.
3.  Open your mail. Sales are booked by themselves in the ledger.
4.  Open the guild bank. Ledger &gt; Pay the homies. If the guild owes you, it's Gimmie ma money.

What we keep, vendor or call bait, all of it: [https://github.com/0xVANISHED/sweaty-guild-accountant/blob/main/accountant/docs/rules.md](https://github.com/0xVANISHED/sweaty-guild-accountant/blob/main/accountant/docs/rules.md)

Protected bank tabs are never touched. Pick them in the settings. A tab named "reserve" is protected from the start.

**_Prerequisites_**

*   a guild with a bank, and permission to withdraw
*   optional: Auctionator or TSM, for prices
*   optional: a Blizzard API key, for prices too. how to set it up is on GitHub
*   optional: DaylightUI, for its look
*   optional: WaylaidCost, to rank waylaid crates and writs by what they cost to fill

**_Commands_**

*   /sweaty: open the window
*   /sweaty report today, 24h, 48h, 72h, week or all: Discord report, all time if you don't say
*   /sweaty report leaderboard week: the leaderboard, same ranges
*   /sweaty debug: found a bug? copies everything it knows, so you can send it to me

Source and issues: [https://github.com/0xVANISHED/sweaty-guild-accountant](https://github.com/0xVANISHED/sweaty-guild-accountant)
