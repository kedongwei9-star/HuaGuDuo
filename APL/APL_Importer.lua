
--[2026-10-14 外部APL导入: 新文件. 同专精多APL profile注册表 + 手动选择 + 持久化
-- 设计约束(规格4.1/4.3):
-- 1) HuaGuDuo.APLProfiles[key] 挂多套APL(内置1套+导入N套), key="CLASS:SPEC"
-- 2) HuaGuDuo.APLs[CLASS][SPEC] 始终指向"当前选中"profile的apl对象 -> Executor/Loader零改动
-- 3) 选择持久化在账号级 HuaGuDuoDB.selectedAPL[key]; 导入APL文本持久化在 HuaGuDuoDB.importedAPLs[key](列表)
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

--[2026-10-14 外部APL导入: 文件加载期登记内置APL为各专精的 builtin profile(纯数据, 不触DB/Executor)]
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

--[2026-10-14 外部APL导入: 把 APLs[CLASS][SPEC] 重指到选中profile; 同步刷新Loader的SpecGroups缓存(防切天赋用到旧指针)]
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

--[2026-10-14 外部APL导入: 切换profile = 写持久化 + 重指APLs指针 + 当前专精立即setAPL]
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

--[2026-11-03 前向声明修复: currentSpecKey定义在本文件686行, cycleNext(135行)引用时必须
-- 先声明local再赋值, 否则135行解析成全局nil → "attempt to call a nil value"(实测报错)]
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

--[2026-10-19 质检修复I2: evtListeners/evtDispatcher/fakeCreateFrame移入buildSandbox局部, 每sandbox独立, 避免跨profile泄漏]

