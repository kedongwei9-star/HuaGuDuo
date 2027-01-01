--[[
UI/HudPanels.lua  HUD 动态面板层（Adaptive HUD P2）

定位（实施计划 §5.3）：
  调度层（UI/HudManager.lua）决定"哪个模块该不该显示"，几何层（UI/HudLayout.lua）决定"摆在哪"，
  本文件只负责 P2 新出现的两块**动态状态行**的"内容 + 生命周期"：
    hud.target  目标状态行：目标名字 + 生命百分比(场景快照已缓存的量)，能力缺失即隐藏并标记；
    hud.aura    追踪光环行：只显示 Data/SpecRole.lua 声明过的追踪光环命中项，未声明即不显示。
  两者都只在 S2（需关注）或被职责布局明确要求时出现，不做常驻装饰。

边界（与 P0/P1 同一套纪律）:
  - 只读 HudData.sceneRef / HudData.stateRef / SpecRole.trackedFor，不调用 APL 回调、
    不写 Engine/Executor、不施法、不猜数据；
  - 数据不可用（S4）时**立即清空并隐藏**，绝不保留上一次的数值（0% 或陈旧百分比都不许出现）；
  - 状态切换导致的退出走 0.15s 淡出后再清空（淡出帧用后自停，不是常驻 OnUpdate）；
  - 每个 FontString 只 Ensure 一次，Frame/区域计数进 HudManager.stats（隐藏不空转、不重建）；
  - 位置默认由本文件给出（classic / 无职责布局时贴在信息带下方）；职责布局要求目标行时
    由 UI/HudLayout.lua 调 placeTarget() 摆位，显隐仍由本文件的模块条件决定（单一真源）。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.HudPanels then return HuaGuDuo.HudPanels end

local HudManager = HuaGuDuo.HudManager
local HudData = HuaGuDuo.HudData

local HudPanels = {}
HuaGuDuo.HudPanels = HudPanels

--[淡出时长: 只用于"状态切换退出", 不用于 S4(能力缺失必须立即清空)]
local FADE_TIME = 0.15
local ROW_H = 12
local ROW_GAP = 2

local stats = { frames = 0, regions = 0, fades = 0, clears = 0, paints = 0, placed = 0, s4 = 0 }
HudPanels.stats = stats

local targetFS, auraFS
local fadeFrame
local fadeList = {}

local function bumpFrames()
	if HudManager and HudManager.stats then HudManager.stats.frames = HudManager.stats.frames + 1 end
	stats.frames = stats.frames + 1
end
local function bumpRegions()
	if HudManager and HudManager.stats then HudManager.stats.regions = HudManager.stats.regions + 1 end
	stats.regions = stats.regions + 1
end

local function sceneRef()
	local HD = HuaGuDuo.HudData or HudData
	return HD and HD.sceneRef or nil
end
local function stateLevel()
	local HD = HuaGuDuo.HudData or HudData
	local st = HD and HD.stateRef
	return (type(st) == "table" and tonumber(st.level)) or 0
end
HudPanels.stateLevel = stateLevel

--[能力判定: 全部走 HudData.capabilities 的同一份缓存结论(不在本文件重新探测)]
function HudPanels.capOk(...)
	local HD = HuaGuDuo.HudData or HudData
	if type(HD) ~= "table" or type(HD.capabilities) ~= "function" then return false end
	local okc, caps = pcall(HD.capabilities)
	if not okc or type(caps) ~= "table" then return false end
	local n = select("#", ...)
	for i = 1, n do
		local k = select(i, ...)
		if caps[k] ~= true then return false, k end
	end
	return true
end

-- ============================================================
-- §1 文案构建（只读；取不到就返回 nil，由调用方隐藏，不编造）
-- ============================================================
--[目标状态行: 生命百分比用 HudData 已缓存的 scene.targetHpPct(取自 UnitHealth/UnitHealthMax),
-- 这里不再重复读接口 —— 单一真源, 也保证"S4 缺失时不显示旧值"只有一处判断]
function HudPanels.buildTargetText()
	local sc = sceneRef()
	if type(sc) ~= "table" then return nil end
	if not sc.hasTarget or sc.targetDead then return nil end
	local okCap = HudPanels.capOk("UnitHealth", "UnitHealthMax")
	if not okCap then return nil end
	local name
	if type(UnitName) == "function" then
		local okn, vn = pcall(UnitName, "target")
		if okn and type(vn) == "string" and vn ~= "" then name = vn end
	end
	if not name then return nil end
	local pct = tonumber(sc.targetHpPct)
	if pct then return string.format("目标 %s %d%%", name, pct) end
	return "目标 " .. name
end

--[追踪光环行: 只显示声明过的命中项(带层数), 未声明/无命中一律 nil]
function HudPanels.buildAuraText()
	local sc = sceneRef()
	if type(sc) ~= "table" then return nil end
	if not HudPanels.capOk("auraScan") then return nil end
	if not tonumber(sc.auraTracked) or sc.auraTracked <= 0 then return nil end
	local list = sc.auraList
	if type(list) ~= "table" or #list == 0 then return nil end
	local parts = {}
	for i = 1, #list do
		local e = list[i]
		local nm = type(e) == "table" and e.name or nil
		local cnt = type(e) == "table" and tonumber(e.count) or nil
		if type(nm) == "string" and nm ~= "" then
			parts[#parts + 1] = (cnt and cnt > 1) and (nm .. "×" .. tostring(cnt)) or nm
		end
	end
	if #parts == 0 then return nil end
	return table.concat(parts, " · ")
end

-- ============================================================
-- §2 淡出（状态切换退出用；空闲即停，不是常驻 OnUpdate）
-- ============================================================
local function fadeStep(_, dt)
	for i = #fadeList, 1, -1 do
		local f = fadeList[i]
		f.t = f.t + (dt or 0)
		local left = FADE_TIME - f.t
		if left <= 0 then
			f.fs:SetAlpha(1)
			f.fs:SetText("")
			f.fs:Hide()
			table.remove(fadeList, i)
			stats.clears = stats.clears + 1
		else
			f.fs:SetAlpha(left / FADE_TIME)
		end
	end
	if #fadeList == 0 and fadeFrame then fadeFrame:Hide() end
end

local function ensureFadeFrame()
	if fadeFrame then return fadeFrame end
	fadeFrame = CreateFrame("Frame")
	fadeFrame:SetScript("OnUpdate", fadeStep)
	fadeFrame:Hide()
	bumpFrames()
	return fadeFrame
end

function HudPanels.fadeActive() return (fadeFrame and fadeFrame:IsShown()) and true or false end
--[测试/诊断口: 手动推进淡出(与真实 OnUpdate 同一实现)]
function HudPanels.fadeTick(dt) fadeStep(fadeFrame, dt or FADE_TIME) end
function HudPanels.pendingFades() return #fadeList end

local function cancelFade(fs)
	for i = #fadeList, 1, -1 do
		if fadeList[i].fs == fs then table.remove(fadeList, i) end
	end
end

--[立即清空: S4(能力缺失) 与"未声明"走这条, 绝不留旧值]
function HudPanels.clearRow(fs)
	if not fs then return end
	cancelFade(fs)
	fs:SetAlpha(1)
	fs:SetText("")
	fs:Hide()
	stats.clears = stats.clears + 1
end

--[淡出退出: 状态切换(如 S2 → S1)走这条, 先降 alpha 再清空]
function HudPanels.fadeRow(fs)
	if not fs then return end
	cancelFade(fs)
	if not fs:IsShown() then
		fs:SetText("")
		fs:Hide()
		return
	end
	fadeList[#fadeList + 1] = { fs = fs, t = 0 }
	stats.fades = stats.fades + 1
	ensureFadeFrame():Show()
end

-- ============================================================
-- §3 行元素（Ensure 一次复用，不重建）
-- ============================================================
function HudPanels.ensureTargetRow(panel)
	panel = panel or (HudManager and type(HudManager.host) == "function" and HudManager.host()) or nil
	if targetFS or not panel then return targetFS end
	targetFS = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	targetFS:SetJustifyH("LEFT")
	targetFS:SetTextColor(0.92, 0.92, 0.92)
	targetFS:SetText("")
	targetFS:Hide()
	bumpRegions()
	return targetFS
end
function HudPanels.targetRow() return targetFS end
--[当前真正显示在行上的文本(冒烟断言"不显示陈旧值"读这个, 而不是现算出来的期望值)]
function HudPanels.targetText() return targetFS and targetFS:GetText() or nil end
--[单一所有者出口: 布局层(切回 classic / 摆位)不许自己 SetText/Hide, 统一走这里.]
-- 立即清空(不走淡出): classic 恢复是"视觉无残留"的硬要求, 悬空的淡出只会留下半透明旧值]
function HudPanels.hideTargetRow() HudPanels.clearRow(targetFS) end

function HudPanels.ensureAuraLine(panel)
	panel = panel or (HudManager and type(HudManager.host) == "function" and HudManager.host()) or nil
	if auraFS or not panel then return auraFS end
	auraFS = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	auraFS:SetJustifyH("LEFT")
	auraFS:SetTextColor(0.98, 0.82, 0.42)
	auraFS:SetText("")
	auraFS:Hide()
	bumpRegions()
	return auraFS
end
function HudPanels.auraLine() return auraFS end
function HudPanels.auraText() return auraFS and auraFS:GetText() or nil end

-- ============================================================
-- §4 显示条件（单一真源：调度层与本文件的 paint 都读这一组）
-- ============================================================
--[职责布局是否已经要了一行目标状态(UI/HudLayout.lua 的 auto 几何): 两边不能各画一行]
function HudPanels.layoutWantsTarget()
	local HL = HuaGuDuo.HudLayout
	if not (HL and type(HL.state) == "function") then return false end
	local okc, st = pcall(HL.state)
	if not okc or type(st) ~= "table" then return false end
	local g = st.geom
	return (type(g) == "table" and type(g.target) == "table" and g.target.show == true) and true or false
end

--[目标行是否该出现:
--   1) 能力缺失(UnitHealth/UnitHealthMax 任一不可用) → 不出现(S4, 由调度层标记);
--   2) 无有效目标/目标已死 → 不出现(不显示上一目标的残留);
--   3) 职责布局要了这行 → 出现(保持 P1 的 ranged/tank 语义);
--   4) 否则只在 S2(需关注) 出现 —— 普通战斗不新增常驻装饰。
function HudPanels.targetWanted()
	local sc = sceneRef()
	if type(sc) ~= "table" or not sc.hasTarget or sc.targetDead then return false end
	if not HudPanels.capOk("UnitHealth", "UnitHealthMax") then return false end
	if HudPanels.layoutWantsTarget() then return true end
	return stateLevel() == 2
