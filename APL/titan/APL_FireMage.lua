--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)


HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_FireMage then return HuaGuDuo.APL_FireMage end

local config = { autoBurst = true, useFrostfire = false, SmartAOE = true, autoInterrupt = true }
local HGDParam = { config = config }
local hgd_env = { config = config }

local Engine = HuaGuDuo.Engine

--[2026-11-01 装备自适应: 根据急速/装备等级动态调整阈值]
local function getAdaptiveAOEThreshold(base)
local haste = Engine.getHastePercent() or 0
local gearScore = Engine.getGearScore() or 0
local reduction = haste / 100 * 0.25
if gearScore > 250 then reduction = reduction + 0.15 end
return math.max(2, math.floor(base * (1 - reduction)))
end

local BurstMacroID = 9990001
local BurstMacro = "/cqs\\n/cast 燃烧\\n"..HuaGuDuo.Engine.getBurstDynamicPart().."/cqs"

local ActionList = {
{ 11129, "macro", "/cast 燃烧", GetSpellTexture("燃烧") },
{ 55342, "macro", "/cast 镜像", GetSpellTexture("镜像") },
{ 55360, "macro", "/cast 活动炸弹", GetSpellTexture("活动炸弹") },
--[2026-10-13 APL校准: 42859/42873条目ID与宏交叉错位拨正(灼烧=42859, 火焰冲击=42873); 注意Executor对无括号无换行的/cast宏会降级为按row[1]的ID施放, 旧错位ID导致推荐灼烧实际施放火焰冲击、反之亦然]
{ 42859, "macro", "/cast 灼烧", GetSpellTexture("灼烧") },
--[2026-11-03 技能标错修复: 炎爆术原填42832, 客户端DBC中42832=火球术(rank13), 炎爆术=42891; ID错位会导致canUse/冷却判定落到火球术]
{ 42891, "macro", "/cast 炎爆术", GetSpellTexture("炎爆术") },
{ 42833, "macro", "/cast 火球术", GetSpellTexture("火球术") },
--[2026-11-03 技能标错修复: 客户端名称为"霜火之箭"(47610), 旧名"冰霜火球"不存在→/cast失败]
{ 47610, "macro", "/cast 霜火之箭", GetSpellTexture("霜火之箭") },
{ 42873, "macro", "/cast 火焰冲击", GetSpellTexture("火焰冲击") },
--[2026-10-13 APL校准: 补AOE技能条目, 对齐mage/fire_aoe.apl; 烈焰风暴地面技能用[@cursor]直放]
{ 42926, "macro", "/cast [@cursor] 烈焰风暴", GetSpellTexture("烈焰风暴") },
{ 42950, "macro", "/cast 龙息术", GetSpellTexture("龙息术") },
{ 42945, "macro", "/cast 冲击波", GetSpellTexture("冲击波") },
{ 42921, "macro", "/cast 魔爆术", GetSpellTexture("魔爆术") },
{ BurstMacroID, "macro", BurstMacro, GetSpellTexture("燃烧") },
--[2026-11-01 校准: 补齐缺失的打断技能(各专精统一ShouldInterrupt口径), 单rank技能]
{ 2139, "spell", "法术反制" },
--[2026-11-21 校准: 火法维持熔岩护甲, 花咕朵此前无护甲行(冰法有)]
{ 43046, "macro", "/cast 熔岩护甲", GetSpellTexture("熔岩护甲") },
{ 6603, "macro", "/targetenemy [dead][noharm]\\n/startattack" },
}

local function APLCallback()
local win = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
local GCD = HGD_getSpellCD(61304) or 0
local isCombat = UnitAffectingCombat("player")
local isMoving = GetUnitSpeed("player") > 0
local hpPct = 100
if UnitExists("target") then
local chp = UnitHealth("target")
local mhp = UnitHealthMax("target")
if mhp > 0 then hpPct = math.floor((chp / mhp) * 1000) / 10 end
end
local targetDeadTime = HGD_getTargetDeadTime() or 999
local isBoss = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))

