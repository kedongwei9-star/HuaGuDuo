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
		state.partyAnchor = nil
		state.geom = nil
		--[切回 classic 不能留 auto 的味道: 侧槽全部恢复显示、目标行隐藏(P0 本来就没有它)]
		HudLayout.restoreClassic()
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
	--[职责计划给了锚点就按计划(治疗布局把队伍列画在面板内右侧), 否则退回"贴信息带左侧"]
	local pa = state.partyAnchor
	local host = HudManager and type(HudManager.host) == "function" and HudManager.host() or nil
	if pa and host then
		partyFrame:SetPoint(pa.anchor, host, pa.ref, pa.dx, pa.dy or 0)
	elseif host then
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
-- §7 四职责实际布局（auto 模式；复用已有 frame，不新建常驻元素、不加装饰）
--   几何口径: 以 slot/side/gap/pad(P0 的 hudMetrics)为基准, 每个职责给出自己的
--   "面板尺寸 + 各元素锚点/尺寸"。classic 不进入本段 → P0 逐项一致。
-- ============================================================
local function elements()
	local ui = HuaGuDuo.UI
	return ui and ui._hudElements or nil
end
HudLayout.elements = elements

--[引用名 -> frame/锚点: 只允许下面这些固定引用, 避免把任意字符串当锚点传进 SetPoint]
local function resolveRef(ref, env)
	local fkey, point = tostring(ref):match("^(%w+)%.(%w+)$")
	if not fkey or not point then return env.panel, "CENTER" end
	local frame = env[fkey] or env.panel
	return frame, point
end

local function place(frame, spec, env)
	if not frame or not spec then return end
	local target, point = resolveRef(spec.ref, env)
	frame:ClearAllPoints()
	frame:SetPoint(spec.anchor, target, point, spec.dx or 0, spec.dy or 0)
	if spec.w then frame:SetSize(spec.w, spec.h or spec.w) end
end

