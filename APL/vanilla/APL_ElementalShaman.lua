--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
local Engine = HuaGuDuo.Engine
--[[
  元素萨 Elemental Shaman APL（经典60 Era 1.15.9 / wowsims/classic 法术ID + NGA 香草60元素标准循环）
  循环来源: research/hekili/era/fallback_wowsims/shaman/*.go SpellID（纯60最高等级rank，已剔除SoD符文）
            + NGA 经典旧世萨满区公认循环：烈焰震击保持 -> 元素掌握爆发 -> 清晰预兆/3目标打闪电链
            -> 大地震击(清晰预兆瞬发/不抢打断) -> 闪电箭填充。
  60 硬差异: 无熔岩爆裂(Lava Burst,WLK)、无风暴打击(Stormstrike,TBC天赋/SoD符文)；闪电箭为唯一主填充。
  待核: 嗜血2825 在 era/shaman 源码内无独立文件(wowsims/classic未建模)，ID沿用TBC APL与香草公认值，
        仅作ActionList展示行，不进优先级(团队共CD)。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Elem then return HuaGuDuo.APL_Elem end

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst       = true, -- 爆发总开关（元素掌握，100%暴击窗口）
    useChainLightning = true, -- 清晰预兆触发或3+目标用闪电链
    openerTotem    = true,  -- 开怪补灼热图腾
}

local WAParam = { config = config }

-- 技能ID表（全部来自 era/fallback_wowsims/shaman/*.go，纯60最高等级rank）
local SpellId = {
    LightningBolt     = 15208, -- 闪电箭 rank10 (lightning_bolt.go:11, level56; 主填充)
    ChainLightning    = 10605, -- 闪电链 rank4 (chain_lightning.go:12, level56; 6s CD, 3目标)
    FlameShock        = 29228, -- 烈焰震击 rank6 (flame_shock.go:12, level60训练师; NFU1.12库核实; 保持DoT)
    EarthShock        = 10414,  -- 大地震击 rank7 (earth_shock.go:9, level60训练师; 清晰预兆瞬发泄蓝)
    SearingTotem      = 10438,  -- 灼热图腾 rank6 (fire_totems.go:12, level60训练师; 开怪)
    ElementalMastery  = 16166,  -- 元素掌握 (talents.go:231, 元素天赋; 爆发)
    Bloodlust         = 2825,   -- 嗜血 (香草萨满50级团队CD; era源码未建模, 见文件头待核)
}

-- 光环ID表
local AuraId = {
    FlameShockDot      = 29228, -- 烈焰震击 目标DoT
    Clearcasting       = 16246, -- 清晰预兆 Elemental Focus 玩家buff (talents.go:110)
}

-- 爆发宏（§3 模板：config.autoBurst 控制专精爆发技能）
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 元素掌握\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（含 6603 平砍兜底行 + 9000001 爆发占位行）
local ActionList = {
    { SpellId.FlameShock,       "spell", "烈焰震击" },
    { SpellId.ChainLightning,   "spell", "闪电链" },
    { SpellId.EarthShock,       "spell", "大地震击" },
    { SpellId.LightningBolt,    "spell", "闪电箭" },
    { SpellId.SearingTotem,     "spell", "灼热图腾(开怪)" },
    { SpellId.Bloodlust,        "spell", "嗜血(团队)" },
    { 6603, "macro", "/startattack" },
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("元素掌握") },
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

local function playerBusy()
    local c = UnitCastingInfo("player")
    local h = UnitChannelInfo("player")
    return c ~= nil or h ~= nil
end

-- ===== 决策函数 =====
local function APLCallback_Elem()
    local NextSpellID = 6603

    if not targetReady() then return NextSpellID end

    local aoe = Engine.getAOECount() or 0

    for i = 1, 1 do
        -- 1. 爆发：元素掌握 CD 就绪 -> 走爆发宏（100%暴击+急速窗口）
        --[2026-12-30 APL审计: 元素掌握是元素31点天赋, 30/0/21 等常见元素PVE加点并没有它;
        -- 未学法术的 GetSpellCooldown 恒返回 0 → 条件恒真 → 每拍返 9000001, 循环被爆发宏顶死.
        -- 补 isSpellKnown 门, 未点该天赋时回到正常优先级.]
        if config.autoBurst and Engine.isSpellKnown(SpellId.ElementalMastery)
            and cd(SpellId.ElementalMastery) <= win then
            NextSpellID = 9000001
            break
        end

        -- 2. 灼热图腾：开怪阶段（目标高血量且图腾已断，插件无GetTotemInfo仅作提示）
        if config.openerTotem and Engine.targetHpPct("target") > 85 and cd(SpellId.SearingTotem) > 30 then
            NextSpellID = SpellId.SearingTotem
            break
        end

        -- 3. 烈焰震击：保持DoT，剩 <4s 补
        if debuffRemains(AuraId.FlameShockDot) < 4 then
            NextSpellID = SpellId.FlameShock
            break
        end

        -- 4. 闪电链：清晰预兆proc(瞬发减费) 或 3+目标
        if config.useChainLightning
            and (buffUp(AuraId.Clearcasting) or aoe >= 3) then
            NextSpellID = SpellId.ChainLightning
            break
        end

        -- 5. 大地震击：清晰预兆瞬发窗口泄怒（不抢打断：玩家正在施法时不打）
        if buffUp(AuraId.Clearcasting) and not playerBusy() then
            NextSpellID = SpellId.EarthShock
            break
        end

        -- 6. 主填充：闪电箭
        NextSpellID = SpellId.LightningBolt
    end

    return NextSpellID
end

-- ===== 注册 =====
HuaGuDuo.APL_Elem = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Elem,
    Name = "wowsims/classic(纯60) + NGA 香草60 元素标准循环",
    config = config,
    Specials = {
        { 9000001, "爆发(元素掌握)", "auto" },
    },
    debug = function()
        return string.format("烈焰震击余=%.1fs 清晰预兆=%s 元素掌握CD=%.1fs AOE=%d 法力=%.0f%%",
            debuffRemains(AuraId.FlameShockDot),
            buffUp(AuraId.Clearcasting) and "ON" or "cd",
            cd(SpellId.ElementalMastery),
            Engine.getAOECount() or 0,
            Engine.manaPct(0) or 0)
    end,
}
HuaGuDuo.APL_Elem.key = "SHAMAN:ELEMENTAL"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.SHAMAN = HuaGuDuo.APLs.SHAMAN or {}
HuaGuDuo.APLs.SHAMAN.ELEMENTAL = HuaGuDuo.APL_Elem
return HuaGuDuo.APL_Elem
