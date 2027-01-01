-- what people say in guild chat, and what you add by hand:
--   !donate 20x[Runecloth] 5g
--   !donated Mirelle Dawn 5g             for somebody else
--   !donate 5g to Dorla Fernhollow       and who has it now
-- a gift = { t, who, item = ID, qty } or { t, who, copper }, and
--   goal = its ID, words = as typed, cancelled = when, by = who wrote it down for them, both = when the other one said
--   it too, assigned = its goal was picked by hand, nobank = the guild had no bank then, has = who has it, sure = you
--   said so, changed = when you last did any of that, told = it's from somebody else's addon
local _, ns = ...
local time = GetServerTime -- the same on every PC

-- "!donate 5g", and then whoever got it says "!donated Mirelle Dawn 5g", or the other way around: that's one gift
local DAY = 86400
local function Twin(gift, by)
  for _, old in ipairs(ns.Guild().gifts) do
    local theirs = old.by and old.by ~= old.who
    if old.who == gift.who and old.item == gift.item and old.qty == gift.qty and old.copper == gift.copper
      and (old.item or old.copper) and not old.cancelled and not old.both and not theirs ~= not by
      and gift.t - old.t <= (by and 7 or 1) * DAY then return old end
  end
end

local function SayWhose(gift, who, t)
  local by = gift.by ~= who and gift.by or nil
  gift.t, gift.who, gift.nobank, gift.has = t, who, not ns.HasBank() or nil, gift.has or by
  return by
end

local function Add(gift, who, t)
  local by = SayWhose(gift, who, t or time())
  local known = ns.WasTold(gift)
  if known then known.words = known.words or gift.words return false end
  local twin = Twin(gift, by)
  ns.Log("gift: %s, item %s x %s, %s copper, goal %s, by %s, %s has it, words: %s%s", who, tostring(gift.item),
    tostring(gift.qty), tostring(gift.copper), tostring(gift.goal), tostring(by), tostring(gift.has),
    tostring(gift.words), twin and ", the same one again" or "")
  if twin then
    twin.both, twin.goal = gift.t, twin.goal or gift.goal
    twin.has = by and gift.has or twin.has or gift.has
  else
    table.insert(ns.Guild().gifts, gift)
  end
  return twin ~= nil
end

-- what you add by hand goes in guild chat too, for everybody else's addon. one line at a time. when the game
-- doesn't let us, it's in the chat box and you press Enter
local CHAT, WAIT = 255, 4 -- the longest line, and how long it can take
local queue, sent, ready = {}, 0, false -- ready = the first one is in the chat box
local said = {} -- [line] = how often it's a gift already

local function Plain(line) return ns.Trim((ns.Clean(line):gsub("%s+", " "))) end

local function Post()
  local line = queue[1]
  ready = false
  if not line then return end
  local function Open()
    if queue[1] ~= line then return end
    if ChatFrameUtil.GetActiveWindow() then C_Timer.After(WAIT, Open) return end -- you're typing something
    ns.Log("post: in the chat box, %s", line)
    ready = true
    ChatFrameUtil.OpenChat("/g " .. line)
  end
  local test = ns.db.tests.post
  if test and not test.ok or C_ChatInfo.InChatMessagingLockdown() then Open() return end
  ns.Log("post: %s", line)
  sent = time()
  C_ChatInfo.SendChatMessage(line, "GUILD")
  C_Timer.After(WAIT, function()
    if queue[1] ~= line then return end
    ns.Test("post", false, "The game didn't post it.")
    Open()
  end)
end

-- is it one of ours that came back?
local function Posted(text, sender)
  if sender ~= ns.Me() then return false end
  local line, first = Plain(text), queue[1] and Plain(queue[1])
  local now = first and not ready and time() - sent <= WAIT
  if not said[line] and now then line = first end
  if not said[line] then return false end
  said[line] = said[line] > 1 and said[line] - 1 or nil
  if line == first then
    table.remove(queue, 1)
    if now then ns.Test("post", true, "It was in guild chat.") end
    Post()
  end
  return true
