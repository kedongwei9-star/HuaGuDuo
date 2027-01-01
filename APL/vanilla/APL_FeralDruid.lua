--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
local Engine = HuaGuDuo.Engine
--[[
  野性德 Feral Druid APL（经典60 Era 1.15.9 / wowsims/classic 法术ID + NGA 香草60野德标准循环）
  循环来源: research/hekili/era/fallback_wowsims/druid/*.go SpellID（纯60最高等级rank，已剔除SoD符文）
            + NGA 经典旧世德鲁伊区公认猫德循环：精灵之火(破甲debuff) -> 斜掠保持
            -> 撕碎(背后)/爪击攒星 -> 5星割裂(DoT保持)/凶猛撕咬(泄星) -> 猛虎之怒爆发窗口。
  60 硬差异: 无裂伤(Mangle,TBC)、无野蛮咆哮(Savage Roar,WLK)、无撕碎以外的星界伤害；
            连击点用 UnitPower("target",4) 读取（白名单旧式API，pcall保护）。
  待核: 无。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Feral then return HuaGuDuo.APL_Feral end

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst   = true, -- 爆发总开关（猛虎之怒，6秒物理伤害窗口）
    keepFaerieFire = true, -- 保持精灵之火（目标破甲debuff）
    useShred    = true, -- 背后用撕碎攒星；不在背后时自动降级爪击
}

local WAParam = { config = config }

-- 技能ID表（全部来自 era/fallback_wowsims/druid/*.go，纯60最高等级rank）
local SpellId = {
    CatForm         = 768,  -- 猎豹形态 (forms.go:88)
    Rake            = 9904, -- 斜掠 rank4 (rake.go:38, level54; 保持DoT)
    Shred           = 9830, -- 撕碎 rank4 (shred.go:24, level60; 背后攒星)
    Claw            = 9850, -- 爪击 (claw.go:14; 正面/非撕裂姿态攒星)
    Rip             = 9894, -- 割裂 rank5 (rip.go:42, level52; 5星DoT终结)
    FerociousBite   = 22829, -- 凶猛撕咬 rank4 (ferocious_bite.go:44, level56; 5星泄星)
    TigersFury      = 9846, -- 猛虎之怒 (tigers_fury.go:14, level60; 爆发)
    FaerieFire      = 9907, -- 精灵之火 (faerie_fire.go:11; 目标破甲debuff)
}

-- 光环ID表
local AuraId = {
    RakeDot     = 9904, -- 斜掠 目标DoT
    RipDot      = 9894, -- 割裂 目标DoT
    FaerieFire  = 9907, -- 精灵之火 目标debuff
    TigersFury  = 9846, -- 猛虎之怒 玩家buff
}

-- 爆发宏（§3 模板：config.autoBurst 控制专精爆发技能）
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 猛虎之怒\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（含 6603 平砍兜底行 + 9000001 爆发占位行）
local ActionList = {
    { SpellId.CatForm,        "spell", "猎豹形态" },
    { SpellId.FaerieFire,     "spell", "精灵之火" },
    { SpellId.Rake,           "spell", "斜掠" },
    { SpellId.Shred,          "spell", "撕碎(背后)" },
    { SpellId.Claw,           "spell", "爪击" },
    { SpellId.Rip,            "spell", "割裂(5星)" },
    { SpellId.FerociousBite,  "spell", "凶猛撕咬(5星)" },
    { 6603, "macro", "/startattack" },
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("猛虎之怒") },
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

-- 连击点：香草端连击点挂在目标身上，用 GetComboPoints() 读取
--[2026-12-30 APL审计: 原实现读 UnitPower("target",4)（COMBO_POINTS），经典客户端对目标单位恒返回 0
-- → 5 星割裂/凶猛撕咬永不推荐、斜掠永远优先。改为 GetComboPoints（新旧签名都试，pcall 兜底），
-- 最后才退回 UnitPower，避免在老/新客户端任一侧抛错。]
local function comboPoints()
    if GetComboPoints then
        local ok, cp = pcall(GetComboPoints, "player", "target")
        if not ok or type(cp) ~= "number" then
            ok, cp = pcall(GetComboPoints)
        end
        if ok and type(cp) == "number" then
            if cp < 0 then cp = 0 end
            if cp > 5 then cp = 5 end
            return cp
        end
    end
    local ok, cp = pcall(UnitPower, "target", 4)
    if ok and type(cp) == "number" then
        if cp < 0 then cp = 0 end
        if cp > 5 then cp = 5 end
        return cp
    end
    return 0
end

-- ===== 决策函数 =====
local function APLCallback_Feral()
    local NextSpellID = 6603

    if not targetReady() then return NextSpellID end

    local cp = comboPoints()

    for i = 1, 1 do
        -- 1. 爆发：猛虎之怒 CD 就绪 -> 走爆发宏（6秒物理伤害窗口）
        --[2026-12-30 APL审计: 与其它端同口径补 known 门, 避免未学/低等级角色把循环锁在爆发宏上
        -- (未学法术的 GetSpellCooldown 恒 0, 而 /cqs 宏首行会被 Executor 判为必定可施放).]
        if config.autoBurst and Engine.isSpellKnown(SpellId.TigersFury)
            and cd(SpellId.TigersFury) <= win then
            NextSpellID = 9000001
            break
        end

        -- 2. 精灵之火：目标无破甲debuff时补
        if config.keepFaerieFire and debuffRemains(AuraId.FaerieFire) <= 0 then
            NextSpellID = SpellId.FaerieFire
            break
        end

        -- 3. 斜掠：保持DoT，剩 <4s 补（DoT刷新前不浪费星）
        if debuffRemains(AuraId.RakeDot) < 4 then
            NextSpellID = SpellId.Rake
            break
        end

        -- 4. 5星：割裂DoT断则补割裂；否则凶猛撕咬泄星
        if cp >= 5 then
            if debuffRemains(AuraId.RipDot) < 4 then
                NextSpellID = SpellId.Rip
            else
                NextSpellID = SpellId.FerociousBite
            end
            break
        end

        -- 5. 攒星：撕碎(背后)优先，否则爪击
        if config.useShred then
            NextSpellID = SpellId.Shred
        else
            NextSpellID = SpellId.Claw
        end
    end

    return NextSpellID
end

-- ===== 注册 =====
HuaGuDuo.APL_Feral = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Feral,
    Name = "wowsims/classic(纯60) + NGA 香草60 猫德标准循环",
    config = config,
    Specials = {
        { 9000001, "爆发(猛虎之怒)", "auto" },
    },
    debug = function()
        return string.format("连击点=%d 斜掠余=%.1fs 割裂余=%.1fs 精灵之火余=%.1fs 猛虎CD=%.1fs 能量=%.0f",
            comboPoints(),
            debuffRemains(AuraId.RakeDot),
            debuffRemains(AuraId.RipDot),
            debuffRemains(AuraId.FaerieFire),
            cd(SpellId.TigersFury),
            --[2026-12-30 APL审计: Engine 没有 getEnergy(), /hgd 诊断走 pcall-less 的 APL.debug() 会报错]
            tonumber(UnitPower("player", 3)) or 0)
    end,
}
HuaGuDuo.APL_Feral.key = "DRUID:FERAL"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DRUID = HuaGuDuo.APLs.DRUID or {}
HuaGuDuo.APLs.DRUID.FERAL = HuaGuDuo.APL_Feral
return HuaGuDuo.APL_Feral
