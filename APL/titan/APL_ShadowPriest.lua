--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)
--[A6 2026-12-30 数据审计: CLEU 取参统一走兼容层(HuaGuDuo.Compat.CombatLog)。
--直调 CombatLogGetCurrentEventInfo 在该端没有这个全局、或战斗日志 CVar 被关掉时会抛
--"attempt to call a nil value", 整个 CLEU 回调(挥砍计时/触发统计)随之失效, 其它事件分支也一起停;
--兼容层缺失时返回 nil, 下面各分支的 subEvent 判定会自然早退, 不报错、不伪造数据.]
local Compat = HuaGuDuo.Compat
local function CLEU()
	if Compat and Compat.CombatLog then return Compat.CombatLog() end
end
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
if HuaGuDuo.APL_ShadowPriest then return HuaGuDuo.APL_ShadowPriest end
local config = { auto_shadow_fiend=true,autoBurst=true }
local hgd_env = { config = config }
local HGDParam = hgd_env

local function getAdaptiveAOEThreshold(base)
    local haste = Engine.getHastePercent() or 0
    local gearScore = Engine.getGearScore() or 0
    local reduction = haste / 100 * 0.2
    if gearScore > 250 then reduction = reduction + 0.1 end
    return math.max(2, math.floor(base * (1 - reduction)))
end

local function getAdaptiveManaThreshold(base)
    local gearScore = Engine.getGearScore() or 0
    if gearScore > 250 then return base - 10 end
    if gearScore > 225 then return base - 5 end
    return base
end

local function isMoving()
    return GetUnitSpeed("player") > 0
end

local CastWindow = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000

local S = {
VampiricTouch = 48160,
DevouringPlague = 48300,
MindBlast = 48127,
MindFlay = 48156,
InnerFocus = 14751,
ShadowWordDeath = 48158,
ShadowWordPain = 48125,
ShadowFiend = 34433,
Shadowform = 15473,
ShadowWordAbyss = 1299469,
--[2026-11-22 AOE] 心灵烙印(3目标以上填充)
MindSear = 53022,
InnerFire = 48168,
VampiricEmbrace = 15286,
Spirit = 48073,
SpiritAlt = 48074,
}

local CLIP_OFFSET = 100000
local FOCUS_OFFSET = 200000

--[2026-10-14 修复暗牧发呆/推荐无效技能: 原S表用旧3.3.5低rank ID(精神鞭笞48156/吸血鬼之触48160/
-- 心灵震爆48127等), 时光服角色学会的是高rank ID(65488/65490/65492), 导致按ID的CD与debuff检测
-- 全部失效(恒0/999)→条件错乱卡6603发呆或死循环. 统一改为按名称检测(免疫rank/ID重映射),
-- S表ID仅保留作ActionList内部key(宏本就按名称施放)]
local function cdOf(name)
local start, duration = GetSpellCooldown(name)
if not start or start == 0 then return 0 end
return math.max(0, start + duration - GetTime())
end
--[2026-11-02 修复暗言术:痛0次根因: 原`return (HGD_getBuff(...))`括号截断只返第一个值,
-- 导致`local _, SWStack = buffDurOf(...)`的SWStack恒为nil→0, 痛/渊/焦点痛/疫病快照
-- 等所有SWStack==5门控永不成立(痛全场0次). 去括号恢复(剩余,层数)双返回值]
local function buffDurOf(unit, name, filter)
return HGD_getBuff(unit, name, filter or "HELPFUL")
end
local function debuffDurOf(unit, name)
return (HGD_getDebuff(unit, name, "HARMFUL|PLAYER"))
end

