-- how the window looks. if you run DaylightUI it's drawn through their addon API, so your font, accent and
-- window style come along for the ride. if you don't, or picked "Original", you get the normal game look
local _, ns = ...

local Look = { ICON = "Interface\\AddOns\\SweatyGuildGoals\\icon" }
ns.Look = Look
local D -- DaylightUI's API while we're drawing with it

-- nil if it isn't installed, or too old to draw with
function Look.Daylight()
  local api = DaylightUI and DaylightUI.API
  return api and api.major == 1 and (api.minor or 0) >= 18 and api or nil
end

-- called before the window is made
function Look.Choose(allowed)
  D = allowed and Look.Daylight() or nil
  return D ~= nil
end

-- in the game's look, whatever you picked. for a page in its settings
function Look.Plain(draw, ...)
  local daylight = D
  D = nil
  local result = draw(...)
  D = daylight
  return result
end

-- kind = { game font, DaylightUI size, DaylightUI color }. two sizes for the whole addon: big for the headline of a
-- page, and one for everything else
local TEXT = {
  big = { "GameFontHighlightLarge", "title", "VALUE" },
  body = { "GameFontHighlight", "body", "VALUE" },
  label = { "GameFontNormal", "body", "LABEL" },
  off = { "GameFontDisable", "body", "OFF" },
}
function Look.Text(parent, kind)
  local style = TEXT[kind or "body"]
  local t
  if D then
    t = D.Text(parent, style[2], "LEFT")
    local c = D.Colors()[style[3]]
    if c then t:SetTextColor(c[1], c[2], c[3]) end
  else
    t = parent:CreateFontString(nil, "OVERLAY", style[1])
    t:SetJustifyH("LEFT")
  end
  t:SetWordWrap(false)
  return t
end

-- DaylightUI's controls get the game's own calls, so nothing below has to know which one it got
local function Words(b)
  function b:SetText(words) self.text:SetText(words) end
  return b
end

local function Label(b) return tostring((type(b.text) == "table" and b.text or b):GetText()) end

local function OnPress(b, onClick)
  b:SetScript("OnClick", function(self, ...)
    ns.Log("press: %s", Label(self))
    onClick(self, ...)
  end)
end

-- Fill() adds the lines, or returns false when there's nothing to say
function Look.Tooltip(widget, Fill, anchor)
  widget:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, anchor or "ANCHOR_RIGHT")
    if Fill() ~= false then GameTooltip:Show() end
  end)
  widget:HookScript("OnLeave", GameTooltip_Hide)
end

-- title can be a function, for a button that changes. it can return the text as well
function Look.Hint(widget, title, text)
  if widget.SetMotionScriptsWhileDisabled then widget:SetMotionScriptsWhileDisabled(true) end
  Look.Tooltip(widget, function()
    local first, more = title, text
    if type(title) == "function" then first, more = title() end
    if not first then return false end
    if not more then GameTooltip:AddLine(first, 1, 1, 1, true) return end
    GameTooltip:AddLine(first)
    GameTooltip:AddLine(more, 1, 1, 1, true)
  end)
  if widget:HasScript("OnClick") then widget:HookScript("OnClick", GameTooltip_Hide) end
end

local TALL = 24 -- every button
function Look.Button(parent, text, width, onClick)
  local b
  if D then
    b = Words(D.Button(parent, text, TALL))
  else
    b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetText(text)
  end
  b:SetSize(width, TALL)
  OnPress(b, onClick)
  return b
end

function Look.Enable(b, on)
  on = on and true or false
  if b.enabledNow == on then return end -- leave it alone, you may be clicking it
  b.enabledNow = on
  if b.SetOff then b.SetOff(not on) else b:SetEnabled(on) end
end

-- the button that matters most on a page
function Look.Main(b) if D and D.MainButton then D.MainButton(b, true) end end

