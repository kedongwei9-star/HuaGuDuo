--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
local Engine = HuaGuDuo.Engine
--[[
  增强萨 Enhancement Shaman APL（经典60 Era 1.15.9 / wowsims/classic 法术ID + NGA 香草60增强标准循环）
  循环来源: research/hekili/era/fallback_wowsims/shaman/*.go SpellID（纯60最高等级rank，已剔除SoD符文）
            + NGA 经典旧世萨满区公认循环：平砍(风怒武器+风怒图腾)为主 -> 闪电之盾保持
            -> 冰霜震击DoT保持 -> 大地/烈焰震击卡6s公共震击CD -> 开怪灼热图腾。
  60 硬差异: 无风暴打击(Stormstrike,TBC天赋；era数据stormstrike.go=17364为SoD符文，已剔除)；
            增强60主伤害=风怒平砍，震击仅为填充/DoT。
  待核: 嗜血2825 仅作团队展示行，不进优先级。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Enh then return HuaGuDuo.APL_Enh end

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst       = true, -- 爆发总开关（嗜血，团队开怪爆发）
    openerTotem     = true,  -- 开怪补灼热图腾
    useFlameShock   = true,  -- 冰霜DoT断档且需要补伤害时打烈焰震击
}

local WAParam = { config = config }

-- 技能ID表（全部来自 era/fallback_wowsims/shaman/*.go，纯60最高等级rank）
local SpellId = {
    WindfuryTotem     = 10614, -- 风怒图腾 rank3 (air_totems.go:24, level52; 团队AP buff)
    WindfuryWeapon    = 16362, -- 风怒武器 rank4 (windfury_weapon.go:11, level60训练师; NFU指南核实)
    FrostShock        = 10473, -- 冰霜震击 rank4 (frost_shock.go:9, level58; DoT/减速)
    FlameShock        = 29228, -- 烈焰震击 rank6 (flame_shock.go:12, level60训练师)
    EarthShock        = 10414, -- 大地震击 rank7 (earth_shock.go:9, level60训练师)
    LightningShield   = 10432, -- 闪电之盾 rank7 (lightning_shield.go:12, level56)
    SearingTotem      = 10438, -- 灼热图腾 rank6 (fire_totems.go:12, level60训练师; 开怪)
    Bloodlust         = 2825, -- 嗜血 (香草萨满50级团队CD; era源码未建模, 见文件头待核)
}

-- 光环ID表
local AuraId = {
    FrostShockDot  = 10473, -- 冰霜震击 目标DoT
    LightningShield = 10432, -- 闪电之盾 玩家buff
}

-- 爆发宏（§3 模板：config.autoBurst 控制专精爆发技能）
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 嗜血\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（含 6603 平砍兜底行 + 9000001 爆发占位行）
local ActionList = {
    { SpellId.WindfuryTotem,    "spell", "风怒图腾" },
    { SpellId.WindfuryWeapon,   "spell", "风怒武器" },
    { SpellId.LightningShield,  "spell", "闪电之盾" },
    { SpellId.FrostShock,       "spell", "冰霜震击" },
    { SpellId.FlameShock,      "spell", "烈焰震击" },
    { SpellId.EarthShock,       "spell", "大地震击" },
    { SpellId.SearingTotem,     "spell", "灼热图腾(开怪)" },
    { SpellId.Bloodlust,        "spell", "嗜血(团队)" },
    { 6603, "macro", "/startattack" },
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("嗜血") },
}

-- ===== 辅助函数 =====
local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000

local function gcdRemain()
    return Engine.getSpellCD(61304) or 0
end

local function cd(id)
    local c = Engine.getSpellCD(id) or 0
    return math.max(0, c - gcdRemain())
end

local function debuffRemains(id)
    local r = Engine.getDebuff("target", id)
    return r or 0
end

local function buffUp(id)
    local r = Engine.getBuff("player", id)
    return r and r > 0
end

local function targetReady()
    if not (UnitExists("target") and UnitCanAttack("player", "target")) then return false end
    local hp = UnitHealth("target") or 0
    return hp > 0
end

-- ===== 决策函数 =====
local function APLCallback_Enh()
    local NextSpellID = 6603

    if not targetReady() then return NextSpellID end

    for i = 1, 1 do
        -- 1. 爆发：嗜血 CD 就绪（团队开怪/爆发窗口）
        --[2026-12-30 APL审计: 嗜血2825 在香草标准 Era 客户端不存在(文件头也写明"仅作展示行"),
        -- 未学法术的 GetSpellCooldown 恒返回 0 → 原条件恒真 → 每拍都返 9000001;
        -- 而 Executor.macroCastable 见 /cqs 首行就判"必定可施放", 整条增强循环被这个放不出的宏顶死
        -- (审计 trace: 18 场景里 17 拍返 9000001). 补 isSpellKnown 门: SoD 等确有嗜血的客户端保持原行为,
        -- 标准 Era 自动跳过, 回到正常循环.]
        if config.autoBurst and Engine.isSpellKnown(SpellId.Bloodlust)
            and cd(SpellId.Bloodlust) <= win then
            NextSpellID = 9000001
            break
        end

        -- 2. 闪电之盾：断了立刻补（增强天赋触发核心）
        if not buffUp(AuraId.LightningShield) then
            NextSpellID = SpellId.LightningShield
            break
        end

        -- 3. 灼热图腾：开怪阶段补（插件无GetTotemInfo仅作提示）
        if config.openerTotem and Engine.targetHpPct("target") > 85 and cd(SpellId.SearingTotem) > 30 then
            NextSpellID = SpellId.SearingTotem
            break
        end

        -- 4. 冰霜震击：保持DoT，剩 <4s 补（增强主DoT）
        if debuffRemains(AuraId.FrostShockDot) < 4 then
            NextSpellID = SpellId.FrostShock
            break
        end

        -- 5. 烈焰震击：冰霜DoT已保持时，震击公共CD转好打烈焰补伤害
        if config.useFlameShock and cd(SpellId.FlameShock) <= win then
            NextSpellID = SpellId.FlameShock
            break
        end

        -- 6. 兜底：平砍（风怒武器自动攻击为主伤害，不推荐读条技）
        NextSpellID = 6603
    end

    return NextSpellID
end

-- ===== 注册 =====
HuaGuDuo.APL_Enh = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Enh,
    Name = "wowsims/classic(纯60) + NGA 香草60 增强标准循环",
    config = config,
    Specials = {
        { 9000001, "爆发(嗜血)", "auto" },
    },
    debug = function()
        return string.format("冰霜震击余=%.1fs 闪电之盾=%s 嗜血CD=%.1fs 法力=%.0f%%",
            debuffRemains(AuraId.FrostShockDot),
            buffUp(AuraId.LightningShield) and "ON" or "断",
            cd(SpellId.Bloodlust),
            Engine.manaPct(0) or 0)
    end,
}
HuaGuDuo.APL_Enh.key = "SHAMAN:ENHANCEMENT"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.SHAMAN = HuaGuDuo.APLs.SHAMAN or {}
HuaGuDuo.APLs.SHAMAN.ENHANCEMENT = HuaGuDuo.APL_Enh
return HuaGuDuo.APL_Enh
