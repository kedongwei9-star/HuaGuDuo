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
local Engine = HuaGuDuo.Engine
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_ArmsWarrior then return HuaGuDuo.APL_ArmsWarrior end
local config = { AutoBladestorm=true,autoBomb=true,SmartAOE=true,autoShatter=false }
local hgd_env = { config = config }
local HGDParam = hgd_env

local S = {
Rend = 47465,
Overpower = 7384,
MortalStrike = 47486,
Bladestorm = 46924,
BladestormBurstMacro = -46924,
Slam = 47475,

SweepingStrikes = 12328,
Execute = 47471,
Charge = 11578,
Intercept = 20252,
HeroicThrow = 57755,
Bloodrage = 2687,
Recklessness = 1719,
ShatteringThrow = 64382,
ThunderClap = 47502,
BerserkerRage = 18499,
Hamstring = 1715,
Attack = 6603,
TasteForBlood = 60503,
SuddenDeath = 52437,
RendWound = 413763,
Heroism = 32182,
Bloodlust = 2825,
Destroyer = 1283507,
}

local S_HS = {
Rend = -100000 - S.Rend,
Overpower = -100000 - S.Overpower,
MortalStrike = -100000 - S.MortalStrike,
Slam = -100000 - S.Slam,
Execute = -100000 - S.Execute,
Attack = -100000 - S.Attack,
}

local S_CL = {
Rend = -200000 - S.Rend,
Overpower = -200000 - S.Overpower,
MortalStrike = -200000 - S.MortalStrike,
Slam = -200000 - S.Slam,
Execute = -200000 - S.Execute,
Attack = -200000 - S.Attack,
}

local ActionList = {

{ S_HS.Rend, "macro", "/cast [stance:2/3] !战斗姿态\\n/cast 撕裂\\n/cast !英勇打击", GetSpellTexture("撕裂") },
{ S_HS.Overpower, "macro", "/cast [stance:2/3] !战斗姿态\\n/cast 压制\\n/cast !英勇打击", GetSpellTexture("压制") },
{ S_HS.MortalStrike, "macro", "/cast [stance:2/3] !战斗姿态\\n/cast 致死打击\\n/cast !英勇打击", GetSpellTexture("致死打击") },
{ S_HS.Slam, "macro", "/cast 猛击\\n/cast !英勇打击", GetSpellTexture("猛击") },
{ S_HS.Execute, "macro", "/cast 英勇打击\\n/cast 斩杀", GetSpellTexture("斩杀") },
{ S_HS.Attack, "macro", "/startattack\\n/cast !英勇打击", GetSpellTexture("英勇打击") },

{ S_CL.Rend, "macro", "/cast [stance:2/3] !战斗姿态\\n/cast 撕裂\\n/cast !顺劈斩", GetSpellTexture("撕裂") },
{ S_CL.Overpower, "macro", "/cast [stance:2/3] !战斗姿态\\n/cast 压制\\n/cast !顺劈斩", GetSpellTexture("压制") },
{ S_CL.MortalStrike, "macro", "/cast [stance:2/3] !战斗姿态\\n/cast 致死打击\\n/cast !顺劈斩", GetSpellTexture("致死打击") },
{ S_CL.Slam, "macro", "/cast 猛击\\n/cast !顺劈斩", GetSpellTexture("猛击") },
{ S_CL.Execute, "macro", "/cast 顺劈斩\\n/cast 斩杀", GetSpellTexture("斩杀") },
{ S_CL.Attack, "macro", "/startattack\\n/cast !顺劈斩", GetSpellTexture("顺劈斩") },

{ S.Rend, "macro", "/cast [stance:2/3] !战斗姿态\\n/cast 撕裂", GetSpellTexture("撕裂") },
{ S.Overpower, "macro", "/cast [stance:2/3] !战斗姿态\\n/cast 压制", GetSpellTexture("压制") },
{ S.MortalStrike, "macro", "/cast [stance:2/3] !战斗姿态\\n/cast 致死打击", GetSpellTexture("致死打击") },
{ S.Slam, "spell", "猛击" },
{ S.Execute, "spell", "斩杀" },
{ S.Attack, "macro", "/startattack" },
{ S.HeroicThrow, "spell", "英勇投掷" },
{ S.Hamstring, "spell", "断筋" },
{ S.Recklessness, "macro", "/cast [stance:1/2] !狂暴姿态\\n/cast 鲁莽", GetSpellTexture("鲁莽") },
{ S.ShatteringThrow, "spell", "碎裂投掷" },
{ S.Charge, "macro", "/cast [stance:2/3] !战斗姿态\\n/cast 冲锋", GetSpellTexture("冲锋") },
{ S.Intercept, "macro", "/cast [stance:1/2] !狂暴姿态\\n/cast 拦截", GetSpellTexture("拦截") },
{ S.BladestormBurstMacro, "macro", "/cqs\\n"..Engine.getBurstDynamicPart().."/cast 利刃风暴\\n/cqs", GetSpellTexture("利刃风暴") },
{ S.Bladestorm, "spell", "利刃风暴" },
{ S.SweepingStrikes, "spell", "横扫攻击" },
{ S.ThunderClap, "macro", "/cast [stance:2/3] !战斗姿态\\n/cast 雷霆一击", GetSpellTexture("雷霆一击") },
{ S.Bloodrage, "spell", "血性狂暴" },
--[2026-12-30 APL审计: Callback 恐惧时返回 S.BerserkerRage(18499), 但 ActionList 无此行,
-- Executor.mapSpellToIndex 落空会清空推荐 → 破恐惧功能整场失效. 补行(与 FuryWarrior 同口径)]
{ S.BerserkerRage, "spell", "狂暴之怒" },
--[2026-11-21 校准: 武器战维持战斗怒吼, 花咕朵此前无任何怒吼行]
{ 47436, "macro", "/cast 战斗怒吼", GetSpellTexture("战斗怒吼") },
{ -112, "item", 10 },
{ -100, "macro", "/cqs\\n/use 通用热力工程炸药\\n/use [@player] 萨隆邪铁炸弹\\n/cqs", 133035 },
}

