--[[
UI/Settings6.lua  5.0.0 六页设置面板（feat/settings-6page）

定位：
  这是默认设置面板（左侧 6 页 + 右侧可滚动内容）。旧的四页签面板（UI/UI.lua 里的
  HuaGuDuoConfig）**保留一版**，从"高级与诊断 → 经典设置入口"以及 /hgd classic 进入，
  两套界面共用同一份设置键注册表（UI.SETTINGS.keys）、同一份存档（HuaGuDuoDB）、
  同一套即时生效出口（UI.applyScale / applyHudVisibility / applyHudAlpha / Executor.set* …），
  不复制推荐逻辑、不复制 APL 数据。

边界（与任务书一致）：
  - 只推荐不代打：本文件不碰 Engine/Executor 的推荐与施法判定，只改显示/开关；
  - 不改 APL 推荐逻辑、皮肤系统、四端实机；版本差异仍在 Core/Compat.lua；
  - 所有旧存档键原样保留；新增键只有 db.ui / db.hudAlpha / db.perfTier 三个，且只加不改；
  - 不升 CONFIG_VERSION（migrateConfig 的语义没变）；
  - 语音只 PlaySoundFile 随包音频：未安装音色位显式提示并禁用试听，绝不静默回落；
  - 战斗安全：面板只创建普通 Frame/Button，不调用受保护函数；语音试听/停止全程 pcall。

对外（供冒烟与其它模块）：
  HuaGuDuo.Settings6 / UI.Settings6
  S6.open(page) / S6.close() / S6.toggle()
  S6.state()           当前页/行数/置顶/搜索结果/语音下拉/高亮（只读审计口）
  S6.search(q)         返回命中列表（中文/英文/拼音首字母）
  S6.jump(page, key)   跳页并高亮该行
  S6.pins()            置顶项副本
  S6.addPin(kind,id) / S6.removePin(kind,id) / S6.movePin(kind,id,dir) / S6.renamePin(kind,id,label)
  S6.resetPage(n)      分区重置（只动该页注册表键，返回被重置键清单）
  S6.resetAll()        全量恢复默认（返回被重置键清单；UI 侧按钮有二次确认）
  S6.pageOf(key)       键 → 六页页号（来自注册表 spage）
  S6.voiceMenuOpen()   语音下拉是否展开
  S6.previewCurrent()  试听当前音色（未安装/缺索引返回 false + 原因）
  UI.showPage(1..4)    旧页号映射到新页（1→常用, 2→HUD显示, 3→循环与推荐, 4→治疗与驱散）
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
local function gdb() return _G.HuaGuDuoDB or {} end
local function voiceMod() return HuaGuDuo.Voice end

-- 注册表按 key 建索引（页面/类型/默认值/枚举/边界只认这一份）
local KM = {}
for _, e in ipairs(SETTINGS.keys) do KM[e.key] = e end

local PAGES = {
	{ id = 1, label = "常用", kw = "changyong common pin" },
	{ id = 2, label = "循环与推荐", kw = "xunhuanyutuijian rotation apl recommend" },
	{ id = 3, label = "HUD 显示", kw = "hud xianshi display" },
	{ id = 4, label = "语音播报", kw = "yuyin bobao voice tts" },
	{ id = 5, label = "治疗与驱散", kw = "zhiliao yuqusan heal dispel" },
	{ id = 6, label = "高级与诊断", kw = "gaoji yuzhenduan advanced diag" },
}
--[旧页号 → 新页号: 旧"基本"落在常用, 旧"显示"落在 HUD, 旧"输出"落在循环, 旧"治疗"落在治疗页.
-- showPage(1..4) 必须按这张表走, 错位会让 /hgd 与角标菜单打开错误的页]
local LEGACY_TO_NEW = { 1, 3, 2, 5 }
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
	hideHud = { "隐藏信息带", "只影响信息带显示；推荐计算/按键/朗读照常", "yincang hidehud ycxxd" },
	hideInCombat = { "战斗中隐藏", "进战自动隐藏信息带，脱战恢复（只影响显示，推荐/按键/朗读照常）", "zhandouzhongyincang hideincombat zzyc" },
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
	hideAutoAttack = { "隐藏普攻兜底", "按专精保存：兜底回普攻时保持上一个技能图标", "yincangpugong hideautoattack ycpg" },
	ttsEnabled = { "开启朗读", "推荐变化时朗读技能名（默认关闭，节流 ≥0.5s）", "kaiqilangdu ttsenabled kqld" },
	ttsVoice = { "音色", "已安装音色可试听；未安装音色位只有元数据", "yin se ttsvoice ys" },
	ttsVolume = { "音量", "低/中/高：三档预生成增益文件", "yinliang volume yl" },
	ttsScope = { "朗读范围", "当前推荐 / 下一个推荐 / 两者", "langdufanwei scope ldfw" },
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
}

-- 枚举显示名与轮换顺序（值集合仍以注册表 enum 为准）
local ENUM_TXT = {
	hudDensity = { minimal = "极简", standard = "标准", assist = "辅助" },
	hudCorner = { TOPLEFT = "左上", TOPRIGHT = "右上", BOTTOMLEFT = "左下", BOTTOMRIGHT = "右下" },
	targetMode = { smart = "智能", single = "单体", aoe = "多目标" },
	perfTier = { full = "流畅（每帧）", balanced = "均衡（30ms）", economy = "省电（60ms）" },
	ttsVolume = SETTINGS.volumeLabel,
	ttsScope = SETTINGS.scopeLabel,
}
local ENUM_ORDER = {
	hudDensity = { "minimal", "standard", "assist" },
	hudCorner = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" },
	targetMode = { "smart", "single", "aoe" },
	perfTier = { "full", "balanced", "economy" },
	ttsVolume = SETTINGS.volumeOrder,
	ttsScope = SETTINGS.scopeOrder,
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
function EFFECT.dispelEnabled() local d = HuaGuDuo.Dispel; if d and d.Sync then d.Sync() end end
function EFFECT.useDirectDispatch(v) local ex = HuaGuDuo.Executor; if ex then ex.useDirectDispatch = v ~= false end end
function EFFECT.ttsEnabled() if UI.ttsRefresh then UI.ttsRefresh() end end
function EFFECT.ttsVoice() if UI.ttsRefresh then UI.ttsRefresh() end end
function EFFECT.ttsVolume() if UI.ttsRefresh then UI.ttsRefresh() end end
function EFFECT.ttsScope() if UI.ttsRefresh then UI.ttsRefresh() end end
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
	{ kind = "key", id = "ttsEnabled" },
	{ kind = "action", id = "preview" },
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
local root, scroll, searchBox, resultsBox, tipFrame, tipText, voiceMenu, dlg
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
	bg:SetTexture(0.05, 0.06, 0.08, 0.96)
	local bd = f:CreateTexture(nil, "BORDER")
	bd:SetPoint("TOPLEFT", f, "TOPLEFT", -(inset or 1), (inset or 1))
	bd:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", (inset or 1), -(inset or 1))
	bd:SetTexture(1, 1, 1, 0.10)
	return bg, bd
end

local function makeButton(parent, text, w, h)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(b)
	bg:SetTexture(1, 1, 1, 0.07)
	local bd = b:CreateTexture(nil, "BORDER")
	bd:SetPoint("TOPLEFT", b, "TOPLEFT", -1, 1)
	bd:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 1, -1)
	bd:SetTexture(1, 1, 1, 0.14)
	local t = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(t)
	t:SetAllPoints(b)
	t:SetJustifyH("CENTER")
	t:SetJustifyV("MIDDLE")
	t:SetText(text or "")
	t:SetTextColor(cv(C.textAccent))
	b.text = t
	b.bg = bg
	b:HookScript("OnEnter", function() bg:SetTexture(1, 1, 1, 0.14) end)
	b:HookScript("OnLeave", function() bg:SetTexture(1, 1, 1, 0.07) end)
	return b
end

local function makeCheck(parent, onSet)
	local cb = CreateFrame("CheckButton", nil, parent)
	cb:SetSize(18, 18)
	local box = cb:CreateTexture(nil, "BORDER")
	box:SetAllPoints(cb)
	box:SetTexture(1, 1, 1, 0.10)
	local mark = cb:CreateTexture(nil, "OVERLAY")
	mark:SetPoint("CENTER", cb, "CENTER", 0, 0)
	mark:SetSize(10, 10)
	mark:SetTexture(cv(C.ready))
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
-- §5 行构建（bool / enum / slider / action / info）
-- ============================================================
local BADGE_TXT = { on = "开", off = "关", na = "不可用" }
local function badgeColor(state)
	if state == "on" then return cv(C.ready) end
	if state == "na" then return cv(C.warm) end
	return cv(C.textMid)
end

local function rowState(key)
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
	row:EnableMouse(true)
	local hl = row:CreateTexture(nil, "BACKGROUND")
	hl:SetAllPoints(row)
	hl:SetTexture(cv(C.accent, 0.20))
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
	return row, info
end

local function searchId(page, label, key)
	return page .. "|" .. (key or ("@" .. tostring(label)))
end

--[F1: 去重 + 可补更准的标签. 静态索引先建全量, 行构建时同 id 只更新文案,
-- 不会因为"访问过页面"多出一条重复结果]
local function pushSearch(page, sec, label, key, kw)
	local id = searchId(page, label, key)
	local hit = SEARCH_IX[id]
	if hit then
		hit.sec, hit.label, hit.kw = sec, label, kw or hit.kw
		return hit
	end
	local e = { page = page, sec = sec, label = label, key = key, kw = kw or "" }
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
	pushSearch(page, sec, m[1], key, m[3])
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
	pushSearch(page, sec, m[1], key, m[3])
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
	track:SetTexture(1, 1, 1, 0.16)
	local thumb = s:CreateTexture(nil, "OVERLAY")
	thumb:SetSize(8, 16)
	thumb:SetTexture(cv(C.accent))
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
	pushSearch(page, sec, m[1], key, m[3])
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
	pushSearch(page, sec, label, nil, kw)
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
	pushSearch(page, sec, label, key, kw or "")
	return y - INFO_H
end

local function beginCard(pg, y, title)
	local card = CreateFrame("Frame", nil, pg)
	card:SetPoint("TOPLEFT", pg, "TOPLEFT", 0, y)
	card:SetSize(CARD_W, CARD_HEAD_H)
	local bg = card:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(card)
	bg:SetTexture(1, 1, 1, 0.045)
	local bar = card:CreateTexture(nil, "ARTWORK")
	bar:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -8)
	bar:SetSize(3, 14)
	bar:SetTexture(cv(C.accent))
	local t = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	setSmall(t, 13)
	t:SetPoint("LEFT", card, "TOPLEFT", 20, -8)
	t:SetText(title)
	t:SetTextColor(cv(C.textAccent))
	local line = card:CreateTexture(nil, "BORDER")
	line:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -CARD_HEAD_H + 2)
	line:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -CARD_HEAD_H + 2)
	line:SetHeight(1)
	line:SetTexture(1, 1, 1, 0.08)
	return card, -CARD_HEAD_H