-- one of a few choices. Look.Pick shows which one is on
function Look.Choice(parent, text, width, onClick, isTab)
  if not D then return Look.Button(parent, text, width, onClick) end
  local b = Words(isTab and D.Tab(parent, text) or D.Chip(parent, text))
  b:SetSize(width, TALL)
  OnPress(b, onClick)
  return b
end

function Look.Pick(b, on)
  if b.Pick then b.Pick(on, true) elseif b.SetOn then b.SetOn(on) else b:SetEnabled(not on) end
end

-- one line to type in. onType(text) only runs for what you type, not for SetText
function Look.Entry(parent, width, onType, hint)
  local e
  if D then
    e = D.Input(parent, { hint = hint })
    e:SetSize(width, 24)
  else
    e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    e:SetSize(width, 20)
    e:SetAutoFocus(false)
    if hint then
      local gray = Look.Text(e, "off")
      gray:SetPoint("LEFT", 4, 0)
      gray:SetText(hint)
      e:HookScript("OnTextChanged", function(self) gray:SetShown(self:GetText() == "") end)
    end
  end
  e:HookScript("OnTextChanged", function(self, typed) if typed then onType(self:GetText()) end end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return e
end

function Look.List(parent)
  local list = CreateFrame("Frame", nil, parent)
  list:SetFrameStrata("TOOLTIP")
  list:EnableMouse(true)
  local edge, back = list:CreateTexture(nil, "BACKGROUND"), list:CreateTexture(nil, "BORDER")
  edge:SetAllPoints()
  edge:SetColorTexture(0.45, 0.42, 0.36)
  back:SetPoint("TOPLEFT", 1, -1)
  back:SetPoint("BOTTOMRIGHT", -1, 1)
  back:SetColorTexture(0.06, 0.06, 0.06)
  return list
end

-- how far something is, with room for a few words on it
function Look.Bar(parent, height)
  local bar = CreateFrame("Frame", nil, parent)
  bar:SetHeight(height)
  local back = bar:CreateTexture(nil, "BACKGROUND")
  back:SetAllPoints()
  back:SetColorTexture(0, 0, 0, 0.45)
  local full = bar:CreateTexture(nil, "ARTWORK")
  full:SetPoint("TOPLEFT")
  full:SetPoint("BOTTOMLEFT")
  local shine = bar:CreateTexture(nil, "ARTWORK", nil, 1)
  shine:SetPoint("TOPLEFT", full)
  shine:SetPoint("TOPRIGHT", full)
  shine:SetHeight(height / 2)
  shine:SetColorTexture(1, 1, 1, 0.18)
  bar.text = Look.Text(bar)
  bar.text:SetPoint("CENTER")
  bar.text:SetShadowColor(0, 0, 0)
  bar.text:SetShadowOffset(1, -1)
  function bar.Set(share, width, color)
    full:SetColorTexture(color[1], color[2], color[3], 0.85)
    full:SetShown(share > 0)
    shine:SetShown(share > 0)
    full:SetWidth(math.max(1, math.min(1, share) * width))
  end
  return bar
end

local function Dashes(card, row, width, height)
  local LONG, GAP, all = 7, 5, {}
  local function Side(length, isWide, far)
    local n = math.floor((length + GAP) / (LONG + GAP))
    for i = 0, n - 1 do
      local dash, at = row:CreateTexture(nil, "BORDER"), i * (length - LONG) / (n - 1)
      dash:SetSize(isWide and LONG or 1, isWide and 1 or LONG)
      dash:SetPoint("TOPLEFT", card, "TOPLEFT", isWide and at or far, isWide and far or -at)
      all[#all + 1] = dash
    end
  end
  Side(width, true, 0)
  Side(width, true, 1 - height)
  Side(height, false, 0)
  Side(height, false, width - 1)
  return all
end

-- a colorful card with some room below it. returns Paint(color, picked, dashed)
function Look.Card(row, gap)
  local back = row:CreateTexture(nil, "BACKGROUND")
  back:SetPoint("TOPLEFT")
  back:SetPoint("BOTTOMRIGHT", 0, gap)
  local glow = row:CreateTexture(nil, "BACKGROUND", nil, 1)
  glow:SetAllPoints(back)
  glow:SetTexture("Interface\\Buttons\\WHITE8X8")
  local edges = {}
  for i, edge in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" },
    { "TOPRIGHT", "BOTTOMRIGHT" } }) do
    edges[i] = row:CreateTexture(nil, "BORDER")
    edges[i]:SetPoint(edge[1], back)
    edges[i]:SetPoint(edge[2], back)
    if i < 3 then edges[i]:SetHeight(1) else edges[i]:SetWidth(1) end
  end
  row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
  local light = row:GetHighlightTexture()
  light:SetAllPoints(back)
  light:SetVertexColor(1, 1, 1, 0.07)
  local dashes
  return function(color, picked, dashed)
    local r, g, b = unpack(color)
    back:SetColorTexture(r * 0.13, g * 0.13, b * 0.13, 0.9)
    glow:SetGradient("HORIZONTAL", CreateColor(r, g, b, picked and 0.5 or 0.2),
      CreateColor(r, g, b, picked and 0.1 or 0))
    for _, edge in ipairs(edges) do
      edge:SetShown(not dashed)
      edge:SetColorTexture(r, g, b, picked and 1 or 0.35)
    end
    if dashed and not dashes then dashes = Dashes(back, row, row:GetWidth(), row:GetHeight() - gap) end
    for _, dash in ipairs(dashes or {}) do
      dash:SetShown(dashed)
      dash:SetColorTexture(r, g, b, picked and 1 or 0.7)
    end
  end
