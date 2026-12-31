-- Presentation only: menus, map blips, customer animation and the meter display. The server decides everything.
local EV = 'gk_TaxiJob:cl:'

local state = {}          -- last state sent by the server: npc, meter, ride, coords
local rideBlip, depotBlip
local pedTask = 0         -- increases with every customer order, so an older one stops
local customer            -- ped waiting at the pickup point
local openBills = {}      -- [token] = 'waiting' | 'shown', bills this player has to pay
local promptShown = false

local allowed = {}
for _, v in ipairs(Config.Vehicles) do allowed[GetHashKey(v.model) & 0xFFFFFFFF] = true end

local function act(name, arg) return lib.callback.await('gk_TaxiJob:sv:action', false, name, arg) end

RegisterNetEvent(EV .. 'notify', function(msg, kind)
  lib.notify({ title = L('title'), description = msg, type = kind })
end)

-- ------------------------------------------------------------------ state / blip

RegisterNetEvent(EV .. 'state', function(s)
  state = s
  if not s.ride then customer = nil end
  if rideBlip then
    RemoveBlip(rideBlip)
    rideBlip = nil
  end
  if not s.coords then return end
  rideBlip = AddBlipForCoord(s.coords.x, s.coords.y, s.coords.z)
  SetBlipSprite(rideBlip, s.ride == 'riding' and 1 or 280)
  SetBlipColour(rideBlip, 5)
  SetBlipRoute(rideBlip, true)
  SetBlipRouteColour(rideBlip, 5)
end)

-- ------------------------------------------------------------------ radial menu

