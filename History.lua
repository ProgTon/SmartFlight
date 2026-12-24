-- The flight log: every flight and split-ticket trip, kept for good, plus what the window shows
-- from it (list rows, overview figures). Pure logic: no game API calls except date(), so it is
-- testable outside the game.
--
-- SmartFlightDB.history (account-wide):
--   nodes, chars  names, stored once; flights and trips refer to them by index
--   flights       oldest first, one string per flight: "time|from|to|price|duration|char|tag"
--                 price and duration are empty when unknown. tag: "" for a direct flight,
--                 "j<startTime>" while it is a leg of a split-ticket journey under way (or one
--                 given up: then it counts as direct), "t<trip id>" once that journey became a trip.
--   trips         [trip id] = "time|char|saved|timeDiff|from>stop>...>to" (node indexes; timeDiff
--                 empty when unknown). time is the landing at the final destination.
--   nextTrip      the next trip id
-- A string per entry keeps the SavedVariables file small (about 40 bytes a flight).
-- ns.MAX_HISTORY caps the log as a safety net; a normal player never reaches it.
local _, ns = ...

ns.MAX_HISTORY = 50000

local SEP = "|"
local rev = 0 -- bumped on every change, so cached decodes are rebuilt
local cache -- { rev, history, items, nodeIndex, charIndex }

local function History()
  return SmartFlightDB.history
end

-- Name -> index lookups, rebuilt from the saved lists when the log changes from outside.
local function Indexes(h)
  if cache and cache.history == h and cache.nodeIndex then
    return cache.nodeIndex, cache.charIndex
  end
  local nodeIndex, charIndex = {}, {}
  for i, name in ipairs(h.nodes) do
    nodeIndex[name] = i
  end
  for i, name in ipairs(h.chars) do
    charIndex[name] = i
  end
  cache = { history = h, nodeIndex = nodeIndex, charIndex = charIndex }
  return nodeIndex, charIndex
end

