-- a tiny fake wow, just enough game to run the addon without the game
local W = { now = 1798588800, events = {}, timers = {}, strings = {}, prints = {}, items = {}, bags = {},
  info = "Welcome!\nRaids on Sunday.", canEdit = true, tests = {} }
GetServerTime = function() return W.now end
time = function(t) -- the PC is in London, in winter
  return t and os.time(t) - os.time(os.date("!*t", 0)) or W.now
end
date = function(f, t) return os.date("!" .. f, t or W.now) end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
tinsert = table.insert
print = function(s) table.insert(W.prints, s) end
CopyTable = function(t) local c = {} for k, v in pairs(t) do c[k] = type(v) == "table" and CopyTable(v) or v end return c end
nop = function() end
issecretvalue = function(v) return W.secret ~= nil and v == W.secret end
bit = { bxor = function(a, b)
  local out, place = 0, 1
  while a > 0 or b > 0 do
    if a % 2 ~= b % 2 then out = out + place end
    a, b, place = math.floor(a / 2), math.floor(b / 2), place * 2
  end
  return out
end }
tostringall = function(...)
  local t = { ... }
  for i = 1, select("#", ...) do t[i] = tostring(t[i]) end
  return unpack(t, 1, select("#", ...))
end
strjoin = function(by, ...) return table.concat({ ... }, by) end
Enum = { PlayerInteractionType = { GuildBanker = 10 }, AddOnRestrictionType = { Combat = 0, Encounter = 1 } }
InCombatLockdown = function() return W.fight == true end
C_RestrictedActions = { IsAddOnRestrictionActive = function(kind) return kind == 1 and W.boss == true end }
hooksecurefunc = function(t, name, fn)
  if type(t) == "string" then t, name, fn = _G, t, name end
  local old = t[name]
  t[name] = function(...) local r = old(...) fn(...) return r end
end

CreateColor = function(...) return { ... } end
local NOTHING = {}
for name in ([[AddLine ClearAllPoints EnableMouse RegisterForClicks RegisterForDrag SetAllPoints SetAutoFocus SetClampedToScreen SetFont
  SetFontObject SetFrameLevel SetHighlightTexture SetMovable SetMultiLine SetOwner SetTextColor
  SetVertexColor SetOrientation SetHitRectInsets SetAltArrowKeyMode SetThumbTexture SetNormalTexture SetSpacing GetFont SetMotionScriptsWhileDisabled SetGradient SetDesaturated SetShadowColor SetShadowOffset SetTexCoord SetWordWrap SetNumeric StartMoving StopMovingOrSizing]]):gmatch("%a+") do NOTHING[name] = function() end end

