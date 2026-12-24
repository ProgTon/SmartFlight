# Changelog

All notable changes to **SmartFlight** are documented in this file.

## [Unreleased]

### Added

- Money and time saved also show as percentages of what flying direct would have cost or taken: in the flight map tooltip and panel, on split-ticket trips in **History**, and on the all-time totals. A trip logged before 0.9.0, or with an unknown price or time, shows only the amounts; a total that can't compare every trip says how many its percentage covers, or shows no percentage where there is no room to say it.

### Changed

- The **Cheapest / Fastest** mode is gone: every destination now shows both. The tooltip and the panel next to the flight map list the cheapest split and the fastest one, each with its stopovers, price and time against the direct flight. A faster split is shown only when it saves at least 15 seconds. When there is no split, the tooltip says so (when the direct price and time are known).
- When a destination has two different splits, the **scroll wheel** over it switches between them: up for the cheapest, down for the fastest. The marked one (`>`) is drawn on the flight map (cheapest green, fastest blue) and **Shift-click** takes it. SmartFlight remembers your last pick. In the panel each split has its own **Go to …** button.
- The panel grows with its content, so long routes no longer overlap the buttons. Under **Saved** it also shows the time won or lost on your split trips.
- Times of an hour or more show as hours and minutes ("20h 34m" instead of "1234m 5s"), such as your total time in the air.
- Right-clicking the minimap button now opens the window, like a left click. `/sf cheapest` and `/sf fastest` now choose which split destinations with two of them start on. If you had chosen **Fastest**, you still start on the fastest.

### Fixed

- Taking a new split with Shift-click at a stop of another split trip kept the old trip, so Fly On at stops could fly you on toward the old destination. The split you pick now replaces the old trip.
- Shift-click did nothing special on a destination that was also the first stop of the split in the panel: it bought the direct ticket even when the tooltip showed a split. It now takes that destination's own split.
- A split taken before the direct ticket's price had loaded wasn't tracked as a trip, so Fly On at stops didn't work for it.
- Splits no longer stop at flight masters your character hasn't discovered yet. SmartFlight counted every flight master listed on the map as known. This corrects itself the next time you open a flight map.
- Flights that are free, such as Rut'theran Village to Auberdine, show 0c instead of "unknown price", and Fly On at stops works for them.
- When you log out on the way to a stopover and land while away, Fly On at stops no longer buys the next ticket days later: you have 5 minutes after logging in, as after any landing.
- After logging out on the last flight of a split trip and landing while away, the window said "On the way to" the place you had already reached.
- **Not continuing**, or switching off Fly On at stops, now also stops a next ticket that is still waiting for its price. So do **Clear**, closing the flight map and clicking another destination: before, SmartFlight could still buy the old ticket up to 2 seconds later.

## [0.9.0] - 2026-12-21

### Added

- The flight map panel shows the split ticket on the table: the last split you hovered, with its stops, saving and extra time. Hovering one of its stops (to click the first one) keeps it; hovering a destination with no split clears it. A **Clear** button in the panel clears it by hand. **Shift-click** a destination with a split to take the split, as with the **Go** button.
- The split is drawn on the flight map: a green line along the route, numbered rings on the stops and a gold ring on the destination. During a split trip, the rest of the trip is drawn, with your next stop marked **Next**.
- **Go to …** button in the panel: buys the first ticket of the split, or the next ticket of the trip under way. It waits a moment for the ticket's price to load, so your flight log and savings use the real price.
- SmartFlight now keeps **every flight** you take, not only the last 20, in a compact log (about 36 bytes a flight). The 20 recent flights and trips from before are moved into it; older flights weren't kept, but your all-time totals are unchanged. A split-ticket trip now keeps its flights too.
- New look for the SmartFlight window, matching the game's Achievements window, with three tabs:
  - **History**: every flight by month (click a month to open or close it), filters (**All**, **Split tickets**, **Direct**), a character button and a search box for flight master or character names. Click a split-ticket trip to see its flights. Hover a row for the details.
  - **Overview**: all-time totals, this month and last month, your most flown routes and most visited flight masters, and flights per character.
  - **Settings**: each setting with a line on what it does.
