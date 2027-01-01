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
-- v2 (M2): 新增 SpellInRange / SpellPowerCost / IsUsable / CheckInteractDistance /
--          WithCooldownMask; SpellCooldown 支持求值期屏蔽
-- v3 (M2): SpellCastTime 改为每次直查(不缓存读条时间, 避免急速档位被固化);
--          SpellInfo 缓存行为不变(名字/图标/射程/ID)
-- v4 (M6): 新增 DispelSpells/DispelMatrix(四端驱散法术矩阵) 与 UnitVisible(近似视线);
--          只增函数, 既有接口口径不变
-- v5 (M7 载具战): 新增 VehicleSupport/InVehicle(载具检测三级级联); 只增函数,
--          既有接口口径不变(业务只读"在不在载具里", 不关心用的是哪条 API)
-- v6 (2027-01-02 实机反馈): 新增 Caps.ClipboardApi / ClipboardWrite / AddonVersion;
--          只增函数与能力位, 既有接口口径不变(ClipboardWrite 只报通道, 不承诺已写入)
-- v7 (2027-01-02 复验 N-3): 新增 CombatLogEvent(新旧端 CLEU 取参归一); 只增函数
Compat.VERSION = 7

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
local rawUnitExists = UnitExists
local rawCheckInteractDistance = CheckInteractDistance
local rawUnitCastingInfo = UnitCastingInfo
local rawUnitChannelInfo = UnitChannelInfo
local rawIsUsableSpell = IsUsableSpell
local rawIsSpellInRange = IsSpellInRange
local rawGetSpellPowerCost = GetSpellPowerCost
local rawGetSpecialization = GetSpecialization
local rawGetSpecializationInfo = GetSpecializationInfo
local rawGetActiveSpecGroup = GetActiveSpecGroup
local rawGetActiveTalentGroup = GetActiveTalentGroup
local rawGetNumTalentGroups = GetNumTalentGroups
local rawGetNumTalentTabs = GetNumTalentTabs
local rawGetTalentTabInfo = GetTalentTabInfo
local rawUnitHasVehicleUI = UnitHasVehicleUI
local rawUnitInVehicle = UnitInVehicle
local rawUnitUsingVehicle = UnitUsingVehicle
local rawCombatLogGetCurrentEventInfo = CombatLogGetCurrentEventInfo
--[2027-01-02 实机反馈: 版本号双路(新端 C_AddOns / 旧端全局), 旧端没有命名空间时读这里]
local rawGetAddOnMetadata = GetAddOnMetadata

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

--[方案 §6.1 / §7.1: flavor 优先看 WOW_PROJECT_ID(客户端常量), 缺失或不认识时再用
-- GetBuildInfo 的 Interface 号兜底。
-- 注意: §6.1 的取值(2/5/11/19)标注"需逐端实测确认", 其中 MISTS_CLASSIC=19 尚未在
-- 熊猫人客户端实机落证 → 已列入 docs/design/m1-sec7-audit.md 的"待实测"项;
-- 实测若不同, 只改这张表, 不影响任何业务分支(业务分支读 §2 能力位)]
local PROJECT_FLAVOR = {
	[2] = Compat.FLAVOR.VANILLA,  -- WOW_PROJECT_CLASSIC
	[5] = Compat.FLAVOR.TBC,      -- WOW_PROJECT_BURNING_CRUSADE_CLASSIC
	[11] = Compat.FLAVOR.TITAN,   -- WOW_PROJECT_WRATH_CLASSIC(泰坦 3.80.2)
	[19] = Compat.FLAVOR.MOP,     -- WOW_PROJECT_MISTS_CLASSIC(待实测)
}

Compat.ProjectID = tonumber(rawget(_G, "WOW_PROJECT_ID"))
Compat.Flavor = PROJECT_FLAVOR[Compat.ProjectID]
	or flavorFromInterface(clientInterface)
	or flavorFromInterface(clientBuild)
	or Compat.FLAVOR.UNKNOWN

