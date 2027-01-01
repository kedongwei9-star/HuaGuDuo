--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  暗影牧师 Shadow Priest APL（燃烧的远征周年服 2.5.x / TBC）
  参考: wowsims/tbc priest shadow + Hekili-TBC 暗牧；技能ID经 TalentEmuX/Data/bcc.lua 校验
  TBC 真实机制:
    - 吸血鬼之触(34917)/暗言术：痛(25368)/噬灵瘟疫(25467, 仅亡灵)三DoT + 心灵震爆/精神鞭笞填充；
    - 暗影恶魔(34433)、能量灌注(10060, 对自己)、心灵专注+心灵震爆 为可选爆发(按已学天赋分流)；
    - 暗言术：灭(32996)有反伤, 自身血量过低不推荐；
    - 无精神灼烧/暗影宝珠/心灵尖啸雕文(WLK机制)。
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Shadow then return HuaGuDuo.APL_Shadow end

local Engine = HuaGuDuo.Engine

local config = {
    autoBurst = true,
    useDevouringPlague = true, -- 仅亡灵牧师
    useSWDeath = true,
    swDeathMinHp = 25,         -- 自身血量低于该百分比不打死(反伤会自杀)
    swDeathTargetHp = 20,      -- 目标血量高于该百分比不打死(仅斩杀段使用)
    refreshVTPain = 1.5,
}

local WAParam = { config = config }

local SpellId = {
    MindBlast       = 25375, -- 心灵震爆 rank9
    MindFlay        = 25387, -- 精神鞭笞 rank7
    ShadowWordPain  = 25368, -- 暗言术：痛 rank10
    VampiricTouch   = 34917, -- 吸血鬼之触 rank3
    ShadowWordDeath = 32996, -- 暗言术：灭 rank3
    DevouringPlague = 25467, -- 噬灵瘟疫 rank6 (亡灵)
    Shadowfiend     = 34433, -- 暗影恶魔
    InnerFocus      = 14751, -- 心灵专注
    PowerInfusion   = 10060, -- 能量灌注
    Shadowform      = 15473, -- 暗影形态
    VampiricEmbrace = 15286, -- 吸血鬼的拥抱
    InnerFire       = 25431, -- 心灵之火 rank7
}

local AuraId = {
    Shadowform = 15473,
    InnerFocus = 14751,
    PowerInfusion = 10060,
    InnerFire = { 588, 7128, 602, 1006, 10951, 10952, 25431 }, -- 心灵之火 全部rank
    VampiricEmbrace = 15286,
}

-- 三个爆发宏(按已学天赋分流, 未学的不会返回, 也不塞进同一宏避免报错)
local burstDb = HuaGuDuoDB
local SfMacro = ""
local PiMacro = ""
local IfMacro = ""
if not (burstDb and burstDb.autoBurst == false) then
    SfMacro = "/cast 暗影恶魔\n"
    PiMacro = "/cast [@player] 能量灌注\n"
    IfMacro = "/cast 心灵专注\n/cast 心灵震爆\n"
end
SfMacro = SfMacro .. Engine.getBurstDynamicPart() .. ""

local ActionList = {
    { 9000001, "macro", SfMacro, GetSpellTexture(SpellId.Shadowfiend) },
    { 9000002, "macro", PiMacro, GetSpellTexture(SpellId.PowerInfusion) },
    { 9000003, "macro", IfMacro, GetSpellTexture(SpellId.InnerFocus) },
    { SpellId.Shadowform,      "spell", "暗影形态" },
    { SpellId.InnerFire,       "spell", "心灵之火" },
    { SpellId.VampiricEmbrace, "spell", "吸血鬼的拥抱" },
    { SpellId.VampiricTouch,   "spell", "吸血鬼之触" },
    { SpellId.ShadowWordPain,  "spell", "暗言术：痛" },
    { SpellId.DevouringPlague, "spell", "噬灵瘟疫" },
    { SpellId.MindBlast,       "spell", "心灵震爆" },
    { SpellId.ShadowWordDeath, "spell", "暗言术：灭" },
    { SpellId.MindFlay,        "spell", "精神鞭笞" },
    { 6603, "macro", "/startattack" },
}