end

--[光环行是否该出现: 必须"声明过 + 有命中", 且只在 S2; 未声明即不显示(不猜)]
function HudPanels.auraWanted()
	local sc = sceneRef()
	if type(sc) ~= "table" then return false end
	if not HudPanels.capOk("auraScan") then return false end
	if not tonumber(sc.auraTracked) or sc.auraTracked <= 0 then return false end
	if type(sc.auraList) ~= "table" or #sc.auraList == 0 then return false end
	return stateLevel() == 2
end

-- ============================================================
-- §5 摆位（默认贴信息带下方；职责布局可用 placeTarget 接管）
-- ============================================================
local targetPlacedBy = nil -- "layout" | nil

function HudPanels.layoutRows()
	local panel = HudManager and type(HudManager.host) == "function" and HudManager.host() or nil
	if not panel then return end
	local d = _G.HuaGuDuoDB
	local scale = tonumber(type(d) == "table" and d.scale) or 1
	local w = panel.GetWidth and (panel:GetWidth() or 200) or 200
	local h = math.max(10, math.floor(ROW_H * scale + 0.5))
	if targetFS then
		if targetPlacedBy ~= "layout" then
			targetFS:ClearAllPoints()
			targetFS:SetPoint("TOP", panel, "BOTTOM", 0, -ROW_GAP)
			targetFS:SetWidth(math.max(120, w))
			targetFS:SetHeight(h)
		end
	end
	if auraFS then
		auraFS:ClearAllPoints()
		if targetFS and targetFS:IsShown() and targetPlacedBy ~= "layout" then
			auraFS:SetPoint("TOP", targetFS, "BOTTOM", 0, -ROW_GAP)
		else
			auraFS:SetPoint("TOP", panel, "BOTTOM", 0, -ROW_GAP)
		end
		auraFS:SetWidth(math.max(120, w))
		auraFS:SetHeight(h)
	end
