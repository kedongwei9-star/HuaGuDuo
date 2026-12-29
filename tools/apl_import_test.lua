--[[
tools/apl_import_test.lua  自定义 APL 导入链路回归用例（离线）

背景（2026-12-30 APL 审计）:
  A) 沙箱 SANDBOX_DENY 屏蔽 setfenv/getfenv, 而插件内置 111 个 APL 的第 2 行都是
     `setfenv(1, HuaGuDuo.APLEnv.X)` → 把内置 APL 原文(或任何按内置格式写的 APL)当
     自定义导入时, 必报 `attempt to call a nil value (global 'setfenv')`.
  B) registerImported 在同 id 重新导入时只重指 APLs 指针, 不调 activateIfCurrent →
     运行期 HuaGuDuo.APL 仍是旧对象, APLLoader.Check 因 key 相同早返, 改内容不生效.
  C) 沙箱写入 HuaGuDuo.APLs 必须留在沙箱内, 不能污染正在运行的内置注册表.

用法: /home/trae/m5-tools/lua tools/apl_import_test.lua   (纯 Lua, 无第三方依赖)
输出: [PASS]/[FAIL] 逐条断言, 末尾汇总; 有 FAIL 退出码 1.
]]

local here = (arg and arg[0] or ""):match("^(.*)[/\\]tools[/\\]apl_import_test%.lua$") or "."
local failures = 0
local total = 0
local function check(ok, msg)
	total = total + 1
	if ok then
		print("[PASS] " .. msg)
	else
		failures = failures + 1
		print("[FAIL] " .. msg)
	end
end

--[Lua5.4 垫片: 游戏客户端是 5.1(有 loadstring/setfenv), 离线解释器没有.
-- 与 tools/apl_audit.lua 同一套实现, 保证离线语义等价]
if not setfenv then
	setfenv = function(target, env)
		local func
		if type(target) == "function" then
			func = target
		else
			local info = debug.getinfo((tonumber(target) or 1) + 1, "f")
			if not info then return nil end
			func = info.func
		end
		local i = 1
		while true do
			local name = debug.getupvalue(func, i)
			if not name then return nil end
			if name == "_ENV" then
				debug.setupvalue(func, i, env)
				return func
			end
			i = i + 1
		end
	end
end
if not loadstring then
	loadstring = function(src, name)
		return load(src, name or "chunk", "t", _G)
	end
end

local function readAll(path)
	local f = io.open(path, "rb")
	if not f then return nil end
	local s = f:read("*a")
	f:close()
	return s
end

-- ================================================================ 最小客户端桩
local noop = function() end
local function frame()
	local f = {}
	setmetatable(f, { __index = function() return noop end })
	return f
end
CreateFrame = function() return frame() end
UIParent = {}
GetTime = function() return 1000 end
-- GetBuildInfo 第4位=Interface号(契约 §6 gameVersion 比对用)
GetBuildInfo = function() return "5.4.8", "1.0.0", 0, 50400 end
GetCVar = function(k) if k == "SpellQueueWindow" then return "400" end return "0" end
GetSpellInfo = function(q) return "技能" .. tostring(q), nil, "Interface\\Icons\\INV_Misc_QuestionMark", 0, 0, 40, tonumber(q) or q end
GetSpellTexture = function() return "Interface\\Icons\\INV_Misc_QuestionMark" end
GetSpellCooldown = function() return 0, 0, 1 end
GetSpellCharges = function() return 0, 0, 0 end
IsSpellKnown = function() return true end
IsPlayerSpell = function() return true end
IsUsableSpell = function() return true, false end
UnitExists = function() return true end
UnitCanAttack = function() return true end
UnitIsDead = function() return false end
UnitIsDeadOrGhost = function() return false end
UnitIsFriend = function() return false end
UnitHealth = function() return 100 end
UnitHealthMax = function() return 100 end
UnitPower = function(_, t) if tonumber(t) == 3 then return 100 end return 100 end
UnitPowerMax = function() return 100 end
UnitPowerType = function() return 0, "MANA" end
UnitCastingInfo = function() return nil end
UnitChannelInfo = function() return nil end
UnitGUID = function(u) return "GUID-" .. tostring(u) end
UnitIsUnit = function(a, b) return a == b end
UnitAffectingCombat = function() return true end
UnitLevel = function() return 80 end
UnitClass = function() return "牧师", "PRIEST" end
InCombatLockdown = function() return false end
CombatLogGetCurrentEventInfo = function() return nil end
GetItemCount = function() return 0 end
GetInventoryItemID = function() return nil end
RegisterStateDriver = noop
UnregisterStateDriver = noop
HuaGuDuoDB = {}

