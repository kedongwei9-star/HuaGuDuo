--[[
tools/apl_data_audit_test.lua  5.0.0 数据审计 9 项修复回归（离线, 无第三方依赖）

对应《5.0.0 数据审计》A1–A8 的 9 项修复（第 9 项 = 用例本身）。每项都是"正向断言 + 负向对照":
  正向: 当前仓库的 APL 数据/代码必须满足修复后的口径;
  负向: 把同一个判定函数套回"修复前的旧写法"上必须报错 —— 证明这条断言真的能抓住回退,
        而不是一条永远为真的空断言。

动态用例复用 tools/apl_ticks.lua 的桩环境, 通过本轮新增的回归旋钮(默认关闭, 不影响常规对拍):
  HGD_NO_TALENT_API   泰坦端没有 GetTalentInfo(加载期)
  HGD_NO_CLEU         该端没有 CombatLogGetCurrentEventInfo / 战斗日志 CVar 关闭
  HGD_FIRE_CLEU       装载后真的派发一次 CLEU(有错 → @CLEUFAIL)
  HGD_UNRESOLVED_IDS  指定 ID "IsSpellKnown 为真但 resolveID 解析不出来"
  HGD_UNKNOWN_IDS     指定 ID 视为"未学"
  HGD_CD_ALL/HGD_CD_READY  除列出的 ID 外一律长CD(把推荐逼到指定分支)
  HGD_BURST_OFF       预置 HuaGuDuoDB.autoBurst=false(爆发宏关闭)

用法:
  lua tools/apl_data_audit_test.lua
  HGD_LUA=/path/to/lua lua tools/apl_data_audit_test.lua     # 指定子进程解释器
输出: [PASS]/[FAIL] 逐条断言 + 汇总; 有 FAIL 退出码 1。
]]

local here = (arg and arg[0] or ""):match("^(.*)[/\\]tools[/\\]apl_data_audit_test%.lua$") or "."
local LUA = os.getenv("HGD_LUA") or (arg and arg[-1]) or "lua"

local total, failures = 0, 0
local function check(ok, msg)
	total = total + 1
	if ok then
		print("[PASS] " .. msg)
	else
		failures = failures + 1
		print("[FAIL] " .. msg)
	end
end

local function readFile(rel)
	local f = io.open(here .. "/" .. rel, "rb")
	if not f then return nil end
	local s = f:read("*a")
	f:close()
	return s
end

local function sh(cmd)
	local p = io.popen(cmd .. " 2>&1")
	if not p then return "", false end
	local out = p:read("*a") or ""
	local a, _, code = p:close()
	local ok = (a == true) or (code == 0)
	return out, ok
end

local function aplTicks(env)
	local cmd = "cd '" .. here .. "' && " .. env .. " " .. LUA .. " tools/apl_ticks.lua"
	return sh(cmd)
end

local function countPat(s, pat)
	local n = 0
	for _ in s:gmatch(pat) do n = n + 1 end
	return n
end

