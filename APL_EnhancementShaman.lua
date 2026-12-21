local Engine = HuaGuDuo.Engine
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_EnhancementShaman then return HuaGuDuo.APL_EnhancementShaman end

local config = { useFeralSpirit=true, useFireElemental=true, autoKick=true, autoBomb=true, smartAOE=true, shamanisticRageThreshold=30 }
local hgd_env = { config = config }
local HGDParam = hgd_env

--[2026-11-16 修复开关失效: 原实现在加载期把 hgd_env.config 复制成独立的 Config 快照,
-- 而面板/存档回灌只写 apl.config(=hgd_env.config), 快照永不更新 → 智能AOE/自动打断/
-- 工程炸弹/火元素/萨满之怒阈值 在界面上改了不生效, 必须改文件重载才生效.
-- 现回调统一直读实时配置(HGDParam.config), 删除快照表与仅供快照使用的 b/n 转换函数]

local function getAdaptiveAOEThreshold(base)
    local haste = Engine.getHastePercent() or 0
    local gearScore = Engine.getGearScore() or 0
    local reduction = haste / 100 * 0.2
    if gearScore > 250 then reduction = reduction + 0.1 end
    return math.max(2, math.floor(base * (1 - reduction)))
end

local function getAdaptiveManaThreshold(base)
    local gearScore = Engine.getGearScore() or 0
    if gearScore > 250 then return base - 10 end
    if gearScore > 225 then return base - 5 end
    return base
end

