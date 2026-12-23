-- the actual accounting. no game windows in here, so it can be tested without the game.
--
-- a "lot" is one batch of an item you took out of the guild bank to sell.
--   hand   = in your bags (or your mail), still has to be listed
--   listed = on the auction house right now
-- everything that happens also gets a row in the journal, and every total is just those
-- rows added up.
--
-- striking a row strikes the whole lot. the rows stay, crossed out, and stop counting, and
-- the lot moves to guild.struck. those units are yours from then on: auctions keep them in
-- "own" instead of "parts", and their rows are personal with own = the lot's id. that way
-- ns.Restore can hand all of it back to the guild if you change your mind.
--
-- what you owe the guild = sales - auction house cut - lost deposits - what you paid in.
-- a deposit comes back in the mail when something sells, so only the listings that expired
-- or got cancelled actually cost you. the guild covers those
local _, ns = ...

local function Journal(row)
  row.t = row.t or time()
  row.char = row.char or ns.Me()
  table.insert(ns.db.journal, row)
  return row
end

local function OwnQty(a)
  local n = 0
  for _, part in ipairs(a.own or {}) do n = n + part.qty end
  return n
end

-- the item link of a journal row. older rows didn't keep one, so look it up
function ns.RowLink(row)
  if row.link or not row.key then return row.link end
  local guild = row.guild and ns.db.guilds[row.guild]
  local lot = guild and row.lot and ns.Find(guild.lots, row.lot)
  local seen = ns.db.prices[row.key]
  return lot and lot.link or seen and seen.link or select(2, C_Item.GetItemInfo(tonumber(row.key:match("^%d+"))))
end

function ns.InHand(key)
  local guild, n = ns.Guild(), 0
  if guild then
    for _, lot in ipairs(guild.lots) do if lot.key == key then n = n + lot.hand end end
  end
  return n
end

-- items on hold are skipped by "Sell all queued"
function ns.OnHold(key)
  local guild = ns.Guild()
  return guild and guild.hold and guild.hold[key] or false
end

function ns.SetHold(key, hold)
  local guild = ns.Guild()
  if not guild then return end
  guild.hold = guild.hold or {}
  guild.hold[key] = hold or nil
  ns.Changed()
end

-- cancelled to be listed again: first in line, and we take it out of the mail for you
function ns.Relisting(key)
  local guild = ns.Guild()
  return guild and guild.relist and guild.relist[key] or false
end

function ns.SetRelist(key, on)
  local guild = ns.Guild()
  if not guild then return end
  guild.relist = guild.relist or {}
  guild.relist[key] = on or nil
end

function ns.AddLot(link, qty)
  local guild, guildKey = ns.Guild()
  if not guild then return end
  local key = ns.ItemKey(link)
  local lot = {
    id = guild.nextLot, key = key, link = link, name = ns.ItemName(link) or "Item " .. key, char = ns.Me(),
    taken = qty, hand = qty, listed = 0, sold = 0, returned = 0, vendored = 0,
    gross = 0, cut = 0, fees = 0, tries = 0,
    vendor = ns.VendorPrice(link), t = time(), donor = ns.MainDonor(key, qty),
  }
  guild.nextLot = guild.nextLot + 1
  if ns.InHand(key) == 0 then ns.SetHold(key, false) end -- a fresh batch starts in the queue
  table.insert(guild.lots, lot)
  Journal({ type = "Taken", side = "guild", guild = guildKey, lot = lot.id, name = lot.name, key = key, link = link,
    qty = qty, vendor = lot.vendor, donor = lot.donor, net = 0 })
  ns.Changed()
  return lot
end

-- take up to qty from lots in hand, newest first (undo) and log it
local function RemoveFromHand(key, qty, field, rowType, onLot)
  local guild, guildKey = ns.Guild()
  if not guild then return 0 end
  local left = qty
  for i = #guild.lots, 1, -1 do
    local lot = guild.lots[i]
    if left > 0 and lot.key == key and lot.hand > 0 then
      local n = math.min(left, lot.hand)
      lot.hand = lot.hand - n
      lot[field] = lot[field] + n
      left = left - n
      local row = { type = rowType, side = "guild", guild = guildKey, lot = lot.id, name = lot.name, key = key, link = lot.link,
        qty = n, vendor = lot.vendor, donor = lot.donor, net = 0 }
      if onLot then onLot(lot, n, row) end
      Journal(row)
    end
  end
  ns.Changed()
  return qty - left
