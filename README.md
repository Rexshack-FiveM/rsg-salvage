# rsg-salvage

> **For FiveM for GTA V Enhanced only.** Not tested on a live server.

An underwater salvage job. Players sign up at a dock, take a boat to a search area, dive for wreckage with a sonar and sell what they bring up. The ten search areas and their 96 places on the sea bed are the ones the game uses for its own salvage challenge.

1. Go to a **salvage dock** (dock icon on the map) and sign up with the worker. This makes salvage diver your working job; switch between jobs with `/jobs`.
2. Choose **Start shift**. A boat with a full tank appears in the water by the dock.
3. Get in. The first search area is marked on your map as a blue circle.
4. Drop the anchor (rsg-hud has one) and dive. You wear a tank with 4 minutes of air, which refills at the surface. The panel has an air bar, and with a minute left it tells you to go up and beeps. When it is empty you have one normal breath left to get up.
5. The **sonar** on the panel shows how far the nearest piece is, and pings faster as you get closer. **Hold E** next to a piece to bring it up. An area has 5 pieces.
6. Take the boat to any salvage dock and press **E** at the marker to sell. You can sell before you have found everything, but a full load earns a bonus.
7. The next area follows after a few seconds. `/salvageskip` gives up an area while you have nothing on board.
8. End the shift with the worker, or anywhere with `/salvageshift`. Anything still on board is lost.

You are paid in cash, and some pieces also give **scrap metal** to keep, which the workbench of rsg-inventory turns into lockpicks.

## Install
1. Requires rsg-core 2.11.7 or newer (it adds the `salvage` job). rsg-target, rsg-inventory, rsg-fuel, rsg-economy (1.2.5 adds the wage), rsg-reputation (1.2.2 adds the text) and rsg-anticheat are used when they run. Add `ensure rsg-salvage` to server.cfg after rsg-core.
2. No database tables and nothing to import.
3. If you keep your own rsg-core config, add this to `Config.Jobs`: `salvage = { label = 'Salvage Diver', grades = { [0] = 'Diver' } },`

Settings: `shared/config.lua` (pay, finds, gear, timers) and `shared/locations.lua` (docks and search areas). Language: `setr rsg_locale "en"` (en, de, el, es, fr, ja, nl, pl, pt-br, ro).

See DOCS.md for details.

## Discord log
Uses the shared webhook system of rsg-core, channel `salvage`. Set `set rsg_webhook_salvage "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Logged: new divers (`Config.LogHire`), the end of every shift with pieces and earnings (`Config.LogShift`) and, off by default, every load sold (`Config.LogLoads`).

## Reputation
Every load sold gives 3 points, and 1 extra for a full load. This is honest work, so it raises the Citizen reputation when rsg-reputation is running. Change it with `Config.Reputation`.

## 1.2.0: job centre
With rsg-jobcentre running, signing up sends an application, and finished work counts for the weekly job report. Without it everything works as before. Requires rsg-core 2.16.0.

## Support
- https://buymeacoffee.com/rexshack
- https://rexshack.tebex.store
