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
if HuaGuDuo.APL_FrostDK then return HuaGuDuo.APL_FrostDK end
local config = { autoBomb=true,autoBurst=true,autoDnD=true,autoInterrupt=true,smartAOE=true }
local hgd_env = { config = config }
local HGDParam = hgd_env

local function getAdaptiveAOEThreshold(base)
    local haste = Engine.getHastePercent() or 0
    local gearScore = Engine.getGearScore() or 0
    local reduction = haste / 100 * 0.2
    if gearScore > 250 then reduction = reduction + 0.1 end
    return math.max(2, math.floor(base * (1 - reduction)))
end

local function getAdaptiveResourceThreshold(base)
    local gearScore = Engine.getGearScore() or 0
    if gearScore > 250 then return base - 10 end
    if gearScore > 225 then return base - 5 end
    return base
end

HGDParam.config = HGDParam.config or {}

local hasDiseaseGlyph = true
local hasFSGlyph = true
local DiseaseDurMax = 15
local LastUnbreakArmorTime = 0
local LastAOETime = 0
local LastPestilenceTime = 0

local ID = {
Obliterate = 51425,
FrostStrike = 55268,
HowlingBlast = 51411,
BloodStrike = 49930,
IcyTouch = 49909,
PlagueStrike = 49921,
Pestilence = 50842,
UnbreakArmor = 51271,
BloodTap = 45529,
WinterHorn = 57623,
FrostWyrm = 1314847,
EmpowerRune = 47568,
RaiseDead = 46584,
BloodPres = 48266,
Deathchill = 49796,
MindFreeze = 47528,
DeathDecay = 49938,
UnholyStrength = 53365,
KillingMachine = 51124,
FreezingFog = 59052,
FrostFever = 55095,
BloodPlague = 55078,
}

local ActionList = {
{ID.Obliterate, "macro", "/cast [nochanneling] 湮没\\n/petattack [combat]", GetSpellTexture("湮没")},
{ID.FrostStrike, "macro", "/cast [nochanneling] 冰霜打击\\n/petattack [combat]", GetSpellTexture("冰霜打击")},
{ID.BloodStrike, "macro", "/cast [nochanneling] 鲜血打击\\n/petattack [combat]", GetSpellTexture("鲜血打击")},
{ID.IcyTouch, "macro", "/cast [nochanneling] 冰冷触摸\\n/petattack [combat]", GetSpellTexture("冰冷触摸")},
{ID.PlagueStrike, "macro", "/cast [nochanneling] 暗影打击\\n/petattack [combat]", GetSpellTexture("暗影打击")},
{ID.Pestilence, "spell", "传染"},
{ID.HowlingBlast, "spell", "凛风冲击"},
{ID.UnbreakArmor, "macro", "/cqs\\n/use 10\\n/cast 石像形态(种族特长)\\n/cast 狂暴(种族特长)\\n/cast 血性狂怒(种族特长)\\n/cast 狮心(种族特长)\\n/use 13\\n/use 14\\n/use 10\\n/cast 铜墙铁壁\\n/cqs", GetSpellTexture("铜墙铁壁")},
{ID.FrostWyrm, "spell", "死从天降"},
{ID.BloodTap, "spell", "活力分流"},
{ID.WinterHorn, "spell", "寒冬号角"},
{ID.EmpowerRune, "spell", "符文武器增效"},
{ID.RaiseDead, "spell", "亡者复生"},
{ID.BloodPres, "spell", "鲜血灵气"},
{ID.Deathchill, "spell", "黑锋冰寒"},
{ID.MindFreeze, "spell", "心灵冰冻"},
{ID.DeathDecay, "macro", "/cast [@player] 枯萎凋零", GetSpellTexture("枯萎凋零")},
{0-ID.BloodTap, "macro", "/cancelaura 活力分流", 136141},
{-100, "macro", "/use 通用热力工程炸药\\n/use [@player] 萨隆邪铁炸弹", 133035},
{6603, "macro", "/startattack\\n/petattack [combat]"},
}

local function getRuneCD(index)
local start, dur, isReady = GetRuneCooldown(index)
if isReady then
return 0
elseif start ~= nil and start > 0 then
return math.max(0,(start + dur - GetTime()))
end
return 1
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
local GCD = HGD_getSpellCD(61304)
local RunicPowerMax = UnitPowerMax("player", 6) or 130
local RunicPower = UnitPower("player", 6) or 0
local FSRunicPower = hasFSGlyph and 32 or 40
local AOECount = getNearbyCount()
local inBossFight = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
local TargetDeadTime = HGD_getTargetDeadTime()
local inMeleeRange = (IsSpellInRange("冰霜打击", "target") == 1)

