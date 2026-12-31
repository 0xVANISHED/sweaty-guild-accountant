-- the actual accounting. no game windows in here
--
-- a "lot" is one batch of an item you took out of the guild bank to sell.
--   hand   = in your bags (or your mail), still has to be listed
--   listed = on the auction house right now
-- everything that happens also gets a row in the journal, and every total is just those rows added up.
--
-- striking a row strikes the whole lot. the rows stay, crossed out, and stop counting, and the lot moves to
-- guild.struck. those units are yours from then on: auctions keep them in "own" instead of "parts", and their
-- rows are personal with own = the lot's id. that way ns.Restore can hand all of it back to the guild.
--
-- what you owe the guild = sales - auction house cut - lost deposits - what you paid in.
-- a deposit comes back in the mail when something sells, so only the listings that expired or got cancelled
-- actually cost you. the guild pays for those, unless you set guild.coverDeposits: then new ones go in your own books
local _, ns = ...

local function Journal(row)
  row.t = row.t or time()
  row.char = row.char or ns.Me()
  table.insert(ns.db.journal, row)
  return row
end

-- a row for guild items that moved without any money. of = their lot, or see Withdrawn
local function JournalMove(type, key, of, qty)
  return Journal({ type = type, side = "guild", guild = ns.GuildKey(), lot = of.id, name = of.name, key = key,
    link = of.link, qty = qty, vendor = of.vendor, donor = of.donor, net = 0 })
end

-- an auction's units: struck ones, and what hasn't sold or come back yet
local function OwnQty(a)
  local n = 0
  for _, part in ipairs(a.own or {}) do n = n + part.qty end
  return n
end
function ns.Remaining(a) return a.qty - a.sold - a.back end

local function Lot(guildKey, id)
  local guild = ns.db.guilds[guildKey or ""]
  return guild and ns.Find(guild.lots, id)
end
local function StruckLot(guildKey, id)
  local guild = ns.db.guilds[guildKey or ""]
  return guild and ns.Find(guild.struck, id)
end

-- older rows didn't keep a link, so look it up
function ns.RowLink(row)
  if row.link or not row.key then return row.link end
  local lot, seen = Lot(row.guild, row.lot), ns.MyMarket().prices[row.key]
  return lot and lot.link or seen and seen.link or select(2, C_Item.GetItemInfo(tonumber(row.key:match("^%d+"))))
end

-- what's left of an auction that isn't the guild's
local function YoursLeft(a)
  local n = ns.Remaining(a)
  for _, part in ipairs(a.parts) do n = n - part.left end
  return n
end

local function YoursListed(key)
  local n = 0
  for _, a in ipairs(ns.db.auctions) do
    if a.key == key and a.char == ns.Me() and not a.unsure then n = n + YoursLeft(a) end
  end
  return n
end

-- your own items on Selling: character.mine = { { id, key, link, name, qty = units to sell, listed ones too, fees = the
-- deposits those lost } }. they stay out of the guild's books, like any other auction of yours. the guild can be
-- selling the same item, so ticks, the queue and the panel know yours by its id, and the guild's by its key
function ns.MineID(key) return "mine:" .. key end
function ns.Mine(id) return ns.Find(ns.Character().mine, id) end

-- units of an auction that are there as yours
function ns.MineLeft(a)
  return a.char == ns.Me() and not a.unsure and ns.Mine(ns.MineID(a.key)) and YoursLeft(a) or 0
end

-- what's left of the guild's for this character, without what your other ones have
local function InHand(guildKey, key)
  local n = 0
  for _, lot in ipairs(ns.db.guilds[guildKey].lots) do if lot.key == key then n = n + lot.hand end end
  for char, who in pairs(n > 0 and ns.db.chars or {}) do
    if char ~= ns.Me() and who.has[guildKey] then n = n - (who.has[guildKey][key] or 0) end
  end
  return math.max(0, n)
end

-- ready to list. the guild's are the ones it still has to list, yours are only what's in your bags besides those
function ns.InHand(id)
  local mine, guild, guildKey = ns.Mine(id), ns.Guild()
  if mine then
    local rest = (ns.BagCounts()[mine.key] or 0) - ns.InHand(mine.key)
    return math.max(0, math.min(mine.qty - YoursListed(mine.key), rest))
  end
  return guild and InHand(guildKey, id) or 0
end

