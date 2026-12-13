local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("TAXIMAP_OPENED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")

local currentOrigin = nil
local currentLiveCosts = {}
local flightStartTime = nil
local flightDestination = nil
local hoveredRouteCache = {}
local taxiPanel = nil
local modeButton = nil
local boatCheck = nil
local tramCheck = nil
local zeppCheck = nil
local splitCheck = nil
local statsLabel = nil

local function GetCurrentFactionEdges(createIfMissing)
  if type(SmartFlight_GetEdgesTable) == "function" then
    return SmartFlight_GetEdgesTable(createIfMissing)
  end
  local faction = UnitFactionGroup and UnitFactionGroup("player")
  if not SmartFlightDB or not faction then
    return nil
  end
  if type(SmartFlightDB.edges) ~= "table" then
    if not createIfMissing then
      return nil
    end
    SmartFlightDB.edges = {}
  end
  if type(SmartFlightDB.edges[faction]) ~= "table" then
    if not createIfMissing then
      return nil
    end
    SmartFlightDB.edges[faction] = {}
  end
  return SmartFlightDB.edges[faction]
end

local function FormatMoney(copper)
  local gold = math.floor(copper / 10000)
  local silver = math.floor((copper % 10000) / 100)
  local cop = copper % 100
  local str = ""
  if gold > 0 then
    str = str .. gold .. "g "
  end
  if silver > 0 or gold > 0 then
    str = str .. silver .. "s "
  end
  str = str .. cop .. "c"
  return str
end

local function FormatTime(sec)
  if not sec or sec <= 0 then
    return "Unknown time"
  end
  local m = math.floor(sec / 60)
  local s = sec % 60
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

local function RefreshTaxiPanel()
  if not taxiPanel or not SmartFlightDB then
    return
  end
  local cfg = SmartFlightDB.settings
  local stats = SmartFlightDB.stats

  if modeButton then
    if cfg.optimizeFor == "fastest" then
      modeButton:SetText("Mode: Fastest")
    else
      modeButton:SetText("Mode: Cheapest")
    end
  end

  if boatCheck then
    boatCheck:SetChecked(cfg.allowBoat and true or false)
  end
  if tramCheck then
    tramCheck:SetChecked(cfg.allowTram and true or false)
  end
  if zeppCheck then
    zeppCheck:SetChecked(cfg.allowZeppelin and true or false)
  end
  if splitCheck then
    splitCheck:SetChecked(cfg.showSplitSuggestions ~= false)
  end

  if statsLabel then
    statsLabel:SetText("Saved: " .. FormatMoney(stats.totalCopperSaved or 0))
  end
end

local function CreateCheckOption(parent, labelText, yOffset, getter, setter)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetWidth(20)
  cb:SetHeight(20)
  cb:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, yOffset)

  local text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
  text:SetText(labelText)

  cb:SetScript("OnClick", function(self)
    local checked = self:GetChecked() and true or false
    setter(checked)
    RefreshTaxiPanel()
  end)

  cb.RefreshValue = function()
    cb:SetChecked(getter() and true or false)
  end

  return cb
end

