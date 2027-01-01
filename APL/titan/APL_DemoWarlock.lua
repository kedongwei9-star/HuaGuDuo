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
if HuaGuDuo.APL_DemoWarlock then return HuaGuDuo.APL_DemoWarlock end
local config = { autoBurst=true, autoMetaUtility=false, smartDecimation=true, smartAOE=true }
local hgd_env = { config = config }
local HGDParam = hgd_env

local config = hgd_env.config or {}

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

local function getAdaptiveRefreshWindow()
local gearScore = Engine.getGearScore() or 0
if gearScore > 250 then return 6 end
if gearScore > 225 then return 5 end
return 4
end

local ChargeBlacklist = {
["奥"] = true,
["拉格纳罗斯"] = true,
["加顿男爵"] = true,
["塔迪乌斯"] = true,
["鱼斯拉"] = true,
["萨菲隆"] = true,
["辛达苟萨"] = true,
["奥妮克希亚"] = true,

["菲米斯"] = true,
["科隆加恩"] = true,
["高阶术士奥蕾塞丝"] = true,
["萨洛拉丝女王"] = true,
["基尔加丹"] = true,
}

local intoSmartAOE = false
local SeedHitCount = 0
local function onCLEUEvent(event)
if event == "COMBAT_LOG_EVENT_UNFILTERED" then
--[2026-10-14 CLEU改用spellName: 战斗日志法术ID随客户端/服务端rank配置可能变化,
-- 取第13参spellName按名称匹配, 免疫任何rank/ID差异, 保证智能AOE稳定触发/退出]
local _, subEvent, _, srcGUID, _, _, _, _, _, _, _, _, spellName = CLEU()
if srcGUID ~= UnitGUID("player") then return end
if subEvent == "SPELL_DAMAGE" or subEvent == "SPELL_MISSED" then
if(spellName == "腐蚀之种") then
SeedHitCount = SeedHitCount + 1
if (SeedHitCount > getAdaptiveAOEThreshold(3)) then
intoSmartAOE = true
else
intoSmartAOE = false
end
elseif ((spellName == "暗影箭") or (spellName == "腐蚀术")) then
intoSmartAOE = false
end
elseif subEvent == "SPELL_CAST_SUCCESS" and UnitAffectingCombat("player") then
if(spellName == "腐蚀之种") then
SeedHitCount = 0
elseif ((spellName == "暗影箭") or (spellName == "腐蚀术")) then
intoSmartAOE = false
end
end
end
end

local Manager = CreateFrame("Frame", "HuaGuDuo_DemoWarlock_Manager")
if config.smartAOE then
--[2026-10-08 v2.0 Bug修复: 恢复COMBAT_LOG_EVENT_UNFILTERED事件]
Manager:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
Manager:SetScript("OnEvent", function(self, e, ...) onCLEUEvent(e) end)
end

