--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
local Engine = HuaGuDuo.Engine  -- 引擎引用(防加载期/函数内裸引用nil)
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]
local U = HuaGuDuo.APLUtil     -- 公共判定层(HGD_APLUtil.lua, TOC 已先加载)
--[[
  邪恶死亡骑士 APL (MoP 5.5.4 / 社区模板 正版 mists 数据 + 社区 5.4 标准循环)
  循环来源: 社区模板/apls_simc/DeathKnightUnholy.simc (Festerblight/标准)
            + 5.5.4数据/DEATHKNIGHT.md (ID/译名权威)
  核心: 5层暗影灌注(ShadowInfusion)->黑暗突变(DarkTransformation)强化食尸鬼;
        天灾打击(ScourgeStrike)按疾病数加成主输出; 死亡缠绕(DeathCoil)泄符能+叠灌注;
        35%血灵魂收割(SoulReaper)斩杀; 召唤石像鬼+亡者大军爆发对齐; 多目标血液沸腾/传染+死亡凋零。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_UnholyDK then return HuaGuDuo.APL_UnholyDK end

-- 本地配置 (APL 自定义开关)
local config = {
    autoBurst     = true,   -- 专精爆发总开关(必含,默认 true;与 Loader BurstDefs 绑定)
    autoInterrupt = true,   -- 心灵冰冻打断 (默认开)
    smartAOE     = true,   -- 多目标血液沸腾/传染+死亡凋零 (默认开)
    executePct   = 35,     -- 灵魂收割斩杀线(%)
}

local HGDParam = { config = config }

-- 阈值常量(中文注释)
local DISEASE_DUR    = 30   -- 疾病持续(秒)
local DISEASE_TICKS  = 10   -- 疾病总跳数(3秒一跳)
local AOE_BOIL       = 3    -- 血液沸腾/死亡凋零目标数
local RP_DUMP_FLOOR  = 20   -- 符能距上限不足该值即泄

-- 技能ID表 (来自 5.5.4数据/DEATHKNIGHT.md + hekili mists DeathKnightUnholy.lua 交叉核对)
local SpellId = {
    ScourgeStrike     = 55090,  -- 天灾打击 (主输出,按疾病数加成)
    FesteringStrike   = 85948,  -- 脓疮打击 (血+冰符文 -> 转成死亡符文供天灾打击)
    DarkTransformation= 63560,  -- 黑暗突变 (5层暗影灌注变身食尸鬼)
    DeathCoil         = 47541,  -- 死亡缠绕 (泄符能+叠暗影灌注)
    PlagueStrike      = 45462,  -- 瘟疫打击 (上血之疫病)
    IcyTouch          = 45477,  -- 冰冷触摸 (上冰霜疫病)
    DeathAndDecay     = 43265,  -- 死亡凋零 (AOE)
    Outbreak          = 77575,  -- 疾病暴发 (瞬间双病)
    SummonGargoyle    = 49206,  -- 召唤石像鬼 (邪恶爆发,180s)
    RaiseDead         = 46584,  -- 召唤食尸鬼
    ArmyOfTheDead     = 42650,  -- 亡者大军 (长CD爆发)
    SoulReaper        = 130736, -- 灵魂收割 (35%血斩杀,5.3加入)
    UnholyBlight      = 115989, -- 邪恶虫群 (天赋,扩散疾病)
    HornOfWinter      = 57330,  -- 寒冬号角 (力量buff/填充)
    EmpowerRuneWeapon = 47568,  -- 符文武器增效 (瞬间回符文+符能)
    BloodBoil         = 48721,  -- 血液沸腾 (AOE, hekili mists 核实; 注意非50842)
    Pestilence        = 50842,  -- 传染 (扩散疾病, hekili mists 核实)
    MindFreeze        = 47528,  -- 心灵冰冻 (打断)
    AutoAttack        = 6603,   -- 平砍占位(勿改)
    BurstPlaceholder  = 9000001,-- 爆发宏占位(勿改)
}

-- 光环ID表
local AuraId = {
    ShadowInfusion   = 91342,  -- 暗影灌注(叠层,max5,强化食尸鬼) PLAYER
    DarkTransformation= 63560, -- 黑暗突变(BUFF,食尸鬼变身)
    SuddenDoom       = 81340,  -- 突然末日(proc,免费死亡缠绕) PLAYER
    BloodPlague      = 55078,  -- 血之疫病(目标)
    FrostFever       = 55095,  -- 冰霜疫病(目标)
    HornOfWinter     = 57330,  -- 寒冬号角(BUFF) PLAYER
}

-- 爆发宏: 专精爆发(召唤石像鬼)由 autoBurst 控制; 种族/饰品/药水由引擎动态段按玩家实际生成
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 召唤石像鬼\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { SpellId.ScourgeStrike,      "spell", "天灾打击" },
    { SpellId.FesteringStrike,    "spell", "脓疮打击" },
    { SpellId.DeathCoil,          "spell", "死亡缠绕" },
    { SpellId.DarkTransformation, "spell", "黑暗突变" },
    { SpellId.SoulReaper,         "spell", "灵魂收割" },
    { SpellId.PlagueStrike,       "spell", "瘟疫打击" },
    { SpellId.IcyTouch,           "spell", "冰冷触摸" },
    { SpellId.Outbreak,           "spell", "疾病暴发" },
    { SpellId.DeathAndDecay,      "spell", "死亡凋零" },
    { SpellId.BloodBoil,          "spell", "血液沸腾" },
    { SpellId.Pestilence,         "spell", "传染" },
    { SpellId.UnholyBlight,       "spell", "邪恶虫群" },
    { SpellId.HornOfWinter,       "spell", "寒冬号角" },
    { SpellId.SummonGargoyle,     "spell", "召唤石像鬼" },
    { SpellId.RaiseDead,          "spell", "召唤食尸鬼" },
    { SpellId.ArmyOfTheDead,      "spell", "亡者大军" },
    { SpellId.EmpowerRuneWeapon, "spell", "符文武器增效" },
    { SpellId.MindFreeze,         "spell", "心灵冰冻" },
    { SpellId.BurstPlaceholder,   "macro", BurstMacroBody, GetSpellTexture("召唤石像鬼") },
    { SpellId.AutoAttack,         "macro", "/startattack" },
}

-- ==================== 主回调函数 ====================
local function APLCallback_UnholyDK()
    -- 边界兜底: 无有效目标直接平砍(协议)
    if not U.targetValid() then
        return SpellId.AutoAttack
    end

    local rp      = U.runicPower()          -- 符能
    local rpMax   = U.powerMax(6)
    local rs      = U.runes()               -- 符文状态(血/冰/邪/死就绪数)
    local aoe     = U.aoe()                 -- 近战默认 9.9 码
    local tHp     = U.hpPct()
    local bossFight = Engine.inBossFight and Engine.inBossFight() or false

    -- 目标疾病剩余(玩家施加)
    local ffRem = U.debuff(AuraId.FrostFever)
    local bpRem = U.debuff(AuraId.BloodPlague)

    -- 玩家proc/buff剩余 + 暗影灌注层数
    local sdRem = U.buff(AuraId.SuddenDoom)
    local siRem, siStacks = U.buff(AuraId.ShadowInfusion)
    siStacks = siStacks or 0
    local dtUp = U.buff(AuraId.DarkTransformation) > 0
        or ((Engine.getBuff("pet", AuraId.DarkTransformation, "HELPFUL") or 0) > 0)
    local hasPet = UnitExists("pet")

    -- 1) 打断(offGCD, 目标正在施法)
    if config.autoInterrupt and U.ready(SpellId.MindFreeze) then
        if UnitCastingInfo("target") or UnitChannelInfo("target") then
            return SpellId.MindFreeze
        end
    end

    -- 2) 食尸鬼缺失才召唤(不在CD中重复推荐; 有宠物时整段跳过)
    if not hasPet and U.known(SpellId.RaiseDead) and U.ready(SpellId.RaiseDead) then
        return SpellId.RaiseDead
    end

    -- 3) 爆发窗口: 召唤石像鬼CD就绪且双病在身时开爆发宏(种族/饰品/药水动态段)
    if config.autoBurst and U.ready(SpellId.SummonGargoyle) and bpRem > 0 and ffRem > 0 then
        return SpellId.BurstPlaceholder
    end

    -- 3.5) 亡者大军: 仅开场/长战且未进战斗时引导
    if config.autoBurst and bossFight and tHp >= 90 and not InCombatLockdown()
       and U.ready(SpellId.ArmyOfTheDead) and U.known(SpellId.ArmyOfTheDead) then
        return SpellId.ArmyOfTheDead
    end

    -- 4) 双病保持: 断病优先 Outbreak; 否则单技能补; 近到期按剩余跳数刷新
    if bpRem <= 0 or ffRem <= 0 then
        if U.ready(SpellId.Outbreak) then return SpellId.Outbreak end
        if bpRem <= 0 and U.ready(SpellId.PlagueStrike) then return SpellId.PlagueStrike end
        if ffRem <= 0 and U.ready(SpellId.IcyTouch) then return SpellId.IcyTouch end
    elseif U.dotRefresh(bpRem, DISEASE_DUR, DISEASE_TICKS) then
        if U.ready(SpellId.Outbreak) then return SpellId.Outbreak end
        if U.ready(SpellId.PlagueStrike) then return SpellId.PlagueStrike end
    elseif U.dotRefresh(ffRem, DISEASE_DUR, DISEASE_TICKS) then
        if U.ready(SpellId.Outbreak) then return SpellId.Outbreak end
        if U.ready(SpellId.IcyTouch) then return SpellId.IcyTouch end
    end

    -- 5) 斩杀: 目标血量<=35% 灵魂收割
    if tHp <= config.executePct and U.ready(SpellId.SoulReaper) and U.usable(SpellId.SoulReaper) then
        return SpellId.SoulReaper
    end

    -- 6) 5层暗影灌注 + 食尸鬼在场 -> 黑暗突变(层数不足/无宠时 isUsable 兜底不推)
    if siStacks >= 5 and hasPet and U.ready(SpellId.DarkTransformation)
       and U.usable(SpellId.DarkTransformation) then
        return SpellId.DarkTransformation
    end

    -- 7) 突然末日(SuddenDoom)免费死亡缠绕: 优先打出, 不浪费proc
    if sdRem > 0 and U.ready(SpellId.DeathCoil) and U.usable(SpellId.DeathCoil) then
        return SpellId.DeathCoil
    end

    -- 8) 符能防溢出: 天灾/脓疮一次产20符能, 提前到 上限-20 泄
    if rp >= (rpMax - RP_DUMP_FLOOR) and U.ready(SpellId.DeathCoil)
       and U.usable(SpellId.DeathCoil) then
        return SpellId.DeathCoil
    end

    -- 9) 多目标 >=3: 邪恶虫群(天赋) -> 传染 -> 死亡凋零 -> 血液沸腾
    if config.smartAOE and aoe >= AOE_BOIL then
        if U.known(SpellId.UnholyBlight) and U.ready(SpellId.UnholyBlight) then return SpellId.UnholyBlight end
        if bpRem > 0 and ffRem > 0 and U.ready(SpellId.Pestilence) then return SpellId.Pestilence end
        if U.ready(SpellId.DeathAndDecay) and U.usable(SpellId.DeathAndDecay) then return SpellId.DeathAndDecay end
        if U.ready(SpellId.BloodBoil) and U.usable(SpellId.BloodBoil) then return SpellId.BloodBoil end
    end

    -- 10) 天灾打击主输出: 邪恶/死亡符文就绪时打(疾病数越多伤害越高)
    if (rs.unholy >= 1 or rs.death >= 1) and U.ready(SpellId.ScourgeStrike)
       and U.usable(SpellId.ScourgeStrike) then
        return SpellId.ScourgeStrike
    end

    -- 11) 脓疮打击: 血+冰成对就绪 -> 转死亡符文, 防止血/冰符文回复空转
    if rs.blood >= 1 and rs.frost >= 1 and U.ready(SpellId.FesteringStrike)
       and U.usable(SpellId.FesteringStrike) then
        return SpellId.FesteringStrike
    end

    -- 12) 死亡缠绕叠灌注: 黑暗突变未开且灌注<5层时, 符能>=40 主动打
    if (not dtUp) and siStacks < 5 and rp >= 40
       and U.ready(SpellId.DeathCoil) and U.usable(SpellId.DeathCoil) then
        return SpellId.DeathCoil
    end

    -- 13) 死亡凋零(单目标也铺, 给石像鬼窗口/邪恶符文填充)
    if U.ready(SpellId.DeathAndDecay) and U.usable(SpellId.DeathAndDecay) then
        return SpellId.DeathAndDecay
    end

    -- 14) 寒冬号角填充(buff断且符能不满)
    if U.buff(AuraId.HornOfWinter) <= 0 and U.ready(SpellId.HornOfWinter) and rp < (rpMax - 10) then
        return SpellId.HornOfWinter
    end

    return SpellId.AutoAttack
