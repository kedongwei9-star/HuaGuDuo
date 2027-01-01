--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
local Engine = HuaGuDuo.Engine
--[[
  惩戒骑 Retribution APL（经典60 Era 1.15.9 / NGA经典60公认循环自建）
  循环来源: 无正版Hekili(Era从未支持); 法术ID取自 wowsims/classic(SoD) 纯60技能, 循环按 NGA 经典60惩戒标准自建。
  资源: 法力。核心: 圣印(命令/正义)常驻 + 审判卡CD(消耗圣印) + 奉献/驱邪/神圣愤怒填充;
        愤怒之锤<20%斩杀。注意: 经典60 无十字军打击/神圣风暴; 无复仇之怒(TBC 31884 才加入)。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Ret then return HuaGuDuo.APL_Ret end

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst = true,        -- 专精爆发总开关（必含，与 Loader BurstDefs 绑定; vanilla无职业DPS CD, 实际触发饰品/种族/工程爆发）
    useConsecration = true,   -- 奉献填充(蓝量>60%)
    useExorcism = true,       -- 驱邪(仅亡灵/恶魔, 蓝量>40%)
    useHolyWrath = true,      -- 神圣愤怒(仅亡灵/恶魔 AOE, 60s CD)
}

local WAParam = { config = config }

-- 技能ID表（wowsims/classic Go 源码 SpellID; 纯60存在的技能, 已剔除SoD符文）
local SpellId = {
    SealOfCommand    = 20375,  -- 命令圣印 rank1（soc.go:45 lvl20; 客户端/cast按名自动取最高rank; brief指定20375）
    SealOfRighteous  = 20154,  -- 正义圣印 rank1（sor.go:34 lvl1; 注: brief写20164, 数据溯源为20154, 见待核）
    Judgment         = 20271,  -- 审判（judgement.go:15; 消耗当前圣印, 10s CD）
    Consecration     = 20924,  -- 奉献 rank5/lvl60（consecration.go:25）
    Exorcism         = 10314,  -- 驱邪术 rank6/lvl60（exorcism.go:25; 仅亡灵/恶魔, 15s CD）
    HolyWrath        = 10318,  -- 神圣愤怒 rank2/lvl60（holy_wrath.go:22; 仅亡灵/恶魔AOE, 60s CD）
    HammerOfWrath    = 24239,  -- 愤怒之锤 rank3/lvl60（hammer_of_wrath.go:21; <20%血, 6s CD）
}
-- 光环ID表
local AuraId = {
    -- vanilla惩戒无复仇之怒buff(31884属TBC); 圣印状态由 Engine.hasSeal 判定, 无需固定ID
}

-- 爆发宏（§3模板）
-- 注: 经典60惩戒骑无职业DPS冷却(复仇之怒为TBC天赋), autoBurst 仍保留开关位,
--     实际爆发由 Engine.getBurstDynamicPart() 注入饰品/种族/工程。
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
BurstMacroBody = BurstMacroBody .. Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（§2契约：含6603平砍行与9000001爆发占位行）
local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("命令圣印") },
    { SpellId.HammerOfWrath,    "spell", "愤怒之锤" },
    { SpellId.Judgment,         "spell", "审判" },
    { SpellId.SealOfCommand,    "spell", "命令圣印" },
    --[2026-12-30 APL审计(单点解冻 R1): 惩戒骑也会用正义圣印, 原表只有命令圣印一行;
    -- 回调侧已用 sealRowID() 把 Engine.pickSeal 的返回值归一到这些行, 这里补上正义圣印行让"归一"有落点.
    -- 施法走行内名称(客户端自动取最高 rank)]
    { SpellId.SealOfRighteous,  "spell", "正义圣印" },
    { SpellId.Consecration,     "spell", "奉献" },
    { SpellId.Exorcism,         "spell", "驱邪术" },
    { SpellId.HolyWrath,        "spell", "神圣愤怒" },
    { 6603, "macro", "/startattack" },
}

-- ===== 辅助 =====
--[2026-12-30 APL审计(单点解冻 R1): 把 Engine.pickSeal 的返回值归一到 ActionList 内的圣印行.
-- pickSeal 返回的是"本角色已学圣印的客户端 ID"(本端重编号/最高 rank, 实测香草会给 31801),
-- 而 Executor.mapSpellToIndex 只按行内 ID 映射(名称兜底走 Compat.SpellName 仅在本端 DBC 有该 ID 时有效),
-- 映射失败 → 推荐被清空 → HUD 熄灭. 归一后返回的一定是行内 ID;
-- 施法侧安全按钮绑的是行内名称("命令圣印"), 客户端自动解析最高 rank, 与具体 ID 无关]
local function sealRowID(seal)
    seal = tonumber(seal)
    if not seal then return SpellId.SealOfCommand end
    if seal == SpellId.SealOfCommand or seal == SpellId.SealOfRighteous then return seal end
    local info = GetSpellInfo
    local nm = info and info(seal)
    if type(nm) == "string" then
        if nm:find("正义", 1, true) or nm:lower():find("righteous") then return SpellId.SealOfRighteous end
    end
    return SpellId.SealOfCommand