local ActionList = {
{47809, "macro", "/cast 暗影箭\\n/petattack [combat]", GetSpellTexture("暗影箭")},
{47838, "macro", "/cast 烧尽\\n/petattack [combat]", GetSpellTexture("烧尽")},
{47825, "macro", "/cast 灵魂之火\\n/petattack [combat]", GetSpellTexture("灵魂之火")},
{47813, "macro", "/cast 腐蚀术\\n/petattack [combat]", GetSpellTexture("腐蚀术")},
{47811, "macro", "/cast 献祭\\n/petattack [combat]", GetSpellTexture("献祭")},
{47836, "macro", "/cast 腐蚀之种\\n/petattack [combat]", GetSpellTexture("腐蚀之种")},
{61290, "macro", "/cast 暗影烈焰\\n/petattack [combat]", GetSpellTexture("暗影烈焰")},
{47241, "macro", "/cqs\\n/cast 狮心(种族特长)\\n/cast 血性狂怒(种族特长)\\n/use 10\\n/use 13\\n/use 14\\n/cast 恶魔变形\\n/cqs", GetSpellTexture("恶魔变形")},
{6603, "macro", "/targetenemy [dead][noharm]\\n/startattack\\n/petattack [combat]"},
{-47813, "macro", "/cast [@focus] 腐蚀术", GetSpellTexture("腐蚀术")},
{-47811, "macro", "/cast [@focus] 献祭", GetSpellTexture("献祭")},
{-47809, "macro", "/cast [@focus] 暗影箭", GetSpellTexture("暗影箭")},
{999006, "macro", "/cast [@mouseover] 暗影箭", GetSpellTexture("暗影箭")},
{50589, "macro", "/cast 献祭光环\\n/use 通用热力工程炸药\\n/use [@player] 萨隆邪铁炸弹", GetSpellTexture("献祭光环")},
{-112, "item", 10},
{47193, "spell", "恶魔增效"},
{57946, "spell", "生命分流"},
--[2026-11-02 诅咒行改macro按名施放: spell类型在本APL渲染链路实测"推荐后从未施放"(全程0次),
-- 与痛苦术诅咒行同款处理(macro按名可稳定施放); 另补痛苦诅咒行对齐参考核心循环]
{47867, "macro", "/cast 厄运诅咒", GetSpellTexture("厄运诅咒")},
{47864, "macro", "/cast 痛苦诅咒", GetSpellTexture("痛苦诅咒")},
{54785, "spell", "恶魔冲锋"},
{48020, "spell", "恶魔法阵：传送"},
{48018, "spell", "恶魔法阵：召唤"},
{30146, "spell", "召唤恶魔卫士"},
{47893, "spell", "邪甲术"},
}

local lastImmCastTime = 0
local lastSB1CastTime = 0
local afterCharge = false

local lastreason = ""
local function recommend(spellId, reason)
if lastreason ~= reason then

lastreason = reason
end
return spellId
end

local function APLCallback()
local CastWindow = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
local isCombat = UnitAffectingCombat("player")
local isMoving = GetUnitSpeed("player") > 0
local manaPercent = UnitPower("player", 0) / UnitPowerMax("player", 0) * 100
local playerHP = UnitHealth("player") / (UnitHealthMax("player") > 0 and UnitHealthMax("player") or 1) * 100

--[2026-10-14 生命分流已知判定改GetSpellInfo按名称(任意rank命中即可), 避免ID与角色
-- 所学rank不一致时IsSpellKnown误判; 生命分流本身无冷却(仅耗血换蓝), CD检查恒通过仅作兜底]
local LifeTapOK = (GetSpellInfo("生命分流") ~= nil) and (HGD_getSpellCD(57946) or 0) <= CastWindow
local GCD = HGD_getSpellCD(61304) or 0
local now = GetTime()
local castingSpellName, _, _, _, endTimeMs, _, _, _, castingSpellID = UnitCastingInfo("player")
if castingSpellName ~= nil then
GCD = math.max((endTimeMs/1000 - now), GCD)
end
local targetDeadTime = HGD_getTargetDeadTime()
local isBoss = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
--[2026-11-22 AOE启动修复] 腐蚀之种此前只能由"种子爆炸命中>3"点亮 intoSmartAOE, 而种子又只在
-- intoSmartAOE 时推荐 → 死锁, 5目标也全程单体(AOE场景DPS不涨). 改为按附近敌人数启动;
-- CLEU(暗影箭/腐蚀术)仍负责退出.
if config.smartAOE and not intoSmartAOE and Engine.getAOECount() >= getAdaptiveAOEThreshold(3) then
intoSmartAOE = true
end
--[2026-11-22 AOE退出修复] CLEU 只在"种子/暗影箭/腐蚀术造成伤害"时才改写 intoSmartAOE;
-- 小怪消失后若不再有种子伤害, 标记会永久为真 → 单个BOSS也一直刷腐蚀之种(全流程P8实测11次).
-- 增加按当前敌人数退出.
if intoSmartAOE and Engine.getAOECount() < 3 then intoSmartAOE = false end

