# SmartFlight architecture

Describes the code of the next version (0.9.0 plus `CHANGELOG.md` `[Unreleased]`). Update it in the same
change as the code it describes. Price and time rules are explained in `docs/roadmap.md`
("Price model", "Time model").

## Purpose

When a player hovers a destination on the flight master map, show whether a **split ticket**
(flying to a stop, then buying a new ticket onward) is cheaper than the direct flight, how
much money it saves and how much time it costs.

That is the core. Fastest mode, trip detection, flight timing, stats and the side panel are
secondary. SmartFlight supports **flights only** (no boats, zeppelins, tram or walks).

## Files and load order

From `SmartFlight.toc` (Interface `16001`, WoW Forever). All files share the addon namespace
table `ns` (`local addonName, ns = ...`); nothing but SavedVariables and slash commands is global.

The TOC first loads four libraries from `libs/`: LibStub, CallbackHandler-1.0, LibDataBroker-1.1
and LibDBIcon-1.0. They are **not in the repo**: the CurseForge packager fetches them
(`.pkgmeta` `externals:`), and `../wow-addon-kit/scripts/deploy.sh` builds with the same packager
for in-game tests. Without them only `Broker.lua` does nothing.

| File | Role | In `ns` |
|---|---|---|
| `SmartFlight_ForeverData.lua` | Built-in flight times per faction (from InFlight, MIT) | `DefaultTimes` |
| `SmartFlight_Prices.lua` | **Generated** by `tools/generate_prices.py`: base price per direct flight path, flight master factions | `SegmentPrices`, `NodeFactions` |
| `Database.lua` | SavedVariables setup and migration, time and list-price storage | `InitDB`, `GetTime`, `RecordTime`, `GetListPrice`, `RecordListPrice`, `GetSegmentPrice`, `Destinations`, `PlayerSide`, `CountSaved` |
| `Pricing.lua` | Frequent Flier, reputation discounts, price of a leg | `HasFrequentFlier`, `RefreshFrequentFlier`, `SpeedFactor`, `PerkPriceFactor`, `GetReaction`, `ReputationFactor`, `ObserveDiscount`, `LegPrice` |
| `Trips.lua` | Split-ticket trip detection and flight totals. Pure: names, prices and times come in as arguments | `OnTicketBought`, `OnArrived`, `LandingMissed`, `RecordFlight`, `PendingJourney`, `FlyOnJourney`, `NextStop`, `NpcID`, `InterruptJourney`, `DropJourney` |
| `History.lua` | The flight log (every flight and trip, compact strings) and what the window shows from it: list rows by month, overview figures. Pure except `date()` | `InitHistory`, `LogFlight`, `LogTrip`, `JourneyLegs`, `HistoryItems`, `HistoryRows`, `HistorySummary`, `HistoryCharacters`, `ShortName`, `TripDirect`, `SplitSums`, `SavedPercent`, `TimePercent` |
| `Router.lua` | Route search (Dijkstra), and the time of a ticket that flies through other flight masters. Pure: everything comes in as functions | `FindRoute`, `SplitSaving`, `TicketTime` |
| `UI.lua` | Formatting and frame helpers; picks templates only if `DoesTemplateExist` says the client has them | `FormatMoney`, `FormatTime`, `Percent`, `Template`, `CreateBackdropFrame`, `CreateButton`, `CreateCheck` |
| `MapOverlay.lua` | Draws a split route on the flight map (a line along the way each ticket flies, numbered rings on stops, gold ring on the destination) on SmartFlight's own frame over `TaxiFrame` | `ShowRouteOnMap`, `ClearRouteOnMap`, `RouteSegments` |
| `MapTooltip.lua` | SmartFlight's part of a destination's flight map tooltip: the lines, and the box around them with the title in its top edge (own frame, child of `GameTooltip`) | `AddMapTooltip`, `PlaceMapTooltip`, `HideMapTooltipBox` |
| `Core.lua` | Events, hooks, map scan, what the tooltip says, the split on the table (offer), flight map side panel with Go button, flight timing, `/sf` | `RefreshUI`, `BuyWhenPriced`, `StopWaitingPurchase` |
| `Window.lua` | The SmartFlight window in the Achievements/Statistics look (as Countless): tabs Overview / History / Settings on the left with the flight or trip under way below them; the History and Overview lists draw a fixed set of reused rows | `ToggleWindow`, `GetWindow`, `RefreshWindow`, `TripStatus`, `TotalsText`, `RowText`, `OverviewRows` |
| `Broker.lua` | LibDataBroker object (Titan Panel and other display addons) and LibDBIcon minimap button | `InitBroker`, `RefreshBroker`, `HasMinimapButton`, `SetMinimapButtonShown` |

