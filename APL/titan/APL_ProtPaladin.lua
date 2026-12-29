--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)
local Engine = HuaGuDuo.Engine
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_ProtPaladin then return HuaGuDuo.APL_ProtPaladin end
local config = {
--[2026-11-04 修复: AutoBurst改为小写autoBurst, 与UI.lua:3536 syncBurst写入键apl.config.autoBurst对齐, 此前大写键导致面板"专精爆发"开关对防骑永不生效]
autoBomb=true, autoBurst=true,
--[2026-11-04 治疗坦克改造: 防骑配置Slot化, 开关默认与现网行为一致]
autoTaunt=true, autoRangedOpener=true,
sealSwitchEnabled=false, commandSealAoeCount=3,
selfSaveHealthPercent=35,
consecrationManaPercent=30,
avengersShieldManaPercent=0,
}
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

local ConsecrationBlackList = {
["维扎克斯将军"] = true,

}

local ID = {
RighteousHammer = 53595,
RighteousShield = 61411,
LightJudgement = 20271,
WisdomJudgement = 53408,
HolyShield = 48952,
Consecration = 48819,
HammerOfWrath = 48806,
AvengingWrath = 31884,
RighteousDefense = 31789,
HandofReckoning = 62124,
Exorcism = 48801,
DivinePlea = 54428,
GreaterSanctuary = 25899,
Sanctuary = 20911,
SacredShield = 53601,
RighteousFury = 25780,
DevotionAura = 48942,
SealOfVengeance = 31801,
SealOfCommand = 20375,
SealOfWisdom = 20166,
Forbearance = 25771,
LightJudgementBuf = 20185,
WisdomJudgementBuf = 20186,
AvengersShield = 48826,
DivineProtection = 498,
DivineShield = 642,
ArdentDefender = 66233,
HandOfFreedom = 1044,
}

local ActionList = {
{ ID.RighteousHammer, "spell", "正义之锤" },
{ ID.RighteousShield, "spell", "正义盾击" },
{ ID.LightJudgement, "spell", "圣光审判" },
{ ID.WisdomJudgement, "spell", "智慧审判" },
{ ID.HolyShield, "spell", "神圣之盾" },
{ ID.Consecration, "spell", "奉献" },
{ ID.HammerOfWrath, "spell", "愤怒之锤" },
{ ID.AvengingWrath, "spell", "复仇之怒" },
{ ID.Exorcism, "spell", "驱邪术" },
{ ID.DivinePlea, "spell", "神圣恳求" },
{ ID.Sanctuary, "macro", "/cast [@player] 庇护祝福", GetSpellTexture("庇护祝福") },
{ ID.SacredShield, "macro", "/cast [@player] 圣洁护盾", GetSpellTexture("圣洁护盾") },
{ ID.RighteousFury, "spell", "正义之怒" },
{ ID.DevotionAura, "spell", "虔诚光环" },
{ ID.SealOfCommand, "spell", "命令圣印" },
{ -112, "item", 10 },
{ -100, "macro", "/use 通用热力工程炸药\\n/use [@player] 萨隆邪铁炸弹", 133035},
--[2026-11-02 防骑技能补齐: 复仇者之盾/圣佑术/圣盾术/炽热防御者/自由之手/清算之手]
{ ID.AvengersShield, "spell", "复仇者之盾" },
{ ID.DivineProtection, "spell", "圣佑术" },
{ ID.DivineShield, "spell", "圣盾术" },
{ ID.ArdentDefender, "spell", "炽热防御者" },
{ ID.HandOfFreedom, "spell", "自由之手" },
{ ID.HandofReckoning, "spell", "清算之手" },
{ 6603, "macro", "/startattack" },
}

if UnitFactionGroup("player") == "Horde" then
ID.SealOfVengeance = 348704
table.insert(ActionList,{ID.SealOfVengeance,"spell","腐蚀圣印"})
else
table.insert(ActionList,{ID.SealOfVengeance,"spell","复仇圣印"})
end