local hasFocus = UnitExists("focus") and UnitCanAttack("player", "focus") and not UnitIsDead("focus") and UnitGUID("focus") ~= UnitGUID("target")

local LTDur = math.max(0, (HGD_getBuff("player", 63321, "HELPFUL|PLAYER") or 0) - GCD)
local CorrDur = math.max(0, (HGD_getDebuff("target", 47813, "HARMFUL|PLAYER") or 0) - GCD)
local ImmDur = math.max(0, (HGD_getDebuff("target", 47811, "HARMFUL|PLAYER") or 0) - GCD)
local FocusCorrDur = hasFocus and math.max(0, (HGD_getDebuff("focus", 47813, "HARMFUL|PLAYER") or 0) - GCD) or 999
local FocusImmDur = hasFocus and math.max(0, (HGD_getDebuff("focus", 47811, "HARMFUL|PLAYER") or 0) - GCD) or 999
--[2026-11-02 参考核心循环: 痛苦诅咒需"厄运/痛苦均未激活"判定, 补两诅咒debuff剩余]
local CoDDur = math.max(0, (HGD_getDebuff("target", 47867, "HARMFUL|PLAYER") or 0) - GCD)
local CoADur = math.max(0, (HGD_getDebuff("target", 47864, "HARMFUL|PLAYER") or 0) - GCD)

local MetaCD = HGD_cdOf(47241, GCD)
local MetaBuffDur = math.max(0, (HGD_getBuff("player", 47241, "HELPFUL|PLAYER") or 0) - GCD)
--[2026-11-04 清单对齐: 嗜血/英勇(2825/32182)检测, 供恶魔变身对齐嗜血期]
local hasLust = (HGD_getBuff("player", 2825, "HELPFUL") or 0) > 0 or (HGD_getBuff("player", 32182, "HELPFUL") or 0) > 0
local EmpowermentCD = HGD_cdOf(47193, GCD)
local CoDCD = HGD_cdOf(47867, GCD)
local SFflameCD = HGD_cdOf(61290, GCD)
local isSFRange = Engine.getRange("target") <= 10
local ChargeCD = HGD_cdOf(54785, GCD)
local AuraCD = HGD_cdOf(50589, GCD)
--[2026-11-22] 献祭光环为15秒自buff(无冷却), 必须等buff结束再放, 否则每GCD重放
local IAuraDur = math.max(0, (HGD_getBuff("player", 50589, "HELPFUL|PLAYER") or 0) - GCD)
local DCSummonDur = math.max(0, (HGD_getBuff("player", 48018, "HELPFUL|PLAYER") or 0) - GCD)
local DCTeleportCD = HGD_cdOf(48020, GCD)
local _, MoltenCoreCount = HGD_getBuff("player", 71165, "HELPFUL|PLAYER")
MoltenCoreCount = MoltenCoreCount or 0
local hasDecimation = (math.max(0, (HGD_getBuff("player", 63167, "HELPFUL|PLAYER") or 0) - GCD) > 0)
local DecimationSoon = false
--[2026-10-20 H7修复: GetSpellInfo按名查询在未找到时返回nil, 原式无兜底会做nil算术每帧报错.
-- 加or 2000兜底, 与APL_DestroWarlock.lua:83献祭读条默认值一致]
local ImmCT = (select(4, GetSpellInfo("献祭")) or 2000) / 1000

if castingSpellName == "献祭" then
ImmDur = 15
FocusImmDur = 15
lastImmCastTime = now + ImmCT
elseif castingSpellName == "暗影箭" then
isCombat = true
if castingSpellID == 686 then
lastSB1CastTime = now
DecimationSoon = true
end
elseif castingSpellName == "灵魂之火" or castingSpellName == "烧尽" then
if MoltenCoreCount and MoltenCoreCount > 0 then
MoltenCoreCount = MoltenCoreCount - 1
end
elseif castingSpellName == "腐蚀之种" then
SeedHitCount = 0
end

