-- Headless check of client_training.lua on a virtual clock.  Run from the
-- resource folder:   lua tools/training.test.lua
local fails, total = 0, 0
local function ok(c, msg) total = total + 1 if not c then fails = fails + 1 print('  FAIL  ' .. msg) else print('  PASS  ' .. msg) end end

local clock, threads = 0, {}
local V = {}
V.__index = V
V.__add = function(a, b) return vec3(a.x + b.x, a.y + b.y, a.z + b.z) end
V.__sub = function(a, b) return vec3(a.x - b.x, a.y - b.y, a.z - b.z) end
V.__len = function(a) return math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z) end
function vec3(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end

-- The player. `since` is when his exercise started; while he's in it, the
-- exercise's bone goes up and down once every `period` ms (`still`: he holds).
local ped = { active = false, anim = false, refuse = false, dead = false, moving = false, xPressed = false,
              since = 0, period = 3000, still = false, frozen = false,
              pos = vec3(0, 0, 0), h = 0.0 }
local awards, notes, texts, cmds, targets, cleared = {}, {}, {}, {}, {}, 0
local exp, net, zones, removed, tasks = {}, {}, {}, 0, {}
local anims, objects, attached, faded = {}, {}, {}, { out = 0, inn = 0 }
-- Gym props by entity id, and other peds by id.
local props, others, nextObject = {}, {}, 500
function RegisterNetEvent(n, f) net[n] = f end
function TriggerServerEvent() end

function GetGameTimer() return clock end
function CreateThread(f) threads[#threads + 1] = { co = coroutine.create(f), at = clock } end
function Wait(ms) coroutine.yield(ms or 0) end
function RegisterCommand(n, f) cmds[n] = f end
function AddEventHandler() end
-- exports.ox_target:addModel(...)
_G.exports = setmetatable({}, { __call = function(_, n, f) exp[n] = f end,
    __index = function(_, k) if k == 'ox_target' then return {
        addModel = function(_, models, opts) targets[#targets + 1] = { models = models, opts = opts } end,
        addSphereZone = function(_, z) zones[#zones + 1] = z return #zones end,
        removeZone = function() removed = removed + 1 end } end end })
function GetCurrentResourceName() return 'vice_hud' end
function GetResourceState() return 'started' end
cache = { ped = 1 }
lib = { notify = function(t) notes[#notes + 1] = t.description end,
        showTextUI = function(t) texts[#texts + 1] = t end, hideTextUI = function() end,
        registerContext = function() end, showContext = function() end }
Config = { Skills = { enable = true }, Training = {
    enable = true, targetDistance = 2.0, setReps = 25, restSeconds = 60,
    exercises = {
        pushups = { label = 'Push-ups', scenario = 'S1', bone = 31086, xp = 20 },
        bench   = { label = 'Bench press', scenario = 'S2', bone = 57005, xp = 34, atProp = true },
        weights = { label = 'Free weights', scenario = 'S3', bone = 57005, xp = 28, station = true },
        chinups = { label = 'Chin-ups', scenario = 'S4', bone = 31086, xp = 30, atProp = true },
    },
    placements = {
        prop_muscle_bench_03 = { exercise = 'bench',   offset = vec3(0.020, -0.150, -0.260), turn = 180.0 },
        prop_muscle_bench_05 = { exercise = 'chinups', offset = vec3(-0.014, 0.800, -0.032), turn = 180.0 },
        prop_beach_bars_01   = { exercise = 'chinups', offset = vec3(-1.396, 0.139, 0.965),  turn = 180.0 },
    } } }
function ViceSkillAward(id, amt) awards[#awards + 1] = { id, amt } end
function PlayerPedId() return 1 end
function GetHashKey(s) return 'hash:' .. s end
function IsEntityDead(e) if e == 1 or e == nil then return ped.dead end return false end
function IsPedInAnyVehicle() return false end
function IsPedSwimming() return false end
function IsPedFalling() return false end
function IsPedRagdoll() return false end
function IsPedCuffed() return false end
function IsPedInMeleeCombat() return false end
function IsPedShooting() return false end
function IsControlJustPressed() return ped.xPressed end
function GetControlNormal() return ped.moving and 1.0 or 0.0 end
local function begin() ped.active = not ped.refuse if ped.active then ped.since = clock end end
function TaskStartScenarioInPlace() begin() end
function TaskStartScenarioAtPosition(_, sc, x, y, z, h) tasks[#tasks + 1] = { sc, x, y, z, h } begin() end
function IsPedUsingAnyScenario() return ped.active end
function ClearPedTasks() ped.active = false cleared = cleared + 1 end
function ClearPedTasksImmediately() ped.active = false ped.anim = false end
function GetPedBoneCoords()
    local z = 1.0
    if (ped.active or ped.anim) and not ped.still then
        z = z + 0.2 * math.cos(2 * math.pi * (clock - ped.since) / ped.period)
    end
    return vec3(ped.pos.x, ped.pos.y, z)
end
function DoesEntityExist(e) return e == 1 or props[e] ~= nil or objects[e] ~= nil end
function GetEntityCoords(e)
    if e == 1 then return ped.pos end
    local p = props[e] or others[e] or objects[e]
    return p and p.pos or vec3(0, 0, 0)
end
function GetEntityHeading(e) if e == 1 then return ped.h end return props[e] and props[e].h or 0.0 end
function GetEntityModel(e) return props[e] and GetHashKey(props[e].model) end
-- GTA's frame: heading turns x (right) and y (forward) anticlockwise.
function GetOffsetFromEntityInWorldCoords(e, x, y, z)
    local p, r = props[e], math.rad(props[e].h)
    return vec3(p.pos.x + x * math.cos(r) - y * math.sin(r), p.pos.y + x * math.sin(r) + y * math.cos(r), p.pos.z + z)
end
function GetGamePool() local l = { 1 } for id in pairs(others) do l[#l + 1] = id end return l end
function RequestAnimDict() end
function HasAnimDictLoaded() return true end
function RemoveAnimDict() end
function RequestModel() end
function HasModelLoaded() return true end
function SetModelAsNoLongerNeeded() end
function DoScreenFadeOut() faded.out = faded.out + 1 end
function DoScreenFadeIn() faded.inn = faded.inn + 1 end
function IsScreenFadedOut() return true end
function FreezeEntityPosition(_, f) ped.frozen = f end
function TaskPlayAnimAdvanced(_, dict, clip, x, y, z, rx, ry, h, bin, bout, dur, flag)
    anims[#anims + 1] = { dict = dict, clip = clip, x = x, y = y, z = z, h = h, flag = flag }
    ped.anim, ped.since = true, clock
end
function IsEntityPlayingAnim() return ped.anim end
function CreateObject(model, x, y, z) nextObject = nextObject + 1 objects[nextObject] = { model = model, pos = vec3(x, y, z) } return nextObject end
function SetEntityCollision() end
function GetPedBoneIndex(_, b) return b end
function AttachEntityToEntity(o, to, bone) attached[#attached + 1] = { o = o, to = to, bone = bone } end
function DeleteEntity(o) objects[o] = nil end
function SetEntityCoordsNoOffset(_, x, y, z) ped.pos = vec3(x, y, z) end
function SetEntityHeading(_, h) ped.h = h end

dofile('client_training.lua')

-- Run every thread on the virtual clock until all are idle or `limit` ms pass.
local function run(limit)
    local stop = clock + limit
    while clock < stop do
        local live = false
        for _, t in ipairs(threads) do
            if coroutine.status(t.co) ~= 'dead' then
                live = true
                if t.at <= clock then
                    local okc, wait = coroutine.resume(t.co)
                    assert(okc, wait)
                    t.at = clock + math.max(wait or 0, 16)
                end
            end
        end
        if not live then return end
        clock = clock + 16
    end
end
local function xpTotal() local n = 0 for _, a in ipairs(awards) do n = n + a[2] end return n end
local function fresh() awards = {}; clock = clock + 120000; ped.active, ped.anim = false, false end
local function pressX() ped.xPressed = true; run(100); ped.xPressed = false; run(2000) end
local function near(a, b) return math.abs(a - b) < 0.001 end

print('-- a full set')
cmds.pushups(); run(120000)
ok(#awards == 25, ('25 reps are paid over a full set (got %d)'):format(#awards))
ok(xpTotal() == 25 * 20, ('all of it Health XP at 20 per rep (got %d)'):format(xpTotal()))
ok(awards[1][1] == 'health', 'and only Health is ever paid')
ok(ped.active == false, 'the ped is released when the set ends')

print('-- rest')
local before = #awards
cmds.pushups(); run(2000)
ok(#awards == before, 'a new set within the rest period pays nothing')
ok(notes[#notes]:find('breath'), 'and says why')
clock = clock + 61000
cmds.pushups(); run(10000)
ok(#awards > before, 'after the rest a set can start again')

print('-- reps are counted from the movement')
fresh(); ped.period = 3000
cmds.pushups(); run(3000 * 6 + 1000)
ok(#awards == 6, ('one rep per down-and-up, 6 in 6 (got %d)'):format(#awards))
pressX()
fresh(); ped.period = 5200
cmds.pushups(); run(5200 * 3 + 1000)
ok(#awards == 3, ('a slow rep (a sit-up\'s 5 s) still counts once, 3 in 3 (got %d)'):format(#awards))
pressX()
fresh(); ped.period = 3000; ped.still = true
cmds.pushups(); run(15000)
ok(#awards == 0, ('holding still in the scenario counts nothing (got %d)'):format(#awards))
ped.still = false; pressX()

print('-- stopping early')
fresh()
cmds.pushups(); run(3300)
ok(#awards == 1, ('one rep after ~3.3 s (got %d)'):format(#awards))
ped.moving = true; run(400); ped.moving = false
local n = #awards; run(20000)
ok(#awards == n, 'moving ends the set: no further reps')
ok(ped.active == false, 'and the scenario is cleared')

print('-- a scenario that refuses to start')
fresh(); ped.refuse = true
cmds.pushups(); run(6000)
ok(#awards == 0, 'no XP for a set that never started')
ok(notes[#notes]:find('Cannot'), 'and it says so')
ped.refuse = false

print('-- knocked out of the scenario')
fresh()
cmds.pushups(); run(3300)
ped.active = false; run(5000)
local m = #awards
run(20000)
ok(m <= 1 and #awards == m, 'losing the scenario for over a second ends the set')

print('-- gym props')
ok(#targets == 2, ('ox_target got one model group per exercise, bench and chin-ups (got %d)'):format(#targets))
local groups = {}
for _, t in ipairs(targets) do groups[t.opts[1].name] = table.concat(t.models, ',') end
ok(groups.vice_hud_train_bench == 'prop_muscle_bench_03', 'the bench press is only on the bench that has one')
ok(groups.vice_hud_train_chinups == 'prop_beach_bars_01,prop_muscle_bench_05', 'chin-ups on the bars and the pull-up bench')
ok(cmds.bench == nil, 'prop-only exercises are not commands')
ok(cmds.weights == nil, 'free weights are not a command any more')
local function chinupsOn(id) for _, t in ipairs(targets) do if t.opts[1].name == 'vice_hud_train_chinups' then t.opts[1].onSelect({ entity = id }) end end end
local function benchOn(id) for _, t in ipairs(targets) do if t.opts[1].name == 'vice_hud_train_bench' then t.opts[1].onSelect({ entity = id }) end end end

print('-- chin-ups at the bar\'s own spot')
props[20] = { model = 'prop_beach_bars_01', pos = vec3(100.0, 200.0, 3.0), h = 0.0 }
fresh(); tasks = {}
chinupsOn(20); run(4000)
local t = tasks[#tasks]
ok(t and t[1] == 'S4' and near(t[2], 100.0 - 1.396) and near(t[3], 200.139) and near(t[4], 3.965),
   'started at the placement, from the prop\'s origin in its own frame')
ok(t and near(t[5], 180.0), 'facing the prop\'s heading turned by the placement')
ok(#awards == 1 and awards[1][2] == 30, 'and a rep pays the chin-ups XP')
pressX()
props[21] = { model = 'prop_beach_bars_01', pos = vec3(0.0, 0.0, 0.0), h = 90.0 }
fresh(); tasks = {}
chinupsOn(21); run(500)
t = tasks[#tasks]
ok(t and near(t[2], -0.139) and near(t[3], -1.396) and near(t[5], 270.0), 'a turned prop turns the spot and the heading with it')
pressX()
props[22] = { model = 'prop_muscle_bench_01', pos = vec3(0.0, 0.0, 0.0), h = 0.0 }
fresh(); tasks = {}
chinupsOn(22); run(6000)
ok(#tasks == 0 and #awards == 0, 'a model with no placement starts nothing')

print('-- the bench press: its rep clip, the bar, a fade')
props[30] = { model = 'prop_muscle_bench_03', pos = vec3(50.0, 60.0, 4.0), h = 0.0 }
ped.pos, ped.h = vec3(50.0, 58.0, 5.0), 33.0
fresh(); anims = {}; attached = {}; faded = { out = 0, inn = 0 }
benchOn(30); run(3000 * 4 + 1000)
local a = anims[#anims]
ok(a and a.dict == 'amb@prop_human_seat_muscle_bench_press@idle_a' and a.clip == 'idle_a', 'he plays the scenario\'s rep clip')
ok(a and near(a.x, 50.020) and near(a.y, 59.850) and near(a.z, 3.740) and near(a.h, 180.0), 'at the bench\'s point, facing along it')
ok(a and a.flag == 1, 'looped')
ok(ped.frozen, 'held there')
ok(#attached == 1 and objects[attached[1].o] and objects[attached[1].o].model == 'hash:prop_barbell_02' and attached[1].bone == 28422,
   'with the barbell in his hand')
ok(faded.out == 1 and faded.inn == 1, 'behind a fade in and out')
ok(#awards == 4 and awards[1][2] == 34, ('every press counted at the bench XP, 4 in 4 (got %d)'):format(#awards))
pressX()
ok(not ped.anim and not ped.frozen, 'X: off the bench, free to move')
ok(attached[1] and objects[attached[1].o] == nil, 'the barbell is gone')
ok(near(ped.pos.x, 50.0) and near(ped.pos.y, 58.0) and near(ped.pos.z, 5.0) and near(ped.h, 33.0), 'back where he stood')
ok(faded.out == 2 and faded.inn == 2, 'faded both ways')
n = #awards; run(10000)
ok(#awards == n, 'and nothing paid after')

print('-- a bench someone is on')
others[40] = { pos = vec3(50.3, 59.8, 3.8) }
fresh(); anims = {}
benchOn(30); run(2000)
ok(#anims == 0 and #awards == 0, 'is left alone')
ok(notes[#notes]:find('Someone'), 'and it says so')
others[40] = nil

print('-- placed gym stations')
run(2500)   -- let the ox_target wait loop finish
net['vice_hud:gym:sync']({ { id = 'gym_1', exercise = 'weights', x = 10.0, y = 20.0, z = 30.0, h = 90.0, radius = 1.5, label = 'Bench corner' },
                           { id = 'gym_2', exercise = 'nonsense', x = 0.0, y = 0.0, z = 0.0, h = 0.0 } })
ok(#zones == 1, ('one sphere zone per valid station; an unknown exercise is skipped (got %d)'):format(#zones))
ok(zones[1].radius == 1.5 and zones[1].coords.z == 31.0, 'radius honoured, target 1 m above the stored floor')
ok(zones[1].options[1].label == 'Bench corner', 'the station label is the target label')
fresh(); tasks = {}
zones[1].options[1].onSelect(); run(4200)
ok(#tasks > 0 and tasks[#tasks][1] == 'S3' and tasks[#tasks][2] == 10.0 and tasks[#tasks][5] == 90.0,
   'the scenario starts exactly at the station, facing its heading')
ok(#awards == 1 and awards[1][2] == 28, 'and a rep pays the weights XP')
net['vice_hud:gym:sync']({})
ok(removed >= 1, 'a new sync clears the old zones first, so a deleted station leaves no target')

print(('\n%d/%d passed'):format(total - fails, total))
os.exit(fails == 0 and 0 or 1)