local function remBuff(id)
return math.max(0, (HGD_getBuff("player", id, "HELPFUL|PLAYER") or 0) - GCD)
end
local function remDebuff(id)
return math.max(0, (HGD_getDebuff("target", id, "HARMFUL|PLAYER") or 0) - GCD)
end
local function cd(id)
return HGD_cdOf(id, GCD)
end

--[2026-11-21 校准: 熔岩护甲维护(buff剩余<=3s且无CD时补, 30min长效不会战斗内反复刷)]
if remBuff(43046) <= 3 and cd(43046) <= win then
return 43046
end

--[2026-11-01 校准: 目标可打断判定(ShouldInterrupt口径: 施法或引导且非免疫打断)]
local function TargetIsCasting()
local name, _, _, _, _, _, _, notInterruptible = UnitCastingInfo("target")
if name and not notInterruptible then return true end
local channelName, _, _, _, _, _, notInterruptible2 = UnitChannelInfo("target")
if channelName and not notInterruptible2 then return true end
return false
end

local hotStreak = remBuff(48108) > 0
--[2026-11-04 清单对齐: 火焰冲撞(Fireball!, 免费读条炎爆buff)检测, 按ID 48108经HGD_getBuff桥读取]
local fireballProc = remBuff(48108) > 0
--[2026-11-24 回归修复: 活体炸弹双ID检测 — 本端"活动炸弹"实际施放/光环ID为44457,
-- 旧版只查55360, 客户端ID不一致时读不到DoT→每GCD重放炸弹并剪裁DoT(实测活动炸弹8次/剪裁12).
-- 两个ID取最大值, 两种客户端编号都成立]
local livingBomb = math.max(remDebuff(55360), remDebuff(44457))
--[2026-10-13 APL校准: 灼烧debuff曾误用42873(火焰冲击ID), 作debuff恒0导致灼烧恒补]
--[2026-11-03 火球术不施放修复: 12873是旧版(TBC)火焰易伤ID, WotLK 3.3.5实际是22959;
--   ID查不到时灼烧永远"没叠易伤"→一直补灼烧、永远轮不到火球术. 主ID未命中(<=4)再按WotLK ID/名称兜底,
--   debuff已存在时只查一次, 避免每帧多次全光环扫描]
local scald = remDebuff(12873)
if scald <= 4 then
local s = remDebuff(22959)
if s > scald then scald = s end
if scald <= 4 then
s = remDebuff("强化灼烧")
if s > scald then scald = s end
if scald <= 4 then
s = remDebuff("火焰易伤")
if s > scald then scald = s end
end
end
end

--[2026-11-03 火球术不施放修复: 没学霜火之箭时不能推荐47610, 否则推荐被canUse清空→界面卡住不出技能]
local frostfireKnown = false
do
local rid = Engine.resolveID and Engine.resolveID(47610)
if rid and rid > 0 then
frostfireKnown = true
elseif Engine.resolveIDByName and Engine.resolveIDByName("霜火之箭") then
frostfireKnown = true
end
end

if not isCombat or not UnitExists("target") or not UnitCanAttack("player", "target") or UnitIsDead("target") then
if not isCombat and not IsMounted() then

if cd(55342) <= win and hpPct < 90 then return 55342 end
end

if UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDead("target") then
return 42833
end
return 6603
end

if HGDParam.config.autoInterrupt and cd(2139) <= win and TargetIsCasting() then return 2139 end

--[2026-11-24 回归修复: 自身正在读条活动炸弹时不再重复推荐炸弹 — 施法过程中DoT尚未落地,
-- 判据读不到炸弹→仍推荐炸弹, 客户端排队后落地瞬间重放一发(剪裁DoT). 读条期间返回NOOP避开.
-- 若客户端炸弹为瞬发则本分支永不触发, 无副作用]
do
local _, _, _, _, _, _, _, _, cId = UnitCastingInfo("player")
if cId == 44457 or cId == 55360 then return 6603 end
end