if (now - lastImmCastTime) < 0.3 then ImmDur = 15 FocusImmDur = 15 else lastImmCastTime = 0 end
if (now - lastSB1CastTime) > 3 then DecimationSoon = false lastSB1CastTime = 0 end

if not isCombat or not UnitExists("target") or not UnitCanAttack("player", "target") or UnitIsDead("target") then
--[2026-10-08 v0.2 Bug修复: 术士脱战分流阈值从85%降到30%, 避免无限分流; 召宝宝加cd避免重复]
if not isCombat and not IsMounted() and (not UnitExists("pet") or UnitIsDead("pet")) and HGD_getSpellCD(30146) <= CastWindow then
return recommend(30146, "召唤宠物")
end
if (HGD_getBuff("player", 47893, "HELPFUL|PLAYER") or 0) < 600 then
return recommend(47893, "脱战补邪甲术")
end
if config.autoMetaUtility and not isMoving and DCSummonDur < 300 and not isSFRange then
return recommend(48018, "脱战布局法阵")
end
if LifeTapOK and manaPercent <= getAdaptiveManaThreshold(30) then
return recommend(57946, "脱战分流")
end
return recommend(47809, "脱战暗影箭")
end

if isMoving then
if SFflameCD <= CastWindow and isSFRange then
return recommend(61290, "移动暗影烈焰")
end
if LifeTapOK and playerHP > 50 and (manaPercent <= 80 or LTDur <= 10) and targetDeadTime > 5 then
return recommend(57946, "移动分流")
end
end

--[2026-10-08 v0.2 Bug修复: 战斗分流加血量保护, 血<40%不分流]
--[2026-11-02 分流条件拆分(与D1痛苦同款): 缺蓝分流(≤20%)去TTD门——斩杀期TTD<10恒真,
-- 旧"mana≤15且TTD>10"在斩杀期挡死分流致mana枯竭; buff分流(LTDur≤3)保留TTD>10门(参考口径);
-- 缺蓝阈值15→20(15%窗口实测仅1帧, 2.5CPS玩家拍不到→错过→崩盘)]
--[2026-11-04 清单对齐: 分流避开恶魔变身期, 追加MetaBuffDur<=0门(变身期不换蓝)]
if LifeTapOK and MetaBuffDur <= 0 and playerHP > 40 and (manaPercent <= getAdaptiveManaThreshold(20) or (LTDur <= 3 and targetDeadTime > 10)) then
return recommend(57946, "分流")
end

if MetaBuffDur > 0 then
if config.autoMetaUtility and not ChargeBlacklist[UnitName("target")] and ChargeCD <= CastWindow then
if (IsSpellInRange("恶魔冲锋", "target") == 1) then
afterCharge = true
return recommend(54785, "恶魔冲锋")
end
end
--[2026-11-22 修复: 献祭光环条件过严] 原条件要求"变身 + 已恶魔冲锋(afterCharge)"才放;
-- 单目标 boss 战从不冲锋 → afterCharge 恒假 → 45秒0次. 变身期间按CD使用即可.
if IAuraDur <= CastWindow and AuraCD <= CastWindow and (IsSpellInRange("暗影顺劈", "target") == 1)then
return recommend(50589, "献祭光环")
end
end

if config.autoMetaUtility and MetaBuffDur <= 0 and afterCharge then
if DCTeleportCD <= CastWindow and DCSummonDur > 0 and isSFRange then
return recommend(48020, "变身结束法阵传回")
end
if DCTeleportCD > 1 then
afterCharge = false
end
end

if config.autoBurst and isBoss then
--[2026-11-04 清单对齐: 恶魔变身对齐嗜血——有嗜血/英勇buff时无视TTD门直接推荐, 无嗜血时保持原TTD逻辑]
if MetaCD <= CastWindow and not isMoving and (hasLust or targetDeadTime > 30 or targetDeadTime == 0 or not targetDeadTime) then
return recommend(47241, "单体爆发变形")
end
if EmpowermentCD <= CastWindow then
return recommend(47193, "恶魔增效")
end
if HGD_getItemCD(10) <= 0 and MetaCD > 40 then
return recommend(-112, "加速手套")
end
end

