# SmartFlight roadmap

Decisions, open questions and next work. Update this file when a decision is made or a
question is answered. Last updated: 2026-12-23 (review of the code and docs; in-game results in `docs/in-game-checks.md`).

## Goal

On the flight master map, hovering a destination shows whether a **split ticket** (fly to a
stop, buy a new ticket onward) is cheaper than the direct flight, how much it saves, and how
much time it costs.

## Decisions

| Date | Decision |
|---|---|
| 2026-12-13 | **Flights only.** Remove boats, zeppelins, Deeprun Tram and walks (data, settings, toggles, `/sf` commands, panel checkboxes). |
| 2026-12-13 | **Fastest mode stays.** Confirmed by open question 3 (2026-12-14): it finds faster routes. |
| 2026-12-14 | **Built-in flight times come from InFlight** (MIT, https://github.com/LudiusMaximus/InFlight). Ship its copyright notice and license text in `THIRD-PARTY-NOTICES.md`. |
| 2026-12-14 | **Measured times always win.** (2026-12-25: except one more than 40 s off the ticket's own route, since times are shared by all characters.) Built-in times only fill gaps and never overwrite a time the player measured. Implausible measurements (under ~10 s, or over 2× the built-in time) are ignored. |
| 2026-12-14 | **Times are stored without the Frequent Flier boost.** Forever's Legacy perk "Frequent Flier" (per character) makes flights 20% faster. Divide measured times by the boost factor before storing; multiply when showing. Same approach as InFlight (`InFlight:FrequentFlierFactor`). |
| 2026-12-14 | **Prices are collected by players** (from each flight master map they open) unless a built-in source is found. Live prices always win over stored ones (reputation discounts change prices per character). |
| 2026-12-14 | **Built-in segment prices from the game's `TaxiPath` table** (wago.tools, Forever build) as estimates; live prices still win. |
| 2026-12-14 | **Frequent Flier = 50% cheaper and 20% faster** (spell 1225490 in the Forever client data: "You receive a 50% discount on all flight paths, and your flight path mount flies 20% faster"). Prices and times are stored without it and applied per character. |
| 2026-12-14 | **Reputation discounts are applied per flight master** using the step order in "Price model" below, and corrected by what's seen in game. |
| 2026-12-15 | **Log every flight, not only split-ticket trips.** The window has one list with a filter (All / Split tickets / Direct flights); a split trip is one line; totals follow the filter. ~~Last 20 of each kind, account-wide.~~ Replaced by "Keep every flight" (2026-12-17). |
| 2026-12-16 | **The game charges the sum of the segment prices along the route it flies** (confirmed in game: Thelsamar → Southshore 5s 94c = (330 + 330) × 0.9 via Menethil Harbor; via Ironforge as split tickets 99c + 2s 97c). Splitting along the game's own route saves nothing; savings come from a cheaper chain of flight masters. Older versions' "split on every trip" were guessed or zero prices. |
| 2026-12-16 | **Remove the "Split tickets" checkbox and `/sf split`.** Meant to switch off stops along the game's own route, which never save money; it had become an off switch for the main feature. |
| 2026-12-16 | **At a flight master never visited, estimate the discount from those seen elsewhere** (marked est.) instead of assuming full price. |
| 2026-12-17 | **Accuracy fixes, no new features** (Anton): ignore split savings under 1c per ticket (rounding); unvisited shared flight masters (both factions fly there) borrow discounts only from other shared ones; multi-stop list prices are per character, single flight paths stay account-wide. Next candidates from the same review: check in game whether reputation and Frequent Flier multiply and how the game rounds (open question 4). Caching the route search was dropped: 0.33 ms per hover, measured offline the same day. |
| 2026-12-17 | **The split on the table** (Anton): the last split hovered is shown in the flight map panel with a **Go to <stop>** button and drawn on the map (line, numbered stops, gold destination). One offer per map; ~~hovering its first stop keeps it~~ hovering a destination with no split clears it, except the offer's own stops (Anton, 2026-12-19). Replaces remembering routes per first stop. |
| 2026-12-17 | **Fly On at stops** (Anton, like RestedXP's auto-flight): at a stop of a split trip, opening the map buys the next ticket. Setting `autoFly`, on by default; holding Shift while talking to the flight master skips it. Only for trips whose ticket was bought with the **Go** button (review 2026-12-17: a click on the first stop can be a plain flight there, and flying on bought a ticket the player didn't want). |
| 2026-12-17 | **Keep every flight, and redesign the window** (Anton: "see all flights ever taken, but not in a long list rendered from the start"). Compact log without a practical limit (cap 50,000); window in the Countless/Achievements look with tabs Overview / History / Settings; History draws reused rows over the whole log, by month, with filters, character and search; split trips open to their legs. Proposal: https://claude.ai/artifact/JGHvaHUbffPKjozXLVSVGg |
| 2026-12-19 | **Option to hide SmartFlight's drawings on the flight map** (Anton, from the Ideas list). A setting turns off the route line, numbered stops, gold destination and "Next"; the tooltip and the side panel offer stay. |
| 2026-12-20 | **Clear button and Shift-click = Go** (Anton): the button under Go reads "Clear" and drops the offer; Shift-clicking a split destination takes the split like Go (the tooltip says so). A plain click still flies direct. Built in #22. |
| 2026-12-19 | **Every setting in the flight map side panel too** (Anton, from the Ideas list), not only in the window's Settings tab: Cheapest/Fastest, Fly On at stops, Minimap button, Debug info and the drawings option. |
| 2026-12-23 | **Other client languages: say it now, support it later** (Anton). The CurseForge text and README say the built-in prices and times need the English client; matching flight masters by ID instead of name comes later. |
| 2026-12-23 | **The review fixes don't depend on PR #30** (Anton isn't sure about showing cheapest and fastest together). They keep the Cheapest/Fastest mode; #30 stays open until Anton decides. |
| 2026-12-25 | **New flight map tooltip** (Anton, picked from drawings): SmartFlight's lines in a thin box with the title set into its top edge, the direct price not repeated, coin icons, differences in plain words. PR #30's two-route tooltip would have to be adapted to it. |
| 2026-12-25 | **The green line follows the way each ticket really flies** (Anton: a straight line from Thelsamar to Lakeshire was confusing, since that ticket flies through Ironforge and Stormwind). Rings only mark where you land. The same flight had a built-in time from a shorter way, so its "faster" split was wrong: times are now checked against the route. |
| 2026-12-25 | **The flight map tooltip keeps off the drawn route** (Anton: it covered the route in a CurseForge screenshot). It goes to the side of the flight master that covers the least of the route, and stays in the game's place when that is as good. |

## Open questions

1. **Price data source.** ✅ Answered 2026-12-14: https://wago.tools/db2/TaxiPath has WoW Forever
   builds (newest seen: `1.60.1.71346`) with `FromTaxiNode`, `ToTaxiNode` and `Cost` (copper) per
   direct flight path. Done: built-in segment prices are generated into `SmartFlight_Prices.lua`.
   These are base prices; reputation discounts still apply in game.
2. **Is a multi-stop price the sum of the segment prices along the game's route?** ✅ Answered
   2026-12-16: yes, along the route the game flies, which isn't always the cheapest (Thelsamar →
   Southshore via Menethil Harbor). See decisions. `tools/check_prices.lua` still compares
   collected prices with segment sums.