local SANDBOX_EXTRA = {
	pairs = pairs, ipairs = ipairs, select = select, type = type, next = next,
	tostring = tostring, tonumber = tonumber, unpack = unpack,
	pcall = pcall, error = error, assert = assert,
	setmetatable = setmetatable, getmetatable = getmetatable, rawget = rawget, rawset = rawset, rawequal = rawequal,
	math = math, string = string, table = table,
	--[2026-10-19 质检修复I2: fakeCreateFrame移入buildSandbox局部, 每sandbox独立evtListeners/evtDispatcher, 避免跨profile泄漏]
	CreateFrame = nil, InCombatLockdown = InCombatLockdown, print = print,
	UIParent = {},
	--[2026-10-14 外部APL导入: 显式放行CombatLogGetCurrentEventInfo(只读战斗日志解析, VF明文Manager帧 swing计时需要;
	-- 前缀白名单(Get/Unit/Is/C_/HGD_/Has)覆盖不到它, 已在客户端UI源码验证API存在]
	CombatLogGetCurrentEventInfo = CombatLogGetCurrentEventInfo,
	--[2026-10-14 外部APL导入: 显式放行CheckInteractDistance(只读距离检测, VF系APL距离口径对齐需要;
	-- 前缀白名单覆盖不到"Check", 已在Engine.lua大量使用且客户端UI源码验证API存在]
	CheckInteractDistance = CheckInteractDistance,
	--[2026-10-15 外部APL导入: RegisterStateDriver/UnregisterStateDriver是受保护函数, 导入APL调用会导致界面行为失效.
	-- 替换为空操作]
	RegisterStateDriver = function(...) end,
	UnregisterStateDriver = function(...) end,
}
--[2026-10-15 沙箱加固: 原前缀白名单(Get/Unit/Is/C_/HGD_/Has)覆盖不到WoW全局常量与命名空间
-- (NUM_BAG_SLOTS/INVSLOT_RANGED/C_Container/strtrim/SetCVar 等) -> 解析为nil -> 运行时报
-- 'for' limit must be a number / attempt to index nil. 真机实证: 兽王猎APL第124行
-- `for bag = 0, NUM_BAG_SLOTS do` 报错即此因(离线corpus审计: 16个常量/命名空间 + 4个函数型全局被白名单拒).
-- 改为"黑名单式全量回退真_G": 未在env显式提供的键一律回退, 仅屏蔽代码加载/调试类(防导入APL自加载或改环境);
-- 保证任意专精APL引用的WoW API/常量均可解析, 不再需要逐个专精补白名单]
local SANDBOX_DENY = {
	loadstring = true, load = true, dofile = true, loadfile = true, require = true,
	setfenv = true, getfenv = true, module = true, debug = true, _G = true, _ENV = true,
}
--[2026-10-14 外部APL导入: 导入格式APL距离口径对齐. 该格式GetRange返回精细码数(5/10/20/30...),
-- 而HuaGuDuo.Engine.getRange返回CheckInteractDistance档位(10/11/28/30/999). 若直接用Engine档位,
-- VF原文中targetDist<=8(奉献)与<=7(神圣风暴中距离)会恒假, 与VF决策输出产生分歧.
-- 此处将档位映射为VF兼容码数, 使阈值判定语义与VF一致; 其余Engine方法透传.
-- 已知边缘: CheckInteractDistance最低档为9.9码, 无法区分≤8码与8-9.9码, 该区间统一映射为5码(近战档),
-- 需真机影子双跑验证与导入格式GetRange是否一致]
local function vfCompatibleGetRange(unit)
	unit = unit or "target"
	if not UnitExists(unit) then return 999 end
	if CheckInteractDistance then
		if CheckInteractDistance(unit, 3) then return 5 end   -- ≤9.9码(Duel档) → 5码(VF近战档)
		if CheckInteractDistance(unit, 2) then return 10 end  -- ≤11.1码(Trade档) → 10码
		if CheckInteractDistance(unit, 4) then return 20 end  -- ≤28码(Follow档) → 20码
		if CheckInteractDistance(unit, 1) then return 30 end  -- ≤30码(Inspect档) → 30码
	end
	return 999
end

--[2026-11-01 污点修复: 删除 LibStub:GetLibrary("LibRangeCheck-3.0") 的跨插件调用.
-- 原实现(2026-10-15为"逐码一致")在战斗中每帧经 LibStub 调用外部库的 GetRange 两次,
-- 即把其它插件的代码拉进本插件的执行路径 -> 触发 ADDON_ACTION_BLOCKED ... Frame:SetHeight
-- (用户实测: 仅当选中"导入APL"时出现, 删掉导入配置即消失).
-- 现只走客户端只读 API(CheckInteractDistance 档位), 与内置APL的 Engine.getRange 同口径, 全程不执行
-- 任何其它插件的代码. 代价: 8~9.9码环带无法与9.9码以下区分(统一按近战档 0~5), 该带仅影响
-- 少数 targetDist<=8 判定]
local function waGetRange(unit)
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
--[2026-10-15 外部APL导入 修复: CheckRange改为与导入格式距离判定同语义,
-- 基于waGetRange双值判定; AOE计数的8码环带口径与导入格式一致]
local function waCheckRange(unit, range, operator)
	if not unit then return false end
	if type(range) ~= "number" then range = tonumber(range) end
	if not range then return false end
	local mn, mx = waGetRange(unit)
	if operator == "<=" then
		return (mx or 999) <= range
	else
		return (mn or 0) >= range
	end
end

--[2026-10-16 外部APL导入 修复兽王猎爆发宏(9999999)恒亮:
-- 导入APL公共接口的CD口径=未学会/不可用/空装备槽一律返回999, 就绪返回0, CD中返回剩余秒.
-- 真机影子双跑(HUNTER:BEASTMASTERY, 1840帧/1305确认分歧)实证: 原垫片直接映射Engine.getSpellCD/
-- getItemCD, 而Engine对"未知技能"(如非本族种族技能20599狮心/20594石像形态)与"空饰品槽"(13/14无装备)
-- 均返回0 -> 导入APL爆发分支 shixinCD<=castWindow(0.4) 逐帧恒真 -> 远程爆发宏被恒定推荐, 正常循环全部被压.
-- 语义以同APL作者解码明文(hgd_dbmining/audit/corpus/f007.lua:45-78)自带的getSpellCDHubert/
-- getItemCDHubert为准(与VF_Common运行时同口径); 其他世代APL中 (VF_getSpellCD(id) or 999) 写法亦可佐证.
-- 全部API已在客户端UI源码验证存在(GetSpellCooldown/IsSpellKnown/
-- GetInventoryItemCooldown/C_Container.GetItemCooldown)]
--[2026-11-17 导入APL的ID口径(与直投/AuraQuery同类问题): APL文本里写的是原ID, 角色实际已学ID
-- 可能是泰坦重编号/不同rank(如月火术APL写48463、角色实际8921). 沙箱此前把 GetSpellCooldown /
-- IsSpellKnown / IsUsableSpell / GetSpellPowerCost 直接透传真_G, 原ID在这些API上恒返回
-- "无CD / 未学会 / 不可用 / 无消耗", 导入APL于是把该技能当"永远就绪"或"永远不可用".
-- 统一先经名称桥解析(已知ID原样直通), 再调用真实API]
local function idResolve(q)
	if type(q) ~= "number" then return q end
	local E = HuaGuDuo.Engine
	local r = E and E.resolveID and E.resolveID(q)
	return r or q
end

local VF_CD_UNAVAILABLE = 999
-- 时光服GCD探针(61304 "公共冷却时间", copyOf 1): 不在法术书内但APL用它读GCD剩余, 必须按"可用"处理
local VF_SPELL_KNOWN_PASS = { [61304] = true }
--[2026-10-16 全专精影响面复核(100份解码语料扫描):
-- 1) 同类爆发误推不仅兽王猎: v1618世代 f033兽王猎/f034碎冰法/f035暗牧(HasBurstReady)/f038元素萨/
--    f040射击猎(双饰品分支无守卫)/f004 XT&AQ暗牧, 均把未知种族技能或空13/14饰品槽当就绪 -> 爆发宏恒亮.
--    f009/f011/f037/f030/f049用GetSpellInfo/IsSpellKnown/GetInventoryItemID自守卫, 旧垫片下恰好不误伤.
-- 2) 泰坦自定技能ID(>=1,000,000, 如毁灭术混沌流星1295386/兽王雄鹰1284199/贼转嫁1282540/新锁喉1284409/
--    法师寒冰宝珠1284421/元素萨火山1320276/DK死从天降1314847等, 已在client_game_data/spells.json
--    全部核实为真实客户端技能)其中部分虽已学会但IsSpellKnown返回false(服务器法术书外授予),
--    f007作者只能硬编码白名单1282540/1284409. 为覆盖全部30专精的任意自定义ID, 对>=1,000,000的ID
--    一律免IsSpellKnown, 仅凭GetSpellCooldown的enabled/start判定; 不存在/未授予的自定义ID该API
--    返回enabled~=1, 仍为999. 种族技能均为5位ID, 不受此放宽影响.]
local function vfGetSpellCD(id)
	local spellId = tonumber(id)
	if not spellId or spellId <= 0 then return VF_CD_UNAVAILABLE end
	if spellId == 61305 then return VF_CD_UNAVAILABLE end -- 作者特判: 61305(黑猫变形术)永远不可用
	--[2026-11-17 重编号/不同rank: 先解析成本角色已学ID, 否则原ID恒"无CD/未学会" → 该类技能在
	-- 导入APL里被判999永远不可用(与内置链路月火术同一类问题)]
	local rid = idResolve(spellId)
	local ok, start, duration, enabled = pcall(GetSpellCooldown, rid)
	if not ok or enabled ~= 1 then return VF_CD_UNAVAILABLE end
	if start and start ~= 0 then
		local rem = start + (duration or 0) - GetTime()
		--[2026-11-17 本客户端GCD期间把GCD剩余当技能CD返回: 与61304探针同一次GCD时按"自身无CD"处理]
		local gs, gd = GetSpellCooldown(61304)
		if gs and gd and gs > 0 and gd > 0 then
			local grem = gs + gd - GetTime()
			if grem > 0 and grem <= 2 and duration and duration <= 2 and math.abs(rem - grem) <= 0.2 then
				return 0
			end
		end
		return math.max(0, rem)
	end
	if spellId < 1000000 and not VF_SPELL_KNOWN_PASS[spellId] then
		local knownOk, known = pcall(IsSpellKnown, rid)
		if not knownOk or not known then return VF_CD_UNAVAILABLE end
	end
	return 0
end
local function vfGetItemCD(id)
	local itemId = tonumber(id)
	if not itemId or itemId <= 0 then return VF_CD_UNAVAILABLE end
	local ok, start, duration, usable
	if itemId <= 19 then
			--[2026-10-19 质检修复I5: 装备槽位最大19, 原<=30会把背包物品误判为装备槽]
			-- 装备槽位(10手套/13/14饰品等): 空槽或无Use效果时第三返回值~=1 -> 999
		ok, start, duration, usable = pcall(GetInventoryItemCooldown, "player", itemId)
	else
		local fn = (C_Container and C_Container.GetItemCooldown) or _G.GetItemCooldown
		if type(fn) ~= "function" then return VF_CD_UNAVAILABLE end
		ok, start, duration, usable = pcall(fn, itemId)
	end
	if not ok or usable ~= 1 then return VF_CD_UNAVAILABLE end
	if start and start ~= 0 then
		return math.max(0, start + (duration or 0) - GetTime())
	end
	return 0
