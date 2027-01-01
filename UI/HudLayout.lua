--[[
UI/HudLayout.lua  HUD 布局管理器（Adaptive HUD P1）

定位（IMPLEMENTATION-BRIEF.md「P1」/ 方案 §3.2/§4.1）：
  把"这个专精该看什么"从 UI.lua 的固定 3 槽里拆出来, 由职责模板决定槽位清单:
    healer  core + party + resource            治疗: 信息带 + 队伍列 + 职业资源
    tank    self + target + defensive          坦克: 自身/目标/减伤三块
    ranged  core + secondary + resource + targetRow
    melee   core 与 resource 同组 + secondary 0–1
    generic 只有 core（role=nil/未知专精: 主推荐 + 紧急提示, 不猜职责）
  职责由 Data/SpecRole.lua 声明, 本文件只做"取职责 → 选模板 → 落布局/落队伍列"。

边界（与 P0 同一套纪律）:
  - **不改推荐链路**: 不调用 APL 回调、不写 Engine/Executor、不施法、不选目标;
  - **classic 保持原路径**: db.hudRoleLayout="classic"（默认）时 apply() 只回一份 P0 三槽描述符,
    不建任何 Frame、不注册任何事件, UI.lua 的 3 槽几何照原样执行 → 与 P0 逐项一致;
  - **不新增 OnUpdate**: 队伍列只在 Show 时注册 UNIT_HEALTH, 用"到点才画"的前沿节流
    （0.2s 窗口内的事件只累计不重绘）合并高频事件, 没有任何逐帧回调;
  - 只在"小队/团队 + HUD 可见 + 职责=治疗 + auto"时启用队伍列 (单人/隐藏/classic 一律不启用);
  - 单元格 Ensure 一次复用（不重建 Frame）; Frame/区域计数进 HudManager.stats, 便于隐藏态不空转的断言;
  - 不改 APL/**、Core/Engine.lua、Core/Executor.lua、Libs/**; 不升 CONFIG_VERSION。

对外（HuaGuDuo.HudLayout）:
  MODES / MODE_DEFAULT                  classic / auto
  template(role) -> 模板表              role=nil 或未知 → generic（不报错）
  p0Template([geom]) -> P0 三槽描述符   槽位/尺寸/锚点与 UI.lua 的 layoutResBars 同构
  apply(mode[, geom]) -> 描述符         同时刷新 state(); geom 由 UI.lua 传入（唯一几何来源）
  state()                                { mode, role, source, key, templateId, party }
  partyOn() / partyStats() / paintParty(force) / onUnitHealth(unit)
  report()                               /hgd hudstats 的两行读数（职责/来源/槽位/队伍列）
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.HudLayout then return HuaGuDuo.HudLayout end

local SpecRole = HuaGuDuo.SpecRole
local HudManager = HuaGuDuo.HudManager

local HudLayout = {}
HuaGuDuo.HudLayout = HudLayout

local MODE_CLASSIC, MODE_AUTO = "classic", "auto"
HudLayout.MODES = { classic = true, auto = true }
HudLayout.MODE_DEFAULT = MODE_CLASSIC
HudLayout.SOURCE_NONE = "nil"

--[队伍列口径: 0.2s 合并窗口 + 成员上限分档（团队列是新的性能热点, 按简报只做"够用"的规模）]
local PARTY_MERGE = 0.2
local PARTY_MAX_CELLS = 5
local RAID_MAX_CELLS = 10
local CELL_H = 14
local COL_BASE_W = 150

local function gdb()
	local d = _G.HuaGuDuoDB
	return type(d) == "table" and d or nil
end

local function now()
	local t = GetTime
	if type(t) == "function" then
		local ok, v = pcall(t)
		if ok and type(v) == "number" then return v end
	end
	return 0
end

-- ============================================================
-- §1 四职责槽位模板（纯数据；template() 返回副本, 调用方改不坏声明）
-- ============================================================
local TEMPLATES = {
	--[治疗: 队伍列独立成组(不吃 core 名额), 资源条保留]
	healer = {
		id = "healer", role = "healer", secondaryMax = 0,
		slots = {
			{ key = "core", group = "core", priority = 1 },
			{ key = "party", group = "party", priority = 2 },
			{ key = "resource", group = "resource", priority = 2 },
		},
	},
	--[坦克: 自身/目标/减伤三块, 没有侧栏推荐(坦克的"下一个"由 core 承担)]
	tank = {
		id = "tank", role = "tank", secondaryMax = 0,
		slots = {
			{ key = "self", group = "core", priority = 1 },
			{ key = "target", group = "core", priority = 2 },
			{ key = "defensive", group = "aux", priority = 3 },
		},
	},
	--[远程: 主带 + 最多 2 个侧槽 + 资源 + 目标状态行]
	ranged = {
		id = "ranged", role = "ranged", secondaryMax = 2,
		slots = {
			{ key = "core", group = "core", priority = 1 },
			{ key = "secondary", group = "aux", priority = 3 },
			{ key = "resource", group = "resource", priority = 2 },
			{ key = "targetRow", group = "core", priority = 2 },
		},
	},
	--[近战: 资源与 core 同组(贴身输出时资源就在手边), 侧槽最多 1]
	melee = {
		id = "melee", role = "melee", secondaryMax = 1,
		slots = {
			{ key = "core", group = "core", priority = 1 },
			{ key = "resource", group = "core", priority = 2 },
			{ key = "secondary", group = "aux", priority = 3 },
		},
	},
	--[通用: 只留主推荐(紧急提示由临时层负责), 不推测职责]
	generic = {
		id = "generic", role = nil, secondaryMax = 0,
		slots = {
			{ key = "core", group = "core", priority = 1 },
		},
	},
}
HudLayout.TEMPLATE_IDS = { "healer", "tank", "ranged", "melee", "generic" }

function HudLayout.template(role)
	local t = (type(role) == "string" and TEMPLATES[role]) or TEMPLATES.generic
	local copy = { id = t.id, role = t.role, secondaryMax = t.secondaryMax, slots = {} }
	for i = 1, #t.slots do
		local s = t.slots[i]
		copy.slots[i] = { key = s.key, group = s.group, priority = s.priority }
	end
	return copy
end

-- ============================================================
-- §2 P0 三槽描述符（尺寸/锚点与 UI.lua 的 layoutResBars 同构）
-- ============================================================
local lastGeom
function HudLayout.p0Template(geom)
	geom = geom or lastGeom
	local scale = tonumber(geom and geom.scale) or 1
	local slot = tonumber(geom and geom.slot) or (40 * scale)
	local side = tonumber(geom and geom.side) or (slot * 0.75)
	local gap = tonumber(geom and geom.gap) or (2 * scale)
	local pad = tonumber(geom and geom.pad) or (5 * scale)
	local w = tonumber(geom and geom.w) or (slot + 2 * (side + gap) + 2 * pad)
	local h = tonumber(geom and geom.h) or (slot + 2 * pad)
	return {
		mode = MODE_CLASSIC, id = "classic", role = nil, secondaryMax = 0,
		panel = { w = w, h = h, pad = pad, scale = scale },
		gap = gap,
		--[顺序与 P0 一致: 左=已释放 / 中=当前 / 右=将释放; 两侧以中心槽左右边为基准各留 gap]
		slots = {
			{ key = "left", anchor = "RIGHT", to = "mid.LEFT", offset = -gap, w = side, h = side },
			{ key = "center", anchor = "CENTER", to = "panel.CENTER", offset = 0, w = slot, h = slot },
			{ key = "right", anchor = "LEFT", to = "mid.RIGHT", offset = gap, w = side, h = side },
		},
	}
end

-- ============================================================
-- §3 职责解析与 apply
-- ============================================================
local state = {
	mode = MODE_CLASSIC, role = nil, source = HudLayout.SOURCE_NONE,
	key = nil, templateId = "classic", party = false, desc = nil,
}
HudLayout.stateRef = state
function HudLayout.state() return state end

local function currentSpecKey()
	local a = HuaGuDuo.APL
	local k = a and a.key
	if type(k) == "string" and k ~= "" then return k end
	return nil
end
HudLayout.currentSpecKey = currentSpecKey

--[apply 是 layoutHud 的唯一入口: 只算描述符 + 落 state;
-- classic 分支不建 Frame/不注册事件, auto 分支才让职责参与布局与队伍列]
function HudLayout.apply(mode, geom)
	if type(geom) == "table" then lastGeom = geom end
	if mode ~= MODE_AUTO then mode = MODE_CLASSIC end
	local prevMode, prevRole = state.mode, state.role
	local desc
	if mode == MODE_CLASSIC then
		desc = HudLayout.p0Template(lastGeom)
		state.role, state.source, state.key, state.templateId = nil, HudLayout.SOURCE_NONE, nil, "classic"
		state.party = false
	else
		local key = currentSpecKey()
		local role, source = nil, HudLayout.SOURCE_NONE
		if SpecRole and type(SpecRole.resolve) == "function" then
			role, source = SpecRole.resolve(key)
		end
		desc = HudLayout.template(role)
		desc.mode = MODE_AUTO
		state.role, state.source, state.key = role, source or HudLayout.SOURCE_NONE, key
		state.templateId = desc.id
		state.party = (role == "healer")
	end
	state.mode, state.desc = mode, desc
	HudLayout.desc = desc
	--[职责/模式变化要立刻反映到队伍列与模块显隐; 这里只走 HudManager 的重算入口(低频),
	-- 不引入任何逐帧回调, 也不在信息带未挂载时空跑]
	if (prevMode ~= state.mode or prevRole ~= state.role) and HudManager
		and type(HudManager.refresh) == "function" and type(HudManager.host) == "function"
		and HudManager.host() then
		HudManager.refresh(true)
	end
	return desc
end

-- ============================================================
-- §4 治疗队伍列（只在队伍/团队 + HUD 可见 + auto + healer 时启用）
-- ============================================================
local partyFrame, partyEventFrame
local partyCells = {}
local party = {
	paints = 0, skipped = 0, events = 0, cells = 0,
	registered = false, pending = false, lastPaint = -1000000,
}

--[队伍列是否应可见: 模式/职责/总开关/队伍规模四处取与; 单人或 classic 一律不启用]
function HudLayout.partyOn()
	if state.mode ~= MODE_AUTO or state.role ~= "healer" then return false end
	if not (HudManager and type(HudManager.hudShown) == "function" and HudManager.hudShown()) then
		return false
	end
	if not (HudManager and type(HudManager.host) == "function" and HudManager.host()) then
		return false
	end
	local HD = HuaGuDuo.HudData
	local sc = HD and HD.sceneRef or nil
	local kind = sc and sc.groupKind or nil
	return kind == "party" or kind == "raid"
end

function HudLayout.partyStats()
	return {
		cells = party.cells, paints = party.paints, skipped = party.skipped,
		events = party.events, registered = party.registered, pending = party.pending,
	}
end

local function bumpFrames()
	if HudManager and HudManager.stats then
		HudManager.stats.frames = HudManager.stats.frames + 1
	end
end
local function bumpRegions()
	if HudManager and HudManager.stats then
		HudManager.stats.regions = HudManager.stats.regions + 1
	end
end

local function ensurePartyFrame()
	if partyFrame then return partyFrame end
	partyFrame = CreateFrame("Frame", "HuaGuDuoHudPartyColumn", UIParent)
	partyFrame:SetSize(COL_BASE_W, CELL_H)
	partyFrame:Hide()
	bumpFrames()
	return partyFrame
end

--[单元格 Ensure 一次: 只在需要更多格子时追加, 之后全部复用(不重建 FontString)]
local function ensureCells(n)
	ensurePartyFrame()
	local created = false
	while #partyCells < n do
		local fs = partyFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		fs:SetJustifyH("LEFT")
		fs:SetSize(COL_BASE_W - 6, CELL_H)
		fs:SetText("")
		fs:Hide()
		bumpRegions()
		partyCells[#partyCells + 1] = fs
		created = true
	end
	party.cells = #partyCells
	return created
end

local function unitOf(kind, i)
	if kind == "raid" then return "raid" .. tostring(i) end
	if i == 1 then return "player" end
	return "party" .. tostring(i)
end

local function cellCount(kind, size)
	local n = tonumber(size) or 0
	if kind == "raid" then
		if n > RAID_MAX_CELLS then n = RAID_MAX_CELLS end
		return n
	elseif kind == "party" then
		if n > PARTY_MAX_CELLS then n = PARTY_MAX_CELLS end
		return n
	end
	return 0
end

function HudLayout.layoutParty()
	if not partyFrame then return end
	local d = gdb()
	local scale = tonumber(d and d.scale) or 1
	local w = math.max(90, math.floor(COL_BASE_W * scale + 0.5))
	partyFrame:SetWidth(w)
	partyFrame:ClearAllPoints()
	local host = HudManager and type(HudManager.host) == "function" and HudManager.host() or nil
	if host then
		--[贴在信息带左侧: 不遮中央视野(简报"不遮中央"的红线)]
		partyFrame:SetPoint("RIGHT", host, "LEFT", -8, 0)
	else
		partyFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	end
	for i = 1, #partyCells do
		local fs = partyCells[i]
		fs:SetSize(w - 6, CELL_H)
		fs:ClearAllPoints()
		fs:SetPoint("TOPLEFT", partyFrame, "TOPLEFT", 0, -((i - 1) * CELL_H))
	end
	partyFrame:SetHeight(math.max(CELL_H, #partyCells * CELL_H))
end

--[重绘: force=false 时按 0.2s 前沿节流(窗口内只记账, 不逐事件重绘)。
-- 数据拿不到就只写名字, 血量不可读时绝不编造百分比]
function HudLayout.paintParty(force)
	if not (partyFrame and partyFrame:IsShown()) then return false end
	local t = now()
	if not force and (t - party.lastPaint) < PARTY_MERGE then
		party.skipped = party.skipped + 1
		party.pending = true
		return false
	end
	local HD = HuaGuDuo.HudData
	local sc = HD and HD.sceneRef or nil
	local kind = sc and sc.groupKind or nil
	local n = cellCount(kind, sc and sc.groupSize)
	ensureCells(n)
	local caps = (HD and type(HD.capabilities) == "function") and HD.capabilities() or nil
	local hasHp = type(caps) == "table" and caps.UnitHealth == true and caps.UnitHealthMax == true
	for i = 1, #partyCells do
		local fs = partyCells[i]
		if i <= n then
			local unit = unitOf(kind, i)
			local name
			if type(UnitName) == "function" then
				local okn, vn = pcall(UnitName, unit)
				if okn and type(vn) == "string" and vn ~= "" then name = vn end
			end
			local text = nil
			if hasHp then
				local okh, hp = pcall(UnitHealth, unit)
				local okm, maxHp = pcall(UnitHealthMax, unit)
				if okh and okm and type(hp) == "number" and type(maxHp) == "number" and maxHp > 0 then
					text = string.format("%s %d%%", tostring(name or unit), math.floor(hp / maxHp * 100 + 0.5))
				end
			end
			if text == nil then text = tostring(name or unit) end
			fs:SetText(text)
			fs:Show()
		else
			fs:SetText("")
			fs:Hide()
		end
	end
	party.lastPaint = t
	party.pending = false
	party.paints = party.paints + 1
	HudLayout.layoutParty()
	return true
end

function HudLayout.onUnitHealth(unit)
	party.events = party.events + 1
	if not HudLayout.partyOn() then return false end
	if not (partyFrame and partyFrame:IsShown()) then return false end
	return HudLayout.paintParty(false)
end

local function ensureEventFrame()
	if partyEventFrame then return partyEventFrame end
	partyEventFrame = CreateFrame("Frame", "HuaGuDuoHudPartyEvents", UIParent)
	partyEventFrame:SetScript("OnEvent", function(_, event, unit)
		if event == "UNIT_HEALTH" then HudLayout.onUnitHealth(unit) end
	end)
	bumpFrames()
	return partyEventFrame
end

--[注册/注销只在模块 Show/Hide 里发生: 单人、HUD 隐藏、classic 都不会有事件订阅]
function HudLayout.registerPartyEvents()
	local f = ensureEventFrame()
	f:RegisterEvent("UNIT_HEALTH")
	party.registered = true
end

function HudLayout.unregisterPartyEvents()
	if partyEventFrame then partyEventFrame:UnregisterEvent("UNIT_HEALTH") end
	party.registered = false
	party.pending = false
end

-- ============================================================
-- §5 接入调度层（密度/分组限额/隐藏不空转都复用 HudManager 的既有规则）
-- ============================================================
if HudManager and type(HudManager.register) == "function" then
	HudManager.register("hud.party", {
		priority = 2, category = "party", desc = "治疗队伍列(只显示生命状态, 不给治疗建议)",
		displayGroup = "party",
		--[极简密度不显示队伍列(极简=推荐+必要资源+P0), 标准/辅助才显示]
		densities = { "standard", "assist" },
		Ensure = function() ensurePartyFrame() end,
		cond = function() return HudLayout.partyOn() end,
		Show = function()
			ensurePartyFrame()
			HudLayout.registerPartyEvents()
			partyFrame:Show()
			HudLayout.layoutParty()
			HudLayout.paintParty(true)
		end,
		Refresh = function() HudLayout.paintParty(true) end,
		Layout = function() HudLayout.layoutParty() end,
		Hide = function()
			HudLayout.unregisterPartyEvents()
			if partyFrame then partyFrame:Hide() end
		end,
	})
end

-- ============================================================
-- §6 诊断读数（/hgd hudstats 追加两行, 供实机排查 role/roleSource）
-- ============================================================
function HudLayout.report()
	local p = HudLayout.partyStats()
	local desc = state.desc
	local slots = {}
	if type(desc) == "table" and type(desc.slots) == "table" then
		for i = 1, #desc.slots do slots[i] = tostring(desc.slots[i].key) end
	end
	local lines = {}
	lines[#lines + 1] = string.format("   职责=%s 来源=%s 布局=%s 模板=%s 槽位=%s",
		tostring(state.role or "-"), tostring(state.source), tostring(state.mode),
		tostring(state.templateId), (#slots > 0 and table.concat(slots, ",") or "-"))
	lines[#lines + 1] = string.format("   队伍列=%s 事件=%s 单元格=%d 重绘=%d 合并跳过=%d 事件数=%d",
		HudLayout.partyOn() and "启用" or "关闭", p.registered and "已注册" or "未注册",
		p.cells, p.paints, p.skipped, p.events)
	return lines
end

--[切专精/换端时职责会变, 但 layoutHud 不会因"切专精"被调用; 这里挂在场景变化回调上,
-- 只在"当前专精键变了"时重算一次(场景回调本身就是去抖后的低频入口, 没有任何逐帧回调)]
local HD = HuaGuDuo.HudData
if HD and type(HD.onChange) == "function" then
	HD.onChange(function()
		if state.mode ~= MODE_AUTO then return end
		if currentSpecKey() ~= state.key then HudLayout.apply(MODE_AUTO) end
	end)
end

return HudLayout
