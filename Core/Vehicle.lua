--[[
Core/Vehicle.lua 花咕朵输出助手 - 载具战处理（M7 / feat/ui-vehicle）

职责（只做这四件事）:
  1. 判定"玩家此刻在不在载具里": 一律问 Core/Compat.InVehicle(三条 API 级联在兼容层),
     本文件不直接调 Unit* API, 也不按版本号猜;
  2. 三档策略: autoOff(默认, 进载具即休眠) / keep(保持本职循环) / custom(载具循环);
  3. 把策略结论推给运行层(只设一个暂停标记, 由 Executor/UI 自己读), 不重建任何受保护帧;
  4. 载具循环槽: 复用 APL 导入/导出链路(APLImporter + HuaGuDuoDB.importedAPLs), 不另造解析器。

边界:
  - 不自动施法、不自动选目标: 本文件没有任何 CastSpell/TargetUnit/宏投递;
  - 进入/退出载具只改 Executor._vehiclePaused 与一条轻量提示帧的显隐, 不碰安全按钮、
    不改键位、不要求 /reload; 重复进出/进出战斗均幂等(状态没变就什么都不做);
  - 不改存档里用户原有的开关: 暂停是独立标记, 出载具只清本标记,
    所以"进载具前插件是关的"出来仍然是关的;
  - 仓库没有可离线验证的奥杜尔载具技能数据 → 不内置任何载具循环, 只留空槽 + 导入位.

对外（供面板/冒烟/诊断）:
  VE.state()        只读快照: inVehicle/via/mode/paused/aplConfigured/reason/text
  VE.inVehicle()    当前是否在载具里
  VE.mode()         当前档位 autoOff|keep|custom
  VE.setMode(m)     手动切档(可载具内切; 只写存档 + 重新应用, 不施法不选目标)
  VE.isPaused()     推荐是否处于载具休眠(Executor/UI 读这个)
  VE.hidesHud()     HUD 是否应隐藏(与 isPaused 同口径, 单独取名便于 UI 语义)
  VE.blocksKey()   推荐按键是否应被吞掉(autoOff 与 custom 都吞, keep 不吞)
  VE.sync(reason)   重新探测并应用(事件/轮询/登录都走这里, 幂等)
  VE.apl()          当前载具循环 APL 对象(nil=未配置)
  VE.hasAPL()       载具循环是否已配置
  VE.recommend()    custom 档下一次载具推荐 {id,name,icon} (nil=无可用推荐)
  VE.text()         轻量提示当前文案(nil=不显示)
  VE.APL_KEY        载具循环槽的注册键("VEHICLE:DEFAULT")
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.Vehicle then return HuaGuDuo.Vehicle end

local Compat = HuaGuDuo.Compat
if not Compat then return nil end

local VE = {}
HuaGuDuo.Vehicle = VE

-- ============================================================
-- §1 常量
-- ============================================================
local MODE_AUTOOFF, MODE_KEEP, MODE_CUSTOM = "autoOff", "keep", "custom"
VE.MODES = { MODE_AUTOOFF, MODE_KEEP, MODE_CUSTOM }
VE.MODE_LABEL = { autoOff = "进入载具即暂停", keep = "保持本职循环", custom = "载具循环" }
VE.DEFAULT_MODE = MODE_AUTOOFF

--[载具循环槽的注册键: 复用 Importer 的 "CLASS:SPEC" 切分口径(任意 "X:Y" 都合法),
-- 用 VEHICLE 这个不存在的职业名占位, 保证永远不会被 APLLoader 当成某专精挂载]
VE.APL_KEY = "VEHICLE:DEFAULT"
local APL_KEY = VE.APL_KEY
local APL_SLOT_NAME = "载具循环"

local POLL_INTERVAL = 0.5 --[秒: 事件缺失时的兜底轮询; 只比一个布尔值, 可忽略开销]
local TIP_W, TIP_H = 260, 22

-- ============================================================
-- §2 取数
-- ============================================================
local function gdb()
	return _G.HuaGuDuoDB
end

local function curMode()
	local d = gdb()
	local m = type(d) == "table" and d.vehicleMode or nil
	if m ~= MODE_AUTOOFF and m ~= MODE_KEEP and m ~= MODE_CUSTOM then return VE.DEFAULT_MODE end
	return m
end

-- ============================================================
-- §3 载具循环槽（复用 APLImporter 的导入/选择/持久化）
-- ============================================================
--[槽位是一个"永远存在但默认不可用"的空壳: 没有 Callback/ActionList, 所以任何路径都推荐不出东西,
-- 也不会回落到本职 APL(本职 APL 挂在 CLASS:SPEC 键下, 与本槽互不相干).
-- 有了这个空壳, Importer.registerImported 的"未知专精"校验才能通过, 导入/持久化/登录重载全部走既有链路]
local function ensureSlot()
	local pools = HuaGuDuo.APLs
	if type(pools) ~= "table" then return end
	local c = pools.VEHICLE
	if type(c) ~= "table" then
		c = {}
		pools.VEHICLE = c
	end
	if type(c.DEFAULT) ~= "table" then
		c.DEFAULT = { key = APL_KEY, Name = APL_SLOT_NAME .. "（未配置）" }
	end
end
ensureSlot()

local function isUsableAPL(apl)
	return type(apl) == "table" and type(apl.Callback) == "function" and type(apl.ActionList) == "table"
end

--[取当前选中的载具循环: 只认 VEHICLE:DEFAULT 槽里"可跑的"对象;
-- 空壳/半成品一律返回 nil → custom 档显示"未配置", 不回落本职 APL]
function VE.apl()
	local pools = HuaGuDuo.APLs
	local apl = type(pools) == "table" and pools.VEHICLE and pools.VEHICLE.DEFAULT or nil
	if isUsableAPL(apl) then return apl end
	return nil
end

function VE.hasAPL()
	return VE.apl() ~= nil
end

-- 载具循环槽的方案列表(面板"已配置/未配置"要用)
function VE.profiles()
	local imp = HuaGuDuo.APLImporter
	if not (imp and imp.getProfiles) then return {} end
	local ok, list = pcall(imp.getProfiles, APL_KEY)
	if ok and type(list) == "table" then return list end
	return {}
end

--[导入载体: 面板把用户粘贴的文本交给这里. 复用 importAndPersist(沙箱编译 + 落库 importedAPLs),
-- 成功后用 Importer.select 把槽指针指到该方案(select 内部只重指 APLs 指针, 不切专精 APL)]
function VE.importAPL(id, name, body)
	local imp = HuaGuDuo.APLImporter
	if not (imp and imp.importAndPersist) then return false, "APL 导入模块未加载" end
	ensureSlot()
	local ok, res = imp.importAndPersist(APL_KEY, { id = id, name = name, source = "vehicle", body = body })
	if not ok then return false, res end
	if imp.select then pcall(imp.select, APL_KEY, id) end
	VE.sync("apl_import")
	return true, res
end

function VE.deleteAPL(id)
	local imp = HuaGuDuo.APLImporter
	if not (imp and imp.delete) then return false, "APL 导入模块未加载" end
	local ok, delOk, payload = pcall(imp.delete, APL_KEY, id)
	if not ok then return false, delOk end
	if not delOk then return false, payload end
	--[删光后 Importer.applySelection 没有可选项(载具槽没有内置方案), 指针会滞留在被删对象上;
	-- 这里显式回到空壳, 保证 custom 档立刻变回"未配置", 而不是继续推荐已删除的循环]
	if #VE.profiles() == 0 then
		local pools = HuaGuDuo.APLs
		if type(pools) == "table" and type(pools.VEHICLE) == "table" then
			pools.VEHICLE.DEFAULT = { key = APL_KEY, Name = APL_SLOT_NAME .. "（未配置）" }
		end
	end
	VE.sync("apl_delete")
	return true, payload
end

--[导出载体: 直接从存档 importedAPLs 取原文(与经典面板"查看APL方案"同一份数据源),
-- 只读, 不改任何状态]
function VE.exportAPLBody()
	local imp = HuaGuDuo.APLImporter
	local list = VE.profiles()
	if #list == 0 then return nil end
	local selId = list[#list].id
	if imp and imp.getSelectedId then
		local ok, id = pcall(imp.getSelectedId, APL_KEY)
		if ok and id and id ~= "builtin" then selId = id end
	end
	local db = gdb()
	local lst = type(db) == "table" and db.importedAPLs and db.importedAPLs[APL_KEY] or nil
	if type(lst) == "table" then
		for _, e in ipairs(lst) do
			if tostring(e and e.id) == tostring(selId) then return e.body, selId, e.name end
		end
	end
	return nil, selId
end

-- ============================================================
-- §4 推荐求值（custom 档, 只算出"提示什么", 不产生任何施法载荷）
-- ============================================================
-- Callback 返回的可能是真实技能 ID, 也可能是合成 ID(>=8000000)或负 ID 宏行;
-- 先按 Executor 同一口径在 ActionList 里找行(行[1] == 返回值的行), 找不到再按名字解析.
local function resolveRow(apl, id)
	local list = apl.ActionList
	if type(list) ~= "table" then return nil end
	for i = 1, #list do
		local r = list[i]
		if type(r) == "table" and tonumber(r[1]) == id then return r end
	end
	return nil
end

local function recommendOnce()
	local apl = VE.apl()
	if not apl then return nil end
	local E = HuaGuDuo.Engine
	if E and E.beginFrame then pcall(E.beginFrame) end
	local ok, id = pcall(apl.Callback)
	if not ok or type(id) ~= "number" or id == 0 then return nil end
	local row = resolveRow(apl, id)
	local name, icon
	if row then
		icon = row[4]
		local macro = type(row[3]) == "string" and row[3] or nil
		if macro then
			name = macro:match("/[Cc][Aa][Ss][Tt]%s+([^%s\\n]+)")
		end
	end
	if not name then name = Compat.SpellName(id) end
	if not icon and id > 0 and id < 8000000 then
		local okT, tex = pcall(Compat.SpellTexture, id)
		if okT then icon = tex end
	end
	if not name then return nil end
	return { id = id, name = tostring(name), icon = icon }
end

function VE.recommend()
	return recommendOnce()
end

-- ============================================================
-- §5 状态机（幂等: 状态没变就什么都不做）
-- ============================================================
local st = {
	inVehicle = false,
	via = nil,
	mode = VE.DEFAULT_MODE,
	paused = false,
	aplConfigured = false,
	reason = "init",
	lastSync = 0,
	enters = 0,   --[审计口: 累计"进入载具"次数(重复进出用)]
	exits = 0,
	changes = 0,  --[审计口: 累计真正改变休眠状态次数(幂等性用)]
}

VE.state = function()
	local rec = nil
	if st.mode == MODE_CUSTOM and st.inVehicle then rec = recommendOnce() end
	return {
		inVehicle = st.inVehicle,
		via = st.via,
		mode = st.mode,
		paused = st.paused,
		aplConfigured = st.aplConfigured,
		reason = st.reason,
		enters = st.enters,
		exits = st.exits,
		changes = st.changes,
		supported = Compat.VehicleSupport() == true,
		recommend = rec,
		text = VE.text(),
	}
end

function VE.inVehicle() return st.inVehicle end
function VE.mode() return st.mode end
function VE.isPaused() return st.paused end
function VE.hidesHud() return st.paused end

--[按键闸门: autoOff(休眠)与 custom(只提示不代打)都不许把推荐按键当施法键用;
-- keep 档完全放行(与没有载具系统时的行为一致)]
function VE.blocksKey()
	if not st.inVehicle then return false end
	return st.mode == MODE_AUTOOFF or st.mode == MODE_CUSTOM
end

-- ============================================================
-- §6 轻量提示（一条 FontString, 不占 HUD 常驻位置, 不进 HudManager 的临时提示层）
-- ============================================================
--[为什么不用 HudManager.push: 休眠时 HUD 整体 hidden, 临时提示层也会随 host 一起隐藏,
-- 用户就看不到"载具战: 插件已暂停". 这里用独立的一行文本, 只显示在载具期间]
local tip
local tipText

local function ensureTip()
	if tip then return tip end
	tip = CreateFrame("Frame", nil, UIParent)
	tip:SetSize(TIP_W, TIP_H)
	tip:SetPoint("CENTER", UIParent, "CENTER", 0, -180)
	tip:SetFrameStrata("MEDIUM")
	tip:EnableMouse(false)
	local bg = tip:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(tip)
	--[2027-01-02 实机修复: SetTexture(r,g,b,a) 在当前客户端被当"缺失贴图"回退成纯绿,
	-- 纯色底一律 WHITE8X8 + 顶点色(Vehicle 只此一处, 不另立辅助函数)]
	bg:SetTexture("Interface\\Buttons\\WHITE8X8")
	bg:SetVertexColor(0, 0, 0, 0.55)
	tipText = tip:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	tipText:SetPoint("CENTER", tip, "CENTER", 0, 0)
	tipText:SetJustifyH("CENTER")
	tipText:SetTextColor(1, 0.86, 0.45, 1)
	tip:Hide()
	return tip
end

function VE.text()
	if not st.inVehicle then return nil end
	if st.mode == MODE_AUTOOFF then return "载具战：插件已暂停" end
	if st.mode == MODE_CUSTOM then
		if not st.aplConfigured then return "载具循环：未配置（不推荐，不回落本职循环）" end
		local rec = recommendOnce()
		if rec then return "载具循环：" .. rec.name end
		return "载具循环：暂无可用技能"
	end
	return nil
end

local function paintTip()
	local txt = VE.text()
	if not tip then
		if txt == nil then return end
		ensureTip()
	end
	if txt == nil then
		tip:Hide()
		return
	end
	if tipText then tipText:SetText(txt) end
	tip:Show()
end

-- ============================================================
-- §7 应用（唯一出口）
-- ============================================================
local function detect()
	if not Compat.VehicleSupport() then return false, nil end
	local inV, via = Compat.InVehicle("player")
	return inV and true or false, via
end

local function setPaused(v)
	v = v and true or false
	if st.paused == v then return false end
	st.paused = v
	st.changes = st.changes + 1
	--[运行层只有一个标记: Executor 每帧求值前读它(暂停=清推荐载荷), UI 计算 HUD 基础可见性时读它.
	-- 不调用 setEnabled/不写存档 → 用户原来的开关状态原样保留]
	local ex = HuaGuDuo.Executor
	if ex then ex._vehiclePaused = v end
	local u = HuaGuDuo.UI
	if u and u.applyHudVisibility then pcall(u.applyHudVisibility) end
	local hm = HuaGuDuo.HudManager
	if hm and hm.refresh then pcall(hm.refresh, true) end
	return true
end

--[sync(reason, opts): 重新探测 + 重算档位 + 推给运行层. 幂等: 状态没变时只更新 reason,
-- 不重复刷 HUD, 也不重复弹提示(重复进出载具因此不会抖动/刷屏)]
function VE.sync(reason, opts)
	opts = opts or {}
	local was = st.inVehicle
	local inV, via = detect()
	st.inVehicle = inV
	st.via = via
	st.mode = curMode()
	st.aplConfigured = VE.hasAPL()
	st.reason = tostring(reason or "sync")
	local now = (type(GetTime) == "function" and GetTime()) or 0
	st.lastSync = now
	if inV and not was then st.enters = st.enters + 1 end
	if was and not inV then st.exits = st.exits + 1 end

	--[休眠口径: autoOff 进载具即休眠; custom 也休眠(推荐改由载具循环槽给, 只提示不代打);
	-- keep 永不休眠 = 与没有载具系统时完全一致]
	local pause = inV and (st.mode == MODE_AUTOOFF or st.mode == MODE_CUSTOM)
	setPaused(pause)
	paintTip()

	--[诊断痕迹: 只有 /hgd vehicle 会打印, 平时不刷屏]
	if opts.verbose or reason == "vehicle_enter" or reason == "vehicle_exit" then
		VE._lastLog = string.format("inVehicle=%s via=%s mode=%s paused=%s apl=%s",
			tostring(st.inVehicle), tostring(st.via), tostring(st.mode),
			tostring(st.paused), tostring(st.aplConfigured))
	end
	return st
end

function VE.setMode(m, silent)
	if m ~= MODE_AUTOOFF and m ~= MODE_KEEP and m ~= MODE_CUSTOM then
		return false, "未知档位: " .. tostring(m)
	end
	local d = gdb()
	if type(d) == "table" then d.vehicleMode = m end
	st.mode = m
	VE.sync("mode_change")
	if not silent then
		if m == MODE_AUTOOFF then
			print("花咕朵[载具] 已切到「进入载具即暂停」")
		elseif m == MODE_KEEP then
			print("花咕朵[载具] 已切到「保持本职循环」")
		else
			print("花咕朵[载具] 已切到「载具循环」（只提示，不代打；未配置时不会回落本职循环）")
		end
	end
	return true
end

-- ============================================================
-- §8 事件与轮询
-- ============================================================
local ev = CreateFrame("Frame")
local function onVehicleEvent(reason, unit)
	--[部分内核的 UNIT_*_VEHICLE 会带 unit 参数, 也有不带的; 只有 player(或 nil) 才处理]
	if unit ~= nil and unit ~= "player" then return end
	VE.sync(reason)
end

if Compat.VehicleSupport() then
	--[老客户端没有这两个事件: RegisterEvent 会抛错, 所以逐个 pcall 降级(不是忽略报错, 是该端确实没有)]
	pcall(ev.RegisterEvent, ev, "UNIT_ENTERED_VEHICLE")
	pcall(ev.RegisterEvent, ev, "UNIT_EXITED_VEHICLE")
end
pcall(ev.RegisterEvent, ev, "PLAYER_ENTERING_WORLD")
pcall(ev.RegisterEvent, ev, "PLAYER_LOGIN")
pcall(ev.RegisterEvent, ev, "PLAYER_DEAD")
pcall(ev.RegisterEvent, ev, "PLAYER_ALIVE")
ev:SetScript("OnEvent", function(_, event, unit)
	if event == "UNIT_ENTERED_VEHICLE" then
		onVehicleEvent("vehicle_enter", unit)
	elseif event == "UNIT_EXITED_VEHICLE" then
		onVehicleEvent("vehicle_exit", unit)
	elseif event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_LOGIN" then
		VE.sync("login_or_world")
	elseif event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" then
		VE.sync("death_or_revive")
	end
end)

--[兜底轮询: 事件按客户端不同可能只给其中一个, 漏事件时表现为"出载具还暂停着, 必须 /reload".
-- 0.5s 比一次布尔读取, 且只在载具 API 存在的端注册]
local acc = 0
if Compat.VehicleSupport() then
	local poll = CreateFrame("Frame")
	poll:SetScript("OnUpdate", function(_, dt)
		acc = acc + (dt or 0)
		if acc < POLL_INTERVAL then return end
		acc = 0
		VE.sync("poll")
	end)
end

--[加载即同步一次: 登录时就坐在载具里(重载/掉线回来)也能立刻进入正确状态]
pcall(VE.sync, "load")

return VE
