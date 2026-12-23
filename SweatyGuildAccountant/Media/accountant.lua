-- the accountant himself, hard at work. wow can't play gifs, so it's 14 frames on one big
-- texture (4 in a row) and we flip through them
local _, ns = ...
local FRAMES, SECONDS = 14, 0.1
function ns.Accountant(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(48, 36)
  f:SetAlpha(0.8)
  local picture = f:CreateTexture(nil, "ARTWORK")
  picture:SetAllPoints()
  picture:SetTexture("Interface\\AddOns\\SweatyGuildAccountant\\Media\\accountant")
  local frame, left = -1, 0
  local function Step(_, elapsed)
    left = left - elapsed
    if left > 0 then return end
    left, frame = SECONDS, (frame + 1) % FRAMES
    local column, row = frame % 4, math.floor(frame / 4)
    picture:SetTexCoord(column / 4, (column + 1) / 4, row * 96 / 512, (row + 1) * 96 / 512)
  end
  Step(f, 0)
  f:SetScript("OnUpdate", Step)
  return f
end
