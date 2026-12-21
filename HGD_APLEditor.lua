--[2026-10-21 T3改版: 图形化APL编辑器(极简版)——用户只需"选场景 + 选技能";
-- 阈值/资源类型/AOE口径/可用性判定等通用数据全部由插件内部实现, 不暴露给用户.
-- 设计约束:
-- 1) 默认零规则 → 不介入推荐, 内置APL行为与当前版本完全一致(用户强约束: 输出须与WA一致)
-- 2) 规则按列表顺序求值, 首个"场景成立 且 技能在ActionList中 且 canUse通过"的规则覆盖内置结果
-- 3) 只影响推荐载荷, 不改APL_*.lua, 不改施法链路; 规则不命中自动回落内置APL
-- 4) 面板惰性创建, 普通Frame非protected, 战斗中打开/编辑均安全]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APLEditor then return HuaGuDuo.APLEditor end

local APLEditor = {}
HuaGuDuo.APLEditor = APLEditor

--[2026-10-30 换肤同步: 本文件先于UI.lua加载, 但编辑器窗口惰性创建(ensureFrame时UI.C已就绪),
-- 颜色统一从HuaGuDuo.UI.C读取并登记到skinWidgets, 随皮肤切换即时重绘]
local function skc(key, a)
local U = HuaGuDuo.UI
local c = U and U.C and U.C[key]
if c then return c[1], c[2], c[3], a or c[4] end
return 1, 1, 1, a or 1
end
local function skinAdd(fn)
local U = HuaGuDuo.UI
if U and U.skinAdd then U.skinAdd(fn) else fn() end
end
--[2026-10-30 关闭钮统一走 UI.makeCloseButton: 本客户端 UIPanelCloseButton 模板点击无效,
-- 且技能选择弹窗原本没有任何关闭入口; 统一自绘 × 并显式 Hide]
local function addClose(parent, onClick)
local U = HuaGuDuo.UI
if U and U.makeCloseButton then return U.makeCloseButton(parent, onClick) end
local b = CreateFrame("Button", nil, parent)
b:SetSize(24, 24)
b:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -4, -4)
local t = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
t:SetPoint("CENTER"); t:SetText("×")
b:SetScript("OnClick", onClick or function() parent:Hide() end)
return b
end

--[场景=唯一的用户可编辑维度; 每个场景的判定条件在sceneOK内部固定实现, 用户看不到也用不到运算符]
local SCENES = {
{ k = "always", n = "始终优先" },
{ k = "execute", n = "目标≤35%" },
{ k = "aoe", n = "目标≥3" },
{ k = "overflow", n = "资源≥90%" },
}
local SCENE_NAME = {}
for i = 1, #SCENES do SCENE_NAME[SCENES[i].k] = SCENES[i].n end

local MAX_RULES = 12
--[内部阈值: 斩杀35%(法系/盗贼通用口径), AOE 3目标, 资源90%. 用户无需也不应调整]
local EXECUTE_HP = 35
local AOE_COUNT = 3
local OVERFLOW_POW = 90

local function getKey()
local apl = HuaGuDuo.APL
return apl and apl.key or nil
end

local function getRules(create)
local d = _G.HuaGuDuoDB
if not d then return nil end
d.customAPL = d.customAPL or (create and {} or d.customAPL)
local key = getKey()
if not key then return nil end
if create then
d.customAPL[key] = d.customAPL[key] or {}
return d.customAPL[key]
end
return d.customAPL and d.customAPL[key]
end

--[场景上下文: 血量/资源/AOE数量统一取一次并缓存0.1s, 避免每帧重复查询;
-- 资源类型由UnitPowerType自动识别(怒气/能量/符文能量/法力), 用户无需选择]
local ctx = { t = 0, thp = 100, pow = 100, tg = 1 }
local function getCtx()
local now = GetTime()
if now - ctx.t < 0.1 then return ctx end
ctx.t = now
local mx = UnitHealthMax("target")
ctx.thp = (mx and mx > 0) and (UnitHealth("target") / mx * 100) or 100
local pt = UnitPowerType and UnitPowerType("player") or 0
local pmax = UnitPowerMax("player", pt)
ctx.pow = (pmax and pmax > 0) and (UnitPower("player", pt) / pmax * 100) or 100
local n = 1
local Engine = HuaGuDuo.Engine
if Engine and Engine.getAOECount then
local ok, res = pcall(Engine.getAOECount, 10)
if ok and res then n = res end
end
ctx.tg = n
return ctx
end

