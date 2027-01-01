--[[
Core/HudData.lua  花咕朵 HUD 只读数据层（M6 阶段1 + 阶段3 场景识别）

职责（全部只读, 绝不改推荐/施法链路）:
  1) 缓存 HUD 需要的场景快照: 战斗 / 有效目标 / 队伍规模 / 单多目标 / 移动 / 危险 / 生死;
  2) 提供推荐快照(当前技能/名字/图标/历史与后继计数)与能力探测(哪些接口本客户端真实可用);
  3) 场景变化事件化: 战斗/目标/队伍走游戏事件, 目标与队伍各有 0.15~0.30s 去抖;
     多目标/移动/危险没有事件, 由 UI/HudManager 的低频采样驱动, 并带滞回避免抖动。

边界(方案 §8.4, 与 contracts/ui_api.md 的只读约定一致):
  - 不做任何职业判断, 不调用 APL 回调, 不写 Engine/Executor 字段, 不施法;
  - 单/多目标直接复用 Engine.getAOECount(与 APL 同一数据源, 自带 targetMode/disableAOE 口径),
    拿不到就留 nil(未知), 不猜;
  - 危险只取游戏可直接读到的可靠量(自身生命百分比), 不做机制/换坦/首领技能预测;
  - 移动只在 Engine.isMoving(内部优先 GetUnitSpeed)可用时判定, 否则 nil=未知。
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
--[危险滞回: 进入 35% / 退出 45%, 避免在阈值上反复闪提示]
local DANGER_IN, DANGER_OUT = 35, 45
--[多目标滞回: 进入 >=3 / 退出 <=2, 与 APL 常用 AOE 阈值一致]
local MULTI_IN, MULTI_OUT = 3, 2

--[场景快照: 唯一样本, 调用方只读(HudManager/冒烟都读这张表, 不要写)]
local scene = {
combat = false,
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
rev = 0,                -- 每次提交变化自增, 供上层判断"这一拍有没有变"
updatedAt = 0,
}
HudData.sceneRef = scene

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
local function readCombat()
if type(InCombatLockdown) == "function" then
local ok, v = pcall(InCombatLockdown)
if ok and v then return true end
end
if type(UnitAffectingCombat) == "function" then
local ok, v = pcall(UnitAffectingCombat, "player")
if ok and v then return true end
end
return false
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
local c = readCombat()
if c ~= scene.combat then scene.combat = c kinds.combat = true end
local has, hostile, dead, guid = readTarget()
if has ~= scene.hasTarget or hostile ~= scene.hostileTarget or dead ~= scene.targetDead then
kinds.target = true
end
if guid ~= scene.targetGUID and (guid ~= nil or scene.targetGUID ~= nil) then kinds.target = true end
scene.hasTarget, scene.hostileTarget, scene.targetDead, scene.targetGUID = has, hostile, dead, guid
if not has then
--[换掉/丢掉目标: 目标依赖的动态信息(多目标数)立即作废, 不留上一目标的残留]
if scene.multi or scene.multiCount ~= nil then kinds.dynamic = true end
scene.multi, scene.multiCount = false, nil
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

--[采样并提交; full=true 时同时采动态量(多目标/移动/危险). 返回"这一拍是否有变化"]
function HudData.sample(full)
local kinds = commitStatic()
if full then merge(kinds, commitDynamic()) end
if next(kinds) ~= nil then
fire(kinds)
return true
end
return false
end
--[测试/诊断口: 跳过所有去抖, 立即提交静态+动态]
function HudData.sampleNow() return HudData.sample(true) end

--[脱战时把动态量归零(危险/多目标/移动都属战斗瞬时信息, 脱战必须清掉, 不留残余)]
local function clearDynamic()
scene.multi, scene.multiCount = false, nil
scene.moving = nil
scene.danger = false
scene.hpPct = nil
end
HudData.clearDynamic = clearDynamic

--[2027-01-02 P0: 能力探测结果缓存(见下方 HudData.capabilities)。
-- 缓存要在事件帧之前声明, 因为事件处理里会失效它; SPELLS_CHANGED/进入世界时失效,
-- 原因是 Engine/Compat 等模块可能比 HudData 后装载, 缓存若跨装载期会把"还没装载"记成"不可用"]
local capsRef

-- ============================================================
-- 事件: 战斗/目标/队伍/进出世界/生死. 目标与队伍走一次性延时帧(去抖), 其余即时提交
-- ============================================================
local pendingTarget, pendingGroup = false, false
local waitT, waitG = 0, 0
local debounce
local function armDebounce()
if pendingTarget then waitT = TARGET_DEBOUNCE end
if pendingGroup then waitG = GROUP_DEBOUNCE end
if debounce then debounce:Show() end
end
debounce = CreateFrame("Frame")
debounce:Hide()
debounce:SetScript("OnUpdate", function(self, dt)
waitT = math.max(0, waitT - (dt or 0))
waitG = math.max(0, waitG - (dt or 0))
if waitT > 0 or waitG > 0 then return end
pendingTarget, pendingGroup = false, false
self:Hide()
HudData.sample(false)
end)
HudData.debounceFrame = debounce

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
events:SetScript("OnEvent", function(_, event)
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
scene.rev = 0
scene.updatedAt = 0
pendingTarget, pendingGroup = false, false
waitT, waitG = 0, 0
if debounce then debounce:Hide() end
end

return HudData