end

-- returns the scroll frame, and a function to call after refilling it
function Look.Scroll(parent)
  if not D then return CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate"), function() end end
  local scroll = CreateFrame("ScrollFrame", nil, parent)
  local bar = D.Scroll(scroll)
  return scroll, function() bar.Update() end
end

function Look.Line(parent)
  if D then return D.Rule(parent) end
  local line = parent:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(1, 0.82, 0, 0.35)
  line:SetHeight(1)
  return line
end

-- scrolls it sideways when it's too wide. returns fit(wide, seen)
local function Sideways(scroll, below)
  local bar = CreateFrame("Slider", nil, scroll:GetParent())
  bar:SetOrientation("HORIZONTAL")
  bar:SetPoint("TOPLEFT", scroll, "BOTTOMLEFT", 0, -below)
  bar:SetPoint("TOPRIGHT", scroll, "BOTTOMRIGHT", 0, -below)
  bar:SetHeight(6)
  bar:SetHitRectInsets(0, 0, -4, -4) -- easier to grab
  local track = bar:CreateTexture(nil, "BACKGROUND")
  track:SetAllPoints()
  track:SetColorTexture(1, 1, 1, 0.08)
  bar:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
  local thumb = bar:GetThumbTexture()
  if D then thumb:SetVertexColor(1, 1, 1, 0.3) else thumb:SetVertexColor(1, 0.82, 0, 0.5) end
  bar:SetScript("OnValueChanged", function(_, x) scroll:SetHorizontalScroll(x) end)
  return function(wide, seen)
    bar:SetShown(wide > seen)
    bar:SetMinMaxValues(0, wide - seen)
    bar:SetValue(0)
    thumb:SetSize(math.max(30, seen * seen / wide), 6)
  end
end