local SPELL = {
LavaLash = 1272856,
LavaLash2 = 60103,
Stormstrike = 17364,
LavaBurst = 60043,
FlameShock = 49233,
LightningBolt = 49238,
ChainLightning = 49271,
EarthShock = 49231,
FireNova = 61657,
MagmaTotem = 58734,
LightningShield = 49281,
FeralSpirit = 51533,
FireElemental = 2894,
CallOfElements = 66842, --[2026-10-21 修复#65: WotLK的GetSpellInfo第7位是castTime非法spellID(瞬发为0, Lua中0为真值, or兜底永不生效), 改为固定ID]
ShamanisticRage = 30823,
WindShear = 57994,
WindfuryWeapon = 58804,
FTWeapon = 58790,
FTWeapon9 = 58789,

}

local AURA = {
MaelstromWeapon = 1283511,
MaelstromWeapon2 = 53817,
LightningShield = 49281,

}

local ActionList = {
--[2026-11-03 技能ID错用修复: 1272856客户端名实为"熔岩强击"(泰坦重编号版), 原行ID与施放名
-- "熔岩猛击"(60103)不符. 学会60103的角色canUse(1272856)失败→熔岩猛击永不推荐(卡技能);
-- 学会1272856的角色反之. 两变体各置一行(ID↔施放名一致), 回调按isKnownSpell选已学版本]
{SPELL.LavaLash, "spell", "熔岩强击"},
{SPELL.LavaLash2, "spell", "熔岩猛击"},
{SPELL.Stormstrike, "spell", "风暴打击"},
{SPELL.LavaBurst, "spell", "熔岩爆裂"},
{SPELL.FlameShock, "spell", "烈焰震击"},
{SPELL.LightningBolt, "spell", "闪电箭"},
{SPELL.ChainLightning, "spell", "闪电链"},
{SPELL.EarthShock, "spell", "大地震击"},
{SPELL.FireNova, "spell", "火焰新星"},
{SPELL.MagmaTotem, "spell", "熔岩图腾"},
{SPELL.LightningShield, "spell", "闪电之盾"},
{SPELL.FeralSpirit, "macro", "/cast 狂暴(种族特长)\\n/cast 血性狂怒(种族特长)\\n/cast 石像形态(种族特长)\\n/use 10\\n/use 13\\n/use 14\\n/cast 野性狼魂\\n/petdefensive\\n/petattack", GetSpellTexture("野性狼魂")},
{SPELL.FireElemental, "spell", "火元素图腾"},
{SPELL.CallOfElements, "spell", "元素的召唤"},
{SPELL.ShamanisticRage, "spell", "萨满之怒"},
{SPELL.WindShear, "spell", "风剪"},
{SPELL.WindfuryWeapon, "spell", "风怒武器"},
{SPELL.FTWeapon, "macro", "/use [@none] 火舌武器\\n/use 17\\n/click StaticPopup1Button1", GetSpellTexture("火舌武器")},
{SPELL.FTWeapon9, "macro", "/use [@none] 火舌武器(等级 9)\\n/use 16\\n/click StaticPopup1Button1", GetSpellTexture("火舌武器")},
{-112, "item", 10},
{-100, "macro", "/cqs\\n/use 通用热力工程炸药\\n/use [@player] 萨隆邪铁炸弹\\n/cqs", 133035},

{6603, "macro", "/startattack\\n/petattack [combat]"},

}

--[2026-11-03 熔岩猛击双变体选择: 已学泰坦版(1272856熔岩强击)优先, 否则退回WotLK版(60103熔岩猛击)]
local function lavaLashID()
if Engine.isKnownSpell and Engine.isKnownSpell(SPELL.LavaLash) then return SPELL.LavaLash end
return SPELL.LavaLash2
end

local TotemState = {
magmaGUID = nil,
placedTime = 0,
targetGUID = nil,
lastTickDestGUID = nil,
lastTickAny = 0,
lastTickTarget = 0,
lastTotemStart = 0,
}

local petAttackPending = false
local petAttackStep = 0
local lastPetAttackTime = 0
local lastTargetGUID = ""

local function getEnemyCount()

return Engine.getAOECount()
end

local function shouldKick()
if not UnitExists("target") or UnitIsDead("target") then return false end
local castName, _, _, _, _, _, _, notInterruptible = UnitCastingInfo("target")
if not castName then
--[2026-10-20 H2修复: UnitChannelInfo第7位=notInterruptible, 原取第8位(spellID数字恒真)→引导永不风剪]
castName, _, _, _, _, _, notInterruptible = UnitChannelInfo("target")
end
return castName and (not notInterruptible or notInterruptible == false)
end

local function GetFireTotemInfo()
if not GetTotemInfo then return false, "" end
local haveTotem, totemName = GetTotemInfo(1)
return haveTotem and totemName and totemName ~= "", totemName or ""
end

local function HasAllTotems()
if not GetTotemInfo then return false end
for slot = 1, 4 do
local haveTotem, totemName = GetTotemInfo(slot)
if not haveTotem or not totemName or totemName == "" then
return false
end
end
return true
end

local function GetTotemNeeds()
local fireTotemExists, fireTotemName = GetFireTotemInfo()
local hasFireElemental = (fireTotemName == "火元素图腾")
local currentTargetGUID = UnitGUID("target") or ""
local now = GetTime()
local targetIsBoss = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))

if hasFireElemental then
return true, true, false
end

if not fireTotemExists then
TotemState.magmaGUID = nil
return false, false, true
end

local haveMagma = fireTotemName and (fireTotemName:find("熔岩图腾") or fireTotemName:find("Magma Totem"))
if not haveMagma then
TotemState.magmaGUID = nil
return true, false, true
end

local _, _, startTime, duration = GetTotemInfo(1)
if startTime and math.abs(startTime - TotemState.lastTotemStart) > 0.5 then
TotemState.lastTotemStart = startTime
TotemState.placedTime = startTime
TotemState.targetGUID = currentTargetGUID
TotemState.lastTickDestGUID = nil
TotemState.lastTickAny = startTime
TotemState.lastTickTarget = startTime
end

local needMagma = false

if startTime and duration then
local remain = (startTime + duration) - now
if remain < 0 then
needMagma = true
end
end

if not needMagma and TotemState.lastTickAny >= TotemState.placedTime then
if (now - TotemState.lastTickAny > 4) then
needMagma = true
end
end

if not needMagma
and TotemState.lastTickDestGUID
and TotemState.lastTickDestGUID ~= currentTargetGUID
and now - TotemState.lastTickAny <= 4 then
if now - TotemState.lastTickTarget > 4 then
--[2026-11-16 修复死分支: Engine.getRange最细档为10(9.9码), <=8恒假 → 换目标后岩浆重定位永不触发]
if Engine.getRange("target") <= 10 then
needMagma = true
end
end
end

