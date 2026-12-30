--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)


HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_HolyPriest then return HuaGuDuo.APL_HolyPriest end

local Engine = HuaGuDuo.Engine
if Engine and Engine.enableHealWatch then Engine.enableHealWatch() end

local config = {
tankHealth = 40000,
ghHealthPercent = 45,
flashHealthPercent = 60,
renewHealthPercent = 80,
circleHealthPercent = 70,
gsHealthPercent = 35,
}

local hgd_env = { config = config }

local S = {
POM = 48113,
--[2026-11-03 技能标错修复: 48174/48069在客户端DBC中不存在; 恢复=48068, 联结治疗=48120]
RENEW = 48068,
--[2026-11-03 技能标错修复: 48078是神圣新星; 治疗之环=48089]
CIRCLE = 48089,
FLASH = 48071,
BINDING = 48120,
--[2026-11-03 技能标错修复: 原48073(神圣之灵)被当成治疗祷言, 治疗祷言实为48072]
PRAYER = 48072,
--[2026-11-03 技能标错修复: 原48072(治疗祷言)被当成强效治疗, 强效治疗术实为48063]
GREATER = 48063,
GS = 47788,
DISPEL = 527,
SHADOWFIEND = 34433,
INNERFIRE = 48168,
DIVINEHYMN = 64844,
FEARWARD = 6346,
}

local SKey = { POM="POM", RENEW="RENEW", CIRCLE="CIRCLE", FLASH="FLASH",
BINDING="BINDING", PRAYER="PRAYER", GREATER="GREATER", GS="GS", DISPEL="DISPEL",
SHADOWFIEND="SHADOWFIEND", INNERFIRE="INNERFIRE", DIVINEHYMN="DIVINEHYMN", FEARWARD="FEARWARD" }

local C = { tankHealth=40000, ghHealthPercent=45, flashHealthPercent=60,
renewHealthPercent=80, circleHealthPercent=70, gsHealthPercent=30,
autoGuard=true, autoDispel=false, autoShadowfiend=true, autoShadowfiendManaPercent=40,
autoInnerFire=true, autoDivineHymn=true, divineHymnHealthPercent=50, autoFearWard=false,
--[2026-11-04 治疗坦克改造: 准备阶段(Prep)配置. 无掉血目标时先补焦点恢复/愈合祷言]
enablePrepPhase=true, autoPrecastOnTank=true, prepBuffRemainThreshold=8, prepManaLimit=30 }
if hgd_env.config then
for k, v in pairs(hgd_env.config) do C[k] = v end
end
--[2026-11-04 治疗坦克改造: config与C同一张表, 面板开关写入apl.config后即时生效]
config = C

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

local function isMoving()
    return GetUnitSpeed("player") > 0
end

--[2026-10-08 v2.0 配置系统: 从SavedVariables读取血量阈值配置]
--[2026-10-21 修复: 本文件先于UI.lua加载, 加载期HuaGuDuoDB尚未由SavedVariables回填,
-- 原`local db = HuaGuDuoDB`恒捕获nil, `if db then`静默跳过, 阈值配置从未生效.
-- 改为applyThresholds函数: 加载期尝试一次, PLAYER_LOGIN时(SV已回填)再应用一次,
-- 并挂载到APL表供UI滑块改动后即时回灌]
local function applyThresholds(db)
if type(db) ~= "table" then return end
if db.healThreshold_flash then C.flashHealthPercent = db.healThreshold_flash end
if db.healThreshold_tank then C.tankHealth = db.healThreshold_tank end
end
applyThresholds(_G.HuaGuDuoDB)
do
local threshF = CreateFrame("Frame")
threshF:RegisterEvent("PLAYER_LOGIN")
threshF:SetScript("OnEvent", function(self)
self:UnregisterEvent("PLAYER_LOGIN")
applyThresholds(_G.HuaGuDuoDB)
end)
end

