--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_BalanceDruid then return HuaGuDuo.APL_BalanceDruid end
local config = { ForceOfNature=true,Innervate=true,Prepull=true,Starfall=true }
local hgd_env = { config = config }
local HGDParam = hgd_env
local Engine = HuaGuDuo.Engine
--[2026-10-20 L12修复: 删除重复的local HGDParam定义(原8行与6行完全重复)]

local function getAdaptiveAOEThreshold(base)
local haste = Engine.getHastePercent() or 0
local gearScore = Engine.getGearScore() or 0
local reduction = haste / 100 * 0.2
if gearScore > 250 then reduction = reduction + 0.1 end
return math.max(2, math.floor(base * (1 - reduction)))
end

local function getAdaptiveEnergyThreshold(base)
local gearScore = Engine.getGearScore() or 0
if gearScore > 250 then return base - 10 end
if gearScore > 225 then return base - 5 end
return base
end

local function getAdaptiveManaThreshold(base)
local gearScore = Engine.getGearScore() or 0
if gearScore > 250 then return base - 10 end
if gearScore > 225 then return base - 5 end
return base
end

local S = {
Moonfire = 48463,
InsectSwarm = 48468,
Starfire = 48465,
FaerieFire = 770,
Starfall = 53201,
Wrath = 48461,
MoonkinForm = 24858,
Railgun = 1309397,
Hurricane = 48467,
ForceOfNature = 33831,
Innervate = 29166,
}

local B = {
SolarEnergy = 1309555,
LunarEnergy = 1309554,
Eclipse = 1309556,
HeavenFire = 1309559,
StarWrath = 1309558,
MoonChosen = 1309557,
NatureGrace = 16886,
}

local MAX_ENERGY = 3
local FOCUS_OFFSET = 100000

local ActionList = {
{S.Moonfire, "spell", "月火术"},
{S.InsectSwarm, "spell", "虫群"},
{S.Starfire, "spell", "星火术"},
{S.FaerieFire, "spell", "精灵之火"},
{S.Starfall, "spell", "星辰坠落"},
{S.Wrath, "spell", "愤怒"},
{S.Hurricane, "spell", "飓风"},
{S.MoonkinForm, "spell", "枭兽形态"},
{S.ForceOfNature, "macro", "/cast [@Cursor] 自然之力\\n/petdefensive\\n/petattack", GetSpellTexture("自然之力")},
{S.Innervate, "macro", "/cast [@player] 激活", GetSpellTexture("激活")},
{S.Railgun, "macro", "/cqs\\n/use 10\\n/use 13\\n/use 14\\n/cast 月神轨道炮\\n/cqs", GetSpellTexture("月神轨道炮")},
{(0-S.Railgun), "macro", "/cqs\\n/use 10\\n/cast 月神轨道炮\\n/cqs", GetSpellTexture("月神轨道炮")},

{-101, "item", 10},
{S.InsectSwarm + FOCUS_OFFSET, "macro", "/cast [target=focus] 虫群", GetSpellTexture("虫群")},
{S.Moonfire + FOCUS_OFFSET, "macro", "/cast [target=focus] 月火术", GetSpellTexture("月火术")},
{6603, "macro", "/targetenemy [dead][noharm]"},
}

local function PlayerManaPct()
if HuaGuDuo.Engine and HuaGuDuo.Engine.manaPct then
return HuaGuDuo.Engine.manaPct(0)
end
local mana = UnitPower("player", 0)
local maxMana = UnitPowerMax("player", 0)
return maxMana > 0 and (mana / maxMana) * 100 or 100
end

local function APLCallback()

--[2026-10-20 一致性修复: 与其余16个APL统一CastWindow写法(补tonumber与or 400兜底,
-- 原写法在CVar读到空串/nil时回调内算术报错→该帧推荐中断)]
local CastWindow = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
local now = GetTime()
local inCombat = UnitAffectingCombat("player")
local inBoss = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
local targetDeadTime = HGD_getTargetDeadTime()
--[2026-10-12 修复: 飓风(S.Hurricane)为引导法术, UnitCastingInfo返回nil导致引导后段GCD空窗,
-- APL继续推荐愤怒/星火打断飓风. 加UnitChannelInfo回退锁定引导期GCD(同毁灭术混沌流星修复)]
local castingSpellName, _, _, _, endTimeMs = UnitCastingInfo("player")
if not castingSpellName and UnitChannelInfo then
castingSpellName, _, _, _, endTimeMs = UnitChannelInfo("player")
end
local GCD = HGD_getSpellCD(61304)
if castingSpellName ~= nil then
GCD = math.max((endTimeMs/1000 - now), GCD)
end
local function cd(id) return math.max(0, (HGD_getSpellCD(id) or 999) - GCD) end

local railgunCD = cd(S.Railgun)

