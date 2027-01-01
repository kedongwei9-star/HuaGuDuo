--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)
local Engine = HuaGuDuo.Engine

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_ProtWarrior then return HuaGuDuo.APL_ProtWarrior end

local config = {
autoBurst = true, autoShieldBlock = true, autoInterrupt = true,
--[2026-11-04 治疗坦克改造: 自保组开关+统一阈值, 默认值保持现网行为(30/20/40)]
autoLastStand = true, autoShieldWall = true, autoEnrageRegen = true,
selfSaveHealthPercent = 30,
}
local HGDParam = { config = config }
local hgd_env = { config = config }
--[2026-11-02 防战防重复推荐: 同一GCD内不重复推荐同一技能, 避免cd/power fizzle]
local pwLastAction = 0
local pwLastActionTime = 0

local BurstMacroID = 9990003
local BurstMacro = "/cqs\\n"..HuaGuDuo.Engine.getBurstDynamicPart().."/cqs"

local ActionList = {
{ 2565, "macro", "/cast 盾牌格挡", GetSpellTexture("盾牌格挡") },
{ 23922, "macro", "/cast 盾牌猛击", GetSpellTexture("盾牌猛击") },
{ 57823, "macro", "/cast 复仇", GetSpellTexture("复仇") },
{ 47498, "macro", "/cast 毁灭打击", GetSpellTexture("毁灭打击") },
--[2026-11-02 I阶段修复: 英勇打击是onSwing不占GCD, 单返回结构下毁灭打击恒就绪使英勇永不达。
-- 仿武器战-100000复合宏模式: 怒气>=阈值时GCD技能+!英勇一击同按(!防连点取消)]
{ -1023922, "macro", "/cast 盾牌猛击\n/cast !英勇打击", GetSpellTexture("盾牌猛击") },
{ -1057823, "macro", "/cast 复仇\n/cast !英勇打击", GetSpellTexture("复仇") },
{ -1047498, "macro", "/cast 毁灭打击\n/cast !英勇打击", GetSpellTexture("毁灭打击") },
{ 47520, "macro", "/cast 顺劈斩", GetSpellTexture("顺劈斩") },
{ 47502, "macro", "/cast 雷霆一击", GetSpellTexture("雷霆一击") },
{ 1160, "macro", "/cast 挫志怒吼", GetSpellTexture("挫志怒吼") },
{ 46968, "macro", "/cast 震荡波", GetSpellTexture("震荡波") },
--[2026-11-02 I阶段修复: 补命令怒吼按钮行(Callback返回47440但ActionList无此行→推荐落空空转)]
{ 47440, "macro", "/cast 命令怒吼", GetSpellTexture("命令怒吼") },
{ BurstMacroID, "macro", BurstMacro, GetSpellTexture("盾牌猛击") },
--[2026-11-01 校准: 补盾击打断(按名施放, 规避rank失配; 带[@target]条件避免被降级为按ID施放)]
{ 29704, "macro", "/cast [@target,harm,nodead] 盾击", GetSpellTexture("盾击") },
{ 47450, "macro", "/cast 英勇打击", GetSpellTexture("英勇打击") },
--[2026-11-02 防战防御CD补齐: 盾墙/破釜沉舟/狂怒回复/震荡猛击/缴械]
{ 871, "macro", "/cast 盾墙", GetSpellTexture("盾墙") },
{ 12976, "macro", "/cast 破釜沉舟", GetSpellTexture("破釜沉舟") },
{ 55694, "macro", "/cast 狂怒回复", GetSpellTexture("狂怒回复") },
{ 12809, "macro", "/cast 震荡猛击", GetSpellTexture("震荡猛击") },
{ 676, "macro", "/cast 缴械", GetSpellTexture("缴械") },
--[2026-11-04 清单对齐: 补援护按钮行(对焦点副坦单体减伤)]
{ 3411, "macro", "/cast [@focus,help,nodead] 援护", GetSpellTexture("援护") },
{ 6603, "macro", "/startattack" },
}

local function APLCallback()
local win = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
local GCD = HGD_getSpellCD(61304) or 0
local isCombat = UnitAffectingCombat("player")
local rage = UnitPower("player", 1)
local hpPct = 100
if UnitExists("target") then
local chp = UnitHealth("target")
local mhp = UnitHealthMax("target")
if mhp > 0 then hpPct = math.floor((chp / mhp) * 1000) / 10 end
end
local targetDeadTime = HGD_getTargetDeadTime() or 999
local now = GetTime()

