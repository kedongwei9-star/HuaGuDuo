--[[
Core/Compat.lua 花咕朵输出助手 - 跨客户端兼容层（M1）

职责（只做这四件事）:
  1. 客户端版本识别: 用 GetBuildInfo 的 Interface 号分档, 给出 Flavor 标签与能力位。
  2. 统一内部 API: 光环 / 法术 / 物品 / 单位 / 专精 / 天赋页 / 战斗日志 / 施法事件参数,
     全部收成本模块的一组函数, 下游只调 Compat.*, 不再自己判 "有没有 C_ 接口"。
  3. 能力降级: 每条统一接口内部按 "现代命名空间 → 旧全局 → nil" 顺序级联,
     调用方拿到 nil 即走自己的业务兜底, 不允许抛错。
  4. 面板背景: 材质清单 + 立体浮雕/纯色两档, UI 通过 Media.Texture 取贴图,
     缺素材的客户端自动退成纯色面, 不改任何业务判断。

边界（M1 定稿, 后续改动须先改方案文档）:
  - 只容纳 "客户端 API 差异", 不写游戏规则: 连击点挂谁、BOSS 阈值、专精中文名映射、
    APL 键名等都留在业务模块, 由业务模块读 Compat.Caps / Compat.Flavor 自行决定。
  - 禁止向 _G 注入同名兜底（contracts/engine_api.md §6 的 taint 教训）。
    本模块只在内部持有原始函数引用, 不覆盖、不新增任何全局。
  - 不缓存随时间变化的读数（冷却/光环/充能）, 帧内缓存仍由 Engine.beginFrame 统一管理;
    只缓存 DBC 级静态数据（法术名/图标/读条）。
  - 诊断命令（/hgd diag、/lyid）为了如实报告客户端能力, 允许直接探测原始命名空间,
    但只打印、不参与业务分支。

加载顺序: HuaGuDuo.toc 中排第一, 先于 Engine/AuraQuery/APL。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.Compat then return HuaGuDuo.Compat end

local Compat = {}
HuaGuDuo.Compat = Compat

-- 接口面版本: 新增函数 +1, 改返回结构/语义 +1 并写明迁移
Compat.VERSION = 1

-- ============================================================
-- §0 原始 API 快照
-- 加载期一次性取引用, 之后只读不写: 不覆盖客户端实现, 也不向 _G 新增同名兜底。
-- 快照为 nil 表示该端没有这个全局, 由 §3–§7 的级联自行降级。
-- ============================================================
local rawGetSpellInfo = GetSpellInfo
local rawGetSpellTexture = GetSpellTexture
local rawGetSpellCooldown = GetSpellCooldown
local rawGetSpellCharges = GetSpellCharges
local rawIsPlayerSpell = IsPlayerSpell
local rawIsSpellKnown = IsSpellKnown
local rawGetNumSpellTabs = GetNumSpellTabs
local rawGetSpellTabInfo = GetSpellTabInfo
local rawGetSpellBookItemName = GetSpellBookItemName
local rawGetSpellBookItemInfo = GetSpellBookItemInfo
local rawGetItemCooldown = GetItemCooldown
local rawGetItemSpell = GetItemSpell
local rawGetInventoryItemCooldown = GetInventoryItemCooldown
local rawUnitClassBase = UnitClassBase
local rawGetSpecialization = GetSpecialization
local rawGetSpecializationInfo = GetSpecializationInfo
local rawGetActiveSpecGroup = GetActiveSpecGroup
local rawGetActiveTalentGroup = GetActiveTalentGroup
local rawGetNumTalentGroups = GetNumTalentGroups
local rawGetNumTalentTabs = GetNumTalentTabs
local rawGetTalentTabInfo = GetTalentTabInfo
local rawCombatLogGetCurrentEventInfo = CombatLogGetCurrentEventInfo

-- ============================================================
-- §1 客户端版本识别
-- 依据: 四端 HuaGuDuo.toc 的 Interface 实测值
--   main=38002(泰坦 3.80.2) / client-mop=50504(熊猫人 5.5.4)
--   client-tbc=20506(燃烧远征 2.5.6) / client-vanilla=11509(经典旧世 1.15.9)
-- Flavor 只用于诊断输出与材质档位, 业务分支一律读 §2 的能力位。
-- ============================================================
local clientVersion, clientBuild, clientDate, clientInterface = "未知", 0, "", 0
do
	local ok, v, b, d, toc = pcall(GetBuildInfo)
	if ok then
		if type(v) == "string" then clientVersion = v end
		if tonumber(b) then clientBuild = tonumber(b) end
		if type(d) == "string" then clientDate = d end
		if tonumber(toc) then clientInterface = tonumber(toc) end
	end
end

Compat.ClientVersion = clientVersion
Compat.Build = clientBuild
Compat.Interface = clientInterface
Compat.BuildDate = clientDate

Compat.FLAVOR = {
	TITAN = "TITAN",
	MOP = "MOP",
	TBC = "TBC",
	VANILLA = "VANILLA",
	RETAIL = "RETAIL",
	UNKNOWN = "UNKNOWN",
}

local function flavorFromInterface(iface)
	if iface >= 100000 then return Compat.FLAVOR.RETAIL end
	if iface >= 50000 and iface < 60000 then return Compat.FLAVOR.MOP end
	if iface >= 30000 and iface < 40000 then return Compat.FLAVOR.TITAN end
	if iface >= 20000 and iface < 30000 then return Compat.FLAVOR.TBC end
	if iface >= 10000 and iface < 20000 then return Compat.FLAVOR.VANILLA end
	return nil
end

Compat.Flavor = flavorFromInterface(clientInterface)
	or flavorFromInterface(clientBuild)
	or Compat.FLAVOR.UNKNOWN

-- 客户端自报的工程号(现代客户端才有), 仅诊断用; 不做分支依据, 因为各端取值未逐一核实
Compat.ProjectID = rawget(_G, "WOW_PROJECT_ID")

local FLAVOR_LABEL = {
	TITAN = "泰坦",
	MOP = "熊猫人怀旧",
	TBC = "燃烧远征",
	VANILLA = "经典旧世",
	RETAIL = "正式服",
	UNKNOWN = "未知客户端",
}

-- 一行式版本标签, 供 /hgd diag 与面板标题使用
function Compat.FlavorLabel()
	return string.format("%s %s (Interface %s)",
		FLAVOR_LABEL[Compat.Flavor] or FLAVOR_LABEL.UNKNOWN,
		tostring(clientVersion), tostring(clientInterface))
end

-- ============================================================
-- §2 能力位（全部按存在性检测, 不按版本号猜）
-- 业务模块判 "能不能用某能力" 只看这里, 不再看 Interface 号。
-- ============================================================
local Caps = {
	AuraNamespace = (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) ~= nil,
	SpellNamespace = (C_Spell and C_Spell.GetSpellInfo) ~= nil,
	SpecNamespace = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization) ~= nil,
	SpellBookNamespace = (C_SpellBook and C_SpellBook.GetSpellBookItemName) ~= nil,
	ContainerNamespace = (C_Container and C_Container.GetItemCooldown) ~= nil,
	ItemNamespace = (C_Item and C_Item.GetItemCooldown) ~= nil,
	CLEUPayload = CombatLogGetCurrentEventInfo ~= nil,
	NativeAuraTuple = UnitAura ~= nil or UnitBuff ~= nil or UnitDebuff ~= nil,
	TalentTabs = GetNumTalentTabs ~= nil and GetTalentTabInfo ~= nil,
}
Compat.Caps = Caps

-- 光环数据是否被客户端标记为 secret(读取即污染): 存在性检测, 缺失返回 false
function Compat.AuraIsSecret()
	if C_Secrets and C_Secrets.ShouldAurasBeSecret then
		local ok, v = pcall(C_Secrets.ShouldAurasBeSecret)
		return (ok and v) and true or false
	end
	return false
end

-- ============================================================
-- §3 光环
-- 两条取数路径, 对外只有两种口径:
--   Raw  : 原样多返回值(索引扫描), 给 AuraQuery 这类需要完整元组的索引层用;
--   Scan : 规范化 10 值(name, icon, count, dispelType, duration, expirationTime,
--          source, isStealable, nameplateShowPersonal, spellId), 给业务判定用。
-- 两种都按索引从 1 起扫, 遇到 nil 即结束 —— 与四端基线实现的扫描语义一致。
-- ============================================================
local UNPACK = AuraUtil and AuraUtil.UnpackAuraData
local GetAuraDataByIndex = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
local nativeUnitAura, nativeUnitBuff, nativeUnitDebuff = UnitAura, UnitBuff, UnitDebuff

-- 原样元组: 有原生 UnitAura 就直通; 只有 UnitBuff/UnitDebuff 时按 filter 选;
-- 两者都没有才用 C_UnitAuras 拼成 10 值元组。
function Compat.AuraRaw(unit, index, filter)
	if nativeUnitAura then
		return nativeUnitAura(unit, index, filter)
	end
	local isDebuff = type(filter) == "string" and filter:find("HARMFUL", 1, true) ~= nil
	local legacy = isDebuff and nativeUnitDebuff or nativeUnitBuff
	if legacy then
		return legacy(unit, index, filter)
	end
	if not GetAuraDataByIndex then return nil end
	if Compat.AuraIsSecret() then return nil end
	if UNPACK then
		local ok, a = pcall(GetAuraDataByIndex, unit, index, filter)
		if not ok or not a then return nil end
		return UNPACK(a)
	end
	local ok, a = pcall(GetAuraDataByIndex, unit, index, filter)
	if not ok or not a then return nil end
	return a.name, a.icon, tonumber(a.applications or a.count or a.stackCount),
		a.dispelName, tonumber(a.duration), tonumber(a.expirationTime),
		a.sourceUnit, a.isStealable, a.nameplateShowPersonal,
		a.spellId or a.sourceSpellId
end

-- 元组布局识别: 旧 3.3.5 内核第 2 位是 rank 字符串, 现行客户端第 2 位是图标。
-- 只探测一次并锁存; 首个光环还取不到时按 flat 处理且不锁存, 等出现光环再定。
local tupleLayout -- nil | "flat" | "rank"
local function detectLayout(v2)
	if tupleLayout then return tupleLayout end
	if type(v2) == "number" then
		tupleLayout = "flat"
	elseif type(v2) == "string" then
		if v2 == "" or not v2:find("Interface\\", 1, true) then
			tupleLayout = "rank"
		else
			tupleLayout = "flat"
		end
	end
	return tupleLayout or "flat"
end

-- 规范化一条光环; 未命中返回 nil
-- 取数优先原生 UnitBuff/UnitDebuff(与 Engine 原实现同路径: 泰坦端该元组的取位已实机校准),
-- 两者都缺时才落到 UnitAura / C_UnitAuras。
local function scanRaw(unit, index, filter, isDebuff)
	local legacy = isDebuff and nativeUnitDebuff or nativeUnitBuff
	if legacy then return legacy(unit, index, filter) end
	return Compat.AuraRaw(unit, index, filter)
end

function Compat.AuraScan(unit, index, isDebuff)
	local filter = isDebuff and "HARMFUL" or "HELPFUL"
	local v1, v2, v3, v4, v5, v6, v7, v8, v9, v10, v11, v12 =
		scanRaw(unit, index, filter, isDebuff)
	if not v1 then return nil end

	local name, icon, count, dtype, duration, exp, src, steal, npp, spellId
	if detectLayout(v2) == "rank" then
		name, icon, count, dtype, duration, exp, src, steal, npp, spellId =
			v1, v3, v4, v5, v6, v7, v8, v9, v10, v11
		--[少数内核把 spellId 放第 12 位, 第 11 位是布尔标记: 两处都试]
		if type(spellId) ~= "number" and type(v12) == "number" then spellId = v12 end
		npp = nil
	else
		name, icon, count, dtype, duration, exp, src, steal, npp, spellId =
			v1, v2, v3, v4, v5, v6, v7, v8, v9, v10
	end

	count = tonumber(count) or 1
	if count <= 0 then count = 1 end
	return name, icon, count, dtype,
		tonumber(duration) or 0, tonumber(exp) or 0,
		src, steal, npp, tonumber(spellId)
end

-- 单位身上是否存在指定驱散类型的 debuff
function Compat.AuraHasDispellable(unit, types, maxIndex)
	if not unit or not types then return false end
	local n = maxIndex or 40
	for i = 1, n do
		local name, _, _, dtype = Compat.AuraScan(unit, i, true)
		if not name then break end
		if dtype then
			for _, t in ipairs(types) do
				if dtype == t then return true end
			end
		end
	end
	return false
end

-- ============================================================
-- §4 法术（静态信息 + 冷却 + 充能 + 已学判定）
-- 返回口径统一为: Info(name, icon, castTime毫秒, minRange, maxRange, spellID)
-- ============================================================
local infoCache = {}
local GetSpellInfoNS = C_Spell and C_Spell.GetSpellInfo
local GetSpellTextureNS = C_Spell and C_Spell.GetSpellTexture
local GetSpellCooldownNS = C_Spell and C_Spell.GetSpellCooldown
local GetSpellChargesNS = C_Spell and C_Spell.GetSpellCharges

function Compat.SpellInfo(query)
	if query == nil then return nil end
	local key = tostring(query)
	local c = infoCache[key]
	if c ~= nil then
		if c == false then return nil end
		return c.name, c.icon, c.castTime, c.minRange, c.maxRange, c.spellID
	end

	local name, icon, castTime, minRange, maxRange, spellID
	if GetSpellInfoNS then
		local ok, info = pcall(GetSpellInfoNS, query)
		if ok and info then
			name = info.name
			icon = info.iconID or info.originalIconID
			castTime = info.castTime
			minRange = info.minRange
			maxRange = info.maxRange
			spellID = info.spellID
		end
	end

	if not name and rawGetSpellInfo then
		local ok, a, b, c2, d, e, f, g = pcall(rawGetSpellInfo, query)
		if ok and a then
			name = a
			--[布局识别: 第 2 位是图标路径=无 rank 布局; 否则第 3 位是图标(标准 rank 布局)]
			if type(b) == "string" and b:find("Interface\\", 1, true) then
				icon, castTime, minRange, maxRange, spellID = b, c2, d, e, f
			else
				icon, castTime, minRange, maxRange, spellID = c2, d, e, f, g
			end
		end
	end

	if not name then
		infoCache[key] = false
		return nil
	end
	local rec = {
		name = name,
		icon = icon,
		castTime = tonumber(castTime) or 0,
		minRange = tonumber(minRange) or 0,
		maxRange = tonumber(maxRange) or 0,
		spellID = tonumber(spellID) or (type(query) == "number" and query or 0),
	}
	infoCache[key] = rec
	return rec.name, rec.icon, rec.castTime, rec.minRange, rec.maxRange, rec.spellID
end

function Compat.SpellName(query)
	return (Compat.SpellInfo(query))
end

function Compat.SpellIcon(query)
	local _, icon = Compat.SpellInfo(query)
	return icon
end

-- 读条时间(秒), 客户端返回值已含天赋/急速修正
function Compat.SpellCastTime(query)
	local _, _, ms = Compat.SpellInfo(query)
	ms = tonumber(ms) or 0
	if ms <= 0 then return 0 end
	return ms / 1000
end

function Compat.SpellTexture(query)
	if GetSpellTextureNS then
		local ok, tex = pcall(GetSpellTextureNS, query)
		if ok and tex then return tex end
	end
	if rawGetSpellTexture then
		local ok, tex = pcall(rawGetSpellTexture, query)
		if ok and tex then return tex end
	end
	return Compat.SpellIcon(query)
end

-- 冷却: start, duration, enabled。级联 C_Spell → 旧全局(按 ID) → 旧全局(按名称)。
-- 全部路径都不可用时返回 nil（调用方按 "无冷却" 处理, 不得报错）。
function Compat.SpellCooldown(query)
	if GetSpellCooldownNS then
		local ok, info = pcall(GetSpellCooldownNS, query)
		if ok and info then
			return tonumber(info.startTime) or 0, tonumber(info.duration) or 0, info.isEnabled
		end
	end
	if rawGetSpellCooldown then
		local ok, s, d, en = pcall(rawGetSpellCooldown, query)
		if ok and s ~= nil then
			return tonumber(s) or 0, tonumber(d) or 0, en
		end
	end
	--[旧内核按名称查得到、按重编号 ID 查不到时补一次名称查询]
	if type(query) == "number" and rawGetSpellCooldown then
		local nm = Compat.SpellName(query)
		if nm then
			local ok, s, d, en = pcall(rawGetSpellCooldown, nm)
			if ok and s ~= nil then
				return tonumber(s) or 0, tonumber(d) or 0, en
			end
		end
	end
	return nil
end

-- 充能: current, max, cooldownStart, cooldownDuration, chargeModRate。
-- 客户端无充能机制(或无名空间)时返回 nil, 由调用方按 "无充能" 处理。
function Compat.SpellCharges(query)
	if GetSpellChargesNS then
		local ok, info = pcall(GetSpellChargesNS, query)
		if ok and info then
			return tonumber(info.currentCharges) or 0,
				tonumber(info.maxCharges) or 0,
				tonumber(info.cooldownStartTime) or 0,
				tonumber(info.cooldownDuration) or 0,
				tonumber(info.chargeModRate) or 1
		end
	end
	if rawGetSpellCharges then
		local ok, cur, maxc, s, d, rate = pcall(rawGetSpellCharges, query)
		if ok and cur ~= nil then return cur, maxc, s, d, rate end
	end
	return nil
end

-- 是否已学: 旧全局优先(泰坦端 IsSpellKnown 的判定口径已实机校准) → IsPlayerSpell → C_SpellBook。
-- 旧全局缺失的现代客户端(熊猫人 5.5.4)才落到命名空间, 避免改动已校准的端上语义。
function Compat.SpellIsKnown(spellID)
	if not spellID then return false end
	if rawIsSpellKnown then
		local ok, v = pcall(rawIsSpellKnown, spellID)
		if ok and v ~= nil then return v and true or false end
	end
	if rawIsPlayerSpell then
		local ok, v = pcall(rawIsPlayerSpell, spellID)
		if ok and v ~= nil then return v and true or false end
	end
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, v = pcall(C_SpellBook.IsSpellKnown, spellID)
		if ok and v ~= nil then return v and true or false end
	end
	return false
end

-- 施法队列窗口(秒): C_Spell.GetSpellQueueWindow → CVar SpellQueueWindow → 默认 0.4。
-- 供 Engine.getSpellQueueWindow 使用; 返回值已统一为秒。
function Compat.SpellQueueWindow()
	local GetSpellQueueWindowNS = C_Spell and C_Spell.GetSpellQueueWindow
	if GetSpellQueueWindowNS then
		local ok, win = pcall(GetSpellQueueWindowNS)
		if ok and tonumber(win) and tonumber(win) > 0 then return tonumber(win) / 1000 end
	end
	if GetCVar then
		local ok, v = pcall(GetCVar, "SpellQueueWindow")
		if ok and tonumber(v) then return tonumber(v) / 1000 end
	end
	return nil
end

-- 法术书枚举: 返回 { [技能名] = 法术ID }。优先 C_SpellBook, 回退旧三件套。
function Compat.SpellBook()
	local idx = {}
	local bookType = BOOKTYPE_SPELL or "spell"

	if C_SpellBook and C_SpellBook.GetSpellBookItemName then
		local ok = pcall(function()
			local sbInfo = C_SpellBook.GetSpellBookItemInfo
			local sbName = C_SpellBook.GetSpellBookItemName
			for slot = 1, 2048 do
				local info
				if sbInfo then
					local okInfo, i = pcall(sbInfo, slot, bookType)
					if okInfo then info = i end
				end
				if info and info.itemType == "SPELL" and type(info.actionID) == "number" and info.actionID > 0 then
					local okN, nm = pcall(sbName, slot, bookType)
					if okN and type(nm) == "string" and nm ~= "" then idx[nm] = info.actionID end
				end
			end
		end)
		if ok and next(idx) then return idx end
	end

	if rawGetNumSpellTabs and rawGetSpellTabInfo and rawGetSpellBookItemName then
		pcall(function()
			local numTabs = rawGetNumSpellTabs() or 0
			for i = 1, numTabs do
				local _, _, offset, numSlots = rawGetSpellTabInfo(i)
				for j = 1, (numSlots or 0) do
					local slot = (offset or 0) + j
					local nm, a, b = rawGetSpellBookItemName(slot, bookType)
					if type(nm) == "string" and nm ~= "" then
						--[API 差异: 部分客户端不返回第 3 位 spellID, 改问 GetSpellBookItemInfo]
						local sid = (type(b) == "number" and b > 0) and b or nil
						if not sid and rawGetSpellBookItemInfo then
							local ok2, _, infoID = pcall(rawGetSpellBookItemInfo, slot, bookType)
							if ok2 and type(infoID) == "number" and infoID > 0 then sid = infoID end
						end
						if not sid and type(a) == "number" and a > 0 then sid = a end
						if sid then idx[nm] = sid end
					end
				end
			end
		end)
	end
	return idx
end

-- ============================================================
-- §5 物品
-- ============================================================
local GetItemCooldownNS = C_Container and C_Container.GetItemCooldown
	or (C_Item and C_Item.GetItemCooldown)

-- 物品冷却: start, duration, enabled; 无可用 API 返回 nil
function Compat.ItemCooldown(itemID)
	if not itemID then return nil end
	if GetItemCooldownNS then
		local ok, s, d, en = pcall(GetItemCooldownNS, itemID)
		if ok and s ~= nil then return tonumber(s) or 0, tonumber(d) or 0, en end
	end
	if rawGetItemCooldown then
		local ok, s, d, en = pcall(rawGetItemCooldown, itemID)
		if ok and s ~= nil then return tonumber(s) or 0, tonumber(d) or 0, en end
	end
	return nil
end

-- 装备槽冷却: start, duration, enabled; 无可用 API 返回 nil
function Compat.InventoryCooldown(unit, slot)
	if not rawGetInventoryItemCooldown then return nil end
	local ok, s, d, en = pcall(rawGetInventoryItemCooldown, unit or "player", slot)
	if ok and s ~= nil then return tonumber(s) or 0, tonumber(d) or 0, en end
	return nil
end

-- 物品上的"使用"法术名: C_Item.GetItemSpell → 旧全局 GetItemSpell。
-- 返回 name(string|nil), spellID(number|nil); 现代接口返回表, 这里统一拆成多返回值。
function Compat.ItemSpell(itemID)
	local f = (C_Item and C_Item.GetItemSpell) or rawGetItemSpell
	if not f then return nil end
	local ok, a, b = pcall(f, itemID)
	if not ok then return nil end
	if type(a) == "table" then
		return a.name or a.spellName, a.spellID or b
	end
	if type(a) == "string" then return a, b end
	return nil, a
end

-- ============================================================
-- §6 单位 / 专精 / 天赋页
-- 只做 "API 是否可用 + 怎么取" 的适配; 专精识别算法(特征技能/中文页名映射)留在 APL_Loader。
-- ============================================================
function Compat.ClassToken()
	if rawUnitClassBase then
		local ok, token = pcall(rawUnitClassBase, "player")
		if ok and token then return token end
	end
	if UnitClass then
		local ok, _, token = pcall(UnitClass, "player")
		if ok and token then return token end
	end
	return nil
end

-- 专精系统(存在 GetSpecialization 的客户端): 索引、信息、当前天赋组
-- 旧客户端(经典旧世/燃烧远征)无该系统, 一律返回 nil, 由 APL_Loader 回退天赋页识别。
function Compat.SpecIndex(group)
	local f = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization) or rawGetSpecialization
	if not f then return nil end
	local ok, idx = pcall(f, false, false, group)
	if ok and type(idx) == "number" and idx > 0 then return idx end
	return nil
