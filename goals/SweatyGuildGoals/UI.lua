-- the window with its tabs, and the two pages with a text to copy: Report and Guild info
local _, ns = ...

local Look = ns.Look
local Text, Hint = Look.Text, Look.Hint

local window
local pages, current = {}, "goals"

-- a text to copy. Grab() marks all of it and takes the keyboard, otherwise Ctrl+C goes to the game. Fill(text, always)
-- writes it
local function ToCopy(page, edit)
  local shown
  function page.Leave() edit:ClearFocus() end
  function edit:HasStickyFocus() return window:IsMouseOver() end -- the game takes it at every click next to the box
  local function Grab()
    if not edit:IsVisible() then return end
    edit:SetFocus()
    edit:HighlightText()
  end
  edit:HookScript("OnMouseUp", Grab)
  edit.around:HookScript("OnMouseUp", Grab)
  edit:HookScript("OnTextChanged", function(_, typed)
    if not typed then return end
    edit:SetText(shown)
    Grab()
  end)
  return Grab, function(text, always)
    if text == shown and not always then return end
    shown = text
    edit:SetText(text)
    if edit:HasFocus() then edit:HighlightText() end
  end
end

local INNER, BELOW = Look.INNER, Look.BELOW
local HALF = INNER / 2 - 37 -- of a box, for its text
local function BuildReport(page)
  local function Half(words, mono, ...)
    local half, label = CreateFrame("Frame", nil, page), Text(page, "label")
    half:SetPoint("TOPLEFT", page, ...)
    half:SetPoint("BOTTOM")
    half:SetWidth(INNER / 2 - 5)
    label:SetPoint("BOTTOMLEFT", half, "TOPLEFT", 2, 6)
    label:SetText(words)
    return Look.TextBox(half, HALF, mono)
  end
  local edit = Half("Copy this (Ctrl+C)", false, "TOPLEFT", 0, -22)
  local preview = Half("Preview", true, "TOP", 5, -22)
  local Grab, Fill = ToCopy(page, edit)
  local format, buttons, before = "discord", {}, nil

  local function Show(grab)
    local text, sheet
    if format == "discord" then text = ns.Leaderboard() else text, sheet = ns.LeaderSheet(format == "csv") end
    edit:SetWidth(sheet and HALF or INNER) -- the lines of ==== can be too wide in some fonts
    Fill(text)
    sheet = sheet or text:match("^```\n(.*)\n```$")
    if sheet ~= before then preview.Show(sheet) end
    before = sheet
    if grab then Grab() end
    for id, b in pairs(buttons) do Look.Pick(b, id == format) end
  end
  for i, choice in ipairs({ { "sheets", "Format for Sheets", "Pastes into Google Sheets or Excel." },
    { "discord", "Format for Discord", "Pastes into Discord as one message." },
    { "csv", "Format CSV", "For a .csv file." } }) do
    local b = Look.Choice(page, choice[2], 140, function()
      format = choice[1]
      Show(true)
    end)
    b:SetPoint("LEFT", page, "BOTTOMLEFT", (i - 1) * 146, -BELOW / 2)
    Hint(b, choice[3])
    buttons[choice[1]] = b
  end
  return Show
end

local function BuildInfo(page)
  local open
  local edit = Look.TextBox(page, INNER - 46)
  local Grab, Fill = ToCopy(page, edit)
  local says, update = Look.Foot(page, 0, "Update guild info", Grab)
  Hint(update, "Marks the text, so you can copy it.")
  edit:HookScript("OnEditFocusGained", function()
    ns.Watch()
    ns.Refresh()
  end)
  edit:HookScript("OnEditFocusLost", function() ns.Refresh() end)

  -- pressed = you came here with a button that says so
  return function(opened, pressed)
    local behind = ns.IsBehind()
    local news = behind or ns.HasNews()
    local problem = (news or not ns.CanEdit() or not ns.InfoText()) and ns.Problem()
    open = news and not problem
    local text = (open and ns.WholeInfo() or ns.InfoText()) or ""
    local light = open and 1 or 0.5
    edit:SetTextColor(light, light, light)
    edit:SetEnabled(open)
    Fill(text, opened)
    if pressed and open then
      Grab()
      C_Timer.After(0.1, Grab) -- something can take it when you let go of the mouse
    end
    if open then ns.Copied(text) end
    Look.Enable(update, open)
    local words = problem or open and (edit:HasFocus()
        and "Press Ctrl+C. Then in the guild window: Guild Info, the lower Edit, Ctrl+A, Ctrl+V, Accept."
        or behind and "Please update the guild info." or "The newest donations aren't in there yet.")
      or ns.IsOdd() and "It's saved, but it isn't just what you copied." or "The guild info is up to date."
    says:SetText(open and words or Look.Colored(Look.GRAY, words))
  end
end

-- a page is built once: Build(frame) returns Refresh(opened, pressed), opened = you just came there. the frame can have
-- Leave(), Link(link) and TakeName(name)
local PAGES = {
  { "goals", "Goals", ns.BuildGoals, "The goals, and who gave what." },
  { "report", "Report", BuildReport, "The leaderboard, to post or save." },
  { "info", "Guild info", BuildInfo, "The text that tells everybody the goals." },
  { "debug", "Debug", ns.BuildDebug, "What works in your game, and old guild chat." }, -- only if you want it
}

tinsert(UISpecialFrames, "SweatyGuildGoalsFrame") -- escape closes it

local function NeedsPaste() return ns.CanEdit() and ns.IsBehind() end

