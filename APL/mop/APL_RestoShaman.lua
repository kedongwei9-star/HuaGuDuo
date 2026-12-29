--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
if HuaGuDuo.APL_RestoShaman then return HuaGuDuo.APL_RestoShaman end
if Engine and Engine.enableHealWatch then Engine.enableHealWatch() end

-- 恢复萨满 (MoP 5.5.4) 治疗循环
--[2026-11-05 调优: 保持 HealerCore 规则链调用方式, 只调优先级与门控:
--  大地之盾常驻坦克 -> 激流铺HoT -> 群伤治疗链/治疗大雨 -> 低血量治疗之涌/治疗波;
--  升腾/治疗之潮图腾做群体爆发, 法力之潮图腾按蓝量提前放, 灵魂链接图腾留作团队危险窗口.]
local S = {
  big       = 331,     -- 治疗波
  fast      = 8004,    -- 治疗之涌 (MoP 8004 为治疗之涌, 原注释"次级治疗波")
  hot       = 61295,   -- 激流
  hot2      = 974,     -- 大地之盾
  instant   = 1064,    -- 治疗链
  guard     = 98008,   -- 灵魂链接图腾
  mana      = 16191,   -- 法力之潮图腾
  burst     = 108280,  -- 治疗之潮图腾
  ascendance = 114049, -- 升腾(通用可施放ID, 恢复版经名称桥解析淡蓝色升腾)
  dispel    = 77130,   -- 净化灵魂
  aoe       = 73920,   -- 治疗大雨
  battlerez = 2008,    -- 先祖之魂
  filler    = 403,     -- 闪电箭 (空闲期输出)
}

local names = {
  big = "治疗波", fast = "治疗之涌", hot = "激流", hot2 = "大地之盾",
  instant = "治疗链", guard = "灵魂链接图腾", mana = "法力之潮图腾",
  burst = "治疗之潮图腾", ascendance = "升腾", dispel = "净化灵魂",
  aoe = "治疗大雨", battlerez = "先祖之魂", filler = "闪电箭",
}

local apl = HuaGuDuo.HealerCore.Build({
  key = "SHAMAN:RESTORATION",
  name = "恢复萨满",
  spells = S,
  names = names,
  panicPct = 35,
  midPct = 75,
  guardPct = 30,
  aoeThreshold = 3,
  aoeGround = true,   -- 治疗大雨为地面指向技, 用 [@cursor] 一次落点
  manaPct = 45,       -- 法力之潮图腾: 蓝量 <=45% 提前铺(不等见底)
  dispelTypes = { "Magic", "Curse" },
  chainIdle = true,
  chain = {
    -- 灵魂链接图腾: 团队有人濒死时先分摊伤害
    { key = "guard",      target = "lowest", pct = 22 },
    -- 治疗之潮图腾 + 升腾: 6 人以上低于 60% 的群体爆发窗口
    { key = "burst",      target = "player", injured60 = 6 },
    { key = "ascendance", target = "player", injured60 = 6 },
    -- 大地之盾常驻坦克(缺失才补)
    { key = "hot2",       target = "tank",   pct = 100, hotMissing = true },
    -- 激流铺 HoT(缺失才补)
    { key = "hot",        target = "lowest", pct = 65,  hotMissing = true },
    -- 治疗大雨(3+ 人低于 60%)
    { key = "aoe",        target = "player", injured60 = 3 },
    -- 治疗链(3+ 人低于 60%, 法力不足时让位给治疗之涌)
    { key = "instant",    target = "lowest", pct = 55, injured60 = 3, mana = 25 },
    -- 治疗之涌(快速单体, 低蓝仍保留)
    { key = "fast",       target = "lowest", pct = 70, mana = 15 },
    -- 治疗波(高效率单体, 蓝量 >=30% 才用, 避免低蓝期卡大治疗)
    { key = "big",        target = "lowest", pct = 90, mana = 30 },
  },
})

HuaGuDuo.APL_RestoShaman = apl
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.SHAMAN = HuaGuDuo.APLs.SHAMAN or {}
HuaGuDuo.APLs.SHAMAN.RESTORATION = apl
return apl