local function EnsureTaxiPanel()
  if taxiPanel then
    RefreshTaxiPanel()
    return
  end

  if not TaxiFrame then
    return
  end

  taxiPanel = CreateFrame("Frame", "SmartFlightTaxiPanel", TaxiFrame)
  taxiPanel:SetWidth(165)
  taxiPanel:SetHeight(170)
  taxiPanel:SetPoint("TOPLEFT", TaxiFrame, "TOPRIGHT", 36, -12)
  if taxiPanel.SetBackdrop then
    taxiPanel:SetBackdrop({
      bgFile = "Interface/Tooltips/UI-Tooltip-Background",
      edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
      tile = true,
      tileSize = 16,
      edgeSize = 14,
      insets = {
        left = 3,
        right = 3,
        top = 3,
        bottom = 3
      }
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
    if cfg.optimizeFor == "fastest" then
      cfg.optimizeFor = "cheapest"
    else
      cfg.optimizeFor = "fastest"
    end
    RefreshTaxiPanel()
  end)

  boatCheck = CreateCheckOption(taxiPanel, "Boats", -54, function()
    return SmartFlightDB.settings.allowBoat
  end, function(v)
    SmartFlightDB.settings.allowBoat = v
  end)

  tramCheck = CreateCheckOption(taxiPanel, "Deeprun Tram", -76, function()
    return SmartFlightDB.settings.allowTram
  end, function(v)
    SmartFlightDB.settings.allowTram = v
  end)

  zeppCheck = CreateCheckOption(taxiPanel, "Zeppelins", -98, function()
    return SmartFlightDB.settings.allowZeppelin
  end, function(v)
    SmartFlightDB.settings.allowZeppelin = v
  end)

  splitCheck = CreateCheckOption(taxiPanel, "Split Routes", -120, function()
    return SmartFlightDB.settings.showSplitSuggestions ~= false
  end, function(v)
    SmartFlightDB.settings.showSplitSuggestions = v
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

local function CheckActiveTripOnMapOpen()
  local trip = SmartFlightCharDB and SmartFlightCharDB.activeTrip
  if not trip or not currentOrigin then
    return
  end

  if currentOrigin == trip.finalDestination then
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[SmartFlight]|r Arrived at your final destination: |cffffffff" ..
                                      trip.finalDestination .. "|r!")
    SmartFlightCharDB.activeTrip = nil
    return
  end

  local nextHop = nil
  for i = 1, #trip.path - 1 do
    if trip.path[i] == currentOrigin then
      nextHop = trip.path[i + 1]
      break
    end
  end

  if nextHop then
    trip.nextHop = nextHop
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[SmartFlight]|r Continuing to |cffffffff" .. trip.finalDestination ..
                                      "|r — next hop: |cff00ff00" .. nextHop .. "|r.")
  end
end

local function ScanTaxiMap()
  EnsureTaxiPanel()

  local numNodes = NumTaxiNodes()
  currentOrigin = nil
  currentLiveCosts = {}
  hoveredRouteCache = {}

  for i = 1, numNodes do
    local nodeType = TaxiNodeGetType(i)
    local name = CleanNodeName(TaxiNodeName(i))
    if name then
      SmartFlightCharDB.knownNodes[name] = true
      if nodeType == "CURRENT" then
        currentOrigin = name
      end
    end
  end

  if not currentOrigin then
    return
  end

  local edges = GetCurrentFactionEdges(true)
  if not edges then
    return
  end
  if not edges[currentOrigin] then
    edges[currentOrigin] = {}
  end

  for i = 1, numNodes do
    if TaxiNodeGetType(i) == "REACHABLE" then
      local destName = CleanNodeName(TaxiNodeName(i))
      local cost = TaxiNodeCost(i)
      if destName and cost and cost > 0 then
        currentLiveCosts[destName] = cost
        local existing = edges[currentOrigin][destName]
        local recordedTime = (existing and existing.time and existing.time > 0) and existing.time or 0
        local mode = (existing and existing.mode) or "flight"
        local waitTime = existing and existing.waitTime or nil

        edges[currentOrigin][destName] = {
          cost = cost,
          time = recordedTime,
          mode = mode,
          waitTime = waitTime
        }
      end
    end
  end

  CheckActiveTripOnMapOpen()
  if type(SmartFlight_LogExactRoutes) == "function" then
    SmartFlight_LogExactRoutes("FP Open")
  end
end

local function GetEdgeTravelTime(edge)
  if not edge then
    return 0
  end
  return (edge.time and edge.time > 0) and edge.time or 0
end

local function GetEdgeWaitTime(edge)
  if not edge then
    return 0
  end
  return (edge.waitTime and edge.waitTime > 0) and edge.waitTime or 0
end

local function GetEdgeTotalTime(edge)
  return GetEdgeTravelTime(edge) + GetEdgeWaitTime(edge)
end

