--[[
UI/HudManager.lua  花咕朵 HUD 统一调度层（M6 阶段1）

职责（方案 §8.1 的"HUD 调度层 + 布局/渲染层", 只消费数据, 不改推荐）:
  1) 模块注册: 每个 HUD 元素一个模块(id/priority/category/密度/条件), 元素创建一次复用,
     不做"每拍重建 frame";
  2) 信息分级 P0–P3 + 三种密度(极简/标准/辅助): 排序后按限额取前 N 个, 低优先级不得挤占高优先级;
  3) 场景驱动: 场景快照来自 Core/HudData(事件驱动 + 低频采样), 变化时才重算显隐;
     隐藏/脱战/无目标/死亡时模块直接 Hide 且不再参与任何计算(隐藏不空转);
  4) 生命周期: 临时提示层(P0/P1/P3)随信息带出现并自动消退, 不新增常驻大面板;
     场景变化(脱战/换目标)清理过期临时提示;
  5) 性能账本: 刷新/应用/布局/采样/错误次数与活跃模块、Frame 数, `/hgd hudstats` 可读;
  6) 隔离: 每个模块回调都 pcall 包裹, 单个模块报错只计数并跳过, 不拖垮推荐/HUD 恢复。

边界:
  - 只读 HudData/UI 已导出的状态, 不调用 APL 回调, 不施加法, 不写 Engine/Executor;
  - 模块的 Show/Hide/Refresh 由 UI.lua 注册时提供, 本文件不复制任何职业判断;
  - hudAutoAdapt 只影响"按场景动态调整"(§6), 规范 §4.2 的"不显示过期信息"硬规则始终生效.
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.HudManager then return HuaGuDuo.HudManager end
local HudData = HuaGuDuo.HudData
if not HudData then return end

local HudManager = {}
HuaGuDuo.HudManager = HudManager

local P0, P1, P2, P3 = 0, 1, 2, 3
HudManager.P0, HudManager.P1, HudManager.P2, HudManager.P3 = P0, P1, P2, P3
local PRIORITY_LABEL = { [0] = "P0", [1] = "P1", [2] = "P2", [3] = "P3" }
HudManager.PRIORITY_LABEL = PRIORITY_LABEL

--[三种密度: 极简(默认)/标准/辅助; 限额是"常驻模块"上限, 临时提示层不计入(它会自动消退)]
local DENSITIES = { "minimal", "standard", "assist" }
local DENSITY_LABEL = { minimal = "极简", standard = "标准", assist = "辅助" }
local LIMIT = { minimal = 3, standard = 4, assist = 5 }
HudManager.DENSITIES = DENSITIES
HudManager.DENSITY_LABEL = DENSITY_LABEL
HudManager.LIMIT = LIMIT

--[2027-01-02 P0 分组限额: 总限额(LIMIT)之外再按"信息组"限一次, 防止同一类信息
-- (队伍/资源/辅助)互相挤爆, 也防止新增成组模块把核心推荐挤出信息带。
-- core 组只登记期望上限(3), 不做组内过滤 —— 信息带/施法条是当前决策必需信息,
-- 组限额不得挤掉核心; temp 模块(临时提示)照旧完全不参与限额, 与总限额口径一致。
-- 值按密度分表, 便于以后按密度单独调(现在三档同值)。
-- 2027-01-02 P2: 新增 target / aura 两组(各 1 格), 让"目标状态行"与"追踪光环行"
-- 互不挤占, 也不吃 core / party 的名额]
local GROUP_LIMIT_BASE = { core = 3, resource = 1, party = 2, aux = 1, target = 1, aura = 1 }
local GROUP_LIMIT = {}
for i = 1, #DENSITIES do
local t = {}
for k, v in pairs(GROUP_LIMIT_BASE) do t[k] = v end
GROUP_LIMIT[DENSITIES[i]] = t
end
HudManager.GROUP_LIMIT = GROUP_LIMIT
--[组限额查询: core 组与未登记的组返回 nil(=不做组内过滤, 只受总限额)]
local function groupCap(d, g)
if g == "core" then return nil end
local t = GROUP_LIMIT[d]
return t and t[g] or nil
end

--[动态场景采样周期: 只有"战斗中且信息带可见"才跑, 其余时刻采样帧自停(不高频 OnUpdate)]
local SAMPLE_INTERVAL = 0.5
--[临时提示最后 0.3s 淡出, 不做弹跳/闪烁]
local TEMP_FADE = 0.3
--[临时提示同时最多 2 条, 挤掉最旧的, 保证 P0 不堆成一堵墙]
local TEMP_MAX = 2

