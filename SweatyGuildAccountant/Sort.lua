-- tidies up the guild bank, one tab at a time. every kind of item gets its own columns,
-- and it all sits on the right: new stuff drops into the first free slot from the left
local _, ns = ...

local ROWS, COLUMNS = 7, 14 -- slots count down a column first, then on to the next one
local SLOTS = ROWS * COLUMNS
local KEEP_FREE = 2 -- columns to leave empty on the left, if it fits

-- left to right, until you drag them around. { name, color, kin }. too many kinds for the
-- columns? kin share one first. the names are saved, so renaming one forgets where you put it
local GROUPS = {
  { "Potions", "ff5c5c", 1 }, { "Elixirs and flasks", "ffa94d", 1 }, { "Scrolls", "ffe066", 1 },
  { "Food and drink", "a9e34b", 1 }, { "Bandages", "f1f3f5", 1 }, { "Oils and stones", "4dabf7", 1 },
  { "Other consumables", "b197fc", 1 },
  { "Recipes", "ffd43b", 2 },
  { "Trade goods", "51cf66", 3 },
  { "Weapons", "ffc9c9", 4 }, { "Armor", "748ffc", 4 },
  { "Bags", "c49a6c", 5 }, { "Everything else", "ced4da", 5 },
  { "Quest, raid and keys", "f06bf0", 6 },
}
local COLOR, KIN = {}, {}
for _, group in ipairs(GROUPS) do COLOR[group[1]], KIN[group[1]] = group[2], group[3] end

-- [class] = { [subclass] = group, or else other }
local C = Enum.ItemClass
local KINDS = {
  [C.Consumable] = { "Potions", "Elixirs and flasks", "Elixirs and flasks", "Scrolls", "Food and drink", "Oils and stones",
    "Bandages", [15] = "Oils and stones", other = "Other consumables" },
  [C.ItemEnhancement] = { other = "Oils and stones" },
  [C.Recipe] = { other = "Recipes" },
  [C.Tradegoods] = { other = "Trade goods" }, [C.Reagent] = { other = "Trade goods" }, [C.Gem] = { other = "Trade goods" },
  [C.Weapon] = { other = "Weapons" }, [C.Projectile] = { other = "Weapons" },
  [C.Armor] = { other = "Armor" },
  [C.Container] = { other = "Bags" }, [C.Quiver] = { other = "Bags" },
}

-- looks like junk or a trade good, but it's from a raid or a dungeon and somebody will want it.
-- the game marks quest items and most keys itself, these it doesn't
local SPECIAL = {
  [17010] = true, [17011] = true, [17012] = true, -- fiery core, lava core, core leather
  [17203] = true, [11382] = true, [15410] = true, -- sulfuron ingot, blood of the mountain, scale of onyxia
  [18562] = true, [17771] = true, [19183] = true, -- elementium ore and bar, hourglass sand
  [19726] = true, [19767] = true, [19768] = true, [19774] = true, [19943] = true, -- zul'gurub materials
  [22202] = true, [22203] = true, [22682] = true, [23055] = true, -- obsidian shards, frozen rune, word of thawing
  [12811] = true, [20381] = true, [20520] = true, [18665] = true, -- righteous orb, dreamscale, dark rune, eye of shadow
  [11732] = true, [11733] = true, [11734] = true, [11736] = true, [11737] = true, -- librams
  [18332] = true, [18333] = true, [18334] = true,
  [8444] = true, [15869] = true, [15870] = true, [15871] = true, [15872] = true, -- executioner's key, skeleton keys
}

-- "Greater Healing Potion" and "Healing Potion" do the same thing
local STRENGTH = { Minor = "", Lesser = "", Greater = "", Great = "", Superior = "", Super = "", Major = "", Mighty = "" }

-- what it's for, to keep those together. only knows english, others go by level and name
local function Purpose(class, sub, name, slot)
  if class == C.Armor then return slot end
  if class == C.Consumable then
    return (name:gsub("%a+", STRENGTH):gsub("%s+[IVX]+$", ""):gsub("%s+", " "):gsub("^ ", ""))
  end
  -- ore with ore, bars with bars. herbs and gems have no such word
  if class == C.Tradegoods and sub ~= 9 and sub ~= 4 then return name:match("(%S+)$") or "" end
  return ""
