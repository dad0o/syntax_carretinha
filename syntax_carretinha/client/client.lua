local trucksData = {}
local nuiOpened = false
local selectedTruck = nil
local lastNuiClose = 0
local actionInProgress = false

local function DrawText3D(x, y, z, text)
    local onScreen, screenX, screenY = World3dToScreen2d(x, y, z)
    if not onScreen then
        return
    end

    SetTextFont(4)
    SetTextScale(0.35, 0.35)
    SetTextColour(255, 255, 255, 100)
    SetTextEntry("STRING")
    SetTextCentre(1)
    AddTextComponentString(text)
    DrawText(screenX, screenY)

    local factor = string.len(text) / 400
    DrawRect(screenX, screenY + 0.0125, 0.01 + factor, 0.03, 0, 0, 0, 140)
end

local function NotifySimple(kind, message, time)
    local color = "amarelo"
    local title = "Aviso"

    if kind == "sucesso" then
        color = "verde"
        title = "Sucesso"
    elseif kind == "erro" then
        color = "vermelho"
        title = "Erro"
    end

    TriggerEvent("Notify", title, message, color, time or 5000)
end

local function CountTruckVehicles(truckNet)
    if not trucksData[truckNet] then
        return 0
    end

    local count = 0
    for _ in pairs(trucksData[truckNet].vehs) do
        count = count + 1
    end

    return count
end

local function PlayTowInteraction(vehicle, soundName)
    local ped = PlayerPedId()
    local duration = 4200
    local animDict = "mini@repair"
    local animName = "fixing_a_ped"

    if DoesEntityExist(vehicle) then
        TaskTurnPedToFaceEntity(ped, vehicle, 700)
        Wait(700)
    end

    RequestAnimDict(animDict)
    local timeout = GetGameTimer() + 2000
    while not HasAnimDictLoaded(animDict) and GetGameTimer() < timeout do
        Wait(0)
    end

    FreezeEntityPosition(ped, true)
    if HasAnimDictLoaded(animDict) then
        TaskPlayAnim(ped, animDict, animName, 8.0, -8.0, duration, 49, 0.0, false, false, false)
    end

    local soundId = -1
    local engineWasOn = false
    if DoesEntityExist(vehicle) then
        engineWasOn = GetIsVehicleEngineRunning(vehicle)
        SetVehicleEngineOn(vehicle, true, true, false)
        SetVehicleUndriveable(vehicle, false)

        soundId = GetSoundId()
        PlaySoundFromEntity(soundId, soundName, vehicle, "Lowrider_Super_Mod_Garage_Sounds", false, 0)
    end

    local endTime = GetGameTimer() + duration
    while GetGameTimer() < endTime do
        if DoesEntityExist(vehicle) then
            SetVehicleCurrentRpm(vehicle, 1.0)
        end
        Wait(100)
    end

    if DoesEntityExist(vehicle) then
        SetVehicleCurrentRpm(vehicle, 0.0)
        if not engineWasOn then
            SetVehicleEngineOn(vehicle, false, true, true)
        end
    end

    if soundId ~= -1 then
        StopSound(soundId)
        ReleaseSoundId(soundId)
    end

    ClearPedTasks(ped)
    FreezeEntityPosition(ped, false)
    RemoveAnimDict(animDict)
end

local function EnsureTruckData(truckNet)
    if trucksData[truckNet] then
        return
    end

    trucksData[truckNet] = {
        lastClass = 0,
        vehs = {}
    }
end

local function GetClosestTruckPlayer(range)
    local ped = PlayerPedId()
    local pedCoords = GetEntityCoords(ped)
    local vehicles = GetGamePool("CVehicle")
    local selected = nil
    local min = range + 0.0001

    for i = 1, #vehicles do
        local veh = vehicles[i]
        local dist = #(pedCoords - GetEntityCoords(veh))

        if IsEntityAVehicle(veh) and dist <= range and carTruckConfig.list[GetEntityModel(veh)] then
            if dist < min then
                min = dist
                selected = veh
            end
        end
    end

    return selected
end

