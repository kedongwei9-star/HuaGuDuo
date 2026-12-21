--[2026-11-22 P0-01 新增: HGD_HudModules.lua——HUD 可插拔模块宿主.
-- 职责: 模块注册表/开关持久化/统一 0.08s 调度/统一重排/活跃门控.
-- P0-02 起横排 HUD 的边框、头像、资源条、主槽、符文、施法条、模式钮、队列轨、品牌角标
-- 已作为真实模块注册到本宿主; 面板隐藏时 SetActive(false) 立即停止调度, 不再空转 OnUpdate.
-- 单模块报错用 pcall 隔离, 不波及宿主与其他模块.]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.HudModules then return HuaGuDuo.HudModules end

local HudModules = {}
HuaGuDuo.HudModules = HudModules

--[2026-11-22 配置惰性读取: 本文件早于 UI.lua 加载, 加载期 HuaGuDuoDB 可能尚未回填,
-- 故每次运行时通过 getter 取真实存档, 不缓存 upvalue.]
local function getHudConfig()
  local d = _G.HuaGuDuoDB
  if type(d) ~= "table" then return nil end
  if type(d.hud) ~= "table" then d.hud = {} end
  return d.hud
end

local registry = {}      -- id -> def
local order = {}         -- 注册顺序, 保证调度顺序稳定
local created = {}       -- id -> bool, Create 只执行一次
local active = true      -- 面板显隐门控: false 时宿主不调度
local lastScale = 1
local driver            -- 宿主驱动帧(下方创建)

--[2026-11-22 注册模块; def 必须含接口契约 Create/Enable/Disable/Layout/Update,
-- coreIcon 标记为不可关闭(lockEnabled). 返回 true 表示注册成功.]
function HudModules.Register(id, def)
  if type(id) ~= "string" or type(def) ~= "table" then return false end
  if registry[id] then return false end
  -- 接口完整性校验, 缺一个接口拒绝注册
  if not (def.Create and def.Enable and def.Disable and def.Layout and def.Update) then
    return false
  end
  registry[id] = def
  order[#order + 1] = id
  return true
end

function HudModules.IsRegistered(id)
  return registry[id] ~= nil
end

--[2026-11-22 开关判定: 先查 db.hud.modules 持久化值, 缺省回退 def.default (true);
-- lockEnabled 模块恒为开.]
function HudModules.IsEnabled(id)
  local def = registry[id]
  if not def then return false end
  if def.lockEnabled then return true end
  local cfg = getHudConfig()
  if cfg and type(cfg.modules) == "table" and cfg.modules[id] ~= nil then
    return cfg.modules[id] and true or false
  end
  return def.default ~= false
end

--[2026-11-22 开关切换并持久化; 开启时补 Create/Enable/Layout, 关闭时 Disable.
-- lockEnabled 模块不可关.]
function HudModules.SetEnabled(id, on)
  local def = registry[id]
  if not def then return false end
  if def.lockEnabled and not on then return false end
  local cfg = getHudConfig()
  if not cfg then return false end
  if type(cfg.modules) ~= "table" then cfg.modules = {} end
  cfg.modules[id] = on and true or false
  local ok, err
  if on then
    if not created[id] then
      ok, err = pcall(def.Create, HudModules)
      if ok then created[id] = true end
    else
      ok = true
    end
    if ok then ok, err = pcall(def.Enable) end
    if ok then ok, err = pcall(def.Layout, lastScale) end
  else
    ok, err = pcall(def.Disable)
  end
  if not ok then
    HudModules._lastError = string.format("[HudModules] %s 开关失败: %s", id, tostring(err))
  end
  return true
end

function HudModules.IsCreated(id)
  return created[id] and true or false
end

--[2026-11-22 活跃门控: 面板隐藏时停掉驱动帧(彻底不空转); 激活时立即补一拍, 显示后数据不滞后.]
function HudModules.SetActive(on)
  active = on and true or false
  if not driver then return end
  if active then
    driver:Show()
    HudModules.UpdateAll()
  else
    driver:Hide()
  end
end

function HudModules.IsActive()
  return active
end

--[2026-11-22 恢复全部模块默认开关: 清空持久化模块表, 按默认值重新 Enable/Disable.
-- 战斗中直接返回, 避免对受保护施法按钮做 Layout.]
function HudModules.ResetToDefaults()
  if InCombatLockdown() then return false end
  local cfg = getHudConfig()
  if cfg then cfg.modules = {} end
  for _, id in ipairs(order) do
    local def = registry[id]
    local on = HudModules.IsEnabled(id)
    if on then
      if not created[id] then
        local ok = pcall(def.Create, HudModules)
        if ok then created[id] = true end
      end
      if created[id] then
        pcall(def.Enable)
        pcall(def.Layout, lastScale)
      end
    elseif created[id] then
      pcall(def.Disable)
    end
  end
  return true
end

--[2026-11-22 惰性创建并启用全部已开启模块; 战斗中不调用模块 Create(受保护帧限制),
-- 由调用方保证仅在非战斗路径执行.]
function HudModules.Bootstrap()
  if InCombatLockdown() then return false end
  for _, id in ipairs(order) do
    local def = registry[id]
    if HudModules.IsEnabled(id) then
      if not created[id] then
        local ok, err = pcall(def.Create, HudModules)
        if ok then created[id] = true else
          HudModules._lastError = string.format("[HudModules] %s 创建失败: %s", id, tostring(err))
        end
      end
      if created[id] then
        pcall(def.Enable)
        pcall(def.Layout, lastScale)
      end
    end
  end
  return true
end

--[2026-11-22 统一重排: 遍历模块调 Layout(scale), pcall 隔离.]
function HudModules.LayoutAll(scale)
  lastScale = tonumber(scale) or lastScale
  for _, id in ipairs(order) do
    local def = registry[id]
    if HudModules.IsEnabled(id) and created[id] then
      local ok, err = pcall(def.Layout, lastScale)
      if not ok then
        HudModules._lastError = string.format("[HudModules] %s 重排失败: %s", id, tostring(err))
      end
    end
  end
end

--[2026-11-22 统一更新: 仅调已启用且已创建模块的 Update.]
function HudModules.UpdateAll()
  for _, id in ipairs(order) do
    local def = registry[id]
    if HudModules.IsEnabled(id) and created[id] then
      local ok, err = pcall(def.Update)
      if not ok then
        HudModules._lastError = string.format("[HudModules] %s 更新失败: %s", id, tostring(err))
      end
    end
  end
end

--[2026-11-22 宿主驱动帧: 0.08s 节拍; 面板隐藏时 SetActive(false) 直接把驱动帧 Hide.]
driver = CreateFrame("Frame")
local acc = 0
local TICK = 0.08
driver:SetScript("OnUpdate", function(_self, elapsed)
  if not active then return end
  acc = acc + elapsed
  if acc < TICK then return end
  acc = 0
  HudModules.UpdateAll()
end)
driver:Show()

--[2026-11-22 对外暴露模块 id 列表与驱动帧, 供调试/质检核对注册情况.]
function HudModules.ListModules()
  local out = {}
  for i, id in ipairs(order) do
    local def = registry[id]
    out[i] = {
      id = id,
      enabled = HudModules.IsEnabled(id),
      created = created[id] and true or false,
      default = def and def.default ~= false,
    }
  end
  return out
end
HudModules._driver = driver
