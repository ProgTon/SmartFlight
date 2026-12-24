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

## Cheapest and fastest together (2026-12-22, scroll wheel 2026-12-23, not released yet)

In `/probe`, "SmartFlight: cheapest and fastest". Two different splits: Gadgetzan → Everlook as
Horde, Lakeshire → Menethil Harbor as Alliance (built-in data; depends on the flight masters the
character knows). Shift-click passed on 2026-12-21 and is asked again because the code under it
changed.

| # | Check | How | Result |
|---|---|---|---|
| S1 | On a destination with two splits, scroll down and up: the `>` marker and the map line change, the camera doesn't zoom. The panel with two long blocks: nothing overlaps | look | open |
| S2 | Scrolled to fastest, Shift-click: flies to its first stopover, then on to the end | recorded | open |
| S3 | Without Shift, a plain click on a two-split destination flies direct (clicks reach the map through the wheel frame) | recorded | open |
| S4 | Another two-split destination starts on the last pick, also after `/reload` | recorded or look | open |
| S5 | Shift-click on a destination with only a Cheapest block flies to its first stopover; with no split it flies direct | recorded | open |

Settings tab and minimap button (no mode left, right-click opens the window) and Clear are not
asked: covered by the automated tests (the minimap button was tried with stand-in libraries,
2026-12-22).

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
| P1 | Hover a split: the tooltip and the panel show a percentage after the saving and after the time difference, and the panel's text and **Saved** line don't overlap a button or setting (`/probe` sfpct-1) | open |
