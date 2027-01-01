--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
--[[
  野性德 Feral Druid (猫) APL (MoP 5.5.4 / 循环来源: 社区熊猫人猫德 + 社区循环模板)
  循环来源: 5.5.4数据/DRUID.md §二 + 社区模板/DruidFeral.lua
  核心: 野蛮咆哮常驻 -> 5星割裂 -> 斜掠保持 -> 清晰预兆免费撕碎 -> 猛虎之怒泄能 -> 狂暴爆发;
        <=25%血用5星凶猛撕咬刷新割裂; 4+目标横扫AOE
  资源规划(4.4-mop.4):
    - 原始狂怒(16953): 攒星技暴击额外+1星 => 4星时下一发攒星技若暴击会溢出1星;
      割裂/咆哮安全且能量富余(狂暴期或能量快溢出)时, 4星直接撕咬把星"存"掉;
      斩杀期4星撕咬同样刷新割裂; 割裂将断而能量不够攒第5星时4星割裂救急
    - 能量池化: 终结技能量不足时等待回能(绝不在5星打攒星技); 猛虎之怒<35能开防浪费;
      eCapping(能量>=上限-15)时无视池化立即泄能
    - 割裂刷新利用MoP并入机制(剩余时间并入新DoT): 5星割裂允许提前补
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Feral then return HuaGuDuo.APL_Feral end

local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]
local U = HuaGuDuo.APLUtil

local config = {
    autoBurst = true,    -- 爆发总开关 (狂暴+猛虎之怒)
    useSwipe = true,     -- 4+目标横扫AOE
}

local HGDParam = { config = config }

-- 技能ID表 (来源: hekili mists/DruidFeral.lua + 5.5.4数据/DRUID.md §三)
local SpellId = {
    CatForm        = 768,    -- 猎豹形态 (社区模板 L2060)
    Shred          = 5221,   -- 撕碎 (社区模板 L2391)
    Rip            = 1079,   -- 割裂 (社区模板 L2365)
    Rake           = 1822,   -- 斜掠 (社区模板 L2269)
    FerociousBite  = 22568,  -- 凶猛撕咬 (社区模板 L2139)
    SavageRoar     = 52610,  -- 野蛮咆哮 (社区模板 L1832)
    Mangle         = 33876,  -- 裂伤(猫) (社区模板 L303)
    Thrash         = 106830, -- 痛击(猫) (社区模板 L758)
    Swipe          = 62078,  -- 横扫(猫) (研究md; 社区模板引用)
    TigersFury     = 5217,   -- 猛虎之怒 (社区模板 L2537)
    Berserk        = 106951, -- 狂暴 (社区模板 L2033)
}

local AuraId = {
    SavageRoar      = 52610, -- 野蛮咆哮buff(物理伤+40%)
    TigersFury      = 5217,  -- 猛虎之怒buff(+能量+伤)
    Berserk         = 106951, -- 狂暴buff(能耗减半)
    OmenOfClarity   = 135700, -- 清晰预兆(免费下一个技能, 社区模板 L500)
    RipDot          = 1079,   -- 割裂 目标DoT
    RakeDot         = 1822,   -- 斜掠 目标DoT
    ThrashDot       = 106830, -- 痛击 目标DoT
    CatForm         = 768,    -- 猎豹形态buff
}

-- 被动技能常量
local PRIMAL_FURY = 16953  -- 原始狂怒(野性被动): 攒星技暴击时额外获得1个连击点

-- 爆发宏 (§3 模板): 狂暴 + 猛虎之怒
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 狂暴\n/cast 猛虎之怒\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("狂暴") },
    { SpellId.Berserk,       "spell", "狂暴" },
    { SpellId.TigersFury,    "spell", "猛虎之怒" },
    { SpellId.SavageRoar,    "spell", "野蛮咆哮" },
    { SpellId.Rip,           "spell", "割裂" },
    { SpellId.Rake,          "spell", "斜掠" },
    { SpellId.FerociousBite, "spell", "凶猛撕咬" },
    { SpellId.Shred,         "spell", "撕碎" },
    { SpellId.Mangle,        "spell", "裂伤" },
    { SpellId.Swipe,         "spell", "横扫" },
    { SpellId.Thrash,        "spell", "痛击" },
    { SpellId.CatForm,       "spell", "猎豹形态" },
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
local function comboPoints()
    if not UnitExists("target") then return 0 end
    return U.cp()  -- 4 = COMBO_POINTS
