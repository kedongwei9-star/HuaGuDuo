

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APLLoader then return HuaGuDuo.APLLoader end

local APLLoader = {}

HuaGuDuo.BurstDefs = {
["MAGE:FROST"] = { {"autoJingxiang","镜像"}, {"autoBinglengxuemai","冰冷血脉"}, {"autoJisulengque","急速冷却"} },
["MAGE:FIRE"] = { {"autoBurst","燃烧"} },
["MAGE:ARCANE"] = { {"autoBurst","奥术强化"} },
["WARLOCK:AFFLICTION"] = { {"autoBurst","爆发(饰品/药水)"} },
["WARLOCK:DESTRUCTION"] = { {"autoBurst","专精爆发"}, {"autoInferno","地狱火"} },
["WARLOCK:DEMONOLOGY"] = { {"autoBurst","恶魔变身"} },
["WARRIOR:FURY"] = { {"autoBurst","死亡之愿"} },
["WARRIOR:ARMS"] = { {"AutoBladestorm","剑刃风暴"} },
["WARRIOR:PROTECTION"] = { {"autoBurst","专精爆发"} },
["PALADIN:RETRIBUTION"] = { {"autoBurst","复仇之怒"} },
["PALADIN:PROTECTION"] = { {"autoBurst","专精爆发"} },
["HUNTER:BEASTMASTERY"] = { {"autoKuangyenuhuo","狂野怒火"}, {"autoFirstJisusheji","急速射击"} },
["HUNTER:MARKSMANSHIP"] = { {"autoBurst","急速射击"} },
["HUNTER:SURVIVAL"] = { {"enableAutoBurst","专精爆发"} },
["DEATHKNIGHT:FROST"] = { {"autoBurst","冰霜巨龙之怒"} },
["DEATHKNIGHT:UNHOLY"] = { {"autoBossBurst","首领爆发"} },
["ROGUE:COMBAT"] = { {"autoBurst","剑刃乱舞"} },
["ROGUE:ASSASSINATION"] = { {"autoBurst","剑刃乱舞"} },
["ROGUE:SUBTLETY"] = { {"autoBurst","暗影爆发"} },
["DRUID:BALANCE"] = { {"ForceOfNature","自然之力"}, {"Innervate","激活"}, {"Starfall","星辰坠落"} },
["DRUID:FERAL"] = { {"autoFirstBerserk","狂暴"} },
["DRUID:GUARDIAN"] = { {"autoBurst","守护爆发"} },
["DRUID:RESTORATION"] = {},
["PRIEST:SHADOW"] = { {"autoBurst","暗影爆发"}, {"auto_shadow_fiend","暗影魔"} },
["SHAMAN:ELEMENTAL"] = { {"auto_burst","元素掌握"}, {"auto_volcano","火山"} },
["SHAMAN:ENHANCEMENT"] = { {"useFeralSpirit","野性之魂"} },
["MONK:BREWMASTER"] = { {"autoBurst","酒仙爆发(壮胆酒/迷踪酒)"} },
["MONK:WINDWALKER"] = { {"autoBurst","踏风爆发(风火雷电/白虎)"} },
["MONK:MISTWEAVER"] = { {"autoBurst","织雾爆发(雷光聚神茶)"} },

["DEATHKNIGHT:BLOOD"] = {},
["PALADIN:HOLY"] = {},
["PRIEST:HOLY"] = {},
["PRIEST:DISCIPLINE"] = {},
["SHAMAN:RESTORATION"] = {},
["DRUID:RESTORATION"] = {},
}

