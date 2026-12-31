-- Radial menu bridge (client): qb-radialmenu / ox_lib
-- qb-radialmenu already has taxi entries (Config.JobInteractions.taxi). client/main.lua answers their events,
-- so only the items it lacks are added here. ox_lib has none, so it gets the whole menu.
Radial = {}

local ID = 'gk_taxi'
local EVENT = 'gk_TaxiJob:cl:radial:'
local handlers = {}   -- item id -> function, refreshed by every Radial.Set
local backend         -- where the menu currently is
local added = {}      -- option ids currently in qb-radialmenu

local function pick()
  if Config.Radial ~= 'auto' then return Config.Radial end
  return GetResourceState('qb-radialmenu') == 'started' and 'qb-radialmenu' or 'ox_lib'
end

function Radial.Clear()
  if backend == 'qb-radialmenu' then
    for _, id in ipairs(added) do pcall(function() exports['qb-radialmenu']:RemoveOption(id) end) end
    added = {}
  elseif backend == 'ox_lib' then
    lib.removeRadialItem(ID)
  end
  backend = nil
end

---@param items { id: string, label: string, icon: string, inQb: boolean?, onSelect: fun() }[] inQb: qb-radialmenu has it by default
function Radial.Set(items)
  Radial.Clear()
  backend = pick()
  local out = {}
  for _, item in ipairs(items) do
    -- qb-radialmenu can only trigger events. AddEventHandler (not RegisterNetEvent): the server cannot call it.
    if not handlers[item.id] then
      AddEventHandler(EVENT .. item.id, function() handlers[item.id]() end)
    end
    handlers[item.id] = item.onSelect
    if backend == 'ox_lib' then
      out[#out + 1] = { label = item.label, icon = item.icon, onSelect = function() handlers[item.id]() end }
    elseif not item.inQb then
      local id = ID .. '_' .. item.id
      local ok, err = pcall(function()
        exports['qb-radialmenu']:AddOption({ id = id, title = item.label, icon = item.icon, type = 'client',
                                             event = EVENT .. item.id, shouldClose = true }, id)
      end)
      if ok then added[#added + 1] = id else print(('^3[gk_TaxiJob] WARN qb-radialmenu: %s^0'):format(err)) end
    end
  end
  if backend == 'ox_lib' then
    lib.registerRadial({ id = ID .. '_menu', items = out })
    lib.addRadialItem({ id = ID, label = L('title'), icon = 'taxi', menu = ID .. '_menu' })
  end
end
