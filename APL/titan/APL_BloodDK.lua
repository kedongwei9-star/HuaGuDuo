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
if HuaGuDuo.APL_BloodDK then return HuaGuDuo.APL_BloodDK end
local config = {
autoInterrupt = true, autoBoneShield = true, autoVampiricBlood = true,
autoIceboundFortitude = true, autoDeathPact = true, autoAntiMagicShield = true,
--[2026-11-04 治疗坦克改造: 自保统一档位, 次级技能按档位递减排布]
selfSaveHealthPercent = 40,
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

local function getAdaptiveResourceThreshold(base)
    local gearScore = Engine.getGearScore() or 0
    if gearScore > 250 then return base - 10 end
    if gearScore > 225 then return base - 5 end
    return base
end

local S = {
IcyTouch = 49909,
PlagueStrike = 49921,
DeathStrike = 49924,
BloodBoil = 49941,
DeathAndDecay = 49938,
Pestilence = 50842,
DeathCoil = 49895,
BloodTap = 45529,
RuneWeapon = 47568,
--[2026-11-04 清单对齐: 补心脏打击(名称法解析, 免疫时光服rank/泰坦重编号)]
HeartStrike = select(7, GetSpellInfo("心脏打击")) or 55050,
HornOfWinter = 57623,
GCDProbe = 61304,
}

local FrostFeverID = 55095
local BloodPlagueID = 55078
local HornOfWinterBuffID = 57623
local CoagulatedBloodID = 1282343

local openerStep = 0
local openerDone = false
local openerSQ = {
S.IcyTouch, S.IcyTouch, S.BloodTap, S.IcyTouch,
S.PlagueStrike, S.BloodBoil, S.DeathAndDecay, S.RuneWeapon,
S.IcyTouch
}

--[2026-11-04 清单对齐: 新增DPS血起手序列(门控=非冰脸, 即血脸/邪恶灵气):
-- 符文刃舞→双病→心脏打击×2→灵界打击→符文武器增效→心脏打击×4→灵界打击→凋零缠绕收尾;
-- 符文刃舞沿用既有ActionList行ID 49028(宏按名称施放)]
local openerSQ_DPS = {
49028, S.IcyTouch, S.PlagueStrike,
S.HeartStrike, S.HeartStrike,
S.DeathStrike,
S.RuneWeapon,
S.HeartStrike, S.HeartStrike, S.HeartStrike, S.HeartStrike,
S.DeathStrike,
S.DeathCoil
}
--[2026-11-04 清单对齐: 当前激活起手序列(按灵气二选一, 默认坦克向)]
local activeOpenerSQ = openerSQ
--[2026-11-04 清单对齐: 符武仇恨分支追踪(战斗开始时刻/符武当拍/符武后冰触连打计数)]
local combatStartTime = 0
local lastRuneWeaponTime = 0
local icyChainCount = 0

local function getDebuffRemain(unit, spellId)
return math.max(0, HGD_getDebuff(unit, spellId, "HARMFUL|PLAYER") or 0)
end

--[2026-10-11 v3.0 符文就绪检测: DK技能消耗符文, 仅查GetSpellCooldown不够,
-- 需检查对应符文是否就绪. 枯萎凋零=1冰+1邪, 灵界打击=1冰+1邪, 血液沸腾=1血, 传染=1血]
local function runeReady(index)
if not GetRuneCooldown then return true end
local start, dur, ready = GetRuneCooldown(index)
return ready and true or (start == nil or start == 0)
end
local function countReadyRunes()
local n = 0
for i = 1, 6 do if runeReady(i) then n = n + 1 end end
return n
end
local function hasRunesFor(costStr)
-- costStr: "B"=血, "F"=冰, "U"=邪; 统计需要的数量
local needB, needF, needU = 0, 0, 0
for c in costStr:gmatch(".") do
if c == "B" then needB = needB + 1
elseif c == "F" then needF = needF + 1
elseif c == "U" then needU = needU + 1
end
end
-- 血符文=1,2; 冰符文=3,4; 邪符文=5,6
local rb = (runeReady(1) and 1 or 0) + (runeReady(2) and 1 or 0)
local rf = (runeReady(3) and 1 or 0) + (runeReady(4) and 1 or 0)
local ru = (runeReady(5) and 1 or 0) + (runeReady(6) and 1 or 0)
return rb >= needB and rf >= needF and ru >= needU
end

local function hasCoagulatedBlood()
return (HGD_getBuff("player", CoagulatedBloodID, "HELPFUL") or 0) > 0
end

local function getAOECount()

return Engine.getAOECount()
end

local function hasPestilenceGlyph()
for i = 1, 6 do
local _, _, _, glyphID = GetGlyphSocketInfo(i)
if glyphID == 1287384 then
return true
end
end
return false
end

local function onCLEUEvent()
local _, subEvent, _, srcGUID, _, _, _, _, _, _, _, spellID = CLEU()
if srcGUID ~= UnitGUID("player") then return end
if subEvent == "SPELL_CAST_SUCCESS" then
--[2026-11-04 清单对齐: 符武当拍清零冰触连打计数, 符武后10s窗口内冰触累加(上限6由推荐处门控)]
if spellID == S.RuneWeapon then
lastRuneWeaponTime = GetTime()
icyChainCount = 0
elseif spellID == S.IcyTouch and lastRuneWeaponTime > 0 and (GetTime() - lastRuneWeaponTime) < 10 then
icyChainCount = icyChainCount + 1
end
if not openerDone and openerStep >= 1 then
if openerStep <= #activeOpenerSQ and spellID == activeOpenerSQ[openerStep] then
openerStep = openerStep + 1
if openerStep > #activeOpenerSQ then
openerDone = true
end
end
end
end
end

local Manager = CreateFrame("Frame", "HuaGuDuo_BloodDK_Manager", UIParent)
--[2026-10-08 v2.0 Bug修复: 恢复COMBAT_LOG_EVENT_UNFILTERED事件]
Manager:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
Manager:SetScript("OnEvent", function(_, e)
if e == "COMBAT_LOG_EVENT_UNFILTERED" then
onCLEUEvent()
end
end)

local ActionList = {

{ S.IcyTouch, "macro", "/cast 冰冷触摸\\n/cast !符文打击", GetSpellTexture("冰冷触摸") },
{ S.PlagueStrike, "macro", "/cast 暗影打击\\n/cast !符文打击", GetSpellTexture("暗影打击") },
{ S.DeathStrike, "macro", "/cast 灵界打击\\n/cast !符文打击", GetSpellTexture("灵界打击") },
--[2026-11-04 清单对齐: 补心脏打击条目(行ID与S表同源保证直接映射; 宏按名称施放免疫rank)]
{ S.HeartStrike, "macro", "/cast 心脏打击\\n/cast !符文打击", GetSpellTexture("心脏打击") },
{ S.BloodBoil, "macro", "/cast 血液沸腾\\n/cast !符文打击", GetSpellTexture("血液沸腾") },
{ S.DeathAndDecay, "macro", "/cast [@player] 枯萎凋零\\n/cast !符文打击", GetSpellTexture("枯萎凋零") },
{ S.Pestilence, "macro", "/cast 传染\\n/cast !符文打击", GetSpellTexture("传染") },
{ S.DeathCoil, "macro", "/cast 凋零缠绕\\n/cast !符文打击", GetSpellTexture("凋零缠绕") },
{ S.BloodTap, "spell", "活力分流" },
{ S.RuneWeapon, "spell", "符文武器增效" },
--[2026-10-13 APL校准: 补血DK三爆发技条目, 对齐deathknight/titan_blood_dps_apl]
{ 49016, "macro", "/cast [@player] 邪恶狂热\n/cast !符文打击", GetSpellTexture("邪恶狂热") },
{ 46584, "macro", "/cast 亡者复生\n/cast !符文打击", GetSpellTexture("亡者复生") },
{ 49028, "macro", "/cast 符文刃舞\n/cast !符文打击", GetSpellTexture("符文刃舞") },
{ S.HornOfWinter, "macro", "/cast 寒冬号角\\n/cast !符文打击", GetSpellTexture("寒冬号角") },
--[2026-11-01 校准: 血DK此前无打断, 补心灵冰冻(单rank, 10sCD, 20码)]
{ 47528, "spell", "心灵冰冻" },
{ 6603, "macro", "/startattack\\n/cast !符文打击" },
--[2026-11-02 血DKT防御CD补齐: 吸血鬼之血/冰封之韧/反魔法护罩/白骨之盾/天灾契约]
{ 55233, "spell", "吸血鬼之血" },
{ 48792, "spell", "冰封之韧" },
{ 48707, "spell", "反魔法护罩" },
{ 49222, "spell", "白骨之盾" },
{ 48743, "macro", "/cast 天灾契约\\n/cast !符文打击", GetSpellTexture("天灾契约") },
}

--[2026-11-01 校准: 目标可打断判定(施法/引导且非免疫打断)]
local function TargetIsCasting()
local name, _, _, _, _, _, _, notInterruptible = UnitCastingInfo("target")
if name and not notInterruptible then return true end
local channelName, _, _, _, _, _, notInterruptible2 = UnitChannelInfo("target")
if channelName and not notInterruptible2 then return true end
return false
end

local function APLCallback_BloodDK()
local win = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
local inCombat = UnitAffectingCombat("player")
local hasTarget = UnitExists("target") and not UnitIsDeadOrGhost("target") and UnitCanAttack("player", "target")
local gcdRemain = HGD_getSpellCD(S.GCDProbe) or 0
--[2026-11-03 P1统一cd语义: rem<=0(已转好)返回0——GCD中仍显示下一技能, 点击最多被静默吞掉;
-- rem>0 必须 max(CD剩余, gcdRemain) 双双进入排队窗口, 否则点击即报"技能还没准备好"]
local function cd(id)
return HGD_cdOf(id, gcdRemain)
end

if not inCombat then
openerStep = 0
openerDone = false
--[2026-11-04 清单对齐: 脱战重置符武仇恨分支计时]
combatStartTime = 0
lastRuneWeaponTime = 0
icyChainCount = 0
if UnitExists("target") and not UnitIsDeadOrGhost("target") and UnitCanAttack("player", "target") then
return S.IcyTouch
end
return 6603
end

--[2026-11-04 清单对齐: 记录战斗开始时刻(仇恨不足代理: 文件无仇恨变量, 用战斗开始<20s)]
if combatStartTime == 0 then combatStartTime = GetTime() end

if not hasTarget then return 6603 end

if HGDParam.config.autoInterrupt and cd(47528) <= win and TargetIsCasting() then return 47528 end

local runicPower = UnitPower("player", 6) or 0
local isBoss = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
local aoeCount = getAOECount()

-- [2026-11-02 血DKT防御CD链] 专家级坦克优先级: 先保命再输出.
-- 白骨之盾常驻(20%减伤3层) > 吸血鬼之血(+15%血上限+30%受疗) > 冰封之韧(50%减伤)
-- > 天灾契约(吃食尸鬼回血) > 反魔法护罩(吸收魔法)
local playerHp = UnitHealth("player")
local playerMaxHp = UnitHealthMax("player")
local playerHpPct = playerMaxHp > 0 and (playerHp / playerMaxHp * 100) or 100

-- 白骨之盾: 核心减伤, 保持常驻(3层, 消失或剩1层时补)
local boneShieldStacks = select(2, HGD_getBuff("player", 49222, "HELPFUL|PLAYER")) or 0
if HGDParam.config.autoBoneShield ~= false and cd(49222) <= win and boneShieldStacks <= 1 then
return 49222
end

--[2026-11-04 治疗坦克改造: 自保组开关+统一阈值, 默认值保持现网行为(40/30/35/50)]
local selfSaveHp = HGDParam.config.selfSaveHealthPercent or 40
-- 吸血鬼之血: 血量低于统一档位时开启(+15%上限+30%治疗效果, 配合灵界打击回血)
if HGDParam.config.autoVampiricBlood ~= false and playerHpPct <= selfSaveHp and cd(55233) <= win then
return 55233
end

-- 冰封之韧: 血量低于档位-10紧急减伤(50%减伤12s)
if HGDParam.config.autoIceboundFortitude ~= false and playerHpPct <= (selfSaveHp - 10) and cd(48792) <= win then
return 48792
end

-- 天灾契约: 血量低于档位-5时吃食尸鬼回血(需先召唤食尸鬼)
if HGDParam.config.autoDeathPact ~= false and playerHpPct <= (selfSaveHp - 5) and cd(48743) <= win then
return 48743
end

-- 反魔法护罩: 血量低于档位+10且目标在施法时开(吸收魔法伤害)
if HGDParam.config.autoAntiMagicShield ~= false and playerHpPct <= (selfSaveHp + 10) and cd(48707) <= win and TargetIsCasting() then
return 48707
end

local ffRem = getDebuffRemain("target", FrostFeverID)
local bpRem = getDebuffRemain("target", BloodPlagueID)
local bothDiseases = ffRem > 0 and bpRem > 0

local hasCoagulated = hasCoagulatedBlood()

--[2026-11-17 重编号/不同rank + 本客户端"GCD期间把GCD剩余当技能CD": 与插件主链路同口径处理,
-- 否则原ID查不到冷却(DND 恒"就绪")或 GCD 期被当成 DND 自身CD而漏放]
local dndID = (Engine and Engine.resolveID and Engine.resolveID(S.DeathAndDecay)) or S.DeathAndDecay
local dndStart, dndDuration = GetSpellCooldown(dndID)
local dndRemain = 0
if dndStart and dndDuration and dndDuration > 0 then
dndRemain = dndStart + dndDuration - GetTime()
if dndRemain < 0 then dndRemain = 0 end
if dndDuration <= 2 then
local gs, gd = GetSpellCooldown(61304)
if gs and gd and gs > 0 and gd > 0 then
local grem = gs + gd - GetTime()
if grem > 0 and grem <= 2 and math.abs(dndRemain - grem) <= 0.2 then dndRemain = 0 end
end
end
end

local isFrostPresence = GetShapeshiftForm() == 2
--[2026-11-04 清单对齐: 起手序列按灵气二选一——冰脸=坦克序列, 非冰脸(血脸/邪恶灵气)=DPS血序列]
if isBoss and not openerDone then
if openerStep == 0 then
activeOpenerSQ = isFrostPresence and openerSQ or openerSQ_DPS
openerStep = 1
end
if openerStep <= #activeOpenerSQ then
local spellID = activeOpenerSQ[openerStep]
--[v3.0] 开场序列需符文就绪, 否则等待(避免fizzle卡死)
local runeOk = true
if spellID == S.DeathAndDecay then runeOk = hasRunesFor("FU")
elseif spellID == S.IcyTouch then runeOk = hasRunesFor("F")
elseif spellID == S.PlagueStrike then runeOk = hasRunesFor("U")
elseif spellID == S.BloodBoil then runeOk = hasRunesFor("B")
elseif spellID == S.DeathStrike then runeOk = hasRunesFor("FU")
--[2026-11-04 清单对齐: DPS起手新增技能门——心打1血符文; 刃舞60符能/凋零缠绕40符能,
-- 不足则跳过该步(0符能起手不会卡死在刃舞上, 刃舞改由下方爆发链符能够时补放)]
elseif spellID == S.HeartStrike then runeOk = hasRunesFor("B")
elseif spellID == 49028 then runeOk = runicPower >= getAdaptiveResourceThreshold(60)
elseif spellID == S.DeathCoil then runeOk = runicPower >= getAdaptiveResourceThreshold(40)
end
if cd(spellID) <= win and runeOk then
return spellID
end
openerStep = openerStep + 1
if openerStep > #activeOpenerSQ then
openerDone = true
end
else
openerDone = true
end
end

--[2026-10-13 APL校准: 血DK爆发链(对齐参考): 空符文先符文武器增效; 双疾病下狂热快照→食尸鬼→刃舞;
-- 模拟器用超级加速器门控食尸鬼属全知对齐, 降级为双疾病+BOSS战; 刃舞补60符能门槛]
--[2026-11-04 清单对齐: DPS起手序列落地后openerDone会置真, 爆发链对非冰脸改为全程常驻
-- (保持改动前DPS行为: 刃舞/狂热/食尸鬼卡CD续用), 冰脸坦仍在起手完成后关闭]
if isBoss and (not openerDone or not isFrostPresence) then
if cd(S.RuneWeapon) <= win and countReadyRunes() == 0 then
return S.RuneWeapon
end
if bothDiseases and cd(49016) <= win and (cd(46584) <= win or cd(49028) <= win) then
return 49016
end
--[2026-11-21 全功能测试修复: 亡者复生已有食尸鬼时不可施放, 原条件只看双病+CD →
-- 场景默认带宠物时每GCD重推, 宏内回退符文打击符能不足 → 72次power fizzle/45连卡]
if bothDiseases and cd(46584) <= win and (not UnitExists("pet") or UnitIsDeadOrGhost("pet")) then
return 46584
end
if cd(49028) <= win and cd(46584) > win and cd(S.RuneWeapon) > win and runicPower >= getAdaptiveResourceThreshold(60) then
return 49028
end
end

--[2026-11-04 清单对齐: 符武仇恨分支——文件无仇恨变量, 用"战斗开始<20s"代理仇恨不足;
-- 冰脸坦符武后连续冰触至符文耗尽(最多6次, 窗口10s), 双病已上才接避免挤掉补病]
if isBoss and isFrostPresence and bothDiseases and combatStartTime > 0
and (GetTime() - combatStartTime) < 20
and lastRuneWeaponTime > 0 and (GetTime() - lastRuneWeaponTime) < 10
and icyChainCount < 6
and cd(S.IcyTouch) <= win and hasRunesFor("F") then
return S.IcyTouch
end

local needPest = false

if aoeCount >= getAdaptiveAOEThreshold(2) and bothDiseases then
for i = 1, 40 do
local unitid = "nameplate" .. i
if UnitExists(unitid) and UnitCanAttack("player", unitid) and not UnitIsDead(unitid) then
if Engine.getRange(unitid) <= 10 then
local ff = getDebuffRemain(unitid, FrostFeverID)
local bp = getDebuffRemain(unitid, BloodPlagueID)
if ff <= 4 or bp <= 4 then
needPest = true
break
end
end
end
end
end

if not needPest and bothDiseases and (ffRem < 3 or bpRem < 3) and hasPestilenceGlyph() then
needPest = true
end
if needPest and cd(S.Pestilence) <= win then
return S.Pestilence
end

if hasCoagulated and bothDiseases and cd(S.DeathAndDecay) <= win and hasRunesFor("FU") then
return S.DeathAndDecay
end

if dndRemain >= 0 and dndRemain < 2 and bothDiseases and not hasCoagulated and cd(S.BloodBoil) <= win and hasRunesFor("B") then
return S.BloodBoil
end

--[Execute phase: target < 20% HP - prioritize damage dump]
local targetHPPercent = 100
if UnitHealth and UnitHealthMax then
local hp = UnitHealth("target")
local hpMax = UnitHealthMax("target")
if hpMax and hpMax > 0 then targetHPPercent = hp / hpMax * 100 end
end
if targetHPPercent <= 20 and isBoss and bothDiseases then
if cd(S.DeathCoil) <= win and runicPower >= getAdaptiveResourceThreshold(40) then
return S.DeathCoil
end
if cd(S.BloodBoil) <= win and hasRunesFor("B") then
return S.BloodBoil
end
end

if not bothDiseases then
--[2026-11-16 重编号/不同rank: 裸IsSpellKnown对"角色已学的是另一个ID"会误判未学会,
-- 该分支整段失效(冰触不再补疾病). 优先走Engine名称桥, 模块缺失时回退原生API]
if ffRem <= 4 and ((Engine and Engine.isKnownSpell and Engine.isKnownSpell(S.IcyTouch)) or IsSpellKnown(S.IcyTouch)) and cd(S.IcyTouch) <= win and hasRunesFor("F") then
return S.IcyTouch
end
if bpRem <= 4 and cd(S.PlagueStrike) <= win and hasRunesFor("U") then
return S.PlagueStrike
end
end

--[2026-11-02 血DKT优先级调整: 灵界打击为核心(回血+减伤), 双疾病下优先于血液沸腾.
-- 2026-11-04 清单对齐: 恢复心脏打击, 顺位 灵打>心打>血沸; 心打/血沸同耗1血符文,
-- 心打单体仇恨伤害更优, 不额外占用凋零(FU)减伤所需符文]
if bothDiseases and ffRem >= 4 and bpRem >= 4 then
-- 灵界打击: 核心自疗(基于5秒内受伤量回血), 双疾病下优先消耗
if cd(S.DeathStrike) <= win and hasRunesFor("FU") then
return S.DeathStrike
end

--[2026-11-04 清单对齐: 心打分支1——双疾病健康时血符文优先心打(评分介于灵打与血沸之间)]
if cd(S.HeartStrike) <= win and hasRunesFor("B") then
return S.HeartStrike
end

-- 血液沸腾: 消耗血符文, 群体威胁+刷新疾病
if cd(S.BloodBoil) <= win and hasRunesFor("B") then
return S.BloodBoil
end
end

if cd(S.DeathAndDecay) <= win and hasRunesFor("FU") then
return S.DeathAndDecay
end

if dndRemain > 0 then

if dndRemain >= 2 and cd(S.DeathCoil) <= win
and ((GetShapeshiftForm() ~= 2 and runicPower >= getAdaptiveResourceThreshold(60)) or (GetShapeshiftForm() == 2 and runicPower >= getAdaptiveResourceThreshold(80)))then
return S.DeathCoil
end
end

--[2026-11-04 清单对齐: 心打分支2——泄能/凋零检查后, 血符文心打优先于兜底血沸]
if cd(S.HeartStrike) <= win and hasRunesFor("B") then
return S.HeartStrike
end

if cd(S.BloodBoil) <= win and hasRunesFor("B") then
return S.BloodBoil
end

if cd(S.Pestilence) <= win and hasRunesFor("B") then
return S.Pestilence
end

local hasHornBuff = (HGD_getBuff("player", HornOfWinterBuffID, "HELPFUL|PLAYER") or 0) > 0
if cd(S.HornOfWinter) <= win and not hasHornBuff and (ffRem > 2 or bpRem > 2) then
return S.HornOfWinter
end

return 6603
end

HuaGuDuo.APL_BloodDK = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback_BloodDK,
Name = "鲜血死亡骑士",
config = config,
Specials = {},
key = "DEATHKNIGHT:BLOOD",
debug = function() return "鲜血死亡骑士" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DEATHKNIGHT = HuaGuDuo.APLs.DEATHKNIGHT or {}
HuaGuDuo.APLs.DEATHKNIGHT.BLOOD = HuaGuDuo.APL_BloodDK
return HuaGuDuo.APL_BloodDK