local ActionList = {
{S.MindFlay, "macro", "/cast [nochanneling] 精神鞭笞", GetSpellTexture("精神鞭笞")},
--[2026-11-22 AOE] 心灵烙印条目(引导, 加nochanneling防止连点重开引导)
{S.MindSear, "macro", "/cast [nochanneling] 心灵烙印", GetSpellTexture("心灵烙印")},

{S.VampiricTouch, "macro", "/cast [nochanneling] 吸血鬼之触", GetSpellTexture("吸血鬼之触")},
{S.DevouringPlague, "macro", "/cqs\\n/cast [nochanneling] 噬灵疫病", GetSpellTexture("噬灵疫病")},
{S.MindBlast, "macro", "/cast [nochanneling] 心灵震爆", GetSpellTexture("心灵震爆")},
{S.InnerFocus, "macro", "/cqs\\n/cast [nochanneling] 心灵专注\\n/cast [nochanneling] 暗言术：灭", GetSpellTexture("心灵专注")},
{S.ShadowWordDeath, "macro", "/cqs\\n/cast [nochanneling] 暗言术：灭", GetSpellTexture("暗言术：灭")},
{S.ShadowWordPain, "macro", "/cast [nochanneling] 暗言术：痛", GetSpellTexture("暗言术：痛")},
{S.ShadowFiend, "macro", "/cast [nochanneling] 暗影魔", GetSpellTexture("暗影魔")},
{S.ShadowWordAbyss, "macro", "/cast [nochanneling] 暗言术：渊", GetSpellTexture("暗言术：渊")},
{6603, "macro", "/targetenemy [dead][noharm]\\n/startattack"},

{-10000, "macro", "/target focus", GetSpellTexture(6603)},
{-20000, "macro", "/targetlasttarget", GetSpellTexture(6603)},

{S.VampiricTouch + CLIP_OFFSET, "macro", "/cast [nochanneling:暗言术：渊] 吸血鬼之触", GetSpellTexture("吸血鬼之触")},
{S.DevouringPlague + CLIP_OFFSET, "macro", "/cqs\\n/cast [nochanneling:暗言术：渊] 噬灵疫病", GetSpellTexture("噬灵疫病")},
{S.MindBlast + CLIP_OFFSET, "macro", "/cast [nochanneling:暗言术：渊] 心灵震爆", GetSpellTexture("心灵震爆")},
{S.InnerFocus + CLIP_OFFSET, "macro", "/cqs\\n/cast [nochanneling:暗言术：渊] 心灵专注\\n/cast [nochanneling:暗言术：渊] 暗言术：灭", GetSpellTexture("心灵专注")},
{S.ShadowWordDeath + CLIP_OFFSET, "macro", "/cqs\\n/cast [nochanneling:暗言术：渊] 暗言术：灭", GetSpellTexture("暗言术：灭")},
{S.ShadowWordPain + CLIP_OFFSET, "macro", "/cast [nochanneling:暗言术：渊] 暗言术：痛", GetSpellTexture("暗言术：痛")},
{S.ShadowFiend + CLIP_OFFSET, "macro", "/cast [nochanneling:暗言术：渊] 暗影魔", GetSpellTexture("暗影魔")},
{S.ShadowWordAbyss + CLIP_OFFSET, "macro", "/cast 暗言术：渊", GetSpellTexture("暗言术：渊")},

{S.MindFlay + FOCUS_OFFSET, "macro", "/cast [target=focus,nochanneling:暗言术：渊] 精神鞭笞", GetSpellTexture("精神鞭笞")},

{S.ShadowWordPain + FOCUS_OFFSET, "macro", "/cast [target=focus,nochanneling] 暗言术：痛", GetSpellTexture("暗言术：痛")},

{S.ShadowWordPain + FOCUS_OFFSET + CLIP_OFFSET, "macro", "/cast [target=focus,nochanneling:暗言术：渊] 暗言术：痛", GetSpellTexture("暗言术：痛")},

{S.VampiricTouch + FOCUS_OFFSET, "macro", "/cast [target=focus,nochanneling] 吸血鬼之触", GetSpellTexture("吸血鬼之触")},

{S.VampiricTouch + FOCUS_OFFSET + CLIP_OFFSET, "macro", "/cast [target=focus,nochanneling:暗言术：渊] 吸血鬼之触", GetSpellTexture("吸血鬼之触")},

{-30000, "macro", "/cqs\\n/use [nochanneling] 10\\n/use [nochanneling] 13\\n/use [nochanneling] 14\\n/cast [nochanneling] 狮心\\n/cast [nochanneling] 狂暴\\n/cast [nochanneling] 血性狂怒\\n/cqs", 237566},

{-30000 + CLIP_OFFSET, "macro", "/cqs\\n/use 10\\n/use 13\\n/use 14\\n/cast 狮心\\n/cast 狂暴\\n/cast 血性狂怒\\n/cqs", 237566},

{S.Shadowform, "spell", "暗影形态"},
{S.InnerFire, "spell", "心灵之火"},
{S.VampiricEmbrace, "spell", "吸血鬼的拥抱"},
{S.Spirit, "spell", "神圣之灵"},
}