--[2026-11-04 清单对齐: 燃烧门控补全——炸弹不存在或剩余>3s(非快炸)且小括号(hotStreak)出现时才推荐燃烧宏]
if HGDParam.config.autoBurst and isBoss and cd(BurstMacroID) <= win and targetDeadTime > 20
and (livingBomb <= 0 or livingBomb > 3) and hotStreak then
if HuaGuDuo.Engine.hasBurstReady({20599,20594,26297,20572,20554,33697,33702,28730},{10,13,14},{40211,40212,40093}) then return BurstMacroID end
end

--[2026-10-13 APL校准: 补AOE分支, 对齐参考(炸弹维持>一触即燃瞬发烈焰风暴>龙息/冲击波>烈焰风暴维持dot>法术连击炎爆>魔爆填充); 双rank双dot简化为单rank, dot取42925/42926最大值]
if HGDParam.config.SmartAOE and HuaGuDuo.Engine.getAOECount() >= getAdaptiveAOEThreshold(3) then
local fsDot = math.max(remDebuff(42925), remDebuff(42926))
local firestarter = remBuff(54741) > 0
if livingBomb <= win and cd(55360) <= win and targetDeadTime > 12 then return 55360 end
if firestarter and fsDot <= win and cd(42926) <= win then return 42926 end
if fsDot <= win and cd(42950) <= win then return 42950 end
if fsDot <= win and cd(42945) <= win then return 42945 end
if fsDot <= 0 and not isMoving and cd(42926) <= win then return 42926 end
--[2026-11-04 清单对齐: 瞬发炎爆ID 42832→42891(42832=火球术rank13, resolveID误映射到火球术行)]
if hotStreak and cd(42891) <= win then return 42891 end
if cd(42921) <= win then return 42921 end
end

local function scorePick()
local best, bestScore = 6603, -1
local function consider(id, score)
if score > bestScore then best, bestScore = id, score end
end

--[2026-11-01 装备自适应: Molten Fury执行阶段 - 目标<20%时灼烧伤害翻倍, 优先使用]
local isMoltenFury = hpPct < 20

if livingBomb <= win and cd(55360) <= win then
consider(55360, 800)
end

if hotStreak and cd(42891) <= win then
consider(42891, 750)
end

--[2026-11-04 清单对齐: 火焰冲撞buff存在时推荐读条炎爆(优先级仅次于瞬发炎爆)]
if not isMoving and fireballProc and cd(42891) <= win then
consider(42891, 740)
end

if isMoving and cd(42873) <= win then
consider(42873, 700)
end

--[2026-11-01 Molten Fury: 目标<20%时灼烧优先级大幅提升]
if isMoltenFury and scald <= 4 and cd(42859) <= win then
consider(42859, 720)
elseif scald <= 4 then
consider(42859, 650)
end

if cd(42833) <= win then
if HGDParam.config.useFrostfire and frostfireKnown and cd(47610) <= win then
consider(47610, 600)
end
consider(42833, 550)
end
return best
end
local pick = scorePick()
if pick ~= 6603 then return pick end
--[2026-10-11 v3.0 兜底可施放性校验: 原代码无论火球术是否可施放都return 42833,
-- 导致GCD/施法期间持续推荐火球术→fizzle→卡死连击13. 改为按实际状态选择可施放的填充]
if not isMoving and cd(42833) <= win then return 42833 end
if isMoving and cd(42873) <= win then return 42873 end
if UnitCastingInfo("player") or UnitChannelInfo("player") then return 6603 end
if not isMoving and cd(42833) <= win then return 42833 end
if isMoving and cd(42873) <= win then return 42873 end
return 6603
end

HuaGuDuo.APL_FireMage = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback,
Name = "火焰法师",
config = config,
Specials = { {BurstMacroID, "爆发(燃烧+饰品)", "auto"} },
}
HuaGuDuo.APL_FireMage.key = "MAGE:FIRE"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MAGE = HuaGuDuo.APLs.MAGE or {}
HuaGuDuo.APLs.MAGE.FIRE = HuaGuDuo.APL_FireMage
return HuaGuDuo.APL_FireMage