--[方案 §7.1.1 要求对外输出 HGD.flavor。本仓库的命名空间表是 HuaGuDuo(contracts/engine_api.md §0
-- 禁止新增裸全局), 故等价落在 HuaGuDuo.flavor; HuaGuDuo.C 是"统一内部 API 表"的原文命名别名,
-- 与本模块同一张表(业务代码可直接 HGD.C.* 口径读, 不产生第二份实现)]
HuaGuDuo.flavor = Compat.Flavor
HuaGuDuo.C = Compat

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
	--[M7 载具: 三条载具判定 API 任一条存在即算"本端能检测载具".
	-- 经典旧世/燃烧远征的内核没有载具系统, 该位为 false → Core/Vehicle 整模块不激活(不报错、不注册事件)]
	VehicleAPI = UnitHasVehicleUI ~= nil or UnitInVehicle ~= nil or UnitUsingVehicle ~= nil,
	--[2027-01-02 实机反馈: 四端均无可核实的"写剪贴板"官方接口(仓库原本零引用), 这里只做存在性探测,
	-- 供采集功能在头部老实标注 clip=api|editbox; 探测不到就一律走 EditBox+Ctrl+C, 不假设有 API。
	-- 注意: 该位只是"加载期快照", 真正写入时 Compat.ClipboardWrite 会再按调用期探测一次]
	ClipboardApi = (C_Clipboard and C_Clipboard.SetText) ~= nil
		or rawget(_G, "SetClipboardText") ~= nil
		or rawget(_G, "CopyToClipboard") ~= nil,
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

-- 直接向客户端查一次(不缓存): 名字/图标/读条/射程/ID。
-- 布局识别与 M1 一致: 现代命名空间返回表; 旧全局第 2 位是图标路径=无 rank 布局,
-- 第 2 位是 rank 串=标准 rank 布局(图标在第 3 位)。
local function querySpellInfo(query)
	if query == nil then return nil end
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
			if type(b) == "string" and b:find("Interface\\", 1, true) then
				icon, castTime, minRange, maxRange, spellID = b, c2, d, e, f
			else
				icon, castTime, minRange, maxRange, spellID = c2, d, e, f, g
			end
		end
	end
	if not name then return nil end
	return name, icon, castTime, minRange, maxRange, spellID
end

function Compat.SpellInfo(query)
	if query == nil then return nil end
	local key = tostring(query)
	local c = infoCache[key]
	if c ~= nil then
		if c == false then return nil end
		return c.name, c.icon, c.castTime, c.minRange, c.maxRange, c.spellID
	end

	local name, icon, castTime, minRange, maxRange, spellID = querySpellInfo(query)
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

-- 读条时间(秒)。不缓存: Engine 的真机校准记录(2026-10-15)显示本客户端 GetSpellInfo 的
-- castTime 会随天赋/急速变化, 缓存会把某一急速档位的读数固化; 调用点只有读条判定与治疗 watch,
-- 频率低, 每次直查的成本可忽略。静态字段(名字/图标/射程)仍走 SpellInfo 缓存。
function Compat.SpellCastTime(query)
	local _, _, ms = querySpellInfo(query)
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
-- [M2] 求值期屏蔽(技能自动释放开关 / 施放后防重荐)见 WithCooldownMask: 屏蔽命中时统一返回
-- (now, 999, 1), 与 Engine.getSpellCD 的 castOff 语义一致。
local cooldownMasks = {}

local function maskHit(spell, m)
	local id = tonumber(spell)
	if id and m.ids and m.ids[id] then return true end
	if type(spell) == "string" and m.names and m.names[spell] then return true end
	-- 数字 ID 未直接命中时按技能名再核一次(名称稳定, 静态信息缓存由 SpellInfo 承担)
	if id and m.names then
		local nm = Compat.SpellName(id)
		if nm and m.names[nm] then return true end
	end
	return false
end

