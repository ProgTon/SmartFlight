local function IsModeAllowed(mode, settings)
  local m = mode or "flight"
  if m == "flight" then
    return true
  end
  if m == "boat" then
    return settings.allowBoat
  end
  if m == "zeppelin" then
    return settings.allowZeppelin
  end
  if m == "tram" then
    return settings.allowTram
  end
  if m == "walk" then
    return settings.allowWalk
  end
  return true
end

-- Compute leg total time (travel + wait) and Dijkstra weight for a single edge
local function SmartFlight_GetLegMetrics(edge, criterion)
  local travelTime = (edge.time and edge.time > 0) and edge.time or 0
  local waitTime = (edge.waitTime and edge.waitTime > 0) and edge.waitTime or 0
  local legTotalTime = travelTime + waitTime

  if criterion == "fastest" then
    if travelTime <= 0 then
      return nil, nil
    end
    return legTotalTime, legTotalTime
  end

  return legTotalTime, (edge.cost or 0)
end

-- Finds the optimal path between startNode and endNode.
-- criterion: "cheapest" (minimizes copper) or "fastest" (minimizes seconds including waitTime)
function SmartFlight_FindOptimalPath(startNode, endNode, knownNodes, liveCosts, criterion)
  local edges = type(SmartFlight_GetEdgesTable) == "function" and SmartFlight_GetEdgesTable(false) or nil
  local settings = SmartFlightDB and SmartFlightDB.settings
  if not settings then
    return nil
  end
  local modeCriterion = criterion or settings.optimizeFor or "cheapest"

  if (not edges or not edges[startNode]) and not liveCosts then
    return nil
  end

  local score = {}
  local costMap = {}
  local timeMap = {}
  local hasMissingTimeMap = {}
  local hasUnknownCostMap = {}
  local usedNonFlightMap = {}
  local prev = {}
  local prevMode = {}
  local unvisited = {}

  if edges then
    for node, _ in pairs(edges) do
      if knownNodes[node] or node == startNode or node == endNode then
        score[node] = 99999999
        costMap[node] = 0
        timeMap[node] = 0
        hasMissingTimeMap[node] = false
        hasUnknownCostMap[node] = false
        usedNonFlightMap[node] = false
        unvisited[node] = true
      end
    end
  end
  score[endNode] = 99999999
  hasMissingTimeMap[endNode] = false
  hasUnknownCostMap[endNode] = false
  usedNonFlightMap[endNode] = false
  unvisited[endNode] = true
  score[startNode] = 0

  while true do
    local current = nil
    local lowestScore = 99999999
    for node, _ in pairs(unvisited) do
      if score[node] < lowestScore then
        lowestScore = score[node]
        current = node
      end
    end

    if not current or current == endNode then
      break
    end

    unvisited[current] = nil

    local neighbors = {}
    if edges and edges[current] then
      for neighbor, data in pairs(edges[current]) do
        local travelMode = data.mode or "flight"
        if IsModeAllowed(travelMode, settings) then
          local legTime = data.time or 0
          neighbors[neighbor] = {
            cost = data.cost or 0,
            time = legTime,
            waitTime = data.waitTime or 0,
            mode = travelMode
          }
        end
      end
    end

    if current == startNode and liveCosts then
      for neighbor, liveCost in pairs(liveCosts) do
        local existing = neighbors[neighbor]
        local legTime = existing and existing.time or 0
        neighbors[neighbor] = {
          cost = liveCost,
          time = legTime,
          waitTime = existing and existing.waitTime or 0,
          mode = "flight"
        }
      end
    end

    for neighbor, data in pairs(neighbors) do
      if unvisited[neighbor] then
        local legTotalTime, edgeWeight = SmartFlight_GetLegMetrics(data, modeCriterion)
        local legMissingTime = (data.time or 0) <= 0
        local legUnknownCost = (data.mode == "flight") and ((data.cost or 0) <= 0)

        if edgeWeight then
          local altScore = score[current] + edgeWeight
          if altScore < score[neighbor] then
            score[neighbor] = altScore
            costMap[neighbor] = costMap[current] + data.cost
            timeMap[neighbor] = timeMap[current] + (legTotalTime or 0)
            hasMissingTimeMap[neighbor] = hasMissingTimeMap[current] or legMissingTime
            hasUnknownCostMap[neighbor] = hasUnknownCostMap[current] or legUnknownCost
            usedNonFlightMap[neighbor] = usedNonFlightMap[current] or (data.mode ~= "flight")
            prev[neighbor] = current
            prevMode[neighbor] = data.mode
          end
        end
      end
    end
  end

  if not prev[endNode] then
    return nil
  end

  local path = {}
  local modes = {}
  local curr = endNode
  while curr do
    table.insert(path, 1, curr)
    if prevMode[curr] then
      table.insert(modes, 1, prevMode[curr])
    end
    curr = prev[curr]
  end

  return {
    path = path,
    modes = modes,
    totalCost = costMap[endNode],
    totalTime = timeMap[endNode],
    hasMissingTime = hasMissingTimeMap[endNode],
    hasUnknownCost = hasUnknownCostMap[endNode],
    usedNonFlight = usedNonFlightMap[endNode]
  }
end