3. **Does fastest mode ever find anything?** ✅ Answered 2026-12-14: yes. With the InFlight times
   and 15 s per stop, a stop beats the game's route for 36/479 Horde and 46/450 Alliance routes
   (e.g. Astranaar → Talrendis Point → Ratchet saves 10 min). Some wins may exist only because the
   times were recorded by characters who didn't know a newer flight master. Fastest mode stays.
4. **How do reputation and Frequent Flier discounts combine** (multiply or add), and is the
   reputation discount from the flight master's faction? Check with the debug tooltip.
5. **Support clients in other languages?** The built-in prices and times only match English flight
   master names (architecture, known issue 11). ✅ Answered 2026-12-23 (Anton): say so in the
   description now, support other languages later by matching node IDs. Planned, not started.
6. **Show cheapest and fastest together, without a mode (PR #30)?** Built and reviewed, not merged.
   Open: Anton isn't sure about it (2026-12-23).

## Price model (Phase 7)

Facts:
- The game charges for a flight at the flight master where the ticket is bought. Base prices per
  direct path (one segment) are in the client's `TaxiPath` table.
- A multi-stop flight costs the **sum of the segment prices along the route the game flies**,
  times the discount (confirmed in game 2026-12-16, see decisions).
- Discounts: reputation with the flight master's faction (believed: Friendly 5%, Honored 10%,
  Revered 15%, Exalted 20%; unverified for Forever) and Frequent Flier (50%). Whether they
  multiply or add is unverified.

