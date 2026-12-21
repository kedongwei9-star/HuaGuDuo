

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APLLoader then return HuaGuDuo.APLLoader end

local APLLoader = {}

--[2026-11-02 TBC移植: 爆发开关表改为燃烧的远征真实爆发技能(无 WotLK 的燃尽/剑刃风暴/地狱火等)]
HuaGuDuo.BurstDefs = {
["MAGE:FROST"] = { {"autoBurst","冰冷血脉"} },
["MAGE:FIRE"] = { {"autoBurst","燃烧/饰品药水对齐"} },
["MAGE:ARCANE"] = { {"autoBurst","奥术强化"} },
["WARLOCK:AFFLICTION"] = { {"autoBurst","诅咒增幅/饰品药水"} },
["WARLOCK:DESTRUCTION"] = { {"autoBurst","饰品/药水爆发"} },
["WARLOCK:DEMONOLOGY"] = { {"autoBurst","召唤恶魔卫士/饰品"} },
["WARRIOR:ARMS"] = { {"autoBurst","鲁莽"} },
["WARRIOR:FURY"] = { {"autoBurst","死亡之愿"} },
["WARRIOR:PROTECTION"] = { {"autoBurst","专精爆发(饰品/药水)"} },
["PALADIN:RETRIBUTION"] = { {"autoBurst","复仇之怒"} },
["PALADIN:PROTECTION"] = { {"autoBurst","专精爆发(饰品/药水)"} },
["PALADIN:HOLY"] = {},
["HUNTER:BEASTMASTERY"] = { {"autoBurst","狂野怒火"} },
["HUNTER:MARKSMANSHIP"] = { {"autoBurst","急速射击"} },
["HUNTER:SURVIVAL"] = { {"autoBurst","急速射击"} },
["ROGUE:ASSASSINATION"] = { {"autoBurst","冷血"} },
["ROGUE:COMBAT"] = { {"autoBurst","冲动"} },
["ROGUE:SUBTLETY"] = { {"autoBurst","预备/饰品"} },
["DRUID:BALANCE"] = { {"autoBurst","爆发(饰品/药水)"} },
["DRUID:FERAL"] = { {"autoBurst","饰品/药水爆发"} },
["DRUID:RESTORATION"] = {},
["PRIEST:SHADOW"] = { {"autoBurst","爆发(饰品/药水)"} },
["PRIEST:DISCIPLINE"] = {},
["PRIEST:HOLY"] = {},
["SHAMAN:ELEMENTAL"] = { {"autoBurst","元素掌握"} },
["SHAMAN:ENHANCEMENT"] = { {"autoBurst","萨满之怒"} },
["SHAMAN:RESTORATION"] = {},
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

--[2026-11-02 TBC移植: 移除死亡骑士; TBC 天赋页中文名保留"狂怒"与旧称"狂暴"两种写法]
local SPEC_MAP = {
PALADIN = {
["惩戒"] = "RETRIBUTION",
["防护"] = "PROTECTION",
["神圣"] = "HOLY",
},
WARRIOR = {
["武器"] = "ARMS",
["狂怒"] = "FURY",
["狂暴"] = "FURY", --兼容旧译名
["防护"] = "PROTECTION",
},
HUNTER = {
["野兽控制"] = "BEASTMASTERY",
["射击"] = "MARKSMANSHIP",
["生存"] = "SURVIVAL",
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
}

local DEFAULT_SPEC = {
PALADIN = "RETRIBUTION",
WARRIOR = "ARMS",
HUNTER = "BEASTMASTERY",
SHAMAN = "ELEMENTAL",
PRIEST = "SHADOW",
ROGUE = "ASSASSINATION",
DRUID = "BALANCE",
WARLOCK = "AFFLICTION",
MAGE = "FROST",
}

function APLLoader.GetDefaultSpecKey()
local class = APLLoader.GetClassToken()
if class == "" or not DEFAULT_SPEC[class] then return nil end
return class .. ":" .. DEFAULT_SPEC[class]
end

function APLLoader.GetClassToken()
return UnitClassBase("player") or ""
end

--[2026-11-02 TBC移植: 专精特征技能按燃烧的远征 2.5.x 实际可学技能重写
-- 来源: 旧版 v2.0 TBC APL_Loader 表 + wowsims TBC 技能ID对照
-- 说明: TBC 为分级法术体系, 此处 ID 仅作"是否学过该系技能"的特征位,
-- 实际判定走 Engine.isKnownSpell(名称桥) 以规避 rank/服务器重编号差异]
local SPEC_SPELLS = {
PALADIN = {
["惩戒"] = { 35395 },   -- 十字军打击(惩戒天赋)
["防护"] = { 31935 },   -- 复仇者之盾(防护天赋)
["神圣"] = { 20473 },   -- 神圣震击(神圣天赋)
},
WARRIOR = {
["武器"] = { 12294 },   -- 致死打击(武器天赋)
["狂怒"] = { 23881 },   -- 嗜血(狂怒天赋)
["防护"] = { 23922 },   -- 盾牌猛击(防护天赋)
},
HUNTER = {
["野兽控制"] = { 19574 }, -- 狂野怒火
["射击"] = { 19434 },     -- 瞄准射击(射击天赋)
["生存"] = { 19386 },     -- 翼龙钉刺(生存天赋)
},
SHAMAN = {
["元素"] = { 16166 },   -- 元素掌握(TBC元素31点天赋; 熔岩爆裂51505是WotLK, TBC不存在)
["增强"] = { 17364 },   -- 风暴打击(增强天赋)
["恢复"] = { 16190 },   -- 法力之潮图腾(恢复天赋)
},
PRIEST = {
["戒律"] = { 33206 },   -- 痛苦压制(戒律天赋)
["神圣"] = { 15237 },   -- 神圣新星(神圣天赋)
["暗影"] = { 34914 },   -- 吸血鬼之触(TBC暗影天赋)
},
ROGUE = {
["刺杀"] = { 1329 },    -- 毁伤(TBC刺杀天赋)
["战斗"] = { 13877 },   -- 剑刃乱舞(战斗天赋)
["敏锐"] = { 16511 },   -- 出血(敏锐天赋)
},
DRUID = {
["平衡"] = { 24858 },      -- 枭兽形态(TBC平衡31点天赋; 虫群只是21点)
["野性战斗"] = { 33876 },  -- 裂伤·豹(TBC野性天赋)
["恢复"] = { 18562 },      -- 迅捷治愈(恢复天赋)
},
WARLOCK = {
["痛苦"] = { 30108 },      -- 痛苦无常(TBC痛苦天赋; 腐蚀术172人人都有, 不能做指纹)
["恶魔学识"] = { 30146 }, -- 召唤恶魔卫士(TBC恶魔天赋)
["毁灭"] = { 29722 },     -- 烧尽(TBC毁灭天赋)
},
MAGE = {
["奥术"] = { 30451 },    -- 奥术冲击(TBC奥术天赋)
["火焰"] = { 11366 },    -- 炎爆术(火焰天赋)
["冰霜"] = { 11426 },    -- 寒冰护体(冰霜天赋)
},
}

local MAGE_SPEC_ORDER = { "冰霜", "火焰", "奥术" }

--[2026-11-02 TBC移植: 天赋页标准顺序(TBC 战士第二页为狂怒, 非 WotLK 的狂怒亦然但旧表误写狂暴)]
local SPEC_IDX_ORDER = {
PALADIN = { "神圣", "防护", "惩戒" },
WARRIOR = { "武器", "狂怒", "防护" },
HUNTER = { "野兽控制", "射击", "生存" },
SHAMAN = { "元素", "增强", "恢复" },
PRIEST = { "戒律", "神圣", "暗影" },
ROGUE = { "刺杀", "战斗", "敏锐" },
DRUID = { "平衡", "野性战斗", "恢复" },
WARLOCK = { "痛苦", "恶魔学识", "毁灭" },
MAGE = { "奥术", "火焰", "冰霜" },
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

--[2026-11-02 TBC移植: 改用适配层 HGD.GetTalentTabInfo。
-- 原因: 现代客户端 GetTalentTabInfo 仅是 loadDeprecationFallbacks 开启时的包装, 且其返回布局为
-- specId,name,desc,icon,pointsSpent(第5位), 与本文件原先按第6位取点数的约定不一致 →
-- TBC 下所有专精点数读成 nil/0, 天赋识别整条链路失效。适配层统一返回 name, points]
local HGDExp = HuaGuDuo.Expansion
if HGDExp and HGDExp.GetNumTalentTabs then
local numTabs = HGDExp.GetNumTalentTabs(group)
if numTabs and numTabs > 0 then
local bestName, bestPts = nil, -1
for tab = 1, numTabs do
local name, pts = HGDExp.GetTalentTabInfo(tab, group)
if name then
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
local HGDExp = HuaGuDuo.Expansion
if not (HGDExp and HGDExp.GetNumTalentTabs) then return 0 end
local numTabs = tonumber(HGDExp.GetNumTalentTabs(group)) or 0
if numTabs <= 0 then return 0 end
for tab = 1, numTabs do
--[2026-11-02 TBC移植: 只认页名这一个返回值, 点数由适配层统一返回(第2位)]
local name, pts = HGDExp.GetTalentTabInfo(tab, group)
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