`tools/` (not shipped, see `.pkgmeta`) holds the downloaded client tables (`tools/data/`), the
flight master → faction table (`tools/node_factions.csv`) and the generator.

## Data

Node names are the flight master name **before the first comma** (`"Stormwind, Elwynn"` →
`"Stormwind"`). Built-in data uses the same names; a name mismatch breaks the link between live
and built-in data. Sides are `"Alliance"` and `"Horde"` (`UnitFactionGroup`).

- `ns.DefaultTimes[side][from][to] = { cost = 0, time = seconds }`: whole flights as the game
  routes them (may include stops), without speed boosts. `cost` is unused.
- `ns.SegmentPrices[side][from][to] = copper`: base price of one **direct** flight path, before
  discounts.
- `ns.NodeFactions[side][node] = factionID`: only flight masters whose faction is known.

Built-in data is read at lookup time and **never copied into SavedVariables**, so it can't
overwrite measured data.

## SavedVariables (schema version 2)

| Variable | Scope | Content |
|---|---|---|
| `SmartFlightDB.version` | account | `2` |
| `SmartFlightDB.routes[side][from][to]` | account | `time` (measured, without Frequent Flier) and `listPrice` (seen, without discounts; route search uses it only for single flight paths) |
| `SmartFlightDB.flightMasters[npcID]` | account | flight master node name, learned from `UnitGUID("npc")` when its map opens (for the fly-on warning on its tooltip) |
| `SmartFlightDB.standingDiscount[reaction]` | account | price factor seen for a reputation standing (calibrates the built-in table) |
| `SmartFlightDB.settings` | account | `optimizeFor` (`"cheapest"`/`"fastest"`), `debugMode`, `autoFly` (default on: buy the next ticket of a split trip at a stop), `mapDrawings` (default on: the map overlay), `listFilter` (`"all"`/`"split"`/`"direct"`), `windowTab` (`"overview"`/`"history"`/`"settings"`), `window` (saved position), `minimap` (LibDBIcon: `hide`, `minimapPos`) |
| `SmartFlightDB.stats` | account | split trips: `totalCopperSaved`, `totalTimeSaved`, `totalExtraTime`, `tripsCount`; every flight: `flightsCount`, `copperSpent`, `airTime`; legs of completed split trips: `splitFlights`, `splitCopperSpent`, `splitAirTime` (direct = every flight − split legs) |
| `SmartFlightCharDB.knownNodes` | character | flight masters this character can use: node type `CURRENT` or `REACHABLE` on the last map that listed them (any stop of a split from a flight master is `REACHABLE` there, since the game sells tickets over several flight paths). Corrected for every listed node each time a map opens (up to 0.9.0 undiscovered ones were saved too) |
| `SmartFlightCharDB.discounts[node]` | character | reputation price factor seen at that flight master |
| `SmartFlightCharDB.listPrices[from][to]` | character | list price seen for a ticket over more than one flight path (the game's route, and so the price, depends on the flight masters the character knows) |
| `SmartFlightCharDB.flight` | character | the flight being timed: `from`, `to`, `price` (paid), `startTime` (`time()`), `speedFactor`, `expected` (flight time known at take-off) and `expectedExact` (it was measured by the player): the window counts down to an exact landing (a `C_Timer.After` chain once a second, only while the window is open) and shows "lands around" for a built-in one, `interrupted` (logged in mid-air: not timed); kept across sessions until the flight is listed |
| `SmartFlightCharDB.journey` | character | a possible split trip under way (see `Trips.lua`): route, direct price/time, nodes flown, money paid, tickets, where it's at, `autoFly` (a ticket was bought with Go or Shift-click) |
| `SmartFlightDB.history` | account | the flight log since 0.9.0, kept for good (safety cap `MAX_HISTORY` = 50,000 flights, oldest dropped first): `nodes` and `chars` (names stored once), `flights` (oldest first, one string each: `"time|from|to|price|duration|char|tag"`, indexes into `nodes`/`chars`, empty price/duration when unknown; tag `j<startTime>` = leg of a journey under way or given up, `t<id>` = leg of trip `id`), `trips` (`[id] = "time|char|saved|timeDiff|n1>n2>…"`), `nextTrip`. About 36 bytes a flight. Replaces `recentFlights`/`recentTrips` (last 20 each), which `InitHistory` moves in once (old trips without legs) |

**Migration** (`InitDB`, when `version < 2`): v0.7.0's flat `edges[from][to]` keeps only
measured flight times (`isEstimated == false`, mode flight) where the side is unambiguous from
the built-in data; the unreleased per-faction `edges[side]` is dropped (its times had been
overwritten by built-ins). Then `edges` and the removed `allow*` settings are deleted.

## Event and hook flow

1. **`ADDON_LOADED`** → `ns.InitDB()`, then `hooksecurefunc` on `TaxiNodeOnButtonEnter` and
   `TakeTaxiNode`. Chat message only if times were migrated.
2. **`TAXIMAP_OPENED`** → `ScanTaxiMap()`: creates the side panel once, re-reads Frequent Flier,
   records the nodes a ticket can be bought to as known (the map also lists undiscovered ones, as `NONE`; Blizzard's
   `TaxiFrame.lua` hides them) and every node's map index → name, finds the current node and every
   `REACHABLE` node, reads their live prices, then `ns.ObserveDiscount` (reputation factor here
   from the one-segment destinations; stores list prices) and `ArrivedAt` (in case the landing
   was missed). `TaxiNodeCost` can return 0 right after the map opens (seen in game: Darkshire 0
   at `TAXIMAP_OPENED`, 639 on hover), so a price of 0 means "not loaded yet" (except on a flight
   path that is free in the built-in prices, such as Rut'theran Village ↔ Auberdine): it isn't used or
   stored, and prices are read again on hover and when a ticket is bought.
3. **Hover** (hook after Blizzard's `TaxiNodeOnButtonEnter`): re-reads the live prices (and
   re-observes the discount if one changed), works out the direct price and time,
   runs `ns.FindRoute`, and if a route with stops beats the direct flight in the current mode
   (cheapest: `ns.SplitSaving`, which needs at least 1c saved per ticket, since each ticket's
   price can be off by under 1c from rounding),
   passes the stops, cost and time difference to `ns.AddMapTooltip`, and makes it the **offer** (the
   split on the table: one per map, shown in the side panel and drawn on the map), unless the
   hovered node is the current offer's first stop (hovering it to click it keeps the offer).
   Also remembers the hovered button per node index, for the map overlay. Debug mode adds
   per-leg sources. Ends with `GameTooltip:Show()` and `ns.PlaceMapTooltip`. The offer is cleared when a map opens or
   closes (`TAXIMAP_CLOSED`) and when the mode changes.
4. **Click** (hook after `TakeTaxiNode`): remembers the ticket and checks `UnitOnTaxi("player")`
   every 0.5 s (`C_Timer.After`) for up to 5 s, as InFlight does. The hook runs even when buying
   fails (not enough money), and take-off isn't immediate. The ticket's split is the one Go or
   Shift-click took (`buyingSplit`, even if the offer changed while its price loaded), else the offer if
   the clicked node is its first stop. A direct price that loaded after the hover is filled in here.
5. **Take-off** (`UnitOnTaxi` true): stores the flight in `SmartFlightCharDB.flight` (`from`, `to`,
   start time from `time()`, speed factor), so a `/reload` in the air keeps it. Then
   `ns.OnTicketBought` (see "Split-ticket trips"). No take-off within 5 s: nothing is recorded.
   A newer click replaces a ticket still waiting.
6. **`PLAYER_CONTROL_GAINED`** with a flight stored → `WatchLanding` checks `UnitOnTaxi` every
   0.5 s for up to 5 s (it is still true at the event, seen in game), and once it's false →
   landing: `ns.RecordTime`
   (ignored if under 10 s or over 2× the built-in time), then `ArrivedAt` → `ns.OnArrived`.
7. **`PLAYER_ENTERING_WORLD`** with a stored flight and `not UnitOnTaxi("player")` → the landing
   happened during a loading screen or while logged out: the measurement is dropped, and the 5 minutes
   to buy a split trip's next ticket start now (`ns.LandingMissed`; also for a trip that 0.9.0 left
   without a stored flight).
8. **`MODIFIER_STATE_CHANGED`** (Shift) and **`UPDATE_MOUSEOVER_UNIT`** (the fly-on warning): see "UI".

## Split-ticket trips

A trip is counted only once it has happened, so clicking a stop never starts anything the
player didn't mean:
1. Hovering a destination that shows a split suggestion makes it the offer (see flow step 3). Hovering a destination
   with no split clears the offer, unless it is one of the offer's own stops (Anton, 2026-12-19).
2. Buying a ticket to the offer's first stop (map click or the panel's Go button) starts a `journey` (price paid = live price).
3. Landing at the stop: `"stop"` → no chat message. The flight map panel shows "Next ticket: …"
   with a **Not continuing** button, the next ticket's tooltip gets a line, and the window shows
   "Continuing to D?".