local function getHPPercent(unit)
if not UnitExists(unit) then return 100 end
local cur = UnitHealth(unit)
local max = UnitHealthMax(unit)
if max == 0 then return 100 end
return (cur / max) * 100
end

local function getAOECount()

return Engine.getAOECount()
end

local lastreason = ""
local function recommend(spellId, reason)
if lastreason ~= reason then

lastreason = reason
end
return spellId
end

local function APLCallback()
local now = GetTime()
local CastWindow = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
local inCombat = UnitAffectingCombat("player")
local isMoving = (GetUnitSpeed("player") > 0)
local GCD = HGD_getSpellCD(61304)
local castingSpellName, _, _, _, endTimeMs = UnitCastingInfo("player")
if castingSpellName ~= nil then
GCD = math.max((endTimeMs/1000 - now), GCD)
end
local hasTarget = (UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDead("target"))
local isLockYou = (UnitExists("target") and UnitExists("targettarget") and UnitIsUnit("targettarget", "player"))
local CurMPPCT = UnitPower("player", 0) / UnitPowerMax("player", 0) * 100
local TarHPPCT = getHPPercent("target") or 99
local AOECount = getAOECount()
local inBossFight = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
local inMeleeRange = (IsSpellInRange("正义之锤", "target") == 1)

local SealOfVengeanceDur = HGD_getBuff("player", ID.SealOfVengeance, "HELPFUL") or 0
local SealOfCommandDur = HGD_getBuff("player", ID.SealOfCommand, "HELPFUL") or 0
local SealOfWisdomDur = HGD_getBuff("player", ID.SealOfWisdom, "HELPFUL") or 0
local SealDur = math.max(SealOfVengeanceDur, SealOfCommandDur, SealOfWisdomDur)
local RighteousFuryDur = HGD_getBuff("player", ID.RighteousFury, "HELPFUL") or 0
local DevotionAuraDur = HGD_getBuff("player", ID.DevotionAura, "HELPFUL") or 0
local SanctuaryDur = math.max(HGD_getBuff("player", ID.GreaterSanctuary, "HELPFUL") or 0, HGD_getBuff("player", ID.Sanctuary, "HELPFUL") or 0)

local SacredShieldDur = math.max(0, (HGD_getBuff("player", ID.SacredShield, "HELPFUL") or 0) - GCD)
local DivinePleaDur = math.max(0, (HGD_getBuff("player", ID.DivinePlea, "HELPFUL") or 0) - GCD)
--[2026-11-04 清单对齐: 翅膀(复仇之怒)buff剩余, 用于翅膀期审判第一优先]
local AvengingWrathDur = HGD_getBuff("player", ID.AvengingWrath, "HELPFUL") or 0
local ForbearanceDur = HGD_getDebuff("player", ID.Forbearance, "HARMFUL") or 0
local LightJudgmentDur = math.max(0, (HGD_getDebuff("target", ID.LightJudgementBuf, "HARMFUL") or 0) - GCD)
local WisdomJudgementDur = math.max(0, (HGD_getDebuff("target", ID.WisdomJudgementBuf, "HARMFUL") or 0) - GCD)

local ExorcismCD = HGD_cdOf(ID.Exorcism, GCD)
local HolyShieldCD = HGD_cdOf(ID.HolyShield, GCD)
--[2026-10-08 v0.2 APL微调: 修复防骑卡神圣之盾, 检查buff是否已存在]
local HolyShieldBuffDur = (HGD_getBuff("player", ID.HolyShield, "HELPFUL|PLAYER") or 0)
local RighteousHammerCD = HGD_cdOf(ID.RighteousHammer, GCD)
local RighteousShieldCD = HGD_cdOf(ID.RighteousShield, GCD)
local JudgmentCD = HGD_cdOf(ID.LightJudgement, GCD)
local ConsecrationCD = HGD_cdOf(ID.Consecration, GCD)
local HammerOfWrathCD = HGD_cdOf(ID.HammerOfWrath, GCD)
local DivinePleaCD = HGD_cdOf(ID.DivinePlea, GCD)
local AvengingWrathCD = HGD_cdOf(ID.AvengingWrath, GCD)

