--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]
local Expansion = HuaGuDuo.Expansion
local U = HuaGuDuo.APLUtil
if HuaGuDuo.APL_BrewmasterMonk then return HuaGuDuo.APL_BrewmasterMonk end

-- 酒仙武僧 (MoP 5.5.4) 坦克循环
-- 机制: 醉拳(Stagger)分摊伤害, 活血酒清醉拳, 醉酿投攒真气, 猛虎之力维持, 幻灭踢/火焰之息输出
local config = { autoBurst = true, smartAOE = true, autoDefensive = true, autoPurify = true }
local HGDParam = { config = config }

local S = {
  Jab            = 100780,  -- 贯拳
  TigerPalm      = 100787,  -- 猛虎掌
  BlackoutKick   = 100784,  -- 幻灭踢
  KegSmash       = 121253,  -- 醉酿投
  BreathOfFire   = 115181,  -- 火焰之息
  PurifyingBrew  = 119582,  -- 活血酒
  ElusiveBrew    = 115308,  -- 迷踪酒
  FortifyingBrew = 115203,  -- 壮胆酒
  Guard          = 115295,  -- 护佑(吸收盾)
  ExpelHarm      = 115072,  -- 移花接木
  Roll           = 109132,  -- 翻滚
  BlackOxStatue  = 115315,  -- 玄牛雕像
  Provoke        = 116189,  -- 嚎镇(嘲讽)
  SpearHand      = 116705,  -- 探云鞭(打断)
  DampenHarm     = 122278,  -- 散魔功
  DiffuseMagic   = 122783,  -- 散魔功(法术减伤)
  Detox          = 115450,  -- 祛毒
  CracklingJade  = 117952,  -- 碎玉闪电
  ChiWave        = 115098,  -- 真气波
  ChiBurst       = 123986,  -- 真气爆裂
  SpinningCraneKick = 101546, -- 神鹤引项踢(AOE)
}

local A = {
  TigerPower = 125359,
  Shuffle    = 115307,
  ElusiveBrew= 115308,
  FortifyingBrew = 115203,
}

-- 阈值常量 (中文注释)
local GUARD_HP       = 50  -- 血量低于此值优先护佑/活血酒
local EXPELL_HP      = 65  -- 移花接木自愈血量
local CHI_KICK       = 2   -- 幻灭踢/火焰之息/神鹤引项踢真气门
local CHI_JAB        = 2   -- 真气低于此值用贯拳产气
local CHI_TIGER      = 1   -- 猛虎掌真气门
local ENERGY_JAB     = 40  -- 贯拳能量门
local ENERGY_CAP     = 80  -- 高能量用碎玉闪电泄能
local ELUSIVE_STACKS = 6   -- 迷踪酒层数门
local ELUSIVE_HP     = 70  -- 迷踪酒危险血量门(或层数>=10直接开)
local AOE_BOF        = 3   -- 3+目标火焰之息
local AOE_SCK        = 3   -- 3+目标神鹤引项踢

-- 爆发宏(酒仙: 壮胆酒, 饰品/药水由引擎动态段生成), autoBurst 控制
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
  BurstMacroBody = BurstMacroBody .. "/cast 壮胆酒\n"
end
BurstMacroBody = BurstMacroBody .. Engine.getBurstDynamicPart() .. "/cqs"

local actionList = {
  { 9000001,          "macro", BurstMacroBody, GetSpellTexture("壮胆酒") },
  { S.Jab,            "spell", "贯拳" },
  { S.TigerPalm,      "spell", "猛虎掌" },
  { S.BlackoutKick,   "spell", "幻灭踢" },
  { S.KegSmash,       "spell", "醉酿投" },
  { S.BreathOfFire,   "spell", "火焰之息" },
  { S.PurifyingBrew,  "spell", "活血酒" },
  { S.ElusiveBrew,    "spell", "迷踪酒" },
  { S.FortifyingBrew, "spell", "壮胆酒" },
  { S.Guard,          "spell", "护佑" },
  { S.ExpelHarm,      "spell", "移花接木" },
  { S.Roll,           "spell", "翻滚" },
  { S.BlackOxStatue,  "spell", "玄牛雕像" },
  { S.Provoke,        "spell", "嚎镇" },
  { S.SpearHand,      "spell", "探云鞭" },
  { S.DampenHarm,     "spell", "散魔功" },
  { S.DiffuseMagic,   "spell", "散魔功" },
  { S.Detox,          "spell", "祛毒" },
  { S.CracklingJade,  "spell", "碎玉闪电" },
  { S.ChiWave,        "spell", "真气波" },
  { S.ChiBurst,       "spell", "真气爆裂" },
  { S.SpinningCraneKick, "spell", "神鹤引项踢" },
  { 6603, "macro", "/startattack" },
}

local function cdReady(id)
  local d = Engine.getSpellCD(id)
  if not d then return true end
  return d <= ((Engine.getGCD and Engine.getGCD()) or 0)
end

local function buffRemain(id, filter)
  return math.max(0, (Engine.getBuff("player", id, filter or "HELPFUL|PLAYER") or 0))
end

local function buffStacks(id)
  local _, n = Engine.getBuff("player", id, "HELPFUL|PLAYER")
  return tonumber(n) or 0
end

-- 醉拳debuff判定: 名称含"醉拳"(轻度/中度/重度), 走适配层光环列表, 不依赖固定spellID
-- 手打不会用活血酒清"轻度"醉拳(浪费酒), 只在重度/残血+中度时清.
local function staggerLevel()
  if not (Expansion and Expansion.GetAuraList) then return nil end
  local list = Expansion.GetAuraList("player", true)
  if type(list) ~= "table" then return nil end
  for _, r in ipairs(list) do
    local n = r.name
    if type(n) == "string" and string.find(n, "醉拳", 1, true) then
      if string.find(n, "重度", 1, true) or string.find(n, "Heavy", 1, true) then return "heavy" end
      if string.find(n, "中度", 1, true) or string.find(n, "Moderate", 1, true) then return "moderate" end
      return "light"
    end
  end
  return nil
