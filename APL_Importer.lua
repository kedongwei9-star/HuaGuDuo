--[2026-10-14 外部模板导入: 同专精多方案注册表 + 手动选择 + 持久化
-- 设计约束(规格4.1/4.3):
-- 1) HuaGuDuo.APLProfiles[key] 挂多套方案(内置1套+导入N套), key="CLASS:SPEC"
-- 2) HuaGuDuo.APLs[CLASS][SPEC] 始终指向"当前选中"方案的apl对象 -> Executor/Loader零改动
-- 3) 选择持久化在账号级 HuaGuDuoDB.selectedAPL[key]; 导入文本持久化在 HuaGuDuoDB.importedAPLs[key](列表)
-- 4) 加载期只做纯数据登记; SavedVariables在VARIABLES_LOADED回填, 故持久化应用延后到PLAYER_LOGIN
-- 5) 切换复用 Executor.setAPL(战斗中自动走 _specSwitching/PendingAPL 排队), 不旁路已验证施放链]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APLImporter then return HuaGuDuo.APLImporter end

local Importer = {}
HuaGuDuo.APLImporter = Importer

HuaGuDuo.APLProfiles = HuaGuDuo.APLProfiles or {}
local Profiles = HuaGuDuo.APLProfiles

local BUILTIN_ID = "builtin"
local BUILTIN_NAME = "花咕朵内置"

local function splitKey(key)
	if type(key) ~= "string" then return nil, nil end
	return key:match("^(.-):(.*)$")
end

local function getDB()
	local db = _G.HuaGuDuoDB
	if type(db) ~= "table" then return nil end
	return db
end

--[2026-10-14 外部模板导入: 文件加载期登记内置方案为各专精的 builtin profile(纯数据, 不触DB/Executor)]
local function registerBuiltins()
	for class, specs in pairs(HuaGuDuo.APLs or {}) do
		if type(specs) == "table" then
			for spec, apl in pairs(specs) do
				if type(apl) == "table" and apl.ActionList then
					local key = class .. ":" .. spec
					Profiles[key] = Profiles[key] or {}
					local list = Profiles[key]
					local found = false
					for _, p in ipairs(list) do
						if p.id == BUILTIN_ID then p.apl = apl; found = true; break end
					end
					if not found then
						table.insert(list, 1, { id = BUILTIN_ID, name = BUILTIN_NAME, apl = apl, source = "builtin" })
					end
				end
			end
		end
	end
end

local function findProfile(key, id)
	local list = Profiles[key]
	if not (list and id) then return nil, nil end
	local lid = tostring(id):lower()
	for i, p in ipairs(list) do
		if tostring(p.id):lower() == lid then return p, i end
	end
	return nil, nil
end

-- 当前选中id: DB持久化值有效则用之, 否则builtin
function Importer.getSelectedId(key)
	local db = getDB()
	local selId = db and db.selectedAPL and db.selectedAPL[key] or nil
	if selId and findProfile(key, selId) then return selId end
	return BUILTIN_ID
end

function Importer.getProfiles(key)
	return Profiles[key] or {}
end

--[2026-10-14 外部模板导入: 把 APLs[CLASS][SPEC] 重指到选中方案; 同步刷新Loader的SpecGroups缓存(防切天赋用到旧指针)]
local function applySelection(key)
	local class, spec = splitKey(key)
	if not (class and spec) then return end
	local list = Profiles[key]
	if not list then return end
	local selId = Importer.getSelectedId(key)
	local chosen = select(1, findProfile(key, selId)) or list[1]
	if not chosen then return end
	if HuaGuDuo.APLs and HuaGuDuo.APLs[class] then
		HuaGuDuo.APLs[class][spec] = chosen.apl
	end
	if HuaGuDuo.SpecGroups then
		for _, rec in pairs(HuaGuDuo.SpecGroups) do
			if rec and rec.key == key then rec.apl = chosen.apl end
		end
	end
	return chosen
end

-- 若key是玩家当前激活专精, 立即走Executor.setAPL生效(战斗中由setAPL内部排队)
local function activateIfCurrent(key)
	local curKey = HuaGuDuo.APL and HuaGuDuo.APL.key
	if curKey ~= key then return false end
	local class, spec = splitKey(key)
	local pointed = class and HuaGuDuo.APLs and HuaGuDuo.APLs[class] and HuaGuDuo.APLs[class][spec] or nil
	if not pointed or pointed == HuaGuDuo.APL then return false end
	if HuaGuDuo.Executor and HuaGuDuo.Executor.setAPL then
		local ok = HuaGuDuo.Executor.setAPL(pointed)
		if ok and HuaGuDuo.UI and HuaGuDuo.UI.syncBurst then
			HuaGuDuo.UI.syncBurst()
			if HuaGuDuo.UI.rebuildBurst then HuaGuDuo.UI.rebuildBurst() end
			if HuaGuDuo.UI.syncHeal then HuaGuDuo.UI.syncHeal() end
			if HuaGuDuo.UI.rebuildHeal then HuaGuDuo.UI.rebuildHeal() end
		end
		return ok == true
	end
	return false
end

