-- Run from the repo root with Lua 5.0: .cache/lua50/lua50 tools/test_order_trace.lua
categories = { COMMAND = 1 }
function EntityCategoryContains(c, u) return u.acu end
function GetGameTimeSeconds() return 12.3 end
function LOG(s) print(s) end
local cfg = { AcuOrderTrace = true }
function import(p) return { DLAIPatchCfg = cfg } end
function IssueTrackedMove(u, pos, d, add, desc) return 'moved', desc end
function IssueTrackedOvercharge(u, t, add, desc) return 'oc' end
-- simulate the M28 caller in another "file": wrapper level 3 is this chunk
dofile("mod/WAFL_DarkLegacyAIPatch/hook/mods/DarkLegacyAI/lua/AI/M28Orders.lua")
local acu = { acu = true }
local function caller() return IssueTrackedMove(acu, {1,2,3}, 5, false, 'Runa') end
print(caller())
caller()
IssueTrackedOvercharge(acu, {}, false, 'OC')
IssueTrackedMove({}, nil, 1, false, 'x') -- not an ACU
assert(table.getn(acu.WAFL_OrderLog) == 3, 'ACU orders noted (non-ACU ignored)')
assert(string.find(acu.WAFL_OrderLog[1].tag, 'Move:Runa@test_order_trace.lua:', 1, true), acu.WAFL_OrderLog[1].tag)
print('ok')
