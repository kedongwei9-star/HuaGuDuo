--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]
local U = HuaGuDuo.APLUtil
if HuaGuDuo.APL_BloodDK then return HuaGuDuo.APL_BloodDK end

-- 鲜血死亡骑士 (MoP 5.5.4) 坦克循环
-- 机制: 双疾病常驻 -> 死亡打击(血盾/回血) -> 心脏打击/血液沸腾填充 -> 符文打击泄符能
--       -> 吸血鬼之血/符文分流/冰封之韧/天灾契约按危险窗口分层交, 不在满血一次交完
local config = { autoBurst = true, smartAOE = true, autoDefensive = true }
local HGDParam = { config = config }

-- 阈值常量(中文注释, 便于后续调参)
local DISEASE_DUR   = 30    -- 血之疫病/冰霜疫病持续(秒)
local DISEASE_TICKS = 10    -- 疾病总跳数(3秒一跳)
local RP_KEEP_FLOOR = 30    -- 低血量时保留的符能(避免泄空后开不出符文分流)
local EXECUTE_PCT   = 35    -- 灵魂收割斩杀线

local S = {
  HeartStrike   = 55050,   -- 心脏打击
  DeathStrike   = 49998,   -- 死亡打击
  RuneStrike    = 56815,   -- 符文打击
  BloodBoil     = 48721,   -- 血液沸腾
  DeathDecay    = 43265,   -- 死亡凋零
  Outbreak      = 77575,   -- 疫病爆发
  PlagueStrike  = 45462,   -- 瘟疫打击(上血之疫病)
  IcyTouch      = 45477,   -- 冰冷触摸(上冰霜疫病)
  SoulReaper    = 114866,  -- 灵魂收割(斩杀)
  BoneShield    = 49222,   -- 骨盾
  VampiricBlood = 55233,   -- 吸血鬼之血
  DancingRune   = 49028,   -- 符文刃舞
  IceboundFort  = 48792,   -- 冰封之韧
  Ams           = 48707,   -- 反魔法护罩
  RuneTap       = 48982,   -- 符文分流
  DeathPact     = 48743,   -- 天灾契约
  EmpowerRune   = 47568,   -- 强化符文武器
  AntiMagicZone = 51052,   -- 反魔法领域
  GorefiendsGrip= 108199,  -- 血魔之握
}

local A = {
  BoneShield     = 49222,
  VampiricBlood  = 55233,
  IceboundFort   = 48792,
  BloodPlague    = 55078,
  FrostFever     = 55095,
  BloodShield    = 77535,    -- 血盾(死亡打击吸收)
  CrimsonScourge = 81141,    -- 赤色天灾(proc, 免费血液沸腾)
}

local actionList = {
  { S.HeartStrike,   "spell", "心脏打击" },
  { S.DeathStrike,   "spell", "死亡打击" },
  { S.RuneStrike,    "spell", "符文打击" },
  { S.BloodBoil,     "spell", "血液沸腾" },
  { S.DeathDecay,    "macro", "/cast [@cursor] " .. (GetSpellInfo(S.DeathDecay) or "死亡凋零") }, -- 地面指向技
  { S.Outbreak,      "spell", "疫病爆发" },
  { S.PlagueStrike,  "spell", "瘟疫打击" },
  { S.IcyTouch,      "spell", "冰冷触摸" },
  { S.SoulReaper,    "spell", "灵魂收割" },
  { S.BoneShield,    "spell", "骨盾" },
  { S.VampiricBlood, "spell", "吸血鬼之血" },
  { S.DancingRune,   "spell", "符文刃舞" },
  { S.IceboundFort,  "spell", "冰封之韧" },
  { S.Ams,           "spell", "反魔法护罩" },
  { S.RuneTap,       "spell", "符文分流" },
  { S.DeathPact,     "spell", "天灾契约" },
  { S.EmpowerRune,   "spell", "强化符文武器" },
  { S.AntiMagicZone, "spell", "反魔法领域" },
  { S.GorefiendsGrip,"spell", "血魔之握" },
  { 6603, "macro", "/startattack" },
}