end

local function endCard(card, cy, y)
	local h = -cy + 8
	card:SetHeight(h)
	return y - h - CARD_GAP
end

-- ============================================================
-- §6 语音页/下拉
-- ============================================================
local voiceLabel, voiceStatus, previewBtn, previewAllBtn, stopBtn, voiceBtn

local function currentVoice()
	return gdb().ttsVoice
end

local function voiceUsable(vk)
	local v = voiceMod()
	if not v then return false end
	if not v.voicePrefix[vk] then return false end
	return v.isInstalled and v.isInstalled(vk) or false
end

local function voiceTitle(vk)
	local v = voiceMod()
	if not v then return tostring(vk) end
	local label = v.voiceLabel[vk] or tostring(vk)
	if not (v.isInstalled and v.isInstalled(vk)) then return label .. "（未安装）" end
	return label
end

local function refreshVoiceRow()
	if not voiceBtn then return end
	local vk = currentVoice()
	voiceBtn.text:SetText("音色: " .. voiceTitle(vk))
	local ok = voiceUsable(vk)
	if previewBtn then previewBtn:SetAlpha(ok and 1 or 0.45) end
	if voiceStatus then
		local v = voiceMod()
		if not (v and v.available and v.available()) then
			voiceStatus:SetText("音频索引不可用（Data/VoiceIndex.lua 未加载）：朗读/试听不会生效")
			voiceStatus:SetTextColor(cv(C.warm))
		elseif not ok then
			voiceStatus:SetText("当前音色未安装：只有元数据，试听已禁用（请安装对应可选音色包）")
			voiceStatus:SetTextColor(cv(C.warm))
		else
			voiceStatus:SetText("已安装音色 " .. #(v.installedOrder or {}) .. " 个；未安装音色位 "
				.. #v.uninstalled() .. " 个（下拉可见，不可选）")
			voiceStatus:SetTextColor(cv(C.textMid))
		end
	end
	if voiceLabel then voiceLabel:SetText("示例文本: 「" .. tostring((voiceMod() and voiceMod().sample and voiceMod().sample()) or "-") .. "」") end
end

local function buildVoiceMenu()
	if voiceMenu then return voiceMenu end
	voiceMenu = CreateFrame("Frame", nil, root)
	voiceMenu:SetFrameStrata("DIALOG")
	voiceMenu:SetSize(340, 200)
	voiceMenu:EnableMouse(true)
	panelBg(voiceMenu)
	voiceMenu:Hide()
	voiceMenu.rows = {}
	return voiceMenu
end

local function closeVoiceMenu()
	if voiceMenu then voiceMenu:Hide() end
end

local function rebuildVoiceMenu()
	local v = voiceMod()
	local menu = buildVoiceMenu()
	for _, r in ipairs(menu.rows) do r:Hide() end
	menu.rows = {}
	if not v then return end
	local y = -6
	local function line(text, h, color, disabled, onClick, tip)
		local b = CreateFrame("Button", nil, menu)
		b:SetPoint("TOPLEFT", menu, "TOPLEFT", 6, y)
		b:SetSize(328, h)
		local t = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		setSmall(t, 11)
		t:SetAllPoints(b)
		t:SetJustifyH("LEFT")
		t:SetText(text)
		t:SetTextColor(color)
		if disabled then b:SetAlpha(0.45) end
		if onClick then b:SetScript("OnClick", onClick) end
		if tip then makeTip(b, tip) end
		menu.rows[#menu.rows + 1] = b
		y = y - h
		return b, t
	end
	line("音色（按阵营/性别/风格分组）", 18, cv(C.textAccent))
	for _, gk in ipairs(v.groupOrder or {}) do
		local items = {}
		for _, vk in ipairs(v.voiceOrder or {}) do
			if v.voiceGroup[vk] == gk then items[#items + 1] = vk end
		end
		line("· " .. tostring(v.groupLabel[gk] or gk), 16, cv(C.textMid))
		if #items == 0 then
			line("    本包未提供（可选包）", 22, cv(C.textMid), true)
		end
		for _, vk in ipairs(items) do
			local inst = v.isInstalled and v.isInstalled(vk)
			local mark = (vk == currentVoice()) and "● " or "○ "
			local tag = (inst and "已安装" or "未安装")
			local gl = v.groupLabel[v.voiceGroup[vk]] or v.voiceGroup[vk] or "-"
			local text = string.format("%s%s  [%s·%s] %s", mark, tostring(v.voiceLabel[vk] or vk),
				tostring(gl), tostring(v.voiceStyle[vk] or "-"), tag)
			line(text, 22, inst and cv(C.textHi) or cv(C.textMid), not inst, function()
				if not inst then
					print("花咕朵[朗读] 音色位「" .. tostring(v.voiceLabel[vk] or vk)
						.. "」未安装：本包只有元数据，请安装对应可选音色包；不会自动换用其它音色")
					return
				end
				S6.set("ttsVoice", vk)
				closeVoiceMenu()
				refreshVoiceRow()
			end, inst and "点击切换音色" or "未安装：音频在可选音色包，本包不伪造音频")
		end
	end
	menu:SetHeight(-y + 6)
end

function S6.voiceMenuOpen()
	return voiceMenu ~= nil and voiceMenu:IsShown()
end

--[语音下拉开关(冒烟直接驱动; 按钮 OnClick 走同一入口)]
function S6.toggleVoiceMenu()
	if S6.voiceMenuOpen() then closeVoiceMenu() return false end
	if not voiceBtn then return false end
	rebuildVoiceMenu()
	if not voiceMenu then return false end
	voiceMenu:ClearAllPoints()
	voiceMenu:SetPoint("TOPLEFT", voiceBtn, "BOTTOMLEFT", 0, -2)
	voiceMenu:Show()
	return true
end

local function buildVoicePage(pg)
	local y = 0
	local card, cy = beginCard(pg, y, "朗读开关")
	cy = addBool(4, card, cy, "ttsEnabled", "朗读开关")
	y = endCard(card, cy, y)
	card, cy = beginCard(pg, y, "音色（主包 6 个音色位）")
	-- 音色行：下拉
	local row, info = baseRow(card, cy, "ttsVoice", META.ttsVoice[1], META.ttsVoice[2], META.ttsVoice[3], 4)
	voiceBtn = makeButton(row, "音色: --", 250, 20)
	voiceBtn:SetPoint("RIGHT", row, "RIGHT", -6, 0)
	voiceBtn:SetScript("OnClick", function() S6.toggleVoiceMenu() end)
	info.refresh = function()
		refreshVoiceRow()
		local st = voiceUsable(currentVoice()) and "on" or "na"
		info.badge:SetText(BADGE_TXT[st])
		info.badge:SetTextColor(badgeColor(st))
	end
	ROWS.ttsVoice = info
	pushSearch(4, "音色", META.ttsVoice[1], "ttsVoice", META.ttsVoice[3])
	cy = cy - ROW_H
	-- 试听 / 试听全部 / 停止
	local btnRow, binfo = baseRow(card, cy, nil, "试听与停止", "试听 ≤2.5 秒；面板关闭立即停止；战斗中只出声不弹 UI", "shiting stop preview st", 4)
	previewBtn = makeButton(btnRow, "试听", 76, 20)
	previewBtn:SetPoint("RIGHT", btnRow, "RIGHT", -6, 0)
	previewAllBtn = makeButton(btnRow, "试听全部", 86, 20)
	previewAllBtn:SetPoint("RIGHT", previewBtn, "LEFT", -6, 0)
	stopBtn = makeButton(btnRow, "停止", 66, 20)
	stopBtn:SetPoint("RIGHT", previewAllBtn, "LEFT", -6, 0)
	previewBtn:SetScript("OnClick", function() S6.previewCurrent() end)
	previewAllBtn:SetScript("OnClick", function()
		local v = voiceMod()
		if not v or not v.previewAll then return end
		local n, why = v.previewAll()
		if n == 0 then print("花咕朵[朗读] " .. tostring(why)) else print("花咕朵[朗读] 试听全部: " .. tostring(n) .. " 个已安装音色（每个 1.2s）") end
	end)
	stopBtn:SetScript("OnClick", function()
		local v = voiceMod()
		if v and v.stopAll then v.stopAll() end
		print("花咕朵[朗读] 已停止试听与朗读队列")
	end)
	cy = cy - ROW_H
	cy = addEnum(4, card, cy, "ttsVolume", "音量与范围")
	cy = addEnum(4, card, cy, "ttsScope", "音量与范围")
	-- 状态/示例
	local stRow, sinfo = baseRow(card, cy, nil, "安装状态", nil, "zhuangtai install zt", 4)
	voiceStatus = stRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(voiceStatus, 11)
	voiceStatus:SetPoint("LEFT", stRow, "LEFT", 100, 0)
	voiceStatus:SetWidth(CARD_W - 130)
	voiceStatus:SetJustifyH("LEFT")
	voiceStatus:SetText("--")
	cy = cy - ROW_H
	voiceLabel = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(voiceLabel, 11)
	voiceLabel:SetPoint("TOPLEFT", card, "TOPLEFT", 48, cy + 4)
	voiceLabel:SetTextColor(cv(C.textMid))
	voiceLabel:SetText("示例文本: --")
	cy = cy - 24
	pushSearch(4, "安装状态", "已安装/未安装音色", nil, "anzhuang yianzhuang install")
	y = endCard(card, cy, y)
	card, cy = beginCard(pg, y, "说明")
	local note = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(note, 11)
	note:SetPoint("TOPLEFT", card, "TOPLEFT", 14, cy + 4)
	note:SetWidth(CARD_W - 28)
	note:SetJustifyH("LEFT")
	note:SetWordWrap(true)
	note:SetText("音频是构建期用 espeak-ng→ffmpeg 合成的技能名口播，随包分发；客户端不能运行期合成。"
		.. "未安装音色位只提供元数据（下拉可见、试听禁用），不会静默换用其它音色。"
		.. "音色命名是风格原型，不使用/克隆任何暴雪 NPC 或演员声音。")
	note:SetTextColor(cv(C.textMid))
	cy = cy - 54
	y = endCard(card, cy, y)
	pg:SetHeight(-y + 4)
end

-- ============================================================
-- §7 六页内容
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

ACTIONS.apl = { label = "APL 方案", page = 2, run = function() legacyDialog("openAPLPicker", 2) end }
ACTIONS.spell = { label = "自定义技能", page = 2, run = function() legacyDialog("openSpellList", 3) end }
ACTIONS.aplImport = { label = "导入 APL", page = 2, run = function() legacyDialog("openAPLImport", 2) end }
ACTIONS.import = { label = "导入设置", page = 2, run = importDialog }
ACTIONS.export = { label = "导出设置", page = 2, run = exportDialog }
ACTIONS.preview = { label = "试听语音", page = 4, run = function() S6.previewCurrent() end }
ACTIONS.resetPage = { label = "分区重置", page = 6, run = function() S6.resetChooser() end }
ACTIONS.reload = { label = "重载界面", page = 6, run = function()
	S6.showDialog("重载界面", "将重新加载全部插件界面（战斗中也安全，但会掉未保存的界面状态）。", {
		ok = "重载", onOK = function() ReloadUI() end,
	})
end }
ACTIONS.classic = { label = "经典设置", page = 6, run = function() openLegacy(1) end }
ACTIONS.keybind = { label = "按键绑定（经典）", page = 2, run = function() openLegacy(1) end }
ACTIONS.classicHeal = { label = "治疗辅助（经典）", page = 5, run = function() openLegacy(4) end }
ACTIONS.diag = { label = "诊断输出", page = 6, run = function() runSlash("diag") end }
ACTIONS.hudstats = { label = "HUD 统计", page = 6, run = function() runSlash("hudstats") end }
ACTIONS.burst = { label = "爆发策略（经典）", page = 2, run = function() openLegacy(3) end }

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
		if page and page >= 1 and page <= 6 and m then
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
	for i = 1, 6 do addStaticPage(i) end
end
buildSearchIndex()

local function buildPage2(pg)
	local y = 0
	local card, cy = beginCard(pg, y, "基础")
	cy = addBool(2, card, cy, "enabled", "基础")
	cy = addBool(2, card, cy, "lockPos", "基础")
	cy = addInfo(2, card, cy, "当前专精", specName, "基础", "zhuangtai spec zj")
	cy = addAction(2, card, cy, "keybind", "基础", "按键绑定（经典面板）", "键位捕捉在经典面板里完成，两个面板共用同一份 db.keybind", "anjian keybind aj", 150)
	y = endCard(card, cy, y)
	card, cy = beginCard(pg, y, "APL 方案")
	cy = addInfo(2, card, cy, "当前方案", aplName, "APL", "apl fangan")
	cy = addAction(2, card, cy, "apl", "APL", "选择 APL 方案", "内置 1 套 + 导入 N 套；与推荐链路共用同一份已验证数据", "xuanze apl xz", 150)
	cy = addAction(2, card, cy, "aplImport", "APL", "导入外部 APL", "粘贴 return apl 表格式文本；同 id 重复导入=替换", "daoru apl dr", 150)
	cy = addAction(2, card, cy, "spell", "APL", "自定义技能列表", "查看/管理当前专精参与推荐的技能", "zidingyi jineng zdyn", 150)
	y = endCard(card, cy, y)
	card, cy = beginCard(pg, y, "推荐与爆发")
	cy = addEnum(2, card, cy, "targetMode", "推荐与爆发")
	cy = addBool(2, card, cy, "autoRacial", "推荐与爆发")
	cy = addBool(2, card, cy, "autoTrinket", "推荐与爆发")
	cy = addBool(2, card, cy, "autoPotion", "推荐与爆发")
	cy = addBool(2, card, cy, "disableAOE", "推荐与爆发")
	cy = addAction(2, card, cy, "burst", "推荐与爆发", "爆发策略（经典面板）", "等待条件/错峰/急速保护/逐技能开关仍在经典面板输出页", "baofa celue bfcl", 170)
	y = endCard(card, cy, y)
	card, cy = beginCard(pg, y, "设置串")
	cy = addAction(2, card, cy, "import", "设置串", "导入设置", "从 /hgd export 的设置串恢复显示/交互设置", "daoru shezhi drsz", 130)
	cy = addAction(2, card, cy, "export", "设置串", "导出设置", "生成可跨角色复用的设置串", "daochu shezhi dcsz", 130)
	y = endCard(card, cy, y)
	pg:SetHeight(-y + 4)
end

local function hudAlphaFmt(v) return math.floor(v * 100 + 0.5) .. "%" end
local function scaleFmt(v) return math.floor(v * 100 + 0.5) .. "%" end

local function buildPage3(pg)
	local y = 0
	local card, cy = beginCard(pg, y, "显示开关")
	cy = addBool(3, card, cy, "showIcon", "显示开关")
	cy = addBool(3, card, cy, "hideHud", "显示开关")
	cy = addBool(3, card, cy, "hudFade", "显示开关")
	cy = addBool(3, card, cy, "hideInCombat", "显示开关")
	cy = addBool(3, card, cy, "showCD", "显示开关")
	cy = addBool(3, card, cy, "dimCooldown", "显示开关")
	y = endCard(card, cy, y)
	card, cy = beginCard(pg, y, "尺寸、位置与透明度")
	cy = addSlider(3, card, cy, "scale", "尺寸", 0.5, 3.0, 0.1, scaleFmt)
	cy = addSlider(3, card, cy, "hudSideScale", "尺寸", 0.5, 1.0, 0.05, scaleFmt)
	cy = addSlider(3, card, cy, "hudAlpha", "尺寸", 0.3, 1.0, 0.05, hudAlphaFmt)
	cy = addEnum(3, card, cy, "hudCorner", "尺寸")
	cy = addActionButton(3, card, cy, "信息带位置", "把信息带移回屏幕中央（x/y 复位到默认偏移）", function()
		gdb().x, gdb().y = -200, 100
		local p = UI.panel or _G.HuaGuDuoPanel
		if p then
			p:ClearAllPoints()
			p:SetPoint("CENTER", UIParent, "CENTER", gdb().x, gdb().y)
		end
		S6.refresh()
		print("花咕朵: 信息带位置已复位到屏幕中央")
	end, 130)
	cy = addBool(3, card, cy, "lockPos", "尺寸")
	y = endCard(card, cy, y)
	card, cy = beginCard(pg, y, "信息密度与场景")
	cy = addEnum(3, card, cy, "hudDensity", "密度")
	cy = addBool(3, card, cy, "hudAutoAdapt", "密度")
	cy = addBool(3, card, cy, "hideAutoAttack", "密度")
	cy = addInfo(3, card, cy, "槽位", function() return "3 槽（中心 + 两侧，固定布局）" end, "密度", "caowei slots")
	cy = addInfo(3, card, cy, "低血提示", function() return "常开（P0 由 HUD 调度层保证，不可关闭）" end, "密度", "dixue lowhp")
	cy = addInfo(3, card, cy, "GCD 圈", function() return gdb().showCD ~= false and "跟随『GCD 圈』开关" or "已关闭" end, "密度", "gcd")
	y = endCard(card, cy, y)
	pg:SetHeight(-y + 4)
end

local function buildPage5(pg)
	local y = 0
	local healer = isHealer()
	local card, cy = beginCard(pg, y, "驱散（默认关闭）")
	if not healer then
		local note = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		setSmall(note, 11)
		note:SetPoint("TOPLEFT", card, "TOPLEFT", 14, cy + 4)
		note:SetWidth(CARD_W - 28)
		note:SetJustifyH("LEFT")
		note:SetText("当前专精（" .. tostring(specName()) .. "）不是治疗专精：一键驱散不会插入任何动作。以下设置仍可查看，"
			.. "切到治疗专精后自动生效（无需重载）。")
		note:SetTextColor(cv(C.warm))
		cy = cy - 34
	end
	cy = addBool(5, card, cy, "dispelEnabled", "驱散")
	cy = addInfo(5, card, cy, "目标模式", function() return "治疗=坦克/治疗优先；非治疗=自己>目标>焦点>队员（固定策略）" end, "驱散", "mubiao target")
	cy = addInfo(5, card, cy, "优先级", function() return "坦克 > 治疗/自己 > 目标 > 焦点 > 其他队员（同档按队伍顺序，GUID 去重）" end, "驱散", "youxianji priority")
	cy = addInfo(5, card, cy, "战斗中行为", function() return "战斗中切换开关：脱战后由 Dispel.Sync 生效；驱散动作本身不打破推荐节流" end, "驱散", "zhandou combat")
	cy = addInfo(5, card, cy, "本端驱散法术", function()
		local d = HuaGuDuo.Dispel
		if not (d and d.SpellList) then return "-" end
		local list = d.SpellList()
		local names = {}
		for i, s in ipairs(list) do names[i] = tostring(s.name) end
		if #names == 0 then return "本专精无可用驱散法术" end
		return table.concat(names, " / ")
	end, "驱散", "fashu spell")
	y = endCard(card, cy, y)
	card, cy = beginCard(pg, y, "治疗阈值（即时回灌 APL）")
	if healer then
		cy = addSlider(5, card, cy, "healThreshold_flash", "阈值", 0, 100, 1, function(v) return math.floor(v) .. "%" end)
		cy = addSlider(5, card, cy, "healThreshold_tank", "阈值", 0, 100000, 1000, function(v) return tostring(math.floor(v)) end)
		local key = specKey()
		if key == "PRIEST:DISCIPLINE" then
			cy = addSlider(5, card, cy, "healThreshold_penance", "阈值", 0, 100, 1, function(v) return math.floor(v) .. "%" end)
			cy = addSlider(5, card, cy, "healThreshold_shield", "阈值", 0, 100, 1, function(v) return math.floor(v) .. "%" end)
		end
		if key == "PRIEST:DISCIPLINE" or key == "PRIEST:HOLY" then
			cy = addSlider(5, card, cy, "healThreshold_pom", "阈值", 0, 100, 1, function(v) return math.floor(v) .. "%" end)
		end
		cy = addAction(5, card, cy, "classicHeal", "阈值", "更多治疗辅助开关（经典面板）", "逐技能自动减伤/回蓝/预铺等开关仍在经典面板治疗页", "zhiliao fuzhu zlfz", 190)
	else
		local note = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		setSmall(note, 11)
		note:SetPoint("TOPLEFT", card, "TOPLEFT", 14, cy + 4)
		note:SetWidth(CARD_W - 28)
		note:SetText("非治疗专精不显示治疗阈值滑块（这些键只被 5 个治疗 APL 消费）。")
		note:SetTextColor(cv(C.textMid))
		cy = cy - 26
	end
	y = endCard(card, cy, y)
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

local function buildPage6(pg)
	local y = 0
	local card, cy = beginCard(pg, y, "性能")
	cy = addEnum(6, card, cy, "perfTier", "性能")
	cy = addInfo(6, card, cy, "推荐求值节流", function()
		local t = tonumber(gdb().throttleInterval) or 0
		return string.format("%.0f ms（0=每帧）", t * 1000)
	end, "性能", "jieliu throttle")
	cy = addBool(6, card, cy, "useDirectDispatch", "性能")
	y = endCard(card, cy, y)
	card, cy = beginCard(pg, y, "诊断")
	cy = addBool(6, card, cy, "debugPower", "诊断")
	cy = addBool(6, card, cy, "debugMT", "诊断")
	cy = addAction(6, card, cy, "diag", "诊断", "专精诊断输出到聊天框", "与 /hgd diag 同一条命令，只读", "zhenduan diag zd", 130)
	cy = addAction(6, card, cy, "hudstats", "诊断", "HUD 调度统计", "密度/场景/刷新/活跃模块/Frame/错误（/hgd hudstats）", "hud tongji", 130)
	cy = addInfo(6, card, cy, "迁移状态", cfgVersionText, "诊断", "qianyi migrate")
	cy = addInfo(6, card, cy, "版本", versionText, "诊断", "banben version")
	y = endCard(card, cy, y)
	card, cy = beginCard(pg, y, "恢复与兼容")
	cy = addInfo(6, card, cy, "恢复范围", function()
		return string.format("新面板：全部可见设置 %d 键 + 置顶；经典面板：%d 键（口径不同）",
			#newResetKeys(), classicResetCount())
	end, "恢复", "huifufanwei scope reset")
	cy = addActionButton(6, card, cy, "重置本页", "只重置『高级与诊断』这一页的注册表键，不动其它页", function()
		S6.resetPage(6)
	end, 130)
	cy = addActionButton(6, card, cy, "恢复全部默认",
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
	cy = addAction(6, card, cy, "classic", "恢复与兼容", "经典设置入口（旧面板保留一版）", "旧四页签面板：APL 选择/爆发策略/治疗逐技能开关/键位捕捉都在那里", "jingdian classic jd", 150)
	y = endCard(card, cy, y)
	card, cy = beginCard(pg, y, "关于")
	local about = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	setSmall(about, 11)
	about:SetPoint("TOPLEFT", card, "TOPLEFT", 14, cy + 4)
	about:SetWidth(CARD_W - 28)
	about:SetJustifyH("LEFT")
	about:SetWordWrap(true)
	about:SetText("花咕朵输出助手 " .. versionText() .. " · 只推荐、不代打。\n"
		.. "语音为构建期合成的技能名口播；音色命名是风格原型，不使用/克隆暴雪 NPC 或演员声音。")
	about:SetTextColor(cv(C.textMid))
	cy = cy - 44
	y = endCard(card, cy, y)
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
	local card, cy = beginCard(pg, y, "置顶项（默认 10 个高频项）")
	local p = pins()
	if #p == 0 then
		local empty = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		setSmall(empty, 11)
		empty:SetPoint("TOPLEFT", card, "TOPLEFT", 14, cy + 2)
		empty:SetWidth(CARD_W - 28)
		empty:SetWordWrap(true)
		empty:SetText("还没有置顶项。点『添加置顶』从全部设置里挑，或点『恢复默认置顶』找回 10 个默认高频项。")
		empty:SetTextColor(cv(C.textMid))
		cy = cy - 30
	end
	for i, entry in ipairs(p) do
		if (entry.kind == "key" and KM[entry.id]) or (entry.kind == "action" and ACTIONS[entry.id]) then
			cy = buildPinRow(card, cy, entry, i)
		end
	end
	cy = cy - 4
	local mgr = makeButton(card, editMode and "完成管理" or "管理置顶（上移/下移/移除）", 210, 22)
	mgr:SetPoint("TOPLEFT", card, "TOPLEFT", 12, cy)
	mgr:SetScript("OnClick", function()
		editMode = not editMode
		S6.rebuild(1)
	end)
	local add = makeButton(card, "添加置顶", 90, 22)
	add:SetPoint("LEFT", mgr, "RIGHT", 8, 0)
	add:SetScript("OnClick", function() S6.openCatalog() end)
	local dft = makeButton(card, "恢复默认置顶", 110, 22)
	dft:SetPoint("LEFT", add, "RIGHT", 8, 0)
	dft:SetScript("OnClick", function()
		gdb().ui = gdb().ui or {}
		gdb().ui.pinned = nil
		pins()
		S6.rebuild(1)
	end)
	cy = cy - 32
	y = endCard(card, cy, y)
	card, cy = beginCard(pg, y, "当前状态")
	cy = addInfo(1, card, cy, "专精", specName, "状态", "zhuangtai spec zt")
	cy = addInfo(1, card, cy, "APL 方案", aplName, "状态", "apl")
	cy = addInfo(1, card, cy, "插件启用", function() return gdb().enabled ~= false and "开" or "关" end, "状态", "qiyong enable")
	cy = addInfo(1, card, cy, "朗读", function()
		if gdb().ttsEnabled ~= true then return "关" end
		local v = voiceMod()
		return "开 · " .. tostring(voiceTitle(currentVoice())) .. (v and v.isInstalled and v.isInstalled(currentVoice()) and "" or " · 试听禁用")
	end, "状态", "langdu tts")
	cy = addInfo(1, card, cy, "一键驱散", function()
		local on = gdb().dispelEnabled == true
		if not isHealer() then return (on and "开" or "关") .. "（非治疗专精不生效）" end
		return on and "开" or "关"
	end, "状态", "qusan dispel")
	y = endCard(card, cy, y)
	pg:SetHeight(-y + 4)
end

-- ============================================================
-- §8 页面/导航/搜索
-- ============================================================
local pageBuilders = {
	buildPage1, buildPage2, buildPage3, buildVoicePage, buildPage5, buildPage6,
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
			b.bg:SetTexture(cv(C.accent, 0.22))
			b.bar:Show()
			b.text:SetTextColor(cv(C.textAccent))
		else
			b.bg:SetTexture(1, 1, 1, 0.045)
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
	if n < 1 or n > 6 then n = 1 end
	--[F7: 下拉锚在音色按钮上, 切页后按钮被隐藏/换页, 必须强制收起, 否则悬空]
	closeVoiceMenu()
	--[F6: 切页销毁旧页控件(只保留目标页), 不在 scroll 下堆积隐藏帧;
	-- 目标页已存在则复用, 未访问过的页按静态索引+行构建]
	for i = 1, 6 do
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
				S6.jump(e.page, e.key)
			end
		end)
		resultsBox.rows[#resultsBox.rows + 1] = b
		y = y - 22
	end
	resultsBox:SetHeight(-y + 4)
	resultsBox:Show()
end

function S6.jump(page, key)
	if not root then S6.open(page) else switchPage(page or 1) end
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
-- §9 置顶 API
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
-- §10 重置（分区/全量）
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
-- §11 对话框（二次确认 / 导入导出 / 分区选择）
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
		ebg:SetTexture(1, 1, 1, 0.08)
		dlg.ok = makeButton(dlg, "确定", 110, 24)
		dlg.ok:SetPoint("BOTTOMRIGHT", dlg, "BOTTOMRIGHT", -16, 14)
		dlg.cancel = makeButton(dlg, "取消", 90, 24)
		dlg.cancel:SetPoint("RIGHT", dlg.ok, "LEFT", -8, 0)
		dlg.cancel:SetScript("OnClick", function() dlg:Hide() end)
		dlg.ok:SetScript("OnClick", function()
			local txt = dlg.edit:GetText()
			dlg:Hide()
			if dlg._onOK then pcall(dlg._onOK, txt) end
		end)
	end
	dlg.title:SetText(title or "")
	dlg.msg:SetText(msg or "")
	dlg._onOK = opts.onOK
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

-- 分区重置选择器：六个页各一个按钮（只重置该页键集）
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
-- §12 试听
-- ============================================================
function S6.previewCurrent()
	local v = voiceMod()
	if not v then return false, "语音模块未加载" end
	local ok, info = v.preview()
	if not ok then print("花咕朵[朗读] 试听未播放: " .. tostring(info)) end
	refreshVoiceRow()
	return ok, info
end

-- ============================================================
-- §13 刷新与重建
-- ============================================================
local function refreshList(list)
	for _, info in ipairs(list) do
		if info.refresh then pcall(info.refresh) end
	end
end

function S6.refresh()
	for _, list in pairs(ROWS) do refreshList(list) end
	refreshList(INFO)
	refreshList(PIN_ROWS)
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
	addStaticPage(page)
end

function S6.rebuild(page)
	if not root then return end
	page = page or curPage
	--[重建会换掉旧控件: 语音下拉锚在音色按钮上, 先收起, 避免浮在已销毁的锚点旁]
	closeVoiceMenu()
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
	if key == "ttsVoice" then
		local vm = voiceMod()
		if vm and vm.isInstalled and not vm.isInstalled(nv) then
			print("花咕朵[朗读] 音色位未安装，拒绝切换: " .. tostring(nv))
			return false
		end
	end
	d[key] = nv
	local fx = EFFECT[key]
	if fx then pcall(fx, nv) end
	S6.refresh()
	return true
end

-- ============================================================
-- §14 根面板
-- ============================================================
local function buildTipFrame()
	tipFrame = CreateFrame("Frame", nil, UIParent)
	tipFrame:SetFrameStrata("TOOLTIP")
	tipFrame:SetSize(320, 34)
	tipFrame:EnableMouse(false)
	local bg = tipFrame:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(tipFrame)
	bg:SetTexture(cv(C.popBg or C.inset, 0.96))
	local bd = tipFrame:CreateTexture(nil, "BORDER")
	bd:SetPoint("TOPLEFT", tipFrame, "TOPLEFT", -1, 1)
	bd:SetPoint("BOTTOMRIGHT", tipFrame, "BOTTOMRIGHT", 1, -1)
	bd:SetTexture(cv(C.accent, 0.4))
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
	header:SetTexture(1, 1, 1, 0.05)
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
	sBg:SetTexture(1, 1, 1, 0.08)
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
				S6.jump(e.page, e.key)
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
		bg:SetTexture(1, 1, 1, 0.045)
		local bar = b:CreateTexture(nil, "ARTWORK")
		bar:SetPoint("LEFT", b, "LEFT", 0, 0)
		bar:SetSize(3, 22)
		bar:SetTexture(cv(C.ready))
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
	st:SetTexture(1, 1, 1, 0.06)
	local thumb = sbar:CreateTexture(nil, "OVERLAY")
	thumb:SetSize(8, 24)
	thumb:SetTexture(cv(C.accent, 0.8))
	sbar:SetThumbTexture(thumb)
	--[F3: 之前只登记 pageBars[1], 2~6 页 applyScroll 找不到滚动条 → 范围恒为 0,
	-- 拖到底也到不了底部; 六页共用同一根 sbar, 每页切换时只换范围]
	for i = 1, 6 do pageBars[i] = sbar end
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
			if S6.voiceMenuOpen() then closeVoiceMenu() return end
			if resultsBox and resultsBox:IsShown() then resultsBox:Hide() return end
			S6.close()
		elseif key == "DOWN" then
			navKey(1)
		elseif key == "UP" then
			navKey(-1)
		elseif key == "HOME" then
			switchPage(1)
		elseif key == "END" then
			switchPage(6)
		end
	end)
	root:HookScript("OnHide", function()
		closeVoiceMenu()
		if resultsBox then resultsBox:Hide() end
		local v = voiceMod()
		if v and v.stopPreview then v.stopPreview() end
		if v and v.stopPreviewAll then v.stopPreviewAll() end
	end)
	root:HookScript("OnShow", function()
		applyFit()
		S6.refresh()
		refreshVoiceRow()
	end)
	-- 自适应：4K/低分辨率都不溢出（每次打开重算，UI 缩放改过也能跟上）
	applyFit()
	root:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
end

-- 语音下拉的锚点依赖字体按钮；页面重建后按钮换新，菜单要在打开时重挂
local function syncVoiceMenuOwner()
	if voiceMenu and voiceMenu:IsShown() and voiceBtn then
		voiceMenu:ClearAllPoints()
		voiceMenu:SetPoint("TOPLEFT", voiceBtn, "BOTTOMLEFT", 0, -2)
	end
end
S6.syncVoiceMenuOwner = syncVoiceMenuOwner

function S6.open(page)
	if not root then buildRoot() end
	applyFit()
	root:Show()
	switchPage(tonumber(page) or curPage)
	syncVoiceMenuOwner()
end

function S6.close()
	--[F7: 关闭面板强制收起下拉; 不能只依赖 OnHide 钩子(钩子在不同客户端/测试桩上时机不一)]
	closeVoiceMenu()
	if resultsBox then resultsBox:Hide() end
	if root then root:Hide() end
	local v = voiceMod()
	if v and v.stopPreview then v.stopPreview() end
	if v and v.stopPreviewAll then v.stopPreviewAll() end
end

function S6.toggle()
	if root and root:IsShown() then S6.close() else S6.open() end
end

function S6.state()
	local counts = {}
	for i = 1, 6 do counts[i] = 0 end
	for _, e in ipairs(SEARCH) do counts[e.page] = (counts[e.page] or 0) + 1 end
	local seenId, dup = {}, 0
	for _, e in ipairs(SEARCH) do
		local id = searchId(e.page, e.label, e.key)
		if seenId[id] then dup = dup + 1 else seenId[id] = true end
	end
	local rowCount = 0
	for _, list in pairs(ROWS) do rowCount = rowCount + #list end
	rowCount = rowCount + #INFO
	return {
		shown = root ~= nil and root:IsShown(),
		page = curPage,
		pages = 6,
		built = { pageFrames[1] ~= nil, pageFrames[2] ~= nil, pageFrames[3] ~= nil,
			pageFrames[4] ~= nil, pageFrames[5] ~= nil, pageFrames[6] ~= nil },
		rows = rowCount,
		pins = #pins(),
		editMode = editMode,
		highlight = highlightKey,
		voiceMenu = S6.voiceMenuOpen(),
		searchCounts = counts,
		searchTotal = #SEARCH,
		searchDup = dup,
		results = #lastResults,
		lastResetPage = lastResetPage,
		destroyed = destroyed,
		legacyMap = LEGACY_TO_NEW,
		classicEntry = true,
	}
end

-- ============================================================
-- §15 覆盖旧入口：showPage 1..4 → 新页（5/6 直通）
-- ============================================================
function UI.showPage(i)
	i = tonumber(i)
	if i and i >= 5 and i <= 6 then return S6.open(i) end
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