local function AppendDebugTooltip(index, destName, directCost, directData, directTime, best, criterion, showSplit,
    isBetter)
  local cfg = SmartFlightDB and SmartFlightDB.settings
  if not cfg or not cfg.debugMode then
    return
  end

  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("|cffff55ff[SmartFlight Debug]|r")
  GameTooltip:AddLine(string.format("  Node #%d: |cffffffff%s|r -> |cffffffff%s|r", index or -1,
      tostring(currentOrigin), tostring(destName)))
  GameTooltip:AddLine(string.format("  LiveCost: |cffffffff%s|r | Crit: |cffffffff%s|r | SplitCfg: |cffffffff%s|r",
      tostring(directCost), tostring(criterion), tostring(showSplit)))

  if directData then
    GameTooltip:AddLine(string.format("  DB Edge: cost=%s, time=%s, wait=%s, mode=%s", tostring(directData.cost),
        tostring(directData.time), tostring(directData.waitTime or 0), tostring(directData.mode)))
  else
    GameTooltip:AddLine("  DB Edge: |cffff6666nil|r")
  end

  GameTooltip:AddLine(string.format("  DirectTime: |cffffffff%s|r", tostring(directTime)))

  if best then
    local pathStr = best.path and table.concat(best.path, " > ") or "nil"
    local modesStr = best.modes and table.concat(best.modes, ",") or "nil"
    GameTooltip:AddLine(string.format("  BestPath (%d): |cffffffff%s|r", best.path and #best.path or 0, pathStr))
    GameTooltip:AddLine(string.format("  BestModes: [%s] | isBetter: |cffffffff%s|r", modesStr, tostring(isBetter)))
    GameTooltip:AddLine(string.format("  BestTotals: cost=%s, time=%s, unknownCost=%s, missingTime=%s",
        tostring(best.totalCost), tostring(best.totalTime), tostring(best.hasUnknownCost),
        tostring(best.hasMissingTime or best.hasUnknownTime)))
  else
    GameTooltip:AddLine("  BestPath: |cffff6666nil|r")
  end
end

local orig_TaxiNodeOnButtonEnter = TaxiNodeOnButtonEnter
function TaxiNodeOnButtonEnter(button)
  if orig_TaxiNodeOnButtonEnter then
    orig_TaxiNodeOnButtonEnter(button)
  end

  if not button or not button.GetID then
    return
  end
  local index = button:GetID()
  if TaxiNodeGetType(index) ~= "REACHABLE" or not currentOrigin then
    return
  end

  local destName = CleanNodeName(TaxiNodeName(index))
  local directCost = TaxiNodeCost(index)
  local edges = GetCurrentFactionEdges(true)
  if edges and not edges[currentOrigin] then
    edges[currentOrigin] = {}
  end

  if destName and directCost and directCost > 0 then
    currentLiveCosts[destName] = directCost
    if edges then
      local existing = edges[currentOrigin][destName]
      if not existing then
        edges[currentOrigin][destName] = {
          cost = directCost,
          time = 0,
          mode = "flight",
          waitTime = nil
        }
      elseif (existing.cost or 0) <= 0 then
        existing.cost = directCost
      end
    end
  end

  local directData = edges and edges[currentOrigin] and edges[currentOrigin][destName]
  local effectiveDirectCost = (directCost and directCost > 0) and directCost or (directData and directData.cost) or 0
  local directTime = GetEdgeTotalTime(directData)

  local trip = SmartFlightCharDB and SmartFlightCharDB.activeTrip
  if trip and trip.nextHop == destName then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("|cff00ff00[SmartFlight] Next layover hop toward " .. trip.finalDestination .. "!|r")
  end

  -- 1. Hovered direct route
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("|cffffd100[SmartFlight] Direct|r")
  if directData and directData.mode == "flight" and effectiveDirectCost <= 0 then
    GameTooltip:AddLine("  Cost: |cffaaaaaaUnknown|r")
  else
    GameTooltip:AddLine("  Cost: |cffffffff" .. FormatMoney(effectiveDirectCost) .. "|r")
  end
  if directTime > 0 then
    GameTooltip:AddLine("  Time: |cffffffff" .. FormatTime(directTime) .. "|r")
  else
    GameTooltip:AddLine("  Time: |cffaaaaaaUnknown|r")
  end

  -- 2. Separate section for suggested faster/cheaper split route
  local criterion = SmartFlightDB.settings.optimizeFor or "cheapest"
  local best = SmartFlight_FindOptimalPath(currentOrigin, destName, SmartFlightCharDB.knownNodes, currentLiveCosts,
      criterion)

  local cfg = SmartFlightDB and SmartFlightDB.settings
  local showSplit = (cfg == nil or cfg.showSplitSuggestions ~= false)

  local isBetter = false
  if showSplit and best and #best.path > 2 then
    if criterion == "cheapest" and not best.hasUnknownCost and effectiveDirectCost > 0 and best.totalCost <
        effectiveDirectCost then
      isBetter = true
    elseif criterion == "fastest" and directTime > 0 and best.totalTime > 0 and best.totalTime < directTime then
      isBetter = true
    end
  end

  if isBetter then
    local savedCopper = effectiveDirectCost - best.totalCost
    local timeDiff = (directTime > 0 and best.totalTime > 0) and (best.totalTime - directTime) or 0

    local viaList = {}
    for i = 2, #best.path - 1 do
      local label = best.path[i]
      local legMode = best.modes[i - 1]
      if legMode and legMode ~= "flight" then
        label = label .. " (" .. legMode .. ")"
      end
      table.insert(viaList, label)
    end
    local viaText = table.concat(viaList, " -> ")

    hoveredRouteCache[destName] = {
      finalDestination = destName,
      path = best.path,
      nextHop = best.path[2],
      savedCopper = savedCopper > 0 and savedCopper or 0,
      timeDiff = timeDiff
    }

    GameTooltip:AddLine(" ")
    if criterion == "fastest" then
      GameTooltip:AddLine("|cff66ccff[SmartFlight] Split Ticket (Fastest)|r")
    else
      GameTooltip:AddLine("|cff33ff66[SmartFlight] Split Ticket (Cheapest)|r")
    end

    GameTooltip:AddLine("  Stop: |cffffffff" .. viaText .. "|r |cffaaaaaa(new ticket)|r")

    if savedCopper > 0 then
      GameTooltip:AddLine("  Cost: |cffffffff" .. FormatMoney(best.totalCost) .. "|r |cff33ff66(-" ..
                              FormatMoney(savedCopper) .. ")|r")
    elseif savedCopper < 0 then
      GameTooltip:AddLine("  Cost: |cffffffff" .. FormatMoney(best.totalCost) .. "|r |cffffaa00(+" ..
                              FormatMoney(math.abs(savedCopper)) .. ")|r")
    else
      GameTooltip:AddLine("  Cost: |cffffffff" .. FormatMoney(best.totalCost) .. "|r |cffaaaaaa(same)|r")
    end

    local hasMissingLegTime = best.hasMissingTime or best.hasUnknownTime
    if best.totalTime and best.totalTime > 0 then
      if hasMissingLegTime then
        GameTooltip:AddLine("  Time: |cffffffff" .. FormatTime(best.totalTime) ..
                                "|r |cffffaa00(partial, missing leg time)|r")
      elseif directTime > 0 then
        local sign = timeDiff >= 0 and "+" or "-"
        local diffColor = timeDiff <= 0 and "|cff33ff66" or "|cffffaa00"
        GameTooltip:AddLine("  Time: |cffffffff" .. FormatTime(best.totalTime) .. "|r " .. diffColor .. "(" .. sign ..
                                FormatTime(math.abs(timeDiff)) .. ")|r")
      else
        GameTooltip:AddLine("  Time: |cffffffff" .. FormatTime(best.totalTime) .. "|r")
      end
    else
      GameTooltip:AddLine("  Time: |cff888888Unknown|r")
    end
  end

  AppendDebugTooltip(index, destName, effectiveDirectCost, directData, directTime, best, criterion, showSplit, isBetter)

  GameTooltip:Show()
end

local orig_TakeTaxiNode = TakeTaxiNode
function TakeTaxiNode(index)
  local destName = CleanNodeName(TaxiNodeName(index))

  if currentOrigin and destName then
    flightStartTime = GetTime()
    flightDestination = destName

    local trip = SmartFlightCharDB.activeTrip

    if hoveredRouteCache[destName] and hoveredRouteCache[destName].nextHop == destName then
      local cached = hoveredRouteCache[destName]
      SmartFlightCharDB.activeTrip = {
        finalDestination = cached.finalDestination,
        path = cached.path,
        nextHop = cached.nextHop,
        savedCopper = cached.savedCopper,
        timeDiff = cached.timeDiff,
        counted = false
      }
      trip = SmartFlightCharDB.activeTrip
      DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[SmartFlight]|r Multi-hop route started to |cffffffff" ..
                                        trip.finalDestination .. "|r. I'll remind you on arrival!")
    end

    if trip and not trip.counted then
      if trip.savedCopper and trip.savedCopper > 0 then
        SmartFlightDB.stats.totalCopperSaved = SmartFlightDB.stats.totalCopperSaved + trip.savedCopper
      end
      if trip.timeDiff then
        if trip.timeDiff < 0 then
          SmartFlightDB.stats.totalTimeSaved = SmartFlightDB.stats.totalTimeSaved + math.abs(trip.timeDiff)
        elseif trip.timeDiff > 0 then
          SmartFlightDB.stats.totalExtraTime = SmartFlightDB.stats.totalExtraTime + trip.timeDiff
        end
      end
      SmartFlightDB.stats.tripsCount = SmartFlightDB.stats.tripsCount + 1
      trip.counted = true
      RefreshTaxiPanel()
      if trip.savedCopper and trip.savedCopper > 0 then
        DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[SmartFlight]|r Saved " .. FormatMoney(trip.savedCopper) ..
                                          " on this route!")
      end
    end
  end

  if orig_TakeTaxiNode then
    orig_TakeTaxiNode(index)
  end
