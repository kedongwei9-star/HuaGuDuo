--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)
--[A6 2026-12-30 数据审计: CLEU 取参统一走兼容层(HuaGuDuo.Compat.CombatLog)。
--直调 CombatLogGetCurrentEventInfo 在该端没有这个全局、或战斗日志 CVar 被关掉时会抛
--"attempt to call a nil value", 整个 CLEU 回调(挥砍计时/触发统计)随之失效, 其它事件分支也一起停;
--兼容层缺失时返回 nil, 下面各分支的 subEvent 判定会自然早退, 不报错、不伪造数据.]
local Compat = HuaGuDuo.Compat
local function CLEU()
	if Compat and Compat.CombatLog then return Compat.CombatLog() end
end

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
if HuaGuDuo.APL_BMHunter then return HuaGuDuo.APL_BMHunter end
local config = {
AutoViper = true,
autoKuangyenuhuo = true,
autoFirstJisusheji = true,
autoFirstBurst = true,
autoTrap = true,
autoHaozhu = true,
swl_notUseDuochongsheji = "",
}
local HGDParam = { config = config }
local function splitStr(str, sep)
local result = {}
for part in string.gmatch(str, "[^" .. sep .. "]+") do
table.insert(result, part)
end
return result
end

local function IsTargetAnubarak()
if not UnitExists("target") then
return false
end

local anubarakNpcIDs = {
[34564] = true,
[34567] = true,
[25797] = true,
[15956] = true
}

local npcID = tonumber(UnitCreatureID("target"))

if npcID and anubarakNpcIDs[npcID] then
return true
end

local targetName = UnitName("target")

if targetName == "阿努巴拉克" or targetName == "Anub'arak" then
return true
end

return false
end

local function getSpellCDHubert(spellId)
local start, duration, enabled = GetSpellCooldown(spellId)
if spellId == 61305 then
return 999
end
if (enabled == 1) then
if (start and (start ~= 0)) then
return start + duration - GetTime()
end
if not IsSpellKnown(spellId) and spellId ~= 61304 and spellId ~= 1282540 and spellId ~=1284409 then
return 999
end
return 0
else
return 999
end
end

local function getItemCDHubert(itemId)
local start, duration, useable
if(itemId <= 30) then
start, duration, useable = GetInventoryItemCooldown("player", itemId)
else
start, duration, useable = C_Container.GetItemCooldown(itemId)
end
if (useable == 1) then
if (start and (start ~= 0)) then
return start + duration - GetTime()
end
return 0
else
return 999
end
end

local function getEquipSlotCD(slotNum)
if not slotNum or type(slotNum) ~= "number" or slotNum < 0 or slotNum > 19 then
return 999
end

local itemLink = GetInventoryItemLink("player", slotNum)
if not itemLink then
return 999
end

local hasUsableSpell = false
local itemId = tonumber(string.match(itemLink, "item:(%d+)"))
if itemId then
local spellName, spellId = GetItemSpell(itemId)
if spellId then
hasUsableSpell = true
end
end

if not hasUsableSpell then
return 999
end

local start, duration, isReady = GetInventoryItemCooldown("player", slotNum)
start = start or 0
duration = duration or 0
isReady = isReady or false

if start > 0 and duration > 0 then
local remainingCD = start + duration - GetTime()
return math.max(remainingCD, 0)
else
return 0
end
end

local function getBagItemCD(itemId)
if not itemId or type(itemId) ~= "number" then
return 999
end

local itemFound = false
local start, duration, isReady = 0, 0, true

for bag = 0, NUM_BAG_SLOTS do
for slot = 1, C_Container.GetContainerNumSlots(bag) do
local containerItemId = C_Container.GetContainerItemID(bag, slot)
if containerItemId == itemId then
itemFound = true
start, duration, isReady = C_Container.GetContainerItemCooldown(bag, slot)
break
end
end
if itemFound then break end
end

if not itemFound then
return 999
elseif isReady then
if start > 0 then
local remainingCD = start + duration - GetTime()
return math.max(remainingCD, 0)
end
return 0
else
return 999
end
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

