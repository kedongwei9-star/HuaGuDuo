--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
--[[
  增强萨 Enhancement Shaman APL (MoP 5.5.4 / 循环来源: 社区熊猫人增强 + 社区循环模板)
  循环来源: 5.5.4数据/SHAMAN.md §二 + 社区模板/ShamanEnhancement.lua
  核心: 风暴打击卡CD -> 闪电护盾 7 层大地震击泄层 -> 熔岩猛击 -> 元素释放接烈焰震击 ->
        漩涡武器满 5 层瞬发电系(3+ 闪电链) -> 火焰新星(3+且烈焰震击在场);
        升腾+野性狼魂+风暴之鞭对齐; 近战距离门避免隔空推荐
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Enh then return HuaGuDuo.APL_Enh end

local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]
local U = HuaGuDuo.APLUtil

local config = {
    autoBurst = true,        -- 爆发总开关 (升腾+野性狼魂)
    useChainLightning = true, -- 3+目标漩涡瞬发放闪电链
    useFireNova = true,       -- 3+目标火焰新星AOE
    mswThreshold = 5,         -- 漩涡武器满 5 层才消费(不满 5 层不打闪电箭)
}

local HGDParam = { config = config }

-- 技能ID表 (来源: hekili mists/ShamanEnhancement.lua + 5.5.4数据/SHAMAN.md)
local SpellId = {
    Stormstrike       = 17364, -- 风暴打击
    LavaLash          = 60103, -- 熔岩猛击
    FeralSpirit       = 51533, -- 野性狼魂
    Ascendance        = 114049, -- 升腾(通用可施放ID, 元素/增强均经名称桥解析; 114051为增强显示ID)
    UnleashElements   = 73680, -- 元素释放
    FlameShock        = 8050,  -- 烈焰震击
    EarthShock        = 8042,  -- 大地震击
    FireNova          = 1535,  -- 火焰新星 (需烈焰震击在场/由熔岩猛击扩散)
    LightningBolt     = 403,   -- 闪电箭 (漩涡武器满5层瞬发)
    ChainLightning    = 421,   -- 闪电链 (3+目标)
    SearingTotem      = 3599,  -- 灼热图腾
    ShamanisticRage   = 30823, -- 萨满之怒 (法力过低)
    StormlashTotem    = 120668, -- 风暴之鞭图腾(团队增益, 风系, 5分钟CD)
    LightningShield   = 324,   -- 闪电护盾(可施放)
}

local AuraId = {
    MaelstromWeapon   = 53817, -- 漩涡武器 玩家buff叠层
    AscendanceBuff    = 114050, -- 升腾buff
    FlameShockDot     = 8050,  -- 烈焰震击 目标DoT(熔岩猛击传播/火焰新星前提)
    LightningShield   = 324,   -- 闪电护盾 玩家buff叠层
}

-- 阈值常量 (写死 + 注释, 不暴露用户开关)
local MW_FULL       = 5     -- 漩涡武器满层(不足不打瞬发电系)
local LS_FULL       = 7     -- 闪电护盾满层(大地震击泄层阈值)
local AOE_CHAIN     = 3     -- 闪电链目标数下限
local AOE_NOVA      = 3     -- 火焰新星目标数下限(需烈焰震击在场)
local MELEE_RANGE   = 11    -- 近战距离门(码)
local FS_DURATION   = 30    -- 烈焰震击满持续(秒)
local FS_TICKS      = 15    -- 烈焰震击总跳数
local FS_LEAD       = 0.5   -- 刷新提前量
local MANA_RAGE     = 20    -- 萨满之怒触发法力(%)

-- 爆发宏 (§3 模板): 升腾 + 野性狼魂 同开
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 升腾\n/cast 野性狼魂\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("升腾") },
    { SpellId.Ascendance,       "spell", "升腾" },
    { SpellId.FeralSpirit,      "spell", "野性狼魂" },
    { SpellId.Stormstrike,      "spell", "风暴打击" },
    { SpellId.LavaLash,         "spell", "熔岩猛击" },
    { SpellId.LightningBolt,    "spell", "闪电箭" },
    { SpellId.ChainLightning,   "spell", "闪电链" },
    { SpellId.UnleashElements,  "spell", "元素释放" },
    { SpellId.FlameShock,       "spell", "烈焰震击" },
    { SpellId.FireNova,         "spell", "火焰新星" },
    { SpellId.EarthShock,       "spell", "大地震击" },
    { SpellId.SearingTotem,     "spell", "灼热图腾" },
    { SpellId.StormlashTotem,   "spell", "风暴之鞭图腾" },
    { SpellId.LightningShield,  "spell", "闪电护盾" },
    { SpellId.ShamanisticRage,  "spell", "萨满之怒" },
    { 6603, "macro", "/startattack" },
}

-- ===== 辅助 =====
local function fireTotemActive()
    if GetTotemInfo then
        local ok, have = pcall(GetTotemInfo, 1)
        if ok and have then return true end
    end
    return false
end

local function inMelee()
    local r = Engine.getRange and Engine.getRange("target") or 999
    return r <= MELEE_RANGE