if not needMagma
and TotemState.lastTickDestGUID == currentTargetGUID
and TotemState.lastTickTarget >= TotemState.placedTime
and now - TotemState.lastTickTarget > (targetIsBoss and 3 or 5) then
needMagma = true
end

if not needMagma
and currentTargetGUID ~= ""
and currentTargetGUID ~= TotemState.targetGUID
and now - TotemState.placedTime > (targetIsBoss and 3 or 999) then
if now - TotemState.lastTickTarget > 4 then
--[2026-11-16 修复死分支: 同上, 最近档<=10]
if Engine.getRange("target") <= 10 then
needMagma = true
end
end
end

return true, false, needMagma
end

local function canFireNova()
local fireTotemExists, fireTotemName = GetFireTotemInfo()
if not fireTotemExists then
return false
end

local haveMagma = fireTotemName and (fireTotemName:find("熔岩图腾") or fireTotemName:find("Magma Totem"))
if not haveMagma then
return true
end

local now = GetTime()
local targetIsBoss = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))

if now - TotemState.lastTickTarget <= 2.5 then
return true
end

if targetIsBoss then
return false
end

--[2026-11-16 修复死分支: getRange最细档为10(9.9码), <=5恒假; 取最近档<=10]
if (now - TotemState.placedTime < 3 and Engine.getRange("target") <= 10)
or (getEnemyCount() >= getAdaptiveAOEThreshold(2)) then
return true
end

return false
end

local function APLCallback_EnhancementRotation()
local NextSpellID = 6603
if not HGD_getSpellCD then return NextSpellID end

if petAttackPending then
petAttackStep = petAttackStep + 1
if petAttackStep <= 3 then
return 6603
else
petAttackStep = 0
petAttackPending = false
lastPetAttackTime = GetTime()
end
end

local currentTargetGUID = UnitGUID("target") or ""
if currentTargetGUID ~= lastTargetGUID then
lastTargetGUID = currentTargetGUID
if UnitExists("pet") and not UnitIsDead("pet")
and UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDead("target") then
petAttackPending = true
end
end

if GetTime() - lastPetAttackTime > 2.5 then
if UnitExists("pet") and not UnitIsDead("pet")
and UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDead("target") then
lastPetAttackTime = GetTime()
petAttackPending = true
end
end

local GCD = (HGD_getSpellCD(61304) or 0)
local CastWindow = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
local inCombat = UnitAffectingCombat("player")
local inMeleeRange = UnitExists("target") and (IsSpellInRange("风暴打击", "target") == 1)
local inBossFight = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
local isMoving = (GetUnitSpeed("player") > 0)
local isOffhandHasWeapon = (GetInventoryItemLink("player", INVSLOT_OFFHAND) ~= nil)

local _, maelstromStacks = HGD_getBuff("player", AURA.MaelstromWeapon, "HELPFUL")
maelstromStacks = maelstromStacks or 0
local _, maelstromStacks2 = HGD_getBuff("player", AURA.MaelstromWeapon2, "HELPFUL")
maelstromStacks2 = maelstromStacks2 or 0
--[2026-10-13 修复MW5不打熔岩爆裂: 原仅按spellId(1283511/53817)匹配MW buff, 时光服实际
-- buffID若与两者均不一致(参考DK冰冷触摸ID重映射先例)或buff来源标记缺PLAYER被过滤,
-- maelstromStacks恒0→泄能块永不进入→MW5挂着不打熔岩爆裂/闪电箭, 循环表现为卡技能.
-- 新增按名称"漩涡武器"匹配的第三路兜底(HGD_GetUnitAura支持spell==name), 三路取最大层数;
-- 过滤放宽为HELPFUL(MW为萨满专属天赋buff, 不会被敌方施加, 去掉PLAYER防来源标记缺失)]
local _, maelstromStacks3 = HGD_getBuff("player", "漩涡武器", "HELPFUL")
maelstromStacks3 = maelstromStacks3 or 0
maelstromStacks = math.max(maelstromStacks, maelstromStacks2, maelstromStacks3)

