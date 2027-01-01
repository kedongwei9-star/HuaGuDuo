--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)


HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_ArcaneMage then return HuaGuDuo.APL_ArcaneMage end

local config = { autoBurst = true, autoEvoke = true, autoInterrupt = true }
local HGDParam = { config = config }
local hgd_env = { config = config }

local Engine = HuaGuDuo.Engine

--[2026-11-01 装备自适应: 根据装备等级动态调整法力阈值]
local function getAdaptiveManaThreshold(base)
local gearScore = Engine.getGearScore() or 0
if gearScore > 250 then return base - 8 end
if gearScore > 225 then return base - 4 end
return base
end

local BurstMacroID = 9990002
local BurstMacro = "/cqs\\n/cast 奥术强化\\n/cast 气定神闲\\n"..HuaGuDuo.Engine.getBurstDynamicPart().."/cqs"

--[2026-11-04 清单对齐: 4T9状态(进战斗事件扫描, 见文件底部Manager)]
local hasT9Suit4 = false

local ActionList = {
{ 12042, "macro", "/cast 奥术强化", GetSpellTexture("奥术强化") },
--[2026-11-03 技能标错修复: 12043在客户端DBC中为"气定神闲"(瞬发下一法术), 旧写法"思维冷却"是奥术飞弹的触发型被动, 无法施放]
{ 12043, "macro", "/cast 气定神闲", GetSpellTexture("气定神闲") },
{ 12051, "macro", "/cast [nochanneling] 唤醒", GetSpellTexture("唤醒") },
{ 42985, "macro", "/cast 制造法力宝石", GetSpellTexture("制造法力宝石") },
{ 42995, "spell", "奥术智慧" },
{ 42897, "macro", "/cast 奥术冲击", GetSpellTexture("奥术冲击") },
{ 42845, "macro", "/cast [nochanneling] 奥术飞弹", GetSpellTexture("奥术飞弹") },
--[2026-11-22 AOE] 3目标以上近身AOE填充
{ 42921, "macro", "/cast 魔爆术", GetSpellTexture("魔爆术") },
{ 44425, "macro", "/cast 奥术弹幕", GetSpellTexture("奥术弹幕") },
{ BurstMacroID, "macro", BurstMacro, GetSpellTexture("奥术强化") },
--[2026-11-01 校准: 补齐缺失的打断技能]
{ 2139, "spell", "法术反制" },
{ 6603, "macro", "/targetenemy [dead][noharm]\\n/startattack" },
}

local function APLCallback()
local win = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
local GCD = HGD_getSpellCD(61304) or 0
--[2026-10-12 修复: 唤醒(12051)为引导法术, UnitCastingInfo返回nil导致引导后段GCD空窗,
-- APL继续推荐奥术冲击打断唤醒=回蓝不足. 加UnitChannelInfo回退锁定引导期GCD(同毁灭术混沌流星修复)]
local _castName, _, _, _, _endMs = UnitCastingInfo("player")
if not _castName and UnitChannelInfo then
_castName, _, _, _, _endMs = UnitChannelInfo("player")
end
if _castName ~= nil then
GCD = math.max((_endMs/1000 - GetTime()), GCD)
end
local isCombat = UnitAffectingCombat("player")
local manaPct = (UnitPower("player", 0) / UnitPowerMax("player", 0)) * 100
local targetDeadTime = HGD_getTargetDeadTime() or 999
local isBoss = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))

local function remBuff(id)
return math.max(0, (HGD_getBuff("player", id, "HELPFUL|PLAYER") or 0) - GCD)
end
local function cd(id)
return HGD_cdOf(id, GCD)
end

--[2026-11-01 校准: 目标可打断判定(施法/引导且非免疫打断)]
local function TargetIsCasting()
local name, _, _, _, _, _, _, notInterruptible = UnitCastingInfo("target")
if name and not notInterruptible then return true end
local channelName, _, _, _, _, _, notInterruptible2 = UnitChannelInfo("target")
if channelName and not notInterruptible2 then return true end
return false
end

local _, arcaneCharges = HGD_getBuff("player", 36032, "HELPFUL|PLAYER")
arcaneCharges = arcaneCharges or 0
--[2026-10-14 修复rank失配: 51474实为星界转移(萨满技能), 飞弹速射buff应为44401;
-- 改按名称检测(免疫rank重映射), buff桥接层支持名称匹配]
local missileBarrage = remBuff("飞弹速射") > 0

