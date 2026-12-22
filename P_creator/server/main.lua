local saveLocks = {}
local persistFullNeeds
local giveStarterItems

local RESOURCE_NAME = GetCurrentResourceName()

local function log(message)
    print(('[%s] %s'):format(RESOURCE_NAME, message))
end


-- Database layer notes (oxmysql):
-- * Use positional "?" placeholders with an array of parameters. The
--   "@name" syntax is mysql-async syntax; oxmysql silently drops "@name"
--   parameters (named-placeholders only understands ":name"), so every
--   "@param" query matched nothing / wrote NULLs.
-- * oxmysql does NOT call the callback at all when a query fails, unless
--   callback errors are enabled (see "mysql_option 'return_callback_errors'"
--   in fxmanifest.lua). The timeout below turns that silent hang into a
--   proper failure instead of leaving the player stuck forever.
local DB_TIMEOUT_MS = 8000

local function dbCall(kind, query, params, callback, convert)
    params = params or {}
    callback = callback or function() end

    local function failureResult()
        if kind == 'query' then return {} end
        if kind == 'update' then return 0 end
        return nil
    end

    local finished = false
    local function finish(result, success)
        if finished then return end
        finished = true
        callback(result, success)
    end

    local function fail(message)
        log(message)
        finish(failureResult(), false)
    end

    SetTimeout(DB_TIMEOUT_MS, function()
        if finished then return end
        fail(('Database %s timed out after %dms (the MySQL adapter never called back; look for the oxmysql error above it). Query: %s'):format(
            kind, DB_TIMEOUT_MS, query
        ))
    end)

    local function onResult(result, queryError)
        if queryError then
            fail(('Database %s failed: %s | Query: %s'):format(kind, tostring(queryError), query))
            return
        end

        local value, success = convert(result)
        finish(value, success)
    end

    local ok, callError = pcall(function()
        if kind == 'query' and MySQL and MySQL.query then
            MySQL.query(query, params, onResult)
        elseif kind == 'update' and MySQL and MySQL.update then
            MySQL.update(query, params, onResult)
        elseif kind == 'insert' and MySQL and MySQL.insert then
            MySQL.insert(query, params, onResult)
        elseif kind == 'query' and MySQL and MySQL.Async and MySQL.Async.fetchAll then
            MySQL.Async.fetchAll(query, params, onResult)
        elseif kind == 'update' and MySQL and MySQL.Async and MySQL.Async.execute then
            MySQL.Async.execute(query, params, onResult)
        elseif kind == 'insert' and MySQL and MySQL.Async and MySQL.Async.insert then
            MySQL.Async.insert(query, params, onResult)
        elseif GetResourceState('oxmysql') == 'started' then
            -- Call the export the same way oxmysql's own MySQL.lua does and
            -- pass isPromise=true so SQL errors are reported to the callback
            -- instead of only being logged (and swallowed) by oxmysql.
            local oxmysql = exports.oxmysql
            oxmysql[kind](nil, query, params, onResult, RESOURCE_NAME, true)
        else
            fail('No supported MySQL adapter was found (MySQL global missing and oxmysql is not started). Make sure oxmysql is ensured before this resource.')
        end
    end)

    if not ok then
        fail(('Database %s failed to start: %s'):format(kind, tostring(callError)))
    end
end

local function dbQuery(query, params, callback)
    dbCall('query', query, params, callback, function(result)
        return type(result) == 'table' and result or {}, true
    end)
end

local function dbUpdate(query, params, callback)
    dbCall('update', query, params, callback, function(affectedRows)
        return tonumber(affectedRows) or 0, true
    end)
end

-- Functions on es_extended's shared object and xPlayer come from another
-- resource, so they arrive as callable tables, not as Lua functions. A plain
-- type(x) == 'function' check is always false for them.
local function isCallable(value)
    return type(value) == 'function'
        or (type(value) == 'table' and rawget(value, '__cfx_functionReference') ~= nil)
end

local function trim(value)
    if value == nil then return '' end
    return tostring(value):match('^%s*(.-)%s*$') or ''
end

local function getIdentifier(xPlayer)
    if not xPlayer then return nil end

    if isCallable(xPlayer.getIdentifier) then
        local ok, identifier = pcall(xPlayer.getIdentifier)
        if ok and trim(identifier) ~= '' then return trim(identifier) end
    end

    return trim(xPlayer.identifier) ~= '' and trim(xPlayer.identifier) or nil
