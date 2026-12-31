-- everything behind the Selling page: finds the price to beat, posts it, and lists where every item is at
local _, ns = ...

-- the item in the panel, or nil: id (see ns.Mine), key, link, commodity, hand, max, qty, unit, duration, plus
--   own    = you're selling your own, not the guild's
--   state  = "searching", "ready", "confirm" (needs a second click) or "posting"
--   lowest = lowest price each on the auction house now. mine = it's your own
--   other  = lowest is for the same item with a different random bonus
--   less   = it usually goes for less than the lowest price, so that's the suggested one
--   from   = where the suggested price comes from when nobody is selling it
--   best, why, times = the suggested listing time, see ns.BestTime. picked = you chose one yourself
--   neutral = this is a neutral auction house
--   opened = Post waits a second from here, so a click can't catch a new item or price
--   stored, source = the price we had before asking, and where it's from
--   checking = still asking the auction house. before = the price before its answer
ns.sale = nil

-- "Sell all queued": { ids, done = { [id] = true }, listed, vendor = how many it left for a vendor }.
-- the game wants a real click for every single auction, so each item sits there until you hit Post. go ahead
-- and open something else halfway, the rest picks up again after it
ns.run = nil

local inFlight = nil -- the sale that's going up right now. the panel may show another one by then

function ns.PostingMine(key) return inFlight ~= nil and inFlight.own and inFlight.key == key end

local function Locate(id)
  local mine, found = ns.Mine(id), nil
  local key = mine and mine.key or id
  ns.EachBagItem(function(info, bag, slot, k)
    if found or k ~= key or info.isLocked then return end
    local location = ItemLocation:CreateFromBagAndSlot(bag, slot)
    if C_AuctionHouse.IsSellItemValid(location, false) then found = location end
  end)
  return found
end

-- the auction house's own Sell page shows the same item, so you can see what else is up there. DaylightUI's page
-- follows the game's. we still post from our panel
local onPage -- where the item we put there is
local follower
local function ShowOnPage(location)
  local house = AuctionHouseFrame
  if location and house and house:IsShown() then
    if not follower then
      -- hides just before the auction house does. if our item was still there by then, the game would close and open
      -- your bags in our name, and block what you use from them in combat. same for displayMode below
      follower = CreateFrame("Frame", nil, house)
      follower:SetScript("OnHide", function() ShowOnPage() end)
    end
    house:SetPostItem(location)
    house.displayMode = nil
    C_Item.UnlockItem(location) -- the page locks it, and Locate skips what's locked
    onPage = location
  elseif onPage then
    local shown = house.CommoditiesSellFrame:GetItem() or house.ItemSellFrame:GetItem()
    if shown == onPage then house:ClearPostItem() end -- else you put something there yourself
    onPage = nil
  end
end

local function ShowAgain()
  local sale = ns.sale
  if sale and sale.state ~= "posting" then ShowOnPage(Locate(sale.key)) end
end
-- the page takes nothing new while several of one item go up
ns.On("AUCTION_MULTISELL_UPDATE", function(done, all) if done == all then C_Timer.After(0, ShowAgain) end end)
-- you moved it. the page calls an empty slot an error
ns.On("BAG_UPDATE_DELAYED", function() if onPage and not C_Item.DoesItemExist(onPage) then ShowAgain() end end)

local function Suggest(sale)
  -- a price that's being posted or confirmed must stay what you clicked on
  if sale.edited or sale.state == "posting" or sale.state == "confirm" then return end
  local worth = ns.Worth(sale.link)
  local beat = sale.lowest or sale.checking and sale.stored
  sale.from, sale.less = nil, nil
  if beat then
    sale.unit = sale.mine and sale.lowest or ns.PostPrice(sale.link, beat, sale.neutral)
    sale.less = not sale.mine and sale.unit < ns.Beat(beat)
  elseif worth.usual or worth.real then
    sale.unit = worth.usual or worth.real
    sale.from = sale.unit == worth.now and not worth.usual and "last price" or "usual price"
  end