--[2026-10-14 外部模板导入: 切换方案 = 写持久化 + 重指APLs指针 + 当前专精立即setAPL]
function Importer.select(key, id)
	local p = findProfile(key, id)
	if not p then return false, "方案不存在: " .. tostring(id) end
	local db = getDB()
	if db then
		db.selectedAPL = db.selectedAPL or {}
		db.selectedAPL[key] = p.id
	end
	applySelection(key)
	activateIfCurrent(key)
	return true, p
end

--[2026-11-03 前向声明修复: currentSpecKey定义在本文件后段, cycleNext引用时必须
-- 先声明local再赋值, 否则解析成全局nil → "attempt to call a nil value"(实测报错)]
local currentSpecKey

--[2026-10-21 循环切换APL方案: 按键触发, 在当前专精的所有方案(内置+导入)间循环切换.
-- 战斗中安全: setAPL内部走PendingAPL排队, 不触碰受保护帧; 仅1套方案时提示并跳过]
function Importer.cycleNext(key)
	key = key or currentSpecKey()
	if not key then return false, "未识别当前专精" end
	local list = Profiles[key]
	if not list or #list == 0 then return false, "当前专精无可用方案" end
	if #list == 1 then return false, "当前专精仅有内置方案, 无需切换" end
	local selId = Importer.getSelectedId(key)
	local _, curIdx = findProfile(key, selId)
	if not curIdx then curIdx = 1 end
	local nextIdx = curIdx + 1
	if nextIdx > #list then nextIdx = 1 end
	local nextP = list[nextIdx]
	return Importer.select(key, nextP.id)
end

--[2026-10-19 质检修复I2: evtListeners/evtDispatcher/fakeCreateFrame移入buildSandbox局部, 每sandbox独立, 避免跨方案泄漏]