-- character.has = { [guildKey] = { [key] = units of that guild's in its bags, bank or mail } }, also for the guilds it
-- left. mail them to your alt and they're the alt's to sell. character.mail = { [key] = units in its mail }
local function NoteHas()
  local _, guildKey = ns.Guild()
  local who, bags = ns.Character(), ns.BagCounts()
  if guildKey then who.has[guildKey] = {} end
  for from in pairs(who.has) do
    local has = {}
    for _, lot in ipairs(ns.db.guilds[from] and ns.db.guilds[from].lots or {}) do
      if lot.hand > 0 and not has[lot.key] then
        local inBank = C_Item.GetItemCount(lot.link, true) - C_Item.GetItemCount(lot.link)
        has[lot.key] = math.min(InHand(from, lot.key), (bags[lot.key] or 0) + inBank + (who.mail[lot.key] or 0))
      end
    end
    who.has[from] = has
  end
end
ns.OnChange(NoteHas)
ns.On("BAG_UPDATE_DELAYED", NoteHas)
ns.On("MAIL_INBOX_UPDATE", function()
  local mail = {}
  for i = 1, GetInboxNumItems() or 0 do
    for slot = 1, select(8, GetInboxHeaderInfo(i)) and ATTACHMENTS_MAX_RECEIVE or 0 do
      local key = ns.ItemKey(GetInboxItemLink(i, slot))
      if key then mail[key] = (mail[key] or 0) + (select(4, GetInboxItem(i, slot)) or 1) end
    end
  end
  ns.Character().mail = mail
  NoteHas()
end)

-- the lots with units of it in hand, oldest first. mine = the ones this character took out, or the ones it didn't
local function InHandLots(lots, key, mine)
  local list = {}
  for _, lot in ipairs(lots) do
    if lot.key == key and lot.hand > 0 and (lot.char == ns.Me()) == mine then list[#list + 1] = lot end
  end
  return list
end

-- the ones to sell from first are this character's own
function ns.LotsInHand(key)
  local guild = ns.Guild()
  local list = InHandLots(guild.lots, key, true)
  for _, lot in ipairs(InHandLots(guild.lots, key, false)) do list[#list + 1] = lot end
  return list
end

-- without a guild you can still sell your own
local function Marks() return ns.Guild() or ns.Character() end

-- items on hold are skipped by "Sell all queued"
function ns.OnHold(key) return Marks().hold[key] or false end
function ns.SetHold(key, hold)
  Marks().hold[key] = hold or nil
  ns.Changed()
end

-- you cancelled it: first in line to list again, and we take it out of the mail for you
function ns.Relisting(key) return Marks().relist[key] or false end
function ns.SetRelist(key, on) Marks().relist[key] = on or nil end

-- what a character took out by hand and still has: { [key] = { qty, link, name, vendor, donor } }
local function Withdrawn(guild, char) return guild.withdrawn[char] or {} end
local function SetWithdrawn(guild, char, key, w)
  local out = Withdrawn(guild, char)
  out[key] = w and w.qty > 0 and w or nil
  guild.withdrawn[char] = next(out) and out or nil
end

-- [key] = units you took out of a guild bank that aren't on Selling: by hand, untracked since, or for a guild you left
local function TakenOut()
  local out = {}
  local function Add(key, n) out[key] = (out[key] or 0) + n end
  for _, guild in pairs(ns.db.guilds) do
    for key, w in pairs(Withdrawn(guild, ns.Me())) do Add(key, w.qty) end
  end
  for guildKey, has in pairs(ns.Character().has) do
    for key, n in pairs(guildKey ~= ns.GuildKey() and has or {}) do Add(key, n) end
  end
  for _, r in ipairs(ns.db.journal) do
    if r.char == ns.Me() and not r.struck then
      if r.type == "Untagged" then Add(r.key, r.qty) end
      if r.type == "Put back" and r.lot then Add(r.key, -r.qty) end -- see ns.PutBackUntracked
    end
  end
  return out
end

-- what Each goes through as rows, without the Known(key) units that are on Selling. what you took out of a guild bank,
-- out[key], is likely still the guild's, so that many are left out. nothing else of it? then it's there with
-- guilds = true. soulbound ones get their own row, with bound = true, and they only count as one of those if there
-- aren't enough others
local function Unlisted(stage, Each, Known, out)
  local known, list = {}, {}
  for _, bound in ipairs({ false, true }) do
    local byKey, rows = {}, {}
    Each(function(info, _, _, key)
      if (info.isBound or false) ~= bound then return end
      if not byKey[key] then
        byKey[key] = { stage = stage, key = key, link = info.hyperlink, name = ns.ItemName(info.hyperlink), qty = 0,
          bound = bound }
        rows[#rows + 1] = byKey[key]
      end
      byKey[key].qty = byKey[key].qty + (info.stackCount or 1)
    end)
    for _, row in ipairs(rows) do
      local key, all = row.key, row.qty
      local selling, theirs = known[key] or Known(key), math.max(0, out[key] or 0)
      row.qty, known[key] = math.max(0, all - selling), math.max(0, selling - all)
      row.guilds = row.qty <= theirs or nil
      out[key] = row.guilds and theirs - row.qty or 0
      if not row.guilds then row.qty = row.qty - theirs end
      if row.qty > 0 then list[#list + 1] = row end
    end
  end
  return list
end

local function KnownInBags(key) return ns.InHand(key) + ns.InHand(ns.MineID(key)) end

-- what's in your bags and not on Selling yet, as rows for that page
function ns.BagList() return Unlisted("bag", ns.EachBagItem, KnownInBags, TakenOut()) end

-- the same for your own bank. the guild's can be in there too: the ones that aren't in your bags or your mail
function ns.OwnBankList()
  local bags, mail, out = ns.BagCounts(), ns.Character().mail, TakenOut()
  for key, n in pairs(out) do out[key] = n - math.max(0, (bags[key] or 0) - KnownInBags(key)) end
  return Unlisted("bank", ns.EachOwnBankItem, function(key)
    return math.max(0, ns.InHand(key) - (bags[key] or 0) - (mail[key] or 0))
  end, out)
end

-- one of those rows goes on Selling
function ns.AddMine(row)
  local id = ns.MineID(row.key)
  local qty = YoursListed(row.key) + ns.InHand(id) + row.qty
  local mine = ns.Mine(id)
  if not mine then
    mine = { id = id, key = row.key, link = row.link, name = row.name }
    table.insert(ns.Character().mine, mine)
  end
  mine.qty = qty
  ns.SetHold(id, false)
  ns.Print("%d x %s added to To sell, as yours.", row.qty, ns.Label(row.link))
  ns.Changed()
end

function ns.DropMine(id)
  local mine, at = ns.Mine(id)
  if not mine then return end
  table.remove(ns.Character().mine, at)
  ns.SetRelist(id, false)
  ns.Changed()
end

local function SoldMine(key, qty)
  local mine = ns.Mine(ns.MineID(key))
  if not mine then return end
  if mine.fees then mine.fees = mine.fees - ns.Share(mine.fees, qty, mine.qty) end
  mine.qty = mine.qty - qty
  if mine.qty <= 0 then ns.DropMine(mine.id) end
end

-- donor = who gave it, if it never was in the guild bank. otherwise the log says
function ns.AddLot(link, qty, donor)
  local guild = ns.Guild()
  if not guild then return end
  local key = ns.ItemKey(link)
  local lot = {
    id = guild.nextLot, key = key, link = link, name = ns.ItemName(link) or "Item " .. key, char = ns.Me(),
    taken = qty, hand = qty, listed = 0, sold = 0, returned = 0, vendored = 0,
    gross = 0, cut = 0, fees = 0, tries = 0,
    vendor = ns.VendorPrice(link), t = time(), donor = donor or ns.MainDonor(key, qty), donated = donor and true,
  }
  guild.nextLot = guild.nextLot + 1
  if ns.InHand(key) == 0 then ns.SetHold(key, false) end -- a fresh batch starts in the queue
  table.insert(guild.lots, lot)
  JournalMove(donor and "Donated" or "Taken", key, lot, qty)
  ns.Changed()
  return lot
end

-- one of those rows is for the guild. it's a gift, unless it came out of the guild bank
function ns.GiveToGuild(row, qty)
  if row.guilds then
    ns.AddLot(row.link, qty)
    ns.ClearWithdrawal(row.key, qty)
    ns.Print("%d x %s added to To sell.", qty, ns.Label(row.link))
  else
    ns.AddLot(row.link, qty, ns.Maker(row.link) or ns.Character().full)
    ns.Print("Donated %d x %s. It's in To sell now, the guild gets the gold.", qty, ns.Label(row.link))
  end
end

-- the same for all of it in your bags. some may be gone by the time you say yes
function ns.Donate(row)
  for _, now in ipairs(ns.BagList()) do
    if now.key == row.key and not now.guilds and not now.bound then
      ns.GiveToGuild(row, math.min(now.qty, row.qty))
    end
  end
end

-- take up to qty from the lots in hand, newest first. returns how many. onLot(lot, n, row) can add to the journal row
local function RemoveFromHand(key, qty, field, rowType, onLot)
  local guild = ns.Guild()
  if not guild then return 0 end
  qty = math.min(qty, ns.InHand(key))
  local left = qty
  for _, mine in ipairs({ true, false }) do
    local lots = InHandLots(guild.lots, key, mine)
    for i = #lots, 1, -1 do
      local lot, n = lots[i], math.min(left, lots[i].hand)
      if n > 0 then
        lot.hand, lot[field], left = lot.hand - n, lot[field] + n, left - n
        local row = JournalMove(rowType, key, lot, n)
        if onLot then onLot(lot, n, row) end
      end
    end
  end
  if ns.InHand(key) == 0 then ns.SetRelist(key, false) end
  ns.Changed()
  return qty - left
end

function ns.ReturnToBank(key, qty) return RemoveFromHand(key, qty, "returned", "Returned") end

-- items you took out of the bank by hand and didn't tag only get a row in the ledger: no lot, no money
function ns.LogWithdrawal(link, qty, notForSale)
  local guild = ns.Guild()
  if not guild or qty <= 0 then return end
  local key = ns.ItemKey(link)
  local before = Withdrawn(guild, ns.Me())[key]
  local w = { qty = (before and before.qty or 0) + qty, link = link, name = ns.ItemName(link) or "Item " .. key,
    vendor = ns.VendorPrice(link), donor = ns.MainDonor(key, qty) }
  SetWithdrawn(guild, ns.Me(), key, w)
  local row = JournalMove("Withdrawn", key, w, qty)
  if notForSale then row.note = "Reserved or protected" end
end

-- give the newest "Withdrawn" rows of a batch its lot, so they are struck with it
local function LinkWithdrawals(guildKey, lot, qty)
  for i = #ns.db.journal, 1, -1 do
    local r = ns.db.journal[i]
    if qty > 0 and r.type == "Withdrawn" and r.key == lot.key and r.guild == guildKey and r.char == lot.char
      and not r.lot and not r.struck and not r.note and r.t <= lot.t then
      r.lot, qty = lot.id, qty - r.qty
    end
  end
end

-- they were tagged after all, or went back: no longer out by hand. returns how many
function ns.ClearWithdrawal(key, qty, log)
  local guild, guildKey = ns.Guild()
  local w = guild and Withdrawn(guild, ns.Me())[key]
  local n = w and math.min(w.qty, qty) or 0
  if n <= 0 then return 0 end
  w.qty = w.qty - n
  SetWithdrawn(guild, ns.Me(), key, w)
  if log then
    JournalMove("Put back", key, w, n)
  else
    for i = #guild.lots, 1, -1 do
      if guild.lots[i].key == key then LinkWithdrawals(guildKey, guild.lots[i], n) break end
    end
  end
  return n
end

-- how the last units of it left the bank: "Taken" to sell, or "Withdrawn"
function ns.LastOut(key)
  local guildKey = ns.GuildKey()
  for i = #ns.db.journal, 1, -1 do
    local r = ns.db.journal[i]
    if r.key == key and r.guild == guildKey and r.char == ns.Me() and not r.struck
      and (r.type == "Taken" or r.type == "Withdrawn") then
      return r.type
    end
  end
end

function ns.Vendored(key, qty)
  return RemoveFromHand(key, qty, "vendored", "Vendored", function(lot, n, row)
    if lot.vendor == 0 then lot.vendor = ns.VendorPrice(lot.link) end -- the item was still loading when you took it
    row.vendor = lot.vendor
    row.gross, row.net = lot.vendor * n, lot.vendor * n
    lot.gross = lot.gross + row.gross
  end)
end

-- the vendor's buyback list starts empty when you log in, so these are the ones in it that are already booked
function ns.VendoredSinceLogin(key)
  local n = 0
  for _, row in ipairs(ns.db.journal) do
    if row.type == "Vendored" and row.key == key and row.t >= (ns.db.login or 0) then n = n + row.qty end
  end
  return n
end
ns.On("PLAYER_ENTERING_WORLD", function(login) if login then ns.db.login = time() end end)

-- bought back from the vendor: take the newest vendor sales out of the books. the buyback list only has what you sold
-- since you logged in, so older ones stay
function ns.BoughtBack(key, qty)
  local guildKey, left = ns.GuildKey(), qty
  for i = #ns.db.journal, 1, -1 do
    local row = ns.db.journal[i]
    if left > 0 and row.type == "Vendored" and not row.struck and row.key == key and row.guild == guildKey
      and row.t >= (ns.db.login or 0) then
      local lot, n = Lot(guildKey, row.lot), math.min(left, row.qty)
      local gross = row.vendor * n
      lot.vendored, lot.hand, lot.gross = lot.vendored - n, lot.hand + n, lot.gross - gross
      row.qty, row.gross, row.net, left = row.qty - n, row.gross - gross, row.net - gross, left - n
      if row.qty == 0 then table.remove(ns.db.journal, i) end
    end
  end
  ns.Changed()
  return qty - left
end

-- tagged by mistake, or lost: stop tracking it
function ns.Untag(key, qty) return RemoveFromHand(key, qty, "returned", "Untagged") end

-- what you untracked is in the bank again. those rows have a lot, the other "Put back" ones don't
function ns.PutBackUntracked(key, qty)
  local guild, guildKey = ns.Guild()
  for _, lot in ipairs(guild and guild.lots or {}) do
    local n = 0
    for _, r in ipairs(qty > 0 and lot.key == key and ns.db.journal or {}) do
      if r.lot == lot.id and r.guild == guildKey and r.char == ns.Me() then
        n = n + (r.type == "Untagged" and r.qty or r.type == "Put back" and -r.qty or 0)
      end
    end
    n = math.min(n, qty)
    if n > 0 then
      JournalMove("Put back", key, lot, n)
      qty = qty - n
    end
  end
end

local function ListingRow(a, side, qty)
  return { type = "Listed", side = side, guild = side == "guild" and a.guild or nil, auction = a.id,
    t = a.t, char = a.char, name = a.name, key = a.key, link = a.link, qty = qty, unit = a.unit, vendor = a.vendor,
    deposit = math.floor(a.deposit * qty / a.qty + 0.5), hours = a.hours or math.floor((a.ends - a.t) / 3600 + 0.5),
    net = 0, guess = a.guess }
end

-- "Listed" rows: one for the guild's part of an auction, one for yours. no money has moved, so they have no
-- gross, fee or net: the deposit only costs something once the listing fails. called again when the split
-- between you and the guild changes
local function IsListingOf(row, a) return row.type == "Listed" and row.auction == a.id and row.char == a.char end
function ns.LogListing(a)
  local journal = ns.db.journal
  local at = #journal + 1
  for i = #journal, 1, -1 do
    if IsListingOf(journal[i], a) and not journal[i].struck then
      table.remove(journal, i)
      at = i
    elseif at == i + 1 and journal[i].t > a.t then
      at = i -- an older auction goes back in its place
    end
  end
  local first, donor
  for _, part in ipairs(a.parts) do
    local lot = Lot(a.guild, part.lot)
    if lot and (not first or not donor and lot.donor) then first, donor = lot, lot.donor end
  end
  local function Add(side, qty, own)
    if qty <= 0 then return end
    local row = ListingRow(a, side, qty)
    if side == "guild" then row.donor, row.lot = donor, first and first.id end
    if own then row.own, row.ownGuild = own, a.ownGuild end
    table.insert(journal, at, row)
  end
  Add("personal", a.qty - a.guildQty - OwnQty(a))
  for _, part in ipairs(a.own or {}) do Add("personal", part.qty, part.lot) end
  Add("guild", a.guildQty)
end

-- who gave a batch, for everything that was ever booked for it
function ns.SetDonor(lot, name)
  if lot.donor == name then return end
  local _, guildKey = ns.Guild()
  lot.donor = name
  for _, r in ipairs(ns.db.journal) do
    if r.lot == lot.id and r.side == "guild" and r.guild == guildKey then r.donor = name end
  end
  for _, a in ipairs(ns.db.auctions) do
    for _, part in ipairs(a.guild == guildKey and a.parts or {}) do
      if part.lot == lot.id then ns.LogListing(a) break end
    end
  end
end

-- several people gave what's in this batch: it becomes one batch for each of them, with a "Taken" row of its own, so
-- everybody gets what their own items make. only while all of it is still in your bags. givers = { { name, qty } },
-- returns the batches
function ns.SplitLot(lot, givers)
  local guild, guildKey = ns.Guild()
  local _, at = ns.Find(guild.lots, lot.id)
  local journal, rowAt = ns.db.journal, nil
  for i, r in ipairs(journal) do
    if r.type == "Taken" and r.lot == lot.id and r.guild == guildKey and not r.struck then rowAt = i break end
  end
  if not at or not rowAt or lot.hand ~= lot.taken or journal[rowAt].qty ~= lot.taken then return { lot } end
  local lots, row = { lot }, journal[rowAt]
  for i, giver in ipairs(givers) do
    if i > 1 then
      lots[i], row = CopyTable(lot), CopyTable(row)
      lots[i].id, lots[i].of, row.lot = guild.nextLot, lot.id, guild.nextLot
      guild.nextLot = guild.nextLot + 1
      table.insert(guild.lots, at + i - 1, lots[i])
      table.insert(journal, rowAt + i - 1, row)
    end
    lots[i].taken, lots[i].hand, row.qty = giver.qty, giver.qty, giver.qty
    ns.SetDonor(lots[i], giver.name)
  end
  return lots
end

-- for what the log is too young to know or has wrong, or to give it to somebody else than its maker. what's sold and
-- has a donor keeps that one. returns how many units
function ns.TellDonor(key, name)
  local guild, n = ns.Guild(), 0
  for _, lot in ipairs(guild and guild.lots or {}) do
    local yours = lot.hand + lot.listed > 0 or not lot.donor or lot.donorSet or lot.madeBy
    if lot.key == key and yours and lot.taken > lot.returned then
      lot.donorSet = true
      ns.SetDonor(lot, name)
      n = n + lot.taken - lot.returned
    end
  end
  ns.Changed()
  return n
end

-- when you list your own and guild stock of the same item at different prices, the guild gets the lower-priced
-- auctions. ones that already sold or returned something keep the split they have
local function GiveGuildTheLowest(key, guildKey)
  local open, pool = {}, {}
  for _, a in ipairs(ns.db.auctions) do
    if a.key == key and a.char == ns.Me() and ns.Remaining(a) == a.qty and not a.unsure
      and (not a.guild or a.guild == guildKey) then
      open[#open + 1] = a
      for _, part in ipairs(a.parts) do pool[#pool + 1] = { lot = part.lot, n = part.qty } end
    end
  end
  table.sort(open, function(a, b)
    if a.unit ~= b.unit then return a.unit < b.unit end
    if a.t ~= b.t then return a.t < b.t end
    return a.id < b.id
  end)
  table.sort(pool, function(a, b) return a.lot < b.lot end)
  for _, a in ipairs(open) do
    a.parts, a.guildQty = {}, 0
    local room = a.qty - OwnQty(a)
    while pool[1] and a.guildQty < room do
      local n = math.min(pool[1].n, room - a.guildQty)
      table.insert(a.parts, { lot = pool[1].lot, left = n, qty = n })
      a.guildQty, pool[1].n = a.guildQty + n, pool[1].n - n
      if pool[1].n == 0 then table.remove(pool, 1) end
    end
    a.guild = a.guildQty > 0 and guildKey or nil
    ns.LogListing(a)
  end
end

-- up to most units from these lots go from hand to the auction house. returns them as an auction's parts, and how many
local function List(lots, most)
  local parts, qty = {}, 0
  for _, lot in ipairs(lots) do
    local n = math.min(lot.hand, most - qty)
    if n > 0 then
      lot.hand, lot.listed, lot.tries, qty = lot.hand - n, lot.listed + n, lot.tries + 1, qty + n
      parts[#parts + 1] = { lot = lot.id, left = n, qty = n }
    end
  end
  return parts, qty
end

-- an auction went up. tagged guild stock counts as listed first, anything over that is yours. mine = all of it is.
-- the ones we find later in the game's own list also have t, guildMax = most units that can be the guild's,
-- guess = the deposit and time are estimates, and unsure = yours until you say otherwise
function ns.AddAuction(info)
  local guild, guildKey = ns.Guild()
  local t, duration, deposit = info.t or time(), info.duration or 0, info.deposit or 0
  local auction = {
    id = info.id, key = info.key, link = info.link, name = info.name, char = ns.Me(),
    qty = info.qty, sold = 0, back = 0, unit = info.unit, lowest = info.lowest, older = info.older,
    vendor = ns.VendorPrice(info.link), deposit = deposit, refund = 0, t = t, ends = t + duration,
    hours = duration / 3600, house = GetRealZoneText(),
    neutral = ns.IsNeutralDeposit(deposit, ns.BasePrice(info.link), info.qty, duration / 3600),
    scan = ns.LastScan(info.link), tsm = ns.LastTSM(info.key), guess = info.guess, unsure = info.unsure, parts = {},
    guildQty = 0,
  }
  if guild then
    local most = info.mine and 0 or math.min(info.qty, info.guildMax or info.qty, ns.InHand(info.key))
    auction.parts, auction.guildQty = List(ns.LotsInHand(info.key), most)
    auction.guild = auction.guildQty > 0 and guildKey or nil
    local own = info.unsure and {} or List(InHandLots(guild.struck, info.key, true), info.qty - auction.guildQty)
    if own[1] then auction.own, auction.ownGuild = own, guildKey end
  end
  table.insert(ns.db.auctions, auction)
  if auction.guild or info.mine then
    local id = info.mine and ns.MineID(info.key) or info.key
    auction.relisted = ns.Relisting(id) or nil
    ns.SetRelist(id, false)
  end
  ns.LogListing(auction)
  if guild then GiveGuildTheLowest(info.key, guildKey) end
  ns.Changed()
  return auction
end

-- take qty units off an auction, guild units first. calls fn(lot or nil, n, struck lot)
local function Consume(a, qty, fn)
  local function Take(parts, book)
    for _, part in ipairs(parts) do
      local n = math.min(part.left, qty)
      if n > 0 then
        part.left, qty = part.left - n, qty - n
        book(part.lot, n)
      end
    end
  end
  Take(a.parts, function(id, n) fn(Lot(a.guild, id), n) end)
  Take(a.own or {}, function(id, n) fn(nil, n, StruckLot(a.ownGuild, id)) end)
  if qty > 0 then fn(nil, qty) end
end

-- one of this character's open auctions
function ns.FindAuction(id)
  for i, a in ipairs(ns.db.auctions) do if a.id == id and a.char == ns.Me() then return a, i end end
end

local function CloseIfDone(a, reason, t)
  if ns.Remaining(a) > 0 then return end
  local chances = ns.MyMarket().chances
  if a.chance and reason ~= "Cancelled" then
    table.insert(chances, { t = t, chance = a.chance, sold = a.back == 0 })
    if #chances > 200 then table.remove(chances, 1) end
  end
  table.remove(ns.db.auctions, select(2, ns.FindAuction(a.id)))
  -- all of it sold? then the whole deposit came back. what's missing is a copper or two of rounding, or our guess
  local lost = a.deposit - a.refund
  if lost <= 0 or a.back == 0 then return end
  local booked, units = 0, 0
  local function Book(lot, n, own)
    units = units + n
    -- share by quantity; the running total keeps every copper accounted for
    local fee = math.floor(lost * units / a.qty + 0.5) - booked
    booked = booked + fee
    local guild = ns.db.guilds[lot and a.guild or own and a.ownGuild or ""]
    local covered = guild and guild.coverDeposits
    local from = lot or own or ns.Mine(ns.MineID(a.key))
    if covered then lot, own = nil, nil elseif from then from.fees = (from.fees or 0) + fee end
    Journal({ type = "Lost deposit", side = lot and "guild" or "personal", guild = lot and a.guild or nil,
      lot = lot and lot.id, name = a.name, key = a.key, link = a.link, qty = n, fee = fee, net = -fee, note = reason,
      donor = lot and lot.donor, char = a.char, own = own and own.id, ownGuild = own and a.ownGuild,
      covered = covered })
  end
  for _, part in ipairs(a.parts) do Book(Lot(a.guild, part.lot), part.qty) end
  for _, part in ipairs(a.own or {}) do Book(nil, part.qty, StruckLot(a.ownGuild, part.lot)) end
  local yours = a.qty - a.guildQty - OwnQty(a)
  if yours > 0 then Book(nil, yours) end
end

-- one row per sale or return, to learn which listing time suits an item. took = seconds until then
local KEEP = 60 * 86400
local function RecordOutcome(a, result, qty, at)
  if a.guess then return end
  local list = ns.MyMarket().outcomes
  table.insert(list, { t = a.t, key = a.key, name = a.name, qty = qty, unit = a.unit, lowest = a.lowest,
    deposit = a.deposit, hours = a.hours, house = a.house, neutral = a.neutral,
    result = result, took = math.max(0, at - a.t) })
  while list[1] and list[1].t < time() - KEEP do table.remove(list, 1) end
end

-- of your listings of this item that were up for at least this many hours or sold sooner, how many sold within
-- them? only counts one kind of auction house. returns sold, listings
function ns.SoldWithin(key, hours, neutral)
  local sold, total = 0, 0
  for _, o in ipairs(ns.MyMarket().outcomes) do
    if o.key == key and (o.neutral or false) == (neutral or false) then
      local within = o.took <= hours * 3600
      if o.result == "Sold" and within then
        sold, total = sold + 1, total + 1
      elseif not within or (o.hours or 0) >= hours and o.result == "Expired" then
        total = total + 1
      end
    end
  end
  return sold, total
end

-- best open auction for a mail. score(a) returns nil for "no match"
local function Match(name, score)
  local best, bestScore
  for _, a in ipairs(ns.db.auctions) do
    if a.char == ns.Me() and a.name == name then
      local s = score(a)
      if s and (not bestScore or s > bestScore) then best, bestScore = a, s end
    end
  end
  return best
end

-- how many units a sale was, when its mail doesn't say: by the price of your auctions
function ns.UnitsSold(name, gross)
  local a = Match(name, function(a)
    local n = a.unit > 0 and math.floor(gross / a.unit + 0.5) or 0
    return n >= 1 and n <= ns.Remaining(a) and math.abs(a.unit * n - gross) < n and n or nil
  end)
  return a and math.floor(gross / a.unit + 0.5) or 1
end

-- a sale of an auction we never saw is yours, unless the guild is missing some of that item. then you get asked.
-- t = when its mail came
local function AskWhose(row, t)
  local guild, bags = ns.Guild(), ns.BagCounts()
  for _, lot in ipairs(guild and guild.lots or {}) do
    if lot.name == row.name and t >= lot.t and ns.InHand(lot.key) > (bags[lot.key] or 0) then
      row.unsure, row.key, row.link, row.vendor = true, lot.key, lot.link, lot.vendor
      return
    end
  end
end

-- one mail can have sales from more than one auction in it if the price is the same, the guild's and your own too. the
-- deposit that came back tells them apart: an auction for 8h cost more of it than one for 2h. if it can't, the ones the
-- game said are sold go first, then the guild's, then the oldest. returns { { a = auction, n = units, refund } }, or nil
-- if those auctions don't have that many left
local function SoldFrom(sale)
  local each, list, rates = sale.gross / sale.qty, {}, {} -- rate = the deposit for one
  for _, a in ipairs(ns.db.auctions) do
    if a.char == ns.Me() and a.name == sale.name and math.abs(a.unit - each) < 1 and a.t <= sale.t + 3600 then
      list[#list + 1] = a
    end
  end
  table.sort(list, function(a, b)
    if (a.guildQty > 0) ~= (b.guildQty > 0) then return a.guildQty > 0 end
    if a.t ~= b.t then return a.t < b.t end
    return a.id < b.id
  end)
  for _, a in ipairs(list) do
    if not tContains(rates, a.deposit / a.qty) then rates[#rates + 1] = a.deposit / a.qty end
  end

  -- adds n units to units[auction], from the ones with that rate or from any. false if there aren't that many
  local function Take(units, n, rate)
    for _, soon in ipairs({ true, false }) do
      for _, a in ipairs(list) do
        if not rate or math.abs(a.deposit / a.qty - rate) * sale.qty < 1 then
          local most = soon and math.min(a.soldSoon or 0, ns.Remaining(a)) or ns.Remaining(a)
          local more = math.max(0, math.min(n, most - (units[a] or 0)))
          units[a], n = (units[a] or 0) + more, n - more
        end
      end
    end
    return n == 0
  end

  -- n of them with one rate and the rest with another: what adds up to the deposit? it can be a copper off
  local best, bestOff = nil, 2
  for n = sale.qty, 1, -1 do
    for _, rate in ipairs(rates) do
      for _, other in ipairs(rates) do
        local off, units = math.abs(rate * n + other * (sale.qty - n) - sale.refund), {}
        if off < bestOff - 0.5 and Take(units, n, rate) and Take(units, sale.qty - n, other) then
          best, bestOff = units, off
        end
      end
    end
  end
  if not best then
    best = {}
    if not Take(best, sale.qty) then return nil end
  end

  local from, left = {}, sale.refund
  for _, a in ipairs(list) do
    if (best[a] or 0) > 0 then
      local refund = math.min(left, math.floor(a.deposit * best[a] / a.qty + 0.5))
      from[#from + 1], left = { a = a, n = best[a], refund = refund }, left - refund
    end
  end
  from[#from].refund = from[#from].refund + left
  return from
end

-- sale = { name, qty, gross, cut, refund, t } from the sale mail. t = when the mail came, and that can be the day
-- before. the rows are from now, like what you pay in, so a day's receipt has both. a mail that makes more than one
-- row leaves its gross in row.mail
function ns.BookSale(sale)
  local each = sale.gross / sale.qty
  local grossLeft, cutLeft, qtyLeft, rows = sale.gross, sale.cut, sale.qty, {}
  local a
  local function Book(lot, n, own)
    local gross = n == qtyLeft and grossLeft or math.floor(sale.gross * n / sale.qty)
    local cut = n == qtyLeft and cutLeft or math.floor(sale.cut * n / sale.qty)
    grossLeft, cutLeft, qtyLeft = grossLeft - gross, cutLeft - cut, qtyLeft - n
    local row = { type = "Sale", side = lot and "guild" or "personal", guild = lot and a.guild or nil,
      name = sale.name, key = a and a.key, link = a and a.link, qty = n, gross = gross, cut = cut, net = gross - cut,
      vendor = a and a.vendor, donor = lot and lot.donor, lot = lot and lot.id, char = ns.Me(),
      unsure = not lot and a and a.unsure or nil, own = own and own.id, ownGuild = own and a.ownGuild }
    local from = lot or own
    if from then
      from.listed, from.sold = from.listed - n, from.sold + n
      from.gross, from.cut = from.gross + gross, from.cut + cut
      row.tries, row.feesBefore = from.tries, from.fees
    end
    if a and not lot and not a.unsure then SoldMine(a.key, n) end
    rows[#rows + 1] = Journal(row)
  end
  local from = SoldFrom(sale)
  if not from then
    a = Match(sale.name, function(a)
      local samePrice = math.abs(a.unit - each) < 1
      -- the mail's age is worked out from when it runs out, so the price counts for more
      if ns.Remaining(a) < sale.qty or a.t > sale.t + 3600 and not samePrice then return nil end
      return (a.t <= sale.t + 3600 and 8 or 0) + (samePrice and 4 or 0) + (ns.Remaining(a) == sale.qty and 2 or 0)
        + (a.deposit - a.refund == sale.refund and 1 or 0)
    end)
    from = a and { { a = a, n = sale.qty, refund = sale.refund } } or {}
  end
  for _, part in ipairs(from) do
    a = part.a
    -- the gold is mailed an hour after the sale, unless the game told us sooner
    RecordOutcome(a, "Sold", part.n, a.soldAt or sale.t - 3600)
    a.refund = a.refund + part.refund
    a.sold = a.sold + part.n
    a.soldSoon = math.max(0, (a.soldSoon or 0) - part.n)
    Consume(a, part.n, Book)
    CloseIfDone(a, "Sold", sale.t)
  end
  if not a then
    Book(nil, sale.qty) -- we never saw this auction
    AskWhose(rows[1], sale.t)
  end
  for _, row in ipairs(#rows > 1 and rows or {}) do row.mail = sale.gross end
  ns.Changed()
end

-- units of an auction are in your hands again
function ns.GiveBack(a, qty)
  a.back = a.back + qty
  Consume(a, qty, function(lot, n, own)
    lot = lot or own
    if lot then lot.listed, lot.hand = lot.listed - n, lot.hand + n end
  end)
end

-- back = { name, qty, cancelled, t } from an expired or cancelled auction mail. the mail only has the item's name. so
-- with more of those up, a cancelled one is the one you cancelled, and an expired one isn't. then the one with as many
-- left, then the one that ends first
function ns.BookUnsold(back)
  local a = Match(back.name, function(a)
    if ns.Remaining(a) < back.qty or a.t > back.t + 3600 then return nil end
    if not back.cancelled and a.ends > time() + 3600 then return nil end
    local likely = (a.byYou or false) == (back.cancelled or false)
    return (likely and 1e11 or 0) + (ns.Remaining(a) == back.qty and 1e10 or 0) - (a.ends - 1.7e9)
  end)
  if not a then return end
  local result = back.cancelled and "Cancelled" or "Expired"
  RecordOutcome(a, result, back.qty, math.min(back.t, a.ends))
  ns.GiveBack(a, back.qty)
  CloseIfDone(a, result, back.t)
  ns.Changed()
end

local function GiveSaleToGuild(sale, guildKey)
  sale.side, sale.guild = "guild", guildKey
  local left = sale.qty
  for _, lot in ipairs(ns.LotsInHand(sale.key)) do
    local n = math.min(lot.hand, left)
    if n > 0 then
      lot.hand, lot.sold, lot.tries = lot.hand - n, lot.sold + n, lot.tries + 1
      lot.gross = lot.gross + math.floor(sale.gross * n / sale.qty)
      lot.cut = lot.cut + math.floor(sale.cut * n / sale.qty)
      if left == sale.qty then
        sale.lot, sale.donor, sale.tries, sale.feesBefore = lot.id, lot.donor, lot.tries, lot.fees
      end
      left = left - n
    end
  end
end

-- you said whose it is: item is a row of ns.SellList with stage "unsure", for an open auction (item.auction) or a
-- booked sale (item.sale)
function ns.SettleOwner(item, isGuilds)
  local _, guildKey = ns.Guild()
  local a, sale = ns.FindAuction(item.auction), item.sale
  local it = a or sale
  if not it or not it.unsure or not guildKey then return end
  it.unsure = nil
  if isGuilds and a then
    a.parts, a.guildQty = List(ns.LotsInHand(a.key), ns.Remaining(a))
    a.guild = a.guildQty > 0 and guildKey or nil
  elseif isGuilds then
    GiveSaleToGuild(sale, guildKey)
  end
  if a then ns.LogListing(a) end
  ns.Changed()
end

function ns.CanStrike(row)
  return row.side == "guild" and row.t ~= nil and not row.paid and not row.struck
end

-- all rows that are struck together with this one
local function Chain(row)
  local rows = {}
  for _, r in ipairs(ns.db.journal) do
    local sameLot = row.lot and r.lot == row.lot and r.side == "guild" and r.guild == row.guild
    if r == row or sameLot then rows[#rows + 1] = r end
  end
  return rows
end

-- stands for a lot where a journal row is wanted
function ns.LotRow(guildKey, lot)
  return { side = "guild", guild = guildKey, lot = lot.id, key = lot.key, name = lot.name, type = "Taken", t = lot.t }
end

-- what striking would do: { qty, rows, net, listed = units on the auction house, after = what you'd owe the guild }
function ns.StrikeEffect(rows)
  local effect = { qty = 0, rows = 0, net = 0, listed = 0 }
  for _, row in ipairs(rows) do
    for _, r in ipairs(Chain(row)) do effect.rows, effect.net = effect.rows + 1, effect.net + (r.net or 0) end
    local lot = Lot(row.guild, row.lot)
    effect.qty = effect.qty + (lot and lot.taken or row.qty)
    effect.listed = effect.listed + (lot and lot.listed or 0)
  end
  effect.after = ns.OwedToGuild() - effect.net
  return effect
end

-- make this part of an auction yours. its struck row shows only this lot, also when the auction holds others
local function StrikePart(a, i, lot, guildKey)
  local journal, part = ns.db.journal, table.remove(a.parts, i)
  a.own, a.ownGuild = a.own or {}, guildKey
  table.insert(a.own, part)
  for j = #journal, 1, -1 do
    local r = journal[j]
    if IsListingOf(r, a) and r.side == "guild" then table.remove(journal, j) end
  end
  a.guildQty = a.guildQty - part.qty
  local copy = ListingRow(a, "guild", part.qty)
  copy.lot, copy.donor, copy.struck, copy.copy = lot.id, lot.donor, true, true
  if a.guildQty == 0 then a.guild = nil end
  ns.LogListing(a)
  for j, r in ipairs(journal) do
    if IsListingOf(r, a) then table.insert(journal, j, copy) break end
  end
end

function ns.Strike(row)
  if not ns.CanStrike(row) then return end
  local guild = ns.db.guilds[row.guild]
  local lot, at = ns.Find(guild.lots, row.lot)
  for _, r in ipairs(Chain(row)) do r.struck = true end
  if lot then
    table.insert(guild.struck, table.remove(guild.lots, at))
    for _, a in ipairs(ns.db.auctions) do
      for i = a.guild == row.guild and #a.parts or 0, 1, -1 do
        if a.parts[i].lot == lot.id then StrikePart(a, i, lot, row.guild) end
      end
    end
  elseif row.type == "Withdrawn" and Withdrawn(guild, row.char)[row.key] then
    -- never tagged: no longer waiting to be
    local w = Withdrawn(guild, row.char)[row.key]
    row.out = math.min(w.qty, row.qty)
    w.qty = w.qty - row.out
    SetWithdrawn(guild, row.char, row.key, w)
  end
  ns.Changed()
end

-- a struck row without a lot
local function RestoreRow(row, guild)
  if (row.out or 0) > 0 then
    local w = Withdrawn(guild, row.char)[row.key]
      or { qty = 0, link = row.link, name = row.name, vendor = row.vendor, donor = row.donor }
    w.qty = w.qty + row.out
    SetWithdrawn(guild, row.char, row.key, w)
  end
  row.struck, row.out = nil, nil
end

local function RestoreLot(guild, guildKey, at)
  local lot = table.remove(guild.struck, at)
  at = #guild.lots + 1
  while at > 1 and guild.lots[at - 1].id > lot.id do at = at - 1 end
  table.insert(guild.lots, at, lot)
  for i = #ns.db.journal, 1, -1 do
    local r = ns.db.journal[i]
    if r.lot == lot.id and r.guild == guildKey and r.struck then
      if r.copy then table.remove(ns.db.journal, i) else r.struck = nil end
    elseif r.own == lot.id and r.ownGuild == guildKey then
      r.side, r.guild, r.lot, r.donor, r.own, r.ownGuild = "guild", guildKey, lot.id, lot.donor, nil, nil
    end
  end
  for _, a in ipairs(ns.db.auctions) do
    local moved
    for i = a.ownGuild == guildKey and #a.own or 0, 1, -1 do
      if a.own[i].lot == lot.id then
        local part = table.remove(a.own, i)
        table.insert(a.parts, part)
        a.guild, a.guildQty, moved = guildKey, a.guildQty + part.qty, true
      end
    end
    if moved then ns.LogListing(a) end
  end
end

-- undo it, with everything that happened to those units since
function ns.Restore(row)
  if not row.struck then return end
  local guild = ns.db.guilds[row.guild]
  local _, at = ns.Find(guild.struck, row.lot)
  if at then RestoreLot(guild, row.guild, at) else RestoreRow(row, guild) end
  ns.Changed()
end

-- gold you put in the guild bank from sales. less than 0 is gold it owed you. left = a guild you left, and paid some
-- other way
function ns.RecordPayment(copper, left)
  local guildKey = left or select(2, ns.Guild())
  if not guildKey then ns.Print("You're not in a guild.") return end
  Journal({ type = copper < 0 and "Paid to you" or "Paid to guild", side = "guild", guild = guildKey, name = "Gold",
    qty = 1, paid = copper, net = 0 })
  if not left then
    ns.Print(copper < 0 and "Took %s out of the guild bank." or "Paid %s to the guild bank.",
      ns.Coins(math.abs(copper)))
  end
  ns.Changed()
end

-- the part of the lost deposits that goes with n out of all units
function ns.Share(fees, n, all) return n < all and math.floor(fees * n / all + 0.5) or fees end

-- the deposits that a guild's items lost: { [lot] = by its units that aren't sold yet, [row of a sale] = by the ones
-- that did }. sold units take their share along, so what gets lost after that is on the rest
function ns.LostDeposits(guildKey)
  local lost, lots, units = {}, {}, {}
  for _, lot in ipairs(ns.db.guilds[guildKey].lots) do lots[lot.id], lost[lot], units[lot] = lot, 0, lot.taken end
  for _, r in ipairs(ns.db.journal) do
    local lot = r.side == "guild" and r.guild == guildKey and lots[r.lot]
    if lot and r.type == "Lost deposit" then
      lost[lot] = lost[lot] + r.fee
    elseif lot and (r.type == "Sale" or r.type == "Vendored") then
      lost[r] = ns.Share(lost[lot], r.qty, units[lot])
      lost[lot], units[lot] = lost[lot] - lost[r], units[lot] - r.qty
    elseif lot and (r.type == "Returned" or r.type == "Untagged") then
      units[lot] = units[lot] - r.qty
    end
  end
  return lost
end

-- side is "guild" or "personal", and books says whose: the guild's key, or see ns.BooksOf. these are the ones to show
function ns.Books(side)
  if side == "guild" then return ns.GuildKey() end
  return ns.BooksOf(ns.Me())
end
function ns.InBooks(row, side, books)
  return row.side == side and (side == "guild" and row.guild or ns.BooksOf(row.char)) == books
end

-- journal rows added up
function ns.Totals(side, books, since)
  books = books or ns.Books(side)
  local t = { sales = 0, units = 0, gross = 0, cut = 0, fees = 0, vendored = 0, net = 0, paid = 0 }
  for _, r in ipairs(ns.db.journal) do
    if ns.InBooks(r, side, books) and not r.struck and r.t >= (since or 0) then
      if r.type == "Sale" then t.sales, t.units, t.gross = t.sales + 1, t.units + r.qty, t.gross + r.gross end
      if r.type == "Vendored" then t.vendored = t.vendored + r.gross end
      t.cut, t.fees = t.cut + (r.cut or 0), t.fees + (r.fee or 0)
      t.net, t.paid = t.net + (r.net or 0), t.paid + (r.paid or 0)
    end
  end
  return t
end

-- open auctions as ledger rows to show, never saved or counted: the sale is booked from the mail. the guild's
-- units of an auction sell first. returns two lists: sold units whose gold hasn't arrived, and units still for sale
function ns.OpenAuctions(side, books)
  local pending, listed = {}, {}
  for _, a in ipairs(ns.db.auctions) do
    local sold, yours = math.min(a.soldSoon or 0, ns.Remaining(a)), ns.Remaining(a)
    local up = not a.ended and a.ends > time() -- if not, the rest is in your mail
    local function Add(rows, lot, n)
      if n <= 0 then return end
      local gross = math.floor(a.unit * n)
      local cut = math.floor(gross * ns.Cut(a.neutral))
      rows[#rows + 1] = { type = "Sale", pending = rows == pending, key = a.key, link = a.link, name = a.name,
        qty = n, gross = gross, cut = cut, net = gross - cut, donor = lot and lot.donor, char = a.char }
    end
    local function Split(lot, units, show)
      local n = math.min(units, sold)
      sold = sold - n
      if not show then return end
      Add(pending, lot, n)
      if up then Add(listed, lot, units - n) end
    end
    for _, part in ipairs(a.parts) do
      yours = yours - part.left
      Split(Lot(a.guild, part.lot), part.left, side == "guild" and a.guild == books)
    end
    Split(nil, yours, side == "personal" and ns.BooksOf(a.char) == books)
  end
  return pending, listed
end

function ns.OwedToGuild(guildKey)
  guildKey = guildKey or ns.GuildKey()
  if not guildKey then return 0 end
  local t = ns.Totals("guild", guildKey)
  return t.net - t.paid
end
