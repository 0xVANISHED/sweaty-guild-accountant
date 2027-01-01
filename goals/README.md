# Sweaty Guild Goals

Keeps track of what your guild is saving up for and who gave what. Everybody can read the goals in the guild info without the addon.

### [Install it from CurseForge](https://www.curseforge.com/wow/addons/sweaty-guild-goals)

![the goals page](media/goals.png)

What it does:

- set a goal for gold, items or both

- shows how far along each goal is

- makes the text for the guild info

- counts `!donate 5g` and `!donate 20x[item]` in guild chat

- counts what people put in the guild bank

- tooltips say if a goal still needs an item

- keeps track of who has what if there's no guild bank yet

- makes a leaderboard for Discord, Google Sheets or CSV

- syncs donations between everybody with the addon

How you use it:

1. Type `/goals` and click **New goal**. Give it a title and add gold or items.
2. Open **Guild info**. Copy the text and paste it in your guild's info. You need a rank that can edit it.
3. Guildies type `!donate` or put it in the guild bank. Use `!donated Name 5g` for somebody else.
4. Open **Report**. Paste the leaderboard in Discord.

Somebody with the addon has to be online when you type `!donate`. If one got missed, turn on **Debug** in the settings and add it from the old guild chat.

## Install

1. Get it from [CurseForge](https://www.curseforge.com/wow/addons/sweaty-guild-goals) or download the zip from [releases](https://github.com/0xVANISHED/sweaty-guild-accountant/releases).
2. Extract the zip into `World of Warcraft\_forever_\Interface\AddOns`. CurseForge does this for you.
3. Restart the game.

From source: copy `SweatyGuildGoals` from this folder into `AddOns`.

## How it works

A WoW addon can't have its own server. This one stores what it needs to remember in your guild info ([state](https://en.wikipedia.org/wiki/State_(computer_science))). The whole guild can read that.

- there's a line of text for each goal. anybody can read those without the addon
- below that is a short code with the goals and how much was given so far
- the addon reads the code when you log in and when somebody changes it
- addons aren't allowed to write in the guild info. that's why you paste it yourself
- donations are saved on your own PC and synced between addons

### Text compression

The guild info only fits 499 characters. So the code has to be short.

#### Example

Your guild wants 200 Runecloth for raid night and has 120 so far. The guild info says:

```
=== GUILD GOALS ===
Raid night - [Runecloth]

(save this line for Sweaty Guild Goals addon)
SGG1BPhIrL-tbj.Tgv+P4D
```

The last line is the code. Here it is in pieces:

```
SGG1   this is a Sweaty Guild Goals code, version 1
B      first save. the next one is C
Ph     checksum of everything after it
I      a goal with only items. G is one with gold
rL     made on day 363 since 2026-01-01
-tb    item 14047. that's Runecloth
j      200 needed
.      no more items in this goal
T      the rest is what was given so far
gv+P   counted at minute 522720 since 2026-01-01
4D     120 given
```

#### How each part is stored

- the checksum is made from everything after it to catch a bad paste ([CRC-32](https://en.wikipedia.org/wiki/Cyclic_redundancy_check)). it's cut to 12 bits to fit in 2 characters
- each goal: how much gold and the day it was made. that's stored as days since 2026-01-01 ([epoch](https://en.wikipedia.org/wiki/Epoch_(computing)))
- its items as sorted IDs. each one is saved as the difference to the one before ([delta encoding](https://en.wikipedia.org/wiki/Delta_encoding))
- the amount right after each item. common ones like 20 or 200 are a single character from a list ([lookup table](https://en.wikipedia.org/wiki/Lookup_table))
- the totals so far: how much of each and when they were counted. that's stored as minutes since 2026-01-01
- numbers only use letters, digits, + and - ([base64](https://en.wikipedia.org/wiki/Base64)). small ones take less space ([variable-length quantity](https://en.wikipedia.org/wiki/Variable-length_quantity))
- titles aren't in the code. the addon reads them from the text above it

### Eventual consistency (syncing)

Everybody's addon keeps its own list of donations. They all end up with the same list after a while ([eventual consistency](https://en.wikipedia.org/wiki/Eventual_consistency)).

- donations come from guild chat and the guild bank log
- after login your addon turns each day's donations into a short number ([hash function](https://en.wikipedia.org/wiki/Hash_function)). it sends those in a hidden message
- the same donations always give the same number ([fingerprint](https://en.wikipedia.org/wiki/Fingerprint_(computing))). addons with a different one send that day back
- the same donation seen by two people counts once ([record linkage](https://en.wikipedia.org/wiki/Record_linkage))
- only people who can edit the guild info can cancel or move a donation for everybody
- if nobody else is online you still have the totals from the guild info

## License

[MIT](../LICENSE). The font of the report is [Source Code Pro](https://github.com/adobe-fonts/source-code-pro) by Adobe under its [own license](SweatyGuildGoals/Font/LICENSE.txt).
