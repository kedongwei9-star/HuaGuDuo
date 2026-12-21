--[2026-10-21 4.2新增: HGD_CDTimeline.lua——团队技能CD监视/BOSS战事件时间轴/音效播放器封装;
-- 惰性加载, 所有Frame延迟到首次需要时才创建, 战斗中不创建受保护帧]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.CDTimeline then return HuaGuDuo.CDTimeline end

local CDTimeline = {}
HuaGuDuo.CDTimeline = CDTimeline

local db = _G.HuaGuDuoDB or {}
local Engine = HuaGuDuo.Engine
local Executor = HuaGuDuo.Executor

--[2026-10-30 换肤同步: 本文件在UI.lua之前加载, 但团队CD/时间轴/复盘窗都是惰性创建(运行时UI.C已就绪),
-- 颜色统一从HuaGuDuo.UI.C读取; 常驻窗体的重绘登记到UI.skinWidgets, 随皮肤切换即时刷新.
-- 每次打开重建的列表行(时间轴行/复盘文本)直接取色, 不登记, 避免skinWidgets无限增长]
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
-- 窗口会"打开后关不掉"; 该实现自绘 × 并显式 Hide, 不依赖模板与 HideParentPanel]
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

local GetTime = GetTime
local IsInRaid = IsInRaid
local IsInGroup = IsInGroup
local UnitName = UnitName
local UnitClass = UnitClass
local UnitGUID = UnitGUID

--[2026-10-21 团队CD白名单: 打断/嗜血/战复/大技能, 约60个spellID;
-- 数据来源: WA通用团队技能监视清单, 按职业分组]
local RAID_CD_SPELLS = {
-- 打断
[47528] = 10, --  mind freeze
[2139] = 24, --  counterspell
[6552] = 15, --  pummel
[72] = 12, --  shield bash
[19647] = 24, --  spell lock
[15487] = 45, --  silence
[1766] = 15, --  kick
[57994] = 12, --  wind shear
[96231] = 15, --  rebuke
[116705] = 15, --  spear hand strike
-- 嗜血/英勇
[2825] = 40, --  bloodlust
[32182] = 40, --  heroism
[90355] = 40, --  ancient hysteria
[80353] = 40, --  time warp
-- 战复
[20484] = 600, --  rebirth
[20739] = 600, --  raise ally
[61999] = 600, --  raise ghoul
[7328] = 600, --  redemption
[2008] = 600, --  ancestral spirit
[50769] = 600, --  revive
-- 大技能
[31821] = 180, --  aura mastery
[31884] = 180, --  avenging wrath
[1022] = 300, --  blessing of protection
[6940] = 120, --  blessing of sacrifice
[1044] = 25, --  blessing of freedom
[114039] = 30, --  hand of purity
[10278] = 180, --  hand of protection
[642] = 300, --  divine shield
[633] = 600, --  lay on hands
[86659] = 180, --  guardian of ancient kings
[871] = 180, --  shield wall
[12975] = 180, --  last stand
[1160] = 180, --  demoralizing shout
[2565] = 12, --  shield block
[23920] = 25, --  spell reflection
[18499] = 30, --  berserker rage
[55694] = 180, --  enraged regeneration
[22812] = 60, --  barkskin
[61336] = 180, --  survival instincts
[22842] = 34, --  frenzied regeneration
[740] = 180, --  tranquility
[33891] = 180, --  tree of life
[16188] = 120, --  nature's swiftness
[29166] = 180, --  innervate
[16689] = 60, --  nature's grasp
[5215] = 60, --  prowl
[1850] = 180, --  dash
[5217] = 30, --  tiger's fury
[50334] = 180, --  berserk
[16870] = 15, --  clearcasting
[17116] = 15, --  nature's swiftness
[10060] = 120, --  power infusion
[33206] = 180, --  pain suppression
[47788] = 180, --  guardian spirit
[62618] = 180, --  power word: barrier
[64843] = 180, --  divine hymn
[64901] = 360, --  hymn of hope
[47585] = 120, --  dispersion
[586] = 30, --  fade
[19236] = 120, --  desperate prayer
[19238] = 90, --  desperate prayer
[19240] = 120, --  desperate prayer
[19241] = 90, --  desperate prayer
[19242] = 120, --  desperate prayer
[19243] = 90, --  desperate prayer
[48173] = 120, --  desperate prayer
[30823] = 15, --  shamanistic rage
[16191] = 180, --  mana tide totem
[98008] = 180, --  spirit link totem
[108280] = 180, --  healing tide totem
[16190] = 180, --  mana tide totem
[51533] = 180, --  feral spirit
[30884] = 30, --  nature's guardian
[8177] = 25, --  grounding totem
[2484] = 15, --  earthbind totem
[8143] = 60, --  tremor totem
[51485] = 30, --  earth grab totem
[61882] = 60, --  earth grab totem
[108273] = 60, --  windwalk totem
[108269] = 45, --  capacitor totem
[108270] = 15, --  stone bulwark totem
[108271] = 60, --  astral shift
[108281] = 120, --  ancestral guidance
[108282] = 60, --  conductivity
[114049] = 180, --  ascendance (elemental)
[114050] = 180, --  ascendance (enhancement)
[114051] = 180, --  ascendance (restoration)
--[2026-10-21 白名单清理: 原表 windlash 占位段(114089-114100共9项)为不存在的spellID,
-- 以及重复出现的[51485], 已删除——避免真实技能ID撞号时被误标为180s CD]
}

