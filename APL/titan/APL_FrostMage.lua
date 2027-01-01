--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
if HuaGuDuo.APL_FrostMage then return HuaGuDuo.APL_FrostMage end
local config = { autoBinglengxuemai=true,autoFirstBurst=true,autoJingxiang=true,autoJisulengque=true,summonWaterElemental=true,autoInterrupt=true }
local hgd_env = { config = config }
local HGDParam = hgd_env

local function splitStr(str, sep)
local result = {}
for part in string.gmatch(str, "[^" .. sep .. "]+") do
table.insert(result, part)
end
return result
end

local function getItemCountInBag(itemId)
local count = GetItemCount(itemId, false, false)
return count or 0
end

--[2026-10-08 v2.0 Bug修复: 光环查询filter修正]
local function getMyBuff(buffId)
local buffName, icon, count, debuffType, duration, expirationTime, source, isStealable, nameplateShowPersonal, spellId = HGD_GetUnitBuff("player", buffId, "HARMFUL")
if (buffName ~= nil) then
if((duration == nil) or (duration == 0)) then
return 999
else
return expirationTime - GetTime()
end
end
return 0
end

local function getMyDebuff(buffId)
local buffName, icon, count, debuffType, duration, expirationTime, source, isStealable, nameplateShowPersonal, spellId = HGD_GetUnitDebuff("player", buffId, "HARMFUL|PLAYER")
if (buffName ~= nil) then
if((duration == nil) or (duration == 0)) then
return 999
else
return expirationTime - GetTime()
end
end
return 0
end

local function getHPPercent(unit)
local currentHP = UnitHealth(unit)
local maxHP = UnitHealthMax(unit)
if maxHP == 0 then
return 0
end
local hpPercent = (currentHP / maxHP) * 100
hpPercent = math.floor(hpPercent * 10) / 10
return math.max(0, math.min(100, hpPercent))
end

--[2026-10-12 寒冰指层数读取修复(根因定位):
-- 时光服 UnitAura=retail 10值顺序(name, icon, count, debuffType, ..., spellId@10),
-- UnitBuff=WotLK 11值顺序(name, rank, icon, count, ..., spellId@11)。
-- HGD_GetUnitBuff 内部走 UnitAura (retail顺序, spellId@10正确匹配), 返回值中 count 在第3位。
-- 旧V2.3取第4位当count(实为debuffType) → 层数恒为1, 只能检测有无。]
local function getBuffStacks(unit, buffId)
  local r = { HGD_GetUnitBuff(unit, buffId) }
  if not r[1] then return 0 end
  -- HGD_GetUnitBuff 返回 UnitAura 的 retail 顺序: name(1), icon(2), count(3), debuffType(4), ...
  local count = tonumber(r[3]) or 1
  if count <= 0 then count = 1 end
  return count
end

local TARGET_NPC_IDS = {

31144,
32546,

12142,
11661,
11662,
11664,
11663,

21873,
21806,
21966,
21964,
21965,
22120,

18806,
20064,
20063,
20062,
20060,
21362,
21364,
21268,
21269,
21270,
21271,
21272,
21273,
21274,

30249,
30084,
30245,

31218,
30643,
31214,

16573,
16505,
15930,
15929,

34780,
34826,
34825,
34815,
34607,

14988,
11348,
11347,

14826,
14986,

}

local function checkUnit(unit)
if not UnitExists(unit) then
return false
end
local targetLevel = UnitLevel(unit)
if targetLevel == -1 then
return true
end
local unitGuid = UnitGUID(unit)
local guidParts = splitStr(unitGuid, "-")
if not guidParts or #guidParts < 6 then
return false
end
local npcId = tonumber(guidParts[6])
if not npcId then
return false
end
for _, targetId in ipairs(TARGET_NPC_IDS) do
if npcId == targetId then
return true
end
end
return false
end

local function isTargetBossOrInNpcList()
if checkUnit("target") then
return true
end
if checkUnit("focus") then
return true
end
return false
end

local function isBoss()
if (UnitLevel("target") == -1 or UnitLevel("target") > 80) then
return true
else
return false
end
end

local function getAOECountBoss(range)
return HuaGuDuo.Engine.getAOECount(range)
end

local function getCastingTime()
--[2026-11-01 2+1第三次返修: 读条检测统一走 UnitCastingInfo/UnitChannelInfo(与 Executor 同源),
-- 本服 CastingInfo/ChannelInfo 的多返回值口径不稳(第4/5/8/9位含义偏移), 会读错"是否在读条"]
local _, _, _, ctime1, ctime2 = UnitCastingInfo("player")
if (ctime1 == nil) then
_, _, _, ctime1, ctime2 = UnitChannelInfo("player")
end
if (ctime1 == nil) then
return 0
else
--[2026-10-13 除数修正: ctime2为毫秒, /1000得秒(原/100放大10倍, 现有用法均为>0或相对比较故无实害, 消除隐患)]
return (ctime2 - GetTime() * 1000) / 1000
end
end

local HGDParam = hgd_env

