[Français](CHANGELOG.fr.md)

# Changelog

## v12 (not frozen)
- ACU state graph: RUN now beats OC. An OC issued after a flee order in the same M28 cycle used to pass and clear the queue, cancelling the retreat (game 28266701, audit_trace: `Move:Runa` + `OC` every 2 s, ACU at 100 % HP in contact with ~50 enemies, dead 6 s after HP started dropping; same pattern on the second ACU). The OC is dropped while the state is RUN; it passes again once the threat is gone. Not tested in game.

## v11
- ACU state graph: OC is now a state. While an OC is pending, kite/approach/zone/reclaim orders from the same M28 cycle are dropped (game 28250491: ACUKit and OC alternated every 2 s). Released when the queue is empty or the threat is gone; RUN still wins. Not tested in game.
- CI: the build artifact holds the mod folder, no longer a zip inside GitHub's zip (the release zip is unchanged).
- ACU state graph (`AcuStateGraph`, `AcuKiteMargin` in M28Config.lua, on): ACU orders issued through `IssueTracked*` are filtered by an event-driven state machine (WORK, TRAVEL, ATTACK, KITE, RUN, ECO, OC), no timers. Drops kite/approach alternation at the range boundary, zone thrash (zone latch until arrival/empty queue) and reclaim-vs-travel conflicts; RUN and OC always pass. Diagram: docs/acu-state-graph.puml. Non-ACU units: one table read. Bench (Lua 5.0, ns/call): non-ACU 1100 -> ~80, ACU graph ~600-700 (tools/test_acu_graph.lua <hook> bench). Thresholds are starting values; not tested in game.
- Diagnostic: `AcuOrderTrace` (M28Config.lua, on) wraps the M28Orders `IssueTracked*` functions and records, for ACUs only, which M28 function (file:line, description) issued each order in `oUnit.WAFL_OrderLog`. LLM Commander adds it to its `acu_cmd` trace. No decision changed. Motivation: ACUs alternate overcharge and move-to-base orders every ~2 s, also without LLM Commander (games 28248271, 28248547).

## v10
- SNAPSHOT 20261207: DLAI AIs build [WAFL] research stations (StationBuild/StationMax… in M28Config.lua); a free M28 engineer receives the order via M28Orders.IssueTrackedBuild + refbSpecialMicroActive. Not tested in game.
- Conditional mex gifts, allied signal refused < 1:4, LLM Commander levers (WAFL_ACUPushUntil, WAFL_EcoUntil).
- Detailed history before the import: see the Mods FAF project's ETAT.md (internal).