local SwingTimer = {
baseSpeed = 0, lastSwing = 0, pauseTotal = 0,
isPaused = false
}

local function getSwingRemain()
SwingTimer.baseSpeed = UnitAttackSpeed("player") or SwingTimer.baseSpeed
local remain = SwingTimer.baseSpeed - (GetTime() - SwingTimer.lastSwing - SwingTimer.pauseTotal)
return math.max(0, remain)
end

local BladestormActive = false
local BladestormStart = 0
local intoCleaveMode = false

--[2026-11-16 修复AOE死分支: 原实现按 Engine.getRange(unitid) <= 5 计数,
-- 但 getRange 最细档为10(9.9码), <=5恒假 → AOECount恒0 → intoCleaveMode永远false,
-- 横扫攻击/顺劈斩/雷霆一击整块AOE逻辑成为死代码. 改走引擎统一AOE计数(9.9码内敌人数),
-- 同时自动遵守"禁用AOE"与目标模式锁定]
local function getNearbyCount()
return Engine.getAOECount()
end

local function getHPPercent(unit)
unit = unit or "target"
if not UnitExists(unit) then return 100 end
local m = UnitHealthMax(unit)
if m == 0 then return 100 end
return (UnitHealth(unit) / m) * 100
end

SwingTimer.baseSpeed = UnitAttackSpeed("player") or 3.6
SwingTimer.lastSwing = GetTime()

