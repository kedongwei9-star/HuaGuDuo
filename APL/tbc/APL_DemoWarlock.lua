--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
local Engine = HuaGuDuo.Engine
--[[
  恶魔术 Demonology APL（TBC 2.5.6 / wowsims/tbc fallback + NGA TBC 恶魔学识标准循环）
  循环来源: research/hekili/tbc/fallback_wowsims/warlock/rotations.go 优先级
            + shadowbolt.go/corruption.go/curses.go/lifetap.go 法术ID
  TBC 要点: 暗影箭填充 + 腐蚀术/痛苦诅咒 DoT + 召唤恶魔卫士/恶魔牺牲 宠物线
            + 灵魂链接减伤 + 恶魔契约/强化宠物 buff; TBC 无恶魔变形(WotLK 51点天赋)。
  说明: 恶魔变形(Metamorphosis) 为 WotLK 技能, TBC 不存在, 已移除;
        恶魔系爆发改用 召唤恶魔卫士(30146) + 饰品/药水。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Demo then return HuaGuDuo.APL_Demo end

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst    = true,  -- 专精爆发总开关（召唤恶魔卫士+种族/药水/饰品）
    autoCurse    = true,  -- 痛苦诅咒（默认常驻；团队有其他诅咒手时可关闭）
    useElements  = false, -- 改打元素诅咒（团队缺暗影法术易伤时开启）
    keepImmolate = false, -- 是否维持献祭（牺牲小鬼/火焰毁灭向 Demo 可开；标准暗影箭向保持关闭）
}

local WAParam = { config = config }

-- 技能ID表（wowsims/tbc warlock/*.go SpellID）
local SpellId = {
    Corruption       = 27216,  -- 腐蚀术 rank10 (corruption.go:12)
    CurseOfAgony     = 27218,  -- 痛苦诅咒 rank8 (curses.go:126)
    CurseOfElements  = 27228,  -- 元素诅咒 rank4 (curses.go:29)
    Immolate         = 27215,  -- 献祭 rank8 (immolate.go:12)
    ShadowBolt       = 27209,  -- 暗影箭 rank8 (shadowbolt.go:49; 主要填充)
    LifeTap          = 27222,  -- 生命分流 rank6 (lifetap.go:9)
    Seed             = 27243,  -- 腐蚀之种 (seed.go:56; AOE)
    SummonFelguard   = 30146,  -- 召唤恶魔卫士(TBC 41点恶魔天赋)
    SummonSuccubus   = 712,    -- 召唤魅魔(未点恶魔卫士时)
    FelArmor         = 696,    -- 恶魔皮肤(自身 buff 维持)
}

-- 光环ID表
local AuraId = {
    Corruption       = 27216,  -- 腐蚀术 DoT（目标）
    CurseOfAgony     = 27218,  -- 痛苦诅咒 DoT（目标）
    CurseOfElements  = 27228,  -- 元素诅咒（目标）
    Immolate         = 27215,  -- 献祭 DoT（目标）
    FelArmor         = 696,    -- 恶魔皮肤 buff（玩家）
}

-- 爆发宏（§3 模板: 恶魔卫士是常驻宠物, 不在爆发宏里重复召唤; 仅走饰品/种族/药水动态段）
local BurstMacroBody = "\n" .. HuaGuDuo.Engine.getBurstDynamicPart() .. ""

-- ActionList（含 6603 平砍兜底行 + 9000001 爆发占位行）
local ActionList = {
    { SpellId.Seed,            "spell", "腐蚀之种" },
    { SpellId.SummonFelguard,  "spell", "召唤恶魔卫士" },
    { SpellId.SummonSuccubus,  "spell", "召唤魅魔" },
    { SpellId.FelArmor,        "spell", "恶魔皮肤" },
    { SpellId.Corruption,      "spell", "腐蚀术" },
    { SpellId.Immolate,        "spell", "献祭" },
    { SpellId.CurseOfAgony,    "spell", "痛苦诅咒" },
    { SpellId.CurseOfElements, "spell", "元素诅咒" },
    { SpellId.ShadowBolt,      "spell", "暗影箭" },
    { SpellId.LifeTap,         "spell", "生命分流" },
    { 6603, "macro", "/startattack" },
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("召唤恶魔卫士") },
}

-- ===== 辅助函数 =====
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
local lastArmorAt = -999

-- ===== 决策函数 =====
local function APLCallback_Demo()
    local NextSpellID = 6603

    if not targetReady() then return NextSpellID end

    local aoe = Engine.getAOECount() or 1
    local manaPct = Engine.manaPct(0) or 0
    local ttd = Engine.getTargetDeadTime() or 999

    -- 宠物维持：无宠物时召唤恶魔卫士；未学(30146)则召唤魅魔（本地 5s 节流）
    if not UnitExists("pet") and (GetTime() - lastPetAt) >= 5 then
        lastPetAt = GetTime()
        return known(SpellId.SummonFelguard) and SpellId.SummonFelguard or SpellId.SummonSuccubus
    end

    -- 恶魔皮肤自身维持（无 buff 且本地 20s 节流）
    if not buffUp(AuraId.FelArmor) and (GetTime() - lastArmorAt) >= 20 then
        lastArmorAt = GetTime()
        return SpellId.FelArmor
    end

    for i = 1, 1 do
        -- AOE(>=3 目标)：腐蚀之种
        if aoe >= 3 then
            NextSpellID = SpellId.Seed
            break
        end

        -- 说明: TBC 恶魔系没有"独立爆发CD"技能(无恶魔变形), 召唤恶魔卫士为常驻宠物,
        -- 若按CD就绪判定会每帧常亮 → 不自动推荐爆发, 仅保留面板手动点击入口。

        -- 诅咒体系（目标濒死不再补）
        if config.useElements then
            if debuffRemains(SpellId.CurseOfElements) <= 0 and ttd > 6 then
                NextSpellID = SpellId.CurseOfElements
                break
            end
        elseif config.autoCurse then
            if debuffRemains(SpellId.CurseOfAgony) < 3 and ttd > 6 then
                NextSpellID = SpellId.CurseOfAgony
                break
            end
        end

        -- 腐蚀术：18s DoT，剩 <5s 补（目标濒死不再补）
        if debuffRemains(SpellId.Corruption) < 5 and ttd > 6 then
            NextSpellID = SpellId.Corruption
            break
        end

        -- 献祭（可选，火焰向 Demo；目标濒死不再补）
        if config.keepImmolate and debuffRemains(SpellId.Immolate) < 4 and ttd > 6 then
            NextSpellID = SpellId.Immolate
            break
        end

        -- 填充：暗影箭（恶魔变形期间可打暗影顺劈，但本 APL 保持暗影箭主填充）
        NextSpellID = SpellId.ShadowBolt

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
HuaGuDuo.APL_Demo = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Demo,
    Name = "wowsims/tbc + NGA TBC 恶魔学识标准循环",
    config = config,
    Specials = {
        { 9000001, "手动爆发(饰品/药水)", "manual" },
    },
    debug = function()
        return string.format("目标血=%.1f%% 腐蚀余=%.1fs 法力=%.0f%%",
            Engine.targetHpPct("target"),
            debuffRemains(SpellId.Corruption),
            Engine.manaPct(0) or 0)
    end,
}
HuaGuDuo.APL_Demo.key = "WARLOCK:DEMONOLOGY"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARLOCK = HuaGuDuo.APLs.WARLOCK or {}
HuaGuDuo.APLs.WARLOCK.DEMONOLOGY = HuaGuDuo.APL_Demo
return HuaGuDuo.APL_Demo
