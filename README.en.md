# gk_TaxiJob

[日本語](README.md)

Version 1.0.1 / License GPL-3.0

A taxi job for QBCore and QBox. Drive NPC customers, or run the meter and bill real players.
Distance and fare are calculated on the server.

**The default language is Japanese and the default currency is `￥`.** For English, change these two lines in `config.lua`:

```lua
Config.Locale = 'en'
Config.Currency = '$'
```

## 1. Requirements

| Type | Resource |
|:--|:--|
| Required | `ox_lib` / OneSync |
| Framework | `qb-core` or `qbx_core` (detected automatically) |
| Radial menu | `qb-radialmenu` / `qbx_radialmenu` (without them, the ox_lib radial menu is used, Z key by default) |
| Vehicle keys (used if running) | `qb-vehiclekeys` / `qbx_vehiclekeys` / `MrNewbVehicleKeys` / `wasabi_carlock` / `Renewed-Vehiclekeys` |
| Fuel (used if running) | `ox_fuel` / `cdn-fuel` / `ps-fuel` / `lj-fuel` / `LegacyFuel` |

No database changes are needed.

## 2. Start order (server.cfg)

```cfg
ensure ox_lib
ensure qb-core            # or qbx_core
ensure qb-radialmenu      # if you use it
ensure gk_TaxiJob         # after its dependencies
```

- Keep the folder name `gk_TaxiJob`. The event names use it.
- Stop `qb-taxijob` if you run it. Both would answer the same radial menu entries, and their depots are in the same place.

## 3. Job

The job name is `taxi` (`Config.Job`). QBCore has it by default.

```
/setjob [ID] taxi 0
```

## 4. How to play

1. Go to the taxi depot on the map and press **[E]**, go on duty, and rent a taxi. Each driver has one rental. If it is wrecked or left somewhere, renting again removes the old one.
2. Sit in the driver's seat and use the radial menu.

| qb-radialmenu entry | ox_lib entry | What it does |
|:--|:--|:--|
| Work → NPC Mission | NPC calls: ON / OFF | While ON, NPC customers call you. The first one comes at once, later ones after `Config.Npc.Wait` seconds. |
| Work → Start/Stop Meter | Meter: ON / OFF | Once started, the meter also runs while the taxi is empty. It goes back to 0 when a player boards, so nobody pays for the empty part. **Stopping it bills the passengers** (with no passengers it just stops). |
| Work → Show/Hide Meter | none | Shows or hides the meter on your own screen. The fare keeps counting while it is hidden. |
| Cancel ride (only during a ride) | Cancel ride | Cancels the NPC ride. |

The three "Work" entries are part of the default `qb-radialmenu`. If you removed them or changed `Config.Job`, add this to `Config.JobInteractions` in `qb-radialmenu/config.lua` (the key is the job name):

```lua
['taxi'] = {
  { id = 'togglemeter', title = 'Show/Hide Meter', icon = 'eye-slash', type = 'client', event = 'qb-taxi:client:toggleMeter', shouldClose = false },
  { id = 'togglemouse', title = 'Start/Stop Meter', icon = 'hourglass-start', type = 'client', event = 'qb-taxi:client:enableMeter', shouldClose = true },
  { id = 'npc_mission', title = 'NPC Mission', icon = 'taxi', type = 'client', event = 'qb-taxi:client:DoTaxiNpc', shouldClose = true },
},
```

An NPC ride:

1. Follow the route and stop close to the customer. A red marker shows above them within 25 m.
2. When the prompt appears, press **[E] (horn)** to call them into the taxi.
3. Stop near the **red marker** at the destination and press **[E] (horn)**. The customer gets out and you are paid.

Billing a player starts when you stop the meter:

- Stay in the driver's seat.
- One passenger: billed at once.
- Several passengers, or an earlier bill left unpaid: choose who to bill, or end without billing.
- A passenger who does not pay can be billed up to 3 times per ride.
- While passengers still owe a fare and the previous driver is close by, another driver cannot start the meter in that taxi.

The passenger gets a dialog in the middle of the screen and picks bank or cash. Closing it with Esc counts as the left button, which is the first account in `AutoChargeOrder` (bank by default).

## 5. Main settings (config.lua)

### Add vehicles

Add one line per vehicle to `Config.Vehicles`. Models that are not on the server are left out of the rental list.

```lua
Config.Vehicles = {
  { model = 'taxi', label = 'Taxi', rental = true },
  { model = 'your_taxi', label = 'My Taxi', rental = true },      -- offered at the depot
  { model = 'stretch', label = 'Limousine', rental = false },     -- not offered, but an owned one can work
}
```

### Fare

| Setting | Meaning |
|:--|:--|
| `Config.Currency` | Currency symbol on the meter, the bill and notifications |
| `Config.Meter.Base` / `IncludedKm` / `PerKm` | Starting fare / distance included in it (`0.0`: the fare rises as soon as you drive) / price per km after that |
| `Config.Meter.Title` / `Position` | Text on the meter / position on the screen (`center-right` by default) |
| `Config.Npc.StopDistance` | How close (m) you must stop to pick up or drop off |
| `Config.Npc.Tip` | Chance and size of NPC tips |

The whole fare and any tip go to the driver's bank account.

### Automatic charge

```lua
Config.Billing = {
  Timeout = 30,                          -- seconds the passenger has to choose
  AutoCharge = true,                     -- charge automatically when they do not choose or cannot pay with the chosen account
  AutoChargeOrder = { 'bank', 'cash' },  -- the first account that can pay the full fare is used
}
```

- With `AutoCharge = false` the bill stays unpaid and the driver is told.
- Only players who were on board while the driver ran the meter can be billed, and only for the part they rode.
- Passengers are told about the automatic charge when they board.

## 6. Text and colors

- Text: `locales/en.lua` / `locales/ja.lua`, chosen with `Config.Locale`. Add `locales/xx.lua` for another language. Missing keys fall back to English.
- Colors and size: `:root` at the top of `web/style.css`.

## 7. Other key or fuel scripts

Add one line to the `keys` or `fuel` table in `bridge/vehicle.lua`.

## 8. Test

A self-check of the fare math. It is not in the release zip. Get the [GitHub repository](https://github.com/GGmkx/gk_TaxiJob) and run it with Lua 5.4:

```
lua tests/fare_test.lua
```

## 9. License

Copyright (C) 2026 gk_Reon

Released under GPL-3.0. You may use, change and share it. If you share it, keep it under GPL-3.0 and include the source code. There is no warranty. See [LICENSE](LICENSE).

The depot and NPC coordinates come from [qb-taxijob](https://github.com/qbcore-fivem/qb-taxijob) (GPL-3.0).