HuaGuDuo.DecisionMap = {

autoInterrupt = { "自动打断", true },
autoKick = { "自动脚踢", true },
autoPummel = { "自动拳击", true },
auto_windshear = { "自动风剪", true },
autoThunderstorm = { "雷霆风暴", false },

SmartAOE = { "智能AOE", true },
smartSwipe = { "横扫AOE", true },
smartDecimation = { "亡者大军AOE", true },
smart_chainlightning = { "闪电链AOE", true },
autoBomb = { "工程炸弹", false },

enableSealTwisting = { "圣印舞", false },
autoMetaUtility = { "恶魔变形工具", false },
useDeathCoil = { "死亡缠绕", true },
usePestilence = { "传染", true },
autoDnD = { "死亡凋零", true },
autoExposeArmor = { "破甲", true },
autoTricksTrade = { "嫁祸", true },
autoTrap = { "陷阱", true },
autoViper = { "蝰蛇舞", true },

enableAutoViper = { "自动守护(龙鹰/蝰蛇)", true },
enablePreTrap = { "战前预铺陷阱", true },
enableAutoTrap = { "战斗自动爆炸陷阱", true },
alwaysWisdomJudgement = { "始终智慧审判", false },
auto_watershield = { "水之护盾", true },
VolcanoAtCursor = { "火山光标", false },
autoEvoke = { "唤醒", true },
summonWaterElemental = { "召唤水元素", true },
useFrostfire = { "霜火之箭", true },
autoShieldBlock = { "盾牌格挡", true },
autoHaozhu = { "豪猪诱饵", false },
useGlovesAuto = { "手套附魔", true },
}

local SPEC_MAP = {
PALADIN = {
["惩戒"] = "RETRIBUTION",
["防护"] = "PROTECTION",
["神圣"] = "HOLY",
},
WARRIOR = {
["武器"] = "ARMS",
["狂怒"] = "FURY", --[2026-10-08 v0.2 Bug修复: WotLK中文天赋页叫"狂怒"不是"狂暴"]
["狂暴"] = "FURY", --兼容简称
["防护"] = "PROTECTION",
},
HUNTER = {
["野兽控制"] = "BEASTMASTERY",
["射击"] = "MARKSMANSHIP",
["生存"] = "SURVIVAL",
},
DEATHKNIGHT = {
["鲜血"] = "BLOOD",
["冰霜"] = "FROST",
["邪恶"] = "UNHOLY",
},
SHAMAN = {
["元素"] = "ELEMENTAL",
["增强"] = "ENHANCEMENT",
["恢复"] = "RESTORATION",
},
PRIEST = {
["戒律"] = "DISCIPLINE",
["神圣"] = "HOLY",
["暗影"] = "SHADOW",
},
ROGUE = {
["刺杀"] = "ASSASSINATION",
["战斗"] = "COMBAT",
["敏锐"] = "SUBTLETY",
},
DRUID = {
["平衡"] = "BALANCE",
["野性战斗"] = "FERAL",
["野性"] = "FERAL",
["守护"] = "GUARDIAN",
["恢复"] = "RESTORATION",
},
WARLOCK = {
["痛苦"] = "AFFLICTION",
["恶魔学识"] = "DEMONOLOGY",
["毁灭"] = "DESTRUCTION",
},
MAGE = {
["奥术"] = "ARCANE",
["火焰"] = "FIRE",
["冰霜"] = "FROST",
},
MONK = {
["酒仙"] = "BREWMASTER",
["酿酒"] = "BREWMASTER",
["踏风"] = "WINDWALKER",
["织雾"] = "MISTWEAVER",
},
}

local DEFAULT_SPEC = {
PALADIN = "RETRIBUTION",
WARRIOR = "ARMS",
HUNTER = "BEASTMASTERY",
DEATHKNIGHT = "FROST",
SHAMAN = "ELEMENTAL",
PRIEST = "SHADOW",
ROGUE = "ASSASSINATION",
DRUID = "BALANCE",
WARLOCK = "DEMONOLOGY",
MAGE = "FROST",
MONK = "WINDWALKER",
}

function APLLoader.GetDefaultSpecKey()
local class = APLLoader.GetClassToken()
if class == "" or not DEFAULT_SPEC[class] then return nil end
return class .. ":" .. DEFAULT_SPEC[class]
end

function APLLoader.GetClassToken()
return UnitClassBase("player") or ""
end

