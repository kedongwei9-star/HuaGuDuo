--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
--[[
  平衡德 Balance Druid APL (MoP 5.5.4 / 循环来源: 社区熊猫人鹌鹑 + 社区循环模板)
  循环来源: 5.5.4数据/DRUID.md §一 + 社区模板/DruidBalance.lua
  核心: 坠星瞬发星涌最高优先 -> 月火/阳炎双DoT按剩余跳数刷新 -> 月蚀用星火/日蚀用愤怒填充;
        星辰坠落2+目标或爆发; 2+目标飓风/星体风暴; 超凡之盟+化身爆发; 移动用瞬发DoT
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Balance then return HuaGuDuo.APL_Balance end

local Engine = HuaGuDuo.Engine
local U = HuaGuDuo.APLUtil

local config = {
    autoBurst = true,       -- 爆发总开关 (超凡之盟+化身:艾维娜)
    useAoE = true,          -- 2+目标飓风/星体风暴
}

local HGDParam = { config = config }

-- 技能ID表 (来源: hekili mists/DruidBalance.lua + 5.5.4数据/DRUID.md §三)
local SpellId = {
    Moonfire           = 8921,   -- 月火术 (社区模板 L489)
    Sunfire            = 93402,  -- 阳炎术 (社区模板 L495)
    Starsurge          = 78674,  -- 星涌术 (社区模板 L1056)
    Starfall           = 48505,  -- 星辰坠落 (社区模板 L1142)
    Wrath              = 5176,   -- 愤怒 (社区模板 L58)
    Starfire           = 2912,   -- 星火术 (社区模板 L62)
    Hurricane          = 16914,  -- 飓风 (日蚀AoE, 社区模板 L1311)
    AstralStorm        = 106996, -- 星体风暴 (月蚀AoE; 研究md; 待核: 社区模板未收录)
    CelestialAlignment = 112071, -- 超凡之盟 (社区模板 L1162)
    IncarnationElune   = 102560, -- 化身:艾维娜 (社区模板 L1431)
    ForceOfNature      = 33831,  -- 自然之力 (天赋)
    Innervate          = 29166,  -- 激活
    MoonkinForm        = 24858,  -- 枭兽形态 (社区模板 L1413)
}

local AuraId = {
    LunarEclipse    = 48518, -- 月蚀buff(星火加伤, 社区模板 L423)
    SolarEclipse    = 48517, -- 日蚀buff(愤怒加伤, 社区模板 L443)
    ShootingStars   = 93400, -- 坠星proc(瞬发星涌; 研究md; 待核: 社区模板记93399)
    CelestialAlign  = 112071, -- 超凡之盟buff
    StarfallBuff    = 48505, -- 星辰坠落buff(在身则不重复放)
    MoonfireDot     = 8921,  -- 月火术 目标DoT
    SunfireDot      = 93402, -- 阳炎术 目标DoT
    MoonkinForm     = 24858, -- 枭兽形态buff
}

-- 阈值常量 (秒/层, 中文注释)
local MOONFIRE_DUR, MOONFIRE_TICKS = 24, 8  -- 月火术满持续/总跳数
local SUNFIRE_DUR,  SUNFIRE_TICKS  = 24, 8  -- 阳炎术满持续/总跳数
local STARFALL_AOE   = 2   -- 星辰坠落: 2+目标或爆发窗口
local HURRICANE_AOE  = 2   -- 飓风/星体风暴: 2+目标
local STARSURGE_CAP = 3    -- 星涌充能上限, 满层立即倾泻防溢出
local INNERVATE_MANA = 45  -- 激活: 法力低于此值才回蓝

-- 爆发宏 (§3 模板): 超凡之盟 + 化身:艾维娜
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 超凡之盟\n/cast 化身：艾维娜\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("超凡之盟") },
    { SpellId.CelestialAlignment, "spell", "超凡之盟" },
    { SpellId.IncarnationElune,    "spell", "化身：艾维娜" },
    { SpellId.ForceOfNature,       "macro", "/cast [@cursor] 自然之力", GetSpellTexture("自然之力") },
    { SpellId.Innervate,           "macro", "/cast [@player] 激活", GetSpellTexture("激活") },
    { SpellId.Starsurge,          "spell", "星涌术" },
    { SpellId.Starfall,           "spell", "星辰坠落" },
    { SpellId.Moonfire,           "spell", "月火术" },
    { SpellId.Sunfire,            "spell", "阳炎术" },
    { SpellId.Starfire,           "spell", "星火术" },
    { SpellId.Wrath,              "spell", "愤怒" },
    { SpellId.Hurricane,          "macro", "/cast [@cursor] " .. (GetSpellInfo(SpellId.Hurricane) or "飓风") }, -- 地面指向技
    { SpellId.AstralStorm,        "macro", "/cast [@cursor] " .. (GetSpellInfo(SpellId.AstralStorm) or "星体风暴") }, -- 地面指向技
    { SpellId.MoonkinForm,        "spell", "枭兽形态" },
    { 6603, "macro", "/startattack" },
}