local IcyTouchCD = HGD_cdOf(ID.IcyTouch, GCD)
local PlagueStrikeCD = HGD_cdOf(ID.PlagueStrike, GCD)
local BloodStrikeCD = HGD_cdOf(ID.BloodStrike, GCD)
local ObliterateCD = HGD_cdOf(ID.Obliterate, GCD)
local HowlingBlastCD = HGD_cdOf(ID.HowlingBlast, GCD)
local PestilenceCD = HGD_cdOf(ID.Pestilence, GCD)
local RaiseDeadCD = HGD_cdOf(ID.RaiseDead, GCD)
local WinterHornCD = HGD_cdOf(ID.WinterHorn, GCD)
local DeathDecayCD = HGD_cdOf(ID.DeathDecay, GCD)
local FrostWyrmCD = HGD_cdOf(ID.FrostWyrm, GCD)
local UnbreakArmorCD = HGD_getSpellCD(ID.UnbreakArmor)
local DeathchillCD = HGD_getSpellCD(ID.Deathchill)
local BloodTapCD = HGD_getSpellCD(ID.BloodTap)
local EmpowerRuneCD = HGD_getSpellCD(ID.EmpowerRune)

local UnholyStrengthDur = math.max(0, ((HGD_getBuff("player", ID.UnholyStrength, "HELPFUL") or 0) - GCD))
--[2026-11-04 清单对齐: 杀戮机器分级消费——层数取HGD_getBuff桥接第2返回值]
local _kmRaw, KillingMachineStacks = HGD_getBuff("player", ID.KillingMachine, "HELPFUL|PLAYER")
local KillingMachineDur = math.max(0, ((_kmRaw or 0) - GCD))
KillingMachineStacks = KillingMachineStacks or 0
local FreezingFogDur = math.max(0, ((HGD_getBuff("player", ID.FreezingFog, "HELPFUL|PLAYER") or 0) - GCD))
local WinterHornDur = math.max(0, ((HGD_getBuff("player", ID.WinterHorn, "HELPFUL") or 0) - GCD))
local UnbreakArmorDur = math.max(0, ((HGD_getBuff("player", ID.UnbreakArmor, "HELPFUL|PLAYER") or 0) - GCD))
local BloodTapDur = (HGD_getBuff("player", ID.BloodTap, "HELPFUL|PLAYER") or 0)
local FrostFeverDur = math.max(0, ((HGD_getDebuff("target", ID.FrostFever, "HARMFUL|PLAYER") or 0) - GCD))
local BloodPlagueDur = math.max(0, ((HGD_getDebuff("target", ID.BloodPlague, "HARMFUL|PLAYER") or 0) - GCD))
local DiseaseDur = math.min(FrostFeverDur, BloodPlagueDur)

local PestilenceThreshold = (DiseaseDurMax == 21) and 3 or 5
local UnbreakArmorCDReal = UnbreakArmorCD
if LastUnbreakArmorTime ~= 0 then
UnbreakArmorCDReal = math.max(0, LastUnbreakArmorTime+60-now)
end
local isFrostWyrmSoon = HGDParam.config.autoBurst and (UnbreakArmorDur > 0 or UnbreakArmorCDReal < 3) and FrostWyrmCD <= 3

local BRune, FRune, URune, DRune = 0, 0, 0, 0
for i = 1, 6 do
if math.max(0, getRuneCD(i)-GCD) <= 0 then
local RunType = GetRuneType(i) or math.ceil(i/2)
if RunType == 1 then BRune = BRune + 1
elseif RunType == 2 then FRune = FRune + 1
elseif RunType == 3 then URune = URune + 1
elseif RunType == 4 then DRune = DRune + 1
end
end
end
local Rune1CD = math.max(0, getRuneCD(1)-GCD)
local Rune2CD = math.max(0, getRuneCD(2)-GCD)

if not UnitAffectingCombat("player") then
if GetShapeshiftForm() ~= 1 then
return recommend(ID.BloodPres,"战前血脸准备")
end
if WinterHornDur <= 60 and WinterHornCD <= CastWindow then
return recommend(ID.WinterHorn,"战前号角")
end
end

if not UnitExists("target") or UnitIsDeadOrGhost("target") or not UnitCanAttack("player", "target") then
return 6603
end

