local registrationLocks = {}

local RESOURCE_NAME = GetCurrentResourceName()

local function log(message)
    print(('[%s] %s'):format(RESOURCE_NAME, message))
end

-- Functions on es_extended's shared object and xPlayer come from another
-- resource, so they arrive as callable tables, not as Lua functions. A plain
-- type(x) == 'function' check is always false for them.
local function isCallable(value)
    return type(value) == 'function'
        or (type(value) == 'table' and rawget(value, '__cfx_functionReference') ~= nil)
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

local function dbInsert(query, params, callback)
    dbCall('insert', query, params, callback, function(insertId)
        return tonumber(insertId), insertId ~= nil and insertId ~= false
    end)
end

local function trim(value)
    if value == nil then return '' end
    return tostring(value):match('^%s*(.-)%s*$') or ''
end

local function utf8Truncate(value, maximumCharacters)
    value = tostring(value or '')

    if utf8 and utf8.offset then
        local ok, byteOffset = pcall(utf8.offset, value, maximumCharacters + 1)
        if ok and byteOffset then return value:sub(1, byteOffset - 1) end
    end

    return value:sub(1, maximumCharacters * 4)
end

local function sanitizeName(value)
    value = trim(value)
    value = value:gsub('[%c]', ''):gsub('~[%w_]+~', ''):gsub('%^%d', '')
    value = value:gsub('%s+', ' ')
    return trim(utf8Truncate(value, 24))
end

local function getIdentifier(xPlayer)
    if xPlayer then
        if isCallable(xPlayer.getIdentifier) then
            local ok, identifier = pcall(xPlayer.getIdentifier)
            if ok and trim(identifier) ~= '' then return trim(identifier) end
        end

        if trim(xPlayer.identifier) ~= '' then return trim(xPlayer.identifier) end
    end

    return nil
end

local function getIdentifierForSource(source)
    local identifiers = GetPlayerIdentifiers(source)
    for _, prefix in ipairs({ 'license:', 'license2:', 'steam:', 'fivem:' }) do
        for _, identifier in ipairs(identifiers) do
            if identifier:sub(1, #prefix) == prefix then return identifier end
        end
    end
    return identifiers[1]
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

local function isIdentityComplete(user)
    if type(user) ~= 'table' then return false end

    local height = tonumber(user.height)
    return trim(user.firstname) ~= ''
        and trim(user.lastname) ~= ''
        and trim(user.dateofbirth) ~= ''
        and trim(user.sex) ~= ''
        and height ~= nil
        and height > 0
end

local function hasValidSkin(skinField)
    if skinField == nil then return false end
    if type(skinField) == 'table' then return next(skinField) ~= nil end
    if type(skinField) ~= 'string' then return false end

    local compact = skinField:gsub('%s', '')
    if compact == '' or compact == 'null' or compact == 'NULL' or compact == '{}' or compact == '[]' then
        return false
    end

    local ok, decoded = pcall(json.decode, skinField)
    return ok and type(decoded) == 'table' and next(decoded) ~= nil
end

local function userScore(user)
    local score = 0
    if isIdentityComplete(user) then score = score + 100 end
    if hasValidSkin(user.skin) then score = score + 50 end
    if trim(user.accounts) ~= '' and trim(user.accounts) ~= '{}' then score = score + 20 end
    if trim(user.inventory) ~= '' and trim(user.inventory) ~= '{}' then score = score + 10 end
    if trim(user.job) ~= '' and user.job ~= 'unemployed' then score = score + 5 end
    score = score + ((tonumber(user.id) or 0) / 1000000)
    return score
end

local function chooseBestUser(rows)
    if type(rows) ~= 'table' or #rows == 0 then return nil, false end

    local best = rows[1]
    local anySkin = hasValidSkin(best.skin)

    for index = 2, #rows do
        local row = rows[index]
        if userScore(row) > userScore(best) then best = row end
        if hasValidSkin(row.skin) then anySkin = true end
    end

    if #rows > 1 then
        log(('WARNING: %d users rows share identifier %s. No row was deleted automatically; selected id=%s for identity checks.'):format(
            #rows,
            tostring(best.identifier),
            tostring(best.id)
        ))
    end

    return best, anySkin
end

local function fetchUserRows(source, xPlayer, callback)
    local candidates = getIdentifierCandidates(source, xPlayer)
    local index = 1
    local ambiguousSuffix = false

    local function trySuffix(suffixIndex)
        local candidate = candidates[suffixIndex]
        if not candidate then
            -- All queries succeeded but no existing row was found. That is
            -- NOT a database failure: a brand-new player has no row yet and
            -- must be allowed to register (the INSERT path in
            -- esx_identity_custom:registerIdentity). Only an ambiguous
            -- suffix match is reported as a failure here, so we never
            -- attach a new identity to the wrong character.
            callback({}, getIdentifier(xPlayer), not ambiguousSuffix)
            return
        end

        if #candidate < 15 then
            trySuffix(suffixIndex + 1)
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
                    log(('Ambiguous suffix match for source %s and candidate %s; refusing to select the wrong character.'):format(
                        tostring(source), candidate
                    ))
                end

                trySuffix(suffixIndex + 1)
            end
        )
    end

    local function tryExact()
        local candidate = candidates[index]
        if not candidate then
            trySuffix(1)
            return
        end
        index = index + 1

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

