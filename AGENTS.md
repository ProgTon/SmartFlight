# SmartFlight — agent notes

Follow the shared rules in `../wow-addon-kit/AGENTS.md`.

## Setup check (do this first)

This repo depends on the kit repo **in a sibling folder**:

```
<parent>/
├── SmartFlight/      (this repo)
└── wow-addon-kit/    https://github.com/ProgTon/wow-addon-kit
```

1. If `../wow-addon-kit/AGENTS.md` doesn't exist, stop and get the kit before doing anything else:
   - locally: `git clone https://github.com/ProgTon/wow-addon-kit.git ../wow-addon-kit`
   - in a Claude Code cloud session: attach the `ProgTon/wow-addon-kit` repository (it's cloned
     next to this one).
2. If `../wow-addon-kit/vendor/forever/VERSION` doesn't exist, run
   `../wow-addon-kit/flavors/forever/update-api.sh` (downloads the Forever API reference).

Don't work around a missing kit by guessing its rules.

- **Target client:** WoW Forever (`## Interface: 16001`, Lua 5.1). Read
  `../wow-addon-kit/flavors/forever/README.md` before using any WoW API.
- **Architecture:** `docs/addon-architecture.md` — read it first, and update it in the same
  change when behavior, files, SavedVariables or hooks change. Its "Known issues" list is the
  backlog of sensitive areas.
- **Releases:** `docs/release-workflow.md`. A pushed tag publishes to CurseForge.

## Current focus

Decisions, open questions and the next work are in `docs/roadmap.md`. Read it before
starting any task, and update it when a decision is made.

The original feature (on hover, show the cheaper split-ticket route, money saved and time lost)
shipped in 0.8.0. Now: make the existing features work their best; no new features unless the
owner asks.

Decided:
- **Flights only.** Boats, zeppelins, the Deeprun Tram and walking connections are to be
  removed (data, settings, toggles, `/sf` commands, panel checkboxes). Don't fix or extend them.
- ~~Fastest mode stays.~~ **No mode: cheapest and fastest are both shown** (2026-12-22).

Don't extend the other secondary features (stats, trip reminders, side panel) unless asked.

Before changing addon code, check whether the owner has unpushed local work (e.g. an updated
`Database.lua` with measured flight times) and build on it rather than replacing it.

## Checks

```sh
../wow-addon-kit/scripts/check.sh      # syntax, luacheck, LuaLS, plugin validator, tests
lua5.1 tests/test_router.lua           # route-search tests only
../wow-addon-kit/scripts/deploy.sh     # copy to the game for in-game testing
```

`Router.lua` is pure logic: change it with tests. `Core.lua` needs in-game testing.
In-game results and open checks: `docs/in-game-checks.md`.
