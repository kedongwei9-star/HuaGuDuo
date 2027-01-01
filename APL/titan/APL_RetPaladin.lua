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
if HuaGuDuo.APL_Ret then return HuaGuDuo.APL_Ret end

local config = {
enableDivinePrayer = true,
enableSealTwisting = true,
autoBomb = true,
alwaysWisdomJudgement = false,
}

local HGDParam = { config = config }

--[2026-11-01 P0-1 Boss 级策略表：
-- 用 ENCOUNTER_START/END 维护 CurrentEncounterID，对祈求引导/临死翅膀/圣印舞做分 BOSS 门控。
-- 仅新增数据与门控，不改动下方已验证的祈求服务端CD/保持窗/边沿计数逻辑。]
local CurrentEncounterID = 0
local noFirstPrayer = {
[791] = true, -- 娅尔罗
[724] = true, -- 卡雷苟斯
[747] = true, -- 拆解机器人
[756] = true, -- 尤格萨隆
}
local noFollowPrayer = {
[629] = true, -- 诺森德猛兽
[754] = true, -- 米米尔隆
[756] = true, -- 尤格萨隆
}
--[2026-11-01 即使目标马上死亡也执行祈求的 BOSS]
local deadPrayer = {
[727] = true, -- 艾瑞达双子
[728] = true, -- 穆鲁
[1192] = true, -- 哈尔拉兹
[748] = true, -- 钢铁议会
[749] = true, -- 科隆加恩
}
local noDeadWings = {
[629] = true, [637] = true, [789] = true, [791] = true, [724] = true,
[727] = true, [728] = true, [1192] = true, [748] = true, [749] = true,
[753] = true, [754] = true,
}
local SealTwList = {
[633] = true, [637] = true, [645] = true, [629] = true, [1191] = true,
[1193] = true, [728] = true, [729] = true, [747] = true, [750] = true,
[754] = true,
}

local SwingTimers = { player = nil }

local function getHPPercent(unit)
unit = unit or "target"
if not UnitExists(unit) then
return 100
end
local currentHP = UnitHealth(unit)
local maxHP = UnitHealthMax(unit)
if maxHP == 0 then
return 0
end
local hpPercent = (currentHP / maxHP) * 100
hpPercent = math.floor(hpPercent * 10) / 10
return math.max(0, math.min(100, hpPercent))
end

local function getManaPercent()
local mana = UnitPower("player", 0)
local maxMana = UnitPowerMax("player", 0)
return maxMana > 0 and (mana / maxMana) * 100 or 100
end

local function isTargetUndeadOrDemon()
if not UnitExists("target") then
return false
end

if UnitIsPlayer("target") then
return false
end
local creatureType = UnitCreatureType("target")
if creatureType == "Undead" or creatureType == "Demon" or
creatureType == "亡灵" or creatureType == "恶魔" then
return true
end
return false
end

local function getAOECount()

return Engine.getAOECount()
end

--[2026-11-01 装备自适应: 根据急速/装备等级动态调整阈值]
local function getAdaptiveAOEThreshold(base)
local haste = Engine.getHastePercent() or 0
local gearScore = Engine.getGearScore() or 0
local reduction = haste / 100 * 0.3
if gearScore > 250 then reduction = reduction + 0.2 end
return math.max(2, math.floor(base * (1 - reduction)))
end

local function getAdaptiveManaThreshold(base)
local gearScore = Engine.getGearScore() or 0
if gearScore > 250 then return base - 10 end
if gearScore > 225 then return base - 5 end
return base
end

local SpellId = {
SealVengeance = 31801, SealCommand = 20375, SealWisdom = 20166,
DivinePlea = 54428, JudgementLight = 20271, JudgementWisdom = 53408, HammerOfWrath = 48806,
CrusaderStrike = 35395, DivineStorm = 53385, Consecration = 48819, Exorcism = 48801,
AvengingWrath = 31884,
Salvation = 1038,
DivinePrayer = 1298728,
HolyWrath = 48817,
BurstMacroPlaceholder = 9999998, AutoAttack = 6603, ArtOfWar = 59578,
}