local MONO = "Interface\\AddOns\\SweatyGuildGoals\\Font\\SourceCodePro-Regular.ttf"
-- mono = just to look at, in a font that lines up like a code block. fill that one with edit.Show(text): it's as wide
-- as the first line
function Look.TextBox(parent, width, mono)
  local edit
  if D then
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetPoint("TOPLEFT")
    frame:SetPoint("BOTTOMRIGHT", 0, 10)
    D.Skin(frame, { noBevel = true })
    local scroll, update = Look.Scroll(frame)
    scroll:SetPoint("TOPLEFT", 10, -8)
    scroll:SetPoint("BOTTOMRIGHT", -16, 8)
    edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFont(D.Font(), 13, "")
    scroll:SetScrollChild(edit)
    edit:SetScript("OnTextChanged", function() C_Timer.After(0, update) end)
    scroll:EnableMouse(true)
    edit.around = scroll
  else
    local box = CreateFrame("ScrollFrame", nil, parent, "InputScrollFrameTemplate")
    box:SetPoint("TOPLEFT", 6, -4)
    box:SetPoint("BOTTOMRIGHT", -6, 17)
    if box.CharCount then box.CharCount:Hide() end
    edit = box.EditBox
    edit.around = box
    edit:SetFontObject("GameFontHighlight")
  end
  if mono then
    local file, size = edit:GetFont()
    edit:SetFont(MONO, 12, "")
    if not edit:GetFont() then edit:SetFont(file, size, "") end -- the game finds new files when it starts
    edit:SetSpacing(2)
    edit:SetEnabled(false)
    local ruler, Fit = parent:CreateFontString(nil, nil, "GameFontNormal"), Sideways(edit.around, D and 0 or 7)
    ruler:SetFont(edit:GetFont())
    ruler:Hide()
    function edit.Show(text)
      ruler:SetText(("0"):rep(#text:match("[^\n]*")))
      local wide = math.max(width, ruler:GetUnboundedStringWidth() + 10)
      edit:SetWidth(wide)
      Fit(wide, width)
      edit:SetText(text)
      edit:SetCursorPosition(0)
    end
  end
  edit:SetWidth(width)
  edit:SetMaxLetters(0)
  edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return edit
end

function Look.Cog(parent, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(18, 18)
  b:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
  b:SetPoint("TOPRIGHT", D and -36 or -30, D and -9 or -3)
  b:SetFrameLevel(parent:GetFrameLevel() + 10) -- above the title bar
  b:SetScript("OnClick", onClick)
  Look.Hint(b, "Settings")
end

-- "Original" and "DaylightUI" next to the cog, only if you have it. onPick(true) means DaylightUI
function Look.Switch(parent, onPick)
  if not Look.Daylight() then return end
  local now = D ~= nil
  for i, name in ipairs({ "DaylightUI", "Original" }) do
    local daylight = i == 1
    local b = Look.Choice(parent, name, 84, function() if daylight ~= now then onPick(daylight) end end)
    b:SetHeight(D and 20 or 18)
    b:SetPoint("TOPRIGHT", (D and -62 or -56) - (i - 1) * 88, D and -8 or -3)
    b:SetFrameLevel(parent:GetFrameLevel() + 10)
    Look.Hint(b, daylight and "Looks like your DaylightUI." or "Looks like the game's own windows.")
    Look.Pick(b, daylight == now)
  end
end

local listening = false -- only once, the window gets made again when you switch looks
function Look.Window(name, titleText, width, height)
  local w = CreateFrame("Frame", name, UIParent, not D and "BasicFrameTemplateWithInset" or nil)
  w:SetSize(width, height)
  local title = Look.Text(w, D and "big" or "label")
  title:SetText(titleText)
  local face, size = w:CreateTexture(nil, "OVERLAY"), D and 20 or 16
  face:SetTexture(Look.ICON)
  face:SetSize(size, size)
  face:SetPoint("RIGHT", title, "LEFT", -6, 0)
  if D then
    D.Skin(w, { window = true })
    title:SetPoint("TOPLEFT", 42, -10)
    D.Close(w, function() w:Hide() end):SetPoint("TOPRIGHT", -8, -6)
    if not listening then D.On("StyleChanged", function() ns.Refresh() end, "SweatyGuildGoals") end
    listening = true
  else
    title:SetPoint("TOP", 11, -5)
  end
  return w
end
