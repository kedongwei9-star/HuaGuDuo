

--==================================================================================
-- 【施法内核·禁区 / DO NOT TOUCH】 2026-11-23(真机施法已验证正常)
-- 以下释放层与本客户端安全模型强耦合, 任何重构/优化/自动化工具(含AI)都不得改动,
-- 否则会重现 "Call failed(本次点击失效)" / "亮着按不出" / "放旧技能" 等问题:
--  1. bindMsgr 的 A 槽必须保留: if fA then fA:SetAttribute("spell", 6603) end
--     —— 它是 GAP 计数唯一驱动源; 删除→GAP 恒 0→选位退化到位置1.
--  2. 靶帧 disarm(f:SetScript("OnAttributeChanged"/"OnHide"/"OnShow", nil)) 必须无条件执行,
--     严禁加 InCombatLockdown() 守卫 —— 4.4 在战斗内无条件 disarm 且稳定, 守卫会废掉 GAP 选位.
--  3. 严禁恢复"直投"(directDispatch/directSafe), 严禁任何 header:Execute 从普通Lua回写受保护帧
--     (CastBtn) —— 真机战斗内 taint abort, pcall 拦不住 → 冒泡成 "Call failed" 使整次点击失效.
--  4. chanSend 必须保持 4.4 单一释放逻辑: 只做 "判定→靶帧disarm→markDeleted";
--     不做回写/可见优先/兜底直投.
--  5. 写按钮的唯一路径是 bindMsgr 的 GAP 扫掠 + HEADER:Run(bindAction)(受信任片段内);
--     严禁改回 "OnUpdate/OnAttributeChanged 由普通Lua主动武装受保护帧".
--  6. 决策层(updateRecommend / APL_* / Engine)可正常调优; 上述 1-5 属禁区.
--==================================================================================
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.Executor then return HuaGuDuo.Executor end

local Engine = HuaGuDuo.Engine
local APL = HuaGuDuo.APL
--[M1 兼容层: 充能/物品CD等"有没有某接口"的判定统一走 Core/Compat, 本文件不再探测命名空间]
local Compat = HuaGuDuo.Compat

if not (Engine and Engine.enabled) then
HuaGuDuo.Executor = { enabled = false }
return HuaGuDuo.Executor
end

local Executor = {}
Executor.enabled = true
--[2026-10-20 H3修复: 信道名去特征化(diag会打印该串), 仅改显示值无逻辑变化]
Executor.chan = "msgr_queue重置信道"
Executor.lastSpellID = 0
Executor.lastMacro = ""
Executor.lastIcon = nil
--[2026-11-12 CD显示: 当前推荐若是饰品/手套/物品行, 记录槽位供UI读物品冷却与物品名]
Executor.lastItemSlot = nil
--[2026-11-13 零失败: 魔改客户端读不到CD、但服务器确有CD的技能(秒). 由成功施放事件自跟踪]
Executor.SERVER_CD = {
[1298728] = 10,   -- 祈求圣光
[16190] = 300,    -- 法力之潮图腾
}
--[2026-11-13 零失败: 合成宏行按名称封锁(施放事件可能上报合成ID而非真实法术ID)]
Executor.SERVER_CD_NAME = {
["祈求圣光"] = 10,
["法力之潮图腾"] = 300,
}
Executor.history = {}
Executor.timer = 0
Executor.lastClickPos = 0
Executor.lastGAP = 0
Executor.castLog = {}
Executor.castTimes = {}
Executor.cbErrors = 0 --[2026-10-16 影子双跑Callback错误总数, cbErrReport内递增]

Executor.lastCastTrackers = {}
function Executor.registerLastCast(spellId, tbl, field)
if spellId and spellId > 0 and tbl and field then
local rec = { tbl = tbl, field = field }
Executor.lastCastTrackers[spellId] = rec
--[2026-11-16 重编号/不同rank: 施法事件(CLEU)上报的是角色实际已学ID, 而APL注册的是原ID;
-- 只按原ID登记会导致"上次施放目标"永远不更新(治疗系按上次目标去重的逻辑失效).
-- 同一份记录同时挂到名称桥解析出的已学ID上, 两条路径都能命中]
local rid = Engine and Engine.resolveID and Engine.resolveID(spellId)
if rid and rid ~= spellId then Executor.lastCastTrackers[rid] = rec end
--[2026-11-16 名称索引: 注册时机早于名称桥就绪(resolveID为nil)时, 上面那条按ID的别名挂不上,
-- 施法事件按技能名兜底匹配仍然有效]
local nm = Compat.SpellName(spellId)
if type(nm) == "string" and nm ~= "" then
Executor.lastCastTrackerNames = Executor.lastCastTrackerNames or {}
Executor.lastCastTrackerNames[nm] = rec
end
end
end

function Executor.lastCastFresh(tbl, field)
if not tbl or not field then return nil end
local t = tbl[field]
local ts = tbl[field .. "T"] or 0
if t and t ~= "" and (GetTime() - ts) <= 2.5 then
return t
end
return nil
end

--[2026-10-15 沙箱加固: Callback报错统一上报——定位代码块与源码行, 并从导入APL保留的解码段文本
-- (apl._wasegs, 见APL_Importer) 打印出错行原文, 便于任意专精APL导入后一旦异常即可自解释;
-- 5秒节流避免刷屏; 原实现仅打印一行错误文本, 真机排查需人工猜代码块与行号]
local function cbErrReport(result)
--[2026-10-16 影子双跑报告(Shadow.lua buildReport)读取Executor.cbErrors统计Callback错误总数.
-- 计数必须在节流return之前递增, 否则被节流吞掉的报错不计入, 影子报告会低估cbErrors]
Executor.cbErrors = (Executor.cbErrors or 0) + 1
local msg = tostring(result)
--[2026-10-25 S4修复: 节流改按错误指纹(消息首80字符)各自5s——原全局5s窗口会把
-- 窗口内出现的【不同】错误详情一并吞掉, BOSS战排查时首个错误现场丢失;
-- 相同错误的重复刷屏仍被对应指纹节流压住]
HuaGuDuo._cbErrFP = HuaGuDuo._cbErrFP or {}
local fp = msg:sub(1, 80)
local nowT = GetTime()
if HuaGuDuo._cbErrFP[fp] and nowT - HuaGuDuo._cbErrFP[fp] <= 5 then return end
HuaGuDuo._cbErrFP[fp] = nowT
--[2026-10-25 S4: 指纹表防无限增长(不同报错超32种时整体清空, 代价仅是同类错误重打一次)]
local fpN = 0
for _ in pairs(HuaGuDuo._cbErrFP) do fpN = fpN + 1 end
if fpN > 32 then wipe(HuaGuDuo._cbErrFP) end
--[2026-10-15 沙箱加固: FrameXML无debug.getinfo使用先例, 存在性不确定 -> 用pcall包裹并判nil,
-- 保证报错上报函数自身永不因debug缺失而二次报错(FrameXML仅确证debugstack存在)]
local shortSrc = "?"
local cb = APL and APL.Callback
if type(cb) == "function" and debug and debug.getinfo then
local okI, inf = pcall(debug.getinfo, cb, "S")
if okI and type(inf) == "table" and inf.short_src then shortSrc = inf.short_src end
end
local ln = tonumber(msg:match(":(%d+):"))
print("花咕朵[Callback错误] " .. shortSrc .. (ln and (":" .. ln) or "") .. " " .. msg)
local segs = APL and APL._wasegs
if segs and ln then
for si, sg in ipairs(segs) do
local n, line = 0, nil
for t in sg:gmatch("([^\n]*)\n?") do
n = n + 1
if n == ln then line = t; break end
end
if line then print(string.format("花咕朵[Callback源码] 段%d行%d| %s", si, ln, line:sub(1, 160))) end
end
end
end