end

local wasOnTaxi = false
frame:SetScript("OnUpdate", function()
  local onTaxi = UnitOnTaxi("player")
  if onTaxi and not wasOnTaxi then
    wasOnTaxi = true
  elseif not onTaxi and wasOnTaxi then
    wasOnTaxi = false
    if flightStartTime and currentOrigin and flightDestination then
      local elapsed = math.floor(GetTime() - flightStartTime)
      local edges = GetCurrentFactionEdges(true)
      if elapsed > 5 and edges and edges[currentOrigin] and edges[currentOrigin][flightDestination] then
        local edge = edges[currentOrigin][flightDestination]
        edge.time = elapsed
        DEFAULT_CHAT_FRAME:AddMessage(
            "|cff00ff00[SmartFlight]|r Recorded flight time for " .. currentOrigin .. " -> " .. flightDestination ..
                ": " .. FormatTime(elapsed))
      end

      local trip = SmartFlightCharDB and SmartFlightCharDB.activeTrip
      if trip then
        if flightDestination == trip.finalDestination then
          DEFAULT_CHAT_FRAME:AddMessage(
              "|cff00ff00[SmartFlight]|r You have arrived at your final destination: |cffffffff" ..
                  trip.finalDestination .. "|r!")
          SmartFlightCharDB.activeTrip = nil
        else
          local upcomingHop = nil
          for i = 1, #trip.path - 1 do
            if trip.path[i] == flightDestination then
              upcomingHop = trip.path[i + 1]
              break
            end
          end
          if upcomingHop then
            trip.nextHop = upcomingHop
            DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[SmartFlight]|r Landed at |cffffffff" .. flightDestination ..
                                              "|r. Next hop toward |cffffffff" .. trip.finalDestination ..
                                              "|r: |cff00ff00" .. upcomingHop .. "|r.")
          end
        end
      end
    end
    flightStartTime = nil
    flightDestination = nil
  end