if not inCombat and castingSpellName == "驱邪术" then
inCombat = true
isLockYou = true
end

if RighteousFuryDur <= 0 then
return recommend(ID.RighteousFury, "正义之怒")
end

if SealDur <= (inCombat and 0 or 600) then
--[2026-11-04 治疗坦克改造: 命令圣印按怪数切换可配, 默认关闭保持复仇圣印]
if HGDParam.config.sealSwitchEnabled and AOECount >= (HGDParam.config.commandSealAoeCount or 3) then
return recommend(ID.SealOfCommand, "补命令圣印")
end
return recommend(ID.SealOfVengeance, "补圣印")
end

if not inCombat then
if SanctuaryDur <= 420 then
return recommend(ID.Sanctuary, "战前庇护祝福")
end

if DevotionAuraDur <= 0 then
return recommend(ID.DevotionAura, "虔诚光环")
end

if SacredShieldDur < CastWindow then
return recommend(ID.SacredShield, "战前圣洁护盾")
end

--[2026-11-04 治疗坦克改造: 远距离起手预读可关, 默认开启]
if HGDParam.config.autoRangedOpener ~= false and hasTarget and not inMeleeRange then
if not isMoving and ExorcismCD <= CastWindow then
return recommend(ID.Exorcism, "起手预读驱邪")
end
if (IsSpellInRange("圣光审判", "target") == 1) and JudgmentCD < CastWindow then
return recommend(ID.LightJudgement, "起手中距离审判")
end
end
end

--[2026-10-08 v0.2 Bug修复: 神盾已有buff则不重复推荐]
if (isLockYou or not inCombat) and HolyShieldCD < CastWindow and HolyShieldBuffDur < CastWindow then
return recommend(ID.HolyShield, "神盾")
end

--[2026-11-02 防骑防御CD链] 圣佑术(50%减伤) > 圣盾术(无敌)
--[2026-11-04 清单对齐: 炽热防御者(66233)为被动免死天赋的触发效果, 非主动技, 已删被动死代码]
local playerHpPct = getHPPercent("player")
--[2026-11-04 治疗坦克改造: 自保阈值由面板统一配置, 次级技能按档位向下递减排布]
local selfSaveHp = HGDParam.config.selfSaveHealthPercent or 35
if playerHpPct <= (selfSaveHp - 10) and HGD_getSpellCD(ID.DivineProtection) <= CastWindow and (HGD_getBuff("player", ID.DivineProtection, "HELPFUL") or 0) <= 0 then
return recommend(ID.DivineProtection, "圣佑术")
end
if playerHpPct <= (selfSaveHp - 20) and ForbearanceDur <= 0 and HGD_getSpellCD(ID.DivineShield) <= CastWindow then
return recommend(ID.DivineShield, "圣盾术")
end

--[2026-11-02 清算之手: 目标未攻击自己时嘲讽(建立/夺回仇恨)]
if HGDParam.config.autoTaunt ~= false and inCombat and hasTarget and not isLockYou and HGD_cdOf(ID.HandofReckoning, GCD) <= CastWindow then
return recommend(ID.HandofReckoning, "清算之手嘲讽")
end

-- 复仇者之盾: 远程高威胁+沉默, 非近战范围优先投掷(开怪/补仇恨)
--[2026-11-04 清单对齐: 复仇者之盾刷新远古烈王(设计意图标注, 不改行为)]
--[2026-11-04 治疗坦克改造: 复仇者之盾蓝量门控可配, 默认0=不启用(与现网一致)]
if hasTarget and HGD_cdOf(ID.AvengersShield, GCD) <= CastWindow and not inMeleeRange and CurMPPCT >= (HGDParam.config.avengersShieldManaPercent or 0) then
return recommend(ID.AvengersShield, "复仇者之盾远程")
end

