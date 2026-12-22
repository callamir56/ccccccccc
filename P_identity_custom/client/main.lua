local isRegistered = false
local hasSkin = false
local firstTimeFlow = false
local creatorAck = false
local checking = false
local registrationPending = false
local playerLocked = false
local lastSex = 'm'
local lastIdentity = nil
local pendingIdentity = nil
local lastKnownPosition = nil
local checkToken = 0
local creatorToken = 0
local protectUntil = 0
local protecting = false

local function notify(message)
    BeginTextCommandThefeedPost('STRING')
    AddTextComponentSubstringPlayerName(tostring(message or ''))
    EndTextCommandThefeedPostTicker(false, false)
end

local function trim(value)
    if value == nil then return '' end
    return tostring(value):match('^%s*(.-)%s*$') or ''
end

local function getField(data, ...)
    if type(data) ~= 'table' then return nil end

    for index = 1, select('#', ...) do
        local key = select(index, ...)
        if data[key] ~= nil then return data[key] end
    end

    return nil
end

local function normalizeSex(value)
    value = string.lower(trim(value))
    if value == 'female' or value == 'f' or value == '1' then return 'f' end
    return 'm'
end

local function normalizeIdentity(data)
    if type(data) ~= 'table' then return nil end

    local firstName = trim(getField(data, 'firstname', 'firstName', 'first_name'))
    local lastName = trim(getField(data, 'lastname', 'lastName', 'last_name'))
    local fullName = trim(getField(data, 'fullName', 'fullname', 'name'))

    if fullName == '' and (firstName ~= '' or lastName ~= '') then
        fullName = trim(('%s %s'):format(firstName, lastName))
    end

    return {
        firstname = firstName,
        lastname = lastName,
        fullName = fullName,
        dateofbirth = getField(data, 'dateofbirth', 'dateOfBirth', 'dob'),
        sex = normalizeSex(getField(data, 'sex', 'gender') or lastSex),
        height = tonumber(getField(data, 'height')),
        registered = data.registered == true,
        hasSkin = data.hasSkin == true
    }
end

local function mergeIdentity(primary, fallback)
    primary = normalizeIdentity(primary) or {}
    fallback = normalizeIdentity(fallback) or {}

    local merged = {
        firstname = primary.firstname ~= '' and primary.firstname or fallback.firstname,
        lastname = primary.lastname ~= '' and primary.lastname or fallback.lastname,
        fullName = primary.fullName ~= '' and primary.fullName or fallback.fullName,
        dateofbirth = primary.dateofbirth or fallback.dateofbirth,
        sex = primary.sex or fallback.sex or lastSex,
        height = primary.height or fallback.height,
        registered = primary.registered or fallback.registered,
        hasSkin = primary.hasSkin or fallback.hasSkin
    }

    if trim(merged.fullName) == '' then
        merged.fullName = trim(('%s %s'):format(merged.firstname or '', merged.lastname or ''))
    end

    return merged
end

-- Every HUD reads the profile with a different key (name / fullName /
-- firstname ...), so always send the same object with ALL key variants.
local function buildProfile(identity)
    return {
        fullName = identity.fullName,
        firstName = identity.firstname,
        lastName = identity.lastname,
        firstname = identity.firstname,
        lastname = identity.lastname,
        name = identity.fullName,
        dateofbirth = identity.dateofbirth,
        height = identity.height,
        sex = identity.sex,
        fromDatabase = true,
        fromIdentity = true
    }
end

local function syncIdentityLocally(rawIdentity)
    local identity = normalizeIdentity(rawIdentity)
    if not identity or identity.fullName == '' then return false end

    lastIdentity = identity
    lastSex = identity.sex or lastSex
    pcall(function() SetPlayerName(PlayerId(), identity.fullName) end)
    pcall(function()
        LocalPlayer.state:set('firstName', identity.firstname, true)
        LocalPlayer.state:set('lastName', identity.lastname, true)
        LocalPlayer.state:set('firstname', identity.firstname, true)
        LocalPlayer.state:set('lastname', identity.lastname, true)
        LocalPlayer.state:set('name', identity.fullName, true)
        LocalPlayer.state:set('identity', identity, true)
    end)

    local profile = buildProfile(identity)

    TriggerEvent('vn-hud:client:setProfile', profile)
    TriggerEvent('vn-hud:client:setIdentity', profile)

    TriggerEvent('esx_identity_custom:identityUpdated', profile)

    return true
end

