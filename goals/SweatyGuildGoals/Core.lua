-- saved data, events, the debug log, and the helpers everything else uses
local ADDON, ns = ...

local defaults = {
  version = 6, -- goes up when older ones can't read it any more
  guilds = {}, -- [name] = see guildDefaults
  names = {},  -- [name without spaces, lowercase] = item ID, of every item it has seen
  tests = {},  -- for the Debug page
  undo = {},   -- [guild] = { t, text }, from before you put a backup back. undoAll is the same for everything
  settings = {
    daylight = true,
    debug = false, -- shows the Debug page
    minimap = { hide = false }, -- and pos once you drag it
  },
}
local guildDefaults = {
  nextID = 1,
  goals = {}, -- see Goals.lua
  gifts = {}, -- see Gifts.lua, oldest first. none is ever removed
  log = {},   -- the guild bank's, see Log.lua
  told = {},  -- lines of it that only somebody else saw, see Sync.lua
  -- before = { t, text }, the guild info from before our last change to it
}

-- the packager takes what's between the marks out of a release, so only our own copy fills db.debug
local DEBUG = false
--@debug@
DEBUG = true
--@end-debug@
local MOST_LINES = 1000

local function Write(text, ...)
  local lines = ns.db and ns.db.debug
  if not lines then return end
  if select("#", ...) > 0 then text = text:format(...) end
  local last = lines[#lines]
  if last and last.text == text then
    last.again = (last.again or 0) + 1
    return
  end
  C_Log.LogMessage(ADDON .. ": " .. text)
  lines[#lines + 1] = { t = date("%m-%d %H:%M:%S"), text = text }
  if #lines > MOST_LINES then table.remove(lines, 1) end
end

-- the game only writes Logs\General.log every 48 KB, so fill it up
local filling = false
function ns.Log(...)
  if not DEBUG then return end
  Write(...)
  if filling then return end
  filling = true
  C_Timer.After(2, function()
    filling = false
    for _ = 1, 250 do C_Log.LogMessage(("."):rep(200)) end
  end)
end

if DEBUG and BugGrabber and BugGrabber.GetErrorByID then
  EventRegistry:RegisterCallback("BugGrabber.BugGrabbed", function(_, id)
    local err = BugGrabber:GetErrorByID(id)
    local text = err and err.message .. "\n" .. (err.stack or "")
    if text and text:find(ADDON, 1, true) then ns.Log("ERROR " .. text) end
  end, ns)
end

local function ApplyDefaults(target, source)
  for k, v in pairs(source) do
    if target[k] == nil then target[k] = type(v) == "table" and CopyTable(v) or v
    elseif type(v) == "table" and type(target[k]) == "table" then ApplyDefaults(target[k], v) end
  end
end

-- too many of them for the log, or not ours to keep
local QUIET = { ADDON_LOADED = true, BAG_UPDATE_DELAYED = true, GET_ITEM_INFO_RECEIVED = true, CHAT_MSG_GUILD = true,
  CHAT_MSG_GUILD_DISCORD = true, CHAT_MSG_ADDON = true, CLUB_MESSAGE_ADDED = true,
  CLUB_MESSAGE_HISTORY_RECEIVED = true, PLAYER_INTERACTION_MANAGER_FRAME_SHOW = true,
  PLAYER_INTERACTION_MANAGER_FRAME_HIDE = true }

local frame, handlers = CreateFrame("Frame"), {}
function ns.On(event, fn)
  if not handlers[event] then
    handlers[event] = {}
    frame:RegisterEvent(event)
  end
  table.insert(handlers[event], fn)
end
frame:SetScript("OnEvent", function(_, event, ...)
  if not QUIET[event] then Write("%s %s", event, strjoin(", ", tostringall(...))) end
  for _, fn in ipairs(handlers[event]) do fn(...) end
end)

-- does it work in this game? for the Debug page
function ns.Test(name, ok, says)
  ns.Log("test %s: %s, %s", name, tostring(ok), says)
  ns.db.tests[name] = { ok = ok, says = says, t = time() }
  ns.Changed()
end

local callbacks = {}
function ns.OnChange(fn) callbacks[#callbacks + 1] = fn end
function ns.Changed() for _, fn in ipairs(callbacks) do fn() end end

-- adds what older ones don't have yet
function ns.FillGuild(guild) ApplyDefaults(guild, guildDefaults) end
function ns.FillSave()
  ApplyDefaults(ns.db, defaults)
  for _, guild in pairs(ns.db.guilds) do ns.FillGuild(guild) end
  ns.db.version = defaults.version
end

local KEEP_UNDO = 14 * 86400
ns.On("ADDON_LOADED", function(name)
  if name ~= ADDON then return end
  SweatyGuildGoalsDB = SweatyGuildGoalsDB or {}
  ns.db = SweatyGuildGoalsDB
  ns.FillSave()
  for guild, was in pairs(ns.db.undo) do if was.t < time() - KEEP_UNDO then ns.db.undo[guild] = nil end end
  if ns.db.undoAll and ns.db.undoAll.t < time() - KEEP_UNDO then ns.db.undoAll = nil end
  ns.db.debug = DEBUG and (ns.db.debug or {}) or nil
  ns.Log("--- %s, game %s %s", C_AddOns.GetAddOnMetadata(ADDON, "Version"), GetBuildInfo())
end)

-- nil when you're not in one, or it hasn't loaded yet
function ns.Guild()
  local name = IsLoggedIn() and IsInGuild() and GetGuildInfo("player")
  if not name then return nil end
  if not ns.db.guilds[name] then ns.db.guilds[name] = CopyTable(guildDefaults) end
  return ns.db.guilds[name]
end

function ns.Print(text, ...)
  print("|cffffd100Sweaty Guild Goals:|r " .. (select("#", ...) > 0 and text:format(...) or text))
end

-- "Mirelle Dawn-Realm" -> "Mirelle Dawn"
function ns.ShortName(name) return name:match("^[^%-]+") or name end

function ns.FirstName(name) return name:match("^%S+") end

-- Forever gives the surname as a second value
function ns.Me()
  local name, surname = UnitName("player")
  return surname and surname ~= "" and name .. " " .. surname or name
end

function ns.EachMember()
  local i, n = 0, GetNumGuildMembers() or 0
  return function()
    i = i + 1
    return i <= n and ns.ShortName(GetGuildRosterInfo(i) or "") or nil
  end
end

-- "mirelle" -> "Mirelle Dawn", if there's only one in the guild
function ns.Member(text)
  local start, found, n = text:lower(), text, 0
  for name in ns.EachMember() do
    if name:lower() == start then return name, true end
    if name:lower():find(start, 1, true) == 1 then found, n = name, n + 1 end
  end
  return n == 1 and found or text, n == 1
end

-- for a name you're typing: your guild, then your friends and whoever else the game knows
function ns.Suggest(text, most)
  local found, seen, typed = {}, {}, text:lower()
  local function Add(name, isMember)
    name = ns.ShortName(name)
    if seen[name:lower()] or #found == most then return end
    seen[name:lower()] = true
    found[#found + 1] = { name = name, isMember = isMember }
  end
  for _, last in ipairs({ false, true }) do
    for name in ns.EachMember() do
      local at = name:lower():find(last and " " .. typed or typed, 1, true)
      if last and at or at == 1 then Add(name, true) end
    end
  end
  local known = C_AutoComplete.GetAutoCompleteResults(text, most, strlenutf8(text), true, AUTOCOMPLETE_FLAG_ALL,
    Enum.AutoCompleteEntryFlag.Bnet)
  for _, who in ipairs(known or {}) do Add(who.name, who.priority == Enum.AutoCompletePriority.Guild) end
  return found
end

function ns.Trim(text) return (text:match("^%s*(.-)%s*$")) end

-- 123456 -> "12g 34s 56c"
function ns.Money(copper)
  copper = math.floor(copper + 0.5)
  local parts = {}
  for _, coin in ipairs({ { 10000, "g" }, { 100, "s" }, { 1, "c" } }) do
    local n = math.floor(copper / coin[1])
    if n > 0 then parts[#parts + 1] = n .. coin[2] end
    copper = copper - n * coin[1]
  end
  return #parts > 0 and table.concat(parts, " ") or "0g"
end

-- "[Rune Cloth]" and "runecloth" are the same
function ns.Squash(text) return (text:lower():gsub("[%s%p]", "")) end

function ns.ItemID(link) return tonumber(link:match("item:(%d+)")) end

function ns.ItemName(id) return (C_Item.GetItemInfo(id)) end

-- line = an item, or "gold". see ns.Lines
function ns.LineName(line) return line == "gold" and "Gold" or ns.ItemName(line) or "loading..." end
function ns.LineIcon(line) return line == "gold" and 133784 or select(5, C_Item.GetItemInfoInstant(line)) or 134400 end

function ns.Learn(id)
  local name = id and C_Item.GetItemInfo(id)
  if name then ns.db.names[ns.Squash(name)] = id end
end

ns.On("BAG_UPDATE_DELAYED", function()
  for bag = 0, 5 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      ns.Learn(C_Container.GetContainerItemID(bag, slot))
    end
  end
end)
ns.On("GET_ITEM_INFO_RECEIVED", function(id, ok) if ok then ns.Learn(id) end end)

function SweatyGuildGoals_Toggle() ns.ToggleWindow() end

SLASH_SWEATYGUILDGOALS1 = "/goals"
SLASH_SWEATYGUILDGOALS2 = "/sweatyguildgoals"
SlashCmdList.SWEATYGUILDGOALS = function(input)
  input = ns.Trim(input:lower())
  if input == "minimap" then ns.ShowMinimapButton(ns.db.settings.minimap.hide)
  else ns.ToggleWindow() end
end