local function getTargetDebuff(buffId)
local buffName, icon, count, debuffType, duration, expirationTime, source, isStealable, nameplateShowPersonal, spellId = HGD_GetUnitDebuff("target", buffId, "HARMFUL")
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

local function getFocusDebuffByPlayer(buffId)
local buffName, icon, count, debuffType, duration, expirationTime, source, isStealable, nameplateShowPersonal, spellId = HGD_GetUnitDebuff("focus", buffId, "HARMFUL|PLAYER")
if (buffName ~= nil) then
if((duration == nil) or (duration == 0)) then
return 999
else
return expirationTime - GetTime()
end
end
return 0
end

local function getMySourceDebuff(buffId)
local buffName, icon, count, debuffType, duration, expirationTime, source, isStealable, nameplateShowPersonal, spellId = HGD_GetUnitDebuff("target", buffId, "HARMFUL|PLAYER")
if (buffName ~= nil) then
if source == "player" then
if((duration == nil) or (duration == 0)) then
return 999
else
return expirationTime - GetTime()
end
end
end
return 0
end

local function getPetBuff(buffId)
local buffName, icon, count, debuffType, duration, expirationTime, source, isStealable, nameplateShowPersonal, spellId = HGD_GetUnitBuff("pet", buffId, "HELPFUL")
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

local function getManaPercent()
local mana = UnitPower("player", 0)
local maxMana = UnitPowerMax("player", 0)
return maxMana > 0 and (mana / maxMana) * 100 or 100
end

--[2026-10-08 v2.0 Bug修复: 光环查询filter修正]
local function getBuffStacks(buffId)
local buffName, icon, count, debuffType, duration, expirationTime, source, isStealable, nameplateShowPersonal, spellId = HGD_GetUnitBuff("player", buffId, "HARMFUL|PLAYER")
if (buffName ~= nil) then
return count or 0
end
return 0
end

local function getBuffRankByPlayer(unit, buffname)
if (HGD_GetUnitBuff) then
local name, _, rank, _, _, _, source = HGD_GetUnitBuff(unit, buffname)
if (name and source == "player") then
return rank
end
end
return 0
end

local function getDeBuffRankByPlayer(unit, buffname)
if (HGD_GetUnitDebuff) then
local name, _, rank, _, _, _, source = HGD_GetUnitDebuff(unit, buffname)
if (name and source == "player") then
return rank
end
end
return 0
end

local function getFoundTT(TTName)
local found = false
for i = 1, 4 do
local _, totemName = GetTotemInfo(i)
if totemName and totemName == TTName then
found = true
break
end
end
return found and 1 or 0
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

14965,
11373,
11388,
15041,
14988,
11348,
11347,
166359,

14826,
14986,
11357,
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

local function isFocusInRangeById(spellId)
local spellName = GetSpellInfo(spellId)
if spellName then
return IsSpellInRange(spellName, "focus") == 1
end
return false
end

local function findActionIndexByName(actionName)
return nil
end

local function hasPet()
local hasUI, isHunterPet = HasPetUI();
if hasUI and isHunterPet then
return 2
elseif hasUI then
return 1
else
return 0
end
end

local SilenceDebuffIDs = {

[34190] = "奥术宝珠",
}

local function hasSilenceDebuff()
for i = 1, 40 do
local debuffId = select(10, UnitDebuff("player", i))
if not debuffId then
break
end
if SilenceDebuffIDs[debuffId] then
return true
end
end
return false
end

local function findActionIndexByID(actionID)
if (type(actionID) == "number") then
for index, action in ipairs(ActionList) do
if ((action[1] == actionID)
or ((FindBaseSpellByID(actionID) ~= nil) and ((FindBaseSpellByID(action[1])) == (FindBaseSpellByID(actionID))))
or ((GetSpellInfo(actionID) ~= nil) and ((GetSpellInfo(action[1])) == (GetSpellInfo(actionID))))
) then
return index
end
end
end
return findActionIndexByName(actionID)
end