end
local function cd(id)
    local c = Engine.getSpellCD(id) or 0
    local g = Engine.getGCD() or 0
    return math.max(0, c - g)
end
local function winSec()
    return Engine.getSpellQueueWindow and Engine.getSpellQueueWindow()
        or ((tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000)
end
local function haveBuff(id)
    return (Engine.getBuff("player", id, "HELPFUL|PLAYER")) ~= nil
end
local function ready(id)
    return Engine.isUsable(id) and (cd(id) <= winSec())
end
local function manaPct()
    return (Engine.manaPct(0) or 0)
end
-- 目标是否亡灵/恶魔（驱邪/神圣愤怒可用）
local function targetUndeadOrDemon()
    local c = UnitCreatureType("target")
    return c == "Undead" or c == "Demon"
end

-- ===== 决策 =====
local function APLCallback_Ret()
    if not UnitExists("target") or UnitIsDead("target") then return 6603 end
    local hpPct = Engine.targetHpPct("target") or 100
    local win = winSec()
    local hasSeal = Engine.hasSeal("player")
    local undeadDemon = targetUndeadOrDemon()

    -- 1) 愤怒之锤：<20% 斩杀（6s CD, 卡CD打）
    if hpPct < 20 and Engine.isSpellKnown(SpellId.HammerOfWrath) and ready(SpellId.HammerOfWrath) then
        return SpellId.HammerOfWrath
    end
    -- 2) 审判：卡CD（10s CD, 需身上有圣印才放得出; 审判会消耗圣印）
    if hasSeal and ready(SpellId.Judgment) then
        return SpellId.Judgment
    end
    -- 3) 奉献：CD 8s, 蓝量>60% 填充
    if config.useConsecration and manaPct() > 60
        and Engine.isSpellKnown(SpellId.Consecration) and ready(SpellId.Consecration) then
        return SpellId.Consecration
    end
    -- 4) 驱邪术：仅亡灵/恶魔, 蓝量>40%
    if config.useExorcism and undeadDemon and manaPct() > 40
        and Engine.isSpellKnown(SpellId.Exorcism) and ready(SpellId.Exorcism) then
        return SpellId.Exorcism
    end
    -- 5) 神圣愤怒：仅亡灵/恶魔 AOE, 60s CD
    if config.useHolyWrath and undeadDemon
        and Engine.isSpellKnown(SpellId.HolyWrath) and ready(SpellId.HolyWrath) then
        return SpellId.HolyWrath
    end
    -- 6) 圣印常驻：身上没圣印时补（审判消耗圣印后回补; pickSeal按玩家配置, 兜底命令圣印）
    if not hasSeal then
        local seal = Engine.pickSeal() or SpellId.SealOfCommand
        if Engine.isSpellKnown(seal) and Engine.isUsable(seal) then
            --[2026-12-30 单点解冻修复: 返回前归一到 ActionList 行 ID, 否则 31801 这类
            -- "本端已学但表内没有的编号"会让 Executor 映射失败并清空推荐(HUD 熄灭)]
            return sealRowID(seal)
        end
    end
    -- 7) 兜底：平砍
    return 6603
end

-- ===== 注册（§6）=====
HuaGuDuo.APL_Ret = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Ret,
    Name = "NGA经典60标准(wowsims/classic ID溯源)",
    config = config,
    Specials = {
        { 9000001, "爆发(饰品/种族, vanilla无职业CD)", "auto" },
    },
    debug = function()
        return string.format("圣印=%s 血量=%.0f%% 法力=%.0f%% 审判CD=%.1f 奉献CD=%.1f",
            tostring(Engine.hasSeal("player")),
            Engine.targetHpPct("target") or 0, manaPct(),
            Engine.getSpellCD(SpellId.Judgment) or 0, Engine.getSpellCD(SpellId.Consecration) or 0)
    end,
}
HuaGuDuo.APL_Ret.key = "PALADIN:RETRIBUTION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PALADIN = HuaGuDuo.APLs.PALADIN or {}
HuaGuDuo.APLs.PALADIN.RETRIBUTION = HuaGuDuo.APL_Ret
return HuaGuDuo.APL_Ret