end

function Compat.SpecInfo(idx)
	if not idx then return nil end
	local f = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo) or rawGetSpecializationInfo
	if not f then return nil end
	local ok, specID, name, desc, icon, role, primaryStat = pcall(f, idx)
	if ok and specID then
		return tonumber(specID), name, desc, icon, role, primaryStat
	end
	return nil
end

function Compat.SpecGroup()
	local f = (C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup) or rawGetActiveSpecGroup
	if f then
		local ok, g = pcall(f)
		if ok and type(g) == "number" and g >= 1 then return g end
	end
	if rawGetActiveTalentGroup then
		local ok, g = pcall(rawGetActiveTalentGroup)
		if ok and type(g) == "number" and g >= 1 then return g end
	end
	return nil
end

function Compat.SpecNumGroups()
	if C_SpecializationInfo and C_SpecializationInfo.GetNumSpecGroups then
		local ok, n = pcall(C_SpecializationInfo.GetNumSpecGroups)
		if ok and type(n) == "number" then return n end
	end
	if rawGetNumTalentGroups then
		local ok, n = pcall(rawGetNumTalentGroups)
		if ok and type(n) == "number" then return n end
	end
	return 1
end

-- 天赋页: 页数 / 单页信息(specID, name, description, icon, points)
function Compat.TalentNumTabs(group)
	if not Caps.TalentTabs then return 0 end
	local ok, n = pcall(rawGetNumTalentTabs, false, false, group)
	if ok then return tonumber(n) or 0 end
	return 0
