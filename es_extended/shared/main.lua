--FIX CREATE Team DevKarimi

ESX = {}

exports("getSharedObject", function()
    return ESX
end)

AddEventHandler("esx:getSharedObject", function(cb)
    if ESX.IsFunctionReference(cb) then
        cb(ESX)
    end
end)

Config.OxInventory = Config.CustomInventory == "ox"