local function APLCallback_BloodDK()
  -- 无目标兜底(协议: 返回 6603)
  if not U.targetValid() then return 6603 end

  local selfHp = U.hpPct("player")
  local tHp    = U.hpPct()
  local rs     = U.runes()
  local rp     = U.runicPower()
  local rpMax  = U.powerMax(6)
  local aoe    = U.aoe()                       -- 近战默认 9.9 码
  local bossFight = Engine.inBossFight and Engine.inBossFight() or false

  local bpRem = U.debuff(A.BloodPlague)
  local ffRem = U.debuff(A.FrostFever)
  local shieldRem = U.buff(A.BloodShield)

  -- 1) 危险窗口: 低血量先保命, 但按"每层只交一张"的顺序, 避免满血/轻伤一次交完
  if selfHp <= 30 then
    if U.buff(A.IceboundFort) <= 0 and U.ready(S.IceboundFort) then return S.IceboundFort end
    if U.buff(A.VampiricBlood) <= 0 and U.ready(S.VampiricBlood) then return S.VampiricBlood end
    if U.ready(S.RuneTap) and (rs.blood >= 1 or rs.death >= 1) then return S.RuneTap end
    if UnitExists("pet") and U.ready(S.DeathPact) then return S.DeathPact end
  end

  -- 2) 骨盾常驻: 断buff立刻补(骨盾层数影响符文刃舞/减伤)
  if U.buff(A.BoneShield) <= 0 and U.ready(S.BoneShield) then return S.BoneShield end

  -- 3) 双疾病: 断病立刻补; 剩余不足一跳才刷新(不提前刷、不漏刷)
  if bpRem <= 0 or ffRem <= 0 then
    if U.ready(S.Outbreak) then return S.Outbreak end
    if bpRem <= 0 and U.ready(S.PlagueStrike) then return S.PlagueStrike end
    if ffRem <= 0 and U.ready(S.IcyTouch) then return S.IcyTouch end
  elseif U.dotRefresh(bpRem, DISEASE_DUR, DISEASE_TICKS)
      or U.dotRefresh(ffRem, DISEASE_DUR, DISEASE_TICKS) then
    if U.ready(S.Outbreak) then return S.Outbreak end
    if U.dotRefresh(bpRem, DISEASE_DUR, DISEASE_TICKS) and U.ready(S.PlagueStrike) then return S.PlagueStrike end
    if U.dotRefresh(ffRem, DISEASE_DUR, DISEASE_TICKS) and U.ready(S.IcyTouch) then return S.IcyTouch end
  end

  -- 4) 中危窗口: 掉血到 60% 以下补一张主动减伤, 与 30% 档分层
  if selfHp <= 60 then
    if U.buff(A.VampiricBlood) <= 0 and U.ready(S.VampiricBlood) then return S.VampiricBlood end
    if U.buff(A.IceboundFort) <= 0 and U.ready(S.IceboundFort) then return S.IceboundFort end
    if U.ready(S.RuneTap) and (rs.blood >= 1 or rs.death >= 1) then return S.RuneTap end
  end

  -- 5) 魔法环境: 目标施法时开罩子(反魔法护罩/领域)
  if (UnitCastingInfo("target") or UnitChannelInfo("target")) then
    if U.ready(S.Ams) then return S.Ams end
    if bossFight and U.ready(S.AntiMagicZone) then return S.AntiMagicZone end
  end

  -- 6) 坦克爆发: 符文刃舞与强化符文武器对齐(符能/符文已消耗后再补, 不空转)
  if config.autoBurst and bossFight then
    if U.ready(S.DancingRune) and U.buff(A.BoneShield) > 0 then return S.DancingRune end
    if U.ready(S.EmpowerRune) and rs.total <= 2 then return S.EmpowerRune end
  end

  -- 7) 符能防溢出: 到 上限-20 即泄(符文打击=血DK唯一符能出口)
  --    低血量时保留 RP_KEEP_FLOOR 符能, 保证还能开符文分流/天灾契约
  if rp >= (rpMax - 20) and (selfHp >= 50 or rp >= rpMax or rp - RP_KEEP_FLOOR >= 30) then
    if U.ready(S.RuneStrike) then return S.RuneStrike end
  end

  -- 8) 斩杀: 灵魂收割 <35%
  if tHp < EXECUTE_PCT and U.ready(S.SoulReaper) then return S.SoulReaper end

  -- 9) 赤色天灾: 免费血液沸腾(不耗血符文, 白送)
  if U.buff(A.CrimsonScourge) > 0 and U.ready(S.BloodBoil) then return S.BloodBoil end

  -- 10) 死亡打击: 冰+邪成对就绪且(血盾薄/已掉血) -> 优先补盾, 不干等符文满
  if rs.oblitPair and U.ready(S.DeathStrike) and (selfHp <= 90 or shieldRem <= 0) then
    return S.DeathStrike
  end

  -- 11) 多目标分支: 3+ 铺死亡凋零 -> 血液沸腾; 2~3 心脏打击顺劈
  if aoe >= 3 then
    if config.smartAOE and U.ready(S.DeathDecay) and U.usable(S.DeathDecay) then return S.DeathDecay end
    if U.ready(S.BloodBoil) and (rs.blood >= 1 or rs.death >= 1) then return S.BloodBoil end
  end
  if aoe >= 2 and U.ready(S.HeartStrike) and (rs.blood >= 1 or rs.death >= 1) then
    return S.HeartStrike
  end

  -- 12) 单体填充: 心脏打击(血/死符文) > 死亡打击成对 > 血液沸腾 > 符文打击
  if U.ready(S.HeartStrike) and (rs.blood >= 1 or rs.death >= 1) then return S.HeartStrike end
  if rs.oblitPair and U.ready(S.DeathStrike) then return S.DeathStrike end
  if U.ready(S.BloodBoil) and (rs.blood >= 1 or rs.death >= 1) then return S.BloodBoil end

  -- 13) 仍溢出: 符文打击泄符能
  if rp >= 30 and U.ready(S.RuneStrike) then return S.RuneStrike end

  return 6603
end

HuaGuDuo.APL_BloodDK = {
  enabled = true,
  ActionList = actionList,
  Callback = rangeGuard(APLCallback_BloodDK),
  Name = "鲜血死亡骑士",
  config = config,
  Specials = {},
  key = "DEATHKNIGHT:BLOOD",
  debug = function()
    local rs = U.runes()
    return string.format("生命=%.0f%% 符文(血/冰/邪/死)=%d/%d/%d/%d 符能=%s 骨盾=%.0fs",
      U.hpPct("player"), rs.blood, rs.frost, rs.unholy, rs.death,
      tostring(U.runicPower()), U.buff(A.BoneShield))
  end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DEATHKNIGHT = HuaGuDuo.APLs.DEATHKNIGHT or {}
HuaGuDuo.APLs.DEATHKNIGHT.BLOOD = HuaGuDuo.APL_BloodDK
return HuaGuDuo.APL_BloodDK