--[职责几何: 纯计算, 便于离线断言"四套锚点/尺寸集合两两不同"。
-- 单位全部由 m(槽位尺寸/间距/留白/缩放) 派生, 不写死像素, 缩放跟 P0 同一条路径]
function HudLayout.roleGeom(role, m)
	m = m or lastGeom or {}
	local slot = tonumber(m.slot) or 40
	local side = tonumber(m.side) or (slot * 0.75)
	local gap = tonumber(m.gap) or 2
	local pad = tonumber(m.pad) or 5
	local bandW = tonumber(m.bandW) or (slot + 2 * (side + gap))
	local scale = tonumber(m.scale) or 1
	local row = math.max(10, math.floor(12 * scale + 0.5))
	local resH = math.max(2, math.floor(4 * scale + 0.5))
	local partyW = math.max(90, math.floor(COL_BASE_W * scale + 0.5))
	local t = {
		role = role, slot = slot, side = side, gap = gap, pad = pad, rowH = row, resH = resH,
		slots = {}, target = { show = false }, party = { show = false },
	}
	if role == "healer" then
		--[治疗: 核心带缩到左侧一格 + 右侧队伍状态列 + 资源紧贴核心上方]
		local w = slot + partyW + 3 * pad
		local h = slot + 2 * pad + resH + 4
		t.panelW, t.panelH = w, h
		t.mid = { anchor = "LEFT", ref = "panel.LEFT", dx = pad, dy = 0, w = slot, h = slot }
		t.res = { anchor = "BOTTOM", ref = "mid.TOP", dx = 0, dy = 2, w = slot, h = resH }
		t.cast = { anchor = "TOP", ref = "mid.BOTTOM", dx = 0, dy = -2, w = slot, h = resH }
		t.slots.left = { show = false }
		t.slots.right = { show = false }
		t.party = { show = true, anchor = "RIGHT", ref = "RIGHT", dx = -pad, dy = 0, w = partyW }
	elseif role == "tank" then
		--[坦克: 自身生存(放大核心 + 资源)贴底, 目标状态行贴顶, 防御区=核心组本身(不填无数据区)]
		local mw = math.floor(slot * 1.2 + 0.5)
		local w = mw + 2 * pad
		local h = mw + 2 * pad + resH + row + 8
		t.panelW, t.panelH = w, h
		t.mid = { anchor = "BOTTOM", ref = "panel.BOTTOM", dx = 0, dy = pad, w = mw, h = mw }
		t.res = { anchor = "BOTTOM", ref = "mid.TOP", dx = 0, dy = 2, w = mw, h = resH }
		t.cast = { anchor = "TOP", ref = "mid.BOTTOM", dx = 0, dy = -2, w = mw, h = resH }
		t.slots.left = { show = false }
		t.slots.right = { show = false }
		t.target = { show = true, anchor = "TOP", ref = "TOP", dx = 0, dy = -pad, w = mw, h = row }
	elseif role == "ranged" then
		--[远程: 目标状态行贴顶 + 资源带其下 + 核心居中 + 两个次级槽分列左右]
		local w = bandW + 2 * pad
		local h = slot + 2 * pad + row + resH + 8
		t.panelW, t.panelH = w, h
		t.mid = { anchor = "CENTER", ref = "panel.CENTER", dx = 0, dy = -(row + resH) / 2, w = slot, h = slot }
		t.slots.left = { show = true, anchor = "RIGHT", ref = "mid.LEFT", dx = -gap, dy = 0, w = side, h = side }
		t.slots.right = { show = true, anchor = "LEFT", ref = "mid.RIGHT", dx = gap, dy = 0, w = side, h = side }
		t.res = { anchor = "TOP", ref = "TOP", dx = 0, dy = -(pad + row + 2), w = bandW, h = resH }
		t.cast = { anchor = "BOTTOM", ref = "BOTTOM", dx = 0, dy = pad, w = bandW, h = resH }
		t.target = { show = true, anchor = "TOP", ref = "TOP", dx = 0, dy = -pad, w = bandW, h = row }
	elseif role == "melee" then
		--[近战: 核心与资源同组相邻(资源贴核心右侧) + 次级最多 1 个(右侧)]
		local w = slot + 2 * side + 3 * gap + 2 * pad
		local h = slot + 2 * pad + resH + 4
		t.panelW, t.panelH = w, h
		t.mid = { anchor = "CENTER", ref = "panel.CENTER", dx = -(side + gap) / 2, dy = 0, w = slot, h = slot }
		t.slots.left = { show = false }
		t.slots.right = { show = true, anchor = "LEFT", ref = "mid.RIGHT", dx = gap, dy = 0, w = side, h = side }
		t.res = { anchor = "LEFT", ref = "mid.RIGHT", dx = gap, dy = 0, w = side, h = resH }
		t.cast = { anchor = "TOP", ref = "mid.BOTTOM", dx = 0, dy = -2, w = slot, h = resH }
	else
		--[generic: 只留核心(资源/施法贴边), 不显示职责专属区]
		t.role = "generic"
		local w = bandW + 2 * pad
		local h = slot + 2 * pad + resH + 4
		t.panelW, t.panelH = w, h
		t.mid = { anchor = "CENTER", ref = "panel.CENTER", dx = 0, dy = 0, w = slot, h = slot }
		t.slots.left = { show = false }
		t.slots.right = { show = false }
		t.res = { anchor = "TOP", ref = "TOP", dx = 0, dy = -(pad + 2), w = bandW, h = resH }
		t.cast = { anchor = "BOTTOM", ref = "BOTTOM", dx = 0, dy = pad, w = bandW, h = resH }
	end
	return t
end

--[目标状态行(auto 的 ranged/tank 才用): 只显示"名字 + 生命%", 拿不到就隐藏, 不编造。
-- 2027-01-02 P2: 行元素与文案的**唯一所有者**移交 UI/HudPanels.lua(它负责 S 状态/能力门/
-- 淡出/S4 清空), 本文件只保留"摆在几何要求的锚点上"这一件事, 避免两处各画一行]
local targetRow
local function ensureTargetRow(panel)
	local HP = HuaGuDuo.HudPanels
	if HP and type(HP.ensureTargetRow) == "function" then
		targetRow = HP.ensureTargetRow(panel) or targetRow
		return targetRow
	end
	if targetRow or not panel then return targetRow end
	targetRow = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	targetRow:SetJustifyH("LEFT")
	targetRow:SetTextColor(0.92, 0.92, 0.92)
	targetRow:SetText("")
	targetRow:Hide()
	bumpRegions()
	return targetRow
end
HudLayout.targetRow = function() return targetRow end

