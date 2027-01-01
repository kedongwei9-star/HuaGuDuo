--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
--[[
  奥术法师 Arcane APL (MoP 5.5.4 / 深调优: 统一走公共判定层 HGD_APLUtil)
  循环来源: 5.5.4数据/MAGE.md §一 + 社区模板/MageArcane.lua
  优先级(单/双目标): 奥强爆发 -> 时光倒流 -> 唤醒(法力<30%) -> 炸弹按跳刷新
                     -> 飞弹速射(有 proc 即放) -> 4层低蓝弹幕泄层 -> 奥术冲击填充
  多目标: 3+ 魔爆术叠层, 满 4 层弹幕倾泻; 法力<10% 强制弹幕+唤醒, 禁止奥术冲击
  移动: 奥术弹幕(瞬发) > 火焰冲击(天赋) > 弹幕兜底
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Arcane then return HuaGuDuo.APL_Arcane end

local Engine = HuaGuDuo.Engine
local U = HuaGuDuo.APLUtil

local config = {
    autoBurst     = true,  -- 奥强爆发总开关
    useAlterTime  = true,  -- 时光倒流窗口
    useMirrorImage = true, -- 镜像
}

local HGDParam = { config = config }

-- 阈值常量(文件内常量, 不新增用户开关)
local MANA_EVO     = 30    -- 法力低于 30% 使用唤醒
local MANA_CRIT    = 10    -- 法力低于 10% 强制弹幕/唤醒, 绝不再推奥术冲击
local MANA_BARRAGE = 35    -- 4 层且法力低于 35% 用弹幕泄层
local MANA_AOE     = 20    -- 多目标魔爆术的法力下限
local CHARGE_CAP   = 4     -- 奥术充能上限(天赋扩展时按 4 层保守判定)
local BOMB_LEAD    = 0.5   -- 炸弹刷新提前量(瞬发, 只留排队窗口)

-- 技能ID (5.5.4数据/MAGE.md §一 + hekili MageArcane.lua)
local SpellId = {
    ArcaneBlast    = 30451,  -- 奥术冲击
    ArcaneMissiles = 5143,   -- 奥术飞弹
    ArcaneBarrage  = 44425,  -- 奥术弹幕
    ArcanePower    = 12042,  -- 奥术强化
    Evocation      = 12051,  -- 唤醒
    LivingBomb     = 44457,  -- 活体炸弹
    NetherTempest  = 114923, -- 虚空风暴 (90级天赋可选)
    AlterTime      = 108978, -- 时光倒流 (MoP 全专精共用ID)
    MirrorImage    = 55342,  -- 镜像
    ArcaneExplosion = 1449,  -- 魔爆术 (多目标叠层)
    FireBlast      = 2136,   -- 火焰冲击 (天赋时的移动瞬发)
}

local AuraId = {
    ArcaneCharge   = 36032,  -- 奥术充能 玩家Buff (0-4层)
    MissilesRapid  = 79684,  -- 飞弹速射 候选ID之一
    MissilesRapid2 = 79683,  -- 飞弹速射 候选ID之二(客户端版本差异)
    ArcanePower    = 12042,  -- 奥术强化 玩家Buff
    LivingBombDot  = 44457,  -- 活体炸弹 目标DoT
    NetherTempestDot = 114923,
}

-- 爆发宏 (§3 模板)
local burstDb = HuaGuDuoDB
local burstMacroOn = not (burstDb and burstDb.autoBurst == false)
local BurstMacroBody = "/cqs\n"
if burstMacroOn then
    BurstMacroBody = BurstMacroBody .. "/cast 奥术强化\n"
    if config.useMirrorImage then
        BurstMacroBody = BurstMacroBody .. "/cast 镜像\n"
    end
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("奥术强化") },
    { SpellId.ArcanePower,   "spell", "奥术强化" },
    { SpellId.AlterTime,     "spell", "时光倒流" },
    { SpellId.MirrorImage,   "spell", "镜像" },
    { SpellId.Evocation,      "spell", "唤醒" },
    { SpellId.LivingBomb,    "spell", "活体炸弹" },
    { SpellId.NetherTempest, "spell", "虚空风暴" },
    { SpellId.ArcaneMissiles,"spell", "奥术飞弹" },
    { SpellId.ArcaneExplosion,"spell", "魔爆术" },
    { SpellId.FireBlast,     "spell", "火焰冲击" },
    { SpellId.ArcaneBarrage, "spell", "奥术弹幕" },
    { SpellId.ArcaneBlast,   "spell", "奥术冲击" },
    { 6603, "macro", "/startattack" },
}