local function sceneOK(scene)
if scene == "execute" then return getCtx().thp <= EXECUTE_HP end
if scene == "aoe" then return getCtx().tg >= AOE_COUNT end
if scene == "overflow" then return getCtx().pow >= OVERFLOW_POW end
if scene == "always" then return true end
return false
end

local function inActionList(apl, id)
local list = apl and apl.ActionList
if not list then return false end
for i = 1, #list do
if tonumber(list[i][1]) == id then return true end
end
return false
end

--[求值入口: 无规则时首行即return nil, 对推荐零影响;
-- 命中后仍要求技能在ActionList且canUse通过, 避免推荐到不可显示/不可用的技能造成显示冻结]
function APLEditor.evaluate(apl)
local d = _G.HuaGuDuoDB
if not d then return nil end
local ca = d.customAPL
if not ca then return nil end
local key = (apl and apl.key) or getKey()
local rules = key and ca[key]
if not rules or #rules == 0 then return nil end
for i = 1, #rules do
local r = rules[i]
local id = tonumber(r.id)
--[旧版条件规则(无scene)直接跳过: 场景阈值已改由插件内部实现, 避免历史存档被当成"始终优先"]
if id and r.scene and r.enabled ~= false and sceneOK(r.scene) then
local Engine = HuaGuDuo.Engine
if inActionList(apl, id) and (not Engine or not Engine.canUse or Engine.canUse(id, apl)) then
return id
end
end
end
return nil
end

function APLEditor.getRules() return getRules(false) end
function APLEditor.getKey() return getKey() end

function APLEditor.addRule(id, scene)
local rules = getRules(true)
if not rules then return false, "无当前专精" end
if #rules >= MAX_RULES then return false, "规则已达上限" .. MAX_RULES end
if not tonumber(id) then return false, "技能ID无效" end
if not SCENE_NAME[scene] then scene = "always" end
rules[#rules + 1] = { id = tonumber(id), scene = scene, enabled = true }
return true
end

function APLEditor.moveRule(idx, delta)
local rules = getRules(true)
if not rules or not rules[idx] then return end
local j = idx + delta
if j < 1 or j > #rules then return end
rules[idx], rules[j] = rules[j], rules[idx]
end

function APLEditor.removeRule(idx)
local rules = getRules(true)
if not rules then return end
table.remove(rules, idx)
end

function APLEditor.clearRules()
local d = _G.HuaGuDuoDB
local key = getKey()
if d and d.customAPL and key then d.customAPL[key] = {} end
end

--[技能候选: 只取当前APL ActionList里能解析出名字的真实法术(正ID),
-- 用户从图标列表点选, 不需要记技能名/ spellID]
local function getSpellChoices()
local apl = HuaGuDuo.APL
local list = apl and apl.ActionList
local out, seen = {}, {}
for i = 1, #(list or {}) do
local row = list[i]
local id = tonumber(row and row[1])
if id and id > 0 and not seen[id] then
local name, _, icon = GetSpellInfo(id)
if name then
seen[id] = true
out[#out + 1] = { id = id, name = name, icon = row[4] or icon }
end
end
end
return out
end

local frame = nil
local listRows = {}
local emptyText = nil
local pick = nil
local pickRows = {}
local pickSource = {}
local pickOffset = 0
local form = { sceneIdx = 1, spellID = nil }

local function makeBtn(parent, w, h, txt, cb)
local b = CreateFrame("Button", nil, parent)
b:SetSize(w, h)
local bg = b:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints(); bg:SetTexture("Interface\\Buttons\\WHITE8X8")
bg:SetVertexColor(skc("btn"))
skinAdd(function() bg:SetVertexColor(skc("btn")) end)
local bd = b:CreateTexture(nil, "BORDER")
bd:SetPoint("TOPLEFT", b, "TOPLEFT", -1, 1)
bd:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 1, -1)
bd:SetTexture("Interface\\Buttons\\WHITE8X8"); bd:SetVertexColor(skc("btnBd"))
skinAdd(function() bd:SetVertexColor(skc("btnBd")) end)
local t = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
t:SetPoint("CENTER", b, "CENTER", 0, 0)
t:SetText(txt)
t:SetTextColor(skc("textAccent"))
skinAdd(function() t:SetTextColor(skc("textAccent")) end)
b:SetScript("OnClick", cb)
b:SetScript("OnEnter", function() bg:SetVertexColor(skc("btnHover")) end)
b:SetScript("OnLeave", function() bg:SetVertexColor(skc("btn")) end)
b.txt = t
return b
end

local function shortName(nm)
nm = tostring(nm or "")
if #nm > 14 then return nm:sub(1, 13) .. ".." end
return nm
end

local refresh

local function ensureFrame()
if frame then return end
frame = CreateFrame("Frame", "HuaGuDuoAPLEditor", UIParent)
frame:SetSize(460, 392)
frame:SetPoint("CENTER", UIParent, "CENTER", -60, 30)
frame:EnableMouse(true)
frame:SetMovable(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
frame:SetFrameStrata("DIALOG")
frame:SetClampedToScreen(true)
frame:Hide()
--[2026-10-30 交互修复: 主窗关闭时若技能选择弹窗还开着, 弹窗留在屏幕上(无父窗可操作, 无从关闭)]
frame:SetScript("OnHide", function() if pick then pick:Hide() end end)

local bg = frame:CreateTexture(nil, "BACKGROUND")
--[2026-10-30 透明度修复: 原 alpha 0.95 会透出下方游戏文本, 改不透明底]
bg:SetAllPoints(); bg:SetTexture("Interface\\Buttons\\WHITE8X8"); bg:SetVertexColor(skc("surface", 1.0))
skinAdd(function() bg:SetVertexColor(skc("surface", 1.0)) end)
local bd = frame:CreateTexture(nil, "BORDER")
bd:SetPoint("TOPLEFT", frame, "TOPLEFT", -1, 1)
bd:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 1, -1)
bd:SetTexture("Interface\\Buttons\\WHITE8X8"); bd:SetVertexColor(skc("border"))
skinAdd(function() bd:SetVertexColor(skc("border")) end)

local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("TOP", frame, "TOP", 0, -10)
title:SetTextColor(skc("titleText"))
skinAdd(function() title:SetTextColor(skc("titleText")) end)
frame.title = title

local closeBtn = addClose(frame)
frame.closeBtn = closeBtn

local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
hint:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -32)
hint:SetText("选场景 + 选技能 → 添加; 不添加规则时推荐与内置APL完全一致")
hint:SetTextColor(skc("textMid"))
skinAdd(function() hint:SetTextColor(skc("textMid")) end)

