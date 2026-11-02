--[[ =========================================================================
     vice_hud — training: ways to earn the Health skill
     -------------------------------------------------------------------------
     Deliberate exercise. The ped plays a real GTA scenario (push-ups, sit-ups,
     free weights, chin-ups; the bench press its scenario's own rep clip) and
     each rep he does is counted and paid in Health XP. The Health skill
     (client_skills.lua) turns that XP into max health, and the HUD draws the
     longer bar.

     Jogging is not here: it is measured by the sampling loop in
     client_skills.lua, next to sprinting and swimming. Arm wrestling wins are
     paid by the server (see gk_armwrestle/server/match.lua).

     REPS ARE COUNTED FROM THE MOVEMENT
     A scenario exposes no rep events, but the ped's body does the rep: the
     exercise's `bone` (the head, or the right hand on the bar) goes down and
     back up once each. Counted on a timer instead (`secs` of scenario a rep),
     the count ran out of step with the presses. A set is capped
     (Config.Training.setReps) and followed by a compulsory rest, which is also
     what stops an idle ped farming XP: the ceiling is setReps x xp per
     restSeconds (and the server's own rate limit, server_skills.lua).

     WHERE ON A GYM PROP
     Config.Training.placements: the game's own scenario point on each prop
     model (where Muscle Beach's gym-goers train), turned with the prop. The
     bench press can't be the scenario for a player: it only plays for a ped
     holding its BARBELL prop set, and only for Muscle Beach's own models. So
     the player gets its rep clip at the bench's point, with that barbell
     (Prop_Barbell_02) in his hand, behind a short fade either way.

     ONLY THE HEALTH SKILL IS PAID. Stamina and focus are untouched by design.
     ====================================================================== --]]

local CFG = Config.Training
if not CFG or not CFG.enable then return end
-- client_skills.lua defines ViceSkillAward only when Config.Skills.enable is on;
-- without the skills system there is nothing to pay into.
if not Config.Skills or not Config.Skills.enable then return end

local exercising = false
local restUntil = 0

local function notify(description, kind)
    lib.notify({ id = 'vice_hud:train', title = 'Training', description = description,
                 type = kind or 'inform', duration = 3500 })
end

--- Anything that makes a workout the wrong thing to be doing right now.
local function blocked(ped)
    if IsEntityDead(ped) then return 'You are in no state to train.' end
    if IsPedInAnyVehicle(ped, false) then return 'Get out of the vehicle first.' end
    if IsPedSwimming(ped) or IsPedFalling(ped) or IsPedRagdoll(ped) then return 'Not here.' end
    if IsPedCuffed(ped) then return 'Not while restrained.' end
    if IsPedInMeleeCombat(ped) or IsPedShooting(ped) then return 'Not in the middle of a fight.' end
    return nil
end

local function stopped(ped)
    -- Movement or the cancel key ends the set. X (73) is the same cancel key the
    -- emote menus use, so it is already muscle memory.
    if IsControlJustPressed(0, 73) then return true end
    for _, c in ipairs({ 32, 33, 34, 35 }) do
        if math.abs(GetControlNormal(0, c)) > 0.5 then return true end
    end
    return false
end

-- One rep: the bone goes down to near the bottom of the range it covered in the
-- last few seconds and back up to near the top. The window is longer than half
-- the slowest rep (a sit-up's ~5 s) but forgets a get-down from standing, whose
-- top no push-up or sit-up comes back to. A pause, or the bar held up, counts
-- nothing.
local REP_WINDOW_MS, REP_MIN_RANGE, REP_MARGIN = 4500, 0.08, 0.3

local function repCounter()
    local recent, down = {}, false
    return function(z, now)
        recent[#recent + 1] = { now, z }
        while recent[1] and now - recent[1][1] > REP_WINDOW_MS do table.remove(recent, 1) end
        local lo, hi = math.huge, -math.huge
        for _, s in ipairs(recent) do
            if s[2] < lo then lo = s[2] end
            if s[2] > hi then hi = s[2] end
        end
        local range = hi - lo
        if range < REP_MIN_RANGE then return false end
        if not down and z <= lo + REP_MARGIN * range then
            down = true
        elseif down and z >= hi - REP_MARGIN * range then
            down = false
            return true
        end
        return false
    end
end

--- One set: reps counted off `ex.bone` while `doing()` holds, until the set is
--- full, the player stops, or he's out of it for over a second.
local function runSet(ex, ped, doing)
    local reps, lostFor = 0, 0.0
    local last = GetGameTimer()
    local target = CFG.setReps or 25
    local counted = repCounter()

    lib.showTextUI(('%s  0/%d  ·  [X] stop'):format(ex.label, target))

    while exercising do
        Wait(0)
        local t = GetGameTimer()
        local dt = (t - last) / 1000.0
        last = t

        if IsEntityDead(ped) or stopped(ped) then break end

        if doing() then
            lostFor = 0.0
            if counted(GetPedBoneCoords(ped, ex.bone, 0.0, 0.0, 0.0).z, t) then
                reps = reps + 1
                ViceSkillAward('health', ex.xp)
                lib.showTextUI(('%s  %d/%d  ·  [X] stop'):format(ex.label, reps, target))
                if reps >= target then
                    restUntil = GetGameTimer() + (CFG.restSeconds or 60) * 1000
                    notify(('%d reps. You are winded, rest a minute.'):format(reps), 'success')
                    break
                end
            end
        else
            -- Knocked out of it (hit, bumped, another script's task).
            lostFor = lostFor + dt
            if lostFor > 1.0 then break end
        end
    end

    lib.hideTextUI()
    return reps
end

-- The placement for a prop's model, by hash.
local placementByHash = {}
for name, place in pairs(CFG.placements or {}) do placementByHash[GetHashKey(name)] = place end

local BENCH_DICT, BENCH_CLIP = 'amb@prop_human_seat_muscle_bench_press@idle_a', 'idle_a'
local BARBELL = GetHashKey('prop_barbell_02')
local HAND_PROP = 28422       -- PH_R_Hand, where scenario props are held
local FADE_MS, BENCH_TAKEN = 300, 1.2

local function fadeOut()
    DoScreenFadeOut(FADE_MS)
    local untilAt = GetGameTimer() + 1000
    while not IsScreenFadedOut() and GetGameTimer() < untilAt do Wait(0) end
end

local function benchTaken(ped, pos)
    for _, other in ipairs(GetGamePool('CPed')) do
        if other ~= ped and not IsEntityDead(other) and #(GetEntityCoords(other) - pos) < BENCH_TAKEN then return true end
    end
    return false
end

--- The bench press at a bench's point: lying with the bar, its rep clip looped,
--- and back to where he stood after.
local function benchPress(ex, ped, pos, heading)
    if benchTaken(ped, pos) then notify('Someone is using that.', 'error') return false end
    RequestAnimDict(BENCH_DICT)
    RequestModel(BARBELL)
    local untilAt = GetGameTimer() + 5000
    while (not HasAnimDictLoaded(BENCH_DICT) or not HasModelLoaded(BARBELL)) and GetGameTimer() < untilAt do Wait(0) end
    if not HasAnimDictLoaded(BENCH_DICT) or not HasModelLoaded(BARBELL) then
        notify('Cannot do that here.', 'error')
        return false
    end

    local stood, stoodHeading = GetEntityCoords(ped), GetEntityHeading(ped)
    fadeOut()
    ClearPedTasksImmediately(ped)
    FreezeEntityPosition(ped, true)
    TaskPlayAnimAdvanced(ped, BENCH_DICT, BENCH_CLIP, pos.x, pos.y, pos.z, 0.0, 0.0, heading, 1000.0, -4.0, -1, 1, 0.0, 2, 0)
    local bar = CreateObject(BARBELL, stood.x, stood.y, stood.z, false, false, false)
    SetEntityCollision(bar, false, false)
    AttachEntityToEntity(bar, ped, GetPedBoneIndex(ped, HAND_PROP), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, false, false, false, false, 2, true)
    Wait(150)
    DoScreenFadeIn(FADE_MS)

    local reps = runSet(ex, ped, function() return IsEntityPlayingAnim(ped, BENCH_DICT, BENCH_CLIP, 3) end)

    if not IsEntityDead(ped) then fadeOut() end
    if DoesEntityExist(bar) then DeleteEntity(bar) end
    SetModelAsNoLongerNeeded(BARBELL)
    FreezeEntityPosition(ped, false)
    ClearPedTasksImmediately(ped)
    if not IsEntityDead(ped) then
        SetEntityCoordsNoOffset(ped, stood.x, stood.y, stood.z, false, false, false)
        SetEntityHeading(ped, stoodHeading)
    end
    RemoveAnimDict(BENCH_DICT)
    DoScreenFadeIn(FADE_MS)
    return reps > 0
end

--- Run one set of an exercise. `entity` is the gym prop for exercises that need
--- one (bench, chin-up bar); `at` = { x, y, z, h } is a placed gym station (the
--- ped is put to work exactly there, facing that way). Both nil for the
--- exercises that work anywhere.
local function train(key, entity, at)
    local ex = CFG.exercises[key]
    if not ex or exercising then return false end

    local ped = cache.ped or PlayerPedId()
    local why = blocked(ped)
    if why then notify(why, 'error') return false end

    local now = GetGameTimer()
    if now < restUntil then
        notify(('Catch your breath: %d s.'):format(math.ceil((restUntil - now) / 1000)), 'inform')
        return false
    end

    exercising = true

    if at then
        TaskStartScenarioAtPosition(ped, ex.scenario, at.x, at.y, at.z, at.h, 0, true, true)
    elseif ex.atProp and entity and DoesEntityExist(entity) then
        local place = placementByHash[GetEntityModel(entity)]
        if not place then exercising = false return false end
        local pos = GetOffsetFromEntityInWorldCoords(entity, place.offset.x, place.offset.y, place.offset.z)
        local heading = (GetEntityHeading(entity) + place.turn) % 360.0
        if key == 'bench' then
            local okSet = benchPress(ex, ped, pos, heading)
            exercising = false
            return okSet
        end
        TaskStartScenarioAtPosition(ped, ex.scenario, pos.x, pos.y, pos.z, heading, 0, true, true)
    else
        TaskStartScenarioInPlace(ped, ex.scenario, 0, true)
    end

    -- The scenario can refuse (occupied, no room, bad model). Give it a moment
    -- rather than paying for a set that never started. Using one counts from its
    -- first step (getting down for push-ups): IsPedActiveInScenario stays false
    -- through that, and after 3 s the set was cleared mid-way down.
    local started = false
    for _ = 1, 50 do
        Wait(100)
        if IsPedUsingAnyScenario(ped) then started = true break end
    end
    if not started then
        ClearPedTasks(ped)
        exercising = false
        notify('Cannot do that here.', 'error')
        return false
    end

    local reps = runSet(ex, ped, function() return IsPedUsingAnyScenario(ped) end)
    if IsPedUsingAnyScenario(ped) then ClearPedTasks(ped) end
    exercising = false
    return reps > 0
end

exports('Train', train)

-- Anywhere-exercises as commands. Bench and chin-ups need a real prop, so they
-- are target-only.
for key, ex in pairs(CFG.exercises) do
    if not ex.atProp and not ex.station then
        RegisterCommand(key, function() CreateThread(function() train(key) end) end, false)
    end
end

RegisterCommand('train', function()
    local opts = {}
    for key, ex in pairs(CFG.exercises) do
        if not ex.atProp and not ex.station then
            opts[#opts + 1] = { title = ex.label, description = ('%d Health XP per rep'):format(ex.xp),
                                onSelect = function() CreateThread(function() train(key) end) end }
        end
    end
    table.sort(opts, function(a, b) return a.title < b.title end)
    lib.registerContext({ id = 'vice_hud_train', title = 'Train', options = opts })
    lib.showContext('vice_hud_train')
end, false)

-- Placed gym stations (data/gym.json, authored from em_toolkit). The server
-- sends the whole list on join and on every change; the zones are rebuilt from
-- it rather than patched, so a delete cannot leave a stale target behind.
local stations = {}
local zoneIds = {}
local targetReady = false

local function clearZones()
    for _, id in ipairs(zoneIds) do pcall(function() exports.ox_target:removeZone(id) end) end
    zoneIds = {}
end

local function buildZones()
    clearZones()
    if not targetReady then return end
    for _, st in ipairs(stations) do
        local ex = CFG.exercises[st.exercise]
        if ex then
            local ok, id = pcall(function()
                return exports.ox_target:addSphereZone({
                    coords = vec3(st.x, st.y, st.z + 1.0),
                    radius = st.radius or CFG.stationRadius or 1.2,
                    debug = false,
                    options = { {
                        name = 'vice_hud_gym_' .. st.id,
                        label = st.label or ex.label,
                        icon = 'fa-solid fa-dumbbell',
                        distance = CFG.targetDistance or 2.0,
                        canInteract = function() return not exercising end,
                        onSelect = function() CreateThread(function() train(st.exercise, nil, st) end) end,
                    } },
                })
            end)
            if ok and id then zoneIds[#zoneIds + 1] = id end
        end
    end
end

RegisterNetEvent('vice_hud:gym:sync', function(list)
    stations = type(list) == 'table' and list or {}
    buildZones()
end)

--- Where each station's target is, for the em_toolkit builder's preview.
exports('GetGymTargets', function()
    local out = {}
    for _, st in ipairs(stations) do out[st.id] = vec3(st.x, st.y, st.z + 1.0) end
    return out
end)

CreateThread(function()
    Wait(2000)
    TriggerServerEvent('vice_hud:gym:request')
end)

-- Gym props. Targeting is part of this resource now (target/), so what is
-- waited for is the resource itself having finished starting.
CreateThread(function()
    local waited = 0
    local me = GetCurrentResourceName()
    while GetResourceState(me) ~= 'started' and waited < 30000 do Wait(500) waited = waited + 500 end
    if GetResourceState(me) ~= 'started' then
        print('^3[vice_hud]^7 ox_target not running: gym targets skipped (commands still work)')
        return
    end
    targetReady = true
    buildZones()

    local function option(key, icon)
        local ex = CFG.exercises[key]
        return {
            name = 'vice_hud_train_' .. key,
            label = ex.label,
            icon = icon,
            distance = CFG.targetDistance or 2.0,
            canInteract = function() return not exercising end,
            onSelect = function(data) CreateThread(function() train(key, data.entity) end) end,
        }
    end

    -- Each placement's model gets its own exercise's option (bench_05 is a
    -- pull-up station, so chin-ups).
    local byExercise = {}
    for name, place in pairs(CFG.placements or {}) do
        byExercise[place.exercise] = byExercise[place.exercise] or {}
        table.insert(byExercise[place.exercise], name)
    end
    local icons = { bench = 'fa-solid fa-dumbbell', chinups = 'fa-solid fa-person-walking-arrow-loop-left' }
    for key, models in pairs(byExercise) do
        table.sort(models)
        if CFG.exercises[key] then exports.ox_target:addModel(models, { option(key, icons[key] or 'fa-solid fa-dumbbell') }) end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if exercising then lib.hideTextUI() end
    clearZones()
end)