local function getAccountMoney(xPlayer, accountName)
    if not xPlayer then return 0 end

    if isCallable(xPlayer.getAccount) then
        local ok, account = pcall(xPlayer.getAccount, accountName)
        if ok and type(account) == 'table' then
            return math.floor(tonumber(account.money or account.amount) or 0)
        end
    end

    if accountName == 'money' and isCallable(xPlayer.getMoney) then
        local ok, money = pcall(xPlayer.getMoney)
        if ok then return math.floor(tonumber(money) or 0) end
    end

    return 0
end

local function getGroup(xPlayer)
    if not xPlayer then return 'user' end

    if isCallable(xPlayer.getGroup) then
        local ok, group = pcall(xPlayer.getGroup)
        if ok and trim(group) ~= '' then return trim(group) end
    end

    return trim(xPlayer.group) ~= '' and trim(xPlayer.group) or 'user'
end

-- ESX is optional. When es_extended is running we resolve the player's
-- xPlayer so the registered first/last name is pushed through ESX too
-- (xPlayer.setName keeps users.name and every ESX-based HUD in sync).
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

-- ESX can still be loading the player when our identity check runs, and
-- without xPlayer the lookup misses the identifier ESX actually uses (which
-- is how duplicate users rows with a name-less "bug" row appear). Wait a
-- couple of seconds for ESX before falling back to raw identifiers.
local function withXPlayer(playerId, callback, attempt)
    attempt = attempt or 0
    local xPlayer = getXPlayer(playerId)
    if xPlayer or GetResourceState('es_extended') == 'missing' then
        callback(xPlayer)
        return
    end

    -- ESX has not loaded the player yet, and only xPlayer.identifier finds
    -- their row. Give up without answering instead of reporting "not
    -- registered"; the client asks again after 10 seconds.
    if attempt >= 16 then return end

    SetTimeout(500, function()
        if GetPlayerName(playerId) == nil then return end
        withXPlayer(playerId, callback, attempt + 1)
    end)
end

-- Some HUDs read the display name from users.name instead of the identity
-- columns, so keep that column equal to the registered full name as well.
-- The column check is cached because not every framework ships a name column.
local usersNameColumnChecked = false
local usersNameColumnExists = false

local function usersHasNameColumn(callback)
    if usersNameColumnChecked then
        callback(usersNameColumnExists)
        return
    end

    dbQuery("SHOW COLUMNS FROM users LIKE 'name'", {}, function(rows)
        usersNameColumnChecked = true
        usersNameColumnExists = type(rows) == 'table' and #rows > 0
        callback(usersNameColumnExists)
    end)