end

local function APLCallback_BrewmasterMonk()
  if not UnitExists("target") or UnitIsDead("target") or not UnitCanAttack("player", "target") then return 6603 end

  local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
  local selfHp = U.hpPct("player")
  local energy = U.energy()
  local chi = U.chi()
  local aoe = U.aoe()
  local stagger = staggerLevel()

  -- 1) 血量<50%: 优先护佑/活血酒, 不继续纯输出; 减伤逐个交
  if selfHp <= GUARD_HP then
    if U.known(S.Guard) and cdReady(S.Guard) then return S.Guard end
    if chi >= 1 and cdReady(S.PurifyingBrew) and (stagger == "heavy" or stagger == "moderate") then return S.PurifyingBrew end
    if buffRemain(A.FortifyingBrew) <= 0 and cdReady(S.FortifyingBrew) then return S.FortifyingBrew end
    if cdReady(S.DampenHarm) then return S.DampenHarm end
    if cdReady(S.DiffuseMagic) then return S.DiffuseMagic end
  end

  -- 2) 活血酒清醉拳: 重度立刻清; 中度仅50%血以下清; 轻度不清
  if HGDParam.config.autoPurify and cdReady(S.PurifyingBrew) then
    if stagger == "heavy" then return S.PurifyingBrew end
    if stagger == "moderate" and selfHp <= GUARD_HP and chi >= 1 then return S.PurifyingBrew end
  end

  -- 3) 移花接木自愈(中低血量)
  if selfHp <= EXPELL_HP and cdReady(S.ExpelHarm) and U.usable(S.ExpelHarm) then return S.ExpelHarm end

  -- 4) 丢目标嘲讽
  if not UnitIsUnit("targettarget", "player") and cdReady(S.Provoke) then return S.Provoke end

  -- 5) 打断
  if UnitCastingInfo("target") and cdReady(S.SpearHand) then return S.SpearHand end

  -- 6) 猛虎之力维持(猛虎掌, 1真气)
  if buffRemain(A.TigerPower) <= 3 and chi >= CHI_TIGER and cdReady(S.TigerPalm) then return S.TigerPalm end

  -- 7) 醉酿投(核心攒真气+AOE)
  if cdReady(S.KegSmash) then return S.KegSmash end

  -- 8) 迷踪酒(层数>=6, 危险窗口或层数>=10)
  local elusiveStacks = buffStacks(A.ElusiveBrew)
  if elusiveStacks >= ELUSIVE_STACKS and (selfHp <= ELUSIVE_HP or elusiveStacks >= 10)
    and buffRemain(A.ElusiveBrew) <= 0 and cdReady(S.ElusiveBrew) then return S.ElusiveBrew end

  -- 9) 幻灭踢(真气>=2, 维持Shuffle)
  if chi >= CHI_KICK and buffRemain(A.Shuffle) <= 3 and cdReady(S.BlackoutKick) then return S.BlackoutKick end

  -- 10) AOE(3+): 火焰之息 + 神鹤引项踢
  if HGDParam.config.smartAOE and aoe >= AOE_BOF and chi >= CHI_KICK then
    if cdReady(S.BreathOfFire) then return S.BreathOfFire end
    if cdReady(S.SpinningCraneKick) and U.usable(S.SpinningCraneKick) then return S.SpinningCraneKick end
  end

  -- 11) 幻灭踢泄真气(真气>=2)
  if chi >= CHI_KICK and cdReady(S.BlackoutKick) then return S.BlackoutKick end

  -- 12) 真气波/真气爆裂(天赋)
  if U.known(S.ChiWave) and cdReady(S.ChiWave) and U.usable(S.ChiWave) then return S.ChiWave end
  if aoe >= 3 and U.known(S.ChiBurst) and cdReady(S.ChiBurst) and U.usable(S.ChiBurst) then return S.ChiBurst end

  -- 13) 低真气/高能量 -> 贯拳产真气
  if chi < CHI_JAB and energy >= ENERGY_JAB and cdReady(S.Jab) and U.usable(S.Jab) then return S.Jab end

  -- 14) 移花接木(自疗/产真气)
  if selfHp <= 80 and cdReady(S.ExpelHarm) and U.usable(S.ExpelHarm) then return S.ExpelHarm end

  -- 15) 兜底: 碎玉闪电泄能
  if energy >= ENERGY_CAP and cdReady(S.CracklingJade) then return S.CracklingJade end

  return 6603
end

HuaGuDuo.APL_BrewmasterMonk = {
  enabled = true,
  ActionList = actionList,
  Callback = rangeGuard(APLCallback_BrewmasterMonk),
  Name = "酒仙武僧",
  config = config,
  Specials = {
    { 9000001, "爆发(壮胆酒)", "auto" },
  },
  key = "MONK:BREWMASTER",
  debug = function()
    return string.format("生命=%.0f%% 能量=%s 真气=%s 醉拳=%s 猛虎之力=%.0fs",
      U.hpPct("player"), tostring(U.energy()), tostring(U.chi()),
      tostring(staggerLevel()), buffRemain(A.TigerPower))
  end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MONK = HuaGuDuo.APLs.MONK or {}
HuaGuDuo.APLs.MONK.BREWMASTER = HuaGuDuo.APL_BrewmasterMonk
return HuaGuDuo.APL_BrewmasterMonk