local function GetClosestLoadableVehicle(truck, truckConfig)
    local vehicles = GetGamePool("CVehicle")
    local selectedVehicle, selectedConfig = nil, nil
    local min = 9999.0
    local truckNet = VehToNet(truck)
    local truckData = trucksData[truckNet]

    for i = 1, #vehicles do
        local veh = vehicles[i]
        if veh ~= truck and not carTruckConfig.list[GetEntityModel(veh)] then
            local vehNet = VehToNet(veh)
            local alreadyOnTruck = truckData and truckData.vehs[vehNet]
            if not alreadyOnTruck and not IsEntityAttachedToEntity(veh, truck) then
                local dist = #(GetEntityCoords(veh) - GetEntityCoords(truck))
                local vehicleClass = GetVehicleClass(veh)
                local config = truckConfig.slotsVehicles[vehicleClass]

                if config and dist <= config.distance and dist < min then
                    min = dist
                    selectedVehicle = veh
                    selectedConfig = config
                end
            end
        end
    end

    return selectedVehicle, selectedConfig
end

local function CloseNui()
    if not nuiOpened then
        return
    end

    nuiOpened = false
    lastNuiClose = GetGameTimer()
    selectedTruck = nil
    SetNuiFocus(false, false)
    SendNUIMessage({ action = "close" })
end

local function OpenNui(truck)
    if nuiOpened then
        return
    end

    if actionInProgress then
        NotifySimple("aviso", "Aguarde a acao atual terminar.", 5000)
        return
    end

    if GetGameTimer() - lastNuiClose < 500 then
        return
    end

    nuiOpened = true
    selectedTruck = truck
    SetNuiFocus(true, true)
    SendNUIMessage({ action = "open" })
end

local function TryTowVehicle(truck)
    local truckConfig = carTruckConfig.list[GetEntityModel(truck)]
    if not truckConfig then
        NotifySimple("erro", "Essa carreta nao possui configuracao.", 5000)
        return
    end

    local vehicle, config = GetClosestLoadableVehicle(truck, truckConfig)
    if not vehicle then
        NotifySimple("erro", "Nenhum veiculo valido proximo da carreta.", 5000)
        return
    end

    local vehicleClass = GetVehicleClass(vehicle)
    if not config then
        NotifySimple("erro", "Esse tipo de veiculo nao pode subir nessa carreta.", 5000)
        return
    end

    local truckCoords = GetEntityCoords(truck)
    local vehicleCoords = GetEntityCoords(vehicle)
    if #(truckCoords - vehicleCoords) > config.distance then
        NotifySimple("erro", "Aproxime mais o veiculo da carreta.", 5000)
        return
    end

    local truckNet = VehToNet(truck)
    local vehicleNet = VehToNet(vehicle)
    EnsureTruckData(truckNet)

    if trucksData[truckNet].vehs[vehicleNet] then
        NotifySimple("aviso", "Esse veiculo ja esta na carreta.", 5000)
        return
    end

    local countVehs = CountTruckVehicles(truckNet)
    if countVehs >= config.maxVehicles then
        NotifySimple("erro", "Nao e possivel colocar mais veiculos aqui.", 5000)
        return
    end

    if trucksData[truckNet].lastClass > 0 and trucksData[truckNet].lastClass ~= vehicleClass then
        NotifySimple("erro", "Nao e possivel colocar veiculos de tipos diferentes em cima.", 5000)
        return
    end

    countVehs = countVehs + 1
    local pos = config.positions[countVehs]
    if not pos then
        NotifySimple("erro", "Posicao da carreta nao configurada para essa vaga.", 5000)
        return
    end

    trucksData[truckNet].vehs[vehicleNet] = true
    trucksData[truckNet].lastClass = vehicleClass

    PlayTowInteraction(vehicle, "Hydraulics_Up")
    AttachEntityToEntity(vehicle, truck, 20, pos.x, pos.y, pos.z, 0.0, 0.0, 0.0, false, false, true, false, 20, true)
    FreezeEntityPosition(vehicle, true)

    NotifySimple("sucesso", "Veiculo rebocado com sucesso.", 5000)