end

function Compat.TalentTabInfo(tab, group)
	if not Caps.TalentTabs then return nil end
	local ok, specID, name, desc, icon, points = pcall(rawGetTalentTabInfo, tab, false, false, group)
	if ok and name then return specID, name, desc, icon, points end
	return nil
end

-- ============================================================
-- §7 战斗日志 / 施法事件参数
-- ============================================================
-- CLEU: 现代客户端事件回调不带 payload, 必须调 CombatLogGetCurrentEventInfo
function Compat.CombatLog()
	if rawCombatLogGetCurrentEventInfo then return rawCombatLogGetCurrentEventInfo() end
	return nil
end

-- UNIT_SPELLCAST_* 参数解析, 兼容两种签名:
--   现代(熊猫人 5.5.4): (unit, castGUID, spellID)
--   旧内核(3.3.5/2.5.x): (unit, spellName, rank, lineID, spellID)
-- 返回 spellID(number|nil), castToken(string|number|nil)
function Compat.ParseSpellcast(a1, a2, a3, a4, a5)
	if type(a2) == "string" and type(a3) == "number" then
		return a3, a2
	end
	local spellID
	if type(a5) == "number" then spellID = a5
	elseif type(a4) == "number" then spellID = a4 end
	local token
	if type(a4) == "string" or type(a4) == "number" then token = a4
	elseif type(a2) == "string" then token = a2 end
	return spellID, token
