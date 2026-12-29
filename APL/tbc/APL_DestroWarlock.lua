--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
local Engine = HuaGuDuo.Engine
--[[
  毁灭术 Destruction APL（TBC 2.5.6 / wowsims/tbc fallback + NGA TBC 毁灭标准循环）
  循环来源: research/hekili/tbc/fallback_wowsims/warlock/rotations.go 优先级
            + immolate.go/incinerate.go/corruption.go/curses.go/lifetap.go/shadowbolt.go 法术ID
  TBC 要点: 献祭保持 + 点燃(Conflagrate,21点毁灭天赋,TBC新增)卡CD打
            + 烧尽(Incinerate,TBC新增)填充 + 腐蚀术 + 暗影灼烧(Shadowburn,TBC新增)斩杀
            + 元素诅咒(团队); TBC 无灵魂碎片资源条。
  待核: 燃烧 30912 / 暗影灼烧 30546 / 灵魂之火 30545 已按 bcc.lua 等级表校验(原 17962/30908 为低rank或错误ID);
        末日守卫需"末日仪式"双人仪式, 不可自动化, 已移除, 爆发改走饰品/种族/药水动态段。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Destro then return HuaGuDuo.APL_Destro end

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst    = true,  -- 专精爆发总开关（种族/药水/饰品+末日守卫；毁灭 TBC 无个人爆发CD）
    autoCurse    = false, -- 元素诅咒开关（毁灭术通常打元素诅咒；团队由你负责时开启）
    keepCorrupt  = true,  -- 是否维持腐蚀术（毁灭暗影箭/夜幕向可开；纯烧尽向可关）
    useShadowburn= true, -- 是否使用暗影灼烧（斩杀/补刀；消耗灵魂碎片，TBC 碎片为背包物品）
}

local WAParam = { config = config }

-- 技能ID表（wowsims/tbc warlock/*.go SpellID；待核项见文件头注释）
local SpellId = {
    Corruption       = 27216,  -- 腐蚀术 rank10 (corruption.go:12)
    CurseOfElements  = 27228,  -- 元素诅咒 rank4 (curses.go:29)
    Immolate         = 27215,  -- 献祭 rank8 (immolate.go:12)
    Incinerate       = 32231,  -- 烧尽 rank2 (incinerate.go:24; TBC新增主填充)
    ShadowBolt       = 27209,  -- 暗影箭 rank8 (shadowbolt.go:49)
    LifeTap          = 27222,  -- 生命分流 rank6 (lifetap.go:9)
    Seed             = 27243,  -- 腐蚀之种 (seed.go:56; AOE)
    -- TBC 70级最高等级（bcc.lua 校验）
    Conflagrate      = 30912,  -- 燃烧(点燃) 70级 (bcc.lua:1264; 17962 是 rank1)
    Shadowburn       = 30546,  -- 暗影灼烧 70级 (bcc.lua:1267; 30908 是吸取法力, 原ID错误)
    SoulFire         = 30545,  -- 灵魂之火 70级 (bcc.lua:1248)
    SummonFelguard   = 30146,  -- 召唤恶魔卫士(学会则优先)
    SummonSuccubus   = 712,    -- 召唤魅魔(未学恶魔卫士时)
}

-- 光环ID表
local AuraId = {
    Corruption       = 27216,  -- 腐蚀术 DoT（目标）
    CurseOfElements  = 27228,  -- 元素诅咒（目标）
    Immolate         = 27215,  -- 献祭 DoT（目标；点燃前置）
}

-- 爆发宏（§3 模板：config.autoBurst 控制专精爆发技能）
local burstDb = HuaGuDuoDB
local BurstMacroBody = "\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 燃烧\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. ""

-- ActionList（含 6603 平砍兜底行 + 9000001 爆发占位行）
local ActionList = {
    { SpellId.Seed,            "spell", "腐蚀之种" },
    { SpellId.Immolate,        "spell", "献祭" },
    { SpellId.Conflagrate,     "spell", "燃烧" },
    { SpellId.Corruption,      "spell", "腐蚀术" },
    { SpellId.CurseOfElements, "spell", "元素诅咒" },
    { SpellId.Shadowburn,      "spell", "暗影灼烧" },
    { SpellId.Incinerate,      "spell", "烧尽" },
    { SpellId.ShadowBolt,      "spell", "暗影箭" },
    { SpellId.SoulFire,        "spell", "灵魂之火" },
    { SpellId.SummonFelguard,  "spell", "召唤恶魔卫士" },
    { SpellId.SummonSuccubus,  "spell", "召唤魅魔" },
    { SpellId.LifeTap,         "spell", "生命分流" },
    { 6603, "macro", "/startattack" },
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("燃烧") },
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
local function APLCallback_Destro()
    local NextSpellID = 6603

    if not targetReady() then return NextSpellID end

    local aoe = Engine.getAOECount() or 1
    local hpPct = Engine.targetHpPct("target")   -- 0-100
    local manaPct = Engine.manaPct(0) or 0
    local ttd = Engine.getTargetDeadTime() or 999

    -- 宠物维持：无宠物时优先召唤恶魔卫士，未学则召唤魅魔（本地 5s 节流）
    if not UnitExists("pet") and (GetTime() - lastPetAt) >= 5 then
        lastPetAt = GetTime()
        return known(SpellId.SummonFelguard) and SpellId.SummonFelguard or SpellId.SummonSuccubus
    end

    for i = 1, 1 do
        -- AOE(>=3 目标)：腐蚀之种
        if aoe >= 3 then
            NextSpellID = SpellId.Seed
            break
        end

        -- 爆发窗：走爆发宏(种族/药水/饰品；毁灭 TBC 无个人爆发CD, 用饰品/种族就绪判定)
        -- TTD>10 且本地 90s 节流（mock 中 hasAnyBurstReady 可能恒真，需本地节流防洪泛）
        if config.autoBurst and Engine.hasAnyBurstReady and Engine.hasAnyBurstReady()
            and ttd > 10 and (GetTime() - lastBurstAt) >= 90 then
            lastBurstAt = GetTime()
            NextSpellID = 9000001
            break
        end

        -- 元素诅咒（团队负责才开）
        if config.autoCurse and debuffRemains(SpellId.CurseOfElements) <= 0 then
            NextSpellID = SpellId.CurseOfElements
            break
        end

        -- 献祭：保持 DoT（点燃前置），剩 <4s 补（目标濒死不再补）
        if debuffRemains(SpellId.Immolate) < 4 and ttd > 6 then
            NextSpellID = SpellId.Immolate
            break
        end

        -- 点燃：献祭在目标身上且 CD 就绪 -> 立刻打（TBC 不消耗献祭）
        if cd(SpellId.Conflagrate) <= win and debuffRemains(SpellId.Immolate) > 0 then
            NextSpellID = SpellId.Conflagrate
            break
        end

        -- 腐蚀术（可选保持；目标濒死不再补）
        if config.keepCorrupt and debuffRemains(SpellId.Corruption) < 5 and ttd > 6 then
            NextSpellID = SpellId.Corruption
            break
        end

        -- 暗影灼烧：目标 <=25% 且 CD 就绪（斩杀补刀）
        if config.useShadowburn and hpPct <= 25 and cd(SpellId.Shadowburn) <= win then
            NextSpellID = SpellId.Shadowburn
            break
        end

        -- 主填充：烧尽（献祭在目标身上时伤害+，见 incinerate.go:52）
        NextSpellID = SpellId.Incinerate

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
HuaGuDuo.APL_Destro = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Destro,
    Name = "wowsims/tbc + NGA TBC 毁灭标准循环",
    config = config,
    Specials = {
        { 9000001, "爆发(饰品/种族/药水)", "auto" },
    },
    debug = function()
        return string.format("目标血=%.1f%% 献祭余=%.1fs 点燃CD=%.1fs 法力=%.0f%%",
            Engine.targetHpPct("target"),
            debuffRemains(SpellId.Immolate),
            cd(SpellId.Conflagrate),
            Engine.manaPct(0) or 0)
    end,
}
HuaGuDuo.APL_Destro.key = "WARLOCK:DESTRUCTION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARLOCK = HuaGuDuo.APLs.WARLOCK or {}
HuaGuDuo.APLs.WARLOCK.DESTRUCTION = HuaGuDuo.APL_Destro
return HuaGuDuo.APL_Destro
