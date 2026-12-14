# Third-party notices

## InFlight

The built-in flight times in `SmartFlight_ForeverData.lua` come from InFlight
(https://github.com/LudiusMaximus/InFlight), used under the MIT License:

```
MIT License

Copyright (c) 2009-2024 TotalPackage, 2022 Deranjata, 2025-2026 LudiusMaximus

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## World of Warcraft client data

The built-in flight path prices in `SmartFlight_Prices.lua` are derived from the WoW Forever
client tables `TaxiNodes` and `TaxiPath`, as published by https://wago.tools.
World of Warcraft is a trademark of Blizzard Entertainment, Inc.

## Libraries (fetched when packaging)

The released addon includes these libraries in `libs/`, fetched by the CurseForge packager
(`.pkgmeta` `externals:`). They are not stored in this repository.

| Library | Source | Licence |
|---|---|---|
| LibStub | https://www.wowace.com/projects/libstub | Public domain (stated in `LibStub.lua`) |
| CallbackHandler-1.0 | https://www.wowace.com/projects/callbackhandler (part of Ace3) | Ace3 licence (BSD-style), included with the library |
| LibDataBroker-1.1 | https://github.com/tekkub/libdatabroker-1-1 | No licence file in its repository; made to be embedded in addons |
| LibDBIcon-1.0 | https://www.wowace.com/projects/libdbicon-1-0 | See the project page; made to be embedded in addons |