end

function ns.ReturnToBank(key, qty) return RemoveFromHand(key, qty, "returned", "Returned") end

-- items you took out of the bank by hand and didn't tag. they only get a row in the
-- ledger: no lot, no money.
-- guild.withdrawn[key] = { qty (still out), link, name, vendor, donor }
local function WithdrawalRow(kind, key, w, qty, note)
  local _, guildKey = ns.Guild()
  Journal({ type = kind, side = "guild", guild = guildKey, name = w.name, key = key, link = w.link,
    qty = qty, vendor = w.vendor, donor = w.donor, net = 0, note = note })
end

function ns.LogWithdrawal(link, qty, fromProtected)
  local guild = ns.Guild()
  if not guild or qty <= 0 then return end
  local key = ns.ItemKey(link)
  guild.withdrawn = guild.withdrawn or {}
  local before = guild.withdrawn[key]
  local w = { qty = (before and before.qty or 0) + qty, link = link, name = ns.ItemName(link) or "Item " .. key,
    vendor = ns.VendorPrice(link), donor = ns.MainDonor(key, qty) }
  guild.withdrawn[key] = w
  WithdrawalRow("Withdrawn", key, w, qty, fromProtected and "From a protected tab" or nil)
end

-- give the newest "Withdrawn" rows of a batch its lot, so they are struck with it
local function LinkWithdrawals(guildKey, lot, qty)
  for i = #ns.db.journal, 1, -1 do
    local r = ns.db.journal[i]
    if qty > 0 and r.type == "Withdrawn" and r.key == lot.key and r.guild == guildKey and not r.lot and not r.struck
      and not r.note and r.t <= lot.t then
      r.lot, qty = lot.id, qty - r.qty
    end
  end
end

-- they were tagged after all, or went back: no longer out by hand. returns how many
function ns.ClearWithdrawal(key, qty, log)
  local guild, guildKey = ns.Guild()
  local w = guild and guild.withdrawn and guild.withdrawn[key]
  local n = w and math.min(w.qty, qty) or 0
  if n <= 0 then return 0 end
  w.qty = w.qty - n
  if w.qty == 0 then guild.withdrawn[key] = nil end
  if log then
    WithdrawalRow("Put back", key, w, n)
  else
    for i = #guild.lots, 1, -1 do
      if guild.lots[i].key == key then LinkWithdrawals(guildKey, guild.lots[i], n) break end
    end
  end
  return n
end

function ns.Vendored(key, qty)
  return RemoveFromHand(key, qty, "vendored", "Vendored", function(lot, n, row)
    row.gross, row.net = lot.vendor * n, lot.vendor * n
    lot.gross = lot.gross + row.gross
  end)
end

-- bought back from the vendor: take the newest vendor sales out of the books
function ns.BoughtBack(key, qty)
  local guild, guildKey = ns.Guild()
  local left = qty
  for i = #ns.db.journal, 1, -1 do
    local row = ns.db.journal[i]
    if left > 0 and guild and row.type == "Vendored" and not row.struck and row.key == key and row.guild == guildKey then
      local lot, n = ns.Find(guild.lots, row.lot), math.min(left, row.qty)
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

local function ListingRow(a, side, qty)
  return { type = "Listed", side = side, guild = side == "guild" and a.guild or nil, auction = a.id,
    t = a.t, char = a.char, name = a.name, key = a.key, link = a.link, qty = qty, unit = a.unit, vendor = a.vendor,
    deposit = math.floor(a.deposit * qty / a.qty + 0.5), hours = a.hours or math.floor((a.ends - a.t) / 3600 + 0.5),
    net = 0, guess = a.guess }
end

-- "Listed" rows: one for the guild's part of an auction, one for yours. no money has
-- moved, so they have no gross, fee or net: the deposit only costs something once the
-- listing fails. called again when the split between you and the guild changes
local function LogListing(a)
  local journal = ns.db.journal
  local at = #journal + 1
  for i = #journal, 1, -1 do
    if journal[i].type == "Listed" and journal[i].auction == a.id and not journal[i].struck then
      table.remove(journal, i)
      at = i
    elseif at == i + 1 and journal[i].t > a.t then
      at = i -- an older auction goes back in its place
    end
  end
  local first, donor
  for _, part in ipairs(a.parts) do
    local lot = ns.Find(ns.db.guilds[a.guild].lots, part.lot)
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
      if part.lot == lot.id then LogListing(a) break end
    end
  end