if not inMeleeRange then
if TarHPPCT < 20 and HammerOfWrathCD < CastWindow then
return recommend(ID.HammerOfWrath, "远距离愤怒之锤")
end

if SacredShieldDur < CastWindow then
return recommend(ID.SacredShield, "远距离补圣洁护盾")
end
end

--[2026-11-04 清单对齐: 复仇者之盾近战范围卡CD(高威胁+沉默, 并刷新远古烈王), 移除蓝量宽松条件]
if HGD_cdOf(ID.AvengersShield, GCD) <= CastWindow then
return recommend(ID.AvengersShield, "复仇者之盾")
end

if RighteousHammerCD < CastWindow then
return recommend(ID.RighteousHammer, "正义之锤")
end

--[2026-11-04 清单对齐: 翅膀期审判第一优先(保留原ConsecrationCD<6.5错位逻辑精神), 奉献仅在审判CD>2s时穿插]
if AvengingWrathDur > 0 and JudgmentCD < CastWindow and ConsecrationCD < 6.5 then
if WisdomJudgementDur > 12 and LightJudgmentDur <= 9 then
return recommend(ID.LightJudgement, "翅膀圣光审判")
end
return recommend(ID.WisdomJudgement, "翅膀智慧审判")
end

if inMeleeRange and AOECount >= getAdaptiveAOEThreshold(3) and ConsecrationCD < CastWindow and CurMPPCT > getAdaptiveManaThreshold(HGDParam.config.consecrationManaPercent or 30) and (AvengingWrathDur <= 0 or JudgmentCD > 2) then
return recommend(ID.Consecration, "AOE优先奉献")
end

if JudgmentCD < CastWindow and ConsecrationCD < 6.5 then
if WisdomJudgementDur > 12 and LightJudgmentDur <= 9 then
return recommend(ID.LightJudgement, "圣光审判")
end
return recommend(ID.WisdomJudgement, "智慧审判")
end

if DivinePleaDur <= 0 and DivinePleaCD < CastWindow then
return recommend(ID.DivinePlea, "维持恳求")
end
if HGDParam.config.autoBurst and inMeleeRange and inBossFight then
if AvengingWrathCD < CastWindow and ForbearanceDur < 90 then
return recommend(ID.AvengingWrath, "爆发翅膀")
end

if HGD_getItemCD(10) <= 0 then
return recommend(-112, "工程手套")
end

if HGDParam.config.autoBomb
and ((GetItemCount(41119) > 0 and HGD_getItemCD(41119) <= 0)
or (GetItemCount(42641) > 0 and HGD_getItemCD(42641) <= 0)) then
return recommend(-100, "炸弹")
end
end

if inMeleeRange and RighteousShieldCD < CastWindow then
return recommend(ID.RighteousShield, "正义盾击")
end

if TarHPPCT < 20 and AOECount < 2 and HammerOfWrathCD < CastWindow then
return recommend(ID.HammerOfWrath, "愤怒之锤")
end

if inMeleeRange and ConsecrationCD < CastWindow and CurMPPCT > getAdaptiveManaThreshold(HGDParam.config.consecrationManaPercent or 30) and (not ConsecrationBlackList[UnitName("target")]) and (AvengingWrathDur <= 0 or JudgmentCD > 2) then
return recommend(ID.Consecration, "常规奉献")
end

if SanctuaryDur <= 30 then
return recommend(ID.Sanctuary, "战中庇护祝福")
end
if SacredShieldDur < CastWindow then
return recommend(ID.SacredShield, "补圣洁护盾")
end

return 6603
end

HuaGuDuo.APL_ProtPaladin = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback,
Name = "防护圣骑士",
config = config,
Specials = {},
key = "PALADIN:PROTECTION",
debug = function() return "防护圣骑士" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PALADIN = HuaGuDuo.APLs.PALADIN or {}
HuaGuDuo.APLs.PALADIN.PROTECTION = HuaGuDuo.APL_ProtPaladin
return HuaGuDuo.APL_ProtPaladin