local isFirstBurstDone = false

local TARGET_BOSS_NAMES = HGDParam.config.swl_notUseDuochongsheji
local function splitNames(str, sep)
local result = {}
if not str or str == "" then return result end
str = str:lower()
for part in string.gmatch(str, "[^" .. sep .. "]+") do
local name = strtrim(part)
if name ~= "" then
table.insert(result, name)
end
end
return result
end

local function checkUnitByName(unit)
if not UnitExists(unit) then
return false
end

local unitName = UnitName(unit)
if not unitName then return false end
unitName = unitName:lower()

local nameList = splitNames(TARGET_BOSS_NAMES, ",")
if #nameList == 0 then return false end

for _, name in ipairs(nameList) do
if unitName == name then
return true
end
end
return false
end

local function isNotDuochongshejiInNameList()
if checkUnitByName("target") then
return true
end
if checkUnitByName("focus") then
return true
end
return false
end

local lastXYShootTime = 0
local currentXYShootTime = 0
local lastdushedingciTime = 0
local hasChenggong = false
local isAOETiming = false

--[2026-11-01 装备自适应: 根据装备等级动态调整DOT刷新窗口]
local function getAdaptiveRefreshWindow()
local gearScore = Engine.getGearScore() or 0
if gearScore > 250 then return 6 end
if gearScore > 225 then return 5 end
return 4
end

local Config = {
WowVersion = WOW_PROJECT_WRATH_CLASSIC,
Spells = {
longyingshouhu = {ID = 61847, Name = "龙鹰守护"},
kuisheshouhu = {ID = 34074, Name = "蝰蛇守护"},
zhiliaochongwu = {ID = 48990, Name = "治疗宠物"},
fuhuochongwu = {ID = 982, Name = "复活宠物"},
zhaohuanchongwu = {ID = 883, Name = "召唤宠物"},
shalumingling = {ID = 34026, Name = "杀戮命令"},
dushedingci = {ID = 49001, Name = "/cast 毒蛇钉刺\\n/petattack [combat]\\n/cast [@pettarget,exists] 巨兽撕咬\\n/cast [@pettarget,exists] 撕咬\\n/petautocastoff 撕咬\\n/petautocastoff 野蛮撕扯\\n/petautocaston 爪击"},
lierenyinji = {ID = 53338, Name = "猎人印记"},
shaluosheji = {ID = 61006, Name = "/cast 杀戮射击\\n/petattack [combat]\\n/cast [@pettarget,exists] 巨兽撕咬\\n/cast [@pettarget,exists] 撕咬\\n/petautocastoff 撕咬\\n/petautocastoff 野蛮撕扯\\n/petautocaston 爪击"},
JDshaluosheji = {ID = 9061006, Name = "/cast [@focus] 杀戮射击"},
xiongyingsheji = {ID = 1284199, Name = "/cast 雄鹰射击\\n/petattack [combat]\\n/cast [@pettarget,exists] 巨兽撕咬\\n/cast [@pettarget,exists] 撕咬\\n/petautocastoff 撕咬\\n/petautocastoff 野蛮撕扯\\n/petautocaston 爪击"},
baozhaxianjing = {ID = 425777, Name = "/cast [@cursor] 陷阱发射器：爆炸陷阱\\n/use [@cursor,combat,group:raid] 萨隆邪铁炸弹"},
haozhuyouer = {ID = 1284198, Name = "/cast [@cursor] 豪猪诱饵"},
aoshusheji = {ID = 49045, Name = "/cast 奥术射击\\n/petattack [combat]\\n/cast [@pettarget,exists] 巨兽撕咬\\n/cast [@pettarget,exists] 撕咬\\n/petautocastoff 撕咬\\n/petautocastoff 野蛮撕扯\\n/petautocaston 爪击"},
duochongsheji = {ID = 49048, Name = "/cast 多重射击\\n/petattack [combat]\\n/cast [@pettarget,exists] 巨兽撕咬\\n/cast [@pettarget,exists] 撕咬\\n/petautocastoff 撕咬\\n/petautocastoff 野蛮撕扯\\n/petautocaston 爪击"},
wengusheji = {ID = 49052, Name = "/cast 稳固射击\\n/petattack [combat]\\n/cast [@pettarget,exists] 巨兽撕咬\\n/cast [@pettarget,exists] 撕咬\\n/petautocastoff 撕咬\\n/petautocastoff 野蛮撕扯\\n/petautocaston 爪击"},
kuangyenuhuo = {ID = 19574, Name = "狂野怒火"},
jisusheji = {ID = 3045, Name = "/cast 急速射击\\n/cast 野性呼唤"},
JDdushedingci = {ID = 9049001, Name = "/cast [@focus] 毒蛇钉刺"},
yuanchengbaofa = {ID = 9999999, Name = "/cast 狮心(种族特长)\\n/cast 石像形态(种族特长)\\n/cast 狂暴(种族特长)\\n/cast 血性狂怒(种族特长)\\n/use 10\\n/use 13\\n/use 14"},
GlobalCD = {ID = 61304, Name = "全局冷却"},
},

ZhongZuSpells = {
shixin = {ID = 20599, Name = "狮心(种族特长)"},
shixiangxingtai = {ID = 20594, Name = "石像形态(种族特长)"},
kuangbao = {ID = 26297, Name = "狂暴(种族特长)"},
xuexingkuangnu = {ID = 20572, Name = "血性狂怒(种族特长)"},
},

Buffs = {
longyingshouhu = {ID = 61847, Name = "龙鹰守护"},
xiongyingsheji = {ID = 1284379, Name = "雄鹰射击"},
zhiliaochongwu = {ID = 48990, Name = "治疗宠物"},
kuisheshouhu = {ID = 34074, Name = "蝰蛇守护"},
},

Debuffs = {
lierenyinji = {ID = 53338, Name = "猎人印记"},
baozhasheji4 = {ID = 60053, Name = "爆炸射击"},
baozhaxianjing = {ID = 49065, Name = "爆炸陷阱效果"},
dushedingci = {ID = 49001, Name = "毒蛇钉刺"},
},

Thresholds = {
castWindow = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
},

Items = {
shoutao = {ID = 10, Name = 10},
shipin1 = {ID = 13, Name = 13},
shipin2 = {ID = 14, Name = 14},
jiasuyaoshui = {ID = 40211, Name = "加速药水"},
salongxietiezhadan = {ID = 41119, Name = "萨隆邪铁炸弹"},
tongyongzhadan = {ID = 42641, Name = "通用热力工程炸药"},
},
}

