--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)
local Engine = HuaGuDuo.Engine
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_ElementalShaman then return HuaGuDuo.APL_ElementalShaman end
local config = { auto_burst=true, auto_volcano=true, VolcanoAtCursor=false, auto_watershield=true, auto_windshear=true, smart_chainlightning=true, auto_thunderstorm=false }
local hgd_env = { config = config }
local HGDParam = hgd_env

local config = hgd_env.config or {}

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

local S = {
FlameShock = 49233,
--[2026-11-20 移动填充: 冰霜震击为瞬发, 移动期唯一可用的震击填充; 原APL无此技能导致移动期只能待机/空放读条]
FrostShock = 49236,
LavaBurst = 60043,
LightningBolt = 49238,
ChainLightning = 49271,
FlametongueWeapon = 58790,
ElementalMastery = 16166,
Thunderstorm = 59159,
Volcano = 1320276,
WaterShield = 57960,
WindShear = 57994,
Purge = 8012,
FireNova = 61657,
MagmaTotem = 58734,
SearingTotem = 58704,
WrathTotem = 57722,
FireElemental = 2894,
CallOfElements = 66842, --[2026-10-21 修复#65: WotLK的GetSpellInfo第7位是castTime非法spellID(瞬发为0, Lua中0为真值, or兜底永不生效), 改为固定ID]
Berserking = 26297,
BloodFury = 33697,
}

--[2026-10-10 应需求: 火山固定在鼠标位置直接释放, 不再出现绿色范围圈二次确认]
local VolcanoMacro = "/cqs\\n/cast [@cursor] 火山\\n/use [@cursor,combat,group:raid] 萨隆邪铁炸弹\\n/cqs"

local ActionList = {
--[2026-10-10 Bug修复: 烈焰震击改宏按名施放([]防降级为数字id), 规避本服rank id与49233不匹配导致按了放不出]
{S.FlameShock, "macro", "/cast [] 烈焰震击", GetSpellTexture("烈焰震击")},
--[2026-11-20 移动填充: 冰霜震击瞬发, 与烈焰震击共享震击CD, 仅在移动期作为填充]
{S.FrostShock, "spell", "冰霜震击"},
{S.LavaBurst, "spell", "熔岩爆裂"},
{S.ChainLightning, "spell", "闪电链"},
{S.LightningBolt, "spell", "闪电箭"},
{S.ElementalMastery, "macro", "/cqs\\n/use 10\\n/use 13\\n/use 14\\n/cast 狂暴(种族特长)\\n/cast 血性狂怒(种族特长)\\n/cast 元素掌握\\n/cqs", GetSpellTexture("元素掌握")},
{S.Thunderstorm, "spell", "雷霆风暴"},
{S.Volcano, "macro", VolcanoMacro, GetSpellTexture("火山")},
{S.FlametongueWeapon, "spell", "火舌武器"},
{S.WaterShield, "spell", "水之护盾"},
{S.WindShear, "spell", "风剪"},
{S.Purge, "spell", "净化术"},
--[2026-11-04 清单对齐: 火元素图腾入列(S表已有定义L42, 原未入ActionList无法被推荐)]
{S.FireElemental, "spell", "火元素图腾"},
{S.CallOfElements, "spell", "元素的召唤"},
{6603, "macro", "/targetenemy [dead][noharm]\\n/startattack"},
}

local function InBurstWindow()

local BuffIDs = {
64701,
2825,
32182,
26297,
33697,
54758,
}
for _, buffId in ipairs(BuffIDs) do
if (HGD_getBuff("player", buffId, "HELPFUL") or 0) > 0 then
return true
end
end
return false
end

local function HasAllTotems(count)
if not GetTotemInfo then return false end
local totemcount = 0
for slot = 1, 4 do
local haveTotem, totemName = GetTotemInfo(slot)
if not haveTotem or not totemName or totemName == "" then

else
totemcount = totemcount + 1
end
end
return (totemcount >= count)
end

local function TargetIsCasting()
local name, _, _, _, _, _, _, notInterruptible = UnitCastingInfo("target")
if name and not notInterruptible then
return true
end
local channelName, _, _, _, _, _, notInterruptible2 = UnitChannelInfo("target")
if channelName and not notInterruptible2 then
return true
end
return false
end

local function GetManaPercent()
local mana = UnitPower("player", 0)
local maxMana = UnitPowerMax("player", 0)
if maxMana == 0 then return 100 end
return (mana / maxMana) * 100
end

local function getAOECount(range)
return Engine.getAOECount(range)
end

local function APLCallback_ElementalShaman()
local CastWindow = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
local GCD = HGD_getSpellCD(61304)
local now = GetTime()
local castingSpellName, _, _, _, endTimeMs = UnitCastingInfo("player")
if castingSpellName ~= nil then
GCD = math.max((endTimeMs/1000 - now), GCD)
end
local inCombat = UnitAffectingCombat("player")
local inBossFight = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
local flameShockRemain = math.max(0, (HGD_getDebuff("target", S.FlameShock, "HARMFUL|PLAYER") or 0) - GCD)
local flameShockCD = HGD_cdOf(S.FlameShock, GCD)
--[2026-11-20 移动填充: 冰霜震击CD(与烈焰震击共享震击CD, 取两者最大保证不空放)]
local frostShockCD = HGD_cdOf(S.FrostShock, GCD)
local lavaBurstCD = HGD_cdOf(S.LavaBurst, GCD)
local volcanoCD = HGD_cdOf(S.Volcano, GCD)
local lavaBurstCT = (select(4, GetSpellInfo("熔岩爆裂")) or 1500) / 1000
local volcanoCT = (select(4, GetSpellInfo("火山")) or 1500) / 1000
local chainLightningCD = HGD_cdOf(S.ChainLightning, GCD)
local fireElementalCD = HGD_cdOf(S.FireElemental, GCD) --[2026-11-04 清单对齐: 火元素图腾CD变量]
local waterShieldDur = (HGD_getBuff("player", S.WaterShield, "HELPFUL|PLAYER")) or 0
if castingSpellName == "闪电箭" then
inCombat = true
end

if not inCombat then

local hasEnchant, expiration = GetWeaponEnchantInfo()
if not hasEnchant or (expiration and expiration < 600000) then
return S.FlametongueWeapon
end

if waterShieldDur <= 450 then
return S.WaterShield
end

if not HasAllTotems(3) then
return S.CallOfElements
end

return S.LightningBolt
end

if not UnitExists("target") or not UnitCanAttack("player", "target") or UnitIsDeadOrGhost("target") then
return 6603
end

if config.auto_burst and inBossFight and inCombat then

--[2026-10-08 v0.2 Bug修复: 元素掌握在CD时不应被推荐, burstReady只是窗口判定]
--[2026-11-02 G阶段: 元素掌握卡CD放. 原条件lavaBurstCD<=CastWindow且flameShockRemain>15过苛(18s dot仅刷新后3s内满足)→180s仅1次; 参考模板为就绪即用(仅避开饰品/急速叠加, 木桩无此冲突)]
local emActuallyReady = (HGD_getSpellCD(S.ElementalMastery) <= CastWindow)
if emActuallyReady then
return S.ElementalMastery
end
end

--[2026-10-20 H8修复: 火山分支原用Engine.inBossFight()(需IsEncounterInProgress, 木桩无encounter恒false
-- →火山在首领木桩永不推荐), 与上行153元素掌握及全插件其余12处本地口径((encounter or resting)+首领级)
-- 冲突, 木桩可练爆发. 改用同函数本地inBossFight恢复一致; Engine.inBossFight保留G9语义供导入APL]
if config.auto_volcano and inBossFight and lavaBurstCD > volcanoCT and volcanoCD <= CastWindow and HGD_canAfford(S.Volcano) then
return S.Volcano
end

if config.auto_thunderstorm then
local manaPercent = GetManaPercent()
if manaPercent < getAdaptiveManaThreshold(60) and HGD_getSpellCD(S.Thunderstorm) <= CastWindow then
return S.Thunderstorm
end
end

if config.auto_watershield then
if waterShieldDur == 0 and not InBurstWindow() then
return S.WaterShield
end
end

if config.auto_windshear then
local casting = TargetIsCasting()
if casting and HGD_getSpellCD(S.WindShear) <= CastWindow then
return S.WindShear
end
end

--[2026-11-02 G阶段: 刷新窗口5-GCD*0.5≈4.25s过宽→180s震击13次剪裁11(dot剩余~4s被覆盖); 收紧至GCD+0.5≈2s, 对齐参考模板dot>2s才许熔岩爆裂的余量]
local flameShockRefreshWindow = GCD + 0.5
if flameShockRemain <= flameShockRefreshWindow and flameShockCD <= CastWindow and HGD_canAfford(S.FlameShock) then
return S.FlameShock
end

if lavaBurstCD <= 1 and flameShockRemain < (lavaBurstCD + lavaBurstCT) and flameShockCD <= CastWindow and HGD_canAfford(S.FlameShock) then
return S.FlameShock
end

if lavaBurstCD <= CastWindow and flameShockRemain > lavaBurstCT and HGD_canAfford(S.LavaBurst) then
return S.LavaBurst
end

--[2026-11-04 清单对齐: 火元素图腾推荐——Boss战内+CD就绪+当前无火元素在场(图腾槽1按名检测, 在场判断对齐增强APL L492-494配合GetTotemNeeds的写法), 位置熔岩爆裂后填充前]
if inBossFight and fireElementalCD <= CastWindow and HGD_canAfford(S.FireElemental) then
local _, fireTotemName = GetTotemInfo(1)
if fireTotemName ~= "火元素图腾" then
return S.FireElemental
end
end

if config.smart_chainlightning and chainLightningCD <= CastWindow and HGD_canAfford(S.ChainLightning) then
--[2026-11-04 清单对齐: 闪电链AOE分支加蓝量门——蓝%>40%(用文件已有GetManaPercent, UnitPower/UnitPowerMax计算)才许放, 防AOE泄蓝OOM]
if getAOECount(30) >= getAdaptiveAOEThreshold(2) and GetManaPercent() > 40 then
return S.ChainLightning
end
end

-- Movement handling: prioritize instant-cast abilities when moving
if Engine.isMoving() then
if flameShockCD <= CastWindow and flameShockRemain <= 3 and HGD_canAfford(S.FlameShock) then
return S.FlameShock
end
--[2026-11-20 移动填充: 移动中唯一可用的瞬发震击。原实现回退读条闪电箭, 真实客户端会因移动
-- fizzle(白耗GCD/无输出); 改为冰霜震击, 震击CD中则平砍待机, 绝不推荐读条技能]
if frostShockCD <= CastWindow and HGD_canAfford(S.FrostShock) then
return S.FrostShock
end
return 6603
end

--[2026-11-03 P1 资源兜底: 闪电箭法力不足时, 雷霆风暴回蓝(CD就绪)否则6603]
if HGD_canAfford(S.LightningBolt) then
return S.LightningBolt
end
if HGD_getSpellCD(S.Thunderstorm) <= CastWindow and GetManaPercent() < 80 and HGD_canAfford(S.Thunderstorm) then
return S.Thunderstorm
end
if waterShieldDur == 0 then
return S.WaterShield
end
return 6603
end

HuaGuDuo.APL_ElementalShaman = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback_ElementalShaman,
Name = "元素萨满",
config = config,
Specials = {},
key = "SHAMAN:ELEMENTAL",
debug = function() return "元素萨满" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.SHAMAN = HuaGuDuo.APLs.SHAMAN or {}
HuaGuDuo.APLs.SHAMAN.ELEMENTAL = HuaGuDuo.APL_ElementalShaman
return HuaGuDuo.APL_ElementalShaman