--[2026-10-21 CD监视浮动条: 惰性创建, 仅普通Frame非protected, 战斗中可显示]
local cdFrame = nil
local cdRows = {}
local activeCDs = {}

local function getDB()
if not db or db ~= _G.HuaGuDuoDB then db = _G.HuaGuDuoDB or {} end
--[2026-11-12 清理: 删除无读取方的 filter 字段]
db.raidCD = db.raidCD or { enabled = false, x = 0, y = 0, rows = 8 }
return db.raidCD
end

local function ensureCDFrame()
if cdFrame then return end
local cfg = getDB()
local rows = cfg.rows or 8
--[2026-10-30 交互/可读性修复: 原HUD是"裸文本行", 没有底图没有边框(下方游戏文本直接穿透干扰),
-- 也没有任何关闭入口(只能去设置面板勾选或 /hgd raidcd off). 现补底图/边框/标题/关闭钮:
-- 底图不透明(surface alpha=1.0), 关闭钮=关掉该功能并同步设置面板勾选, 避免CLEU又把它弹回来]
cdFrame = CreateFrame("Frame", "HuaGuDuoRaidCD", UIParent)
cdFrame:SetSize(180, 30 + 20 * rows)
cdFrame:SetPoint("CENTER", UIParent, "CENTER", cfg.x or 0, cfg.y or 200)
cdFrame:EnableMouse(true)
cdFrame:SetMovable(true)
cdFrame:SetClampedToScreen(true)
cdFrame:RegisterForDrag("LeftButton")
cdFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
cdFrame:SetScript("OnDragStop", function(self)
self:StopMovingOrSizing()
local _, _, _, x, y = self:GetPoint()
cfg.x = x cfg.y = y
end)
cdFrame:Hide()

local bg = cdFrame:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints(); bg:SetTexture("Interface\\Buttons\\WHITE8X8"); bg:SetVertexColor(skc("surface", 1.0))
skinAdd(function() bg:SetVertexColor(skc("surface", 1.0)) end)
local bd = cdFrame:CreateTexture(nil, "BORDER")
bd:SetPoint("TOPLEFT", cdFrame, "TOPLEFT", -1, 1)
bd:SetPoint("BOTTOMRIGHT", cdFrame, "BOTTOMRIGHT", 1, -1)
bd:SetTexture("Interface\\Buttons\\WHITE8X8"); bd:SetVertexColor(skc("border"))
skinAdd(function() bd:SetVertexColor(skc("border")) end)
local title = cdFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
title:SetPoint("LEFT", cdFrame, "TOPLEFT", 6, -12)
title:SetText("团队CD监视")
title:SetTextColor(skc("textAccent"))
skinAdd(function() title:SetTextColor(skc("textAccent")) end)
addClose(cdFrame, function()
if CDTimeline and CDTimeline.setRaidCDEnabled then CDTimeline.setRaidCDEnabled(false) end
local U = HuaGuDuo.UI
if U and U.syncRaidCDCheckbox then pcall(U.syncRaidCDCheckbox) end
end)

