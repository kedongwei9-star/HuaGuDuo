

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APLLoader then return HuaGuDuo.APLLoader end

--[M1 兼容层: 职业token/专精/天赋页的跨端取数统一走 Core/Compat;
-- 本文件的"特征技能指纹 + 天赋点数 + 中文专精名映射"仍属业务逻辑, 不下沉]
local Compat = HuaGuDuo.Compat
if not Compat then return end

local APLLoader = {}

--[[ M3 按 flavor 裁剪(方案 §8.3)
  APL 数据文件在文件头 setfenv 到 HuaGuDuo.APLEnv.<SET>, 文件尾注册进各自 flavor 的池
  (HuaGuDuo.APLPool.<SET>); 本装载器只把当前端的池挂到 HuaGuDuo.APLs,
  其它端的数据完全不进入业务分支。

  为什么按池而不是按文件: 四端 APL 数据实测互不相同(同一专精四份文件哈希全不同,
  见 docs/design/m3-apl-unification.md §2), 强行合并会改变各端推荐序列;
  统一的是"装载器 + 运行环境 + 注册契约", 数据按端分池保存。

  未识别的 flavor 兜底: 用泰坦池(本插件主线口径), 并在 _culled 里记一条, 便于 /hgd diag 定位。
]]
local POOL_NAMES = { TITAN = true, MOP = true, TBC = true, VANILLA = true }

--[版本隔离 A03(P1): 未识别客户端(Flavor 缺失/不认识)回落到泰坦池时必须留痕, 否则表现为
-- "插件能跑但循环不像本端". 只打一条: PoolName 被 MountPool/Check/诊断反复调用, 每次都打会刷屏.
-- /hgd diag 会以红色高亮同一条结论并给出补映射的位置.]
local unknownFlavorLogged = false
function APLLoader.PoolName()
	local f = Compat and Compat.Flavor or nil
	if f and POOL_NAMES[f] then return f end
	if not unknownFlavorLogged then
		unknownFlavorLogged = true
		APLLoader._unknownFlavor = f or "UNKNOWN"
		print("|cffff5555[HuaGuDuo] 未识别客户端(Flavor=" .. tostring(f)
			.. "): 循环按泰坦池兜底加载. 请执行 /hgd diag 核对, 并在 Core/Compat.lua 的"
			.. " PROJECT_FLAVOR / flavorFromInterface 补映射|r")
	end
	return "TITAN"
end

--[供 /hgd diag 与离线用例判定"是否发生过未识别回落"(nil=识别正常)]
function APLLoader.UnknownFlavor()
	return APLLoader._unknownFlavor
end

