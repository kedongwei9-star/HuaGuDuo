--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
local Engine = HuaGuDuo.Engine
--[[
  痛苦术 Affliction APL（经典60 Era 1.15.9 / wowsims/classic SoD 法术ID + NGA 香草60痛苦标准循环）
  循环来源: research/hekili/era/fallback_wowsims/warlock/*.go SpellID（已剔除 SoD 符文技能）
            + NGA 经典旧世术士区公认循环：腐蚀术+痛苦诅咒+虹吸生命(21点天赋)+元素诅咒(团队)
            + 吸取生命填充 + 吸取灵魂(<20%斩杀) + 夜幕瞬发暗影箭。
  60 硬差异: 无痛苦无常(TBC才有)、无腐蚀之种(TBC才有)、无点燃/烧尽；DoT 为三DoT体系。
  待核: 无（全部 ID 均来自 era/fallback_wowsims/warlock/*.go 纯60技能行）。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Aff then return HuaGuDuo.APL_Aff end

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst   = true,   -- 专精爆发总开关（诅咒增幅+种族/药水/饰品）
    autoCurse   = false,  -- 痛苦诅咒（仅在团队由你负责诅咒时开启；团队有其他诅咒手时保持关闭）
    useElements = false,  -- 改打元素诅咒（团队缺暗影法术易伤时开启；开启后 autoCurse 被忽略）
    useSiphon   = true,   -- 是否使用虹吸生命（21点痛苦天赋；未点则关闭）
}

local WAParam = { config = config }

-- 技能ID表（全部来自 era/fallback_wowsims/warlock/*.go，纯60最高等级 rank，已剔除符文技能）
local SpellId = {
    Corruption       = 25311,  -- 腐蚀术 rank7 (corruption.go:16, level60/AQ)
    CurseOfAgony     = 11713,  -- 痛苦诅咒 rank6 (curses.go:16, level58)
    CurseOfElements  = 11722,  -- 元素诅咒 rank3 (curses.go:181, level60)
    SiphonLife       = 18881,  -- 虹吸生命 rank4 (siphon_life.go:13, level58; 21点痛苦天赋)
    ShadowBolt       = 25307,  -- 暗影箭 rank10 (shadowbolt.go:14, level60/AQ; 夜幕瞬发用)
    DrainLife        = 11700,  -- 吸取生命 rank6 (drain_life.go:15, level54; 主填充引导)
    DrainSoul        = 11675,  -- 吸取灵魂 rank4 (drain_soul.go:17, level52; <20%斩杀引导)
    LifeTap          = 11689,  -- 生命分流 rank6 (lifetap.go:9, level56)
    AmplifyCurse     = 18288,  -- 诅咒增幅 (curses.go:296; 痛苦天赋, 3min CD)
    DeathCoil        = 17926,  -- 死亡缠绕 rank3 (death_coil.go:12, level58; 痛苦天赋, 自保/补刀)
}

-- 光环ID表
local AuraId = {
    Corruption       = 25311,  -- 腐蚀术 DoT（目标）
    CurseOfAgony     = 11713,  -- 痛苦诅咒 DoT（目标）
    CurseOfElements  = 11722,  -- 元素诅咒（目标）
    SiphonLife       = 18881,  -- 虹吸生命 DoT（目标）
    NightfallTrance  = 17941,  -- 夜幕:暗影冥思 buff（玩家，下一发暗影箭瞬发 talents.go:156）
    AmplifyCurse     = 18288,  -- 诅咒增幅 buff（玩家，下一个诅咒伤害+50%）
}

-- 爆发宏（§3 模板：config.autoBurst 控制专精爆发技能）
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 诅咒增幅\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（含 6603 平砍兜底行 + 9000001 爆发占位行）
local ActionList = {
    { SpellId.Corruption,      "spell", "腐蚀术" },
    { SpellId.SiphonLife,      "spell", "虹吸生命" },
    { SpellId.CurseOfAgony,    "spell", "痛苦诅咒" },
    { SpellId.CurseOfElements, "spell", "元素诅咒" },
    { SpellId.AmplifyCurse,    "spell", "诅咒增幅" },
    { SpellId.ShadowBolt,      "spell", "暗影箭(夜幕瞬发)" },
    { SpellId.DrainLife,       "spell", "吸取生命" },
    { SpellId.DrainSoul,       "spell", "吸取灵魂(斩杀)" },
    { SpellId.DeathCoil,       "spell", "死亡缠绕" },
    { SpellId.LifeTap,         "spell", "生命分流" },
    { 6603, "macro", "/startattack" },
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("诅咒增幅") },
}

-- ===== 辅助函数（全部走 Engine 白名单 / 旧式全局 API） =====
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
local function APLCallback_Aff()
    local NextSpellID = 6603

    if not targetReady() then return NextSpellID end

    local hpPct = Engine.targetHpPct("target")   -- 0-100
    local manaPct = Engine.manaPct(0) or 0

    for i = 1, 1 do
        -- 爆发窗：诅咒增幅 CD 就绪 -> 走爆发宏(诅咒增幅+种族/药水/饰品)
        --[2026-12-30 APL审计: 诅咒增幅是痛苦天赋(可选), 未点该天赋时 GetSpellCooldown 恒 0
        -- → 条件恒真 → 每拍返 9000001 顶死循环. 补 isSpellKnown 门.]
        if config.autoBurst and Engine.isSpellKnown(SpellId.AmplifyCurse)
            and cd(SpellId.AmplifyCurse) <= win then
            NextSpellID = 9000001
            break
        end

        -- 诅咒体系：团队要元素诅咒则补元素，否则自己负责痛苦诅咒
        if config.useElements then
            if debuffRemains(SpellId.CurseOfElements) <= 0 then
                NextSpellID = SpellId.CurseOfElements
                break
            end
        elseif config.autoCurse then
            -- 诅咒增幅就绪且痛苦诅咒快断 -> 先开增幅再补痛苦诅咒
            if cd(SpellId.AmplifyCurse) <= win and debuffRemains(SpellId.CurseOfAgony) < 3 then
                NextSpellID = SpellId.AmplifyCurse
                break
            end
            if debuffRemains(SpellId.CurseOfAgony) < 3 then
                NextSpellID = SpellId.CurseOfAgony
                break
            end
        end

        -- 腐蚀术：18s DoT，剩 <5s 补
        if debuffRemains(SpellId.Corruption) < 5 then
            NextSpellID = SpellId.Corruption
            break
        end

        -- 虹吸生命：30s DoT，剩 <6s 补
        if config.useSiphon and debuffRemains(SpellId.SiphonLife) < 6 then
            NextSpellID = SpellId.SiphonLife
            break
        end

        -- 夜幕 buff：下一发暗影箭瞬发，立刻打（不占读条）
        if buffUp(AuraId.NightfallTrance) then
            NextSpellID = SpellId.ShadowBolt
            break
        end

        -- 斩杀：目标 <=20% -> 吸取灵魂（60级强化吸取灵魂增伤）
        if hpPct <= 20 then
            NextSpellID = SpellId.DrainSoul
        else
            -- 主填充：吸取生命（引导，自带回血）
            NextSpellID = SpellId.DrainLife
        end

        -- 法力过低且血线安全：生命分流
        if manaPct < 25
            and (UnitHealth("player") / (UnitHealthMax("player") or 1)) > 0.5
            and not playerBusy() then
            NextSpellID = SpellId.LifeTap
        end
    end

    return NextSpellID
end

-- ===== 注册 =====
HuaGuDuo.APL_Aff = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Aff,
    Name = "wowsims/classic(纯60) + NGA 香草60 痛苦标准循环",
    config = config,
    Specials = {
        { 9000001, "爆发(诅咒增幅)", "auto" },
    },
    debug = function()
        return string.format("目标血=%.1f%% 腐蚀余=%.1fs 虹吸余=%.1fs 夜幕=%s 法力=%.0f%%",
            Engine.targetHpPct("target"),
            debuffRemains(SpellId.Corruption),
            debuffRemains(SpellId.SiphonLife),
            buffUp(AuraId.NightfallTrance) and "ON" or "cd",
            Engine.manaPct(0) or 0)
    end,
}
HuaGuDuo.APL_Aff.key = "WARLOCK:AFFLICTION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARLOCK = HuaGuDuo.APLs.WARLOCK or {}
HuaGuDuo.APLs.WARLOCK.AFFLICTION = HuaGuDuo.APL_Aff
return HuaGuDuo.APL_Aff
