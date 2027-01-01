--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
local Engine = HuaGuDuo.Engine  -- 引擎引用(防加载期/函数内裸引用nil)
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]
--[[
  踏风武僧 APL (MoP 5.5.4 / 社区模板 正版 mists 数据 + 社区 5.4 标准循环)
  循环来源: 社区模板/apls_simc/MonkWindwalker.simc
            + 5.5.4数据/MONK.md (ID/译名权威)
            + 社区模板/MonkWindwalker.lua (AuraID 核实)
  核心: 猛虎之力(TigerPower)100%覆盖; 旭日东升踢(RSK)CD好就打(目标+20%易伤);
        怒雷破(FoF)在猛虎之力+RSK易伤双buff时引导; 连击突破(ComboBreaker)免费技优先;
        虎眼酒>=10层开爆发; 能量/真气管理; AOE 旋火腿(SpinningCraneKick)。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_WW then return HuaGuDuo.APL_WW end
local U = HuaGuDuo.APLUtil

-- 本地配置 (APL 自定义开关)
local config = {
    autoBurst      = true,   -- 专精爆发总开关(必含,默认 true;与 Loader BurstDefs 绑定)
    smartAOE       = true,   -- 多目标旋火腿 (默认开)
    tigerBrewStacks= 10,     -- 虎眼酒爆发层数阈值(对齐FoF/饰品/英雄窗)
}

local HGDParam = { config = config }

-- 技能ID表 (来自 5.5.4数据/MONK.md + hekili mists MonkWindwalker.lua 交叉核对)
local SpellId = {
    Jab              = 100780, -- 贯拳 (产真气)
    TigerPalm        = 100787, -- 猛虎掌 (上猛虎之力,1真气)
    BlackoutKick     = 100784, -- 幻灭踢 (2真气消耗)
    RisingSunKick    = 107428, -- 旭日东升踢 (CD核心,目标+20%受伤易伤)
    FistsOfFury      = 120086, -- 怒雷破 (引导,正面3y; MoP 5.4 ID)
    ExpelHarm        = 115072, -- 移花接木 (产真气+自疗)
    TouchOfDeath     = 115080, -- 轮回之触 (斩杀型爆发)
    TigereyeBrew     = 116740, -- 虎眼酒(主动技,消耗层数+6%/层伤害)
    EnergizingBrew   = 115288, -- 活力之雾 (能量爆发)
    InvokeXuen       = 123904, -- 召唤白虎雪怒 (3min CD召雪怒45s)
    ChiBrew          = 115399, -- 真气酒 (瞬间给真气)
    ChiWave          = 115098, -- 真气波 (天赋伤害技)
    ChiBurst         = 123986, -- 真气爆裂 (天赋AOE)
    StormEarthFire   = 137639, -- 风火雷电 (3+目标分身爆发)
    SpinningCraneKick= 101546, -- 旋火腿(AOE,扫堂腿)
    AutoAttack       = 6603,   -- 平砍占位(勿改)
    BurstPlaceholder = 9000001,-- 爆发宏占位(勿改)
}

-- 光环ID表
local AuraId = {
    TigerPower       = 125359, -- 猛虎之力(破甲buff,猛虎掌施加20s) PLAYER [hekili pack 核实]
    TigereyeStacks   = 125195, -- 虎眼酒(层数counter,耗真气累积) PLAYER
    TigereyeActive   = 116740, -- 虎眼酒(激活增伤,+6%/层15s) PLAYER
    RisingSunKick    = 130320, -- 旭日东升踢(目标+20%受伤易伤debuff) TARGET [hekili pack 核实]
    ComboBreakerBok  = 116767, -- 连击突破(免费幻灭踢) PLAYER [hekili pack 核实]
    ComboBreakerTp   = 116768, -- 连击突破(免费猛虎掌) PLAYER [hekili pack 核实]
    StormEarthFire   = 137639, -- 风火雷电激活buff
}

-- 阈值常量 (中文注释)
local TOUCH_DEATH_HP = 10   -- 轮回之触斩杀血量阈值(%)
local TIGER_POWER_SAFE = 4  -- 怒雷破前猛虎之力至少剩余秒数
local AOE_SCK = 3           -- 3+目标旋火腿
local AOE_SEF = 3           -- 3+目标风火雷电
local ENERGY_BREW = 35      -- 活力之雾低能量门
local CHI_RSK = 2           -- 旭日东升踢真气门
local CHI_FOF = 3           -- 怒雷破真气门

-- 爆发宏: 专精爆发(召唤白虎雪怒)由 autoBurst 控制; 种族/饰品/药水由引擎动态段按玩家实际生成
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 召唤白虎雪怒\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { SpellId.TigerPalm,        "spell", "猛虎掌" },
    { SpellId.BlackoutKick,     "spell", "幻灭踢" },
    { SpellId.RisingSunKick,    "spell", "旭日东升踢" },
    { SpellId.FistsOfFury,      "spell", "怒雷破" },
    { SpellId.Jab,              "spell", "贯拳" },
    { SpellId.ExpelHarm,        "spell", "移花接木" },
    { SpellId.TouchOfDeath,     "spell", "轮回之触" },
    { SpellId.TigereyeBrew,     "spell", "虎眼酒" },
    { SpellId.EnergizingBrew,   "spell", "活力之雾" },
    { SpellId.InvokeXuen,       "spell", "召唤白虎雪怒" },
    { SpellId.ChiBrew,         "spell", "真气酒" },
    { SpellId.ChiWave,          "spell", "真气波" },
    { SpellId.ChiBurst,         "spell", "真气爆裂" },
    { SpellId.StormEarthFire,   "spell", "风火雷电" },
    { SpellId.SpinningCraneKick,"spell", "旋火腿" },
    { SpellId.BurstPlaceholder, "macro", BurstMacroBody, GetSpellTexture("召唤白虎雪怒") },
    { SpellId.AutoAttack,       "macro", "/startattack" },
}

-- ==================== 主回调函数 ====================
local function APLCallback_WindwalkerMonk()
    local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
    local gcdRemain = Engine.getSpellCD(61304) or 0

    -- 边界兜底: 无有效目标直接平砍
    if not UnitExists("target") or not UnitCanAttack("player", "target") then
        return SpellId.AutoAttack
    end

    -- 引导怒雷破期间保持引导(不被其他技能抢打断)
    if UnitChannelInfo and UnitChannelInfo("player") == "怒雷破" then
        return SpellId.FistsOfFury
    end

    local NextSpellID = SpellId.AutoAttack
    local hpct = U.hpPct()

    for i = 1, 1 do
        local cd = function(id)
            return math.max(0, (Engine.getSpellCD(id) or 999) - gcdRemain)
        end

        local energy = U.energy()
        local chi = U.chi()
        local aoeCount = U.aoe()

        -- 玩家buff剩余
        local tpRem = U.buff(AuraId.TigerPower)
        local brewActive = U.buff(AuraId.TigereyeActive) > 0
        local bokRem = U.buff(AuraId.ComboBreakerBok)
        local tpCBRem = U.buff(AuraId.ComboBreakerTp)
        local sefActive = U.buff(AuraId.StormEarthFire) > 0
        -- 虎眼酒层数(125195 是堆叠counter, 返回 (剩余,层数))
        local _, brewStacks = U.buff(AuraId.TigereyeStacks)
        brewStacks = brewStacks or 0
        -- 目标 RSK 易伤debuff
        local rskDebuff = U.debuff(AuraId.RisingSunKick)

        -- 1) 猛虎之力100%覆盖: buff断或<=3s -> 猛虎掌(且有真气)
        if tpRem <= 3 and chi >= 1 and cd(SpellId.TigerPalm) <= win then
            NextSpellID = SpellId.TigerPalm; break
        end

        -- 2) 虎眼酒爆发: 层数>=10且当前未激活增伤 -> 开酒
        if brewStacks >= config.tigerBrewStacks and not brewActive and cd(SpellId.TigereyeBrew) <= win then
            NextSpellID = SpellId.TigereyeBrew; break
        end

        -- 3) 召唤雪怒(爆发CD, 对齐虎眼酒窗口)
        if config.autoBurst and U.known(SpellId.InvokeXuen) and cd(SpellId.InvokeXuen) <= win then
            NextSpellID = SpellId.InvokeXuen; break
        end

        -- 4) 轮回之触: 真实斩杀阈值(目标<=10%血)且CD就绪
        if hpct <= TOUCH_DEATH_HP and cd(SpellId.TouchOfDeath) <= win and Engine.isUsable(SpellId.TouchOfDeath) then
            NextSpellID = SpellId.TouchOfDeath; break
        end

        -- 5) 旭日东升踢: CD好就打(chi>=2, 维持目标+20%易伤)
        if cd(SpellId.RisingSunKick) <= win and chi >= CHI_RSK and Engine.isUsable(SpellId.RisingSunKick) then
            NextSpellID = SpellId.RisingSunKick; break
        end

        -- 6) 怒雷破: 真气>=3且猛虎之力安全; RSK易伤在场或RSK在CD时引导
        if cd(SpellId.FistsOfFury) <= win and chi >= CHI_FOF
            and tpRem > TIGER_POWER_SAFE and Engine.isUsable(SpellId.FistsOfFury)
            and (rskDebuff > 0 or cd(SpellId.RisingSunKick) > win) then
            NextSpellID = SpellId.FistsOfFury; break
        end

        -- 7) 连击突破(免费)优先: 免费幻灭踢(不消耗真气, 不要求chi>=2)
        if bokRem > 0 and cd(SpellId.BlackoutKick) <= win then
            NextSpellID = SpellId.BlackoutKick; break
        end

        -- 8) 连击突破(免费)优先: 免费猛虎掌(同时维持猛虎之力)
        if tpCBRem > 0 and cd(SpellId.TigerPalm) <= win then
            NextSpellID = SpellId.TigerPalm; break
        end

        -- 9) 风火雷电: 3+目标且未激活, 与虎眼酒窗口对齐
        if config.autoBurst and aoeCount >= AOE_SEF and not sefActive and U.known(SpellId.StormEarthFire)
            and cd(SpellId.StormEarthFire) <= win then
            NextSpellID = SpellId.StormEarthFire; break
        end

        -- 10) 真气波/真气爆裂(天赋伤害技, CD好就用)
        if U.known(SpellId.ChiWave) and cd(SpellId.ChiWave) <= win and Engine.isUsable(SpellId.ChiWave) then
            NextSpellID = SpellId.ChiWave; break
        end
        if aoeCount >= 2 and U.known(SpellId.ChiBurst) and cd(SpellId.ChiBurst) <= win and Engine.isUsable(SpellId.ChiBurst) then
            NextSpellID = SpellId.ChiBurst; break
        end

        -- 11) AOE(>=3目标): 旋火腿替代单体填充(chi>=2)
        if config.smartAOE and aoeCount >= AOE_SCK and chi >= CHI_RSK and cd(SpellId.SpinningCraneKick) <= win
            and Engine.isUsable(SpellId.SpinningCraneKick) then
            NextSpellID = SpellId.SpinningCraneKick; break
        end

        -- 12) 幻灭踢泄真气(chi>=2, 真气不足不推荐终结技)
        if chi >= CHI_RSK and cd(SpellId.BlackoutKick) <= win and Engine.isUsable(SpellId.BlackoutKick) then
            NextSpellID = SpellId.BlackoutKick; break
        end

        -- 13) 真气<=2 -> 贯拳产真气
        if chi <= CHI_RSK and cd(SpellId.Jab) <= win and Engine.isUsable(SpellId.Jab) then
            NextSpellID = SpellId.Jab; break
        end

        -- 14) 能量低 -> 活力之雾
        if energy <= ENERGY_BREW and cd(SpellId.EnergizingBrew) <= win and Engine.isUsable(SpellId.EnergizingBrew) then
            NextSpellID = SpellId.EnergizingBrew; break
        end

        break
    end

    return NextSpellID