end

--[2026-10-15 外部APL导入: 导入APL的公共接口(VF_Common)不在APL包内, 由花咕朵沙箱提供兼容实现.
-- getBuff/getDebuff/getTargetDeadTime映射HuaGuDuo.Engine同名方法;
-- getSpellCD/getItemCD 2026-10-16起改为VF口径垫片(见上方vfGetSpellCD/vfGetItemCD说明)]
local function buildVFCommon(vfEngine)
	return {
		getSpellCD = vfGetSpellCD,
		--[2026-10-15 外部APL导入: 导入APL假设getBuff/getDebuff无aura时返回0而非nil,
		-- 否则 local rem = VF_getDebuff(...) 后 rem-gcdRemain 会算术错误. 此处强制默认0]
		getBuff = function(unit, id, filter)
			local r, n = vfEngine.getBuff(unit, id, filter)
			return r or 0, n or 0
		end,
		getDebuff = function(unit, id, filter)
			local r, n = vfEngine.getDebuff(unit, id, filter)
			return r or 0, n or 0
		end,
		getItemCD = vfGetItemCD, --[2026-10-16] VF口径: 空槽/无Use效果返回999, 见上方vfGetItemCD
		getTargetDeadTime = function(pct) return vfEngine.getTargetDeadTime(pct) end,
		registerAPL = function(env) end, -- 花咕朵直接从aura_env提取, 无需注册
	}
end

