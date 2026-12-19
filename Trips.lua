-- Split-ticket trip detection. A trip is counted only after it happened: the player bought the
-- first ticket of a suggested route, landed at the stop, and bought the onward ticket there
-- within ns.TRIP_WINDOW seconds. Savings use the prices actually paid. No game API calls:
-- Core.lua passes in names, prices and the time, so this is testable outside the game.
--
-- SmartFlightCharDB.journey (while a possible trip is under way):
--   path, finalDestination  the suggested route (start ... final)
--   directPrice, directTime what flying straight to the final destination would have cost/taken
--   flown                   nodes flown through so far, starting with the start
--   paid, tickets           money paid and tickets bought so far
--   to                      where the current ticket goes
--   at, landedAt            the stop the player landed at, and when (nil while in the air)
--   startTime               time() of the first ticket
--   interrupted             a leg wasn't timed: no time difference for the trip
--   autoFly                 a ticket was bought with the Go button: Fly on at stops may buy the next
--                           (set by Core.lua)
-- SmartFlightDB.recentTrips: newest first, at most ns.MAX_RECENT_TRIPS entries of
--   { time, character, path, saved, timeDiff }.
--
-- Every flight is logged too. SmartFlightDB.recentFlights: newest first, at most
-- ns.MAX_RECENT_FLIGHTS entries of { time, character, from, to, price, duration, journey }.
-- `journey` is the startTime of the split-ticket journey the flight was a leg of. When that
-- journey becomes a trip, its legs leave the list (the trip stands for them), so the list holds
-- the direct flights. stats.flightsCount/copperSpent/airTime count every flight; splitFlights/
-- splitCopperSpent/splitAirTime the legs of completed trips (direct = all - split).
local _, ns = ...

ns.TRIP_WINDOW = 300 -- seconds after landing at a stop to buy the onward ticket
ns.MAX_RECENT_TRIPS = 20
ns.MAX_RECENT_FLIGHTS = 20

local function IndexOf(list, value, after)
  for i = (after or 0) + 1, #list do
    if list[i] == value then
      return i
    end
  end
  return nil
end

-- The journey to show a hint for: landed at a stop, onward ticket not bought yet, still in time.
function ns.PendingJourney(now)
  local j = SmartFlightCharDB and SmartFlightCharDB.journey
  if j and j.at and j.landedAt and now - j.landedAt <= ns.TRIP_WINDOW then
    return j
  end
  return nil
end

-- The next node on the journey's route after the stop the player is at.
function ns.NextStop(j)
  local pos = j.at and IndexOf(j.path, j.at)
  return pos and j.path[pos + 1] or nil
end

