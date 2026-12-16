-- Everything that touches the game: events, flight map scan, tooltip, side panel, trip
-- tracking, flight timing and /sf commands.
local addonName, ns = ...

local PREFIX = "|cff00ff00[SmartFlight]|r "

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("TAXIMAP_OPENED")
frame:RegisterEvent("PLAYER_CONTROL_GAINED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")

local currentOrigin = nil -- flight master the open map belongs to
local livePrices = {} -- [dest] = copper, from the open map (only prices above 0)
local reachable = {} -- [dest] = map index of every REACHABLE node on the open map
local nodeNames = {} -- [map index] = node name, from the open map
local hoveredRoutes = {} -- [first stop] = split-ticket route shown in the tooltip (for Trips.lua)
local pendingTicket = nil -- ticket clicked, take-off not seen yet

-- Buying a ticket can fail (not enough money, interrupted), and take-off isn't immediate. Like
-- InFlight, wait until the player is on the taxi before recording anything.
local TAKEOFF_CHECK = 0.5 -- seconds between checks
local TAKEOFF_TIMEOUT = 5 -- give up after this long
-- At PLAYER_CONTROL_GAINED on landing, UnitOnTaxi is still true (seen in game, 1.60.1 build
-- 71427), so the landing is confirmed with checks like the take-off.
local LANDING_CHECK = 0.5
local LANDING_TIMEOUT = 5

local taxiPanel, modeButton, splitCheck, statsLabel, hintLabel, dropButton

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

-- Flight time for this character (Frequent Flier applied), or nil.
local function LegTime(side, from, to)
  local t = ns.GetTime(side, from, to)
  return t and t * ns.SpeedFactor() or nil
end

-------------------------------------------------------------------------------
-- Side panel
-------------------------------------------------------------------------------

local function RefreshTaxiPanel()
  if not taxiPanel or not SmartFlightDB then
    return
  end
  local cfg = SmartFlightDB.settings
  modeButton:SetText(cfg.optimizeFor == "fastest" and "Mode: Fastest" or "Mode: Cheapest")
  splitCheck:SetChecked(cfg.showSplitSuggestions ~= false)
  statsLabel:SetText("Saved: " .. FormatMoney(SmartFlightDB.stats.totalCopperSaved or 0))

  local journey = ns.PendingJourney(time())
  if journey and journey.at == currentOrigin then
    local nextStop = ns.NextStop(journey)
    local text = "Next ticket: |cff00ff00" .. tostring(nextStop) .. "|r"
    if nextStop ~= journey.finalDestination then
      text = text .. "\n|cffaaaaaatoward " .. journey.finalDestination .. "|r"
    end
    hintLabel:SetText(text)
    dropButton:Show()
  else
    hintLabel:SetText("")
    dropButton:Hide()
  end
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

local function EnsureTaxiPanel()
  if taxiPanel then
    RefreshTaxiPanel()
    return
  end
  if not TaxiFrame then
    return
  end

  taxiPanel = ns.CreateBackdropFrame("SmartFlightTaxiPanel", TaxiFrame)
  taxiPanel:SetWidth(165)
  taxiPanel:SetHeight(165)
  taxiPanel:SetPoint("TOPLEFT", TaxiFrame, "TOPRIGHT", 36, -12)

  local title = taxiPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  title:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", 12, -10)
  title:SetText("|cff00ff00SmartFlight|r")

  modeButton = ns.CreateButton(taxiPanel, 140, "", function()
    local cfg = SmartFlightDB.settings
    cfg.optimizeFor = (cfg.optimizeFor == "fastest") and "cheapest" or "fastest"
    ns.RefreshUI()
  end)
  modeButton:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", 12, -26)

  splitCheck = ns.CreateCheck(taxiPanel, "Split tickets", function(checked)
    SmartFlightDB.settings.showSplitSuggestions = checked
    ns.RefreshUI()
  end)
  splitCheck:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", 10, -52)

  hintLabel = taxiPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  hintLabel:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", 12, -78)
  hintLabel:SetJustifyH("LEFT")

  dropButton = ns.CreateButton(taxiPanel, 140, "Not continuing", function()
    ns.DropJourney()
    ns.RefreshUI()
  end)
  dropButton:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", 12, -106)

  statsLabel = taxiPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  statsLabel:SetPoint("BOTTOMLEFT", taxiPanel, "BOTTOMLEFT", 12, 12)
  statsLabel:SetTextColor(0.7, 1, 0.7)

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
-- prices have arrived (seen in game: 0 at TAXIMAP_OPENED, 639 on hover), and no flight is free,
-- so 0 means "not known yet". Returns true if a price was new or changed.
local function ReadLivePrices()
  local changed = false
  for name, i in pairs(reachable) do
    local cost = TaxiNodeCost(i)
    if cost and cost > 0 and livePrices[name] ~= cost then
      livePrices[name] = cost
      changed = true
    end
  end
  return changed