end

HuaGuDuo.APL_WW = {
    enabled = true,
    ActionList = ActionList,
    Callback = rangeGuard(APLCallback_WindwalkerMonk),
    Name = "踏风武僧",
    config = config,
    Specials = {
        { SpellId.BurstPlaceholder, "爆发(召唤白虎雪怒)", "auto" },
    },
    debug = function()
        local function gbf(id)
            local r, s = Engine.getBuff("player", id, "HELPFUL|PLAYER")
            return (r and math.floor(r) or "nil") .. "/" .. tostring(s or "nil")
        end
        local function gdf(id)
            local r = Engine.getDebuff("target", id, "HARMFUL|PLAYER")
            return r and math.floor(r) or "nil"
        end
        return string.format("能量=%s/%s 真气=%s/%s 猛虎之力=%s 虎眼酒层数=%s RSK易伤=%s 免费踢=%s 免费掌=%s",
            tostring(UnitPower("player", 3) or 0), tostring(UnitPowerMax("player", 3) or 0),
            tostring(UnitPower("player", 12) or 0), tostring(UnitPowerMax("player", 12) or 0),
            gbf(AuraId.TigerPower), gbf(AuraId.TigereyeStacks),
            gdf(AuraId.RisingSunKick), gbf(AuraId.ComboBreakerBok), gbf(AuraId.ComboBreakerTp))
    end,
}
HuaGuDuo.APL_WW.key = "MONK:WINDWALKER"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MONK = HuaGuDuo.APLs.MONK or {}
HuaGuDuo.APLs.MONK.WINDWALKER = HuaGuDuo.APL_WW
return HuaGuDuo.APL_WW