local SANDBOX_EXTRA = {
	pairs = pairs, ipairs = ipairs, select = select, type = type, next = next,
	tostring = tostring, tonumber = tonumber, unpack = unpack,
	pcall = pcall, error = error, assert = assert,
	setmetatable = setmetatable, getmetatable = getmetatable, rawget = rawget, rawset = rawset, rawequal = rawequal,
	math = math, string = string, table = table,
	CreateFrame = nil, InCombatLockdown = InCombatLockdown, print = print,
	UIParent = {},
	--[2026-10-14 外部模板导入: 显式放行战斗日志读取(只读解析, 模板的挥砍计时需要;
	-- 前缀白名单覆盖不到它, 已在客户端API核查清单中确认存在]
	CombatLogGetCurrentEventInfo = CombatLogGetCurrentEventInfo,
	--[2026-10-14 外部模板导入: 显式放行 CheckInteractDistance(只读距离检测, 模板距离口径对齐需要;
	-- 前缀白名单覆盖不到 "Check", 已在Engine.lua大量使用且经API核查确认存在]
	CheckInteractDistance = CheckInteractDistance,
	--[2026-10-15 外部模板导入: RegisterStateDriver/UnregisterStateDriver是受保护函数, 模板代码调用会导致界面行为失效.
	-- 替换为空操作]
	RegisterStateDriver = function(...) end,
	UnregisterStateDriver = function(...) end,
}
--[2026-10-15 沙箱加固: 原前缀白名单(Get/Unit/Is/C_/HGD_/Has)覆盖不到WoW全局常量与命名空间
-- (NUM_BAG_SLOTS/INVSLOT_RANGED/C_Container/strtrim/SetCVar 等) -> 解析为nil -> 运行时报
-- 'for' limit must be a number / attempt to index nil. 真机实证: 兽王猎模板第124行
-- `for bag = 0, NUM_BAG_SLOTS do` 报错即此因(离线语料审计: 16个常量/命名空间 + 4个函数型全局被白名单拒).
-- 改为"黑名单式全量回退真_G": 未在env显式提供的键一律回退, 仅屏蔽代码加载/调试类(防导入模板自加载或改环境);
-- 保证任意专精模板引用的WoW API/常量均可解析, 不再需要逐个专精补白名单]
local SANDBOX_DENY = {
	loadstring = true, load = true, dofile = true, loadfile = true, require = true,
	setfenv = true, getfenv = true, module = true, debug = true, _G = true, _ENV = true,
}
--[2026-10-14 外部模板导入: 距离口径对齐. 外部模板期望精细码数(5/10/20/30...),
-- 而 HuaGuDuo.Engine.getRange 返回 CheckInteractDistance 档位(10/11/28/30/999). 若直接用 Engine 档位,
-- 原文中 targetDist<=8(奉献)与<=7(神圣风暴中距离)会恒假, 决策输出产生分歧.
-- 此处将档位映射为兼容码数, 使阈值判定语义一致; 其余Engine方法透传.
-- 已知边缘: CheckInteractDistance最低档为9.9码, 无法区分≤8码与8-9.9码, 该区间统一映射为5码(近战档)]
local function extRangeCode(unit)
	unit = unit or "target"
	if not UnitExists(unit) then return 999 end
	if CheckInteractDistance then
		if CheckInteractDistance(unit, 3) then return 5 end   -- ≤9.9码(Duel档) → 5码(近战档)
		if CheckInteractDistance(unit, 2) then return 10 end  -- ≤11.1码(Trade档) → 10码
		if CheckInteractDistance(unit, 4) then return 20 end  -- ≤28码(Follow档) → 20码
		if CheckInteractDistance(unit, 1) then return 30 end  -- ≤30码(Inspect档) → 30码
	end
	return 999
end

--[2026-11-01 污点修复: 不跨插件调用第三方距离库.
-- 原实现曾在战斗中每帧经 LibStub 调用其它插件内嵌库的 GetRange 两次,
-- 即把外部插件的代码拉进本插件的执行路径 -> 对方报 ADDON_ACTION_BLOCKED.
-- 现只走客户端只读 API(CheckInteractDistance 档位), 与内置模板的 Engine.getRange 同口径, 全程不执行
-- 任何其它插件的代码. 代价: 8~9.9码环带无法与9.9码以下区分(统一按近战档 0~5), 该带仅影响
-- 少数 targetDist<=8 判定]
local function extRangeBounds(unit)
	unit = unit or "target"
	if not UnitExists(unit) then return nil, nil end
	if CheckInteractDistance then
		if CheckInteractDistance(unit, 3) then return 0, 5 end    -- ≤9.9码(Duel档)
		if CheckInteractDistance(unit, 2) then return 5, 10 end   -- ≤11.1码(Trade档)
		if CheckInteractDistance(unit, 4) then return 10, 20 end  -- ≤28码(Follow档)
		if CheckInteractDistance(unit, 1) then return 20, 30 end  -- ≤30码(Inspect档)
	end
	return nil, nil
end
--[2026-10-15 外部模板导入 修复: CheckRange 基于 extRangeBounds 双值判定; AOE计数的8码环带口径一致]
local function extCheckRange(unit, range, operator)
	if not unit then return false end
	if type(range) ~= "number" then range = tonumber(range) end
	if not range then return false end
	local mn, mx = extRangeBounds(unit)
	if operator == "<=" then
		return (mx or 999) <= range
	else
		return (mn or 0) >= range
	end
end

--[2026-10-16 外部模板导入 修复兽王猎爆发宏(9999999)恒亮:
-- 外部模板的CD口径 = 未学会/不可用/空装备槽一律返回999, 就绪返回0, CD中返回剩余秒.
-- 真机双跑实证: 原垫片直接映射 Engine.getSpellCD/getItemCD, 而Engine对"未知技能"(如非本族种族技能)
-- 与"空饰品槽"(13/14无装备)均返回0 -> 导入模板爆发分支 shixinCD<=castWindow(0.4) 逐帧恒真
-- -> 远程爆发宏被恒定推荐, 正常循环全部被压.
-- 语义以外部模板自带的 getSpellCDHubert/getItemCDHubert 为准; 其他世代模板中
-- (getSpellCD(id) or 999) 写法亦可佐证.
-- 全部API已在客户端API核查清单中确认存在]
local EXT_CD_UNAVAILABLE = 999
-- 时光服GCD探针(61304 "公共冷却时间", copyOf 1): 不在法术书内但模板用它读GCD剩余, 必须按"可用"处理
local EXT_KNOWN_PASS = { [61304] = true }
--[2026-10-16 全专精影响面复核(100份解码语料扫描):
-- 1) 同类爆发误推不仅兽王猎: 冰法/暗牧(HasBurstReady)/元素萨/射击猎(双饰品分支无守卫)等,
--    均把未知种族技能或空13/14饰品槽当就绪 -> 爆发宏恒亮.
-- 2) 时光服自定技能ID(>=1,000,000)其中部分虽已学会但 IsSpellKnown 返回false(服务器法术书外授予),
--    为覆盖任意自定义ID, 对>=1,000,000的ID一律免 IsSpellKnown, 仅凭冷却API的 enabled/start 判定;
--    不存在/未授予的自定义ID该API返回 enabled~=1, 仍为999. 种族技能均为5位ID, 不受此放宽影响.]
local function extSpellCD(id)
	local spellId = tonumber(id)
	if not spellId or spellId <= 0 then return EXT_CD_UNAVAILABLE end
	if spellId == 61305 then return EXT_CD_UNAVAILABLE end -- 61305(黑猫变形术)永远不可用
	local Expansion = HuaGuDuo.Expansion
	local start, duration, enabled
	if Expansion and Expansion.GetSpellCooldown then
		start, duration, enabled = Expansion.GetSpellCooldown(spellId)
	else
		local ok, s, d, en = pcall(GetSpellCooldown, spellId)
		if not ok then return EXT_CD_UNAVAILABLE end
		start, duration, enabled = s, d, en
	end
	if enabled ~= 1 then return EXT_CD_UNAVAILABLE end
	if start and start ~= 0 then
		return math.max(0, start + (duration or 0) - GetTime())
	end
	if spellId < 1000000 and not EXT_KNOWN_PASS[spellId] then
		local known
		if Expansion and Expansion.IsSpellKnown then
			known = Expansion.IsSpellKnown(spellId)
		else
			local knownOk, k = pcall(IsSpellKnown, spellId)
			known = knownOk and k or nil
		end
		if not known then return EXT_CD_UNAVAILABLE end
	end
	return 0