local function buildSandbox(vfMode)
	local env = {}
	for k, v in pairs(SANDBOX_EXTRA) do env[k] = v end
	--[2026-10-19 质检修复I2: 每sandbox独立evtListeners/evtDispatcher/fakeCreateFrame, 避免跨profile泄漏]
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
	--[2026-12-30 APL导入修复: 111/111 内置 APL 第 2 行都是 setfenv(1, HuaGuDuo.APLEnv.X),
	-- 而 SANDBOX_DENY 把 setfenv/getfenv 屏蔽成 nil → 把内置 APL 原文当自定义导入必报
	-- "attempt to call a nil value (global 'setfenv')". 这里给 no-op 版本: 保持沙箱环境
	-- (切到真 _G/APLEnv 会丢隔离), 返回口径与真 API 一致]
	env.setfenv = function(target, newenv)
		if type(target) == "function" then return target end
		return nil
	end
	env.getfenv = function() return env end
	--[2026-10-14 外部APL导入: 导入APL沙箱内Engine.getRange替换为VF兼容口径, 其余方法透传真实Engine.
	-- 2026-10-16: getSpellCD/getItemCD同样覆盖为VF口径垫片——部分世代/解码器导出的APL直接调用
	-- Engine.getSpellCD/Engine.getItemCD(语料tools/out分支f054-f100即此形态, 如f054暗牧爆发块、
	-- f064毁灭术CD块), 不经VF_getSpellCD入口; 仅覆盖沙箱代理表, 插件内置APL使用的真实Engine不受影响]
	--[2026-11-15 全APL导入支持: 垫片改为按APL来源启用(vfMode). 导入格式APL的判定阈值按GetRange
	-- 的精细码数写(如 targetDist<=8), 必须用VF口径; 而插件原生APL(APL_*.lua)按真实Engine.getRange的
	-- 10/11/28/30档位写, 若也给5/10/20/30会把"<=5近战"等判定从恒假变恒真 → 同一份APL导入后决策改变.
	-- 因此原生APL走真实Engine(原样透传), 只有导入格式APL套垫片(getRange/CD/光环nil→0)]
	local realEngine = HuaGuDuo.Engine
	local vfEngine
	if vfMode then
		vfEngine = setmetatable({
			getRange = vfCompatibleGetRange,
			getSpellCD = vfGetSpellCD,
			getItemCD = vfGetItemCD,
			--[2026-10-19 质检修复I3: vfEngine代理表补getBuff/getDebuff nil→0垫片, 与buildVFCommon双轨一致]
			getBuff = function(unit, id, filter)
				local r, n = realEngine.getBuff(unit, id, filter)
				return r or 0, n or 0
			end,
			getDebuff = function(unit, id, filter)
				local r, n = realEngine.getDebuff(unit, id, filter)
				return r or 0, n or 0
			end,
		}, { __index = realEngine })
	else
		-- 原生APL: 只做只读代理, 不覆盖任何方法(与插件内直接调用 Engine.xxx 完全同口径)
		vfEngine = setmetatable({}, { __index = realEngine })
	end
	--[2026-10-15 外部APL导入: 每个沙箱独立aura_env, 导入格式APL向其写入Callback/ActionList.
	-- 预置config默认值(导入APL读取aura_env.config.xxx做开关判断)]
	env.aura_env = {
		config = {
			enableDivinePrayer = true,
			enableSealTwisting = true,
			autoBomb = true,
			alwaysWisdom = false,
			useGlovesAuto = true,
		},
	}
	--[2026-10-15 Bug修复: 部分导入APL(如鸟德)通过全局WAParam.config读开关,
	-- 沙箱无WAParam时Callback在战斗中该分支报nil索引错误. WAParam.config与aura_env.config同一表]
	env.WAParam = { config = env.aura_env.config }
	--[2026-10-15 外部APL导入: 导入格式APL可能调用WeakAuras.GetRange/GetDistance/CheckRange做距离判定.
	-- GetRange/CheckRange走waGetRange(LibRangeCheck同源双值口径); GetDistance保留单值近似(本APL未使用)]
	--[2026-10-15 沙箱加固: 补 WeakAuras.myGUID(兽王猎/猫德等用 srcGUID == WeakAuras.myGUID 判定
	-- 自身战斗日志事件; 缺失则恒为nil -> 相关CLEU分支永不命中, 与导入格式输出产生分歧). 动态返回当前
	-- 玩家GUID; 其他未覆盖键回退真实WeakAuras(若已加载), 提升任意专精APL的兼容性]
	env.WeakAuras = setmetatable({
		GetRange = waGetRange,
		GetDistance = vfCompatibleGetRange,
		CheckRange = waCheckRange,
	}, { __index = function(_, k)
		if k == "myGUID" then return UnitGUID and UnitGUID("player") or nil end
		local rw = _G.WeakAuras
		if type(rw) == "table" then return rw[k] end
		return nil
	end })
	--[2026-10-15 外部APL导入: 导入APL的VF接口(VF_getSpellCD等)委托VF_Common, 此处提供兼容实现.
	-- 同时直接在env上定义VF_get*函数, 因为用户可能只导出单个专精AURA(不含VF接口段)]
	env.VF_Common = buildVFCommon(vfEngine)
	env.VF_getSpellCD = function(id) return env.VF_Common.getSpellCD(id) end
	env.VF_getBuff = function(unit, id, filter) return env.VF_Common.getBuff(unit, id, filter) end
	env.VF_getDebuff = function(unit, id, filter) return env.VF_Common.getDebuff(unit, id, filter) end
	env.VF_getItemCD = function(id) return env.VF_Common.getItemCD(id) end
	env.VF_getTargetDeadTime = function(pct) return env.VF_Common.getTargetDeadTime(pct) end
	env.VF_registerAPL = function(ae) end
	--[2026-10-15 外部APL导入: 导入APL顶部检查WOW版本常量, 时光服为WotLK]
	env.WOW_PROJECT_ID = 11
	env.WOW_PROJECT_WRATH_CLASSIC = 11
	env.WOW_PROJECT_MISTS_CLASSIC = 22
	env.WOW_PROJECT_CLASSIC = 2
	--[2026-11-01 污点修复: 正式服API在WotLK不存在, 原由Engine向_G注入全局兜底, 导致调用该全局的
	-- 外部插件执行路径被判定受污染而触发ADDON_ACTION_BLOCKED. 现只在沙箱内提供同名函数,
	-- 导入APL照常可用, _G 保持干净]
	env.IsEncounterInProgress = function()
		return HuaGuDuo.Engine.inEncounter()
	end
	--[2026-10-15 沙箱加固 修正: HuaGuDuo.AuraQuery 只是布尔哨兵(true), 不能当命名空间用.
	-- 部分APL世代以 AuraQuery.HGD_GetUnitBuff 形式取光环桥接 -> 构造桥接表, 任意字符串键回退到
	-- 插件同名全局(插件把 HGD_* 都定义为裸全局), 避免 true.HGD_GetUnitBuff 索引报错]
	local auraNs = setmetatable({}, { __index = function(_, k)
		if type(k) == "string" then return _G[k] end
	end })
	--[2026-11-15 全APL导入支持: 原env.HuaGuDuo是仅含Engine/AuraQuery/Executor的裸表, 导入APL若引用
	-- 插件其它模块(HuaGuDuo.IsBurstBlocked/HuaGuDuo.BurstPolicy/HuaGuDuo.SpellId 等)直接nil索引/调用报错.
	-- 实测: 惩戒骑内置APL(APL_RetPaladin.lua)当作自定义APL导入, Callback 在 HuaGuDuo.IsBurstBlocked 报
	-- "attempt to call field 'IsBurstBlocked' (a nil value)". 改为"显式覆盖 + 只读回退真HuaGuDuo":
	--   Engine/AuraQuery/Executor 仍用沙箱口径(VF垫片/命名空间桥接/真实执行器);
	--   其余模块(HGD_BossLibrary的IsBurstBlocked、BurstPolicy、SpellData...)回退真实插件表;
	--   APL*/APLs/APLProfiles/SpecGroups 不回退——这些是APL注册类键, 回退会让"改过再导入的APL"直接命中
	--   已加载的内置对象(改动被静默丢弃), 也会让导入APL写回真实插件表. 沙箱内自行创建/写入即可]
	local function hgdSandboxLocal(k)
		if type(k) ~= "string" then return true end
		if k == "APLs" or k == "APLProfiles" or k == "SpecGroups" or k == "APL" then return true end
		return k:sub(1, 4) == "APL_"
	end
	env.HuaGuDuo = setmetatable({
		Engine = vfEngine,
		AuraQuery = auraNs,
		Executor = HuaGuDuo.Executor,
	}, { __index = function(_, k)
		if hgdSandboxLocal(k) then return nil end
		local real = _G.HuaGuDuo
		if type(real) == "table" then return real[k] end
		return nil
	end })
	--[2026-10-15 沙箱加固: 部分APL世代以裸全局访问引擎/桥接(Engine.getRange / AuraQuery.HGD_GetUnitBuff),
	-- 插件自身未定义同名全局, 需在沙箱内显式提供, 否则 nil 索引报错]
	env.Engine = vfEngine
	env.AuraQuery = auraNs
	env.Executor = HuaGuDuo.Executor
	--[2026-10-15 沙箱加固: 兽王猎/碎冰法等专精APL直接调用VF Core提供的裸全局 WA_GetUnitBuff/WA_GetUnitDebuff
	-- (签名与UnitAura同: (unit, spell, filter), 返回10值元组). 若用户仅导出单专精AURA(不含VF Core段)
	-- 则这两个全局缺失 -> 运行时"attempt to call a nil value"; 直接映射到插件同名 HGD_ 全局]
	env.WA_GetUnitBuff = function(unit, spell, filter) return HGD_GetUnitBuff(unit, spell, filter) end
	env.WA_GetUnitDebuff = function(unit, spell, filter) return HGD_GetUnitDebuff(unit, spell, filter) end
	--[2026-10-19 沙箱加固: GetSpellInfo按名查询仅对"已学会进法术书"的技能有效; 导入APL(如鸟德
	-- local railgunCT=(select(4,GetSpellInfo("月神轨道炮")))/1000)在未学会该技能的角色上会得到nil,
	-- select(4,nil)参与算术即报错"attempt to perform arithmetic on a nil value".
	-- 处理: ①名查失败时按泰坦自定义技能名→ID映射用ID重查(ID查询不依赖是否学会, 可拿到真实读条时间);
	-- ②仍失败返回安全壳(名原样/读条5000ms兜底, 与内置APL_BalanceDruid的"or 5000"口径一致), 保证任何
	-- 专精APL在任意角色上都不崩溃. 已学会技能时完全透传真实API, 行为零差异]
	local realGetSpellInfo = _G.GetSpellInfo
	local SPELL_NAME2ID = {
		["月神轨道炮"] = 1309397, ["混沌流星"] = 1295386, ["转嫁"] = 1282540,
		["寒冰宝珠"] = 1284421, ["火山"] = 1320276, ["暗言术：渊"] = 1299469,
	}
	env.GetSpellInfo = function(q)
		local n, r, i, ct, minR, maxR, sid = realGetSpellInfo(q)
		if n == nil and type(q) == "string" then
			local id = SPELL_NAME2ID[q]
			if id then n, r, i, ct, minR, maxR, sid = realGetSpellInfo(id) end
		end
		if n == nil then
			--[2026-11-15 全APL导入支持: 仅"按名查询"给安全壳; 按ID查不到时必须返回nil.
			-- 原实现对ID也返回 tostring(q) 当名字, 导致 APL 的 `GetSpellInfo(id) or fallbackName` 永不落到
			-- fallback(拿到的名字是"48825"这类数字串), 宏行按错误名字施放/扫描器报APLUNKNOWN.
			-- 实测: 神圣骑内置APL导入后 cast 20 vs 内置18 且队伍死亡. ID查询与真实API一致返回nil]
			if type(q) == "string" then
				return q, nil, nil, 5000, 0, 0, nil
			end
			return nil
		end
		return n, r, i, ct, minR, maxR, sid
	end
	--[2026-11-17 导入APL的ID口径(与插件内置链路同一处理): 以下API统一先按名称桥解析成本角色
	-- 已学ID再调用. 否则APL里的原ID(泰坦重编号/不同rank)会让导入APL把技能判成
	-- "未学会 / 永远就绪 / 不可用 / 无消耗", 与内置APL行为分叉]
	env.GetSpellCooldown = function(q) return _G.GetSpellCooldown(idResolve(q)) end
	env.IsSpellKnown = function(q) return _G.IsSpellKnown(idResolve(q)) end
	env.IsUsableSpell = function(q) return _G.IsUsableSpell(idResolve(q)) end
	if _G.GetSpellPowerCost then
		env.GetSpellPowerCost = function(q) return _G.GetSpellPowerCost(idResolve(q)) end
	end
	if _G.GetSpellCharges then
		env.GetSpellCharges = function(q) return _G.GetSpellCharges(idResolve(q)) end
	end
	--[2026-10-19 质检修复I6: env.HuaGuDuoDB原构建期快照, SavedVariables回填后失效. 删除直接赋值, 让__index动态回退到_G.HuaGuDuoDB]
	-- env.HuaGuDuoDB 由 __index 元方法动态回退到 _G.HuaGuDuoDB, 保证SavedVariables回填后读取最新值
	--[2026-10-15 外部APL导入: 导入APL通过_G动态访问WoW API(如_G["GetSpellInfo"]).
	-- 将_G指向沙箱env自身, 既满足访问需求又不突破沙箱隔离]
	env._G = env
	--[M3: 未显式提供的键先回退 APL 运行环境(缺失 API 走 Compat 桥接), 再回退真 _G。
	-- 这样自定义导入的 APL 与内置 APL 拿到同一份兼容层, 在缺旧全局的客户端上也能跑;
	-- APLEnvBase 内部仍然是"只有 _G 里没有的名字才给桥接", 已校准的端口径不变]
	local envBase = (HuaGuDuo.APLEnvBase or _G)
	setmetatable(env, { __index = function(_, k)
		--[2026-10-15 沙箱加固: 未显式提供的键全量回退真_G(仅 SANDBOX_DENY 除外), 见上方说明]
		if type(k) ~= "string" or SANDBOX_DENY[k] then return nil end
		return envBase[k]
	end })
	return env
