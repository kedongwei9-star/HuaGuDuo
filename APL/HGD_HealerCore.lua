HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
--[M3 2026-12-29: 熊猫人分支自带的 HGD_Expansion 已被统一的 Core/Compat.lua 取代;
-- 本构建器只用到取图标/取名字两个能力, 直接映射到兼容层, 不再引入第二份跨端垫片]
local Expansion = HuaGuDuo.Expansion or (HuaGuDuo.Compat and {
  GetSpellTexture = function(q) return HuaGuDuo.Compat.SpellTexture(q) end,
  GetSpellName = function(q) return HuaGuDuo.Compat.SpellName(q) end,
} or nil)
if HuaGuDuo.HealerCore then return HuaGuDuo.HealerCore end

-- ============================================================
-- 治疗专精通用构建器: 生成"按队友宏"动作列表 + 统一治疗优先级回调
-- 设计要点:
--  1) 所有施法动作都用宏文本(/cast [@unit,help,nodead] 技能名), 施法按名字走, 不依赖精确 spellID;
--  2) 技能就绪/射程判定优先按技能名(GetSpellCooldown/IsSpellInRange), 名字跨版本稳定;
--  3) 只有指向敌人的技能才用 ID; 治疗/驱散/减伤一律宏行;
--  4) 副本/团本环境按 party/raid 单位遍历, 不做"只对木桩有效"的判定.
-- ============================================================

local HealerCore = {}

local function hpPct(unit)
  local max = UnitHealthMax(unit) or 0
  if max <= 0 then return 0 end
  return (UnitHealth(unit) or 0) / max * 100
end

local function manaPct()
  local max = UnitPowerMax("player", 0) or 0
  if max <= 0 then return 100 end
  return (UnitPower("player", 0) or 0) / max * 100
end

local function cdReady(name)
  local d = Engine.getSpellCD(name)
  if not d then return true end
  return d <= ((Engine.getGCD and Engine.getGCD()) or 0)
end

local function inRange(unit, spellName)
  if unit == "player" then return true end
  if not UnitExists(unit) or UnitIsDeadOrGhost(unit) or not UnitIsConnected(unit) then return false end
  if IsSpellInRange then
    local ok, r = pcall(IsSpellInRange, spellName, unit)
    if ok and r ~= nil then return r == 1 end
  end
  if UnitInRange then
    local ok, r = pcall(UnitInRange, unit)
    if ok and r ~= nil then return r end
  end
  return true
end