-- Keep the HUD in sync: it can restart while we play, and the very first
-- events can fire before the HUD resource has finished loading. Re-sending
-- the last known profile every few seconds makes the registered first/last
-- name win over the Steam name in every case.
CreateThread(function()
    while true do
        Wait(10000)
        if lastIdentity and trim(lastIdentity.fullName) ~= '' then
            local profile = buildProfile(lastIdentity)
            TriggerEvent('vn-hud:client:setProfile', profile)
            TriggerEvent('vn-hud:client:setIdentity', profile)
        end
    end
end)

local function applyProtect(enable)
    local ped = PlayerPedId()
    if not DoesEntityExist(ped) then return end

    SetEntityInvincible(ped, enable)
    SetPlayerInvincible(PlayerId(), enable)
    SetEntityCanBeDamaged(ped, not enable)
    SetPedCanBeTargetted(ped, not enable)
    SetPedCanRagdoll(ped, not enable)
    SetEntityProofs(ped, enable, enable, enable, enable, enable, enable, enable, enable)

    if enable then
        local maxHealth = GetEntityMaxHealth(ped)
        if maxHealth < 200 then maxHealth = 200 end
        SetEntityHealth(ped, maxHealth)
        ClearPedBloodDamage(ped)
        TriggerEvent('esx_status:set', 'hunger', 1000000)
        TriggerEvent('esx_status:set', 'thirst', 1000000)
        TriggerEvent('esx_status:add', 'hunger', 1000000)
        TriggerEvent('esx_status:add', 'thirst', 1000000)
        pcall(function()
            LocalPlayer.state:set('hunger', 100, true)
            LocalPlayer.state:set('thirst', 100, true)
        end)
    end
end

local function startSpawnProtect()
    local seconds = tonumber(Config.FirstProtect) or 10
    if seconds < 0 then seconds = 0 end
    protectUntil = GetGameTimer() + math.floor(seconds * 1000)
end

local function MoveToFirstSpawn()
    local spawn = Config.FirstSpawn
    if not spawn then
        print('[vn_identity_custom] Config.FirstSpawn is missing.')
        return
    end

    local ped = PlayerPedId()
    playerLocked = true

    FreezeEntityPosition(ped, true)
    SetEntityInvincible(ped, true)
    SetPlayerControl(PlayerId(), false, 0)
    SetEntityCoordsNoOffset(ped, spawn.x, spawn.y, spawn.z, false, false, true)

    local deadline = GetGameTimer() + 8000
    while GetGameTimer() < deadline and not HasCollisionLoadedAroundEntity(ped) do
        RequestCollisionAtCoord(spawn.x, spawn.y, spawn.z)
        Wait(100)
    end

    SetEntityCoordsNoOffset(ped, spawn.x, spawn.y, spawn.z, false, false, true)
    SetEntityCollision(ped, true, true)
    SetEntityHasGravity(ped, true)
    SetEntityVelocity(ped, 0.0, 0.0, 0.0)
    ClearPedTasksImmediately(ped)
    SetEntityHeading(ped, spawn.w or spawn.heading or 0.0)
end

local function RestoreLastPosition(position)
    if type(position) ~= 'table' then return false end
    local x, y, z = tonumber(position.x), tonumber(position.y), tonumber(position.z)
    if not x or not y or not z then return false end

    local ped = PlayerPedId()
    if not DoesEntityExist(ped) then return false end

    playerLocked = true
    FreezeEntityPosition(ped, true)
    SetEntityInvincible(ped, true)
    SetPlayerControl(PlayerId(), false, 0)
    SetEntityCoordsNoOffset(ped, x, y, z + 1.0, false, false, true)

    local deadline = GetGameTimer() + 8000
    while GetGameTimer() < deadline and not HasCollisionLoadedAroundEntity(ped) do
        RequestCollisionAtCoord(x, y, z)
        Wait(100)
    end

    SetEntityCoordsNoOffset(ped, x, y, z, false, false, true)
    SetEntityHeading(ped, tonumber(position.heading) or 0.0)
    SetEntityVelocity(ped, 0.0, 0.0, 0.0)
    ClearPedTasksImmediately(ped)
    Wait(250)
    return true
end

local function ReleasePlayer()
    local ped = PlayerPedId()
    if DoesEntityExist(ped) then
        FreezeEntityPosition(ped, false)
        SetEntityCollision(ped, true, true)
        SetEntityHasGravity(ped, true)
        SetEntityInvincible(ped, false)
    end
    SetPlayerControl(PlayerId(), true, 0)
    playerLocked = false
end