local function HasBurstReady()

if HGD_getItemCD(10) <= 0
or HGD_getItemCD(13) <= 0
or HGD_getItemCD(14) <= 0 then
return true
end

--[2026-11-02 I5修复: 种族CD分支缺 IsSpellKnown 门 —— 未学种族(非人类查26297/33697)的
-- GetSpellCooldown 恒为0, 该函数恒真 → VT到期时永远返回-30000爆发宏, 而宏内未学种族
-- /cast 失败不写CD, 爆发宏CD永远不复位 → 暗牧整场锁死在爆发宏(施放≈0, DPS仅白字).
-- 对齐 MutilateRogue/MarksmanHunter 同款写法, 只统计真实已学种族]
if (IsSpellKnown(20599) and HGD_getSpellCD(20599) <= 0)
or (IsSpellKnown(26297) and HGD_getSpellCD(26297) <= 0)
or (IsSpellKnown(33697) and HGD_getSpellCD(33697) <= 0) then
return true
end

return false
end

local P5SuitActive = false

local SWALiftoffDP = 0
local SWALiftoffTime = 0
--[2026-11-04 清单对齐: 标记玩家正在引导暗言术:渊, 供CHANNEL_STOP精确匹配重置灭窗口]
local SWAChanneling = false

local PainCritRecorded = 0

local FocusPainCritRecorded = 0

local SWAFocusPhase = 0
local SWAFocusLockTime = 0
local SWAFocusPhase2Time = 0

local MF_DMG_ID = 58381
local MFTicks = 0
local MFTick2Time = 0
local HighPrioSinceTime = 0
local MFStartTime = 0
local MFHasteRatio = 1
local MFLockUntil = 0

