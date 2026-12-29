--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]
local U = HuaGuDuo.APLUtil     -- 公共判定层(HGD_APLUtil.lua, TOC 已先加载)
if HuaGuDuo.APL_ProtWarrior then return HuaGuDuo.APL_ProtWarrior end

-- 防护战士 (MoP 5.5.4) 坦克循环
-- 机制: 盾牌猛击为主, 复仇/毁灭打击填充, 盾牌格挡(2充能)/盾牌屏障主动减伤,
--       雷霆一击维持减攻速/群体仇恨, 盾墙/破釜沉舟/挫志怒吼按血量与危险窗口分层
local config = { autoBurst = true, smartAOE = true, autoDefensive = true }
local HGDParam = { config = config }

-- 阈值常量(中文注释)
local DANGER_HP     = 35   -- 危险血量(交大减伤)
local GUARD_HP      = 50   -- 生存优先线(先格挡/盾墙, 不纯输出)
local EXECUTE_PCT   = 20   -- 斩杀线
local HS_RAGE       = 90   -- 英勇打击泄怒线
local AOE_CLEAVE    = 3    -- 顺劈斩/雷霆一击群拉目标数
local SHIELD_BARRIER_RAGE = 60  -- 盾牌屏障吃满怒气的阈值

local S = {
  ShieldSlam     = 23922,   -- 盾牌猛击
  Revenge        = 57823,   -- 复仇
  Devastate      = 20243,   -- 毁灭打击
  ThunderClap    = 6343,    -- 雷霆一击
  ShieldBlock    = 2565,    -- 盾牌格挡
  ShieldBarrier  = 112048,  -- 盾牌屏障
  ShieldWall     = 871,     -- 盾墙
  LastStand      = 12975,   -- 破釜沉舟
  Demoralizing   = 1160,    -- 挫志怒吼
  Commanding     = 469,     -- 命令怒吼
  SpellReflection= 23920,   -- 法术反射
  Taunt          = 355,     -- 嘲讽
  HeroicThrow    = 57755,   -- 英勇投掷
  HeroicLeap     = 6544,    -- 英勇飞跃
  VictoryRush    = 34428,   -- 胜利冲锋
  Shockwave      = 46968,   -- 冲击波
  StormBolt      = 107570,  -- 风暴之锤
  DragonRoar     = 118000,  -- 巨龙怒吼
  Vigilance      = 50720,   -- 警戒
  BerserkerRage  = 18499,   -- 狂暴之怒
  Execute        = 5308,    -- 斩杀(<20%)
  Cleave         = 845,     -- 顺劈斩(3+目标)
  HeroicStrike   = 78,      -- 英勇打击(满怒泄怒)
}

