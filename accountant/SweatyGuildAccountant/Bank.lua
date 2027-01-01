-- keeps an eye on the guild bank: what's in there, what you grab, what you put back
local _, ns = ...

ns.ROWS, ns.COLUMNS = 7, 14 -- of a bank tab. slots count down a column first, then on to the next one
ns.SLOTS = ns.ROWS * ns.COLUMNS
local TABS = MAX_GUILDBANK_TABS or 8
local HOUR, DAY = 3600, 86400

local BANKER = Enum.PlayerInteractionType.GuildBanker
local isOpen, ready = false, false
local bagBase, bankBase = {}, {} -- quantities already accounted for
local protectedBase = {} -- the part of bankBase in protected tabs and reserved squares
local expect = {} -- [key] = units we asked the bank for

function ns.AtBank() return isOpen end
function ns.BankReady() return isOpen and ready end -- every tab has loaded

-- guild.protected[tab] = true for the tabs we never touch. picked in the settings, and a tab that gets the name
-- "reserve" is protected from the start
local function IsProtected(guild, tab) return guild and guild.protected[tab] or false end

-- guild.paint[tab] = { [slot] = name }, painted on the Sort bank page: a kind of item that goes there first when
-- sorting, or this for what the guild keeps: never sold, never sorted. a protected tab doesn't need any
ns.RESERVED = "Reserved"
local function Paint(guild, tab) return guild and not IsProtected(guild, tab) and guild.paint[tab] or {} end
function ns.Paint(tab) return Paint(ns.Guild(), tab) end

-- guild.strays[tab][slot] = { key, qty }: what was in a square when you reserved it. that's like any other item, so
-- it can be sold and sorting moves it out. is there more of it now? then somebody added to it, and it stays
local function IsStray(guild, tab, slot, key, qty)
  local was = guild and guild.strays[tab] and guild.strays[tab][slot]
  return was and was[1] == key and (qty or 1) <= was[2] or false
end

-- does the guild keep what's in this slot?
local function IsKept(guild, tab, slot, key, qty)
  return Paint(guild, tab)[slot] == ns.RESERVED and not IsStray(guild, tab, slot, key, qty)
end
function ns.IsKept(...) return IsKept(ns.Guild(), ...) end

-- a stray that's gone is forgotten, so whatever goes in that slot next is there on purpose
function ns.CheckStrays(tab)
  local guild = ns.Guild()
  local strays = guild and guild.strays[tab] or {}
  for slot, was in pairs(strays) do
    local icon, qty, _, link = ns.BankSlot(tab, slot)
    if not icon or link and not IsStray(guild, tab, slot, ns.ItemKey(link), qty) then strays[slot] = nil
    elseif link then was[2] = qty or 1 end
  end
end

local function NoteTab(guild, tab, name)
  if not name or name == "" or guild.tabs[tab] == name then return end
  guild.tabs[tab] = name
  if name:lower():match("^%s*(.-)%s*$") == "reserve" then guild.protected[tab] = true end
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

-- of this guild, or another one of yours
function ns.ProtectTab(tab, on, guildKey)
  local guild, sorting = guildKey and ns.db.guilds[guildKey] or ns.Guild(), ns.Sorting()
  if not guild then return end
  if on and sorting and sorting.tab == tab and guild == ns.Guild() then
    ns.StopSort("That tab is protected now, so sorting stopped.")
  end
  guild.protected[tab] = on or nil
  if ready then protectedBase = select(2, BankCounts()) end
  ns.ForgetDonors()
  ns.Changed()
end

local steps = {} -- [tab] = { { paint, strays } }, from before each thing you painted

local function Repaint(guild, tab, paint, strays)
  guild.paint[tab], guild.strays[tab] = paint, strays
  if ready then protectedBase = select(2, BankCounts()) end
  ns.Changed()
end

