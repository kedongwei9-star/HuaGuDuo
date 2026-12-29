--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
local Engine = HuaGuDuo.Engine
--[[
  暗牧 Shadow Priest APL（经典60 Era 1.15.9 / wowsims/classic 法术ID + NGA 香草60暗牧标准循环）
  循环来源: research/hekili/era/fallback_wowsims/priest/*.go SpellID（纯60最高等级rank，已剔除SoD符文）
            + NGA 经典旧世牧师区公认循环：暗影形态保持 -> 暗言术痛保持 -> 吞噬瘟疫(亡灵种族,3min CD)
            -> 心灵震爆卡CD -> 精神鞭笞填充。
  60 硬差异: 无暗言术灭(Shadow Word: Death,TBC天赋；era数据无此文件,已核实不存在)；
            无吸血鬼之触(Vampiric Touch,TBC)；吸血鬼拥抱15286为60暗影天赋但属团队治疗buff,不进DPS循环。
  待核: 无。吞噬瘟疫19280经wowclassicdb核实为60级亡灵种族法术，用Engine.isSpellKnown做种族门控。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Shadow then return HuaGuDuo.APL_Shadow end

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst       = true, -- 爆发总开关（能量灌注，急速窗口）
    useDevouringPlague = true, -- 吞噬瘟疫（仅亡灵牧师会有，isSpellKnown门控）
}

local WAParam = { config = config }

-- 技能ID表（全部来自 era/fallback_wowsims/priest/*.go，纯60最高等级rank）
local SpellId = {
    ShadowWordPain    = 10894, -- 暗言术：痛 rank8 (shadow_word_pain.go:12, level58; 保持DoT)
    MindBlast        = 10947, -- 心灵震爆 rank9 (mind_blast.go:11, level58; 卡CD)
    MindFlay         = 18807, -- 精神鞭笞 rank6 (mind_flay.go:13, level60训练师; NFU1.12库核实; 填充)
    DevouringPlague  = 19280, -- 吞噬瘟疫 rank6 (devouring_plague.go:12, level60; 亡灵种族, 3min CD)
    Shadowform       = 15473, -- 暗影形态 (talents.go:325, 暗影天赋; 保持)
    PowerInfusion    = 10060, -- 能量灌注 (power_infusion.go:12, 戒律天赋; 爆发)
}

-- 光环ID表
local AuraId = {
    ShadowWordPain   = 10894, -- 暗言术：痛 目标DoT
    DevouringPlague  = 19280, -- 吞噬瘟疫 目标DoT
    Shadowform       = 15473, -- 暗影形态 玩家buff
}

-- 爆发宏（§3 模板：config.autoBurst 控制专精爆发技能）
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 能量灌注\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（含 6603 平砍兜底行 + 9000001 爆发占位行）
local ActionList = {
    { SpellId.Shadowform,       "spell", "暗影形态" },
    { SpellId.ShadowWordPain,   "spell", "暗言术：痛" },
    { SpellId.DevouringPlague,  "spell", "吞噬瘟疫(亡灵)" },
    { SpellId.MindBlast,        "spell", "心灵震爆" },
    { SpellId.MindFlay,         "spell", "精神鞭笞" },
    { 6603, "macro", "/startattack" },
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("能量灌注") },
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
local function APLCallback_Shadow()
    local NextSpellID = 6603

    if not targetReady() then return NextSpellID end

    for i = 1, 1 do
        -- 1. 爆发：能量灌注 CD 就绪 -> 走爆发宏（急速窗口打满鞭笞）
        --[2026-12-30 APL审计: 能量灌注是戒律31点天赋, 暗牧常态没有. 未学法术的 GetSpellCooldown
        -- 恒为 0 → 原条件恒真 → 每拍都返 9000001, 而 Executor.macroCastable 见 /cqs 首行即判
        -- "必定可施放", 整条循环被爆发宏顶死. 补 isSpellKnown 门控(与吞噬瘟疫同口径).]
        if config.autoBurst and Engine.isSpellKnown(SpellId.PowerInfusion)
            and cd(SpellId.PowerInfusion) <= win then
            NextSpellID = 9000001
            break
        end

        -- 2. 暗影形态：断了立刻补（伤害加成核心）
        if not buffUp(AuraId.Shadowform) then
            NextSpellID = SpellId.Shadowform
            break
        end

        -- 3. 吞噬瘟疫：亡灵种族且目标无DoT时打（3min CD，isSpellKnown门控非亡灵自动跳过）
        if config.useDevouringPlague
            and Engine.isSpellKnown(SpellId.DevouringPlague)
            and debuffRemains(AuraId.DevouringPlague) <= 0 then
            NextSpellID = SpellId.DevouringPlague
            break
        end

        -- 4. 暗言术：痛：保持DoT，剩 <4s 补
        if debuffRemains(AuraId.ShadowWordPain) < 4 then
            NextSpellID = SpellId.ShadowWordPain
            break
        end

        -- 5. 心灵震爆：CD 就绪立刻打（不打断正在引导的鞭笞）
        if cd(SpellId.MindBlast) <= win and not playerBusy() then
            NextSpellID = SpellId.MindBlast
            break
        end

        -- 6. 主填充：精神鞭笞（引导3跳）
        NextSpellID = SpellId.MindFlay
    end

    return NextSpellID
end

-- ===== 注册 =====
HuaGuDuo.APL_Shadow = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Shadow,
    Name = "wowsims/classic(纯60) + NGA 香草60 暗牧标准循环",
    config = config,
    Specials = {
        { 9000001, "爆发(能量灌注)", "auto" },
    },
    debug = function()
        return string.format("痛余=%.1fs 吞噬瘟疫余=%.1fs 震爆CD=%.1fs 暗影形态=%s 法力=%.0f%%",
            debuffRemains(AuraId.ShadowWordPain),
            debuffRemains(AuraId.DevouringPlague),
            cd(SpellId.MindBlast),
            buffUp(AuraId.Shadowform) and "ON" or "断",
            Engine.manaPct(0) or 0)
    end,
}
HuaGuDuo.APL_Shadow.key = "PRIEST:SHADOW"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PRIEST = HuaGuDuo.APLs.PRIEST or {}
HuaGuDuo.APLs.PRIEST.SHADOW = HuaGuDuo.APL_Shadow
return HuaGuDuo.APL_Shadow
