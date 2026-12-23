-- the boring stuff everything else leans on: helpers, saved data, slash commands
local ADDON, ns = ...

local defaults = {
  version = 5,
  guilds = {},     -- [guildKey] = { name, lots, nextLot, log, moneyLog, tabs, bank, protected, flipped, relist, withdrawn, struck }
  auctions = {},   -- auctions we have seen being posted and not yet settled
  journal = {},    -- every money or item movement, oldest first: the master ledger
  seenMail = {},   -- auction mail that is already booked
  prices = {},     -- one price per item per day, for the usual price
  pending = {},    -- [character] = sales whose gold is still on the way
  outcomes = {},   -- how long each listing took to sell, or that it didn't
  chances = {},    -- { t, chance, sold } of each finished auction, to see how good our guesses were
  houses = {},     -- last price seen at the faction and the neutral auction house
  settings = {
    autoTag = true, -- whatever you take out of the bank goes to To sell
    undercut = 3,        -- percent below the lowest price
    ignoreBait = true,   -- don't go by a few units priced far below normal
    limits = { green = 5, red = 25, baitNext = 20, baitNormal = 50, baitUnits = 5, baitShare = 5, high = 3, likely = 70, maybe = 30 }, -- see ns.LIMITS
    reportDonors = false, -- list donors and what their items made in the report
    minimap = { hide = false }, -- the minimap button, and minimapPos once you drag it
    daylight = true,     -- match DaylightUI when it's installed
    sortBy = "Rarity",   -- the order inside a group on the Sort bank page, see ns.SORT_BY
    special = {},        -- [itemID] = true or false, what you put in or took out of the quest and raid stuff
    -- sortOrder = the groups on the Sort bank page, once you move one
  },
}