--[2026-11-13 性能: 帧命名并纳入applyManagerEvents管理; 施法事件改只监听player,
-- 非暗牧专精时handler首行早退(CLEU由applyManagerEvents注销)]
local EventFrame = CreateFrame("Frame", "HuaGuDuo_ShadowPriest_Manager", UIParent)
--[2026-10-08 v2.0 Bug修复: 恢复COMBAT_LOG_EVENT_UNFILTERED事件]
EventFrame:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
EventFrame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
--[2026-11-04 清单对齐: 监听引导停止, 渊引导结束时刻重置灭窗口起算点]
EventFrame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
EventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
EventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
EventFrame:SetScript("OnEvent", function(self, e, ...)
local now = GetTime()
--[非暗牧专精: 只保留脱战/进战的状态复位, 其余事件直接早退]
if e ~= "PLAYER_REGEN_DISABLED" and e ~= "PLAYER_REGEN_ENABLED" then
local key = HuaGuDuo.APL and HuaGuDuo.APL.key
if key ~= "PRIEST:SHADOW" then return end
end
if e == "UNIT_SPELLCAST_CHANNEL_START" then
local unit = ...
if unit == "player" then
local channelName, _, _, _, channelEnd = UnitChannelInfo("player")
if channelName == "精神鞭笞" then
MFTicks = 0
MFTick2Time = 0
HighPrioSinceTime = 0
MFStartTime = now
MFHasteRatio = 1 + (UnitSpellHaste("player") or 0) / 100
local _, currentSW = buffDurOf("player", "暗影交织", "HELPFUL|PLAYER")
if (currentSW or 0) < 5 then
MFLockUntil = (channelEnd or 0) / 1000 + 0.3
end
elseif channelName == "暗言术：渊" then
SWAChanneling = true

if now - SWALiftoffTime >= 0.2 then
SWALiftoffDP = 0
SWALiftoffTime = 0
end
SWAFocusPhase2Time = 0

local focusGUID = UnitGUID("focus")
if focusGUID and focusGUID ~= UnitGUID("target")
and (SWAFocusPhase ~= 3 or (now - SWAFocusLockTime) >= 6) then
SWAFocusPhase = 1
end
end
end
--[2026-11-04 清单对齐: 渊引导停止时刻重置SWALiftoffTime=GetTime(), "引导结束立刻打灭"窗口(保留0.8s时长)从引导结束起算]
elseif e == "UNIT_SPELLCAST_CHANNEL_STOP" then
local unit = ...
if unit == "player" and SWAChanneling then
SWAChanneling = false
SWALiftoffTime = now
end
elseif e == "COMBAT_LOG_EVENT_UNFILTERED" then
--[2026-10-14 CLEU事件改用spellName匹配: 时光服实发技能为高rank ID, 与S表低rank ID不符导致
-- 事件分支永不命中(疫病快照/暗言术渊焦点/痛暴击记录/鞭笞tick全失效). CombatLog第13参为spellName]
local _, subEvent, _, srcGUID, _, _, _, destGUID, _, _, _, _, spellName = CLEU()
if srcGUID == UnitGUID("player") then
local focusGUID = UnitGUID("focus")
if subEvent == "SPELL_CAST_SUCCESS" and spellName == "噬灵疫病" then
if SWALiftoffDP == 1 then
SWALiftoffDP = 2
end
elseif subEvent == "SPELL_CAST_SUCCESS" and spellName == "暗言术：渊" then
SWALiftoffDP = 1
SWALiftoffTime = now
elseif subEvent == "SPELL_CAST_SUCCESS" and spellName == "暗言术：痛" then
if focusGUID and destGUID == focusGUID then
FocusPainCritRecorded = GetSpellCritChance(6) or 0
else
PainCritRecorded = GetSpellCritChance(6) or 0
end
elseif (subEvent == "SPELL_DAMAGE" or subEvent == "SPELL_PERIODIC_DAMAGE")
and spellName == "精神鞭笞" then
MFTicks = MFTicks + 1
if MFTicks == 2 then
MFTick2Time = now
end
end
end
elseif e == "PLAYER_REGEN_DISABLED" then

local P5SuitCount = 0
if GetInventoryItemID("player", INVSLOT_WRIST) == 34434 then P5SuitCount = P5SuitCount + 1 end
if GetInventoryItemID("player", INVSLOT_WAIST) == 34528 then P5SuitCount = P5SuitCount + 1 end
if GetInventoryItemID("player", INVSLOT_FEET) == 34563 then P5SuitCount = P5SuitCount + 1 end
if P5SuitCount >= 2 then
P5SuitActive = true
end
elseif e == "PLAYER_REGEN_ENABLED" then
P5SuitActive = false
end
end)

local function ClipDecision()
local channelName, _, _, channelStartMS, channelEndMS = UnitChannelInfo("player")
if not channelName then return "none" end

if channelName ~= "精神鞭笞" then return "none" end

if not channelEndMS then return "none" end

local tickInterval = (channelEndMS - channelStartMS) / 3000
local remaining = (channelEndMS - GetTime() * 1000) / 1000

if remaining < tickInterval then
return "clip"
end

return "wait"
end