end

local function addIdentifier(candidates, seen, identifier)
    identifier = trim(identifier)
    if identifier == '' then return end

    local current = identifier
    for _ = 1, 3 do
        if not seen[current] then
            seen[current] = true
            candidates[#candidates + 1] = current
        end

        local stripped = current:gsub('^[^:]+:', '')
        if stripped == current then break end
        current = stripped
    end
end

local function getIdentifierCandidates(source, xPlayer)
    local candidates, seen = {}, {}
    addIdentifier(candidates, seen, getIdentifier(xPlayer))

    if xPlayer and isCallable(xPlayer.get) then
        local ok, identifier = pcall(xPlayer.get, 'identifier')
        if ok then addIdentifier(candidates, seen, identifier) end
    end

    for _, identifier in ipairs(GetPlayerIdentifiers(source)) do
        addIdentifier(candidates, seen, identifier)
    end

    return candidates
end

local function fetchUserRows(source, xPlayer, callback)
    local candidates = getIdentifierCandidates(source, xPlayer)
    local exactIndex = 1
    local ambiguousSuffix = false

    local function trySuffix(index)
        local candidate = candidates[index]
        if not candidate then
            -- No row found is not a database failure (new player); only an
            -- ambiguous suffix match is reported as success=false.
            callback({}, getIdentifier(xPlayer), not ambiguousSuffix)
            return
        end

        if #candidate < 15 then
            trySuffix(index + 1)
            return
        end

        dbQuery(
            'SELECT * FROM users WHERE identifier LIKE ?',
            { '%' .. candidate },
            function(rows, success)
                if not success then
                    callback({}, getIdentifier(xPlayer), false)
                    return
                end

                if #rows > 0 then
                    local identifiers = {}
                    for _, row in ipairs(rows) do identifiers[tostring(row.identifier)] = true end
                    local distinct = 0
                    for _ in pairs(identifiers) do distinct = distinct + 1 end

                    if distinct == 1 then
                        callback(rows, tostring(rows[1].identifier), true)
                        return
                    end

                    ambiguousSuffix = true
                    log(('Ambiguous Identifier suffix for source %s (%s); refusing to use the wrong character.'):format(
                        tostring(source), candidate
                    ))
                end

                trySuffix(index + 1)
            end
        )
    end

    local function tryExact()
        local candidate = candidates[exactIndex]
        if not candidate then
            trySuffix(1)
            return
        end
        exactIndex = exactIndex + 1

        dbQuery(
            'SELECT * FROM users WHERE identifier = ?',
            { candidate },
            function(rows, success)
                if not success then
                    callback({}, getIdentifier(xPlayer), false)
                    return
                end

                if #rows > 0 then
                    callback(rows, tostring(rows[1].identifier), true)
                    return
                end

                tryExact()
            end
        )
    end

    tryExact()
end

-- ESX helper: the identifier ESX uses may differ from the raw identifiers
-- (that is how users rows get split), so prefer xPlayer when available.
local cachedESX
local function getESX()
    if cachedESX then return cachedESX end

    -- Only cache success: es_extended may simply not have started yet.
    if GetResourceState('es_extended') ~= 'started' then return nil end

    local ok, esx = pcall(function()
        return exports['es_extended']:getSharedObject()
    end)

    if ok then cachedESX = esx end
    return cachedESX
end

-- Function references die with the resource that created them.
AddEventHandler('onResourceStop', function(resource)
    if resource == 'es_extended' then cachedESX = nil end
end)

local function getXPlayer(playerId)
    local esx = getESX()
    if esx and isCallable(esx.GetPlayerFromId) then
        local ok, xPlayer = pcall(esx.GetPlayerFromId, playerId)
        if ok then return xPlayer end
    end

    return nil
end

-- Collects EVERY users row that belongs to this player (all identifiers),
-- so skin writes land on the ESX-active row too instead of only on the row
-- that registration happened to create. Suffix matches are only accepted
-- when they resolve to a single distinct identifier.
local function collectOwnedUserRows(source, xPlayer, callback)
    local candidates = getIdentifierCandidates(source, xPlayer)
    local rowsByIdentifier = {}
    local suffixChecked = {}

    local function finish()
        local identifiers = {}
        for identifier in pairs(rowsByIdentifier) do
            identifiers[#identifiers + 1] = identifier
        end
        table.sort(identifiers)

        local rows = {}
        for _, identifier in ipairs(identifiers) do
            rows[#rows + 1] = rowsByIdentifier[identifier]
        end

        callback(rows)
    end

    local function trySuffix(index)
        local candidate = candidates[index]
        if not candidate then
            finish()
            return
        end

        if #candidate < 15 or suffixChecked[candidate] then
            trySuffix(index + 1)
            return
        end
        suffixChecked[candidate] = true

        dbQuery(
            'SELECT * FROM users WHERE identifier LIKE ?',
            { '%' .. candidate },
            function(rows, success)
                if success and type(rows) == 'table' and #rows > 0 then
                    local distinct = {}
                    for _, row in ipairs(rows) do distinct[tostring(row.identifier)] = true end
                    local count = 0
                    for _ in pairs(distinct) do count = count + 1 end

                    if count == 1 then
                        for _, row in ipairs(rows) do
                            local identifier = tostring(row.identifier)
                            rowsByIdentifier[identifier] = rowsByIdentifier[identifier] or row
                        end
                    end
                end

                trySuffix(index + 1)
            end
        )
    end

    local function tryExact(index)
        local candidate = candidates[index]
        if not candidate then
            trySuffix(1)
            return
        end

        dbQuery(
            'SELECT * FROM users WHERE identifier = ?',
            { candidate },
            function(rows, success)
                if success and type(rows) == 'table' then
                    for _, row in ipairs(rows) do
                        local identifier = tostring(row.identifier)
                        rowsByIdentifier[identifier] = rowsByIdentifier[identifier] or row
                    end
                end

                tryExact(index + 1)
            end
        )
    end

    if #candidates == 0 then
        finish()
        return
    end

    tryExact(1)
end

local function hasValidSkin(value)
    if type(value) == 'table' then return next(value) ~= nil end
    if type(value) ~= 'string' then return false end

    local compact = value:gsub('%s', '')
    if compact == '' or compact == '{}' or compact == '[]' or compact == 'null' or compact == 'NULL' then
        return false
    end

    local ok, decoded = pcall(json.decode, value)
    return ok and type(decoded) == 'table' and next(decoded) ~= nil
end

local function decodeSkin(value)
    if type(value) == 'table' and next(value) then return value end
    if not hasValidSkin(value) then return nil end

    local ok, decoded = pcall(json.decode, value)
    return ok and type(decoded) == 'table' and next(decoded) and decoded or nil
end

local function chooseSkin(rows)
    if type(rows) ~= 'table' then return nil end

    local fallback = nil
    for _, row in ipairs(rows) do
        local skin = decodeSkin(row.skin)
        if skin then
            if trim(row.firstname) ~= '' and trim(row.lastname) ~= '' then return skin end
            fallback = fallback or skin
        end
    end

    return fallback
end

local function sanitizeSkin(rawSkin)
    if type(rawSkin) ~= 'table' then return nil, 'Invalid skin data.' end

    local skin, count = {}, 0
    for key, value in pairs(rawSkin) do
        if type(key) ~= 'string' or #key > 64 then
            return nil, 'Invalid skin component name.'
        end

        count = count + 1
        if count > 180 then return nil, 'Too many skin components.' end

        local valueType = type(value)
        if valueType == 'number' then
            if value ~= value or value == math.huge or value == -math.huge or value < -10000 or value > 10000 then
                return nil, 'Invalid skin component value.'
            end
            skin[key] = value
        elseif valueType == 'boolean' then
            skin[key] = value
        elseif valueType == 'string' and #value <= 128 then
            skin[key] = value
        else
            return nil, 'Unsupported skin component value.'
        end
    end

    skin.sex = tonumber(skin.sex) == 1 and 1 or 0
    return skin
end

local function setSkinCache(source, skin)
    pcall(function()
        Player(source).state:set('vn_skin', skin, false)
    end)
end

local function getSkinCache(source)
    local cached = nil
    pcall(function()
        local state = Player(source).state
        if state and type(state.vn_skin) == 'table' and next(state.vn_skin) then cached = state.vn_skin end
    end)
    return cached
end

local function fetchSkin(source, xPlayer, callback)
    collectOwnedUserRows(source, xPlayer, function(rows)
        callback(chooseSkin(rows), rows[1] and tostring(rows[1].identifier) or nil, true)
    end)
end

RegisterNetEvent('jade_creator:save', function(rawSkin, firstTime)
    local source = source
    if source <= 0 or saveLocks[source] then return end

    local xPlayer = getXPlayer(source)

    local skin, validationError = sanitizeSkin(rawSkin)
    if not skin then
        TriggerClientEvent('jade_creator:saveResult', source, false, validationError)
        return
    end

    local encodedOk, skinJson = pcall(json.encode, skin)
    if not encodedOk or type(skinJson) ~= 'string' or #skinJson > 30000 then
        TriggerClientEvent('jade_creator:saveResult', source, false, 'Skin data is too large or invalid.')
        return
    end

    saveLocks[source] = true

    collectOwnedUserRows(source, xPlayer, function(rows)
        if #rows == 0 then
            saveLocks[source] = nil
            log(('Refused to create a skin-only users row for source %s. Identity row is not ready.'):format(source))
            TriggerClientEvent('jade_creator:saveResult', source, false, 'Your identity row is not ready. Please reconnect and try again.')
            return
        end

        if #rows > 1 then
            log(('WARNING: saving skin on all %d users rows owned by this player without deleting data.'):format(#rows))
        end

        -- Save the skin to EVERY row the player owns so whichever row the
        -- framework loads (ESX may use a different identifier) has it.
        local remaining = #rows
        local failures = 0

        for _, row in ipairs(rows) do
            local identifier = tostring(row.identifier)

            dbUpdate(
                'UPDATE users SET skin = ? WHERE identifier = ?',
                { skinJson, identifier },
                function(_, updateSuccess)
                    if not updateSuccess then
                        failures = failures + 1
                        log(('Skin update failed for users row %s'):format(identifier))
                    end

                    remaining = remaining - 1
                    if remaining == 0 then
                        saveLocks[source] = nil

                        if failures == #rows then
                            TriggerClientEvent('jade_creator:saveResult', source, false, 'Could not save character.')
                            return
                        end

                        setSkinCache(source, skin)
                        log(('Skin saved for %d users row(s) (%d bytes)'):format(#rows, #skinJson))
                        TriggerClientEvent('jade_creator:saveResult', source, true, 'Character saved successfully.', skin)
                        TriggerEvent('vn_creator:server:skinSaved', source, xPlayer, skin)
                        persistFullNeeds(source)
                        if firstTime == true then
                            giveStarterItems(source)
                        end
                    end
                end
            )
        end
    end)
end)

-- The users row is keyed on xPlayer.identifier, so wait for ESX to load the
-- player before looking for their skin.
local function waitForXPlayer(playerId)
    local xPlayer = getXPlayer(playerId)
    for _ = 1, 16 do
        if xPlayer or GetResourceState('es_extended') == 'missing' then break end
        Wait(500)
        xPlayer = getXPlayer(playerId)
    end
    return xPlayer
end

RegisterNetEvent('jade_creator:getSkin', function(requestId)
    local playerId = source
    local cached = getSkinCache(playerId)
    if cached then
        TriggerClientEvent('jade_creator:getSkinResult', playerId, requestId, cached)
        return
    end

    fetchSkin(playerId, waitForXPlayer(playerId), function(skin)
        if skin then setSkinCache(playerId, skin) end
        TriggerClientEvent('jade_creator:getSkinResult', playerId, requestId, skin)
    end)
end)

RegisterNetEvent('jade_creator:hasSkin', function(requestId)
    local playerId = source
    local cached = getSkinCache(playerId)
    if cached then
        TriggerClientEvent('jade_creator:hasSkinResult', playerId, requestId, true)
        return
    end

    fetchSkin(playerId, waitForXPlayer(playerId), function(skin)
        if skin then setSkinCache(playerId, skin) end
        TriggerClientEvent('jade_creator:hasSkinResult', playerId, requestId, skin ~= nil)
    end)
end)

local function fullStatusJson()
    local hunger = (Config.FirstNeeds and tonumber(Config.FirstNeeds.hunger)) or 1000000
    local thirst = (Config.FirstNeeds and tonumber(Config.FirstNeeds.thirst)) or 1000000
    local ok, encoded = pcall(json.encode, {
        { name = 'hunger', val = hunger, percent = 100 },
        { name = 'thirst', val = thirst, percent = 100 }
    })
    if ok and type(encoded) == 'string' then return encoded end
    return '[{"name":"hunger","val":1000000,"percent":100},{"name":"thirst","val":1000000,"percent":100}]'
end

persistFullNeeds = function(source)
    if Config.FirstNeeds and Config.FirstNeeds.enabled == false then return end

    collectOwnedUserRows(source, getXPlayer(source), function(rows)
        local statusJson = fullStatusJson()

        for _, row in ipairs(rows) do
            dbUpdate(
                [[
                    UPDATE users SET status = ?
                    WHERE identifier = ?
                    AND (
                        status IS NULL
                        OR status = ''
                        OR status = 'null'
                        OR status = 'NULL'
                        OR status = '[]'
                        OR status = '{}'
                    )
                ]],
                { statusJson, tostring(row.identifier) },
                function() end
            )
        end
    end)
end

local starterBusy = {}
local starterDone = {}

local function inventoryCount(source, name)
    if GetResourceState('ox_inventory') ~= 'started' then return 0 end

    local ok, count = pcall(function()
        return exports.ox_inventory:GetItemCount(source, name)
    end)
    if ok and tonumber(count) then return tonumber(count) end

    ok, count = pcall(function()
        return exports.ox_inventory:Search(source, 'count', name)
    end)
    if ok and type(count) == 'number' then return count end
    if ok and type(count) == 'table' then
        local total = 0
        for _, amount in pairs(count) do
            total = total + (tonumber(amount) or 0)
        end
        return total
    end

    return 0
end

local function addStarterItem(source, name, count)
    local methods = {
        function()
            return exports.ox_inventory:AddItem(source, name, count)
        end,
        function()
            return exports['ox_inventory']:AddItem(source, name, count)
        end,
        function()
            return exports.ox_inventory:AddItem(tostring(source), name, count)
        end
    }

    if GetResourceState('ox_inventory') == 'started' then
        for i = 1, #methods do
            local ok, added = pcall(methods[i])
            if ok and added ~= false and added ~= nil then
                return true
            end
        end
    end

    return false
end

local function kitComplete(source)
    local items = Config.FirstItems or {}
    for index = 1, #items do
        local item = items[index]
        local name = item and trim(item.name)
        local wanted = math.floor(tonumber(item and item.count) or 0)
        if name ~= '' and wanted > 0 and inventoryCount(source, name) < wanted then
            return false
        end
    end
    return true
end

giveStarterItems = function(source)
    source = tonumber(source)
    if not source or source <= 0 then return end
    if starterDone[source] or starterBusy[source] then return end

    local items = Config.FirstItems
    if type(items) ~= 'table' or #items == 0 then return end

    starterBusy[source] = true
    log(('Giving starter items to id %s'):format(source))

    CreateThread(function()
        for attempt = 1, 40 do
            if not GetPlayerName(source) then break end

            local allHave = true
            for index = 1, #items do
                local item = items[index]
                local name = item and trim(item.name)
                local wanted = math.floor(tonumber(item and item.count) or 0)
                if name ~= '' and wanted > 0 then
                    local have = inventoryCount(source, name)
                    if have < wanted then
                        addStarterItem(source, name, wanted - have)
                        Wait(50)
                        have = inventoryCount(source, name)
                        if have < wanted then
                            allHave = false
                        end
                    end
                end
            end

            if allHave or kitComplete(source) then
                starterDone[source] = true
                log(('Starter items given to id %s'):format(source))
                break
            end

            Wait(500)
        end

        starterBusy[source] = nil
        if not starterDone[source] then
            log(('Starter items FAILED for id %s'):format(source))
        end
    end)
end

RegisterNetEvent('vn_creator:fillFirstNeeds', function()
    local source = source
    if source <= 0 then return end
    persistFullNeeds(source)
    giveStarterItems(source)
end)

RegisterNetEvent('vn_creator:giveStarter', function()
    local source = source
    if source <= 0 then return end
    giveStarterItems(source)
end)

AddEventHandler('playerDropped', function()
    saveLocks[source] = nil
    starterBusy[source] = nil
    starterDone[source] = nil
end)