local SPEC_SPELLS = {
PALADIN = {
--[2026-10-11 专精识别修复: 原特征技能(35395十字军打击/23922战士盾牌猛击/20473圣光术)
-- 全是全职业通学或错误ID, pairs遍历顺序导致奶骑/防骑被误判. 改用专精独占天赋技能]
--[熊猫人 5.5.4: 追加各专精真实特征技能ID, 与旧ID并集, 两代客户端都能认]
["惩戒"] = { 53385, 85256 },  -- 神圣风暴 / 十字军打击(惩戒)
["防护"] = { 48952, 53600, 31935 },  -- 神圣之盾 / 正义盾击 / 复仇者之盾
["神圣"] = { 53563, 82326 },  -- 圣光道标 / 圣光术(神圣)
},
WARRIOR = {
["武器"] = { 47486, 12294 },  -- 致死打击
["狂怒"] = { 23881, 23881 }, --[2026-10-08 v0.2 Bug修复: 天赋页名修正]
["狂暴"] = { 23881 },
["防护"] = { 47498, 23922 },  -- 盾牌猛击
},
HUNTER = {
["野兽控制"] = { 19574, 217200 },  -- 狂野怒火 / 杀戮命令
["射击"] = { 53209, 56641 },  -- 奇美拉射击 / 瞄准射击
["生存"] = { 60053, 53301 },  -- 爆炸射击
},
DEATHKNIGHT = {
--[2026-10-20 H1修复: 原特征49998死亡打击为DK三系通学技能, pairs随机序下冰/邪DK
-- 会被误判为鲜血. 改用鲜血专精独占天赋技能: 49028符文刃舞(51点)+55050心脏打击(鲜血树)]
["鲜血"] = { 49028, 55050, 49028 },
["冰霜"] = { 55268, 49184 },  -- 冰霜打击 / 凛风冲击
["邪恶"] = { 55271, 55090 },  -- 天灾打击
},
SHAMAN = {
--[2026-10-11 奶萨误判为元素修复: 原特征技能(60043烈焰震击/17364风怒武器)是全职业通学
-- 技能, 任何萨满都命中"元素"条目→奶萨/增强萨被误判为元素. 改用专精独占天赋技能:
-- 元素51点雷霆风暴/增强51点野性之魂/恢复激流+大地之盾]
["元素"] = { 59159, 51490, 51505 },  -- 雷霆风暴 / 熔岩爆裂(元素)
["增强"] = { 51533, 17364 },  -- 野性之魂 / 风暴打击
["恢复"] = { 61301, 49284, 61295, 974 },  -- 激流/大地之盾(恢复天赋, 含低rank兜底)
},
PRIEST = {
["戒律"] = { 53007, 47540 },  -- 忏悔 / 苦修
["神圣"] = { 47788, 596 },  -- 守护之魂 / 圣言术:宁
["暗影"] = { 48160, 34914 },  -- 心灵震爆 / 吸血鬼之触(暗影)
},
ROGUE = {
["刺杀"] = { 48666, 1329 },  -- 毁伤
["战斗"] = { 13877, 13750 },  -- 剑刃乱舞 / 冲动
["敏锐"] = { 51713, 53 },  -- 暗影之舞 / 背刺
},
DRUID = {
["平衡"] = { 53201, 78674 },  -- 星辰坠落 / 枭兽形态
["野性战斗"] = { 50334, 22568 },  -- 狂暴 / 凶猛撕咬
["野性"] = { 50334, 33876 },
["守护"] = { 5487, 1126, 16979 },  -- 熊形态 / 精灵之火(野性) / 冲锋
["恢复"] = { 18562, 33891 },  -- 迅捷治愈 / 生命之树
},
WARLOCK = {
--[2026-10-21 专精识别修复: 原特征48193非痛苦可学技能, IsSpellKnown恒false→痛苦专精识别
-- 静默降级到天赋页回退(登录早期易失败). 改用痛苦51点天赋鬼影缠身48181(Hekili注册确认),
-- 痛苦无常最高级47843作兜底]
["痛苦"] = { 48181, 47843, 30108 },  -- 鬼影缠身 / 痛苦无常
["恶魔学识"] = { 47241, 111771 },  -- 恶魔变形 / 古尔丹之手
["毁灭"] = { 59172, 50796 },  -- 混乱之箭 / 燃烧
},
MAGE = {
["奥术"] = { 42897, 44425 },  -- 奥术冲击 / 奥术弹幕
["火焰"] = { 11129, 133 },  -- 燃烧 / 炎爆术
["冰霜"] = { 44572, 44614 },  -- 深度冻结 / 寒冰箭?(霜火之箭)
},
MONK = {
["酒仙"] = { 115181, 115308 },  -- 火焰之息 / 迷踪酒
["踏风"] = { 107428, 116740 },  -- 旭日东升踢 / 虎眼酒
["织雾"] = { 115151, 115294 },  -- 复苏之雾 / 法力茶
},
}