local function spellName(id, fallback)
return GetSpellInfo(id) or fallback
end
local spellNames = {
POM = spellName(S.POM, "愈合祷言"), RENEW = spellName(S.RENEW, "恢复"),
CIRCLE = spellName(S.CIRCLE, "治疗之环"), FLASH = spellName(S.FLASH, "快速治疗"),
BINDING = spellName(S.BINDING, "联结治疗"), PRAYER = spellName(S.PRAYER, "治疗祷言"),
--[2026-11-03 引用一致性修复: 48063客户端名为"强效治疗术", 原显示回退串"强效治疗"在索引中不存在]
GREATER = spellName(S.GREATER, "强效治疗术"), GS = spellName(S.GS, "守护之魂"),
DISPEL = "驱散魔法",
}

local units = { "player" }
for i = 1, 4 do table.insert(units, "party" .. i) end
for i = 1, 25 do table.insert(units, "raid" .. i) end

local initializedId = 8580000
local actionIds = {}
local actionList = {}
--[2026-11-05 技能自动释放开关(治疗专精): 本APL的行ID是"单位宏"合成ID(8580001起), 与真实技能ID
-- 不同域, Executor那套按真实ID的CD屏蔽匹配不到它们(也不能匹配, 否则spellReady会整体判死).
-- 这里在"取行动行"这一层按行ID过滤: 该行被关闭就返回nil, 由APL自身的次优分支接手(spellReady
-- 已同步按技能级屏蔽, 所以优先级链会自然落到下一个可用的治疗)]
local keyOfSpell = {}
local function keyOff(key)
local m = HGD_castOffMask
if not m or not key then return false end
--[actionIds[key] 对"单位宏"是多目标表, 对单行技能(暗影魔/守护之魂等)是裸行ID数字, 两种都要判]
local rows = actionIds[key]
if type(rows) == "table" then
for _, rid in pairs(rows) do
if m[rid] then return true end
end
elseif type(rows) == "number" then
if m[rows] then return true end
end
return false
end
local function action(key, unit)
if keyOff(key) then return nil end
if unit then return actionIds[key] and actionIds[key][unit] end
return actionIds[key]
end
local function addUnitMacro(key, spellId, macroSpellName, unit)
actionIds[key] = actionIds[key] or {}
local id = initializedId + (#actionList + 1)
actionIds[key][unit] = id
if spellId then keyOfSpell[spellId] = key end
local macroText = "/cast [@" .. unit .. ",help,nodead] " .. macroSpellName
table.insert(actionList, {id, "macro", macroText, GetSpellTexture(spellId)})
end
--[A8 2026-12-30 数据审计: 行 ID 必须固定顺序 —— 原实现用 pairs(S) 遍历, 不同 Lua/不同进程
--的哈希序不同, 同一专精每次加载给"哪个技能×哪个单位"分配的行 ID 会变: 重放不可确定(110/111),
--按行 ID 保存的开关也会漂移到别的行. 改为显式顺序表(与 S 的声明顺序一致), 只遍历有显示名的键.]
local SOrder = { "POM", "RENEW", "CIRCLE", "FLASH", "BINDING", "PRAYER", "GREATER", "GS", "DISPEL" }
for _, unit in ipairs(units) do
for _, key in ipairs(SOrder) do
local sid = S[key]
--[2026-11-02 修复: S含SHADOWFIEND/INNERFIRE/DIVINEHYMN/FEARWARD, 但spellNames只登记了
--随单位变体的9个技能; 原实现按pairs(S)全量遍历, 取到这些键时spellNames[key]=nil,
--addUnitMacro内字符串拼接报错(APL_HolyPriest.lua:110 attempt to concatenate nil),
--导致整个神圣牧师APL文件加载中断. 这4个技能已在下方的target/player专项宏中单独注册]
if spellNames[key] then
addUnitMacro(SKey[key], sid, spellNames[key], unit)
end
end
end
addUnitMacro(SKey.DISPEL, S.DISPEL, "驱散魔法", "target")
-- 暗影魔需要敌对目标, 不能使用通用addUnitMacro(help条件)
actionIds.SHADOWFIEND = actionIds.SHADOWFIEND or {}
do
  local id = initializedId + (#actionList + 1)
  actionIds.SHADOWFIEND["target"] = id
  table.insert(actionList, {id, "macro", "/cast [@target,harm,nodead] 暗影魔", GetSpellTexture("暗影魔")})
end
addUnitMacro(SKey.INNERFIRE, S.INNERFIRE, "心灵之火", "player", GetSpellTexture("心灵之火"))
addUnitMacro(SKey.DIVINEHYMN, S.DIVINEHYMN, "神圣赞美诗", "player", GetSpellTexture("神圣赞美诗"))
addUnitMacro(SKey.FEARWARD, S.FEARWARD, "防护恐惧结界", "player", GetSpellTexture("防护恐惧结界"))
actionIds.NOOP = initializedId + 200000
table.insert(actionList, {actionIds.NOOP, "macro", "/stopmacro", GetSpellTexture(47536)})

local function hasBuff(unit, spellId, name)
local n = GetSpellInfo(spellId) or name
if not n then return false end
return HGD_GetUnitBuff(unit, n) ~= nil
end
local function spellReady(spellId)
--[2026-11-05 技能自动释放开关: 被关闭的技能在本APL内视为不可用, 让优先级链自然跳到下一分支]
if keyOfSpell[spellId] and keyOff(keyOfSpell[spellId]) then return false end
--[2026-11-16 重编号/不同rank: APL写的是原ID, 客户端只认本角色已学ID; 直接查原ID可能拿到
-- enabled=0 → 该技能永远"不可用"(治疗系表现为某个治疗从不施放). 按名称桥解析后再查, 已知ID直通]
local rid = Engine and Engine.resolveID and Engine.resolveID(spellId)
if rid and rid ~= spellId then spellId = rid end
local start, duration, enabled = GetSpellCooldown(spellId)
if enabled == 0 then return false end
if start and start > 0 and duration and duration > 0 then
if duration <= 1.5 then return true end
return (start + duration - GetTime()) <= 0
end
return true
end
local function inRange(unit)
if unit == "player" then return not UnitIsDeadOrGhost(unit) end
if not UnitExists(unit) or not UnitIsConnected(unit) or not UnitIsFriend("player", unit) or UnitIsDeadOrGhost(unit) then
return false
end
local range = IsSpellInRange(spellNames.FLASH, unit)
if range ~= nil then return range == 1 end
return true
end
local function hpPercent(unit)
local hp = UnitHealth(unit)
local mhp = UnitHealthMax(unit)
return mhp > 0 and (hp / mhp) * 100 or 100
end

local function cdReady(name)
local s, d = GetSpellCooldown(name)
return (not d or d <= 0) or (GetTime() >= (s or 0) + d)
end

local function supportRelease()
-- 心灵之火: 保持自身增益(+法伤+护甲, 神牧核心被动)
if C.autoInnerFire and cdReady("心灵之火") then
if HGD_GetUnitBuff("player", "心灵之火") == nil then
return action(SKey.INNERFIRE, "player")
end
end

-- 暗影魔: 法力低于阈值时召唤回蓝(神牧核心回蓝手段)
if C.autoShadowfiend and cdReady("暗影魔") then
local mpMax = UnitPowerMax("player", 0)
if mpMax > 0 and (UnitPower("player", 0) / mpMax * 100) <= getAdaptiveManaThreshold(C.autoShadowfiendManaPercent) then
if UnitExists("target") and UnitCanAttack("player", "target") then
return action(SKey.SHADOWFIEND, "target")
end
end
end

-- 防护恐惧结界: 自身无buff时补(免恐)
if C.autoFearWard and cdReady("防护恐惧结界") then
if HGD_GetUnitBuff("player", "防护恐惧结界") == nil then
return action(SKey.FEARWARD, "player")
end
end

-- 守护之魂: 紧急保命CD(40%减伤+死亡时回满血), 任何友军血量低于阈值时优先释放
if C.autoGuard and cdReady("守护之魂") and spellReady(S.GS) then
for _, unit in ipairs(units) do
if UnitExists(unit) and not UnitIsDeadOrGhost(unit) and UnitIsFriend("player", unit) then
local mhp = UnitHealthMax(unit)
if mhp > 0 then
local p = UnitHealth(unit) / mhp * 100
if p <= C.gsHealthPercent then
return action(SKey.GS, unit)
end
end
end
end
end

-- 神圣赞美诗: 3人以上重伤时群体大疗(引导,需站定, 神牧最强团抬)
if C.autoDivineHymn and cdReady("神圣赞美诗") and not isMoving() then
local injured = 0
for _, unit in ipairs(units) do
if UnitExists(unit) and not UnitIsDeadOrGhost(unit) then
local p = UnitHealth(unit) / UnitHealthMax(unit) * 100
if p < C.divineHymnHealthPercent then injured = injured + 1 end
end
end
if injured >= 3 then
return action(SKey.DIVINEHYMN, "player")
end
end

if C.autoDispel and cdReady("驱散魔法") and UnitExists("target")
and UnitCanAssist("player", "target") and Engine.hasDispellableDebuff("target", {"Magic"}) then
return action(SKey.DISPEL, "target")
end
return nil
end

local function runRaid(isParty)
local sr = supportRelease()
if sr then return sr end
local raidMax = isParty and 5 or 25
local prefix = isParty and "party" or "raid"
local maxHpUnit = ""
local maxHp = 0
local list = {}
for i = 1, raidMax do
local unit = (isParty and i == 1) and "player" or (isParty and prefix .. (i-1) or prefix .. i)
if UnitExists(unit) and inRange(unit) then
local m = UnitHealthMax(unit)
if m > maxHp then maxHp = m; maxHpUnit = unit end

if not Engine.isTargetBeingHealed(UnitGUID(unit)) then
table.insert(list, unit)
end
end
end

local lowestHp = 100
local lowestUnit = ""
local lowestNoPom = 100
local lowestNoPomUnit = ""
local injuredCount = 0
local lowestTank = 100
local lowestTankUnit = ""
for _, unit in ipairs(list) do
local p = hpPercent(unit)
if p < lowestHp then lowestHp = p; lowestUnit = unit end
if not hasBuff(unit, S.POM, "愈合祷言") and p < lowestNoPom then
lowestNoPom = p; lowestNoPomUnit = unit
end
if p < C.circleHealthPercent then injuredCount = injuredCount + 1 end
local m = UnitHealthMax(unit)
if m >= C.tankHealth and p < lowestTank then lowestTank = p; lowestTankUnit = unit end
end

-- [专家级神牧优先级] 守护之魂(已在supportRelease处理) > 治疗之环(AOE) > 愈合祷言
-- > 强效治疗(坦克/重伤) > 快速治疗/联结治疗(急救) > 恢复(HOT) > 治疗祷言(AOE读条)
-- 治疗之环: 3人以上低于阈值时群体瞬发治疗(神牧核心AOE, 无CD瞬发)
if injuredCount >= getAdaptiveAOEThreshold(3) and spellReady(S.CIRCLE) then
return action(SKey.CIRCLE, "player")
end

-- 愈合祷言: 无祷言的重伤目标(智能弹跳,优先消耗CD)
if lowestNoPomUnit ~= "" and lowestNoPom < C.circleHealthPercent and spellReady(S.POM) then
return action(SKey.POM, lowestNoPomUnit)
end

-- 强效治疗: 坦克或重伤目标低于强效阈值时使用(高效单体大疗, 比快速省蓝)
if lowestTankUnit ~= "" and lowestTank < C.ghHealthPercent and spellReady(S.GREATER) and not isMoving() then
return action(SKey.GREATER, lowestTankUnit)
end
if lowestUnit ~= "" and lowestHp < C.ghHealthPercent and spellReady(S.GREATER) and not isMoving() then
return action(SKey.GREATER, lowestUnit)
end

--[2026-11-04 清单对齐: 圣光涌动免费快疗(瞬发不耗蓝), 置顶于单点快疗之前, 目标沿用最低血逻辑]
if lowestUnit ~= "" and lowestHp < C.flashHealthPercent and not keyOff(SKey.FLASH) and HGD_GetUnitBuff("player", "圣光涌动") ~= nil then
return action(SKey.FLASH, lowestUnit)
end

-- 快速治疗/联结治疗: 紧急情况(血量低于快速阈值, 移动中也可用快速)
if lowestUnit ~= "" and lowestHp < C.flashHealthPercent then
if spellReady(S.FLASH) then return action(SKey.FLASH, lowestUnit) end
if spellReady(S.BINDING) and not isMoving() then return action(SKey.BINDING, lowestUnit) end
end

-- 恢复: 无祷言且低于恢复阈值的目标上HOT(持续治疗, 移动中可用)
if lowestNoPomUnit ~= "" and lowestNoPom < C.renewHealthPercent and spellReady(S.RENEW) then
return action(SKey.RENEW, lowestNoPomUnit)
end

--[2026-11-04 清单对齐: 好运3层预读治疗祷言(读条大幅提速), 达祷言分支阈值时提前推荐, 层数取HGD_getBuff桥接第2返回值]
local _, serendipityStack = HGD_getBuff("player", "好运")
if (serendipityStack or 0) >= 3 and injuredCount >= getAdaptiveAOEThreshold(3) and spellReady(S.PRAYER) and not isMoving() then
return action(SKey.PRAYER, "player")
end

-- 治疗祷言: 3人以上受伤且治疗之环CD时的群体读条治疗
if injuredCount >= getAdaptiveAOEThreshold(3) and spellReady(S.PRAYER) and not isMoving() then
return action(SKey.PRAYER, "player")
end
return action("NOOP")
end

--[2026-11-04 治疗坦克改造: 神牧准备链. 治疗链无目标时, 对焦点补愈合祷言/恢复]
local function prepManaPercent()
local mpMax = UnitPowerMax("player", 0)
if not mpMax or mpMax <= 0 then return 100 end
return UnitPower("player", 0) / mpMax * 100
end

--[2026-11-04 治疗坦克改造: 本系动作行未含focus, 有焦点且已注册则优先焦点, 否则取最大生命队友(坦克)]
local function prepUnit(key)
local rows = actionIds[key]
if not rows then return nil end
if rows["focus"] and UnitExists("focus") and UnitIsFriend("player", "focus") and not UnitIsDeadOrGhost("focus") then
return "focus"
end
local best, bestHp = nil, 0
for _, u in ipairs(units) do
if u ~= "player" and rows[u] and UnitExists(u) and UnitIsFriend("player", u) and not UnitIsDeadOrGhost(u) then
local mhp = UnitHealthMax(u) or 0
if mhp > bestHp then bestHp = mhp; best = u end
end
end
return best
end

local function prepRelease()
if C.enablePrepPhase == false then return nil end
if C.autoPrecastOnTank == false then return nil end
if prepManaPercent() < (C.prepManaLimit or 30) then return nil end
local unit = prepUnit(SKey.RENEW)
if not unit then return nil end
if not hasBuff(unit, S.POM, "愈合祷言", true) and spellReady(S.POM) then
return action(SKey.POM, unit)
end
if not hasBuff(unit, S.RENEW, "恢复", true) and spellReady(S.RENEW) then
return action(SKey.RENEW, unit)
end
return nil
end

local function callbackHealer()
if select(2, UnitClass("player")) ~= "PRIEST" then return action("NOOP") end
local isParty = (not IsInGroup()) or (not IsInRaid())
local id = runRaid(isParty)
--[2026-11-04 治疗坦克改造: 治疗链无目标(待机)时先走准备链, 准备链也无事可做才保留NOOP兜底]
if id == action("NOOP") then
local pr = prepRelease()
if pr then return pr end
end
return id
end

-- [2026-11-02 治疗响应优化] 移除0.5s硬节流——治疗需要对坦克掉血即时反应,
-- Executor已通过GCD窗口控制求值频率, APL层只需返回当前最优技能即可。
--[A8 2026-12-30 数据审计: 同时去掉"上一拍缓存"(lastActionID): 原实现在 GCD 未进排队窗口时
--直接返回上一拍的推荐, 同一拍的结果依赖历史 → 重放不确定(110/111). 现在每拍都按当前状态重算,
--回调纯函数化, 重放可复现; 求值频率仍由 Executor 的 GCD 窗口控制, 不会每帧多算.]
local function APLCallback()
return callbackHealer()
end

HuaGuDuo.APL_HolyPriest = {
enabled = true,
ActionList = actionList,
Callback = APLCallback,
applyThresholds = applyThresholds,
Name = "神圣牧师",
config = config,
Specials = {},
}
HuaGuDuo.APL_HolyPriest.key = "PRIEST:HOLY"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PRIEST = HuaGuDuo.APLs.PRIEST or {}
HuaGuDuo.APLs.PRIEST.HOLY = HuaGuDuo.APL_HolyPriest
return HuaGuDuo.APL_HolyPriest
