-- Fare math. Pure functions (no natives) so tests/fare_test.lua can run them outside FiveM.
Fare = {}

---Distance to add for one tick. A jump faster than MaxSpeed (teleport) counts as 0.
function Fare.Step(meters, seconds)
  if meters > Config.Meter.MaxSpeed * seconds then return 0.0 end
  return meters
end

---Total fare for a distance in meters.
function Fare.Calc(meters)
  local m = Config.Meter
  local extraKm = math.max(0, meters / 1000 - m.IncludedKm)
  return math.floor(m.Base + extraKm * m.PerKm + 0.5)
end
