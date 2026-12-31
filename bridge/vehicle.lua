-- Vehicle key / fuel bridge (client). Add your own resource as one line in the tables below.
Vehicle = {}

local function setOwner(_, plate) TriggerEvent('vehiclekeys:client:SetOwner', plate) end

local keys = {
  { 'qbx_vehiclekeys', setOwner },
  { 'qb-vehiclekeys', setOwner },
  { 'MrNewbVehicleKeys', function(veh) exports.MrNewbVehicleKeys:GiveKeys(veh) end },
  { 'wasabi_carlock', function(_, plate) exports.wasabi_carlock:GiveKey(plate) end },
  { 'Renewed-Vehiclekeys', function(_, plate) exports['Renewed-Vehiclekeys']:addKey(plate) end },
}

local function setFuel(name)
  return function(veh) exports[name]:SetFuel(veh, 100.0) end
end

local fuel = {
  { 'ox_fuel', function(veh) Entity(veh).state:set('fuel', 100.0, true) end },
  { 'cdn-fuel', setFuel('cdn-fuel') },
  { 'ps-fuel', setFuel('ps-fuel') },
  { 'lj-fuel', setFuel('lj-fuel') },
  { 'LegacyFuel', setFuel('LegacyFuel') },
}

local function run(list, want, ...)
  if want == 'none' then return end
  for _, entry in ipairs(list) do
    if (want == 'auto' or want == entry[1]) and GetResourceState(entry[1]) == 'started' then
      local ok, err = pcall(entry[2], ...)
      if not ok then print(('^3[gk_TaxiJob] WARN %s: %s^0'):format(entry[1], err)) end
      return
    end
  end
end

---Give the driver keys and a full tank. Does nothing when no supported resource is running.
function Vehicle.Prepare(veh, plate)
  SetVehicleFuelLevel(veh, 100.0)
  run(fuel, Config.Fuel, veh)
  run(keys, Config.VehicleKeys, veh, plate)
end