end

HuaGuDuo.APL_UnholyDK = {
    enabled = true,
    ActionList = ActionList,
    Callback = rangeGuard(APLCallback_UnholyDK),
    Name = "邪恶死亡骑士",
    config = config,
    Specials = {
        { SpellId.BurstPlaceholder, "爆发(召唤石像鬼)", "auto" },
    },
    debug = function()
        local function gbf(id)
            local r, s = Engine.getBuff("player", id, "HELPFUL|PLAYER")
            return (r and math.floor(r) or "nil") .. "/" .. tostring(s or "nil")
        end
        local function gdf(id)
            local r = Engine.getDebuff("target", id, "HARMFUL|PLAYER")
            return r and math.floor(r) or "nil"
        end
        local rs = U.runes()
        return string.format("符能=%s 符文(血/冰/邪/死)=%d/%d/%d/%d 暗影灌注=%s 突然末日=%s 冰霜疫病=%s 血之疫病=%s 号角=%s",
            tostring(U.runicPower()), rs.blood, rs.frost, rs.unholy, rs.death,
            gbf(AuraId.ShadowInfusion), gbf(AuraId.SuddenDoom),
            gdf(AuraId.FrostFever), gdf(AuraId.BloodPlague), gbf(AuraId.HornOfWinter))
    end,
}
HuaGuDuo.APL_UnholyDK.key = "DEATHKNIGHT:UNHOLY"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DEATHKNIGHT = HuaGuDuo.APLs.DEATHKNIGHT or {}
HuaGuDuo.APLs.DEATHKNIGHT.UNHOLY = HuaGuDuo.APL_UnholyDK
return HuaGuDuo.APL_UnholyDK