end

local function persistDisplayName(identifier, fullName)
    identifier = trim(identifier)
    fullName = trim(fullName)
    if identifier == '' or fullName == '' then return end

    usersHasNameColumn(function(exists)
        if not exists then return end

        dbUpdate('UPDATE users SET name = ? WHERE identifier = ?', { fullName, identifier }, function(_, success)
            if not success then
                log(('Could not persist display name "%s" for %s'):format(fullName, identifier))
            end
        end)
    end)
end

local function updateIdentityRow(identifier, data, callback)
    callback = callback or function() end
    identifier = tostring(identifier or '')

    if identifier == '' then
        callback(false)
        return
    end

    dbUpdate(
        [[
            UPDATE users SET
                firstname = ?,
                lastname = ?,
                dateofbirth = ?,
                sex = ?,
                height = ?,
                phone_number = ?
            WHERE identifier = ?
        ]],
        { data.firstname, data.lastname, data.dateofbirth, data.sex, data.height, data.phone_number, identifier },
        function(_, success)
            callback(success == true)
        end
    )
end

local function identityDataFromUser(user)
    return {
        firstname = sanitizeName(user.firstname),
        lastname = sanitizeName(user.lastname),
        dateofbirth = trim(user.dateofbirth),
        sex = tostring(user.sex or 'm'):lower() == 'f' and 'f' or 'm',
        height = tonumber(user.height),
        phone_number = trim(user.phone_number)
    }
end

