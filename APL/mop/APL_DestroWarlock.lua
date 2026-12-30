--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
--[[
  毁灭术 Destruction APL（MoP 5.5.4 / 深调优: 统一走公共判定层 HGD_APLUtil）
  循环来源: 5.5.4数据/WARLOCK.md 毁灭系优先级 + 社区模板/WarlockDestruction.lua
  核心: 献祭保持 -> 燃烧(Conflagrate=17962)按充能且不溢出逆流 -> 余烬将满先混乱之箭
         -> <=20% 暗影灼烧斩杀; 3+ 火焰之雨; 2+ 浩劫复制; 移动邪焰; 烧尽填充
  余烬门控(>=3.5 必泄, <1 禁止推荐混乱之箭/暗影灼烧)。
  纠偏: MoP 无 Demon Soul, 爆发为 Dark Soul: Instability=113858(黑暗灵魂:不稳)。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Destro then return HuaGuDuo.APL_Destro end

local Engine = HuaGuDuo.Engine
local U = HuaGuDuo.APLUtil

-- 本地配置
local config = {
    autoBurst = true,   -- 专精爆发总开关（黑暗灵魂:不稳 + 种族/药水/饰品）
    autoCurse = false,   -- 元素诅咒（仅在团队由你负责时开启）
    autoHavoc = false,   -- 浩劫（多目标 cleave 时开启，复制单体技到副目标）
}

local HGDParam = { config = config }

-- 阈值常量(文件内常量, 不新增用户开关)
local EMBER_MAX      = 4     -- 燃烧余烬上限
local EMBER_DUMP     = 3.5   -- 余烬溢出门(>=3.5 必须先混乱之箭)
local IMMOLATE_LEAD  = 0.6   -- 献祭刷新提前量
local EXECUTE_HP     = 20    -- 暗影灼烧斩杀线
local BACKDRAFT_CAP  = 2     -- 逆流层数达到 2 时不再打燃烧(避免溢出)
local AOE_RAIN       = 3     -- 3+ 目标火焰之雨
local AOE_HAVOC      = 2     -- 2+ 目标浩劫复制
local MANA_TAP       = 25    -- 生命分流的法力下限

-- 技能ID表（全部来自 5.5.4数据/WARLOCK.md 毁灭系 + 社区模板 包核对）
local SpellId = {
    Immolate        = 348,    -- 献祭（DoT，保持）
    Incinerate      = 29722,  -- 烧尽（填充攒余烬）
    Conflagrate     = 17962,  -- 燃烧（打逆流 Backdraft 加速）
    ChaosBolt       = 116858, -- 混乱之箭（必爆，泄燃烧余烬核心）
    Shadowburn      = 17877,  -- 暗影灼烧（<=20% 斩杀）
    RainOfFire      = 5740,   -- 火焰之雨（AOE 铺地）
    Havoc           = 80240,  -- 浩劫（副目标复制单体技）
    DarkSoulInstability = 113858, -- 黑暗灵魂:不稳（+30%暴击20s，专精爆发）
    FelFlame        = 77799,  -- 邪焰（移动填充；A1: 77779 不是邪焰，全树统一 77799）
    CurseElements   = 1490,   -- 元素诅咒
    SummonDoomguard = 18540,   -- 召唤末日守卫
    LifeTap         = 1454,   -- 生命分流
}

-- 光环ID表
local AuraId = {
    Immolate        = 348,    -- 献祭 DoT（目标）
    Backdraft       = 54277,  -- 逆流 3 层加速（玩家；社区模板记 117828，待核）
    Havoc           = 80240,  -- 浩劫（副目标，复制单体技）
    DarkSoulInstability = 113858, -- 黑暗灵魂:不稳 BUFF（玩家）
    BurningEmbers   = 108647, -- 燃烧余烬资源（玩家，power type 14，上限4）
}

-- 爆发宏（§3 模板；BurstDefs_MOP 中 WARLOCK:DESTRUCTION autoBurst = 专精爆发 = 黑暗灵魂:不稳）
local burstDb = HuaGuDuoDB
local burstMacroOn = not (burstDb and burstDb.autoBurst == false)
local BurstMacroBody = "/cqs\n"
if burstMacroOn then
    BurstMacroBody = BurstMacroBody .. "/cast 黑暗灵魂：不稳\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（含 6603 平砍兜底行 + 9000001 爆发占位行）
local ActionList = {
    { SpellId.Immolate, "spell", "献祭" },
    { SpellId.CurseElements, "spell", "元素诅咒" },
    { SpellId.Havoc, "spell", "浩劫" },
    { SpellId.Conflagrate, "spell", "燃烧" },
    { SpellId.ChaosBolt, "spell", "混乱之箭" },
    { SpellId.Shadowburn, "spell", "暗影灼烧" },
    { SpellId.Incinerate, "spell", "烧尽" },
    { SpellId.FelFlame, "spell", "邪焰" },
    { SpellId.RainOfFire, "macro", "/cast [@cursor] " .. (GetSpellInfo(SpellId.RainOfFire) or "火焰之雨") }, -- 地面指向技
    { SpellId.DarkSoulInstability, "spell", "黑暗灵魂：不稳" },
    { SpellId.SummonDoomguard, "spell", "召唤末日守卫" },
    { SpellId.LifeTap, "spell", "生命分流" },
    { 6603, "macro", "/startattack" },
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("黑暗灵魂：不稳") },
}

local function APLCallback_Destro()
    if not U.targetValid() then return 6603 end

    local embers     = U.embers()
    local hpPct      = U.hpPct()
    local aoe        = U.aoe(30)
    local inCombat   = UnitAffectingCombat("player")
    local dsUp       = U.buff(AuraId.DarkSoulInstability) > 0
    local backdraftStacks = select(2, U.buff(AuraId.Backdraft))

    -- 1) 爆发: 不稳 CD 就绪 -> 爆发宏(种族/药水/饰品)
    --[2026-12-30 APL审计: 补 known 门 —— 未学"黑暗灵魂:不稳"时 CD 恒 0, 条件恒真顶死循环]
    if config.autoBurst and inCombat and U.known(SpellId.DarkSoulInstability)
        and U.ready(SpellId.DarkSoulInstability) then
        return burstMacroOn and 9000001 or SpellId.DarkSoulInstability
    end

    -- 2) 末日守卫对齐不稳窗口
    if inCombat and U.ready(SpellId.SummonDoomguard) and dsUp then
        return SpellId.SummonDoomguard
    end

    -- 3) 元素诅咒（团队负责才开）
    if config.autoCurse and U.debuff(AuraId.CurseElements) <= 0 then
        return SpellId.CurseElements
    end

    -- 4) 浩劫(2+ 目标复制; 目标身上已有浩劫不重复)
    if config.autoHavoc and aoe >= AOE_HAVOC and U.ready(SpellId.Havoc)
       and U.debuff(AuraId.Havoc) <= 0 then
        return SpellId.Havoc
    end

    -- 5) 献祭保持(15s / 5 跳, 只补最后一跳窗口)
    if U.dotRefresh(U.debuff(AuraId.Immolate), 15, 5, IMMOLATE_LEAD) then
        return SpellId.Immolate
    end

    -- 6) 余烬溢出门: >=3.5 必须先泄混乱之箭, 否则烧尽会浪费余烬
    if embers >= EMBER_DUMP then
        return SpellId.ChaosBolt
    end

    -- 7) 斩杀(<=20%): 暗影灼烧(需 1 余烬, 余烬不足不推荐)
    if hpPct <= EXECUTE_HP and embers >= 1 and U.ready(SpellId.Shadowburn) then
        return SpellId.Shadowburn
    end

    -- 8) 燃烧: CD 就绪且逆流未堆到 2 层(不溢出充能)
    if U.ready(SpellId.Conflagrate) and backdraftStacks < BACKDRAFT_CAP then
        return SpellId.Conflagrate
    end

    -- 9) 黑暗灵魂窗口: 余烬>=1 即打混乱之箭(余烬不足禁止推荐)
    if dsUp and embers >= 1 then
        return SpellId.ChaosBolt
    end

    -- 10) 3+ 目标: 火焰之雨铺地
    if aoe >= AOE_RAIN then
        return SpellId.RainOfFire
    end

    -- 11) 移动: 邪焰(瞬发, 可移动施放)
    if U.moving() then
        return SpellId.FelFlame
    end

    -- 12) 法力过低且血线安全: 生命分流
    if U.pct(0) < MANA_TAP and (UnitHealth("player") / (UnitHealthMax("player") or 1)) > 0.5 then
        return SpellId.LifeTap
    end

    -- 13) 填充: 烧尽攒余烬
    return SpellId.Incinerate
end

-- ===== 注册 =====
HuaGuDuo.APL_Destro = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Destro,
    Name = "毁灭术士",
    config = config,
    Specials = {
        { 9000001, "爆发(黑暗灵魂：不稳)", "auto" },
    },
    debug = function()
        return string.format("余烬=%d/%d 目标血=%.1f%% 献祭余=%.1fs 逆流=%d层 黑暗不稳=%s",
            U.embers(), EMBER_MAX, U.hpPct(),
            U.debuff(AuraId.Immolate),
            select(2, U.buff(AuraId.Backdraft)),
            U.buff(AuraId.DarkSoulInstability) > 0 and "ON" or "cd")
    end,
}
HuaGuDuo.APL_Destro.key = "WARLOCK:DESTRUCTION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARLOCK = HuaGuDuo.APLs.WARLOCK or {}
HuaGuDuo.APLs.WARLOCK.DESTRUCTION = HuaGuDuo.APL_Destro
return HuaGuDuo.APL_Destro