end

local function ScanTaxiMap()
  EnsureTaxiPanel()
  ns.RefreshFrequentFlier()

  currentOrigin = nil
  livePrices = {}
  reachable = {}
  nodeNames = {}
  hoveredRoutes = {}

  local side = ns.PlayerSide()
  for i = 1, NumTaxiNodes() do
    local name = CleanNodeName(TaxiNodeName(i))
    if name then
      nodeNames[i] = name
      SmartFlightCharDB.knownNodes[name] = true
      local nodeType = TaxiNodeGetType(i)
      if nodeType == "CURRENT" then
        currentOrigin = name
      elseif nodeType == "REACHABLE" then
        reachable[name] = i
      end
    end
  end
  ReadLivePrices()

  if not currentOrigin or not side then
    return
  end

  local factor = ns.ObserveDiscount(side, currentOrigin, livePrices)
  Debug(string.format("Map at %s: reputation factor %s, Frequent Flier %s", currentOrigin, tostring(factor),
      tostring(ns.HasFrequentFlier())))

  ArrivedAt(currentOrigin)
end

local function AddDebugLines(side, dest, directPrice, directTime, best, isBetter)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("|cffff55ff[SmartFlight Debug]|r")
  GameTooltip:AddLine(string.format("  %s -> %s (%s)", tostring(currentOrigin), tostring(dest), tostring(side)))
  local _, timeSrc = ns.GetTime(side, currentOrigin, dest)
  GameTooltip:AddLine(string.format("  Direct: %s c (live), %s s (%s)", tostring(directPrice),
      tostring(directTime and math.floor(directTime + 0.5)), tostring(timeSrc)))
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
    local t, tSrc = ns.GetTime(side, a, b)
    GameTooltip:AddLine(string.format("    %s > %s: %s c (%s, discount %s), %s s (%s)", a, b, tostring(price),
        info.source, tostring(info.discount or "-"), tostring(t), tostring(tSrc)))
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
      return LegTime(side, from, to)
    end,
  })
end