if HGDParam.config.autoInterrupt and inMeleeRange and TargetIsCasting() and HGD_getSpellCD(ID.MindFreeze) <= 0 then
return recommend(ID.MindFreeze, "打断")
end

if (FrostFeverDur <= (hasDiseaseGlyph and 2 or 5)) and IcyTouchCD <= CastWindow then
return recommend(ID.IcyTouch, "补病冰触")
end
if (BloodPlagueDur <= (hasDiseaseGlyph and 2 or 5)) and PlagueStrikeCD <= CastWindow then
return recommend(ID.PlagueStrike, "补病暗打")
end

if hasDiseaseGlyph and DiseaseDur > 0 and PestilenceCD <= CastWindow then

if DiseaseDur <= PestilenceThreshold then
if DiseaseDur > 3 and RunicPower > RunicPowerMax - 30 then
return recommend(ID.FrostStrike, "传染裕量冰打")
end
return recommend(ID.Pestilence, "刷病传染")
end

if DiseaseDur <= PestilenceThreshold+3 and BRune >= 2 and AOECount >= getAdaptiveAOEThreshold(2) then
LastAOETime = now
return recommend(ID.Pestilence, "宽裕传染")
end

if DiseaseDur < DiseaseDurMax-4 and (BRune == 1 or DRune == 1) and UnbreakArmorDur > 0 and BloodTapCD > 40 and EmpowerRuneCD <= 0 and math.max(Rune1CD, Rune2CD) < 8 then
return recommend(ID.Pestilence, "开局爆发传染")
end

if GetRuneType(1) ~= GetRuneType(2) and DiseaseDur < 11 and BloodTapCD < 1.5 and EmpowerRuneCD > 0 and UnbreakArmorDur > 8
and ObliterateCD > 2 and math.min(Rune1CD,Rune2CD) < 3 then
return recommend(ID.Pestilence, "小爆发三湮没前传染")
end
end

if HGDParam.config.smartAOE and AOECount >= getAdaptiveAOEThreshold(3) then

if LastAOETime == 0 and DiseaseDur > 1 and PestilenceCD <= CastWindow then
LastAOETime = now
end
if LastAOETime > LastPestilenceTime then
return recommend(ID.Pestilence, "AOE传染")
end

if FreezingFogDur > 0 and HowlingBlastCD <= CastWindow then
return recommend(ID.HowlingBlast, "白霜吹风")
end

if HGDParam.config.autoDnD and DeathDecayCD <= CastWindow then
return recommend(ID.DeathDecay, "AOE凋零")
end
else

if LastAOETime > 0 and (now - LastAOETime) > DiseaseDurMax - 2 then
LastAOETime = 0
end
end

if BloodStrikeCD <= CastWindow and inMeleeRange and BloodTapDur <= 0 and RunicPower < RunicPowerMax - 10 and (UnbreakArmorDur <= 0 or ObliterateCD > CastWindow)then

if (BRune >= 2) or (BRune+DRune >=2 and DiseaseDur > 10 and math.max(EmpowerRuneCD, FrostWyrmCD) <= 2) then
return recommend(ID.BloodStrike, "血打条件1")
end

if (DRune >= 2 and DiseaseDur < 7.5 and DiseaseDur > PestilenceThreshold
and UnbreakArmorCD > 6 and URune == FRune) then
return recommend(ID.BloodStrike, "血打条件2")
end

if ((BRune == 1 or DRune == 1) and GetRuneType(1) ~= GetRuneType(2) and DiseaseDur > (math.max(Rune1CD, Rune2CD)+0.2) and math.min(BloodTapCD,EmpowerRuneCD) > UnbreakArmorDur) then
return recommend(ID.BloodStrike, "血打条件3")
end

if (DRune == 1 and (GetRuneType(1) == GetRuneType(2)) and DiseaseDur > math.max(Rune1CD, Rune2CD)+0.2 and DiseaseDur < 8+math.min(BloodTapCD, math.max(Rune1CD, Rune2CD))
and DiseaseDur+UnbreakArmorCD > 10+Rune1CD+Rune2CD) then
return recommend(ID.BloodStrike, "血打条件4")
end

end