end

--[职责布局摆位入口: spec 为 nil 表示"这一套职责不要目标行"(交回默认摆法)]
function HudPanels.placeTarget(spec, env)
	local fs = targetFS
	if not fs then return end
	stats.placed = stats.placed + 1
	if type(spec) ~= "table" then
		targetPlacedBy = nil
		HudPanels.layoutRows()
	else
		local fkey, point = tostring(spec.ref or ""):match("^(%w+)%.(%w+)$")
		local holder = env or {}
		local frame = (fkey and holder[fkey]) or holder.panel
		if frame and point then
			targetPlacedBy = "layout"
			fs:ClearAllPoints()
			fs:SetPoint(spec.anchor or "TOP", frame, point, spec.dx or 0, spec.dy or 0)
			if spec.w then fs:SetWidth(spec.w) end
			if spec.h then fs:SetHeight(spec.h) end
		end
	end
	--[几何变化不改变 S 状态, 但"这一套职责要不要目标行"变了; 若与模块当前显隐不一致,
	-- 立刻让调度层对账一次(只在真正不一致时才刷新, 稳态不会来回跑)]
	local HM = HuaGuDuo.HudManager
	local m = HM and HM.modules and HM.modules["hud.target"]
	if m and type(HM.refresh) == "function" and (m.shown and true or false) ~= HudPanels.targetWanted() then
		HM.refresh(true)
	end