local wrathCT = (select(4, GetSpellInfo("愤怒")) or 1500) / 1000
local starfireCT = (select(4, GetSpellInfo("星火术")) or 2500) / 1000
local railgunCT = (select(4, GetSpellInfo("月神轨道炮")) or 5000) / 1000

local moonChosenDur = math.max(0, (HGD_getBuff("player", B.MoonChosen, "HELPFUL|PLAYER") or 0) - GCD)
local eclipseDur = math.max(0, (HGD_getBuff("player", B.Eclipse, "HELPFUL|PLAYER") or 0) - GCD)
local solarDur, solarStacks = HGD_getBuff("player", B.SolarEnergy, "HELPFUL|PLAYER")
solarStacks = solarStacks or 0
local lunarDur, lunarStacks = HGD_getBuff("player", B.LunarEnergy, "HELPFUL|PLAYER")
lunarStacks = lunarStacks or 0
solarDur = math.max(0, (solarDur or 0) - GCD)
lunarDur = math.max(0, (lunarDur or 0) - GCD)
local _, hStacks = HGD_getBuff("player", B.HeavenFire, "HELPFUL|PLAYER")
hStacks = hStacks or 0
local _, wStacks = HGD_getBuff("player", B.StarWrath, "HELPFUL|PLAYER")
wStacks = wStacks or 0
local natureGrace = math.max(0, (HGD_getBuff("player", B.NatureGrace, "HELPFUL|PLAYER") or 0) - GCD)

local isRem = math.max(0, (HGD_getDebuff("target", S.InsectSwarm, "HARMFUL|PLAYER") or 0) - math.max(0,GCD-0.1))
local mfRem = math.max(0, (HGD_getDebuff("target", S.Moonfire, "HARMFUL|PLAYER") or 0) - math.max(0,GCD-0.1))

local focusIsRem = 999
local focusMfRem = 999
local hasValidFocus = false
if UnitExists("focus") and not UnitIsDead("focus") and not UnitIsUnit("focus", "player")
and UnitCanAttack("player", "focus")
and IsSpellInRange(GetSpellInfo(S.Moonfire), "focus") == 1 then
hasValidFocus = true
focusIsRem = math.max(0, (HGD_getDebuff("focus", S.InsectSwarm, "HARMFUL|PLAYER") or 0) - math.max(0, GCD-0.1))
focusMfRem = math.max(0, (HGD_getDebuff("focus", S.Moonfire, "HARMFUL|PLAYER") or 0) - math.max(0, GCD-0.1))
end

if castingSpellName == "月神轨道炮" then
railgunCD = 60
eclipseDur = 0
moonChosenDur = 20
solarDur = 0
solarStacks = 0
lunarDur = 0
lunarStacks = 0
hStacks = 5
wStacks = 5
elseif castingSpellName == "星火术" then
inCombat = true
if solarDur > 0 then
if solarStacks == MAX_ENERGY-1 and lunarDur > 0 and lunarStacks >= MAX_ENERGY then
eclipseDur = 20
end
solarStacks = math.max(MAX_ENERGY, solarStacks+1)
else
solarStacks = 1
end
solarDur = 20
if hStacks > 0 then
hStacks = hStacks - 1
end
elseif castingSpellName == "愤怒" then
inCombat = true
if lunarDur > 0 then
if lunarStacks == MAX_ENERGY-1 and solarDur > 0 and solarStacks >= MAX_ENERGY then
eclipseDur = 20
end
lunarStacks = math.max(MAX_ENERGY, lunarStacks+1)
else
lunarStacks = 1
end
lunarDur = 20
if wStacks > 0 then
wStacks = wStacks - 1
end
end

if (HGD_getBuff("player", S.MoonkinForm, "HELPFUL|PLAYER") or 0) <= 0 then
return S.MoonkinForm
end

if (UnitExists("target") == nil) or (UnitCanAttack("player","target") == false) or UnitIsDead("target") then
return 6603
end

if eclipseDur <= 0 and moonChosenDur <= 0 then

if not inCombat or inBoss or targetDeadTime > 20 then
local anyFF = HGD_getDebuff("target", S.FaerieFire, "HARMFUL")
if not anyFF or anyFF == 0 then
return S.FaerieFire
end
end

if HGDParam.config.Innervate and cd(S.Innervate) < CastWindow and PlayerManaPct() < getAdaptiveManaThreshold(50) then
return S.Innervate
end
end

--[2026-10-20 M9修复: HGD_getDebuff在目标无该debuff时返回0(Lua中0为真值), 原真值判定恒真
-- →预读星火不检查精灵火是否已上. 与同文件171-172正确写法一致, 改为剩余>0才视为已存在]
if not inCombat and (HGDParam.config and HGDParam.config.Prepull) and (HGD_getDebuff("target", S.FaerieFire, "HARMFUL") or 0) > 0 then
return S.Starfire
end

