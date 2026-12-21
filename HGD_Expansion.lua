--[[
HGD_Expansion.lua 花咕朵输出助手 - 客户端版本适配层
职责: 集中处理不同客户端(时光服/WotLK 内核 与 熊猫人之谜怀旧服 5.5.4 现代引擎)的 API 差异。
      TOC 中最早加载, 不依赖 Engine/UI。所有 API 使用前做存在性检测, 缺失时走降级路径,
      同一份代码在任意客户端都不因缺失 API 报错。

覆盖点:
  1. 客户端版本识别(GetBuildInfo) → Expansion.isMop / isTitan / isWotLK
  2. 光环查询: 优先 C_UnitAuras.GetAuraDataByIndex 规范化字段, 回退 UnitAura/UnitBuff/UnitDebuff,
     按元组布局自动识别(现代 10 值 layout / WotLK rank 布局), 对外统一输出
     { name, icon, count, dispelType, duration, expirationTime, source, isStealable, nameplateShowPersonal, spellId }
  3. 技能信息: C_Spell.GetSpellInfo(table) → 旧 GetSpellInfo(元组, 自动识别 rank 位)
  4. 冷却/充能: C_Spell.GetSpellCooldown / C_Spell.GetSpellCharges → 旧全局函数
  5. 物品冷却: C_Container / C_Item / GetItemCooldown / GetInventoryItemCooldown
  6. 天赋专精: C_SpecializationInfo / GetSpecialization / GetActiveSpecGroup, 均带兜底
  7. CLEU: CombatLogGetCurrentEventInfo / 事件参数
  8. 法术书枚举: C_SpellBook / 旧 GetSpellBookItem* → 供 Engine 名称桥使用
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.Expansion then return HuaGuDuo.Expansion end

local E = {}
HuaGuDuo.Expansion = E

-- ============================================================
-- 1. 客户端版本识别
-- ============================================================
local build = 0
do
	local ok, _, _, toc = pcall(GetBuildInfo)
	if ok and type(toc) == "number" then build = toc end
end
E.build = build
E.isMop = (build >= 50000 and build < 60000)
E.isTitan = (build >= 38000 and build < 40000)
E.isWotLK = (build >= 30000 and build < 40000)
E.isRetail = (build >= 100000)

-- 现代引擎(C_ 系列命名空间)可用性: 熊猫人怀旧服 5.5.4 为现代引擎, 这些均存在
E.hasCU = (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) ~= nil
E.hasCSpell = (C_Spell and C_Spell.GetSpellInfo) ~= nil
E.hasCSpec = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization) ~= nil
E.hasSpellBook = (C_SpellBook ~= nil)

-- 光环数据是否被标记为 secret(现代部分客户端), 存在性检测, 缺失返回 false
local function aurasAreSecret()
	if C_Secrets and C_Secrets.ShouldAurasBeSecret then
		local ok, v = pcall(C_Secrets.ShouldAurasBeSecret)
		return ok and v or false
	end
	return false
end
E.AurasAreSecret = aurasAreSecret

-- ============================================================
-- 2. 光环查询(规范化 + 帧内缓存)
-- 缓存由 Engine.beginFrame 每帧调用 ResetAuraCache 清空。
-- 每个单位拆 HELP/FARMFUL 两份列表, 每帧每单位只构建一次, 查询 O(n) 但 n 为该单位光环数。
-- ============================================================
local auraCache = {}
function E.ResetAuraCache()
	auraCache = {}
end

local normName do
	local cache = {}
	normName = function(n)
		if not n then return "" end
		local c = cache[n]
		if c then return c end
		c = (n:gsub("[%s%p%c]", "")):lower()
		cache[n] = c
		return c
	end
end

-- 统一构建一条光环记录
local function makeRecord(name, icon, count, dtype, duration, exp, source, steal, npp, spellId)
	if not name then return nil end
	local c = tonumber(count)
	if not c or c <= 0 then c = 1 end
	return {
		name = name,
		icon = icon,
		count = c,
		dispelType = dtype,
		duration = tonumber(duration) or 0,
		expirationTime = tonumber(exp) or 0,
		source = source,
		isStealable = steal,
		nameplateShowPersonal = npp,
		spellId = tonumber(spellId) or 0,
	}
end

-- 旧式元组布局识别: 现代(名, 图标, 层数, 驱散, 时长, 到期, 来源, 可偷, 名牌, spellId)
-- vs WotLK(名, rank, 图标, 层数, 驱散, 时长, 到期, 来源, 可偷, 名牌, spellId)
local legacyLayout = nil -- nil=未探测, "modern" / "wotlk"
local function detectLegacyLayout()
	if legacyLayout then return legacyLayout end
	local fn = UnitAura or UnitBuff
	if not fn then legacyLayout = "modern"; return legacyLayout end
	local ok, n, v2 = pcall(fn, "player", 1, "HELPFUL")
	if ok and n then
		if type(v2) == "string" and v2:find("Interface\\", 1, true) then
			legacyLayout = "modern"
		else
			legacyLayout = "wotlk"
		end
	else
		-- 没有光环无法探测, 默认按本层判定的客户端版本推断
		legacyLayout = E.isWotLK and not E.isMop and "wotlk" or "modern"
	end
	return legacyLayout
end

local function unpackModern(fn, unit, i, filter)
	local name, icon, count, dtype, dur, exp, src, steal, npp, sid = fn(unit, i, filter)
	return makeRecord(name, icon, count, dtype, dur, exp, src, steal, npp, sid)
end

local function unpackWotlk(fn, unit, i, filter)
	local name, rank, icon, count, dtype, dur, exp, src, steal, npp, sid = fn(unit, i, filter)
	-- 少数内核把 spellId 放在第 10 位, 第 11 位是布尔标记; 两个位置都尝试
	if type(sid) ~= "number" then sid = npp end
	return makeRecord(name, icon, count, dtype, dur, exp, src, steal, nil, sid)
end

local function buildList(unit, isDebuff)
	local list = {}
	if not UnitExists or not UnitExists(unit) then return list end
	local filter = isDebuff and "HARMFUL" or "HELPFUL"

	-- 路径 A: 现代 C_UnitAuras(熊猫人怀旧服首选), 字段命名稳定, 不受元组 layout 影响
	if E.hasCU then
		if aurasAreSecret() then return list end
		for i = 1, 255 do
			local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
			if not ok or not a then break end
			local rec = makeRecord(a.name, a.icon, a.applications or a.charges or a.count,
				a.dispelName, a.duration, a.expirationTime, a.sourceUnit,
				a.isStealable, a.nameplateShowPersonal, a.spellId or a.sourceSpellId)
			if rec then list[#list + 1] = rec end
		end
		return list
	end

	-- 路径 B: UnitAura/UnitBuff/UnitDebuff 元组
	local fn = UnitAura
	if not fn then fn = isDebuff and UnitDebuff or UnitBuff end
	if not fn then return list end
	local layout = detectLegacyLayout()
	local unpackOne = layout == "wotlk" and unpackWotlk or unpackModern
	for i = 1, 255 do
		local ok, rec = pcall(function() return unpackOne(fn, unit, i, filter) end)
		if not ok or not rec then break end
		list[#list + 1] = rec
	end
	return list
end

local function getList(unit, isDebuff)
	local c = auraCache[unit]
	if not c then
		c = {}
		auraCache[unit] = c
	end
	local key = isDebuff and 2 or 1
	local list = c[key]
	if not list then
		list = buildList(unit, isDebuff)
		c[key] = list
	end
	return list
end

-- 按名/ID查找并返回规范化记录表(供 AuraQuery 桥接返回完整元组); 未命中返回 nil
function E.FindAuraRecord(unit, spell, filter, isDebuff)
	if not unit or not spell or not UnitExists or not UnitExists(unit) then return nil end
	local list = getList(unit, isDebuff)
	if not list or #list == 0 then return nil end

	local wantPlayer = filter and filter:find("PLAYER", 1, true) ~= nil
	local isNum = type(spell) == "number"
	local targetNorm = ""
	if not isNum then
		targetNorm = normName(spell)
	else
		local nm = E.GetSpellName(spell)
		if nm then targetNorm = normName(nm) end
	end

	for i = 1, #list do
		local r = list[i]
		local hit = (isNum and r.spellId == spell)
			or (targetNorm ~= "" and normName(r.name) == targetNorm)
		if hit then
			local srcOK = (not wantPlayer) or (not r.source) or UnitIsUnit("player", r.source)
			if srcOK then return r end
		end
	end
	return nil
end

-- 供外部(AuraQuery/APL)按名或 ID 查找, 返回 [剩余秒数, 层数] 或 nil
-- wantPlayer: filter 含 "PLAYER" 时只保留玩家本人施放的光环
function E.FindAura(unit, spell, filter, isDebuff)
	local r = E.FindAuraRecord(unit, spell, filter, isDebuff)
	if not r then return nil end
	if r.duration == 0 or r.expirationTime <= 0 then
		return 999, r.count
	end
	local remain = r.expirationTime - GetTime()
	if remain < 0 then remain = 0 end
	return remain, r.count
end

-- 返回指定单位的全部光环记录(只读, 勿修改)
function E.GetAuraList(unit, isDebuff)
	return getList(unit, isDebuff)
end

-- 是否存在指定驱散类型的 debuff
function E.HasDispellableDebuff(unit, types)
	if not unit or not types then return false end
	local list = getList(unit, true)
	for i = 1, #list do
		local dt = list[i].dispelType
		if dt then
			for _, t in ipairs(types) do
				if dt == t then return true end
			end
		end
	end
	return false
end

-- ============================================================
-- 3. 技能信息
-- 统一返回: name, icon, castTime(毫秒), minRange, maxRange, spellID
-- ============================================================
local spellInfoCache = {}
function E.GetSpellInfo(query)
	if query == nil then return nil end
	local key = tostring(query)
	local c = spellInfoCache[key]
	if c ~= nil then
		if c == false then return nil end
		return c.name, c.icon, c.castTime, c.minRange, c.maxRange, c.spellID
	end

	local name, icon, castTime, minRange, maxRange, spellID
	if E.hasCSpell then
		local ok, info = pcall(C_Spell.GetSpellInfo, query)
		if ok and info then
			name = info.name
			icon = info.iconID or info.originalIconID
			castTime = info.castTime
			minRange = info.minRange
			maxRange = info.maxRange
			spellID = info.spellID
		end
	end

	if not name and GetSpellInfo then
		local ok, a, b, c, d, e, f, g = pcall(GetSpellInfo, query)
		if ok and a then
			name = a
			-- 布局识别: 图标路径出现在第 2 位 = 无 rank 布局; 出现在第 3 位 = 标准 rank 布局
			if type(b) == "string" and b:find("Interface\\", 1, true) then
				icon, castTime, minRange, maxRange, spellID = b, c, d, e, f
			else
				icon, castTime, minRange, maxRange, spellID = c, d, e, f, g
			end
		end
	end

	if not name then
		spellInfoCache[key] = false
		return nil
	end
	local rec = {
		name = name, icon = icon, castTime = tonumber(castTime) or 0,
		minRange = tonumber(minRange) or 0, maxRange = tonumber(maxRange) or 0,
		spellID = tonumber(spellID) or (type(query) == "number" and query or 0),
	}
	spellInfoCache[key] = rec
	return rec.name, rec.icon, rec.castTime, rec.minRange, rec.maxRange, rec.spellID
end

function E.GetSpellName(query)
	local n = E.GetSpellInfo(query)
	return n
end

function E.GetSpellIcon(query)
	local _, icon = E.GetSpellInfo(query)
	return icon
end

-- 施法时间(秒), 客户端返回值已含天赋/急速修正(与插件其余链路口径一致)
function E.GetCastTime(query)
	local _, _, ct = E.GetSpellInfo(query)
	ct = tonumber(ct) or 0
	if ct <= 0 then return 0 end
	return ct / 1000
end

-- 技能纹理: 现代返回 fileID, 旧返回路径串; SetTexture 两者都能吃
function E.GetSpellTexture(query)
	if C_Spell and C_Spell.GetSpellTexture then
		local ok, tex = pcall(C_Spell.GetSpellTexture, query)
		if ok and tex then return tex end
	end
	if GetSpellTexture then
		local ok, tex = pcall(GetSpellTexture, query)
		if ok and tex then return tex end
	end
	return E.GetSpellIcon(query)
end

-- ============================================================
-- 4. 冷却 / 充能
-- ============================================================
-- 返回 start, duration, enabled; 查询失败返回 0,0,1
function E.GetSpellCooldown(query)
	if C_Spell and C_Spell.GetSpellCooldown then
		local ok, info = pcall(C_Spell.GetSpellCooldown, query)
		if ok and info then
			return tonumber(info.startTime) or 0, tonumber(info.duration) or 0, info.isEnabled
		end
	end
	if GetSpellCooldown then
		local ok, s, d, en = pcall(GetSpellCooldown, query)
		if ok then return tonumber(s) or 0, tonumber(d) or 0, en end
	end
	return 0, 0, 1
end

-- 返回 currentCharges, maxCharges, cooldownStartTime, cooldownDuration, chargeModRate
-- 无充能机制返回 0,0,start,duration,1
function E.GetSpellCharges(query)
	if C_Spell and C_Spell.GetSpellCharges then
		local ok, info = pcall(C_Spell.GetSpellCharges, query)
		if ok and info then
			return tonumber(info.currentCharges) or 0,
				tonumber(info.maxCharges) or 0,
				tonumber(info.cooldownStartTime) or 0,
				tonumber(info.cooldownDuration) or 0,
				tonumber(info.chargeModRate) or 1
		end
	end
	if GetSpellCharges then
		local ok, cur, maxc, s, d, rate = pcall(GetSpellCharges, query)
		if ok and cur then return cur, maxc, s, d, rate end
	end
	local s, d = E.GetSpellCooldown(query)
	return 0, 0, s, d, 1
end

-- 物品冷却: 返回 start, duration, enabled
function E.GetItemCooldown(itemID)
	if C_Container and C_Container.GetItemCooldown then
		local ok, s, d, en = pcall(C_Container.GetItemCooldown, itemID)
		if ok then return tonumber(s) or 0, tonumber(d) or 0, en end
	end
	if C_Item and C_Item.GetItemCooldown then
		local ok, s, d, en = pcall(C_Item.GetItemCooldown, itemID)
		if ok then return tonumber(s) or 0, tonumber(d) or 0, en end
	end
	if GetItemCooldown then
		local ok, s, d, en = pcall(GetItemCooldown, itemID)
		if ok then return tonumber(s) or 0, tonumber(d) or 0, en end
	end
	return 0, 0, 1
end

-- 装备槽冷却: 返回 start, duration, enabled
function E.GetInventoryItemCooldown(unit, slot)
	if GetInventoryItemCooldown then
		local ok, s, d, en = pcall(GetInventoryItemCooldown, unit or "player", slot)
		if ok then return tonumber(s) or 0, tonumber(d) or 0, en end
	end
	return 0, 0, 1
end

-- ============================================================
-- 5. 天赋 / 专精识别
-- 5.x 有 GetSpecialization; 时光服无此 API, 由 APL_Loader 的技能书兜底识别
-- ============================================================
function E.GetSpecIndex()
	local f = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization) or GetSpecialization
	if not f then return nil end
	local ok, idx = pcall(f)
	if ok and type(idx) == "number" and idx > 0 then return idx end
	return nil
end

-- 返回 specID, name, description, icon, role, primaryStat
function E.GetSpecInfo(idx)
	local f = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo) or GetSpecializationInfo
	if not f or not idx then return nil end
	local ok, specID, name, desc, icon, role, primaryStat = pcall(f, idx)
	if ok and specID then
		return tonumber(specID), name, desc, icon, role, primaryStat
	end
	return nil
end

function E.GetActiveSpecGroup()
	local f = (C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup) or GetActiveSpecGroup
	if not f then return nil end
	local ok, g = pcall(f)
	if ok and type(g) == "number" then return g end
	return nil
end

function E.GetNumSpecGroups()
	if C_SpecializationInfo and C_SpecializationInfo.GetNumSpecGroups then
		local ok, n = pcall(C_SpecializationInfo.GetNumSpecGroups)
		if ok and type(n) == "number" then return n end
	end
	if GetNumSpecGroups then
		local ok, n = pcall(GetNumSpecGroups)
		if ok and type(n) == "number" then return n end
	end
	return 1
end

-- 专精 ID → 角色(坦克/治疗/输出), 静态兜底表; 运行时优先用 GetSpecInfo 返回值
E.SPEC_ROLE = {
	-- 死亡骑士
	[250] = "TANK", [251] = "DAMAGER", [252] = "DAMAGER",
	-- 德鲁伊
	[102] = "DAMAGER", [103] = "DAMAGER", [104] = "TANK", [105] = "HEALER",
	-- 猎人
	[253] = "DAMAGER", [254] = "DAMAGER", [255] = "DAMAGER",
	-- 法师
	[62] = "DAMAGER", [63] = "DAMAGER", [64] = "DAMAGER",
	-- 武僧
	[268] = "TANK", [269] = "DAMAGER", [270] = "HEALER",
	-- 圣骑士
	[65] = "HEALER", [66] = "TANK", [70] = "DAMAGER",
	-- 牧师
	[256] = "HEALER", [257] = "HEALER", [258] = "DAMAGER",
	-- 盗贼
	[259] = "DAMAGER", [260] = "DAMAGER", [261] = "DAMAGER",
	-- 萨满
	[262] = "DAMAGER", [263] = "DAMAGER", [264] = "HEALER",
	-- 术士
	[265] = "DAMAGER", [266] = "DAMAGER", [267] = "DAMAGER",
	-- 战士
	[71] = "DAMAGER", [72] = "DAMAGER", [73] = "TANK",
}

function E.GetSpecRole(specID)
	specID = tonumber(specID)
	if not specID then return nil end
	return E.SPEC_ROLE[specID]
end

-- 专精 ID → 插件 APL key (CLASS:SPEC), 抽出来集中维护
E.SPEC_KEY_BY_ID = {
	[250] = "DEATHKNIGHT:BLOOD", [251] = "DEATHKNIGHT:FROST", [252] = "DEATHKNIGHT:UNHOLY",
	[102] = "DRUID:BALANCE", [103] = "DRUID:FERAL", [104] = "DRUID:GUARDIAN", [105] = "DRUID:RESTORATION",
	[253] = "HUNTER:BEASTMASTERY", [254] = "HUNTER:MARKSMANSHIP", [255] = "HUNTER:SURVIVAL",
	[62] = "MAGE:ARCANE", [63] = "MAGE:FIRE", [64] = "MAGE:FROST",
	[268] = "MONK:BREWMASTER", [269] = "MONK:WINDWALKER", [270] = "MONK:MISTWEAVER",
	[65] = "PALADIN:HOLY", [66] = "PALADIN:PROTECTION", [70] = "PALADIN:RETRIBUTION",
	[256] = "PRIEST:DISCIPLINE", [257] = "PRIEST:HOLY", [258] = "PRIEST:SHADOW",
	[259] = "ROGUE:ASSASSINATION", [260] = "ROGUE:COMBAT", [261] = "ROGUE:SUBTLETY",
	[262] = "SHAMAN:ELEMENTAL", [263] = "SHAMAN:ENHANCEMENT", [264] = "SHAMAN:RESTORATION",
	[265] = "WARLOCK:AFFLICTION", [266] = "WARLOCK:DEMONOLOGY", [267] = "WARLOCK:DESTRUCTION",
	[71] = "WARRIOR:ARMS", [72] = "WARRIOR:FURY", [73] = "WARRIOR:PROTECTION",
}

function E.GetSpecKeyByID(specID)
	return E.SPEC_KEY_BY_ID[tonumber(specID) or -1]
end

-- ============================================================
-- 6. CLEU 参数
-- 现代客户端 CLEU 不再把参数放进事件回调, 必须调 CombatLogGetCurrentEventInfo
-- ============================================================
function E.GetCombatLogInfo()
	if CombatLogGetCurrentEventInfo then
		return CombatLogGetCurrentEventInfo()
	end
	return nil
end

-- ============================================================
-- 6.5 UNIT_SPELLCAST_* 事件参数解析(版本差异集中处理)
-- 现代客户端(熊猫人 5.5.4): (unit, castGUID, spellID)
-- 旧客户端(时光服 3.3.5):  (unit, spellName, rank, lineID, spellID)
-- 返回 spellID(number|nil), castToken(string|number|nil)
-- 说明: 两种签名第3位类型不同(现代=number/旧版=rank字符串), 以此为分流依据;
-- 任一签名缺失字段时返回 nil 而不抛错, 调用方自行兜底。
-- ============================================================
function E.ParseSpellcastArgs(a1, a2, a3, a4, a5)
	if type(a2) == "string" and type(a3) == "number" then
		return a3, a2
	end
	local spellID
	if type(a5) == "number" then spellID = a5
	elseif type(a4) == "number" then spellID = a4 end
	local tok
	if type(a4) == "string" or type(a4) == "number" then tok = a4
	elseif type(a2) == "string" then tok = a2 end
	return spellID, tok
end

-- ============================================================
-- 7. 法术书枚举(名称 → 已学法术ID), 供 Engine 名称桥使用
-- 优先 C_SpellBook, 回退旧 GetSpellTabInfo/GetSpellBookItemName; 都缺失时返回空表
-- ============================================================
local function recordEntry(idx, name, ...)
	if type(name) ~= "string" or name == "" then return end
	local best
	for i = 1, select("#", ...) do
		local v = select(i, ...)
		if type(v) == "number" and v > 0 and v < 1000000 then best = v end
	end
	if best then idx[name] = best end
end

function E.EnumerateSpellBook()
	local idx = {}
	local bookType = BOOKTYPE_SPELL or "spell"

	-- 路径 A: 现代 C_SpellBook(熊猫人怀旧服)
	if C_SpellBook then
		local ok = pcall(function()
			local sbInfo = C_SpellBook.GetSpellBookItemInfo
			local sbName = C_SpellBook.GetSpellBookItemName
			if not sbName then return end
			for slot = 1, 2048 do
				local okInfo, info
				if sbInfo then okInfo, info = pcall(sbInfo, slot, bookType) end
				if not sbInfo or (okInfo and info and info.itemType ~= nil and info.itemType ~= "SPELL") then
					-- 跳过空槽/非法术条目(Flyout/宠物等)
					if info and info.actionID and type(info.actionID) == "number" and info.itemType == "SPELL" then
						local okN, nm = pcall(sbName, slot, bookType)
						if okN and nm then recordEntry(idx, nm, info.actionID) end
					elseif not info then
						-- 继续扫描, 个别客户端槽位不从 1 连续
					end
				elseif info and info.itemType == "SPELL" and info.actionID then
					local okN, nm = pcall(sbName, slot, bookType)
					if okN and nm then recordEntry(idx, nm, info.actionID) end
				end
			end
		end)
		if ok and next(idx) then return idx end
	end

	-- 路径 B: 旧三件套(GetNumSpellTabs/GetSpellTabInfo/GetSpellBookItemName)
	if GetNumSpellTabs and GetSpellTabInfo and GetSpellBookItemName then
		pcall(function()
			local numTabs = GetNumSpellTabs() or 0
			for i = 1, numTabs do
				local _, _, offset, numSlots = GetSpellTabInfo(i)
				for j = 1, (numSlots or 0) do
					local slotIndex = (offset or 0) + j
					local nm, a, b = GetSpellBookItemName(slotIndex, bookType)
					recordEntry(idx, nm, a, b)
				end
			end
		end)
	end

	return idx
end

-- ============================================================
-- 8. 技能是否已学(跨版本级联)
-- C_SpellBook.IsSpellKnown → IsPlayerSpell → 旧 IsSpellKnown
-- ============================================================
function E.IsSpellKnown(spellID)
	if not spellID then return false end
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, v = pcall(C_SpellBook.IsSpellKnown, spellID)
		if ok and v ~= nil then return v and true or false end
	end
	if IsPlayerSpell then
		local ok, v = pcall(IsPlayerSpell, spellID)
		if ok and v ~= nil then return v and true or false end
	end
	if IsSpellKnown then
		local ok, v = pcall(IsSpellKnown, spellID)
		if ok and v ~= nil then return v and true or false end
	end
	return false
end

-- ============================================================
-- 9. 类别
-- ============================================================
function E.GetClassToken()
	if UnitClassBase then
		local ok, token = pcall(UnitClassBase, "player")
		if ok and token then return token end
	end
	if UnitClass then
		local ok, _, token = pcall(UnitClass, "player")
		if ok and token then return token end
	end
	return nil
end

-- 提供与 Engine.getCastTime 一致的毫秒转秒口径
E.version = 1

-- ============================================================
-- 10. 全局 API 兜底垫片
-- 仅在客户端缺失对应全局时安装, 不覆盖原生实现; 保证插件内大量直接调用
-- (APL/UI/Executor 直接写 GetSpellInfo / UnitBuff / GetSpellCooldown) 在熊猫人现代引擎下不报错
-- ============================================================
if not GetSpellInfo and C_Spell and C_Spell.GetSpellInfo then
	GetSpellInfo = function(query)
		local ok, info = pcall(C_Spell.GetSpellInfo, query)
		if not ok or not info then return nil end
		return info.name, nil, info.iconID or info.originalIconID, info.castTime or 0,
			info.minRange or 0, info.maxRange or 0, info.spellID
	end
end
if not GetSpellTexture and C_Spell and C_Spell.GetSpellTexture then
	GetSpellTexture = function(query)
		local ok, tex = pcall(C_Spell.GetSpellTexture, query)
		if ok then return tex end
		return nil
	end
end
if not GetSpellName and C_Spell and C_Spell.GetSpellName then
	GetSpellName = function(query)
		local ok, n = pcall(C_Spell.GetSpellName, query)
		if ok then return n end
		return nil
	end
end
if not GetSpellCooldown and C_Spell and C_Spell.GetSpellCooldown then
	GetSpellCooldown = function(query)
		local ok, info = pcall(C_Spell.GetSpellCooldown, query)
		if not ok or not info then return 0, 0, 1 end
		return info.startTime or 0, info.duration or 0, info.isEnabled
	end
end
if not GetSpellCharges and C_Spell and C_Spell.GetSpellCharges then
	GetSpellCharges = function(query)
		local ok, info = pcall(C_Spell.GetSpellCharges, query)
		if not ok or not info then return nil end
		return info.currentCharges, info.maxCharges, info.cooldownStartTime, info.cooldownDuration, info.chargeModRate
	end
end
if not IsSpellKnown then
	IsSpellKnown = function(id) return E.IsSpellKnown(id) end
end
if not IsPlayerSpell and IsSpellKnown then
	IsPlayerSpell = function(id) return E.IsSpellKnown(id) end
end
if not GetItemCooldown then
	if C_Container and C_Container.GetItemCooldown then
		GetItemCooldown = function(itemID)
			local ok, s, d, en = pcall(C_Container.GetItemCooldown, itemID)
			if ok then return s, d, en end
			return 0, 0, 1
		end
	elseif C_Item and C_Item.GetItemCooldown then
		GetItemCooldown = function(itemID)
			local ok, s, d, en = pcall(C_Item.GetItemCooldown, itemID)
			if ok then return s, d, en end
			return 0, 0, 1
		end
	end
end
if not GetItemSpell and C_Item and C_Item.GetItemSpell then
	GetItemSpell = function(itemID)
		local ok, a, b = pcall(C_Item.GetItemSpell, itemID)
		if not ok then return nil end
		if type(a) == "table" then a = a.name or a.spellName end
		if type(a) == "string" then return a, b end
		return nil, a
	end
end
if not GetContainerItemInfo and C_Container and C_Container.GetContainerItemInfo then
	GetContainerItemInfo = function(bag, slot)
		local ok, i = pcall(C_Container.GetContainerItemInfo, bag, slot)
		if not ok or not i then return nil end
		return i.iconFileID, i.stackCount, i.isLocked, i.quality, i.isReadable,
			i.hasLoot, i.hyperlink, i.isFiltered, i.hasNoValue, i.itemID
	end
end
if not GetContainerNumSlots and C_Container and C_Container.GetContainerNumSlots then
	GetContainerNumSlots = function(bag)
		local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
		if ok then return n or 0 end
		return 0
	end
end
if not GetSpecialization and C_SpecializationInfo and C_SpecializationInfo.GetSpecialization then
	GetSpecialization = function(...)
		local ok, idx = pcall(C_SpecializationInfo.GetSpecialization, ...)
		if ok then return idx end
		return nil
	end
end
if not GetSpecializationInfo and C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo then
	GetSpecializationInfo = function(...)
		local ok, specID = pcall(C_SpecializationInfo.GetSpecializationInfo, ...)
		if ok then return specID end
		return nil
	end
end
if not GetActiveSpecGroup and C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup then
	GetActiveSpecGroup = function(...)
		local ok, g = pcall(C_SpecializationInfo.GetActiveSpecGroup, ...)
		if ok then return g end
		return 1
	end
end

-- 光环三件套: 仅在全局缺失时用 C_UnitAuras 构造现代 10 值元组
if (not UnitAura or not UnitBuff or not UnitDebuff) and E.hasCU then
	UnitAura = function(unit, index, filter)
		local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, index, filter)
		if not ok or not a then return nil end
		return a.name, a.icon, a.applications, a.dispelName, a.duration, a.expirationTime,
			a.sourceUnit, a.isStealable, a.nameplateShowPersonal, a.spellId
	end
	if not UnitBuff then
		UnitBuff = function(unit, index, filter)
			return UnitAura(unit, index, filter and (filter .. "|HELPFUL") or "HELPFUL")
		end
	end
	if not UnitDebuff then
		UnitDebuff = function(unit, index, filter)
			return UnitAura(unit, index, filter and (filter .. "|HARMFUL") or "HARMFUL")
		end
	end
end

return E
