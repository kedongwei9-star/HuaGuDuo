--[[
UI/Settings6.lua  5.0.0 六页设置面板（feat/settings-6page）

定位：
  这是默认设置面板（左侧 5 页 + 右侧可滚动内容）。旧的四页签面板（UI/UI.lua 里的
  HuaGuDuoConfig）**保留一版**，从"高级与诊断 → 经典设置入口"以及 /hgd classic 进入，
  两套界面共用同一份设置键注册表（UI.SETTINGS.keys）、同一份存档（HuaGuDuoDB）、
  同一套即时生效出口（UI.applyScale / applyHudVisibility / applyHudAlpha / Executor.set* …），
  不复制推荐逻辑、不复制 APL 数据。

边界（与任务书一致）：
  - 只推荐不代打：本文件不碰 Engine/Executor 的推荐与施法判定，只改显示/开关；
  - 不改 APL 推荐逻辑、皮肤系统、四端实机；版本差异仍在 Core/Compat.lua；
  - 所有旧存档键原样保留；新增键只有 db.ui / db.hudAlpha / db.perfTier 三个，且只加不改；
  - 不升 CONFIG_VERSION（migrateConfig 的语义没变）；
  - 战斗安全：面板只创建普通 Frame/Button，不调用受保护函数。

对外（供冒烟与其它模块）：
  HuaGuDuo.Settings6 / UI.Settings6
  S6.open(page) / S6.close() / S6.toggle()
  S6.state()           当前页/行数/置顶/搜索结果/高亮/分组展开数（只读审计口）
  S6.search(q)         返回命中列表（中文/英文/拼音首字母）
  S6.jump(page, key[, gid]) 跳页 → 展开命中组 → 高亮该行
  S6.pins()            置顶项副本
  S6.addPin(kind,id) / S6.removePin(kind,id) / S6.movePin(kind,id,dir) / S6.renamePin(kind,id,label)
  S6.resetPage(n)      分区重置（只动该页注册表键，返回被重置键清单）
  S6.resetAll()        全量恢复默认（返回被重置键清单；UI 侧按钮有二次确认）
  S6.pageOf(key)       键 → 面板页号（来自注册表 spage）
  S6.groups(page)      分组只读快照 { total, open, ids, openIds }
  S6.setGroup(page,gid,open) / S6.expandAll(page) / S6.collapseAll(page) / S6.resetGroups(page)
  S6.openVehicleAPL(mode) / S6.deleteVehicleAPL()   载具循环槽的导入/查看/清除
  UI.showPage(1..4)    旧页号映射到新页（1→常用, 2→HUD显示, 3→循环与推荐, 4→治疗与驱散）

分级（feat/ui-vehicle A）：
  页面 → 折叠组 → 控件，最多两层，没有第三层窗口。组 = 原先的卡片(beginGroup/endGroup)，
  默认只展开每页第 1 组，高级与诊断页(5)全折叠；展开态存 db.ui.groups["<页>:<组>"]（按账号）。
  折叠只 Hide 组体：控件数量、搜索索引、重置清单、置顶跳转全部照旧。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local UI = HuaGuDuo.UI
local SETTINGS = UI and UI.SETTINGS
if not SETTINGS then return end
local S6 = {}
HuaGuDuo.Settings6 = S6
UI.Settings6 = S6

-- ============================================================
-- §1 常量与取数
-- ============================================================
local W, H = 780, 566
local NAV_W, HEAD_H, PAD = 132, 46, 12
local SCROLL_W = W - NAV_W - PAD - 18
local CARD_W = SCROLL_W - 8
local ROW_H, INFO_H, SLIDER_H = 30, 26, 36
local CARD_HEAD_H, CARD_GAP = 30, 10
local C = UI.C
local function cv(t, a) return t[1], t[2], t[3], a or t[4] end
--[2027-01-02 实机修复(面板整块纯绿): 当前客户端不再把 SetTexture(r,g,b,a) 当"纯色填充",
-- 而是当"贴图路径缺失"回退成纯绿方块(实机截图: 整个设置面板变绿, 文字/控件仍在).
-- 纯色底一律 WHITE8X8 + SetVertexColor: 颜色仍逐处可变(hover/选中/主题色/透明度),
-- 只是"贴图"永远是一个四端都真实存在的白块. 文件贴图(路径字符串)调用不受影响]
local WHITE = "Interface\\Buttons\\WHITE8X8"
local function gdb() return _G.HuaGuDuoDB or {} end

-- 注册表按 key 建索引（页面/类型/默认值/枚举/边界只认这一份）
local KM = {}
for _, e in ipairs(SETTINGS.keys) do KM[e.key] = e end

local PAGES = {
	{ id = 1, label = "常用", kw = "changyong common pin" },
	{ id = 2, label = "循环与推荐", kw = "xunhuanyutuijian rotation apl recommend" },
	{ id = 3, label = "HUD 显示", kw = "hud xianshi display" },
	{ id = 4, label = "治疗与驱散", kw = "zhiliao yuqusan heal dispel" },
	{ id = 5, label = "高级与诊断", kw = "gaoji yuzhenduan advanced diag" },
}
--[旧页号 → 新页号: 旧"基本"落在常用, 旧"显示"落在 HUD, 旧"输出"落在循环, 旧"治疗"落在治疗页.
-- showPage(1..4) 必须按这张表走, 错位会让 /hgd 与角标菜单打开错误的页]
local LEGACY_TO_NEW = { 1, 3, 2, 4 }
S6.legacyPageMap = LEGACY_TO_NEW

-- 行文案/悬浮说明/搜索关键词（中文 + 英文 + 拼音首字母）
local META = {
	enabled = { "启用插件", "开启/关闭整个循环提示功能（只提示，不代打）", "qiyong enable qy cj" },
	keybind = { "按键绑定 1", "主按键（默认 F8）；绑定界面沿用经典面板（同一份键位逻辑）", "anjianjianbang keybind ajbd jianwei jw 键位" },
	keybind2 = { "按键绑定 2", "第二按键（可选），与键位 1 等效", "anjianjianbang2 keybind2 ajbd2 jianwei2 jw2 键位" },
	keybindCycle = { "切换 APL 键", "在当前专精的内置/导入方案间循环切换（可选）", "qiehuan keybindcycle qhap jianwei qiehuanjian 键位" },
	targetMode = { "推荐模式", "智能=按目标数自动；单体=只打单体；多目标=只打 AOE", "tuijianmoshi targetmode tjms" },
	autoRacial = { "自动种族特长", "把种族特长纳入推荐/爆发序列", "zidongzhongzu auto racial zdzz" },
	autoTrinket = { "自动饰品", "把饰品（13/14）纳入推荐/爆发序列", "zidongshipin trinket zbsp" },
	autoPotion = { "自动药水", "把药水纳入推荐/爆发序列", "zidongyaoshui potion zdys" },
	disableAOE = { "禁用 AOE", "强制按单体循环推荐（多目标也不打 AOE）", "jinyong disable aoe jyaoe" },
	showIcon = { "显示技能带", "横向技能信息带显示/隐藏；隐藏后按键施放照常", "xianshijinengdai showicon xsjnd" },
	hideHud = { "隐藏信息带", "只影响信息带显示；推荐计算/按键照常", "yincang hidehud ycxxd" },
	hideInCombat = { "战斗中隐藏", "进战自动隐藏信息带，脱战恢复（只影响显示，推荐/按键照常）", "zhandouzhongyincang hideincombat zzyc" },
	hudFade = { "非战斗渐隐", "非战斗且鼠标不在 HUD 上时整条淡出，进战/移入淡入", "feizhandoujianyin hudfade fzjy" },
	showCD = { "GCD 圈", "GCD 期间中心槽显示转圈节奏（不显示数字）", "gcdquan showcd gcdq" },
	dimCooldown = { "冷却暗化", "技能冷却中中心槽图标自动压暗，就绪恢复全彩", "lengquedianhua dimcooldown lqdh" },
	scale = { "主面板大小", "0.5~3 倍（含信息带），即时生效", "zhumianban scale zmbdx" },
	hudSideScale = { "两侧槽大小", "相对中心槽 0.5~1.0；中心槽恒 100%", "liangcecao hudside lccdx" },
	hudAlpha = { "HUD 透明度", "30%~100%：只影响信息带可见度，渐隐/战斗中规则不变", "toumingdu alpha tmdd" },
	hudCorner = { "角标位置", "角标贴屏幕四角之一；拖动角标会自动吸附并记忆", "jiaobiao hudcorner jbwz" },
	lockPos = { "锁定位置", "锁定后主面板不可拖动（防误拖）；战斗中始终禁止拖动", "suoding lockpos sdwz" },
	hudDensity = { "信息密度", "极简/标准/辅助：只改显示组合，不影响推荐与施法", "xinxmindu density xxmd" },
	hudAutoAdapt = { "场景自动适配", "按战斗/目标/队伍/移动自动调整显示组合", "changjingzidong hudautoadapt cjzd" },
	--[Adaptive HUD P1: 四职责布局. 只改"看什么"(槽位/队伍列), 不改推荐与施法; 默认经典=P0 三槽]
	hudRoleLayout = { "职责布局", "经典=保持 P0 三槽（默认）/ 自动=按专精职责换槽位模板（治疗另含队伍列）", "zhizebuju role layout zzbb" },
	--[Adaptive HUD P3: 模块独立开关(map)与版本化配置档(map). 都只影响显示, 不碰推荐/施法与按键]
	hudModules = { "模块开关", "逐个关闭 HUD 模块（只影响显示；推荐、按键与施法照常）", "mokuai switch mkkg mokuai" },
	hudProfile = { "配置档", "HUD 配置档（版本化纯文本；先预览、确认后才写入）", "peizhidang profile pzd 配置档" },
	hideAutoAttack = { "隐藏普攻兜底", "按专精保存：兜底回普攻时保持上一个技能图标", "yincangpugong hideautoattack ycpg" },
	dispelEnabled = { "一键驱散（治疗）", "仅治疗专精生效；默认关闭；战斗中切换脱战后生效", "yijianqusan dispel yjqs" },
	healThreshold_flash = { "快速治疗阈值", "血量低于该百分比才用快速治疗", "kuaisuzhiliao healflash kszl" },
	healThreshold_tank = { "坦克血量阈值", "坦克低于该血量才吃大治疗", "tanke tankheal tksl" },
	healThreshold_penance = { "苦修血量阈值", "戒律牧专用", "kuxiu penance kxsl" },
	healThreshold_shield = { "盾血量阈值", "戒律牧专用", "dun shield dsl" },
	healThreshold_pom = { "愈合祷言阈值", "神圣/戒律牧专用", "yuhu daoyan pom yhdy" },
	perfTier = { "性能档", "决定推荐求值节流：流畅=每帧 / 均衡 30ms / 省电 60ms", "xingnengdang perf xn d" },
	debugPower = { "调试日志（资源/机制）", "输出资源与机制判定现场到聊天框（排查用，默认关）", "tiaoshirizhi debug dyrz" },
	debugMT = { "法力之潮诊断", "输出法力之潮决策快照（排查用，默认关）", "falazhichao debugmt flzc" },
	useDirectDispatch = { "安全直投", "把当前可施放技能写入安全按钮（A/B 用，默认开）", "anquanzhitou dispatch aqzt" },
	--[M7 载具战: 三档策略. 搜索词给出中文/拼音/英文三路, 便于"载具/zaiju/vehicle"都能命中]
	vehicleMode = { "载具策略", "进入载具后：暂停=休眠（默认）/ 保持=继续本职循环 / 载具循环=只提示导入的载具 APL", "zaiju vehicle zjcl 载具 载具战" },
}

-- 枚举显示名与轮换顺序（值集合仍以注册表 enum 为准）
local ENUM_TXT = {
	hudDensity = { minimal = "极简", standard = "标准", assist = "辅助" },
	hudCorner = { TOPLEFT = "左上", TOPRIGHT = "右上", BOTTOMLEFT = "左下", BOTTOMRIGHT = "右下" },
	targetMode = { smart = "智能", single = "单体", aoe = "多目标" },
	perfTier = { full = "流畅（每帧）", balanced = "均衡（30ms）", economy = "省电（60ms）" },
	vehicleMode = { autoOff = "暂停（默认）", keep = "保持本职循环", custom = "载具循环（只提示）" },
	hudRoleLayout = { classic = "经典（P0 三槽）", auto = "自动（按职责）" },
}
local ENUM_ORDER = {
	hudDensity = { "minimal", "standard", "assist" },
	hudCorner = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" },
	targetMode = { "smart", "single", "aoe" },
	perfTier = { "full", "balanced", "economy" },
	vehicleMode = { "autoOff", "keep", "custom" },
	hudRoleLayout = { "classic", "auto" },
}

-- ============================================================
-- §2 读写与即时生效
-- ============================================================
local function boolGet(key)
	local e = KM[key]
	local def = e and e.def
	local v = gdb()[key]
	if def == false then return v == true end
	if def == true then return v ~= false end
	return v == true
end

local EFFECT = {}
--[每个键改完立刻推给运行层：与经典面板的回调同口径（缩放/显隐/角标/键位/驱散/阈值）]
function EFFECT.enabled(v) local ex = HuaGuDuo.Executor; if ex and ex.setEnabled then ex.setEnabled(v ~= false) end end
function EFFECT.keybind(v) local ex = HuaGuDuo.Executor; if ex and ex.setKeybind then ex.setKeybind(v or "F8") end end
function EFFECT.keybind2(v) local ex = HuaGuDuo.Executor; if ex and ex.setKeybind2 then ex.setKeybind2(v) end end
function EFFECT.keybindCycle(v) local ex = HuaGuDuo.Executor; if ex and ex.setKeybindCycle then ex.setKeybindCycle(v) end end
function EFFECT.scale(v) if UI.applyScale then UI.applyScale(v or 1) end end
function EFFECT.hudSideScale() if UI.applyScale then UI.applyScale(gdb().scale or 1) end end
function EFFECT.showIcon() if UI.applyHudVisibility then UI.applyHudVisibility() end end
function EFFECT.hideHud() if UI.applyHudVisibility then UI.applyHudVisibility() end end
function EFFECT.hideInCombat() if UI.applyHudVisibility then UI.applyHudVisibility() end end
function EFFECT.hudFade() if UI.applyHudAlpha then UI.applyHudAlpha() end end
function EFFECT.hudAlpha() if UI.applyHudAlpha then UI.applyHudAlpha() end end
function EFFECT.hudCorner() if UI.applyBadgeCorner then UI.applyBadgeCorner() end end
function EFFECT.targetMode() if UI.updateModeBadge then UI.updateModeBadge() end end
function EFFECT.hudDensity() if HuaGuDuo.HudManager then HuaGuDuo.HudManager.refresh(true) end end
function EFFECT.hudAutoAdapt() if HuaGuDuo.HudManager then HuaGuDuo.HudManager.refresh(true) end end
--[Adaptive HUD P1: 职责布局改完立刻生效 —— 调度层重算(队伍列/模块显隐) + 布局入口重排(槽位描述)]
function EFFECT.hudRoleLayout()
	if HuaGuDuo.HudManager then HuaGuDuo.HudManager.refresh(true) end
	if UI and UI.layoutHud then UI.layoutHud() end
end
function EFFECT.dispelEnabled() local d = HuaGuDuo.Dispel; if d and d.Sync then d.Sync() end end
function EFFECT.useDirectDispatch(v) local ex = HuaGuDuo.Executor; if ex then ex.useDirectDispatch = v ~= false end end
--[M7 载具: 档位改完立刻让 Vehicle 重算休眠/提示(可载具内切档, 不施法不选目标)]
function EFFECT.vehicleMode() local v = HuaGuDuo.Vehicle; if v and v.sync then v.sync("setting") end end
function EFFECT.healThreshold_flash() local a = HuaGuDuo.APL; if a and a.applyThresholds then a.applyThresholds(gdb()) end end
function EFFECT.healThreshold_tank() if EFFECT.healThreshold_flash then EFFECT.healThreshold_flash() end end
function EFFECT.healThreshold_penance() if EFFECT.healThreshold_flash then EFFECT.healThreshold_flash() end end
function EFFECT.healThreshold_shield() if EFFECT.healThreshold_flash then EFFECT.healThreshold_flash() end end
function EFFECT.healThreshold_pom() if EFFECT.healThreshold_flash then EFFECT.healThreshold_flash() end end
--[性能档映射表只在这里出现一次: 全量/分区重置与手动切换共用]
local PERF_MS = (UI and UI.perfTierMs) or { full = 0, balanced = 0.03, economy = 0.06 }
function EFFECT.perfTier(v)
	gdb().throttleInterval = PERF_MS[v] or 0
end

local function clampFor(key, v)
	local e = KM[key]
	if not e then return nil end
	if e.kind == "num" then
		v = tonumber(v)
		if not v or v ~= v then return nil end
		if e.min and v < e.min then v = e.min end
		if e.max and v > e.max then v = e.max end
		return v
	elseif e.kind == "enum" then
		local set = {}
		for _, x in ipairs(e.enum or {}) do set[x] = true end
		if not set[v] then return nil end
		return v
	elseif e.kind == "bool" then
		return v and true or false
	elseif e.kind == "corner" then
		local ok = { TOPLEFT = 1, TOPRIGHT = 1, BOTTOMLEFT = 1, BOTTOMRIGHT = 1 }
		if not ok[v] then return nil end
		return v
	end
	return v
end

-- ============================================================
-- §3 置顶项（db.ui.pinned；可增删改、可重排）
-- ============================================================
local DEFAULT_PINS = {
	{ kind = "key", id = "enabled" },
	{ kind = "action", id = "apl" },
	{ kind = "key", id = "showIcon" },
	{ kind = "action", id = "import" },
	{ kind = "action", id = "export" },
	{ kind = "key", id = "dispelEnabled" },
	{ kind = "action", id = "resetPage" },
	{ kind = "action", id = "reload" },
}
S6.DEFAULT_PINS = DEFAULT_PINS

local function pins()
	local d = gdb()
	if type(d.ui) ~= "table" then d.ui = {} end
	local p = d.ui.pinned
	if type(p) ~= "table" then
		p = {}
		for i, v in ipairs(DEFAULT_PINS) do p[i] = { kind = v.kind, id = v.id } end
		d.ui.pinned = p
	end
	return p
end

local function pinExists(p, kind, id)
	for _, v in ipairs(p) do
		if v.kind == kind and v.id == id then return true end
	end
	return false
end

local ACTIONS = {}
S6.ACTIONS = ACTIONS

-- ============================================================
-- §4 通用控件
-- ============================================================
local root, scroll, searchBox, resultsBox, tipFrame, tipText, dlg
local navBtns, pageFrames, pageBars = {}, {}, {}
local ROWS = {}      -- key → { refresh=fn, hl=texture, frame=row }
local INFO = {}      -- 只读信息行（不占设置键，但值要随状态刷新）
local SEARCH = {}    -- { label, key, page, sec, kw }
--[版本隔离 A04: 只读测试钩子, 返回某键的行信息(含 na=本端不适用原因, label=文案 FontString).
-- 不参与业务逻辑; 离线冒烟据此断言"六页面板确实置灰并写明原因"]
function S6.rowInfo(key)
	local list = ROWS[key]
	return list and list[1] or nil
end
local SEARCH_BY_PAGE = {}
local SEARCH_IX = {} -- "page|key(或@label)" → 条目, 供静态索引/重建去重
local PIN_ROWS = {}
local curPage = 1
local highlightKey
local editMode = false
local lastResults, resultSel = {}, 1
local lastResetPage
local destroyed = 0 -- 重建时真正 SetParent(nil) 掉的旧页帧数（F6 审计口）
local destroyPage   -- 前向声明: switchPage 在定义之前就要销毁旧页(F6)

local function setSmall(fs, pt)
	local f = fs.SetFont
	if f then pcall(f, fs, "Fonts\\ARIALN.TTF", pt or 12, "") end
end

local function makeTip(frame, text)
	if not text then return end
	frame:HookScript("OnEnter", function(self)
		if not tipFrame then return end
		tipText:SetText(text)
		tipFrame:ClearAllPoints()
		tipFrame:SetPoint("BOTTOMLEFT", self, "TOPLEFT", 0, 6)
		tipFrame:Show()
	end)
	frame:HookScript("OnLeave", function()
		if tipFrame then tipFrame:Hide() end
	end)
end

local function panelBg(f, inset)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(f)
	bg:SetTexture(WHITE)
	bg:SetVertexColor(0.05, 0.06, 0.08, 0.96)
	local bd = f:CreateTexture(nil, "BORDER")
	bd:SetPoint("TOPLEFT", f, "TOPLEFT", -(inset or 1), (inset or 1))
	bd:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", (inset or 1), -(inset or 1))
	bd:SetTexture(WHITE)
	bd:SetVertexColor(1, 1, 1, 0.10)
	return bg, bd
end

local function makeButton(parent, text, w, h)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(b)
	bg:SetTexture(WHITE)
	bg:SetVertexColor(1, 1, 1, 0.07)
	local bd = b:CreateTexture(nil, "BORDER")
	bd:SetPoint("TOPLEFT", b, "TOPLEFT", -1, 1)
	bd:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 1, -1)
	bd:SetTexture(WHITE)
	bd:SetVertexColor(1, 1, 1, 0.14)
	local t = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(t)
	t:SetAllPoints(b)
	t:SetJustifyH("CENTER")
	t:SetJustifyV("MIDDLE")
	t:SetText(text or "")
	t:SetTextColor(cv(C.textAccent))
	b.text = t
	b.bg = bg
	b:HookScript("OnEnter", function() bg:SetTexture(WHITE); bg:SetVertexColor(1, 1, 1, 0.14) end)
	b:HookScript("OnLeave", function() bg:SetTexture(WHITE); bg:SetVertexColor(1, 1, 1, 0.07) end)
	return b
end

local function makeCheck(parent, onSet)
	local cb = CreateFrame("CheckButton", nil, parent)
	cb:SetSize(18, 18)
	local box = cb:CreateTexture(nil, "BORDER")
	box:SetAllPoints(cb)
	box:SetTexture(WHITE)
	box:SetVertexColor(1, 1, 1, 0.10)
	local mark = cb:CreateTexture(nil, "OVERLAY")
	mark:SetPoint("CENTER", cb, "CENTER", 0, 0)
	mark:SetSize(10, 10)
	mark:SetTexture(WHITE)
	mark:SetVertexColor(cv(C.ready))
	mark:Hide()
	local old = cb.SetChecked
	cb.SetChecked = function(self, v)
		old(self, v)
		if self:GetChecked() then mark:Show() else mark:Hide() end
	end
	cb:SetScript("OnClick", function(self) onSet(self:GetChecked() and true or false) end)
	return cb
end

-- ============================================================
-- §4b 折叠分组（page → group → control，最多两层）
-- ============================================================
--[分级口径(feat/ui-vehicle A): 页面下面就是"卡片/组", 组下面是控件, 没有第三层窗口.
-- 展开状态存 db.ui.groups["<页>:<组id>"] = true/false, 按账号记住(五个 TOC 都是 ## SavedVariables, 无 PerCharacter).
-- 默认: 每页只展开第 1 组(=该页最高频那组), 其余折叠; 高级与诊断页(5)全部折叠.
-- 搜索/置顶跳转命中时强制展开所在页与组(见 S6.jump), 但"全部展开"只是手动动作, 不作默认态.
-- 控件不做惰性构建: 折叠只 Hide 组体, 行/搜索项/重置清单照常存在(旧控件全部可达)]
local GROUPS = {}    -- page → { order = {gid...}, byId = { gid = info } }
local GROUP_OF = {}  -- key → gid（键当前所属组, 搜索跳转展开用）
local buildingGroup  -- 构建期当前组(info); baseRow 据此登记 key
local rowState       -- 前向声明: 组摘要要按"是否已改"统计(实现在 §5)

local function groupStore()
	local d = gdb()
	if type(d.ui) ~= "table" then d.ui = {} end
	local g = d.ui.groups
	if type(g) ~= "table" then
		g = {}
		d.ui.groups = g
	end
	return g
end

local function groupId(page, gid)
	return tostring(page) .. ":" .. tostring(gid)
end

local function groupOpen(page, gid)
	local gp = GROUPS[page]
	local info = gp and gp.byId[gid]
	local def = info and info.defaultOpen or false
	local v = groupStore()[groupId(page, gid)]
	if type(v) == "boolean" then return v end
	return def and true or false
end

local function setGroupOpen(page, gid, open)
	groupStore()[groupId(page, gid)] = open and true or false
	if root then S6.rebuild(page) end
	return open and true or false
end

local function groupInfo(page, gid)
	local gp = GROUPS[page]
	return gp and gp.byId[gid] or nil
end

--[摘要: 有 summaryFn 的组用自定义一行(当前关键值), 其余统一报"已开启 N/M 项".
-- 统计口径 = rowState(key) ~= "off"(与行左侧徽标的"开/已改/默认"同一份判定)]
local function groupSummary(info)
	if not info then return "" end
	if type(info.summaryFn) == "function" then
		local ok, s = pcall(info.summaryFn)
		if ok and type(s) == "string" and s ~= "" then return s end
	end
	local on, total = 0, 0
	for i = 1, #info.keys do
		local e = KM[info.keys[i]]
		if e and (e.kind == "bool" or e.kind == "enum" or e.kind == "num") then
			total = total + 1
			if rowState and rowState(info.keys[i]) == "on" then on = on + 1 end
		end
	end
	if total == 0 then return info.emptyText or "" end
	return string.format("已开启 %d/%d 项", on, total)
end

-- ============================================================
-- §5 行构建（bool / enum / slider / action / info）
-- ============================================================
local BADGE_TXT = { on = "开", off = "关", na = "不可用" }
local function badgeColor(state)
	if state == "on" then return cv(C.ready) end
	if state == "na" then return cv(C.warm) end
	return cv(C.textMid)
end

rowState = function(key)
	local e = KM[key]
	if not e then return "na" end
	if e.kind == "bool" then
		local v = gdb()[key]
		if v == nil then return "off" end
		return v and "on" or "off"
	end
	local v = gdb()[key]
	local def = e.def
	if def == SETTINGS.unset then def = nil end
	if v == nil and def == nil then return "off" end
	if def ~= nil and v == def then return "off" end
	return "on"
end

local function baseRow(card, y, key, label, tip, kw, page)
	local row = CreateFrame("Frame", nil, card)
	row:SetPoint("TOPLEFT", card, "TOPLEFT", 10, y)
	row:SetSize(CARD_W - 20, ROW_H)
	row:EnableMouse(true)	local hl = row:CreateTexture(nil, "BACKGROUND")
	hl:SetAllPoints(row)
	hl:SetTexture(WHITE)
	hl:SetVertexColor(cv(C.accent, 0.20))
	hl:Hide()
	local badge = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(badge, 10)
	badge:SetPoint("LEFT", row, "LEFT", 0, 0)
	badge:SetWidth(34)
	badge:SetJustifyH("LEFT")
	local lbl = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(lbl)
	lbl:SetPoint("LEFT", row, "LEFT", 38, 0)
	lbl:SetWidth(200)
	lbl:SetJustifyH("LEFT")
	lbl:SetText(label)
	lbl:SetTextColor(cv(C.textHi))
	--[版本隔离 A04: 本端不适用的键改写标签并在 tooltip 追加原因; 控件由 addBool/addEnum/addSlider 置灰.
	-- 判定走 UI.SETTINGS.applicable(与经典面板同一份), 不写存档、不改支持端默认值]
	local naWhy = nil
	if key and SETTINGS.applicable then
		local okApp, why = SETTINGS.applicable(KM[key] or { key = key })
		if not okApp then naWhy = tostring(why or "本端不适用") end
	end
	if naWhy then
		lbl:SetText(label .. "（本端不适用：" .. naWhy .. "）")
		lbl:SetTextColor(cv(C.warm))
		tip = (tip and (tip .. "\n") or "") .. "本端不适用：" .. naWhy
	end
	if tip then makeTip(row, tip) end
	local info = { frame = row, hl = hl, badge = badge, label = lbl, page = page, na = naWhy }
	if key then
		local list = ROWS[key]
		if not list then list = {} ROWS[key] = list end
		list[#list + 1] = info
	end
	--[A: 登记"控件属于哪个组". 折叠只影响显隐, 分组归属与搜索/跳转/重置口径无关,
	-- 所以这里只记录, 不改任何设置键的读写]
	if buildingGroup then
		info.gid = buildingGroup.id
		if key then
			buildingGroup.keys[#buildingGroup.keys + 1] = key
			GROUP_OF[key] = buildingGroup.id
		end
	end
	return row, info
end

local function searchId(page, label, key)
	return page .. "|" .. (key or ("@" .. tostring(label)))
end

--[F1: 去重 + 可补更准的标签. 静态索引先建全量, 行构建时同 id 只更新文案,
-- 不会因为"访问过页面"多出一条重复结果]
--[A: 第六参 gid = 该条目所属折叠组. 行构建时会补齐(静态索引期还没有分组信息),
-- 搜索结果点击时据此展开组, 再高亮行]
local function pushSearch(page, sec, label, key, kw, gid)
	local id = searchId(page, label, key)
	local hit = SEARCH_IX[id]
	if hit then
		hit.sec, hit.label, hit.kw = sec, label, kw or hit.kw
		if gid then hit.gid = gid end
		return hit
	end
	local e = { page = page, sec = sec, label = label, key = key, kw = kw or "", gid = gid }
	SEARCH_IX[id] = e
	SEARCH[#SEARCH + 1] = e
	local list = SEARCH_BY_PAGE[page]
	if not list then list = {} SEARCH_BY_PAGE[page] = list end
	list[#list + 1] = e
	return e
end

local function addBool(page, card, y, key, sec)
	local m = META[key] or { key, "", key }
	local row, info = baseRow(card, y, key, m[1], m[2], m[3], page)
	local cb = makeCheck(row, function(v) S6.set(key, v) end)
	cb:SetPoint("RIGHT", row, "RIGHT", -6, 0)
	if info.na then
		-- 本端不适用: 置灰且不可点; 存档值不动(切回支持端仍按原默认/用户值)
		if cb.Disable then cb:Disable() end
		cb:SetAlpha(0.45)
	end
	info.refresh = function()
		cb:SetChecked(boolGet(key))
		if info.na then
			info.badge:SetText(BADGE_TXT.na)
			info.badge:SetTextColor(badgeColor("na"))
			return
		end
		local st = rowState(key)
		info.badge:SetText(BADGE_TXT[st] or "")
		info.badge:SetTextColor(badgeColor(st))
	end
	info.refresh()
	pushSearch(page, sec, m[1], key, m[3], buildingGroup and buildingGroup.id)
	return y - ROW_H
end

--[Adaptive HUD P3: 模块独立开关行(绑定 db.hudModules["*"][模块 id]).
-- 与 addBool 的区别只在读写位置(单个 map 子键), 视觉/搜索/折叠口径完全一致;
-- 关闭时只写 false, 重新开启时把该子键删掉(未列出 = 开启), 避免存档里堆 true]
local function addModuleBool(page, card, y, label, tip, kw, moduleId, sec)
	local row, info = baseRow(card, y, nil, label, tip, kw, page)
	local cb = makeCheck(row, function(v)
		local d = gdb()
		if type(d.hudModules) ~= "table" then d.hudModules = {} end
		local g = d.hudModules["*"]
		if type(g) ~= "table" then g = {}; d.hudModules["*"] = g end
		if v then g[moduleId] = nil else g[moduleId] = false end
		S6.refresh()
		if HuaGuDuo.HudManager then HuaGuDuo.HudManager.refresh(true) end
	end)
	cb:SetPoint("RIGHT", row, "RIGHT", -6, 0)
	info.refresh = function()
		local d = gdb()
		local g = type(d.hudModules) == "table" and d.hudModules["*"]
		local off = type(g) == "table" and g[moduleId] == false
		cb:SetChecked(not off)
	end
	info.refresh()
	INFO[#INFO + 1] = info
	pushSearch(page, sec, label, nil, kw, buildingGroup and buildingGroup.id)
	return y - ROW_H
end

local function enumOrder(key)
	local e = KM[key]
	local order = ENUM_ORDER[key]
	if type(order) == "table" and #order > 0 then return order end
	return (e and e.enum) or {}
end

local function enumText(key, v)
	local t = ENUM_TXT[key]
	if t and t[v] then return t[v] end
	return tostring(v)
end

local function addEnum(page, card, y, key, sec)
	local m = META[key] or { key, "", key }
	local row, info = baseRow(card, y, key, m[1], m[2], m[3], page)
	local btn = makeButton(row, "--", 210, 20)
	btn:SetPoint("RIGHT", row, "RIGHT", -6, 0)
	info.btn = btn
	if info.na then
		if btn.Disable then btn:Disable() end
		btn:SetAlpha(0.45)
	end
	btn:SetScript("OnClick", function()
		local order = enumOrder(key)
		if #order == 0 then return end
		local cur = gdb()[key]
		local idx = 1
		for i, v in ipairs(order) do if v == cur then idx = i break end end
		S6.set(key, order[idx % #order + 1])
	end)
	info.refresh = function()
		local v = gdb()[key]
		btn.text:SetText(enumText(key, v))
		if info.na then
			info.badge:SetText(BADGE_TXT.na)
			info.badge:SetTextColor(badgeColor("na"))
			return
		end
		local st = rowState(key)
		info.badge:SetText(st == "na" and BADGE_TXT.na or (st == "on" and "已改" or "默认"))
		info.badge:SetTextColor(badgeColor(st))
	end
	info.refresh()
	pushSearch(page, sec, m[1], key, m[3], buildingGroup and buildingGroup.id)
	return y - ROW_H
end

local function addSlider(page, card, y, key, sec, min, max, step, fmt)
	local m = META[key] or { key, "", key }
	local row, info = baseRow(card, y, key, m[1], m[2], m[3], page)
	local s = CreateFrame("Slider", nil, row)
	s:SetPoint("RIGHT", row, "RIGHT", -64, 0)
	s:SetWidth(150)
	s:SetHeight(16)
	s:SetOrientation("HORIZONTAL")
	s:SetMinMaxValues(min, max)
	s:SetValueStep(step)
	s:SetObeyStepOnDrag(true)
	local track = s:CreateTexture(nil, "BACKGROUND")
	track:SetPoint("LEFT", s, "LEFT", 0, 0)
	track:SetPoint("RIGHT", s, "RIGHT", 0, 0)
	track:SetHeight(3)
	track:SetTexture(WHITE)
	track:SetVertexColor(1, 1, 1, 0.16)
	local thumb = s:CreateTexture(nil, "OVERLAY")
	thumb:SetSize(8, 16)
	thumb:SetTexture(WHITE)
	thumb:SetVertexColor(cv(C.accent))
	s:SetThumbTexture(thumb)
	local val = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(val, 11)
	val:SetPoint("RIGHT", row, "RIGHT", -6, 0)
	val:SetWidth(52)
	val:SetJustifyH("RIGHT")
	info.refresh = function()
		local v = tonumber(gdb()[key]) or min
		local curV = (s.GetValue and tonumber(s:GetValue())) or nil
		if curV ~= v then s:SetValue(v) end
		val:SetText(fmt and fmt(v) or tostring(v))
		if info.na then
			info.badge:SetText(BADGE_TXT.na)
			info.badge:SetTextColor(badgeColor("na"))
			return
		end
		local st = rowState(key)
		info.badge:SetText(st == "on" and "已改" or "默认")
		info.badge:SetTextColor(badgeColor(st))
	end
	s:SetScript("OnValueChanged", function(self, v)
		S6.set(key, v)
	end)
	info.slider = s
	if info.na then
		if s.Disable then s:Disable() end
		s:SetAlpha(0.45)
	end
	info.refresh()
	pushSearch(page, sec, m[1], key, m[3], buildingGroup and buildingGroup.id)
	return y - SLIDER_H
end

local function addAction(page, card, y, actionId, sec, label, tip, kw, w)
	local row, info = baseRow(card, y, nil, label, tip, kw, page)
	info.action = actionId
	local b = makeButton(row, "打开", w or 110, 20)
	b:SetPoint("RIGHT", row, "RIGHT", -6, 0)
	info.btn = b
	b:SetScript("OnClick", function()
		local a = ACTIONS[actionId]
		if a and a.run then pcall(a.run) end
	end)
	pushSearch(page, sec, label, nil, kw, buildingGroup and buildingGroup.id)
	return y - ROW_H
end

local function addActionButton(page, card, y, label, tip, fn, w)
	local row, info = baseRow(card, y, nil, label, tip, "", page)
	local b = makeButton(row, "执行", w or 110, 20)
	b:SetPoint("RIGHT", row, "RIGHT", -6, 0)
	info.btn = b
	b:SetScript("OnClick", fn)
	return y - ROW_H
end

local function addInfo(page, card, y, label, valueFn, sec, kw, key)
	local row, info = baseRow(card, y, key, label, nil, kw or "", page)
	row:SetHeight(INFO_H)
	local val = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(val, 11)
	val:SetPoint("RIGHT", row, "RIGHT", -6, 0)
	val:SetWidth(340)
	val:SetJustifyH("RIGHT")
	val:SetTextColor(cv(C.textMid))
	info.value = val
	info.refresh = function() val:SetText(tostring(valueFn() or "-")) end
	info.refresh()
	INFO[#INFO + 1] = info
	pushSearch(page, sec, label, key, kw or "", buildingGroup and buildingGroup.id)
	return y - INFO_H
end

--[A: 组头 = 可点击按钮(组名 + 一行摘要 + 展开箭头); 组体 = 行容器.
-- 折叠时不销毁行(只 Hide 组体), 所以控件总数/搜索索引/重置清单/置顶跳转全都不受影响.
-- defaultOpen: 每页只给第 1 组 true(该页最高频), 高级与诊断页全 false.]
local function beginGroup(pg, page, y, gid, title, defaultOpen, summaryFn, emptyText)
	local gp = GROUPS[page]
	if not gp then
		gp = { order = {}, byId = {} }
		GROUPS[page] = gp
	end
	local info = gp.byId[gid]
	if not info then
		info = { id = gid, page = page, keys = {} }
		gp.byId[gid] = info
		gp.order[#gp.order + 1] = gid
	end
	info.title = title
	info.defaultOpen = defaultOpen == true
	info.summaryFn = summaryFn
	info.emptyText = emptyText
	info.keys = {}

	local open = groupOpen(page, gid)
	local group = CreateFrame("Frame", nil, pg)
	group:SetPoint("TOPLEFT", pg, "TOPLEFT", 0, y)
	group:SetSize(CARD_W, CARD_HEAD_H)
	local bg = group:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(group)
	bg:SetTexture(WHITE)
	bg:SetVertexColor(1, 1, 1, 0.045)

	local head = CreateFrame("Button", nil, group)
	head:SetPoint("TOPLEFT", group, "TOPLEFT", 0, -2)
	head:SetSize(CARD_W, CARD_HEAD_H - 4)
	head:SetScript("OnEnter", function() bg:SetTexture(WHITE); bg:SetVertexColor(1, 1, 1, 0.09) end)
	head:SetScript("OnLeave", function() bg:SetTexture(WHITE); bg:SetVertexColor(1, 1, 1, 0.045) end)
	local arrow = head:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(arrow, 11)
	arrow:SetPoint("LEFT", head, "LEFT", 6, 0)
	arrow:SetWidth(12)
	arrow:SetJustifyH("LEFT")
	arrow:SetText(open and "▾" or "▸")
	arrow:SetTextColor(cv(C.textAccent))
	local bar = head:CreateTexture(nil, "ARTWORK")
	bar:SetPoint("LEFT", head, "LEFT", 20, 0)
	bar:SetSize(3, 14)
	bar:SetTexture(WHITE)
	bar:SetVertexColor(cv(C.accent))
	local t = head:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	setSmall(t, 13)
	t:SetPoint("LEFT", head, "LEFT", 28, 0)
	t:SetText(title)
	t:SetTextColor(cv(C.textAccent))
	local sum = head:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(sum, 11)
	sum:SetPoint("RIGHT", head, "RIGHT", -10, 0)
	sum:SetWidth(260)
	sum:SetJustifyH("RIGHT")
	sum:SetTextColor(cv(C.textMid))
	local line = group:CreateTexture(nil, "BORDER")
	line:SetPoint("TOPLEFT", group, "TOPLEFT", 10, -CARD_HEAD_H + 2)
	line:SetPoint("TOPRIGHT", group, "TOPRIGHT", -10, -CARD_HEAD_H + 2)
	line:SetHeight(1)
	line:SetTexture(WHITE)
	line:SetVertexColor(1, 1, 1, 0.08)
	head:SetScript("OnClick", function()
		setGroupOpen(page, gid, not groupOpen(page, gid))
	end)

	local body = CreateFrame("Frame", nil, group)
	body:SetPoint("TOPLEFT", group, "TOPLEFT", 0, -CARD_HEAD_H)
	body:SetSize(CARD_W, 10)
	if not open then body:Hide() end

	info.head, info.sum, info.arrow, info.body, info.frame = head, sum, arrow, body, group
	info.height = CARD_HEAD_H
	sum:SetText(groupSummary(info))

	buildingGroup = info
	return { frame = group, body = body, info = info, open = open }, 0
end

local function endGroup(g, cy, y)
	buildingGroup = nil
	local bodyH = -cy + 8
	if g.body then g.body:SetHeight(bodyH) end
	local total = CARD_HEAD_H + (g.open and bodyH or 0)
	if g.frame then g.frame:SetHeight(total) end
	g.info.height = total
	return y - total - CARD_GAP
end

-- ============================================================
-- §6 五页内容
-- ============================================================
local function specName()
	return (HuaGuDuo.APLLoader and HuaGuDuo.APLLoader.GetSpecName and HuaGuDuo.APLLoader.GetSpecName()) or "--"
end

local function specKey()
	local a = HuaGuDuo.APL
	return (a and a.key) or ""
end

local function isHealer()
	local d = HuaGuDuo.Dispel
	return d and d.IsHealerAPL and d.IsHealerAPL(specKey()) or false
end

local function aplName()
	local imp = HuaGuDuo.APLImporter
	local key = specKey()
	if imp and imp.getCurrentId and key then
		local ok, id = pcall(imp.getCurrentId, key)
		if ok and id then return tostring(id) end
	end
	return "内置"
end

-- 经典面板入口（旧面板只保留一版，不重写逻辑）
local function openLegacy(page)
	S6.close()
	local u = HuaGuDuo.UI
	if u.openConfig then u.openConfig() end
	if u.showPageClassic then pcall(u.showPageClassic, page or 1) end
end

local function legacyDialog(which, page)
	S6.close()
	local u = HuaGuDuo.UI
	if u.openConfig then u.openConfig() end
	if u.showPageClassic then pcall(u.showPageClassic, page or 1) end
	if which and u[which] then pcall(u[which]) end
end

local function runSlash(sub)
	local fn = _G.SlashCmdList and _G.SlashCmdList["HUAGUADUO"]
	if type(fn) == "function" then pcall(fn, sub or "") end
end

-- 设置串导入/导出（复用经典面板同一份白名单与校验）
local function exportDialog()
	local s = UI.settingsExportString and UI.settingsExportString() or ""
	if s == "" then
		print("花咕朵[导出] 设置串不可用（面板未构建）")
		return
	end
	S6.showDialog("导出设置", "复制下面的设置串，换角色后执行 /hgd import <串>", { edit = true, text = s, ok = "关闭", onOK = nil })
	print("花咕朵[导出] " .. s)
end

local function importDialog()
	S6.showDialog("导入设置", "粘贴 /hgd export 得到的设置串（非法字段会被拒绝并逐条提示）", {
		edit = true, text = "", ok = "导入", onOK = function(txt)
			if txt and txt ~= "" then runSlash("import " .. txt) end
		end,
	})
end

--[Adaptive HUD P3: 配置档导入/导出. 导入固定两步(预览 → 应用), 取消只清暂存、不落盘;
-- 串由 Core/HudProfile 解析(纯文本 k=v, 不执行 Lua), 面板只负责展示与确认]
local function profileExportDialog()
	local HP = HuaGuDuo.HudProfile
	if not (HP and HP.serialize and HP.capture) then
		print("花咕朵[配置档] 模块未加载(Core/HudProfile.lua)")
		return
	end
	local s = HP.serialize(HP.capture(_G.HuaGuDuoDB))
	S6.showDialog("导出配置档", "复制下面的配置档串（纯文本，不执行 Lua）；到别的角色/客户端用『导入配置档』粘贴", {
		edit = true, text = s, ok = "关闭",
	})
	print("花咕朵[配置档] " .. s)
end

local function profileImportDialog()
	local HP = HuaGuDuo.HudProfile
	if not (HP and HP.stage and HP.commit) then
		print("花咕朵[配置档] 模块未加载(Core/HudProfile.lua)")
		return
	end
	S6.showDialog("导入配置档（1/2 预览）", "粘贴配置档串，先预览变更；确认后才写入存档（版本不符会被整份拒绝）", {
		edit = true, text = "", ok = "预览",
		onCancel = function() HP.cancel() end,
		onOK = function(txt)
			if not (txt and txt ~= "") then return end
			local pv = HP.stage(txt, _G.HuaGuDuoDB)
			if not pv.ok then
				print("花咕朵[配置档] 已拒绝: " .. tostring(pv.reason) .. "（未改动任何设置）")
				S6.showDialog("导入拒绝", "配置档被拒绝：" .. tostring(pv.reason) .. "\n原配置未改动。", {
					ok = "关闭", onCancel = function() HP.cancel() end,
				})
				return
			end
			local lines = {}
			for i = 1, #pv.changes do
				local ch = pv.changes[i]
				lines[#lines + 1] = string.format("%s：%s → %s", tostring(ch.key), tostring(ch.from), tostring(ch.to))
			end
			local msg = string.format("共 %d 项变更（尚未写入）：\n%s", #pv.changes,
				#lines > 0 and table.concat(lines, "\n") or "（与当前配置一致）")
			if type(pv.ignored) == "table" and #pv.ignored > 0 then
				msg = msg .. string.format("\n忽略未知字段 %d 条", #pv.ignored)
			end
			if type(pv.rejected) == "table" and #pv.rejected > 0 then
				msg = msg .. string.format("\n拒绝非法字段 %d 条（保留原值）", #pv.rejected)
			end
			if type(pv.clamped) == "table" and #pv.clamped > 0 then
				msg = msg .. string.format("\n限幅字段 %d 条", #pv.clamped)
			end
			S6.showDialog("确认导入配置档（2/2）", msg, {
				ok = "应用", onCancel = function() HP.cancel() end,
				onOK = function()
					local okA, repA = HP.commit(_G.HuaGuDuoDB)
					if not okA then
						print("花咕朵[配置档] 未应用: " .. tostring(repA and repA.reason))
						return
					end
					local u = HuaGuDuo.UI
					if u then
						if u.applyScale then u.applyScale(gdb().scale or 1) end
						if u.applyHudVisibility then u.applyHudVisibility() end
						if u.layoutHud then u.layoutHud() end
					end
					if HuaGuDuo.HudManager then HuaGuDuo.HudManager.refresh(true) end
					--[只有当前就在 HUD 页时才重建(否则 rebuild 会把别的页的滚动子帧换掉)]
					if curPage == 3 then S6.rebuild(3) else S6.refresh() end
					print(string.format("花咕朵[配置档] 已应用 %d 个字段", tonumber(repA and repA.applied) or 0))
				end,
			})
		end,
	})
end

ACTIONS.apl = { label = "APL 方案", page = 2, run = function() legacyDialog("openAPLPicker", 2) end }
ACTIONS.spell = { label = "自定义技能", page = 2, run = function() legacyDialog("openSpellList", 3) end }
ACTIONS.aplImport = { label = "导入 APL", page = 2, run = function() legacyDialog("openAPLImport", 2) end }
ACTIONS.import = { label = "导入设置", page = 2, run = importDialog }
ACTIONS.export = { label = "导出设置", page = 2, run = exportDialog }
--[Adaptive HUD P3: 配置档入口(与 /hgd profile 共用同一份 Core/HudProfile)]
ACTIONS.profileImport = { label = "导入配置档", page = 3, run = profileImportDialog }
ACTIONS.profileExport = { label = "导出配置档", page = 3, run = profileExportDialog }
ACTIONS.resetPage = { label = "分区重置", page = 5, run = function() S6.resetChooser() end }
ACTIONS.reload = { label = "重载界面", page = 5, run = function()
	S6.showDialog("重载界面", "将重新加载全部插件界面（战斗中也安全，但会掉未保存的界面状态）。", {
		ok = "重载", onOK = function() ReloadUI() end,
	})
end }
ACTIONS.classic = { label = "经典设置", page = 5, run = function() openLegacy(1) end }
ACTIONS.keybind = { label = "按键绑定（经典）", page = 2, run = function() openLegacy(1) end }
ACTIONS.classicHeal = { label = "治疗辅助（经典）", page = 4, run = function() openLegacy(4) end }
ACTIONS.diag = { label = "诊断输出", page = 5, run = function() runSlash("diag") end }
ACTIONS.hudstats = { label = "HUD 统计", page = 5, run = function() runSlash("hudstats") end }
--[2027-01-02 实机反馈(feat/feedback-snapshot): 诊断组里的"实机采集"入口.
-- 采集只读、开关同源(Core/Feedback), 预览/二次复制在本文件 §10b]
ACTIONS.feedback = { label = "实机采集", page = 5, run = function() if S6.showFeedback then S6.showFeedback() end end }
ACTIONS.burst = { label = "爆发策略（经典）", page = 2, run = function() openLegacy(3) end }
--[M7 载具: 载具循环的导入/查看/清除. 全部复用 APLImporter(沙箱编译 + importedAPLs 持久化),
-- 不内置任何载具技能 ID(仓库没有可离线验证的奥杜尔载具数据)]
ACTIONS.vehicleImport = { label = "导入载具 APL", page = 2, run = function() if S6.openVehicleAPL then S6.openVehicleAPL("import") end end }
ACTIONS.vehicleExport = { label = "查看/导出载具 APL", page = 2, run = function() if S6.openVehicleAPL then S6.openVehicleAPL("export") end end }
ACTIONS.vehicleDelete = { label = "清除载具循环", page = 2, run = function() if S6.deleteVehicleAPL then S6.deleteVehicleAPL() end end }
ACTIONS.vehicle = { label = "载具诊断", page = 5, run = function() runSlash("vehicle") end }

--[F1/F2: 搜索索引在加载期一次性建立, 不依赖"访问过页面".
-- 覆盖: 6 个页名(含拼音/英文/常用同义词) + 注册表里所有有页号的键(META 文案) + 全部操作项.
-- 行构建时的 pushSearch 只按同 id 更新文案, 所以首开搜索就能命中所有页]
local STATIC = {}
local function addStaticPage(page)
	local list = STATIC[page]
	if not list then return end
	for _, it in ipairs(list) do pushSearch(page, it[1], it[2], it[3], it[4]) end
end
local function buildSearchIndex()
	for _, p in ipairs(PAGES) do
		STATIC[p.id] = STATIC[p.id] or {}
		STATIC[p.id][#STATIC[p.id] + 1] = { "页面", p.label, nil, p.kw .. " 页面 page" }
	end
	--[常用页多数是"置顶行+信息行", 行销毁后静态项仍要够 3 个可搜]
	STATIC[1] = STATIC[1] or {}
	STATIC[1][#STATIC[1] + 1] = { "置顶", "管理置顶", nil, "置顶 pinned guanlizhiding 管理" }
	STATIC[1][#STATIC[1] + 1] = { "置顶", "添加置顶", nil, "置顶 pinned tianjiazhiding 添加" }
	STATIC[1][#STATIC[1] + 1] = { "置顶", "恢复默认置顶", nil, "置顶 pinned huifumoren 恢复默认" }
	for _, e in ipairs(SETTINGS.keys) do
		local page, m = e.spage, META[e.key]
		if page and page >= 1 and page <= 5 and m then
			STATIC[page] = STATIC[page] or {}
			STATIC[page][#STATIC[page] + 1] = { "设置", m[1], e.key, m[3] .. " " .. e.key }
		end
	end
	for id, a in pairs(ACTIONS) do
		if a.page then
			STATIC[a.page] = STATIC[a.page] or {}
			STATIC[a.page][#STATIC[a.page] + 1] = { "操作", a.label, nil, (a.label or "") .. " " .. tostring(id) .. " 操作 action" }
		end
	end
	for i = 1, 5 do addStaticPage(i) end
end
buildSearchIndex()

--[A: 载具组的摘要 = 当前档位 + 载具循环是否已配置(用户折叠时一眼能看出关键值)]
local function vehicleSummary()
	local v = HuaGuDuo.Vehicle
	local mode = (v and v.mode and v.mode()) or gdb().vehicleMode or "autoOff"
	local label = (v and v.MODE_LABEL and v.MODE_LABEL[mode]) or tostring(mode)
	local cfg = (v and v.hasAPL and v.hasAPL()) and "载具循环已配置" or "载具循环未配置"
	return label .. " · " .. cfg
end

local function buildPage2(pg)
	local y = 0
	local g, cy = beginGroup(pg, 2, y, "basic", "基础", true)
	cy = addBool(2, g.body, cy, "enabled", "基础")
	cy = addBool(2, g.body, cy, "lockPos", "基础")
	cy = addInfo(2, g.body, cy, "当前专精", specName, "基础", "zhuangtai spec zj")
	cy = addAction(2, g.body, cy, "keybind", "基础", "按键绑定（经典面板）", "键位捕捉在经典面板里完成，两个面板共用同一份 db.keybind", "anjian keybind aj", 150)
	y = endGroup(g, cy, y)

	g, cy = beginGroup(pg, 2, y, "apl", "APL 方案", false)
	cy = addInfo(2, g.body, cy, "当前方案", aplName, "APL", "apl fangan")
	cy = addAction(2, g.body, cy, "apl", "APL", "选择 APL 方案", "内置 1 套 + 导入 N 套；与推荐链路共用同一份已验证数据", "xuanze apl xz", 150)
	cy = addAction(2, g.body, cy, "aplImport", "APL", "导入外部 APL", "粘贴 return apl 表格式文本；同 id 重复导入=替换", "daoru apl dr", 150)
	cy = addAction(2, g.body, cy, "spell", "APL", "自定义技能列表", "查看/管理当前专精参与推荐的技能", "zidingyi jineng zdyn", 150)
	y = endGroup(g, cy, y)

	--[A/B: 载具战组. 默认折叠(不是每页最高频的那组), 摘要直接给"档位 + 是否已配置"] 
	g, cy = beginGroup(pg, 2, y, "vehicle", "载具战", false, vehicleSummary)
	cy = addEnum(2, g.body, cy, "vehicleMode", "载具战")
	cy = addInfo(2, g.body, cy, "当前状态", function()
		local v = HuaGuDuo.Vehicle
		if not (v and v.state) then return "载具模块未加载" end
		local s = v.state()
		if not s.supported then return "本端无载具 API（按「不在载具」处理）" end
		return (s.inVehicle and "载具中" or "不在载具") .. (s.via and ("（" .. tostring(s.via) .. "）") or "")
	end, "载具战", "zaiju vehicle zt")
	cy = addInfo(2, g.body, cy, "载具循环", function()
		local v = HuaGuDuo.Vehicle
		if not (v and v.hasAPL and v.hasAPL()) then return "未配置（不会回落到本职循环）" end
		local apl = v.apl()
		return "已配置：" .. tostring(apl and apl.Name or "载具循环")
	end, "载具战", "zaiju apl 载具循环")
	cy = addInfo(2, g.body, cy, "内置载具循环", function()
		return "无（仓库没有可离线验证的载具技能数据，只提供导入位）"
	end, "载具战", "neizhi buildin 载具")
	cy = addAction(2, g.body, cy, "vehicleImport", "载具战", "导入载具 APL", "与专精 APL 同一条导入链路（沙箱编译 + 存档持久化）；导入后载具内只做提示，不代打", "daoru zaiju apl drzj", 150)
	cy = addAction(2, g.body, cy, "vehicleExport", "载具战", "查看/导出载具 APL", "显示当前载具循环的原文，可直接复制备份", "daochu zaiju dc", 150)
	cy = addAction(2, g.body, cy, "vehicleDelete", "载具战", "清除载具循环", "删掉已导入的载具循环，回到「未配置」（不会自动改用本职循环）", "qingchu delete zaiju", 150)
	y = endGroup(g, cy, y)

	g, cy = beginGroup(pg, 2, y, "burst", "推荐与爆发", false)
	cy = addEnum(2, g.body, cy, "targetMode", "推荐与爆发")
	cy = addBool(2, g.body, cy, "autoRacial", "推荐与爆发")
	cy = addBool(2, g.body, cy, "autoTrinket", "推荐与爆发")
	cy = addBool(2, g.body, cy, "autoPotion", "推荐与爆发")
	cy = addBool(2, g.body, cy, "disableAOE", "推荐与爆发")
	cy = addAction(2, g.body, cy, "burst", "推荐与爆发", "爆发策略（经典面板）", "等待条件/错峰/急速保护/逐技能开关仍在经典面板输出页", "baofa celue bfcl", 170)
	y = endGroup(g, cy, y)

	g, cy = beginGroup(pg, 2, y, "str", "设置串", false)
	cy = addAction(2, g.body, cy, "import", "设置串", "导入设置", "从 /hgd export 的设置串恢复显示/交互设置", "daoru shezhi drsz", 130)
	cy = addAction(2, g.body, cy, "export", "设置串", "导出设置", "生成可跨角色复用的设置串", "daochu shezhi dcsz", 130)
	y = endGroup(g, cy, y)
	pg:SetHeight(-y + 4)
end

local function hudAlphaFmt(v) return math.floor(v * 100 + 0.5) .. "%" end
local function scaleFmt(v) return math.floor(v * 100 + 0.5) .. "%" end

--[Adaptive HUD P3: HUD 页"模块开关"逐行清单（与 HudProfile.MODULES 一致）.
-- 紧急提示(hud.temp)按验收口径常开不可关，故意不在此表]
local HUD_MODULES = {
	{ id = "hud.band", label = "推荐信息带", tip = "中心/左右三槽的推荐图标；关闭后推荐计算与按键照常", kw = "tuijian xinxidai tjd" },
	{ id = "hud.resource", label = "职业资源", tip = "符文/连击点/资源轨道；关闭只影响显示", kw = "ziyuan resource zy" },
	{ id = "hud.cast", label = "施法条", tip = "读条/引导轨道；关闭只影响显示", kw = "shifabiao cast sft" },
	{ id = "hud.target", label = "目标状态行", tip = "目标名字与生命百分比（需要目标）", kw = "mubiao target mbz" },
	{ id = "hud.aura", label = "追踪光环行", tip = "只显示专精声明表里登记过的光环", kw = "guanghuan aura gh" },
	{ id = "hud.party", label = "队伍状态列", tip = "治疗职责 + auto 布局下的队伍列", kw = "duiwu party dw" },
}

local function buildPage3(pg)
	local y = 0
	local g, cy = beginGroup(pg, 3, y, "vis", "显示开关", true)
	cy = addBool(3, g.body, cy, "showIcon", "显示开关")
	cy = addBool(3, g.body, cy, "hideHud", "显示开关")
	cy = addBool(3, g.body, cy, "hudFade", "显示开关")
	cy = addBool(3, g.body, cy, "hideInCombat", "显示开关")
	cy = addBool(3, g.body, cy, "showCD", "显示开关")
	cy = addBool(3, g.body, cy, "dimCooldown", "显示开关")
	y = endGroup(g, cy, y)
	g, cy = beginGroup(pg, 3, y, "size", "尺寸、位置与透明度", false, function()
		return string.format("大小 %s · 两侧 %s · 透明度 %s",
			scaleFmt(tonumber(gdb().scale) or 1),
			scaleFmt(tonumber(gdb().hudSideScale) or 0.75),
			hudAlphaFmt(tonumber(gdb().hudAlpha) or 1))
	end)
	cy = addSlider(3, g.body, cy, "scale", "尺寸", 0.5, 3.0, 0.1, scaleFmt)
	cy = addSlider(3, g.body, cy, "hudSideScale", "尺寸", 0.5, 1.0, 0.05, scaleFmt)
	cy = addSlider(3, g.body, cy, "hudAlpha", "尺寸", 0.3, 1.0, 0.05, hudAlphaFmt)
	cy = addEnum(3, g.body, cy, "hudCorner", "尺寸")
	cy = addActionButton(3, g.body, cy, "信息带位置", "把信息带移回屏幕中央（x/y 复位到默认偏移）", function()
		gdb().x, gdb().y = -200, 100
		local p = UI.panel or _G.HuaGuDuoPanel
		if p then
			p:ClearAllPoints()
			p:SetPoint("CENTER", UIParent, "CENTER", gdb().x, gdb().y)
		end
		S6.refresh()
		print("花咕朵: 信息带位置已复位到屏幕中央")
	end, 130)
	cy = addBool(3, g.body, cy, "lockPos", "尺寸")
	y = endGroup(g, cy, y)
	g, cy = beginGroup(pg, 3, y, "density", "信息密度与场景", false, function()
		local v = HuaGuDuo.Vehicle
		local mode = (v and v.mode and v.MODE_LABEL and v.MODE_LABEL[v.mode()]) or nil
		local base = (ENUM_TXT.hudDensity and ENUM_TXT.hudDensity[gdb().hudDensity]) or tostring(gdb().hudDensity or "minimal")
		return "密度 " .. base .. (mode and (" · 载具 " .. mode) or "")
	end)
	cy = addEnum(3, g.body, cy, "hudDensity", "密度")
	cy = addBool(3, g.body, cy, "hudAutoAdapt", "密度")
	cy = addEnum(3, g.body, cy, "hudRoleLayout", "密度")
	--[P3: 信息密度之后追加模块独立开关与配置档入口(只追加, 不重排本页分组/折叠结构)]
	cy = addInfo(3, g.body, cy, "模块开关", function()
		local d = gdb()
		local gm = type(d.hudModules) == "table" and d.hudModules["*"] or {}
		local off = 0
		for i = 1, #HUD_MODULES do if gm[HUD_MODULES[i].id] == false then off = off + 1 end end
		return off == 0 and "全部开启" or (off .. " 个已关闭")
	end, "密度", "mokuai kaiguan mkkg")
	for i = 1, #HUD_MODULES do
		local m = HUD_MODULES[i]
		cy = addModuleBool(3, g.body, cy, m.label, m.tip, m.kw, m.id, "密度")
	end
	cy = addAction(3, g.body, cy, "profileImport", "密度", "导入配置档",
		"粘贴版本化配置档串；先预览变更，确认后才写入（版本不符整份拒绝）", "daoru peizhidang drpzd", 150)
	cy = addAction(3, g.body, cy, "profileExport", "密度", "导出配置档",
		"导出当前 HUD 显示的版本化配置档（纯文本，不执行 Lua）", "daochu peizhidang dcpzd", 150)
	cy = addBool(3, g.body, cy, "hideAutoAttack", "密度")
	cy = addInfo(3, g.body, cy, "槽位", function() return "3 槽（中心 + 两侧，固定布局）" end, "密度", "caowei slots")
	cy = addInfo(3, g.body, cy, "低血提示", function() return "常开（P0 由 HUD 调度层保证，不可关闭）" end, "密度", "dixue lowhp")
	cy = addInfo(3, g.body, cy, "GCD 圈", function() return gdb().showCD ~= false and "跟随『GCD 圈』开关" or "已关闭" end, "密度", "gcd")
	y = endGroup(g, cy, y)
	pg:SetHeight(-y + 4)
end

local function buildPage4(pg)
	local y = 0
	local healer = isHealer()
	local g, cy = beginGroup(pg, 4, y, "dispel", "驱散（默认关闭）", true)
	if not healer then
		local note = g.body:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		setSmall(note, 11)
		note:SetPoint("TOPLEFT", g.body, "TOPLEFT", 14, cy - 2)
		note:SetWidth(CARD_W - 28)
		note:SetJustifyH("LEFT")
		note:SetText("当前专精（" .. tostring(specName()) .. "）不是治疗专精：一键驱散不会插入任何动作。以下设置仍可查看，"
			.. "切到治疗专精后自动生效（无需重载）。")
		note:SetTextColor(cv(C.warm))
		cy = cy - 34
	end
	cy = addBool(4, g.body, cy, "dispelEnabled", "驱散")
	cy = addInfo(4, g.body, cy, "目标模式", function() return "治疗=坦克/治疗优先；非治疗=自己>目标>焦点>队员（固定策略）" end, "驱散", "mubiao target")
	cy = addInfo(4, g.body, cy, "优先级", function() return "坦克 > 治疗/自己 > 目标 > 焦点 > 其他队员（同档按队伍顺序，GUID 去重）" end, "驱散", "youxianji priority")
	cy = addInfo(4, g.body, cy, "战斗中行为", function() return "战斗中切换开关：脱战后由 Dispel.Sync 生效；驱散动作本身不打破推荐节流" end, "驱散", "zhandou combat")
	cy = addInfo(4, g.body, cy, "本端驱散法术", function()
		local d = HuaGuDuo.Dispel
		if not (d and d.SpellList) then return "-" end
		local list = d.SpellList()
		local names = {}
		for i, s in ipairs(list) do names[i] = tostring(s.name) end
		if #names == 0 then return "本专精无可用驱散法术" end
		return table.concat(names, " / ")
	end, "驱散", "fashu spell")
	y = endGroup(g, cy, y)
	g, cy = beginGroup(pg, 4, y, "heal", "治疗阈值（即时回灌 APL）", false, function()
		if not healer then return "非治疗专精（不显示阈值滑块）" end
		return string.format("快速 %d%% · 坦克 %d · 盾 %d%%",
			math.floor(tonumber(gdb().healThreshold_flash) or 0),
			math.floor(tonumber(gdb().healThreshold_tank) or 0),
			math.floor(tonumber(gdb().healThreshold_shield) or 0))
	end)
	if healer then
		cy = addSlider(4, g.body, cy, "healThreshold_flash", "阈值", 0, 100, 1, function(v) return math.floor(v) .. "%" end)
		cy = addSlider(4, g.body, cy, "healThreshold_tank", "阈值", 0, 100000, 1000, function(v) return tostring(math.floor(v)) end)
		local key = specKey()
		if key == "PRIEST:DISCIPLINE" then
			cy = addSlider(4, g.body, cy, "healThreshold_penance", "阈值", 0, 100, 1, function(v) return math.floor(v) .. "%" end)
			cy = addSlider(4, g.body, cy, "healThreshold_shield", "阈值", 0, 100, 1, function(v) return math.floor(v) .. "%" end)
		end
		if key == "PRIEST:DISCIPLINE" or key == "PRIEST:HOLY" then
			cy = addSlider(4, g.body, cy, "healThreshold_pom", "阈值", 0, 100, 1, function(v) return math.floor(v) .. "%" end)
		end
		cy = addAction(4, g.body, cy, "classicHeal", "阈值", "更多治疗辅助开关（经典面板）", "逐技能自动减伤/回蓝/预铺等开关仍在经典面板治疗页", "zhiliao fuzhu zlfz", 190)
	else
		local note = g.body:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		setSmall(note, 11)
		note:SetPoint("TOPLEFT", g.body, "TOPLEFT", 14, cy - 2)
		note:SetWidth(CARD_W - 28)
		note:SetText("非治疗专精不显示治疗阈值滑块（这些键只被 5 个治疗 APL 消费）。")
		note:SetTextColor(cv(C.textMid))
		cy = cy - 26
	end
	y = endGroup(g, cy, y)
	pg:SetHeight(-y + 4)
end

local function cfgVersionText()
	local d = gdb()
	local cur = UI.CONFIG_VERSION or "?"
	local got = d.meta and d.meta.cfgVersion or "未记录"
	local migrated = (d.meta and d.meta.cfgVersion == UI.CONFIG_VERSION)
	return "cfgVersion=" .. tostring(got) .. " / 当前 " .. tostring(cur) .. (migrated and "（已最新）" or "（下次登录会迁移）")
end

local function versionText()
	local v = _G.GetAddOnMetadata and _G.GetAddOnMetadata("HuaGuDuo", "Version") or nil
	return tostring(v or "5.0.0")
end

local function buildPage5(pg)
	local y = 0
	--[A: 高级/诊断/调试类默认全部折叠(每组 defaultOpen=false), 需要时点组头或"全部展开"]
	local g, cy = beginGroup(pg, 5, y, "perf", "性能", false, function()
		local t = tonumber(gdb().throttleInterval) or 0
		local label = (ENUM_TXT.perfTier and ENUM_TXT.perfTier[gdb().perfTier]) or tostring(gdb().perfTier or "full")
		return string.format("%s · %.0f ms", label, t * 1000)
	end)
	cy = addEnum(5, g.body, cy, "perfTier", "性能")
	cy = addInfo(5, g.body, cy, "推荐求值节流", function()
		local t = tonumber(gdb().throttleInterval) or 0
		return string.format("%.0f ms（0=每帧）", t * 1000)
	end, "性能", "jieliu throttle")
	cy = addBool(5, g.body, cy, "useDirectDispatch", "性能")
	y = endGroup(g, cy, y)
	g, cy = beginGroup(pg, 5, y, "diag", "诊断", false)
	cy = addBool(5, g.body, cy, "debugPower", "诊断")
	cy = addBool(5, g.body, cy, "debugMT", "诊断")
	cy = addAction(5, g.body, cy, "diag", "诊断", "专精诊断输出到聊天框", "与 /hgd diag 同一条命令，只读", "zhenduan diag zd", 130)
	cy = addAction(5, g.body, cy, "hudstats", "诊断", "HUD 调度统计", "密度/场景/刷新/活跃模块/Frame/错误（/hgd hudstats）", "hud tongji", 130)
	cy = addAction(5, g.body, cy, "vehicle", "诊断", "载具诊断", "当前是否在载具/命中哪条 API/档位/载具循环状态（/hgd vehicle）", "zaiju vehicle zd", 130)
	cy = addAction(5, g.body, cy, "feedback", "诊断", "实机采集…（开始采集/停止并复制）", "采集当前专精的推荐/施放/光环/资源/目标并预览复制；只读，不施法不选目标（/hgd fb）", "shiji caiji sjcj feedback", 130)
	cy = addInfo(5, g.body, cy, "迁移状态", cfgVersionText, "诊断", "qianyi migrate")
	cy = addInfo(5, g.body, cy, "版本", versionText, "诊断", "banben version")
	y = endGroup(g, cy, y)
	g, cy = beginGroup(pg, 5, y, "reset", "恢复与兼容", false)
	cy = addInfo(5, g.body, cy, "恢复范围", function()
		return string.format("新面板：全部可见设置 %d 键 + 置顶；经典面板：%d 键（口径不同）",
			#newResetKeys(), classicResetCount())
	end, "恢复", "huifufanwei scope reset")
	cy = addActionButton(5, g.body, cy, "重置本页", "只重置『高级与诊断』这一页的注册表键，不动其它页", function()
		S6.resetPage(5)
	end, 130)
	cy = addActionButton(5, g.body, cy, "恢复全部默认",
		string.format("二次确认后重置全部可见设置（%d 键）并恢复默认置顶；经典面板的恢复默认只重置 %d 个用户设置键，两者口径不同",
			#newResetKeys(), classicResetCount()), function()
			local n = #newResetKeys()
			local cn = classicResetCount()
			S6.showDialog("恢复全部默认", string.format(
				"会把全部可见设置（%d 键）恢复默认并即时生效，置顶项也恢复默认。\n"
				.. "范围：用户设置 + 治疗阈值/调试日志/性能档等面板可见项。\n"
				.. "经典面板的“恢复默认设置”只重置 %d 个用户设置键，不含上述内部可见项。\n"
				.. "此操作不可撤销。", n, cn), {
				ok = "确认恢复", onOK = function() S6.resetAll() end,
			})
		end, 150)
	cy = addAction(5, g.body, cy, "classic", "恢复与兼容", "经典设置入口（旧面板保留一版）", "旧四页签面板：APL 选择/爆发策略/治疗逐技能开关/键位捕捉都在那里", "jingdian classic jd", 150)
	y = endGroup(g, cy, y)
	g, cy = beginGroup(pg, 5, y, "about", "关于", false, function()
		return "花咕朵输出助手 " .. versionText()
	end)
	local about = g.body:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(about, 11)
	about:SetPoint("TOPLEFT", g.body, "TOPLEFT", 14, cy - 2)
	about:SetWidth(CARD_W - 28)
	about:SetJustifyH("LEFT")
	about:SetWordWrap(true)
	about:SetText("花咕朵输出助手 " .. versionText() .. " · 只推荐、不代打。")
	about:SetTextColor(cv(C.textMid))
	cy = cy - 44
	y = endGroup(g, cy, y)
	pg:SetHeight(-y + 4)
end

-- 首页：置顶项 + 空状态 + 管理
local function pinLabel(entry)
	local m = entry.label
	if type(m) == "string" and m ~= "" then return m end
	if entry.kind == "key" then
		local meta = META[entry.id]
		return meta and meta[1] or tostring(entry.id)
	end
	local a = ACTIONS[entry.id]
	return a and a.label or tostring(entry.id)
end

local function pinPage(entry)
	if entry.kind == "key" then return S6.pageOf(entry.id) end
	local a = ACTIONS[entry.id]
	return a and a.page or 1
end

local function buildPinRow(card, y, entry, idx)
	local label = pinLabel(entry)
	local page = pinPage(entry)
	local row, info = baseRow(card, y, nil, label, "置顶项：点击左侧徽标可跳转到所属页", "", 1)
	row:SetHeight(ROW_H)
	PIN_ROWS[#PIN_ROWS + 1] = info
	local targetPage = page
	if not editMode then
		if entry.kind == "key" then
			local cb = makeCheck(row, function(v) S6.set(entry.id, v) end)
			cb:SetPoint("RIGHT", row, "RIGHT", -6, 0)
			info.refresh = function()
				cb:SetChecked(boolGet(entry.id))
				local st = rowState(entry.id)
				info.badge:SetText(BADGE_TXT[st])
				info.badge:SetTextColor(badgeColor(st))
			end
			info.refresh()
		else
			local b = makeButton(row, "执行", 80, 20)
			b:SetPoint("RIGHT", row, "RIGHT", -6, 0)
			b:SetScript("OnClick", function()
				local a = ACTIONS[entry.id]
				if a and a.run then pcall(a.run) end
			end)
			info.badge:SetText("操作")
			info.badge:SetTextColor(cv(C.textMid))
		end
	else
		--[管理态: 不再画勾选/执行, 只留 改/上移/下移/移除; 避免按钮叠在勾选框上]
		if entry.kind == "key" then
			local st = rowState(entry.id)
			info.badge:SetText(BADGE_TXT[st])
			info.badge:SetTextColor(badgeColor(st))
		else
			info.badge:SetText("操作")
			info.badge:SetTextColor(cv(C.textMid))
		end
		local x = -6
		local function small(txt, fn, w)
			local b = makeButton(row, txt, w or 26, 18)
			b:SetPoint("RIGHT", row, "RIGHT", x, 0)
			b:SetScript("OnClick", fn)
			x = x - (w or 26) - 4
			return b
		end
		small("✕", function() S6.removePin(entry.kind, entry.id) end)
		small("↓", function() S6.movePin(entry.kind, entry.id, 1) end)
		small("↑", function() S6.movePin(entry.kind, entry.id, -1) end)
		small("改", function()
			S6.showDialog("重命名置顶", "只改显示名，不影响该键的设置值。", {
				edit = true, text = label,
				onOK = function(txt)
					if txt and txt ~= "" then S6.renamePin(entry.kind, entry.id, txt) end
				end,
			})
		end, 30)
	end
	-- 点击标签跳转并高亮（控件区域不响应）
	local jump = CreateFrame("Button", nil, row)
	jump:SetPoint("LEFT", row, "LEFT", 34, 0)
	jump:SetPoint("RIGHT", row, "RIGHT", editMode and -110 or -60, 0)
	jump:SetHeight(ROW_H)
	jump:SetScript("OnClick", function() S6.jump(targetPage, entry.kind == "key" and entry.id or nil) end)
	info.jump = jump
	return y - ROW_H
end

local function buildPage1(pg)
	local y = 0
	local g, cy = beginGroup(pg, 1, y, "pins", "置顶项（默认 8 个高频项）", true, function()
		return string.format("共 %d 项置顶", #pins())
	end)
	local p = pins()
	if #p == 0 then
		local empty = g.body:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		setSmall(empty, 11)
		empty:SetPoint("TOPLEFT", g.body, "TOPLEFT", 14, cy + 2)
		empty:SetWidth(CARD_W - 28)
		empty:SetWordWrap(true)
		empty:SetText("还没有置顶项。点『添加置顶』从全部设置里挑，或点『恢复默认置顶』找回 8 个默认高频项。")
		empty:SetTextColor(cv(C.textMid))
		cy = cy - 30
	end
	for i, entry in ipairs(p) do
		if (entry.kind == "key" and KM[entry.id]) or (entry.kind == "action" and ACTIONS[entry.id]) then
			cy = buildPinRow(g.body, cy, entry, i)
		end
	end
	cy = cy - 4
	local mgr = makeButton(g.body, editMode and "完成管理" or "管理置顶（上移/下移/移除）", 210, 22)
	mgr:SetPoint("TOPLEFT", g.body, "TOPLEFT", 12, cy)
	mgr:SetScript("OnClick", function()
		editMode = not editMode
		S6.rebuild(1)
	end)
	local add = makeButton(g.body, "添加置顶", 90, 22)
	add:SetPoint("LEFT", mgr, "RIGHT", 8, 0)
	add:SetScript("OnClick", function() S6.openCatalog() end)
	local dft = makeButton(g.body, "恢复默认置顶", 110, 22)
	dft:SetPoint("LEFT", add, "RIGHT", 8, 0)
	dft:SetScript("OnClick", function()
		gdb().ui = gdb().ui or {}
		gdb().ui.pinned = nil
		pins()
		S6.rebuild(1)
	end)
	cy = cy - 32
	y = endGroup(g, cy, y)
	g, cy = beginGroup(pg, 1, y, "status", "当前状态", false)
	cy = addInfo(1, g.body, cy, "专精", specName, "状态", "zhuangtai spec zt")
	cy = addInfo(1, g.body, cy, "APL 方案", aplName, "状态", "apl")
	cy = addInfo(1, g.body, cy, "插件启用", function() return gdb().enabled ~= false and "开" or "关" end, "状态", "qiyong enable")
	cy = addInfo(1, g.body, cy, "一键驱散", function()
		local on = gdb().dispelEnabled == true
		if not isHealer() then return (on and "开" or "关") .. "（非治疗专精不生效）" end
		return on and "开" or "关"
	end, "状态", "qusan dispel")
	y = endGroup(g, cy, y)
	pg:SetHeight(-y + 4)
end

-- ============================================================
-- §7 页面/导航/搜索
-- ============================================================
local pageBuilders = {
	buildPage1, buildPage2, buildPage3, buildPage4, buildPage5,
}

local function ensurePage(n)
	if pageFrames[n] then return pageFrames[n] end
	--[滚动子帧必须是 ScrollFrame 的子级, 否则不会随滚动裁剪]
	local pg = CreateFrame("Frame", nil, scroll or root)
	pg:SetSize(CARD_W, 300)
	pageFrames[n] = pg
	local fn = pageBuilders[n]
	if fn then pcall(fn, pg) end
	return pg
end

local function paintNav()
	for i, b in ipairs(navBtns) do
		if i == curPage then
			b.bg:SetTexture(WHITE)
			b.bg:SetVertexColor(cv(C.accent, 0.22))
			b.bar:Show()
			b.text:SetTextColor(cv(C.textAccent))
		else
			b.bg:SetTexture(WHITE)
			b.bg:SetVertexColor(1, 1, 1, 0.045)
			b.bar:Hide()
			b.text:SetTextColor(cv(C.textMid))
		end
	end
end

local function applyScroll()
	if not scroll then return end
	scroll:SetVerticalScroll(0)
	local bar = pageBars[curPage]
	if bar then
		local child = pageFrames[curPage]
		local ch = (child and child.GetHeight and child:GetHeight()) or 0
		local vh = (scroll.GetHeight and scroll:GetHeight()) or 0
		local maxV = ch - vh
		if maxV < 0 then maxV = 0 end
		bar:SetMinMaxValues(0, maxV)
		bar:SetValue(0)
	end
end

local function switchPage(n)
	if n < 1 or n > 5 then n = 1 end
	--[F6: 切页销毁旧页控件(只保留目标页), 不在 scroll 下堆积隐藏帧;
	-- 目标页已存在则复用, 未访问过的页按静态索引+行构建]
	for i = 1, 5 do
		if i ~= n then destroyPage(i) end
	end
	curPage = n
	local pg = ensurePage(n)
	for i, f in pairs(pageFrames) do f:SetShown(i == n) end
	if scroll and scroll.SetScrollChild then scroll:SetScrollChild(pg) end
	applyScroll()
	paintNav()
	S6.refresh()
end

function S6.showPage(n)
	if not root then S6.open(n) return end
	root:Show()
	switchPage(n)
end

local function navKey(dir)
	if #lastResults > 0 and resultsBox and resultsBox:IsShown() then
		resultSel = resultSel + dir
		if resultSel < 1 then resultSel = #lastResults end
		if resultSel > #lastResults then resultSel = 1 end
		S6.renderResults()
		return
	end
	switchPage(curPage + dir)
end
S6.navKey = navKey

local function matchEntry(e, q)
	local label = (e.label or ""):lower()
	local kw = (e.kw or ""):lower()
	if label:find(q, 1, true) then return true end
	if kw:find(q, 1, true) then return true end
	if e.key and e.key:lower():find(q, 1, true) then return true end
	return false
end

function S6.search(q)
	q = tostring(q or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	local out = {}
	if q == "" then
		lastResults, resultSel = {}, 1
		return out
	end
	for _, e in ipairs(SEARCH) do
		if matchEntry(e, q) then
			out[#out + 1] = e
			if #out >= 12 then break end
		end
	end
	lastResults, resultSel = out, 1
	return out
end

function S6.results()
	local out = {}
	for i, e in ipairs(lastResults) do out[i] = e end
	return out
end

function S6.renderResults()
	if not resultsBox then return end
	for _, r in ipairs(resultsBox.rows or {}) do r:Hide() end
	resultsBox.rows = {}
	if #lastResults == 0 then resultsBox:Hide() return end
	local y = -4
	for i, e in ipairs(lastResults) do
		local b = CreateFrame("Button", nil, resultsBox)
		b:SetPoint("TOPLEFT", resultsBox, "TOPLEFT", 6, y)
		b:SetSize(340, 22)
		local t = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		setSmall(t, 11)
		t:SetAllPoints(b)
		t:SetJustifyH("LEFT")
		t:SetText(string.format("%s  ·  %s / %s", e.label, PAGES[e.page] and PAGES[e.page].label or "?", e.sec or ""))
		t:SetTextColor(i == resultSel and cv(C.textAccent) or cv(C.textMid))
		b:SetScript("OnClick", function()
			if e.add then
				S6.addPin(e.add.kind, e.add.id)
				S6.openCatalog()
			else
				S6.jump(e.page, e.key, e.gid)
			end
		end)
		resultsBox.rows[#resultsBox.rows + 1] = b
		y = y - 22
	end
	resultsBox:SetHeight(-y + 4)
	resultsBox:Show()
end

--[A: 跳转 = 切页 → 展开目标组 → 高亮目标行.
-- 组是折叠的, 只切页会让"命中却看不见"; 所以命中时强制展开并把展开态写进存档
-- (用户下次打开仍停在这个组, 符合"手动展开过就记住"的直觉), 然后重建页面再高亮]
function S6.jump(page, key, gid)
	page = tonumber(page) or 1
	if not root then S6.open(page) else switchPage(page) end
	local targetGid = gid or (key and GROUP_OF[key]) or nil
	if targetGid then
		if not groupOpen(page, targetGid) then
			groupStore()[groupId(page, targetGid)] = true
			if root then S6.rebuild(page) end
		end
	end
	if key and ROWS[key] then
		if highlightKey and ROWS[highlightKey] and ROWS[highlightKey].hl then ROWS[highlightKey].hl:Hide() end
		highlightKey = key
		if ROWS[key].hl then ROWS[key].hl:Show() end
	end
	if resultsBox then resultsBox:Hide() end
	if searchBox then searchBox:SetText("") end
	lastResults, resultSel = {}, 1
	return true
end

-- 目录（添加置顶用）：列出全部可搜索项 + 操作项，点击即加入置顶
function S6.openCatalog()
	if not resultsBox then return end
	lastResults = {}
	for _, e in ipairs(SEARCH) do
		if e.key and KM[e.key] then
			lastResults[#lastResults + 1] = { label = e.label, page = e.page, sec = e.sec, key = e.key,
				add = { kind = "key", id = e.key } }
		end
	end
	for id, a in pairs(ACTIONS) do
		lastResults[#lastResults + 1] = { label = a.label, page = a.page or 1, sec = "操作",
			add = { kind = "action", id = id } }
	end
	resultSel = 1
	S6.renderResults()
	if searchBox then searchBox:SetText("") end
end

-- ============================================================
-- §7b 折叠分组 API（page → group → control 的对外审计/操作口）
-- ============================================================
--[默认态由 beginGroup 的 defaultOpen 决定; 这里的"全部展开/收起"只写显式值,
-- 因此它永远不是默认状态(新角色/恢复默认后仍是"每页只展开 1 组")]
local function groupStat(page)
	local gp = GROUPS[page]
	local ids, openIds = {}, {}
	if not gp then return 0, 0, ids, openIds end
	for i = 1, #gp.order do
		local gid = gp.order[i]
		ids[i] = gid
		if groupOpen(page, gid) then openIds[#openIds + 1] = gid end
	end
	return #gp.order, #openIds, ids, openIds
end

function S6.groups(page)
	page = tonumber(page) or curPage
	if root and not GROUPS[page] then ensurePage(page) end
	local total, open, ids, openIds = groupStat(page)
	return { page = page, total = total, open = open, ids = ids, openIds = openIds }
end

function S6.groupOpen(page, gid)
	return groupOpen(tonumber(page) or curPage, gid)
end

--[折叠头那一行摘要的只读取数(冒烟断言"折叠头必须有摘要"用; 与面板显示同一函数)]
function S6.groupSummaryText(page, gid)
	local info = groupInfo(tonumber(page) or curPage, gid)
	if not info then return nil end
	return groupSummary(info)
end

function S6.setGroup(page, gid, open)
	page = tonumber(page) or curPage
	if not groupInfo(page, gid) then return false end
	groupStore()[groupId(page, gid)] = open and true or false
	if root then S6.rebuild(page) end
	return true
end

local function setAllGroups(page, open)
	page = tonumber(page) or curPage
	if root and not GROUPS[page] then ensurePage(page) end
	local gp = GROUPS[page]
	if not gp then return 0 end
	for i = 1, #gp.order do groupStore()[groupId(page, gp.order[i])] = open and true or false end
	if root then S6.rebuild(page) end
	return #gp.order
end

function S6.expandAll(page) return setAllGroups(page, true) end
function S6.collapseAll(page) return setAllGroups(page, false) end

--[恢复默认折叠: 清掉本页(或全部)的显式展开态, 回到"每页只展开最高频那组"]
function S6.resetGroups(page)
	page = tonumber(page)
	local g = groupStore()
	if page then
		local gp = GROUPS[page]
		for i = 1, #(gp and gp.order or {}) do g[groupId(page, gp.order[i])] = nil end
	else
		for k in pairs(g) do g[k] = nil end
	end
	if root then S6.rebuild(page or curPage) end
	return true
end

-- ============================================================
-- §7c 载具循环槽（导入/查看导出/清除；全部走 APLImporter 既有链路）
-- ============================================================
--[模板刻意只放注释与骨架, 不含任何技能 ID: 仓库没有可离线验证的奥杜尔载具技能数据,
-- 硬编码猜测会推出放不出来的技能. 用户需按自己客户端的载具技能自行填写]
local VEHICLE_TEMPLATE = table.concat({
	"-- 载具循环模板（空骨架，请按本端载具技能自行填写；插件不内置任何载具技能 ID）",
	"-- return 一个表: Callback() 返回「下一技能的法术ID」, ActionList 为 { {id, spell|macro, 载荷, 图标} }",
	"-- 示例(取消注释后把 12345 换成你自己客户端载具技能的法术ID/名称):",
	"-- local actions = {",
	"--   { 12345, \"spell\", \"载具技能名\", \"Interface\\\\Icons\\\\INV_Misc_QuestionMark\" },",
	"-- }",
	"-- return { Name = \"我的载具循环\", ActionList = actions,",
	"--   Callback = function() return 12345 end }",
}, "\n")

local vdlg
local function buildVehicleDialog()
	vdlg = CreateFrame("Frame", "HuaGuDuoSettings6VehicleAPL", UIParent)
	vdlg:SetFrameStrata("FULLSCREEN_DIALOG")
	vdlg:SetSize(520, 400)
	vdlg:EnableMouse(true)
	vdlg:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	panelBg(vdlg)
	vdlg.title = vdlg:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	setSmall(vdlg.title, 14)
	vdlg.title:SetPoint("TOPLEFT", vdlg, "TOPLEFT", 16, -14)
	vdlg.title:SetTextColor(cv(C.textAccent))
	vdlg.hint = vdlg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(vdlg.hint, 11)
	vdlg.hint:SetPoint("TOPLEFT", vdlg, "TOPLEFT", 16, -38)
	vdlg.hint:SetWidth(488)
	vdlg.hint:SetJustifyH("LEFT")
	vdlg.hint:SetWordWrap(true)
	vdlg.hint:SetTextColor(cv(C.textMid))
	local nl = vdlg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(nl, 11)
	nl:SetPoint("TOPLEFT", vdlg, "TOPLEFT", 16, -78)
	nl:SetText("名称")
	nl:SetTextColor(cv(C.textMid))
	vdlg.name = CreateFrame("EditBox", nil, vdlg)
	vdlg.name:SetPoint("TOPLEFT", vdlg, "TOPLEFT", 56, -76)
	vdlg.name:SetSize(160, 20)
	vdlg.name:SetAutoFocus(false)
	vdlg.name:SetMaxLetters(40)
	vdlg.name:SetFontObject("ChatFontNormal")
	vdlg.name:SetTextInsets(6, 6, 0, 0)
	local il = vdlg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(il, 11)
	il:SetPoint("TOPLEFT", vdlg, "TOPLEFT", 232, -78)
	il:SetText("ID")
	il:SetTextColor(cv(C.textMid))
	vdlg.id = CreateFrame("EditBox", nil, vdlg)
	vdlg.id:SetPoint("TOPLEFT", vdlg, "TOPLEFT", 258, -76)
	vdlg.id:SetSize(200, 20)
	vdlg.id:SetAutoFocus(false)
	vdlg.id:SetMaxLetters(40)
	vdlg.id:SetFontObject("ChatFontNormal")
	vdlg.id:SetTextInsets(6, 6, 0, 0)
	local scroll = CreateFrame("ScrollFrame", nil, vdlg)
	scroll:SetPoint("TOPLEFT", vdlg, "TOPLEFT", 16, -104)
	scroll:SetSize(488, 236)
	local sbg = scroll:CreateTexture(nil, "BACKGROUND")
	sbg:SetAllPoints(scroll)
	sbg:SetTexture(WHITE)
	sbg:SetVertexColor(1, 1, 1, 0.08)
	local edit = CreateFrame("EditBox", nil, scroll)
	edit:SetWidth(488)
	edit:SetAutoFocus(false)
	edit:SetMultiLine(true)
	edit:SetMaxLetters(0)
	edit:SetFontObject("ChatFontNormal")
	edit:SetTextInsets(6, 6, 4, 4)
	edit:SetJustifyH("LEFT")
	edit:SetJustifyV("TOP")
	edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	scroll:SetScrollChild(edit)
	scroll:SetScript("OnMouseWheel", function(self, delta)
		local cur = self:GetVerticalScroll()
		local max = self:GetVerticalScrollRange()
		self:SetVerticalScroll(math.max(0, math.min(max, cur - delta * 40)))
	end)
	vdlg.edit, vdlg.scroll = edit, scroll
	vdlg.status = vdlg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(vdlg.status, 11)
	vdlg.status:SetPoint("BOTTOMLEFT", vdlg, "BOTTOMLEFT", 16, 46)
	vdlg.status:SetWidth(360)
	vdlg.status:SetJustifyH("LEFT")
	vdlg.status:SetTextColor(cv(C.warm))
	vdlg.ok = makeButton(vdlg, "导入", 88, 24)
	vdlg.ok:SetPoint("BOTTOMRIGHT", vdlg, "BOTTOMRIGHT", -16, 14)
	vdlg.cancel = makeButton(vdlg, "关闭", 72, 24)
	vdlg.cancel:SetPoint("RIGHT", vdlg.ok, "LEFT", -8, 0)
	vdlg.cancel:SetScript("OnClick", function() vdlg:Hide() end)
	vdlg.ok:SetScript("OnClick", function()
		if vdlg._mode ~= "import" then vdlg:Hide() return end
		local VE = HuaGuDuo.Vehicle
		if not (VE and VE.importAPL) then vdlg.status:SetText("载具模块未加载") return end
		local body = edit:GetText() or ""
		if body == "" then vdlg.status:SetText("正文为空：请粘贴载具 APL 文本") return end
		local id = (vdlg.id:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if id == "" then id = "vehicle_" .. tostring(math.floor((GetTime() or 0) * 1000) % 1000000) end
		if not id:match("^[%w_%-]+$") then vdlg.status:SetText("ID 只允许字母/数字/下划线/中划线") return end
		local name = (vdlg.name:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if name == "" then name = id end
		local ok, res = VE.importAPL(id, name, body)
		if ok then
			vdlg.status:SetText("")
			vdlg:Hide()
			print("花咕朵[载具] 载具循环已导入: " .. name .. "（只提示，不代打）")
			S6.refresh()
		else
			vdlg.status:SetText(tostring(res))
		end
	end)
	vdlg:SetScript("OnHide", function()
		edit:ClearFocus()
		vdlg.name:ClearFocus()
		vdlg.id:ClearFocus()
	end)
	return vdlg
end

function S6.openVehicleAPL(mode)
	local VE = HuaGuDuo.Vehicle
	if not (VE and VE.importAPL) then
		print("花咕朵[载具] 载具模块未加载")
		return nil
	end
	if not vdlg then buildVehicleDialog() end
	mode = (mode == "export") and "export" or "import"
	vdlg._mode = mode
	vdlg.status:SetText("")
	vdlg.scroll:SetVerticalScroll(0)
	vdlg.edit:ClearFocus()
	vdlg.name:ClearFocus()
	vdlg.id:ClearFocus()
	if mode == "export" then
		vdlg.title:SetText("查看/导出载具 APL")
		vdlg.hint:SetText("下面是当前载具循环的原文（可直接全选复制备份）。此处为只读视图：修改不会保存。")
		local body, id, name = VE.exportAPLBody()
		vdlg.name:SetText(name and tostring(name) or "--")
		vdlg.id:SetText(id and tostring(id) or "--")
		vdlg.edit:SetText(body or "-- 还没有导入载具循环。用「导入载具 APL」粘贴你自己的载具循环；\n-- 插件不内置任何载具技能 ID。")
		vdlg.ok:Hide()
	else
		vdlg.title:SetText("导入载具 APL")
		vdlg.hint:SetText("与专精 APL 同一条导入链路（沙箱编译 + 存档持久化）。载具循环只做提示，不代打；"
			.. "插件不内置载具技能 ID，下面的模板只是空骨架。")
		vdlg.name:SetText("")
		vdlg.id:SetText("")
		vdlg.edit:SetText(VEHICLE_TEMPLATE)
		vdlg.ok.text:SetText("导入")
		vdlg.ok:Show()
	end
	vdlg:Show()
	return vdlg
end

function S6.deleteVehicleAPL()
	local VE = HuaGuDuo.Vehicle
	if not (VE and VE.deleteAPL) then
		print("花咕朵[载具] 载具模块未加载")
		return false
	end
	local list = VE.profiles()
	if #list == 0 then
		print("花咕朵[载具] 当前没有载具循环可清除")
		return false
	end
	local id = list[#list].id
	local ok, res = VE.deleteAPL(id)
	if ok then
		print("花咕朵[载具] 已清除载具循环: " .. tostring(id) .. "（载具内不再推荐，也不会回落本职循环）")
	else
		print("花咕朵[载具] 清除失败: " .. tostring(res))
	end
	S6.refresh()
	return ok
end

-- ============================================================
-- §8 置顶 API
-- ============================================================
function S6.pins()
	local out = {}
	for i, v in ipairs(pins()) do out[i] = { kind = v.kind, id = v.id, label = v.label } end
	return out
end

function S6.addPin(kind, id)
	local p = pins()
	if pinExists(p, kind, id) then return false end
	if kind == "key" and not KM[id] then return false end
	if kind == "action" and not ACTIONS[id] then return false end
	p[#p + 1] = { kind = kind, id = id }
	S6.rebuild(1)
	return true
end

function S6.removePin(kind, id)
	local p = pins()
	for i = #p, 1, -1 do
		if p[i].kind == kind and p[i].id == id then table.remove(p, i) end
	end
	S6.rebuild(1)
	return true
end

function S6.movePin(kind, id, dir)
	local p = pins()
	for i = 1, #p do
		if p[i].kind == kind and p[i].id == id then
			local j = i + (dir or 0)
			if j >= 1 and j <= #p then
				p[i], p[j] = p[j], p[i]
			end
			S6.rebuild(1)
			return true
		end
	end
	return false
end

function S6.renamePin(kind, id, label)
	for _, v in ipairs(pins()) do
		if v.kind == kind and v.id == id then
			v.label = label
			S6.rebuild(1)
			return true
		end
	end
	return false
end

-- ============================================================
-- §9 重置（分区/全量）
-- ============================================================
--[P3-03: 新面板"恢复全部默认"= 全部可见设置(有 spage 且未显式 reset=false);
-- 经典面板"恢复默认设置"= 注册表 reset 标记的 30 个用户设置键. 两者口径不同,
-- 这里各算一份, 用于按钮/确认框文案与冒烟断言, 不改变任何一方的重置行为]
local function newResetKeys()
	local out = {}
	for _, e in ipairs(SETTINGS.keys) do
		if ((e.spage ~= nil and e.reset ~= false) or e.group == "setting") and e.group ~= "legacy" then
			out[#out + 1] = e
		end
	end
	return out
end
local function classicResetCount()
	local n = 0
	for _, e in ipairs(SETTINGS.keys) do if e.reset then n = n + 1 end end
	return n
end
function S6.resetScope()
	local keys = {}
	for _, e in ipairs(newResetKeys()) do keys[#keys + 1] = e.key end
	return { keys = keys, count = #keys, classicCount = classicResetCount(), pins = true }
end
local function resetEntry(e)
	local d = gdb()
	if e.kind == "map" then d[e.key] = {}
	elseif e.def == nil or e.def == SETTINGS.unset then d[e.key] = nil
	else d[e.key] = e.def end
end

local function applyRuntime()
	local u = HuaGuDuo.UI
	if u.applyScale then u.applyScale(gdb().scale or 1) end
	if u.applyHudVisibility then u.applyHudVisibility() end
	if u.applyHudAlpha then u.applyHudAlpha() end
	if u.applyBadgeCorner then u.applyBadgeCorner() end
	if u.updateModeBadge then u.updateModeBadge() end
	local ex = HuaGuDuo.Executor
	if ex then
		if ex.setEnabled then ex.setEnabled(gdb().enabled ~= false) end
		if ex.setKeybind then ex.setKeybind(gdb().keybind or "F8") end
		if ex.setKeybind2 then ex.setKeybind2(gdb().keybind2) end
		if ex.setKeybindCycle then ex.setKeybindCycle(gdb().keybindCycle) end
		ex.useDirectDispatch = gdb().useDirectDispatch ~= false
	end
	local d = HuaGuDuo.Dispel
	if d and d.Sync then d.Sync() end
	local a = HuaGuDuo.APL
	if a and a.applyThresholds then a.applyThresholds(gdb()) end
	--[性能档是内部键: 重置后要把存量 throttleInterval 一起推回对应档位]
	gdb().throttleInterval = PERF_MS[gdb().perfTier] or 0
	if HuaGuDuo.HudManager then HuaGuDuo.HudManager.refresh(true) end
	local p = u.panel or _G.HuaGuDuoPanel
	if p then
		p:ClearAllPoints()
		p:SetPoint("CENTER", UIParent, "CENTER", gdb().x or 0, gdb().y or 0)
	end
end

function S6.pageOf(key)
	local e = KM[key]
	return (e and e.spage) or 0
end

function S6.resetPage(n)
	n = tonumber(n) or 0
	local done = {}
	if n == 1 then
		gdb().ui = gdb().ui or {}
		gdb().ui.pinned = nil
		pins()
		done[#done + 1] = "ui.pinned"
		S6.rebuild(1)
		lastResetPage = 1
		return done
	end
	for _, e in ipairs(SETTINGS.keys) do
		if e.spage == n and e.reset ~= false then
			resetEntry(e)
			done[#done + 1] = e.key
		end
	end
	applyRuntime()
	S6.rebuild(n)
	lastResetPage = n
	print(string.format("花咕朵[设置] 已重置第 %d 页（%d 个键）：%s", n, #done, table.concat(done, ",")))
	return done
end

function S6.resetAll()
	local done = {}
	local seen = {}
	local function take(key)
		if seen[key] then return end
		seen[key] = true
		done[#done + 1] = key
	end
	--[F4: 口径是"有页号且未显式 reset=false"的逐键清单(见 newResetKeys),
	-- 与重置本页/范围文案共用同一份注册表]
	for _, e in ipairs(newResetKeys()) do
		resetEntry(e)
		take(e.key)
	end
	gdb().ui = gdb().ui or {}
	gdb().ui.pinned = nil
	pins()
	take("ui.pinned")
	applyRuntime()
	S6.rebuild(1)
	lastResetPage = 0
	print(string.format("花咕朵[设置] 已恢复全部默认（%d 个键，含置顶）", #done))
	return done
end

-- ============================================================
-- §10 对话框（二次确认 / 导入导出 / 分区选择）
-- ============================================================
function S6.showDialog(title, msg, opts)
	opts = opts or {}
	if not dlg then
		dlg = CreateFrame("Frame", "HuaGuDuoSettings6Dialog", UIParent)
		dlg:SetFrameStrata("FULLSCREEN_DIALOG")
		dlg:SetSize(460, 190)
		dlg:EnableMouse(true)
		dlg:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
		panelBg(dlg)
		dlg.title = dlg:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		setSmall(dlg.title, 14)
		dlg.title:SetPoint("TOPLEFT", dlg, "TOPLEFT", 16, -14)
		dlg.title:SetTextColor(cv(C.textAccent))
		dlg.msg = dlg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		setSmall(dlg.msg, 11)
		dlg.msg:SetPoint("TOPLEFT", dlg, "TOPLEFT", 16, -42)
		dlg.msg:SetWidth(428)
		dlg.msg:SetJustifyH("LEFT")
		dlg.msg:SetJustifyV("TOP")
		dlg.msg:SetWordWrap(true)
		dlg.msg:SetTextColor(cv(C.textMid))
		dlg.edit = CreateFrame("EditBox", nil, dlg)
		dlg.edit:SetPoint("TOPLEFT", dlg, "TOPLEFT", 16, -104)
		dlg.edit:SetSize(428, 26)
		dlg.edit:SetAutoFocus(false)
		dlg.edit:SetMaxLetters(2000)
		dlg.edit:SetFontObject("ChatFontNormal")
		dlg.edit:SetTextInsets(6, 6, 0, 0)
		local ebg = dlg.edit:CreateTexture(nil, "BACKGROUND")
		ebg:SetAllPoints(dlg.edit)
		ebg:SetTexture(WHITE)
		ebg:SetVertexColor(1, 1, 1, 0.08)
		dlg.ok = makeButton(dlg, "确定", 110, 24)
		dlg.ok:SetPoint("BOTTOMRIGHT", dlg, "BOTTOMRIGHT", -16, 14)
		dlg.cancel = makeButton(dlg, "取消", 90, 24)
		dlg.cancel:SetPoint("RIGHT", dlg.ok, "LEFT", -8, 0)
		dlg.cancel:SetScript("OnClick", function()
			dlg:Hide()
			if dlg._onCancel then pcall(dlg._onCancel) end
		end)
		dlg.ok:SetScript("OnClick", function()
			local txt = dlg.edit:GetText()
			dlg:Hide()
			if dlg._onOK then pcall(dlg._onOK, txt) end
		end)
	end
	dlg.title:SetText(title or "")
	dlg.msg:SetText(msg or "")
	dlg._onOK = opts.onOK
	dlg._onCancel = opts.onCancel
	dlg.ok.text:SetText(opts.ok or "确定")
	if opts.edit then
		dlg.edit:Show()
		dlg.edit:SetText(opts.text or "")
		dlg.edit:HighlightText()
		dlg:SetHeight(200)
	else
		dlg.edit:Hide()
		dlg:SetHeight(160)
	end
	dlg:Show()
	return dlg
end

-- ============================================================
-- §10b 实机采集（/hgd fb）: 控制 + 预览 + 二次复制
-- 采集/序列化/剪贴板在 Core/Feedback.lua（只读消费，不碰推荐与施放链路）；
-- 本文件只负责"画出来 + 把文本选中交给用户按 Ctrl+C"。
-- 文案铁律: 走 EditBox 时只说"已选中，请按 Ctrl+C"，任何路径都不出现"已复制"（无回读证据）。
-- ============================================================
local fbUI

local function fbRefresh()
	if not fbUI then return end
	local FB = HuaGuDuo.Feedback
	if not FB then return end
	local rec = FB.isRecording() and true or false
	fbUI.main.text:SetText(rec and "停止并复制" or "开始采集")
	local st = FB.status() or {}
	local segs = FB.segmentCount() or 0
	local idx = FB.segmentIndex() or 1
	local lines = {}
	if rec then
		lines[#lines + 1] = string.format("采集中 %.1fs · 事件 %d · 丢弃 %d · 推荐通道 %s",
			tonumber(st.secs) or 0, tonumber(st.n) or 0, tonumber(st.drop) or 0, tostring(st.rec or "trace"))
		lines[#lines + 1] = "采集中不弹预览；停手后点『停止并复制』"
	elseif segs > 0 then
		lines[#lines + 1] = string.format("已停止 · 事件 %d · 丢弃 %d · 共 %d 段 · 第 %d 段 · 通道 %s",
			tonumber(st.n) or 0, tonumber(st.drop) or 0, segs, idx, tostring(st.clip or "editbox"))
		--[文本达预算上限时如实说明"只保留了最近一段", 避免用户以为前半段被吞]
		if tonumber(st.truncated) == 1 then
			lines[#lines + 1] = string.format(
				"文本达上限，仅保留最近 %.1f 秒（截断起点 %.1f 秒；更早事件已丢弃）",
				tonumber(st.keptSecs) or 0, tonumber(st.keptFrom) or 0)
		end
		lines[#lines + 1] = "已选中本段文本，请按 Ctrl+C（可反复点『复制本段(Ctrl+C)』重新选中）"
	else
		lines[#lines + 1] = "未采集 · 点『开始采集』复现问题，停手后点『停止并复制』"
		lines[#lines + 1] = "产物只含本专精推荐/施放/光环/资源/目标分桶，不含名字与服务器"
	end
	fbUI.status:SetText(table.concat(lines, "\n"))
	local seg = (segs > 0) and FB.segment(idx) or nil
	fbUI.title:SetText(segs > 0
		and string.format("实机采集（第 %d/%d 段 · clip=%s）", idx, segs, tostring(st.clip or "editbox"))
		or "实机采集（推荐 / 施放 / 光环 / 资源 / 目标）")
	if seg and seg ~= fbUI.lastText then
		fbUI.lastText = seg
		fbUI.edit:SetText(seg)
	end
	if seg then
		fbUI.buttons.copy:Enable()
	else
		fbUI.buttons.copy:Disable()
	end
	fbUI.buttons.prev:SetShown(segs > 1)
	fbUI.buttons.next:SetShown(segs > 1)
end

local function fbSelectCurrent()
	local FB = HuaGuDuo.Feedback
	if not FB or not fbUI then return false end
	local seg = FB.segment(FB.segmentIndex())
	if not seg then return false end
	fbUI.lastText = seg
	fbUI.edit:SetText(seg)
	fbUI.edit:SetFocus()
	fbUI.edit:HighlightText()
	return true
end

local function fbBuild()
	if fbUI then return fbUI end
	local f = CreateFrame("Frame", "HuaGuDuoFeedbackDialog", UIParent)
	f:SetSize(560, 336)
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	f:SetFrameStrata("FULLSCREEN_DIALOG")
	f:EnableMouse(true)
	panelBg(f)
	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	setSmall(title, 14)
	title:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -14)
	title:SetText("实机采集（推荐 / 施放 / 光环 / 资源 / 目标）")
	title:SetTextColor(cv(C.textAccent))
	local status = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(status, 11)
	status:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -40)
	status:SetWidth(528)
	status:SetHeight(34)
	status:SetJustifyH("LEFT")
	status:SetJustifyV("TOP")
	status:SetTextColor(cv(C.textMid))

	local edit = CreateFrame("EditBox", nil, f)
	edit:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -82)
	edit:SetSize(528, 150)
	edit:SetMultiLine(true)
	edit:SetAutoFocus(false)
	edit:SetMaxLetters(((HuaGuDuo.Feedback and HuaGuDuo.Feedback.SEG_CHARS) or 4000) + 512)
	edit:SetFontObject("ChatFontNormal")
	edit:SetTextInsets(6, 6, 4, 4)
	local ebg = edit:CreateTexture(nil, "BACKGROUND")
	ebg:SetAllPoints(edit)
	ebg:SetTexture(WHITE)
	ebg:SetVertexColor(1, 1, 1, 0.08)

	local main = makeButton(f, "开始采集", 150, 24)
	main:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -242)
	local preview = makeButton(f, "预览", 80, 24)
	preview:SetPoint("LEFT", main, "RIGHT", 8, 0)
	local prev = makeButton(f, "上一段", 80, 24)
	prev:SetPoint("LEFT", preview, "RIGHT", 8, 0)
	local nextB = makeButton(f, "下一段", 80, 24)
	nextB:SetPoint("LEFT", prev, "RIGHT", 8, 0)

	local copy = makeButton(f, "复制本段(Ctrl+C)", 190, 24)
	copy:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -276)
	local clearB = makeButton(f, "清空", 80, 24)
	clearB:SetPoint("LEFT", copy, "RIGHT", 8, 0)
	local closeB = makeButton(f, "关闭", 80, 24)
	closeB:SetPoint("LEFT", clearB, "RIGHT", 8, 0)

	fbUI = {
		frame = f, edit = edit, status = status, title = title,
		main = main, buttons = { copy = copy, prev = prev, next = nextB,
			main = main, preview = preview, clear = clearB, close = closeB },
		lastText = nil,
	}

	main:SetScript("OnClick", function()
		local FB = HuaGuDuo.Feedback
		if not FB then return end
		if FB.isRecording() then
			FB.stopAndPreview("user_stop")
		else
			local ok, why = FB.start()
			if not ok then print("花咕朵[采集] 无法开始: " .. tostring(why)) end
		end
		fbRefresh()
	end)
	preview:SetScript("OnClick", function()
		if fbSelectCurrent() then fbRefresh() end
	end)
	prev:SetScript("OnClick", function()
		local FB = HuaGuDuo.Feedback
		if not FB then return end
		FB.setSegment(FB.segmentIndex() - 1)
		fbSelectCurrent()
		fbRefresh()
	end)
	nextB:SetScript("OnClick", function()
		local FB = HuaGuDuo.Feedback
		if not FB then return end
		FB.setSegment(FB.segmentIndex() + 1)
		fbSelectCurrent()
		fbRefresh()
	end)
	copy:SetScript("OnClick", function()
		local FB = HuaGuDuo.Feedback
		if not FB then return end
		local ch = FB.copySegment(FB.segmentIndex())
		if not ch then
			print("花咕朵[采集] 暂无可复制的采集结果（先点『开始采集』再『停止并复制』）")
			return
		end
		fbSelectCurrent()
		if ch == "api" then
			print("花咕朵[采集] 已调用剪贴板接口（未做回读校验）；若未生效请在本段按 Ctrl+C")
		else
			print("花咕朵[采集] 已选中本段文本，请按 Ctrl+C")
		end
		fbRefresh()
	end)
	clearB:SetScript("OnClick", function()
		local FB = HuaGuDuo.Feedback
		if FB then FB.clear() end
		fbUI.lastText = nil
		fbUI.edit:SetText("")
		fbRefresh()
	end)
	closeB:SetScript("OnClick", function() f:Hide() end)

	f:SetScript("OnShow", function(self)
		fbRefresh()
		self._acc = 0
		self:SetScript("OnUpdate", function(s, e)
			s._acc = (s._acc or 0) + (tonumber(e) or 0)
			if s._acc < 0.5 then return end
			s._acc = 0
			fbRefresh()
		end)
	end)
	f:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
	return fbUI
end

--[审计口: 预览窗控件(离线冒烟据此断言首段文本/二次复制/按钮文案), 不参与业务]
function S6.feedbackUI()
	return fbUI
end

function S6.showFeedback()
	local FB = HuaGuDuo.Feedback
	if not FB then
		print("花咕朵[采集] 采集模块未加载（检查 TOC 是否登记 Core\\Feedback.lua）")
		return nil
	end
	local ui = fbBuild()
	fbRefresh()
	ui.frame:Show()
	return ui.frame
end

-- 分区重置选择器：五个页各一个按钮（只重置该页键集）
local chooser
function S6.resetChooser()
	if not chooser then
		chooser = CreateFrame("Frame", "HuaGuDuoSettings6Reset", UIParent)
		chooser:SetFrameStrata("FULLSCREEN_DIALOG")
		chooser:SetSize(420, 260)
		chooser:EnableMouse(true)
		chooser:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
		panelBg(chooser)
		local t = chooser:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		setSmall(t, 14)
		t:SetPoint("TOPLEFT", chooser, "TOPLEFT", 16, -14)
		t:SetText("分区重置（只动所选页的注册表键）")
		t:SetTextColor(cv(C.textAccent))
		local y = -44
		for i, p in ipairs(PAGES) do
			local b = makeButton(chooser, "重置「" .. p.label .. "」", 210, 24)
			b:SetPoint("TOPLEFT", chooser, "TOPLEFT", 16, y)
			b:SetScript("OnClick", function()
				chooser:Hide()
				S6.resetPage(i)
			end)
			y = y - 30
		end
		local close = makeButton(chooser, "取消", 90, 24)
		close:SetPoint("BOTTOMRIGHT", chooser, "BOTTOMRIGHT", -16, 14)
		close:SetScript("OnClick", function() chooser:Hide() end)
	end
	chooser:Show()
	return chooser
end

-- ============================================================
-- §11 刷新与重建
-- ============================================================
local function refreshList(list)
	for _, info in ipairs(list) do
		if info.refresh then pcall(info.refresh) end
	end
end

--[A: 组头摘要随设置值/开关数变化; 只刷当前页存活组的文案(页销毁后 info 不在表里)]
local function refreshGroupSummaries()
	for page, gp in pairs(GROUPS) do
		if pageFrames[page] then
			for _, gid in ipairs(gp.order) do
				local info = gp.byId[gid]
				if info and info.sum then
					local ok, s = pcall(groupSummary, info)
					if ok and type(s) == "string" then info.sum:SetText(s) end
				end
			end
		end
	end
end

function S6.refresh()
	for _, list in pairs(ROWS) do refreshList(list) end
	refreshList(INFO)
	refreshList(PIN_ROWS)
	refreshGroupSummaries()
	if tipFrame then tipFrame:Hide() end
end

--[F6: 真正销毁一页的控件树并摘掉该页的运行期登记(行/信息/置顶/动态搜索项).
-- 3.3.5 没有 DestroyFrame: 先解锚 + Hide, 再 SetParent(nil) 断链, 整棵子树交给 GC.
-- 静态搜索项随即可重挂, 保证"没打开过的页也能搜到"]
destroyPage = function(page)
	local old = pageFrames[page]
	if old then
		if scroll and scroll.GetScrollChild and scroll:GetScrollChild() == old then
			pcall(scroll.SetScrollChild, scroll, nil)
		end
		old:Hide()
		old:ClearAllPoints()
		pcall(old.SetParent, old, nil)
		pageFrames[page] = nil
		destroyed = destroyed + 1
	end
	for key, list in pairs(ROWS) do
		local keep = {}
		for _, info in ipairs(list) do if info.page ~= page then keep[#keep + 1] = info end end
		if #keep == 0 then ROWS[key] = nil else ROWS[key] = keep end
	end
	local function prune(list)
		local keep = {}
		for _, info in ipairs(list) do if info.page ~= page then keep[#keep + 1] = info end end
		return keep
	end
	INFO = prune(INFO)
	PIN_ROWS = prune(PIN_ROWS)
	local keep = {}
	SEARCH_IX = {}
	for _, e in ipairs(SEARCH) do
		if e.page ~= page then
			keep[#keep + 1] = e
			SEARCH_IX[searchId(e.page, e.label, e.key)] = e
		end
	end
	SEARCH = keep
	SEARCH_BY_PAGE[page] = nil
	--[A: 组登记也随页销毁; 展开状态在 db.ui.groups 里, 重建时按同一 id 还原(顺序由页面构建器给出)]
	GROUPS[page] = nil
	addStaticPage(page)
end

function S6.rebuild(page)
	if not root then return end
	page = page or curPage
	destroyPage(page)
	local pg = ensurePage(page)
	addStaticPage(page)
	pg:SetShown(page == curPage)
	if scroll and scroll.SetScrollChild then scroll:SetScrollChild(pg) end
	if page == curPage then applyScroll() end
	S6.refresh()
end

function S6.set(key, v)
	local e = KM[key]
	if not e then return false end
	local nv = clampFor(key, v)
	if nv == nil then return false end
	local d = gdb()
	d[key] = nv
	local fx = EFFECT[key]
	if fx then pcall(fx, nv) end
	S6.refresh()
	return true
end

-- ============================================================
-- §12 根面板
-- ============================================================
local function buildTipFrame()
	tipFrame = CreateFrame("Frame", nil, UIParent)
	tipFrame:SetFrameStrata("TOOLTIP")
	tipFrame:SetSize(320, 34)
	tipFrame:EnableMouse(false)
	local bg = tipFrame:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(tipFrame)
	bg:SetTexture(WHITE)
	bg:SetVertexColor(cv(C.popBg or C.inset, 0.96))
	local bd = tipFrame:CreateTexture(nil, "BORDER")
	bd:SetPoint("TOPLEFT", tipFrame, "TOPLEFT", -1, 1)
	bd:SetPoint("BOTTOMRIGHT", tipFrame, "BOTTOMRIGHT", 1, -1)
	bd:SetTexture(WHITE)
	bd:SetVertexColor(cv(C.accent, 0.4))
	tipText = tipFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(tipText, 11)
	tipText:SetPoint("TOPLEFT", tipFrame, "TOPLEFT", 8, -6)
	tipText:SetPoint("BOTTOMRIGHT", tipFrame, "BOTTOMRIGHT", -8, 6)
	tipText:SetJustifyH("LEFT")
	tipText:SetJustifyV("TOP")
	tipText:SetWordWrap(true)
	tipText:SetTextColor(cv(C.textHi))
	tipFrame:Hide()
end

local function applyFit()
	if not root then return end
	local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
	local fit = 1
	if sw and sh and sh > 0 then fit = math.min(1, (sh * 0.92) / H, (sw * 0.92) / W) end
	if fit < 0.6 then fit = 0.6 end
	root:SetScale(fit)
end

local function buildRoot()
	buildTipFrame()
	root = CreateFrame("Frame", "HuaGuDuoSettings6", UIParent)
	root:SetSize(W, H)
	root:SetFrameStrata("DIALOG")
	root:EnableMouse(true)
	root:SetMovable(true)
	root:SetClampedToScreen(true)
	panelBg(root, 2)
	local header = root:CreateTexture(nil, "ARTWORK")
	header:SetPoint("TOPLEFT", root, "TOPLEFT", 2, -2)
	header:SetPoint("TOPRIGHT", root, "TOPRIGHT", -2, -2)
	header:SetHeight(HEAD_H - 4)
	header:SetTexture(WHITE)
	header:SetVertexColor(1, 1, 1, 0.05)
	local title = root:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	setSmall(title, 15)
	title:SetPoint("TOPLEFT", root, "TOPLEFT", 16, -14)
	title:SetText("花咕朵 · 设置")
	title:SetTextColor(cv(C.textAccent))
	local close = makeButton(root, "✕", 24, 22)
	close:SetPoint("TOPRIGHT", root, "TOPRIGHT", -10, -10)
	close:SetScript("OnClick", function() S6.close() end)
	-- 拖拽
	local drag = CreateFrame("Frame", nil, root)
	drag:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
	drag:SetPoint("TOPRIGHT", root, "TOPRIGHT", -40, 0)
	drag:SetHeight(HEAD_H - 4)
	drag:EnableMouse(true)
	drag:SetScript("OnMouseDown", function() root:StartMoving() end)
	drag:SetScript("OnMouseUp", function() root:StopMovingOrSizing() end)
	-- 搜索
	searchBox = CreateFrame("EditBox", nil, root)
	searchBox:SetPoint("TOPLEFT", root, "TOPLEFT", NAV_W + PAD + 4, -13)
	searchBox:SetSize(300, 22)
	searchBox:SetAutoFocus(false)
	searchBox:SetMaxLetters(40)
	searchBox:SetFontObject("ChatFontNormal")
	searchBox:SetTextInsets(8, 8, 0, 0)
	searchBox:SetText("")
	local sBg = searchBox:CreateTexture(nil, "BACKGROUND")
	sBg:SetAllPoints(searchBox)
	sBg:SetTexture(WHITE)
	sBg:SetVertexColor(1, 1, 1, 0.08)
	local hint = root:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	setSmall(hint, 11)
	hint:SetPoint("LEFT", searchBox, "LEFT", 8, 0)
	hint:SetText("搜索设置（中文/英文/拼音首字母）")
	hint:SetTextColor(cv(C.textMid))
	searchBox:SetScript("OnEditFocusGained", function() hint:Hide() end)
	searchBox:SetScript("OnEditFocusLost", function()
		if searchBox:GetText() == "" then hint:Show() end
	end)
	searchBox:SetScript("OnTextChanged", function(self, user)
		if not user then return end
		S6.search(self:GetText())
		S6.renderResults()
	end)
	searchBox:SetScript("OnKeyDown", function(self, key)
		if key == "ENTER" then
			if #lastResults > 0 then
				local e = lastResults[resultSel] or lastResults[1]
				S6.jump(e.page, e.key, e.gid)
				self:ClearFocus()
			end
		elseif key == "DOWN" then
			navKey(1)
		elseif key == "UP" then
			navKey(-1)
		elseif key == "ESCAPE" then
			if resultsBox then resultsBox:Hide() end
			self:ClearFocus()
			S6.close()
		end
	end)
	--[A: 全部展开/收起 = 手动动作(不是默认态). 作用范围是"当前页", 因为页内容各自独立;
	-- 放在搜索框右侧, 不占页内空间, 也不影响滚动区高度]
	local expandBtn = makeButton(root, "全部展开", 72, 20)
	expandBtn:SetPoint("TOPLEFT", root, "TOPLEFT", NAV_W + PAD + 314, -14)
	expandBtn:SetScript("OnClick", function() S6.expandAll(curPage) end)
	local collapseBtn = makeButton(root, "全部收起", 72, 20)
	collapseBtn:SetPoint("LEFT", expandBtn, "RIGHT", 6, 0)
	collapseBtn:SetScript("OnClick", function() S6.collapseAll(curPage) end)
	root.expandBtn, root.collapseBtn = expandBtn, collapseBtn
	-- 搜索结果浮层
	resultsBox = CreateFrame("Frame", nil, root)
	resultsBox:SetFrameStrata("DIALOG")
	resultsBox:SetPoint("TOPLEFT", searchBox, "BOTTOMLEFT", 0, -4)
	resultsBox:SetSize(352, 40)
	resultsBox:EnableMouse(true)
	panelBg(resultsBox)
	resultsBox.rows = {}
	resultsBox:Hide()
	-- 左导航
	local ny = -HEAD_H - 10
	for i, p in ipairs(PAGES) do
		local b = CreateFrame("Button", nil, root)
		b:SetPoint("TOPLEFT", root, "TOPLEFT", PAD, ny)
		b:SetSize(NAV_W - PAD, 34)
		local bg = b:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints(b)
		bg:SetTexture(WHITE)
		bg:SetVertexColor(1, 1, 1, 0.045)
		local bar = b:CreateTexture(nil, "ARTWORK")
		bar:SetPoint("LEFT", b, "LEFT", 0, 0)
		bar:SetSize(3, 22)
		bar:SetTexture(WHITE)
		bar:SetVertexColor(cv(C.ready))
		bar:Hide()
		local t = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		setSmall(t, 12)
		t:SetPoint("LEFT", b, "LEFT", 12, 0)
		t:SetWidth(NAV_W - PAD - 16)
		t:SetJustifyH("LEFT")
		t:SetText(p.label)
		t:SetTextColor(cv(C.textMid))
		b.bg, b.bar, b.text = bg, bar, t
		b:SetScript("OnClick", function() switchPage(i) end)
		navBtns[i] = b
		ny = ny - 38
	end
	-- 内容滚动区
	scroll = CreateFrame("ScrollFrame", "HuaGuDuoSettings6Scroll", root)
	scroll:SetPoint("TOPLEFT", root, "TOPLEFT", NAV_W + PAD - 4, -HEAD_H - 4)
	scroll:SetSize(SCROLL_W, H - HEAD_H - 18)
	scroll:EnableMouseWheel(true)
	local function scrollTo(v)
		if v < 0 then v = 0 end
		local child = pageFrames[curPage]
		local maxV = 0
		if child and child.GetHeight then
			maxV = math.max(0, (child:GetHeight() or 0) - (scroll:GetHeight() or 0))
		end
		if v > maxV then v = maxV end
		scroll:SetVerticalScroll(v)
		if pageBars[curPage] then pageBars[curPage]:SetValue(v) end
	end
	scroll:SetScript("OnMouseWheel", function(_, delta)
		local cur = 0
		if scroll.GetVerticalScroll then
			local got = scroll:GetVerticalScroll()
			if type(got) == "number" then cur = got end
		end
		scrollTo(cur - delta * 40)
	end)
	local sbar = CreateFrame("Slider", "HuaGuDuoSettings6Bar", root)
	sbar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 6, 0)
	sbar:SetSize(10, H - HEAD_H - 18)
	sbar:SetOrientation("VERTICAL")
	sbar:SetMinMaxValues(0, 100)
	sbar:SetValueStep(1)
	local st = sbar:CreateTexture(nil, "BACKGROUND")
	st:SetAllPoints(sbar)
	st:SetTexture(WHITE)
	st:SetVertexColor(1, 1, 1, 0.06)
	local thumb = sbar:CreateTexture(nil, "OVERLAY")
	thumb:SetSize(8, 24)
	thumb:SetTexture(WHITE)
	thumb:SetVertexColor(cv(C.accent, 0.8))
	sbar:SetThumbTexture(thumb)
	--[F3: 之前只登记 pageBars[1], 2~5 页 applyScroll 找不到滚动条 → 范围恒为 0,
	-- 拖到底也到不了底部; 五页共用同一根 sbar, 每页切换时只换范围]
	for i = 1, 5 do pageBars[i] = sbar end
	sbar:SetScript("OnValueChanged", function(_, v)
		if scroll.SetVerticalScroll then scroll:SetVerticalScroll(v) end
	end)
	-- 键盘导航：Esc 关闭 / ↑↓ 翻页或移动搜索结果
	if _G.deferKeyboardEnable then
		_G.deferKeyboardEnable(root, true)
	else
		pcall(root.EnableKeyboard, root, true)
	end
	root:SetScript("OnKeyDown", function(_, key)
		if key == "ESCAPE" then
			if resultsBox and resultsBox:IsShown() then resultsBox:Hide() return end
			S6.close()
		elseif key == "DOWN" then
			navKey(1)
		elseif key == "UP" then
			navKey(-1)
		elseif key == "HOME" then
			switchPage(1)
		elseif key == "END" then
			switchPage(5)
		end
	end)
	root:HookScript("OnHide", function()
		if resultsBox then resultsBox:Hide() end
	end)
	root:HookScript("OnShow", function()
		applyFit()
		S6.refresh()
	end)
	-- 自适应：4K/低分辨率都不溢出（每次打开重算，UI 缩放改过也能跟上）
	applyFit()
	root:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
end

function S6.open(page)
	if not root then buildRoot() end
	applyFit()
	root:Show()
	switchPage(tonumber(page) or curPage)
end

function S6.close()
	if resultsBox then resultsBox:Hide() end
	if root then root:Hide() end
end

function S6.toggle()
	if root and root:IsShown() then S6.close() else S6.open() end
end

function S6.state()
	local counts = {}
	for i = 1, 5 do counts[i] = 0 end
	for _, e in ipairs(SEARCH) do counts[e.page] = (counts[e.page] or 0) + 1 end
	local seenId, dup = {}, 0
	for _, e in ipairs(SEARCH) do
		local id = searchId(e.page, e.label, e.key)
		if seenId[id] then dup = dup + 1 else seenId[id] = true end
	end
	local rowCount = 0
	for _, list in pairs(ROWS) do rowCount = rowCount + #list end
	rowCount = rowCount + #INFO
	--[A: 组状态只读审计口(冒烟断言"每页默认只展开 1 组/高级页全折叠/控件总数不变"用)]
	local gt, go, gids, goids = groupStat(curPage)
	local groupTotals, groupOpens = {}, {}
	for i = 1, 5 do
		local t, o = groupStat(i)
		groupTotals[i], groupOpens[i] = t, o
	end
	return {
		shown = root ~= nil and root:IsShown(),
		page = curPage,
		pages = 5,
		built = { pageFrames[1] ~= nil, pageFrames[2] ~= nil, pageFrames[3] ~= nil,
			pageFrames[4] ~= nil, pageFrames[5] ~= nil },
		rows = rowCount,
		pins = #pins(),
		editMode = editMode,
		highlight = highlightKey,
		searchCounts = counts,
		searchTotal = #SEARCH,
		searchDup = dup,
		results = #lastResults,
		lastResetPage = lastResetPage,
		destroyed = destroyed,
		legacyMap = LEGACY_TO_NEW,
		classicEntry = true,
		groups = { page = curPage, total = gt, open = go, ids = gids, openIds = goids },
		groupTotals = groupTotals,
		groupOpens = groupOpens,
	}
end

-- ============================================================
-- §13 覆盖旧入口：showPage 1..4 → 新页（5 直通）
-- ============================================================
function UI.showPage(i)
	i = tonumber(i)
	if i and i == 5 then return S6.open(i) end
	local n = (i and LEGACY_TO_NEW[i]) or 1
	return S6.open(n)
end

-- 旧的"设置"入口（角标菜单/右键）改为默认新面板的 HUD 页
function UI.openSettings()
	return S6.open(3)
end

--[经典面板是惰性构建的: 它的 APL 选择/导入/技能列表入口在 buildConfig 里才赋值.
-- 新面板/斜杠命令可能在面板构建前就调用这些出口, 这里补一层"先建经典面板再开弹窗"的包装;
-- 经典面板构建后会用真实现覆盖同名出口, 两边行为一致]
if type(UI.openAPLPicker) ~= "function" then
	UI.openAPLPicker = function() legacyDialog("openAPLPicker", 2) end
end
if type(UI.openAPLImport) ~= "function" then
	UI.openAPLImport = function() legacyDialog("openAPLImport", 2) end
end
if type(UI.openSpellList) ~= "function" then
	UI.openSpellList = function() legacyDialog("openSpellList", 3) end
end

return S6
