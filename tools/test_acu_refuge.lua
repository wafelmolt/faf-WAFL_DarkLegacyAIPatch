-- Off-game test of the LLM Commander refuge redirect (hook AI/M28Orders.lua, function WAFLAcuRefuge), Lua 5.0.
-- Run from the repo root:  .cache/lua50/lua50 tools/test_acu_refuge.lua
local HOOK = (arg and arg[1]) or 'mod/WAFL_DarkLegacyAIPatch/hook/mods/DarkLegacyAI/lua/AI/M28Orders.lua'
local C = setmetatable({}, { __mul = function(a) return a end, __add = function(a) return a end, __sub = function(a) return a end })
categories = setmetatable({}, { __index = function() return C end })
function LOG() end
function GetGameTimeSeconds() return 0 end
local cfg = { AcuStateGraph = true, AcuRefuge = true }
function import(p)
    if string.find(p, 'M28Config', 1, true) then return { DLAIPatchCfg = cfg } end
    return {}
end
dofile(HOOK)
local f = WAFLAcuRefuge
assert(f, 'WAFLAcuRefuge not defined by the hook')

local ref = { 600, 100, 2.5, 300 }  -- x, z, safety, valid until 300 s
local x, z = f(ref, 100, 'Runa')
assert(x == 600 and z == 100, 'a flee order goes to the refuge')
x = f(ref, 100, 'RunRP')
assert(x == 600, 'every Run* flavour')
assert(f(ref, 100, 'ACUAM') == nil, 'an attack order is not redirected')
assert(f(ref, 100, nil) == nil, 'no description: unchanged')
assert(f(ref, 300, 'Runa') == nil, 'expired refuge: M28 closest base')
assert(f(nil, 100, 'Runa') == nil, 'no refuge: unchanged')
assert(f({ 600, 100, 2.5 }, 100, 'Runa') == nil, 'malformed refuge: unchanged')

-- leash: no move that takes a besieged ACU farther from its refuge (beyond the leash)
local d = WAFLAcuLeashDrop
assert(d, 'WAFLAcuLeashDrop not defined by the hook')
assert(d(ref, 100, 300, 100, 200, 100, 60) == true, 'moving away from the refuge is dropped')
assert(d(ref, 100, 300, 100, 400, 100, 60) == false, 'moving toward the refuge is allowed')
assert(d(ref, 100, 580, 100, 560, 100, 60) == false, 'inside the leash it can move freely')
assert(d(ref, 300, 300, 100, 200, 100, 60) == false, 'expired refuge: no leash')
assert(d(nil, 100, 300, 100, 200, 100, 60) == false, 'no refuge: no leash')
print('test_acu_refuge: OK')