local function targetText()
	local HP = HuaGuDuo.HudPanels
	if HP and type(HP.buildTargetText) == "function" then return HP.buildTargetText() end
	local HD = HuaGuDuo.HudData
	local sc = HD and HD.sceneRef or nil
	if not sc or not sc.hasTarget or sc.targetDead then return nil end
	local name
	if type(UnitName) == "function" then
		local okn, vn = pcall(UnitName, "target")
		if okn and type(vn) == "string" and vn ~= "" then name = vn end
	end
	if not name then return nil end
	local pct
	if type(UnitHealth) == "function" and type(UnitHealthMax) == "function" then
		local okh, hp = pcall(UnitHealth, "target")
		local okm, mx = pcall(UnitHealthMax, "target")
		if okh and okm and type(hp) == "number" and type(mx) == "number" and mx > 0 then
			pct = math.floor(hp / mx * 100 + 0.5)
		end
	end
	if pct then return string.format("目标 %s %d%%", name, pct) end
	return "目标 " .. name
end
HudLayout.targetText = targetText

--[切专精即时重算(auto): 监听 SPELLS_CHANGED / CHARACTER_POINTS_CHANGED 两个既有事件
-- (P1 nit: 注释曾写作 PLAYER_TALENT_UPDATE, 与实际订阅的事件名不一致, 已按代码改正;
--  PLAYER_TALENT_UPDATE 在经典旧世部分客户端不保证存在, 所以不订阅它),
-- 只在"键真的变了"时重排一次。这是低频事件回调, 不是逐帧回调(无 OnUpdate),
-- 也不碰推荐链路; classic 时不建帧(§16.5d 的"classic 不建 Frame"仍成立);
-- 从 auto 切回 classic 后帧仍存在(不销毁受保护/已注册的帧), 但 handleSpecChanged 在
-- mode~=auto 时直接返回, 等价于"不订阅任何布局重排", 见 contracts/ui_api.md §12.7)]
local specWatcher
local function ensureSpecWatcher()
	if specWatcher then return specWatcher end
	specWatcher = CreateFrame("Frame", "HuaGuDuoHudRoleWatcher", UIParent)
	--[只订阅"四端都存在"的事件: SPELLS_CHANGED(学/删/重置技能与天赋) + CHARACTER_POINTS_CHANGED;
	-- PLAYER_TALENT_UPDATE 在经典旧世客户端不一定存在, 不赌事件名(注册失败也只是少一个触发口)]
	local function listen(ev)
		local okr = pcall(function() specWatcher:RegisterEvent(ev) end)
		return okr
	end
	listen("SPELLS_CHANGED")
	listen("CHARACTER_POINTS_CHANGED")
	specWatcher:SetScript("OnEvent", function() HudLayout.handleSpecChanged() end)
	bumpFrames()
	return specWatcher
end
HudLayout.specWatcher = function() return specWatcher end

function HudLayout.handleSpecChanged()
	if state.mode ~= MODE_AUTO then return false end
	if currentSpecKey() == state.key then return false end
	HudLayout.apply(MODE_AUTO)
	HudLayout.layoutRole()
	return true
end