-- ============================================================
-- 2027-01-02 P2 状态策略(S0–S4, 见 contracts/ui_api.md §13):
--   调用方(模块注册)可以用 states 显式声明; 未声明的**已知内置模块**走下面这张默认表,
--   都没有的模块(例如冒烟里的临时测试模块)不受状态机影响 → 旧行为零变化。
--   语义: 表里 sN=false 表示"该状态下不显示"; 缺 s4 时按 false 处理(数据不可用一律不显示)。
--   S0 保留推荐与常驻项(推荐/施法条/职业资源), 只收起目标依赖与临时提示;
--   S2 突出决策相关的资源/光环/目标态; S3 只留触发模块(紧急提示层)。
--[实机修复(2027-01-02): S0 上一版连 hud.band 一起关掉, 脱战后信息带只剩背景、悬停唤回也是空面板
-- (用户反馈"HUD 完全找不到"). S0 的职责只是"收起目标依赖", 推荐本体属于常驻可见内容]
-- ============================================================
local STATE_DEFAULT = {
["hud.band"] = { s0 = true, s1 = true, s2 = true, s3 = false, s4 = false },
["hud.cast"] = { s0 = true, s1 = true, s2 = true, s3 = false, s4 = false },
["hud.resource"] = { s0 = true, s1 = true, s2 = true, s3 = false, s4 = false },
["hud.aux"] = { s0 = false, s1 = true, s2 = true, s3 = false, s4 = false },
["hud.party"] = { s0 = false, s1 = true, s2 = true, s3 = false, s4 = false },
["hud.target"] = { s0 = false, s1 = true, s2 = true, s3 = false, s4 = false },
["hud.aura"] = { s0 = false, s1 = false, s2 = true, s3 = false, s4 = false },
--[临时提示层是"战斗中"的紧急信息: S0(脱战)不显示, 战斗中四态都保留(它就是 S3 要突出的那个触发模块)]
["hud.temp"] = { s0 = false, s1 = true, s2 = true, s3 = true, s4 = true },
}
HudManager.STATE_DEFAULT = STATE_DEFAULT
HudManager.STATE_LABEL = { [0] = "S0", [1] = "S1", [2] = "S2", [3] = "S3", [4] = "S4" }

local stats = {
refreshes = 0, applies = 0, skipped = 0, layouts = 0, samples = 0,
errors = 0, tempPushes = 0, frames = 0, regions = 0, lastRefreshAt = 0,
}
HudManager.stats = stats

local function setting(k, def)
local d = _G.HuaGuDuoDB
local v = d and d[k]
if v == nil then return def end
return v
end