---Start the meter, or stop it and bill. The server returns a list when the driver has to choose.
local function switchMeter()
  local list = act('meter')
  if type(list) ~= 'table' then return end
  local options = {}
  for i, r in ipairs(list) do
    options[i] = { title = L('passenger', r.id, Money(r.fare)), icon = 'user', onSelect = function() act('bill', r.id) end }
  end
  options[#options + 1] = { title = L('end_without_bill'), icon = 'xmark', onSelect = function() act('meter', 'end') end }
  lib.registerContext({ id = 'gk_taxi_passengers', title = L('choose_passenger'), options = options })
  lib.showContext('gk_taxi_passengers')
end

local function radialItems()
  local items = {
    { id = 'npc', inQb = true, icon = 'user', label = L(state.npc and 'npc_on' or 'npc_off'), onSelect = function() act('dispatch') end },
  }
  if state.ride then
    items[#items + 1] = { id = 'cancel', icon = 'xmark', label = L('cancel_ride'), onSelect = function() act('cancel') end }
  else
    items[#items + 1] = { id = 'meter', inQb = true, icon = 'gauge', label = L(state.meter and 'meter_on' or 'meter_off'), onSelect = switchMeter }
  end
  return items
end

-- the default taxi entries of qb-radialmenu (Work menu) trigger these
AddEventHandler('qb-taxi:client:DoTaxiNpc', function() act('dispatch') end)
AddEventHandler('qb-taxi:client:enableMeter', switchMeter)

local function drivingTaxi()
  return cache.vehicle and cache.seat == -1 and FW.IsOnDuty() and allowed[GetEntityModel(cache.vehicle) & 0xFFFFFFFF]
end

local radialKey
local function updateRadial()
  local show = drivingTaxi()
  local key = show and ('%s|%s|%s'):format(state.npc, state.meter, state.ride ~= nil and state.ride ~= false) or nil
  if key == radialKey then return end
  radialKey = key
  if key then Radial.Set(radialItems()) else Radial.Clear() end
end

-- ------------------------------------------------------------------ meter display

local meter, meterAt = nil, 0
-- "Show/Hide Meter", only this player's display
local hidden = false   -- while the meter runs (it keeps counting). a new meter is always visible
local opened = false   -- while it is off: the driver sees it at 0

-- the server sends it every second to everyone on board, so an old one means we left that taxi
local function meterRunning() return meter and cache.vehicle and GetGameTimer() - meterAt < 3000 end

RegisterNetEvent(EV .. 'meter', function(m)
  if not m or not meterRunning() then hidden = false end
  meter, meterAt = m or nil, GetGameTimer()
end)

local function visibleMeter()
  if IsPauseMenuActive() then return nil end
  if meterRunning() then return not hidden and meter or nil end
  return opened and drivingTaxi() and { km = 0, fare = 0, billing = false } or nil
end

local meterKey
local function updateMeter()
  local m = visibleMeter()
  local key = m and ('%s|%s|%s'):format(m.km, m.fare, m.billing) or nil
  if key == meterKey then return end
  meterKey = key
  if not m then return SendNUIMessage({ show = false }) end
  SendNUIMessage({
    show = true, title = Config.Meter.Title, position = Config.Meter.Position,
    label = L(m.billing and 'payment' or 'distance'), km = ('%.2fkm'):format(m.km), fare = Money(m.fare),
  })
end

AddEventHandler('qb-taxi:client:toggleMeter', function()
  if meterRunning() then
    hidden = not hidden
    opened = not hidden
  elseif drivingTaxi() then
    opened = not opened
  else
    return lib.notify({ title = L('title'), description = L('not_in_taxi'), type = 'error' })
  end
  updateMeter()
end)

-- ------------------------------------------------------------------ bill (passenger side)

RegisterNetEvent(EV .. 'bill', function(token, amount)
  -- ox_lib reports ESC as the left button, so that one is the account an unanswered bill is charged to first
  local left = Config.Billing.AutoChargeOrder[1] or 'bank'
  local right = left == 'bank' and 'cash' or 'bank'
  openBills[token] = 'waiting'
  while openBills[token] do
    openBills[token] = 'shown'
    local answer = lib.alertDialog({
      header = L('bill_title'), content = L('bill_text', Money(amount)), centered = true, cancel = true,
      labels = { cancel = L('pay_' .. left), confirm = L('pay_' .. right) },
    })
    if not openBills[token] then return end   -- closed by the server
    if answer then
      openBills[token] = nil
      TriggerServerEvent('gk_TaxiJob:sv:pay', token, answer == 'confirm' and right or left)
    else   -- another dialog is on screen: try again until the server closes the bill
      openBills[token] = 'waiting'
      Wait(500)
    end
  end
end)

RegisterNetEvent(EV .. 'billClose', function(token)
  local was = openBills[token]
  openBills[token] = nil
  if was == 'shown' then lib.closeAlertDialog() end
end)

-- ------------------------------------------------------------------ NPC customer

local function entityFrom(net)
  local deadline = GetGameTimer() + 5000
  while not NetworkDoesNetworkIdExist(net) or not DoesEntityExist(NetworkGetEntityFromNetworkId(net)) do
    if GetGameTimer() > deadline then return nil end
    Wait(50)
  end
  return NetworkGetEntityFromNetworkId(net)
end

local function takeControl(ent)
  local deadline = GetGameTimer() + 2000
  while not NetworkHasControlOfEntity(ent) and GetGameTimer() < deadline do
    NetworkRequestControlOfEntity(ent)
    Wait(50)
  end
end

local function freeSeat(veh)
  local last = GetVehicleModelNumberOfSeats(GetEntityModel(veh)) - 2   -- seats are numbered from -1
  for _, seat in ipairs({ 2, 1, 0 }) do   -- rear right, rear left, front
    if seat <= last and IsVehicleSeatFree(veh, seat) then return seat end
  end
end

local function boardTaxi(ped, vehNet, task)
  local veh = entityFrom(vehNet)
  local seat = veh and freeSeat(veh)
  if not seat then return end   -- the server gives up after its own time limit
  TaskEnterVehicle(ped, veh, 15000, seat, 1.0, 1, 0)
  local deadline = GetGameTimer() + 15000
  while GetGameTimer() < deadline do
    Wait(250)
    if pedTask ~= task or not DoesEntityExist(ped) or IsPedInVehicle(ped, veh, false) then return end
  end
  -- could not walk to the door (locked, blocked): seat them directly
  if DoesEntityExist(veh) and #(GetEntityCoords(ped) - GetEntityCoords(veh)) < 20.0 and IsVehicleSeatFree(veh, seat) then
    takeControl(ped)
    SetPedIntoVehicle(ped, veh, seat)
  end
end

RegisterNetEvent(EV .. 'ped', function(order, net, vehNet)
  pedTask = pedTask + 1
  local task = pedTask
  local ped = entityFrom(net)
  if not ped or pedTask ~= task then return end
  takeControl(ped)
  SetBlockingOfNonTemporaryEvents(ped, true)
  SetPedKeepTask(ped, true)
  if order == 'wait' then
    customer = ped
    ClearPedTasks(ped)
  elseif order == 'enter' then
    boardTaxi(ped, vehNet, task)
  elseif order == 'leave' then
    if IsPedInAnyVehicle(ped, false) then
      TaskLeaveVehicle(ped, GetVehiclePedIsIn(ped, false), 0)
      Wait(3000)
    end
    if DoesEntityExist(ped) then TaskWanderStandard(ped, 10.0, 10) end
  end
end)

-- ------------------------------------------------------------------ pickup / drop-off point

local HORN = 86               -- INPUT_VEH_HORN, E by default
local callShown = false

---Prompt above the customer's head or the destination. Drawn by the NUI: the game's own text shows Japanese as boxes on many clients.
local function setPromptAt(at, text)
  local visible, x, y = false, nil, nil
  if at and not IsPauseMenuActive() then
    visible, x, y = GetScreenCoordFromWorldCoord(at.x, at.y, at.z + 1.1)
  end
  if visible then
    SendNUIMessage({ call = { text = text, x = x, y = y } })
  elseif callShown then
    SendNUIMessage({ call = false })
  end
  callShown = visible and true or false
end

---Same red markers as qb-taxijob: a bobbing cone above the customer, a spinning arrow at the destination.
local function drawStop(c, pickup)
  DrawMarker(pickup and 0 or 2, c.x, c.y, pickup and c.z + 1.5 or c.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.5, 0.5, 0.5,
    255, 0, 0, 255, pickup, false, 0, true, nil, nil, false)
end

local function rideLoop()
  while true do
    local pickup = state.ride == 'pickup'
    local c = (pickup or state.ride == 'riding') and state.coords
    local dist = c and #(GetEntityCoords(cache.vehicle or cache.ped) - vector3(c.x, c.y, c.z))
    local near = dist and dist < 25.0
    local inRange = near and dist <= Config.Npc.StopDistance and drivingTaxi()
    if near and not (inRange and pickup) then drawStop(c, pickup) end   -- the prompt takes the place of the cone
    if inRange then
      local ped = pickup and customer and DoesEntityExist(customer) and customer
      setPromptAt(ped and GetEntityCoords(ped) or c, L(pickup and 'call_prompt' or 'drop_prompt'))
      if IsControlJustPressed(0, HORN) then CreateThread(function() act('call') end) end
    else
      setPromptAt(nil)
    end
    Wait(near and 0 or 250)
  end
end

-- ------------------------------------------------------------------ depot

local function rent(model)
  local res = act('rent', model)
  local veh = res and entityFrom(res.net)
  if not veh then return end
  local deadline = GetGameTimer() + 3000   -- the plate arrives a moment after the vehicle
  while GetVehicleNumberPlateText(veh) ~= res.plate and GetGameTimer() < deadline do Wait(50) end
  Vehicle.Prepare(veh, res.plate)
end

local function openDepot()
  local onDuty = FW.IsOnDuty()
  local options = {
    { title = L(onDuty and 'duty_off' or 'duty_on'), icon = 'clock', onSelect = function() TriggerServerEvent('QBCore:ToggleDuty') end },
  }
  if onDuty then
    for _, v in ipairs(Config.Vehicles) do
      if v.rental and IsModelInCdimage(GetHashKey(v.model)) then
        options[#options + 1] = { title = L('rent', v.label), icon = 'taxi', onSelect = function() rent(v.model) end }
      end
    end
    options[#options + 1] = { title = L('give_back'), icon = 'square-parking', onSelect = function() act('giveBack') end }
  end
  lib.registerContext({ id = 'gk_taxi_depot', title = L('depot'), options = options })
  lib.showContext('gk_taxi_depot')
end

local function setPrompt(show)
  if show == promptShown then return end
  promptShown = show
  if show then lib.showTextUI(L('depot_prompt')) else lib.hideTextUI() end
end

local function createDepot()
  local c, b = Config.Depot.Coords, Config.Depot.Blip
  if b.Enabled then
    depotBlip = AddBlipForCoord(c.x, c.y, c.z)
    SetBlipSprite(depotBlip, b.Sprite)
    SetBlipColour(depotBlip, b.Color)
    SetBlipScale(depotBlip, b.Scale)
    SetBlipAsShortRange(depotBlip, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(L('depot'))
    EndTextCommandSetBlipName(depotBlip)
  end
  lib.points.new({
    coords = c, distance = 15.0,
    onExit = function() setPrompt(false) end,
    nearby = function(self)
      if not FW.HasJob() then return setPrompt(false) end
      DrawMarker(2, c.x, c.y, c.z, 0.0, 0.0, 0.0, 180.0, 0.0, 0.0, 0.3, 0.3, 0.3, 255, 170, 0, 180, false, true, 2, false, nil, nil, false)
      local near = self.currentDistance < 1.5 and not cache.vehicle
      setPrompt(near)
      if near and IsControlJustReleased(0, 38) then openDepot() end
    end,
  })
end

-- ------------------------------------------------------------------ start / stop

AddEventHandler('onResourceStop', function(resource)
  if resource ~= GetCurrentResourceName() then return end
  Radial.Clear()
  setPrompt(false)
  if rideBlip then RemoveBlip(rideBlip) end
  if depotBlip then RemoveBlip(depotBlip) end
end)

CreateThread(function()
  while not FW.Init() do Wait(1000) end
  FW.Refresh()
  createDepot()
  CreateThread(rideLoop)
  while true do
    updateRadial()
    updateMeter()
    Wait(500)
  end
end)
