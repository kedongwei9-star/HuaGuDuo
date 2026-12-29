--[[
tools/apl_loader_nodes_test.lua  装载器(APL_Loader)侧声明式 Nodes 回归用例（离线）

背景（2026-12-30 契约 §1 收尾）:
  Executor.setAPL 只认 ActionList(Core/Executor.lua:3751), 只有 Nodes 的 APL 会在激活时
  被直接拒绝 → 契约允许的声明式形态在装载器上永远激活不了. 修复是在 APLLoader.Check 里
  用导入链路同一套编译器(APLImporter.compileNodes)补出 ActionList+Callback.

用法: /home/trae/m5-tools/lua tools/apl_loader_nodes_test.lua
输出: [PASS]/[FAIL] 逐条断言; 有 FAIL 退出码 1.
]]

local here = (arg and arg[0] or ""):match("^(.*)[/\\]tools[/\\]apl_loader_nodes_test%.lua$") or "."
local failures, total = 0, 0
local function check(ok, msg)
	total = total + 1
	if ok then print("[PASS] " .. msg) else failures = failures + 1; print("[FAIL] " .. msg) end
end

-- ================================================================ 最小桩
local noop = function() end
local function frame()
	local f = {}
	setmetatable(f, { __index = function() return noop end })
	return f
end
CreateFrame = function() return frame() end
UIParent = {}
InCombatLockdown = function() return false end
GetTime = function() return 1000 end
GetCVar = function() return "400" end
GetSpellTexture = function() return "Interface\\Icons\\INV_Misc_QuestionMark" end
C_Timer = { After = function(_, fn) if type(fn) == "function" then fn() end end }
C_AddOns = {}
HuaGuDuoDB = {}
HuaGuDuo = {
	APLs = {},
	APL = nil,
	Compat = { Flavor = "MOP", Version = 50400 },
	Engine = { getSpellCD = function() return 0 end, getBuff = function() return nil end,
		getDebuff = function() return nil end },
}

-- Lua5.4 垫片(游戏客户端是 5.1)
if not loadstring then loadstring = function(s, n) return load(s, n or "chunk", "t", _G) end end
if not setfenv then
	setfenv = function(target, env)
		local func = target
		if type(target) ~= "function" then
			local info = debug.getinfo((tonumber(target) or 1) + 1, "f")
			if not info then return nil end
			func = info.func
		end
		local i = 1
		while true do
			local name = debug.getupvalue(func, i)
			if not name then return nil end
			if name == "_ENV" then debug.setupvalue(func, i, env); return func end
			i = i + 1
		end
	end
end

-- 先载入导入器: 装载器要复用它的 Nodes 编译器(契约 §1)
local impSrc = assert(io.open(here .. "/APL/APL_Importer.lua", "rb")):read("*a")
local impChunk = assert(loadstring(impSrc, "APL_Importer"))
setfenv(impChunk, _G)
impChunk()
check(type(HuaGuDuo.APLImporter) == "table" and type(HuaGuDuo.APLImporter.compileNodes) == "function",
	"APL_Importer 已导出 compileNodes(装载器复用它)")

local loaderPath = here .. "/APL/APL_Loader.lua"
local f = io.open(loaderPath, "rb")
if not f then print("[FAIL] 找不到 " .. loaderPath); os.exit(1) end
local src = f:read("*a"); f:close()
local chunk = assert(loadstring(src, "APL_Loader"))
setfenv(chunk, _G)
chunk()
local Loader = HuaGuDuo.APLLoader
check(type(Loader) == "table" and type(Loader.Check) == "function", "APL_Loader 载入并注册 HuaGuDuo.APLLoader")

-- 装载器只做"取专精 → 激活", 这里把专精识别固定成 MAGE:ARCANE, 只测激活前的形态归一
Loader.GetSpecKey = function() return "MAGE:ARCANE" end
Loader.GetActiveGroup = function() return nil end
-- 专精识别本身不在本用例范围(需要完整 Compat/天赋桩), 固定成目标专精, 只测"激活前形态归一"
Loader.GetSpecKeyForGroup = function() return nil end

local activated = {}
HuaGuDuo.Executor = {
	setAPL = function(apl)
		-- 复刻 Executor.setAPL 的入口校验(Core/Executor.lua:3751)
		if not (apl and apl.ActionList) then return false end
		activated[#activated + 1] = apl
		return true
	end,
}

-- ================================================================ 用例 A: 只有 Nodes
local nodesOnly = {
	key = "MAGE:ARCANE", Name = "装载器声明式",
	Nodes = {
		{ id = 30451, kind = "spell", name = "奥术冲击", condition = "Engine.getSpellCD(30451) <= 0.4" },
		{ id = 5143, kind = "spell", name = "奥术飞弹" },
	},
}
HuaGuDuo.APLs = { MAGE = { ARCANE = nodesOnly } }
HuaGuDuo.APL = nil
Loader.Check()
local got = activated[#activated]
check(got == nodesOnly, "A1 Nodes-only APL 通过装载器激活(setAPL 收到该对象)")
check(type(nodesOnly.Callback) == "function", "A2 激活前已补出 Callback(否则 setAPL 会拒绝)")
check(type(nodesOnly.ActionList) == "table" and #nodesOnly.ActionList == 3
	and nodesOnly.ActionList[3][1] == 6603, "A3 已补出 ActionList 且带 6603 兜底末行")
check(tonumber(nodesOnly.Callback()) == 30451, "A4 编译后的 Callback 可执行并命中首行")

-- ================================================================ 用例 B: 命令式对象不被改写
local cmdCallback = function() return 116 end
local cmdAction = { { 116, "spell", "寒冰箭" }, { 6603, "macro", "/startattack" } }
local cmdAPL = { key = "MAGE:ARCANE", ActionList = cmdAction, Callback = cmdCallback, Name = "命令式" }
HuaGuDuo.APLs = { MAGE = { ARCANE = cmdAPL } }
HuaGuDuo.APL = nil
activated = {}
Loader.Check()
check(activated[#activated] == cmdAPL and cmdAPL.Callback == cmdCallback and cmdAPL.ActionList == cmdAction,
	"B1 命令式 APL 原样激活(Callback/ActionList 均未被替换)")

-- ================================================================ 用例 C: 坏 Nodes 不崩、不误激活
local badNodes = {
	key = "MAGE:ARCANE", Name = "坏条件",
	Nodes = { { id = 1, kind = "spell", name = "x", condition = "foo()" } },
}
HuaGuDuo.APLs = { MAGE = { ARCANE = badNodes } }
HuaGuDuo.APL = nil
activated = {}
local okC = pcall(Loader.Check)
check(okC and #activated == 0, "C1 白名单外符号的 Nodes: 装载器不崩且不激活(留给导入侧报 APL_ERR_UNKNOWN_SYMBOL)")

print(string.format("# 用例 %d 条, 失败 %d 条", total, failures))
os.exit(failures > 0 and 1 or 0)
