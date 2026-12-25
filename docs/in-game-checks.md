# In-game checks

The record of what was tested in game, and what is still open. Before asking for a test, check
here: a passed check is only asked again when something related changed (owner, 2026-12-19).
Open checks are also listed in the kit's KitProbe window (`/probe`); change them there in the
same change.

Until 2026-12-21 the results were kept in the pull request descriptions (#21, #22, #23); they
are copied here so they survive the merge.

## Results, 2026-12-19 (build 71542, KitProbe run)

| PR | Check | Result |
|---|---|---|
| #21 | 1. Stormwind → Menethil Harbor map, hover Darkshire: the Thelsamar split, about 99c saved | OK ("save 99c est.") |
| #21 | 2. With Frequent Flier: no split saves just 1c | later (Anton doesn't have the perk yet) |
| #21 | 3. `/sf debug` at an unvisited shared flight master stop: discount source `elsewhere` only if one was seen at another shared flight master, else `none` | open |
| #21 | 4. On an alt: a multi-stop onward ticket only the main has opened shows no seen price (`unknown`/`segment`) until the alt opens that map | not needed in game (2026-12-22): `tests/test_pricing.lua` covers prices per character |
| #22 | 1–5 and 4b: offer in the panel and on the map, Go takes off, fly on at stops, clicking the first stop doesn't fly on, Shift skips | OK |
| #22 | Fly-on warning in the Go tooltip and the stop's flight master tooltip | OK |
| #22 | 6. The look: rings (`UI-Taxi-Icon-Highlight`), line and numbers on the right nodes, also on the session's first map open | OK (2026-12-21) |
| #23 | The window's look, the scroll slider, search, the character button's right-click, row tooltips, the 20 old flights under History after `/reload` | OK |

## Changed after that run (need a check)

| PR | Check | Result |
|---|---|---|
| #22 | Hover a destination with no split: the panel and map clear, except on the split's own stops | OK (2026-12-21) |
| #22 | The Go tooltip's new wording | OK (2026-12-21); Anton asked for a clearer Shift line and "Fly On": changed, see below |
| #22 | **Clear:** hover a split, the button under Go reads "Clear"; click it: the hint is back and the map line is gone | OK (2026-12-21) |
| #22 | **Shift-click = Go:** the split tooltip ends "Shift-click: take the split (like Go)"; Shift-click flies to the first stop and flies on there; a plain click flies direct | OK (2026-12-21) |
| #23 | Text on the parchment is readable (dark bands, no faded logo) | OK (2026-12-21); Anton wants the logo back, more visible: changed, see below |
| #23 | "Draw routes on the flight map" off clears the map drawings; tooltips and panel stay | OK (2026-12-21) |
| #23 | Every setting is also in the flight map side panel, and both places stay in step | OK (2026-12-21) |

## Changed on 2026-12-21 (0.9.0, after the quick test)

| Change | Check | Result |
|---|---|---|
| Go tooltip, flight master tooltip and setting note: "To talk to the flight master at a stop without flying on, hold Shift while you talk."; the setting is now "Fly On at stops" | The texts read well | OK (2026-12-21) |
| Logo left of the title | Looked stuck on (Anton's screenshot): replaced, see next row | fail |
| The emblem (cut out, no dark square) at full strength at the bottom of the window's left parchment, under the Trip box | It looks part of the window and doesn't overlap the Trip box | OK (2026-12-21) |
| Hover each setting in the flight map side panel (and Cheapest/Fastest) | Its description shows as a tooltip, the same text as in the window's Settings tab; hovering or clicking the label works like the box | OK (2026-12-21) |

## Review fixes (2026-12-23, not released yet)

Nothing here needs a separate manual test: the automated tests cover the fixes, including those of the second review. What the client
returns can be read from play that is recorded anyway.

| # | Check | Result |
|---|---|---|
| R1 | Undiscovered flight masters are listed as `NONE`. Seen so far: 18 nodes on the Menethil Harbor map (2026-12-19) for a character that could fly to 7 places, and Blizzard's `TaxiFrame.lua` hides `NONE` nodes. With a map open, `/dump TaxiNodeName(1), TaxiNodeGetType(1)` shows one node. Splits only stop at `REACHABLE` nodes, so the fix does not depend on this | open, optional |
| R2 | Rut'theran Village: hovering Auberdine shows "Direct: 0c" | open, only when a character is there |

## Percentages of money and time saved (not released yet)

| # | Check | Result |
|---|---|---|
| P1 | Hover a split: the panel shows a percentage after the saving and after the time difference, and the panel's text and **Saved** line don't overlap a button or setting. The tooltip's percentages are in T1 | OK (2026-12-25, Anton's screenshot of Menethil Harbor → Darkshire) |

## The flight map tooltip in a box (not released yet)

| # | Check | Result |
|---|---|---|
| T1 | Hover a split: "SmartFlight" sits in the top edge of a thin box around all of SmartFlight's text, no line runs through text or outside the tooltip, no text touches the right edge, the coins look like the game's, and a percentage follows the saving and the time difference | OK (2026-12-25, Anton's screenshot of Menethil Harbor → Darkshire). Anton then asked for the percentage right after the amount: "99c (15%) cheaper" |
| T2 | Then hover a destination without a split (the box fits the one line), and something outside the map, such as a bag item (no box) (`/probe` sftip-2) | open |
| T3 | Menethil Harbor map, hover Darkshire (and other splits): the tooltip doesn't cover the drawn route where another side of the flight master is free, and it stays put while the mouse moves on the node. Right after a split whose tooltip moved, a bag item's tooltip is in its usual place, with no box (`/probe` sftip-3) | Route visible at Menethil Harbor → Darkshire: OK (2026-12-25, Anton's screenshot). Jumping and the bag item: open |

## The way a ticket flies: line and times (not released yet)

| # | Check | Result |
|---|---|---|
| L1 | Thelsamar map, `/sf debug`, hover Lakeshire: "Flies: Thelsamar > Ironforge > Stormwind > Lakeshire (game)". "(guess)" there means the game didn't answer `GetNumRoutes` / `TaxiGetNodeSlot` (`/probe` sfline-1) | open |
| L2 | Same map in fastest mode, hover Darkshire: no faster split via Lakeshire (before: "38s (10%) faster") (`/probe` sfline-1) | open |
| L3 | Menethil Harbor map in cheapest mode, hover Darkshire: the green line goes Thelsamar, Ironforge, Stormwind, Darkshire, with rings only on Thelsamar and Darkshire. With `/sf debug` on, the first ticket, which isn't under the mouse, "flies Menethil Harbor > Thelsamar (game)" (`/probe` sfline-2) | open |
