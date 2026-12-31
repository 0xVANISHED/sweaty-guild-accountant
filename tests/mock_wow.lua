-- a tiny fake wow, just enough game to run the addon without the game
local W = { now = 1766000000, bags = {}, bank = {}, inbox = {}, money = 1000000, events = {}, timers = {}, prints = {},
  roster = {} }
GetTime = function() return W.now end
time = function(t) if t then return os.time(t) end return W.now end
date = function(f, t) return os.date(f, t or W.now) end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
tContains = function(t, x) for _, v in ipairs(t) do if v == x then return true end end return false end
tinsert = table.insert
print = function(s) table.insert(W.prints, s) end
Enum = { ItemClass = { Consumable = 0, Container = 1, Weapon = 2, Gem = 3, Armor = 4, Reagent = 5, Projectile = 6,
  Tradegoods = 7, ItemEnhancement = 8, Recipe = 9, Quiver = 11, Questitem = 12, Key = 13, Miscellaneous = 15 },
  PlayerInteractionType = { GuildBanker = 10, Auctioneer = 21 },
  ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 }, AuctionStatus = { Active = 0, Sold = 1 },
  AuctionHouseSortOrder = { Price = 0, Buyout = 4 },
    AuctionHouseNotification = { AuctionSold = 4, AuctionExpired = 5 },
  TooltipDataLineType = { None = 0, SellPrice = 11, ItemName = 22 } }
RETRIEVING_ITEM_INFO = "Retrieving item information"
hooksecurefunc = function(t, name, fn)
  if type(t) == "string" then t, name, fn = _G, t, name end
  local old = t[name]
  t[name] = function(...) local r = old(...) fn(...) return r end
end
-- what the game's widgets can do and the tests don't look at. a call that isn't here isn't the game's
local NOTHING = {}
for name in ([[AddDoubleLine AddLine ClearAllPoints ClearFocus EnableMouse GetFont GetTextColor HighlightText IsMouseOver
  RegisterForClicks RegisterForDrag SetAllPoints SetAutoFocus SetBackdrop SetClampRectInsets SetClampedToScreen
  SetDesaturated SetFocus SetFont SetFontObject SetFrameLevel SetHighlightTexture SetHitRectInsets
  SetCursorPosition SetHyperlink SetMaxLetters SetOrientation SetSpacing SetThumbTexture SetMotionScriptsWhileDisabled SetMouseMotionEnabled SetMovable SetMultiLine SetNormalTexture
  SetNumeric SetOwner SetScrollChild SetTextColor SetVertexColor SetWordWrap]]):gmatch("%a+") do
  NOTHING[name] = function() end
end

-- any widget
local function Widget(kind)
  local w = { scripts = {}, shown = true, text = "" }
  local m = {}
  function m:SetScript(n, f) self.scripts[n] = f end
  function m:HookScript(n, f)
    local old = self.scripts[n]
    self.scripts[n] = old and function(...) old(...) f(...) end or f
  end
  function m:GetHighlightTexture() return Widget("Texture") end
  function m:RegisterEvent(e) W.events[e] = W.events[e] or {} table.insert(W.events[e], self) end
  function m:CreateFontString(_, _, font)
    local t = Widget("FontString")
    t.parent, t.font = self, font
    table.insert(W.texts, t)
    return t
  end
  function m:CreateTexture()
    local t = Widget("Texture")
    t.parent = self
    table.insert(W.textures, t)
    return t
  end
  function m:SetPassword() error("this crashes the real game") end
  function m:GetFrameLevel() return 1 end
  function m:SetFrameStrata(strata) self.strata = strata end
  function m:SetToplevel(on) self.toplevel = on end
  function m:Raise() W.front = self end
  function m:GetEffectiveScale() return 1 end
  function m:GetLeft() return 0 end
  function m:GetTop() return 0 end
  function m:SetText(t) self.text = t end
  function m:SetPoint(...) self.point = { ... } end
  function m:SetParent(parent) self.parent = parent end
  function m:SetJustifyH(side) self.justify = side end
  function m:SetSize(w, h) self.w, self.h = w, h end
  function m:SetWidth(w) self.w = w end
  function m:SetHeight(h) self.h = h end
  function m:GetUnboundedStringWidth() -- 6 for each letter, 12 for a picture
    local text = tostring(self.text or "")
    for _, code in ipairs({ "|c%x%x%x%x%x%x%x%x", "|cn.-:", "|H.-|h", "|[hr]" }) do text = text:gsub(code, "") end
    return #text:gsub("|T.-|t", "**"):gsub("|A.-|a", "**") * 6
  end
  m.GetStringWidth, m.GetTextWidth = m.GetUnboundedStringWidth, m.GetUnboundedStringWidth
  function m:GetWidth() return self.w or 0 end
  function m:SetTexture(file) self.texture = file end
  function m:GetParent() return self.parent end
  function m:GetThumbTexture() self.thumb = self.thumb or self:CreateTexture() return self.thumb end
  function m:SetHorizontalScroll(x) self.sideways = x end
  function m:SetMinMaxValues(low, high) self.low, self.high = low, high self:SetValue(self.value or low) end
  function m:SetValue(v)
    v = math.max(self.low, math.min(self.high, v))
    if v ~= self.value then self.value = v self.scripts.OnValueChanged(self, v) end
  end
  function m:SetAlpha(a) self.alpha = a end
  function m:SetMouseClickEnabled(on) self.clickable = on end
  function m:SetTexCoord(...) self.coords = { ... } end
  function m:SetColorTexture(...)
    for i = 1, 4 do local c = select(i, ...) assert(type(c) == "number" or i == 4 and c == nil, "not a color") end
    self.color = { ... }
  end
  function m:GetText() return self.text and tostring(self.text) end
  function m:Show() self.shown = true end
  function m:Hide() self.shown = false end
  function m:SetShown(v) self.shown = v and true or false end
  function m:IsShown() return self.shown end
  function m:SetEnabled(v) self.enabled = v and true or false end
  function m:LockHighlight() self.lit = true end
  function m:UnlockHighlight() self.lit = false end
  function m:SetChecked(v) self.checked = v and true or false end
  function m:GetChecked() return self.checked end
  function m:GetNumber() return tonumber(self.text) or 0 end
  function m:Click()
    if self.enabled == false then error("clicked a disabled button") end self.scripts.OnClick(self, "LeftButton")
  end
  return setmetatable(w, { __index = function(_, k)
    if m[k] then return m[k] end
    return NOTHING[k]
  end })