-- replace all the paint in a tab, true if that worked. same = still the same stroke or drag as last time, so one
-- undo takes back all of it
function ns.SetPaint(tab, paint, same)
  local guild = ns.Guild()
  if not guild or ns.Sorting() or IsProtected(guild, tab) then return end
  steps[tab] = steps[tab] or {}
  local last = steps[tab][#steps[tab]]
  local was = same and last or { paint = CopyTable(Paint(guild, tab)), strays = CopyTable(guild.strays[tab] or {}) }
  local strays = {}
  for slot, name in pairs(paint) do
    if name == ns.RESERVED and was.paint[slot] == name then
      strays[slot] = was.strays[slot]
    elseif name == ns.RESERVED then
      local icon, qty, _, link = ns.BankSlot(tab, slot)
      if icon and not link then return end -- still loading
      strays[slot] = link and { ns.ItemKey(link), qty or 1 } or nil
    end
  end
  if was ~= last then table.insert(steps[tab], was) end
  Repaint(guild, tab, paint, strays)
  return true
end

-- name = a kind of item or ns.RESERVED, nil takes the paint off
function ns.PaintSlot(tab, slot, name, same)
  local paint = CopyTable(ns.Paint(tab))
  paint[slot] = name
  return ns.SetPaint(tab, paint, same)
end

function ns.CanUndo(tab) return steps[tab] ~= nil and #steps[tab] > 0 end

function ns.UndoPaint(tab)
  local guild = ns.Guild()
  if not guild or ns.Sorting() or IsProtected(guild, tab) or not ns.CanUndo(tab) then return end
  local was = table.remove(steps[tab])
  Repaint(guild, tab, was.paint, was.strays)
end

-- sorting moves things around, so what was in a square back then says nothing any more
function ns.ForgetSteps(tab) steps[tab] = nil end

-- the tabs of a guild's bank as last seen: { { tab, name, protected } }
function ns.KnownTabs(guildKey)
  local guild, list = guildKey and ns.db.guilds[guildKey] or ns.Guild(), {}
  for tab = 1, TABS do
    local name = guild and guild.tabs[tab]
    if name then list[#list + 1] = { tab = tab, name = name, protected = IsProtected(guild, tab) } end
  end
  return list
end

local function HasBank()
  local guild = ns.Guild()
  return guild ~= nil and (next(guild.tabs) ~= nil or (GetNumGuildBankTabs() or 0) > 0)
end

-- the window opens by itself where you ticked it in the settings, on the page and filter you picked there, but never
-- without a guild bank. true if it did
function ns.AutoOpen(place)
  if not ns.db.settings.autoOpen[place] or not HasBank() then return false end
  ns.OpenOn(place)
  C_Timer.After(0, ns.ToFront) -- the game's window and your bags open at the same time, and they'd cover it
  return true
end

-- guild.bank[tab] = { t, locked, items = { [slot] = { link, qty } }, since = { [key] = t } }: the bank as you last saw
-- it, to look at when you're somewhere else. since = from which look on an item was always there
local function LastSeen(tab)
  local guild = ns.Guild()
  return guild and guild.bank[tab]
end

-- when that was. nil if you're looking at the real thing, or never did
function ns.LastLook()
  local guild, oldest = ns.Guild(), nil
  if ns.BankReady() or not guild then return nil end
  for _, tab in pairs(guild.bank) do oldest = math.min(oldest or tab.t, tab.t) end
  return oldest
end

-- the real tabs once they're loaded, before that the last look
local function EachTab(fn)
  if ns.BankReady() then return Tabs(fn) end
  local guild = ns.Guild()
  for tab = 1, TABS do
    if LastSeen(tab) then fn(tab, guild.tabs[tab]) end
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

-- the tabs you can see: { { tab, name, protected, locked } }. protected and locked ones are only to look at
function ns.BankTabs()
  local guild, list = ns.Guild(), {}
  EachTab(function(tab, name)
    list[#list + 1] = { tab = tab, name = name and name ~= "" and name or "Tab " .. tab,
      protected = IsProtected(guild, tab), locked = IsLocked(tab) }
  end)
  return list
end

local function AddSlot(items, key, tab, slot)
  local icon, qty, locked, link = ns.BankSlot(tab, slot)
  local item = items[key]
  if not item then
    item = { key = key, link = link, qty = 0, icon = icon, stacks = {}, tabs = {}, made = {} }
    items[key] = item
  end
  item.qty, item.tabs[tab] = item.qty + (qty or 1), (item.tabs[tab] or 0) + (qty or 1)
  local maker = ns.Maker(link)
  if maker then item.made[maker] = (item.made[maker] or 0) + (qty or 1) end
  if not locked then table.insert(item.stacks, { tab = tab, slot = slot, qty = qty or 1 }) end
end

-- what can be sold: everything outside the protected tabs and reserved squares, or with protected = true only what is
-- inside those. view = what the Guild bank page shows, a tab or "All". there, locked tabs count as protected
-- [key] = { key, link, qty, icon, stacks = { { tab, slot, qty } }, tabs = { [tab] = qty },
--   made = { [guild member] = qty } }
function ns.ScanBank(protected, view)
  local guild = ns.Guild()
  protected = protected or false
  local items = {}
  EachTab(function(tab)
    if view and view ~= "All" and view ~= tab then return end
    local whole = IsProtected(guild, tab) or view ~= nil and IsLocked(tab)
    if whole ~= protected and (whole or not next(Paint(guild, tab))) then return end
    for slot = 1, ns.SLOTS do
      local _, qty, _, link = ns.BankSlot(tab, slot)
      local key = ns.ItemKey(link)
      if key and (whole or IsKept(guild, tab, slot, key, qty)) == protected then AddSlot(items, key, tab, slot) end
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

-- up to 1.0.6 a look didn't say since when
local function SeenSince(look)
  if look and look.since then return look.since end
  local since = {}
  for _, item in pairs(look and look.items or {}) do since[ns.ItemKey(item[1]) or ""] = look.t end
  return since
end

-- { guild, t = when you came, was = the last look at every tab before that, whole = all of those have loaded and there
-- are no new ones, took = { [item ID] = units you took since }, checked = see NoteGone }
local visit

-- a tab that's still loading looks empty too. so an empty one only counts once you've been here for a bit, and not
-- while the bank closes. until then we keep what we saw before
local SURE = 5 -- seconds after opening the bank
local openedAt = 0
local function Remember(closing)
  local guild = ns.Guild()
  if not guild or not ns.BankReady() then return end
  local old, bank, whole = guild.bank, {}, true
  Tabs(function(tab)
    local seen, loading = { t = time(), locked = IsLocked(tab), items = {}, since = {} }, false
    local since = SeenSince(old[tab])
    for slot = 1, ns.SLOTS do
      local icon, qty, _, link = ns.BankSlot(tab, slot)
      if link then
        local key = ns.ItemKey(link) or ""
        seen.items[slot], seen.since[key] = { link, qty or 1 }, since[key] or seen.t
      elseif icon then
        loading = true
      end
    end
    local wasEmpty = old[tab] and not next(old[tab].items)
    if not next(seen.items) and not wasEmpty and (closing or GetTime() - openedAt < SURE) then loading = true end
    if loading then bank[tab] = old[tab] else bank[tab] = seen end
    whole = whole and not loading and visit.was[tab] ~= nil
    if not loading then ns.CheckStrays(tab) end
  end)
  if next(bank) then guild.bank = bank end
  visit.whole = whole
end

local PATIENCE = 3 -- seconds the bags and the bank may be out of step
local oneSided = {} -- [key] = since when only one side has changed
local closedAt = 0

local function ID(key) return (key or ""):match("^%d*") end

-- what was in the bank last time, isn't now, and has no line in the log, which only goes back 25 of them. it goes in
-- guild.gone = { { t = when you came, since = your last look, key, link, qty } }, again with every new look at the log,
-- because a line can come in late. where the times are too rough to tell, it's not in there
local LATE = 10 -- seconds the last log can take after the bank closed
local function NoteGone(fromLog)
  local guild = ns.Guild()
  if not visit or visit.guild ~= guild or not visit.whole or next(oneSided) then return end
  if not isOpen and GetTime() - closedAt > LATE then return end
  local gone, items, since = {}, {}, visit.t
  local function Count(id, n) gone[id] = (gone[id] or 0) + n end
  for tab, look in pairs(visit.was) do
    if not guild.bank[tab] then return end
    since = math.min(since, look.t)
    for _, item in pairs(look.items) do
      local id = ID(ns.ItemKey(item[1]))
      items[id] = item[1]
      Count(id, item[2])
    end
    for _, item in pairs(guild.bank[tab].items) do Count(ID(ns.ItemKey(item[1])), -item[2]) end
    for _, r in ipairs(ns.Lines(guild.log[tab] or {})) do -- the real time is up to an hour before r.t
      local now = r.t > visit.t
      local out = r.kind == "withdraw" or r.kind == "move" and not visit.was[r.to] -- to a tab you can't see
      if out and r.t > look.t and not (now and ns.IsMe(r.name)) then
        if not r.key then return end -- still loading
        Count(ID(r.key), -(r.qty or 1))
      elseif r.kind == "deposit" and r.key and r.t - HOUR > look.t and not now then
        Count(ID(r.key), r.qty or 1)
      end
    end
  end
  visit.checked = fromLog
  for i = #guild.gone, 1, -1 do if guild.gone[i].t == visit.t then table.remove(guild.gone, i) end end
  for id, link in pairs(items) do
    local qty = gone[id] - (visit.took[id] or 0)
    if qty > 0 then
      table.insert(guild.gone, { t = visit.t, since = since, key = ns.ItemKey(link), link = link, qty = qty })
    end
  end
end

-- the last thing you took can reach your bags just after the bank closed
local function Watching() return ready and (isOpen or GetTime() - closedAt < PATIENCE) end

-- units of an item went from the bank to your bags. supplies = how many of those are from a protected tab or a
-- reserved square: not for sale
local function TookOut(link, qty, supplies)
  local rest = qty - supplies
  if ns.GuildSettings().autoTag and rest > 0 then
    ns.AddLot(link, rest)
    ns.Print("%d x %s added to To sell.", rest, ns.Label(link))
    rest = 0
  end
  ns.LogWithdrawal(link, rest)
  ns.LogWithdrawal(link, supplies, true)
end

-- some to sell and some not? then what you took last goes back first. supplies = how many went in a protected tab or a
-- reserved square: those are the ones that weren't for sale
local function PutBack(key, qty, supplies)
  local notForSale = supplies > 0 and supplies or ns.LastOut(key) == "Withdrawn" and qty or 0
  local left = qty - ns.ClearWithdrawal(key, notForSale, true)
  local n = ns.ReturnToBank(key, left)
  if n > 0 then ns.Print("%d put back in the guild bank.", n) end
  left = left - n
  left = left - ns.ClearWithdrawal(key, left, true)
  ns.PutBackUntracked(key, left)
end

-- an item that left one side and arrived on the other was moved by you, so it goes in the books. supplies = how many
-- the protected tabs and reserved squares lost. returns how many went to your bags, and how many of those were
-- supplies. less than 0 if they went back
local function BookMove(key, link, dBag, dBank, supplies)
  local n
  if dBag > 0 and expect[key] then
    n = math.min(dBag, expect[key])
    expect[key] = expect[key] > n and expect[key] - n or nil
    ns.AddLot(link, n)
    return n, 0
  elseif dBag > 0 and dBank < 0 then
    n = math.min(dBag, -dBank)
    supplies = math.min(n, math.max(0, supplies))
    TookOut(link, n, supplies)
    return n, supplies
  elseif dBag < 0 and dBank > 0 then
    n = math.min(-dBag, dBank)
    supplies = math.min(n, math.max(0, -supplies))
    PutBack(key, n, supplies)
    return -n, -supplies
  end
  return 0, 0
end

-- compare bags and bank with the last known state. if only one side changed for a few seconds, it wasn't you moving
-- something (another member, food you ate): accept it
local function Settle(closing)
  -- a stack on its way to another slot isn't a withdrawal. sorting asks for this when it's done
  if not Watching() or ns.Sorting() then return end
  local bags, links = ns.BagCounts()
  local bank, protected = BankCounts()
  local keys = {}
  for _, counts in ipairs({ bags, bank, bagBase, bankBase }) do for key in pairs(counts) do keys[key] = true end end

  for key in pairs(keys) do
    local bagBefore, bankBefore = bagBase[key] or 0, bankBase[key] or 0
    local dBag, dBank = (bags[key] or 0) - bagBefore, (bank[key] or 0) - bankBefore
    local supplies = (protectedBase[key] or 0) - (protected[key] or 0)
    local moved, kept = BookMove(key, links[key], dBag, dBank, supplies)
    if moved ~= 0 then
      bagBase[key], bankBase[key] = bagBefore + moved, bankBefore - moved
      protectedBase[key] = (protectedBase[key] or 0) - kept -- the rest of them can still be on the way
      visit.took[ID(key)] = (visit.took[ID(key)] or 0) + moved
      dBag, dBank = dBag - moved, dBank + moved
    end
    if dBag == 0 and dBank == 0 then
      oneSided[key] = nil
      protectedBase[key] = protected[key] -- somebody may have moved it to another slot
    elseif moved ~= 0 or not oneSided[key] then
      oneSided[key] = GetTime()
      C_Timer.After(PATIENCE + 0.2, ns.CheckBank)
    elseif GetTime() - oneSided[key] >= PATIENCE and not expect[key] then
      bagBase[key], bankBase[key], protectedBase[key] = bags[key] or 0, bank[key] or 0, protected[key]
      oneSided[key] = nil
    end
  end
  Remember(closing)
  if not visit.checked then NoteGone() end
  ns.ResolveDonors()
  ns.Changed()
end

local checking = false
function ns.CheckBank()
  if checking or not Watching() then return end
  checking = true
  C_Timer.After(0.3, function()
    checking = false
    Settle()
  end)
end

local queue = {} -- stacks to take out. the first one is on its way
local asked = {} -- [key] = how many stacks of it we asked for
function ns.Taking() return #queue > 0 end

local function TakeFirst()
  if not isOpen then wipe(queue) end
  local move = queue[1]
  if not move then return end
  -- someone else may have moved it since we looked
  local _, qty, locked = GetGuildBankItemInfo(move.tab, move.slot)
  if ns.ItemKey(GetGuildBankItemLink(move.tab, move.slot)) == move.key and qty == move.qty and not locked then
    expect[move.key] = (expect[move.key] or 0) + move.qty
    asked[move.key] = (asked[move.key] or 0) + 1
    local last = asked[move.key]
    AutoStoreGuildBankItem(move.tab, move.slot)
    C_Timer.After(0.6, function()
      if isOpen then QueryGuildBankTab(move.tab) QueryGuildBankLog(move.tab) end
    end)
    C_Timer.After(6, function()
      -- with more stacks of it on the way, the last one's turn decides
      if expect[move.key] and asked[move.key] == last then
        expect[move.key] = nil
        ns.Print("%s didn't leave the bank. Bags full, or withdrawal limit?", ns.Label(move.link))
      end
    end)
  end
  C_Timer.After(0.8, function()
    table.remove(queue, 1)
    TakeFirst()
  end)
end

local function Queued(stack)
  for _, move in ipairs(queue) do if move.tab == stack.tab and move.slot == stack.slot then return true end end
  return false
end

-- take one stack, or every stack, and tag it for sale. item.view = just from that tab
function ns.TakeToSell(item, all)
  if item.protected then return end
  if not isOpen or not ready then ns.Print("Open the guild bank first.") return end
  if ns.Sorting() then ns.Print("Still sorting the bank. Try again in a moment.") return end
  local found, stacks = ns.ScanBank(false, item.view or "All")[item.key], {}
  for _, s in ipairs(found and found.stacks or {}) do if not Queued(s) then stacks[#stacks + 1] = s end end
  if #stacks == 0 then return end
  table.sort(stacks, function(a, b) return a.qty > b.qty end)
  local remaining = select(6, GetGuildBankTabInfo(stacks[1].tab))
  if remaining == 0 then ns.Print("No withdrawals left today for that tab.") return end
  local idle = #queue == 0
  for i = 1, all and #stacks or 1 do
    local s = stacks[i]
    table.insert(queue, { tab = s.tab, slot = s.slot, qty = s.qty, key = item.key, link = item.link })
  end
  if idle then TakeFirst() end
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

-- your own bank, for the My bank page
-- character.bank = { t, items = { { hyperlink, stackCount, isBound } } } is how it looked last time
local ownOpen = false
function ns.AtOwnBank() return ownOpen end
function ns.OwnLastLook()
  local last = not ownOpen and ns.Character().bank
  return last and last.t or nil
end

-- its tabs are like bags, and the game only knows what's in them while you're there
local function EachInOwnBank(fn) ns.EachItem(C_Bank.FetchPurchasedBankTabIDs(Enum.BankType.Character), fn) end

function ns.EachOwnBankItem(fn)
  if ownOpen then EachInOwnBank(fn) return end
  local last = ns.Character().bank
  for _, item in ipairs(last and last.items or {}) do fn(item, nil, nil, ns.ItemKey(item.hyperlink)) end
end

local function RememberOwn()
  if not ownOpen then return end
  local loose, bound, items = {}, {}, {}
  EachInOwnBank(function(info, _, _, key)
    local byKey = info.isBound and bound or loose
    if not byKey[key] then
      byKey[key] = { hyperlink = info.hyperlink, stackCount = 0, isBound = info.isBound or nil }
      items[#items + 1] = byKey[key]
    end
    byKey[key].stackCount = byKey[key].stackCount + info.stackCount
  end)
  ns.Character().bank = { t = time(), items = items }
end
ns.On("BAG_UPDATE_DELAYED", RememberOwn)
ns.On("BANKFRAME_OPENED", function()
  ownOpen = true
  ns.Changed()
  C_Timer.After(0.5, function()
    RememberOwn()
    ns.Changed()
  end)
end)
ns.On("BANKFRAME_CLOSED", function()
  ownOpen = false
  ns.Changed()
end)

-- what's on its way to your bags: { { bag, slot, key, qty, t, forGuild } }. until it's there, that slot looks empty
local coming = {}
local function StillComing()
  for i = #coming, 1, -1 do
    local c = coming[i]
    if GetTime() - c.t > 3 or C_Container.GetContainerItemInfo(c.bag, c.slot) then table.remove(coming, i) end
  end
  return coming
end

-- an empty slot in a bag that takes anything
local function FreeSlot()
  local taken = {}
  for _, c in ipairs(StillComing()) do taken[c.bag .. ":" .. c.slot] = true end
  for bag = 0, 4 do
    local free, family = C_Container.GetContainerNumFreeSlots(bag)
    for slot = 1, free > 0 and family == 0 and C_Container.GetContainerNumSlots(bag) or 0 do
      if not taken[bag .. ":" .. slot] and not C_Container.GetContainerItemInfo(bag, slot) then return bag, slot end
    end
  end
end

-- take one stack out of your own bank, or every stack, to sell. it's yours unless you say it's for the guild
function ns.TakeFromOwnBank(key, all, forGuild)
  if not ownOpen then ns.Print("Open your bank first.") return end
  for _, c in ipairs(StillComing()) do if c.key == key and c.forGuild ~= forGuild then return end end
  local item
  for _, row in ipairs(ns.OwnBankList()) do if row.key == key and not row.bound then item = row end end
  local stacks, new, qty = {}, 0, 0
  EachInOwnBank(function(info, bag, slot, k)
    if k ~= key or info.isLocked or info.isBound then return end
    stacks[#stacks + 1] = { bag = bag, slot = slot, qty = info.stackCount }
  end)
  if not item or #stacks == 0 then return end
  table.sort(stacks, function(a, b) return a.qty > b.qty end)
  ClearCursor() -- or what you were holding ends up in there
  for i = 1, all and #stacks or 1 do
    local bag, slot = FreeSlot()
    if not bag then ns.Print("Your bags are full.") break end
    C_Container.PickupContainerItem(stacks[i].bag, stacks[i].slot)
    if CursorHasItem() then
      C_Container.PickupContainerItem(bag, slot)
      table.insert(coming, { bag = bag, slot = slot, key = key, qty = stacks[i].qty, t = GetTime(),
        forGuild = forGuild })
      new = new + stacks[i].qty
    end
    ClearCursor()
  end
  if new == 0 then return end
  if forGuild then
    ns.GiveToGuild(item, math.min(new, item.qty))
  else
    for _, c in ipairs(coming) do if c.key == key then qty = qty + c.qty end end
    item.qty = math.min(qty, item.qty)
    ns.AddMine(item)
  end
end

-- the game only keeps the last 25 lines of each tab's log, so the new ones get copied into the books all the time.
-- it gives whole hours ("3 hours ago"), so t can be up to an hour late. both have the oldest first:
-- guild.log[tab] = { { t, kind, name, key, link, qty, from, to } }
-- guild.moneyLog = { { t, kind, name, amount } }
local MONEY_LOG = TABS + 1

-- the game calls a repair a withdrawal later on
local function Kind(r) return r.kind == "repair" and "withdraw" or r.kind end

-- names and items can still be loading
local function Alike(old, new)
  return Kind(old) == Kind(new) and old.qty == new.qty and old.amount == new.amount and old.from == new.from
    and old.to == new.to and (not old.name or not new.name or old.name == new.name)
    and (not old.key or not new.key or old.key == new.key)
end

-- months count as 30 days here, so old lines are less exact
local function Same(old, new)
  return Alike(old, new) and math.abs(old.t - new.t) <= (time() - new.t > 25 * DAY and 4 * DAY or 2 * HOUR)
end

-- the start of what the game shows is the end of what we saved. mostly line by line, but it can turn two lines around
-- later on, or put one in between. returns { [number in lines] = number in saved }, how many that are, the last one
-- of lines and the first one of saved
local NEAR = { 0, 1, -1, 2, -2 }
local function Match(saved, lines, Fits)
  local best, most, last, start = {}, 0, 0, #saved + 1
  for first = #saved, math.max(1, #saved - #lines - 1), -1 do
    local known, used, at, n, to = {}, {}, first, 0, 0
    for i, line in ipairs(lines) do
      for _, step in ipairs(NEAR) do
        local k = at + step
        if k >= first and saved[k] and not used[k] and Fits(saved[k], line) then
          known[i], used[k], at, n, to = k, true, math.max(at, k + 1), n + 1, i
          break
        end
      end
      if i == 3 and n == 0 then break end -- starts somewhere else
    end
    if n > most then best, most, last, start = known, n, to, first end
  end
  return best, most, last, start
end

local function Link(link) return link ~= "" and link or nil end -- it's "" while the item loads

-- add the lines of the game's log that we don't have yet
local function Merge(saved, lines)
  local n = #lines
  if lines[1].t > lines[n].t then
    for i = 1, math.floor(n / 2) do lines[i], lines[n + 1 - i] = lines[n + 1 - i], lines[i] end
  end
  local known, _, last = Match(saved, lines, Same)
  for i, line in ipairs(lines) do
    local old = saved[known[i]]
    if old then
      old.name, old.key, old.link = old.name or line.name, old.key or line.key, Link(old.link) or line.link
      old.t = math.min(old.t, line.t)
    elseif i > last then
      saved[#saved + 1] = line
    end
  end
  for i = #saved - 1, 1, -1 do saved[i].t = math.min(saved[i].t, saved[i + 1].t) end
end

local function Age(year, month, day, hour)
  return ((year or 0) * 365 + (month or 0) * 30 + (day or 0)) * DAY + (hour or 0) * HOUR
end

-- the same answer as last time has nothing new. it can also be hours old, and then its "3 hours ago" would look like
-- new lines
local seen = {} -- [saved] = the last answer
local function Save(saved, lines)
  local answer = {}
  for i, line in ipairs(lines) do
    local what = line.qty or line.amount or 0
    answer[i] = table.concat({ line.kind, line.name or "", line.link or "", what, line.age }, "|")
    line.t, line.age = time() - line.age, nil
  end
  answer = table.concat(answer, "\n")
  if answer == "" or seen[saved] == answer then return false end
  seen[saved] = answer
  Merge(saved, lines)
  return true
end

-- up to 1.0.2, one line that the game had changed made the whole end of the log go in a second time. nothing gets taken
-- out of what we saved, but the copies don't count. the second one has the right times, and only the first one still
-- knows what was a repair
local COPY = 5 -- different lines in a row aren't a coincidence
local function IsCopy(saved, lines, known, n, last, first)
  local ends, seen, different = false, {}, 0
  for i, at in pairs(known) do
    local r = lines[i]
    local what = table.concat({ Kind(r), r.name or "", r.key or "", r.qty or r.amount or "" }, "|")
    different, seen[what], ends = different + (seen[what] and 0 or 1), true, ends or at == #saved
  end
  return known[1] and ends and different >= COPY and n >= 0.8 * math.max(last, #saved - first + 1)
end

local function FindCopies(log)
  local skip = {}
  for i = 2, #log do
    if log[i].t == log[i - 1].t then -- the first copy ends with the time that the second one starts with
      local saved = { unpack(log, math.max(1, i - 27), i - 1) }
      local lines = { unpack(log, i, math.min(#log, i + 24)) }
      local known, n, last, first = Match(saved, lines, Alike)
      for k = 1, IsCopy(saved, lines, known, n, last, first) and last or 0 do
        local old, new = saved[known[k]], lines[k]
        if old and old.kind == new.kind and skip[old] ~= "second" then
          skip[old] = "first"
        elseif old then -- a line that only the second one has isn't a copy
          skip[new] = "second"
        end
      end
    end
  end
  return skip
end

-- the lines of a saved log, each one once
local copies = setmetatable({}, { __mode = "k" }) -- [log] = the lines to skip. there won't be new ones
function ns.Lines(log)
  copies[log] = copies[log] or FindCopies(log)
  local lines = {}
  for _, r in ipairs(log) do if not copies[log][r] then lines[#lines + 1] = r end end
  return lines
end

-- one person can be in the books with and without a surname: a donation of yours has your first name, the bank's log
-- all of it. returns what turns both into the whole name, unless two people have that first name
function ns.WholeNames(guildKey)
  local guild, whole = ns.db.guilds[guildKey], {}
  if not guild then return ns.ShortName end
  local logs = { guild.moneyLog }
  for _, log in pairs(guild.log) do logs[#logs + 1] = log end
  for _, log in ipairs(logs) do
    for _, r in ipairs(log) do
      local name = ns.ShortName(r.name) or ""
      local first = name:lower():match("^(%S+) ")
      if first then
        whole[name:lower()] = name
        if whole[first] == nil then whole[first] = name elseif whole[first] ~= name then whole[first] = false end
      end
    end
  end
  for char in pairs(ns.MembersOf(guildKey)) do
    local full = ns.db.chars[char].full
    if full and full ~= char then whole[char:lower()] = full end
  end
  return function(name)
    name = ns.ShortName(name)
    return name and whole[name:lower()] or name
  end
end

local donorCache
function ns.ForgetDonors() donorCache = nil end

-- away from the bank the game may not know the tabs
local function LogTabs(guild, fn)
  if isOpen then return Tabs(fn) end
  for tab in pairs(guild.tabs) do fn(tab) end
end

local answered -- did the game send a log since we last asked
local function ReadLog()
  local guild = ns.Guild()
  if not guild then return end
  answered = true
  local new = false
  LogTabs(guild, function(tab)
    local lines = {}
    for i = 1, GetNumGuildBankTransactions(tab) or 0 do
      local kind, name, link, qty, from, to, year, month, day, hour = GetGuildBankTransaction(tab, i)
      if kind then
        lines[#lines + 1] = { kind = kind, name = name, key = ns.ItemKey(link), link = link, qty = qty,
          from = from, to = to, age = Age(year, month, day, hour) }
      end
    end
    guild.log[tab] = guild.log[tab] or {}
    new = Save(guild.log[tab], lines) or new
  end)
  local lines = {}
  for i = 1, GetNumGuildBankMoneyTransactions() or 0 do
    local kind, name, amount, year, month, day, hour = GetGuildBankMoneyTransaction(i)
    if kind then
      lines[#lines + 1] = { kind = kind, name = name, amount = amount, age = Age(year, month, day, hour) }
    end
  end
  new = Save(guild.moneyLog, lines) or new
  NoteGone(true)
  if not new then return end
  donorCache = nil
  ns.ResolveDonors()
  ns.Changed()
end

-- the lines of all the tabs in the order things happened. each tab has its own order, and the time tells which tab goes
-- first
local SAME = 10 -- seconds. lines this close can have come in together
local function EachLine(logs)
  local at = {} -- [tab] = its next line
  for tab in pairs(logs) do at[tab] = 1 end

  -- somebody carried it over from another tab, and that line just isn't up yet
  local function Carried(r, tab)
    if r.kind ~= "deposit" then return false end
    for other, log in pairs(logs) do
      for i = at[other], other ~= tab and #log or 0 do
        local w = log[i]
        if w.t > r.t + SAME then break end
        if w.kind == "withdraw" and w.key == r.key and w.name == r.name then return true end
      end
    end
    return false
  end

  return function()
    local tab, first
    for other, log in pairs(logs) do
      local r = log[at[other]]
      local t = r and r.t + (Carried(r, other) and SAME + 1 or 0)
      if r and (not tab or t < first or t == first and other < tab) then tab, first = other, t end
    end
    if not tab then return nil end
    at[tab] = at[tab] + 1
    return logs[tab][at[tab] - 1], tab
  end
end

local function Pile(piles, whose, key)
  piles[whose] = piles[whose] or {}
  piles[whose][key] = piles[whose][key] or {}
  return piles[whose][key]
end

-- the name most units of a pile have, from its entry number first on. nil if that's nobody we know
local function Most(pile, first)
  local best, given = nil, {}
  for i = first, #pile do
    local name = pile[i].name or false
    given[name] = (given[name] or 0) + pile[i].qty
    if best == nil or given[name] > given[best] then best = name end
  end
  return best or nil
end

-- add units to a list of givers: { { name, qty } }, everybody once. no name for what's from before the log
local function Gave(givers, name, qty)
  for _, giver in ipairs(givers) do
    if giver.name == name then
      giver.qty = giver.qty + qty
      return
    end
  end
  givers[#givers + 1] = { name = name, qty = qty }
end

-- replay the saved log to work out whose items are in the bank. whoever puts something in first keeps the credit:
-- taking it out and putting it back, in any tab, changes nothing. if you put back more than you took, the rest is
-- yours. what went in last leaves first.
-- returns [tab][key] = { { name, qty, t, n } }, newest last, where n counts up over all the tabs, every withdrawal
-- with whose items they were: { { name, key, link, qty, t, donor, givers, tab, left = units not put back } }, and
-- what's still out: [who took it][key], like the first
local function Replay(guild)
  local inBank, taken, withdrawals, out, count = {}, {}, {}, {}, 0
  local function Put(pile, name, qty, t)
    count = count + 1
    pile[#pile + 1] = { name = name, qty = qty, t = t, n = count }
  end
  -- move the top n units of one pile to another. what isn't there is name's
  local function Move(from, to, n, name, t)
    while n > 0 and #from > 0 do
      local top = from[#from]
      local part = math.min(n, top.qty)
      Put(to, top.name, part, top.t)
      top.qty, n = top.qty - part, n - part
      if top.qty == 0 then from[#from] = nil end
    end
    if n > 0 then Put(to, name, n, t) end
  end
  local logs = {}
  for tab, log in pairs(guild.log) do logs[tab] = ns.Lines(log) end
  for r, tab in EachLine(logs) do
    if r.key then
      local bank, hand, qty = Pile(inBank, tab, r.key), Pile(taken, r.name or "", r.key), math.max(1, r.qty or 1)
      if r.kind == "deposit" then
        Move(hand, bank, qty, r.name, r.t)
        local trips = Pile(out, r.name or "", r.key)
        for i = #trips, 1, -1 do
          local n = math.min(qty, trips[i].left)
          trips[i].left, qty = trips[i].left - n, qty - n
        end
      elseif r.kind == "move" and r.from == tab and r.to and r.to ~= tab then -- the other tab may show this line too
        Move(bank, Pile(inBank, r.to, r.key), qty, nil, r.t)
      elseif r.kind == "withdraw" then
        local first = #hand + 1
        Move(bank, hand, qty, nil, r.t) -- without a name it's from before the log
        local givers = {}
        for i = first, #hand do Gave(givers, hand[i].name, hand[i].qty) end
        local w = { name = r.name, key = r.key, link = Link(r.link), qty = qty, t = r.t, donor = Most(hand, first),
          givers = givers, tab = tab, left = qty }
        withdrawals[#withdrawals + 1] = w
        table.insert(Pile(out, r.name or "", r.key), w)
      end
    end
  end
  return inBank, withdrawals, taken
end

-- since when a tab's log has every line. it's read whenever you're at the bank. so if it missed some, everything the
-- game still had came in after your last visit: a full log without you in it
local FULL = 25
local function CompleteSince(log)
  local others = 0
  for i = #log, 1, -1 do
    others = ns.IsMe(log[i].name) and 0 or others + 1
    if others == FULL or i == 1 then return log[i].t end
  end
end

local function Cache(guild)
  if not donorCache or donorCache.guild ~= guild then
    donorCache = { guild = guild, complete = {} }
    donorCache.items, donorCache.withdrawals, donorCache.taken = Replay(guild)
    for tab, log in pairs(guild.log) do donorCache.complete[tab] = CompleteSince(log) end
  end
  return donorCache
end

-- who gave the items that were taken out in this batch, by its own lines in the log. claim = { key, qty, t }.
-- used marks lines that belong to another batch. returns found, donor (nil when they went in before the oldest line),
-- and everybody's share as { { name, qty } } once its lines have all of the batch
local function FromLog(withdrawals, claim, used, orEarlier)
  local guild, need, donor, most = ns.Guild(), claim.qty, nil, 0
  local found, earlier, givers = false, nil, {}
  for _, w in ipairs(withdrawals) do
    if not used[w] and w.key == claim.key and need > 0 and ns.IsMe(w.name) and not IsProtected(guild, w.tab) then
      -- the log's times are only good to the hour
      if w.t >= claim.t - 600 and w.t <= claim.t + HOUR + 600 then
        used[w], found = true, true
        local n = math.min(need, w.qty)
        if n > most then donor, most = w.donor, n end
        need = need - n
        for _, giver in ipairs(w.givers) do
          local part = math.min(n, giver.qty)
          if part > 0 then Gave(givers, giver.name, part) end
          n = n - part
        end
      elseif w.t < claim.t then
        earlier = w
      end
    end
  end
  if not found and orEarlier and earlier then -- tagged later, from your bags
    used[earlier] = true
    return true, earlier.donor
  end
  return found, donor, found and need == 0 and givers or nil
end

-- who gave most of the qty units that come after the first `at` ones
local function MostOf(givers, at, qty)
  local best, most, from = nil, 0, 0
  for _, giver in ipairs(givers) do
    local n = math.min(from + giver.qty, at + qty) - math.max(from, at)
    if n > most then best, most = giver.name, n end
    from = from + giver.qty
  end
  return best
end

-- crafted items carry their maker's ID. returns the maker's name if that's a guild member
function ns.Maker(link)
  local id = link and link:match("Player%-%d+%-%x+")
  if not id then return nil end
  for i = 1, GetNumGuildMembers() or 0 do
    if select(17, GetGuildRosterInfo(i)) == id then return (GetGuildRosterInfo(i)) end
  end
  local name = IsPlayerInGuildFromGUID(id) and select(6, GetPlayerInfoByGUID(id))
  return name and name ~= "" and name or nil
end

-- fill in, or put right, the donor of everything you took out. the log line of a withdrawal often comes in after the
-- item, so this runs after every look at the log. if a guild member made it, all the credit is theirs. what you set by
-- hand always wins. a stack that several people gave is one batch for each of them (ns.SplitLot), and those stay
-- together here: lot.of = the first one
function ns.ResolveDonors()
  local guild, guildKey = ns.Guild()
  if not guild then return end
  local withdrawals, used = Cache(guild).withdrawals, {}
  local lots, open = {}, {}
  for _, list in ipairs({ guild.lots, guild.struck }) do
    for _, lot in ipairs(list) do lots[#lots + 1], open[lot] = lot, list == guild.lots end
  end
  table.sort(lots, function(a, b) return a.id < b.id end)
  local taken, of = {}, {} -- what was taken out together, oldest first
  for _, lot in ipairs(lots) do
    local first = lot.of or lot.id
    if not of[first] then
      of[first] = {}
      taken[#taken + 1] = of[first]
    end
    table.insert(of[first], lot)
  end
  local told = {} -- [key] = the donor you set by hand, for when you put it back and take it out again
  for _, together in ipairs(taken) do
    local first, qty = together[1], 0
    for _, lot in ipairs(together) do
      lot.madeBy = lot.madeBy or ns.Maker(lot.link) -- saved, they may leave the guild
      qty = qty + lot.taken
    end
    local found, donor, givers
    if first.char == ns.Me() and not first.donated then
      found, donor, givers = FromLog(withdrawals, { key = first.key, qty = qty, t = first.t }, used, true)
    end
    if givers and #givers > 1 and #together == 1 and open[first] and not first.donorSet and not first.madeBy then
      together = ns.SplitLot(first, givers)
    end
    local at = 0
    for _, lot in ipairs(together) do
      if lot.donorSet then
        told[lot.key] = lot.returned > 0 and lot.donor or nil
      elseif lot.madeBy then
        ns.SetDonor(lot, lot.madeBy)
      elseif found and #together == 1 then
        ns.SetDonor(lot, donor or told[lot.key])
      elseif givers then
        ns.SetDonor(lot, MostOf(givers, at, lot.taken) or told[lot.key])
      end
      at = at + lot.taken
    end
  end
  used = {}
  for _, r in ipairs(ns.db.journal) do
    if r.type == "Withdrawn" and r.guild == guildKey and r.char == ns.Me() then
      local found, donor = FromLog(withdrawals, r, used)
      r.madeBy = r.madeBy or ns.Maker(r.link)
      if r.madeBy or found then r.donor = r.madeBy or donor end
    end
  end
end

-- who most likely gave the qty units of this item that are in the bank now, in these tabs or outside the protected
-- ones: { { name, qty, t } }, latest first, with t from their first one. no name for units we don't know, and no t for
-- what a guild member made. made and tabs are from ns.ScanBank. with from, what came in since then has its own entry
function ns.Donors(key, qty, made, tabs, from)
  local guild = ns.Guild()
  if not guild then return {} end
  local list, old, new, unknown, pile = {}, {}, {}, qty, {}
  local function Credit(name, n, t)
    local byName = from and t and t >= from and new or old
    if not byName[name] then
      byName[name] = { name = name, qty = 0, t = t }
      list[#list + 1] = byName[name]
    end
    local d = byName[name]
    d.qty, d.t = d.qty + n, d.t and t and math.min(d.t, t) or d.t
    unknown = unknown - n
  end
  for name, n in pairs(made or {}) do Credit(name, n) end
  for tab, piles in pairs(Cache(guild).items) do
    local counts = tabs and tabs[tab] or not tabs and not IsProtected(guild, tab)
    for _, part in ipairs(counts and piles[key] or {}) do pile[#pile + 1] = part end
  end
  table.sort(pile, function(a, b) return a.n > b.n end)
  for _, part in ipairs(pile) do
    local n = math.min(unknown, part.qty)
    if n > 0 and not part.name then break end -- this and everything older is a guess
    if n > 0 then Credit(part.name, n, part.t) end
  end
  if unknown > 0 or #list == 0 then list[#list + 1] = { qty = unknown } end
  return list
end

-- since when the oldest unit of an item is in the bank, and true if it can be longer. tabs = { [tab] = qty }
function ns.InBankSince(key, tabs)
  local guild, oldest, longer = ns.Guild(), time(), false
  for tab, left in pairs(tabs) do
    local pile = (Cache(guild).items[tab] or {})[key] or {}
    for i = #pile, 1, -1 do
      if left <= 0 then break end
      oldest = math.min(oldest, pile[i].t)
      if not pile[i].name then break end -- was there before the log
      left = left - pile[i].qty
    end
    if left > 0 then
      local look = guild.bank[tab]
      longer = true
      oldest = math.min(oldest, Cache(guild).complete[tab] or oldest, look and SeenSince(look)[key] or oldest)
    end
  end
  return oldest, longer
end

-- one name for a stack taken out: whoever gave most of it, or nil
function ns.MainDonor(key, qty)
  local best
  for _, d in ipairs(ns.Donors(key, qty)) do if not best or d.qty > best.qty then best = d end end
  return best and best.name
end

-- every item in the tabs you can see, protected ones too: like ns.ScanBank, and { [tab] = true }
local function EveryItem()
  local items, tabs = {}, {}
  EachTab(function(tab)
    tabs[tab] = true
    for slot = 1, ns.SLOTS do
      local key = ns.ItemKey((select(4, ns.BankSlot(tab, slot))))
      if key then AddSlot(items, key, tab, slot) end
    end
  end)
  return items, tabs
end

-- [your character] = what it paid the guild back since then, less what the guild paid out. seen = the last gold line
-- in the log: a payout after that isn't in there yet
local function PaidBack(guildKey, WholeName, from, seen)
  local paid = {}
  for _, r in ipairs(ns.db.journal) do
    if r.side == "guild" and r.guild == guildKey and r.char then
      local char, amount = WholeName(r.char), r.paid or 0
      if r.t < from or amount < 0 and r.t > seen then amount = 0 end
      paid[char] = (paid[char] or 0) + amount
    end
  end
  return paid
end

-- [key] = units you took out to sell, sold ones too
local function TakenToSell(guild)
  local taken = {}
  for _, list in ipairs({ guild.lots, guild.struck }) do
    for _, lot in ipairs(list) do
      if not lot.donated then taken[lot.key] = (taken[lot.key] or 0) + lot.taken - lot.returned end
    end
  end
  return taken
end

-- the same amount out and back in within an hour was only moved, whoever put it back: { [line] = true }. the log's
-- times are only good to the hour, so that can look like two
local function OnlyMoved(gold)
  local moved = {}
  for i, r in ipairs(gold) do
    for k = i + 1, r.kind == "withdraw" and #gold or 0 do
      local back = gold[k]
      if back.t > r.t + 2 * HOUR then break end
      if back.kind == "deposit" and back.amount == r.amount and not moved[back] then
        moved[r], moved[back] = true, true
        break
      end
    end
  end
  return moved
end

-- the gold people gave since then, less what they took out: { [name] = copper }, and when the log starts. repairs are
-- on the guild, and what you pay in for sales isn't a gift
function ns.GoldGifts(from)
  local guild, guildKey = ns.Guild()
  local gifts, gold, WholeName = {}, ns.Lines(guild.moneyLog), ns.WholeNames(guildKey)
  local paid, moved = PaidBack(guildKey, WholeName, from, gold[1] and gold[#gold].t or 0), OnlyMoved(gold)
  for _, r in ipairs(gold) do
    local name = WholeName(r.name)
    -- a repair can say it's a withdrawal, but nobody takes out 43s 26c. what the guild pays you can be like that
    local repair = r.amount % 100 ~= 0 and not paid[name or ""]
    local sign = r.kind == "deposit" and 1 or r.kind == "withdraw" and not repair and -1
    if name and sign and r.t >= from and not moved[r] then gifts[name] = (gifts[name] or 0) + sign * r.amount end
  end
  for name, amount in pairs(gifts) do gifts[name] = math.max(0, amount - (paid[name] or 0)) end
  return gifts, gold[1] and gold[1].t or time()
end

-- [name] = true for your characters
local function Yours(guildKey, WholeName)
  local yours = {}
  for char in pairs(ns.MembersOf(guildKey)) do yours[WholeName(char)] = true end
  return yours
end

-- what other people took out of the bank and didn't put back, and what's gone and nobody knows who has it. as ledger
-- rows to show, never saved or counted. your own are in the journal
function ns.TakenByOthers()
  local rows, guild, guildKey = {}, ns.Guild()
  if not guild then return rows end
  local WholeName = ns.WholeNames(guildKey)
  local yours = Yours(guildKey, WholeName)
  local function Add(char, r)
    local row = { type = "Withdrawn", char = char, t = r.t, key = r.key, link = r.link, qty = r.left or r.qty,
      took = r.qty, since = r.since, donor = r.donor, net = 0 }
    row.name = ns.ItemName(ns.RowLink(row)) or "Item " .. r.key
    rows[#rows + 1] = row
  end
  for _, w in ipairs(Cache(guild).withdrawals) do
    local name = WholeName(w.name)
    if w.left > 0 and not yours[name or ""] then Add(name, w) end
  end
  for _, r in ipairs(guild.gone) do Add(nil, r) end
  return rows
end

-- the items people gave that didn't sell, at least not yet: { { name, link, qty, new = since then } }, and when the log
-- starts. they're in the bank, for sale, or somebody else has them
function ns.ItemGifts(from)
  local guild, guildKey = ns.Guild()
  local gifts, since, WholeName = {}, time(), ns.WholeNames(guildKey)
  local function Give(name, link, qty, t)
    if name and qty > 0 then
      gifts[#gifts + 1] = { name = WholeName(name), link = link, qty = qty, new = t and t >= from }
    end
  end

  local items, tabs = EveryItem()
  for key, item in pairs(items) do
    for _, d in ipairs(ns.Donors(key, item.qty, item.made, tabs, from)) do Give(d.name, item.link, d.qty, d.t) end
  end
  for _, lot in ipairs(guild.lots) do Give(lot.donor, lot.link, lot.hand + lot.listed, lot.t) end

  local links, selling, yours = {}, TakenToSell(guild), Yours(guildKey, WholeName)
  for _, log in pairs(guild.log) do
    for _, r in ipairs(log) do
      since = math.min(since, r.t)
      if r.key then links[r.key] = Link(r.link) or links[r.key] or "item:" .. r.key:match("^%d+") end
    end
  end
  for who, piles in pairs(Cache(guild).taken) do
    for key, pile in pairs(piles) do
      local skip = yours[WholeName(who)] and selling[key] or 0
      for i = #pile, 1, -1 do
        local n = math.min(skip, pile[i].qty)
        skip = skip - n
        if pile[i].name ~= who then Give(pile[i].name, links[key], pile[i].qty - n, pile[i].t) end
      end
    end
  end
  return gifts, since
end

-- often at the bank, where a few full bags can push 25 lines out in no time, and now and then away from it. if the
-- game doesn't answer there, it isn't asked again until the next visit
local round = 0
local function AskForLogs(this)
  if this ~= round or not isOpen and not answered then return end
  local guild = ns.Guild()
  if guild then
    answered = isOpen
    LogTabs(guild, function(tab) QueryGuildBankLog(tab) end)
    QueryGuildBankLog(MONEY_LOG)
  end
  C_Timer.After(isOpen and 5 or 300, function() AskForLogs(this) end)
end

local function StartAsking()
  round, answered = round + 1, true
  AskForLogs(round)
end

local poppedUp = false -- in this visit
local function PopUp() poppedUp = poppedUp or ns.AutoOpen("guildBank") end

-- you can click faster than the tabs load
local early = false
local function Clicked() early = early or isOpen and not ready end
hooksecurefunc("AutoStoreGuildBankItem", Clicked)
hooksecurefunc("PickupGuildBankItem", Clicked)
hooksecurefunc(C_Container, "UseContainerItem", Clicked)

-- what's there now is where we count from. did you already move something? then the bank had that many more or less
-- until now, and the last look says if that was in a protected tab
local function CountFromHere()
  local _, was = BankCounts()
  ready = true
  bankBase, protectedBase = BankCounts()
  local bags, moved = ns.BagCounts(), {}
  for _, counts in ipairs({ bags, bagBase }) do
    for key in pairs(counts) do moved[key] = early and (bags[key] or 0) - (bagBase[key] or 0) or nil end
  end
  if not early then bagBase = bags end
  for key, n in pairs(moved) do
    local supplies = (was[key] or 0) - (protectedBase[key] or 0)
    supplies = n > 0 and math.min(n, math.max(0, supplies)) or math.max(n, math.min(0, supplies))
    bankBase[key], protectedBase[key] = (bankBase[key] or 0) + n, (protectedBase[key] or 0) + supplies
  end
end

local function SetBaseline()
  if not isOpen then return end
  CountFromHere()
  PopUp() -- on your first visit the game may not have known the tabs right away
  Remember()
  if early then ns.CheckBank() end
  C_Timer.After(SURE, ns.CheckBank) -- for the tabs that really are empty
  ns.Changed()
end

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind)
  if kind ~= BANKER or not ns.Guild() then return end
  isOpen, ready, early, openedAt = true, false, false, GetTime()
  visit = { guild = ns.Guild(), t = time(), was = ns.Guild().bank, took = {} }
  bagBase = ns.BagCounts()
  wipe(expect)
  wipe(oneSided)
  local current = GetCurrentGuildBankTab()
  Tabs(function(tab)
    if tab ~= current then QueryGuildBankTab(tab) end
  end)
  QueryGuildBankTab(current)
  StartAsking()
  C_GuildInfo.GuildRoster()
  C_Timer.After(1.5, SetBaseline) -- tabs arrive one by one
  poppedUp = false
  PopUp()
end)

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind)
  if kind ~= BANKER then return end
  ns.StopSort("The bank closed, so sorting stopped.")
  if early and not ready then CountFromHere() end
  Settle(true)
  isOpen, closedAt = false, GetTime()
  ns.CheckBank()
  ns.Changed()
end)

ns.On("GUILDBANKBAGSLOTS_CHANGED", ns.CheckBank)
ns.On("BAG_UPDATE_DELAYED", ns.CheckBank)
ns.On("GUILDBANKLOG_UPDATE", ReadLog)
ns.On("PLAYER_LOGIN", function()
  C_GuildInfo.GuildRoster()
  C_Timer.After(10, function() ns.ResolveDonors() StartAsking() end)
end)

-- the most gold the bank would give you now. a limit below 0 means there's none
local function MostGold()
  if not CanWithdrawGuildBankMoney() then return 0 end
  local limit, gold = GetGuildBankWithdrawMoney(), GetGuildBankMoney()
  return limit < 0 and gold or math.min(limit, gold)
end

-- pay the guild what you owe it, or take out what it owes you, as far as the bank lets you. booked once the gold
-- has moved
local moving
function ns.SettleUp()
  if moving then return end
  local amount = ns.OwedToGuild()
  if not isOpen then ns.Print("Open the guild bank first.") return end
  if amount == 0 then ns.Print("Nothing owed.") return end
  if GetMoney() < amount then
    ns.Print("You owe %s but only have %s on you.", ns.Coins(amount), ns.Coins(GetMoney()))
    return
  end
  if amount < 0 then
    amount = math.max(amount, -MostGold())
    if amount == 0 then ns.Print("The bank is out of gold, or your rank can't take any more.") return end
  end
  local this = { amount = amount, after = GetMoney() - amount }
  moving = this
  if amount > 0 then DepositGuildBankMoney(amount) else WithdrawGuildBankMoney(-amount) end
  C_Timer.After(5, function()
    if moving == this then
      moving = nil
      ns.Print("The gold didn't move. Nothing was recorded.")
    end
  end)
end

ns.On("PLAYER_MONEY", function()
  if moving and GetMoney() == moving.after then
    local amount = moving.amount
    moving = nil
    ns.RecordPayment(amount)
  end
end)
