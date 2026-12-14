# SmartFlight roadmap

Decisions, open questions and next work. Update this file when a decision is made or a
question is answered. Last updated: 2026-12-14.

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

## Open questions

1. **Price data source.** ✅ Answered 2026-12-14: https://wago.tools/db2/TaxiPath has WoW Forever
   builds (newest seen: `1.60.1.71346`) with `FromTaxiNode`, `ToTaxiNode` and `Cost` (copper) per
   direct flight path. Next: get `TaxiPath` and `TaxiNodes` (IDs → names) for that build, and
   generate built-in segment prices. These are base prices; reputation discounts still apply in game.
2. **Is the game's multi-stop price the sum of the segment prices along the route it picks?**
   If so, split tickets win when the game picks a pricier route, and segment prices would let
   SmartFlight compute every price. Verify against collected prices.
3. **Does fastest mode ever find anything?** With the new time data, check every A→D against
   every stop C: is A→C + C→D + ~15 s (landing, new ticket) < A→D? If never, consider removing it.

## Next: Phase 7 (addon code)

Build on the owner's branch `wip/local-changes` (pushed 2026-12-13). Keep:
`SmartFlight_ForeverData.lua` (InFlight times, per faction), per-faction saved data in
`Database.lua`, `hasUnknownCost` in `Router.lua`, `/sf split`, the debug tooltip.

Fix / do:
- Apply the decisions above (flights only, measured times win, Frequent Flier, plausibility check).
- Migrate v0.7.0 SavedVariables (flat `edges[node]` → `edges[faction][node]`), keeping measured
  times; drop the old flat entries.
- Remove the committed `sync.sh` (use `wow-addon-kit/scripts/deploy.sh`).
- Add `THIRD-PARTY-NOTICES.md` and a credit line in `SmartFlight_ForeverData.lua`.
- Hook Blizzard functions with `hooksecurefunc` instead of replacing them.
- Count savings when the trip finishes, not at first takeoff.
- Panel background via `BackdropTemplate` (verify in game).
- Update tests (faction-aware edges), `.luacheckrc` globals, architecture doc, `CHANGELOG.md`.
- Add `yinfei.luahelper` to unwanted extensions in `.vscode/extensions.json`.
- Run the fastest-mode analysis (open question 3).

## Owner to-do (outside the repos)

- [ ] Check wago.tools for Forever price data (open question 1).
- [ ] VS Code: install Lua by sumneko, disable LuaHelper for SmartFlight.
- [ ] Create `~/.config/wow-addon-kit/deploy.conf` (see kit README) and retire `sync.sh`.
- [ ] Run `flavors/forever/update-api.sh` in `~/repos/wow-addon-kit`.
- [ ] Phase 2: install the WoW Addon API Agents plugin in Claude Code and try it on SmartFlight.
- [ ] After the next release tag: check the CurseForge ZIP contents and changelog, and that the
      GitHub release was created.