-- Every users row that belongs to this player (matched through any of the
-- player's identifiers) gets the winning identity written into it. This is
-- what heals accounts that were split across two rows: the ESX-active row
-- (no firstname) receives the name that was registered on the other row.
local function mergeOwnedRows(rows, best)
    if not isIdentityComplete(best) then return end

    local bestIdentifier = tostring(best.identifier or '')
    local bestData = identityDataFromUser(best)
    local fullName = trim(('%s %s'):format(bestData.firstname, bestData.lastname))
    local bestSkin = type(best.skin) == 'string' and best.skin or nil

    for _, row in ipairs(rows) do
        local identifier = tostring(row.identifier or '')
        if identifier ~= '' then
            if not isIdentityComplete(row) then
                updateIdentityRow(identifier, bestData, function(success)
                    if success then
                        log(('Merged identity into sibling users row %s'):format(identifier))
                    end
                end)
            end

            if trim(row.name) ~= fullName then
                persistDisplayName(identifier, fullName)
            end

            if identifier ~= bestIdentifier and bestSkin and not hasValidSkin(row.skin) then
                dbUpdate('UPDATE users SET skin = ? WHERE identifier = ?', { bestSkin, identifier }, function() end)
            end
        end
    end
end

-- Collects EVERY users row that belongs to this player instead of stopping
-- at the first identifier match, so identity/skin updates can be written to
-- all of them. Suffix (LIKE) matches are only accepted when they resolve to
-- a single distinct identifier, mirroring the ambiguity guard above.
local ownedIdentifiersCache = {}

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

        if #identifiers > 0 then
            ownedIdentifiersCache[source] = identifiers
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
                    else
                        log(('Ambiguous suffix match for source %s (%d rows / %d identifiers); skipped.'):format(
                            tostring(source), #rows, count
                        ))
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

local function syncXPlayerIdentity(source, xPlayer, user, notifyRegistration, identifier)
    if not isIdentityComplete(user) then return false end

    local firstname = sanitizeName(user.firstname)
    local lastname = sanitizeName(user.lastname)
    local fullName = trim(('%s %s'):format(firstname, lastname))
    local dateofbirth = trim(user.dateofbirth)
    local sex = tostring(user.sex):lower() == 'f' and 'f' or 'm'
    local height = tonumber(user.height)
    local phone = trim(user.phone_number)

    if xPlayer then
        if isCallable(xPlayer.setName) then pcall(xPlayer.setName, fullName) end
        if isCallable(xPlayer.set) then
            pcall(xPlayer.set, 'firstName', firstname)
            pcall(xPlayer.set, 'lastName', lastname)
            pcall(xPlayer.set, 'firstname', firstname)
            pcall(xPlayer.set, 'lastname', lastname)
            pcall(xPlayer.set, 'dateofbirth', dateofbirth)
            pcall(xPlayer.set, 'sex', sex)
            pcall(xPlayer.set, 'height', height)
            pcall(xPlayer.set, 'phone_number', phone)
        end
    end


    local profile = {
        fullName = fullName,
        firstName = firstname,
        lastName = lastname,
        firstname = firstname,
        lastname = lastname,
        name = fullName,
        dateofbirth = dateofbirth,
        sex = sex,
        height = height,
        phone_number = phone,
        cash = getAccountMoney(xPlayer, 'money'),
        bank = getAccountMoney(xPlayer, 'bank'),
        group = getGroup(xPlayer),
        fromDatabase = true,
        fromIdentity = true
    }

    -- Keep users.name in sync so HUDs/scoreboards that read the display
    -- name column show the registered first/last name instead of the Steam name.
    if identifier and trim(identifier) ~= '' and trim(user.name) ~= fullName then
        persistDisplayName(identifier, fullName)
    end

    local playerState = Player(source)
    if playerState and playerState.state then
        playerState.state:set('firstName', firstname, true)
        playerState.state:set('lastName', lastname, true)
        playerState.state:set('firstname', firstname, true)
        playerState.state:set('lastname', lastname, true)
        playerState.state:set('name', fullName, true)
        playerState.state:set('identity', profile, true)
    end

    TriggerClientEvent('vn-hud:client:setProfile', source, profile)
    TriggerClientEvent('vn-hud:client:setIdentity', source, profile)
    TriggerClientEvent('esx_identity_custom:identityUpdated', source, profile)
    TriggerEvent('esx_identity_custom:server:identityUpdated', source, xPlayer, profile)

    -- The HUD (or ESX) may still be starting when the events above fire, so
    -- re-send a couple of times a few seconds later. Re-resolving xPlayer on
    -- the delayed attempts also covers the case where es_extended finished
    -- loading after this identity sync ran.
    for _, delay in ipairs({ 3000, 10000 }) do
        SetTimeout(delay, function()
            local lateXPlayer = xPlayer or getXPlayer(source)
            if lateXPlayer and isCallable(lateXPlayer.setName) then
                pcall(lateXPlayer.setName, fullName)
            end

            TriggerClientEvent('vn-hud:client:setProfile', source, profile)
            TriggerClientEvent('vn-hud:client:setIdentity', source, profile)
        end)
    end

    if notifyRegistration then
        TriggerClientEvent('esx_identity_custom:registrationComplete', source, profile)
    end

    return true
end

local function isDateOfBirthValid(dob)
    local year, month, day = tostring(dob or ''):match('^(%d%d%d%d)%-(%d%d)%-(%d%d)$')
    year, month, day = tonumber(year), tonumber(month), tonumber(day)
    if not year or not month or not day then return false end

    local currentYear = tonumber(os.date('%Y')) or 2026
    if year < 1900 or year > currentYear or month < 1 or month > 12 then return false end

    local days = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
    local leapYear = (year % 4 == 0 and year % 100 ~= 0) or (year % 400 == 0)
    if leapYear then days[2] = 29 end

    return day >= 1 and day <= days[month]
end

local function sendError(source, message)
    TriggerClientEvent('esx_identity_custom:registrationError', source, message)
end

RegisterNetEvent('esx_identity_custom:checkIdentity', function(requestId)
    local playerId = source

    withXPlayer(playerId, function(xPlayer)
        collectOwnedUserRows(playerId, xPlayer, function(rows)
            local user, anySkin = chooseBestUser(rows)
            local registered = isIdentityComplete(user)

            if registered then
                -- Self-heal: if the player's rows are split (one row has the
                -- identity, the ESX-active row does not), copy the identity
                -- into every row that is still missing it.
                mergeOwnedRows(rows, user)
                syncXPlayerIdentity(playerId, xPlayer, user, false, user.identifier)
            end

            -- The winning row may be a row that never had a position saved
            -- (the split account); fall back to any owned row that has one.
            local positionRow = user
            if positionRow and not (tonumber(positionRow.last_x) and tonumber(positionRow.last_y) and tonumber(positionRow.last_z)) then
                for _, row in ipairs(rows) do
                    if tonumber(row.last_x) and tonumber(row.last_y) and tonumber(row.last_z) then
                        positionRow = row
                        break
                    end
                end
            end

            TriggerClientEvent('esx_identity_custom:checkIdentityResult', playerId, requestId, {
                registered = registered,
                hasSkin = anySkin,
                firstname = user and user.firstname or nil,
                lastname = user and user.lastname or nil,
                fullName = user and trim(('%s %s'):format(user.firstname or '', user.lastname or '')) or nil,
                dateofbirth = user and user.dateofbirth or nil,
                sex = user and user.sex or nil,
                height = user and user.height or nil,
                phone_number = user and user.phone_number or nil,
                lastPosition = positionRow and tonumber(positionRow.last_x) and tonumber(positionRow.last_y) and tonumber(positionRow.last_z) and {
                    x = tonumber(positionRow.last_x),
                    y = tonumber(positionRow.last_y),
                    z = tonumber(positionRow.last_z),
                    heading = tonumber(positionRow.last_heading) or 0.0
                } or nil,
                identifier = user and tostring(user.identifier) or nil
            })
        end)
    end)
end)