end
local function extItemCD(id)
	local itemId = tonumber(id)
	if not itemId or itemId <= 0 then return EXT_CD_UNAVAILABLE end
	local Expansion = HuaGuDuo.Expansion
	local start, duration, usable
	if itemId <= 19 then
			--[2026-10-19 质检修复I5: 装备槽位最大19, 原<=30会把背包物品误判为装备槽]
			-- 装备槽位(10手套/13/14饰品等): 空槽或无Use效果时第三返回值~=1 -> 999
		if Expansion and Expansion.GetInventoryItemCooldown then
			start, duration, usable = Expansion.GetInventoryItemCooldown("player", itemId)
		else
			local ok, s, d, u = pcall(GetInventoryItemCooldown, "player", itemId)
			if not ok then return EXT_CD_UNAVAILABLE end
			start, duration, usable = s, d, u
		end
	else
		if Expansion and Expansion.GetItemCooldown then
			start, duration, usable = Expansion.GetItemCooldown(itemId)
		else
			local fn = (C_Container and C_Container.GetItemCooldown) or _G.GetItemCooldown
			if type(fn) ~= "function" then return EXT_CD_UNAVAILABLE end
			local ok, s, d, u = pcall(fn, itemId)
			if not ok then return EXT_CD_UNAVAILABLE end
			start, duration, usable = s, d, u
		end
	end
	if usable ~= 1 then return EXT_CD_UNAVAILABLE end
	if start and start ~= 0 then
		return math.max(0, start + (duration or 0) - GetTime())
	end
	return 0
end

--[2026-10-15 外部模板导入: 公共接口段不在模板包内, 由花咕朵沙箱提供兼容实现.
-- getBuff/getDebuff/getTargetDeadTime 映射 HuaGuDuo.Engine 同名方法;
-- getSpellCD/getItemCD 2026-10-16起改为上述口径垫片]
local function buildExtCommon(extEngine)
	return {
		getSpellCD = extSpellCD,
		--[2026-10-15 外部模板导入: 模板假设getBuff/getDebuff无光环时返回0而非nil,
		-- 否则 local rem = getDebuff(...) 后 rem-gcdRemain 会算术错误. 此处强制默认0]
		getBuff = function(unit, id, filter)
			local r, n = extEngine.getBuff(unit, id, filter)
			return r or 0, n or 0
		end,
		getDebuff = function(unit, id, filter)
			local r, n = extEngine.getDebuff(unit, id, filter)
			return r or 0, n or 0
		end,
		getItemCD = extItemCD, --[2026-10-16] 口径: 空槽/无Use效果返回999
		getTargetDeadTime = function(pct) return extEngine.getTargetDeadTime(pct) end,
		registerAPL = function(env) end, -- 花咕朵直接从沙箱模板表提取, 无需注册
	}
end