-- ================================================================ 假插件主体
local builtinAPL = {
	key = "PRIEST:SHADOW",
	enabled = true,
	Name = "内置暗牧",
	ActionList = { { 10894, "spell", "暗言术：痛" }, { 6603, "macro", "/startattack" } },
	Callback = function() return 10894 end,
}
local fakeEngine = {
	aliasEnabled = true,
	getBurstDynamicPart = function() return "" end,
	getSpellCD = function() return 0 end,
	getGCD = function() return 0 end,
	getItemCD = function() return 0 end,
	getRange = function() return 30 end,
	getBuff = function() return nil, nil end,
	getDebuff = function() return nil, nil end,
	inEncounter = function() return false end,
	getSpellQueueWindow = function() return 0.4 end,
	isKnownSpell = function() return true end,
	isSpellKnown = function() return true end,
	isUsable = function() return true end,
	targetHpPct = function() return 80 end,
	getAOECount = function() return 0 end,
}

local activated = {}
HuaGuDuo = {
	APLs = { PRIEST = { SHADOW = builtinAPL } },
	APLEnv = { VANILLA = {} },
	Engine = fakeEngine,
	APL = { key = "PRIEST:SHADOW" },
	Executor = {
		setAPL = function(apl)
			activated[#activated + 1] = apl
			return true
		end,
	},
}

-- 载入被测模块（与游戏内 TOC 顺序等价：Loader 之后）
local importerPath = here .. "/APL/APL_Importer.lua"
local chunkSrc = readAll(importerPath)
if not chunkSrc then
	print("[FAIL] 找不到 " .. importerPath)
	os.exit(1)
end
local chunkFn, lerr = loadstring(chunkSrc)
if not chunkFn then
	print("[FAIL] APL_Importer.lua 语法错误: " .. tostring(lerr))
	os.exit(1)
end
setfenv(chunkFn, _G)
chunkFn()
local Importer = HuaGuDuo.APLImporter
check(type(Importer) == "table", "APL_Importer 载入并注册 HuaGuDuo.APLImporter")

-- ================================================================ 用例 A: 内置 APL 原文导入（setfenv 崩溃）
local spPath = here .. "/APL/vanilla/APL_ShadowPriest.lua"
local spBody = readAll(spPath)
check(type(spBody) == "string" and spBody:find("setfenv", 1, true) ~= nil, "取到内置暗牧 APL 原文(含 setfenv 头)")

local okA, profA = Importer.registerImported("PRIEST:SHADOW", { id = "imp_sp", body = spBody })
check(okA == true, "A1 内置 APL 原文可直接导入(不再报 setfenv nil): " .. tostring(profA))
if okA then
	local imported = profA.apl
	check(type(imported) == "table" and type(imported.Callback) == "function"
		and type(imported.ActionList) == "table" and #imported.ActionList > 0,
		"A2 导入对象契约完整(Callback/ActionList)")
	local okCall, ret = pcall(imported.Callback, imported)
	check(okCall and tonumber(ret) ~= nil, "A3 导入的 Callback 可执行并返回技能ID: " .. tostring(ret))
	check(HuaGuDuo.APLs.PRIEST.SHADOW == builtinAPL,
		"A4 未选中的导入不污染运行期内置注册表")
end

-- ================================================================ 用例 B: 同 id 重新导入后必须重新激活
local body1 = [[
local ActionList = { { 133, "spell", "火球术" }, { 6603, "macro", "/startattack" } }
local function CB() return 133 end
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MAGE = HuaGuDuo.APLs.MAGE or {}
local apl = { enabled = true, ActionList = ActionList, Callback = CB, Name = "合成A" }
HuaGuDuo.APLs.MAGE.FIRE = apl
return apl
]]
local body2 = [[
local ActionList = { { 116, "spell", "寒冰箭" }, { 6603, "macro", "/startattack" } }
local function CB() return 116 end
local apl = { enabled = true, ActionList = ActionList, Callback = CB, Name = "合成B" }
return apl
]]
HuaGuDuo.APLs.MAGE = { FIRE = { key = "MAGE:FIRE", ActionList = { { 133, "spell", "火球术" } }, Callback = function() return 133 end } }
HuaGuDuo.APL = { key = "MAGE:FIRE" }
local okB1, errB1 = Importer.registerImported("MAGE:FIRE", { id = "imp_fire", body = body1 })
check(okB1 == true, "B1 首次导入合成 APL: " .. tostring(errB1 or okB1))
local okS = Importer.select("MAGE:FIRE", "imp_fire")
check(okS == true, "B2 select 导入方案成功(指针切到导入对象)")
local first = HuaGuDuo.APLs.MAGE.FIRE
check(tonumber(first.Callback()) == 133, "B3 首次导入内容生效(返回133)")

activated = {}
local okB2 = Importer.registerImported("MAGE:FIRE", { id = "imp_fire", body = body2 })
local second = HuaGuDuo.APLs.MAGE.FIRE
check(okB2 == true and second ~= first, "B4 同 id 重新导入替换了 APLs 指针")
check(tonumber(second.Callback()) == 116, "B5 重新导入的新内容可执行(返回116)")
check(activated[#activated] == second,
	"B6 同 id 重新导入会重新激活(setAPL 收到新对象), 否则运行期仍跑旧代码")

-- ================================================================ 用例 C: 沙箱隔离
local body3 = [[
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARRIOR = HuaGuDuo.APLs.WARRIOR or {}
HuaGuDuo.APLs.WARRIOR.ARMS = { ActionList = { { 78, "spell", "英勇打击" } }, Callback = function() return 78 end, Name = "沙箱写" }
return HuaGuDuo.APLs.WARRIOR.ARMS
]]
HuaGuDuo.APLs.WARRIOR = { ARMS = { key = "WARRIOR:ARMS", ActionList = { { 78, "spell", "英勇打击" } }, Callback = function() return 78 end } }
local liveArms = HuaGuDuo.APLs.WARRIOR.ARMS
local okC = Importer.registerImported("WARRIOR:ARMS", { id = "imp_arms", body = body3 })
check(okC == true and HuaGuDuo.APLs.WARRIOR.ARMS == liveArms,
	"C1 沙箱内 HuaGuDuo.APLs 写入不落到运行期注册表")

-- ================================================================ 用例 D: 契约 §1/§2.2/§3/§6（声明式 Nodes + 版本字段）
HuaGuDuo.VERSION = "5.0.0"
local function newSpec(key)
	local class, spec = key:match("^(.-):(.*)$")
	HuaGuDuo.APLs[class] = HuaGuDuo.APLs[class] or {}
	HuaGuDuo.APLs[class][spec] = {
		key = key,
		ActionList = { { 6603, "macro", "/startattack" } },
		Callback = function() return 6603 end,
	}
	return class
end
newSpec("MAGE:ARCANE")
newSpec("MAGE:FROST")
newSpec("PRIEST:HOLY")
newSpec("PRIEST:DISCIPLINE")
newSpec("SHAMAN:RESTORATION")

local nodesOK = [[
return {
	key = "MAGE:ARCANE", Name = "声明式奥法",
	Nodes = {
		{ id = 30451, kind = "spell", name = "奥术冲击", condition = "Engine.getSpellCD(30451) <= 0.4 and not hasBuff(12043)" },
		{ id = 5143, kind = "spell", name = "奥术飞弹", icon = "Interface\\Icons\\Spell_Arcane_Missiles" },
		{ id = 84714, name = "冰霜之球", enabled = false },
		{ id = 12051, kind = "spell", name = "唤醒", condition = "Engine.manaPct(0) < 20" },
	},
}
]]
local okD1, profD1 = Importer.registerImported("MAGE:ARCANE", { id = "imp_nodes", body = nodesOK })
check(okD1 == true, "D1 声明式 Nodes(无 Callback/ActionList)可导入: " .. tostring(profD1))
if okD1 then
	local apl = profD1.apl
	check(type(apl.Callback) == "function" and type(apl.ActionList) == "table",
		"D2 Nodes 被编译成运行时形态(Callback + ActionList)")
	check(#apl.ActionList == 4 and apl.ActionList[4][1] == 6603,
		"D3 enabled=false 节点被跳过, 且自动补 6603 兜底末行: " .. #apl.ActionList .. " 行")
	check(apl.ActionList[1][1] == 30451 and apl.ActionList[1][2] == "spell" and apl.ActionList[1][3] == "奥术冲击",
		"D4 命名表 → 位置数组落位正确")
	check(apl.ActionList[2][4] == "Interface\\Icons\\Spell_Arcane_Missiles",
		"D5 显式 icon 保留")
	local id = apl.Callback()
	check(tonumber(id) == 30451, "D6 条件为真命中首行(奥术冲击): " .. tostring(id))
end

local nodesBadSym = [[
return { Name = "坏符号", Nodes = { { id = 1, name = "x", condition = "foo() > 1" } } }
]]
local okD7, errD7 = Importer.registerImported("MAGE:FROST", { id = "imp_badsym", body = nodesBadSym })
check(okD7 == false and tostring(errD7):find("APL_ERR_UNKNOWN_SYMBOL", 1, true) ~= nil,
	"D7 条件引用白名单外符号 → 整份拒绝: " .. tostring(errD7))

local nodesBadKind = [[
return { Name = "坏kind", Nodes = { { id = 1, kind = "aura", name = "x" } } }
]]
local okD8, errD8 = Importer.registerImported("MAGE:FROST", { id = "imp_badkind", body = nodesBadKind })
check(okD8 == false and tostring(errD8):find("APL_ERR_KIND", 1, true) ~= nil,
	"D8 未知 kind → 整行拒绝(整份不装载): " .. tostring(errD8))

local verBad = [[
return { schemaVersion = 2, Name = "未来版本", ActionList = { { 116, "spell", "寒冰箭" } }, Callback = function() return 116 end }
]]
local okD9, errD9 = Importer.registerImported("MAGE:FROST", { id = "imp_ver", body = verBad })
check(okD9 == false and tostring(errD9):find("APL_ERR_VERSION", 1, true) ~= nil,
	"D9 schemaVersion 主版本不符 → 拒绝: " .. tostring(errD9))

local verMin = [[
return { minAddonVersion = "9.9.9", Name = "需新版", ActionList = { { 116, "spell", "寒冰箭" } }, Callback = function() return 116 end }
]]
local okD10, errD10 = Importer.registerImported("MAGE:FROST", { id = "imp_min", body = verMin })
check(okD10 == false and tostring(errD10):find("APL_ERR_VERSION", 1, true) ~= nil,
	"D10 minAddonVersion 高于当前插件版本 → 拒绝: " .. tostring(errD10))

local verGame = [[
return { gameVersion = 1, Name = "版本告警", ActionList = { { 116, "spell", "寒冰箭" } }, Callback = function() return 116 end }
]]
local okD11, profD11 = Importer.registerImported("MAGE:FROST", { id = "imp_game", body = verGame })
check(okD11 == true and profD11 and type(profD11.apl._warns) == "table"
	and tostring(profD11.apl._warns[1]):find("APL_WARN_GAMEVERSION", 1, true) ~= nil,
	"D11 gameVersion 不匹配只警告不拒绝")

local dupNodes = [[
return { schemaVersion = 1, aplVersion = "1.4.2", Name = "重复id",
	Nodes = { { id = 116, name = "寒冰箭" }, { id = 116, name = "寒冰箭(重复)" }, { id = 6603, kind = "macro", name = "/startattack" } } }
]]
local okD12, profD12 = Importer.registerImported("PRIEST:HOLY", { id = "imp_dup", body = dupNodes })
check(okD12 == true and #profD12.apl.ActionList == 2
	and tostring(profD12.apl._warns[1]):find("APL_WARN_DUP_ID", 1, true) ~= nil,
	"D12 重复 id 后者忽略 + APL_WARN_DUP_ID: " .. tostring(okD12 and profD12.apl._warns[1] or profD12))

local bothForm = [[
return { Name = "双形态",
	Nodes = { { id = 999, name = "不该被用" } },
	ActionList = { { 133, "spell", "火球术" }, { 6603, "macro", "/startattack" } },
	Callback = function() return 133 end }
]]
local okD13, profD13 = Importer.registerImported("PRIEST:DISCIPLINE", { id = "imp_both", body = bothForm })
check(okD13 == true and profD13.apl.ActionList[1][1] == 133 and tonumber(profD13.apl.Callback()) == 133,
	"D13 同时给 Nodes 与 Callback 时按现行格式优先(兼容读取, 不用 Nodes)")

print(string.format("# 用例 %d 条, 失败 %d 条", total, failures))
os.exit(failures > 0 and 1 or 0)