local listArea = CreateFrame("Frame", nil, frame)
listArea:SetSize(436, 264)
listArea:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -54)
frame.listArea = listArea

--[规则行池: 12行一次性创建, refresh只改文本与显隐, 避免每次刷新重建控件造成帧堆积]
for i = 1, MAX_RULES do
local row = CreateFrame("Frame", nil, listArea)
row:SetSize(436, 22)
row:SetPoint("TOPLEFT", listArea, "TOPLEFT", 0, -(i - 1) * 22)
local rowBg = row:CreateTexture(nil, "BACKGROUND")
rowBg:SetAllPoints(); rowBg:SetTexture("Interface\\Buttons\\WHITE8X8")
rowBg:SetVertexColor(skc("row", 0.8))
skinAdd(function() rowBg:SetVertexColor(skc("row", 0.8)) end)
local txt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
txt:SetPoint("LEFT", row, "LEFT", 6, 0)
txt:SetWidth(228)
txt:SetJustifyH("LEFT")
local up = makeBtn(row, 24, 18, "上移", function()
if row.idx then APLEditor.moveRule(row.idx, -1) refresh() end
end)
up:SetPoint("RIGHT", row, "RIGHT", -170, 0)
local down = makeBtn(row, 24, 18, "下移", function()
if row.idx then APLEditor.moveRule(row.idx, 1) refresh() end
end)
down:SetPoint("RIGHT", row, "RIGHT", -142, 0)
local en = makeBtn(row, 46, 18, "停用", function()
if not row.idx then return end
local rules = getRules(false)
local r = rules and rules[row.idx]
if r then r.enabled = (r.enabled == false) refresh() end
end)
en:SetPoint("RIGHT", row, "RIGHT", -90, 0)
local del = makeBtn(row, 36, 18, "删除", function()
if row.idx then APLEditor.removeRule(row.idx) refresh() end
end)
del:SetPoint("RIGHT", row, "RIGHT", -2, 0)
row.bg, row.txt, row.enBtn = rowBg, txt, en
row:Hide()
listRows[i] = row
end

emptyText = listArea:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
emptyText:SetPoint("TOPLEFT", listArea, "TOPLEFT", 2, 0)
emptyText:SetText("当前专精暂无自定义规则 · 推荐完全走内置APL")
emptyText:SetTextColor(skc("textMid"))
skinAdd(function() emptyText:SetTextColor(skc("textMid")) end)
emptyText:Hide()