local function normalizeCheckResult(result)
    if type(result) == 'boolean' then
        return {
            registered = result,
            hasSkin = result,
            firstname = '',
            lastname = '',
            fullName = '',
            sex = lastSex
        }
    end

    if type(result) == 'table' then
        local identity = normalizeIdentity(result) or {}
        return {
            registered = result.registered == true,
            hasSkin = result.hasSkin == true,
            firstname = identity.firstname or '',
            lastname = identity.lastname or '',
            fullName = identity.fullName or '',
            sex = identity.sex or lastSex,
            dateofbirth = identity.dateofbirth,
            height = identity.height,
            lastPosition = type(result.lastPosition) == 'table' and {
                x = tonumber(result.lastPosition.x),
                y = tonumber(result.lastPosition.y),
                z = tonumber(result.lastPosition.z),
                heading = tonumber(result.lastPosition.heading) or 0.0
            } or nil
        }
    end

    return {
        registered = false,
        hasSkin = false,
        firstname = '',
        lastname = '',
        fullName = '',
        sex = lastSex
    }
end

function OpenCharacterCreator(sex)
    creatorToken = creatorToken + 1
    local currentToken = creatorToken

    if GetResourceState('P_creator') ~= 'started' then
        firstTimeFlow = false
        creatorAck = false
        ReleasePlayer()
        print('[vn_identity_custom] P_creator is not started; cannot open the character editor.')
        return
    end

    creatorAck = false
    local payload = { firstTime = true }

    if sex then
        lastSex = normalizeSex(sex)
        payload.sex = lastSex
    end

    if lastIdentity then
        payload.firstname = lastIdentity.firstname
        payload.lastname = lastIdentity.lastname
        payload.firstName = lastIdentity.firstname
        payload.lastName = lastIdentity.lastname
    end

    TriggerEvent('jade_creator:open', payload)

    SetTimeout(2500, function()
        if currentToken ~= creatorToken then return end

        if not creatorAck and firstTimeFlow then
            print('[vn_identity_custom] Creator did not acknowledge opening; check that P_creator is started.')
        end
    end)
end

local function handleIdentityCheck(raw, currentToken)
    if currentToken ~= checkToken then return end
    checking = false

    local info = normalizeCheckResult(raw)
    isRegistered = info.registered
    hasSkin = info.hasSkin
    lastSex = normalizeSex(info.sex or lastSex)
    lastKnownPosition = info.lastPosition

    if info.registered and info.fullName ~= '' then syncIdentityLocally(info) end

    if not info.registered then
        firstTimeFlow = true
        MoveToFirstSpawn()
        SetNuiFocus(true, true)
        SendNUIMessage({ action = 'showRegister' })
        return
    end

    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'hideRegister' })

    if not info.hasSkin then
        firstTimeFlow = true
        MoveToFirstSpawn()
        Wait(500)
        OpenCharacterCreator(info.sex or lastSex)
        return
    end

    firstTimeFlow = false
    hasSkin = true
    if info.lastPosition then RestoreLastPosition(info.lastPosition) end
    ReleasePlayer()
    if GetResourceState('P_creator') == 'started' then TriggerEvent('jade_creator:requestLoad') end
end

RegisterNetEvent('esx_identity_custom:checkIdentityResult', function(requestId, raw)
    if tonumber(requestId) == checkToken then handleIdentityCheck(raw, checkToken) end
end)

function CheckIdentity()
    if checking then return end

    checking = true
    checkToken = checkToken + 1
    local currentToken = checkToken
    TriggerServerEvent('esx_identity_custom:checkIdentity', currentToken)

    SetTimeout(10000, function()
        if currentToken ~= checkToken or not checking then return end
        checking = false
        print('[vn_identity_custom] Database check timed out; retrying.')
        SetTimeout(2000, function() if not checking then CheckIdentity() end end)
    end)
end

RegisterNetEvent('jade_creator:noSkin', function()
    if isRegistered and not firstTimeFlow then
        hasSkin = false
        firstTimeFlow = true
        MoveToFirstSpawn()
        OpenCharacterCreator(lastSex)
    end
end)

CreateThread(function()
    Wait(6000)
    if not isRegistered and not firstTimeFlow then CheckIdentity() end
end)

AddEventHandler('playerSpawned', function()
    CreateThread(function()
        Wait(2500)
        if firstTimeFlow then return end
        if isRegistered and hasSkin and lastKnownPosition then
            RestoreLastPosition(lastKnownPosition)
            ReleasePlayer()
        elseif not isRegistered and not checking then
            CheckIdentity()
        end
    end)
end)

CreateThread(function()
    while true do
        Wait(10000)
        if isRegistered and not firstTimeFlow then
            TriggerServerEvent('vn_identity_custom:savePosition')
        end
    end
end)

