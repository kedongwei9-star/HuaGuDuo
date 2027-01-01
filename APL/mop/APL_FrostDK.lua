--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
local Engine = HuaGuDuo.Engine  -- 引擎引用(防加载期/函数内裸引用nil)
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]
local U = HuaGuDuo.APLUtil     -- 公共判定层(HGD_APLUtil.lua, TOC 已先加载)
--[[
  冰霜死亡骑士 APL (MoP 5.5.4 / 社区模板 正版 mists 数据 + 社区 5.4 标准循环)
  循环来源: 社区模板/apls_simc/DeathKnightFrost.simc (Obliterate/Masterfrost)
            + 5.5.4数据/DEATHKNIGHT.md (ID/译名权威)
  核心: 双病(冰霜疫病/血之疫病)保持; 白霜(Rime)免费凛风冲击; 杀戮机器(KillingMachine)必爆湮灭(AoE 给凛风);
        湮灭在冰+邪成对符文就绪时打; 冰霜打击泄符能; 冰霜之柱/符文武器增效爆发; 多目标传染+血液沸腾+死亡凋零。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_FrostDK then return HuaGuDuo.APL_FrostDK end

-- 本地配置 (APL 自定义开关)
local config = {
    autoBurst     = true,   -- 专精爆发总开关(必含,默认 true;与 Loader BurstDefs 绑定)
    autoInterrupt = true,   -- 心灵冰冻打断 (默认开)
    smartAOE     = true,   -- 多目标传染+血液沸腾+死亡凋零 (默认开)
}

local HGDParam = { config = config }

-- 阈值常量(中文注释)
local DISEASE_DUR   = 30    -- 疾病持续(秒)
local DISEASE_TICKS = 10    -- 疾病总跳数(3秒一跳)
local EXECUTE_PCT   = 35    -- 灵魂收割斩杀线
local AOE_BOIL      = 3     -- 血液沸腾/死亡凋零目标数

-- 技能ID表 (全部来自 5.5.4数据/DEATHKNIGHT.md + hekili mists DeathKnightFrost.lua 交叉核对)
local SpellId = {
    Obliterate       = 49020,  -- 湮灭 (注意: MoP=49020, 非 WLK 51425)
    HowlingBlast     = 49184,  -- 凛风冲击
    FrostStrike      = 49143,  -- 冰霜打击 (泄符能)
    IcyTouch         = 45477,  -- 冰冷触摸 (上冰霜疫病)
    PlagueStrike     = 45462,  -- 瘟疫打击 (上血之疫病)
    DeathAndDecay    = 43265,  -- 死亡凋零 (AOE)
    BloodBoil        = 48721,  -- 血液沸腾 (AOE; 非血专精可能不可用, 用 isUsable 兜底)
    Outbreak         = 77575,  -- 疾病暴发 (瞬间双病)
    SoulReaper       = 130735, -- 灵魂收割 (35%血斩杀, 冰霜版本)
    HornOfWinter     = 57330,  -- 寒冬号角 (力量buff/填充)
    PillarOfFrost    = 51271,  -- 冰霜之柱 (爆发,+20%力量20s)
    EmpowerRuneWeapon= 47568,  -- 符文武器增效 (瞬间回符文+符能)
    ArmyOfTheDead    = 42650,  -- 亡者大军 (长CD爆发/开场)
    MindFreeze       = 47528,  -- 心灵冰冻 (打断)
    Pestilence       = 50842,  -- 传染 (AOE 扩散疾病)
    AutoAttack       = 6603,   -- 平砍占位(勿改)
    BurstPlaceholder = 9000001,-- 爆发宏占位(勿改)
}

-- 光环ID表
local AuraId = {
    KillingMachine = 51124,  -- 杀戮机器(proc,必爆) PLAYER
    Rime           = 59052,  -- 白霜/凛风免费(proc) PLAYER
    BloodPlague    = 55078,  -- 血之疫病(目标)
    FrostFever     = 55095,  -- 冰霜疫病(目标)
    PillarOfFrost  = 51271,  -- 冰霜之柱(BUFF) PLAYER
    HornOfWinter   = 57330,  -- 寒冬号角(BUFF) PLAYER
}

-- 爆发宏: 专精爆发(冰霜之柱)由 autoBurst 控制; 种族/饰品/药水由引擎动态段按玩家实际生成
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 冰霜之柱\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { SpellId.Obliterate,        "spell", "湮灭" },
    { SpellId.HowlingBlast,      "spell", "凛风冲击" },
    { SpellId.FrostStrike,       "spell", "冰霜打击" },
    { SpellId.IcyTouch,          "spell", "冰冷触摸" },
    { SpellId.PlagueStrike,      "spell", "瘟疫打击" },
    { SpellId.Outbreak,          "spell", "疾病暴发" },
    { SpellId.DeathAndDecay,     "spell", "死亡凋零" },
    { SpellId.BloodBoil,         "spell", "血液沸腾" },
    { SpellId.Pestilence,        "spell", "传染" },
    { SpellId.SoulReaper,        "spell", "灵魂收割" },
    { SpellId.HornOfWinter,      "spell", "寒冬号角" },
    { SpellId.PillarOfFrost,     "spell", "冰霜之柱" },
    { SpellId.EmpowerRuneWeapon, "spell", "符文武器增效" },
    { SpellId.ArmyOfTheDead,     "spell", "亡者大军" },
    { SpellId.MindFreeze,        "spell", "心灵冰冻" },
    { SpellId.BurstPlaceholder,  "macro", BurstMacroBody, GetSpellTexture("冰霜之柱") },
    { SpellId.AutoAttack,        "macro", "/startattack" },
}

-- ==================== 主回调函数 ====================
local function APLCallback_FrostDK()
    -- 边界兜底: 无有效目标直接平砍(协议)
    if not U.targetValid() then
        return SpellId.AutoAttack
    end

    local rp      = U.runicPower()          -- 符能
    local rpMax   = U.powerMax(6)
    local rs      = U.runes()               -- 符文状态(血/冰/邪/死就绪数+成对判定)
    local aoe     = U.aoe()                 -- 近战默认 9.9 码
    local tHp     = U.hpPct()
    local bossFight = Engine.inBossFight and Engine.inBossFight() or false

    -- 目标疾病剩余(只看玩家施加上的)
    local ffRem = U.debuff(AuraId.FrostFever)
    local bpRem = U.debuff(AuraId.BloodPlague)

    -- 玩家proc/buff
    local kmRem   = U.buff(AuraId.KillingMachine)
    local rimeRem = U.buff(AuraId.Rime)
    local pillarRem = U.buff(AuraId.PillarOfFrost)

    -- 1) 打断(offGCD, 目标正在施法)
    if config.autoInterrupt and U.ready(SpellId.MindFreeze) then
        if UnitCastingInfo("target") or UnitChannelInfo("target") then
            return SpellId.MindFreeze
        end
    end

    -- 2) 爆发窗口: 冰霜之柱CD就绪且自身无buff时开爆发宏(含种族/饰品/药水动态段)
    --[2026-12-30 APL审计: 补 known 门 —— 未学冰霜之柱时 CD 恒 0, 条件恒真顶死循环]
    if config.autoBurst and pillarRem <= 0 and U.known(SpellId.PillarOfFrost)
        and U.ready(SpellId.PillarOfFrost) then
        return SpellId.BurstPlaceholder
    end

    -- 2.5) 爆发内补符文武器增效: 冰霜之柱期间符文不足即补, 与爆发对齐
    if config.autoBurst and pillarRem > 0 and rs.total <= 2 and U.ready(SpellId.EmpowerRuneWeapon) then
        return SpellId.EmpowerRuneWeapon
    end

    -- 2.6) 亡者大军: 仅开场/长战且未进战斗时引导, 避免战斗中站桩
    if config.autoBurst and bossFight and tHp >= 90 and not InCombatLockdown()
       and U.ready(SpellId.ArmyOfTheDead) and U.known(SpellId.ArmyOfTheDead) then
        return SpellId.ArmyOfTheDead
    end

    -- 3) 双病保持: 断病优先 Outbreak 瞬间上双病; 否则单技能补; 近到期按剩余跳数刷新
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

    -- 4) 斩杀: 灵魂收割 <35% (疾病在身时收益最高)
    if tHp < EXECUTE_PCT and (bpRem > 0 and ffRem > 0) and U.ready(SpellId.SoulReaper)
       and U.usable(SpellId.SoulReaper) then
        return SpellId.SoulReaper
    end

    -- 5) 白霜(Rime): 免费凛风冲击优先, 不浪费proc
    if rimeRem > 0 and U.ready(SpellId.HowlingBlast) then
        return SpellId.HowlingBlast
    end

    -- 6) 多目标 3+: 传染扩散 -> 死亡凋零 -> 血液沸腾; 2+ 用凛风冲击
    if config.smartAOE and aoe >= AOE_BOIL then
        if bpRem > 0 and ffRem > 0 and U.ready(SpellId.Pestilence) then return SpellId.Pestilence end
        if U.ready(SpellId.DeathAndDecay) and U.usable(SpellId.DeathAndDecay) then return SpellId.DeathAndDecay end
        if U.ready(SpellId.BloodBoil) and U.usable(SpellId.BloodBoil) then return SpellId.BloodBoil end
    end
    if aoe >= 2 and (rs.frost >= 1 or rs.death >= 1) and U.ready(SpellId.HowlingBlast)
       and U.usable(SpellId.HowlingBlast) then
        return SpellId.HowlingBlast
    end

    -- 7) 杀戮机器: 单体给湮灭(必爆), AoE 给凛风冲击(群体必爆)
    if kmRem > 0 then
        if aoe >= 2 and (rs.frost >= 1 or rs.death >= 1) and U.ready(SpellId.HowlingBlast)
           and U.usable(SpellId.HowlingBlast) then
            return SpellId.HowlingBlast
        end
        if rs.oblitPair and U.ready(SpellId.Obliterate) and U.usable(SpellId.Obliterate) then
            return SpellId.Obliterate
        end
    end

    -- 8) 符能防溢出: 湮灭一次产20符能, 提前到 上限-20 泄
    if rp >= (rpMax - 20) and U.ready(SpellId.FrostStrike) then
        return SpellId.FrostStrike
    end

    -- 9) 湮灭耗符文主输出: 冰+邪成对就绪就打, 不干等
    if rs.oblitPair and U.ready(SpellId.Obliterate) and U.usable(SpellId.Obliterate) then
        return SpellId.Obliterate
    end

    -- 10) 杀戮机器尚在但无符文 -> 必爆冰霜打击, 不浪费proc
    if kmRem > 0 and rp >= 30 and U.ready(SpellId.FrostStrike) then
        return SpellId.FrostStrike
    end

    -- 11) 凛风冲击(冰/死亡符文就绪时填充)
    if (rs.frost >= 1 or rs.death >= 1) and U.ready(SpellId.HowlingBlast)
       and U.usable(SpellId.HowlingBlast) then
        return SpellId.HowlingBlast
    end

    -- 12) 冰霜打击: 符能>=60 时持续泄, 防止下一次符文技能溢出
    if rp >= 60 and U.ready(SpellId.FrostStrike) then
        return SpellId.FrostStrike
    end

    -- 13) 寒冬号角填充(buff断且符能不满时)
    local hornRem = U.buff(AuraId.HornOfWinter)
    if hornRem <= 0 and U.ready(SpellId.HornOfWinter) and rp < (rpMax - 10) then
        return SpellId.HornOfWinter
    end

    return SpellId.AutoAttack
