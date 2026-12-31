-- Framework bridge (client + server). Core code calls ONLY these functions.
FW = { name = nil }

local QBCore

local function started(r) return GetResourceState(r) == 'started' end

---Detect the framework. Returns its name, or nil when it is not running.
function FW.Init()
  local want = Config.Framework
  if want == 'auto' then
    -- qbox also provides qb-core, so check it first
    want = started('qbx_core') and 'qbox' or 'qbcore'
  end
  if want == 'qbox' then
    if not started('qbx_core') then return nil end
  else
    if not started('qb-core') then return nil end
    QBCore = exports['qb-core']:GetCoreObject()
  end
  FW.name = want
  return want
end

if IsDuplicityVersion() then
  local function getPlayer(src)
    if FW.name == 'qbox' then return exports.qbx_core:GetPlayer(src) end
    return QBCore and QBCore.Functions.GetPlayer(src)
  end

  function FW.IsOnDuty(src)
    local p = getPlayer(src)
    local job = p and p.PlayerData.job
    return job ~= nil and job.name == Config.Job and job.onduty == true
  end

  ---@param account 'cash' | 'bank'
  function FW.GetMoney(src, account)
    local p = getPlayer(src)
    return p and tonumber(p.PlayerData.money[account]) or 0
  end

  ---Remove the full amount or nothing. The balance check is needed here: qb-core lets `bank` go below 0.
  function FW.RemoveMoney(src, account, amount)
    if FW.GetMoney(src, account) < amount then return false end
    return getPlayer(src).Functions.RemoveMoney(account, amount, 'taxi-fare') == true
  end

  function FW.AddBank(src, amount)
    local p = getPlayer(src)
    return p ~= nil and p.Functions.AddMoney('bank', amount, 'taxi-fare') ~= false
  end
else
  local job

  local function refresh()
    local ok, data = pcall(function()
      if FW.name == 'qbox' then return exports.qbx_core:GetPlayerData() end
      return QBCore.Functions.GetPlayerData()
    end)
    job = ok and data and data.job or nil
  end

  RegisterNetEvent('QBCore:Client:OnPlayerLoaded', refresh)
  RegisterNetEvent('QBCore:Client:OnPlayerUnload', function() job = nil end)
  RegisterNetEvent('QBCore:Client:OnJobUpdate', function(j) job = j end)
  RegisterNetEvent('QBCore:Client:SetDuty', function(duty)
    if job and type(duty) == 'boolean' then job.onduty = duty end
  end)
  RegisterNetEvent('QBCore:Player:SetPlayerData', function(data)
    if type(data) == 'table' then job = data.job end
  end)

  FW.Refresh = refresh

  function FW.HasJob() return job ~= nil and job.name == Config.Job end

  function FW.IsOnDuty() return FW.HasJob() and job.onduty == true end
end
