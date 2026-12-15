-- Off-game test of the ACU time-to-death flee (hook AI/M28ACU.lua, function WAFLAcuTtdFlee), Lua 5.0.
-- Run from the repo root:  .cache/lua50/lua50 tools/test_acu_ttd.lua
local HOOK = (arg and arg[1]) or 'mod/WAFL_DarkLegacyAIPatch/hook/mods/DarkLegacyAI/lua/AI/M28ACU.lua'
function LOG() end
function GetGameTimeSeconds() return 0 end
local cfg = { AcuSafety = true, AcuTimeToDeath = true }
function import(p)
    if string.find(p, 'M28Config', 1, true) then return { DLAIPatchCfg = cfg } end
    return {}
end
dofile(HOOK)
local flee = WAFLAcuTtdFlee
assert(flee, 'WAFLAcuTtdFlee not defined by the hook')

-- Legacy-like ACU: 10000 hp + 55000 shield, speed 1.7, 400 m to the base (esc = (400-30)/1.7 = 217 s), margin 1.5
local E, DPS, DIST, SPEED, M, SAFE = 65000, 200, 400, 1.7, 1.5, 30
local function fresh() return {} end

-- 1. no damage taken: no flee
local st = fresh()
assert(flee(st, 100, E, DPS, 0, 0, DIST, SPEED, M, SAFE) == nil, 'first sample: no estimate')
assert(flee(st, 102, E, DPS, 9e9, 0, DIST, SPEED, M, SAFE) == nil, 'no damage: no flee')

-- 2. the 28271025 pattern: 65000 -> 40000 in 2 s (12500/s), ttd 3.2 s << escape 217 s -> flee
st = fresh() flee(st, 100, E, DPS, 9e6, 0, DIST, SPEED, M, SAFE)
local why = flee(st, 102, 40000, DPS, 9e6, 0, DIST, SPEED, M, SAFE)
assert(why and string.find(why, 'temps avant mort', 1, true), 'heavy loss far from base must flee')

-- 3. latch: damage stops but the flee holds until arrival in the safe zone
assert(flee(st, 104, 40000, DPS, 9e6, 0, DIST, SPEED, M, SAFE) == why, 'flee latched while damage is 0')
assert(flee(st, 106, 40000, DPS, 9e6, 0, 20, SPEED, M, SAFE) == nil, 'arrived in the safe zone: flee over')
assert(st.run == nil, 'latch released')
assert(flee(st, 120, 40000, DPS, 9e6, 0, DIST, SPEED, M, SAFE) == nil, 'long after release (stale sample): no flee')

-- 4. counter-attack: attackers die before the ACU does -> stay and fight
st = fresh() flee(st, 100, E, 5000, 100, 0, DIST, SPEED, M, SAFE)
assert(flee(st, 102, 61000, 5000, 100, 0, DIST, SPEED, M, SAFE) == nil, 'ACU kills 100 hp of attackers in 0.02 s: stays')

-- 5. same loss, attackers too tough for the ACU alone, but allies in the zone tip the fight
st = fresh() flee(st, 100, E, 200, 12000, 0, DIST, SPEED, M, SAFE)
assert(flee(st, 102, 61000, 200, 12000, 0, DIST, SPEED, M, SAFE), 'alone: kill 60 s * 1.5 > ttd 30 s -> flee')
st = fresh() flee(st, 100, E, 200, 12000, 3, DIST, SPEED, M, SAFE)
assert(flee(st, 102, 61000, 200, 12000, 3, DIST, SPEED, M, SAFE) == nil, 'with allies (x4): kill 15 s * 1.5 <= ttd 30 s -> stays')

-- 6. scales with the ACU: same damage rate, 60 from the base (escape 17.6 s x 1.5 = 26 s)
st = fresh() flee(st, 100, E, DPS, 9e6, 0, 90, SPEED, M, SAFE)
assert(flee(st, 102, E - 25000, DPS, 9e6, 0, 90, SPEED, M, SAFE), 'standard ACU: ttd 5 s < 26 s -> flee')
st = fresh() flee(st, 100, 650000, DPS, 9e6, 0, 90, SPEED, M, SAFE)
assert(flee(st, 102, 650000 - 25000, DPS, 9e6, 0, 90, SPEED, M, SAFE) == nil, '10x tougher ACU: ttd 52 s > 26 s -> stays')

-- 7. close to the base: escape time small, a slow loss does not flee
st = fresh() flee(st, 100, E, DPS, 9e6, 0, 60, SPEED, M, SAFE)
assert(flee(st, 102, E - 100, DPS, 9e6, 0, 60, SPEED, M, SAFE) == nil, 'slow loss near the base: no flee')

-- 8. stale sample (ACU not evaluated for > 10 s): restart without estimate
st = fresh() flee(st, 100, E, DPS, 9e6, 0, DIST, SPEED, M, SAFE)
assert(flee(st, 200, 1000, DPS, 9e6, 0, DIST, SPEED, M, SAFE) == nil, 'stale sample ignored')
print('ok: 8 scenarios')
