-- catches auctions going up (no matter which addon posted them) and reads your mail to see how it went
local _, ns = ...

local HOURS = { 2, 8, 24 }
local MONTH = 30 * 86400
local pending -- the post waiting for the server's OK

local function Posting(location, duration, qty, unit, isCommodity)
  if not location or not C_Item.DoesItemExist(location) then return end
  local link = C_Item.GetItemLink(location)
  local key = ns.ItemKey(link)
  if not key or not unit or unit <= 0 then return end
  local deposit = isCommodity and C_AuctionHouse.CalculateCommodityDeposit(C_Item.GetItemID(location), duration, qty)
    or not isCommodity and C_AuctionHouse.CalculateItemDeposit(location, duration, qty) or 0
  -- commodities go up as one auction. other items get one auction each
  local auctions = isCommodity and 1 or qty
  pending = {
    left = auctions, key = key, link = link, name = C_Item.GetItemInfo(link) or ns.ItemName(link),
    qty = isCommodity and qty or 1, unit = unit,
    deposit = math.floor(deposit / auctions + 0.5), duration = (HOURS[duration] or 24) * 3600,
  }
end

ns.NoticePost = Posting -- our own Sell button reports the item before it leaves the bags

local function PostedItem(location, duration, qty, bid, buyout)
  Posting(location, duration, qty, buyout or bid, false)
end
local function PostedCommodity(location, duration, qty, unit)
  Posting(location, duration, qty, unit, true)
end
hooksecurefunc(C_AuctionHouse, "PostItem", PostedItem)
hooksecurefunc(C_AuctionHouse, "ConfirmPostItem", PostedItem)
hooksecurefunc(C_AuctionHouse, "PostCommodity", PostedCommodity)
hooksecurefunc(C_AuctionHouse, "ConfirmPostCommodity", PostedCommodity)

ns.On("AUCTION_HOUSE_AUCTION_CREATED", function(id)
  if not pending then ns.AskOwned() return end -- posted in a way we didn't see
  local p = pending
  p.left = p.left - 1
  if p.left <= 0 then pending = nil end
  p.id = id
  p.lowest = ns.sale and ns.sale.key == p.key and ns.sale.lowest or nil
  ns.AddAuction(p)
end)
ns.On("AUCTION_HOUSE_POST_ERROR", function() pending = nil end)

-- compare with the game's own list of your auctions, which has every one of them
-- however it was posted. live = { [auction ID] = OwnedAuctionInfo }. returns true if it
-- has new ones to look at again in a few seconds: they may still be being booked
local firstSeen = {}
local pricesAreTotals = false -- does the list give a stack's price each, or for all of it?

local function AddMissed(info)
  local link = info.itemLink or select(2, C_Item.GetItemInfo(info.itemKey.itemID))
  local name = link and ns.ItemName(link)
  if not name then return end -- not loaded yet; the next look will have it
  local key, qty = ns.ItemKey(link), info.quantity or 1
  local price = info.buyoutAmount or info.bidAmount or 0
  local left = info.status ~= Enum.AuctionStatus.Sold and info.timeLeftSeconds
  local hours = not left and 24 or left <= 7200 and 2 or left <= 28800 and 8 or 24
  local posted = left and math.min(time(), time() - (hours * 3600 - left)) or time()

  -- whose is it? tagged items that left your bags are in it, unless they could just as
  -- well be waiting in your mail
  local guildMax, unsure = 0, nil
  local missing = ns.InHand(key) - (ns.BagCounts()[key] or 0)
  local guild = ns.Guild()
  for _, lot in ipairs(missing > 0 and guild.lots or {}) do
    if lot.key == key and lot.hand > 0 and posted > lot.t - 60 then
      guildMax = math.min(missing, qty)
      if lot.tries > 0 then unsure = true end
    end
  end
  if unsure then guildMax = 0 end

  ns.AddAuction({ id = info.auctionID, key = key, link = link, name = name, qty = qty,
    unit = pricesAreTotals and price / qty or price, deposit = math.floor(ns.VendorPrice(link) * qty * hours * 0.025),
    duration = hours * 3600, t = posted, guildMax = guildMax, guess = true, unsure = unsure })
  ns.Print(unsure and "Found an auction: %d x %s. Is it the guild's? Answer in To sell."
    or guildMax > 0 and "Found an auction: %d x %s. Added to the guild ledger."
    or "Found an auction: %d x %s. Added to your own ledger.", qty, ns.Label(link))
