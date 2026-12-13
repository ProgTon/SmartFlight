# SmartFlight architecture

Describes the code as of v0.7.0. Update it in the same change as the code it describes.

## Purpose

When a player hovers a destination on the flight master map, show whether a **split ticket**
(flying to a stop, then buying a new ticket onward) is cheaper than the direct flight, how
much money it saves and how much time it costs.

That is the core. Everything else (fastest mode, boats/zeppelins/tram, trip reminders,
flight timing, stats, side panel) was added later and is secondary.

**Decision:** SmartFlight will support flights only. Non-flight travel (boats, zeppelins,
tram, walks) is to be removed; until then it's documented here as it exists.

## Files and load order

From `SmartFlight.toc` (Interface `16001`, WoW Forever):

| File | Role | Globals it defines |
|---|---|---|
| `Database.lua` | Built-in route data and SavedVariables setup | `SmartFlight_DefaultData`, `SmartFlight_InitDB`, `SmartFlight_ApplyDefaultWaitTimes` |
| `Router.lua` | Route search (Dijkstra). No UI, no game API calls | `SmartFlight_FindOptimalPath` |
| `Core.lua` | Everything that touches the game: events, map scan, tooltip, side panel, trip tracking, flight timing, `/sf` commands | `SLASH_SMARTFLIGHT1/2`, and **replaces** `TaxiNodeOnButtonEnter`, `TakeTaxiNode` |

Files share data through globals; there is no addon namespace table.

## Data model

A route graph keyed by node name:

```lua
edges[fromName][toName] = {
  cost = 297,          -- copper
  time = 115,          -- seconds in the air/on board; 0 = unknown
  waitTime = 120,      -- seconds waiting before departure (boats/zeppelins 120, tram 45, else 0)
  mode = "flight",     -- "flight" | "boat" | "zeppelin" | "tram" | "walk"
  isEstimated = true,  -- false once the time was measured in game
}
```

Node names are the flight master name **before the first comma** (`TaxiNodeName` gives
`"Stormwind, Elwynn"` → `"Stormwind"`). Built-in data uses the same names, so a mismatch in
names breaks the link between live data and built-in data.

`SmartFlight_DefaultData` holds 23 starting nodes (Eastern Kingdoms and Kalimdor, both
factions): 104 flights, 8 boats, 6 zeppelins, 4 tram rides and 4 walks. **All costs and times
are estimates**, not read from the game.

## SavedVariables

| Variable | Scope | Content |
|---|---|---|
| `SmartFlightDB.edges` | account | the route graph: built-in data merged with what the player has seen |
| `SmartFlightDB.settings` | account | `optimizeFor` (`"cheapest"`/`"fastest"`), `allowBoat`, `allowZeppelin`, `allowTram`, `allowWalk` |
| `SmartFlightDB.stats` | account | `totalCopperSaved`, `totalTimeSaved`, `totalExtraTime`, `tripsCount` |
| `SmartFlightCharDB.knownNodes` | character | set of flight master names this character has seen on a map |
| `SmartFlightCharDB.activeTrip` | character | the split-ticket trip in progress: `finalDestination`, `path`, `nextHop`, `savedCopper`, `timeDiff`, `counted` |

`SmartFlight_InitDB` (on `ADDON_LOADED`) creates missing tables, then adds built-in edges that
aren't in `edges` yet, never overwriting existing ones, then fills missing `waitTime` values.

## Event and hook flow

1. **`ADDON_LOADED` (SmartFlight)** → `SmartFlight_InitDB()`, chat message.
2. **`TAXIMAP_OPENED`** → `ScanTaxiMap()`:
   - creates the side panel once (`SmartFlightTaxiPanel`, anchored to `TaxiFrame`);
   - marks every node on the map as known for this character;
   - finds the current node (`TaxiNodeGetType(i) == "CURRENT"`);
   - for each `REACHABLE` node, stores the **live cost** (`TaxiNodeCost`) in `currentLiveCosts`
     and in `edges[origin][dest]`, keeping any recorded time;
   - if a trip is active, prints the next hop or "arrived".
