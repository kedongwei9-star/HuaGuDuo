--[[
tools/compat_smoke.lua  Core/Compat.lua 离线冒烟测试

用途: 在没有游戏的机器上验证兼容层 "四端各自加载、逐条降级" 的行为,
      作为 M1 验证门之一（另一道是 tools/check_flavor_discipline.js 的层级纪律检查）。

用法:
  COMPAT_PROFILE=titan|lua tools/compat_smoke.lua
  COMPAT_PROFILE=mop    lua tools/compat_smoke.lua
  COMPAT_PROFILE=tbc    lua tools/compat_smoke.lua
  COMPAT_PROFILE=vanilla lua tools/compat_smoke.lua

  也可直接传参: lua tools/compat_smoke.lua mop

说明: 每个档位用一套桩 API 复刻该端基线的真实形态（元组布局、命名空间有无、返回值个数）,
      然后断言兼容层输出与预期一致; 不做任何网络/文件依赖。
      仅用 Lua 5.1 语法子集, 便于 5.1/5.4 任意解释器跑。
]]

local profile = os.getenv("COMPAT_PROFILE") or (arg and arg[1]) or "titan"

-- ---------------------------------------------------------------- 断言工具
local pass, fail = 0, 0
local function ok(cond, msg)
	if cond then
		pass = pass + 1
	else
		fail = fail + 1
		print("  FAIL " .. msg)
	end
end
local function eq(got, want, msg)
	ok(got == want, string.format("%s (得到 %s, 期望 %s)", msg, tostring(got), tostring(want)))
end

-- ---------------------------------------------------------------- 桩 API
local SPELL = {
	[133] = { name = "火球术", icon = "Interface\\Icons\\Spell_Fire_FlameBolt", cast = 3500, min = 0, max = 35, known = true },
	[116] = { name = "寒冰箭", icon = "Interface\\Icons\\Spell_Frost_FrostBolt02", cast = 2500, min = 0, max = 30, known = true },
	[6603] = { name = "攻击", icon = "Interface\\Icons\\Ability_Melee01", cast = 0, min = 0, max = 5, known = true },
}

local buffs = {
	{ name = "奥术智慧", icon = "Interface\\Icons\\Spell_Holy_MagicalSentry", count = 1, dtype = nil, dur = 1800, exp = 1800, src = "player", sid = 1459 },
	{ name = "冰霜屏障", icon = "Interface\\Icons\\Spell_Frost_FrostShield", count = 2, dtype = "Magic", dur = 60, exp = 60, src = "player", sid = 11426 },
}
local debuffs = {
	{ name = "深冬之寒", icon = "Interface\\Icons\\Spell_Frost_ChillingBlast", count = 5, dtype = "Magic", dur = 15, exp = 15, src = "player", sid = 12579 },
}

local T = {}

-- 各端 GetSpellInfo 的返回布局: flat=无 rank 位, rank=第 2 位是 rank 字符串
local function getSpellInfoFlat(q)
	local s = SPELL[tonumber(q) or 0]
	if not s then return nil end
	return s.name, s.icon, s.cast, s.min, s.max, tonumber(q)
end
local function getSpellInfoRank(q)
	local s = SPELL[tonumber(q) or 0]
	if not s then return nil end
	return s.name, "Rank 3", s.icon, s.cast, s.min, s.max, tonumber(q)
end

local function auraFlat(list, unit, i, filter)
	local e = list[tonumber(i) or 0]
	if not e then return nil end
	return e.name, e.icon, e.count, e.dtype, e.dur, e.exp, e.src, false, false, e.sid
end
local function auraRank(list, unit, i, filter)
	local e = list[tonumber(i) or 0]
	if not e then return nil end
	return e.name, "Rank 3", e.icon, e.count, e.dtype, e.dur, e.exp, e.src, false, false, e.sid
end