-- 各端真实存在的职业/专精(方案 §8.3): 不存在的直接跳过, 不报错、不猜
-- 只列"客户端有这个专精"的能力矩阵, 与"仓库里有没有写 APL 文件"无关
local SPEC_AVAIL = {
	TITAN = {
		WARRIOR = { ARMS = true, FURY = true, PROTECTION = true },
		PALADIN = { HOLY = true, PROTECTION = true, RETRIBUTION = true },
		HUNTER = { BEASTMASTERY = true, MARKSMANSHIP = true, SURVIVAL = true },
		ROGUE = { ASSASSINATION = true, COMBAT = true, SUBTLETY = true },
		PRIEST = { DISCIPLINE = true, HOLY = true, SHADOW = true },
		DEATHKNIGHT = { BLOOD = true, FROST = true, UNHOLY = true },
		SHAMAN = { ELEMENTAL = true, ENHANCEMENT = true, RESTORATION = true },
		MAGE = { ARCANE = true, FIRE = true, FROST = true },
		WARLOCK = { AFFLICTION = true, DEMONOLOGY = true, DESTRUCTION = true },
		DRUID = { BALANCE = true, FERAL = true, RESTORATION = true },
	},
	TBC = {
		WARRIOR = { ARMS = true, FURY = true, PROTECTION = true },
		PALADIN = { HOLY = true, PROTECTION = true, RETRIBUTION = true },
		HUNTER = { BEASTMASTERY = true, MARKSMANSHIP = true, SURVIVAL = true },
		ROGUE = { ASSASSINATION = true, COMBAT = true, SUBTLETY = true },
		PRIEST = { DISCIPLINE = true, HOLY = true, SHADOW = true },
		SHAMAN = { ELEMENTAL = true, ENHANCEMENT = true, RESTORATION = true },
		MAGE = { ARCANE = true, FIRE = true, FROST = true },
		WARLOCK = { AFFLICTION = true, DEMONOLOGY = true, DESTRUCTION = true },
		DRUID = { BALANCE = true, FERAL = true, RESTORATION = true },
	},
	VANILLA = {
		WARRIOR = { ARMS = true, FURY = true, PROTECTION = true },
		PALADIN = { HOLY = true, PROTECTION = true, RETRIBUTION = true },
		HUNTER = { BEASTMASTERY = true, MARKSMANSHIP = true, SURVIVAL = true },
		ROGUE = { ASSASSINATION = true, COMBAT = true, SUBTLETY = true },
		PRIEST = { DISCIPLINE = true, HOLY = true, SHADOW = true },
		SHAMAN = { ELEMENTAL = true, ENHANCEMENT = true, RESTORATION = true },
		MAGE = { ARCANE = true, FIRE = true, FROST = true },
		WARLOCK = { AFFLICTION = true, DEMONOLOGY = true, DESTRUCTION = true },
		DRUID = { BALANCE = true, FERAL = true, RESTORATION = true },
	},
	MOP = {
		WARRIOR = { ARMS = true, FURY = true, PROTECTION = true },
		PALADIN = { HOLY = true, PROTECTION = true, RETRIBUTION = true },
		HUNTER = { BEASTMASTERY = true, MARKSMANSHIP = true, SURVIVAL = true },
		ROGUE = { ASSASSINATION = true, COMBAT = true, SUBTLETY = true },
		PRIEST = { DISCIPLINE = true, HOLY = true, SHADOW = true },
		DEATHKNIGHT = { BLOOD = true, FROST = true, UNHOLY = true },
		SHAMAN = { ELEMENTAL = true, ENHANCEMENT = true, RESTORATION = true },
		MAGE = { ARCANE = true, FIRE = true, FROST = true },
		WARLOCK = { AFFLICTION = true, DEMONOLOGY = true, DESTRUCTION = true },
		DRUID = { BALANCE = true, FERAL = true, GUARDIAN = true, RESTORATION = true },
		MONK = { BREWMASTER = true, MISTWEAVER = true, WINDWALKER = true },
	},
}
APLLoader.SpecAvail = SPEC_AVAIL