local function buildSandbox()
	local env = {}
	for k, v in pairs(SANDBOX_EXTRA) do env[k] = v end
	--[2026-10-19 质检修复I2: 每sandbox独立evtListeners/evtDispatcher/fakeCreateFrame, 避免跨方案泄漏]
	local evtListeners = {}
	local evtDispatcher = CreateFrame("Frame")
	evtDispatcher:SetScript("OnEvent", function(_, event, ...)
		local set = evtListeners[event]
		if not set then return end
		--[2026-10-19 质检修复I1: pairs遍历中UnregisterEvent会突变表导致未定义行为, 先收集再遍历]
		local frames = {}
		for f in pairs(set) do frames[#frames + 1] = f end
		for _, f in ipairs(frames) do
			local h = rawget(f, "_onEvent")
			if h then pcall(h, f, event, ...) end
		end
	end)
	local function fakeCreateFrame(frameType, name, parent, template)
		local fake = { _events = {} }
		function fake:RegisterEvent(ev)
			if type(ev) ~= "string" or ev == "" then return end
			if not evtListeners[ev] then
				evtListeners[ev] = {}
				pcall(function() evtDispatcher:RegisterEvent(ev) end)
			end
			evtListeners[ev][fake] = true
			fake._events[ev] = true
		end
		function fake:RegisterUnitEvent(ev, ...)
			if type(ev) ~= "string" or ev == "" then return end
			local uargs = { ... }
			if not evtListeners[ev] then
				evtListeners[ev] = {}
				pcall(function() evtDispatcher:RegisterUnitEvent(ev, unpack(uargs)) end)
			end
			evtListeners[ev][fake] = true
			fake._events[ev] = true
		end
		function fake:UnregisterEvent(ev)
			local set = evtListeners[ev]
			if set then set[fake] = nil end
			fake._events[ev] = nil
		end
		function fake:UnregisterAllEvents()
			for ev in pairs(fake._events) do fake:UnregisterEvent(ev) end
		end
		function fake:SetScript(name, fn)
			if name == "OnEvent" then rawset(fake, "_onEvent", fn) end
		end
		function fake:Show() end
		function fake:Hide() end
		function fake:SetSize(...) end
		function fake:SetPoint(...) end
		function fake:SetParent(...) end
		function fake:SetFrameStrata(...) end
		function fake:SetFrameLevel(...) end
		function fake:ClearAllPoints() end
		return fake
	end
	env.CreateFrame = fakeCreateFrame
	--[2026-10-14 外部模板导入: 导入沙箱内 Engine.getRange 替换为兼容口径, 其余方法透传真实Engine.
	-- 2026-10-16: getSpellCD/getItemCD同样覆盖为口径垫片——部分世代模板直接调用
	-- Engine.getSpellCD/Engine.getItemCD, 不经公共接口入口; 仅覆盖沙箱代理表, 插件内置模板使用的真实Engine不受影响]
	local extEngine = setmetatable({
		getRange = extRangeCode,
		getSpellCD = extSpellCD,
		getItemCD = extItemCD,
		--[2026-10-19 质检修复I3: extEngine代理表补getBuff/getDebuff nil→0垫片, 与公共接口双轨一致]
		getBuff = function(unit, id, filter)
			local r, n = HuaGuDuo.Engine.getBuff(unit, id, filter)
			return r or 0, n or 0
		end,
		getDebuff = function(unit, id, filter)
			local r, n = HuaGuDuo.Engine.getDebuff(unit, id, filter)
			return r or 0, n or 0
		end,
	}, { __index = HuaGuDuo.Engine })
	--[2026-10-15 外部模板导入: 每个沙箱独立模板环境表, 模板向其写入 Callback/ActionList.
	-- 预置config默认值(模板读取 config.xxx 做开关判断)]
	env.template = {
		config = {
			enableDivinePrayer = true,
			enableSealTwisting = true,
			autoBomb = true,
			alwaysWisdom = false,
			useGlovesAuto = true,
		},
	}
	--[2026-10-15 历史外部模板的数据约定别名(第三方格式, 仅导入沙箱内提供, 与本插件自身命名无关)]
	env.aura_env = env.template
	env.WAParam = { config = env.template.config }
	--[2026-11-02 熊猫人移植: 沙箱公共接口命名去特征化。
	-- 旧版沿用外部模板的缩写前缀, 本插件对外为独立品牌, 统一改为 HGD_ 前缀, 并同时提供
	-- 无前缀的通用短名(getSpellCD/getBuff/...), 使依赖公共接口的导入模板照常运行]
	local extCommon = buildExtCommon(extEngine)
	env.HGD_Common = extCommon
	env.HGD_getSpellCD = function(id) return extCommon.getSpellCD(id) end
	env.HGD_getBuff = function(unit, id, filter) return extCommon.getBuff(unit, id, filter) end
	env.HGD_getDebuff = function(unit, id, filter) return extCommon.getDebuff(unit, id, filter) end
	env.HGD_getItemCD = function(id) return extCommon.getItemCD(id) end
	env.HGD_getTargetDeadTime = function(pct) return extCommon.getTargetDeadTime(pct) end
	env.HGD_registerAPL = function(ae) end
	env.getSpellCD = env.HGD_getSpellCD
	env.getBuff = env.HGD_getBuff
	env.getDebuff = env.HGD_getDebuff
	env.getItemCD = env.HGD_getItemCD
	env.getTargetDeadTime = env.HGD_getTargetDeadTime
	env.registerAPL = env.HGD_registerAPL
	--[2026-10-15 外部模板导入: 模板顶部检查WOW版本常量, 按客户端实际项目号提供]
	--[2026-11-02 熊猫人移植] 项目号按实际客户端分流: 5.5.4 属 Mists(22), 旧版写死 11(Wrath)
	-- 会让导入模板的版本门(if WOW_PROJECT_ID==WOW_PROJECT_MISTS_CLASSIC)整段跳过。
	env.WOW_PROJECT_WRATH_CLASSIC = 11
	env.WOW_PROJECT_MISTS_CLASSIC = 22
	env.WOW_PROJECT_CLASSIC = 2
	env.WOW_PROJECT_ID = (HuaGuDuo.Expansion and HuaGuDuo.Expansion.build >= 50000) and 22 or 11
	--[2026-11-01 污点修复: 正式服API在旧客户端不存在时, 不向_G注入全局兜底(会污染其它插件执行路径);
	-- 现只在沙箱内提供同名函数, 导入模板照常可用, _G 保持干净]
	env.IsEncounterInProgress = function()
		return HuaGuDuo.Engine.inEncounter()
	end
	--[2026-10-15 沙箱加固 修正: HuaGuDuo.AuraQuery 只是布尔哨兵(true), 不能当命名空间用.
	-- 部分模板世代以 AuraQuery.HGD_GetUnitBuff 形式取光环桥接 -> 构造桥接表, 任意字符串键回退到
	-- 插件同名全局(插件把 HGD_* 都定义为裸全局), 避免 true.HGD_GetUnitBuff 索引报错]
	local auraNs = setmetatable({}, { __index = function(_, k)
		if type(k) == "string" then return _G[k] end
	end })
	env.HuaGuDuo = { Engine = extEngine, AuraQuery = auraNs, Executor = HuaGuDuo.Executor }
	--[2026-10-15 沙箱加固: 部分模板世代以裸全局访问引擎/桥接(Engine.getRange / AuraQuery.HGD_GetUnitBuff),
	-- 插件自身未定义同名全局, 需在沙箱内显式提供, 否则 nil 索引报错]
	env.Engine = extEngine
	env.AuraQuery = auraNs
	env.Executor = HuaGuDuo.Executor
	--[2026-10-19 沙箱加固: GetSpellInfo按名查询仅对"已学会进法术书"的技能有效; 导入模板
	-- (如 `local railgunCT=(select(4,GetSpellInfo("月神轨道炮")))/1000`) 在未学会该技能的角色上会得到nil,
	-- select(4,nil)参与算术即报错"attempt to perform arithmetic on a nil value".
	-- 处理: 名查失败返回安全壳(名原样/读条5000ms兜底, 与内置模板的"or 5000"口径一致), 保证任何
	-- 专精模板在任意角色上都不崩溃. 已学会技能时完全透传真实API, 行为零差异]
	local realGetSpellInfo = _G.GetSpellInfo
	env.GetSpellInfo = function(q)
		local n, r, i, ct, minR, maxR, sid = realGetSpellInfo(q)
		if n == nil then
			return tostring(q), nil, nil, 5000, 0, 0, nil
		end
		return n, r, i, ct, minR, maxR, sid
	end
	--[2026-10-19 质检修复I6: env.HuaGuDuoDB原构建期快照, SavedVariables回填后失效. 删除直接赋值, 让__index动态回退到_G.HuaGuDuoDB]
	-- env.HuaGuDuoDB 由 __index 元方法动态回退到 _G.HuaGuDuoDB, 保证SavedVariables回填后读取最新值
	--[2026-10-15 外部模板导入: 模板通过_G动态访问WoW API(如_G["GetSpellInfo"]).
	-- 将_G指向沙箱env自身, 既满足访问需求又不突破沙箱隔离]
	env._G = env
	setmetatable(env, { __index = function(_, k)
		--[2026-10-15 沙箱加固: 未显式提供的键全量回退真_G(仅 SANDBOX_DENY 除外), 见上方说明]
		if type(k) ~= "string" or SANDBOX_DENY[k] then return nil end
		return _G[k]
	end })
	return env
end

--[2026-10-14 外部模板导入: 从文本体构建APL对象并校验契约(key/ActionList/Callback/Name), key强制对齐DB记录.
-- 若body为社区导入字符串(!WA:2!...), 先经 HGD_StringDecode 解码提取模板明文段列表再逐段加载]
local function buildFromBody(key, body)
		if type(body) ~= "string" or body == "" then return nil, "内容为空" end
		local env = buildSandbox()
		local apl
		local segKeep
		local allCode = body
		--[2026-10-21 导入模板配置自动补全: 模板的开关值(read config.xxx)原本由外部配置系统提供,
		-- 直接粘贴txt明文导入时模板环境config仅有沙箱预置5个键, 大量开关(如autoJingxiang/
		-- autoKuangyenuhuo)为nil→对应技能分支恒假→不推荐. 扫描模板代码中所有config.xxx引用,
		-- 对缺失键按类型补默认值(布尔=true, 数字=pestilenceTargets=2, 字符串=swl_notUseDuochongsheji="").
		-- 字符串导入时harvestConfig已写入真实值, 此处仅补nil不覆盖]
		local function autofillConfig(codeText)
			if type(codeText) ~= "string" or not env.template or type(env.template.config) ~= "table" then return end
			local cfg = env.template.config
			for k in string.gmatch(codeText, "config%.([%w_]+)") do
				if cfg[k] == nil then
					if k == "pestilenceTargets" then cfg[k] = 2
					elseif k == "swl_notUseDuochongsheji" then cfg[k] = ""
					else cfg[k] = true end
				end
			end
		end
		--[2026-10-14 外部模板导入: 自动识别社区编码字符串并解码为模板段列表]
		local StringDecode = HuaGuDuo.StringDecode
		if StringDecode and StringDecode.isImportString(body) then
			local segments, dtOrErr = StringDecode.decodeImportString(body)
			if not segments then return nil, "解码失败: " .. tostring(dtOrErr) end
			--[2026-10-15 沙箱加固: 保留解码段文本供运行时报错定位(Executor打印报错行源码)]
			segKeep = segments
			--[2026-10-15 外部模板导入: 导入串内config携带作者默认/用户当前开关值
			-- (鸟德: Starfall/ForceOfNature/Innervate/Prepull), 逐段执行前合并进沙箱config,
			-- 保证导入模板与原作者环境的开关口径一致(否则作者侧显示星辰坠落/自然之力而插件侧永不推荐)]
			--[2026-10-15 沙箱加固: 原仅读 dtOrErr.d.config, 整包(多光环)导入时config位于嵌套层
			-- (如 c[i].d.config) 会漏键 -> 阈值nil参与比较直接报错/开关失真. 改为递归收集所有嵌套
			-- config标量键值; 遍历顺序对齐 findAPLCode(数组按序 + 非数组键)保证结果确定; seen防环防重复]
			local function harvestConfig(v, seen, depth)
				if type(v) ~= "table" or depth > 8 then return end
				seen = seen or {}
				if seen[v] then return end
				seen[v] = true
				local cfg = v.config
				if type(cfg) == "table" then
					for ck, cv in pairs(cfg) do
						local tv = type(cv)
						if tv == "boolean" or tv == "number" or tv == "string" then
							env.template.config[ck] = cv
						end
					end
				end
				local n = #v
				for i = 1, n do harvestConfig(v[i], seen, depth + 1) end
				--[2026-11-04 修复: 非数组键pairs遍历序跨会话随机(LuaJIT哈希随机化), 多层嵌套config同名键
				-- 值不同时合并结果跨会话不确定. 收集后按tostring排序再递归, 与 HGD_StringDecode 多段排序口径一致]
				local hk = {}
				for k in pairs(v) do
					if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then
						hk[#hk + 1] = k
					end
				end
				table.sort(hk, function(a, b) return tostring(a) < tostring(b) end)
				for _, k in ipairs(hk) do harvestConfig(v[k], seen, depth + 1) end
			end
			if type(dtOrErr) == "table" then harvestConfig(dtOrErr, nil, 0) end
			--[2026-10-15 外部模板导入: 一份导入串可含多段代码(公共接口+各专精模板), 逐段loadstring到同一env执行.
			-- 不能拼接(超200局部变量上限); 每段共享env使公共接口定义的函数对后续模板可见]
			for i, seg in ipairs(segments) do
				local fn, lerr = loadstring(seg)
				if not fn then return nil, string.format("第%d段语法错误: %s", i, tostring(lerr)) end
				setfenv(fn, env)
				local ok, r = pcall(fn)
				if not ok then return nil, string.format("第%d段执行错误: %s", i, tostring(r)) end
				if type(r) == "table" then apl = r end
			end
			allCode = table.concat(segments, "\n")
		else
			local fn, err = loadstring(body)
			if not fn then return nil, "语法错误: " .. tostring(err) end
			setfenv(fn, env)
			local ok, r = pcall(fn)
			if not ok then return nil, "执行错误: " .. tostring(r) end
			apl = r
		end
		--[2026-10-21 配置自动补全: 扫描模板代码中所有config.xxx引用, 补全缺失键默认值(见上方autofillConfig说明).
		-- 在代码执行后调用, 避免覆盖模板内部对config的显式赋值(如DK的 config = config or {})]
		autofillConfig(allCode)
		--[2026-10-15 外部模板导入: 部分模板不return对象, 而是写入沙箱模板环境的 APLCallback/APLActionList.
		-- 若未返回表, 则从模板环境提取 Callback 与 ActionList 构造APL对象]
		if type(apl) ~= "table" then
			local ae = env.template
			if type(ae) == "table" then
				local cb = ae.APLCallback or ae.Callback or ae.callback
				local al = ae.APLActionList or ae.ActionList or ae.actionList
				if type(cb) == "function" and type(al) == "table" and #al > 0 then
					apl = { Callback = cb, ActionList = al, Name = ae.APLName or "导入APL" }
				elseif type(ae.APL) == "table" then
					apl = ae.APL
				end
			end
		end
		if type(apl) ~= "table" then return nil, "内容未返回APL对象且模板环境中无APL数据" end
		if type(apl.Callback) ~= "function" then return nil, "缺少Callback函数" end
		if type(apl.ActionList) ~= "table" or #apl.ActionList == 0 then return nil, "缺少ActionList" end
		if type(apl.Name) ~= "string" or apl.Name == "" then apl.Name = "导入APL" end
		apl.key = key
		--[2026-10-21 配置桥接: 导入模板的Callback闭包读模板环境config(导入串烘焙值),
		-- 而apl对象本身无config字段——UI决策开关写入apl.config落空、存档回灌无处落地, 用户配置
		-- 永远影响不到导入模板. 暴露同一表引用给apl.config, UI写入/存档回灌即直达沙箱config]
		if apl.config == nil and type(env.template) == "table" and type(env.template.config) == "table" then
			apl.config = env.template.config
		end
		--[2026-10-15 沙箱加固: 挂载解码段文本, 供 Executor 在 Callback 报错时打印具体源码行]
		if segKeep then apl._importSegs = segKeep end
		return apl
end

--[2026-10-14 外部模板导入: 登记一套导入方案为同专精profile(内存层); 已存在同id则替换重建]
function Importer.registerImported(key, entry)
	if type(entry) ~= "table" or type(entry.id) ~= "string" or entry.id == "" then
		return false, "导入条目缺少id"
	end
	if entry.id == BUILTIN_ID then return false, "id保留字: builtin" end
	local class, spec = splitKey(key)
	if not (class and spec and HuaGuDuo.APLs and HuaGuDuo.APLs[class] and HuaGuDuo.APLs[class][spec]) then
		return false, "未知专精: " .. tostring(key)
	end
	local apl, err = buildFromBody(key, entry.body)
	if not apl then return false, err end
	Profiles[key] = Profiles[key] or {}
	local list = Profiles[key]
	local existing, idx = findProfile(key, entry.id)
	local prof = { id = entry.id, name = entry.name or entry.id, apl = apl, source = entry.source or "import" }
	if existing then
		list[idx] = prof
	else
		table.insert(list, prof)
	end
	-- 若该导入项正是当前选中, 重建后需重指指针保持生效
	if Importer.getSelectedId(key) == entry.id then
		applySelection(key)
	end
	return true, prof
end

--[2026-10-14 外部模板导入: 删除导入方案(仅限导入项); 若为当前选中则回落builtin并立即生效]
function Importer.delete(key, id)
	local p, idx = findProfile(key, id)
	if not p then return false, "方案不存在: " .. tostring(id) end
	if p.id == BUILTIN_ID then return false, "内置方案不可删除" end
	table.remove(Profiles[key], idx)
	local db = getDB()
	if db then
		if db.importedAPLs and db.importedAPLs[key] then
			local lst = db.importedAPLs[key]
			for i = #lst, 1, -1 do
				if tostring(lst[i] and lst[i].id):lower() == tostring(id):lower() then
					table.remove(lst, i)
				end
			end
			if #lst == 0 then db.importedAPLs[key] = nil end
		end
		if db.selectedAPL and tostring(db.selectedAPL[key]):lower() == tostring(id):lower() then
			db.selectedAPL[key] = nil
		end
	end
	applySelection(key)
	activateIfCurrent(key)
	return true, p
end

--[2026-10-14 外部模板导入: 登录时装载全部持久化导入方案并应用选择; 单条失败仅打印不中断其余]
local function loadAllImported()
	local db = getDB()
	if not db then return end
	db.importedAPLs = db.importedAPLs or {}
	db.selectedAPL = db.selectedAPL or {}
	for key, lst in pairs(db.importedAPLs) do
		if type(lst) == "table" then
			for _, entry in ipairs(lst) do
				local ok, err = Importer.registerImported(key, entry)
				if not ok then
					print("花咕朵[apl] 导入方案装载失败 [" .. tostring(key) .. "/" .. tostring(entry and entry.id) .. "]: " .. tostring(err))
				end
			end
		end
	end
	for key in pairs(Profiles) do applySelection(key) end
	-- Loader的PLAYER_LOGIN先跑(注册更早), 此处统一纠正: 当前专精应指向选中方案
	activateIfCurrent(HuaGuDuo.APL and HuaGuDuo.APL.key)
end

local bootF = CreateFrame("Frame")
bootF:RegisterEvent("PLAYER_LOGIN")
bootF:SetScript("OnEvent", function(self)
	self:UnregisterEvent("PLAYER_LOGIN")
	loadAllImported()
end)

-- ===== /hgd apl 命令后端 =====

currentSpecKey = function()
	if HuaGuDuo.APL and HuaGuDuo.APL.key then return HuaGuDuo.APL.key end
	if HuaGuDuo.APLLoader and HuaGuDuo.APLLoader.GetSpecKey then
		return HuaGuDuo.APLLoader.GetSpecKey()
	end
	return nil
end

function Importer.cmdList()
	local key = currentSpecKey()
	if not key then print("花咕朵[apl] 未识别当前专精") return end
	local list = Profiles[key] or {}
	local selId = Importer.getSelectedId(key)
	print("花咕朵[apl] 当前专精 " .. key .. " 共" .. #list .. "套方案:")
	for _, p in ipairs(list) do
		local mark = (p.id == selId) and "[当前]" or "      "
		local src = (p.source == "builtin") and "内置" or tostring(p.source)
		print("  " .. mark .. " " .. tostring(p.id) .. " - " .. tostring(p.name) .. " (来源: " .. src .. ")")
	end
end

function Importer.cmdUse(arg)
	local key = currentSpecKey()
	if not key then print("花咕朵[apl] 未识别当前专精") return end
	if not arg or arg == "" then print("花咕朵[apl] 用法: /hgd apl use <id>  (先用 /hgd apl list 查看)") return end
	local ok, res = Importer.select(key, arg)
	if ok then
		print("花咕朵[apl] 已选择方案: " .. tostring(res.name) .. " (" .. key .. ")")
	else
		print("花咕朵[apl] " .. tostring(res))
	end
end

function Importer.cmdDelete(arg)
	local key = currentSpecKey()
	if not key then print("花咕朵[apl] 未识别当前专精") return end
	if not arg or arg == "" then print("花咕朵[apl] 用法: /hgd apl delete <id>") return end
	local ok, res = Importer.delete(key, arg)
	if ok then
		print("花咕朵[apl] 已删除方案: " .. tostring(res.name) .. " (" .. key .. ")")
	else
		print("花咕朵[apl] " .. tostring(res))
	end
end

--[2026-10-14 外部模板导入: 通道B(游戏内粘贴导入). 粘贴文本->沙箱构建->成功则落库importedAPLs(账号级)]
function Importer.persistEntry(key, entry)
	local db = getDB()
	if not db then return false, "存档未就绪" end
	db.importedAPLs = db.importedAPLs or {}
	local lst = db.importedAPLs[key]
	if type(lst) ~= "table" then lst = {}; db.importedAPLs[key] = lst end
	for i, e in ipairs(lst) do
		if tostring(e.id):lower() == tostring(entry.id):lower() then
			lst[i] = entry
			return true
		end
	end
	lst[#lst + 1] = entry
	return true
end

function Importer.importAndPersist(key, entry)
	local ok, res = Importer.registerImported(key, entry)
	if not ok then return false, res end
	Importer.persistEntry(key, entry)
	return true, res
end

--[2026-10-14 外部模板导入: 通道B命令入口——优先打开配置面板的导入弹窗(UI.lua), 无UI时退回提示]
function Importer.cmdImport(_arg)
	if HuaGuDuo.UI and HuaGuDuo.UI.openAPLImport then
		HuaGuDuo.UI.openConfig()
		HuaGuDuo.UI.openAPLImport()
	else
		print("花咕朵[apl] 导入弹窗不可用, 请使用 /hgd 打开面板后重试")
	end
end

--[2026-10-14 外部模板导入: 供UI只读访问当前专精key(getProfiles定义见前文)]
Importer.getCurrentSpecKey = currentSpecKey

registerBuiltins()

return Importer