local function installCommon()
	GetTime = function() return 1000 end
	UnitExists = function() return true end
	UnitClass = function() return "Mage", "MAGE" end
	UnitClassBase = function() return "MAGE" end
	IsSpellKnown = function(id) local s = SPELL[tonumber(id) or 0]; return s and s.known or false end
	GetSpellTexture = function(q) return "Interface\\Icons\\Spell_Frost_FrostBolt02" end
	GetItemCooldown = function(id) return 0, 0, 1 end
	GetInventoryItemCooldown = function(unit, slot) return 7, 45, 1 end
	GetNumTalentTabs = function() return 3 end
	GetTalentTabInfo = function(tab)
		local names = { "奥术", "火焰", "冰霜" }
		return 100 + tab, names[tab] or "", "desc", "icon", tab == 3 and 56 or 5
	end
	GetActiveTalentGroup = function() return 1 end
	-- 距离桩: 目标在 11 码 → 档位 3(9.9) 不过, 档位 2(11.1) 过, 期望 Range=11
	CheckInteractDistance = function(unit, dist) return dist == 2 end
	-- 施法桩: 读条 spellID 在第 9 位, 引导 spellID 在第 8 位(第9位是 isEmpowered)
	UnitCastingInfo = function(unit)
		return "寒冰箭", "", "Interface\\Icons\\x", 1000, 3500, false, "cast-1", false, 116
	end
	UnitChannelInfo = function(unit)
		return "奥术飞弹", "", "Interface\\Icons\\x", 1000, 4000, false, false, 5143, false
	end
	--[M2 假设(待实机回填): 射程/可施放/资源成本三件套在四端基线代码里都是直调的旧全局]
	IsSpellInRange = function(spell, unit)
		local id = tonumber(spell)
		if id == 116 then return 1 end
		if id == 133 then return 0 end
		return nil
	end
	IsUsableSpell = function(id) return tonumber(id) ~= 133 end
	GetSpellPowerCost = function(id)
		if tonumber(id) == 133 then return { { type = 0, cost = 100 } } end
		return {}
	end
	BOOKTYPE_SPELL = "spell"
end

-- ---------------------------------------------------------------- 四端档位
local PROFILES = {}

-- 泰坦 3.80.2: C_ 命名空间 + 原生 UnitAura(现行 10 值布局)
PROFILES.titan = function()
	installCommon()
	GetBuildInfo = function() return "3.80.2", "38002", "Nov 2025", 38002 end
	WOW_PROJECT_ID = 11
	UnitAura = function(unit, i, filter)
		local l = (type(filter) == "string" and filter:find("HARMFUL", 1, true)) and debuffs or buffs
		return auraFlat(l, unit, i, filter)
	end
	UnitBuff = function(unit, i) return auraFlat(buffs, unit, i) end
	UnitDebuff = function(unit, i) return auraFlat(debuffs, unit, i) end
	C_Spell = {
		GetSpellInfo = function(q)
			local s = SPELL[tonumber(q) or 0]
			if not s then return nil end
			return { name = s.name, iconID = s.icon, castTime = s.cast, minRange = s.min, maxRange = s.max, spellID = tonumber(q) }
		end,
		GetSpellCooldown = function(q) return { startTime = 10, duration = 6, isEnabled = true } end,
		GetSpellTexture = function(q) return 136071 end,
	}
	--[泰坦端 C_UnitAuras 存在但语义与正式服不一致(Engine.lua 已实证并禁用), 桩故意返回错数据:
	-- 兼容层必须仍优先走原生 UnitAura 元组, 若误用命名空间本档位的断言会失败]
	C_UnitAuras = {
		GetAuraDataByIndex = function(unit, i, filter)
			return { name = "CUA_WRONG", icon = "", applications = 0, duration = 0, expirationTime = 0, spellId = -1 }
		end,
	}
	C_Container = { GetItemCooldown = function(id) return 5, 120, 1 end }
	C_SpecializationInfo = {
		GetSpecialization = function() return 3 end,
		GetSpecializationInfo = function(idx) return 64, "冰霜", "desc", "icon", "DAMAGER", 1 end,
		GetActiveSpecGroup = function() return 1 end,
		GetNumSpecGroups = function() return 2 end,
	}
	CombatLogGetCurrentEventInfo = function() return "SPELL_DAMAGE" end
	GetSpellInfo = getSpellInfoFlat
end