end
W.frames, W.texts, W.textures = {}, {}, {}
CreateFrame = function(kind, name, parent, template)
  local w = Widget(kind)
  w.parent, w.template = parent, template
  if template == "InputScrollFrameTemplate" then w.EditBox = Widget("EditBox") W.editbox = w.EditBox end
  if name then _G[name] = w end
  if template == 'MoneyInputFrameTemplate' then w.copper = 0 end
  table.insert(W.frames, w)
  return w
end
UIParent, GameTooltip, UISpecialFrames, SlashCmdList = Widget(), Widget(), {}, {}
function UIParent:GetWidth() return 1366 end
function UIParent:GetHeight() return 768 end
Minimap = Widget()
function Minimap:GetWidth() return 140 end
function Minimap:GetCenter() return 0, 0 end
function Minimap:GetEffectiveScale() return 1 end
W.auctionator = { API = { v1 = { -- installed, but never scanned
  GetAuctionPriceByItemLink = function() end, GetAuctionAgeByItemLink = function() end,
    RegisterForDBUpdate = function() end,
} } }
Auctionator = W.auctionator
GetCursorPosition = function() return unpack(W.mouse or W.cursor) end
IsMouseButtonDown = function() return W.mouse ~= nil end
GameTooltip_Hide = function() end
ReloadUI = function() W.reloaded = true end
local ADDONS = { "SweatyGuildAccountant", "Auctionator" }
C_AddOns = { IsAddOnLoaded = function(n) return not W.alone and not (W.spares and W.spares[n]) end,
  GetNumAddOns = function() return #ADDONS end, GetAddOnInfo = function(i) return ADDONS[i], ADDONS[i] end,
  GetAddOnMetadata = function(n, field) assert(field == "Version") return n == 2 and "312" or "1.2.3" end,
  DoesAddOnExist = function(n) return W.spares and W.spares[n] ~= nil or false end,
  LoadAddOn = function(n) W.spares[n] = false if W.fetched then W.fetched() end return true end }
IsShiftKeyDown = function() return W.shift end
IsModifiedClick = function() return W.shift end
HandleModifiedItemClick = function() end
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
    assert(not W.cursor or not W.cursor.tab, "left a guild bank item on the cursor")
  end
  W.now = stop
end
function W.Fire(event, ...)
  W.House(event, ...)
  for _, w in ipairs(W.events[event] or {}) do w.scripts.OnEvent(w, event, ...) end
end

-- W.guild = false: not in one
GetBuildInfo = function() return "1.60.1", "71619", "Dec 1 2026", 16001 end
GetLocale = function() return "enUS" end
UnitName = function() return W.me or "Tester", W.surname end
IsLoggedIn = function() return not W.loading end
IsInGuild = function() return W.guild ~= false end
GetGuildInfo = function() if W.guild ~= false then return W.guild or "Test Guild", "Officer", 1, nil end end
GetRealZoneText = function() return "Orgrimmar" end
GetMoney = function() return W.money end
GetMaxLevelForPlayerExpansion = function() return 60 end
GetNumGuildMembers = function() return #W.roster end
GetGuildRosterInfo = function(i) local r = W.roster[i] return r[1], "", 1, r[2], "", "", "", "", true, 0, r[3], 0, 0,
  false, false, 0, r[4] end
