-- our page in the game's settings, and the minimap button
local _, ns = ...

local Look = ns.Look
local Button, Text, Hint = Look.Button, Look.Text, Look.Hint

-- returns Show(text, data), and the buttons get that data
local function Popup(name, dialog)
  name = "SWEATYGUILDGOALS_" .. name
  dialog.text, dialog.timeout, dialog.whileDead, dialog.hideOnEscape, dialog.preferredIndex = "%s", 0, 1, 1, 3
  StaticPopupDialogs[name] = dialog
  return function(text, data) StaticPopup_Show(name, text, nil, data) end
end
-- with text to copy, or an empty box to paste it in
local function Fill(dialog, text)
  local box = dialog:GetEditBox()
  box:SetMaxLetters(0)
  box:SetText(type(text) == "string" and text or "")
  box:SetFocus()
  box:HighlightText()
end
local function Close(box) box:GetParent():Hide() end

local Ask = Popup("ASK", { button1 = YES, button2 = NO, OnAccept = function(_, yes) yes() end })
local AskWhich = Popup("WHICH", { button1 = "Keep mine", button2 = CANCEL, button3 = "Use the backup",
  OnAccept = function(_, pick) pick(false) end, OnAlt = function(_, pick) pick(true) end })
local Copy = Popup("COPY", { button1 = CLOSE, hasEditBox = 1, editBoxWidth = 420, OnShow = Fill,
  EditBoxOnEnterPressed = Close, EditBoxOnEscapePressed = Close })
local Paste = Popup("PASTE", { button1 = OKAY, button2 = CANCEL, hasEditBox = 1, editBoxWidth = 420, OnShow = Fill,
  EditBoxOnEscapePressed = Close, OnAccept = function(dialog, done) done(dialog:GetEditBox():GetText()) end })