local AuraId = {
Justice = 1299090,
SanctifiedWrathBuff = 1298723,
BurdenOfLight = 1299086,
ArtOfWar = SpellId.ArtOfWar,
SealVengeance = SpellId.SealVengeance,
SealCommand = SpellId.SealCommand,
SealWisdom = SpellId.SealWisdom,
Piety = 1298725,
DebuffVengeance = 31803,
LightJudgementBuf = 20185,
WisdomJudgementBuf = 20186,
--[2026-11-01 P0-3 需自动取消的无效/有害外来 buff]
Tricks = 57933, -- 嫁祸诀窍
UnholyFrenzy = 49016, -- 邪恶狂热
}

local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
BurstMacroBody = BurstMacroBody .. "/cast 复仇之怒\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

--[2026-11-01 P0-3 取消无效 buff 宏：检测到嫁祸诀窍/邪恶狂热时最高优先级推荐，占位 ID 9999995]
local CancelMacroBody = "/cancelaura 嫁祸诀窍\n/cancelaura 邪恶狂热"

local ActionList = {
{ SpellId.JudgementLight, "spell", "圣光审判" },
{ SpellId.JudgementWisdom, "spell", "智慧审判" },
{ SpellId.HammerOfWrath, "spell", "愤怒之锤" },
{ SpellId.CrusaderStrike, "spell", "十字军打击" },
{ SpellId.DivineStorm, "spell", "神圣风暴" },
{ SpellId.Consecration, "spell", "奉献" },
{ SpellId.Exorcism, "spell", "驱邪术" },
{ SpellId.SealCommand, "spell", "命令圣印" },
{ SpellId.DivinePlea, "spell", "神圣恳求" },
{ SpellId.HolyWrath, "spell", "神圣愤怒" },
{ SpellId.Salvation, "spell", "拯救之手" },
{ SpellId.BurstMacroPlaceholder, "macro", BurstMacroBody, GetSpellTexture("复仇之怒") },
--[2026-11-01 P0-3 取消宏条目]
{ 9999995, "macro", CancelMacroBody, GetSpellTexture("6603") },
{ SpellId.DivinePrayer, "macro", "/cast [nochanneling] 祈求圣光", GetSpellTexture("祈求圣光") },
{ 6603, "macro", "/startattack" },
{ -112, "item", 10 },
{ -100, "macro", "/use 通用热力工程炸药\\n/use [@player] 萨隆邪铁炸弹", 133035 },
}

local faction = UnitFactionGroup("player")
if faction == "Horde" then
SpellId.SealVengeance = 348704
AuraId.SealVengeance = SpellId.SealVengeance
AuraId.DebuffVengeance = 53742
table.insert(ActionList,{SpellId.SealVengeance,"spell","腐蚀圣印"})
else
table.insert(ActionList,{SpellId.SealVengeance,"spell","复仇圣印"})
end

local function GetNextSwingTimeMS()
local last = SwingTimers.player
if not last then
return nil
end
local WeaponSpeed = UnitAttackSpeed("player")
if not WeaponSpeed or WeaponSpeed <= 0 then
return nil
end
local nextTime = last + WeaponSpeed
local remainingSec = nextTime - GetTime()
if remainingSec < 0 then
remainingSec = 0
end
return math.floor(remainingSec * 1000 + 0.5)
end

local meleeGcd = 1.5

--[2026-10-10 v2.5 祈求圣光决策尝试计数(经验库8.2-10/18/28-B): 1298728是魔改技能, CD三路读取恒为0
-- → PrayerChannelCd<=win恒真; 若不设上限, 正义层数条件满足期间每帧重推祈求, 堵死十字军/奉献/平砍.
-- 规则: 决策return祈求即+1(施放失败也计入, 绝不依赖引导成功边沿), 每场遭遇最多2次, 脱战清零;
-- 层数门控: 首次正义>=2 / 二次正义>=3. 引导保持分支不计数]
local prayerChannelCount = 0
local MAX_PRAYER_CHANNELS = 2
--[2026-10-10 v2.6 边沿触发计数: 原"每帧决策即+1"配合0.05s节流会在玩家反应前0.1s内烧光2次计数,
-- 导致祈求全场战斗被永久封锁(实测复现). 改为推荐从其他技能→祈求的边沿才计1次, 持续推荐期间不重复计]
local prayerRecommended = false
--[2026-10-10 v2.7 祈求推荐保持窗口: 正义层数在2附近抖动导致推荐一闪而过, 玩家来不及按.
-- 边沿计数的同帧锁2.5s保持窗, 期间无论层数如何波动都持续推荐祈求(重担出现/移动/引导开始则让位)]
local prayerHoldUntil = 0
--[2026-10-11 v3.0 祈求圣光服务端CD自跟踪: Titan魔改客户端GetSpellCooldown(1298728)恒返回0,
-- 但服务器实际有10s CD. 保持窗2.5s内若已施放过一次, 后续点击全部fizzle→卡死连击25+.
-- 记录上次成功施放时间, 10s内不再推荐(覆盖保持窗), 施法成功由UNIT_SPELLCAST_SUCCEEDED回调更新]
local lastPrayerCastAt = 0
local PRAYER_SERVER_CD = 10

