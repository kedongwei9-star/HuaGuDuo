--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
local Engine = HuaGuDuo.Engine
--[[
  毁灭术 Destruction APL（经典60 Era 1.15.9 / wowsims/classic SoD 法术ID + NGA 香草60毁灭标准循环）
  循环来源: research/hekili/era/fallback_wowsims/warlock/*.go SpellID（已剔除 SoD 符文技能）
            + NGA 经典旧世术士区公认循环：献祭保持 + 暗影箭填充 + 暗影灼烧(毁灭天赋)卡CD
            + 腐蚀术 + 元素诅咒(团队) + 夜幕瞬发暗影箭。
  60 硬差异: 无烧尽(Incinerate,TBC)、无点燃(Conflagrate,SoD符文/TBC)；毁灭60主填充=暗影箭。
  待核: 无（全部 ID 均来自 era/fallback_wowsims/warlock/*.go 纯60技能行；暗影灼烧18871经shadowburn.go核实存在于60）。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Destro then return HuaGuDuo.APL_Destro end

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst    = true,  -- 专精爆发总开关（灵魂之火开怪+种族/药水/饰品；毁灭60无个人长CD爆发）
    autoCurse    = false, -- 元素诅咒开关（毁灭术通常打元素诅咒；团队由你负责时开启）
    keepCorrupt  = true,  -- 是否维持腐蚀术（暗影箭/夜幕向保持开启）
    useShadowburn= true,  -- 是否使用暗影灼烧（11点毁灭天赋；15s CD，击杀返碎片）
}

local WAParam = { config = config }

-- 技能ID表（全部来自 era/fallback_wowsims/warlock/*.go，纯60最高等级 rank，已剔除符文技能）
local SpellId = {
    Corruption       = 25311,  -- 腐蚀术 rank7 (corruption.go:16, level60/AQ)
    CurseOfElements  = 11722,  -- 元素诅咒 rank3 (curses.go:181, level60)
    Immolate         = 25309,  -- 献祭 rank8 (immolate.go:18, level60/AQ; 保持DoT)
    ShadowBolt       = 25307,  -- 暗影箭 rank10 (shadowbolt.go:14, level60/AQ; 主填充/夜幕瞬发)
    Shadowburn       = 18871,  -- 暗影灼烧 rank6 (shadowburn.go:12, level56; 11点毁灭天赋, 15s CD)
    SoulFire         = 17924,  -- 灵魂之火 rank2 (soul_fire.go:13, level56; 开怪爆发, 1min CD)
    LifeTap          = 11689,  -- 生命分流 rank6 (lifetap.go:9, level56)
}

-- 光环ID表
local AuraId = {
    Corruption       = 25311,  -- 腐蚀术 DoT（目标）
    CurseOfElements  = 11722,  -- 元素诅咒（目标）
    Immolate         = 25309,  -- 献祭 DoT（目标）
    NightfallTrance  = 17941,  -- 夜幕:暗影冥思 buff（玩家，下一发暗影箭瞬发 talents.go:156）
}

-- 爆发宏（§3 模板：config.autoBurst 控制专精爆发技能）
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 灵魂之火\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（含 6603 平砍兜底行 + 9000001 爆发占位行）
local ActionList = {
    { SpellId.Immolate,        "spell", "献祭" },
    { SpellId.Corruption,      "spell", "腐蚀术" },
    { SpellId.CurseOfElements, "spell", "元素诅咒" },
    { SpellId.Shadowburn,      "spell", "暗影灼烧" },
    { SpellId.ShadowBolt,      "spell", "暗影箭" },
    { SpellId.SoulFire,        "spell", "灵魂之火(开怪)" },
    { SpellId.LifeTap,         "spell", "生命分流" },
    { 6603, "macro", "/startattack" },
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("灵魂之火") },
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
local function APLCallback_Destro()
    local NextSpellID = 6603

    if not targetReady() then return NextSpellID end

    local hpPct = Engine.targetHpPct("target")   -- 0-100
    local manaPct = Engine.manaPct(0) or 0

    for i = 1, 1 do
        -- 爆发窗：灵魂之火 CD 就绪 -> 走爆发宏(灵魂之火+种族/药水/饰品)
        --[2026-12-30 APL审计: 灵魂之火为48级训练师技能, 低等级/未学时 GetSpellCooldown 恒 0
        -- → 条件恒真 → 每拍返 9000001 顶死循环. 补 isSpellKnown 门(满级角色行为不变).]
        if config.autoBurst and Engine.isSpellKnown(SpellId.SoulFire)
            and cd(SpellId.SoulFire) <= win then
            NextSpellID = 9000001
            break
        end

        -- 元素诅咒（团队负责才开）
        if config.autoCurse and debuffRemains(SpellId.CurseOfElements) <= 0 then
            NextSpellID = SpellId.CurseOfElements
            break
        end

        -- 献祭：保持 DoT，剩 <4s 补
        if debuffRemains(SpellId.Immolate) < 4 then
            NextSpellID = SpellId.Immolate
            break
        end

        -- 腐蚀术（可选保持）
        if config.keepCorrupt and debuffRemains(SpellId.Corruption) < 5 then
            NextSpellID = SpellId.Corruption
            break
        end

        -- 暗影灼烧：CD 就绪立刻打（60级毁灭天赋，瞬发暗影弹；斩杀/补刀优先级最高）
        if config.useShadowburn and cd(SpellId.Shadowburn) <= win then
            NextSpellID = SpellId.Shadowburn
            break
        end

        -- 夜幕 buff：下一发暗影箭瞬发，立刻打
        if buffUp(AuraId.NightfallTrance) then
            NextSpellID = SpellId.ShadowBolt
            break
        end

        -- 主填充：暗影箭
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
HuaGuDuo.APL_Destro = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Destro,
    Name = "wowsims/classic(纯60) + NGA 香草60 毁灭标准循环",
    config = config,
    Specials = {
        { 9000001, "爆发(灵魂之火+饰品)", "auto" },
    },
    debug = function()
        return string.format("目标血=%.1f%% 献祭余=%.1fs 暗影灼烧CD=%.1fs 夜幕=%s 法力=%.0f%%",
            Engine.targetHpPct("target"),
            debuffRemains(SpellId.Immolate),
            cd(SpellId.Shadowburn),
            buffUp(AuraId.NightfallTrance) and "ON" or "cd",
            Engine.manaPct(0) or 0)
    end,
}
HuaGuDuo.APL_Destro.key = "WARLOCK:DESTRUCTION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARLOCK = HuaGuDuo.APLs.WARLOCK or {}
HuaGuDuo.APLs.WARLOCK.DESTRUCTION = HuaGuDuo.APL_Destro
return HuaGuDuo.APL_Destro