for i = 1, rows do
local row = CreateFrame("Frame", nil, cdFrame)
row:SetSize(172, 18)
row:SetPoint("TOPLEFT", cdFrame, "TOPLEFT", 4, -30 - (i - 1) * 20)
local rowBg = row:CreateTexture(nil, "BACKGROUND")
rowBg:SetAllPoints(); rowBg:SetTexture("Interface\\Buttons\\WHITE8X8")
rowBg:SetVertexColor(skc("row", 0.8))
skinAdd(function() rowBg:SetVertexColor(skc("row", 0.8)) end)
local rowIcon = row:CreateTexture(nil, "ARTWORK")
rowIcon:SetSize(16, 16)
rowIcon:SetPoint("LEFT", row, "LEFT", 2, 0)
local rowName = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
rowName:SetPoint("LEFT", row, "LEFT", 22, 0)
rowName:SetWidth(90)
rowName:SetJustifyH("LEFT")
local rowCD = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
rowCD:SetPoint("RIGHT", row, "RIGHT", -4, 0)
rowCD:SetTextColor(skc("ready"))
skinAdd(function() rowCD:SetTextColor(skc("ready")) end)
row.icon, row.name, row.cdText, row.bg = rowIcon, rowName, rowCD, rowBg
row:Hide()
cdRows[i] = row
end
end

local function refreshCDRows()
if not cdFrame then return end
local now = GetTime()
local i = 1
for guid, info in pairs(activeCDs) do
if i > #cdRows then break end
local remain = info.expires - now
if remain <= 0 then
activeCDs[guid] = nil
else
local row = cdRows[i]
row.icon:SetTexture(HuaGuDuo.hdIcon and HuaGuDuo.hdIcon(info.icon) or info.icon)
row.name:SetText(info.name or "?")
row.cdText:SetText(string.format("%.0f", remain))
row:Show()
i = i + 1
end
end
for j = i, #cdRows do cdRows[j]:Hide() end
end

local cdCLEU = CreateFrame("Frame")
--[2026-10-25 F4流畅性修复: CLEU不再常驻注册(团战每秒数十次空转回调),
-- 改为随开关在setRaidCDEnabled中注册/注销; 登录时若配置已开启由下方初始化块补注册]
cdCLEU:SetScript("OnEvent", function(_, _, ...)
local cfg = getDB()
if not cfg.enabled then return end
if not IsInRaid() and not IsInGroup() then return end
--[2026-10-21 修复CLEU参数错位: 原解构11位把spellID取成了destRaidFlags(第11位), 白名单永不命中;
-- 改用 CombatLogGetCurrentEventInfo(与本仓其它APL一致), 第12位才是spellID]
local _, subEvent, _, sourceGUID, sourceName, _, _, _, _, _, _, spellID = CombatLogGetCurrentEventInfo()
if subEvent ~= "SPELL_CAST_SUCCESS" then return end
local cd = RAID_CD_SPELLS[spellID]
if not cd then return end
if not sourceGUID or sourceGUID == UnitGUID("player") then return end
ensureCDFrame()
local name, _, icon = GetSpellInfo(spellID)
activeCDs[sourceGUID .. ":" .. spellID] = {
name = sourceName or name,
icon = icon,
expires = GetTime() + cd,
}
cdFrame:Show()
refreshCDRows()
end)