local ActionList = {
{Config.Spells.wengusheji.ID, "macro", Config.Spells.wengusheji.Name,GetSpellTexture("稳固射击")},
{Config.Spells.dushedingci.ID, "macro", Config.Spells.dushedingci.Name,GetSpellTexture("毒蛇钉刺")},
{Config.Spells.shaluosheji.ID, "macro", Config.Spells.shaluosheji.Name,GetSpellTexture("杀戮射击")},
{Config.Spells.JDshaluosheji.ID, "macro", Config.Spells.JDshaluosheji.Name,GetSpellTexture("杀戮射击")},
{Config.Spells.xiongyingsheji.ID, "macro", Config.Spells.xiongyingsheji.Name,GetSpellTexture("雄鹰射击")},
{Config.Spells.baozhaxianjing.ID, "macro", Config.Spells.baozhaxianjing.Name,GetSpellTexture("陷阱发射器：爆炸陷阱")},
{Config.Spells.haozhuyouer.ID, "macro", Config.Spells.haozhuyouer.Name,GetSpellTexture("豪猪诱饵")},
{Config.Spells.aoshusheji.ID, "macro", Config.Spells.aoshusheji.Name,GetSpellTexture("奥术射击")},
{Config.Spells.shalumingling.ID, "spell", Config.Spells.shalumingling.Name},
{Config.Spells.duochongsheji.ID, "macro", Config.Spells.duochongsheji.Name,GetSpellTexture("多重射击")},
{Config.Spells.kuangyenuhuo.ID, "spell", Config.Spells.kuangyenuhuo.Name},
{Config.Spells.jisusheji.ID, "macro", Config.Spells.jisusheji.Name,GetSpellTexture("急速射击")},
{Config.Spells.JDdushedingci.ID, "macro", Config.Spells.JDdushedingci.Name,GetSpellTexture("毒蛇钉刺")},
{Config.Spells.yuanchengbaofa.ID, "macro", Config.Spells.yuanchengbaofa.Name, 237576},

{ 75, "macro", "/cast !自动射击", GetSpellTexture("自动射击") },
{Config.Spells.lierenyinji.ID, "spell", Config.Spells.lierenyinji.Name},

{Config.Spells.fuhuochongwu.ID, "spell", Config.Spells.fuhuochongwu.Name},
{Config.Spells.zhaohuanchongwu.ID, "spell", Config.Spells.zhaohuanchongwu.Name},
{Config.Spells.longyingshouhu.ID, "spell", Config.Spells.longyingshouhu.Name},
{Config.Spells.kuisheshouhu.ID, "spell", Config.Spells.kuisheshouhu.Name},
}