local castEndFrame = CreateFrame("Frame")
--[2026-10-25 F1流畅性修复: 补听UNIT_SPELLCAST_START——读条开始当拍即触发一次全量求值
-- (冰法2+1: 第2发寒冰箭读条开始必须立即切瞬发推荐), 替代原先靠每帧轮询发现读条开始的方式]
castEndFrame:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
--[2026-10-25 S2修复: 补听CHANNEL_START——引导法术(唤醒/飓风/精神鞭笞)不走START,
-- 其GCD从引导开始起算, 缺失则手动引导施法后GCD推算失步]
castEndFrame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
castEndFrame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
castEndFrame:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player")
castEndFrame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
castEndFrame:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
castEndFrame:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
--[2026-11-01 安全诊断: 游戏弹出的黄字"插件导致界面行为失效"在本客户端不带函数名,
-- 真机无法定位是哪一次受保护调用被拦. 监听这两个事件并把被拦函数名与当前点击链路标签打印出来,
-- 便于定位(事件参数: 插件名, 函数名)]
castEndFrame:RegisterEvent("ADDON_ACTION_BLOCKED")
castEndFrame:RegisterEvent("ADDON_ACTION_FORBIDDEN")
--[2026-10-11 v2.3 性能优化: 玩家GUID会话内不变, 本地缓存避免CLEU每条日志调用UnitGUID]
local playerGUID = UnitGUID("player")
--[2026-10-19 质检修复E4: 前向声明chanPos/updateRecommend, 使下方OnEvent闭包内引用正确解析为本地变量而非全局nil]
--[2026-10-21 调试埋点前向声明recPush(debug-boss-fight-display-bug): 定义在313行后, OnEvent闭包需先见其名]
local chanPos, updateRecommend, recPush
castEndFrame:SetScript("OnEvent", function(self, event, unit, ...)

--[2026-11-01 安全诊断: 必须在CLEU与"非player unit"过滤之前处理——这两个事件的第一个参数
-- 是被拦插件名, 会被下方的 unit~="player" 判定直接丢掉]
if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
local who = tostring(unit or "?")
local fn = tostring(select(1, ...) or "?")
--[2026-11-01 修复刷屏: 只诊断花咕朵自身被拦; 其他插件的受保护调用拦截与本插件无关, 静默.
-- 同一被拦函数3秒内只打印一次, 避免连续点击时重复刷屏]
if who ~= "HuaGuDuo" then return end
local nowT = GetTime()
Executor._blockSeen = Executor._blockSeen or {}
if Executor._blockSeen[fn] and nowT - Executor._blockSeen[fn] < 3 then return end
Executor._blockSeen[fn] = nowT
local tag = "?"
if Executor._probeLast and Executor._probeLast.tag then tag = tostring(Executor._probeLast.tag) end
local rec = tostring(Executor.lastSpellID or "?")
print("花咕朵[安全诊断] 被拦函数=" .. fn .. " 插件=" .. who .. " 链路=" .. tag .. " 推荐=" .. rec)
--[2026-11-21 深度定位: 静态分析无法锁定触发路径, 打印同步拦截事件的调用栈, 真机复现一次即可看到具体代码行]
print("花咕朵[安全栈]\n" .. debugstack(2, 12, 20))
return
end

if event == "COMBAT_LOG_EVENT_UNFILTERED" then

--[2026-10-11 v2.3 性能优化: CLEU是全插件最高频事件(团战每秒数十次).
-- 1) 玩家GUID本地缓存, 不再每条日志调UnitGUID 2) 非SPELL_CAST_SUCCESS事件先短路]
if not playerGUID then playerGUID = UnitGUID("player") end
local subEvent = select(1, ...)
--[2026-11-19 P0观测层: 只记录玩家本人的施放失败回执, 不改变任何决策/施放行为
-- (施法失败后的强制重算属于 P1, 本轮不做; 此处必须 return, 保持原链路只处理 SPELL_CAST_SUCCESS)]
if subEvent == "SPELL_CAST_FAILED" then
if HuaGuDuo.Trace and select(3, ...) == playerGUID then
HuaGuDuo.Trace.cast(select(11, ...), "failed")
end
return
end
if subEvent ~= "SPELL_CAST_SUCCESS" then return end
local sourceGUID = select(3, ...)
if sourceGUID ~= playerGUID then return end
local spellId = select(11, ...)
if spellId and spellId > 0 then
--[2026-11-01 校准: AOE命中监听(见Engine.noteAOECast), 供多目标数量抖动时保持AOE模式]
if Engine.noteAOECast then Engine.noteAOECast(spellId) end
local clog = Executor.combatCast or {}
clog[#clog+1] = { t = GetTime(), id = spellId }
if #clog > 80 then table.remove(clog, 1) end
Executor.combatCast = clog

local tr = Executor.lastCastTrackers[spellId]
if not tr then
--[2026-11-16 重编号/不同rank: CLEU上报的是角色已学ID, APL注册的是原ID; 数字对不上时按技能名
-- 兜底匹配(名称为两端口径一致的中枢), 否则治疗系"上次施放目标"永远不更新]
local nmCast = select(12, ...)
if type(nmCast) == "string" and nmCast ~= "" and Executor.lastCastTrackerNames then
tr = Executor.lastCastTrackerNames[nmCast]
end
end
if tr then
tr.tbl[tr.field] = select(8, ...) or ""
tr.tbl[tr.field .. "T"] = GetTime()
end
--[2026-11-06 切换提速: 施放记录双通道兜底——本客户端若漏发UNIT_SPELLCAST_SUCCEEDED,
-- 这里同样能标记"上个技能已释放", 保证HUD当拍换下一个技能]
if spellId ~= 6603 then
Executor._justCastID = spellId
Executor._justCastAt = GetTime()
Executor._postCastNow = true
--[2026-11-16 GCD漏发兜底: 点击本身不再重置GCD计时(见chanFeedback), 唯一起算源是
-- UNIT_SPELLCAST_START(读条)/SUCCEEDED(瞬发); 若本客户端漏发SUCCEEDED, 用战斗日志的成功事件补一次.
-- 仅在计时明显落后(>0.6s)时补, 并回退0.2s近似服务端延迟, 不会把已开始的GCD往后推]
if not Engine.isOffGCD(spellId) and (not Executor.lastGCDStart or (GetTime() - Executor.lastGCDStart) > 0.6) then
Executor.lastGCDStart = GetTime() - 0.2
end
--[2026-11-13 真机A/B统计: /hgd ab on|off 期间累计真实施放次数]
if Executor._abActive then Executor._abCasts = (Executor._abCasts or 0) + 1 end
--[2026-11-12 零失败: 祈求圣光在魔改客户端CD三路恒0, 由Executor统一记录成功施放时间,
-- 9.5s内判定为不可施放, 避免APL保持窗/连点器把同一技能重复打成cd fizzle]
if spellId == 1298728 then Executor._prayerCastAt = GetTime() end
--[2026-11-13 零失败: 记录服务端隐藏CD(客户端GetSpellCooldown读不到的技能)]
if Executor.SERVER_CD and Executor.SERVER_CD[spellId] then
Executor._serverCastAt = Executor._serverCastAt or {}
Executor._serverCastAt[spellId] = GetTime()
Executor._rowCastAt = Executor._rowCastAt or {}
if Executor.lastSent then
Executor._rowCastAt[Executor.lastSent] = GetTime()
local lrA = APL and APL.ActionList and APL.ActionList[Executor.lastSent]
if lrA then Executor._rowCastAt[tonumber(lrA[1]) or -1] = GetTime() end
end
end
local sn = select(12, ...)
--[2026-11-13 零失败: 合成宏施放事件可能上报合成ID/无名称, 用最后命中行的宏文本兜底识别]
do
local lrM = APL and APL.ActionList and Executor.lastSent and APL.ActionList[Executor.lastSent]
if lrM and lrM[2] == "macro" and type(lrM[3]) == "string" then
for nmk in pairs(Executor.SERVER_CD_NAME or {}) do
if lrM[3]:find(nmk, 1, true) then
Executor._serverCastAt = Executor._serverCastAt or {}
Executor._serverCastAt[nmk] = GetTime()
Executor._rowCastAt = Executor._rowCastAt or {}
if Executor.lastSent then Executor._rowCastAt[Executor.lastSent] = GetTime() end
local ridM = tonumber(lrM[1])
if ridM then Executor._rowCastAt[ridM] = GetTime() end
end
end
end
end
if sn and Executor.SERVER_CD_NAME and Executor.SERVER_CD_NAME[sn] then
Executor._serverCastAt = Executor._serverCastAt or {}
Executor._serverCastAt[sn] = GetTime()
if Executor.lastSent and Executor._rowCastAt then
Executor._rowCastAt[Executor.lastSent] = GetTime()
local lr = APL and APL.ActionList and APL.ActionList[Executor.lastSent]
if lr then Executor._rowCastAt[tonumber(lr[1]) or -1] = GetTime() end
end
end
--[2026-11-13 零失败: 施放成功时按最近命中行无条件记账, 不依赖CLEU上报真实/合成ID]
do
local rid, rpos
local nowT = GetTime()
local q = Executor._recentRows
if q then
for i = #q, 1, -1 do
local e = q[i]
if nowT - (e.t or 0) <= 1.0 then rid = e.id; rpos = e.pos; break end
end
end
if rid then
Executor._rowCastAt = Executor._rowCastAt or {}
Executor._rowCastAt[rid] = nowT
if rpos then Executor._rowCastAt[rpos] = nowT end
local rowQ = APL and APL.ActionList and rpos and APL.ActionList[rpos]
if rowQ and rowQ[2] == "macro" and type(rowQ[3]) == "string" then
for nmk in pairs(Executor.SERVER_CD_NAME or {}) do
if rowQ[3]:find(nmk, 1, true) then
Executor._serverCastAt = Executor._serverCastAt or {}
Executor._serverCastAt[nmk] = nowT
Executor._macroBlock = Executor._macroBlock or {}
Executor._macroBlock[nmk] = nowT + Executor.SERVER_CD_NAME[nmk]
end
end
end
end
end
end
end
return
end
if unit and unit ~= "player" then return end

--[2026-10-25 F1: 读条开始——解除读条期轮询节流并置刷新标记, 下一帧统一全量求值
-- (下一帧UnitCastingInfo必然有效, 比事件回调内直接求值更稳; 时延≤1帧可忽略)]
if event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" then
--[2026-10-25 S2修复: GCD与真实施法同步。原lastGCDStart仅由插件信道施放时写入(L534),
-- 用户手动点技能/其他宏触发的GCD插件无感 → GCD节流与0.4s预读窗口失步。
-- 规则: 读条/引导法术GCD从开始起算(此处); 瞬发法术GCD从SUCCEEDED起算(见下方分支)。
-- 令牌(3.3.5=lineID, retail=castGUID)记录本次cast, 供SUCCEEDED识别"读条法术的完成事件"避免重复起算]
local stSpell = select(4, ...)
if type(stSpell) ~= "number" then stSpell = select(2, ...) end
local stTok = select(3, ...)
if type(stTok) ~= "number" and type(stTok) ~= "string" then stTok = select(1, ...) end
Executor._gcdCastToken = stTok
if stSpell and stSpell > 0 and stSpell ~= 6603 and not Engine.isOffGCD(stSpell) then
Executor.lastGCDStart = GetTime()
end
Executor._precastT = nil
--[2026-11-20 观测层修正: 读条/引导开始即把Trace记录转为"casting(读条中)", 否则读条>1s的技能(星火3s)
-- 在读条期间停留pending, 被1s超时窗误标"未回执(超时)", 实际读条已正常进行. casting不参与超时判定,
-- 待SUCCEEDED回填success; GCD中未能开始读条的点击收不到START, 仍保持pending并正确判超时]
if stSpell and stSpell > 0 and HuaGuDuo.Trace then HuaGuDuo.Trace.cast(stSpell, "casting") end
Executor._forceRec = true
return
end

if event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_CHANNEL_STOP" then
Executor.lastCastDedupUntil = 0
--[2026-11-19 P0观测层: 打断/停止只记回执, 不归属具体技能(事件不携带ID), 不影响施放链路]
if HuaGuDuo.Trace then HuaGuDuo.Trace.cast(nil, "interrupted") end
end

if event == "UNIT_SPELLCAST_SUCCEEDED" then
--[2026-10-19 质检修复E6: 3.3.5签名(unit, spellName, rank, lineID, spellID)取select(4), BFA+签名(unit, castGUID, spellID)取select(2); 原select(5)任何签名下恒nil]
local spellID = select(4, ...)
if type(spellID) ~= "number" then spellID = select(2, ...) end
--[2026-10-25 S2修复: 瞬发法术的GCD从施放成功起算。令牌与START记录一致→这是读条法术的
-- 完成事件(GCD已在START起算), 跳过; 不一致/无令牌→瞬发或引导, 此处起算。
-- offGCD技能(种族爆发/打断)与6603不起算, 与信道L534口径一致]
if spellID and spellID > 0 and spellID ~= 6603 and not Engine.isOffGCD(spellID) then
local scTok = select(3, ...)
if type(scTok) ~= "number" and type(scTok) ~= "string" then scTok = select(1, ...) end
if scTok == nil or scTok ~= Executor._gcdCastToken then
Executor.lastGCDStart = GetTime()
end
end
Executor._gcdCastToken = nil
--[2026-11-19 P0观测层: 回执成功记录(仅记录, 不推进队列/不改变节流; 队列推进逻辑在下方原样保留)]
if spellID and HuaGuDuo.Trace then HuaGuDuo.Trace.cast(spellID, "success") end
if spellID and spellID > 0 then
local log = Executor.clientCast or {}
log[#log+1] = { t = GetTime(), id = spellID }
if #log > 80 then table.remove(log, 1) end
Executor.clientCast = log
end

--[2026-10-08 v0.2 性能优化: 去掉GCD锁定相关死代码，保证推荐链路精简]
--[2026-10-25 S3清理: 删除死值Executor._afterCastRec(三处赋值全仓无任何读取)]

if spellID ~= 6603 then
Executor._preReadDone = false
--[2026-11-06 切换提速: 标记"本次求值必须立即执行", 豁免GCD期0.05s节流, 释放后当拍切下一个技能]
Executor._postCastNow = true
--[2026-11-06 切换提速: 记录刚施放的技能, 供postCastMask在客户端CD上报前补位]
Executor._justCastID = spellID
Executor._justCastAt = GetTime()
--[2026-11-12 零失败: 祈求圣光服务端10s CD自跟踪(客户端CD恒0)]
if spellID == 1298728 then Executor._prayerCastAt = GetTime() end
if Executor.SERVER_CD and Executor.SERVER_CD[spellID] then
Executor._serverCastAt = Executor._serverCastAt or {}
Executor._serverCastAt[spellID] = GetTime()
Executor._rowCastAt = Executor._rowCastAt or {}
if Executor.lastSent then
Executor._rowCastAt[Executor.lastSent] = GetTime()
local lrB = APL and APL.ActionList and APL.ActionList[Executor.lastSent]
if lrB then Executor._rowCastAt[tonumber(lrB[1]) or -1] = GetTime() end
end
end
local sn2 = select(2, ...)
if sn2 and Executor.SERVER_CD_NAME and Executor.SERVER_CD_NAME[sn2] then
Executor._serverCastAt = Executor._serverCastAt or {}
Executor._serverCastAt[sn2] = GetTime()
if Executor.lastSent and Executor._rowCastAt then
Executor._rowCastAt[Executor.lastSent] = GetTime()
local lr = APL and APL.ActionList and APL.ActionList[Executor.lastSent]
if lr then Executor._rowCastAt[tonumber(lr[1]) or -1] = GetTime() end
end
end
end
end
Executor.castLockUntil = 0
Executor.protect = false
Executor._inCasting = false
--[2026-11-04 修复: 读条/引导结束统一清预读锁, 排队窗口已随本次施法结束关闭, 旧锁会把结束后的点击路由到已消耗预读位]
Executor._precastLock = nil
Executor._precastLockUntil = nil

Executor._displayPos = chanPos
Executor._dispHoldUntil = nil
--[2026-11-16 "显示A实际放B"修复(鸟德月火术): 施法结束先按预读位对齐载荷, 随后用 updateRecommend(true)
-- 拿到权威推荐; 但该调用可能被GCD节流/预读分支早退, 此时显示位仍停在预读位而 HUD 未重绘.
-- 因此在调用后统一补一次"显示位→HUD"同步(见下方), 而不是在这里盲刷一次可能马上被覆盖的值]

--[2026-10-21 调试埋点(debug-boss-fight-display-bug): 打断/施成事件标记进_recLog时间线, 仅记录]
if recPush then
if event == "UNIT_SPELLCAST_INTERRUPTED" then recPush(chanPos, chanPos, 3)
elseif event == "UNIT_SPELLCAST_SUCCEEDED" then recPush(chanPos, chanPos, 4) end
end

if Executor.enabled and updateRecommend then pcall(updateRecommend, true) end
--[2026-11-16 施法结束兜底同步: updateRecommend 早退(节流/预读分支)时, 显示位已在上面改成预读位,
-- 这里保证 HUD 与显示位当拍一致, 否则紧随其后的点击会"看到旧技能、放出新技能"]
if Executor._displayPos ~= Executor._hudDrawnPos then
Executor._hudDrawnPos = Executor._displayPos
if HuaGuDuo.UI and HuaGuDuo.UI.refreshNow then HuaGuDuo.UI.refreshNow() end
end
end)

Executor.castEndFrame = castEndFrame
Executor.logBuffer = {}
Executor.clientCast = {}
Executor.combatCast = {}
Executor.castLockUntil = 0
--[2026-10-20 冗余清理: 删除lastCastTime死值初始化(该字段三处赋值全仓无任何读取, 唯一"消费"getCastTime链亦为死值)]
local deletedFrames = {}
--[2026-11-05 性能修复: 维护脏帧计数器. 原 OnUpdate 每帧用 pairs 遍历 deletedFrames 统计数量,
-- 长战斗后表内最多近2000项, 脱战后每帧 O(n) 空转; 现改为增删同步计数, 判定退化为 O(1)]
local deletedCount = 0
local function markDeleted(idx)
if not deletedFrames[idx] then
deletedFrames[idx] = true
deletedCount = deletedCount + 1
end
end

local BUTTON_NAME = "HuaGuDuoCastButton"
local CYCLE_BUTTON_NAME = "HuaGuDuoCycleAPLButton"

local function curKeybind()
return (HuaGuDuoDB and HuaGuDuoDB.keybind) or "F8"
end
local function curKeybindCycle()
return (HuaGuDuoDB and HuaGuDuoDB.keybindCycle) or nil
end
--[2026-10-25 S3清理: 删除死值KEYBIND——原local KEYBIND三处赋值全仓无任何读取,
-- 键位真实来源一直是curKeybind()实时读库, 该变量只造成"键位快照"误解]
--[2026-10-15 外部APL导入: 500->2000, 战斗中回收不可用(受保护), 依赖脱战回收+大池覆盖长战斗]
local POOL_SIZE = 2000
--[2026-10-15 外部APL导入: 存档中的旧默认poolSize=500会覆盖新版2000默认,
-- 战斗中回收不可用(ADDON_ACTION_BLOCKED实证)时500池在木桩长战/高频滚轮按键下会耗尽(S10_无帧).
-- 500视为旧默认值自动迁移为POOL_SIZE; 用户显式设置的其他数值保留生效]
local function resolvePoolSize()
local v = tonumber(HuaGuDuoDB and HuaGuDuoDB.poolSize)
if v == 500 then v = nil end
v = v or POOL_SIZE
if v < 20 then v = 20 end
return v
end
local function getBuildSize() return #((APL and APL.ActionList) or {}) end

local INIT_SCRIPT = [==[
HEADER = self
POOL = newtable()
AQueueA = newtable()
AQueueH = newtable()
AQueueS = newtable()
AQIndexA = 0
AQIndexH = 0
AQIndexS = 0
GAP = 0
MsgProbe = 0
BuildCount = 0
ChannelReady = false
ActionList = newtable()
LastPos = 0
HitPos = 0
--[2026-11-20 释放层一致性标记: AlignedPos=本次有效按下时从决策层读取的推荐位置,
-- 由硬件点击OnClick片段(CallMethod getChanPos)在受信任上下文设置, bindMsgr末尾关口据此对齐;
-- 无有效推荐时为0。不使用OnUpdate/OnAttributeChanged武装(会在战斗中污染受保护帧)]
AlignedPos = 0
CastBtn = nil
BRIDGE = nil

bindMsgr = [=[

GAP = 0
MsgProbe = 0
HitPos = 0
DirectPos = 0
--[2026-11-22 真机taint修复: 沙箱变量CastBtn/BRIDGE可能因重建/重载变为nil, 此时直接引用会被安全系统
--当作"按名解析未受保护帧"→ GetHandleFrame IsProtected 失败 → Invalid frame handle, 整段点击失效.
--入口先自愈引用, 后续全部使用点再做nil守卫]
if CastBtn == nil and HEADER.GetFrameRef then
CastBtn = HEADER:GetFrameRef("CAST")
end
if BRIDGE == nil and HEADER.GetFrameRef then
BRIDGE = HEADER:GetFrameRef("BRIDGE")
end
--[2026-11-20 回归4.4骨架(用户真机确认4.4无重复施法): chanSend移回ChannelReady包裹内.
-- 4.5曾把它移出以修"ChannelReady=false时按钮保留旧技能", 但真机快速点击仍重复, 该改动方向无效且有害, 回退]
if ChannelReady then
if BRIDGE then BRIDGE:CallMethod("chanSend") end
local poolMax = #POOL
for i = 1, BuildCount, 1 do

if AQIndexA <= poolMax then
--[禁区][2026-11-23 对比4.4决定性修复: 这句 SetAttribute 是 A 槽驱动 GAP 计数的关键——写属性触发
-- OnAttributeChanged→MSGR_ATTR→GAP+1, GAP 扫掠靠它推进才能命中靶位. 2026-11-22"修复3"删掉它
-- 导致 GAP 恒 0→HitPos 恒 1(GAP 路径废掉), 只能靠直投 DirectPos 兜着; 4.4 在战斗内正常执行此句且稳定.
-- 现恢复, 使 GAP 选位机制回归 4.4]
local fA = AQueueA[i]
if fA then fA:SetAttribute("spell", 6603) end
elseif AQIndexH <= poolMax then
local fH = AQueueH[i]
if fH then
if fH:IsShown() then fH:Hide() end
fH:Show()
fH:Hide()
end
elseif AQIndexS <= poolMax then
local fS = AQueueS[i]
if fS then
if not fS:IsShown() then fS:Show() end
fS:Hide()
fS:Show()
end
else
break
end
if i ~= GAP then
HitPos = i
break
end
end
if HitPos >= 1 and HitPos <= BuildCount then
HEADER:Run(bindAction)
LastPos = HitPos
if AQIndexA <= poolMax then
AQueueA[HitPos] = POOL[AQIndexA]
if BRIDGE then BRIDGE:CallMethod("chanUpdate", HitPos, AQIndexA) end
AQIndexA = AQIndexA + 1
elseif AQIndexH <= poolMax then
AQueueH[HitPos] = POOL[AQIndexH]
if BRIDGE then BRIDGE:CallMethod("chanUpdate", HitPos, AQIndexH) end
AQIndexH = AQIndexH + 1
elseif AQIndexS <= poolMax then
AQueueS[HitPos] = POOL[AQIndexS]
if BRIDGE then BRIDGE:CallMethod("chanUpdate", HitPos, AQIndexS) end
AQIndexS = AQIndexS + 1
end
else
--[2026-11-03 P0 武装自检: 上次成功武装过位置时重新武装该位置, 不再把按钮清空.
-- 原实现GAP/HitPos任何一次异常都清空载荷, 而UI显示层(_displayPos)仍亮着 → "亮着按不出"
--[2026-11-03 报错修复: 该分支原先还读 COMM:GetAttribute("ly_idx") 判断Lua侧是否仍有推荐,
-- 但COMM是普通(未受保护)Frame, 战斗中受保护环境禁止访问未受保护帧: GetHandleFrame
-- 的 IsProtected 判定不通过 → RestrictedFrames.lua "Invalid frame handle", 整段snippet
-- 报错(Call failed), 本次点击失效. 且安全片段在战斗中无法读取Lua侧任何未受保护帧信号,
-- 故改为仅按"上次成功位置"复用, 与正常路径(chanSend标记帧→GAP扫描命中该位置)口径一致]
if LastPos >= 1 and LastPos <= #ActionList then
HitPos = LastPos
HEADER:Run(bindAction)
else
--[2026-11-22 真机修复] 战斗中写受保护帧SetAttribute是已知拦截点; 清空会让"亮着按不出",
-- 改为保留上次有效载荷, 仅复位位置, 等下次有效可信点击重新武装
LastPos = 0
end
end
end
--[2026-11-20 回归4.4骨架: DirectPos关口加回ChannelReady包裹(4.4 L485), 删除AlignedPos最终关口.
-- 4.5的AlignedPos以点击前旧chanPos强制覆盖, 真机时序下反而把新决策压回旧技能, 是重复施法回归点]
if ChannelReady then
if DirectPos >= 1 then
HitPos = DirectPos
HEADER:Run(bindAction)
LastPos = DirectPos
elseif DirectPos == -1 then
HitPos = 0
LastPos = 0
--[2026-11-22 真机修复2] 原此处 CastBtn:SetAttribute("type","macro")/("macrotext","/startattack")
-- 是在受保护片段 HEADER:Run(bindMsgr) 内执行, 战斗中被拦(SecureHandlersUpdateFrame:SetAttribute).
-- 与上面 543 行同理: 只复位位置, 不写受保护帧属性; 脱战后由 SetupSecureButton 重新绑定.
end
end
if BRIDGE then BRIDGE:CallMethod("chanFeedback", HitPos, GAP, BuildCount, AQIndexA, ChannelReady and 1 or 0) end
]=]
bindAction = [=[

if CastBtn and (HitPos >= 1) and (HitPos <= #ActionList) then
CastBtn:SetAttribute("type", ActionList[HitPos][2])
if ActionList[HitPos][2] == "macro" then
CastBtn:SetAttribute("macrotext", ActionList[HitPos][3])
else
CastBtn:SetAttribute(ActionList[HitPos][2], ActionList[HitPos][3])
end
end
]=]
]==]

--[2026-11-20 taint修复: 原alignTrigger(OnAttributeChanged武装CastBtn)已删除——它由普通代码
-- OnUpdate里SetAttribute("recpos")触发, 在战斗中污染受保护帧导致ADDON_ACTION_BLOCKED。
-- AlignedPos现由硬件点击的OnClick受信任片段调用getChanPos读取决策推荐后设置, 见SetupSecureButton]

local MSGR_ATTR = "MsgProbe = MsgProbe + 1 if (AQIndexA <= #POOL) then GAP = GAP + 1 end"
local MSGR_HIDE = "MsgProbe = MsgProbe + 1 if ((AQIndexA > #POOL) and (AQIndexH <= #POOL)) then GAP = GAP + 1 end"
local MSGR_SHOW = "MsgProbe = MsgProbe + 1 if ((AQIndexH > #POOL) and (AQIndexS <= #POOL)) then GAP = GAP + 1 end"

local header, castBtn, bridge, cycleBtn
local poolFrames = {}
local posMap = {}
chanPos = nil
local lastSent
local ready = false
updateRecommend = nil

--[双键位支持: 键位1(db.keybind)必填, 键位2(db.keybind2)可选; 两个键都触发推荐施法按钮
-- 每次重绑都先Clear再逐个Set, 保证键位1/2互不覆盖、重载后一起恢复]
local function applyOverrideBindings()
if not castBtn then return end
ClearOverrideBindings(castBtn)
SetOverrideBindingClick(castBtn, true, curKeybind(), BUTTON_NAME, "LeftButton")
local k2 = HuaGuDuoDB and HuaGuDuoDB.keybind2 or nil
if k2 and k2 ~= "" then
SetOverrideBindingClick(castBtn, true, k2, BUTTON_NAME, "LeftButton")
end
--[2026-10-21 切换APL键位: 独立第三按键, 绑定到cycleBtn(普通Button, 非SecureAction),
-- 点击触发Importer.cycleNext在当前专精方案间循环切换; 可与键位1/2并存不冲突]
local kc = curKeybindCycle()
if cycleBtn then
	ClearOverrideBindings(cycleBtn)
	if kc and kc ~= "" then
		SetOverrideBindingClick(cycleBtn, true, kc, CYCLE_BUTTON_NAME, "LeftButton")
	end
end
end

Executor.probeLog = {}
local function probePush(tag, decPos)
local now = GetTime()
Executor._probeLast = {
t = now,
tag = tag,
protect = Executor.protect and 1 or 0,
remain = Executor.castRemain or ((Executor.castLockUntil or 0) - now),
qw = Executor.queueWindow or 0.4,
chan = chanPos or 0,
disp = Executor._displayPos or 0,
gcd = Engine.getGCDLock(),
decPos = decPos or 0,
hit = 0,
}
end

--[2026-10-21 调试埋点(debug-boss-fight-display-bug): 复活/hgd rec死命令(UI.lua:2707有打印逻辑但全仓无写入方),
-- 记录推荐/显示切换时间线. force=1常规推荐 2读条预读换显 3打断 4施成; 仅记录不改逻辑;
-- 2026-10-21 审查修复#4: 环形缓冲120→400, 长BOSS战(每次施法+多次推荐切换)不再冲掉早期证据]
Executor._recLog = Executor._recLog or {}
recPush = function(fromPos, toPos, force)
local rl = Executor._recLog
rl[#rl+1] = { t = GetTime(), from = fromPos or 0, to = toPos or 0, force = force or 0,
casting = (Compat.CastInfo("player") or Compat.ChannelInfo("player")) and 1 or 0,
gcd = Engine.getGCDLock() }
if #rl > 400 then table.remove(rl, 1) end
--[2026-10-21 4.2新增: 音效触发钩子——推荐切换时按场景播放提示音;
-- burst=爆发就绪, execute=斩杀期, overflow=资源溢出; 1.5s节流防连击]
local db = _G.HuaGuDuoDB
--[2026-10-21 4.2回归修复: 加主开关 db.sounds.enabled(默认关, 见UI.applyDefaults)——原实现无任何开关且默认全开,
-- 目标≤35%斩杀期每次推荐切换(1.5s节流)都响一声, BOSS战持续提示音干扰]
if db and db.sounds and db.sounds.enabled then
local now = GetTime()
Executor._sndT = Executor._sndT or {}
local snd = nil
if force == 1 or force == 2 then
local APL = HuaGuDuo.APL
if APL and APL.ActionList then
local row = APL.ActionList[toPos]
if row then
local rid = tonumber(row[1]) or 0
if rid > 0 then
local sn = Compat.SpellName(rid)
	if sn then
	--[2026-10-25 F5流畅性修复: hasAnyBurstReady原每次推荐切换都全量跑(8种族+3槽位
	-- +3药水的pcall/API链), 播放有1.5s节流但判定无节流。判定结果0.5s缓存——
	-- 爆发CD粒度远大于0.5s, 无感知差异]
	if not Executor._burstChkT or now - Executor._burstChkT > 0.5 then
	Executor._burstChkT = now
	Executor._burstChkV = Engine.hasAnyBurstReady and Engine.hasAnyBurstReady() or false
	end
	local isBurst = Executor._burstChkV
local isExecute = false
local hp = UnitHealth("target")
local hpMax = UnitHealthMax("target")
if hpMax > 0 and (hp / hpMax) <= 0.35 then isExecute = true end
if isBurst and (not Executor._sndT.burst or now - Executor._sndT.burst > 1.5) then
snd = db.sounds.burst Executor._sndT.burst = now
elseif isExecute and (not Executor._sndT.execute or now - Executor._sndT.execute > 1.5) then
snd = db.sounds.execute Executor._sndT.execute = now
end
--[2026-10-21 4.2补齐: overflow原仅在配置与日志中声明, 代码从未接线(死开关). 只对怒气/能量/符文能量提示,
-- 法力满值是法系常态, 提示无意义; 同样1.5s节流]
if not snd then
local pt = UnitPowerType and UnitPowerType("player") or 0
if pt == 1 or pt == 3 or pt == 6 then
local pmax = UnitPowerMax("player", pt)
if pmax and pmax > 0 and UnitPower("player", pt) >= pmax * 0.98
and (not Executor._sndT.overflow or now - Executor._sndT.overflow > 1.5) then
snd = db.sounds.overflow Executor._sndT.overflow = now
end
end
end
end
end
end
end
end
if snd and snd ~= "" then
local ok = pcall(PlaySound, snd, "Master")
if not ok then pcall(PlaySoundFile, snd, "Master") end
end
end
end

--[2026-10-31 技能级自动释放开关: db.castOff[APL.key][spellID]=true 表示该技能不自动释放.
-- 拦截放在鼠标点击链路之前(而不是只挡施放), 否则推荐仍指向被关技能、按键无反应会被误判成卡死]
local function isCastOff(spellID)
local a = APL
local d = _G.HuaGuDuoDB
if not (a and d) then return false end
local off = d.castOff and a.key and d.castOff[a.key]
if not off then return false end
local id = tonumber(spellID)
if not id then return false end
--[2026-11-04 兼容存档: SavedVariables/短码导入后表key可能被字符串化, 数字与字符串两种key都认]
return off[id] == true or off[tostring(id)] == true
end

--[2026-11-04 技能自动释放开关的求值期屏蔽(核心修复):
-- 旧实现只在APL返回后把被关闭技能"换成ActionList里第一个可用技能", 该技能与本帧上下文无关
-- (如攻击型战士关闭碎裂投掷后无脑推撕裂), 而被关闭技能本身永远不会被施放→它自身的门控条件
-- (如"目标身上没有该debuff")永远不解→推荐每一帧都定格在同一个不适用的技能上, 连点全部
-- fizzle, 用户看到的就是"整个循环卡死"(碎裂投掷5分钟CD期间卡满5分钟).
-- 新实现: 求值前把被关闭技能伪装成"长CD不可用", 让APL自己的优先级判定跳过它并自然回落下一分支,
-- 语义正确, 且对30专精/导入APL一律生效而无需改动任何APL.
-- 覆盖两条判定路径: Engine.getSpellCD(见Engine.castOffMasked) 与各APL本地cdOf(name)直接调用的全局GetSpellCooldown]
--[2026-11-05 性能修复: 原实现每次求值都重建屏蔽集(2张新表 + 每技能最多2次GetSpellInfo)并新建一个
-- GetSpellCooldown 闭包, 每帧固定产生多次分配/GC. 改为: 表复用(wipe) + 按帧缓存世代号(Engine.getCacheEpoch)
-- 单帧只重建一次 + GetSpellCooldown 包装函数只在插件加载时创建一次. 语义与原实现完全一致]
local maskIds, maskNames = {}, {}
local maskHas = false
local maskEpoch = -1
--[M2: 原"自己接管 _G.GetSpellCooldown"的包装(maskPrevGSC/maskIdsCur/maskNameById/maskedGetSpellCooldown)
-- 已整体收敛到 Core/Compat.WithCooldownMask: 版本差异(有/无旧全局)只留在兼容层,
-- 且无旧全局的现代端不再被凭空创建同名全局(taint 风险)]

local function buildCastOffMask()
local a, d = APL, _G.HuaGuDuoDB
local epoch = Engine.getCacheEpoch and Engine.getCacheEpoch() or nil
if epoch and epoch == maskEpoch then
return maskHas and maskIds or nil, maskNames
end
maskEpoch = epoch
wipe(maskIds)
wipe(maskNames)
maskHas = false
if not (a and d and a.key) then return nil end
local off = d.castOff and d.castOff[a.key]
if type(off) ~= "table" then return nil end
local n = 0
for k, v in pairs(off) do
if v == true then
local id = tonumber(k)
if id then
--[2026-11-04 rank别名: ActionList里存的是低rank旧ID, APL/Engine会把ID解析成当前可学的rank,
-- 屏蔽集必须同时登记"原ID"与"解析后ID", 否则关闭后mask匹配不上, 技能仍被推荐]
local rid = (id > 0 and id < 8000000 and Engine.resolveID) and Engine.resolveID(id) or nil
maskIds[id] = true
if rid then maskIds[rid] = true end
local nm = Compat.SpellName(id)
if type(nm) == "string" and nm ~= "" then maskNames[nm] = true end
if rid then
local nm2 = Compat.SpellName(rid)
if type(nm2) == "string" and nm2 ~= "" then maskNames[nm2] = true end
end
n = n + 1
end
end
end
if n == 0 then return nil end
maskHas = true
return maskIds, maskNames
end

--[2026-11-05 治疗系开关粒度: 神牧/戒牧/奶萨/奶德/神圣骑的ActionList行ID是"单位宏"合成ID
-- (initializedId+序号, 均>8000000), 与真实技能ID不同域, 上面的CD屏蔽拦不到它们(这些APL用
-- S表里的真实ID做就绪判定). 屏蔽集(ids)里本来就含这些行ID(UI按行ID写入castOff), 因此无需另建
-- "真实ID"集合——5个治疗APL自己在action()/spellReady()里按行ID读HGD_castOffMask即可.
-- 注意: 不能把合成行ID映射成真实ID塞进GetSpellCooldown屏蔽, 否则这些APL的spellReady会整体判死]
--[2026-11-06 切换提速: extra为可选临时屏蔽表(ID=>true), 只作用于本次求值.
-- 用途: 刚施放的技能若客户端还没上报CD(释放后一小段"CD空窗"), 本拍先按长CD不可用处理,
-- 让APL立即回落出下一个技能, 而不是把刚放完的技能继续挂在HUD上]
local function withCastOffMask(fn, extra, extraNames)
local ids, names = buildCastOffMask()
if extra or extraNames then
local m, n2 = {}, {}
if ids then for k in pairs(ids) do m[k] = true end end
if names then for k in pairs(names) do n2[k] = true end end
if extra then
for k in pairs(extra) do
m[k] = true
local nm = Compat.SpellName(k)
if type(nm) == "string" and nm ~= "" then n2[nm] = true end
end
end
if extraNames then for k in pairs(extraNames) do n2[k] = true end end
ids, names = m, n2
end
if not ids then return pcall(fn) end
local prevMask = HGD_castOffMask
HGD_castOffMask = ids
--[M2: 求值期屏蔽交给 Compat.WithCooldownMask——旧内核端由兼容层临时接管全局 GetSpellCooldown
-- 并在退出时无条件恢复; 现代命名空间端只保证 Compat.SpellCooldown 命中(不再向 _G 写同名函数)。
-- 返回语义不变: (ok, res), 内部异常照旧向上抛给本层 pcall]
local ok, res = pcall(Compat.WithCooldownMask, ids, names, fn)
HGD_castOffMask = prevMask
return ok, res
end

--[2026-11-01 修复castOff问号: 被关技能不再清空推荐导致UI显示问号, 改选下一个"未关闭且可用"的技能顶上.
-- 口径与Engine.pickFallback对齐(正ID、非合成大ID), 但额外排除isCastOff; 都没有则回退6603平砍行]
--[2026-11-04 收窄为最后兜底: 求值期已用 withCastOffMask 让APL自然跳过被关技能, 走到这里说明
-- APL对某技能是无条件返回(不经任何CD判定). 此时"挑ActionList第一个可用技能"会把推荐定格到
-- 与本帧上下文无关的技能上(连点必fizzle), 因此改为优先白刀6603(永远可点且无害)]
local function pickNonOffFallback()
if not (APL and APL.ActionList) then return nil end
for _, row in ipairs(APL.ActionList) do
if tonumber(row[1]) == 6603 then return 6603 end
end
--[2026-11-04 无6603的治疗系(神牧/戒牧/奶萨/奶德/神圣骑)保持修复前的降级口径: 选首个未关闭
-- 且可用的行. 这些专精的ActionList行是"单位宏"合成ID(8080000~8799999), 与真实技能ID不同域,
-- 屏蔽集覆盖不到它们的就绪判定, 若这里返回nil会导致推荐直接熄灭(治疗彻底停摆).
-- 保留旧口径可维持"仍在治疗"的降级行为, 开关粒度在这些专精上只能到"某个治疗目标行"]
for _, row in ipairs(APL.ActionList) do
local id = tonumber(row[1])
if id and id > 0 and not isCastOff(id) and (not Engine.canUse or Engine.canUse(id, APL)) then
return id
end
end
return nil
end

--[2026-11-01 校准: 位移熔断辅助.
-- 判断某ActionList行是否为"需站定施放"的读条技能: spell行查HGD_isInstantCast,
-- 宏行取首条/cast技能名查GetSpellInfo基础读条时间; 物品/停手/坐骑行一律视为可移动]
local function rowNonInstant(row)
if not row then return false end
if row[2] == "spell" then
local id = tonumber(row[1])
if not id or id <= 0 then return false end
return not HGD_isInstantCast(id)
end
if row[2] == "macro" and type(row[3]) == "string" then
local txt = row[3]:gsub("%[[^%]]*%]", " ")
local nm = txt:match("/[Cc]ast%s+([^%s\\]+)")
if not nm then return false end
nm = nm:gsub("^!", "")
local castTime = Compat.SpellCastTime(nm)
if castTime > 0 then return true end
end
return false
end

--[2026-11-01 校准: 消耗品点击监视登记(见updateRecommend内的失败判定)]
local function noteItemUse(row)
if not (row and row[2] == "macro" and type(row[3]) == "string") then return end
if not (GetItemCount and Engine.USE_ITEM_IDS) then return end
for useName in row[3]:gmatch("/[Uu][Ss][Ee]%s+([^\\r\\n]+)") do
local nm = useName:gsub("%[[^%]]*%]", " "):gsub("^%s*(.-)%s*$", "%1")
local iid = Engine.USE_ITEM_IDS[nm]
if iid then
local okC, c = pcall(GetItemCount, iid, true)
local cnt = okC and tonumber(c) or 0
if cnt and cnt > 0 then
Executor._itemWatch = { id = iid, count = cnt, t = GetTime() }
return
end
end
end
end


local function chanSendCore(self)
if not Executor.enabled then return end
--[2026-11-13 真机A/B统计: /hgd ab on|off 期间累计点击次数]
if Executor._abActive then Executor._abClicks = (Executor._abClicks or 0) + 1 end

--[2026-11-20 还原决策层去抖(用户纠正: 去抖属于决策层, 控制推荐更新节奏, 不应删除).
-- 释放层不做决策, 只在每次"有效按下"时校验并严格跟随决策层当前推荐(见bindMsgr一致性校验)]
if Executor.lastKeyAt and GetTime() - Executor.lastKeyAt < 0.04 then probePush("S0_去抖", 0) return end
Executor.lastKeyAt = GetTime()

--[2026-11-12 零失败点击: 任何"本次不能投递推荐"的早退分支, 都改为投递6603安全行(/startattack).
-- 原因: 安全按钮在HitPos=0时会回退到LastPos, 把上一次成功载荷(常已进CD/正在引导)再执行一次→fizzle.
-- 先手把6603帧标记删除, 既让本次点击有效, 又把LastPos更新为安全行, 后续同类点击也不会再打陈旧技能]
local function sendSafe(tag)
local fi = Executor.fallbackIndex and Executor.fallbackIndex()
if fi and Executor.directDispatch and Executor.directDispatch(fi, true) then
lastSent = fi
probePush(tag or "S15_安全兜底", fi)
return true
end
if Executor.directSafe and Executor.directSafe(true) then
lastSent = 0
probePush("S15_直写startattack", 0)
return true
end
local fidx = fi and posMap[fi]
if fidx then
markDeleted(fidx)
lastSent = fi
probePush(tag or "S15_安全兜底", fi)
return true
end
return false
end

--[2026-11-03 P0 统一闸门: 死亡/无推荐/移动中读条在投递前统一拦掉(死亡含连按场景)]
if Executor.clickGate then
local _gate = Executor.clickGate(chanPos)
if _gate then
if not sendSafe("S15_兜底_" .. _gate) then probePush(_gate, chanPos or 0) end
return
end
end

--[2026-10-31 技能级开关兜底: updateRecommend已在求值处拦截, 这里再核一次当前载荷,
-- 防读条期预读残留或存档在两次求值之间被改(Popup勾选)时仍把被关技能打出去]
do
local rowC = APL and APL.ActionList and APL.ActionList[chanPos or 0]
if rowC and isCastOff(rowC[1]) then
if not sendSafe("S15_兜底_技能已关") then probePush("S11_技能已关", chanPos) end
return
end
end

if Executor.protect then
local remain = Executor.castRemain or ((Executor.castLockUntil or 0) - GetTime())
local qw = Executor.queueWindow or 0.4
if remain > 0 and remain <= qw then

if not (chanPos and chanPos >= 1) then probePush("S6_无推荐", 0) return end

--[2026-11-13 容限预读: 先校验再直投下一技能, 不再盲目投递陈旧推荐]
--[2026-11-16 可见优先(读物系2+1): 读条排队窗口内也按点击瞬间HUD可见技能投递, 否则会出现
-- "显示燃烧、实际队列火焰箭"(可见=预读瞬发, chanPos已被下一发读条覆盖). 隐藏普攻兜底(6603/9999990)不参与]
local posPre = chanPos
local visPre = Executor._visAtClick
if visPre and visPre > 0 and visPre ~= 9999990 and APL and APL.ActionList then
local chanRow0 = APL.ActionList[chanPos]
local chanId0 = chanRow0 and tonumber(chanRow0[1])
if chanId0 ~= 6603 and chanId0 ~= 9999990 then
for i = 1, #APL.ActionList do
local r0 = APL.ActionList[i]
if tonumber(r0[1]) == visPre then posPre = i break end
end
end
end
local idPre = tonumber((APL and APL.ActionList and APL.ActionList[posPre] or {})[1])
--[2026-11-20 修复"读条结束自动接同技能"(所有读条技能通用): 排队窗口预读若仍是当前正在
-- 读条的同一个技能, 不提前排队——否则读条一结束客户端自动接同一个, 玩家并未主动选择.
-- 读条结束后玩家主动再点才会施放, 故不影响愤怒等填充技能的正常连续读(读完再点即可)]
local preRowChk = APL and APL.ActionList and APL.ActionList[posPre]
local castNameNow = Compat.CastInfo("player")
local sameAsCasting = false
if castNameNow and preRowChk then
local preNm = preRowChk[3]
if preRowChk[2] == "macro" and type(preNm) == "string" then
preNm = preNm:match("/cast%s+([^\n]+)")
if preNm then preNm = preNm:gsub("%b[]", ""):gsub("^%s+", ""):gsub("%s+$", "") end
end
if type(preNm) == "string" and preNm == castNameNow then sameAsCasting = true end
end
if idPre and not sameAsCasting and Executor.rowCastable(idPre) and Executor.directDispatch and Executor.directDispatch(posPre) then
lastSent = posPre
probePush("S3_容限预读直投", posPre)
return
end
if sameAsCasting and sendSafe("S3_兜底_同技能不预排") then return end
if sendSafe("S3_兜底_预读失效") then return end

local idx = posMap[chanPos]
local f = idx and poolFrames[idx]
if f then

--[禁区][2026-11-23 对比4.4结论: 靶帧 disarm(SetScript 卸掉 wrap)是 GAP 扫掠识别靶位的核心机制;
-- 4.4 在战斗内无条件执行且稳定(模拟台 4.4 冒烟 fail=0). 上一版 InCombatLockdown 守卫会跳过它
-- →GAP 无法识别靶位(退化到位置1). 恢复无条件 disarm]
f:SetScript("OnAttributeChanged", nil)
f:SetScript("OnHide", nil)
f:SetScript("OnShow", nil)
markDeleted(idx)
lastSent = chanPos

Executor._precastLock = chanPos
--[2026-11-04 修复: 预读锁时长由硬编码0.6s改为实际读条剩余+0.15s余量; 0.6s长于客户端真实排队窗口(qw≈0.4), 读条结束后0~0.2s内的点击会被旧锁路由到已消耗的预读位]
Executor._precastLockUntil = GetTime() + remain + 0.15
probePush("S3_容限预读", chanPos)
else
probePush("S10_无帧", 0)
end
return
end
probePush("S1_读条中段", 0)
--[2026-11-16 读条中段的瞬发(鸟德月火术/虫群等): 原实现一律投安全行, 玩家在长读条(愤怒/星火)期间
-- 无论怎么按"月火术"都不会进入客户端排队窗口 → "月火术无法释放". 现在若HUD可见技能是瞬发且可施放,
-- 就按它投递, 交给客户端自身400ms排队窗口决定是否接纳(与手动施放一致); 其余仍走安全兜底]
local visMid = Executor._visAtClick
if visMid and visMid > 0 and visMid ~= 9999990 and APL and APL.ActionList then
local midPos
for i = 1, #APL.ActionList do
local r1 = APL.ActionList[i]
if tonumber(r1[1]) == visMid then midPos = i break end
end
local midId = midPos and tonumber(APL.ActionList[midPos][1])
if midId and HGD_isInstantCast and HGD_isInstantCast(midId) and Executor.rowCastable(midId)
and Executor.directDispatch and Executor.directDispatch(midPos) then
lastSent = midPos
probePush("S1_读条中段_可见瞬发", midPos)
return
end
end
if not sendSafe("S15_兜底_读条中") then return end
return
end

if Executor.chanID and Executor.chanID == Executor.lastCastID then
local dedup = Executor.lastCastDedupUntil
if dedup and GetTime() < dedup then
if not sendSafe("S15_兜底_去重") then probePush("S5_去重", 0) end
return
end
end

local pos = chanPos
--[2026-11-16 "看到什么就放什么"(鸟德月火术): 点击投递以"玩家可见图标"为准(UI.getDisplayedSpell 与HUD同源),
-- 而不是内部的 chanPos. 两者正常情况下一致; 但事件在当帧 Game.update 内先改推荐位、HUD 还没重绘时
-- (读条结束/光环触发)会出现像素级竞态: 玩家看到月火术, 载荷却已是新的预读技能. 这里把可见图标映射回行,
-- 优先按可见行投递; 可见行不可施放时走下面的安全兜底, 绝不投递用户没看到的技能.
-- 6603/9999990(隐藏普攻兜底)可见图标按设计沿用上一技能, 不参与"可见优先"]
local visId = Executor._visAtClick
if visId == nil and HuaGuDuo.UI and HuaGuDuo.UI.getDisplayedSpell then
local okv, v = pcall(HuaGuDuo.UI.getDisplayedSpell)
if okv then visId = tonumber(v) end
end
--[2026-11-16 隐藏普攻兜底例外: 内部推荐为6603/9999990时, HUD会刻意沿用上一技能图标(设计如此),
-- 此时不能按可见图标投递(否则会把上一技能再放一次); 载荷保持普攻兜底]
local chanRowNow = chanPos and APL and APL.ActionList and APL.ActionList[chanPos]
local chanIdNow = chanRowNow and tonumber(chanRowNow[1])
if visId and visId > 0 and visId ~= 9999990 and chanIdNow ~= 6603 and chanIdNow ~= 9999990 then
local vpos
if APL and APL.ActionList then
for i, r in ipairs(APL.ActionList) do
if tonumber(r[1]) == visId then vpos = i break end
end
end
if vpos and vpos ~= pos then
pos = vpos
probePush("S17_可见优先", vpos)
end
end
if not pos or pos < 1 then
if not sendSafe("S15_兜底_无推荐") then probePush("S6_无推荐", 0) end
return
end

if Executor.protect and Executor.castLockUntil and GetTime() < Executor.castLockUntil then
if not sendSafe("S15_兜底_施法锁") then probePush("S7_施法锁", 0) end
return
end

local castPos = pos
--[2026-11-16 与显示位一致性: 预读锁只在"锁定的行仍是当前显示行"时生效. 读条结束后
-- updateRecommend 可能已给出新推荐并刷新显示, 此时再按旧锁投递会出现"显示A实际B"]
if Executor._precastLock and Executor._displayPos == Executor._precastLock and GetTime() < (Executor._precastLockUntil or 0) then
castPos = Executor._precastLock
end
Executor._precastLock = nil
--[2026-11-12 零失败点击: 投递前再校验一次, 状态在求值与点击之间变化时重选可施放项,
-- 避免把已进CD/已脱战/宏条件已不满足的技能打出去]
--[2026-11-15 治疗系"显示A实际施放B"修复: 原来不可施放时调用 repickIndex 重新求值并直接投递,
-- 会静默换成另一个技能 —— 实测(60s随机种子回归稳定复现): 显示"激流"实际施放"治疗链"、
-- 显示"圣洁护盾"实际施放"光明圣印"、显示"真言术：盾"实际施放"治疗祷言"、显示"野性成长"实际施放"愈合".
-- 成因: 显示位在"上次求值→点击"之间(≤1个求值周期)失效(CD/资源/宏目标条件), 点击重选按技能名屏蔽后
-- 落到别的技能并投递, 而HUD仍是上一个技能. 现在改为: 显示位失效即投安全行(6603/startattack),
-- 绝不投递用户没看到的技能. "不可施放→重选"仍保留在 updateRecommend 内(那里重选后会同步刷新显示位,
-- 显示与载荷保持一致), 因此零失败点击语义不变]
if APL and APL.ActionList then
local rowNow = APL.ActionList[castPos]
local idNow = rowNow and tonumber(rowNow[1])
if idNow and idNow ~= 0 then
local rcNow = Executor.rowCastable(idNow)
if HuaGuDuoDB and HuaGuDuoDB.debugPower and (idNow == 425777 or idNow == 49938) then
print(string.format("PRE t=%.2f pos=%s id=%s castable=%s", GetTime(), tostring(castPos), tostring(idNow), tostring(rcNow)))
end
if not rcNow then
local fi = Executor.fallbackIndex and Executor.fallbackIndex()
if fi and Executor.directDispatch and Executor.directDispatch(fi) then
lastSent = fi
probePush("S15_兜底6603", fi)
return
end
if Executor.directSafe and Executor.directSafe() then
lastSent = 0
probePush("S15_兜底startattack", 0)
return
end
return
end
end
end
local idx = posMap[castPos] or posMap[pos]
--[2026-11-01 校准: 位移熔断——移动中不投递"需站定读条"的推荐.
-- 真实客户端移动中按读条技能不会施放也不会排队, 投递只是把点击打成无效载荷(真机上还会刷红字);
-- 站定后下一拍推荐自然恢复, 不影响正常输出循环]
local rowSent = APL and APL.ActionList and APL.ActionList[castPos]
if rowSent and Engine.isMoving and Engine.isMoving() and rowNonInstant(rowSent) then
if not sendSafe("S15_兜底_移动读条") then probePush("S12_移动中读条", castPos) end
return
end
--[2026-11-01 校准: 登记本次点击使用的消耗品, 供updateRecommend判定使用是否失败]
noteItemUse(rowSent)
--[2026-11-13 诊断: 法力之潮决策快照(需 HuaGuDuoDB.debugMT=true)]
do
local mtRow = APL and APL.ActionList and APL.ActionList[castPos]
if HuaGuDuoDB and HuaGuDuoDB.debugMT and mtRow and type(mtRow[3]) == "string" and mtRow[3]:find("法力之潮", 1, true) then
local nowD = GetTime()
if not Executor._mtLogAt or nowD - Executor._mtLogAt >= 0.5 then
Executor._mtLogAt = nowD
local c1, c2 = Compat.SpellCooldown(16190)
print(string.format("花咕朵[MT诊断] t=%.1f pos=%s id=%s castable=%s ddWhy=%s cd16190=%.2f/%.2f engCD=%s",
nowD, tostring(castPos), tostring(mtRow[1]), tostring(Executor.rowCastable(tonumber(mtRow[1]) or 0)),
tostring(Executor._ddWhy), c1 or -1, c2 or -1, tostring(Engine.getSpellCD and Engine.getSpellCD(16190))))
end
end
end
--[2026-11-13 射击猎禁排队试验: GCD内一律安全兜底, 验证cd/power是否归零]
if HuaGuDuoDB and HuaGuDuoDB.noQueueMM and APL and APL.key == "HUNTER:MARKSMANSHIP"
and (Engine.getGCD and Engine.getGCD() or 0) > 0.15 then
if Executor.directSafe and Executor.directSafe() then
lastSent = 0
probePush("S17_禁排队兜底", 0)
return
end
end
--[2026-11-13 零失败点击: 优先直投当前可施放行, 绕过GAP/LastPos陈旧载荷]
--[2026-11-14 兼容模式修复: force=true 让 useDirectDispatch=false 时也按当前推荐写载荷,
-- 否则旧GAP扫掠会回放LastPos旧技能(100轮矩阵 oldDispatch 每轮2865次失败/592个卡死场景)]
if Executor.directDispatch and Executor.directDispatch(castPos, true) then
lastSent = castPos
probePush("S16_直投可施放", castPos)
return
end
--[2026-11-13 零失败: 直投拒绝(宏CD门/写入校验失败)时立即写安全兜底, 不再落回GAP陈旧载荷]
if Executor.directSafe and Executor.directSafe() then
lastSent = 0
probePush("S15_直投拒绝兜底", 0)
return
end
local f = idx and poolFrames[idx]
if f then

--[禁区][2026-11-23 对比4.4: 同 S3 段, 靶帧 disarm 必须无条件执行(不可用 InCombatLockdown 守卫)]
f:SetScript("OnAttributeChanged", nil)
f:SetScript("OnHide", nil)
f:SetScript("OnShow", nil)
markDeleted(idx)
lastSent = castPos
probePush("S9_空闲施放", castPos)
else
probePush("S10_无帧", 0)
end
end

--[2026-11-13 陈旧载荷兜底(鸟德"推荐已更新但放出旧技能"): chanSend 的部分早退路径
-- (去抖/读条中段/安全兜底自身失败)不会写按钮属性, 随后 bindMsgr 的GAP扫掠会按 LastPos
-- 把上一次的技能重新武装 → HUD已更新、按出来还是上个技能. 现每次点击结束时检查是否真正
-- 写入过载荷; 没写入就补一次"当前推荐(仍可施放) > /startattack", 保证点击载荷与推荐一致.
-- 直投与兼容模式(useDirectDispatch=false)都生效, 后者仍保留旧队列扫掠用于对照]
local function clickTrace(phase)
if not Executor._clickLog then return end
local pos = lastSent
local row = pos and APL and APL.ActionList and APL.ActionList[pos]
--[2026-11-19 真机定位: 追加上一次直投失败原因(_ddWhy/_ddVal)与判定ID, 区分"行不可施放(_rcWhy)"
-- 与"直投被拒(_ddWhy=value/env/type/macroblock)"——读条中HUD亮月火术却兜底6603正是后者]
print(string.format("花咕朵[点击] %s 可见=%s 投递=%s/行%s 显示位=%s 推荐=%s 标签=%s 判定=%s 直投=%s(%s) 判定ID=%s",
phase,
tostring(Executor._visAtClick or 0), tostring(row and tonumber(row[1]) or 0), tostring(pos or 0),
tostring(Executor._displayPos), tostring(Executor.lastSpellID or 0),
tostring(Executor._probeLast and Executor._probeLast.tag or "-"), tostring(Executor._rcWhy or "ok"),
tostring(Executor._ddWhy or "-"), tostring(Executor._ddVal or "-"), tostring(Executor._rcId or "-")))
end

--[禁区][2026-11-23 合并4.4释放内核: chanSend 恢复为 4.4 的单一释放逻辑——只做"判定→靶帧 disarm→标记删除",
-- 不做任何 header:Execute 回写/直投/可见优先/兜底直投. 载荷完全交给 bindMsgr 的 GAP 扫掠写入,
-- 与 4.4 完全一致(稳定、无 Call failed). 原 chanSendCore/clickTrace 保留定义但不再调用(死代码, 无害)]
local function chanSend(self)
if not Executor.enabled then return end
if Executor.lastKeyAt and GetTime() - Executor.lastKeyAt < 0.04 then probePush("S0_去抖", 0) return end
Executor.lastKeyAt = GetTime()

if Executor.clickGate then
local _gate = Executor.clickGate(chanPos)
if _gate then probePush(_gate, chanPos or 0) return end
end

do
local rowC = APL and APL.ActionList and APL.ActionList[chanPos or 0]
if rowC and isCastOff(rowC[1]) then probePush("S11_技能已关", chanPos) return end
end

if Executor.protect then
local remain = Executor.castRemain or ((Executor.castLockUntil or 0) - GetTime())
local qw = Executor.queueWindow or 0.4
if remain > 0 and remain <= qw then
if not (chanPos and chanPos >= 1) then probePush("S6_无推荐", 0) return end
local idx = posMap[chanPos]
local f = idx and poolFrames[idx]
if f then
f:SetScript("OnAttributeChanged", nil)
f:SetScript("OnHide", nil)
f:SetScript("OnShow", nil)
markDeleted(idx)
lastSent = chanPos
Executor._precastLock = chanPos
Executor._precastLockUntil = GetTime() + remain + 0.15
probePush("S3_容限预读", chanPos)
else
probePush("S10_无帧", 0)
end
return
end
probePush("S1_读条中段", 0)
return
end

if Executor.chanID and Executor.chanID == Executor.lastCastID then
local dedup = Executor.lastCastDedupUntil
if dedup and GetTime() < dedup then probePush("S5_去重", 0) return end
end

local pos = chanPos
if not pos or pos < 1 then probePush("S6_无推荐", 0) return end
if Executor.protect and Executor.castLockUntil and GetTime() < Executor.castLockUntil then probePush("S7_施法锁", 0) return end

local castPos = pos
if Executor._precastLock and GetTime() < (Executor._precastLockUntil or 0) then
castPos = Executor._precastLock
end
Executor._precastLock = nil
local idx = posMap[castPos] or posMap[pos]
local rowSent = APL and APL.ActionList and APL.ActionList[castPos]
if rowSent and Engine.isMoving and Engine.isMoving() and rowNonInstant(rowSent) then
probePush("S12_移动中读条", castPos) return
end
noteItemUse(rowSent)
local f = idx and poolFrames[idx]
if f then
f:SetScript("OnAttributeChanged", nil)
f:SetScript("OnHide", nil)
f:SetScript("OnShow", nil)
markDeleted(idx)
lastSent = castPos
probePush("S9_空闲施放", castPos)
else
probePush("S10_无帧", 0)
end
end

local function chanUpdate(self, pos, poolIndex)
posMap[pos] = poolIndex
lastSent = nil
end

local function chanStage(self, s) end
--[2026-11-15 修复痛苦术链路: injectActionList 会把"单行、无条件、无字面\n 的 /cast 技能"宏行在安全段
-- 转成 spell 行(便于安全按钮直接绑技能ID); 但 directDispatch 仍按 Lua 侧 row[2]="macro" 校验按钮 type,
-- 于是每次直投都被判 "type:spell/macro" 拒绝并回退 /startattack —— 推荐长期停在鬼影缠身(48181),
-- 全程 0 施放, 旧跑测台因 /startattack "点击成功"仍判全绿。此处把转换判定收敛为一个函数,
-- 注入与直投共用同一口径。]
local function secureRowKind(row)
local t = row and row[2] or nil
if t == "macro" then
local raw = tostring(row[3] or "")
local id = tonumber(row[1]) or 0
if (not raw:find("[", 1, true)) and (not raw:find('\\n', 1, true))
and (raw:find("/cast", 1, true) or not raw:find("/", 1, true))
and id > 0 and id < 990000 then
return "spell"
end
end
return t
end
--[2026-11-13 安全按钮直投: 绕过GAP扫掠/LastPos回退, 由Lua在点击当拍直接把"当前可施放行"
-- 写入安全按钮属性. 这是零失败点击的核心: 不再执行上一次武装的陈旧技能.
-- 兼容: header.Run不可用/写入校验不符时自动回退旧GAP路径]
function Executor.directDispatch(pos, force)
--[禁区][2026-11-23 对比4.4决定性结论: 直投经 header:Execute(SecureHandlerExecute) 从不安全Lua回写受保护帧,
-- 真机战斗内触发 taint abort, pcall 拦不住, 冒泡为 bindMsgr 的 "Call failed" 使整次点击失效.
-- 4.4 释放层无此链路(纯 GAP+靶帧 disarm 选位)且稳定; 恢复 A 槽 fA:SetAttribute 驱动 GAP 后,
-- 位置已可完全由 bindMsgr 的 GAP 扫掠承担, 直投不再必要. 故停用. 保留实现便于日后复核.]
do return false end
local okVal = false -- 每次派发独立校验，禁止读取/污染 Lua 全局同名变量
Executor._ddWhy = nil
Executor._ddVal = nil
Executor._ddTry = (Executor._ddTry or 0) + 1
if Executor.useDirectDispatch == false and not force then Executor._ddWhy = "disabled" return false end
--[2026-11-21 真机env根因修复: 本客户端普通Lua帧经SecureHandler_OnLoad只获得Execute/WrapScript/UnwrapScript/
-- SetFrameRef, 没有Run字段(Run仅存在于沙箱句柄HANDLE, 见RestrictedFrames.lua:705). 原header.Run恒为nil,
-- 导致直投全部误判env失败、点击落回GAP陈旧载荷→重复施法. 普通Lua侧改用header.Execute; 安全片段内HEADER:Run不动]
if not (header and header.Execute and castBtn and APL and APL.ActionList) then Executor._ddWhy = "env" return false end
local row = APL.ActionList[pos]
if not row then Executor._ddWhy = "norow" return false end
--[2026-11-13 诊断: 定点宏(425777)直投现场]
if HuaGuDuoDB and HuaGuDuoDB.debugPower and tonumber(row[1]) == 425777 then
print(string.format("DD-ENTER t=%.2f pos=%s id=%s cd=%s", GetTime(), tostring(pos), tostring(row[1]),
tostring(Engine.getSpellCD and Engine.getSpellCD(425777))))
end
--[2026-11-13 零失败: 直投前最后一道宏文本CD门, 不依赖 rowCastable/行ID解析]
if row[2] == "macro" and type(row[3]) == "string" and Executor._macroBlock then
local nowB = GetTime()
for nmk, untilT in pairs(Executor._macroBlock) do
if nowB < untilT and row[3]:find(nmk, 1, true) then Executor._ddWhy = "macroblock:" .. nmk return false end
end
end
--[2026-11-15] 直投校验与安全段注入共用 secureRowKind: 宏行可能被安全段转成 spell 行
local wantType = secureRowKind(row)
local ok = pcall(header.Execute, header, string.format([=[
HitPos = %d
DirectPos = %d
local b = CastBtn
local r = ActionList[HitPos]
if b and r then
b:SetAttribute("type", r[2])
if r[2] == "macro" then b:SetAttribute("macrotext", r[3]) else b:SetAttribute(r[2], r[3]) end
end
]=], pos, pos))
if not ok then Executor._ddWhy = "runfail" return false end
-- 先完成类型与载荷验证；失败时必须让 chanSend 外层继续走备用执行链。
local t = castBtn:GetAttribute("type")
if t ~= wantType then Executor._ddWhy = "type:" .. tostring(t) .. "/" .. tostring(wantType) return false end
if wantType == "macro" then
local mt = castBtn:GetAttribute("macrotext")
--[2026-11-21 爆发宏修复] 期望值以注入安全段的文本为准(BURST占位行的动态段会被重建,
-- Lua侧row[3]是加载期快照), 否则回读恒不等→直投被判macrotext失败.
local expectText = (Executor._injMacroText and Executor._injMacroText[pos]) or row[3]
if mt ~= expectText and mt ~= tostring(expectText):gsub("\\n", "\n") then Executor._ddWhy = "macrotext" return false end
elseif wantType == "item" then
if tonumber(castBtn:GetAttribute("item")) ~= tonumber(row[3]) then Executor._ddWhy = "item" return false end
else
local v = castBtn:GetAttribute(wantType)
--[2026-11-13 修复直投误拒: 安全段ActionList的spell行第3列已被injectActionList改写为解析后的
-- 数值ID(如"龙鹰守护"→61847), 而Lua侧行里是技能名. 校验需按同一口径解析, 否则所有spell行
-- 都会以value被拒→退回GAP/LastPos陈旧载荷]
--[2026-11-15] wantType ~= row[2] 表示"宏行被安全段转 spell": 绑定值是 row[1] 经 resolveID 解析后的ID]
local expect
if wantType ~= row[2] then
local n = tonumber(row[1]) or 0
if n > 0 and n < 8000000 and Engine and Engine.resolveID then
local rid = Engine.resolveID(n)
if rid and rid > 0 then n = rid end
end
expect = n
else
expect = row[3]
if type(expect) == "string" then
local _, _, _, _, _, sid = Compat.SpellInfo(expect)
if sid then expect = sid elseif Engine and Engine.resolveIDByName then expect = Engine.resolveIDByName(expect) or expect end
end
end
--[2026-11-16 月火术无法释放: 按钮绑定的是injectActionList按名称桥解析出的"本角色已学ID", 而这里
-- 的期望值优先取 GetSpellInfo(技能名) 返回的原rank/重编号ID(如泰坦端月火术APL写48463, 角色实际
-- 已学ID不同). 两个数字不等 → 直投被误判 value 拒绝 → 落 /startattack, 表现为"HUD亮着月火术,
-- 不管读不读条按下去都毫无反应"; 其余瞬发ID一致故只有月火术复现.
-- 现改为: 任一侧能经名称桥归一为同一个已学ID, 或两侧解析出同名技能, 即视为绑定正确]
--[2026-11-19 校准: 参考实现的点击链**不做写后回读校验**,
-- 载荷由自己刚写入的 secure 片段保证, 按下只负责点. 我们这里保留校验但降级为"仅记录":
-- 写已经成功(header:Run 无异常)时, 回读差异绝大多数是"技能名 vs 已学ID"两端表示不同,
-- 判死会退回 6603 → 真机表现就是"HUD 亮着月火术, 按下去变成普攻/没反应".
-- 只有回读为 nil(属性根本没写进去)才继续判失败; type 校验仍严格(防止按钮被武装成错误类型)]
if not okVal then
local vId, eId = tonumber(v), tonumber(expect)
if vId and eId and Engine and Engine.resolveID then
local rv = Engine.resolveID(vId) or vId
local re = Engine.resolveID(eId) or eId
if rv == re then okVal = true end
end
if not okVal and (vId ~= nil or type(v) == "string") then
local vn = Compat.SpellName(vId or v)
local en = Compat.SpellName(eId or expect)
if vn and en and vn == en then okVal = true end
end
end
--[2026-11-19 校准: 回读值存在但不等 → 只记录不判死(载荷已是本拍刚写入的正确行);
-- 回读为 nil 说明属性没写进去, 仍按失败处理, 避免点一个空按钮]
if not okVal then
if v == nil then
Executor._ddWhy = "value(nil)"
Executor._ddVal = "/" .. tostring(expect)
return false
end
Executor._ddSoftVal = (Executor._ddSoftVal or 0) + 1
end
end
-- 只有按钮类型/载荷检查通过（或已按既有策略确认非空值可软接受）才声明本次直投已处理。
Executor._ddDispatched = true
Executor._ddOK = (Executor._ddOK or 0) + 1
--[2026-11-19 真机定位"快速点击重复施法": 投递成功后记录"实际发出去的行 vs 当时推荐/可见图标",
-- 只读观测, 不改变任何投递行为. 用于区分"推荐变了但没发出去"与"发出去的还是上一发"]
if HuaGuDuo.Trace and HuaGuDuo.Trace.dispatch then
HuaGuDuo.Trace.dispatch(pos, tonumber(row[1]) or 0, Executor._visAtClick,
Executor.lastSpellID, Executor._displayPos, "")
end
Executor.noteRowSent(pos)
return true
end

--[2026-11-13 安全兜底: 不依赖ActionList是否有6603行, 直接把按钮写成 /startattack 宏]
function Executor.directSafe(force)
--[禁区][2026-11-23 对比4.4: 直投停用, 安全兜底同样回归 4.4(不再经 header:Execute 回写, 由 GAP/LastPos 兜底)]
do return false end
--[2026-11-13 A/B回归保护: 关闭直投时不再无条件写DirectPos=-1, 否则bindMsgr最后一步会用
-- /startattack覆盖旧链路刚武装的技能. force=true 仅供旧链路的"推荐不可用"分支使用(见sendSafe),
-- 保证兼容模式下也不会回放陈旧技能]
if Executor.useDirectDispatch == false and not force then return false end
if not (header and header.Execute and castBtn) then return false end
--[2026-11-20 B-1 普攻行内化/职业语义兜底: 原逻辑无条件写/startattack, 在不含6603行的专精是错误动作——
-- 治疗系(无攻击行)会冲上去平砍敌对目标, 猎人(用9999990 /stopmacro)startattack会干扰自动射击节奏.
-- 改为按当前APL是否含6603行选择兜底宏: 含6603的DPS保持/startattack; 否则(治疗/猎人)用/stopmacro空转,
-- 与猎人9999990兜底同范式, 点击不报错、不回放陈旧技能、也不发起攻击. macroText为受控固定值, %q安全拼接]
local macroText = "/startattack"
local al = APL and APL.ActionList
if al then
local hasAttack = false
for i = 1, #al do
if tonumber(al[i][1]) == 6603 then hasAttack = true break end
end
if not hasAttack then macroText = "/stopmacro" end
end
local safeSnippet = "DirectPos = -1\nlocal b = CastBtn\nif b then\nb:SetAttribute(\"type\", \"macro\")\nb:SetAttribute(\"macrotext\", " .. ("%q"):format(macroText) .. ")\nend"
local ok = pcall(header.Execute, header, safeSnippet)
if not ok then return false end
local verified = castBtn:GetAttribute("type") == "macro" and castBtn:GetAttribute("macrotext") == macroText
if verified then Executor._ddDispatched = true end
return verified
end
--[2026-11-13 零失败: 记录本次真正命中的行(位置+行ID+时间), 供施放成功事件精确锁定合成宏行]
function Executor.noteRowSent(pos)
Executor.lastSent = pos
local list = APL and APL.ActionList
local row = list and list[pos]
local id = row and tonumber(row[1])
Executor.lastRowID = id
if id then
Executor._recentRows = Executor._recentRows or {}
local q = Executor._recentRows
q[#q + 1] = { id = id, pos = pos, t = GetTime() }
if #q > 8 then table.remove(q, 1) end
end
end

local function chanMsgProbe(self, n) end
local function chanFeedback(self, hit, gap, bc, aqi, readyFlag)
--[2026-11-13 诊断: 记录安全段反馈的信道就绪标志, 供 /hgd diag 与失效排查]
Executor._chanReady = readyFlag
--[2026-11-13 零失败: 记录本次真正命中的位置, 供施放成功事件锁定合成宏行]
if hit and hit >= 1 then Executor.noteRowSent(hit) end

if Executor._probeLast then
Executor._probeLast.hit = hit or 0
local pl = Executor.probeLog
pl[#pl + 1] = Executor._probeLast
if #pl > 120 then table.remove(pl, 1) end
Executor._probeLast = nil
end
if hit and hit >= 1 then
Executor.lastClickPos = hit
Executor.lastGAP = gap or 0

local row = APL and APL.ActionList and APL.ActionList[hit]
if row then
local sid = tonumber(row[1]) or 0
if sid > 0 then
Executor.lastCastID = sid
Executor.castLog[sid] = (Executor.castLog[sid] or 0) + 1
Executor.castTimes[sid] = GetTime()

Executor.castSeq = Executor.castSeq or {}
Executor.castSeq[#Executor.castSeq + 1] = { t = GetTime(), sid = sid, hit = hit, gap = gap or 0, rec = chanPos }
if #Executor.castSeq > 80 then table.remove(Executor.castSeq, 1) end

--[2026-11-18 GCD计时只认真实施法信号(读条START/引导START/瞬发SUCCEEDED, CLEU成功事件兜底).
-- 点击本身不再起算GCD: 被客户端拒绝的点击并不产生GCD, 若也起算会让"GCD还剩多久"长期偏离真实值,
-- 进而让 APL 的 cd(投影) 判断在按键瞬间与实际不符. 真实GCD由事件驱动, 点击只负责投递]

--[2026-10-13 急速动态适配(彻底版): castLockUntil不再用静态castTime推断,
-- 改为直接读取UnitCastingInfo/UnitChannelInfo返回的真实endTimeMs(毫秒),
-- 与模拟器c0.endMs机制一致. 瞬发技能(无读条)不设castLockUntil, 仅靠GCD锁.
-- 读条技能用真实读条结束时间, 高急速(嗜血)下castTime变化不会产生虚假锁定窗口]
local _cName, _, _, _cEndMs = Compat.CastInfo("player")
local _chName, _, _, _chEndMs = Compat.ChannelInfo("player")
local _realEndMs = _cEndMs or _chEndMs
if _realEndMs and _realEndMs > 0 then
Executor.castLockUntil = _realEndMs / 1000
Executor.lastCastDedupUntil = GetTime() + (Executor.queueWindow or 0.18)
else
Executor.castLockUntil = 0
Executor.lastCastDedupUntil = 0
end

Executor._burstOn = true
Executor._burstUntil = GetTime() + 2.5
Executor._burstTrace = {}
end
end
end
end

--[2026-11-13 性能: mapSpellToIndex原先每帧线性扫ActionList+第二轮resolveID扫描;
-- 改为按"ActionList表身份"失效的ID->位置memo, 结果与线性扫描完全一致(首个命中)]
local idxCacheList, idxCache = nil, {}
local function mapSpellToIndex(spellID)
local list = APL.ActionList
if list ~= idxCacheList then
idxCacheList, idxCache = list, {}
end
local hit = idxCache[spellID]
if hit ~= nil then return hit or nil end
local found
for i, row in ipairs(list) do
--[2026-10-19 质检修复E5: 导入APL若ID为字符串则映射静默失败, 补tonumber对齐]
if tonumber(row[1]) == spellID then found = i break end
end
--[2026-10-21 别名表接入: 直接比不中时, 两端各按"实际可学ID"再比一轮(跨rank/泰坦重编号).
-- 解析失败时保留原ID, 不会误命中, 与旧行为一致]
if not found and Engine and Engine.resolveID then
local target = Engine.resolveID(spellID) or spellID
for i, row in ipairs(list) do
local rid = tonumber(row[1])
if rid and (Engine.resolveID(rid) or rid) == target then found = i break end
end
end
idxCache[spellID] = found or false
return found
end

--[2026-11-03 P0 统一生命周期: 上下文失效场景(死亡/切专精/导入APL)统一重置入口,
-- 避免各分支只清一部分字段导致残留: 典型为死亡后protect/castLock/chanPos/_displayPos
-- 残留到复活, 推荐仍指着死亡前最后一次(常为CD中)的推荐, 高频按键连续fizzle.
-- keepDisplay=true 只清瞬态(施法锁/保护态), 保留推荐载荷, 用于脱战等不应熄灭图标的场景]
function Executor.resetContext(reason, keepDisplay)
Executor.protect = false
Executor.castLockUntil = 0
Executor.castRemain = nil
Executor._wasCasting = false
Executor._inCasting = false
Executor._precastT = nil
Executor._precastLock = nil
Executor._precastLockUntil = nil
Executor.lastCastDedupUntil = 0
Executor._lastGCDRecTime = nil
Executor._confirmCand = nil
Executor._confirmCount = nil
if not keepDisplay then
chanPos = nil
Executor._displayPos = nil
Executor.lastSpellID = 0
Executor.lastIcon = nil
Executor.lastMacro = ""
Executor.lastItemSlot = nil
Executor.chanID = nil
Executor._lastCastID = nil
Executor._lastInstantID = nil
HuaGuDuo.DebugSnapshot = nil
end
Executor._resetReason = reason
Executor._resetAt = GetTime()
Executor._deadState = nil
if reason == "dead" or reason == "dead_event" then Executor._deadState = true end
end

--[2026-11-03 P0 统一闸门: 点击投递前"当前一定执行不了"的统一判定, 供chanSend复用.
-- 只拦注定失败的状态(死亡/无推荐); 移动中读条必须按真实投递位置(castPos)判定,
-- 仍由chanSend下方的S12处理, 避免预读锁定位置与显示位置不同时误拦瞬发]
function Executor.clickGate(pos)
--[M7 载具战: autoOff/custom 档在载具内吞掉推荐按键(只提示、不代打);
-- 放在最前面, 避免"无推荐"分支把载具态误记成 S6_无推荐(诊断口径失真)]
if Executor._vehiclePaused then return "S20_载具暂停" end
if not pos or pos < 1 then return "S6_无推荐" end
if UnitIsDead("player") or UnitIsGhost("player") then return "S13_死亡" end
return nil
end

--[2026-11-12 彻底移除序列模式: 推荐只保留 APL 优先级一条路径]
--[2026-11-03 爆发策略接入: 策略判定"现在不该开爆发"时, 只临时关闭当前专精的爆发配置键,
-- 让APL自然回落出普通循环推荐; 求值结束立即恢复原值, 不污染配置/不影响其他模块.
-- 这样无需改动几十个APL的爆发condition, 所有专精(含导入APL)统一受策略约束.]
local function callAPLWithBurstPolicy(apl, extra, extraNames)
	local BP = HuaGuDuo.BurstPolicy
	if not BP or not apl or type(apl.config) ~= "table" then
		--[2026-11-04 技能自动释放开关: 求值统一走屏蔽包装(被关闭技能在该帧内表现为长CD不可用),
		-- 使APL自身优先级判定跳过它并回落下一分支, 避免事后替换成无关技能导致循环卡死]
		return withCastOffMask(apl.Callback, extra, extraNames)
	end
	--[2026-11-03 策略门控(含错峰/急速重叠): 返回本帧需临时关闭的爆发键; 空表=不干预]
	local keys = BP.GetBlockedKeys(apl)
	if not keys or #keys == 0 then
		return withCastOffMask(apl.Callback, extra, extraNames)
	end
	local had, vals = {}, {}
	for i = 1, #keys do
		local k = keys[i]
		had[k] = (apl.config[k] ~= nil)
		vals[k] = apl.config[k]
		apl.config[k] = false
	end
	local ok, result = withCastOffMask(apl.Callback, extra, extraNames)
	for i = 1, #keys do
		local k = keys[i]
		if had[k] then apl.config[k] = vals[k] else apl.config[k] = nil end
	end
	return ok, result
end

--[2026-11-12 零失败点击: 统一"这一行现在按下去会不会失败"的判定.
-- 失败来源: 技能CD/充能、资源不足、距离、移动读条、目标死亡、物品CD、宏条件不满足(nochanneling/stance/@focus...).
-- 判定命中就重选下一候选; 让HUD只暴露"现在必定能按出去"的技能, 从根源消灭fizzle]
local rowCacheList, rowCache, rowCacheIdx = nil, {}, {}

local function refreshRowCache()
local list = APL and APL.ActionList
if list == rowCacheList then return end
rowCacheList, rowCache, rowCacheIdx = list, {}, {}
if list then
for i = 1, #list do
local id = tonumber(list[i][1])
if id and not rowCache[id] then rowCache[id] = list[i]; rowCacheIdx[id] = i end
end
end
end

local function cleanSpellName(s)
s = tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")
s = s:gsub("^!", "")
s = s:gsub("%s*%([^)]*等级[^)]*%)%s*$", "")
s = s:gsub("%s*%(%s*[Rr]ank[^)]*%)%s*$", "")
s = s:gsub("%s*%(种族特长%)%s*$", "")
return s
end

local function slotCastable(slot)
slot = tonumber(slot)
if not slot or slot <= 0 then return false end
if not GetInventoryItemID or not GetInventoryItemID("player", slot) then return false end
--[M1: 装备槽冷却选路交给 Compat; 接口缺失返回 nil, 视为可施放]
local s = Compat and Compat.InventoryCooldown("player", slot)
if s and s > 0 then return false end
return true
end

local function itemNameCastable(name)
if not (Engine.USE_ITEM_IDS and GetItemCount) then return false end
local iid = Engine.USE_ITEM_IDS[name]
if not iid then return false end
local ok, n = pcall(GetItemCount, iid, true)
if not ok or (tonumber(n) or 0) <= 0 then return false end
--[M1: 物品冷却选路交给 Compat; 接口缺失返回 nil, 视为可施放]
local s = Compat and Compat.ItemCooldown(iid)
if s and s > 0 then return false end
return true
end

--[2026-11-13 读条专精回归修复: 本客户端在GCD期间会把GCD剩余当作技能CD返回(真机实测一致).
-- 不能用"cd-gcd"或"gcd+0.2"这类剩余时长近似(会把真CD 0.6~1.5s的技能放行→cd fizzle),
-- 改为与GCD探针61304比对"起止是否同一次GCD": 是则视为该技能自身无CD, 否则按真实CD判定]
local function isGcdPair(s, d)
if not s or not d or s <= 0 or d <= 0 then return false end
local gs, gd = Compat.SpellCooldown(61304)
if gs and gs > 0 and gd and gd > 0 then
local grem = gs + gd - GetTime()
local rem = s + d - GetTime()
return grem > 0 and grem <= 2 and d <= 2 and math.abs(rem - grem) <= 0.2
end
return d <= 1.5
end

local function spellIDCastable(id, name, targetUnit)
id = tonumber(id)
Executor._rcId = id
Executor._rcWhy = nil
if not id or id <= 0 then Executor._rcWhy = "id" return false end
if id == 6603 then return true end
--[2026-11-13 诊断: 邪DK枯萎凋零/惩戒骑资源与CD判定现场(需 HuaGuDuoDB.debugPower=true)]
if HuaGuDuoDB and HuaGuDuoDB.debugPower then
local dbgIds = { [49938] = true, [43265] = true, [35395] = true, [53408] = true, [425777] = true }
if dbgIds[id] then
local okU, uU = pcall(IsUsableSpell, Engine.resolveID and Engine.resolveID(id) or id)
print(string.format("ROWC t=%.2f id=%s rid=%s known=%s canUse=%s usable=%s cd=%s",
GetTime(), tostring(id), tostring(Engine.resolveID and Engine.resolveID(id)), tostring(Engine.isKnownSpell and Engine.isKnownSpell(id)),
tostring(Engine.canUse and Engine.canUse(id, APL)), tostring(okU and uU),
tostring(Engine.getSpellCD and Engine.getSpellCD(id))))
end
end
--[2026-11-12 零失败: 祈求圣光服务端10s CD(客户端读不到), 由施放事件自跟踪]
if id == 1298728 and Executor._prayerCastAt and (GetTime() - Executor._prayerCastAt) < 9.5 then Executor._rcWhy = "prayer" return false end
--[2026-11-13 零失败: 已确认的服务端CD技能, 施放后按登记时长封锁]
if Executor.SERVER_CD and Executor.SERVER_CD[id] and Executor._serverCastAt and Executor._serverCastAt[id]
and (GetTime() - Executor._serverCastAt[id]) < (Executor.SERVER_CD[id] - 0.5) then Executor._rcWhy = "servercd" return false end
if id >= 8000000 then return true end
if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then Executor._rcWhy = "dead" return false end
if Engine.isKnownSpell and not Engine.isKnownSpell(id) then Executor._rcWhy = "known" return false end
if Engine.canUse and not Engine.canUse(id, APL) then Executor._rcWhy = "canuse" return false end
--[2026-11-13 零失败: 资源直查, 弥补IsUsableSpell在部分客户端/宠物资源上的滞后]
--[2026-11-16 重编号/不同rank: 资源/充能查询同样用本角色已学ID, 客户端对未知ID返回空 →
-- 资源门被静默跳过(资源不足仍被推荐→power fizzle), 有充能的技能被当成无充能而提前判死]
local resID = (Engine.resolveID and Engine.resolveID(id)) or id
local okc, costs = pcall(GetSpellPowerCost, resID)
if okc and type(costs) == "table" and costs[1] then
local need = tonumber(costs[1].cost) or 0
local pt = costs[1].type
if need > 0 and pt and UnitPower then
--[2026-11-13 零失败: GCD内会排队, 法力类技能按1.15倍预扣, 避免执行时资源已被花掉]
local gcdNow = Engine.getGCD and Engine.getGCD() or 0
if pt == 0 and gcdNow > 0.15 then need = need * 1.15 end
if UnitPower("player", pt) < need then Executor._rcWhy = "power:" .. tostring(math.floor(need)) return false end
end
end
local cd = 0
--[2026-11-17 月火术(泰坦重编号)无法释放的真正闸门: 原来用APL原ID查冷却, 原ID在本端不可学 →
-- 客户端返回0,0,0 → 走 else 分支取名称桥解析后的剩余CD; 而本客户端 GCD 期间会把"GCD剩余"当作
-- 技能自身CD返回 → 该技能在整个GCD内被判 cd>0.2 不可施放, 点击直接落安全行(连排队都不给),
-- 表现就是"HUD亮着月火术, 不管读不读条按下去都没反应", 且只有原ID≠已学ID的技能复现.
-- 现在与其它技能完全同口径: 直接用已学ID查冷却, GCD探针对比(isGcdPair)照常过滤;
-- 兜底路径再按"剩余量≈GCD剩余"补一次过滤, 避免同名/解析路径把这个客户端缺陷带回来]
local rawS, rawD = Compat.SpellCooldown(resID)
if rawS and rawS > 0 and rawD and rawD > 0 then
--[GCD期客户端返回的是GCD本身: 与探针同一次GCD时视为技能自身无CD(瞬发proc不再被误拒)]
if not isGcdPair(rawS, rawD) then cd = rawS + rawD - GetTime() end
else
cd = (Engine.getSpellCD and Engine.getSpellCD(id)) or 0
if cd > 0 then
--[2026-11-19 真机实证(clicklog): 本客户端 GCD 期间把"GCD剩余"当作技能自身CD返回,
-- 而 61304 在本客户端恒为 0(模型 §1.1), 原过滤完全失效 → 读条中按月火术被判 cd>0.2 →
-- 点击兜底成 6603(按了没反应/只能重复放上一发). 现改为先用插件自己的权威时钟判断:
-- 剩余量与 Engine.getGCD() 接近即视为 GCD(技能自身无CD); 61304 探针仅在可读时做二次确认]
local g = (Engine.getGCD and Engine.getGCD()) or 0
if g > 0.05 and math.abs(cd - g) <= 0.25 then
cd = 0
else
local gs, gd = Compat.SpellCooldown(61304)
if gs and gd and gs > 0 and gd > 0 then
local gcdRemain = gs + gd - GetTime()
if gcdRemain > 0 and gcdRemain <= 2 and math.abs(cd - gcdRemain) < 0.15 then cd = 0 end
end
end
end
end
if cd and cd > 0.2 then
local charges = Compat and Compat.SpellCharges(resID)
if not (charges and charges > 0) then
if HuaGuDuoDB and HuaGuDuoDB.debugPower and id == 425777 then
print(string.format("ROWC-CDBLOCK t=%.2f id=%s cd=%.2f charges=%s", GetTime(), tostring(id), cd, tostring(charges)))
end
Executor._rcWhy = "cd:" .. string.format("%.2f", cd)
return false
end
end
--[2026-11-18 重编号/不同rank: 名称/读条时间按已学ID取, 否则原ID不在本端DBC时 nm/castTime 为nil,
-- 会让"移动中读条"与射程判定直接跳过(移动中照样推荐读条技能 → 点不出)]
local nm = Compat.SpellName(resID)
local castTime = Compat.SpellCastTime(resID)
--[2026-11-13 零失败: 优先用调用方传入的宏/行内技能名查服务端CD表,
-- 避免 GetSpellInfo(id) 解析到重编号ID后名称不一致导致漏封]
local checkName = name or nm
if checkName and Executor.SERVER_CD_NAME and Executor.SERVER_CD_NAME[checkName] and Executor._serverCastAt and Executor._serverCastAt[checkName]
and (GetTime() - Executor._serverCastAt[checkName]) < (Executor.SERVER_CD_NAME[checkName] - 0.5) then Executor._rcWhy = "servercdname" return false end
nm = nm or name
--[2026-11-13 零失败: 杀戮命令依赖宠物存活]
if id == 34026 or (nm and nm:find("杀戮命令", 1, true)) then
if not UnitExists("pet") or UnitIsDeadOrGhost("pet") then Executor._rcWhy = "pet" return false end
end
--[2026-11-12 零失败: 按名再查一次CD. 部分技能(如元素萨60043/猫德48566)APL行ID与
-- 客户端实际施放ID/重编号ID不一致, 只查行ID会漏报冷却; 名称查询与点击路径同源]
if nm then
local ns, nd = Compat.SpellCooldown(nm)
if ns and ns > 0 and nd and nd > 0 and not isGcdPair(ns, nd) and (ns + nd - GetTime()) > 0.2 then
local charges = Compat and Compat.SpellCharges(nm)
if not (charges and charges > 0) then Executor._rcWhy = "cdname:" .. string.format("%.2f", ns + nd - GetTime()) return false end
end
end
targetUnit = targetUnit or "target"
--[2026-11-13 零失败: 真言术盾类技能在目标有"虚弱灵魂"时客户端CD仍显示就绪, 直接判定不可施放]
if nm and nm:find("盾", 1, true) and targetUnit ~= "player" and targetUnit ~= "cursor" then
for i = 1, 40 do
local dn = Compat.AuraScan(targetUnit, i, true)
if not dn then break end
if dn == "虚弱灵魂" or dn == "Weakened Soul" then Executor._rcWhy = "weakened" return false end
end
end
if targetUnit ~= "player" and targetUnit ~= "cursor" then
local moving = (Engine.isMoving and Engine.isMoving()) or (GetUnitSpeed and (GetUnitSpeed("player") or 0) > 0)
if moving and (castTime or 0) > 0 then Executor._rcWhy = "moving" return false end
--[2026-11-18 4.4对照: 4.4点击路径没有射程门, 5.0新增. 本客户端按名字查射程偶发返回0(名称映射/重编号),
-- 会把明明在范围内的技能永久判死(与月火术现象一致). 改为先按已学ID查, ID查不到再用名称;
-- 只有在明确返回0(不是nil)时才拦]
--[M2: "先 ID 后名称"的兜底已内置在 Compat.SpellInRange, 调用点不再写两段查询,
-- 也不再探测 IsSpellInRange 是否存在(缺该接口的端返回 nil = 不拦)]
if nm then
local r = Compat.SpellInRange(resID, targetUnit)
if r == 0 then Executor._rcWhy = "range" return false end
end
end
return true
end

local function macroCondToken(tok, unit)
local neg = false
if tok:sub(1, 1) == "!" then neg = true; tok = tok:sub(2) end
local pass
local at = tok:match("^@(.+)$") or tok:match("^target=(.+)$")
if at then
--[2026-11-19 交叉验证修复: 暴雪宏条件不区分大小写, 插件写 [@Cursor]/[@Player] 合法;
-- 原实现只认小写 cursor/player, 整行被 rowCastable 判不可施放 →
-- 自然之力(/cast [@Cursor] 自然之力)等宏永远进不了按钮("推荐有但点不出")。
-- 仅对 cursor/player 做大小写归一, 其它单位 token 保持原样(避免改变既有判定面)。]
local atLc = at:lower()
if atLc == "cursor" or atLc == "player" then
unit = atLc
pass = true
else
unit = at
pass = UnitExists(at) and true or false
end
elseif tok:match("^stance:") or tok:match("^form:") then
local list = tok:gsub("^stance:", ""):gsub("^form:", "")
local form = GetShapeshiftForm and GetShapeshiftForm() or 0
pass = ("/" .. form .. "/"):find("/" .. list .. "/", 1, true) ~= nil
if not pass then
for n in list:gmatch("%d+") do if tonumber(n) == form then pass = true break end end
end
elseif tok == "nochanneling" or tok:match("^nochanneling:") then
local want = tok:match("^nochanneling:(.+)$")
local ch = Compat.ChannelInfo("player")
pass = (ch == nil) or (want ~= nil and ch ~= want)
elseif tok == "channeling" or tok:match("^channeling:") then
local want = tok:match("^channeling:(.+)$")
local ch = Compat.ChannelInfo("player")
pass = ch ~= nil and (want == nil or ch == want)
elseif tok == "harm" then pass = UnitCanAttack and UnitCanAttack("player", unit) and true or false
elseif tok == "help" then pass = UnitCanAssist and UnitCanAssist("player", unit) and true or false
elseif tok == "exists" then pass = UnitExists(unit) and true or false
elseif tok == "nodead" then pass = UnitExists(unit) and not UnitIsDeadOrGhost(unit)
elseif tok == "dead" then pass = (not UnitExists(unit)) or UnitIsDeadOrGhost(unit)
elseif tok == "combat" then pass = UnitAffectingCombat("player") and true or false
elseif tok == "nocombat" then pass = not UnitAffectingCombat("player")
--[2026-11-13 零失败: 补齐 group 系宏条件. 旧实现未识别 group:raid → 落到"未知条件=真",
-- 使"/cast [@cursor] 陷阱发射器：爆炸陷阱\n/use [@cursor,combat,group:raid] 炸弹"的
-- /use 行恒成立 → 陷阱本体在CD时仍被判定可施放, 点击后 cd fizzle(兽王猎长战6次)]
elseif tok == "group" then pass = (IsInGroup and IsInGroup()) and true or false
elseif tok == "group:party" then pass = (IsInGroup and IsInGroup()) and not (IsInRaid and IsInRaid()) and true or false
elseif tok == "group:raid" then pass = (IsInRaid and IsInRaid()) and true or false
elseif tok == "mounted" then pass = IsMounted and IsMounted() and true or false
elseif tok == "swimming" then pass = IsSwimming and IsSwimming() and true or false
elseif tok == "flyable" then pass = IsFlyableArea and IsFlyableArea() and true or false
elseif tok:match("^equipped:") then
local slot = tonumber(tok:match("^equipped:(%d+)$"))
pass = slot ~= nil and GetInventoryItemID ~= nil and GetInventoryItemID("player", slot) ~= nil
else
pass = true
end
if neg then pass = not pass end
return pass, unit
end

local function macroCondGroup(g)
local unit = "target"
for tok in g:gmatch("[^,]+") do
tok = tok:gsub("^%s+", ""):gsub("%s+$", "")
if tok ~= "" then
local ok
ok, unit = macroCondToken(tok, unit)
if not ok then return false end
end
end
return true
end

local function macroLinePass(args)
local any = false
for g in args:gmatch("%[([^%]]*)%]") do
any = true
if macroCondGroup(g) then return true end
end
return not any
end

local function macroCastable(text)
text = tostring(text or ""):gsub("\\n", "\n")
for line in text:gmatch("[^\r\n]+") do
local cmd, args = line:match("^%s*/([%w]+)%s*(.*)$")
if cmd then
cmd = cmd:lower()
if macroLinePass(args) then
if cmd == "cast" or cmd == "castsequence" then
local rest = args:gsub("%[[^%]]*%]", " "):gsub("^%s+", ""):gsub("%s+$", "")
if cmd == "castsequence" then rest = rest:gsub("^%S+%s+", "") end
local name = cleanSpellName(rest:match("^([^,;]+)"))
if name ~= "" then
local _, _, _, _, _, id = Compat.SpellInfo(name)
if not id and Engine.resolveIDByName then id = Engine.resolveIDByName(name) end
local tu = args:match("@([%w]+)") or "target"
if id and spellIDCastable(id, name, tu) then return true end
end
elseif cmd == "use" then
local arg = args:gsub("%[[^%]]*%]", " "):gsub("^%s+", ""):gsub("%s+$", "")
local slot = tonumber(arg)
if slot and slotCastable(slot) then return true end
if arg ~= "" and itemNameCastable(arg) then return true end
elseif cmd == "cqs" or cmd == "startattack" or cmd == "petattack" or cmd == "targetenemy"
or cmd == "target" or cmd == "targetlasttarget" or cmd == "stopcasting" or cmd == "stopmacro"
or cmd == "cancelaura" or cmd == "petdefensive" or cmd == "petfollow" then
return true
end
end
end
end
return false
end

local function macroSpellNames(text)
local set = {}
text = tostring(text or ""):gsub("\\n", "\n")
for line in text:gmatch("[^\r\n]+") do
local rest = line:match("^%s*/[Cc][Aa][Ss][Tt]%s+(.*)$")
if not rest then rest = line:match("^%s*/[Cc][Aa][Ss][Tt][Ss][Ee][Qq][Uu][Ee][Nn][Cc][Ee]%s+(.*)$") end
if rest then
rest = rest:gsub("%[[^%]]*%]", " ")
local name = cleanSpellName(rest:match("^([^,;]+)"))
if name ~= "" then set[name] = true end
end
end
return set
end

function Executor.rowCastable(id)
id = tonumber(id)
Executor._rcId = id
Executor._rcWhy = nil
if not id or id == 0 then Executor._rcWhy = "id" return false end
refreshRowCache()
local row = rowCache[id]
if not row then
-- 缓存未建立/暂缺不等于技能不可施放；保留原先放行语义，但显式标记未知状态供诊断。
Executor._rcWhy = "cache-miss"
return true, "unknown"
end
--[2026-11-13 零失败: 已成功施放的合成宏行, 按技能名对应服务端CD封锁, 防止长战重复推荐]
local rc = Executor._rowCastAt and Executor._rowCastAt[id]
if rc then
local nmRow = row[3]
if row[2] == "macro" then
local ns = macroSpellNames(row[3])
for k in pairs(ns) do nmRow = k break end
end
local cdRow = (nmRow and Executor.SERVER_CD_NAME and Executor.SERVER_CD_NAME[nmRow]) or (Executor.SERVER_CD and Executor.SERVER_CD[id]) or 0
if cdRow > 0 and (GetTime() - rc) < (cdRow - 0.5) then Executor._rcWhy = "rowcast" return false end
end
if row[2] == "macro" then
--[2026-11-13 零失败: 宏文本级封锁, 不依赖合成行ID/名称解析, 直接命中长CD宏]
if Executor._macroBlock and type(row[3]) == "string" then
local nowB = GetTime()
for nmk, untilT in pairs(Executor._macroBlock) do
if nowB < untilT and row[3]:find(nmk, 1, true) then Executor._rcWhy = "macroblock" return false end
end
end
if macroCastable(row[3]) then
--[2026-11-13 资源竞态修复: 宏行按名施放时, Engine.canUse 走"宏行只查学会"的短路, 不校验符文/
-- 法力——GCD 内推荐后到执行时资源已被前一发吃掉, 表现为 power fizzle(邪DK长战112次).
-- 这里按"宏内第一个/cast技能名"解析出客户端真正要施放的ID, 补一次 IsUsableSpell 资源门.
-- 必须用按名解析后的ID而非行ID: 行ID可能只是占位/旧rank, 与执行ID不同域]
do
local firstNm
for nmLine in tostring(row[3]):gsub("\\n", "\n"):gmatch("[^\r\n]+") do
local rest = nmLine:match("^%s*/[Cc][Aa][Ss][Tt]%s+(.*)$")
if rest then
rest = rest:gsub("%[[^%]]*%]", " ")
local nm0 = cleanSpellName(rest:match("^([^,;]+)"))
if nm0 ~= "" then firstNm = nm0 break end
end
end
if firstNm then
local _, _, _, _, _, castID = Compat.SpellInfo(firstNm)
if not castID and Engine.resolveIDByName then castID = Engine.resolveIDByName(firstNm) end
--[2026-11-15 宏内层CD门: 行内首技能(图标所展示的主技能)仍在CD时不得作为推荐.
-- 原实现 macroCastable 只要宏里"任意一条"可放就返回真, 于是 "/cast 嗜血\n/cast !英勇打击"
-- 在嗜血CD中仍被推荐(图标显示嗜血), 点击实际放的是英勇打击 —— 显示与预期不一致.
-- 这里只加"首技能CD"门(不查资源, 避免GCD内资源竞态把可排队的填充技打掉):
-- 按"GCD结束后还剩多少CD"比较 HGD_cdOf 同一口径, <=0.45s 视为可在排队窗口内放出.]
do
local rem = 0
local cS, cD = Compat.SpellCooldown(castID or firstNm)
if cS and cD and cD > 0 and not isGcdPair(cS, cD) then rem = cS + cD - GetTime() end
local nS, nD = Compat.SpellCooldown(firstNm)
if nS and nD and nD > 0 and not isGcdPair(nS, nD) then
local nrem = nS + nD - GetTime()
if nrem > rem then rem = nrem end
end
if Executor.SERVER_CD_NAME and Executor.SERVER_CD_NAME[firstNm] and Executor._serverCastAt
and Executor._serverCastAt[firstNm] then
local srem = Executor.SERVER_CD_NAME[firstNm] - (GetTime() - Executor._serverCastAt[firstNm])
if srem > rem then rem = srem end
end
if rem > 0 then
-- 统一口径: 只看首技能真实剩余CD(与点击时是否GCD无关). 图标展示的主技能必须现在就绪;
-- gcd 内的排队由 APL 自行用 cdOf(rem-lock) 预判, 这里不再二次放宽, 否则会出现
-- "图标亮着主技能但CD还剩1s、点下去没反应"的显示误导(射击猎爆炸射击/狂暴战嗜血实测).
if rem > 0.45 then
local charges = Compat and Compat.SpellCharges(castID or firstNm)
if not (charges and charges > 0) then
if HuaGuDuoDB and HuaGuDuoDB.debugPower then
print(string.format("ROWMAC-PRICD t=%.2f id=%s cast=%s cid=%s rem=%.2f",
GetTime(), tostring(id), tostring(firstNm), tostring(castID), rem))
end
Executor._rcWhy = "macrofcd:" .. string.format("%.2f", rem)
return false
end
end
end
end
if castID and Engine.isKnownSpell and Engine.isKnownSpell(castID) then
--[只对"地面/自身定点"宏行(@player/@cursor, 如枯萎凋零/亡者大军/祈求圣光)做资源门:
-- 这类技能不占平砍填充位, 资源不足时按下去必 power fizzle; 而cd=0的平砍填充符文技
-- (鲜血打击/天灾打击)在GCD内被拒会让推荐掉到startattack, 丢失本可排队的下一发
-- (实测邪DK 120s施放77→56), 故不对其加门]
local castText = tostring(row[3])
if castText:find("@player", 1, true) or castText:find("@cursor", 1, true) then
local okU, usableU = pcall(IsUsableSpell, castID)
if okU and usableU == false then
--[诊断开关: HuaGuDuoDB.noRuneGate=true 时跳过本资源门, 用于A/B对比]
if HuaGuDuoDB and not HuaGuDuoDB.noRuneGate then
if HuaGuDuoDB.debugPower then
print(string.format("ROWMAC-REJ t=%.2f id=%s cast=%s cid=%s", GetTime(), tostring(id),
tostring(firstNm), tostring(castID)))
end
return false
end
end
end
end
end
end
return true
end
return false
end
if row[2] == "item" then
return slotCastable(tonumber(row[3]) or (id > 0 and id < 30 and id) or 0)
end
if row[2] == "spell" then return spellIDCastable(id, row[3], "target") end
return spellIDCastable(id, row[3], "target")
end

function Executor.fallbackIndex()
refreshRowCache()
local id = 6603
if rowCache[id] and Executor.rowCastable(id) then return rowCacheIdx[id] end
return nil
end

function Executor.repickIndex(curID)
if not (APL and APL.ActionList) then return nil end
refreshRowCache()
local extra = {}
local extraNames = {}
local pcm = Executor.postCastMask and Executor.postCastMask()
if pcm then for k in pairs(pcm) do extra[k] = true end end
local id = tonumber(curID)
--[2026-11-13 性能: 保留原6轮上限, 新增"结果无进展即停". APL持续返回同一行时
-- (邪DK符文不足等)不再白跑剩余轮次; 有进展时行为与原来完全一致]
local seen = {}
for _ = 1, 6 do
if not id or id == 0 then break end
if Executor.rowCastable(id) then return rowCacheIdx[id] end
if seen[id] then break end
seen[id] = true
extra[id] = true
local row = rowCache[id]
if row and row[2] == "macro" then
local ns = macroSpellNames(row[3])
for k in pairs(ns) do
extraNames[k] = true
local _, _, _, _, _, sid = Compat.SpellInfo(k)
if not sid and Engine.resolveIDByName then sid = Engine.resolveIDByName(k) end
if sid then extra[sid] = true end
end
elseif row and type(row[3]) == "string" and row[3] ~= "" then
--[2026-11-12 零失败: 技能行也按名字屏蔽——APL内部常按中文名查CD, 只屏蔽行ID会漏]
extraNames[row[3]] = true
end
local ok, r = callAPLWithBurstPolicy(APL, extra, extraNames)
if not ok or not r or r == 0 then break end
local nid = tonumber(r)
if nid == id then break end
id = nid
end
if id and id ~= 0 and Executor.rowCastable(id) then return rowCacheIdx[id] end
return nil
end

--[2026-11-22 P1-02 副技能只读接口: 复用已验证的 repickIndex(屏蔽当前主推荐再求值),
-- 返回"下一个可施放技能"的 ID 与图标; 纯只读不写任何状态, 仅供 secondaryIcon 展示.
-- 无副推荐(全 CD/无 APL)返回 nil.]
function Executor.getNextSpell()
if not (APL and APL.ActionList) then return nil end
local mainID = tonumber(Executor._lastEvalSpell or Executor.lastSpellID)
if not mainID or mainID == 0 then return nil end
local ok, idx = pcall(Executor.repickIndex, mainID)
if not ok or not idx then return nil end
local row = APL.ActionList[idx]
if not row then return nil end
local sid = tonumber(row[1])
if not sid or sid == 0 or sid == mainID then return nil end
local tex
if sid > 0 then
local rid = Engine.resolveID and Engine.resolveID(sid) or sid
local _, t = pcall(GetSpellTexture, rid)
tex = t
end
if not tex then tex = row[4] end
return sid, tex
end

--[2026-11-22 HUD 推荐队列只读接口: 从当前推荐开始返回后继链(最多 maxN 项),
-- 逐项累积屏蔽后重新求值, 与 getNextSpell 同源但可拿到多项. 纯只读, 不写决策状态.
-- 每项 { id, icon, name }. 求值代价高于单项接口, 调用方必须自行节流(建议 ≥0.5s).]
function Executor.getRecommendationChain(maxN)
	local out = {}
	if not (APL and APL.ActionList) then return out end
	local mainID = tonumber(Executor._lastEvalSpell or Executor.lastSpellID)
	if not mainID or mainID == 0 then return out end
	maxN = math.max(1, math.min(6, tonumber(maxN) or 3))
	refreshRowCache()
	local extra, extraNames = {}, {}
	local pcm = Executor.postCastMask and Executor.postCastMask()
	if pcm then for k in pairs(pcm) do extra[k] = true end end
	local id, seen = mainID, {}
	for _ = 1, maxN do
		local idx, row = rowCacheIdx[id], rowCache[id]
		if not idx or not row or seen[id] then break end
		seen[id] = true
		local tex
		if id > 0 then
			local rid = (Engine and Engine.resolveID and Engine.resolveID(id)) or id
			local okT, t = pcall(GetSpellTexture, rid)
			if okT then tex = t end
		end
		if not tex then tex = row[4] end
		local nm = row[3]
		if row[2] == "macro" and type(nm) == "string" then
			local first = nm:gsub("\\n", "\n"):match("/[Cc][Aa][Ss][Tt]%s+([^\r\n]+)")
			if first then
				first = first:gsub("%[[^%]]*%]", " ")
				nm = cleanSpellName(first:match("^([^,;]+)"))
			end
		end
		out[#out + 1] = { id = id, icon = tex, name = nm }
		-- 屏蔽本行后再求下一项
		extra[id] = true
		if row[2] == "macro" then
			local ns = macroSpellNames(row[3])
			for k in pairs(ns) do
				extraNames[k] = true
				local _, _, _, _, _, sid = Compat.SpellInfo(k)
				if not sid and Engine.resolveIDByName then sid = Engine.resolveIDByName(k) end
				if sid then extra[sid] = true end
			end
		elseif type(row[3]) == "string" and row[3] ~= "" then
			extraNames[row[3]] = true
		end
		local ok2, r = callAPLWithBurstPolicy(APL, extra, extraNames)
		if not ok2 or not r or r == 0 then break end
		local nid = tonumber(r)
		if not nid or nid == id then break end
		id = nid
	end
	return out
end

--[2026-11-06 切换提速(定案): 切换判定只看"上一个技能有没有放出去", 不看客户端CD有没有上报.
-- 玩家一旦施放某技能(Event/CLEU 双通道记录), 本次GCD内它就从APL候选里消失,
-- HUD当拍换到下一个技能; 本次GCD一结束立即解除, 交还APL正常判定.
-- 排除项: 读条/引导技能(GCD从读条开始算, 读完时本就该显示它自己)、off-GCD技能、6603平砍]
--[注: 挂Executor表而不是新增文件级local——updateRecommend已接近Lua5.1的60 upvalue上限]
function Executor.postCastMask()
local id = Executor._justCastID
if not id then return nil end
--[4.4对照开关: /hgd fast 可整体关闭本机制, 回到4.4的纯优先级行为做A/B对比]
if Executor.noFastSwitch then return nil end
--[2026-11-06 修正: 原用 Engine.getGCD()>0 判定"本次GCD仍在进行", 但本客户端GCD检测不可靠
-- (Engine 内已有"假报GCD"的注释), 释放瞬间若返回0则屏蔽失效, 表现就是图标慢半拍不切换.
-- 改为纯时间窗: 施放后0.9s内都算"刚放完"(覆盖1.0s急速GCD与1.5s基础GCD的前半段)]
if (GetTime() - (Executor._justCastAt or 0)) > 0.9 then
Executor._justCastID = nil
return nil
end
if id <= 0 or id >= 8000000 or id == 6603 then return nil end
if Engine.isOffGCD and Engine.isOffGCD(id) then return nil end
local ct = Compat.SpellCastTime(id)
if ct > 0 then return nil end
--[客户端已经上报该技能自身CD时不必掺和: APL 的 cd() 自然会让它落选]
local st = Compat.SpellCooldown(id)
if st and st > 0 then
Executor._justCastID = nil
return nil
end
local m = { [id] = true }
local rid = Engine.resolveID and Engine.resolveID(id)
if rid and rid ~= id then m[rid] = true end
return m
end

function Executor.forceBurst(seconds)
	local BP = HuaGuDuo.BurstPolicy
	if BP then return BP.ForceNow(seconds) end
end

updateRecommend = function(force)

--[2026-11-03 P0 统一生命周期: 切专精挂起(战斗中PendingAPL)期间旧APL已与角色实际技能不符,
-- 原实现直接return会把上一拍推荐(常为CD中的技能)定格, 持续fizzle. 现熄灭一次推荐载荷,
-- 按键走"无推荐"空转, 脱战后PendingAPL生效再自然恢复]
if Executor._specSwitching then
if chanPos ~= nil or Executor._displayPos ~= nil or (Executor.lastSpellID or 0) ~= 0 then
Executor.resetContext("pending_spec")
end
return
end

--[2026-11-01 校准: APL回调连续报错熔断(UPDATE_PENALTY 思路).
-- 连续报错说明APL进入异常状态, 每帧报错会刷屏并拖慢帧率; 达阈值后暂停求值一段时间,
-- 期间清空推荐载荷(UI走无推荐熄灭), 到期自动恢复并打印一次恢复提示]
if Executor._cbPausedUntil then
if GetTime() < Executor._cbPausedUntil then return end
Executor._cbPausedUntil = nil
print("花咕朵: APL 连续报错已结束, 恢复推荐")
end
--[2026-11-01 校准: 消耗品使用失败判定(SKIP_SEC 熔断).
-- chanSend投递含/use的宏时记录点击时刻与背包数量; 0.8秒后数量未减少 → 使用失败
-- (距离/LoS/战斗中禁用/物品被占用), 熔断该物品30秒, 期间APL的 HGD_getItemCD 门恒不过]
do
local iw = Executor._itemWatch
if iw and GetTime() >= iw.t + 0.8 then
Executor._itemWatch = nil
local nowCount = 0
if GetItemCount then
local okC, cC = pcall(GetItemCount, iw.id, true)
if okC then nowCount = tonumber(cC) or 0 end
end
if nowCount >= iw.count and Engine.markItemFail then Engine.markItemFail(iw.id) end
end
end

--[2026-10-13 Bug修复: 关闭"启用插件"后仅点击链路(chanSend)被挡, updateRecommend/OnUpdate
-- 仍每帧跑APL并刷新推荐图标, 表现为"关闭后依旧能正常使用"(推荐图标继续亮/继续跳).
-- disabled时直接return并清空全部推荐状态: chanPos/_displayPos清空后getLastSpell()返回nil
-- → UI图标熄灭, 点击载荷为空 → 无施放; lastSpellID/lastIcon/lastMacro一并清空防定格]
if not Executor.enabled then
Executor._wasCasting = false
Executor.protect = false
Executor.castLockUntil = 0
Executor.castRemain = nil
Executor.lastSpellID = nil
Executor.lastIcon = nil
Executor.lastMacro = nil
if chanPos ~= nil then
chanPos = nil
Executor._displayPos = nil
end
return
end

--[M7 载具战(Core/Vehicle.lua): autoOff/custom 档进载具后由 Vehicle 置本标记.
-- 与上面"关闭插件"同一熄灭口径(清推荐载荷/显示位/保护态), 但**不写存档**:
-- 出载具只清本标记, 用户原来的 enabled 状态原样保留(原来关着的不会被打开).
-- 放在 enabled 判定之后: 插件被关时走上面的分支, 两条分支互不覆盖]
if Executor._vehiclePaused then
Executor._wasCasting = false
Executor.protect = false
Executor.castLockUntil = 0
Executor.castRemain = nil
Executor.lastSpellID = nil
Executor.lastIcon = nil
Executor.lastMacro = nil
if chanPos ~= nil then
chanPos = nil
Executor._displayPos = nil
end
return
end

--[2026-11-03 P0 统一生命周期: 死亡时清空推荐上下文, 每次死亡只清一次.
-- 原实现仅return, protect/castLock/chanPos/_displayPos残留到复活, 复活后推荐仍指向
-- 死亡前最后一次(常为CD中)的技能, 高频按键连续fizzle]
if UnitIsDead("player") or UnitIsGhost("player") then
if not Executor._deadState then Executor.resetContext("dead") end
return
end
Executor._deadState = nil
Engine.beginFrame()
local justEnded = Executor._wasCasting

if justEnded then
Executor.castLockUntil = 0
Executor.castRemain = nil
end

local casting, _, _, castEndT = Compat.CastInfo("player")
local chan, _, _, chanEndT = Compat.ChannelInfo("player")

--[2026-10-13 Bug修复: 移除needPetProtect玩家锁定——术士宠物(小鬼火焰箭/地狱犬等)频繁施法时,
-- 该条件会把protect设为true并锁castLockUntil到宠物施法结束, 导致术士几乎所有macro技能推荐
-- 在宠物施法期间无法施放, 表现为"瞬发后卡顿1-2秒". WoW中玩家与宠物施法独立, /petattack不会
-- 打断宠物引导, 无需锁定玩家]
if casting or chan then
Executor.protect = true

Executor._wasCasting = (casting or chan) or false
Executor._inCasting = true
local endT = castEndT or chanEndT

local endSec = endT and endT > 0 and (endT / 1000) or nil
Executor.castLockUntil = endSec or (GetTime() + 999)
local remain = endSec and (endSec - GetTime()) or 999

if remain <= 0 then
remain = (Executor.queueWindow or 0.4) + 0.1
end
Executor.castRemain = remain

--[2026-10-25 F1流畅性修复: 原条件`GetTime()-_precastT > 0`恒真→读条期间每帧全量跑APL
-- (2s读条≈120+次全量求值, 为插件最大每帧开销源). 纯轮询降频为0.1s一次做兜底;
-- 所有状态变化均由事件驱动即时求值(读条开始UNIT_SPELLCAST_START、光环变化auraFrame
-- 均会清_precastT解除节流, 见对应注册点), 推荐时效与2+1切换时序不受影响]
if (not Executor._precastT or GetTime() - Executor._precastT >= 0.1) then
Executor._precastT = GetTime()
if APL and APL.Callback then
--[2026-11-04 技能自动释放开关: 读条预读路径同样走屏蔽包装, 否则读条期仍会预读出被关闭技能]
--[2026-11-18 "快要释放推荐技能时突然切换"根因修复: 预读路径原来只走 withCastOffMask,
-- 不经过爆发策略门控(callAPLWithBurstPolicy). 于是读条期间预读显示的是"爆发占位行/爆发宏"
-- (冰法爆发9999997等), 读条结束那一拍(NonCast路径带爆发策略)又变回真正技能 →
-- 玩家正盯着预读技能准备按键时图标突然换掉. 现在两条路径用同一套门控, 预读结果与读条结束后的
-- 推荐一致, 不再在施法结束瞬间跳变]
local ok2, res2 = callAPLWithBurstPolicy(APL, Executor.postCastMask())
--[2026-10-15 沙箱加固: 施法期间Callback报错同样统一上报(含出错源码行), 见 cbErrReport]
if not ok2 then cbErrReport(res2) end
if ok2 and res2 and res2 ~= 0 then
local idx2 = mapSpellToIndex(res2)
--[2026-10-21 修复显示不跟随预读: 读条期间原只更新chanPos(按键载荷正确), _displayPos停留在
-- 上一推荐; getLastSpell优先读_displayPos → 读条期间显示不切换, 读条结束瞬发已随队列射出,
-- 显示即刻被下一读条覆盖, 瞬发技能全程不可见(冰法2+1第2发读条开始应立即切换瞬发并保持).
-- 预读更新chanPos时同步_displayPos, 显示与按键载荷始终一致]
--[2026-10-21 审查修复#1: 预读补 Engine.canUse 校验, 与空闲路径对齐; 不可用的预读结果
-- 不写入推荐载荷与显示, 避免读条结束瞬间表演跳变到不可用技能]
if idx2 and Engine.canUse(res2, APL) and not isCastOff(res2) then
if Executor._displayPos ~= idx2 then
--[2026-11-16 修复"显示A实际放B"(鸟德月火术等读条职业): 原实现给显示位加120ms最小保持窗口,
-- 窗口内 chanPos 已切到新预读技能而 _displayPos 仍是旧技能, 玩家在窗口内点击 → 显示月火术、
-- 实际释放的是新的预读技能. 显示与载荷必须同拍, 取消保持窗口, 真正的抖动由UI的stateChanged过滤
-- (只有技能/宏真的变化才重绘). 首次切换与连续切换现在都即时生效]
recPush(Executor._displayPos, idx2, 2)
Executor._displayPos = idx2
Executor._hudDrawnPos = idx2
if HuaGuDuo.UI and HuaGuDuo.UI.refreshNow then HuaGuDuo.UI.refreshNow() end
end
chanPos = idx2
end
end
end
end
return
end
Executor.protect = false
Executor._wasCasting = false

--[2026-10-08 v2.0 性能优化: GCD期间节流——每0.1秒跑一次APL, GCD结束时立刻跑]
local gcdRemain = Engine.getGCD() or 0
local now = GetTime()
--[2026-11-04 修复: force(施法结束/光环变化等事件强刷)豁免GCD 0.05s节流, 原force参数从未被引用, SUCCEEDED/STOP触发的强刷可被节流丢弃导致推荐切换滞后一拍]
--[2026-11-04 修正: force豁免限定GCD尾段(<=0.5s); GCD前中段 aura/SUCCEEDED 强刷仍走0.05s节流,
-- 否则能量/怒气类专精在资源谷值被高频强刷出"刚好够资源"的推荐, 连点立即 power fizzle
-- (ROGUE:ASSASSINATION spec_switch 回归 失败0→132 实证; 读条职业读条结束时GCD已≤0.5不受影响)]
--[2026-11-06 切换提速: 施法成功后的这一次求值不受GCD期0.05s节流限制——释放技能当拍就重算
-- 推荐, 而不是等下一拍节流窗口(释放后"慢半拍"的来源之一)]
if Executor._postCastNow then
Executor._postCastNow = nil
Executor._lastGCDRecTime = now
elseif force and gcdRemain <= 0.5 then
Executor._lastGCDRecTime = now
elseif gcdRemain > 0.15 then
--[2026-10-08 v2.2 Bug修复: 节流0.1→0.05秒, 双通道模拟验证: 英勇打击怒气阈值边界(75)震荡时, 0.1s节流滞后一拍导致推荐跳变]
if not Executor._lastGCDRecTime or now - Executor._lastGCDRecTime >= 0.05 then
Executor._lastGCDRecTime = now
else
return -- 跳过, 不跑APL
end
else
--[2026-11-13 性能(可A/B开关): GCD空闲期原本每帧全量求值一次APL; 加一个可配置下限,
-- 只限制"非事件强刷/非施法后"的周期求值, 事件强刷路径不受影响. 默认0=旧行为.
-- 建议值0.05(最多晚1帧半), 用 /hgd 或存档 HuaGuDuoDB.idleEvalFloor 调整]
local floorT = (HuaGuDuoDB and HuaGuDuoDB.idleEvalFloor) or 0
if floorT > 0 and not force and Executor._lastGCDRecTime and (now - Executor._lastGCDRecTime) < floorT then
return
end
Executor._lastGCDRecTime = now
end

if not APL or not APL.Callback then return end
--[2026-11-06 切换提速: 刚施放技能若客户端还没上报CD, 本拍按长CD处理, APL立刻回落下一技能]
local ok, result = callAPLWithBurstPolicy(APL, Executor.postCastMask())
--[2026-11-22 引导粘性修复: 正在引导的技能若仍是本拍APL首选, 保持推荐不重选.
-- 引导行宏带[nochanneling](防止连点重开引导=0收益), 会让 rowCastable 判false → 旧实现 repick 到
-- 下一优先级(如DoT), 玩家点下去就立刻打断引导(实测痛苦术斩杀期吸取灵魂只能引导~1.5s, DPS反降).
-- 引导中若APL确实换了技能(DoT/鬼影到期)则不走此分支, 照常切走并打断引导——这是斩杀期正确打法.]
local _chanSticky = false
do
local chName = Compat.ChannelInfo("player")
if chName and ok and result and result ~= 0 then
local rid = tonumber(result) or result
if Engine.resolveID then rid = Engine.resolveID(rid) or rid end
local rn = Compat.SpellName(rid)
if rn and rn == chName then _chanSticky = true end
end
end
--[2026-11-12 零失败点击: 推荐必须是此刻真能放出去的; 不可施放(M/CD/资源/距离/移动/宏条件)则屏蔽后重选]
if ok and result and result ~= 0 and not _chanSticky and not Executor.rowCastable(result) then
local ni = Executor.repickIndex(result)
if ni and APL and APL.ActionList and APL.ActionList[ni] then
result = tonumber(APL.ActionList[ni][1]) or result
else
--[2026-11-12 零失败: 全场没有可施放技能(引导中/全CD/空目标)时, 推荐落到6603安全行,
-- 保证按钮载荷始终是"按下去一定有效"的/startattack, 不再回退执行旧技能]
result = 6603
end
end
if not ok then
--[2026-10-15 沙箱加固: 主路径报错统一走 cbErrReport(打印代码块+出错源码行), 原实现仅一行错误文本]
--[2026-11-01 校准: 连续报错计数, 达8次暂停15秒, 避免每帧刷屏]
Executor._cbErrCount = (Executor._cbErrCount or 0) + 1
cbErrReport(result)
if Executor._cbErrCount >= 8 then
Executor._cbErrCount = 0
Executor._cbPausedUntil = GetTime() + 15
Executor.lastSpellID = nil
Executor.lastIcon = nil
Executor.lastMacro = nil
chanPos = nil
Executor._displayPos = nil
end
return
end
Executor._cbErrCount = 0

--[2026-10-08 v0.2 性能优化: 去掉所有额外决策逻辑，保证单次决策确定性]
if not ok or not result or result == 0 then return end

--[2026-10-21 T3新增: 自定义规则优先——规则命中(条件全真+技能在ActionList+canUse通过)时覆盖内置结果;
-- 默认无规则时 evaluate 首行即返回nil, 对推荐零影响; 不命中自动回落内置APL]
--[2026-11-16 修复规则绕过可施放门: 本段在 rowCastable/repick 之后执行, 原实现只查 canUse
-- (不含CD/距离/移动), 规则命中CD中的技能时会每帧顶掉正常循环, 点击侧再被 rowCastable 拦成
-- /startattack("亮着按不出"). 现要求规则结果也必须通过 rowCastable, 不可施放则忽略规则、保留内置结果]
if HuaGuDuo.APLEditor then
local cid = HuaGuDuo.APLEditor.evaluate(APL)
if cid and Executor.rowCastable(cid) then result = cid end
end

--[2026-12-30 M6 治疗一键驱散: 治疗专精 + dispelEnabled 开启时, 队伍里有人带可驱散debuff
-- 就把驱散动作提升为最高优先级. 三个门保证"关闭时零变化":
--   1) 模块未注入(默认关闭/非治疗专精)时 Override 首行返回 nil;
--   2) 仍然要过 rowCastable(CD/射程/资源/宏条件), 不通过则保留 APL 原推荐;
--   3) pcall 隔离, 模块异常不影响推荐主链路(与 APLEditor/Mechanism 同口径)]
if HuaGuDuo.Dispel then
local dOk, dRet = pcall(HuaGuDuo.Dispel.Override, APL)
if dOk and dRet and Executor.rowCastable(dRet) then result = dRet end
end

--[2026-11-01 P0 机制层: BOSS「停手」类机制(首领施放高危技能/玩家携带高危光环)期间熄灭推荐.
-- 只改推荐不施放; pcall静默降级, 判定出错自动回原APL; 清空字段与下方 isCastOff 分支同构,
-- 使UI走已验证的"无推荐"熄灭路径. 缺省不命中时 Override 返回nil, 对推荐零影响]
if HuaGuDuo.Mechanism then
local mOk, mRet = pcall(HuaGuDuo.Mechanism.Override, APL, result)
if mOk and mRet == HuaGuDuo.Mechanism.STOP then
Executor.protect = false
Executor.lastSpellID = 0
Executor.lastIcon = nil
Executor.lastMacro = nil
chanPos = nil
Executor._displayPos = nil
HuaGuDuo.DebugSnapshot = nil
return
end
end

--[2026-11-18 移除"GCD尾段换显上一次读条技能"(用户反馈: 常在马上要放出推荐技能时突然切换).
-- 原逻辑: GCD剩0~0.4s时, 若APL推荐瞬发而上一条是读条, 就把显示临时换成上一条读条技能.
-- 副作用是玩家盯着A准备按键的瞬间图标突然变成B, 按下去放的是B → 体感"决策抖动/不是我要的技能".
-- 现在推荐一律只由APL结果决定, 图标只随APL变化; 读条排队由点击链路S3(读条最后0.4s按可见行投递)
-- 与客户端自身排队窗口负责, 不依赖显示层换显]
--[2026-10-08 v2.0 APL微调: 记录上一次的瞬发技能ID, 用于GCD期间填充]
if HGD_isInstantCast(result) then
Executor._lastInstantID = result
end
--[2026-11-16 回归可观测: 记录"本次求值经爆发策略/屏蔽门/不可施放重选/GCD尾段预读换显后的最终推荐",
-- 供真机与回归判定"显示是否跟随推荐". 直接用未加门的 APL.Callback 对比会把上面这些正常门控
-- 误判成显示滞后; 这里之后只剩 canUse/开关/映射失败三类兜底(其显示保持由_dispHoldUntil豁免)]
Executor._lastEvalSpell = result
Executor._lastEvalAt = GetTime()

--[2026-11-03 P1 陈旧载荷修复: 原实现 canUse 失败直接 return, 旧 chanPos/按钮载荷原样保留——
-- APL 偶发返回未学会/无资源技能时(如火舌武器未学习), 推荐定格在上一个技能上, 高频点击
-- 打到 CD 中的技能连续 cd fizzle. 新行为: 先退到 6603 死区兜底(白刀, 永远可点且无害);
-- 无 6603 行则熄灭(与"无推荐"同路径), 不再冻结旧推荐]
if not Engine.canUse(result, APL) then
if mapSpellToIndex(6603) then
result = 6603
else
Executor.protect = false
Executor.lastSpellID = 0
Executor.lastIcon = nil
Executor.lastMacro = nil
chanPos = nil
Executor._displayPos = nil
HuaGuDuo.DebugSnapshot = nil
return
end
end

--[2026-10-31 技能级开关: 被关闭的技能既不推荐也不施放. 清空chanPos/_displayPos后
-- UI走"无推荐"熄灭分支(与关闭插件同路径, 已验证耐受), 勾选恢复后下一拍自动重新推荐]
if isCastOff(result) then
--[2026-11-01 改用替代技能顶上, 避免清空推荐后UI显示问号、循环停摆; 无任何可用替代才清空熄灭]
local alt = pickNonOffFallback()
if alt then
result = alt
else
Executor.protect = false
Executor.lastSpellID = 0
Executor.lastIcon = nil
Executor.lastMacro = nil
chanPos = nil
Executor._displayPos = nil
HuaGuDuo.DebugSnapshot = nil
return
end
end

if result and result == 6603 then
-- 死区兜底(白刀/找目标): 所有专精都必须切到6603行——/startattack保证换目标阶段
-- 白字平砍不断档。旧逻辑仅惩戒骑映射, 其它专精死区时chanPos停在上一个技能:
-- 若该技能在CD(如寒冬号角20s), 每次点击都被CD门拒绝, 既无施放也不执行白刀,
-- 高频按键下表现为连续卡死fizzle。无6603行的APL映射失败则保持原chanPos不变。
--[2026-11-15 评估过"无6603行时熄灭推荐", 实测会让治疗系频繁出现0.6~1.2s空推荐(HUD熄灭),
-- 体验与APL语义都更差: APL没换目标前本就该继续显示它选定的技能, 点击侧已改为"显示不可施放
-- 即投安全行", 不会再把用户没看到的技能打出去, 故此处保持原行为]
local idx = mapSpellToIndex(6603)
if idx then
if Executor._displayPos ~= idx then recPush(Executor._displayPos, idx, 1) end
chanPos = idx
Executor._displayPos = chanPos
Executor.chanID = result
Executor._lastCastID = result
end

else
local idx = mapSpellToIndex(result)
--[2026-10-21 未映射清空: ID映射失败时先按GetSpellInfo(推荐ID)的技能名
-- 兜底重匹配ActionList行名(导入APL的Callback可能返回与行ID不同但同名的技能);
-- 仍匹配不到则清空推荐与显示状态后返回, 不再冻结旧技能——旧行为下推荐定格在
-- CD中的技能上, 高频按键连续fizzle; 清空后点击走S6空转, 图标经getLastSpell
-- 返回0/nil走UI的else熄灭分支(与"关闭启用"同路径, 已验证耐受)]
if not idx then
local nm = Compat.SpellName(result)
if nm and nm ~= "" then
for i, row in ipairs(APL.ActionList) do
if row[3] == nm then idx = i break end
end
end
end
if not idx then
chanPos = nil
Executor._displayPos = nil
Executor.lastSpellID = 0
Executor.lastMacro = nil
Executor.lastIcon = nil
return
end

if Executor._displayPos ~= idx then recPush(Executor._displayPos, idx, 1) end
chanPos = idx
Executor._displayPos = chanPos
Executor.chanID = result
--[2026-10-20 冗余清理: 删除写后无读取的死值chanOffGCD赋值(打断/offGCD判定已由chanFeedback内isOffGCD守卫承担)]
--[2026-10-08 v2.0 APL微调: 记录上一次推荐的技能ID, 用于预读模式]
Executor._lastCastID = result
end

if APL and APL.key then
Executor.curGCDBase = Engine.getGCDBaseForSpec(APL.key)
end
Executor.queueWindow = Engine.getSpellQueueWindow()

Executor.protect = false
--[2026-10-19 质检修复E3: 宠物施法不应对protect置true, 与2026-10-13已验证的_needPet移除方案一致]
if Compat.ChannelInfo("player") or Compat.CastInfo("player") then Executor.protect = true end
--[2026-10-21 B06整改: 调试快照改挂命名表, 消除_G裸全局; UI.lua status命令读取处同步改]
HuaGuDuo.DebugSnapshot = chanPos
--[2026-11-19 P0观测层: 载荷写入完成处记录本次提交(6603 与普通技能共用此处), 只读不改]
-- 说明: 本文件已接近 Lua5.1 的 60 upvalue 上限, 故走 HuaGuDuo.Trace 全局表访问, 不新增本地 upvalue
if HuaGuDuo.Trace then HuaGuDuo.Trace.decide(result) end

if result ~= Executor.lastSpellID then
Executor._recT = GetTime()
Executor.lastSpellID = result
--[2026-11-12 CD显示: 每次换推荐先清空物品槽位, 只有命中物品行时才重新写入]
Executor.lastItemSlot = nil

local name = Compat.SpellName(result)
local fallbackName
if name then
Executor.lastMacro = name
Executor.lastIcon = Compat.SpellTexture(result)
else

for i, row in ipairs(APL.ActionList) do
if tonumber(row[1]) == result then
local macro = tostring(row[3] or "")

if macro:find("stopmacro", 1, true) then
Executor.lastMacro = "待机"
Executor.lastIcon = "Interface\\Icons\\INV_Misc_QuestionMark"
else
if row[4] then Executor.lastIcon = row[4] end
--[2026-10-21 4.2回归修复: 物品行(工程手套-112的{slot}行等)没有图标列, 原实现沿用到上一个技能图标,
-- 负ID显示修复后会把这个陈旧图标真正画出来(以前是死分支不刷新), 表现为"显示错乱"; 物品行改读槽位图标]
if not row[4] and row[2] == "item" then
local slot = tonumber(row[3]) or 0
if slot > 0 and GetInventoryItemTexture then
--[2026-11-12 CD显示: 记录物品槽位, UI用 GetInventoryItemCooldown 画冷却圈/读物品名]
Executor.lastItemSlot = slot
local itex = GetInventoryItemTexture("player", slot)
if itex then Executor.lastIcon = itex end
end
end
end
Executor.lastMacro = macro
end
fallbackName = row[3] or macro
break
end
end
Executor.history[#Executor.history + 1] = { spell = result, time = GetTime() }
if #Executor.history > 20 then table.remove(Executor.history, 1) end

local rec = {
t = GetTime(),
spell = result,
name = name or fallbackName or result,
gCd = Engine.getGCD(),
targetHp = UnitExists("target") and UnitHealth("target") or 0,
targetMax = UnitExists("target") and UnitHealthMax("target") or 0,
cast = Compat.CastInfo("player") or "",
chan = Compat.ChannelInfo("player") or "",
power = UnitPower("player") or 0,
}
if APL and type(APL.diag) == "function" then
local dOk, dStr = pcall(APL.diag)
if dOk and dStr then rec.diag = dStr end
end
Executor.logBuffer[#Executor.logBuffer + 1] = rec
if #Executor.logBuffer > 30 then table.remove(Executor.logBuffer, 1) end
end
--[2026-11-16 关键修复"显示A实际放B"(鸟德月火术): 下面这段"推荐位一变立刻重绘"自2026-11-06加入时
-- 被放在了 updateRecommend 的结束 end 之后, 实际是文件级死代码(只在加载时执行一次, 条件恒假) →
-- 推荐位变化后 HUD 一直靠 UI 0.05s 轮询重绘, 玩家在轮询前的点击就会"看到月火术、放出去的是别的技能".
-- 现移入函数末尾: 每次推荐位变化当拍刷新, 显示与按钮载荷严格同步]
if Executor._displayPos ~= Executor._hudDrawnPos then
Executor._hudDrawnPos = Executor._displayPos
if HuaGuDuo.UI and HuaGuDuo.UI.refreshNow then HuaGuDuo.UI.refreshNow() end
end
end

--[2026-11-04 新增9999993: 惩戒骑无翅膀爆发变体(仅饰品/药水动态行), 供关闭"复仇之怒"开关时保留饰品自动释放]
local BURST_PLACEHOLDER_IDS = { [9999998]=1, [9999999]=1, [9999994]=1, [9999996]=1, [9999997]=1, [9999993]=1 }

--[2026-10-25 U2修复: /use行槽位解析泛化。原正则仅匹配裸"/use 13"(含一个费解的%)?),
-- 漏掉 /use [@player] 13、/use 13 --注释、/USE 13 等合法宏变体 → 关闭"主动饰品/手套附魔"
-- 开关后这类行仍自动释放。此处统一: 大小写不敏感匹配/use, 去除[@...]目标从句与--注释后取首数字]
local function useLineSlot(tl)
local body = tl:match("^%s*/[Uu][Ss][Ee]%s*(.-)%s*$")
if not body then return nil end
body = body:gsub("%b[]", ""):gsub("%s*%-%-.*$", "")
body = body:match("^%s*(.-)%s*$") or ""
return tonumber(body:match("^(%d+)"))
end

--[2026-11-02 安全按钮绑定签名: 按APL中spell行的"原始ID->当前解析到的绑定ID"拼签名,
-- 供别名索引变化(登录早期/学新rank/切专精)后判断安全按钮是否需要重新注入]
local function bindSigNow()
local rows = Executor._bindRows
if not rows then return "" end
local parts = {}
for i = 1, #rows do
local e = rows[i]
local rid = nil
if Engine.resolveID then rid = Engine.resolveID(e[1]) end
if not rid and Engine.resolveIDByName and e[2] then rid = Engine.resolveIDByName(e[2]) end
parts[#parts + 1] = tostring(e[1]) .. ">" .. tostring(rid or e[1])
end
return table.concat(parts, ",")
end

local function injectActionList()
local list = APL.ActionList
local bindRows = {}
--[2026-11-21 爆发宏修复: 安全段对BURST占位行会用当前动态段重建宏文本, 与Lua侧row[3]不一致,
-- 导致directDispatch的macrotext回读校验恒失败→爆发宏(死亡之愿/鲁莽/燃烧等)永远发不出去,
-- 退化成一串/startattack. 记录注入后的权威文本, 供直投校验使用]
Executor._injMacroText = {}
for i, row in ipairs(list) do
--[2026-11-15] 与 directDispatch 共用同一"宏行→spell行"判定, 避免两边口径漂移
local t = secureRowKind(row)
local raw = tostring(row[3] or "")

header:Execute(string.format("ActionList[%d] = newtable()", i))
header:Execute(string.format("ActionList[%d][2] = %q", i, t))
if t == "macro" then
local m_id = tonumber(row[1]) or 0

if BURST_PLACEHOLDER_IDS[m_id] then

local dyn = Engine.getBurstDynamicPart()
local keep = {}
for line in (raw:gsub('\\n', '\n') .. "\n"):gmatch("(.-)\n") do
local tl = line:gsub("\r", ""):gsub("^%s+", ""):gsub("%s+$", "")
if tl ~= "" and not tl:find("(种族特长)", 1, true) and not tl:match("^/[Uu][Ss][Ee]") then
	keep[#keep + 1] = tl
	end
end
local parts = {}
if dyn ~= "" then parts[#parts + 1] = dyn end
for _, l in ipairs(keep) do parts[#parts + 1] = l end
raw = table.concat(parts, "\n")
else
--[2026-10-12 修复: 非占位宏在注入时按当前开关过滤 种族特长/饰品(13,14)/手套(10)/药水 行,
	-- 解决用户在设置面板关闭"主动饰品/爆发药水/种族爆发/手套附魔"后, 宏内/use行仍自动释放的问题]
	--[2026-10-25 U2修复: 槽位判定改用useLineSlot泛化解析, 覆盖[@目标]/注释/大小写变体]
	local dbf = HuaGuDuoDB
	local glovesOff = dbf and dbf.decisionFlags and dbf.decisionFlags.useGlovesAuto == false
	if dbf and (dbf.autoRacial == false or dbf.autoTrinket == false or dbf.autoPotion == false or glovesOff) then
	local keep = {}
	for line in (raw:gsub('\\n', '\n') .. "\n"):gmatch("(.-)\n") do
	local tl = line:gsub("\r", "")
	local drop = false
	local useSlot = useLineSlot(tl)
	if dbf.autoRacial == false and tl:find("(种族特长)", 1, true) then drop = true end
	if dbf.autoTrinket == false and (useSlot == 13 or useSlot == 14) then drop = true end
	if glovesOff and useSlot == 10 then drop = true end
	if dbf.autoPotion == false and tl:match("^/[Uu][Ss][Ee]") and tl:find("药水", 1, true) then drop = true end
	if not drop then keep[#keep + 1] = line end
	end
	raw = table.concat(keep, "\n")
	end
end

local v = raw:gsub('\\n', '\n')

local function esc(s)
s = s:gsub('\\', '\\\\')
s = s:gsub('"', '\\"')
s = s:gsub('\n', '\\n')
s = s:gsub('\r', '\\r')
return s
end
header:Execute(string.format("ActionList[%d][3] = \"%s\"", i, esc(v)))
Executor._injMacroText[i] = v
else

--[2026-11-20 根因修复(月火术反复无法施放, 已第4次): spell 类型 payload 写成技能名,
-- 注册时是ID也统一转名字——
-- 安全按钮 spell 属性绑定【技能名字符串】, 客户端始终解析为该角色已学的最高rank,
-- 彻底绕开泰坦重编号/跨rank下 resolveID 数字ID与客户端可放ID不一致导致的整段 timeout.
-- 旧的数字ID绑定(含11-02/11-16多轮补丁)在月火48463上仍会绑到放不出的具体ID, 故废弃]
if t == "spell" then
local rawID = tonumber(row[1]) or 0
local spellName
if row[2] == "macro" then
--[2026-11-21 修复(火法活动炸弹/痛苦术鬼影缠身 0 施放): secureRowKind 把"单行无条件的 /cast X"宏行
-- 转成 spell 行, 但此处仍拿 row[3](宏文本 "/cast X")当技能名写入 spell 属性. 真实客户端
-- spell="/cast X" 不是合法技能名, 按下无任何效果; 现按 macroSpellNames 提取宏内第一个技能名
-- (与 rowCastable 同口径), 让安全按钮绑定干净的名字由客户端解析最高 rank]
local ns = macroSpellNames(raw)
for k in pairs(ns) do spellName = k break end
else
spellName = (type(row[3]) == "string" and row[3] ~= "") and row[3] or nil
end
if not spellName then
local nm = Compat.SpellName(rawID)
if nm then spellName = nm end
end
bindRows[#bindRows + 1] = { rawID, spellName }
if spellName then
header:Execute(string.format("ActionList[%d][3] = %q", i, spellName))
else
-- 名字都取不到的极端兜底: 退回ID解析, 保持旧行为不致写空
local num = rawID
if rawID > 0 and rawID < 8000000 and Engine.resolveID then
local rid = Engine.resolveID(rawID)
if rid and rid > 0 then num = rid end
end
header:Execute(string.format("ActionList[%d][3] = %d", i, num))
end
else
local num = tonumber(row[3]) or 0
header:Execute(string.format("ActionList[%d][3] = %d", i, num))
end
end
end
Executor._bindRows = bindRows
Executor._bindSig = bindSigNow()
end

--[2026-10-12 新增: 设置面板开关变更后重注入ActionList, 使饰品/药水/种族/手套过滤即时生效;
-- 战斗中SetAttribute受保护, 延迟到脱战(REGEN)后执行]
function Executor.reinject()
if not (APL and APL.ActionList and header) then return end
if InCombatLockdown() then Executor._pendingReinject = true return end
injectActionList()
if Executor.forceRecommend then Executor.forceRecommend(true) end
end
local reinjectF = CreateFrame("Frame")
reinjectF:RegisterEvent("PLAYER_REGEN_ENABLED")
reinjectF:SetScript("OnEvent", function()
if Executor._pendingReinject then Executor._pendingReinject = nil Executor.reinject() end
end)

--[2026-11-02 别名索引变化后重新绑定安全按钮: 注入发生在登录早期或学新rank/切专精之后时,
-- 名称桥索引可能尚未建好或内容已变(如深结原ID在本客户端DBC不存在, 只能按已学ID绑定),
-- 签名变化即重注入(战斗中走_pendingReinject脱战重绑), 保证按钮绑的始终是本角色实际学会的ID]
local bindWatch = CreateFrame("Frame")
bindWatch:RegisterEvent("PLAYER_LOGIN")
bindWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
bindWatch:RegisterEvent("SPELLS_CHANGED")
bindWatch:RegisterEvent("PLAYER_TALENT_UPDATE")
bindWatch:SetScript("OnEvent", function()
if not (ready and APL and APL.ActionList) then return end
local sig = bindSigNow()
if sig == Executor._bindSig then return end
Executor._bindSig = sig
Executor.reinject()
end)

--[2026-10-17 池帧创建/回收线性化: 旧版登录/切专精时在同一帧内同步创建2000个SecureHandler帧
-- (每帧=CreateFrame+SetFrameRef+3次WrapScript+1次Execute共6次重操作), 脱战瞬间又一次性
-- 重Wrap最多2000帧并fillQueues, 短窗口高占用形成帧尖峰造成卡顿. 改为OnUpdate分批泵推进:
-- 拆帧(64/帧)→建帧(24/帧)→重Wrap(32/帧)→填充队列(64条Execute/帧), 每类操作有固定批量硬上限,
-- 同时用debugprofilestop做1.5ms/帧时间预算双门控; 战斗中受保护调用会被拦, 泵自动暂停, 脱战续跑.
-- 总工作量不变, 快机约1-2秒、慢机数秒摊完, 任何单帧都不出现突发尖峰]
-- 固定批量仅为防异常的硬上限, 实际每帧做多少主要受1.5ms时间预算约束:
-- 快机单帧吃得下更多批次(2000帧约1-2秒完成), 慢机自动少做(总时长拉长但不卡帧)
local POOL_BUILD_BATCH = 24
local POOL_TEARDOWN_BATCH = 64
local POOL_REWRAP_BATCH = 32
local POOL_FILL_BATCH = 64
local POOL_JOB_BUDGET_MS = 1.5

local poolJob = nil

local function createPoolFrame(i)
local m = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
m:SetFrameLevel(2 + (i % 60))
m:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
m:SetSize(1, 1)
m:Hide()
poolFrames[i] = m
--[2026-11-21 深度防御: SetFrameRef内部也会对SecureHandlersUpdateFrame SetAttribute, 一并纳入战斗守卫,
-- 与下方WrapScript/Execute同块, 杜绝战斗中任何受保护调用]
if not InCombatLockdown() then
header:SetFrameRef("LYMSGR", m)
header:WrapScript(m, "OnAttributeChanged", MSGR_ATTR, nil)
header:WrapScript(m, "OnHide", MSGR_HIDE, nil)
header:WrapScript(m, "OnShow", MSGR_SHOW, nil)
header:Execute(string.format("POOL[%d] = HEADER:GetFrameRef(\"LYMSGR\")", i))
end
end

-- 生成fillQueues的全部Execute片段(旧fillQueues的分批版), posMap随A队列同步写
local function buildFillOps(n, poolSize)
local ops = { string.format("BuildCount = %d", n) }
for i = 1, n do
ops[#ops + 1] = string.format("AQueueA[%d] = POOL[%d]", i, i)
posMap[i] = i
end
ops[#ops + 1] = string.format("AQIndexA = %d", n + 1)
if 2 * n <= poolSize then
for i = 1, n do
ops[#ops + 1] = string.format("AQueueH[%d] = POOL[%d]", i, n + i)
end
ops[#ops + 1] = string.format("AQIndexH = %d", n + 1)
end
if 3 * n <= poolSize then
for i = 1, n do
ops[#ops + 1] = string.format("AQueueS[%d] = POOL[%d]", i, 2 * n + i)
end
ops[#ops + 1] = string.format("AQIndexS = %d", n + 1)
end
-- ChannelReady必须最后置真: 填充中途的点击在bindMsgr入口被ChannelReady=false挡掉
ops[#ops + 1] = "ChannelReady = true"
return ops
end

local function startSetupJob(oldFrames)
poolJob = { phase = "teardown", frames = oldFrames, total = #oldFrames, i = 1,
target = resolvePoolSize(), created = 0, isRecycle = false }
end

local function startRecycleJob()
poolJob = { phase = "rewrap", isRecycle = true }
end

local function pumpPoolJob()
local job = poolJob
if not job then return end
if not header then return end
-- 战斗中WrapScript/header:Execute均为受保护调用(ADDON_ACTION_BLOCKED实证), 暂停泵, 脱战自动续跑
if InCombatLockdown() then return end
--[2026-10-17 线性化: 单帧作业pcall兜底. 出错时放弃半成品作业——设置作业未就绪, 下一帧
-- SetupSecureButton会把半成品池当旧池快照后整体重建(自愈); 回收作业则等下次脱战/阈值重触发]
local ok, err = pcall(function()
debugprofilestart()
local t0 = debugprofilestop()
local guard = 0
while (debugprofilestop() - t0) < POOL_JOB_BUDGET_MS and guard < 512 do
guard = guard + 1
if job.phase == "teardown" then
local stopI = math.min(job.total, job.i + POOL_TEARDOWN_BATCH - 1)
while job.i <= stopI do
local f = job.frames[job.i]
if f then f:Hide(); pcall(f.SetParent, f, nil) end
job.i = job.i + 1
end
if job.i > job.total then job.phase = "build" end

elseif job.phase == "build" then
local made = 0
while job.created < job.target and made < POOL_BUILD_BATCH
and (debugprofilestop() - t0) < POOL_JOB_BUDGET_MS do
job.created = job.created + 1
createPoolFrame(job.created)
made = made + 1
end
if job.created >= job.target then
Executor._poolSize = job.target
job.ops = buildFillOps(getBuildSize(), job.target)
job.oi = 1
job.phase = "fill"
end

elseif job.phase == "rewrap" then
local done = 0
while done < POOL_REWRAP_BATCH
and (debugprofilestop() - t0) < POOL_JOB_BUDGET_MS do
local idx = next(deletedFrames)
if not idx then break end
local f = poolFrames[idx]
--[2026-11-21 深度防御: 战斗中跳过WrapScript, 避免SecureHandlersUpdateFrame:SetAttribute被拦]
if f and not InCombatLockdown() then
pcall(header.WrapScript, header, f, "OnAttributeChanged", MSGR_ATTR, nil)
pcall(header.WrapScript, header, f, "OnHide", MSGR_HIDE, nil)
pcall(header.WrapScript, header, f, "OnShow", MSGR_SHOW, nil)
end
deletedFrames[idx] = nil
deletedCount = deletedCount - 1
done = done + 1
end
if next(deletedFrames) == nil then
job.ops = buildFillOps(getBuildSize(), Executor._poolSize or resolvePoolSize())
job.oi = 1
job.phase = "fill"
end

elseif job.phase == "fill" then
local sent = 0
while job.oi <= #job.ops and sent < POOL_FILL_BATCH
and (debugprofilestop() - t0) < POOL_JOB_BUDGET_MS do
header:Execute(job.ops[job.oi])
job.oi = job.oi + 1
sent = sent + 1
end
if job.oi > #job.ops then
if job.isRecycle then
Executor._lastPoolRecycle = GetTime()
else
ready = true
--[2026-10-21 B06整改: 调试按钮导出改挂命名表, 消除_G裸全局(全仓无读取方, 保留调试能力)]
HuaGuDuo.DebugButton = castBtn
end
poolJob = nil
end

else
poolJob = nil
end
end
end)
if not ok then
Executor._poolJobErrors = (Executor._poolJobErrors or 0) + 1
if Executor._poolJobErrors <= 3 then
print("花咕朵: 池帧作业异常(已自动重建): " .. tostring(err))
end
--[2026-10-19 质检修复E1: _recycleRequested=true 原在<=3门控内, 第4次后不再补救. 移出门控保证任何次数都触发回收]
if job.isRecycle then Executor._recycleRequested = true end
poolJob = nil
end
end

local function SetupSecureButton()
if InCombatLockdown() then
return nil
end
if ready then return castBtn end
--[2026-10-17 池帧线性化: 拆/建/填作业已在泵中推进时, SetupSecureButton每帧重入直接返回, 不得重启作业]
if poolJob then return castBtn end
if not (APL and APL.ActionList) then return nil end
--[2026-11-02 防御: 面板未创建(UI加载失败/尚未初始化)时直接返回, 避免下方_pc索引nil级联报错]
if not _G.HuaGuDuoPanel then return nil end

if not header then
header = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
if SecureHandler_OnLoad then SecureHandler_OnLoad(header) end
header.Execute = SecureHandlerExecute
header.WrapScript = function(self, frame, script, pre, post)
return SecureHandlerWrapScript(frame, script, self, pre, post)
end
header:Execute(INIT_SCRIPT)

castBtn = CreateFrame("Button", BUTTON_NAME, _G.HuaGuDuoPanel, "SecureActionButtonTemplate")
castBtn:EnableMouse(true)
castBtn:RegisterForClicks("LeftButtonDown", "LeftButtonUp")
castBtn:SetPassThroughButtons("RightButton")

local _pc = _G.HuaGuDuoPanel
castBtn:SetPoint("CENTER", _pc, "CENTER", 0, 0)
castBtn:SetSize(_pc:GetWidth() * 0.6, _pc:GetHeight() * 0.6)
--[2026-11-22 HUD2: 主面板改为整排横板后, 安全按钮必须重新锚到中央主技能槽,
-- 否则会按整面板 60% 生成一个盖住全 HUD 的隐形按钮. UI 已加载则立即重锚.]
if HuaGuDuo.UI and HuaGuDuo.UI.resizeCast then
	pcall(HuaGuDuo.UI.resizeCast)
end

bridge = CreateFrame("Button", "HuaGuDuoBridge", UIParent, "SecureActionButtonTemplate")
bridge:EnableMouse(false)
bridge:SetAllPoints()
bridge:SetFrameLevel(1)
bridge:Hide()
--[2026-10-21 切换APL方案按钮: 普通Button(非SecureAction), 点击触发APL_Importer.cycleNext,
-- 在当前专精的内置/导入方案间循环切换. 不使用SecureActionButtonTemplate——切换不是施法动作,
-- 战斗中可安全执行(setAPL内部走PendingAPL排队). EnableMouse(false)防止误点, 仅靠键盘绑定触发]
cycleBtn = CreateFrame("Button", CYCLE_BUTTON_NAME, _G.HuaGuDuoPanel)
cycleBtn:EnableMouse(false)
cycleBtn:SetPoint("CENTER", _pc, "CENTER", 0, 0)
cycleBtn:SetSize(_pc:GetWidth() * 0.4, _pc:GetHeight() * 0.4)
cycleBtn:SetScript("OnClick", function()
local imp = HuaGuDuo.APLImporter
if imp and imp.cycleNext then
local ok, res = imp.cycleNext()
if ok then
print("花咕朵: 已切换APL方案 -> " .. tostring(res and res.name or "?"))
elseif res then
print("花咕朵: " .. tostring(res))
end
end
end)
header:SetFrameRef("CAST", castBtn)
header:Execute("CastBtn = HEADER:GetFrameRef(\"CAST\")")
header:SetFrameRef("BRIDGE", bridge)
header:Execute("BRIDGE = HEADER:GetFrameRef(\"BRIDGE\")")
--[2026-11-22 真机taint修复5: 安全片段经 BRIDGE:CallMethod 回调进 Lua 时, 若回调自身抛普通 Lua 错误,
-- 错误会冒泡回受限片段, 被 RestrictedExecution 包装成 "Call failed: ..." 并**中止整次点击**
-- (真机栈 [string "..."]:18 精确指向 bindMsgr 内首处 BRIDGE:CallMethod("chanSend"); 其前面的
-- CastBtn/BRIDGE 自愈块已执行成功, 故句柄有效, 失败来自回调内部). 回调里任何普通错误都不应让
-- 安全点击整体失效: 统一 pcall 包裹, 前5次打印真实原因+栈, 点击继续走后续 GAP 扫掠/chanFeedback]
local function safeBridgeCallback(tag, fn)
return function(...)
local ok, err = pcall(fn, ...)
if not ok then
Executor._bridgeErr = (Executor._bridgeErr or 0) + 1
if Executor._bridgeErr <= 5 then
print("花咕朵[回调错误] " .. tag .. ": " .. tostring(err))
if debugstack then print("花咕朵[回调栈]\n" .. debugstack(2, 8, 12)) end
end
end
return ok
end
end
bridge.chanSend = safeBridgeCallback("chanSend", chanSend)
bridge.chanUpdate = safeBridgeCallback("chanUpdate", chanUpdate)
bridge.stage2 = chanStage
bridge.stage3 = chanStage
bridge.stage4 = chanStage
bridge.stage5 = chanStage
bridge.msgProbe = chanMsgProbe
bridge.chanFeedback = safeBridgeCallback("chanFeedback", chanFeedback)
--[2026-11-20 taint修复: 受信任点击片段通过此方法读取决策层当前推荐位置(chanPos),
-- 替代"普通代码OnUpdate里SetAttribute受保护帧→OnAttributeChanged武装"的污染路径]
bridge.getChanPos = function() return chanPos or 0 end

--[2026-11-20 第一阶段(改入硬件点击上下文, 真机修复ADDON_ACTION_BLOCKED):
-- 原方案由普通Lua在OnUpdate对bridge SetAttribute("recpos")触发OnAttributeChanged去写CastBtn,
-- 该链在战斗中源自定义代码→被安全系统判定污染而拦截(真机[安全诊断]链路=?推荐48463)。
-- 现有实现对施法属性的写入全部发生在硬件点击的受信任片段, 从不在OnUpdate主动武装。
-- 现OnClick在down时先CallMethod读取决策层最新推荐并置AlignedPos, 再跑bindMsgr(其末尾关口据此对齐):
-- 全程处于硬件点击受信任上下文, 无taint; 每次有效按下都重新校验, 严格跟随决策推荐]
--[2026-11-20 回归4.4: OnClick恢复为点击即跑bindMsgr(4.4 L2484), 去掉getChanPos/AlignedPos前置.
-- 全程硬件点击受信任上下文, 本就无taint; getChanPos定义保留但不再调用, 便于A/B回退]
header:WrapScript(castBtn, "OnClick",
"if down then HEADER:Run(bindMsgr) end",
nil)
applyOverrideBindings()
else
--[2026-10-17 池帧线性化: 12条重置Execute合并为1条, 顺带削掉设置瞬间的小突发]
header:Execute("ChannelReady = false AQIndexA = 0 AQIndexH = 0 AQIndexS = 0 GAP = 0 HitPos = 0 LastPos = 0 AlignedPos = 0 BuildCount = 0 AQueueA = newtable() AQueueH = newtable() AQueueS = newtable() POOL = newtable()")
--[2026-11-22 真机taint修复] 重建/切换方案后沙箱引用可能失效: 脱战时就地重绑CAST/BRIDGE,
-- 否则点击片段按名解析无效帧 → "Invalid frame handle", 本次点击失效
if castBtn then
pcall(header.SetFrameRef, header, "CAST", castBtn)
pcall(header.Execute, header, "CastBtn = HEADER:GetFrameRef(\"CAST\")")
end
if bridge then
pcall(header.SetFrameRef, header, "BRIDGE", bridge)
pcall(header.Execute, header, "BRIDGE = HEADER:GetFrameRef(\"BRIDGE\")")
end
end

--[2026-11-20 第一阶段保障: setAPL曾header:Hide(), 此处恢复显示, 确保OnUpdate对齐在切专精后继续;
-- Setup通常脱战(战斗中切专精走PendingAPL), pcall兜底]
if header then pcall(header.Show, header) end
--[2026-11-22 HUD2: setAPL 同时 Hide 过安全施法按钮, 切专精后必须一并恢复显示,
-- 否则新的横排 HUD 中央图标看得见却点不动. Setup 已保证非战斗, Show 安全.]
if castBtn then pcall(castBtn.Show, castBtn) end

--[2026-10-17 池帧线性化: 旧池帧不在本帧同步Hide/SetParent(切专精时2000帧同步拆也是突发源),
-- 快照交给作业泵跨帧拆除; Lua侧立即换空表, 使构建窗口内的点击因posMap为空走到S10安全空转]
local oldFrames = poolFrames
poolFrames = {}
posMap = {}
--[2026-10-19 质检修复E2: SetupSecureButton重建时同步清空deletedFrames, 避免残留索引触发多余回收]
deletedFrames = {}
deletedCount = 0

injectActionList()
startSetupJob(oldFrames)

return castBtn
end

Executor._dbg = function(id) local dump={} if APL and APL.ActionList then for i,row in ipairs(APL.ActionList) do dump[i]=tostring(row[1])..":"..tostring(row[2]) end end return { ready=ready, aplKey=APL and APL.key, chanPos=chanPos, cand=Executor._confirmCand, cnt=Executor._confirmCount, mappedIdx=id and mapSpellToIndex(id), cu=id and Engine.canUse(id,APL), fb=Engine.pickFallback(APL), alist=dump } end

local stateEvt = CreateFrame("Frame")
--[2026-10-25 F2流畅性修复: UNIT_AURA原全局注册, 团队环境下每个团员的光环变化都进回调(回调内才过滤),
-- 团战每秒数百次无效调用; 改RegisterUnitEvent仅监听player/target/targettarget, 与原过滤器放行口径一致]
stateEvt:RegisterUnitEvent("UNIT_AURA", "player", "target", "targettarget")
--[2026-10-25 F2流畅性修复: 删除UNIT_POWER_UPDATE死监听——其回调分支为空且Engine.invalidate("power")
-- 同为空实现, 全局注册纯开销(团队每能量跳动都触发一次回调)]
stateEvt:RegisterEvent("SPELL_UPDATE_COOLDOWN")
--[2026-11-06 事件触发索引: 法力/目标血量变化也是"游戏事件", 置脏后那一拍判定恳求/斩杀等触发项]
stateEvt:RegisterUnitEvent("UNIT_MANA", "player")
stateEvt:RegisterUnitEvent("UNIT_HEALTH", "target")
stateEvt:RegisterEvent("PLAYER_TARGET_CHANGED")
stateEvt:SetScript("OnEvent", function(_, event, unit, ...)
if event == "SPELL_UPDATE_COOLDOWN" then

Engine.invalidate("cd")
elseif event == "PLAYER_TARGET_CHANGED" then
Engine.invalidate("buff")
Engine.invalidate("cd")
else
--[2026-10-25 F2: 仅剩UNIT_AURA分支; RegisterUnitEvent已保证unit∈{player,target,targettarget}, 原unit过滤冗余删除]
Engine.invalidate("buff", unit or "player")
end
end)

local frame = CreateFrame("Frame")

frame:RegisterEvent("PLAYER_REGEN_ENABLED")

--[2026-10-13 Bug修复: 池帧回收原先仅在PLAYER_REGEN_ENABLED(脱战)执行, 长时间战斗(>3-5分钟,
-- 取决于CPS)会耗尽500池帧触发"S10_无帧"导致推荐无法施放. 新增战斗中定期回收:
-- deletedFrames超过半池或距上次回收>30s时, 对已用帧重新WrapScript并fillQueues.
-- SecureHandlerWrapScript非受保护函数, 战斗中可安全调用, 全程pcall兜底]
--[2026-10-15 外部APL导入 更正: 上述"战斗中可安全调用"结论错误——本客户端WrapScript内部
-- SecureHandlersUpdateFrame:SetAttribute在战斗中被ADDON_ACTION_BLOCKED拦截(诊断日志实证),
-- 战斗中回收实际从未生效. 战斗回收已在下方OnUpdate处禁用, 本函数仅由脱战事件驱动]
--[2026-10-17 池帧线性化: 旧版脱战事件里同步重Wrap全部deletedFrames(长战后最多近2000帧,
-- 每帧3次WrapScript)并fillQueues, 恰好在脱战瞬间形成卡顿尖峰. 现仅启动分批回收作业,
-- 实际重Wrap与队列填充由pumpPoolJob在随后多帧内摊薄完成, 触发条件保持不变]
local function recyclePoolFrames()
if not ready or not header or poolJob then return end
startRecycleJob()
end

frame:SetScript("OnEvent", function(_, event)
if event == "PLAYER_REGEN_ENABLED" then
--[2026-10-17 脱战瞬间只置标记, 不在事件回调里做重活, 由OnUpdate泵分批处理]
Executor._recycleRequested = true
end
end)
frame:SetScript("OnUpdate", function(_, elapsed)
if HuaGuDuo.APL and APL ~= HuaGuDuo.APL then APL = HuaGuDuo.APL end
Executor.timer = Executor.timer + elapsed

--[2026-10-17 池帧线性化: 每帧先推进拆/建/重Wrap/填队列作业(固定批量+1.5ms预算双门控)]
pumpPoolJob()

--[2026-11-05 性能修复(规律性卡顿): 原每120秒执行一次全量 collectgarbage("collect"),
-- 全量回收与存活内存成正比, 在脱战瞬间形成固定周期的顿挫尖峰(与用户反馈的"规律性卡顿"吻合)。
-- 改为脱战空闲时分帧增量步进(每0.5s一小步), 把一次全量停顿摊薄到几乎不可感知;
-- 战斗中仍然不跑, 不影响战斗内的施法手感]
if not Executor._lastGCStepTime then Executor._lastGCStepTime = GetTime() end
if GetTime() - Executor._lastGCStepTime > 0.5 then
Executor._lastGCStepTime = GetTime()
if not InCombatLockdown() then
collectgarbage("step", 1)
end
end

--[2026-10-13 Bug修复: 战斗中定期回收池帧, 避免长时间战斗耗尽500池帧]
--[2026-10-15 外部APL导入: 本客户端战斗中WrapScript/header:Execute均为受保护调用
-- (ADDON_ACTION_BLOCKED诊断: SecureHandlersUpdateFrame:SetAttribute被拦), 战斗中回收从未生效
-- 且刷屏"界面行为失效". 改为战斗中不回收, 由PLAYER_REGEN_ENABLED脱战回收;
-- 池默认500->2000以覆盖长战斗, 用户可用HuaGuDuoDB.poolSize继续调大]
if ready and header and not poolJob and not InCombatLockdown() then
local poolSize = Executor._poolSize or POOL_SIZE
local wantRecycle = Executor._recycleRequested
if (deletedCount >= math.floor(poolSize / 2))
or (not Executor._lastPoolRecycle and deletedCount > 0)
or (Executor._lastPoolRecycle and GetTime() - Executor._lastPoolRecycle > 30 and deletedCount > 0) then
wantRecycle = true
end
--[2026-10-17 线性化: 启动后由pumpPoolJob跨帧回收. 脱战请求即使无脏帧也跑一轮(空rewrap+
-- fillQueues), 与旧版脱战无条件重填队列的行为一致, 同时可修复异常中断的信道]
if wantRecycle then
Executor._recycleRequested = nil
recyclePoolFrames()
end
end

if Executor._burstOn then
local b = Executor._burstTrace
if b then
--[2026-10-08 v2.0 性能优化: burstTrace预分配table, 覆盖字段而非新建]
local cN, _, _, cE = Compat.CastInfo("player")
local chN, _, _, chE = Compat.ChannelInfo("player")
local pN, _, _, pE = Compat.CastInfo("pet")
local pchN, _, _, pchE = Compat.ChannelInfo("pet")
local idx = (b._idx or 0) % 60 + 1
b._idx = idx
if not b[idx] then b[idx] = {} end
local rec = b[idx]
rec.t = GetTime()
rec.protect = Executor.protect
rec.cast = cN
rec.cEnd = cE
rec.chan = chN
rec.chEnd = chE
rec.pCast = pN
rec.pEnd = pE
rec.pChan = pchN
rec.pchEnd = pchE
rec.chanPos = chanPos
rec.chanID = Executor.chanID
rec.lastCast = Executor.lastCastID
if GetTime() > Executor._burstUntil then Executor._burstOn = false end
end
end

if ready then
local _c = Compat.CastInfo("player")
local _ch = Compat.ChannelInfo("player")

--[2026-10-13 Bug修复: 同上, 移除_needPet宠物施法对protect的影响]
Executor.protect = (_c or _ch) and true or false
end

if Executor._forceRec then
Executor._forceRec = false
Executor.timer = 0
updateRecommend(true)
--[2026-11-20 taint修复: 移除OnUpdate对bridge的SetAttribute("recpos")——自定义代码触发路径
-- 在战斗中污染受保护帧导致ADDON_ACTION_BLOCKED; 对齐改由硬件点击OnClick片段读取getChanPos完成]
if not ready then SetupSecureButton() end
return
end

--[2026-10-08 v0.2 性能优化: 改为每帧更新，避免推荐滞后]
local throttle = (HuaGuDuoDB and HuaGuDuoDB.throttleInterval) or 0
if Executor.timer >= throttle then
Executor.timer = 0
updateRecommend()
--[2026-11-20 taint修复: 移除此处对bridge的SetAttribute("recpos"), 对齐统一在硬件点击
-- OnClick受信任片段(BRIDGE:CallMethod("getChanPos"))完成, 杜绝战斗中受保护帧污染]

if not ready then SetupSecureButton() end
end
end)

function Executor.diag()
local o = {}
o[#o+1] = "信道: " .. Executor.chan
o[#o+1] = "推荐位置: " .. tostring(chanPos) .. " 上次施放: " .. tostring(Executor.lastClickPos)
o[#o+1] = "推荐: " .. tostring(Executor.lastSpellID) .. " " .. tostring(Executor.lastMacro)
--[2026-11-18 真机定位: 推荐"看得见点不出"时, 这一行直接给出被哪道闸门拦下及其判定ID/解析ID]
o[#o+1] = "可施放: " .. (Executor._rcWhy and ("否/" .. tostring(Executor._rcWhy)) or "是")
.. " 判定ID=" .. tostring(Executor._rcId)
.. " 解析=" .. tostring(Engine.resolveID and Engine.resolveID(Executor._rcId or 0))
if castBtn then
o[#o+1] = "按钮 type=" .. tostring(castBtn:GetAttribute("type"))
.. " spell=" .. tostring(castBtn:GetAttribute("spell"))
.. " macro=" .. tostring(castBtn:GetAttribute("macrotext"))
end
--[2026-10-17 池帧线性化: diag附带当前作业阶段/进度]
local jobTxt = ""
if poolJob then
if poolJob.phase == "teardown" then jobTxt = " 拆帧:" .. (poolJob.i - 1) .. "/" .. poolJob.total
elseif poolJob.phase == "build" then jobTxt = " 建帧:" .. poolJob.created .. "/" .. poolJob.target
elseif poolJob.phase == "rewrap" then jobTxt = " 回收中"
elseif poolJob.phase == "fill" then jobTxt = " 填队列:" .. (poolJob.oi - 1) .. "/" .. #(poolJob.ops or {}) end
end
o[#o+1] = "池帧:" .. #poolFrames .. " 队列:" .. getBuildSize() .. " 就绪:" .. tostring(ready) .. jobTxt
if HuaGuDuo.APL and HuaGuDuo.APL.debug then
o[#o+1] = "APL状态: " .. tostring(HuaGuDuo.APL.debug())
end
return table.concat(o, "\n")
end

function Executor.castdiag()
local o = {}
o[#o+1] = "推荐位置:" .. tostring(chanPos) .. " 上次施放:" .. tostring(Executor.lastClickPos) .. " 推荐ID:" .. tostring(Executor.lastSpellID) .. " " .. tostring(Executor.lastMacro)
local _r = (chanPos and APL.ActionList[chanPos])
o[#o+1] = "chanPos对应: " .. tostring(chanPos) .. " -> " .. (chanPos and _r and tostring(_r[1]) or "nil") .. " 施放位置(上次): " .. tostring(Executor.lastClickPos)
if castBtn then
o[#o+1] = "castBtn type=" .. tostring(castBtn:GetAttribute("type")) .. " spell=" .. tostring(castBtn:GetAttribute("spell")) .. " item=" .. tostring(castBtn:GetAttribute("item"))
o[#o+1] = "macrotext=[" .. tostring(castBtn:GetAttribute("macrotext")) .. "]"
o[#o+1] = "enabled=" .. tostring(castBtn:IsEnabled()) .. " shown=" .. tostring(castBtn:IsShown())
end
local _cast, _chan = Compat.CastInfo("player") or "", Compat.ChannelInfo("player") or ""
o[#o+1] = "读条:" .. _cast .. " 引导:" .. _chan .. " unwrapFail:" .. tostring(Executor.unwrapFail or 0)
o[#o+1] = "protect:" .. tostring(Executor.protect) .. " lastSent:" .. tostring(lastSent) .. " 推荐pos:" .. tostring(chanPos) .. " 目标帧:" .. tostring(chanPos and posMap[chanPos]) .. " 上次删:" .. tostring(Executor.lastClickPos)
return table.concat(o, "\n")
end

Executor.datadiag = function()
local o = {}
local function fmt(v) return tostring(v) end

--[2026-10-08 v2.0 调试工具: 一键诊断, 一次性输出所有关键信息]
--@compat-allow 诊断只读探测: 逐接口对拍原始返回值供排查, 不参与推荐/施放分支
o[#o+1] = "=== 客户端环境 ==="
o[#o+1] = string.format("客户端=%s 玩家=%s 职业=%s",
--[2026-10-20 L2修复: toversion为未定义全局恒nil→版本恒显示"未知", 改用GetBuildInfo(泰坦端已验证存在)]
(GetBuildInfo and select(1, GetBuildInfo())) or "未知",
UnitName("player") or "未知",
UnitClass("player") or "未知")
o[#o+1] = string.format("GCD=%s 战斗=%s 休息=%s",
tostring(Engine and Engine.getGCD()),
tostring(UnitAffectingCombat("player")),
tostring(IsResting()))
if UnitExists("target") then
o[#o+1] = string.format("目标=%s hp=%s/%s 等级=%s 死亡=%s",
UnitName("target") or "未知",
UnitHealth("target"), UnitHealthMax("target"),
UnitLevel("target"),
tostring(UnitIsDeadOrGhost("target")))
end

o[#o+1] = "=== 玩家BUFF (UnitBuff经典API, 前30个) ==="
for i = 1, 30 do
local name, _, count, _, duration, exp, source = UnitBuff("player", i)
if not name then break end
local remain = exp and exp > 1 and (exp - GetTime()) or 0
o[#o+1] = string.format("[%d] %s x%d dur=%s remain=%.1f src=%s",
i, name, count or 1, tostring(duration), remain or 0, tostring(source))
end

o[#o+1] = "=== 目标DEBUFF (UnitDebuff经典API, 前30个) ==="
if UnitExists("target") then
for i = 1, 30 do
local name, _, count, _, duration, exp, source = UnitDebuff("target", i)
if not name then break end
local remain = exp and exp > 1 and (exp - GetTime()) or 0
o[#o+1] = string.format("[%d] %s x%d dur=%s remain=%.1f src=%s",
i, name, count or 1, tostring(duration), remain or 0, tostring(source))
end
end

o[#o+1] = "=== 关键技能CD对比 ==="
for _, id in ipairs({61304, 35395, 53408, 53385, 48819, 48801, 55095, 55078, 50842, 47811, 47813}) do
local s, d = GetSpellCooldown(id)
local remain = (s and d and d > 0) and (d - (GetTime() - s)) or 0
o[#o+1] = string.format("%s(%d): EngineCD=%s 经典remain=%.1f",
tostring(GetSpellInfo(id)), id,
tostring(Engine and Engine.getSpellCD(id)), remain)
end

o[#o+1] = "=== APL决策 ==="
if APL and APL.Callback then
local ok, res = pcall(APL.Callback)
o[#o+1] = "APL返回=" .. tostring(res) .. "(" .. tostring(res and GetSpellInfo(res) or "") .. ")"
end

o[#o+1] = "=== 详细BUFF原始字段 (C_UnitAuras) ==="

local KEY_IDS = {}
for _, id in ipairs({1299090,1309555,1309554,1298728,1298725,1298723,1299086,
31801,20375,348704,1309559,1309558,1309557,1284379,1320276,1283507,413763,
1284421,1283513,1299469,1282540,1295386}) do KEY_IDS[id] = true end

o[#o+1] = "=== 玩家BUFF C_UnitAuras原始字段(高ID/关键) ==="
if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
local cf = "HELPFUL"
local i = 1
while true do
local ok, info = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, cf)
if not ok or not info then break end
local sid = info.spellId or 0
if sid > 1000000 or KEY_IDS[sid] then
o[#o+1] = string.format("[%d] sid=%s name=%s count=%s stack=%s app=%s dur=%s exp=%s",
i, fmt(sid), fmt(info.name), fmt(info.count), fmt(info.stackCount),
fmt(info.applications), fmt(info.duration), fmt(info.expirationTime))
end
i = i + 1
if i > 80 then break end
end
else
o[#o+1] = "C_UnitAuras不可用"
end

o[#o+1] = "=== 目标DEBUFF C_UnitAuras原始字段 ==="
if UnitExists("target") and C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
local i = 1
while true do
local ok, info = pcall(C_UnitAuras.GetAuraDataByIndex, "target", i, "HARMFUL")
if not ok or not info then break end
o[#o+1] = string.format("[%d] sid=%s name=%s count=%s stack=%s app=%s dur=%s exp=%s",
i, fmt(info.spellId), fmt(info.name), fmt(info.count), fmt(info.stackCount),
fmt(info.applications), fmt(info.duration), fmt(info.expirationTime))
i = i + 1
if i > 60 then break end
end
end

o[#o+1] = "=== 技能CD接口对比 ==="
for _, id in ipairs({61304, 1309397, 48461, 48465, 48463, 48468}) do
local cStart, cDur
if C_Spell and C_Spell.GetSpellCooldown then
local ok2, c = pcall(C_Spell.GetSpellCooldown, id)
if ok2 and c then cStart, cDur = c.startTime, c.duration end
end
local oStart, oDur = GetSpellCooldown(id)
o[#o+1] = string.format("id=%s name=%s CSpell.start=%s dur=%s | GetSC.start=%s dur=%s | EngineCD=%s",
id, tostring(GetSpellInfo(id)), fmt(cStart), fmt(cDur), fmt(oStart), fmt(oDur),
tostring(Engine and Engine.getSpellCD(id)))
end
--@compat-end

o[#o+1] = string.format("=== GCD=%s lastGCDStart=%s GCDlock=%s ===",
tostring(Engine and Engine.getGCD()), tostring(Executor.lastGCDStart),
tostring(Engine and Engine.getGCDLock()))
if UnitExists("target") then
o[#o+1] = string.format("目标 hp=%s/%s 死亡估算=%s", UnitHealth("target"), UnitHealthMax("target"), tostring(Engine and Engine.getTargetDeadTime()))
end

if APL and APL.Callback then
local ok3, res = pcall(APL.Callback)
o[#o+1] = "APL决策=" .. tostring(res) .. "(" .. tostring(Compat.SpellName(res) or "") .. ")"
if APL.diag then local ok4, d = pcall(APL.diag); if ok4 then o[#o+1] = "APL diag=" .. tostring(d) end end
end
return table.concat(o, "\n")
end

Executor.getLastSpell = function()

local pos = Executor._displayPos or chanPos
if pos and pos >= 1 and APL and APL.ActionList and APL.ActionList[pos] then
local row = APL.ActionList[pos]
local id = tonumber(row[1]) or 0
if id ~= 0 then
return id, tostring(row[3] or "")
end
end
return Executor.lastSpellID, Executor.lastMacro
end
function Executor.log()
local o = {}
o[#o+1] = "花咕朵[决策日志] 最近 " .. #Executor.logBuffer .. " 条 (t=时间 gCd=GCD剩余 hp=目标血量 power=能量 cast=读条 chan=引导 | diag=日月能层数)"
for i = #Executor.logBuffer - 9, #Executor.logBuffer do
local r = Executor.logBuffer[i]
if r then
o[#o+1] = string.format("[%d] %s spell=%s gCd=%.1f hp=%d/%d power=%d cast=%s chan=%s | %s",
i, tostring(r.name or r.spell), tostring(r.spell), r.gCd or 0, r.targetHp or 0, r.targetMax or 0, r.power or 0, r.cast or "", r.chan or "", r.diag or "")
end
end
return table.concat(o, "\n")
end

function Executor.buffs()

local o = {}
for i = 1, 40 do
local name, _, count, _, _, exp, _, _, _, sid = Compat.AuraScan("player", i, false)
if not name then break end
local remain = (exp and exp > 1) and (exp - GetTime()) or -1
o[#o+1] = string.format("[%d] %s id=%s 层=%s 剩=%.1f", i, name, tostring(sid), tostring(count), remain)
end
return table.concat(o, "\n")
end

Executor.bindKey = function()
applyOverrideBindings()
return true
end
Executor.setEnabled = function(v)
Executor.enabled = (v ~= false)
return true
end
Executor.getEnabled = function() return Executor.enabled end
Executor.setKeybind = function(key)
key = (key or ""):upper()
if key == "" then return false end
if HuaGuDuoDB then HuaGuDuoDB.keybind = key end
if InCombatLockdown() then
print("花咕朵: 战斗中无法改键位, 脱战后将自动应用 " .. key)
return false
end
if castBtn then
applyOverrideBindings()
--[2026-10-25 S3清理: 删除KEYBIND=key死值赋值(变量已删, 键位以curKeybind()实时读库为准)]
print("花咕朵: 键位1已绑定 " .. key .. " (override接管, 屏蔽动作条同键默认施法)")
else

end
return true
end
--[键位2: 可选第二按键, 传nil/""清除. 与键位1独立保存, 互不影响]
Executor.setKeybind2 = function(key2)
if key2 ~= nil then key2 = tostring(key2):upper() end
if key2 == "" or key2 == nil then key2 = nil end
if HuaGuDuoDB then HuaGuDuoDB.keybind2 = key2 end
if InCombatLockdown() then
print("花咕朵: 战斗中无法改键位2, 脱战后将自动应用" .. (key2 and (" " .. key2) or "清除"))
return false
end
if castBtn then
		applyOverrideBindings()
		print(key2 and ("花咕朵: 键位2已绑定 " .. key2 .. " (与键位1等效, 都触发推荐施法)") or "花咕朵: 键位2已清除")
	end
	return true
end
--[2026-10-21 切换APL方案键位: 可选第三按键, 传nil/""清除. 与键位1/2独立, 按下循环切换当前专精方案.
-- 战斗中仅存DB不重绑(受保护), 脱战后PLAYER_REGEN_ENABLED处理器统一applyOverrideBindings]
Executor.setKeybindCycle = function(keyC)
	if keyC ~= nil then keyC = tostring(keyC):upper() end
	if keyC == "" or keyC == nil then keyC = nil end
	if HuaGuDuoDB then HuaGuDuoDB.keybindCycle = keyC end
	if InCombatLockdown() then
		print("花咕朵: 战斗中无法改切换APL键位, 脱战后将自动应用" .. (keyC and (" " .. keyC) or "清除"))
		return false
	end
	if cycleBtn then
		applyOverrideBindings()
		print(keyC and ("花咕朵: 切换APL键位已绑定 " .. keyC .. " (按下循环切换当前专精方案)") or "花咕朵: 切换APL键位已清除")
	end
	return true
end

Executor.printClientCast = function()
local clog = Executor.combatCast or {}
local out = { "花咕朵: 权威真实施放(战斗日志, 最近" .. #clog .. "条)" }
local t0 = clog[1] and clog[1].t or 0
local dup = {}
for i = 2, #clog do
if clog[i].id == clog[i-1].id and (clog[i].t - clog[i-1].t) < 2.5 then
dup[#dup+1] = string.format("重复:%s(%d) x2 间隔%.2fs", Compat.SpellName(clog[i].id) or clog[i].id, clog[i].id, clog[i].t - clog[i-1].t)
end
end
for i = #clog, math.max(1, #clog - 24), -1 do
local e = clog[i]
local name = Compat.SpellName(e.id) or tostring(e.id)
out[#out+1] = string.format("[%d] t=%.1f 施放:%s(%d)", i, e.t - t0, name, e.id)
end
if #dup > 0 then
out[#out+1] = "==== 战斗日志检测到疑似重复施放 ===="
for _, d in ipairs(dup) do out[#out+1] = " " .. d end
else
out[#out+1] = "==== 战斗日志未检测到短间隔同技能重复 ===="
end
print(table.concat(out, "\n"))

local slog = Executor.clientCast or {}
local o2 = { "花咕朵: SUCCEEDED 记录(最近" .. #slog .. "条)" }
local s0 = slog[1] and slog[1].t or 0
for i = #slog, math.max(1, #slog - 12), -1 do
local e = slog[i]
o2[#o2+1] = string.format("[%d] t=%.1f 施放:%s(%d)", i, e.t - s0, Compat.SpellName(e.id) or e.id, e.id)
end
print(table.concat(o2, "\n"))
end

Executor.forceRecommend = function(force)
if not ready then return end
if updateRecommend then pcall(updateRecommend, force ~= false) end
end

--[2026-10-21 修复#23: Manager战斗日志裁剪抽为独立函数并导出。原仅在setAPL内联执行,
-- 而登录首个专精由APLLoader.Select直接挂HuaGuDuo.APL(不经setAPL)、APLLoader.Check对当前专精
-- 又幂等早返, 导致全部专精Manager的CLEU从登录起常驻。现由APL_Loader在PLAYER_LOGIN补调一次;
-- 仅注册/注销事件, 不触碰施法链路, 重复调用幂等]
local function applyManagerEvents(apl)
local MANAGER_BY_SPEC = {
["PALADIN:RETRIBUTION"] = "HuaGuDuo_RetPaladin_Manager",
["PALADIN:PROTECTION"] = nil,
["PALADIN:HOLY"] = nil,
["WARRIOR:ARMS"] = "HuaGuDuo_ArmsWarrior_Manager",
["WARRIOR:FURY"] = "HuaGuDuo_FuryWarrior_Manager",
["WARRIOR:PROTECTION"] = nil,
["HUNTER:BEASTMASTERY"] = "HuaGuDuo_BM_Manager",
["HUNTER:MARKSMANSHIP"] = "HuaGuDuo_MarksmanHunter_Manager",
["HUNTER:SURVIVAL"] = "HuaGuDuo_SurvivalHunter_Manager",
["DEATHKNIGHT:BLOOD"] = "HuaGuDuo_BloodDK_Manager",
["DEATHKNIGHT:FROST"] = "HuaGuDuo_FrostDK_Manager",
["DEATHKNIGHT:UNHOLY"] = "HuaGuDuo_UnholyDK_Manager",
["SHAMAN:ENHANCEMENT"] = "HuaGuDuo_EnhanceShaman_Manager",
["SHAMAN:ELEMENTAL"] = nil,
["SHAMAN:RESTORATION"] = nil,
["ROGUE:COMBAT"] = "HuaGuDuo_CombatRogue_Manager",
["ROGUE:ASSASSINATION"] = nil,
["ROGUE:SUBTLETY"] = "HuaGuDuo_SubRogue_Manager",
["DRUID:FERAL"] = "HuaGuDuo_Cat_Manager",
["DRUID:BALANCE"] = nil,
["DRUID:RESTORATION"] = nil,
["WARLOCK:DEMONOLOGY"] = "HuaGuDuo_DemoWarlock_Manager",
["WARLOCK:DESTRUCTION"] = nil,
["WARLOCK:AFFLICTION"] = nil,
["MAGE:FROST"] = "HuaGuDuo_FrostMage_Manager",
["MAGE:FIRE"] = nil,
["MAGE:ARCANE"] = nil,
["PRIEST:SHADOW"] = "HuaGuDuo_ShadowPriest_Manager",
["PRIEST:DISCIPLINE"] = nil,
["PRIEST:HOLY"] = nil,
}
--[2026-11-13 性能: 治疗监听只在治疗专精激活; 非治疗专精不再处理每条战斗日志]
if Engine and Engine.isHealerSpec then
Engine.healWatchActive = Engine.isHealerSpec(apl and apl.key)
end
--[2026-10-08 v2.0 Bug修复: 只注销COMBAT_LOG_EVENT_UNFILTERED, 不要UnregisterAllEvents, 否则会把EnterCombat等事件也注销掉]
for _, frameName in pairs(MANAGER_BY_SPEC) do
if frameName then
local f = _G[frameName]
if f then f:UnregisterEvent("COMBAT_LOG_EVENT_UNFILTERED") end
end
end
local curKey = (apl and apl.key) or ""
local curFrameName = MANAGER_BY_SPEC[curKey]
if curFrameName then
local f = _G[curFrameName]
if f then
f:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
end
end
end
Executor.applyManagerEvents = applyManagerEvents

--[2026-10-21 配置回灌统一入口: 原M5回灌(专精参数)与decisionFlags回灌原先各有缺口——
-- M5只在setAPL内联执行, 而登录首个专精由APLLoader.Select直挂不经setAPL, 回灌不执行;
-- decisionFlags只在UI面板DPS页重建时经syncDecision回灌, 用户不开面板则存档开关永不生效.
-- 现统一为本函数: setAPL与登录初始挂载(APL_Loader PLAYER_LOGIN)均调用, 保证存档值必然回灌]
Executor.applyStoredConfig = function(apl)
if not (apl and type(apl.config) == "table") then return end
local gdb = _G.HuaGuDuoDB
if type(gdb) ~= "table" then return end
if gdb.pestilenceTargets ~= nil and apl.config.pestilenceTargets ~= nil then
apl.config.pestilenceTargets = gdb.pestilenceTargets
end
if gdb.swlBossNames ~= nil and apl.config.swl_notUseDuochongsheji ~= nil then
apl.config.swl_notUseDuochongsheji = gdb.swlBossNames
end
--[决策开关回灌: 仅写config本身声明为布尔的key, 避免给不含该开关的APL引入无用key;
-- 导入APL经APL_Importer暴露env.aura_env.config后同样经此路径回灌]
local df = gdb.decisionFlags
if type(df) == "table" then
for key, uv in pairs(df) do
if uv ~= nil and type(apl.config[key]) == "boolean" then
apl.config[key] = uv == true
end
end
end
--[2026-10-30 开关失效修复: 爆发技能/治疗辅助开关(burstFlags/healFlags)此前只在UI面板构建时经
-- syncBurst/syncHeal回灌config, 登录或/reload后APL模块重建config回落到默认(true), 存档里的"关闭"不生效
-- → 用户看到复选框是关的、技能却仍被推荐(按键即自动释放). 现与decisionFlags同口径在此统一回灌.
-- 注意: 仅以type==boolean判定会漏掉"config未显式声明该key"的专精(治疗APL的config多为空表,
-- 部分爆发key也不在config默认表), 故burst/heal额外按BurstDefs/HealSupportDefs定义直接写key]
local bf = gdb.burstFlags
if type(bf) == "table" then
for key, uv in pairs(bf) do
if uv ~= nil and type(apl.config[key]) == "boolean" then
apl.config[key] = uv == true
end
end
local bs = (apl.BurstSkills and #apl.BurstSkills > 0) and apl.BurstSkills
or (HuaGuDuo.BurstDefs and HuaGuDuo.BurstDefs[apl.key]) or nil
if bs then
--[2026-11-03 修复爆发开关显式关闭被覆盖: 上方 for key, uv in pairs(bf) 已正确按 == true 回灌,
-- 此处只给 burstFlags 表里没有记录的 BurstSkills key 设默认 true(开). 原本 ~= false 会把用户
-- 显式存的 false 覆盖成 true, 导致关了又亮, 重载就恢复]
for _, e in ipairs(bs) do
local key = e and e[1]
if key and bf[key] == nil then apl.config[key] = true end
end
end
end
local hf = gdb.healFlags
if type(hf) == "table" then
for key, uv in pairs(hf) do
if uv ~= nil and type(apl.config[key]) == "boolean" then
apl.config[key] = uv == true
end
end
local hs = HuaGuDuo.HealSupportDefs and HuaGuDuo.HealSupportDefs[apl.key]
if hs then
for _, e in ipairs(hs) do
local key = e and e[1]
if key then
local uv = hf[key]
if uv == nil then uv = (e[3] == true) end
apl.config[key] = uv == true
end
end
end
end
if gdb.autoBurst ~= nil and type(apl.config.autoBurst) == "boolean"
and not (type(bf) == "table" and bf.autoBurst ~= nil) then
apl.config.autoBurst = gdb.autoBurst ~= false
end
--[2026-11-04 治疗坦克改造: 坦克阈值滑块持久值回灌(仅写config已声明的字段, 其他专精不受影响)]
local tc = gdb.tankCfg
if type(tc) == "table" and apl.key and type(tc[apl.key]) == "table" then
for key, uv in pairs(tc[apl.key]) do
if type(apl.config[key]) == "number" and type(uv) == "number" then
apl.config[key] = uv
end
end
end
end

Executor.setAPL = function(apl)
if not (apl and apl.ActionList) then return false end
if InCombatLockdown() then
--[2026-10-19 质检修复G10: 战斗中目标==当前已挂载APL(重复天赋事件/来回切换A→B→A)时视同无切换需求:
-- 撤销陈旧PendingAPL并解冻. 否则脱战后setAPL命中下方幂等早返, 1453行解冻执行不到,
-- _specSwitching永真 → updateRecommend被冻结 → 推荐永久定格/startattack, 只能/reload恢复]
if HuaGuDuo.APL == apl then
HuaGuDuo.PendingAPL = nil
Executor._specSwitching = false
return true
end
print("花咕朵: 战斗中无法切换APL, 脱战后将自动切换")
HuaGuDuo.PendingAPL = apl

Executor._specSwitching = true
return false
end
--[2026-10-19 质检修复G10: 幂等早返前必须解冻——脱战后对当前APL的重复调用不得遗留切换锁]
if HuaGuDuo.APL == apl and ready then
Executor._specSwitching = false
return true
end
HuaGuDuo.APL = apl
APL = apl
--[2026-10-20 M5修复: 专精参数(邪DK传染目标数/兽王不多重BOSS名)原仅在UI拖动时同时写db与config,
-- 重登后config回落APL默认而db持久值闲置, 用户设置实际丢失(决策层只读config).
-- setAPL是一切APL激活的唯一入口, 在此把db持久值回灌config; 仅当config本身声明了该key才写,
-- 避免给其他专精config引入无用key. 2026-10-21起统一走applyStoredConfig(含decisionFlags全量回灌)]
Executor.applyStoredConfig(apl)
--[2026-11-03 切专精时清空爆发等待计时, 避免上一个专精的等待/降级状态影响新专精]
if HuaGuDuo.BurstPolicy and HuaGuDuo.BurstPolicy.ResetHold then
	HuaGuDuo.BurstPolicy.ResetHold()
end
if castBtn then castBtn:Hide() end
if header then header:Hide() end
if bridge then bridge:Hide() end

--[2026-10-17 池帧线性化: 不在切专精帧同步拆2000旧池帧; 旧表保留给随后的SetupSecureButton
-- 快照, 由pumpPoolJob按24/帧跨帧Hide+SetParent, Lua新空表/posMap重置也在Setup内完成]
--[2026-10-17 竞态修复: 若切专精时上一轮构建/回收作业仍在跑, 必须取消——否则旧作业跑完会把
-- ready置真, Setup不再重入, 新APL的injectActionList永远不执行(图标按新APL、安全侧仍是旧表).
-- 取消后半成品池由下一帧Setup快照为oldFrames整体拆建, ChannelReady由Setup同步重置]
if poolJob then poolJob = nil end
ready = false
--[2026-11-03 P0 统一生命周期: 切专精/导入APL走统一重置入口(推荐载荷/施法锁/保护态/安全按钮
-- 推荐信号一并清空), 下方逐字段重置保留为兜底, 保证两套口径不会分叉]
Executor.resetContext("setAPL")
chanPos = nil
lastSent = nil
Executor.lastSpellID = 0
Executor.lastMacro = ""
Executor.history = {}

Executor.castLockUntil = 0
Executor.castRemain = nil
Executor._wasCasting = false
Executor._inCasting = false
Executor._precastT = nil
Executor.protect = false
--[2026-10-20 冗余清理: 删除lastCastTime死值重置(该字段三处赋值全仓无任何读取)]
Executor.lastCastID = 0
Executor.lastClickPos = nil
Executor.lastGCDStart = nil
Executor._gcdCastToken = nil --[2026-10-25 S2: GCD同步令牌随APL切换一并重置, 防跨方案残留]
Executor.lastCastDedupUntil = nil
Executor._recT = nil
Executor._displayPos = nil
Executor.chanID = nil
--[2026-10-20 冗余清理: 删除chanOffGCD死值重置(与595行赋值一并清理, 该字段全仓无读取)]
--[2026-10-08 v2.0 Bug修复: 切换专精时清空预读模式的缓存]
Executor._lastCastID = nil
Executor._lastInstantID = nil
Executor.curGCDBase = nil
Executor.timer = 0

Executor._specSwitching = false
Executor._confirmCand = nil
Executor._confirmCount = nil
local _ok = SetupSecureButton()
if not _ok then

Executor._specSwitching = false
return false
end
--[2026-10-21 修复#23: Manager CLEU裁剪已抽出至applyManagerEvents(供登录初始挂载复用),
-- setAPL仍在此处调用, 保持"新APL完全就绪后才切换监听"的顺序语义]
applyManagerEvents(apl)

--[2026-10-12 v2.3 特征清除: 切换提示只用中性专精名, 不输出任何外部字符串/作者信息]
print("花咕朵: 循环已切换 -> " .. tostring(apl.Name or "当前专精"))
return true
end

local bindRestore = CreateFrame("Frame")
bindRestore:RegisterEvent("PLAYER_REGEN_ENABLED")
bindRestore:SetScript("OnEvent", function(self, event)
if event ~= "PLAYER_REGEN_ENABLED" then return end

if HuaGuDuo.PendingAPL then
local p = HuaGuDuo.PendingAPL
HuaGuDuo.PendingAPL = nil
if Executor.setAPL(p) then

local U = HuaGuDuo.UI
if U and U.syncBurst and U.rebuildBurst then
U.syncBurst(); U.rebuildBurst()
if U.syncHeal then U.syncHeal() end
if U.rebuildHeal then U.rebuildHeal() end
end
end
end
Executor.castLog = {}
Executor.castTimes = {}
if not castBtn then return end
--[2026-10-25 S3清理: 删除KEYBIND=curKeybind()死值赋值(变量已删)]
applyOverrideBindings()

end)

--[2026-11-03 P0 统一生命周期: 死亡/复活/进战/脱战统一走resetContext.
-- 死亡与战斗中切专精在updateRecommend内部另有兜底(事件缺失时同样生效);
-- 复活/脱战只清瞬态并在下一帧强制求值, 避免推荐停留在死亡/战斗结束前的旧载荷]
local lifeFrame = CreateFrame("Frame")
lifeFrame:RegisterEvent("PLAYER_DEAD")
lifeFrame:RegisterEvent("PLAYER_ALIVE")
lifeFrame:RegisterEvent("PLAYER_UNGHOST")
lifeFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
lifeFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
lifeFrame:SetScript("OnEvent", function(_, event)
if event == "PLAYER_DEAD" then
Executor.resetContext("dead_event")
elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
Executor.resetContext("alive_event")
Executor._forceRec = true
elseif event == "PLAYER_REGEN_ENABLED" then
Executor.resetContext("regen", true)
Executor._forceRec = true
elseif event == "PLAYER_REGEN_DISABLED" then
--[2026-11-21 taint止血(真机[安全诊断]被拦=SecureHandlersUpdateFrame:SetAttribute): 进战斗立即取消池作业.
-- 原逻辑进战斗只设标记、不取消poolJob, 若build/rewrap正在进行, 其WrapScript/SetFrameRef内部对
-- SecureHandlersUpdateFrame的SetAttribute会在战斗锁定期被拦→"插件导致界面行为失效". 取消后半成品池
-- 脱战后由SetupSecureButton快照自愈重建, 与切专精路径(3579)同一处理]
if poolJob then poolJob = nil end
Executor._forceRec = true
else
Executor._forceRec = true
end
end)

local auraFrame = CreateFrame("Frame")
auraFrame:RegisterUnitEvent("UNIT_AURA", "player", "target")
auraFrame:SetScript("OnEvent", function(self, event, unit)
if unit ~= "player" and unit ~= "target" then return end
--[2026-10-25 F3流畅性修复: 原每个光环事件都直接pcall(updateRecommend,true), 同帧多个事件即同帧多次
-- 全量求值(且beginFrame每次bump epoch, 帧缓存形同虚设). 改为仅置_forceRec标记+解除读条期轮询节流,
-- 由OnUpdate下一帧统一跑一次updateRecommend(true)——同帧多事件合并为一次求值, 语义与时延(≤1帧)不变]
Executor._precastT = nil
Executor._forceRec = true
end)

Executor.detect = function(n)
n = n or 15
local seq = Executor.castSeq or {}
local list = APL and APL.ActionList or {}
local latest = Executor.lastSpellID
local out = {}
local function nm(id)
if not id or id <= 0 then return tostring(id) end
local g = Compat.SpellName(id)
if g then return g end
for _, r in ipairs(list) do
if tonumber(r[1]) == id then return tostring(r[3] or r[1]) end
end
return tostring(id)
end
out[#out+1] = "=== 花咕朵 检测: 施放 vs 推荐 ==="
local clicks, gapSum, gapMax, frameErr, lagAfter = 0, 0, 0, 0, 0
local lines = {}
for i = #seq, math.max(1, #seq - n + 1), -1 do
local c = seq[i]
clicks = clicks + 1
gapSum = gapSum + (c.gap or 0)
if (c.gap or 0) > gapMax then gapMax = c.gap end
local recRow = c.rec and list[c.rec]
local recSid = recRow and tonumber(recRow[1]) or 0
local recName = recRow and (Compat.SpellName(recSid) or tostring(recRow[3] or recRow[1])) or "?"
local m1 = (recSid == c.sid) and "OK" or "错位"
if m1 == "错位" then frameErr = frameErr + 1 end
local m2 = ""
if latest and latest ~= c.sid and latest ~= 6603 then
m2 = " [已切下一技能:" .. nm(latest) .. "]"
lagAfter = lagAfter + 1
end
lines[#lines+1] = string.format("#%2d 施放:%-14s 当时推荐:%-10s 池偏:%.0f %s%s", clicks, nm(c.sid), recName, c.gap or 0, m1, m2)
end
for k = #lines, 1, -1 do out[#out+1] = lines[k] end
out[#out+1] = "---"
out[#out+1] = string.format("点击:%d 平均池偏:%.1f 最大池偏:%.0f | 池帧错位:%d | 决策已前进:%d", clicks, clicks>0 and gapSum/clicks or 0, gapMax, frameErr, lagAfter)
out[#out+1] = "研判:"
if frameErr > 0 then out[#out+1] = " · 池帧错位>0 → 施放技能≠当时推荐, 信道重置/posMap映射异常, 需排查信道机制" end
if lagAfter > 0 then out[#out+1] = " · 决策已前进>0 → 施放时读到正确推荐(施放=当时推荐), 施放后决策切到下一技能=正常前进, 非滞后, 无需加宽施法锁" end
if clicks > 0 and gapSum/clicks > 1.2 then out[#out+1] = " · 平均池偏较大 → 受限池帧遍历较深(补位效率), 非施放延迟, 与锁无关; 帧错位=0则无需调锁" end
if frameErr == 0 and lagAfter == 0 then out[#out+1] = " · 施放=推荐=最新, 无偏差, 循环一致" end

local clog = Executor.combatCast or {}
local sseq = Executor.clientCast or {}
local src = clog
if #src == 0 then src = sseq end
if #src > 0 and #seq > 0 then
local dropped = {}
for _, c in ipairs(seq) do
if c.sid and c.sid > 0 then
local found = false
for _, e in ipairs(src) do
if e.id == c.sid and e.t >= c.t - 0.6 and e.t <= c.t + 2.5 then found = true break end
end
if not found then
dropped[#dropped+1] = string.format("信道施放:%s(%d) t=%.1f → 客户端未执行[命令被吞]", nm(c.sid), c.sid, c.t - (src[1] and src[1].t or 0))
end
end
end
out[#out+1] = "---断档检测(信道施放 vs 客户端实放, 源=" .. ((#clog>0) and "战斗日志" or "SUCCEEDED") .. ")---"
if #dropped > 0 then
for _, d in ipairs(dropped) do out[#out+1] = " " .. d end
out[#out+1] = " · 存在信道施放但客户端未执行 → 施放命令被吞(时机不在客户端队列窗口), 需对齐SpellQueueWindow/GCD排队时机"
else
out[#out+1] = " · 所有信道施放均被客户端执行(无命令被吞), 断档非源于命令被吞"
end
elseif #src == 0 then
out[#out+1] = "---断档检测: 客户端实放记录为空(战斗日志/SUCCEEDED未采集), 无法对比断档---"
end
return table.concat(out, "\n")
end

Executor.probe = function(n)
n = n or 20
local pl = Executor.probeLog or {}
local list = APL and APL.ActionList or {}
local out = {}
local function posName(p)
local r = p and list[p]
if r then
local id = tonumber(r[1]) or 0
local g = id > 0 and Compat.SpellName(id) or nil
return g or tostring(r[3] or id)
end
return "-"
end
local show = math.min(n, #pl)
out[#out+1] = "=== 花咕朵 施法容限探针 (最近" .. show .. "条) ==="
for i = #pl - show + 1, #pl do
local p = pl[i]
if p then
local remain = p.remain or 0
local inWin = (p.protect == 1 and remain > 0 and remain <= p.qw)
local winStr = (p.protect == 1) and (inWin and "容限内" or "中段") or "空闲"
local verdict = ""
if p.protect == 1 then
if inWin then
verdict = (p.tag == "S3_容限预读" and p.hit == p.chan) and "✓容限内施放预读下一技能(无缝不重复)" or "容限内但未施放预读"
else
verdict = (p.hit == 0) and "✓中段静默(防重复/打断)" or ("异常:中段竟施放了" .. posName(p.hit))
end
else
verdict = (p.tag == "S9_空闲施放" and p.hit == p.decPos) and "✓空闲正常施放" or ("决策" .. tostring(p.tag) .. " hit=" .. tostring(p.hit))
end
out[#out+1] = string.format("#%d t=%.1f 读条剩=%.2fs 容限=%.2fs [%s] p=%d 推荐=%d(%s) 显示=%d gcd=%.2f | %s 施放=%d(%s) %s",
i, p.t or 0, remain, p.qw or 0, winStr, p.protect or 0, p.chan or 0, posName(p.chan), p.disp or 0, p.gcd or 0,
tostring(p.tag), p.hit or 0, posName(p.hit), verdict)
end
end
return table.concat(out, "\n")
end

Executor.burstTrace = function()
local b = Executor._burstTrace or {}
local t0 = b[1] and b[1].t or 0
local out = { "=== 花咕朵 爆发/瞬发追踪 (最近" .. #b .. "条, 最后一次施放后2.5s) ===" }
if #b == 0 then
out[#out+1] = " (无追踪数据: 请施放一次瞬发爆发如冰冷血脉/祈求后再 /hgd burst)"
end
for i = #b, math.max(1, #b - 59), -1 do
local e = b[i]
local remain = e.cEnd and (math.floor((e.cEnd / 1000 - e.t) * 100) / 100) or nil
out[#out+1] = string.format("[%d] t=%.1f protect=%s pCast=%s 引导=%s petCast=%s pet引导=%s 读条剩=%s chanPos=%s chanID=%s lastCast=%s",
i, e.t - t0, tostring(e.protect), tostring(e.cast), tostring(e.chan),
tostring(e.pCast), tostring(e.pChan), tostring(remain or "-"),
tostring(e.chanPos), tostring(e.chanID), tostring(e.lastCast))
end
return table.concat(out, "\n")
end

HuaGuDuo.Executor = Executor
return Executor