local function APLCallback_RetPaladin()
local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
local gcdRemain = HGD_getSpellCD(61304) or 0

--[2026-11-01 P0-3 最高优先级：身上有嫁祸诀窍/邪恶狂热立即推荐取消宏，避免外来 buff 干扰循环]
if (HGD_getBuff("player", AuraId.Tricks, "HELPFUL") or 0) > 0
or (HGD_getBuff("player", AuraId.UnholyFrenzy, "HELPFUL") or 0) > 0 then
return 9999995
end

local pietyRem, pietyStacks = HGD_getBuff("player", AuraId.Piety, "HELPFUL")
pietyRem = pietyRem or 0
pietyStacks = pietyStacks or 0

if (UnitChannelInfo("player")) == "祈求圣光" then
local pleaCd = math.max(0, (HGD_getSpellCD(SpellId.DivinePlea) or 999) - gcdRemain)
local SalvationCd = math.max(0, (HGD_getSpellCD(SpellId.Salvation) or 999) - gcdRemain)
local manaPct = getManaPercent() or 100

if pleaCd <= win and manaPct < 90 then
return SpellId.DivinePlea
end
if SalvationCd <= win and pietyStacks >=3 then
return SpellId.Salvation
end
return SpellId.DivinePrayer
end

local NextSpellID = SpellId.AutoAttack

for i = 1, 1 do

local WeaponSpeed = UnitAttackSpeed("player")
if not WeaponSpeed or WeaponSpeed <= 0 then
WeaponSpeed = 4.0
end

local isTargetBoss = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
local TargetDeadTime = HGD_getTargetDeadTime()

local function getTargetDistance()
if not UnitExists("target") or not UnitCanAttack("player", "target") then
return 999
end
local maxRange = Engine.getRange("target")
return maxRange or 999
end
local targetDist = getTargetDistance()
local isMoving = GetUnitSpeed("player") > 0
local TargetOutOfMelee = targetDist > 2
local aoeCount = getAOECount() or 0
local hpPct = getHPPercent("target") or 100
local manaPct = getManaPercent() or 100

local cd = function(id)
return math.max(0, (HGD_getSpellCD(id) or 999) - gcdRemain)
end

local pleaCd = cd(SpellId.DivinePlea)
local judgeCd = cd(SpellId.JudgementWisdom)
local howCd = cd(SpellId.HammerOfWrath)
local csCd = cd(SpellId.CrusaderStrike)
local dsCd = cd(SpellId.DivineStorm)

local consCd = cd(SpellId.Consecration)
local exoCd = cd(SpellId.Exorcism)
local wingsCd = cd(SpellId.AvengingWrath)
local hwCd = cd(SpellId.HolyWrath)
local PrayerChannelCd = cd(SpellId.DivinePrayer)
local aowRem = math.max(0, (HGD_getBuff("player", AuraId.ArtOfWar, "HELPFUL|PLAYER") or 0) - gcdRemain)
local sealVenRem = math.max(0, (HGD_getBuff("player", AuraId.SealVengeance, "HELPFUL|PLAYER") or 0) - gcdRemain)
local sealCmdRem = math.max(0, (HGD_getBuff("player", AuraId.SealCommand, "HELPFUL|PLAYER") or 0) - gcdRemain)
local justiceRem, justiceSt = HGD_getBuff("player", AuraId.Justice, "HELPFUL")
justiceRem = justiceRem or 0
justiceSt = justiceSt or 0
local sanctifiedBuffRem = HGD_getBuff("player", AuraId.SanctifiedWrathBuff, "HELPFUL")
sanctifiedBuffRem = sanctifiedBuffRem or 0
local fuDanRem = HGD_getDebuff("player", AuraId.BurdenOfLight, "HARMFUL")
local targetSealRem, targetSealSt = HGD_getDebuff("target", AuraId.DebuffVengeance, "HARMFUL|PLAYER")
targetSealSt = targetSealSt or 0
targetSealRem = math.max(0, ((targetSealRem or 0)-gcdRemain))
local hasBurden = (fuDanRem or 0) > win and (fuDanRem or 0) <= 140
local ForbRem = HGD_getDebuff("player", 25771, "HARMFUL") or 0