--[静态判定只看代码, 不看注释: 修复说明里会写到旧值/旧名字(如"77779 不是邪焰"),
--若不剥注释, 断言会把"解释为什么改"的注释误判成回退。]
local function stripComments(src)
	local out = {}
	local inBlock = false
	for line in (src .. "\n"):gmatch("([^\n]*)\n") do
		if inBlock then
			local e = line:find("]]", 1, true)
			if e then
				inBlock = false
				line = line:sub(e + 2)
			else
				line = ""
			end
		end
		local s = line:find("%-%-%[%[")
		if s then
			local rest = line:sub(s + 4)
			local e = rest:find("]]", 1, true)
			line = line:sub(1, s - 1) .. (e and rest:sub(e + 2) or "")
			if not e then inBlock = true end
		end
		out[#out + 1] = (line:gsub("%-%-.*$", ""))
	end
	return table.concat(out, "\n")
end

-- 取某专精的全部逐拍结果（返回 { "10181", ... }）
local function tickResults(out, key)
	local res = {}
	for id in out:gmatch("@TICK " .. key:gsub(":", ":") .. " %d+ ([^\n]+)") do
		res[#res + 1] = id
	end
	return res
end

-- ================================================================ A1 邪焰 77799
--[判定: 任何 APL 里出现 77779 就是回退(旧值把"邪焰"指到了 77779, 该 ID 不是邪焰)]
local function badFelFlame(src) return src:find("77779", 1, true) ~= nil end

local aff = readFile("APL/mop/APL_AfflictionWarlock.lua") or ""
local dest = readFile("APL/mop/APL_DestroWarlock.lua") or ""
check(not badFelFlame(stripComments(aff)) and aff:find("FelFlame%s*=%s*77799") ~= nil,
	"A1 正向: 熊猫人痛苦术 FelFlame = 77799(77779 已不再被当成邪焰)")
check(not badFelFlame(stripComments(dest)) and dest:find("FelFlame%s*=%s*77799") ~= nil,
	"A1 正向: 熊猫人毁灭术 FelFlame = 77799")
local affOld = aff:gsub("FelFlame%s*=%s*77799", "FelFlame        = 77779")
check(badFelFlame(affOld), "A1 负向对照: 判定函数对旧写法(FelFlame = 77779)必须报错")

-- ================================================================ A2 骷髅旗 114206
local function badSkullBanner(src) return src:find("114203", 1, true) ~= nil end

local arms = readFile("APL/mop/APL_ArmsWarrior.lua") or ""
local fury = readFile("APL/mop/APL_FuryWarrior.lua") or ""
check(not badSkullBanner(stripComments(arms)) and arms:find("SkullBanner%s*=%s*114206") ~= nil,
	"A2 正向: 熊猫人武器战 SkullBanner = 114206(114203 已不再被当成骷髅旗)")
check(not badSkullBanner(stripComments(fury)) and fury:find("SkullBanner%s*=%s*114206") ~= nil,
	"A2 正向: 熊猫人狂暴战 SkullBanner = 114206")
check(badSkullBanner((arms:gsub("SkullBanner%s*=%s*114206", "SkullBanner   = 114203"))),
	"A2 负向对照: 判定函数对旧写法(SkullBanner = 114203)必须报错")

-- ================================================================ A2b 四文件一致性 + TOC 装载登记
--[2026-12-30 总览复核(overview-5.0.0): A1/A2 的修复已在 integration/5.0.0-fixes(代码面 2e5ed1b) 落地.
-- 本轮补一条"四文件 + 装载登记 + 旧 ID 在 APL/mop 全树绝迹"的汇总断言:
-- 只看单个文件的话, "只改了一两处"或"文件没进 TOC(装不上)"都抓不住]
local mopToc = readFile("HuaGuDuo_Mists.toc") or ""
local FOUR_MOP = {
	{ path = "APL/mop/APL_AfflictionWarlock.lua", pat = "FelFlame%s*=%s*77799", name = "痛苦术 邪焰 77799" },
	{ path = "APL/mop/APL_DestroWarlock.lua", pat = "FelFlame%s*=%s*77799", name = "毁灭术 邪焰 77799" },
	{ path = "APL/mop/APL_ArmsWarrior.lua", pat = "SkullBanner%s*=%s*114206", name = "武器战 颅骨战旗 114206" },
	{ path = "APL/mop/APL_FuryWarrior.lua", pat = "SkullBanner%s*=%s*114206", name = "狂暴战 颅骨战旗 114206" },
}
local notLoaded, notFixed = {}, {}
for _, f in ipairs(FOUR_MOP) do
	local tocPath = f.path:gsub("/", "\\")
	if not mopToc:find(tocPath, 1, true) then notLoaded[#notLoaded + 1] = f.path end
	local body = stripComments(readFile(f.path) or "")
	if not body:find(f.pat) then notFixed[#notFixed + 1] = f.name end
end
check(#notLoaded == 0, "A2b 正向: 四份 MoP APL 都登记在 HuaGuDuo_Mists.toc("
	.. (#notLoaded == 0 and "4/4" or table.concat(notLoaded, ",")) .. ")")
check(#notFixed == 0, "A2b 正向: 四份文件的 邪焰/颅骨战旗 ID 均为修后值("
	.. (#notFixed == 0 and "4/4" or table.concat(notFixed, ",")) .. ")")
--[判定只看代码不看注释: 修复说明里会正当地写"77779 不是邪焰", 因此逐文件剥注释后再扫]
local function badIdIn(src)
	local s = stripComments(src)
	return s:find("77779", 1, true) ~= nil or s:find("114203", 1, true) ~= nil
end
local badIdFiles = {}
do
	local p = io.popen("cd '" .. here .. "' && grep -rlE '77779|114203' APL/mop 2>/dev/null")
	local list = {}
	if p then
		for line in p:read("*a"):gmatch("[^\n]+") do list[#list + 1] = line end
		p:close()
	end
	for _, rel in ipairs(list) do
		if badIdIn(readFile(rel) or "") then badIdFiles[#badIdFiles + 1] = rel end
	end
end
check(#badIdFiles == 0, "A2b 正向: APL/mop 全树代码里不再出现旧 ID 77779/114203"
	.. (#badIdFiles == 0 and "" or ("(命中: " .. table.concat(badIdFiles, ",") .. ")")))
check(badIdIn("local x = { FelFlame = 77779 }") and badIdIn("local y = { SkullBanner = 114203 }")
	and not badIdIn("-- 77779 不是邪焰"),
	"A2b 负向对照: 旧 ID 判定能命中注入值, 且不把注释误判")

-- ================================================================ A3 经典旧世冰法语义
--[判定: Era 里 12472=急速冷却(唯一), 11958=寒冰屏障(不得再被写成急速冷却/循环), 且不得再引用"冰冷血脉"]
local function badEraFrost(src)
	if not src:find("ColdSnap%s*=%s*12472") then return true end
	if src:find("11958%s*=%s*%d") then return true end
	if src:find("冰冷血脉", 1, true) then return true end
	if src:find("IcyVeins", 1, true) then return true end
	return false
end

local vfrost = readFile("APL/vanilla/APL_FrostMage.lua") or ""
check(not badEraFrost(stripComments(vfrost)), "A3 正向: 经典旧世冰法 12472=急速冷却, 不引用 11958 行, 无冰冷血脉/IcyVeins")
local oldFrost = [[
local SpellId = {
    Frostbolt  = 10181,
    IcyVeins   = 12472, -- 冰冷血脉
    ColdSnap   = 11958, -- 急速冷却
}
local AuraId = { IcyVeins = 12472 }
]]
check(badEraFrost(oldFrost), "A3 负向对照: 判定函数对旧写法(12472=冰冷血脉/11958=急速冷却)必须报错")

-- ================================================================ A4 85730 known+resolveID 双门
local function badDeadlyCalmGate(src)
	if not src:find("talentCastable(SpellId.DeadlyCalm)", 1, true) then return true end
	if not src:find("Engine.resolveID(id)", 1, true) then return true end
	if not src:find("U.known(id)", 1, true) then return true end
	-- 只加门不删行: 行还在 ActionList 里, 命中时由 known+resolveID 双门拦下;
	-- 删行会让"已学但解析不到"的分支退化成静默跳过, 反而更难排查
	if not src:find("{ SpellId.DeadlyCalm,", 1, true) then return true end
	return false
end

check(not badDeadlyCalmGate(arms), "A4 正向: 武器战 85730 走 known+resolveID 双门, 且行保留在 ActionList")
check(badDeadlyCalmGate([[    if U.known(SpellId.DeadlyCalm) and U.ready(SpellId.DeadlyCalm) and csUp then
        return SpellId.DeadlyCalm
    end]]), "A4 负向对照: 判定函数对旧写法(只有 U.known)必须报错")
check(badDeadlyCalmGate((arms:gsub("{ SpellId%.DeadlyCalm,", "{ 85730,"))),
	"A4 负向对照: 删行/改行(不再是 { SpellId.DeadlyCalm,)也会被判定为回退")

-- ================================================================ A5 113860 可映射
local function badDarkSoulRow(src)
	if not src:find("{ SpellId.DarkSoulMisery,", 1, true) then return true end
	if not src:find("return burstMacroOn and 9000001 or SpellId.DarkSoulMisery", 1, true) then return true end
	return false
end

check(not badDarkSoulRow(aff), "A5 正向: 痛苦术 ActionList 有 113860 真实技能行, 与 Callback 的返回分支对应")
check(badDarkSoulRow((aff:gsub("{ SpellId%.DarkSoulMisery, \"spell\", \"黑暗灵魂：苦难\" },%s*\n", ""))),
	"A5 负向对照: 判定函数对旧写法(缺 113860 行)必须报错")

-- ================================================================ A6 CLEU 走兼容层
local function badDirectCLEU(src) return src:find("CombatLogGetCurrentEventInfo()", 1, true) ~= nil end

local titanCLEU = {
	"APL/titan/APL_RetPaladin.lua", "APL/titan/APL_SurvivalHunter.lua", "APL/titan/APL_CombatRogue.lua",
	"APL/titan/APL_EnhancementShaman.lua", "APL/titan/APL_BloodDK.lua", "APL/titan/APL_DemoWarlock.lua",
	"APL/titan/APL_UnholyDK.lua", "APL/titan/APL_FeralDruid.lua", "APL/titan/APL_FuryWarrior.lua",
	"APL/titan/APL_ArmsWarrior.lua", "APL/titan/APL_FrostDK.lua", "APL/titan/APL_MarksmanHunter.lua",
	"APL/titan/APL_BMHunter.lua", "APL/titan/APL_ShadowPriest.lua", "APL/titan/APL_SubRogue.lua",
}
local directLeft, compatFiles = 0, 0
for _, rel in ipairs(titanCLEU) do
	local src = readFile(rel) or ""
	if badDirectCLEU(stripComments(src)) then directLeft = directLeft + 1 end
	if src:find("Compat.CombatLog", 1, true) then compatFiles = compatFiles + 1 end
end
check(directLeft == 0, "A6 正向: 15 个泰坦 APL 文件里直调 CombatLogGetCurrentEventInfo() 归零")
check(compatFiles == #titanCLEU, "A6 正向: 15 个文件都经 Compat.CombatLog 取 CLEU 参数")
check(badDirectCLEU("local _, subEvent = CombatLogGetCurrentEventInfo()"),
	"A6 负向对照: 判定函数对旧写法(直调)必须报错")

--[A6 负向对照(运行期): 该端没有这个全局时, 旧写法一定抛错 —— 这正是原缺陷]
do
	local saved = CombatLogGetCurrentEventInfo
	CombatLogGetCurrentEventInfo = nil
	local okDirect = pcall(function() return CombatLogGetCurrentEventInfo() end)
	CombatLogGetCurrentEventInfo = saved
	check(not okDirect, "A6 负向对照: 直调缺失的 CombatLogGetCurrentEventInfo 会抛错(旧写法必崩)")
end

-- CLEU 动态: 该端没有 API 时装载 + 真派发 CLEU, 不允许任何回调抛错
local cleuOut, cleuOk = aplTicks("HGD_NO_CLEU=1 HGD_FIRE_CLEU=1 COMPAT_PROFILE=titan APL_DIR=APL/titan")
local cleuFrames = tonumber(cleuOut:match("# cleu%-frames=(%d+)")) or 0
check(cleuOk and countPat(cleuOut, "@CLEUFAIL") == 0 and cleuFrames > 0,
	string.format("A6 正向: CLEU 缺失时 %d 个回调全部不抛错(@CLEUFAIL=0)", cleuFrames))

-- ================================================================ A7 GetTalentInfo 守卫
local function badTalentGuard(src)
	if src:find("select%(5, GetTalentInfo") then return true end
	if not src:find('type(GetTalentInfo) ~= "function"', 1, true) then return true end
	return false
end

local tfrost = readFile("APL/titan/APL_FrostMage.lua") or ""
check(not badTalentGuard(tfrost), "A7 正向: 泰坦冰法 4 处取值都走 talentPoints 守卫(无裸 select(5, GetTalentInfo))")
check(badTalentGuard([[local changqiangCurrPoints = select(5, GetTalentInfo(3, 32)) or 0
local lengfengCurrPoints = select(5, GetTalentInfo(3, 30)) or 3]]),
	"A7 负向对照: 判定函数对旧写法(裸 select(5, GetTalentInfo))必须报错")

--[A7 负向对照(运行期): 没有 GetTalentInfo 的泰坦端必须照样注册满 30 专精(旧写法加载期就中断)]
local talOut, talOk = aplTicks("HGD_NO_TALENT_API=1 COMPAT_PROFILE=titan APL_DIR=APL/titan")
local talReg = countPat(talOut, "@REG ")
check(talOk and countPat(talOut, "@LOADFAIL") == 0 and talReg == 30
	and talOut:find("@REG MAGE:FROST", 1, true) ~= nil,
	string.format("A7 正向: 无 GetTalentInfo 时泰坦注册 %d/30 专精且冰法在册(@LOADFAIL=0)", talReg))

-- ================================================================ A8 神圣牧师重放确定性
local function badHolyDeterminism(src)
	if src:find("for key, sid in pairs(S) do", 1, true) then return true end
	if not src:find("local SOrder = {", 1, true) then return true end
	if src:find("lastActionID", 1, true) then return true end
	return false
end

local holy = readFile("APL/titan/APL_HolyPriest.lua") or ""
check(not badHolyDeterminism(stripComments(holy)), "A8 正向: 神牧行 ID 用固定顺序表 SOrder, 且已无上一拍缓存 lastActionID")
check(badHolyDeterminism([[for _, unit in ipairs(units) do
for key, sid in pairs(S) do]]), "A8 负向对照: 判定函数对旧写法(pairs(S) 定行ID)必须报错")
check(badHolyDeterminism([[local lastActionID = 0
local function APLCallback()
	return lastActionID
end]]), "A8 负向对照: 判定函数对旧写法(返回上一拍缓存)必须报错")

--[A8 动态: 两个独立进程跑同一套拍, 输出必须逐字节一致(Lua 5.4 每次进程哈希序不同,
--旧写法 pairs(S) 会给同一行分到不同 ID → 重放不一致)]
local runA, okA = aplTicks("COMPAT_PROFILE=titan APL_DIR=APL/titan")
local runB, okB = aplTicks("COMPAT_PROFILE=titan APL_DIR=APL/titan")
check(okA and okB and runA == runB and #runA > 0, "A8 正向: 泰坦两进程重放逐字节一致(重放确定)")

--[A8 动态(行 ID 维度): 两进程的 ActionList 行 ID 序列必须完全一致]
local function idsLine(out, key)
	for ln in out:gmatch("@IDS " .. key .. " ([^\n]+)") do return ln end
	return nil
end
local idA = idsLine(aplTicks("HGD_DUMP_IDS=1 COMPAT_PROFILE=titan APL_DIR=APL/titan"), "PRIEST:HOLY")
local idB = idsLine(aplTicks("HGD_DUMP_IDS=1 COMPAT_PROFILE=titan APL_DIR=APL/titan"), "PRIEST:HOLY")
check(idA ~= nil and idA == idB and #idA > 0,
	"A8 正向: 神牧两进程 ActionList 行 ID 序列完全一致(行 ID 固定顺序)")

-- ================================================================ A4 动态(双门)
local a4pos = aplTicks("HGD_CD_ALL=1 HGD_CD_READY=85730,6603 COMPAT_PROFILE=mop APL_DIR=APL/mop APL_ONLY=WARRIOR:ARMS")
local armsTicks = tickResults(a4pos, "WARRIOR:ARMS")
check(armsTicks[1] == "85730", "A4 正向: 双门都通过时 85730(致命平静)会被推荐")
local a4unres = aplTicks("HGD_CD_ALL=1 HGD_CD_READY=85730,6603 HGD_UNRESOLVED_IDS=85730 COMPAT_PROFILE=mop APL_DIR=APL/mop APL_ONLY=WARRIOR:ARMS")
local unresTicks = tickResults(a4unres, "WARRIOR:ARMS")
check(unresTicks[1] ~= nil and unresTicks[1] ~= "85730",
	"A4 负向对照: resolveID 解析不出来时不推荐 85730(第二道门生效)")
local a4unknown = aplTicks("HGD_CD_ALL=1 HGD_CD_READY=85730,6603 HGD_UNKNOWN_IDS=85730 COMPAT_PROFILE=mop APL_DIR=APL/mop APL_ONLY=WARRIOR:ARMS")
local unknownTicks = tickResults(a4unknown, "WARRIOR:ARMS")
check(unknownTicks[1] ~= nil and unknownTicks[1] ~= "85730",
	"A4 负向对照: 未学(known=false)时不推荐 85730(第一道门生效)")

-- ================================================================ A5 动态(113860 真的被返回)
local a5out = aplTicks("HGD_BURST_OFF=1 HGD_CD_ALL=1 HGD_CD_READY=113860,6603 COMPAT_PROFILE=mop APL_DIR=APL/mop APL_ONLY=WARLOCK:AFFLICTION")
local affTicks = tickResults(a5out, "WARLOCK:AFFLICTION")
check(affTicks[1] == "113860", "A5 正向: 爆发宏关闭时痛苦术返回真实技能 113860(有对应 ActionList 行)")

-- ================================================================ A3 动态(可加载/可映射)
local vOut, vOk = aplTicks("COMPAT_PROFILE=vanilla APL_DIR=APL/vanilla")
local vTicks = tickResults(vOut, "MAGE:FROST")
local vBad = 0
for _, id in ipairs(vTicks) do
	if id ~= "10181" and id ~= "6603" then vBad = vBad + 1 end
end
check(vOk and countPat(vOut, "@ERR") == 0 and #vTicks > 0 and vBad == 0,
	string.format("A3 正向: 经典旧世冰法可加载, %d 拍全部落在 ActionList(寒冰箭/普攻)内, 无 @ERR", #vTicks))

-- ================================================================ 1998 拍总口径
local tOut = aplTicks("COMPAT_PROFILE=titan APL_DIR=APL/titan")
local mOut = aplTicks("COMPAT_PROFILE=mop APL_DIR=APL/mop")
local bOut = aplTicks("COMPAT_PROFILE=tbc APL_DIR=APL/tbc")
local totalTicks = countPat(tOut, "@TICK ") + countPat(mOut, "@TICK ")
	+ countPat(bOut, "@TICK ") + countPat(vOut, "@TICK ")
check(totalTicks == 1998, string.format("四端逐拍总量仍为 1998 拍(实得 %d)", totalTicks))

print(string.format("# 用例 %d 条, 失败 %d 条", total, failures))
if failures > 0 then os.exit(1) end
