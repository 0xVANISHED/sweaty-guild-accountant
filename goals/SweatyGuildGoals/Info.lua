-- our part of the guild info: a line for each goal, then the code. the titles are only in the lines
local _, ns = ...
local time = GetServerTime

local HEAD = "=== GUILD GOALS ==="
local SHORT = "GUILD GOALS" -- when it gets tight
local NOTE = "(save this line for Sweaty Guild Goals addon)" -- if there's room
local MOST = 499 -- the game's limit
-- the first one that fits: the heading, how many item names in a line, and if the note goes in
local LAYOUTS = { { HEAD, 2, true }, { HEAD, 2 }, { SHORT, 2 }, { SHORT, 1 }, { SHORT, 0 }, { SHORT, "none" },
  { SHORT, "title" } }

-- "Raid night - 20g + [Runecloth][Linen Cloth] (+3)". most = how many names, "none" = nothing about the items,
-- "title" = only that
local function Plain(goal, most)
  if most == "title" then return ns.GoalName(goal) end
  local names, shown, n = "", 0, 0
  for _, line in ipairs(ns.Lines(goal)) do
    if most ~= "none" and line ~= "gold" then
      local name = shown < most and ns.ItemName(line)
      if name then names, shown = names .. "[" .. name .. "]", shown + 1 end
      n = n + 1
    end
  end
  local parts = {}
  if (goal.gold or 0) > 0 then parts[1] = goal.gold .. "g" end
  if shown > 0 then parts[#parts + 1] = names .. (n > shown and " (+" .. n - shown .. ")" or "")
  elseif n > 0 then parts[#parts + 1] = n .. (n == 1 and " item" or " items") end
  return ns.GoalName(goal) .. (#parts > 0 and " - " or "") .. table.concat(parts, " + ")
end

-- where the last of our headings starts
local function Heading(above)
  local text, from = "\n" .. above, nil
  for _, head in ipairs({ HEAD, SHORT }) do
    local before = text:match("^(.*)\n" .. head .. " *\n")
    if before and (not from or #before >= from) then from = #before + 1 end
  end
  return from
end

-- "Raid night", 20 and 5. people change these lines by hand
local ENDS = { "^(.*) %- %d+g %+ %[$", "^(.*) %- %[$", "^(.*) %- %d+g %+ %d+ items?$", "^(.*) %- %d+ items?$",
  "^(.*) %- %d+g$", "^(.-) %- %d+g", "^(.-) %- %d+ items?" }
local function Read(line)
  local plain, title = line:gsub("%[.*", "["), nil
  for _, pattern in ipairs(ENDS) do title = title or plain:match(pattern) end
  local rest = title and line:sub(#title + 4) or ""
  local items = tonumber(rest:match("(%d+) items?$") or rest:match("%(%+(%d+)%)$")) or 0
  return { title = title or plain, gold = tonumber(rest:match("^(%d+)g")) or 0,
    items = items + select(2, rest:gsub("%[", "")) }
end

-- the line that says the same. or the one in its place, if there are as many lines as goals
local function ReadTitles(goals, text, ours)
  local lines = {}
  for line in text:gmatch("[^\n]+") do
    if not line:find(NOTE, 1, true) and ns.Trim(line) ~= "" then lines[#lines + 1] = Read(ns.Trim(line)) end
  end
  local function Take(goal, line)
    if not goal.name and not line.taken then goal.name, line.taken = line.title, true end
  end
  for _, goal in ipairs(goals) do
    local n = 0
    for _ in pairs(goal.items) do n = n + 1 end
    for _, line in ipairs(lines) do if line.gold == (goal.gold or 0) and line.items == n then Take(goal, line) end end
  end
  if ours and #lines == #goals then for i, goal in ipairs(goals) do Take(goal, lines[i]) end end
end

-- where it starts and ends, its goals and the version. without goals the next one is why
local function Section(text)
  local code = text:find(ns.CODE .. "[%w+%-][%w+%-][%w+%-]")
  if not code then
    local from, to = text:find(HEAD, 1, true)
    return from, to, nil, "damaged"
  end
  local above = text:sub(1, code - 1)
  local head = Heading(above)
  local from, to = head or code, code - 1
  local words = above:gsub("%s+$", "")
  if not head and words:sub(-#NOTE) == NOTE then from = #words - #NOTE + 1 end
  local goals, version, whole
  -- a text box can break the code into lines
  for line, stop in text:sub(code):gmatch("([^\n]*)()") do
    if line ~= "" then
      whole = (whole or "") .. line
      goals, version = ns.Decode(whole)
      to = to < code and code + stop - 2 or to
      if goals then ReadTitles(goals, head and above:sub(head):gsub("^[^\n]*\n", "") or above, head) end
      if goals or version == "newer" then return from, code + stop - 2, goals, version end
    end
  end
  return from, to, nil, "damaged"
end

local function Same(a, b) return a:gsub("%s+$", "") == b:gsub("%s+$", "") end

local of, last -- what we read last time
local odd -- it's saved, but it isn't what you copied
function ns.IsOdd() return odd end

-- in a fight even reading it is an error
local function Restricted()
  local kinds, Active = Enum.AddOnRestrictionType, C_RestrictedActions.IsAddOnRestrictionActive
  return InCombatLockdown() or Active(kinds.Combat) or Active(kinds.Encounter)
end

-- the game may not know yet right after you log in, so until then it's what it was last time
local known = false
function ns.CanEdit()
  local guild, can = ns.Guild(), CanEditGuildInfo() and true or nil
  if can or known then guild.canEdit = can end
  return guild.canEdit == true
end

-- empty also means it hasn't loaded yet
function ns.InfoText()
  if Restricted() then return of == ns.Guild() and last or nil end
  local text = (C_GuildInfo.GetInfoText() or ""):gsub("\r", "")
  return text ~= "" and text or nil
end

local state -- "loading", "none", "damaged", "newer" or "ok"
local version = 0
local read = {} -- [guild] = true, since you logged in

function ns.InfoState() return state or "loading" end

-- donations wait for the next time you change a goal, but not longer than this
local WEEK = 7 * 86400
function ns.HasNews() return ns.News(select(2, ns.Records())) end

function ns.IsBehind()
  local news = ns.HasNews()
  return ns.Unsent() > 0 or state == "damaged" or news ~= nil and time() - news > WEEK
end

local function Check()
  local guild, text = ns.Guild(), ns.InfoText()
  if not guild or not text or guild == of and text == last then return end
  if guild ~= of then version = 0 end
  of, last, odd = guild, text, nil
  local name = GetGuildInfo("player")
  local from, _, goals, about = Section(text)
  if goals or not from then
    state, version = from and "ok" or "none", goals and about or version
    ns.TakeOver(goals or {}, from and version, not read[name])
    read[name] = true
  else
    state = about
  end
  ns.Log("guild info: %s, version %d, %d goals, %d letters\n%s", state, version, goals and #goals or 0, #text, text)
  ns.Changed()
end

-- returns before, ours, after and how many letters are left. nil when it hasn't loaded
function ns.NewInfo()
  local text = ns.InfoText()
  if not text then return nil end
  local from, to = Section(text)
  local before = (from and text:sub(1, from - 1) or text):gsub("%s+$", "")
  local after = (from and text:sub(to + 1) or ""):gsub("^%s+", "")
  local records, goals = ns.Records()
  if #records == 0 then return before, "", after, MOST - #before - #after - 2 end

  records[#records + 1] = ns.Totals(goals, ns.Given, ns.Newest())
  local code, section, left = ns.Encode(records, version + 1), nil, nil
  for _, layout in ipairs(LAYOUTS) do
    local head, most, hasNote = unpack(layout)
    local lines = { head }
    for _, goal in ipairs(goals) do lines[#lines + 1] = Plain(goal, most) end
    if hasNote then lines[#lines + 1] = "\n" .. NOTE end
    lines[#lines + 1] = code
    section = table.concat(lines, "\n")
    left = MOST - #section - (before ~= "" and #before + 2 or 0) - (after ~= "" and #after + 2 or 0)
    if left >= 0 then break end
  end
  return before, section, after, left
end

function ns.WholeInfo()
  local before, section, after = ns.NewInfo()
  if not before then return nil end
  local text = before .. (before ~= "" and section ~= "" and "\n\n" or "") .. section
  return text .. (text ~= "" and after ~= "" and "\n\n" or "") .. after
end

-- why it can't go in now
function ns.Problem()
  if not ns.CanEdit() then return "You don't have permissions to edit the guild info." end
  local left = select(4, ns.NewInfo())
  if not left then return "The guild info hasn't loaded yet. If it's empty, put a line in it first." end
  if left < 0 then return ("%d letters too many."):format(-left) end
  if state == "newer" then return "Someone uses a newer version of this addon. Update yours." end
end

-- only the game's own window may save the guild info, and not after an addon opened it. so you copy our text and
-- paste it in there yourself
local copy -- { text, old = the guild info it was made from }
local round = 0
local function Ask(mine, times)
  if round ~= mine or times == 0 then return end
  C_GuildInfo.GuildRoster()
  C_Timer.After(10, function() Ask(mine, times - 1) end) -- the game doesn't answer more often
end

function ns.Watch()
  round = round + 1
  if ns.CanEdit() then Ask(round, 60) end
end

function ns.Copied(text)
  if copy and copy.text == text then return end
  ns.Log("to copy, %d letters\n%s", #text, text)
  copy = { text = text, old = last }
  ns.Watch()
end

local could
local function Arrived()
  local mine = copy -- a new one can come up while Check tells everybody
  Check()
  known = known or ns.Guild() ~= nil and ns.InfoText() ~= nil
  local can = ns.Guild() and ns.CanEdit()
  if can ~= could then
    could = can
    ns.Log("can edit the guild info: %s", tostring(can))
    ns.Changed()
  end
  if Restricted() or not ns.Guild() or not ns.InfoText() then return end
  if not ns.db.tests.read then ns.Test("read", true, #last .. " of " .. MOST .. " letters used") end
  if not mine or last == mine.old then return end
  local same, code = Same(last, mine.text), mine.text:match(ns.CODE .. "[^\n]+")
  if copy == mine then copy = nil end
  if same or state == "damaged" or code and last:find(code, 1, true) then
    ns.Guild().before = { t = time(), text = mine.old }
    odd = not same
    if same then round = round + 1 end
    ns.Test("save", true, same and "Saved, just like you copied it." or "Saved, but it isn't just what you copied.")
  end
end
ns.On("GUILD_ROSTER_UPDATE", Arrived)
ns.On("GUILD_RANKS_UPDATE", Arrived)
ns.On("PLAYER_REGEN_ENABLED", Arrived)
ns.On("PLAYER_GUILD_UPDATE", function(unit) if unit == "player" then C_GuildInfo.GuildRoster() end end)
ns.On("PLAYER_LOGIN", function() C_GuildInfo.GuildRoster() end)
