--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
local Engine = HuaGuDuo.Engine
--[[
  射击猎 Marksmanship APL（经典60 Era 1.15.9 / NGA经典60公认循环自建）
  循环来源: 无正版Hekili(Era从未支持); 法术ID取自 wowsims/classic(SoD) 纯60技能, 循环按 NGA 经典60射击标准自建。
  资源: 法力(Mana, UnitPower=0)。核心: 瞄准射击卡CD + 保持毒蛇钉刺 + 多重/奥术填充;
        急速射击(加速)爆发。注意: 经典60 无稳固射击/奇美拉射击。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_MM then return HuaGuDuo.APL_MM end

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst = true,      -- 专精爆发总开关（必含，与 Loader BurstDefs 绑定; 急速射击）
    useSting = true,       -- 保持毒蛇钉刺(DoT)
    manaFloor = 20,        -- 法力低于此% 停耗蓝技能, 靠自动射击
}

local WAParam = { config = config }

-- 技能ID表（wowsims/classic Go 源码 SpellID; 纯60存在技能, 已剔除SoD符文）
local SpellId = {
    SerpentSting = 25295,  -- 毒蛇钉刺 rank9/lvl60（serpent_sting.go:12）
    AimedShot    = 20904,  -- 瞄准射击 rank6/lvl60（aimed_shot.go:11, 3.5s读条 6s CD; MM核心）
    MultiShot    = 25294,  -- 多重射击 rank5/lvl60（multi_shot.go:11, 0.5s读条 10s CD, AOE）
    ArcaneShot   = 14287,  -- 奥术射击 rank8/lvl60（arcane_shot.go:11, 6s CD）
    RapidFire    = 3045,   -- 急速射击（rapid_fire.go:14, +40%远程攻速, 15s, 5min CD; MM爆发）
}
-- 光环ID表
local AuraId = {
    RapidFire = 3045,  -- 急速射击 buff
}

-- 爆发宏（§3模板）
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 急速射击\n"
end
BurstMacroBody = BurstMacroBody .. Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（§2契约：含6603平砍行与9000001爆发占位行）
local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("急速射击") },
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
local function APLCallback_MM()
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
    -- 2) 瞄准射击：卡CD（MM核心, 6s CD; 物理为主, 低蓝仍打）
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
HuaGuDuo.APL_MM = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_MM,
    Name = "NGA经典60标准(wowsims/classic ID溯源)",
    config = config,
    Specials = {
        { 9000001, "爆发(急速射击)", "auto" },
    },
    debug = function()
        return string.format("法力=%.0f%% 急速射击=%s 瞄准CD=%.1f 钉刺剩余=%.1f",
            manaPct(), tostring(haveBuff(AuraId.RapidFire)),
            Engine.getSpellCD(SpellId.AimedShot) or 0,
            Engine.getDebuff("target", SpellId.SerpentSting, "HARMFUL") or 0)
    end,
}
HuaGuDuo.APL_MM.key = "HUNTER:MARKSMANSHIP"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.HUNTER = HuaGuDuo.APLs.HUNTER or {}
HuaGuDuo.APLs.HUNTER.MARKSMANSHIP = HuaGuDuo.APL_MM
return HuaGuDuo.APL_MM