if isTargetBoss and HGDParam.config.enableDivinePrayer and not isMoving then

--[v2.7] 保持窗优先于层数门控重判
--[v3.0] 叠加服务端CD自跟踪: 10s内已施放过则跳过保持窗(避免fizzle卡死)
if prayerHoldUntil > GetTime() and not hasBurden and (GetTime() - lastPrayerCastAt) >= PRAYER_SERVER_CD then
NextSpellID = SpellId.DivinePrayer
break
end

--[2026-11-01 P0-1 门控：deadPrayer 内 BOSS 不受 13s 存活限制；首次(计数0)查 noFirstPrayer，后续查 noFollowPrayer]
local bossPrayerAllowed = (prayerChannelCount == 0)
and (not noFirstPrayer[CurrentEncounterID])
or (prayerChannelCount > 0) and (not noFollowPrayer[CurrentEncounterID])
if PrayerChannelCd <= win and prayerChannelCount < MAX_PRAYER_CHANNELS and not hasBurden
   and (TargetDeadTime > 13 or deadPrayer[CurrentEncounterID])
   and bossPrayerAllowed
   and (GetTime() - lastPrayerCastAt) >= PRAYER_SERVER_CD then
if pietyStacks == 0 then
if justiceSt >= (prayerChannelCount == 0 and 2 or 3) then
if not prayerRecommended then
prayerChannelCount = prayerChannelCount + 1
prayerRecommended = true
prayerHoldUntil = GetTime() + 2.5
end
NextSpellID = SpellId.DivinePrayer
break
end
elseif pietyRem >= 3 then
if (justiceSt + pietyStacks) >= 5 then
if not prayerRecommended then
prayerChannelCount = prayerChannelCount + 1
prayerRecommended = true
prayerHoldUntil = GetTime() + 2.5
end
NextSpellID = SpellId.DivinePrayer
break
end
end
end

--[2026-11-01 P0-2 爆发阻断：目标正在施放 burstBlock 技能时不开翅膀/爆发]
if wingsCd <= win and ForbRem < 90 and not HuaGuDuo.IsBurstBlocked("target") then
if sanctifiedBuffRem > 0 then
NextSpellID = SpellId.BurstMacroPlaceholder
break
--[2026-11-01 P0-1 临死翅膀：目标 3~15s 内死亡且不在 noDeadWings 名单，补开翅膀]
elseif TargetDeadTime < 15 and TargetDeadTime > 3 and not noDeadWings[CurrentEncounterID] then
NextSpellID = SpellId.BurstMacroPlaceholder
break
end
end
end

if HGDParam.config.enableSealTwisting and manaPct >= 40 then
--[2026-11-01 P0-1 圣印舞白名单：仅 SealTwList 内 BOSS 或休息(测试)时按 BOSS 逻辑切，其余走单体逻辑]
if isTargetBoss and (SealTwList[CurrentEncounterID] or IsResting()) then
if aoeCount >= 3 then

if targetSealSt > 4 and targetSealRem >= 10 and sealCmdRem <= 0 then
NextSpellID = SpellId.SealCommand
break

elseif (targetSealRem <= (math.max(WeaponSpeed,gcdRemain) + win)) and sealVenRem <= 0 then
NextSpellID = SpellId.SealVengeance
break
end
else
if sealVenRem <= 0 then
NextSpellID = SpellId.SealVengeance
break
end
end
else
if aoeCount >= getAdaptiveAOEThreshold(3) and sealCmdRem <= 0 then
NextSpellID = SpellId.SealCommand
break
elseif aoeCount == 1 and sealVenRem <= 0 then
NextSpellID = SpellId.SealVengeance
break
end
end
end