end

HuaGuDuo.APL_FrostDK = {
    enabled = true,
    ActionList = ActionList,
    Callback = rangeGuard(APLCallback_FrostDK),
    Name = "冰霜死亡骑士",
    config = config,
    Specials = {
        { SpellId.BurstPlaceholder, "爆发(冰霜之柱)", "auto" },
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
        return string.format("符能=%s 符文(血/冰/邪/死)=%d/%d/%d/%d 杀戮机器=%s 白霜=%s 冰霜疫病=%s 血之疫病=%s 号角=%s 冰霜之柱=%s",
            tostring(U.runicPower()), rs.blood, rs.frost, rs.unholy, rs.death,
            gbf(AuraId.KillingMachine), gbf(AuraId.Rime),
            gdf(AuraId.FrostFever), gdf(AuraId.BloodPlague),
            gbf(AuraId.HornOfWinter), gbf(AuraId.PillarOfFrost))
    end,
}
HuaGuDuo.APL_FrostDK.key = "DEATHKNIGHT:FROST"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DEATHKNIGHT = HuaGuDuo.APLs.DEATHKNIGHT or {}
HuaGuDuo.APLs.DEATHKNIGHT.FROST = HuaGuDuo.APL_FrostDK
return HuaGuDuo.APL_FrostDK