--[按当前职责把已有 frame 摆到位; 只动锚点/尺寸/显隐, 不新建常驻元素、不加装饰]
function HudLayout.layoutRole()
	local e = elements()
	if state.mode == MODE_AUTO then ensureSpecWatcher() end
	if not e or not e.panel or not e.slots then return nil end
	local role = state.role
	local plan = HudLayout.roleGeom(role, lastGeom)
	local env = { panel = e.panel, mid = e.slots[e.mid or 2] }
	if not env.mid then return nil end
	--[2027-01-02 P2: 先把几何写进 state, 再摆位. hud.target 的显隐条件要读 state.geom
	-- (职责布局有没有要目标行), 反过来写会让"切职责后的第一次刷新"读到上一套几何,
	-- 目标行会漏显/漏隐]
	state.geom = plan
	e.panel:SetSize(plan.panelW, plan.panelH)
	place(env.mid, plan.mid, env)
	--[GCD 圈与待机字跟着核心槽走(与 P0 同锚点口径)]
	if e.cooldown then
		e.cooldown:ClearAllPoints()
		e.cooldown:SetPoint("CENTER", env.mid, "CENTER", 0, 0)
	end
	if e.noopLabel then
		e.noopLabel:ClearAllPoints()
		e.noopLabel:SetPoint("CENTER", env.mid, "CENTER", 0, 0)
	end
	--[安全按钮锚在核心槽上; 战斗中不动受保护帧(留给下一次非战斗重排)]
	local cb = nil
	if type(e.castBtn) == "function" then cb = e.castBtn() end
	if cb and not (type(InCombatLockdown) == "function" and InCombatLockdown()) then
		cb:ClearAllPoints()
		cb:SetPoint("CENTER", env.mid, "CENTER", 0, 0)
		cb:SetSize(plan.mid.w, plan.mid.h)
	end
	--[次级槽: 不用的必须隐藏并清锚点, 否则切职责会留上一套的槽位(残留)]
	for i = 1, #e.slots do
		local slotFrame = e.slots[i]
		if slotFrame and i ~= (e.mid or 2) then
			local spec = (i < (e.mid or 2)) and plan.slots.left or plan.slots.right
			if spec and spec.show then
				place(slotFrame, spec, env)
				slotFrame:Show()
			else
				slotFrame:ClearAllPoints()
				slotFrame:Hide()
			end
		end
	end
	--[资源带 / 施法条 / 目标行]
	if e.topTrack then place(e.topTrack, plan.res, env) end
	if e.castTrack then place(e.castTrack, plan.cast, env) end
	if e.castFill then
		e.castFill:ClearAllPoints()
		e.castFill:SetPoint("CENTER", e.castTrack, "CENTER", 0, 0)
		e.castFill:SetSize(plan.cast.w, math.max(1, plan.cast.h - 1))
	end
	if e.castText then
		e.castText:ClearAllPoints()
		e.castText:SetPoint("CENTER", e.castTrack, "CENTER", 0, 0)
	end
	local tr = ensureTargetRow(e.panel)
	local HPpanel = HuaGuDuo.HudPanels
	if tr then
		if HPpanel and type(HPpanel.placeTarget) == "function" then
			--[2027-01-02 P2: 摆位归布局器, 显隐/文案归面板层(hud.target 模块按 S 状态与能力门决定).
			-- 这里不直接 Show/Hide, 避免两个所有者互相打架]
			HPpanel.placeTarget(plan.target.show and plan.target or nil, env)
		elseif plan.target.show then
			place(tr, plan.target, env)
			local txt = targetText()
			if txt then
				tr:SetText(txt)
				tr:Show()
			else
				tr:SetText("")
				tr:Hide()
			end
		else
			tr:SetText("")
			tr:Hide()
		end
	end
	--[队伍列只由治疗计划摆放; 其余职责不碰它的显隐(交给 hud.party 模块的 cond)]
	if plan.party.show then
		state.partyAnchor = { anchor = plan.party.anchor, ref = plan.party.ref, dx = plan.party.dx, dy = plan.party.dy }
		HudLayout.layoutParty()
	else
		state.partyAnchor = nil
	end
	return plan
end

--[给 UI.lua 的两个几何出口调用: classic 直接返回(保持 P0 逐项一致)]
function HudLayout.reapply()
	if state.mode ~= MODE_AUTO then return nil end
	return HudLayout.layoutRole()
end

--[切回 classic: 只恢复"被 auto 改过"的显隐, 锚点/尺寸由 layoutResBars 原路径恢复]
function HudLayout.restoreClassic()
	local e = elements()
	if not e then return end
	if e.slots then
		for i = 1, #e.slots do
			if e.slots[i] then e.slots[i]:Show() end
		end
	end
	--[2027-01-02 P2-fix: 目标行的文本/显隐归 UI/HudPanels.lua 单一所有者(模块 hud.target),
	-- 这里只让它"立即清空", 不再自己 SetText/Hide 两个所有者各写一遍]
	local HP = HuaGuDuo.HudPanels
	if HP and type(HP.hideTargetRow) == "function" then HP.hideTargetRow() end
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
		if currentSpecKey() ~= state.key then
			HudLayout.apply(MODE_AUTO)
			HudLayout.layoutRole()
			return
		end
		--[2027-01-02 P2-fix: 目标行文案/显隐不再由布局器写(单一所有者 = HudPanels hud.target).
		-- 场景变化本来就会走 HudManager.refresh → 该模块的 Refresh, 文案在那里更新]
	end)
end

return HudLayout
