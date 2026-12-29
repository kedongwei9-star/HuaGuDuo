--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
--[[
  元素萨 Elemental Shaman APL (MoP 5.5.4 / 循环来源: 社区熊猫人元素 + 社区循环模板)
  循环来源: 5.5.4数据/SHAMAN.md §一 + 社区模板/ShamanElemental.lua
  核心: 保持烈焰震击(熔岩爆裂必爆前提) -> 熔岩爆裂 -> 闪电护盾 7 层大地震击(Fulmination) ->
        2+ 目标闪电链 / 3+ 目标地震术; 升腾/元素掌握/火元素图腾/风暴之鞭对齐;
        移动中用烈焰震击(需刷新时)/冰霜震击过渡, 不硬读闪电箭
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Elem then return HuaGuDuo.APL_Elem end

local Engine = HuaGuDuo.Engine
local U = HuaGuDuo.APLUtil

local config = {
    autoBurst = true,        -- 爆发总开关 (升腾+元素掌握+火元素图腾)
    useChainLightning = true, -- 2+目标用闪电链替代闪电箭
    useEarthquake = true,     -- 3+目标引导地震术AOE
}

local HGDParam = { config = config }

-- 技能ID表 (来源: hekili mists/ShamanElemental.lua + 5.5.4数据/SHAMAN.md)
local SpellId = {
    LightningBolt        = 403,    -- 闪电箭 (填充)
    ChainLightning       = 421,    -- 闪电链 (2+目标)
    LavaBurst            = 51505,  -- 熔岩爆裂 (烈焰震击在场必爆)
    FlameShock           = 8050,   -- 烈焰震击 (DoT; 注: 8056=冰霜震击)
    FrostShock           = 8056,   -- 冰霜震击 (移动期瞬发过渡)
    EarthShock           = 8042,   -- 大地震击 (Fulmination 泄层)
    SearingTotem         = 3599,   -- 灼热图腾 (火系图腾常驻)
    FireElementalTotem   = 2894,   -- 火元素图腾 (爆发)
    UnleashElements      = 73680,  -- 元素释放 (若客户端可学)
    Earthquake           = 61882,  -- 地震术 (3+目标引导)
    Ascendance           = 114049, -- 升腾(可施放)
    ElementalMastery     = 16166,  -- 元素掌握
    Thunderstorm         = 51490,  -- 雷霆风暴 (回蓝)
    StormlashTotem       = 120668, -- 风暴之鞭图腾(团队增益, 5分钟CD)
    LightningShield      = 324,    -- 闪电护盾(可施放)
}

local AuraId = {
    LightningShield     = 324,    -- 闪电护盾 玩家buff叠层(Fulmination泄层用)
    LavaSurge           = 77756,  -- 熔岩奔涌 proc(瞬发熔岩爆裂)
    AscendanceBuff      = 114050, -- 升腾buff
    FlameShockDot       = 8050,   -- 烈焰震击 目标DoT(熔岩爆裂必爆前提)
}

-- 阈值常量 (写死 + 注释, 不暴露用户开关)
local FS_DURATION   = 30    -- 烈焰震击满持续(秒)
local FS_TICKS      = 15    -- 烈焰震击总跳数(每跳约2秒, 剩余不足一跳才补)
local FS_LEAD       = 0.5   -- 刷新提前量(含排队窗口)
local LS_FULL       = 7     -- 闪电护盾满层: 大地震击(Fulmination)泄层阈值
local EXECUTE_PCT   = 20    -- 目标将死: 允许低层数补大地震击
local AOE_CHAIN     = 2     -- 闪电链目标数下限
local AOE_QUAKE     = 3     -- 地震术目标数下限
local MANA_QUAKE    = 25    -- 地震术法力下限(%)
local MANA_THUNDER  = 18    -- 雷霆风暴回蓝触发法力(%)

-- 爆发宏 (§3 模板): 升腾 + 元素掌握 + 火元素图腾 同开
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 升腾\n/cast 元素掌握\n/cast 火元素图腾\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("升腾") },
    { SpellId.Ascendance,         "spell", "升腾" },
    { SpellId.ElementalMastery,   "spell", "元素掌握" },
    { SpellId.FireElementalTotem, "spell", "火元素图腾" },
    { SpellId.StormlashTotem,     "spell", "风暴之鞭图腾" },
    { SpellId.LavaBurst,          "spell", "熔岩爆裂" },
    { SpellId.FlameShock,         "spell", "烈焰震击" },
    { SpellId.FrostShock,         "spell", "冰霜震击" },
    { SpellId.EarthShock,         "spell", "大地震击" },
    { SpellId.UnleashElements,    "spell", "元素释放" },
    { SpellId.SearingTotem,       "spell", "灼热图腾" },
    { SpellId.Earthquake,         "macro", "/cast [@cursor] " .. (GetSpellInfo(SpellId.Earthquake) or "地震术") }, -- 地面指向技
    { SpellId.ChainLightning,     "spell", "闪电链" },
    { SpellId.LightningBolt,      "spell", "闪电箭" },
    { SpellId.Thunderstorm,       "spell", "雷霆风暴" },
    { SpellId.LightningShield,    "spell", "闪电护盾" },
    { 6603, "macro", "/startattack" },
}

-- ===== 辅助 =====
-- 火系图腾是否在场(GetTotemInfo槽位1=火); 无API时按"无图腾"处理
local function fireTotemActive()
    if GetTotemInfo then
        local ok, have = pcall(GetTotemInfo, 1)
        if ok and have then return true end
    end
    return false
