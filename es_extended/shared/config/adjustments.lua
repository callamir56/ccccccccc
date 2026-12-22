--FIX CREATE Team DevKarimi

Config.DisableHealthRegeneration = false
Config.DisableVehicleRewards = false
Config.DisableNPCDrops = false
Config.DisableDispatchServices = true
Config.DisableScenarios = true
Config.DisableAimAssist = false
Config.DisableVehicleSeatShuff = false
Config.DisableDisplayAmmo = false
Config.EnablePVP = true
Config.EnableWantedLevel = false

Config.RemoveHudComponents = {
    [1] = false,
    [2] = false,
    [3] = false,
    [4] = false,
    [5] = false,
    [6] = true,
    [7] = true,
    [8] = true,
    [9] = true,
    [10] = false,
    [11] = false,
    [12] = false,
    [13] = false,
    [14] = false,
    [15] = false,
    [16] = false,
    [17] = false,
    [18] = false,
    [19] = false,
    [20] = false,
    [21] = false,
    [22] = false,
}

Config.Multipliers = {
    pedDensity = 1.0,
    scenarioPedDensityInterior = 0.0,
    scenarioPedDensityExterior = 1.0,
    ambientVehicleRange = 1.0,
    parkedVehicleDensity = 1.0,
    randomVehicleDensity = 1.0,
    vehicleDensity = 1.0
}

Config.CustomAIPlates = "........"

Config.DiscordActivity = {
    appId = 0,
    assetName = "LargeIcon",
    assetText = "{server_name}",
    buttons = {
        { label = "Join Server", url = "fivem://connect/{server_endpoint}" },
        { label = "Discord", url = "https://discord.esx-framework.org" },
    },
    presence = "{player_name} [{player_id}] | {server_players}/{server_maxplayers}",
    refresh = 1 * 60 * 1000,
}