if aoeCount >= getAdaptiveAOEThreshold(5) then
if dsCd <= win then
NextSpellID = SpellId.DivineStorm
break
elseif manaPct >= getAdaptiveManaThreshold(40) and consCd <= win then
NextSpellID = SpellId.Consecration
break
end
end

if hpPct < 20 and howCd <= win then
NextSpellID = SpellId.HammerOfWrath
break
end

if not isTargetBoss or hasBurden or not (pietyStacks == 0 and justiceSt < 2) then
if judgeCd <= win and TargetOutOfMelee and targetDist <= 10 then
NextSpellID = SpellId.JudgementWisdom
break
end
end

if not isTargetBoss or hasBurden or not (pietyStacks == 0 and justiceSt < 2) then
if dsCd <= win and TargetOutOfMelee and targetDist <= 7 then
NextSpellID = SpellId.DivineStorm
break
end
end

--[2026-10-08 v2.0 APL微调: 移动时不推荐读条的驱邪术, 避免卡住]
if not isTargetBoss or hasBurden or not (pietyStacks == 0 and justiceSt < 2) then
if exoCd <= win and TargetOutOfMelee and targetDist <= 30 and not isMoving then
NextSpellID = SpellId.Exorcism
break
end
end

if (manaPct < 30 or sanctifiedBuffRem > 0) and judgeCd <= win then
NextSpellID = SpellId.JudgementWisdom
break
end

local nextSwingMS = GetNextSwingTimeMS()

--[2026-11-02 H阶段] 对齐参考惩戒序(愤怒之锤>智慧审判>十字军打击>神圣风暴):
-- 原稳态序为DS>审判>CS(mock未建模审判触发的圣印/回蓝收益, 参考序为真机高手序)
if judgeCd <= win then
NextSpellID = SpellId.JudgementWisdom
break
end

if justiceSt < 5 and csCd <= win then
NextSpellID = SpellId.CrusaderStrike
break
end

if (aoeCount >= 2 or (nextSwingMS and nextSwingMS <= 1500)) and dsCd <= win then
NextSpellID = SpellId.DivineStorm
break
end

if csCd <= win then
NextSpellID = SpellId.CrusaderStrike
break
end

if dsCd <= win then
NextSpellID = SpellId.DivineStorm
break
end

if isTargetBoss and not TargetOutOfMelee then

if hasBurden and HGD_getItemCD(10) <= win then
return -112
end

if HGDParam.config.autoBomb
and ((GetItemCount(41119) > 0 and HGD_getItemCD(41119) <= 0)
or (GetItemCount(42641) > 0 and HGD_getItemCD(42641) <= 0)) then
NextSpellID = -100
break
end
end

if hasBurden then
local pleaPick

if manaPct < 40 and csCd > win and judgeCd > win and pleaCd <= win then
pleaPick = SpellId.DivinePlea

elseif manaPct < 60 and csCd > win and judgeCd > win and dsCd > win and consCd > win and pleaCd <= win then
pleaPick = SpellId.DivinePlea

elseif manaPct < 95 and csCd > win and judgeCd > win and dsCd > win and consCd > win and exoCd > win and pleaCd <= win then
pleaPick = SpellId.DivinePlea
end

if pleaPick then
NextSpellID = pleaPick
break
end
end

--[2026-10-13 Bug修复: 原targetDist<=8恒假——Engine.getRange按CheckInteractDistance分档最近档返回10(9.9码内),
-- 永不<=8导致奉献分支为死代码、惩戒骑永不推荐奉献; 修正为<=10(9.9码档, 覆盖奉献8码半径)]
local consOk = manaPct >= getAdaptiveManaThreshold(40) and consCd <= win
if consOk and targetDist <= 10 then
NextSpellID = SpellId.Consecration
break
end

--[2026-11-01 装备自适应: Art of War触发时更积极使用驱邪术]
if aowRem > 0 and exoCd <= win then
if hasBurden then
NextSpellID = SpellId.Exorcism
break
elseif isMoving and TargetOutOfMelee then
NextSpellID = SpellId.Exorcism
break
elseif csCd > (win + meleeGcd * 0.5) and judgeCd > (win + meleeGcd * 0.5) then
NextSpellID = SpellId.Exorcism
break
end
end

