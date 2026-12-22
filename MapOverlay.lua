-- Highlights split-ticket routes on the flight map: a line along each route, a numbered ring on
-- every stop and a gold ring on the destination. Cheapest is green, fastest blue; where both run
-- along the same stretch, the green line is wider so it shows around the blue one. Drawn on
-- SmartFlight's own frame on top of TaxiFrame, anchored to the map's node buttons; Blizzard's frames are not changed.
-- Loaded before Core.lua, which says what to draw (ns.ShowRouteOnMap / ns.ClearRouteOnMap).
local _, ns = ...

local RING_TEXTURE = "Interface\\TaxiFrame\\UI-Taxi-Icon-Highlight" -- used by the classic TaxiFrame
local COLORS = { cheapest = { 0.2, 1, 0.4 }, fastest = { 0.4, 0.8, 1 } }
local SHARED_COLOR = { 1, 1, 1 } -- a stop on both routes
local GOAL_COLOR = { 1, 0.82, 0 }
local HEX = { cheapest = "|cff33ff66", fastest = "|cff66ccff" }
local WIDTH, SHARED_WIDTH, TOP_WIDTH = 4, 9, 3

local overlay
local lines, topLines, rings, labels = {}, {}, {}, {}

local function EnsureOverlay()
  if overlay or not TaxiFrame then
    return overlay
  end
  overlay = CreateFrame("Frame", nil, TaxiFrame)
  overlay:SetAllPoints(TaxiFrame)
  overlay:SetFrameLevel((TaxiFrame:GetFrameLevel() or 0) + 20)
  return overlay
end

-- The second route's lines are on a higher draw layer, so they stay on top of the first's.
local function Line(pool, i, layer, color, width, from, to)
  if not pool[i] then
    pool[i] = overlay:CreateLine(nil, layer)
  end
  local l = pool[i]
  l:SetThickness(width)
  l:SetColorTexture(color[1], color[2], color[3], 0.85)
  l:SetStartPoint("CENTER", from)
  l:SetEndPoint("CENTER", to)
  l:Show()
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
  for _, pool in ipairs({ lines, topLines, rings, labels }) do
    for _, o in pairs(pool) do
      o:Hide()
    end
  end
end

-- path: node names, start first. buttonOf(name) -> the map's button for that node, or nil
-- (nodes without a button are skipped). nextLabel: shown on the first stop instead of "1" and with
-- a bigger ring (the next ticket of a trip under way). kind: "cheapest" (default, green) or
-- "fastest" (blue). fastPath: a second route to the same destination, drawn in blue beside it.
-- Returns the number of nodes highlighted.
function ns.ShowRouteOnMap(path, buttonOf, nextLabel, kind, fastPath)
  ns.ClearRouteOnMap()
  if not path or #path < 2 or not EnsureOverlay() then
    return 0
  end
  kind = kind or "cheapest"

  local shared = {} -- [from>to] = true for the stretches of the second route
  if fastPath then
    for i = 2, #fastPath do
      shared[fastPath[i - 1] .. ">" .. fastPath[i]] = true
    end
  end

  local order, stops = {}, {} -- stops[name] = { button, goal, numbers = { {kind, n}, ... } }
  local function Draw(route, routeKind, pool, layer, widthOf)
    local prev, used = buttonOf(route[1]), 0
    for i = 2, #route do
      local b = buttonOf(route[i])
      if b then
        if prev then
          used = used + 1
          Line(pool, used, layer, COLORS[routeKind], widthOf(route[i - 1], route[i]), prev, b)
        end
        local stop = stops[route[i]]
        if not stop then
          stop = { button = b, numbers = {} }
          stops[route[i]] = stop
          order[#order + 1] = stop
        end
        if i == #route then
          stop.goal = true
        else
          stop.numbers[#stop.numbers + 1] = { kind = routeKind, n = i - 1 }
        end
      end
      prev = b
    end
  end
  Draw(path, kind, lines, "ARTWORK", function(from, to)
    return shared[from .. ">" .. to] and SHARED_WIDTH or WIDTH
  end)
  if fastPath then
    local first = {}
    for i = 2, #path do
      first[path[i - 1] .. ">" .. path[i]] = true
    end
    Draw(fastPath, "fastest", topLines, "OVERLAY", function(from, to)
      return first[from .. ">" .. to] and TOP_WIDTH or WIDTH
    end)
  end

  for i, stop in ipairs(order) do
    local ring, label = Ring(i)
    local first, second = stop.numbers[1], stop.numbers[2]
    local color = stop.goal and GOAL_COLOR or (second and SHARED_COLOR) or COLORS[first.kind]
    local isNext = nextLabel and stop.button == buttonOf(path[2])
    local size = isNext and 52 or 36
    ring:SetVertexColor(color[1], color[2], color[3], 1)
    ring:SetWidth(size)
    ring:SetHeight(size)
    ring:ClearAllPoints()
    ring:SetPoint("CENTER", stop.button, "CENTER")
    ring:Show()
    local text
    if isNext then
      text = nextLabel
    elseif second and first.n ~= second.n then
      text = HEX[first.kind] .. first.n .. "|r / " .. HEX[second.kind] .. second.n .. "|r"
    elseif not stop.goal then
      text = tostring(first.n)
    end
    if text then
      label:SetText(text)
      label:SetTextColor(color[1], color[2], color[3])
      label:ClearAllPoints()
      label:SetPoint("BOTTOM", stop.button, "TOP", 0, isNext and 6 or 2)
      label:Show()
    end
  end
  return #order
end