local function APLCallback_BeastMasteryHunterSimple()
local NextSpellID = 75
local GCD = HGD_getSpellCD(Config.Spells.GlobalCD.ID)
local ManaPercent = getManaPercent()
local InCombat = UnitAffectingCombat("player")
local IsMoving = IsPlayerMoving()
local HasFocus = UnitExists("focus")
local IsPetSummoned = hasPet()
local IsBossFight = isTargetBossOrInNpcList()
local TargetHPPercent = getHPPercent("target")
local JDHPPercent = getHPPercent("focus")
local PetHPPercent = getHPPercent("pet")
local IsFocusInRange = isFocusInRangeById(Config.Spells.dushedingci.ID)
local TargetDeadTime = HGD_getTargetDeadTime()
local HasSilence = hasSilenceDebuff()
local targetName = UnitName("target")

local longyingshouhuCD = math.max(0, (HGD_getSpellCD(Config.Spells.longyingshouhu.ID) or 999) - GCD)

local fuhuochongwuCD = math.max(0, (HGD_getSpellCD(Config.Spells.fuhuochongwu.ID) or 999) - GCD)
local zhaohuanchongwuCD = math.max(0, (HGD_getSpellCD(Config.Spells.zhaohuanchongwu.ID) or 999) - GCD)
local shaluminglingCD = math.max(0, (HGD_getSpellCD(Config.Spells.shalumingling.ID) or 999) - GCD)
local dushedingciCD = math.max(0, (HGD_getSpellCD(Config.Spells.dushedingci.ID) or 999) - GCD)
local lierenyinjiCD = math.max(0, (HGD_getSpellCD(Config.Spells.lierenyinji.ID) or 999) - GCD)
local shaluoshejiCD = math.max(0, (HGD_getSpellCD(Config.Spells.shaluosheji.ID) or 999) - GCD)
local xiongyingshejiCD = math.max(0, (HGD_getSpellCD(Config.Spells.xiongyingsheji.ID) or 999) - GCD)
local baozhaxianjingCD = math.max(0, (HGD_getSpellCD(Config.Spells.baozhaxianjing.ID) or 999) - GCD)
local haozhuyouerCD = math.max(0, (HGD_getSpellCD(Config.Spells.haozhuyouer.ID) or 999) - GCD)
local aoshushejiCD = math.max(0, (HGD_getSpellCD(Config.Spells.aoshusheji.ID) or 999) - GCD)
local duochongshejiCD = math.max(0, (HGD_getSpellCD(Config.Spells.duochongsheji.ID) or 999) - GCD)
local wengushejiCD = math.max(0, (HGD_getSpellCD(Config.Spells.wengusheji.ID) or 999) - GCD)
local kuangyenuhuoCD = math.max(0, (HGD_getSpellCD(Config.Spells.kuangyenuhuo.ID) or 999) - GCD)
local jisushejiCD = math.max(0, (HGD_getSpellCD(Config.Spells.jisusheji.ID) or 999) - GCD)

