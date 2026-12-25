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
--   legTime    function(from, to) -> seconds or nil, estimated (bool)
--   layover    seconds added for every stop (default 15)
-- Cheapest skips legs with an unknown price; fastest skips legs with an unknown time.
-- Returns nil, or { path = {start, ..., goal}, totalPrice, totalTime, priceUnknown,
-- priceEstimated, timeUnknown, timeEstimated }. totalTime includes layovers.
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
        local time, timeEst = opts.legTime(node, dest)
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
              timeEstimated = cur.timeEstimated or (timeEst and true or false),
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
    timeEstimated = rec.timeEstimated or false,
  }
end

-- A ticket over several flight paths flies through flight masters on the way, and which ones depends
-- on those the character knows. The saved time of the whole ticket (built-in) may be from someone who
-- flew another way, so it is only used when it fits the flight paths of this ticket's own route.
local PASSING_SAVED = {
  -- Seconds saved by flying past a flight master instead of landing there: medians of the tickets past
  -- just that one in InFlight's times (2026-12-25). It depends on how far off the way the landing is.
  ["Bloodvenom Post"] = 45,
  ["Cenarion Hold"] = 9,
  ["Farholde Keep"] = 37,
  ["Ironforge"] = 44,
  ["Morgan's Vigil"] = 25,
  ["Stormwind"] = 13,
  ["Thorium Point"] = 11,
  ["Undercity"] = 74,
}
local PASSING_SAVED_ELSEWHERE = 2
local TIME_TOLERANCE = 20 -- seconds a saved time may differ from its route's

-- Time of a ticket that flies `route` (node names, start and end included).
--   wholeTime  the saved time of the whole ticket, or nil
--   exact      true if the route is the game's own, not SmartFlight's guess of it. A guess is the
--              fastest way there, so it can only show that wholeTime is too short.
--   hopTime    function(from, to) -> seconds or nil, for one flight path
--   tolerance  seconds wholeTime may differ from the route's time (default 20)
-- Returns seconds or nil, and true if it was added up from the flight paths instead of wholeTime.
function ns.TicketTime(route, wholeTime, exact, hopTime, tolerance)
  if not route or #route < 3 then
    return wholeTime, false
  end
  local sum = 0
  for i = 1, #route - 1 do
    local t = hopTime(route[i], route[i + 1])
    if not t then
      return wholeTime, false
    end
    sum = sum + t
    if i > 1 then
      sum = sum - (PASSING_SAVED[route[i]] or PASSING_SAVED_ELSEWHERE)
    end
  end
  tolerance = tolerance or TIME_TOLERANCE
  if wholeTime and wholeTime >= sum - tolerance and (not exact or wholeTime <= sum + tolerance) then
    return wholeTime, false
  end
  return sum, true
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

return ns
