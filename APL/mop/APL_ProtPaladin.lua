--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]
local U = HuaGuDuo.APLUtil
if HuaGuDuo.APL_ProtPaladin then return HuaGuDuo.APL_ProtPaladin end

-- 防护圣骑士 (MoP 5.5.4) 坦克循环
-- 机制: 圣能(3豆) 攒豆 -> 正义盾击(防御/泄豆); 复仇者之盾开怪; 荣耀圣令低血自愈;
--       圣洁护盾/真理圣印维持; 保护之手/牺牲之手/圣盾术/远古列王守卫按危险窗口
local config = { autoBurst = true, smartAOE = true, autoDefensive = true, autoSeal = true }
local HGDParam = { config = config }

local S = {
  ShieldRighteous = 53600,   -- 正义盾击
  AvengerShield   = 31935,   -- 复仇者之盾
  CrusaderStrike  = 35395,   -- 十字军打击
  Judgment        = 20271,   -- 审判
  HammerRighteous = 53595,   -- 正义之锤
  Consecration    = 26573,   -- 奉献
  HolyShock       = 20473,   -- 神圣震击 (防护无此技时由 isKnownSpell 过滤)
  Rebuke          = 96231,   -- 责难(打断)
  DivineProtection= 498,     -- 圣佑术
  DivineShield    = 642,     -- 圣盾术
  GuardianKings   = 86659,   -- 远古列王守卫
  LayOnHands      = 633,     -- 圣疗术
  HandProtection  = 1022,    -- 保护之手 (对焦点)
  HandSacrifice   = 6940,    -- 牺牲之手 (对焦点)
  ArdentDefender  = 31850,   -- 坚定防御者(防护天赋)
  AvengingWrath   = 31884,   -- 复仇之怒
  SealTruth       = 31801,   -- 真理圣印
  SealRighteous   = 20154,   -- 正义圣印
  SealInsight     = 20165,   -- 洞察圣印
  HammerWrath     = 24275,   -- 愤怒之锤
  HolyWrath       = 2812,    -- 神圣愤怒
  WordOfGlory     = 85673,   -- 荣耀圣令 (3豆自愈)
  SacredShield    = 53601,   -- 圣洁护盾 (自保)
}

local A = {
  SacredShield   = 53601,
  SealTruth      = 31801,
  SealRighteous  = 20154,
  SealInsight    = 20165,
  DivineProtection = 498,
  ArdentDefender = 31850,
  GuardianKings  = 86659,
  AvengingWrath  = 31884,
}

-- 阈值常量 (写死 + 注释)
local HP_SELF_HEAL   = 50   -- 低于此血量且满豆: 优先荣耀圣令自愈
local HP_EMERGENCY   = 35   -- 低于此血量: 交大减伤/圣疗
local HP_HAND_FOCUS  = 60   -- 焦点低于此血量: 交牺牲之手
local HP_PROT_FOCUS  = 30   -- 焦点低于此血量: 交保护之手
local HAMMER_AOE     = 3    -- 正义之锤/神圣愤怒/奉献 目标数下限
local EXECUTE_PCT    = 20   -- 愤怒之锤斩杀阈值
local AOE_RANGE      = 8    -- 坦克AOE统计距离(码)

local actionList = {
  { S.ShieldRighteous, "spell", "正义盾击" },
  { S.AvengerShield,   "spell", "复仇者之盾" },
  { S.CrusaderStrike,  "spell", "十字军打击" },
  { S.Judgment,        "spell", "审判" },
  { S.HammerRighteous, "spell", "正义之锤" },
  { S.Consecration,    "spell", "奉献" },
  { S.HolyShock,       "spell", "神圣震击" },
  { S.Rebuke,          "spell", "责难" },
  { S.DivineProtection,"spell", "圣佑术" },
  { S.DivineShield,    "spell", "圣盾术" },
  { S.GuardianKings,   "spell", "远古列王守卫" },
  { S.LayOnHands,      "macro", "/cast [@player] " .. (GetSpellInfo(S.LayOnHands) or "圣疗术") },
  { S.HandProtection,  "macro", "/cast [@focus,help,nodead] " .. (GetSpellInfo(S.HandProtection) or "保护之手") },
  { S.HandSacrifice,   "macro", "/cast [@focus,help,nodead] " .. (GetSpellInfo(S.HandSacrifice) or "牺牲之手") },
  { S.ArdentDefender,  "spell", "坚定防御者" },
  { S.AvengingWrath,   "spell", "复仇之怒" },
  { S.SealTruth,       "spell", "真理圣印" },
  { S.SealRighteous,   "spell", "正义圣印" },
  { S.SealInsight,     "spell", "洞察圣印" },
  { S.HammerWrath,     "spell", "愤怒之锤" },
  { S.HolyWrath,       "spell", "神圣愤怒" },
  { S.WordOfGlory,     "macro", "/cast [@player] " .. (GetSpellInfo(S.WordOfGlory) or "荣耀圣令") },
  { S.SacredShield,    "macro", "/cast [@player] " .. (GetSpellInfo(S.SacredShield) or "圣洁护盾") },
  { 6603, "macro", "/startattack" },
}

local function cdReady(id, win)
  return math.max(0, (Engine.getSpellCD(id) or 999) - (Engine.getGCD() or 0)) <= (win or 0)
end

local function buffRemain(id)
  return math.max(0, (Engine.getBuff("player", id, "HELPFUL|PLAYER") or 0))
end

