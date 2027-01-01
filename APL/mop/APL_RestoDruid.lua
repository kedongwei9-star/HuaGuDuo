--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
if HuaGuDuo.APL_RestoDruid then return HuaGuDuo.APL_RestoDruid end
if Engine and Engine.enableHealWatch then Engine.enableHealWatch() end

-- 恢复德鲁伊 (MoP 5.5.4) 治疗循环
--[2026-11-02 调优: 坦克常驻生命绽放+回春, 受伤者铺回春, 迅捷治愈吃回春, 群伤用野性成长与宁静.]
local S = {
  big       = 5185,    -- 治疗之触
  fast      = 8936,    -- 愈合
  hot       = 774,     -- 回春术
  hot2      = 33763,   -- 生命绽放
  instant   = 18562,   -- 迅捷治愈
  guard     = 22812,   -- 树皮术
  mana      = 29166,   -- 激活
  burst     = 740,     -- 宁静
  dispel    = 2782,    -- 解除诅咒
  aoe       = 48438,   -- 野性成长
  battlerez = 20484,   -- 复生
  filler    = 5176,    -- 愤怒 (空闲期输出)
}

local names = {
  big = "治疗之触", fast = "愈合", hot = "回春术", hot2 = "生命绽放",
  instant = "迅捷治愈", guard = "树皮术", mana = "激活", burst = "宁静",
  dispel = "解除诅咒", aoe = "野性成长", battlerez = "复生", filler = "愤怒",
}

local apl = HuaGuDuo.HealerCore.Build({
  key = "DRUID:RESTORATION",
  name = "恢复德鲁伊",
  spells = S,
  names = names,
  panicPct = 35,
  midPct = 70,
  guardPct = 30,
  aoeThreshold = 3,
  manaPct = 25,
  dispelTypes = { "Curse", "Poison" },
  chainIdle = true,
  chain = {
    -- 自身/最低血保命: 树皮术
    { key = "guard",   target = "lowest", pct = 30 },
    -- 迅捷治愈吃回春(瞬发救急, 先于团补)
    { key = "instant", target = "lowest", pct = 60, needHot = "回春术", mana = 15 },
    -- 团本 5 人以上中度受伤: 宁静引导
    { key = "burst",   target = "player", injured60 = 5, mana = 30 },
    -- 坦克常驻生命绽放+回春
    { key = "hot2",    target = "tank",   pct = 100, hotMissing = true },
    { key = "hot",     target = "tank",   pct = 100, hotMissing = true },
    -- 3+ 人中度受伤: 野性成长(法力不足退回单体)
    { key = "aoe",     target = "player", injured60 = 3, mana = 25 },
    -- 受伤者补回春, 再愈合/治疗之触
    { key = "hot",     target = "lowest", pct = 85, hotMissing = true },
    { key = "fast",    target = "lowest", pct = 70, mana = 15 },
    { key = "big",     target = "lowest", pct = 88, mana = 10 },
  },
})

HuaGuDuo.APL_RestoDruid = apl
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DRUID = HuaGuDuo.APLs.DRUID or {}
HuaGuDuo.APLs.DRUID.RESTORATION = apl
return apl
