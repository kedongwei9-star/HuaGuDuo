--[2026-11-01 机制层：BOSS 机制覆盖循环判定（只读，不施放）
-- P0 stop    ：目标不存在合法输出窗口 → 熄灭推荐
-- P1 suppress：窗口内特定动作被无效化 → 熄灭该次推荐（默认按 burstBlock 数据抑制爆发类动作）
-- 判定源（无状态、天然可逆）：
--   ① 首领正在施放/引导该技能（UnitCastingInfo / UnitChannelInfo 命中）
--   ② 玩家身上存在该技能光环（增益或减益均查）
-- 约束：pcall 静默降级；判定出错一律返回 nil，绝不打断原 APL。
-- 配置：HuaGuDuoDB.config.bossMechanism = false 可全局关闭（默认开启）。
HuaGuDuo = HuaGuDuo or {}
local H = HuaGuDuo

local M = H.Mechanism or {}
H.Mechanism = M

-- 停手唯一标记：Executor 用恒等比较。不能用 0/false（会与"无推荐/未命中"混淆）
M.STOP = M.STOP or setmetatable({}, {
  __tostring = function() return "MECH_STOP" end,
})

local CACHE_TTL = 0.2
local cacheTime = -1
local cacheStop = false
local cacheSpell = nil
local cacheKind = nil
local cacheKey = nil
local lastHitKey = nil

--[调试统计(/hgd mech): 命中次数与最近一次命中, 仅用于诊断, 不参与判定]
M.stats = M.stats or { stop = 0, suppress = 0 }
M.lastHit = nil

local function isEnabled()
  local db = HuaGuDuoDB
  local cfg = db and db.config
  -- 默认开启；显式置 false 才关闭
  return not (cfg and cfg.bossMechanism == false)
end

-- 玩家身上是否存在该技能光环（BOSS 高危光环对玩家多数是 debuff，故两种 filter 都查）
local function playerHasAura(spellID)
  local ok, remain = pcall(HGD_getBuff, "player", spellID, "HARMFUL")
  if ok and remain and remain > 0 then return true end
  ok, remain = pcall(HGD_getBuff, "player", spellID, "HELPFUL")
  return ok and remain and remain > 0
end

-- 首领是否正在施放/引导该技能
--[M4 兼容层收敛: 取位差异(读条第9位 / 引导第8位)只在 Core/Compat 处理, 这里用归一后的第2位 spellID]
local function targetCasting(spellID)
  if not spellID then return false end
  local Compat = H.Compat
  if not Compat then return false end
  local ok, _, castID = pcall(Compat.CastInfo, "target")
  if ok and castID == spellID then return true end
  ok, _, castID = pcall(Compat.ChannelInfo, "target")
  if ok and castID == spellID then return true end
  return false
end

--- 机制窗口是否正在生效：返回来源("aura"/"cast")，未生效返回 nil
local function windowActive(ab)
  local detectID = ab.detectSpellID or ab.spellID
  if detectID and playerHasAura(detectID) then return "aura" end
  if ab.spellID and targetCasting(ab.spellID) then return "cast" end
  return nil
end

--- 爆发类动作判定（P1 抑制目标）
-- 依据：APL.Specials 中标签含"爆发"的动作；以及各专精爆发宏 ID 段(9990000~9990009)
local function isBurstAction(APL, result)
  if not result then return false end
  local sp = APL and APL.Specials
  if type(sp) == "table" then
    for _, row in ipairs(sp) do
      if type(row) == "table" and row[1] == result then
        local label = row[2]
        if type(label) == "string" and label:find("爆发", 1, true) then return true end
      end
    end
  end
  return result >= 9990000 and result <= 9990009
end

--- 抑制规格匹配：spec 为 "burst" 或技能ID列表
local function matchSuppress(spec, APL, result)
  if spec == "burst" then return isBurstAction(APL, result) end
  if type(spec) == "table" then
    for i = 1, #spec do
      if spec[i] == result then return true end
    end
  end
  return false
end

--- 返回当前触发的 stop 技能ID与来源("aura"/"cast")；无触发返回 nil
function M.GetStop(bossData)
  if not bossData or type(bossData.abilities) ~= "table" then return nil end
  for _, ab in ipairs(bossData.abilities) do
    local ce = ab.cycleEffect
    if ce and ce.kind == "stop" and ab.spellID then
      local src = windowActive(ab)
      if src then return ab.spellID, src end
    end
  end
  return nil
end

--- P1：返回被抑制的机制技能ID("suppress")；无命中返回 nil
-- 数据来源二选一：
--   ① 显式 cycleEffect = { kind = "suppress", suppress = "burst" | {技能ID...} }
--   ② 隐式：abilities[].burstBlock（该字段本义即"爆发被阻断窗口"，此前仅惩戒骑 APL 局部使用）
function M.GetSuppress(bossData, APL, result)
  if not bossData or type(bossData.abilities) ~= "table" or result == nil then return nil end
  for _, ab in ipairs(bossData.abilities) do
    if ab.spellID then
      local ce = ab.cycleEffect
      local spec
      if ce and ce.kind == "suppress" then
        spec = ce.suppress
      elseif ab.burstBlock and not (ce and ce.kind == "stop") then
        spec = "burst"
      end
      if spec and windowActive(ab) and matchSuppress(spec, APL, result) then
        return ab.spellID, "suppress"
      end
    end
  end
  return nil
end

--- Executor 注入点调用：返回 M.STOP 表示熄灭推荐；返回 nil 表示不干预
function M.Override(APL, result)
  if not isEnabled() then return nil end

  local now = GetTime and GetTime() or 0
  --[2026-11-16 修复抑制缓存串味: suppress 的判定依赖 result(该推荐是否为爆发动作),
  -- 原缓存只存布尔、与 result 无关 → 0.2s 内换了推荐技能仍沿用旧结论, 非爆发推荐也被熄灭.
  -- 现按 "APL + result" 组合命中缓存; 结果不同立即重算, stop(与 result 无关)同样安全]
  local ck = (APL and APL.key or "?") .. "|" .. tostring(result)
  if now - cacheTime < CACHE_TTL and ck == cacheKey then
    return cacheStop and M.STOP or nil
  end
  cacheTime = now
  cacheKey = ck
  cacheStop, cacheSpell, cacheKind = false, nil, nil

  -- 仅首领目标：非 BOSS 目标 npcID 解析失败/未收录 → 不干预
  local npcID = H.GetNpcID and H.GetNpcID("target")
  local bossData = npcID and H.GetBossByNpcID and H.GetBossByNpcID(npcID)
  if bossData then
    local stopSpell = M.GetStop(bossData)
    if stopSpell then
      cacheStop, cacheSpell, cacheKind = true, stopSpell, "stop"
    else
      local supSpell = M.GetSuppress(bossData, APL, result)
      if supSpell then
        cacheStop, cacheSpell, cacheKind = true, supSpell, "suppress"
      end
    end
  end

  --[调试统计: 仅在命中状态发生切换时计数, 避免 0.2s 刷新重复累计]
  if cacheStop then
    local key = tostring(cacheKind) .. ":" .. tostring(cacheSpell)
    if key ~= lastHitKey then
      lastHitKey = key
      M.stats[cacheKind] = (M.stats[cacheKind] or 0) + 1
      M.lastHit = {
        t = now,
        kind = cacheKind,
        spellID = cacheSpell,
        unit = UnitName and UnitName("target") or nil,
      }
    end
  else
    lastHitKey = nil
  end

  return cacheStop and M.STOP or nil
end

--- 调试查询（UI/mock 用）：当前机制命中的技能ID与类型("stop"/"suppress")
function M.GetActiveStopSpell()
  return cacheSpell
end

function M.GetActiveKind()
  return cacheKind
end

--- 实时机制状态（/hgd mech 用）：不走 0.2s 缓存，直接重算当前窗口
-- 返回 { enabled, unit, npcID, inBossLib, windows = { {kind, spellID, name, source} ... } }
function M.GetStatus()
  local npcID = H.GetNpcID and H.GetNpcID("target")
  local bossData = npcID and H.GetBossByNpcID and H.GetBossByNpcID(npcID)
  local st = {
    enabled = isEnabled(),
    unit = UnitName and UnitName("target") or nil,
    npcID = npcID,
    inBossLib = bossData and true or false,
    windows = {},
  }
  if bossData and type(bossData.abilities) == "table" then
    for _, ab in ipairs(bossData.abilities) do
      if ab.spellID then
        local src = windowActive(ab)
        if src then
          local ce = ab.cycleEffect
          local kind
          if ce and ce.kind then
            kind = ce.kind
          elseif ab.burstBlock then
            kind = "suppress"  -- 隐式抑制窗口
          end
          if kind then
            local nm  -- 技能名，取不到就退化成ID
            --[M4 兼容层收敛: 技能名走 Compat.SpellName(带缓存), 不直调 GetSpellInfo]
            if H.Compat then
              local n = H.Compat.SpellName(ab.spellID)
              if n and n ~= "" then nm = n end
            end
            st.windows[#st.windows + 1] = {
              kind = kind,
              spellID = ab.spellID,
              name = nm or tostring(ab.spellID),
              source = src,
            }
          end
        end
      end
    end
  end
  return st
end