local function hasAnySeal()
  return buffRemain(A.SealTruth) > 0 or buffRemain(A.SealRighteous) > 0 or buffRemain(A.SealInsight) > 0
end

local function known(id)
  return not Engine.isKnownSpell or Engine.isKnownSpell(id)
end

local function chargeReady(id, win)
  return math.max(0, (Engine.getSpellCD(id) or 999) - (Engine.getGCD() or 0)) <= win
end

local function focusHp()
  if not UnitExists("focus") or UnitIsDead("focus") then return 100 end
  return U.hpPct("focus")
end

local function APLCallback_ProtPaladin()
  if not U.targetValid() then return 6603 end

  local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
  local selfHp = U.hpPct("player")
  local holy = U.holyPower()
  local aoe = U.aoe(AOE_RANGE)
  local bossFight = Engine.inBossFight and Engine.inBossFight() or false

  -- 1) 圣印维持(防护用真理圣印)
  if HGDParam.config.autoSeal and not hasAnySeal() and cdReady(S.SealTruth, win) then return S.SealTruth end

  -- 1.5) 圣洁护盾维持(防护主力自保, 断了就补)
  if buffRemain(A.SacredShield) <= 0 and cdReady(S.SacredShield, win) then return S.SacredShield end

  -- 2) 圣能自愈: <50% 且 3 豆优先荣耀圣令(先保命再泄豆)
  if selfHp <= HP_SELF_HEAL and holy >= 3 and cdReady(S.WordOfGlory, win) then return S.WordOfGlory end

  -- 3) 危险窗口: 低血量交减伤
  if selfHp <= HP_EMERGENCY then
    if cdReady(S.LayOnHands, win) then return S.LayOnHands end
    if cdReady(S.GuardianKings, win) then return S.GuardianKings end
    if cdReady(S.ArdentDefender, win) then return S.ArdentDefender end
    if cdReady(S.DivineProtection, win) then return S.DivineProtection end
    if cdReady(S.DivineShield, win) then return S.DivineShield end
  end

  -- 4) 焦点危险: 保护之手(物理免伤) / 牺牲之手(分摊伤害)
  if UnitExists("focus") and not UnitIsDead("focus") then
    local fhp = focusHp()
    if fhp <= HP_PROT_FOCUS and cdReady(S.HandProtection, win) then return S.HandProtection end
    if fhp <= HP_HAND_FOCUS and cdReady(S.HandSacrifice, win) then return S.HandSacrifice end
  end

  -- 5) 打断
  if UnitCastingInfo("target") and cdReady(S.Rebuke, win) then return S.Rebuke end

  -- 6) 爆发(BOSS 战对齐)
  if HGDParam.config.autoBurst and bossFight and buffRemain(A.AvengingWrath) <= 0
    and cdReady(S.AvengingWrath, win) then
    return S.AvengingWrath
  end

  -- 7) 圣能满 3 豆: 血量偏低先荣耀圣令自愈, 否则正义盾击(防御+泄豆防溢出)
  if holy >= 3 then
    if selfHp <= 60 and cdReady(S.WordOfGlory, win) then return S.WordOfGlory end
    if cdReady(S.ShieldRighteous, win) then return S.ShieldRighteous end
  end

  -- 8) 复仇者之盾(开怪/打断/攒豆)
  if cdReady(S.AvengerShield, win) then return S.AvengerShield end

  -- 9) AOE 3+: 奉献/神圣愤怒/正义之锤
  if HGDParam.config.smartAOE and aoe >= HAMMER_AOE then
    if cdReady(S.Consecration, win) then return S.Consecration end
    if cdReady(S.HolyWrath, win) then return S.HolyWrath end
    if cdReady(S.HammerRighteous, win) then return S.HammerRighteous end
  end

  -- 10) 攒豆: 十字军打击 > 审判 > 神圣震击(防护无此技则跳过) > 正义之锤
  if chargeReady(S.CrusaderStrike, win) then return S.CrusaderStrike end
  if cdReady(S.Judgment, win) then return S.Judgment end
  if known(S.HolyShock) and cdReady(S.HolyShock, win) then return S.HolyShock end
  if cdReady(S.HammerRighteous, win) then return S.HammerRighteous end

  -- 11) 斩杀期愤怒之锤
  if U.hpPct("target") < EXECUTE_PCT and cdReady(S.HammerWrath, win) then return S.HammerWrath end

  -- 12) 兜底: 3 豆不浪费(上一轮可能因CD跳过), 否则奉献填充
  if holy >= 3 and cdReady(S.ShieldRighteous, win) then return S.ShieldRighteous end
  if cdReady(S.Consecration, win) then return S.Consecration end

  return 6603
end

HuaGuDuo.APL_ProtPaladin = {
  enabled = true,
  ActionList = actionList,
  Callback = rangeGuard(APLCallback_ProtPaladin),
  Name = "防护圣骑士",
  config = config,
  Specials = {},
  key = "PALADIN:PROTECTION",
  debug = function()
    return string.format("生命=%.0f%% 圣能=%s 盾击CD=%.1fs 焦点生命=%.0f%%",
      U.hpPct("player"), tostring(U.holyPower()), cdReady(S.ShieldRighteous, 0), focusHp())
  end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PALADIN = HuaGuDuo.APLs.PALADIN or {}
HuaGuDuo.APLs.PALADIN.PROTECTION = HuaGuDuo.APL_ProtPaladin
return HuaGuDuo.APL_ProtPaladin