local Config = {

WowVersion = WOW_PROJECT_WRATH_CLASSIC,

Spells = {
shuanghuozhijian = {ID = 47610, Name = "霜火之箭"},
bingshuangxinxing = {ID = 42917, Name = "冰霜新星"},
bingzhuishu = {ID = 42931, Name = "冰锥术"},
hanbingbaozhu = {ID = 1284421, Name = "寒冰宝珠"},
hanbingjian = {ID = 42842, Name = "寒冰箭"},
bingqiangshu = {ID = 42914, Name = "冰枪术"},
binglengxuemai = {ID = 12472, Name = "冰冷血脉"},
rongyanhujia = {ID = 43046, Name = "熔岩护甲"},
shendudongjie = {ID = 44572, Name = "深度冻结"},
jisulengque = {ID = 11958, Name = "/cast 急速冷却\\n/petattack [combat]\\n/cast 寒冰箭"},
shuiyuansu = {ID = 31687, Name = "召唤水元素"},
aoshuzhihui = {ID = 42995, Name = "奥术智慧"},
dalaranguanghui = {ID = 61316, Name = "达拉然光辉"},
aoshuguanghui = {ID = 43002, Name = "奥术光辉"},
jingxiang = {ID = 55342, Name = "镜像"},
huanxing = {ID = 12051, Name = "唤醒"},
--[2026-11-01 校准: 补齐缺失的打断技能]
fashufanzhi = {ID = 2139, Name = "法术反制"},
falibaoshi = {ID = 42985, Name = "制造法力宝石"},
baofengxue = {ID = 42940, Name = "暴风雪"},
fashibaofa = {ID = 9999997, Name = "/cqs\\n/cast 狮心(种族特长)\\n/use 10\\n/use 13\\n/use 14\\n/cqs"},
jumofashibaofa = {ID = 9999996, Name = "/cqs\\n/cast 狂暴(种族特长)\\n/use 10\\n/use 13\\n/use 14\\n/cqs"},
GlobalCD = {ID = 61304, Name = "全局冷却"},
},

ZhongZuSpells = {
shixin = {ID = 20599, Name = "狮心(种族特长)"},
shixiangxingtai = {ID = 20594, Name = "石像形态(种族特长)"},
kuangbao = {ID = 26297, Name = "狂暴(种族特长)"},
xuexingkuangnu = {ID = 20572, Name = "血性狂怒(种族特长)"},
},

Buffs = {
huoqiubuff = {ID = 57761, Name = "火球！"},
hanbingzhi = {ID = 74396, Name = "寒冰指"},
rongyanhujia = {ID = 43046, Name = "熔岩护甲"},
aoshuzhihui = {ID = 42995, Name = "奥术智慧"},
aoshuguanghui = {ID = 43002, Name = "奥术光辉"},
binglengxuemai = {ID = 12472, Name = "冰冷血脉"},
dalaranzhihui = {ID = 61024, Name = "达拉然智慧"},
dalaranguanghui = {ID = 61316, Name = "达拉然光辉"},
},

Debuffs = {
jinpilijin = {ID = 57723, Name = "筋疲力尽"},
xinmanyizu = {ID = 57724, Name = "心满意足"},
},

Thresholds = {
meleerange = 5,
manapercentmin = 20,
targetcountaoe = 3,
castWindow = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000,
manaGemRestore = 3333, --[法力宝石回蓝量, 仅当缺失蓝量>=此值时才推荐]
},

Items = {
faliqingyu= {ID = 33312, Name = "/use 法力青玉"},
shoutao = {ID = 10, Name = 10},
shipin1 = {ID = 13, Name = 13},
shipin2 = {ID = 14, Name = 14},
},
}

--[2026-11-01 装备自适应: 根据急速/装备等级动态调整阈值]
local function getAdaptiveAOEThreshold(base)
local haste = Engine.getHastePercent() or 0
local gearScore = Engine.getGearScore() or 0
local reduction = haste / 100 * 0.25
if gearScore > 250 then reduction = reduction + 0.15 end
return math.max(2, math.floor(base * (1 - reduction)))
end

local function getAdaptiveManaThreshold(base)
local gearScore = Engine.getGearScore() or 0
if gearScore > 250 then return base - 8 end
if gearScore > 225 then return base - 4 end
return base
end

