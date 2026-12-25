-- SmartFlight's part of a destination's tooltip on the flight map: the text, the box drawn
-- around it with the title set into its top edge, and its place beside the drawn route. The box is
-- SmartFlight's own frame on top of GameTooltip, anchored to the tooltip's lines; the game's lines
-- and border are not changed.
-- Loaded before Core.lua, which works out what to say (ns.AddMapTooltip, ns.PlaceMapTooltip,
-- ns.HideMapTooltipBox).
local _, ns = ...

local WHITE, GREY, GREEN, ORANGE, BLUE = "|cffffffff", "|cffaaaaaa", "|cff33ff66", "|cffffaa00", "|cff66ccff"
local GOLD = "|cffffd100"
local EST = GREY .. " (est.)|r"
local TITLE_INDENT = "   " -- room for the piece of the top edge left of the title
local INDENT = "  " -- keeps the text off the box's sides
local BOX_COLOR = { 0.6, 0.51, 0.3 }
local BOX_OUT = 3 -- how far the box's sides are outside the tooltip's text
local TOOLTIP_PADDING = 10 -- from the tooltip's edge to its text
local STUB = 6 -- length of the top edge left of the title
local COIN_SIZE = 12

local box

-------------------------------------------------------------------------------
-- The box
-------------------------------------------------------------------------------

function ns.HideMapTooltipBox()
  if box then
    box:Hide()
  end
end

local function EnsureBox()
  if box then
    return box
  end
  box = CreateFrame("Frame", nil, GameTooltip)
  local function Edge()
    local t = box:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(BOX_COLOR[1], BOX_COLOR[2], BOX_COLOR[3], 1)
    return t
  end
  local left, right, bottom, stub = Edge(), Edge(), Edge(), Edge()
  left:SetPoint("TOPLEFT")
  left:SetPoint("BOTTOMLEFT")
  right:SetPoint("TOPRIGHT")
  right:SetPoint("BOTTOMRIGHT")
  bottom:SetPoint("BOTTOMLEFT")
  bottom:SetPoint("BOTTOMRIGHT")
  stub:SetPoint("TOPLEFT")
  stub:SetWidth(STUB)
  box.top = Edge() -- from the title's end to the right side
  box.vertical, box.horizontal = { left, right }, { bottom, stub, box.top }
  -- The tooltip is shared with the rest of the game: never leave the box on someone else's.
  GameTooltip:HookScript("OnTooltipCleared", ns.HideMapTooltipBox)
  GameTooltip:HookScript("OnHide", ns.HideMapTooltipBox)
  return box
end

-- One unit, but never under one screen pixel: at a small UI scale an edge could vanish. Set each
-- time, since the scale can change.
local function SetThickness()
  local size = 1
  if PixelUtil and PixelUtil.GetNearestPixelSize then
    size = PixelUtil.GetNearestPixelSize(1, box:GetEffectiveScale(), 1)
  end
  for _, t in ipairs(box.vertical) do
    t:SetWidth(size)
  end
  for _, t in ipairs(box.horizontal) do
    t:SetHeight(size)
  end
end

-- Draws the box from the title's line to the last line. Without the lines' font strings or a
-- readable title width, the text simply shows without a box.
local function ShowBox(titleLine, lastLine)
  if not GameTooltip.GetLeftLine then
    return
  end
  local title, last = GameTooltip:GetLeftLine(titleLine), GameTooltip:GetLeftLine(lastLine)
  local width = title and last and title:GetStringWidth()
  if not width or (issecretvalue and issecretvalue(width)) then
    return
  end
  EnsureBox()
  SetThickness()
  box:ClearAllPoints()
  box:SetPoint("TOPLEFT", title, "LEFT", -BOX_OUT, 0) -- LEFT: halfway down the title
  box:SetPoint("BOTTOMLEFT", last, "BOTTOMLEFT", -BOX_OUT, -5)
  box:SetPoint("RIGHT", GameTooltip, "RIGHT", BOX_OUT - TOOLTIP_PADDING, 0)
  box.top:ClearAllPoints()
  box.top:SetPoint("TOPLEFT", box, "TOPLEFT", BOX_OUT + width + 4, 0)
  box.top:SetPoint("TOPRIGHT")
  box:Show()