end

-- you found out who gave something the log is too young to know. returns how many units
function ns.TellDonor(key, name)
  local guild, n = ns.Guild(), 0
  for _, lot in ipairs(guild and guild.lots or {}) do
    if lot.key == key and (not lot.donor or lot.donorSet) and lot.taken > lot.returned then
      lot.donorSet = true
      ns.SetDonor(lot, name)
      n = n + lot.taken - lot.returned
    end
  end
  ns.Changed()
  return n
end

-- when you list your own and guild stock of the same item at different prices,
-- the guild gets the lower-priced auctions. auctions that already sold or
-- returned something keep the split they have
local function GiveGuildTheLowest(key, guildKey)
  local open, pool = {}, {}
  for _, a in ipairs(ns.db.auctions) do
    if a.key == key and a.char == ns.Me() and a.sold == 0 and a.back == 0 and not a.unsure and (not a.guild or a.guild == guildKey) then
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
    LogListing(a)
  end
end

-- an auction went up. tagged guild stock counts as listed first; anything over
-- that is yours.
-- for auctions found later in the game's own list (see ns.CompareOwned), info also has
-- t, guildMax = most units that can be the guild's, guess = the deposit and time are
-- estimates, and unsure = yours until you say otherwise
function ns.AddAuction(info)
  local guild, guildKey = ns.Guild()
  local auction = {
    id = info.id, key = info.key, link = info.link, name = info.name, char = ns.Me(),
    qty = info.qty, unit = info.unit, deposit = info.deposit or 0, vendor = ns.VendorPrice(info.link),
    t = info.t or time(), ends = (info.t or time()) + (info.duration or 0), guess = info.guess, unsure = info.unsure,
    hours = (info.duration or 0) / 3600, house = GetRealZoneText(), lowest = info.lowest,
    neutral = ns.IsNeutralDeposit(info.deposit or 0, ns.VendorPrice(info.link), info.qty, (info.duration or 0) / 3600), sold = 0, back = 0, refund = 0, parts = {}, guildQty = 0,
    scan = ns.LastScan(info.link),
  }
  if guild then
    for _, lot in ipairs(guild.lots) do
      local n = lot.key == info.key and math.min(lot.hand, math.min(auction.qty, info.guildMax or auction.qty) - auction.guildQty) or 0
      if n > 0 then
        lot.hand, lot.listed, lot.tries = lot.hand - n, lot.listed + n, lot.tries + 1
        auction.guildQty = auction.guildQty + n
        table.insert(auction.parts, { lot = lot.id, left = n, qty = n })
      end
    end
  end
  auction.guild = auction.guildQty > 0 and guildKey or nil
  local left = info.unsure and 0 or auction.qty - auction.guildQty
  for _, lot in ipairs(guild and guild.struck or {}) do
    local n = lot.key == info.key and math.min(lot.hand, left) or 0
    if n > 0 then
      left, lot.hand, lot.listed, lot.tries = left - n, lot.hand - n, lot.listed + n, lot.tries + 1
      auction.own, auction.ownGuild = auction.own or {}, guildKey
      table.insert(auction.own, { lot = lot.id, left = n, qty = n })
    end
  end
  table.insert(ns.db.auctions, auction)
  if auction.guild then
    auction.relisted = ns.Relisting(info.key) or nil
    ns.SetRelist(info.key, false)
  end
  LogListing(auction)
  if guild then GiveGuildTheLowest(info.key, guildKey) end
  ns.Changed()
  return auction
end

local function Remaining(a) return a.qty - a.sold - a.back end

local function OwnLot(a, id) return a.ownGuild and ns.db.guilds[a.ownGuild] and ns.Find(ns.db.guilds[a.ownGuild].struck, id) end