local shoutaoCD = HGD_getItemCD(Config.Items.shoutao.ID)
local shipin1CD = HGD_getItemCD(Config.Items.shipin1.ID)
local shipin2CD = HGD_getItemCD(Config.Items.shipin2.ID)

local jiasuyaoshuiCD = getBagItemCD(Config.Items.jiasuyaoshui.ID)
local salongxietiezhadanCD = getBagItemCD(Config.Items.salongxietiezhadan.ID)
local tongyongzhadanCD = getBagItemCD(Config.Items.tongyongzhadan.ID)

local shixinCD = math.max(0, (HGD_getSpellCD(Config.ZhongZuSpells.shixin.ID) or 999) - GCD)
local shixiangxingtaiCD = math.max(0, (HGD_getSpellCD(Config.ZhongZuSpells.shixiangxingtai.ID) or 999) - GCD)
local kuangbaoCD = math.max(0, (HGD_getSpellCD(Config.ZhongZuSpells.kuangbao.ID) or 999) - GCD)
local xuexingkuangnuCD = math.max(0, (HGD_getSpellCD(Config.ZhongZuSpells.xuexingkuangnu.ID) or 999) - GCD)

local longyingshouhuBuff = math.max(0, getMyBuff(Config.Buffs.longyingshouhu.ID))

local xiongyingshejiRank = math.max(0, getBuffRankByPlayer("player",Config.Buffs.xiongyingsheji.ID))
local kuisheshouhuBuff = math.max(0, getMyBuff(Config.Buffs.kuisheshouhu.ID))

local lierenyinjiDebuff = math.max(0, getTargetDebuff(Config.Debuffs.lierenyinji.ID))
local dushedingciDebuff = math.max(0, getMySourceDebuff(Config.Debuffs.dushedingci.ID))
local baozhaxianjingDebuff = math.max(0, getMySourceDebuff(Config.Debuffs.baozhaxianjing.ID))
local JDdushedingciDebuff = math.max(0, getFocusDebuffByPlayer(Config.Debuffs.dushedingci.ID))

if not InCombat and isFirstBurstDone then
isFirstBurstDone = false
end

if IsPetSummoned == 0 and zhaohuanchongwuCD <= Config.Thresholds.castWindow and not InCombat then
NextSpellID = Config.Spells.zhaohuanchongwu.ID
return NextSpellID
end

if HGDParam.config.AutoViper then
local function PlayerManaPct()
if HuaGuDuo.Engine and HuaGuDuo.Engine.manaPct then
return HuaGuDuo.Engine.manaPct(0)
end
local mana = UnitPower("player", 0)
local maxMana = UnitPowerMax("player", 0)
return maxMana > 0 and (mana / maxMana) * 100 or 100
end
if PlayerManaPct() <= 60 and (duochongshejiCD + GCD) >= 9 then
NextSpellID = Config.Spells.kuisheshouhu.ID
return NextSpellID
elseif longyingshouhuBuff == 0 and longyingshouhuCD <= Config.Thresholds.castWindow then
NextSpellID = Config.Spells.longyingshouhu.ID
return NextSpellID
end
end

if IsBossFight then
if lierenyinjiDebuff <= 0 and lierenyinjiCD <= Config.Thresholds.castWindow and not InCombat then
NextSpellID = Config.Spells.lierenyinji.ID
return NextSpellID
end
end

if IsPetSummoned == 2 and not InCombat then
if PetHPPercent == 0 and fuhuochongwuCD <= Config.Thresholds.castWindow then
NextSpellID = Config.Spells.fuhuochongwu.ID
return NextSpellID
end
end

if shaluminglingCD <= Config.Thresholds.castWindow and InCombat and IsBossFight and not HasSilence and IsPetSummoned ~= 0 then
NextSpellID = Config.Spells.shalumingling.ID
return NextSpellID
end

