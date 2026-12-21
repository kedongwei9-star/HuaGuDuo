--[[
  花咕朵 VF_/WA_ 兼容层 (VFCompat)
  多版本自适应 (MoP 5.5.4 / TBC 2.5.6 / 经典60 1.15.9 共用; WLK时光服3.8.0 同逻辑)
  版本分支: 无(原样复制自WLK源; C_UnitAuras.GetAuraDataByIndex 已有存在性判断, 旧式 UnitBuff/UnitDebuff 回退仅在 CVar 开启时可达)
  让 WA 字符串风格 APL 的内部调用原样可用 (映射到 Engine 内置实现)
  必须在所有 APL_*.lua 之前加载 (Engine 之后); 不依赖外部 WA 插件
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.VFCompat then return HuaGuDuo.VFCompat end

local Engine = HuaGuDuo.Engine
if not Engine then return end

-- 全局受保护 API 引用
local UnitBuff = UnitBuff
local UnitDebuff = UnitDebuff
local UnitExists = UnitExists
local GetSpellInfo = GetSpellInfo

----------------------------------------------------------------------
-- VF_ 核心函数 (兼容层导出, 供 APL 直接调用)
-- 语义对齐 Engine: 剩余秒(0=就绪) / (剩余,层数)
----------------------------------------------------------------------
VF_getSpellCD        = function(id) return Engine.getSpellCD(id) end
VF_getBuff           = function(unit, id, filter) return Engine.getBuff(unit, id, filter) end
VF_getDebuff         = function(unit, id, filter) return Engine.getDebuff(unit, id, filter) end
VF_getTargetDeadTime = function(pct) return Engine.getTargetDeadTime(pct) end
VF_getItemCD         = function(id) return Engine.getItemCD(id) end
VF_getRange          = function(unit) return Engine.getRange(unit) end
VF_getAOECount       = function() return Engine.getAOECount() end
VF_hasSeal           = function(unit) return Engine.hasSeal(unit) end
VF_pickSeal          = function() return Engine.pickSeal() end
VF_getGCD            = function() return Engine.getGCD() end

----------------------------------------------------------------------
-- 测距兼容 (已内置 Engine.getRange / Engine.getAOECount, 不再建全局 WA 表)
-- 旧 APL 中的测距调用已迁移为直接走引擎, 本层不再提供旧 WA GetRange/CheckRange 垫片
----------------------------------------------------------------------

----------------------------------------------------------------------
-- WA_GetUnitBuff / WA_GetUnitDebuff 兼容
-- 返回 WA aura 10元组:
-- (name, icon, count, debuffType, duration, expirationTime, source,
--  isStealable, nameplateShowPersonal, spellId)
-- filter 参数仅作兼容接收 (偶传 "HARMFUL", 但扫描本体按 buff/debuff 区分)
----------------------------------------------------------------------
-- filter 参数: 透传完整串(含 |PLAYER), C 层原生按 AuraFilters 复合串过滤; 回退分支按 sourceUnit 校验(R1修复)
local function scanAura(scanFn, unit, id, filter)
    if not unit or not UnitExists(unit) or not id then return nil end
    local targetName = GetSpellInfo(id)
    local wantPlayer = filter and (filter:find("PLAYER", 1, true) ~= nil)
    -- 时光服 UnitBuff 返回值顺序魔改(count位置不可靠): 优先用 C_UnitAuras (层数在 applications 字段)
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local cf = filter or ((scanFn == UnitDebuff) and "HARMFUL" or "HELPFUL")
        local i = 1
        while true do
            local ok, info = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, cf)
            if not ok or not info then break end
            local sid = info.spellId or 0
            if (sid == id) or (targetName and info.name == targetName) then
                local srcOK = (not wantPlayer) or (not info.sourceUnit) or UnitIsUnit("player", info.sourceUnit)
                if srcOK then
                    return info.name, info.icon, tonumber(info.count or info.stackCount or info.applications) or 1,
                        info.dispelName, tonumber(info.duration) or 0, tonumber(info.expirationTime) or 0,
                        info.sourceUnit, info.isStealable, nil, sid
                end
            end
            i = i + 1
            if i > 200 then break end
        end
    end
    local i = 1
    while true do
        local name, icon, count, debuffType, duration, expirationTime, source,
            isStealable, nameplateShowPersonal, spellId = scanFn(unit, i)
        if not name then break end
        local hit = (spellId and spellId == id) or (targetName and name == targetName)
        if hit then
            local srcOK = (not wantPlayer) or (not source) or UnitIsUnit("player", source)
            if srcOK then
                return name, icon, count, debuffType, duration, expirationTime, source,
                    isStealable, nameplateShowPersonal, spellId
            end
        end
        i = i + 1
        if i > 200 then break end
    end
    return nil
end

function WA_GetUnitBuff(unit, id, filter)
    return scanAura(UnitBuff, unit, id, filter)
end

function WA_GetUnitDebuff(unit, id, filter)
    return scanAura(UnitDebuff, unit, id, filter)
end

-- 玩家 GUID 全局访问器 (APL 事件过滤: srcGUID == getPlayerGUID())
-- 加载期先读一次兜底(此时 UnitGUID 通常已可用), PLAYER_LOGIN 再精确刷新一次后驻留缓存
local cachedPlayerGUID = nil
function getPlayerGUID()
    if not cachedPlayerGUID then
        cachedPlayerGUID = UnitGUID("player") or ""
    end
    return cachedPlayerGUID
end
do
    local guidFrame = CreateFrame("Frame")
    guidFrame:RegisterEvent("PLAYER_LOGIN")
    guidFrame:SetScript("OnEvent", function(self, ev)
        cachedPlayerGUID = UnitGUID("player") or ""
        self:UnregisterEvent(ev)
    end)
end

HuaGuDuo.VFCompat = true
return HuaGuDuo.VFCompat