end

local function TryReleaseVehicle(truck)
    local truckNet = VehToNet(truck)
    if not trucksData[truckNet] then
        NotifySimple("aviso", "Nao ha veiculos para soltar.", 5000)
        return
    end

    local vehicle, vehicleNet = nil, nil
    for netId in pairs(trucksData[truckNet].vehs) do
        local tempVehicle = NetToVeh(netId)
        if tempVehicle and tempVehicle ~= 0 and DoesEntityExist(tempVehicle) then
            vehicle = tempVehicle
            vehicleNet = netId
            break
        end
    end

    if not vehicle then
        trucksData[truckNet] = nil
        NotifySimple("aviso", "Nao ha veiculos para soltar.", 5000)
        return
    end

    PlayTowInteraction(vehicle, "Hydraulics_Down")

    trucksData[truckNet].vehs[vehicleNet] = nil
    if CountTruckVehicles(truckNet) <= 0 then
        trucksData[truckNet] = nil
    end

    DetachEntity(vehicle, false, false)

    local dropPos = GetOffsetFromEntityInWorldCoords(truck, 0.0, -7.0, 0.0)
    SetEntityCoords(vehicle, dropPos.x, dropPos.y, dropPos.z, false, false, false, false)
    SetVehicleOnGroundProperly(vehicle)
    FreezeEntityPosition(vehicle, false)

    NotifySimple("sucesso", "Veiculo solto da carreta.", 5000)
end

CreateThread(function()
    while true do
        local sleepTime = 1000

        local ped = PlayerPedId()
        local pedCoords = GetEntityCoords(ped)
        local onFoot = not IsPedInAnyVehicle(ped, false)
        local truck = GetClosestTruckPlayer(20.0)

        if onFoot and truck and DoesEntityExist(truck) then
            local markerCoords = GetOffsetFromEntityInWorldCoords(truck, -1.8, -3.0, -1.0)
            local distance = #(pedCoords - markerCoords)

            if distance <= 10.0 then
                sleepTime = 0
                DrawMarker(27, markerCoords.x, markerCoords.y, markerCoords.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.65, 0.65, 0.65, 33, 150, 243, 150, false, false, 2, true, nil, nil, false)

                if distance <= 1.5 and not nuiOpened then
                    DrawText3D(markerCoords.x, markerCoords.y, markerCoords.z + 0.35, "Pressione ~b~E~w~ para abrir a ~g~carretinha~w~.")
                    if IsControlJustPressed(0, 38) and (GetGameTimer() - lastNuiClose >= 500) then
                        OpenNui(truck)
                    end
                end
            end
        end

        if nuiOpened then
            sleepTime = 0
            if IsControlJustPressed(0, 200) or IsControlJustPressed(0, 177) then
                CloseNui()
            end

            if not selectedTruck or selectedTruck == 0 or not DoesEntityExist(selectedTruck) then
                CloseNui()
            else
                local truckCoords = GetEntityCoords(selectedTruck)
                if #(pedCoords - truckCoords) > 20.0 then
                    CloseNui()
                end
            end
        end

        Wait(sleepTime)
    end
end)

RegisterNUICallback("close", function(_, cb)
    CloseNui()
    cb("ok")
end)

RegisterNUICallback("action", function(data, cb)
    local truck = selectedTruck
    CloseNui()

    if actionInProgress then
        NotifySimple("aviso", "Aguarde a acao atual terminar.", 5000)
        cb("ok")
        return
    end

    if not truck or truck == 0 or not DoesEntityExist(truck) then
        NotifySimple("erro", "Carreta invalida.", 5000)
        cb("ok")
        return
    end

    actionInProgress = true
    CreateThread(function()
        if data and data.action == "tow" then
            TryTowVehicle(truck)
        elseif data and data.action == "release" then
            TryReleaseVehicle(truck)
        end

        actionInProgress = false
    end)

    cb("ok")
end)

AddEventHandler("onResourceStop", function(resourceName)
    if resourceName == GetCurrentResourceName() then
        CloseNui()
    end
end)