local ActionList = {
{Config.Spells.hanbingjian.ID, "spell", "寒冰箭",GetSpellTexture("寒冰箭")},
{Config.Spells.bingqiangshu.ID, "spell", "冰枪术",GetSpellTexture("冰枪术")},
{Config.Spells.shendudongjie.ID, "spell", "深度冻结",GetSpellTexture("深度冻结")},
{Config.Spells.shuanghuozhijian.ID, "spell", "霜火之箭",GetSpellTexture("霜火之箭")},
{Config.Spells.fashibaofa.ID, "macro", Config.Spells.fashibaofa.Name,236227},
{Config.Spells.jumofashibaofa.ID, "macro", Config.Spells.jumofashibaofa.Name,GetSpellTexture("狂暴(种族特长)")},
{Config.Spells.binglengxuemai.ID, "spell", "冰冷血脉",GetSpellTexture("冰冷血脉")},
{Config.Spells.jingxiang.ID, "spell", Config.Spells.jingxiang.Name},
{Config.Spells.huanxing.ID, "spell", Config.Spells.huanxing.Name,GetSpellTexture("唤醒")},
--[2026-11-01 校准: 补齐缺失的打断技能]
{Config.Spells.fashufanzhi.ID, "spell", "法术反制",GetSpellTexture("法术反制")},
{Config.Spells.bingzhuishu.ID, "spell", "冰锥术",GetSpellTexture("冰锥术")},
{Config.Spells.baofengxue.ID, "macro", "/cast [@cursor] 暴风雪",GetSpellTexture("暴风雪")},
{Config.Spells.bingshuangxinxing.ID, "spell", Config.Spells.bingshuangxinxing.Name},
{Config.Spells.jisulengque.ID, "macro", Config.Spells.jisulengque.Name,GetSpellTexture("急速冷却")},
{Config.Spells.shuiyuansu.ID, "spell", Config.Spells.shuiyuansu.Name},
{Config.Spells.aoshuzhihui.ID, "spell", Config.Spells.aoshuzhihui.Name},
{Config.Spells.falibaoshi.ID, "spell", Config.Spells.falibaoshi.Name},
{Config.Spells.rongyanhujia.ID, "spell", Config.Spells.rongyanhujia.Name},
{Config.Items.faliqingyu.ID, "macro", Config.Items.faliqingyu.Name,GetSpellTexture("制造法力宝石")},

{7000000, "macro", "/petattack", GetSpellTexture(6603)},
}

local lastPetAtkT = 0
local hasT7Suit2 = false
local hasSCBraid = false
--[A7 2026-12-30 数据审计: 泰坦客户端可能不提供 GetTalentInfo(全局为 nil), 加载期直调会抛
-- attempt to call a nil value → 整个 APL_FrostMage 文件加载中断 → 冰法专精不注册(30 缺 1).
-- 统一走守卫取值: 缺 API / 调用抛错 / 返回值非数字 一律退回默认值(与原来 nil 分支口径一致).]
local function talentPoints(tab, index, default)
if type(GetTalentInfo) ~= "function" then return default end
local ok, _, _, _, _, points = pcall(GetTalentInfo, tab, index)
if not ok then return default end
return tonumber(points) or default
end
local changqiangCurrPoints = talentPoints(3, 32, 0)
local lengfengCurrPoints = talentPoints(3, 30, 3)
--[2026-11-01 2+1固定循环锁(按用户口径): 2+1 = 第二发寒冰箭"读条途中"疯狂按瞬发,
-- 客户端施法队列会把瞬发排在寒冰箭读完的同一拍落地 → 两发同时命中, 瞬发吃到寒冰指加成。
-- 所以锁定的是: 前面的寒冰箭全程只推寒冰箭(防止提前按瞬发打成1+1);
-- 最后一发寒冰箭"读条开始"当拍立刻切瞬发并全程保持(玩家提前按=排队, 读完即刻双命中)。
-- comboPhase: 0=未锁定; 1=寒冰箭阶段(comboNeed=还需"读条开始"几发); 2=瞬发阶段(最后一发读条中/刚读完)]
local comboPhase = 0
local comboStartT = 0
local comboPhaseT = 0
local comboNeed = 0
local comboCastStart = nil
local comboWasBolt = false
local comboSeenT = 0
--[预判锁定的瞬发技能: 寒冰指触发当拍就按"这几发寒冰箭读完时深结是否就绪"定死, 全程不再改]
local comboLocked = nil
--[2026-11-02 删除manaGemUsedCount手动计数器: 改由faliqingyuCharges真实充能门控, 见下方推荐块]

--[2026-11-01 校准: 目标可打断判定(施法/引导且非免疫打断)]
local function TargetIsCasting()
local name, _, _, _, _, _, _, notInterruptible = UnitCastingInfo("target")
if name and not notInterruptible then return true end
local channelName, _, _, _, _, _, notInterruptible2 = UnitChannelInfo("target")
if channelName and not notInterruptible2 then return true end
return false
end

local function APLCallback_FrostMageRotation()
local NextSpellID = Config.Spells.hanbingjian.ID
local GCD = HGD_getSpellCD(Config.Spells.GlobalCD.ID)

local InCombat = UnitAffectingCombat("player")

local IsPetSummoned = (IsMounted() or (UnitExists("pet") and not UnitIsDead("pet")))
local IsBoss = isBoss()
local IsBossFight = isTargetBossOrInNpcList()

local AOECountBoss = getAOECountBoss(8)
local CastingTime = getCastingTime()
local TargetHPPercent = getHPPercent("target")
local faliqingyuCount = getItemCountInBag(Config.Items.faliqingyu.ID)
--[2026-11-02 法力宝石三重门控(恢复04:30被回滚的修复): 真实充能检测.
-- C_Item.GetItemCharges返回(当前充能,最大充能,...), 取不到时保持nil, 后续按"有宝石即放行"回退]
local faliqingyuCharges = nil
if C_Item and C_Item.GetItemCharges then
local _okc, _cur = pcall(C_Item.GetItemCharges, Config.Items.faliqingyu.ID)
if _okc then faliqingyuCharges = tonumber(_cur) end
end
local IsInRaid = IsInRaid()
local MaxRange = Engine.getRange("target")
MaxRange = MaxRange or 28