if not isCombat or not UnitExists("target") or not UnitCanAttack("player", "target") or UnitIsDead("target") then
if (HGD_getBuff("player", 42995, "HELPFUL|PLAYER") or 0) <= 0 then return 42995 end
if GetItemCount(33312) == 0 and cd(42985) <= win then return 42985 end

if UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDead("target") then
return 42897
end
return 6603
end

if HGDParam.config.autoInterrupt and cd(2139) <= win and TargetIsCasting() then return 2139 end

if HGDParam.config.autoBurst and isBoss and cd(BurstMacroID) <= win and targetDeadTime > 25 then
if HuaGuDuo.Engine.hasBurstReady({20599,20594,26297,20572,20554,33697,33702,28730},{10,13,14},{40211,40212,40093}) then return BurstMacroID end
end

if HGDParam.config.autoEvoke and manaPct <= getAdaptiveManaThreshold(25) and targetDeadTime > 8 and cd(12051) <= win then
return 12051
end

local isMoving = GetUnitSpeed("player") > 0

--[2026-11-22 AOE] 3目标以上用魔爆术(8码AOE, 无CD)填充; 蓝量过低时仍交给上面的唤醒/单体循环.
if not isMoving and manaPct > 15 and HuaGuDuo.Engine.getAOECount() >= 3 and cd(42921) <= win then
return 42921
end

local function scorePick()
local best, bestScore = 6603, -1
local function consider(id, score)
if score > bestScore then best, bestScore = id, score end
end

--[2026-11-01 装备自适应: 奥术 charges >= 4 且有飞弹速射时优先倾泻]
if arcaneCharges >= 4 and missileBarrage and cd(42845) <= win then
consider(42845, 700)
end

--[2026-11-01 移动施法: 移动时优先使用奥术弹幕(瞬发)]
if isMoving and cd(44425) <= win then
consider(44425, 680)
end

--[2026-11-04 清单对齐: 4T9下飞弹CD即将就绪(<2s)时优先等飞弹(继续奥冲), 不用弹幕泄层; 移动分支保持弹幕]
local waitMissiles = hasT9Suit4 and not isMoving and cd(42845) < 2

if arcaneCharges >= 4 and cd(44425) <= win and not waitMissiles then
consider(44425, 600)
end

if cd(42897) <= win then
consider(42897, 500)
end
return best
end
local pick = scorePick()
if pick ~= 6603 then return pick end
return 6603
end

--[2026-11-04 清单对齐: 仿APL_FrostMage T7扫描写法, 进战斗扫法师T9件数(Khadgar's/Sunstrider's Regalia三档共30件, ID连续区间47748-47777), >=4件置4T9]
local Manager = CreateFrame("Frame", "HuaGuDuo_ArcaneMage_Manager")
Manager:RegisterEvent("PLAYER_REGEN_DISABLED")
Manager:RegisterEvent("PLAYER_REGEN_ENABLED")
Manager:SetScript("OnEvent", function(_, evt)
if evt == "PLAYER_REGEN_DISABLED" then
local T9SuitCount = 0
for _, slot in ipairs({INVSLOT_HEAD, INVSLOT_SHOULDER, INVSLOT_CHEST, INVSLOT_HAND, INVSLOT_LEGS}) do
local itemID = HuaGuDuo.Engine.getInventoryItemID(slot)
if itemID and itemID >= 47748 and itemID <= 47777 then T9SuitCount = T9SuitCount + 1 end
end
hasT9Suit4 = (T9SuitCount >= 4)
elseif evt == "PLAYER_REGEN_ENABLED" then
hasT9Suit4 = false
end
end)

HuaGuDuo.APL_ArcaneMage = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback,
Name = "奥术法师",
config = config,
Specials = { {BurstMacroID, "爆发(奥术强化+饰品)", "auto"} },
}
HuaGuDuo.APL_ArcaneMage.key = "MAGE:ARCANE"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MAGE = HuaGuDuo.APLs.MAGE or {}
HuaGuDuo.APLs.MAGE.ARCANE = HuaGuDuo.APL_ArcaneMage
return HuaGuDuo.APL_ArcaneMage