local function APLCallback_Arcane()
    if not U.targetValid() then return 6603 end

    local _, chargeStacks = U.buff(AuraId.ArcaneCharge)
    local mr1 = U.buff(AuraId.MissilesRapid)
    local mr2 = U.buff(AuraId.MissilesRapid2)
    local hasMissiles = (mr1 > 0) or (mr2 > 0)
    local apRemain    = U.buff(AuraId.ArcanePower)
    local manaPct     = U.pct(0)
    local aoe         = U.aoe(30)

    local NextSpellID = 6603

    for i = 1, 1 do
        -- 1) 奥术强化爆发宏(含种族/饰品/药水动态段); CD/GCD 未好不重复推荐
        --[2026-12-30 APL审计: 补 known 门 —— 未学奥术强化(低等级/非奥术)时 GetSpellCooldown 恒 0,
        -- 条件恒真会把循环锁在爆发宏上(/cqs 首行被 Executor 判为必定可施放)]
        if config.autoBurst and apRemain <= 0 and U.known(SpellId.ArcanePower)
           and U.ready(SpellId.ArcanePower) then
            NextSpellID = burstMacroOn and 9000001 or SpellId.ArcanePower
            break
        end

        -- 2) 时光倒流: 天赋存在且奥强窗口内、CD 与 GCD 都好时才用
        if config.useAlterTime and apRemain > 0 and U.known(SpellId.AlterTime)
           and U.ready(SpellId.AlterTime) then
            NextSpellID = SpellId.AlterTime
            break
        end

        -- 3) 法力枯竭(资源门): 先弹幕泄层, 再唤醒; 绝不再推荐奥术冲击
        if manaPct < MANA_CRIT then
            if chargeStacks > 0 and U.ready(SpellId.ArcaneBarrage) then
                NextSpellID = SpellId.ArcaneBarrage
            elseif U.ready(SpellId.Evocation) then
                NextSpellID = SpellId.Evocation
            elseif U.usable(SpellId.ArcaneBarrage) then
                NextSpellID = SpellId.ArcaneBarrage
            else
                NextSpellID = 6603
            end
            break
        end

        -- 4) 唤醒: 法力 < 30% 立即回蓝(读条期间靠公共层判定 GCD)
        if manaPct < MANA_EVO and U.ready(SpellId.Evocation) then
            NextSpellID = SpellId.Evocation
            break
        end

        -- 5) 炸弹/虚空风暴: 按剩余跳数刷新, 禁止提前覆盖
        if aoe >= 3 then
            if U.known(SpellId.LivingBomb)
               and U.dotRefresh(U.debuff(AuraId.LivingBombDot), 12, 4, BOMB_LEAD) then
                NextSpellID = SpellId.LivingBomb
                break
            end
        else
            if U.known(SpellId.NetherTempest)
               and U.dotRefresh(U.debuff(AuraId.NetherTempestDot), 12, 12, BOMB_LEAD) then
                NextSpellID = SpellId.NetherTempest
                break
            end
            if U.known(SpellId.LivingBomb)
               and U.dotRefresh(U.debuff(AuraId.LivingBombDot), 12, 4, BOMB_LEAD) then
                NextSpellID = SpellId.LivingBomb
                break
            end
        end

        -- 6) 飞弹速射: 有 proc 立即放(不消耗充能, 层数越高收益越大)
        if hasMissiles and U.usable(SpellId.ArcaneMissiles) then
            NextSpellID = SpellId.ArcaneMissiles
            break
        end

        -- 7) 多目标(3+): 满 4 层先弹幕倾泻, 否则魔爆术叠层
        if aoe >= 3 then
            if chargeStacks >= CHARGE_CAP and U.ready(SpellId.ArcaneBarrage) then
                NextSpellID = SpellId.ArcaneBarrage
            else
                NextSpellID = SpellId.ArcaneExplosion
            end
            break
        end

        -- 8) 移动: 弹幕(瞬发) > 火焰冲击(天赋) > 弹幕兜底; 不推荐读条技
        if U.moving() then
            if chargeStacks > 0 and U.ready(SpellId.ArcaneBarrage) then
                NextSpellID = SpellId.ArcaneBarrage
            elseif U.known(SpellId.FireBlast) and U.ready(SpellId.FireBlast) then
                NextSpellID = SpellId.FireBlast
            elseif U.usable(SpellId.ArcaneBarrage) then
                NextSpellID = SpellId.ArcaneBarrage
            else
                NextSpellID = SpellId.ArcaneExplosion
            end
            break
        end

        -- 9) 4 层 + 法力偏低: 弹幕泄层(溢出门提前泄, 不留空层)
        if chargeStacks >= CHARGE_CAP and manaPct < MANA_BARRAGE
           and U.ready(SpellId.ArcaneBarrage) then
            NextSpellID = SpellId.ArcaneBarrage
            break
        end

        -- 10) 单体填充: 奥术冲击叠层
        NextSpellID = SpellId.ArcaneBlast
        break
    end

    return NextSpellID
end

HuaGuDuo.APL_Arcane = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Arcane,
    Name = "奥术法师",
    config = config,
    Specials = {
        { 9000001, "爆发(奥术强化)", "auto" },
    },
    debug = function()
        local _, cs = U.buff(AuraId.ArcaneCharge)
        local mr1 = U.buff(AuraId.MissilesRapid)
        local mr2 = U.buff(AuraId.MissilesRapid2)
        return string.format("充能=%d层 | 飞弹速射=%s | 炸弹=%.1fs | 奥强CD=%.1fs | 法力=%.0f%%",
            cs, ((mr1 > 0) or (mr2 > 0)) and "ON" or "off",
            U.debuff(AuraId.LivingBombDot),
            Engine.getSpellCD(SpellId.ArcanePower),
            U.pct(0))
    end,
}
HuaGuDuo.APL_Arcane.key = "MAGE:ARCANE"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MAGE = HuaGuDuo.APLs.MAGE or {}
HuaGuDuo.APLs.MAGE.ARCANE = HuaGuDuo.APL_Arcane
return HuaGuDuo.APL_Arcane
