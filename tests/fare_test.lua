-- Self-check for shared/fare.lua. Run from the resource folder:  lua tests/fare_test.lua
Config = { Meter = { Base = 100, IncludedKm = 1.0, PerKm = 80, MaxSpeed = 100.0 } }
if not Fare then dofile('shared/fare.lua') end

assert(Fare.Calc(0) == 100)
assert(Fare.Calc(1000) == 100)      -- still inside the starting fare
assert(Fare.Calc(2000) == 180)
assert(Fare.Calc(2505) == 220)      -- 220.4 rounds to 220
assert(Fare.Calc(2510) == 221)      -- 220.8 rounds to 221

Config.Meter.IncludedKm = 0.0       -- the fare rises from the first meters
assert(Fare.Calc(0) == 100)
assert(Fare.Calc(13) == 101)
assert(Fare.Calc(1000) == 180)
Config.Meter.IncludedKm = 1.0

assert(Fare.Step(30, 1) == 30)
assert(Fare.Step(150, 1) == 0)      -- teleport
assert(Fare.Step(150, 2) == 150)    -- same distance over a longer (lagged) tick is fine

print('fare_test: ok')
