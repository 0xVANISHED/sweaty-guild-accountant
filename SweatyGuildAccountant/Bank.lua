-- keeps an eye on the guild bank: what's in there, what you grab, what you put back
local _, ns = ...

local SLOTS = 98
local BANKER = Enum.PlayerInteractionType.GuildBanker
local isOpen, ready = false, false
local bagBase, bankBase = {}, {} -- quantities already accounted for
local protectedBase = {}         -- the part of bankBase in the protected tabs
local expect = {}                -- [key] = units we asked the bank for
local queue = {}                 -- stacks waiting to be moved
local oneSided = {}              -- [key] = since when only one side has changed
local settlePending, queueRunning = false, false
local PATIENCE = 3               -- seconds the bags and the bank may be out of step

function ns.AtBank() return isOpen end
function ns.BankReady() return isOpen and ready end -- every tab has loaded
function ns.Taking() return queueRunning end

-- guild.protected[tab] = true for the tabs we never touch. picked in the settings,
-- and a tab that gets the name "reserve" is protected from the start
local function IsProtected(guild, tab)
  return guild and guild.protected and guild.protected[tab] or false
end

local function NoteTab(guild, tab, name)
  if not name or name == "" then return end
  guild.tabs = guild.tabs or {}
  if guild.tabs[tab] == name then return end
  guild.tabs[tab] = name
  if name:lower():match("^%s*(.-)%s*$") == "reserve" then
    guild.protected = guild.protected or {}
    guild.protected[tab] = true
  end
end

local function Tabs(fn)
  local guild = ns.Guild()
  for tab = 1, GetNumGuildBankTabs() or 0 do
    local name, _, viewable = GetGuildBankTabInfo(tab)
    if viewable then
      if guild then NoteTab(guild, tab, name) end
      fn(tab, name)
    end
  end
end

local function BankCounts()
  local all, protected = {}, {}
  for key, item in pairs(ns.ScanBank()) do all[key] = item.qty end
  for key, item in pairs(ns.ScanBank(true)) do
    protected[key] = item.qty
    all[key] = (all[key] or 0) + item.qty
  end
  return all, protected
end

function ns.ProtectTab(tab, on)
  local guild, sorting = ns.Guild(), ns.Sorting()
  if not guild then return end
  if on and sorting and sorting.tab == tab then ns.StopSort("That tab is protected now, so sorting stopped.") end
  guild.protected = guild.protected or {}
  guild.protected[tab] = on or nil
  if guild.flipped then guild.flipped[tab] = nil end
  if ready then protectedBase = select(2, BankCounts()) end
  ns.ForgetDonors()
  ns.Changed()
end