-- 就地裁剪: 返回被裁掉的 "CLASS:SPEC" 列表(便于 /hgd diag 与离线对拍核对)
function APLLoader.CullForFlavor(pool, setName)
	local dropped = {}
	if type(pool) ~= "table" then return dropped end
	local avail = SPEC_AVAIL[setName]
	for class, bySpec in pairs(pool) do
		local ok = avail and avail[class]
		if not ok then
			dropped[#dropped + 1] = class .. ":*"
			pool[class] = nil
		else
			for token in pairs(bySpec) do
				if not ok[token] then
					dropped[#dropped + 1] = class .. ":" .. tostring(token)
					bySpec[token] = nil
				end
			end
		end
	end
	table.sort(dropped)
	return dropped
end

function APLLoader.MountPool()
	local pools = HuaGuDuo.APLPool
	if type(pools) ~= "table" then
		-- 老版本/未加载 Core/APLEnv.lua: 保持既有 HuaGuDuo.APLs 行为
		HuaGuDuo.APLs = HuaGuDuo.APLs or {}
		APLLoader._poolName = "LEGACY"
		APLLoader._culled = {}
		return HuaGuDuo.APLs
	end
	local name = APLLoader.PoolName()
	local pool = pools[name]
	if type(pool) ~= "table" then
		pool = pools.TITAN or {}
		name = "TITAN"
	end
	APLLoader._poolName = name
	APLLoader._culled = APLLoader.CullForFlavor(pool, name)
	HuaGuDuo.APLs = pool
	return pool
end

APLLoader.MountPool()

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
["PRIEST:SHADOW"] = { {"autoBurst","暗影爆发"}, {"auto_shadow_fiend","暗影魔"} },
["SHAMAN:ELEMENTAL"] = { {"auto_burst","元素掌握"}, {"auto_volcano","火山"} },
["SHAMAN:ENHANCEMENT"] = { {"useFeralSpirit","野性之魂"} },
--[M3: 熊猫人专有专精(守护德/武僧三系) — 只有 MOP 池里有数据, 其它端由 CullForFlavor 跳过]
["DRUID:GUARDIAN"] = { {"autoBurst","守护爆发"} },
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
--[2026-11-24 法师决策字段本地化: 原动态开关直接显示英文 key, 补中文映射.]
autoBinglengxuemai = { "冰冷血脉", true },
autoFirstBurst = { "首轮爆发", true },
autoJingxiang = { "镜像", true },
autoJisulengque = { "急速冷却", true },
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
--[2026-11-24 文案本地化: 惩戒 enableDivinePrayer 原显示英文 key, 补中文映射; 对应引导技能"祈求圣光".]
enableDivinePrayer = { "祈求圣光", true },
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
--[M3: 熊猫人武僧(酒仙/踏风/织雾); 其它端由 SPEC_AVAIL 裁掉, 不会被识别到]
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
return Compat.ClassToken() or ""
end

local SPEC_SPELLS = {
PALADIN = {
--[2026-10-11 专精识别修复: 原特征技能(35395十字军打击/23922战士盾牌猛击/20473圣光术)
-- 全是全职业通学或错误ID, pairs遍历顺序导致奶骑/防骑被误判. 改用专精独占天赋技能]
["惩戒"] = { 53385 },  -- 神圣风暴(惩戒51点天赋)
["防护"] = { 48952 },  -- 神圣之盾(防护天赋)
["神圣"] = { 53563 },  -- 圣光道标(神圣51点天赋)
},
WARRIOR = {
["武器"] = { 47486 },
["狂怒"] = { 23881 }, --[2026-10-08 v0.2 Bug修复: 天赋页名修正]
["狂暴"] = { 23881 },
["防护"] = { 47498 },
},
HUNTER = {
["野兽控制"] = { 19574 },
["射击"] = { 53209 },
["生存"] = { 60053 },
},
DEATHKNIGHT = {
--[2026-10-20 H1修复: 原特征49998死亡打击为DK三系通学技能, pairs随机序下冰/邪DK
-- 会被误判为鲜血. 改用鲜血专精独占天赋技能: 49028符文刃舞(51点)+55050心脏打击(鲜血树)]
["鲜血"] = { 49028, 55050 },
["冰霜"] = { 55268 },
["邪恶"] = { 55271 },
},
SHAMAN = {
--[2026-10-11 奶萨误判为元素修复: 原特征技能(60043烈焰震击/17364风怒武器)是全职业通学
-- 技能, 任何萨满都命中"元素"条目→奶萨/增强萨被误判为元素. 改用专精独占天赋技能:
-- 元素51点雷霆风暴/增强51点野性之魂/恢复激流+大地之盾]
["元素"] = { 59159, 51490 },  -- 雷霆风暴(元素51点天赋, 含低rank兜底)
["增强"] = { 51533 },  -- 野性之魂(增强51点天赋)
["恢复"] = { 61301, 49284, 61295, 974 },  -- 激流/大地之盾(恢复天赋, 含低rank兜底)
},
PRIEST = {
["戒律"] = { 53007 },
["神圣"] = { 47788 },
["暗影"] = { 48160 },
},
ROGUE = {
["刺杀"] = { 48666 },
["战斗"] = { 13877 },
["敏锐"] = { 51713 },
},
DRUID = {
["平衡"] = { 53201 },
--[M3: 熊猫人把野性战斗拆成"野性/守护"两条; 与旧名并存, 两代客户端都能认]
["野性战斗"] = { 50334, 22568 },
["野性"] = { 50334, 33876 },
["守护"] = { 5487, 1126, 16979 },
["恢复"] = { 18562, 33891 },
},
--[M3: 熊猫人武僧三系特征技能(酒仙 火焰之息/迷踪酒; 踏风 旭日东升踢/虎眼酒;
-- 织雾 复苏之雾/法力茶)]
MONK = {
["酒仙"] = { 115181, 115308 },
["踏风"] = { 107428, 116740 },
["织雾"] = { 115151, 115294 },
},
WARLOCK = {
--[2026-10-21 专精识别修复: 原特征48193非痛苦可学技能, IsSpellKnown恒false→痛苦专精识别
-- 静默降级到天赋页回退(登录早期易失败). 改用痛苦51点天赋鬼影缠身48181(实测注册确认),
-- 痛苦无常最高级47843作兜底]
["痛苦"] = { 48181, 47843 },
["恶魔学识"] = { 47241 },
["毁灭"] = { 59172 },
},
MAGE = {
["奥术"] = { 42897 },
["火焰"] = { 11129 },
["冰霜"] = { 44572 },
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
DRUID = { "平衡", "野性战斗", "恢复" },
WARLOCK = { "痛苦", "恶魔学识", "毁灭" },
MAGE = { "奥术", "火焰", "冰霜" },
MONK = { "酒仙", "踏风", "织雾" },
}

--[M3: 专精索引→中文名的顺序按端不同(熊猫人德鲁伊是 平衡/野性/守护/恢复 四系)。
-- 只在本表覆盖差异, 其它职业沿用上面同一份顺序]
local SPEC_IDX_ORDER_BY_POOL = {
MOP = {
DRUID = { "平衡", "野性", "守护", "恢复" },
},
}

local function specIdxOrder(class)
local byPool = SPEC_IDX_ORDER_BY_POOL[APLLoader.PoolName()]
local order = byPool and byPool[class]
return order or SPEC_IDX_ORDER[class]
end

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

--[M1: 天赋页取数交给 Compat.Talent*; 无天赋页接口的客户端返回 0 页, 由下方专精系统分支接手]
local numTabs = Compat.TalentNumTabs(group)
if numTabs > 0 then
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

--[M1: 专精系统取数(旧 C_SpecializationInfo / 新全局 / 缺 API 返回 nil)交给 Compat.Spec*]
local specIdx = Compat.SpecIndex(group)
if specIdx then
local order = specIdxOrder(class)
if order and order[specIdx] then return order[specIdx] end
local _, name = Compat.SpecInfo(specIdx)
if name and type(name) == "string" then
name = name:gsub("%s+", "")
if name ~= "" then
if map and map[name] then return name end
for k in pairs(map or {}) do
if name:find(k, 1, true) or k:find(name, 1, true) then return k end
end
end
end
end
return nil
end

function APLLoader.GetSpecKeyForGroup(group)
local class = APLLoader.GetClassToken()
local specName = APLLoader.GetSpecNameByGroup(group)
if class == "" or not specName then return nil end
local map = SPEC_MAP[class]
local token = map and map[specName]
if not token then return nil end
return class .. ":" .. token
end

function APLLoader.GetActiveGroup()
--[M1: 现行天赋组取数(专精系统 / 旧 GetActiveTalentGroup / 都缺则 1)交给 Compat.SpecGroup]
return Compat.SpecGroup() or 1
end

--[2026-11-01 校准: 天赋页点数(指纹二级权重)——按页名与专精名互相包含匹配,
-- 与GetSpecNameByGroup口径一致; API未就绪/无点数时返回0, 不影响主判定]
local function specTalentPoints(specName, group)
--[M1: 天赋页取数交给 Compat.Talent*]
local numTabs = Compat.TalentNumTabs(group)
if numTabs <= 0 then return 0 end
for tab = 1, numTabs do
--[2026-11-01 修复惩戒骑被误判奶骑: 原实现扫描该页所有字符串、取第一个与专精名互相包含的值,
-- 会命中天赋页【描述文本】(惩戒页描述含"神圣"二字) → 惩戒的56点被记到神圣名下,
-- 两者同分后按顺序取神圣 → 挂载奶骑循环, 输出专精表现为"一直待机".
-- 现只认页名这一个返回值(与GetSpecNameByGroup的name口径一致), 点数取其后第3位]
local _sid, name, _desc, _icon, pts = Compat.TalentTabInfo(tab, group)
if type(name) == "string" then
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
return Compat.SpellIsKnown(spellID)
end

--[2026-11-01 校准: 专精识别改为"天赋点数+特征技能"指纹加权.
-- 原实现对非法/骑/德职业用 pairs 遍历特征表, 命中即返回: 混合天赋/多特征技能同时可学时
-- 结果取决于哈希遍历顺序, 同一角色可能在不同登录/不同Lua状态下识别成不同专精.
-- 现改为: 以天赋页点数为主权重(切专精瞬间即可判定, 不依赖技能书别名索引是否已刷新),
-- 点数全为0(登录早期/未点天赋)时退化为命中特征技能数; 同分按固定专精顺序,
-- 结果确定; 并按指纹(点数+命中数)缓存, 指纹不变时复用上次结论]
local order = specIdxOrder(class) or {}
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

--[契约 §1: 装载器侧同样支持声明式 Nodes.
-- Executor.setAPL 只认 ActionList(Core/Executor.lua:3751), 只有 Nodes 的对象会被直接拒绝,
-- 于是"契约允许的声明式 APL"在装载器上永远激活不了. 这里复用导入链路的同一套编译器
-- (HuaGuDuo.APLImporter.compileNodes), 保证装载器与导入器口径一致; 命令式对象原样返回.]
local function normalizeDeclarative(apl)
	if type(apl) ~= "table" then return apl end
	if type(apl.ActionList) == "table" and type(apl.Callback) == "function" then return apl end
	if type(apl.Nodes) ~= "table" or #apl.Nodes == 0 then return apl end
	local imp = HuaGuDuo.APLImporter
	if not (imp and imp.compileNodes) then return apl end
	local rows, cb = imp.compileNodes(apl.Nodes)
	if not rows then
		print("[HuaGuDuo] APL " .. tostring(apl.key or apl.Name) .. " 的 Nodes 编译失败: " .. tostring(cb))
		return apl
	end
	apl.ActionList = apl.ActionList or rows
	apl.Callback = apl.Callback or cb
	return apl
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
apl = normalizeDeclarative(apl)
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
--@compat-allow 诊断只读探测: /lydiag 如实报告客户端"有没有"某命名空间, 不参与业务分支
print("花咕朵[识别诊断]")
print(" 客户端=" .. tostring(Compat and Compat.FlavorLabel and Compat.FlavorLabel() or "?"))
print(" APL池=" .. tostring(APLLoader._poolName or "?")
.. (APLLoader._unknownFlavor and "|cffff5555 (未识别客户端→泰坦兜底)|r" or ""))
if APLLoader._culled and #APLLoader._culled > 0 then
print(" 本端裁掉的专精=" .. table.concat(APLLoader._culled, ","))
end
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
--@compat-end
end

--[2026-10-21 登录时序加固: 加载期Select全程pcall——登录早期专精识别API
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
sgF:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED")
sgF:SetScript("OnEvent", function(self, ev)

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
--[2026-10-21 登录时序加固: PLAYER_LOGIN重选同样pcall兜底,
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
