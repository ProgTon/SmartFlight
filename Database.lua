function SmartFlight_GetPlayerFaction()
  local faction = UnitFactionGroup and UnitFactionGroup("player")
  if faction == "Alliance" or faction == "Horde" then
    return faction
  end
  return nil
end

function SmartFlight_GetFactionDefaultData(faction)
  faction = faction or SmartFlight_GetPlayerFaction()
  if type(SmartFlight_DefaultData) ~= "table" or not faction then
    return nil
  end
  return SmartFlight_DefaultData[faction]
end

function SmartFlight_GetEdgesTable(createIfMissing, faction)
  faction = faction or SmartFlight_GetPlayerFaction()
  if type(SmartFlightDB) ~= "table" or not faction then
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

function SmartFlight_GetEdge(fromNode, toNode, faction)
  local edges = SmartFlight_GetEdgesTable(false, faction)
  if not edges or not fromNode or not toNode then
    return nil
  end
  local fromEdges = edges[fromNode]
  return fromEdges and fromEdges[toNode] or nil
end

function SmartFlight_SetEdge(fromNode, toNode, data, faction)
  local edges = SmartFlight_GetEdgesTable(true, faction)
  if not edges or not fromNode or not toNode or type(data) ~= "table" then
    return nil
  end

  if type(edges[fromNode]) ~= "table" then
    edges[fromNode] = {}
  end

  edges[fromNode][toNode] = data
  return data
end

local function SmartFlight_GetDefaultWaitTime(info)
  if type(info) ~= "table" then
    return 0
  end
  if info.waitTime ~= nil then
    return info.waitTime
  end
  if info.mode == "boat" or info.mode == "zeppelin" then
    return 120
  elseif info.mode == "tram" then
    return 45
  end
  return 0
end

local function SmartFlight_PopulateFactionDefaults(faction)
  local factionDefaults = SmartFlight_GetFactionDefaultData(faction)
  local factionEdges = SmartFlight_GetEdgesTable(true, faction)
  if type(factionDefaults) ~= "table" or not factionEdges then
    return
  end

  for fromNode, destinations in pairs(factionDefaults) do
    if type(destinations) == "table" then
      if type(factionEdges[fromNode]) ~= "table" then
        factionEdges[fromNode] = {}
      end
      for toNode, info in pairs(destinations) do
        if type(info) == "table" then
          local existing = factionEdges[fromNode][toNode]
          if not existing then
            factionEdges[fromNode][toNode] = {
              cost = info.cost or 0,
              time = info.time or 0,
              mode = info.mode or "flight",
              waitTime = info.waitTime
            }
          else
            if info.time and info.time > 0 then
              existing.time = info.time
            end
            if info.mode then
              existing.mode = info.mode
            end
            if info.waitTime ~= nil and existing.waitTime == nil then
              existing.waitTime = info.waitTime
            end
            existing.isEstimated = nil
          end
        end
      end
    end
  end
end

function SmartFlight_InitDB()
  if not SmartFlightDB then
    SmartFlightDB = {
      edges = {
        Alliance = {},
        Horde = {}
      },
      settings = {
        optimizeFor = "cheapest", -- "cheapest" | "fastest"
        allowBoat = true,
        allowZeppelin = true,
        allowTram = true,
        allowWalk = true,
        showSplitSuggestions = true
      },
      stats = {
        totalCopperSaved = 0,
        totalTimeSaved = 0,
        totalExtraTime = 0,
        tripsCount = 0
      }
    }
  end

  if not SmartFlightDB.settings then
    SmartFlightDB.settings = {
      optimizeFor = "cheapest",
      allowBoat = true,
      allowZeppelin = true,
      allowTram = true,
      allowWalk = true,
      showSplitSuggestions = true
    }
  end

  SmartFlightDB.settings.secondsPerUnit = nil

  if not SmartFlightDB.stats then
    SmartFlightDB.stats = {
      totalCopperSaved = 0,
      totalTimeSaved = 0,
      totalExtraTime = 0,
      tripsCount = 0
    }
  end

  if not SmartFlightCharDB then
    SmartFlightCharDB = {
      knownNodes = {},
      activeTrip = nil
    }
  elseif not SmartFlightCharDB.knownNodes then
    SmartFlightCharDB.knownNodes = {}
  end

  if type(SmartFlight_DefaultData) == "table" then
    SmartFlight_PopulateFactionDefaults("Alliance")
    SmartFlight_PopulateFactionDefaults("Horde")
  end

  if type(SmartFlight_ApplyDefaultWaitTimes) == "function" then
    SmartFlight_ApplyDefaultWaitTimes()
  end
end

-- Populate waitTime on new and existing SavedVariables edges
function SmartFlight_ApplyDefaultWaitTimes()
  if type(SmartFlight_DefaultData) ~= "table" or not SmartFlightDB or type(SmartFlightDB.edges) ~= "table" then
    return
  end

  for faction, destinationsByFrom in pairs(SmartFlight_DefaultData) do
    local factionEdges = SmartFlightDB.edges[faction]
    if type(destinationsByFrom) == "table" and type(factionEdges) == "table" then
      for fromNode, destinations in pairs(destinationsByFrom) do
        if type(destinations) == "table" and type(factionEdges[fromNode]) == "table" then
          for toNode, info in pairs(destinations) do
            local edge = factionEdges[fromNode][toNode]
            if edge and edge.waitTime == nil then
              edge.waitTime = SmartFlight_GetDefaultWaitTime(info)
            end
          end
        end
      end
    end
  end
end

local function SF_GetFactionTotalRoutes()
  local faction = SmartFlight_GetPlayerFaction()
  local factionDefaults = SmartFlight_GetFactionDefaultData(faction)
  if type(factionDefaults) ~= "table" then
    return 0, faction or "Unknown"
  end

  local total = 0
  for _, destinations in pairs(factionDefaults) do
    if type(destinations) == "table" then
      for _, info in pairs(destinations) do
        if type(info) == "table" then
          total = total + 1
        end
      end
    end
  end

  return total, faction or "Unknown"
end

function SmartFlight_CountTimedRoutes()
  local factionEdges = SmartFlight_GetEdgesTable(false)
  if not factionEdges then
    return 0, 0
  end

  local timedCount = 0
  local savedTotalCount = 0

  for _, destinations in pairs(factionEdges) do
    if type(destinations) == "table" then
      for _, info in pairs(destinations) do
        if type(info) == "table" then
          savedTotalCount = savedTotalCount + 1
          if info.time and info.time > 0 then
            timedCount = timedCount + 1
          end
        end
      end
    end
  end

  return timedCount, savedTotalCount
end

function SmartFlight_LogExactRoutes(reason)
  if type(SmartFlight_CountTimedRoutes) ~= "function" then
    return
  end

  local timedCount, savedTotalCount = SmartFlight_CountTimedRoutes()
  local factionTotal = SF_GetFactionTotalRoutes()

  DEFAULT_CHAT_FRAME:AddMessage(string.format(
      "|cff00ff00[SmartFlight]|r (%s) Timed: |cffffffff%d|r | Saved Edges: |cffffffff%d|r | Faction Total: |cffffffff%d|r",
      reason or "Event", timedCount, savedTotalCount, factionTotal))
end
