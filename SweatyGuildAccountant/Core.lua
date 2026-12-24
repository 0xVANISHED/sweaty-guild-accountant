-- the boring stuff everything else leans on: saved data, helpers, slash commands
local ADDON, ns = ...

local defaults = {
  version = 6,
  guilds = {},   -- [guildKey] = see guildDefaults
  auctions = {}, -- the ones still open
  journal = {},  -- every money or item movement, oldest first: the master ledger
  seenMail = {}, -- auction mail that is already booked
  prices = {},   -- one price per item per day, for the usual price
  pending = {},  -- [character] = sales whose gold is still on the way
  outcomes = {}, -- how long each listing took to sell, or that it didn't
  chances = {},  -- { t, chance, sold } of each finished auction, to see how good our guesses were
  houses = {},   -- last price seen at the faction and the neutral auction house
  settings = {
    autoTag = true, -- whatever you take out of the bank goes to To sell
    undercut = 3, -- percent
    ignoreBait = true,
    limits = { -- see ns.LIMITS
      green = 5, red = 25, baitNext = 20, baitNormal = 50, baitUnits = 5, baitShare = 5, high = 3,
      likely = 70, maybe = 30,
    },
    minimap = { hide = false }, -- and minimapPos once you drag it
    daylight = true,
    sortBy = "Value", -- see ns.SORT_BY
    special = {}, -- [itemID] = true or false, what you put in or took out of the quest and raid stuff
    -- sortOrder = the groups on the Sort bank page, once you move one
  },
}
ns.DEFAULTS = defaults.settings

local guildDefaults = {
  nextLot = 1, lots = {}, struck = {}, withdrawn = {}, hold = {}, relist = {}, mine = {}, -- see Ledger.lua
  bank = {}, tabs = {}, log = {}, moneyLog = {}, protected = {}, paint = {}, strays = {}, -- see Bank.lua
}

local function ApplyDefaults(target, source)
  for k, v in pairs(source) do
    if type(v) == "table" then
      if type(target[k]) ~= "table" then target[k] = {} end
      ApplyDefaults(target[k], v)
    elseif target[k] == nil then
      target[k] = v
    end
  end
end

-- when a price is bait, an undercut is bad or yours is way too high: sliders in the settings
ns.LIMITS = {
  { id = "green", low = 0, high = 90, label = "Green up to", shownAs = "%d%%",
    about = "Undercut by this much or less is fine, if yours will likely sell." },
  { id = "red", low = 1, high = 95, label = "Red over", shownAs = "%d%%",
    about = "Undercut by more than this is a lot." },
  { id = "baitNext", low = 5, high = 95, label = "Bait below next price", shownAs = "%d%%",
    about = "Bait is at least this far below the next price." },
  { id = "baitNormal", low = 5, high = 95, label = "Bait below normal price", shownAs = "%d%%",
    about = "This far below the normal price, more units can be bait." },
  { id = "baitUnits", low = 1, high = 100, label = "Bait units", shownAs = "%d",
    about = "That far below normal, up to this many units are bait." },
  { id = "baitShare", low = 1, high = 50, label = "Bait share", shownAs = "%d%%",
    about = "Otherwise, bait is up to this share of what's listed." },
  { id = "high", low = 2, high = 100, label = "High price", shownAs = "%dx",
    about = "Warns when you post at more than this many times the normal price." },
  { id = "likely", low = 2, high = 99, label = "Sell chance green from", shownAs = "%d%%",
    about = "How likely all of it sells before the time runs out." },
  { id = "maybe", low = 1, high = 98, label = "Sell chance orange from", shownAs = "%d%%",
    about = "Below it, it's red." },
}
-- the first has to stay below the second, so moving one takes the other along
local PAIRS = { { "green", "red" }, { "maybe", "likely" } }

function ns.SetLimit(name, n)
  local limits = ns.db.settings.limits
  limits[name] = n
  for _, pair in ipairs(PAIRS) do
    local low, high = pair[1], pair[2]
    if name == low then limits[high] = math.max(limits[high], n + 1) end
    if name == high then limits[low] = math.min(limits[low], n - 1) end
  end
  ns.Changed()
end

function ns.ResetLimits()
  ns.db.settings.limits = CopyTable(defaults.settings.limits)
  ns.Changed()
end