end

-- the deposit gives away which kind of auction house this is
local function FindHouse(sale, deposit)
  local neutral = ns.IsNeutralDeposit(deposit or ns.SaleDeposit(3), ns.BasePrice(sale.link), sale.qty, 24)
  if neutral ~= nil then sale.neutral = neutral end
end

local function SuggestTime(sale)
  if sale.qty < 1 or sale.qty > sale.max then return end
  local deposits = {}
  for i = 1, 3 do deposits[i] = ns.SaleDeposit(i) end
  FindHouse(sale, deposits[3])
  local ahead = 0 -- units on sale for less than yours
  for _, row in ipairs(sale.rows or {}) do if row.unit < sale.unit then ahead = ahead + row.qty end end
  sale.best, sale.why, sale.times = ns.BestTime(sale.key, sale.commodity, sale.neutral, deposits,
    sale.unit * sale.qty * (1 - ns.Cut(sale.neutral)), ahead + sale.qty)
  if not sale.picked then sale.duration = sale.best end
end

-- what you'd get after the cut, and the deposits it will likely lose first
local function Proceeds(sale)
  local lost = sale.times and sale.times[sale.duration].lost or 0
  return math.floor(sale.unit * sale.qty * (1 - ns.Cut(sale.neutral))), lost
end

local function VendorPaysMore(sale)
  local total, lost = Proceeds(sale)
  local vendor = ns.VendorPrice(sale.link) * sale.qty
  return sale.unit > 0 and vendor > 0 and vendor >= total - lost
end

-- the same by the last look at the auction house, or nil if that was over half an hour ago
local vendorPaysMore = {} -- [key] = { yes, t }. also "vendor" or "disenchant" for what you cancel to do that
function ns.NoteVendor(key, yes) vendorPaysMore[key] = { yes = yes, t = GetTime() } end
function ns.VendorPaysMore(key)
  local v = vendorPaysMore[key]
  if v and v.t > GetTime() - 1800 then return v.yes end
end

local Next

-- the price is as good as it gets. in the queue, go past what belongs at a vendor, unless you opened it
-- yourself or are setting your own price
local function Judge(sale)
  if sale.edited or sale.state ~= "ready" or sale.unit <= 0 then return end
  local yes = VendorPaysMore(sale)
  ns.NoteVendor(sale.key, yes)
  if yes and ns.run and sale.queued then
    ns.run.done[sale.id] = true
    ns.run.vendor = ns.run.vendor + 1
    Next()
  end
end

-- rows = what's on sale, nil if there was no answer. other = the cheapest one with a different random bonus,
-- better than nothing if there are no rows
local function Found(sale, rows, other)
  local lowest, mine = other and other.unit, other and other.mine
  sale.rows, sale.bait = rows, nil
  if rows and rows[1] then
    local real, bait = ns.RealPrice(sale.link, rows)
    sale.bait = bait
    lowest, mine = real and real.unit or ns.NormalPrice(sale.link), real and real.mine
  end
  sale.lowest, sale.mine, sale.other = lowest, mine, other ~= nil
  sale.fair = not other and lowest or nil
  sale.checking, sale.noAnswer = nil, nil
  if sale.state == "searching" then sale.state = "ready" end
  if sale.fair and not ns.IsWatched(sale.key) then
    ns.SawPrice(sale.key, sale.neutral, ns.VendorBait(sale.key, rows[1].unit) or lowest)
  end
  local before = sale.unit
  Suggest(sale)
  if before > 0 and sale.unit ~= before then
    sale.before, sale.opened = before, GetTime()
    C_Timer.After(1.1, ns.Changed)
  end
  if sale.state == "ready" then SuggestTime(sale) end
  Judge(sale)
  ns.Changed()
end

