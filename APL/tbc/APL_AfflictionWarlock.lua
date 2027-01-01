--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
local Engine = HuaGuDuo.Engine
--[[
  痛苦术 Affliction APL（TBC 2.5.6 / wowsims/tbc fallback + NGA TBC 痛苦标准循环）
  循环来源: research/hekili/tbc/fallback_wowsims/warlock/rotations.go 优先级
            + corruption.go/curses.go/siphon_life.go/unstable_affliction.go/lifetap.go/shadowbolt.go 法术ID
  TBC 要点: 三 DoT (痛苦诅咒+腐蚀术+虹吸生命[天赋] / 痛苦无常[31点天赋]) + 元素诅咒(团队)
            + 吸取生命填充 + 吸取灵魂(<20%斩杀) + 夜幕瞬发暗影箭; 无灵魂碎片资源条(WLK才有)。
  待核: 吸取生命 27220 / 吸取灵魂 27217 已按 bcc.lua 等级表校验; 末日守卫需"末日仪式"双人仪式,
        不可自动化, 已从爆发宏移除(改用饰品/种族/药水动态段)。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Aff then return HuaGuDuo.APL_Aff end

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst   = true,   -- 专精爆发总开关（诅咒增幅+末日守卫+种族/药水/饰品）
    autoCurse   = true,   -- 痛苦诅咒（默认常驻；团队有其他诅咒手时可关闭）
    useElements = false,  -- 改打元素诅咒（团队缺暗影法术易伤时开启；开启后 autoCurse 被忽略）
    useUA       = true,   -- 是否使用痛苦无常（31点痛苦天赋；未点则关闭）
    useSiphon   = true,   -- 是否使用虹吸生命（21点痛苦天赋；未点则关闭）
}

local WAParam = { config = config }

-- 技能ID表（wowsims/tbc warlock/*.go SpellID；待核项见文件头注释）
local SpellId = {
    Corruption       = 27216,  -- 腐蚀术 rank10 (corruption.go:12)
    CurseOfAgony     = 27218,  -- 痛苦诅咒 rank8 (curses.go:126)
    CurseOfElements  = 27228,  -- 元素诅咒 rank4 (curses.go:29)
    SiphonLife       = 30911,  -- 虹吸生命 (siphon_life.go:12)
    UnstableAff      = 30405,  -- 痛苦无常 (unstable_affliction.go:12; TBC 31点痛苦天赋)
    ShadowBolt       = 27209,  -- 暗影箭 rank8 (shadowbolt.go:49; 夜幕瞬发用)
    LifeTap          = 27222,  -- 生命分流 rank6 (lifetap.go:9)
    AmplifyCurse     = 18288,  -- 诅咒增幅 (talents.go:122)
    Seed             = 27243,  -- 腐蚀之种 (seed.go:56; AOE)
    -- TBC 70级最高等级（bcc.lua 校验）
    DrainLife        = 27220,  -- 吸取生命 rank? 70级 (bcc.lua:1222)
    DrainSoul        = 27217,  -- 吸取灵魂 70级 (bcc.lua:1218; 27211是灵魂之火, 原ID错误)
    SummonSuccubus   = 712,    -- 召唤魅魔
    SummonFelhound   = 691,    -- 召唤地狱猎犬
}

-- 光环ID表
local AuraId = {
    Corruption       = 27216,  -- 腐蚀术 DoT（目标）
    CurseOfAgony     = 27218,  -- 痛苦诅咒 DoT（目标）
    CurseOfElements  = 27228,  -- 元素诅咒（目标）
    SiphonLife       = 30911,  -- 虹吸生命 DoT（目标）
    UnstableAff      = 30405,  -- 痛苦无常 DoT（目标）
    NightfallTrance  = 17941,  -- 夜幕:暗影冥思 buff（玩家，下一发暗影箭瞬发 talents.go:147）
    AmplifyCurse     = 18288,  -- 诅咒增幅 buff（玩家，下一个诅咒伤害+50%）
}

-- 爆发宏（§3 模板：config.autoBurst 控制专精爆发技能）
local burstDb = HuaGuDuoDB
local BurstMacroBody = "\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 诅咒增幅\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. ""

-- ActionList（含 6603 平砍兜底行 + 9000001 爆发占位行）
local ActionList = {
    { SpellId.Seed,            "spell", "腐蚀之种" },
    { SpellId.UnstableAff,     "spell", "痛苦无常" },
    { SpellId.Corruption,      "spell", "腐蚀术" },
    { SpellId.SiphonLife,      "spell", "虹吸生命" },
    { SpellId.CurseOfAgony,    "spell", "痛苦诅咒" },
    { SpellId.CurseOfElements, "spell", "元素诅咒" },
    { SpellId.AmplifyCurse,    "spell", "诅咒增幅" },
    { SpellId.ShadowBolt,      "spell", "暗影箭(夜幕瞬发)" },
    { SpellId.DrainLife,       "spell", "吸取生命" },
    { SpellId.DrainSoul,       "spell", "吸取灵魂(斩杀)" },
    { SpellId.SummonFelhound,  "spell", "召唤地狱猎犬" },
    { SpellId.SummonSuccubus,  "spell", "召唤魅魔" },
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
    --[2026-11-02 TBC移植] 就绪判定用纯CD(理由见 APL_ArmsWarrior.lua 同处注释)
    return c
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

local function known(id)
    return Engine.isSpellKnown and Engine.isSpellKnown(id) or false
end

-- 本地节流（mock 里 TBC 法术 CD 多为 0，避免每帧洪泛推荐）
local lastPetAt = -999
local lastBurstAt = -999

-- ===== 决策函数 =====
local function APLCallback_Aff()
    local NextSpellID = 6603

    if not targetReady() then return NextSpellID end

    local aoe = Engine.getAOECount() or 1
    local hpPct = Engine.targetHpPct("target")   -- 0-100
    local manaPct = Engine.manaPct(0) or 0
    local selfHp = (UnitHealth("player") or 0) / (UnitHealthMax("player") or 1)
    local ttd = Engine.getTargetDeadTime() or 999

    -- 宠物维持：无宠物时召唤（本地 5s 节流，防止每帧重复推荐）
    if not UnitExists("pet") and (GetTime() - lastPetAt) >= 5 then
        lastPetAt = GetTime()
        return known(SpellId.SummonFelhound) and SpellId.SummonFelhound or SpellId.SummonSuccubus
    end

    for i = 1, 1 do
        -- AOE(>=3 目标)：腐蚀之种
        if aoe >= 3 then
            NextSpellID = SpellId.Seed
            break
        end

        -- 爆发窗：诅咒增幅 CD 就绪 -> 走爆发宏(含末日守卫/种族/药水/饰品)
        -- TTD>10 且本地 90s 节流（mock 中 CD 恒 0，需本地节流防每帧洪泛）
        if config.autoBurst and cd(SpellId.AmplifyCurse) <= win
            and ttd > 10 and (GetTime() - lastBurstAt) >= 90 then
            lastBurstAt = GetTime()
            NextSpellID = 9000001
            break
        end

        -- 诅咒体系：团队要元素诅咒则补元素，否则自己负责痛苦诅咒
        if config.useElements then
            if debuffRemains(SpellId.CurseOfElements) <= 0 and ttd > 6 then
                NextSpellID = SpellId.CurseOfElements
                break
            end
        elseif config.autoCurse then
            -- 诅咒增幅就绪且痛苦诅咒快断 -> 先开增幅再补痛苦诅咒
            if cd(SpellId.AmplifyCurse) <= win and debuffRemains(SpellId.CurseOfAgony) < 3
                and ttd > 6 then
                NextSpellID = SpellId.AmplifyCurse
                break
            end
            if debuffRemains(SpellId.CurseOfAgony) < 3 and ttd > 6 then
                NextSpellID = SpellId.CurseOfAgony
                break
            end
        end

        -- 痛苦无常（TBC 31点天赋）：18s DoT，剩 <4s 补（目标濒死不再补）
        if config.useUA and debuffRemains(SpellId.UnstableAff) < 4 and ttd > 6 then
            NextSpellID = SpellId.UnstableAff
            break
        end

        -- 腐蚀术：18s DoT，剩 <5s 补（受急速/天赋影响，保守阈值；目标濒死不再补）
        if debuffRemains(SpellId.Corruption) < 5 and ttd > 6 then
            NextSpellID = SpellId.Corruption
            break
        end

        -- 虹吸生命：30s DoT，剩 <6s 补（目标濒死不再补）
        if config.useSiphon and debuffRemains(SpellId.SiphonLife) < 6 and ttd > 6 then
            NextSpellID = SpellId.SiphonLife
            break
        end

        -- 夜幕 buff：下一发暗影箭瞬发，立刻打
        if buffUp(AuraId.NightfallTrance) then
            NextSpellID = SpellId.ShadowBolt
            break
        end

        -- 填充：目标 <=20% 吸取灵魂斩杀；自身 <55% 且蓝 >15% 才吸取生命；否则暗影箭
        if hpPct <= 20 then
            -- 斩杀：吸取灵魂（提高痛苦 DoT 伤害 by 强化吸取灵魂天赋）
            NextSpellID = SpellId.DrainSoul
        elseif selfHp < 0.55 and manaPct > 15 then
            NextSpellID = SpellId.DrainLife
        else
            NextSpellID = SpellId.ShadowBolt
        end

        -- 法力过低且血线安全：生命分流
        if manaPct < 25
            and selfHp > 0.5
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
    Name = "wowsims/tbc + NGA TBC 痛苦标准循环",
    config = config,
    Specials = {
        { 9000001, "爆发(诅咒增幅+饰品/种族)", "auto" },
    },
    debug = function()
        return string.format("目标血=%.1f%% 痛苦无常余=%.1fs 腐蚀余=%.1fs 夜幕=%s 法力=%.0f%%",
            Engine.targetHpPct("target"),
            debuffRemains(SpellId.UnstableAff),
            debuffRemains(SpellId.Corruption),
            buffUp(AuraId.NightfallTrance) and "ON" or "cd",
            Engine.manaPct(0) or 0)
    end,
}
HuaGuDuo.APL_Aff.key = "WARLOCK:AFFLICTION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARLOCK = HuaGuDuo.APLs.WARLOCK or {}
HuaGuDuo.APLs.WARLOCK.AFFLICTION = HuaGuDuo.APL_Aff
return HuaGuDuo.APL_Aff