local MAGE_SPEC_ORDER = { "冰霜", "火焰", "奥术" }

local SPEC_IDX_ORDER = {
PALADIN = { "神圣", "防护", "惩戒" },
WARRIOR = { "武器", "狂怒", "防护" }, --[2026-10-08 v0.2 Bug修复: 狂怒不是狂暴]
HUNTER = { "野兽控制", "射击", "生存" },
DEATHKNIGHT = { "鲜血", "冰霜", "邪恶" },
SHAMAN = { "元素", "增强", "恢复" },
PRIEST = { "戒律", "神圣", "暗影" },
ROGUE = { "刺杀", "战斗", "敏锐" },
DRUID = { "平衡", "野性", "守护", "恢复" },
WARLOCK = { "痛苦", "恶魔学识", "毁灭" },
MAGE = { "奥术", "火焰", "冰霜" },
MONK = { "酒仙", "踏风", "织雾" },
}

function APLLoader.GetSpecNameByGroup(group)
local class = APLLoader.GetClassToken()

--[2026-10-19 质检修复G4: 移除MAGE无条件返回当前专精的特殊分支, 与DRUID/PALADIN统一走通用group判断]
if class == "DRUID" then

local activeG = APLLoader.GetActiveGroup()
if group == nil or group == activeG then
local dn = APLLoader.GetSpecName()
if dn then return dn end
end
end

if class == "PALADIN" then
local activeG = APLLoader.GetActiveGroup()
if group == nil or group == activeG then
local dn = APLLoader.GetSpecName()
if dn then return dn end
end
end
local map = SPEC_MAP[class]

if GetNumTalentTabs and GetTalentTabInfo then
local okn, n = pcall(GetNumTalentTabs, false, false, group)
local numTabs = okn and n or 0
if numTabs and numTabs > 0 then
local bestName, bestPts = nil, -1
for tab = 1, numTabs do
local ok, specId, name, desc, icon, pts = pcall(GetTalentTabInfo, tab, false, false, group)
if ok and name then
local p = tonumber(pts) or 0
--[2026-10-20 M1修复: bestPts初值-1时, 全0天赋(未点天赋/洗点后)第1个天赋页p=0>-1被误判为当前专精.
-- 要求至少1点已投入才采纳, 全0则落入下游特征技能识别]
if p > bestPts and p > 0 then bestPts = p; bestName = tostring(name) end
end
end
if bestName then
if map and map[bestName] then return bestName end
local clean = bestName:gsub("%s+", "")
if map and map[clean] then return clean end
for k in pairs(map or {}) do
if bestName:find(k, 1, true) or k:find(bestName, 1, true) then return k end
end
end
end
end

if C_SpecializationInfo and C_SpecializationInfo.GetSpecialization then
local ok, specIdx = pcall(C_SpecializationInfo.GetSpecialization, false, false, group)
if ok and specIdx and type(specIdx) == "number" then
local order = SPEC_IDX_ORDER[class]
if order and order[specIdx] then return order[specIdx] end
local on, name = pcall(C_SpecializationInfo.GetSpecializationInfo, specIdx)
if on and name and type(name) == "string" then
name = name:gsub("%s+", "")
if name ~= "" then
if map and map[name] then return name end
for k in pairs(map or {}) do
if name:find(k, 1, true) or k:find(name, 1, true) then return k end
end
end
end
end
end
return nil
end