end
local function energy()
    return U.energy()  -- 3 = ENERGY
end
local function energyMax()
    local m = U.powerMax(3)
    if not m or m <= 0 then return 100 end
    return m
end
local function aoeCount()
    return U.aoe()  -- 近战默认 9.9 码
end

local function APLCallback_Feral()
    local NextSpellID = 6603

    if not UnitExists("target") or UnitIsDead("target") then return NextSpellID end

    local win  = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
    local cp   = comboPoints()
    local en   = energy()
    local eMax = energyMax()
    local hpct = Engine.targetHpPct()
    local aoe  = aoeCount()
    local free = buffRemain(AuraId.OmenOfClarity) > 0
    local rip  = debuffRemain(AuraId.RipDot)
    local rake = debuffRemain(AuraId.RakeDot)
    local roar = buffRemain(AuraId.SavageRoar)
    local berserk = buffRemain(AuraId.Berserk) > 0
    local tfUp = buffRemain(AuraId.TigersFury) > 0
    -- 原始狂怒: 攒星技暴击额外+1星 => 4星是"危险星位", 暴击会溢出1星
    local hasPF = U.known(PRIMAL_FURY)
    -- 能量快溢出: 一GCD回12-15能, 达到上限-15必须立即泄能(无视一切池化)
    local eCapping = en >= eMax - 15
    -- 割裂按剩余跳数刷新(满16s/8跳, 读条前提前量=队列窗口)
    local ripRefresh = U.dotRefresh(rip, 16, 8, win)

    for i = 1, 1 do
        -- 0. 猎豹形态: 不在猫形态则补
        if buffRemain(AuraId.CatForm) <= 0 then
            NextSpellID = SpellId.CatForm
            break
        end

        -- 1. 猛虎之怒: 能量<35且CD就绪(+60能量不溢出才赚)
        if en < 35 and Engine.getSpellCD(SpellId.TigersFury) <= win then
            NextSpellID = SpellId.TigersFury
            break
        end

        -- 2. 狂暴: 爆发窗口(对齐猛虎之怒或能量充足), config.autoBurst控制
        if config.autoBurst and U.known(SpellId.Berserk) and Engine.getSpellCD(SpellId.Berserk) <= win
            and (tfUp or en >= 30) then
            NextSpellID = SpellId.Berserk
            break
        end

        -- 3. 野蛮咆哮常驻: <3s且CP>=1; 能量不足则池化等25能(咆哮40%增伤优先级最高)
        if roar < 3 and cp >= 1 then
            if en >= 25 or eCapping then
                NextSpellID = SpellId.SavageRoar
            end
            break  -- 能量不够: 等待回能(6603平砍)
        end

        -- 4. 终结技(CP>=5): 5星绝不打攒星技(原始狂怒下暴击浪费更大)
        if cp >= 5 then
            -- 4a. 斩杀期: 5星撕咬刷新割裂(血脉偾张), 割裂需在场
            if hpct <= 25 and rip > 0 and (en >= 25 or eCapping) then
                NextSpellID = SpellId.FerociousBite
                break
            end
            -- 4b. 割裂按剩余跳数将断(16s/8跳): 立即5星割裂
            if ripRefresh and (en >= 30 or eCapping) then
                NextSpellID = SpellId.Rip
                break
            end
            -- 4c. 咆哮也将断(<6s): 5星咆哮直接续(42s)
            if roar < 6 and (en >= 25 or eCapping) then
                NextSpellID = SpellId.SavageRoar
                break
            end
            -- 4d. 双buff安全且割裂无需刷新: 高能量撕咬(额外25能转化为伤害); 狂暴期能耗减半放宽
            if not ripRefresh and roar > 6 and (en >= 50 or (berserk and en >= 25) or eCapping) then
                NextSpellID = SpellId.FerociousBite
                break
            end
            -- 4e. 5星绝不打攒星技: 只等能量泄终结技, 防止暴击溢出星
            break
        end

        -- 5. 原始狂怒4星规划: 攒星技暴击会溢出1星
        if cp == 4 and hasPF then
            -- 5a. 斩杀期4星撕咬也刷新割裂, 不赌第5星
            if hpct <= 25 and rip > 0 and (en >= 25 or eCapping) then
                NextSpellID = SpellId.FerociousBite
                break
            end
            -- 5b. 双buff安全且能量富余(狂暴/快溢出): 4星撕咬把星"存"掉, 防暴击溢星
            if rip > 8 and roar > 6 and (berserk or eCapping) and en >= 25 then
                NextSpellID = SpellId.FerociousBite
                break
            end
            -- 5c. 割裂将断且能量不够攒第5星(30-39能): 4星割裂救急防断档
            if ripRefresh and en >= 30 and en < 40 then
                NextSpellID = SpellId.Rip
                break
            end
        end

        -- 6. 斜掠保持: 按剩余跳数刷新(15s/5跳), 35能
        if U.dotRefresh(rake, 15, 5, win) and (en >= 35 or eCapping) then
            NextSpellID = SpellId.Rake
            break
        end

        -- 7. 清晰预兆: 免费撕碎(AOE时免费痛击)
        if free then
            if aoe >= 3 then
                NextSpellID = SpellId.Thrash
            else
                NextSpellID = SpellId.Shred
            end
            break
        end

        -- 8. AOE: 5+目标横扫优先; 4+目标横扫(45能); 3+目标痛击DoT(50能, 2~3目标保持)
        if config.useSwipe and aoe >= 4 and (en >= 45 or eCapping) then
            NextSpellID = SpellId.Swipe
            break
        end
        if aoe >= 3 and U.dotRefresh(debuffRemain(AuraId.ThrashDot), 15, 5, win) and (en >= 50 or eCapping) then
            NextSpellID = SpellId.Thrash
            break
        end

        -- 9. 攒星: 撕碎(40能); 能量快溢出时无视池化立即泄
        if en >= 40 or eCapping then
            NextSpellID = SpellId.Shred
            break
        end

        -- 10. 低能量: 显示撕碎为下一动作(等回能)
        NextSpellID = SpellId.Shred
        break
    end

    return NextSpellID
