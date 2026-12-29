--[[
tools/ui_smoke.lua  表现层离线加载冒烟（M4 门禁）

用途: 在没有游戏的机器上, 按 HuaGuDuo.toc 的真实顺序把整套插件加载一遍(含 UI/HudModules,
      Glow, Executor, 全部 APL), 再依次触发 ADDON_LOADED / VARIABLES_LOADED / PLAYER_LOGIN /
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
	methods.GetFrameLevel = ret(1)
	methods.GetFrameStrata = ret("MEDIUM")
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
	methods.GetMinMaxValues = function() return 0, 1 end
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
			if k == "UnregisterEvent" then
				return function(self, ev) if self._events then self._events[ev] = nil end return self end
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
	for _, w in ipairs(ALL) do
		if w._events and w._events[event] then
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
		for _, sub in ipairs({ "", "diag", "status", "test", "cd" }) do
			local okc, e = pcall(fn, sub)
			if not okc then err("斜杠命令 " .. tostring(name) .. " [" .. sub .. "] 报错: " .. tostring(e)) end
			cmds = cmds + 1
		end
	end
end
ok(cmds > 0, string.format("斜杠命令执行 %d 次(含空参数=打开面板)", cmds))

-- ============================================================
-- §5 关键控件与模块存在性
-- ============================================================
ok(_G.HuaGuDuoPanel ~= nil, "主面板 HuaGuDuoPanel 已创建")
ok(_G.HuaGuDuoCooldown ~= nil, "GCD 冷却圈 HuaGuDuoCooldown 已创建")
ok(_G.HuaGuDuo and _G.HuaGuDuo.UI ~= nil, "HuaGuDuo.UI 已导出")
ok(_G.HuaGuDuo and _G.HuaGuDuo.HudModules ~= nil, "HUD 宿主已加载")
ok(_G.HuaGuDuo and _G.HuaGuDuo.Glow ~= nil, "发光封装已加载")
ok(_G.HuaGuDuo and _G.HuaGuDuo.Engine ~= nil, "引擎已导出")
ok(_G.HuaGuDuo and _G.HuaGuDuo.Executor ~= nil, "执行器已导出")
ok(_G.HuaGuDuo and _G.HuaGuDuo.Compat ~= nil, "兼容层已导出")
if _G.HuaGuDuo and _G.HuaGuDuo.UI then
	local ui = _G.HuaGuDuo.UI
	ok(type(ui.applySkin) == "function", "UI.applySkin 可调用")
	ok(type(ui.C) == "table", "UI 配色表存在")
	ok(type(ui.skins) == "table", "皮肤预设存在")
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
	ok(u.hudCorner == "BOTTOMRIGHT", "applyDefaults 补角标默认角落=右下")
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
	ok(gdb.hudCorner == "BOTTOMRIGHT", "加载后角标默认角落=右下")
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
	ok(gdb.hudCorner == "BOTTOMRIGHT", "旧存档非法角名回落默认右下角")
	ok(gdb.keybind == "F8" and gdb.scale == 1.0, "其它设置(keybind/scale)未被残留清理波及")
end

-- 6.3 设置项不再出现: 控件文案里不应再有跑马灯/血条/蓝条/资源条轨道/技能名称
local bannedText = { "资源条轨道", "血条", "蓝条", "跑马灯", "技能名称" }
local hitText = {}
for _, w in ipairs(ALL) do
	local txt = w._text
	if type(txt) == "string" then
		for _, b in ipairs(bannedText) do
			if txt:find(b, 1, true) then hitText[#hitText + 1] = txt .. "/" .. b end
		end
	end
end
ok(#hitText == 0, "界面文案不再出现 跑马灯/血条/蓝条/资源条轨道"
	.. (#hitText > 0 and (": " .. table.concat(hitText, ", ")) or ""))

-- 6.4 HUD 其余元素与立体浮雕仍在: 面板/冷却圈存在, 三套皮肤重绘与刷新入口均不报错
--(原 applyPanelAlpha 已随设置项删除, 换肤重绘改由创建点的 skinAdd 承担)
ok(_G.HuaGuDuoPanel ~= nil, "HUD 主面板仍在")
ok(_G.HuaGuDuoCooldown ~= nil, "HUD 冷却圈仍在")
if _G.HuaGuDuo.UI then
	local ui = _G.HuaGuDuo.UI
	for _, sk in ipairs({ "dark", "gold", "default" }) do
		local okc, e = pcall(ui.applySkin, sk)
		ok(okc, "换肤 " .. sk .. " 重绘无报错" .. (okc and "" or (": " .. tostring(e))))
	end
	local okc, e = pcall(ui.refreshNow or function() end)
	ok(okc, "HUD 刷新入口无报错" .. (okc and "" or (": " .. tostring(e))))
end

-- ============================================================
-- §7 HUD 最小化: 横向信息带(槽位/顺序/渐变) + 唯一角标 + 装饰元素不存在
-- ============================================================
local ui = _G.HuaGuDuo.UI
local band = ui and ui.hudBand
ok(band ~= nil, "信息带已导出 UI.hudBand")
if band then
	ok(band.total == 5 and band.mid == 3, "信息带固定 5 槽, 中心=第3槽")
	ok(#band.slots == 5, "5 个槽位 frame 已创建(按推荐队列扩到 5 槽)")
	ok(band.alphaAt(band.mid) == 1, "中心槽 alpha = 1.00")
	ok(band.alphaAt(2) < band.alphaAt(3) and band.alphaAt(1) < band.alphaAt(2), "左侧 alpha 逐格递减")
	ok(band.alphaAt(4) < band.alphaAt(3) and band.alphaAt(5) < band.alphaAt(4), "右侧 alpha 逐格递减")
	local outer = math.min(band.alphaAt(1), band.alphaAt(5))
	ok(outer >= 0.05 and outer <= 0.15, string.format("最外侧接近全透明(alpha=%.2f, 区间 0.05–0.15)", outer))

	-- 推进: 连续写入两个推荐, 断言顺序/贴图更新/槽位稳定/无空帧
	local ex = _G.HuaGuDuo.Executor
	local slot1 = band.slots[1]
	gdb.enabled = true
	gdb.showIcon = true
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
end

-- 7.1 唯一角标: 左右键/悬停提示/拖动锁定/角落吸附
local badge = _G.HuaGuDuoCornerBadge
ok(badge ~= nil, "唯一角标 HuaGuDuoCornerBadge 已创建")
ok(_G.HuaGuDuoModeBtn == nil, "HUD 上的旧模式钮已删除(交互并入角标)")
if badge then
	local onClick = badge:GetScript("OnClick")
	ok(type(onClick) == "function", "角标注册了点击脚本")
	if type(onClick) == "function" then
		gdb.targetMode = "smart"
		onClick(badge, "LeftButton")
		ok(gdb.targetMode == "single", "角标左键=切换目标模式 smart→single")
		onClick(badge, "LeftButton")
		ok(gdb.targetMode == "aoe", "角标左键继续切换 single→aoe")
		local opened = 0
		local realOpen = ui.openConfig
		ui.openConfig = function() opened = opened + 1 return realOpen() end
		onClick(badge, "RightButton")
		ui.openConfig = realOpen
		ok(opened == 1, "角标右键=打开主界面(一次点击直达)")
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

-- 7.1.1 角标朝向: 箭头必须指向屏幕内侧, 四个角落逐一镜像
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
	gdb.hudCorner = "BOTTOMRIGHT"
	ui.applyBadgeCorner()
	ok(ui.badgeArrow and ui.badgeArrow.dir == "TOPLEFT", "角标默认右下角时箭头指左上(默认朝向)")
end

-- 7.4 整槽 alpha(整槽 frame 而非 texture) + HUD 渐隐状态机
local ex2 = _G.HuaGuDuo.Executor
gdb.enabled = true
gdb.showIcon = true
-- 固定后继链, 保证左右槽都有内容(只测 alpha 继承, 不测引擎求值)
ex2.getRecommendationChain = function()
	return { { id = 133, icon = "Interface\\Icons\\Spell_Fire_FlameBolt" },
		{ id = 116, icon = "Interface\\Icons\\Spell_Frost_FrostBolt02" },
		{ id = 6603, icon = "Interface\\Icons\\Ability_Melee01" } }
end
-- 三次推进: 116 → 133 → 6603, 形成 已释放(133,116) → 当前(6603) → 将要(133,116)
-- 后继链按 ≥0.5s 节流, 离线 GetTime 是常量桩 → 临时推进时钟, 让链缓存真正刷新
local realGetTime = GetTime
local fakeNow = 1000
GetTime = function() fakeNow = fakeNow + 1 return fakeNow end
for _, id in ipairs({ 116, 133, 6603 }) do
	ex2.lastSpellID, ex2.lastMacro, ex2._displayPos = id, nil, nil
	ui.refreshNow()
end
GetTime = realGetTime
if band then
	ok(band.slotAlpha ~= nil, "整槽 alpha: 已导出 slotAlpha(读槽 frame)")
	if band.slotAlpha then
		ok(band.slotAlpha(band.mid) == 1, "整槽 alpha: 中心槽 frame alpha = 1.0")
		ok(band.slotAlpha(2) < band.slotAlpha(3), "整槽 alpha: 左侧槽逐格递减(frame alpha)")
		ok(band.slotAlpha(4) < band.slotAlpha(3), "整槽 alpha: 右侧槽逐格递减(frame alpha)")
		local cur = band.current()
		local checked, allMatch = 0, true
		for di = 1, band.total do
			if cur[di] then
				checked = checked + 1
				if math.abs(band.slotAlpha(di) - band.alphaAt(di)) > 0.001 then allMatch = false end
				local slot = band.slots[di]
				if not (slot and slot.tex and slot.tex:GetAlpha() == 1) then allMatch = false end
			end
		end
		ok(checked >= 3 and allMatch,
			"整槽 alpha: 有内容槽的 frame alpha 等于渐变公式, 子元素贴图保持 1(随槽整体继承)")
		local far
		for di = 1, band.total do
			if cur[di] then far = math.min(far or 9, band.slotAlpha(di)) end
		end
		ok(far and far >= 0.05 and far <= 0.15,
			string.format("整槽 alpha: 最外有内容槽接近 0(%.2f)", far or -1))
	end
end

local fade = ui.hudFade
ok(fade ~= nil and type(fade.tick) == "function" and type(fade.state) == "function",
	"渐隐: 状态机已导出 UI.hudFade")
if fade then
	gdb.hudFade = true
	_G.InCombatLockdown = function() return false end
	fade.setHover(false)
	fade.tick(1.0)
	local st = fade.state()
	ok(st.enabled == true and st.target == 0, "渐隐: 非战斗且鼠标离开 → 目标 alpha 0")
	ok(st.alpha <= 0.01, "渐隐: 已平滑淡出到 0")
	ok(_G.HuaGuDuoPanel:IsShown() and _G.HuaGuDuoPanel:IsMouseEnabled(),
		"渐隐后 HUD 仍显示且 EnableMouse 保持(不点击穿透, 鼠标可命中)")
	ok(_G.HuaGuDuoCornerBadge:IsShown() and _G.HuaGuDuoCornerBadge:IsMouseEnabled(),
		"渐隐时角标仍显示且可点击(非穿透, 不做点击穿透)")
	ok(_G.HuaGuDuoCornerBadge:GetAlpha() <= 0.01,
		"角标 alpha 随整条 HUD 一起淡到 0(不再常显)")
	fade.setHover(true)
	fade.tick(1.0)
	ok(fade.state().alpha >= 0.99, "鼠标移入热区 → 淡入到 1")
	ok(_G.HuaGuDuoCornerBadge:GetAlpha() >= 0.99, "鼠标移入 → 角标同步淡入到 1")
	-- 热区覆盖角标: 鼠标移到角落角标上也能淡入
	fade.setHover(false)
	fade.tick(1.0)
	local bEnter, bLeave = badge:GetScript("OnEnter"), badge:GetScript("OnLeave")
	ok(type(bEnter) == "function" and type(bLeave) == "function", "角标注册 OnEnter/OnLeave 热区")
	if type(bEnter) == "function" then
		bEnter(badge)
		ok(fade.state().hover == true, "鼠标移到角落角标 → hover 命中(热区覆盖角标)")
		fade.tick(1.0)
		ok(fade.state().alpha >= 0.99 and _G.HuaGuDuoCornerBadge:GetAlpha() >= 0.99,
			"从角落角标唤回 → 整条 HUD 与角标一起淡入")
		bLeave(badge)
		ok(fade.state().hover == false, "离开角标 → hover 释放")
	end
	local pEnter, pLeave = _G.HuaGuDuoPanel:GetScript("OnEnter"), _G.HuaGuDuoPanel:GetScript("OnLeave")
	ok(type(pEnter) == "function" and type(pLeave) == "function", "HUD 面板已注册稳定 hover 热区(OnEnter/OnLeave)")
	if type(pEnter) == "function" then
		fade.setHover(false)
		pEnter(_G.HuaGuDuoPanel)
		ok(fade.state().hover == true, "面板 OnEnter → hover 命中(鼠标回到原位置即可淡入)")
		pLeave(_G.HuaGuDuoPanel)
		ok(fade.state().hover == false, "面板 OnLeave → hover 释放")
	end
	ok(type(badge and badge:GetScript("OnEnter")) == "function", "角标 OnEnter 同样接入 hover(可触发淡入)")
	fade.setHover(true)
	fade.tick(1.0)
	fade.setHover(false)
	fade.tick(0.05)
	local midA = fade.state().alpha
	ok(midA < 0.99 and midA > 0.5, string.format("离开后按 elapsed 插值平滑下降(0.05s 后 %.2f, 非跳变)", midA))
	fade.tick(1.0)
	ok(fade.state().alpha <= 0.01, "继续插值到 0(OnUpdate 平滑过渡)")
	_G.InCombatLockdown = function() return true end
	ok(fade.state().target == 1, "战斗中锁定可见(目标 alpha 1)")
	fade.tick(1.0)
	ok(fade.state().alpha >= 0.99, "进战后淡入到 1")
	_G.InCombatLockdown = function() return false end
	ok(fade.state().target == 0, "脱战后恢复可渐隐(目标 0)")
	gdb.hudFade = false
	ok(fade.state().target == 1, "hudFade 关闭 → 目标恒为 1(常显)")
	fade.tick(1.0)
	ok(fade.state().alpha >= 0.99, "hudFade 关闭 → 实际 alpha 回到 1")
	ok(_G.HuaGuDuoCornerBadge:GetAlpha() >= 0.99, "hudFade 关闭 → 角标常显(alpha 1)")
	gdb.hudFade = true
	if slashFn then
		slashFn("import hudFade=false")
		ok(gdb.hudFade == false, "导入白名单接受 hudFade(可关闭渐隐)")
		slashFn("import hudFade=true")
		ok(gdb.hudFade == true, "导入白名单可再开启 hudFade")
	end
	fade.setHover(true)
	fade.tick(1.0)
end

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

print(string.format("结果: %d 通过, %d 失败", pass, fail))
os.exit(fail == 0 and 0 or 1)