local function DecidePriority()
CastWindow = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
local isCombat = UnitAffectingCombat("player")
local inBossFight = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
local GCD = HGD_getSpellCD(61304)
local now = GetTime()
local castingSpellName, _, _, _, endTimeMs = UnitCastingInfo("player")
--[2026-10-12 修复: 心灵鞭笞(48156)等引导法术需走UnitChannelInfo分支, 原else只取name未取endTimeMs,
-- 引导后段GCD空窗→APL推荐新技能打断鞭笞. 现统一取全5返回值并锁GCD至引导结束]
if not castingSpellName then
castingSpellName, _, _, _, endTimeMs = UnitChannelInfo("player")
end
if castingSpellName ~= nil then
GCD = math.max((endTimeMs/1000 - now), GCD)
end
local currentCrit = GetSpellCritChance(6) or 0
local hasFocus = UnitExists("focus") and UnitCanAttack("player", "focus") and not UnitIsDead("focus") and UnitGUID("focus") ~= UnitGUID("target")
local _, SWStack = buffDurOf("player", "暗影交织", "HELPFUL|PLAYER")
SWStack = SWStack or 0
local ReaperDur = math.max((buffDurOf("player", "死神慈悲", "HELPFUL|PLAYER") or 0) - GCD,0)
local VTouchDur = math.max((debuffDurOf("target", "吸血鬼之触") or 0) - GCD,0)
local FocusVTDur = math.max((debuffDurOf("focus", "吸血鬼之触") or 0) - GCD,0)
local PainDur = math.max((debuffDurOf("target", "暗言术：痛") or 0) - GCD,0)
local FocusPainDur = math.max((debuffDurOf("focus", "暗言术：痛") or 0) - GCD,0)
local DPDur = math.max((debuffDurOf("target", "噬灵疫病") or 0) - GCD,0)
local SWDCD = HGD_cdOfName("暗言术：灭", GCD)
local SWACD = HGD_cdOfName("暗言术：渊", GCD)
local VTouchCT = (select(4, GetSpellInfo("吸血鬼之触")) or 1500) / 1000

if castingSpellName == "心灵震爆" then
isCombat = true
SWStack = math.min(5,SWStack+1)
elseif castingSpellName == "吸血鬼之触" then
VTouchDur = 15
FocusVTDur = 15
SWStack = math.min(5,SWStack+1)
elseif castingSpellName == "暗言术：渊" then

if SWAFocusPhase == 1 then
local focusGUID = UnitGUID("focus")
if focusGUID and UnitGUID("target") == focusGUID then
SWAFocusPhase = 2
SWAFocusPhase2Time = now
else
return -10000
end
elseif SWAFocusPhase == 2 then
local focusGUID = UnitGUID("focus")
if focusGUID and UnitGUID("target") ~= focusGUID then
SWAFocusPhase = 3
SWAFocusLockTime = now
elseif (now - SWAFocusPhase2Time) >= 0.2 then
return -20000
end
elseif SWAFocusPhase == 3 and (now - SWAFocusLockTime) >= 6 then
SWAFocusPhase = 0
end
if SWALiftoffDP > 0 then
SWALiftoffDP = 0
SWALiftoffTime = 0
end
return 6603
else

if SWAFocusPhase > 0 and SWAFocusPhase < 3 then
SWAFocusPhase = 0
end
end

if (buffDurOf("player", "暗影形态", "HELPFUL|PLAYER") or 0) == 0 then
return S.Shadowform
end

if not isCombat then
local ifDur = buffDurOf("player", "心灵之火", "HELPFUL|PLAYER") or 0
if ifDur < 600 then
return S.InnerFire
end
local veDur = buffDurOf("player", "吸血鬼的拥抱", "HELPFUL|PLAYER") or 0
if veDur < 600 then
return S.VampiricEmbrace
end
--[2026-10-08 v2.0 Bug修复: HGD_getBuff可能返回nil, math.max加or 0]
local spDur = buffDurOf("player", "神圣之灵", "HELPFUL") or 0
if spDur < 600 then
return S.Spirit
end
if UnitExists("target") and UnitCanAttack("player", "target") then
return S.MindBlast
end
end

if not UnitExists("target") or not UnitCanAttack("player", "target") then
return 6603
end

-- Execute phase: prioritize SW:Death when target is below 25% HP
local targetHPPercent = (UnitHealth("target") / math.max(UnitHealthMax("target"), 1)) * 100
if targetHPPercent < 25 and ReaperDur > 0 and SWDCD <= CastWindow and HGD_canAfford(S.ShadowWordDeath) then
return S.ShadowWordDeath
end