GetPlayerInfoByGUID = function() end
IsPlayerInGuildFromGUID = function(id) for _, r in ipairs(W.roster) do if r[4] == id then return true end end return false end
C_GuildInfo = { GuildRoster = function() end }

-- items: W.items[id] = { name, quality, minLevel, stack, vendor, class, sub, itemLevel, slot, bind }.
-- refused = vendors won't take it, whatever its price says
W.items = {}
-- by = the ID of who crafted it
function W.Link(id, by)
  local item = W.items[id]
  return ("|cnIQ1:|Hitem:%d::::::::38:1485::::::::%s:|h[%s]|h|r"):format(id, by or "", item.loading and "" or item[1])
end
local function Item(link) return W.items[tonumber(link) or tonumber(tostring(link):match("item:(%d+)"))] end
C_Item = {
  GetItemCount = function(link, withBank)
    local n, id = 0, tonumber(link:match("item:(%d+)"))
    for _, s in pairs(W.bags) do if s.id == id then n = n + s.qty end end
    for _, tab in pairs(withBank and W.ownTabs or {}) do
      for _, s in pairs(tab) do if s.id == id then n = n + s.qty end end
    end
    return n + (withBank and W.ownBank and W.ownBank[id] or 0)
  end,
  GetItemInfo = function(link)
    assert(link, "Usage: GetItemInfo(item)")
    local i = Item(link)
    if not i or i.loading then return end
    if type(link) == "number" then link = W.Link(link) end
    link = link:gsub("%[%]", "[" .. i[1] .. "]")
    return i[1], link, i[2], i[8] or 1, i[3], "", "", i[4], i[9] or "", i[11] or 134400, i[5], i[6], i[7], i[10] or 2,
      0, nil, i[6] == 7
  end,
  GetItemInfoInstant = function(link) -- never has to load
    assert(link, "Usage: GetItemInfoInstant(item)")
    local i = Item(link)
    return tonumber(link:match("item:(%d+)")), "", "", i[9] or "", i[11] or 134400, i[6], i[7]
  end,
  GetItemQualityColor = function(q) return q / 5, 1, 1, "ffffffff" end,
  DoesItemExist = function(l) return W.bags[l.slot] ~= nil end,
  LockItem = function(l) W.bags[l.slot].locked = true end,
  UnlockItem = function(l) W.bags[l.slot].locked = nil end,
  GetItemLink = function(l) return W.Link(W.bags[l.slot].id) end,
  GetItemID = function(l) return W.bags[l.slot].id end,
}
-- there's a sell price in it when vendors take it, and nothing useful while the item is loading
C_TooltipInfo = { GetHyperlink = function(link)
  local i = Item(link)
  if not i or i.loading then return { lines = { { type = 0, leftText = RETRIEVING_ITEM_INFO } } } end
  local lines = { { type = 22, leftText = i[1] } }
  if i[5] > 0 and not i.refused then lines[2] = { type = 11, price = i[5] } end
  return { lines = lines }
end }
-- your own bank: W.ownTabs = { [6] = { [slot] = item } }, tabs are bags with 10 slots. the game only shows what's in
-- them while you're there
W.ownOpen = false
function W.OpenOwnBank() W.ownOpen = true W.Fire("BANKFRAME_OPENED") W.Advance(1) end
function W.CloseOwnBank() W.ownOpen = false W.Fire("BANKFRAME_CLOSED") W.Advance(1) end
C_Bank = { FetchPurchasedBankTabIDs = function(kind)
  assert(kind == Enum.BankType.Character)
  local ids = {} for id = 6, 14 do if W.ownTabs and W.ownTabs[id] then ids[#ids + 1] = id end end return ids
end }
local function Bag(bag)
  if bag == 0 then return W.bags end
  return bag >= 6 and W.ownOpen and W.ownTabs and W.ownTabs[bag] or {}
end
C_Container = {
  GetContainerNumSlots = function(bag)
    return bag == 0 and 30 or bag >= 6 and W.ownTabs and W.ownTabs[bag] and 10 or 0
  end,
  GetContainerNumFreeSlots = function(bag)
    if bag ~= 0 then return 0, 0 end
    local free = 30 for _ in pairs(W.bags) do free = free - 1 end return free, 0
  end,
  GetContainerItemInfo = function(bag, slot)
    local s = Bag(bag)[slot]
    return s and { hyperlink = W.Link(s.id, s.by), stackCount = s.qty, isBound = s.bound or false, isLocked = s.locked }
  end,
  -- picks up with an empty hand, else puts down. it arrives a bit later, until then the slot looks empty
  PickupContainerItem = function(bag, slot)
    local c = W.cursor
    if not c then
      local s = Bag(bag)[slot]
      if s and not s.locked then s.locked = true W.cursor = { bag = bag, slot = slot, item = s } end
      return
    end
    assert(c.bag >= 6 and bag == 0 and not Bag(bag)[slot], "only from the bank to an empty slot")
    W.cursor, W.grabs = nil, (W.grabs or 0) + 1
    W.coming = W.coming or {} assert(not W.coming[slot], "two for one slot") W.coming[slot] = true
    C_Timer.After(0.3, function()
      W.coming[slot], c.item.locked = nil, nil
      W.ownTabs[c.bag][c.slot], W.bags[slot] = nil, c.item
      W.Fire("BAG_UPDATE_DELAYED")
    end)
  end,
  UseContainerItem = function(_, slot) W.SellSlot(slot) end,
  SplitContainerItem = function(_, slot, n) W.cursor = { slot = slot, qty = n } end,
  GetContainerItemLink = function(_, slot) local s = W.bags[slot] return s and W.Link(s.id, s.by) end,
}
W.buyback = {}
function W.SellSlot(slot, n)
  if W.merchantRefuses then return end
  local s = W.bags[slot]
  if W.items[s.id].refused then return end
  C_Timer.After(0.2, function()
    n = n or s.qty
    table.insert(W.buyback, { id = s.id, qty = n })
    W.money = W.money + W.items[s.id][5] * n
    s.qty = s.qty - n
    if s.qty == 0 then W.bags[slot] = nil end
    if #W.buyback > 12 then table.remove(W.buyback, 1) end
    W.Fire("BAG_UPDATE_DELAYED") W.Fire("MERCHANT_UPDATE")
  end)
end
-- blind to guild bank items, like the real one
CursorHasItem = function() return W.cursor ~= nil and not W.cursor.tab end
GetCursorInfo = function() if W.cursor then return "item" end end
ClearCursor = function()
  local c = W.cursor
  W.cursor = nil
  if not c or not c.item or c.taken then return end
  if W.limit and W.limit.unlock then C_Timer.After(W.limit.unlock,
    function() c.item.locked = nil end) else c.item.locked = nil end
end
DeleteCursorItem = function() error("the addon never deletes anything") end
SellCursorItem = function() W.SellSlot(W.cursor.slot, W.cursor.qty) W.cursor = nil end
-- the game's own button. addons can't see what it sells
C_MerchantFrame = { SellAllJunkItems = function()
  for slot = 1, 30 do if W.bags[slot] and W.items[W.bags[slot].id][2] == 0 then W.SellSlot(slot) end end
end }
GetNumBuybackItems = function() return #W.buyback end
GetBuybackItemLink = function(i) return W.buyback[i] and W.Link(W.buyback[i].id) end
GetBuybackItemInfo = function(i) return "x", 1, 1, W.buyback[i].qty end
BuybackItem = function(i)
  local b = W.buyback[i]
  C_Timer.After(0.2, function()
    table.remove(W.buyback, i)
    for slot = 1, 30 do if not W.bags[slot] then W.bags[slot] = b break end end
    W.Fire("BAG_UPDATE_DELAYED")
  end)
end
YES, NO, ACCEPT, CANCEL, OKAY = "Yes", "No", "Accept", "Cancel", "Okay"
StaticPopupDialogs = {}
StaticPopup_Show = function(which, text, _, data) W.popup = { which = which, text = text, data = data } end
StaticPopup_Hide = function(which) if W.popup and W.popup.which == which then W.popup = nil end end
function W.Paste(text) local p = W.popup W.popup = nil
  StaticPopupDialogs[p.which].OnAccept({ GetEditBox = function() return { GetText = function() return text end } end }, p.data)
end
function W.Accept() local p = W.popup W.popup = nil StaticPopupDialogs[p.which].OnAccept(nil, p.data) end
MoneyInputFrame_GetCopper = function(f) return f.copper end
MoneyInputFrame_SetCopper = function(f, c) f.copper = c f.changed() end
MoneyInputFrame_SetOnValueChangedFunc = function(f, fn) f.changed = fn end
MoneyInputFrame_ClearFocus = function() end
ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }

-- the game's settings: one list of controls, plus pages addons draw themselves
InCombatLockdown = function() return W.combat or false end
SettingsPanel = Widget("Frame")
MinimalSliderWithSteppersMixin = { Label = { Right = 2 } }
local function Name(name) if type(name) == "function" then name = name() end return name end
local function Initializer(data)
  function data:AddShownPredicate() error("the game calls these unprotected, so what it does next gets blocked") end
  return data
end
CreateSettingsListSectionHeaderInitializer = function(name) assert(type(name) == "string") return Initializer({ name = name, header = true }) end
CreateSettingsButtonInitializer = function(name, text, click, about,
  search) assert(search ~= nil) return Initializer({ name = text, click = click }) end
local function Settable(kind) return function(category, setting, options, about)
  if kind == "check" then options, about = nil, options end
  local control = Initializer({ setting = setting, kind = kind, options = options, about = about })
  table.insert(category.list, control)
  return control
end end
Settings = {
  VarType = { Boolean = "boolean", Number = "number", String = "string" },
  RegisterVerticalLayoutCategory = function(name)
    W.settings = { name = name, list = {}, all = {}, pages = {}, GetID = function() return 7 end }
    return W.settings, { AddInitializer = function(_, i) table.insert(W.settings.list, i) return i end }
  end,
  RegisterCanvasLayoutSubcategory = function(category, frame, name) category.pages[name] = frame end,
  RegisterAddOnCategory = function(category) category.listed = true end,
  RegisterProxySetting = function(category, id, kind, name, default, get, set)
    assert(not category.all[id], id .. " is there twice") assert(type(Name(name)) == "string")
    assert(type(Name(default)) == kind, id)
    local s = { shown = get() }
    function s.GetValue() return get() end
    function s.Update() s.shown = get() end
    function s.SetValue(v)
      assert(type(v) == kind) if s.locked then return end
      if get() ~= v then s.locked = true set(v) s.locked = false end
      s.shown = v
    end
    function s.Default() s.SetValue(Name(default)) end
    function s.Name() return Name(name) end
    category.all[id] = s
    return s
  end,
  CreateSliderOptions = function(low, high, step) return { low = low, high = high, step = step,
    SetLabelFormatter = function(o, _, fn) o.format = fn end } end,
  CreateCheckbox = Settable("check"), CreateSlider = Settable("slider"), CreateDropdown = Settable("dropdown"),
  CreateControlTextContainer = function()
    local data = {}
    return { Add = function(_, value, label) table.insert(data, { value = value, label = label }) end,
      GetData = function() return data end }
  end,
  NotifyUpdate = function(id) local s = W.settings.all[id] if s then s.Update() end end,
  OpenToCategory = function(id) assert(id == 7) SettingsPanel:Show() end,
}
-- what you'd see on the page, and one control by its label
function W.SettingsList()
  local list = {}
  for _, c in ipairs(W.settings.list) do
    c.label = c.setting and c.setting.Name() or c.name
    table.insert(list, c)
  end
  return list