if JDHPPercent < 20 and IsFocusInRange and shaluoshejiCD <= Config.Thresholds.castWindow then
NextSpellID = Config.Spells.JDshaluosheji.ID
return NextSpellID
end

if kuangyenuhuoCD <= Config.Thresholds.castWindow and InCombat and IsBossFight and IsPetSummoned ~= 0 and HGDParam.config.autoKuangyenuhuo then
NextSpellID = Config.Spells.kuangyenuhuo.ID
return NextSpellID
end

if HGDParam.config.autoFirstJisusheji and jisushejiCD <= Config.Thresholds.castWindow and InCombat and IsBossFight and not isFirstBurstDone then
NextSpellID = Config.Spells.jisusheji.ID
return NextSpellID
end

if HGDParam.config.autoFirstBurst and IsBossFight and InCombat and HuaGuDuo.Engine.hasBurstReady({20599,20594,26297,20572,20554,33697,33702,28730}, {10,13,14}, {40211,40212,40093}) then
if IsBossFight and InCombat then
NextSpellID = Config.Spells.yuanchengbaofa.ID
return NextSpellID
end
end

if IsBossFight then
if lierenyinjiDebuff <= 0 and lierenyinjiCD <= Config.Thresholds.castWindow and TargetHPPercent < 90 and not HasSilence then
NextSpellID = Config.Spells.lierenyinji.ID
return NextSpellID
end
end

--[2026-10-13 #4倒置修复: 钉刺维持上移至杀戮射击之前(对齐参考 维持钉刺组>核心循环组);
-- 原结构斩杀期(HP<20)无钉刺时会先杀戮射击再补钉刺]
--[2026-11-01 装备自适应: DOT刷新窗口根据装备调整 - 不再等到完全消失]
if dushedingciDebuff <= getAdaptiveRefreshWindow() and dushedingciCD <= Config.Thresholds.castWindow and (GetTime() - lastdushedingciTime) > 2 and TargetDeadTime > 5 then
NextSpellID = Config.Spells.dushedingci.ID
return NextSpellID
end

if TargetHPPercent < 20 and shaluoshejiCD <= Config.Thresholds.castWindow then
NextSpellID = Config.Spells.shaluosheji.ID
return NextSpellID
end

if xiongyingshejiCD <= Config.Thresholds.castWindow then
if xiongyingshejiRank < 2 then
NextSpellID = Config.Spells.xiongyingsheji.ID
return NextSpellID
elseif lastXYShootTime <= GetTime() - 16.5 then
NextSpellID = Config.Spells.xiongyingsheji.ID
return NextSpellID
end
end

if JDdushedingciDebuff <= 0 and IsFocusInRange and dushedingciCD <= Config.Thresholds.castWindow and (GetTime() - lastdushedingciTime) > 2 then
NextSpellID = Config.Spells.JDdushedingci.ID
return NextSpellID
end

if baozhaxianjingCD <= Config.Thresholds.castWindow and HGDParam.config.autoTrap then
NextSpellID = Config.Spells.baozhaxianjing.ID
return NextSpellID
end

if not hasChenggong and aoshushejiCD <= Config.Thresholds.castWindow then
NextSpellID = Config.Spells.aoshusheji.ID
return NextSpellID
end

if (not hasChenggong or isAOETiming) and duochongshejiCD <= Config.Thresholds.castWindow and not isNotDuochongshejiInNameList() then
NextSpellID = Config.Spells.duochongsheji.ID
return NextSpellID
end