--[2026-11-02 防战防重复推荐: 1.0s内不重复推荐上一个GCD技能(避免cd/power fizzle)]
local function recommend(baseId, retVal)
  pwLastAction = baseId
  pwLastActionTime = now
  return retVal or baseId
end
local function isDuplicate(baseId)
  return pwLastAction == baseId and (now - pwLastActionTime) < 1.0
end

--[2026-11-03 P1统一cd语义: rem<=0(已转好)返回0——GCD中仍显示下一技能, 点击最多被静默吞掉;
-- rem>0 必须 max(CD剩余, GCD) 双双进入排队窗口, 否则点击即报"技能还没准备好"]
local function cd(id)
return HGD_cdOf(id, GCD)
end
--[2026-10-14 修复rank失配: 盾牌猛击23922(rank5,max=47488)/挫志怒吼1160(rank6,max=47437)
-- 检测点改按名称(免疫rank重映射); 名称CD不走HGD_getSpellCD(Engine.getSpellCD对字符串做<=0比较会报错), 用本地cdOf]
local function cdOf(name)
local start, duration = GetSpellCooldown(name)
if not start or start == 0 then return 0 end
return math.max(0, start + duration - GetTime())
end
local function cdN(name)
return HGD_cdOfName(name, GCD)
end

local function getAOECount()

return Engine.getAOECount()
end

--[2026-11-01 装备自适应: 根据急速/装备等级动态调整阈值]
local function getAdaptiveAOEThreshold(base)
local haste = Engine.getHastePercent() or 0
local gearScore = Engine.getGearScore() or 0
local reduction = haste / 100 * 0.2
if gearScore > 250 then reduction = reduction + 0.1 end
return math.max(2, math.floor(base * (1 - reduction)))
end

local function getAdaptiveRageThreshold(base)
local gearScore = Engine.getGearScore() or 0
if gearScore > 250 then return base - 15 end
if gearScore > 225 then return base - 10 end
return base
end

--[2026-11-01 校准: 目标可打断判定(施法/引导且非免疫打断)]
local function TargetIsCasting()
local name, _, _, _, _, _, _, notInterruptible = UnitCastingInfo("target")
if name and not notInterruptible then return true end
local channelName, _, _, _, _, _, notInterruptible2 = UnitChannelInfo("target")
if channelName and not notInterruptible2 then return true end
return false
end
local aoe = getAOECount()

if not isCombat or not UnitExists("target") or not UnitCanAttack("player", "target") or UnitIsDead("target") then
pwLastAction = 0
if not isCombat and UnitExists("target") and UnitCanAttack("player", "target") then
if cd(2565) <= win then return recommend(2565) end
end
return 6603
end

if HGDParam.config.autoInterrupt and cdN("盾击") <= win and TargetIsCasting() and not isDuplicate(29704) and HGD_canAfford(29704) then return recommend(29704) end

--[2026-11-02 防战防御CD链] 破釜沉舟(+30%血上限) > 盾墙(60%减伤) > 狂怒回复(回血)
local php = UnitHealth("player")
local pmhp = UnitHealthMax("player")
local playerHpPct = pmhp > 0 and (php / pmhp * 100) or 100
--[2026-11-04 治疗坦克改造: 自保阈值统一档位, 盾墙-10/狂怒回复+10]
local selfSaveHp = HGDParam.config.selfSaveHealthPercent or 30
if HGDParam.config.autoLastStand ~= false and playerHpPct <= selfSaveHp and cd(12976) <= win and not isDuplicate(12976) then return recommend(12976) end
if HGDParam.config.autoShieldWall ~= false and playerHpPct <= (selfSaveHp - 10) and cd(871) <= win and not isDuplicate(871) then return recommend(871) end
if HGDParam.config.autoEnrageRegen ~= false and playerHpPct <= (selfSaveHp + 10) and cd(55694) <= win and (HGD_getBuff("player", 18499, "HELPFUL") or 0) > 0 and not isDuplicate(55694) then return recommend(55694) end

-- 震荡猛击: 目标施法时击晕(5s, 补控制+威胁)
if cd(12809) <= win and TargetIsCasting() and not isDuplicate(12809) and HGD_canAfford(12809) then return recommend(12809) end