-- Movement handling: prioritize instant-cast abilities while moving
if isMoving() then
if targetHPPercent < 25 and cdOf("暗言术：灭") <= CastWindow and HGD_canAfford(S.ShadowWordDeath) then
return S.ShadowWordDeath
end
if SWStack == 5 and PainDur <= getAdaptiveAOEThreshold(5) and HGD_canAfford(S.ShadowWordPain) then
return S.ShadowWordPain
end
if hasFocus and SWStack == 5 and FocusPainDur <= getAdaptiveAOEThreshold(5) and HGD_canAfford(S.ShadowWordPain) then
return S.ShadowWordPain + FOCUS_OFFSET
end
if DPDur <= getAdaptiveAOEThreshold(5) and HGD_canAfford(S.DevouringPlague) then
return S.DevouringPlague
end
return 6603
end

if SWALiftoffDP > 0 then
if SWALiftoffTime > 0 and now - SWALiftoffTime > 0.8 then
SWALiftoffDP = 0
SWALiftoffTime = 0
elseif SWALiftoffDP == 1 then
local hastePct = UnitSpellHaste("player") or 0
local hasteFactor = 1 + hastePct / 100
local SWATotal = 8 / hasteFactor + 2.6
if PainDur <= getAdaptiveAOEThreshold(5) and SWStack == 5 and HGD_canAfford(S.ShadowWordPain) then
return S.ShadowWordPain
end
if hasFocus and FocusPainDur <= getAdaptiveAOEThreshold(5) and SWStack == 5 and HGD_canAfford(S.ShadowWordPain) then
return S.ShadowWordPain + FOCUS_OFFSET
end
if DPDur <= SWATotal and HGD_canAfford(S.DevouringPlague) then
return S.DevouringPlague
end
if SWDCD <= CastWindow and HGD_canAfford(S.ShadowWordDeath) then
return S.ShadowWordDeath
end
else
return 6603
end
end

if PainDur > 0 and PainDur < getAdaptiveAOEThreshold(5) and HGD_canAfford(S.MindFlay) then
return S.MindFlay
end

if SWDCD <= CastWindow and ReaperDur > 0 and ReaperDur < 2 and HGD_canAfford(S.ShadowWordDeath) then
return S.ShadowWordDeath
end

if SWStack == 5 then
if (PainDur <= getAdaptiveAOEThreshold(5) or currentCrit > PainCritRecorded + 1) and HGD_canAfford(S.ShadowWordPain) then
return S.ShadowWordPain
end
end

if hasFocus and FocusPainDur > 0 and FocusPainDur < getAdaptiveAOEThreshold(5) and HGD_canAfford(S.MindFlay) then
return S.MindFlay + FOCUS_OFFSET
end

if hasFocus and SWStack == 5 then
if (FocusPainDur <= getAdaptiveAOEThreshold(5) or currentCrit > FocusPainCritRecorded + 1) and HGD_canAfford(S.ShadowWordPain) then
return S.ShadowWordPain + FOCUS_OFFSET
end
end

if SWACD <= getAdaptiveAOEThreshold(3) then
if SWStack == 5 then
if hasFocus then
local maxRange = Engine.getRange("focus")
local FocusThreshold
if maxRange and maxRange <= 20 then
FocusThreshold = getAdaptiveAOEThreshold(5)+SWACD
else
FocusThreshold = getAdaptiveAOEThreshold(7)+SWACD
end

if FocusPainDur > 0 and FocusPainDur <= FocusThreshold then
if castingSpellName ~= "暗言术：渊" and HGD_canAfford(S.MindFlay) then
return S.MindFlay + FOCUS_OFFSET
end
end

if FocusVTDur <= FocusThreshold and HGD_canAfford(S.VampiricTouch) then
return S.VampiricTouch + FOCUS_OFFSET
end
end
end
end

if SWACD <= CastWindow then
if SWStack == 5 then
local maxRange = Engine.getRange("target")
local SWAThreshold, PainThreshold
if maxRange and maxRange <= 20 then
SWAThreshold = getAdaptiveAOEThreshold(5)+SWACD
PainThreshold = getAdaptiveAOEThreshold(5)+SWACD
else
SWAThreshold = getAdaptiveAOEThreshold(7)+SWACD
PainThreshold = getAdaptiveAOEThreshold(7)+SWACD
end
if PainDur <= PainThreshold and HGD_canAfford(S.MindFlay) then
return S.MindFlay
end
if VTouchDur > SWAThreshold then
if HGD_canAfford(S.ShadowWordAbyss) then return S.ShadowWordAbyss end
else
if HGD_canAfford(S.VampiricTouch) then return S.VampiricTouch end
end
end
end

