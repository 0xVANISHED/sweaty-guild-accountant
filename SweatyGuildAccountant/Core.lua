-- the boring stuff everything else leans on: saved data, helpers, slash commands
local ADDON, ns = ...
ns.VERSION = (C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?"):gsub("^@.+@$", "dev") -- only a release has a number

local defaults = {
  version = 7, -- a backup is saved like this too, so it has to go through the same updates (see ns.ReadBackup)
  guilds = {},   -- [guildKey] = see guildDefaults
  chars = {},    -- [character] = see ns.Character
  markets = {},  -- [auction house number] = see ns.MyMarket
  auctions = {}, -- the ones still open, of all your characters
  journal = {},  -- every money or item movement, oldest first: the master ledger
  seenMail = {}, -- auction mail that is already booked
  pending = {},  -- [character] = sales whose gold is still on the way
  undo = {},     -- [guildKey] = { t, text }, its books from before you put a backup back
  -- undoAll = { t, text }, everything from before you put all of it back
  -- backup = { t, db }, all of it from before an update that changes how it's saved
  -- errors = the last ones of ours, see ns.DebugText
  settings = {
    undercut = 0, -- percent, 0 = match the lowest
    undercutMost = 10000, -- copper each, 0 = no limit
    ignoreBait = true,
    disenchant = true, -- off = never say it
    prices = "newest", -- or the addon that goes first: "auctionator" or "tsm". "none" goes without them
    limits = { -- see ns.LIMITS
      green = 5, red = 25, baitNext = 20, baitNormal = 30, baitUnits = 5, baitShare = 5, high = 3,
      likely = 70, maybe = 30, vendor = 20,
    },
    autoOpen = { guildBank = true, bank = false, auctionHouse = true, vendor = false },
    openOn = { guildBank = "bank:All", bank = "mybank:All", auctionHouse = "sell:To sell", vendor = "sell:To sell",
      byHand = "none" },
    minimap = { hide = false }, -- and minimapPos once you drag it
    daylight = true,
    backup = true, -- the helper keeps copies of everything
  },
}
ns.DEFAULTS = defaults.settings

local guildDefaults = {
  nextLot = 1, lots = {}, struck = {}, withdrawn = {}, hold = {}, relist = {}, -- see Ledger.lua
  bank = {}, tabs = {}, log = {}, moneyLog = {}, gone = {}, protected = {}, paint = {}, strays = {}, -- see Bank.lua
  autoTag = true, -- whatever you take out of the bank goes to Selling
  sortBy = "Type", -- see ns.SORT_BY. sortBack = true turns it around
  align = "Left", -- see ns.ALIGN
  special = {}, -- [itemID] = true or false, what you put in or took out of the quest and raid stuff
  backup = true, -- the helper keeps copies
  -- sortOrder = the groups on the Sort bank page, once you move one
}

local charDefaults = { mine = {}, has = {}, mail = {}, hold = {}, relist = {} } -- see Ledger.lua. bank = see Bank.lua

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

-- when a price is bait or way too high, a vendor pays nearly as much, or an undercut is bad: sliders in the settings
ns.LIMITS = {
  { id = "baitNext", low = 5, high = 95, label = "Bait below next price", shownAs = "%d%%",
    about = "Bait is at least this far below the next price." },
  { id = "baitNormal", low = 5, high = 95, label = "Bait below normal price", shownAs = "%d%%",
    about = "This far below the normal price, more units can be bait." },
  { id = "baitUnits", low = 1, high = 100, label = "Bait units", shownAs = "%d",
    about = "That far below normal, up to this many units are bait." },
  { id = "baitShare", low = 1, high = 50, label = "Bait share", shownAs = "%d%%",
    about = "Otherwise, bait is up to this share of what's listed." },
  { id = "high", low = 2, high = 100, label = "High price", shownAs = "%dx",
    about = "Warns when you post at more than this many times the normal price. On vendor goods it's bait." },
  { id = "vendor", low = 0, high = 90, label = "Vendor...? up to", shownAs = "%d%%",
    about = "Says Vendor...? when a vendor pays at most this much less than the auction house, after the cut." },
  { id = "green", low = 0, high = 90, label = "Undercut green up to", shownAs = "%d%%",
    about = "Undercut by this much or less is fine, if yours will likely sell." },
  { id = "red", low = 1, high = 95, label = "Undercut red over", shownAs = "%d%%",
    about = "Undercut by more than this is a lot." },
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

function ns.ResetSelling()
  for _, name in ipairs({ "undercut", "undercutMost", "ignoreBait", "disenchant", "prices" }) do
    ns.db.settings[name] = defaults.settings[name]
  end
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

-- Forever gives the surname as a second value. both together are unique in a region
local function FullName()
  local name, surname = UnitName("player")
  return surname and surname ~= "" and name .. " " .. surname or name
end

-- your character in the books: its first name, or all of it when another one of yours has that already
function ns.Me()
  local who = ns.db.chars[(UnitName("player"))]
  return who and who.full and who.full ~= FullName() and FullName() or (UnitName("player"))
end

local function Who(char)
  ns.db.chars[char] = ns.db.chars[char] or CopyTable(charDefaults)
  return ns.db.chars[char]
end

-- { full = with the surname, guild = the last one it was in, left = true if it left that one, houses = see
-- ns.HouseNumber, and in Ledger.lua mine, has and mail }
function ns.Character()
  local who = Who(ns.Me())
  who.full = who.full or FullName()
  return who
end

-- your own auctions are kept per guild too, so an alt in the same guild shares them. without a guild a character has
-- its own books
function ns.BooksOf(char)
  local who = ns.db.chars[char]
  return who and who.guild or char
end

local rules -- the ruleset doesn't change while you play
local function Rules()
  rules = rules or ns.RealmType()
  return rules
end

-- the guild's name, or nil when not in a guild (or not loaded yet). the game has no ID it promises to keep, so should
-- two of your guilds on different rulesets ever have the same name, the second one gets its ruleset added
function ns.GuildKey()
  local name = IsLoggedIn() and IsInGuild() and GetGuildInfo("player")
  if not name then return nil end
  local guild = ns.db.guilds[name]
  if guild and guild.rules and Rules() and guild.rules ~= Rules() then return ("%s (%s)"):format(name, Rules()) end
  return name
end

-- the books of the current guild. one that you leave keeps its own
function ns.Guild()
  local key = ns.GuildKey()
  if not key then return nil end
  local guild, who = ns.db.guilds[key], ns.Character()
  if not guild then
    guild = { name = key }
    ns.db.guilds[key] = guild
    ApplyDefaults(guild, guildDefaults)
    -- another guild, but you never left the last one? then it could have a new name
    if who.guild and not who.left then ns.AskRenamed(who.guild) end
  end
  guild.rules = guild.rules or Rules()
  who.guild, who.left = key, nil
  return guild, key
end

-- a guild that got a new name can take over its old books, as long as there's nothing in the new ones
function ns.CanRename(old)
  local guild, key = ns.Guild()
  if not guild or old == key or not ns.db.guilds[old] or guild.nextLot > 1 then return false end
  for _, r in ipairs(ns.db.journal) do if r.guild == key then return false end end
  return true
end

local function Rename(old)
  if not ns.CanRename(old) then return end
  local db, _, key = ns.db, ns.Guild()
  db.guilds[key], db.guilds[old] = db.guilds[old], nil
  db.guilds[key].name = key
  for _, rows in ipairs({ db.journal, db.auctions }) do
    for _, r in ipairs(rows) do
      if r.guild == old then r.guild = key end
      if r.ownGuild == old then r.ownGuild = key end
    end
  end
  for _, who in pairs(db.chars) do
    if who.guild == old then who.guild = key end
    who.has[key], who.has[old] = who.has[old], nil
  end
  ns.ForgetDonors()
  ns.Changed()
end

function ns.AskRenamed(old)
  ns.Ask(("Is %s the new name of %s?\nThen its books move along."):format(ns.GuildKey(), old),
    function() Rename(old) end)
end

-- autoTag and how the bank gets sorted. just the defaults when you're not in a guild
function ns.GuildSettings() return ns.Guild() or guildDefaults end

-- the lot or auction with this id, and where it is in the list
function ns.Find(list, id)
  for i, entry in ipairs(list) do if entry.id == id then return entry, i end end
end

-- fn(info, bag, slot, key) for every item in these bags
function ns.EachItem(bags, fn)
  for _, bag in ipairs(bags) do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      local key = info and ns.ItemKey(info.hyperlink)
      if key then fn(info, bag, slot, key) end
    end
  end
end
local BAGS = { 0, 1, 2, 3, 4, 5 }
function ns.EachBagItem(fn) ns.EachItem(BAGS, fn) end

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

-- and an empty one to paste it in. done(text) when you're finished
StaticPopupDialogs.SWEATYGUILDACCOUNTANT_PASTE = {
  text = "%s", button1 = OKAY, button2 = CANCEL, timeout = 0, whileDead = 1, hideOnEscape = 1, preferredIndex = 3,
  hasEditBox = 1, editBoxWidth = 420,
  OnShow = function(dialog)
    local box = dialog:GetEditBox()
    box:SetMaxLetters(0)
    box:SetText("")
    box:SetFocus()
  end,
  OnAccept = function(dialog, done) done(dialog:GetEditBox():GetText()) end,
  EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
}
function ns.PasteText(how, done) StaticPopup_Show("SWEATYGUILDACCOUNTANT_PASTE", how, nil, done) end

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

function ns.ItemID(link) return tonumber(link:match("item:(%d+)")) end

-- the vendor price in the game's data, which deposits go by
function ns.BasePrice(link) return (select(11, C_Item.GetItemInfo(link))) or 0 end

-- some items have one but vendors won't take them, like writs. the game's own tooltip only shows a sell price when
-- they do
local sells = {} -- [item id] = true
local function VendorsTake(link)
  local id = ns.ItemID(link)
  if sells[id] then return true end
  local tooltip = C_TooltipInfo.GetHyperlink(link)
  local title = tooltip and tooltip.lines[1]
  if not title or title.leftText == RETRIEVING_ITEM_INFO then return true end -- can't tell yet
  for _, line in ipairs(tooltip.lines) do
    if line.type == Enum.TooltipDataLineType.SellPrice then sells[id] = true end
  end
  return sells[id]
end

-- what a vendor pays for one, 0 if they don't want it
function ns.VendorPrice(link)
  local price = ns.BasePrice(link)
  return price > 0 and VendorsTake(link) and price or 0
end

function ns.Stackable(link) return (select(8, C_Item.GetItemInfo(link)) or 1) > 1 end

-- 123456 -> "12g 34s 56c"
local PLAIN = { "%dg", "%ds", "%dc" }
local COINS = {
  "|cffffd100%d|r|A:coin-gold:12:12|a", "|cffc7c7cf%d|r|A:coin-silver:12:12|a", "|cffeda55f%d|r|A:coin-copper:12:12|a",
}
-- gold, silver, copper. "" for one it doesn't have. zeros = also a 0 for what's missing after the first one
local function Split(copper, coins, zeros)
  copper = math.floor((copper or 0) + 0.5)
  local sign = copper < 0 and "-" or ""
  copper = math.abs(copper)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local parts = { "", "", "" }
  if g > 0 then parts[1], sign = sign .. coins[1]:format(g), "" end
  if s > 0 or zeros and g > 0 then parts[2], sign = sign .. coins[2]:format(s), "" end
  if zeros or c > 0 and g < 100 or g + s == 0 then parts[3] = sign .. coins[3]:format(c) end
  return unpack(parts)
end
local function Join(...)
  local parts = {}
  for _, part in ipairs({ ... }) do if part ~= "" then parts[#parts + 1] = part end end
  return table.concat(parts, " ")
end
function ns.SplitCoins(copper) return Split(copper, COINS, true) end
function ns.Coins(copper) return Join(ns.SplitCoins(copper)) end -- for everything in the game
function ns.Money(copper) return Join(Split(copper, PLAIN)) end -- for reports, those get pasted elsewhere

-- "Hrothgar-RPPvP" -> "Hrothgar"
function ns.ShortName(name) return name and (name:match("^[^%-]+")) or nil end

-- Forever has two-word names, and not every place gives the full one, so a matching first part counts
function ns.SamePerson(a, b)
  a, b = (ns.ShortName(a) or ""):lower(), (ns.ShortName(b) or ""):lower()
  return a == b or a:sub(1, #b + 1) == b .. " " or b:sub(1, #a + 1) == a .. " "
end
function ns.IsMe(name) return ns.SamePerson(name, FullName()) end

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

ns.On("PLAYER_GUILD_UPDATE", function()
  if IsLoggedIn() and not IsInGuild() then ns.Character().left = true end
end)

-- version 7 keeps more apart: prices per auction house, the rest of the settings per guild, and who of you has what.
-- everything from before goes to the character that used it last. no row in the ledger changes
local function Split(db)
  local char, last = ns.Me(), {} -- last = [guild] = the last character in its books
  for _, rows in ipairs({ db.journal, db.auctions }) do
    for _, r in ipairs(rows) do
      char = r.char or char
      r.char = char
      if r.guild then Who(char).guild, last[r.guild] = r.guild, char else Who(char) end
    end
  end
  Who(char).market = { prices = db.prices, outcomes = db.outcomes, chances = db.chances, houses = db.houses }
  db.prices, db.outcomes, db.chances, db.houses = nil, nil, nil, nil
  for key, guild in pairs(db.guilds) do
    local owner = last[key] or char
    if next(guild.withdrawn or {}) then guild.withdrawn = { [owner] = guild.withdrawn } end
    if next(guild.mine or {}) then Who(owner).mine = guild.mine end
    guild.mine = nil
    for _, name in ipairs({ "autoTag", "sortBy", "sortOrder", "special" }) do
      local value = db.settings[name]
      guild[name] = type(value) == "table" and CopyTable(value) or value
    end
  end
  for _, name in ipairs({ "autoTag", "sortBy", "sortOrder", "special" }) do db.settings[name] = nil end
end

-- to what this version works with. also after you put back a backup of everything
function ns.UpdateSave()
  ApplyDefaults(ns.db, defaults)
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
  end
  if ns.db.version < 7 then Split(ns.db) end
  ns.db.version = defaults.version
  local openOn = ns.db.settings.openOn
  for place, page in pairs(openOn) do
    -- its names up to 1.0.1 and 1.0.4
    if page == "sell:My bags" or page == "sell:My stuff" then openOn[place] = "sell:My bag" end
    -- and up to 1.0.6
    if page == "bank:Reserve" then openOn[place] = "bank:Reserve it" end
    if page == "bank:Keep" then openOn[place] = "bank:Reserved" end
  end
  for _, guild in pairs(ns.db.guilds) do
    if not guild.align and guild.sortBy == "Value" then guild.sortBy = "Type" end -- the default up to 1.0.7
    ApplyDefaults(guild, guildDefaults)
  end
  for _, who in pairs(ns.db.chars) do ApplyDefaults(who, charDefaults) end
end

local KEEP_BACKUP = 14 * 86400
ns.On("ADDON_LOADED", function(name)
  if name ~= ADDON then return end
  SweatyGuildAccountantDB = SweatyGuildAccountantDB or {}
  ns.db = SweatyGuildAccountantDB
  if (ns.db.version or defaults.version) < defaults.version then
    ns.db.backup = { t = time(), db = CopyTable(ns.db) }
  elseif ns.db.backup and ns.db.backup.t < time() - KEEP_BACKUP then
    ns.db.backup = nil
  end
  ns.UpdateSave()
  for key, was in pairs(ns.db.undo) do if was.t < time() - KEEP_BACKUP then ns.db.undo[key] = nil end end
  if ns.db.undoAll and ns.db.undoAll.t < time() - KEEP_BACKUP then ns.db.undoAll = nil end
end)

function SweatyGuildAccountant_Toggle() ns.ToggleWindow() end

local commands = {} -- /sweaty command rest

function commands.report(rest)
  local range, leaderboard = rest:lower():gsub("leaderboard ?", "")
  ns.ShowReport(leaderboard > 0 and "leaderboard" or "receipt", range ~= "" and range or "all")
end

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
  local settings = ns.db.settings
  if settings.undercut == 0 then ns.Print("Undercut: 0%, matches the lowest price.") return end
  local most = settings.undercutMost
  ns.Print("Undercut: %s%%%s.", settings.undercut, most > 0 and ", at most " .. ns.Coins(most) or "")
end

function commands.paid(rest)
  local gold = tonumber(rest)
  if not gold or gold == 0 then ns.Print("Usage: /sweaty paid 12.5, or -12.5 for gold you took out") return end
  ns.RecordPayment(math.floor(gold * 10000 + 0.5))
end

function commands.minimap() ns.ShowMinimapButton(ns.db.settings.minimap.hide) end

function commands.settings() ns.OpenSettings() end

function commands.debug() ns.CopyDebug() end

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
    ns.Print("/sweaty, or with: report [leaderboard] today||24h||48h||72h||week||all, tag [item] 20, paid 12.5, "
      .. "donor [item] Name, undercut 5, settings, debug, minimap, daylight on||off")
  end
end
