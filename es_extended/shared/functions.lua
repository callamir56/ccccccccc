--FIX CREATE Team DevKarimi

local Charset = {}

for i = 48, 57 do
    table.insert(Charset, string.char(i))
end
for i = 65, 90 do
    table.insert(Charset, string.char(i))
end
for i = 97, 122 do
    table.insert(Charset, string.char(i))
end

local weaponsByName = {}
local weaponsByHash = {}

CreateThread(function()
    for index, weapon in pairs(Config.Weapons) do
        weaponsByName[weapon.name] = index
        weaponsByHash[joaat(weapon.name)] = weapon
    end
end)

function ESX.GetRandomString(length)
    math.randomseed(GetGameTimer())

    return length > 0 and ESX.GetRandomString(length - 1) .. Charset[math.random(1, #Charset)] or ""
end

function ESX.GetConfig(key)
    if key then
        return Config[key]
    end

    return Config
end

function ESX.GetWeapon(weaponName)
    weaponName = string.upper(weaponName)

    assert(weaponsByName[weaponName], "Invalid weapon name!")

    local index = weaponsByName[weaponName]
    return index, Config.Weapons[index]
end

function ESX.GetWeaponFromHash(weaponHash)
    weaponHash = type(weaponHash) == "string" and joaat(weaponHash) or weaponHash

    return weaponsByHash[weaponHash]
end

function ESX.GetWeaponList(byHash)
    return byHash and weaponsByHash or Config.Weapons
end

function ESX.GetWeaponLabel(weaponName)
    weaponName = string.upper(weaponName)

    assert(weaponsByName[weaponName], "Invalid weapon name!")

    local index = weaponsByName[weaponName]
    return Config.Weapons[index].label or ""
end

function ESX.GetWeaponComponent(weaponName, weaponComponent)
    weaponName = string.upper(weaponName)

    assert(weaponsByName[weaponName], "Invalid weapon name!")
    local weapon = Config.Weapons[weaponsByName[weaponName]]

    for _, component in ipairs(weapon.components) do
        if component.name == weaponComponent then
            return component
        end
    end
end

function ESX.DumpTable(table, nb)
    if nb == nil then
        nb = 0
    end

    if type(table) == "table" then
        local s = ""
        for _ = 1, nb + 1, 1 do
            s = s .. "    "
        end

        s = "{\n"
        for k, v in pairs(table) do
            if type(k) ~= "number" then
                k = '"' .. k .. '"'
            end
            for _ = 1, nb, 1 do
                s = s .. "    "
            end
            s = s .. "[" .. k .. "] = " .. ESX.DumpTable(v, nb + 1) .. ",\n"
        end

        for _ = 1, nb, 1 do
            s = s .. "    "
        end

        return s .. "}"
    else
        return tostring(table)
    end
end

function ESX.Round(value, numDecimalPlaces)
    return ESX.Math.Round(value, numDecimalPlaces)
end

function ESX.ValidateType(value, ...)
    local types = { ... }
    if #types == 0 then return true end

    local mapType = {}
    for i = 1, #types, 1 do
        local validateType = types[i]
        assert(type(validateType) == "string", "bad argument types, only expected string")
        mapType[validateType] = true
    end

    local valueType = type(value)

    local matches = mapType[valueType] ~= nil

    if not matches then
        local requireTypes = table.concat(types, " or ")
        local errorMessage = ("bad value (%s expected, got %s)"):format(requireTypes, valueType)

        return false, errorMessage
    end

    return true
end

function ESX.AssertType(...)
    local matches, errorMessage = ESX.ValidateType(...)

    assert(matches, errorMessage)

    return matches
end

function ESX.IsFunctionReference(val)
    local typeVal = type(val)

    return typeVal == "function" or (typeVal == "table" and type(getmetatable(val)?.__call) == "function")
end

function ESX.Await(conditionFunc, errorMessage, timeoutMs)
    timeoutMs = timeoutMs or 1000

    if timeoutMs < 0 then
        error("Timeout should be a positive number.")
    end

    if not ESX.IsFunctionReference(conditionFunc) then
        error("Condition Function should be a function reference.")
    end

    if errorMessage then
        ESX.AssertType(errorMessage, "string", "errorMessage should be a string.")
    end

    local invokingResource = GetInvokingResource()
    local startTimeMs = GetGameTimer()
    while GetGameTimer() - startTimeMs < timeoutMs do
        local result = conditionFunc()

        if result then
            return true, result
        end

        Wait(0)
    end

    if errorMessage then
        error(("[%s] -> %s"):format(invokingResource, errorMessage))
    end

    return false
end

function ESX.IsValidLocaleString(str, allowDigits)
    if not ESX.ValidateType(str, 'string') then
        return false
    end

    local locale = string.lower(Config.Locale)

    local defaultRanges ={
        {0x0041, 0x005A},
        {0x0061, 0x007A},
        {0x0020, 0x0020},
        {0x002D, 0x002D},
        {0x00C0, 0x02AF}
    }

    if allowDigits then
        defaultRanges[#defaultRanges + 1] = {0x0030, 0x0039}
    end

    local localeRanges = {
        ["el"] = { {0x0370, 0x03FF} },
        ["sr"] ={ {0x0400, 0x04FF} },
        ["he"] ={ {0x05D0, 0x05EA} },
        ["ar"] = {
            {0x0620, 0x063F},
            {0x0641, 0x064A},
            {0x066E, 0x066F},
            {0x0671, 0x06D3},
            {0x06D5, 0x06D5},
            {0x0750, 0x077F},
            {0x08A0, 0x08BD}
        },
        ["zh-cn"] ={ {0x4E00, 0x9FFF} }
    }

    local validRanges = { table.unpack(defaultRanges) }

    if localeRanges[locale] then
        for i = 1, #localeRanges[locale] do
            validRanges[#validRanges + 1] = localeRanges[locale][i]
        end
    end

    if Config.ValidCharacterSets then
        for charset, enabled in pairs(Config.ValidCharacterSets) do
            if enabled and charset ~= locale and localeRanges[charset] then
                for i = 1, #localeRanges[charset] do
                    validRanges[#validRanges + 1] = localeRanges[charset][i]
                end
            end
        end
    end

    for _, code in utf8.codes(str) do
        local isValid = false

        for i = 1, #validRanges do
            local range = validRanges[i]
            if code >= range[1] and code <= range[2] then
                isValid = true
                break
            end
        end

        if not isValid then
            return false
        end
    end

    return true
end
