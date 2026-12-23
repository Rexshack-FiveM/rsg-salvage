# rsg-salvage documentation

> **For FiveM for GTA V Enhanced only.**

## Overview
An underwater salvage job for players. The server picks the area and the places, decides what each piece is worth, checks positions and pays. The client shows the area, the sonar and the diving gear.

## Requirements
rsg-core 2.11.7 or newer (job `salvage`, Discord channel `salvage`). Optional: rsg-target (without it a marker and the E key are used), rsg-inventory (scrap metal), rsg-fuel, rsg-economy, rsg-anticheat, rsg-reputation.

## A shift
| Stage | What happens |
|---|---|
| `mount` | The boat lies by the dock. The first area comes when the diver gets in |
| `dive` | The area is marked. Pieces are brought up one by one and stay on board |
| `return` | Every piece was found. The load goes to a dock |
| `wait` | The load is sold, or the area was given up or timed out. The next area comes after `NextSeconds`, once the diver is at the wheel |

A shift ends when the diver ends it, changes job, is knocked out, loses the boat, or is out of the boat without finding anything for `IdleSeconds`. The boat is removed 6 seconds later (at once on logout). What is on board is lost; money already earned is kept. After `AreaTimeout` the area and its load are lost too.

## Areas
- Each dock has two search areas. The next area is the one with the most free places, and the last one is only used again when the other is full.
- Two divers never look for the same piece. An area can be shared, and can then hold fewer than `Finds` pieces.
- Selling at another dock moves the diver to the areas of that dock.
- The pieces are drawn for the diver only. They are put on the sea bed when it is less than 9 m below the game's own point.

## Pay
- Each piece is a random kind from `Config.Loot`: `chance` is a weight, `value` its worth in dollars, `scrap` the scrap items that come with it.
- `Pay.perKm` per kilometre from dock to area and back (straight lines times `Pay.routeFactor`). A part load earns that part of it.
- `Pay.full` when every piece was found.
- Scrap goes to the inventory when the load is sold. What does not fit is paid at `ScrapValue` each. One scrap metal weighs 250 g.
- rsg-economy's fare multiplier is applied to all of it. Ledger reason: `job:salvage`.
- With the default settings a full load pays about $130 to $340 (average about $205) and gives about 6 scrap metal. The wage per payday is set in rsg-economy `Config.Payroll.Wages.salvage`.

## Diving gear
Put on in the water and taken off in the boat or on land, during a shift only. `Gear.air` is the time under water in seconds. The game itself allows no more than 50, so the script counts the tank and keeps the player's own breath full while there is air in it. An empty tank leaves one normal breath to surface, then the player drowns as usual. The panel shows the air left as a bar and a time. From `Gear.lowAir` seconds (60) the bar turns striped and the panel says to go up, with one message and a beep every 5 seconds (`Gear.lowAirSound`); a second message says when the tank is empty. If a shift ends under water, the gear stays on until the player is up. `Gear.props` shows the tank and the mask, which other players see too.

## Reputation
Needs rsg-reputation (optional). The points go to its Citizen track; its daily limit of 250 points a track applies to all sources together.
- Every load sold: `load` (3).
- With a full load: `full` (1) extra.
Points are only given after the pay went through. Change them in `Config.Reputation`, or set it to `false` for none.

## Configuration
`shared/config.lua`:
| Option | Purpose |
|---|---|
| `Job`, `Grade`, `OpenHiring` | Job name in rsg-core, grade for new divers, and whether anyone may sign up |
| `CounterDistance`, `UseTarget`, `Npc`, `Command`, `SkipCommand`, `Blip` | The dock worker, rsg-target, commands and map icon |
| `Boat` | Model, plate letters and fuel. The model must be a boat |
| `Gear` | Diving gear (see above) |
| `Finds`, `AreaRadius` | Pieces in one area and the size of the circle on the map |
| `SonarRange`, `SonarSound`, `MarkerRange` | When the sonar picks up a piece, its ping, and when the piece is marked |
| `Reach`, `SalvageSeconds`, `Prop` | Bringing a piece up |
| `Loot`, `ScrapItem`, `ScrapValue`, `Pay`, `PayTo` | What pieces are worth (see above) and the account it goes to |
| `Reputation` | Reputation points (see above) |
| `UnloadRadius` | How close to the dock marker the boat stops to sell |
| `NextSeconds`, `SkipCooldown`, `AreaTimeout`, `IdleSeconds`, `StartCooldown` | Timers in seconds |
| `MaxSpeed` | Fastest believable average speed between two places in m/s |
| `PanelPosition` | `right`, `left`, `top-left` or `top` |
| `LogHire`, `LogShift`, `LogLoads` | Discord log switches |

`shared/locations.lua` holds `Config.Docks` (worker, selling point, areas and boat spaces) and `Config.Areas`. A boat space with a vehicle within 6 m is skipped. A new kind in `Config.Loot` needs a `find_<name>` text in every locale.

## Commands
`/salvageshift` starts a shift at a dock and ends it anywhere (`Config.Command`). `/salvageskip` gives up the current area while nothing is on board (`Config.SkipCommand`).

## Exports
Client: `IsOnShift()`. Server: `IsOnShift(src)`, and `GetDivers()` with the server ids of everyone on a shift.

## Database
None. Nothing to import. A shift is not kept after a logout or restart.

## Security
Position, job, boat and stage are checked on the server for every step. The client only sends the number of its area and of the piece; it sends no positions or amounts. A piece must be worked on for `SalvageSeconds` next to it, outside a vehicle, and is taken off the list before its worth is drawn. A load is closed before it is paid. Moving between places faster than `MaxSpeed` is refused and reported to rsg-anticheat (`salvage_dive`, `salvage_sale`). Signing up and starting a shift need the player at a dock, and shifts and skips have a cooldown.

## Notes
- Check in game: the dock workers, the boat spaces (heading and depth), the selling points, that pieces can be reached, the air time and the sonar sound.
- The Port of Los Santos has a high quay: the boat lies below it.
- Languages: en, de, el, es, fr, ja, nl, pl, pt-br, ro.

## Discord log
Uses the shared webhook system of rsg-core, channel `salvage`. Set `set rsg_webhook_salvage "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Events: `hire`, `shift`, `load` (`Config.LogHire`, `LogShift`, `LogLoads`). Use `/webhooktest salvage` to check it.

## 1.2.0: job centre
With rsg-jobcentre running, signing up sends an application, and finished work counts for the weekly job report. Without it everything works as before. Requires rsg-core 2.16.0.

## Support
https://buymeacoffee.com/rexshack · https://rexshack.tebex.store
