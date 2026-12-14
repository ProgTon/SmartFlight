-- Everything that touches the game: events, flight map scan, tooltip, side panel, trip
-- tracking, flight timing and /sf commands.
local addonName, ns = ...

local PREFIX = "|cff00ff00[SmartFlight]|r "

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("TAXIMAP_OPENED")
frame:RegisterEvent("PLAYER_CONTROL_LOST")
frame:RegisterEvent("PLAYER_CONTROL_GAINED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")

local currentOrigin = nil -- flight master the open map belongs to
local livePrices = {} -- [dest] = copper, from the open map
local nodeNames = {} -- [map index] = node name, from the open map
local hoveredRoutes = {} -- [first stop] = split-ticket route shown in the tooltip

local taxiPanel, modeButton, splitCheck, statsLabel

local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

local function Debug(msg)
  if SmartFlightDB and SmartFlightDB.settings.debugMode then
    DEFAULT_CHAT_FRAME:AddMessage("|cffff55ff[SmartFlight Debug]|r " .. msg)
  end
end

local function FormatMoney(copper)
  copper = math.floor(copper + 0.5)
  local gold = math.floor(copper / 10000)
  local silver = math.floor((copper % 10000) / 100)
  local str = ""
  if gold > 0 then
    str = str .. gold .. "g "
  end
  if silver > 0 or gold > 0 then
    str = str .. silver .. "s "
  end
  return str .. (copper % 100) .. "c"
end

local function FormatTime(sec)
  if not sec or sec <= 0 then
    return "unknown"
  end
  sec = math.floor(sec + 0.5)
  local m, s = math.floor(sec / 60), sec % 60
  if m > 0 then
    return m .. "m " .. s .. "s"
  end
  return s .. "s"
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
end