local llCD = math.max(0, math.min((HGD_getSpellCD(SPELL.LavaLash)),(HGD_getSpellCD(SPELL.LavaLash2))) - GCD)
local ssCD = HGD_cdOf(SPELL.Stormstrike, GCD)
local lbCD = HGD_cdOf(SPELL.LavaBurst, GCD)
local fsCD = HGD_cdOf(SPELL.FlameShock, GCD)
local esCD = HGD_cdOf(SPELL.EarthShock, GCD)
local fnCD = HGD_cdOf(SPELL.FireNova, GCD)
local mtCD = HGD_cdOf(SPELL.MagmaTotem, GCD)
local clCD = HGD_cdOf(SPELL.ChainLightning, GCD)
local lshCD = HGD_cdOf(SPELL.LightningShield, GCD)
local coeCD = HGD_cdOf(SPELL.CallOfElements, GCD)
local feralCD = HGD_cdOf(SPELL.FeralSpirit, GCD)
local feCD = HGD_cdOf(SPELL.FireElemental, GCD)
local srCD = HGD_cdOf(SPELL.ShamanisticRage, GCD)
local kickCD = HGD_cdOf(SPELL.WindShear, GCD)

local flameShockRem = math.max(0, (HGD_getDebuff("target", SPELL.FlameShock, "HARMFUL|PLAYER") or 0) - GCD)
local lightningShieldRem = math.max(0, (HGD_getBuff("player", AURA.LightningShield, "HELPFUL|PLAYER") or 0) - GCD)

local fireTotemExists, hasFireElemental, needMagmaTotem = GetTotemNeeds()

local enemyCount = getEnemyCount()
local isAOE = HGDParam.config.smartAOE and (enemyCount >= getAdaptiveAOEThreshold(2))

local manaMax = UnitPowerMax("player", 0)
local manaPercent = manaMax > 0 and (UnitPower("player", 0) / manaMax) * 100 or 100

if not inCombat then
if not isOffhandHasWeapon then
local hasMainHandEnchant, mainHandExpiration, _, mainHandEnchantID = GetWeaponEnchantInfo()
if ((not hasMainHandEnchant) or (mainHandExpiration and mainHandExpiration < 600000)) then
return SPELL.WindfuryWeapon
end
else
--[2026-10-13 修复卡火舌附魔: 移除enchantID精确匹配(时光服自定义附魔ID≠旧值3780/3781, 检测永不满足→死循环推荐);
-- 等级差由宏构造保证(主手=火舌武器(等级 9)/槽16, 副手=满级火舌/槽17), 同rank双持被服务器覆盖后缺失手必走not hasXEnchant分支自愈]
local hasMainHandEnchant, mainHandExpiration, _, _, hasOffHandEnchant, offHandExpiration = GetWeaponEnchantInfo()
if ((not hasMainHandEnchant) or (mainHandExpiration and mainHandExpiration < 600000)) then
return SPELL.FTWeapon9
end
if ((not hasOffHandEnchant) or (offHandExpiration and offHandExpiration < 600000)) then
return SPELL.FTWeapon
end
end

if lightningShieldRem <= 0 and lshCD <= CastWindow then
return SPELL.LightningShield
end
if not HasAllTotems() and coeCD <= CastWindow then
return SPELL.CallOfElements
end
return SPELL.FlameShock
end

if not UnitExists("target") or not UnitCanAttack("player", "target") or UnitIsDead("target") then
return 6603
end

if HGDParam.config.autoKick and shouldKick() and kickCD <= CastWindow then
return SPELL.WindShear
end

if (HGDParam.config and HGDParam.config.useFeralSpirit ~= false) and inBossFight and inMeleeRange and feralCD <= CastWindow then
return SPELL.FeralSpirit
end

if inBossFight and inMeleeRange then

if (HGD_getItemCD(10) <= 0) then
return -112
end