end
function W.Control(label)
  for _, c in ipairs(W.SettingsList()) do if c.label == label then return c end end
  error("no setting " .. label)
end
function W.OpenPage(name) local page = W.settings.pages[name] page:Show() page.OnRefresh(page) return page end

-- guild bank: tab 1, plus an optional reserve tab 2
MAX_GUILDBANK_TABS = 8
GetNumGuildBankTabs = function() return W.reserve and 2 or 1 end
local function TabItems(tab) return tab == 2 and W.reserve or W.bank end
GetCurrentGuildBankTab = function() return W.currentTab or 1 end
GetGuildBankTabInfo = function(tab) return tab == 2 and "Reserve" or "Tab 1", 1, true, not W.noDeposit
  and not (W.locked and W.locked[tab]), W.locked and W.locked[tab] and 0 or 10, W.remaining or -1 end
QueryGuildBankTab = function() end
-- W.answers = true: it sends the logs
QueryGuildBankLog = function(tab)
  W.asked = (W.asked or 0) + 1
  if W.answers then C_Timer.After(0.2, function() W.Fire("GUILDBANKLOG_UPDATE") end) end
end
GetGuildBankItemLink = function(tab, slot) local s = TabItems(tab)[slot] return s and W.Link(s.id, s.by) end
GetGuildBankItemInfo = function(tab, slot)
  local s = TabItems(tab)[slot]
  if s then return 134400, s.qty, s.locked or false, false, 1 end
end
W.log = {} -- of tab 1. W.log2 is tab 2's
local function TabLog(tab) return tab == 1 and W.log or tab == 2 and W.log2 or {} end
W.moneyLog = {}
GetNumGuildBankMoneyTransactions = function() return #W.moneyLog end
GetGuildBankMoneyTransaction = function(i) return unpack(W.moneyLog[i], 1, 7) end
GetNumGuildBankTransactions = function(tab) return #TabLog(tab) end
GetGuildBankTransaction = function(tab, i) return unpack(TabLog(tab)[i], 1, 10) end
local function Free(t) for i = 1, 98 do if not t[i] then return i end end end
AutoStoreGuildBankItem = function(tab, slot)
  if W.bankRefuses then return end
  local from = TabItems(tab)
  W.bags[Free(W.bags)] = from[slot]
  from[slot] = nil
  W.Fire("BAG_UPDATE_DELAYED")
  C_Timer.After(0.5, function() W.Fire("GUILDBANKBAGSLOTS_CHANGED") end) -- the bank reports later than the bags
