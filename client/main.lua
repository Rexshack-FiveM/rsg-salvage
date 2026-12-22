-- The underwater salvage job: the docks, the search area, the sonar and the diving gear. The server decides everything that matters.
local player = GetResourceState('rsg-core') == 'started' and exports['rsg-core']:GetPlayerData() or nil
local state          -- the shift as the server sees it, or nil
local run = 0        -- goes up whenever the area changes; old threads see it and stop
local blips = {}     -- area, centre and docks while a run is on
local props = {}     -- [spot] = what lies on the sea bed, seen by this player only
local npcs, zones = {}, {}
local panelOn = false

AddEventHandler('rsg-core:client:dataChanged', function(data) player = data end)

local function notify(key, kind, ...) exports['rsg-core']:Notify({ description = L(key, ...), type = kind, icon = 'briefcase' }) end

local function help(key)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(L(key))
    EndTextCommandDisplayHelp(0, false, true, -1)
end

local function hired() return player ~= nil and type(player.jobs) == 'table' and player.jobs[Config.Job] ~= nil end
local function working() return player ~= nil and player.job ~= nil and player.job.name == Config.Job end
local function useTarget() return Config.UseTarget and GetResourceState('rsg-target') == 'started' end
local function doorOf(dock) return vector3(dock.npc.x, dock.npc.y, dock.npc.z + 1.0) end

local function call(name, ...)
    local res = Callback.await(name, ...)
    if not res or not res.ok then notify(res and res.err or 'err_generic', 'error') return false end
    return true
end

local function loadModel(model)
    if not IsModelInCdimage(model) then return false end
    RequestModel(model)
    local tries = 0
    while not HasModelLoaded(model) and tries < 100 do Wait(20) tries = tries + 1 end
    return HasModelLoaded(model)
end

---------------------------------------------------------------- panel
local function panel()
    if not state or IsPauseMenuActive() then
        if panelOn then SendNUIMessage({ action = 'hide' }) panelOn = false end
        return
    end
    panelOn = true
    local r = state.run
    SendNUIMessage({ action = 'panel', position = Config.PanelPosition, need = r and r.need, found = r and r.found, load = r and r.load,
        done = state.done, total = state.total,
        text = { title = L('panel_title'), status = L('stage_' .. state.stage), found = L('panel_found'), load = L('panel_load'),
            sonar = L('panel_sonar'), air = L('panel_air'), goUp = L('panel_go_up'), done = L('panel_done'), total = L('panel_total') } })
end

---------------------------------------------------------------- helpers
local function vehicleOf(net)
    if net and NetworkDoesNetworkIdExist(net) then
        local veh = NetworkGetEntityFromNetworkId(net)
        if veh ~= 0 and DoesEntityExist(veh) then return veh end
    end
end

local function atWheel(boat) return boat ~= nil and GetPedInVehicleSeat(boat, -1) == PlayerPedId() end

