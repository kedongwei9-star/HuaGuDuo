--[[
Core/HudData.lua  花咕朵 HUD 只读数据层（M6 阶段1 + 阶段3 场景识别 + P2 动态状态）

职责（全部只读, 绝不改推荐/施法链路）:
  1) 缓存 HUD 需要的场景快照: 战斗 / 有效目标 / 队伍规模 / 单多目标 / 移动 / 危险 / 生死;
  2) 提供推荐快照(当前技能/名字/图标/历史与后继计数)与能力探测(哪些接口本客户端真实可用);
  3) 场景变化事件化: 战斗/目标/队伍走游戏事件, 目标与队伍各有 0.15~0.30s 去抖;
     多目标/移动/危险没有事件, 由 UI/HudManager 的低频采样驱动, 并带滞回避免抖动。
  4) 2027-01-02 P2: 单位事件(UNIT_HEALTH/UNIT_AURA/UNIT_POWER_UPDATE/UNIT_CONNECTION)
     并入同一个合并窗口(0.15s, 前沿合并), 产出"单位快照"(目标生命/自身资源/目标连接/
     已声明追踪光环命中)与 S0–S4 状态档位(HudData.stateRef)。

边界(方案 §8.4, 与 contracts/ui_api.md 的只读约定一致):
  - 不做任何职业判断, 不调用 APL 回调, 不写 Engine/Executor 字段, 不施法;
  - 单/多目标直接复用 Engine.getAOECount(与 APL 同一数据源, 自带 targetMode/disableAOE 口径),
    拿不到就留 nil(未知), 不猜;
  - 危险只取游戏可直接读到的可靠量(自身生命百分比), 不做机制/换坦/首领技能预测;
  - 移动只在 Engine.isMoving(内部优先 GetUnitSpeed)可用时判定, 否则 nil=未知;
  - 光环只扫"专精声明表里登记过的"条目(Data/SpecRole.lua trackedAuras), 未声明即不扫描、
    也不显示; 取不到光环接口写 nil(未知)而不是 0(确认没有), 两者语义不混用;
  - 单位事件只在"HUD 可见 + 信息带挂载"时注册, 隐藏即注销(不空转); 合并窗口用自停帧,
    不是常驻 OnUpdate。

P2 新增对外:
  HudData.stateRef / HudData.state()      { level=0..4, label="S0".."S4", code, since, rev }
  scene.targetHpPct / powerPct / auraHits / auraTracked / auraList / targetConnected / combatKnown
  HudData.setUnitEvents(bool) / unitEventsOn() / mergeActive() / mergeTick(dt) / unitStats
  HudData.unitRegisterMode()            "unit"(RegisterUnitEvent) / "event"(RegisterEvent+过滤)
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.HudData then return HuaGuDuo.HudData end
local Compat = HuaGuDuo.Compat

local HudData = {}
HuaGuDuo.HudData = HudData

--[去抖时长(秒): 目标切换与队伍变化都用一次性延时帧收敛, 连续切目标不会让 HUD 抖]
local TARGET_DEBOUNCE = 0.15
local GROUP_DEBOUNCE = 0.30
--[2027-01-02 P2 单位事件合并窗口: 取方案 §5.3 的 0.1–0.2s 中值.
-- 团队 25 人场景下 UNIT_HEALTH/UNIT_AURA 是最高频事件, 这里只有 player/target 才收,
-- 且窗口内多次事件只算一次快照(前沿合并), 与治疗队伍列的 0.2s 节流互不叠加]
local UNIT_MERGE = 0.15
local UNIT_EVENTS = {
UNIT_HEALTH = true, UNIT_AURA = true, UNIT_POWER_UPDATE = true, UNIT_CONNECTION = true,
}
local UNIT_ORDER = { "UNIT_HEALTH", "UNIT_AURA", "UNIT_POWER_UPDATE", "UNIT_CONNECTION" }
--[危险滞回: 进入 35% / 退出 45%, 避免在阈值上反复闪提示]
local DANGER_IN, DANGER_OUT = 35, 45
--[多目标滞回: 进入 >=3 / 退出 <=2, 与 APL 常用 AOE 阈值一致]
local MULTI_IN, MULTI_OUT = 3, 2