local cdUpdateFrame = CreateFrame("Frame")
--[2026-10-25 F4流畅性修复: OnUpdate原为每帧refreshCDRows(pairs遍历+string.format),
-- 而显示精度仅整数秒——0.25s节流无感知差异, 刷新开销降75%+]
local cdUpdateAcc = 0
cdUpdateFrame:SetScript("OnUpdate", function(_, elapsed)
if not (cdFrame and cdFrame:IsShown()) then cdUpdateAcc = 0 return end
cdUpdateAcc = cdUpdateAcc + (elapsed or 0)
if cdUpdateAcc < 0.25 then return end
cdUpdateAcc = 0
refreshCDRows()
end)

function CDTimeline.setRaidCDEnabled(v)
local cfg = getDB()
cfg.enabled = v
if v then
--[2026-10-25 F4: CLEU随开关注册]
cdCLEU:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
ensureCDFrame()
cdFrame:Show()
else
--[2026-10-25 F4: CLEU随关注销]
cdCLEU:UnregisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
if cdFrame then cdFrame:Hide() end
wipe(activeCDs)
end
end

--[2026-10-25 F4: 登录时配置已开启则补注册CLEU( SavedVariables在文件加载后由
-- PLAYER_LOGIN就绪, 此处用一次性登录帧保证时序正确)]
local cdInitFrame = CreateFrame("Frame")
cdInitFrame:RegisterEvent("PLAYER_LOGIN")
cdInitFrame:SetScript("OnEvent", function(self)
self:UnregisterAllEvents()
if getDB().enabled then cdCLEU:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED") end
end)