local Manager = CreateFrame("Frame", "HuaGuDuo_ArmsWarrior_Manager", UIParent)
Manager:SetScript("OnUpdate", function(_, elapsed)
if SwingTimer.isPaused then
SwingTimer.pauseTotal = SwingTimer.pauseTotal + elapsed
end
end)
--[2026-10-08 v2.0 Bug修复: 恢复COMBAT_LOG_EVENT_UNFILTERED事件, SwingTimer需要更新]
Manager:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
--[2026-11-13 性能: 只关心玩家自己的施法, 改单位事件过滤, 团本里不再被团员施法唤醒]
Manager:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
Manager:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player")
Manager:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
Manager:RegisterEvent("PLAYER_REGEN_ENABLED")
Manager:SetScript("OnEvent", function(_, event, ...)
if event == "COMBAT_LOG_EVENT_UNFILTERED" then
local _, subEvent, _, srcGUID, _, _, _, _, _, _, _, spellID = CLEU()
if srcGUID ~= UnitGUID("player") then return end
if (subEvent == "SWING_DAMAGE" or subEvent == "SWING_MISSED") then
SwingTimer.lastSwing = GetTime()
SwingTimer.pauseTotal = 0
SwingTimer.isPaused = false
elseif subEvent == "SPELL_CAST_SUCCESS" and spellID == S.Bladestorm then
BladestormActive = true
BladestormStart = GetTime()
end
elseif event == "UNIT_SPELLCAST_START" then
if ... == "player" then
SwingTimer.isPaused = true
end
elseif event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_INTERRUPTED" then
if ... == "player" then
SwingTimer.isPaused = false
end
elseif event == "PLAYER_REGEN_ENABLED" then
SwingTimer.lastSwing = GetTime()
SwingTimer.pauseTotal = 0
SwingTimer.isPaused = false
end
end)

local function hasFear()
--[2026-10-10 Bug修复: C_LossOfControl为时光服魔改API, 若客户端缺失会每帧崩溃; 加守卫降级为false(不恐惧)]
if not C_LossOfControl or not C_LossOfControl.GetActiveLossOfControlDataCountByUnit then return false end
local count = C_LossOfControl.GetActiveLossOfControlDataCountByUnit("player") or 0
for i = 1, count do
local data = C_LossOfControl.GetActiveLossOfControlDataByUnit("player", i)
if data and data.locType and data.locType == "FEAR" then
return true
end
end
return false
end

local function APLCallback_ArmsWarrior()
local msWindow = 1
local inCombat = UnitAffectingCombat("player")
local hasTarget = UnitExists("target") and not UnitIsDeadOrGhost("target")
local isBoss = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
local inMeleeRange = (IsSpellInRange("致死打击", "target") == 1)
local gcdRemain = HGD_getSpellCD(61304) or 0
local win = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
local function cd(id)
return HGD_cdOf(id, gcdRemain)
end
local rage = UnitPower("player", 1) or 0

--[2026-11-21 校准: 战斗怒吼维护(buff剩余<=3s且无CD时优先补, 与命令怒吼同口径)]
if (HGD_getBuff("player", 47436, "HELPFUL") or 0) <= 3 and cd(47436) <= win then
return 47436
end

if cd(S.BerserkerRage) <= win and hasFear() then
return S.BerserkerRage
end

--[2026-11-22 校准] 原鲁莽块已前移到血性狂暴之前(见上), 此处不再重复判定

if hasTarget then
local chargeCD = cd(S.Charge)
local interceptCD = cd(S.Intercept)
local heroThrowCD = cd(S.HeroicThrow)

if not inMeleeRange and (IsSpellInRange("冲锋", "target") == 1) then
if chargeCD <= win then
return S.Charge
end
if rage >= 10 and chargeCD < 17 and chargeCD > win and interceptCD <= win then
return S.Intercept
end
end

if isBoss and heroThrowCD <= win and not inMeleeRange then
return S.HeroicThrow
end
end

--[2026-11-22 校准] 鲁莽无怒气消耗且3分钟CD, BOSS战CD好就用.
-- 原实现要求 rage<=10 且在血性狂暴(+20怒)之后判定 → 开局怒气>10 时永久不触发(实测整场0次).
if hasTarget and isBoss and cd(S.Recklessness) <= win then
return S.Recklessness
end

if rage < 70 and cd(S.Bloodrage) <= win then
return S.Bloodrage
end

if hasTarget and UnitIsPlayer("target") and UnitCanAttack("player", "target") and inMeleeRange then
if (math.max(0, (HGD_getDebuff("target", S.Hamstring, "HARMFUL") or 0) - gcdRemain) <= 0) and cd(S.Hamstring) <= win then
return S.Hamstring
end
end

