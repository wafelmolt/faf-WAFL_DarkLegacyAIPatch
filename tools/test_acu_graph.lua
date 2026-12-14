-- Off-game test and benchmark of the ACU order state graph (hook AI/M28Orders.lua), Lua 5.0.
-- Run from the repo root:
--   .cache/lua50/lua50 tools/test_acu_graph.lua                      scenarios (asserts)
--   .cache/lua50/lua50 tools/test_acu_graph.lua <hook.lua> bench     benchmark of any hook version
local HOOK = (arg and arg[1] and arg[1] ~= 'bench') and arg[1]
    or 'mod/WAFL_DarkLegacyAIPatch/hook/mods/DarkLegacyAI/lua/AI/M28Orders.lua'
local BENCH = arg and (arg[1] == 'bench' or arg[2] == 'bench')

-- engine and M28 stubs --------------------------------------------------------
categories = { COMMAND = 1, DIRECTFIRE = 2, INDIRECTFIRE = 4, EXPERIMENTAL = 8 }
local now = 100
function GetGameTimeSeconds() return now end
function GetGameTick() return now * 10 end
function LOG(s) if not BENCH then print(s) end end
function EntityCategoryContains(cat, x)
    local id = type(x) == 'table' and x.UnitId or x
    return id == 'xacu'
end
local cfg = { AcuOrderTrace = true, AcuStateGraph = true, AcuKiteMargin = 12 }
if arg and arg[3] == 'graph-only' then cfg.AcuOrderTrace = false end
if arg and arg[3] == 'trace-only' then cfg.AcuStateGraph = false end
function import(p)
    if string.find(p, 'M28Config', 1, true) then return { DLAIPatchCfg = cfg } end
    return { refiDFRange = 'dfr' }
end
local issued = {}
local function rec(kind) return function(u, a, b, c, d) table.insert(issued, kind .. ':' .. tostring(d or c)) return 'ok' end end
IssueTrackedMove = function(u, pos, dist, add, desc) table.insert(issued, 'Move:' .. tostring(desc)) end
IssueTrackedAggressiveMove = function(u, pos, dist, add, desc) table.insert(issued, 'AggMove:' .. tostring(desc)) end
IssueTrackedAttackMove = rec('AtkMove') IssueTrackedAttack = rec('Attack') IssueTrackedOvercharge = rec('OC')
IssueTrackedGuard = rec('Guard') IssueTrackedRepair = rec('Repair')
IssueTrackedReclaim = function(u, t, add, desc) table.insert(issued, 'Reclaim:' .. tostring(desc)) end
IssueTrackedBuild = rec('Build') IssueTrackedMoveAndBuild = rec('MoveBuild')
IssueTrackedUpgrade = rec('Upgrade') IssueTrackedEnhancement = rec('Enh')

if BENCH then   -- the callee must cost nothing, or the benchmark measures the stub
    local nop = function() end
    IssueTrackedMove, IssueTrackedAggressiveMove, IssueTrackedAttackMove, IssueTrackedAttack = nop, nop, nop, nop
    IssueTrackedOvercharge, IssueTrackedGuard, IssueTrackedRepair, IssueTrackedReclaim = nop, nop, nop, nop
    IssueTrackedBuild, IssueTrackedMoveAndBuild, IssueTrackedUpgrade, IssueTrackedEnhancement = nop, nop, nop, nop
end
local px, pz, threat, qEmpty = 0, 0, true, false
local brain = { GetNumUnitsAroundPoint = function() return threat and 3 or 0 end }
local acu = { UnitId = 'xacu', Dead = false, dfr = 30,
    GetPosition = function() return { px, 0, pz } end,
    GetAIBrain = function() return brain end,
    GetCommandQueue = function() if qEmpty then return {} end return { {} } end }
local eng = { UnitId = 'xeng', Dead = false }

dofile(HOOK)

if BENCH then
    local function clock(f, n) local t = os.clock() f(n) return (os.clock() - t) / n * 1e9 end
    local tgt = { 30, 0, 0 }
    local base = IssueTrackedMove
    local N = 2000000
    local raw = function(u, pos, dist, add, desc) end   -- what an unhooked call costs (empty callee)
    local ns0 = clock(function(n) for i = 1, n do raw(eng, tgt, 5, false, 'EngMove') end end, N)
    -- non-ACU units: the hot path, hundreds of engineers
    local ns = clock(function(n) for i = 1, n do IssueTrackedMove(eng, tgt, 5, false, 'EngMove') end end, N)
    print(string.format('empty call      : %7.0f ns/call', ns0))
    print(string.format('non-ACU order   : %7.0f ns/call  (+%.0f)', ns, ns - ns0))
    -- ACU, same game second (events cached), order allowed or dropped; stub callee clears `issued`
    local ns2 = clock(function(n) for i = 1, n do IssueTrackedMove(acu, tgt, 5, false, 'ACUAM') end end, 200000)
    print(string.format('ACU order       : %7.0f ns/call', ns2))
    -- ACU, order class without a distance test (zone move): the position read is skipped
    local ns3 = clock(function(n) for i = 1, n do IssueTrackedMove(acu, tgt, 5, false, 'ACMLZ3') end end, 200000)
    print(string.format('ACU zone order  : %7.0f ns/call', ns3))
    return
