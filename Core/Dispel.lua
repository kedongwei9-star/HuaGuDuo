--[[
Core/Dispel.lua 治疗一键驱散（M6）

职责（只做这一件事）:
  治疗专精 + dispelEnabled 开启时, 把"对队伍/团队成员的可驱散 debuff"提升为最高优先级动作,
  由现有安全按钮按下即施放; 每次按键处理一个目标, 连续按键依次处理下一个。

为什么这样实现(安全边界):
  1. 施法只走现有执行器链路(HuaGuDuoCastButton + 安全片段 bindMsgr/bindAction);
     本模块不碰受保护帧、不写属性、不调 CastSpellByName/CastSpellByID/RunMacro/UseAction。
  2. "动态换目标"由宏条件实现: 每个(法术 × 单位)预生成一行
     "/cast [@partyN,help,nodead] 法术名", 目标由客户端在施放时解析;
     "动态换法术"由执行器既有的安全片段按行写入 spell/macrotext 属性完成。
     这样战斗中换目标+换法术全部落在已验证的安全链路上(不新增 taint 面)。
  3. 行只在"治疗专精 + 开关开启 + 脱战"时注入 APL.ActionList 末尾(并触发执行器重注入);
     默认关闭时本模块对 ActionList / 推荐 / 按键 / HUD 零改动(逐拍 diff=0)。

目标优先级(docs/design/m6-dispel.md §3):
  - 角色 API 可靠(UnitGroupRolesAssigned 能给出 TANK/HEALER/DAMAGER):
      坦克 > 治疗(含自己) > 其他
  - 角色 API 不可靠(接口缺失或全返回 NONE): 明确可复现的兜底顺序
      自己 > 友方当前目标 > 焦点 > 队伍成员(party1..4) / 团队成员(raid1..40) 顺序
  - 同一角色按 GUID 去重(避免 target 与 partyN 指向同一人重复处理)

去重与清理:
  - 已处理目标在 Dispel.DEDUPE 秒内不再被选中(避免同一目标连续空放);
    "已处理"由执行器上报的最近一次施放事件(_justCastID/_justCastAt)确认为本模块的技能名后才记账。
  - 脱战/进战/换目标/目标死亡(UNIT_DIED)清队列。

边界:
  - 不做任何"代打判定": 无 debuff 时 Override 返回 nil, 推荐完全交给 APL。
  - 不改 APL 数据文件; 只在内存里给当前 APL 追加动作行(显式开启才追加)。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.Dispel then return HuaGuDuo.Dispel end

local Compat = HuaGuDuo.Compat
local Engine = HuaGuDuo.Engine
if not (Compat and Engine) then return end

local Dispel = {}
HuaGuDuo.Dispel = Dispel

Dispel.VERSION = 1
--[合成动作行ID段: 避开 APL 自带的治疗单位宏(8380000~)与数据行(<8000000);
-- 执行器按 "id >= 8000000" 走"宏行只看行文本"的宽松判定, 与既有治疗宏行同档]
Dispel.ACTION_BASE = 8900000
--[已处理目标短时间不重复: 1.5s 覆盖一次 GCD, 又不至于把一个"没驱干净"的目标压太久]
Dispel.DEDUPE = 1.5
--[选目标结果缓存: 单次求值要扫全队光环(每人最多 40 条), 每帧全扫会成为新的性能热点;
-- 0.15s 内复用同一结论, UNIT_AURA/成员变化等事件会立刻失效缓存]
Dispel.CACHE_TTL = 0.15

-- ============================================================
-- §0 可替换的探测入口（离线冒烟用；运行时就是四端旧全局, 不做命名空间探测）
-- ============================================================
Dispel.API = {
	UnitExists = function(u) return UnitExists(u) and true or false end,
	UnitIsDeadOrGhost = function(u) return UnitIsDeadOrGhost(u) and true or false end,
	UnitIsConnected = function(u) return UnitIsConnected(u) ~= false end,
	UnitCanAssist = function(a, b)
		if not UnitCanAssist then return true end
		return UnitCanAssist(a, b) and true or false
	end,
	UnitGroupRolesAssigned = function(u)
		if not UnitGroupRolesAssigned then return nil end
		return UnitGroupRolesAssigned(u)
	end,
	UnitGUID = function(u) return UnitGUID(u) end,
	IsInRaid = function() return IsInRaid and IsInRaid() and true or false end,
	GetNumGroupMembers = function() return (GetNumGroupMembers and GetNumGroupMembers()) or 0 end,
}

-- ============================================================
-- §1 专精与法术表
-- ============================================================
-- 只有这些专精会被视为"治疗专精"(与四端实际存在的治疗 APL 一一对应):
-- 泰坦/TBC: 戒律牧/神圣牧/神圣骑/恢复萨/恢复德 ; 熊猫人: 再加织雾武僧
local HEALER_SPEC = {
	["PRIEST:DISCIPLINE"] = true,
	["PRIEST:HOLY"] = true,
	["PALADIN:HOLY"] = true,
	["SHAMAN:RESTORATION"] = true,
	["DRUID:RESTORATION"] = true,
	["MONK:MISTWEAVER"] = true,
}
Dispel.HEALER_SPEC = HEALER_SPEC

function Dispel.IsHealerAPL(key)
	return (type(key) == "string" and HEALER_SPEC[key] == true) or false
end

--[当前专精可用的驱散法术(已按本端已学过滤). 缓存按 专精key+flavor 分片,
-- SPELLS_CHANGED(学新技能/换 rank)时整表失效重算]
local spellCache, spellCacheFlavor = {}, nil
function Dispel.InvalidateSpells()
	spellCache, spellCacheFlavor = {}, nil
end

function Dispel.SpellList(key)
	key = key or (HuaGuDuo.APL and HuaGuDuo.APL.key)
	if type(key) ~= "string" then return {} end
	if spellCacheFlavor ~= Compat.Flavor then
		spellCache, spellCacheFlavor = {}, Compat.Flavor
	end
	local hit = spellCache[key]
	if hit then return hit end
	local out = {}
	local defs = Compat.DispelSpells(key)
	if type(defs) == "table" then
		for _, d in ipairs(defs) do
			local nm = Compat.SpellName(d.id)
			--[双门过滤: 本端没有该法术(名字取不到)或角色没学会 → 跳过.
			-- 这样矩阵里可以同时登记同专精的多条候选, 不会把放不出来的技能推荐出去]
			if type(nm) == "string" and nm ~= "" and Compat.SpellIsKnown(d.id) then
				out[#out + 1] = {
					id = d.id,
					name = nm,
					icon = Compat.SpellIcon(d.id),
					types = d.types,
				}
			end
		end
	end
	spellCache[key] = out
	return out
end

-- ============================================================
-- §2 目标枚举与优先级
-- ============================================================
local UNIT_LIST = { "player", "target", "focus" }
for i = 1, 4 do UNIT_LIST[#UNIT_LIST + 1] = "party" .. i end
for i = 1, 40 do UNIT_LIST[#UNIT_LIST + 1] = "raid" .. i end
Dispel.UNITS = UNIT_LIST

local function roleOf(unit)
	local f = Dispel.API.UnitGroupRolesAssigned
	if not f then return nil end
	local ok, r = pcall(f, unit)
	if ok and type(r) == "string" then return r end
	return nil
end

local function groupUnits(inRaid)
	local list = {}
	if inRaid then
		for i = 1, 40 do list[#list + 1] = "raid" .. i end
	else
		for i = 1, 4 do list[#list + 1] = "party" .. i end
	end
	return list
end

--[角色 API 是否可靠: 只要有一个队伍成员/自己返回了 TANK/HEALER/DAMAGER 就认为可靠;
-- 全返回 NONE(很多客户端在非随机队伍里就是这样)或接口缺失 → 走兜底顺序]
local function rolesReliable(members)
	for _, u in ipairs(members) do
		local r = roleOf(u)
		if r == "TANK" or r == "HEALER" or r == "DAMAGER" then return true end
	end
	return false
end

-- 返回按优先级排好的候选单位(不去重/不判 debuff), 以及角色 API 是否可靠
function Dispel.Candidates()
	local api = Dispel.API
	local inRaid = api.IsInRaid and api.IsInRaid()
	local members = groupUnits(inRaid)
	local reliable = rolesReliable(members)
	local out = {}

	local function push(unit, pri)
		out[#out + 1] = { unit = unit, pri = pri }
	end

	if reliable then
		for _, u in ipairs(members) do
			local r = roleOf(u)
			local pri = 3
			if r == "TANK" then pri = 1
			elseif r == "HEALER" then pri = 2 end
			push(u, pri)
		end
		--[自己永远算在"治疗"档: 治疗专精的玩家本人也是治疗角色, 与坦克/治疗同档优先]
		push("player", 2)
	else
		push("player", 1)
		push("target", 2)
		push("focus", 3)
		for _, u in ipairs(members) do push(u, 4) end
	end

	--[稳定排序: 同优先级保持插入顺序(party1..4 / raid1..40), 保证同一局面每次结论一致]
	for i = 2, #out do
		local cur = out[i]
		local j = i - 1
		while j >= 1 and out[j].pri > cur.pri do
			out[j + 1] = out[j]
			j = j - 1
		end
		out[j + 1] = cur
	end

	--[同一角色可能既是 target 又是 partyN: 按 GUID 去重, 只保留优先级更高的那一条]
	local seen, uniq = {}, {}
	for _, c in ipairs(out) do
		local guid = api.UnitGUID and api.UnitGUID(c.unit) or nil
		local key = (type(guid) == "string" and guid ~= "") and guid or c.unit
		if not seen[key] then
			seen[key] = true
			c.key = key
			uniq[#uniq + 1] = c
		end
	end
	return uniq, reliable
end

-- ============================================================
-- §3 可施放检查(与执行器 rowCastable 同口径, 但提前做, 保证选中的目标真的能放)
-- ============================================================
local function unitAlive(unit)
	local api = Dispel.API
	if not api.UnitExists(unit) then return false end
	if api.UnitIsDeadOrGhost(unit) then return false end
	if api.UnitIsConnected and not api.UnitIsConnected(unit) then return false end
	if api.UnitCanAssist and not api.UnitCanAssist("player", unit) then return false end
	return true
end

function Dispel.CanDispel(unit, spell)
	if not unit or not spell or not spell.types then return false end
	if not unitAlive(unit) then return false end
	if not Engine.hasDispellableDebuff(unit, spell.types) then return false end
	--[射程: 0=超距(不选该目标); nil=该端查不到, 按"不拦"交给宏条件与客户端兜底]
	if Compat.SpellInRange(spell.id, unit) == 0 then return false end
	--[近似视线: UnitIsVisible 为 false 时不选(真机仍可能因遮挡失败, 见设计文档 §6)]
	if Compat.UnitVisible(unit) == false then return false end
	return true
end

-- ============================================================
-- §4 动作行注入(只在 治疗专精 + 开关开 + 脱战 时做)
-- ============================================================
local installed = setmetatable({}, { __mode = "k" })  -- apl -> { rows, n, base, spells }
local nextID = Dispel.ACTION_BASE

function Dispel.Enabled()
	local db = rawget(_G, "HuaGuDuoDB")
	return type(db) == "table" and db.dispelEnabled == true
end

function Dispel.IsInstalled(apl)
	return (apl and installed[apl]) and true or false
end

local function inCombat()
	return (InCombatLockdown and InCombatLockdown()) and true or false
end

function Dispel.Install(apl)
	if type(apl) ~= "table" or type(apl.ActionList) ~= "table" then return false end
	if not Dispel.Enabled() then return false end
	if not Dispel.IsHealerAPL(apl.key) then return false end
	if installed[apl] then return true end
	--[战斗中不注入: 注入必须伴随执行器重注入(写安全片段), 战斗中做会被拦成 ADDON_ACTION_BLOCKED;
	-- 脱战后 Sync 会补做]
	if inCombat() then
		Dispel._deferred = true
		return false
	end
	local spells = Dispel.SpellList(apl.key)
	if #spells == 0 then return false end

	local list = apl.ActionList
	local rows, n = {}, 0
	for _, sp in ipairs(spells) do
		for _, unit in ipairs(UNIT_LIST) do
			nextID = nextID + 1
			--[单行宏: 目标由宏条件在施放时解析(与治疗 APL 的单位宏同一写法);
			-- 不带 /startattack, 驱散不应把玩家带进攻击姿态]
			local text = "/cast [@" .. unit .. ",help,nodead] " .. sp.name
			list[#list + 1] = { nextID, "macro", text, sp.icon }
			rows[sp.id .. ":" .. unit] = nextID
			n = n + 1
		end
	end
	installed[apl] = { rows = rows, n = n, base = #list - n, spells = spells }
	Dispel._deferred = nil
	return true
end

function Dispel.Uninstall(apl)
	local rec = apl and installed[apl]
	if not rec then return false end
	local list = apl.ActionList
	--[只回收本次追加的那一段; 若期间被别的模块追加过行(长度不符), 保留不删并记一条告警,
	-- 宁可留几行不会被推荐的动作, 也不误删别人的行]
	if type(list) == "table" and #list == rec.base + rec.n then
		for i = #list, rec.base + 1, -1 do list[i] = nil end
	else
		Dispel._uninstallWarn = (Dispel._uninstallWarn or 0) + 1
	end
	installed[apl] = nil
	return true
end

-- ============================================================
-- §5 队列/去重状态
-- ============================================================
local processed = {}      -- 角色key(GUID或unit) -> 记账时间
local lastKey, lastRow    -- 最近一次真正推荐出去的(目标, 行ID)
local castSeenAt = 0
local cache = { t = -1, apl = nil }

function Dispel.Reset(reason)
	processed = {}
	lastKey, lastRow = nil, nil
	cache.t, cache.apl = -1, nil
	Dispel._resetReason = reason
end

function Dispel.ProcessedCount()
	local n = 0
	for _ in pairs(processed) do n = n + 1 end
	return n
end

function Dispel.IsProcessed(key)
	return key ~= nil and processed[key] ~= nil
end

--[施放确认: 执行器在 CLEU/施放事件里写 _justCastID/_justCastAt(全局双通道兜底,
-- 四端都有); 只有确认"最近一次施放的就是本模块推荐的那类驱散技能"才记账,
-- 避免把玩家手动放的其它技能误当成驱散成功]
local function noteCast(apl)
	local ex = HuaGuDuo.Executor
	if not ex then return end
	local id, at = ex._justCastID, ex._justCastAt
	if not id or not at or at == castSeenAt then return end
	castSeenAt = at
	if not lastKey or not lastRow then return end
	local rec = apl and installed[apl]
	if not rec then return end
	local nm = Compat.SpellName(id)
	if type(nm) ~= "string" or nm == "" then return end
	for _, sp in ipairs(rec.spells) do
		if sp.name == nm then
			processed[lastKey] = at
			--[记账后必须让选目标缓存失效: 否则下一次求值仍拿"已处理过的那个目标"]
			cache.t, cache.apl = -1, nil
			return
		end
	end
end

-- 选目标缓存失效(光环变化/施放确认/设置变化时调用)
function Dispel.Invalidate()
	cache.t, cache.apl = -1, nil
end

-- ============================================================
-- §6 选择与对外入口
-- ============================================================
local function pickNow(apl, rec)
	local now = GetTime()
	local cands = Dispel.Candidates()
	for _, c in ipairs(cands) do
		local key = c.key or c.unit
		local stamp = processed[key]
		if not (stamp and (now - stamp) < Dispel.DEDUPE) then
			for _, sp in ipairs(rec.spells) do
				local row = rec.rows[sp.id .. ":" .. c.unit]
				if row and Dispel.CanDispel(c.unit, sp) then
					return c.unit, sp.id, row, key
				end
			end
		end
	end
	return nil
end

-- 返回: unit, spellID, rowID, key (无可用目标时全 nil)
function Dispel.Pick(apl)
	apl = apl or HuaGuDuo.APL
	local rec = apl and installed[apl]
	if not rec then return nil end
	local now = GetTime()
	if cache.apl == apl and (now - cache.t) < Dispel.CACHE_TTL then
		return cache.unit, cache.spell, cache.row, cache.key
	end
	local unit, spell, row, key = pickNow(apl, rec)
	cache.apl, cache.t = apl, now
	cache.unit, cache.spell, cache.row, cache.key = unit, spell, row, key
	return unit, spell, row, key
end

--[执行器决策层钩子: 只有本模块已注入且选到目标时才接管推荐, 否则返回 nil(推荐零改动)]
function Dispel.Override(apl)
	apl = apl or HuaGuDuo.APL
	if not Dispel.Enabled() then return nil end
	if not installed[apl] then return nil end
	if Dispel._deferred then
		--[推迟只在战斗中成立; 已经脱战说明重注入已完成(或下一次 Sync 会补), 这里自愈放行]
		if inCombat() then return nil end
		Dispel._deferred = nil
	end
	noteCast(apl)
	local unit, _, row, key = Dispel.Pick(apl)
	lastKey, lastRow = key, row
	if not row then return nil end
	return row
end

--[把"当前专精/当前开关"同步到 APL.ActionList: 状态变化才动, 且注入后必须让执行器重注入,
--否则安全片段里的 ActionList 与 Lua 侧行数不一致(推荐了却按不出)]
function Dispel.Sync()
	local apl = HuaGuDuo.APL
	local ex = HuaGuDuo.Executor
	local want = Dispel.Enabled() and apl and Dispel.IsHealerAPL(apl.key) and true or false
	local changed = false
	if want then
		if not installed[apl] and Dispel.Install(apl) then changed = true end
	elseif apl and installed[apl] then
		Dispel.Uninstall(apl)
		changed = true
	end
	if not changed then return false end
	if ex and ex.reinject then ex.reinject() end
	--[重注入若在战斗中会被推迟; 推迟期间不出推荐(宁可不提示, 也不做按不出的推荐)]
	Dispel._deferred = inCombat() and true or nil
	Dispel.Reset("sync")
	return true
end

function Dispel.Status()
	local apl = HuaGuDuo.APL
	local key = apl and apl.key or "未加载"
	local rec = apl and installed[apl]
	local lines = {}
	lines[#lines + 1] = string.format("花咕朵[驱散] 开关=%s 专精=%s 治疗专精=%s",
		Dispel.Enabled() and "开" or "关", tostring(key),
		Dispel.IsHealerAPL(key) and "是" or "否")
	local spells = Dispel.SpellList(key)
	local names = {}
	for _, sp in ipairs(spells) do
		names[#names + 1] = string.format("%s(%d:%s)", sp.name, sp.id, table.concat(sp.types, "/"))
	end
	lines[#lines + 1] = "   本端驱散法术=" .. (#names > 0 and table.concat(names, ", ") or "无(本端未登记/未学会)")
	lines[#lines + 1] = string.format("   动作行=%s 去重窗口=%.1fs 已记账目标=%d",
		rec and tostring(rec.n) or "未注入", Dispel.DEDUPE, Dispel.ProcessedCount())
	local unit, spell, row, _ = Dispel.Pick(apl)
	if unit then
		lines[#lines + 1] = string.format("   当前选择=%s → %s(行%d)", unit,
			tostring(Compat.SpellName(spell) or spell), row)
	else
		lines[#lines + 1] = "   当前选择=无(目标没有可驱散 debuff / 都在射程外 / 都刚处理过)"
	end
	if Dispel._deferred then
		lines[#lines + 1] = "   状态=注入被推迟(战斗中), 脱战后自动生效"
	end
	return lines
end

-- ============================================================
-- §7 事件: 学新技能/换专精/队伍变化 → 重算; 脱战/进战/换目标/死亡 → 清队列
-- ============================================================
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
ev:RegisterEvent("PLAYER_TALENT_UPDATE")
ev:RegisterEvent("SPELLS_CHANGED")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_TARGET_CHANGED")
ev:RegisterEvent("UNIT_AURA")
ev:RegisterEvent("UNIT_DIED")
ev:SetScript("OnEvent", function(_, event, arg1)
	if event == "UNIT_AURA" then
		--[光环变化只失效选目标缓存; 不重建行(阵容/专精没变)]
		cache.t, cache.apl = -1, nil
		return
	elseif event == "UNIT_DIED" then
		Dispel.Reset("unit_died")
		return
	elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_REGEN_DISABLED" then
		Dispel.Reset(event)
		Dispel.Sync()
		return
	elseif event == "PLAYER_TARGET_CHANGED" then
		Dispel.Reset("target_changed")
		return
	end
	if event == "SPELLS_CHANGED" or event == "PLAYER_TALENT_UPDATE" or event == "PLAYER_SPECIALIZATION_CHANGED" then
		Dispel.InvalidateSpells()
	end
	Dispel.Reset(event)
	Dispel.Sync()
end)

Dispel.eventFrame = ev

return Dispel
