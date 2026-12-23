-- The underwater salvage job. The server owns all of it: it picks the area and the places, decides what a piece is worth, checks
-- where the diver and the boat are and pays. The client shows the sonar and says when a piece is being worked on.
local core = exports['rsg-core']
local shifts = {}                             -- [src] = the shift
local busy, startedAt, skippedAt = {}, {}, {} -- cleared on logout: Enhanced reuses server IDs

local function fail(err) return { ok = false, err = err } end
local function notify(src, key, kind, icon, ...) core:Notify(src, { description = L(key, ...), type = kind, icon = icon or 'briefcase' }) end
local function flat(a, b) return #(vector2(a.x, a.y) - vector2(b.x, b.y)) end

local function pedOf(src)
    local ped = GetPlayerPed(src)
    if ped and ped ~= 0 then return ped end
end

-- The dock the player stands at, or nil.
local function atDock(src)
    local ped = pedOf(src)
    if not ped then return end
    local pos = GetEntityCoords(ped)
    for i, d in ipairs(Config.Docks) do
        if #(pos - vector3(d.npc.x, d.npc.y, d.npc.z + 1.0)) <= Config.CounterDistance + 3.0 then return i end
    end
end

local function working(src)
    local job = core:GetJob(src)
    return type(job) == 'table' and job.name == Config.Job
end

-- True when the player is at the wheel of their company boat.
local function driving(src, s)
    local ped = pedOf(src)
    return ped ~= nil and DoesEntityExist(s.boat) and GetPedInVehicleSeat(s.boat, -1) == ped
end