- **Fly On at stops** (on by default, in the window's settings): when you talk to the flight master at a stop of a split trip you started with the **Go** button, SmartFlight buys the next ticket for you. To talk to the flight master without flying on, hold Shift while you talk. A trip started by clicking the stop on the map never flies on by itself. The **Go** button's tooltip says so, and at the stop the flight master's tooltip warns that talking to them flies you on (for flight masters you've opened the map at before with SmartFlight).
- **Draw routes on the flight map** setting (on by default): switch it off to keep the flight map free of SmartFlight's lines and rings. The tooltips and the panel next to the map still show the split.
- Every setting is now also in the panel next to the flight map (Fly On at stops, Draw routes on the map, Minimap button, Debug info), in step with the window's Settings tab. Hover a setting there to see what it does.

### Fixed

- Hovering two destinations whose splits start at the same stop no longer tracks the wrong trip: the panel shows which split is on the table.
- No more split-ticket suggestions that "save" a copper or two: those came from rounding each ticket's price (most often with Frequent Flier and a reputation discount). A split now has to save at least 1c per ticket.
- At a flight master both factions use (Booty Bay, Gadgetzan, Everlook, Cenarion Hold and others) that you haven't visited, SmartFlight no longer assumes your faction-city discount: it uses discounts seen at other such flight masters, or full price. Savings through these stops were sometimes overstated.
- Prices of multi-stop tickets are no longer shared between your characters. The game's route, and so the price, depends on which flight masters a character knows, so a price an alt saw could be wrong. Single flight paths are still shared. Each character collects its own multi-stop prices again as it opens flight maps.

## [0.8.0] - 2026-12-16

### Added

- SmartFlight window (`/sf`, or **More** on the flight map panel): the flight under way (any flight, or your split-ticket trip), with a countdown to landing when you've flown that route before, or roughly when it lands otherwise, your recent flights and settings. Movable, closes with Escape.
- Every flight is logged, not only split-ticket trips: the window lists your recent flights with a filter (**All**, **Split tickets**, **Direct flights**) and shows totals for the selected filter: flights taken, gold spent and time in the air, or what split tickets saved. A split-ticket trip is one line. A flight SmartFlight couldn't time (you logged out in the air, or landed during a loading screen) is listed as "tracking interrupted".
- Minimap button (left-click: window, right-click: switch mode) and Titan Panel / LibDataBroker support showing what you've saved. Hide the minimap button in the window.
- The flight map panel shows your next ticket during a split-ticket trip, with a **Not continuing** button.
- Built-in flight times for both factions on WoW Forever, from the InFlight addon (MIT; see `THIRD-PARTY-NOTICES.md`).
- Built-in flight path prices from the game's own data, so split tickets can be suggested before you've visited every flight master.
- Reputation discounts: SmartFlight works out your discount at each flight master from the prices on its map, and uses your standing with the flight master's faction where it knows it.
- Frequent Flier (Legacy perk) support: prices and flight times are adjusted for characters that have it.
- Tooltips mark split-ticket prices as `(est.)` when the discount at a stop is guessed.
- At a flight master you haven't visited, SmartFlight assumes the reputation discount you get elsewhere instead of full price, so split-ticket savings through new stops are no longer hidden or understated.

### Changed