-- 熊猫人 5.5.4: 无旧全局光环接口, 只有 C_UnitAuras + AuraUtil; 无旧 GetSpellInfo
PROFILES.mop = function()
	installCommon()
	GetBuildInfo = function() return "5.5.4", "50504", "Mar 2025", 50504 end
	WOW_PROJECT_ID = 19
	C_UnitAuras = {
		GetAuraDataByIndex = function(unit, i, filter)
			local l = (type(filter) == "string" and filter:find("HARMFUL", 1, true)) and debuffs or buffs
			local e = l[tonumber(i) or 0]
			if not e then return nil end
			return {
				name = e.name, icon = e.icon, applications = e.count, dispelName = e.dtype,
				duration = e.dur, expirationTime = e.exp, sourceUnit = e.src,
				isStealable = false, nameplateShowPersonal = false, spellId = e.sid,
			}
		end,
	}
	AuraUtil = {
		UnpackAuraData = function(a)
			return a.name, a.icon, a.applications, a.dispelName, a.duration, a.expirationTime,
				a.sourceUnit, a.isStealable, a.nameplateShowPersonal, a.spellId
		end,
	}
	C_Spell = {
		GetSpellInfo = function(q)
			local s = SPELL[tonumber(q) or 0]
			if not s then return nil end
			return { name = s.name, iconID = s.icon, castTime = s.cast, minRange = s.min, maxRange = s.max, spellID = tonumber(q) }
		end,
		GetSpellCooldown = function(q) return { startTime = 0, duration = 0, isEnabled = nil } end,
		GetSpellCharges = function(q) return { currentCharges = 2, maxCharges = 2, cooldownStartTime = 0, cooldownDuration = 0, chargeModRate = 1 } end,
	}
	C_SpellBook = {
		IsSpellKnown = function(id) local s = SPELL[tonumber(id) or 0]; return s and s.known or false end,
		GetSpellBookItemInfo = function(slot) if slot == 1 then return { itemType = "SPELL", actionID = 133 } end return nil end,
		GetSpellBookItemName = function(slot) if slot == 1 then return "火球术" end return nil end,
	}
	C_SpecializationInfo = {
		GetSpecialization = function() return 3 end,
		GetSpecializationInfo = function(idx) return 64, "冰霜", "desc", "icon", "DAMAGER", 1 end,
		GetActiveSpecGroup = function() return 1 end,
	}
	C_Container = { GetItemCooldown = function(id) return 5, 120, 1 end }
	CombatLogGetCurrentEventInfo = function() return "SWING_DAMAGE" end
	-- 关键: 无 UnitAura/UnitBuff/UnitDebuff, 无 GetSpellInfo, 无 IsSpellKnown
	GetSpellInfo = nil
	IsSpellKnown = nil
end

-- 燃烧远征 2.5.6: 旧式 rank 元组, 无 C_ 光环命名空间, 无专精系统(只有天赋页)
PROFILES.tbc = function()
	installCommon()
	GetBuildInfo = function() return "2.5.6", "20506", "Jan 2026", 20506 end
	WOW_PROJECT_ID = 5
	UnitBuff = function(unit, i) return auraRank(buffs, unit, i) end
	UnitDebuff = function(unit, i) return auraRank(debuffs, unit, i) end
	GetSpellInfo = getSpellInfoRank
	GetSpellCooldown = function(q)
		if type(q) == "string" then return 0, 0, 1 end
		return 42, 30, 1
	end
	GetSpellCharges = nil
	C_Spell = nil
	C_UnitAuras = nil
	C_SpecializationInfo = nil
	C_Container = nil
	C_Item = nil
	CombatLogGetCurrentEventInfo = nil
	GetSpecialization = nil
	GetActiveSpecGroup = nil
end

-- 经典旧世 1.15.9: 旧式无 rank 元组, 无 C_ 命名空间, 无装备槽CD接口
PROFILES.vanilla = function()
	installCommon()
	GetBuildInfo = function() return "1.15.9", "11509", "Dec 2025", 11509 end
	WOW_PROJECT_ID = 2
	CheckInteractDistance = nil
	UnitCastingInfo = nil
	UnitChannelInfo = nil
	UnitBuff = function(unit, i) return auraFlat(buffs, unit, i) end
	UnitDebuff = function(unit, i) return auraFlat(debuffs, unit, i) end
	GetSpellInfo = getSpellInfoFlat
	GetSpellCooldown = function(q) return 0, 0, 1 end
	GetInventoryItemCooldown = nil
	GetNumTalentTabs = nil
	GetTalentTabInfo = nil
	GetActiveTalentGroup = nil
	--[M2 假设(待实机回填): 经典旧世缺这三件套, 用于验证 Compat 的降级路径不报错]
	IsSpellInRange = nil
	IsUsableSpell = nil
	GetSpellPowerCost = nil
end

-- ---------------------------------------------------------------- 执行
local setup = PROFILES[profile]
if not setup then
	print("未知档位: " .. tostring(profile) .. "（可选 titan/mop/tbc/vanilla）")
	os.exit(2)
end
setup()