if HGDParam.config.autoBurst and inBossFight and inMeleeRange then
if UnbreakArmorCD <= CastWindow and DiseaseDur > PestilenceThreshold
and (EmpowerRuneCD <= 0 or DRune+FRune-URune >= 1) then
return recommend(ID.UnbreakArmor, "铜墙铁壁")
end
local UnholyForceDur = 1
if (GetInventoryItemID("player", 18) == 47673) then
UnholyForceDur = math.max(0, ((HGD_getBuff("player", 67383, "HELPFUL") or 0) - GCD))
end
if FrostWyrmCD <= CastWindow and UnbreakArmorDur > 0 and RunicPower >= getAdaptiveResourceThreshold(40)
and DiseaseDur > 1.7 and DRune < 2 then
if UnholyStrengthDur > 0 and UnholyForceDur > 0 then
return recommend(ID.FrostWyrm, "高质量冰龙")
end
if UnbreakArmorDur < 12 then
return recommend(ID.FrostWyrm, "超时冰龙")
end
end

if EmpowerRuneCD < CastWindow and BRune == 0 and FRune == 0 and URune == 0 and DRune == 0
and GetRuneType(1) == 4 and GetRuneType(2) == 4 and UnbreakArmorDur > 0 and DiseaseDur > 10.5 then
return recommend(ID.EmpowerRune, "符文武器爆发")
end
end

--[Execute phase: target < 20% HP - prioritize Obliterate and FrostStrike]
local targetHPPercent = 100
if UnitHealth and UnitHealthMax then
local hp = UnitHealth("target")
local hpMax = UnitHealthMax("target")
if hpMax and hpMax > 0 then targetHPPercent = hp / hpMax * 100 end
end
if targetHPPercent <= 20 and inBossFight and inMeleeRange then
if ObliterateCD <= CastWindow and DiseaseDur > 1.7 and FRune >= 1 and URune >= 1 then
return recommend(ID.Obliterate, "Execute phase Obliterate")
end
if RunicPower >= getAdaptiveResourceThreshold(40) and DiseaseDur > 1.7 then
return recommend(ID.FrostStrike, "Execute phase FrostStrike")
end
end

if BloodTapCD <= CastWindow and inMeleeRange then

if (hasDiseaseGlyph and DRune <= 0 and BRune <= 0 and DiseaseDur > 0 and DiseaseDur < math.min(0.5,Rune1CD,Rune2CD)) then
return recommend(ID.BloodTap, "救急传染分流")
end

if (DRune <= 0 and FRune <= 0 and UnbreakArmorDur > 10 and EmpowerRuneCD <= 0) then
return recommend(ID.BloodTap, "开局对齐湮没分流")
end

if (hasDiseaseGlyph and DRune+BRune == 1 and DiseaseDur > (9 + ((ObliterateCD<=0) and 1.5 or 0)) and UnbreakArmorDur > 0) then
return recommend(ID.BloodTap, "偷双死湮没分流")
end
end

if BloodTapDur > 0 and DRune <= 0 and EmpowerRuneCD > 10 then
return recommend(0-ID.BloodTap, "取消分流")
end

--[2026-11-04 清单对齐: 杀戮机器分级消费——爆发窗口=冰霜之柱(铜墙铁壁)激活期;
-- 本文件符文武器增效仅在柱内施放, 故该变量同源覆盖符武窗口]
local inBurstWindow = UnbreakArmorDur > 0
--[2026-11-04 清单对齐: 湮没符文可用判定(死符文可顶替冰/邪)]
local oblitRunesReady = (FRune + DRune >= 1) and (URune + DRune >= 1) and (FRune + URune + DRune >= 2)

--[2026-11-04 清单对齐: KM>=2层时湮没置顶]
if ObliterateCD <= CastWindow and inMeleeRange and DiseaseDur > 1.7
and KillingMachineStacks >= 2 and oblitRunesReady then
return recommend(ID.Obliterate, "双杀戮湮没置顶")
end

if ObliterateCD <= CastWindow and inMeleeRange and DiseaseDur > 1.7 then

if (FRune >= 1 and URune >= 1) then
if DeathchillCD <= 0 and UnbreakArmorDur > 0 and UnholyStrengthDur > 0 then
return recommend(ID.Deathchill, "黑风冰寒")
end
if HGDParam.config.smartAOE and AOECount >= getAdaptiveAOEThreshold(3) and HowlingBlastCD <= CastWindow then
return recommend(ID.HowlingBlast, "常规吹风")
end
--[2026-11-04 清单对齐: 白板湮没仅限无KM且非爆发期; 单杀戮湮没移至白霜之后, 双杀戮已置顶]
if KillingMachineStacks <= 0 and not inBurstWindow then
return recommend(ID.Obliterate, "常规湮没")
end
end