if HGDParam.config.autoBomb
and ((GetItemCount(41119) > 0 and HGD_getItemCD(41119) <= 0)
or (GetItemCount(42641) > 0 and HGD_getItemCD(42641) <= 0)) then
return -100
end
end

if manaPercent < getAdaptiveManaThreshold(tonumber(HGDParam.config.shamanisticRageThreshold) or 30) and srCD <= CastWindow then
return SPELL.ShamanisticRage
end

if isAOE then
if not isMoving and mtCD <= CastWindow and needMagmaTotem then
return SPELL.MagmaTotem
end

local flameShockRefreshWindow = GCD + 0.5 --[2026-11-02 G阶段] 对齐元素萨: 5-GCD*0.5≈4.25s窗口过宽→震击剪裁; GCD+0.5更贴高手补dot时机
if flameShockRem <= flameShockRefreshWindow and fsCD <= CastWindow then
return SPELL.FlameShock
end

if enemyCount >= getAdaptiveAOEThreshold(3) then
if canFireNova() and fnCD <= CastWindow then
return SPELL.FireNova
end
if isOffhandHasWeapon and inMeleeRange and llCD <= CastWindow then --[2026-10-08 v0.2 Bug修复: 熔岩猛击需要副手有武器, 原条件写反导致永远不推荐]
return lavaLashID()
end
else
if isOffhandHasWeapon and inMeleeRange and llCD <= CastWindow then --[2026-10-08 v0.2 Bug修复: 同上]
return lavaLashID()
end
if canFireNova() and fnCD <= CastWindow then
return SPELL.FireNova
end
end

if (maelstromStacks == 5
or (not isMoving and not inMeleeRange and maelstromStacks >= 4)) then
if clCD <= CastWindow then
return SPELL.ChainLightning
elseif lbCD <= CastWindow and flameShockRem > 0 then --[2026-10-08 v0.2 Bug修复: 熔岩爆发不检查副手武器]
return SPELL.LavaBurst
else
return SPELL.LightningBolt
end
end

--[2026-11-04 清单对齐: 漩涡舞防溢出(AOE)——近战内非移动且漩涡3-4层(maelstromStacks, 桥接第2返回值)时打闪电链泄层, 低于5层秒放、高于普通填充; 5层优先与烈焰震击确认逻辑不变]
if inMeleeRange and not isMoving and maelstromStacks >= 3 and maelstromStacks < 5 and clCD <= CastWindow then
return SPELL.ChainLightning
end

if inMeleeRange and ssCD <= CastWindow then
return SPELL.Stormstrike
end
else

--[2026-10-13 #4倒置修复: 单目标分支对齐参考序 MW5泄能>风暴打击>烈焰震击刷新>大地震击>熔岩图腾>火焰新星;
-- 大地震击检查复制入本分支提前, 尾部公用大地震击块保留(AOE路径仍走尾部, 单目标路径为幂等复查不会抢先命中)]
if (maelstromStacks == 5
or (not isMoving and not inMeleeRange and maelstromStacks >= 4)) then
if lbCD <= CastWindow and flameShockRem > 0 then --[2026-10-08 v0.2 Bug修复: 熔岩爆发不检查副手]
return SPELL.LavaBurst
else
return SPELL.LightningBolt
end
end

--[2026-11-04 清单对齐: 漩涡舞防溢出(单体)——近战内非移动且漩涡3-4层(maelstromStacks, 桥接第2返回值)时打闪电箭泄层, 低于5层秒放、高于普通填充; 5层优先与烈焰震击确认逻辑不变]
if inMeleeRange and not isMoving and maelstromStacks >= 3 and maelstromStacks < 5 then
return SPELL.LightningBolt
end

if inMeleeRange and ssCD <= CastWindow then
return SPELL.Stormstrike
end

local flameShockRefreshWindow = GCD + 0.5 --[2026-11-02 G阶段] 对齐元素萨: 5-GCD*0.5≈4.25s窗口过宽→震击剪裁; GCD+0.5更贴高手补dot时机
if flameShockRem <= flameShockRefreshWindow and fsCD <= CastWindow then
return SPELL.FlameShock
end