if hasTarget and isBoss then
--[2026-11-22 校准] 碎裂投掷(5分钟团队破甲)默认不自动放, 避免起手抢GCD; 需要时打开 autoShatter
if HGDParam.config.autoShatter and cd(S.ShatteringThrow) <= win and (math.max(0, (HGD_getDebuff("target", S.ShatteringThrow, "HARMFUL") or 0) - gcdRemain) <= 0) and rage >= 25 then
return S.ShatteringThrow
end

if inMeleeRange and HGD_getItemCD(10) <= 0 then
return -112
end

if inMeleeRange and HGDParam.config.autoBomb
and ((GetItemCount(41119) > 0 and HGD_getItemCD(41119) <= 0)
or (GetItemCount(42641) > 0 and HGD_getItemCD(42641) <= 0)) then
return -100
end
end

if (not inCombat) or (not hasTarget) then
return S.Attack
end

--[2026-11-02 I阶段修复: 利刃风暴引导期改推攻击键。原重推46924每tick点一次全部cd-fizzle
-- (6s引导×CPS2.5≈16次卡死连击), 真实客户端引导期按其他键无意义, 攻击键静默即可]
if BladestormActive then
if GetTime() - BladestormStart >= 6 then
BladestormActive = false
end
return S.Attack
end

local hp = getHPPercent("target")
local TfBDUr = math.max(0, (HGD_getBuff("player", S.TasteForBlood, "HELPFUL|PLAYER") or 0) - gcdRemain)
local hasTfB = (TfBDUr > 0)
local hasSD = (math.max(0, (HGD_getBuff("player", S.SuddenDeath, "HELPFUL|PLAYER") or 0) - gcdRemain) > 0)
local hasRend = (math.max(0, (HGD_getDebuff("target", S.Rend, "HARMFUL|PLAYER") or 0) - gcdRemain) > 0)
local hasSS = (math.max(0, (HGD_getBuff("player", S.SweepingStrikes, "HELPFUL|PLAYER") or 0) - gcdRemain) > 0)
local _, destroyerStacks = HGD_getBuff("player", S.Destroyer, "HELPFUL|PLAYER")
destroyerStacks = destroyerStacks or 0
local targetDeadTime = HGD_getTargetDeadTime() or 999
local swingRemain = getSwingRemain()
local isOffhandHasWeapon = (GetInventoryItemLink("player", INVSLOT_OFFHAND) ~= nil)
local rendCD = cd(S.Rend)
local opCD = cd(S.Overpower)
local msCD = cd(S.MortalStrike)
local bsCD = cd(S.Bladestorm)
local slamCD = cd(S.Slam)
local exeCD = cd(S.Execute)
local tcCD = cd(S.ThunderClap)

local AOECount = getNearbyCount()
--[2026-11-01 装备自适应: AOE阈值根据急速/装备调整]
local haste = Engine.getHastePercent() or 0
local gearScore = Engine.getGearScore() or 0
local aoeThreshold = 3
if haste > 10 or gearScore > 225 then aoeThreshold = 2 end
if haste > 20 or gearScore > 250 then aoeThreshold = 2 end

if HGDParam.config.SmartAOE and AOECount >= aoeThreshold then
intoCleaveMode = true
else
intoCleaveMode = false
end

--[2026-10-08 v2.2 Bug修复: 阈值70→50; 70导致HS触发滞后, 高怒气场景漏触发]
--[2026-11-01 装备自适应: 怒气阈值根据急速调整]
local hsRageThreshold = 50 + (isOffhandHasWeapon and 0 or 25)
hsRageThreshold = hsRageThreshold - math.floor(haste / 10)
hsRageThreshold = math.max(30, hsRageThreshold)

local function autoSelectSpell(id)
if rage >= hsRageThreshold then
if intoCleaveMode and ((not hasSS) or AOECount >= 3) then
return -200000 - id
else
return -100000 - id
end
end
return id
end

local function scorePick()
local best, bestScore = nil, -1
local function consider(id, score, useAuto)
if score > bestScore then best, bestScore = id, score end
end