if P5SuitActive and SWDCD <= CastWindow and HGD_canAfford(S.ShadowWordDeath) then
return S.ShadowWordDeath
end

if HGDParam.config.auto_shadow_fiend and inBossFight and isCombat and HGD_cdOfName("暗影魔", GCD) <= CastWindow then
return S.ShadowFiend
end

if VTouchDur <= getAdaptiveAOEThreshold(6) and HGD_canAfford(S.VampiricTouch) then
if HGDParam.config.autoBurst and inBossFight and HasBurstReady() then
return -30000
else
return S.VampiricTouch
end
end

if hasFocus and FocusVTDur <= getAdaptiveAOEThreshold(6) and HGD_canAfford(S.VampiricTouch) then
return S.VampiricTouch + FOCUS_OFFSET
end

if SWACD > CastWindow then
if DPDur <= getAdaptiveAOEThreshold(5) and HGD_canAfford(S.DevouringPlague) then
return S.DevouringPlague
end
end

if cdOf("心灵震爆") <= CastWindow and HGD_canAfford(S.MindBlast) then
return S.MindBlast
end

if SWDCD <= CastWindow and ReaperDur > 0 and HGD_canAfford(S.ShadowWordDeath) then
return S.ShadowWordDeath
end

if cdOf("精神鞭笞") <= CastWindow and castingSpellName == nil and HGD_canAfford(S.MindFlay) then

if now < MFLockUntil then
return 6603
end
return S.MindFlay
end

--[2026-11-03 P1 资源兜底: 所有伤害技能法力不足时, 暗影魔回蓝(CD就绪)否则6603]
if HGDParam.config.auto_shadow_fiend and inBossFight and isCombat and HGD_cdOfName("暗影魔", GCD) <= CastWindow then
return S.ShadowFiend
end
return 6603
end

local function APLCallback_ShadowPriest()
--[2026-11-22 AOE] 3目标以上用心灵烙印填充(原先完全没有该技能, 5目标也全程单体).
-- 主目标DoT健康时才引导烙印; 到期仍交给下面优先级先补DoT.
if UnitAffectingCombat("player") and HuaGuDuo.Engine.getAOECount() >= 3
and (debuffDurOf("target", "暗言术：痛") or 0) > 2
and (debuffDurOf("target", "吸血鬼之触") or 0) > 2
and HGD_canAfford(S.MindSear)
and HGD_getSpellCD(S.MindSear) <= (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000 then
return S.MindSear
end
local spell = DecidePriority()

if spell == 6603 then
return spell
end
if spell == S.MindFlay or spell == S.MindFlay + FOCUS_OFFSET then
HighPrioSinceTime = 0
return spell
end

if (buffDurOf("player", "死神慈悲", "HELPFUL|PLAYER") or 0) > 0 and cdOf("心灵专注") <= 0 and spell == S.ShadowWordDeath then
spell = S.InnerFocus
end

if HighPrioSinceTime == 0 then
HighPrioSinceTime = GetTime()
end

local clip = ClipDecision()

if clip ~= "clip" then
return spell
end

local _, _, _, channelStartMS, channelEndMS = UnitChannelInfo("player")
local tickInterval = (channelEndMS - channelStartMS) / 3000
local tick2EndTime = channelStartMS / 1000 + 2 * tickInterval
if HighPrioSinceTime <= tick2EndTime then
return spell + CLIP_OFFSET
else
return spell
end
end

HuaGuDuo.APL_ShadowPriest = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback_ShadowPriest,
Name = "暗影牧师",
config = config,
Specials = {},
key = "PRIEST:SHADOW",
debug = function() return "暗影牧师" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PRIEST = HuaGuDuo.APLs.PRIEST or {}
HuaGuDuo.APLs.PRIEST.SHADOW = HuaGuDuo.APL_ShadowPriest
return HuaGuDuo.APL_ShadowPriest