end
-- moving things around inside the bank. what's on the cursor is locked, and so are both slots until the move lands.
-- W.limit = { burst, seconds, swallow }: past that many the bank wants a pause for each, and until then
-- the item stays on the cursor (or it takes the item and does nothing, with swallow).
-- late: it still looks like it's on the cursor after the bank took it. unlock: seconds until a slot is free again after a no
W.moves = 0
local function TooMany()
  local l = W.limit
  if not l then return false end
  l.left = math.min(l.burst, (l.left or l.burst) + (W.now - (l.t or W.now)) / l.seconds)
  l.t = W.now
  if l.left < 1 then return true end
  l.left = l.left - 1
  return false
end
SetCurrentGuildBankTab = function(tab) W.currentTab = tab end
PickupGuildBankItem = function(tab, slot, n)
  local items, c = TabItems(tab), W.cursor
  if not c then
    local item = items[slot]
    if item and not item.locked then
      item.locked = true
      W.cursor = { tab = tab, slot = slot, qty = n or item.qty, item = item }
    end
    return
  end
  local a, b = items[c.slot], items[slot]
  assert(c.tab == tab and a) if b and b.locked or W.bankRefuses or c.taken then return end
  local late = TooMany() if late and not W.limit.swallow then return end
  if W.limit and W.limit.late then c.taken = true else W.cursor = nil end
  if late or a.sticky and b and b.id == a.id then a.locked = nil return end
  if b then b.locked = true end
  W.moves = W.moves + 1
  C_Timer.After(W.lag or 0.3, function()
    a.locked = nil if b then b.locked = nil end
    if b and b.id == a.id then
      assert(b.qty + c.qty <= W.items[a.id][4], "too many for one stack")
      b.qty, a.qty = b.qty + c.qty, a.qty - c.qty
      if a.qty == 0 then items[c.slot] = nil end
    else
      assert(c.qty == a.qty, "half a stack can't swap")
      assert(not items[slot] or items[slot] == b) items[c.slot], items[slot] = b, a
    end
    W.Fire("GUILDBANKBAGSLOTS_CHANGED")
  end)
end
SplitGuildBankItem = function(tab, slot, n) assert(n > 0 and n < TabItems(tab)[slot].qty) PickupGuildBankItem(tab, slot,
  n) end
function W.Deposit(slot)
  W.bank[Free(W.bank)] = W.bags[slot]
  W.bags[slot] = nil
  W.Fire("BAG_UPDATE_DELAYED")
  C_Timer.After(0.5, function() W.Fire("GUILDBANKBAGSLOTS_CHANGED") end)
end
DepositGuildBankMoney = function(c) W.money = W.money - c W.Fire("PLAYER_MONEY") end
-- W.goldLimit = what your rank can still take out today, -1 = no limit
CanWithdrawGuildBankMoney = function() return W.goldLimit ~= 0 end
GetGuildBankWithdrawMoney = function() return W.goldLimit or -1 end
GetGuildBankMoney = function() return W.bankGold or 0 end
WithdrawGuildBankMoney = function(c)
  assert(c > 0 and c <= W.bankGold and (GetGuildBankWithdrawMoney() < 0 or c <= W.goldLimit), "more than it gives")
  W.bankGold, W.money = W.bankGold - c, W.money + c
  if (W.goldLimit or -1) > 0 then W.goldLimit = W.goldLimit - c end
  W.Fire("PLAYER_MONEY")
end
-- W.market[id] = { { price, mine, link }, ... }, cheapest first. W.owned = your auctions
W.nextID, W.market, W.owned, W.posts = 100, {}, {}, {}
local function Created(id, qty, unit)
  W.nextID = W.nextID + 1
  table.insert(W.owned, { auctionID = W.nextID, itemKey = { itemID = id }, itemLink = W.Link(id), status = 0,
    quantity = qty, buyoutAmount = unit, timeLeftSeconds = 86400 })
  W.Fire("AUCTION_HOUSE_AUCTION_CREATED", W.nextID)