if isTargetUndeadOrDemon() and hwCd <= win then
NextSpellID = SpellId.HolyWrath
break
end
break
end
if not HGDParam.config.alwaysWisdomJudgement and NextSpellID == SpellId.JudgementWisdom then
local LightDur = math.max(0, (HGD_getDebuff("target", AuraId.LightJudgementBuf, "HARMFUL") or 0) - gcdRemain)
local WisdomDur = math.max(0, (HGD_getDebuff("target", AuraId.WisdomJudgementBuf, "HARMFUL") or 0) - gcdRemain)
if WisdomDur > 12 and LightDur <= 9 then
NextSpellID = SpellId.JudgementLight
end
end
prayerRecommended = (NextSpellID == SpellId.DivinePrayer)
return NextSpellID
end

local Manager = CreateFrame("Frame", "HuaGuDuo_RetPaladin_Manager", UIParent)
--[2026-10-08 v2.0 Bug修复: 恢复COMBAT_LOG_EVENT_UNFILTERED事件]
Manager:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
Manager:RegisterEvent("UNIT_ATTACK_SPEED")
Manager:RegisterEvent("PLAYER_REGEN_ENABLED")
--[2026-11-01 P0-1 注册首领战事件，维护 CurrentEncounterID]
Manager:RegisterEvent("ENCOUNTER_START")
Manager:RegisterEvent("ENCOUNTER_END")
Manager:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
Manager:SetScript("OnEvent", function(_, event, ...)
if event == "COMBAT_LOG_EVENT_UNFILTERED" then
local _, subEvent, _, srcGUID, _, _, _, _, _, _, _, spellId = CLEU()
if srcGUID == UnitGUID("player") and (subEvent == "SWING_DAMAGE" or subEvent == "SWING_MISSED") then
SwingTimers.player = GetTime()
end
elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
--[v3.0] 祈求圣光服务端CD自跟踪: 施放成功时记录时间戳
-- UNIT_SPELLCAST_SUCCEEDED 返回 (unit, spellName, rank, lineID, spellID), spellID是第5个
local spellId = select(5, ...)
if spellId == SpellId.DivinePrayer then
lastPrayerCastAt = GetTime()
end
elseif event == "UNIT_ATTACK_SPEED" then
local unit = ...
if unit == "player" then
SwingTimers.player = nil
end
--[2026-10-10 v2.5 脱战清零祈求尝试计数(每场遭遇最多2次)]
elseif event == "PLAYER_REGEN_ENABLED" then
prayerChannelCount = 0
prayerRecommended = false
prayerHoldUntil = 0
lastPrayerCastAt = 0
--[2026-11-01 P0-1 首领战开始：首参为 encounterID；结束清零]
elseif event == "ENCOUNTER_START" then
local encounterID = ...
if encounterID and encounterID > 0 then
CurrentEncounterID = encounterID
end
elseif event == "ENCOUNTER_END" then
CurrentEncounterID = 0
end
end)

HuaGuDuo.APL_Ret = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback_RetPaladin,
Name = "惩戒圣骑士",
config = config,

Specials = {
{ SpellId.BurstMacroPlaceholder, "爆发(复仇之怒)", "auto" },
},
debug = function()
local function gbf(id)
local rr, ss = HuaGuDuo.Engine.getBuff("player", id, "HELPFUL")
return (rr and math.floor(rr) or "nil") .. "/" .. tostring(ss or "nil")
end
local function gdf(id)
local rr, ss = HuaGuDuo.Engine.getDebuff("target", id, "HARMFUL")
return (rr and math.floor(rr) or "nil") .. "/" .. tostring(ss or "nil")
end
return string.format("聊息=%s 正义=%s 重担=%s 圣裁=%s 复仇圣印=%s 命令圣印=%s 目标复仇DOT=%s 目标智慧审判=%s 目标圣光审判=%s 祈求CD=%s",
gbf(1298725), gbf(1299090), gbf(1299086), gbf(1298723),
gbf(31801), gbf(20375), gdf(31803), gdf(20186), gdf(20185),
tostring(HuaGuDuo.Engine.getSpellCD(1298728)))
end,
}
HuaGuDuo.APL_Ret.key = "PALADIN:RETRIBUTION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PALADIN = HuaGuDuo.APLs.PALADIN or {}
HuaGuDuo.APLs.PALADIN.RETRIBUTION = HuaGuDuo.APL_Ret
return HuaGuDuo.APL_Ret

