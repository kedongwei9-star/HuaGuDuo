--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
local Engine = HuaGuDuo.Engine
--[[
  恶魔术 Demonology APL（经典60 Era 1.15.9 / wowsims/classic SoD 法术ID + NGA 香草60恶魔学识标准循环）
  循环来源: research/hekili/era/fallback_wowsims/warlock/*.go SpellID（已剔除 SoD 符文技能）
            + NGA 经典旧世术士区公认循环：暗影箭填充 + 腐蚀术/痛苦诅咒 DoT
            + 恶魔牺牲(魅魔,暗影之拥+15%暗影伤)起手常驻 + 小鬼/魅魔宠物管理。
  60 硬差异: 无恶魔变形(TBC 41点天赋才有)、无恶魔卫士(TBC)；恶魔牺牲(18788)为香草60真实天赋(talents.go:537)。
  待核: 无（全部 ID 均来自 era/fallback_wowsims/warlock/*.go 纯60技能行）。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Demo then return HuaGuDuo.APL_Demo end

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst    = true,  -- 专精爆发总开关（恶魔牺牲暗影之拥+种族/药水/饰品）
    autoCurse    = false, -- 痛苦诅咒（仅在团队由你负责诅咒时开启）
    useElements  = false, -- 改打元素诅咒（团队缺暗影法术易伤时开启；开启后 autoCurse 被忽略）
    useDemonicSacrifice = true, -- 是否走恶魔牺牲(魅魔)暗影箭流；不点恶魔牺牲天赋则关闭（改带宠物打）
}

local WAParam = { config = config }

-- 技能ID表（全部来自 era/fallback_wowsims/warlock/*.go，纯60最高等级 rank，已剔除符文技能）
local SpellId = {
    Corruption       = 25311,  -- 腐蚀术 rank7 (corruption.go:16, level60/AQ)
    CurseOfAgony     = 11713,  -- 痛苦诅咒 rank6 (curses.go:16, level58)
    CurseOfElements  = 11722,  -- 元素诅咒 rank3 (curses.go:181, level60)
    ShadowBolt       = 25307,  -- 暗影箭 rank10 (shadowbolt.go:14, level60/AQ; 主填充)
    LifeTap          = 11689,  -- 生命分流 rank6 (lifetap.go:9, level56)
    DemonicSacrifice = 18788,  -- 恶魔牺牲 (talents.go:537; 牺牲魅魔=暗影之拥+15%暗影伤)
    FelDomination    = 18708,  -- 恶魔支配 (fel_domination.go:15; 15min CD, 瞬发召宠)
    SummonSuccubus   = 712,    -- 召唤魅魔 (summon_demon.go:56; 恶魔牺牲对象)
    SummonImp        = 688,    -- 召唤小鬼 (summon_demon.go:41; 不牺牲时带宠)
}

-- 光环ID表
local AuraId = {
    Corruption       = 25311,  -- 腐蚀术 DoT（目标）
    CurseOfAgony     = 11713,  -- 痛苦诅咒 DoT（目标）
    CurseOfElements  = 11722,  -- 元素诅咒（目标）
    TouchOfShadow    = 18791,  -- 暗影之拥(牺牲魅魔 buff, 玩家, +15%暗影伤 talents.go:493)
}

-- 爆发宏（§3 模板：config.autoBurst 控制专精爆发技能）
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 恶魔牺牲\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（含 6603 平砍兜底行 + 9000001 爆发占位行）
local ActionList = {
    { SpellId.DemonicSacrifice, "spell", "恶魔牺牲" },
    { SpellId.SummonSuccubus,   "spell", "召唤魅魔" },
    { SpellId.SummonImp,        "spell", "召唤小鬼" },
    { SpellId.FelDomination,    "spell", "恶魔支配" },
    { SpellId.Corruption,       "spell", "腐蚀术" },
    { SpellId.CurseOfAgony,     "spell", "痛苦诅咒" },
    { SpellId.CurseOfElements,  "spell", "元素诅咒" },
    { SpellId.ShadowBolt,       "spell", "暗影箭" },
    { SpellId.LifeTap,          "spell", "生命分流" },
    { 6603, "macro", "/startattack" },
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("恶魔牺牲") },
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

local function playerBusy()
    local c = UnitCastingInfo("player")
    local h = UnitChannelInfo("player")
    return c ~= nil or h ~= nil
end

-- ===== 决策函数 =====
local function APLCallback_Demo()
    local NextSpellID = 6603

    if not targetReady() then return NextSpellID end

    local manaPct = Engine.manaPct(0) or 0

    for i = 1, 1 do
        -- 爆发窗：恶魔牺牲暗影之拥未激活且 autoBurst 开启 -> 走爆发宏(恶魔牺牲+种族/药水/饰品)
        --[2026-12-30 APL审计: 恶魔牺牲是恶魔学识31点天赋(可选), 没点天赋时"暗影之拥"永远不会出现,
        -- 原条件(not buffUp)恒真 → 每拍返 9000001. 补 isSpellKnown 门.]
        if config.autoBurst and config.useDemonicSacrifice and Engine.isSpellKnown(SpellId.DemonicSacrifice)
            and not buffUp(AuraId.TouchOfShadow) then
            NextSpellID = 9000001
            break
        end

        -- 诅咒体系
        if config.useElements then
            if debuffRemains(SpellId.CurseOfElements) <= 0 then
                NextSpellID = SpellId.CurseOfElements
                break
            end
        elseif config.autoCurse then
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

        -- 主填充：暗影箭（牺牲魅魔后暗影之拥+15%暗影伤）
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
    Name = "wowsims/classic(纯60) + NGA 香草60 恶魔学识标准循环",
    config = config,
    Specials = {
        { 9000001, "爆发(恶魔牺牲·暗影之拥)", "auto" },
    },
    debug = function()
        return string.format("腐蚀余=%.1fs 暗影之拥=%s 法力=%.0f%%",
            debuffRemains(SpellId.Corruption),
            buffUp(AuraId.TouchOfShadow) and "ON" or "off",
            Engine.manaPct(0) or 0)
    end,
}
HuaGuDuo.APL_Demo.key = "WARLOCK:DEMONOLOGY"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARLOCK = HuaGuDuo.APLs.WARLOCK or {}
HuaGuDuo.APLs.WARLOCK.DEMONOLOGY = HuaGuDuo.APL_Demo
return HuaGuDuo.APL_Demo