RegisterNetEvent('esx_identity_custom:registerIdentity', function(data)
    local source = source
    if source <= 0 or registrationLocks[source] or type(data) ~= 'table' then return end

    local xPlayer = getXPlayer(source)

    local firstname = sanitizeName(data.firstname or data.firstName)
    local lastname = sanitizeName(data.lastname or data.lastName)
    local dateofbirth = trim(data.dateofbirth or data.dateOfBirth)
    local sex = tostring(data.sex or data.gender or ''):lower() == 'f' and 'f' or 'm'
    local height = tonumber(data.height)
    local phone = tostring(data.phone or data.phone_number or ''):gsub('%D', ''):sub(1, 20)

    if firstname == '' or lastname == '' then
        sendError(source, 'Please enter your first and last name.')
        return
    end
    if not isDateOfBirthValid(dateofbirth) then
        sendError(source, 'Please select a valid date of birth.')
        return
    end
    if not height or height < 50 or height > 250 then
        sendError(source, 'Please enter a valid height (50-250 cm).')
        return
    end
    if phone == '' or #phone < 6 then
        sendError(source, 'Please enter a valid phone number.')
        return
    end

    registrationLocks[source] = true

    -- ESX owns the users row. Wait until it has loaded the player, otherwise we
    -- cannot tell which row is theirs and would insert a second one.
    if GetResourceState('es_extended') ~= 'missing' then
        for _ = 1, 20 do
            if xPlayer then break end
            Wait(500)
            xPlayer = getXPlayer(source)
        end

        if not xPlayer then
            registrationLocks[source] = nil
            sendError(source, 'Your character is still loading. Please try again in a few seconds.')
            return
        end
    end

    collectOwnedUserRows(source, xPlayer, function(rows)
        local identityData = {
            firstname = firstname,
            lastname = lastname,
            dateofbirth = dateofbirth,
            sex = sex,
            height = height,
            phone_number = phone
        }
        local fullName = trim(('%s %s'):format(firstname, lastname))

        local function finishRegistration(matchedIdentifier)
            registrationLocks[source] = nil
            xPlayer = xPlayer or getXPlayer(source)
            syncXPlayerIdentity(source, xPlayer, identityData, true, matchedIdentifier)
            log(('Identity registered: %s | %s %s'):format(matchedIdentifier or getIdentifier(xPlayer) or 'unknown', firstname, lastname))
        end

        if #rows > 0 then
            if #rows > 1 then
                log(('WARNING: updating identity fields on all %d users rows owned by this player; no row will be deleted automatically.'):format(#rows))
            end

            -- Write the identity to EVERY row the player owns (ESX may be
            -- using a different identifier than the one registration used to
            -- pick, which previously left the active row without a name).
            local remaining = #rows
            local failures = 0

            for _, row in ipairs(rows) do
                local identifier = tostring(row.identifier)

                updateIdentityRow(identifier, identityData, function(updateSuccess)
                    if not updateSuccess then
                        failures = failures + 1
                        log(('Identity update failed for users row %s'):format(identifier))
                    elseif trim(row.name) ~= fullName then
                        persistDisplayName(identifier, fullName)
                    end

                    remaining = remaining - 1
                    if remaining == 0 then
                        if failures == #rows then
                            registrationLocks[source] = nil
                            sendError(source, 'Identity update failed. Please try again.')
                            return
                        end

                        finishRegistration(nil)
                    end
                end)
            end
            return
        end

        -- Prefer the identifier ESX uses so a brand-new row can never split
        -- away from the row ESX will look up on the next join.
        local identifier = getIdentifier(xPlayer) or getIdentifierForSource(source)
        if not identifier then
            registrationLocks[source] = nil
            sendError(source, 'No valid player identifier was found.')
            return
        end

        dbInsert(
            [[
                INSERT INTO users
                    (identifier, firstname, lastname, dateofbirth, sex, height, phone_number)
                VALUES
                    (?, ?, ?, ?, ?, ?, ?)
            ]],
            { identifier, firstname, lastname, dateofbirth, sex, height, phone },
            function(_, insertSuccess)
                if not insertSuccess then
                    registrationLocks[source] = nil
                    sendError(source, 'Identity insert failed. Please try again.')
                    return
                end

                persistDisplayName(identifier, fullName)
                ownedIdentifiersCache[source] = { identifier }
                finishRegistration(identifier)
            end
        )
    end)
end)

local function persistPlayerPosition(playerId)
    local ped = GetPlayerPed(playerId)
    if not ped or ped == 0 then return end

    local coords = GetEntityCoords(ped)
    local heading = GetEntityHeading(ped)

    local identifiers = ownedIdentifiersCache[playerId]
    if identifiers and #identifiers > 0 then
        local placeholders = {}
        local params = { coords.x, coords.y, coords.z, heading }
        for index, identifier in ipairs(identifiers) do
            placeholders[index] = '?'
            params[#params + 1] = identifier
        end

        dbUpdate(
            ('UPDATE users SET last_x = ?, last_y = ?, last_z = ?, last_heading = ? WHERE identifier IN (%s)'):format(
                table.concat(placeholders, ',')
            ),
            params,
            function() end
        )
        return
    end

    fetchUserRows(playerId, nil, function(_, identifier, success)
        if not success or not identifier then return end
        dbUpdate(
            'UPDATE users SET last_x = ?, last_y = ?, last_z = ?, last_heading = ? WHERE identifier = ?',
            { coords.x, coords.y, coords.z, heading, identifier },
            function() end
        )
    end)
end

RegisterNetEvent('vn_identity_custom:savePosition', function()
    local playerId = source
    persistPlayerPosition(playerId)
end)

AddEventHandler('playerDropped', function()
    registrationLocks[source] = nil
    persistPlayerPosition(source)
    ownedIdentifiersCache[source] = nil
end)