end

local function rdy(id)
    return id and U.ready(id) and U.usable(id)
end

-- 长 CD 爆发技: 真机 CD 均 >=1 分钟, 旧客户端 CD 查询落空时用 20s 最近施放兜底防连推
local function bigReady(id)
    return rdy(id) and not U.recentCast(id, 20)
end

local function APLCallback_Elem()
    if not U.targetValid() then return 6603 end

    local aoe        = U.aoe(30)                              -- 远程按 30 码统计多目标
    local fsRemain   = U.debuff(AuraId.FlameShockDot)          -- 烈焰震击剩余
    local lsRemain, lsStacks = U.buff(AuraId.LightningShield)  -- 闪电护盾剩余/层数
    local lavaSurge  = U.buff(AuraId.LavaSurge) > 0            -- 熔岩奔涌 proc

    -- 0. 闪电护盾兜底(无盾先补, 否则无 Fulmination 层数)
    if lsRemain <= 0 and rdy(SpellId.LightningShield) then
        return SpellId.LightningShield
    end

    -- 1. 爆发: 升腾(CD就绪即开, 与火元素/元素掌握同窗口对齐)
    if config.autoBurst and U.known(SpellId.Ascendance) and bigReady(SpellId.Ascendance) then
        return SpellId.Ascendance
    end

    -- 2. 元素掌握: CD就绪即开
    if config.autoBurst and U.known(SpellId.ElementalMastery) and bigReady(SpellId.ElementalMastery) then
        return SpellId.ElementalMastery
    end

    -- 3. 火元素图腾: 爆发窗口CD就绪
    if config.autoBurst and U.known(SpellId.FireElementalTotem) and bigReady(SpellId.FireElementalTotem) then
        return SpellId.FireElementalTotem
    end

    -- 4. 风暴之鞭图腾(风系, 5分钟团队增益): 战斗中CD就绪即铺
    if U.known(SpellId.StormlashTotem) and bigReady(SpellId.StormlashTotem)
        and UnitAffectingCombat("player") then
        return SpellId.StormlashTotem
    end

    -- 5. 烈焰震击保持: 按剩余跳数刷新(熔岩爆裂必爆前提; 移动中也可瞬发补)
    if U.dotRefresh(fsRemain, FS_DURATION, FS_TICKS, FS_LEAD) then
        return SpellId.FlameShock
    end

    -- 6. 熔岩爆裂: CD就绪且目标有烈焰震击, 或熔岩奔涌 proc(瞬发)
    if rdy(SpellId.LavaBurst) and (fsRemain > 0 or lavaSurge) then
        return SpellId.LavaBurst
    end

    -- 7. 大地震击: 闪电护盾满 7 层泄层(Fulmination); 目标将死时低层也补
    if lsStacks >= LS_FULL or (U.hpPct("target") <= EXECUTE_PCT and lsStacks >= 1) then
        if rdy(SpellId.EarthShock) then return SpellId.EarthShock end
    end

    -- 8. 多目标: 3+ 地震术(法力门控), 2+ 闪电链
    if config.useEarthquake and aoe >= AOE_QUAKE and U.pct(0) > MANA_QUAKE
        and rdy(SpellId.Earthquake) then
        return SpellId.Earthquake
    end
    if config.useChainLightning and aoe >= AOE_CHAIN and rdy(SpellId.ChainLightning) then
        return SpellId.ChainLightning
    end

    -- 9. 灼热图腾维持(无火系图腾且火元素不在场)
    if not fireTotemActive() and not UnitExists("pet") and rdy(SpellId.SearingTotem) then
        return SpellId.SearingTotem
    end

    -- 10. 回蓝: 法力过低时雷霆风暴
    if U.pct(0) < MANA_THUNDER and rdy(SpellId.Thunderstorm) then
        return SpellId.Thunderstorm
    end

    -- 11. 移动期: 不硬读闪电箭, 用冰霜震击瞬发过渡(烈焰震击已在上方按刷新判定)
    if U.moving() and U.known(SpellId.FrostShock) and rdy(SpellId.FrostShock) then
        return SpellId.FrostShock
    end

    -- 12. 填充: 闪电箭
    return SpellId.LightningBolt
end

HuaGuDuo.APL_Elem = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Elem,
    Name = "元素萨满",
    config = config,
    Specials = {
        { 9000001, "爆发(升腾/元素掌握/火元素)", "auto" },
    },
    debug = function()
        local lsR, lsN = U.buff(AuraId.LightningShield)
        return string.format("烈焰震击DoT=%.1fs | 闪电护盾=%d层(%s) | 熔岩爆裂CD=%.1fs | 升腾CD=%.1fs | 法力=%.0f%% | AOE=%d",
            U.debuff(AuraId.FlameShockDot),
            lsN, tostring(lsR > 0),
            Engine.getSpellCD(SpellId.LavaBurst),
            Engine.getSpellCD(SpellId.Ascendance),
            U.pct(0),
            U.aoe(30))
    end,
}
HuaGuDuo.APL_Elem.key = "SHAMAN:ELEMENTAL"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.SHAMAN = HuaGuDuo.APLs.SHAMAN or {}
HuaGuDuo.APLs.SHAMAN.ELEMENTAL = HuaGuDuo.APL_Elem
return HuaGuDuo.APL_Elem
