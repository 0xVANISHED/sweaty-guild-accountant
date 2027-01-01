-- the guild bank's log. the game only keeps the last 25 lines of each tab, so the new ones get copied:
--   guild.log[tab] = { { t, kind, who, item, qty } }, and guild.log[0] = { { t, kind, who, copper } }, oldest first
-- it only says "3 hours ago", so t can be up to an hour late. cancelled = when, from = { [number of a gift] = true } if
-- it was passed on
local _, ns = ...
local time = GetServerTime

local HOUR, DAY = 3600, 86400
local MONEY_LOG = (MAX_GUILDBANK_TABS or 8) + 1

-- the game calls a repair a withdrawal later on
local function Kind(line) return line.kind == "repair" and "withdraw" or line.kind end

-- months count as 30 days here, so old lines are less exact. names and items can still be loading
function ns.SameLine(old, new)
  return Kind(old) == Kind(new) and old.qty == new.qty and old.copper == new.copper
    and (not old.who or not new.who or old.who == new.who)
    and (not old.item or not new.item or old.item == new.item)
    and math.abs(old.t - new.t) <= (time() - new.t > 25 * DAY and 4 * DAY or 2 * HOUR)
end

-- the start of what the game shows is the end of what we saved, but it can turn two lines around later on, or put one
-- in between. returns { [number in lines] = saved line }, and the last number it knows
local NEAR = { 0, 1, -1, 2, -2 }
local function Match(saved, lines)
  local best, most, last = {}, 0, 0
  for first = #saved, math.max(1, #saved - #lines - 1), -1 do
    local known, used, at, n, to = {}, {}, first, 0, 0
    for i, line in ipairs(lines) do
      for _, step in ipairs(NEAR) do
        local k = at + step
        if k >= first and saved[k] and not used[k] and ns.SameLine(saved[k], line) then
          known[i], used[k], at, n, to = saved[k], true, math.max(at, k + 1), n + 1, i
          break
        end
      end
      if i == 3 and n == 0 then break end -- starts somewhere else
    end
    if n > most then best, most, last = known, n, to end
  end
  return best, last
end

local function Merge(saved, lines, tab)
  local n = #lines
  if lines[1].t > lines[n].t then
    for i = 1, math.floor(n / 2) do lines[i], lines[n + 1 - i] = lines[n + 1 - i], lines[i] end
  end
  local known, last = Match(saved, lines)
  for i, line in ipairs(lines) do
    local old = known[i]
    if old then
      old.who, old.item, old.t = old.who or line.who, old.item or line.item, math.min(old.t, line.t)
    elseif i > last then
      saved[#saved + 1] = line
      if not ns.Settle(tab, line) then ns.Tell(line) end
    end
  end
  for i = #saved - 1, 1, -1 do saved[i].t = math.min(saved[i].t, saved[i + 1].t) end
end

-- it can send an hours old answer again, and then its "3 hours ago" would look like new lines
local seen = {} -- [saved] = the last answer
local function Save(log, tab, lines)
  if #lines == 0 then return false end
  log[tab] = log[tab] or {}
  local saved, answer = log[tab], {}
  for i, line in ipairs(lines) do
    local much = line.qty or line.copper or 0
    answer[i] = table.concat({ line.kind, line.who or "", line.item or "", much, line.age }, "|")
    line.t, line.age = time() - line.age, nil
  end
  answer = table.concat(answer, "\n")
  if seen[saved] == answer then return false end
  seen[saved] = answer
  Merge(saved, lines, tab)
  return true
end

local function Age(year, month, day, hour)
  return ((year or 0) * 365 + (month or 0) * 30 + (day or 0)) * DAY + (hour or 0) * HOUR
end

local BANKER = Enum.PlayerInteractionType.GuildBanker
local open = false
local answered -- since we last asked

-- away from the bank the game may not know the tabs
local function EachTab(guild, fn)
  for tab = 1, not open and MONEY_LOG - 1 or GetNumGuildBankTabs() or 0 do
    if not open and guild.log[tab] or open and select(3, GetGuildBankTabInfo(tab)) then fn(tab) end
  end
end

-- gold can go in without any tabs
function ns.HasBank()
  if (GetNumGuildBankTabs() or 0) > 0 then return true end
  for tab in pairs(ns.Guild().log) do if tab > 0 then return true end end
  return false
end

ns.On("GUILDBANKLOG_UPDATE", function()
  local guild = ns.Guild()
  if not guild then return end
  answered = true
  local new, count = false, 0
  EachTab(guild, function(tab)
    local lines = {}
    for i = 1, GetNumGuildBankTransactions(tab) or 0 do
      local kind, who, link, qty, _, _, year, month, day, hour = GetGuildBankTransaction(tab, i)
      local item = link and ns.ItemID(link) -- it's "" while the item loads
      if kind then
        lines[#lines + 1] = { kind = kind, who = who and ns.ShortName(who), item = item, qty = qty,
          age = Age(year, month, day, hour) }
      end
      ns.Learn(item)
    end
    count = count + #lines
    new = Save(guild.log, tab, lines) or new
  end)
  local lines = {}
  for i = 1, GetNumGuildBankMoneyTransactions() or 0 do
    local kind, who, copper, year, month, day, hour = GetGuildBankMoneyTransaction(i)
    if kind then
      lines[#lines + 1] = { kind = kind, who = who and ns.ShortName(who), copper = copper,
        age = Age(year, month, day, hour) }
    end
  end
  new = Save(guild.log, 0, lines) or new
  count = count + #lines
  if count > 0 and not ns.db.tests.log then ns.Test("log", true, "Works.") end
  if new then
    ns.Log("bank log: something new, %d lines, %s", count, open and "at the bank" or "away from it")
    ns.Changed()
  end
end)

-- a few full bags push 25 lines out in no time, so often at the bank, and now and then away from it. if the game
-- doesn't answer there, not again until the next visit
local round = 0
local function Ask(this)
  if this ~= round or not open and not answered then return end
  local guild = ns.Guild()
  if guild then
    answered = open
    EachTab(guild, QueryGuildBankLog)
    QueryGuildBankLog(MONEY_LOG)
  end
  C_Timer.After(open and 5 or 300, function() Ask(this) end)
end
local function Start()
  round, answered = round + 1, true
  ns.Log("bank tabs: %s, %s", tostring(GetNumGuildBankTabs()), open and "at the bank" or "away from it")
  Ask(round)
end

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind)
  if kind ~= BANKER then return end
  open = true
  Start()
end)
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind) if kind == BANKER then open = false end end)
ns.On("PLAYER_LOGIN", function() C_Timer.After(10, Start) end)