--[2026-10-21 BOSS战时间轴: 复用Executor._recLog, 战斗起止打snapshot存db.fightLogs;
-- 保留最近10场, 脱战5s视为一场]
--[2026-11-12 清理: 改为打开时间轴/复盘后才开始记录, 避免为边缘功能常驻开销;
-- 一旦开启本会话内持续记录(便于下次打开时已有数据)]
local fightLogOn = false
local fightStart = 0
function CDTimeline.enableFightLog()
fightLogOn = true
end
local fightFrame = CreateFrame("Frame")
fightFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
fightFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
fightFrame:SetScript("OnEvent", function(_, event)
if event == "PLAYER_REGEN_DISABLED" then
if fightLogOn then fightStart = GetTime() else fightStart = 0 end
elseif event == "PLAYER_REGEN_ENABLED" then
if fightLogOn and fightStart > 0 and GetTime() - fightStart >= 5 then
local d = _G.HuaGuDuoDB or {}
d.fightLogs = d.fightLogs or {}
local rec = Executor and Executor._recLog or {}
local log = { start = fightStart, events = {} }
for _, r in ipairs(rec) do
if r.t >= fightStart then
log.events[#log.events + 1] = { t = r.t - fightStart, from = r.from, to = r.to, force = r.force, casting = r.casting, gcd = r.gcd }
end
end
if #log.events > 0 then
d.fightLogs[#d.fightLogs + 1] = log
if #d.fightLogs > (d.maxFightLogs or 10) then table.remove(d.fightLogs, 1) end
end
end
fightStart = 0
end
end)

--[2026-10-21 时间轴面板: 惰性创建, 仿UI.lua:936 ScrollFrame模式]
local timelineFrame = nil
local timelineRows = {}

function CDTimeline.openTimeline(parent)
--[2026-11-12 清理: 打开时间轴才开始记录战斗日志]
CDTimeline.enableFightLog()
if not timelineFrame then
local d = _G.HuaGuDuoDB or {}
timelineFrame = CreateFrame("Frame", "HuaGuDuoTimeline", UIParent)
timelineFrame:SetSize(480, 300)
timelineFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
timelineFrame:EnableMouse(true)
timelineFrame:SetMovable(true)
timelineFrame:RegisterForDrag("LeftButton")
timelineFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
timelineFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
timelineFrame:SetFrameStrata("DIALOG")
timelineFrame:SetClampedToScreen(true)
timelineFrame:Hide()

local bg = timelineFrame:CreateTexture(nil, "BACKGROUND")
--[2026-10-30 透明度修复: 原 alpha 0.95 仍会透出下方游戏/聊天文本; 改用不透明底(surface alpha=1.0)]
bg:SetAllPoints(); bg:SetTexture("Interface\\Buttons\\WHITE8X8"); bg:SetVertexColor(skc("surface", 1.0))
skinAdd(function() bg:SetVertexColor(skc("surface", 1.0)) end)
local bd = timelineFrame:CreateTexture(nil, "BORDER")
bd:SetPoint("TOPLEFT", timelineFrame, "TOPLEFT", -1, 1)
bd:SetPoint("BOTTOMRIGHT", timelineFrame, "BOTTOMRIGHT", 1, -1)
bd:SetTexture("Interface\\Buttons\\WHITE8X8"); bd:SetVertexColor(skc("border"))
skinAdd(function() bd:SetVertexColor(skc("border")) end)

local title = timelineFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("TOP", timelineFrame, "TOP", 0, -10)
title:SetText("BOSS战时间轴")
title:SetTextColor(skc("titleText"))
skinAdd(function() title:SetTextColor(skc("titleText")) end)
timelineFrame.title = title

local closeBtn = addClose(timelineFrame)
timelineFrame.closeBtn = closeBtn

local scroll = CreateFrame("ScrollFrame", nil, timelineFrame)
scroll:SetSize(440, 240)
scroll:SetPoint("TOP", timelineFrame, "TOP", 0, -40)
--[2026-10-30 交互修复: 缺 EnableMouseWheel(true) → 滚轮事件根本进不到 OnMouseWheel, 长记录无法翻页]
scroll:EnableMouseWheel(true)
local scrollBg = scroll:CreateTexture(nil, "BACKGROUND")
scrollBg:SetAllPoints(); scrollBg:SetTexture("Interface\\Buttons\\WHITE8X8"); scrollBg:SetVertexColor(skc("inset"))
skinAdd(function() scrollBg:SetVertexColor(skc("inset")) end)
local scrollBd = scroll:CreateTexture(nil, "BORDER")
scrollBd:SetPoint("TOPLEFT", scroll, "TOPLEFT", -1, 1)
scrollBd:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 1, -1)
scrollBd:SetTexture("Interface\\Buttons\\WHITE8X8"); scrollBd:SetVertexColor(skc("insetBd"))
skinAdd(function() scrollBd:SetVertexColor(skc("insetBd")) end)

local child = CreateFrame("Frame", nil, scroll)
child:SetPoint("TOPLEFT", scroll, "TOPLEFT", 8, -6)
child:SetWidth(424)
scroll:SetScrollChild(child)
timelineFrame.scrollChild = child
timelineFrame.scroll = scroll

scroll:SetScript("OnMouseWheel", function(self, delta)
local cur = self:GetVerticalScroll()
local max = self:GetVerticalScrollRange()
self:SetVerticalScroll(math.max(0, math.min(max, cur - delta * 40)))
end)
end

local d = _G.HuaGuDuoDB or {}
local logs = d.fightLogs or {}
local child = timelineFrame.scrollChild
for _, r in ipairs(timelineRows) do r:Hide() end
timelineRows = {}

local y = 0
for logIdx = #logs, 1, -1 do
local log = logs[logIdx]
local header = child:CreateFontString(nil, "OVERLAY", "GameFontNormal")
header:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
header:SetText(date("%H:%M:%S", log.start) .. " 战斗(" .. #log.events .. "条)")
header:SetTextColor(skc("accent"))
y = y + 20
for _, ev in ipairs(log.events) do
local row = CreateFrame("Frame", nil, child)
row:SetSize(424, 16)
row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
local rowBg = row:CreateTexture(nil, "BACKGROUND")
rowBg:SetAllPoints(); rowBg:SetTexture("Interface\\Buttons\\WHITE8X8")
rowBg:SetVertexColor(skc("row", 0.55))
local txt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
txt:SetPoint("LEFT", row, "LEFT", 4, 0)
local forceNames = { [1] = "推荐", [2] = "预读", [3] = "打断", [4] = "施成" }
txt:SetText(string.format("%.2fs [%s] %d→%d 读条=%d", ev.t, forceNames[ev.force] or "?", ev.from, ev.to, ev.casting))
row:Show()
timelineRows[#timelineRows + 1] = row
y = y + 18
end
y = y + 8
end
child:SetHeight(y + 20)
if parent then
--[2026-10-30 内嵌到设置面板"工具"页: 不再弹出独立窗口(避免与主面板重叠/半透明文本穿透);
-- 去掉标题与关闭钮, 禁止拖动, 滚动区上移收拢顶部留白]
if timelineFrame:GetParent() ~= parent then
timelineFrame:SetParent(parent)
timelineFrame:SetFrameStrata(parent:GetFrameStrata())
timelineFrame:SetFrameLevel(parent:GetFrameLevel() + 4)
timelineFrame:SetMovable(false)
timelineFrame:RegisterForDrag()
timelineFrame:ClearAllPoints()
timelineFrame:SetPoint("TOP", parent, "TOP", 0, -26)
end
if timelineFrame.title then timelineFrame.title:Hide() end
if timelineFrame.closeBtn then timelineFrame.closeBtn:Hide() end
if timelineFrame.scroll then
timelineFrame.scroll:ClearAllPoints()
timelineFrame.scroll:SetSize(440, 266)
timelineFrame.scroll:SetPoint("TOP", timelineFrame, "TOP", 0, -8)
end
timelineFrame:Show()
else
--[兜底: 无UI面板时仍以独立窗口显示]
if timelineFrame:GetParent() ~= UIParent then
timelineFrame:SetParent(UIParent)
timelineFrame:ClearAllPoints()
timelineFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
end
timelineFrame:SetMovable(true)
timelineFrame:RegisterForDrag("LeftButton")
if timelineFrame.title then timelineFrame.title:Show() end
if timelineFrame.closeBtn then timelineFrame.closeBtn:Show() end
if timelineFrame.scroll then
timelineFrame.scroll:ClearAllPoints()
timelineFrame.scroll:SetSize(440, 240)
timelineFrame.scroll:SetPoint("TOP", timelineFrame, "TOP", 0, -40)
end
--[2026-10-30 交互修复: 设置面板(同为DIALOG层)先创建时会盖住本窗口, 连关闭钮都点不到;
-- 打开时Raise到同级最上层]
timelineFrame:Raise()
timelineFrame:Show()
end
end

function CDTimeline.closeTimeline()
if timelineFrame then timelineFrame:Hide() end
end

--[2026-10-21 T3新增: 战斗复盘评分报告——基于db.fightLogs(每场战斗的_recLog切片)统计有效施法/最长空窗/
-- 推荐切换频率/抖动次数, 换算0-100评分并给出问题建议; 纯离线分析, 不接入施法链路, 不影响推荐结果]
local reportFrame = nil
local reportRows = {}

local function analyzeFight(log)
local ev = log.events or {}
local n = #ev
if n == 0 then return nil end
local dur, casts, switches, flips = 0, 0, 0, 0
local lastCast, longestGap = 0, 0
local prevTo, prevT = nil, nil
for i = 1, n do
local e = ev[i]
if e.t > dur then dur = e.t end
if e.force == 4 then
casts = casts + 1
local gap = e.t - lastCast
if gap > longestGap then longestGap = gap end
lastCast = e.t
elseif e.force == 1 or e.force == 2 then
if e.from ~= e.to then
switches = switches + 1
--[抖动判定: 0.6s内推荐位又切回上一次的来源技能, 说明APL两个分支条件处于临界反复互顶]
if prevT and (e.t - prevT) <= 0.6 and prevTo and e.from == prevTo and e.to ~= prevTo then
flips = flips + 1
end
prevTo, prevT = e.to, e.t
end
end
end
if dur <= 0 then return nil end
local rate = switches / dur
local penIdle = math.min(40, longestGap * 8)
local penFlip = math.min(25, flips * 2)
local penRate = math.min(15, math.max(0, rate - 1) * 10)
local score = math.max(0, math.floor(100 - penIdle - penFlip - penRate + 0.5))
local grade = "需改进"
if score >= 85 then grade = "优秀"
elseif score >= 70 then grade = "良好"
elseif score >= 55 then grade = "一般"
end
local tips = {}
if casts == 0 then tips[#tips + 1] = "整场无有效施法记录, 检查是否只有推荐没有按键" end
if longestGap >= 2 then tips[#tips + 1] = string.format("最长 %.1fs 未施法: 走位/按键空窗", longestGap) end
if flips >= 3 then tips[#tips + 1] = string.format("推荐抖动 %d 次: 疑似阈值临界(两个技能反复互换)", flips) end
if rate > 1.5 then tips[#tips + 1] = string.format("推荐切换 %.1f 次/秒: 偏高, 建议核对阈值", rate) end
if #tips == 0 then tips[1] = "循环稳定, 无明显问题" end
return { dur = dur, casts = casts, switches = switches, flips = flips, rate = rate,
longestGap = longestGap, score = score, grade = grade, tips = tips,
avg = casts > 0 and (dur / casts) or dur }
end

function CDTimeline.openReport(parent)
--[2026-11-12 清理: 打开复盘才开始记录战斗日志]
CDTimeline.enableFightLog()
if not reportFrame then
reportFrame = CreateFrame("Frame", "HuaGuDuoFightReport", UIParent)
reportFrame:SetSize(460, 340)
reportFrame:SetPoint("CENTER", UIParent, "CENTER", 60, -40)
reportFrame:EnableMouse(true)
reportFrame:SetMovable(true)
reportFrame:RegisterForDrag("LeftButton")
reportFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
reportFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
reportFrame:SetFrameStrata("DIALOG")
reportFrame:SetClampedToScreen(true)
reportFrame:Hide()

local bg = reportFrame:CreateTexture(nil, "BACKGROUND")
--[2026-10-30 透明度修复: 与时间轴一致, 改不透明底避免下方文本穿透]
bg:SetAllPoints(); bg:SetTexture("Interface\\Buttons\\WHITE8X8"); bg:SetVertexColor(skc("surface", 1.0))
skinAdd(function() bg:SetVertexColor(skc("surface", 1.0)) end)
local bd = reportFrame:CreateTexture(nil, "BORDER")
bd:SetPoint("TOPLEFT", reportFrame, "TOPLEFT", -1, 1)
bd:SetPoint("BOTTOMRIGHT", reportFrame, "BOTTOMRIGHT", 1, -1)
bd:SetTexture("Interface\\Buttons\\WHITE8X8"); bd:SetVertexColor(skc("border"))
skinAdd(function() bd:SetVertexColor(skc("border")) end)

local title = reportFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("TOP", reportFrame, "TOP", 0, -10)
title:SetText("战斗复盘评分")
title:SetTextColor(skc("titleText"))
skinAdd(function() title:SetTextColor(skc("titleText")) end)
reportFrame.title = title

local closeBtn = addClose(reportFrame)
reportFrame.closeBtn = closeBtn

local scroll = CreateFrame("ScrollFrame", nil, reportFrame)
scroll:SetSize(420, 280)
scroll:SetPoint("TOP", reportFrame, "TOP", 0, -40)
--[2026-10-30 交互修复: 见时间轴, 补 EnableMouseWheel(true) 否则滚轮翻页无效]
scroll:EnableMouseWheel(true)
local scrollBg = scroll:CreateTexture(nil, "BACKGROUND")
scrollBg:SetAllPoints(); scrollBg:SetTexture("Interface\\Buttons\\WHITE8X8"); scrollBg:SetVertexColor(skc("inset"))
skinAdd(function() scrollBg:SetVertexColor(skc("inset")) end)
local child = CreateFrame("Frame", nil, scroll)
child:SetPoint("TOPLEFT", scroll, "TOPLEFT", 8, -6)
child:SetWidth(404)
scroll:SetScrollChild(child)
reportFrame.scrollChild = child
reportFrame.scroll = scroll
scroll:SetScript("OnMouseWheel", function(self, delta)
local cur = self:GetVerticalScroll()
local max = self:GetVerticalScrollRange()
self:SetVerticalScroll(math.max(0, math.min(max, cur - delta * 40)))
end)
end

local d = _G.HuaGuDuoDB or {}
local logs = d.fightLogs or {}
local child = reportFrame.scrollChild
for _, r in ipairs(reportRows) do r:Hide() end
reportRows = {}
local y = 0
local shown = false
for idx = #logs, 1, -1 do
local log = logs[idx]
local st = analyzeFight(log)
if st then
shown = true
local head = child:CreateFontString(nil, "OVERLAY", "GameFontNormal")
head:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
head:SetText(string.format("%s  时长 %.0fs  有效施法 %d  评分 %d(%s)", date("%m-%d %H:%M", log.start), st.dur, st.casts, st.score, st.grade))
if st.score >= 85 then head:SetTextColor(0.45, 0.85, 0.55)
elseif st.score >= 70 then head:SetTextColor(0.75, 0.80, 0.45)
elseif st.score >= 55 then head:SetTextColor(0.85, 0.65, 0.35)
else head:SetTextColor(0.90, 0.40, 0.35) end
reportRows[#reportRows + 1] = head
y = y + 18
local det = child:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
det:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
det:SetText(string.format("平均施法间隔 %.2fs | 最长空窗 %.1fs | 推荐切换 %d(%.1f/s) | 抖动 %d", st.avg, st.longestGap, st.switches, st.rate, st.flips))
det:SetTextColor(skc("textMid"))
reportRows[#reportRows + 1] = det
y = y + 16
for _, tip in ipairs(st.tips) do
local tl = child:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
tl:SetPoint("TOPLEFT", child, "TOPLEFT", 8, -y)
tl:SetText("- " .. tip)
tl:SetTextColor(skc("ready"))
reportRows[#reportRows + 1] = tl
y = y + 15
end
y = y + 10
end
end
if not shown then
local empty = child:CreateFontString(nil, "OVERLAY", "GameFontNormal")
empty:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
empty:SetText("暂无战斗记录: 需一场≥5秒的战斗, 脱战后自动生成")
empty:SetTextColor(skc("textMid"))
reportRows[#reportRows + 1] = empty
y = y + 20
end
child:SetHeight(y + 20)
if parent then
--[2026-10-30 内嵌到设置面板"工具"页: 去掉标题/关闭钮, 禁止拖动, 滚动区收拢顶部留白]
if reportFrame:GetParent() ~= parent then
reportFrame:SetParent(parent)
reportFrame:SetFrameStrata(parent:GetFrameStrata())
reportFrame:SetFrameLevel(parent:GetFrameLevel() + 4)
reportFrame:SetMovable(false)
reportFrame:RegisterForDrag()
reportFrame:ClearAllPoints()
reportFrame:SetPoint("TOP", parent, "TOP", 0, -26)
end
if reportFrame.title then reportFrame.title:Hide() end
if reportFrame.closeBtn then reportFrame.closeBtn:Hide() end
if reportFrame.scroll then
reportFrame.scroll:ClearAllPoints()
reportFrame.scroll:SetSize(420, 306)
reportFrame.scroll:SetPoint("TOP", reportFrame, "TOP", 0, -8)
end
reportFrame:Show()
else
--[兜底: 无UI面板时仍以独立窗口显示]
if reportFrame:GetParent() ~= UIParent then
reportFrame:SetParent(UIParent)
reportFrame:ClearAllPoints()
reportFrame:SetPoint("CENTER", UIParent, "CENTER", 60, -40)
end
reportFrame:SetMovable(true)
reportFrame:RegisterForDrag("LeftButton")
if reportFrame.title then reportFrame.title:Show() end
if reportFrame.closeBtn then reportFrame.closeBtn:Show() end
if reportFrame.scroll then
reportFrame.scroll:ClearAllPoints()
reportFrame.scroll:SetSize(420, 280)
reportFrame.scroll:SetPoint("TOP", reportFrame, "TOP", 0, -40)
end
reportFrame:Raise()
reportFrame:Show()
end
end

function CDTimeline.closeReport()
if reportFrame then reportFrame:Hide() end
end

return CDTimeline