end

-- ============================================================
-- §8 面板背景（材质档位）
-- 立体浮雕风格 = 13 张 TGA 九宫格/饰纹; 纯色档 = 全部退成 WHITE8X8 + 顶点色。
-- 运行时不做"贴图文件是否存在"的探测（客户端无可靠判据, 探到的结果不可当事实用）,
-- 档位由打包清单决定: M3 打包时按实际随包素材调 SetTier; 默认按已随包的全套素材给出浮雕档。
-- ============================================================
local Media = {
	Root = "Interface\\AddOns\\HuaGuDuo\\",
	FLAT = "Interface\\Buttons\\WHITE8X8",
	Tier = "embossed",
	-- 素材清单: 与仓库根 *.tga 一一对应, 新增素材必须同时加到这里(否则 UI 取到纯色)
	Files = {
		HGD_Btn = true,
		HGD_Check = true,
		HGD_Header = true,
		HGD_HudFrame = true,
		HGD_Owl = true,
		HGD_Panel = true,
		HGD_Seal = true,
		HGD_Socket = true,
		HGD_Stone = true,
		HGD_Tab = true,
		HGD_Thumb = true,
		HGD_WinFrame = true,
		HuaGuDuo = true,
	},
}
Compat.Media = Media

function Media.SetTier(tier)
	if tier == "flat" or tier == "embossed" then Media.Tier = tier end