local function nameBlip(blip, key)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(L(key))
    EndTextCommandSetBlipName(blip)
    blips[#blips + 1] = blip
end

local function clearRun()
    for _, b in ipairs(blips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    for _, o in pairs(props) do if DoesEntityExist(o) then DeleteEntity(o) end end
    blips, props = {}, {}
end

-- The search area is a circle; there is no route line, as the game draws none on water.
local function drawArea(area)
    local c = Config.Areas[area].centre
    local circle = AddBlipForRadius(c.x, c.y, c.z, Config.AreaRadius)
    SetBlipColour(circle, 3)
    SetBlipAlpha(circle, 110)
    blips[#blips + 1] = circle
    local b = AddBlipForCoord(c.x, c.y, c.z)
    SetBlipSprite(b, 1)
    SetBlipColour(b, 3)
    SetBlipScale(b, 0.9)
    nameBlip(b, 'blip_area')
end

---------------------------------------------------------------- diving gear
local gear, gearProps = false, {}
local airLeft, lastAir, nextBeep = Config.Gear.air, 0, 0 -- airLeft: seconds left in the tank

-- One message when the air runs low and one when it is gone, with a beep every few seconds in between.
local function warnAir(before, now)
    local low = Config.Gear.lowAir
    if airLeft > low then return end
    if airLeft <= 0 then
        if before > 0 then notify('air_empty', 'error') end
    elseif before > low then
        notify('air_low', 'error', math.ceil(airLeft))
        nextBeep = 0
    end
    if Config.Gear.lowAirSound and now >= nextBeep then
        nextBeep = now + 5000
        PlaySoundFrontend(-1, '5_SEC_WARNING', 'HUD_MINI_GAME_SOUNDSET', true)
    end
end

local function dropProps()
    for _, o in ipairs(gearProps) do if DoesEntityExist(o) then DeleteEntity(o) end end
    gearProps = {}
end

local function wear(model, bone, x, y, z)
    model = joaat(model)
    if not loadModel(model) then return end
    local ped = PlayerPedId()
    local pos = GetEntityCoords(ped)
    local o = CreateObject(model, pos.x, pos.y, pos.z, true, true, false)
    SetModelAsNoLongerNeeded(model)
    if o == 0 then return end
    SetEntityCollision(o, false, false)
    AttachEntityToEntity(o, ped, GetPedBoneIndex(ped, bone), x, y, z, 180.0, 90.0, 0.0, true, true, false, false, 2, true)
    gearProps[#gearProps + 1] = o
end

local function setGear(on)
    local ped = PlayerPedId()
    if on then
        -- The game allows 50 seconds under water at most (SetPedMaxTimeUnderwater), so the tank is counted here. While
        -- it holds air the game's own breath is kept full; once empty, the diver has one normal breath to surface.
        -- Repeated while it is worn: a new character model loses these.
        local now = GetGameTimer()
        if not gear then airLeft, lastAir = Config.Gear.air, now end
        if IsPedSwimmingUnderWater(ped) then
            local before = airLeft
            airLeft = math.max(0, airLeft - (now - lastAir) / 1000)
            warnAir(before, now)
        else airLeft = Config.Gear.air end
        lastAir = now
        SetEnableScuba(ped, true)
        SetPedDiesInWater(ped, airLeft <= 0)
        if airLeft > 0 then SetPlayerUnderwaterTimeRemaining(PlayerId(), 100.0) end
        if not gear then
            gear = true
            if Config.Gear.props then
                wear('p_s_scuba_tank_s', 24818, -0.25, -0.25, 0.0)
                wear('p_s_scuba_mask_s', 12844, 0.0, 0.0, 0.0)
            end
        end
    elseif gear then
        gear = false
        dropProps()
        SetEnableScuba(ped, false)
        SetPedDiesInWater(ped, true)
    end
end

CreateThread(function()
    while true do
        Wait(500)
        if state or gear then
            local ped = PlayerPedId()
            if IsEntityDead(ped) or IsPedInAnyVehicle(ped, false) then setGear(false)
            -- A shift that ends under water leaves the gear on until the diver is up.
            elseif not state then setGear(gear and IsPedSwimmingUnderWater(ped))
            elseif IsPedSwimming(ped) or IsPedSwimmingUnderWater(ped) or gear and IsEntityInWater(ped) then setGear(true)
            else setGear(false) end
        end
    end
end)

---------------------------------------------------------------- a run
-- Puts a piece on the sea bed once the ground there is loaded, or leaves it at the game's own point.
local function placeProp(id, spot)
    local model, at = joaat(Config.Prop), Config.Areas[state.run.area].spots[spot]
    if not loadModel(model) or run ~= id or props[spot] then return end
    local found, ground = GetGroundZFor_3dCoord(at.x, at.y, at.z + 3.0, false)
    local z = found and at.z - ground < 9.0 and ground or at.z
    local o = CreateObject(model, at.x, at.y, z, false, false, false)
    SetModelAsNoLongerNeeded(model)
    if o == 0 then return end
    FreezeEntityPosition(o, true)
    props[spot] = o
end

local function has(list, value)
    for _, v in ipairs(list) do if v == value then return true end end
    return false
end

-- Hold E next to a piece. Letting go or drifting away starts over.
local function salvage(id, spot, prop, live)
    local res = Callback.await('begin', id, spot)
    if not res or not res.ok then notify(res and res.err or 'err_generic', 'error') Wait(1000) return end
    local start, length = GetGameTimer(), Config.SalvageSeconds * 1000
    while GetGameTimer() - start < length do
        Wait(0)
        if run ~= id or not DoesEntityExist(prop) or not IsControlPressed(0, 38) or IsEntityDead(PlayerPedId())
            or #(GetEntityCoords(PlayerPedId()) - GetEntityCoords(prop)) > Config.Reach + 1.0 then return end
        live((GetGameTimer() - start) / length)
    end
    if call('take', id, spot) then PlaySoundFrontend(-1, 'PICK_UP', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true) else Wait(1000) end
end

local function runLoop(id)
    local lastLive, nextPing, progress, sonar = 0, 0, nil, nil
    -- The part of the panel that changes all the time, at most ten times a second.
    local function live(value)
        progress = value
        local now = GetGameTimer()
        if now - lastLive < 100 then return end
        lastLive = now
        local air = gear and math.ceil(airLeft) or nil
        SendNUIMessage({ action = 'live', sonar = sonar, air = air, airMax = Config.Gear.air, low = air ~= nil and air <= Config.Gear.lowAir, progress = progress })
    end

    while run == id and state and state.run do
        local wait, r, now = 250, state.run, GetGameTimer()
        local ped = PlayerPedId()
        local pos, boat = GetEntityCoords(ped), vehicleOf(state.boat)
        local spots = Config.Areas[r.area].spots

        for spot, o in pairs(props) do
            if not has(r.left, spot) then
                if DoesEntityExist(o) then DeleteEntity(o) end
                props[spot] = nil
            end
        end

        -- The nearest piece that is left.
        local near, gap
        for _, i in ipairs(r.left) do
            local at = props[i] and DoesEntityExist(props[i]) and GetEntityCoords(props[i]) or spots[i]
            local d = #(pos - at)
            if not gap or d < gap then near, gap = i, d end
        end
        sonar = nil
        if near and #(vector2(pos.x, pos.y) - vector2(Config.Areas[r.area].centre.x, Config.Areas[r.area].centre.y)) < Config.AreaRadius + 100.0 then
            if gap <= Config.SonarRange then
                sonar = ('%d m'):format(math.floor(gap))
                if Config.SonarSound and now >= nextPing then
                    nextPing = now + math.floor(700 + 3300 * gap / Config.SonarRange)
                    local at = spots[near]
                    PlaySoundFromCoord(-1, 'SINGLE_BLIP_FROM_BOAT', at.x, at.y, at.z, 'ABIGAIL_SONAR_SOUNDSET', false, 0, false)
                end
            else
                sonar = L('sonar_none')
            end
            if gap < 60.0 and (not props[near] or not DoesEntityExist(props[near])) then
                props[near] = nil
                placeProp(id, near)
            end
        end
        live(nil)

        local prop = near and props[near]
        if prop and gap < Config.MarkerRange and not IsPedInAnyVehicle(ped, false) then
            wait = 0
            local at = GetEntityCoords(prop)
            DrawMarker(2, at.x, at.y, at.z + 1.4, 0.0, 0.0, 0.0, 180.0, 0.0, 0.0, 0.5, 0.5, 0.4, 56, 189, 248, 200, true, false, 2, false, nil, nil, false)
            if gap < Config.Reach then
                help('help_salvage')
                if IsControlPressed(0, 38) then
                    salvage(id, near, prop, live)
                    live(nil)
                end
            end
        end

        -- Selling: only with something on board, at any dock.
        if r.found > 0 and boat and atWheel(boat) then
            local at = GetEntityCoords(boat)
            for _, dock in ipairs(Config.Docks) do
                local d = dock.drop
                local far = #(vector2(at.x, at.y) - vector2(d.x, d.y))
                if far < 120.0 then
                    wait = 0
                    DrawMarker(1, d.x, d.y, d.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 8.0, 8.0, 3.0, 56, 189, 248, 120, false, false, 2, false, nil, nil, false)
                    if far < Config.UnloadRadius then
                        if GetEntitySpeed(boat) < 3.0 then
                            help('help_sell')
                            if IsControlJustPressed(0, 38) and not call('sell', id) then Wait(1000) end
                        else
                            help('help_slow')
                        end
                    end
                end
            end
        end
        Wait(wait)
    end
end

CreateThread(function()
    local paused = false
    while true do
        Wait(500)
        if state and IsPauseMenuActive() ~= paused then
            paused = not paused
            panel()
        end
    end
end)

---------------------------------------------------------------- server messages
RegisterNetEvent('rsg-salvage:client:shift', function(new)
    state = new
    local id = new.run and new.run.id or 0
    if id ~= run then
        run = id
        clearRun()
        if new.run then
            drawArea(new.run.area)
            CreateThread(function() runLoop(id) end)
        end
    end
    panel()
end)

RegisterNetEvent('rsg-salvage:client:shiftEnded', function()
    local boat, ped = state and vehicleOf(state.boat), PlayerPedId()
    run, state = 0, nil
    clearRun()
    panel()
    if boat and IsPedInVehicle(ped, boat, false) then TaskLeaveVehicle(ped, boat, 0) end
end)

---------------------------------------------------------------- engine
-- The boat is made by the server and the game does not always start its engine by itself, so it is started here: when the
-- driver sits down, and when they accelerate with the engine off. An empty or wrecked boat stays off.
local function startEngine(veh)
    local fuel = tonumber(Entity(veh).state.fuel)
    if (fuel and fuel <= 0) or GetVehicleEngineHealth(veh) <= 0 then return end
    SetVehicleNeedsToBeHotwired(veh, false)
    SetVehicleUndriveable(veh, false)
    SetVehicleEngineOn(veh, true, false, false)
end

CreateThread(function()
    local tries = 0
    while true do
        local wait, veh = 500, state and vehicleOf(state.boat)
        if veh and atWheel(veh) then
            wait = 200
            if GetIsVehicleEngineRunning(veh) then
                tries = 15 -- started; from now on the driver may switch it off
            elseif tries < 15 or IsControlPressed(0, 71) then -- 71: accelerate
                tries = tries + 1
                startEngine(veh)
            end
        else
            tries = 0
        end
        Wait(wait)
    end
end)

---------------------------------------------------------------- docks
local function hire() call('hire') end
local function startShift() call('start') end
local function endShift() call('stop') end

local function action() -- what the E key does at the dock worker
    if state then endShift() elseif hired() then startShift() else hire() end
end

local function options()
    local dist = Config.CounterDistance
    return {
        { name = 'salvage_hire', label = L('target_hire'), icon = 'fa-solid fa-briefcase', distance = dist, canInteract = function() return Config.OpenHiring and not hired() end, onSelect = hire },
        { name = 'salvage_start', label = L('target_start'), icon = 'fa-solid fa-anchor', distance = dist, canInteract = function() return hired() and not state end, onSelect = startShift },
        { name = 'salvage_stop', label = L('target_stop'), icon = 'fa-solid fa-flag-checkered', distance = dist, canInteract = function() return state ~= nil end, onSelect = endShift },
    }
end

local function removeZone(i)
    if zones[i] and GetResourceState('rsg-target') == 'started' then exports['rsg-target']:removeZone(zones[i]) end
    zones[i] = nil
end

-- An invisible spot, for Config.Npc = false or when the dock worker cannot be made.
local function addZone(i, dock)
    if zones[i] or not useTarget() then return end
    zones[i] = exports['rsg-target']:addSphereZone({ coords = doorOf(dock), radius = 1.3, name = 'rsg-salvage:dock' .. i, options = options() })
end

local function removeNpc(i)
    local n = npcs[i]
    if not n then return end
    npcs[i] = nil
    if n.target and GetResourceState('rsg-target') == 'started' then
        exports['rsg-target']:removeLocalEntity(n.ped, { 'salvage_hire', 'salvage_start', 'salvage_stop' })
    end
    if DoesEntityExist(n.ped) then DeleteEntity(n.ped) end
end

local function makeNpc(i, dock)
    local model, s = joaat(Config.Npc.Model), dock.npc
    if not loadModel(model) then return end
    local ped = CreatePed(26, model, s.x, s.y, s.z, s.w, false, false)
    SetModelAsNoLongerNeeded(model)
    if ped == 0 then return end
    SetEntityAsMissionEntity(ped, true, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetEntityInvincible(ped, true)
    SetPedCanRagdoll(ped, false)
    FreezeEntityPosition(ped, true)
    if Config.Npc.Scenario then TaskStartScenarioInPlace(ped, Config.Npc.Scenario, 0, true) end
    npcs[i] = { ped = ped }
end

CreateThread(function()
    while true do
        local pos = GetEntityCoords(PlayerPedId())
        for i, dock in ipairs(Config.Docks) do
            if not Config.Npc then
                addZone(i, dock)
            else
                local n, close = npcs[i], #(pos - doorOf(dock)) < Config.Npc.Range
                if n and (not close or not DoesEntityExist(n.ped)) then removeNpc(i) n = nil end
                if close and not n then makeNpc(i, dock) n = npcs[i] end
                if n then
                    removeZone(i)
                    if not n.target and useTarget() then
                        n.target = true
                        exports['rsg-target']:addLocalEntity(n.ped, options())
                    end
                elseif close then
                    addZone(i, dock)
                end
            end
        end
        Wait(1000)
    end
end)
-- A restarted rsg-target has forgotten everything; the loop above adds it again.
AddEventHandler('onClientResourceStart', function(res)
    if res ~= 'rsg-target' then return end
    zones = {}
    for _, n in pairs(npcs) do n.target = nil end
end)

CreateThread(function()
    if Config.Blip then
        for _, dock in ipairs(Config.Docks) do
            local b = AddBlipForCoord(dock.npc.x, dock.npc.y, dock.npc.z)
            SetBlipSprite(b, Config.Blip.sprite)
            SetBlipColour(b, Config.Blip.colour)
            SetBlipScale(b, Config.Blip.scale)
            SetBlipAsShortRange(b, true)
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentSubstringPlayerName(L('blip_dock'))
            EndTextCommandSetBlipName(b)
        end
    end
    while true do
        local wait, ped = 1000, PlayerPedId()
        if not useTarget() then
            local pos, d, gap = GetEntityCoords(ped), nil, nil
            for _, dock in ipairs(Config.Docks) do
                local far = #(pos - doorOf(dock))
                if not gap or far < gap then d, gap = doorOf(dock), far end
            end
            if gap < 20.0 then
                wait = 0
                DrawMarker(1, d.x, d.y, d.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.2, 1.2, 0.6, 56, 189, 248, 140, false, false, 2, false, nil, nil, false)
                if gap < Config.CounterDistance and not IsPedInAnyVehicle(ped, false) then
                    help(state and 'prompt_stop' or working() and 'prompt_start' or hired() and 'err_switch' or 'prompt_hire')
                    if IsControlJustPressed(0, 38) then action() end
                end
            end
        end
        Wait(wait)
    end
end)

if Config.Command then
    RegisterCommand(Config.Command, function() if state then endShift() else startShift() end end, false)
end
if Config.SkipCommand then
    RegisterCommand(Config.SkipCommand, function() call('skip') end, false)
end

exports('IsOnShift', function() return state ~= nil end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    clearRun()
    setGear(false)
    for i in ipairs(Config.Docks) do removeNpc(i) removeZone(i) end
end)