3. **Hovering a node** → replaced `TaxiNodeOnButtonEnter`: calls Blizzard's original, then adds
   tooltip lines: the direct cost and time, and, if `SmartFlight_FindOptimalPath` finds a route
   with more than one leg that beats the direct one in the current mode, the stops, cost
   difference and time difference. The best route is cached in `hoveredRouteCache`.
4. **Clicking a node** → replaced `TakeTaxiNode`: records the start time and destination. If the
   destination is the first hop of a cached split-ticket route, starts `activeTrip`. Adds the
   trip's savings to `stats` once. Then calls Blizzard's original.
5. **Landing** → an `OnUpdate` script polls `UnitOnTaxi("player")` every frame. When it changes
   from true to false: stores the measured time on `edges[origin][dest]` (`isEstimated = false`),
   and advances or finishes the active trip.

## Route search (`Router.lua`)

`SmartFlight_FindOptimalPath(start, end, knownNodes, liveCosts, criterion)` runs Dijkstra over
`SmartFlightDB.edges`:

- Only nodes in `knownNodes` (plus start and end) are considered.
- Edges whose `mode` is switched off in settings are skipped.
- `liveCosts` replaces the stored cost of first-leg flights from `start`.
- `"cheapest"` weighs by copper; `"fastest"` by `time + waitTime` and skips legs with unknown time.
- Returns `{ path, modes, totalCost, totalTime, hasEstimatedTime, hasMissingTime, usedNonFlight }`
  or `nil`.

Covered by `tests/test_router.lua`.

## UI

- **Tooltip lines** added to `GameTooltip` on hover (see flow step 3).
- **Side panel** (`SmartFlightTaxiPanel`) next to `TaxiFrame`: mode button, Boats / Deeprun Tram /
  Zeppelins checkboxes, total saved copper, logo. Uses `SetBackdrop` only if the frame has it.
- **`/sf`, `/smartflight`**: stats and settings; subcommands `cheapest`, `fastest`, `boat`,
  `zeppelin`, `tram`, `walk`, `export` (prints measured times), `cancel` (clears trip), `debug`.

## WoW API used

`CreateFrame`, `NumTaxiNodes`, `TaxiNodeGetType`, `TaxiNodeName`, `TaxiNodeCost`, `TakeTaxiNode`,
`TaxiNodeOnButtonEnter`, `UnitOnTaxi`, `GetTime`, `GameTooltip`, `TaxiFrame`, `DEFAULT_CHAT_FRAME`,
`SlashCmdList`; events `ADDON_LOADED`, `TAXIMAP_OPENED`. All exist in the ForeverAPI reference;
see `../wow-addon-kit/flavors/forever/` for how to check.

## Known issues and limits

Sensitive areas first; check these before changing related code.

1. **Onward-leg costs are guesses.** The game only reveals live costs from the flight master the
   player is standing at. The cost of every later leg comes from built-in estimates or from
   earlier visits. This limits how accurate the core feature can be.
2. **Tram and walk transfer points are never used** (moot once non-flight travel is removed). Nodes like `"Stormwind (Tram)"` are not
   flight masters, so they're never in `knownNodes`, and Dijkstra skips them. The Deeprun Tram
   option has no effect. (Boat and zeppelin edges only work where both ends share a name with a
   known flight master.)
3. **Blizzard functions are replaced, not hooked.** `TakeTaxiNode` and `TaxiNodeOnButtonEnter`
   are overwritten as globals, which risks taint. Should use `hooksecurefunc`.
4. **Savings are counted at takeoff** of the first hop, even if the trip isn't completed.
5. **Side panel background:** `SetBackdrop` probably isn't available without `BackdropTemplate`
   on Forever, so the panel likely has no background. Needs in-game check.
6. **Which map is hooked:** only `TaxiFrame`. Confirm in game that Forever flight masters don't
   open `FlightMapFrame` instead.
7. **Small bugs:** `directEstimated` in `Core.lua` is unused and always `true`; `best.hasUnknownTime`
   is read but never set; `OnUpdate` polls every frame where events would do;
   `SmartFlightDB.stats` isn't created for an existing DB that lacks it.
8. `logo.tga` is a 24-bit RLE TGA; the plugin validator recommends 32-bit uncompressed.
