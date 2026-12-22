--FIX CREATE Team DevKarimi

ESX.Scaleform = {}
ESX.Scaleform.Utils = {}

function ESX.Scaleform.ShowFreemodeMessage(title, msg, sec)
    local scaleform = ESX.Scaleform.Utils.RunMethod("MP_BIG_MESSAGE_FREEMODE", "SHOW_SHARD_WASTED_MP_MESSAGE", false, title, msg)
    
    local endTime = GetGameTimer() + (sec * 1000)
    while GetGameTimer() < endTime do
        Wait(0)
        DrawScaleformMovieFullscreen(scaleform, 255, 255, 255, 255, 0)
    end

    SetScaleformMovieAsNoLongerNeeded(scaleform)
end

function ESX.Scaleform.ShowBreakingNews(title, msg, bottom, sec)
    local scaleform = ESX.Scaleform.Utils.RunMethod("BREAKING_NEWS", "SET_TEXT", false, msg, bottom)
    ESX.Scaleform.Utils.RunMethod(scaleform, "SET_SCROLL_TEXT", false, 0, 0, title)
    ESX.Scaleform.Utils.RunMethod(scaleform, "DISPLAY_SCROLL_TEXT", false, 0, 0)

    local endTime = GetGameTimer() + (sec * 1000)
    while GetGameTimer() < endTime do
        Wait(0)
        DrawScaleformMovieFullscreen(scaleform, 255, 255, 255, 255, 0)
    end

    SetScaleformMovieAsNoLongerNeeded(scaleform)
end

function ESX.Scaleform.ShowPopupWarning(title, msg, bottom, sec)
    local scaleform = ESX.Scaleform.Utils.RunMethod("POPUP_WARNING", "SHOW_POPUP_WARNING", false, 500.0, title, msg, bottom, true)

    local endTime = GetGameTimer() + (sec * 1000)
    while GetGameTimer() < endTime do
        Wait(0)
        DrawScaleformMovieFullscreen(scaleform, 255, 255, 255, 255, 0)
    end

    SetScaleformMovieAsNoLongerNeeded(scaleform)
end

function ESX.Scaleform.ShowTrafficMovie(sec)
    local scaleform = ESX.Scaleform.Utils.RunMethod("TRAFFIC_CAM", "PLAY_CAM_MOVIE", false)

    local endTime = GetGameTimer() + (sec * 1000)
    while GetGameTimer() < endTime do
        Wait(0)
        DrawScaleformMovieFullscreen(scaleform, 255, 255, 255, 255, 0)
    end

    SetScaleformMovieAsNoLongerNeeded(scaleform)
end

function ESX.Scaleform.Utils.RequestScaleformMovie(movie)
    local scaleform = RequestScaleformMovie(movie)

    while not HasScaleformMovieLoaded(scaleform) do
        Wait(0)
    end

    return scaleform
end

function ESX.Scaleform.Utils.RunMethod(scaleform, methodName, returnValue, ...)
    scaleform = type(scaleform) == "number" and scaleform or ESX.Scaleform.Utils.RequestScaleformMovie(scaleform)
    BeginScaleformMovieMethod(scaleform, methodName)

    local args = { ... }
    for _, arg in ipairs(args) do
        local typeArg = type(arg)

        if typeArg == "number" then
            if math.type(arg) == "float" then
                ScaleformMovieMethodAddParamFloat(arg)
            else
                ScaleformMovieMethodAddParamInt(arg)
            end
        elseif typeArg == "string" then
            ScaleformMovieMethodAddParamTextureNameString(arg)
        elseif typeArg == "boolean" then
            ScaleformMovieMethodAddParamBool(arg)
        end
    end

    if returnValue then
        return scaleform, EndScaleformMovieMethodReturnValue()
    end

    EndScaleformMovieMethod()

    return scaleform
end
