--[[
  HGD_APLUtil — APL 公共判定层 (MoP 5.5.4)
  目的: 把"就绪/资源/光环/目标数/读条"等重复判定收敛到一处, 供 34 个 APL 共用,
  避免各文件各写一套阈值导致同一机制在不同专精上口径不一致。
  说明: 所有函数对缺失 API/缺失模块均返回安全值, 不抛错; 不引入任何用户开关。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APLUtil then return HuaGuDuo.APLUtil end

local Engine = HuaGuDuo.Engine
local U = {}

-- ---------- 基础 ----------
function U.win()
    return (tonumber(GetCVar and GetCVar("SpellQueueWindow")) or 400) / 1000
end

function U.gcd()
    return (Engine.getGCD and Engine.getGCD()) or 0
end

-- 技能是否已进入可排队窗口: CD 剩余 <= 当前 GCD 剩余 (GCD 结束时技能已转好)
function U.ready(id)
    if not id then return false end
    local d = Engine.getSpellCD(id)
    if not d then return true end
    return d <= U.gcd()
end

function U.readyIn(id, sec)
    local d = Engine.getSpellCD(id) or 0
    return d <= (sec or 0)
end

function U.offGCD(id)
    if Engine.isOffGCD then return Engine.isOffGCD(id) end
    return true
end

function U.usable(id)
    if Engine.isUsable then return Engine.isUsable(id) end
    return true
end

-- 天赋/技能存在性: 客户端未提供判定能力时按"可用"处理, 避免整段循环失效
function U.known(id)
    if Engine.isKnownSpell then return Engine.isKnownSpell(id) == true end
    return true
end

function U.knownAny(ids)
    for _, id in ipairs(ids or {}) do
        if U.known(id) then return id end
    end
    return nil
end

-- ---------- 光环 ----------
function U.buff(id, filter)
    local r, n = Engine.getBuff("player", id, filter or "HELPFUL|PLAYER")
    return tonumber(r) or 0, tonumber(n) or 0
end

function U.debuff(id, filter, unit)
    local r, n = Engine.getDebuff(unit or "target", id, filter or "HARMFUL|PLAYER")
    return tonumber(r) or 0, tonumber(n) or 0
end

function U.buffStacks(id)
    local _, n = U.buff(id)
    return n
end

-- ---------- 目标 ----------
function U.targetValid()
    return UnitExists("target") and not UnitIsDead("target") and UnitCanAttack("player", "target")
end

function U.aoe(range)
    return tonumber(Engine.getAOECount and Engine.getAOECount(range)) or 0
end

function U.hpPct(unit)
    return tonumber(Engine.targetHpPct and Engine.targetHpPct(unit)) or 100
end

function U.moving()
    return (Engine.isMoving and Engine.isMoving()) and true or false
end

-- ---------- 资源 ----------
local function power(t) return tonumber(UnitPower("player", t)) or 0 end
local function powerMax(t) return tonumber(UnitPowerMax("player", t)) or 0 end

function U.power(t) return power(t) end
function U.powerMax(t) return powerMax(t) end
function U.pct(t)
    local m = powerMax(t)
    if m <= 0 then return 0 end
    return power(t) / m * 100
end
function U.cp() return power(4) end                       -- 连击点
function U.chi() return power(12) end                     -- 真气
function U.holyPower() return power(9) end                -- 圣能
function U.shards() return power(7) end                   -- 灵魂碎片
function U.embers() return power(14) end                  -- 燃烧余烬
function U.orbs() return power(13) end                    -- 暗影宝珠
function U.maelstrom() return power(11) end               -- 漩涡值
function U.runicPower() return power(6) end               -- 符能
function U.energy() return power(3) end
function U.rage() return power(1) end

function U.runes()
    if Engine.getRuneState then return Engine.getRuneState() end
    return { blood = 0, frost = 0, unholy = 0, death = 0, total = 0 }
end

-- ---------- 射程 ----------
--[2026-12-30 APL审计: 近战专精的 Callback 出口统一加"射程门".
-- 现象: 目标超出技能射程时 APL 仍推荐该技能, HUD 指向一个按不出来的键(Executor.spellIDCastable
-- 会用 Compat.SpellInRange==0 判不可施放, 但推荐本身已经显示出来了).
-- 口径: 只拦"确定超距"(SpellInRange 返回 0); 返回 nil(无射程/未知)一律放行, 与 Executor 同口径.
-- 降级目标为 6603(/startattack), 玩家按键后自动跑向目标, 不会丢按键节奏.
-- 只用于近战专精: 远程专精超距时提示法术本身是想要的行为, 不能被拦.
function U.rangeGuard(fn)
    if type(fn) ~= "function" then return fn end
    return function(self)
        local id = fn(self)
        if type(id) ~= "number" or id <= 0 or id == 6603 then return id end
        if not UnitExists("target") or UnitIsDead("target") then return id end
        local Compat = HuaGuDuo.Compat
        local r = Compat and Compat.SpellInRange and Compat.SpellInRange(id, "target") or nil
        if r == 0 then return 6603 end
        return id
    end
end

-- ---------- 读条 ----------
-- 返回: 当前施法 spellID, 剩余秒数, 是否引导
function U.casting()
    if UnitChannelInfo then
        local a = { UnitChannelInfo("player") }
        if a[1] then
            local e = tonumber(a[4])
            local sid = tonumber(a[9])
            return sid, e and math.max(0, e / 1000 - GetTime()) or 0, true
        end
    end
    if UnitCastingInfo then
        local a = { UnitCastingInfo("player") }
        if a[1] then
            local e = tonumber(a[4])
            local sid = tonumber(a[9])
            return sid, e and math.max(0, e / 1000 - GetTime()) or 0, false
        end
    end
    return nil, 0, false
end

function U.castID()
    local id = U.casting()
    return id
end

function U.interrupting()
    return (UnitCastingInfo and UnitCastingInfo("target")) or (UnitChannelInfo and UnitChannelInfo("target"))
end

-- ---------- 最近施放(全局一次注册, 供 DoT 防重刷/落地确认) ----------
local lastCast, lastCastName = {}, {}
do
    local f = CreateFrame("Frame")
    f:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
    f:SetScript("OnEvent", function(self, event, unit, a2, a3, a4, a5)
        if unit ~= "player" then return end
        local id = a3
        if HuaGuDuo.Expansion and HuaGuDuo.Expansion.ParseSpellcastArgs then
            id = HuaGuDuo.Expansion.ParseSpellcastArgs(unit, a2, a3, a4, a5)
        end
        if type(id) ~= "number" then id = tonumber(id) end
        if id then
            lastCast[id] = GetTime()
            local nm = GetSpellInfo and GetSpellInfo(id)
            if nm then lastCastName[nm] = GetTime() end
        end
    end)
end

function U.lastCast(id)
    return lastCast[id] or -999
end

function U.recentCast(id, sec)
    return (GetTime() - U.lastCast(id)) < (sec or 2)
end

function U.lastCastName(name)
    return lastCastName[name] or -999
end

function U.recentCastName(name, sec)
    return (GetTime() - U.lastCastName(name)) < (sec or 2)
end

-- ---------- DoT 刷新 ----------
-- 按"剩余时间 vs 剩余跳数"判定: 剩余不足一跳(或不足一个排队窗口)才补, 避免提前刷。
-- duration=DoT 满持续, ticks=总跳数(默认 5), lead=额外提前量(秒, 含读条)。
function U.dotRefresh(remain, duration, ticks, lead)
    if remain <= 0 then return true end
    if not duration or duration <= 0 then return remain <= 2 end
    local interval = duration / (ticks or 5)
    return remain <= interval + (lead or U.win())
end

-- ---------- 组合 ----------
function U.pick(...)
    for i = 1, select("#", ...) do
        local id = select(i, ...)
        if id and U.known(id) and U.usable(id) then return id end
    end
    return nil
end

function U.talentKnown(id)
    return U.known(id)
end

HuaGuDuo.APLUtil = U
return U