end

function ns.CompareOwned(live)
  local known, again = {}, false
  for _, r in ipairs(ns.db.journal) do if r.auction then known[r.auction] = true end end
  for _, a in ipairs(ns.db.auctions) do
    known[a.id] = true
    local info = live[a.id]
    if info and not a.guess and (info.quantity or 1) > 1 and info.buyoutAmount and info.status ~= Enum.AuctionStatus.Sold then
      pricesAreTotals = math.abs(info.buyoutAmount - a.unit * info.quantity) < math.abs(info.buyoutAmount - a.unit)
    end
  end
  for id, info in pairs(live) do
    if not known[id] then
      firstSeen[id] = firstSeen[id] or GetTime()
      if GetTime() - firstSeen[id] >= 4 then AddMissed(info) else again = true end
    end
  end
  return again
end

-- mail

local function Pattern(text)
  return "^" .. text:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%%%?s", "(.+)") .. "$"
end
local EXPIRED = Pattern(AUCTION_EXPIRED_MAIL_SUBJECT or "Auction expired: %s")
local SOLD = Pattern(AUCTION_SOLD_MAIL_SUBJECT or "Auction successful: %s")
local CANCELLED = Pattern(AUCTION_REMOVED_MAIL_SUBJECT or "Auction cancelled: %s")

-- returns a fingerprint, the expiry and a function that books the mail. for a sale
-- whose gold is still on the way: "pending", the amount and the sale. nil if the
-- mail isn't about an auction or hasn't finished loading; then the second result is true
-- if it's a sale all the same
local function ReadMail(index)
  local _, _, _, subject, _, _, daysLeft, attachments = GetInboxHeaderInfo(index)
  if not subject or not daysLeft then return end
  local expires = time() + daysLeft * 86400
  local arrived = math.min(time(), math.floor(expires - MONTH))

  -- the game knows a sale's details as soon as the mail is listed. nothing is opened
  local kind, name, _, bid, _, deposit, cut, _, _, _, count = GetInboxInvoiceInfo(index)
  if name == "" then name = nil end -- the item hasn't loaded yet
  name = name or kind == "seller" and subject:gsub("%s*%(%d+%)$", ""):match(SOLD) or nil
  if kind == "seller_temp_invoice" then
    return "pending", bid and bid + (deposit or 0) - (cut or 0) or 0,
      { name = name, bid = bid or 0, count = count }
  elseif kind == "seller" then
    if not name or not bid or bid <= 0 then return nil, true end
    local print = table.concat({ "sale", name, count or 0, bid, deposit or 0, cut or 0 }, "|")
    return print, expires, function()
      count = count and count > 0 and count or ns.UnitsSold(name, bid)
      ns.BookSale({ name = name, qty = count, gross = bid, cut = cut or 0, refund = deposit or 0, t = arrived })
      return bid - (cut or 0)
    end
  end

  if subject:match(SOLD) then return nil, true end
  local cancelled = subject:match(CANCELLED) and true or false
  if (cancelled or subject:match(EXPIRED)) and attachments and attachments > 0 then
    local itemName, qty = nil, 0
    for i = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
      local n, _, _, c = GetInboxItem(index, i)
      if n and n ~= "" then itemName, qty = n, qty + (c or 1) end
    end
    if not itemName then return end
    return "back|" .. subject, expires, function()
      ns.BookUnsold({ name = itemName, qty = qty, cancelled = cancelled, t = arrived })
    end
  end
end

