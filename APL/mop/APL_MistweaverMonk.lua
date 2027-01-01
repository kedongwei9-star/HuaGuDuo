--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
if HuaGuDuo.APL_MistweaverMonk then return HuaGuDuo.APL_MistweaverMonk end
if Engine and Engine.enableHealWatch then Engine.enableHealWatch() end

-- 织雾武僧 (MoP 5.5.4) 治疗循环
--[2026-11-02 调优: 复苏之雾铺坦克与受伤者, 氤氲之雾补重伤, 抚慰之雾/活血术填充,
-- 群体大伤用还魂术, 坦克危机用生命之茧, 法力茶回蓝.]
local S = {
  big       = 115175,  -- 抚慰之雾
  fast      = 116694,  -- 活血术
  hot       = 115151,  -- 复苏之雾
  hot2      = 124682,  -- 氤氲之雾
  guard     = 116849,  -- 生命之茧
  mana      = 115294,  -- 法力茶
  burst     = 120954,  -- 壮胆酒
  dispel    = 115450,  -- 清毒术
  aoe       = 115310,  -- 还魂术
  battlerez = 115178,  -- 重生
  tea       = 116680,  -- 雷光聚神茶(强化下一雾)
  filler    = 100780,  -- 贯拳 (空闲期输出/攒真气+法力茶)
}

local names = {
  big = "抚慰之雾", fast = "活血术", hot = "复苏之雾", hot2 = "氤氲之雾",
  guard = "生命之茧", mana = "法力茶", burst = "壮胆酒", dispel = "清毒术",
  aoe = "还魂术", battlerez = "重生", tea = "雷光聚神茶", filler = "贯拳",
}

local apl = HuaGuDuo.HealerCore.Build({
  key = "MONK:MISTWEAVER",
  name = "织雾武僧",
  spells = S,
  names = names,
  panicPct = 35,
  midPct = 70,
  guardPct = 28,
  aoeThreshold = 4,
  manaPct = 25,
  dispelTypes = { "Magic", "Disease", "Poison" },
  chainIdle = true,
  chain = {
    -- 生命之茧保坦克/最低血
    { key = "guard",   target = "lowest", pct = 25 },
    -- 雷光聚神茶: 团队 3+ 中度受伤时强化下一雾
    { key = "tea",     target = "player", injured60 = 3, combatOnly = true },
    -- 复苏之雾常驻坦克(团队受伤时铺到受伤者)
    { key = "hot",     target = "tank",   pct = 100, hotMissing = true },
    { key = "hot",     target = "any",    pct = 90, hotMissing = true, injured60 = 3 },
    { key = "hot",     target = "lowest", pct = 80, hotMissing = true },
    -- 氤氲之雾补重伤
    { key = "hot2",    target = "lowest", pct = 55, hotMissing = true },
    -- 团队 4+ 中度受伤: 还魂术(法力不足退回雾/升腾)
    { key = "aoe",     target = "player", injured60 = 4, mana = 25 },
    -- 抚慰之雾引导, 升腾之雾快速填充
    { key = "big",     target = "lowest", pct = 65 },
    { key = "fast",    target = "lowest", pct = 90, mana = 10 },
  },
})

HuaGuDuo.APL_MistweaverMonk = apl
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MONK = HuaGuDuo.APLs.MONK or {}
HuaGuDuo.APLs.MONK.MISTWEAVER = apl
return apl