local sep = frame:CreateTexture(nil, "ARTWORK")
sep:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -326)
sep:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -326)
sep:SetHeight(1)
sep:SetTexture("Interface\\Buttons\\WHITE8X8"); sep:SetVertexColor(skc("line"))
skinAdd(function() sep:SetVertexColor(skc("line")) end)

local sceneBtn
sceneBtn = makeBtn(frame, 96, 20, SCENES[1].n, function()
form.sceneIdx = (form.sceneIdx % #SCENES) + 1
sceneBtn.txt:SetText(SCENES[form.sceneIdx].n)
end)
sceneBtn:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -334)
frame.sceneBtn = sceneBtn

local spellBtn = makeBtn(frame, 176, 20, "选择技能", function() end)
spellBtn:SetPoint("TOPLEFT", sceneBtn, "TOPRIGHT", 6, 0)
frame.spellBtn = spellBtn
form.spellBtn = spellBtn

local addBtn = makeBtn(frame, 56, 20, "添加", function() end)
addBtn:SetPoint("TOPLEFT", spellBtn, "TOPRIGHT", 6, 0)
frame.addBtn = addBtn

local clearBtn = makeBtn(frame, 76, 20, "清空本专精", function() end)
clearBtn:SetPoint("LEFT", addBtn, "RIGHT", 6, 0)
frame.clearBtn = clearBtn

local note = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
note:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -364)
note:SetText("同一场景按列表顺序取第一个可用技能")
note:SetTextColor(skc("textMid"))
skinAdd(function() note:SetTextColor(skc("textMid")) end)
end

local function pickerRefresh()
if not pick then return end
local maxOff = #pickSource - #pickRows
if maxOff < 0 then maxOff = 0 end
if pickOffset > maxOff then pickOffset = maxOff end
if pickOffset < 0 then pickOffset = 0 end
for i = 1, #pickRows do
local row = pickRows[i]
local c = pickSource[i + pickOffset]
if c then
row.idx = i + pickOffset
row.icon:SetTexture(HuaGuDuo.hdIcon and HuaGuDuo.hdIcon(c.icon) or c.icon)
row.txt:SetText(c.name)
row:Show()
else
row.idx = nil
row:Hide()
end
end
end

local function ensurePicker()
if pick then return end
pick = CreateFrame("Frame", "HuaGuDuoAPLEditorPick", frame)
pick:SetSize(280, 300)
pick:SetPoint("CENTER", frame, "CENTER", 0, 0)
pick:EnableMouse(true)
pick:SetFrameStrata("FULLSCREEN_DIALOG")
pick:EnableMouseWheel(true)
pick:Hide()

local pbg = pick:CreateTexture(nil, "BACKGROUND")
pbg:SetAllPoints(); pbg:SetTexture("Interface\\Buttons\\WHITE8X8"); pbg:SetVertexColor(skc("popBg"))
skinAdd(function() pbg:SetVertexColor(skc("popBg")) end)
local pbd = pick:CreateTexture(nil, "BORDER")
pbd:SetPoint("TOPLEFT", pick, "TOPLEFT", -1, 1)
pbd:SetPoint("BOTTOMRIGHT", pick, "BOTTOMRIGHT", 1, -1)
pbd:SetTexture("Interface\\Buttons\\WHITE8X8"); pbd:SetVertexColor(skc("insetBd"))
skinAdd(function() pbd:SetVertexColor(skc("insetBd")) end)

local ptitle = pick:CreateFontString(nil, "OVERLAY", "GameFontNormal")
ptitle:SetPoint("TOP", pick, "TOP", 0, -8)
ptitle:SetText("选择技能 (滚轮翻页)")
ptitle:SetTextColor(skc("titleText"))
skinAdd(function() ptitle:SetTextColor(skc("titleText")) end)
--[2026-10-30 交互修复: 弹窗原来只能"选中一个技能"才会关; 不选就卡在屏幕上. 补关闭钮]
addClose(pick)

pick:SetScript("OnMouseWheel", function(_, delta)
pickOffset = pickOffset - delta
pickerRefresh()
end)