end

HuaGuDuo.APL_Feral = {
    enabled = true,
    ActionList = ActionList,
    Callback = rangeGuard(APLCallback_Feral),
    Name = "野性德鲁伊",
    config = config,
    Specials = {
        { 9000001, "爆发(狂暴/猛虎之怒)", "auto" },
    },
    debug = function()
        return string.format("CP=%d/5 | 能量=%d/%d | 野蛮咆哮=%.1fs | 割裂=%.1fs | 斜掠=%.1fs | 清晰预兆=%s | 原始狂怒=%s | 目标血=%.1f%% | AOE=%d",
            comboPoints(),
            energy(),
            energyMax(),
            buffRemain(AuraId.SavageRoar),
            debuffRemain(AuraId.RipDot),
            debuffRemain(AuraId.RakeDot),
            buffRemain(AuraId.OmenOfClarity) > 0 and "免费" or "无",
            Engine.isSpellKnown(PRIMAL_FURY) and "暴击+星" or "无",
            Engine.targetHpPct(),
            aoeCount())
    end,
}
HuaGuDuo.APL_Feral.key = "DRUID:FERAL"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DRUID = HuaGuDuo.APLs.DRUID or {}
HuaGuDuo.APLs.DRUID.FERAL = HuaGuDuo.APL_Feral
return HuaGuDuo.APL_Feral