4. Buying a ticket at the stop to a later node on the route within 5 minutes (`TRIP_WINDOW`)
   continues it, unless the player took another split there with Go or Shift-click (`chosen`), which
   starts a new journey. Any other ticket, landing elsewhere, or waiting longer drops it.
5. Landing at the final destination with at least two tickets bought → `"arrived"`: saved =
   direct price seen at the start − prices paid; time difference = actual door-to-door time −
   direct flight time. Added to `stats` (also when negative) and the flight log.

**Flight log.** Every landing (`OnFlightEnded`), and every flight whose landing was missed
(`PLAYER_ENTERING_WORLD`), is added to the flight log and the flight totals before the trip
check. A flight is logged without a time (shown as "tracking interrupted") when its landing was
missed, or when the player logged in mid-air (`PLAYER_ENTERING_WORLD` with `isInitialLogin`
while `UnitOnTaxi`; a `/reload` keeps the measurement). Either also marks the journey
`interrupted`, so a split trip gets no time difference. A flight on a journey's current leg is tagged with the journey.
When the journey becomes a trip, its tagged legs (same character, since the journey started) are
tied to the trip (`t<id>`) and counted as split legs: the trip's row stands for them and opens to
show them. Legs of a journey that is dropped stay direct flights.

**History list.** `HistoryItems` decodes the log once per change (cached by a revision counter):
direct flights and trips (with their legs), newest first. `HistoryRows` turns them into rows for
the filter, character and search: a month header (flights and gold that month; the newest month
open, others closed, all open while searching), then flights and trips; an open trip adds its
legs. The window keeps the rows in a table and draws `visibleRows` reused row frames from an
offset (mouse wheel: 3 rows, slider), so 10,000 flights cost the same frames as 10. Offline
timing on 10,000 flights: decode about 30 ms (once per change), rows about 11 ms, overview about
18 ms.