--[2026-11-04 清单对齐: 急速窗口(嗜血/英勇)剑刃风暴引导期收益下降, burstBonus 60→-60惩罚]
local burstBonus = 0
if (HGD_getBuff("player", S.Heroism, "HELPFUL") or 0) - gcdRemain > 0
or (HGD_getBuff("player", S.Bloodlust, "HELPFUL") or 0) - gcdRemain > 0 then
burstBonus = -60
end

if not hasRend and rendCD <= win then
consider(S.Rend, 900, true)
end

--[2026-11-01 装备自适应: Execute怒气阈值根据装备调整]
local exeRageThreshold1 = 15
local exeRageThreshold2 = 65
if gearScore > 250 then
exeRageThreshold1 = 10
exeRageThreshold2 = 50
elseif gearScore > 225 then
exeRageThreshold1 = 12
exeRageThreshold2 = 55
end

--[2026-11-04 清单对齐: 高亮斩杀删除双持限制, 猝死/压哨斩杀恒850(双手同分)]
if exeCD <= win and rage > exeRageThreshold1 and (hasSD or hp < 20) then
consider(S.Execute, 850, true)
end

--[2026-11-02 I阶段修复: 致死怒气门rage>30→>=30(耗30, =30即可放), 原门槛在30整时漏放]
if msCD <= win and rage >= 30 then
consider(S.MortalStrike, 800, true)
end

--[2026-11-04 清单对齐: 压制吃Destroyer层数, 3层提至860(致死之上), 1-2层+50*层数]
if opCD <= win and rage > 5 and hasTfB then
consider(S.Overpower, destroyerStacks >= 3 and 860 or (750 + 50 * destroyerStacks), true)
end

if exeCD <= win and msCD > msWindow and rage > exeRageThreshold2
and (hasSD or (hp < 20 and targetDeadTime <= math.max(gcdRemain+0.5, swingRemain+0.5))) then
consider(S.Execute, 700, true)
end

if intoCleaveMode then
if rage >= 30 and cd(S.SweepingStrikes) < win then
consider(S.SweepingStrikes, 650, false)
end
--[2026-11-01 装备自适应: Thunder Clap AOE阈值根据装备调整]
local tcAOEThreshold = 5
if gearScore > 250 then tcAOEThreshold = 4
elseif gearScore > 225 then tcAOEThreshold = 4 end
if rage >= 55 and AOECount > tcAOEThreshold and tcCD <= win then
consider(S.ThunderClap, 620, false)
end
end

--[2026-11-04 清单对齐: 热修版单体顺位"爆发>剑刃风暴>高亮斩杀>致死>压制>重击",
-- 剑刃风暴基础分600→860(爆发宏880之下/高亮斩杀850之上), 急速窗口叠加burstBonus惩罚]
if HGDParam.config.AutoBladestorm and bsCD <= win and targetDeadTime > 3 then
if isBoss then
consider(S.BladestormBurstMacro, 880 + burstBonus, false)
else
consider(S.Bladestorm, 860 + burstBonus, false)
end
end

--[2026-11-02 I阶段修复: 猛击加怒气预留(rage>=45或msCD>3)。原rage>=25即打猛击会把怒气
-- 吃到30以下, 致死CD转好放不出→180s致死仅2次/猛击89次; 真实循环致死卡CD打, 猛击纯填充]
if not isOffhandHasWeapon and msCD > msWindow and rage >= 25 and slamCD <= win and destroyerStacks < 3 then
if (TfBDUr <= 0 or TfBDUr >= 5) and (rage >= 45 or msCD > 3) then
consider(S.Slam, 550, true)
end
end
if best then
if best == S.BladestormBurstMacro or best == S.Bladestorm or best == S.SweepingStrikes or best == S.ThunderClap then
return best
end
return autoSelectSpell(best)
end
return autoSelectSpell(S.Attack)
end
return scorePick()
end

HuaGuDuo.APL_ArmsWarrior = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback_ArmsWarrior,
Name = "武器战士",
config = config,
Specials = {},
key = "WARRIOR:ARMS",
debug = function() return "武器战士" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARRIOR = HuaGuDuo.APLs.WARRIOR or {}
HuaGuDuo.APLs.WARRIOR.ARMS = HuaGuDuo.APL_ArmsWarrior
return HuaGuDuo.APL_ArmsWarrior