-- ===== 辅助 =====
local function cd(id)
    return Engine.getSpellCD(id) or 0
end
local function winSec()
    return (Engine.getSpellQueueWindow and Engine.getSpellQueueWindow())
        or ((tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000)
end
local function ready(id)
    return Engine.isUsable(id) and cd(id) <= winSec()
end
local function buffRemain(id)
    return tonumber((Engine.getBuff("player", id, "HELPFUL|PLAYER"))) or 0
end
-- 任一rank的buff剩余秒(玩家可能只学了低rank, 不能只查最高rank的ID)
local function buffRemainAny(ids)
    local best = 0
    for i = 1, #ids do
        local r = tonumber((Engine.getBuff("player", ids[i], "HELPFUL|PLAYER"))) or 0
        if r > best then best = r end
    end
    return best
end
local function debuffRemain(id)
    return tonumber((Engine.getDebuff("target", id, "HARMFUL"))) or 0
end
local function manaPct()
    return tonumber(Engine.manaPct(0)) or 100
end
local function known(id)
    return Engine.isSpellKnown and Engine.isSpellKnown(id) or false
end
-- 任一rank已学(低等级玩家可能只学了低rank)
local function knownAny(ids)
    for i = 1, #ids do
        if known(ids[i]) then return true end
    end
    return false
end

-- ===== 决策 =====
-- 本地节流计时: mock/离线环境 CD 读取可能失败, 长CD技能若无本地节流会每帧洪泛推荐
local lastInnerFire, lastVampiricEmbrace, lastShadowfiend = 0, 0, 0
local lastInnerFocus = 0

local function inGroupOrRaid()
    return (IsInGroup and IsInGroup()) or (IsInRaid and IsInRaid()) or false
end
-- 目标剩余存活秒(无参); 999 = 无目标/无掉血速率(视为长期存活)
local function targetTimeToDie()
    return tonumber(Engine.getTargetDeadTime()) or 999
end

local function APLCallback_Shadow()
    if not UnitExists("target") or UnitIsDead("target") then return 6603 end

    local win = winSec()
    local mana = manaPct()
    local now = GetTime()
    local ttd = targetTimeToDie()

    -- 0) 心灵之火自身维持: 无 buff 才补, 本地 25s 节流
    --    (暗影形态下神圣系法术不可施放, 故仅在非暗影形态时补: 起手/出形态/复活后)
    --    放在暗影形态判断之前, 否则死亡复活后永远补不上心灵之火
    if knownAny(AuraId.InnerFire) and buffRemainAny(AuraId.InnerFire) <= 0
        and buffRemain(AuraId.Shadowform) <= 0
        and (now - lastInnerFire) >= 25 then
        lastInnerFire = now
        return SpellId.InnerFire
    end

    -- 0.1) 保持暗影形态
    if known(SpellId.Shadowform) and buffRemain(AuraId.Shadowform) <= 0 then
        if Engine.isUsable(SpellId.Shadowform) then return SpellId.Shadowform end
    end

    -- 0.2) 吸血鬼的拥抱: 组队/团队时给全队回血, 无 buff 才补, 本地 45s 节流
    if inGroupOrRaid() and known(SpellId.VampiricEmbrace)
        and buffRemain(AuraId.VampiricEmbrace) <= 0
        and (now - lastVampiricEmbrace) >= 45
        and Engine.isUsable(SpellId.VampiricEmbrace) then
        lastVampiricEmbrace = now
        return SpellId.VampiricEmbrace
    end

    -- 1) 暗影恶魔: CD 就绪 且 (法力<45% 应急回蓝 或 目标还能活>15s), 本地 120s 节流
    if config.autoBurst and known(SpellId.Shadowfiend)
        and cd(SpellId.Shadowfiend) <= win
        and (mana < 45 or ttd > 15)
        and (now - lastShadowfiend) >= 120 then
        lastShadowfiend = now
        return 9000001
    end

    -- 2) 能量灌注(戒律天赋, 对自己施放)
    if config.autoBurst and known(SpellId.PowerInfusion) and cd(SpellId.PowerInfusion) <= win then
        return 9000002
    end

    -- 3) 心灵专注 + 心灵震爆(心灵专注必暴击)
    --    本地 60s 节流 + 无该 buff 才用: 离线台 CD 读不到时避免每帧重复推荐同一宏(不可施放洪泛)
    if config.autoBurst and known(SpellId.InnerFocus) and cd(SpellId.InnerFocus) <= win
        and known(SpellId.MindBlast) and cd(SpellId.MindBlast) <= win
        and buffRemain(SpellId.InnerFocus) <= 0
        and ttd > 8 and (now - lastInnerFocus) >= 60 then
        lastInnerFocus = now
        return 9000003
    end

    -- 4) 吸血鬼之触 (15s): 目标剩余存活 < 6s 不再补, 直接走填充
    if known(SpellId.VampiricTouch) and ttd >= 6
        and debuffRemain(SpellId.VampiricTouch) <= (tonumber(config.refreshVTPain) or 1.5)
        and ready(SpellId.VampiricTouch) then
        return SpellId.VampiricTouch
    end

    -- 5) 暗言术：痛 (18s): 同一 ttd 门控
    if ttd >= 6 and debuffRemain(SpellId.ShadowWordPain) <= 2 and ready(SpellId.ShadowWordPain) then
        return SpellId.ShadowWordPain
    end

    -- 6) 噬灵瘟疫(亡灵牧师, 3min CD, 24s DoT)
    if config.useDevouringPlague and known(SpellId.DevouringPlague) and ttd >= 6
        and mana > 25 and ready(SpellId.DevouringPlague) then
        return SpellId.DevouringPlague
    end

    -- 7) 心灵震爆(主CD技能)
    if ready(SpellId.MindBlast) then return SpellId.MindBlast end

    -- 8) 暗言术：灭(有反伤): 仅斩杀段(目标<=20%) 且 自身>25% 才打
    if config.useSWDeath and known(SpellId.ShadowWordDeath) and ready(SpellId.ShadowWordDeath)
        and Engine.targetHpPct("target") <= (tonumber(config.swDeathTargetHp) or 20)
        and Engine.targetHpPct("player") > (tonumber(config.swDeathMinHp) or 25) then
        return SpellId.ShadowWordDeath
    end

    -- 9) 填充: 精神鞭笞
    if ready(SpellId.MindFlay) then return SpellId.MindFlay end

    return 6603
end

HuaGuDuo.APL_Shadow = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Shadow,
    Name = "wowsims/tbc 暗牧标准(三DoT+震爆/鞭笞)",
    config = config,
    Specials = {
        { 9000001, "爆发(暗影恶魔+饰品)", "auto" },
        { 9000002, "能量灌注(可选天赋)", "auto" },
        { 9000003, "心灵专注+震爆(可选天赋)", "auto" },
    },
    debug = function()
        return string.format("暗影形态=%.0fs | 触=%.1fs | 痛=%.1fs | 震爆CD=%.1fs | 灭CD=%.1fs | 自身血=%.0f%% | 法力=%.0f%%",
            buffRemain(AuraId.Shadowform),
            debuffRemain(SpellId.VampiricTouch), debuffRemain(SpellId.ShadowWordPain),
            cd(SpellId.MindBlast), cd(SpellId.ShadowWordDeath),
            Engine.targetHpPct("player"), manaPct())
    end,
}
HuaGuDuo.APL_Shadow.key = "PRIEST:SHADOW"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PRIEST = HuaGuDuo.APLs.PRIEST or {}
HuaGuDuo.APLs.PRIEST.SHADOW = HuaGuDuo.APL_Shadow
return HuaGuDuo.APL_Shadow