end)

local loggedLoginOnce = false
frame:SetScript("OnEvent", function(self, event, arg1)
  if event == "ADDON_LOADED" and arg1 == "SmartFlight" then
    SmartFlight_InitDB()
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00SmartFlight|r loaded! Type |cffffff00/sf|r for stats & settings.")
  elseif event == "PLAYER_ENTERING_WORLD" then
    if not loggedLoginOnce and type(SmartFlight_LogExactRoutes) == "function" then
      loggedLoginOnce = true
      SmartFlight_LogExactRoutes("Login")
    end
  elseif event == "TAXIMAP_OPENED" then
    ScanTaxiMap()
  end
end)

SLASH_SMARTFLIGHT1 = "/sf"
SLASH_SMARTFLIGHT2 = "/smartflight"
SlashCmdList["SMARTFLIGHT"] = function(msg)
  local cmd = string.lower(msg or "")
  local cfg = SmartFlightDB.settings

  if cmd == "cancel" then
    SmartFlightCharDB.activeTrip = nil
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[SmartFlight]|r Active route cleared.")
    return
  elseif cmd == "cheapest" or cmd == "mode cheapest" then
    cfg.optimizeFor = "cheapest"
    RefreshTaxiPanel()
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[SmartFlight]|r Route mode set to: |cffffffffCheapest|r.")
    return
  elseif cmd == "fastest" or cmd == "mode fastest" then
    cfg.optimizeFor = "fastest"
    RefreshTaxiPanel()
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[SmartFlight]|r Route mode set to: |cffffffffFastest|r.")
    return
  elseif cmd == "boat" then
    cfg.allowBoat = not cfg.allowBoat
    RefreshTaxiPanel()
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[SmartFlight]|r Include boats: |cffffffff" ..
                                      (cfg.allowBoat and "ON" or "OFF") .. "|r.")
    return
  elseif cmd == "zeppelin" then
    cfg.allowZeppelin = not cfg.allowZeppelin
    RefreshTaxiPanel()
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[SmartFlight]|r Include zeppelins: |cffffffff" ..
                                      (cfg.allowZeppelin and "ON" or "OFF") .. "|r.")
    return
  elseif cmd == "tram" then
    cfg.allowTram = not cfg.allowTram
    RefreshTaxiPanel()
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[SmartFlight]|r Include Deeprun Tram: |cffffffff" ..
                                      (cfg.allowTram and "ON" or "OFF") .. "|r.")
    return
  elseif cmd == "walk" then
    cfg.allowWalk = not cfg.allowWalk
    RefreshTaxiPanel()
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[SmartFlight]|r Include short walks: |cffffffff" ..
                                      (cfg.allowWalk and "ON" or "OFF") .. "|r.")
    return
  elseif cmd == "split" then
    local current = cfg.showSplitSuggestions ~= false
    cfg.showSplitSuggestions = not current
    RefreshTaxiPanel()
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[SmartFlight]|r Split route suggestions: |cffffffff" ..
                                      (cfg.showSplitSuggestions and "ON" or "OFF") .. "|r.")
    return
  elseif cmd == "debug" then
    cfg.debugMode = not cfg.debugMode
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[SmartFlight]|r Debug tooltip mode: |cffffffff" ..
                                      (cfg.debugMode and "ON" or "OFF") .. "|r.")
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[SmartFlight Debug]|r Origin: " .. tostring(currentOrigin))
    local count = 0
    local edges = GetCurrentFactionEdges(false)
    if currentOrigin and edges and edges[currentOrigin] then
      for _ in pairs(edges[currentOrigin]) do
        count = count + 1
      end
    end
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[SmartFlight Debug]|r Saved edges from origin: " .. count)
    return
  end

  local s = SmartFlightDB.stats
  DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00=== SmartFlight Stats & Settings ===|r")
  DEFAULT_CHAT_FRAME:AddMessage("Total gold saved: |cffffffff" .. FormatMoney(s.totalCopperSaved) .. "|r")
  DEFAULT_CHAT_FRAME:AddMessage("Total time saved: |cffffffff" .. FormatTime(s.totalTimeSaved or 0) ..
                                    "|r (Extra time spent: " .. FormatTime(s.totalExtraTime or 0) .. ")")
  DEFAULT_CHAT_FRAME:AddMessage("Smart routes taken: |cffffffff" .. s.tripsCount .. "|r")
  DEFAULT_CHAT_FRAME:AddMessage("Mode: |cffffffff" .. cfg.optimizeFor .. "|r | Boats: |cffffffff" ..
                                    (cfg.allowBoat and "ON" or "OFF") .. "|r | Tram: |cffffffff" ..
                                    (cfg.allowTram and "ON" or "OFF") .. "|r | Zepp: |cffffffff" ..
                                    (cfg.allowZeppelin and "ON" or "OFF") .. "|r | Split: |cffffffff" ..
                                    (cfg.showSplitSuggestions ~= false and "ON" or "OFF") .. "|r | Debug: |cffffffff" ..
                                    (cfg.debugMode and "ON" or "OFF") .. "|r")
  DEFAULT_CHAT_FRAME:AddMessage(
      "Commands: |cffffff00/sf cheapest|r, |cffffff00/sf fastest|r, |cffffff00/sf boat|r, |cffffff00/sf tram|r, |cffffff00/sf zeppelin|r, |cffffff00/sf split|r, |cffffff00/sf debug|r, |cffffff00/sf cancel|r")
end