local bingqiangshuCD = math.max(0, (HGD_getSpellCD(Config.Spells.bingqiangshu.ID) or 999) - GCD)

local bingshuangxinxingCD = math.max(0, (HGD_getSpellCD(Config.Spells.bingshuangxinxing.ID) or 999) - GCD)
local bingzhuishuCD = math.max(0, (HGD_getSpellCD(Config.Spells.bingzhuishu.ID) or 999) - GCD)

local binglengxuemaiCD = math.max(0, (HGD_getSpellCD(Config.Spells.binglengxuemai.ID) or 999) - GCD)
local shuiyuansuCD = math.max(0, (HGD_getSpellCD(Config.Spells.shuiyuansu.ID) or 999) - GCD)
local jisulengqueCD = math.max(0, (HGD_getSpellCD(Config.Spells.jisulengque.ID) or 999) - GCD)

local shendudongjieCD = math.max(0, (HGD_getSpellCD(Config.Spells.shendudongjie.ID) or 999) - GCD)
local huanxingCD = math.max(0, (HGD_getSpellCD(Config.Spells.huanxing.ID) or 999) - GCD)
local fanzhiCD = math.max(0, (HGD_getSpellCD(Config.Spells.fashufanzhi.ID) or 999) - GCD)

local rongyanhujiaCD = math.max(0, (HGD_getSpellCD(Config.Spells.rongyanhujia.ID) or 999) - GCD)
local jingxiangCD = math.max(0, (HGD_getSpellCD(Config.Spells.jingxiang.ID) or 999) - GCD)
local aoshuzhihuiCD = math.max(0, (HGD_getSpellCD(Config.Spells.aoshuzhihui.ID) or 999) - GCD)

local shixinCD = math.max(0, (HGD_getSpellCD(Config.ZhongZuSpells.shixin.ID) or 999) - GCD)
local kuangbaoCD = math.max(0, (HGD_getSpellCD(Config.ZhongZuSpells.kuangbao.ID) or 999) - GCD)
local faliqingyuCD = (faliqingyuCount > 0 and (UnitPower("player", 0) < UnitPowerMax("player", 0))) and HGD_getItemCD(Config.Items.faliqingyu.ID) or 999
--[2026-11-02 制造法术CD检测(恢复04:30被回滚的修复): 制造CD未就绪不推荐制造, 避免空转推荐]
local falibaoshiCD = math.max(0, (HGD_getSpellCD(Config.Spells.falibaoshi.ID) or 999) - GCD)

local huoqiubuffBuff = math.max(0, getMyBuff(Config.Buffs.huoqiubuff.ID))
local rongyanhujiaBuff = math.max(0, getMyBuff(Config.Buffs.rongyanhujia.ID))
local aoshuzhihuiBuff = math.max(0, getMyBuff(Config.Buffs.aoshuzhihui.ID))
local aoshuguanghuiBuff = math.max(0, getMyBuff(Config.Buffs.aoshuguanghui.ID))
local hanbingzhiStacks = getBuffStacks("player", Config.Buffs.hanbingzhi.ID)
local binglengxuemaiBuff = math.max(0, getMyBuff(Config.Buffs.binglengxuemai.ID))
local dalaranguanghuiBuff = math.max(0, getMyBuff(Config.Buffs.dalaranguanghui.ID))
local dalaranzhihuiBuff = math.max(0, getMyBuff(Config.Buffs.dalaranzhihui.ID))

local jinpilijinDeBuff = math.max(0, getMyDebuff(Config.Debuffs.jinpilijin.ID))
local xinmanyizuDeBuff = math.max(0, getMyDebuff(Config.Debuffs.xinmanyizu.ID))

local FrostboltCT = (tonumber((select(4, GetSpellInfo("寒冰箭"))) or 2200)) / 1000
--[2026-11-01 第三次返修: 读条时间合理性钳制。本服 GetSpellInfo 对未缓存/低rank技能可能返回0,
-- FrostboltCT=0 会误命中下方"AOE/高急速直接深结"(FrostboltCT<1) → 寒冰指一出现就推深结=提前]
if FrostboltCT < 0.5 or FrostboltCT > 8 then FrostboltCT = 2.2 end

