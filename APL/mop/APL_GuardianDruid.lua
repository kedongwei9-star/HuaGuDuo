--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]
local U = HuaGuDuo.APLUtil
if HuaGuDuo.APL_GuardianDruid then return HuaGuDuo.APL_GuardianDruid end

-- 守护德鲁伊 (MoP 5.5.4) 坦克循环
-- 机制: 熊形态; 裂伤/割伤叠层/痛击维持; 野蛮防御主动减伤(消耗怒气); 狂暴/生存本能/树皮术减伤; 精灵之火
local config = { autoBurst = true, smartAOE = true, autoDefensive = true }
local HGDParam = { config = config }

local S = {
  BearForm        = 5487,    -- 熊形态
  MangleBear      = 33878,   -- 裂伤(熊)
  Lacerate        = 33876,   -- 割伤(按名称兜底查询, 防客户端重编号)
  Thrash          = 77758,   -- 痛击(熊)
  SwipeBear       = 779,     -- 横扫(熊)
  Maul            = 6807,    -- 重殴
  FaerieFire      = 770,     -- 精灵之火(野性)
  FaerieFireFeral = 16857,   -- 精灵之火(野性, 破甲)
  SavageDefense   = 62606,   -- 野蛮防御
  FrenziedRegen   = 22842,   -- 狂暴回复
  Barkskin        = 22812,   -- 树皮术
  SurvivalInstincts= 61336,  -- 生存本能
  Berserk         = 50334,   -- 狂暴
  MightOfUrsoc    = 106859,  -- 乌索克之力
  StampedingRoar  = 106898,  -- 狂奔怒吼
  SkullBash       = 106839,  -- 迎头痛击(打断)
  Growl           = 6795,    -- 嘲讽
  Charge          = 16979,   -- 野性冲锋
  Rebirth         = 20484,   -- 复生
  HealingTouch    = 5185,    -- 治疗之触
  Pulverize       = 80325,   -- 粉碎(天赋)
}

local A = {
  BearForm      = 5487,
  SavageDefense = 62606,
  Barkskin      = 22812,
  SurvivalInstincts = 61336,
  Berserk       = 50334,
  MightOfUrsoc  = 106859,
  Lacerate      = 33876,
}

-- 阈值常量 (中文注释)
local LACERATE_MAX = 3   -- 割伤最多叠 3 层
local RAGE_FR      = 60  -- 狂暴回复/野蛮防御怒气门
local FRENZY_HP    = 55  -- 血量低于此值优先狂暴回复
local DANGER_HP    = 35  -- 危险窗口才交大减伤
local RAGE_MAUL    = 80  -- 怒气富余才泄重殴
local AOE_THRASH   = 3   -- 3+目标痛击+横扫
local AOE_SWIPE    = 5   -- 5+目标横扫优先
local LACERATE_DUR, LACERATE_TICKS = 15, 5 -- 割伤满持续/总跳数
local THRASH_DUR,   THRASH_TICKS   = 15, 5 -- 痛击满持续/总跳数

-- 爆发宏(守护: 狂暴, 饰品/药水由引擎动态段生成), autoBurst 控制
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
  BurstMacroBody = BurstMacroBody .. "/cast 狂暴\n"
end
BurstMacroBody = BurstMacroBody .. Engine.getBurstDynamicPart() .. "/cqs"

local actionList = {
  { 9000001,          "macro", BurstMacroBody, GetSpellTexture("狂暴") },
  { S.MangleBear,     "spell", "裂伤" },
  { S.Lacerate,       "spell", "割伤" },
  { S.Thrash,         "spell", "痛击" },
  { S.SwipeBear,      "spell", "横扫" },
  { S.Maul,           "spell", "重殴" },
  { S.FaerieFire,     "spell", "精灵之火" },
  { S.SavageDefense,  "spell", "野蛮防御" },
  { S.FrenziedRegen,  "spell", "狂暴回复" },
  { S.Barkskin,       "spell", "树皮术" },
  { S.SurvivalInstincts,"spell", "生存本能" },
  { S.Berserk,        "spell", "狂暴" },
  { S.MightOfUrsoc,   "spell", "乌索克之力" },
  { S.StampedingRoar, "spell", "狂奔怒吼" },
  { S.SkullBash,      "spell", "迎头痛击" },
  { S.Growl,          "spell", "嘲讽" },
  { S.Charge,         "spell", "野性冲锋" },
  { S.Rebirth,        "spell", "复生" },
  { S.HealingTouch,   "spell", "治疗之触" },
  { S.Pulverize,      "spell", "粉碎" },
  { S.BearForm,       "spell", "熊形态" },
  { 6603, "macro", "/startattack" },
}

local function cdReady(id)
  local d = Engine.getSpellCD(id)
  if not d then return true end
  return d <= ((Engine.getGCD and Engine.getGCD()) or 0)
end

local function buffRemain(id)
  return math.max(0, (Engine.getBuff("player", id, "HELPFUL|PLAYER") or 0))
end

local function hpPct(unit)
  return U.hpPct(unit)
end

-- 割伤状态(apl_ids.txt 核实: Lacerate=33876), 返回剩余与层数
local function lacerateState()
  local rem, stacks = U.debuff(S.Lacerate, "HARMFUL|PLAYER")
  return rem or 0, stacks or 0
