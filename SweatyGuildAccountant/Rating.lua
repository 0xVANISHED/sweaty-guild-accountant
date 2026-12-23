-- how much would your raiders miss this item? 1 is not at all, 5 is keep it.
-- the rules are dumb on purpose, and every score tells you why
local _, ns = ...

local C = Enum.ItemClass
-- heaviest armour each class ends up wearing: 1 cloth, 2 leather, 3 mail, 4 plate
local ARMOR = {
  MAGE = 1, PRIEST = 1, WARLOCK = 1, ROGUE = 2, DRUID = 2,
  HUNTER = 3, SHAMAN = 3, WARRIOR = 4, PALADIN = 4,
}

local function BestArmor(class, level)
  local best = ARMOR[class] or 4
  if level < 40 and best >= 3 then best = best - 1 end -- mail and plate come at 40
  return best
end

local roster
ns.On("GUILD_ROSTER_UPDATE", function() roster = nil end)

local function Roster()
  if roster then return roster end
  roster = {}
  for i = 1, GetNumGuildMembers() or 0 do
    local _, _, _, level, _, _, _, _, _, _, class = GetGuildRosterInfo(i)
    if level and class then roster[#roster + 1] = { level = level, class = class } end
  end
  return roster
end

-- members who can wear it now or within five levels and haven't outgrown it
local function CountUsers(minLevel, armorType)
  local cap = GetMaxLevelForPlayerExpansion() or 60
  local n = 0
  for _, m in ipairs(Roster()) do
    local inRange = m.level >= minLevel - 5 and (m.level <= minLevel + 5 or (minLevel >= cap - 5 and m.level >= minLevel))
    if inRange and (not armorType or BestArmor(m.class, math.max(m.level, minLevel)) == armorType) then n = n + 1 end
  end
  return n
end

local function Clamp(n) return math.max(1, math.min(5, n)) end

local function Members(n) return n == 1 and "1 member" or (n .. " members") end

-- returns score, reason and whether it looks like something raids need. raid
-- items score 4 or 5 and belong in a protected tab. nothing else goes over 3.
-- bankQty is how many the bank holds outside the protected tabs
function ns.Rate(link, bankQty)
  local _, _, quality, _, minLevel, _, _, stack, _, _, _, class, sub, _, _, _, reagent = C_Item.GetItemInfo(link)
  if not quality then return nil, "Item is still loading." end
  minLevel = minLevel or 0
  bankQty = bankQty or 1
  local raidLevel = minLevel >= (GetMaxLevelForPlayerExpansion() or 60) - 10
  local score, why

  if quality == 0 then
    return 1, "Grey item."
  elseif class == C.Weapon or class == C.Armor then
    if quality == 1 then return 1, "Plain white gear." end
    if raidLevel and quality >= 4 then return 5, "Epic gear for raiders.", true end
    if raidLevel and quality == 3 then return 4, "Rare gear at raid level.", true end
    local armorType = class == C.Armor and sub >= 1 and sub <= 4 and sub or nil
    local users = CountUsers(minLevel, armorType)
    score = users == 0 and 1 or users <= 3 and 2 or 3
    why = ("Not raid gear. %s near level %d could use it."):format(users == 0 and "Nobody" or Members(users), minLevel)
  elseif class == C.Consumable then
    if sub == 3 then return 5, "Flask, for raids.", true end
    if raidLevel then return 4, "Raid consumable.", true end
    score, why = 2, "Low-level consumable."
  elseif class == C.Gem or class == C.ItemEnhancement then
    if raidLevel or quality >= 3 then return 4, "Improves raid gear.", true end
    score, why = 2, "Low-level gear upgrade."
  elseif class == C.Tradegoods or class == C.Reagent or reagent then
    if quality >= 3 then return 5, "Rare crafting material, often used for raids.", true end
    score, why = quality == 2 and 3 or 2, "Crafting material. Ask your crafters."
  elseif class == C.Recipe then
    score, why = quality >= 3 and 3 or 2, "Recipe. Ask your crafters."
  elseif class == C.Container then
    score, why = 2, "Bag."
  else
    score, why = 1, "No raid use."
  end

  -- plenty in stock makes one more stack less valuable
  stack = stack or 1
  if stack > 1 and bankQty >= stack * 3 then
    score, why = score - 1, why .. (" The bank already has %d."):format(bankQty)
  end
  return Clamp(score), why
end

-- short recommendation from raid use and price
function ns.Advice(raid, worth)
  if raid then return "Reserve" end
  if worth.afterCut and worth.vendor > 0 and worth.afterCut <= worth.vendor then return "Vendor" end
  if not worth.now then return "No price" end
  if worth.usual and worth.now < worth.usual * 0.7 then return "Wait" end
  return "Sell"
end