local function Search(sale, location)
  local id = C_Item.GetItemID(location)
  local class = select(12, C_Item.GetItemInfo(sale.link))
  local order = sale.commodity and Enum.AuctionHouseSortOrder.Price or Enum.AuctionHouseSortOrder.Buyout
  local sorts = { { sortOrder = order, reverseSort = false } }
  ns.WhenReady(function()
    if ns.sale ~= sale then return end
    if class == Enum.ItemClass.Weapon or class == Enum.ItemClass.Armor then
      -- without a level or bonus in the key, the answer has every version of it
      C_AuctionHouse.SendSellSearchQuery(C_AuctionHouse.MakeItemKey(id), sorts, false)
    else
      C_AuctionHouse.SendSearchQuery(C_AuctionHouse.GetItemKeyFromItem(location), sorts, false)
    end
  end)
  C_Timer.After(10, function()
    if ns.sale ~= sale or not sale.checking then return end
    if not sale.stored then Found(sale) end
    sale.checking, sale.noAnswer = nil, true
    Judge(sale)
    ns.Changed()
  end)
end

ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
  local rows = {}
  for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0 do
    local r = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
    if r then
      rows[#rows + 1] = { unit = r.unitPrice, qty = r.quantity, mine = r.containsOwnerItem, own = r.numOwnerItems }
    end
  end
  ns.NoteListings(tostring(itemID), rows)
  local sale = ns.sale
  if sale and sale.commodity and sale.itemID == itemID then Found(sale, rows) else ns.Changed() end
end)

ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
  local byKey, cheapest = {}, nil
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0 do
    local r = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    local key = r and (r.buyoutAmount or 0) > 0 and ns.ItemKey(r.itemLink)
    if key then
      local row = { unit = r.buyoutAmount, qty = r.quantity or 1, mine = r.containsOwnerItem }
      byKey[key] = byKey[key] or {}
      table.insert(byKey[key], row)
      if not cheapest or row.unit < cheapest.unit then cheapest = row end
    end
  end
  for key, rows in pairs(byKey) do ns.NoteListings(key, rows) end
  local sale = ns.sale
  if not sale or sale.commodity or sale.itemID ~= itemKey.itemID then ns.Changed() return end
  if byKey[sale.key] then Found(sale, byKey[sale.key]) else Found(sale, {}, cheapest) end
end)

local function OpenSale(id, location)
  local link, mine = C_Item.GetItemLink(location), ns.Mine(id)
  local max = C_AuctionHouse.GetAvailablePostCount(location) or 1
  local hand = ns.InHand(id)
  if mine then max = math.min(max, hand) end
  local sale = {
    id = id, key = mine and mine.key or id, own = mine ~= nil, link = link,
    icon = select(10, C_Item.GetItemInfo(link)), itemID = C_Item.GetItemID(location),
    commodity = C_AuctionHouse.GetItemCommodityStatus(location) == Enum.ItemCommodityStatus.Commodity,
    hand = hand, max = max, qty = math.max(1, math.min(hand, max)), unit = 0, duration = 3,
    state = "searching", checking = true,
  }
  ns.sale = sale
  -- start from the price we already have, and check it in the background
  FindHouse(sale)
  local price, age, from = ns.PriceNow(link, sale.neutral)
  if price then
    sale.stored, sale.source = price, ns.PriceFrom(from, age)
    sale.state = "ready"
    Suggest(sale)
    SuggestTime(sale)
  end
  Search(sale, location)
  ShowOnPage(location)
  ns.Changed()
end

function ns.StartSale(id)
  if not ns.AtAuctionHouse() then ns.Print("Open the auction house to list it.") return end
  if ns.OnHold(id) then ns.Print("That item is on hold. Tick it first.") return end
  local location = Locate(id)
  if not location then ns.Print("You can't list that right now.") return end
  local run = ns.run
  if run then
    if not tContains(run.ids, id) then table.insert(run.ids, id) end
    run.done[id] = nil
  end
  OpenSale(id, location)
