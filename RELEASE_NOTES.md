# SmartFlight 0.9.0

Full history: CHANGELOG.md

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