-- mail has no ID, and the inbox is re-sent all the time. so remember how many
-- mails with the same contents and expiry were booked, and book only the extra
local looking, looks = false, 0
local unread = 0 -- sale mails whose details aren't there yet
local function ScanMail()
  local me = ns.Me()
  local waiting = 0
  local groups, order, onTheWay = {}, {}, {}
  local pending = { n = 0, money = 0, t = time() }
  for index = 1, GetInboxNumItems() or 0 do
    local print, expires, book = ReadMail(index)
    if not print and expires then waiting = waiting + 1 end
    if print == "pending" then
      pending.n, pending.money = pending.n + 1, pending.money + expires
      onTheWay[#onTheWay + 1] = book
    elseif print then
      print = me .. "|" .. print
      local entry
      for _, seen in ipairs(ns.db.seenMail) do
        if seen.print == print and math.abs(seen.expires - expires) <= 90 then entry = seen break end
      end
      -- taking the gold can shorten how long a mail stays. an empty mail we have
      -- booked the like of is that same one
      local emptied = print:find("|sale|", 1, true) and (select(5, GetInboxHeaderInfo(index)) or 0) == 0
      for _, seen in ipairs(not entry and emptied and ns.db.seenMail or {}) do
        if seen.print == print and seen.n > 0 and seen.expires > expires then book = nil end
      end
      if not entry and book then
        entry = { print = print, expires = math.floor(expires), n = 0 }
        table.insert(ns.db.seenMail, entry)
      end
      if entry then
        if not groups[entry] then groups[entry] = {} table.insert(order, entry) end
        table.insert(groups[entry], { book = book, expires = expires })
      end
    end
  end

  -- details can come a moment later. look again until they do
  if waiting > 0 and not looking and looks < 20 then
    looking, looks = true, looks + 1
    C_Timer.After(1, function() looking = false ScanMail() end)
  end
  if waiting < unread and #order == 0 then
    ns.Print("Missed the details of a sale mail. Check the ledger.")
  end
  unread = waiting

  -- oldest first, so the ledger reads in order
  table.sort(order, function(a, b) return a.expires < b.expires end)
  local sales, income = 0, 0
  for _, entry in ipairs(order) do
    local mails = groups[entry]
    for i = 1, #mails - entry.n do
      local got = mails[i].book()
      if got then sales, income = sales + 1, income + got end
    end
    entry.n = math.max(entry.n, #mails)
  end
  if sales > 0 then
    ns.Print("Booked %d %s, %s after the cut. You owe the guild %s.", sales, sales == 1 and "sale" or "sales",
      ns.Coins(income), ns.Coins(math.max(0, ns.OwedToGuild())))
  end

  ns.MarkOnTheWay(onTheWay)

  -- sold, but the gold comes in a later mail. shown only; booked when it arrives
  local before = ns.db.pending[me]
  ns.db.pending[me] = pending
  if pending.n > 0 and (not before or before.n ~= pending.n) then
    ns.Print("%d sold, %s on the way by mail.", pending.n, ns.Coins(pending.money))
  end
  if pending.n > 0 or (before and before.n > 0) then ns.Changed() end

  for i = #ns.db.seenMail, 1, -1 do
    if ns.db.seenMail[i].expires < time() - 86400 then table.remove(ns.db.seenMail, i) end
  end
end

-- take cancelled auctions that you're relisting out of the mail, one at a time
local taking = false
local function TakeRelists()
  taking = false
  for index = 1, GetInboxNumItems() or 0 do
    local subject = select(4, GetInboxHeaderInfo(index))
    for i = 1, subject and subject:match(CANCELLED) and ATTACHMENTS_MAX_RECEIVE or 0 do
      local link = GetInboxItemLink(index, i)
      if link and ns.Relisting(ns.ItemKey(link)) then
        TakeInboxItem(index, i)
        return
      end
    end
  end
end

-- runs at once: other addons may empty the mail on the very next frame
ns.On("MAIL_INBOX_UPDATE", function()
  looks = 0
  ScanMail()
  if not taking then
    taking = true
    C_Timer.After(0.5, TakeRelists)
  end
end)
-- and once more as gold or items are taken: the mail is still listed at that moment
for _, name in ipairs({ "TakeInboxMoney", "TakeInboxItem", "AutoLootMailItem" }) do
  if _G[name] then hooksecurefunc(name, ScanMail) end
end