-- ===== 辅助 =====
local function buffRemain(id)
    local r = Engine.getBuff("player", id, "HELPFUL|PLAYER")
    return tonumber(r) or 0
end
local function debuffRemain(id)
    local r = Engine.getDebuff("target", id, "HARMFUL|PLAYER")
    return tonumber(r) or 0
end
local function aoeCount()
    return U.aoe(30)  -- 远程职业按 30 码统计多目标
end
-- 星涌按充能判定: 有可用层数即视为就绪, 满层必须立即打掉防溢出
local function starsurgeCharges()
    if HuaGuDuo.Expansion and HuaGuDuo.Expansion.GetSpellCharges then
        local cur, maxc = HuaGuDuo.Expansion.GetSpellCharges(SpellId.Starsurge)
        return tonumber(cur) or 0, tonumber(maxc) or 0
    end
    return nil, nil
end

local function APLCallback_Balance()
    local NextSpellID = 6603

    if not UnitExists("target") or UnitIsDead("target") or not UnitCanAttack("player", "target") then return NextSpellID end

    local win    = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
    local aoe    = aoeCount()
    local lunar  = buffRemain(AuraId.LunarEclipse) > 0
    local solar  = buffRemain(AuraId.SolarEclipse) > 0
    local caUp   = buffRemain(AuraId.CelestialAlign) > 0
    local moving = U.moving()
    local mfRem  = debuffRemain(AuraId.MoonfireDot)
    local sfRem  = debuffRemain(AuraId.SunfireDot)
    -- 按"剩余时间 vs 剩余跳数"判定, 双DoT都在时不会提前补
    local mfRefresh = U.dotRefresh(mfRem, MOONFIRE_DUR, MOONFIRE_TICKS, win)
    local sfRefresh = U.dotRefresh(sfRem, SUNFIRE_DUR, SUNFIRE_TICKS, win)
    local ssCur, ssMax = starsurgeCharges()
    local ssReady = U.ready(SpellId.Starsurge)
    if ssCur and ssCur >= 1 then ssReady = true end

    for i = 1, 1 do
        -- 0. 枭兽形态: 开战前必须开
        if buffRemain(AuraId.MoonkinForm) <= 0 then
            NextSpellID = SpellId.MoonkinForm
            break
        end

        -- 1. 爆发: 超凡之盟(双蚀待遇, 与自然之力对齐) + 化身:艾维娜(月蚀强化)
        if config.autoBurst and U.known(SpellId.CelestialAlignment) and not caUp and U.ready(SpellId.CelestialAlignment)
            and (lunar or solar or aoe >= STARFALL_AOE) then
            NextSpellID = SpellId.CelestialAlignment
            break
        end
        if config.autoBurst and U.known(SpellId.IncarnationElune) and U.ready(SpellId.IncarnationElune)
            and (caUp or lunar) then
            NextSpellID = SpellId.IncarnationElune
            break
        end
        -- 自然之力: 与超凡之盟/月蚀AOE窗口对齐
        if config.autoBurst and U.known(SpellId.ForceOfNature) and U.ready(SpellId.ForceOfNature)
            and (caUp or (lunar and aoe >= STARFALL_AOE)) then
            NextSpellID = SpellId.ForceOfNature
            break
        end
        -- 激活: 法力不足时回蓝
        if U.known(SpellId.Innervate) and U.ready(SpellId.Innervate) and U.pct(0) < INNERVATE_MANA then
            NextSpellID = SpellId.Innervate
            break
        end

        -- 2. 星涌术: 坠星proc瞬发优先; 充能满层立即倾泻防溢出; 蚀内按充能使用
        local ssChargeOk = (ssCur and ssCur > 0) or (not ssCur and ssReady)
        if ssReady and (buffRemain(AuraId.ShootingStars) > 0
            or (ssCur and ssMax and ssMax > 0 and ssCur >= STARSURGE_CAP)
            or (ssChargeOk and (lunar or solar or caUp))) then
            NextSpellID = SpellId.Starsurge
            break
        end

        -- 3. 双DoT保持: 优先补剩余更短的一条; 移动时也用瞬发DoT
        if mfRefresh and (mfRem <= sfRem or not sfRefresh) then
            NextSpellID = SpellId.Moonfire
            break
        end
        if sfRefresh then
            NextSpellID = SpellId.Sunfire
            break
        end
        if mfRefresh then
            NextSpellID = SpellId.Moonfire
            break
        end

        -- 4. 星辰坠落: 2+目标或超凡爆发窗口, 身上已有则不重叠
        if config.useAoE and U.ready(SpellId.Starfall)
            and (aoe >= STARFALL_AOE or caUp) and buffRemain(AuraId.StarfallBuff) <= 0 then
            NextSpellID = SpellId.Starfall
            break
        end

        -- 5. AOE(2+目标): 月蚀/超凡用星体风暴, 日蚀用飓风; 法力不足退回单体填充
        if config.useAoE and aoe >= HURRICANE_AOE and U.pct(0) > 20 then
            if lunar or caUp then
                if U.known(SpellId.AstralStorm) and U.usable(SpellId.AstralStorm) then
                    NextSpellID = SpellId.AstralStorm
                    break
                end
                NextSpellID = SpellId.Hurricane
                break
            elseif solar then
                NextSpellID = SpellId.Hurricane
                break
            end
        end

        -- 6. 移动施法: 只能瞬发, 星涌/星坠已在前面处理, 无DoT可补则平砍
        if moving then
            NextSpellID = 6603
            break
        end

        -- 7. 填充按当前蚀相: 月蚀/超凡星火, 日蚀愤怒, 无蚀按读条推进
        if caUp or lunar then
            if U.usable(SpellId.Starfire) then
                NextSpellID = SpellId.Starfire
                break
            end
        elseif solar then
            if U.usable(SpellId.Wrath) then
                NextSpellID = SpellId.Wrath
                break
            end
        else
            -- 无蚀相: 默认愤怒推进月蚀(与旧循环一致), 愤怒不可用再星火
            if U.usable(SpellId.Wrath) then
                NextSpellID = SpellId.Wrath
                break
            end
            if U.usable(SpellId.Starfire) then
                NextSpellID = SpellId.Starfire
                break
            end
        end

        NextSpellID = 6603
        break
    end

    return NextSpellID
end

HuaGuDuo.APL_Balance = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Balance,
    Name = "平衡德鲁伊",
    config = config,
    Specials = {
        { 9000001, "爆发(超凡之盟/化身)", "auto" },
    },
    debug = function()
        return string.format("月蚀=%s 日蚀=%s | 坠星=%.1fs | 月火=%.1fs 阳炎=%.1fs | 星涌CD=%.1fs | 星辰坠落CD=%.1fs | AOE=%d",
            buffRemain(AuraId.LunarEclipse) > 0 and "是" or "否",
            buffRemain(AuraId.SolarEclipse) > 0 and "是" or "否",
            buffRemain(AuraId.ShootingStars),
            debuffRemain(AuraId.MoonfireDot),
            debuffRemain(AuraId.SunfireDot),
            Engine.getSpellCD(SpellId.Starsurge),
            Engine.getSpellCD(SpellId.Starfall),
            aoeCount())
    end,
}
HuaGuDuo.APL_Balance.key = "DRUID:BALANCE"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DRUID = HuaGuDuo.APLs.DRUID or {}
HuaGuDuo.APLs.DRUID.BALANCE = HuaGuDuo.APL_Balance
return HuaGuDuo.APL_Balance