end

-------------------------------------------------------------------------------
-- The text
-------------------------------------------------------------------------------

-- An amount with coin icons, like the game's own price line.
local function Coins(copper)
  copper = math.floor(copper + 0.5)
  if C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then
    return C_CurrencyInfo.GetCoinTextureString(copper, COIN_SIZE)
  end
  return ns.FormatMoney(copper)
end

local function Line(text)
  GameTooltip:AddLine(INDENT .. text .. INDENT)
end

local function DoubleLine(left, right)
  GameTooltip:AddDoubleLine(INDENT .. left, right .. INDENT)
end

-- "99c (15%) cheaper": how a split differs from the direct flight. diff is split minus direct.
local function Difference(diff, direct, format, less, more, same)
  if not diff then
    return ""
  end
  -- Frequent Flier and discounts give fractions: under half a second or copper is no difference.
  diff = math.floor(diff + 0.5)
  if diff == 0 then
    return GREY .. same .. "|r"
  end
  local percent = ns.Percent(diff, direct)
  return (diff < 0 and GREEN or ORANGE) .. format(math.abs(diff)) ..
      (percent and " (" .. percent .. ")" or "") .. " " .. (diff < 0 and less or more) .. "|r"
end

local function AddSplit(split)
  local best, stops = split.best, {}
  for i = 2, #split.best.path - 1 do
    stops[#stops + 1] = GOLD .. best.path[i] .. "|r"
  end
  local fastest = split.mode == "fastest"
  GameTooltip:AddLine(" ")
  Line((fastest and BLUE .. "Faster" or GREEN .. "Cheaper") .. " with " ..
      (#stops == 1 and "a stop" or #stops .. " stops") .. "|r")
  Line(WHITE .. (#stops == 1 and "Buy a new ticket at " or "Buy new tickets at ") .. "|r" ..
      table.concat(stops, WHITE .. ", then |r"))

  local price = GREY .. "unknown price|r"
  if not best.priceUnknown then
    price = WHITE .. Coins(best.totalPrice) .. "|r" .. (best.priceEstimated and EST or "")
  end
  local priceDiff = Difference(split.saved and -split.saved, split.directPrice, Coins, "cheaper", "more", "same price")
  local time = GREY .. "unknown time|r"
  if split.timeDiff then
    time = WHITE .. ns.FormatTime(best.totalTime) .. "|r" .. (best.timeEstimated and EST or "")
  end
  local timeDiff = Difference(split.timeDiff, split.directTime, ns.FormatTime, "faster", "longer", "same time")
  -- What the mode is about comes first.
  if fastest then
    DoubleLine(time, timeDiff)
    DoubleLine(price, priceDiff)
  else
    DoubleLine(price, priceDiff)
    DoubleLine(time, timeDiff)
  end
end

-- Adds SmartFlight's lines and the box. info:
--   trip         a line about the split trip under way, or nil
--   directPrice, directTime   nil when unknown
--   directTimeEst   the direct time was added up from its flight paths
--   gamePrice    the price in the game's own line above ours
--   split        { mode, best (from FindRoute), saved, timeDiff, directPrice, directTime }, or nil
--   canTake      Shift-click takes the split
function ns.AddMapTooltip(info)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(TITLE_INDENT .. GOLD .. "SmartFlight|r")
  local titleLine = GameTooltip:NumLines()
  if info.trip then
    Line("|cff00ff00" .. info.trip .. "|r")
  end
  -- The game shows the direct price itself; only say it when its line has none (yet).
  local direct = GREY .. "unknown time|r"
  if info.directTime then
    direct = WHITE .. ns.FormatTime(info.directTime) .. "|r" .. (info.directTimeEst and EST or "")
  end
  if not info.directPrice then
    direct = GREY .. "unknown price|r" .. WHITE .. ", |r" .. direct
  elseif info.directPrice == 0 or info.directPrice ~= info.gamePrice then
    direct = WHITE .. Coins(info.directPrice) .. ", |r" .. direct
  end
  DoubleLine(WHITE .. "Direct flight|r", direct)
  if info.split then
    AddSplit(info.split)
    if info.canTake then
      GameTooltip:AddLine(" ")
      Line(GREY .. "Shift-click to take this route|r")
    end
  end
  ShowBox(titleLine, GameTooltip:NumLines())
end

-------------------------------------------------------------------------------
-- The place
-------------------------------------------------------------------------------

-- Where the tooltip can go, seen from the node: { its corner, the node's corner, x and y direction }.
-- The first is where the game puts it.
local PLACES = {
  { "BOTTOMLEFT", "TOPRIGHT", 1, 1 },
  { "TOPLEFT", "BOTTOMRIGHT", 1, -1 },
  { "BOTTOMRIGHT", "TOPLEFT", -1, 1 },
  { "TOPRIGHT", "BOTTOMLEFT", -1, -1 },
}
local ROUTE_MARGIN = 10 -- kept free around the route
local ROUTE_STEP = 8 -- distance between the points of a line that are looked at
local STOP_WEIGHT = 5 -- a covered stop counts as this many covered points

local function Readable(...)
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if v == nil or (issecretvalue and issecretvalue(v)) then
      return false
    end
  end
  return select("#", ...) > 0
end

-- The drawn route as points in GetScaledRect's units: { x, y, weight }, or nil if there is none.
local function RoutePoints()
  local points = {}
  for _, segment in ipairs(ns.RouteSegments()) do
    local l1, b1, w1, h1 = segment[1]:GetScaledRect()
    local l2, b2, w2, h2 = segment[2]:GetScaledRect()
    if not Readable(l1, b1, w1, h1, l2, b2, w2, h2) then
      return nil
    end
    local x1, y1, x2, y2 = l1 + w1 / 2, b1 + h1 / 2, l2 + w2 / 2, b2 + h2 / 2
    local steps = math.max(1, math.floor(math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) / ROUTE_STEP))
    for i = 0, steps do
      points[#points + 1] = { x1 + (x2 - x1) * i / steps, y1 + (y2 - y1) * i / steps,
        (i == 0 or i == steps) and STOP_WEIGHT or 1 }
    end
  end
  return #points > 0 and points or nil
end

-- Moves the tooltip to the side of the node where it covers the least of the drawn route. It stays
-- where the game put it when no other side is better, and when there is no route on the map.
-- Call it after GameTooltip:Show(), when the tooltip has its size.
function ns.PlaceMapTooltip(node)
  local points = node.GetScaledRect and GameTooltip.SetAnchorType and RoutePoints()
  if not points then
    return
  end
  local left, bottom, nodeWidth, nodeHeight = node:GetScaledRect()
  local _, _, width, height = GameTooltip:GetScaledRect()
  local screenLeft, screenBottom, screenWidth, screenHeight = UIParent:GetScaledRect()
  if not Readable(left, bottom, nodeWidth, nodeHeight, width, height, screenLeft, screenBottom, screenWidth,
      screenHeight) then
    return
  end
  local best, bestCovered
  for _, place in ipairs(PLACES) do
    local x = place[3] > 0 and left + nodeWidth or left - width
    local y = place[4] > 0 and bottom + nodeHeight or bottom - height
    -- The game pushes a tooltip back onto the screen.
    x = math.max(screenLeft, math.min(x, screenLeft + screenWidth - width))
    y = math.max(screenBottom, math.min(y, screenBottom + screenHeight - height))
    local covered = 0
    for _, p in ipairs(points) do
      if p[1] > x - ROUTE_MARGIN and p[1] < x + width + ROUTE_MARGIN and p[2] > y - ROUTE_MARGIN and
          p[2] < y + height + ROUTE_MARGIN then
        covered = covered + p[3]
      end
    end
    if not best or covered < bestCovered then
      best, bestCovered = place, covered
    end
  end
  if best ~= PLACES[1] then
    GameTooltip:SetAnchorType("ANCHOR_NONE") -- else the game may put it back at its own place
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint(best[1], node, best[2])
  end
end