end

-- scenarios ---------------------------------------------------------------------
local function reset() issued = {} acu.WAFL_ACUState = nil acu.WAFL_OrderLog = nil px, pz, threat, qEmpty = 0, 0, true, false now = now + 10 end
local function last() return issued[table.getn(issued)] end
local function count() return table.getn(issued) end

-- 1. kite / approach: hysteresis by distance, no timer
reset()
local T = { 30, 0, 0 }
IssueTrackedMove(acu, T, 5, false, 'ACUAM')                  assert(last() == 'Move:ACUAM', 'approach allowed')
IssueTrackedMove(acu, { -50, 0, 0 }, 6, false, 'ACUKit')     assert(last() == 'Move:ACUKit', 'first kite allowed (dIn = 30)')
px = -6
local n = count()
IssueTrackedMove(acu, T, 5, false, 'ACUAM')                  assert(count() == n, 'approach DROPPED while kiting at d=36 <= 30+12')
px = -14
IssueTrackedMove(acu, T, 5, false, 'ACUAM')                  assert(last() == 'Move:ACUAM', 'approach allowed once d=44 > 42')
n = count()
IssueTrackedMove(acu, { -50, 0, 0 }, 6, false, 'ACUKit')     assert(count() == n, 'kite DROPPED while farther than when we last kited')
px = 0
IssueTrackedMove(acu, { -50, 0, 0 }, 6, false, 'ACUKit')     assert(last() == 'Move:ACUKit', 'kite allowed again at d=30')

-- 2. zone latch: other zones dropped until the task completes
reset()
IssueTrackedMove(acu, T, 6, false, 'ACMLZ18')                assert(last() == 'Move:ACMLZ18')
n = count()
IssueTrackedMove(acu, T, 6, false, 'ACMLZ34')                assert(count() == n, 'other zone dropped')
IssueTrackedMove(acu, T, 6, false, 'ACMLZ18')                assert(count() == n + 1, 'same zone re-issued')
qEmpty = true now = now + 1                                  -- task complete (queue empty event)
IssueTrackedMove(acu, T, 6, false, 'ACMLZ34')                assert(last() == 'Move:ACMLZ34', 'new zone after completion')

-- 3. reclaim (M28Engineer) vs zone move: whoever starts first runs to completion
reset() threat = false
IssueTrackedMove(acu, T, 6, false, 'ACMLZ5')
n = count()
IssueTrackedReclaim(acu, {}, false, 'ReclLZSeg')             assert(count() == n, 'reclaim dropped during travel')
qEmpty = true now = now + 1
IssueTrackedReclaim(acu, {}, false, 'ReclLZSeg')             assert(last() == 'Reclaim:ReclLZSeg', 'reclaim after travel completes')
qEmpty = false n = count() now = now + 1
IssueTrackedMove(acu, T, 6, false, 'ACMLZ7')                 assert(count() == n, 'zone move dropped during reclaim')

-- 4. flee commitment, released by the threat event
reset()
IssueTrackedMove(acu, T, 5, false, 'Runa')                   assert(last() == 'Move:Runa')
n = count()
IssueTrackedMove(acu, T, 5, false, 'ACUAM')                  assert(count() == n, 'attack dropped while fleeing under threat')
IssueTrackedMove(acu, T, 6, false, 'ACMLZ9')                 assert(count() == n, 'zone move dropped while fleeing')
threat = false now = now + 1
IssueTrackedMove(acu, T, 5, false, 'ACUAM')                  assert(last() == 'Move:ACUAM', 'attack allowed once the threat is gone')
IssueTrackedOvercharge(acu, {}, false, 'OC')                 assert(last() == 'OC:OC', 'overcharge passes outside a flee')

-- 4b. RUN beats OC: an OC issued after the flee order in the same cycle must not cancel the retreat
reset()
IssueTrackedMove(acu, T, 5, false, 'Runa')                   assert(last() == 'Move:Runa')
n = count()
IssueTrackedOvercharge(acu, {}, false, 'OC')                 assert(count() == n, 'overcharge dropped while fleeing')
threat = false now = now + 1
IssueTrackedOvercharge(acu, {}, false, 'OC')                 assert(last() == 'OC:OC', 'overcharge allowed once the threat is gone')

-- 5. non-ACU units are untouched and carry no state
reset()
IssueTrackedMove(eng, T, 5, false, 'ACMLZ1') IssueTrackedMove(eng, T, 5, false, 'ACMLZ2')
assert(count() == 2 and eng.WAFL_ACUState == nil and eng.WAFL_OrderLog == nil, 'engineer passes through')

-- 6. trace shows drops
reset() threat = false
IssueTrackedMove(acu, T, 6, false, 'ACMLZ1') IssueTrackedMove(acu, T, 6, false, 'ACMLZ2')
local log = acu.WAFL_OrderLog
assert(log[2] and string.find(log[2].tag, 'DROP:Move:ACMLZ2@', 1, true), 'drop logged')
print('ok: 7 scenarios')