-- take qty units off an auction, guild units first. calls fn(lot or nil, n, struck lot)
local function Consume(a, qty, fn)
  local guild = a.guild and ns.db.guilds[a.guild]
  for _, part in ipairs(a.parts) do
    local n = math.min(part.left, qty)
    if n > 0 then
      part.left, qty = part.left - n, qty - n
      fn(guild and ns.Find(guild.lots, part.lot), n)
    end
  end
  for _, part in ipairs(a.own or {}) do
    local n = math.min(part.left, qty)
    if n > 0 then
      part.left, qty = part.left - n, qty - n
      fn(nil, n, OwnLot(a, part.lot))
    end
  end
  if qty > 0 then fn(nil, qty) end
end

local function CloseIfDone(a, reason, t)
  if Remaining(a) > 0 then return end
  if a.chance and reason ~= "Cancelled" then
    table.insert(ns.db.chances, { t = t, chance = a.chance, sold = a.back == 0 })
    if #ns.db.chances > 200 then table.remove(ns.db.chances, 1) end
  end
  local sold = a.guess and a.back == 0 -- all sold, so the whole deposit came back, whatever we estimated
  for i, other in ipairs(ns.db.auctions) do
    if other == a then table.remove(ns.db.auctions, i) break end
  end
  -- a copper or two of rounding on partial sales is not a lost deposit
  local lost = a.deposit - a.refund
  if lost <= 0 or sold or (a.back == 0 and lost * 100 <= a.deposit) then return end
  local guild = a.guild and ns.db.guilds[a.guild]
  local booked, units = 0, 0
  local function Book(lot, n, own)
    units = units + n
    -- share by quantity; the running total keeps every copper accounted for
    local fee = math.floor(lost * units / a.qty + 0.5) - booked
    booked = booked + fee
    local from = lot or own
    if from then from.fees = from.fees + fee end
    Journal({ t = t, type = "Lost deposit", side = lot and "guild" or "personal", guild = lot and a.guild or nil,
      lot = lot and lot.id, name = a.name, key = a.key, link = a.link, qty = n, fee = fee, net = -fee, note = reason,
      donor = lot and lot.donor, char = a.char, own = own and own.id, ownGuild = own and a.ownGuild })
  end
  for _, part in ipairs(a.parts) do Book(guild and ns.Find(guild.lots, part.lot), part.qty) end
  for _, part in ipairs(a.own or {}) do Book(nil, part.qty, OwnLot(a, part.lot)) end
  local yours = a.qty - a.guildQty - OwnQty(a)
  if yours > 0 then Book(nil, yours) end
end

-- one row per sale or return, to learn which listing time suits an item.
-- took = seconds from listing to the sale, or until it came back
local KEEP = 60 * 86400
local function RecordOutcome(a, result, qty, at)
  if a.guess then return end
  local list = ns.db.outcomes
  table.insert(list, { t = a.t, key = a.key, name = a.name, qty = qty, unit = a.unit, lowest = a.lowest,
    deposit = a.deposit, hours = a.hours, house = a.house, neutral = a.neutral, result = result, took = math.max(0, at - a.t) })
  while list[1] and list[1].t < time() - KEEP do table.remove(list, 1) end
end

-- of your listings of this item that were up for at least this many hours or sold
-- sooner, how many sold within them? only counts one kind of auction house.
-- returns sold, listings
function ns.SoldWithin(key, hours, neutral)
  local sold, total = 0, 0
  for _, o in ipairs(ns.db.outcomes) do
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
    return n >= 1 and n <= Remaining(a) and math.abs(a.unit * n - gross) < n and n or nil
  end)
  return a and math.floor(gross / a.unit + 0.5) or 1
end