-- 旧内核的全局 GetSpellCooldown 在求值期被临时接管(退出必恢复); 现代端没有该全局时只走本层路径。
local function maskedGlobalCooldown(spell)
	local m = cooldownMasks[#cooldownMasks]
	if m and maskHit(spell, m) then return GetTime(), 999, 1 end
	if rawGetSpellCooldown then return rawGetSpellCooldown(spell) end
	return nil
end

-- 在 fn 执行期间把 ids/names 视为"长CD不可用"。可嵌套(内部用栈)。
-- 版本差异留在本层: 有全局 GetSpellCooldown 就临时接管(APL 数据文件直调全局也能命中),
-- 没有该全局(现代命名空间端)则只保证 Compat.SpellCooldown 命中。
function Compat.WithCooldownMask(ids, names, fn)
	if not fn then return end
	cooldownMasks[#cooldownMasks + 1] = { ids = ids, names = names }
	local prev
	if rawGetSpellCooldown then
		prev = rawget(_G, "GetSpellCooldown")
		_G.GetSpellCooldown = maskedGlobalCooldown
	end
	local ok, res = pcall(fn)
	if rawGetSpellCooldown then
		_G.GetSpellCooldown = prev
	end
	cooldownMasks[#cooldownMasks] = nil
	if not ok then error(res, 0) end
	return res
end

function Compat.SpellCooldown(query)
	local m = cooldownMasks[#cooldownMasks]
	if m and query ~= nil and maskHit(query, m) then return GetTime(), 999, 1 end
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

-- 射程: 1=在范围内 / 0=超距 / nil=该端查不到(调用方按"不拦"处理)。
-- 级联 C_Spell.IsSpellInRange → 旧全局; 旧内核按重编号 ID 查不到时按技能名再查一次
-- (调用方因此不必自己写 "先 ID 后名称" 的两段兜底)。
function Compat.SpellInRange(spell, unit)
	if spell == nil then return nil end
	unit = unit or "target"
	local ns = C_Spell and C_Spell.IsSpellInRange
	if ns then
		local ok, r = pcall(ns, spell, unit)
		if ok and r ~= nil then return r end
	end
	if rawIsSpellInRange then
		local ok, r = pcall(rawIsSpellInRange, spell, unit)
		if ok and r ~= nil then return r end
		if type(spell) == "number" then
			local nm = Compat.SpellName(spell)
			if nm then
				local ok2, r2 = pcall(rawIsSpellInRange, nm, unit)
				if ok2 and r2 ~= nil then return r2 end
			end
		end
	end
	return nil
end

-- 法术资源成本: 返回客户端原始表 {{type=, cost=, ...}}, 无该接口或查不到返回 nil。
-- 旧客户端(经典旧世)无此接口时调用方按"无成本"放行, 与改动前的 pcall 失败口径一致。
function Compat.SpellPowerCost(spellID)
	if not spellID or not rawGetSpellPowerCost then return nil end
	local ok, costs = pcall(rawGetSpellPowerCost, spellID)
	if ok and type(costs) == "table" then return costs end
	return nil
end

-- 可施放(资源/形态, 不含 GCD/CD): true / false / nil(=该端没有可用接口, 调用方按就绪放行)。
-- 级联 旧全局 IsUsableSpell → C_Spell.IsSpellUsable。
function Compat.IsUsable(spellID)
	if not spellID then return nil end
	if rawIsUsableSpell then
		local ok, usable = pcall(rawIsUsableSpell, spellID)
		if ok and usable ~= nil then return usable and true or false end
	end
	local ns = C_Spell and C_Spell.IsSpellUsable
	if ns then
		local ok, usable = pcall(ns, spellID)
		if ok and usable ~= nil then return usable and true or false end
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

-- ============================================================
-- §4b 驱散法术矩阵（M6 治疗一键驱散）
-- 口径: 只登记"本端法术ID + 该法术能驱散的类型", 不做优先级/目标选择(业务在 Core/Dispel.lua)。
-- 为什么放这里: 四端的驱散法术ID/可驱散类型属客户端 DBC 差异(与 §2 能力位同性质),
-- 业务层一律按"专精key → 本端法术表"取, 不写死单一版本。
-- ID 来源: 各端 APL 数据里已实机校准的驱散技能(APL/<flavor>/); 同一专精的其它驱散法术
-- 作为候选一起登记, 运行时由 Core/Dispel.lua 用 Compat.SpellName + Compat.SpellIsKnown
-- 双门过滤 —— 本端没有该法术/该 rank 时自动跳过, 不会推荐放不出来的技能。
-- types 取值与客户端光环的 dispelType 一致: Magic / Curse / Disease / Poison
-- ============================================================
local DISPEL_MATRIX = {
	TITAN = {
		["PRIEST:DISCIPLINE"]  = { { id = 527,   types = { "Magic" } },
		                           { id = 552,   types = { "Disease" } } },
		["PRIEST:HOLY"]        = { { id = 527,   types = { "Magic" } },
		                           { id = 552,   types = { "Disease" } } },
		["PALADIN:HOLY"]       = { { id = 4987,  types = { "Magic", "Disease", "Poison" } } },
		["SHAMAN:RESTORATION"] = { { id = 51886, types = { "Curse", "Disease", "Poison" } } },
		["DRUID:RESTORATION"]  = { { id = 2782,  types = { "Curse" } },
		                           { id = 2893,  types = { "Poison" } } },
	},
	MOP = {
		["PRIEST:DISCIPLINE"]  = { { id = 528,    types = { "Magic" } },
		                           { id = 552,    types = { "Disease" } } },
		["PRIEST:HOLY"]        = { { id = 528,    types = { "Magic" } },
		                           { id = 552,    types = { "Disease" } } },
		["PALADIN:HOLY"]       = { { id = 4987,   types = { "Magic", "Disease", "Poison" } } },
		["SHAMAN:RESTORATION"] = { { id = 77130,  types = { "Curse", "Disease", "Poison" } } },
		["DRUID:RESTORATION"]  = { { id = 2782,   types = { "Curse", "Poison" } } },
		["MONK:MISTWEAVER"]    = { { id = 115450, types = { "Poison", "Disease", "Magic" } } },
	},
	TBC = {
		["PRIEST:DISCIPLINE"]  = { { id = 527,   types = { "Magic" } },
		                           { id = 552,   types = { "Disease" } } },
		["PRIEST:HOLY"]        = { { id = 527,   types = { "Magic" } },
		                           { id = 552,   types = { "Disease" } } },
		["PALADIN:HOLY"]       = { { id = 4987,  types = { "Magic", "Disease", "Poison" } } },
		["SHAMAN:RESTORATION"] = { { id = 526,   types = { "Poison" } },
		                           { id = 2870,  types = { "Disease" } } },
		["DRUID:RESTORATION"]  = { { id = 2782,  types = { "Curse" } },
		                           { id = 8946,  types = { "Poison" } } },
	},
	-- 经典旧世(11509): 本仓库 vanilla 池只有 DPS 专精 APL, 没有治疗专精的推荐链路,
	-- 驱散动作无处插入 → 矩阵留空, 模块在该端不激活(见 docs/design/m6-dispel.md §2)
	VANILLA = {},
}

-- 本端某专精的驱散法术表; 该专精在本端没有登记时返回 nil(调用方按"不支持"跳过)
function Compat.DispelSpells(aplKey)
	if type(aplKey) ~= "string" then return nil end
	local byFlavor = DISPEL_MATRIX[Compat.Flavor] or DISPEL_MATRIX.TITAN
	return byFlavor[aplKey]
end

-- 整张矩阵(只读, 供 /hgd dispel 与文档对拍)
function Compat.DispelMatrix()
	return DISPEL_MATRIX
end

-- 单位可见性(近似视线判定): UnitIsVisible 是四端都有的旧全局且非受保护。
-- 返回 true/false; 该端没有这个接口或单位不存在于可见范围时返回 nil(调用方按"不拦"处理)。
function Compat.UnitVisible(unit)
	if not unit then return nil end
	if rawUnitExists and not rawUnitExists(unit) then return false end
	local rawUnitIsVisible = rawget(_G, "UnitIsVisible")
	if not rawUnitIsVisible then return nil end
	local ok, v = pcall(rawUnitIsVisible, unit)
	if not ok then return nil end
	return v and true or false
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

-- 距离档位(方案 §7.1.2 "距离档位"): 用 CheckInteractDistance 的四个交互档位近似,
-- 由近到远按 3→2→4→1 查询(档位真实距离 9.9 / 11.1 / 28 / 30 码, 顺序反了会把 30 码目标
-- 判成 10 码 —— 泰坦端 2026-10-12 已修); 无该 API 或目标不存在一律返回 999。
function Compat.Range(unit)
	unit = unit or "target"
	if rawUnitExists and not rawUnitExists(unit) then return 999 end
	if not rawCheckInteractDistance then return 999 end
	local ok3, r3 = pcall(rawCheckInteractDistance, unit, 3)
	if ok3 and r3 then return 10 end
	local ok2, r2 = pcall(rawCheckInteractDistance, unit, 2)
	if ok2 and r2 then return 11 end
	local ok4, r4 = pcall(rawCheckInteractDistance, unit, 4)
	if ok4 and r4 then return 28 end
	local ok1, r1 = pcall(rawCheckInteractDistance, unit, 1)
	if ok1 and r1 then return 30 end
	return 999
end

-- 单档距离探测(distIndex: 1=30码 2=11.1码 3=9.9码 4=28码), 供 AOE 计数这类"按档位判是否在范围内"
-- 的调用方使用; 该端没有 CheckInteractDistance 时返回 nil(调用方视为不在范围)。
function Compat.CheckInteractDistance(unit, distIndex)
	if not rawCheckInteractDistance then return nil end
	local ok, r = pcall(rawCheckInteractDistance, unit, distIndex)
	if not ok then return nil end
	return r and true or false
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
-- §6b 载具（M7 载具战）
-- 只回答一个问题: 玩家此刻是不是"在载具里(或驾驶载具)"。
-- 三条 API 按"信号强弱"级联, 任一命中即 true; 全缺或全 false 均为 false:
--   UnitHasVehicleUI —— 载具界面是否顶掉了玩家动作条(最强信号, 3.3.5+);
--   UnitInVehicle    —— 单位是否坐在载具里(部分内核只有这条);
--   UnitUsingVehicle —— 是否正在操控载具(少数内核的补充口径).
-- 为什么放这里: 三条 API 的存在性属客户端差异, 业务层(Core/Vehicle.lua)只读结论,
-- 再根据结论决定暂停/继续, 不自己判"哪个版本有没有哪个函数".
-- ============================================================
function Compat.VehicleSupport()
	return Caps.VehicleAPI == true
end

-- 返回 inVehicle(boolean), via(string|nil 命中的 API 名, 供 /hgd vehicle 诊断)
function Compat.InVehicle(unit)
	unit = unit or "player"
	if not Caps.VehicleAPI then return false, nil end
	if rawUnitHasVehicleUI then
		local ok, v = pcall(rawUnitHasVehicleUI, unit)
		if ok and v then return true, "UnitHasVehicleUI" end
	end
	if rawUnitInVehicle then
		local ok, v = pcall(rawUnitInVehicle, unit)
		if ok and v then return true, "UnitInVehicle" end
	end
	if rawUnitUsingVehicle then
		local ok, v = pcall(rawUnitUsingVehicle, unit)
		if ok and v then return true, "UnitUsingVehicle" end
	end
	return false, nil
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

-- 施法/引导信息(方案 §7.1.2 "施法信息"): 统一返回 name, spellID, startMS, endMS。
-- 取位依据(泰坦端 AuraQuery 注释 + 真机注释): UnitCastingInfo 第 9 位是 spellID;
-- UnitChannelInfo 第 8 位是 spellID(第 9 位是 isEmpowered), 两者从第 7 位起错位。
-- 现代客户端改为返回表(含 spellID/startTimeMS/endTimeMS), 这里一并归一。
local function readCast(fn, unit, isChannel)
	if not fn then return nil end
	local ok, name, _, _, startMS, endMS, _, _, slot8, slot9 = pcall(fn, unit or "player")
	if not ok or not name then return nil end
	if type(name) == "table" then
		return name.name, tonumber(name.spellID), tonumber(name.startTimeMS), tonumber(name.endTimeMS)
	end
	if type(name) ~= "string" then return nil end
	-- 位置参数: #1 名 #4 起始 #5 结束; 读条 spellID 在 #9, 引导在 #8(第9位是 isEmpowered)
	local spellID = isChannel and slot8 or slot9
	return name, tonumber(spellID), tonumber(startMS), tonumber(endMS)
end

function Compat.CastInfo(unit)
	return readCast(rawUnitCastingInfo, unit, false)
end

function Compat.ChannelInfo(unit)
	return readCast(rawUnitChannelInfo, unit, true)
end

-- ============================================================
-- §8 面板背景（材质档位）
-- 立体浮雕风格 = 13 张 TGA 九宫格/饰纹; 纯色档 = 全部退成 WHITE8X8 + 顶点色。
-- 运行时不做"贴图文件是否存在"的探测（客户端无可靠判据, 探到的结果不可当事实用）,
-- 档位由打包清单决定: M3 打包时按实际随包素材调 SetTier; 默认按已随包的全套素材给出浮雕档。
-- ============================================================
local Media = {
	--[2026-12-29 M4 目录归位(方案 §5): 贴图移入 Media\, 路径前缀随之加一级; 素材名(键)不变,
	--UI 仍按 Media.Texture("HGD_Xxx") 取, 调用点无需改动]
	Root = "Interface\\AddOns\\HuaGuDuo\\Media\\",
	FLAT = "Interface\\Buttons\\WHITE8X8",
	Tier = "embossed",
	-- 素材清单: 与仓库根 *.tga 一一对应, 新增素材必须同时加到这里(否则 UI 取到纯色)
	Files = {
		HGD_Btn = true,
		HGD_Check = true,
		HGD_Header = true,
		HGD_HudFrame = true,
		HGD_Owl = true,
		--[M4 2026-12-29 冗余素材清理: HGD_Panel(512KB, 占贴图总量 24%) 自 2026-11 弃用后
		--全仓无 SetTexture 引用(UI 注释: "原 HGD_Panel 整张拉伸会导致边框粗细随窗口高度变形,
		--且烘死的暖棕底色与冷银皮肤冲突"), 已删除文件并从此清单注销; 浮雕风格由九宫格
		--HGD_WinFrame/HGD_HudFrame 承担, 不受影响]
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

--[方案 §7.1.4 面板背景统一: 老客户端没有 BackdropTemplate, UI 直接 SetBackdrop 会 nil 报错。
-- 路径 A(现代客户端): Mixin(BackdropTemplateMixin) + SetBackdrop, 跟随原生皮肤。
-- 路径 B(老客户端/Mixin 失败): 用 CreateTexture 手拼 1 张底色 + 4 条 1px 边线, 不依赖模板。
-- 返回 { mode = "backdrop"|"manual", ... }; 两条都不可用时返回 nil, 调用方自己画。
-- 战斗内不得对受保护帧调用(与现有 UI 的脱战惰性构建一致), 本函数不代替调用方做战斗判断。]
function Compat.MakeBackdrop(frame, opts)
	if not frame or not frame.CreateTexture then return nil end
	opts = opts or {}
	local bgc = opts.color or { 0, 0, 0, 0.8 }
	local edc = opts.borderColor or { 0.4, 0.35, 0.25, 1 }
	local r, g, b, a = bgc[1] or 0, bgc[2] or 0, bgc[3] or 0, bgc[4] or 0.8
	local er, eg, eb, ea = edc[1] or 0.4, edc[2] or 0.35, edc[3] or 0.25, edc[4] or 1

	if not opts.forceManual and frame.SetBackdrop and BackdropTemplateMixin and Mixin then
		local ok = pcall(function()
			Mixin(frame, BackdropTemplateMixin)
			frame:SetBackdrop({
				bgFile = Media.FLAT,
				edgeFile = Media.FLAT,
				edgeSize = opts.edgeSize or 1,
				insets = { left = 0, right = 0, top = 0, bottom = 0 },
			})
			frame:SetBackdropColor(r, g, b, a)
			frame:SetBackdropBorderColor(er, eg, eb, ea)
		end)
		if ok then return { mode = "backdrop", frame = frame } end
	end

	local built
	local ok = pcall(function()
		local bg = frame:CreateTexture(nil, "BACKGROUND")
		bg:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
		bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
		bg:SetTexture(Media.FLAT)
		bg:SetVertexColor(r, g, b, a)

		local edges = {}
		local function edge()
			local t = frame:CreateTexture(nil, "BORDER")
			t:SetTexture(Media.FLAT)
			t:SetVertexColor(er, eg, eb, ea)
			edges[#edges + 1] = t
			return t
		end
		local top = edge()
		top:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
		top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
		top:SetHeight(1)
		local bottom = edge()
		bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
		bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
		bottom:SetHeight(1)
		local left = edge()
		left:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
		left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
		left:SetWidth(1)
		local right = edge()
		right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
		right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
		right:SetWidth(1)
		built = { mode = "manual", frame = frame, bg = bg, edges = edges }
	end)
	if ok then return built end
	return nil
end

-- ============================================================
-- §8b 剪贴板与插件版本（2027-01-02 实机反馈）
-- 剪贴板: 四端都没有"可核实"的写剪贴板接口, 因此只按存在性探测调用, 返回值只描述"通道",
-- 不承诺"已写入"(调用成功 ≠ 用户剪贴板真被改写, 无回读手段)。调用方据返回值决定文案:
--   "api"     → 已调用候选接口(仍需用户自行验证), 不得据此打印"已复制";
--   "editbox" → 无接口/调用失败, 走 EditBox 选中 + 用户按 Ctrl+C。
-- 版本号: Vanilla/TBC 无 C_AddOns, 回落全局 GetAddOnMetadata; 都取不到写 unknown(不猜)。
-- ============================================================
function Compat.ClipboardWrite(text)
	if type(text) ~= "string" or text == "" then return nil end
	local cands = {}
	local ns = rawget(_G, "C_Clipboard")
	if type(ns) == "table" and type(ns.SetText) == "function" then cands[#cands + 1] = ns.SetText end
	local g1 = rawget(_G, "SetClipboardText")
	if type(g1) == "function" then cands[#cands + 1] = g1 end
	local g2 = rawget(_G, "CopyToClipboard")
	if type(g2) == "function" then cands[#cands + 1] = g2 end
	for i = 1, #cands do
		local ok, res = pcall(cands[i], text)
		if ok and res ~= false then return "api" end
	end
	return "editbox"
end

--[2027-01-02 实机反馈: 战斗日志取参归一.
-- 3.3.5/经典端 COMBAT_LOG_EVENT_UNFILTERED 直接把参数递给事件回调(回调已剥掉 event 与时间戳,
-- 所以第1个变参是 subEvent, 第3个是 sourceGUID, 第11个是 spellID); 现代端事件不带参,
-- 必须调 CombatLogGetCurrentEventInfo() 且下标整体后移一位(2/4/12)。这里只回三个采集需要的字段]
function Compat.CombatLogEvent(...)
	local sub, src, spellId = select(1, ...), select(3, ...), select(11, ...)
	if type(sub) ~= "string" and rawCombatLogGetCurrentEventInfo then
		local ok, _ts, a2, _hc, a4, _sn, _sf, _srf, _dg, _dn, _df, _drf, a12 =
			pcall(rawCombatLogGetCurrentEventInfo)
		if ok then sub, src, spellId = a2, a4, a12 end
	end
	return sub, src, spellId
end

function Compat.AddonVersion(name)
	local f = (C_AddOns and C_AddOns.GetAddOnMetadata) or rawGetAddOnMetadata
	if f then
		local ok, v = pcall(f, name or "HuaGuDuo", "Version")
		if ok and type(v) == "string" and v ~= "" then return v end
	end
	return "unknown"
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