end
local function Post(l, qty, unit, commodity)
  local s = W.bags[l.slot]
  if W.takeFromBags then
    W.posts[#W.posts + 1] = { id = s.id, qty = qty, unit = unit }
    s.qty = s.qty - qty
    if s.qty <= 0 then W.bags[l.slot] = nil end
  end
  local several = not commodity and qty > 1 and AuctionHouseFrame.page == "ItemSellFrame"
  if several then AuctionHouseMultisellProgressFrame:Show() end
  for i = 1, commodity and 1 or qty do
    C_Timer.After(0.1 * i, function()
      Created(s.id, commodity and qty or 1, unit)
      if several then W.Fire("AUCTION_MULTISELL_UPDATE", i, qty) end
    end)
  end
end
local function Warn() W.StaticWarn = true W.Fire("AUCTION_HOUSE_POST_WARNING") return true end
C_AuctionHouse = {
  CalculateItemDeposit = function(l, d, qty) return W.rate and W.rate(W.bags[l.slot].id, d, qty) or 50 * qty end,
  CalculateCommodityDeposit = function(id, d, qty) return W.rate and W.rate(id, d, qty) or 10 * qty end,
  PostItem = function(l, _, qty, _, unit) if W.warn then return Warn() end if not W.silent then Post(l, qty, unit,
    false) end return false end,
  PostCommodity = function(l, _, qty, unit) if W.warn then return Warn() end if not W.silent then Post(l, qty, unit,
    true) end return false end,
  ConfirmPostItem = function(l, _, qty, _, unit) Post(l, qty, unit, false) end,
  ConfirmPostCommodity = function(l, _, qty, unit) Post(l, qty, unit, true) end,
  IsThrottledMessageSystemReady = function() return not W.throttled end,
  IsSellItemValid = function(l) return not W.bags[l.slot].bound end,
  GetAvailablePostCount = function(l)
    local n = 0
    for _, s in pairs(W.bags) do if s.id == W.bags[l.slot].id then n = n + s.qty end end
    return n
  end,
  GetItemCommodityStatus = function(l) return W.items[W.bags[l.slot].id][4] > 1 and 2 or 1 end,
  MakeItemKey = function(id) return { itemID = id, itemLevel = 0 } end,
  GetItemKeyFromItem = function(l) return { itemID = W.bags[l.slot].id } end,
  SendSellSearchQuery = function() end, SendBrowseQuery = function() end, RequestMoreBrowseResults = function() end,
    ReplicateItems = function() end,
  SendSearchQuery = function(key) C_Timer.After(0.2, function()
    W.Fire(W.items[key.itemID][4] > 1 and "COMMODITY_SEARCH_RESULTS_UPDATED" or "ITEM_SEARCH_RESULTS_UPDATED",
      W.items[key.itemID][4] > 1 and key.itemID or key) end) end,
  SendSellSearchQuery = function(key) C_Timer.After(0.2, function() W.Fire("ITEM_SEARCH_RESULTS_UPDATED", key) end) end,
  GetNumCommoditySearchResults = function(id) return #(W.market[id] or {}) end,
  GetCommoditySearchResultInfo = function(id, i)
    local r = W.market[id] and W.market[id][i]
    -- own = how many of them are yours, when it's not all of the row
    return r and { unitPrice = r[1], quantity = r.qty or 1, containsOwnerItem = r[2] or false,
      numOwnerItems = r.own or r[2] and (r.qty or 1) or 0 }
  end,
  GetNumItemSearchResults = function(key) return #(W.market[key.itemID] or {}) end,
  GetItemSearchResultInfo = function(key, i)
    local r = W.market[key.itemID][i]
    return { buyoutAmount = r[1], quantity = r.qty or 1, containsOwnerItem = r[2] or false, itemLink = r[3] or W.Link(key.itemID),
      itemKey = key }
  end,
  QueryOwnedAuctions = function() C_Timer.After(0.1, function() W.Fire("OWNED_AUCTIONS_UPDATED") end) end,
  GetNumOwnedAuctions = function() return #W.owned end,
  GetOwnedAuctionInfo = function(i) return W.owned[i] end,
  HasFullOwnedAuctionResults = function() return true end,
  CanCancelAuction = function() return true end,
  GetCancelCost = function() return W.bidCost or 0 end,
  CancelAuction = function(id)
    for i, o in ipairs(W.owned) do if o.auctionID == id then table.remove(W.owned, i) break end end
    C_Timer.After(0.1, function() W.Fire("AUCTION_CANCELED", id) end)
  end,
}

-- the game's own auction house window, as far as its Sell page goes
AuctionHouseMultisellProgressFrame = Widget("Frame")
AuctionHouseFrame = Widget("Frame")
for _, name in ipairs({ "ItemSellFrame", "CommoditiesSellFrame" }) do
  local page = Widget("Frame")
  function page:GetItem() return self.item end
  AuctionHouseFrame[name] = page
end
function AuctionHouseFrame:ClearPostItem()
  for _, name in ipairs({ "ItemSellFrame", "CommoditiesSellFrame" }) do
    local item = self[name].item
    if item and C_Item.DoesItemExist(item) then C_Item.UnlockItem(item) end
    self[name].item = nil
  end
end
function AuctionHouseFrame:SetPostItem(item)
  if not C_AuctionHouse.IsSellItemValid(item) or AuctionHouseMultisellProgressFrame:IsShown() then return end
  self:ClearPostItem()
  local stacks = C_AuctionHouse.GetItemCommodityStatus(item) == 2
  self.page = stacks and "CommoditiesSellFrame" or "ItemSellFrame"
  self.displayMode, self[self.page].item = self.page, item
  C_Item.LockItem(item)
  C_AuctionHouse[stacks and "SendSearchQuery" or "SendSellSearchQuery"](C_AuctionHouse.GetItemKeyFromItem(item))
end
-- what that window does before the addon hears of it
function W.House(event, a, b)
  local house = AuctionHouseFrame
  local sword = house.ItemSellFrame.item
  if event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" and a == 21 then
    house:Show()
  elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" and a == 21 then
    house:Hide()
    for _, f in ipairs(W.frames) do if f.parent == house and f.scripts.OnHide then f.scripts.OnHide(f) end end
    W.leftOnPage = house.ItemSellFrame.item or house.CommoditiesSellFrame.item
    house:ClearPostItem()
  elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
    assert(not sword or C_Item.DoesItemExist(sword), "the Sell page calls an empty slot an error")
  elseif event == "AUCTION_MULTISELL_UPDATE" and a == b then
    AuctionHouseMultisellProgressFrame:Hide()
    house:ClearPostItem()
  end
end
function W.ResetHouse()
  AuctionHouseMultisellProgressFrame:Hide()
  AuctionHouseFrame:Hide()
  AuctionHouseFrame.ItemSellFrame.item, AuctionHouseFrame.CommoditiesSellFrame.item = nil, nil
  AuctionHouseFrame.page, AuctionHouseFrame.displayMode = nil, nil
end
W.ResetHouse()

-- mail. newest first, like the game
AUCTION_EXPIRED_MAIL_SUBJECT, AUCTION_REMOVED_MAIL_SUBJECT = "Auction expired: %s", "Auction cancelled: %s"
ATTACHMENTS_MAX_RECEIVE = 16
-- the game's invoice says how many, also for one. qty = nil is a mail that doesn't
function W.SaleMail(name, qty, gross, cut, refund)
  table.insert(W.inbox, 1, { subject = "Auction successful: " .. name, expires = W.now + 30 * 86400,
    money = gross - cut + refund, invoice = { "seller", name, "Buyer", gross, gross, refund, cut, 0, 0, 0, qty } })
end
function W.PendingMail(name, gross, cut, refund)
  table.insert(W.inbox, 1, { subject = "Sale pending: " .. name, expires = W.now + 30 * 86400,
    invoice = { "seller_temp_invoice", name, "Buyer", gross, gross, refund, cut, 60, 1, 0 } })
end
function W.BackMail(kind, name, qty)
  table.insert(W.inbox, 1, { subject = "Auction " .. kind .. ": " .. name, expires = W.now + 30 * 86400,
    item = { name, qty } })
end
TakeInboxMoney = function(i) W.inbox[i].money = 0 end
GetInboxNumItems = function() return #W.inbox end
GetInboxHeaderInfo = function(i) local m = W.inbox[i] return nil, nil, "Auction House", m.subject, m.money or 0, 0,
  (m.expires - W.now) / 86400, m.item and 1 or nil end
GetInboxInvoiceInfo = function(i) local m = W.inbox[i] if m.invoice
  and not m.loading then return unpack(m.invoice, 1, 11) end end
CopyTable = function(t) local c = {} for k, v in pairs(t) do c[k] = type(v) == "table" and CopyTable(v) or v end return c end
local function MailItem(i)
  local m = W.inbox[i]
  for id, info in pairs(W.items) do if m and m.item and info[1] == m.item[1] then return id, m.item[2] end end
end
GetInboxItemLink = function(i, slot) local id = slot == 1 and MailItem(i) return id and W.Link(id) or nil end
TakeInboxItem = function(i)
  local id, qty = MailItem(i)
  table.insert(W.bags, { id = id, qty = qty })
  W.inbox[i].item = nil
  table.remove(W.inbox, i)
  W.Fire("BAG_UPDATE_DELAYED") W.Fire("MAIL_INBOX_UPDATE")
end
GetInboxItem = function(i, slot) local m = W.inbox[i] if m.item and slot == 1 then return m.item[1], 1, nil,
  m.item[2] end end
UnitFactionGroup = function() return W.faction or "Horde" end
Enum.BankType = { Character = 0, Guild = 1, Account = 2 }
Enum.GameRule = { HardcoreRuleset = 10, PvPRuleset = 213, RPRuleset = 214 }
C_GameRules = { IsGameRuleActive = function(rule) return (W.rules or { [213] = true, [214] = true })[rule]
  or false end }
GetCurrentRegion = function() return W.region or 1 end
-- not the real formats, but just as picky: half a text is an error, and what comes out is a copy
local function Written(v)
  if type(v) == "table" then
    local parts = {}
    for k, x in pairs(v) do parts[#parts + 1] = "[" .. Written(k) .. "]=" .. Written(x) end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  assert(v == nil or type(v) == "number" or type(v) == "string" or type(v) == "boolean", "can't save a " .. type(v))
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

return W
