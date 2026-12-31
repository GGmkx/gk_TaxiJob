-- All decisions (distance, fare, boarding, arrival, payment) are made here from server-side entity positions.
-- Clients only send an action name, a passenger id or a payment method.
local EV = 'gk_TaxiJob:cl:'
local TICK = 1000
local MAX_BILLS = 3   -- unpaid bills per passenger and meter, so a driver cannot keep a dialog on their screen

local drivers = {}    -- [src] = { npc = bool, nextJob = ms, ride = table|nil, meter = table|nil }
local rentals = {}    -- [vehicle] = owner src, or false when the owner left the server
local bills = {}      -- [token] = { driver, target, amount, meter }
local peds = {}       -- [ped] = true, every customer we created
local allowed = {}    -- [model hash] = true
local lastAction = {} -- [src] = ms
local cooldown = {}   -- [src] = nextJob of a driver who went off duty, so toggling duty cannot skip the wait
local billCount = 0

local function warn(msg, ...) print(('^3[gk_TaxiJob] WARN ' .. msg .. '^0'):format(...)) end
local function notify(src, msg, kind) TriggerClientEvent(EV .. 'notify', src, msg, kind or 'inform') end
local function hash(model) return model & 0xFFFFFFFF end   -- natives mix signed and unsigned hashes
local function vec3Of(v) return vector3(v.x, v.y, v.z) end
local function randomOf(list) return list[math.random(#list)] end
local function isOnline(src) return GetPlayerName(src) ~= nil end

---The allowed taxi this player is DRIVING, or nil.
local function taxiOf(src)
  local ped = GetPlayerPed(src)
  if not ped or ped == 0 then return nil end
  local veh = GetVehiclePedIsIn(ped, false)
  if veh == 0 or not allowed[hash(GetEntityModel(veh))] then return nil end
  return GetPedInVehicleSeat(veh, -1) == ped and veh or nil
end

---[vehicle] = { player src, ... }
local function occupants()
  local map = {}
  for _, id in ipairs(GetPlayers()) do
    local ped = GetPlayerPed(id)
    local veh = ped and ped ~= 0 and GetVehiclePedIsIn(ped, false) or 0
    if veh ~= 0 then
      map[veh] = map[veh] or {}
      table.insert(map[veh], tonumber(id))
    end
  end
  return map
end

---Tell the driver's client what to show (radial menu, map blip).
local function sync(src)
  local d = drivers[src]
  local ride = d and d.ride
  TriggerClientEvent(EV .. 'state', src, {
    npc = d ~= nil and d.npc,
    meter = d ~= nil and d.meter ~= nil and not d.meter.ride,
    ride = ride and ride.phase,
    coords = ride and vec3Of(ride.phase == 'riding' and ride.dest or ride.pickup),
  })
end

local function scheduleNext(d)
  d.nextJob = GetGameTimer() + math.random(Config.Npc.Wait[1], Config.Npc.Wait[2]) * 1000
end

-- ------------------------------------------------------------------ money

---The whole amount goes to the driver's bank account.
local function payout(src, amount)
  if amount > 0 and not FW.AddBank(src, amount) then
    warn('driver %d could not receive %d', src, amount)
  end
end

-- ------------------------------------------------------------------ meter

---Send the meter to these players. Not a state bag: the driver's client could rewrite that and show a false fare.
local function publish(m, viewers)
  for _, p in ipairs(viewers) do
    local own = m.state == 'running' and m.riders[p]   -- a passenger sees what they owe themselves
    m.viewers[p] = true
    TriggerClientEvent(EV .. 'meter', p, {
      km = math.floor((own or m.meters) / 10) / 100, fare = own and Fare.Calc(own) or m.fare, billing = m.state == 'billing',
    })
  end
end

local function endMeter(src)
  local d = drivers[src]
  local m = d and d.meter
  if not m then return end
  d.meter = nil
  for p in pairs(m.viewers) do TriggerClientEvent(EV .. 'meter', p, false) end
end

local function startMeter(src, veh, ride)
  local m = {
    veh = veh, ride = ride, state = 'running', meters = 0.0, fare = Fare.Calc(0),
    riders = {},   -- [src] = meters driven while that passenger was on board
    bills = {},    -- [src] = how often that passenger was billed
    viewers = {},  -- everyone who was sent the meter
    last = GetEntityCoords(veh), at = GetGameTimer(),
  }
  drivers[src].meter = m
  publish(m, { src })
end

local function runMeter(src, m, occ, now)
  local pos = GetEntityCoords(m.veh)
  local step = Fare.Step(#(pos - m.last), (now - m.at) / 1000)
  m.last, m.at = pos, now
  if m.state ~= 'running' or taxiOf(src) ~= m.veh then return end

  if m.ride then
    m.meters = m.meters + step
    m.fare = Fare.Calc(math.min(m.meters, m.ride.direct * Config.Npc.MaxDetour))
  else
    -- Each passenger owes only the distance driven while they were on board.
    -- The driver sees the longest of those, or the running total while the taxi is empty.
    local longest
    for _, p in ipairs(occ[m.veh] or {}) do
      if p ~= src then
        if not m.riders[p] and Config.Billing.AutoCharge then notify(p, L('auto_charge_notice'), 'warning') end
        m.riders[p] = (m.riders[p] or 0.0) + step
        longest = math.max(longest or 0.0, m.riders[p])
      end
    end
    m.meters = longest or m.meters + step
    m.fare = Fare.Calc(m.meters)
  end
end

-- ------------------------------------------------------------------ billing

local function closeBill(token)
  local b = bills[token]
  bills[token] = nil
  b.meter.bill = nil
  TriggerClientEvent(EV .. 'billClose', b.target, token)
  return b
end

---Finish a bill exactly once. `method` is nil when the passenger closed the menu or time ran out.
local function settle(token, method)
  if not bills[token] then return end
  local b = closeBill(token)
  if not FW.IsOnDuty(b.driver) then return end   -- nobody to receive the money
  local d = drivers[b.driver]
  if not d or d.meter ~= b.meter then return end   -- that meter was already paid

  local order = {}
  if method then order[1] = method end
  if Config.Billing.AutoCharge then
    for _, account in ipairs(Config.Billing.AutoChargeOrder) do order[#order + 1] = account end
  end

  local paid
  for _, account in ipairs(order) do
    if FW.RemoveMoney(b.target, account, b.amount) then
      paid = account
      break
    end
  end

  if not paid then
    if #order > 0 then notify(b.target, L('cannot_pay', Money(b.amount)), 'error') end
    notify(b.driver, L('unpaid', Money(b.amount)), 'error')
    if b.meter.bills[b.target] >= MAX_BILLS then b.meter.riders[b.target] = nil end
    return
  end

  if d.meter == b.meter then
    endMeter(b.driver)
    sync(b.driver)
  end
  notify(b.target, L('paid_' .. paid, Money(b.amount)), 'success')
  payout(b.driver, b.amount)
  notify(b.driver, L('received', Money(b.amount)), 'success')
end

local function sendBill(src, m, target)
  billCount = billCount + 1
  local token, amount = billCount, Fare.Calc(m.riders[target])
  bills[token] = { driver = src, target = target, amount = amount, meter = m }
  m.bills[target] = (m.bills[target] or 0) + 1
  m.bill, m.state, m.meters, m.fare = token, 'billing', m.riders[target], amount
  TriggerClientEvent(EV .. 'bill', target, token, amount)
  notify(src, L('bill_sent', Money(amount)))
  SetTimeout(Config.Billing.Timeout * 1000, function() settle(token, nil) end)
end

RegisterNetEvent('gk_TaxiJob:sv:pay', function(token, method)
  local src = source
  local b = type(token) == 'number' and bills[token]
  if not b or b.target ~= src then return end
  if method ~= nil and method ~= 'cash' and method ~= 'bank' then return end
  settle(token, method)
end)

-- ------------------------------------------------------------------ NPC rides

local function deletePed(ped)
  peds[ped] = nil
  -- handles are reused: never delete a vehicle or a player that got the number of a customer who is gone
  if DoesEntityExist(ped) and GetEntityType(ped) == 1 and not IsPedAPlayer(ped) then DeleteEntity(ped) end
end

---Let the customer walk away (or get out), then remove them. Ends the meter and the ride.
local function endRide(src)
  local d = drivers[src]
  local ride = d.ride
  d.ride = nil
  if d.meter and d.meter.ride then endMeter(src) end
  if ride.ped and DoesEntityExist(ride.ped) then
    TriggerClientEvent(EV .. 'ped', src, 'leave', NetworkGetNetworkIdFromEntity(ride.ped))
    SetTimeout(10000, function() deletePed(ride.ped) end)
  elseif ride.ped then
    peds[ride.ped] = nil
  end
  scheduleNext(d)
  sync(src)
end

local function loseRide(src)
  endRide(src)
  notify(src, L('ride_lost'), 'error')
end

---One meter per vehicle: whoever drives it now takes over. Returns the locale key of the reason when that is refused.
local function takeOver(src, veh)
  for other, o in pairs(drivers) do
    local m = o.meter
    if other ~= src and m and m.veh == veh then
      if m.bill then return 'bill_busy' end
      -- a fare is still open: only a driver who walked away from the taxi loses it, and never to somebody who owes it
      local near = #(GetEntityCoords(GetPlayerPed(other)) - GetEntityCoords(veh)) < 50.0
      if m.riders[src] or (near and (o.ride or next(m.riders))) then return 'meter_in_use' end
      if o.ride then
        loseRide(other)
      else
        endMeter(other)
        sync(other)
        notify(other, L('meter_stopped'))
      end
    end
  end
end

local function completeRide(src, ride)
  local m = drivers[src].meter
  local fare, meters = m.fare, m.meters
  endRide(src)
  -- driving can never be shorter than the straight line, so this only rejects teleports
  if meters < ride.direct * 0.8 then
    notify(src, L('ride_invalid'), 'error')
    warn('player %d arrived after %.0fm of a %.0fm trip, not paid', src, meters, ride.direct)
    return
  end
  local t, tip = Config.Npc.Tip, 0
  if math.random(100) <= t.Chance then tip = math.floor(fare * math.random(t.Min, t.Max) / 100) end
  payout(src, fare + tip)
  if tip > 0 then
    notify(src, L('ride_paid_tip', Money(fare), Money(tip), Money(fare + tip)), 'success')
  else
    notify(src, L('received', Money(fare)), 'success')
  end
end

local function assignRide(src, d, veh, now)
  local pos = GetEntityCoords(veh)
  local range, near, any = Config.Npc.PickupRange, {}, {}
  for _, p in ipairs(Config.Npc.Points) do
    local dist = #(pos - vec3Of(p))
    if dist >= range[1] then any[#any + 1] = p end
    if dist >= range[1] and dist <= range[2] then near[#near + 1] = p end
  end
  local pickup = #near > 0 and randomOf(near) or #any > 0 and randomOf(any)
  local dests = {}
  for _, p in ipairs(pickup and Config.Npc.Points or {}) do
    if #(vec3Of(pickup) - vec3Of(p)) >= Config.Npc.MinTrip then dests[#dests + 1] = p end
  end
  if #dests == 0 then return scheduleNext(d) end
  local dest = randomOf(dests)
  d.ride = {
    phase = 'pickup', pickup = pickup, dest = dest, direct = #(vec3Of(pickup) - vec3Of(dest)),
    expires = now + Config.Npc.PickupTimeout * 1000,
  }
  sync(src)
  notify(src, L('new_customer'))
end

local function spawnPed(src, ride)
  local c = ride.pickup
  local ped = CreatePed(4, GetHashKey(randomOf(Config.Npc.Models)), c.x, c.y, c.z, c.w, true, true)
  local deadline = GetGameTimer() + 5000
  while not DoesEntityExist(ped) and GetGameTimer() < deadline do Wait(50) end
  if not DoesEntityExist(ped) then
    warn('customer ped could not be created')
    ride.spawning = false
    return
  end
  peds[ped] = true
  if SetEntityOrphanMode then SetEntityOrphanMode(ped, 2) end   -- keep it when its network owner leaves
  if not drivers[src] or drivers[src].ride ~= ride then return deletePed(ped) end   -- cancelled meanwhile
  ride.ped = ped
  TriggerClientEvent(EV .. 'ped', src, 'wait', NetworkGetNetworkIdFromEntity(ped))
end

local function tickRide(src, d, now)
  local ride = d.ride
  local veh = taxiOf(src)
  local pos = veh and GetEntityCoords(veh)
  local stopped = pos ~= nil and ride.lastPos ~= nil and #(pos - ride.lastPos) < 1.0
  ride.lastPos = pos
  -- the driver may honk just before the taxi has fully stopped, so it stays valid for a moment
  local called = ride.called and now - ride.called < 5000

  if ride.ped then
    if not DoesEntityExist(ride.ped) then return loseRide(src) end
    -- health reads 0 until the first client has synced a new ped, so wait until it was seen alive
    if GetEntityHealth(ride.ped) > 0 then ride.alive = true
    elseif ride.alive then return loseRide(src) end
  end

  if ride.phase == 'pickup' then
    if now > ride.expires then return loseRide(src) end
    if not pos then return end
    local dist = #(pos - vec3Of(ride.pickup))
    if not ride.ped and not ride.spawning and dist < 120.0 then
      ride.spawning = true
      CreateThread(function() spawnPed(src, ride) end)
    end
    if ride.ped and called and stopped and dist <= Config.Npc.StopDistance then
      ride.called = nil
      ride.phase, ride.veh, ride.boardBy = 'boarding', veh, now + 25000
      TriggerClientEvent(EV .. 'ped', src, 'enter', NetworkGetNetworkIdFromEntity(ride.ped), NetworkGetNetworkIdFromEntity(veh))
      sync(src)
      notify(src, L('boarding'))
    end

  elseif ride.phase == 'boarding' then
    if not DoesEntityExist(ride.veh) then return loseRide(src) end
    if GetVehiclePedIsIn(ride.ped, false) == ride.veh then
      local refused = takeOver(src, ride.veh)
      if refused then
        notify(src, L(refused), 'error')
        return loseRide(src)
      end
      ride.phase = 'riding'
      startMeter(src, ride.veh, ride)
      sync(src)
      notify(src, L('go_to_dest'))
    elseif #(GetEntityCoords(ride.veh) - GetEntityCoords(ride.ped)) > 30.0 then
      ride.phase = 'pickup'   -- the taxi drove off, the driver can come back
      TriggerClientEvent(EV .. 'ped', src, 'wait', NetworkGetNetworkIdFromEntity(ride.ped))
      sync(src)
    elseif now > ride.boardBy then
      loseRide(src)
    end

  elseif ride.phase == 'riding' then
    ride.outside = GetVehiclePedIsIn(ride.ped, false) ~= ride.veh and (ride.outside or 0) + 1 or 0
    if ride.outside >= 5 then return loseRide(src) end
    if veh == ride.veh and called and stopped and #(pos - vec3Of(ride.dest)) <= Config.Npc.StopDistance then
      completeRide(src, ride)
    end
  end
end

-- ------------------------------------------------------------------ driver lifecycle

---Stop everything this driver is doing (off duty, job change, disconnect).
local function resetDriver(src)
  local d = drivers[src]
  if not d then return end
  for token, b in pairs(bills) do
    if b.driver == src then closeBill(token) end
  end
  if d.ride then endRide(src) end
  endMeter(src)
  cooldown[src] = d.nextJob
  drivers[src] = nil
  sync(src)
end

local function tickDriver(src, d, occ, now)
  if not FW.IsOnDuty(src) then return resetDriver(src) end
  if d.meter then
    if not DoesEntityExist(d.meter.veh) then
      if d.ride then return loseRide(src) end
      if d.meter.bill then closeBill(d.meter.bill) end
      endMeter(src)
      sync(src)
    else
      runMeter(src, d.meter, occ, now)
      publish(d.meter, occ[d.meter.veh] or {})
    end
  end
  if d.ride then
    tickRide(src, d, now)
  elseif d.npc and not d.meter and now >= d.nextJob then
    local veh = taxiOf(src)
    if veh then assignRide(src, d, veh, now) end
  end
end

---Rentals of players who went off duty or left are removed once nobody sits in them.
local function tickRentals(occ)
  for veh, owner in pairs(rentals) do
    if not DoesEntityExist(veh) then
      rentals[veh] = nil
    elseif not occ[veh] and not (owner and FW.IsOnDuty(owner)) then
      rentals[veh] = nil
      DeleteEntity(veh)
    end
  end
end

-- ------------------------------------------------------------------ actions from clients

local actions = {}

function actions.dispatch(src, d)
  if not d.npc and not taxiOf(src) then return notify(src, L('not_in_taxi'), 'error') end
  d.npc = not d.npc   -- nextJob is untouched: the first customer comes at once, but OFF/ON cannot skip the wait after a ride
  sync(src)
  notify(src, L(d.npc and 'dispatch_on' or 'dispatch_off'))
end

---Stopping the meter bills the passengers, so it can return a list to choose from (see actions.bill).
---`finish` = 'end' stops it without a bill.
function actions.meter(src, d, finish)
  if d.ride then return notify(src, L('ride_active'), 'error') end
  if d.meter then
    if d.meter.bill then return notify(src, L('bill_busy'), 'error') end
    if finish ~= 'end' and next(d.meter.riders) then return actions.bill(src, d) end
    endMeter(src)
    sync(src)
    return notify(src, L('meter_stopped'))
  end
  local veh = taxiOf(src)
  if not veh then return notify(src, L('not_in_taxi'), 'error') end
  local refused = takeOver(src, veh)
  if refused then return notify(src, L(refused), 'error') end
  startMeter(src, veh)
  sync(src)
  notify(src, L('meter_started'))
end

---Without a target: bills the only passenger. Returns the list to choose from when there are several,
---or when a bill was not paid, so the driver can also give up.
function actions.bill(src, d, target)
  local m = d.meter
  if not m or m.ride then return notify(src, L('meter_required'), 'error') end
  if m.bill then return notify(src, L('bill_busy'), 'error') end
  if taxiOf(src) ~= m.veh then return notify(src, L('not_in_taxi'), 'error') end
  local list = {}
  for id, meters in pairs(m.riders) do list[#list + 1] = { id = id, fare = Fare.Calc(meters) } end
  if #list == 0 then return notify(src, L('no_passenger'), 'error') end
  if target == nil then
    if #list > 1 or m.state == 'billing' then return list end
    target = list[1].id
  end
  if type(target) ~= 'number' or not m.riders[target] then return notify(src, L('no_passenger'), 'error') end
  sendBill(src, m, target)
end

---The driver honked to pick up or drop off the customer. tickRide checks the distance and that the taxi has stopped.
function actions.call(_, d)
  if d.ride and d.ride.phase ~= 'boarding' then d.ride.called = GetGameTimer() end
end

function actions.cancel(src, d)
  if not d.ride then return end
  endRide(src)
  notify(src, L('ride_cancelled'))
end

local function nearDepot(entity)
  return #(GetEntityCoords(entity) - Config.Depot.Coords) <= Config.Depot.Radius
end

local function rentalOf(src)
  for veh, owner in pairs(rentals) do
    if owner == src and DoesEntityExist(veh) then return veh end
  end
end

local function freeSpawn(ignore)
  local vehicles = GetAllVehicles()
  for _, s in ipairs(Config.Depot.Spawns) do
    local free = true
    for _, v in ipairs(vehicles) do
      if v ~= ignore and #(GetEntityCoords(v) - vec3Of(s)) < 3.0 then free = false break end
    end
    if free then return s end
  end
end

---Returns the network id and plate so the client can add keys and fuel.
function actions.rent(src, d, model)
  if not nearDepot(GetPlayerPed(src)) then return notify(src, L('too_far_depot'), 'error') end
  local old = rentalOf(src)   -- wrecked or left somewhere: replaced below, unless somebody sits in it
  if d.renting or (old and occupants()[old]) then return notify(src, L('already_rented'), 'error') end
  local offered = false
  for _, v in ipairs(Config.Vehicles) do offered = offered or (v.rental and v.model == model) end
  if not offered then return end
  local s = freeSpawn(old)
  if not s then return notify(src, L('spawn_blocked'), 'error') end

  if old then
    rentals[old] = nil
    DeleteEntity(old)
  end
  d.renting = true
  local veh = CreateVehicleServerSetter(GetHashKey(model), 'automobile', s.x, s.y, s.z, s.w)
  local deadline = GetGameTimer() + 5000
  while not DoesEntityExist(veh) and GetGameTimer() < deadline do Wait(50) end
  d.renting = nil
  if not DoesEntityExist(veh) then return notify(src, L('spawn_failed'), 'error') end
  if SetEntityOrphanMode then SetEntityOrphanMode(veh, 2) end
  rentals[veh] = isOnline(src) and src or false   -- false: left while spawning, tickRentals removes it
  local plate = ('TAXI%04d'):format(math.random(0, 9999))
  SetVehicleNumberPlateText(veh, plate)
  notify(src, L('rental_ready'), 'success')
  return { net = NetworkGetNetworkIdFromEntity(veh), plate = plate }
end

function actions.giveBack(src, d)
  local veh = rentalOf(src)
  if not veh or not nearDepot(veh) or not nearDepot(GetPlayerPed(src)) then
    return notify(src, L('no_rental'), 'error')
  end
  for _, p in ipairs(occupants()[veh] or {}) do
    if p ~= src then return notify(src, L('rental_occupied'), 'error') end
  end
  if d.meter and d.meter.bill then return notify(src, L('bill_busy'), 'error') end
  if d.ride then endRide(src) end
  if d.meter and d.meter.veh == veh then endMeter(src) end
  d.npc = false
  sync(src)
  rentals[veh] = nil
  DeleteEntity(veh)
  notify(src, L('rental_returned'), 'success')
end

lib.callback.register('gk_TaxiJob:sv:action', function(src, name, arg)
  local now = GetGameTimer()
  if lastAction[src] and now - lastAction[src] < 250 then return end
  lastAction[src] = now
  local action = type(name) == 'string' and actions[name]
  if not action then return end
  if not FW.IsOnDuty(src) then return notify(src, L('not_on_duty'), 'error') end
  drivers[src] = drivers[src] or { npc = false, nextJob = cooldown[src] or 0 }
  return action(src, drivers[src], arg)
end)

-- ------------------------------------------------------------------ cleanup

AddEventHandler('playerDropped', function()
  local src = source
  for token, b in pairs(bills) do
    if b.target == src then
      closeBill(token)
      notify(b.driver, L('unpaid_left', Money(b.amount)), 'error')
    end
  end
  for _, d in pairs(drivers) do
    if d.meter then d.meter.riders[src], d.meter.viewers[src] = nil, nil end
  end
  resetDriver(src)
  for veh, owner in pairs(rentals) do
    if owner == src then rentals[veh] = false end
  end
  lastAction[src], cooldown[src] = nil, nil
end)

AddEventHandler('onResourceStop', function(resource)
  if resource ~= GetCurrentResourceName() then return end
  for ped in pairs(peds) do deletePed(ped) end
  for veh in pairs(rentals) do
    if DoesEntityExist(veh) then DeleteEntity(veh) end
  end
end)

-- ------------------------------------------------------------------ start

CreateThread(function()
  for _, v in ipairs(Config.Vehicles) do allowed[hash(GetHashKey(v.model))] = true end
  for _ = 1, 30 do
    if FW.Init() then break end
    Wait(1000)
  end
  if not FW.name then return print('^1[gk_TaxiJob] ERROR qb-core / qbx_core is not running^0') end
  if GetResourceState('qb-taxijob') == 'started' then
    warn('stop qb-taxijob: it answers the same radial menu entries')
  end

  while true do
    Wait(TICK)
    if next(drivers) or next(rentals) then
      local occ, now = occupants(), GetGameTimer()
      local ids = {}   -- a copy: a tick may wait for the framework while others go on duty or leave
      for src in pairs(drivers) do ids[#ids + 1] = src end
      for _, src in ipairs(ids) do
        if drivers[src] then
          local ok, err = pcall(tickDriver, src, drivers[src], occ, now)
          if not ok then warn('tick for player %d: %s', src, err) end
        end
      end
      local ok, err = pcall(tickRentals, occ)
      if not ok then warn('rentals: %s', err) end
    end
  end
end)
