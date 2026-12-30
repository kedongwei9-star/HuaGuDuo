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
if HuaGuDuo.APL_FuryWarrior then return HuaGuDuo.APL_FuryWarrior end
local config = { autoBomb=true,autoBurst=true,autoPummel=true }
local hgd_env = { config = config }
local HGDParam = hgd_env

local dwUsed = false

local S = {
HeroicStrike = 47450,
Bloodthirst = 23881,
Whirlwind = 1680,
Slam = 47475,
Execute = 47471,
Bloodrage = 2687,
BerserkerRage = 18499,
Recklessness = 1719,
Cleave = 47520,
Intercept = 20252,
Charge = 11578,
HeroicThrow = 57755,
ShatteringThrow = 64382,
DeathWish = 12292,
Pummel = 6552,
Bloodsurge = 46916,
--[2026-11-04 清单对齐: 补猝死检测(与武器战一致)]
SuddenDeath = 52437,
BURST_MACRO_ID = 9999998,
}

local S_HS = {
Bloodthirst = -100000-S.Bloodthirst,
Whirlwind = -100000-S.Whirlwind,
Slam = -100000-S.Slam,
Execute = -100000-S.Execute,
}

local S_CL = {
Bloodthirst = -200000-S.Bloodthirst,
Whirlwind = -200000-S.Whirlwind,
Slam = -200000-S.Slam,
Execute = -200000-S.Execute,
}

local BurstMacroBody = "/cast 死亡之愿\\n"..Engine.getBurstDynamicPart().."/use 通用热力工程炸药\\n/use [@player] 萨隆邪铁炸弹"

local ActionList = {

{ S_HS.Bloodthirst, "macro", "/cast 嗜血\\n/cast !英勇打击", GetSpellTexture("嗜血") },
{ S_HS.Whirlwind, "macro", "/cast 旋风斩\\n/cast !英勇打击", GetSpellTexture("旋风斩") },
{ S_HS.Slam, "macro", "/cast !英勇打击\\n/cast 猛击", GetSpellTexture("猛击") },
{ S_HS.Execute, "macro", "/cast !英勇打击\\n/cast 斩杀", GetSpellTexture("斩杀") },

{ S_CL.Bloodthirst, "macro", "/cast 嗜血\\n/cast !顺劈斩", GetSpellTexture("嗜血") },
{ S_CL.Whirlwind, "macro", "/cast 旋风斩\\n/cast !顺劈斩", GetSpellTexture("旋风斩") },
{ S_CL.Slam, "macro", "/cast !顺劈斩\\n/cast 猛击", GetSpellTexture("猛击") },
{ S_CL.Execute, "macro", "/cast !顺劈斩\\n/cast 斩杀", GetSpellTexture("斩杀") },

{ S.Bloodthirst, "macro", "/cast 嗜血\\n/stopcasting", GetSpellTexture("嗜血") },
{ S.Whirlwind, "macro", "/cast 旋风斩\\n/stopcasting", GetSpellTexture("旋风斩") },
{ S.Slam, "macro", "/cast 猛击\\n/stopcasting", GetSpellTexture("猛击") },
{ S.Execute, "macro", "/cast 斩杀\\n/stopcasting", GetSpellTexture("斩杀") },
{ S.BURST_MACRO_ID, "macro", BurstMacroBody, GetSpellTexture("死亡之愿") },
{ S.Pummel, "spell", "拳击" },
{ S.Bloodrage, "spell", "血性狂暴" },
{ S.HeroicStrike, "spell", "英勇打击" },
{ S.Cleave, "spell", "顺劈斩" },
{ S.BerserkerRage, "spell", "狂暴之怒" },
{ S.Recklessness, "spell", "鲁莽" },
{ S.Intercept, "macro", "/cast [stance:1/2] !狂暴姿态\\n/cast 拦截", GetSpellTexture("拦截") },
{ S.Charge, "macro", "/cast [stance:2/3] !战斗姿态\\n/cast 冲锋", GetSpellTexture("冲锋") },
{ S.HeroicThrow, "spell", "英勇投掷" },
{ S.ShatteringThrow, "spell", "碎裂投掷" },
{ S.DeathWish, "spell", "死亡之愿" },
--[2026-11-21 校准: 狂暴战维持战斗怒吼, 花咕朵此前无任何怒吼行]
{ 47436, "macro", "/cast 战斗怒吼", GetSpellTexture("战斗怒吼") },
{ 6603, "macro", "/startattack" },
{ -6603, "macro", "/stopcasting\\n/startattack", GetSpellTexture(6603) },
{ -112, "item", 10 },
{ -100, "macro", "/cqs\\n/use 通用热力工程炸药\\n/use [@player] 萨隆邪铁炸弹\\n/cqs", 133035 },
{ 2458, "spell", "狂暴姿态" }
}

