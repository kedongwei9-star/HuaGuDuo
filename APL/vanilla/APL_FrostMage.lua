--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
--[[
  冰霜法师 Frost APL (经典60 Era 1.15.9 / 循环来源: wowsims/classic 法术ID + NGA经典60标准循环)
  循环来源: research/hekili/era/fallback_wowsims/mage/*.go (frostbolt/talents)
  核心(纯60特色): 寒冰箭填充; 纯60无召唤水元素(TBC天赋31687), 无深度冻结/寒冰指(WLK才有)。

  [A3 2026-12-30 数据审计: 语义按 Era 客户端重写 ——
   Era 里 12472 = 急速冷却(Cold Snap), 11958 = 寒冰屏障(Ice Block), **没有冰冷血脉**。
   原数据把 12472 当"冰冷血脉"、11958 当"急速冷却", 名字与真实技能语义全错:
     1) "冰冷血脉"在 Era 不存在, 按名施放的爆发宏永远放不出来;
     2) 11958 是保命技(寒冰屏障), 被当成输出爆发推荐是错的。
   重写口径:
     - 循环本体 = 寒冰箭; 急速冷却只重置冰系CD, 本身不产生伤害, 只保留为 Utility 行/爆发宏,
       不再每拍推荐(原实现把 12472 当爆发常驻推荐);
     - 寒冰屏障(11958)是防御技, 且随包语音索引里没有它的朗读音频, 因此不作为 ActionList 行
       (加行会触发 check_voice 的 noindex), 也不进循环判定。]
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Frost then return HuaGuDuo.APL_Frost end

local Engine = HuaGuDuo.Engine

local config = {
    autoBurst = true,       -- 爆发宏(急速冷却)总开关; Era 冰法循环本体只有寒冰箭
}

local WAParam = { config = config }

-- 技能ID表 (wowsims/classic era mage/*.go 的 SpellID, 纯60最高rank)
local SpellId = {
    Frostbolt  = 10181, -- 寒冰箭 (frostbolt.go:11, rank10 56级; rank11=25304为AQ)
    ColdSnap   = 12472, -- 急速冷却 (Era 语义: 重置冰系CD; 不是 WLK 的冰冷血脉)
}

-- 爆发宏 (§3 模板): 急速冷却
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 急速冷却\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("急速冷却") },
    { SpellId.ColdSnap,    "spell", "急速冷却" },
    { SpellId.Frostbolt,   "spell", "寒冰箭" },
    { 6603, "macro", "/startattack" },
}

local function APLCallback_Frost()
    local NextSpellID = 6603

    if not UnitExists("target") or UnitIsDead("target") then return NextSpellID end

    --[A3: Era 冰法没有可交的伤害爆发(无冰冷血脉/无深结/无冰指), 循环就是寒冰箭;
    --急速冷却若要交由玩家手动按(Utility 行), APL 不再把它当爆发每拍推]
    NextSpellID = SpellId.Frostbolt
    return NextSpellID
end

HuaGuDuo.APL_Frost = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Frost,
    Name = "NGA经典60 冰霜标准(寒冰箭)",
    config = config,
    Specials = {
        { 9000001, "爆发(急速冷却)", "auto" },
    },
    debug = function()
        return string.format("急速冷却CD=%.1fs | 寒冰箭CD=%.1fs | 法力=%.0f%%",
            Engine.getSpellCD(SpellId.ColdSnap),
            Engine.getSpellCD(SpellId.Frostbolt),
            Engine.manaPct())
    end,
}
HuaGuDuo.APL_Frost.key = "MAGE:FROST"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MAGE = HuaGuDuo.APLs.MAGE or {}
HuaGuDuo.APLs.MAGE.FROST = HuaGuDuo.APL_Frost
return HuaGuDuo.APL_Frost