local root = (arg and arg[0] or ""):match("^(.*)[/\\]tools[/\\]compat_smoke%.lua$") or "."
local globalBefore = {}
for k, v in pairs(_G) do globalBefore[k] = v end

local chunk, err = loadfile(root .. "/Core/Compat.lua")
if not chunk then
	print("加载 Core/Compat.lua 失败: " .. tostring(err))
	os.exit(2)
end
chunk()
local Compat = HuaGuDuo and HuaGuDuo.Compat
if not Compat then
	print("Core/Compat.lua 未导出 HuaGuDuo.Compat")
	os.exit(2)
end

print("== 档位 " .. profile .. " (" .. Compat.Flavor .. ") ==")

-- 版本识别
local wantFlavor = ({ titan = "TITAN", mop = "MOP", tbc = "TBC", vanilla = "VANILLA" })[profile]
eq(Compat.Flavor, wantFlavor, "Flavor 识别(优先 WOW_PROJECT_ID)")
eq(Compat.ProjectID, ({ titan = 11, mop = 19, tbc = 5, vanilla = 2 })[profile], "ProjectID 读取")
eq(HuaGuDuo.flavor, Compat.Flavor, "HuaGuDuo.flavor 与 Compat.Flavor 一致")
ok(HuaGuDuo.C == Compat, "HuaGuDuo.C 指向同一张统一 API 表")
ok(type(Compat.Interface) == "number" and Compat.Interface > 0, "Interface 号可读")

-- 能力位
if profile == "mop" then
	eq(Compat.Caps.AuraNamespace, true, "C_UnitAuras 能力位")
	eq(Compat.Caps.SpellNamespace, true, "C_Spell 能力位")
	eq(Compat.Caps.SpellBookNamespace, true, "C_SpellBook 能力位")
	eq(Compat.Caps.NativeAuraTuple, false, "无原生光环元组")
elseif profile == "titan" then
	eq(Compat.Caps.AuraNamespace, true, "C_UnitAuras 能力位")
	eq(Compat.Caps.SpecNamespace, true, "C_SpecializationInfo 能力位")
	eq(Compat.Caps.NativeAuraTuple, true, "原生光环元组存在")
elseif profile == "tbc" then
	eq(Compat.Caps.AuraNamespace, false, "无 C_UnitAuras")
	eq(Compat.Caps.CLEUPayload, false, "无 CLEU payload")
else
	eq(Compat.Caps.AuraNamespace, false, "无 C_UnitAuras")
end

-- 法术静态信息（含 rank / flat 两种布局）
local name, icon, castMs = Compat.SpellInfo(133)
eq(name, "火球术", "SpellInfo 名称")
ok(type(icon) == "string" or type(icon) == "number", "SpellInfo 图标")
eq(castMs, 3500, "SpellInfo 读条毫秒")
eq(Compat.SpellCastTime(133), 3.5, "SpellCastTime 秒")
eq(Compat.SpellName(999999), nil, "未知法术返回 nil")
ok(Compat.SpellTexture(133) ~= nil, "SpellTexture 可取")

-- 冷却级联
local s, d = Compat.SpellCooldown(116)
if profile == "titan" then
	eq(s, 10, "C_Spell 冷却 startTime")
	eq(d, 6, "C_Spell 冷却 duration")
elseif profile == "tbc" then
	eq(s, 42, "旧全局冷却 startTime")
	eq(d, 30, "旧全局冷却 duration")
else
	eq(s, 0, "无冷却时 startTime")
end

-- 充能: 只有 mop 桩提供
local cur = Compat.SpellCharges(116)
if profile == "mop" then
	eq(cur, 2, "充能数")
else
	eq(cur, nil, "无充能接口返回 nil")
end

-- 已学判定级联
eq(Compat.SpellIsKnown(133), true, "IsKnown 命中")
eq(Compat.SpellIsKnown(424242), false, "IsKnown 未命中")

-- 光环: 归一化 10 值口径, 含层数/驱散/剩余
local an, ai, ac, ad, adur, aexp, asrc, _, _, asid = Compat.AuraScan("player", 1, false)
eq(an, "奥术智慧", "光环名")
eq(ac, 1, "光环层数")
eq(asid, 1459, "光环 spellId")
local dn, _, dc, dd, _, dexp, _, _, _, dsid = Compat.AuraScan("target", 1, true)
eq(dn, "深冬之寒", "debuff 名")
eq(dc, 5, "debuff 层数")
eq(dd, "Magic", "debuff 驱散类型")
eq(dsid, 12579, "debuff spellId")
eq(Compat.AuraScan("player", 99, false), nil, "越界索引返回 nil")
eq(Compat.AuraHasDispellable("target", { "Magic" }), true, "可驱散 debuff 判定")