end

--[2026-10-14 外部APL导入: 从文本体构建APL对象并校验契约(key/ActionList/Callback/Name), key强制对齐DB记录.
-- 若body为编码导入字符串(!WA:2!...), 先经APL_ImportDecode解码提取APL明文段列表再逐段加载]
--[2026-11-15 全APL导入支持: 文本归一化. 记事本/网页复制常见的 UTF-8 BOM 会让 loadstring 直接语法错误
-- ("unexpected symbol"); markdown代码块围栏(```lua ... ```)也会. 两者在导入前剥掉]
local function normalizeBody(s)
	if type(s) ~= "string" then return s end
	s = s:gsub("^\239\187\191", "")
	local fenced = s:match("^%s*```[%w_%-]*%s*\r?\n(.-)\r?\n%s*```%s*$")
	if fenced then s = fenced end
	return s
end

--[2026-11-15 全APL导入支持: 判定APL是否为导入格式(距离/冷却按导入格式口径). 原生APL不得套垫片,
-- 否则同一份APL导入后判定口径改变(见buildSandbox内说明)]
local function isVFStyleText(code)
	if type(code) ~= "string" then return false end
	if code:find("VF_", 1, true) or code:find("APLCallback", 1, true) then return true end
	if code:find("aura_env.APL", 1, true) or code:find("aura_env.Callback", 1, true) then return true end
	if code:find("WeakAuras.GetRange", 1, true) or code:find("WeakAuras.GetDistance", 1, true) then return true end
	if code:find("WA_GetUnitBuff", 1, true) or code:find("WA_GetUnitDebuff", 1, true) then return true end
	return false
end

-- ============================================================
-- [契约 §1 / §2.2 / §3 / §6] 声明式 Nodes + 条件表达式 + 版本字段（导入链路）
-- 兼容读取原则（为什么这样做）:
--   1) 现行导入格式是"命令式 Callback + 位置数组 ActionList"，也是 111 个内置 APL 与
--      全部存量导入数据的形态，优先级最高：只要导入体同时给出 Callback 与 ActionList，
--      就完全走原路径，不读 Nodes（保证存量导入行为零变化）。
--   2) 只在缺 Callback 或 ActionList 时，才按契约把 Nodes 编译成"运行时唯一形态"
--      (ActionList 位置数组 + 合成 Callback)，产物与内置 APL 完全等价。
--   3) §2.2 命名表节点 → §2.1 位置数组：id/kind/name/icon 落位，condition 编译成闭包
--      单独保存（位置数组第 5 位留给 Executor 未来扩展，不塞函数）。
--   4) §6 版本字段：schemaVersion 主版本 ≠ 1 拒绝（APL_ERR_VERSION）；minAddonVersion
--      高于当前插件版本拒绝；gameVersion 不匹配只记警告；未知节点字段忽略并警告。
-- ============================================================
local SCHEMA_MAJOR = 1
-- §3.2 白名单：引擎查询（Engine.<name>）
local COND_ENGINE_FN = {
	getSpellCD = true, getBuff = true, getDebuff = true, targetHpPct = true, manaPct = true,
	powerRegen = true, getRange = true, isMoving = true, inEncounter = true, inBossFight = true,
	getHastePercent = true, getGearScore = true, isKnownSpell = true,
}
-- §3.2 白名单：本地包装（裸调用）
local COND_WRAPPER = {
	hasBuff = true, hasDebuff = true, buffRemain = true, debuffRemain = true, cd = true, stacks = true,
}
-- §3.2 白名单：只读常量 + Lua 关键字
local COND_CONST = { MAX_COMBO_POINTS = true, MAX_POWER = true }
local COND_KEYWORD = {
	["and"] = true, ["or"] = true, ["not"] = true, ["nil"] = true, ["true"] = true, ["false"] = true,
}