--[2026-11-01 2+1固定循环锁推进(第三次返修: 输入源换成 UnitCastingInfo/UnitChannelInfo)
-- 计数口径: comboNeed=还需"读条开始"的寒冰箭数; 锁定时正有寒冰箭在途则那发立即计入。
-- 同一发读条期间每帧/每0.1s都会求值 → 用 startTimeMs(每发唯一)去重, 缺失时退化为 endTimeMs,
-- 两者都缺失时用"未读条→读条"的上升沿去重, 既不重复计数也不漏发。
-- 瞬发阶段解除条件=瞬发施放成功(深结/霜火/冰枪)或超时]
--[2026-10-13 唤醒引导排除: 唤醒是引导法术(UnitChannelInfo), 引导期不参与锁定判定]
local castName, _, _, castStartMs, castEndMs, _, _, _, castSpellID = UnitCastingInfo("player")
local channelName, _, _, _, _, _, _, _, channelSpellID = UnitChannelInfo("player")
local isCastingAny = (castName ~= nil) or (channelName ~= nil)
local isEvocating = (channelName ~= nil) and ((channelSpellID == Config.Spells.huanxing.ID)
or (channelName == Config.Spells.huanxing.Name) or (string.find(channelName, "唤醒", 1, true) ~= nil))
local nowT = GetTime()
--[本服寒冰箭=42842, 另兼容 retail 116 与客户端中文名(不同客户端 spellID 口径不一)]
local isFrostboltCasting = (castName ~= nil) and ((castSpellID == Config.Spells.hanbingjian.ID)
or (castSpellID == 116) or (castName == Config.Spells.hanbingjian.Name)
or (string.find(castName, "寒冰箭", 1, true) ~= nil))
local function lastCastSince(t0)
local ex = HuaGuDuo.Executor
local log = ex and ex.clientCast
if not log then return nil end
for i = #log, 1, -1 do
local e = log[i]
if e and e.t and e.t > t0 then return e.id, e.t end
end
return nil
end
if not InCombat then comboPhase = 0 end
if comboPhase > 0 then
if nowT - comboStartT > 10 or (comboPhase == 2 and nowT - comboPhaseT > 2.5) then
comboPhase = 0
comboWasBolt = false comboCastStart = nil
elseif comboPhase == 1 then
if isFrostboltCasting then
--[同一发读条期间不重复计数: 优先 startTimeMs, 其次 endTimeMs, 都缺失时用上升沿;
-- 100ms 容差防客户端 startTime 抖动被误判成"新的一发"(多计一发=瞬发提前)]
local boltKey = castStartMs or castEndMs
local isNewBolt
if boltKey then
isNewBolt = (comboCastStart == nil) or (math.abs(boltKey - comboCastStart) >= 100)
else
isNewBolt = not comboWasBolt
end
comboWasBolt = true
if isNewBolt then
comboCastStart = boltKey
comboNeed = comboNeed - 1
if comboNeed <= 0 then
comboPhase = 2 comboPhaseT = nowT comboSeenT = nowT
end
end
else
comboWasBolt = false
comboCastStart = nil
end
else
local cid, ct = lastCastSince(comboSeenT)
if cid then
comboSeenT = ct
if cid == Config.Spells.shendudongjie.ID or cid == Config.Spells.shuanghuozhijian.ID or cid == Config.Spells.bingqiangshu.ID then
comboPhase = 0
end
end
end
end
--[锁定触发: 寒冰指>=1层即锁定(2层=2发寒冰箭, 1层=1发, 之后接1发瞬发)]
--[2026-11-01 第三次返修: ①去掉 UnitCanAttack(本服常返回nil → 锁从不建立, 直接落到下方
-- "AOE/高急速直接深结"分支 = 第一发寒冰箭就推深结); ②允许"寒冰箭读条途中"触发并把在读的
-- 那发立即计入序列, 否则玩家要多打一发, 瞬发被推迟到第三发寒冰箭才出现]
if comboPhase == 0 and InCombat and not isEvocating and UnitExists("target")
and hanbingzhiStacks >= 1 and ((not isCastingAny) or isFrostboltCasting) then
local needBolts = (hanbingzhiStacks >= 2) and 2 or 1
comboPhase = 1
comboStartT = nowT
comboNeed = needBolts
comboCastStart = nil
comboWasBolt = false
if isFrostboltCasting then
comboNeed = comboNeed - 1
comboCastStart = castStartMs or castEndMs
comboWasBolt = true
end
--[预判: 触发当拍就判断"这几发寒冰箭读完的瞬间深结CD是否已就绪"(前导时间=需起手的寒冰箭读条总长,
-- 用实际寒冰箭读条时间 FrostboltCT, 不减去当前GCD)。就绪→锁定深结; 否则→锁定其他瞬发(霜火>冰枪)]
if shendudongjieCD <= FrostboltCT * needBolts then
comboLocked = Config.Spells.shendudongjie.ID
elseif huoqiubuffBuff > 0 then
comboLocked = Config.Spells.shuanghuozhijian.ID
else
comboLocked = Config.Spells.bingqiangshu.ID
end
if comboNeed <= 0 then
comboPhase = 2 comboPhaseT = nowT comboSeenT = nowT
end
end

--[2026-10-13 炮台冰循环对齐: 唤醒引导期间保持推荐唤醒, 防止蓝量回复后推荐切走导致用户手动打断引导]
if isEvocating then
NextSpellID = Config.Spells.huanxing.ID
return NextSpellID
end

--[2026-11-02 制造门控(恢复04:30被回滚的修复): 脱战且(无宝石或充能耗尽)且制造CD就绪才推荐制造;
-- 原仅判数量<=0, 0充能残宝石留包里永不补造, 制造CD中也空转推荐]
if not InCombat and ((faliqingyuCount or 0) <= 0 or faliqingyuCharges == 0) and falibaoshiCD <= 0 then
NextSpellID = Config.Spells.falibaoshi.ID
return NextSpellID
end

