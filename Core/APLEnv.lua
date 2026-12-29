--[[
Core/APLEnv.lua 花咕朵输出助手 - APL 运行环境（M3）

职责（只做三件事）:
  1. 给每个 flavor 一套"按端注册池"：APL 数据文件在文件头 setfenv 到本环境后，
     文件尾的 HuaGuDuo.APLs[CLASS][SPEC] 写入落到该 flavor 自己的池，四端数据互不覆盖。
  2. 补齐客户端缺失的原生 API 名：只有 `_G` 里确实没有的名字才提供 Compat 包装，
     `_G` 有的名字一律原样透传（因此泰坦/燃烧远征/经典旧世的 APL 口径零变化）。
  3. 提供审计：哪些名字走了桥接、哪些名字读了不存在的全局，供 /hgd diag 与实机定位。

边界:
  - 不写 `_G`：所有桥接只存在于环境表里，客户端看不到新全局，不产生 taint。
  - 版本差异只写在 Compat：本文件只做"转发"，不实现任何客户端判定。
  - 环境里的 HuaGuDuo 是只读门面：读回退真表，写除 APLs 外仍落到真表（保持既有语义）。

加载顺序: HuaGuDuo.toc 中排在 Core/Compat.lua 之后、所有 APL_*.lua 之前。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APLEnv then return HuaGuDuo.APLEnv end

local Compat = HuaGuDuo.Compat

--[方案 §8.3: 数据按 flavor 分池; Loader 只把当前端的池挂到 HuaGuDuo.APLs]
local SETS = { "TITAN", "MOP", "TBC", "VANILLA" }

local POOLS = {}
local ENVS = {}

-- 审计: shim=走了桥接的名字, miss=读了 _G 里不存在的名字(拼写/漏实现)
local AUDIT = { shim = {}, miss = {} }
local auditOn = false

function HuaGuDuo.SetAPLEnvAudit(on)
	auditOn = on and true or false
end

function HuaGuDuo.APLEnvAudit()
	local out = {}
	local function dump(t, label)
		local keys = {}
		for k in pairs(t) do keys[#keys + 1] = k end
		table.sort(keys)
		for _, k in ipairs(keys) do out[#out + 1] = label .. k .. "=" .. tostring(t[k]) end
	end
	dump(AUDIT.shim, "桥接:")
	dump(AUDIT.miss, "缺失:")
	return out
end

-- ============================================================
-- §1 缺失 API 桥接表
-- 判定口径: 客户端(本端)没有这个全局才提供; 有就一律不覆盖。
-- 返回口径尽量与"旧全局"一致, 避免 APL 里 select(n, ...) 取位错乱。
-- ============================================================
local function hasGlobal(name)
	return rawget(_G, name) ~= nil
end

local function buildShims()
	local s = {}
	if not Compat then return s end

	-- 法术信息: 旧内核布局 name, rank, icon, castMS, minRange, maxRange, spellID
	if not hasGlobal("GetSpellInfo") then
		s.GetSpellInfo = function(q)
			local name, icon, castMS, minR, maxR, spellID = Compat.SpellInfo(q)
			if not name then return nil end
			return name, nil, icon, castMS, minR, maxR, spellID
		end
	end
	if not hasGlobal("GetSpellName") then
		s.GetSpellName = function(q) return Compat.SpellName(q) end
	end
	if not hasGlobal("GetSpellTexture") then
		s.GetSpellTexture = function(q) return Compat.SpellTexture(q) end
	end
	if not hasGlobal("GetSpellCooldown") then
		-- 注意: 不能缓存成 upvalue —— Compat.WithCooldownMask 的求值期屏蔽走的就是这条路径
		s.GetSpellCooldown = function(q) return Compat.SpellCooldown(q) end
	end
	if not hasGlobal("GetSpellCharges") then
		s.GetSpellCharges = function(q) return Compat.SpellCharges(q) end
	end
	if not hasGlobal("GetSpellPowerCost") then
		s.GetSpellPowerCost = function(q) return Compat.SpellPowerCost(q) end
	end
	if not hasGlobal("IsSpellInRange") then
		s.IsSpellInRange = function(spell, unit) return Compat.SpellInRange(spell, unit) end
	end
	if not hasGlobal("IsSpellKnown") then
		s.IsSpellKnown = function(id) return Compat.SpellIsKnown(id) end
	end
	if not hasGlobal("IsPlayerSpell") then
		s.IsPlayerSpell = function(id) return Compat.SpellIsKnown(id) end
	end
	if not hasGlobal("IsUsableSpell") then
		s.IsUsableSpell = function(id)
			local ok = Compat.IsUsable(id)
			if ok == nil then return true, false end
			return ok, false
		end
	end

	-- 光环: 统一成 10 值归一化元组(name, icon, count, dispelType, duration, expirationTime,
	-- source, isStealable, nameplateShowPersonal, spellId), 与泰坦端已校准的取位一致
	if not hasGlobal("UnitBuff") then
		s.UnitBuff = function(unit, index) return Compat.AuraScan(unit, index, false) end
	end
	if not hasGlobal("UnitDebuff") then
		s.UnitDebuff = function(unit, index) return Compat.AuraScan(unit, index, true) end
	end
	if not hasGlobal("UnitAura") then
		s.UnitAura = function(unit, index, filter)
			local isDebuff = type(filter) == "string" and filter:find("HARMFUL", 1, true) ~= nil
			return Compat.AuraScan(unit, index, isDebuff)
		end
	end

	-- 施法/引导: 旧内核布局, 读条 spellID 在第 9 位, 引导在第 8 位
	if not hasGlobal("UnitCastingInfo") then
		s.UnitCastingInfo = function(unit)
			local name, spellID, startMS, endMS = Compat.CastInfo(unit)
			if not name then return nil end
			return name, "", nil, startMS, endMS, false, nil, false, spellID
		end
	end
	if not hasGlobal("UnitChannelInfo") then
		s.UnitChannelInfo = function(unit)
			local name, spellID, startMS, endMS = Compat.ChannelInfo(unit)
			if not name then return nil end
			return name, "", nil, startMS, endMS, false, false, spellID, false
		end
	end

	-- 物品
	if not hasGlobal("GetItemSpell") then
		s.GetItemSpell = function(itemID) return Compat.ItemSpell(itemID) end
	end
	if not hasGlobal("GetItemCooldown") then
		s.GetItemCooldown = function(itemID) return Compat.ItemCooldown(itemID) end
	end
	if not hasGlobal("GetInventoryItemCooldown") then
		s.GetInventoryItemCooldown = function(unit, slot) return Compat.InventoryCooldown(unit, slot) end
	end

	-- 距离档位
	if not hasGlobal("CheckInteractDistance") then
		s.CheckInteractDistance = function(unit, distIndex)
			local r = Compat.CheckInteractDistance(unit, distIndex)
			return r == true
		end
	end

	-- 天赋页 / 专精
	if not hasGlobal("GetNumTalentTabs") then
		s.GetNumTalentTabs = function(_, _, group) return Compat.TalentNumTabs(group) end
	end
	if not hasGlobal("GetTalentTabInfo") then
		s.GetTalentTabInfo = function(tab, _, _, group) return Compat.TalentTabInfo(tab, group) end
	end
	if not hasGlobal("GetActiveTalentGroup") then
		s.GetActiveTalentGroup = function() return Compat.SpecGroup() or 1 end
	end
	if not hasGlobal("GetNumTalentGroups") then
		s.GetNumTalentGroups = function() return Compat.SpecNumGroups() end
	end
	if not hasGlobal("GetActiveSpecGroup") then
		s.GetActiveSpecGroup = function() return Compat.SpecGroup() or 1 end
	end
	if not hasGlobal("GetSpecialization") then
		s.GetSpecialization = function(_, _, group) return Compat.SpecIndex(group) end
	end
	if not hasGlobal("GetSpecializationInfo") then
		s.GetSpecializationInfo = function(idx) return Compat.SpecInfo(idx) end
	end

	return s
end

local SHIMS = buildShims()
HuaGuDuo.APLEnvShims = SHIMS

-- ============================================================
-- §1.5 旧版 APL 适配门面 HuaGuDuo.Expansion
-- 熊猫人分支的 APL / HealerCore 是按 HGD_Expansion 的写法调用的
-- (HuaGuDuo.Expansion.GetSpellCharges / ParseSpellcastArgs / GetAuraList)。
-- 该模块本身已被 Core/Compat.lua 取代, 这里只提供同名只读门面、全部转发 Compat,
-- 不再引入第二份跨端垫片; 已有 HuaGuDuo.Expansion 时不覆盖(分支自带时以自带为准)。
-- ============================================================
local function buildExpansionFacade()
	if not Compat then return nil end
	local F = {}
	function F.GetSpellInfo(q) return Compat.SpellInfo(q) end
	function F.GetSpellName(q) return Compat.SpellName(q) end
	function F.GetSpellIcon(q) return Compat.SpellIcon(q) end
	function F.GetSpellTexture(q) return Compat.SpellTexture(q) end
	function F.GetCastTime(q) return Compat.SpellCastTime(q) end
	function F.GetSpellCooldown(q) return Compat.SpellCooldown(q) end
	function F.GetSpellCharges(q) return Compat.SpellCharges(q) end
	function F.GetItemCooldown(itemID) return Compat.ItemCooldown(itemID) end
	function F.GetInventoryItemCooldown(unit, slot) return Compat.InventoryCooldown(unit, slot) end
	function F.HasDispellableDebuff(unit, types) return Compat.AuraHasDispellable(unit, types) end
	-- 施法事件参数解析: 旧 APL 只取 spellID, Compat 返回 (spellID, token)
	function F.ParseSpellcastArgs(a1, a2, a3, a4, a5)
		local id = Compat.ParseSpellcast(a1, a2, a3, a4, a5)
		return id
	end
	-- 光环列表(旧 APL 按名字匹配, 例如武僧"醉拳"分级): 记录字段与 C_UnitAuras 的命名对齐
	function F.GetAuraList(unit, isDebuff)
		local out = {}
		for i = 1, 40 do
			local name, icon, count, dtype, dur, exp, src, steal, npp, sid = Compat.AuraScan(unit, i, isDebuff)
			if not name then break end
			out[#out + 1] = {
				name = name, icon = icon, count = count, applications = count,
				dispelName = dtype, duration = dur, expirationTime = exp,
				sourceUnit = src, isStealable = steal, nameplateShowPersonal = npp,
				spellId = sid, spellID = sid,
			}
		end
		return out
	end
	return F
end

HuaGuDuo.Expansion = HuaGuDuo.Expansion or buildExpansionFacade()

-- ============================================================
-- §2 环境
-- ============================================================
-- 常用只读库直接放进环境, 省掉每次全局读取都走 __index:
-- 只放"不会被临时接管"的名字; GetSpellCooldown 这类会被 Compat.WithCooldownMask
-- 临时替换的 API 必须留在 __index 上动态取, 否则求值期屏蔽失效。
local PRESEED = {
	"math", "string", "table", "pairs", "ipairs", "next", "type", "tonumber",
	"tostring", "select", "pcall", "xpcall", "error", "assert", "unpack", "print", "wipe", "bit",
}

local function envIndex(_, k)
	local fn = SHIMS[k]
	if fn ~= nil then
		AUDIT.shim[k] = (AUDIT.shim[k] or 0) + 1
		return fn
	end
	local v = rawget(_G, k)
	if v == nil and auditOn then
		AUDIT.miss[k] = (AUDIT.miss[k] or 0) + 1
	end
	return v
end

-- 环境里的 HuaGuDuo: 读回退真表; 写只有 APL 注册类键留在门面上(APLs/APL/APL_*),
-- 其余照旧落到真表。
-- 为什么 APL_* 必须留本地: 四端数据文件头部都有 `if HuaGuDuo.APL_xxx then return end` 幂等守卫,
-- 且各端沿用同一批别名(如 APL_Elem/APL_Frost)。若这些键写到真表, 先加载的那一端会把自己的对象
-- 留在真表, 后续各端的同名守卫直接 return → 池里缺专精。门面隔离后每个端各自幂等。
local function isAplKey(k)
	if k == "APLs" or k == "APL" then return true end
	return type(k) == "string" and k:sub(1, 4) == "APL_"
end

local function newFacade(pool)
	local f = {}
	rawset(f, "APLs", pool)
	return setmetatable(f, {
		__index = function(_, k) return HuaGuDuo[k] end,
		__newindex = function(t, k, v)
			if isAplKey(k) then
				rawset(t, k, v)
			else
				HuaGuDuo[k] = v
			end
		end,
	})
end

local function newEnv(setName)
	local env = {}
	rawset(env, "HuaGuDuo", newFacade(POOLS[setName]))
	for i = 1, #PRESEED do
		local k = PRESEED[i]
		local v = rawget(_G, k)
		if v ~= nil then rawset(env, k, v) end
	end
	return setmetatable(env, { __index = envIndex })
end

for _, setName in ipairs(SETS) do
	POOLS[setName] = {}
	ENVS[setName] = newEnv(setName)
end

HuaGuDuo.APLPool = POOLS
HuaGuDuo.APLEnv = ENVS

--[自定义导入的 APL 也走同一套桥接: APL_Importer 的沙箱 __index 回退到这里,
-- 而不是直接回退 _G, 保证导入的 APL 与内置 APL 拿到同一份兼容层]
HuaGuDuo.APLEnvBase = setmetatable({}, { __index = envIndex })

return ENVS