local function EnsureTaxiPanel()
  if taxiPanel then
    RefreshTaxiPanel()
    return
  end
  if not TaxiFrame then
    return
  end

  -- BackdropTemplate isn't in the ForeverAPI reference; use it only if the client has it.
  local template = BackdropTemplateMixin and "BackdropTemplate" or nil
  taxiPanel = CreateFrame("Frame", "SmartFlightTaxiPanel", TaxiFrame, template)
  taxiPanel:SetWidth(165)
  taxiPanel:SetHeight(110)
  taxiPanel:SetPoint("TOPLEFT", TaxiFrame, "TOPRIGHT", 36, -12)
  if taxiPanel.SetBackdrop then
    taxiPanel:SetBackdrop({
      bgFile = "Interface/Tooltips/UI-Tooltip-Background",
      edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
      tile = true,
      tileSize = 16,
      edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    taxiPanel:SetBackdropColor(0.05, 0.05, 0.08, 0.92)
    taxiPanel:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
  end

  local title = taxiPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  title:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", 12, -10)
  title:SetText("|cff00ff00SmartFlight|r")

  modeButton = CreateFrame("Button", nil, taxiPanel, "UIPanelButtonTemplate")
  modeButton:SetWidth(140)
  modeButton:SetHeight(22)
  modeButton:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", 12, -26)
  modeButton:SetScript("OnClick", function()
    local cfg = SmartFlightDB.settings
    cfg.optimizeFor = (cfg.optimizeFor == "fastest") and "cheapest" or "fastest"
    RefreshTaxiPanel()
  end)

  splitCheck = CreateFrame("CheckButton", nil, taxiPanel, "UICheckButtonTemplate")
  splitCheck:SetWidth(20)
  splitCheck:SetHeight(20)
  splitCheck:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", 10, -54)
  local splitText = splitCheck:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  splitText:SetPoint("LEFT", splitCheck, "RIGHT", 4, 0)
  splitText:SetText("Split tickets")
  splitCheck:SetScript("OnClick", function(self)
    SmartFlightDB.settings.showSplitSuggestions = self:GetChecked() and true or false
    RefreshTaxiPanel()
  end)

  statsLabel = taxiPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  statsLabel:SetPoint("BOTTOMLEFT", taxiPanel, "BOTTOMLEFT", 12, 10)
  statsLabel:SetTextColor(0.7, 1, 0.7)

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

-- Called on arrival at the trip's final destination: counts the savings once.
local function FinishTrip(trip)
  local stats = SmartFlightDB.stats
  if (trip.savedCopper or 0) > 0 then
    stats.totalCopperSaved = stats.totalCopperSaved + trip.savedCopper
  end
  local timeDiff = trip.timeDiff or 0
  if timeDiff < 0 then
    stats.totalTimeSaved = stats.totalTimeSaved - timeDiff
  elseif timeDiff > 0 then
    stats.totalExtraTime = stats.totalExtraTime + timeDiff
  end
  stats.tripsCount = stats.tripsCount + 1
  SmartFlightCharDB.activeTrip = nil
  RefreshTaxiPanel()

  local msg = "Arrived at |cffffffff" .. trip.finalDestination .. "|r."
  if (trip.savedCopper or 0) > 0 then
    msg = msg .. " Split tickets saved you about " .. FormatMoney(trip.savedCopper) .. "."
  end
  Print(msg)
end

-- The player is at flight master `node` (landed there or opened its map).
local function AdvanceTrip(node)
  local trip = SmartFlightCharDB.activeTrip
  if not trip or not node then
    return
  end
  if node == trip.finalDestination then
    FinishTrip(trip)
    return
  end
  for i = 1, #trip.path - 1 do
    if trip.path[i] == node then
      if trip.nextHop ~= trip.path[i + 1] then
        trip.nextHop = trip.path[i + 1]
        Print("At |cffffffff" .. node .. "|r. Next ticket toward |cffffffff" .. trip.finalDestination ..
                  "|r: |cff00ff00" .. trip.nextHop .. "|r.")
      end
      return
    end
  end
end

-------------------------------------------------------------------------------
-- Flight map
-------------------------------------------------------------------------------

local function ScanTaxiMap()
  EnsureTaxiPanel()
  ns.RefreshFrequentFlier()

  currentOrigin = nil
  livePrices = {}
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
        local cost = TaxiNodeCost(i)
        if cost and cost >= 0 then
          livePrices[name] = cost
        end
      end
    end
  end

  if not currentOrigin or not side then
    return
  end

  local factor = ns.ObserveDiscount(side, currentOrigin, livePrices)
  Debug(string.format("Map at %s: reputation factor %s, Frequent Flier %s", currentOrigin, tostring(factor),
      tostring(ns.HasFrequentFlier())))

  AdvanceTrip(currentOrigin)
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
        return livePrices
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
  local directPrice = livePrices[dest] or TaxiNodeCost(index)
  local directTime = LegTime(side, currentOrigin, dest)

  local trip = SmartFlightCharDB.activeTrip
  if trip and trip.nextHop == dest then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("|cff00ff00[SmartFlight] Next stop toward " .. trip.finalDestination .. "|r")
  end

  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("|cffffd100[SmartFlight]|r Direct: |cffffffff" .. FormatMoney(directPrice or 0) .. "|r, " ..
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
      nextHop = best.path[2],
      savedCopper = (saved and saved > 0) and saved or 0,
      timeDiff = timeDiff or 0,
    }
    AddSplitLines(mode, best, saved, timeDiff)
  end

  if cfg.debugMode then
    AddDebugLines(side, dest, directPrice, directTime, best, isBetter)
  end
  GameTooltip:Show()
end

local function OnTakeTaxiNode(index)
  local dest = nodeNames[index]
  if not currentOrigin or not dest then
    return
  end
  -- Kept in SavedVariables so a /reload in the air doesn't lose the measurement; time() (not
  -- GetTime) so the clock is still valid after a client restart.
  SmartFlightCharDB.flight = { from = currentOrigin, to = dest, startTime = time(), speedFactor = ns.SpeedFactor() }

  local route = hoveredRoutes[dest]
  if route then
    SmartFlightCharDB.activeTrip = route
    Print("Split-ticket trip to |cffffffff" .. route.finalDestination .. "|r started. Buy a new ticket at |cffffffff" ..
              dest .. "|r.")
  end
end

-- Landing: record the measured time, then move the trip on.
local function OnFlightEnded()
  local f = SmartFlightCharDB.flight
  SmartFlightCharDB.flight = nil
  local elapsed = time() - f.startTime
  local stored, reason = ns.RecordTime(ns.PlayerSide(), f.from, f.to, elapsed, f.speedFactor)
  if stored then
    Debug(string.format("Recorded %s -> %s: %ds (stored %ds without boosts)", f.from, f.to, math.floor(elapsed),
        stored))
  else
    Debug(string.format("Ignored time %s -> %s: %ds (%s)", f.from, f.to, math.floor(elapsed), tostring(reason)))
  end
  AdvanceTrip(f.to)
end

-------------------------------------------------------------------------------
-- Events and hooks
-------------------------------------------------------------------------------

frame:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" and arg1 == addonName then
    local migrated = ns.InitDB()
    if TaxiNodeOnButtonEnter then
      hooksecurefunc("TaxiNodeOnButtonEnter", OnTaxiNodeEnter)
    end
    hooksecurefunc("TakeTaxiNode", OnTakeTaxiNode)
    if migrated > 0 then
      Print("Kept " .. migrated .. " measured flight times from the previous version.")
    end
  elseif event == "TAXIMAP_OPENED" then
    ScanTaxiMap()
  elseif event == "PLAYER_CONTROL_LOST" then
    -- The flight starts when the player loses control; more exact than the click.
    local f = SmartFlightCharDB and SmartFlightCharDB.flight
    if f and time() - f.startTime < 10 then
      f.startTime = time()
    end
  elseif event == "PLAYER_CONTROL_GAINED" then
    if SmartFlightCharDB and SmartFlightCharDB.flight and not UnitOnTaxi("player") then
      OnFlightEnded()
    end
  elseif event == "PLAYER_ENTERING_WORLD" then
    -- Landed during a loading screen or while logged out: the time can't be trusted.
    if SmartFlightCharDB and SmartFlightCharDB.flight and not UnitOnTaxi("player") then
      Debug("Dropped the flight time measurement: landed while not watching.")
      SmartFlightCharDB.flight = nil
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
  local cmd = string.lower(msg or "")
  local cfg = SmartFlightDB.settings

  if cmd == "cancel" then
    SmartFlightCharDB.activeTrip = nil
    Print("Split-ticket trip cleared.")
  elseif cmd == "cheapest" or cmd == "fastest" then
    cfg.optimizeFor = cmd
    RefreshTaxiPanel()
    Print("Mode: |cffffffff" .. cmd .. "|r.")
  elseif cmd == "split" then
    cfg.showSplitSuggestions = cfg.showSplitSuggestions == false
    RefreshTaxiPanel()
    Print("Split-ticket suggestions: |cffffffff" .. OnOff(cfg.showSplitSuggestions) .. "|r.")
  elseif cmd == "debug" then
    cfg.debugMode = not cfg.debugMode
    Print("Debug: |cffffffff" .. OnOff(cfg.debugMode) .. "|r.")
    local side = ns.PlayerSide()
    local times, prices = ns.CountSaved(side)
    Debug(string.format("%s: %d measured times, %d seen prices, Frequent Flier %s", tostring(side), times, prices,
        tostring(ns.RefreshFrequentFlier())))
  else
    local s = SmartFlightDB.stats
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00=== SmartFlight ===|r")
    DEFAULT_CHAT_FRAME:AddMessage("Saved: |cffffffff" .. FormatMoney(s.totalCopperSaved) .. "|r on |cffffffff" ..
                                      s.tripsCount .. "|r split-ticket trips")
    DEFAULT_CHAT_FRAME:AddMessage("Time saved: |cffffffff" .. FormatTime(s.totalTimeSaved) ..
                                      "|r, extra time spent: |cffffffff" .. FormatTime(s.totalExtraTime) .. "|r")
    DEFAULT_CHAT_FRAME:AddMessage("Mode: |cffffffff" .. cfg.optimizeFor .. "|r | Split: |cffffffff" ..
                                      OnOff(cfg.showSplitSuggestions ~= false) .. "|r | Debug: |cffffffff" ..
                                      OnOff(cfg.debugMode) .. "|r")
    DEFAULT_CHAT_FRAME:AddMessage("Commands: |cffffff00/sf cheapest|r, |cffffff00/sf fastest|r, " ..
                                      "|cffffff00/sf split|r, |cffffff00/sf debug|r, |cffffff00/sf cancel|r")
  end
end