local VISIBLE = 13
for i = 1, VISIBLE do
local row = CreateFrame("Button", nil, pick)
row:SetSize(256, 20)
row:SetPoint("TOPLEFT", pick, "TOPLEFT", 12, -30 - (i - 1) * 20)
local rbg = row:CreateTexture(nil, "BACKGROUND")
rbg:SetAllPoints(); rbg:SetTexture("Interface\\Buttons\\WHITE8X8")
rbg:SetVertexColor(skc("row", 0.9))
local icon = row:CreateTexture(nil, "ARTWORK")
icon:SetSize(16, 16)
icon:SetPoint("LEFT", row, "LEFT", 2, 0)
local txt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
txt:SetPoint("LEFT", row, "LEFT", 24, 0)
txt:SetJustifyH("LEFT")
row.bg, row.icon, row.txt = rbg, icon, txt
row:SetScript("OnEnter", function() rbg:SetVertexColor(skc("checkHover")) end)
row:SetScript("OnLeave", function() rbg:SetVertexColor(skc("row", 0.9)) end)
row:SetScript("OnClick", function(self)
local c = pickSource[self.idx or 0]
if c then
form.spellID = c.id
if form.spellBtn then form.spellBtn.txt:SetText(shortName(c.name)) end
end
pick:Hide()
end)
row:SetScript("OnMouseWheel", function(_, delta)
pickOffset = pickOffset - delta
pickerRefresh()
end)
row:EnableMouseWheel(true)
pickRows[i] = row
end
pick:SetHeight(VISIBLE * 20 + 40)
end

local function openPicker()
if not frame then return end
pickSource = getSpellChoices()
if #pickSource == 0 then print("花咕朵[规则] 当前APL没有可选技能") return end
ensurePicker()
pickOffset = 0
pickerRefresh()
pick:Show()
end

refresh = function()
if not frame then return end
local rules = getRules(false) or {}
frame.title:SetText("自定义规则 - " .. tostring(getKey() or "未识别专精") .. " (" .. #rules .. ")")
for i = 1, MAX_RULES do
local row = listRows[i]
local r = rules[i]
if r then
row.idx = i
local nm = GetSpellInfo(tonumber(r.id) or 0) or ("ID:" .. tostring(r.id))
row.txt:SetText((SCENE_NAME[r.scene] or "旧规则") .. " · " .. nm)
if r.enabled == false or not SCENE_NAME[r.scene] then
row.txt:SetTextColor(skc("textMid"))
row.bg:SetVertexColor(skc("row", 0.35))
else
row.txt:SetTextColor(skc("textHi"))
row.bg:SetVertexColor(skc("row", 0.8))
end
row.enBtn.txt:SetText(r.enabled == false and "启用" or "停用")
row:Show()
else
row.idx = nil
row:Hide()
end
end
if #rules == 0 then emptyText:Show() else emptyText:Hide() end
end

local function wire()
frame.spellBtn:SetScript("OnClick", openPicker)
frame.addBtn:SetScript("OnClick", function()
if not form.spellID then print("花咕朵[规则] 先点「选择技能」") return end
local scene = SCENES[form.sceneIdx].k
local ok, err = APLEditor.addRule(form.spellID, scene)
if ok then
print("花咕朵[规则] 已添加: " .. (GetSpellInfo(form.spellID) or tostring(form.spellID)) .. " / " .. SCENES[form.sceneIdx].n)
form.spellID = nil
frame.spellBtn.txt:SetText("选择技能")
refresh()
else
print("花咕朵[规则] " .. tostring(err))
end
end)
frame.clearBtn:SetScript("OnClick", function()
APLEditor.clearRules()
refresh()
print("花咕朵[规则] 已清空当前专精规则")
end)
end

function APLEditor.open(parent)
ensureFrame()
if not frame.wired then wire() frame.wired = true end
refresh()
if parent then
--[2026-10-30 内嵌到设置面板"工具"页: 去掉标题/关闭钮, 禁止拖动, 按内容宽度居中]
if frame:GetParent() ~= parent then
frame:SetParent(parent)
frame:SetFrameStrata(parent:GetFrameStrata())
frame:SetFrameLevel(parent:GetFrameLevel() + 4)
frame:SetMovable(false)
frame:RegisterForDrag()
frame:ClearAllPoints()
frame:SetPoint("TOP", parent, "TOP", 0, -26)
end
if frame.title then frame.title:Hide() end
if frame.closeBtn then frame.closeBtn:Hide() end
frame:Show()
else
--[兜底: 无UI面板时仍以独立窗口显示]
if frame:GetParent() ~= UIParent then
frame:SetParent(UIParent)
frame:ClearAllPoints()
frame:SetPoint("CENTER", UIParent, "CENTER", -60, 30)
end
frame:SetMovable(true)
frame:RegisterForDrag("LeftButton")
if frame.title then frame.title:Show() end
if frame.closeBtn then frame.closeBtn:Show() end
--[2026-10-30 交互修复: 设置面板先创建时会盖住本窗(同为DIALOG层), 打开时提升到同级最上层]
frame:Raise()
frame:Show()
end
end

function APLEditor.close()
if pick then pick:Hide() end
if frame then frame:Hide() end
end

return APLEditor
