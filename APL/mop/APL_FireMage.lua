--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
--[[
  火焰法师 Fire APL (MoP 5.5.4 / 深调优: 统一走公共判定层 HGD_APLUtil)
  循环来源: 5.5.4数据/MAGE.md §二 + 社区模板/MageFire.lua
  优先级: 炽热急速瞬发炎爆 -> 燃烧(炎爆落地后点燃池峰值) -> 热力迸发炼狱冲击
          -> 活体炸弹按爆炸节奏补 -> 多目标烈焰风暴/炼狱冲击传染 -> 火球填充
  燃烧口径: 不在"有热力迸发"时开; 仅在"炽热急速炎爆已落地且炽热急速已消耗"的窗口开,
           再用炼狱冲击传染炸弹, 与手打点燃池节奏一致。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Fire then return HuaGuDuo.APL_Fire end

local Engine = HuaGuDuo.Engine
local U = HuaGuDuo.APLUtil

local config = {
    autoBurst = true,    -- 燃烧爆发总开关
    useScorchMoving = true, -- 移动时灼烧补易伤
}

local HGDParam = { config = config }

-- 阈值常量(文件内常量, 不新增用户开关)
local PYRO_LAND     = 0.8   -- 瞬发炎爆落地约 0.8s(GCD 内)
local COMBUST_WIN   = 3.0   -- 炎爆落地后燃烧窗口(超时视为点燃池已衰)
local BOMB_DURATION = 12    -- 活体炸弹持续
local BOMB_TICKS    = 12    -- 活体炸弹跳刀(每 1s 一跳)
local BOMB_TAIL     = 0.5   -- 只允许到期爆炸后的 0.5s 内补(禁止覆盖爆炸伤害)
local AOE_FLAME     = 4     -- 4+ 目标烈焰风暴
local AOE_SPREAD    = 2     -- 2+ 目标炼狱冲击传染

-- 技能ID (5.5.4数据/MAGE.md §二 + hekili MageFire.lua)
local SpellId = {
    Fireball     = 133,    -- 火球术
    Pyroblast    = 11366,  -- 炎爆术
    Scorch      = 2948,   -- 灼烧
    FireBlast   = 2136,  -- 火焰冲击
    Combustion  = 11129,  -- 燃烧
    LivingBomb  = 44457,  -- 活体炸弹
    DragonsBreath = 31661, -- 龙息术
    Flamestrike = 2120,    -- 烈焰风暴 (多目标)
    InfernoBlast = 108853, -- 炼狱冲击 (热力迸发转炽热急速, 多目标传染DoT)
}

local AuraId = {
    HotStreak   = 48108,  -- 炽热急速 玩家Buff (下一炎爆瞬发) (社区模板实证)
    HeatingUp   = 48107,  -- 热力迸发 玩家Buff (社区模板实证; research标48109)
    LivingBombDot = 44457,
    CombustionDot = 11129,
}

-- 爆发宏 (§3 模板)
local burstDb = HuaGuDuoDB
local burstMacroOn = not (burstDb and burstDb.autoBurst == false)
local BurstMacroBody = "/cqs\n"
if burstMacroOn then
    BurstMacroBody = BurstMacroBody .. "/cast 燃烧\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("燃烧") },
    { SpellId.Combustion,  "spell", "燃烧" },
    { SpellId.LivingBomb, "spell", "活体炸弹" },
    { SpellId.Pyroblast,   "spell", "炎爆术" },
    { SpellId.Scorch,      "spell", "灼烧" },
    { SpellId.Flamestrike, "macro", "/cast [@cursor] " .. (GetSpellInfo(SpellId.Flamestrike) or "烈焰风暴") }, -- 地面指向技
    { SpellId.InfernoBlast,"spell", "炼狱冲击" },
    { SpellId.FireBlast,   "spell", "火焰冲击" },
    { SpellId.Fireball,    "spell", "火球术" },
    { 6603, "macro", "/startattack" },
}

-- 燃烧窗口状态: 记录"炽热急速炎爆"推荐时刻, 炎爆落地且炽热急速被消耗后才开燃烧
local Combust = { pyroAt = 0 }

-- 活体炸弹: 只在爆炸后补(remain<=0 的边界), 用 dotRefresh 兜住判定口径
local function bombNeedsRefresh()
    if not U.known(SpellId.LivingBomb) then return false end
    local remain = U.debuff(AuraId.LivingBombDot)
    return remain <= BOMB_TAIL
        and U.dotRefresh(remain, BOMB_DURATION, BOMB_TICKS, 0)
end

local function APLCallback_Fire()
    if not U.targetValid() then return 6603 end

    local hot     = U.buff(AuraId.HotStreak)
    local heating = U.buff(AuraId.HeatingUp)
    local lbRemain = U.debuff(AuraId.LivingBombDot)
    local aoe     = U.aoe(30)
    local now     = GetTime()

    local NextSpellID = 6603

    for i = 1, 1 do
        -- 1) 炽热急速: 瞬发炎爆最高优先, 并记录落地时刻供燃烧窗口使用
        if hot > 0 then
            Combust.pyroAt = now
            NextSpellID = SpellId.Pyroblast
            break
        end

        -- 2) 燃烧: 仅"炎爆已落地 + 炽热急速已消耗"的点燃池峰值窗口开(走爆发宏)
        if config.autoBurst and U.ready(SpellId.Combustion)
           and Combust.pyroAt > 0
           and (now - Combust.pyroAt) >= PYRO_LAND
           and (now - Combust.pyroAt) <= COMBUST_WIN then
            Combust.pyroAt = 0
            NextSpellID = burstMacroOn and 9000001 or SpellId.Combustion
            break
        end

        -- 3) 热力迸发: 炼狱冲击必爆转炽热急速(手打核心节奏)
        if heating > 0 and U.known(SpellId.InfernoBlast) and U.ready(SpellId.InfernoBlast) then
            NextSpellID = SpellId.InfernoBlast
            break
        end

        -- 4) 活体炸弹: 到期爆炸后再补, 禁止提前覆盖
        if bombNeedsRefresh() then
            NextSpellID = SpellId.LivingBomb
            break
        end

        -- 5) 多目标(4+): 烈焰风暴
        if aoe >= AOE_FLAME then
            NextSpellID = SpellId.Flamestrike
            break
        end

        -- 6) 多目标(2~3): 炼狱冲击传染活体炸弹(炸弹已在场才传染)
        if aoe >= AOE_SPREAD and lbRemain > 0
           and U.known(SpellId.InfernoBlast) and U.ready(SpellId.InfernoBlast) then
            NextSpellID = SpellId.InfernoBlast
            break
        end

        -- 7) 移动: 灼烧(可移动施放) > 火焰冲击(天赋) > 灼烧兜底
        if U.moving() then
            if config.useScorchMoving then
                NextSpellID = SpellId.Scorch
            elseif U.known(SpellId.FireBlast) and U.ready(SpellId.FireBlast) then
                NextSpellID = SpellId.FireBlast
            else
                NextSpellID = SpellId.Scorch
            end
            break
        end

        -- 8) 填充: 火球术
        NextSpellID = SpellId.Fireball
        break
    end

    return NextSpellID
end

HuaGuDuo.APL_Fire = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Fire,
    Name = "火焰法师",
    config = config,
    Specials = {
        { 9000001, "爆发(燃烧)", "auto" },
    },
    debug = function()
        return string.format("炽热急速=%.1fs | 热力迸发=%.1fs | 炸弹=%.1fs | 燃烧CD=%.1fs | 炎爆落地=%.1fs",
            U.buff(AuraId.HotStreak),
            U.buff(AuraId.HeatingUp),
            U.debuff(AuraId.LivingBombDot),
            Engine.getSpellCD(SpellId.Combustion),
            Combust.pyroAt > 0 and (GetTime() - Combust.pyroAt) or 0)
    end,
}
HuaGuDuo.APL_Fire.key = "MAGE:FIRE"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MAGE = HuaGuDuo.APLs.MAGE or {}
HuaGuDuo.APLs.MAGE.FIRE = HuaGuDuo.APL_Fire
return HuaGuDuo.APL_Fire
