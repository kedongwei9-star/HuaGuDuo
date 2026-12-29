--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
if HuaGuDuo.APL_HolyPaladin then return HuaGuDuo.APL_HolyPaladin end
if Engine and Engine.enableHealWatch then Engine.enableHealWatch() end

-- 神圣圣骑士 (MoP 5.5.4) 治疗循环
--[2026-11-05 调优: 保持 HealerCore 规则链调用方式, 只调优先级与门控:
--  道标/圣洁护盾常驻坦克 -> 圣佑术/光环掌握危险窗口 -> 神圣震击救急 ->
--  圣光普照群疗 -> 神圣之光/圣光术/圣光闪现分层填充, 并按蓝量限制大治疗.
--  注: 黎明圣光(85222)需要圣能且无CD, HealerCore 无圣能门控接口, 强行加入会
--  在 0 圣能时反复推荐导致 fizzle, 故不纳入规则链, 改由神圣震击攒能后手打.]
local S = {
  big       = 82326,   -- 神圣之光
  big2      = 635,     -- 圣光术
  fast      = 19750,   -- 圣光闪现
  instant   = 20473,   -- 神圣震击
  hot       = 53563,   -- 圣光道标
  shield    = 53601,   -- 圣洁护盾
  guard     = 633,     -- 圣疗术
  defend    = 498,     -- 圣佑术 (自身减伤)
  aura      = 31821,   -- 光环掌握 (团队魔法减伤)
  mana      = 54428,   -- 神圣恳求
  burst     = 31884,   -- 复仇之怒
  dispel    = 4987,    -- 清洁术
  aoe       = 82327,   -- 圣光普照
  battlerez = 7328,    -- 救赎
  filler    = 20271,   -- 审判 (空闲期输出)
}

local names = {
  big = "神圣之光", big2 = "圣光术", fast = "圣光闪现", instant = "神圣震击",
  hot = "圣光道标", shield = "圣洁护盾", guard = "圣疗术", defend = "圣佑术",
  aura = "光环掌握", mana = "神圣恳求", burst = "复仇之怒", dispel = "清洁术",
  aoe = "圣光普照", battlerez = "救赎", filler = "审判",
}

local apl = HuaGuDuo.HealerCore.Build({
  key = "PALADIN:HOLY",
  name = "神圣圣骑士",
  spells = S,
  names = names,
  panicPct = 30,
  midPct = 70,
  guardPct = 30,
  aoeThreshold = 3,
  manaPct = 40,       -- 神圣恳求: 蓝量 <=40% 提前回蓝
  dispelTypes = { "Magic", "Disease", "Poison" },
  chainIdle = true,
  chain = {
    -- 圣疗术: 濒死救急
    { key = "guard",   target = "lowest", pct = 25 },
    -- 圣佑术: 自身血量危险窗口
    { key = "defend",  target = "player", pct = 35 },
    -- 光环掌握: 5 人以上低于 60% 的团队魔法伤害窗口
    { key = "aura",    target = "player", injured60 = 5 },
    -- 复仇之怒: 6 人以上低于 60% 的治疗爆发
    { key = "burst",   target = "player", injured60 = 6 },
    -- 圣光道标/圣洁护盾常驻坦克(缺失才补)
    { key = "hot",     target = "tank",   pct = 100, hotMissing = true },
    { key = "shield",  target = "tank",   pct = 100, hotMissing = true },
    { key = "shield",  target = "lowest", pct = 85,  hotMissing = true },
    -- 圣光普照(4+ 人低于 60%)
    { key = "aoe",     target = "player", injured60 = 4 },
    -- 神圣震击: 单体救急(瞬发)
    { key = "instant", target = "lowest", pct = 70 },
    -- 神圣之光: 主力大治疗, 蓝量 >=30% 才用
    { key = "big",     target = "lowest", pct = 75, mana = 30 },
    -- 圣光术: 效率治疗, 蓝量 >=40% 才用
    { key = "big2",    target = "lowest", pct = 88, mana = 40 },
    -- 圣光闪现: 低蓝/快速填充(耗蓝低, 保留)
    { key = "fast",    target = "lowest", pct = 92, mana = 12 },
  },
})

HuaGuDuo.APL_HolyPaladin = apl
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PALADIN = HuaGuDuo.APLs.PALADIN or {}
HuaGuDuo.APLs.PALADIN.HOLY = apl
return apl