-- what a backup has that you don't, or nil
local function News(found)
  local new = {}
  if found.gifts > 0 then new[1] = found.gifts .. " from chat" end
  if found.lines > 0 then new[#new + 1] = found.lines .. " from the guild bank" end
  return #new > 0 and table.concat(new, ", ") or nil
end

-- and where it says something else
local MOST = 5
local function Differences(differs)
  local says = { "\nThe backup has " .. (#differs == 1 and "this one" or "these") .. " differently:" }
  for i = 1, math.min(MOST, #differs) do
    local gift, how = unpack(differs[i])
    says[#says + 1] = ("%s, %s: %s"):format(gift.who, ns.What(gift), how)
  end
  if #differs > MOST then says[#says + 1] = "and " .. #differs - MOST .. " more" end
  return table.concat(says, "\n")
end

local function BuildSettings(page)
  local picked, choices, Refresh = nil, {}, nil -- picked = a guild, or nil for everything
  local title, below = Text(page, "big"), CreateFrame("Frame", nil, page)
  title:SetPoint("TOPLEFT", 10, -10)
  title:SetText("Backup")
  below:SetSize(600, 160)
  local has = Text(below)
  has:SetPoint("TOPLEFT", 10, 0)

  local function PutBack(text)
    local backup = ns.ReadBackup(text)
    if not backup then ns.Print("That's not a whole backup.") return end
    local lost = ns.NotInBackup(backup)
    local says = ("%s goes back to how %s on %s."):format(backup.guild or "Everything",
      backup.by == ns.Me() and "it was" or backup.by .. " had it", date("%b %d, %H:%M", backup.t))
    if lost > 0 then
      says = says .. "\n" .. Look.Colored(Look.BAD, "Newer lines from chat and the bank that go away: " .. lost)
    end
    Ask(says, function()
      ns.PutBack(backup)
      ns.DropWindow()
      if backup.all then ns.ShowMinimapButton(not ns.db.settings.minimap.hide) end
      picked = backup.guild
      Refresh()
    end)
  end
  local copy = Button(below, "Copy backup", 110, function()
    Copy("Ctrl+C, then paste it in a file.", ns.BackupText(picked))
  end)
  copy:SetPoint("TOPLEFT", 8, -24)
  Hint(copy, function()
    return picked and "Its goals and donations, to keep or to give to somebody else." or "All guilds and your settings."
  end)
  local restore = Button(below, "Restore", 110, function() Paste("Paste a backup here.", PutBack) end)
  restore:SetPoint("LEFT", copy, "RIGHT", 4, 0)
  Hint(restore, "From a backup, of a guild or of everything. It asks first.")
  local function Merge(text)
    local backup = ns.ReadBackup(text)
    local books = backup and ns.BooksIn(backup, picked)
    if not books then
      ns.Print(backup and "That's a backup of another guild." or "That's not a whole backup.")
      return
    end
    local found = ns.LookIn(picked, books)
    local new, differs = News(found), found.differs
    if not new and #differs == 0 then ns.Print("You have all of that already.") return end
    new = "New donations: " .. (new or "none")
    local function Done(theirs)
      found.Merge(theirs)
      Refresh()
    end
    if #differs > 0 then AskWhich(new .. "\n" .. Differences(differs), Done)
    else Ask(new .. "\nAdd them?", Done) end
  end
  local merge = Button(below, "Merge", 110, function() Paste("Paste a backup of this guild here.", Merge) end)
  merge:SetPoint("LEFT", restore, "RIGHT", 4, 0)
  Hint(merge, "Adds the donations from a backup that you don't have. It asks first.")
  local function Before() return picked and ns.db.undo[picked] or not picked and ns.db.undoAll or nil end
  local undo = Button(below, "Undo", 110, function() PutBack(Before().text) end)
  Hint(undo, "Back to how it was before that.")

  local line = Look.Line(below)
  line:SetPoint("TOPLEFT", 10, -68)
  line:SetPoint("TOPRIGHT", -10, -68)
  local debug, words = CreateFrame("CheckButton", nil, below, "UICheckButtonTemplate"), Text(below)
  debug:SetSize(24, 24)
  debug:SetPoint("TOPLEFT", 6, -84)
  debug:SetScript("OnClick", function(self)
    ns.db.settings.debug = self:GetChecked() and true or false
    ns.Refresh()
  end)
  words:SetPoint("LEFT", debug, "RIGHT", 6, 0)
  words:SetText("Debug")
  Hint(debug, "Shows the Debug tab in the window.")

  local function Choose(names)
    local x, top = 8, -40
    for i = 1, #names + 1 do
      choices[i] = choices[i] or Look.Plain(Look.Choice, page, "", 100, function(self)
        picked = self.guild
        Refresh()
      end)
      local b, name = choices[i], names[i]
      b.guild = name
      b:SetText(name or "Everything")
      b:SetWidth(b:GetTextWidth() + 30)
      if x > 8 and x + b:GetWidth() > 600 then x, top = 8, top - 26 end
      b:SetPoint("TOPLEFT", x, top)
      Look.Pick(b, name == picked)
      x = x + b:GetWidth() + 2
    end
    for i, b in ipairs(choices) do b:SetShown(i <= #names + 1) end
    below:SetPoint("TOPLEFT", 0, top - 38)
  end

  function Refresh(opened)
    local names = {}
    for name in pairs(ns.db.guilds) do names[#names + 1] = name end
    table.sort(names)
    if opened then picked = ns.Guild() and GetGuildInfo("player") or nil end
    if not ns.db.guilds[picked or ""] then picked = nil end
    Choose(names)
    local guild = ns.db.guilds[picked or ""]
    has:SetText(guild and ("Goals: %d. Donations from chat or by hand: %d."):format(#guild.goals, #guild.gifts)
      or "All guilds and your settings.")
    merge:SetShown(guild ~= nil and guild.canEdit == true)
    undo:SetPoint("LEFT", merge:IsShown() and merge or restore, "RIGHT", 4, 0)
    undo:SetShown(Before() ~= nil)
    debug:SetChecked(ns.db.settings.debug)
  end
  return Refresh
end

local category
local comeBack = false -- the window was open, so it returns when you close the settings
ns.On("ADDON_LOADED", function(name)
  if name ~= "SweatyGuildGoals" then return end
  local page, Refresh = CreateFrame("Frame"), nil
  page:Hide()
  function page.OnRefresh()
    Refresh = Refresh or Look.Plain(BuildSettings, page)
    Refresh(true)
  end
  category = Settings.RegisterCanvasLayoutCategory(page, "Sweaty Guild Goals")
  Settings.RegisterAddOnCategory(category)
  SettingsPanel:HookScript("OnHide", function()
    if not comeBack then return end
    comeBack = false
    -- right after this the game closes one open window, or else opens its menu. so it gets ours to close, and then
    -- we're back
    ns.ShowPage()
    C_Timer.After(0, function() ns.ShowPage() end)
  end)
end)

function ns.OpenSettings()
  if InCombatLockdown() then ns.Print("The settings can't open in combat.") return end
  comeBack = ns.IsOpen()
  if comeBack then ns.ToggleWindow() end
  Settings.OpenToCategory(category:GetID())
end

-- a plain button on purpose, not LibDBIcon's: with two addons collecting buttons, that one leaves an empty slot
local minimapButton

ns.On("PLAYER_LOGIN", function()
  local settings = ns.db.settings.minimap
  local b = CreateFrame("Button", "SweatyGuildGoalsMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("AnyUp")
  b:RegisterForDrag("LeftButton")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local back = b:CreateTexture(nil, "BACKGROUND")
  back:SetSize(24, 24)
  back:SetPoint("CENTER")
  back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetSize(18, 18)
  icon:SetPoint("CENTER")
  icon:SetTexture(Look.ICON)
  local ring = b:CreateTexture(nil, "OVERLAY")
  ring:SetSize(53, 53)
  ring:SetPoint("TOPLEFT")
  ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

  local function Place()
    -- starts next to the Accountant's, not on top of it
    local angle, radius = math.rad(settings.pos or 200), Minimap:GetWidth() / 2 + 5
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
  end
  local function Drag()
    local x, y = Minimap:GetCenter()
    local mouseX, mouseY = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    settings.pos = math.deg(math.atan2(mouseY / scale - y, mouseX / scale - x)) % 360
    Place()
  end
  b:SetScript("OnDragStart", function() b:SetScript("OnUpdate", Drag) end)
  b:SetScript("OnDragStop", function() b:SetScript("OnUpdate", nil) end)
  b:SetScript("OnClick", ns.ToggleWindow)
  Look.Tooltip(b, function()
    GameTooltip:AddLine("Sweaty Guild Goals")
    for _, goal in ipairs(ns.Guild() and ns.OpenGoals() or {}) do
      GameTooltip:AddDoubleLine(ns.GoalName(goal), select(2, ns.Share(goal)), 1, 1, 1, 1, 1, 1)
    end
  end, "ANCHOR_LEFT")
  Place()
  b:SetShown(not settings.hide)
  minimapButton = b
end)

function ns.ShowMinimapButton(on)
  ns.db.settings.minimap.hide = not on
  minimapButton:SetShown(on)
  if not on then ns.Print("Minimap button hidden. /goals minimap brings it back.") end
end