-- run fn whenever the books change
local callbacks = {}
function ns.OnChange(fn) callbacks[#callbacks + 1] = fn end
function ns.Changed() for _, fn in ipairs(callbacks) do fn() end end

function ns.Print(msg, ...)
  if select("#", ...) > 0 then msg = msg:format(...) end
  print("|cffffd100Sweaty Guild Accountant:|r " .. msg)
end

-- names are unique in a region on Forever, and the game gives no realm, so a name is enough
function ns.Me() return (UnitName("player")) end

-- the guild's name, or nil when not in a guild (or not loaded yet)
function ns.GuildKey()
  if not IsInGuild() then return nil end
  return (GetGuildInfo("player"))
end

-- the books of the current guild
function ns.Guild()
  local key = ns.GuildKey()
  if not key then return nil end
  if not ns.db.guilds[key] then
    ns.db.guilds[key] = { name = key }
    ApplyDefaults(ns.db.guilds[key], guildDefaults)
  end
  return ns.db.guilds[key], key
end

-- the lot or auction with this id, and where it is in the list
function ns.Find(list, id)
  for i, entry in ipairs(list) do if entry.id == id then return entry, i end end
end

-- fn(info, bag, slot, key) for every item in your bags
function ns.EachBagItem(fn)
  for bag = 0, 5 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      local key = info and ns.ItemKey(info.hyperlink)
      if key then fn(info, bag, slot, key) end
    end
  end
end

StaticPopupDialogs.SWEATYGUILDACCOUNTANT = {
  text = "%s", button1 = YES, button2 = NO, timeout = 0, whileDead = 1, hideOnEscape = 1, preferredIndex = 3,
  OnAccept = function(_, yes) yes() end,
}
function ns.Ask(text, yes) StaticPopup_Show("SWEATYGUILDACCOUNTANT", text, nil, yes) end
function ns.StopAsking() StaticPopup_Hide("SWEATYGUILDACCOUNTANT") end

-- a box with text to copy, already selected
StaticPopupDialogs.SWEATYGUILDACCOUNTANT_COPY = {
  text = "%s", button1 = CLOSE, timeout = 0, whileDead = 1, hideOnEscape = 1, preferredIndex = 3,
  hasEditBox = 1, editBoxWidth = 420,
  OnShow = function(dialog, text)
    local box = dialog:GetEditBox()
    box:SetMaxLetters(0)
    box:SetText(text)
    box:SetFocus()
    box:HighlightText()
  end,
  EditBoxOnEnterPressed = function(box) box:GetParent():Hide() end,
  EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
}
function ns.CopyText(text, how) StaticPopup_Show("SWEATYGUILDACCOUNTANT_COPY", how, nil, text) end

-- two stacks are "the same item" when the item ID and the random bonus match. Forever stores "of the Falcon" and the
-- like as bonus IDs in the link: item:ID:enchant:gem x4:suffix:unique:level:spec:modifiers:context:count:bonus...
function ns.ItemKey(link)
  local data = link and link:match("item:([^|]+)")
  if not data then return nil end
  local fields = {}
  for field in (data .. ":"):gmatch("([^:]*):") do fields[#fields + 1] = field end
  local key, suffix, bonuses = fields[1], fields[7], tonumber(fields[13]) or 0
  if not tonumber(key) then return nil end
  if suffix and suffix ~= "" and suffix ~= "0" then key = key .. ":" .. suffix end
  for i = 14, 13 + bonuses do key = key .. "+" .. (fields[i] or "") end
  return key
end

function ns.ItemName(link)
  local name = link and link:match("%[(.-)%]")
  if name and name ~= "" then return name end
  return link and C_Item.GetItemInfo(link) or nil
end

-- the link with its name and quality color filled in. until the game has loaded an item, its links read "[]"
-- in plain white
function ns.Label(link)
  if not link or not link:find("[]", 1, true) then return link end
  local fresh = select(2, C_Item.GetItemInfo(link))
  if fresh and not fresh:find("[]", 1, true) then return fresh end
  return (link:gsub("%[%]", function() return "[" .. (ns.ItemName(link) or "loading...") .. "]" end))
end

-- don't save the icon the bank gives you: it can be a question mark. the item itself knows
function ns.Icon(link)
  return link and (select(10, C_Item.GetItemInfo(link)) or select(5, C_Item.GetItemInfoInstant(link))) or 134400
end

function ns.VendorPrice(link) return (select(11, C_Item.GetItemInfo(link))) or 0 end

function ns.ItemID(link) return tonumber(link:match("item:(%d+)")) end

function ns.Stackable(link) return (select(8, C_Item.GetItemInfo(link)) or 1) > 1 end

-- 123456 -> "12g 34s 56c"
local PLAIN = { "%dg", "%ds", "%dc" }
local COINS = {
  "|cffffd100%d|r|A:coin-gold:12:12|a", "|cffc7c7cf%d|r|A:coin-silver:12:12|a", "|cffeda55f%d|r|A:coin-copper:12:12|a",
}
local function Format(copper, coins)
  copper = math.floor((copper or 0) + 0.5)
  local sign = copper < 0 and "-" or ""
  copper = math.abs(copper)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = coins[1]:format(g) end
  if s > 0 then parts[#parts + 1] = coins[2]:format(s) end
  if (c > 0 and g < 100) or #parts == 0 then parts[#parts + 1] = coins[3]:format(c) end
  return sign .. table.concat(parts, " ")
end
function ns.Money(copper) return Format(copper, PLAIN) end -- for reports, those get pasted elsewhere
function ns.Coins(copper) return Format(copper, COINS) end -- for everything in the game

-- "Hrothgar-RPPvP" -> "Hrothgar"
function ns.ShortName(name) return name and (name:match("^[^%-]+")) or nil end

-- Forever has two-word names, and not every place gives the full one, so a matching first part counts
function ns.SamePerson(a, b)
  a, b = (ns.ShortName(a) or ""):lower(), (ns.ShortName(b) or ""):lower()
  return a == b or a:sub(1, #b + 1) == b .. " " or b:sub(1, #a + 1) == a .. " "
end
function ns.IsMe(name) return ns.SamePerson(name, UnitName("player")) end

local frame = CreateFrame("Frame")
local handlers = {}
function ns.On(event, fn)
  if not handlers[event] then
    handlers[event] = {}
    frame:RegisterEvent(event)
  end
  table.insert(handlers[event], fn)
end
frame:SetScript("OnEvent", function(_, event, ...)
  for _, fn in ipairs(handlers[event] or {}) do fn(...) end
end)

ns.On("ADDON_LOADED", function(name)
  if name ~= ADDON then return end
  SweatyGuildAccountantDB = SweatyGuildAccountantDB or {}
  ApplyDefaults(SweatyGuildAccountantDB, defaults)
  ns.db = SweatyGuildAccountantDB
  if ns.db.version < 6 then
    -- by value is the default now, and there used to be more kinds of consumables
    if ns.db.settings.sortBy == "Rarity" then ns.db.settings.sortBy = "Value" end
    local now = {
      Potions = "Potions and elixirs", ["Elixirs and flasks"] = "Potions and elixirs", Scrolls = "Potions and elixirs",
      ["Food and drink"] = "Food and bandages", Bandages = "Food and bandages",
      ["Oils and stones"] = "Other consumables",
    }
    local function Rename(names) for k, old in pairs(names) do names[k] = now[old] or old end end
    Rename(ns.db.settings.sortOrder or {})
    for _, guild in pairs(ns.db.guilds) do
      for _, paint in pairs(guild.paint or {}) do Rename(paint) end
    end
    ns.db.version = 6
  end
  for _, guild in pairs(ns.db.guilds) do ApplyDefaults(guild, guildDefaults) end
end)

function SweatyGuildAccountant_Toggle() ns.ToggleWindow() end

local commands = {} -- /sweaty command rest

function commands.report(rest) ns.ShowReport(rest ~= "" and rest:lower() or "week") end

-- for items whose donor the log is too young to know
function commands.donor(rest)
  local link, name = rest:match("^(.*|h|r)%s*(.-)$")
  if not link or name == "" then ns.Print("Usage: /sweaty donor [item] Name") return end
  local n = ns.TellDonor(ns.ItemKey(link), name)
  local answer = n > 0 and "%d x %s: thank you, %s!" or "%d x %s without a donor, so nothing changed for %s."
  ns.Print(answer, n, ns.Label(link), name)
end

-- for items already in your bags
function commands.tag(rest)
  local link = rest:match("(|c.-|h|r)") or rest:match("(|H.-|h.-|h)")
  if not link then ns.Print("Usage: /sweaty tag [item] 20") return end
  ns.TagFromBags(link, tonumber(rest:match("(%d+)%s*$")))
end

function commands.undercut(rest)
  local percent = tonumber((rest:gsub("%%", "")))
  if percent and percent >= 0 and percent <= 50 then ns.db.settings.undercut = percent end
  ns.SettingsChanged()
  ns.Print("Undercut: %s%%.", ns.db.settings.undercut)
end

function commands.paid(rest)
  local gold = tonumber(rest)
  if not gold or gold <= 0 then ns.Print("Usage: /sweaty paid 12.5") return end
  ns.RecordPayment(math.floor(gold * 10000 + 0.5))
end

function commands.minimap() ns.ShowMinimapButton(ns.db.settings.minimap.hide) end

function commands.settings() ns.OpenSettings() end

function commands.daylight(rest)
  ns.UseDaylight(rest:lower() ~= "off")
  ns.Print("DaylightUI's look is %s.", ns.db.settings.daylight and "on" or "off")
end

SLASH_SWEATYGUILDACCOUNTANT1 = "/sweaty"
SLASH_SWEATYGUILDACCOUNTANT2 = "/sweatyguildaccountant"
SlashCmdList.SWEATYGUILDACCOUNTANT = function(input)
  local name, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  local command = commands[name:lower()]
  if command then command(rest)
  elseif name == "" then ns.ToggleWindow()
  else
    ns.Print("/sweaty, or with: report today||24h||48h||72h||week||all||leaderboard, tag [item] 20, paid 12.5, "
      .. "donor [item] Name, undercut 5, settings, minimap, daylight on||off")
  end
end