local function density()
local d = setting("hudDensity", "minimal")
if d ~= "minimal" and d ~= "standard" and d ~= "assist" then return "minimal" end
return d
end
HudManager.density = density
local function autoAdapt() return setting("hudAutoAdapt", true) ~= false end
HudManager.autoAdapt = autoAdapt
--[循环切换密度(设置页按钮用): 极简→标准→辅助→极简, 只改显示组合, 不改推荐]
function HudManager.cycleDensity()
local cur = density()
local idx = 1
for i = 1, #DENSITIES do if DENSITIES[i] == cur then idx = i end end
local nxt = DENSITIES[idx % #DENSITIES + 1]
if _G.HuaGuDuoDB then _G.HuaGuDuoDB.hudDensity = nxt end
HudManager.refresh(true)
return nxt
end

-- ============================================================
-- 宿主(信息带主面板) + 可见性
-- ============================================================
local host = nil
local hudShown = true
local suspended = false
local auxLine, tempLine
local modules, order = {}, {}

function HudManager.attach(frame)
if not frame then return nil end
if host == frame then return host end
host = frame
stats.frames = stats.frames + 1
HudManager.layout()
HudManager.refresh(true)
return host
end
HudManager.host = function() return host end
HudManager.hudShown = function() return hudShown end
HudManager.isSuspended = function() return suspended end

--[2027-01-02 P2-fix(D1): 宿主面板的显隐只有这一个出口(可见性层).
-- P2 的状态策略只决定"面板里显示哪些内容/模块", 任何状态都不许直接 panel:Hide():
-- 否则 S0 的施法条/职业资源、S3 的紧急提示、S4 的其余模块会跟着整块消失,
-- 而且脱战渐隐后悬停也唤不回来(alpha 拉到 1 但父面板仍是 hidden)]
local function applyHostVisible(vis)
if not host then return false end
vis = vis and true or false
if vis then
if not host:IsShown() then host:Show() end
elseif host:IsShown() then
host:Hide()
end
return vis
end
HudManager.applyHostVisible = applyHostVisible

--[基础可见性(总开关/技能带/hideHud 三者取与)由 UI.applyHudVisibility 计算后送进来;
-- 只有变化时才重算, 所以 0.05s 的调用不会造成空转]
function HudManager.setHudShown(v)
v = v and true or false
if v == hudShown then return false end
hudShown = v
HudManager.refresh(true)
return true
end

-- ============================================================
-- 模块注册
-- ============================================================
local function normalizeDensityList(list)
local set = {}
if type(list) ~= "table" then
for i = 1, #DENSITIES do set[DENSITIES[i]] = true end
return set
end
for i = 1, #list do
if DENSITY_LABEL[list[i]] then set[list[i]] = true end
end
return set
end

local errFP = {}
local function safeCall(m, what, fn, ...)
if type(fn) ~= "function" then return true end
local ok, err = pcall(fn, ...)
if ok then return true end
stats.errors = stats.errors + 1
m.errors = (m.errors or 0) + 1
HudManager.lastError = tostring(err)
local fp = m.id .. ":" .. what
local now = (type(GetTime) == "function" and GetTime()) or 0
if not errFP[fp] or (now - errFP[fp]) > 10 then
errFP[fp] = now
print("花咕朵[HUD] 模块 " .. m.id .. " " .. what .. " 出错(已隔离, 不影响推荐): " .. tostring(err))
end
m.shown = false
return false
end

function HudManager.register(id, def)
if type(id) ~= "string" or id == "" then return false end
if type(def) ~= "table" then return false end
if modules[id] then return false end
if type(def.Show) ~= "function" or type(def.Hide) ~= "function" then return false end
local m = {
id = id,
priority = tonumber(def.priority) or P2,
densities = normalizeDensityList(def.densities),
category = def.category or "misc",
--[2027-01-02 P0: 分组限额用的组名; 注册方可用 displayGroup 显式指定,
-- 否则沿用 category(旧注册不写 displayGroup 也不会掉到 misc)]
group = def.displayGroup or def.category or "misc",
--[2027-01-02 P2: 状态策略与能力门(都可缺省).
-- states: { s0..s4 = true/false }, 缺省走 STATE_DEFAULT[id]
-- caps:   { "UnitHealth", ... }, 任一不可用 → 本模块进 S4(隐藏 + 标记, 不显示 0/陈旧值)]
states = type(def.states) == "table" and def.states or nil,
caps = type(def.caps) == "table" and def.caps or nil,
desc = def.desc,
Ensure = def.Ensure, Show = def.Show, Hide = def.Hide,
Layout = def.Layout, Refresh = def.Refresh,
cond = def.cond, autoCond = def.autoCond,
temp = def.temp == true,
shown = false, ensured = false, errors = 0, seq = (#order + 1),
}
modules[id] = m
order[#order + 1] = m
table.sort(order, function(a, b)
if a.priority ~= b.priority then return a.priority < b.priority end
return a.seq < b.seq
end)
return true
end
HudManager.modules = modules
function HudManager.get(id) return modules[id] end
function HudManager.count() return #order end
--[模块顺序(P0→P3, 同级按注册顺序): 排序/限额规则的只读审计口]
function HudManager.orderedIds()
local out = {}
for i = 1, #order do out[i] = order[i].id end
return out
end
function HudManager.activeCount() return #(HudManager.active or {}) end

-- ============================================================
-- 临时提示层(P0/P1/P3): 贴在信息带上方, 随信息带出现, 到期自动淡出, 不常驻
-- ============================================================
local tempQueue = {}
local tempTicker

local function bestTemp()
local best = nil
for i = 1, #tempQueue do
local q = tempQueue[i]
if not best or (q.priority or P0) < (best.priority or P0) then best = q end
end
return best
end
HudManager.bestTemp = bestTemp
function HudManager.tempCount() return #tempQueue end
--[审计口: 临时提示/辅助信息的当前文案与可见性(冒烟断言用, 不参与业务)]
function HudManager.tempText() return tempLine and tempLine:GetText() or nil end
--[2026-12-30 P0-01 审计口: 临时提示层当前 alpha(离线断言"危险期间不闪"用, 不参与业务)]
function HudManager.tempAlpha() return tempLine and tempLine:GetAlpha() or nil end
function HudManager.auxText() return auxLine and auxLine:GetText() or nil end
function HudManager.auxShown() return (auxLine and auxLine:IsShown()) and true or false end
--[P2-fix(D1) 审计口: 临时提示行本身(判断"父面板可见 + 该行 IsShown"两个条件都成立才算真的看得见)]
function HudManager.tempRow() return tempLine end
function HudManager.tempKeys()
local out = {}
for i = 1, #tempQueue do out[i] = tempQueue[i].key end
return out
end

local function ensureTemp()
if tempLine or not host then return tempLine end
tempLine = host:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
stats.regions = stats.regions + 1
tempLine:SetJustifyH("CENTER")
tempLine:SetShadowColor(0, 0, 0, 0.9)
tempLine:SetShadowOffset(1, -1)
tempLine:Hide()
HudManager.layout()
return tempLine
end

local function ensureAux()
if auxLine or not host then return auxLine end
auxLine = host:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
stats.regions = stats.regions + 1
auxLine:SetJustifyH("CENTER")
auxLine:SetShadowColor(0, 0, 0, 0.9)
auxLine:SetShadowOffset(1, -1)
auxLine:SetTextColor(0.70, 0.74, 0.80)
auxLine:Hide()
HudManager.layout()
return auxLine
end

--[辅助信息(P2)文案: 只用可靠场景量, 不写会连续变化的数字(避免高频刷新);
-- 拿不到的数据直接不写, 不猜]
local function buildAuxText(sc)
local parts = {}
if sc.groupKind == "raid" then parts[#parts + 1] = "团队" .. tostring(sc.groupSize)
elseif sc.groupKind == "party" then parts[#parts + 1] = "小队" .. tostring(sc.groupSize) end
if sc.multiCount and sc.multiCount > 1 then parts[#parts + 1] = "多目标 " .. tostring(sc.multiCount) end
if sc.moving == true then parts[#parts + 1] = "移动中" end
if sc.danger then parts[#parts + 1] = "血量偏低" end
if #parts == 0 then return nil end
return table.concat(parts, " · ")
end
HudManager.buildAuxText = buildAuxText

--[2026-12-30 P0-01 低血量闪烁修复: 新增 sticky(条件维持型)临时提示.
-- 原实现里"血量偏低"每拍 addTemp 都把 expireAt 顺延一次, 而 tickTemps 又按到期时间在最后
-- 0.3s 淡出, 顺延与淡出互相追赶 → alpha 1.000→0.667→1.000 每约 1.2s 闪一次.
-- sticky 条目没有到期时间、不参与淡出, 只在条件消失时由 updateP0 removeTemp 掉,
-- 危险持续期间 alpha 恒为 1(稳定 P0); 一次性提示(目标死亡/P3 诊断)仍按 duration 到期]
local function addTemp(key, text, priority, duration, sticky)
if type(key) ~= "string" or type(text) ~= "string" or text == "" then return false end
priority = tonumber(priority) or P0
duration = tonumber(duration) or 2.5
sticky = sticky == true
local now = GetTime()
local expireAt = (not sticky) and (now + duration) or nil
for i = 1, #tempQueue do
if tempQueue[i].key == key then
tempQueue[i].text = text
tempQueue[i].priority = priority
tempQueue[i].sticky = sticky
tempQueue[i].expireAt = expireAt
stats.tempPushes = stats.tempPushes + 1
return true
end
end
tempQueue[#tempQueue + 1] = { key = key, text = text, priority = priority, expireAt = expireAt, sticky = sticky }
if #tempQueue > TEMP_MAX then
--[淘汰口径: sticky 条件维持条目不被挤掉; 其余按"优先级最低(P3→P0)优先淘汰, 同级淘汰最旧",
-- 保证一条 P3 诊断不会把 P0 临时提示顶掉]
local drop, dropP = nil, nil
for i = 1, #tempQueue do
local q = tempQueue[i]
if not q.sticky then
local p = tonumber(q.priority) or P0
if not drop or p > dropP then drop, dropP = i, p end
end
end
table.remove(tempQueue, drop or 1)
end
stats.tempPushes = stats.tempPushes + 1
return true
end

local function removeTemp(key)
local removed = false
for i = #tempQueue, 1, -1 do
if key == nil or tempQueue[i].key == key then
table.remove(tempQueue, i)
removed = true
end
end
return removed
end

local function tickTemps()
local now = GetTime()
local changed = false
for i = #tempQueue, 1, -1 do
local q = tempQueue[i]
--[2026-12-30 P0-01: sticky(条件维持)条目不按时间到期, 否则"危险持续"会被误判成"提示到期"]
if not q.sticky and now >= (q.expireAt or 0) then
table.remove(tempQueue, i)
changed = true
end
end
if tempLine then
local q = bestTemp()
if q then
if q.sticky then
--[条件维持型: 危险没解除就一直稳定 P0, 不做淡出/跳亮]
tempLine:SetAlpha(1)
else
local left = (q.expireAt or 0) - now
if left < TEMP_FADE then tempLine:SetAlpha(math.max(0, left / TEMP_FADE))
else tempLine:SetAlpha(1) end
end
else
tempLine:SetAlpha(1)
end
end
if #tempQueue == 0 and tempTicker then tempTicker:Hide() end
if changed then HudManager.refresh(true) end
return #tempQueue
end
--[测试/诊断口: 驱动一次临时提示到期检查(与采样帧同一实现)]
HudManager.tick = tickTemps

local function ensureTempTicker()
if tempTicker then return tempTicker end
tempTicker = CreateFrame("Frame")
stats.frames = stats.frames + 1
tempTicker:SetScript("OnUpdate", function() tickTemps() end)
tempTicker:Hide()
return tempTicker
end

function HudManager.push(key, text, priority, duration)
local ok = addTemp(key, text, priority, duration)
if not ok then return false end
ensureTempTicker()
if tempTicker and #tempQueue > 0 then tempTicker:Show() end
HudManager.refresh(true)
return true
end
function HudManager.clearTemp(key)
local removed = removeTemp(key)
if removed then HudManager.refresh(true) end
return removed
end
HudManager.clearAllTemp = function() removeTemp(nil) HudManager.refresh(true) end

-- ============================================================
-- 动态采样帧(场景 ticker): 仅"战斗中 + 信息带可见"时运行, 其余时刻自停
-- ============================================================
local ticker, tickAcc = nil, 0
local function ensureTicker()
if ticker then return ticker end
ticker = CreateFrame("Frame")
stats.frames = stats.frames + 1
ticker:SetScript("OnUpdate", function(_, dt)
tickAcc = tickAcc + (dt or 0)
if tickAcc < SAMPLE_INTERVAL then return end
tickAcc = 0
stats.samples = stats.samples + 1
if suspended or not host or not host:IsShown() then
HudManager.stopTicker()
return
end
--[多目标/移动/危险没有事件, 只能低频采样; sample 内部变化时才回调 refresh]
HudData.sample(true)
end)
ticker:Hide()
return ticker
end
function HudManager.startTicker()
if host then ensureTicker():Show() end
end
function HudManager.stopTicker()
if ticker then ticker:Hide() end
tickAcc = 0
end
function HudManager.tickerActive() return (ticker and ticker:IsShown()) and true or false end
--[测试/诊断口: 手动推进一次采样(等价采样帧到点)]
HudManager.sampleTick = function()
stats.samples = stats.samples + 1
if not suspended and host and host:IsShown() then HudData.sample(true) end
end

-- ============================================================
-- 刷新: 只有"密度/自动适配/场景/基础可见性/临时提示"变化时才重算, 否则直接跳过
-- ============================================================
local activeIds = {}
HudManager.active = activeIds
local lastSig = nil
local lastTargetDead = false

local function tempSig()
local q = bestTemp()
return tostring(#tempQueue) .. "/" .. (q and q.key or "-") .. "/" .. (q and q.text or "-")
end

local function sceneSig(sc, d, auto, level)
return table.concat({
d, auto and "1" or "0", hudShown and "1" or "0",
sc.combat and "1" or "0",
sc.combatKnown == false and "0" or "1",
sc.hasTarget and "1" or "0",
sc.hostileTarget and "1" or "0",
sc.targetDead and "1" or "0",
sc.dead and "1" or "0",
sc.groupKind or "-",
tostring(sc.groupSize or 0),
sc.multi and "1" or "0",
tostring(sc.multiCount == nil and "-" or sc.multiCount),
sc.moving == nil and "-" or (sc.moving and "1" or "0"),
sc.danger and "1" or "0",
tostring(sc.encounter and 1 or 0),
tostring(level or 0),
tostring(sc.auraHits == nil and "-" or sc.auraHits),
--[P2: 目标行/光环行是逐条文本, 用"快照版本号"判断要不要重绘, 不逐帧比字符串]
tostring(sc.unitRev or 0),
tempSig(),
}, "|")
end

--[P0 内置规则: 只用可靠量. 目标死亡=一次性提示; 血量危险=条件维持(解除立即清)]
local function updateP0(sc)
if sc.targetDead and not lastTargetDead then
addTemp("target_dead", "目标已死亡", P0, 2.5)
end
lastTargetDead = sc.targetDead and true or false
if sc.combat and sc.danger then
--[2026-12-30 P0-01: 危险是"条件维持"而不是"一次性事件" —— sticky 条目不设到期时间,
-- 不再每拍顺延 expireAt, 危险持续期间稳定 P0(alpha 恒 1), 解除时立即移除]
addTemp("danger", "血量偏低", P0, nil, true)
else
removeTemp("danger")
end
if tempTicker and #tempQueue > 0 then tempTicker:Show() end
end

local function condOk(m, fn, sc, ctx, kind)
if type(fn) ~= "function" then return true end
local ok, v = pcall(fn, sc, ctx)
if not ok then
stats.errors = stats.errors + 1
m.errors = (m.errors or 0) + 1
HudManager.lastError = tostring(v)
local fp = m.id .. ":" .. kind
local now = (type(GetTime) == "function" and GetTime()) or 0
if not errFP[fp] or (now - errFP[fp]) > 10 then
errFP[fp] = now
print("花咕朵[HUD] 模块 " .. m.id .. " " .. kind .. " 判定出错(已隔离): " .. tostring(v))
end
return false
end
return v and true or false
end

--[2027-01-02 P2 能力门: 模块声明的 caps 任一不可用 → 进 S4(隐藏 + 标记).
-- 结论只读 HudData.capabilities 的同一份缓存, 不在调度层重复探测]
local function capsOk(m)
	local list = m.caps
	if type(list) ~= "table" or #list == 0 then return true, nil end
	local HD = HuaGuDuo.HudData
	if type(HD) ~= "table" or type(HD.capabilities) ~= "function" then return false, list[1] end
	local okc, caps = pcall(HD.capabilities)
	if not okc or type(caps) ~= "table" then return false, list[1] end
	for i = 1, #list do
		if caps[list[i]] ~= true then return false, list[i] end
	end
	return true, nil
end
HudManager.capsOk = capsOk

--[状态策略: 模块显式声明的优先, 否则用已知内置模块的默认表, 都没有 = 不受状态机影响]
local function policyOf(m)
	if type(m.states) == "table" then return m.states end
	return STATE_DEFAULT[m.id] or nil
end
HudManager.policyOf = policyOf
local function stateAllowed(m, level)
	local p = policyOf(m)
	if not p then return true end
	if level >= 4 then return p.s4 == true end
	return p["s" .. tostring(level)] == true
end
HudManager.stateAllowed = stateAllowed


--[状态档位(只读 HudData 的唯一真源); 调度层不自己算状态]
local function levelNow()
	local HD = HuaGuDuo.HudData
	local st = HD and HD.stateRef
	if type(st) ~= "table" then return 0, "-" end
	return tonumber(st.level) or 0, tostring(st.code or "-")
end
HudManager.levelNow = levelNow

--[2027-01-02 P3 模块独立开关: 配置层(db.hudModules)显式关闭的模块直接不进活跃集合.
-- 只查显式 false(未登记 = 不受影响), 查询口归 Core/HudProfile, 调度层不重复解释存档结构]
local function switchOff(id)
	local HP = HuaGuDuo.HudProfile
	if not (type(HP) == "table" and type(HP.moduleSwitch) == "function") then return false end
	local ok, v = pcall(HP.moduleSwitch, id)
	return ok and v == false
end
HudManager.switchOff = switchOff

--[R1(D1 修复补漏): 推荐内容"能不能画"的唯一回答口, 供 UI 的 0.05s 显示循环(bandApply)查询.
-- 为什么需要它: updateDisplay 每拍都直接调 bandApply, 不问状态的话会把 S3/暂停时刚清掉的槽位
-- 按 Executor 当前推荐重绘回来(S3 会与"血量偏低"并列). S0 不在此列 —— 实机修复后 S0 照常画推荐.
-- 这里只做只读判断(一次表查找 + 一次状态查询), 不改状态、不采样]
--[P3 合流: 显式模块关闭是最高优先级 —— 它必须先于能力门/状态门/重绘门回答 false,
-- 否则"用户在设置里关掉推荐信息带"会被重绘门按 Executor 推荐重新画回来]
function HudManager.bandContentAllowed()
	if switchOff("hud.band") then return false end
	if suspended or not hudShown then return false end
	local m = modules["hud.band"]
	if not m then return true end
	local level = levelNow()
	if not stateAllowed(m, level) then return false end
	if not (capsOk(m)) then return false end
	return true
end

--[审计口: 当前状态下该模块被"状态策略/能力门"挡住的原因(S4 / S0..S3); 未被挡 = nil]
function HudManager.stateOf(id)
	local m = modules[id]
	if not m then return nil end
	return m.stateTag
end
--[审计口: 模块的"生效条件"(密度 + 状态策略 + 能力 + cond + 场景条件 的全集).
-- 返回 ok, reason(reason=UnitHealth 这类能力名表示 S4)]
function HudManager.effectiveCond(id)
	local m = modules[id]
	if not m then return false, "nil" end
	local sc = HudData.sceneRef or {}
	local level, code = levelNow()
	local ctx = { density = density(), auto = autoAdapt(), scene = sc,
		suspended = (not hudShown) or (sc.dead == true), level = level, state = code, s4 = false }
	if not m.densities[density()] then return false, "density" end
	if switchOff(m.id) then return false, "switch" end
	local okCap, which = capsOk(m)
	if not okCap then return false, which end
	if not stateAllowed(m, level) then return false, "S" .. tostring(level) end
	if not condOk(m, m.cond, sc, ctx, "条件") then return false, "cond" end
	if ctx.auto and not condOk(m, m.autoCond, sc, ctx, "场景") then return false, "autoCond" end
	return true, nil
end

function HudManager.refresh(force)
stats.refreshes = stats.refreshes + 1
stats.lastRefreshAt = (type(GetTime) == "function" and GetTime()) or 0
local sc = HudData.sceneRef or {}
local d = density()
local auto = autoAdapt()
local level, code = levelNow()
updateP0(sc)
suspended = (not hudShown) or (sc.dead == true)
--[2027-01-02 P2-fix(D1): 面板显隐先于"签名早退"落到帧上 —— 显隐与场景签名无关
-- (hideHud/生死/暂停都会变), 漏在早退后面就会"状态对了但面板还是上一拍的显隐"]
applyHostVisible(not suspended)
--[2027-01-02 P2: 单位事件只在"HUD 可见 + 未暂停"时注册, 隐藏/死亡即注销(不空转)]
if type(HudData.setUnitEvents) == "function" then
HudData.setUnitEvents((not suspended) and hudShown)
end
local sig = sceneSig(sc, d, auto, level)
if not force and sig == lastSig then
stats.skipped = stats.skipped + 1
return false
end
lastSig = sig
local ctx = { density = d, auto = auto, scene = sc, suspended = suspended, level = level, state = code, s4 = false }
if suspended then
--[暂停(隐藏/死亡): 全部 Hide, 不跑任何模块计算, 也不采动态量 —— 隐藏不空转.
-- 暂停时整条 HUD 都不可见, 淡出没有意义, 直接清空(避免留下"看不见但还在"的旧文本)]
local sctx = { density = d, auto = auto, scene = sc, suspended = true,
level = level, state = code, s4 = false, hideBy = "suspend" }
for i = 1, #order do
local m = order[i]
if m.shown then safeCall(m, "Hide", m.Hide, sctx) end
m.shown = false
m.stateTag = nil
end
activeIds = {}
HudManager.active = activeIds
HudManager.s4List = {}
HudManager.stopTicker()
if tempTicker then tempTicker:Hide() end
return true
end
for i = #activeIds, 1, -1 do activeIds[i] = nil end
local used = 0
--[2027-01-02 P0: 分组占用(只算常驻模块; temp 不计, 与总限额口径一致)]
local usedGroup = {}
--[2027-01-02 P2: S2(需关注)下"影响当前决策的模块"不被总限额挤掉(只突出决策信息);
-- S3 只剩触发模块, 天然在限额内。其它状态沿用原限额口径]
local limit = LIMIT[d] or 3
if level == 2 then
local n = 0
for i = 1, #order do
local m = order[i]
if not m.temp and m.densities[d] and stateAllowed(m, level) then n = n + 1 end
end
if n > limit then limit = n end
end
local s4Seen = {}
for i = 1, #order do
local m = order[i]
local active = m.densities[d] and true or false
local tag = nil
local capWhich = nil
--[P3: 模块独立开关先于能力门/状态门生效(用户显式关闭 = 最高优先级)]
if active and switchOff(m.id) then active = false tag = "off" end
if active then
local okCap, which = capsOk(m)
if not okCap then
active = false
tag = HudManager.STATE_LABEL[4]
capWhich = which
s4Seen[#s4Seen + 1] = m.id .. "(" .. tostring(which) .. ")"
elseif not stateAllowed(m, level) then
active = false
tag = "S" .. tostring(level)
end
end
if active then active = condOk(m, m.cond, sc, ctx, "条件") end
if active and auto then active = condOk(m, m.autoCond, sc, ctx, "场景") end
if active and not m.temp then
--[先看总限额, 再看组限额: 总限额满即止, 组限额满则该组后续模块不再进(先到先得, 同级按注册序)]
if used >= limit then
active = false
else
local g = m.group or "misc"
local cap = groupCap(d, g)
if cap and (usedGroup[g] or 0) >= cap then active = false end
end
end
m.stateTag = (not active) and tag or nil
m.stateReason = capWhich
if active then
if m.Ensure and not m.ensured then m.ensured = safeCall(m, "Ensure", m.Ensure, ctx) end
if not m.shown then
if safeCall(m, "Show", m.Show, ctx) then
m.shown = true
stats.applies = stats.applies + 1
end
elseif m.Refresh then
safeCall(m, "Refresh", m.Refresh, ctx)
end
if m.shown then
activeIds[#activeIds + 1] = m.id
if not m.temp then
used = used + 1
local g = m.group or "misc"
usedGroup[g] = (usedGroup[g] or 0) + 1
end
end
elseif m.shown then
--[S4 的退出要"立即清空"而不是淡出: 淡出期间还挂着旧数值就是"显示陈旧值";
-- 内容消失(cond 不成立, 如光环没了/目标没了)同理必须立即清空; 只有"状态切换"
-- (S2→S1/S0)才淡出, 这样观感平滑但不会显示不该存在的数值]
local hctx = { density = d, auto = auto, scene = sc, suspended = suspended,
level = level, state = code, s4 = false,
hideBy = capWhich and "s4" or (tag == nil and "cond" or "state") }
if capWhich then hctx.s4 = true end
safeCall(m, "Hide", m.Hide, hctx)
m.shown = false
stats.applies = stats.applies + 1
end
end
--[2027-01-02 P2-fix(D1): 这里原本补了一次"幂等 Hide"来收掉空面板, 实际调用的是 panel:Hide()
-- (把面板里的常驻项一起藏了). 面板显隐已由上方 applyHostVisible 统一负责, 此处不再动面板]
HudManager.s4List = s4Seen
if sc.combat then HudManager.startTicker() else HudManager.stopTicker() end
return true
end

--[场景变化/推荐变化(供 UI 调用): 推荐变化只在辅助密度下推一条 P3 诊断摘要, 3s 自动消退]
function HudManager.onScene(fn)
return HudData.onChange(fn)
end
function HudManager.onRecommendationChanged()
if density() ~= "assist" then return false end
local r = HudData.recommend()
if not r.id or r.isNoop or not r.name then return false end
local text = "诊断: " .. tostring(r.name) ..
" · 已释放" .. tostring(r.history or 0) .. " · 后继" .. tostring(r.chain or 0)
HudManager.push("diag", text, P3, 3)
return true
end

--[布局: 字号随缩放, 临时/辅助两层贴在信息带上方(不遮中心区、不新增大底板)]
function HudManager.layout()
stats.layouts = stats.layouts + 1
if not host then return end
local scale = (type(_G.HuaGuDuoDB) == "table" and tonumber(_G.HuaGuDuoDB.scale)) or 1
local pt = math.max(9, math.floor(10 * scale + 0.5))
local function setPt(fs)
if not fs then return end
local font, _, flags = fs:GetFont()
if font then fs:SetFont(font, pt, flags) end
end
setPt(auxLine)
setPt(tempLine)
local w = host.GetWidth and (host:GetWidth() or 200) or 200
if auxLine then
auxLine:ClearAllPoints()
auxLine:SetPoint("BOTTOM", host, "TOP", 0, 3)
auxLine:SetWidth(math.max(120, w * 1.6))
end
if tempLine then
tempLine:ClearAllPoints()
if auxLine and auxLine:IsShown() then
tempLine:SetPoint("BOTTOM", auxLine, "TOP", 0, 2)
else
tempLine:SetPoint("BOTTOM", host, "TOP", 0, 3)
end
tempLine:SetWidth(math.max(160, w * 1.8))
end
for i = 1, #order do
local m = order[i]
if m.Layout and m.shown then safeCall(m, "Layout", m.Layout) end
end
end

-- ============================================================
-- 内置模块: 辅助信息(P2) 与 临时提示(P0/P3). 信息带/资源/施法条由 UI.lua 注册
-- ============================================================
HudManager.register("hud.aux", {
priority = P2, category = "status", desc = "关键状态一行(队伍规模/多目标/移动/危险)",
--[2027-01-02 P0: 显式归到 aux 组(组限额 aux=1, 与 P2 辅助信息的定位一致)]
displayGroup = "aux",
densities = { "standard", "assist" },
Ensure = function() ensureAux() end,
cond = function() return hudShown and host ~= nil end,
autoCond = function(sc) return sc.combat and sc.hostileTarget and buildAuxText(sc) ~= nil end,
Show = function()
local fs = ensureAux()
if not fs then return end
fs:SetText(buildAuxText(HudData.sceneRef) or "")
fs:Show()
HudManager.layout()
end,
Refresh = function()
local fs = ensureAux()
if not fs then return end
fs:SetText(buildAuxText(HudData.sceneRef) or "")
end,
Hide = function() if auxLine then auxLine:Hide() end end,
})

HudManager.register("hud.temp", {
priority = P0, category = "alert", desc = "临时提示层(P0/P3, 自动消退, 不常驻)",
temp = true,
Ensure = function() ensureTemp() end,
cond = function() return hudShown and host ~= nil and #tempQueue > 0 end,
Show = function()
local fs = ensureTemp()
local q = bestTemp()
if not fs or not q then return end
fs:SetText(q.text)
if (q.priority or P0) <= P0 then
fs:SetTextColor(1, 0.38, 0.32)
else
fs:SetTextColor(0.72, 0.76, 0.80)
end
fs:SetAlpha(1)
fs:Show()
HudManager.layout()
end,
Refresh = function()
local fs = ensureTemp()
local q = bestTemp()
if not fs or not q then return end
fs:SetText(q.text)
end,
Hide = function() if tempLine then tempLine:Hide() end end,
})

--[数据层变化 → 调度层重算(去抖后才会回调, 不构成高频刷新)]
HudData.onChange(function() HudManager.refresh(false) end)

--[2027-01-02 P0: 各组当前占用/限额, 固定顺序与固定格式(core=2/3 resource=1/1 ...),
-- 供 /hgd hudstats 阅读与离线断言正则解析; 数据来自活跃模块列表, 不另存一份计数]
--[P2: target / aura 两组追加在末尾(既有四组的顺序与格式不变, 旧断言的正则照旧可解析)]
local GROUP_ORDER = { "core", "resource", "party", "aux", "target", "aura" }
local function groupReport()
local counts = {}
for i = 1, #activeIds do
local m = modules[activeIds[i]]
if m and not m.temp then
local g = m.group or "misc"
counts[g] = (counts[g] or 0) + 1
end
end
local capT = GROUP_LIMIT[density()] or {}
local parts = {}
for i = 1, #GROUP_ORDER do
local g = GROUP_ORDER[i]
parts[#parts + 1] = string.format("%s=%d/%d", g, counts[g] or 0, capT[g] or 0)
end
if counts.misc then parts[#parts + 1] = string.format("misc=%d/-", counts.misc) end
return table.concat(parts, " ") .. "(临时提示不计)"
end

--[诊断汇总: /hgd hudstats 直接打印; 冒烟读同一个函数做断言]
function HudManager.report()
local sc = HudData.sceneRef or {}
local caps = HudData.capabilities and HudData.capabilities() or {}
local function yn(v) if v == nil then return "未知" end return v and "是" or "否" end
local function cap(v) return v and "有" or "无" end
local lines = {}
lines[#lines + 1] = string.format("花咕朵[HUD] 密度=%s(%s) 自动适配=%s 信息带可见=%s 暂停=%s",
DENSITY_LABEL[density()], density(), autoAdapt() and "开" or "关", hudShown and "是" or "否", suspended and "是" or "否")
lines[#lines + 1] = string.format("   场景: 战斗=%s 目标=%s(可攻击=%s 已死=%s) 队伍=%s(%d) 多目标=%s 移动=%s 危险=%s 首领战=%s",
sc.combat and "是" or "否", sc.hasTarget and "有" or "无",
sc.hostileTarget and "是" or "否", sc.targetDead and "是" or "否",
tostring(sc.groupKind or "-"), tonumber(sc.groupSize) or 0,
(sc.multiCount and tostring(sc.multiCount)) or "未知",
yn(sc.moving), sc.danger and "是" or "否", sc.encounter and "是" or "否")
lines[#lines + 1] = string.format("   刷新=%d 应用=%d 跳过=%d 布局=%d 采样=%d 临时提示=%d 错误=%d",
stats.refreshes, stats.applies, stats.skipped, stats.layouts, stats.samples, stats.tempPushes, stats.errors)
local ids = {}
for i = 1, #activeIds do ids[i] = activeIds[i] end
lines[#lines + 1] = string.format("   活跃模块=%d [%s] 注册=%d Frame=%d 文本区域=%d 采样帧=%s 限额=%d",
#ids, table.concat(ids, ", "), #order, stats.frames, stats.regions,
HudManager.tickerActive() and "运行" or "停止", LIMIT[density()] or 3)
lines[#lines + 1] = "   分组=" .. groupReport()
--[2027-01-02 P2: 状态机读数(S0–S4 + 单位事件 + S4 模块清单), 供实机排查"为什么这块没显示"]
do
local lv, code = levelNow()
local s4 = HudManager.s4List
lines[#lines + 1] = string.format("   状态=%s(%s) 单位事件=%s 合并=%s 快照版=%d S4=%s",
HudManager.STATE_LABEL[lv] or "S?",
tostring(code),
(type(HudData.unitEventsOn) == "function" and HudData.unitEventsOn()) and "注册" or "注销",
(type(HudData.mergeActive) == "function" and HudData.mergeActive()) and "等窗口" or "空闲",
tonumber(sc.unitRev) or 0,
(type(s4) == "table" and #s4 > 0) and table.concat(s4, ",") or "无")
local HP = HuaGuDuo.HudPanels
if HP and type(HP.report) == "function" then
local okr, line = pcall(HP.report)
if okr and type(line) == "string" then lines[#lines + 1] = line end
end
end
lines[#lines + 1] = string.format("   接口: InCombatLockdown=%s 组队人数=%s 移动=%s 多目标=%s 生命=%s 首领战=%s",
cap(caps.InCombatLockdown), cap(caps.GetNumGroupMembers or caps.GetNumPartyMembers),
cap(caps.GetUnitSpeed or caps.engineIsMoving), cap(caps.engineAOECount),
cap(caps.engineTargetHpPct), cap(caps.engineInEncounter))
return lines
end

return HudManager