-- the tabs of this guild's bank as last seen: { { tab, name, protected } }
function ns.KnownTabs()
  local guild, list = ns.Guild(), {}
  for tab = 1, MAX_GUILDBANK_TABS or 8 do
    local name = guild and guild.tabs and guild.tabs[tab]
    if name then list[#list + 1] = { tab = tab, name = name, protected = IsProtected(guild, tab) } end
  end
  return list
end

-- guild.bank[tab] = { t, locked, items = { [slot] = { link, qty } } }: the bank as you last
-- saw it, to look at when you're somewhere else
local function LastSeen(tab)
  local guild = ns.Guild()
  return guild and guild.bank and guild.bank[tab]
end

-- when that was. nil if you're looking at the real thing, or never did
function ns.LastLook()
  local guild, oldest = ns.Guild(), nil
  if ns.BankReady() or not guild then return nil end
  for _, tab in pairs(guild.bank or {}) do oldest = math.min(oldest or tab.t, tab.t) end
  return oldest
end

-- fn(tab, name) for every tab: the real ones once they're loaded, before that the last look
local function EachTab(fn)
  if ns.BankReady() then return Tabs(fn) end
  local guild = ns.Guild()
  for tab = 1, MAX_GUILDBANK_TABS or 8 do
    if LastSeen(tab) then fn(tab, guild.tabs and guild.tabs[tab]) end
  end
end

-- icon, qty, locked, link of a slot, from the same place
function ns.BankSlot(tab, slot)
  if ns.BankReady() then
    local icon, qty, locked = GetGuildBankItemInfo(tab, slot)
    return icon, qty, locked, GetGuildBankItemLink(tab, slot)
  end
  local seen = LastSeen(tab)
  local item = seen and seen.items[slot]
  if item then return ns.Icon(item[1]), item[2], false, item[1] end
end

-- your rank can look at it, but not take anything out
local function IsLocked(tab)
  if ns.BankReady() then return select(5, GetGuildBankTabInfo(tab)) == 0 end
  local seen = LastSeen(tab)
  return seen and seen.locked or false
end

-- tabs start switched on, protected ones off. flipped are the ones you clicked. locked ones are always off
local function IsShown(guild, tab)
  if IsLocked(tab) then return false end
  return (guild and guild.flipped and guild.flipped[tab] or false) == IsProtected(guild, tab)
end

-- the tabs you can see, for the filter on the Guild bank page:
-- { { tab, name, protected, locked, shown } }. protected tabs are only ever shown to look at
function ns.BankTabs()
  local guild, list = ns.Guild(), {}
  EachTab(function(tab, name)
    list[#list + 1] = { tab = tab, name = name and name ~= "" and name or "Tab " .. tab,
      protected = IsProtected(guild, tab), locked = IsLocked(tab), shown = IsShown(guild, tab) }
  end)
  return list
end

function ns.ToggleTab(tab)
  local guild = ns.Guild()
  if not guild or IsLocked(tab) then return end
  guild.flipped = guild.flipped or {}
  guild.flipped[tab] = not guild.flipped[tab] or nil
  ns.Changed()
end

-- what can be sold: everything outside the protected tabs, grouped by item.
-- [key] = { key, link, qty, icon, stacks = {{tab, slot, qty}} }
-- with protected = true, only what is inside those. with shownOnly = true,
-- without the tabs filtered out on the Guild bank page
function ns.ScanBank(protected, shownOnly)
  local guild = ns.Guild()
  local items = {}
  EachTab(function(tab)
    if IsProtected(guild, tab) ~= (protected or false) or shownOnly and not IsShown(guild, tab) then return end
    for slot = 1, SLOTS do
      local icon, qty, locked, link = ns.BankSlot(tab, slot)
      local key = ns.ItemKey(link)
      if key then
        local item = items[key]
        if not item then
          item = { key = key, link = link, qty = 0, icon = icon, stacks = {} }
          items[key] = item
        end
        item.qty = item.qty + (qty or 1)
        if not locked then table.insert(item.stacks, { tab = tab, slot = slot, qty = qty or 1 }) end
      end
    end
  end)
  return items
end

function ns.BagCounts()
  local n, links = {}, {}
  ns.EachBagItem(function(info, _, _, key)
    n[key], links[key] = (n[key] or 0) + (info.stackCount or 1), info.hyperlink
  end)
  return n, links
end

-- a tab that's still loading looks empty too. so an empty one only counts once you've been
-- here for a bit, and not while the bank closes. until then we keep what we saw before
local SURE = 5 -- seconds after opening the bank
local openedAt = 0
local function Remember(closing)
  local guild = ns.Guild()
  if not guild or not ns.BankReady() then return end
  local old, bank = guild.bank or {}, {}
  Tabs(function(tab)
    local seen, loading = { t = time(), locked = IsLocked(tab), items = {} }, false
    for slot = 1, SLOTS do
      local icon, qty, _, link = ns.BankSlot(tab, slot)
      if link then seen.items[slot] = { link, qty or 1 } elseif icon then loading = true end
    end
    local wasEmpty = old[tab] and not next(old[tab].items)
    if not next(seen.items) and not wasEmpty and (closing or GetTime() - openedAt < SURE) then loading = true end
    if loading then bank[tab] = old[tab] else bank[tab] = seen end
  end)
  if next(bank) then guild.bank = bank end
end

local SettleSoon

-- compare bags and bank with the last known state. an item that left one and
-- arrived in the other was moved by you. if only one side changed for a few
-- seconds, it was something else (another member, food you ate): accept it
local function Settle(closing)
  -- a stack on its way to another slot isn't a withdrawal. sorting asks for this when it's done
  if not isOpen or not ready or ns.Sorting() then return end
  local bags, links = ns.BagCounts()
  local bank, protected = BankCounts()
  local keys = {}
  for _, t in ipairs({ bags, bank, bagBase, bankBase }) do for key in pairs(t) do keys[key] = true end end

  for key in pairs(keys) do
    local bagBefore, bankBefore = bagBase[key] or 0, bankBase[key] or 0
    local dBag, dBank = (bags[key] or 0) - bagBefore, (bank[key] or 0) - bankBefore
    local moved = 0
    if dBag > 0 and expect[key] then
      moved = math.min(dBag, expect[key])
      expect[key] = expect[key] > moved and expect[key] - moved or nil
      ns.AddLot(links[key], moved)
    elseif dBag > 0 and dBank < 0 then
      moved = math.min(dBag, -dBank)
      -- raid supplies taken from a protected tab are not for sale
      local supplies = math.min(moved, math.max(0, (protectedBase[key] or 0) - (protected[key] or 0)))
      local rest = moved - supplies
      if ns.db.settings.autoTag and rest > 0 then
        ns.AddLot(links[key], rest)
        ns.Print("%d x %s added to To sell.", rest, ns.Label(links[key]))
        rest = 0
      end
      ns.LogWithdrawal(links[key], rest)
      ns.LogWithdrawal(links[key], supplies, true)
    elseif dBag < 0 and dBank > 0 then
      moved = -math.min(-dBag, dBank)
      local n = ns.ReturnToBank(key, -moved)
      if n > 0 then ns.Print("%d put back in the guild bank.", n) end
      ns.ClearWithdrawal(key, -moved - n, true)
    end
    if moved ~= 0 then
      bagBase[key], bankBase[key] = bagBefore + moved, bankBefore - moved
      dBag, dBank = dBag - moved, dBank + moved
      protectedBase[key] = protected[key]
    end
    if dBag == 0 and dBank == 0 then
      oneSided[key] = nil
    elseif moved ~= 0 or not oneSided[key] then
      oneSided[key] = GetTime()
      C_Timer.After(PATIENCE + 0.2, SettleSoon)
    elseif GetTime() - oneSided[key] >= PATIENCE and not expect[key] then
      bagBase[key], bankBase[key], protectedBase[key] = bags[key] or 0, bank[key] or 0, protected[key]
      oneSided[key] = nil
    end
  end
  Remember(closing)
  ns.ResolveDonors()
  ns.Changed()
end

function SettleSoon()
  if settlePending or not isOpen then return end
  settlePending = true
  C_Timer.After(0.3, function()
    settlePending = false
    Settle()
  end)
end
ns.CheckBank = SettleSoon

local function RunQueue()
  if queueRunning then return end
  queueRunning = true
  local function Next()
    local move = table.remove(queue, 1)
    if not move or not isOpen then
      queueRunning = false
      wipe(queue)
      return
    end
    -- someone else may have moved it since we looked
    local _, qty, locked = GetGuildBankItemInfo(move.tab, move.slot)
    if ns.ItemKey(GetGuildBankItemLink(move.tab, move.slot)) == move.key and qty == move.qty and not locked then
      expect[move.key] = (expect[move.key] or 0) + move.qty
      AutoStoreGuildBankItem(move.tab, move.slot)
      C_Timer.After(0.6, function()
        if isOpen then QueryGuildBankTab(move.tab) QueryGuildBankLog(move.tab) end
      end)
      C_Timer.After(6, function()
        if expect[move.key] then
          expect[move.key] = nil
          ns.Print("%s didn't leave the bank. Bags full, or withdrawal limit?", ns.Label(move.link))
        end
      end)
    end
    C_Timer.After(0.8, Next)
  end
  Next()
end

-- take one stack, or every stack, and tag it for sale
function ns.TakeToSell(item, all)
  if item.protected then return end
  if not isOpen or not ready then ns.Print("Open the guild bank first.") return end
  if ns.Sorting() then ns.Print("Still sorting the bank. Try again in a moment.") return end
  local stacks = ns.ScanBank(false, true)[item.key]
  stacks = stacks and stacks.stacks or {}
  table.sort(stacks, function(a, b) return a.qty > b.qty end)
  if #queue > 0 or #stacks == 0 then return end
  local remaining = select(6, GetGuildBankTabInfo(stacks[1].tab))
  if remaining == 0 then ns.Print("No withdrawals left today for that tab.") return end
  for i = 1, all and #stacks or 1 do
    local s = stacks[i]
    table.insert(queue, { tab = s.tab, slot = s.slot, qty = s.qty, key = item.key, link = item.link })
  end
  RunQueue()
end

-- for items already in your bags
function ns.TagFromBags(link, qty)
  if not ns.Guild() then ns.Print("You're not in a guild.") return end
  local key = ns.ItemKey(link)
  local free = (ns.BagCounts()[key] or 0) - ns.InHand(key)
  qty = math.min(qty or free, free)
  if qty < 1 then ns.Print("No untracked %s in your bags.", ns.Label(link)) return end
  ns.AddLot(link, qty)
  ns.ClearWithdrawal(key, qty)
  ns.Print("%d x %s added to To sell.", qty, ns.Label(link))
end

-- the bank's log
-- the game only keeps the last lines of each tab's log, so every visit copies the
-- new ones into the books:
-- guild.log[tab]  = { { t, kind, name, key, link, qty, from, to } }, oldest first
-- guild.moneyLog  = { { t, kind, name, amount } }, oldest first
-- guild.tabs[tab] = the tab's name
-- the log gives whole hours ("3 hours ago"), so t can be up to an hour late
local HOUR, DAY = 3600, 86400
local MONEY_LOG = (MAX_GUILDBANK_TABS or 8) + 1

local function Same(old, new)
  for _, field in ipairs({ "kind", "qty", "from", "to", "amount" }) do
    if old[field] ~= new[field] then return false end
  end
  -- names and items can still be loading
  if old.name and new.name and old.name ~= new.name or old.key and new.key and old.key ~= new.key then return false end
  -- months count as 30 days here, so old lines are less exact
  return math.abs(old.t - new.t) <= (time() - new.t > 25 * DAY and 4 * DAY or 2 * HOUR)
end

-- add the lines of the game's log that we don't have yet: the end of what we
-- saved has to match the start of what the game shows now
local function Merge(saved, lines)
  local n = #lines
  if n > 1 and lines[1].t > lines[n].t then
    for i = 1, math.floor(n / 2) do lines[i], lines[n + 1 - i] = lines[n + 1 - i], lines[i] end
  end
  local overlap = 0
  for k = math.min(n, #saved), 1, -1 do
    local match = true
    for i = 1, k do
      if not Same(saved[#saved - k + i], lines[i]) then match = false break end
    end
    if match then overlap = k break end
  end
  local start = #saved - overlap
  for i, line in ipairs(lines) do
    local old = saved[start + i]
    if old then
      old.name, old.key, old.link = old.name or line.name, old.key or line.key, old.link or line.link
      old.t = math.min(old.t, line.t)
    else
      saved[start + i] = line
    end
  end
  for i = #saved - 1, math.max(1, start), -1 do saved[i].t = math.min(saved[i].t, saved[i + 1].t) end
end

local function Ago(year, month, day, hour)
  return time() - ((year or 0) * 365 + (month or 0) * 30 + (day or 0)) * DAY - (hour or 0) * HOUR
end

local donorCache
function ns.ForgetDonors() donorCache = nil end

local function ReadLog()
  local guild = ns.Guild()
  if not guild or not isOpen then return end
  guild.log, guild.moneyLog = guild.log or {}, guild.moneyLog or {}
  Tabs(function(tab)
    local lines = {}
    for i = 1, GetNumGuildBankTransactions(tab) or 0 do
      local kind, name, link, qty, from, to, year, month, day, hour = GetGuildBankTransaction(tab, i)
      if kind then
        lines[#lines + 1] = { t = Ago(year, month, day, hour), kind = kind, name = name, key = ns.ItemKey(link), link = link,
          qty = qty, from = from, to = to }
      end
    end
    guild.log[tab] = guild.log[tab] or {}
    Merge(guild.log[tab], lines)
  end)
  local lines = {}
  for i = 1, GetNumGuildBankMoneyTransactions() or 0 do
    local kind, name, amount, year, month, day, hour = GetGuildBankMoneyTransaction(i)
    if kind then lines[#lines + 1] = { t = Ago(year, month, day, hour), kind = kind, name = name, amount = amount } end
  end
  Merge(guild.moneyLog, lines)
  donorCache = nil
  ns.ResolveDonors()
  ns.Changed()
end

-- replay the saved log to work out whose items are in the bank. what went in last
-- is taken to leave first. putting back what you took yourself makes you no donor:
-- it goes back under the name it had.
-- returns [key] = { { name, qty, t } }, newest last, and every withdrawal with whose
-- items they were: { { name, key, qty, t, donor } }
local function Replay(guild)
  local rows = {}
  for tab, log in pairs(guild.log or {}) do
    if not IsProtected(guild, tab) then
      for i, r in ipairs(log) do
        if r.key and (r.kind == "deposit" or r.kind == "withdraw") then rows[#rows + 1] = { r = r, tab = tab, i = i } end
      end
    end
  end
  table.sort(rows, function(a, b)
    if a.r.t ~= b.r.t then return a.r.t < b.r.t end
    if a.tab ~= b.tab then return a.tab < b.tab end
    return a.i < b.i
  end)
  local inBank, taken, withdrawals = {}, {}, {}
  -- move up to n units from the end of one pile to another. returns what's left of n
  local function Move(from, to, n)
    while n > 0 and #from > 0 do
      local top = from[#from]
      local part = math.min(n, top.qty)
      to[#to + 1] = { name = top.name, qty = part, t = top.t }
      top.qty, n = top.qty - part, n - part
      if top.qty == 0 then from[#from] = nil end
    end
    return n
  end
  for _, row in ipairs(rows) do
    local r = row.r
    local who = r.name or ""
    inBank[r.key] = inBank[r.key] or {}
    taken[who] = taken[who] or {}
    taken[who][r.key] = taken[who][r.key] or {}
    local bank, hand, qty = inBank[r.key], taken[who][r.key], math.max(1, r.qty or 1)
    if r.kind == "withdraw" then
      local first = #hand + 1
      local left = Move(bank, hand, qty)
      if left > 0 then hand[#hand + 1] = { qty = left, t = r.t } end -- from before the log
      local best, given = nil, {}
      for i = first, #hand do
        local name = hand[i].name or false
        given[name] = (given[name] or 0) + hand[i].qty
        if best == nil or given[name] > given[best] then best = name end
      end
      withdrawals[#withdrawals + 1] = { name = r.name, key = r.key, qty = qty, t = r.t, donor = best or nil }
    else
      local left = Move(hand, bank, qty)
      if left > 0 then bank[#bank + 1] = { name = r.name, qty = left, t = r.t } end
    end
  end
  return inBank, withdrawals
end

local function Cache(guild)
  if not donorCache or donorCache.guild ~= guild then
    donorCache = { guild = guild }
    donorCache.items, donorCache.withdrawals = Replay(guild)
  end
  return donorCache
end

-- who gave the items that were taken out in this batch, by its own lines in the log.
-- claim = { key, qty, t }. used marks lines that belong to another batch. returns
-- found, donor (nil when they went in before the oldest line)
local function FromLog(withdrawals, claim, used, orEarlier)
  local need, donor, most = claim.qty, nil, 0
  local found, earlier = false, nil
  for _, w in ipairs(withdrawals) do
    if not used[w] and w.key == claim.key and need > 0 and ns.IsMe(w.name) then
      -- the log's times are only good to the hour
      if w.t >= claim.t - 600 and w.t <= claim.t + HOUR + 600 then
        used[w], found = true, true
        local n = math.min(need, w.qty)
        if n > most then donor, most = w.donor, n end
        need = need - n
      elseif w.t < claim.t then
        earlier = w
      end
    end
  end
  if not found and orEarlier and earlier then -- tagged later, from your bags
    used[earlier] = true
    return true, earlier.donor
  end
  return found, donor
end

-- fill in, or put right, the donor of everything you took out. the log line of a
-- withdrawal often comes in after the item, so this runs after every look at the log
function ns.ResolveDonors()
  local guild, guildKey = ns.Guild()
  if not guild then return end
  local withdrawals, used = Cache(guild).withdrawals, {}
  local lots = {}
  for _, list in ipairs({ guild.lots, guild.struck or {} }) do
    for _, lot in ipairs(list) do lots[#lots + 1] = lot end
  end
  table.sort(lots, function(a, b) return a.id < b.id end)
  for _, lot in ipairs(lots) do
    lot.maker = lot.maker or ns.Maker(lot.link)
    if lot.char == ns.Me() and not lot.donorSet then
      local found, donor = FromLog(withdrawals, { key = lot.key, qty = lot.taken, t = lot.t }, used, true)
      if found then ns.SetDonor(lot, donor) end
    end
  end
  used = {}
  for _, r in ipairs(ns.db.journal) do
    if r.type == "Withdrawn" and r.guild == guildKey and r.char == ns.Me() then
      local found, donor = FromLog(withdrawals, r, used)
      if found then r.donor = donor end
    end
  end
end

-- crafted items carry their maker's ID. returns the name if the game knows it
function ns.Maker(link)
  local id = link and link:match("Player%-%d+%-%x+")
  if not id then return nil end
  for i = 1, GetNumGuildMembers() or 0 do
    if select(17, GetGuildRosterInfo(i)) == id then return (GetGuildRosterInfo(i)) end
  end
  local name = select(6, GetPlayerInfoByGUID(id))
  return name and name ~= "" and name or nil
end

-- who most likely gave the qty units of this item that are in the bank now.
-- returns { { name, qty, t } }, latest first; units nobody is known for have no name
function ns.Donors(key, qty)
  local guild = ns.Guild()
  if not guild then return {} end
  local list, byName, unknown = {}, {}, qty
  local pile = Cache(guild).items[key]
  for i = #(pile or {}), 1, -1 do
    local part = pile[i]
    local n = math.min(unknown, part.qty)
    if n > 0 and part.name then
      local entry = byName[part.name]
      if not entry then
        entry = { name = part.name, qty = 0, t = part.t }
        byName[part.name] = entry
        list[#list + 1] = entry
      end
      entry.qty = entry.qty + n
      unknown = unknown - n
    elseif n > 0 then
      break -- this and everything below it is a guess
    end
  end
  if unknown > 0 or #list == 0 then list[#list + 1] = { qty = unknown } end
  return list
end

-- one name for a stack taken out: whoever gave most of it, or nil
function ns.MainDonor(key, qty)
  local best
  for _, d in ipairs(ns.Donors(key, qty)) do if not best or d.qty > best.qty then best = d end end
  return best and best.name
end

-- ask for the logs again now and then, so a long visit can't push lines out unseen
local visit = 0
local function AskForLogs(this)
  if not isOpen or this ~= visit then return end
  Tabs(function(tab) QueryGuildBankLog(tab) end)
  QueryGuildBankLog(MONEY_LOG)
  C_Timer.After(30, function() AskForLogs(this) end)
end

local function SetBaseline()
  if not isOpen then return end
  ready = true
  bagBase = ns.BagCounts()
  bankBase, protectedBase = BankCounts()
  Remember()
  C_Timer.After(SURE, SettleSoon) -- for the tabs that really are empty
  ns.Changed()
end

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind)
  if kind ~= BANKER or not ns.Guild() then return end
  isOpen, ready, openedAt = true, false, GetTime()
  wipe(expect)
  wipe(oneSided)
  local current = GetCurrentGuildBankTab()
  Tabs(function(tab)
    if tab ~= current then QueryGuildBankTab(tab) end
  end)
  QueryGuildBankTab(current)
  visit = visit + 1
  AskForLogs(visit)
  C_GuildInfo.GuildRoster()
  C_Timer.After(1.5, SetBaseline) -- tabs arrive one by one
  ns.ShowTab("bank")
end)

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind)
  if kind ~= BANKER then return end
  ns.StopSort("The bank closed, so sorting stopped.")
  Settle(true)
  isOpen, ready = false, false
  ns.Changed()
end)

ns.On("GUILDBANKBAGSLOTS_CHANGED", SettleSoon)
ns.On("BAG_UPDATE_DELAYED", SettleSoon)
ns.On("GUILDBANKLOG_UPDATE", ReadLog)

-- put what the guild is owed into the bank. booked once the gold has left you
local paying
function ns.PayGuild()
  local amount = ns.OwedToGuild()
  if not isOpen then ns.Print("Open the guild bank first.") return end
  if amount <= 0 then ns.Print("Nothing owed.") return end
  if GetMoney() < amount then ns.Print("You owe %s but only have %s on you.", ns.Coins(amount), ns.Coins(GetMoney())) return end
  if paying then return end
  paying = { amount = amount, before = GetMoney() }
  DepositGuildBankMoney(amount)
  C_Timer.After(5, function()
    if paying then
      paying = nil
      ns.Print("The deposit didn't go through. Nothing was recorded.")
    end
  end)
end

ns.On("PLAYER_MONEY", function()
  if paying and GetMoney() == paying.before - paying.amount then
    local amount = paying.amount
    paying = nil
    ns.RecordPayment(amount)
  end
end)