-- 原样元组: mop 走 C_UnitAuras 合成, 其余走原生
local r1, r2, r3 = Compat.AuraRaw("player", 1, "HELPFUL")
eq(r1, "奥术智慧", "AuraRaw 首值")
ok(r2 ~= nil, "AuraRaw 图标")
ok(r3 ~= nil, "AuraRaw 层数")

-- 物品冷却降级
local is, idur = Compat.ItemCooldown(40211)
if profile == "titan" or profile == "mop" then
	eq(is, 5, "C_Container 物品冷却")
	eq(idur, 120, "C_Container 物品冷却时长")
elseif profile == "vanilla" then
	eq(is, 0, "仅有全局物品冷却")
end
local vs = Compat.InventoryCooldown("player", 13)
if profile == "vanilla" then
	eq(vs, nil, "缺装备槽CD接口返回 nil")
else
	eq(vs, 7, "装备槽冷却")
end

-- 专精 / 天赋页
if profile == "titan" or profile == "mop" then
	eq(Compat.SpecIndex(), 3, "专精索引")
	local specID, sname = Compat.SpecInfo(3)
	eq(specID, 64, "专精 ID")
	eq(sname, "冰霜", "专精名")
else
	eq(Compat.SpecIndex(), nil, "无专精系统返回 nil")
end
if profile == "vanilla" then
	eq(Compat.TalentNumTabs(1), 0, "无天赋页接口返回 0")
else
	ok(Compat.TalentNumTabs(1) >= 1, "天赋页数")
	local _, tname, _, _, pts = Compat.TalentTabInfo(3, 1)
	eq(tname, "冰霜", "天赋页名")
	eq(pts, 56, "天赋页点数")
end

-- 战斗日志 / 施法参数
if profile == "titan" or profile == "mop" then
	ok(Compat.CombatLog() ~= nil, "CLEU 可取")
else
	eq(Compat.CombatLog(), nil, "旧端 CLEU 走事件参数")
end
local psid = Compat.ParseSpellcast("player", "{guid}", 116)
eq(psid, 116, "现代施法签名解析")
local psid2 = Compat.ParseSpellcast("player", "寒冰箭", "Rank 3", 116)
eq(psid2, 116, "旧施法签名解析")

-- 面板材质档位
eq(Compat.Media.Tier, "embossed", "默认浮雕档")
eq(Compat.Media.Texture("HGD_WinFrame"), "Interface\\AddOns\\HuaGuDuo\\Media\\HGD_WinFrame", "浮雕贴图路径")
Compat.Media.SetTier("flat")
eq(Compat.Media.Texture("HGD_WinFrame"), "Interface\\Buttons\\WHITE8X8", "纯色档回退")
Compat.Media.SetTier("embossed")
eq(Compat.Media.Texture("HGD_NotExist"), "Interface\\Buttons\\WHITE8X8", "缺素材回退")

-- 距离档位(档位映射 3→10 / 2→11 / 4→28 / 1→30, 桩给 11 码)
if profile == "vanilla" then
	eq(Compat.Range("target"), 999, "无 CheckInteractDistance 返回 999")
else
	eq(Compat.Range("target"), 11, "距离档位 11 码")
end

-- 施法/引导信息(读条 spellID 第9位, 引导第8位)
if profile == "vanilla" then
	eq(Compat.CastInfo("player"), nil, "无 UnitCastingInfo 返回 nil")
	eq(Compat.ChannelInfo("player"), nil, "无 UnitChannelInfo 返回 nil")
else
	local cn, cid, cs, ce = Compat.CastInfo("player")
	eq(cn, "寒冰箭", "读条名")
	eq(cid, 116, "读条 spellID(第9位)")
	eq(cs, 1000, "读条起始")
	eq(ce, 3500, "读条结束")
	local hn, hid, _, he = Compat.ChannelInfo("player")
	eq(hn, "奥术飞弹", "引导名")
	eq(hid, 5143, "引导 spellID(第8位)")
	eq(he, 4000, "引导结束")
end

