-- Checks roadmap open question 2: is a multi-stop ticket's list price the sum of the segment
-- prices along some route? Compares the list prices SmartFlight has seen (SavedVariables) with
-- the sums along the cheapest route and the route with fewest stops.
--
-- Usage, from the repo root:
--   lua5.1 tools/check_prices.lua "<WoW>/_forever_/WTF/Account/<ACCOUNT>/SavedVariables/SmartFlight.lua"

local svPath = arg[1]
if not svPath then
  io.stderr:write("usage: lua5.1 tools/check_prices.lua <path to SavedVariables/SmartFlight.lua>\n")
  os.exit(2)
end

local ns = {}
assert(loadfile("SmartFlight_Prices.lua"))("SmartFlight", ns)
dofile(svPath)
local routes = SmartFlightDB and SmartFlightDB.routes or {}

-- Dijkstra over segments; weight(price) gives the edge weight. Returns sum of prices, stops.
local function search(seg, from, to, weight)
  local dist, sum, hops, done = { [from] = 0 }, { [from] = 0 }, { [from] = 0 }, {}
  while true do
    local node
    for n, d in pairs(dist) do
      if not done[n] and (not node or d < dist[node]) then
        node = n
      end
    end
    if not node or node == to then
      break
    end
    done[node] = true
    for nxt, price in pairs(seg[node] or {}) do
      local d = dist[node] + weight(price)
      if not dist[nxt] or d < dist[nxt] then
        dist[nxt], sum[nxt], hops[nxt] = d, sum[node] + price, hops[node] + 1
      end
    end
  end
  return sum[to], hops[to]
end

local counts = { total = 0, cheapest = 0, fewest = 0, neither = 0 }
for side, bySide in pairs(routes) do
  local seg = ns.SegmentPrices[side] or {}
  for from, dests in pairs(bySide) do
    for to, r in pairs(dests) do
      if r.listPrice and not (seg[from] and seg[from][to]) then
        local cheap, cheapHops = search(seg, from, to, function(p)
          return p
        end)
        local few, fewHops = search(seg, from, to, function(p)
          return 1 + p / 1e6
        end)
        if cheap then
          counts.total = counts.total + 1
          -- List prices are rounded from discounted prices: allow 2% difference.
          local function close(x)
            return x and math.abs(x - r.listPrice) <= math.max(2, x * 0.02)
          end
          local tag = {}
          if close(cheap) then
            counts.cheapest = counts.cheapest + 1
            tag[#tag + 1] = "cheapest"
          end
          if close(few) then
            counts.fewest = counts.fewest + 1
            tag[#tag + 1] = "fewest stops"
          end
          if #tag == 0 then
            counts.neither = counts.neither + 1
            tag[1] = "NO MATCH"
          end
          print(string.format("%-8s %s -> %s: seen %d, cheapest %d (%d legs), fewest stops %d (%d legs): %s", side,
              from, to, r.listPrice, cheap, cheapHops, few or -1, fewHops or -1, table.concat(tag, ", ")))
        end
      end
    end
  end
end

print(string.format("\n%d multi-stop prices: %d match cheapest route, %d match fewest stops, %d match neither",
    counts.total, counts.cheapest, counts.fewest, counts.neither))