--[熊猫人 5.5.4 专精识别: GetSpecialization/GetSpecInfo 返回权威 specID, 一次即可定专精,
-- 比靠天赋页点数/特征技能稳; 时光服无此 API 时返回 nil, 自动走下方旧路径]
function APLLoader.GetSpecKeyByAPI()
local E = HuaGuDuo.Expansion
if not E or not E.GetSpecIndex then return nil end
local idx = E.GetSpecIndex()
if not idx then return nil end
local specID = E.GetSpecInfo and E.GetSpecInfo(idx)
if not specID then return nil end
local key = E.GetSpecKeyByID(specID)
if not key then return nil end
local cls, tok = key:match("^(.-):(.*)$")
if cls and tok and HuaGuDuo.APLs and HuaGuDuo.APLs[cls] and HuaGuDuo.APLs[cls][tok] then
return key
end
return nil
end

function APLLoader.GetSpecKeyForGroup(group)
local class = APLLoader.GetClassToken()
local active = APLLoader.GetActiveGroup()
if group == nil or group == active then
local apiKey = APLLoader.GetSpecKeyByAPI()
if apiKey then return apiKey end
end
local specName = APLLoader.GetSpecNameByGroup(group)
if class == "" or not specName then return nil end
local map = SPEC_MAP[class]
local token = map and map[specName]
if not token then return nil end
return class .. ":" .. token
end

function APLLoader.GetActiveGroup()
if C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup then
local ok, g = pcall(C_SpecializationInfo.GetActiveSpecGroup)
if ok and g and g >= 1 then return g end
end
if GetActiveTalentGroup then
local ok, g = pcall(GetActiveTalentGroup)
if ok and g and g >= 1 then return g end
end
return 1
end

--[2026-11-01 BDPVE校准: 天赋页点数(指纹二级权重)——按页名与专精名互相包含匹配,
-- 与GetSpecNameByGroup口径一致; API未就绪/无点数时返回0, 不影响主判定]
local function specTalentPoints(specName, group)
if not (GetNumTalentTabs and GetTalentTabInfo) then return 0 end
local okn, n = pcall(GetNumTalentTabs, false, false, group)
local numTabs = okn and tonumber(n) or 0
if numTabs <= 0 then return 0 end
for tab = 1, numTabs do
--[2026-11-01 修复惩戒骑被误判奶骑: 原实现扫描该页所有字符串、取第一个与专精名互相包含的值,
-- 会命中天赋页【描述文本】(惩戒页描述含"神圣"二字) → 惩戒的56点被记到神圣名下,
-- 两者同分后按顺序取神圣 → 挂载奶骑循环, 输出专精表现为"一直待机".
-- 现只认页名这一个返回值(与GetSpecNameByGroup的name口径一致), 点数取其后第3位]
local ok, _sid, name, _desc, _icon, pts = pcall(GetTalentTabInfo, tab, false, false, group)
if ok and type(name) == "string" then
local cn = name:gsub("%s+", "")
if cn ~= "" and (cn:find(specName, 1, true) or specName:find(cn, 1, true)) then
return tonumber(pts) or 0
end
end
end
return 0
end

function APLLoader.GetSpecName()

local class = APLLoader.GetClassToken()
local spells = SPEC_SPELLS[class]
if spells and IsSpellKnown then
--[2026-10-21 别名表接入: 特征技能改走Engine名称桥判定——泰坦重编号或只学低rank时
-- 裸IsSpellKnown会判"未学会"导致专精识别降级; 模块未就绪时回退原生API]
local E = HuaGuDuo and HuaGuDuo.Engine
local function known(spellID)
if E and E.isKnownSpell then return E.isKnownSpell(spellID) end
return IsSpellKnown(spellID)
end

--[2026-11-01 BDPVE校准: 专精识别改为"天赋点数+特征技能"指纹加权(对标BDPVE 20_Registry).
-- 原实现对非法/骑/德职业用 pairs 遍历特征表, 命中即返回: 混合天赋/多特征技能同时可学时
-- 结果取决于哈希遍历顺序, 同一角色可能在不同登录/不同Lua状态下识别成不同专精.
-- 现改为: 以天赋页点数为主权重(切专精瞬间即可判定, 不依赖技能书别名索引是否已刷新),
-- 点数全为0(登录早期/未点天赋)时退化为命中特征技能数; 同分按固定专精顺序,
-- 结果确定; 并按指纹(点数+命中数)缓存, 指纹不变时复用上次结论]
local order = SPEC_IDX_ORDER[class] or {}
if class == "MAGE" then order = MAGE_SPEC_ORDER end
if #order == 0 then return nil end