local function Create()
  window = Look.Window("SweatyGuildGoalsFrame", "Sweaty Guild Goals", Look.WIDTH, Look.HEIGHT)
  window:SetToplevel(true)
  window:SetClampedToScreen(true)
  window:SetMovable(true)
  window:EnableMouse(true)
  window:RegisterForDrag("LeftButton")
  window:SetScript("OnDragStart", window.StartMoving)
  window:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    ns.db.settings.position = { self:GetLeft(), self:GetTop() }
  end)
  local p = ns.db.settings.position
  if p then window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p[1], p[2]) else window:SetPoint("CENTER") end

  for i, page in ipairs(PAGES) do
    local id, label, Build, about = unpack(page)
    local frame = CreateFrame("Frame", nil, window)
    frame:SetPoint("TOPLEFT", Look.SIDE, -Look.ABOVE)
    frame:SetPoint("BOTTOMRIGHT", -Look.SIDE, Look.BELOW)
    local button = Look.Choice(window, label, 110, function() ns.ShowPage(id, true) end, true)
    button:SetPoint("TOPLEFT", Look.SIDE + (i - 1) * 114, -32)
    Hint(button, function() return id == "info" and NeedsPaste() and "The guild info needs an update." or about end)
    pages[id] = { frame = frame, button = button, Refresh = Build(frame) }
  end
  local line = Look.Line(window)
  line:SetPoint("BOTTOMLEFT", Look.SIDE, Look.BELOW)
  line:SetPoint("BOTTOMRIGHT", -Look.SIDE, Look.BELOW)
  Look.Cog(window, ns.OpenSettings)
  Look.Switch(window, function(daylight)
    ns.db.settings.daylight = daylight
    ns.DropWindow()
    ns.ShowPage(current)
  end)
  window:Hide()
end

-- it gets made again when you open it
function ns.DropWindow()
  if window then window:Hide() end
  window = nil
  wipe(pages)
end

function ns.IsOpen() return window ~= nil and window:IsShown() end

function ns.Refresh(opened, pressed)
  if not ns.IsOpen() or not ns.Guild() then return end
  if current == "debug" and not ns.db.settings.debug then current = "goals" end
  pages.debug.button:SetShown(ns.db.settings.debug)
  pages.info.button:SetText("Guild info" .. (NeedsPaste() and " |cffff2020!|r" or ""))
  for id, page in pairs(pages) do
    page.frame:SetShown(id == current)
    Look.Pick(page.button, id == current)
  end
  pages[current].Refresh(opened, pressed)
end

function ns.ShowPage(id, pressed)
  if not ns.Guild() then ns.Print("You're not in a guild, or it hasn't loaded yet.") return end
  if not window then
    local daylight = Look.Choose(ns.db.settings.daylight)
    local ok, err = pcall(Create)
    if not ok and daylight then
      -- a DaylightUI update changed something: carry on with the game's look
      ns.DropWindow()
      Look.Choose(false)
      Create()
      ns.Print("Couldn't use DaylightUI's look. (%s)", tostring(err))
    elseif not ok then
      error(err, 0)
    end
  end
  if ns.IsOpen() then pages[current].frame.Leave() end
  current = id or current
  ns.Log("page: %s", current)
  C_GuildInfo.GuildRoster()
  window:Show()
  window:Raise()
  ns.Refresh(true, pressed)
end

function ns.ToggleWindow()
  if ns.IsOpen() then window:Hide() else ns.ShowPage(current) end
end

-- however fast events arrive
local waiting = false
function ns.RefreshSoon()
  if waiting then return end
  waiting = true
  C_Timer.After(0.1, function()
    waiting = false
    ns.Refresh()
  end)
end
ns.OnChange(ns.RefreshSoon)
ns.On("GET_ITEM_INFO_RECEIVED", ns.RefreshSoon)

-- shift-click an item or a player anywhere, unless you're typing in chat. a link in chat comes by twice for one click
local function IsListening() return ns.IsOpen() and not ChatFrameUtil.GetActiveWindow() end
local before
local function Linked(link)
  if not link or not IsListening() or link == before then return end
  before = link
  C_Timer.After(0, function() before = nil end)
  local page = pages[current].frame
  if page.Link and ns.ItemID(link) then page.Link(link) end
end
hooksecurefunc(ChatFrameUtil, "InsertLink", Linked)
if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", Linked) end -- its old name, some addons use it
hooksecurefunc("SetItemRef", function(link, _, button)
  local name = button == "LeftButton" and IsModifiedClick("CHATLINK") and link:match("^player%a*:([^:]+)")
  if not name or not IsListening() then return end
  local box, page = Look.naming, pages[current].frame
  if box and box:IsVisible() then box.Take(ns.ShortName(name))
  elseif page.TakeName then page.TakeName(ns.ShortName(name)) end
end)

TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
  local id = data and data.id
  if not id or issecretvalue(id) or tooltip:IsForbidden() or not ns.Guild() then return end
  local first = true
  for _, goal in ipairs(ns.OpenGoals()) do
    local says, still
    if ns.Asks(goal, id) then says, still = ns.Needs(goal, id) end
    if still then
      if first then
        tooltip:AddLine(" ")
        tooltip:AddLine("|T" .. Look.ICON .. ":18|t GUILD GOAL ITEM!", 1, 0.5, 0.1)
      end
      first = false
      tooltip:AddLine(("%s (%s)"):format(ns.GoalName(goal), says), 1, 1, 1)
    end
  end
end)
