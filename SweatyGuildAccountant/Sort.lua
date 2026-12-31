-- tidies up the guild bank, one tab at a time. every kind of item gets its own columns, and it all sits on the right:
-- new stuff drops into the first free slot from the left. unless you painted squares: a kind you painted some for
-- fills those first, and reserved ones are left alone, except for what was in there before
local _, ns = ...

local ROWS, COLUMNS, SLOTS = ns.ROWS, ns.COLUMNS, ns.SLOTS
local KEEP_FREE = 2 -- columns to leave empty on the left, if it fits

-- left to right, until you drag them around. { name, color, kin }. too many kinds for the columns? kin share one
-- first. the names are saved, so renaming one forgets where you put it
local GROUPS = {
  { "Potions and elixirs", "3fe0d0", 1 }, { "Food and bandages", "a9e34b", 1 }, { "Other consumables", "b197fc", 1 },
  { "Recipes", "ffd43b", 2 },
  { "Trade goods", "51cf66", 3 },
  { "Weapons", "ffc9c9", 4 }, { "Armor", "748ffc", 4 },
  { "Bags", "c49a6c", 5 }, { "Pets and mounts", "ffa94d", 5 }, { "Everything else", "ced4da", 5 },
  { "Writs and waylaid", "38bdf8", 6 }, { "Quest, raid and keys", "f06bf0", 6 },
}
local COLOR, KIN = {}, {}
for _, group in ipairs(GROUPS) do COLOR[group[1]], KIN[group[1]] = group[2], group[3] end

local C = Enum.ItemClass
local KINDS = { -- [class] = group
  [C.Consumable] = "Other consumables", [C.ItemEnhancement] = "Other consumables", [C.Recipe] = "Recipes",
  [C.Tradegoods] = "Trade goods", [C.Reagent] = "Trade goods", [C.Gem] = "Trade goods",
  [C.Weapon] = "Weapons", [C.Projectile] = "Weapons", [C.Armor] = "Armor",
  [C.Container] = "Bags", [C.Quiver] = "Bags",
}
local SUBKINDS = { -- [class][subclass] = group. the game mixes up the other consumables: oils, stones, poisons, bombs
  [C.Consumable] = {
    "Potions and elixirs", "Potions and elixirs", "Potions and elixirs", "Potions and elixirs", -- and flasks, scrolls
    "Food and bandages", [7] = "Food and bandages",
  },
  -- 1 is candles and runes for spells
  [C.Miscellaneous] = { "Trade goods", "Pets and mounts", [5] = "Pets and mounts" },
}

-- looks like junk or a trade good, but it's from a raid or a dungeon and somebody will want it. the game marks quest
-- items and most keys itself, these it doesn't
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

-- writs and waylaid crates. for the game they're consumables or quest items
local WRITS = {}
for _, ids in ipairs({
  { 22568, 22568 }, { 22600, 22626 }, { 248206, 248206 }, { 262887, 262890 }, { 264011, 264160 }, -- writs, sealed too
  { 248549, 248549 }, { 248682, 248699 }, { 248702, 248713 }, -- crates
}) do
  for id = ids[1], ids[2] do WRITS[id] = true end
end

-- "Greater Healing Potion" and "Healing Potion" do the same thing
local STRENGTH = {
  Minor = "", Lesser = "", Greater = "", Great = "", Superior = "", Super = "", Major = "", Mighty = "",
}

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

local order, place, preview = {}, {}, nil -- the groups from left to right, and [group] = 1 for the first
local whose -- the guild that's from

