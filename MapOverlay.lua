-- Highlights a split-ticket route on the flight map: a line along the way each ticket flies (also
-- through flight masters where the player doesn't land), a numbered ring on every stop and a gold
-- ring on the destination. Drawn on SmartFlight's own frame on top of TaxiFrame, anchored to the
-- map's node buttons; Blizzard's frames are not changed.
-- Loaded before Core.lua, which says what to draw (ns.ShowRouteOnMap / ns.ClearRouteOnMap).
local _, ns = ...

local RING_TEXTURE = "Interface\\TaxiFrame\\UI-Taxi-Icon-Highlight" -- used by the classic TaxiFrame
local STOP_COLOR = { 0.2, 1, 0.4 }
local GOAL_COLOR = { 1, 0.82, 0 }

local overlay
local lines, rings, labels = {}, {}, {}
local segments = {} -- the lines on the map now: { from, to } node buttons

local function EnsureOverlay()
  if overlay or not TaxiFrame then
    return overlay
  end
  overlay = CreateFrame("Frame", nil, TaxiFrame)
  overlay:SetAllPoints(TaxiFrame)
  overlay:SetFrameLevel((TaxiFrame:GetFrameLevel() or 0) + 20)
  return overlay
end

local function Line(i)
  if not lines[i] then
    local l = overlay:CreateLine(nil, "OVERLAY")
    l:SetThickness(4)
    l:SetColorTexture(STOP_COLOR[1], STOP_COLOR[2], STOP_COLOR[3], 0.85)
    lines[i] = l
  end
  return lines[i]
end

local function Ring(i)
  if not rings[i] then
    local r = overlay:CreateTexture(nil, "OVERLAY")
    r:SetTexture(RING_TEXTURE)
    r:SetBlendMode("ADD")
    rings[i] = r
    local t = overlay:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    labels[i] = t
  end
  return rings[i], labels[i]
end

function ns.ClearRouteOnMap()
  segments = {}
  for _, l in pairs(lines) do
    l:Hide()
  end
  for _, r in pairs(rings) do
    r:Hide()
  end
  for _, t in pairs(labels) do
    t:Hide()
  end
end

-- Draws the lines of one ticket.
local function DrawTicket(route, buttonOf)
  local prev
  for _, name in ipairs(route) do
    local b = buttonOf(name)
    if b and prev then
      local l = Line(#segments + 1)
      l:SetStartPoint("CENTER", prev)
      l:SetEndPoint("CENTER", b)
      l:Show()
      segments[#segments + 1] = { prev, b }
    end
    prev = b or prev
  end
end

-- path: node names, start first. buttonOf(name) -> the map's button for that node, or nil
-- (nodes without a button are skipped). nextLabel: shown on the first stop instead of "1" and with
-- a bigger ring (the next ticket of a trip under way). routeOf(from, to) -> the nodes that ticket
-- flies through, from and to included, or nil (a straight line). Returns the number of nodes
-- highlighted.
function ns.ShowRouteOnMap(path, buttonOf, nextLabel, routeOf)
  ns.ClearRouteOnMap()
  if not path or #path < 2 or not EnsureOverlay() then
    return 0
  end
  local shown, from = 0, path[1]
  for i = 2, #path do
    local b = buttonOf(path[i])
    if b then
      DrawTicket(routeOf and routeOf(from, path[i]) or { from, path[i] }, buttonOf)
      local ring, label = Ring(i - 1)
      local color = (i == #path) and GOAL_COLOR or STOP_COLOR
      ring:SetVertexColor(color[1], color[2], color[3], 1)
      local size = (nextLabel and i == 2) and 52 or 36
      ring:SetWidth(size)
      ring:SetHeight(size)
      ring:ClearAllPoints()
      ring:SetPoint("CENTER", b, "CENTER")
      ring:Show()
      if nextLabel and i == 2 then
        label:SetText(nextLabel)
        label:SetTextColor(color[1], color[2], color[3])
        label:ClearAllPoints()
        label:SetPoint("BOTTOM", b, "TOP", 0, 6)
        label:Show()
      elseif i < #path then
        label:SetText(tostring(i - 1))
        label:SetTextColor(color[1], color[2], color[3])
        label:ClearAllPoints()
        label:SetPoint("BOTTOM", b, "TOP", 0, 2)
        label:Show()
      end
      shown = shown + 1
    end
    from = path[i]
  end
  return shown
end

-- The lines drawn now, as { from, to } pairs of node buttons (for placing the tooltip beside them).
function ns.RouteSegments()
  return segments
end
