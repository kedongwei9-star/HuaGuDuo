--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
local Engine = HuaGuDuo.Engine
--[[
  生存猎 Survival APL（经典60 Era 1.15.9 / NGA经典60公认循环自建）
  循环来源: 无正版Hekili(Era从未支持); 法术ID取自 wowsims/classic(SoD) 纯60技能, 循环按 NGA 经典60生存标准自建。
  资源: 法力(Mana, UnitPower=0)。核心: 猎人基础循环(毒蛇钉刺+瞄准/多重/奥术); 陷阱(autoTrap开关, 默认关)。
        注意: 经典60 无爆炸射击; SoD陷阱ID(409xxx)为符文版, 已剔除, 待纯60陷阱ID核实后接入。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_SV then return HuaGuDuo.APL_SV end

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst = true,      -- 专精爆发总开关（必含，与 Loader BurstDefs 绑定; vanilla生存无职业CD, 实际触发饰品/种族）
    useSting = true,       -- 保持毒蛇钉刺(DoT)
    autoTrap = false,     -- 自动放陷阱(默认关; 纯60陷阱ID待核, SoD 409xxx符文ID已剔除)
    manaFloor = 20,        -- 法力低于此% 停耗蓝技能, 靠自动射击
}

local WAParam = { config = config }

-- 技能ID表（wowsims/classic Go 源码 SpellID; 纯60存在技能, 已剔除SoD符文/409xxx高ID）
local SpellId = {
    SerpentSting = 25295,  -- 毒蛇钉刺 rank9/lvl60（serpent_sting.go:12）
    AimedShot    = 20904,  -- 瞄准射击 rank6/lvl60（aimed_shot.go:11）
    MultiShot    = 25294,  -- 多重射击 rank5/lvl60（multi_shot.go:11, AOE）
    ArcaneShot   = 14287,  -- 奥术射击 rank8/lvl60（arcane_shot.go:11）
    -- 陷阱: wowsims/classic 仅建模 SoD 符文版 4095xx(explosive/immolation_trap.go), 非纯60真实ID, 不接入; 待核
}
-- 光环ID表
local AuraId = {
    -- vanilla生存无职业爆发buff
}

-- 爆发宏（§3模板）
-- 注: 经典60生存猎无职业DPS冷却, autoBurst 保留开关位, 实际爆发由 getBurstDynamicPart() 注入饰品/种族/工程。
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
BurstMacroBody = BurstMacroBody .. Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（§2契约：含6603平砍行与9000001爆发占位行）
local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("毒蛇钉刺") },
    { SpellId.SerpentSting,   "spell", "毒蛇钉刺" },
    { SpellId.AimedShot,      "spell", "瞄准射击" },
    { SpellId.MultiShot,      "spell", "多重射击" },
    { SpellId.ArcaneShot,     "spell", "奥术射击" },
    { 6603, "macro", "/startattack" },
}

-- ===== 辅助 =====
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

-- ===== 决策 =====
local function APLCallback_SV()
    if not UnitExists("target") or UnitIsDead("target") then return 6603 end
    local mp = manaPct()
    local lowMana = mp < config.manaFloor

    -- 1) 毒蛇钉刺：目标身上没钉刺 DoT 时补（保持）
    if config.useSting and Engine.isSpellKnown(SpellId.SerpentSting) and Engine.isUsable(SpellId.SerpentSting) then
        local stingRemain = Engine.getDebuff("target", SpellId.SerpentSting, "HARMFUL") or 0
        if stingRemain < 3 then
            return SpellId.SerpentSting
        end
    end
    -- 2) 瞄准射击：卡CD
    if Engine.isSpellKnown(SpellId.AimedShot) and ready(SpellId.AimedShot) then
        return SpellId.AimedShot
    end
    -- 3) 多重射击：卡CD（AOE; 低蓝停）
    if not lowMana and Engine.isSpellKnown(SpellId.MultiShot) and ready(SpellId.MultiShot) then
        return SpellId.MultiShot
    end
    -- 4) 奥术射击：卡CD（低蓝停）
    if not lowMana and Engine.isSpellKnown(SpellId.ArcaneShot) and ready(SpellId.ArcaneShot) then
        return SpellId.ArcaneShot
    end
    -- 5) 兜底：自动射击
    return 6603
end

-- ===== 注册（§6）=====
HuaGuDuo.APL_SV = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_SV,
    Name = "NGA经典60标准(wowsims/classic ID溯源)",
    config = config,
    Specials = {
        { 9000001, "爆发(饰品/种族, vanilla无职业CD)", "auto" },
    },
    debug = function()
        return string.format("法力=%.0f%% autoTrap=%s 瞄准CD=%.1f 钉刺剩余=%.1f",
            manaPct(), tostring(config.autoTrap),
            Engine.getSpellCD(SpellId.AimedShot) or 0,
            Engine.getDebuff("target", SpellId.SerpentSting, "HARMFUL") or 0)
    end,
}
HuaGuDuo.APL_SV.key = "HUNTER:SURVIVAL"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.HUNTER = HuaGuDuo.APLs.HUNTER or {}
HuaGuDuo.APLs.HUNTER.SURVIVAL = HuaGuDuo.APL_SV
return HuaGuDuo.APL_SV