--[2026-11-06 优化: 移动施法 - 移动时使用瞬发DOT(月火术/虫群)代替有施法时间的星火术/愤怒]
if inCombat and IsPlayerMoving() then
if mfRem <= 0 then return S.Moonfire end
if isRem <= 0 then return S.InsectSwarm end
end

if (HGDParam.config and HGDParam.config.ForceOfNature) and inBoss and inCombat and cd(S.ForceOfNature) <= CastWindow then
return S.ForceOfNature
end

--[2026-11-06 优化: 飓风AOE - 当周围敌人数量达到自适应阈值且有足够法力时引导飓风]
local aoeCount = Engine.getAOECount()
local hurricaneAOEThreshold = getAdaptiveAOEThreshold(4)
if aoeCount >= hurricaneAOEThreshold and PlayerManaPct() > 20 then
return S.Hurricane
end

local noDOT = (targetDeadTime > 0 and targetDeadTime < 5)
--[2026-10-13 #4倒置修复: 主维持月火>虫群(对齐参考 维持组: 精灵之火>月火(无dot)>虫群);
-- 原结构虫群在月火前, 双dot同缺时先补虫群]
if not noDOT then
if mfRem <= 0 then return S.Moonfire end
if isRem <= 0 then return S.InsectSwarm end

if hStacks <= 0 and wStacks <= 0 and hasValidFocus and focusIsRem <= 0 then return S.InsectSwarm + FOCUS_OFFSET end
if hStacks <= 0 and wStacks <= 0 and hasValidFocus and focusMfRem <= 0 then return S.Moonfire + FOCUS_OFFSET end
end

if moonChosenDur > 0 and castingSpellName ~= "月神轨道炮" then

if (HGDParam.config and HGDParam.config.Starfall) and cd(S.Starfall) <= CastWindow then
return S.Starfall
end

if hStacks > 0 or wStacks <= 0 then
if moonChosenDur > starfireCT
and (natureGrace > math.min(starfireCT,2*wrathCT)
or (natureGrace > 0 and natureGrace<wrathCT)
or wrathCT < 1) then
return S.Starfire
end
return S.Wrath
end

if wStacks > 0 then
return S.Wrath
end
end

if eclipseDur > railgunCT + railgunCD and railgunCD <= CastWindow
and ((targetDeadTime <= 20 or targetDeadTime > 20 + eclipseDur - railgunCT)
or (eclipseDur < railgunCT + railgunCD + starfireCT))then

if solarStacks < MAX_ENERGY then return S.Moonfire end
if lunarStacks < MAX_ENERGY then return S.InsectSwarm end

if inCombat then
if inBoss then return S.Railgun end
return (0-S.Railgun)
else
return 6603
end
end

if eclipseDur > 0 and (railgunCD > CastWindow or (targetDeadTime > 20 and targetDeadTime <= 20 + eclipseDur - railgunCT)) then

if solarDur <= starfireCT+0.5 then return S.Starfire end
if lunarDur <= starfireCT+0.5 then return S.Wrath end

if railgunCD <= 3 and not noDOT then
local threshold = railgunCT + railgunCD
if isRem < threshold then return S.InsectSwarm end
if mfRem < threshold then return S.Moonfire end
end

--[2026-11-02 优化: 月蚀期无条件星火, 对齐参考优先级(月蚀(反应)→星火术);
-- 原自然之赐门控在NG断档时退化愤怒连打(实测53-64s出现10s愤怒块), 损失月蚀+30%能量乘区与雕文续杯;
-- 月蚀剩余不足一个星火读条时退愤怒收尾]
if eclipseDur > starfireCT then
return S.Starfire
end
return S.Wrath
end

if eclipseDur == 0 and moonChosenDur == 0 then

if solarDur <= starfireCT+0.5 then return S.Starfire end
if lunarDur <= starfireCT+0.5 then return S.Wrath end

if railgunCD <= 3 and not noDOT then
local threshold = railgunCT + railgunCD
if isRem < threshold then return S.InsectSwarm end
if mfRem < threshold then return S.Moonfire end
end

if (natureGrace>math.min(starfireCT,2*wrathCT) or (natureGrace>0 and natureGrace<wrathCT)) and solarStacks < MAX_ENERGY then
return S.Starfire
end

if lunarStacks < MAX_ENERGY then
return S.Wrath
end

if solarStacks < MAX_ENERGY then
return S.Starfire
end

return 6603
end

return 6603
end

HuaGuDuo.APL_BalanceDruid = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback,
Name = "平衡德鲁伊",
config = config,
Specials = {},
key = "DRUID:BALANCE",
debug = function() return "平衡德鲁伊" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DRUID = HuaGuDuo.APLs.DRUID or {}
HuaGuDuo.APLs.DRUID.BALANCE = HuaGuDuo.APL_BalanceDruid
return HuaGuDuo.APL_BalanceDruid
