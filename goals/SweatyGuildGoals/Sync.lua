-- somebody else's list and yours become one: from a guildmate's addon, a backup, or old guild chat. it only adds
-- what you missed, what you saw yourself stays
--   books = { goals = { { id, name, .. } }, gifts = { .. }, told = { lines from the bank's log } }
local _, ns = ...
local time = GetServerTime

local MINUTE, HOUR, DAY = 60, 3600, 86400

-- what goes over. the rest is only about you
local GOAL = { id = "number", name = "string", day = "number", gold = "number", items = "table", order = "table",
  since = "number", over = "number" }
local GIFT = { words = "string", by = "string", both = "number", nobank = "boolean", has = "string", sure = "boolean",
  assigned = "boolean", loose = "boolean" }
local LINE = { tab = "number", kind = "string", net = "number", from = "table" } -- net = how much of it is a gift
for _, key in ipairs({ "t", "item", "qty", "copper", "goal", "was", "moved", "cancelled", "changed" }) do
  GIFT[key], LINE[key] = "number", "number"
end
GIFT.who, LINE.who = "string", "string"

local function Copy(r, kinds)
  local copy = {}
  for key, kind in pairs(kinds) do if type(r[key]) == kind then copy[key] = r[key] end end
  return copy
end
local function Key(r)
  local words = r.item == nil and r.copper == nil and r.words
  return strjoin("|", tostringall(r.who:lower(), r.item, r.qty, r.copper, words))
end
local function Each(books, fn) -- the gifts come first
  for _, r in ipairs(books.gifts) do if r.who then fn(r, false) end end
  for _, r in ipairs(books.told) do fn(r, true) end
end

-- what somebody else can use. only = the ones you want, { [it] = true }
local function Pack(guild, only)
  local books, goals, used, number = { goals = {}, gifts = {}, told = {} }, {}, {}, {}
  for _, goal in ipairs(guild.goals) do if goal.seen then goals[#goals + 1] = goal end end
  local function Add(list, r, kinds)
    local copy = Copy(r, kinds)
    list[#list + 1], used[r.goal or 0], used[r.was or 0] = copy, true, true
    return copy
  end
  local function Gift(i)
    local gift = guild.gifts[i]
    if gift and not number[i] then
      local copy = Add(books.gifts, gift, GIFT)
      if gift.both == true then copy.both = gift.t end
      if gift.item or gift.copper then copy.words = nil end
      number[i] = #books.gifts
    end
    return number[i] or 0
  end
  for i, gift in ipairs(guild.gifts) do if not only or only[gift] then Gift(i) end end
  local lines, left, tabs = ns.Deposits(guild)
  for _, line in ipairs(lines) do
    if (not only or only[line]) and left[line] > 0 and ns.IsFor(goals, line) then
      local copy = Add(books.told, line, LINE)
      copy.tab, copy.net, copy.from = tabs[line], left[line], line.from and {}
      for i in pairs(line.from or {}) do copy.from[Gift(i)] = true end
    end
  end
  for _, goal in ipairs(goals) do if used[goal.id] then books.goals[#books.goals + 1] = Copy(goal, GOAL) end end
  return books
end

-- it can come from anybody, so only what makes sense
local function Checked(books)
  local good = { goals = {}, gifts = {}, told = {} }
  local function IsReal(r) return r.t and r.who and r.t < time() + HOUR and (r.qty or r.copper or 0) > 0
    and (r.item or r.copper or r.words) end
  for _, goal in ipairs(books.goals) do
    goal = Copy(goal, GOAL)
    local items, order = {}, {}
    for id, n in pairs(goal.items or {}) do if type(id) == "number" and type(n) == "number" then items[id] = n end end
    for _, id in ipairs(goal.order or {}) do if items[id] then order[#order + 1] = id end end
    goal.name, goal.items, goal.order = goal.name or "", items, order
    if goal.id and goal.day then table.insert(good.goals, goal) end
  end
  for i, gift in ipairs(books.gifts) do
    gift = Copy(gift, GIFT)
    good.gifts[i] = IsReal(gift) and gift or {} -- a line's from has their numbers
  end
  for _, line in ipairs(books.told) do
    line = Copy(line, LINE)
    line.kind = "deposit"
    if IsReal(line) and line.tab and line.net and (line.item or line.copper) then table.insert(good.told, line) end
  end
  return good
end

-- when they said it themselves, and when somebody else did
local function Times(gift)
  local both = gift.both == true and gift.t or gift.both or nil
  if gift.by and gift.by ~= gift.who then return both, gift.t end
  return gift.t, both
end
-- two addons heard the same line. a bit later if it waited in somebody's chat box
local function IsSame(a, b)
  local function Apart(x, y, most)
    local gap = x and y and math.abs(x - y)
    return gap and gap <= most and gap
  end
  local a1, a2 = Times(a)
  local b1, b2 = Times(b)
  return Apart(a1, b1, MINUTE) or Apart(a2, b2, a.by == b.by and HOUR or MINUTE)
end
-- one heard !donate, and the other one !donated. see Twin in Gifts.lua
local function IsTwin(a, b)
  local a1, a2 = Times(a)
  local b1, b2 = Times(b)
  if a.both or b.both or not a1 == not b1 then return false end
  local later = (a2 or b2) - (a1 or b1)
  return later <= 7 * DAY and later >= -DAY and math.abs(later)
end

-- known[their one] = yours. each one once, the closest first
local function PairUp(theirs, mine, With, known)
  local lists, taken = {}, {}
  for _, r in ipairs(mine) do
    local key = Key(r)
    lists[key] = lists[key] or {}
    table.insert(lists[key], r)
  end
  for _, r in pairs(known) do taken[r] = true end
  for _, their in ipairs(theirs) do
    local best, least = nil, math.huge
    for _, r in ipairs(their.who and not known[their] and lists[Key(their)] or {}) do
      local far = not taken[r] and With(r, their)
      if far and far < least then best, least = r, far end
    end
    if best then known[their], taken[best] = best, true end
  end
end
local function Compare(guild, books)
  local goals, known = {}, {}
  for _, goal in ipairs(books.goals) do
    for _, mine in ipairs(guild.goals) do
      if mine.day == goal.day and ns.CleanName(mine.name) == ns.CleanName(goal.name)
        and (not goals[goal.id] or not mine.over) then goals[goal.id] = mine.id end
    end
  end
  PairUp(books.gifts, guild.gifts, IsSame, known)
  PairUp(books.gifts, guild.gifts, IsTwin, known)
  local lines, _, tabs = ns.Deposits(guild)
  PairUp(books.told, lines, function(mine, their)
    return tabs[mine] == their.tab and ns.SameLine(mine, their) and math.abs(mine.t - their.t)
  end, known)
  return known, goals
end

-- Theirs(mine, their) = does it count what they did with it. now = you picked that just now. returns how many are
-- new, and how many changed
local function Merge(guild, books, known, goals, Theirs, now)
  local new, changed = 0, 0
  local function Goal(id)
    for _, goal in ipairs(id and not goals[id] and books.goals or {}) do
      -- it isn't in the guild info, so it's over
      if goal.id == id then
        goal.id, goal.seen, goal.over = nil, true, goal.over or time()
        goals[id] = ns.AddGoal(guild, goal).id
      end
    end
    return id and goals[id]
  end
  local function Take(mine, their)
    for _, key in ipairs({ "cancelled", "moved", "assigned", "loose", "has", "sure", "changed" }) do
      mine[key] = their[key]
    end
    mine.goal, mine.was, mine.auto, mine.from = Goal(their.goal), Goal(their.was), nil, nil
    for i in pairs(their.from or {}) do
      for k, gift in ipairs(guild.gifts) do
        if gift == known[books.gifts[i] or 0] then
          mine.from = mine.from or {}
          mine.from[k] = true
        end
      end
    end
  end
  local function Said(mine, their)
    local a1, a2 = Times(mine)
    local b1, b2 = Times(their)
    local own = math.min(a1 or math.huge, b1 or math.huge)
    local other = math.min(a2 or math.huge, b2 or math.huge)
    mine.by = other < own and (mine.by or their.by) or nil
    mine.t, mine.both = math.min(own, other), math.max(own, other) < math.huge and math.max(own, other) or nil
    mine.has = mine.has or their.has
    if not mine.goal and not mine.loose and not mine.cancelled then mine.goal = goals[their.goal] end
  end
  Each(books, function(their, isLine)
    local mine = known[their]
    if not mine then
      mine = Copy(their, isLine and LINE or GIFT)
      mine.told = not isLine or nil
      known[their], new = mine, new + 1
      table.insert(isLine and guild.told or guild.gifts, mine)
      Take(mine, their)
      return
    end
    if isLine then mine.t = math.min(mine.t, their.t) else Said(mine, their) end
    if Theirs(mine, their) then
      local was = mine.goal
      changed = changed + 1
      Take(mine, their)
      if now then
        mine.changed, mine.cancelled = time(), mine.cancelled and time()
        if mine.goal ~= was then mine.was, mine.moved = was, time() end
      end
    end
  end)
  return new, changed
end

-- what's different: "cancelled", its goal, or who has it
local function Differs(mine, their, books, goals)
  if not mine.cancelled ~= not their.cancelled then return their.cancelled and "cancelled" or "not cancelled" end
  local other = their.goal and (goals[their.goal] or 0)
  if other ~= mine.goal and (their.net or other and mine.goal) then
    for _, goal in ipairs(books.goals) do if goal.id == their.goal then return "for " .. ns.GoalName(goal) end end
    return "unassigned"
  end
  if mine.has and their.has and mine.has:lower() ~= their.has:lower() then return their.has .. " has it" end
end

local function MergeInto(name, ...)
  ns.db.undo[name] = { t = time(), text = ns.BackupText(name) }
  ns.Log("merged into %s: %d new, %d changed", name, Merge(ns.db.guilds[name], ...))
  ns.Changed()
end

-- a backup next to what you have: how many gifts and bank lines are new, and differs = { { it, "what it says" } }.
-- Merge(theirs) puts it in, theirs = the backup's where they differ
function ns.LookIn(name, theirBooks)
  local guild, books = ns.db.guilds[name], Pack(theirBooks)
  local known, goals = Compare(guild, books)
  local found, other = { gifts = 0, lines = 0, differs = {} }, {}
  Each(books, function(their, isLine)
    local mine = known[their]
    local how = mine and Differs(mine, their, books, goals)
    if how then
      other[their] = true
      table.insert(found.differs, { their, how })
    elseif not mine then
      if isLine then found.lines = found.lines + 1 else found.gifts = found.gifts + 1 end
    end
  end)
  function found.Merge(theirs)
    MergeInto(name, books, known, goals, function(_, their) return theirs and other[their] end, true)
  end
  return found
end

-- gifts from a while ago. false when you have one of them already
function ns.AddLate(gifts)
  local guild, goals, known = ns.Guild(), {}, {}
  PairUp(gifts, guild.gifts, IsSame, known)
  PairUp(gifts, guild.gifts, IsTwin, known)
  if next(known) then return false end
  for _, goal in ipairs(guild.goals) do goals[goal.id] = goal.id end
  MergeInto(GetGuildInfo("player"), { goals = {}, gifts = gifts, told = {} }, known, goals, function() return false end)
  return true
end

-- guild chat was slower than the hidden message
function ns.WasTold(gift)
  for _, old in ipairs(ns.Guild().gifts) do
    if old.told and Key(old) == Key(gift) and IsSame(old, gift) then
      old.told = nil
      return old
    end
  end
end

-- somebody told you about it, and now you see it in the bank's log yourself
function ns.Settle(tab, line)
  local told = ns.Guild().told
  for i, r in ipairs(told) do
    if r.tab == tab and ns.SameLine(r, line) then
      for _, key in ipairs({ "goal", "was", "moved", "cancelled", "changed", "from" }) do line[key] = r[key] end
      line.t = math.min(line.t, r.t)
      table.remove(told, i)
      return true
    end
  end
  return false
end

-- the hidden messages between the addons in your guild. when you log in yours says what it has for each day. whoever
-- has something else answers with those days, and who has more than that sends the rest:
--   { ask = { [day] = a number for all of it } }
--   { books, days = the ones these books have everything for }
local PREFIX, PIECE = "SGG", 230
local queue, sending, tries, id = {}, false, 0, math.random(1, 9999)
local function Next()
  if #queue == 0 then
    sending = false
    return
  end
  local wait = 15
  if not C_ChatInfo.InChatMessagingLockdown() then
    local sent = C_ChatInfo.SendAddonMessage(PREFIX, queue[1], "GUILD") == 0
    wait, tries = sent and 0.5 or 5, sent and 0 or tries + 1
    if sent then table.remove(queue, 1) end
    if tries == 10 then
      ns.Log("sync: the game doesn't send it")
      queue, tries = {}, 0
    end
  end
  C_Timer.After(wait, Next)
end
local function Send(message)
  local text = ns.Pack(message)
  local n = math.ceil(#text / PIECE)
  id = id + 1
  for i = 1, n do
    queue[#queue + 1] = ("%d:%d:%d:%s"):format(id, i, n, text:sub((i - 1) * PIECE + 1, i * PIECE))
  end
  ns.Log("sync: to everybody, %s, %d pieces",
    message.ask and "what do you have" or message.days and "an answer" or "the rest", n)
  if not sending then
    sending = true
    Next()
  end
end

local function Day(r) return math.floor(r.t / DAY) end
local function Digest(books)
  local days = {}
  Each(books, function(r)
    local text, n = strjoin("|", tostringall(Key(r), r.t, r.both, r.tab, r.changed)), 0
    for i = 1, #text do n = (n * 33 + text:byte(i)) % 2147483648 end
    days[Day(r)] = ((days[Day(r)] or 0) + n) % 2147483648
  end)
  return days
end

local want, more = {}, {} -- [day] = true: somebody asked for it, [gift or line] = true: the others don't have it
local heard, waiting = 0, false
-- not everybody at once
local function Soon()
  if waiting then return end
  waiting = true
  C_Timer.After(math.random(20, 100) / 10, function()
    local guild = ns.Guild()
    waiting = false
    if time() - heard < 5 then Soon() return end -- somebody is still talking
    local only, days = more, next(want) and want or nil
    want, more = {}, {}
    if not guild or not days and not next(only) then return end
    for _, list in ipairs({ guild.gifts, (ns.Deposits(guild)) }) do
      for _, r in ipairs(list) do if days and days[Day(r)] then only[r] = true end end
    end
    local books = Pack(guild, only)
    if days or #books.gifts + #books.told > 0 then Send({ books = books, days = days }) end
  end)
end

-- you changed it, or saw it at the bank
function ns.Tell(r, changed)
  if changed then r.changed = time() end
  more[r] = true
  Soon()
end

local EDITS = 13 -- a rank's right to change the guild info
local function MayEdit(name)
  for i = 1, GetNumGuildMembers() or 0 do
    local who, _, rank = GetGuildRosterInfo(i)
    if who and ns.ShortName(who) == name then
      return rank == 0 or C_GuildInfo.GuildControlGetRankFlags(rank + 1)[EDITS] == true
    end
  end
  return false
end

local function Got(message, sender)
  local guild = ns.Guild()
  if type(message.ask) == "table" then
    local mine, n = Digest(Pack(guild)), 0
    for _, days in ipairs({ mine, message.ask }) do
      for day in pairs(days) do
        if mine[day] ~= message.ask[day] then want[day], n = true, n + 1 end
      end
    end
    ns.Log("sync: %s asks, %s", sender, n > 0 and "we have something else" or "we have the same")
    if n > 0 then Soon() end
    return
  end
  local ok, books = pcall(Checked, message.books)
  if not ok then return end
  local known, goals = Compare(guild, books)
  local can = MayEdit(sender)
  local new, changed = Merge(guild, books, known, goals, function(mine, their)
    return can and (their.changed or 0) > (mine.changed or 0)
  end)
  ns.Log("sync: %s has %d gifts and %d bank lines, %d are new, %d changed", sender, #books.gifts, #books.told,
    new, changed)
  local has = {}
  for their, mine in pairs(known) do
    local newer = ns.CanEdit() and (mine.changed or 0) > (their.changed or 0)
    has[mine], more[mine] = true, (newer or mine.t ~= their.t or mine.both ~= their.both) and true or nil
  end
  local days = type(message.days) == "table" and message.days or {}
  -- what they changed doesn't count for everybody, so you still answer as well
  for day in pairs((can or not ns.CanEdit()) and days or {}) do want[day] = nil end
  for _, list in ipairs({ guild.gifts, (ns.Deposits(guild)) }) do
    for _, mine in ipairs(list) do if days[Day(mine)] and not has[mine] then more[mine] = true end end
  end
  if next(more) then Soon() end
  if new + changed > 0 then ns.Changed() end
end

local parts = {} -- [who] = { id, n = how many pieces are here, [1] = .. }
ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
  if prefix ~= PREFIX or channel ~= "GUILD" or issecretvalue(text) or issecretvalue(sender) then return end
  sender = ns.ShortName(sender)
  local this, i, n, piece = text:match("^(%d+):(%d+):(%d+):(.*)$")
  if not this or sender == ns.Me() or not ns.Guild() then return end
  heard, i, n = time(), tonumber(i), tonumber(n)
  local got = parts[sender]
  if not got or got.id ~= this then got = { id = this, n = 0 } end
  parts[sender], got.n, got[i] = got, got.n + (got[i] and 0 or 1), piece
  if got.n < n then return end
  parts[sender], heard = nil, 0
  local message = ns.Unpack(table.concat(got, "", 1, n))
  if message then Got(message, sender) end
end)

local function Ask()
  if not IsInGuild() then return end
  if not ns.Guild() or ns.InfoState() == "loading" then C_Timer.After(10, Ask) return end -- the goals come from there
  Send({ ask = Digest(Pack(ns.Guild())) })
end
ns.On("PLAYER_LOGIN", function()
  C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
  C_Timer.After(20, Ask)
end)
