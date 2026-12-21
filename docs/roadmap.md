# SmartFlight roadmap

Decisions, open questions and next work. Update this file when a decision is made or a
question is answered. Last updated: 2026-12-17 (accuracy fixes: rounding, shared flight masters, per-character multi-stop prices).

## Goal

On the flight master map, hovering a destination shows whether a **split ticket** (fly to a
stop, buy a new ticket onward) is cheaper than the direct flight, how much it saves, and how
much time it costs.

## Decisions

| Date | Decision |
|---|---|
| 2026-12-13 | **Flights only.** Remove boats, zeppelins, Deeprun Tram and walks (data, settings, toggles, `/sf` commands, panel checkboxes). |
| 2026-12-13 | **Fastest mode stays** (may be revisited after the analysis below). |
| 2026-12-14 | **Built-in flight times come from InFlight** (MIT, https://github.com/LudiusMaximus/InFlight). Ship its copyright notice and license text in `THIRD-PARTY-NOTICES.md`. |
| 2026-12-14 | **Measured times always win.** Built-in times only fill gaps and never overwrite a time the player measured. Implausible measurements (under ~10 s, or over 2× the built-in time) are ignored. |
| 2026-12-14 | **Times are stored without the Frequent Flier boost.** Forever's Legacy perk "Frequent Flier" (per character) makes flights 20% faster. Divide measured times by the boost factor before storing; multiply when showing. Same approach as InFlight (`InFlight:FrequentFlierFactor`). |
| 2026-12-14 | **Prices are collected by players** (from each flight master map they open) unless a built-in source is found. Live prices always win over stored ones (reputation discounts change prices per character). |
| 2026-12-14 | **Built-in segment prices from the game's `TaxiPath` table** (wago.tools, Forever build) as estimates; live prices still win. |
| 2026-12-14 | **Frequent Flier = 50% cheaper and 20% faster** (spell 1225490 in the Forever client data: "You receive a 50% discount on all flight paths, and your flight path mount flies 20% faster"). Prices and times are stored without it and applied per character. |
| 2026-12-14 | **Reputation discounts are applied per flight master** using the step order in "Price model" below, and corrected by what's seen in game. |
| 2026-12-16 | **The game charges the sum of the segment prices along the route it flies** (confirmed in game: Thelsamar → Southshore 5s 94c = (330 + 330) × 0.9 via Menethil Harbor; via Ironforge as split tickets 99c + 2s 97c). Splitting along the game's own route saves nothing; savings come from a cheaper chain of flight masters. Older versions' "split on every trip" were guessed or zero prices. |
| 2026-12-16 | **Remove the "Split tickets" checkbox and `/sf split`.** Meant to switch off stops along the game's own route, which never save money; it had become an off switch for the main feature. |
| 2026-12-16 | **At a flight master never visited, estimate the discount from those seen elsewhere** (marked est.) instead of assuming full price. |
| 2026-12-17 | **Accuracy fixes, no new features** (Anton): ignore split savings under 1c per ticket (rounding); unvisited shared flight masters (both factions fly there) borrow discounts only from other shared ones; multi-stop list prices are per character, single flight paths stay account-wide. Next candidates from the same review: cache the route search per map open (hover cost) and check in game whether reputation and Frequent Flier multiply and how the game rounds. |
| 2026-12-17 | **The split on the table** (Anton): the last split hovered is shown in the flight map panel with a **Go to <stop>** button and drawn on the map (line, numbered stops, gold destination). One offer per map; hovering its first stop keeps it. Replaces remembering routes per first stop. |
| 2026-12-17 | **Fly on at stops** (Anton, like RestedXP's auto-flight): at a stop of a split trip, opening the map buys the next ticket. Setting `autoFly`, on by default; holding Shift while talking to the flight master skips it. Only for trips whose ticket was bought with the **Go** button (review 2026-12-17: a click on the first stop can be a plain flight there, and flying on bought a ticket the player didn't want). |
| 2026-12-15 | **Log every flight, not only split-ticket trips.** The window has one list with a filter (All / Split tickets / Direct flights); a split trip is one line; totals follow the filter. Last 20 of each kind, account-wide. |
| 2026-12-17 | **Keep every flight, and redesign the window** (Anton: "see all flights ever taken, but not in a long list rendered from the start"). Compact log without a practical limit (cap 50,000); window in the Countless/Achievements look with tabs Overview / History / Settings; History draws reused rows over the whole log, by month, with filters, character and search; split trips open to their legs. Proposal: https://claude.ai/artifact/JGHvaHUbffPKjozXLVSVGg |

## Open questions

1. **Price data source.** ✅ Answered 2026-12-14: https://wago.tools/db2/TaxiPath has WoW Forever
   builds (newest seen: `1.60.1.71346`) with `FromTaxiNode`, `ToTaxiNode` and `Cost` (copper) per
   direct flight path. Next: get `TaxiPath` and `TaxiNodes` (IDs → names) for that build, and
   generate built-in segment prices. These are base prices; reputation discounts still apply in game.
2. ✅ Answered 2026-12-16: yes, along the route it flies, which isn't always the cheapest
   (Thelsamar → Southshore via Menethil Harbor). **Is the game's multi-stop price the sum of the segment prices along the route it picks?**
   If so, split tickets win when the game picks a pricier route, and segment prices would let
   SmartFlight compute every price. Verify against collected prices:
   `lua5.1 tools/check_prices.lua <SavedVariables/SmartFlight.lua>` compares every seen multi-stop
   list price with the segment sums along the cheapest route and the route with fewest stops.
   The 0.7.0 built-in costs can't answer this: most were estimates. Only the three Stormwind prices
   that look seen in game (Ironforge 45, Darkshire 297, Menethil Harbor 342, all × 0.9) match, and
   they match both routes. If the game always picks the cheapest route, split tickets only save
   money where discounts differ between flight masters; if it picks fewest stops (or shortest
   distance), they also save where a longer chain is cheaper (e.g. Booty Bay → Ironforge: 680 in
   2 legs vs 600 in 4).
3. **Does fastest mode ever find anything?** ✅ Answered 2026-12-14: yes. With the InFlight times
   and 15 s per stop, a stop beats the game's route for 36/479 Horde and 46/450 Alliance routes
   (e.g. Astranaar → Talrendis Point → Ratchet saves 10 min). Some wins may exist only because the
   times were recorded by characters who didn't know a newer flight master. Fastest mode stays.
4. **How do reputation and Frequent Flier discounts combine** (multiply or add), and is the
   reputation discount from the flight master's faction? Check with the debug tooltip.

## Price model (Phase 7)

Facts:
- The game charges for a flight at the flight master where the ticket is bought. Base prices per
  direct path (one segment) are in the client's `TaxiPath` table.
- Evidence from v0.7.0 data suggests a multi-stop flight costs the **sum of the segment prices
  along the route the game picks**, times the discount (Stormwind→Menethil 342 = (50 + 330) × 0.9).
  To verify in game (open question 2).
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
- A time the player measured always wins; built-in (InFlight) times only fill gaps.
- Ignored measurements: under 10 s, or over 2× the built-in time.
- Each split-ticket stop adds 15 s (landing, new ticket).
- The game only routes through flight masters the character knows, so built-in game-route times
  can differ per character; measured times are the reliable ones.

## Phase 7 (addon code): written, needs in-game testing

Branch `feat/split-tickets-v2` (built on the owner's `wip/local-changes`). Done: the decisions and
price/time models above; namespace `ns` instead of globals; built-in prices generated into
`SmartFlight_Prices.lua`; `3242` → Tainted Foothills; SavedVariables v2 with migration (see
`docs/addon-architecture.md`); `hooksecurefunc` hooks; savings counted on arrival; landing via
`PLAYER_CONTROL_GAINED`; panel with `BackdropTemplate`; flights only; tests; LF line endings
(`.gitattributes`).

Next: test in game with the checklist in PR #6, then answer open questions 2 (with
`tools/check_prices.lua`) and 4 (debug tooltip).

Flight master factions (`tools/node_factions.csv`) **can't be generated from client data**: the
Forever client's `Creature`/`CreatureDifficulty` tables (wago.tools) only hold a few hundred
creatures and nothing links a flight master NPC to a taxi node. Add factions by hand when known
(e.g. from in-game `/sf debug` observations); until then, discounts seen at each flight master cover it.

Follow-ups done (stacked on PR #6): `logo.tga` saved as 32-bit uncompressed; the timed flight is
kept across `/reload` (`SmartFlightCharDB.flight`).

## Owner to-do (outside the repos)

- [ ] Check wago.tools for Forever price data (open question 1).
- [ ] VS Code: install Lua by sumneko, disable LuaHelper for SmartFlight.
- [ ] Create `~/.config/wow-addon-kit/deploy.conf` (see kit README) and retire `sync.sh`.
- [ ] Run `flavors/forever/update-api.sh` in `~/repos/wow-addon-kit`.
- [ ] Phase 2: install the WoW Addon API Agents plugin in Claude Code and try it on SmartFlight.
- [ ] After the next release tag: check the CurseForge ZIP contents and changelog, and that the
      GitHub release was created.