-- The NPC ID in a creature's GUID ("Creature-0-1-2-3-<npcID>-<spawn>"), or nil.
function ns.NpcID(guid)
  if type(guid) ~= "string" then
    return nil
  end
  local kind, id = string.match(guid, "^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
  if kind == "Creature" then
    return tonumber(id)
  end
  return nil
end

-- The journey that flies on by itself when the map opens at its stop (Fly on at stops is on and
-- the trip was started or continued with Go), while the player is at that stop; else nil.
function ns.FlyOnJourney(now)
  local j = ns.PendingJourney(now)
  if j and j.autoFly and SmartFlightDB.settings.autoFly then
    return j
  end
  return nil
end

function ns.DropJourney()
  SmartFlightCharDB.journey = nil
end

-- A leg of the journey wasn't timed (landing missed, or logged out in the air): the trip's time
-- difference can't be trusted.
function ns.InterruptJourney()
  local j = SmartFlightCharDB and SmartFlightCharDB.journey
  if j then
    j.interrupted = true
  end
end

-- A ticket from -> to was bought for `price`. `suggestion` is the split route shown in the
-- tooltip whose first stop is `to` (or nil), with finalDestination, path, directPrice and
-- directTime. Returns "continued", "started" or nil.
function ns.OnTicketBought(from, to, price, now, suggestion)
  local j = ns.PendingJourney(now)
  if j and j.at == from then
    local pos = IndexOf(j.path, from)
    if pos and IndexOf(j.path, to, pos) then
      j.paid = j.paid + (price or 0)
      j.tickets = j.tickets + 1
      j.flown[#j.flown + 1] = to
      j.to, j.at, j.landedAt = to, nil, nil
      return "continued"
    end
  end
  SmartFlightCharDB.journey = nil

  if suggestion and suggestion.path[1] == from and suggestion.path[2] == to and suggestion.directPrice then
    SmartFlightCharDB.journey = {
      path = suggestion.path,
      finalDestination = suggestion.finalDestination,
      directPrice = suggestion.directPrice,
      directTime = suggestion.directTime,
      flown = { from, to },
      paid = price or 0,
      tickets = 1,
      to = to,
      startTime = now,
    }
    return "started"
  end
  return nil
end

-- A flight from -> to ended at `now`. price: what the ticket cost (nil if unknown); duration:
-- seconds in the air (nil if the landing wasn't seen). Call before ns.OnArrived for the landing.
function ns.RecordFlight(from, to, price, duration, now, character)
  local j = SmartFlightCharDB and SmartFlightCharDB.journey
  local entry = {
    time = now,
    character = character,
    from = from,
    to = to,
    price = price,
    duration = duration,
    journey = (j and j.to == to and not j.at) and j.startTime or nil,
  }
  local stats = SmartFlightDB.stats
  stats.flightsCount = stats.flightsCount + 1
  stats.copperSpent = stats.copperSpent + (price or 0)
  stats.airTime = stats.airTime + (duration or 0)

  local list = SmartFlightDB.recentFlights
  table.insert(list, 1, entry)
  while #list > ns.MAX_RECENT_FLIGHTS do
    table.remove(list)
  end
  return entry
end

-- The newest `max` entries for the window's list: direct flights, split-ticket trips or both
-- (filter "direct", "split", "all"), newest first. Trip entries have `path`, flights `from`.
function ns.ListEntries(flights, trips, filter, max)
  local out = {}
  local fi, ti = 1, 1
  while #out < max do
    local f = filter ~= "split" and flights[fi] or nil
    local t = filter ~= "direct" and trips[ti] or nil
    if not f and not t then
      break
    end
    if f and (not t or f.time >= t.time) then
      out[#out + 1], fi = f, fi + 1
    else
      out[#out + 1], ti = t, ti + 1
    end
  end
  return out
end

-- The legs of a completed trip leave the flight list and count as split-ticket flights.
local function AbsorbLegs(j, character)
  local stats, list = SmartFlightDB.stats, SmartFlightDB.recentFlights
  for i = #list, 1, -1 do
    local f = list[i]
    if f.journey == j.startTime and f.character == character then
      stats.splitFlights = stats.splitFlights + 1
      stats.splitCopperSpent = stats.splitCopperSpent + (f.price or 0)
      stats.splitAirTime = stats.splitAirTime + (f.duration or 0)
      table.remove(list, i)
    end
  end
end

local function RecordTrip(j, now, character)
  local saved = j.directPrice - j.paid
  local timeDiff = (j.directTime and not j.interrupted) and ((now - j.startTime) - j.directTime) or nil
  AbsorbLegs(j, character)

  local stats = SmartFlightDB.stats
  stats.totalCopperSaved = stats.totalCopperSaved + saved
  if timeDiff and timeDiff < 0 then
    stats.totalTimeSaved = stats.totalTimeSaved - timeDiff
  elseif timeDiff and timeDiff > 0 then
    stats.totalExtraTime = stats.totalExtraTime + timeDiff
  end
  stats.tripsCount = stats.tripsCount + 1

  local entry = { time = now, character = character, path = j.flown, saved = saved, timeDiff = timeDiff }
  local list = SmartFlightDB.recentTrips
  table.insert(list, 1, entry)
  while #list > ns.MAX_RECENT_TRIPS do
    table.remove(list)
  end
  return entry
end

-- The player is at flight master `node` (landed, or opened its map if the landing was missed).
-- Returns "arrived", trip entry when a split trip was completed; "stop", journey when the
-- player is at a stop and may buy the onward ticket; nil otherwise.
function ns.OnArrived(node, now, character)
  local j = SmartFlightCharDB and SmartFlightCharDB.journey
  if not j then
    return nil
  end
  if j.at then
    -- Map opened at the stop after the landing was seen; anywhere else, the trip is off.
    if j.at == node then
      return "stop", j
    end
    SmartFlightCharDB.journey = nil
    return nil
  end
  if j.to ~= node then
    SmartFlightCharDB.journey = nil
    return nil
  end
  if node == j.finalDestination then
    SmartFlightCharDB.journey = nil
    if j.tickets >= 2 then
      return "arrived", RecordTrip(j, now, character)
    end
    return nil
  end
  j.at, j.landedAt = node, now
  return "stop", j
end