end

local function APLCallback_GuardianDruid()
  if not UnitExists("target") or UnitIsDead("target") or not UnitCanAttack("player", "target") then return 6603 end

  -- 1) 熊形态维持(无目标时不空转, 有目标先补形态)
  if buffRemain(A.BearForm) <= 0 and cdReady(S.BearForm) then return S.BearForm end

  local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
  local selfHp = hpPct("player")
  local rage = U.rage()
  local aoe = U.aoe()  -- 近战默认 9.9 码
  local bossFight = Engine.inBossFight and Engine.inBossFight() or false
  local thrashRem = U.debuff(S.Thrash, "HARMFUL|PLAYER")
  local lacRem, lacStacks = lacerateState()

  -- 2) 自保: 血量<55%优先狂暴回复; 大减伤只在危险窗口逐个交, 不一次全交
  if HGDParam.config.autoDefensive then
    if selfHp <= FRENZY_HP and rage >= RAGE_FR and cdReady(S.FrenziedRegen) then return S.FrenziedRegen end
    if selfHp <= DANGER_HP then
      if rage >= RAGE_FR and buffRemain(A.SavageDefense) <= 0 and cdReady(S.SavageDefense) then return S.SavageDefense end
      if buffRemain(A.SurvivalInstincts) <= 0 and cdReady(S.SurvivalInstincts) then return S.SurvivalInstincts end
      if buffRemain(A.Barkskin) <= 0 and cdReady(S.Barkskin) then return S.Barkskin end
      if cdReady(S.MightOfUrsoc) and U.known(S.MightOfUrsoc) then return S.MightOfUrsoc end
    end
  end

  -- 3) 打断
  if UnitCastingInfo("target") and cdReady(S.SkullBash) then return S.SkullBash end

  -- 4) 丢仇恨嘲讽/冲锋保命(目标不是自己时)
  if not UnitIsUnit("targettarget", "player") then
    if Engine.isUsable(S.Growl) and cdReady(S.Growl) then return S.Growl end
    if U.known(S.Charge) and Engine.isUsable(S.Charge) and cdReady(S.Charge) then return S.Charge end
  end

  -- 5) 精灵之火破甲维持
  if (Engine.getDebuff("target", S.FaerieFire, "HARMFUL") or 0) <= 0 and cdReady(S.FaerieFire) then return S.FaerieFire end

  -- 6) 野蛮防御(怒气>=60 且未激活, 主动减伤)
  if rage >= RAGE_FR and buffRemain(A.SavageDefense) <= 0 and cdReady(S.SavageDefense) then return S.SavageDefense end

  -- 7) 爆发(狂暴)
  if HGDParam.config.autoBurst and bossFight and U.known(S.Berserk)
    and buffRemain(A.Berserk) <= 0 and cdReady(S.Berserk) then return S.Berserk end

  -- 8) 3+目标: 痛击保持 + 横扫; 5+目标横扫优先
  if HGDParam.config.smartAOE and aoe >= AOE_THRASH then
    if U.dotRefresh(thrashRem, THRASH_DUR, THRASH_TICKS, win) and cdReady(S.Thrash) then return S.Thrash end
    if aoe >= AOE_SWIPE and cdReady(S.SwipeBear) then return S.SwipeBear end
    if cdReady(S.MangleBear) then return S.MangleBear end
    if cdReady(S.SwipeBear) then return S.SwipeBear end
  end

  -- 9) 单体/2~3目标: 裂伤 > 割伤叠层 > 痛击维持 > 横扫(2+) > 割伤刷新
  if cdReady(S.MangleBear) then return S.MangleBear end
  if U.dotRefresh(thrashRem, THRASH_DUR, THRASH_TICKS, win) and cdReady(S.Thrash) then return S.Thrash end
  if lacStacks < LACERATE_MAX and cdReady(S.Lacerate) then return S.Lacerate end
  if aoe >= 2 and cdReady(S.SwipeBear) then return S.SwipeBear end
  if U.dotRefresh(lacRem, LACERATE_DUR, LACERATE_TICKS, win) and cdReady(S.Lacerate) then return S.Lacerate end

  -- 10) 重殴只在怒气富余(>=80)时泄, 避免抢走减伤怒气
  if rage >= RAGE_MAUL and cdReady(S.Maul) then return S.Maul end

  return 6603
end

HuaGuDuo.APL_GuardianDruid = {
  enabled = true,
  ActionList = actionList,
  Callback = rangeGuard(APLCallback_GuardianDruid),
  Name = "守护德鲁伊",
  config = config,
  Specials = {
    { 9000001, "爆发(狂暴)", "auto" },
  },
  key = "DRUID:GUARDIAN",
  debug = function()
    return string.format("生命=%.0f%% 怒气=%s 熊形态=%s 割伤层数=%s", hpPct("player"), tostring(U.rage()), tostring(buffRemain(A.BearForm) > 0), tostring(select(2, lacerateState())))
  end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DRUID = HuaGuDuo.APLs.DRUID or {}
HuaGuDuo.APLs.DRUID.GUARDIAN = HuaGuDuo.APL_GuardianDruid
return HuaGuDuo.APL_GuardianDruid