-- [M2] 射程 / 可施放 / 资源成本 / 单档距离
if profile == "vanilla" then
	eq(Compat.SpellInRange(116, "target"), nil, "无 IsSpellInRange 返回 nil(不拦)")
	eq(Compat.IsUsable(116), nil, "无 IsUsableSpell 返回 nil(放行)")
	eq(Compat.SpellPowerCost(133), nil, "无 GetSpellPowerCost 返回 nil")
	eq(Compat.CheckInteractDistance("target", 2), nil, "无 CheckInteractDistance 返回 nil")
else
	eq(Compat.SpellInRange(116, "target"), 1, "射程命中返回 1")
	eq(Compat.SpellInRange(133, "target"), 0, "射程超距返回 0")
	eq(Compat.SpellInRange(424242, "target"), nil, "射程未知返回 nil")
	eq(Compat.IsUsable(116), true, "可施放返回 true")
	eq(Compat.IsUsable(133), false, "资源/形态不足返回 false")
	local pc = Compat.SpellPowerCost(133)
	ok(type(pc) == "table" and pc[1] and pc[1].cost == 100, "资源成本表")
	eq(Compat.SpellPowerCost(424242) and #Compat.SpellPowerCost(424242), 0, "无成本返回空表")
	eq(Compat.CheckInteractDistance("target", 2), true, "单档距离命中")
	eq(Compat.CheckInteractDistance("target", 3), false, "单档距离不命中")
end

-- [M2] 求值期冷却屏蔽: 有旧全局的端临时接管(退出必恢复), 无旧全局的端只走 Compat 路径
local baseDur = select(2, Compat.SpellCooldown(116))
local maskedDur = Compat.WithCooldownMask({ [116] = true }, nil, function()
	local _, d = Compat.SpellCooldown(116)
	return d
end)
eq(maskedDur, 999, "屏蔽期内 Compat.SpellCooldown 返回长CD")
eq(select(2, Compat.SpellCooldown(116)), baseDur, "退出屏蔽后 Compatibility 冷却恢复")
local nameMasked = Compat.WithCooldownMask(nil, { ["寒冰箭"] = true }, function()
	local _, d = Compat.SpellCooldown(116)
	return d
end)
eq(nameMasked, 999, "按技能名屏蔽同样生效")
if GetSpellCooldown then
	local gDur = Compat.WithCooldownMask({ [116] = true }, nil, function()
		local _, d = GetSpellCooldown(116)
		return d
	end)
	eq(gDur, 999, "屏蔽期内旧全局 GetSpellCooldown 也被接管")
	eq(select(2, Compat.SpellCooldown(116)), baseDur, "退出后旧全局已恢复")
else
	eq(rawget(_G, "GetSpellCooldown"), nil, "无旧全局的端不向 _G 注入 GetSpellCooldown")
end

-- 面板背景: 老客户端(无 BackdropTemplateMixin)走手拼底/边
local function fakeTex()
	return {
		SetPoint = function() end, SetTexture = function() end, SetVertexColor = function() end,
		SetHeight = function() end, SetWidth = function() end,
	}
end
local plainFrame = { CreateTexture = function() return fakeTex() end }
local mb = Compat.MakeBackdrop(plainFrame)
eq(mb and mb.mode, "manual", "无 BackdropTemplate 走手拼")
eq(mb and #mb.edges, 4, "手拼四条边线")
local mixinFrame = {
	CreateTexture = function() return fakeTex() end,
	SetBackdrop = function() end, SetBackdropColor = function() end, SetBackdropBorderColor = function() end,
}
Mixin = function(obj, m) for k, v in pairs(m) do obj[k] = v end end
BackdropTemplateMixin = { __name = "BackdropTemplateMixin" }
local mb2 = Compat.MakeBackdrop(mixinFrame)
eq(mb2 and mb2.mode, "backdrop", "有 BackdropTemplate 走 Mixin+SetBackdrop")
Mixin = nil
BackdropTemplateMixin = nil

-- 全局纯净性: 兼容层不得注入/覆盖任何全局（contracts/engine_api.md §6）
for k, v in pairs(_G) do
	if globalBefore[k] == nil and type(v) == "function" and k ~= "HuaGuDuo" then
		ok(false, "兼容层新增了全局函数 " .. tostring(k))
	end
end
if profile == "mop" then
	eq(GetSpellInfo, nil, "mop 端不得注入 GetSpellInfo")
	eq(UnitAura, nil, "mop 端不得注入 UnitAura")
end
ok(true, "全局纯净性检查完成")

print(string.format("结果: %d 通过, %d 失败", pass, fail))
if fail > 0 then os.exit(1) end
