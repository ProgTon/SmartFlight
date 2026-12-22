-- Route search (Dijkstra). Pure logic: no SavedVariables, no game API. Everything it needs
-- comes in through `opts`, so it can be tested outside the game (tests/test_router.lua).
local _, ns = ...
ns = ns or {}

-- Finds the best route from start to goal.
-- opts:
--   mode       "cheapest" (default) or "fastest"
--   neighbors  function(node) -> set { [dest] = true } of possible tickets from node
--   usable     function(node) -> true if the route may stop at node (the character knows it)
--   legPrice   function(from, to) -> price or nil, estimated (bool)
--   legTime    function(from, to) -> seconds or nil
--   layover    seconds added for every stop (default 15)
-- Cheapest skips legs with an unknown price; fastest skips legs with an unknown time.
-- Returns nil, or { path = {start, ..., goal}, totalPrice, totalTime, priceUnknown,
-- priceEstimated, timeUnknown }. totalTime includes layovers.
function ns.FindRoute(start, goal, opts)
  local fastest = opts.mode == "fastest"
  local layover = opts.layover or 15

  -- best[node] = { primary, secondary, price, time, flags..., prev }
  local best = { [start] = { primary = 0, secondary = 0, price = 0, time = 0 } }
  local done = {}

  local function better(a1, a2, b)
    return not b or a1 < b.primary or (a1 == b.primary and a2 < b.secondary)
  end

  while true do
    local node, cur = nil, nil
    for n, rec in pairs(best) do
      if not done[n] and (not cur or rec.primary < cur.primary or
          (rec.primary == cur.primary and rec.secondary < cur.secondary)) then
        node, cur = n, rec
      end
    end
    if not node or node == goal then
      break
    end
    done[node] = true

    for dest in pairs(opts.neighbors(node) or {}) do
      if not done[dest] and dest ~= start and (dest == goal or opts.usable(dest)) then
        local price, priceEst = opts.legPrice(node, dest)
        local time = opts.legTime(node, dest)
        if node ~= start and time then
          time = time + layover
        end
        local primaryStep, secondaryStep
        if fastest then
          primaryStep, secondaryStep = time, price or 0
        else
          primaryStep, secondaryStep = price, time or 0
        end
        if primaryStep then
          local p1, p2 = cur.primary + primaryStep, cur.secondary + secondaryStep
          if better(p1, p2, best[dest]) then
            best[dest] = {
              primary = p1,
              secondary = p2,
              price = cur.price + (price or 0),
              time = cur.time + (time or 0),
              priceUnknown = cur.priceUnknown or price == nil,
              priceEstimated = cur.priceEstimated or (priceEst and true or false),
              timeUnknown = cur.timeUnknown or time == nil,
              prev = node,
            }
          end
        end
      end
    end
  end

  local rec = best[goal]
  if not rec or goal == start then
    return nil
  end
  local path, n = {}, goal
  while n do
    table.insert(path, 1, n)
    n = best[n].prev
  end
  return {
    path = path,
    totalPrice = rec.price,
    totalTime = rec.time,
    priceUnknown = rec.priceUnknown or false,
    priceEstimated = rec.priceEstimated or false,
    timeUnknown = rec.timeUnknown or false,
  }
end

-- Money a split-ticket route saves over the direct ticket, or nil when it saves nothing real.
-- The game rounds each ticket to whole copper, and SmartFlight rounds its estimates the same way
-- (or the game rounds down: unverified), so each ticket can be off by under 1c. A route of N tickets
-- can then look up to N - 1 copper cheaper than the direct ticket when it isn't: only savings of
-- at least N copper count.
function ns.SplitSaving(directPrice, route)
  if not directPrice or not route or route.priceUnknown or #route.path < 3 then
    return nil
  end
  local saved = directPrice - route.totalPrice
  if saved >= #route.path - 1 then
    return saved
  end
  return nil
end

ns.MIN_TIME_SAVING = 15 -- seconds a faster split must save to be worth showing

-- Seconds a split-ticket route saves over the direct flight, or nil unless the direct time and the
-- route's time are known and it saves at least ns.MIN_TIME_SAVING. route.totalTime already counts
-- the layover at each stop.
function ns.SplitTimeSaving(directTime, route)
  if not directTime or not route or route.timeUnknown or #route.path < 3 then
    return nil
  end
  local saved = directTime - route.totalTime
  if saved >= ns.MIN_TIME_SAVING then
    return saved
  end
  return nil
end

local function SamePath(a, b)
  if #a.path ~= #b.path then
    return false
  end
  for i, node in ipairs(a.path) do
    if b.path[i] ~= node then
      return false
    end
  end
  return true
end

-- Which of the two searches' routes are worth offering: the cheapest route if it saves money, the
-- fastest if it saves time. Returns cheapest, fastest (each a route or nil); one route that is
-- both is returned as the same table twice.
function ns.PickSplits(directPrice, directTime, cheapRoute, fastRoute)
  local cheapest = ns.SplitSaving(directPrice, cheapRoute) and cheapRoute or nil
  local fastest = ns.SplitTimeSaving(directTime, fastRoute) and fastRoute or nil
  if cheapest and fastest and SamePath(cheapest, fastest) then
    fastest = cheapest
  end
  return cheapest, fastest
end

return ns