--[2026-11-01 校准: 补齐缺失的打断技能(ShouldInterrupt口径)]
if HGDParam.config.autoInterrupt and InCombat and UnitExists("target") and fanzhiCD <= Config.Thresholds.castWindow and TargetIsCasting() then
NextSpellID = Config.Spells.fashufanzhi.ID
return NextSpellID
end

--[法力宝石推荐: 战斗中、有宝石、充能未耗尽、物品CD就绪、缺失蓝量>=宝石回蓝量(3333)且在读条/引导中时推荐.
-- 2026-11-02恢复: 用宝石真实充能(C_Item.GetItemCharges)替代手动计数——原计数器按"推荐次数"递增,
-- 推荐了没按上也占名额, 3次后本场战斗永久停推; 充能取不到时回退"有宝石即放行"]
if InCombat and (faliqingyuCount or 0) > 0 and faliqingyuCharges ~= 0 and (faliqingyuCD or 999) <= 0 then
local missingMana = (UnitPowerMax("player", 0) or 0) - (UnitPower("player", 0) or 0)
if missingMana >= (Config.Thresholds.manaGemRestore or 3333) then
local isCastingOrChanneling = (UnitCastingInfo("player") ~= nil) or (UnitChannelInfo("player") ~= nil)
if isCastingOrChanneling then
NextSpellID = Config.Items.faliqingyu.ID
return NextSpellID
end
end
end

--[2026-11-02 AOE模式单体抑制(远程): AOE模式下不再推荐任何单体技能——寒冰箭/冰枪/深结/瞬发霜火/2+1锁定
-- 全部跳过, 只保留AOE输出: 引导暴风雪期间保持; 远处暴风雪(@cursor落地); 近身冰锥>新星, 都在CD
-- 仍兜底暴风雪(可对自己脚下放), 绝不落回单体。低蓝仍给唤醒, 避免AOE空蓝卡死。
-- 无条件生效: 不加"需进战/需有目标"门控——木桩区无目标测试、预铺暴风雪开怪都必须立即可见;
-- 脱战仅保留智力/水元素维护, 其余一律暴风雪(站主城显示暴风雪是AOE模式的预期表现);
-- 残留的2+1锁直接清掉, 防止切回单体模式后执行过期序列]
if HuaGuDuoDB and HuaGuDuoDB.targetMode == "aoe" then
comboPhase = 0
if not InCombat then
if aoshuzhihuiBuff <= 300 and aoshuguanghuiBuff <= 300 and dalaranguanghuiBuff <= 300 and dalaranzhihuiBuff <= 300 and aoshuzhihuiCD <= Config.Thresholds.castWindow then
NextSpellID = Config.Spells.aoshuzhihui.ID
return NextSpellID
end
if not IsPetSummoned and HGDParam.config.summonWaterElemental ~= false and shuiyuansuCD <= Config.Thresholds.castWindow then
NextSpellID = Config.Spells.shuiyuansu.ID
return NextSpellID
end
end
local manaPctAOE = UnitPower("player", 0) / math.max(1, UnitPowerMax("player", 0)) * 100
if manaPctAOE <= getAdaptiveManaThreshold(25) and huanxingCD <= Config.Thresholds.castWindow and CastingTime <= 0 then
NextSpellID = Config.Spells.huanxing.ID
return NextSpellID
end
if UnitChannelInfo("player") == Config.Spells.baofengxue.Name then
NextSpellID = Config.Spells.baofengxue.ID
return NextSpellID
end
if MaxRange > 10 then
NextSpellID = Config.Spells.baofengxue.ID
return NextSpellID
end
if lengfengCurrPoints >= 1 then
if bingzhuishuCD <= Config.Thresholds.castWindow then
NextSpellID = Config.Spells.bingzhuishu.ID
return NextSpellID
elseif bingshuangxinxingCD <= Config.Thresholds.castWindow then
NextSpellID = Config.Spells.bingshuangxinxing.ID
return NextSpellID
end
end
NextSpellID = Config.Spells.baofengxue.ID
return NextSpellID
end

--[2026-11-01 2+1固定循环锁执行: 锁定期间只按序列下发, 不被AOE/爆发/宠物等任何分支打断。
-- 箭阶段=寒冰箭(提前按也只是排队下一发寒冰箭, 不会打成1+1);
-- 瞬发阶段=最后一发寒冰箭读条中就开始推瞬发并全程保持, 玩家连续按=排进施法队列, 与寒冰箭同拍落地双命中。
-- 瞬发技能在触发当拍已预判锁定(深结CD能在读完时就绪→深结; 否则霜火/冰枪), 此处不再动态改选]
if comboPhase == 1 then
NextSpellID = Config.Spells.hanbingjian.ID
return NextSpellID
elseif comboPhase == 2 then
local comboSpell = comboLocked or Config.Spells.bingqiangshu.ID
--[落地校验(只做"按下必能放出"的兜底, 不改锁定结果): 深结要求目标被冻结——寒冰指层数被最后一发
-- 寒冰箭吃完后若玩家没按上, 深结已放不出, 退回冰枪; 霜火依赖火球!(15s), 过期也退回冰枪]
if comboSpell == Config.Spells.shendudongjie.ID and hanbingzhiStacks <= 0 then
comboSpell = Config.Spells.bingqiangshu.ID
elseif comboSpell == Config.Spells.shuanghuozhijian.ID and huoqiubuffBuff <= 0 then
comboSpell = Config.Spells.bingqiangshu.ID
end
NextSpellID = comboSpell
return NextSpellID
end