local function getHPPercent(unit)
unit = unit or "target"
if not UnitExists(unit) then return 0 end
local m = UnitHealthMax(unit)
if m == 0 then return 0 end
return (UnitHealth(unit) / m) * 100
end

local SwingTimer = {
baseSpeed = 0,
lastSwing = 0,
pauseTotal = 0,
isPaused = false
}

local function getSwingRemain()
SwingTimer.baseSpeed = UnitAttackSpeed("player") or SwingTimer.baseSpeed
local remain = SwingTimer.baseSpeed - (GetTime() - SwingTimer.lastSwing - SwingTimer.pauseTotal)
return math.max(0, remain)
end

local Manager = CreateFrame("Frame", "HuaGuDuo_FuryWarrior_Manager")
Manager:SetScript("OnUpdate", function(_, elapsed)
if SwingTimer.isPaused then
SwingTimer.pauseTotal = SwingTimer.pauseTotal + elapsed
end
end)
--[2026-10-08 v2.0 Bug修复: 恢复COMBAT_LOG_EVENT_UNFILTERED事件]
Manager:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
--[2026-11-13 性能: 只关心玩家自己的施法, 改单位事件过滤, 团本里不再被团员施法唤醒]
Manager:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
Manager:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player")
Manager:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
Manager:RegisterEvent("PLAYER_REGEN_ENABLED")
Manager:SetScript("OnEvent", function(_, event, ...)
if event == "COMBAT_LOG_EVENT_UNFILTERED" then
--[2026-10-20 M7修复: isOffHand参数位置按子事件区分(retail CLEU签名, CombatLogGetCurrentEventInfo含时间戳):
-- SWING_DAMAGE第21位(amount@12,overkill,school,resisted,blocked,absorbed,critical,glancing,crushing,isOffHand),
-- SWING_MISSED第13位(missType@12,isOffHand). 原统一取第24位恒nil→副手挥砍也刷新主手挥砍计时]
--[A6 2026-12-30: 同一事件的 payload 只取一次(原来一次事件连调 4 次); 缺 API/CVar 关闭时是空表]
local payload = { CLEU() }
local subEvent = payload[2]
if subEvent ~= "SWING_DAMAGE" and subEvent ~= "SWING_MISSED" then return end
local srcGUID = payload[4]
if srcGUID ~= UnitGUID("player") then return end
local isOffHand
if subEvent == "SWING_DAMAGE" then
isOffHand = payload[21]
else
isOffHand = payload[13]
end
if not isOffHand then
SwingTimer.lastSwing = GetTime()
SwingTimer.pauseTotal = 0
SwingTimer.isPaused = false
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

local function TargetIsCasting()
local name, _, _, _, _, _, _, notInterruptible = UnitCastingInfo("target")
if name and not notInterruptible then
return true
end
local channelName, _, _, _, _, _, notInterruptible2 = UnitChannelInfo("target")
if channelName and not notInterruptible2 then
return true
end
return false
end

local function getNearbyCount()

return Engine.getAOECount()
end

local function APLCallback_FuryWarrior()

local inCombat = UnitAffectingCombat("player")

if not inCombat then
dwUsed = false
end

local win = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
local gcdRemain = HGD_getSpellCD(61304) or 0
local function cd(id)
return HGD_cdOf(id, gcdRemain)
end
local rage = UnitPower("player", 1) or 0
local hp = getHPPercent("target")

local intoCleaveMode = (getNearbyCount() >= 2)

local hasBS = (math.max(0, (HGD_getBuff("player", S.Bloodsurge, "HELPFUL|PLAYER") or 0) - gcdRemain) > 0)
--[2026-11-04 清单对齐: 猝死proc检测(仿武器战写法), 桥接第2返回值为层数]
local sdDur, sdStacks = HGD_getBuff("player", S.SuddenDeath, "HELPFUL|PLAYER")
local hasSD = (math.max(0, (sdDur or 0) - gcdRemain) > 0)
sdStacks = sdStacks or 0
local isBoss = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
local inMeleeRange = (IsSpellInRange("嗜血", "target") == 1)

local bt = cd(S.Bloodthirst)
local ww = cd(S.Whirlwind)
local rk = cd(S.Recklessness)
local ic = cd(S.Intercept)
local ht = cd(S.HeroicThrow)
local br = cd(S.Bloodrage)
local bz = cd(S.BerserkerRage)
local dw = cd(S.DeathWish)
local st = cd(S.ShatteringThrow)
local pm = cd(S.Pummel)

if not dwUsed and dw > 90 then
dwUsed = true
end

if not inCombat and not inMeleeRange and GetShapeshiftForm() == 1 and (IsSpellInRange("冲锋", "target") == 1) then
local chargeCD = cd(S.Charge)
if chargeCD <= win then
return S.Charge
end
end

if GetShapeshiftForm() ~= 3 then
return 2458
end

--[2026-11-21 校准: 战斗怒吼维护(buff剩余<=3s且无CD时优先补)]
if (HGD_getBuff("player", 47436, "HELPFUL") or 0) <= 3 and cd(47436) <= win then
return 47436
end

if not UnitExists("target") or UnitIsDeadOrGhost("target") then
return 6603
end

if HGDParam.config.autoPummel and inMeleeRange and pm <= 0 and rage >= 10 and TargetIsCasting() then
return S.Pummel
end

if rage < 70 and br <= win then
return S.Bloodrage
end

if bz <= win and hasFear() then
return S.BerserkerRage
end

if ic <= win and rage >= 10 and not inMeleeRange and (IsSpellInRange("拦截", "target") == 1) then
return S.Intercept
end

--[2026-10-13 #4倒置修复: 碎裂投掷上移至英勇投掷之前(对齐参考 爆发与旋风组>收尾组);
-- 原结构脱近战位时先英勇投掷再碎裂]
--[2026-11-04 清单对齐: 碎裂投掷对齐爆发, 仅死亡之愿/鲁莽激活中推荐(10秒团队增伤窗口)]
local dwActive = (HGD_getBuff("player", "死亡之愿", "HELPFUL|PLAYER") or 0) > 0
local rkActive = (HGD_getBuff("player", "鲁莽", "HELPFUL|PLAYER") or 0) > 0
if HGDParam.config.autoBurst and isBoss and st <= win and (dwActive or rkActive) and (math.max(0, (HGD_getDebuff("target", S.ShatteringThrow, "HARMFUL") or 0) - gcdRemain) <= 0) and rage >= 25 then
return S.ShatteringThrow
end

if isBoss and ht <= win and not inMeleeRange then
return S.HeroicThrow
end

if HGDParam.config.autoBurst and isBoss and inMeleeRange then

if dw <= win and not dwUsed
and ((GetNumGroupMembers() < 2) or ((HGD_getBuff("player", 2825, "HELPFUL") or 0) > 0) or ((HGD_getBuff("player", 32182, "HELPFUL") or 0) > 0)) then
return S.BURST_MACRO_ID
end

if dwUsed and rk <= win then
return S.Recklessness
end

if (HGD_getItemCD(10) <= 0) then
return -112
end

if HGDParam.config.autoBomb
and ((GetItemCount(41119) > 0 and HGD_getItemCD(41119) <= 0)
or (GetItemCount(42641) > 0 and HGD_getItemCD(42641) <= 0)) then
return -100
end
end

local function autoSelectSpell(id)
--[2026-11-01 装备自适应: 根据急速调整英勇打击/顺劈斩怒气阈值]
local haste = Engine.getHastePercent() or 0
local rageThreshold = 45 - math.floor(haste / 5)
rageThreshold = math.max(30, rageThreshold)
if rage >= rageThreshold then
if intoCleaveMode then
return -200000 - id
else
return -100000 - id
end
end
return id
end

local SwingRemain = getSwingRemain()
local function scorePick()
local best, bestScore = 6603, -1
local function consider(id, score, useAuto)
if score > bestScore then best, bestScore = id, score end
end

if bt <= win then
consider(S.Bloodthirst, 800, true)
end

if ww <= win and bt > win then
consider(S.Whirlwind, 750, true)
end

if hasBS and bt > win and ww > win then
consider(S.Slam, 700, true)
end

--[2026-11-01 装备自适应: 放宽Execute条件 - 高装等时更早使用斩杀]
local gearScore = Engine.getGearScore() or 0
local executeRageThreshold = 60
local executeCDThreshold = 1.5
if gearScore > 250 then
executeRageThreshold = 45
executeCDThreshold = 1.0
elseif gearScore > 225 then
executeRageThreshold = 50
executeCDThreshold = 1.2
end

if hp < 20 and not hasBS and bt >= executeCDThreshold and ww >= executeCDThreshold and rage >= executeRageThreshold then
consider(S.Execute, 650, true)
end

--[2026-11-04 清单对齐: 猝死proc存在时斩杀提分至850(高于嗜血800), 不设bt/ww冷却门槛;
-- 嗜血与斩杀同就绪时hasSD斩杀优先, 两层机制允许先嗜血后立即斩杀不丢斩杀]
if hasSD and rage >= 15 then
consider(S.Execute, 850, true)
end

if rage < 30 and SwingRemain < 0.3 then
if IsCurrentSpell(S.HeroicStrike) or IsCurrentSpell(S.Cleave) then
return -6603
else
return 6603
end
end

--[2026-10-11 v3.0 英勇打击/顺劈斩怒气阈值修正: WotLK英勇打击耗15怒(非12),
-- 原阈值rage>=12会导致12-14怒时推荐后fizzle→卡死连击. 顺劈斩耗20怒]
if rage >= 15 and not intoCleaveMode and SwingRemain >= 0.3 then
if not IsCurrentSpell(S.HeroicStrike) then
consider(S.HeroicStrike, 500, false)
end
end

if rage >= 20 and intoCleaveMode and SwingRemain >= 0.3 then
if not IsCurrentSpell(S.Cleave) then
consider(S.Cleave, 450, false)
end
end
if best == 6603 then return 6603 end
if best == S.HeroicStrike or best == S.Cleave then return best end
return autoSelectSpell(best)
end
return scorePick()
end

HuaGuDuo.APL_FuryWarrior = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback_FuryWarrior,
Name = "狂怒战士",
config = config,
Specials = {},
key = "WARRIOR:FURY",
debug = function() return "狂怒战士" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARRIOR = HuaGuDuo.APLs.WARRIOR or {}
HuaGuDuo.APLs.WARRIOR.FURY = HuaGuDuo.APL_FuryWarrior
return HuaGuDuo.APL_FuryWarrior

