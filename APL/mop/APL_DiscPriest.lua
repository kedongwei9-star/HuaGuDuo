--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
if HuaGuDuo.APL_DiscPriest then return HuaGuDuo.APL_DiscPriest end
if Engine and Engine.enableHealWatch then Engine.enableHealWatch() end

-- 戒律牧师 (MoP 5.5.4) 治疗循环
--[2026-11-05 深度调优: 仍走 HGD_HealerCore.Build, 只调整 def 参数/规则链顺序/门控.
-- 治疗缺口优先: 痛苦压制 > 真言术:障 > 盾维持 > 疗程 > 苦修 > 治疗祷言 > 治疗术 > 快疗;
-- 无人掉血时用 惩击/神圣之火 走赎罪填充, 5层福音开大天使, 低蓝开内心专注/暗影魔.]
local S = {
  big       = 2060,    -- 治疗术(客户端按ID解析为对应治疗术)
  fast      = 2061,    -- 快速治疗
  hot       = 139,     -- 恢复
  shield    = 17,      -- 真言术：盾
  instant   = 47540,   -- 苦修
  guard     = 33206,   -- 痛苦压制(戒律专精减伤, 原误写47788守护之魂)
  mana      = 64901,   -- 希望象征
  barrier   = 62618,   -- 真言术：障
  dispel    = 528,     -- 驱散魔法
  aoe       = 596,     -- 治疗祷言
  battlerez = 2006,    -- 复活
  filler    = 585,     -- 惩击 (空闲期赎罪输出)
}

local names = {
  big = "治疗术", fast = "快速治疗", hot = "恢复", shield = "真言术：盾",
  instant = "苦修", guard = "痛苦压制", mana = "希望象征", barrier = "真言术：障",
  dispel = "驱散魔法", aoe = "治疗祷言", battlerez = "复活", filler = "惩击",
}

-- 可选/天赋技能(不进 HealerCore 规则链, 由本文件回调按"已学+已就绪+缺口"精确门控)
local OPT = {
  archangel   = 31842, -- 大天使(消耗5层福音)
  evangelism  = 81661, -- 福音 buff(叠层)
  innerFocus  = 89485, -- 内心专注(下一法术免蓝+暴击)
  holyFire    = 14914, -- 神圣之火(赎罪填充)
  shadowfiend = 34433, -- 暗影魔(回蓝)
}

local apl = HuaGuDuo.HealerCore.Build({
  key = "PRIEST:DISCIPLINE",
  name = "戒律牧师",
  spells = S,
  names = names,
  panicPct = 35,
  midPct = 75,
  guardPct = 30,
  aoeThreshold = 5,   --[2026-11-05] 群疗门控交给规则链(见下方aoe规则), 避免3人<30%时抢在真言术:障之前
  manaPct = 30,
  dispelTypes = { "Magic", "Disease" },
  chain = {
    { key = "guard",   target = "lowest", pct = 35 },
    { key = "barrier", target = "player", injured60 = 5 },
    { key = "shield",  target = "tank",   pct = 100, hotMissing = true, mana = 25 },
    { key = "hot",     target = "tank",   pct = 92,  hotMissing = true },
    { key = "hot",     target = "lowest", pct = 78,  hotMissing = true },
    { key = "instant", target = "lowest", pct = 65 },
    { key = "shield",  target = "lowest", pct = 85,  hotMissing = true },
    { key = "aoe",     target = "player", injured60 = 4, mana = 30 },
    { key = "big",     target = "lowest", pct = 70 },
    { key = "fast",    target = "lowest", pct = 90 },
  },
})

--[2026-11-05 新增动作行: 可选技能必须同时进 ActionList, 否则 Executor 无法绑定/推荐]
local U = HuaGuDuo.APLUtil
local function addRow(id, name)
  for _, row in ipairs(apl.ActionList) do
    if row[1] == id then return id end
  end
  apl.ActionList[#apl.ActionList + 1] = { id, "spell", name, GetSpellTexture and GetSpellTexture(name) }
  return id
end
local ROW_ARCH  = addRow(OPT.archangel, "大天使")
--[内心专注在部分客户端沿用旧ID14751, 两个ID都建行, 运行时只取实际已学的那个]
local ROW_IF     = addRow(OPT.innerFocus, "内心专注")
local ROW_IF_OLD = addRow(14751, "内心专注")
local ROW_HF    = addRow(OPT.holyFire, "神圣之火")
local ROW_FIEND = addRow(OPT.shadowfiend, "暗影魔")

-- 团队最低血量/受伤人数(用于判断"有没有治疗缺口", 缺口优先于赎罪填充/回蓝/爆发)
local scanUnits = { "player", "focus" }
for i = 1, 4 do scanUnits[#scanUnits + 1] = "party" .. i end
for i = 1, 25 do scanUnits[#scanUnits + 1] = "raid" .. i end
local function groupLowestPct()
  local low = 100
  for _, unit in ipairs(scanUnits) do
    if UnitExists(unit) and not UnitIsDeadOrGhost(unit) and UnitCanAssist("player", unit) then
      local p = U.hpPct(unit)
      if p < low then low = p end
    end
  end
  return low
end

local coreCallback = apl.Callback
apl.Callback = function()
  local win = U.win()
  if U.gcd() <= win then
  local casting = U.casting()
  if not casting then
    local low = groupLowestPct()
    local _, evang = U.buff(OPT.evangelism)
    evang = evang or 0

    -- 大天使: 5层福音且团队稳定时开启(不抢急救GCD), 提升赎罪输出与治疗
    if UnitAffectingCombat("player") and U.known(OPT.archangel) and U.usable(OPT.archangel)
      and U.ready(OPT.archangel) and evang >= 5 and low > 55 then
      return ROW_ARCH
    end

    -- 内心专注: 法力偏低且即将需要大疗时, 免蓝+暴击强化下一次治疗
    local ifId = U.known(OPT.innerFocus) and OPT.innerFocus or (U.known(14751) and 14751 or nil)
    if ifId and UnitAffectingCombat("player") and U.usable(ifId) and U.ready(ifId)
      and U.buff(ifId) == 0 and U.buff(14751) == 0 and U.pct(0) < 45 and low > 35 and low <= 75 then
      return ifId == 14751 and ROW_IF_OLD or ROW_IF
    end

    -- 暗影魔: 法力告急且团队暂时稳定时回蓝
    if U.known(OPT.shadowfiend) and U.usable(OPT.shadowfiend) and U.ready(OPT.shadowfiend)
      and U.pct(0) <= 35 and low > 45
      and UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDead("target") then
      return ROW_FIEND
    end

    -- 神圣之火: 无治疗缺口时的赎罪填充(优先于惩击, CD好就用)
    if UnitAffectingCombat("player") and U.known(OPT.holyFire) and U.usable(OPT.holyFire)
      and U.ready(OPT.holyFire) and low > 88
      and UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDead("target") then
      return ROW_HF
    end
  end
  end
  return coreCallback()
end

HuaGuDuo.APL_DiscPriest = apl
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PRIEST = HuaGuDuo.APLs.PRIEST or {}
HuaGuDuo.APLs.PRIEST.DISCIPLINE = apl
return apl