-- 找出队伍/团队里的坦克(用于"坦克优先 Hot/护盾"), 无坦克时回退焦点/当前目标/自己
local function tanksOf(units)
  local ts = {}
  if UnitGroupRolesAssigned then
    for _, u in ipairs(units) do
      if u ~= "player" and UnitExists(u) and not UnitIsDeadOrGhost(u) then
        local ok, role = pcall(UnitGroupRolesAssigned, u)
        if ok and role == "TANK" then ts[#ts + 1] = u end
      end
    end
  end
  if #ts == 0 and UnitExists("focus") and not UnitIsDeadOrGhost("focus") then ts[#ts + 1] = "focus" end
  if #ts == 0 and UnitExists("target") and UnitCanAssist("player", "target") then ts[#ts + 1] = "target" end
  if #ts == 0 then ts[#ts + 1] = "player" end
  return ts
end

-- 遍历可治疗单位(含焦点), 返回: 最低血量比例, 最低血量单位, 血量比例<阈值的受伤人数
local function scanUnits(units)
  local lowestUnit, lowestPct = nil, 200
  local injured30, injured60, injured80 = 0, 0, 0
  for _, unit in ipairs(units) do
    if UnitExists(unit) and not UnitIsDeadOrGhost(unit) and UnitIsConnected(unit)
      and UnitCanAssist("player", unit) then
      local p = hpPct(unit)
      if p < lowestPct then lowestPct = p; lowestUnit = unit end
      if p < 30 then injured30 = injured30 + 1 end
      if p < 60 then injured60 = injured60 + 1 end
      if p < 80 then injured80 = injured80 + 1 end
    end
  end
  return lowestPct, lowestUnit, injured30, injured60, injured80
end

function HealerCore.Build(def)
  local S = def.spells or {}
  local config = def.config or {}
  config.autoGuard = config.autoGuard ~= false
  config.autoDispel = config.autoDispel ~= false
  config.autoMana = config.autoMana ~= false
  config.autoBurst = config.autoBurst ~= false
  config.autoAOE = config.autoAOE ~= false

  local units = { "player", "focus" }
  for i = 1, 4 do units[#units + 1] = "party" .. i end
  local raidMax = def.raidMax or 25
  for i = 1, raidMax do units[#units + 1] = "raid" .. i end

  local base = 8380000
  local actionIds, actionList = {}, {}

  local function addMacro(spellId, spellName, unit, prefix)
    actionIds[spellId] = actionIds[spellId] or {}
    if actionIds[spellId][unit] then return actionIds[spellId][unit] end
    local id = base + #actionList + 1
    local text = "/startattack [@target,harm,nodead]\\n/cast [@" .. unit .. ",help,nodead] " .. spellName
    if prefix then text = prefix .. text end
    local icon = nil
    if Expansion and Expansion.GetSpellTexture then icon = Expansion.GetSpellTexture(spellId) end
    if not icon and Expansion and Expansion.GetSpellTexture then icon = Expansion.GetSpellTexture(spellName) end
    actionList[#actionList + 1] = { id, "macro", text, icon }
    actionIds[spellId][unit] = id
    return id
  end

  local function action(spellKey)
    local id = S[spellKey]
    return id
  end

  --[2026-11-02 调优: 冷却判定走 spellID. 之前用技能名会因 GetSpellCooldown 不认字符串
  -- 返回 0, 导致有CD的技能(审判/神圣震击/激流等)被判定"永远就绪"而疯狂队列+卡死.]
  local function readyKey(key)
    local id = S[key]
    if not id then return false end
    return cdReady(id)
  end

  --[2026-11-02 调优: 优先用客户端本地化正名, 手写中文名仅作兜底,
  -- 避免宏名与客户端不一致导致"推荐了但放不出来".]
  local function resolveName(spellKey)
    local spellId = S[spellKey]
    if not spellId then return nil end
    local name = Expansion and Expansion.GetSpellName and Expansion.GetSpellName(spellId) or nil
    if not name or name == "" then name = def.names and def.names[spellKey] or nil end
    return name
  end

  local function castOn(spellKey, unit)
    local spellId = S[spellKey]
    local name = resolveName(spellKey)
    if not spellId or not name then return nil end
    return addMacro(spellId, name, unit)
  end

  --[2026-11-02 调优: 空闲期输出填充(敌对目标宏). 手打治疗在无人掉血时不会空转,
  -- 而是打伤害(戒律靠赎罪/神圣靠惩击/奶德奶萨靠法系填充), 这里统一生成一条敌方宏.]
  local function castEnemy(spellKey, spellName)
    local spellId = S[spellKey]
    if not spellId then return nil end
    local name = spellName or resolveName(spellKey)
    if not name then return nil end
    local id = base + #actionList + 1
    local text = "/cast [@target,harm,nodead] " .. name
    local icon = nil
    if Expansion and Expansion.GetSpellTexture then icon = Expansion.GetSpellTexture(spellId) end
    actionList[#actionList + 1] = { id, "macro", text, icon }
    return id
  end

  --[2026-11-02 调优: 地面指向型群疗(如恢复萨的"治疗大雨")用 [@cursor],
  -- 否则宏只会拉起鼠标落点选择圈, 需要二次点击, 无法"一次点击即施放".]
  local function castGround(spellKey)
    local spellId = S[spellKey]
    local name = resolveName(spellKey)
    if not spellId or not name then return nil end
    local id = base + #actionList + 1
    local icon = nil
    if Expansion and Expansion.GetSpellTexture then icon = Expansion.GetSpellTexture(spellId) end
    actionList[#actionList + 1] = { id, "macro", "/cast [@cursor] " .. name, icon }
    return id
  end

  -- 预建常用宏(避免战斗中动态创建被污染): 每个治疗技能 × 每个单位
  local healerKeys = def.healerKeys or { "big", "fast", "hot", "instant", "aoe" }
  local healKeySet = {}
  local healKeyOrder = {}
  local function addHealKey(key)
    if type(key) ~= "string" or healKeySet[key] then return end
    healKeySet[key] = true
    healKeyOrder[#healKeyOrder + 1] = key
  end
  for _, key in ipairs(healerKeys) do addHealKey(key) end
  --[2026-11-02 调优: 声明式优先级链(def.chain)里出现的技能也要 × 全部单位预建,
  -- 否则链式规则指向 party/raid 单位时拿不到宏ID, 会静默跳过.]
  if def.chain then
    for _, rule in ipairs(def.chain) do addHealKey(rule.key) end
  end
  --[M3 2026-12-29 修复(已记录修正项): 原实现 for key in pairs(healKeySet) 生成宏行,
  -- 行顺序随 Lua 字符串哈希种子变化 → 每次 /reload 生成的 83800xx 宏ID 会漂移,
  -- 推荐内容相同但 ID 不同(面板图标/回放/对拍都对不上). 改为按声明顺序生成]
  for _, key in ipairs(healKeyOrder) do
    --[aoe 统一在下方单独生成一条(地面指向用 @cursor, 否则指向 player), 避免重复行]
    if S[key] and key ~= "aoe" then
      for _, unit in ipairs(units) do
        castOn(key, unit)
      end
    end
  end
  for _, key in ipairs({ "guard", "dispel", "mana", "burst", "shield", "battlerez" }) do
    if S[key] then
      castOn(key, "player")
      castOn(key, "target")
    end
  end
  local aoeID
  if S.aoe then
    if def.aoeGround then aoeID = castGround("aoe") else aoeID = castOn("aoe", "player") end
  end

  --[空闲期输出填充宏: 治疗技能预建完成后再建, 避免打乱 healerKeys 的宏ID布局]
  local fillerID = S.filler and castEnemy("filler") or nil
  local fillerName = def.names and def.names.filler or nil

  local noopID = base + 300000
  actionList[#actionList + 1] = { noopID, "macro", "/stopmacro", Expansion and Expansion.GetSpellTexture(6603) or nil }

  local function supportRelease()
    local lowestPct, lowestUnit = scanUnits(units)

    -- 1) 自身保命
    if config.autoGuard and lowestUnit and hpPct("player") <= (def.guardPct or 35) then
      for _, key in ipairs({ "guard", "shield", "burst" }) do
        if S[key] and readyKey(key) then
          local id = castOn(key, "player")
          if id then return id end
        end
      end
    end

    -- 2) 驱散(优先驱散队友身上的可驱散debuff); 有人濒死时先治疗, 不在低血量期抢GCD
    if config.autoDispel and S.dispel and (not lowestPct or lowestPct > (def.dispelPct or 60)) then
      local types = def.dispelTypes or { "Magic", "Curse", "Disease", "Poison" }
      for _, unit in ipairs(units) do
        if UnitExists(unit) and not UnitIsDeadOrGhost(unit) then
          if Engine.hasDispellableDebuff and Engine.hasDispellableDebuff(unit, types) then
            local id = castOn("dispel", unit)
            if id then return id end
          end
        end
      end
    end

    -- 3) 群体治疗(受伤人数达到阈值)
    if config.autoAOE and S.aoe and lowestUnit then
      local injured = select(3, scanUnits(units))
      if injured >= (def.aoeThreshold or 3) and aoeID then
        return aoeID
      end
    end

    -- 4) 回蓝
    if config.autoMana and S.mana and manaPct() <= (def.manaPct or 25) then
      if readyKey("mana") then
        local id = castOn("mana", "player")
        if id then return id end
      end
    end

    -- 5) 复活(脱战)
    if S.battlerez and not UnitAffectingCombat("player") then
      if readyKey("battlerez") then
        local id = castOn("battlerez", "target")
        if id then return id end
      end
    end

    return nil, lowestPct, lowestUnit
  end

  --[2026-11-02 调优: 声明式优先级链(def.chain) —— 每个专精用它表达"手打"顺序:
  --  { key=技能键, target="lowest|tank|player|focus|any", pct=目标血量上限,
  --    injured30/60/80=受伤人数下限, mana=法力下限, hotMissing=目标缺该HoT才放,
  --    needHot=需要目标已有该HoT(如迅捷治愈需回春), noHot=目标已有该HoT则跳过 }]
  local function pickTarget(rule, ctx)
    local t = rule.target or "lowest"
    if t == "player" then return "player" end
    if t == "focus" then
      if UnitExists("focus") and not UnitIsDeadOrGhost("focus") then return "focus" end
      return ctx.lowestUnit
    end
    if t == "tank" then
      local nm = def.names and def.names[rule.key] or nil
      for _, u in ipairs(ctx.tanks or {}) do
        if UnitExists(u) and not UnitIsDeadOrGhost(u) and inRange(u, nm) then return u end
      end
      return ctx.lowestUnit
    end
    if t == "any" then
      for _, u in ipairs(units) do
        if UnitExists(u) and not UnitIsDeadOrGhost(u) then
          local p = hpPct(u)
          if p > 0 and p < (rule.pct or 100) and inRange(u) then return u end
        end
      end
      return ctx.lowestUnit
    end
    return ctx.lowestUnit
  end

  local function runChain(ctx)
    local chain = def.chain
    if not chain then return nil end
    for _, rule in ipairs(chain) do
      local key = rule.key
      local sid = key and S[key]
      if sid then
        local skip = false
        if rule.injured30 and ctx.injured30 < rule.injured30 then skip = true end
        if rule.injured60 and ctx.injured60 < rule.injured60 then skip = true end
        if rule.injured80 and ctx.injured80 < rule.injured80 then skip = true end
        if rule.mana and manaPct() < rule.mana then skip = true end
        if rule.combatOnly and not UnitAffectingCombat("player") then skip = true end
        if not skip then
          local unit = pickTarget(rule, ctx)
          local nm = def.names and def.names[key] or (Expansion and Expansion.GetSpellName and Expansion.GetSpellName(sid))
          if unit and (not rule.pct or hpPct(unit) <= rule.pct) then
            local okHot = true
            if rule.hotMissing and nm then
              okHot = (Engine.getBuff(unit, nm, "HELPFUL|PLAYER") or 0) <= 0
            end
            if rule.needHot then
              okHot = okHot and (Engine.getBuff(unit, rule.needHot, "HELPFUL|PLAYER") or 0) > 0
            end
            if rule.noHot and nm then
              okHot = okHot and (Engine.getBuff(unit, nm, "HELPFUL|PLAYER") or 0) <= 0
            end
            if okHot and readyKey(key) and inRange(unit, nm) then
              local id = castOn(key, unit)
              if id then return id end
            end
          end
        end
      end
    end
    return nil
  end

  local function healRelease()
    local actionID, lowestPct, lowestUnit = supportRelease()
    if actionID then return actionID end
    local i30, i60, i80 = select(3, scanUnits(units))
    local ctx = { lowestPct = lowestPct, lowestUnit = lowestUnit, injured30 = i30 or 0,
      injured60 = i60 or 0, injured80 = i80 or 0, tanks = tanksOf(units) }
    if not lowestUnit then
      if def.chainIdle then
        local idleID = runChain(ctx)
        if idleID then return idleID end
      end
      return nil
    end
    local chainID = runChain(ctx)
    if chainID then return chainID end

    --[2026-11-02 调优: 血量高于 healPct(默认90%)时不再施放治疗, 避免"满血刷过量"——
    -- 手打治疗在无人掉血时不会持续读大治疗, 而是转输出填充.]
    if lowestPct <= (def.healPct or 90) then
      -- 血量很低: 瞬发 > 大招 > 快速
      if lowestPct <= (def.panicPct or 30) then
        for _, key in ipairs({ "instant", "big", "fast" }) do
          if S[key] and readyKey(key) and inRange(lowestUnit, def.names and def.names[key] or Expansion.GetSpellName(S[key])) then
            local id = castOn(key, lowestUnit)
            if id then return id end
          end
        end
      end

      -- 中度伤害: HoT 缺失则补 HoT, 否则常规治疗
      if lowestPct <= (def.midPct or 70) then
        if S.hot and readyKey("hot") then
          local hotName = def.names and def.names.hot or Expansion.GetSpellName(S.hot)
          if hotName and (Engine.getBuff(lowestUnit, hotName, "HELPFUL|PLAYER") or 0) <= 0 then
            local id = castOn("hot", lowestUnit)
            if id then return id end
          end
        end
        local name = def.names and def.names.big or Expansion.GetSpellName(S.big)
        if S.big and readyKey("big") and inRange(lowestUnit, name) then
          local id = castOn("big", lowestUnit)
          if id then return id end
        end
        local fname = def.names and def.names.fast or Expansion.GetSpellName(S.fast)
        if S.fast and readyKey("fast") and inRange(lowestUnit, fname) then
          local id = castOn("fast", lowestUnit)
          if id then return id end
        end
      end

      -- 低强度: 给最肉单位(坦克/焦点)补 HoT, 否则给最低血量单位
      if S.hot then
        local hotName = def.names and def.names.hot or Expansion.GetSpellName(S.hot)
        if hotName then
          local target = "focus"
          if not UnitExists("focus") then target = lowestUnit end
          if (Engine.getBuff(target, hotName, "HELPFUL|PLAYER") or 0) <= 0 and readyKey("hot") then
            local id = castOn("hot", target)
            if id then return id end
          end
        end
      end

      -- 填充: 最便宜的治疗
      if S.fast and readyKey("fast") then
        local id = castOn("fast", lowestUnit or "player")
        if id then return id end
      end
      if S.big and readyKey("big") then
        local id = castOn("big", lowestUnit or "player")
        if id then return id end
      end
    end

    --[2026-11-02 调优: 空闲期输出填充 —— 战斗中无人需要治疗时打伤害(赎罪/惩击/愤怒/闪电箭...)]
    if fillerID and UnitAffectingCombat("player") and UnitExists("target")
      and UnitCanAttack("player", "target") and not UnitIsDeadOrGhost("target")
      and readyKey("filler") and (not fillerName or inRange("target", fillerName)) then
      return fillerID
    end
    return nil
  end

  local lastActionID = noopID
  local function callback()
    local GCD = Engine.getGCD and Engine.getGCD() or 0
    local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
    if GCD <= win then
      local id = healRelease()
      --[2026-11-02 调优: 没有可执行动作时落到 noop, 不再沿用上一帧的旧推荐.
      -- 旧逻辑是"粘滞", 在有长CD的填充技(审判/神圣震击)时会把同一技能粘住整个CD, 疯狂队列→fizzle.]
      lastActionID = id or noopID
    end
    return lastActionID
  end

  local apl = {
    enabled = true,
    ActionList = actionList,
    Callback = callback,
    Name = def.name or "治疗专精",
    config = config,
    Specials = {},
    key = def.key,
    debug = function()
      local lowestPct, lowestUnit = scanUnits(units)
      return string.format("最低血量=%s(%.0f%%) 法力=%.0f%% 单位=%s",
        tostring(lowestUnit), lowestPct, manaPct(), tostring(lowestUnit))
    end,
  }
  return apl
end

HuaGuDuo.HealerCore = HealerCore
return HealerCore
