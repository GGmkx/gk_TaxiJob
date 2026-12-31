-- shared config (also sent to clients: never put secrets here)
Config = {}
Config.Framework = 'auto'         -- 'auto' | 'qbcore' | 'qbox'
Config.Locale = 'ja'              -- 'ja' | 'en'
Config.Job = 'taxi'               -- job name. on duty is required
Config.Currency = '￥'            -- shown on the meter, the bill and notifications
Config.Radial = 'auto'            -- 'auto' | 'qb-radialmenu' | 'ox_lib'  (auto: qb-radialmenu if started, else ox_lib)
Config.VehicleKeys = 'auto'       -- 'auto' | 'none' | resource name listed in bridge/vehicle.lua
Config.Fuel = 'auto'              -- 'auto' | 'none' | resource name listed in bridge/vehicle.lua

-- Vehicles that may work as a taxi. Add one line per vehicle.
--   rental = true  : offered at the depot
--   rental = false : not offered, but allowed to work (owned vehicles etc.)
Config.Vehicles = {
  { model = 'taxi', label = 'Taxi', rental = true },
  -- { model = 'your_taxi', label = 'My Taxi', rental = true },
}

Config.Depot = {
  Coords = vector3(894.88, -179.22, 74.7),       -- duty / rental menu
  Radius = 60.0,                                 -- rent and return only inside this distance
  Spawns = {                                     -- the first free one is used
    vector4(909.5, -177.35, 74.22, 238.5),
  },
  Blip = { Enabled = true, Sprite = 198, Color = 5, Scale = 0.8 },
}

Config.Meter = {
  Title = 'TAXI',                 -- logo text on the meter
  Position = 'center-right',      -- 'center-right' | 'top-left' | 'top-right' | 'bottom-left' | 'bottom-right'
  Base = 100,                     -- starting fare
  IncludedKm = 0.0,               -- distance included in the starting fare (0 = the fare rises as soon as you drive)
  PerKm = 80,                     -- added per km after that
  MaxSpeed = 100.0,               -- m/s. faster movement is a teleport and is not charged
}

Config.Billing = {
  Timeout = 30,                          -- seconds the passenger has to choose
  AutoCharge = true,                     -- charge automatically when the passenger does not choose / cannot pay with the chosen one
                                         -- false: leave it unpaid and tell the driver
  AutoChargeOrder = { 'bank', 'cash' },  -- the first one that can pay the full fare is used
}

Config.Npc = {
  Wait = { 10, 30 },              -- seconds until the next customer (min, max). the first one comes at once
  PickupRange = { 200.0, 2500.0 },-- distance from the taxi to the customer (min, max)
  MinTrip = 1000.0,               -- shortest trip, straight line in meters
  MaxDetour = 1.6,                -- charged distance is capped at straight line x this
  PickupTimeout = 600,            -- seconds to reach the customer
  StopDistance = 6.0,             -- stop within this distance of the marker (pickup / drop-off)
  Tip = { Chance = 30, Min = 5, Max = 20 },   -- chance %, tip as % of the fare
  Models = {
    'a_f_y_business_01', 'a_f_y_business_02', 'a_f_y_tourist_01', 'a_f_y_vinewood_01', 'a_f_m_tourist_01',
    'a_m_y_business_01', 'a_m_y_business_02', 'a_m_y_hipster_01', 'a_m_y_vinewood_01', 'a_m_m_business_01',
  },
  Points = {                      -- pickup and destination candidates (roadside, on foot)
    vector4(257.61, -380.57, 44.71, 340.5),
    vector4(-48.58, -790.12, 44.22, 340.5),
    vector4(240.06, -862.77, 29.73, 341.5),
    vector4(826.0, -1885.26, 29.32, 81.5),
    vector4(350.84, -1974.13, 24.52, 318.5),
    vector4(-229.11, -2043.16, 27.75, 233.5),
    vector4(-1053.23, -2716.2, 13.75, 329.5),
    vector4(-774.04, -1277.25, 5.15, 171.5),
    vector4(-1184.3, -1304.16, 5.24, 293.5),
    vector4(-1321.28, -833.8, 16.95, 140.5),
    vector4(-1613.99, -1015.82, 13.12, 342.5),
    vector4(-1392.74, -584.91, 30.24, 32.5),
    vector4(-515.19, -260.29, 35.53, 201.5),
    vector4(-760.84, -34.35, 37.83, 208.5),
    vector4(-1284.06, 297.52, 64.93, 148.5),
    vector4(-808.29, 828.88, 202.89, 200.5),
  },
}