--[2026-10-30 豪猪诱饵可达性修复: 稳固射击无冷却, 其门控在GCD结束后恒真 → 任何排在它之后的
-- 无读条技能永远轮不到(2026-10-13 #4把它下移到稳固之后, 导致豪猪诱饵全程不推荐).
-- 恢复到"多重射击之后、稳固射击之前"——25秒CD每就绪即施放, 不抢占奥术/多重等高优先级;
-- 参考顺序 稳固>豪猪 依赖施法锁语义, 帧轮询推荐器按字面顺序会饿死豪猪]
if haozhuyouerCD <= Config.Thresholds.castWindow and HGDParam.config.autoHaozhu and not isNotDuochongshejiInNameList() then
NextSpellID = Config.Spells.haozhuyouer.ID
return NextSpellID
end

if wengushejiCD <= Config.Thresholds.castWindow then
NextSpellID = Config.Spells.wengusheji.ID
return NextSpellID
end
return NextSpellID
end

local function onCLEUEvent()
local _, subEvent, _, srcGUID, _, _, _, destGUID, _, _, _, spellID = CLEU()

if (srcGUID == UnitGUID("player")
and subEvent == "SPELL_CAST_SUCCESS"
and spellID == Config.Spells.xiongyingsheji.ID) then
lastXYShootTime = currentXYShootTime
currentXYShootTime = GetTime()
end

if (srcGUID == UnitGUID("player")
and subEvent == "SPELL_CAST_SUCCESS"
and spellID == Config.Spells.jisusheji.ID) then
isFirstBurstDone = true
end

if (srcGUID == UnitGUID("player")
and subEvent == "SPELL_CAST_SUCCESS"
and spellID == Config.Spells.dushedingci.ID) then
lastdushedingciTime = GetTime()
end

if (srcGUID == UnitGUID("player")
and subEvent == "SPELL_CAST_SUCCESS"
and spellID == Config.Spells.baozhaxianjing.ID) then

isAOETiming = false
end

if (srcGUID == UnitGUID("player")
and (subEvent == "SPELL_DAMAGE" or subEvent == "SPELL_MISSED")
and spellID == Config.Debuffs.baozhaxianjing.ID
and isAOETiming == false and destGUID ~= UnitGUID("target")) then

isAOETiming = true
end
end

local Manager = CreateFrame("Frame","HuaGuDuo_BM_Manager", UIParent)
--[2026-10-08 v2.0 Bug修复: 恢复COMBAT_LOG_EVENT_UNFILTERED事件]
Manager:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
Manager:RegisterEvent("PLAYER_REGEN_DISABLED")
Manager:RegisterEvent("PLAYER_REGEN_ENABLED")
Manager:SetScript("OnEvent", function(self, e, ...)
if (e == "COMBAT_LOG_EVENT_UNFILTERED") then
onCLEUEvent(e)
elseif e == "PLAYER_REGEN_DISABLED" then

local link = GetInventoryItemLink("player", INVSLOT_RANGED)
if link and string.find(link, "群星之怒", 1, true) then
hasChenggong = true
end
elseif e == "PLAYER_REGEN_ENABLED" then
hasChenggong = false
end
end)

HuaGuDuo.APL_BMHunter = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback_BeastMasteryHunterSimple,
Name = "兽王猎人",
config = config,
Specials = {
{ Config.Spells.yuanchengbaofa.ID, "远程爆发", "auto" },
{ Config.Spells.kuangyenuhuo.ID, "狂野怒火", "auto" },
{ Config.Spells.jisusheji.ID, "急速射击", "auto" },
},
key = "HUNTER:BEASTMASTERY",
debug = function()
return string.format("宠物=%s 蓝=%s 雄鹰层=%s 蝰蛇BUFF=%s 印记=%s 毒蛇=%s 爆炸陷阱DOT=%s",
tostring(hasPet()), math.floor(getManaPercent()), tostring(getBuffRankByPlayer("player", Config.Buffs.xiongyingsheji.ID)),
math.floor(getMyBuff(Config.Buffs.kuisheshouhu.ID)), math.floor(getTargetDebuff(Config.Debuffs.lierenyinji.ID)),
math.floor(getMySourceDebuff(Config.Debuffs.dushedingci.ID)), math.floor(getMySourceDebuff(Config.Debuffs.baozhaxianjing.ID)))
end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.HUNTER = HuaGuDuo.APLs.HUNTER or {}
HuaGuDuo.APLs.HUNTER.BEASTMASTERY = HuaGuDuo.APL_BMHunter
return HuaGuDuo.APL_BMHunter