if IsPetSummoned and UnitExists("target") then
local _pt = UnitExists("pettarget") and UnitGUID("pettarget") or ""
if _pt ~= (UnitGUID("target") or "") and (GetTime() - lastPetAtkT > 3) then
lastPetAtkT = GetTime()
NextSpellID = 7000000
return NextSpellID
end
end

if not IsPetSummoned and HGDParam.config.summonWaterElemental ~= false and shuiyuansuCD <= Config.Thresholds.castWindow and hanbingzhiStacks ~= 1 then
NextSpellID = Config.Spells.shuiyuansu.ID
return NextSpellID
end

if aoshuzhihuiBuff <= 300 and aoshuguanghuiBuff <= 300 and dalaranguanghuiBuff <= 300 and dalaranzhihuiBuff <= 300 and aoshuzhihuiCD <= Config.Thresholds.castWindow and not InCombat then
NextSpellID = Config.Spells.aoshuzhihui.ID
return NextSpellID
end

if InCombat then
if rongyanhujiaBuff == 0 and rongyanhujiaCD <= Config.Thresholds.castWindow and hanbingzhiStacks ~= 1 then
NextSpellID = Config.Spells.rongyanhujia.ID
return NextSpellID
end
else
if rongyanhujiaBuff <= 300 and rongyanhujiaCD <= Config.Thresholds.castWindow then
NextSpellID = Config.Spells.rongyanhujia.ID
return NextSpellID
end
end

if (jinpilijinDeBuff > 0 or xinmanyizuDeBuff > 0) and jingxiangCD <= Config.Thresholds.castWindow and IsBossFight and hanbingzhiStacks ~= 1 and HGDParam.config.autoJingxiang then
NextSpellID = Config.Spells.jingxiang.ID
return NextSpellID
end

if InCombat and binglengxuemaiCD > 0 and TargetHPPercent > 0 and hanbingzhiStacks ~= 1 then
if HGDParam.config.autoFirstBurst and (IsBossFight or not IsInRaid) then

if HuaGuDuo.Engine.hasBurstReady({20599,20594,26297,20572,20554,33697,33702,28730}, {10,13,14}, {40211,40212,40093}) then
NextSpellID = Config.Spells.fashibaofa.ID
return NextSpellID
end
end
end

if HGDParam.config.autoFirstBurst and binglengxuemaiCD <= Config.Thresholds.castWindow and binglengxuemaiBuff == 0 and InCombat and IsBossFight and hanbingzhiStacks ~= 1 and HGDParam.config.autoBinglengxuemai then
NextSpellID = Config.Spells.binglengxuemai.ID
return NextSpellID
end

--[2026-10-13 急速冷却条件对齐参考APL: 冰脉未就绪且深结未就绪(原深结CD>10过严会错过窗口); 保留IsBoss门控避免小怪浪费8分钟CD]
if HGDParam.config.autoFirstBurst and binglengxuemaiCD > Config.Thresholds.castWindow and shendudongjieCD > Config.Thresholds.castWindow and jisulengqueCD <= Config.Thresholds.castWindow and IsBoss and hanbingzhiStacks ~= 1 and HGDParam.config.autoJisulengque then
NextSpellID = Config.Spells.jisulengque.ID
return NextSpellID
end

--[AOE/高急速直接深结(固定循环锁之外的情形; 单目标仍走上面的2+1序列)]
--[2026-11-01 第三次返修: 补"锁未建立且未在读条"门控——读条中推深结会让玩家提前按下、
-- 在读完当拍排出, 破坏2+1(表现为第一发寒冰箭就推荐深结)]
if comboPhase == 0 and not isCastingAny and hanbingzhiStacks >= 1 and (AOECountBoss >= getAdaptiveAOEThreshold(2) or FrostboltCT < 1) then
if shendudongjieCD <= Config.Thresholds.castWindow then
NextSpellID = Config.Spells.shendudongjie.ID
return NextSpellID
end
end

--[2026-11-02 应要求: smart模式保持原状, 不在smart流程推暴风雪;
-- 暴风雪仅在AOE模式(上方单体抑制块)内推荐, smart/single行为与改动前完全一致]
if lengfengCurrPoints >= 1 and AOECountBoss >= getAdaptiveAOEThreshold(2) then
if bingzhuishuCD <= Config.Thresholds.castWindow then
NextSpellID = Config.Spells.bingzhuishu.ID
return NextSpellID
elseif bingshuangxinxingCD <= Config.Thresholds.castWindow then
NextSpellID = Config.Spells.bingshuangxinxing.ID
return NextSpellID
end
end