local group = APLLoader.GetActiveGroup()
local fpParts = { class }
local scores = {}
for _, specName in ipairs(order) do
local ids = spells[specName] or {}
local hit = 0
for _, id in ipairs(ids) do
if known(id) then hit = hit + 1 end
end
local pts = specTalentPoints(specName, group)
scores[specName] = { hit = hit, pts = pts }
fpParts[#fpParts + 1] = specName .. "=" .. hit .. ":" .. pts
end
local fp = table.concat(fpParts, "|")
if APLLoader._specFp and APLLoader._specFp.fp == fp then
return APLLoader._specFp.name
end

local maxPts = 0
for _, specName in ipairs(order) do
local pts = scores[specName].pts
if pts > maxPts then maxPts = pts end
end

local bestName = nil
if maxPts > 0 then
--天赋点数可用: 点数最高者胜, 同点数再用特征技能命中数决胜
local bestHit = -1
for _, specName in ipairs(order) do
local s = scores[specName]
if s.pts == maxPts and s.hit > bestHit then
bestName, bestHit = specName, s.hit
end
end
else
--点数不可用(API未就绪/无点天赋): 退回特征技能命中数
local bestHit = 0
for _, specName in ipairs(order) do
local s = scores[specName]
if s.hit > bestHit then bestName, bestHit = specName, s.hit end
end
end

APLLoader._specFp = { fp = fp, name = bestName }
return bestName
end
return nil
end

function APLLoader.GetSpecKey()
local apiKey = APLLoader.GetSpecKeyByAPI()
if apiKey then return apiKey end
local class = APLLoader.GetClassToken()
local specName = APLLoader.GetSpecName()
--[2026-10-20 导入修复: 特征技能识别失败(专精独占天赋技能未解锁——如惩戒51点神圣风暴/奶骑51点圣光道标,
-- 或登录早期API未就绪)时, currentSpecKey第二级直接返回nil→导入报"未识别当前专精".
-- 回退到GetSpecNameByGroup的天赋页+C_SpecializationInfo识别, 与Select/GetSpecKeyForGroup三级回退口径统一]
if not specName then specName = APLLoader.GetSpecNameByGroup(nil) end
if class == "" or not specName then return nil end
local map = SPEC_MAP[class]
local token = map and map[specName]
if not token then return nil end
return class .. ":" .. token
end

function APLLoader.Select()
local class = APLLoader.GetClassToken()

--[熊猫人 5.5.4: 优先走 GetSpecialization 权威 specID]
local apiKey = APLLoader.GetSpecKeyByAPI()
if apiKey then
local cls, tok = apiKey:match("^(.-):(.*)$")
if cls and tok and HuaGuDuo.APLs and HuaGuDuo.APLs[cls] and HuaGuDuo.APLs[cls][tok] then
HuaGuDuo.APL = HuaGuDuo.APLs[cls][tok]
return HuaGuDuo.APL, tok
end
end

local specName = APLLoader.GetSpecNameByGroup(APLLoader.GetActiveGroup())
if not specName then specName = APLLoader.GetSpecName() end
if class == "" then return nil, nil end
local map = SPEC_MAP[class]
local token = map and map[specName]

if token and HuaGuDuo.APLs and HuaGuDuo.APLs[class] and HuaGuDuo.APLs[class][token] then
HuaGuDuo.APL = HuaGuDuo.APLs[class][token]
return HuaGuDuo.APL, token
end

return nil, nil
end

function APLLoader.Check()
if InCombatLockdown() then return end

if HuaGuDuo._skipCheckUntil and GetTime() < HuaGuDuo._skipCheckUntil then return end

local key = APLLoader.GetSpecKeyForGroup(APLLoader.GetActiveGroup())
if not key then key = APLLoader.GetSpecKey() end

if not key then return end
local class, token = key:match("^(.-):(.*)$")
local apl = class and token and HuaGuDuo.APLs and HuaGuDuo.APLs[class]
and HuaGuDuo.APLs[class][token] or nil
if not apl then return end
local curKey = HuaGuDuo.APL and HuaGuDuo.APL.key
if HuaGuDuo.APL == apl or curKey == key then return end
if HuaGuDuo.Executor and HuaGuDuo.Executor.setAPL then
--[2026-10-19 质检修复G5: setAPL返回false(战斗中/无效APL)时不再同步UI, 避免UI状态与Executor实际APL不一致]
local ok = HuaGuDuo.Executor.setAPL(apl)
if not ok then return end
end

if apl and HuaGuDuo.UI and HuaGuDuo.UI.syncBurst then
HuaGuDuo.UI.syncBurst()
if HuaGuDuo.UI.rebuildBurst then HuaGuDuo.UI.rebuildBurst() end
if HuaGuDuo.UI.syncHeal then HuaGuDuo.UI.syncHeal() end
if HuaGuDuo.UI.rebuildHeal then HuaGuDuo.UI.rebuildHeal() end
end
end

function APLLoader.Debug()
print("花咕朵[识别诊断]")
print(" 职业(UnitClassBase)=" .. tostring(UnitClassBase("player")))
print(" C_SpecializationInfo.GetSpecialization=" .. tostring(C_SpecializationInfo and C_SpecializationInfo.GetSpecialization and "存在" or "无"))
print(" GetSpecialization=" .. tostring(GetSpecialization and "存在" or "无"))
if GetSpecialization then
local idx = GetSpecialization()
print(" GetSpecialization()=" .. tostring(idx))
for i = 1, 3 do
local ok, n = pcall(GetSpecializationInfo, i)
print(" spec[" .. i .. "]=" .. tostring(ok and n or "ERR:" .. tostring(n)))
end
end
if C_SpecializationInfo and C_SpecializationInfo.GetSpecialization then
local idx = C_SpecializationInfo.GetSpecialization()
print(" C.GetSpecialization()=" .. tostring(idx))
if idx then local _, n = C_SpecializationInfo.GetSpecializationInfo(idx); print(" C.spec["..idx.."]=" .. tostring(n)) end
end
print(" 天赋树检测:")
local total, bestPts, bestName = 0, -1, nil
if C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup then
local group = C_SpecializationInfo.GetActiveSpecGroup()
print(" ActiveSpecGroup=" .. tostring(group))
local numTabs = 3
if GetNumTalentTabs then local okn, n = pcall(GetNumTalentTabs, false, false, group); if okn and n then numTabs = n end end
for tab = 1, numTabs do

local ok, specId, name, desc, icon, pts = pcall(GetTalentTabInfo, tab, false, false, group)
if ok and name then
local ptsN = tonumber(pts) or 0
total = total + ptsN
if ptsN > bestPts then bestPts = ptsN; bestName = name end
end
end
print(" 天赋树总分=" .. tostring(total) .. " 最高=" .. tostring(bestPts) .. " (" .. tostring(bestName or "?") .. ")")
end
print(" GetSpecName=" .. tostring(APLLoader.GetSpecName()))
print(" GetSpecKey=" .. tostring(APLLoader.GetSpecKey()))
print(" 循环挂载=" .. (HuaGuDuo.APL and "已挂载" or "未挂载"))
end

--[2026-10-21 登录时序加固(移植自跟随版): 加载期Select全程pcall——登录早期专精识别API
-- (IsSpellKnown/天赋页)未就绪时若抛错, 会中断本文件加载导致HuaGuDuo.APLLoader不存在,
-- UI周期Check静默空转、整插件只能/reload恢复; pcall兜底后即使本次失败,
-- 登录后由UI.lua的2秒周期APLLoader.Check自愈重选]
pcall(APLLoader.Select)

--[2026-10-21 修复#23: 登录首个专精由Select直接挂HuaGuDuo.APL(不经Executor.setAPL),
-- 其Manager CLEU裁剪永远不会执行——Check()对当前专精幂等早返, 导致全部专精Manager的
-- 战斗日志监听从登录起常驻。登录后对初始APL补调一次裁剪; 仅注册/注销事件,
-- 不触碰施法链路, 与setAPL内同一函数, 重复调用幂等; APL为nil时由后续2s Check自愈.
-- 同理setAPL内的存档回灌(applyStoredConfig)也不执行, 登录后一并补调——
-- 此时SavedVariables已由VARIABLES_LOADED(先于PLAYER_LOGIN)回填, db持久值可用]
local initPruneF = CreateFrame("Frame")
initPruneF:RegisterEvent("PLAYER_LOGIN")
initPruneF:SetScript("OnEvent", function()
local E = HuaGuDuo.Executor
if E and E.applyManagerEvents and HuaGuDuo.APL then
E.applyManagerEvents(HuaGuDuo.APL)
end
if E and E.applyStoredConfig and HuaGuDuo.APL then
E.applyStoredConfig(HuaGuDuo.APL)
end
end)

HuaGuDuo.SpecGroups = HuaGuDuo.SpecGroups or {}
function APLLoader.PreloadSpecGroups()
HuaGuDuo.SpecGroups = HuaGuDuo.SpecGroups or {}
local num = 1
if GetNumSpecGroups then
local okn, n = pcall(GetNumSpecGroups, false)
if okn and n and n > 1 then num = n end
end
for g = 1, num do
local key = APLLoader.GetSpecKeyForGroup(g)
if key then
local cls, tok = key:match("^(.-):(.*)$")
local apl = cls and tok and HuaGuDuo.APLs and HuaGuDuo.APLs[cls] and HuaGuDuo.APLs[cls][tok] or nil
HuaGuDuo.SpecGroups[g] = { key = key, apl = apl }
end
end
end

local sgF = CreateFrame("Frame")
--[2026-11-02 熊猫人移植: 现代客户端的专精切换事件是 PLAYER_SPECIALIZATION_CHANGED,
-- 旧的 ACTIVE_TALENT_GROUP_CHANGED 可能不存在。两个都按存在性检测注册]
pcall(sgF.RegisterEvent, sgF, "ACTIVE_TALENT_GROUP_CHANGED")
pcall(sgF.RegisterEvent, sgF, "PLAYER_SPECIALIZATION_CHANGED")
sgF:SetScript("OnEvent", function(self, ev, unit)

if unit and unit ~= "player" then return end
HuaGuDuo._skipCheckUntil = GetTime() + 3
local group = APLLoader.GetActiveGroup()

local key = APLLoader.GetSpecKey()
local rec
if key then
local cls, tok = key:match("^(.-):(.*)$")
local apl = cls and tok and HuaGuDuo.APLs and HuaGuDuo.APLs[cls] and HuaGuDuo.APLs[cls][tok] or nil
rec = { key = key, apl = apl }
if HuaGuDuo.SpecGroups then HuaGuDuo.SpecGroups[group] = rec end
else
rec = HuaGuDuo.SpecGroups and HuaGuDuo.SpecGroups[group]
end
if rec and rec.apl then
local switched = false
if HuaGuDuo.Executor and HuaGuDuo.Executor.setAPL then
switched = HuaGuDuo.Executor.setAPL(rec.apl) == true

if switched and HuaGuDuo.Executor.forceRecommend then HuaGuDuo.Executor.forceRecommend(true) end
end

if switched and HuaGuDuo.UI and HuaGuDuo.UI.syncBurst then
HuaGuDuo.UI.syncBurst()
if HuaGuDuo.UI.rebuildBurst then HuaGuDuo.UI.rebuildBurst() end
if HuaGuDuo.UI.syncHeal then HuaGuDuo.UI.syncHeal() end
if HuaGuDuo.UI.rebuildHeal then HuaGuDuo.UI.rebuildHeal() end
end
end
end)

local rtF = CreateFrame("Frame")
rtF:RegisterEvent("PLAYER_LOGIN")
rtF:SetScript("OnEvent", function(self, ev)
self:UnregisterEvent(ev)
--[2026-10-21 登录时序加固(移植自跟随版): PLAYER_LOGIN重选同样pcall兜底,
-- 防登录早期天赋/法术数据未就绪时PreloadSpecGroups/Select抛错丢失重选机会]
pcall(function()
APLLoader.PreloadSpecGroups()
if not HuaGuDuo.APL then
local a, t = APLLoader.Select()

end
end)
end)

HuaGuDuo.APLLoader = APLLoader
return APLLoader