-- 缴械: 近战目标可缴械时使用(减少其伤害). BOSS大多免疫, 仅对非BOSS使用
if cd(676) <= win and UnitLevel("target") > 0 and UnitLevel("target") < 80 and not isDuplicate(676) and HGD_canAfford(676) then return recommend(676) end

--[2026-11-04 清单对齐: 援护减伤, CD转好且焦点(副坦)存在时推荐, 作为对副坦单体减伤]
if cd(3411) <= win and UnitExists("focus") and not UnitIsDeadOrGhost("focus") and not isDuplicate(3411) and HGD_canAfford(3411) then return recommend(3411) end

if HGDParam.config.autoShieldBlock and aoe >= 2 and cd(2565) <= win and not isDuplicate(2565) and HGD_canAfford(2565) then
return recommend(2565)
end

if HGDParam.config.autoBurst and cd(BurstMacroID) <= win and targetDeadTime > 20 then
if HuaGuDuo.Engine.hasBurstReady({20599,20594,26297,20572,20554,33697,33702,28730},{10,13,14},{40211,40212,40093}) and not isDuplicate(BurstMacroID) then return recommend(BurstMacroID) end
end

if aoe >= getAdaptiveAOEThreshold(3) then
if cd(47502) <= win and (HGD_getDebuff("target", "雷霆一击", "HARMFUL") or 0) <= 3 and not isDuplicate(47502) and HGD_canAfford(47502) then return recommend(47502) end
if cdN("盾牌猛击") <= win and not isDuplicate(23922) and HGD_canAfford(23922) then return recommend(23922) end
if cd(57823) <= win and not isDuplicate(57823) and HGD_canAfford(57823) then return recommend(57823) end
if cd(47520) <= win and rage >= getAdaptiveRageThreshold(30) and not isDuplicate(47520) and HGD_canAfford(47520) then return recommend(47520) end
if cd(46968) <= win and not isDuplicate(46968) and HGD_canAfford(46968) then return recommend(46968) end
end

--[2026-11-02 I阶段修复: GCD技能与英勇打击复合返回(英勇onSwing不占GCD)]
local function withHS(id)
if rage >= getAdaptiveRageThreshold(30) then return -1000000 - id end
return id
end

if cdN("盾牌猛击") <= win and not isDuplicate(23922) and HGD_canAfford(23922) then return recommend(23922, withHS(23922)) end
if cd(57823) <= win and not isDuplicate(57823) and HGD_canAfford(57823) then return recommend(57823, withHS(57823)) end

--[2026-11-04 清单对齐: 单体严格序毁灭打击提至第三位(盾猛>复仇>毁灭), 命令怒吼/雷霆/挫志降级到毁灭之后]
if cd(47498) <= win and not isDuplicate(47498) and HGD_canAfford(47498) then return recommend(47498, withHS(47498)) end

--[2026-11-02 I阶段对齐参考模板: 命令怒吼(核心循环组)/雷霆/挫志(收尾填充组)
-- 纳入单体循环刷新; 原单体分支永不挂雷霆挫志且毁灭打击怒气不足时打6603空转。
-- 英勇阈值70→30对齐参考"怒气大于等于30"(12/s怒气模型下70阈值英勇仅~5次)]
if (HGD_getBuff("player", 47440, "HELPFUL") or 0) <= 3 and cd(47440) <= win and not isDuplicate(47440) and HGD_canAfford(47440) then return recommend(47440) end
if cd(47502) <= win and (HGD_getDebuff("target", "雷霆一击", "HARMFUL") or 0) <= 3 and not isDuplicate(47502) and HGD_canAfford(47502) then return recommend(47502) end
if cd(1160) <= win and (HGD_getDebuff("target", "挫志怒吼", "HARMFUL") or 0) <= 3 and not isDuplicate(1160) and HGD_canAfford(1160) then return recommend(1160) end

--[2026-11-01 装备自适应: 英勇打击怒气阈值根据装备调整]
if rage >= getAdaptiveRageThreshold(30) then return 47450 end

return 6603
end

HuaGuDuo.APL_ProtWarrior = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback,
Name = "防护战士",
config = config,
Specials = { {BurstMacroID, "爆发(饰品)", "auto"} },
}
HuaGuDuo.APL_ProtWarrior.key = "WARRIOR:PROTECTION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARRIOR = HuaGuDuo.APLs.WARRIOR or {}
HuaGuDuo.APLs.WARRIOR.PROTECTION = HuaGuDuo.APL_ProtWarrior
return HuaGuDuo.APL_ProtWarrior