end

function Media.Has(name)
	return Media.Tier == "embossed" and Media.Files[name] == true
end

-- 取贴图路径: 有素材走浮雕贴图, 缺素材/纯色档一律回退 WHITE8X8（配顶点色即纯色面）
function Media.Texture(name)
	if not Media.Has(name) then return Media.FLAT end
	return Media.Root .. name
end

-- ============================================================
-- §9 诊断
-- ============================================================
function Compat.Describe()
	local function yn(v) return v and "有" or "无" end
	return {
		"客户端=" .. Compat.FlavorLabel(),
		"能力位: 光环C_=" .. yn(Caps.AuraNamespace)
			.. " 法术C_=" .. yn(Caps.SpellNamespace)
			.. " 专精C_=" .. yn(Caps.SpecNamespace)
			.. " 法术书C_=" .. yn(Caps.SpellBookNamespace)
			.. " 背包C_=" .. yn(Caps.ContainerNamespace)
			.. " CLEU参数=" .. yn(Caps.CLEUPayload),
		"光环元组=原生UnitAura " .. yn(Caps.NativeAuraTuple)
			.. " / 布局=" .. tostring(tupleLayout or "未定")
			.. " / secret=" .. (Compat.AuraIsSecret() and "是" or "否"),
		"材质档=" .. Media.Tier .. "（缺素材项自动回退纯色）",
	}
end

return Compat