## Route search

`ns.FindRoute(start, goal, opts)` (Dijkstra) with `opts.neighbors`, `opts.usable` (stops must be
known to the character; the goal always is), `opts.legPrice`, `opts.legTime`, `opts.layover`
(15 s per stop). Cheapest skips legs with no known price; fastest skips legs with no known time.
Ties break on the other measure. Returns `{ path, totalPrice, totalTime, priceUnknown,
priceEstimated, timeUnknown, timeEstimated }`.

In `Core.lua`, neighbors of the start are the live destinations; of other nodes, everything in
`ns.Destinations`. Leg prices come from `ns.LegPrice` (live → seen list price (account-wide for a
single flight path, this character's own for longer tickets) → segment base
price, × reputation factor × Frequent Flier; at a flight master whose discount wasn't seen, the factor
comes from its faction standing, else the median of discounts seen elsewhere in the same group, else 1;
the groups are shared flight masters, where both factions have a flight path (Booty Bay,
Gadgetzan, Everlook, Cenarion Hold...; `ns.IsSharedNode`), and faction flight masters). Leg times from `LegTime`: `ns.GetTime`
(measured → built-in), checked against the ticket's route (below), × `ns.SpeedFactor()`.

**The way a ticket flies** (`TicketRoute` in `Core.lua`). A ticket over several flight paths flies through
flight masters on the way, and which ones depends on those the character knows.
- From the open map's flight master, the game says it: `GetNumRoutes(index)` flight paths, each between two
  map indexes, `TaxiGetNodeSlot(index, i, isSource)`. An answer that doesn't lead from here to the
  destination isn't used.
- For later tickets (and if the game doesn't answer) it is a guess: the single flight path if there is one,
  else the fastest way through known flight masters. Kept per map opening (`guessedRoutes`).

It is used for the map line and for times: `ns.TicketTime` uses a built-in time only if it fits the sum of the
route's flight paths (up to 30 s + 20 s per flight master passed shorter; also not that much longer when the
route is the game's own). Otherwise the sum is the time, marked `(est.)`. A measured time always wins.
The sum counts landings the ticket doesn't make, so it is a little long: fastest mode suggests nothing when the
direct time is such a sum. Seen 2026-12-25: Thelsamar → Lakeshire, built-in 267 s, flies via Ironforge and
Stormwind (the live price 333 = (110 + 50 + 210) × 0.9), 432 s as a sum.

Covered by `tests/test_router.lua`, `tests/test_pricing.lua` and `tests/test_trips.lua`.
`tests/test_addon_flow.lua` loads every file in the TOC against a stubbed WoW API and runs a
whole split trip (map, tooltip, tickets, landings, window, `/sf`); it proves the pieces fit, not
that the real client behaves like the stubs.

## UI

- **Flight map tooltip** (`MapTooltip.lua`, flow step 3): lines on `GameTooltip` under a
  "SmartFlight" title: the direct flight's time (its price only when it is unknown, 0 or missing
  from the game's own line above), and for a split the stops, price and time, each with its difference to the
  right; what the mode is about comes first. `(est.)` marks prices that rely on a guessed discount, and times added up from flight paths.
  A thin box is drawn around them, anchored to the tooltip's lines (`GetLeftLine`), and hidden when the tooltip is
  cleared or hidden (`HookScript` on `OnTooltipCleared` and `OnHide`), since the whole game shares
  it. If the title's width can't be read, the text shows without the box. Debug lines come after the box.
  **Place** (`PlaceMapTooltip`, after `GameTooltip:Show()`): when a route is drawn, the tooltip goes
  to the corner of the node where it covers the least of it (the game's own place, up and to the
  right, wins a tie), counting that the game pushes tooltips back onto the screen. It uses
  `SetAnchorType("ANCHOR_NONE")` and `SetPoint`; the next `SetOwner` resets that.
- **Flight map side panel** (`SmartFlightTaxiPanel`) next to `TaxiFrame`: mode button; the next
  ticket of a trip under way with a "Not continuing" button, else the offer (destination, stops,
  saving, time difference; the same button reads "Clear" and drops the offer), else a hint to hover a destination; a **Go to <stop>** button that
  calls `TakeTaxiNode` for the next ticket of the trip or the offer's first ticket (the
  `TakeTaxiNode` hook then tracks it like a map click) once that ticket's price has loaded
  (`BuyWhenPriced`: 0.25 s steps; after 2 s it buys anyway, and the flight is logged without a
  price); every setting as checkboxes, each with its description as a tooltip
  (`ns.SETTING_NOTES`, the same text as under it in the window) (Fly On at stops, Draw routes on the map, Minimap button
  when LibDBIcon is loaded, Debug info), the same ones as the window's Settings tab: each click
  calls `ns.RefreshUI()`, which refreshes both; total saved, "More" (opens the window), logo.
- **Map overlay** (`MapOverlay.lua`), unless `mapDrawings` is off (then `RefreshMapRoute` clears
  it; tooltips and the panel are unchanged): the rest of the trip under way, else the offer, as a green
  line along the way each ticket flies (`TicketRoute`; rings only where the player lands), numbered rings on the stops and a gold ring on the destination. During
  a trip, the next stop gets a bigger ring labelled "Next" (e.g. when Fly On at stops is off or
  Shift was held).
  Anchored to the node buttons: the button the hover hook received, else `TaxiButton<index>`.
  Redrawn one frame after `TAXIMAP_OPENED`, since Blizzard may place its buttons after that event.
- **Shift-click a split destination** (= Go): the game buys the direct ticket on any click of a
  node (it calls `TakeTaxiNode` itself), so it can't be caught after the fact. While Shift is
  held (`MODIFIER_STATE_CHANGED`, or already held on hover) over the node whose destination is
  the panel's split, a SmartFlight button (`FULLSCREEN` strata, `SetAllPoints` on the node) covers
  it and takes the click: it buys the offer's first ticket through `BuyWhenPriced`, as Go does
  (so Fly On at stops applies). Its `OnEnter` calls `TaxiNodeOnButtonEnter(node)` to show the
  node's tooltip again; releasing Shift or leaving hides it. The split tooltip says
  "Shift-click to take this route".
- **Fly On at stops** (`autoFly`, window checkbox): when the map opens at a stop of a split trip
  (within the trip window) whose ticket was bought with Go or Shift-click (`journey.autoFly`), and
  Shift isn't held (`IsShiftKeyDown`), `AutoFly` buys the next ticket with `TakeTaxiNode`, as the
  Go button does. It waits (0.25 s steps, up to 2 s) for that ticket's price to load, so the
  trip's saving uses the real price, and gives up otherwise, or when the trip is dropped or the
  setting switched off meanwhile. Every waiting purchase (Go and Shift-click too) also stops when a
  ticket is bought on the map, the map closes, or "Not continuing" or "Clear" is clicked (`buying`). A trip started with a click on the
  map never flies on by itself: the player may only have wanted to go to the stop (hovering the
  offer's first stop keeps the offer, so the click looks the same as choosing the split).
  **Warnings:** the Go button's tooltip says the trip will fly on at its stops (or, with the
  setting off, that the player buys each next ticket). At the stop, the flight master's own
  tooltip gets a line ("Talking to this flight master flies you on to X. Hold Shift …"): on
  `UPDATE_MOUSEOVER_UNIT`, one frame later (after the game fills the tooltip), if the NPC ID in
  `UnitGUID("mouseover")` is the flight master of the stop in `flightMasters`. That table learns
  each flight master from `UnitGUID("npc")` when its map opens, so a flight master never visited
  with SmartFlight gets no line (the Go tooltip still warned). Secret GUIDs are skipped.
- **Window** (`SmartFlightWindow`, `/sf`): movable (position saved), closes with Escape
  (`UISpecialFrames`). Achievements-window art (wood border, parchment, Statistics background,
  banners, striped rows, by texture path as in Countless). Text on the parchment (trip status, History totals,
  setting descriptions) sits on dark bands (black, 60%): grey or white text straight on parchment
  was hard to read in game (2026-12-19). The SmartFlight emblem (`logo-emblem.tga`: `logo.tga`
  without its dark square) sits at full strength at the bottom of the left parchment (Anton,
  2026-12-21: the faint logo was too faint, and the square one beside the title looked stuck on). Left: tab buttons Overview / History /
  Settings (`windowTab`), then the flight or trip under way (with "Not continuing"). History:
  filter buttons, a character button (click: next, right-click: previous), a search box
  (`SearchBoxTemplate` if the client has it), the all-time totals for the filter, and the list
  (row tooltip: full names, price, time, landing date, character). Overview: all-time totals,
  this and last month, top 5 routes and landings, per character, first logged flight. Settings:
  suggestion mode, Fly On at stops, minimap button, debug info, each with a line on what it does. Refreshed by `ns.RefreshUI()` whenever
  trips, settings or the map change.
- **Minimap button** (LibDBIcon) and **data broker** `SmartFlight` (LibDataBroker, type
  `data source`, text "Saved …"), shown by Titan Panel and similar addons. Left-click opens the
  window, right-click switches mode; the tooltip shows savings, mode and the next ticket. The
  window's "Minimap button" checkbox hides it. LibDBIcon can also list SmartFlight in the addon
  menu next to the minimap (`AddonCompartmentFrame`); not enabled.
- **`/sf`, `/smartflight`**: opens the window; shortcuts `cheapest`, `fastest`, `debug`.
- **Chat** only answers `/sf` shortcuts and, in debug mode, logs what SmartFlight does.
- Templates (`BackdropTemplate`, `UIPanelButtonTemplate`, `UICheckButtonTemplate`) are used only if
  `DoesTemplateExist` reports them; otherwise plain frames (no background, text buttons, `[x]`
  checkboxes) are used.

## WoW API used

`CreateFrame`, `hooksecurefunc`, `NumTaxiNodes`, `TaxiNodeGetType`, `TaxiNodeName`, `TaxiNodeCost`,
`TakeTaxiNode`, `GetNumRoutes`, `TaxiGetNodeSlot`, `TaxiNodeOnButtonEnter`, `UnitOnTaxi`, `UnitFactionGroup`, `time`, `C_Timer.After`,
`C_Reputation.GetFactionDataByID`, `C_Traits.GetConfigIDByTreeID`, `C_Traits.GetNodeInfo`,
`Constants.LegacyConsts`, `DoesTemplateExist`, `IsShiftKeyDown`, `UnitName`, `date`, `strtrim`, `GameTooltip`, `TaxiFrame`,
`UIParent`, `DEFAULT_CHAT_FRAME`, `SlashCmdList`, `UISpecialFrames`, `LibStub`,
`UnitGUID`, `issecretvalue`, `C_Texture.GetAtlasInfo`, `C_CurrencyInfo.GetCoinTextureString`,
`GameTooltip:AddDoubleLine`, `NumLines`, `GetLeftLine`
and `SetAnchorType`, `GetScaledRect`;
templates `UIPanelButtonTemplate`, `UICheckButtonTemplate`, `BackdropTemplate`, `SearchBoxTemplate`,
`UIPanelCloseButton`; events `ADDON_LOADED`, `TAXIMAP_OPENED`, `TAXIMAP_CLOSED`, `UPDATE_MOUSEOVER_UNIT`,
`MODIFIER_STATE_CHANGED`, `PLAYER_CONTROL_GAINED`,
`PLAYER_ENTERING_WORLD`.
Templates and `UISpecialFrames` are **not** in the ForeverAPI reference (it lists no XML
templates); `DoesTemplateExist` is. The rest are in the reference.

## Percentages

Money and time saved are also shown as a share of the direct price or time. Nothing extra is
saved: for a logged trip, the direct price is its flights' prices plus the saving, and the direct
time is the trip's duration minus the time difference. Where the log can't tell (trips from
before 0.9.0, unknown price, not timed) only the amounts show.

## Known issues and limits

Sensitive areas first; check these before changing related code.

1. **Onward-leg prices are estimates** unless a list price was seen there and the discount at that
   flight master was measured. Where it wasn't, the discount seen at other flight masters is
   assumed (only from the same group: shared or faction flight masters), which can overstate a
   saving if that flight master's faction gives less. Moonglade has a flight master per faction
   under one name, so it counts as shared. The game only shows live prices where the player stands.
2. **Unverified price rules:** the reputation percentages, whether the discount comes from the flight
   master's faction, and whether reputation and Frequent Flier discounts multiply (question 4).
   `ObserveDiscount` assumes they multiply.
3. **Few flight master factions are known** (`tools/node_factions.csv`: the six capitals), so
   most stops fall back to "seen" or "none".
4. **Take-off and landing detection** assumes `UnitOnTaxi` turns true within 5 s of buying a
   ticket (InFlight relies on the same), and turns false within 5 s of `PLAYER_CONTROL_GAINED` on
   landing (in game it is still true at the event itself), and that `UnitOnTaxi` is true at `PLAYER_ENTERING_WORLD` after a `/reload` in the air.
   Flight times have 1-second precision (`time()`).
5. **Trips need landing detection or a map visit** at each stop and at the end; a trip whose
   final landing is missed is counted only if the player opens the map there.
6. **Templates not in the reference:** checked at runtime with `DoesTemplateExist`; the plain
   fallbacks look basic. The window, its slider and search box looked right in game (2026-12-19,
   `docs/in-game-checks.md`); which of them used the real template wasn't recorded.
7. **Which map is hooked:** only `TaxiFrame`. Confirmed in game (2026-12-19, build 71542):
   `FlightMapFrame` is nil at a flight master (kit `findings.md`).
8. **Titan Panel and the minimap button** work on Forever (seen in game, 2026-12). The data
   broker works with any LibDataBroker display; the minimap button works without one.
9. Built-in times are the game's route time for characters who knew the flight masters InFlight's
   authors knew; characters who know fewer may get longer game routes. `ns.TicketTime` catches the ones that
   are clearly too short; a difference of up to about a minute can still pass. For tickets after the first, the
   route is a guess. A time the player measured before discovering a flight master on a shorter way is kept
   until they fly it again. `GetNumRoutes` and `TaxiGetNodeSlot` exist on Forever (reference), but only
   Blizzard's `Blizzard_FlightMap` uses `TaxiGetNodeSlot`; their answers with `TaxiFrame` need the in-game
   check L1.
10. **Map overlay:** confirmed in game (2026-12-19, build 71542): the node buttons are
    `TaxiButton<index>`, an addon button may call `TakeTaxiNode` (also right at `TAXIMAP_OPENED`
    for "Fly On at stops"), and Shift held while talking to the flight master is still seen.
    The rings (`Interface\\TaxiFrame\\UI-Taxi-Icon-Highlight`), line and numbers look right
    (2026-12-21). A long offer (4+ lines) can overlap the Go button.
11. **English clients only for the built-in data:** the built-in prices and times are found by the
    flight master's English name, and `TaxiNodeName` returns the client's language. On another client
    nothing matches: no discount can be worked out, so no list prices are stored and the cheapest split
    is never found; fastest mode only knows flights the player has timed. `C_TaxiMap.GetAllTaxiNodes`
    (in the reference) lists node IDs, which could replace the names. Planned for later (roadmap, 2026-12-23).