- Split-ticket suggestions are always on: the "Split tickets" checkbox and `/sf split` are removed. They were meant to switch off stops along the game's own route, which never save money and are never suggested.
- Flights only: boats, zeppelins, the Deeprun Tram and walks are removed, with their panel checkboxes and `/sf boat`, `/sf zeppelin`, `/sf tram`, `/sf walk`.
- Flight times you measure always win over built-in times and are kept per faction. Implausible measurements are ignored.
- Split-ticket trips are counted only when they happen: after you buy the onward ticket at the stop (within 5 minutes) and arrive. Savings use the prices you actually paid. `/sf cancel` is gone.
- Your last 20 split-ticket trips (route, saved, time difference) and last 20 direct flights (route, price, flight time) are kept, for all your characters.
- No chat messages except replies to `/sf` shortcuts; `/sf debug` logs what SmartFlight does.
- `/sf` opens the window instead of printing stats.
- A `/reload` during a flight no longer loses its measured flight time.
- SavedVariables are migrated: measured flight times are kept, old stored prices are re-collected.

### Fixed

- Flights weren't timed: the game still reports you on the taxi at the moment you land. SmartFlight now checks again for a few seconds until you're off.
- Logging out in the air and back in while still flying no longer records a flight time that includes the time you were offline.
- Some flights showed a cost of 0c: the game can report a price of 0 right after the flight map opens. SmartFlight now reads the price again when you hover a destination or buy a ticket, never stores a price of 0, and shows "unknown price" until the real one is known.
- A flight ticket that couldn't be bought (e.g. not enough money) no longer records a wrong flight time or starts a split-ticket trip: SmartFlight waits until you're actually in the air.
- SmartFlight no longer replaces Blizzard's flight map functions; it hooks them, which avoids taint.
- The side panel background uses `BackdropTemplate` when the client has it.

## [0.7.0] - 2026-12-09

### Changed

- Improved flight tooltip layout with clearer sections for Direct flights and Split Ticket routes (`Cost`, `Time`, `Stop`, and cost difference indicators).
- Refined travel-time status labels so unmeasured routes show `Unknown` instead of `est.`, and split-ticket routes with missing leg times display `(partial, missing leg time)`.

## [0.6.0]

- Added default `waitTime` buffers for non-flight transport modes (`120s` for boats and zeppelins, `45s` for Deeprun Tram) and automatic migration for existing saved edges in `Database.lua`.
- Updated `Router.lua` (`SmartFlight_GetLegMetrics` and `SmartFlight_FindOptimalPath`) so `Fastest` mode includes `waitTime` in route weights and total time while skipping edges without known travel time.
- Separated direct flight details from suggested split-ticket routes in the flight map tooltip (`Core.lua`), displaying `Time:` (including `waitTime` and `Unknown time` fallback) under both sections and clarifying layover stops (`Stop: ... (new ticket)`).

## [0.5.0]

- Added a compact flight map side panel (`SmartFlightTaxiPanel`) next to `TaxiFrame` for toggling `Cheapest` / `Fastest` modes, transport toggles (`Boats`, `Deeprun Tram`, `Zeppelins`), and viewing total saved copper.
- Added custom addon logo integration on the flight map panel (`logo.tga` / `.toc` metadata updates).
- Added a fallback tooltip status line showing direct cost and estimated/exact flight time even when no faster or cheaper multi-hop detour applies.

## [0.4.0]

- Expanded `Database.lua` across Eastern Kingdoms and Kalimdor (Alliance & Horde), including flight paths, boats, zeppelins, the Deeprun Tram, and connecting walks.
- Added `/sf export` to print learned exact flight routes (`isEstimated = false`) to chat for easy database contribution.

## [0.3.0]

- Added automatic flight duration tracking upon landing and multi-hop layover reminders/trip tracking.
- Integrated multi-hop route comparisons, cost/time differences, and `(est.)` / `(exact)` tags into the flight map tooltip.

## [0.2.0]

- Added Dijkstra-based multi-hop pathfinding and support for `cheapest` and `fastest` optimization criteria plus transport toggles (`/sf`).

## [0.1.0]

- Initial SmartFlight addon setup and _WoW Forever_ (v1.60.1) compatibility fixes (`## Interface` set to `16001`, Lua modulo compatibility, and `ADDON_LOADED` event handling).