if (hasDiseaseGlyph and ((DRune >= 2) or (DRune >= 1 and URune >= 1))
and (BloodTapCD < DiseaseDur or BloodTapCD > 55 or DiseaseDur > 9)
and (DiseaseDurMax == 21 or UnbreakArmorDur > 0)) then
if HGDParam.config.smartAOE and AOECount >= getAdaptiveAOEThreshold(3) and HowlingBlastCD <= CastWindow then
return recommend(ID.HowlingBlast, "死符偷吹风")
end
--[2026-11-04 清单对齐: 死符白板湮没同口径——无KM且非爆发期才打]
if KillingMachineStacks <= 0 and not inBurstWindow then
return recommend(ID.Obliterate, "死符偷湮没")
end
end
end

if FreezingFogDur > 0 and HowlingBlastCD <= CastWindow and RunicPower < RunicPowerMax-20 and DiseaseDur > 1.7 then
return recommend(ID.HowlingBlast, "白霜吹风")
end

if HGDParam.config.autoBurst and inBossFight and TargetDeadTime > 12 then

if RaiseDeadCD <= CastWindow and RunicPower < RunicPowerMax and DiseaseDur > 1.7 then
return recommend(ID.RaiseDead, "食尸鬼")
end

if inMeleeRange and HGDParam.config.autoBomb
and ((GetItemCount(41119) > 0 and HGD_getItemCD(41119) <= 0)
or (GetItemCount(42641) > 0 and HGD_getItemCD(42641) <= 0)) then
return recommend(-100, "工程炸弹")
end
end

--[2026-11-04 清单对齐: 单杀戮湮没(KM==1层级)——位于白霜吹风之后、填充冰打之前]
if ObliterateCD <= CastWindow and inMeleeRange and DiseaseDur > 1.7
and KillingMachineStacks == 1 and oblitRunesReady then
return recommend(ID.Obliterate, "单杀戮湮没")
end

if inMeleeRange and RunicPower >= (getAdaptiveResourceThreshold(FSRunicPower)+(isFrostWyrmSoon and 40 or 0)) and DiseaseDur > 1.7 then
return recommend(ID.FrostStrike, "填充冰打")
end

if WinterHornCD <= CastWindow and RunicPower < RunicPowerMax-10 and DiseaseDur > 1.7 then
return recommend(ID.WinterHorn, "填充号角")
end

return recommend(6603, "兜底白刀")
end

local Manager = CreateFrame("Frame", "HuaGuDuo_FrostDK_Manager")
--[2026-10-08 v2.0 Bug修复: 恢复COMBAT_LOG_EVENT_UNFILTERED事件]
Manager:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
Manager:RegisterEvent("PLAYER_REGEN_DISABLED")
Manager:RegisterEvent("PLAYER_REGEN_ENABLED")
Manager:SetScript("OnEvent", function(_, evt)
if evt == "COMBAT_LOG_EVENT_UNFILTERED" then
local _, sub, _, src, _, _, _, dstG, _, _, _, sID, sName, _, miss = CLEU()
if src ~= UnitGUID("player") then return end
if sub == "SPELL_CAST_SUCCESS" then
if sID == ID.Pestilence then
LastPestilenceTime = GetTime()
elseif sID == ID.UnbreakArmor then
LastUnbreakArmorTime = GetTime()
end
end
elseif evt == "PLAYER_REGEN_DISABLED" then

if IsPlayerSpell(49562) then
DiseaseDurMax = 21
elseif IsPlayerSpell(49036) then
DiseaseDurMax = 18
else
DiseaseDurMax = 15
end

hasDiseaseGlyph = false
hasFSGlyph = false
for i = 1, 6 do
local enabled, _, _, glyphSpell = GetGlyphSocketInfo(i)
if enabled then
if glyphSpell == 63334 then
hasDiseaseGlyph = true
elseif glyphSpell == 58715 then
hasFSGlyph = true
end
end
end
elseif evt == "PLAYER_REGEN_ENABLED" then
LastAOETime = 0
LastPestilenceTime = 0
end
end)

HuaGuDuo.APL_FrostDK = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback,
Name = "冰霜死亡骑士",
config = config,
Specials = {},
key = "DEATHKNIGHT:FROST",
debug = function() return "冰霜死亡骑士" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DEATHKNIGHT = HuaGuDuo.APLs.DEATHKNIGHT or {}
HuaGuDuo.APLs.DEATHKNIGHT.FROST = HuaGuDuo.APL_FrostDK
return HuaGuDuo.APL_FrostDK