--[场景快照: 唯一样本, 调用方只读(HudManager/冒烟都读这张表, 不要写)]
local scene = {
combat = false,
combatKnown = true,     -- P2: 战斗状态是否可判定(都缺 → false → 按非战斗 S0 处理)
hasTarget = false,      -- UnitExists("target")
hostileTarget = false,  -- UnitCanAttack("player","target")
targetDead = false,     -- 目标已死亡/鬼魂
targetGUID = nil,       -- 用于识别"换了目标"(即使新目标同样有效)
groupSize = 1,
groupKind = "solo",     -- solo / party / raid
multi = false,          -- 多目标(滞回后)
multiCount = nil,       -- 原始数量; nil = 取不到(未知)
moving = nil,           -- true/false/nil(未知)
danger = false,         -- 自身生命危险(滞回后)
hpPct = nil,            -- 自身生命百分比; nil = 取不到
dead = false,           -- 玩家本人死亡/鬼魂
encounter = false,      -- 首领战(仅引擎已有判定时)
--[P2 单位快照: 全部按"取不到=nil(未知)"处理, 不用 0 冒充]
targetHpPct = nil,      -- 目标生命百分比(无目标/已死/取不到 = nil)
powerPct = nil,         -- 自身主资源百分比
targetConnected = nil,  -- 目标(无目标时是玩家)连接状态; nil = 取不到
auraHits = nil,         -- 已声明追踪光环命中数; nil = 未声明/取不到(≠0)
auraTracked = 0,        -- 本次扫描的声明条目数(0 = 未声明)
auraList = nil,         -- 命中明细 { { name, count } }, 只含命中项
unitRev = 0,            -- 单位快照变化自增
rev = 0,                -- 每次提交变化自增, 供上层判断"这一拍有没有变"
updatedAt = 0,
}
HudData.sceneRef = scene

--[P2 状态档位(S0–S4): 由场景 + 单位快照推导, 是唯一真源(HudManager 只读).
-- 战斗状态判不出时按"非战斗"口径处理(code=combat-unknown → S0), 不再整体判 S4;
-- 单个模块因能力缺失不可用由 HudManager 的 caps 门单独标记(S4), 两者都写进 /hgd hudstats]
local hudState = { level = 0, label = "S0", code = "init", since = 0, updatedAt = 0, rev = 0 }
HudData.stateRef = hudState
function HudData.state() return hudState end

local listeners = {}
HudData.listenerErrors = 0