Storage (account-wide, per faction): prices are stored as **list prices**, i.e. without reputation
and Frequent Flier discounts: `list = live / (reputationFactor × perkFactor)`.

Price of a leg X→Y, first match wins:
1. Live price on the open flight map (only legs from where the player stands). Exact.
2. A list price seen earlier for X→Y (account-wide for a single flight path; for longer tickets only the
   character's own, 2026-12-17), × discount at X × perk factor.
3. The `TaxiPath` base price, if X→Y is a single segment, × discount at X × perk factor.
4. Unknown: the leg isn't used in cheapest mode.

Reputation discount at flight master X (per character), first match wins:
1. Seen at X: median of live ÷ (base × perk factor) over the map's one-segment destinations.
2. X's faction (built-in table, unverified) + the character's standing
   (`C_Reputation.GetFactionDataByID`) → percentage per standing (calibrated from step 1
   observations, else the built-in table).
3. Same with the built-in percentage table.
4. Median of the discounts this character has seen at other flight masters of the same group
   (shared or faction flight masters, 2026-12-17) (est.). Added
   2026-12-16: full price at never-visited stops hid about 1 in 9 real savings and understated the
   rest (Menethil Harbor → Darkshire via Thelsamar showed 39c instead of 99c).
5. No discount (full price), when no discount has been seen anywhere yet.

A route is marked "est." in the tooltip when a leg's price uses a discount from steps 2–4 (the
seen list price and the `TaxiPath` base price are exact list prices; the discount is the guess).
The debug tooltip shows which step was used for each leg.

## Time model (Phase 7)

- Stored times are without Frequent Flier (`stored = measured × 1.2` with the perk).
- A time the player measured wins over a built-in (InFlight) one (exception: last line).
- Ignored measurements: under 10 s, or over 2× the built-in time.
- Each split-ticket stop adds 15 s (landing, new ticket).
- The game only routes through flight masters the character knows, so built-in game-route times
  can differ per character; measured times are the reliable ones. Since 2026-12-25 a time that doesn't fit the
  ticket's own route is replaced by one added up from its flight paths, marked (est.): built-in times more
  than 20 s off, and measured ones more than 40 s off (another character may have flown another way)
  (architecture, "The way a ticket flies").

## Status and next

- **0.8.0 released 2026-12-16** with the price and time models above (the former phase 7 stack,
  PRs #6–#12, #16, #19).
- **0.9.0 released 2026-12-21** (PR #27, tag `v0.9.0`): #21 (split accuracy), #22 (split on the
  map, Go and Clear, Fly On at stops), #23 (every flight kept, window with tabs). Tested in game
  2026-12-19 and 2026-12-21; still open: #21 checks 2–4 (`docs/in-game-checks.md`, `/probe`).
- **Merged 2026-12-23, not released yet:** the review fixes (PR #33, `CHANGELOG.md` `[Unreleased]`).
- **Merged 2026-12-24, not released yet:** savings also shown as percentages (PR #35).
- **Merged 2026-12-25, not released yet:** the new flight map tooltip (PR #36, two decisions of 2026-12-25).
- **On hold:** PR #30 (open question 6).
- **Next:** the open #21 checks, then open question 4 (how discounts combine, and how the game
  rounds), in game.

Flight master factions (`tools/node_factions.csv`) **can't be generated from client data**: the
Forever client's `Creature`/`CreatureDifficulty` tables (wago.tools) only hold a few hundred
creatures and nothing links a flight master NPC to a taxi node. Add factions by hand when known
(e.g. from in-game `/sf debug` observations); until then, discounts seen at each flight master cover it.

## Ideas (written down, not approved to build)

Anton's ideas from the "SmartFlight / Ideas" thread. An idea here is not a go-ahead: it moves to
Decisions when Anton asks for it to be built.

| Date | Idea | Notes |
|---|---|---|
| | _None open._ | |

## Owner to-do (outside the repos)

Machine setup (VS Code, `deploy.conf`, the API download, the plugin) is in the kit's `PLAN.md`
checklist, not repeated here.

- [ ] 0.9.0 (tagged 2026-12-21): check the CurseForge ZIP contents. The file type (release), game
      version, changelog and GitHub release were checked on 2026-12-23.