local A = {
  ShieldBlock    = 2565,
  ShieldBarrier  = 112048,
  ShieldWall     = 871,
  LastStand      = 12975,
  Demoralizing   = 1160,
  Commanding     = 469,
  --[2026-12-30 APL审计: 雷霆一击在 MoP 施加的是"弱化打击"(Weakened Blows 115798, 物理伤害-10%),
  -- 不是挫志怒吼(1160). 原实现用 A.Demoralizing 判雷霆, 单体目标永远"没这个debuff" → 每拍重推雷霆.
  ThunderClap    = 115798,
}

local actionList = {
  { S.ShieldSlam,     "spell", "盾牌猛击" },
  { S.Revenge,        "spell", "复仇" },
  { S.Devastate,      "spell", "毁灭打击" },
  { S.ThunderClap,    "spell", "雷霆一击" },
  { S.ShieldBlock,    "spell", "盾牌格挡" },
  { S.ShieldBarrier,  "spell", "盾牌屏障" },
  { S.ShieldWall,     "spell", "盾墙" },
  { S.LastStand,      "spell", "破釜沉舟" },
  { S.Demoralizing,   "spell", "挫志怒吼" },
  { S.Commanding,     "spell", "命令怒吼" },
  { S.SpellReflection,"spell", "法术反射" },
  { S.Taunt,          "spell", "嘲讽" },
  { S.HeroicThrow,    "spell", "英勇投掷" },
  { S.HeroicLeap,     "macro", "/cast [@cursor] " .. (GetSpellInfo(S.HeroicLeap) or "英勇飞跃") }, -- 地面指向技
  { S.VictoryRush,    "spell", "胜利冲锋" },
  { S.Shockwave,      "spell", "冲击波" },
  { S.StormBolt,      "spell", "风暴之锤" },
  { S.DragonRoar,     "spell", "巨龙怒吼" },
  { S.Vigilance,      "spell", "警戒" },
  { S.BerserkerRage,  "spell", "狂暴之怒" },
  { S.Execute,        "spell", "斩杀" },
  { S.Cleave,         "spell", "顺劈斩" },
  { S.HeroicStrike,   "spell", "英勇打击" },
  { 6603, "macro", "/startattack" },
}

--[2026-11-02 调优: 盾牌格挡是2段充能, 只看CD会把"还有1层"判成不可用]
local function chargeCount(id)
  if Expansion and Expansion.GetSpellCharges then
    local cur = tonumber(Expansion.GetSpellCharges(id)) or 0
    if cur > 0 then return cur end
  end
  return (math.max(0, (Engine.getSpellCD(id) or 999) - (Engine.getGCD() or 0)) <= U.gcd()) and 1 or 0
end

local function APLCallback_ProtWarrior()
  -- 无目标兜底(协议)
  if not U.targetValid() then return 6603 end

  local selfHp = U.hpPct("player")
  local rage = U.rage()
  local aoe = U.aoe()                      -- 近战默认 9.9 码
  local bossFight = Engine.inBossFight and Engine.inBossFight() or false
  local blockBuff = U.buff(A.ShieldBlock)
  local blockCharges = chargeCount(S.ShieldBlock)

  -- 1) 危险窗口: 血量<50% 生存优先, 先格挡/盾墙/破釜/屏障, 不纯输出
  --    每个减伤都先查自身buff, 避免一次把全部减伤交完
  if selfHp <= GUARD_HP then
    if U.buff(A.ShieldWall) <= 0 and U.ready(S.ShieldWall) then return S.ShieldWall end
    if U.buff(A.LastStand) <= 0 and U.ready(S.LastStand) then return S.LastStand end
    if blockBuff <= 0 and blockCharges >= 1 then return S.ShieldBlock end
    if rage >= 20 and U.ready(S.ShieldBarrier) then return S.ShieldBarrier end
  end

  -- 1.5) 极危: 挫志怒吼(团队减伤)与盾墙兜底
  if selfHp <= DANGER_HP then
    if U.ready(S.Demoralizing) then return S.Demoralizing end
    if U.buff(A.ShieldWall) <= 0 and U.ready(S.ShieldWall) then return S.ShieldWall end
  end

  -- 2) 魔法施法反射
  if UnitCastingInfo("target") and U.ready(S.SpellReflection) then return S.SpellReflection end

  -- 3) 主动减伤: 盾牌格挡按充能使用(不叠到2层满着), 高压再补盾牌屏障
  if blockBuff <= 0 and blockCharges >= 1 and (blockCharges >= 2 or bossFight or aoe >= 2) then
    return S.ShieldBlock
  end
  if selfHp <= 70 and rage >= SHIELD_BARRIER_RAGE and U.ready(S.ShieldBarrier) then return S.ShieldBarrier end

  -- 4) 群体减伤: 挫志怒吼(BOSS战掉血时卡CD喊)
  if bossFight and selfHp <= 80 and U.ready(S.Demoralizing) then return S.Demoralizing end

  -- 5) 仇恨/拉怪: 目标不看我 -> 嘲讽; 嘲讽CD用英勇投掷补
  if not UnitIsUnit("targettarget", "player") then
    if U.ready(S.Taunt) then return S.Taunt end
    if U.ready(S.HeroicThrow) then return S.HeroicThrow end
  end

  -- 6) 盾牌猛击(最高仇恨/伤害, 卡CD)
  if U.ready(S.ShieldSlam) then return S.ShieldSlam end

  -- 7) 斩杀期(<20%): 盾猛CD中就用斩杀
  if U.hpPct() < EXECUTE_PCT and rage >= 30 and U.ready(S.Execute) then return S.Execute end

  -- 8) 复仇: 2+目标或高亮/就绪时打
  if U.ready(S.Revenge) and U.usable(S.Revenge) then return S.Revenge end

  -- 9) 雷霆一击: 维持减攻速debuff; 3+目标群体仇恨
  local tcDebuff = U.debuff(A.ThunderClap)
  if (tcDebuff <= 0 or aoe >= AOE_CLEAVE) and U.ready(S.ThunderClap) then return S.ThunderClap end

  -- 10) 多目标 3+: 冲击波(天赋) -> 顺劈斩
  if aoe >= AOE_CLEAVE then
    if U.known(S.Shockwave) and U.ready(S.Shockwave) then return S.Shockwave end
    if U.known(S.Cleave) and U.ready(S.Cleave) and U.usable(S.Cleave) then return S.Cleave end
  end

  -- 11) 坦克爆发: BOSS战巨龙怒吼(天赋)卡CD
  if config.autoBurst and bossFight and U.known(S.DragonRoar) and U.ready(S.DragonRoar) then
    return S.DragonRoar
  end

  -- 12) 盾牌屏障: 怒气>=60 泄满吸收(高压时已在上方提前用)
  if rage >= SHIELD_BARRIER_RAGE and U.ready(S.ShieldBarrier) then return S.ShieldBarrier end

  -- 13) 填充
  if U.ready(S.Devastate) then return S.Devastate end
  if rage >= 20 and U.ready(S.ShieldBarrier) then return S.ShieldBarrier end

  -- 14) 英勇打击: 满怒泄怒, 防溢出
  if rage >= HS_RAGE and U.ready(S.HeroicStrike) then return S.HeroicStrike end

  return 6603
end

HuaGuDuo.APL_ProtWarrior = {
  enabled = true,
  ActionList = actionList,
  Callback = rangeGuard(APLCallback_ProtWarrior),
  Name = "防护战士",
  config = config,
  Specials = {},
  key = "WARRIOR:PROTECTION",
  debug = function()
    return string.format("生命=%.0f%% 怒气=%s 盾挡=%.0fs 盾挡充能=%d",
      U.hpPct("player"), tostring(U.rage()), U.buff(A.ShieldBlock), chargeCount(S.ShieldBlock))
  end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARRIOR = HuaGuDuo.APLs.WARRIOR or {}
HuaGuDuo.APLs.WARRIOR.PROTECTION = HuaGuDuo.APL_ProtWarrior
return HuaGuDuo.APL_ProtWarrior