local function AddSplitLines(mode, best, saved, timeDiff)
  local stops = {}
  for i = 2, #best.path - 1 do
    stops[#stops + 1] = best.path[i]
  end

  GameTooltip:AddLine(mode == "fastest" and "|cff66ccff[SmartFlight] Faster with split tickets|r" or
                          "|cff33ff66[SmartFlight] Cheaper with split tickets|r")
  GameTooltip:AddLine("  Stop at: |cffffffff" .. table.concat(stops, " > ") .. "|r |cffaaaaaa(buy a new ticket)|r")

  local costLine = "  Cost: |cffffffff" .. FormatMoney(best.totalPrice) .. "|r"
  if best.priceUnknown then
    costLine = "  Cost: |cffaaaaaaunknown|r"
  elseif saved and saved > 0 then
    costLine = costLine .. " |cff33ff66(save " .. FormatMoney(saved) .. ")|r"
  elseif saved and saved < 0 then
    costLine = costLine .. " |cffffaa00(+" .. FormatMoney(-saved) .. ")|r"
  end
  if best.priceEstimated and not best.priceUnknown then
    costLine = costLine .. " |cffaaaaaa(est.)|r"
  end
  GameTooltip:AddLine(costLine)

  if timeDiff then
    local diff = "|cffaaaaaa(same)|r"
    if timeDiff > 0 then
      diff = "|cffffaa00(+" .. FormatTime(timeDiff) .. ")|r"
    elseif timeDiff < 0 then
      diff = "|cff33ff66(-" .. FormatTime(-timeDiff) .. ")|r"
    end
    GameTooltip:AddLine("  Time: |cffffffff" .. FormatTime(best.totalTime) .. "|r " .. diff)
  else
    GameTooltip:AddLine("  Time: |cffaaaaaaunknown|r")
  end
end

local function OnTaxiNodeEnter(button)
  if not button or not button.GetID or not currentOrigin or not SmartFlightDB then
    return
  end
  local index = button:GetID()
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
  local directTime = LegTime(side, currentOrigin, dest)

  local journey = ns.PendingJourney(time())
  if journey and journey.at == currentOrigin and ns.NextStop(journey) == dest then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(dest == journey.finalDestination and
                            "|cff00ff00[SmartFlight] Last ticket of your split trip|r" or
                            ("|cff00ff00[SmartFlight] Next ticket toward " .. journey.finalDestination .. "|r"))
  end

  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("|cffffd100[SmartFlight]|r Direct: " ..
                          (directPrice and ("|cffffffff" .. FormatMoney(directPrice) .. "|r") or
                              "|cffaaaaaaunknown price|r") .. ", " ..
                          (directTime and FormatTime(directTime) or "|cffaaaaaaunknown time|r"))

  local best, isBetter = nil, false
  if cfg.showSplitSuggestions ~= false then
    best = FindBestRoute(side, dest, mode)
    if best and #best.path > 2 then
      if mode == "cheapest" then
        isBetter = directPrice ~= nil and not best.priceUnknown and best.totalPrice < directPrice
      else
        isBetter = directTime ~= nil and not best.timeUnknown and best.totalTime < directTime
      end
    end
  end

  if isBetter then
    local saved = (directPrice and not best.priceUnknown) and (directPrice - best.totalPrice) or nil
    local timeDiff = (directTime and not best.timeUnknown) and (best.totalTime - directTime) or nil
    hoveredRoutes[best.path[2]] = {
      finalDestination = dest,
      path = best.path,
      directPrice = directPrice,
      directTime = directTime,
    }
    AddSplitLines(mode, best, saved, timeDiff)
  end

  if cfg.debugMode then
    AddDebugLines(side, dest, directPrice, directTime, best, isBetter)
  end
  GameTooltip:Show()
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
  local t, source = ns.GetTime(ns.PlayerSide(), ticket.from, ticket.to)
  if t then
    SmartFlightCharDB.flight.expected = t * ns.SpeedFactor()
    SmartFlightCharDB.flight.expectedExact = source == "measured"
  end

  local result = ns.OnTicketBought(ticket.from, ticket.to, ticket.price, time(), ticket.suggestion)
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
  local dest = nodeNames[index]
  if not currentOrigin or not dest then
    return
  end
  ReadLivePrices()
  pendingTicket = { from = currentOrigin, to = dest, price = livePrices[dest], suggestion = hoveredRoutes[dest] }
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

frame:SetScript("OnEvent", function(_, event, arg1)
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
    ScanTaxiMap()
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
    if SmartFlightCharDB and SmartFlightCharDB.flight and not UnitOnTaxi("player") then
      Debug("Dropped the flight time measurement: landed while not watching.")
      local f = SmartFlightCharDB.flight
      SmartFlightCharDB.flight = nil
      ns.InterruptJourney()
      ns.RecordFlight(f.from, f.to, f.price, nil, time(), ns.CharacterName())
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
  elseif cmd == "split" then
    cfg.showSplitSuggestions = cfg.showSplitSuggestions == false
    ns.RefreshUI()
    Print("Split-ticket suggestions: |cffffffff" .. OnOff(cfg.showSplitSuggestions) .. "|r.")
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
              "|cffffff00/sf fastest|r, |cffffff00/sf split|r, |cffffff00/sf debug|r")
  end
end
