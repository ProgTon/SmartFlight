-- Everything that touches the game: events, flight map scan, tooltip, side panel, trip
-- tracking, flight timing and /sf commands.
local addonName, ns = ...

local PREFIX = "|cff00ff00[SmartFlight]|r "

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("TAXIMAP_OPENED")
frame:RegisterEvent("TAXIMAP_CLOSED")
frame:RegisterEvent("PLAYER_CONTROL_GAINED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
frame:RegisterEvent("MODIFIER_STATE_CHANGED")

local currentOrigin = nil -- flight master the open map belongs to
local livePrices = {} -- [dest] = copper, from the open map (loaded prices only, see ReadLivePrices)
local reachable = {} -- [dest] = map index of every REACHABLE node on the open map
local nodeNames = {} -- [map index] = node name, from the open map
local currentIndex = nil -- map index of the flight master the open map belongs to
local guessedRoutes = {} -- ["from>to"] = route or false, see TicketRoute; for the open map
local nodeButtons = {} -- [map index] = the map's button, as passed to the hover hook
-- The split-ticket route on the table: the last one shown in a tooltip on this map. Shown in the
-- side panel and on the map; buying its first ticket starts tracking the trip (Trips.lua).
-- { finalDestination, path, directPrice, directTime, totalPrice, saved, timeDiff, estimated, timeEstimated, mode }
local offer = nil
local pendingTicket = nil -- ticket clicked, take-off not seen yet

-- Buying a ticket can fail (not enough money, interrupted), and take-off isn't immediate. Like
-- InFlight, wait until the player is on the taxi before recording anything.
local TAKEOFF_CHECK = 0.5 -- seconds between checks
local TAKEOFF_TIMEOUT = 5 -- give up after this long
-- At PLAYER_CONTROL_GAINED on landing, UnitOnTaxi is still true (seen in game, 1.60.1 build
-- 71427), so the landing is confirmed with checks like the take-off.
local LANDING_CHECK = 0.5
local LANDING_TIMEOUT = 5
-- Flying on automatically at a stop waits for the onward ticket's price (0 until loaded), so the
-- trip's saving uses what was really paid.
local AUTO_FLY_CHECK = 0.25
local AUTO_FLY_TIMEOUT = 2
local mapOpen = false
local buying = nil -- the latest purchase waiting for its price (a token, see BuyWhenPriced)

local taxiPanel, modeButton, statsLabel, hintLabel, goButton, dropButton
local panelChecks = {} -- the settings checkboxes in the flight map panel, by setting

local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

local function Debug(msg)
  if SmartFlightDB and SmartFlightDB.settings.debugMode then
    DEFAULT_CHAT_FRAME:AddMessage("|cffff55ff[SmartFlight Debug]|r " .. msg)
  end
end

local FormatMoney, FormatTime = ns.FormatMoney, ns.FormatTime

-- The player's name for trip records: "First Last". On Forever, UnitName's second value is the
-- surname (see the kit's findings.md, 2026-12-16), so first names alone can repeat.
function ns.CharacterName()
  local first, surname = UnitName("player")
  if type(surname) == "string" and surname ~= "" then
    return first .. " " .. surname
  end
  return first
end

local function CleanNodeName(rawName)
  if not rawName then
    return nil
  end
  local commaPos = string.find(rawName, ",")
  if commaPos then
    return string.sub(rawName, 1, commaPos - 1)
  end
  return rawName
end

-- The way the game flies a ticket from the open map's flight master, or nil if it doesn't say. A
-- route is a list of flight paths (GetNumRoutes), each between two map indexes (TaxiGetNodeSlot).
local function GameRoute(dest)
  local index = reachable[dest]
  if not index or not GetNumRoutes or not TaxiGetNodeSlot then
    return nil
  end
  local route, at = { currentOrigin }, currentIndex
  for i = 1, GetNumRoutes(index) or 0 do
    local to = TaxiGetNodeSlot(index, i, false)
    if TaxiGetNodeSlot(index, i, true) ~= at or not nodeNames[to] then
      return nil
    end
    route[#route + 1] = nodeNames[to]
    at = to
  end
  return at == index and route or nil
end

local function HopTime(side, from, to)
  return ns.GetTime(side, from, to) or ns.GetTime(side, to, from) -- the way back takes about as long
end

-- The flight masters a ticket flies through, both ends included, and true if the game said so. The
-- game only tells it for tickets from the open map's flight master. For the others it is the fastest
-- way through flight masters the character knows (what the game picks isn't known for sure).
-- nil when unknown.
local function TicketRoute(side, from, to)
  if not side then
    return nil, false
  end
  if from == currentOrigin then
    local route = GameRoute(to)
    if route then
      return route, true
    end
  end
  if ns.GetSegmentPrice(side, from, to) then
    return { from, to }, false
  end
  local key = from .. ">" .. to
  if guessedRoutes[key] == nil then
    local known = SmartFlightCharDB.knownNodes
    local best = ns.FindRoute(from, to, {
      mode = "fastest",
      layover = 0,
      neighbors = function(node)
        return ns.SegmentPrices[side][node]
      end,
      usable = function(node)
        return known[node]
      end,
      legPrice = function() end,
      legTime = function(a, b)
        return HopTime(side, a, b)
      end,
    })
    guessedRoutes[key] = best and best.path or false
  end
  return guessedRoutes[key] or nil, false
end

-- Measured times are shared by all characters, and another one may have flown another way. They are only
-- dropped when they are clearly not from this ticket's route.
local MEASURED_TOLERANCE = 60

-- Flight time for this character (Frequent Flier applied) or nil, and where it came from:
-- "measured", "builtin" or "route" (added up from the flight paths of the ticket's route).
local function LegTime(side, from, to)
  local t, source = ns.GetTime(side, from, to)
  local route, exact = TicketRoute(side, from, to)
  local added
  t, added = ns.TicketTime(route, t, exact, function(a, b)
    return HopTime(side, a, b)
  end, source == "measured" and MEASURED_TOLERANCE or nil)
  source = added and "route" or source
  return t and t * ns.SpeedFactor() or nil, source
end

-------------------------------------------------------------------------------
-- Side panel
-------------------------------------------------------------------------------

-- The map's button for a node, or nil: the one seen by the hover hook, else Blizzard's
-- TaxiButton<index> (seen in game 2026-12-19, build 71542).
local function NodeButton(name)
  local index = (name == currentOrigin) and currentIndex or reachable[name]
  if not index then
    return nil
  end
  return nodeButtons[index] or _G["TaxiButton" .. index]
end

-- The journey waiting for its next ticket at this flight master, or nil.
local function JourneyHere()
  local journey = ns.PendingJourney(time())
  if journey and currentOrigin and journey.at == currentOrigin then
    return journey
  end
  return nil
end

-- What the Go button buys: the next ticket of the trip under way, else the offer's first ticket.
local function GoTarget()
  local journey = JourneyHere()
  if journey then
    return ns.NextStop(journey)
  end
  return offer and offer.path[1] == currentOrigin and offer.path[2] or nil
end

-- "save 99c" plus its share of the direct price or time, as text to put after it.
local function Share(part, whole, sign)
  local percent = ns.Percent(part, whole)
  return percent and (", " .. (sign or "") .. percent) or ""
end

local function OfferText(o)
  local stops = {}
  for i = 2, #o.path - 1 do
    stops[#stops + 1] = o.path[i]
  end
  local text = "Split to |cffffffff" .. o.finalDestination .. "|r\n|cffaaaaaavia " .. table.concat(stops, " > ") .. "|r"
  local parts = {}
  local est = o.estimated and " (est.)" or ""
  local timeEst = o.timeEstimated and " (est.)" or ""
  if o.saved and o.saved > 0 then
    parts[#parts + 1] = "|cff33ff66save " .. FormatMoney(o.saved) .. Share(o.saved, o.directPrice) .. est .. "|r"
  elseif o.saved and o.saved < 0 then
    parts[#parts + 1] = "|cffffaa00+" .. FormatMoney(-o.saved) .. Share(o.saved, o.directPrice, "+") .. est .. "|r"
  end
  if o.timeDiff and o.timeDiff > 0 then
    parts[#parts + 1] = "|cffffaa00+" .. FormatTime(o.timeDiff) .. Share(o.timeDiff, o.directTime, "+") ..
                          timeEst .. "|r"
  elseif o.timeDiff and o.timeDiff < 0 then
    parts[#parts + 1] = "|cff33ff66-" .. FormatTime(-o.timeDiff) .. Share(o.timeDiff, o.directTime, "-") ..
                          timeEst .. "|r"
  end
  if #parts > 0 then
    text = text .. "\n" .. table.concat(parts, ", ")
  end
  return text
end

-- Draws the route the panel is about on the map: the rest of the trip under way, else the offer.
local function RefreshMapRoute()
  if not ns.ShowRouteOnMap then
    return
  end
  if not SmartFlightDB.settings.mapDrawings then
    ns.ClearRouteOnMap()
    return
  end
  local function RouteOf(from, to)
    return (TicketRoute(ns.PlayerSide(), from, to))
  end
  local journey = JourneyHere()
  if journey then
    local route, from = {}, nil
    for i, node in ipairs(journey.path) do
      if node == journey.at then
        from = i
      end
      if from then
        route[#route + 1] = node
      end
    end
    ns.ShowRouteOnMap(route, NodeButton, "Next", RouteOf)
  elseif offer then
    ns.ShowRouteOnMap(offer.path, NodeButton, nil, RouteOf)
  else
    ns.ClearRouteOnMap()
  end
end

local function RefreshTaxiPanel()
  if not taxiPanel or not SmartFlightDB then
    return
  end
  local cfg = SmartFlightDB.settings
  modeButton:SetText(cfg.optimizeFor == "fastest" and "Mode: Fastest" or "Mode: Cheapest")
  local stats = SmartFlightDB.stats
  statsLabel:SetText("Saved: " .. FormatMoney(stats.totalCopperSaved or 0) .. ns.SavedPercent(stats, true))
  panelChecks.autoFly:SetChecked(cfg.autoFly and true or false)
  panelChecks.mapDrawings:SetChecked(cfg.mapDrawings and true or false)
  panelChecks.debugMode:SetChecked(cfg.debugMode and true or false)
  local hasMinimap = ns.HasMinimapButton and ns.HasMinimapButton()
  panelChecks.minimap:SetShown(hasMinimap and true or false)
  if hasMinimap then
    panelChecks.minimap:SetChecked(not cfg.minimap.hide)
  end

  local journey = JourneyHere()
  if journey then
    local nextStop = ns.NextStop(journey)
    local text = "Next ticket: |cff00ff00" .. tostring(nextStop) .. "|r"
    if nextStop ~= journey.finalDestination then
      text = text .. "\n|cffaaaaaatoward " .. journey.finalDestination .. "|r"
    end
    hintLabel:SetText(text)
    dropButton:SetText("Not continuing")
    dropButton:Show()
  elseif offer then
    hintLabel:SetText(OfferText(offer))
    dropButton:SetText("Clear")
    dropButton:Show()
  else
    hintLabel:SetText("|cffaaaaaaHover a destination to look for a cheaper split.|r")
    dropButton:Hide()
  end
  local target = GoTarget()
  if target and reachable[target] then
    goButton:SetText("Go to " .. target)
    goButton:Show()
  else
    goButton:Hide()
  end
  RefreshMapRoute()
end

-- Refreshes everything SmartFlight shows (flight map panel and window).
function ns.RefreshUI()
  RefreshTaxiPanel()
  if ns.RefreshWindow then
    ns.RefreshWindow()
  end
  if ns.RefreshBroker then
    ns.RefreshBroker()
  end
end

-- The Go button's tooltip: what it buys, and whether the trip will fly on by itself at its stops.
local function ShowGoTooltip(button)
  local target = GoTarget()
  if not target then
    return
  end
  local journey = JourneyHere()
  local path = journey and journey.path or (offer and offer.path) or {}
  local final = path[#path]
  -- The stops after the one this ticket goes to.
  local later, after = {}, false
  for i = 1, #path - 1 do
    if after then
      later[#later + 1] = path[i]
    end
    after = after or path[i] == target
  end
  GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
  GameTooltip:AddLine("Fly to " .. target)
  if target ~= final and final then
    GameTooltip:AddLine("Then on to " .. final .. (#later > 0 and (" via " .. table.concat(later, " > ")) or "") ..
        ", a new ticket at each stop.", 1, 1, 1, true)
    GameTooltip:AddLine(" ")
    if SmartFlightDB.settings.autoFly then
      GameTooltip:AddLine("Fly On at stops: on", 0.2, 1, 0.4)
      GameTooltip:AddLine("When you talk to the flight master at a stop, SmartFlight buys the next ticket " ..
          "and you take off.", 1, 1, 1, true)
      GameTooltip:AddLine("To talk to the flight master at a stop without flying on, " ..
          "hold Shift while you talk.", 1, 0.82, 0, true)
    else
      GameTooltip:AddLine("At each stop, talk to the flight master and click Go again.", 1, 1, 1, true)
    end
  end
  GameTooltip:Show()
end

local function EnsureTaxiPanel()
  if taxiPanel then
    RefreshTaxiPanel()
    return
  end
  if not TaxiFrame then
    return
  end

  taxiPanel = ns.CreateBackdropFrame("SmartFlightTaxiPanel", TaxiFrame)
  taxiPanel:SetWidth(190)
  taxiPanel:SetHeight(304)
  taxiPanel:SetPoint("TOPLEFT", TaxiFrame, "TOPRIGHT", 36, -12)

  local title = taxiPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  title:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", 12, -10)
  title:SetText("|cff00ff00SmartFlight|r")

  modeButton = ns.CreateButton(taxiPanel, 140, "", function()
    local cfg = SmartFlightDB.settings
    cfg.optimizeFor = (cfg.optimizeFor == "fastest") and "cheapest" or "fastest"
    offer = nil -- found in the other mode
    ns.RefreshUI()
  end)
  modeButton:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", 12, -26)
  ns.AddSettingTooltip(modeButton, "Cheapest or fastest", "optimizeFor")

  hintLabel = taxiPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  hintLabel:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", 12, -54)
  hintLabel:SetJustifyH("LEFT")
  hintLabel:SetWidth(166)

  -- Buys the ticket like a click on the map; the TakeTaxiNode hook then tracks the trip.
  goButton = ns.CreateButton(taxiPanel, 166, "Go", function()
    local target = GoTarget()
    if target and reachable[target] then
      ns.BuyWhenPriced(currentOrigin, target, not JourneyHere() and offer or nil, 0)
    end
  end)
  goButton:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", 12, -112)
  goButton:SetScript("OnEnter", ShowGoTooltip)
  goButton:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)

  -- "Not continuing" during a trip at its stop; "Clear" for the split on the table.
  dropButton = ns.CreateButton(taxiPanel, 166, "Not continuing", function()
    ns.StopWaitingPurchase()
    if JourneyHere() then
      ns.DropJourney()
    else
      offer = nil
    end
    ns.RefreshUI()
  end)
  dropButton:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", 12, -138)

  -- The same settings as the window's Settings tab; each refreshes both.
  local settingsTitle = taxiPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  settingsTitle:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", 12, -170)
  settingsTitle:SetText("Settings")
  local function Setting(key, label, y, onClick)
    local check = ns.CreateCheck(taxiPanel, label, onClick or function(checked)
      SmartFlightDB.settings[key] = checked
      ns.RefreshUI()
    end)
    check:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", 10, y)
    ns.AddSettingTooltip(check, label, key)
    panelChecks[key] = check
  end
  Setting("autoFly", "Fly On at stops", -184)
  Setting("mapDrawings", "Draw routes on the map", -204)
  Setting("minimap", "Minimap button", -224, function(checked)
    ns.SetMinimapButtonShown(checked)
    ns.RefreshUI()
  end)
  Setting("debugMode", "Debug info", -244)

  statsLabel = taxiPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  statsLabel:SetPoint("BOTTOMLEFT", taxiPanel, "BOTTOMLEFT", 12, 12)
  statsLabel:SetTextColor(0.7, 1, 0.7)
  statsLabel:SetJustifyH("LEFT")
  statsLabel:SetWidth(118) -- left of the More button; a long total wraps

  local moreButton = ns.CreateButton(taxiPanel, 50, "More", function()
    if ns.ToggleWindow then
      ns.ToggleWindow()
    end
  end)
  moreButton:SetPoint("BOTTOMRIGHT", taxiPanel, "BOTTOMRIGHT", -10, 8)

  local logoTex = taxiPanel:CreateTexture(nil, "ARTWORK")
  logoTex:SetWidth(24)
  logoTex:SetHeight(24)
  logoTex:SetPoint("TOPRIGHT", taxiPanel, "TOPRIGHT", -10, -8)
  logoTex:SetTexture("Interface\\AddOns\\SmartFlight\\logo")

  RefreshTaxiPanel()
end

-------------------------------------------------------------------------------
-- Split-ticket trips
-------------------------------------------------------------------------------

-- The player is at flight master `node`: landed there, or opened its map.
local function ArrivedAt(node)
  local result, info = ns.OnArrived(node, time(), ns.CharacterName())
  if result == "arrived" then
    Debug("Split-ticket trip to " .. node .. " done, saved " .. FormatMoney(info.saved) .. ".")
  elseif result == "stop" then
    Debug("At a stop: continuing to " .. info.finalDestination .. "?")
  end
  ns.RefreshUI()
end

-------------------------------------------------------------------------------
-- Flight map
-------------------------------------------------------------------------------

-- Reads the open map's prices. TaxiNodeCost can return 0 right after the map opens, before the
-- prices have arrived (seen in game: 0 at TAXIMAP_OPENED, 639 on hover), so 0 means "not known yet",
-- except on the few flight paths that are free in the game's data (such as Rut'theran Village -
-- Auberdine).
-- Returns true if a price was new or changed.
local function ReadLivePrices()
  local changed = false
  local side = ns.PlayerSide()
  for name, i in pairs(reachable) do
    local cost = TaxiNodeCost(i)
    local known = cost and (cost > 0 or ns.GetSegmentPrice(side, currentOrigin, name) == 0)
    if known and livePrices[name] ~= cost then
      livePrices[name] = cost
      changed = true
    end
  end
  return changed
end

-- Buys the ticket to `target` with TakeTaxiNode, as the Go button and Fly On at stops do, once its
-- price has loaded (0 until then), so the flight log and the trip's saving use the real price. Gives
-- up after AUTO_FLY_TIMEOUT when flying on automatically; the Go button (a click) buys anyway.
-- A newer purchase, any ticket bought on the map, closing the map, and "Not continuing" or "Clear" stop it.
-- The TakeTaxiNode hook then tracks the ticket like a click on the map.
local buyingWithGo = false -- set while a Go or Shift-click (not Fly On at stops) calls TakeTaxiNode
local buyingSplit = nil -- the split a Go or Shift-click chose, set while it calls TakeTaxiNode
local function BuyWhenPriced(origin, target, split, waited, auto, token)
  if not token then
    token = {}
    buying = token
  end
  if buying ~= token or not mapOpen or currentOrigin ~= origin then
    return -- stopped or replaced, map closed or another one opened
  end
  if auto and (GoTarget() ~= target or not SmartFlightDB.settings.autoFly) then
    return -- "Not continuing" clicked, or the setting switched off, while waiting for the price
  end
  local index = reachable[target]
  if not index then
    return
  end
  ReadLivePrices()
  if livePrices[target] or (not auto and waited >= AUTO_FLY_TIMEOUT) then
    if auto then
      Debug("Flying on to " .. target .. " (hold Shift when you talk to the flight master to stay).")
    else
      buyingWithGo, buyingSplit = true, split
    end
    buying = nil
    TakeTaxiNode(index)
    buyingWithGo, buyingSplit = false, nil
  elseif waited < AUTO_FLY_TIMEOUT then
    C_Timer.After(AUTO_FLY_CHECK, function()
      BuyWhenPriced(origin, target, split, waited + AUTO_FLY_CHECK, auto, token)
    end)
  else
    Debug("No price for " .. target .. " yet: not flying on automatically.")
  end
end
ns.BuyWhenPriced = BuyWhenPriced

-- For the "Not continuing" and "Clear" buttons (panel and window): forget a ticket still waiting.
function ns.StopWaitingPurchase()
  buying = nil
end

-- A unit's GUID, or nil if there is none or it's a secret value (restricted in instances/combat).
local function SafeGUID(unit)
  local guid = UnitGUID and UnitGUID(unit)
  if issecretvalue and issecretvalue(guid) then -- first: a secret value may not be compared
    return nil
  end
  return guid
end

local FLY_ON_COLOR = "|cffffd100"

-- The fly-on warning on a flight master's tooltip: at a stop of a split trip that flies on by
-- itself, the stop's flight master (recognised from an earlier visit) gets a line saying so.
-- Called a frame after UPDATE_MOUSEOVER_UNIT, once the game has filled the unit tooltip.
local function AddFlyOnWarning()
  local journey = ns.FlyOnJourney(time())
  if not journey or not GameTooltip:IsShown() then
    return
  end
  local npc = ns.NpcID(SafeGUID("mouseover"))
  if not npc or SmartFlightDB.flightMasters[npc] ~= journey.at then
    return
  end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(FLY_ON_COLOR .. "[SmartFlight]|r Talking to this flight master flies you on to " ..
      tostring(ns.NextStop(journey)) .. ". To talk without flying on, hold Shift while you talk.", 1, 1, 1, true)
  GameTooltip:Show()
end

-- At a stop of a split trip taken with Go or Shift-click: buy the next ticket. A trip started with a
-- plain click on the map may only be a flight to the stop itself, so it never flies on by itself.
local function AutoFly(origin)
  local journey = JourneyHere()
  if journey and journey.autoFly then
    BuyWhenPriced(origin, ns.NextStop(journey), nil, 0, true)
  end
end

local function ScanTaxiMap()
  EnsureTaxiPanel()
  ns.RefreshFrequentFlier()

  currentOrigin, currentIndex = nil, nil
  livePrices = {}
  reachable = {}
  nodeNames = {}
  guessedRoutes = {}
  nodeButtons = {}
  offer = nil

  local side = ns.PlayerSide()
  local known = SmartFlightCharDB.knownNodes
  -- The map also lists flight masters the character hasn't discovered, as "NONE" (Blizzard's
  -- TaxiFrame hides those). Only count the ones a ticket can be bought to from here: the game sells
  -- tickets over several flight paths, so any stop of a split from here is among them, whatever
  -- "UNREACHABLE" and "DISTANT" mean exactly. Forget every listed name first: versions up to 0.9.0
  -- saved them all as known, and one name can be listed twice (Booty Bay, Moonglade).
  for i = 1, NumTaxiNodes() do
    local name = CleanNodeName(TaxiNodeName(i))
    if name then
      known[name] = nil
    end
  end
  for i = 1, NumTaxiNodes() do
    local name = CleanNodeName(TaxiNodeName(i))
    if name then
      nodeNames[i] = name
      local nodeType = TaxiNodeGetType(i)
      if nodeType == "CURRENT" or nodeType == "REACHABLE" then
        known[name] = true
      end
      if nodeType == "CURRENT" then
        currentOrigin, currentIndex = name, i
      elseif nodeType == "REACHABLE" then
        reachable[name] = i
      end
    end
  end
  ReadLivePrices()

  if not currentOrigin or not side then
    return
  end

  -- Remember who this flight master is, to recognise them before their map opens (fly-on warning).
  local npc = ns.NpcID(SafeGUID("npc"))
  if npc then
    SmartFlightDB.flightMasters[npc] = currentOrigin
  end

  local factor = ns.ObserveDiscount(side, currentOrigin, livePrices)
  Debug(string.format("Map at %s: reputation factor %s, Frequent Flier %s", currentOrigin, tostring(factor),
      tostring(ns.HasFrequentFlier())))

  ArrivedAt(currentOrigin)
  if SmartFlightDB.settings.autoFly and JourneyHere() and not (IsShiftKeyDown and IsShiftKeyDown()) then
    local origin = currentOrigin
    C_Timer.After(0, function()
      AutoFly(origin)
    end)
  end
  -- Blizzard may place the map's node buttons after this event: draw the route again next frame.
  C_Timer.After(0, RefreshMapRoute)
end

local function AddDebugLines(side, dest, directPrice, directTime, best, isBetter)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("|cffff55ff[SmartFlight Debug]|r")
  GameTooltip:AddLine(string.format("  %s -> %s (%s)", tostring(currentOrigin), tostring(dest), tostring(side)))
  local _, timeSrc = LegTime(side, currentOrigin, dest)
  local function Via(a, b)
    local route, exact = TicketRoute(side, a, b)
    return (route and table.concat(route, " > ") or "?") .. (exact and " (game)" or " (guess)")
  end
  GameTooltip:AddLine(string.format("  Direct: %s c (live), %s s (%s)", tostring(directPrice),
      tostring(directTime and math.floor(directTime + 0.5)), tostring(timeSrc)))
  GameTooltip:AddLine("  Flies: " .. Via(currentOrigin, dest))
  local rep, repSrc = ns.ReputationFactor(side, currentOrigin)
  GameTooltip:AddLine(string.format("  Discount here: x%s (%s), Frequent Flier: %s", tostring(rep), repSrc,
      ns.HasFrequentFlier() and "yes" or "no"))
  if not best then
    GameTooltip:AddLine("  Best route: none")
    return
  end
  GameTooltip:AddLine("  Best: " .. table.concat(best.path, " > ") .. "  better=" .. tostring(isBetter))
  for i = 1, #best.path - 1 do
    local a, b = best.path[i], best.path[i + 1]
    local price, info = ns.LegPrice(side, a, b, currentOrigin, livePrices)
    local t, tSrc = LegTime(side, a, b)
    GameTooltip:AddLine(string.format("    %s > %s: %s c (%s, discount %s), %s s (%s)", a, b, tostring(price),
        info.source, tostring(info.discount or "-"), tostring(t and math.floor(t + 0.5)), tostring(tSrc)))
    GameTooltip:AddLine("      flies " .. Via(a, b))
  end
end

local function FindBestRoute(side, dest, mode)
  local known = SmartFlightCharDB.knownNodes
  return ns.FindRoute(currentOrigin, dest, {
    mode = mode,
    neighbors = function(node)
      if node == currentOrigin then
        return reachable
      end
      return ns.Destinations(side, node)
    end,
    usable = function(node)
      return known[node]
    end,
    legPrice = function(from, to)
      local price, info = ns.LegPrice(side, from, to, currentOrigin, livePrices)
      return price, info.estimated
    end,
    legTime = function(from, to)
      local t, source = LegTime(side, from, to)
      return t, source == "route"
    end,
  })
end

-- Shift-click on a destination with a split takes the split, as Go does. The game buys the direct
-- ticket as soon as a node is clicked, so while Shift is held over such a node, SmartFlight puts
-- its own button on top of it to take that click.
local shiftLayer -- the button over the node
local splitNode -- the node button under the mouse whose destination has the panel's split

local function HideShiftLayer()
  if shiftLayer then
    shiftLayer:Hide()
  end
end

local function ShowShiftLayer()
  if not splitNode or not offer or offer.finalDestination ~= nodeNames[splitNode:GetID()] then
    return
  end
  if not shiftLayer then
    shiftLayer = CreateFrame("Button", nil, TaxiFrame)
    shiftLayer:SetFrameStrata("FULLSCREEN")
    shiftLayer:SetScript("OnClick", function(self)
      self:Hide()
      local target = offer and offer.path[1] == currentOrigin and offer.path[2]
      if target and reachable[target] then
        ns.BuyWhenPriced(currentOrigin, target, offer, 0)
      end
    end)
    -- The node lost the mouse to this button: show its tooltip again (our hook adds our lines).
    shiftLayer:SetScript("OnEnter", function(self)
      if self.node and TaxiNodeOnButtonEnter then
        TaxiNodeOnButtonEnter(self.node)
      end
    end)
    shiftLayer:SetScript("OnLeave", function(self)
      GameTooltip:Hide()
      self:Hide()
    end)
  end
  shiftLayer.node = splitNode
  shiftLayer:ClearAllPoints()
  shiftLayer:SetAllPoints(splitNode)
  shiftLayer:Show()
end

local function IsOnPath(list, name)
  for _, v in ipairs(list) do
    if v == name then
      return true
    end
  end
  return false
end

local function OnTaxiNodeEnter(button)
  if not button or not button.GetID or not currentOrigin or not SmartFlightDB then
    return
  end
  ns.HideMapTooltipBox()
  local index = button:GetID()
  nodeButtons[index] = button
  splitNode = nil
  if TaxiNodeGetType(index) ~= "REACHABLE" then
    return
  end
  local side = ns.PlayerSide()
  local dest = nodeNames[index] or CleanNodeName(TaxiNodeName(index))
  if not side or not dest then
    return
  end

  local cfg = SmartFlightDB.settings
  local mode = cfg.optimizeFor == "fastest" and "fastest" or "cheapest"
  if ReadLivePrices() then
    ns.ObserveDiscount(side, currentOrigin, livePrices)
  end
  local directPrice = livePrices[dest]
  local directTime, directSource = LegTime(side, currentOrigin, dest)

  -- For ns.AddMapTooltip.
  local info = { directPrice = directPrice, directTime = directTime, directTimeEst = directSource == "route",
    gamePrice = TaxiNodeCost(index) }
  local journey = ns.PendingJourney(time())
  if journey and journey.at == currentOrigin and ns.NextStop(journey) == dest then
    info.trip = dest == journey.finalDestination and "Last ticket of your split trip" or
                    ("Next ticket toward " .. journey.finalDestination)
  end

  local best, isBetter = FindBestRoute(side, dest, mode), false
  if best and #best.path > 2 then
    if mode == "cheapest" then
      isBetter = ns.SplitSaving(directPrice, best) ~= nil
    else
      -- An added-up direct time can be some seconds off, too much to call a split faster.
      isBetter = directTime ~= nil and directSource ~= "route" and not best.timeUnknown and
                     best.totalTime < directTime
    end
  end

  if isBetter then
    local saved = (directPrice and not best.priceUnknown) and (directPrice - best.totalPrice) or nil
    local timeDiff = (directTime and not best.timeUnknown) and (best.totalTime - directTime) or nil
    -- Hovering the offer's first stop (to click it) keeps the offer.
    if not (offer and offer.path[2] == dest) then
      offer = {
        finalDestination = dest,
        path = best.path,
        directPrice = directPrice,
        directTime = directTime,
        totalPrice = best.totalPrice,
        saved = saved,
        timeDiff = timeDiff,
        estimated = best.priceEstimated,
        timeEstimated = best.timeEstimated or directSource == "route",
        mode = mode,
      }
      RefreshTaxiPanel()
    end
    info.split = {
      mode = mode,
      best = best,
      saved = saved,
      timeDiff = timeDiff,
      directPrice = directPrice,
      directTime = directTime,
    }
    if offer and offer.finalDestination == dest then
      info.canTake = true
      splitNode = button
      if IsShiftKeyDown and IsShiftKeyDown() then
        ShowShiftLayer()
      end
    end
  elseif offer and not IsOnPath(offer.path, dest) then
    -- No split to this destination: the panel stops offering the last one, unless this is one of
    -- its own stops (the player may be on the way to click its first stop).
    offer = nil
    RefreshTaxiPanel()
  end

  ns.AddMapTooltip(info)
  if cfg.debugMode then
    AddDebugLines(side, dest, directPrice, directTime, best, isBetter)
  end
  GameTooltip:Show()
  ns.PlaceMapTooltip(button)
end

-- The player is in the air on a ticket bought on this map.
local function OnTakeoff(ticket)
  -- Kept in SavedVariables so a /reload in the air doesn't lose the measurement; time() (not
  -- GetTime) so the clock is still valid after a client restart.
  SmartFlightCharDB.flight = {
    from = ticket.from,
    to = ticket.to,
    price = ticket.price,
    startTime = time(),
    speedFactor = ns.SpeedFactor(),
  }
  -- For the window: a time the player measured gives a countdown, a built-in one "lands around".
  SmartFlightCharDB.flight.expected = ticket.time
  SmartFlightCharDB.flight.expectedExact = ticket.time and ticket.timeSource == "measured"

  local result = ns.OnTicketBought(ticket.from, ticket.to, ticket.price, time(), ticket.suggestion,
      ticket.chosen)
  if (result == "started" or result == "continued") and ticket.withGo then
    SmartFlightCharDB.journey.autoFly = true -- the player chose the split itself: Fly On at stops applies
  end
  if result then
    Debug("Split-ticket trip: " .. result .. " (" .. ticket.from .. " -> " .. ticket.to .. ")")
  end
  ns.RefreshUI()
end

local function WatchTakeoff(ticket, waited)
  if pendingTicket ~= ticket then
    return -- a newer ticket replaced this one
  end
  if UnitOnTaxi("player") then
    pendingTicket = nil
    OnTakeoff(ticket)
  elseif waited >= TAKEOFF_TIMEOUT then
    pendingTicket = nil
    Debug("No take-off after buying " .. ticket.from .. " -> " .. ticket.to .. ": nothing recorded.")
  else
    C_Timer.After(TAKEOFF_CHECK, function()
      WatchTakeoff(ticket, waited + TAKEOFF_CHECK)
    end)
  end
end

local function OnTakeTaxiNode(index)
  buying = nil -- a ticket is bought: one still waiting for its price must not follow it
  local dest = nodeNames[index]
  if not currentOrigin or not dest then
    return
  end
  ReadLivePrices()
  local suggestion = buyingSplit or
                         ((offer and offer.path[1] == currentOrigin and offer.path[2] == dest) and offer or nil)
  if suggestion and not suggestion.directPrice then
    -- The direct price hadn't loaded when the split was found; without it the trip isn't tracked.
    suggestion.directPrice = livePrices[suggestion.finalDestination]
  end
  -- Now, while the map can still say which way the ticket flies.
  local flightTime, timeSource = LegTime(ns.PlayerSide(), currentOrigin, dest)
  pendingTicket = { from = currentOrigin, to = dest, price = livePrices[dest], suggestion = suggestion,
    withGo = buyingWithGo, chosen = buyingSplit ~= nil,
    time = flightTime, timeSource = timeSource }
  WatchTakeoff(pendingTicket, 0)
end

-- Landing: record the measured time and the flight, then check for a split-ticket trip.
local function OnFlightEnded()
  local f = SmartFlightCharDB.flight
  SmartFlightCharDB.flight = nil
  local elapsed = time() - f.startTime
  if f.interrupted then
    -- Logged out in the air: elapsed includes the time offline.
    ns.RecordFlight(f.from, f.to, f.price, nil, time(), ns.CharacterName())
    Debug(string.format("Landed at %s after logging in mid-flight: time not recorded.", f.to))
    ArrivedAt(f.to)
    return
  end
  ns.RecordFlight(f.from, f.to, f.price, elapsed, time(), ns.CharacterName())
  local stored, reason = ns.RecordTime(ns.PlayerSide(), f.from, f.to, elapsed, f.speedFactor)
  if stored then
    Debug(string.format("Recorded %s -> %s: %ds (stored %ds without boosts)", f.from, f.to, math.floor(elapsed),
        stored))
  else
    Debug(string.format("Ignored time %s -> %s: %ds (%s)", f.from, f.to, math.floor(elapsed), tostring(reason)))
  end
  ArrivedAt(f.to)
end

local function WatchLanding(waited)
  if not SmartFlightCharDB.flight then
    return -- already handled (e.g. a second PLAYER_CONTROL_GAINED)
  end
  if not UnitOnTaxi("player") then
    OnFlightEnded()
  elseif waited < LANDING_TIMEOUT then
    C_Timer.After(LANDING_CHECK, function()
      WatchLanding(waited + LANDING_CHECK)
    end)
  end
end

-------------------------------------------------------------------------------
-- Events and hooks
-------------------------------------------------------------------------------

frame:SetScript("OnEvent", function(_, event, arg1, arg2)
  if event == "ADDON_LOADED" and arg1 == addonName then
    local migrated = ns.InitDB()
    if ns.InitBroker then
      ns.InitBroker()
    end
    if TaxiNodeOnButtonEnter then
      hooksecurefunc("TaxiNodeOnButtonEnter", OnTaxiNodeEnter)
    end
    hooksecurefunc("TakeTaxiNode", OnTakeTaxiNode)
    if migrated > 0 then
      Print("Kept " .. migrated .. " measured flight times from the previous version.")
    end
  elseif event == "TAXIMAP_OPENED" then
    mapOpen = true
    ScanTaxiMap()
  elseif event == "TAXIMAP_CLOSED" then
    mapOpen = false
    buying = nil
    offer = nil
    splitNode = nil
    HideShiftLayer()
    if ns.ClearRouteOnMap then
      ns.ClearRouteOnMap()
    end
  elseif event == "MODIFIER_STATE_CHANGED" then
    if arg1 == "LSHIFT" or arg1 == "RSHIFT" then
      if arg2 == 1 and mapOpen and splitNode and splitNode.IsMouseOver and splitNode:IsMouseOver() then
        ShowShiftLayer()
      elseif arg2 == 0 then
        HideShiftLayer()
      end
    end
  elseif event == "UPDATE_MOUSEOVER_UNIT" then
    if SmartFlightDB and ns.FlyOnJourney(time()) then
      C_Timer.After(0, AddFlyOnWarning)
    end
  elseif event == "PLAYER_CONTROL_GAINED" then
    if SmartFlightCharDB and SmartFlightCharDB.flight then
      WatchLanding(0)
    end
  elseif event == "PLAYER_ENTERING_WORLD" then
    local isInitialLogin = arg1
    if isInitialLogin and SmartFlightCharDB and SmartFlightCharDB.flight and UnitOnTaxi("player") then
      -- Logged in mid-air (a /reload keeps the measurement; a logout doesn't).
      SmartFlightCharDB.flight.interrupted = true
      ns.InterruptJourney()
    end
    -- Landed during a loading screen or while logged out: the time can't be trusted.
    local missed = SmartFlightCharDB and not UnitOnTaxi("player")
    if missed and SmartFlightCharDB.flight then
      Debug("Dropped the flight time measurement: landed while not watching.")
      local f = SmartFlightCharDB.flight
      SmartFlightCharDB.flight = nil
      ns.InterruptJourney()
      ns.RecordFlight(f.from, f.to, f.price, nil, time(), ns.CharacterName())
    end
    -- Also without a stored flight: 0.9.0 dropped it but left its trip "in the air".
    if missed then
      ns.LandingMissed(time())
      ns.RefreshUI()
    end
  end
end)

-------------------------------------------------------------------------------
-- Slash commands
-------------------------------------------------------------------------------

local function OnOff(v)
  return v and "ON" or "OFF"
end

SLASH_SMARTFLIGHT1 = "/sf"
SLASH_SMARTFLIGHT2 = "/smartflight"
SlashCmdList["SMARTFLIGHT"] = function(msg)
  local cmd = string.lower(strtrim(msg or ""))
  local cfg = SmartFlightDB.settings

  if cmd == "" then
    ns.ToggleWindow()
  elseif cmd == "cheapest" or cmd == "fastest" then
    cfg.optimizeFor = cmd
    ns.RefreshUI()
    Print("Mode: |cffffffff" .. cmd .. "|r.")
  elseif cmd == "debug" then
    cfg.debugMode = not cfg.debugMode
    ns.RefreshUI()
    Print("Debug: |cffffffff" .. OnOff(cfg.debugMode) .. "|r.")
    local side = ns.PlayerSide()
    local times, prices = ns.CountSaved(side)
    Debug(string.format("%s: %d measured times, %d seen prices, Frequent Flier %s", tostring(side), times, prices,
        tostring(ns.RefreshFrequentFlier())))
  else
    Print("|cffffff00/sf|r opens the SmartFlight window. Shortcuts: |cffffff00/sf cheapest|r, " ..
              "|cffffff00/sf fastest|r, |cffffff00/sf debug|r")
  end
end
