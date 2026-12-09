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
  local edges = SmartFlightDB.edges
  local settings = SmartFlightDB.settings
  local modeCriterion = criterion or settings.optimizeFor or "cheapest"

  if not edges[startNode] and not liveCosts then
    return nil
  end

  local score = {}
  local costMap = {}
  local timeMap = {}
  local hasEstimateMap = {}
  local hasMissingTimeMap = {}
  local usedNonFlightMap = {}
  local prev = {}
  local prevMode = {}
  local unvisited = {}

  for node, _ in pairs(edges) do
    if knownNodes[node] or node == startNode or node == endNode then
      score[node] = 99999999
      costMap[node] = 0
      timeMap[node] = 0
      hasEstimateMap[node] = false
      hasMissingTimeMap[node] = false
      usedNonFlightMap[node] = false
      unvisited[node] = true
    end
  end
  score[endNode] = 99999999
  hasEstimateMap[endNode] = false
  hasMissingTimeMap[endNode] = false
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
    if edges[current] then
      for neighbor, data in pairs(edges[current]) do
        local travelMode = data.mode or "flight"
        if IsModeAllowed(travelMode, settings) then
          local legTime = data.time or 0
          neighbors[neighbor] = {
            cost = data.cost or 0,
            time = legTime,
            waitTime = data.waitTime or 0,
            mode = travelMode,
            isEstimated = (legTime > 0) and (data.isEstimated == true) or false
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
          mode = "flight",
          isEstimated = (legTime > 0) and (existing and existing.isEstimated == true) or false
        }
      end
    end

    for neighbor, data in pairs(neighbors) do
      if unvisited[neighbor] then
        local legTotalTime, edgeWeight = SmartFlight_GetLegMetrics(data, modeCriterion)
        local legMissingTime = (data.time or 0) <= 0

        if edgeWeight then
          local altScore = score[current] + edgeWeight
          if altScore < score[neighbor] then
            score[neighbor] = altScore
            costMap[neighbor] = costMap[current] + data.cost
            timeMap[neighbor] = timeMap[current] + (legTotalTime or 0)
            hasEstimateMap[neighbor] = hasEstimateMap[current] or data.isEstimated
            hasMissingTimeMap[neighbor] = hasMissingTimeMap[current] or legMissingTime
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
    hasEstimatedTime = hasEstimateMap[endNode],
    hasMissingTime = hasMissingTimeMap[endNode],
    usedNonFlight = usedNonFlightMap[endNode]
  }
end