if isOffhandHasWeapon and inMeleeRange and llCD <= CastWindow then --[2026-10-08 v0.2 Bug修复: 熔岩猛击条件修正]
return lavaLashID()
end

if flameShockRem > 3 and esCD <= CastWindow then
return SPELL.EarthShock
end

if not isMoving and mtCD <= CastWindow and needMagmaTotem then
return SPELL.MagmaTotem
end

if canFireNova() and fnCD <= CastWindow then
return SPELL.FireNova
end
end

if HGDParam.config.useFireElemental and inBossFight and not isMoving and feCD <= CastWindow then
return SPELL.FireElemental
end

if flameShockRem > 3 and esCD <= CastWindow then
return SPELL.EarthShock
end

if lightningShieldRem <= 0 and lshCD <= CastWindow then
return SPELL.LightningShield
end

if isOffhandHasWeapon and inMeleeRange and llCD <= CastWindow then --[2026-10-08 v0.2 Bug修复]
return lavaLashID()
end

if (not isMoving and maelstromStacks >= 4) then --[2026-10-08 v0.2 Bug修复: 漩涡武器不检查副手]
if lbCD <= CastWindow and flameShockRem > 1 then
return SPELL.LavaBurst
else
return SPELL.LightningBolt
end
end

return NextSpellID
end

local function onCLEUEvent()
local _, subEvent, _, srcGUID, srcName, srcFlags, _, destGUID, destName, destFlags, _, spellId, spellName = CombatLogGetCurrentEventInfo()
local myGUID = UnitGUID("player")
local now = GetTime()

if myGUID and srcGUID == myGUID and subEvent == "SPELL_SUMMON" then
if spellId == SPELL.MagmaTotem then
TotemState.magmaGUID = destGUID
TotemState.placedTime = now
TotemState.lastTotemStart = now
TotemState.targetGUID = UnitGUID("target") or ""
TotemState.lastTickDestGUID = nil
TotemState.lastTickAny = now
TotemState.lastTickTarget = now
end
end

if TotemState.magmaGUID and srcGUID == TotemState.magmaGUID then
if subEvent == "SPELL_DAMAGE" or subEvent == "SPELL_PERIODIC_DAMAGE" then
TotemState.lastTickAny = now
TotemState.lastTickDestGUID = destGUID
if destGUID == UnitGUID("target") then
TotemState.lastTickTarget = now
end
elseif subEvent == "UNIT_DIED" or subEvent == "SPELL_AURA_REMOVED" then
if destGUID == TotemState.magmaGUID then
TotemState.magmaGUID = nil
end
end
end

if not myGUID or srcGUID ~= myGUID then return end

if subEvent == "SPELL_CAST_SUCCESS" and spellId == SPELL.MagmaTotem then
if not TotemState.magmaGUID then
TotemState.placedTime = now
TotemState.lastTotemStart = now
TotemState.targetGUID = UnitGUID("target") or ""
TotemState.lastTickDestGUID = nil
TotemState.lastTickAny = now
TotemState.lastTickTarget = now
end
end

if subEvent == "SPELL_CAST_SUCCESS" and spellId == SPELL.FeralSpirit then
petAttackPending = true
end
end

local Manager = CreateFrame("Frame", "HuaGuDuo_EnhanceShaman_Manager", UIParent)
--[2026-10-08 v2.0 Bug修复: 恢复COMBAT_LOG_EVENT_UNFILTERED事件]
Manager:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
Manager:SetScript("OnEvent", function(_, event)
if event == "COMBAT_LOG_EVENT_UNFILTERED" then
onCLEUEvent()
end
end)

HuaGuDuo.APL_EnhancementShaman = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback_EnhancementRotation,
Name = "增强萨满",
config = config,
Specials = {},
key = "SHAMAN:ENHANCEMENT",
debug = function() return "增强萨满" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.SHAMAN = HuaGuDuo.APLs.SHAMAN or {}
HuaGuDuo.APLs.SHAMAN.ENHANCEMENT = HuaGuDuo.APL_EnhancementShaman
return HuaGuDuo.APL_EnhancementShaman