if intoSmartAOE and not isMoving then
return recommend(47836, "AOE种子")
end

--[2026-11-02 对齐参考口径: 腐蚀去TTD门(multidot不门TTD; 旧门+木桩锁血实测t>100全程断腐蚀);
-- 刷新窗CastWindow+4s→+2s(旧窗~9s一补白耗GCD且每循环剪裁~1跳; 瞬发落地剩余≤1跳不剪裁)]
if CorrDur <= CastWindow + 2 then
return recommend(47813, "主目标补腐蚀")
end
--[2026-11-02 对齐参考口径: 献祭预读窗对齐"剩余<读条"(旧+4s窗每9s重施, 剪裁且白耗GCD);
-- TTD门10→12(参考remainingTime>=12s)]
if ImmDur <= ImmCT + CastWindow and not isMoving and targetDeadTime > 12 then
return recommend(47811, "主目标补献祭")
end
--[2026-11-02 对齐参考口径: 厄运TTD门70→60(remainingTime>60s); 去MetaCD>11私门与冗余CD双判]
if isBoss and targetDeadTime > 60 and CoDCD <= CastWindow then
return recommend(47867, "厄运诅咒")
end
--[2026-11-02 补参考核心循环缺行: 厄运/痛苦均未激活且TTD>22时上痛苦诅咒(原插件无此行)]
if CoDDur <= 0 and CoADur <= CastWindow and targetDeadTime > 22 then
return recommend(47864, "痛苦诅咒")
end

local targetHPPercent = UnitHealth("target") / (UnitHealthMax("target") > 0 and UnitHealthMax("target") or 1) * 100
if hasFocus then
local fhp = UnitHealth("focus") / (UnitHealthMax("focus") > 0 and UnitHealthMax("focus") or 1) * 100
if fhp > 8 and FocusCorrDur <= getAdaptiveRefreshWindow() then
return recommend(-47813, "焦点副目标腐蚀")
end
if fhp > 8 and not isMoving and FocusImmDur <= getAdaptiveRefreshWindow() then
return recommend(-47811, "焦点副目标献祭")
end
if config.smartDecimation and targetHPPercent > 35 and not hasDecimation and not DecimationSoon
and fhp <= 35 and IsSpellInRange("暗影箭", "focus") == 1 then
return recommend(-47809, "焦点暗影箭偷灭杀")
end
end
if config.smartDecimation and targetHPPercent > 35 and not hasDecimation and not DecimationSoon
and UnitExists("mouseover") and UnitCanAttack("player", "mouseover") and not UnitIsDead("mouseover") and UnitGUID("mouseover") ~= UnitGUID("target") then
local mhp = UnitHealth("mouseover") / (UnitHealthMax("mouseover") > 0 and UnitHealthMax("mouseover") or 1) * 100
if mhp <= 35 and IsSpellInRange("暗影箭", "mouseover") == 1 then
return recommend(999006, "鼠标指向偷灭杀")
end
end

if hasDecimation and not isMoving then
return recommend(47825, "灭杀灵魂火")
end

if MoltenCoreCount > 0 then
return recommend(47838, "熔火之心烧尽")
end

return recommend(47809, "兜底暗影箭")
end

HuaGuDuo.APL_DemoWarlock = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback,
Name = "恶魔术士",
config = config,
Specials = {},
key = "WARLOCK:DEMONOLOGY",
debug = function() return "恶魔术士" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARLOCK = HuaGuDuo.APLs.WARLOCK or {}
HuaGuDuo.APLs.WARLOCK.DEMONOLOGY = HuaGuDuo.APL_DemoWarlock
return HuaGuDuo.APL_DemoWarlock