--[2026-11-01 兜底窗口(寒冰指≥1但未锁定/锁定外的容错): 优先级对齐参考顺序 深结>瞬发霜火>冰枪>冰锥/新星
-- 加 not isCastingAny: 读条中不推荐瞬发(否则玩家提前按下会在读完时把瞬发排进去, 把2+1打成2+0/1+1)]
if hanbingzhiStacks >= 1 and not isCastingAny then
if shendudongjieCD <= Config.Thresholds.castWindow then
NextSpellID = Config.Spells.shendudongjie.ID
return NextSpellID
elseif huoqiubuffBuff > 0 then
NextSpellID = Config.Spells.shuanghuozhijian.ID
return NextSpellID
elseif bingqiangshuCD <= Config.Thresholds.castWindow and MaxRange >= 15 and changqiangCurrPoints >= 1 then
NextSpellID = Config.Spells.bingqiangshu.ID
return NextSpellID
elseif CastingTime > 0 and bingzhuishuCD <= Config.Thresholds.castWindow and MaxRange <= 10 and lengfengCurrPoints >= 1 and FrostboltCT >= 1 then
NextSpellID = Config.Spells.bingzhuishu.ID
return NextSpellID
elseif CastingTime > 0 and bingshuangxinxingCD <= Config.Thresholds.castWindow and MaxRange <= 10 and lengfengCurrPoints >= 1 and FrostboltCT >= 1 then
NextSpellID = Config.Spells.bingshuangxinxing.ID
return NextSpellID
end
end

if hanbingzhiStacks == 0 then
--[2026-10-12 v2.3: 火球！(霜火瞬发)不再要求读条中——瞬发收益在读条间隙也必须立即消耗, 否则会被寒冰箭顶掉]
if huoqiubuffBuff > 0 then
NextSpellID = Config.Spells.shuanghuozhijian.ID
return NextSpellID
end

--[2026-10-13 参考收尾组对齐: 蓝≤25%→唤醒(CD4分钟/引导8s), 优先级低于瞬发霜火高于寒冰箭; 读条中不推荐避免诱导打断]
local manaPct = UnitPower("player", 0) / math.max(1, UnitPowerMax("player", 0)) * 100
if manaPct <= getAdaptiveManaThreshold(25) and huanxingCD <= Config.Thresholds.castWindow and CastingTime <= 0 then
NextSpellID = Config.Spells.huanxing.ID
return NextSpellID
end

if CastingTime > 0 then
if bingzhuishuCD <= Config.Thresholds.castWindow and MaxRange <= 10 and lengfengCurrPoints >= 1 and FrostboltCT > 1.4 then
NextSpellID = Config.Spells.bingzhuishu.ID
return NextSpellID
end
end
end

return NextSpellID
end

local Manager = CreateFrame("Frame", "HuaGuDuo_FrostMage_Manager")
Manager:RegisterEvent("PLAYER_REGEN_DISABLED")
Manager:RegisterEvent("PLAYER_REGEN_ENABLED")
Manager:SetScript("OnEvent", function(_, evt)
if evt == "PLAYER_REGEN_DISABLED" then

changqiangCurrPoints = talentPoints(3, 32, 0)
lengfengCurrPoints = talentPoints(3, 30, 3)

local T7SuitCount = 0
if HuaGuDuo.Engine.getInventoryItemID(INVSLOT_HEAD) == 40416 then T7SuitCount = T7SuitCount + 1 end
if HuaGuDuo.Engine.getInventoryItemID(INVSLOT_SHOULDER) == 40419 then T7SuitCount = T7SuitCount + 1 end
if HuaGuDuo.Engine.getInventoryItemID(INVSLOT_CHEST) == 40418 then T7SuitCount = T7SuitCount + 1 end
if HuaGuDuo.Engine.getInventoryItemID(INVSLOT_HAND) == 40415 then T7SuitCount = T7SuitCount + 1 end
if HuaGuDuo.Engine.getInventoryItemID(INVSLOT_LEGS) == 40417 then T7SuitCount = T7SuitCount + 1 end
if T7SuitCount >= 2 then
hasT7Suit2 = true
end

if HuaGuDuo.Engine.getInventoryItemID(INVSLOT_TRINKET1) == 30720 or HuaGuDuo.Engine.getInventoryItemID(INVSLOT_TRINKET2) == 30720 then
hasSCBraid = true
end
elseif evt == "PLAYER_REGEN_ENABLED" then
hasT7Suit2 = false
hasSCBraid = false
--[2026-11-01 脱战重置固定循环锁: 上一场若停在寒冰指连锁中段, 状态带入下一场会让首个寒冰指
-- 触发后的推荐顺序错乱(旧 fofState/fofLockSpell/fofLastCasting 三个变量已随固定锁一并移除)]
comboPhase = 0
comboNeed = 0
comboCastStart = nil
comboWasBolt = false
comboLocked = nil
end
end)

HuaGuDuo.APL_FrostMage = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback_FrostMageRotation,
Name = "冰霜法师",
config = config,
Specials = {},
key = "MAGE:FROST",
debug = function() return "冰霜法师" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MAGE = HuaGuDuo.APLs.MAGE or {}
HuaGuDuo.APLs.MAGE.FROST = HuaGuDuo.APL_FrostMage
return HuaGuDuo.APL_FrostMage