end

-- something of your own, straight from your bags
function ns.AuctionMine(row)
  if not Locate(row.key) then ns.Print("You can't list that right now.") return end
  ns.AddMine(row)
  ns.StartSale(ns.MineID(row.key))
end

-- what "Sell all queued" would list
function ns.Queue()
  local ids = {}
  for _, row in ipairs(ns.SellList()) do
    local vendor = ns.VendorPaysMore(row.key) or ns.VendorOnly(row.link)
    if row.stage == "hand" and row.inBags > 0 and not row.hold and not vendor then
      table.insert(ids, ns.Relisting(row.id) and 1 or #ids + 1, row.id)
    end
  end
  return ids
end

-- on to the next queued item, or finish
function Next()
  local run = ns.run
  ns.sale = nil
  for _, id in ipairs(run and run.ids or {}) do
    local location = not run.done[id] and ns.InHand(id) > 0 and not ns.OnHold(id) and Locate(id)
    if location then
      OpenSale(id, location)
      -- a short pause, so a double click can't post an item you haven't seen
      ns.sale.opened, ns.sale.queued = GetTime(), true
      C_Timer.After(1.1, ns.Changed)
      return
    end
    run.done[id] = true
  end
  if run then
    ns.Print("Done: %d of %d items listed.", run.listed, #run.ids)
    if run.vendor > 0 then ns.Print("Left %d for a vendor, that pays more.", run.vendor) end
  end
  ns.run = nil
  ShowOnPage()
  ns.Changed()
end

function ns.SellAll()
  local ids = ns.AtAuctionHouse() and ns.Queue() or {}
  if #ids == 0 then return end
  ns.run = { ids = ids, done = {}, listed = 0, vendor = 0 }
  Next()
end

-- stop listing this item, if it's the one in the panel
function ns.DropSale(id)
  if not ns.sale or ns.sale.id ~= id then return end
  if ns.run then ns.SkipSale() else ns.CancelSale() end
end

function ns.SkipSale()
  if ns.run and ns.sale then ns.run.done[ns.sale.id] = true end
  Next()
end

-- which item of the queue the panel shows: 2 of 5, say
function ns.RunStep()
  local n = 1
  for _, id in ipairs(ns.run.ids) do if ns.run.done[id] and id ~= ns.sale.id then n = n + 1 end end
  return n, #ns.run.ids
end

function ns.CancelSale()
  ns.sale, ns.run = nil, nil
  ShowOnPage()
  ns.Changed()
end

-- what the seller typed or picked
function ns.EditSale(field, value)
  local sale = ns.sale
  if not sale or sale.state == "posting" or sale[field] == value then return end
  sale[field] = value
  if field == "unit" then sale.edited, sale.before = true, nil end
  if field == "duration" then sale.picked = true end
  if sale.state == "confirm" then sale.state, sale.confirm = "ready", nil end
  if sale.state == "ready" then SuggestTime(sale) end
  ns.Changed()
end

function ns.SaleDeposit(duration)
  local sale = ns.sale
  local location = sale and Locate(sale.key)
  if not location or sale.qty < 1 or sale.qty > sale.max then return 0 end
  if sale.commodity then return C_AuctionHouse.CalculateCommodityDeposit(sale.itemID, duration, sale.qty) or 0 end
  return C_AuctionHouse.CalculateItemDeposit(location, duration, sale.qty) or 0
end

-- way above what it normally goes for? then somebody probably bought out the cheap ones, and it won't sell
-- once those are back. returns the normal price
local function Spike(sale, worth)
  local normal = math.min(worth.normal or math.huge, sale.stored or math.huge)
  if sale.unit > normal * ns.db.settings.limits.high then return normal end
end

-- the one thing to say about it, worst first
local function Warning(sale, s, worth, location, normal)
  if inFlight then return inFlight == sale and "Posting..." or "Posting the last item..." end
  if sale.state == "confirm" then
    return "A big update is coming: unsold items come back early and you lose the deposit."
  end
  if not location then return "It's not in your bags any more." end
  if not s.valid then return ("You can list 1 to %d."):format(sale.max) end
  if GetMoney() < s.deposit then return "You don't have enough gold for the deposit." end
  if sale.failed then return "The last post wasn't confirmed. Check your auctions first." end
  if normal then
    return ("%d times the normal price of %s! If it doesn't sell, you lose the %s deposit."):format(
      sale.unit / normal, ns.Coins(normal), ns.Coins(s.deposit))
  end
  if s.low then return ("Far below the real price of %s each."):format(ns.Coins(s.low)) end
  if s.unsure then return "Far below the next listing. Could be bait, too little to go by." end
  local mats = sale.unit > 0 and ns.Materials(sale.link)
  if mats and mats.value > worth.vendor and mats.value * sale.qty >= s.total - s.lost then
    return ("Worth more disenchanted: about %s each."):format(ns.Coins(mats.value))
  end
  if VendorPaysMore(sale) then return ("A vendor pays more: %s each."):format(ns.Coins(worth.vendor)) end
  if sale.unit > 0 and worth.usual and sale.unit < worth.usual * 0.7 then
    return ("Well below the usual price of %s each."):format(ns.Coins(worth.usual))
  end
  if sale.qty > sale.hand then return ("%d of these are your own."):format(sale.qty - sale.hand) end
  if sale.unit <= 0 then return nil end
  return ns.OtherHouse(sale.key, sale.qty, sale.neutral, s.total - s.lost, s.lost, ns.BasePrice(sale.link))
end

-- what the panel shows: { deposit, total, lost, spike, low, unsure, warning, canPost }
function ns.SaleSummary()
  local sale = ns.sale
  local location, worth = Locate(sale.key), ns.Worth(sale.link)
  local fair = sale.fair or ns.NormalPrice(sale.link)
  if fair and worth.goes and not sale.neutral then fair = math.min(fair, worth.goes) end
  local normal = Spike(sale, worth)
  local ready = C_AuctionHouse.IsThrottledMessageSystemReady()
  local s = {
    valid = location ~= nil and sale.qty >= 1 and sale.qty <= sale.max,
    deposit = ns.SaleDeposit(sale.duration),
    spike = normal ~= nil,
    unsure = sale.bait == "unsure" and not sale.edited,
  }
  s.total, s.lost = Proceeds(sale)
  if ns.db.settings.ignoreBait and fair and sale.unit > 0 and sale.unit < fair * 0.5 then s.low = fair end
  s.warning = Warning(sale, s, worth, location, normal)
  if not s.warning and sale.unit > 0 and not ready then s.warning = "The auction house is busy, one moment..." end
  s.canPost = s.valid and sale.unit > 0 and GetMoney() >= s.deposit and ready and not inFlight
    and not (sale.opened and GetTime() < sale.opened + 1)
    and (sale.state == "ready" or sale.state == "confirm")
  return s
end

local function Failed(sale)
  if not sale or inFlight ~= sale then return end
  inFlight = nil
  sale.state, sale.failed = "ready", true
  if ns.run then ns.run.done[sale.id] = nil end
  if ns.sale ~= sale then ns.Print("%s wasn't confirmed. Check your auctions first.", ns.Label(sale.link)) end
  ShowAgain()
  ns.Changed()
end

local function Posting(sale)
  sale.state, sale.confirm, sale.failed = "posting", nil, nil
  inFlight = sale
  if ns.run then ns.run.done[sale.id] = true end
  sale.left = sale.commodity and 1 or sale.qty
  sale.try = (sale.try or 0) + 1
  local try = sale.try
  -- several of one item go up one by one, so only give up when nothing moves
  local function CheckLater()
    local before = sale.left
    C_Timer.After(10, function()
      if inFlight ~= sale or sale.try ~= try then return end
      if sale.left < before then CheckLater() else Failed(sale) end
    end)
  end
  CheckLater()
end

-- has to come from a real click, addons can't post on their own (probably for the best)
function ns.PostSale(sure)
  local sale = ns.sale
  local s = sale and ns.SaleSummary()
  if not s or not s.canPost then return end
  local confirming = sale.state == "confirm"
  if s.low and not sure and not confirming then
    local unit, qty = sale.unit, sale.qty
    local text = ("Post %d x %s at %s each?\nThe real price is about %s."):format(
      qty, ns.Label(sale.link), ns.Coins(unit), ns.Coins(s.low))
    ns.Ask(text, function()
      if ns.sale == sale and sale.unit == unit and sale.qty == qty then ns.PostSale(true) end
    end)
    return
  end
  local location = confirming and sale.confirm or Locate(sale.key)
  ns.NoticePost(location, sale.duration, sale.qty, sale.unit, sale.commodity)
  Posting(sale)
  local confirm = confirming and "Confirm" or ""
  local needsConfirm
  if sale.commodity then
    needsConfirm = C_AuctionHouse[confirm .. "PostCommodity"](location, sale.duration, sale.qty, sale.unit)
  else -- no bid, just the buyout
    needsConfirm = C_AuctionHouse[confirm .. "PostItem"](location, sale.duration, sale.qty, nil, sale.unit)
  end
  if needsConfirm and not confirming then
    sale.state, sale.confirm, inFlight = "confirm", location, nil
    if ns.run then ns.run.done[sale.id] = nil end
  else
    ShowOnPage() -- it's leaving your bags
  end
  ns.Changed()
end

-- the game's own "are you sure" window can't answer for us, so the panel does
ns.On("AUCTION_HOUSE_POST_WARNING", function()
  if not ns.sale or (ns.sale.state ~= "confirm" and ns.sale.state ~= "posting") then return end
  C_Timer.After(0, function() StaticPopup_Hide("AUCTION_HOUSE_POST_WARNING") end)
end)

ns.On("AUCTION_HOUSE_AUCTION_CREATED", function()
  local sale = inFlight
  if not sale then return end
  sale.left = sale.left - 1
  if sale.left > 0 then return end
  inFlight = nil
  ns.Print("Listed %d x %s at %s each.", sale.qty, ns.Label(sale.link), ns.Coins(sale.unit))
  if ns.run then ns.run.listed = ns.run.listed + 1 end
  if ns.sale == sale then Next() else ns.Changed() end
end)

ns.On("AUCTION_HOUSE_POST_ERROR", function() Failed(inFlight) end)
ns.On("AUCTION_MULTISELL_FAILURE", function() Failed(inFlight) end)

function ns.Untrack(row)
  if ns.sale and ns.sale.id == row.id then ns.CancelSale() end
  if row.mine then ns.DropMine(row.id) return end
  if ns.Untag(row.key, row.qty) > 0 then
    ns.Print("%d x %s untracked. It's still the guild's.", row.qty, ns.Label(row.link))
  end
end

-- the list on the Selling page. rows have
--   stage, text, key, link, name, qty, unit, total, fees = the deposits these units lost
--   id = see ns.Mine, and mine = true if it's yours, on the ones you can still do something with
--   donors = { { name (nil if unknown), qty } }, biggest first
--   strike = journal rows for ns.Strike, one for each batch in the row
--   t = when the sale went in the ledger, or pending = the gold is still on the way
--   inBags and hold while it's still to sell
--   auction (its ID), canCancel, left, ends, cheaper, advice, look and odds once it's listed
local STAGES = { "unsure", "hand", "ended", "listed", "soon", "booked", "paid" }

-- lost = see ns.LostDeposits
local function AddLot(row, lot, qty, guildKey, lost)
  row.fees = row.fees + ns.Share(lost[lot], qty, lot.hand + lot.listed)
  table.insert(row.strike, ns.LotRow(guildKey, lot))
  for _, d in ipairs(row.donors) do
    if d.name == lot.donor then d.qty = d.qty + qty return end
  end
  table.insert(row.donors, { name = lot.donor, qty = qty })
  table.sort(row.donors, function(a, b)
    if (a.name == nil) ~= (b.name == nil) then return b.name == nil end
    return a.qty > b.qty
  end)
end

local function InYourBank(link) return C_Item.GetItemCount(link, true) > C_Item.GetItemCount(link) end

local function HandText(row)
  local away = row.inBags == 0 and (InYourBank(row.link) and "in your bank" or "check mail")
  if row.hold then return ("On hold (%s)"):format(away or "tick to sell") end
  if ns.Relisting(row.id) then
    if away then return "2 of 3, Get from mail" end
    local instead = ns.VendorPaysMore(row.key)
    if instead == "disenchant" then return "3 of 3, DE it" end
    return instead and "3 of 3, Vendor it" or "3 of 3, Ready to post"
  end
  if away then return ("Not in bags (%s)"):format(away) end
  if row.inBags == row.qty then return "In your bags" end
  return ("%d of %d in your bags"):format(row.inBags, row.qty)
end

local function AddInHand(rows, guild, guildKey, lost)
  local done, bags = {}, ns.BagCounts()
  for _, first in ipairs(guild and guild.lots or {}) do
    local key = first.key
    local left = first.hand > 0 and not done[key] and ns.InHand(key) or 0
    if left > 0 then
      local row = { stage = "hand", id = key, key = key, link = first.link, name = first.name, qty = left, fees = 0,
        donors = {}, strike = {} }
      done[key], rows[#rows + 1] = true, row
      for _, lot in ipairs(ns.LotsInHand(key)) do
        local n = math.min(left, lot.hand)
        if n > 0 then
          left = left - n
          AddLot(row, lot, n, guildKey, lost)
        end
      end
    end
  end
  for _, mine in ipairs(ns.Character().mine) do
    local qty = ns.InHand(mine.id)
    if qty > 0 then
      rows[#rows + 1] = { stage = "hand", id = mine.id, key = mine.key, link = mine.link, name = mine.name, qty = qty,
        fees = ns.Share(mine.fees or 0, qty, mine.qty), mine = true }
    end
  end
  for _, row in ipairs(rows) do
    row.inBags = math.min(row.qty, bags[row.key] or 0)
    row.hold = ns.OnHold(row.id)
    row.text = HandText(row)
  end
end

local function AddAuctions(stages, lots, guildKey, lost)
  local function AfterCut(a, qty) return math.floor(a.unit * qty * (1 - ns.Cut(a.neutral))) end
  local function Add(a, id, qty)
    local stage, text, cheaper, look = ns.AuctionStage(a)
    local row = { stage = stage, text = text, id = id, key = a.key, link = a.link, name = a.name, qty = qty,
      unit = a.unit, total = AfterCut(a, qty), auction = a.id, canCancel = stage == "listed" and a.char == ns.Me(),
      left = ns.TimeLeft(a), ends = a.ends, cheaper = cheaper, look = look, pending = stage == "soon" }
    if stage == "listed" then row.odds, row.advice = ns.ListedAdvice(a, cheaper) end
    table.insert(stages[stage], row)
    return row
  end
  for _, a in ipairs(ns.db.auctions) do
    if a.unsure and a.char == ns.Me() then
      local qty = ns.Remaining(a)
      table.insert(stages.unsure, { stage = "unsure", text = "Listed (whose is it?)", key = a.key, link = a.link,
        name = a.name, qty = qty, auction = a.id, unit = a.unit, total = AfterCut(a, qty) })
    end
    local qty = 0
    for _, part in ipairs(a.parts) do qty = qty + part.left end
    if a.guild == guildKey and qty > 0 then
      local row = Add(a, a.key, qty)
      row.fees, row.donors, row.strike = 0, {}, {}
      for _, part in ipairs(a.parts) do
        if part.left > 0 then AddLot(row, lots[part.lot], part.left, guildKey, lost) end
      end
    end
    local yours, mine = ns.MineLeft(a), ns.Mine(ns.MineID(a.key))
    if yours > 0 then
      local row = Add(a, mine.id, yours)
      row.fees, row.mine = ns.Share(mine.fees or 0, yours, mine.qty), true
    end
  end
end

-- what you paid in covers the oldest sales first. paid sales stay for a week
local function AddSold(stages, guildKey, lost)
  local paid, sum = ns.Totals("guild", guildKey).paid, 0
  local function Row(stage, text, r)
    local row = { stage = stage, text = text, key = r.key, link = ns.RowLink(r), name = r.name, qty = r.qty,
      unit = r.gross / r.qty, total = r.net, t = r.t }
    table.insert(stages[stage], stage == "unsure" and #stages.unsure + 1 or 1, row) -- newest sale first
    return row
  end
  for _, r in ipairs(ns.db.journal) do
    if r.unsure and r.char == ns.Me() then Row("unsure", "Sold (whose was it?)", r).sale = r end
    if r.side == "guild" and r.guild == guildKey and not r.struck then
      sum = sum + (r.net or 0)
      local covered = sum <= paid
      if (r.type == "Sale" or r.type == "Vendored") and (not covered or r.t > time() - 7 * 86400) then
        local what = r.type == "Sale" and "Sold" or "Vendored"
        local row = Row(covered and "paid" or "booked", what .. (covered and " (guild paid)" or " (owed to guild)"), r)
        row.fees, row.donors, row.strike = lost[r], { { name = r.donor, qty = r.qty } }, { r }
      end
    end
  end
end

-- the rest of your bags, to pick your own from. the same kind of rows, with stage "bag"
function ns.OtherItems()
  local rows = ns.BagList()
  for _, row in ipairs(rows) do
    row.text = row.guilds and "From the guild bank?" or row.bound and "Soulbound" or "In your bags"
  end
  return rows
end

function ns.SellList()
  local guild, guildKey = ns.Guild()
  local lots, stages, lost = {}, {}, guild and ns.LostDeposits(guildKey) or {}
  for _, lot in ipairs(guild and guild.lots or {}) do lots[lot.id] = lot end
  for _, stage in ipairs(STAGES) do stages[stage] = {} end
  AddInHand(stages.hand, guild, guildKey, lost)
  AddAuctions(stages, lots, guildKey, lost)
  if guild then AddSold(stages, guildKey, lost) end

  local list = {}
  for _, stage in ipairs(STAGES) do
    for _, row in ipairs(stages[stage]) do list[#list + 1] = row end
  end
  return list
end

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind)
  if kind ~= Enum.PlayerInteractionType.Auctioneer then return end
  for _, row in ipairs(ns.SellList()) do
    if row.stage ~= "paid" and row.stage ~= "booked" then ns.AutoOpen("auctionHouse") break end
  end
  ns.Changed()
end)

-- anywhere else your listings don't matter
local function OpenToSell(place)
  for _, row in ipairs(ns.SellList()) do
    if row.stage == "hand" then ns.AutoOpen(place) return end
  end
end
ns.On("BANKFRAME_OPENED", function()
  if ns.db.settings.openOn.bank:find("^mybank") then ns.AutoOpen("bank") else OpenToSell("bank") end
end)
ns.On("MERCHANT_SHOW", function() OpenToSell("vendor") end)

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind)
  if kind ~= Enum.PlayerInteractionType.Auctioneer then return end
  ns.sale, ns.run, inFlight = nil, nil, nil
  ns.StopAsking()
  ns.Changed()
end)