end

local function rdy(id)
    return id and U.ready(id) and U.usable(id)
end

local function APLCallback_Enh()
    if not U.targetValid() then return 6603 end

    local aoe       = U.aoe()                                  -- 近战默认 9.9 码
    local msw       = select(2, U.buff(AuraId.MaelstromWeapon)) -- 漩涡武器层数
    local lsStacks  = select(2, U.buff(AuraId.LightningShield)) -- 闪电护盾层数
    local fsRemain  = U.debuff(AuraId.FlameShockDot)            -- 烈焰震击剩余
    local melee     = inMelee()

    -- 0. 闪电护盾兜底(无盾先补, 否则无泄层来源)
    if U.buff(AuraId.LightningShield) <= 0 and rdy(SpellId.LightningShield) then
        return SpellId.LightningShield
    end

    -- 1. 爆发: 升腾(CD就绪即开, 与野性狼魂/风暴之鞭同窗口)
    if config.autoBurst and U.known(SpellId.Ascendance) and rdy(SpellId.Ascendance) then
        return SpellId.Ascendance
    end

    -- 2. 野性狼魂: 爆发窗口CD就绪
    if config.autoBurst and U.known(SpellId.FeralSpirit) and rdy(SpellId.FeralSpirit) then
        return SpellId.FeralSpirit
    end

    -- 3. 风暴之鞭图腾(风系团队增益): 战斗中CD就绪即铺
    if U.known(SpellId.StormlashTotem) and rdy(SpellId.StormlashTotem)
        and UnitAffectingCombat("player") then
        return SpellId.StormlashTotem
    end

    -- 4. 风暴打击: 卡CD(近战距离内)
    if melee and rdy(SpellId.Stormstrike) then
        return SpellId.Stormstrike
    end

    -- 5. 闪电护盾满 7 层: 大地震击提前泄层(避免层数溢出浪费)
    if lsStacks >= LS_FULL and rdy(SpellId.EarthShock) then
        return SpellId.EarthShock
    end

    -- 6. 熔岩猛击: CD就绪(近战距离内, 传播烈焰震击)
    if melee and rdy(SpellId.LavaLash) then
        return SpellId.LavaLash
    end

    -- 7. 元素释放: CD就绪(接烈焰震击增伤)
    if U.known(SpellId.UnleashElements) and rdy(SpellId.UnleashElements) then
        return SpellId.UnleashElements
    end

    -- 8. 烈焰震击保持: 按剩余跳数刷新
    if U.dotRefresh(fsRemain, FS_DURATION, FS_TICKS, FS_LEAD) then
        return SpellId.FlameShock
    end

    -- 9. 漩涡武器满 5 层: 瞬发电系(不足 5 层不打闪电箭); 3+ 目标闪电链
    if msw >= MW_FULL then
        if config.useChainLightning and aoe >= AOE_CHAIN then
            return SpellId.ChainLightning
        end
        return SpellId.LightningBolt
    end

    -- 10. 火焰新星: 3+目标且目标有烈焰震击(熔岩猛击已扩散)
    if config.useFireNova and aoe >= AOE_NOVA and fsRemain > 0 and melee
        and rdy(SpellId.FireNova) then
        return SpellId.FireNova
    end

    -- 11. 灼热图腾维持(无火系图腾)
    if not fireTotemActive() and rdy(SpellId.SearingTotem) then
        return SpellId.SearingTotem
    end

    -- 12. 回蓝: 法力过低时萨满之怒
    if U.pct(0) < MANA_RAGE and rdy(SpellId.ShamanisticRage) then
        return SpellId.ShamanisticRage
    end

    -- 13. 填充大地震击(未满 7 层时作为过渡, 与高手手打一致)
    if rdy(SpellId.EarthShock) then
        return SpellId.EarthShock
    end
    return 6603
end

HuaGuDuo.APL_Enh = {
    enabled = true,
    ActionList = ActionList,
    Callback = rangeGuard(APLCallback_Enh),
    Name = "增强萨满",
    config = config,
    Specials = {
        { 9000001, "爆发(升腾/野性狼魂)", "auto" },
    },
    debug = function()
        return string.format("漩涡武器=%d层 | 闪电护盾=%d层 | 风暴打击CD=%.1fs | 熔岩猛击CD=%.1fs | 烈焰震击DoT=%.1fs | 升腾CD=%.1fs | AOE=%d",
            select(2, U.buff(AuraId.MaelstromWeapon)),
            select(2, U.buff(AuraId.LightningShield)),
            Engine.getSpellCD(SpellId.Stormstrike),
            Engine.getSpellCD(SpellId.LavaLash),
            U.debuff(AuraId.FlameShockDot),
            Engine.getSpellCD(SpellId.Ascendance),
            U.aoe())
    end,
}
HuaGuDuo.APL_Enh.key = "SHAMAN:ENHANCEMENT"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.SHAMAN = HuaGuDuo.APLs.SHAMAN or {}
HuaGuDuo.APLs.SHAMAN.ENHANCEMENT = HuaGuDuo.APL_Enh
return HuaGuDuo.APL_Enh