local function engineRef()
	return HuaGuDuo.Engine or {}
end

-- 条件表达式求值环境：只放白名单，其他任何名字在编译期被判为未知符号，运行期访问也直接报错
local function condEnv()
	local E = engineRef()
	local env = {
		Engine = E,
		MAX_COMBO_POINTS = MAX_COMBO_POINTS or 5,
		MAX_POWER = MAX_POWER,
		hasBuff = function(id) return (tonumber(E.getBuff and E.getBuff("player", id)) or 0) > 0 end,
		hasDebuff = function(id) return (tonumber(E.getDebuff and E.getDebuff("target", id)) or 0) > 0 end,
		buffRemain = function(id) return tonumber(E.getBuff and E.getBuff("player", id)) or 0 end,
		debuffRemain = function(id) return tonumber(E.getDebuff and E.getDebuff("target", id)) or 0 end,
		cd = function(id) return tonumber(E.getSpellCD and E.getSpellCD(id)) or 0 end,
		stacks = function(id)
			local _, n = E.getBuff and E.getBuff("player", id)
			return tonumber(n) or 0
		end,
	}
	return setmetatable(env, { __index = function(_, k)
		error("APL_ERR_UNKNOWN_SYMBOL: " .. tostring(k), 0)
	end })
end

-- 白名单静态校验：返回 nil 表示通过，否则返回错误串(契约 §8 错误码)
local function checkCondSymbols(expr)
	-- 字符串字面量里的内容不是标识符，先剥离，避免 "target" 里的 target 被误判
	local scan = expr:gsub('"[^"]*"', '""'):gsub("'[^']*'", "''")
	-- Engine.<fn> 逐个校验
	for fn in scan:gmatch("Engine%.([%a_][%w_]*)") do
		if not COND_ENGINE_FN[fn] then
			return "APL_ERR_UNKNOWN_SYMBOL: Engine." .. fn
		end
	end
	local rest = scan:gsub("Engine%.[%a_][%w_]*", " ")
	for tok in rest:gmatch("[%a_][%w_]*") do
		if not (COND_WRAPPER[tok] or COND_CONST[tok] or COND_KEYWORD[tok]) then
			return "APL_ERR_UNKNOWN_SYMBOL: " .. tok
		end
	end
	return nil
end

-- 编译单条条件：nil/空串 = 恒真（契约 §6）
local function compileCondition(expr)
	if expr == nil then return true end
	if type(expr) ~= "string" then return nil, "APL_ERR_COND_SYNTAX: condition 不是字符串" end
	if expr == "" then return true end
	if #expr > 2048 then return nil, "APL_ERR_COND_SYNTAX: condition 超过 2KB" end
	local bad = checkCondSymbols(expr)
	if bad then return nil, bad end
	local fn, err = loadstring("return (" .. expr .. ")")
	if not fn then return nil, "APL_ERR_COND_SYNTAX: " .. tostring(err) end
	setfenv(fn, condEnv())
	return fn
end

-- §2.2 命名表节点 → §2.1 位置数组行 + 条件闭包
local function normalizeNode(node, seen)
	if type(node) ~= "table" then return nil, nil, "APL_ERR_SHAPE: Nodes 中存在非表节点" end
	if node.enabled == false then return nil, nil end          -- 契约: 缺省 true, false 跳过
	local id = tonumber(node.id)
	if not id then return nil, nil, "APL_ERR_SHAPE: 节点缺 id" end
	local kind = node.kind or "spell"                          -- 契约 §6: 缺省 spell
	if kind ~= "spell" and kind ~= "macro" and kind ~= "item" then
		return nil, nil, "APL_ERR_KIND: 未知 kind=" .. tostring(node.kind)
	end
	local name = node.name
	if type(name) ~= "string" or name == "" then return nil, nil, "APL_ERR_SHAPE: 节点缺 name" end
	if #name > 64 then return nil, nil, "APL_ERR_SHAPE: 节点 name 超过 64 字符" end
	if seen[id] then return nil, nil, "APL_ERR_DUP_ID" end      -- 契约 §2.3: 后者忽略
	seen[id] = true
	-- §6 icon 回退链: 显式 icon → GetSpellTexture(name) → GetSpellTexture(id) → 问号
	local icon = node.icon
	if type(icon) ~= "string" or icon == "" then
		icon = nil
		if GetSpellTexture then
			local ok, tex = pcall(GetSpellTexture, name)
			if ok and type(tex) == "string" and tex ~= "" then icon = tex end
			if not icon then
				ok, tex = pcall(GetSpellTexture, id)
				if ok and type(tex) == "string" and tex ~= "" then icon = tex end
			end
		end
		icon = icon or "Interface\\Icons\\INV_Misc_QuestionMark"
	end
	local cond, cerr = compileCondition(node.condition)
	if cerr then return nil, nil, cerr end
	return { id, kind, name, icon }, cond
end