end
HudPanels.placedBy = function() return targetPlacedBy end

-- ============================================================
-- §6 绘制
-- ============================================================
local function paint(fs, txt)
	if not fs then return false end
	cancelFade(fs)
	if type(txt) == "string" and txt ~= "" then
		fs:SetText(txt)
		fs:SetAlpha(1)
		fs:Show()
		stats.paints = stats.paints + 1
		return true
	end
	HudPanels.clearRow(fs)
	return false
end
HudPanels.paint = paint

function HudPanels.paintTarget()
	local fs = HudPanels.ensureTargetRow()
	if paint(fs, HudPanels.buildTargetText()) then HudPanels.layoutRows() return true end
	return false
end
function HudPanels.paintAura()
	local fs = HudPanels.ensureAuraLine()
	if paint(fs, HudPanels.buildAuraText()) then HudPanels.layoutRows() return true end
	return false
end

-- ============================================================
-- §7 接入调度层（显隐/密度/限额/错误隔离全部复用 HudManager 的既有规则）
-- ============================================================
if HudManager and type(HudManager.register) == "function" then
	HudManager.register("hud.target", {
		priority = 2, category = "target",
		desc = "目标状态行(名字+生命%; 能力缺失即隐藏, 不显示 0 值/陈旧值)",
		displayGroup = "target",
		densities = { "minimal", "standard", "assist" },
		--[S0 非战斗/ S3 紧急 都不出; S1 只在职责布局要这行时出; S2 需关注必出]
		states = { s0 = false, s1 = true, s2 = true, s3 = false },
		caps = { "UnitHealth", "UnitHealthMax" },
		Ensure = function() HudPanels.ensureTargetRow() end,
		cond = function() return HudPanels.targetWanted() end,
		Show = function() HudPanels.paintTarget() end,
		Refresh = function() HudPanels.paintTarget() end,
		Layout = function() HudPanels.layoutRows() end,
		Hide = function(ctx)
			--[能力缺失(S4)与"内容消失"必须立刻清空: 淡出期间还挂着旧数值就是"显示陈旧值";
			-- 只有状态切换(S2→S1/S0)才走淡出]
			if type(ctx) == "table" and (ctx.s4 or ctx.hideBy == "cond" or ctx.hideBy == "suspend") then
				if ctx.s4 then stats.s4 = stats.s4 + 1 end
				HudPanels.clearRow(targetFS)
			else
				HudPanels.fadeRow(targetFS)
			end
		end,
	})

	HudManager.register("hud.aura", {
		priority = 2, category = "aura",
		desc = "追踪光环行(只显示专精声明过的关键触发光环; 未声明不显示)",
		displayGroup = "aura",
		densities = { "minimal", "standard", "assist" },
		--[只在 S2 需关注时突出; 未声明/无命中一律不出现]
		states = { s0 = false, s1 = false, s2 = true, s3 = false },
		caps = { "auraScan" },
		Ensure = function() HudPanels.ensureAuraLine() end,
		cond = function() return HudPanels.auraWanted() end,
		Show = function() HudPanels.paintAura() end,
		Refresh = function() HudPanels.paintAura() end,
		Layout = function() HudPanels.layoutRows() end,
		Hide = function(ctx)
			if type(ctx) == "table" and (ctx.s4 or ctx.hideBy == "cond" or ctx.hideBy == "suspend") then
				if ctx.s4 then stats.s4 = stats.s4 + 1 end
				HudPanels.clearRow(auraFS)
			else
				HudPanels.fadeRow(auraFS)
			end
		end,
	})
end

-- ============================================================
-- §8 诊断读数（/hgd hudstats 追加一行）
-- ============================================================
function HudPanels.report()
	local function has(v) return type(v) == "string" and v ~= "" end
	return string.format("   行: 目标=%s(%s) 光环=%s(%s) 绘制=%d 淡出=%d 清空=%d S4清空=%d",
		HudPanels.targetWanted() and "需要" or "不需要",
		has(HudPanels.targetText()) and "有文本" or "空",
		HudPanels.auraWanted() and "需要" or "不需要",
		has(HudPanels.auraText()) and "有文本" or "空",
		stats.paints, stats.fades, stats.clears, stats.s4)
end

return HudPanels