RegisterNUICallback('submitIdentity', function(data, cb)
    if registrationPending then
        cb('pending')
        return
    end

    if isRegistered and hasSkin then
        cb('already')
        return
    end

    local identity = normalizeIdentity(data)
    if not identity or identity.firstname == '' or identity.lastname == '' then
        notify('First name and last name are required.')
        cb('invalid')
        return
    end

    identity.sex = normalizeSex(identity.sex)
    lastSex = identity.sex
    pendingIdentity = identity
    registrationPending = true

    local payload = {}
    for key, value in pairs(data) do payload[key] = value end
    payload.firstname = identity.firstname
    payload.lastname = identity.lastname
    payload.sex = identity.sex
    if identity.dateofbirth then payload.dateofbirth = identity.dateofbirth end
    if identity.height then payload.height = identity.height end

    TriggerServerEvent('esx_identity_custom:registerIdentity', payload)
    cb('ok')

    SetTimeout(15000, function()
        if registrationPending then
            registrationPending = false
            notify('Identity registration timed out. Please try again.')
        end
    end)
end)

RegisterNUICallback('closeUI', function(_, cb)
    if firstTimeFlow and not isRegistered then
        SetNuiFocus(true, true)
        SendNUIMessage({ action = 'showRegister' })
        cb('blocked')
        return
    end

    SetNuiFocus(false, false)
    cb('ok')
end)

RegisterNUICallback('registrationError', function(data, cb)
    registrationPending = false
    if data and data.message then notify(data.message) end
    cb('ok')
end)

RegisterNetEvent('esx_identity_custom:registrationComplete', function(info)
    registrationPending = false
    isRegistered = true

    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'hideRegister' })

    notify('Identity saved successfully.')

    local completeIdentity = mergeIdentity(info, pendingIdentity)
    pendingIdentity = nil

    if completeIdentity.sex then lastSex = normalizeSex(completeIdentity.sex) end
    syncIdentityLocally(completeIdentity)

    firstTimeFlow = true
    OpenCharacterCreator(lastSex)
end)

RegisterNetEvent('jade_creator:opened', function()
    creatorAck = true
end)

RegisterNetEvent('jade_creator:closed', function()
    creatorToken = creatorToken + 1
    creatorAck = false

    if not firstTimeFlow then return end

    firstTimeFlow = false
    hasSkin = true
    ReleasePlayer()
    startSpawnProtect()
    applyProtect(true)
    TriggerServerEvent('vn_creator:giveStarter')
end)

RegisterNetEvent('jade_creator:saveResult', function(ok)
    if ok then hasSkin = true end
end)

RegisterNetEvent('esx_identity_custom:registrationError', function(message)
    registrationPending = false
    notify(message or 'Please complete all fields correctly.')
end)

AddEventHandler('onResourceStop', function(resource)
    if GetCurrentResourceName() ~= resource then return end

    checkToken = checkToken + 1
    creatorToken = creatorToken + 1
    checking = false
    registrationPending = false
    firstTimeFlow = false

    ReleasePlayer()
    SetNuiFocus(false, false)
end)

CreateThread(function()
    local lastNeeds = 0
    while true do
        local guarded = firstTimeFlow or GetGameTimer() < protectUntil
        if guarded then
            local ped = PlayerPedId()
            if DoesEntityExist(ped) then
                SetEntityInvincible(ped, true)
                SetPlayerInvincible(PlayerId(), true)
                SetEntityCanBeDamaged(ped, false)
                SetPedCanBeTargetted(ped, false)
                SetEntityProofs(ped, true, true, true, true, true, true, true, true)
                local maxHealth = GetEntityMaxHealth(ped)
                if maxHealth < 200 then maxHealth = 200 end
                SetEntityHealth(ped, maxHealth)
                if GetGameTimer() - lastNeeds > 400 then
                    TriggerEvent('esx_status:set', 'hunger', 1000000)
                    TriggerEvent('esx_status:set', 'thirst', 1000000)
                    lastNeeds = GetGameTimer()
                end
            end
            protecting = true
            Wait(firstTimeFlow and 100 or 100)
        else
            if protecting then
                applyProtect(false)
                protecting = false
            end
            Wait(400)
        end
    end
end)

RegisterCommand('recheckidentity', function()
    isRegistered = false
    hasSkin = false
    checking = false
    checkToken = checkToken + 1
    CheckIdentity()
end, false)

exports('GetIdentity', function()
    return lastIdentity
end)

exports('GetFullName', function()
    if not lastIdentity then return '' end
    return lastIdentity.fullName or trim(('%s %s'):format(lastIdentity.firstname or '', lastIdentity.lastname or ''))
end)