-- Nodes → (ActionList, Callback)
local function compileNodes(nodes)
	local rows, conds, seen = {}, {}, {}
	local errs = {}
	for i = 1, #nodes do
		local row, cond, err = normalizeNode(nodes[i], seen)
		if err == "APL_ERR_DUP_ID" then
			errs[#errs + 1] = string.format("APL_WARN_DUP_ID: 第 %d 行 id=%s 重复, 已忽略", i, tostring(nodes[i].id))
		elseif err then
			return nil, err
		end
		if row then
			rows[#rows + 1] = row
			conds[#conds + 1] = cond
		end
	end
	if #rows == 0 then return nil, "APL_ERR_SHAPE: Nodes 为空" end
	if #rows > 64 then
		--[契约 §2.3 上限 64: 与内置治疗 APL 现状冲突(189~517 行), 导入侧不拒绝, 只记警告,
		-- 否则等于把存量导入数据一并判死]
		errs[#errs + 1] = string.format("APL_WARN_ROWS: ActionList %d 行, 超过契约上限 64", #rows)
	end
	-- 契约 §2.3: 6603 必须是最后一行; Nodes 未给出时补一条, 不改变语义(全部未命中才用到)
	if rows[#rows][1] ~= 6603 then
		rows[#rows + 1] = { 6603, "macro", "/startattack" }
	end
	local function nodeCallback()
		local errCount = 0
		for i = 1, #conds do
			local cond = conds[i]
			local hit = true
			if cond ~= true then
				local ok, v = pcall(cond)
				if not ok then
					errCount = errCount + 1
					if errCount > 3 then return 6603 end      -- 契约 §3.3: >3 次回退兜底
					hit = false
				else
					hit = v and true or false
				end
			end
			if hit then return rows[i][1] end
		end
		return 6603
	end
	return rows, nodeCallback, errs
end

-- 版本比较: 只比数字段, 非数字部分忽略(避免把 "5.0.0-beta" 判死)
local function versionCompare(a, b)
	local ai, bi = {}, {}
	for n in tostring(a):gmatch("%d+") do ai[#ai + 1] = tonumber(n) end
	for n in tostring(b):gmatch("%d+") do bi[#bi + 1] = tonumber(n) end
	for i = 1, math.max(#ai, #bi) do
		local x, y = ai[i] or 0, bi[i] or 0
		if x ~= y then return x < y and -1 or 1 end
	end
	return 0
end

local function addonVersion()
	if type(HuaGuDuo.VERSION) == "string" and HuaGuDuo.VERSION ~= "" then return HuaGuDuo.VERSION end
	local f = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
	if f then
		local ok, s = pcall(f, "HuaGuDuo", "Version")
		if ok and type(s) == "string" and s ~= "" then return s end
	end
	return nil
end

-- 契约 §6 版本字段: 返回 nil 通过 / 错误串拒绝; 警告写进 warns
local function checkVersionFields(apl, warns)
	local sv = apl.schemaVersion
	if sv ~= nil then
		local n = tonumber(sv)
		if not n then return "APL_ERR_VERSION: schemaVersion 非法(" .. tostring(sv) .. ")" end
		if math.floor(n) ~= SCHEMA_MAJOR then
			return string.format("APL_ERR_VERSION: schemaVersion=%s 主版本不支持(当前 %d)",
				tostring(sv), SCHEMA_MAJOR)
		end
	end
	local minv = apl.minAddonVersion
	if type(minv) == "string" and minv ~= "" then
		local cur = addonVersion()
		if cur and versionCompare(cur, minv) < 0 then
			return string.format("APL_ERR_VERSION: 需要插件版本 >= %s, 当前 %s", minv, cur)
		end
	end
	if apl.gameVersion ~= nil then
		local gv = tonumber(apl.gameVersion)
		-- GetBuildInfo 第 4 位是 Interface 号(如 38002); 客户端缺失该接口时跳过校验
		-- 注意: 不能写 select(4, GetBuildInfo and GetBuildInfo() or 0) —— and/or 会把多返回值截断成 1 个
		local cur
		if GetBuildInfo then cur = select(4, GetBuildInfo()) end
		if gv and tonumber(cur) and gv ~= tonumber(cur) then
			warns[#warns + 1] = string.format("APL_WARN_GAMEVERSION: 目标 Interface %s, 当前 %s(仅警告)",
				tostring(gv), tostring(cur))
		end
	end
	return nil
end

--[契约 §1: 装载器(APL_Loader)也要能把声明式 Nodes 编成运行时形态, 这里把编译器导出.
-- 只在缺 Callback/ActionList 时启用, 命令式对象完全不受影响]
Importer.compileNodes = compileNodes
Importer.checkVersionFields = checkVersionFields

local function buildFromBody(key, body)
	body = normalizeBody(body)
		if type(body) ~= "string" or body == "" then return nil, "内容为空" end
		local APLDecode = HuaGuDuo.APLDecode
		local isWA = APLDecode and APLDecode.isImportString(body)
		local env = buildSandbox(isWA or isVFStyleText(body))
		local apl
		local segKeep
		local allCode = body
		--[2026-10-21 导入APL配置自动补全: 导入APL的开关值(read WAParam.config.xxx)原本由config系统
		-- 提供, 直接粘贴txt明文导入时aura_env.config仅有沙箱预置5个键, 大量开关(如autoJingxiang/
		-- autoKuangyenuhuo)为nil→对应技能分支恒假→不推荐. 扫描APL代码中所有config.xxx引用,
		-- 对缺失键按类型补默认值(布尔=true, 数字=pestilenceTargets=2, 字符串=swl_notUseDuochongsheji="").
		-- 编码串导入时harvestConfig已写入真实值, 此处仅补nil不覆盖]
		local function autofillConfig(codeText)
			if type(codeText) ~= "string" or not env.aura_env or type(env.aura_env.config) ~= "table" then return end
			local cfg = env.aura_env.config
			for k in string.gmatch(codeText, "config%.([%w_]+)") do
				if cfg[k] == nil then
					if k == "pestilenceTargets" then cfg[k] = 2
					elseif k == "swl_notUseDuochongsheji" then cfg[k] = ""
					else cfg[k] = true end
				end
			end
		end
		--[2026-10-14 外部APL导入: 自动识别编码导入字符串并解码为APL段列表]
	if isWA then
		local segments, dtOrErr = APLDecode.decodeImportString(body)
		if not segments then return nil, "解码失败: " .. tostring(dtOrErr) end
		--[2026-10-15 沙箱加固: 保留解码段文本供运行时报错定位(Executor打印报错行源码)]
		segKeep = segments
		--[2026-10-15 外部APL导入: 编码串内config携带作者默认/用户当前开关值
		-- (鸟德: Starfall/ForceOfNature/Innervate/Prepull), 逐段执行前合并进沙箱config,
		-- 保证导入APL与原环境的开关口径一致(否则原环境显示星辰坠落/自然之力而插件侧永不推荐)]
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
						env.aura_env.config[ck] = cv
					end
				end
			end
			local n = #v
			for i = 1, n do harvestConfig(v[i], seen, depth + 1) end
			--[2026-11-04 修复: 非数组键pairs遍历序跨会话随机(LuaJIT哈希随机化), 多层嵌套config同名键
			-- 值不同时合并结果跨会话不确定. 收集后按tostring排序再递归, 与解码段排序口径一致]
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
		--[2026-10-15 外部APL导入: 编码导入串含多段代码(公共接口+各专精APL), 逐段loadstring到同一env执行.
		-- 不能拼接(超200局部变量上限); 每段共享env使VF接口定义的函数对后续APL可见]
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
	--[2026-10-21 配置自动补全: 扫描APL代码中所有config.xxx引用, 补全缺失键默认值(见上方autofillConfig说明).
	-- 在代码执行后调用, 避免覆盖APL内部对config的显式赋值(如DK的WAParam.config = WAParam.config or {})]
	autofillConfig(allCode)
	--[2026-10-15 外部APL导入: 导入格式APL不return对象, 而是写入aura_env.APLCallback/APLActionList.
	-- 若未返回表, 则从aura_env中提取Callback与ActionList构造APL对象]
	--[2026-11-15 全APL导入支持: 任意APL的契约字段可能有别名(Callback/callback/Run/NextSpell,
	-- ActionList/actionList/APLActionList/Actions), 也可能"只赋值不return"(全局APL = {...} /
	-- HuaGuDuo.XXX = {...}). 统一提取候选表并归一化到 Callback/ActionList 两个字段, 其余字段原样保留]
	local CB_KEYS = { "Callback", "callback", "APLCallback", "Run", "run", "NextSpell" }
	local AL_KEYS = { "ActionList", "actionList", "APLActionList", "Actions", "actions" }
	local function coerceAPL(t)
		if type(t) ~= "table" then return nil end
		local cb, al
		for _, k in ipairs(CB_KEYS) do
			if type(t[k]) == "function" then cb = t[k]; break end
		end
		for _, k in ipairs(AL_KEYS) do
			if type(t[k]) == "table" and #t[k] > 0 then al = t[k]; break end
		end
		return cb, al
	end
	local cb, al = coerceAPL(apl)
	--[契约 §1/§2.2: 声明式 Nodes 只在缺 Callback/ActionList 时启用(兼容读取: 现行命令式导入
	-- 格式优先, 存量导入与内置 APL 行为零变化)]
	local nodeWarns = {}
	if apl and type(apl.Nodes) == "table" and #apl.Nodes > 0 and not (cb and al) then
		local rows, nodeCb, errs = compileNodes(apl.Nodes)
		if not rows then return nil, nodeCb end
		al, cb = rows, nodeCb
		if type(errs) == "table" then
			for _, w in ipairs(errs) do nodeWarns[#nodeWarns + 1] = w end
		end
	end
	if not (cb and al) then
		local ae = env.aura_env
		if type(ae) == "table" then
			local cb2 = ae.APLCallback or ae.Callback or ae.callback
			local al2 = ae.APLActionList or ae.ActionList or ae.actionList
			if type(cb2) == "function" and type(al2) == "table" and #al2 > 0 then
--[2026-10-20 H3修复: 默认方案名去特征化, 与L553兜底命名"导入APL"统一]
				apl = { Callback = cb2, ActionList = al2, Name = ae.APLName or "导入APL" }
				cb, al = cb2, al2
			elseif type(ae.APL) == "table" then
				apl = ae.APL
				cb, al = coerceAPL(apl)
			end
		end
	end
	if not (cb and al) then
		-- 扫描沙箱内新建的全局表(按tostring排序保证跨会话确定性)
		local function scanTables(t)
			local keys = {}
			for k, v in pairs(t) do
				if type(v) == "table" then keys[#keys + 1] = k end
			end
			table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
			for _, k in ipairs(keys) do
				local c2, a2 = coerceAPL(t[k])
				if c2 and a2 then return t[k] end
			end
		end
		local found = scanTables(env)
		if not found and type(env.HuaGuDuo) == "table" then
			found = scanTables(env.HuaGuDuo)
		end
		if found then
			apl = found
			cb, al = coerceAPL(apl)
		end
	end
	if type(apl) ~= "table" then return nil, "内容未返回APL对象且沙箱内无APL数据" end
	--[契约 §6: 版本字段(主版本不符/minAddonVersion 不足拒绝; gameVersion 仅告警)]
	local verr = checkVersionFields(apl, nodeWarns)
	if verr then return nil, verr end
	if type(cb) ~= "function" then return nil, "缺少Callback函数" end
	if type(al) ~= "table" or #al == 0 then return nil, "缺少ActionList" end
	apl.Callback = cb
	apl.ActionList = al
	if type(apl.Name) ~= "string" or apl.Name == "" then apl.Name = "导入APL" end
	apl.key = key
	--[2026-10-21 配置桥接: 导入APL的Callback闭包读env.aura_env.config(编码串烘焙值),
	-- 而apl对象本身无config字段——UI决策开关写入apl.config落空、存档回灌无处落地, 用户配置
	-- 永远影响不到导入APL. 暴露同一表引用给apl.config, UI写入/存档回灌即直达沙箱config]
	if apl.config == nil and type(env.aura_env) == "table" and type(env.aura_env.config) == "table" then
		apl.config = env.aura_env.config
	end
	--[2026-10-15 沙箱加固: 挂载解码段文本, 供 Executor 在 Callback 报错时打印具体源码行]
	if segKeep then apl._wasegs = segKeep end
	--[契约 §8: 警告类错误码(重复 id/超 64 行/Interface 不符)不阻断装载, 记录到 apl._warns,
	-- 导入时打印一次, 供设置页/诊断读取]
	if #nodeWarns > 0 then
		apl._warns = nodeWarns
		for _, w in ipairs(nodeWarns) do print("[HuaGuDuo] " .. w) end
	end
	return apl
end

--[2026-10-14 外部APL导入: 登记一套导入APL为同专精profile(内存层); 已存在同id则替换重建]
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
		--[2026-12-30 APL导入修复: 只重指 APLs 指针不够 —— 运行期 HuaGuDuo.APL 仍是旧对象,
		-- APLLoader.Check 因 key 相同早返, 同 id 重新导入后实机继续跑旧代码(改内容不生效).
		-- 补 activateIfCurrent: 当前专精立即走 Executor.setAPL(战斗中由 setAPL 内部排队)]
		activateIfCurrent(key)
	end
	return true, prof
end

--[2026-10-14 外部APL导入: 删除导入profile(仅限导入项); 若为当前选中则回落builtin并立即生效]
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

--[2026-10-14 外部APL导入: 登录时装载全部持久化导入APL并应用选择; 单条失败仅打印不中断其余]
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
	-- Loader的PLAYER_LOGIN先跑(注册更早), 此处统一纠正: 当前专精应指向选中profile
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

--[2026-10-14 外部APL导入: 通道B(游戏内粘贴导入). 粘贴文本->沙箱构建->成功则落库importedAPLs(账号级)]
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

--[2026-10-14 外部APL导入: 通道B命令入口——优先打开配置面板的导入弹窗(UI.lua), 无UI时退回提示]
function Importer.cmdImport(_arg)
	if HuaGuDuo.UI and HuaGuDuo.UI.openAPLImport then
		HuaGuDuo.UI.openConfig()
		HuaGuDuo.UI.openAPLImport()
	else
		print("花咕朵[apl] 导入弹窗不可用, 请使用 /hgd 打开面板后重试")
	end
end

--[2026-10-14 外部APL导入: 供UI只读访问当前专精key(getProfiles定义见前文)]
Importer.getCurrentSpecKey = currentSpecKey

registerBuiltins()

return Importer