-- your order, and at the end the groups it doesn't have yet
local function Arrange()
  order, place, preview, whose = {}, {}, nil, ns.GuildSettings()
  local function Add(name)
    if not COLOR[name] or place[name] then return end
    order[#order + 1] = name
    place[name] = #order
  end
  for _, name in ipairs(whose.sortOrder or {}) do Add(name) end
  for _, group in ipairs(GROUPS) do Add(group[1]) end
end
-- the game tells you late which guild you're in
local function CheckOrder() if whose ~= ns.GuildSettings() then Arrange() end end

-- this group takes the place of that one, and that one makes room
function ns.MoveGroup(name, target)
  CheckOrder()
  local guild, from, to = ns.Guild(), place[name], place[target]
  if not guild or from == to or ns.Sorting() then return end
  table.insert(order, to, table.remove(order, from))
  guild.sortOrder = order
  Arrange()
  ns.Changed()
end

function ns.ResetGroups()
  local guild = ns.Guild()
  if not guild or ns.Sorting() then return end
  guild.sortOrder = nil
  Arrange()
  ns.Changed()
end

-- what you can paint a square with: { { name, color } }
function ns.Brushes()
  CheckOrder()
  local list = { { name = ns.RESERVED, color = "ff5050" } }
  for _, name in ipairs(order) do list[#list + 1] = { name = name, color = COLOR[name] } end
  return list
end

-- the order inside a group. Type is by what it does
ns.SORT_BY = { "Type", "Value", "Rarity" }

-- the one it has already turns around
function ns.SetSortBy(by)
  local guild = ns.Guild()
  if not guild or ns.Sorting() then return end
  guild.sortBack = by == guild.sortBy and not guild.sortBack
  guild.sortBy, preview = by, nil
  ns.Changed()
end

-- where its arrow points, same as in the lists: up from a to z, down with the most first
function ns.SortsUp()
  local guild = ns.GuildSettings()
  return (guild.sortBy == "Type") ~= (guild.sortBack or false)
end

-- the side a group fills up from, inside its own squares. the groups stay where they are
ns.ALIGN = { "Left", "Right", "Top", "Bottom" }

function ns.SetAlign(side)
  local guild = ns.Guild()
  if not guild or ns.Sorting() then return end
  guild.align, preview = side, nil
  ns.Changed()
end

-- what one of them is worth: the usual price, or the vendor's if that's more
function ns.Value(link)
  local worth = ns.Worth(link)
  return math.max(worth.usual or worth.now or 0, worth.vendor)
end

-- much of what you collect for a quest or a reputation the game just calls junk, but it isn't gray and it stacks
local function LooksSpecial(id)
  if WRITS[id] then return false end
  local _, _, quality, _, _, _, _, stack, _, _, _, class, sub, bind = C_Item.GetItemInfo(id)
  return class == C.Questitem or class == C.Key or bind == 4 or SPECIAL[id] -- 4 is a quest item too
    or class == C.Miscellaneous and sub == 0 and quality > 0 and stack > 1 or false
end

-- goes with the quest and raid stuff? what you said counts first
local function IsSpecial(id)
  local yours = ns.GuildSettings().special[id]
  if yours ~= nil then return yours end
  return LooksSpecial(id)
end

function ns.IsSpecial(link) return IsSpecial(ns.ItemID(link)) end

local function Group(id, class, sub)
  if IsSpecial(id) then return "Quest, raid and keys" end
  if WRITS[id] then return "Writs and waylaid" end
  return SUBKINDS[class] and SUBKINDS[class][sub] or KINDS[class] or "Everything else"
end

-- in or out of the quest and raid stuff, if we got it wrong
function ns.ToggleSpecial(link)
  local id, guild = ns.ItemID(link), ns.Guild()
  if not id or not guild or not C_Item.GetItemInfo(id) or ns.Sorting() then return end
  local yours = not IsSpecial(id)
  if yours == LooksSpecial(id) then yours = nil end -- back to where it was
  guild.special[id], preview = yours, nil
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

-- [slot] = { id, key, link, icon, qty, locked, max, quality, group, color, order }. nil while it's still loading. what
-- the guild keeps comes in a second table, so sorting never even sees it
local function Read(tab)
  CheckOrder()
  local now, reserved, by = {}, {}, whose.sortBy
  for slot = 1, SLOTS do
    local icon, qty, locked, link = ns.BankSlot(tab, slot)
    if icon then
      if not link then return nil end
      local name, _, quality, level, _, _, _, max, equip, _, _, class, sub = C_Item.GetItemInfo(link)
      if not name then return nil end
      local group = Group(ns.ItemID(link), class, sub)
      local best = by == "Rarity" and quality or by == "Value" and ns.Value(link) or 0
      if whose.sortBack then best = -best end
      local key = ns.ItemKey(link)
      local into = ns.IsKept(tab, slot, key, qty) and reserved or now
      into[slot] = With({ key = key or link, link = link, icon = icon, locked = locked, max = max or 1,
        quality = quality, group = group, color = COLOR[group],
        order = { place[group], -best, class, sub, Purpose(class, sub, name, equip or ""), level or 0, name },
      }, qty or 1)
    end
  end
  return now, reserved
end

-- { [slot] = true } for the reserved squares: things only ever leave those. and how many others there are
local function Shut(paint)
  local shut, room = {}, SLOTS
  for slot, name in pairs(paint) do
    if name == ns.RESERVED then shut[slot], room = true, room - 1 end
  end
  return shut, room
end

local function Before(a, b)
  local back = whose.sortBack and whose.sortBy == "Type"
  for i = 1, #a.order do
    local x, y = a.order[i], b.order[i]
    if back and i > 1 then x, y = y, x end -- never the groups
    if x ~= y then return x < y end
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

-- no room for what has to leave the reserved squares? then all of it stays, and this returns how many stacks too many
-- there are
local function Crowded(now, reserved, shut, room)
  local extra = #Stacks(now) - room
  if extra <= 0 then return nil end
  for slot in pairs(shut) do reserved[slot], now[slot] = now[slot] or reserved[slot], nil end
  return extra
end

-- give each block { name, kin, stacks } columns of its own, the last one on the far right. columns = the squares to
-- use, for each column. returns how many stay free on the left (-1 if it doesn't fit), and the squares of each block
local function Spread(blocks, columns)
  local free, places = #columns, {}
  for i = #blocks, 1, -1 do
    local last, left = free, blocks[i].stacks
    while left > 0 do
      if free == 0 then return -1 end
      left, free = left - #columns[free], free - 1
    end
    places[i] = {}
    for c = free + 1, last do
      for _, slot in ipairs(columns[c]) do table.insert(places[i], slot) end
    end
  end
  return free, places
end

-- too wide: neighbours move in together, the ones that save a column first
local function Squeeze(blocks, columns, least)
  local free, places = Spread(blocks, columns)
  while free < least do
    local best, most
    for i = 1, #blocks - 1 do
      local a, b = blocks[i], blocks[i + 1]
      local saved = Columns(a.stacks) + Columns(b.stacks) - Columns(a.stacks + b.stacks)
      local score = saved * 100 + (a.kin == b.kin and 50 or 0) + Gap(a.stacks) + Gap(b.stacks)
      if not most or score > most then best, most = i, score end
    end
    blocks[best].stacks = blocks[best].stacks + table.remove(blocks, best + 1).stacks
    free, places = Spread(blocks, columns)
  end
  return places
end

-- [name] = its painted squares, the ones without paint for each column, and how many those are
local function Squares(paint, shut)
  local painted, columns, room = {}, {}, 0
  for column = 0, COLUMNS - 1 do
    local squares = {}
    for slot = column * ROWS + 1, (column + 1) * ROWS do
      local name = paint[slot]
      if COLOR[name] then
        painted[name] = painted[name] or {}
        table.insert(painted[name], slot)
      elseif not shut[slot] then
        table.insert(squares, slot)
      end
    end
    if #squares > 0 then columns[#columns + 1], room = squares, room + #squares end
  end
  return painted, columns, room
end

-- the squares of a group in the order they fill up
local function Align(squares)
  local align = whose.align
  local function Nth(slot)
    local column, row = math.floor((slot - 1) / ROWS), (slot - 1) % ROWS
    if align == "Top" then return row * COLUMNS + column end
    if align == "Bottom" then return -row * COLUMNS + column end
    return (align == "Right" and -column or column) * ROWS + row
  end
  table.sort(squares, function(a, b) return Nth(a) < Nth(b) end)
end

-- one more stack at the end of a list of { name, color, kin, stacks }
local function Count(list, item)
  local last = list[#list]
  if not last or last.name ~= item.group then
    last = { name = item.group, color = item.color, kin = KIN[item.group], stacks = 0 }
    list[#list + 1] = last
  end
  last.stacks = last.stacks + 1
end

-- where everything goes: [slot] = item, and { { name, color, stacks } } from left to right. the third is [slot] =
-- name, what those squares would be painted with
local function Plan(now, paint, shut)
  local plan, legend, areas, own, rest, blocks = {}, {}, {}, {}, {}, {} -- own = [name] = its squares without paint
  local painted, columns, room = Squares(paint, shut)
  for _, squares in pairs(painted) do Align(squares) end
  for _, item in ipairs(Stacks(now)) do
    Count(legend, item)
    local squares = painted[item.group]
    if squares and squares[1] then plan[table.remove(squares, 1)] = item else rest[#rest + 1] = item end
  end
  -- not enough room next to the paint? the last ones go in squares that another kind leaves empty
  for _, group in ipairs(GROUPS) do
    for _, slot in ipairs(painted[group[1]] or {}) do
      if #rest > room then plan[slot] = table.remove(rest) end
    end
  end

  for _, item in ipairs(rest) do Count(blocks, item) end
  local least = math.min(KEEP_FREE, (Spread({ { stacks = #rest } }, columns)))
  local places, i = Squeeze(blocks, columns, least), 0
  for b, block in ipairs(blocks) do
    for n, slot in ipairs(places[b]) do
      local name = rest[i + math.min(n, block.stacks)].group
      areas[slot], own[name] = name, own[name] or {}
      table.insert(own[name], slot)
    end
    i = i + block.stacks
  end
  for _, squares in pairs(own) do Align(squares) end
  for _, item in ipairs(rest) do plan[table.remove(own[item.group], 1)] = item end
  return plan, legend, areas
end

-- fill up a half-empty stack: from, to, and how many of it
local function JoinHalves(now, busy, shut)
  local halves = {}
  for slot = 1, SLOTS do
    local item = now[slot]
    if item and item.qty < item.max and not loose[item.key] and not busy[slot] then
      local other = halves[item.key]
      if other and not (shut[slot] and shut[other]) then
        local from, to = slot, other
        if shut[to] or not shut[from] and now[from].qty > now[to].qty then from, to = to, from end
        local room = now[to].max - now[to].qty
        return from, to, room < now[from].qty and room or nil
      end
      halves[item.key] = slot
    end
  end
end

-- the next move: from, to, and how many of it (nil for the whole stack). nil when it's done.
-- busy = [slot] = true for the ones to keep off, shut = the same for the ones nothing may go into
local function NextMove(now, plan, busy, shut)
  local from, to, n = JoinHalves(now, busy, shut)
  if from then return from, to, n end

  local spare = {} -- [id] = slots with one that belongs somewhere else
  for slot = 1, SLOTS do
    local id = Id(now[slot])
    if id and id ~= Id(plan[slot]) and not busy[slot] then
      spare[id] = spare[id] or {}
      table.insert(spare[id], slot)
    end
  end
  -- best is a swap that puts both in place, then a free slot, then any other swap
  local most = 0
  for slot = 1, SLOTS do
    local want = Id(plan[slot])
    if want and want ~= Id(now[slot]) and not busy[slot] then
      for _, source in ipairs(spare[want] or {}) do
        local score = now[slot] and (Id(now[slot]) == Id(plan[source]) and 3 or 1) or 2
        if now[slot] and shut[source] then score = 0 end -- no swaps with a reserved square
        if score > most then from, to, most = source, slot, score end
      end
    end
  end
  if from and now[to] and now[to].key == now[from].key then
    -- a full stack and a half one of the same: hand over the difference
    if now[from].qty < now[to].qty then from, to = to, from end
    return from, to, now[from].qty - now[to].qty
  end
  if from or next(busy) then return from, to end
  -- something has to leave a reserved square, but not to its own place yet: any free slot will do for now
  for slot in pairs(shut) do from = now[slot] and slot or from end
  for slot = 1, SLOTS do
    if from and not now[slot] and not shut[slot] then return from, slot end
  end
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

-- for the Sort bank page: { now, reserved, plan, legend, moves, extra = see Crowded }, or nil while the items load
function ns.SortPreview(tab)
  local now, reserved = Read(tab)
  if not now then return nil end
  local paint, ids = ns.Paint(tab), {}
  for slot = 1, SLOTS do
    local item = now[slot] or reserved[slot]
    ids[slot] = (item and item.id .. item.order[2] .. (now[slot] and "" or "r") or "") .. (paint[slot] or "")
  end
  ids = tab .. " " .. table.concat(ids, " ")
  if preview and preview.ids == ids then return preview end -- the page asks a few times a second
  local shut, room = Shut(paint)
  local extra = Crowded(now, reserved, shut, room)
  local plan, legend = Plan(now, paint, shut)
  local moves, state = 0, {}
  for slot, item in pairs(now) do state[slot] = item end
  local from, to, n = NextMove(state, plan, {}, shut)
  while from do
    moves = moves + 1
    Apply(state, from, to, n)
    from, to, n = NextMove(state, plan, {}, shut)
  end
  preview = { ids = ids, now = now, reserved = reserved, plan = plan, legend = legend, moves = moves, extra = extra }
  return preview
end

-- paint the tab the way it gets sorted without any paint. reserved squares stay
function ns.AutoPaint(tab)
  local now, reserved = Read(tab)
  if not now then return end
  local paint = {}
  for slot, name in pairs(ns.Paint(tab)) do
    if name == ns.RESERVED then paint[slot] = name end
  end
  local shut, room = Shut(paint)
  Crowded(now, reserved, shut, room)
  for slot, name in pairs((select(3, Plan(now, paint, shut)))) do paint[slot] = name end
  ns.SetPaint(tab, paint)
end

-- the same paint, but with these squares moved over and painted with name. returns that and how many slots over.
-- they stop at the edge and at reserved squares. other paint they land on trades places with them
function ns.MovePaint(paint, name, squares, columns, rows)
  local left, right, top, bottom = COLUMNS, 0, ROWS, 0
  for slot in pairs(squares) do
    local column, row = math.floor((slot - 1) / ROWS), (slot - 1) % ROWS
    left, right = math.min(left, column), math.max(right, column)
    top, bottom = math.min(top, row), math.max(bottom, row)
  end
  columns = math.max(-left, math.min(COLUMNS - 1 - right, columns))
  rows = math.max(-top, math.min(ROWS - 1 - bottom, rows))

  local function Blocked(by)
    for slot in pairs(squares) do
      if paint[slot + by] == ns.RESERVED and name ~= ns.RESERVED then return true end
    end
  end
  local by = columns * ROWS + rows
  while columns ~= 0 and Blocked(by) do
    columns = columns - (columns > 0 and 1 or -1)
    by = columns * ROWS + rows
  end
  if by == 0 or Blocked(by) then return CopyTable(paint), 0 end

  local moved, new = {}, CopyTable(paint)
  for slot in pairs(squares) do moved[slot + by], new[slot] = true, nil end
  for slot in pairs(moved) do
    if paint[slot] and not squares[slot] then
      local free = slot
      repeat free = free - by until not moved[free]
      new[free] = paint[slot]
    end
    new[slot] = name
  end
  return new, by
end

-- how sorting this tab ended, or nil once that's old news: it was sorted then but isn't now, or the other way around
function ns.SortNote(tab, sorted)
  return note and note.tab == tab and note.sorted == sorted and note.why or nil
end

-- why this tab can't be sorted, or nil if it can. t comes from ns.BankTabs()
function ns.CantSort(t)
  if t.protected then return "Protected, so it's never touched." end
  if t.locked then return "Your rank can't move items in this tab." end
  if not ns.BankReady() then return "Open the guild bank first." end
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

-- the bank only takes so many moves at a time, and doesn't say how many. past that, the item stays on the cursor. so
-- try again, slower each time it says no, and faster again when it says yes
local FASTEST, SLOWEST = 0.1, 0.5 -- seconds between two tries
local MANY = 4 -- moves on their way at once
local LOST = 3 -- seconds until a move that didn't show up is lost
local GIVE_UP = 20 -- seconds without a single move showing up

-- hard rule: nothing in the guild bank ever gets deleted. so never leave an item on the cursor either, one wrong click
-- with it could be enough. returns if the bank took the move, nil if there was nothing to pick up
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

-- goes through what we sent. now becomes what it will be once all of that is there. returns how many are still on
-- their way, and the slots to keep off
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
    return ns.StopSort(("The bank isn't answering, after %d moves in %d seconds. Click Sort to go on."):format(
      this.landed, time - this.start))
  end
  local now, reserved = Read(this.tab)
  if not now then return end
  ns.CheckStrays(this.tab)
  local landed = this.landed
  local count, busy = CheckSent(this, now)
  if this.landed > landed then ns.Changed() end
  if count >= this.many then return end

  local paint = ns.Paint(this.tab)
  local shut, room = Shut(paint)
  Crowded(now, reserved, shut, room)
  local from, to, n = NextMove(now, (Plan(now, paint, shut)), busy, shut)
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
  ns.ForgetSteps(t.tab)
  -- the bank only reports changes in the tab it shows
  if GetCurrentGuildBankTab() ~= t.tab then
    SetCurrentGuildBankTab(t.tab)
    QueryGuildBankTab(t.tab)
  end
  local time = GetTime()
  sort = {
    tab = t.tab, name = t.name, wait = FASTEST, many = MANY,
    -- [move] = true for the ones on their way: { from, to, a, b, joins, t, refused }. a and b end up in from and to
    sent = {},
    refused = {}, -- [key] = true for stacks that didn't join once
    landed = 0, start = time,
    last = time, yes = time, asked = time, -- a move showed up, the bank took one, we asked for the tab
  }
  ns.Changed()
  Run(sort)
end