end

local function Say(goal, who, gifts, has)
  local me = ns.Me()
  local function Thing(gift)
    if gift.copper then return (ns.Money(gift.copper):gsub(" ", "")) end
    local name, link = C_Item.GetItemInfo(gift.item)
    return (gift.qty > 1 and gift.qty .. "x" or "") .. (link or "[" .. (name or gift.item) .. "]")
  end
  -- a word of its title, if it goes to another goal without one
  local function Right(word)
    for _, gift in ipairs(gifts) do
      local read = ns.ReadGift(Thing(gift) .. " " .. word)
      if #read ~= 1 or read[1].goal ~= goal.id or read[1].item ~= gift.item then return false end
    end
    return true
  end
  local after = ""
  if not Right("") then
    for _, word in ipairs(ns.Words(ns.GoalName(goal))) do
      if after == "" and Right(word) then after = " " .. word end
    end
  end
  if has and not ns.HasBank() and (has ~= me or who == me) then after = after .. " to " .. has end
  local before = who == me and "!donate" or "!donated " .. who
  if ready then queue = {} end -- you didn't send that one
  local idle, line = #queue == 0, nil
  local function Queue()
    line = line .. after
    queue[#queue + 1], said[Plain(line)] = line, (said[Plain(line)] or 0) + 1
    line = nil
  end
  for _, gift in ipairs(gifts) do
    local thing = " " .. Thing(gift)
    if line and #line + #thing + #after > CHAT then Queue() end
    line = (line or before) .. thing
  end
  Queue()
  if idle then Post() end
end

local function Exact(who)
  local name = ns.Member(who)
  return #name == #who and name or who -- "brunda oak" is Brunda Oak, anybody else is fine as typed
end

-- did we get what it is?
local function IsClear(gifts)
  for _, gift in ipairs(gifts) do if not gift.item and not gift.copper then return false end end
  return #gifts > 0
end

-- false when we don't know one of the items. the second value is true when they said it themselves already
function ns.AddGift(goal, who, text, has)
  local gifts = ns.ReadGift(text)
  if not IsClear(gifts) then return false end
  local same = false
  who, has = Exact(who), has and Exact(has)
  for _, gift in ipairs(gifts) do
    gift.goal, gift.by, gift.has = goal.id, ns.Me(), has
    same = Add(gift, who) or same
  end
  Say(goal, who, gifts, has)
  ns.Changed()
  return true, same
end

function ns.Hold(row, name)
  row.gift.has, row.gift.sure = name and Exact(name), name and true or nil
  ns.Tell(row.gift, true)
  ns.Log("hold: %s, %s", row.who, tostring(row.gift.has))
  ns.Changed()
end

-- a line from the linked Discord channel has who it is there, and their character
local function Sender(sender, discord)
  if not discord or not discord.fromDiscord and (not discord.userID or discord.userID == 0) then return sender end
  local isCharacter = discord.type ~= Enum.DiscordDisplayNameType.GlobalName and (discord.lastOnlineName or "") ~= ""
  return isCharacter and discord.lastOnlineName or discord.globalName
end

local function Heard(text, sender, t)
  local gifts, who = nil, nil
  if sender ~= "" and ns.Guild() then gifts, who = ns.ReadLine(text) end
  if not gifts then return end
  sender = ns.ShortName(sender)
  if Posted(text, sender) then return end
  who = who or sender
  for _, gift in ipairs(gifts) do
    gift.by = who ~= sender and sender or nil
    Add(gift, who, t)
  end
  if #gifts == 0 then return end

  local first = gifts[1]
  if first.words:find("|H", 1, true) then
    ns.Test("link", first.item ~= nil, first.item and "Works." or "The link came without an item.")
  elseif first.copper or first.item then
    ns.Test("typed", true, "Works.")
  end
  ns.Changed()
end

-- a boss fight hides what's said, so remember which line it was and read it after
local hidden = {}
local function Said(text, sender, ...)
  if issecretvalue(text) then
    hidden[#hidden + 1] = { id = (select(9, ...)), t = time() }
    return
  end
  Heard(text, Sender(sender, (select(16, ...))))
end
ns.On("CHAT_MSG_GUILD", Said)
ns.On("CHAT_MSG_GUILD_DISCORD", Said) -- when the guild keeps the two apart

ns.On("ADDON_RESTRICTION_STATE_CHANGED", function()
  C_Timer.After(1, function()
    if #hidden == 0 or C_ChatInfo.InChatMessagingLockdown() then return end
    ns.Log("after the fight: %d lines", #hidden)
    local lines = hidden
    hidden = {}
    for _, line in ipairs(lines) do
      if C_ChatInfo.IsValidChatLine(line.id) then
        Heard(C_ChatInfo.GetChatLineText(line.id), C_ChatInfo.GetChatLineSenderName(line.id), line.t)
      end
    end
  end)
end)

local function Streams(club)
  local ids, types = {}, Enum.ClubStreamType
  for _, stream in ipairs(club and not C_ChatInfo.InChatMessagingLockdown() and C_Club.GetStreams(club) or {}) do
    if stream.streamType == types.Guild or stream.streamType == types.Discord then ids[#ids + 1] = stream.streamId end
  end
  return ids
end

-- guild chat as the server has it, the newest first: { id, t, words, name, who, gifts = yours from that line }. words
-- is only a code, the game draws it and keeps what it says to itself. a name can be one too, then there's no who
function ns.OldChat()
  local club, guild, lines = C_Club.GetGuildClubId(), ns.Guild(), {}
  for _, stream in ipairs(guild and Streams(club) or {}) do
    local ranges = C_Club.GetMessageRanges(club, stream)
    local newest = ranges[#ranges] and ranges[#ranges].newestMessageId
    for _, line in ipairs(newest and C_Club.GetMessagesBefore(club, stream, newest, 200) or {}) do
      local name, id, discord = line.author.name, line.messageId, line.author.discordInfo
      if discord and discord.fromDiscord then name = Sender("", discord) end
      if not line.destroyed then
        local who = name and not name:find("|K", 1, true) and ns.ShortName(name) or nil
        lines[#lines + 1] = { id = ("%.0f %.0f"):format(id.epoch, id.position), t = math.floor(id.epoch / 1e6),
          words = line.content, name = who or name or "?", who = who, gifts = {} }
      end
    end
  end
  table.sort(lines, function(a, b) return a.t > b.t or a.t == b.t and a.id > b.id end)
  for _, gift in ipairs(guild.gifts) do
    local best, least = nil, 60
    for _, line in ipairs(gift.cancelled and {} or lines) do
      local far = math.abs(gift.t - line.t)
      if (gift.by or gift.who) == line.who and far < least then best, least = line, far end
    end
    if best then table.insert(best.gifts, gift) end
  end
  return lines
end

-- they come with CLUB_MESSAGE_HISTORY_RECEIVED
function ns.AskOldChat()
  local club = C_Club.GetGuildClubId()
  for _, stream in ipairs(Streams(club)) do C_Club.RequestMoreMessagesBefore(club, stream, nil, 200) end
end

-- somebody typed over what an old line says: "5g", or "Mirelle Dawn 5g" when it's somebody else's. returns what's wrong
function ns.AddOldGift(line, text)
  local gifts, who = ns.ReadLine("!donated " .. text)
  who = who or line.who
  if not gifts or not IsClear(gifts) then return "Don't know that item, shift-click it." end
  if not who then return "Put the name in front, like Mirelle Dawn 5g." end
  for _, gift in ipairs(gifts) do
    gift.by = line.who or ns.Me()
    gift.by = SayWhose(gift, who, line.t)
  end
  if not ns.AddLate(gifts) then return "You have that one already." end
end