-- sale = { name, qty, gross, cut, refund, t } from the sale mail
function ns.BookSale(sale)
  local each = sale.gross / sale.qty
  local a = Match(sale.name, function(a)
    local samePrice = math.abs(a.unit - each) < 1
    -- the mail's age is worked out from when it runs out, so the price counts for more
    if Remaining(a) < sale.qty or a.t > sale.t + 3600 and not samePrice then return nil end
    return (a.t <= sale.t + 3600 and 8 or 0) + (samePrice and 4 or 0) + (Remaining(a) == sale.qty and 2 or 0)
      + (a.deposit - a.refund == sale.refund and 1 or 0)
  end)
  local grossLeft, cutLeft, qtyLeft = sale.gross, sale.cut, sale.qty
  local function Book(lot, n, own)
    local gross = n == qtyLeft and grossLeft or math.floor(sale.gross * n / sale.qty)
    local cut = n == qtyLeft and cutLeft or math.floor(sale.cut * n / sale.qty)
    grossLeft, cutLeft, qtyLeft = grossLeft - gross, cutLeft - cut, qtyLeft - n
    local row = { t = sale.t, type = "Sale", side = lot and "guild" or "personal", guild = lot and a.guild or nil,
      name = sale.name, key = a and a.key, link = a and a.link, qty = n, gross = gross, cut = cut, net = gross - cut,
      vendor = a and a.vendor, donor = lot and lot.donor, lot = lot and lot.id, char = ns.Me(),
      unsure = not lot and a and a.unsure or nil, own = own and own.id, ownGuild = own and a.ownGuild }
    local from = lot or own
    if from then
      from.listed, from.sold = from.listed - n, from.sold + n
      from.gross, from.cut = from.gross + gross, from.cut + cut
      row.tries, row.feesBefore = from.tries, from.fees
    end
    Journal(row)
  end
  if a then
    -- the gold is mailed an hour after the sale, unless the game told us sooner
    RecordOutcome(a, "Sold", sale.qty, a.soldAt or sale.t - 3600)
    a.refund = a.refund + sale.refund
    a.sold = a.sold + sale.qty
    a.soldSoon = math.max(0, (a.soldSoon or 0) - sale.qty)
    Consume(a, sale.qty, Book)
    CloseIfDone(a, "Sold", sale.t)
  else
    Book(nil, sale.qty) -- we never saw this auction
    local guild = ns.Guild()
    for _, lot in ipairs(guild and guild.lots or {}) do
      if lot.name == sale.name and sale.t >= lot.t and ns.InHand(lot.key) > (ns.BagCounts()[lot.key] or 0) then
        local row = ns.db.journal[#ns.db.journal]
        row.unsure, row.key, row.link, row.vendor = true, lot.key, lot.link, lot.vendor
        break
      end
    end
  end
  ns.Changed()
  return a
end

-- back = { name, qty, cancelled, t } from an expired or cancelled auction mail
function ns.BookUnsold(back)
  local a = Match(back.name, function(a)
    if Remaining(a) < back.qty or a.t > back.t + 3600 then return nil end
    if not back.cancelled and a.ends > time() + 3600 then return nil end
    return (Remaining(a) == back.qty and 1e10 or 0) - (a.ends - 1.7e9)
  end)
  if not a then return nil end
  RecordOutcome(a, back.cancelled and "Cancelled" or "Expired", back.qty, math.min(back.t, a.ends))
  a.back = a.back + back.qty
  Consume(a, back.qty, function(lot, n, own)
    lot = lot or own
    if lot then lot.listed, lot.hand = lot.listed - n, lot.hand + n end
  end)
  CloseIfDone(a, back.cancelled and "Cancelled" or "Expired", back.t)
  ns.Changed()
  return a
end

-- you said whose it is: item is a row of ns.SellList with stage "unsure", for an open
-- auction (item.auction) or a booked sale (item.sale)
function ns.SettleOwner(item, isGuilds)
  local guild, guildKey = ns.Guild()
  local a, sale = nil, item.sale
  for _, other in ipairs(ns.db.auctions) do if item.auction and other.id == item.auction then a = other end end
  local it = a or sale
  if not it or not it.unsure or not guild then return end
  it.unsure = nil
  if isGuilds then
    local left, first = a and Remaining(a) or sale.qty, nil
    for _, lot in ipairs(guild.lots) do
      local n = lot.key == it.key and math.min(lot.hand, left) or 0
      if n > 0 then
        first, left = first or lot, left - n
        lot.hand, lot.tries = lot.hand - n, lot.tries + 1
        if a then
          lot.listed = lot.listed + n
          a.guild, a.guildQty = guildKey, a.guildQty + n
          table.insert(a.parts, { lot = lot.id, left = n, qty = n })
        else
          lot.sold = lot.sold + n
          lot.gross, lot.cut = lot.gross + math.floor(sale.gross * n / sale.qty), lot.cut + math.floor(sale.cut * n / sale.qty)
        end
      end
    end
    if sale then
      sale.side, sale.guild = "guild", guildKey
      if first then sale.lot, sale.donor, sale.tries, sale.feesBefore = first.id, first.donor, first.tries, first.fees end
    end
  end
  if a then LogListing(a) end
  ns.Changed()
end

-- strike and restore

function ns.CanStrike(row) return row.side == "guild" and row.t ~= nil and row.type ~= "Paid to guild" and not row.struck end

-- all rows that are struck together with this one
local function Chain(row)
  local rows = {}
  for _, r in ipairs(ns.db.journal) do
    if r == row or row.lot and r.lot == row.lot and r.side == "guild" and r.guild == row.guild then rows[#rows + 1] = r end
  end
  return rows
end

-- stands for a lot where a journal row is wanted
function ns.LotRow(guildKey, lot)
  return { side = "guild", guild = guildKey, lot = lot.id, key = lot.key, name = lot.name, type = "Taken", t = lot.t }
end

-- what striking would do: { qty, rows, net, listed (units on the auction house), after
-- (what you'd owe the guild) }
function ns.StrikeEffect(rows)
  local effect = { qty = 0, rows = 0, net = 0, listed = 0 }
  for _, row in ipairs(rows) do
    for _, r in ipairs(Chain(row)) do effect.rows, effect.net = effect.rows + 1, effect.net + (r.net or 0) end
    local lot = row.lot and ns.Find(ns.db.guilds[row.guild].lots, row.lot)
    effect.qty = effect.qty + (lot and lot.taken or row.qty)
    effect.listed = effect.listed + (lot and lot.listed or 0)
  end
  effect.after = ns.OwedToGuild() - effect.net
  return effect
end

function ns.Strike(row)
  if not ns.CanStrike(row) then return end
  local guild = ns.db.guilds[row.guild]
  local lot = row.lot and ns.Find(guild.lots, row.lot)
  for _, r in ipairs(Chain(row)) do r.struck = true end
  if lot then
    for i, other in ipairs(guild.lots) do if other == lot then table.remove(guild.lots, i) break end end
    guild.struck = guild.struck or {}
    table.insert(guild.struck, lot)
    for _, a in ipairs(ns.db.auctions) do
      for i = a.guild == row.guild and #a.parts or 0, 1, -1 do
        local part = a.parts[i]
        if part.lot == lot.id then
          table.remove(a.parts, i)
          a.own, a.ownGuild = a.own or {}, row.guild
          table.insert(a.own, part)
          -- the struck row shows this lot's part, also when the auction holds other lots
          for j = #ns.db.journal, 1, -1 do
            local r = ns.db.journal[j]
            if r.type == "Listed" and r.auction == a.id and r.side == "guild" then table.remove(ns.db.journal, j) end
          end
          a.guildQty = a.guildQty - part.qty
          local copy = ListingRow(a, "guild", part.qty)
          copy.lot, copy.donor, copy.struck, copy.copy = lot.id, lot.donor, true, true
          if a.guildQty == 0 then a.guild = nil end
          LogListing(a)
          for j, r in ipairs(ns.db.journal) do
            if r.type == "Listed" and r.auction == a.id then table.insert(ns.db.journal, j, copy) break end
          end
        end
      end
    end
  elseif row.type == "Withdrawn" and guild.withdrawn and guild.withdrawn[row.key] then
    -- never tagged: no longer waiting to be
    local w = guild.withdrawn[row.key]
    row.out = math.min(w.qty, row.qty)
    w.qty = w.qty - row.out
    if w.qty == 0 then guild.withdrawn[row.key] = nil end
  end
  ns.Changed()
end

-- undo it, with everything that happened to those units since
function ns.Restore(row)
  if not row.struck then return end
  local guild, lot = ns.db.guilds[row.guild], nil
  for i, other in ipairs(guild.struck or {}) do
    if other.id == row.lot then lot = table.remove(guild.struck, i) break end
  end
  if not lot then
    row.struck = nil
    if (row.out or 0) > 0 then
      guild.withdrawn = guild.withdrawn or {}
      local w = guild.withdrawn[row.key] or { qty = 0, link = row.link, name = row.name, vendor = row.vendor, donor = row.donor }
      guild.withdrawn[row.key] = w
      w.qty = w.qty + row.out
    end
    row.out = nil
    ns.Changed()
    return
  end
  local at = #guild.lots + 1
  while at > 1 and guild.lots[at - 1].id > lot.id do at = at - 1 end
  table.insert(guild.lots, at, lot)
  for i = #ns.db.journal, 1, -1 do
    local r = ns.db.journal[i]
    if r.lot == lot.id and r.guild == row.guild and r.struck then
      if r.copy then table.remove(ns.db.journal, i) else r.struck = nil end
    elseif r.own == lot.id and r.ownGuild == row.guild then
      r.side, r.guild, r.lot, r.donor, r.own, r.ownGuild = "guild", row.guild, lot.id, lot.donor, nil, nil
    end
  end
  for _, a in ipairs(ns.db.auctions) do
    local moved
    for i = a.ownGuild == row.guild and #a.own or 0, 1, -1 do
      local part = a.own[i]
      if part.lot == lot.id then
        table.remove(a.own, i)
        table.insert(a.parts, part)
        a.guild, a.guildQty, moved = row.guild, a.guildQty + part.qty, true
      end
    end
    if moved then LogListing(a) end
  end
  ns.Changed()
end

-- gold you put in the guild bank from sales
function ns.RecordPayment(copper)
  local _, guildKey = ns.Guild()
  if not guildKey then ns.Print("You're not in a guild.") return end
  Journal({ type = "Paid to guild", side = "guild", guild = guildKey, name = "Gold", qty = 1, paid = copper, net = 0 })
  ns.Print("Paid %s to the guild bank.", ns.Coins(copper))
  ns.Changed()
end

-- sum journal rows. side is "guild" or "personal"; since and guildKey optional
function ns.Totals(side, guildKey, since)
  local t = { sales = 0, units = 0, gross = 0, cut = 0, fees = 0, vendored = 0, net = 0, paid = 0 }
  for _, r in ipairs(ns.db.journal) do
    if r.side == side and not r.struck and (side ~= "guild" or r.guild == guildKey) and r.t >= (since or 0) then
      if r.type == "Sale" then t.sales, t.units, t.gross = t.sales + 1, t.units + r.qty, t.gross + r.gross end
      if r.type == "Vendored" then t.vendored = t.vendored + r.gross end
      t.cut, t.fees = t.cut + (r.cut or 0), t.fees + (r.fee or 0)
      t.net, t.paid = t.net + (r.net or 0), t.paid + (r.paid or 0)
    end
  end
  return t
end

-- open auctions as ledger rows to show, never saved or counted: the sale is booked from
-- the mail. the guild's units of an auction sell first. returns two lists: sold units
-- whose gold hasn't arrived, and units that are still up for sale
function ns.OpenAuctions(side, guildKey)
  local pending, listed = {}, {}
  for _, a in ipairs(ns.db.auctions) do
    local sold, guild = math.min(a.soldSoon or 0, Remaining(a)), a.guild and ns.db.guilds[a.guild]
    local up = not a.ended and a.ends > time() -- if not, the rest is in your mail
    local function Add(rows, lot, n)
      if n <= 0 then return end
      local gross = math.floor(a.unit * n)
      local cut = math.floor(gross * ns.Cut(a.neutral))
      rows[#rows + 1] = { type = "Sale", pending = rows == pending, key = a.key, link = a.link, name = a.name, qty = n,
        gross = gross, cut = cut, net = gross - cut, donor = lot and lot.donor }
    end
    local function Split(lot, units, show)
      local n = math.min(units, sold)
      sold = sold - n
      if not show then return end
      Add(pending, lot, n)
      if up then Add(listed, lot, units - n) end
    end
    local yours = Remaining(a)
    for _, part in ipairs(a.parts) do
      yours = yours - part.left
      Split(guild and ns.Find(guild.lots, part.lot), part.left, side == "guild" and a.guild == guildKey)
    end
    Split(nil, yours, side == "personal")
  end
  return pending, listed
end

function ns.PendingSales(side, guildKey) return (ns.OpenAuctions(side, guildKey)) end

function ns.OwedToGuild()
  local guildKey = ns.GuildKey()
  if not guildKey then return 0 end
  local t = ns.Totals("guild", guildKey)
  return t.net - t.paid
end
