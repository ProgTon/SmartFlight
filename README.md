# SmartFlight

A World of Warcraft addon for **WoW Forever** that finds cheaper or faster flights by splitting a
trip into several tickets, with stopovers.

- Download: [CurseForge](https://www.curseforge.com/wow/addons/smartflight)
- What changed: [CHANGELOG.md](CHANGELOG.md)

## Use

Hover a destination on the flight map to compare the direct flight with split tickets.

- `/sf` (or `/smartflight`) opens the window: flight history, totals and settings.
- `/sf cheapest` and `/sf fastest` choose which split tickets to suggest.
- `/sf debug` shows how each price and time was worked out.

## Game language

The built-in prices and times only work with the English game client. In other languages SmartFlight
still keeps your flight history, but it finds hardly any split tickets.

## Development

Needs the `wow-addon-kit` repository in a sibling folder. Start with [AGENTS.md](AGENTS.md) and
[docs/addon-architecture.md](docs/addon-architecture.md).

## Licence

MIT, see [LICENSE](LICENSE). Bundled data and libraries: [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