local function Widget(kind)
  local w = { scripts = {}, shown = true, text = "", kind = kind }
  local m = {}
  function m:SetScript(n, f) self.scripts[n] = f end
  function m:HookScript(n, f)
    local old = self.scripts[n]
    self.scripts[n] = old and function(...) old(...) f(...) end or f
  end
  function m:GetScript(n) return self.scripts[n] end
  function m:HasScript(n) return n ~= "OnClick" or kind == "Button" or kind == "CheckButton" end
  function m:Run(n, ...) if self.scripts[n] then self.scripts[n](self, ...) end end
  function m:GetHighlightTexture() return Widget("Texture") end
  function m:RegisterEvent(e) W.events[e] = W.events[e] or {} table.insert(W.events[e], self) end
  function m:CreateFontString(_, _, font) local t = Widget("FontString") t.parent, t.font = self, font
    table.insert(W.strings, t) return t end
  function m:CreateTexture() local t = Widget("Texture") t.parent = self return t end
  function m:GetFrameLevel() return 1 end
  function m:SetFrameStrata(strata) self.strata = strata end
  function m:SetToplevel(on) self.toplevel = on end
  function m:Raise() W.front = self end
  function m:GetLeft() return 10 end
  function m:IsMouseOver() return W.over == self end
  function m:GetTop() return 700 end
  function m:SetText(t) self.text, self.byAddon = tostring(t), not W.secure self:Run("OnTextChanged", false) end
  function m:GetText() return self.text end
  function m:SetPoint(...) self.point = { ... } end
  function m:SetJustifyH(side) self.justify = side end
  function m:SetSize(a, b) self.w, self.h = a, b end
  function m:SetWidth(a) self.w = a end
  function m:SetHeight(b) self.h = b end
  function m:GetWidth() return self.w or 0 end
  function m:GetHeight() return self.h or 0 end
  function m:SetChecked(on) self.checked = on and true or false end
  function m:GetChecked() return self.checked end
  function m:GetUnboundedStringWidth() return #self.text * 6 end
  m.GetTextWidth = m.GetUnboundedStringWidth
  function m:SetTexture(file) self.texture = file end
  function m:SetColorTexture(...) self.color = { ... } end
  function m:GetParent() return self.parent end
  function m:SetParent(parent) self.parent = parent end
  function m:GetThumbTexture() self.thumb = self.thumb or self:CreateTexture() return self.thumb end
  function m:SetHorizontalScroll(x) self.sideways = x end
  function m:SetMinMaxValues(low, high) self.low, self.high = low, high end
  function m:SetValue(x) self.value = x self:Run("OnValueChanged", x) end
  function m:SetScrollChild(c) c.parent = self end
  function m:SetMaxLetters(n) self.most = n end
  function m:HighlightText(from, to) self.marked, self.from, self.to = from ~= 0 or to ~= 0, from, to end
  function m:SetCursorPosition(at) self.at = at end
  function m:GetCursorPosition() return self.at or #self.text end
  function m:HasFocus() return W.focus == self end
  function m:SetFocus() if self.enabled == false then return end if W.focus and W.focus ~= self then W.focus:ClearFocus() end W.focus = self self:Run("OnEditFocusGained") end
  function m:ClearFocus() if W.focus == self then W.focus = nil self:Run("OnEditFocusLost") end end
  function m:Show() local was = self.shown self.shown = true if not was then self:Run("OnShow") end end
  function m:Hide() local was = self.shown self.shown = false if was then self:Run("OnHide") end end
  function m:SetShown(v) self.shown = v and true or false end
  function m:IsShown() return self.shown end
  function m:IsVisible() local f = self while f do if not f.shown then return false end f = f.parent end return true end
  function m:SetEnabled(v) self.enabled = v and true or false if not v then self:ClearFocus() end end
  function m:Click()
    assert(self.enabled ~= false, "clicked a disabled button")
    assert(self:IsVisible(), "clicked a hidden button")
    if kind == "CheckButton" then self.checked = not self.checked end
    self.scripts.OnClick(self, "LeftButton")
  end
  -- what a person does with a text box
  function m:Type(text)
    assert(self:IsVisible(), "typed in a hidden box")
    assert(not self.most or self.most == 0 or #text <= self.most, "too long")
    self:SetFocus()
    self.text, self.byAddon = text, false
    self:Run("OnTextChanged", true)
  end
  -- key by key, over what's marked. "<" = delete
  function m:Keys(keys)
    self:SetFocus()
    for key in keys:gmatch(".") do
      if self.marked then self.text = self.text:sub(1, self.from or 0) .. self.text:sub((self.to or #self.text) + 1)
      elseif key == "<" then self.text = self.text:sub(1, -2) end
      self.marked, self.at, self.byAddon = nil, nil, false
      if key ~= "<" then self.text = self.text .. key end
      self:Run("OnTextChanged", true)
      if key ~= "<" then self:Run("OnChar", key) end
    end
  end
  function m:Enter() self:Run("OnEnterPressed") end
  return setmetatable(w, { __index = function(_, k) return m[k] or NOTHING[k] end })
end
W.Widget, W.frames = Widget, {}
CreateFrame = function(kind, name, parent, template)
  local w = Widget(kind)
  w.parent, w.template = parent, template
  if template == "InputScrollFrameTemplate" then w.EditBox = Widget("EditBox") w.EditBox.parent = w end
  if name then _G[name] = w end
  table.insert(W.frames, w)
  return w
end
debugstack = function() return "stack" end
-- W.menu.says = what's in the menu that opened last, W.menu.Pick(text) picks one
MenuUtil = { CreateContextMenu = function(owner, generator)
  local menu, picks = { says = {} }, {}
  generator(owner, {
    CreateTitle = function(_, text) table.insert(menu.says, text) end,
    CreateButton = function(_, text, pick) table.insert(menu.says, text) picks[text] = pick end,
  })
  function menu.Pick(text) picks[text]() end
  W.menu = menu
end }
UIParent, GameTooltip, StackSplitFrame = Widget(), Widget(), Widget()
UISpecialFrames, SlashCmdList = {}, {}
GameTooltip_Hide = function() end
function GameTooltip:IsForbidden() return W.forbidden == true end
function GameTooltip:AddLine(text) W.tip = (W.tip or "") .. text .. "\n" end
-- W.Hover(itemID) = what an item's tooltip says
Enum.TooltipDataType = { Item = 0 }
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) W.onItem = fn end }
function W.Hover(id) W.tip = "" W.onItem(GameTooltip, { id = id }) return W.tip end
function GameTooltip:AddDoubleLine(left, right) W.tip = (W.tip or "") .. left .. "=" .. right .. "\n" end
Minimap = Widget()
function Minimap:GetWidth() return 140 end
function Minimap:GetCenter() return 0, 0 end
function Minimap:GetEffectiveScale() return 1 end
GetCursorPosition = function() return unpack(W.mouse) end
GetBuildInfo = function() return "1.60.1", "71619" end
C_Log = { LogMessage = function(text) W.file = (W.file or 0) + #text end }
-- the game's popups. W.popup = { text, data }, and W.Answer(text) presses the first button, with that in its box
YES, NO, OKAY, CANCEL, CLOSE = "Yes", "No", "Okay", "Cancel", "Close"
StaticPopupDialogs = {}
StaticPopup_Show = function(which, text, _, data)
  local box, dialog = Widget("EditBox"), {}
  function dialog.GetEditBox() return box end
  W.popup = { which = which, text = text, data = data, box = box, dialog = dialog }
  if StaticPopupDialogs[which].OnShow then StaticPopupDialogs[which].OnShow(dialog, data) end
end
function W.Answer(text, other)
  local p = W.popup
  W.popup = nil
  if text then p.box:SetText(text) end
  StaticPopupDialogs[p.which][other and "OnAlt" or "OnAccept"](p.dialog, p.data)
end

SettingsPanel = Widget("Frame")
SettingsPanel.shown = false
Settings = {
  RegisterCanvasLayoutCategory = function(page, name)
    W.settings = page
    return { name = name, GetID = function() return 7 end }
  end,
  RegisterAddOnCategory = function(category) assert(category.name == "Sweaty Guild Goals") end,
  OpenToCategory = function(id)
    assert(id == 7)
    SettingsPanel:Show()
    W.settings:Show()
    W.settings.OnRefresh()
  end,
}
function W.CloseSettings() W.settings:Hide() SettingsPanel:Hide() end

-- as strict as the game about what can be saved
local function Written(v)
  if type(v) == "table" then
    local parts = {}
    for k, x in pairs(v) do parts[#parts + 1] = "[" .. Written(k) .. "]=" .. Written(x) end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  assert(type(v) == "number" or type(v) == "string" or type(v) == "boolean", "can't save a " .. type(v))
  return type(v) == "string" and ("%q"):format(v) or type(v) == "number" and ("%.17g"):format(v) or tostring(v)
end
C_EncodingUtil = {
  SerializeCBOR = Written,
  DeserializeCBOR = function(s) return assert(loadstring("return " .. s))() end,
  CompressString = function(s) return "zip" .. s end,
  DecompressString = function(s) return assert(s:match("^zip(.*)"), "not compressed") end,
  EncodeBase64 = function(s) return (s:gsub(".", function(c) return ("%02x"):format(c:byte()) end)) end,
  DecodeBase64 = function(s) return (s:gsub("..", function(x) return string.char(tonumber(x, 16)) end)) end,
}
C_AddOns = {
  IsAddOnLoaded = function(name) return name == "Blizzard_Communities" and CommunitiesFrame ~= nil end,
  GetAddOnMetadata = function() return "0.3.7" end,
}
-- what the game does itself, addons aren't allowed to do all of that
function W.Secure(fn, ...)
  W.secure = true
  fn(...)
  W.secure = nil
end

C_Timer = { After = function(s, f) table.insert(W.timers, { at = W.now + s, f = f }) end }
function W.Advance(seconds)
  local stop = W.now + seconds
  while true do
    local best
    for i, t in ipairs(W.timers) do if t.at <= stop and (not best or t.at < W.timers[best].at) then best = i end end
    if not best then break end
    local t = table.remove(W.timers, best)
    W.now = math.max(W.now, t.at)
    t.f()
  end
  W.now = stop
end
function W.Fire(event, ...) for _, w in ipairs(W.events[event] or {}) do w.scripts.OnEvent(w, event, ...) end end

IsLoggedIn = function() return true end
IsInGuild = function() return W.guild ~= false end
GetGuildInfo = function() if W.guild ~= false then return W.guild or "Test Guild", "Member", 5 end end

-- the guild info. only the game's own code may save it, and not when an addon has been in its window. W.refused counts
-- what the game refused
CanEditGuildInfo = function() return W.canEdit end
local seen = ""
C_GuildInfo = {
  GuildRoster = function()
    C_Timer.After(0.2, function()
      seen = W.info
      W.Fire("GUILD_ROSTER_UPDATE")
    end)
  end,
  GuildControlGetRankFlags = function(rank) return { [13] = rank <= 2 } end,
  GetInfoText = function()
    if W.fight or W.boss then return W.Refuse("ADDON_ACTION_BLOCKED") end
    return seen
  end,
  SetInfoText = function(text, byAddon)
    if not W.secure or byAddon then return W.Refuse("ADDON_ACTION_FORBIDDEN") end
    W.saves = (W.saves or 0) + 1
    if W.canEdit then W.info = text end
  end,
}
function W.Refuse(event)
  W.refused = (W.refused or 0) + 1
  W.Fire(event, "SweatyGuildGoals", "UNKNOWN()")
end
-- the game's own edit window
function W.LoadCommunities()
  local f = CreateFrame("Frame", "CommunitiesGuildTextEditFrame")
  f.shown = false
  f.Container = { ScrollFrame = { EditBox = Widget("EditBox") } }
  W.box = f.Container.ScrollFrame.EditBox
  CreateFrame("Button", "CommunitiesGuildTextEditFrameAcceptButton", f):SetScript("OnClick", function()
    C_GuildInfo.SetInfoText(W.box:GetText(), W.box.byAddon)
    f:Hide()
  end)
  local edit = CreateFrame("Button")
  edit:SetScript("OnClick", function()
    f.type = "info"
    W.box:SetText(seen)
    f:Show()
  end)
  CreateFrame("Frame", "CommunitiesFrame").GuildDetailsFrame = { Info = { EditDetailsButton = edit } }
end
CommunitiesFrame, CommunitiesGuildTextEditFrame, CommunitiesGuildTextEditFrameAcceptButton = nil, nil, nil
-- what you press in there
function W.OpenEdit()
  local edit = CommunitiesFrame.GuildDetailsFrame.Info.EditDetailsButton
  W.Secure(edit.scripts.OnClick, edit)
end
function W.Paste(text)
  W.OpenEdit()
  W.box:Type(text)
  W.AcceptEdit()
  W.Advance(11)
end
function W.AcceptEdit()
  assert(CommunitiesGuildTextEditFrame.shown, "the game's window isn't open")
  W.Secure(CommunitiesGuildTextEditFrameAcceptButton.scripts.OnClick, CommunitiesGuildTextEditFrameAcceptButton)
end
W.LoadCommunities()

-- items: W.items[id] = name. W.loading[id] = not there yet
W.loading = {}
local function Item(info) return tonumber(info) or tonumber(tostring(info):match("item:(%d+)")) end
function W.Link(id) return ("|cnIQ1:|Hitem:%d::::::::60:::::::::::|h[%s]|h|r"):format(id, W.items[id]) end
C_Item = {
  GetItemInfo = function(info)
    local id = Item(info)
    if not id then for i, name in pairs(W.items) do if name:lower() == tostring(info):lower() then id = i end end end
    if id and W.items[id] and not W.loading[id] then return W.items[id], W.Link(id) end
  end,
  GetItemInfoInstant = function(info) return Item(info), "", "", "", 134400 end,
}
C_Container = {
  GetContainerNumSlots = function(bag) return bag == 0 and 16 or 0 end,
  GetContainerItemID = function(_, slot) return W.bags[slot] end,
}
GetCursorInfo = function() if W.cursor then return "item", W.cursor, W.Link(W.cursor) end end
ClearCursor = function() W.cursor = nil end

GetNumGuildBankTabs = function() return W.tabs or 2 end
GetCurrentGuildBankTab = function() return 1 end
GetGuildBankTabInfo = function(tab) return "Tab " .. tab, 1, tab == 1 end -- you can't see the second one

-- the bank's log. W.logs[tab] = { { t, kind, who, item, qty } }, W.logs[9] = { { t, kind, who, copper } }. the game shows
-- the last 25, with whole hours. away from the bank it only answers when W.far is set
MAX_GUILDBANK_TABS = 8
W.logs = { [1] = {}, [2] = {}, [9] = {} }
function W.Log(kind, who, what, n, tab)
  table.insert(W.logs[what == "gold" and 9 or tab or 1], { t = W.now, kind = kind, who = who, item = what, qty = n })
end
local function Shown(tab, i)
  local log = W.logs[tab]
  return i and log[math.max(0, #log - 25) + i] or math.min(25, #log)
end
local function Age(line)
  local hours = math.floor((W.now - line.t) / 3600)
  return math.floor(hours / 8760), math.floor(hours % 8760 / 720), math.floor(hours % 720 / 24), hours % 24
end
QueryGuildBankLog = function(tab)
  assert(tab ~= 2, "asked for a locked tab")
  W.asked = (W.asked or 0) + 1
  if W.atBank or W.far then C_Timer.After(0.3, function() W.Fire("GUILDBANKLOG_UPDATE") end) end
end
GetNumGuildBankTransactions = function(tab) return Shown(tab) end
GetGuildBankTransaction = function(tab, i)
  local l = Shown(tab, i)
  return l.kind, l.who, W.loading[l.item] and "" or W.Link(l.item), l.qty, nil, nil, Age(l)
end
GetNumGuildBankMoneyTransactions = function() return Shown(9) end
GetGuildBankMoneyTransaction = function(i)
  local l = Shown(9, i)
  return l.kind, l.who, l.qty, Age(l)
end
function W.Bank(on)
  W.atBank = on
  W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_" .. (on and "SHOW" or "HIDE"), 10)
  W.Advance(6)
end

W.me, W.members = { "Dorla", "Fernhollow" }, { "Dorla Fernhollow", "Mirelle Dawn", "Brunda Oak", "Thrunk Ironjaw" }
UnitName = function() return unpack(W.me) end
GetNumGuildMembers = function() return #W.members end
-- the first one is the guild master, and the second one may edit the guild info
GetGuildRosterInfo = function(i) return W.members[i] .. "-Forever", "Rank", math.min(i, 3) - 1 end

-- W.posted = what the addon said, W.chatbox = what it put in the chat box. W.mute = the game doesn't let it
-- W.known = characters the game knows that aren't in the guild. W.ClickName(link) is a shift-click on one in chat
W.known = { "Bruno Ashdown" }
strlenutf8 = function(s) return #s end
AUTOCOMPLETE_FLAG_ALL = 0xffffffff
Enum.AutoCompleteEntryFlag, Enum.AutoCompletePriority = { Bnet = 16 }, { Guild = 5, Other = 1 }
C_AutoComplete = { GetAutoCompleteResults = function(text, most, at, full, include, exclude)
  assert(at == #text and full and include == AUTOCOMPLETE_FLAG_ALL and exclude == 16)
  local found = {}
  for i, list in ipairs({ W.members, W.known }) do
    for _, name in ipairs(list) do
      if name:lower():find(text:lower(), 1, true) == 1 and #found < most then
        found[#found + 1] = { name = name, priority = i == 1 and 5 or 1 }
      end
    end
  end
  return found
end }
IsShiftKeyDown = function() return W.shift == true end
IsModifiedClick = function() return W.shift == true end
SetItemRef = function() end
function W.ClickName(name) W.shift = true SetItemRef("player:" .. name .. "-Forever:12:GUILD", "", "LeftButton") W.shift = nil end
ChatFrameUtil = { GetActiveWindow = function() return W.typing end, InsertLink = function() return W.typing ~= nil end,
  OpenChat = function(text) assert(not W.typing, "took the chat box away") W.chatbox = text end }
W.posted = {}
W.sent = {} -- hidden messages, W.Hidden(text, who) is one that comes in
function W.Hidden(text, who) W.Fire("CHAT_MSG_ADDON", "SGG", text, "GUILD", who .. "-Forever", who .. "-Forever") end
W.lines = {} -- what was said in a boss fight
-- W.Old(t, who, discord) is a line on the server from when you weren't there. the game keeps what it says to itself
Enum.ClubStreamType = { General = 0, Guild = 1, Officer = 2, Discord = 3, Other = 4 }
W.server, W.old = {}, {}
function W.Old(t, who, discord)
  table.insert(W.server, { messageId = { epoch = t * 1000000, position = #W.server }, content = "|Kw" .. #W.server + 1 .. "|k",
    destroyed = false, author = { name = who and who .. "-Forever", discordInfo = discord } })
end
C_Club = { GetGuildClubId = function() return W.club end, GetMessageInfo = function(_, _, id) return W.clubLines[id] end,
  GetStreams = function() assert(not W.secret) return { { streamId = 7, streamType = 0 }, { streamId = 1, streamType = 1 } } end,
  GetMessageRanges = function(_, stream)
    assert(stream == 1 and not W.secret)
    return { #W.old > 0 and { oldestMessageId = W.old[1].messageId, newestMessageId = W.old[#W.old].messageId } or nil }
  end,
  GetMessagesBefore = function(_, _, newest) assert(newest == W.old[#W.old].messageId and not W.secret) return W.old end,
  RequestMoreMessagesBefore = function(_, stream)
    if #W.old == #W.server then return true end
    C_Timer.After(0.3, function() W.old = { unpack(W.server) } W.Fire("CLUB_MESSAGE_HISTORY_RECEIVED", W.club, stream, {}, {}) end)
    return false
  end }
C_ChatInfo = {
  IsValidChatLine = function(id) return W.lines[id] ~= nil end,
  GetChatLineText = function(id) return assert(not W.secret and W.lines[id])[1] end,
  GetChatLineSenderName = function(id) return assert(not W.secret and W.lines[id])[2] end,
  InChatMessagingLockdown = function() return W.secret ~= nil end,
  RegisterAddonMessagePrefix = function() end,
  SendAddonMessage = function(prefix, text, kind)
    assert(#prefix <= 16 and #text <= 255 and kind == "GUILD" and not W.secret, "can't send that")
    if W.busy then return 3 end
    table.insert(W.sent, text)
    return 0
  end,
  SendChatMessage = function(text, kind)
    assert(kind == "GUILD" and #text <= 255 and not W.secret, "can't say that")
    if W.mute then return end
    table.insert(W.posted, text)
    C_Timer.After(0.2, function() W.Say(W.Heard and W.Heard(text) or text, table.concat(W.me, " ")) end)
  end,
}
function W.Say(text, who) W.Fire("CHAT_MSG_GUILD", text, who or "Mirelle Dawn") end
function W.SayInFight(text, who)
  W.lines[#W.lines + 1], W.secret = { text, who or "Mirelle Dawn" }, "hidden"
  W.Fire("CHAT_MSG_GUILD", W.secret, W.secret, "", "", "", "", 0, 0, "", 0, #W.lines)
end
Enum.DiscordDisplayNameType = { Default = 0, LastOnline = 1, GlobalName = 2 }
-- typed on Discord: who = the character, or name = only what they're called there
function W.SayOnDiscord(text, who, name, event)
  W.Fire(event or "CHAT_MSG_GUILD", text, "", "", "", "", "", 0, 0, "", 0, 1, "", 0, false, false, false, false,
    { userID = 7, fromDiscord = true, type = name and 2 or 0, lastOnlineName = who or "", globalName = name or "someone" })
end
return W
