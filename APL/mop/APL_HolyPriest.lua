--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
if HuaGuDuo.APL_HolyPriest then return HuaGuDuo.APL_HolyPriest end
if Engine and Engine.enableHealWatch then Engine.enableHealWatch() end

-- 神圣牧师 (MoP 5.5.4) 治疗循环
--[2026-11-05 深度调优: 仍走 HGD_HealerCore.Build, 只调整 def 参数/规则链顺序/门控.
-- 守护之魂 > 神圣赞美诗 > 愈合祷言 > 治疗之环(分散) > 恢复HoT > 治疗祷言(集中)
-- > 圣言术:静 > 圣言术:庇 > 强效治疗 > 快速治疗; 空闲期惩击填充.]
local S = {
  big       = 2060,    -- 治疗术/强效治疗(客户端按ID解析)
  fast      = 2061,    -- 快速治疗
  hot       = 139,     -- 恢复
  shield    = 33076,   -- 愈合祷言
  instant   = 88684,   -- 圣言术：静
  guard     = 47788,   -- 守护之魂
  mana      = 64901,   -- 希望象征
  hymn      = 64843,   -- 神圣赞美诗
  dispel    = 528,     -- 驱散魔法
  aoe       = 596,     -- 治疗祷言
  battlerez = 2006,    -- 复活
  filler    = 585,     -- 惩击 (空闲期输出)
  circle    = 34861,   -- 治疗之环(瞬发智能群疗, 适合分散)
  sanctuary = 88685,   -- 圣言术：庇(需脉轮:庇护)
}

local names = {
  big = "治疗术", fast = "快速治疗", hot = "恢复", shield = "愈合祷言",
  instant = "圣言术：静", guard = "守护之魂", mana = "希望象征", hymn = "神圣赞美诗",
  dispel = "驱散魔法", aoe = "治疗祷言", battlerez = "复活", filler = "惩击",
  circle = "治疗之环", sanctuary = "圣言术：庇",
}

-- 脉轮(两种形态, 二选一维持)与庇护光环名(用于圣言术:庇门控)
local CHAKRA_SANCTUARY = 81206
local CHAKRA_SERENITY  = 81208
local CHAKRA_SANCTUARY_NAME = "脉轮：庇护"
local CHAKRA_SERENITY_NAME  = "脉轮：宁静"

local apl = HuaGuDuo.HealerCore.Build({
  key = "PRIEST:HOLY",
  name = "神圣牧师",
  spells = S,
  names = names,
  panicPct = 30,
  midPct = 70,
  guardPct = 30,
  aoeThreshold = 5,   --[2026-11-05] 极重群伤才由核心群疗兜底, 常规群疗交给规则链(环/祷言)
  manaPct = 30,
  dispelTypes = { "Magic", "Disease" },
  chain = {
    { key = "guard",   target = "lowest", pct = 30 },
    { key = "hymn",    target = "player", injured60 = 5 },
    { key = "shield",  target = "tank",   pct = 100, hotMissing = true, mana = 25 },
    { key = "circle",  target = "player", injured60 = 3, mana = 25 },
    { key = "hot",     target = "tank",   pct = 95,  hotMissing = true },
    { key = "hot",     target = "lowest", pct = 78,  hotMissing = true },
    { key = "aoe",     target = "player", injured60 = 4, mana = 30 },
    { key = "instant", target = "lowest", pct = 65 },
    { key = "sanctuary", target = "player", injured60 = 5, needHot = CHAKRA_SANCTUARY_NAME, mana = 35 },
    { key = "big",     target = "lowest", pct = 75 },
    { key = "fast",    target = "lowest", pct = 90 },
  },
})

--[2026-11-05 新增动作行: 脉轮两种形态必须进 ActionList]
local U = HuaGuDuo.APLUtil
local function addRow(id, name)
  for _, row in ipairs(apl.ActionList) do
    if row[1] == id then return id end
  end
  apl.ActionList[#apl.ActionList + 1] = { id, "spell", name, GetSpellTexture and GetSpellTexture(name) }
  return id
end
local ROW_CHAKRA_S = addRow(CHAKRA_SANCTUARY, "脉轮：庇护")
local ROW_CHAKRA_N = addRow(CHAKRA_SERENITY, "脉轮：宁静")

-- 扫描团队: 最低血量 + 受伤人数(<60%) + 多目标数(30码) —— 用于分散/集中分支
local scanUnits = { "player", "focus" }
for i = 1, 4 do scanUnits[#scanUnits + 1] = "party" .. i end
for i = 1, 25 do scanUnits[#scanUnits + 1] = "raid" .. i end
local function scanGroup()
  local low, injured60 = 100, 0
  for _, unit in ipairs(scanUnits) do
    if UnitExists(unit) and not UnitIsDeadOrGhost(unit) and UnitCanAssist("player", unit) then
      local p = U.hpPct(unit)
      if p < low then low = p end
      if p < 60 then injured60 = injured60 + 1 end
    end
  end
  return low, injured60
end

local function hasChakra(id, name)
  if U.buff(id) > 0 then return true end
  if HGD_getBuff then
    local r = HGD_getBuff("player", name, "HELPFUL|PLAYER")
    if tonumber(r) and tonumber(r) > 0 then return true end
  end
  return false
end

local coreCallback = apl.Callback
apl.Callback = function()
  local win = U.win()
  if U.gcd() <= win then
    local casting = U.casting()
    if not casting and UnitAffectingCombat("player") then
      local low, injured60 = scanGroup()
      local adds = U.aoe(30)
      -- 分散(多目标)/多人受伤 -> 脉轮:庇护(+群体治疗); 集中单点 -> 脉轮:宁静(+单体治疗)
      -- 单人濒死(low很低且非群体受伤)时不切脉轮, 避免抢急救GCD
      local wantSanctuary = (adds >= 3) or (injured60 >= 4)
      local canChakra = (injured60 >= 4) or (low > 45)
      if canChakra and wantSanctuary then
        if U.known(CHAKRA_SANCTUARY) and U.usable(CHAKRA_SANCTUARY) and U.ready(CHAKRA_SANCTUARY)
          and not hasChakra(CHAKRA_SANCTUARY, CHAKRA_SANCTUARY_NAME) then
          return ROW_CHAKRA_S
        end
      elseif canChakra and U.known(CHAKRA_SERENITY) and U.usable(CHAKRA_SERENITY)
        and U.ready(CHAKRA_SERENITY) and not hasChakra(CHAKRA_SERENITY, CHAKRA_SERENITY_NAME) then
        return ROW_CHAKRA_N
      end
    end
  end
  return coreCallback()
end

HuaGuDuo.APL_HolyPriest = apl
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PRIEST = HuaGuDuo.APLs.PRIEST or {}
HuaGuDuo.APLs.PRIEST.HOLY = apl
return apl
