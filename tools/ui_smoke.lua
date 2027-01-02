--[[
tools/ui_smoke.lua  表现层离线加载冒烟（M4 门禁）

用途: 在没有游戏的机器上, 按 HuaGuDuo.toc 的真实顺序把整套插件加载一遍(含 UI/HudManager,
      Executor, 全部 APL), 再依次触发 ADDON_LOADED / VARIABLES_LOADED / PLAYER_LOGIN /
      PLAYER_ENTERING_WORLD 与 /hgd 的若干诊断子命令, 断言"加载期与事件期 0 报错"。

口径:
  - 只做"能不能跑通", 不校验像素/布局; 控件用宽容 mock(任何方法可调, 取尺寸返回数值),
    因此它能挡住 nil 调用/字段错位/兼容层签名不匹配这类会真机报错的问题,
    挡不住"显示错位"这类纯视觉问题(那属 M6 实机)。
  - 贴图探测 GetTexture 恒返回 nil → HuaGuDuo.hdIcon 的高清映射自动关闭(与未装高清包一致)。
  - 桩刻意模拟泰坦(Interface 38002, 无 C_* 命名空间)这一最难档: 兼容层必须全走旧全局级联。

用法: COMPAT_PROFILE=titan|lua tools/ui_smoke.lua      (默认 titan)
      UI_SMOKE_VERBOSE=1 打印每个文件的加载结果
退出码: 0 全部通过; 1 有报错; 2 环境/结构问题(缺文件、TOC 空)
]]

local profile = os.getenv("COMPAT_PROFILE") or (arg and arg[1]) or "titan"
local verbose = os.getenv("UI_SMOKE_VERBOSE") == "1"
local unpack = unpack or table.unpack

--[Lua 5.4 没有 setfenv(APL 文件头要用)与 setglobal/getglobal; 客户端是 5.1,
-- 这里补等价实现, 只为本离线冒烟服务(与 tools/apl_ticks.lua 同一套垫片)]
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
if not getglobal then getglobal = function(n) return _G[n] end end
if not setglobal then setglobal = function(n, v) _G[n] = v end end
--[M7 载具: §14 要真跑 APL 导入链路(buildFromBody 用 loadstring), 与 apl_import_test 同一垫片]
if not loadstring then
	loadstring = function(src, name)
		return load(src, name or "chunk", "t", _G)
	end
end

--[客户端(5.1)在 _G 上直接暴露这些 string/table/math 别名, 标准 5.4 没有;
-- 缺了它们 LibStub / 内嵌库会直接报 "attempt to call a nil value (global 'strmatch')"]
local ALIAS = {
	strbyte = string.byte, strchar = string.char, strfind = string.find,
	strformat = string.format, strgsub = string.gsub, strlower = string.lower,
	strmatch = string.match, strrep = string.rep, strrev = string.reverse,
	strsub = string.sub, strupper = string.upper, strlen = string.len,
	format = string.format, gsub = string.gsub, gmatch = string.gmatch,
	tinsert = table.insert, tremove = table.remove, sort = table.sort,
	concat = table.concat, wipe = function(t) for k in pairs(t) do t[k] = nil end return t end,
	floor = math.floor, ceil = math.ceil, abs = math.abs, max = math.max,
	min = math.min, mod = math.fmod, sqrt = math.sqrt, pow = function(a, b) return a ^ b end,
	random = math.random,
}
for k, v in pairs(ALIAS) do if _G[k] == nil then _G[k] = v end end
-- 仓库根: 兼容 "lua tools/ui_smoke.lua" 与 "lua ./tools/ui_smoke.lua" 两种调用形式
local here = (arg and arg[0] or ""):match("^(.*)[/\\]tools[/\\]ui_smoke%.lua$") or "."

local pass, fail = 0, 0
local function ok(cond, msg)
	if cond then
		pass = pass + 1
		if verbose then print("  ok   " .. msg) end
	else
		fail = fail + 1
		print("  FAIL " .. msg)
	end
end
local function err(msg)
	fail = fail + 1
	print("  ERR  " .. msg)
end

-- ============================================================
-- §1 值对象与控件 mock
-- ============================================================
local widgetCount = 0
local ALL = {}   -- 全部已创建控件/帧, 供事件派发遍历

--[未知键按"方法名前缀"判定的白名单: 命中即给空实现, 未命中返回 nil(模拟真实控件的缺失字段)]
local VERB_PREFIX = {
	"Get", "Set", "Is", "Has", "Can", "Register", "Unregister", "Hook", "Create", "Enable",
	"Disable", "Show", "Hide", "Clear", "Add", "Remove", "Start", "Stop", "Play", "Pause",
	"Finish", "Update", "Apply", "Lock", "Unlock", "Raise", "Lower", "Bring", "Send", "Format",
	"Adjust", "Refresh", "Rebuild", "Toggle", "Click", "Drag", "Begin", "End", "Anchor",
	"Constrain", "Desaturate", "Allow", "Ignore", "On",
}

local function newWidget(kind, name)
	widgetCount = widgetCount + 1
	local w = {
		_kind = kind or "Frame",
		_name = name,
		_w = 58, _h = 58, _alpha = 1, _scale = 1, _shown = true,
		_text = "", _scripts = {}, _events = {}, _children = {}, _tex = nil, _layer = nil,
	}
	ALL[#ALL + 1] = w
	local methods = {}

	local function ret(v) return function() return v end end
	methods.GetWidth = function(self) return self._w end
	methods.GetHeight = function(self) return self._h end
	methods.GetSize = function(self) return self._w, self._h end
	methods.GetCenter = function(self) return 0, 0 end
	methods.GetLeft = function(self) return -29 end
	methods.GetRight = function(self) return 29 end
	methods.GetTop = function(self) return 29 end
	methods.GetBottom = function(self) return -29 end
	methods.GetPoint = function(self) return "CENTER", nil, "CENTER", 0, 0 end
	methods.GetNumPoints = ret(1)
	methods.GetFrameLevel = function(self) return self._level or 1 end
	methods.SetFrameLevel = function(self, l) self._level = l end
	--[2026-12-30 修复项1: 层级要能读回, 才能断言"角标/菜单提到 TOOLTIP 不被小地图热区盖住"]
	methods.SetFrameStrata = function(self, s) self._strata = s end
	methods.GetFrameStrata = function(self) return self._strata or "MEDIUM" end
	methods.GetEffectiveScale = ret(1)
	methods.GetScale = function(self) return self._scale end
	methods.GetAlpha = function(self) return self._alpha end
	methods.IsShown = function(self) return self._shown end
	methods.IsVisible = function(self) return self._shown end
	methods.GetName = function(self) return self._name end
	methods.GetObjectType = ret(kind or "Frame")
	methods.IsObjectType = ret(true)
	methods.GetID = ret(1)
	methods.GetParent = function(self) return self._parent end
	methods.GetFont = ret("Fonts\\FRIZQT__.TTF")
	methods.GetText = function(self) return self._text end
	methods.GetStringWidth = ret(24)
	methods.GetTexture = ret(nil)       -- 贴图探测: 一律"取不到", 高清映射自动关闭
	methods.GetVertexColor = function() return 1, 1, 1, 1 end
	methods.GetJustifyH = ret("CENTER")
	methods.IsMouseEnabled = function(self) return self._mouse == true end
	methods.IsMouseWheelEnabled = ret(false)
	methods.GetValue = ret(1)
	methods.GetMinMaxValues = function(self) return self._min or 0, self._max or 1 end
	methods.GetChecked = function(self) return self._checked and true or false end
	methods.GetHitRectInsets = function() return 0, 0, 0, 0 end
	methods.GetSpacing = ret(0)
	methods.GetNumChildren = ret(0)
	methods.GetNumRegions = ret(0)
	methods.GetRegions = function() return nil end

	-- 赋值型方法: 记录后返回 self
	local setters = {
		SetWidth = "_w", SetHeight = "_h", SetSize = false, SetAlpha = "_alpha",
		SetScale = "_scale", SetText = "_text", Show = "_shown", Hide = "_shown",
		SetShown = false,
	}
	setmetatable(w, {
		__index = function(t, k)
			local m = rawget(t, k)
			if m ~= nil then return m end
			local known = methods[k]
			if known ~= nil then return known end
			local setter = setters[k]
			if setter ~= nil then
				local fn = function(self, v, h)
					--[Show/Hide 按方法名判定: setters 表里两者都映射到 _shown, 不能靠值区分]
					if k == "SetSize" then self._w, self._h = v or 58, h or 58
					elseif k == "Show" then self._shown = true
					elseif k == "Hide" then self._shown = false
					elseif k == "SetShown" then self._shown = v and true or false
					elseif v ~= nil then self[setter] = v end
					return self
				end
				return fn
			end
			if k == "EnableMouse" then
				return function(self, v) self._mouse = v ~= false return self end
			end
			if k == "SetChecked" then
				return function(self, v) self._checked = v and true or false return self end
			end
			--[版本隔离 A04: 置灰断言需要可读回的启用态(真实控件 Disable 后 IsEnabled=false)]
			if k == "Disable" then
				return function(self) self._enabled = false return self end
			end
			if k == "Enable" then
				return function(self) self._enabled = true return self end
			end
			if k == "IsEnabled" then
				return function(self) return self._enabled ~= false end
			end
			--[六页面板审计: 滚动子帧/范围/位置需要可读回, 不能落到"未知键空实现"]
			if k == "SetParent" then
				return function(self, p) self._parent = p return self end
			end
			if k == "GetScrollChild" then
				return function(self) return self._scrollChild end
			end
			if k == "SetScrollChild" then
				return function(self, c) self._scrollChild = c return self end
			end
			if k == "SetVerticalScroll" then
				return function(self, v) self._vscroll = v return self end
			end
			if k == "GetVerticalScroll" then
				return function(self) return self._vscroll or 0 end
			end
			if k == "SetMinMaxValues" then
				return function(self, a, b) self._min, self._max = a, b return self end
			end
			if k == "SetValue" then
				return function(self, v) self._value = v return self end
			end
			if k == "SetScript" then
				return function(self, ev, fn) self._scripts[ev] = fn return self end
			end
			if k == "HookScript" then
				--[与客户端一致: HookScript 追加而非覆盖(原有 SetScript 的处理器仍执行)]
				return function(self, ev, fn)
					local prev = self._scripts[ev]
					self._scripts[ev] = function(...)
						if prev then prev(...) end
						return fn(...)
					end
					return self
				end
			end
			if k == "RegisterEvent" then
				return function(self, ev) self._events = self._events or {} self._events[ev] = true return self end
			end
			--[2027-01-02 R1: 补 RegisterUnitEvent 桩, 让"主路径"也被离线覆盖(不再只测 RegisterEvent 回落).
			-- 与客户端同语义: 只把指定单位的事件派发到该帧; 不带单位的事件按普通注册处理]
			if k == "RegisterUnitEvent" then
				return function(self, ev, ...)
					self._events = self._events or {}
					self._events[ev] = true
					self._unitEvents = self._unitEvents or {}
					local units = {}
					for i = 1, select("#", ...) do units[i] = select(i, ...) end
					self._unitEvents[ev] = units
					return self
				end
			end
			if k == "UnregisterEvent" then
				return function(self, ev)
					if self._events then self._events[ev] = nil end
					if self._unitEvents then self._unitEvents[ev] = nil end
					return self
				end
			end
			if k == "UnregisterAllEvents" then
				return function(self) self._events = {} return self end
			end
			if k == "IsEventRegistered" then
				return function(self, ev) return (self._events and self._events[ev]) and true or false end
			end
			if k == "GetScript" then
				return function(self, ev) return self._scripts[ev] end
			end
			if k == "SetTexture" then
				--[记录贴图路径: 供"装饰元素不存在"断言遍历 HUD 子控件]
				return function(self, tex) self._tex = tex return self end
			end
			if k == "CreateTexture" or k == "CreateFontString" or k == "CreateAnimationGroup"
				or k == "CreateMaskTexture" or k == "CreateLine" then
				return function(self, name, layer, template)
					local child = newWidget(k == "CreateFontString" and "FontString" or "Texture", name)
					child._parent = self
					child._layer = layer
					self._children[#self._children + 1] = child
					return child
				end
			end
			if k == "CreateFrame" then
				return function(self, ftype, fname, template)
					local child = newWidget(ftype, fname)
					child._parent = self
					self._children[#self._children + 1] = child
					if fname then _G[fname] = child end
					return child
				end
			end
			if k == "GetChildren" or k == "GetRegions" then
				return function() return 0 end
			end
			--[其余未知键: 只有"方法名形态"才给空实现(返回 self 便于链式), 其余一律 nil ——
			-- 真实控件上 frame.Left / frame.Grip 这类子控件字段缺失时就是 nil, 给函数会把
			-- `if c then c:Hide() end` 变成 "attempt to index a function value"]
			if type(k) == "string" then
				for _, pre in ipairs(VERB_PREFIX) do
					if k:sub(1, #pre) == pre then return function(self2) return self2 end end
				end
			end
			return nil
		end,
	})
	return w
end

-- ============================================================
-- §2 泰坦(38002)桩 API
-- ============================================================
local T = {}
local SPELL = {
	[133] = { n = "火球术", i = "Interface\\Icons\\Spell_Fire_FlameBolt", cast = 3500, min = 0, max = 35 },
	[116] = { n = "寒冰箭", i = "Interface\\Icons\\Spell_Frost_FrostBolt02", cast = 2500, min = 0, max = 30 },
	[6603] = { n = "攻击", i = "Interface\\Icons\\Ability_Melee01", cast = 0, min = 0, max = 5 },
	[61304] = { n = "能量洪流", i = "Interface\\Icons\\Spell_Holy_ArcaneIntellect", cast = 0, min = 0, max = 0 },
}
local function spellInfoFlat(q)
	local s = SPELL[tonumber(q) or 0]
	if not s then
		-- 名称查询: 反查一张小表
		for id, v in pairs(SPELL) do if v.n == q then return v.n, v.i, v.cast, v.min, v.max, id end end
		return nil
	end
	return s.n, s.i, s.cast, s.min, s.max, tonumber(q)
end

function T.setup()
	--[2026-12-29 M5 多 TOC] flavor 必须与 HGD_TOC 配对(方案 §6.1), 否则客户端挑的是 A 端 TOC、
	--兼容层却按 B 端识别, APL 池对不上 → 未挂载。默认 titan 保持 M4 口径不变。
	local FLAVOR_STUB = {
		titan   = { 11, "3.80.2", "38002", 38002 },
		mop     = { 19, "5.5.4", "50504", 50504 },
		tbc     = { 5, "2.5.6", "20506", 20506 },
		vanilla = { 2, "1.15.9", "11509", 11509 },
	}
	local fs = FLAVOR_STUB[profile]
	if not fs then
		print("未知 COMPAT_PROFILE=" .. tostring(profile) .. "（可选 titan|mop|tbc|vanilla）")
		os.exit(2)
	end
	WOW_PROJECT_ID = fs[1]                  -- 本档 flavor 的 WOW_PROJECT_ID(方案 §6.1)
	_G.C_UnitAuras, _G.C_Spell, _G.C_SpecializationInfo = nil, nil, nil
	_G.C_SpellBook, _G.C_Container, _G.C_Item, _G.C_Secrets, _G.AuraUtil = nil, nil, nil, nil, nil

	GetBuildInfo = function() return fs[2], fs[3], "Nov 1 2025", fs[4] end
	GetLocale = function() return "zhCN" end
	GetTime = function() return 1000.0 end
	time = function() return 1767000000 end
	debugstack = function() return "" end
	InCombatLockdown = function() return false end
	IsShiftKeyDown = function() return false end
	IsControlKeyDown = function() return false end
	IsAltKeyDown = function() return false end

	UnitExists = function(u) return u == "player" or u == "target" end
	UnitIsDead = function() return false end
	--[M7 载具: Executor.clickGate 在"有推荐位置"时会查死亡/鬼魂, 桩补齐(§14 要真调 clickGate)
	UnitIsGhost = function() return false end
	--[P3-04: /hgd data 的诊断路径会经治疗核心调用这两个 API; 缺桩会让命令静默失败.
	-- 委托 _G.UnitIsDead: 既支持本用例后续"目标死亡"覆写, 又保证常规路径返回 false]
	UnitIsDeadOrGhost = function(u)
		local f = _G.UnitIsDead
		if type(f) == "function" then return f(u) and true or false end
		return false
	end
	UnitIsConnected = function() return true end
	UnitAffectingCombat = function() return false end
	IsMounted = function() return false end
	IsFlying = function() return false end
	IsSwimming = function() return false end
	IsStealthed = function() return false end
	IsFalling = function() return false end
	IsInRaid = function() return false end
	IsInGroup = function() return false end
	IsResting = function() return false end
	GetNumGroupMembers = function() return 0 end
	GetNumSubgroupMembers = function() return 0 end
	GetRaidRosterInfo = function() return nil end
	UnitInRaid = function() return nil end
	UnitInParty = function() return nil end
	UnitIsPlayer = function() return true end
	UnitCanAssist = function() return false end
	UnitIsFriend = function() return false end
	UnitIsEnemy = function() return true end
	UnitReaction = function() return 4 end
	UnitDistanceSquared = function() return 100 end
	UnitPosition = function() return 0, 0, 0, 0 end
	GetRealZoneText = function() return "测试副本" end
	GetSubZoneText = function() return "" end
	GetMirrorTimerInfo = function() return "UNKNOWN" end
	GetMirrorTimerProgress = function() return 0 end
	IsPlayerSpell = function() return true end
	UnitCanAttack = function() return true end
	UnitName = function(u) return u == "player" and "测试者" or "木桩" end
	UnitClass = function() return "Mage", "MAGE" end
	UnitClassBase = function() return "MAGE" end
	UnitLevel = function() return 80 end
	UnitGUID = function() return "0x0000000000000001" end
	UnitHealth = function() return 8000 end
	UnitHealthMax = function() return 10000 end
	UnitPower = function() return 5000 end
	UnitPowerMax = function() return 10000 end
	UnitPowerType = function() return 0 end
	UnitRangedDamage = function() return 100, 2 end
	UnitAttackPower = function() return 1000, 0, 0 end
	UnitSpellHaste = function() return 0 end
	UnitCastingInfo = function() return nil end
	UnitChannelInfo = function() return nil end
	UnitBuff = function() return nil end
	UnitDebuff = function() return nil end
	UnitAura = function() return nil end
	UnitIsUnit = function(a, b) return a == b end
	UnitDetailedThreatSituation = function() return nil end
	UnitThreatSituation = function() return nil end
	GetRuneCooldown = function(i) return 1000, 10, true end
	GetComboPoints = function() return 3 end
	GetNumPartyMembers = function() return 0 end
	GetNumRaidMembers = function() return 0 end

	GetSpellInfo = spellInfoFlat
	GetSpellTexture = function(q) local _, i = spellInfoFlat(q) return i end
	GetSpellCooldown = function(q)
		if q == 61304 then return 0, 0, 1 end
		return 0, 0, 1
	end
	GetSpellCharges = function() return nil end
	IsSpellKnown = function() return true end
	IsPlayerSpell = function() return true end
	IsUsableSpell = function() return true, false end
	IsSpellInRange = function() return 1 end
	GetSpellPowerCost = function() return { { type = 0, cost = 100 } } end
	CheckInteractDistance = function() return 1 end

	GetInventoryItemID = function() return 50000 end
	GetInventoryItemTexture = function() return "Interface\\Icons\\INV_Misc_Gem_01" end
	GetInventoryItemCooldown = function() return 0, 0 end
	GetItemInfo = function() return "测试饰品", "link", 4, 80, "Epic" end
	GetItemCount = function() return 3 end
	GetItemCooldown = function() return 0, 0, 1 end
	GetItemSpell = function() return "测试", 12345 end

	GetNumTalentTabs = function() return 3 end
	GetTalentTabInfo = function(t) return "天赋" .. tostring(t), nil, 51, nil, 51 end
	GetActiveTalentGroup = function() return 1 end
	GetNumTalentGroups = function() return 1 end
	GetSpecialization = function() return nil end
	GetSpecializationInfo = function() return nil end

	CombatLogGetCurrentEventInfo = function() return 1000, "SPELL_CAST_SUCCESS", false, "player", "测试者", 133, "火球术", 585 end

	GetCVar = function() return "1" end
	SetCVar = function() end
	GetMouseFocus = function() return nil end
	GetScreenWidth = function() return 1920 end
	GetScreenHeight = function() return 1080 end
	GetCursorPosition = function() return 0, 0 end
	GetDifficultyInfo = function() return "10人" end
	IsInInstance = function() return false, "none" end
	IsEncounterInProgress = function() return false end
	GetInstanceInfo = function() return "测试副本", "party", 5, "NORMAL" end

	UIParent = newWidget("Frame", "UIParent")
	UIParent._w, UIParent._h = 1920, 1080
	WorldFrame = newWidget("Frame", "WorldFrame")
	GameTooltip = newWidget("Frame", "GameTooltip")
	--[提示框记录: 供"悬停提示"断言读取实际 AddLine 内容(SetOwner 时清空, 与客户端同构)]
	GameTooltip._lines = {}
	GameTooltip.SetOwner = function(self, owner, anchor) self._owner, self._anchor = owner, anchor self._lines = {} return self end
	GameTooltip.ClearLines = function(self) self._lines = {} return self end
	GameTooltip.AddLine = function(self, text) self._lines[#self._lines + 1] = tostring(text) return self end
	GameFontNormal = newWidget("Font", "GameFontNormal")
	GameFontNormalSmall = newWidget("Font", "GameFontNormalSmall")
	GameFontHighlight = newWidget("Font", "GameFontHighlight")
	InterfaceOptionsFrame = newWidget("Frame", "InterfaceOptionsFrame")
	StaticPopupDialogs = {}
	UISpecialFrames = {}
	SlashCmdList = {}
	ChatFrame1 = newWidget("Frame", "ChatFrame1")

	CreateFrame = function(ftype, fname, parent, template)
		local f = newWidget(ftype, fname)
		f._parent = parent
		if fname then _G[fname] = f end
		return f
	end
	CreateTexturePool = function() return newWidget("Texture", nil) end
	CreateFramePool = function() return newWidget("Frame", nil) end
	RegisterStateDriver = function() end
	UnregisterStateDriver = function() end
	UnitFactionGroup = function() return "Horde", "部落" end
	--[M7 载具桩: 两个 API 都按 _G.__vehicleIn 翻转, 便于 §14 模拟进出载具;
	-- 同时让 Compat 的 caps.VehicleAPI 为 true(否则模块按"本端无载具"整块不激活)]
	UnitHasVehicleUI = function() return _G.__vehicleIn == true end
	UnitInVehicle = function() return _G.__vehicleIn == true end
	UnitAttackSpeed = function() return 2.0 end
	UnitArmor = function() return 5000 end
	UnitStat = function() return 1000 end
	UnitRangedAttackPower = function() return 2000 end
	GetShapeshiftFormID = function() return nil end
	GetShapeshiftForm = function() return 0 end
	GetTalentInfo = function() return "天赋", "Interface\\Icons\\INV_Misc_QuestionMark", 5, 3, 1, false end
	GetSpellBookItemName = function() return "火球术" end
	GetSpellBookItemInfo = function() return "SPELL", 133 end
	GetNumSpellTabs = function() return 1 end
	GetSpellTabInfo = function() return "通用", "tex", 1, 1 end
end

T.setup()

--[2026-12-29 M6 回归(P2 开关复位): HGD_SEED_SV=1 时在加载前预置一份"用户已把开关关掉"的存档,
-- 等价于"面板里逐项点掉 → /reload"。加载期 applyDefaults/迁移/回绑若把显式 false 重置回默认,
-- 本模式下的断言会直接失败; 同时预置旧版残留键(alpha/showHealth/showPower/showMarquee),
-- 校验迁移清理只清废弃键、不波及其它设置。]
local SEED_FALSE = {
	"enabled", "showCD", "dimCooldown",
	"autoRacial", "autoTrinket", "autoPotion", "showIcon",
	"useDirectDispatch",
}
--(autoBurst 不列入: 对有爆发技能的专精它是 burstFlags 的聚合态, 由 syncBurst 按设计重算;
-- 该项的"显式 false 不被默认值重置"由 §6.0 直测 applyDefaults 覆盖)
local seeded = os.getenv("HGD_SEED_SV") == "1"
if seeded then
	local sv = {
		meta = { cfgVersion = 30 },   -- 与 UI.lua 的 CONFIG_VERSION 一致, 跳过版本迁移干扰
		keybind = "F8", scale = 1.0, lockPos = false, throttleInterval = 0,
		alpha = 0.35,                 -- 旧「资源条轨道」键(本次随血条/蓝条/跑马灯删除)
		hud = { modules = { ["hud.health"] = false, ["hud.power"] = false, ["hud.marquee"] = false } },
		--[HUD 最小化删除的装饰性开关(旧存档可能仍在)+ 非法角名: 都应在加载/重载时被清理/校正]
		showName = false,
		showBorder = false,
		hudCorner = "NOT_A_CORNER",
		--[2026-12-29 主题/皮肤下架: 旧存档可能还留着 skin/skinCustom, 应在加载时被清理]
		skin = "gold",
		skinCustom = { accent = { 1, 0, 0, 1 } },
	}
	for _, k in ipairs(SEED_FALSE) do sv[k] = false end
	_G.HuaGuDuoDB = sv
end

-- ============================================================
-- §3 按 TOC 顺序加载整套插件
-- ============================================================
--[2026-12-29 M5 多 TOC] HGD_TOC 可指定 flavor TOC(默认兜底 HuaGuDuo.toc), 用于逐端加载冒烟
local tocName = os.getenv("HGD_TOC") or "HuaGuDuo.toc"
local function readToc()
	local f = io.open(here .. "/" .. tocName, "r")
	if not f then return nil end
	local list = {}
	for line in f:lines() do
		line = line:gsub("^%s+", ""):gsub("%s+$", "")
		if line ~= "" and line:sub(1, 1) ~= "#" and line:lower():match("%.lua$") then
			list[#list + 1] = (line:gsub("\\", "/"))
		end
	end
	f:close()
	return list
end

local toc = readToc()
if not toc or #toc == 0 then
	print("读取 " .. tocName .. " 失败: " .. here)
	os.exit(2)
end

--[M4 门禁: Libs 也要加载(Select 方向: 内嵌库存在即必须能加载), 但不计入 addon 文件数]
local loaded, loadFail = 0, 0
for _, rel in ipairs(toc) do
	local path = here .. "/" .. rel
	local chunk, e = loadfile(path)
	if not chunk then
		err("加载失败 " .. rel .. ": " .. tostring(e))
		loadFail = loadFail + 1
	else
		local okc, e2 = pcall(chunk)
		if okc then
			loaded = loaded + 1
			if verbose then print("  load " .. rel) end
		else
			err("执行失败 " .. rel .. ": " .. tostring(e2))
			loadFail = loadFail + 1
		end
	end
end
ok(loadFail == 0, string.format("TOC 顺序加载 %d 个文件, 0 报错", #toc))
print(string.format("  加载: 文件=%d 成功=%d 失败=%d 控件=%d", #toc, loaded, loadFail, widgetCount))

-- ============================================================
-- §4 事件与命令
-- ============================================================
--[客户端事件派发: 遍历所有注册过该事件的 mock 帧, 调它的 OnEvent(与真实客户端同构);
-- 插件里有多个匿名驱动帧(migF/loadedF/varsF/hook...), 不能假设只有一个]
local function fireEvent(event, ...)
	local hits = 0
	local arg1 = ...
	for _, w in ipairs(ALL) do
		local allowUnit = true
		if w._unitEvents and w._unitEvents[event] then
			allowUnit = false
			for _, u in ipairs(w._unitEvents[event]) do
				if u == arg1 then allowUnit = true break end
			end
		end
		if w._events and w._events[event] and allowUnit then
			local fn = w._scripts and w._scripts.OnEvent
			if fn then
				hits = hits + 1
				local okc, e = pcall(fn, w, event, ...)
				if not okc then err("事件 " .. event .. "(" .. tostring(w._name or w._kind) .. ") 报错: " .. tostring(e)) end
			end
		end
	end
	return hits
end

local events = {
	{ "ADDON_LOADED", "HuaGuDuo" },
	{ "VARIABLES_LOADED" },
	{ "PLAYER_LOGIN" },
	{ "PLAYER_ENTERING_WORLD", true, false },
}
local fired = 0
for _, ev in ipairs(events) do
	fired = fired + fireEvent(unpack(ev))
end
ok(fired > 0, string.format("事件派发命中 %d 个处理体(ADDON_LOADED/VARIABLES_LOADED/PLAYER_LOGIN/PLAYER_ENTERING_WORLD)", fired))

--[先直接求值一次 APL.Callback: /hgd test 也会调它, 万一抛错会被诊断代码当成结果,
-- 这里单独断言才能定位是桩缺 API 还是真逻辑问题]
if _G.HuaGuDuo and _G.HuaGuDuo.APL and _G.HuaGuDuo.APL.Callback then
	if _G.HuaGuDuo.Engine and _G.HuaGuDuo.Engine.invalidate then _G.HuaGuDuo.Engine.invalidate("all") end
	local okc, val = pcall(_G.HuaGuDuo.APL.Callback)
	ok(okc, "APL.Callback 可求值" .. (okc and ("(返回 " .. tostring(val) .. ")") or (": " .. tostring(val))))
else
	ok(false, "APL 未挂载, 无法求值")
end

-- 斜杠命令: 注册名不固定, 遍历 SlashCmdList 找本插件的执行体(全局名/HuaGuDuo 前缀无法判定时全跑一遍)
local cmds = 0
local seen = {}
local slashFn
for name, fn in pairs(SlashCmdList or {}) do
	if type(fn) == "function" and not seen[fn] then
		seen[fn] = true
		slashFn = slashFn or fn
		for _, sub in ipairs({ "", "diag", "status", "test", "cd", "hudstats", "perf", "cast", "dispel", "data",
			--[M7 载具战: 状态打印与三档切换必须不报错]
			"vehicle", "vehicle autoOff",
			--[2026-12-31 语音下线: 已删子命令必须落到 else 的用法提示, 不得报错]
			"voice", "voice status", "voice list", "voice test", "voice stop", "tts", "tts status" }) do
			local okc, e = pcall(fn, sub)
			if not okc then err("斜杠命令 " .. tostring(name) .. " [" .. sub .. "] 报错: " .. tostring(e)) end
			cmds = cmds + 1
		end
	end
end
ok(cmds > 0, string.format("斜杠命令执行 %d 次(含空参数=打开面板)", cmds))

--[P3-04: /hgd data 必须真正进门禁: 旧桩缺 UnitIsDeadOrGhost, 命令内部报错被 pcall 吞掉.
-- 这里捕获输出, 断言"无报错 + 有诊断正文", 而不是只看 pcall 成功]
do
	local realPrintD = print
	local outD = {}
	print = function(...)
		local t = {}
		for i = 1, select("#", ...) do t[i] = tostring(select(i, ...)) end
		outD[#outD + 1] = table.concat(t, " ")
	end
	local okD, errD
	if slashFn then okD, errD = pcall(slashFn, "data") end
	print = realPrintD
	ok(okD == true, "/hgd data 执行无报错" .. (okD and "" or (": " .. tostring(errD))))
	local txtD = table.concat(outD, "\n")
	ok(#txtD >= 20 and not txtD:find("报错", 1, true),
		"/hgd data 有诊断正文且无错误输出(实际 " .. tostring(#txtD) .. " 字节)")
end

-- ============================================================
-- §5 关键控件与模块存在性
-- ============================================================
ok(_G.HuaGuDuoPanel ~= nil, "主面板 HuaGuDuoPanel 已创建")
ok(_G.HuaGuDuoCooldown ~= nil, "GCD 冷却圈 HuaGuDuoCooldown 已创建")
ok(_G.HuaGuDuo and _G.HuaGuDuo.UI ~= nil, "HuaGuDuo.UI 已导出")
--[2026-12-30 P0-03: HudModules 是 0 Register 的死宿主(加载期建帧 + 0.08s 空跑), 已停用删除;
-- 唯一宿主是 UI/HudManager.lua. 这里断言"没被加载", 防止有人把它加回 TOC]
ok(_G.HuaGuDuo and _G.HuaGuDuo.HudModules == nil, "P0-03: 旧 HUD 宿主 HudModules 不再加载")
do
	local tocLeft = 0
	for _, tn in ipairs({ "HuaGuDuo.toc", "HuaGuDuo_Wrath.toc", "HuaGuDuo_Mists.toc",
		"HuaGuDuo_TBC.toc", "HuaGuDuo_Vanilla.toc" }) do
		local fh = io.open(here .. "/" .. tn, "r")
		if fh then
			local body = fh:read("*a") or ""
			fh:close()
			if body:find("HudModules", 1, true) then tocLeft = tocLeft + 1 end
		end
	end
	ok(tocLeft == 0, "P0-03: 5 个 TOC 均不再登记 HudModules(实际残留 " .. tocLeft .. " 个)")
end
--[2026-12-30 总览修复: UI/Glow.lua 与 Libs/LibCustomGlow-1.0 全树零调用(历史就绪呼吸灯下线后无调用方),
-- 已从 5 个 TOC 摘除并从仓库删除; 这里断言"不再加载", 防止有人把死资产加回来]
ok(_G.HuaGuDuo and _G.HuaGuDuo.Glow == nil, "死资产: 发光封装 Glow 不再加载")
ok(_G.HuaGuDuo and _G.HuaGuDuo.Engine ~= nil, "引擎已导出")
ok(_G.HuaGuDuo and _G.HuaGuDuo.Executor ~= nil, "执行器已导出")
ok(_G.HuaGuDuo and _G.HuaGuDuo.Compat ~= nil, "兼容层已导出")
if _G.HuaGuDuo and _G.HuaGuDuo.UI then
	local ui = _G.HuaGuDuo.UI
	ok(type(ui.paintDefault) == "function", "UI.paintDefault(默认外观初始化)可调用")
	ok(type(ui.C) == "table", "UI 默认配色表存在")
	ok(ui.skins == nil and ui.applySkin == nil and ui.skinWidgets == nil and ui.skinAdd == nil,
		"主题/皮肤系统已移除(无 skins/applySkin/skinWidgets/skinAdd)")
	ok(_G.HuaGuDuo.Voice == nil and _G.HuaGuDuo.VoiceIndex == nil,
		"语音模块/音频索引已随功能移除(不再加载)")
end

-- ============================================================
-- §6 回归: 开关复位缺陷(P2) + 跑马灯/血条/蓝条删除 + 旧存档残留清理
-- ============================================================
local gdb = _G.HuaGuDuoDB or {}
local DEFAULTS_TRUE = {
	"enabled", "showCD", "dimCooldown",
	"autoBurst", "autoRacial", "autoTrinket", "autoPotion", "showIcon",
}

-- 6.0 直测 applyDefaults(每次加载/重载都由 rebindDB 调它): 显式 false 必须原样保留
if _G.HuaGuDuo.UI and type(_G.HuaGuDuo.UI.applyDefaults) == "function" then
	local apply = _G.HuaGuDuo.UI.applyDefaults
	local t = { useDirectDispatch = false, lockPos = false, throttleInterval = 0, sounds = { enabled = false } }
	for _, k in ipairs(DEFAULTS_TRUE) do t[k] = false end
	apply(t)
	for _, k in ipairs(DEFAULTS_TRUE) do ok(t[k] == false, "applyDefaults 保留显式 false: " .. k) end
	ok(t.useDirectDispatch == false, "applyDefaults 保留显式 false: useDirectDispatch")
	ok(t.lockPos == false, "applyDefaults 保留显式 false: lockPos")
	ok(t.throttleInterval == 0, "applyDefaults 保留数值 0: throttleInterval")
	ok(t.sounds and t.sounds.enabled == false, "applyDefaults 保留显式 false: sounds.enabled")
	ok(t.keybind == "F8" and t.scale == 1.0 and t.poolSize == 500, "applyDefaults 其它默认值不变")
	-- 缺省(nil)时仍补默认值: 语义与修复前一致
	local u = {}
	apply(u)
	for _, k in ipairs(DEFAULTS_TRUE) do ok(u[k] == true, "applyDefaults 缺省补 true: " .. k) end
	ok(u.throttleInterval == 0 and u.scale == 1.0 and u.keybind == "F8", "applyDefaults 缺省补数值/键位不变")
	ok(u.alpha == nil, "applyDefaults 不再写入 alpha(资源条轨道)键")
	--[HUD 最小化: 装饰性开关 showName/showBorder 从默认值表移除, 旧存档里若还有该键会被清成 nil;
	-- 功能开关与角标位置键不受影响]
	local legacy = { showName = false, showBorder = true, scale = 1.5, lockPos = true }
	apply(legacy)
	ok(legacy.showName == nil, "applyDefaults 清理旧装饰开关 showName")
	ok(legacy.showBorder == nil, "applyDefaults 清理旧装饰开关 showBorder")
	ok(legacy.scale == 1.5 and legacy.lockPos == true, "清理残留不影响其它设置(scale/lockPos)")
	ok(u.showName == nil and u.showBorder == nil, "applyDefaults 不再写入 showName/showBorder")
	ok(u.hudCorner == "TOPLEFT", "applyDefaults 补角标默认角落=左上(避开 ElvUI 小地图热区)")
	--[2026-12-29 新增设置项: hideHud / hudSideScale]
	ok(u.hideHud == false, "applyDefaults 补 hideHud 默认 false")
	ok(u.hudSideScale == 0.75, "applyDefaults 补 hudSideScale 默认 0.75")
	ok(u.ttsEnabled == nil and u.ttsVoice == nil and u.ttsVolume == nil and u.ttsScope == nil,
		"applyDefaults 不再写入朗读键(语音功能已移除)")
	local keep = { hideHud = true, hudSideScale = 1.0, ttsEnabled = true, ttsVoice = "male_calm",
		ttsVolume = "high", ttsScope = "next" }
	apply(keep)
	ok(keep.hideHud == true and keep.hudSideScale == 1.0,
		"applyDefaults 保留用户已设的 hideHud/hudSideScale")
	ok(keep.ttsEnabled == true and keep.ttsVoice == "male_calm" and keep.ttsVolume == "high"
		and keep.ttsScope == "next", "旧存档朗读键原样忽略(不清理也不消费)")
	local legacySkin = { skin = "gold", skinCustom = { accent = { 1, 0, 0, 1 } } }
	apply(legacySkin)
	ok(legacySkin.skin == nil and legacySkin.skinCustom == nil, "applyDefaults 清理旧皮肤键 skin/skinCustom")
else
	ok(false, "UI.applyDefaults 未导出, 无法直测开关零复位")
end

-- 6.1 真实加载路径的默认值(未预置存档): 应补成修复前的默认值
if not seeded then
	for _, k in ipairs(DEFAULTS_TRUE) do
		ok(gdb[k] == true, "加载后默认值 " .. k .. " = true")
	end
	ok(gdb.alpha == nil, "加载后不写入 alpha(资源条轨道)键")
	ok(gdb.lockPos == false, "加载后默认值 lockPos = false")
	ok(type(gdb.sounds) == "table" and gdb.sounds.enabled == false, "加载后默认值 sounds.enabled = false")
	ok(gdb.showName == nil and gdb.showBorder == nil, "加载后不写入 showName/showBorder(装饰性开关)")
	ok(gdb.hudCorner == "TOPLEFT", "加载后角标默认角落=左上")
	ok(gdb.hideHud == false, "加载后默认值 hideHud = false(只影响信息带显示)")
	ok(gdb.hudSideScale == 0.75, "加载后默认值 hudSideScale = 0.75")
	ok(gdb.skin == nil and gdb.skinCustom == nil, "加载后不写入 skin/skinCustom")
end

-- 6.2 重载路径: 存档里已写入的 false 在 defaults/迁移/回绑后必须仍是 false
--(HGD_SEED_SV=1 的独立进程 = 一次真实 /reload; autoBurst 在有爆发技能的专精里是
-- burstFlags 的聚合态, 由 syncBurst 按设计重算, 故只在此处用 6.0 的直测覆盖)
if seeded then
	for _, k in ipairs(SEED_FALSE) do
		ok(gdb[k] == false, "重载后 " .. k .. " 仍为 false(未被默认值重置)")
	end
	ok(gdb.lockPos == false, "重载后 lockPos 仍为 false")
	ok(gdb.throttleInterval == 0, "重载后 throttleInterval 仍为 0")
	ok(gdb.alpha == nil, "旧存档 alpha(资源条轨道)残留键已清理")
	ok(gdb.hudFade == true, "旧档缺 hudFade 按 true 兜底(默认开启渐隐)")
	ok(gdb.hud == nil, "旧存档 hud 模块开关表(含已删模块 id)已清理")
	ok(gdb.showName == nil and gdb.showBorder == nil, "旧存档装饰性开关 showName/showBorder 已清理")
	ok(gdb.hudCorner == "TOPLEFT", "旧存档非法角名回落默认左上角")
	ok(gdb.skin == nil and gdb.skinCustom == nil, "旧存档皮肤键 skin/skinCustom 已清理")
	ok(gdb.hideHud == false, "旧档缺 hideHud 按 false 兜底")
	ok(gdb.hudSideScale == 0.75, "旧档缺 hudSideScale 按 0.75 兜底")
	ok(gdb.keybind == "F8" and gdb.scale == 1.0, "其它设置(keybind/scale)未被残留清理波及")
end

-- 6.3 设置项不再出现: 控件文案里不应再有跑马灯/血条/蓝条/资源条轨道/技能名称
local bannedText = { "资源条轨道", "血条", "蓝条", "跑马灯", "技能名称",
	--[2026-12-29 主题/皮肤下架: 设置页不得再出现任何皮肤/主题入口或文案]
	"皮肤", "主题", "换肤", "暗夜", "金辉" }
local hitText = {}
for _, w in ipairs(ALL) do
	local txt = w._text
	if type(txt) == "string" then
		for _, b in ipairs(bannedText) do
			if txt:find(b, 1, true) then hitText[#hitText + 1] = txt .. "/" .. b end
		end
	end
end
ok(#hitText == 0, "界面文案不再出现 跑马灯/血条/蓝条/资源条轨道/皮肤/主题"
	.. (#hitText > 0 and (": " .. table.concat(hitText, ", ")) or ""))

-- 6.4 HUD 其余元素与默认浮雕外观仍在: 面板/冷却圈存在, 默认外观初始化与刷新入口均不报错
ok(_G.HuaGuDuoPanel ~= nil, "HUD 主面板仍在")
ok(_G.HuaGuDuoCooldown ~= nil, "HUD 冷却圈仍在")
if _G.HuaGuDuo.UI then
	local ui = _G.HuaGuDuo.UI
	local okc, e = pcall(ui.paintDefault, function() end)
	ok(okc, "默认外观初始化 paintDefault 无报错" .. (okc and "" or (": " .. tostring(e))))
	local okc2, e2 = pcall(ui.refreshNow or function() end)
	ok(okc2, "HUD 刷新入口无报错" .. (okc2 and "" or (": " .. tostring(e2))))
	-- 负向: 主题/皮肤活代码与资源引用必须全部消失
	ok(ui.applySkin == nil and ui.skins == nil and ui.skinWidgets == nil and ui.skinAdd == nil,
		"无 applySkin/skins/skinWidgets/skinAdd(主题系统已删)")
	ok(gdb.skin == nil and gdb.skinCustom == nil, "存档无 skin/skinCustom 键")
	local skinText, skinTex = 0, 0
	for _, w in ipairs(ALL) do
		local txt = w._text
		if type(txt) == "string" and txt ~= "" then
			if txt:find("皮肤", 1, true) or txt:find("主题", 1, true) or txt:find("换肤", 1, true) then
				skinText = skinText + 1
			end
		end
		if type(w._tex) == "string" then
			local low = w._tex:lower()
			if low:find("skin", 1, true) or low:find("theme", 1, true) then skinTex = skinTex + 1 end
		end
	end
	ok(skinText == 0, "界面无皮肤/主题控件或文案(" .. skinText .. " 处)")
	ok(skinTex == 0, "无皮肤/主题专用贴图引用(" .. skinTex .. " 处)")
	-- 负向: 无空菜单/空页签
	local bm = ui.badgeMenu
	ok(bm ~= nil and bm.count >= 5, "角标菜单至少五项")
	if bm then
		local emptyItems = 0
		for i = 1, bm.count do
			local lb = bm.labels[i]
			if type(lb) ~= "string" or lb:gsub("%s", "") == "" then emptyItems = emptyItems + 1 end
		end
		ok(emptyItems == 0, "角标菜单无空项(" .. emptyItems .. " 项为空)")
	end
	local blankLbl = 0
	for _, w in ipairs(ALL) do
		if w._kind == "FontString" and type(w._text) == "string" and w._text ~= ""
			and w._text:find("^%s*$") then blankLbl = blankLbl + 1 end
	end
	ok(blankLbl == 0, "无纯空白标签(不留空菜单/空页签/空行)")
end

-- ============================================================
-- §7 HUD 最小化: 横向信息带(槽位/顺序/渐变) + 唯一角标 + 装饰元素不存在
-- ============================================================
local ui = _G.HuaGuDuo.UI
local band = ui and ui.hudBand
ok(band ~= nil, "信息带已导出 UI.hudBand")
--[2027-01-02 P2: 状态机 S0(非战斗) 会隐藏目标依赖模块, 面板显隐归可见性层; 本节验的是
-- 信息带/施法条/角标/渐隐的视觉与几何, 统一在"战斗中"(S1) 这一档跑, 避免与状态策略交织.
-- S0 自身的行为(保留推荐与常驻项)由 §18.1/18.4 专门断言]
_G.InCombatLockdown = function() return true end
if _G.HuaGuDuo.HudData then _G.HuaGuDuo.HudData.sampleNow() end
if band then
		ok(band.total == 3 and band.mid == 2, "信息带固定 3 槽, 中心=第2槽")
	ok(#band.slots == 3, "3 个槽位 frame 已创建(左=已释放/中=当前/右=将释放)")
	ok(band.alphaAt(band.mid) == 1, "中心槽 alpha = 1.00")
	ok(math.abs(band.alphaAt(1) - 0.54) < 0.001 and math.abs(band.alphaAt(3) - 0.54) < 0.001,
		"两侧槽 alpha = 0.54(公式 max(0.08,1-0.46d), d=1)")
	-- 3 槽尺寸: 中心 40*scale, 两侧 40*scale*hudSideScale(默认 0.75), 正方形
	local v0 = gdb.scale or 1
	local midW = band.slots[band.mid]:GetWidth()
	local lw = band.slots[1]:GetWidth()
	local rw = band.slots[3]:GetWidth()
	ok(math.abs(midW - 40 * v0) < 0.01, "中心槽边长 = 40*scale")
	ok(math.abs(lw - 40 * v0 * 0.75) < 0.01 and math.abs(rw - lw) < 0.001,
		"两侧槽边长 = 40*scale*0.75(默认 hudSideScale)")
	ok(band.slots[1]:GetHeight() == lw and band.slots[3]:GetHeight() == rw, "两侧槽等比缩放(正方形)")
	-- hudSideScale 变化 → 重排; 布局总宽 = 中心 + 2*(侧+gap) + 2*pad, 中心对齐不重叠
	gdb.hudSideScale = 0.5
	ui.layoutHud()
	ok(math.abs(band.slots[1]:GetWidth() - 20 * v0) < 0.01, "hudSideScale=0.5 → 侧槽边长减半")
	local bandW = band.slots[band.mid]:GetWidth() + 2 * (band.slots[1]:GetWidth() + 2 * v0)
	local panelW = _G.HuaGuDuoPanel:GetWidth()
	ok(math.abs(panelW - (bandW + 10 * v0)) < 0.01,
		string.format("面板宽度随缩放重算(%.1f = 信息带 %.1f + 两侧留白)", panelW, bandW))
	ok(bandW >= band.slots[band.mid]:GetWidth() + 2 * band.slots[1]:GetWidth(),
		"三槽总宽不重叠(中心 + 两侧 + 间距)")
	gdb.hudSideScale = 1.0
	ui.layoutHud()
	ok(math.abs(band.slots[1]:GetWidth() - 40 * v0) < 0.01, "hudSideScale=1.0 → 侧槽与中心同大")
	gdb.hudSideScale = 0.75
	ui.layoutHud()
	ok(math.abs(band.slots[3]:GetWidth() - 30 * v0) < 0.01, "恢复 hudSideScale=0.75 → 侧槽回到 75%")

	-- 推进: 连续写入两个推荐, 断言顺序/贴图更新/槽位稳定/无空帧
	local ex = _G.HuaGuDuo.Executor
	local slot1 = band.slots[1]
	gdb.enabled = true
	gdb.showIcon = true
	gdb.hideHud = false
	ex.lastSpellID, ex.lastMacro, ex._displayPos = 116, nil, nil
	ui.refreshNow()
	local b1 = band.current()
	ok(b1[band.mid] and b1[band.mid].id == 116, "中心槽=当前推荐(116)")
	ex.lastSpellID, ex.lastMacro = 133, nil
	ui.refreshNow()
	local b2 = band.current()
	ok(b2[band.mid] and b2[band.mid].id == 133, "推进后中心槽=新推荐(133)")
	ok(b2[band.mid - 1] and b2[band.mid - 1].id == 116, "左1=已释放技能(116), 顺序为 已释放→当前")
	ok(band.slots[1] == slot1, "槽位 frame 未重建(稳定对象, 只换贴图)")
	ok(band.slots[band.mid]._id == 133 and band.slots[band.mid].tex:IsShown(), "中心槽贴图已更新且可见")
	local gapSeen, hole = false, false
	for i = band.mid, band.total do
		if b2[i] then
			if gapSeen then hole = true end
		else
			gapSeen = true
		end
	end
	ok(not hole, "右侧有内容的槽位连续, 无空帧/断档")
	-- 无推荐: 整条带一起清空, 不残留旧槽位
	ex.lastSpellID, ex.lastMacro = 0, nil
	ui.refreshNow()
	local b3 = band.current()
	local anyLeft = false
	for i = 1, band.total do if b3[i] then anyLeft = true end end
	ok(not anyLeft, "无推荐时信息带整条清空(无残留)")
	ex.lastSpellID, ex.lastMacro = 0, nil
end

--[2027-01-02 P2: 角标拖动/吸附只在非战斗可操作(与真实客户端一致), 这里回到 S0 档]
_G.InCombatLockdown = function() return false end
if _G.HuaGuDuo.HudData then _G.HuaGuDuo.HudData.sampleNow() end
-- 7.1 唯一角标: 左右键/悬停提示/拖动锁定/角落吸附
local badge = _G.HuaGuDuoCornerBadge
ok(badge ~= nil, "唯一角标 HuaGuDuoCornerBadge 已创建")
ok(_G.HuaGuDuoModeBtn == nil, "HUD 上的旧模式钮已删除(交互并入角标)")
if badge then
	local onClick = badge:GetScript("OnClick")
	ok(type(onClick) == "function", "角标注册了点击脚本")
	local bmenu = ui.badgeMenu
	ok(bmenu ~= nil, "角标菜单审计口 UI.badgeMenu 已导出")
	ok(type(ui.openAPLPicker) == "function" and type(ui.openSpellList) == "function"
		and type(ui.openSettings) == "function", "菜单复用现有入口(APL方案/技能列表/设置页)已导出")
	if type(onClick) == "function" and bmenu then
		ok(bmenu.count >= 5, "菜单至少五项(切换APL/自定义技能/切换模式/打开主界面/设置)")
		local emptyItem = 0
		for i = 1, bmenu.count do
			local lb = bmenu.labels[i]
			if type(lb) ~= "string" or lb:gsub("%s", "") == "" then emptyItem = emptyItem + 1 end
		end
		ok(emptyItem == 0, "菜单无空项(" .. emptyItem .. ")")
		ui.closeBadgeMenu()
		gdb.targetMode = "smart"
		onClick(badge, "LeftButton")
		ok(bmenu.isOpen(), "角标左键 → 打开功能菜单(不再直接切模式)")
		ok(gdb.targetMode == "smart", "左键本身不再改模式(模式切换在菜单里)")
		ok(ui.badgeMenuCatcher and ui.badgeMenuCatcher:IsShown(), "菜单打开时全屏 catcher 生效(点外部可关)")
		ui.badgeMenuCatcher:GetScript("OnMouseDown")(ui.badgeMenuCatcher)
		ok(not bmenu.isOpen(), "点击菜单外部 → 关闭菜单")
		onClick(badge, "LeftButton")
		local menuF = _G.HuaGuDuoBadgeMenu
		ok(menuF ~= nil and menuF:IsShown(), "菜单 frame HuaGuDuoBadgeMenu 已显示")
		if menuF then
			--[2026-12-30 修复(c029de1): Esc 不再靠 OnKeyDown 抢键(会与 ESC 绑定双弹),
			--改为登记 UISpecialFrames, 由 FrameXML CloseSpecialWindows 在游戏菜单之前关掉]
			local kd = menuF:GetScript("OnKeyDown")
			ok(kd == nil, "菜单不再自建 OnKeyDown(避免 Esc 双弹)")
			local listed = false
			for _, v in ipairs(_G.UISpecialFrames or {}) do
				if v == "HuaGuDuoBadgeMenu" then listed = true end
			end
			ok(listed, "Esc 关闭走 UISpecialFrames 标准路径")
			-- 模拟 CloseSpecialWindows 的标准动作: 直接 Hide + 触发 OnHide
			menuF:Hide()
			local onHide = menuF:GetScript("OnHide")
			if type(onHide) == "function" then onHide(menuF) end
			ok(not bmenu.isOpen(), "Esc(标准关窗) → 关闭菜单")
		end
		-- 菜单"切换模式": single→aoe→smart 循环, 与设置页同一份 db.targetMode
		gdb.targetMode = "smart"
		ui.cycleTargetMode()
		ok(gdb.targetMode == "single", "菜单切模式 smart→single")
		ui.cycleTargetMode()
		ok(gdb.targetMode == "aoe", "菜单切模式 single→aoe")
		ui.cycleTargetMode()
		ok(gdb.targetMode == "smart", "菜单切模式 aoe→smart(循环闭环)")
		local opened = 0
		local realOpen = ui.openConfig
		ui.openConfig = function() opened = opened + 1 return realOpen() end
		onClick(badge, "RightButton")
		ui.openConfig = realOpen
		ok(opened == 1, "角标右键仍是直接打开主界面(一次点击直达)")
		ui.closeBadgeMenu()
	end
	local onEnter, onLeave = badge:GetScript("OnEnter"), badge:GetScript("OnLeave")
	ok(type(onEnter) == "function" and type(onLeave) == "function", "角标注册了悬停脚本")
	if type(onEnter) == "function" then
		onEnter(badge)
		local tip = table.concat(GameTooltip._lines or {}, "|")
		ok(tip:find("角标", 1, true) ~= nil, "悬停提示含角标名称")
		ok(tip:find("左键", 1, true) ~= nil and tip:find("右键", 1, true) ~= nil, "悬停提示写明左键/右键操作")
		ok(tip:find("当前目标模式", 1, true) ~= nil, "悬停提示显示当前目标模式")
		onLeave()
		ok(GameTooltip._shown == false, "离开角标后悬停提示关闭")
	end
	local moved = 0
	badge.StartMoving = function() moved = moved + 1 return badge end
	gdb.lockPos = true
	badge:GetScript("OnDragStart")(badge)
	ok(moved == 0, "锁定位置时角标不可拖动")
	gdb.lockPos = false
	badge:GetScript("OnDragStart")(badge)
	ok(moved == 1, "解锁后角标可拖动")
	badge.GetCenter = function() return -900, -500 end
	badge:GetScript("OnDragStop")(badge)
	ok(gdb.hudCorner == "BOTTOMLEFT", "松手吸附到最近角落(左下)并记忆")
	local okc, e = pcall(ui.applyBadgeCorner)
	ok(okc, "角标锚点按记忆角落重算无报错" .. (okc and "" or (": " .. tostring(e))))
end

-- 7.1.2 角标层级 / 菜单 ESC / 默认角落迁移(c029de1 泰坦实测三项修复)
local badgeZ = _G.HuaGuDuoCornerBadge
ok(badgeZ ~= nil, "角标 frame 已创建")
if badgeZ then
	ok(badgeZ:GetFrameStrata() == "TOOLTIP", "角标层级=TOOLTIP(不再被 ElvUI 小地图等上层框体吃掉鼠标)")
end
ok(ui.badgeMenu ~= nil and ui.badgeMenu.escVia == "UISpecialFrames", "菜单 ESC 走 UISpecialFrames 标准路径")
local menuZ = _G.HuaGuDuoBadgeMenu
ok(menuZ ~= nil, "角标菜单 frame 已创建")
if menuZ then
	ok(menuZ:GetFrameStrata() == "TOOLTIP", "菜单层级=TOOLTIP(与角标同步)")
end
ok(ui.badgeMenuCatcher ~= nil and ui.badgeMenuCatcher:GetFrameStrata() == "TOOLTIP",
	"菜单 catcher 层级=TOOLTIP")
local listedZ = false
for _, v in ipairs(_G.UISpecialFrames or {}) do
	if v == "HuaGuDuoBadgeMenu" then listedZ = true end
end
ok(listedZ, "菜单名已登记 UISpecialFrames(ESC 只关菜单, 不弹游戏菜单)")
if ui.openBadgeMenu and menuZ then
	ui.openBadgeMenu()
	ok(ui.badgeMenu.isOpen() == true and ui.badgeMenuCatcher:IsShown() == true, "左键开菜单: 菜单与 catcher 同时显示")
	-- 标准关窗路径(FrameXML CloseSpecialWindows 直接 Hide)也要把 catcher 收掉
	menuZ:Hide()
	local onHideZ = menuZ:GetScript("OnHide")
	if type(onHideZ) == "function" then onHideZ(menuZ) end
	ok(ui.badgeMenu.isOpen() == false and ui.badgeMenuCatcher:IsShown() == false,
		"标准 Hide 关菜单时 catcher 一起收掉(不留全屏鬼影)")
end
local legacyCorner = { hudCorner = "TOPRIGHT" }
ui.applyDefaults(legacyCorner)
ok(legacyCorner.hudCorner == "TOPRIGHT", "旧存档 TOPRIGHT 不被强制改写(只改默认值)")
local missingCorner = {}
ui.applyDefaults(missingCorner)
ok(missingCorner.hudCorner == "TOPLEFT", "无存档时补默认左上")

-- 7.1.3 角标朝向: 箭头必须指向屏幕内侧, 四个角落逐一镜像
local BADGE_DIR = {
	TOPLEFT = "BOTTOMRIGHT", TOPRIGHT = "BOTTOMLEFT",
	BOTTOMLEFT = "TOPRIGHT", BOTTOMRIGHT = "TOPLEFT",
}
local BADGE_INWARD = {
	TOPLEFT = { 1, -1 }, TOPRIGHT = { -1, -1 }, BOTTOMLEFT = { 1, 1 }, BOTTOMRIGHT = { -1, 1 },
}
if ui.applyBadgeCorner then
	for _, c in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
		gdb.hudCorner = c
		local okc, e = pcall(ui.applyBadgeCorner)
		local a = ui.badgeArrow
		ok(okc and a ~= nil, "角标朝向: " .. c .. " 锚点重算并导出朝向" .. (okc and "" or (": " .. tostring(e))))
		if a then
			local ix, iy = BADGE_INWARD[c][1], BADGE_INWARD[c][2]
			ok(a.corner == c and a.dir == BADGE_DIR[c],
				string.format("角标朝向: %s 箭头指向 %s(屏幕内侧)", c, BADGE_DIR[c]))
			ok(a.sx == ix and a.sy == iy,
				string.format("角标朝向: %s 内侧方向符号 (%d,%d)", c, ix, iy))
			ok(a.apex.x * ix > 0 and a.apex.y * iy > 0,
				string.format("角标朝向: %s 箭头 apex(%d,%d) 落在屏幕内侧象限", c, a.apex.x, a.apex.y))
			local shrinking, inward = true, true
			for i = 2, #a.rows do
				if a.rows[i].w >= a.rows[i - 1].w then shrinking = false end
				if a.rows[i].t >= a.rows[i - 1].t then inward = false end
			end
			ok(shrinking and inward, "角标朝向: " .. c .. " 箭头逐级收窄并沿对角线指向内侧")
		end
	end
	gdb.hudCorner = "TOPLEFT"
	ui.applyBadgeCorner()
	ok(ui.badgeArrow and ui.badgeArrow.dir == "BOTTOMRIGHT", "角标默认左上角时箭头指右下(默认朝向)")
end

--[2027-01-02 P2: 信息带视觉断言的基准档是 S1(战斗中), 回到该档再验槽位 alpha/渐隐]
_G.InCombatLockdown = function() return true end
if _G.HuaGuDuo.HudData then _G.HuaGuDuo.HudData.sampleNow() end
-- 7.4 3 槽整槽 alpha + 信息带渐隐 + 角标独立可见性(与渐隐解耦)
local ex2 = _G.HuaGuDuo.Executor
gdb.enabled = true
gdb.showIcon = true
gdb.hideHud = false
ex2.getRecommendationChain = function()
	return { { id = 133, icon = "Interface\\Icons\\Spell_Fire_FlameBolt", name = "火球术" },
		{ id = 116, icon = "Interface\\Icons\\Spell_Frost_FrostBolt02", name = "寒冰箭" } }
end
local realGetTime = GetTime
local fakeNow = 3000
GetTime = function() fakeNow = fakeNow + 1 return fakeNow end
for _, id in ipairs({ 116, 133, 6603 }) do
	ex2.lastSpellID, ex2.lastMacro, ex2._displayPos = id, nil, nil
	ui.refreshNow()
end
if band then
	ok(band.slotAlpha ~= nil, "整槽 alpha: 已导出 slotAlpha(读槽 frame)")
	local cur = band.current()
	ok(cur[band.mid] ~= nil and cur[band.mid - 1] ~= nil and cur[band.mid + 1] ~= nil,
		"3 槽同时有内容(左=已释放/中=当前/右=将释放)")
	ok(band.slotAlpha(band.mid) == 1, "整槽 alpha: 中心槽 frame alpha = 1.0")
	ok(math.abs(band.slotAlpha(band.mid - 1) - 0.54) < 0.001
		and math.abs(band.slotAlpha(band.mid + 1) - 0.54) < 0.001,
		"整槽 alpha: 两侧槽 frame alpha = 0.54(frame 级, 不是 texture)")
	local allMatch = true
	for di = 1, band.total do
		if cur[di] then
			if math.abs(band.slotAlpha(di) - band.alphaAt(di)) > 0.001 then allMatch = false end
			local slot = band.slots[di]
			if not (slot and slot.tex and slot.tex:GetAlpha() == 1 and slot.tex:IsShown()) then allMatch = false end
		end
	end
	ok(allMatch, "整槽 alpha: 有内容槽 frame alpha=公式值, 子元素(图标)保持 1 随槽整体继承")
	-- 空槽 alpha 归 0
	ex2.getRecommendationChain = function() return {} end
	ex2.lastSpellID, ex2.lastMacro = 61304, nil
	ui.refreshNow()
	ok(band.current()[band.mid + 1] == nil and band.slotAlpha(band.mid + 1) == 0,
		"空槽整槽 alpha = 0(不残留上一拍)")
	ex2.lastSpellID, ex2.lastMacro = 0, nil
	ui.refreshNow()
	local allZero = true
	for di = 1, band.total do if band.slotAlpha(di) ~= 0 then allZero = false end end
	ok(allZero, "无推荐时所有槽位 alpha = 0")

	--[2026-12-30 修复(ba6d7f9 泰坦实测): 历史槽 id=nil 但带 tex 时曾按"有内容"给 0.54,
	--留下半透明残影; 现在 id/icon 任一为空即整槽 alpha=0 并清贴图]
	local curDirty = band.current()
	curDirty[band.mid - 1] = { tex = "Interface\\Icons\\Spell_Fire_FlameBolt" }
	curDirty[band.mid] = { id = 133, tex = "Interface\\Icons\\Spell_Fire_FlameBolt" }
	band.apply()
	ok(band.slotAlpha(band.mid - 1) == 0, "空槽(只有图标没有ID)整槽 alpha = 0(不再残留 0.54)")
	ok(band.slots[band.mid - 1] and band.slots[band.mid - 1].tex
		and band.slots[band.mid - 1].tex:IsShown() == false, "空槽贴图已隐藏(清掉上一拍残影)")
	ok(band.slotAlpha(band.mid) == 1, "中心槽有内容: 整槽 alpha 仍为 1.0(不受空槽修复影响)")
	curDirty[band.mid - 1] = { id = 116, tex = "Interface\\Icons\\Spell_Frost_FrostBolt02" }
	band.apply()
	ok(math.abs(band.slotAlpha(band.mid - 1) - band.alphaAt(band.mid - 1)) < 0.001,
		"有内容才按距离公式: 两侧槽 alpha = alphaAt(d)")
	ok(band.slots[band.mid - 1].tex:IsShown() == true, "有内容后贴图重新显示")

	--[2026-12-30 QA 71b7d67: 历史槽三种状态都必须干净——hist=1 但 id=nil / hist=0 / 有内容,
	-- 且"清历史"入口必须同拍重绘, 不能等下一次 updateDisplay(隐藏/停帧时就是 0.54 残影来源)]
	local function slotTex(i) local s = band.slots[i]; return s and s.tex end
	band.current()[band.mid - 1] = { id = nil, tex = "Interface\\Icons\\Spell_Fire_FlameBolt" }
	band.apply()
	ok(band.slotAlpha(band.mid - 1) == 0, "hist=1 id=nil: 整槽 alpha=0")
	ok(slotTex(band.mid - 1) and slotTex(band.mid - 1)._tex == nil
		and slotTex(band.mid - 1):IsShown() == false, "hist=1 id=nil: 贴图清空并隐藏")
	band.current()[band.mid - 1] = nil
	band.apply()
	ok(band.slotAlpha(band.mid - 1) == 0 and slotTex(band.mid - 1)._tex == nil,
		"hist=0: 空历史槽 alpha=0 且无贴图")
	band.current()[band.mid - 1] = { id = 116, tex = "Interface\\Icons\\Spell_Frost_FrostBolt02" }
	band.apply()
	ok(math.abs(band.slotAlpha(band.mid - 1) - band.alphaAt(band.mid - 1)) < 0.001
		and slotTex(band.mid - 1)._tex ~= nil and slotTex(band.mid - 1):IsShown(),
		"有内容: 历史槽按距离公式 alpha 且贴图可见")
	-- 清历史入口: 同拍清零, 不依赖下一拍
	band.resetHistory()
	ex2.lastSpellID, ex2.lastMacro = 133, nil
	ui.refreshNow()
	ex2.lastSpellID = 116
	ui.refreshNow()
	ok(band.historyCount() >= 1, "推进后历史槽有内容(hist>=1)")
	ok(band.slotAlpha(band.mid - 1) > 0, "有历史时左槽 alpha>0(基线)")
	band.resetHistory()
	ok(band.historyCount() == 0 and band.chainCount() == 0, "resetHistory 清空历史与后继链")
	local allClean = true
	for di = 1, band.total do
		if band.slotAlpha(di) ~= 0 then allClean = false end
		local st = slotTex(di)
		if st and (st:IsShown() or st._tex ~= nil) then allClean = false end
	end
	ok(allClean, "resetHistory 同拍把所有槽 alpha=0、贴图清空隐藏(不等下一拍)")
	-- 隐藏态: 面板不可见时不得保留任何槽 alpha
	_G.HuaGuDuoPanel:Hide()
	band.current()[band.mid - 1] = { id = 116, tex = "Interface\\Icons\\Spell_Frost_FrostBolt02" }
	band.apply()
	ok(band.slotAlpha(band.mid - 1) == 0, "面板隐藏时 band.apply 不保留槽 alpha(无 0.54 残影)")
	_G.HuaGuDuoPanel:Show()
	band.current()[band.mid - 1] = nil
	band.apply()
	-- GCD 圈锚在中心槽(创建时 SetPoint 到 mid), 这里断言锚点未被本次修复改动
	ok(_G.HuaGuDuoCooldown ~= nil and band.mid == 2, "GCD 圈仍在中心槽锚点(中心槽序号不变)")
end
--[2026-12-30 复验项1: 施法条填充(读条→填充>0 / 结束→隐藏 / 中断→隐藏清零).
--用 Compat.CastInfo 打桩 + 手动驱动一次 updateResBars, 不依赖 OnUpdate 计时]
local cast = ui.hudCast
ok(cast ~= nil and cast.track ~= nil and cast.fill ~= nil, "施法条三件套已导出(UI.hudCast)")
if cast then
	local realCastInfo2 = _G.HuaGuDuo.Compat.CastInfo
	local tCast = 4000
	GetTime = function() return tCast end
	gdb.enabled, gdb.showIcon, gdb.hideHud = true, true, false
	_G.HuaGuDuoPanel:Show()
	ui.applyHudVisibility()
	ok(cast.on() == true, "施法条在 HUD 显示态处于开启(castOn=true)")
	_G.HuaGuDuo.Compat.CastInfo = function() return "愈合", 48443, 3000000, 3001500 end
	tCast = 3000.75
	ui.updateResBars()
	local w1 = cast.fillWidth()
	ok(cast.fill:IsShown() == true and w1 > 0, "开始施法: 填充可见且宽度>0(实际 " .. tostring(w1) .. ")")
	local trackW = cast.track:GetWidth() or 0
	ok(trackW > 0 and math.abs(w1 - trackW * 0.5) < 0.01, "填充宽度 = 轨道宽 × 进度(50%)")
	_G.HuaGuDuo.Compat.CastInfo = function() return nil end
	ui.updateResBars()
	ok(cast.fill:IsShown() == false and cast.text:IsShown() == false and cast.fillWidth() <= 0,
		"施法结束: 填充归零并隐藏/倒计时文本隐藏")
	_G.HuaGuDuo.Compat.CastInfo = function() return "愈合", 48443, 3000000, 3001500 end
	tCast = 3000.2
	ui.updateResBars()
	ok(cast.fill:IsShown() == true and cast.fillWidth() > 0, "再次开始施法: 填充恢复")
	_G.HuaGuDuo.Compat.CastInfo = function() return nil end
	ui.updateResBars()
	ok(cast.fill:IsShown() == false and cast.fillWidth() <= 0,
		"施法中被打断(CastInfo 空): 填充清零隐藏")
	gdb.hideHud = true
	ui.applyHudVisibility()
	_G.HuaGuDuo.Compat.CastInfo = function() return "愈合", 48443, 3000000, 3001500 end
	tCast = 3000.9
	ui.updateResBars()
	ok(cast.on() == false, "hideHud 开启: 施法条模块被调度层关闭(隐藏态本就不绘制)")
	gdb.hideHud = false
	ui.applyHudVisibility()
	--[2026-12-30 QA 调试入口: preview 用真实时间驱动同一套帧(不伪造 UNIT_SPELLCAST_*),
	-- 断言 开始→填充>0 / 随进度增长 / 到时归零隐藏 / 中途 stop 清零 / 正常 cast 路径不受影响]
	_G.HuaGuDuo.Compat.CastInfo = function() return nil end
	ok(type(cast.preview) == "function", "UI.hudCast.preview 已导出(只读调试入口)")
	tCast = 5000
	ok(cast.preview("愈合", 2.0) == true, "preview 启动返回 true")
	tCast = 5000.5
	ui.updateResBars()
	local pv25 = cast.fillWidth()
	ok(pv25 > 0 and math.abs(pv25 - trackW * 0.25) < 0.01,
		"preview 0.5s/2s: 填充=轨道宽×25%(实际 " .. tostring(pv25) .. ")")
	tCast = 5001.5
	ui.updateResBars()
	local pv75 = cast.fillWidth()
	ok(pv75 > pv25 and math.abs(pv75 - trackW * 0.75) < 0.01, "preview 1.5s/2s: 填充随进度增长到 75%")
	ok(cast.text:IsShown() and (cast.text:GetText() or "") ~= "", "preview 中倒计时文本可见")
	tCast = 5002.0
	ui.updateResBars()
	ok(cast.fill:IsShown() == false and cast.fillWidth() <= 0 and cast.text:IsShown() == false,
		"preview 到时: 自动归零并隐藏")
	ok(cast.previewInfo() == nil, "preview 到时后状态已清空")
	tCast = 5010
	cast.preview("愈合", 5)
	tCast = 5011
	ui.updateResBars()
	ok(cast.fillWidth() > 0, "preview 重启: 填充>0")
	cast.preview(nil)
	ok(cast.fill:IsShown() == false and cast.fillWidth() <= 0, "preview(nil) 中途停止: 立即清零(模拟中断)")
	ok(cast.previewInfo() == nil, "preview 中途停止后状态已清空")
	-- 正常 cast 路径不受影响
	_G.HuaGuDuo.Compat.CastInfo = function() return "愈合", 48443, 3000000, 3001500 end
	tCast = 3000.75
	ui.updateResBars()
	ok(cast.fill:IsShown() and math.abs(cast.fillWidth() - trackW * 0.5) < 0.01,
		"preview 清理后: 正常读条仍按 CastInfo 填充(50%)")
	_G.HuaGuDuo.Compat.CastInfo = function() return nil end
	ui.updateResBars()
	--[复验项1 口径证据: 非战斗且鼠标不在 HUD 上时,
	-- 整条 HUD 按 hudFade 渐隐到 alpha 0; 施法条逻辑上仍在绘制(填充>0)
	-- 但整条不可见—— 这是"自疗读条多帧未见填充"的成因(设计行为),
	-- 不是填充逻辑缺陷. 战斗中 / 悬停 / 关闭 hudFade 时 alpha=1, 填充可见]
	local fadeE = ui.hudFade
	local fadeOrig = gdb.hudFade
	if fadeE and cast.fill then
		gdb.hudFade = true
		_G.InCombatLockdown = function() return false end
		fadeE.setHover(false)
		fadeE.tick(1.0)
		_G.HuaGuDuo.Compat.CastInfo = function() return "愈合", 48443, 3000000, 3001500 end
		GetTime = function() return 3000.75 end
		ui.updateResBars()
		ok(fadeE.state().alpha <= 0.01 and cast.fillWidth() > 0,
			"口径证据: 非战斗+未悬停 → 整条 HUD alpha=0(填充仍>0, 肉眼不可见)")
		fadeE.setHover(true)
		fadeE.tick(1.0)
		ok(fadeE.state().alpha >= 0.99 and cast.fillWidth() > 0, "鼠标悬停 HUD → alpha=1 且填充>0(可见)")
		_G.InCombatLockdown = function() return true end
		fadeE.setHover(false)
		fadeE.tick(1.0)
		ok(fadeE.state().alpha >= 0.99 and cast.fillWidth() > 0, "战斗中 → alpha=1 且填充>0(QA 应在此场景复验)")
		_G.InCombatLockdown = function() return false end
		gdb.hudFade = fadeOrig
		fadeE.setHover(true)
		fadeE.tick(1.0)
	end
	_G.HuaGuDuo.Compat.CastInfo = realCastInfo2
	GetTime = realGetTime
end
--[2026-12-30 复验项2: 合成动作ID(>=8000000)的图标必须取 APL 行图标(Executor.lastIcon),
--不能拿伪ID去 SpellTexture(部分客户端会返回资源/占位图标)]
local exI = _G.HuaGuDuo.Executor
local midSlotI = band and band.slots[band.mid]
if exI and midSlotI and midSlotI.tex then
	local gotTex
	local realSetTex = midSlotI.tex.SetTexture
	midSlotI.tex.SetTexture = function(_, t) gotTex = t end
	local realNameI, realTexI = _G.HuaGuDuo.Compat.SpellName, _G.HuaGuDuo.Compat.SpellTexture
	_G.HuaGuDuo.Compat.SpellName = function(id)
		if tonumber(id) == 8080002 then return "生命绽放" end
		return realNameI(id)
	end
	_G.HuaGuDuo.Compat.SpellTexture = function(id)
		if tonumber(id) == 8080002 then return "Interface\\Icons\\INV_Misc_QuestionMark" end
		if tonumber(id) == 133 then return "Interface\\Icons\\Spell_Fire_FlameBolt" end
		return realTexI(id)
	end
	local realItemSlot = exI.lastItemSlot
	exI.lastItemSlot = nil
	midSlotI._id = -1
	exI.lastSpellID, exI.lastMacro = 8080002, nil
	exI.lastIcon = "Interface\\Icons\\Spell_Nature_Regrowth"
	exI._displayPos = nil
	ui.refreshNow()
	ok(gotTex == "Interface\\Icons\\Spell_Nature_Regrowth",
		"伪action(8080002)图标=APL行图标(不取伪ID的占位/资源图标), 实际 " .. tostring(gotTex))
	gotTex = nil
	midSlotI._id = -1
	exI.lastSpellID, exI.lastMacro = 133, nil
	exI.lastIcon = nil
	exI._displayPos = nil
	ui.refreshNow()
	ok(gotTex == "Interface\\Icons\\Spell_Fire_FlameBolt", "真实技能ID(133)仍按 SpellTexture 解析")
	midSlotI.tex.SetTexture = realSetTex
	exI.lastItemSlot = realItemSlot
	_G.HuaGuDuo.Compat.SpellName, _G.HuaGuDuo.Compat.SpellTexture = realNameI, realTexI
end
GetTime = realGetTime

local fade = ui.hudFade
local panelF = _G.HuaGuDuoPanel
local badgeF = _G.HuaGuDuoCornerBadge
ok(fade ~= nil and type(fade.tick) == "function" and type(fade.state) == "function",
	"渐隐: 状态机已导出 UI.hudFade")
-- 桩里 IsMouseOver 恒真, 显式接管角标鼠标位置(角标可见性需要按位置判定)
local mouseOver = false
badgeF.IsMouseOver = function() return mouseOver end
--[2026-12-30 P0-05: 信息带透明后靠"光标几何是否落在带内"恢复 hover, 这里把两个信号都做成可控:
-- panelHover=命中信号, curX/curY=屏幕光标坐标(mock 面板矩形 -29..29)]
local panelHover = false
panelF.IsMouseOver = function() return panelHover end
local curX, curY = 9000, 9000
_G.GetCursorPosition = function() return curX, curY end
if fade then
	gdb.hudFade = true
	_G.InCombatLockdown = function() return false end
	fade.setHover(false)
	fade.tick(1.0)
	local st = fade.state()
	ok(st.enabled == true and st.target == 0, "渐隐: 非战斗且鼠标离开 → 信息带目标 alpha 0")
	ok(st.alpha <= 0.01 and panelF:GetAlpha() <= 0.01, "渐隐: 信息带已平滑淡出到 0")
	ok(panelF:IsShown() and panelF:IsMouseEnabled() == false,
		"P0-05: 渐隐到 alpha 0 → EnableMouse(false), 隐形面板不再挡点击")
	ok(fade.state().mouse == false, "P0-05: 状态机同步 mouse=false(透明度即命中态)")
	fade.setHover(true)
	fade.tick(1.0)
	ok(fade.state().alpha >= 0.99 and panelF:GetAlpha() >= 0.99, "鼠标移入信息带热区 → 淡入到 1")
	ok(panelF:IsMouseEnabled() == true and fade.state().mouse == true,
		"P0-05: 恢复可见 → EnableMouse(true) 重新命中(悬停/拖动照旧)")
	local pEnter, pLeave = panelF:GetScript("OnEnter"), panelF:GetScript("OnLeave")
	ok(type(pEnter) == "function" and type(pLeave) == "function", "信息带面板注册 OnEnter/OnLeave 热区")
	if type(pEnter) == "function" then
		fade.setHover(false)
		pEnter(panelF)
		ok(fade.state().hover == true, "面板 OnEnter → hover 命中(鼠标回到原位置可淡入)")
		pLeave(panelF)
		ok(fade.state().hover == false, "面板 OnLeave → hover 释放")
	end
	fade.setHover(true)
	fade.tick(1.0)
	fade.setHover(false)
	fade.tick(0.05)
	local midA = fade.state().alpha
	ok(midA < 0.99 and midA > 0.5, string.format("离开后按 elapsed 插值平滑下降(0.05s 后 %.2f, 非跳变)", midA))
	fade.tick(1.0)
	ok(fade.state().alpha <= 0.01, "继续插值到 0(OnUpdate 平滑过渡)")
	_G.InCombatLockdown = function() return true end
	ok(fade.state().target == 1, "战斗中信息带锁定可见(目标 alpha 1)")
	fade.tick(1.0)
	ok(fade.state().alpha >= 0.99, "进战后信息带淡入到 1")
	_G.InCombatLockdown = function() return false end
	ok(fade.state().target == 0, "脱战后恢复可渐隐(目标 0)")
	gdb.hudFade = false
	ok(fade.state().target == 1, "hudFade 关闭 → 信息带目标恒为 1(常显)")
	fade.tick(1.0)
	ok(fade.state().alpha >= 0.99, "hudFade 关闭 → 信息带实际 alpha 回到 1")
	gdb.hudFade = true
	if slashFn then
		slashFn("import hudFade=false")
		ok(gdb.hudFade == false, "导入白名单接受 hudFade(可关闭渐隐)")
		slashFn("import hudFade=true")
		ok(gdb.hudFade == true, "导入白名单可再开启 hudFade")
	end
	--[2026-12-30 P0-05: 透明时鼠标关了, OnEnter 不会再触发; 必须靠光标几何把 hover 找回来,
	-- 否则渐隐一次以后信息带永远回不来]
	_G.InCombatLockdown = function() return false end
	gdb.hudFade = true
	fade.setHover(false)
	fade.tick(1.0)
	ok(panelF:IsMouseEnabled() == false, "P0-05: 完全透明时鼠标命中关闭")
	curX, curY = 0, 0
	fade.tick(0.05)
	ok(fade.state().hover == true, "P0-05: 透明期按光标几何判定 hover(mock 面板矩形内)")
	fade.tick(0.25)
	ok(fade.state().alpha >= 0.99 and panelF:IsMouseEnabled() == true,
		"P0-05: 光标移回 → 淡入并恢复 EnableMouse(true)")
	curX, curY = 9000, 9000
	fade.setHover(false)
	fade.tick(1.0)
	ok(fade.state().alpha <= 0.01 and panelF:IsMouseEnabled() == false,
		"P0-05: 光标离开 → 再次淡出到透明并让出点击")
end

-- 7.4.1 角标可见性: 默认隐藏 / 仅非战斗悬停可见 / 战斗中不可见且不响应鼠标 / 与信息带解耦
local bv = ui.badgeVis
ok(bv ~= nil and type(bv.tick) == "function" and type(bv.state) == "function",
	"角标可见性: 已导出 UI.badgeVis")
if bv and fade then
	_G.InCombatLockdown = function() return false end
	mouseOver = false
	bv.refresh()
	bv.setHover(false)
	bv.tick(1.0)
	ok(badgeF:GetAlpha() <= 0.01, "角标默认隐藏(非战斗且未悬停 → alpha 0)")
	ok(badgeF:IsShown(), "角标 frame 仍显示(alpha 0 也能被鼠标命中)")
	mouseOver = true
	bv.setHover(true)
	bv.tick(1.0)
	ok(badgeF:GetAlpha() >= 0.99, "非战斗且鼠标经过角标热区 → alpha 1")
	-- 与信息带解耦: 信息带淡到 0 时角标仍按 hover 显示
	fade.setHover(false)
	fade.tick(1.0)
	ok(panelF:GetAlpha() <= 0.01 and badgeF:GetAlpha() >= 0.99,
		"角标不再随整条 HUD 一起淡出(信息带 0 时角标仍 1)")
	bv.setHover(false)
	bv.tick(1.0)
	ok(badgeF:GetAlpha() <= 0.01, "鼠标离开角标 → 淡出到 0")
	-- 战斗中: 强制不可见 + EnableMouse(false)
	_G.InCombatLockdown = function() return true end
	mouseOver = true
	bv.refresh()
	ok(badgeF:IsMouseEnabled() == false, "战斗中角标 EnableMouse(false)(不响应鼠标)")
	bv.tick(1.0)
	ok(badgeF:GetAlpha() <= 0.01, "战斗中角标强制不可见(alpha 0)")
	ok(badgeF:IsShown(), "战斗中角标 frame 仍在(只隐藏视觉, 锚点/入口不丢)")
	-- 脱战后按鼠标位置恢复
	_G.InCombatLockdown = function() return false end
	bv.refresh()
	ok(badgeF:IsMouseEnabled() == true, "脱战后角标恢复 EnableMouse(true)")
	bv.tick(1.0)
	ok(badgeF:GetAlpha() >= 0.99, "脱战且鼠标仍在角标上 → 按位置恢复显示")
	mouseOver = false
	bv.setHover(false)
	bv.tick(1.0)
	ok(badgeF:GetAlpha() <= 0.01, "脱战鼠标不在角标上 → 保持隐藏")
	-- 菜单打开期间保持可见
	ui.openBadgeMenu()
	bv.tick(1.0)
	ok(badgeF:GetAlpha() >= 0.99, "菜单打开期间角标保持可见")
	ui.closeBadgeMenu()
	bv.tick(1.0)
	ok(badgeF:GetAlpha() <= 0.01, "关闭菜单后角标恢复按 hover 隐藏")
end

-- 7.5 hideHud: 只影响信息带显示, 推荐/按键/朗读链路继续
--[2027-01-02 P2: 角标小节末尾把战斗态改回了 false, 这里要复核的是"hideHud 一开一关"
-- 对信息带的影响, 统一在 S1(战斗中) 跑(S0 也显示推荐, 但本节的档位口径固定在 S1)]
_G.InCombatLockdown = function() return true end
if _G.HuaGuDuo.HudData then _G.HuaGuDuo.HudData.sampleNow() end
gdb.enabled = true
gdb.showIcon = true
gdb.hideHud = true
ex2.getRecommendationChain = function() return {} end
ex2.lastSpellID, ex2.lastMacro, ex2._displayPos = 133, nil, nil
ui.refreshNow()
ok(not panelF:IsShown(), "hideHud=true → 信息带隐藏(不占视觉)")
local hb = band and band.current()
ok(hb and hb[band.mid] and hb[band.mid].id == 133, "hideHud 下推荐仍照常计算(中心槽=当前推荐)")
ex2.lastSpellID, ex2.lastMacro = 116, nil
ui.refreshNow()
ok(band and band.current()[band.mid] and band.current()[band.mid].id == 116,
	"hideHud 下推荐继续推进(未停止 OnUpdate/推荐链路)")
ui.openBadgeMenu()
ok(ui.badgeMenu and ui.badgeMenu.isOpen(), "hideHud 下角标仍可悬停/打开菜单")
ui.closeBadgeMenu()
gdb.hideHud = false
ui.refreshNow()
ok(panelF:IsShown(), "hideHud=false → 信息带恢复显示")
if slashFn then
	slashFn("import hideHud=true")
	ok(gdb.hideHud == true, "导入白名单接受 hideHud")
	ok(not panelF:IsShown(), "导入 hideHud=true 后信息带立即隐藏")
	slashFn("import hideHud=false")
	ok(gdb.hideHud == false and panelF:IsShown(), "导入 hideHud=false 后信息带恢复")
	slashFn("import hudSideScale=0.5")
	ok(gdb.hudSideScale == 0.5, "导入白名单接受 hudSideScale")
	slashFn("import hudSideScale=0.75")
end
ui.layoutHud()

-- 7.2 装饰元素不存在: 无蚀刻边框/镶嵌底座贴图, 无 BACKGROUND 层底纹/描边
local function walkRegions(w, fn)
	for _, c in ipairs(w._children or {}) do
		fn(c)
		walkRegions(c, fn)
	end
end
local decoTex, bgTextures = {}, 0
if _G.HuaGuDuoPanel then
	walkRegions(_G.HuaGuDuoPanel, function(w)
		if type(w._tex) == "string" and (w._tex:find("HudFrame", 1, true) or w._tex:find("Socket", 1, true)) then
			decoTex[#decoTex + 1] = w._tex
		end
		if w._kind == "Texture" and w._layer == "BACKGROUND" then bgTextures = bgTextures + 1 end
	end)
end
ok(#decoTex == 0, "HUD 不含蚀刻边框/镶嵌底座贴图"
	.. (#decoTex > 0 and (": " .. table.concat(decoTex, ",")) or ""))
ok(bgTextures == 0, "HUD 不含装饰性 BACKGROUND 底纹/描边(" .. bgTextures .. " 个)")

-- 7.3 设置迁移: 导入白名单不再接受装饰性开关, 不会把已删键写回存档
if slashFn then
	slashFn("import showName=true showBorder=true")
	ok(gdb.showName == nil and gdb.showBorder == nil, "导入设置串不再写回 showName/showBorder")
	ok(slashFn ~= nil, "斜杠命令可执行导入")
end

-- ============================================================
-- §8 HUD 统一调度层（M6 阶段1/阶段3）：只读快照 / P0–P3 / 场景显隐 / 密度 / 隐藏不空转 / 无重建
-- ============================================================
local HD = _G.HuaGuDuo.HudData
local HM = _G.HuaGuDuo.HudManager
ok(HD ~= nil and type(HD.sample) == "function" and type(HD.sceneRef) == "table",
	"HudData 只读数据层已加载(场景快照可读)")
ok(HM ~= nil and type(HM.register) == "function" and type(HM.refresh) == "function",
	"HudManager 调度层已加载")
if HD and HM then
	local realGetTime8 = GetTime
	local T8 = 2000
	GetTime = function() return T8 end
	-- 恢复到"战斗中 + 有效敌对目标 + 小队5人"这一最常见档
	_G.InCombatLockdown = function() return true end
	_G.UnitExists = function(u) return u == "player" or u == "target" end
	_G.UnitCanAttack = function() return true end
	_G.UnitIsDead = function() return false end
	_G.UnitHealth = function() return 8000 end
	_G.GetNumGroupMembers = function() return 5 end
	gdb.enabled = true; gdb.showIcon = true; gdb.hideHud = false
	gdb.hudDensity = "minimal"; gdb.hudAutoAdapt = true
	HD.reset(); HD.sampleNow(); HM.refresh(true)

	-- 8.1 模块注册表: P0–P3 分级 + 密度集合 + 临时层不计常驻限额
	ok(HM.count() >= 5, "模块注册表 ≥5 个(信息带/资源/施法条/辅助/临时), 实际 " .. tostring(HM.count()))
	local prioBad, densBad, tempMod = 0, 0, 0
	for id, m in pairs(HM.modules) do
		if type(m.priority) ~= "number" or m.priority < 0 or m.priority > 3 then prioBad = prioBad + 1 end
		if type(m.densities) ~= "table" then densBad = densBad + 1 end
		if m.temp then tempMod = tempMod + 1 end
	end
	ok(prioBad == 0, "所有模块优先级落在 P0–P3")
	ok(densBad == 0, "所有模块登记了密度集合")
	ok(tempMod >= 1, "临时提示层以 temp 模块注册(不占常驻限额)")
	ok(HM.modules["hud.band"] ~= nil and HM.modules["hud.resource"] ~= nil
		and HM.modules["hud.cast"] ~= nil and HM.modules["hud.aux"] ~= nil and HM.modules["hud.temp"] ~= nil,
		"模块 id 齐全: 信息带/资源/施法条/辅助/临时")
	local ids = HM.orderedIds()
	local sortedOk, prevP = true, -1
	for i = 1, #ids do
		local m = HM.modules[ids[i]]
		if m and m.priority < prevP then sortedOk = false end
		if m then prevP = m.priority end
	end
	ok(sortedOk, "模块按优先级升序排列(P0 先于 P1 先于 P2)")
	ok(ids[1] == "hud.temp", "P0 临时提示排在最前(紧急信息优先)")

	-- 8.2 场景快照: 战斗/有效目标/队伍规模
	local sc = HD.sceneRef
	ok(sc.combat == true, "场景快照: 战斗=true")
	ok(sc.hasTarget == true and sc.hostileTarget == true, "场景快照: 有效敌对目标")
	ok(sc.groupSize == 5 and sc.groupKind == "party", "场景快照: 小队 5 人")
	ok(HM.LIMIT.minimal == 3 and HM.LIMIT.standard == 4 and HM.LIMIT.assist == 5,
		"三档密度限额: 极简3/标准4/辅助5")

	-- 8.3 密度只改显示组合: 极简无 P2; 标准出现 P2; 辅助有 P3(短暂) 且无常驻 P3 模块
	gdb.hudDensity = "minimal"; HM.refresh(true)
	ok(HM.modules["hud.aux"].shown == false, "极简密度: 不显示 P2 关键状态")
	ok(HM.activeCount() <= HM.LIMIT.minimal, "极简密度: 活跃模块不超过限额 3")
	gdb.hudDensity = "standard"; HM.refresh(true)
	ok(HM.modules["hud.aux"].shown == true, "标准密度: 显示 P2 关键状态")
	ok(HM.auxShown() and (HM.auxText() or "") ~= "", "标准密度: P2 文案非空(" .. tostring(HM.auxText()) .. ")")
	ok((HM.auxText() or ""):find("小队", 1, true) ~= nil, "P2 文案含可靠场景量(队伍规模)")
	ok(HM.modules["hud.diag"] == nil, "没有常驻 P3 模块(P3 只能作为短暂提示)")
	ex2.lastSpellID, ex2.lastMacro = 116, nil
	ui.refreshNow()
	local beforeDiag = HM.tempCount()
	ex2.lastSpellID, ex2.lastMacro = 133, nil
	ui.refreshNow()
	ok(HM.tempCount() == beforeDiag, "极简/标准密度: 推荐变化不推 P3 诊断")
	gdb.hudDensity = "assist"; HM.refresh(true)
	ex2.lastSpellID, ex2.lastMacro = 116, nil
	ui.refreshNow()
	ok(HM.bestTemp() ~= nil and HM.bestTemp().key == "diag", "辅助密度: 推荐变化推 P3 诊断摘要(短暂)")
	T8 = T8 + 4
	HM.tick()
	ok(HM.tempCount() == 0, "P3 诊断 3s 后自动消退(不常驻挤占核心)")

	-- 8.4 P0 紧急提示: 血量危险出现/解除; 目标死亡一次性提示
	gdb.hudDensity = "minimal"; HM.refresh(true)
	local realHpPct = _G.HuaGuDuo.Engine.targetHpPct
	_G.HuaGuDuo.Engine.targetHpPct = function() return 20 end
	HD.sampleNow(); HM.refresh(true)
	ok(HD.sceneRef.danger == true, "动态场景: 生命 <35% 判危险")
	ok(HM.bestTemp() ~= nil and HM.bestTemp().key == "danger", "P0: 血量偏低临时提示已出现")
	ok(HM.tempText() ~= nil and HM.tempText() ~= "", "P0: 临时提示有文案")
	_G.HuaGuDuo.Engine.targetHpPct = realHpPct
	HD.sampleNow(); HM.refresh(true)
	ok(HD.sceneRef.danger == false and (HM.bestTemp() == nil or HM.bestTemp().key ~= "danger"),
		"P0: 危险解除后提示立即消失(不残留)")
	_G.UnitIsDead = function(u) return u == "target" end
	HD.sampleNow(); HM.refresh(true)
	ok(HM.bestTemp() ~= nil and HM.bestTemp().key == "target_dead", "P0: 目标死亡提示一次")
	T8 = T8 + 3
	HM.tick()
	ok(HM.tempCount() == 0, "P0: 目标死亡提示 2.5s 自动消退")
	_G.UnitIsDead = function() return false end
	HD.sampleNow(); HM.refresh(true)

	-- 8.5 无有效目标: 目标依赖信息隐藏(不显示过期内容), 信息带本身仍在
	_G.UnitExists = function(u) return u == "player" end
	HD.sampleNow(); HM.refresh(true)
	ok(HD.sceneRef.hasTarget == false, "场景快照: 无有效目标")
	ok(HM.modules["hud.aux"].shown == false, "无有效目标: 目标依赖的 P2 隐藏")
	ok(HM.modules["hud.band"].shown == true, "无有效目标: 信息带本身不隐藏(只是不显示过期目标信息)")
	_G.UnitExists = function(u) return u == "player" or u == "target" end
	HD.sampleNow(); HM.refresh(true)

	-- 8.6 脱战/换目标清理旧信息: 已释放与后继槽立即作废
	gdb.hudDensity = "minimal"; HM.refresh(true)
	ex2.lastSpellID, ex2.lastMacro = 116, nil
	ui.refreshNow()
	ex2.lastSpellID, ex2.lastMacro = 133, nil
	ui.refreshNow()
	local bb = band and band.current()
	ok(bb and bb[band.mid - 1] and bb[band.mid - 1].id == 116, "脱战前: 左槽=已释放(116)")
	_G.InCombatLockdown = function() return false end
	HD.sampleNow(); ui.refreshNow()
	local bb2 = band and band.current()
	ok(bb2 and bb2[band.mid - 1] == nil, "脱战: 已释放历史立即清理(不残留上一目标信息)")
	_G.InCombatLockdown = function() return true end
	HD.sampleNow(); HM.refresh(true)

	-- 8.7 隐藏不空转: hideHud 时模块全隐、采样帧停、不再跑模块回调
	gdb.hideHud = true
	ui.refreshNow()
	ok(not panelF:IsShown(), "hideHud=true: 信息带隐藏")
	ok(HM.isSuspended() == true and HM.activeCount() == 0, "hideHud: 调度层暂停且活跃模块=0")
	ok(HM.tickerActive() == false, "hideHud: 场景采样帧已停(隐藏不空转)")
	local applyBefore, errBefore = HM.stats.applies, HM.stats.errors
	for _ = 1, 5 do HM.refresh(true) end
	ok(HM.stats.applies == applyBefore, "hideHud: 重复刷新不再触发模块显隐(空转=0)")
	ok(HM.stats.errors == errBefore, "hideHud: 无模块错误")
	gdb.hideHud = false
	ui.refreshNow()
	ok(panelF:IsShown() and HM.activeCount() > 0, "hideHud=false: 信息带与模块恢复")
	ok(HM.tickerActive() == true, "恢复后战斗中采样帧重新运行")

	-- 8.8 无重建: 槽位对象与 Frame 数在密度切换/多次刷新后不变
	local slotRef = band and band.slots[1]
	local framesBefore = HM.stats.frames
	for i = 1, 6 do HM.cycleDensity() end
	for _ = 1, 40 do HM.refresh(true) end
	ok(band.slots[1] == slotRef, "信息带槽位 frame 未重建(稳定对象)")
	ok(HM.stats.frames == framesBefore, "Frame 数不随密度切换/刷新增长(创建一次复用)")
	ok(HM.stats.regions <= 2, "调度层只创建 2 个文本区域(辅助/临时), 无新增大面板")

	-- 8.9 设置全链路: 密度/自动适配 的默认、导入、导出、按钮循环
	gdb.hudDensity = "minimal"; gdb.hudAutoAdapt = true
	if slashFn then
		slashFn("import hudDensity=standard hudAutoAdapt=false")
		ok(gdb.hudDensity == "standard" and gdb.hudAutoAdapt == false,
			"导入白名单接受 hudDensity/hudAutoAdapt")
		ok(HM.density() == "standard" and HM.autoAdapt() == false, "调度层立即读到导入后的密度/自动适配")
		slashFn("import hudDensity=minimal hudAutoAdapt=true")
		ok(gdb.hudDensity == "minimal" and gdb.hudAutoAdapt == true, "导入可复位密度/自动适配")
		local exported = {}
		local realPrint8 = print
		print = function(...) exported[#exported + 1] = table.concat({ ... }, " ") end
		slashFn("export")
		print = realPrint8
		local exs = table.concat(exported, " ")
		ok(exs:find("hudDensity=", 1, true) ~= nil, "导出串包含 hudDensity")
		ok(exs:find("hudAutoAdapt=", 1, true) ~= nil, "导出串包含 hudAutoAdapt")
	end
	ok(ui._hudDensityBtn ~= nil and ui._hudAutoAdaptCb ~= nil, "设置页密度按钮/自动适配开关已创建")
	if ui._hudDensityBtn then
		gdb.hudDensity = "minimal"
		ui._hudDensityBtn:GetScript("OnClick")()
		ok(gdb.hudDensity == "standard", "密度按钮循环: 极简→标准")
		ok((ui._hudDensityBtn.text:GetText() or ""):find("标准", 1, true) ~= nil, "密度按钮文案同步")
		ui._hudDensityBtn:GetScript("OnClick")()
		ui._hudDensityBtn:GetScript("OnClick")()
		ok(gdb.hudDensity == "minimal", "密度按钮循环回到极简(闭环)")
	end
	local t8 = {}
	ui.applyDefaults(t8)
	ok(t8.hudDensity == "minimal" and t8.hudAutoAdapt == true, "applyDefaults 补 hudDensity=minimal/hudAutoAdapt=true")
	local bad8 = { hudDensity = "huge", hudAutoAdapt = false }
	ui.applyDefaults(bad8)
	ok(bad8.hudDensity == "minimal" and bad8.hudAutoAdapt == false, "applyDefaults 非法密度回落极简, 显式 false 保留")

	-- 8.10 /hgd hudstats 可读口
	local out8 = {}
	local realPrint9 = print
	print = function(...) out8[#out8 + 1] = table.concat({ ... }, " ") end
	local okc8, e8 = pcall(slashFn or function() end, "hudstats")
	print = realPrint9
	ok(okc8, "/hgd hudstats 执行无报错" .. (okc8 and "" or (": " .. tostring(e8))))
	local txt8 = table.concat(out8, "\n")
	ok(txt8:find("密度", 1, true) ~= nil and txt8:find("活跃模块", 1, true) ~= nil,
		"/hgd hudstats 输出密度与活跃模块")
	ok(txt8:find("刷新=", 1, true) ~= nil and txt8:find("Frame=", 1, true) ~= nil,
		"/hgd hudstats 输出刷新次数与 Frame 数")

	-- 8.11 /hgd cast 仍可打印 + /hgd debugcast 只读预览命令(聊天输入路径)
	local cast11 = ui.hudCast
	local t11 = 6000
	local prevGetTime11 = GetTime
	local realPrint11 = print
	GetTime = function() return t11 end
	gdb.enabled, gdb.showIcon, gdb.hideHud = true, true, false
	_G.HuaGuDuoPanel:Show()
	ui.applyHudVisibility()
	_G.HuaGuDuo.Compat.CastInfo = function() return nil end
	local outCast = {}
	print = function(...) outCast[#outCast + 1] = table.concat({ ... }, " ") end
	local okCast, eCast = pcall(slashFn or function() end, "cast")
	print = realPrint11
	ok(okCast, "/hgd cast 执行无报错" .. (okCast and "" or (": " .. tostring(eCast))))
	local txtCast = table.concat(outCast, "\n")
	ok(txtCast:find("施法条", 1, true) ~= nil and txtCast:find("填充", 1, true) ~= nil,
		"/hgd cast 仍能打印施法条与填充读数")
	local outDc = {}
	print = function(...) outDc[#outDc + 1] = table.concat({ ... }, " ") end
	local okDc, eDc = pcall(slashFn or function() end, "debugcast 愈合 1.5")
	print = realPrint11
	ok(okDc, "/hgd debugcast 执行无报错" .. (okDc and "" or (": " .. tostring(eDc))))
	ok(table.concat(outDc, "\n"):find("调试预览", 1, true) ~= nil, "/hgd debugcast 输出调试预览")
	ok(cast11 and cast11.previewInfo() ~= nil, "/hgd debugcast 已启动预览状态")
	t11 = 6000.75
	ui.updateResBars()
	ok(cast11 and cast11.fillWidth() > 0, "/hgd debugcast 预览随真实时间产生填充")
	local outCastPv = {}
	print = function(...) outCastPv[#outCastPv + 1] = table.concat({ ... }, " ") end
	pcall(slashFn or function() end, "cast")
	print = realPrint11
	ok(table.concat(outCastPv, "\n"):find("调试预览", 1, true) ~= nil,
		"/hgd cast 在预览进行中打印调试预览状态")
	local outStop = {}
	print = function(...) outStop[#outStop + 1] = table.concat({ ... }, " ") end
	local okStop, eStop = pcall(slashFn or function() end, "debugcast stop")
	print = realPrint11
	ok(okStop, "/hgd debugcast stop 执行无报错" .. (okStop and "" or (": " .. tostring(eStop))))
	ok(table.concat(outStop, "\n"):find("已停止", 1, true) ~= nil, "debugcast stop 输出已停止")
	ok(cast11 and cast11.previewInfo() == nil and cast11.fillWidth() <= 0,
		"debugcast stop 清零并结束预览")
	GetTime = prevGetTime11
	_G.HuaGuDuo.Compat.CastInfo = function() return nil end

	-- 复位: 全局桩与设置回到测试前的默认档
	GetTime = realGetTime8
	_G.InCombatLockdown = function() return false end
	_G.UnitExists = function(u) return u == "player" or u == "target" end
	_G.UnitCanAttack = function() return true end
	_G.UnitIsDead = function() return false end
	_G.UnitHealth = function() return 8000 end
	_G.GetNumGroupMembers = function() return 0 end
	gdb.hudDensity = "minimal"; gdb.hudAutoAdapt = true
	gdb.hideHud = false
	HD.clearDynamic(); HD.sampleNow(); HM.refresh(true)
end

-- ============================================================
-- §9 一键驱散(M6): 默认关闭零变化 / 仅治疗插入 / 优先级 / 去重 / 回收
-- ============================================================
do
	local DS = _G.HuaGuDuo.Dispel
	local Compat9 = _G.HuaGuDuo.Compat
	local Engine9 = _G.HuaGuDuo.Engine
	ok(DS ~= nil, "Core/Dispel.lua 已加载(HuaGuDuo.Dispel)")
	ok(_G.HuaGuDuoDB.dispelEnabled == false, "默认值 dispelEnabled = false(关闭时零变化)")
	if DS and Compat9 and Engine9 then
		local aplReal = _G.HuaGuDuo.APL
		local n0 = #(aplReal.ActionList or {})
		ok(DS.Override(aplReal) == nil, "关闭时 Override 返回 nil(推荐完全交给 APL)")
		ok(DS.Install(aplReal) == false, "关闭时 Install 拒绝注入")
		ok(#aplReal.ActionList == n0, "关闭时 ActionList 行数不变(逐拍 diff=0 的结构前提)")

		-- 开启但仍是非治疗专精: 依旧不注入
		ok(DS.IsHealerAPL(aplReal.key) == false, "当前冒烟专精不是治疗专精")
		_G.HuaGuDuoDB.dispelEnabled = true
		DS.InvalidateSpells()
		ok(DS.Install(aplReal) == false, "开启但非治疗专精 → 不注入")
		ok(#aplReal.ActionList == n0, "非治疗专精 ActionList 行数不变")
		ok(DS.Override(aplReal) == nil, "非治疗专精 Override 仍返回 nil")

		--[兼容层打桩: 本端只认"清洁术(4987)"这一条驱散法术(模拟某端 DBC 只有一种清洁术)]
		local cName, cKnown, cIcon = Compat9.SpellName, Compat9.SpellIsKnown, Compat9.SpellIcon
		local cDispel = Compat9.DispelSpells
		local mx9 = Compat9.DispelMatrix()
		ok(mx9 ~= nil and mx9.TITAN and mx9.TITAN["PALADIN:HOLY"] ~= nil,
			"四端驱散矩阵已登记(泰坦神圣骑=清洁术)")
		if Compat9.Flavor == "VANILLA" then
			ok(mx9.VANILLA ~= nil and next(mx9.VANILLA) == nil,
				"vanilla 端矩阵为空(本仓库无治疗专精APL) → 模块不激活")
		end
		Compat9.DispelSpells = function(key)
			if key == "PALADIN:HOLY" then
				return { { id = 4987, types = { "Magic", "Disease", "Poison" } } }
			end
			return cDispel(key)
		end
		Compat9.SpellName = function(q)
			if tonumber(q) == 4987 then return "清洁术" end
			return cName(q)
		end
		Compat9.SpellIsKnown = function(q)
			if tonumber(q) == 4987 then return true end
			return cKnown(q)
		end
		Compat9.SpellIcon = function(q)
			if tonumber(q) == 4987 then return "Interface\\Icons\\Spell_Holy_DispelMagic" end
			return cIcon(q)
		end
		DS.InvalidateSpells()

		local fake = { key = "PALADIN:HOLY", ActionList = { { 6603, "spell", "攻击" } } }
		ok(DS.Install(fake) == true, "治疗专精+开启 → 注入驱散动作行")
		local spells9 = DS.SpellList("PALADIN:HOLY")
		ok(#spells9 == 1 and spells9[1].name == "清洁术", "本端驱散法术表=清洁术(名字+已学双门过滤)")
		ok(#fake.ActionList == 1 + #DS.UNITS, "注入行数 = 单位数(" .. #DS.UNITS .. "), 只追加不覆盖原行")
		ok(fake.ActionList[1][1] == 6603, "原有APL行位置不变(原行仍在第1位)")
		local okRows = true
		for i = 2, #fake.ActionList do
			local row = fake.ActionList[i]
			local id = tonumber(row[1]) or 0
			local txt = tostring(row[3])
			if id < 8900000 or row[2] ~= "macro" or not txt:find("/cast [@", 1, true) then okRows = false end
		end
		ok(okRows, "注入行都是 8900000+ 合成宏行(/cast [@unit,help,nodead] 技能名)")

		-- 目标优先级: 角色 API 可靠 → 坦克 > 治疗(含自己) > 其他
		local present = { player = true, party1 = true, party2 = true, party3 = true }
		local debuffed = { player = true, party1 = true, party2 = true, party3 = true }
		local roles = { player = "HEALER", party1 = "TANK", party2 = "HEALER", party3 = "DAMAGER" }
		local savedAPI = {}
		for k, v in pairs({
			UnitExists = function(u) return present[u] == true end,
			UnitIsDeadOrGhost = function() return false end,
			UnitIsConnected = function() return true end,
			UnitCanAssist = function() return true end,
			UnitGUID = function(u) return "GUID-" .. tostring(u) end,
			IsInRaid = function() return false end,
			UnitGroupRolesAssigned = function(u) return roles[u] end,
		}) do
			savedAPI[k] = DS.API[k]
			DS.API[k] = v
		end
		local realHas9 = Engine9.hasDispellableDebuff
		local realRange9, realVis9 = Compat9.SpellInRange, Compat9.UnitVisible
		Engine9.hasDispellableDebuff = function(u) return debuffed[u] == true end
		Compat9.SpellInRange = function() return 1 end
		Compat9.UnitVisible = function() return true end

		DS.Reset("test")
		ok(select(1, DS.Pick(fake)) == "party1", "角色API可靠: 坦克优先")
		debuffed.party1 = false
		DS.Reset("test")
		ok(select(1, DS.Pick(fake)) == "party2", "角色API可靠: 其次治疗")
		debuffed.party2 = false
		DS.Reset("test")
		ok(select(1, DS.Pick(fake)) == "player", "角色API可靠: 再次自己")
		debuffed.player = false
		DS.Reset("test")
		ok(select(1, DS.Pick(fake)) == "party3", "角色API可靠: 最后其他")

		-- 角色 API 不可靠(全 NONE) → 明确可复现的兜底顺序: 自己 > 友方目标 > 队伍顺序
		roles = {}
		present.target = true
		debuffed = { player = true, target = true, party1 = true }
		DS.Reset("test")
		ok(select(1, DS.Pick(fake)) == "player", "角色API不可靠: 兜底先自己")
		debuffed.player = false
		DS.Reset("test")
		ok(select(1, DS.Pick(fake)) == "target", "角色API不可靠: 兜底其次友方当前目标")
		debuffed.target = false
		DS.Reset("test")
		ok(select(1, DS.Pick(fake)) == "party1", "角色API不可靠: 兜底再按 party1..4 顺序")

		-- 射程/视线/存活检查: 任一不满足就不选该目标(避免空放)
		debuffed = { player = true, party1 = true }
		roles = { player = "HEALER", party1 = "TANK" }
		present.target = nil
		DS.Reset("test")
		Compat9.SpellInRange = function(_, unit) if unit == "party1" then return 0 end return 1 end
		ok(select(1, DS.Pick(fake)) == "player", "坦克超距时不选坦克(改选射程内的自己)")
		DS.Reset("test")
		Compat9.SpellInRange = function() return 1 end
		Compat9.UnitVisible = function(unit) return unit ~= "party1" end
		ok(select(1, DS.Pick(fake)) == "player", "坦克不可见(近似视线)时不选坦克")
		DS.Reset("test")
		Compat9.UnitVisible = function() return true end
		present.party1 = false
		ok(select(1, DS.Pick(fake)) == "player", "坦克不存在时不选坦克")
		present.party1 = true

		-- 去重: 施放确认后同一目标 1.5s 内不重复, 连续按键处理下一个
		debuffed = { player = true, party1 = true }
		DS.Reset("test")
		local u1, _, row1 = DS.Pick(fake)
		ok(u1 == "party1" and row1 ~= nil, "去重前: 先选坦克并给出可施放动作行")
		DS.Override(fake)
		local ex9 = _G.HuaGuDuo.Executor
		ex9._justCastID, ex9._justCastAt = 4987, GetTime() + 3
		DS.Override(fake)
		ok(select(1, DS.Pick(fake)) == "player", "施放确认后同一目标短时间不再选(下一个目标)")
		ok(DS.IsProcessed("GUID-party1"), "已处理目标按 GUID 记账")

		-- 清理: 换目标 / 脱战 / 目标死亡
		fireEvent("PLAYER_TARGET_CHANGED")
		ok(DS.ProcessedCount() == 0, "换目标清空去重队列")
		DS.Reset("test")
		DS.Override(fake)
		ex9._justCastID, ex9._justCastAt = 4987, GetTime() + 4
		DS.Override(fake)
		ok(DS.ProcessedCount() >= 1, "再次施放后重新记账")
		fireEvent("PLAYER_REGEN_ENABLED")
		ok(DS.ProcessedCount() == 0, "脱战清空去重队列")
		ex9._justCastID, ex9._justCastAt = nil, nil

		-- 关闭 → 立即交还推荐, 回收注入行
		_G.HuaGuDuoDB.dispelEnabled = false
		ok(DS.Override(fake) == nil, "关闭后 Override 立即返回 nil")
		local nFake = #fake.ActionList
		ok(DS.Uninstall(fake) == true, "关闭后可回收注入行")
		ok(#fake.ActionList == nFake - #DS.UNITS, "回收后 ActionList 回到注入前行数")
		ok(DS.Override(fake) == nil, "回收后不再返回驱散行")

		-- 复位全部桩
		for k, v in pairs(savedAPI) do DS.API[k] = v end
		Engine9.hasDispellableDebuff = realHas9
		Compat9.SpellInRange, Compat9.UnitVisible = realRange9, realVis9
		Compat9.SpellName, Compat9.SpellIsKnown, Compat9.SpellIcon = cName, cKnown, cIcon
		Compat9.DispelSpells = cDispel
		DS.InvalidateSpells()

		-- 设置全链路: 默认/导入/导出/恢复默认
		local t9 = {}
		ui.applyDefaults(t9)
		ok(t9.dispelEnabled == false, "applyDefaults 补 dispelEnabled=false")
		local keep9 = { dispelEnabled = true }
		ui.applyDefaults(keep9)
		ok(keep9.dispelEnabled == true, "applyDefaults 保留用户已设的 dispelEnabled")
		ok(ui._dispelCb ~= nil, "设置页一键驱散开关已创建")
		if ui._dispelCb then
			ok(ui._dispelCb:GetChecked() == false, "开关默认未勾选")
			ui._dispelCb:SetChecked(true)
			ui._dispelCb:GetScript("OnClick")(ui._dispelCb)
			ok(_G.HuaGuDuoDB.dispelEnabled == true, "勾选开关写入 dispelEnabled=true")
			ui._dispelCb:SetChecked(false)
			ui._dispelCb:GetScript("OnClick")(ui._dispelCb)
			ok(_G.HuaGuDuoDB.dispelEnabled == false, "取消勾选写回 false")
		end
		if slashFn then
			local exp9 = {}
			local realPrint10 = print
			print = function(...) exp9[#exp9 + 1] = table.concat({ ... }, " ") end
			slashFn("export")
			print = realPrint10
			ok(table.concat(exp9, " "):find("dispelEnabled=", 1, true) ~= nil, "导出串包含 dispelEnabled(只读展示)")
			--[2026-12-30 P0-04: 驱散是安全敏感功能, 导入串不再能打开它(功能本身保留, 设置页手动开启)]
			_G.HuaGuDuoDB.dispelEnabled = false
			local imp9 = {}
			local realPrint10b = print
			print = function(...) imp9[#imp9 + 1] = table.concat({ ... }, " ") end
			local okI9 = pcall(slashFn, "import dispelEnabled=true")
			print = realPrint10b
			ok(okI9 and _G.HuaGuDuoDB.dispelEnabled == false, "P0-04: 导入串无法打开一键驱散(安全隔离)")
			ok(table.concat(imp9, " "):find("设置页", 1, true) ~= nil, "P0-04: 被拒项提示去设置页手动开启")
			ok(_G.HuaGuDuo.Dispel ~= nil and type(_G.HuaGuDuo.Dispel.Sync) == "function",
				"P0-04: 一键驱散模块本身保留(仅默认关闭)")
		end
		local out9 = {}
		local realPrint11 = print
		print = function(...) out9[#out9 + 1] = table.concat({ ... }, " ") end
		local okc9, e9 = pcall(slashFn or function() end, "dispel")
		print = realPrint11
		ok(okc9, "/hgd dispel 执行无报错" .. (okc9 and "" or (": " .. tostring(e9))))
		local txt9 = table.concat(out9, "\n")
		ok(txt9:find("开关=", 1, true) ~= nil and txt9:find("本端驱散法术=", 1, true) ~= nil,
			"/hgd dispel 输出开关与本端驱散法术")
	end
end

-- ============================================================
-- §10 HUD P0 回归（5.0.1）：低血不闪 / 导入串边界 / 死宿主 / 驱散隔离 / 透明不挡点击 + 3000 拍
-- ============================================================
local ui10 = _G.HuaGuDuo.UI
local HM10 = _G.HuaGuDuo.HudManager
local HD10 = _G.HuaGuDuo.HudData
local ex10 = _G.HuaGuDuo.Executor
ok(ui10 ~= nil and HM10 ~= nil and HD10 ~= nil and ex10 ~= nil,
	"P0 回归前置: UI/HudManager/HudData/Executor 均已加载")
if ui10 and HM10 and HD10 and ex10 and slashFn then
	local realTime10 = GetTime
	local now10 = 4000
	GetTime = function() return now10 end
	_G.InCombatLockdown = function() return true end
	_G.UnitExists = function(u) return u == "player" or u == "target" end
	_G.UnitCanAttack = function() return true end
	_G.UnitIsDead = function() return false end
	_G.UnitHealth = function() return 8000 end
	_G.GetNumGroupMembers = function() return 5 end
	gdb.enabled, gdb.showIcon, gdb.hideHud = true, true, false
	gdb.hudDensity, gdb.hudAutoAdapt = "minimal", true
	gdb.scale, gdb.x, gdb.y, gdb.hudCorner = 1.0, -200, 100, "TOPLEFT"

	-- 10.1 P0-01 低血量不再闪烁: 危险是"条件维持", 3000 拍内 alpha 必须恒 1
	local realHp10 = _G.HuaGuDuo.Engine.targetHpPct
	_G.HuaGuDuo.Engine.targetHpPct = function() return 20 end
	HD10.reset(); HD10.sampleNow()
	ui10.applyHudVisibility(); HM10.refresh(true)
	ok(HD10.sceneRef.danger == true, "P0-01: 场景判定危险(<35%)")
	ok(HM10.bestTemp() ~= nil and HM10.bestTemp().key == "danger",
		"P0-01: 血量偏低 P0 提示已出现")
	ok(HM10.bestTemp() ~= nil and HM10.bestTemp().sticky == true,
		"P0-01: 危险提示为条件维持型, 不再靠 1.2s 到期顺延")
	local minA, maxA, maxN = 2, -1, 0
	local err0 = HM10.stats.errors
	local okTicks, ticksErr = pcall(function()
		for i = 1, 3000 do
			now10 = now10 + 0.05
			HM10.tick()
			if i % 10 == 0 then HD10.sample(true) end
			if i % 20 == 0 then HM10.refresh(true) end
			local a = HM10.tempAlpha()
			if a then
				if a < minA then minA = a end
				if a > maxA then maxA = a end
			end
			local n = HM10.tempCount()
			if n > maxN then maxN = n end
		end
	end)
	ok(okTicks, "P0-01: 3000 拍持续危险无 Lua 报错"
		.. (okTicks and "" or (": " .. tostring(ticksErr))))
	ok(minA >= 0.999 and maxA <= 1.001,
		string.format("P0-01: 3000 拍危险期间 alpha 稳定 1.000(实测 %.3f~%.3f, 无淡出/跳亮)", minA, maxA))
	ok(maxN == 1, "P0-01: 危险期间临时队列稳定 1 条(实际峰值 " .. tostring(maxN) .. ")")
	ok(HM10.stats.errors == err0, "P0-01: 3000 拍无模块错误")
	_G.HuaGuDuo.Engine.targetHpPct = function() return 60 end
	now10 = now10 + 0.5
	HD10.sampleNow(); HM10.refresh(true)
	ok(HD10.sceneRef.danger == false and (HM10.bestTemp() == nil or HM10.bestTemp().key ~= "danger"),
		"P0-01: 危险解除 → 稳定 P0 立即撤下(不残留)")
	_G.HuaGuDuo.Engine.targetHpPct = realHp10

	-- 10.2 P0-02 导入串: 版本字段 / 数值边界 / 尺寸边界 / 位置边界 / 白名单
	local function runImport10(str)
		local out = {}
		local rp = print
		print = function(...) out[#out + 1] = table.concat({ ... }, " ") end
		local okc, e = pcall(slashFn, "import " .. str)
		print = rp
		return okc, table.concat(out, " "), e
	end
	local scale0, x0, y0 = gdb.scale, gdb.x, gdb.y
	local okA, outA = runImport10("scale=50")
	ok(okA and gdb.scale == scale0, "P0-02: scale=50 被拒, 存档缩放不变(不再出现 5700×2500 px)")
	ok(outA:find("scale=50", 1, true) ~= nil and outA:find("已拒绝", 1, true) ~= nil,
		"P0-02: 越界缩放给出拒绝提示")
	ok(_G.HuaGuDuoPanel:GetWidth() <= 420 and _G.HuaGuDuoPanel:GetHeight() <= 220,
		string.format("P0-02: 面板尺寸仍在边界内(%.0f×%.0f ≤ 420×220)",
			_G.HuaGuDuoPanel:GetWidth(), _G.HuaGuDuoPanel:GetHeight()))
	local okB, outB = runImport10("scale=1.5")
	ok(okB and gdb.scale == 1.5, "P0-02: 合法缩放 scale=1.5 正常生效")
	ok(_G.HuaGuDuoPanel:GetWidth() <= 420 and _G.HuaGuDuoPanel:GetHeight() <= 220,
		"P0-02: scale=1.5 面板尺寸未超界")
	local okC = runImport10("scale=3.0")
	ok(okC and gdb.scale == 3.0 and _G.HuaGuDuoPanel:GetWidth() <= 420
		and _G.HuaGuDuoPanel:GetHeight() <= 220, "P0-02: 上限 scale=3.0 仍在 420×220 内")
	local okD, outD = runImport10("scale=abc showCD=maybe hudDensity=huge")
	ok(okD and gdb.scale == 3.0 and gdb.showCD ~= "maybe" and gdb.hudDensity == "minimal",
		"P0-02: 非数字/非布尔/非枚举值被拒(不写脏值进存档)")
	ok(outD:find("不是数字", 1, true) ~= nil and outD:find("只接受 true/false", 1, true) ~= nil
		and outD:find("非法取值", 1, true) ~= nil, "P0-02: 三类非法值各自给提示")
	local okE, outE = runImport10("x=99999 y=-99999")
	ok(okE and gdb.x == x0 and gdb.y == y0, "P0-02: 位置越界被拒(x/y 不被丢到屏幕外)")
	ok(outE:find("超出", 1, true) ~= nil, "P0-02: 位置越界提示区间")
	local okF = runImport10("x=120 y=-80 hudCorner=WRONG")
	ok(okF and gdb.x == 120 and gdb.y == -80 and gdb.hudCorner == "TOPLEFT",
		"P0-02: 合法位置生效, 非法角名被拒(保持原角)")
	runImport10("hudCorner=BOTTOMRIGHT")
	ok(gdb.hudCorner == "BOTTOMRIGHT", "P0-02: 合法角名 hudCorner 可导入")
	local sKeep = gdb.scale
	local okG, outG = runImport10("ver=99 scale=2.0")
	ok(okG and gdb.scale == sKeep, "P0-02: 高版本串整串拒绝(不猜着读)")
	ok(outG:find("版本不符", 1, true) ~= nil, "P0-02: 版本不符给出提示")
	local okH, outH = runImport10("foo=1 meta=x")
	ok(okH and outH:find("不在白名单", 1, true) ~= nil, "P0-02: 白名单外字段被拒并提示")
	-- 导出串: 补 ver/hudCorner/x/y, 且能原样导回
	local expLines = {}
	local rp10 = print
	print = function(...) expLines[#expLines + 1] = table.concat({ ... }, " ") end
	slashFn("export")
	print = rp10
	local exported = table.concat(expLines, "\n")
	ok(exported:find("ver=", 1, true) ~= nil, "P0-02: 导出串带版本字段 ver=")
	ok(exported:find("hudCorner=", 1, true) ~= nil and exported:find(" x=", 1, true) ~= nil
		and exported:find(" y=", 1, true) ~= nil, "P0-02: 导出串补 hudCorner/x/y")
	local payload
	for _, line in ipairs(expLines) do
		if line:find("ver=", 1, true) then payload = line:match("^花咕朵%[导出%]%s+(.+)$") end
	end
	ok(payload ~= nil, "P0-02: 导出串可解析出设置载荷")
	if payload then
		gdb.scale, gdb.x, gdb.y, gdb.hudCorner = 1.0, 0, 0, "TOPLEFT"
		runImport10(payload)
		ok(gdb.scale == 3.0 and gdb.x == 120 and gdb.y == -80 and gdb.hudCorner == "BOTTOMRIGHT",
			"P0-02: 导出串原样导入可还原缩放/位置/贴角")
	end
	-- applyDefaults 也对旧存档脏值做同样限幅(升级即修)
	local bad10 = { scale = 50, x = 99999, y = -99999 }
	ui10.applyDefaults(bad10)
	ok(bad10.scale == 3.0 and bad10.x == 4096 and bad10.y == -4096,
		"P0-02: applyDefaults 兜住旧存档超界值(scale≤3, 位置±4096)")
	gdb.scale, gdb.x, gdb.y, gdb.hudCorner = 1.0, -200, 100, "TOPLEFT"
	ui10.layoutHud()

	-- 10.3 P0-03 死宿主: 已从装载清单摘除, 唯一宿主是 HudManager
	ok(_G.HuaGuDuo.HudModules == nil, "P0-03: HudModules 未加载(不再建驱动帧/0.08s 空跑)")
	ok(type(HM10.register) == "function" and HM10.count() > 0, "P0-03: HudManager 是唯一模块宿主且已注册模块")

	-- 10.4 P0-05 脱战渐隐 300 拍: 透明期鼠标命中关闭且无报错, 光标移回即恢复
	_G.InCombatLockdown = function() return false end
	gdb.hudFade = true
	local fade10 = ui10.hudFade
	fade10.setHover(false)
	curX, curY = 9000, 9000
	local okFade, fadeErr = pcall(function()
		for _ = 1, 300 do fade10.tick(0.05) end
	end)
	ok(okFade, "P0-05: 脱战渐隐 300 拍无报错" .. (okFade and "" or (": " .. tostring(fadeErr))))
	ok(fade10.state().alpha <= 0.01 and _G.HuaGuDuoPanel:IsMouseEnabled() == false,
		"P0-05: 稳定透明时保持点击穿透")
	curX, curY = 0, 0
	fade10.tick(0.05); fade10.tick(0.25)
	ok(fade10.state().alpha >= 0.99 and _G.HuaGuDuoPanel:IsMouseEnabled() == true,
		"P0-05: 光标移回信息带 → 恢复可见与鼠标命中")
	curX, curY = 9000, 9000
	fade10.setHover(false); fade10.tick(1.0)
	_G.InCombatLockdown = function() return true end
	gdb.hudFade = true
	GetTime = realTime10
end

-- ============================================================
-- §11 全插件总览修复回归（fix/overview-5.0.0）：设置键注册表 / showPage 归位 /
--     控件覆盖守卫 / 死资产零引用
-- ============================================================
local ui11 = _G.HuaGuDuo.UI
local SET11 = ui11 and ui11.SETTINGS
ok(type(SET11) == "table" and type(SET11.keys) == "table", "11.0: 设置键注册表已导出(UI.SETTINGS.keys)")

local function readRepo(rel)
	local f = io.open(here .. "/" .. rel, "rb")
	if not f then return nil end
	local s = f:read("*a")
	f:close()
	return s
end

if SET11 and ui11 then
	-- 11.1 键集: 导出 vs 恢复默认必须同一套(含 8 个此前漏掉的键), 注册表覆盖全部活键
	local exportKeys, resetKeys, resetExtra, resetInternal = {}, {}, {}, {}
	for _, e in ipairs(SET11.keys) do
		if e.export then exportKeys[#exportKeys + 1] = e.key end
		if e.reset then
			if e.kind == "map" then resetExtra[#resetExtra + 1] = e.key
			elseif e.group == "setting" then resetKeys[#resetKeys + 1] = e.key
			--[2026-12-30 六页设置面板: 性能档是内部键(不进设置串), 但"恢复全部默认"要复位它,
			-- 所以单独记一份内部重置项, 不参与"导出键集 == 用户重置键集"这条断言]
			else resetInternal[#resetInternal + 1] = e.key end
		end
	end
	local function sameSet(a, b)
		if #a ~= #b then return false, "数量 " .. #a .. " vs " .. #b end
		local m = {}
		for _, k in ipairs(a) do m[k] = (m[k] or 0) + 1 end
		for _, k in ipairs(b) do
			if not m[k] or m[k] == 0 then return false, "键集差异: " .. tostring(k) end
			m[k] = m[k] - 1
		end
		return true
	end
	local same, why = sameSet(exportKeys, resetKeys)
	ok(same, "11.1: 导出键集 == 恢复默认键集(" .. #exportKeys .. " 项)" .. (same and "" or (": " .. tostring(why))))
	ok(#resetExtra == 1 and resetExtra[1] == "hideAutoAttack",
		"11.1: 非标量表只有 hideAutoAttack 属额外重置项(实际 " .. table.concat(resetExtra, ",") .. ")")
	ok(#resetInternal == 1 and resetInternal[1] == "perfTier",
		"11.1: 内部重置项只有性能档 perfTier(实际 " .. table.concat(resetInternal, ",") .. ")")
	local function hasKey(list, k)
		for _, v in ipairs(list) do if v == k then return true end end
		return false
	end
	local MISSED8 = { "enabled", "autoRacial", "autoTrinket", "autoPotion", "disableAOE", "hudCorner", "x", "y" }
	local missReset, missExport = {}, {}
	for _, k in ipairs(MISSED8) do
		if not hasKey(resetKeys, k) then missReset[#missReset + 1] = k end
		if not hasKey(exportKeys, k) then missExport[#missExport + 1] = k end
	end
	ok(#missReset == 0, "11.1: 此前漏掉的 8 个键全部纳入恢复默认" ..
		(#missReset == 0 and "" or ("(缺 " .. table.concat(missReset, ",") .. ")")))
	ok(#missExport == 0, "11.1: 同上 8 个键也都在导出键集里")

	-- 源码扫描: 所有 db./gdb./HuaGuoDB. 键必须在注册表里(旧键无遗漏), 反之亦然(无死键)
	--[2027-01-02 P1: 新增两个运行文件必须纳入 db 键扫描, 否则新文件里的 db. 键不受 11.1 覆盖]
	local scanFiles = { "UI/UI.lua", "UI/HudManager.lua", "UI/HudLayout.lua", "Core/Executor.lua",
		"Core/Engine.lua", "Core/Dispel.lua", "Core/HudData.lua", "Core/AuraQuery.lua",
		"Data/BurstPolicy.lua", "Data/SpecRole.lua" }
	local used, scanned = {}, 0
	for _, rel in ipairs(scanFiles) do
		local body = readRepo(rel)
		if body then
			scanned = scanned + 1
			for k in body:gmatch("[%s%(,;:{}%[%]]g?db%.([%a_][%w_]*)") do used[k] = true end
			for k in body:gmatch("HuaGuDuoDB%.([%a_][%w_]*)") do used[k] = true end
		end
	end
	local unregistered = {}
	for k in pairs(used) do
		if not SET11.fields[k] then unregistered[#unregistered + 1] = k end
	end
	table.sort(unregistered)
	ok(scanned == #scanFiles, "11.1: 源码扫描文件齐全(" .. scanned .. "/" .. #scanFiles .. ")")
	ok(#unregistered == 0, "11.1: 源码里所有 db 活键都已在注册表登记" ..
		(#unregistered == 0 and "" or ("(未登记: " .. table.concat(unregistered, ",") .. ")")))

	-- applyDefaults 与注册表默认值一致(空表跑一遍, 每个 setting 键都应等于注册表默认值)
	local fresh = {}
	ui11.applyDefaults(fresh)
	local badDefault = {}
	for _, e in ipairs(SET11.keys) do
		if e.group == "setting" and e.kind ~= "map" and e.def ~= SET11.unset and e.def ~= nil then
			if fresh[e.key] ~= e.def then
				badDefault[#badDefault + 1] = e.key .. "=" .. tostring(fresh[e.key]) .. "/期望" .. tostring(e.def)
			end
		end
	end
	ok(#badDefault == 0, "11.1: applyDefaults 缺省值与注册表默认值逐键一致" ..
		(#badDefault == 0 and "" or ("(" .. table.concat(badDefault, ";") .. ")")))

	-- 恢复默认: 先把设置键写成非默认值, 再调 UI.resetSettings, 必须全部回默认
	local gdb11 = _G.HuaGuDuoDB
	gdb11.scale, gdb11.showCD, gdb11.hudCorner, gdb11.x, gdb11.y = 2.5, false, "BOTTOMRIGHT", 123, -456
	gdb11.enabled, gdb11.autoRacial, gdb11.disableAOE = false, false, true
	local okReset = pcall(ui11.resetSettings)
	ok(okReset, "11.1: UI.resetSettings 可执行")
	local notReset = {}
	for _, e in ipairs(SET11.keys) do
		if e.reset and e.kind ~= "map" then
			local want = e.def
			if want == SET11.unset then want = nil end
			if gdb11[e.key] ~= want then
				notReset[#notReset + 1] = e.key .. "=" .. tostring(gdb11[e.key])
			end
		end
	end
	ok(#notReset == 0, "11.1: 恢复默认覆盖全部设置键(无键丢失)" ..
		(#notReset == 0 and "" or ("(未复位: " .. table.concat(notReset, ",") .. ")")))
	ok(gdb11.hideAutoAttack ~= nil and next(gdb11.hideAutoAttack) == nil, "11.1: 恢复默认清空按专精的 hideAutoAttack")

	-- 迁移: 注册表 migrate 标记驱动(决策/爆发/治疗开关表 + throttleInterval + envReport)
	local mig = { meta = { cfgVersion = 1 }, decisionFlags = { a = true }, burstFlags = { b = true },
		healFlags = { c = true }, throttleInterval = 0.1, envReport = "x" }
	local okMig = _G.HuaGuDuo.migrateConfig(mig)
	ok(okMig and next(mig.decisionFlags) == nil and next(mig.burstFlags) == nil and next(mig.healFlags) == nil
		and mig.throttleInterval == 0 and mig.envReport == nil,
		"11.1: migrateConfig 按注册表 migrate 标记重置(决策/爆发/治疗/throttle/envReport)")

	-- 11.2 showPage: 公开页 1..4 与内部帧一一对应, 只建 4 帧, 旧入口行为不变
	ok(type(ui11.pages) == "table" and #ui11.pages == 4, "11.2: 只建 4 个页帧(实际 " .. tostring(ui11.pages and #ui11.pages) .. ")")
	local identity = true
	for i = 1, 4 do if not ui11.pageMap or ui11.pageMap[i] ~= i then identity = false end end
	ok(identity, "11.2: PAGE_MAP 为恒等映射(公开页号==内部帧下标)")
	ok(type(ui11.showPageClassic) == "function" and ui11.showPage ~= ui11.showPageClassic,
		"11.2: 经典面板页签独立为 showPageClassic, 公开 showPage 改为六页调度")
	local pageOk, pageErr = pcall(function()
		for i = 1, 4 do
			ui11.showPageClassic(i)
			for k = 1, 4 do
				if (k == i) ~= ui11.pages[k]:IsShown() then
					error("showPage(" .. i .. ") 后页帧 " .. k .. " 显示态不符")
				end
			end
		end
		ui11.showPageClassic(99)
	end)
	ok(pageOk, "11.2: showPageClassic(1..4) 每次只显示对应页帧, 非法页号回落基本页" ..
		(pageOk and "" or (": " .. tostring(pageErr))))
	ok(ui11.pages[1]:IsShown(), "11.2: 非法页号(99) 回落到基本页")
	if slashFn then
		local okSlash = pcall(slashFn, "")
		ok(okSlash and _G.HuaGuDuoPanel ~= nil, "11.2: 旧入口 /hgd 仍可打开面板(落到当前页)")
	end

	-- 11.3 控件注册表与覆盖守卫
	local audit = ui11.settingsAudit()
	ok(audit ~= nil and audit.total == #SET11.keys, "11.3: 审计口总数与注册表一致")
	ok(#audit.missingCtl == 0, "11.3: 注册表登记的控件全部存在(缺 " .. tostring(#audit.missingCtl) .. " 个)")
	ok(audit.controls >= 20, "11.3: 已登记控件数 ≥20(实际 " .. tostring(audit.controls) .. ")")
	local depMap = {}
	for _, d in ipairs(audit.deps) do depMap[d.key] = d.dep end
	ok(depMap.hudSideScale == "showIcon" and depMap.hudDensity == "showIcon" and depMap.hudAutoAdapt == "showIcon",
		"11.3: 信息带三项声明依赖 showIcon")
	ok(#audit.deps == 3, "11.3: 依赖条件已登记(" .. #audit.deps .. " 条: 信息带三项)")
	local pageOf = {}
	for _, e in ipairs(SET11.keys) do if e.page and e.page > 0 then pageOf[e.key] = e.page end end
	ok(pageOf.enabled == 1 and pageOf.scale == 2 and pageOf.autoRacial == 3 and pageOf.healThreshold_shield == 4,
		"11.3: 键→页面映射覆盖四页(基本/显示/输出/治疗)")

	-- 11.4 死资产零引用: Glow 与 LibCustomGlow 不再加载、不在 TOC、不在仓库
	ok(_G.HuaGuDuo.Glow == nil, "11.4: HuaGuDuo.Glow 不再存在(零调用资产已删)")
	local tocHits, tocDead = 0, 0
	for _, tn in ipairs({ "HuaGuDuo.toc", "HuaGuDuo_Wrath.toc", "HuaGuDuo_Mists.toc",
		"HuaGuDuo_TBC.toc", "HuaGuDuo_Vanilla.toc" }) do
		local body = readRepo(tn)
		if body then
			if body:find("Glow", 1, true) or body:find("LibCustomGlow", 1, true) then tocHits = tocHits + 1 end
		else
			tocDead = tocDead + 1
		end
	end
	ok(tocDead == 0 and tocHits == 0, "11.4: 5 个 TOC 均不再登记 Glow/LibCustomGlow(命中 " .. tocHits .. " 个)")
	ok(readRepo("UI/Glow.lua") == nil and readRepo("Libs/LibCustomGlow-1.0/LibCustomGlow-1.0.lua") == nil,
		"11.4: Glow.lua 与 LibCustomGlow 文件已从仓库删除")
	ok(_G.HuaGuDuo.LibStub == nil and LibStub ~= nil, "11.4: LibStub 仍随包(APL 解码可选桥), 未被误删")

	-- 11.6 候选包哈希清单契约: <zip 名>-SHA256SUMS.txt 与 package.py --verify 的查找口径同名
	local pkgSrc = readRepo("tools/package.py") or ""
	ok(pkgSrc:find("write(name + '-SHA256SUMS.txt'", 1, true) ~= nil,
		"11.6: package.py 打包时写出 <包名>-SHA256SUMS.txt")
	ok(pkgSrc:find("stem + '-SHA256SUMS.txt'", 1, true) ~= nil,
		"11.6: package.py --verify 按同一命名规则查清单(候选包可直接校验)")
	ok(pkgSrc:find("--label candidate", 1, true) ~= nil,
		"11.6: 用法注释记录候选包 = --label candidate(同时产出 zip 与 -SHA256SUMS.txt)")
end


-- ============================================================
-- §12 五页设置面板（feat/settings-6page，语音页已下线）：导航/搜索/置顶/分区重置/映射
-- ============================================================
local S12 = _G.HuaGuDuo and _G.HuaGuDuo.Settings6
ok(type(S12) == "table", "12.0: HuaGuDuo.Settings6 已导出")
if S12 and SET11 and ui11 then
	local gdb12 = _G.HuaGuDuoDB

	-- 12.1 五页可切换/构建
	S12.open(1)
	local st12 = S12.state()
	ok(st12.shown == true and st12.pages == 5, "12.1: 面板可打开且声明 5 页(语音页已移除)")
	--[F1: 首开(还没访问 2~5 页)就必须有全量索引; 旧实现只在页面构建时 append,
	-- 首开 searchTotal=5, 搜 hud/治疗 全 0 命中]
	ok(st12.searchTotal >= 50, "12.1a: 首开即建全量搜索索引(实际 " .. st12.searchTotal .. ", 期望 ≥50)")
	ok(st12.searchDup == 0, "12.1a: 首开索引无重复项(实际重复 " .. tostring(st12.searchDup) .. ")")
	local firstCounts = st12.searchCounts
	local firstMin = true
	for i = 1, 5 do if (firstCounts[i] or 0) < 3 then firstMin = false end end
	ok(firstMin, "12.1a: 首开每页可搜索项均 ≥3(不依赖访问过页面)")
	--[F2: 页名 + 常用同义词(中文/拼音/英文)都要能跳]
	local function hitsPage12(q, page)
		for _, e in ipairs(S12.search(q)) do if e.page == page then return true end end
		return false
	end
	local syn12 = {
		{ "hud", 3 },
		{ "键位", 2 }, { "jianwei", 2 }, { "keybind", 2 },
		{ "治疗", 4 }, { "zhiliao", 4 }, { "heal", 4 },
		{ "驱散", 4 }, { "qusan", 4 }, { "dispel", 4 },
		{ "高级", 5 }, { "gaoji", 5 }, { "advanced", 5 },
	}
	local synOk, synBad = true, nil
	for _, it in ipairs(syn12) do
		if not hitsPage12(it[1], it[2]) then synOk = false synBad = it[1] end
	end
	ok(synOk, "12.1a: 页名/同义词可命中(中文/拼音/英文)" .. (synBad and ("，缺 " .. synBad) or ""))
	ok(S12.state().searchDup == 0, "12.1a: 静态索引与行索引同 id 只更新不重复")
	for n = 1, 5 do
		S12.open(n)
		local s2 = S12.state()
		ok(s2.page == n and s2.built[n] == true, "12.1: 第 " .. n .. " 页可切换并构建")
	end
	ok(S12.state().searchTotal >= 40, "12.1: 可搜索行/操作 ≥40(实际 " .. S12.state().searchTotal .. ")")
	local counts12 = S12.state().searchCounts
	local minPage = true
	for i = 1, 5 do if (counts12[i] or 0) < 3 then minPage = false end end
	ok(minPage, "12.1: 每页至少 3 个可搜索项/操作")
	--[F3: 六页共用一根滚动条; 旧实现只给 pageBars[1] 登记, 2~6 页范围恒 0.
	-- 这里把视口压到 100 强制每页都可滚动, 再逐页核对 range == 内容高 - 视口高]
	local bar12 = _G.HuaGuDuoSettings6Bar
	local sf12 = _G.HuaGuDuoSettings6Scroll
	local oldVH = sf12 and sf12:GetHeight() or 0
	if sf12 then sf12:SetHeight(100) end
	local rangeOk, rangeBad, tallPages = true, nil, 0
	for n = 1, 5 do
		S12.open(n)
		local _, mx = bar12:GetMinMaxValues()
		local child = sf12:GetScrollChild()
		local want = math.max(0, (child and child:GetHeight() or 0) - (sf12:GetHeight() or 0))
		if want > 0 then tallPages = tallPages + 1 end
		if math.abs((mx or 0) - want) > 0.01 then rangeOk = false rangeBad = n end
	end
	if sf12 then sf12:SetHeight(oldVH) end
	ok(rangeOk and tallPages == 5,
		"12.1b: 每页切换重算滚动范围(可滚动页 " .. tallPages .. "/5"
			.. (rangeBad and ("，第 " .. rangeBad .. " 页不符") or "") .. ")")
	S12.open(1)

	-- 12.2 旧 showPage(1..4) → 新页 {1,3,2,5}，不错位
	local MAP12 = { 1, 3, 2, 4 }
	local mapOk = true
	for old = 1, 4 do
		ui11.showPage(old)
		if S12.state().page ~= MAP12[old] then mapOk = false end
	end
	ok(mapOk, "12.2: showPage(1..4) 映射到新页 {1,3,2,4}(不错位)")
	ui11.showPage(2)
	ok(S12.state().page ~= 2, "12.2 负向: 旧页2 不再落到新页2(显示页已归 HUD 页)")
	ui11.showPage(5)
	ok(S12.state().page == 5, "12.2: showPage(5) 直达高级与诊断页")
	local classicOk = pcall(function() ui11.showPageClassic(2) end)
	ok(classicOk and ui11.pages[2]:IsShown(), "12.2: 经典面板页签仍按 1..4 独立工作")

	-- 12.3 搜索：中文/英文/拼音首字母 + 跳转高亮
	local function hasKey12(list, key)
		for _, e in ipairs(list) do if e.key == key then return true end end
		return false
	end
	ok(hasKey12(S12.search("qiyong"), "enabled"), "12.3: 拼音首字母 qiyong 命中启用")
	ok(hasKey12(S12.search("启用"), "enabled"), "12.3: 中文搜索命中启用")
	ok(#S12.search("hud") > 0, "12.3: 英文/缩写 hud 命中 HUD 项")
	S12.search("yincang")
	S12.jump(3, "hideHud")
	ok(S12.state().page == 3 and S12.state().highlight == "hideHud", "12.3: 搜索结果跳转到所属页并高亮目标行")

	-- 12.4 置顶：默认 8 项（语音开关/试听已移除）/ 增删改 / 空状态引导
	S12.resetPage(1)
	ok(S12.state().pins == 8, "12.4: 默认置顶 8 项")
	ok(S12.addPin("key", "scale") == true and S12.state().pins == 9, "12.4: 可添加置顶")
	ok(S12.addPin("key", "scale") == false and S12.state().pins == 9, "12.4: 重复添加被拒")
	S12.movePin("key", "scale", -1)
	local pinList12 = S12.pins()
	ok(pinList12[#pinList12 - 1] and pinList12[#pinList12 - 1].id == "scale", "12.4: 置顶可重排(上移一位)")
	ok(S12.removePin("key", "scale") and S12.state().pins == 8, "12.4: 可移除置顶")
	for _, p in ipairs(S12.pins()) do S12.removePin(p.kind, p.id) end
	ok(S12.state().pins == 0, "12.4: 置顶可清空(空状态有引导文案)")
	S12.resetPage(1)
	ok(S12.state().pins == 8, "12.4: 重置常用页恢复默认置顶")

	-- 12.5 分区重置：按注册表 spage 逐键执行，不误伤其它页
	local seed = { scale = 2.0, showCD = false, hudAlpha = 0.5,
		healThreshold_flash = 33, autoRacial = false, perfTier = "economy", throttleInterval = 0.06 }
	for k, v in pairs(seed) do gdb12[k] = v end
	local function pageKeys12(n)
		local out = {}
		for _, e in ipairs(SET11.keys) do
			if e.spage == n and e.reset ~= false then out[#out + 1] = e.key end
		end
		table.sort(out)
		return out
	end
	local done12 = S12.resetPage(3)
	table.sort(done12)
	local want12 = pageKeys12(3)
	local sameKeys12 = (#done12 == #want12)
	if sameKeys12 then
		for i = 1, #want12 do if done12[i] ~= want12[i] then sameKeys12 = false end end
	end
	ok(sameKeys12, string.format("12.5: 分区重置按注册表 spage=3 逐键执行(实际 %d / 期望 %d)", #done12, #want12))
	ok(gdb12.healThreshold_flash == 33 and gdb12.autoRacial == false,
		"12.5 负向: 重置 HUD 页不误伤治疗/循环页")
	ok(gdb12.scale == 1 and gdb12.showCD == true and gdb12.hudAlpha == 1, "12.5: HUD 页键已恢复默认并即时生效")

	-- 12.6 全量重置（UI 按钮有二次确认；这里直测重置体）
	gdb12.healThreshold_flash, gdb12.scale, gdb12.dispelEnabled = 33, 2.5, true
	local allDone12 = S12.resetAll()
	ok(#allDone12 > 20, "12.6: 全量恢复默认覆盖设置键(实际 " .. #allDone12 .. " 项)")
	ok(gdb12.healThreshold_flash == 50 and gdb12.scale == 1 and gdb12.dispelEnabled == false, "12.6: 全量恢复默认即时生效")
	ok(S12.state().pins == 8, "12.6: 全量恢复默认同时恢复默认置顶")
	ok(gdb12.perfTier == "full" and gdb12.throttleInterval == 0,
		"12.6: 性能档与求值节流同步恢复默认(默认每帧, 与旧版一致)")
	S12.set("perfTier", "economy")
	ok(gdb12.throttleInterval == 0.06, "12.6: 性能档=省电 → 60ms 求值节流")
	S12.set("perfTier", "full")
	ok(gdb12.throttleInterval == 0, "12.6: 性能档=流畅 → 每帧求值")
	S12.set("hudAlpha", 0.5)
	ok(_G.HuaGuDuo.UI.hudFade.state().userAlpha == 0.5, "12.6: HUD 透明度即时生效(渐隐仍按 0/1 目标)")
	S12.set("hudAlpha", 1.0)
	-- 12.6b 战斗中隐藏（默认关；开启后进战隐藏、脱战恢复）
	local hm12 = _G.HuaGuDuo.HudManager
	gdb12.hideInCombat = true
	_G.InCombatLockdown = function() return true end
	_G.HuaGuDuo.UI.applyHudVisibility()
	ok(hm12 and hm12.hudShown() == false, "12.6b: 战斗中隐藏开关进战生效")
	_G.InCombatLockdown = function() return false end
	_G.HuaGuDuo.UI.applyHudVisibility()
	ok(hm12 and hm12.hudShown() == true, "12.6b: 脱战恢复显示")
	gdb12.hideInCombat = false
	_G.HuaGuDuo.UI.applyHudVisibility()

	-- 12.7b 用户可见帮助的页数必须与五页面板一致（P3：/hgd help 曾写「六页」）
	do
		local realPrint = print
		local buf, has5, has6 = {}, false, false
		print = function(msg)
			msg = tostring(msg or "")
			buf[#buf + 1] = msg
			if msg:find("五页", 1, true) then has5 = true end
			if msg:find("六页", 1, true) then has6 = true end
		end
		local okHelp, errHelp = pcall(slashFn, "help")
		print = realPrint
		ok(okHelp and has5 and not has6, "12.7b: /hgd help 页数为五页且无「六页」残句"
			.. (has6 and "; 仍出现「六页」" or "") .. (has5 and "" or "; 未见「五页」")
			.. (okHelp and "" or ("; 报错: " .. tostring(errHelp))))
	end

	-- 12.7 语音已移除：注册表/存档/搜索全部不再加载或命中
	local goneK = {}
	for _, e in ipairs(SET11.keys) do goneK[e.key] = true end
	ok(not goneK.ttsEnabled and not goneK.ttsVoice and not goneK.ttsVolume and not goneK.ttsScope,
		"12.7: 注册表不再登记朗读四键")
	ok(S12.pageOf("ttsEnabled") == 0 and S12.pageOf("ttsVoice") == 0,
		"12.7: 已删键没有页号(不会跳到已删页)")
	local ghostHit = {}
	for _, q in ipairs({ "语音", "yuyin", "voice", "tts", "朗读", "音色", "试听" }) do
		local hits = S12.search(q)
		for _, e in ipairs(hits) do
			if e.page == nil or e.page < 1 or e.page > 5 then ghostHit[#ghostHit + 1] = q end
		end
		if #hits > 0 then ghostHit[#ghostHit + 1] = q .. "(" .. #hits .. ")" end
	end
	ok(#ghostHit == 0, "12.7 负向: 语音/朗读关键词零命中(不跳已删页)"
		.. (#ghostHit > 0 and ("；残留: " .. table.concat(ghostHit, ",")) or ""))
	ok(_G.HuaGuDuo.Voice == nil and _G.HuaGuDuo.VoiceIndex == nil, "12.7: 运行期不再加载语音模块/音频索引")
	for n = 1, 5 do S12.open(n) end
	-- 12.8 经典入口 / 默认新面板
	ok(S12.state().classicEntry == true and type(ui11.showPageClassic) == "function", "12.8: 经典设置入口保留")
	if slashFn then
		slashFn("")
		ok(_G.HuaGuDuoSettings6 ~= nil and _G.HuaGuDuoSettings6:IsShown(), "12.8: /hgd 默认打开六页面板")
		slashFn("classic")
		ok(_G.HuaGuDuoConfig ~= nil and _G.HuaGuDuoConfig:IsShown(), "12.8: /hgd classic 打开经典面板(保留一版)")
		S12.close()
	end

	-- 12.9 注册表 spage 覆盖 + 旧键未改
	local spageN = 0
	for _, e in ipairs(SET11.keys) do if e.spage then spageN = spageN + 1 end end
	ok(spageN >= 36, "12.9: 注册表 spage 标注 " .. spageN .. " 个键(分区重置唯一清单)")
	ok(gdb12.enabled ~= nil and SET11.fields and SET11.fields.ui == "map"
		and SET11.fields.hudAlpha == "num" and SET11.fields.perfTier == "enum",
		"12.9: 新增键只加不改(ui/hudAlpha/perfTier 已登记)")
	for _, oldKey in ipairs({ "enabled", "keybind", "scale", "dispelEnabled", "hudCorner", "x", "y" }) do
		ok(SET11.fields[oldKey] ~= nil, "12.9: 旧键仍在注册表 " .. oldKey)
	end

	-- 12.10 F4: 全量重置必须覆盖面板可见键(targetMode/5 阈值/debug/直投)
	gdb12.targetMode, gdb12.useDirectDispatch = "single", false
	gdb12.healThreshold_tank, gdb12.healThreshold_shield, gdb12.healThreshold_flash = 1, 2, 3
	gdb12.healThreshold_pom, gdb12.healThreshold_penance = 4, 5
	gdb12.debugPower, gdb12.debugMT = true, true
	local all410 = S12.resetAll()
	ok(gdb12.targetMode == "smart" and gdb12.useDirectDispatch == true
		and gdb12.healThreshold_tank == 40000 and gdb12.healThreshold_shield == 85
		and gdb12.healThreshold_flash == 50 and gdb12.healThreshold_pom == 50
		and gdb12.healThreshold_penance == 50
		and gdb12.debugPower ~= true and gdb12.debugMT ~= true,
		"12.10: 全量重置覆盖 9 个可见键(逐键清单 " .. #all410 .. " 项)")

	-- 12.11 F5: 经典重置后 perfTier 与 throttleInterval 同步; 旧档 0.1 归一
	gdb12.perfTier, gdb12.throttleInterval = "full", 0.06
	ui11.resetSettings()
	ok(gdb12.perfTier == "full" and gdb12.throttleInterval == 0,
		"12.11: 经典重置 perfTier=full 时 throttleInterval 同步回 0")
	gdb12.perfTier, gdb12.throttleInterval = nil, 0.1
	ok(ui11.normalizePerf(gdb12) == "full" and gdb12.throttleInterval == 0,
		"12.11: 旧档 throttleInterval=0.1 归一为 full/0")
	gdb12.perfTier, gdb12.throttleInterval = nil, 0.06
	ok(ui11.normalizePerf(gdb12) == "economy" and gdb12.throttleInterval == 0.06,
		"12.11: 旧档 throttleInterval=0.06 识别为 economy")
	S12.set("perfTier", "full")

	-- 12.12 F6: 重建销毁旧页帧(SetParent(nil)), 不是只 Hide
	S12.open(2)
	local sf612 = _G.HuaGuDuoSettings6Scroll
	local oldPg12 = sf612:GetScrollChild()
	local destroyed12 = S12.state().destroyed
	S12.rebuild(2)
	local newPg12 = sf612:GetScrollChild()
	ok(oldPg12 and newPg12 and oldPg12 ~= newPg12 and oldPg12:GetParent() == nil
		and S12.state().destroyed == destroyed12 + 1,
		"12.12: 重建销毁旧页帧并计数(旧帧已断父子)")

	-- 12.15 P3-03: 两个面板重置范围口径可见且差异明确(不改经典行为)
	--[2027-01-02 P1: 新增 hudRoleLayout(group=setting, spage=3) 后计数 +1(36→37 / 27→28);
	-- 2027-01-02 P3: 新增 hudModules/hudProfile 两个 map(spage=3, 无 reset) → 新面板范围 +2(37→39),
	-- 经典面板不变(28); 两者只在新面板"恢复全部默认"里清空, 因此也算进"两个面板的差异"清单]
	local scope12 = S12.resetScope()
	ok(scope12.count == 39 and scope12.classicCount == 28 and scope12.pins == true,
		string.format("12.15: 重置范围 新面板 %d 键+置顶 / 经典 %d 键",
			scope12.count, scope12.classicCount))
	local cset12 = {}
	for _, e in ipairs(SET11.keys) do if e.reset then cset12[e.key] = true end end
	local diff12 = {}
	for _, k in ipairs(scope12.keys) do if not cset12[k] then diff12[#diff12 + 1] = k end end
	table.sort(diff12)
	local wantDiff12 = { "debugMT", "debugPower", "healThreshold_flash", "healThreshold_penance",
		"healThreshold_pom", "healThreshold_shield", "healThreshold_tank", "targetMode", "useDirectDispatch",
		"hudModules", "hudProfile" }
	table.sort(wantDiff12)
	local diffSame12 = (#diff12 == #wantDiff12)
	if diffSame12 then
		for i = 1, #wantDiff12 do if diff12[i] ~= wantDiff12[i] then diffSame12 = false end end
	end
	ok(diffSame12, "12.15: 差异恰为 11 个键(9 个可见键 + 2 个配置档 map)")
	ok(S12.state().pins == 8, "12.15: 重置范围文案不影响置顶默认值")
	--[12.15b: 四处口径说明缺任意一处都必须失败(源码级扫描, 删除说明即报警)]
	local scopeSites = {
		{ id = "高级页信息行", file = "UI/Settings6.lua", needle = 'addInfo(5, g.body, cy, "恢复范围"' },
		{ id = "按钮 tooltip", file = "UI/Settings6.lua", needle = "二次确认后重置全部可见设置" },
		{ id = "二次确认框", file = "UI/Settings6.lua", needle = "经典面板的“恢复默认设置”只重置" },
		{ id = "经典 tooltip", file = "UI/UI.lua", needle = "两个面板口径不同" },
	}
	local missingSites = {}
	for _, site in ipairs(scopeSites) do
		local fh = io.open(here .. "/" .. site.file, "r")
		local body = fh and (fh:read("*a") or "") or ""
		if fh then fh:close() end
		if not body:find(site.needle, 1, true) then
			missingSites[#missingSites + 1] = site.id .. "(" .. site.file .. ")"
		end
	end
	ok(#missingSites == 0, "12.15: 四处重置口径说明齐全(信息行/按钮/确认框/经典 tooltip)"
		.. (#missingSites > 0 and ("；缺: " .. table.concat(missingSites, ", ")) or ""))

	-- 12.16 P3-02: UI/UI.lua 保持仓库基准 CRLF(.gitattributes: * -text, 不做转换)
	do
		local fh = io.open(here .. "/UI/UI.lua", "rb")
		local body = fh and fh:read("*a") or ""
		if fh then fh:close() end
		local crlf, lf = 0, 0
		for _ in body:gmatch("\r\n") do crlf = crlf + 1 end
		for _ in body:gmatch("\n") do lf = lf + 1 end
		ok(crlf > 6000 and crlf == lf,
			string.format("12.16: UI/UI.lua 维持 CRLF(%d 行, 裸 LF %d)", crlf, lf - crlf))
	end

	-- 12.17 feat/ui-vehicle A: 设置面板 page→group→control 折叠分级
	--   要求: 5 页不变; 默认每页只展开 1 组、高级/诊断页 0 组; 折叠不丢控件;
	--         搜索命中自动展开所在页+组并高亮; 全部展开/收起可用但不是默认态; 重置/导出口径不变.
	do
		local ui17 = _G.HuaGuDuo.UI
		ui17.showPage(1)
		local st17a = S12.state()
		ok(st17a.pages == 5, "12.17a: 仍是 5 页（分级只在页内收拢，不新开页）")

		-- 默认折叠口径: 每页 1 组(1..4 页), 高级与诊断页(5) 全折叠
		local defOpen, defTotal, defBad = {}, {}, {}
		for p = 1, 5 do
			local g = S12.groups(p)
			defOpen[p], defTotal[p] = g.open, g.total
			if g.total < 2 then defBad[#defBad + 1] = "第" .. p .. "页只有 " .. g.total .. " 组" end
			local want = (p == 5) and 0 or 1
			if g.open ~= want then
				defBad[#defBad + 1] = string.format("第%d页默认展开 %d 组(应 %d)", p, g.open, want)
			end
		end
		ok(#defBad == 0, "12.17b: 默认只展开每页最高频 1 组、高级页全折叠"
			.. (#defBad > 0 and ("；" .. table.concat(defBad, "，")) or ""))

		-- 负向对照: 同一断言必须能抓住"默认全展开"
		local allExpanded = true
		for p = 1, 5 do
			if defOpen[p] ~= defTotal[p] then allExpanded = false end
		end
		ok(not allExpanded, "12.17c 负向对照: 『默认全展开』在现状态下不成立"
			.. "（否则 12.17b 的断言就是恒真装饰）")

		-- 控件总数不丢: 全折叠 vs 全展开 行数一致(折叠只是 Hide, 不销毁)
		ui17.showPage(2)
		S12.collapseAll(2)
		local rowsCollapsed = S12.state().rows
		S12.expandAll(2)
		local rowsExpanded = S12.state().rows
		ok(rowsCollapsed == rowsExpanded and rowsCollapsed > 0,
			string.format("12.17d: 折叠不丢控件（全折叠 %d 行 / 全展开 %d 行）",
				rowsCollapsed, rowsExpanded))

		-- 全部展开/收起 生效, 且不是默认态
		local gAfterExpand = S12.groups(2)
		ok(gAfterExpand.open == gAfterExpand.total and gAfterExpand.total > 1,
			"12.17e: 『全部展开』把本页所有组展开")
		S12.collapseAll(2)
		local gAfterCollapse = S12.groups(2)
		ok(gAfterCollapse.open == 0, "12.17f: 『全部收起』把本页所有组折叠")
		S12.resetGroups(2)
		local gAfterReset = S12.groups(2)
		ok(gAfterReset.open == 1, "12.17g: 清掉手动展开态后回到默认(本页 1 组)")

		-- 搜索命中: 自动展开所在页+组并高亮(挑一个默认折叠组里的键)
		local target17, targetGid17 = "perfTier", "perf"
		ok(S12.groupOpen(5, targetGid17) == false, "12.17h: 高级页『性能』组默认是折叠的")
		S12.setGroup(5, targetGid17, false)
		S12.jump(5, target17, targetGid17)
		local st17b = S12.state()
		ok(st17b.page == 5 and st17b.highlight == target17, "12.17i: 搜索/置顶跳转命中后高亮目标行")
		ok(S12.groupOpen(5, targetGid17) == true, "12.17j: 命中时自动展开所在组（不会『命中却看不见』）")

		-- 折叠头摘要: 组名 + 一行摘要(开启项数或关键值)
		local sum17 = S12.groupSummaryText(5, "perf")
		ok(type(sum17) == "string" and #sum17 > 0
			and (sum17:find("已开启") ~= nil or sum17:find("%d") ~= nil),
			"12.17k: 折叠头有一行摘要（" .. tostring(sum17) .. "）")

		-- 旧控件/旧键/旧口径照旧
		local se17 = SET11.keys
		local has17 = {}
		for _, e in ipairs(se17) do has17[e.key] = true end
		ok(has17.vehicleMode == true, "12.17l: 新增 vehicleMode 已进注册表(参与导出/恢复默认)")
		ok(S12.pageOf("vehicleMode") == 2, "12.17m: vehicleMode 落在「循环与推荐」页")
		ok(ui17.CONFIG_VERSION == 30, "12.17n: CONFIG_VERSION 未变（仍为 30，分级只加 UI 偏好键）")
		-- 导出/导入不受分级影响: 仍是一串可回灌的设置串, 且含新键
		local s17 = ui17.settingsExportString and ui17.settingsExportString() or ""
		ok(type(s17) == "string" and s17:sub(1, 4) == "ver=" and s17:find("vehicleMode=", 1, true) ~= nil,
			"12.17o: 设置串导出格式不变且含 vehicleMode（" .. #s17 .. " 字节）")
		S12.resetGroups(nil)
		ui17.showPage(1)
	end


	--   要求: 两套面板都按 Compat.Flavor 置灰并写明"本端不适用"原因;
	--         支持端的默认值与行为不变(只改呈现, 不写存档)。
	-- ============================================================
	local flavor13 = (_G.HuaGuDuo.Compat or {}).Flavor
	local want13 = {
		VANILLA = { dispelEnabled = true, autoRacial = true, autoPotion = true },
		TBC     = { autoRacial = true, autoPotion = true },
		MOP     = { autoRacial = true, autoPotion = true },
		TITAN   = {},
	}
	local wantK13 = want13[flavor13] or {}
	local gotK13 = {}
	for _, k in ipairs((SET11.unsupportedKeys and SET11.unsupportedKeys()) or {}) do gotK13[k] = true end
	local gateOk13, gateBad13 = true, nil
	for k in pairs(wantK13) do if not gotK13[k] then gateOk13 = false gateBad13 = k end end
	for k in pairs(gotK13) do if not wantK13[k] then gateOk13 = false gateBad13 = k end end
	ok(gateOk13, "13.1: " .. tostring(flavor13) .. " 的「本端不适用」键集正确"
		.. (gateBad13 and ("（不符: " .. gateBad13 .. "）") or ""))

	-- 13.2/13.3 经典面板: 真控件被 Disable, 标签写明原因; 支持端反向断言不被误置灰
	local classicCtl13 = {
		dispelEnabled = { ctl = "dispelCb", page = 4 },
		autoRacial = { ctl = "autoRacialCb", page = 2 },
		autoPotion = { ctl = "autoPotionCb", page = 2 },
	}
	local badDis13, badTip13 = {}, {}
	for k, spec in pairs(classicCtl13) do
		local c = ui11.ctl and ui11.ctl[spec.ctl]
		local disabled = (c and c.IsEnabled and c:IsEnabled() == false) and true or false
		local txt = (c and c._hgdLabel and c._hgdLabel:GetText()) or ""
		local marked = txt:find("本端不适用", 1, true) ~= nil
		if wantK13[k] then
			if not disabled then badDis13[#badDis13 + 1] = k end
			if not marked then badTip13[#badTip13 + 1] = k end
		else
			if disabled then badDis13[#badDis13 + 1] = k .. "(支持端被误置灰)" end
			if marked then badTip13[#badTip13 + 1] = k .. "(支持端被误标)" end
		end
	end
	ok(#badDis13 == 0, "13.2: 经典面板置灰状态符合本端"
		.. (#badDis13 > 0 and ("；不符: " .. table.concat(badDis13, ",")) or ""))
	ok(#badTip13 == 0, "13.3: 经典面板标签写明「本端不适用：原因」"
		.. (#badTip13 > 0 and ("；缺: " .. table.concat(badTip13, ",")) or ""))

	-- 13.4 五页面板: 对应行同样带原因(逐页打开, 行随页面构建/销毁)
	local badS6 = {}
	for k, spec in pairs(classicCtl13) do
		S12.open(spec.page)
		local info = S12.rowInfo and S12.rowInfo(k) or nil
		local txt = (info and info.label and info.label:GetText()) or ""
		local marked = txt:find("本端不适用", 1, true) ~= nil
		local wantMark = wantK13[k] and true or false
		if marked ~= wantMark then badS6[#badS6 + 1] = k end
	end
	S12.open(1)
	ok(#badS6 == 0, "13.4: 五页面板行文案与门控一致(不支持端有原因/支持端保持原样)"
		.. (#badS6 > 0 and ("；不符: " .. table.concat(badS6, ",")) or ""))

	-- 13.5 支持端默认值未被改动(只读注册表 def, 不读存档)
	local defOk13 = true
	for _, e in ipairs(SET11.keys) do
		if e.key == "autoRacial" and e.def ~= true then defOk13 = false end
		if e.key == "autoPotion" and e.def ~= true then defOk13 = false end
		if e.key == "dispelEnabled" and e.def ~= false then defOk13 = false end
	end
	ok(defOk13, "13.5: 三项默认值未改(autoRacial/autoPotion 默认开, dispelEnabled 默认关)")

	-- 13.6 A06: 兼容矩阵的读数必须"文档值 == 仓库实测值"(单一事实源)。
	--   不再写死文档里的数字来"证明没改": 这里现算 TOC 行数 / 包体文件数 / 逐拍证据,
	--   再要求文档与实测相等; 文档写错(如 133 写成 134、diff 方向写反)直接 FAIL。
	--   包内无 docs/ 时显式跳过(与 12.14 同口径)。
	do
		local fh13 = io.open(here .. "/docs/release/compatibility-matrix.md", "r")
		if not fh13 then
			ok(true, "13.6: 兼容矩阵读数断言(包内无 docs, 跳过)")
		else
			local body13 = fh13:read("*a") or ""
			fh13:close()
			fh13 = nil
			-- (1) 现算: 各 TOC 的 .lua 行数 / 唯一 .lua 数 / Media 贴图数
			local tocs13 = { "HuaGuDuo_Vanilla.toc", "HuaGuDuo_TBC.toc", "HuaGuDuo_Wrath.toc",
				"HuaGuDuo_Mists.toc", "HuaGuDuo.toc" }
			local cnt13, seen13, uniq13, tga13 = {}, {}, 0, 0
			local readOk13 = true
			for _, rel in ipairs(tocs13) do
				local f = io.open(here .. "/" .. rel, "r")
				if not f then readOk13 = false break end
				local n = 0
				for line in f:lines() do
					line = line:gsub("\r$", "")
					if line ~= "" and line:sub(1, 1) ~= "#" then
						local low = line:lower()
						if low:match("%.lua$") then
							n = n + 1
							if not seen13[low] then seen13[low] = true uniq13 = uniq13 + 1 end
						end
					end
				end
				f:close()
				cnt13[rel] = n
			end
			-- Media 贴图不在 TOC 里登记(运行期按路径加载), 只能数目录
			if io.popen then
				local ph = io.popen('ls "' .. here .. '/Media" 2>/dev/null')
				if ph then
					for name in ph:lines() do
						if name:lower():match("%.tga$") then tga13 = tga13 + 1 end
					end
					ph:close()
				end
			end
			ok(readOk13 and uniq13 > 0 and tga13 > 0, "13.6: 能现算 TOC/素材读数(唯一 .lua "
				.. uniq13 .. " / Media 贴图 " .. tga13 .. ")")
			local row13 = string.format("%d | %d | %d | %d | %d",
				cnt13["HuaGuDuo_Vanilla.toc"] or -1, cnt13["HuaGuDuo_TBC.toc"] or -1,
				cnt13["HuaGuDuo_Wrath.toc"] or -1, cnt13["HuaGuDuo_Mists.toc"] or -1,
				cnt13["HuaGuDuo.toc"] or -1)
			-- (2) 两处锚点行(§5 的 "TOC 内 .lua" 行 / §6.1 的 "本轮实测(remove-voice)" 行)
			--     必须逐字等于现算值; 锚点行写错(如把 131 写成 134)必 FAIL
			local sec5ok, sec61ok, rowLines13 = false, false, 0
			local badRows13 = {}
			for line in body13:gmatch("[^\n]+") do
				if line:find("TOC 内 .lua", 1, true)
					and line:find("| " .. row13 .. " |", 1, true) then sec5ok = true end
				if line:find("本轮实测", 1, true) and line:find("remove-voice", 1, true) then
					rowLines13 = rowLines13 + 1
					if line:find("| " .. row13 .. " |", 1, true) then sec61ok = true
					else badRows13[#badRows13 + 1] = line:sub(1, 48) end
				end
			end
			ok(sec5ok and sec61ok and rowLines13 == 1 and #badRows13 == 0,
				"13.6a: 矩阵「本轮实测」行 == 现算 TOC 行数(" .. row13 .. ")"
				.. (sec5ok and "" or "; §5 TOC 内 .lua 行不符")
				.. (sec61ok and "" or "; §6.1 本轮实测行不符")
				.. (#badRows13 > 0 and ("; 冲突行: " .. table.concat(badRows13, " / ")) or ""))
			-- (3) §1 表逐 flavor 的最后一列同样要等于现算值
			local head13 = { "| Vanilla 经典旧世", "| TBC 燃烧远征", "| Wrath 巫妖王 / 泰坦",
				"| Mists 熊猫人", "| （兜底）" }
			local bad13 = {}
			for i, pre in ipairs(head13) do
				local got
				for line in body13:gmatch("[^\n]+") do
					if line:sub(1, #pre) == pre then
						for num in line:gmatch("(%d+)") do got = tonumber(num) end
					end
				end
				local want = cnt13[tocs13[i]]
				if got ~= want then
					bad13[#bad13 + 1] = pre:sub(3) .. "(" .. tostring(got) .. "≠" .. tostring(want) .. ")"
				end
			end
			ok(#bad13 == 0, "13.6b: §1 表各 flavor 的 .lua 列 == 现算值"
				.. (#bad13 > 0 and ("; 不符: " .. table.concat(bad13, ",")) or ""))
			-- (4) 包体文件数 = 唯一 .lua + Media 贴图 + 5 TOC + 2 合规物
			local pkg13 = uniq13 + tga13 + 5 + 2
			ok(body13:find("**" .. pkg13 .. " 文件**", 1, true) ~= nil,
				"13.6c: 包体文件数 == 现算值(" .. pkg13 .. " = " .. uniq13 .. " lua + "
				.. tga13 .. " tga + 5 TOC + 2 合规物)")
			-- (5) Vanilla 逐拍: diff 行数与技能 ID 方向必须等于证据文件现算值
			local fe13 = io.open(here
				.. "/docs/qa/integration-5.0.0-fixes/evidence-rerun/vanilla-frost-11beats.diff", "r")
			if not fe13 then
				ok(true, "13.6d: 逐拍证据缺失(包内无 docs), 跳过")
			else
				local curIds, baseIds, nCur, nBase = {}, {}, 0, 0
				for line in fe13:lines() do
					line = line:gsub("\r$", "")
					local side, _tick, id = line:match("^([<>])%s+@TICK MAGE:FROST (%d+) (%d+)$")
					if side then
						if side == "<" then nCur = nCur + 1 curIds[id] = true
						else nBase = nBase + 1 baseIds[id] = true end
					end
				end
				fe13:close()
				local function oneId13(t)
					local only, c = nil, 0
					for k in pairs(t) do only = k c = c + 1 end
					return c == 1 and only or nil
				end
				local idCur13, idBase13 = oneId13(curIds), oneId13(baseIds)
				local diffN13 = 2 + nCur + nBase
				ok(idCur13 and idBase13 and body13:find("diff=" .. diffN13, 1, true) ~= nil,
					"13.6d: 矩阵 diff 行数 == 证据现算(" .. diffN13 .. " = 2 + " .. nCur
					.. " + " .. nBase .. ")")
				ok(idCur13 ~= nil and idBase13 ~= nil
					and body13:find("当前 = `" .. tostring(idCur13) .. "`", 1, true) ~= nil
					and body13:find("基线（M3）= `" .. tostring(idBase13) .. "`", 1, true) ~= nil,
					"13.6e: 逐拍方向正确(当前=" .. tostring(idCur13) .. " / 基线="
					.. tostring(idBase13) .. "; 证据 `<`=当前, `>`=基线)")
				ok(body13:find("`<` 侧=**当前**", 1, true) ~= nil
					and body13:find("`>` 侧=**基线**", 1, true) ~= nil,
					"13.6f: 矩阵写明证据 diff 的方向(`<`=当前, `>`=基线)")
			end
			-- (6) 已知旧错值不得残留
			local stale13 = {}
			--[2027-01-02 P1: 原清单里的 "43 | 50 | 53 | 57" 在新增 SpecRole/HudLayout 后已是**正确值**,
			-- 不能再当"旧稿错值"守卫(会与 §1/§5/§6.1 的现算对拍自相矛盾), 故移除该条;
			-- 历史快照行(集成基线 ac9e7a6 的 41/48/51/55/132)属档案, 不属于错值, 保持不动]
			for _, it in ipairs({ "| 56 | 134 |", "363 / 0", "366 / 0",
				"基线推荐 `10181`" }) do
				if body13:find(it, 1, true) then stale13[#stale13 + 1] = it end
			end
			ok(#stale13 == 0, "13.6g: 旧稿错值已清除"
				.. (#stale13 > 0 and ("; 残留: " .. table.concat(stale13, ",")) or ""))
			ok(body13:find("N/A-未构建", 1, true) ~= nil
				and body13:find("不是 diff=0", 1, true) ~= nil,
				"13.6h: 矩阵保留 N/A-未构建 与「不是 diff=0」的结论")
		end
	end

	-- 13.7 A04 P2: caps 必须按「当前 flavor」判定, 不能因为任何一端有表就恒 true
	do
		local C13 = _G.HuaGuDuo.Compat
		local curFl = (C13 and C13.Flavor) or "UNKNOWN"
		local probe = { key = "capsProbe", caps = { "Dispel" } }
		local mx = (C13 and C13.DispelMatrix and C13.DispelMatrix()) or {}
		local curHas = type(mx[curFl]) == "table" and next(mx[curFl]) ~= nil
		local otherHas = false
		for f, t in pairs(mx) do
			if f ~= curFl and type(t) == "table" and next(t) ~= nil then otherHas = true end
		end
		local okProbe, whyProbe = SET11.applicable(probe)
		ok(okProbe == curHas, "13.7: 只带 {caps=Dispel} 的条目按当前 flavor(" .. curFl .. ")判定"
			.. (okProbe and "=可用" or ("=置灰(" .. tostring(whyProbe) .. ")")))
		local dispelE
		for _, e in ipairs(SET11.keys) do if e.key == "dispelEnabled" then dispelE = e end end
		ok(dispelE and type(dispelE.flavors) == "table" and #dispelE.flavors == 3,
			"13.7b: dispelEnabled 仍保留 flavors(3 端)作为第一道门")
		if C13 and type(C13.DispelMatrix) == "function" and otherHas then
			local orig = C13.DispelMatrix
			local empt = {}
			for f, t in pairs(mx) do if f ~= curFl then empt[f] = t end end
			C13.DispelMatrix = function() return empt end
			local okEmpty = SET11.applicable(probe)
			C13.DispelMatrix = orig
			local okBack = SET11.applicable(probe)
			ok(okEmpty == false, "13.8 负向: 当前 flavor 表为空(模拟经典旧世)时必须置灰,"
				.. " 不能因其它端有表而放行(旧实现恒 true)")
			ok(okBack == curHas, "13.8b: 恢复矩阵后判定回到当前 flavor 实测值")
		else
			ok(false, "13.8: 无法构造负向对照(缺 Compat.DispelMatrix 或矩阵只有本端有表)")
		end
	end
end

-- ============================================================
-- 14 载具战（feat/ui-vehicle B）离线桩
--   要求: 进入/退出可重入; autoOff 无推荐无 HUD 且有一条提示; keep 正常;
--         custom 无载具 APL 时明确"未配置"且不回落本职; 导入载具 APL 后能出推荐;
--         进出战斗/重复进出无报错; 至少一组负向对照(证明断言能抓住"没暂停").
-- ============================================================
do
	local V14 = _G.HuaGuDuo.Vehicle
	local HM14 = _G.HuaGuDuo.HudManager
	local EX14 = _G.HuaGuDuo.Executor
	local ui14 = _G.HuaGuDuo.UI
	local C14 = _G.HuaGuDuo.Compat

	if not (V14 and V14.state) then
		ok(false, "14.0: 载具模块未加载(HuaGuDuo.Vehicle 缺失)")
	else
		ok(C14.VehicleSupport() == true and C14.Caps.VehicleAPI == true,
			"14.0: 兼容层识别到载具 API(UnitHasVehicleUI/UnitInVehicle)")
		local vin14, via14 = C14.InVehicle("player")
		ok(vin14 == false and via14 == nil, "14.0b: 地面状态 InVehicle=false")

		-- 让推荐/HUD 处于"开"的正常态, 后面才能区分"暂停"与"本来就没显示"
		local db14 = _G.HuaGuDuoDB
		db14.enabled, db14.showIcon, db14.hideHud = true, true, false
		EX14._vehiclePaused = nil
		-- 探针: 桩里能否驱动真实求值(能则"无推荐"断言是真实求值结论; 不能则退化为闸门契约断言)
		local evalAlive = false
		do
			db14.vehicleMode = "keep"
			V14.sync("probe")
			EX14.lastSpellID, EX14.lastMacro = nil, nil
			if EX14.forceRecommend then pcall(EX14.forceRecommend, true) end
			evalAlive = EX14.getLastSpell() ~= nil
			ok(true, "14.0c: 真实求值探针=" .. tostring(evalAlive)
				.. (evalAlive and "（后面按真实求值断言）" or "（桩未建起安全池，按闸门契约断言并如实标注）"))
		end

		-- 14.1 autoOff(默认): 进载具 → 休眠
		db14.vehicleMode = "autoOff"
		V14.sync("t_settle")
		_G.__vehicleIn = true
		fireEvent("UNIT_ENTERED_VEHICLE", "player")
		local s14 = V14.state()
		ok(s14.inVehicle == true and s14.mode == "autoOff" and s14.paused == true,
			"14.1: autoOff 进载具即休眠")
		ok(EX14._vehiclePaused == true, "14.1b: 休眠标记已置(Executor 每帧读它, 不重建受保护帧)")
		ui14.refreshNow()
		ok(HM14.hudShown() == false, "14.1c: HUD 已隐藏")
		ok(V14.text() ~= nil and V14.text():find("载具战：插件已暂停", 1, true) ~= nil,
			"14.1d: 有轻量提示『载具战：插件已暂停』")
		ok(EX14.clickGate(1) == "S20_载具暂停", "14.1e: 推荐按键被吞(不响应, 不代打)")
		if evalAlive then
			EX14.lastSpellID, EX14.lastMacro = 133, nil
			pcall(EX14.forceRecommend, true)
			ok(EX14.getLastSpell() == nil, "14.1f: 休眠期间真实求值被闸门清空(无推荐)")
		else
			ok(EX14.getLastSpell() == nil,
				"14.1f: 休眠期间无推荐(闸门契约: _vehiclePaused 命中即清载荷)")
			--[桩里安全池建不起来(ready=false), 不能驱动真实求值; 补一条静态顺序断言:
			-- 闸门必须在 APL 求值之前, 且中间就清了推荐载荷, 否则真机上会"暂停了还在算"]
			local fhEx14 = io.open(here .. "/Core/Executor.lua", "rb")
			local srcEx14 = fhEx14 and fhEx14:read("*a") or ""
			if fhEx14 then fhEx14:close() end
			local fs14 = srcEx14:find("updateRecommend = function", 1, true)
			local gi14 = fs14 and srcEx14:find("if Executor._vehiclePaused then", fs14, true)
			local ci14 = gi14 and srcEx14:find("callAPLWithBurstPolicy(APL", gi14, true)
			local clear14 = gi14 and srcEx14:find("Executor.lastSpellID = nil", gi14, true)
			ok(gi14 ~= nil and ci14 ~= nil and gi14 < ci14
				and clear14 ~= nil and clear14 < ci14,
				"14.1g: 闸门在 APL 求值之前且先清推荐载荷(静态顺序断言)")
		end

		-- 14.2 出载具 → 恢复; 原来关着的不能被打开
		_G.__vehicleIn = false
		fireEvent("UNIT_EXITED_VEHICLE", "player")
		local s14b = V14.state()
		ok(s14b.inVehicle == false and s14b.paused == false and EX14._vehiclePaused == false,
			"14.2: 出载具即恢复(标记清除, 无 /reload)")
		ui14.refreshNow()
		ok(HM14.hudShown() == true, "14.2b: HUD 恢复显示")
		ok(V14.text() == nil, "14.2c: 载具提示自动消失")
		ok(db14.enabled == true, "14.2d: 出载具不改用户开关(原来开的仍是开)")
		db14.enabled = false
		_G.__vehicleIn = true
		fireEvent("UNIT_ENTERED_VEHICLE", "player")
		_G.__vehicleIn = false
		fireEvent("UNIT_EXITED_VEHICLE", "player")
		ok(db14.enabled == false and EX14._vehiclePaused == false,
			"14.2e: 原来关着的插件出载具后仍是关(休眠不写存档, 不会被「顺手打开」)")
		db14.enabled = true

		-- 14.3 重复进出/进出战斗: 幂等且无报错
		local before14 = V14.state()
		local err14 = nil
		for i = 1, 3 do
			_G.InCombatLockdown = function() return true end
			_G.__vehicleIn = true
			local okc, e = pcall(fireEvent, "UNIT_ENTERED_VEHICLE", "player")
			if not okc then err14 = e end
			_G.__vehicleIn = false
			okc, e = pcall(fireEvent, "UNIT_EXITED_VEHICLE", "player")
			if not okc then err14 = e end
			_G.InCombatLockdown = function() return false end
		end
		local after14 = V14.state()
		ok(err14 == nil, "14.3: 重复进出载具(含战斗中)无报错" .. (err14 and ("：" .. tostring(err14)) or ""))
		ok(after14.enters == before14.enters + 3 and after14.exits == before14.exits + 3,
			string.format("14.3b: 进出次数线性累加(%d→%d / %d→%d)",
				before14.enters, after14.enters, before14.exits, after14.exits))
		ok(after14.changes == before14.changes + 6,
			string.format("14.3c: 每次进出各触发一次状态变化(幂等, 无重复刷新; changes %d→%d)",
				before14.changes, after14.changes))

		-- 负向对照(检测口径): 把兼容层的载具判定短路成 false, 同一 autoOff 断言必须不成立;
		-- 恢复后必须重新成立 —— 证明上面的休眠断言真的挂在"检测到载具"上, 不是恒真.
		do
			_G.__vehicleIn = true
			fireEvent("UNIT_ENTERED_VEHICLE", "player")
			local origInV = C14.InVehicle
			C14.InVehicle = function() return false, nil end
			V14.sync("neg_detect")
			local negPaused = V14.state().paused
			C14.InVehicle = origInV
			V14.sync("neg_restore")
			local backPaused = V14.state().paused
			ok(negPaused == false and backPaused == true,
				"14.2f 负向对照: 检测失效时 autoOff 不暂停(证明休眠断言依赖真实检测)")
			_G.__vehicleIn = false
			fireEvent("UNIT_EXITED_VEHICLE", "player")
		end

		-- 14.4 keep 档: 保持本职循环(不暂停, 按键照常)
		db14.vehicleMode = "keep"
		V14.sync("t_keep")
		_G.__vehicleIn = true
		fireEvent("UNIT_ENTERED_VEHICLE", "player")
		local s14c = V14.state()
		ok(s14c.paused == false and EX14._vehiclePaused == false,
			"14.4: keep 档进载具不休眠(保持本职循环)")
		ui14.refreshNow()
		ok(HM14.hudShown() == true, "14.4b: keep 档 HUD 照常显示")
		ok(V14.text() == nil, "14.4c: keep 档不弹载具提示")
		ok(EX14.clickGate(1) ~= "S20_载具暂停", "14.4d: keep 档不吞推荐按键")
		if evalAlive then
			EX14.lastSpellID, EX14.lastMacro = nil, nil
			pcall(EX14.forceRecommend, true)
			ok(EX14.getLastSpell() ~= nil, "14.4e: keep 档仍出本职推荐(可求值)")
		else
			ok(true, "14.4e: keep 档真实推荐求值未实测（桩未建起安全池，见 14.0c）")
		end

		-- 负向对照: 同一条"休眠"判别式在 keep 档必须不成立
		ok(not (V14.state().paused == true and HM14.hudShown() == false
				and EX14.clickGate(1) == "S20_载具暂停"),
			"14.4f 负向对照: keep 档下『暂停+HUD 隐藏+吞键』不成立（否则 14.1 的断言无区分度）")

		-- 14.5 custom 档: 没有载具 APL → 明确"未配置", 不回落本职 APL
		db14.vehicleMode = "custom"
		local specAPL14 = _G.HuaGuDuo.APL
		V14.sync("t_custom_empty")
		local s14d = V14.state()
		ok(s14d.paused == true, "14.5: custom 档也休眠(推荐改由载具循环槽给)")
		ok(s14d.aplConfigured == false, "14.5b: 载具循环标记为未配置")
		ok(V14.recommend() == nil, "14.5c: 未配置时不出任何载具推荐")
		ok(V14.text() ~= nil and V14.text():find("未配置", 1, true) ~= nil,
			"14.5d: 提示明确写『未配置』（" .. tostring(V14.text()) .. "）")
		ok(_G.HuaGuDuo.APL == specAPL14 and _G.HuaGuDuo.APL.key ~= V14.APL_KEY,
			"14.5e: 本职 APL 未被顶替(载具槽是独立键, 不回落本职循环)")
		ok(EX14.clickGate(1) == "S20_载具暂停", "14.5f: custom 只提示不代打, 推荐按键仍被吞")

		-- 14.6 导入载具 APL → 能出推荐
		local body14 = table.concat({
			"return {",
			"  Name = '桩-载具循环',",
			"  ActionList = { { 133, 'spell', '火球术', 'Interface\\\\Icons\\\\Spell_Fire_FlameBolt' } },",
			"  Callback = function() return 133 end,",
			"}",
		}, "\n")
		local okImp14, resImp14 = V14.importAPL("vstub", "桩-载具循环", body14)
		ok(okImp14 == true, "14.6: 载具 APL 导入成功(走既有 importAndPersist 链路)"
			.. (okImp14 and "" or ("：" .. tostring(resImp14))))
		local s14e = V14.state()
		ok(s14e.aplConfigured == true, "14.6b: 导入后载具循环标记为已配置")
		local rec14 = V14.recommend()
		ok(rec14 ~= nil and rec14.id == 133 and rec14.name ~= nil,
			"14.6c: 导入后能出载具推荐(" .. tostring(rec14 and (rec14.name .. "/" .. tostring(rec14.id)) or "nil") .. ")")
		ok(V14.text() ~= nil and V14.text():find("载具循环：", 1, true) ~= nil,
			"14.6d: 提示显示载具循环推荐（" .. tostring(V14.text()) .. "）")
		ok(_G.HuaGuDuo.APL == specAPL14, "14.6e: 导入载具 APL 不切换本职 APL")
		ok(EX14._vehiclePaused == true, "14.6f: 导入后仍不代打(安全按钮/载荷未被改写)")
		-- 载具内手动切档
		V14.setMode("autoOff", true)
		ok(V14.state().mode == "autoOff" and V14.state().paused == true,
			"14.7: 载具内可手动切档(autoOff)")
		V14.setMode("keep", true)
		ok(V14.state().mode == "keep" and V14.state().paused == false
			and HM14.hudShown() == true, "14.7b: 载具内切到 keep 立即生效(不施法不选目标)")
		V14.setMode("custom", true)
		ok(V14.state().mode == "custom" and V14.state().paused == true,
			"14.7c: 切回 custom 立即休眠")
		-- 清除载具循环 → 回到未配置, 且仍不回落本职
		local okDel14 = V14.deleteAPL("vstub")
		ok(okDel14 == true and V14.hasAPL() == false,
			"14.8: 清除载具循环后回到未配置")
		ok(V14.recommend() == nil and _G.HuaGuDuo.APL == specAPL14,
			"14.8b: 清除后既不推荐载具技能, 也不回落本职 APL")
		_G.__vehicleIn = false
		fireEvent("UNIT_EXITED_VEHICLE", "player")
		db14.vehicleMode = "autoOff"
		V14.sync("t_end")
		ok(V14.state().paused == false and EX14._vehiclePaused == false,
			"14.9: 收尾回地面且非休眠")
	end
end

-- ============================================================
-- §15 Adaptive HUD P0：分组限额 / displayGroup / 能力缓存 / core 不被挤掉
--   依据 IMPLEMENTATION-BRIEF.md「P0」一节（简报行号基于 0224f92，按函数名/小节名定位；
--   简报里写的 "§14" 在基线 ec08443 上已被 feat/ui-vehicle 的载具小节占用，故顺延为 §15，
--   不改既有小节编号）。
--   断言口径: 只读 HudManager/HudData 的公开读取口与 /hgd hudstats 输出, 不校验像素。
-- ============================================================
do
	local HD15 = _G.HuaGuDuo.HudData
	local HM15 = _G.HuaGuDuo.HudManager
	local gdb15 = _G.HuaGuDuoDB
	if not (HD15 and HM15) then
		ok(false, "15.0: HudData/HudManager 未加载, 无法断言分组限额")
	else
		--[报告口复用 §8.10 的 slashFn; 抓 print 输出, 与 /hgd hudstats 同一份数据]
		local function hudstats15()
			local out = {}
			local realPrint15 = print
			print = function(...) out[#out + 1] = table.concat({ ... }, " ") end
			local okc, e = pcall(slashFn or function() end, "hudstats")
			print = realPrint15
			return table.concat(out, "\n"), okc, e
		end
		--[从 hudstats 的「分组=」行解析各组占用/限额: 格式固定为 `分组=core=2/3 resource=1/1 ...`]
		local function groups15(txt)
			local body = txt:match("分组=([^\n]*)") or ""
			local out = {}
			for k, a, b in body:gmatch("(%a+)=(%d+)/(%d+)") do
				out[k] = { used = tonumber(a), cap = tonumber(b) }
			end
			return out, body
		end

		-- 15.1 GROUP_LIMIT 结构: 三档密度 × 四组, core=3 / resource=1 / party=2 / aux=1
		local GL15 = HM15.GROUP_LIMIT
		ok(type(GL15) == "table", "15.1: HudManager.GROUP_LIMIT 已导出(审计口)")
		local shape15, shapeBad15 = true, {}
		for _, d15 in ipairs({ "minimal", "standard", "assist" }) do
			local t = type(GL15) == "table" and GL15[d15] or nil
			if type(t) ~= "table" or t.core ~= 3 or t.resource ~= 1 or t.party ~= 2 or t.aux ~= 1 then
				shape15 = false
				shapeBad15[#shapeBad15 + 1] = d15
			end
		end
		ok(shape15, "15.1b: 三档密度均为 core=3/resource=1/party=2/aux=1"
			.. (#shapeBad15 > 0 and ("(不符: " .. table.concat(shapeBad15, ",") .. ")") or ""))

		-- 15.2 register 补 displayGroup: 内置模块落到 core/resource/aux, 未登记者回落 category
		local g15 = {}
		for _, id in ipairs({ "hud.band", "hud.resource", "hud.cast", "hud.aux", "hud.temp" }) do
			local m = HM15.modules[id]
			g15[id] = m and m.group or nil
		end
		ok(g15["hud.band"] == "core" and g15["hud.cast"] == "core",
			"15.2: 信息带/施法条登记为 core 组(band=" .. tostring(g15["hud.band"])
			.. ", cast=" .. tostring(g15["hud.cast"]) .. ")")
		ok(g15["hud.resource"] == "resource",
			"15.2b: 职业资源登记为 resource 组(实际 " .. tostring(g15["hud.resource"]) .. ")")
		ok(g15["hud.aux"] == "aux",
			"15.2c: 辅助信息登记为 aux 组(实际 " .. tostring(g15["hud.aux"]) .. ")")
		ok(g15["hud.temp"] == "alert",
			"15.2d: 未登记 displayGroup 的模块回落 category(hud.temp=" .. tostring(g15["hud.temp"]) .. ");"
			.. " 临时层仍以 temp=true 不参与限额")

		-- 15.3 能力探测: 队伍/生命/角色补齐 + 结果缓存 + SPELLS_CHANGED 失效
		local caps15 = HD15.capabilities()
		local keys15 = { "GetNumGroupMembers", "IsInRaid", "UnitHealth", "UnitHealthMax", "UnitPower", "UnitGroupRolesAssigned" }
		local miss15, nonbool15 = {}, {}
		for _, k in ipairs(keys15) do
			if caps15[k] == nil then miss15[#miss15 + 1] = k end
			if type(caps15[k]) ~= "boolean" then nonbool15[#nonbool15 + 1] = k end
		end
		ok(#miss15 == 0, "15.3: capabilities 含队伍/生命/角色六项能力"
			.. (#miss15 > 0 and ("(缺: " .. table.concat(miss15, ",") .. ")") or ""))
		ok(#nonbool15 == 0, "15.3b: 六项能力结论均为布尔值(接口不存在写 false, 不猜)"
			.. (#nonbool15 > 0 and ("(非布尔: " .. table.concat(nonbool15, ",") .. ")") or ""))
		ok(caps15.UnitHealth == true and caps15.UnitHealthMax == true
			and caps15.UnitPower == true and caps15.IsInRaid == true,
			"15.3c: 泰坦桩下生命/能量/团队接口均判可用("
			.. tostring(caps15.UnitHealth) .. "/" .. tostring(caps15.UnitHealthMax)
			.. "/" .. tostring(caps15.UnitPower) .. "/" .. tostring(caps15.IsInRaid) .. ")")
		ok(HD15.capabilities() == caps15, "15.3d: 能力探测结果被缓存(两次调用同一实例, 不重复探测)")
		fireEvent("SPELLS_CHANGED")
		ok(HD15.capabilities() ~= caps15, "15.3e: SPELLS_CHANGED 让能力缓存失效并重建")
		--[D2: PLAYER_ENTERING_WORLD 的失效是实打实的代码分支(装载期缓存不作数), 同样要断言 ——
		-- 否则"缓存永不过期"或"只在 SPELLS_CHANGED 失效"两种实现都能让 15.3d/e 变绿]
		local capsPew15 = HD15.capabilities()
		fireEvent("PLAYER_ENTERING_WORLD")
		ok(HD15.capabilities() ~= capsPew15,
			"15.3f: PLAYER_ENTERING_WORLD 也让能力缓存失效并重建(进入世界后重探一次)")

		--[15.4 组限额矩阵: 把既有常驻模块的密度集合临时清空, 只留下面 4 个 P2 模块,
		-- 这样"被挤掉"只可能来自组限额, 不会与总限额 LIMIT 混淆; 末尾整段恢复]
		local saved15 = {}
		for id, m in pairs(HM15.modules) do
			saved15[id] = m.densities
			m.densities = {}
		end
		local function noop15() end
		local function reg15(id, group)
			return HM15.register(id, {
				priority = 2,
				densities = { "minimal", "standard", "assist" },
				displayGroup = group,
				Show = noop15, Hide = noop15,
			})
		end
		local regOk15 = true
		for i = 1, 3 do
			if not reg15("t15.party" .. i, "party") then regOk15 = false end
		end
		if not reg15("t15.aux", "aux") then regOk15 = false end
		ok(regOk15, "15.4: 注册 4 个 P2 测试模块(party×3 + aux×1)")
		local function active15(id)
			for i = 1, #HM15.active do
				if HM15.active[i] == id then return true end
			end
			return false
		end
		local capsBad15 = {}
		for _, d15 in ipairs({ "minimal", "standard", "assist" }) do
			gdb15.hudDensity = d15
			HM15.refresh(true)
			local used15, body15 = groups15(hudstats15())
			local cap15 = GL15 and GL15[d15] or {}
			local over15 = {}
			for g, v in pairs(used15) do
				--[core 组不受组内限额过滤(信息带/施法条是决策必需信息), 其余组不得超限]
				if g ~= "core" and cap15[g] and v.used > cap15[g] then over15[#over15 + 1] = g end
			end
			if #over15 > 0 then capsBad15[#capsBad15 + 1] = d15 .. ":" .. table.concat(over15, ",") end
			ok(used15.party ~= nil and used15.party.used <= 2,
				"15.4b[" .. d15 .. "]: party 组占用 ≤2(读数为 " .. tostring(body15) .. ")")
			ok(used15.aux ~= nil and used15.aux.used <= 1,
				"15.4c[" .. d15 .. "]: aux 组占用 ≤1")
			ok(not active15("t15.party3"),
				"15.4d[" .. d15 .. "]: 第 3 个 party 模块被组限额挡住(总限额未满时也不放行)")
			ok(active15("t15.aux"),
				"15.4e[" .. d15 .. "]: 后注册的 aux 模块仍进得来(证明 party3 是被组限额而非总限额挤掉)")
			ok(HM15.activeCount() <= (HM15.LIMIT[d15] or 3),
				"15.4f[" .. d15 .. "]: 活跃模块仍受总限额约束(实际 " .. HM15.activeCount() .. ")")
		end
		ok(#capsBad15 == 0, "15.4g: 三档密度各组占用均未超 GROUP_LIMIT"
			.. (#capsBad15 > 0 and ("(超限: " .. table.concat(capsBad15, " ") .. ")") or ""))

		--[D3 端到端: "temp 不参与组限额"原先只有 group/cap 的结构性断言, 这里补真跑一遍 ——
		-- 此刻 party 组已被 t15.party1/2 占满(2/2), 再注册一个 temp=true 且 displayGroup=party
		-- 的模块: 若 temp 真参与限额, 它会被组限额挡在门外 → 15.4i 必翻红(负向注入见证据日志)]
		local okTemp15 = HM15.register("t15.temp", {
			priority = 2,
			temp = true,
			densities = { "minimal", "standard", "assist" },
			displayGroup = "party",
			Show = noop15, Hide = noop15,
		})
		ok(okTemp15, "15.4h: temp 模块注册成功(t15.temp, displayGroup=party, temp=true)")
		for _, d15 in ipairs({ "minimal", "standard", "assist" }) do
			gdb15.hudDensity = d15
			HM15.refresh(true)
			local used15, body15 = groups15(hudstats15())
			ok(active15("t15.temp"),
				"15.4i[" .. d15 .. "]: 组已占满(party="
				.. tostring(used15.party and used15.party.used or "-")
				.. "/2)后注册的 temp 仍然 active(temp 不参与组限额; 读数为 " .. tostring(body15) .. ")")
			ok((used15.party and used15.party.used or 0) <= 2,
				"15.4j[" .. d15 .. "]: temp 未被算进 party 占用(占用口径与总限额一致: 临时层不占常驻名额)")
		end

		-- 15.5 恢复既有模块后: core 组不被组限额挤掉, aux 组上限 1 生效
		for id, dens in pairs(saved15) do
			if HM15.modules[id] then HM15.modules[id].densities = dens end
		end
		gdb15.enabled, gdb15.showIcon, gdb15.hideHud = true, true, false
		_G.InCombatLockdown = function() return true end
		_G.UnitExists = function(u) return u == "player" or u == "target" end
		_G.UnitCanAttack = function() return true end
		_G.UnitIsDead = function() return false end
		_G.GetNumGroupMembers = function() return 5 end
		HD15.sampleNow()
		local coreBad15 = {}
		for _, d15 in ipairs({ "minimal", "standard", "assist" }) do
			gdb15.hudDensity = d15
			HM15.refresh(true)
			if not (active15("hud.band") and active15("hud.cast")) then
				coreBad15[#coreBad15 + 1] = d15
			end
			local used15 = groups15(hudstats15())
			ok(used15.core ~= nil, "15.5b[" .. d15 .. "]: hudstats 报出 core 组占用")
		end
		ok(#coreBad15 == 0, "15.5: 三档密度下信息带/施法条(core)始终在活跃列表"
			.. (#coreBad15 > 0 and ("(被挤掉: " .. table.concat(coreBad15, ",") .. ")") or ""))
		gdb15.hudDensity = "assist"
		HM15.refresh(true)
		ok(HM15.modules["hud.aux"].shown == true and not active15("t15.aux"),
			"15.5c: aux 组上限 1 → hud.aux 占位时 t15.aux 被挡(辅助密度)")

		-- 15.6 排序不变: P0→P3, 同级按注册序(seq 严格递增)
		local ids15 = HM15.orderedIds()
		local sortOk15, seqBad15 = true, nil
		local prevP15, prevSeq15 = -1, -1
		for i = 1, #ids15 do
			local m = HM15.modules[ids15[i]]
			if m then
				if m.priority < prevP15 then sortOk15 = false end
				if m.priority == prevP15 and m.seq <= prevSeq15 then sortOk15, seqBad15 = false, m.id end
				prevP15, prevSeq15 = m.priority, m.seq
			end
		end
		ok(sortOk15 and ids15[1] == "hud.temp",
			"15.6: orderedIds 仍为 P0→P3 且同级按注册序"
			.. (sortOk15 and "" or ("(乱序: " .. tostring(seqBad15) .. ")")))
		local bandIdx15, partyIdx15, p3Idx15 = nil, nil, nil
		for i = 1, #ids15 do
			if ids15[i] == "hud.band" then bandIdx15 = i end
			if ids15[i] == "t15.party1" then partyIdx15 = i end
			if ids15[i] == "t15.party3" then p3Idx15 = i end
		end
		ok(bandIdx15 ~= nil and partyIdx15 ~= nil and bandIdx15 < partyIdx15,
			"15.6b: core 模块排在新增 P2 模块之前(顺序决定谁先占限额)")

		-- 15.7 隐藏/死亡态: 采样帧停 + Frame 数不随 refresh 增长 + 活跃模块清零
		--[隐藏走真实链路(applyHudVisibility → setHudShown), 不直接改 hudShown]
		gdb15.hideHud = true
		if ui and ui.refreshNow then ui.refreshNow() else HM15.refresh(true) end
		HM15.refresh(true)
		local frames15 = HM15.stats.frames
		local applies15, errors15 = HM15.stats.applies, HM15.stats.errors
		for _ = 1, 40 do HM15.refresh(true) end
		ok(HM15.tickerActive() == false, "15.7: 隐藏态采样帧已停(不空转)")
		ok(HM15.activeCount() == 0, "15.7b: 隐藏态活跃模块=0")
		ok(HM15.stats.frames == frames15, "15.7c: 隐藏态重复刷新不新建 Frame(实际 "
			.. HM15.stats.frames .. " vs " .. frames15 .. ")")
		ok(HM15.stats.applies == applies15 and HM15.stats.errors == errors15,
			"15.7d: 隐藏态重复刷新不再触发模块显隐且无错误")
		gdb15.hideHud = false
		if ui and ui.refreshNow then ui.refreshNow() end
		HM15.refresh(true)
		ok(HM15.activeCount() > 0 and active15("hud.band"), "15.7e: 取消隐藏后信息带与模块恢复")
		_G.UnitIsDead = function(u) return u == "player" end
		HD15.sampleNow()
		HM15.refresh(true)
		ok(HD15.sceneRef.dead == true and HM15.tickerActive() == false and HM15.activeCount() == 0,
			"15.7f: 死亡态同样暂停(采样帧停/活跃=0)")
		_G.UnitIsDead = function() return false end
		HD15.sampleNow()
		HM15.refresh(true)

		-- 15.8 /hgd hudstats 的「分组=」行可被正则解析, 且与 GROUP_LIMIT 对得上
		gdb15.hudDensity = "standard"
		HM15.refresh(true)
		local txt15, okS15, eS15 = hudstats15()
		ok(okS15 ~= nil, "15.8: /hgd hudstats 可执行" .. (okS15 and "" or ("(" .. tostring(eS15) .. ")")))
		local used15, body15 = groups15(txt15)
		ok(txt15:find("分组=", 1, true) ~= nil, "15.8b: hudstats 输出含「分组=」(原样: "
			.. tostring(body15) .. ")")
		local parseOk15 = true
		for _, g in ipairs({ "core", "resource", "party", "aux" }) do
			if not (used15[g] and used15[g].used and used15[g].cap) then parseOk15 = false end
		end
		ok(parseOk15, "15.8c: 「分组=」四组均可正则解析出 占用/限额")
		ok(used15.core and used15.core.cap == (GL15 and GL15.standard and GL15.standard.core),
			"15.8d: 分组行里的限额与 GROUP_LIMIT[密度] 一致")

		-- 收尾复位(§15 之后的用例若新增, 从这里拿到的是默认档)
		gdb15.hudDensity = "minimal"
		gdb15.hudAutoAdapt = true
		gdb15.hideHud = false
		_G.InCombatLockdown = function() return false end
		_G.GetNumGroupMembers = function() return 0 end
		HD15.clearDynamic()
		HD15.sampleNow()
		HM15.refresh(true)
	end
end

-- ============================================================
-- §16 Adaptive HUD P1：四职责布局（Data/SpecRole + UI/HudLayout）
--   依据 IMPLEMENTATION-BRIEF.md「P1」一节（简报行号基于 0224f92，按函数名/小节名定位；
--   简报里的 P0 小节 "§14" 已被载具占用、P0 落到 §15，这里顺延为 §16）。
--   断言口径: 只读 SpecRole/HudLayout 的公开读取口 + 现算 APL 池键集 + P0 活 frame 几何;
--            不校验像素/观感(那属实机验收), 但"classic 与 P0 逐项一致"必须是可测量的,
--            并且带负向对照(改 idle 表/换模板必须翻红), 否则断言就是恒真装饰。
-- ============================================================
do
	local SR16 = _G.HuaGuDuo and _G.HuaGuDuo.SpecRole
	local HL16 = _G.HuaGuDuo and _G.HuaGuDuo.HudLayout
	local ui16 = _G.HuaGuDuo and _G.HuaGuDuo.UI
	local HM16 = _G.HuaGuDuo and _G.HuaGuDuo.HudManager
	local HD16 = _G.HuaGuDuo and _G.HuaGuDuo.HudData
	local gdb16 = _G.HuaGuDuoDB
	ok(type(SR16) == "table" and type(SR16.byKey) == "table",
		"16.0: Data/SpecRole.lua 已加载并导出 byKey(专精职责声明表)")
	ok(type(HL16) == "table" and type(HL16.template) == "function" and type(HL16.apply) == "function",
		"16.0b: UI/HudLayout.lua 已加载并导出 template()/apply()")
	if not (type(SR16) == "table" and type(SR16.byKey) == "table"
		and type(HL16) == "table" and type(HL16.template) == "function"
		and type(HL16.apply) == "function" and ui16 and HM16 and HD16 and gdb16) then
		ok(false, "16.0c: SpecRole/HudLayout/UI/HudManager/HudData 任一缺失, §16 后续断言无法执行")
	else
		local ROLE_ORDER16 = { "healer", "tank", "ranged", "melee" }
		local ROLE_SET16 = { healer = true, tank = true, ranged = true, melee = true }
		local FLAVORS16 = { "TITAN", "MOP", "TBC", "VANILLA" }

		-- 16.1 34 键完整性: 四端 APL 池现算键集(30/34/27/20), byKey 必须覆盖并集且恰为 34
		--[池文件清单从兜底 TOC 现算, 不手抄文件名; 键名从 APL 文件的 key = "CLASS:SPEC" 现算]
		local POOLS16 = { { pool = "titan", n = 30 }, { pool = "mop", n = 34 },
			{ pool = "tbc", n = 27 }, { pool = "vanilla", n = 20 } }
		local tocBody16 = readRepo("HuaGuDuo.toc") or ""
		local function poolKeys16(pool)
			local set, order, files = {}, {}, 0
			for rel in tocBody16:gmatch("[^\r\n]+") do
				local hit = rel:match("^(APL\\" .. pool .. "\\[^%s]-%.lua)$")
				if hit then
					files = files + 1
					local body = readRepo((hit:gsub("\\", "/"))) or ""
					for k in body:gmatch('key%s*=%s*"([A-Z]+:[A-Z]+)"') do
						if not set[k] then set[k] = true order[#order + 1] = k end
					end
				end
			end
			return set, order, files
		end
		local union16, unionOrder16 = {}, {}
		local poolBad16 = {}
		for _, p in ipairs(POOLS16) do
			local set, order, files = poolKeys16(p.pool)
			if #order ~= p.n then
				poolBad16[#poolBad16 + 1] = string.format("%s=%d/期望%d(文件%d)", p.pool, #order, p.n, files)
			end
			for k in pairs(set) do
				if not union16[k] then union16[k] = true unionOrder16[#unionOrder16 + 1] = k end
			end
		end
		ok(#poolBad16 == 0, "16.1: 四端 APL 池键数与冻结口径一致(30/34/27/20)"
			.. (#poolBad16 > 0 and ("(实际 " .. table.concat(poolBad16, ", ") .. ")") or ""))
		table.sort(unionOrder16)
		ok(#unionOrder16 == 34, "16.1b: 四端池键并集恰为 34 键(实际 " .. #unionOrder16 .. ")")

		-- 覆盖计算抽成函数: 同一份逻辑既验真实表, 也用来做负向对照(少一个键必须翻红)
		local function coverage16(byKey, unionList)
			local miss = {}
			for _, k in ipairs(unionList) do
				if type(byKey[k]) ~= "table" then miss[#miss + 1] = k end
			end
			return miss
		end
		local miss16 = coverage16(SR16.byKey, unionOrder16)
		ok(#miss16 == 0, "16.1c: SpecRole.byKey ⊇ 四端池键集(缺 " .. #miss16 .. " 个"
			.. (#miss16 > 0 and (": " .. table.concat(miss16, ",")) or "") .. ")")
		-- 负向对照: 从真实表的副本里删一个键, 同一函数必须报缺(证明断言不是恒真)
		local copy16 = {}
		for k, v in pairs(SR16.byKey) do copy16[k] = v end
		copy16[unionOrder16[1]] = nil
		local missNeg16 = coverage16(copy16, unionOrder16)
		local byKeyN16 = 0
		for _ in pairs(SR16.byKey) do byKeyN16 = byKeyN16 + 1 end
		ok(#missNeg16 == 1, "16.1c 负向对照: 删掉 " .. unionOrder16[1] .. " 后覆盖率断言必须报缺 1 个(实际 "
			.. #missNeg16 .. ")")
		local extra16 = {}
		for k in pairs(SR16.byKey) do
			if not union16[k] then extra16[#extra16 + 1] = k end
		end
		table.sort(extra16)
		ok(byKeyN16 == 34 and #extra16 == 0,
			"16.1d: byKey 恰为 34 键(实际 " .. byKeyN16 .. ", 多出 "
			.. (#extra16 > 0 and table.concat(extra16, ",") or "无") .. ")")

		-- 16.2 条目字段: role/resource(按 flavor)/trackedAuras/confidence
		local CONFS16 = { declared = true, inferred = true, unavailable = true }
		local fieldBad16 = {}
		for k, e in pairs(SR16.byKey) do
			if not ROLE_SET16[e.role] then fieldBad16[#fieldBad16 + 1] = k .. ".role=" .. tostring(e.role) end
			if type(e.resource) ~= "table" then fieldBad16[#fieldBad16 + 1] = k .. ".resource" end
			if type(e.trackedAuras) ~= "table" then fieldBad16[#fieldBad16 + 1] = k .. ".trackedAuras" end
			if not CONFS16[tostring(e.confidence)] then fieldBad16[#fieldBad16 + 1] = k .. ".confidence" end
		end
		ok(#fieldBad16 == 0, "16.2: 34 键条目均含合法 role/resource/trackedAuras/confidence"
			.. (#fieldBad16 > 0 and ("(异常 " .. table.concat(fieldBad16, ",") .. ")") or ""))
		local roleCount16 = {}
		for _, e in pairs(SR16.byKey) do roleCount16[e.role] = (roleCount16[e.role] or 0) + 1 end
		ok((roleCount16.healer or 0) == 6 and (roleCount16.tank or 0) == 5
			and (roleCount16.ranged or 0) == 12 and (roleCount16.melee or 0) == 11,
			string.format("16.2b: 四职责分布 healer=%d tank=%d ranged=%d melee=%d(期望 6/5/12/11)",
				roleCount16.healer or 0, roleCount16.tank or 0,
				roleCount16.ranged or 0, roleCount16.melee or 0))
		-- 资源按 flavor: 每个键每端都要有取值; 且猎人端差异必须真实存在(MOP 集中值 vs 其余法力)
		local resMiss16 = {}
		for k in pairs(SR16.byKey) do
			for _, fl in ipairs(FLAVORS16) do
				local r = SR16.resourceFor and SR16.resourceFor(k, fl)
				if type(r) ~= "string" or r == "" then resMiss16[#resMiss16 + 1] = k .. "/" .. fl end
			end
		end
		ok(#resMiss16 == 0, "16.2c: 34 键 × 4 端都有资源声明(缺 " .. #resMiss16 .. " 项"
			.. (#resMiss16 > 0 and (": " .. table.concat(resMiss16, ",")) or "") .. ")")
		local hunterMop16 = SR16.resourceFor and SR16.resourceFor("HUNTER:MARKSMANSHIP", "MOP")
		local hunterTitan16 = SR16.resourceFor and SR16.resourceFor("HUNTER:MARKSMANSHIP", "TITAN")
		ok(hunterMop16 ~= nil and hunterTitan16 ~= nil and hunterMop16 ~= hunterTitan16,
			"16.2d: 资源按 flavor 覆盖生效(猎人 MOP=" .. tostring(hunterMop16)
			.. " / TITAN=" .. tostring(hunterTitan16) .. ")")
		ok(SR16.byKey["DRUID:FERAL"] and SR16.byKey["DRUID:FERAL"].role == "melee",
			"16.2e: DRUID:FERAL 默认 melee(猫/熊同 token, 不自动判定)")

		-- 16.3 解析优先级: 玩家覆盖 > 静态表 > nil(通用), 非法覆盖值不生效
		local specKey16 = (_G.HuaGuDuo.APL and _G.HuaGuDuo.APL.key) or "MAGE:FIRE"
		local decl16 = SR16.byKey[specKey16] and SR16.byKey[specKey16].role or nil
		local r0, src0 = SR16.resolve(specKey16)
		ok(decl16 ~= nil and r0 == decl16 and src0 == "declared",
			"16.3: 无覆盖时按声明表解析(" .. specKey16 .. " → " .. tostring(r0)
			.. "/" .. tostring(src0) .. ", 期望 " .. tostring(decl16) .. "/declared)")
		gdb16.hudRoleOverride = { [specKey16] = "tank" }
		local r1, src1 = SR16.resolve(specKey16)
		ok(r1 == "tank" and src1 == "override",
			"16.3b: 玩家覆盖优先于声明表(→ " .. tostring(r1) .. "/" .. tostring(src1) .. ")")
		gdb16.hudRoleOverride = { [specKey16] = "dps" }
		local r2, src2 = SR16.resolve(specKey16)
		ok(r2 == decl16 and src2 == "declared",
			"16.3c: 非法覆盖值被忽略并回落声明表(→ " .. tostring(r2) .. "/" .. tostring(src2) .. ")")
		gdb16.hudRoleOverride = { [specKey16] = "tank" }
		local r3, src3 = SR16.resolve(specKey16)
		gdb16.hudRoleOverride = {}
		local r4, src4 = SR16.resolve(specKey16)
		ok(r3 == "tank" and r4 == decl16,
			"16.3d: 覆盖表增删即时生效(有覆盖=" .. tostring(r3) .. " 清空后=" .. tostring(r4) .. ")")
		local r5, src5 = SR16.resolve("PRIEST:VOID")
		ok(r5 == nil and src5 == "nil",
			"16.3e: 未知专精键 → nil/nil(落通用布局, 不猜测职责; 实际 "
			.. tostring(r5) .. "/" .. tostring(src5) .. ")")
		local r6, src6, e6 = SR16.resolve("DRUID:FERAL")
		gdb16.hudRoleOverride = { ["DRUID:FERAL"] = "tank" }
		local r7 = SR16.resolve("DRUID:FERAL")
		gdb16.hudRoleOverride = {}
		ok(r6 == "melee" and src6 == "declared" and r7 == "tank" and e6 ~= nil,
			"16.3f: DRUID:FERAL 默认 melee + 玩家可覆盖为 tank(实际 " .. tostring(r6)
			.. "→" .. tostring(r7) .. ")")
		-- 静态扫描: 声明表不得自行判定猫/熊(禁止 GetShapeshiftForm / 角色 API 推断)
		local srBody16 = readRepo("Data/SpecRole.lua") or ""
		local autoDetect16 = {}
		for _, tok in ipairs({ "GetShapeshiftForm", "UnitGroupRolesAssigned", "GetSpecialization",
			"UnitPowerType", "GetPrimaryTalentTree" }) do
			if srBody16:find(tok, 1, true) then autoDetect16[#autoDetect16 + 1] = tok end
		end
		ok(#autoDetect16 == 0, "16.3g: SpecRole 不做自动职责判定(静态扫描命中 "
			.. #autoDetect16 .. (#autoDetect16 > 0 and (": " .. table.concat(autoDetect16, ",")) or "") .. ")")

		-- 16.4 四套模板槽位两两不同 + role=nil → generic
		local T16 = {}
		for _, role in ipairs(ROLE_ORDER16) do T16[role] = HL16.template(role) end
		local shapeBad16 = {}
		for _, role in ipairs(ROLE_ORDER16) do
			local t = T16[role]
			if type(t) ~= "table" or type(t.slots) ~= "table" or #t.slots == 0 or t.id ~= role then
				shapeBad16[#shapeBad16 + 1] = role
			end
		end
		ok(#shapeBad16 == 0, "16.4: 四套模板都能返回带槽位的表且 id 与职责同名"
			.. (#shapeBad16 > 0 and ("(异常 " .. table.concat(shapeBad16, ",") .. ")") or ""))
		local function slotSet16(t)
			local s, order = {}, {}
			if type(t) == "table" and type(t.slots) == "table" then
				for i = 1, #t.slots do
					local k = t.slots[i].key
					if not s[k] then s[k] = true order[#order + 1] = k end
				end
			end
			return s, order
		end
		local function sameSet16(a, b)
			for k in pairs(a) do if not b[k] then return false end end
			for k in pairs(b) do if not a[k] then return false end end
			return true
		end
		local diffBad16 = {}
		for i = 1, #ROLE_ORDER16 do
			for j = i + 1, #ROLE_ORDER16 do
				local sa = slotSet16(T16[ROLE_ORDER16[i]])
				local sb = slotSet16(T16[ROLE_ORDER16[j]])
				if sameSet16(sa, sb) then
					diffBad16[#diffBad16 + 1] = ROLE_ORDER16[i] .. "=" .. ROLE_ORDER16[j]
				end
			end
		end
		ok(#diffBad16 == 0, "16.4b: 四套模板槽位集合两两不同(防『只换图标』; 相同对: "
			.. (#diffBad16 > 0 and table.concat(diffBad16, ",") or "无") .. ")")
		local gen16, genErr16 = HL16.template(nil)
		local genU16 = HL16.template("dps")
		local genOk16 = type(gen16) == "table" and gen16.id == "generic" and type(gen16.slots) == "table"
		ok(genOk16 and type(genU16) == "table" and genU16.id == "generic",
			"16.4c: role=nil / 未知职责 → generic 且不报错(id=" .. tostring(gen16 and gen16.id) .. ")")
		local function hasSlotKey16(t, key)
			local _, order = slotSet16(t)
			for _, k in ipairs(order) do if k == key then return true end end
			return false
		end
		local healerOk16 = hasSlotKey16(T16.healer, "core") and hasSlotKey16(T16.healer, "party")
			and hasSlotKey16(T16.healer, "resource")
		local tankOk16 = hasSlotKey16(T16.tank, "self") and hasSlotKey16(T16.tank, "target")
			and hasSlotKey16(T16.tank, "defensive")
		local rangedOk16 = hasSlotKey16(T16.ranged, "targetRow") and hasSlotKey16(T16.ranged, "secondary")
		--[melee: resource 与 core 同组(不各自独立成列), secondary 上限 1]
		local meleeResGroup16, meleeSec16 = nil, nil
		for i = 1, #(T16.melee.slots or {}) do
			local s = T16.melee.slots[i]
			if s.key == "resource" then meleeResGroup16 = s.group end
		end
		meleeSec16 = T16.melee.secondaryMax
		ok(healerOk16 and tankOk16 and rangedOk16,
			"16.4d: 治疗含 party / 坦克含 self+target+defensive / 远程含 secondary+targetRow")
		ok(meleeResGroup16 == "core" and meleeSec16 == 1
			and T16.ranged.secondaryMax == 2 and T16.healer.secondaryMax == 0,
			"16.4e: melee 的 resource 与 core 同组且 secondary 上限 1(实际 group="
			.. tostring(meleeResGroup16) .. ", max=" .. tostring(meleeSec16) .. ")")

		-- 16.5 classic 与 P0 **公式**逐项一致: 参照物是 HudLayout.p0Template()(复刻 layoutResBars 的
		-- 三槽尺寸/锚点公式) + 当前 classic 活 frame 的实测值; 不是 P0(339fcfc) 代码的运行产物,
		-- 真正的 P0 基线对拍靠 gates.sh 第 5/6 组的逐拍 diff(见 P1-REPORT §6)
		--[参照值取 P0 活 frame(不是自证): 面板尺寸 + 三槽实际宽高]
		local band16 = ui16.hudBand
		local liveSlots16 = band16 and band16.slots or nil
		local p0Ref16 = nil
		local function snapshotP0_16()
			local panel16 = _G.HuaGuDuoPanel
			if not (panel16 and liveSlots16) then return nil end
			local ref = { panel = { w = panel16:GetWidth(), h = panel16:GetHeight() }, slots = {} }
			for i = 1, 3 do
				local f = liveSlots16[i]
				ref.slots[i] = {
					w = f and f:GetWidth() or nil,
					h = f and f:GetHeight() or nil,
				}
			end
			return ref
		end
		local oldLayout16 = gdb16.hudRoleLayout
		gdb16.hudRoleLayout = "classic"
		ui16.layoutHud()
		p0Ref16 = snapshotP0_16()
		local framesBefore16 = HM16.stats.frames
		local d0_16 = HL16.apply("classic")
		local framesAfter16 = HM16.stats.frames
		ok(type(d0_16) == "table" and d0_16.mode == "classic" and type(d0_16.slots) == "table"
			and #d0_16.slots == 3,
			"16.5: classic 模式输出 P0 三槽描述符(mode=" .. tostring(d0_16 and d0_16.mode)
			.. ", 槽数=" .. tostring(d0_16 and d0_16.slots and #d0_16.slots) .. ")")
		local dKeys16 = { "left", "center", "right" }
		local keyBad16 = {}
		for i = 1, 3 do
			if not (d0_16 and d0_16.slots and d0_16.slots[i] and d0_16.slots[i].key == dKeys16[i]) then
				keyBad16[#keyBad16 + 1] = i .. ":" .. tostring(d0_16 and d0_16.slots and d0_16.slots[i]
					and d0_16.slots[i].key)
			end
		end
		ok(#keyBad16 == 0, "16.5b: classic 槽位顺序固定 left/center/right(异常 "
			.. (#keyBad16 > 0 and table.concat(keyBad16, ",") or "无") .. ")")
		-- 与 P0 活 frame 逐项比对(面板尺寸 + 三槽宽高)
		local function sameAsP0_16(desc, ref)
			if type(desc) ~= "table" or desc.mode ~= "classic" then return false, "非 classic 描述符" end
			if type(desc.slots) ~= "table" or #desc.slots ~= 3 then return false, "槽数不为 3" end
			if type(ref) ~= "table" then return false, "无 P0 参照" end
			local function eq(a, b)
				a, b = tonumber(a), tonumber(b)
				if a == nil or b == nil then return false end
				return math.abs(a - b) < 0.01
			end
			if not (desc.panel and eq(desc.panel.w, ref.panel.w) and eq(desc.panel.h, ref.panel.h)) then
				return false, string.format("面板 %sx%s ≠ P0 %sx%s",
					tostring(desc.panel and desc.panel.w), tostring(desc.panel and desc.panel.h),
					tostring(ref.panel.w), tostring(ref.panel.h))
			end
			for i = 1, 3 do
				if not (eq(desc.slots[i].w, ref.slots[i].w) and eq(desc.slots[i].h, ref.slots[i].h)) then
					return false, string.format("第%d槽 %sx%s ≠ P0 %sx%s", i,
						tostring(desc.slots[i].w), tostring(desc.slots[i].h),
						tostring(ref.slots[i].w), tostring(ref.slots[i].h))
				end
			end
			-- 锚点口径: 中心锚面板中心, 两侧以中心槽左右边为基准各留 gap(与 P0 layoutResBars 同构)
			local want = {
				{ anchor = "RIGHT", to = "mid.LEFT", sign = -1 },
				{ anchor = "CENTER", to = "panel.CENTER", sign = 0 },
				{ anchor = "LEFT", to = "mid.RIGHT", sign = 1 },
			}
			for i = 1, 3 do
				local s = desc.slots[i]
				local w = want[i]
				if s.anchor ~= w.anchor or s.to ~= w.to then
					return false, string.format("第%d槽锚点 %s/%s ≠ %s/%s", i,
						tostring(s.anchor), tostring(s.to), w.anchor, w.to)
				end
				local gap = tonumber(desc.gap) or 0
				local off = tonumber(s.offset) or 0
				if w.sign == 0 then
					if math.abs(off) > 0.01 then return false, "中心槽偏移不为 0" end
				elseif math.abs(off - w.sign * gap) > 0.01 then
					return false, string.format("第%d槽偏移 %s ≠ %s", i, tostring(off), tostring(w.sign * gap))
				end
			end
			return true
		end
		local same16, why16 = sameAsP0_16(d0_16, p0Ref16)
		ok(same16, "16.5c: classic 布局与 P0 三槽公式一致(参照 p0Template, 并与活 frame 交叉; 非 P0 产物对拍)"
			.. (same16 and "" or ("; " .. tostring(why16))))
		-- 负向对照: 同一比较器喂 healer 模板必须判不一致(否则 16.5c 恒真)
		local neg16, negWhy16 = sameAsP0_16(T16.healer, p0Ref16)
		ok(neg16 == false, "16.5c 负向对照: healer 模板不得通过 classic 一致性比较(判定: "
			.. tostring(neg16) .. "; " .. tostring(negWhy16) .. ")")
		ok(framesAfter16 == framesBefore16,
			"16.5d: classic 不新建 Frame(前 " .. framesBefore16 .. " / 后 " .. framesAfter16 .. ")")
		local pstat0_16 = HL16.partyStats and HL16.partyStats() or {}
		ok(pstat0_16.registered ~= true and HL16.partyOn and HL16.partyOn() == false,
			"16.5e: classic 不注册 UNIT_HEALTH、不启用队伍列")
		local d1_16 = HL16.apply("classic")
		local function canon16(d)
			if type(d) ~= "table" or type(d.slots) ~= "table" then return "<nil>" end
			local parts = { tostring(d.mode), tostring(d.panel and d.panel.w), tostring(d.panel and d.panel.h) }
			for i = 1, #d.slots do
				local s = d.slots[i]
				parts[#parts + 1] = table.concat({ tostring(s.key), tostring(s.anchor), tostring(s.to),
					tostring(s.w), tostring(s.h), tostring(s.offset) }, ":")
			end
			return table.concat(parts, "|")
		end
		ok(canon16(d0_16) == canon16(d1_16), "16.5f: classic 反复应用结果幂等(尺寸漂移会翻红)")

		-- 16.6 注册表三处一致: SETTINGS.keys / applyDefaults / 导出与恢复键集
		local keyE16 = nil
		for _, e in ipairs(ui16.SETTINGS.keys) do
			if e.key == "hudRoleLayout" then keyE16 = e end
		end
		ok(keyE16 ~= nil and keyE16.kind == "enum" and keyE16.def == "classic"
			and keyE16.group == "setting" and keyE16.spage == 3,
			"16.6: hudRoleLayout 已登记(enum/默认 classic/group=setting/spage=3; 实际 "
			.. tostring(keyE16 and keyE16.def) .. "/" .. tostring(keyE16 and keyE16.group)
			.. "/" .. tostring(keyE16 and keyE16.spage) .. ")")
		local enumOk16 = false
		if keyE16 and type(keyE16.enum) == "table" then
			local seen16 = {}
			for _, v in ipairs(keyE16.enum) do seen16[v] = true end
			enumOk16 = seen16.classic == true and seen16.auto == true and #keyE16.enum == 2
		end
		ok(enumOk16, "16.6b: hudRoleLayout 枚举恰为 classic/auto(默认 classic 即 P0 行为)")
		local ovE16 = nil
		for _, e in ipairs(ui16.SETTINGS.keys) do
			if e.key == "hudRoleOverride" then ovE16 = e end
		end
		ok(ovE16 ~= nil and ovE16.kind == "map" and ovE16.group == "spec"
			and ovE16.export ~= true and ovE16.reset ~= true,
			"16.6c: hudRoleOverride 属按专精表(map/spec, 不进设置串、不参与恢复默认)")
		local fresh16 = {}
		ui16.applyDefaults(fresh16)
		ok(fresh16.hudRoleLayout == "classic" and type(fresh16.hudRoleOverride) == "table",
			"16.6d: applyDefaults 补齐默认值(hudRoleLayout=" .. tostring(fresh16.hudRoleLayout)
			.. ", hudRoleOverride=" .. type(fresh16.hudRoleOverride) .. ")")
		local exp16, rst16, expHasOv16 = {}, {}, false
		for _, e in ipairs(ui16.SETTINGS.keys) do
			if e.export then
				exp16[e.key] = true
				if e.key == "hudRoleOverride" then expHasOv16 = true end
			end
			if e.reset then rst16[e.key] = true end
		end
		ok(exp16.hudRoleLayout == true and expHasOv16 == false,
			"16.6e: 导出键集含 hudRoleLayout 且不含 hudRoleOverride(实际 "
			.. tostring(exp16.hudRoleLayout) .. "/" .. tostring(expHasOv16) .. ")")
		ok(rst16.hudRoleLayout == true and rst16.hudRoleOverride ~= true,
			"16.6f: 恢复默认键集含 hudRoleLayout 且不含 hudRoleOverride")
		local expStr16 = ui16.settingsExportString and ui16.settingsExportString() or ""
		ok(expStr16:find("hudRoleLayout=classic", 1, true) ~= nil
			and expStr16:find("hudRoleOverride", 1, true) == nil,
			"16.6g: 设置串含 hudRoleLayout=classic、不含 hudRoleOverride")

		-- 16.7 新文件与 TOC: 5 TOC 各登记一次; 新文件不含客户端探测标识
		local tocNames16 = { "HuaGuDuo.toc", "HuaGuDuo_Vanilla.toc", "HuaGuDuo_TBC.toc",
			"HuaGuDuo_Wrath.toc", "HuaGuDuo_Mists.toc" }
		local tocMiss16, tocDup16 = {}, {}
		for _, tn in ipairs(tocNames16) do
			local body = readRepo(tn) or ""
			for _, line in ipairs({ "Data\\SpecRole.lua", "UI\\HudLayout.lua" }) do
				local n = 0
				for l in body:gmatch("[^\r\n]+") do
					if l:gsub("%s+$", "") == line then n = n + 1 end
				end
				if n == 0 then tocMiss16[#tocMiss16 + 1] = tn .. ":" .. line end
				if n > 1 then tocDup16[#tocDup16 + 1] = tn .. ":" .. line .. "x" .. n end
			end
		end
		ok(#tocMiss16 == 0 and #tocDup16 == 0,
			"16.7: 5 个 TOC 各登记 Data\\SpecRole.lua 与 UI\\HudLayout.lua 恰好一次(缺失 "
			.. #tocMiss16 .. " / 重复 " .. #tocDup16 .. ")")
		local discBad16 = {}
		for _, rel in ipairs({ "Data/SpecRole.lua", "UI/HudLayout.lua" }) do
			local body = readRepo(rel) or ""
			for _, tok in ipairs({ "C_", "GetBuildInfo", "WOW_PROJECT_ID" }) do
				if body:find(tok, 1, true) then discBad16[#discBad16 + 1] = rel .. ":" .. tok end
			end
		end
		ok(#discBad16 == 0, "16.7b: 两个新文件不含 C_*/GetBuildInfo/WOW_PROJECT_ID"
			.. (#discBad16 > 0 and ("(命中 " .. table.concat(discBad16, ",") .. ")") or ""))

		-- 16.8 治疗队伍列: 仅"队伍/团队 + HUD 可见 + auto + healer"注册 UNIT_HEALTH,
		--      0.2s 合并, 单元格只 Ensure 一次(性能热点按简报口径)
		local realTime16 = GetTime
		local now16 = 6000
		GetTime = function() return now16 end
		local prevDensity16, prevHide16 = gdb16.hudDensity, gdb16.hideHud
		gdb16.enabled, gdb16.showIcon, gdb16.hideHud = true, true, false
		gdb16.hudDensity = "assist"
		_G.InCombatLockdown = function() return true end
		_G.UnitExists = function(u) return u == "player" or u == "target" end
		_G.UnitCanAttack = function() return true end
		_G.UnitIsDead = function() return false end
		_G.GetNumGroupMembers = function() return 5 end
		_G.UnitHealth = function(u) return (u == "player") and 9000 or 5000 end
		_G.UnitHealthMax = function() return 10000 end
		gdb16.hudRoleOverride = { [specKey16] = "healer" }
		gdb16.hudRoleLayout = "auto"
		HD16.reset(); HD16.sampleNow()
		HL16.apply("auto")
		HM16.refresh(true)
		local st16 = HL16.state and HL16.state() or {}
		local pst16 = HL16.partyStats and HL16.partyStats() or {}
		ok(st16.role == "healer" and st16.source == "override",
			"16.8: auto 模式按覆盖解析出 healer(实际 " .. tostring(st16.role)
			.. "/" .. tostring(st16.source) .. ")")
		ok(HL16.partyOn and HL16.partyOn() == true and pst16.registered == true,
			"16.8b: 小队 5 人 + HUD 可见 → 启用队伍列并注册 UNIT_HEALTH")
		ok(HM16.modules["hud.party"] ~= nil and HM16.modules["hud.party"].shown == true,
			"16.8c: 队伍列以 hud.party 模块参与调度(密度/分组限额/隐藏不空转同一套)")
		ok(pst16.cells == 5, "16.8d: 小队 5 人 → 5 个单元格(实际 " .. tostring(pst16.cells) .. ")")
		local basePaint16 = pst16.paints or 0
		now16 = now16 + 0.25
		fireEvent("UNIT_HEALTH", "player")
		local afterPaint16 = (HL16.partyStats and HL16.partyStats().paints) or basePaint16
		ok(afterPaint16 == basePaint16 + 1,
			"16.8e: 过了 0.2s 窗口后一次事件触发一次重绘(" .. basePaint16 .. "→" .. afterPaint16 .. ")")
		fireEvent("UNIT_HEALTH", "party1")
		fireEvent("UNIT_HEALTH", "player")
		fireEvent("UNIT_HEALTH", "party2")
		local afterPaint216 = (HL16.partyStats and HL16.partyStats().paints) or afterPaint16
		ok(afterPaint216 == afterPaint16,
			"16.8f: 同一 0.2s 窗口内多次事件被合并(不逐事件重绘; " .. afterPaint16
			.. "→" .. afterPaint216 .. ")")
		ok((HL16.partyStats().skipped or 0) >= 2,
			"16.8g: 合并计数可见(skipped=" .. tostring(HL16.partyStats().skipped) .. ")")
		local cells16 = HL16.partyStats().cells
		local regions16 = HM16.stats.regions
		for _ = 1, 5 do HM16.refresh(true) end
		ok(HL16.partyStats().cells == cells16 and HM16.stats.regions == regions16,
			"16.8h: 单元格只 Ensure 一次(粘住 " .. cells16 .. " 格; 区域数 "
			.. regions16 .. "→" .. HM16.stats.regions .. ")")
		-- 16.9 /hgd hudstats 必须报出当前职责与来源(简报 P1 验收第 6 条: 实机排查口径)
		do
			local out19, n19 = {}, 0
			local realPrint19 = print
			print = function(...)
				n19 = n19 + 1
				local parts = {}
				for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
				out19[n19] = table.concat(parts, " ")
			end
			local okH19, errH19 = pcall(slashFn or function() end, "hudstats")
			print = realPrint19
			local txt19 = table.concat(out19, "\n")
			ok(okH19 and txt19:find("职责=healer", 1, true) ~= nil
				and txt19:find("来源=override", 1, true) ~= nil,
				"16.9: /hgd hudstats 输出当前职责与来源(期望 职责=healer / 来源=override)"
				.. (okH19 and "" or ("(" .. tostring(errH19) .. ")")))
			ok(txt19:find("槽位=core,party,resource", 1, true) ~= nil,
				"16.9b: hudstats 报出当前模板槽位(core,party,resource)")
		end
		-- 单人: 不注册
		_G.GetNumGroupMembers = function() return 0 end
		HD16.reset(); HD16.sampleNow()
		HL16.apply("auto"); HM16.refresh(true)
		ok(HL16.partyStats().registered == false and HL16.partyOn() == false,
			"16.8i: 单人(无队伍)时不注册 UNIT_HEALTH、不显示队伍列")
		-- 团队: 上限分档(团队 10 格)
		_G.GetNumGroupMembers = function() return 25 end
		HD16.reset(); HD16.sampleNow()
		HL16.apply("auto"); HM16.refresh(true)
		local raidCells16 = (HL16.partyStats and HL16.partyStats().cells) or 0
		ok(raidCells16 <= 10 and HL16.partyStats().registered == true,
			"16.8j: 团队按上限分档(25 人 → 实际 " .. raidCells16 .. " 格 ≤10)")
		-- HUD 隐藏: 注销
		gdb16.hideHud = true
		if ui16.applyHudVisibility then ui16.applyHudVisibility() end
		HM16.refresh(true)
		ok(HL16.partyStats().registered == false,
			"16.8k: HUD 隐藏时注销 UNIT_HEALTH(隐藏不空转)")
		-- 恢复输入条件后切回 classic: 列与事件一并退出
		gdb16.hideHud = false
		gdb16.hudRoleLayout = "classic"
		if ui16.applyHudVisibility then ui16.applyHudVisibility() end
		HL16.apply("classic"); HM16.refresh(true)
		ok(HL16.partyOn() == false and HL16.partyStats().registered == false,
			"16.8l: 切回 classic 立即停用队伍列与事件(配置级回退)")

		-- 收尾复位: 后续若新增小节, 从这里拿到的是默认档
		gdb16.hudRoleLayout = oldLayout16 or "classic"
		gdb16.hudRoleOverride = {}
		gdb16.hudDensity = prevDensity16 or "minimal"
		gdb16.hideHud = prevHide16 == true
		_G.GetNumGroupMembers = function() return 0 end
		_G.InCombatLockdown = function() return false end
		HL16.apply(gdb16.hudRoleLayout)
		GetTime = realTime16
		HM16.refresh(true)
	end
end

-- ============================================================
-- §17 Adaptive HUD P1（补完）：auto 模式由职责模板驱动**实际布局**
--   §16 只验了模板结构与 classic 一致性 —— 那时 auto 的 3 槽几何仍走 P0 原路径,
--   等于"四职责布局没有真正生效". 本节按实施计划 §5.2 的验收口径补:
--   1) 四职责在 auto 下的锚点/尺寸集合两两不同, 且 live frame 真的被摆到位;
--   2) 切职责后重新布局, 旧职责专属槽位必须清空(无残留), 模块显隐不推动槽位;
--   3) 未知专精回 generic; 4) classic 恒等(仍与 P0 逐项一致) 且不留 auto 残留;
--   5) 不新增 OnUpdate、Frame/区域计数不随 refresh 增长。
-- ============================================================
do
	local HL17 = _G.HuaGuDuo and _G.HuaGuDuo.HudLayout
	local ui17 = _G.HuaGuDuo and _G.HuaGuDuo.UI
	local HM17 = _G.HuaGuDuo and _G.HuaGuDuo.HudManager
	local HD17 = _G.HuaGuDuo and _G.HuaGuDuo.HudData
	local gdb17 = _G.HuaGuDuoDB
	ok(type(HL17) == "table" and type(HL17.layoutRole) == "function"
		and type(HL17.roleGeom) == "function" and type(HL17.reapply) == "function",
		"17.0: HudLayout 已导出 roleGeom/layoutRole/reapply（auto 实际布局入口）")
	if not (type(HL17) == "table" and type(HL17.layoutRole) == "function"
		and ui17 and HM17 and HD17 and gdb17) then
		ok(false, "17.0b: HudLayout/UI/HudManager/HudData 任一缺失, §17 无法执行")
	else
		local prevMode17, prevOv17, prevHide17 = gdb17.hudRoleLayout, gdb17.hudRoleOverride, gdb17.hideHud
		local prevDensity17 = gdb17.hudDensity
		local specKey17 = (_G.HuaGuDuo.APL and _G.HuaGuDuo.APL.key) or "MAGE:FIRE"
		gdb17.enabled, gdb17.showIcon, gdb17.hideHud = true, true, false
		gdb17.hudDensity = "assist"
		gdb17.hudRoleLayout = "auto"
		--[2027-01-02 P2: 目标状态行改由 hud.target 模块按 S 状态决定显隐(S0 非战斗不出),
		-- 而本节断言的是"布局器把目标行摆到位/切职责不残留", 因此固定在 S1(战斗中) 跑]
		_G.InCombatLockdown = function() return true end
		_G.UnitAffectingCombat = function() return true end
		_G.UnitExists = function(u) return u == "player" or u == "target" end
		_G.UnitCanAttack = function() return true end
		_G.UnitIsDead = function() return false end
		_G.UnitName = function(u) return (u == "target") and "训练假人" or "玩家" end
		_G.UnitHealth = function(u) return (u == "target") and 6200 or 9000 end
		_G.UnitHealthMax = function() return 10000 end
		_G.GetNumGroupMembers = function() return 5 end

		local function setRole17(role)
			if role then
				gdb17.hudRoleOverride = { [specKey17] = role }
			else
				gdb17.hudRoleOverride = {}
			end
			HD17.reset(); HD17.sampleNow()
			HL17.apply("auto")
			ui17.layoutHud()
			return HL17.state()
		end
		local function el17() return HL17.elements and HL17.elements() or nil end
		local function fnum17(v) return string.format("%.2f", tonumber(v) or -1) end
		--[签名 = 面板尺寸 + 核心槽锚点/尺寸 + 侧槽显隐 + 资源/施法/目标行锚点与宽度。
		-- 只取"布局器真的写下去的值"(state.geom), 再用 live frame 交叉验一次(17.2)]
		local function sig17()
			local g = HL17.state().geom
			if type(g) ~= "table" then return "<none>" end
			local parts = {
				"panel:" .. fnum17(g.panelW) .. "x" .. fnum17(g.panelH),
				"mid:" .. tostring(g.mid.anchor) .. "/" .. tostring(g.mid.ref) .. "/"
					.. fnum17(g.mid.dx) .. "/" .. fnum17(g.mid.dy) .. "/" .. fnum17(g.mid.w),
				"res:" .. tostring(g.res.anchor) .. "/" .. tostring(g.res.ref) .. "/" .. fnum17(g.res.w),
				"cast:" .. tostring(g.cast.anchor) .. "/" .. tostring(g.cast.ref) .. "/" .. fnum17(g.cast.w),
				"left:" .. tostring(g.slots.left and g.slots.left.show == true),
				"right:" .. tostring(g.slots.right and g.slots.right.show == true),
				"target:" .. tostring(g.target.show == true),
				"party:" .. tostring(g.party.show == true),
			}
			return table.concat(parts, "|")
		end
		local ROLES17 = { "healer", "tank", "ranged", "melee" }
		local sigs17 = {}
		for _, role in ipairs(ROLES17) do
			local st = setRole17(role)
			ok(st.role == role and st.source == "override",
				"17.1: auto 按覆盖解析 " .. role .. "(实际 " .. tostring(st.role) .. "/"
				.. tostring(st.source) .. ")")
			sigs17[role] = sig17()
		end
		local diffPairs17 = {}
		for i = 1, #ROLES17 do
			for j = i + 1, #ROLES17 do
				if sigs17[ROLES17[i]] == sigs17[ROLES17[j]] then
					diffPairs17[#diffPairs17 + 1] = ROLES17[i] .. "=" .. ROLES17[j]
				end
			end
		end
		ok(#diffPairs17 == 0, "17.1b: 四职责 auto 的锚点/尺寸集合两两不同(相同对: "
			.. (#diffPairs17 > 0 and table.concat(diffPairs17, ",") or "无") .. ")")
		--[live 交叉验: 布局器写的值必须真的落到 frame 上(尺寸/显隐), 否则签名只是自说自话]
		local liveBad17 = {}
		for _, role in ipairs(ROLES17) do
			setRole17(role)
			local e = el17()
			local g = HL17.state().geom
			if not (e and e.panel and g) then
				liveBad17[#liveBad17 + 1] = role .. ":缺元素"
			else
				local mid = e.slots[e.mid or 2]
				if math.abs((mid:GetWidth() or -1) - g.mid.w) > 0.01
					or math.abs((mid:GetHeight() or -1) - g.mid.h) > 0.01 then
					liveBad17[#liveBad17 + 1] = role .. ":核心槽尺寸未落"
				end
				if math.abs((e.panel:GetWidth() or -1) - g.panelW) > 0.01
					or math.abs((e.panel:GetHeight() or -1) - g.panelH) > 0.01 then
					liveBad17[#liveBad17 + 1] = role .. ":面板尺寸未落"
				end
				if e.slots[1] and e.slots[1]:IsShown() ~= (g.slots.left and g.slots.left.show == true) then
					liveBad17[#liveBad17 + 1] = role .. ":左槽显隐未落"
				end
				if e.slots[3] and e.slots[3]:IsShown() ~= (g.slots.right and g.slots.right.show == true) then
					liveBad17[#liveBad17 + 1] = role .. ":右槽显隐未落"
				end
				local tr = HL17.targetRow and HL17.targetRow()
				if tr and tr:IsShown() ~= (g.target.show == true) then
					liveBad17[#liveBad17 + 1] = role .. ":目标行显隐未落"
				end
			end
		end
		ok(#liveBad17 == 0, "17.2: 布局器写下的尺寸/显隐真的落到 live frame(异常 "
			.. (#liveBad17 > 0 and table.concat(liveBad17, ";") or "无") .. ")")

		-- 17.3 切职责重新布局 + 旧职责专属槽位清空(不残留)
		local e17 = el17()
		local function residue(state)  -- 返回"当前还残留着上一个职责元素"的列表
			local bad = {}
			local g = HL17.state().geom
			if not g or not e17 then return { "缺几何" } end
			if g.party.show ~= true and HL17.partyOn() then bad[#bad + 1] = "队伍列仍启用" end
			local tr = HL17.targetRow and HL17.targetRow()
			if g.target.show ~= true and tr and tr:IsShown() then bad[#bad + 1] = "目标行仍显示" end
			if g.slots.left and g.slots.left.show ~= true and e17.slots[1] and e17.slots[1]:IsShown() then
				bad[#bad + 1] = "左槽仍显示"
			end
			if g.slots.right and g.slots.right.show ~= true and e17.slots[3] and e17.slots[3]:IsShown() then
				bad[#bad + 1] = "右槽仍显示"
			end
			if state then bad[#bad + 1] = "state=" .. tostring(state.role) end
			return bad
		end
		setRole17("healer")
		local healerParty17 = HL17.partyOn()
		setRole17("melee")
		local badAfterMelee = residue()
		ok(HL17.partyOn() == false and #badAfterMelee == 0,
			"17.3: 治疗 → 近战: 队伍列退出、目标行隐藏、左槽隐藏(残留: "
			.. (#badAfterMelee > 0 and table.concat(badAfterMelee, ",") or "无") .. ")")
		setRole17("tank")
		local badAfterTank = residue()
		local trTank = HL17.targetRow and HL17.targetRow()
		ok(#badAfterTank == 0 and trTank ~= nil and trTank:IsShown() == true,
			"17.3b: 近战 → 坦克: 目标行显示、侧槽全隐藏(残留: "
			.. (#badAfterTank > 0 and table.concat(badAfterTank, ",") or "无") .. ")")
		setRole17("ranged")
		local badAfterRanged = residue()
		ok(#badAfterRanged == 0 and e17.slots[1]:IsShown() == true and e17.slots[3]:IsShown() == true,
			"17.3c: 坦克 → 远程: 两个次级槽恢复显示且无残留(残留: "
			.. (#badAfterRanged > 0 and table.concat(badAfterRanged, ",") or "无") .. ")")
		ok(healerParty17 == true, "17.3d: 治疗状态确实启用过队伍列(否则 17.3 是空断言)")

		-- 17.4 未知专精 → generic(不报错, 不残留职责专属区)
		local savedKey17 = _G.HuaGuDuo.APL and _G.HuaGuDuo.APL.key
		if _G.HuaGuDuo.APL then _G.HuaGuDuo.APL.key = "PRIEST:VOID" end
		gdb17.hudRoleOverride = {}
		HD17.reset(); HD17.sampleNow()
		local okG17, errG17 = pcall(function()
			HL17.apply("auto")
			ui17.layoutHud()
		end)
		local gGen17 = HL17.state().geom
		ok(okG17 and HL17.state().role == nil and gGen17 and gGen17.role == "generic"
			and gGen17.party.show == false and gGen17.target.show == false
			and gGen17.slots.left.show == false and gGen17.slots.right.show == false,
			"17.4: 未知专精键 → generic 且不报错、无队伍列/目标行/次级槽"
			.. (okG17 and "" or ("(" .. tostring(errG17) .. ")")))
		if _G.HuaGuDuo.APL then _G.HuaGuDuo.APL.key = savedKey17 end

		-- 17.5 classic 恒等: 切回 classic 后几何回到 P0, 且不留 auto 残留
		setRole17("tank")   -- 先在 auto 下摆一套"有目标行"的布局
		gdb17.hudRoleLayout = "classic"
		HL17.apply("classic")
		ui17.layoutHud()
		local e5 = el17()
		local panel5 = _G.HuaGuDuoPanel
		local p0 = HL17.p0Template()
		local tr5 = HL17.targetRow and HL17.targetRow()
		ok(HL17.state().mode == "classic" and HL17.state().geom == nil,
			"17.5: 切回 classic 后 state 回到 classic 且不保留角色几何")
		ok(e5 and e5.slots[1]:IsShown() and e5.slots[3]:IsShown()
			and not (tr5 and tr5:IsShown()) and HL17.partyOn() == false,
			"17.5b: classic 恢复三槽显示、隐藏目标行、队伍列退出(无 auto 残留)")
		ok(panel5 and math.abs(panel5:GetWidth() - p0.panel.w) < 0.01
			and math.abs(panel5:GetHeight() - p0.panel.h) < 0.01
			and math.abs(e5.slots[2]:GetWidth() - p0.slots[2].w) < 0.01
			and math.abs(e5.slots[1]:GetWidth() - p0.slots[1].w) < 0.01,
			"17.5c: classic 面板与三槽尺寸回到 P0")
		gdb17.hudRoleLayout = "auto"

		-- 17.6 稳定槽位: 模块显隐(临时提示/辅助信息)不推动槽位
		setRole17("ranged")
		local function slotSnap17()
			local e = el17()
			local out = {}
			for i = 1, #e.slots do
				out[i] = string.format("%s:%sx%s", tostring(e.slots[i]:IsShown()),
					fnum17(e.slots[i]:GetWidth()), fnum17(e.slots[i]:GetHeight()))
			end
			return table.concat(out, ",")
		end
		local before17 = slotSnap17()
		HM17.push("t17", "临时提示", 3, 3)
		HM17.refresh(true)
		HM17.layout()
		local after17 = slotSnap17()
		ok(before17 == after17, "17.6: 模块显隐/临时提示不推动槽位(前 " .. before17
			.. " / 后 " .. after17 .. ")")

		-- 17.7 Frame/区域计数不随 refresh 增长(auto + 目标行 + 队伍列都已创建过)
		local frames17, regions17 = HM17.stats.frames, HM17.stats.regions
		for _ = 1, 10 do HM17.refresh(true) end
		ok(HM17.stats.frames == frames17 and HM17.stats.regions == regions17,
			"17.7: 连续 10 次 refresh 后 Frame/区域计数不变(" .. frames17 .. "/" .. regions17
			.. " → " .. HM17.stats.frames .. "/" .. HM17.stats.regions .. ")")

		-- 17.8 不新增 OnUpdate(逐帧回调会毁掉隐藏不空转的口径)
		local body17 = readRepo("UI/HudLayout.lua") or ""
		ok(body17:find('SetScript("OnUpdate"', 1, true) == nil
			and body17:find("SetScript('OnUpdate'", 1, true) == nil,
			"17.8: HudLayout 未新增任何 OnUpdate 回调")

		-- 17.9 切专精即时重算：模拟 SPELLS_CHANGED（不新增 OnUpdate，只监听既有事件）
		setRole17("ranged")
		local watcher19 = HL17.specWatcher and HL17.specWatcher()
		ok(watcher19 ~= nil and watcher19:IsEventRegistered("SPELLS_CHANGED") == true,
			"17.9: auto 下注册了 SPELLS_CHANGED（切专精即时重算的触发口）")
		local ev19 = watcher19 and watcher19._scripts and watcher19._scripts["OnEvent"]
		ok(type(ev19) == "function", "17.9a: 监听帧带 OnEvent 处理器")
		local APL19 = _G.HuaGuDuo.APL
		local savedKey19 = APL19 and APL19.key
		if type(ev19) == "function" and APL19 then
			local sigBefore19 = sig17()
			APL19.key = "PRIEST:DISCIPLINE"          -- 模拟切到治疗专精
			ev19(watcher19, "SPELLS_CHANGED")
			local st19 = HL17.state()
			local sigAfter19 = sig17()
			ok(st19.role == "healer" and st19.key == "PRIEST:DISCIPLINE" and sigAfter19 ~= sigBefore19,
				"17.9b: SPELLS_CHANGED 一拍后 role 与几何切到新专精("
				.. tostring(st19.role) .. "/" .. tostring(st19.key) .. ")")
			ok(HL17.partyOn() == true, "17.9c: 切到治疗专精后队伍列随布局启用")
			ok(HL17.handleSpecChanged() == false,
				"17.9d: 同一专精键重复触发不重排（防抖，不会把布局来回抖）")
			-- classic 下同事件不得改变布局
			gdb17.hudRoleLayout = "classic"
			HL17.apply("classic")
			ui17.layoutHud()
			APL19.key = "WARRIOR:PROTECTION"
			ev19(watcher19, "SPELLS_CHANGED")
			ok(HL17.state().mode == "classic" and HL17.state().role == nil,
				"17.9e: classic 下 SPELLS_CHANGED 不改职责、不改布局")
			APL19.key = savedKey19
			gdb17.hudRoleLayout = "auto"
		else
			--[2027-01-02 P2-fix: 监听帧/Handler 缺失不再"跳过" —— 跳过等于把"切专精即时重算"
			-- 这条能力悄悄判成通过; 现在缺失就是失败, 让门禁如实变红]
			ok(false, "17.9b: 监听帧 OnEvent 缺失, 无法验证切专精重算(判失败)")
			ok(false, "17.9c: 监听帧 OnEvent 缺失, 无法验证队伍列随布局启用(判失败)")
			ok(false, "17.9d: 监听帧 OnEvent 缺失, 无法验证同键重复触发不重排(判失败)")
			ok(false, "17.9e: 监听帧 OnEvent 缺失, 无法验证 classic 下不改职责(判失败)")
		end

		-- 收尾复位(默认仍为 classic)
		gdb17.hudRoleLayout = prevMode17 or "classic"
		gdb17.hudRoleOverride = prevOv17 or {}
		gdb17.hudDensity = prevDensity17 or "minimal"
		gdb17.hideHud = prevHide17 == true
		_G.GetNumGroupMembers = function() return 0 end
		--[本节把战斗态固定成 true, 收尾还原(后续小节默认按非战斗档起步)]
		_G.InCombatLockdown = function() return false end
		_G.UnitAffectingCombat = function() return false end
		if ui17.applyHudVisibility then ui17.applyHudVisibility() end
		HL17.apply(gdb17.hudRoleLayout)
		ui17.layoutHud()
		HM17.refresh(true)
	end
end

-- ============================================================
-- §18 Adaptive HUD P2：动态状态 S0–S4（实施计划 §5.3）
--   口径: 只读 HudData.state/stateRef、HudManager.stateOf/active、HudPanels 的行文本;
--   每个状态都用"构造场景 → 断言活跃模块集合"验证, 并带负向可翻红的点:
--     ① S3 只突出触发模块(把 S3 放开成全部模块 → 18.4 必须翻红);
--     ② S4 不显示陈旧值(能力缺失时保留上一次文本 → 18.5b/18.14 必须翻红)。
--   另覆盖: 换目标/脱战后动态量归零、无新增常驻 OnUpdate、单模块异常只计数、
--           trackedAuras 未声明不显示(且每条声明都能在 Data/BurstPolicy.lua 找到依据)。
-- ============================================================
do
	local HD18 = _G.HuaGuDuo and _G.HuaGuDuo.HudData
	local HM18 = _G.HuaGuDuo and _G.HuaGuDuo.HudManager
	local HP18 = _G.HuaGuDuo and _G.HuaGuDuo.HudPanels
	local SR18 = _G.HuaGuDuo and _G.HuaGuDuo.SpecRole
	local HL18 = _G.HuaGuDuo and _G.HuaGuDuo.HudLayout
	local ui18 = _G.HuaGuDuo and _G.HuaGuDuo.UI
	local gdb18 = _G.HuaGuDuoDB
	ok(type(HP18) == "table" and type(HP18.targetRow) == "function"
		and type(HP18.targetText) == "function" and type(HP18.auraText) == "function",
		"18.0: UI/HudPanels.lua 已加载并导出目标状态行/追踪光环行")
	ok(type(HD18) == "table" and type(HD18.state) == "function" and type(HD18.stateRef) == "table"
		and type(HM18) == "table" and type(HM18.stateOf) == "function",
		"18.0b: HudData 导出 state/stateRef, HudManager 导出 stateOf(状态机可断言)")
	if not (type(HP18) == "table" and type(HP18.targetRow) == "function"
		and type(HD18) == "table" and type(HD18.state) == "function"
		and type(HM18) == "table" and type(HM18.stateOf) == "function"
		and type(SR18) == "table" and ui18 and gdb18) then
		ok(false, "18.0c: HudPanels/HudData/HudManager/SpecRole/UI 任一缺失, §18 无法执行")
	else
		local E18 = _G.HuaGuDuo.Engine
		local realGetTime18 = GetTime
		local prev18 = {
			role = gdb18.hudRoleLayout, ov = gdb18.hudRoleOverride, den = gdb18.hudDensity,
			auto = gdb18.hudAutoAdapt, hide = gdb18.hideHud, key = _G.HuaGuDuo.APL and _G.HuaGuDuo.APL.key,
			group = _G.GetNumGroupMembers,
		}
		local real18 = {
			aoe = E18.getAOECount, hp = E18.targetHpPct,
			ict = _G.InCombatLockdown, uac = _G.UnitAffectingCombat,
			exists = _G.UnitExists, canAttack = _G.UnitCanAttack, dead = _G.UnitIsDead,
			hpU = _G.UnitHealth, hpM = _G.UnitHealthMax, powU = _G.UnitPower, powM = _G.UnitPowerMax,
			name = _G.UnitName, conn = _G.UnitIsConnected, buff = _G.HGD_getBuff,
			caps = HD18.capabilities,
		}
		gdb18.enabled, gdb18.showIcon, gdb18.hideHud = true, true, false
		gdb18.hudDensity, gdb18.hudAutoAdapt = "standard", true
		gdb18.hudRoleLayout = "classic"
		gdb18.hudRoleOverride = {}

		--[§15/§17 注册的临时测试模块会一直占着限额与活跃集合, 这里临时关掉(收尾恢复),
		-- 否则"活跃模块集合"的断言会被别的用例的模块污染]
		local muted18 = {}
		for id, m in pairs(HM18.modules) do
			if id:match("^t1%d%.") then
				muted18[id] = m.densities
				m.densities = {}
			end
		end
		--[§17 可能把布局停在 auto(职责模板要目标行); 本节验的是 classic 下的状态机,
		-- 先把布局复位到 classic, 否则目标行会被"职责布局要这行"的规则放出来]
		if HL18 and type(HL18.apply) == "function" then
			HL18.apply("classic")
			if ui18.layoutHud then ui18.layoutHud() end
		end

		--[场景构造: 只改桩 + 一次采样, 不直接写 sceneRef(断言的是真实读取链路)]
		local function build(o)
			o = o or {}
			_G.InCombatLockdown = function() return o.combat == true end
			_G.UnitAffectingCombat = function() return o.combat == true end
			_G.UnitExists = function(u) return u == "player" or (o.target ~= false and u == "target") end
			_G.UnitCanAttack = function() return true end
			_G.UnitIsDead = function(u) return o.dead == true and u == "target" end
			_G.UnitHealth = function(u) return o.targetHp or 6200 end
			_G.UnitHealthMax = function() return 10000 end
			_G.UnitPower = function() return o.power or 5000 end
			_G.UnitPowerMax = function() return 10000 end
			_G.UnitName = function(u) return (u == "target") and "训练假人" or "测试者" end
			_G.UnitIsConnected = function() return true end
			_G.GetNumGroupMembers = function() return o.group or 0 end
			E18.getAOECount = function() return o.multi or 1 end
			E18.targetHpPct = function() return o.selfHp or 80 end
			_G.HGD_getBuff = o.buff or function() return 0, 0 end
			if ui18.applyHudVisibility then ui18.applyHudVisibility() end
			HD18.reset()
			HD18.sampleNow()
			HM18.refresh(true)
			return HD18.stateRef.level
		end
		local function isActive(id)
			for i = 1, #HM18.active do if HM18.active[i] == id then return true end end
			return false
		end
		local function activeList()
			local t = {}
			for i = 1, #HM18.active do t[#t + 1] = HM18.active[i] end
			table.sort(t)
			return table.concat(t, ",")
		end
		local function panelSize()
			local p = _G.HuaGuDuoPanel
			if not p then return "-" end
			return string.format("%.1fx%.1f", p:GetWidth(), p:GetHeight())
		end

		-- 18.1 S0 非战斗: 保留推荐与常驻项, 只隐藏目标依赖/光环/临时提示
		--[2027-01-02 实机修复: 上一版 S0 把 hud.band 也关掉, 脱战后信息带只剩背景,
		-- 悬停唤回也是空面板(实机反馈"HUD 完全找不到"). 现在 S0 = 收起目标依赖而已]
		local lv0 = build({ combat = false })
		ok(lv0 == 0 and HD18.stateRef.label == "S0", "18.1: 非战斗 → S0(实际 " .. tostring(lv0) .. "/"
			.. tostring(HD18.stateRef.label) .. ")")
		ok(isActive("hud.band"), "18.1b: S0 仍有推荐(hud.band 在活跃集合; 实际 [" .. activeList() .. "])")
		ok(isActive("hud.cast"), "18.1c: S0 保留常驻项(施法条仍显示)")
		ok(not isActive("hud.aux") and not isActive("hud.target") and not isActive("hud.party")
			and not isActive("hud.aura") and not isActive("hud.temp"),
			"18.1d: S0 只隐藏目标依赖/光环/临时提示(aux/target/party/aura/temp; 实际 ["
			.. activeList() .. "])")
		ok(HM18.stateOf("hud.target") == "S0" and HM18.stateOf("hud.band") == nil,
			"18.1e: stateOf 报出被状态策略挡掉的模块(目标行=S0, 推荐=nil 表示 S0 不受挡)")

		-- 18.2 S1 普通战斗: 极简组合(推荐+常驻), 目标态/光环行不冒出来
		local lv1 = build({ combat = true })
		ok(lv1 == 1, "18.2: 战斗且无关注触发 → S1(实际 " .. tostring(lv1) .. ")")
		ok(isActive("hud.band") and isActive("hud.cast"),
			"18.2b: S1 显示推荐与常驻项(实际 [" .. activeList() .. "])")
		ok(not isActive("hud.target") and not isActive("hud.aura"),
			"18.2c: S1 不显示目标状态行/追踪光环行(只在 S2 突出)")
		local sizeS1 = panelSize()

		-- 18.3 S2 需关注: 只突出影响当前决策的资源/光环/目标态, 不放大整体
		local lv2 = build({ combat = true, multi = 3 })
		ok(lv2 == 2 and HD18.stateRef.code == "multi", "18.3: 战斗+多目标 → S2(" .. tostring(lv2)
			.. "/" .. tostring(HD18.stateRef.code) .. ")")
		ok(isActive("hud.target"), "18.3b: S2 突出目标状态行(实际 [" .. activeList() .. "])")
		ok(isActive("hud.band"), "18.3c: S2 不隐藏推荐本体(只突出决策相关信息)")
		ok(panelSize() == sizeS1, "18.3d: S2 不放大整体(面板尺寸 " .. panelSize() .. " == S1 " .. sizeS1 .. ")")

		-- 18.4 S3 紧急: 只突出触发模块(负向注入点: 放开成全部模块 → 本条翻红)
		local lv3 = build({ combat = true, selfHp = 20 })
		ok(lv3 == 3 and HD18.stateRef.code == "hp", "18.4: 战斗+自身低血 → S3(" .. tostring(lv3)
			.. "/" .. tostring(HD18.stateRef.code) .. ")")
		ok(activeList() == "hud.temp", "18.4b: S3 只突出触发模块(活跃=[" .. activeList()
			.. "]; 期望只有 hud.temp)")
		ok(not isActive("hud.band") and not isActive("hud.cast") and not isActive("hud.target"),
			"18.4c: S3 推荐/常驻/目标行全部让位(不并列突出)")

		-- 18.5 S4 数据不可用: 隐藏该模块并标记, 不显示 0 值/陈旧值
		build({ combat = true, multi = 3 })
		local tr18 = HP18.targetRow()
		local txt18 = HP18.targetText()
		ok(tr18 ~= nil and type(txt18) == "string" and txt18:find("训练假人", 1, true) ~= nil,
			"18.5: S2 下目标状态行有正文(" .. tostring(txt18) .. "; 若无正文则下面的陈旧值断言无意义)")
		local capsReal = real18.caps()
		local capsBad = {}
		for k, v in pairs(capsReal) do capsBad[k] = v end
		capsBad.UnitHealth, capsBad.UnitHealthMax = false, false
		HD18.capabilities = function() return capsBad end
		HM18.refresh(true)
		local okCond18, why18 = HM18.effectiveCond("hud.target")
		ok(HM18.stateOf("hud.target") == "S4", "18.5b: caps.UnitHealth=false → 目标行进入 S4(实际 "
			.. tostring(HM18.stateOf("hud.target")) .. ")")
		ok(okCond18 == false and why18 == "UnitHealth",
			"18.5c: 对应模块生效条件=false 且原因=UnitHealth(实际 " .. tostring(okCond18) .. "/"
			.. tostring(why18) .. ")")
		ok(not isActive("hud.target"), "18.5d: S4 模块不再进活跃集合(实际 [" .. activeList() .. "])")
		local stale18 = HP18.targetText()
		ok(stale18 == nil or stale18 == "", "18.5e: S4 不显示陈旧值(当前文本 " .. tostring(stale18) .. ")")
		ok(HP18.targetRow() == tr18, "18.5f: S4 只隐藏/清空, 不销毁重建行(Frame 计数不涨)")
		HD18.capabilities = real18.caps
		HM18.refresh(true)
		ok(isActive("hud.target") and HM18.stateOf("hud.target") == nil,
			"18.5g: 能力恢复后目标行回到正常显示(实际 [" .. activeList() .. "])")

		-- 18.6 换目标/脱战后动态量归零
		build({ combat = true, buff = function() return 999, 2 end })
		local k18 = _G.HuaGuDuo.APL and _G.HuaGuDuo.APL.key
		if k18 ~= "MAGE:FIRE" and _G.HuaGuDuo.APL then _G.HuaGuDuo.APL.key = "MAGE:FIRE" end
		HD18.sampleNow()
		ok(HD18.sceneRef.targetHpPct ~= nil and HD18.sceneRef.powerPct ~= nil,
			"18.6: 战斗中有单位快照读数(目标生命=" .. tostring(HD18.sceneRef.targetHpPct)
			.. " 自身资源=" .. tostring(HD18.sceneRef.powerPct) .. ")")
		_G.UnitExists = function(u) return u == "player" end
		HD18.sampleNow()
		ok(HD18.sceneRef.targetHpPct == nil and HD18.sceneRef.targetConnected == nil
			and HD18.sceneRef.multiCount == nil,
			"18.6b: 换掉/丢掉目标后目标依赖动态量归零(不留上一目标残留)")
		_G.InCombatLockdown = function() return false end
		_G.UnitAffectingCombat = function() return false end
		fireEvent("PLAYER_REGEN_ENABLED")
		ok(HD18.sceneRef.targetHpPct == nil and HD18.sceneRef.targetConnected == nil
			and HD18.sceneRef.multi == false and HD18.sceneRef.danger == false,
			"18.6c: 脱战后战斗瞬时动态量全部归零(目标生命/连接/多目标/危险)")

		-- 18.7 无新增常驻 OnUpdate: 隐藏/脱战时采样帧与合并帧都停
		ok(HM18.tickerActive() == false, "18.7: S0(脱战)采样帧停止(不空转)")
		ok(HD18.mergeActive() == false, "18.7b: 无待合并单位事件时合并帧隐藏(不是常驻 OnUpdate)")
		HP18.fadeTick(1)
		ok(HP18.fadeActive() == false and HP18.pendingFades() == 0,
			"18.7c: 淡出走完即隐藏(空闲不留常驻 OnUpdate)")
		local hpBody18 = readRepo("UI/HudPanels.lua") or ""
		local upCount18 = 0
		for _ in hpBody18:gmatch('SetScript%("OnUpdate"') do upCount18 = upCount18 + 1 end
		ok(hpBody18 ~= "" and upCount18 <= 1,
			"18.7d: HudPanels 的 OnUpdate 只有淡出帧一个(实际 " .. upCount18 .. "; 且用后自停)")
		ok(HP18.fadeActive() == false, "18.7e: 淡出帧闲即隐藏(不是逐帧空转的常驻回调)")
		local hdBody18 = readRepo("Core/HudData.lua") or ""
		local mergeCalls18 = 0
		for _ in hdBody18:gmatch('SetScript%("OnUpdate"') do mergeCalls18 = mergeCalls18 + 1 end
		ok(mergeCalls18 <= 1, "18.7f: HudData 只有一个合并帧 OnUpdate(与 P0 的 debounce 帧复用, 实际 "
			.. mergeCalls18 .. ")")

		-- 18.8 单模块抛异常: 只计数, 其它模块仍显示
		local errBefore18 = HM18.stats.errors
		HM18.register("t18.boom", {
			priority = 2, densities = { "minimal", "standard", "assist" },
			Show = function() error("t18 注入异常") end,
			Hide = function() end,
		})
		build({ combat = true })
		ok(HM18.stats.errors > errBefore18, "18.8: 单模块抛异常只计数(stats.errors "
			.. errBefore18 .. "→" .. HM18.stats.errors .. ")")
		ok(isActive("hud.band") and isActive("hud.cast"),
			"18.8b: 其它模块仍正常显示(实际 [" .. activeList() .. "])")
		ok(HM18.modules["t18.boom"].shown == false, "18.8c: 抛异常的模块自己被标为未显示(不假装成功)")
		HM18.modules["t18.boom"].densities = {}

		-- 18.9 trackedAuras 未声明 → 不显示(不猜)
		local APL18 = _G.HuaGuDuo.APL
		local savedKey18 = APL18 and APL18.key
		if APL18 then APL18.key = "WARRIOR:PROTECTION" end
		ok(SR18.trackedFor("WARRIOR:PROTECTION") == nil,
			"18.9: 未声明 trackedAuras 的专精返回 nil(不编造)")
		build({ combat = true, multi = 3, buff = function() return 999, 3 end })
		ok(HD18.sceneRef.auraHits == nil and HD18.sceneRef.auraTracked == 0,
			"18.9b: 未声明时不做光环扫描(auraHits=nil≠0, 不把'没扫'当成'没有')")
		ok(not isActive("hud.aura"), "18.9c: 未声明即不显示追踪光环行(实际 [" .. activeList() .. "])")

		-- 18.10 trackedAuras 有依据: 每条声明都能在 Data/BurstPolicy.lua 的 SELF_PROC 找到同名条目
		if APL18 then APL18.key = "MAGE:FIRE" end
		local fireList18 = SR18.trackedFor("MAGE:FIRE")
		ok(type(fireList18) == "table" and #fireList18 > 0 and type(fireList18[1].name) == "string",
			"18.10: MAGE:FIRE 声明了关键触发光环("
			.. (type(fireList18) == "table" and tostring(fireList18[1] and fireList18[1].name) or "nil") .. ")")
		local bpBody18 = readRepo("Data/BurstPolicy.lua") or ""
		local procStart18 = bpBody18:find("local SELF_PROC = {", 1, true)
		local procEnd18 = procStart18 and bpBody18:find("--急速类爆发标签", procStart18, true) or nil
		local procBlock18 = (procStart18 and procEnd18) and bpBody18:sub(procStart18, procEnd18) or ""
		local guessBad18 = {}
		for _, key in ipairs(SR18.keys()) do
			local list = SR18.trackedFor(key)
			if list then
				if procBlock18 == "" or procBlock18:find('["' .. key .. '"]', 1, true) == nil then
					guessBad18[#guessBad18 + 1] = key .. ":声明表里没有该专精"
				end
				for i = 1, #list do
					local nm = list[i].name
					if procBlock18 == "" or procBlock18:find('"' .. nm .. '"', 1, true) == nil then
						guessBad18[#guessBad18 + 1] = key .. "/" .. tostring(nm) .. ":仓库无依据"
					end
				end
			end
		end
		ok(#guessBad18 == 0, "18.10b: trackedAuras 每条都有仓库依据(Data/BurstPolicy.lua SELF_PROC); 无依据 "
			.. (#guessBad18 > 0 and table.concat(guessBad18, "; ") or "0 条"))

		-- 18.11 S2 光环触发: 声明过的光环命中 → 进入 S2 并显示光环行
		build({ combat = true, buff = function() return 999, 2 end })
		local lvAura18 = HD18.stateRef.level
		ok(lvAura18 == 2 and HD18.stateRef.code == "aura",
			"18.11: 关键光环命中 → S2(" .. tostring(lvAura18) .. "/" .. tostring(HD18.stateRef.code) .. ")")
		ok(isActive("hud.aura") and (HP18.auraText() or ""):find("法术连击", 1, true) ~= nil,
			"18.11b: 光环行显示命中内容(" .. tostring(HP18.auraText()) .. ")")
		build({ combat = true, buff = function() return 0, 0 end })
		HP18.fadeTick(0.3)   -- 状态切换退出是 0.15s 淡出, 走完后必须清空
		ok(not isActive("hud.aura") and (HP18.auraText() or "") == "",
			"18.11c: 光环消失后行淡出并清空, 退出活跃集合(不留旧文本; 当前 "
			.. tostring(HP18.auraText()) .. ")")

		-- 18.12 稳定槽位: 状态切换不推动信息带槽位/面板尺寸
		local function slotSig18()
			local out = { panelSize() }
			for i = 1, #band.slots do
				out[#out + 1] = string.format("%sx%s", band.slots[i]:GetWidth(), band.slots[i]:GetHeight())
			end
			return table.concat(out, "|")
		end
		build({ combat = true })
		local sigS1 = slotSig18()
		build({ combat = true, multi = 3 })
		local sigS2 = slotSig18()
		build({ combat = true, selfHp = 20 })
		local sigS3 = slotSig18()
		build({ combat = false })
		local sigS0 = slotSig18()
		ok(sigS1 == sigS2 and sigS2 == sigS3 and sigS3 == sigS0,
			"18.12: 状态切换不推动槽位(S1=" .. sigS1 .. " S0=" .. sigS0 .. ")")

		-- 18.13 单位事件合并窗口: 0.15s 内多事件只提交一次, 且 HUD 隐藏时注销
		build({ combat = true })
		local T18 = 5000
		GetTime = function() return T18 end
		ok(HD18.unitEventsOn() == true, "18.13: HUD 可见时单位事件已注册")
		local ev0, cm0 = HD18.unitStats.events, HD18.unitStats.commits
		fireEvent("UNIT_HEALTH", "target")
		fireEvent("UNIT_AURA", "player")
		fireEvent("UNIT_POWER_UPDATE", "player")
		fireEvent("UNIT_CONNECTION", "target")
		ok(HD18.unitStats.events == ev0 + 4, "18.13b: 四个单位事件都被收下(实际 "
			.. (HD18.unitStats.events - ev0) .. ")")
		ok(HD18.unitStats.commits == cm0 and HD18.mergeActive() == true,
			"18.13c: 窗口内不立即提交(合并帧在等窗口)")
		fireEvent("UNIT_HEALTH", "party9")
		ok(HD18.unitStats.events == ev0 + 4,
			"18.13d: 非 player/target 单位不进合并窗口(unit 路径由客户端过滤, event 路径由本层过滤)")
		HD18.mergeTick(0.05)
		ok(HD18.unitStats.commits == cm0, "18.13e: 窗口未到不提交")
		HD18.mergeTick(0.2)
		ok(HD18.unitStats.commits == cm0 + 1 and HD18.mergeActive() == false,
			"18.13f: 窗口到点只提交一次(4 事件 → 1 次快照; 实际 " .. (HD18.unitStats.commits - cm0) .. ")")
		gdb18.hideHud = true
		ui18.applyHudVisibility()
		HM18.refresh(true)
		ok(HD18.unitEventsOn() == false, "18.13g: HUD 隐藏时注销单位事件(不空转)")
		local evH = HD18.unitStats.events
		fireEvent("UNIT_HEALTH", "target")
		ok(HD18.unitStats.events == evH, "18.13h: 注销后事件不再进入 HUD 数据层")
		gdb18.hideHud = false
		ui18.applyHudVisibility()
		HM18.refresh(true)

		-- 18.13i 注册路径不赌 API: 走的一定是"真的注册上了"的那条(unit 或 event), 且事件确实在
		local evF13 = HD18.eventFrame
		local mode13 = HD18.unitRegisterMode and HD18.unitRegisterMode() or "?"
		local canUnit13 = evF13 ~= nil and type(evF13.RegisterUnitEvent) == "function"
		local expect13 = canUnit13 and "unit" or "event"
		ok(mode13 == expect13 and evF13 ~= nil and evF13:IsEventRegistered("UNIT_HEALTH") == true
			and HD18.unitStats.mode == mode13,
			"18.13i: 单位事件走的是帧真正支持的主路径(mode=" .. tostring(mode13)
			.. ", 期望 " .. tostring(expect13) .. ")")

		-- 18.14 S4 不得渲染 0 值/编造百分比: 先让它真的显示, 再抽掉能力, 必须立刻清空
		build({ combat = true, multi = 3 })
		HP18.fadeTick(1)   -- 先把可能挂着的淡出走完, 让"当前文本"是稳态
		local shownTxt18 = HP18.targetText()
		ok(type(shownTxt18) == "string" and shownTxt18 ~= "",
			"18.14a: 前置——S2 下目标行确实有正文(" .. tostring(shownTxt18) .. ")")
		HD18.capabilities = function() return capsBad end
		HM18.refresh(true)
		local txtS4 = HP18.targetText()
		ok(txtS4 == nil or txtS4 == "", "18.14: S4 下目标行立即清空, 不渲染任何数值(当前 "
			.. tostring(txtS4) .. ")")
		ok((txtS4 or ""):find("0%", 1, true) == nil and (txtS4 or ""):find("%%", 1, true) == nil,
			"18.14b: S4 下不出现 0%/编造百分比")
		HD18.capabilities = real18.caps
		HM18.refresh(true)

		-- 18.15 D1 回归: 宿主面板显隐归"可见性层(hudFade/setHudShown)", P2 状态只改内容,
		-- 不得把面板一起 Hide —— 否则 S0 的 cast/resource、S3 的 temp、S4 的其余模块全被藏掉
		local hp15 = _G.HuaGuDuoPanel
		build({ combat = true })
		local bandMod15 = HM18.modules["hud.band"]
		--[直接打模块出口, 不经过调度层的签名早退: 这才是"D1 根因"的精确断言 ——
		-- hud.band 的 Hide/Show 一旦碰宿主面板, 面板里的常驻项会被连带藏掉]
		local hidOK15 = pcall(function() bandMod15.Hide() end)
		ok(hidOK15 and hp15 ~= nil and hp15:IsShown() == true,
			"18.15: hud.band.Hide 只清推荐内容, 不得隐藏宿主面板(实际 shown="
			.. tostring(hp15 and hp15:IsShown()) .. ")")
		local showOK15 = pcall(function() bandMod15.Show() end)
		ok(showOK15 and hp15 ~= nil and hp15:IsShown() == true,
			"18.15b: hud.band.Show 不负责面板显隐(面板仍可见)")
		build({ combat = false })
		ok(hp15 ~= nil and hp15:IsShown() == true,
			"18.15c: S0 结束后宿主面板仍可见(实际 " .. tostring(hp15 and hp15:IsShown()) .. ")")

		-- 18.16 S0×hudFade: 脱战渐隐到 0 后, 悬停必须能唤回(alpha=1 且面板可见);
		-- hudFade 关闭时同样可见(渐隐只是 alpha, 不接管显隐)
		local prevFade16 = gdb18.hudFade
		gdb18.hudFade = true
		build({ combat = false })
		if ui18.hudFade and hp15 then
			ui18.hudFade.setHover(false)
			ui18.hudFade.tick(1)
			ui18.hudFade.setHover(true)
			ui18.hudFade.tick(1)
			local a16 = hp15:GetAlpha() or 0
			ok(hp15:IsShown() == true and a16 > 0.99,
				"18.16: S0 悬停唤回(shows=" .. tostring(hp15:IsShown()) .. " alpha=" .. tostring(a16) .. ")")
			gdb18.hudFade = false
			ui18.hudFade.setHover(false)
			ui18.hudFade.tick(1)
			ok(hp15:IsShown() == true and (hp15:GetAlpha() or 0) > 0.99,
				"18.16b: hudFade=off 时 S0 面板仍可见 alpha=1(实际 alpha="
				.. tostring(hp15:GetAlpha()) .. ")")
		else
			ok(false, "18.16: UI.hudFade 审计口缺失, 无法验证 S0 悬停唤回(判失败)")
		end
		gdb18.hudFade = prevFade16

		-- 18.17 S3: 唯一活跃的触发模块必须真的看得见(父面板可见 + 该行 IsShown)
		build({ combat = true, selfHp = 20 })
		local tempRow17 = HM18.tempRow and HM18.tempRow() or nil
		ok(isActive("hud.temp") and hp15 ~= nil and hp15:IsShown() == true,
			"18.17: S3 紧急提示在面板可见的前提下活跃(实际 [" .. activeList() .. "])")
		ok(tempRow17 ~= nil and tempRow17:IsShown() == true,
			"18.17b: S3 下临时提示行真的可见(不为空面板; 实际 " .. tostring(tempRow17 and tempRow17:IsShown()) .. ")")

		-- 18.18 S4: 只藏受影响模块, 不全黑(其余模块与宿主面板保持)
		HD18.capabilities = function() return capsBad end
		build({ combat = true })
		ok(hp15 ~= nil and hp15:IsShown() == true, "18.18: S4 下宿主面板仍可见(不全黑)")
		ok(isActive("hud.band") and isActive("hud.cast"),
			"18.18b: S4 只藏受影响模块, 推荐/施法条仍在(实际 [" .. activeList() .. "])")
		HD18.capabilities = real18.caps
		build({ combat = true })

		-- 18.19 战斗状态判不出: 按"非战斗"口径(S0, code=combat-unknown), 不再整条判 S4
		local prevICT, prevUAC = _G.InCombatLockdown, _G.UnitAffectingCombat
		_G.InCombatLockdown, _G.UnitAffectingCombat = nil, nil
		HD18.reset()
		HD18.sampleNow()
		HM18.refresh(true)
		ok(HD18.stateRef.level == 0 and HD18.stateRef.code == "combat-unknown",
			"18.19: 战斗判不出 → 按非战斗 S0(实际 S" .. tostring(HD18.stateRef.level) .. "/"
			.. tostring(HD18.stateRef.code) .. ")")
		ok(hp15 ~= nil and hp15:IsShown() == true and isActive("hud.cast"),
			"18.19b: 战斗判不出时不整条关掉(面板可见 + 常驻项仍在)")
		_G.InCombatLockdown, _G.UnitAffectingCombat = prevICT, prevUAC
		build({ combat = true })

		-- 18.20 R1: 推荐槽位的状态抑制只对 S3/暂停生效 —— S0 必须照常画推荐
		--[2027-01-02 实机修复: 上一版 S0 也走抑制, 脱战后槽位恒空(悬停唤回也是空面板).
		-- 现在 S0 保留推荐, 抑制只留给"紧急(S3)只突出触发模块"这一条]
		local ex20 = _G.HuaGuDuo.Executor
		local hb20 = ui18.hudBand
		local function slotSig20()
			local t = {}
			for i = 1, (hb20 and hb20.total or 3) do
				t[#t + 1] = string.format("%.2f", (hb20 and hb20.slotAlpha(i)) or 0)
			end
			return table.concat(t, ",")
		end
		local function paint20()
			for _, id in ipairs({ 116, 133, 6603 }) do
				ex20.lastSpellID, ex20.lastMacro, ex20._displayPos = id, nil, nil
				ui18.refreshNow()
			end
		end
		local prevChain20 = ex20.getRecommendationChain
		ex20.getRecommendationChain = function()
			return { { id = 133, icon = "Interface\\Icons\\Spell_Fire_FlameBolt", name = "火球术" },
				{ id = 116, icon = "Interface\\Icons\\Spell_Frost_FrostBolt02", name = "寒冰箭" } }
		end
		build({ combat = true })
		paint20()
		local sigS1 = slotSig20()
		ok(sigS1 ~= "0.00,0.00,0.00", "18.20a: 前置——S1 下 3 槽能被正常绘制(实际 [" .. sigS1 .. "])")
		build({ combat = false })
		for _ = 1, 3 do paint20() end
		ok(slotSig20() ~= "0.00,0.00,0.00",
			"18.20: S0 连续 3 拍(0.05s 显示循环)后推荐槽位仍有内容(实际 [" .. slotSig20() .. "])")
		ok(isActive("hud.band") and hp15:IsShown() == true,
			"18.20b: S0 稳态 band 仍活跃且面板可见(实际 [" .. activeList() .. "/shown="
			.. tostring(hp15:IsShown()) .. "])")
		-- 18.20b2 S0 悬停唤回: alpha 从 0 回到 1 之后, 推荐本体必须真的在(实机: 空面板)
		if ui18.hudFade then
			local prevFade20 = gdb18.hudFade
			gdb18.hudFade = true
			ui18.hudFade.setHover(false)
			ui18.hudFade.tick(1)
			ui18.hudFade.setHover(true)
			ui18.hudFade.tick(1)
			ok(hp15:IsShown() == true and (hp15:GetAlpha() or 0) > 0.99
				and slotSig20() ~= "0.00,0.00,0.00",
				"18.20b2: S0 悬停唤回后推荐可见(alpha=" .. tostring(hp15:GetAlpha())
				.. " 槽位=[" .. slotSig20() .. "])")
			gdb18.hudFade = prevFade20
		end
		build({ combat = true, selfHp = 20 })
		paint20()
		paint20()
		ok(slotSig20() == "0.00,0.00,0.00" and isActive("hud.temp") and not isActive("hud.band"),
			"18.20c: S3 下推荐变化后仍只有 temp、槽位为空(实际 [" .. slotSig20() .. "] / ["
			.. activeList() .. "])")
		build({ combat = true })
		paint20()
		ok(slotSig20() ~= "0.00,0.00,0.00" and isActive("hud.band"),
			"18.20d: 离开 S3 后 S1 恢复绘制(实际 [" .. slotSig20() .. "])")
		build({ combat = true, multi = 3 })
		paint20()
		ok(slotSig20() ~= "0.00,0.00,0.00", "18.20e: S2 下同样正常绘制(实际 [" .. slotSig20() .. "])")
		ex20.getRecommendationChain = prevChain20
		build({ combat = true })

		--[收尾: 全部桩与存档回到 §18 之前]
		for id, dens in pairs(muted18) do
			if HM18.modules[id] then HM18.modules[id].densities = dens end
		end
		GetTime = realGetTime18
		E18.getAOECount, E18.targetHpPct = real18.aoe, real18.hp
		_G.InCombatLockdown, _G.UnitAffectingCombat = real18.ict, real18.uac
		_G.UnitExists, _G.UnitCanAttack, _G.UnitIsDead = real18.exists, real18.canAttack, real18.dead
		_G.UnitHealth, _G.UnitHealthMax = real18.hpU, real18.hpM
		_G.UnitPower, _G.UnitPowerMax = real18.powU, real18.powM
		_G.UnitName, _G.UnitIsConnected = real18.name, real18.conn
		_G.HGD_getBuff = real18.buff
		_G.GetNumGroupMembers = prev18.group or function() return 0 end
		if APL18 then APL18.key = savedKey18 end
		gdb18.hudRoleLayout = prev18.role or "classic"
		gdb18.hudRoleOverride = prev18.ov or {}
		gdb18.hudDensity = prev18.den or "minimal"
		gdb18.hudAutoAdapt = prev18.auto ~= false
		gdb18.hideHud = prev18.hide == true
		if ui18.applyHudVisibility then ui18.applyHudVisibility() end
		HD18.reset(); HD18.sampleNow()
		HM18.refresh(true)
	end
end

-- ============================================================
-- §19 Adaptive HUD P3：版本化配置档（实施计划 §5.4）
--   口径: 只读 HudProfile 的 parse/preview/apply/capture/serialize 与 db 快照比对;
--   要覆盖: 版本不符拒绝且保留原配置 / 未知字段忽略 / 值域限幅 / 导入串不执行 Lua /
--           导出键集==恢复默认键集 / 空存档 applyDefaults 与注册表默认逐键一致 /
--           预览与取消不改 db / 导出→导入往返一致 / 模块独立开关真的挡住调度层.
--   负向可翻红点:
--     ① 版本校验(apply 忽略 ver 不匹配 → 19.1/19.1b 翻红);
--     ② 预览取消(preview 顺手写 db → 19.7b/19.7f 翻红).
-- ============================================================
do
	local HP19 = _G.HuaGuDuo and _G.HuaGuDuo.HudProfile
	local ui19 = _G.HuaGuDuo and _G.HuaGuDuo.UI
	local HM19 = _G.HuaGuDuo and _G.HuaGuDuo.HudManager
	local gdb19 = _G.HuaGuDuoDB
	local has19 = type(HP19) == "table" and type(HP19.parse) == "function"
		and type(HP19.preview) == "function" and type(HP19.apply) == "function"
		and type(HP19.capture) == "function" and type(HP19.serialize) == "function"
	ok(has19 and type(HP19.stage) == "function" and type(HP19.cancel) == "function"
		and type(HP19.commit) == "function" and type(HP19.moduleOn) == "function",
		"19.0: Core/HudProfile.lua 已加载并导出 parse/preview/apply/capture/serialize/stage/cancel/commit")
	if not (has19 and type(HP19.stage) == "function" and ui19 and gdb19) then
		ok(false, "19.0b: HudProfile/UI/db 任一缺失, §19 后续断言无法执行")
	else
		local function copyOne(t)
			local o = {}
			if type(t) == "table" then
				for k, v in pairs(t) do
					if type(v) == "table" then
						local inner = {}
						for k2, v2 in pairs(v) do inner[k2] = v2 end
						o[k] = inner
					else
						o[k] = v
					end
				end
			end
			return o
		end
		local function deepEq(a, b)
			if type(a) ~= type(b) then return false end
			if type(a) ~= "table" then return a == b end
			for k, v in pairs(a) do if not deepEq(v, b[k]) then return false end end
			for k in pairs(b) do if a[k] == nil then return false end end
			return true
		end
		local SC19 = { "hudDensity", "hudAutoAdapt", "hudRoleLayout", "scale", "hudSideScale", "hudAlpha" }
		local function snap19()
			local s = {
				modules = copyOne(gdb19.hudModules), roles = copyOne(gdb19.hudRoleOverride),
				stamp = copyOne(gdb19.hudProfile),
			}
			for _, k in ipairs(SC19) do s[k] = gdb19[k] end
			return s
		end
		local function snapEq19(a, b, skipStamp)
			for _, k in ipairs(SC19) do
				if a[k] ~= b[k] then return false, k .. "(" .. tostring(a[k]) .. "→" .. tostring(b[k]) .. ")" end
			end
			if not deepEq(a.modules, b.modules) then return false, "hudModules" end
			if not deepEq(a.roles, b.roles) then return false, "hudRoleOverride" end
			if not skipStamp and not deepEq(a.stamp, b.stamp) then return false, "hudProfile" end
			return true, nil
		end
		local function applyStr(s)
			local p = HP19.parse(s)
			if type(p) ~= "table" then return false, { reason = "parse" } end
			return HP19.apply(p, gdb19)
		end

		-- 起点: HUD 可见 + classic 默认, 之后再逐项断言
		gdb19.enabled, gdb19.showIcon, gdb19.hideHud = true, true, false
		gdb19.hudDensity, gdb19.hudAutoAdapt, gdb19.hudRoleLayout = "minimal", true, "classic"
		gdb19.scale, gdb19.hudSideScale, gdb19.hudAlpha = 1, 0.75, 1
		gdb19.hudModules, gdb19.hudRoleOverride, gdb19.hudProfile = {}, {}, {}
		if ui19.applyHudVisibility then ui19.applyHudVisibility() end
		if HM19 and HM19.refresh then HM19.refresh(true) end

		-- 19.1 版本不符: 整份拒绝, 原配置一字不动(含版本戳)
		applyStr("HGDP1 ver=1 density=assist alpha=0.55")
		local base1 = snap19()
		local ok1, rep1 = applyStr("HGDP1 ver=99 density=minimal alpha=0.3")
		ok(ok1 == false and rep1 and rep1.reason == "version",
			"19.1: 版本不符整份拒绝(实际 ok=" .. tostring(ok1) .. ", reason="
			.. tostring(rep1 and rep1.reason) .. ")")
		local same1, why1 = snapEq19(snap19(), base1)
		ok(same1, "19.1b: 版本不符后保留原配置(首个差异 " .. tostring(why1) .. ")")
		local pv1 = HP19.preview("HGDP1 ver=99 density=minimal", gdb19)
		ok(pv1.ok == false and pv1.reason == "version", "19.1c: 预览阶段就拒绝版本不符")
		ok(HP19.VERSION ~= nil and ui19.CONFIG_VERSION == 30,
			"19.1d: 配置档版本独立于 CONFIG_VERSION(未改 " .. tostring(ui19.CONFIG_VERSION) .. ")")

		-- 19.2 未知字段安全忽略, 合法字段照常生效
		local p2, rep2 = HP19.parse("HGDP1 ver=1 density=standard ghostField=1 "
			.. "modules.hud.ghost=false roles.NOT_A_SPEC=tank specs.NOPE:X.modules.hud.aura=false")
		ok(type(p2) == "table", "19.2: 含未知字段的串仍可解析(不报错)")
		local ok2, repApp2 = HP19.apply(p2, gdb19)
		ok(ok2 == true and gdb19.hudDensity == "standard",
			"19.2b: 未知字段不影响合法字段(density=standard)")
		ok(repApp2 and type(repApp2.ignored) == "table" and #repApp2.ignored >= 3,
			"19.2c: 未知字段逐条记入应用报告(实际 "
			.. tostring(repApp2 and repApp2.ignored and #repApp2.ignored) .. ")")
		local gm19 = type(gdb19.hudModules) == "table" and gdb19.hudModules["*"] or {}
		ok(type(gm19) == "table" and gm19["hud.ghost"] == nil, "19.2d: 未知模块 id 不写入存档")
		ok(gdb19.hudRoleOverride["NOT_A_SPEC"] == nil, "19.2e: 非法专精键不写入职责覆盖")

		-- 19.3 值域: 数值限幅(复用注册表 min/max) + 非法枚举不落盘
		applyStr("HGDP1 ver=1 density=standard alpha=5 sideScale=0.01 scale=99")
		ok(gdb19.hudAlpha == 1.0 and gdb19.hudSideScale == 0.5 and gdb19.scale == 3.0,
			string.format("19.3: 超界值按注册表 min/max 限幅(alpha=%s side=%s scale=%s)",
				tostring(gdb19.hudAlpha), tostring(gdb19.hudSideScale), tostring(gdb19.scale)))
		ok(gdb19.hudDensity == "standard", "19.3b: 合法枚举照常生效")
		local pv3 = HP19.preview("HGDP1 ver=1 alpha=5", gdb19)
		ok(pv3.ok == true and type(pv3.clamped) == "table" and #pv3.clamped >= 1,
			"19.3c: 预览报告标出被限幅的字段")
		local keep3 = gdb19.hudDensity
		local ok3 = applyStr("HGDP1 ver=1 density=impossible")
		ok(ok3 == true and gdb19.hudDensity == keep3, "19.3d: 非法枚举值不落盘(保留原配置)")

		-- 19.4 导入串是纯文本: 不执行任何 Lua
		_G.__HGD_P3_PWNED = nil
		local okEvil, p4 = pcall(HP19.parse,
			"HGDP1 ver=1 density=minimal evil=os.exit(9) x=_G.__HGD_P3_PWNED=1 return os")
		ok(okEvil and type(p4) == "table", "19.4: 含 Lua 片段的串按纯文本解析(不报错/不执行)")
		ok(_G.__HGD_P3_PWNED == nil, "19.4b: 导入串不执行任何 Lua(标记仍为 nil)")
		local okApply4 = pcall(HP19.apply, p4, gdb19)
		ok(okApply4 and _G.__HGD_P3_PWNED == nil, "19.4c: 应用含 Lua 片段的串也不执行(仅合法字段生效)")
		local bad4 = HP19.parse("return function() _G.__HGD_P3_PWNED=1 end")
		ok(bad4 == nil, "19.4d: 非配置档格式(无 HGDP1 头)直接拒绝")
		ok(_G.__HGD_P3_PWNED == nil, "19.4e: 拒绝路径同样不执行 Lua")

		-- 19.5 导出键集 == 恢复默认键集; 配置档 map 不进平铺设置串
		local function sameSet19(a, b)
			if #a ~= #b then return false end
			local m = {}
			for _, k in ipairs(a) do m[k] = (m[k] or 0) + 1 end
			for _, k in ipairs(b) do
				if not m[k] or m[k] == 0 then return false end
				m[k] = m[k] - 1
			end
			return true
		end
		local exportKeys19, resetKeys19 = {}, {}
		for _, e in ipairs(SET11.keys) do
			if e.export then exportKeys19[#exportKeys19 + 1] = e.key end
			if e.reset and e.group == "setting" then resetKeys19[#resetKeys19 + 1] = e.key end
		end
		ok(sameSet19(exportKeys19, resetKeys19),
			"19.5: 导出键集 == 恢复默认键集(" .. #exportKeys19 .. " 项)")
		local flat19 = ui19.settingsExportString and ui19.settingsExportString() or ""
		ok(not flat19:find("hudModules", 1, true) and not flat19:find("hudProfile", 1, true)
			and not flat19:find("=table", 1, true),
			"19.5b: 配置档 map 键不进平铺导出串(无 hudModules/hudProfile/=table)")

		-- 19.6 空存档 applyDefaults 与注册表默认逐键一致 + 新键登记
		local fresh19 = {}
		ui19.applyDefaults(fresh19)
		local bad19 = {}
		for _, e in ipairs(SET11.keys) do
			if e.group == "setting" and e.kind ~= "map" and e.def ~= SET11.unset and e.def ~= nil then
				if fresh19[e.key] ~= e.def then bad19[#bad19 + 1] = e.key end
			end
		end
		ok(#bad19 == 0, "19.6: 空存档 applyDefaults 与注册表默认逐键一致"
			.. (#bad19 == 0 and "" or ("(不一致: " .. table.concat(bad19, ",") .. ")")))
		ok(type(fresh19.hudModules) == "table" and type(fresh19.hudProfile) == "table",
			"19.6b: 新增 map 键在空存档里被补成表")
		ok(SET11.fields and SET11.fields.hudModules == "map" and SET11.fields.hudProfile == "map",
			"19.6c: 新增键已登记注册表(kind=map)")
		local sp19 = {}
		for _, e in ipairs(SET11.keys) do sp19[e.key] = e.spage end
		ok(sp19.hudModules == 3 and sp19.hudProfile == 3, "19.6d: 新增键落在 HUD 页(spage=3)")

		-- 19.7 预览/取消不落盘; 只有 commit 才写入
		applyStr("HGDP1 ver=1 density=minimal alpha=1")
		gdb19.hudModules = {}
		local base7 = snap19()
		local pv7 = HP19.preview("HGDP1 ver=1 density=assist alpha=0.4 modules.hud.aura=false", gdb19)
		ok(pv7.ok == true and type(pv7.changes) == "table" and #pv7.changes >= 3,
			"19.7: 预览返回变更清单(实际 " .. tostring(pv7.changes and #pv7.changes) .. " 项)")
		local same7, why7 = snapEq19(snap19(), base7)
		ok(same7, "19.7b: 预览不改 db(首个差异 " .. tostring(why7) .. ")")
		local st7 = HP19.stage("HGDP1 ver=1 density=assist", gdb19)
		ok(type(st7) == "table" and st7.ok == true and HP19.pending() ~= nil,
			"19.7c: stage 暂存预览(命令两步式)")
		local same7b, why7b = snapEq19(snap19(), base7)
		ok(same7b, "19.7d: 暂存仍不落盘(首个差异 " .. tostring(why7b) .. ")")
		ok(HP19.cancel() == true and HP19.pending() == nil, "19.7e: cancel 清空暂存")
		local same7c, why7c = snapEq19(snap19(), base7)
		ok(same7c, "19.7f: 取消后 db 与预览前逐键一致(首个差异 " .. tostring(why7c) .. ")")
		HP19.stage("HGDP1 ver=1 density=assist", gdb19)
		local okc7 = HP19.commit(gdb19)
		ok(okc7 == true and gdb19.hudDensity == "assist" and HP19.pending() == nil,
			"19.7g: commit 才真正写入, 并清空暂存")

		-- 19.8 导出 → 导入 往返一致(含按专精模块覆盖与职责覆盖)
		applyStr("HGDP1 ver=1 density=standard alpha=0.8")
		gdb19.hudModules = { ["*"] = { ["hud.aura"] = false }, ["MAGE:FIRE"] = { ["hud.cast"] = false } }
		gdb19.hudRoleOverride = { ["DRUID:FERAL"] = "tank" }
		local base8 = snap19()
		local str8 = HP19.serialize(HP19.capture(gdb19))
		ok(type(str8) == "string" and str8:match("^HGDP1 ") ~= nil,
			"19.8: 导出串带格式头 HGDP1(" .. tostring(type(str8) == "string" and #str8 or -1) .. " 字节)")
		ok(not str8:find("loadstring", 1, true) and not str8:find("function", 1, true),
			"19.8b: 导出串是 k=v 纯文本(无 loadstring/function)")
		applyStr("HGDP1 ver=1 density=minimal alpha=0.35")
		gdb19.hudModules, gdb19.hudRoleOverride = {}, {}
		local ok8 = applyStr(str8)
		local same8, why8 = snapEq19(snap19(), base8, true)
		ok(ok8 == true and same8, "19.8c: 导出→导入往返一致(首个差异 " .. tostring(why8) .. ")")
		ok(gdb19.hudModules["MAGE:FIRE"] and gdb19.hudModules["MAGE:FIRE"]["hud.cast"] == false,
			"19.8d: 按专精的模块覆盖随配置档往返")
		ok(gdb19.hudRoleOverride["DRUID:FERAL"] == "tank", "19.8e: 职责覆盖随配置档往返")

		-- 19.9 版本戳 + 模块独立开关真的挡住调度层
		local ok9 = applyStr("HGDP1 ver=1 density=standard")
		ok(ok9 == true and type(gdb19.hudProfile) == "table" and gdb19.hudProfile.version == HP19.VERSION,
			"19.9: 应用后写入版本戳(db.hudProfile.version == " .. tostring(HP19.VERSION) .. ")")
		if HM19 and type(HM19.register) == "function" then
			local savedMods19 = gdb19.hudModules
			HM19.register("t19.switch", {
				priority = 1, category = "test", displayGroup = "aux", temp = true,
				densities = { "minimal", "standard", "assist" },
				Show = function() end, Hide = function() end,
			})
			local function active19(id)
				for i = 1, #(HM19.active or {}) do if HM19.active[i] == id then return true end end
				return false
			end
			gdb19.hudModules = { ["*"] = {} }
			if HM19.refresh then HM19.refresh(true) end
			local on19 = active19("t19.switch")
			gdb19.hudModules = { ["*"] = { ["t19.switch"] = false } }
			if HM19.refresh then HM19.refresh(true) end
			local off19 = active19("t19.switch")
			ok(on19 == true and off19 == false,
				"19.9b: 模块独立开关让调度层不再显示该模块(开=" .. tostring(on19)
				.. "/关=" .. tostring(off19) .. ")")
			ok(HP19.moduleOn("t19.switch", gdb19) == false and HP19.moduleOn("hud.band", gdb19) == true,
				"19.9c: moduleOn 只对显式关闭的模块返回 false")

			-- 19.9d P3 模块开关 × R1 重绘门: 两套门必须叠加(显式关闭优先), 不是二选一.
			-- 场景 S1(正常绘制)下把 hud.band 显式关掉, 连续 3 拍 0.05s 显示循环后槽位仍为空,
			-- 且 HudManager.bandContentAllowed() 必须回答 false(重绘门也被关闭门压住).
			local HD19 = _G.HuaGuDuo.HudData
			local E19 = _G.HuaGuDuo.Engine
			local ex19 = _G.HuaGuDuo.Executor
			local hb19 = ui19.hudBand
			local function slotSig19()
				local t = {}
				for i = 1, (hb19 and hb19.total or 3) do
					t[#t + 1] = string.format("%.2f", (hb19 and hb19.slotAlpha(i)) or 0)
				end
				return table.concat(t, ",")
			end
			local prev19 = {
				ict = _G.InCombatLockdown, uac = _G.UnitAffectingCombat,
				hp = E19.targetHpPct, aoe = E19.getAOECount,
				chain = ex19.getRecommendationChain, last = ex19.lastSpellID,
			}
			local function buildS19(combat)
				_G.InCombatLockdown = function() return combat == true end
				_G.UnitAffectingCombat = function() return combat == true end
				E19.targetHpPct = function() return 80 end
				E19.getAOECount = function() return 1 end
				HD19.reset(); HD19.sampleNow(); HM19.refresh(true)
			end
			local function paint19(id)
				ex19.lastSpellID, ex19.lastMacro, ex19._displayPos = id, nil, nil
				ui19.refreshNow()
			end
			gdb19.showIcon, gdb19.hideHud = true, false
			if ui19.applyHudVisibility then ui19.applyHudVisibility() end
			ex19.getRecommendationChain = function()
				return { { id = 133, icon = "Interface\\Icons\\Spell_Fire_FlameBolt", name = "火球术" } }
			end
			gdb19.hudModules = { ["*"] = {} }
			buildS19(true)
			paint19(133)
			local sigOn19 = slotSig19()
			gdb19.hudModules = { ["*"] = { ["hud.band"] = false } }
			HM19.refresh(true)
			for _ = 1, 3 do paint19(116) end
			local allowOff19 = HM19.bandContentAllowed and HM19.bandContentAllowed()
			local sigOff19 = slotSig19()
			ok(sigOn19 ~= "0.00,0.00,0.00" and sigOff19 == "0.00,0.00,0.00" and allowOff19 == false,
				"19.9d: 显式关闭 band 时 R1 重绘门同样拒绝(开=[" .. sigOn19 .. "] 关=[" .. sigOff19
				.. "] bandContentAllowed=" .. tostring(allowOff19) .. ")")
			ex19.getRecommendationChain = prev19.chain
			ex19.lastSpellID = prev19.last
			_G.InCombatLockdown, _G.UnitAffectingCombat = prev19.ict, prev19.uac
			E19.targetHpPct, E19.getAOECount = prev19.hp, prev19.aoe
			HD19.reset(); HD19.sampleNow(); HM19.refresh(true)

			local m19 = HM19.modules and HM19.modules["t19.switch"]
			if m19 then m19.densities = {} end
			gdb19.hudModules = savedMods19
			if HM19.refresh then HM19.refresh(true) end
		end

		-- 19.10 面板与命令入口(源码级: 只追加, 不重排 PAGES)
		local s6src = io.open(here .. "/UI/Settings6.lua", "rb")
		local s6body = s6src and (s6src:read("*a") or "") or ""
		if s6src then s6src:close() end
		local wired19 = s6body:find("profileImport", 1, true) and s6body:find("profileExport", 1, true)
			and s6body:find("addModuleBool", 1, true)
		ok(wired19 ~= nil, "19.10: 设置面板已追加模块开关 + 配置档导入/导出入口")
		ok(s6body:find("legacyPageMap = LEGACY_TO_NEW", 1, true) ~= nil
			and s6body:find('{ id = 5, label = "高级与诊断"', 1, true) ~= nil,
			"19.10b: PAGES/折叠结构未被重排(仍是五页)")
		local uisrc19 = io.open(here .. "/UI/UI.lua", "rb")
		local uibody19 = uisrc19 and (uisrc19:read("*a") or "") or ""
		if uisrc19 then uisrc19:close() end
		ok(uibody19:find('msg == "profile"', 1, true) ~= nil,
			"19.10c: 命令入口加在既有 /hgd 体系里(/hgd profile)")
		if slashFn then
			local realPrint19 = print
			local out19 = {}
			print = function(...)
				local t = {}
				for i = 1, select("#", ...) do t[i] = tostring(select(i, ...)) end
				out19[#out19 + 1] = table.concat(t, " ")
			end
			local baseCmd19 = snap19()
			local okA = pcall(slashFn, "profile")
			local okB = pcall(slashFn, "profile export")
			local okC = pcall(slashFn, "profile import HGDP1 ver=1 density=assist")
			local okD = pcall(slashFn, "profile cancel")
			print = realPrint19
			local txt19 = table.concat(out19, "\n")
			ok(okA and okB and okC and okD and txt19:find("配置档", 1, true) ~= nil
				and txt19:find("HGDP1", 1, true) ~= nil,
				"19.10d: /hgd profile 子命令可执行且输出配置档串")
			local sameCmd19, whyCmd19 = snapEq19(snap19(), baseCmd19)
			ok(sameCmd19, "19.10e: 命令导入只预览(未 apply, db 不变; 首个差异 "
				.. tostring(whyCmd19) .. ")")
		end

		-- 19.11 D1: 导出串必须能被自己导入(全关也不能撞 MAX_LEN);
		-- 旧 MAX_LEN=4096 时"每专精关 3 个模块"就 4874 字、全关 9593 字, 会被自家 parse 以 too-long 拒.
		local sr19 = io.open(here .. "/Data/SpecRole.lua", "rb")
		local srsrc19 = sr19 and (sr19:read("*a") or "") or ""
		if sr19 then sr19:close() end
		local specKeys19, seen19 = {}, {}
		local SR19 = _G.HuaGuDuo.SpecRole
		for k in srsrc19:gmatch('byKey%["([%u_]+:[%u_]+)"%]') do
			if not seen19[k] and SR19 and SR19.get(k) ~= nil then
				seen19[k] = true; specKeys19[#specKeys19 + 1] = k
			end
		end
		table.sort(specKeys19)
		local allOff19 = { version = HP19.VERSION, density = "standard", adaptive = true,
			global = { roleLayout = "classic", scale = 1, sideScale = 0.75, alpha = 1, modules = {} },
			roles = {}, specs = {} }
		for _, id in ipairs(HP19.MODULES) do allOff19.global.modules[id] = false end
		for _, key in ipairs(specKeys19) do
			local inner = {}
			for _, id in ipairs(HP19.MODULES) do inner[id] = false end
			allOff19.specs[key] = { modules = inner }
		end
		local allOffStr19 = HP19.serialize(allOff19)
		ok(#specKeys19 >= 20 and #allOffStr19 > 4096 and #allOffStr19 <= HP19.MAX_LEN,
			"19.11: 全关导出串在 MAX_LEN 内(专精 " .. #specKeys19 .. " 个, 串长 "
			.. #allOffStr19 .. ", 上限 " .. tostring(HP19.MAX_LEN) .. ")")
		local pvAll19 = HP19.preview(allOffStr19, gdb19)
		ok(pvAll19.ok == true and #(pvAll19.ignored or {}) == 0 and #(pvAll19.rejected or {}) == 0,
			"19.11b: 全关导出能被自己导入且零忽略零拒绝(实际 ok=" .. tostring(pvAll19.ok)
			.. " ignored=" .. tostring(#(pvAll19.ignored or {}))
			.. (pvAll19.ignored and pvAll19.ignored[1] and ("[" .. tostring(pvAll19.ignored[1]) .. "]") or "")
			.. " rejected=" .. tostring(#(pvAll19.rejected or {})) .. ")")
		local okAll19, repAll19 = HP19.apply(pvAll19.profile, gdb19)
		ok(okAll19 == true and HP19.moduleOn("hud.band", gdb19) == false
			and HP19.moduleOn("hud.resource", gdb19) == false,
			"19.11c: 全关应用成功且模块确实关闭(applied="
			.. tostring(repAll19 and repAll19.applied) .. ")")
		local tooLong19 = "HGDP1 ver=1 " .. string.rep("x", HP19.MAX_LEN + 1)
		local pvTL19 = HP19.preview(tooLong19, gdb19)
		ok(pvTL19.ok == false and pvTL19.reason == "too-long",
			"19.11d: 超过 MAX_LEN 仍以 too-long 拒绝(实际 " .. tostring(pvTL19.reason) .. ")")

		-- 19.12 D2: 未知字段/非法值必须出现在报告里(preview 与 apply 同口径), 不能静默吞掉.
		local mix19 = "HGDP1 ver=1 density=assist bogus=1 another_bad"
			.. " modules.WEIRD_ID=false modules.hud.band=false scale=abc roleLayout=weird"
		local pvMix19 = HP19.preview(mix19, gdb19)
		local ignMix19, rejMix19 = #(pvMix19.ignored or {}), #(pvMix19.rejected or {})
		ok(pvMix19.ok == true and ignMix19 == 3 and rejMix19 == 2,
			string.format("19.12: 预览报告未知 %d 条/拒绝 %d 条(期望 3/2)", ignMix19, rejMix19))
		local okMix19
		local repMix19
		HP19.stage(mix19, gdb19)
		okMix19, repMix19 = HP19.commit(gdb19)
		ok(okMix19 == true and #(repMix19.ignored or {}) == 3 and #(repMix19.rejected or {}) == 2,
			"19.12b: 暂存后 commit 的报告与预览同口径(未知 "
			.. tostring(#(repMix19.ignored or {})) .. " 条/拒绝 "
			.. tostring(#(repMix19.rejected or {})) .. " 条)")
		local pvBad19 = HP19.preview("HGDP1 ver=1 adaptive=yes", gdb19)
		ok(#(pvBad19.rejected or {}) == 1,
			"19.12c: 非法 bool 进 rejected(实际 " .. tostring(#(pvBad19.rejected or {})) .. " 条)")
		ok(s6body:find("#pv.rejected", 1, true) ~= nil and s6body:find("#pv.clamped", 1, true) ~= nil,
			"19.12d: 导入预览面板展示拒绝/限幅条数")


		-- 收尾: 恢复 §19 之前的 HUD 存档
		gdb19.hudDensity, gdb19.hudAutoAdapt, gdb19.hudRoleLayout = "minimal", true, "classic"
		gdb19.scale, gdb19.hudSideScale, gdb19.hudAlpha = 1, 0.75, 1
		gdb19.hudModules, gdb19.hudRoleOverride, gdb19.hudProfile = {}, {}, {}
		if ui19.applyHudVisibility then ui19.applyHudVisibility() end
		if HM19 and HM19.refresh then HM19.refresh(true) end
	end
end

-- ============================================================
-- §20 实机一键采集（feat/feedback-snapshot）
-- 断言口径（DESIGN.md §9 的自动化部分）：
--   250 加载期零动作（不建帧/不占 Trace）· 251 录制→停止的 schema 与 t 单调 ·
--   252 隐私（无玩家/目标名、无 GUID 特征）· 253 预算截断与环形上限 ·
--   254 全文分段（≤4000 且按 \n 切）· 255 剪贴板通道与"不得谎称已复制" ·
--   256 预览窗与二次复制 · 257 关闭态零帧零事件（含 logout/禁用清理）· 258 命令面
-- 只读消费：本节不点安全按钮、不施法、不选目标，只喂事件与推荐挂钩。
-- ============================================================
do
	local FB20 = _G.HuaGuDuo and _G.HuaGuDuo.Feedback
	ok(FB20 ~= nil, "20.0: Core/Feedback.lua 已加载并导出 HuaGuDuo.Feedback")
	if not FB20 then
		print("  （跳过 §20 其余断言：Feedback 模块缺失）")
	else
		--[只把事件喂给采集帧: 其它模块的 PLAYER_TALENT_UPDATE/UNIT_AURA 处理与本功能无关,
		-- 一起派发会把"采集帧是否真注册"这件事淹没在旁路副作用里。
		-- 注意: 同一事件可能有多个采集帧注册(主帧/脱战补弹帧), 必须全部派发, 否则会漏掉后者]
		local function fireFeedback(event, ...)
			local hits = 0
			local list = {}
			for _, w in ipairs(ALL) do list[#list + 1] = w end
			for _, w in ipairs(list) do
				if w._hgdFeedback and w._events and w._events[event]
					and w._scripts and type(w._scripts.OnEvent) == "function" then
					local okc, e = pcall(w._scripts.OnEvent, w, event, ...)
					if not okc then err("Feedback 帧事件 " .. event .. " 报错: " .. tostring(e)) end
					hits = hits + 1
				end
			end
			return hits > 0, hits
		end

		ok(type(FB20.start) == "function" and type(FB20.stop) == "function"
			and type(FB20.clear) == "function" and type(FB20.segments) == "function"
			and type(FB20.status) == "function" and type(FB20.copyText) == "function",
			"20.0b: 模块导出 start/stop/clear/segments/status/copyText")
		ok(type(FB20.isRecording) == "function" and FB20.isRecording() == false,
			"20.0c: 加载期不在录制态")
		ok(type(FB20.frameCount) == "function" and FB20.frameCount() == 0,
			"20.0d: 加载期零录制帧(实际 " .. tostring(FB20.frameCount and FB20.frameCount()) .. ")")
		ok(_G.HuaGuDuo.Trace == nil, "20.0e: 加载期未占用 HuaGuDuo.Trace（关闭态 if 直接短路）")

		-- ---- 20.1 开始采集: 帧/Trace/重复开始
		local okStart20, msgStart20 = FB20.start()
		ok(okStart20 == true, "20.1: 开始采集成功" .. (okStart20 and "" or ("（" .. tostring(msgStart20) .. "）")))
		ok(FB20.isRecording() == true, "20.1b: 状态=采集中")
		ok(FB20.frameCount() > 0, "20.1c: 录制期建立事件帧(" .. tostring(FB20.frameCount()) .. " 个)")
		local Trace20 = _G.HuaGuDuo.Trace
		ok(type(Trace20) == "table" and type(Trace20.decide) == "function"
			and type(Trace20.cast) == "function",
			"20.1d: 推荐挂既有 HuaGuDuo.Trace(cast 保留空实现, 防止 Executor 直接调空)")
		local again20, whyAgain20 = FB20.start()
		ok(again20 == false, "20.1e: 重复开始被拒(" .. tostring(whyAgain20) .. ")")

		-- ---- 20.2 九类事件: 推荐/施放/光环/专精/载具/战斗 + 1Hz 采样(资源/目标/HUD)
		local ex20 = _G.HuaGuDuo.Executor
		local APL20 = _G.HuaGuDuo.APL
		local oldKey20 = APL20 and APL20.key
		local oldName20 = APL20 and APL20.Name
		ex20._displayPos = 7
		Trace20.decide(116)
		--[施放改为自建帧: 走真实 UNIT_SPELLCAST_* 事件, 不再依赖 Trace.cast]
		ok(fireFeedback("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-guid-1", 116),
			"20.2a: 施放成功事件命中采集帧")
		ex20._displayPos = 9
		Trace20.decide(133)
		ok(fireFeedback("UNIT_SPELLCAST_START", "player", "寒冰箭", nil, nil, 133),
			"20.2a2: 读条开始事件命中采集帧(casting)")
		--[失败回执: CLEU 的 SPELL_CAST_FAILED, 只认本人 GUID]
		local pguid20 = (type(UnitGUID) == "function") and UnitGUID("player") or "0x1"
		fireFeedback("COMBAT_LOG_EVENT_UNFILTERED", 1000, "SPELL_CAST_FAILED", false,
			pguid20, "X", 0, 0, "", "", 0, 0, 133)

		--[光环: 只替换取数函数(四端布局仍由 Compat.AuraScan 归一), 事件走采集帧真实注册]
		local Compat20 = _G.HuaGuDuo.Compat
		local realScan20 = Compat20.AuraScan
		Compat20.AuraScan = function(unit, i, isDebuff)
			if unit == "player" and i == 1 and not isDebuff then
				return "奥术强化", "Interface\\Icons\\Spell_Holy_MagicalSentry", 2, nil,
					10, (GetTime() + 8), "player", false, false, 12042
			end
			return nil
		end
		local auraHit20 = fireFeedback("UNIT_AURA", "player")
		Compat20.AuraScan = realScan20
		ok(auraHit20 == true, "20.2: UNIT_AURA 事件命中采集帧")

		if APL20 and oldKey20 then
			APL20.key = (oldKey20 == "MAGE:ARCANE") and "MAGE:FROST" or "MAGE:ARCANE"
			APL20.Name = "采集测试专精"
		end
		ok(fireFeedback("PLAYER_TALENT_UPDATE") == true, "20.2b: 专精切换事件命中采集帧")

		local vehicle20 = _G.HuaGuDuo.Compat.Caps.VehicleAPI == true
		if vehicle20 then
			_G.__vehicleIn = true
			ok(fireFeedback("UNIT_ENTERED_VEHICLE", "player") == true, "20.2c: 载具进入事件命中采集帧")
			_G.__vehicleIn = false
			fireFeedback("UNIT_EXITED_VEHICLE", "player")
		end

		ok(fireFeedback("PLAYER_REGEN_DISABLED") == true, "20.2d: 进战斗事件命中采集帧")
		fireFeedback("PLAYER_REGEN_ENABLED")
		FB20.sampleNow()

		-- ---- 20.3 停止: 帧销毁 / Trace 复原 / 结果非空
		local okStop20, resStop20 = FB20.stop("user_stop")
		ok(okStop20 == true and type(resStop20) == "table", "20.3: 停止产出结果表")
		ok(FB20.isRecording() == false, "20.3b: 停止后状态=未录制")
		ok(FB20.frameCount() == 0, "20.3c: 停止后录制帧全部销毁(实际 " .. tostring(FB20.frameCount()) .. ")")
		ok(_G.HuaGuDuo.Trace == nil, "20.3d: 停止后 HuaGuDuo.Trace 复原为 nil")
		ex20._displayPos = nil
		if APL20 then APL20.key, APL20.Name = oldKey20, oldName20 end

		-- ---- 20.4 schema: 头部字段 / 尾行 X / 行格式 / t 单调 / n=事件数
		local text20 = FB20.text()
		ok(type(text20) == "string" and #text20 > 0, "20.4: 产出文本(" .. tostring(text20 and #text20) .. " 字符)")
		local lines20 = {}
		for ln in (text20 or ""):gmatch("[^\n]+") do lines20[#lines20 + 1] = ln end
		local head20 = lines20[1] or ""
		ok(head20:sub(1, 10) == "HGD-FB v=1", "20.4a: 首行是 HGD-FB 头(" .. head20:sub(1, 20) .. ")")
		for _, k20 in ipairs({ " v=1", " addon=", " iface=", " flavor=", " proj=", " spec=",
			" specname=", " apl=", " rec=", " clip=", " date=", " dur=", " n=", " drop=",
			" truncated=", " kept_from=" }) do
			ok(head20:find(k20, 1, true) ~= nil, "20.4b: 头部含" .. k20)
		end
		local byTag20, badLine20, nEvents20, lastT20 = {}, nil, 0, -1
		for i = 2, #lines20 - 1 do
			local tag20, rest20 = lines20[i]:match("^(%u) (.+)$")
			if not tag20 or not rest20:match("^t=%d+%.%d%d ") then
				badLine20 = lines20[i]
			else
				nEvents20 = nEvents20 + 1
				byTag20[tag20] = (byTag20[tag20] or 0) + 1
				local t20 = tonumber(rest20:match("^t=(%d+%.%d%d)"))
				if t20 and t20 < lastT20 then badLine20 = lines20[i] end
				if t20 then lastT20 = t20 end
			end
			if #lines20[i] > 240 then badLine20 = lines20[i] end
		end
		ok(badLine20 == nil, "20.4c: 事件行格式合法(t 两位小数单调/单行≤240)" .. (badLine20 and ("：" .. badLine20) or ""))
		local nHead20 = tonumber(head20:match(" n=(%d+)"))
		ok(nHead20 == nEvents20, "20.4d: 头部 n=事件行数(" .. tostring(nHead20) .. "/" .. nEvents20 .. ")")
		local lastLine20 = lines20[#lines20] or ""
		ok(lastLine20:sub(1, 2) == "X " and lastLine20:find("reason=user_stop", 1, true) ~= nil,
			"20.4e: 尾行 X 汇总且 reason=user_stop")
		for _, tag20 in ipairs({ "R", "C", "A", "P", "T", "E", "H" }) do
			ok((byTag20[tag20] or 0) > 0, "20.4f: 采集到 " .. tag20 .. " 行(" .. (byTag20[tag20] or 0) .. ")")
		end
		if APL20 and oldKey20 then
			ok((byTag20.S or 0) > 0, "20.4g: 专精切换写出 S 行(" .. (byTag20.S or 0) .. ")")
		end
		if vehicle20 then
			ok((byTag20.V or 0) >= 2, "20.4h: 载具进写出 V in=1/0(" .. (byTag20.V or 0) .. ")")
		end

		-- ---- 20.5 隐私: 不含玩家/目标名与 GUID 特征; 字符串剔除替换为 <me>/<target>
		--[名字从桩真实取, 不写死: 前面章节可能已改过 UnitName 返回值]
		local pName20 = (type(UnitName) == "function") and UnitName("player") or nil
		local tName20 = (type(UnitName) == "function") and UnitName("target") or nil
		ok(type(pName20) == "string" and pName20 ~= "" and text20:find(pName20, 1, true) == nil,
			"20.5: 产物不含玩家名字面值(" .. tostring(pName20) .. ")")
		ok(type(tName20) == "string" and tName20 ~= "" and text20:find(tName20, 1, true) == nil,
			"20.5a: 产物不含目标名字面值(" .. tostring(tName20) .. ")")
		ok(text20:find("%d%d%d%d%d%d%d%d%d%d%d") == nil, "20.5b: 产物不含 11 位以上连续数字(GUID 特征)")
		FB20.start()
		FB20.add("C", { id = 116, name = tostring(pName20) .. "的奥术智慧", st = "success" })
		FB20.add("A", { u = "target", name = tostring(tName20) .. "的印记", kind = "debuff", st = 1, rem = 3.5 })
		FB20.stop("user_stop")
		local text20b = FB20.text() or ""
		ok(text20b:find(tostring(pName20), 1, true) == nil and text20b:find("<me>", 1, true) ~= nil,
			"20.5c: 技能名里的玩家名替换为 <me>")
		ok(text20b:find(tostring(tName20), 1, true) == nil and text20b:find("<target>", 1, true) ~= nil,
			"20.5d: 光环名里的目标名替换为 <target>")

		-- ---- 20.5e Trace 被其它消费者占用: 不抢占、施放不丢、停止不误清
		do
			local foreign20 = { owner = "ForeignConsumer", decide = function() end, cast = function() end }
			_G.HuaGuDuo.Trace = foreign20
			FB20.start()
			ok(_G.HuaGuDuo.Trace == foreign20, "20.5e: Trace 被占时不抢占(仍是外部 sink)")
			fireFeedback("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-guid-2", 116)
			FB20.stop("user_stop", true)
			local tA20 = FB20.text() or ""
			ok(tA20:find("\nC ", 1, true) ~= nil, "20.5f: Trace 被占时施放 C 行仍由自建帧记录")
			ok(tA20:find("rec=poll", 1, true) ~= nil, "20.5g: 推荐通道被占 → 头部如实写 rec=poll")
			ok(_G.HuaGuDuo.Trace == foreign20, "20.5h: 停止不误清别人的 Trace")
			_G.HuaGuDuo.Trace = nil
		end

		-- ---- 20.5i 推荐通道 3 秒零条 → 自检降级 rec=poll, 并轮询 lastSpellID 自愈
		do
			local realGT20 = GetTime
			local clock20 = 7000
			GetTime = function() return clock20 end
			local lastID20 = ex20.lastSpellID
			FB20.start()
			local tick20
			for _, w in ipairs(ALL) do
				if w._hgdFeedback and w._scripts and type(w._scripts.OnUpdate) == "function" then
					tick20 = w._scripts.OnUpdate
				end
			end
			ok(tick20 ~= nil, "20.5i: 录制期存在 1 Hz 采样帧 OnUpdate")
			clock20 = clock20 + 3.2
			ex20.lastSpellID = 133
			if tick20 then pcall(tick20, nil, 1.0) end
			clock20 = clock20 + 0.2
			if tick20 then pcall(tick20, nil, 0.2) end
			FB20.stop("user_stop", true)
			ex20.lastSpellID = lastID20
			GetTime = realGT20
			local tB20 = FB20.text() or ""
			ok(tB20:find("rec=poll", 1, true) ~= nil, "20.5j: 3 秒零推荐自检降级 rec=poll")
			ok(tB20:find("id=133", 1, true) ~= nil, "20.5k: poll 轮询补上推荐 R 行(id=133)")
		end

		-- ---- 20.5l 无目标降级: T 行只写 ex=0, 不写 lvl/cls/hp/dist
		do
			local realUE20 = _G.UnitExists
			_G.UnitExists = function(u) return u == "player" end
			FB20.start()
			FB20.sampleNow()
			FB20.stop("user_stop", true)
			_G.UnitExists = realUE20
			local tC20 = FB20.text() or ""
			local tLine20 = tC20:match("\nT ([^\n]+)") or ""
			ok(tLine20:find("ex=0", 1, true) ~= nil and tLine20:find("lvl=", 1, true) == nil
				and tLine20:find("cls=", 1, true) == nil and tLine20:find("hp=", 1, true) == nil
				and tLine20:find("dist=", 1, true) == nil,
				"20.5l: 无目标时 T 行降级 ex=0(" .. tLine20 .. ")")
		end

		-- ---- 20.6 预算上限: 全文 ≤12000 且尾行 truncated=1 drop>0
		--[预算: 把每类环形上限灌满(940 条长名事件)才能越过 48000; 时间用假钟推进,
		-- 这样头部 kept_from/dur 有意义(冻结时钟下全为 0)]
		local realGT20a = GetTime
		local clock20a = 1000
		GetTime = function() return clock20a end
		FB20.start()
		for i20 = 1, 300 do
			clock20a = clock20a + 0.1
			FB20.add("R", { id = 8000000 + i20, name = string.rep("测", 30), row = i20,
				src = "burst", gcd = 1500 })
		end
		for i20 = 1, 200 do
			clock20a = clock20a + 0.1
			FB20.add("C", { id = 8000100 + i20, name = string.rep("试", 30), st = "success" })
		end
		for i20 = 1, 200 do
			clock20a = clock20a + 0.1
			FB20.add("A", { u = "player", name = string.rep("光", 30), kind = "buff", st = 1, rem = 5 })
		end
		for i20 = 1, 120 do
			clock20a = clock20a + 0.1
			FB20.add("P", { pt = 0, cur = 50, max = 100, pct = 50 })
			FB20.add("T", { ex = 1, lvl = 80, cls = "elite", hp = 90.0, dist = 2 })
		end
		FB20.stop("user_stop")
		GetTime = realGT20a
		local text20c = FB20.text() or ""
		ok(#text20c <= FB20.MAX_CHARS, "20.6: 全文≤" .. tostring(FB20.MAX_CHARS) .. " 字符(实际 " .. #text20c .. ")")
		local xLine20 = text20c:match("([^\n]+)$") or ""
		ok(xLine20:sub(1, 2) == "X " and xLine20:find("truncated=1", 1, true) ~= nil
			and (tonumber(xLine20:match("drop=(%d+)")) or 0) > 0,
			"20.6b: 超预算尾行汇总 truncated=1 drop>0（" .. xLine20 .. "）")
		local longest20 = 0
		for ln in text20c:gmatch("[^\n]+") do longest20 = math.max(longest20, #ln) end
		ok(longest20 <= 240, "20.6c: 截断后单行仍≤240(实际 " .. longest20 .. ")")
		--[N-d1: 头部必须能让读者知道"这是什么时间窗": truncated=1 + kept_from=窗口起点,
		-- 面板据此提示"仅保留最近 X 秒"(X = dur - kept_from)]
		local head20c = text20c:match("^([^\n]+)") or ""
		local keptFrom20 = tonumber(head20c:match("kept_from=(%d+%.%d)"))
		local dur20c = tonumber(head20c:match("dur=(%d+%.%d)"))
		ok(head20c:find("truncated=1", 1, true) ~= nil and head20c:find(" kept_from=", 1, true) ~= nil,
			"20.6f: 头部写明 truncated=1 与 kept_from")
		ok(keptFrom20 and keptFrom20 > 0 and dur20c and dur20c > keptFrom20,
			"20.6g: kept_from 落在录制中段(kept_from=" .. tostring(keptFrom20)
			.. " dur=" .. tostring(dur20c) .. ")")
		local st20c = FB20.status() or {}
		ok(tonumber(st20c.truncated) == 1 and (tonumber(st20c.keptSecs) or 0) > 0,
			"20.6h: status 暴露 truncated/keptSecs(kept=" .. tostring(st20c.keptSecs) .. "s)")
		print(string.format("  · 20.6 实测: 满环长名 → %d 字符 / %d 段",
			#text20c, FB20.segmentCount()))

		-- 录制上限: 条数到顶自动停止(X reason=limit), 帧同时销毁
		ok(type(FB20.MAX_SECONDS) == "number" and FB20.MAX_SECONDS > 0
			and type(FB20.MAX_EVENTS) == "number" and FB20.MAX_EVENTS > 0,
			"20.6d: 声明时长/条数上限(" .. tostring(FB20.MAX_SECONDS) .. "s / " .. tostring(FB20.MAX_EVENTS) .. " 条)")
		local oldMaxE20 = FB20.MAX_EVENTS
		FB20.start()
		FB20.MAX_EVENTS = 3
		for i20 = 1, 4 do FB20.add("C", { id = i20, name = "测试", st = "success" }) end
		local limitHit20 = FB20.checkLimits()
		FB20.MAX_EVENTS = oldMaxE20
		ok(limitHit20 == "limit" and FB20.isRecording() == false and FB20.frameCount() == 0,
			"20.6e: 条数上限触发自动停止(" .. tostring(limitHit20) .. ")")
		local text20d = FB20.text() or ""
		ok(text20d:match("reason=limit") ~= nil, "20.6i: 上限自停的 X 行 reason=limit")

		-- ---- 20.7 全文分段: 按 \n 切、每段≤4000、拼回与原文一致
		local big20 = {}
		for i20 = 1, 260 do
			big20[i20] = string.format("C t=%.2f id=%d name=%s st=success", i20 * 0.01, i20,
				"测试技能" .. tostring(i20) .. string.rep("长", 8))
		end
		local bigText20 = table.concat(big20, "\n")
		ok(#bigText20 > FB20.SEG_CHARS, "20.7: 构造超长文本(" .. #bigText20 .. " > " .. tostring(FB20.SEG_CHARS) .. ")")
		local segs20 = FB20.splitSegments(bigText20, FB20.SEG_CHARS)
		local joined20, segMax20 = table.concat(segs20, "\n"), 0
		for _, s20 in ipairs(segs20) do segMax20 = math.max(segMax20, #s20) end
		ok(#segs20 >= 2, "20.7b: 超长文本切成多段(" .. #segs20 .. " 段)")
		ok(segMax20 <= FB20.SEG_CHARS, "20.7c: 每段≤" .. tostring(FB20.SEG_CHARS) .. "(实际 " .. segMax20 .. ")")
		ok(joined20 == bigText20, "20.7d: 分段拼回与原文一致(不丢不重)")
		local badSeg20 = nil
		for i20 = 2, #segs20 do
			if segs20[i20]:sub(1, 1) == " " or segs20[i20]:find("^t=") then badSeg20 = i20 end
		end
		ok(badSeg20 == nil, "20.7e: 段首不落在行中间")

		-- ---- 20.8 剪贴板: 候选 API → api; 缺失 → editbox; 任何路径不打印"已复制"
		local realPrint20 = print
		local out20 = {}
		print = function(...)
			local t20 = {}
			for i20 = 1, select("#", ...) do t20[i20] = tostring(select(i20, ...)) end
			out20[#out20 + 1] = table.concat(t20, " ")
		end
		local realClip20 = _G.SetClipboardText
		local clipGot20 = nil
		_G.SetClipboardText = function(t20) clipGot20 = t20 return true end
		local chApi20 = FB20.copyText("HGD-FB 通道自检")
		_G.SetClipboardText = realClip20
		local chEdit20 = FB20.copyText("HGD-FB 通道自检")
		print = realPrint20
		ok(chApi20 == "api" and clipGot20 == "HGD-FB 通道自检",
			"20.8: 探测到剪贴板接口即走 api 通道(实际 " .. tostring(chApi20) .. ")")
		ok(chEdit20 == "editbox", "20.8b: 无剪贴板接口回退 editbox(实际 " .. tostring(chEdit20) .. ")")
		local outStr20 = table.concat(out20, "\n")
		ok(outStr20:find("已复制", 1, true) == nil, "20.8c: 任何通道都不打印『已复制』(无 API 证据)")

		-- ---- 20.9 预览窗: 首段一致 / 二次复制每次重设并重新选中 / 按钮文案写 Ctrl+C
		local S620 = _G.HuaGuDuo.Settings6
		ok(type(S620) == "table" and type(S620.showFeedback) == "function",
			"20.9: Settings6 提供实机采集预览窗入口 showFeedback")
		FB20.start()
		FB20.add("C", { id = 116, name = "寒冰箭", st = "success" })
		FB20.stop("user_stop")
		local dlg20 = (S620 and type(S620.showFeedback) == "function") and S620.showFeedback() or nil
		ok(dlg20 ~= nil, "20.9b: 预览窗可打开")
		local fui20 = S620 and type(S620.feedbackUI) == "function" and S620.feedbackUI() or nil
		if fui20 and fui20.edit then
			ok(fui20.edit:GetText() == FB20.segment(1), "20.9c: 预览窗文本=当前段全文")
			local hlN20, setN20 = 0, 0
			fui20.edit.HighlightText = function(self) hlN20 = hlN20 + 1 return self end
			fui20.edit.SetText = function(self, v) setN20 = setN20 + 1 self._text = v return self end
			fui20.edit.SetFocus = function(self) return self end
			local realPrintCopy20 = print
			local outCopy20 = {}
			print = function(...)
				local t20 = {}
				for i20 = 1, select("#", ...) do t20[i20] = tostring(select(i20, ...)) end
				outCopy20[#outCopy20 + 1] = table.concat(t20, " ")
			end
			for _ = 1, 3 do
				if fui20.buttons and fui20.buttons.copy and fui20.buttons.copy.GetScript then
					local cb20 = fui20.buttons.copy:GetScript("OnClick")
					if cb20 then pcall(cb20, fui20.buttons.copy) end
				end
			end
			print = realPrintCopy20
			ok(setN20 == 3 and hlN20 == 3,
				"20.9d: 二次复制每次重设文本并重新选中(" .. setN20 .. " 次 SetText / " .. hlN20 .. " 次 HighlightText)")
			ok(table.concat(outCopy20, "\n"):find("已复制", 1, true) == nil,
				"20.9d2: 按钮复制的聊天提示同样不出现『已复制』")
			local copyLabel20 = fui20.buttons and fui20.buttons.copy and fui20.buttons.copy.text
				and tostring(fui20.buttons.copy.text:GetText()) or ""
			ok(copyLabel20:find("Ctrl%+C") ~= nil, "20.9e: 复制按钮文案写明 Ctrl+C(实际 " .. copyLabel20 .. ")")
			local statusTxt20 = tostring(fui20.status and fui20.status:GetText() or "")
			ok(statusTxt20:find("已复制", 1, true) == nil, "20.9f: 状态行不出现『已复制』")
			ok(statusTxt20:find("Ctrl%+C") ~= nil or statusTxt20:find("段", 1, true) ~= nil,
				"20.9g: 状态行给出段信息/操作提示(实际 " .. statusTxt20 .. ")")
		else
			ok(false, "20.9c: 预览窗未导出审计口 S6.feedbackUI()")
		end

		-- ---- 20.9h 文件通道: 预览窗入口不可用时落 db.feedbackExport（clip=file），不谎称已复制
		if S620 and _G.HuaGuDuoDB then
			local realShow20 = S620.showFeedback
			local realPrintFile20 = print
			local outFile20 = {}
			print = function(...)
				local t20 = {}
				for i20 = 1, select("#", ...) do t20[i20] = tostring(select(i20, ...)) end
				outFile20[#outFile20 + 1] = table.concat(t20, " ")
			end
			S620.showFeedback = nil
			local dlgFile20 = FB20.open()
			S620.showFeedback = realShow20
			print = realPrintFile20
			local exp20 = _G.HuaGuDuoDB.feedbackExport
			ok(dlgFile20 == nil and type(exp20) == "string"
				and exp20:find("clip=file", 1, true) ~= nil,
				"20.9h: 预览窗不可用 → 落 db.feedbackExport 且头部 clip=file")
			ok(table.concat(outFile20, "\n"):find("已复制", 1, true) == nil,
				"20.9i: 文件通道同样不打印『已复制』")
			_G.HuaGuDuoDB.feedbackExport = nil
		end

		-- ---- 20.9l 超预算结果: 面板明示"仅保留最近 X 秒"(N-d1)
		if S620 and type(S620.feedbackUI) == "function" and S620.feedbackUI() then
			local fui20d = S620.feedbackUI()
			local realGT20e = GetTime
			local clock20e = 6000
			GetTime = function() return clock20e end
			FB20.start()
			for s20 = 1, 160 do
				clock20e = clock20e + 0.1
				for r20 = 1, 6 do
					FB20.add("R", { id = 300 + r20, name = string.rep("测", 30), row = r20, src = "burst" })
				end
				FB20.add("A", { u = "player", name = string.rep("光", 30), kind = "buff", st = 1, rem = 5 })
			end
			for s20 = 1, 200 do
				clock20e = clock20e + 0.1
				FB20.add("C", { id = 9000 + s20, name = string.rep("试", 30), st = "success" })
			end
			FB20.stopAndPreview("user_stop")
			GetTime = realGT20e
			local stTxt20d = (fui20d.status and fui20d.status:GetText()) or ""
			ok(stTxt20d:find("仅保留最近", 1, true) ~= nil,
				"20.9l: 超预算时面板明示『仅保留最近 X 秒』(" .. stTxt20d:gsub("\n", " / ") .. ")")
		end

		-- ---- 20.9j/k 战斗中停止: 不立刻弹预览, 脱战后补弹一次(受保护调用安全)
		if S620 and type(S620.feedbackUI) == "function" and S620.feedbackUI() then
			local fui20c = S620.feedbackUI()
			FB20.start()
			FB20.add("C", { id = 116, name = "寒冰箭", st = "success" })
			local realICL20 = _G.InCombatLockdown
			_G.InCombatLockdown = function() return true end
			fui20c.frame:Hide()
			FB20.stopAndPreview("user_stop")
			local shownInCombat20 = fui20c.frame:IsShown() and true or false
			_G.InCombatLockdown = realICL20
			ok(shownInCombat20 == false, "20.9j: 战斗中停止不弹预览窗")
			local hitRegen20 = fireFeedback("PLAYER_REGEN_ENABLED")
			ok(hitRegen20 == true and fui20c.frame:IsShown() == true,
				"20.9k: 脱战后补弹预览窗一次(命中补弹帧=" .. tostring(hitRegen20) .. ")")
		end

		-- ---- 20.10 关闭态零帧零事件: 连续开停 10 次 + logout/禁用清理
		local peak20 = 0
		for i20 = 1, 10 do
			FB20.start()
			peak20 = math.max(peak20, FB20.frameCount())
			FB20.stop(i20 % 2 == 0 and "user_stop" or "logout")
		end
		ok(FB20.frameCount() == 0, "20.10: 连续 10 次开停后录制帧=0(峰值 " .. peak20 .. ")")
		ok(_G.HuaGuDuo.Trace == nil, "20.10b: 连续开停后 Trace 始终复原为 nil")
		local leaked20 = 0
		for _, w in ipairs(ALL) do
			if w._hgdFeedback and w._events then
				for _ in pairs(w._events) do leaked20 = leaked20 + 1 end
			end
		end
		ok(leaked20 == 0, "20.10c: 停止后无残留事件注册(" .. leaked20 .. " 个)")
		FB20.start()
		fireFeedback("PLAYER_LOGOUT")
		ok(FB20.isRecording() == false and FB20.frameCount() == 0,
			"20.10d: PLAYER_LOGOUT 自动收尾(帧=0, 不在录制)")
		FB20.start()
		local exSet20 = ex20.setEnabled
		if type(exSet20) == "function" then exSet20(false) end
		ok(FB20.isRecording() == false and FB20.frameCount() == 0,
			"20.10e: 禁用插件(setEnabled(false)) 自动收尾")
		if type(exSet20) == "function" then exSet20(true) end

		-- ---- 20.11 命令面: /hgd fb status|start|stop|copy|clear + help 行
		local realPrint21 = print
		local out21 = {}
		print = function(...)
			local t21 = {}
			for i21 = 1, select("#", ...) do t21[i21] = tostring(select(i21, ...)) end
			out21[#out21 + 1] = table.concat(t21, " ")
		end
		local cmdOk21 = true
		if type(slashFn) == "function" then
			local okc21, e21 = pcall(slashFn, "fb status")
			if not okc21 then cmdOk21 = false; err("fb status 报错: " .. tostring(e21)) end
			pcall(slashFn, "fb start")
			local started21 = FB20.isRecording() == true
			pcall(slashFn, "fb stop")
			local stopped21 = FB20.isRecording() == false
			pcall(slashFn, "fb copy")
			pcall(slashFn, "fb clear")
			local cleared21 = FB20.text() == nil
			pcall(slashFn, "help")
			print = realPrint21
			local txt21 = table.concat(out21, "\n")
			ok(cmdOk21, "20.11: /hgd fb status 可执行不报错")
			ok(started21 and stopped21, "20.11b: /hgd fb start|stop 与按钮同源(开始/停止生效)")
			ok(cleared21, "20.11c: /hgd fb clear 清空结果")
			ok(txt21:find("/hgd fb", 1, true) ~= nil or txt21:find("/hgd feedback", 1, true) ~= nil,
				"20.11d: help 列出 fb 命令")
			ok(txt21:find("已复制", 1, true) == nil, "20.11e: 命令通道同样不打印『已复制』")
			else
				print = realPrint21
				ok(false, "20.11: 找不到 /hgd 斜杠命令执行体")
			end

			-- ---- 20.12 角标菜单第 6 项 + /hgd feedback 长别名
			do
				local ui20 = _G.HuaGuDuo.UI
				local bm20 = ui20 and ui20.badgeMenu
				ok(bm20 ~= nil and bm20.count >= 6, "20.12: 角标菜单含第 6 项(实际 "
					.. tostring(bm20 and bm20.count) .. " 项)")
				local lastLb20 = bm20 and bm20.labels and bm20.labels[#bm20.labels] or ""
				ok(tostring(lastLb20):find("实机采集", 1, true) ~= nil,
					"20.12b: 第 6 项是『实机采集…』(实际 " .. tostring(lastLb20) .. ")")
				local realPrintFb20 = print
				local outFb20 = {}
				print = function(...)
					local t20 = {}
					for i20 = 1, select("#", ...) do t20[i20] = tostring(select(i20, ...)) end
					outFb20[#outFb20 + 1] = table.concat(t20, " ")
				end
				local okAlias20 = true
				if type(slashFn) == "function" then
					local okc20, e20 = pcall(slashFn, "feedback status")
					if not okc20 then okAlias20 = false; err("feedback status 报错: " .. tostring(e20)) end
				end
				print = realPrintFb20
				local aliasTxt20 = table.concat(outFb20, "\n")
				ok(okAlias20 and aliasTxt20:find("采集", 1, true) ~= nil,
					"20.12c: /hgd feedback 长别名可用且输出采集状态")
			end

			-- ---- 20.13 头部去敏: 导入方案名里的角色名/服务器名不得外泄; specname 空值写 '-'
			--  N-d2: 服务器名形态错配(UnitName 给去空格 "Area52" / GetRealmName 给带空格 "Area 52")时,
			--  导入名里的带空格写法也必须被剔掉(剔除集同时收原始值与去空格值)
			do
				local APL20c = _G.HuaGuDuo.APL
				local oldN20, oldK20 = APL20c and APL20c.Name, APL20c and APL20c.key
				local realRealmFn20 = _G.GetRealmName
				local realUnitName20 = _G.UnitName
				local realmRaw20, realmTrim20 = "Area 52", "Area52"
				_G.GetRealmName = function() return realmRaw20 end
				_G.UnitName = function(u)
					return (u == "target") and tName20 or pName20, realmTrim20
				end
				local realGT20c = GetTime
				GetTime = function() return 9000 end
				if APL20c then
					APL20c.key = "MAGE:ARCANE"
					APL20c.Name = tostring(pName20) .. "-" .. realmRaw20 .. " 的冰霜方案"
				end
				FB20.start()
				FB20.stop("user_stop", true)
				local tD20 = FB20.text() or ""
				--[同一份名字再带一次去空格写法, 确认两种形态都在剔除集里]
				FB20.start()
				FB20.add("C", { id = 116, name = tostring(pName20) .. "@" .. realmTrim20 .. " 寒冰箭", st = "success" })
				FB20.stop("user_stop", true)
				local tD2b20 = FB20.text() or ""
				if APL20c then APL20c.Name, APL20c.key = nil, oldK20 end
				FB20.start()
				FB20.stop("user_stop", true)
				local tE20 = FB20.text() or ""
				if APL20c then APL20c.Name, APL20c.key = oldN20, oldK20 end
				GetTime = realGT20c
				_G.GetRealmName = realRealmFn20
				_G.UnitName = realUnitName20
				ok(tD20:find(tostring(pName20), 1, true) == nil and tD20:find("<me>", 1, true) ~= nil,
					"20.13: 头部方案名里的角色名替换为 <me>")
				ok(tD20:find(realmRaw20, 1, true) == nil and tD20:find(realmTrim20, 1, true) == nil
					and tD20:find("<realm>", 1, true) ~= nil,
					"20.13b: 带空格服务器名(" .. realmRaw20 .. ")与去空格写法都不残留")
				ok(tD2b20:find(realmTrim20, 1, true) == nil and tD2b20:find("<realm>", 1, true) ~= nil,
					"20.13d: UnitName 的去空格服务器名同样被剔除")
				ok(tE20:find("specname=%-", 1) ~= nil and tE20:find("specname=%s", 1) == nil,
					"20.13c: specname 空值写 '-' 不留空洞")
			end

			-- ---- 20.14 上限/预算自洽: 120 秒真实强度不被截断, 更长只保留尾部窗口, 600 秒边界自停
			do
				local realGT20d = GetTime
				local clock20d = 1000
				GetTime = function() return clock20d end
				--[真实强度口径: R 2/s(接近 GCD 上限) + P/T/A 1/s + C 0.5/s → 120 s 约 660 行]
				FB20.start()
				for s20 = 1, 120 do
					clock20d = clock20d + 1
					for r20 = 1, 2 do
						FB20.add("R", { id = 100 + r20, name = "寒冰箭", row = r20, src = "apl", gcd = 1500 })
					end
					FB20.add("P", { pt = 0, cur = 50, max = 100, pct = 50 })
					FB20.add("T", { ex = 1, lvl = 80, cls = "elite", hp = 90.0, dist = 2 })
					FB20.add("A", { u = "player", name = "奥术强化", kind = "buff", st = 1, rem = 5 })
					if s20 % 2 == 0 then FB20.add("C", { id = 116, name = "寒冰箭", st = "success" }) end
				end
				local lim12020 = FB20.checkLimits()
				ok(lim12020 == nil and FB20.isRecording() == true,
					"20.14: 120 秒真实强度不触发上限(实测 " .. tostring(lim12020) .. ")")
				ok(FB20.MAX_SECONDS >= 120, "20.14b: 时长上限≥120 秒(" .. tostring(FB20.MAX_SECONDS) .. ")")
				ok(FB20.MAX_BYTES >= 72000 and FB20.MAX_EVENTS > 1040,
					"20.14c: 字节/条数兜底高于环形缓冲满配(" .. tostring(FB20.MAX_BYTES)
					.. " / " .. tostring(FB20.MAX_EVENTS) .. ")")
				FB20.stop("user_stop", true)
				local tF20 = FB20.text() or ""
				local durHead20 = tonumber(tF20:match("dur=(%d+%.%d)"))
				--[N-d1: 预算必须覆盖 120 秒(不截断), 否则 600 秒上限与 12000 预算互相矛盾]
				ok(tF20:match("truncated=0") ~= nil and #tF20 >= 30000,
					"20.14d: 120 秒全文未被截断且体量达预算量级(实际 " .. #tF20
					.. " 字符 / 上限 " .. tostring(FB20.MAX_CHARS) .. ")")
				ok(durHead20 and durHead20 >= 119.0, "20.14e: 头部 dur 记录实际时长("
					.. tostring(durHead20) .. "s)")
				print(string.format("  · 20.14 实测: 120 s 真实强度 → %d 字符(上限 %d, 未截断)",
					#tF20, FB20.MAX_CHARS))

				--[超过 120 秒: 高强度 160 s(R 6/s)必然越过预算, 只保留尾部窗口且头部写明起点]
				clock20d = 2000
				FB20.start()
				for s20 = 1, 160 do
					clock20d = clock20d + 1
					for r20 = 1, 6 do
						FB20.add("R", { id = 200 + r20, name = string.rep("测", 30), row = r20, src = "apl", gcd = 1500 })
					end
					FB20.add("P", { pt = 0, cur = 50, max = 100, pct = 50 })
					FB20.add("T", { ex = 1, lvl = 80, cls = "elite", hp = 90.0, dist = 2 })
					FB20.add("A", { u = "player", name = string.rep("光", 30), kind = "buff", st = 1, rem = 5 })
					if s20 % 2 == 0 then
						FB20.add("C", { id = 116, name = string.rep("试", 30), st = "success" })
					end
				end
				FB20.checkLimits()
				FB20.stop("user_stop", true)
				local tH20 = FB20.text() or ""
				local kf20 = tonumber(tH20:match("kept_from=(%d+%.%d)"))
				local stH20 = FB20.status() or {}
				ok(#tH20 <= FB20.MAX_CHARS and tH20:find("truncated=1", 1, true) ~= nil
					and kf20 and kf20 > 0,
					"20.14f: 160 秒高强度只保留尾部窗口(kept_from=" .. tostring(kf20)
					.. " 字符=" .. #tH20 .. ")")
				ok((tonumber(stH20.keptSecs) or 0) > 0 and (tonumber(stH20.keptSecs) or 0) < 160,
					"20.14g: 保留下限 < 总时长(仅保留最近 " .. tostring(stH20.keptSecs) .. " 秒)")
				print(string.format("  · 20.14f 实测: 160 s 高强度 → 保留 %d 字符 / %d 段 / 最近 %.1f s(起点 %.1f s)",
					#tH20, FB20.segmentCount(), tonumber(stH20.keptSecs) or 0, kf20 or 0))
				ok((tonumber(tH20:match("drop=(%d+)")) or 0) > 0, "20.14h: 环形/预算有丢旧事件(drop>0)")

				--[N-e1: 预算兜底必须"整行截断"——每行都要能解析、末行必须是完整 X 行,
				-- 绝不允许出现被字节切断的 "reason=user_sto" 这种残行]
				local badEdges20, evLines20, badFirst20 = 0, 0, ""
				local headSeen20 = false
				for ln in tH20:gmatch("[^\n]+") do
					if ln:sub(1, 7) == "HGD-FB " then
						headSeen20 = true
					elseif ln:sub(1, 2) == "X " then
						--[Lua 模式没有 |, 拆成"结构匹配 + 枚举成员"两步; 残行(如 reason=user_sto)两处都会红]
						local structOk20 = ln:match(
							"^X t=%d+%.%d%d n=%d+ drop=%d+ truncated=[01] reason=[%a_]+$") ~= nil
						local enumOk20 = (ln:find("reason=user_stop", 1, true)
							or ln:find("reason=logout", 1, true)
							or ln:find("reason=disabled", 1, true)
							or ln:find("reason=error", 1, true)
							or ln:find("reason=limit", 1, true)) ~= nil
						if not (structOk20 and enumOk20) then
							badEdges20 = badEdges20 + 1
							if badFirst20 == "" then badFirst20 = ln end
						end
					else
						evLines20 = evLines20 + 1
						if not ln:match("^%u t=%d+%.%d%d ") then
							badEdges20 = badEdges20 + 1
							if badFirst20 == "" then badFirst20 = ln end
						end
					end
				end
				local lastLine20 = tH20:match("([^\n]+)$") or ""
				ok(headSeen20 and badEdges20 == 0 and lastLine20:sub(1, 2) == "X ",
					"20.14k: 截断后每行完整可解析且末行是 X(残行 " .. badEdges20.. " " .. badFirst20 .. ")")
				ok(tH20:find("reason=user_sto\n", 1, true) == nil
					and tH20:find("reason=user_sto$", 1, true) == nil
					and lastLine20:find("reason=user_stop", 1, true) ~= nil,
					"20.14k2: 无被切断的 reason 字段(" .. lastLine20 .. ")")
				--[N-e2: 面板与文本头必须同一计数源]
				local headN20 = tonumber(tH20:match(" n=(%d+)"))
				local headDrop20 = tonumber(tH20:match(" drop=(%d+)"))
				local stH20b = FB20.status() or {}
				ok(headN20 == evLines20 and tonumber(stH20b.n) == headN20
					and tonumber(stH20b.drop) == headDrop20,
					"20.14l: 面板 n/drop 与文本头一致(head n=" .. tostring(headN20)
					.. " 行=" .. evLines20 .. " 面板 n=" .. tostring(stH20b.n)
					.. " drop=" .. tostring(stH20b.drop) .. "/" .. tostring(headDrop20) .. ")")
				--[N-e3: keptSecs 不能带浮点尾巴]
				local ks20 = tonumber(stH20b.keptSecs) or 0
				ok(math.abs(ks20 * 10 - math.floor(ks20 * 10 + 0.5)) < 1e-9
					and tostring(ks20):find("%.%d%d") == nil,
					"20.14m: keptSecs 四舍五入到 1 位小数(实际 " .. tostring(ks20) .. ")")

				-- 600 秒边界: 命中即停并写 reason=limit
				clock20d = 3000
				FB20.start()
				clock20d = 3600.5
				local lim60020 = FB20.checkLimits()
				local tG20 = FB20.text() or ""
				GetTime = realGT20d
				ok(lim60020 == "limit" and FB20.isRecording() == false,
					"20.14i: 600 秒边界触发自动停止(" .. tostring(lim60020) .. ")")
				ok(tG20:find("reason=limit", 1, true) ~= nil, "20.14j: 时长自停写 X reason=limit")
			end
			FB20.clear()
	end
end

print(string.format("结果: %d 通过, %d 失败", pass, fail))
os.exit(fail == 0 and 0 or 1)