local function send(src, s)
    local r = s.run
    TriggerClientEvent('rsg-salvage:client:shift', src, {
        stage = s.stage, boat = s.net, done = s.done, total = s.total,
        run = r and { id = r.id, area = r.area, left = r.left, need = r.need, found = r.need - #r.left, load = r.value } or nil,
    })
end

-- Honest work: reputation through rsg-reputation when it runs. In its own thread, so the job never waits for it.
local function addReputation(src, points)
    Employment.Work(src, Config.Job, points) -- counts for the weekly job report of rsg-jobcentre
    local track = Config.Reputation and Config.Reputation.track
    if not track or (points or 0) <= 0 or GetResourceState('rsg-reputation') ~= 'started' then return end
    CreateThread(function()
        local ok, err = pcall(function() exports['rsg-reputation']:Add(src, track, points, 'job_salvage') end)
        if not ok then print(('^1[rsg-salvage] reputation failed: %s^0'):format(err)) end
    end)
end

local function remove(ent) if ent and DoesEntityExist(ent) then DeleteEntity(ent) end end

local function setFuel(boat)
    if GetResourceState('rsg-fuel') == 'started' then exports['rsg-fuel']:SetFuel(boat, Config.Boat.fuel)
    else Entity(boat).state:set('fuel', Config.Boat.fuel, true) end
end

-- Makes the boat and waits until it exists. Returns nil when that fails.
local function makeBoat(at)
    local veh = CreateVehicleServerSetter(joaat(Config.Boat.model), 'boat', at.x, at.y, at.z, at.w)
    local tries = 0
    while (not veh or veh == 0 or not DoesEntityExist(veh)) and tries < 40 do Wait(50) tries = tries + 1 end
    if veh and veh ~= 0 and DoesEntityExist(veh) then return veh end
end

-- Too fast to be real between two places? Reports it and returns true.
local function tooFast(src, from, to, since, what)
    local dist, took = flat(from, to), (GetGameTimer() - since) / 1000
    if dist <= Config.MaxSpeed * (took + 1.0) then return false end
    if GetResourceState('rsg-anticheat') == 'started' then
        exports['rsg-anticheat']:Flag(src, what, ('%dm in %ds'):format(math.floor(dist), math.floor(took)), 4)
    end
    return true
end

---------------------------------------------------------------- areas
-- Up to Config.Finds places in the area that no other diver was sent to, in random order.
local function freeSpots(area)
    local taken, free = {}, {}
    for _, s in pairs(shifts) do
        if s.run and s.run.area == area then for _, i in ipairs(s.run.left) do taken[i] = true end end
    end
    for i in ipairs(Config.Areas[area].spots) do if not taken[i] then free[#free + 1] = i end end
    for i = #free, 2, -1 do
        local j = math.random(i)
        free[i], free[j] = free[j], free[i]
    end
    for i = #free, Config.Finds + 1, -1 do free[i] = nil end
    return free
end

-- The area of this dock with the most free places; the last one only when nothing else is left.
local function pickArea(dock, last)
    local best, spots, score
    for _, area in ipairs(Config.Docks[dock].areas) do
        local free = freeSpots(area)
        local points = #free * 2 - (area == last and Config.Finds * 2 - 1 or 0) + math.random()
        if #free > 0 and (not score or points > score) then best, spots, score = area, free, points end
    end
    return best, spots
end

local function newRun(src, s, now)
    local area, spots = pickArea(s.dock, s.lastArea)
    if not area then s.stage, s.nextAt = 'wait', now + 30 return end
    s.runs = s.runs + 1
    s.lastArea = area
    s.run = { id = s.runs, area = area, left = spots, need = #spots, at = now, value = 0, scrap = 0,
        km = flat(Config.Docks[s.dock].drop, Config.Areas[area].centre) * 2 * Config.Pay.routeFactor / 1000,
        pos = GetEntityCoords(s.boat), moved = GetGameTimer() }
    s.stage = 'dive'
    send(src, s)
    notify(src, 'new_area', 'info')
end

-- Ends the run. wait: seconds until the next one.
local function dropRun(src, s, wait)
    s.run, s.stage, s.nextAt = nil, 'wait', os.time() + wait
    send(src, s)
end

local function rollLoot()
    local sum = 0
    for _, l in ipairs(Config.Loot) do sum = sum + l.chance end
    local n = math.random() * sum
    for _, l in ipairs(Config.Loot) do
        n = n - l.chance
        if n < 0 then return l end
    end
    return Config.Loot[1]
end

---------------------------------------------------------------- shifts
-- now: the player is gone, so nobody has to get out of the boat first.
local function endShift(src, reason, now)
    local s = shifts[src]
    if not s then return false end
    shifts[src] = nil
    TriggerClientEvent('rsg-salvage:client:shiftEnded', src) -- also at the character screen, where the player stays connected
    if now then
        remove(s.boat)
    else
        notify(src, reason, reason == 'shift_ended' and 'success' or 'warn')
        if s.done > 0 then notify(src, 'shift_summary', 'info', 'money', s.done, s.total) end
        SetTimeout(6000, function() remove(s.boat) end)
    end
    if Config.LogShift then
        core:Log('salvage', 'shift', { src = src, title = 'Salvage shift ended', level = 'info', fields = {
            { name = 'Pieces sold', value = tostring(s.done) }, { name = 'Earned', value = '$' .. s.total },
            { name = 'Minutes', value = tostring((os.time() - s.started) // 60) }, { name = 'End', value = reason } } })
    end
    return true
end

local function freeBay(dock)
    local vehicles = GetAllVehicles()
    for _, bay in ipairs(Config.Docks[dock].bays) do
        local clear = true
        for _, v in ipairs(vehicles) do
            if flat(GetEntityCoords(v), bay) < 6.0 then clear = false break end
        end
        if clear then return bay end
    end
end

Callback.register('hire', function(src)
    if not core:GetPlayerData(src) then return fail('err_generic') end
    if not Config.OpenHiring then return fail('err_closed') end
    if core:IsDead(src) or not atDock(src) then return fail('err_counter') end
    if core:HasJob(src, Config.Job) then return fail('err_switch') end
    if Employment.Apply(src, Config.Job) then return { ok = true } end -- rsg-jobcentre decides who gets the job
    if core:JobLimitReached(src, Config.Job) then return fail('err_limit') end
    if not core:SetJob(src, Config.Job, Config.Grade) then return fail('err_generic') end
    if Config.LogHire then core:Log('salvage', 'hire', { src = src, title = 'Hired as a salvage diver', level = 'info' }) end
    notify(src, 'hired', 'success')
    return { ok = true }
end)

local function start(src)
    if shifts[src] then return fail('err_on_shift') end
    if not core:GetPlayerData(src) or core:IsDead(src) then return fail('err_generic') end
    if not working(src) then return fail(core:HasJob(src, Config.Job) and 'err_switch' or 'err_job') end
    local dock = atDock(src)
    if not dock then return fail('err_counter') end
    if startedAt[src] and os.time() - startedAt[src] < Config.StartCooldown then return fail('err_shift_cooldown') end
    local bay = freeBay(dock)
    if not bay then return fail('err_bays') end
    local boat = makeBoat(bay)
    if not boat then return fail('err_generic') end
    -- The player may have left or changed job while the boat was being made.
    if not working(src) or not atDock(src) then remove(boat) return fail('err_generic') end
    SetVehicleNumberPlateText(boat, ('%s%04d'):format(Config.Boat.plate:sub(1, 4), math.random(0, 9999)))
    SetVehicleDoorsLocked(boat, 1)
    setFuel(boat)
    local now = os.time()
    startedAt[src] = now
    local s = { boat = boat, net = NetworkGetNetworkIdFromEntity(boat), dock = dock, stage = 'mount', started = now, seen = now, runs = 0, done = 0, total = 0 }
    shifts[src] = s
    send(src, s)
    notify(src, 'shift_started', 'success')
    return { ok = true }
end

-- One request at a time for each player, and an error never leaves the player stuck.
local function guarded(name, fn)
    Callback.register(name, function(src, ...)
        if busy[src] then return fail('err_generic') end
        busy[src] = true
        local ok, res = pcall(fn, src, ...)
        busy[src] = nil
        if not ok then print(('^1[rsg-salvage] %s failed: %s^0'):format(name, res)) return fail('err_generic') end
        return res
    end)
end

guarded('start', start)

Callback.register('stop', function(src)
    if not endShift(src, 'shift_ended') then return fail('err_no_shift') end
    return { ok = true }
end)

Callback.register('skip', function(src)
    local s, now = shifts[src], os.time()
    if not s then return fail('err_no_shift') end
    if not s.run then return fail('err_no_area') end
    if s.run.need > #s.run.left then return fail('err_sell_first') end
    if skippedAt[src] and now - skippedAt[src] < Config.SkipCooldown then return fail('err_skip_cooldown') end
    skippedAt[src] = now
    notify(src, 'area_skipped', 'info')
    dropRun(src, s, Config.NextSeconds)
    return { ok = true }
end)

---------------------------------------------------------------- diving and selling
-- The run the client talks about, when the player is fit to work on it.
local function runOf(src, id)
    local s = shifts[src]
    local r = s and s.run
    if not r or r.id ~= id or core:IsDead(src) or not working(src) or not DoesEntityExist(s.boat) then return end
    return s, r
end

-- Where a piece is in the list of what is left, when the diver is next to it.
local function besideSpot(src, r, spot)
    local ped = pedOf(src)
    if not ped or GetVehiclePedIsIn(ped, false) ~= 0 then return end
    for at, i in ipairs(r.left) do
        if i == spot then
            local place, pos = Config.Areas[r.area].spots[i], GetEntityCoords(ped)
            -- The piece lies on the sea bed, which can be a few metres below the game's own point.
            if flat(pos, place) <= Config.Reach + 4.0 and math.abs(pos.z - place.z) <= 14.0 then return at end
            return
        end
    end
end

Callback.register('begin', function(src, id, spot)
    local s, r = runOf(src, id)
    if not s or not besideSpot(src, r, spot) then return fail('err_generic') end
    r.spot, r.since = spot, GetGameTimer()
    return { ok = true }
end)

Callback.register('take', function(src, id, spot)
    local s, r = runOf(src, id)
    local at = s and r.spot == spot and besideSpot(src, r, spot)
    if not at or GetGameTimer() - r.since < Config.SalvageSeconds * 1000 - 500 then return fail('err_generic') end
    local pos = GetEntityCoords(pedOf(src))
    if tooFast(src, r.pos, pos, r.moved, 'salvage_dive') then return fail('err_generic') end
    table.remove(r.left, at) -- before anything else, so one piece can never be taken twice
    r.spot, r.since, r.pos, r.moved = nil, nil, pos, GetGameTimer()
    local loot = rollLoot()
    r.value = r.value + math.random(loot.value[1], loot.value[2])
    if loot.scrap then r.scrap = r.scrap + math.random(loot.scrap[1], loot.scrap[2]) end
    s.seen = os.time()
    if #r.left == 0 then s.stage = 'return' end
    send(src, s)
    notify(src, 'found', 'success', nil, L('find_' .. loot.name))
    if #r.left == 0 then notify(src, 'area_done', 'info') end
    return { ok = true }
end)

-- Gives the scrap and returns how many pieces did not fit.
local function giveScrap(src, count)
    if not Config.ScrapItem or count <= 0 then return 0, 0 end
    if GetResourceState('rsg-inventory') ~= 'started' then return 0, count end
    local given = 0
    while given < count and exports['rsg-inventory']:AddItem(src, Config.ScrapItem, 1) do given = given + 1 end
    return given, count - given
end

guarded('sell', function(src, id)
    local s, r = runOf(src, id)
    if not s or not driving(src, s) then return fail('err_generic') end
    local found = r.need - #r.left
    if found == 0 then return fail('err_empty') end
    local pos, dock = GetEntityCoords(s.boat), nil
    for i, d in ipairs(Config.Docks) do if flat(pos, d.drop) <= Config.UnloadRadius + 6.0 then dock = i end end
    if not dock then return fail('err_generic') end
    if tooFast(src, r.pos, pos, r.moved, 'salvage_sale') then return fail('err_generic') end

    local P, full = Config.Pay, #r.left == 0
    dropRun(src, s, Config.NextSeconds) -- before paying, so one load can never be paid twice
    s.dock = dock
    local given, over = giveScrap(src, r.scrap)
    -- A part load earns that part of the trip money, so one piece from every area is not the best way to work.
    local sum = r.value + P.perKm * r.km * found / r.need + (full and P.full or 0) + over * Config.ScrapValue
    sum = math.floor(Economy.Price('fare', math.floor(sum)))
    if sum > 0 and not core:AddMoney(src, Config.PayTo, sum, 'job:salvage') then
        sum = 0
        notify(src, 'err_generic', 'error')
    else
        notify(src, full and 'sold_full' or 'sold', 'success', 'money', sum)
        if given > 0 then notify(src, 'got_scrap', 'info', nil, given) end
        local rep = Config.Reputation
        addReputation(src, rep and rep.load + (full and rep.full or 0) or 1)
    end
    s.done, s.total, s.seen = s.done + found, s.total + sum, os.time()
    if DoesEntityExist(s.boat) then setFuel(s.boat) end
    if shifts[src] == s then send(src, s) end
    if Config.LogLoads then
        core:Log('salvage', 'load', { src = src, title = 'Salvage sold', level = 'success', fields = {
            { name = 'Pieces', value = ('%d of %d'):format(found, r.need) }, { name = 'Scrap', value = tostring(given) }, { name = 'Paid', value = '$' .. sum } } })
    end
    return { ok = true }
end)

---------------------------------------------------------------- once a second
local function tick(src, s, now)
    if not working(src) then return endShift(src, 'end_job') end
    if core:IsDead(src) then return endShift(src, 'end_dead') end
    if not DoesEntityExist(s.boat) then return endShift(src, 'end_boat') end
    local inBoat = driving(src, s)
    if inBoat then s.seen, s.driven = now, true end
    -- Engine health is only trusted once somebody's game has reported it, so not before the first drive.
    if s.driven and GetVehicleEngineHealth(s.boat) <= 0 then return endShift(src, 'end_boat') end
    if now - s.seen > Config.IdleSeconds then return endShift(src, 'end_idle') end

    if s.stage == 'mount' then
        if inBoat then newRun(src, s, now) end
    elseif s.stage == 'wait' then
        if inBoat and now >= s.nextAt then newRun(src, s, now) end
    elseif now - s.run.at > Config.AreaTimeout then
        notify(src, 'area_timeout', 'warn')
        dropRun(src, s, Config.NextSeconds)
    end
end

CreateThread(function()
    while true do
        Wait(1000)
        local now, list = os.time(), {}
        for src in pairs(shifts) do list[#list + 1] = src end -- a shift can end inside tick
        for _, src in ipairs(list) do
            if shifts[src] then
                local ok, err = pcall(tick, src, shifts[src], now)
                if not ok then print(('^1[rsg-salvage] %s^0'):format(err)) end
            end
        end
    end
end)

AddEventHandler('rsg-core:server:jobChanged', function(src, job)
    if shifts[src] and (not job or job.name ~= Config.Job) then endShift(src, 'end_job') end
end)

local function gone(src)
    endShift(src, 'logout', true)
    busy[src], startedAt[src], skippedAt[src] = nil, nil, nil
end
AddEventHandler('rsg-core:server:playerUnloaded', gone)
AddEventHandler('playerDropped', function() gone(source) end)
AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for _, s in pairs(shifts) do remove(s.boat) end
end)

exports('IsOnShift', function(src) return shifts[tonumber(src)] ~= nil end)
exports('GetDivers', function()
    local out = {}
    for src in pairs(shifts) do out[#out + 1] = src end
    return out
end)