local function IndexOf(h, listName, name)
  local nodeIndex, charIndex = Indexes(h)
  local index = listName == "nodes" and nodeIndex or charIndex
  local i = index[name]
  if not i then
    local list = h[listName]
    list[#list + 1] = name
    i = #list
    index[name] = i
  end
  return i
end

local function Num(s)
  return s ~= "" and tonumber(s) or nil
end

local function Split(s)
  local out, start = {}, 1
  while true do
    local i = string.find(s, SEP, start, true)
    if not i then
      out[#out + 1] = string.sub(s, start)
      return out
    end
    out[#out + 1] = string.sub(s, start, i - 1)
    start = i + 1
  end
end

-- One flight string -> { time, from, to, price, duration, character, journey, trip }.
function ns.DecodeFlight(h, s)
  local p = Split(s)
  local tag = p[7] or ""
  local kind, id = string.sub(tag, 1, 1), tonumber(string.sub(tag, 2))
  return {
    time = tonumber(p[1]) or 0,
    from = h.nodes[tonumber(p[2])] or "?",
    to = h.nodes[tonumber(p[3])] or "?",
    price = Num(p[4]),
    duration = Num(p[5]),
    character = h.chars[tonumber(p[6])],
    journey = kind == "j" and id or nil,
    trip = kind == "t" and id or nil,
  }
end

-- One trip string -> { id, time, character, saved, timeDiff, path }.
function ns.DecodeTrip(h, id, s)
  local p = Split(s)
  local path = {}
  for i in string.gmatch(p[5] or "", "%d+") do
    path[#path + 1] = h.nodes[tonumber(i)] or "?"
  end
  return {
    id = id,
    time = tonumber(p[1]) or 0,
    character = h.chars[tonumber(p[2])],
    saved = tonumber(p[3]) or 0,
    timeDiff = Num(p[4]),
    path = path,
  }
end

local function EncodeFlight(h, f)
  local tag = ""
  if f.trip then
    tag = "t" .. f.trip
  elseif f.journey then
    tag = "j" .. f.journey
  end
  return table.concat({ f.time, IndexOf(h, "nodes", f.from), IndexOf(h, "nodes", f.to), f.price or "",
    f.duration or "", IndexOf(h, "chars", tostring(f.character or "?")), tag }, SEP)
end

local function EncodeTrip(h, t)
  local path = {}
  for i, name in ipairs(t.path) do
    path[i] = IndexOf(h, "nodes", name)
  end
  return table.concat({ t.time, IndexOf(h, "chars", tostring(t.character or "?")), t.saved, t.timeDiff or "",
    table.concat(path, ">") }, SEP)
end

local function Changed()
  rev = rev + 1
end

-- Drops the oldest flights over the cap; a trip goes with its first leg.
local function Trim(h)
  local excess = #h.flights - ns.MAX_HISTORY
  if excess <= 0 then
    return
  end
  for i = 1, excess do
    local tag = Split(h.flights[i])[7] or ""
    if string.sub(tag, 1, 1) == "t" then
      h.trips[tonumber(string.sub(tag, 2))] = nil
    end
  end
  local kept = {}
  for i = excess + 1, #h.flights do
    kept[#kept + 1] = h.flights[i]
  end
  h.flights = kept
end

-- Creates the log, and moves the lists kept before 0.9.0 (last 20 flights, last 20 trips) into it.
function ns.InitHistory(db)
  local h = db.history
  if type(h) ~= "table" or type(h.flights) ~= "table" then
    h = { nodes = {}, chars = {}, flights = {}, trips = {}, nextTrip = 1 }
    db.history = h
  end
  h.nodes = type(h.nodes) == "table" and h.nodes or {}
  h.chars = type(h.chars) == "table" and h.chars or {}
  h.trips = type(h.trips) == "table" and h.trips or {}
  h.nextTrip = tonumber(h.nextTrip) or 1
  cache = nil

  -- Old lists: newest first. Trips lost their legs back then, so they come without legs.
  if type(db.recentFlights) == "table" then
    for i = #db.recentFlights, 1, -1 do
      local f = db.recentFlights[i]
      if type(f) == "table" and type(f.from) == "string" and type(f.to) == "string" then
        h.flights[#h.flights + 1] = EncodeFlight(h, f)
      end
    end
    table.sort(h.flights, function(a, b)
      return (tonumber(string.match(a, "^%d+")) or 0) < (tonumber(string.match(b, "^%d+")) or 0)
    end)
  end
  if type(db.recentTrips) == "table" then
    for i = #db.recentTrips, 1, -1 do
      local t = db.recentTrips[i]
      if type(t) == "table" and type(t.path) == "table" then
        h.trips[h.nextTrip] = EncodeTrip(h, { time = t.time or 0, character = t.character, saved = t.saved or 0,
          timeDiff = t.timeDiff, path = t.path })
        h.nextTrip = h.nextTrip + 1
      end
    end
  end
  db.recentFlights, db.recentTrips = nil, nil
  Trim(h)
  Changed()
end

-- Adds a flight to the log. f: { time, from, to, price, duration, character, journey }.
function ns.LogFlight(f)
  local h = History()
  h.flights[#h.flights + 1] = EncodeFlight(h, f)
  Trim(h)
  Changed()
end

-- The legs of journey `startTime` flown by `character`, newest first, as { index, flight }.
function ns.JourneyLegs(startTime, character)
  local h, legs = History(), {}
  for i = #h.flights, 1, -1 do
    local f = ns.DecodeFlight(h, h.flights[i])
    if f.time < startTime then
      break
    end
    if f.journey == startTime and f.character == character then
      legs[#legs + 1] = { index = i, flight = f }
    end
  end
  return legs
end

-- Adds a completed split-ticket trip and ties its legs to it. t: { time, character, saved,
-- timeDiff, path }. legs: from ns.JourneyLegs. Returns the trip id.
function ns.LogTrip(t, legs)
  local h = History()
  local id = h.nextTrip
  h.nextTrip = id + 1
  h.trips[id] = EncodeTrip(h, t)
  for _, leg in ipairs(legs) do
    leg.flight.journey, leg.flight.trip = nil, id
    h.flights[leg.index] = EncodeFlight(h, leg.flight)
  end
  Changed()
  return id
end

-------------------------------------------------------------------------------
-- What the window shows
-------------------------------------------------------------------------------

-- Every entry, newest first: direct flights { kind = "flight", ...} and trips { kind = "trip",
-- legs = { oldest first } }. Decoded once per change of the log.
function ns.HistoryItems()
  local h = History()
  if cache and cache.history == h and cache.rev == rev and cache.items then
    return cache.items
  end
  local directs, legsOf = {}, {}
  for _, s in ipairs(h.flights) do
    local f = ns.DecodeFlight(h, s)
    if f.trip and h.trips[f.trip] then
      legsOf[f.trip] = legsOf[f.trip] or {}
      table.insert(legsOf[f.trip], f)
    else
      f.kind = "flight"
      directs[#directs + 1] = f
    end
  end
  local trips = {}
  for id, s in pairs(h.trips) do
    local t = ns.DecodeTrip(h, id, s)
    t.kind, t.legs = "trip", legsOf[id] or {}
    trips[#trips + 1] = t
  end
  table.sort(trips, function(a, b)
    return a.time < b.time
  end)
  -- Merge, newest first (both lists are oldest first).
  local items, di, ti = {}, #directs, #trips
  while di > 0 or ti > 0 do
    local f, t = directs[di], trips[ti]
    if f and (not t or f.time >= t.time) then
      items[#items + 1], di = f, di - 1
    else
      items[#items + 1], ti = t, ti - 1
    end
  end
  Indexes(h)
  cache.rev, cache.items = rev, items
  return items
end

-- What flying direct would have cost and taken for a logged trip (a HistoryItems entry), worked
-- out from its flights: price paid + saved, and time from first take-off to last landing minus
-- the difference. nil for whatever the log can't tell: trips without their flights (from before
-- 0.9.0), a flight with an unknown price, a trip that wasn't timed.
function ns.TripDirect(trip)
  local legs = trip.legs
  if not legs or #legs == 0 or #legs ~= #trip.path - 1 then
    return nil, nil
  end
  local price, paid = nil, 0
  for _, leg in ipairs(legs) do
    if not (paid and leg.price) then
      paid = nil
    else
      paid = paid + leg.price
    end
  end
  if paid then
    price = paid + trip.saved
  end
  local duration = nil
  if trip.timeDiff and legs[1].duration then
    duration = trip.time - (legs[1].time - legs[1].duration) - trip.timeDiff
  end
  return price, duration
end

-- Sums over the logged trips whose direct price or time is known, for the all-time percentages.
function ns.SplitSums()
  local items = ns.HistoryItems()
  if cache.sums and cache.sumsOf == items then
    return cache.sums
  end
  local sums = { trips = 0, priced = 0, saved = 0, price = 0, timed = 0, untimable = 0, diff = 0, time = 0 }
  for _, item in ipairs(items) do
    if item.kind == "trip" then
      sums.trips = sums.trips + 1
      local price, duration = ns.TripDirect(item)
      if price then
        sums.priced, sums.saved, sums.price = sums.priced + 1, sums.saved + item.saved, sums.price + price
      end
      if duration then
        sums.timed, sums.diff, sums.time = sums.timed + 1, sums.diff + item.timeDiff, sums.time + duration
      elseif item.timeDiff then
        sums.untimable = sums.untimable + 1
      end
    end
  end
  cache.sums, cache.sumsOf = sums, items
  return sums
end

-- " (18%)" after the all-time money saved. When only some trips can be compared:
-- " (18% on 3 of 5 trips)", or "" with `whole` (places too small for that).
function ns.SavedPercent(stats, whole)
  local sums, total = ns.SplitSums(), stats.tripsCount or 0
  local percent = ns.Percent(sums.saved, sums.price)
  -- A share of the trips that went the other way than the total would only mislead.
  if not percent or (sums.saved < 0) ~= ((stats.totalCopperSaved or 0) < 0) then
    return ""
  elseif sums.priced == total then
    return " (" .. percent .. ")"
  elseif whole or sums.priced > total then
    return ""
  end
  return " (" .. percent .. " on " .. sums.priced .. " of " .. total .. " trips)"
end

-- The same for the net time won or lost. Trips that weren't timed count in neither figure.
function ns.TimePercent(stats)
  local sums, total = ns.SplitSums(), stats.tripsCount or 0
  local percent = ns.Percent(sums.diff, sums.time)
  local net = (stats.totalExtraTime or 0) - (stats.totalTimeSaved or 0)
  if not percent or (sums.diff > 0) ~= (net > 0) then
    return ""
  end
  local timed = total - (sums.trips - sums.timed - sums.untimable) -- logged trips that weren't timed
  if sums.timed == timed then
    return " (" .. percent .. ")"
  elseif sums.timed > timed then
    return ""
  end
  return " (" .. percent .. " on " .. sums.timed .. " of " .. timed .. " trips)"
end

-- Characters in the log, sorted by name.
function ns.HistoryCharacters()
  local seen, out = {}, {}
  for _, item in ipairs(ns.HistoryItems()) do
    local c = item.character
    if c and not seen[c] then
      seen[c] = true
      out[#out + 1] = c
    end
  end
  table.sort(out)
  return out
end

-- The flights an item stands for (a trip: its legs; a trip moved from before 0.9.0 has none).
local function FlightsOf(item)
  if item.kind == "trip" then
    return item.legs
  end
  return { item }
end

local function Matches(item, search)
  if search == "" then
    return true
  end
  local names = item.kind == "trip" and item.path or { item.from, item.to }
  for _, name in ipairs(names) do
    if string.find(string.lower(name), search, 1, true) then
      return true
    end
  end
  return item.character ~= nil and string.find(string.lower(item.character), search, 1, true) ~= nil
end

local function MonthKey(t)
  return date("%Y-%m", t)
end

-- The History list as rows, newest month first. opts:
--   filter    "all" | "split" | "direct"
--   character a character's name, or nil for all
--   search    lower-case text to find in flight master and character names ("" for none)
--   months    [month key] = true/false: open or closed; unset months follow the default
--             (the newest month open, others closed; all open while searching)
--   trips     [trip id] = true while a trip's legs are shown
-- Rows: { kind = "month", key, label, count, spent, open } | { kind = "flight", item, light }
--       | { kind = "trip", item, light, open } | { kind = "leg", item, trip }
function ns.HistoryRows(opts)
  local filter, search = opts.filter or "all", opts.search or ""
  local rows, newest = {}, nil
  local month, light
  for _, item in ipairs(ns.HistoryItems()) do
    local wanted = (filter == "all") or (filter == "split" and item.kind == "trip") or
                       (filter == "direct" and item.kind == "flight")
    if wanted and (not opts.character or item.character == opts.character) and Matches(item, search) then
      local key = MonthKey(item.time)
      if not month or month.key ~= key then
        newest = newest or key
        local open = opts.months and opts.months[key]
        if open == nil then
          open = search ~= "" or key == newest
        end
        month = { kind = "month", key = key, label = date("%B %Y", item.time), count = 0, spent = 0, open = open }
        rows[#rows + 1] = month
        light = true
      end
      for _, f in ipairs(FlightsOf(item)) do
        month.count = month.count + 1
        month.spent = month.spent + (f.price or 0)
      end
      if month.open then
        if item.kind == "trip" then
          local open = opts.trips and opts.trips[item.id] and #item.legs > 0 or false
          rows[#rows + 1] = { kind = "trip", item = item, light = light, open = open }
          if open then
            for _, leg in ipairs(item.legs) do
              rows[#rows + 1] = { kind = "leg", item = leg, trip = item }
            end
          end
        else
          rows[#rows + 1] = { kind = "flight", item = item, light = light }
        end
        light = not light
      end
    end
  end
  return rows
end

-- The short name of a flight master: "Ironforge, Dun Morogh" -> "Ironforge".
function ns.ShortName(name)
  return string.match(name or "", "^([^,]+)") or tostring(name)
end

local function Top(counts, n)
  local list = {}
  for name, count in pairs(counts) do
    list[#list + 1] = { name = name, count = count }
  end
  table.sort(list, function(a, b)
    if a.count ~= b.count then
      return a.count > b.count
    end
    return a.name < b.name
  end)
  local out = {}
  for i = 1, math.min(n, #list) do
    out[i] = list[i]
  end
  return out
end

-- Figures for the Overview, from the log. now: time(). Returns
-- { first, thisMonth = { flights, spent, air }, lastMonth = {...}, routes = top 5 { name, count },
--   places = top 5 landings, characters = { name, flights, spent, air } by flights }.
function ns.HistorySummary(now)
  local thisKey = MonthKey(now)
  local year, month = tonumber(date("%Y", now)), tonumber(date("%m", now))
  local lastKey = month == 1 and string.format("%04d-12", year - 1) or string.format("%04d-%02d", year, month - 1)
  local summary = {
    thisMonth = { flights = 0, spent = 0, air = 0 },
    lastMonth = { flights = 0, spent = 0, air = 0 },
  }
  local routes, places, chars = {}, {}, {}
  for _, item in ipairs(ns.HistoryItems()) do
    for _, f in ipairs(FlightsOf(item)) do
      summary.first = (not summary.first or f.time < summary.first) and f.time or summary.first
      local key = MonthKey(f.time)
      local m = (key == thisKey and summary.thisMonth) or (key == lastKey and summary.lastMonth) or nil
      if m then
        m.flights, m.spent, m.air = m.flights + 1, m.spent + (f.price or 0), m.air + (f.duration or 0)
      end
      local route = ns.ShortName(f.from) .. " > " .. ns.ShortName(f.to)
      routes[route] = (routes[route] or 0) + 1
      local place = ns.ShortName(f.to)
      places[place] = (places[place] or 0) + 1
      local name = f.character or "?"
      local c = chars[name] or { name = name, flights = 0, spent = 0, air = 0 }
      chars[name] = c
      c.flights, c.spent, c.air = c.flights + 1, c.spent + (f.price or 0), c.air + (f.duration or 0)
    end
  end
  summary.routes, summary.places = Top(routes, 5), Top(places, 5)
  summary.characters = {}
  for _, c in pairs(chars) do
    summary.characters[#summary.characters + 1] = c
  end
  table.sort(summary.characters, function(a, b)
    if a.flights ~= b.flights then
      return a.flights > b.flights
    end
    return a.name < b.name
  end)
  return summary
end