-- when a price is bait, an undercut is bad or yours is way too high:
-- { name, lowest, highest, label, shown as, about }
ns.LIMITS = {
  { "green", 0, 90, "Green up to", "%d%%", "Undercut by this much or less is fine, if yours will likely sell." },
  { "red", 1, 95, "Red over", "%d%%", "Undercut by more than this is a lot." },
  { "baitNext", 5, 95, "Bait below next price", "%d%%", "Bait is at least this far below the next price." },
  { "baitNormal", 5, 95, "Bait below normal price", "%d%%", "This far below the normal price, more units can be bait." },
  { "baitUnits", 1, 100, "Bait units", "%d", "That far below normal, up to this many units are bait." },
  { "baitShare", 1, 50, "Bait share", "%d%%", "Otherwise, bait is up to this share of what's listed." },
  { "high", 2, 100, "High price", "%dx", "Warns when you post at more than this many times the normal price." },
  { "likely", 2, 99, "Likely to sell from", "%d%%", "From this chance to sell, it's green." },
  { "maybe", 1, 98, "Might sell from", "%d%%", "From this chance to sell, it's orange. Below it, red." },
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

ns.DEFAULTS = defaults.settings

local callbacks = {}

-- run fn whenever the books change (the window uses this to redraw)
function ns.OnChange(fn) callbacks[#callbacks + 1] = fn end

function ns.Changed()
  for _, fn in ipairs(callbacks) do fn() end
end

function ns.Print(msg, ...)
  if select("#", ...) > 0 then msg = msg:format(...) end
  print("|cffffd100Sweaty Guild Accountant:|r " .. msg)
end

-- character and guild names are unique in a region on Forever, and the game
-- gives no realm, so names alone are enough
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
  local guild = ns.db.guilds[key]
  if not guild then
    guild = { name = key, lots = {}, nextLot = 1 }
    ns.db.guilds[key] = guild
  end
  return guild, key
end

-- the lot or auction with this id
function ns.Find(list, id)
  for _, entry in ipairs(list or {}) do if entry.id == id then return entry end end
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

-- a yes/no question
StaticPopupDialogs.SWEATYGUILDACCOUNTANT = {
  text = "%s", button1 = ACCEPT, button2 = CANCEL, timeout = 0, whileDead = 1, hideOnEscape = 1, preferredIndex = 3,
  OnAccept = function(_, yes) yes() end,
}
function ns.Ask(text, yes) StaticPopup_Show("SWEATYGUILDACCOUNTANT", text, nil, yes) end

-- a box with text to copy, already selected
StaticPopupDialogs.SWEATYGUILDACCOUNTANT_COPY = {
  text = "%s", button1 = CLOSE, timeout = 0, whileDead = 1, hideOnEscape = 1, preferredIndex = 3, hasEditBox = 1, editBoxWidth = 420,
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

function ns.StopAsking() StaticPopup_Hide("SWEATYGUILDACCOUNTANT") end

-- two stacks are "the same item" when the item ID and the random bonus match.
-- Forever stores "of the Falcon" and the like as bonus IDs in the link:
-- item:ID:enchant:gem x4:suffix:unique:level:spec:modifiers:context:count:bonus...
function ns.ItemKey(link)
  local data = link and link:match("item:([^|]+)")
  if not data then return nil end
  local f = {}
  for field in (data .. ":"):gmatch("([^:]*):") do f[#f + 1] = field end
  if not tonumber(f[1]) then return nil end
  local key = f[1]
  if f[7] and f[7] ~= "" and f[7] ~= "0" then key = key .. ":" .. f[7] end
  for i = 14, 13 + (tonumber(f[13]) or 0) do key = key .. "+" .. (f[i] or "") end
  return key
end

function ns.ItemName(link)
  local name = link and link:match("%[(.-)%]")
  if name and name ~= "" then return name end
  return link and C_Item.GetItemInfo(link) or nil
end

-- the link with its name and quality color filled in. until the game has loaded
-- an item, its links read "[]" in plain white
function ns.Label(link)
  if not link or not link:find("[]", 1, true) then return link end
  local fresh = select(2, C_Item.GetItemInfo(link))
  if fresh and not fresh:find("[]", 1, true) then return fresh end
  return (link:gsub("%[%]", function() return "[" .. (ns.ItemName(link) or "loading...") .. "]" end))
end

-- don't save the icon the bank gives you: it can be a question mark. the item itself knows
function ns.Icon(link)
  return select(10, C_Item.GetItemInfo(link)) or select(5, C_Item.GetItemInfoInstant(link)) or 134400
end

function ns.VendorPrice(link)
  return (select(11, C_Item.GetItemInfo(link))) or 0
end

-- 123456 -> "12g 34s 56c". plain text for reports, since those get pasted elsewhere
local PLAIN = { "%dg", "%ds", "%dc" }
-- the same with the auction house's coins, for everything in the game
local COINS = { "|cffffd100%d|r|A:coin-gold:12:12|a", "|cffc7c7cf%d|r|A:coin-silver:12:12|a", "|cffeda55f%d|r|A:coin-copper:12:12|a" }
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
function ns.Money(copper) return Format(copper, PLAIN) end
function ns.Coins(copper) return Format(copper, COINS) end

-- "Hrothgar-RPPvP" -> "Hrothgar"
function ns.ShortName(name) return name and (name:match("^[^%-]+")) or nil end

-- is this name from the bank log me? Forever has two-word names, and it isn't
-- certain that both places give the full one, so a matching first part counts
function ns.IsMe(name)
  local a, b = (ns.ShortName(name) or ""):lower(), (ns.ShortName(UnitName("player")) or ""):lower()
  return a == b or a:sub(1, #b + 1) == b .. " " or b:sub(1, #a + 1) == a .. " "
end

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

-- one frame dispatches every event: ns.On("EVENT", function(...) end)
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
  if ns.db.version < 5 then
    -- there was one protected tab, found by its name
    local reserve = ns.db.settings.reserve or ""
    for _, guild in pairs(ns.db.guilds) do
      guild.protected, guild.flipped = {}, guild.hiddenTabs
      for tab, name in pairs(guild.tabs or {}) do
        if reserve ~= "" and name:lower():match("^%s*(.-)%s*$") == reserve then guild.protected[tab] = true end
      end
      guild.hiddenTabs, guild.showReserve = nil, nil
    end
    ns.db.settings.reserve = nil
    ns.db.version = 5
  end
end)

function SweatyGuildAccountant_Toggle() ns.ToggleWindow() end

-- /sweaty [command] [the rest]
local commands = {}

function commands.report(rest) ns.ShowReport(rest ~= "" and rest:lower() or "week") end

-- for items whose donor the log is too young to know
function commands.donor(rest)
  local link, name = rest:match("^(.*|h|r)%s*(.-)$")
  if not link or name == "" then ns.Print("Usage: /sweaty donor [item] Name") return end
  local n = ns.TellDonor(ns.ItemKey(link), name)
  ns.Print(n > 0 and "%d x %s: thank you, %s!" or "%d x %s without a donor, so nothing changed for %s.", n, ns.Label(link), name)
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
  ns.db.settings.daylight = rest:lower() ~= "off"
  ns.RedrawWindow()
  ns.SettingsChanged()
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
    ns.Print("/sweaty, or with: report today||week||all, tag [item] 20, paid 12.5, donor [item] Name, undercut 5, settings, minimap, daylight on||off")
  end
end