end

local place, preview = {}, nil -- [group] = 1 for the first from the left

-- your order, and at the end the groups it doesn't have yet
local function Arrange()
  local names = {}
  place, preview = {}, nil
  local function Add(name)
    if not COLOR[name] or place[name] then return end
    names[#names + 1] = name
    place[name] = #names
  end
  for _, name in ipairs(ns.db.settings.sortOrder or {}) do Add(name) end
  for _, group in ipairs(GROUPS) do Add(group[1]) end
  return names
end
ns.On("ADDON_LOADED", function(name) if name == "SweatyGuildAccountant" then Arrange() end end)

-- this group takes the place of that one, and that one makes room
function ns.MoveGroup(name, target)
  local names = Arrange()
  local from, to = place[name], place[target]
  if from == to or ns.Sorting() then return end
  table.insert(names, to, table.remove(names, from))
  ns.db.settings.sortOrder = names
  Arrange()
  ns.Changed()
end

function ns.ResetGroups()
  if ns.Sorting() then return end
  ns.db.settings.sortOrder = nil
  Arrange()
  ns.Changed()
end

-- the order inside a group. Type is by what it does
ns.SORT_BY = { "Rarity", "Value", "Type" }

function ns.SetSortBy(by)
  if ns.Sorting() then return end
  ns.db.settings.sortBy, preview = by, nil
  ns.Changed()
end

-- what one of them is worth: the usual price, or the vendor's if that's more
function ns.Value(link)
  local worth = ns.Worth(link)
  return math.max(worth.usual or worth.now or 0, worth.vendor)
end

local function LooksSpecial(id, class, bind)
  return class == C.Questitem or class == C.Key or bind == 4 or SPECIAL[id] or false -- 4 is a quest item too
end

-- goes with the quest and raid stuff? what you said counts first
local function IsSpecial(id, class, bind)
  local yours = ns.db.settings.special[id]
  if yours ~= nil then return yours end
  return LooksSpecial(id, class, bind)
end

local function Group(id, class, sub, bind)
  if IsSpecial(id, class, bind) then return "Quest, raid and keys" end
  local kinds = KINDS[class] or { other = "Everything else" }
  return kinds[sub] or kinds.other
end

-- in or out of the quest and raid stuff, if we got it wrong
function ns.ToggleSpecial(link)
  local id, class, _, bind = tonumber(link:match("item:(%d+)")), select(12, C_Item.GetItemInfo(link))
  if not id or not class or ns.Sorting() then return end
  local yours = not IsSpecial(id, class, bind)
  if yours == LooksSpecial(id, class, bind) then yours = nil end -- back to where it was
  ns.db.settings.special[id], preview = yours, nil
  ns.Changed()
end

local sort -- the one that's running, see ns.SortTab
local note -- how the last one ended: { tab, why, sorted }
local loose = {} -- [key] = true for items that won't stack, whatever the game says

function ns.Sorting() return sort end

-- the same item, qty of them. two stacks with the same id can trade places without anyone noticing
local function With(item, qty)
  if qty <= 0 then return nil end
  local copy = {}
  for k, v in pairs(item) do copy[k] = v end
  copy.qty, copy.id = qty, loose[item.key] and item.key or item.key .. "x" .. qty
  return copy
end

local function Id(item) return item and item.id end

-- [slot] = { id, key, link, icon, qty, locked, max, quality, group, color, order }. nil while it's still loading
local function Read(tab)
  local now, by = {}, ns.db.settings.sortBy
  for slot = 1, SLOTS do
    local icon, qty, locked = GetGuildBankItemInfo(tab, slot)
    if icon then
      local link = GetGuildBankItemLink(tab, slot)
      if not link then return nil end
      local name, _, quality, level, _, _, _, max, equip, _, _, class, sub, bind = C_Item.GetItemInfo(link)
      if not name then return nil end
      local group = Group(tonumber(link:match("item:(%d+)")), class, sub, bind)
      local best = by == "Rarity" and quality or by == "Value" and ns.Value(link) or 0
      now[slot] = With({ key = ns.ItemKey(link) or link, link = link, icon = icon, locked = locked, max = max or 1,
        quality = quality, group = group, color = COLOR[group],
        order = { place[group], -best, class, sub, Purpose(class, sub, name, equip or ""), level or 0, name } }, qty or 1)
    end
  end
  return now
end

local function Before(a, b)
  for i = 1, #a.order do
    if a.order[i] ~= b.order[i] then return a.order[i] < b.order[i] end
  end
  if a.key ~= b.key then return a.key < b.key end
  return a.qty > b.qty
end

-- everything in the tab as full stacks, in order
local function Stacks(now)
  local list, total = {}, {}
  for slot = 1, SLOTS do
    local item = now[slot]
    if item and (loose[item.key] or item.qty >= item.max) then
      list[#list + 1] = item
    elseif item then
      total[item.key] = With(item, (total[item.key] and total[item.key].qty or 0) + item.qty)
    end
  end
  for _, item in pairs(total) do
    for start = 0, item.qty - 1, item.max do list[#list + 1] = With(item, math.min(item.max, item.qty - start)) end
  end
  table.sort(list, Before)
  return list
end

local function Columns(n) return math.ceil(n / ROWS) end
local function Gap(n) return Columns(n) * ROWS - n end -- free slots at the bottom

-- where everything goes: [slot] = item, and { { name, color, stacks } } from left to right
local function Plan(now)
  local list, plan, legend, blocks, width = Stacks(now), {}, {}, {}, 0
  for _, item in ipairs(list) do
    local block = blocks[#blocks]
    if not block or block.name ~= item.group then
      block = { name = item.group, kin = KIN[item.group], n = 0 }
      blocks[#blocks + 1] = block
      legend[#legend + 1] = { name = item.group, color = item.color }
    end
    block.n = block.n + 1
    legend[#legend].stacks = block.n
  end
  for _, block in ipairs(blocks) do width = width + Columns(block.n) end

  -- too wide: neighbours move in together, the ones that save a column first
  while width > math.max(COLUMNS - KEEP_FREE, Columns(#list)) do
    local best, most
    for i = 1, #blocks - 1 do
      local a, b = blocks[i], blocks[i + 1]
      local saved = Columns(a.n) + Columns(b.n) - Columns(a.n + b.n)
      local score = saved * 100 + (a.kin == b.kin and 50 or 0) + Gap(a.n) + Gap(b.n)
      if not most or score > most then best, most = i, score end
    end
    local a, b = blocks[best], table.remove(blocks, best + 1)
    width = width - Columns(a.n) - Columns(b.n) + Columns(a.n + b.n)
    a.n = a.n + b.n
  end

  local column, i = COLUMNS - width, 0
  for _, block in ipairs(blocks) do
    for n = 1, block.n do plan[column * ROWS + n] = list[i + n] end
    column, i = column + Columns(block.n), i + block.n
  end
  return plan, legend
end

-- the next move: from, to, and how many of it (nil for the whole stack). nil when it's done.
-- busy = [slot] = true for the ones to keep off
local function NextMove(now, plan, busy)
  -- fill up half-empty stacks first
  local halves = {}
  for slot = 1, SLOTS do
    local item = now[slot]
    if item and item.qty < item.max and not loose[item.key] and not busy[slot] then
      local other = halves[item.key]
      if other then
        local from, to = slot, other
        if now[from].qty > now[to].qty then from, to = to, from end
        local room = now[to].max - now[to].qty
        return from, to, room < now[from].qty and room or nil
      end
      halves[item.key] = slot
    end
  end

  local spare = {} -- [id] = slots with one that belongs somewhere else
  for slot = 1, SLOTS do
    local id = Id(now[slot])
    if id and id ~= Id(plan[slot]) and not busy[slot] then
      spare[id] = spare[id] or {}
      table.insert(spare[id], slot)
    end
  end
  -- best is a swap that puts both in place, then a free slot, then any other swap
  local from, to, most = nil, nil, 0
  for slot = 1, SLOTS do
    local want = Id(plan[slot])
    if want and want ~= Id(now[slot]) and not busy[slot] then
      for _, source in ipairs(spare[want] or {}) do
        local score = now[slot] and (Id(now[slot]) == Id(plan[source]) and 3 or 1) or 2
        if score > most then from, to, most = source, slot, score end
      end
    end
  end
  if from and now[to] and now[to].key == now[from].key then
    -- a full stack and a half one of the same: hand over the difference
    if now[from].qty < now[to].qty then from, to = to, from end
    return from, to, now[from].qty - now[to].qty
  end
  return from, to
end

-- change now to what it will be after that move
local function Apply(now, from, to, n)
  local a, b = now[from], now[to]
  if b and a.key == b.key then
    n = n or a.qty
    now[from], now[to] = With(a, a.qty - n), With(b, b.qty + n)
  else
    now[from], now[to] = b, a
  end
end

-- for the Sort bank page: { now, plan, legend, moves }, or nil while the items are loading
function ns.SortPreview(tab)
  local now = Read(tab)
  if not now then return nil end
  local ids = {}
  for slot = 1, SLOTS do ids[slot] = now[slot] and now[slot].id .. now[slot].order[2] or "" end
  ids = tab .. " " .. table.concat(ids, " ")
  if preview and preview.ids == ids then return preview end -- the page asks a few times a second
  local plan, legend = Plan(now)
  local moves, state = 0, {}
  for slot, item in pairs(now) do state[slot] = item end
  local from, to, n = NextMove(state, plan, {})
  while from do
    moves = moves + 1
    Apply(state, from, to, n)
    from, to, n = NextMove(state, plan, {})
  end
  preview = { ids = ids, now = now, plan = plan, legend = legend, moves = moves }
  return preview
end

-- how sorting this tab ended, or nil once that's old news: it was sorted then but isn't now, or the other way around
function ns.SortNote(tab, sorted) return note and note.tab == tab and note.sorted == sorted and note.why or nil end

-- why this tab can't be sorted, or nil if it can. t comes from ns.BankTabs()
function ns.CantSort(t)
  if not ns.BankReady() then return "Open the guild bank first." end
  if t.protected then return "Protected, so it's never touched." end
  local _, _, _, canDeposit, limit, left = GetGuildBankTabInfo(t.tab)
  if not canDeposit or limit == 0 then return "Your rank can't move items in this tab." end
  if left == 0 then return "No withdrawals left today for that tab." end
end

function ns.StopSort(why, sorted)
  if not sort then return end
  note = why and { tab = sort.tab, why = why, sorted = sorted or false }
  sort = nil
  ClearCursor()
  if why then ns.Print(why) end
  ns.CheckBank()
  ns.Changed()
end

-- the bank only takes so many moves at a time, and doesn't say how many. past that, the item stays on the
-- cursor. so try again, slower each time it says no, and faster again when it says yes
local FASTEST, SLOWEST = 0.1, 0.5 -- seconds between two tries
local MANY = 4 -- moves on their way at once
local LOST = 3 -- seconds until a move that didn't show up is lost
local GIVE_UP = 20 -- seconds without a single move showing up

-- hard rule: nothing in the guild bank ever gets deleted. so never leave an item on the cursor either,
-- one wrong click with it could be enough. returns if the bank took the move, nil if there was nothing to pick up
local function Move(this, from, to, n)
  if GetCursorInfo() then ClearCursor() end
  if n then SplitGuildBankItem(this.tab, from, n) else PickupGuildBankItem(this.tab, from) end
  -- CursorHasItem doesn't notice guild bank items, this does
  if not GetCursorInfo() then return nil end
  PickupGuildBankItem(this.tab, to)
  if not GetCursorInfo() then return true end
  ClearCursor()
  return false
end

-- goes through what we sent. now becomes what it will be once all of that is there.
-- returns how many are still on their way, and the slots to keep off
local function CheckSent(this, now)
  local time, count, busy = GetTime(), 0, {}
  for slot, item in pairs(now) do busy[slot] = item.locked or nil end -- somebody's moving it, maybe us
  for move in pairs(this.sent) do
    local from, to = now[move.from], now[move.to]
    local locked, age = busy[move.from] or busy[move.to], time - move.t
    if not locked and Id(from) == Id(move.a) and Id(to) == Id(move.b) then
      this.sent[move], this.last, this.landed = nil, time, this.landed + 1
      if move.refused then this.yes, this.wait = time, math.max(this.wait * 0.5, FASTEST) end
    elseif move.refused and not locked then
      this.sent[move] = nil
    elseif age > LOST and not locked or age > GIVE_UP then
      -- one at a time from here on. and if it was two stacks of the same, maybe they just don't join
      this.sent[move], this.many, this.wait = nil, 1, SLOWEST
      if move.joins then
        loose[move.joins] = this.refused[move.joins]
        this.refused[move.joins] = true
      end
    else
      count = count + 1
      now[move.from], now[move.to] = move.a, move.b
      busy[move.from], busy[move.to] = true, true
      if age > LOST / 2 and time - this.asked > LOST / 2 then
        this.asked = time
        QueryGuildBankTab(this.tab)
      end
    end
  end
  return count, busy
end

-- looks at the real tab each time, so it doesn't matter if somebody else takes something or adds something
local function Step(this)
  if InCombatLockdown() then return ns.StopSort("Can't sort in combat.") end
  local time = GetTime()
  if time - this.last > GIVE_UP then
    return ns.StopSort(("The bank isn't answering, after %d moves in %d seconds. Click Sort to go on."):format(this.landed, time - this.start))
  end
  local now = Read(this.tab)
  if not now then return end
  local landed = this.landed
  local count, busy = CheckSent(this, now)
  if this.landed > landed then ns.Changed() end
  if count >= this.many then return end

  local from, to, n = NextMove(now, (Plan(now)), busy)
  if not from then
    if not next(busy) then
      ns.StopSort(("%s is sorted. %d moves in %d seconds."):format(this.name, this.landed, time - this.start), true)
    end
    return
  end
  local took = Move(this, from, to, n)
  if took then
    this.yes, this.wait = time, math.max(this.wait * 0.7, FASTEST)
  else
    -- still no after a few seconds? then asking less often may help
    this.wait = math.min(this.wait * 2, time - this.yes > 4 and 2 or SLOWEST)
    if took == nil then return end
  end
  -- a refused one stays on the list until its slots are free again, in case the bank took it after all
  local joins = now[to] and now[to].key == now[from].key and now[from].key
  Apply(now, from, to, n)
  this.sent[{ from = from, to = to, a = now[from], b = now[to], joins = joins, t = time, refused = not took }] = true
end

local function Run(this)
  if sort ~= this then return end
  Step(this)
  C_Timer.After(this.wait, function() Run(this) end)
end

function ns.SortTab(t)
  local why = ns.CantSort(t)
  if why then ns.Print(why) return end
  if sort then return end
  if ns.Taking() then ns.Print("Still taking items out. Try again in a moment.") return end
  wipe(loose)
  note = nil
  -- the bank only reports changes in the tab it shows
  if GetCurrentGuildBankTab() ~= t.tab then
    SetCurrentGuildBankTab(t.tab)
    QueryGuildBankTab(t.tab)
  end
  local time = GetTime()
  sort = {
    tab = t.tab, name = t.name, wait = FASTEST, many = MANY,
    sent = {}, -- [move] = true, the ones on their way: { from, to, a, b, joins, t, refused }. a and b are what ends up in from and to
    refused = {}, -- [key] = true for stacks that didn't join once
    landed = 0, start = time,
    last = time, yes = time, asked = time, -- when a move last showed up, when the bank last took one, when we last asked for the tab
  }
  ns.Changed()
  Run(sort)
end