--[注册场景变化回调: fn(kinds, scene), kinds 是 {combat/target/group/dynamic/dead = true} 的集合.
-- HudManager 与 UI 的信息带清理都挂在这里, 回调异常只计数不外抛(不影响推荐链路)]
function HudData.onChange(fn)
if type(fn) ~= "function" then return nil end
listeners[#listeners + 1] = fn
return #listeners
end

local function fire(kinds)
scene.rev = scene.rev + 1
scene.updatedAt = GetTime()
for i = 1, #listeners do
local ok = pcall(listeners[i], kinds, scene)
if not ok then HudData.listenerErrors = HudData.listenerErrors + 1 end
end
end

local function merge(dst, src)
local any = false
for k, v in pairs(src) do
if v then dst[k] = true any = true end
end
return any
end

-- ============================================================
-- 读取: 每个读取都做 pcall + 类型判断, 缺接口按"未知/默认"处理, 绝不因个别客户端缺 API 报错
-- ============================================================
--[P2: 额外返回"战斗状态能不能判定". 两个接口都缺时按"未知"处理(→ S4 隐藏依赖模块),
-- 而不是当成"不在战斗"硬判 S0(那会把不可用伪装成确定值)]
local function readCombat()
local known, combat = false, false
if type(InCombatLockdown) == "function" then
known = true
local ok, v = pcall(InCombatLockdown)
if ok and v then combat = true end
end
if type(UnitAffectingCombat) == "function" then
known = true
local ok, v = pcall(UnitAffectingCombat, "player")
if ok and v then combat = true end
end
return combat, known
end

local function readTarget()
local has = false
if type(UnitExists) == "function" then
local ok, v = pcall(UnitExists, "target")
has = (ok and v) and true or false
end
if not has then return false, false, false, nil end
local dead, hostile, guid = false, false, nil
if type(UnitGUID) == "function" then
local ok, v = pcall(UnitGUID, "target")
if ok then guid = v end
end
if type(UnitIsDeadOrGhost) == "function" then
local ok, v = pcall(UnitIsDeadOrGhost, "target")
dead = (ok and v) and true or false
elseif type(UnitIsDead) == "function" then
local ok, v = pcall(UnitIsDead, "target")
dead = (ok and v) and true or false
end
if type(UnitCanAttack) == "function" then
local ok, v = pcall(UnitCanAttack, "player", "target")
hostile = (ok and v) and true or false
end
return true, hostile, dead, guid
end

local function readGroup()
local n = nil
if type(GetNumGroupMembers) == "function" then
local ok, v = pcall(GetNumGroupMembers)
if ok and type(v) == "number" then n = v end
end
if (n == nil or n <= 0) and type(GetNumPartyMembers) == "function" then
local ok, v = pcall(GetNumPartyMembers)
if ok and type(v) == "number" and v > 0 then n = v + 1 end
end
n = tonumber(n) or 1
if n < 1 then n = 1 end
return n
end

local function readGroupKind(n)
if n <= 1 then return "solo" end
if n <= 5 then return "party" end
return "raid"
end

local function readSelfDead()
if type(UnitIsDeadOrGhost) == "function" then
local ok, v = pcall(UnitIsDeadOrGhost, "player")
if ok and v then return true end
end
if type(UnitIsDead) == "function" then
local ok, v = pcall(UnitIsDead, "player")
if ok and v then return true end
end
return false
end

--[静态场景: 战斗/目标/队伍/生死. 无事件参数也能直接调(冒烟与初始化走这条路)]
local function commitStatic()
local kinds = {}
local c, ck = readCombat()
if c ~= scene.combat then scene.combat = c kinds.combat = true end
if ck ~= scene.combatKnown then scene.combatKnown = ck kinds.combat = true end
local has, hostile, dead, guid = readTarget()
if has ~= scene.hasTarget or hostile ~= scene.hostileTarget or dead ~= scene.targetDead then
kinds.target = true
end
if guid ~= scene.targetGUID and (guid ~= nil or scene.targetGUID ~= nil) then kinds.target = true end
scene.hasTarget, scene.hostileTarget, scene.targetDead, scene.targetGUID = has, hostile, dead, guid
if not has then
--[换掉/丢掉目标: 目标依赖的动态信息(多目标数/目标生命/目标连接)立即作废, 不留上一目标的残留]
if scene.multi or scene.multiCount ~= nil then kinds.dynamic = true end
scene.multi, scene.multiCount = false, nil
if scene.targetHpPct ~= nil or scene.targetConnected ~= nil then kinds.unit = true end
scene.targetHpPct, scene.targetConnected = nil, nil
--[追踪光环挂在玩家自己身上, 与目标无关, 不随丢目标清空(clearDynamic 只在脱战时清)]
end
local g = readGroup()
if g ~= scene.groupSize then scene.groupSize = g kinds.group = true end
local gk = readGroupKind(g)
if gk ~= scene.groupKind then scene.groupKind = gk kinds.group = true end
local d = readSelfDead()
if d ~= scene.dead then scene.dead = d kinds.dead = true end
return kinds
end

--[动态场景: 多目标/移动/危险/首领战. 只有 HudManager 的低频采样(0.5s, 且仅战斗中)会调]
local function commitDynamic()
local kinds = {}
local Engine = HuaGuDuo.Engine
local cnt = nil
if Engine and type(Engine.getAOECount) == "function" and scene.hasTarget then
local ok, v = pcall(Engine.getAOECount, 9.9)
if ok and type(v) == "number" then cnt = v end
end
scene.multiCount = cnt
if cnt ~= nil then
local multi = scene.multi
if cnt >= MULTI_IN then multi = true
elseif cnt <= MULTI_OUT then multi = false end
if multi ~= scene.multi then scene.multi = multi kinds.dynamic = true end
end
local mv = nil
if Engine and type(Engine.isMoving) == "function" then
local ok, v = pcall(Engine.isMoving)
if ok then mv = v and true or false end
end
if mv ~= scene.moving then scene.moving = mv kinds.dynamic = true end
local hp = nil
if Engine and type(Engine.targetHpPct) == "function" then
local ok, v = pcall(Engine.targetHpPct, "player")
if ok and type(v) == "number" then hp = v end
end
scene.hpPct = hp
if hp ~= nil then
local danger = scene.danger
if hp < DANGER_IN then danger = true
elseif hp >= DANGER_OUT then danger = false end
if danger ~= scene.danger then scene.danger = danger kinds.dynamic = true end
end
local enc = false
if Engine and type(Engine.inEncounter) == "function" then
local ok, v = pcall(Engine.inEncounter)
enc = (ok and v) and true or false
end
if enc ~= scene.encounter then scene.encounter = enc kinds.dynamic = true end
return kinds
end

--[P2 单位快照: 目标生命 / 自身资源 / 目标连接 / 已声明追踪光环命中.
-- 每个读数都 pcall + 类型判断, 取不到一律留 nil(未知) —— 不用 0 冒充"确认为 0"]
local function scanTrackedAuras()
local SR = HuaGuDuo.SpecRole
local key = HuaGuDuo.APL and HuaGuDuo.APL.key
local list = (SR and type(SR.trackedFor) == "function") and SR.trackedFor(key) or nil
if type(list) ~= "table" or #list == 0 then return nil, 0, nil end
--[只扫声明过的条目; 扫描口优先用 AuraQuery 已导出的 HGD_getBuff(跨端取位在 Compat 里收敛)]
local get = _G.HGD_getBuff
if type(get) ~= "function" then return nil, #list, nil end
local hits, detail = 0, nil
for i = 1, #list do
local e = list[i]
if type(e) == "table" and type(e.name) == "string" then
local oko, _, count = pcall(get, "player", e.name, "HELPFUL")
if oko and type(count) == "number" and count >= (tonumber(e.minCount) or 1) then
hits = hits + 1
detail = detail or {}
detail[#detail + 1] = { name = e.name, count = count }
end
end
end
return hits, #list, detail
end
HudData.scanTrackedAuras = scanTrackedAuras

local function pctOf(unit, getCur, getMax)
if type(getCur) ~= "function" or type(getMax) ~= "function" then return nil end
local okc, cur = pcall(getCur, unit)
local okm, mx = pcall(getMax, unit)
if okc and okm and type(cur) == "number" and type(mx) == "number" and mx > 0 then
return math.floor(cur / mx * 100 + 0.5)
end
return nil
end

local function commitUnits()
local kinds = {}
local tHp = nil
if scene.hasTarget and not scene.targetDead then
tHp = pctOf("target", UnitHealth, UnitHealthMax)
end
if tHp ~= scene.targetHpPct then scene.targetHpPct = tHp kinds.unit = true end
local pPct = pctOf("player", UnitPower, UnitPowerMax)
if pPct ~= scene.powerPct then scene.powerPct = pPct kinds.unit = true end
local conn = nil
--[只有"有目标"才读目标连接态; 无目标时留 nil(未知), 不拿玩家自己的连接状态冒充]
if scene.hasTarget and type(UnitIsConnected) == "function" then
local okc, v = pcall(UnitIsConnected, "target")
if okc then conn = v and true or false end
end
if conn ~= scene.targetConnected then scene.targetConnected = conn kinds.unit = true end
local hits, tracked, detail = scanTrackedAuras()
if hits ~= scene.auraHits or tracked ~= scene.auraTracked then kinds.unit = true end
scene.auraHits, scene.auraTracked, scene.auraList = hits, tracked, detail
if kinds.unit then scene.unitRev = scene.unitRev + 1 end
return kinds
end

--[P2 状态档位: 唯一判定入口(写进契约 §13.2).
--   4 = 场景数据不可用(战斗状态判不出)  → 依赖场景的模块隐藏并标记
--   0 = 非战斗                          → 隐藏推荐与目标依赖, 保留常驻项
--   3 = 紧急(自身生命危险)              → 只突出触发模块
--   2 = 需关注(多目标/目标已死/关键光环) → 突出影响当前决策的资源/光环/目标态
--   1 = 普通战斗                        → 极简组合(按密度)
-- 判不出的一律不下结论: 没有 danger/multi/aura 证据就当 1, 不猜"可能需要关注"]
--[2027-01-02 P2-fix: 战斗状态判不出时按"非战斗"口径处理(验收清单口径), 不再整体判 S4.理由: 读不到战斗标志时把整条 HUD 关掉, 等于"用不可用伪装成确定结论"; 按 S0 处理只是收起推荐/目标依赖, 常驻项仍在, 且每个模块自己的能力门(caps)照旧独立判 S4]
local function computeLevel()
if not scene.combatKnown then return 0, "combat-unknown" end
if not scene.combat then return 0, "idle" end
if scene.dead then return 0, "self-dead" end
if scene.danger then return 3, "hp" end
if scene.multi then return 2, "multi" end
if scene.targetDead then return 2, "target-dead" end
if scene.auraHits and scene.auraHits > 0 then return 2, "aura" end
return 1, "combat"
end

local function commitState()
local level, code = computeLevel()
if level ~= hudState.level or code ~= hudState.code then
hudState.level, hudState.code = level, code
hudState.label = "S" .. tostring(level)
hudState.since = (type(GetTime) == "function" and GetTime()) or 0
hudState.rev = hudState.rev + 1
hudState.updatedAt = hudState.since
return { state = true }
end
hudState.updatedAt = (type(GetTime) == "function" and GetTime()) or hudState.updatedAt
return {}
end

--[采样并提交; full=true 时同时采动态量(多目标/移动/危险). 返回"这一拍是否有变化"]
function HudData.sample(full)
local kinds = commitStatic()
if full then merge(kinds, commitDynamic()) end
merge(kinds, commitUnits())
merge(kinds, commitState())
if next(kinds) ~= nil then
fire(kinds)
return true
end
return false
end
--[测试/诊断口: 跳过所有去抖, 立即提交静态+动态+单位快照]
function HudData.sampleNow() return HudData.sample(true) end

--[脱战时把动态量归零(危险/多目标/移动/目标依赖快照都属战斗瞬时信息, 脱战必须清掉, 不留残余).
-- 注意 powerPct 不在此列: 自身资源读数脱战照样可读, 清掉反而会在下次采样前显示成"未知"]
local function clearDynamic()
scene.multi, scene.multiCount = false, nil
scene.moving = nil
scene.danger = false
scene.hpPct = nil
scene.targetHpPct = nil
scene.targetConnected = nil
--[追踪光环挂在玩家身上, 脱战后同拍会被 commitUnits 重新扫描; 这里显式清空只是让"这一拍没有新扫描结果"时不会留下旧命中(随后立即被重算覆盖, 不是"清空后一直为 nil")]
scene.auraHits, scene.auraTracked, scene.auraList = nil, 0, nil
end
HudData.clearDynamic = clearDynamic

--[2027-01-02 P0: 能力探测结果缓存(见下方 HudData.capabilities)。
-- 缓存要在事件帧之前声明, 因为事件处理里会失效它; SPELLS_CHANGED/进入世界时失效,
-- 原因是 Engine/Compat 等模块可能比 HudData 后装载, 缓存若跨装载期会把"还没装载"记成"不可用"]
local capsRef

-- ============================================================
-- 事件: 战斗/目标/队伍/进出世界/生死. 目标与队伍走一次性延时帧(去抖), 其余即时提交
-- 2027-01-02 P2: 单位事件(UNIT_HEALTH/UNIT_AURA/UNIT_POWER_UPDATE/UNIT_CONNECTION)复用同一个
-- 自停帧做 0.15s 前沿合并, 且只在"HUD 可见"时注册(隐藏即注销, 不空转)
-- ============================================================
local pendingTarget, pendingGroup, pendingUnit = false, false, false
local waitT, waitG, waitU = 0, 0, 0
local unitEventsOn = false
--[2027-01-02 P2-fix: 注册路径(mode)也进统计, 便于实机/离线核对"这一端到底走哪条路径"]
HudData.unitStats = { events = 0, merged = 0, commits = 0, ignored = 0, mode = nil }
local debounce
local function armDebounce()
if pendingTarget then waitT = TARGET_DEBOUNCE end
if pendingGroup then waitG = GROUP_DEBOUNCE end
if pendingUnit then waitU = UNIT_MERGE end
if debounce then debounce:Show() end
end
local function mergeStep(self, dt)
waitT = math.max(0, waitT - (dt or 0))
waitG = math.max(0, waitG - (dt or 0))
waitU = math.max(0, waitU - (dt or 0))
if waitT > 0 or waitG > 0 or waitU > 0 then return end
pendingTarget, pendingGroup, pendingUnit = false, false, false
self:Hide()
if HudData.unitStats then HudData.unitStats.commits = HudData.unitStats.commits + 1 end
HudData.sample(false)
end
debounce = CreateFrame("Frame")
debounce:Hide()
debounce:SetScript("OnUpdate", mergeStep)
HudData.debounceFrame = debounce
function HudData.mergeActive() return (debounce and debounce:IsShown()) and true or false end
--[测试/诊断口: 手动推进合并窗口(与真实 OnUpdate 同一实现)]
function HudData.mergeTick(dt) mergeStep(debounce, dt or UNIT_MERGE) end

local events = CreateFrame("Frame")
HudData.eventFrame = events
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("PLAYER_DEAD")
events:RegisterEvent("PLAYER_ALIVE")
events:RegisterEvent("SPELLS_CHANGED")

--[单位事件的注册/注销: 由调度层在"可见性变化"时调用(HudManager.refresh).
-- 只在需要时订阅, 隐藏期间一个事件都不收(隐藏不空转)]
function HudData.unitEventsOn() return unitEventsOn end
--[2027-01-02 P2-fix: 单位事件的注册路径按"帧对象真的支持哪一条"决定, 不赌 API 存在.
-- 核实依据:
--   ① Core/Executor.lua 的 stateEvt 在四端(共享文件, 四个 TOC 都加载)无条件调用
--      RegisterUnitEvent("UNIT_AURA", "player", "target", "targettarget") —— 四端客户端都提供该接口;
--   ② 但"客户端有"不等于"当前帧对象/离线桩有", 所以这里 type() 探测 + pcall 实注册,
--      失败就退回 RegisterEvent + OnEvent 内的单位过滤(语义完全一致, 只多一次字符串比较).
-- 两条路径的判定只发生一次(mode 缓存), 之后统一走同一条, 不在每次开关时来回切]
local unitRegMode = nil
local function registerUnitEvents(mode)
if mode == "unit" and type(events.RegisterUnitEvent) ~= "function" then return false end
for i = 1, #UNIT_ORDER do
local ev = UNIT_ORDER[i]
if mode == "unit" then
local ok = pcall(events.RegisterUnitEvent, events, ev, "player", "target")
--[只信"真的注册上了": 有些环境(离线桩/极旧客户端)方法存在但不落地, 用 IsEventRegistered 复核,
-- 复核不过即判这条路径不可用, 整组退回 RegisterEvent + 过滤]
local reg = ok and (type(events.IsEventRegistered) ~= "function"
or events:IsEventRegistered(ev) == true)
if not reg then return false end
else
events:RegisterEvent(ev)
end
end
return true
end
local function unregisterUnitEvents()
for i = 1, #UNIT_ORDER do
if type(events.UnregisterEvent) == "function" then events:UnregisterEvent(UNIT_ORDER[i]) end
end
end
function HudData.unitRegisterMode() return unitRegMode or "event" end
function HudData.setUnitEvents(on)
on = on and true or false
if on == unitEventsOn then return false end
unitEventsOn = on
if not on then
unregisterUnitEvents()
pendingUnit, waitU = false, 0
return true
end
if not unitRegMode then unitRegMode = "unit" end
if not registerUnitEvents(unitRegMode) then
unregisterUnitEvents()
unitRegMode = "event"
registerUnitEvents("event")
end
HudData.unitStats.mode = unitRegMode
return true
end

events:SetScript("OnEvent", function(_, event, unit)
if UNIT_EVENTS[event] then
--[只收 player/target: 团队 25 人的逐成员事件交给治疗队伍列自己的 0.2s 节流, 不在这里放大成本]
if unit ~= nil and unit ~= "player" and unit ~= "target" then
HudData.unitStats.ignored = HudData.unitStats.ignored + 1
return
end
HudData.unitStats.events = HudData.unitStats.events + 1
HudData.unitStats.merged = HudData.unitStats.merged + 1
pendingUnit = true
armDebounce()
return
end
if event == "SPELLS_CHANGED" then
--[只清能力缓存, 不采样: 学新技能/换 rank 不改变场景, 没必要走一次场景提交]
capsRef = nil
return
end
if event == "PLAYER_TARGET_CHANGED" then
pendingTarget = true
armDebounce()
return
elseif event == "GROUP_ROSTER_UPDATE" then
pendingGroup = true
armDebounce()
return
end
--[战斗状态/进出世界/生死必须即时反映(渐隐、角标、目标依赖信息都靠它切换)]
if event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then
--[进入世界时模块已全部装载, 能力缓存作废重探一次(避免把装载前的 nil 记成不可用)]
capsRef = nil
clearDynamic()
end
HudData.sample(false)
end)

-- ============================================================
-- 推荐快照(只读): 复用 Executor 的公开读取口与 UI 已导出的信息带计数, 不重复显示逻辑
-- ============================================================
local rec = { id = nil, name = nil, icon = nil, isNoop = false, history = 0, chain = 0 }
HudData.recRef = rec
function HudData.recommend()
rec.id, rec.name, rec.icon, rec.isNoop = nil, nil, nil, false
rec.history, rec.chain = 0, 0
local ex = HuaGuDuo.Executor
if ex then
if type(ex.getLastSpell) == "function" then
local ok, id = pcall(ex.getLastSpell)
if ok then rec.id = tonumber(id) or nil end
end
rec.icon = ex.lastIcon
if type(ex.lastMacro) == "string" and ex.lastMacro == "待机" then rec.isNoop = true end
if rec.id and Compat and type(Compat.SpellName) == "function" then
local ok, nm = pcall(Compat.SpellName, rec.id)
if ok and type(nm) == "string" then rec.name = nm end
end
end
local band = HuaGuDuo.UI and HuaGuDuo.UI.hudBand
if band then
if type(band.historyCount) == "function" then rec.history = band.historyCount() or 0 end
if type(band.chainCount) == "function" then rec.chain = band.chainCount() or 0 end
end
return rec
end

--[能力探测: /hgd hudstats 与 docs/design/m6-hud-spec-gap.md 都用这一份结论, 不写猜的.
-- 2027-01-02 P0: 补队伍/生命/角色三类能力(组队规模与单位血量是 HUD 后续队伍/资源展示的前置),
-- 并把结果缓存到 capsRef —— 同一份结论反复探测没有意义, SPELLS_CHANGED/进入世界时失效]
function HudData.capabilities()
if capsRef then return capsRef end
local Engine = HuaGuDuo.Engine
local function hasFn(t, k) return type(t) == "table" and type(t[k]) == "function" end
capsRef = {
InCombatLockdown = type(InCombatLockdown) == "function",
UnitAffectingCombat = type(UnitAffectingCombat) == "function",
UnitExists = type(UnitExists) == "function",
UnitCanAttack = type(UnitCanAttack) == "function",
UnitGUID = type(UnitGUID) == "function",
UnitIsDeadOrGhost = type(UnitIsDeadOrGhost) == "function",
GetNumGroupMembers = type(GetNumGroupMembers) == "function",
GetNumPartyMembers = type(GetNumPartyMembers) == "function",
--[队伍/角色: 团队规模与角色判定(治疗/坦克)能否读到]
IsInRaid = type(IsInRaid) == "function",
UnitGroupRolesAssigned = type(UnitGroupRolesAssigned) == "function",
--[生命/能量: 单位血量与能量读取口]
UnitHealth = type(UnitHealth) == "function",
UnitHealthMax = type(UnitHealthMax) == "function",
UnitPower = type(UnitPower) == "function",
UnitPowerMax = type(UnitPowerMax) == "function",
--[P2: 单位连接态与光环扫描口(光环经 AuraQuery 的 HGD_getBuff 跨端收敛, 缺失即判不可用)]
UnitIsConnected = type(UnitIsConnected) == "function",
auraScan = (type(_G.HGD_getBuff) == "function")
or (type(Compat) == "table" and type(Compat.AuraScan) == "function") or false,
GetUnitSpeed = type(GetUnitSpeed) == "function",
engineAOECount = hasFn(Engine, "getAOECount"),
engineIsMoving = hasFn(Engine, "isMoving"),
engineTargetHpPct = hasFn(Engine, "targetHpPct"),
engineInEncounter = hasFn(Engine, "inEncounter"),
compat = Compat ~= nil,
}
return capsRef
end

--[测试口: 复位快照(冒烟在用例之间回到干净初态)]
function HudData.reset()
scene.combat = false
scene.hasTarget = false
scene.hostileTarget = false
scene.targetDead = false
scene.targetGUID = nil
scene.groupSize = 1
scene.groupKind = "solo"
scene.multi = false
scene.multiCount = nil
scene.moving = nil
scene.danger = false
scene.hpPct = nil
scene.dead = false
scene.encounter = false
--[P2 单位快照与状态档位一起复位(冒烟在用例之间回到干净初态)]
scene.combatKnown = true
scene.targetHpPct = nil
scene.powerPct = nil
scene.targetConnected = nil
scene.auraHits, scene.auraTracked, scene.auraList = nil, 0, nil
scene.unitRev = 0
scene.rev = 0
scene.updatedAt = 0
hudState.level, hudState.label, hudState.code = 0, "S0", "init"
hudState.since, hudState.updatedAt, hudState.rev = 0, 0, 0
pendingTarget, pendingGroup, pendingUnit = false, false, false
waitT, waitG, waitU = 0, 0, 0
if debounce then debounce:Hide() end
end

return HudData
