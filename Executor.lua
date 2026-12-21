--[[
  花咕朵 一键输出执行层 (删脚本编码信道)
  ============================================================
  多版本自适应 (MoP 5.5.4 / TBC 2.5.6 / 经典60 1.15.9 共用本文件; WLK时光服3.8.0 走原逻辑)
  版本分支: WOW_PROJECT_ID (自定常量见下) -> BURST_PLACEHOLDER_IDS 版本表。
  施放信道/删帧编码/Messenger池/SetOverrideBindingClick 机制跨版本一致, 未改动。
  ============================================================
  机制(全链路, 本插件独立实现):

  脱战初始化:
    header  (SecureActionButtonTemplate) 承载受限环境, Execute 注入 ActionList/三队列/索引/bindMsgr/bindAction
    castBtn (SecureActionButtonTemplate) 施放按钮, WrapScript OnClick(preBody) -> HEADER:Run(bindMsgr)
    bridge  (SecureActionButtonTemplate) CallMethod 桥, 挂普通Lua方法(chanSend/chanUpdate/诊断)
    Messenger 池 (SecureHandlerBaseTemplate) 每帧 WrapScript OnShow/OnHide/OnAttributeChanged 统计 MsgProbe/GAP

  战斗中点击(castBtn OnClick preBody 执行):
    bindMsgr 受限脚本:
      BRIDGE:CallMethod("chanSend")  -> 普通Lua 删"推荐位置"对应池帧的3个WrapScript脚本 (编码推荐)
      GAP=0; MsgProbe=0
      受限遍历 i=1..BuildCount, 按相位触发事件:
        A相位: fA:SetAttribute("spell",6603)  触发 OnAttributeChanged
        H相位: fH:Show();fH:Hide()             触发 OnShow/OnHide
        S相位: fS:Hide();fS:Show()             触发 OnHide/OnShow
      每帧若脚本存在(未删) -> preBody 执行 MsgProbe+1 且满足相位条件 GAP+1
      被拆帧不触发 -> 第i位置 i~=GAP -> HitPos=i (定位推荐位置)
      HEADER:Run(bindAction): CastBtn:SetAttribute("type",ActionList[HitPos][2])
                              + SetAttribute(spell/macro/item,值), LastPos去重
      池帧补位: AQueueX[HitPos]=POOL[AQIndexX]; BRIDGE:CallMethod("chanUpdate",pos,idx); AQIndexX+1

  不 taint 的关键: 普通Lua删的是 WrapScript 包装的 OnShow/OnHide/OnAttributeChanged
                   (SecureHandlerBaseTemplate 事件脚本), 不是 _onattributechanged 属性脚本。
  ============================================================
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.Executor then return HuaGuDuo.Executor end

local Engine = HuaGuDuo.Engine
local APL = HuaGuDuo.APL   -- 当前专精 APL (由 APL_Loader 选定, 可热切换)
-- APL 可能未就绪(专精识别需PLAYER_LOGIN), 不再因此占位; SetupSecureButton 会等待 APL 就绪
if not (Engine and Engine.enabled) then
    HuaGuDuo.Executor = { enabled = false }
    return HuaGuDuo.Executor
end

local Executor = {}
Executor.enabled = true
Executor.chan = "删脚本编码信道(单通道)"
Executor.lastSpellID = 0
Executor.lastMacro = ""
Executor.lastIcon = nil
Executor.history = {}
Executor.timer = 0
Executor.lastClickPos = 0
Executor.lastGAP = 0
Executor.castLog = {}   -- spellID -> 实际施放次数(由 chanFeedback 记录, 用于 APL 起手熔断)
Executor.castTimes = {} -- spellID -> 最近一次施放时刻(chanFeedback记录, 供APL手动跟踪CD兜底: GetSpellCooldown对魔改技能读不到CD)

-- 施放后同技能防重复(通用): 由 GCD 时间锁(:521 GCD内保持推荐) + 客户端GCD排队覆盖,
--  不再做"施放后长窗降级到pickFallback"——那会把推荐锁死到首技能, 反致多技能卡+平砍消失。
--  已知CD读不到的魔改技能(祈求/轨道炮/混沌流星)已由 Engine.getSpellCD 层按"施放后真实CD窗口"模拟,
--  APL的cd()自动判其CD中, 决策树不会重推, 无需此处降级。

-- 预治疗抵扣记录(施放回调机制): 玩家成功施放预治疗技能 -> 记录目标名到对应APL的LastCast表
--  供下次决策 calcUnitHealthDiff 扣除预治疗量, 防对同一目标过度治疗。WA字符串由施放触发器填充, 独立插件需在施放层补
Executor.lastCastTrackers = {}   -- spellID -> {tbl, field}
function Executor.registerLastCast(spellId, tbl, field)
    if spellId and spellId > 0 and tbl and field then
        Executor.lastCastTrackers[spellId] = { tbl = tbl, field = field }
    end
end

-- R2b: 带过期窗口的抵扣字段读取: 仅 2.5s 内施放过的目标名视为有效预扣(防长时间后仍永久预扣"该奶不奶")
function Executor.lastCastFresh(tbl, field)
    if not tbl or not field then return nil end
    local t = tbl[field]
    local ts = tbl[field .. "T"] or 0
    if t and t ~= "" and (GetTime() - ts) <= 2.5 then
        return t
    end
    return nil
end

-- 读条/引导结束事件: 精确解锁施法时间锁(推荐恢复更新)
--  根因: 时光服UnitCastingInfo战斗中SecretWhenUnitSpellCastRestricted返回secret/nil, 读条检测失效;
--  施法时间锁用预计算施法时间(getCastTime)做锁长, 读条结束可能未到期 -> 推荐冻结不更新
--  解决: 读条成功/停止/打断/引导停止 -> 立即清锁 -> 推荐立即更新下一个最优技能
local castEndFrame = CreateFrame("Frame")
castEndFrame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
castEndFrame:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player")
castEndFrame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
castEndFrame:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
castEndFrame:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")  -- 权威真实施放记录(与伤害同源), 核对重复施法
castEndFrame:SetScript("OnEvent", function(self, event, unit, ...)
    -- COMBAT_LOG参数结构不同于unit事件: function(self,event,unit,...)里unit吞掉prefix("SPELL"), ...从subEvent开始
    --  位置(subEvent后): hideCaster=1 sourceGUID=2 sourceName=3 ... destRaidFlags=9 spellId=10
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then
        -- 注意: CLEU 回调形如 OnEvent(self,event,...), 第三参数 unit 实为元组第1位 timestamp(数字)而非 "SPELL" 前缀
        --  客户端布局(Blizzard_CombatLogProcessor.lua:196): 元组 = timestamp,subevent,hideCaster,sourceGUID,sourceName,...
        --  因此不能 `unit == "SPELL"` 门控(恒false, 曾导致 combatCast 时间线/预治疗抵扣写入永不执行)
        --  正确判定: subEvent == "SPELL_CAST_SUCCESS" 且 sourceGUID 为本玩家
        local subEvent = select(1, ...)
        local sourceGUID = select(3, ...)
        if subEvent == "SPELL_CAST_SUCCESS" and sourceGUID == UnitGUID("player") then
            local spellId = select(11, ...)
            if spellId and spellId > 0 then
                local clog = Executor.combatCast or {}
                clog[#clog+1] = { t = GetTime(), id = spellId }
                if #clog > 80 then table.remove(clog, 1) end
                Executor.combatCast = clog
                -- 预治疗抵扣记录: 施放成功才记录目标名(施放回调机制), 供下次决策扣除预治疗量防过度治疗
                local tr = Executor.lastCastTrackers[spellId]
                if tr then
                    tr.tbl[tr.field] = select(8, ...) or ""  -- destName
                    tr.tbl[tr.field .. "T"] = GetTime()  -- R2b: 记录时间戳, 读取端做2.5s过期窗口(防永久预扣)
                end
            end
        end
        return
    end
    if unit and unit ~= "player" then return end
    -- 读条被打断/停止/引导停止: 立即清"同技能去重锁"(S5), 允许马上重新施放
    --  (根因: 打断后 lastCastDedupUntil 仍锁着, 玩家按键被 S5 静默 -> 断档; 打断即解锁)
    --  注意只清 S5, 不清 SUCCEEDED 防重复链(成功施放的 S5 锁由 chanFeedback 在点击时设置)
    if event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        Executor.lastCastDedupUntil = 0
    end
    -- 客户端实际施放监控: SUCCEEDED参数(unit, spellName, spellID) -> unit已被吞, ...从spellName开始, spellID=select(2,...)
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        local spellID = select(2, ...)
        if spellID and spellID > 0 then
            local log = Executor.clientCast or {}
            log[#log+1] = { t = GetTime(), id = spellID }
            if #log > 80 then table.remove(log, 1) end
            Executor.clientCast = log
        end
    end
    Executor.castLockUntil = 0
    Executor.protect = false
    Executor._inCasting = false
    -- 读条结束: 显示位更新为读条中预读的chanPos(读完立即显示下一技能); 再强制决策兜底
    Executor._displayPos = chanPos
    -- 读条结束立即强制决策: 更新chanPos为下一个最优(轨道炮等)
    --  解决"轨道炮推荐了但一直放星火术": 原读条结束只解锁, chanPos要等下一帧OnUpdate才更新,
    --  玩家按键施放先于决策 -> 读到读条中冻结的旧chanPos(星火术) -> 反复施放星火术
    --  推荐推进只由真实施放(UNIT_SPELLCAST_SUCCEEDED)驱动: 首次重算切下一技能并保持(GCD内),
    --  消除"按键驱动推荐疯狂刷新"(chanFeedback已不设_forceRec)
    Executor._afterCastRec = true
    if Executor.enabled and updateRecommend then pcall(updateRecommend, true) end
end)
Executor.logBuffer = {}   -- 决策日志(状态快照 + 选中技能, /hgd log 排错)
Executor.clientCast = {}   -- 客户端实际施放时间线(UNIT_SPELLCAST_SUCCEEDED记录): 核对插件施放vs客户端实际施放
Executor.combatCast = {}   -- 权威真实施放时间线(COMBAT_LOG SPELL_CAST_SUCCESS, 与伤害同源)
Executor.castLockUntil = 0     -- 施法时间锁到时刻: 施放读条技能时主动设(now+施法时间), 锁内决策/显示/施放冻结; 解决UnitCastingInfo战斗secret读不到读条
Executor.lastCastTime = 0      -- 最近决策技能的施法时间(秒, 随急速): 决策时getCastTime预计算, 施放读条技能时用作锁长
local deletedFrames = {}   -- 战斗中被删脚本的池帧(脱战恢复用)

local BUTTON_NAME = "HuaGuDuoCastButton"
-- 动态读取当前键位(修复: 主chunk时HuaGuDuoDB可能尚未注入, 固定捕获会锁死旧值F8)
local function curKeybind()
    return (HuaGuDuoDB and HuaGuDuoDB.keybind) or "F8"
end
local KEYBIND = curKeybind()
local POOL_SIZE = 500   -- Messenger 池帧数(脱战分批建)
local function getBuildSize() return #((APL and APL.ActionList) or {}) end   -- 队列位置数 = 当前 APL 项数

-- ============================================================
-- 受限环境初始脚本 (header:Execute 注入, 建立受限变量 + 定义 bindMsgr/bindAction)
-- ============================================================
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
CastBtn = nil
BRIDGE = nil
COMM = nil

bindMsgr = [=[
    -- 信道(单通道): 点击时受限脚本 CallMethod 调普通Lua chanSend
    --  chanSend 用"删帧与否"编码本次点击决策(合理利用客户端施法容限SpellQueueWindow), 受限侧GAP遍历定位被删帧:
    --    删了帧(空闲/容限窗口预读下一技能) -> 遍历定位被删帧 -> 绑定施放 + 补帧轮转
    --    没删帧(读条中段/真GCD中段/去抖/去重/保护) -> HitPos=0 -> 清属性完全不施放, 消除重复释放/打断
    GAP = 0
    MsgProbe = 0
    HitPos = 0
    if ChannelReady then
        BRIDGE:CallMethod("chanSend")
        local poolMax = #POOL
        for i = 1, BuildCount, 1 do
            -- 单A相位: 备用池(AQIndexA)耗尽即 break(静默), 不再空转H/S(其AQueue为空会GAP错位)
            if AQIndexA > poolMax then
                break
            end
            local fA = AQueueA[i]
            if fA then fA:SetAttribute("spell", 6603) end
            if i ~= GAP then
                HitPos = i
                break
            end
        end
        if HitPos >= 1 and HitPos <= BuildCount then
            HEADER:Run(bindAction)
            if AQIndexA <= poolMax then
                AQueueA[HitPos] = POOL[AQIndexA]
                BRIDGE:CallMethod("chanUpdate", HitPos, AQIndexA)
                AQIndexA = AQIndexA + 1
            end
        else
            -- 静默(HitPos==0): 清除CastBtn施放属性, 阻止SecureActionButtonTemplate自动施放上次技能
            CastBtn:SetAttribute("type", nil)
            CastBtn:SetAttribute("spell", nil)
            CastBtn:SetAttribute("macrotext", nil)
            LastPos = 0
        end
    end
    BRIDGE:CallMethod("chanFeedback", HitPos, GAP, BuildCount, AQIndexA, ChannelReady and 1 or 0)
]=]
bindAction = [=[
    -- 总是重设CastBtn属性(去掉LastPos~=HitPos): castBtn是SecureActionButtonTemplate, 点击自动施放当前属性;
    --   原LastPos==HitPos时不重设, castBtn保留旧属性 -> 连续同位置点击自动施放旧技能 -> 重复施法
    --   现在总是设为当前决策技能, 施放时机由S5去重锁控制(锁内HitPos=0走else清属性不施放, 锁过HitPos>=1设属性施放)
    if (HitPos >= 1) and (HitPos <= #ActionList) then
        CastBtn:SetAttribute("type", ActionList[HitPos][2])
        if ActionList[HitPos][2] == "macro" then
            CastBtn:SetAttribute("macrotext", ActionList[HitPos][3])
        else
            CastBtn:SetAttribute(ActionList[HitPos][2], ActionList[HitPos][3])
        end
    end
]=]
]==]

-- Messenger 三相位统计脚本 (preBody, 受限环境执行)
local MSGR_ATTR = "MsgProbe = MsgProbe + 1 if (AQIndexA <= #POOL) then GAP = GAP + 1 end"
local MSGR_HIDE = "MsgProbe = MsgProbe + 1 if ((AQIndexA > #POOL) and (AQIndexH <= #POOL)) then GAP = GAP + 1 end"
local MSGR_SHOW = "MsgProbe = MsgProbe + 1 if ((AQIndexH > #POOL) and (AQIndexS <= #POOL)) then GAP = GAP + 1 end"

-- ============================================================
-- 普通Lua侧状态
-- ============================================================
local header, castBtn, bridge
local poolFrames = {}
local posMap = {}       -- 位置 -> 池帧序号 (受限侧补帧后由 chanUpdate 更新)
local chanPos           -- 最新推荐位置(点击时被受限脚本读 COMM 属性)
local commFrame         -- 普通帧属性信道桥(非Secure, 普通Lua战斗中写 ly_idx)
local lastSent
local ready = false
local updateRecommend   -- 前向声明: chanSend(点击时)重算推荐, 消除"推荐显示vs施放"错位

-- ============================================================
-- 施法容限探针: 记录每次点击的决策状态(读条剩余/容限窗口/预读切换)与实际施放, 验证"利用施法容限"是否生效
--  输出 /hgd probe; 数据源: chanSend(决策) + chanFeedback(实际施放) 配对
-- ============================================================
Executor.probeLog = {}   -- 探针队列(最近120条), 每条=一次点击(决策+实际施放)
local function probePush(tag, decPos)
    local now = GetTime()
    Executor._probeLast = {
        t = now,
        tag = tag,                          -- 决策标签: S0去抖/S1读条中段静默/S2容限未切静默/S3容限预读施放/S4GCD中段静默/S5去重/S6无推荐/S7施法锁/S8同位置/S9空闲施放/S10无帧
        protect = Executor.protect and 1 or 0,
        remain = Executor.castRemain or ((Executor.castLockUntil or 0) - now),   -- 读条/引导剩余(秒); 读条中由updateRecommend预计算castRemain(规避endTime毫秒量纲错位)
        qw = Executor.queueWindow or 0.4,   -- 施法容限窗口(秒, SpellQueueWindow)
        chan = chanPos or 0,                -- 决策时推荐位置
        disp = Executor._displayPos or 0,   -- 当前读条技能位(读条中冻结)
        gcd = Engine.getGCDLock(),          -- GCD剩余(含余量)
        decPos = decPos or 0,               -- 决策要施放的位置(删帧位置)
        hit = 0,                            -- 实际施放位置(chanFeedback回填)
    }
end

-- ===== bridge 方法 (普通Lua, 被受限脚本 CallMethod 调用) =====
-- chanSend: 普通Lua侧统一决策"本次点击该施放哪个位置"(合理利用客户端施法容限SpellQueueWindow)
--  用"删帧与否/删哪帧"编码决策, 受限侧GAP遍历定位被删帧(纯受限侧定位, 不依赖CallMethod返回值, 可靠):
--    空闲 或 容限窗口 -> 删"要施放位置"对应池帧 -> 受限遍历定位 -> 绑定施放 + 补帧轮转
--    读条中段/真GCD中段/去抖/技能级去重/保护 -> 不删帧 -> 受限HitPos=0 -> 完全不施放(消除重复释放/打断)
--  全部只用 updateRecommend 预计算字段(protect/castLockUntil/queueWindow/chanPos/chanID/lastCastID/_displayPos),
--  受限上下文不调 GetSpellInfo/UnitCastingInfo/GetHaste 防taint。
--  核心(修复法系快速连点重复释放): 法系读条技能无GCD兜底, 读条中施放会重复/打断当前读条技能;
--    利用施法容限 -> 读条中段(剩余>容限)完全不施放(客户端此刻不排队), 容限窗口内删"预读下一技能"帧施放无缝衔接。
local function chanSend(self)
    if not Executor.enabled then return end
    -- 输入去抖(快速连点合并): 40ms内连点视为同一次按键(玩家极速连点/按住), 静默防重复触发/重复施放
    if Executor.lastKeyAt and GetTime() - Executor.lastKeyAt < 0.04 then probePush("S0_去抖", 0) return end
    Executor.lastKeyAt = GetTime()

    -- 攻击(6603)不作为施放技能(法系/读条尤其无意义): 施放层硬拦截, 无论chanPos如何设置都不放平砍
    --  (updateRecommend已拦决策, 此处兜底防"chanPos被设为攻击位置"的漏网路径)
    if chanPos and chanPos >= 1 and APL and APL.ActionList and APL.ActionList[chanPos]
        and tonumber(APL.ActionList[chanPos][1]) == 6603 then
        probePush("S11_攻击拦截", 0)
        return
    end

    -- 读条/引导中: protect 由 updateRecommend 预计算; castLockUntil=读条/引导结束时刻(endT)
    --  合理利用施法容限(SpellQueueWindow):
    --    剩余<=容限窗口 -> 删"预读下一技能"chanPos帧, 受限遍历定位施放, 客户端读完无缝衔接, 不重复当前读条技能;
    --    剩余>容限窗口(读条中段) -> 不删帧, 受限HitPos=0 -> 完全不施放(客户端此刻不会排队, 施放会打断/重复)
    if Executor.protect then
        local remain = Executor.castRemain or ((Executor.castLockUntil or 0) - GetTime())
        local qw = Executor.queueWindow or 0.4
        if remain > 0 and remain <= qw then
            -- 读条尾(容限窗口内): 客户端SpellQueueWindow可排队, 直接施放当前chanPos -> 读条结束自动无缝衔接, 消除断档
            if not (chanPos and chanPos >= 1) then probePush("S6_无推荐", 0) return end
            --  读条尾按键客户端排队, 读条结束自动施放下一技能(无论同技能还是已切换); 原S2(推荐==读条技能)静默
            --  会把读条尾按键吞掉 -> 读条结束才切 -> 断档. 故读条尾一律放行, 不区分是否切到下一技能
            local idx = posMap[chanPos]
            local f = idx and poolFrames[idx]
            if f then
                -- 删"预读下一技能"chanPos对应池帧脚本编码施放(普通Lua经CallMethod在受限上下文执行)
                f:SetScript("OnAttributeChanged", nil)
                f:SetScript("OnHide", nil)
                f:SetScript("OnShow", nil)
                deletedFrames[idx] = true
                lastSent = chanPos
                -- 读条尾预读锁定: 记录本次预读的技能位置, 读条结束第一次空闲施放优先放它,
                --  避免读条结束决策切换(如寒冰指触发霜火->寒冰箭)导致预读作废、下一技能排队延迟(断档/细微停顿)
                Executor._precastLock = chanPos
                Executor._precastLockUntil = GetTime() + 0.6
                probePush("S3_容限预读", chanPos)
            else
                probePush("S10_无帧", 0)
            end
            return
        end
        probePush("S1_读条中段", 0)  -- 剩>容限: 客户端此刻不排队, 静默防打断/重复
        return
    end

    -- GCD锁(防快速按重复)已重构: 不再按"点击时刻GCD剩余"无条件拦截
    --  (实测: 增大放行窗口反而空档更大; 且GCD中段拦截会吞掉"决策已切换到新技能"的按键 -> 断档)
    --  改为: GCD中段不拦截, 客户端GCD自然排队无缝施放; 重复完全由下方S5技能级去重(当前推荐==最近施放且锁内)负责;
    --  读条技能由protect(S1/S3)与施法锁(S7)保护, 瞬发靠S5同技能去重 + castBtn清属性防自动施放
    --  (offGCD打断/种族爆发本就免除)
    -- 技能级去重(核心, 覆盖瞬发): 当前推荐==最近施放技能 且 该技能去重锁未结束(含瞬发GCD锁定期) -> 静默
    --  瞬发 castLockUntil 为 nil(施法时间0), 原判据对瞬发失效 -> GCD排队窗口内连按重复; 改用 lastCastDedupUntil
    --  换技能(推荐变化)或锁已过(GCD结束, 需连放如雄鹰补层)则放行
    if Executor.chanID and Executor.chanID == Executor.lastCastID then
        local dedup = Executor.lastCastDedupUntil
        if dedup and GetTime() < dedup then probePush("S5_去重", 0) return end
    end
    -- 机制(回归): 决策在OnUpdate(非受限)持续驱动并缓存chanPos; 按键(受限)只施放chanPos(与显示同源)
    local pos = chanPos
    if not pos or pos < 1 then probePush("S6_无推荐", 0) return end
    -- CD锁 = max(施法时间, GCD)(用户需求): 决策后=now+max(施法时间,GCD)+余量; 由updateRecommend非受限预计算
    --  S7施法锁只在"客户端真实读条中"(protect=true)静默(防打断/重复);
    --  空闲(protect=false)说明施放命令被吞客户端没在读条(如GCD中施放读条技能排队失败), 不静默 -> 玩家按键可立即重施
    --  (消除"施放读条技能命令被吞 -> castLockUntil锁整个施法时间静默1.8s -> 断档")
    if Executor.protect and Executor.castLockUntil and GetTime() < Executor.castLockUntil then probePush("S7_施法锁", 0) return end
    -- (S8_同位置已移除: 预读无缝允许连续放同技能(填充/补层), 同技能重复已由S5去重锁负责; 原S8会误吞连续同技能按键导致断档)
    -- 读条尾预读锁定: 读条结束第一次空闲施放优先施放读条尾预读的技能(保证无缝), 超时/消费后自动清除
    local castPos = pos
    if Executor._precastLock and GetTime() < (Executor._precastLockUntil or 0) then
        castPos = Executor._precastLock
    end
    Executor._precastLock = nil
    local idx = posMap[castPos] or posMap[pos]
    local f = idx and poolFrames[idx]
    if f then
        -- 删"要施放位置"castPos对应池帧脚本编码施放(普通Lua经CallMethod在受限上下文执行)
        f:SetScript("OnAttributeChanged", nil)
        f:SetScript("OnHide", nil)
        f:SetScript("OnShow", nil)
        deletedFrames[idx] = true
        lastSent = castPos
        probePush("S9_空闲施放", castPos)
    else
        probePush("S10_无帧", 0)
    end
end

-- 受限侧补帧后同步位置->池帧映射
local function chanUpdate(self, pos, poolIndex)
    posMap[pos] = poolIndex
    -- 补帧恢复位置脚本后重置去重: 允许连续施放同一技能
    --   (修复: 雄鹰射击补buff层 rank<2 需连放, 原 lastSent 去重导致施放1次后不再施放 -> 卡死)
    lastSent = nil
end

local function chanStage(self, s) end
local function chanMsgProbe(self, n) end
local function chanFeedback(self, hit, gap, bc, aqi, readyFlag)
    -- 施法容限探针: 回填实际施放位置并入队(每次点击一条, 决策+施放配对; /hgd probe 输出)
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
        -- 记录本次实际施放位置对应的技能ID(用于 APL 起手爆发熔断, 不依赖事件/spellID)
        local row = APL and APL.ActionList and APL.ActionList[hit]
        if row then
            local sid = tonumber(row[1]) or 0
            if sid > 0 then
                Executor.lastCastID = sid  -- 最近实际施放技能ID(技能级去重: 同技能周期内重复按键静默)
                Executor.castLog[sid] = (Executor.castLog[sid] or 0) + 1
                Executor.castTimes[sid] = GetTime()
                -- 检测模块: 记录施放序列(时间/施放技能/位置/点击间隔/当时推荐位置) 供 /hgd detect 对比研判
                Executor.castSeq = Executor.castSeq or {}
                Executor.castSeq[#Executor.castSeq + 1] = { t = GetTime(), sid = sid, hit = hit, gap = gap or 0, rec = chanPos }
                if #Executor.castSeq > 80 then table.remove(Executor.castSeq, 1) end
                Executor.lastGCDStart = GetTime()  -- 核心GCD时间锁: 施放后1.5s内静默(61304读不准时兜底)
                -- 施法时间锁: 只对"读条>GCD"的长读条技能设(施放会打断/需防打断)
                --  瞬发/短读条(施法时间<=GCD)免除: 由GCD锁覆盖, 不设施法锁 -> 不拖慢瞬发节奏
                --  锁长=施法时间(读条结束即解锁), 无固定余量; 随急速实时(读完立即决策下一技能)
                if Executor.lastCastTime and Executor.lastCastTime > (Executor.curGCDBase or Engine.GCD_BASE or 1.0) then
                    Executor.castLockUntil = GetTime() + Executor.lastCastTime
                end
                -- 同技能去重锁: 只对"读条>GCD"技能设(防打断后误重施), 瞬发/短读条免除
                --  瞬发->读条断档根因: 瞬发施放后S5锁仍静默(决策短暂停留瞬发==lastCastID), 玩家按键施放下一个
                --    读条技能(星火/愤怒)被S5拦 -> 断档; 瞬发施放后按键直接施放命令, 客户端GCD排队无缝
                --  防重复: 瞬发靠客户端GCD排队(客户端GCD内只执行一次命令); 读条靠S5锁+protect(打断已清锁)
                if Executor.lastCastTime and Executor.lastCastTime > (Executor.curGCDBase or Engine.GCD_BASE or 1.0) then
                    local qw = Executor.queueWindow or 0.18
                    Executor.lastCastDedupUntil = GetTime() + qw
                else
                    Executor.lastCastDedupUntil = 0
                end
                -- 推荐推进只由真实施放驱动(UNIT_SPELLCAST_SUCCEEDED), 不在按键(chanFeedback)设_forceRec/_afterCastRec
                --  根因: 玩家快速按键(0.2s/次)每次触发chanFeedback, 若在此设_forceRec则推荐被按键节奏驱动疯狂刷新
                --  (客户端GCD 1.25s排队, 插件却0.2s切一次推荐); 按键只施放当前推荐, 真实施放后才推进决策
                -- 爆发/瞬发追踪诊断: 记录该次施放后2.5s内每帧释放层状态(/ly burst), 定位"瞬发后断档"静默根因
                Executor._burstOn = true
                Executor._burstUntil = GetTime() + 2.5
                Executor._burstTrace = {}
            end
        end
    end
end

-- ============================================================
-- 推荐计算 (普通Lua只更新 chanPos, 不碰受限/全局信道)
-- ============================================================
local function mapSpellToIndex(spellID)
    local list = APL.ActionList
    for i, row in ipairs(list) do
        if row[1] == spellID then return i end
    end
    return nil  -- 未注册: 不错误回退到1(乱放), 由调用方保持当前推荐
end

updateRecommend = function(force)
    Engine.beginFrame()  -- 状态缓存: 本决策周期开始(同帧去重; 事件已作废缓存自动重查最新, 不滞后)
    local justEnded = Executor._wasCasting  -- 读条/引导刚结束
    -- 决策层无锁(设计本质): 决策实时, 只锁定释放层
    --  施法时间锁/GCD锁/去抖只在 chanSend(释放层) 拦截, 决策永远算最新最优 -> 推荐不滞后, 显示与释放同步
    --  读条中由下方 UnitCastingInfo 分支处理(预读下一技能+设读条锁给释放层+冻结显示), 不用主动施法锁冻结决策
    if justEnded then
        Executor.castLockUntil = 0
        Executor.castRemain = nil   -- 读条/引导结束清剩余(protect=false后不再用, 防残留)
    end
    -- 读条/引导中: 显示与施放完全冻结; 读条结束立即决策(绕过防抖)防"快速按读条技能一直放"
    --  机制: 读条/引导结束后外层立即决策下一个最优技能, 玩家按键施放已更新的决策(而非再按同一读条技能)
    -- CD锁需考虑施法时间: 读条/引导剩余时间(读条未结束完全锁, 防读条中施放/切换; 不只靠GCD锁)
    local casting, _, _, _, castEndT = UnitCastingInfo("player")
    local chan, _, _, _, chanEndT = UnitChannelInfo("player")
    -- 宠物引导/读条(巨兽撕咬等宠物技能)保护: 仅当"当前推荐是宏(宏内含 /cast 宠物技能命令)"时才纳入,
    --  否则(纯spell技能)宠物读条(如水元素"水箭"自动读条)不静默玩家 -> 修复冰法: 宠物读条导致protect=true吞玩家按键断档
    local petCasting, _, _, _, petCastEndT = UnitCastingInfo("pet")
    local petChan, _, _, _, petChanEndT = UnitChannelInfo("pet")
    local petBusy = petCasting or petChan
    local needPetProtect = petBusy and chanPos and chanPos >= 1 and APL and APL.ActionList and APL.ActionList[chanPos]
        and APL.ActionList[chanPos][2] == "macro"
    if casting or chan or needPetProtect then
        Executor.protect = true
        Executor._wasCasting = true
        Executor._inCasting = true
        local endT = castEndT or chanEndT or petCastEndT or petChanEndT
        -- 读条/引导中: CD锁=结束时刻(秒, 同GetTime()量纲)。
        --  UnitCastingInfo/UnitChannelInfo 的 endTime 是毫秒, 必须 /1000 换秒, 否则 castLockUntil=毫秒大数,
        --  remain=castLockUntil-GetTime() 变巨大 -> 容限窗口(SpellQueueWindow)判定失效, 读条中永远静默(无法施放预读下一技能)
        local endSec = endT and endT > 0 and (endT / 1000) or nil
        Executor.castLockUntil = endSec or (GetTime() + 999)
        local remain = endSec and (endSec - GetTime()) or 999
        -- 急速BUFF消失(读条延长)保护: endT已过但读条仍在(客户端读条延长), castRemain若归零会触发S3过早预读
        --  -> 施放命令超出客户端SpellQueueWindow被吞 -> 断档; 置为稍大于容限窗口使读条中段静默(S1), 等读条真正结束(SUCCEEDED)再施放
        if remain <= 0 then
            remain = (Executor.queueWindow or 0.4) + 0.1
        end
        Executor.castRemain = remain   -- 读条/引导剩余秒数(供chanSend容限判定/probe)
        -- 决策节奏平衡: 读条中低频预读(0.2s, 原0.08s高频震荡导致"更新太频繁"), 保持读条结束下一技能就绪(不滞后)
        --  显示稳定由_displayPos读条冻结控制(读条中图标不变), 推荐chanPos提前预读就绪, 读条结束无缝施放
        if not Executor._precastT or GetTime() - Executor._precastT > 0.2 then
            Executor._precastT = GetTime()
            if APL and APL.Callback then
                local ok2, res2 = pcall(APL.Callback)
                if ok2 and res2 and res2 ~= 0 then
                    local idx2 = mapSpellToIndex(res2)
                    if idx2 then chanPos = idx2 end
                end
            end
        end
        return
    end
    Executor.protect = false
    Executor._wasCasting = false
    -- 施放后GCD中推荐稳定(对齐客户端行为): 施放后立即切下一技能并保持, GCD转好前不因节流/重复重算疯狂跳
    --  用户反馈"疯狂刷新推荐"(force=1每0.2s跳, 月火/激活/虫群/星火来回): 施放后每次重算读到施放瞬间不稳定状态导致推荐跳
    --  仅施放后的首次重算(_afterCastRec)生效切下一技能, 后续同GCD内重算保持当前推荐; GCD结束恢复实时
    --  排除 justEnded(读条刚结束): 读条结束必须立即决策下一技能(无缝衔接)
    if not justEnded and Executor.lastGCDStart and Executor.curGCDBase and Executor.curGCDBase > 0 then
        local _gRem = Executor.curGCDBase - (GetTime() - Executor.lastGCDStart)
        if _gRem > 0 and not Executor._afterCastRec then
            return  -- GCD中非首次重算: 保持当前推荐, 防疯狂跳
        end
        Executor._afterCastRec = false  -- 消费施放后首次重算许可
    end
    -- 机制: 决策实时(施放后立即切下一最优技能)
    if not APL or not APL.Callback then return end
    local ok, result = pcall(APL.Callback)
    if not ok then
        if not HuaGuDuo._cbErr or GetTime() - HuaGuDuo._cbErr > 5 then
            HuaGuDuo._cbErr = GetTime()
            print("花咕朵[Callback错误] " .. tostring(result))
        end
        return
    end
    -- 关键: 负数 = item 槽位(-112工程手套/-100炸弹/-1309554轨道炮/-10000等), 必须放行!
    --  原 `result <= 0` 拦截导致所有负数 item 技能永不施放(鸟德轨道炮/炸弹/手套不释放)
    if not ok or not result or result == 0 then return end
    -- 刚施放技能冷却保护(复原质检前逻辑): 施放瞬间客户端CD/BUFF未刷新, 决策仍可能返回刚施放的技能(尤其offGCD爆发如冰冷血脉/祈求),
    --  玩家按键施放CD中的该技能 -> 客户端忽略 -> 断档; 故刚施放(<=0.5s)的同技能强制降级到输出技能
    --  (pickFallback因CD未判定也会选回该技能, 故在canUse之前处理)
    local _lastAt = Executor.lastCastID and Executor.castTimes and Executor.castTimes[Executor.lastCastID]
    if result == Executor.lastCastID and _lastAt and GetTime() - _lastAt < 0.5 then
        local _fb = Engine.pickFallback(APL)
        if _fb and _fb ~= result then result = _fb end
    end
    -- 兜底: APL 返回的技能不可用(未学/CD/无物品/无手套)时, 降级到 APL 内可用的基础技能; 无可用则保护等待(不平砍/法系)
    if not Engine.canUse(result, APL) then
        result = Engine.pickFallback(APL)
        if not result then return end
    end

    -- 决策层无时间防抖: 结果变化立即更新(决策实时, 按钮永远指向最新最优)
    --  显示闪变由显示层 _displayPos 读条冻结控制, 不靠决策防抖
    -- Cooldown Clash(Hekili机制, 可选默认关): 决策切到"还需就绪且就绪提前量不足"的低收益技能时保持当前, 防推荐震荡
    --  仅新技能未完全就绪(CD/读条中)且其就绪提前量<阈值时生效; 两者都就绪不拦截(Hekili同)
    local clash = (HuaGuDuoDB and HuaGuDuoDB.cooldownClash) or 0
    if clash > 0 and result ~= Executor.lastSpellID and Executor.lastSpellID and Executor.lastSpellID > 0 then
        local readyNew = Engine.getReadyIn(result)
        local readyCur = Engine.getReadyIn(Executor.lastSpellID)
        if readyNew > 0 and readyNew > readyCur - clash then
            result = Executor.lastSpellID
        end
    end
    local castingNow = UnitChannelInfo("player") or UnitCastingInfo("player")
    -- 攻击(6603平砍)不作为推荐施放: 自动攻击自动进行, 任何职业都不该由推荐驱动平砍, 法系/读条尤其无意义(避免输出循环中间插入平砍)
    --  _displayPos跟随实际读条技能(读条技能可能变化: 星火->轨道炮), 否则S3误判"已切下一技能"而重复施放当前读条技能(轨道炮读两次条)
    if result and result == 6603 then
        -- 保持 chanPos/_displayPos 不变(不施放平砍), chanID 不更新
    else
        local idx = mapSpellToIndex(result)
        if not idx then return end  -- 未注册技能: 保持当前推荐
        -- 推荐刷新追踪(/ly rec): 记录每次推荐变化(旧->新技能/触发源), 定位"疯狂刷新推荐"根因
        if not Executor._recLog then Executor._recLog = {} end
        if Executor._recLog and Executor.lastSpellID ~= result then
            local _t = GetTime()
            Executor._recLog[#Executor._recLog + 1] = {
                t = _t,
                from = Executor.lastSpellID or 0,
                to = result,
                force = (force and 1) or 0,
                casting = (castingNow and 1) or 0,
                gcd = (Executor.lastGCDStart and (Executor.curGCDBase or 1.5) - (_t - Executor.lastGCDStart)) or 0,
            }
            if #Executor._recLog > 40 then table.remove(Executor._recLog, 1) end
        end
        chanPos = idx
        if castingNow then
            local cIdx = mapSpellToIndex(castingNow)  -- 实际读条技能位置(读条技能可能不同于显示冻结位)
            Executor._displayPos = cIdx or chanPos
        elseif not (Executor.castLockUntil and GetTime() < Executor.castLockUntil) then
            Executor._displayPos = chanPos
        end
        Executor.chanID = result        -- 当前推荐技能ID(供chanSend技能级去重)
        Executor.chanOffGCD = Engine.isOffGCD(result)  -- 当前推荐是否不占GCD(释放层免除GCD锁, Hekili机制)
    end
    -- 分职业GCD基础+队列窗口: 非受限决策侧预计算(受限侧只读字段防taint)
    if APL and APL.key then
        Executor.curGCDBase = Engine.getGCDBaseForSpec(APL.key)
    end
    Executor.queueWindow = Engine.getSpellQueueWindow()
    -- 宠物攻击: 不能由插件自动调用PetAttack(判定为受限自动化->禁用插件)。改为由玩家技能宏触发(/petattack)。
    --  故此处不再自动命令宠物攻击; 冰法第一个攻击技能由APL宏含 /petattack 实现(见 APL_FrostMage 起手)。
    -- 读条/引导保护(玩家 + 宠物引导/读条: 宏内含 /cast 宠物技能, 宠物引导时静默避免打断巨兽撕咬等)
    Executor.protect = false
    if UnitChannelInfo("player") or UnitCastingInfo("player")
       or UnitChannelInfo("pet") or UnitCastingInfo("pet") then Executor.protect = true end
    _G.HuaGuDuo_Snapshot = chanPos
    if commFrame then pcall(function() commFrame:SetAttribute("ly_idx", chanPos) end) end

    if result ~= Executor.lastSpellID then
        Executor._recT = GetTime()
        Executor.lastSpellID = result
        -- 预存最近决策技能的原始施法时间(随急速), 不clamp到GCD
        --  供施法锁判断"读条>GCD"才设锁(瞬发/短读条由GCD锁覆盖); 宏/物品/瞬发getCastTime=0
        Executor.lastCastTime = Engine.getCastTime(result) or 0
        local name = GetSpellInfo(result)
        local fallbackName
        if name then
            Executor.lastMacro = name
            Executor.lastIcon = GetSpellTexture(result)
        else
            -- 占位宏(高ID如祈求圣光1298728, GetSpellInfo nil): 用ActionList行图标, 修复不显示/延迟
            for i, row in ipairs(APL.ActionList) do
                if tonumber(row[1]) == result then
                    local macro = tostring(row[3] or "")
                    -- NOOP 待机态(/stopmacro, 无治疗目标/无可施放): 显示中性"待机"+问号,
                    --  不显示具体技能图标, 避免把被动/占位技能误认成"推荐的主动技能"(如奶德天然完美33883)
                    if macro:find("stopmacro", 1, true) then
                        Executor.lastMacro = "待机"
                        Executor.lastIcon = "Interface\\Icons\\INV_Misc_QuestionMark"
                    else
                        if row[4] then Executor.lastIcon = row[4] end
                        Executor.lastMacro = macro
                    end
                    fallbackName = row[3] or macro
                    break
                end
            end
        end
        Executor.history[#Executor.history + 1] = { spell = result, time = GetTime() }
        if #Executor.history > 20 then table.remove(Executor.history, 1) end
        -- 决策日志: 状态快照(供 /hgd log 排错, 对比判定时刻)
        local rec = {
            t = GetTime(),
            spell = result,
            name = name or fallbackName or result,
            gCd = Engine.getGCD(),
            targetHp = UnitExists("target") and UnitHealth("target") or 0,
            targetMax = UnitExists("target") and UnitHealthMax("target") or 0,
            cast = UnitCastingInfo("player") or "",
            chan = UnitChannelInfo("player") or "",
            power = UnitPower("player") or 0,
        }
        if APL and type(APL.diag) == "function" then
            local dOk, dStr = pcall(APL.diag)
            if dOk and dStr then rec.diag = dStr end
        end
        Executor.logBuffer[#Executor.logBuffer + 1] = rec
        if #Executor.logBuffer > 30 then table.remove(Executor.logBuffer, 1) end
    end
end

-- ============================================================
-- 受限环境注入 (脱战)
-- ============================================================
-- 占位爆发宏 ID 集合: 把"种族+饰品+药水爆发"写成占位宏(GetSpellInfo=nil)
--   9999998骑 / 9999999猎 / 9999994生存 / 9999996-7冰法A/B / 999006恶魔术
-- 其宏文本写死全种族特长/饰品槽/药水名(统称占位), 玩家未学技能/未装饰品在宏里无效或报错;
-- 插件按玩家实际动态生成, 未学/未装备/没有的一律不进宏
-- [多版本] WLK 沿用旧占位ID(99999xx); 60/TBC/MoP 新APL统一用 9000001 作爆发宏占位(见 APL_SPEC §2)
local PROJ_ERA, PROJ_TBC, PROJ_WRATH, PROJ_MOP = 2, 5, 11, 115
local EXEC_PROJECT_ID = (type(WOW_PROJECT_ID) == "number") and WOW_PROJECT_ID or 0
local BURST_PLACEHOLDER_IDS_BY_PROJECT = {
    [PROJ_ERA]   = { [9000001] = 1 },
    [PROJ_TBC]   = { [9000001] = 1 },
    [PROJ_MOP]   = { [9000001] = 1 },
    [PROJ_WRATH] = { [9999998]=1, [9999999]=1, [9999994]=1, [9999996]=1, [9999997]=1 },  -- 只含真爆发宏(骑/猎/生存/冰法A/B); 999006恶魔术偷灭杀暗影箭非爆发, 排除
}
local BURST_PLACEHOLDER_IDS = BURST_PLACEHOLDER_IDS_BY_PROJECT[EXEC_PROJECT_ID] or BURST_PLACEHOLDER_IDS_BY_PROJECT[PROJ_WRATH]
-- 把 APL ActionList 注入受限 ActionList (spell/item 数字, macro 转义)
local function injectActionList()
    local list = APL.ActionList
    for i, row in ipairs(list) do
        local t = row[2]
        local raw = tostring(row[3] or "")
        -- 修复施放失效:
        --  1) macro 类型但值是纯技能名(无 / 宏命令) -> 按 spell 属性施放
        --     (SecureActionButton 的 macrotext 必须是 /cast 宏, 纯技能名会被当无效宏;
        --      spell 属性则自动 startattack, 对中立/无目标也能打)
        --  2) 真 /cast 宏 -> 前缀补 /startattack, 确保对当前可攻击目标自动攻击
        if t == "macro" then
            local id = tonumber(row[1]) or 0
            -- 转 spell 属性施放的条件(持续施法/目标条件修复):
            --  (a) 无 [ 条件宏(纯 /cast 技能 或 纯技能名) 且真实技能ID -> 转 spell:
            --      SecureActionButton 自动 startattack, 对中立/无目标也能打(惩戒已验证)
            --  (b) 含 [ 条件(如 [nochanneling]/[@player]/[target=focus]/[combat] 等) -> 保留 macro:
            --      条件必须由 RunMacroText 处理; 转 spell 会丢失 nochanneling 引导保护/目标条件
            --      (否则引导/读条技能连按会被反复重施打断, 目标型技能会施放到错误目标)
            if (not raw:find("[", 1, true)) and (not raw:find('\\n', 1, true)) and (raw:find("/cast", 1, true) or not raw:find("/", 1, true)) and id > 0 and id < 990000 then
                t = "spell"
            end
        end
        -- 受限环境禁止 {} 字面量建表, 必须 newtable() + 元素赋值; 索引 [2]=type [3]=value (bindAction 读取)
        header:Execute(string.format("ActionList[%d] = newtable()", i))
        header:Execute(string.format("ActionList[%d][2] = %q", i, t))
        if t == "macro" then
            local m_id = tonumber(row[1]) or 0
            -- 占位爆发宏动态生成: 写死全种族/饰品/药水占位, 按玩家实际拥有生成; 未学/未装备/没有不进宏
            if BURST_PLACEHOLDER_IDS[m_id] then
                -- 写死种族/饰品/药水占位 -> 按玩家实际生成:
                --  移除写死的 种族特长行(/cast X(种族特长)) 与 /use 行(交给 dyn 按实际饰品/药水),
                --  保留宏内真实技能行(杀戮命令/野性呼唤/杀戮射击/暗影箭等)与 /cqs 等控制
                local dyn = Engine.getBurstDynamicPart()
                local keep = {}
                for line in (raw:gsub('\\n', '\n') .. "\n"):gmatch("(.-)\n") do
                    local tl = line:gsub("\r", ""):gsub("^%s+", ""):gsub("%s+$", "")
                    if tl ~= "" and not tl:find("(种族特长)", 1, true) and not tl:find("/use", 1, true) then
                        keep[#keep + 1] = tl
                    end
                end
                local parts = {}
                if dyn ~= "" then parts[#parts + 1] = dyn end
                for _, l in ipairs(keep) do parts[#parts + 1] = l end
                raw = table.concat(parts, "\n")
                -- [多版本] dyn(Engine.getBurstDynamicPart) 的种族行带 "(种族特长)" 标记(供上方剥离嵌入时的旧副本);
                --   注入真实宏文本前剥掉该后缀, 还原为客户端可施放的真实技能名 "/cast 狂暴"(否则按名匹配失败, 种族永不触发)
                raw = raw:gsub("%(种族特长%)", "")
            end
            -- 宏文本字面 \n (反斜杠+n) 先转成真实换行: 否则 RunMacroText 把整段当一行解析,
            --   技能名会含 \n/petattack... 而匹配失败 -> 压根不施放(修复: 雄鹰射击等含宠物命令的多行宏)
            --   (根因: APL 宏文本 `\\n` 被存为字面反斜杠+n; 注入时转真实换行再转义)
            local v = raw:gsub('\\n', '\n')
            -- 手动转义成 Lua 字符串字面量(反斜杠/引号/换行/回车), 受限脚本解析后还原为真实换行
            --   (不用 %q: 其对换行输出跨行字符串, 且双重转义不可控)
            local function esc(s)
                s = s:gsub('\\', '\\\\')
                s = s:gsub('"', '\\"')
                s = s:gsub('\n', '\\n')
                s = s:gsub('\r', '\\r')
                return s
            end
            header:Execute(string.format("ActionList[%d][3] = \"%s\"", i, esc(v)))
        else
            -- spell -> row[1] (spellID); item -> row[3] (slot)
            local num = tonumber((t == "spell") and row[1] or row[3]) or 0
            header:Execute(string.format("ActionList[%d][3] = %d", i, num))
        end
    end
end

-- Messenger 池 (SecureHandlerBaseTemplate + WrapScript 三相位统计)
local function buildMessengerPool()
    local poolSize = tonumber(HuaGuDuoDB and HuaGuDuoDB.poolSize) or POOL_SIZE
    if poolSize < 20 then poolSize = 20 end
    for i = 1, poolSize do
        local m = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
        m:SetFrameLevel(2 + (i % 60))
        m:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        m:SetSize(1, 1)
        m:Hide()
        poolFrames[i] = m
        header:SetFrameRef("LYMSGR", m)
        header:WrapScript(m, "OnAttributeChanged", MSGR_ATTR, nil)
        header:WrapScript(m, "OnHide", MSGR_HIDE, nil)
        header:WrapScript(m, "OnShow", MSGR_SHOW, nil)
        header:Execute(string.format("POOL[%d] = HEADER:GetFrameRef(\"LYMSGR\")", i))
    end
    Executor._poolSize = poolSize
end

-- 队列: 前 getBuildSize() 位置用池帧 1..getBuildSize(), 补帧从 getBuildSize()+1 推进
local function fillQueues()
    header:Execute(string.format("BuildCount = %d", getBuildSize()))
    for i = 1, getBuildSize() do
        header:Execute(string.format("AQueueA[%d] = POOL[%d]", i, i))
        posMap[i] = i
    end
    header:Execute(string.format("AQIndexA = %d", getBuildSize() + 1))
    header:Execute("ChannelReady = true")
end

-- ============================================================
-- SetupSecureButton (脱战)
-- ============================================================
local function SetupSecureButton()
    if InCombatLockdown() then
        return nil
    end
    if ready then return castBtn end
    if not (APL and APL.ActionList) then
    if not _G.HuaGuDuoPanel then return nil end  -- 等UI创建主面板再初始化
        return nil
    end

    -- 安全帧仅首次创建(一次); 双天赋切换时保留 header/castBtn/bridge(受限环境稳定,
    --  避免销毁重建导致受限侧 POOL/AQueueA/GAP遍历错乱 -> chanSend删帧后 hit=0 施放失败)
    --  切换只清空受限信道状态 + 重建池帧 + 重新注入新APL的ActionList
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
        castBtn:RegisterForClicks("LeftButtonDown", "LeftButtonUp")   -- 仅左键施放
        castBtn:SetPassThroughButtons("RightButton")                  -- 右键穿透给panel(开面板)
        -- 中心施放区(约60%): 仅覆盖图标中心, 四周留边缘给 panel 左键拖动
        local _pc = _G.HuaGuDuoPanel
        castBtn:SetPoint("CENTER", _pc, "CENTER", 0, 0)
        castBtn:SetSize(_pc:GetWidth() * 0.6, _pc:GetHeight() * 0.6)

        commFrame = CreateFrame("Frame", "HuaGuDuoComm", UIParent)
        commFrame:Hide()
        bridge = CreateFrame("Button", "HuaGuDuoBridge", UIParent, "SecureActionButtonTemplate")
        bridge:EnableMouse(false)
        bridge:SetAllPoints()
        bridge:SetFrameLevel(1)
        bridge:Hide()
        header:SetFrameRef("CAST", castBtn)
        header:Execute("CastBtn = HEADER:GetFrameRef(\"CAST\")")
        header:SetFrameRef("BRIDGE", bridge)
        header:Execute("BRIDGE = HEADER:GetFrameRef(\"BRIDGE\")")
        header:SetFrameRef("COMM", commFrame)
        header:Execute("COMM = HEADER:GetFrameRef(\"COMM\")")
        bridge.chanSend = chanSend
        bridge.chanUpdate = chanUpdate
        bridge.stage2 = chanStage
        bridge.stage3 = chanStage
        bridge.stage4 = chanStage
        bridge.stage5 = chanStage
        bridge.msgProbe = chanMsgProbe
        bridge.chanFeedback = chanFeedback

        -- 点击时受限脚本触发 bindMsgr
        header:WrapScript(castBtn, "OnClick", "if down then HEADER:Run(bindMsgr) end", nil)
        SetOverrideBindingClick(castBtn, true, curKeybind(), BUTTON_NAME, "LeftButton")
    else
        -- 双天赋切换: 清空受限信道状态(保留安全帧), 池帧在下方重建
        header:Execute("ChannelReady = false")
        header:Execute("AQIndexA = 0")
        header:Execute("AQIndexH = 0")
        header:Execute("AQIndexS = 0")
        header:Execute("GAP = 0")
        header:Execute("HitPos = 0")
        header:Execute("LastPos = 0")
        header:Execute("BuildCount = 0")
        header:Execute("AQueueA = newtable()")
        header:Execute("AQueueH = newtable()")
        header:Execute("AQueueS = newtable()")
        header:Execute("POOL = newtable()")
    end

    -- 重建池帧(销毁旧池, 防旧APL池帧残留干扰受限遍历)
    for _, f in ipairs(poolFrames) do
        if f then f:Hide(); pcall(f.SetParent, f, nil) end
    end
    poolFrames = {}
    posMap = {}

    injectActionList()
    buildMessengerPool()
    fillQueues()

    ready = true
    _G.HuaGuDuo_Button = castBtn
    return castBtn
end

-- 状态缓存事件驱动(触发器机制的最优实现): 状态变化作废缓存, 下帧决策自动重读最新
--  不直接force决策(避免BUFF/能量高频抖动导致决策震荡); 事件作废 + 帧驱动决策(稳且不滞后<=1帧)
local stateEvt = CreateFrame("Frame")
stateEvt:RegisterEvent("UNIT_AURA")
stateEvt:RegisterEvent("SPELL_UPDATE_COOLDOWN")
stateEvt:RegisterEvent("UNIT_POWER_UPDATE")
stateEvt:RegisterEvent("PLAYER_TARGET_CHANGED")
stateEvt:SetScript("OnEvent", function(_, event, unit, ...)
    if event == "UNIT_AURA" or event == "UNIT_POWER_UPDATE" then
        -- 只关心 player/target 相关(决策读的BUFF/能量都在这些unit); 其他unit忽略避免无效作废
        if unit and unit ~= "player" and unit ~= "target" and not (unit and unit:find("^target")) then return end
    end
    if event == "SPELL_UPDATE_COOLDOWN" then
        -- 怀旧服此事件不传具体spellID(通用冷却更新广播), 全量作废cd缓存
        Engine.invalidate("cd")
    elseif event == "PLAYER_TARGET_CHANGED" then
        Engine.invalidate("buff")       -- 换目标: 所有缓存失效(防读到旧目标的值)
        Engine.invalidate("cd")
    elseif event == "UNIT_POWER_UPDATE" then
        -- 能量不缓存(APL直接UnitPower, 决策一次读一次), 仅作废占位
    else  -- UNIT_AURA: BUFF/DEBUFF变化, 作废该unit的aura缓存
        Engine.invalidate("buff", unit or "player")
    end
end)

local frame = CreateFrame("Frame")
-- 脱战重置补位池: 恢复战斗中删除的池帧脚本 + fillQueues归零 AQIndexA
--   (防长战斗/多次战斗池帧耗尽 -> 信道崩)
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" then
        if not ready or not header then return end
        local n = 0
        for idx in pairs(deletedFrames) do
            local f = poolFrames[idx]
            if f then
                pcall(header.WrapScript, header, f, "OnAttributeChanged", MSGR_ATTR, nil)
                pcall(header.WrapScript, header, f, "OnHide", MSGR_HIDE, nil)
                pcall(header.WrapScript, header, f, "OnShow", MSGR_SHOW, nil)
                n = n + 1
            end
        end
        for k in pairs(deletedFrames) do deletedFrames[k] = nil end
        pcall(fillQueues)
        -- print("花咕朵: 脱战重置补位池 恢复" .. n .. "帧")
    end
end)
frame:SetScript("OnUpdate", function(_, elapsed)
    if HuaGuDuo.APL and APL ~= HuaGuDuo.APL then APL = HuaGuDuo.APL end
    Executor.timer = Executor.timer + elapsed
    -- 爆发/瞬发追踪: 施放后2.5s内逐帧记录释放层状态(protect/读条残留/chanPos/推荐), 供 /hgd burst 定位瞬发后断档
    if Executor._burstOn then
        local b = Executor._burstTrace
        if b then
            -- 记录 player casting/channel + pet casting/channel 全部读条源, 精确定位 protect=true 的真实来源
            --  (曾见 protect=true 但 player cast=nil -> 断档: 需区分是 player引导/pet读条/残留, 才能修)
            local cN, _, _, _, cE = UnitCastingInfo("player")
            local chN, _, _, _, chE = UnitChannelInfo("player")
            local pN, _, _, _, pE = UnitCastingInfo("pet")
            local pchN, _, _, _, pchE = UnitChannelInfo("pet")
            b[#b+1] = { t=GetTime(), protect=Executor.protect, cast=cN, cEnd=cE, chan=chN, chEnd=chE, pCast=pN, pEnd=pE, pChan=pchN, pchEnd=pchE, chanPos=chanPos, chanID=Executor.chanID, lastCast=Executor.lastCastID }
            if #b > 60 then table.remove(b, 1) end
            if GetTime() > Executor._burstUntil then Executor._burstOn = false end
        end
    end
    -- 实时刷新读条保护标志: 客户端无读条则立即protect=false(消除"读条结束protect残留0.2s"导致的瞬发/切换后按键被S1静默断档)
    --  protect原由节流决策(updateRecommend 0.05s)设置, 读条结束瞬间残留true, 玩家按键施放下一个技能被S1拦 -> 断档
    --  判定与决策层完全一致(player读条/引导 + pet读条/引导), 避免OnUpdate刷新覆盖掉宠物引导保护(巨兽撕咬等)
    if ready then
        local _c = UnitCastingInfo("player")
        local _ch = UnitChannelInfo("player")
        local _pc = UnitCastingInfo("pet")
        local _pch = UnitChannelInfo("pet")
        -- 宠物读条保护仅对宏技能生效(宏内含 /cast 宠物命令会打断宠物读条), 纯spell技能(如水元素水箭自动读条)
        --  不静默玩家按键 -> 修复冰法: pet读条导致protect=true吞玩家寒冰箭断档
        local _petBusy = (_pc or _pch)
        local _needPet = _petBusy and chanPos and chanPos >= 1 and APL and APL.ActionList and APL.ActionList[chanPos]
            and APL.ActionList[chanPos][2] == "macro"
        Executor.protect = (_c or _ch or _needPet) and true or false
    end
    -- 施放/读条结束请求的即时决策(瞬发施放后chanPos立即切下一技能, 绕过节流, 消除"按键仍指向刚施放技能"的断档)
    if Executor._forceRec then
        Executor._forceRec = false
        Executor.timer = 0
        updateRecommend(true)
        if not ready then SetupSecureButton() end
        return
    end
    -- 决策节流(可配置, 默认0.05s; Hekili默认10Hz=0.1s): 限频决策防震荡/降CPU, 点击/读条结束/事件由force绕过
    local throttle = (HuaGuDuoDB and HuaGuDuoDB.throttleInterval) or 0.05
    if Executor.timer >= throttle then
        Executor.timer = 0
        updateRecommend()
        -- 战斗中若未初始化, 尝试在脱战后自动初始化
        if not ready then SetupSecureButton() end
    end
end)

-- ============================================================
-- 诊断/UI 兼容接口
-- ============================================================
function Executor.diag()
    local o = {}
    o[#o+1] = "信道: " .. Executor.chan
    o[#o+1] = "推荐位置: " .. tostring(chanPos) .. " 上次施放: " .. tostring(Executor.lastClickPos)
    o[#o+1] = "推荐: " .. tostring(Executor.lastSpellID) .. " " .. tostring(Executor.lastMacro)
    if castBtn then
        o[#o+1] = "按钮 type=" .. tostring(castBtn:GetAttribute("type"))
            .. " spell=" .. tostring(castBtn:GetAttribute("spell"))
            .. " macro=" .. tostring(castBtn:GetAttribute("macrotext"))
    end
    o[#o+1] = "池帧:" .. #poolFrames .. " 队列:" .. getBuildSize() .. " 就绪:" .. tostring(ready)
    if HuaGuDuo.APL and HuaGuDuo.APL.debug then
        o[#o+1] = "APL状态: " .. tostring(HuaGuDuo.APL.debug())
    end
    return table.concat(o, "\n")
end

-- macro施放失败诊断: 输出 castBtn 完整属性 + 推荐 + 读条状态
function Executor.castdiag()
    local o = {}
    o[#o+1] = "推荐位置:" .. tostring(chanPos) .. " 上次施放:" .. tostring(Executor.lastClickPos) .. " 推荐ID:" .. tostring(Executor.lastSpellID) .. " " .. tostring(Executor.lastMacro)
    local _r = (chanPos and APL.ActionList[chanPos])
    o[#o+1] = "chanPos对应: " .. tostring(chanPos) .. " -> " .. (chanPos and _r and tostring(_r[1]) or "nil") .. "  施放位置(上次): " .. tostring(Executor.lastClickPos)
    if castBtn then
        o[#o+1] = "castBtn type=" .. tostring(castBtn:GetAttribute("type")) .. " spell=" .. tostring(castBtn:GetAttribute("spell")) .. " item=" .. tostring(castBtn:GetAttribute("item"))
        o[#o+1] = "macrotext=[" .. tostring(castBtn:GetAttribute("macrotext")) .. "]"
        o[#o+1] = "enabled=" .. tostring(castBtn:IsEnabled()) .. " shown=" .. tostring(castBtn:IsShown())
    end
    local _cast, _chan = UnitCastingInfo("player") or "", UnitChannelInfo("player") or ""
    o[#o+1] = "读条:" .. _cast .. " 引导:" .. _chan .. " unwrapFail:" .. tostring(Executor.unwrapFail or 0)
    o[#o+1] = "protect:" .. tostring(Executor.protect) .. " lastSent:" .. tostring(lastSent) .. " 推荐pos:" .. tostring(chanPos) .. " 目标帧:" .. tostring(chanPos and posMap[chanPos]) .. " 上次删:" .. tostring(Executor.lastClickPos)
    return table.concat(o, "\n")
end

-- 数据诊断(第1层重建数据基础): 输出时光服魔改客户端下关键数据的真实原始字段
--  定位: 高ID buff层数到底在C_UnitAuras哪个字段(count/stack/applications)、CD各接口对比、GCD、能量、决策
-- 数据诊断(第1层重建数据基础): 输出时光服魔改客户端下关键数据的真实原始字段
--  定位: 高ID buff层数到底在C_UnitAuras哪个字段(count/stack/applications)、CD各接口对比、GCD、能量、决策
Executor.datadiag = function()
    local o = {}
    local function fmt(v) return tostring(v) end
    -- 关键ID(用户反复出问题的高ID魔改buff + 圣印): 优先输出, 避免80个全扫难复制
    local KEY_IDS = {}
    for _, id in ipairs({1299090,1309555,1309554,1298728,1298725,1298723,1299086,
        31801,20375,348704,1309559,1309558,1309557,1284379,1320276,1283507,413763,
        1284421,1283513,1299469,1282540,1295386}) do KEY_IDS[id] = true end
    -- 1. 玩家BUFF: C_UnitAuras原始字段(只输出高ID>1000000或关键ID, 定位层数真实语义)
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
    -- 2. 目标debuff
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
    -- 3. 技能CD接口对比 (定位 getSpellCD 各通道真实返回值)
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
    -- 4. GCD / 施法 / 能量 / 目标死亡
    o[#o+1] = string.format("=== GCD=%s lastGCDStart=%s GCDlock=%s ===",
        tostring(Engine and Engine.getGCD()), tostring(Executor.lastGCDStart),
        tostring(Engine and Engine.getGCDLock()))
    if UnitExists("target") then
        o[#o+1] = string.format("目标 hp=%s/%s 死亡估算=%s", UnitHealth("target"), UnitHealthMax("target"), tostring(Engine and Engine.getTargetDeadTime()))
    end
    -- 5. 当前APL决策 + diag
    if APL and APL.Callback then
        local ok3, res = pcall(APL.Callback)
        o[#o+1] = "APL决策=" .. tostring(res) .. "(" .. tostring(res and GetSpellInfo(res) or "") .. ")"
        if APL.diag then local ok4, d = pcall(APL.diag); if ok4 then o[#o+1] = "APL diag=" .. tostring(d) end end
    end
    return table.concat(o, "\n")
end

Executor.getLastSpell = function()
    -- 显示/施放分离: 显示读 _displayPos(读条/引导中冻结当前读条技能, 读条结束更新为chanPos预读), 施放读chanPos
    --  读条中chanPos被预读更新为"读条结束应放技能", 若显示也读chanPos会读条中跳技能; 故显示走_displayPos保持读条技能, 读完才显示下一技能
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
    -- 输出玩家所有BUFF(name + id + 层数 + 剩余), 验证高ID BUFF 是否被 UnitBuff 返回/匹配
    local o = {}
    for i = 1, 40 do
        local name, _, count, _, _, exp, _, _, _, sid = UnitBuff("player", i)
        if not name then break end
        local remain = (exp and exp > 1) and (exp - GetTime()) or -1
        o[#o+1] = string.format("[%d] %s id=%s 层=%s 剩=%.1f", i, name, tostring(sid), tostring(count), remain)
    end
    return table.concat(o, "\n")
end

Executor.bindKey = function()
    if castBtn then
        SetOverrideBindingClick(castBtn, true, KEYBIND, BUTTON_NAME, "LeftButton")
    end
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
    if HuaGuDuoDB then HuaGuDuoDB.keybind = key end  -- 无条件记录(与UI一致, 持久化)
    if InCombatLockdown() then
        print("花咕朵: 战斗中无法改键位, 脱战后将自动应用 " .. key)
        return false
    end
    if castBtn then
        ClearOverrideBindings(castBtn)   -- 清旧键残留, 避免旧override与新键叠加导致接管失败
        SetOverrideBindingClick(castBtn, true, key, BUTTON_NAME, "LeftButton")
        KEYBIND = key
        print("花咕朵: 键位已绑定 " .. key .. " (override接管, 屏蔽动作条同键默认施法)")
    else
        -- 按钮未就绪: 仅记录键位, 加载/脱战后自动应用, 不打扰玩家
    end
    return true
end
-- 客户端实际施放日志(/ly castlog): 核对"插件信道施放"与"客户端实际施放"是否一致, 定位重复施法(探针只看信道帧, 客户端实际施放是盲区)
--  展示三条线: 信道帧(插件认为) + SUCCEEDED + 战斗日志(权威, 与伤害同源, 绝不看漏)
Executor.printClientCast = function()
    local clog = Executor.combatCast or {}
    local out = { "花咕朵: 权威真实施放(战斗日志, 最近" .. #clog .. "条)" }
    local t0 = clog[1] and clog[1].t or 0
    local dup = {}
    for i = 2, #clog do
        if clog[i].id == clog[i-1].id and (clog[i].t - clog[i-1].t) < 2.5 then
            dup[#dup+1] = string.format("重复:%s(%d) x2 间隔%.2fs", GetSpellInfo(clog[i].id) or clog[i].id, clog[i].id, clog[i].t - clog[i-1].t)
        end
    end
    for i = #clog, math.max(1, #clog - 24), -1 do
        local e = clog[i]
        local name = GetSpellInfo(e.id) or tostring(e.id)
        out[#out+1] = string.format("[%d] t=%.1f 施放:%s(%d)", i, e.t - t0, name, e.id)
    end
    if #dup > 0 then
        out[#out+1] = "==== 战斗日志检测到疑似重复施放 ===="
        for _, d in ipairs(dup) do out[#out+1] = "  " .. d end
    else
        out[#out+1] = "==== 战斗日志未检测到短间隔同技能重复 ===="
    end
    print(table.concat(out, "\n"))
    -- 附 SUCCEEDED 时间线(可缺失, 备查)
    local slog = Executor.clientCast or {}
    local o2 = { "花咕朵: SUCCEEDED 记录(最近" .. #slog .. "条)" }
    local s0 = slog[1] and slog[1].t or 0
    for i = #slog, math.max(1, #slog - 12), -1 do
        local e = slog[i]
        o2[#o2+1] = string.format("[%d] t=%.1f 施放:%s(%d)", i, e.t - s0, GetSpellInfo(e.id) or e.id, e.id)
    end
    print(table.concat(o2, "\n"))
end

-- 天赋切换后立即强制用当前(新)APL决策一次: 让推荐/显示/施放链在切换瞬间就指向新专精, 不空等下一帧
Executor.forceRecommend = function(force)
    if not ready then return end
    if updateRecommend then pcall(updateRecommend, force ~= false) end
end

-- 切换当前专精 APL (脱战): 换 APL 后销毁旧信道帧, 重建信道
Executor.setAPL = function(apl)
    if not (apl and apl.ActionList) then return false end
    if InCombatLockdown() then
        print("花咕朵: 战斗中无法切换APL, 脱战后将自动切换")
        HuaGuDuo.PendingAPL = apl
        return false
    end
    if HuaGuDuo.APL == apl and ready then return true end
    HuaGuDuo.APL = apl
    APL = apl
    if castBtn then castBtn:Hide() end
    if header then header:Hide() end
    if bridge then bridge:Hide() end
    -- 彻底销毁旧池帧(切换保留 header 但换池, 旧池必须释放, 防旧APL池帧残留干扰受限侧遍历)
    for _, f in ipairs(poolFrames) do
        if f then f:Hide(); pcall(f.SetParent, f, nil) end
    end
    poolFrames = {}
    posMap = {}
    ready = false
    chanPos = nil
    lastSent = nil
    Executor.lastSpellID = 0
    Executor.lastMacro = ""
    Executor.history = {}
    -- 切专精复位全部运行时缓存: 防止旧专精残留(施法锁/读条/起手/去抖)导致新专精推荐冻结或乱放
    --  断档释放链(S0-S11/施法锁设置逻辑)不在此改动, 仅清跨专精残留
    Executor.castLockUntil = 0
    Executor.castRemain = nil
    Executor._wasCasting = false
    Executor._inCasting = false
    Executor._precastT = nil
    Executor.protect = false
    Executor.lastCastTime = 0
    Executor.lastCastID = 0
    Executor.lastClickPos = nil
    Executor.lastGCDStart = nil
    Executor.lastCastDedupUntil = nil
    Executor._recT = nil
    Executor._displayPos = nil
    Executor.chanID = nil
    Executor.chanOffGCD = nil
    Executor.curGCDBase = nil
    Executor.timer = 0
    SetupSecureButton()
    print("花咕朵: 已切换APL -> " .. tostring(apl.Name or "?"))
    return true
end

-- 脱战后自动应用保存的键位(战斗中绑定也能记忆)
local bindRestore = CreateFrame("Frame")
bindRestore:RegisterEvent("PLAYER_REGEN_ENABLED")
bindRestore:SetScript("OnEvent", function(self, event)
    if event ~= "PLAYER_REGEN_ENABLED" then return end
    -- 战斗中排队的 APL 切换, 脱战后立即应用
    if HuaGuDuo.PendingAPL then
        local p = HuaGuDuo.PendingAPL
        HuaGuDuo.PendingAPL = nil
        if Executor.setAPL(p) then
            -- 切换生效后刷新配置面板(爆发/治疗随当前天赋重排), 若面板当前停在专精页则同步重建
            local U = HuaGuDuo.UI
            if U and U.syncBurst and U.rebuildBurst then
                U.syncBurst(); U.rebuildBurst()
                if U.syncHeal then U.syncHeal() end
                if U.rebuildHeal then U.rebuildHeal() end
            end
        end
    end
    Executor.castLog = {}   -- 脱战重置施放计数, 下次战斗可再次起手爆发
    Executor.castTimes = {}
    if not castBtn then return end
    local k = curKeybind()
    KEYBIND = k
    ClearOverrideBindings(castBtn)
    SetOverrideBindingClick(castBtn, true, k, BUTTON_NAME, "LeftButton")
    -- 脱战/登录自动重绑不打扰玩家(仅在用户主动 setKeybind 修改快捷键时才提示)
end)

-- BUFF变化事件: 立即强制决策(绕过技能切换防抖0.15s), 解决"BUFF检测滞后"
--  (如正义层数到位需立即切技能, 原防抖挡住致滞后); UNIT_AURA(player+target)脱战注册战斗中触发
--  事件回调非受限(不taint), force=updateRecommend(true)绕过防抖立即重算; 读条/施法时间锁内不强制(读完再切)
local auraFrame = CreateFrame("Frame")
auraFrame:RegisterUnitEvent("UNIT_AURA", "player", "target")
auraFrame:SetScript("OnEvent", function(self, event, unit)
    if unit ~= "player" and unit ~= "target" then return end
    if Executor.castLockUntil and GetTime() < Executor.castLockUntil then return end
    if Executor.enabled and updateRecommend then pcall(updateRecommend, true) end
end)

-- ============================================================
-- 检测模块: 记录实际施放 vs 标准循环(决策推荐) + 点击数据, 对比研判
--  数据源: Executor.castSeq(施放序列, chanFeedback记录) + Executor.logBuffer(决策日志) + lastSpellID(最新推荐)
--  判定: ① 池帧错位=施放技能≠施放时刻chanPos对应技能(信道删脚本映射异常) ② 决策滞后=施放后最新推荐才变(施放读旧)
--  输出: /hgd detect
-- ============================================================
Executor.detect = function(n)
    n = n or 15
    local seq = Executor.castSeq or {}
    local list = APL and APL.ActionList or {}
    local latest = Executor.lastSpellID  -- 最新决策推荐(标准循环当前应放)
    local out = {}
    local function nm(id)
        if not id or id <= 0 then return tostring(id) end
        local g = GetSpellInfo(id)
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
        local recName = recRow and (GetSpellInfo(recSid) or tostring(recRow[3] or recRow[1])) or "?"
        local m1 = (recSid == c.sid) and "OK" or "错位"
        if m1 == "错位" then frameErr = frameErr + 1 end
        local m2 = ""
        if latest and latest ~= c.sid and latest ~= 6603 then
            m2 = " [已切下一技能:" .. nm(latest) .. "]"  -- 施放后决策切到下一技能=正常前进, 非"施放读到旧推荐/滞后"
            lagAfter = lagAfter + 1
        end
        lines[#lines+1] = string.format("#%2d 施放:%-14s 当时推荐:%-10s 池偏:%.0f %s%s", clicks, nm(c.sid), recName, c.gap or 0, m1, m2)
    end
    for k = #lines, 1, -1 do out[#out+1] = lines[k] end
    out[#out+1] = "---"
    out[#out+1] = string.format("点击:%d 平均池偏:%.1f 最大池偏:%.0f | 池帧错位:%d | 决策已前进:%d", clicks, clicks>0 and gapSum/clicks or 0, gapMax, frameErr, lagAfter)
    out[#out+1] = "研判:"
    if frameErr > 0 then out[#out+1] = "  · 池帧错位>0 → 施放技能≠当时推荐, 信道删脚本/posMap映射异常, 需排查信道机制" end
    if lagAfter > 0 then out[#out+1] = "  · 决策已前进>0 → 施放时读到正确推荐(施放=当时推荐), 施放后决策切到下一技能=正常前进, 非滞后, 无需加宽施法锁" end
    if clicks > 0 and gapSum/clicks > 1.2 then out[#out+1] = "  · 平均池偏较大 → 受限脚本池帧遍历较深(补位效率), 非施放延迟, 与锁无关; 帧错位=0则无需调锁" end
    if frameErr == 0 and lagAfter == 0 then out[#out+1] = "  · 施放=推荐=最新, 无偏差, 循环一致" end
    -- 断档检测: 信道施放(castSeq) vs 客户端实放(combatCast/SUCCEEDED)
    --  探针只记录"信道发出的施放命令", 客户端是否真的执行是盲区;
    --  断档真实形态=插件施放命令被客户端吞掉(时机不在SpellQueueWindow/GCD队列窗口) -> 玩家看到空档但探针显示"施放成功"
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
            for _, d in ipairs(dropped) do out[#out+1] = "  " .. d end
            out[#out+1] = "  · 存在信道施放但客户端未执行 → 施放命令被吞(时机不在客户端队列窗口), 需对齐SpellQueueWindow/GCD排队时机"
        else
            out[#out+1] = "  · 所有信道施放均被客户端执行(无命令被吞), 断档非源于命令被吞"
        end
    elseif #src == 0 then
        out[#out+1] = "---断档检测: 客户端实放记录为空(战斗日志/SUCCEEDED未采集), 无法对比断档---"
    end
    return table.concat(out, "\n")
end

-- 施法容限探针输出: 逐条显示点击时刻的读条剩余/容限窗口/预读切换/决策/实际施放, 判断"利用施法容限"是否正确
--  用法: /hgd probe [条数]   数据: chanSend(决策标签) + chanFeedback(实际施放) 配对
Executor.probe = function(n)
    n = n or 20
    local pl = Executor.probeLog or {}
    local list = APL and APL.ActionList or {}
    local out = {}
    local function posName(p)
        local r = p and list[p]
        if r then
            local id = tonumber(r[1]) or 0
            local g = id > 0 and GetSpellInfo(id) or nil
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

-- 爆发/瞬发施放追踪输出(/ly burst): 查看瞬发爆发施放后逐帧释放层状态, 定位"瞬发后断档"的静默根因
--  数据源: OnUpdate 里 _burstOn 开启后逐帧记录的 _burstTrace(protect/读条残留/chanPos/chanID/lastCast)
Executor.burstTrace = function()
    local b = Executor._burstTrace or {}
    local t0 = b[1] and b[1].t or 0
    local out = { "=== 花咕朵 爆发/瞬发追踪 (最近" .. #b .. "条, 最后一次施放后2.5s) ===" }
    if #b == 0 then
        out[#out+1] = "  (无追踪数据: 请施放一次瞬发爆发如冰冷血脉/祈求后再 /hgd burst)"
    end
    for i = #b, math.max(1, #b - 59), -1 do
        local e = b[i]
        local remain = e.cEnd and (math.floor((e.cEnd - e.t) * 100) / 100) or nil
        out[#out+1] = string.format("[%d] t=%.1f protect=%s pCast=%s 引导=%s petCast=%s pet引导=%s 读条剩=%s chanPos=%s chanID=%s lastCast=%s",
            i, e.t - t0, tostring(e.protect), tostring(e.cast), tostring(e.chan),
            tostring(e.pCast), tostring(e.pChan), tostring(remain or "-"),
            tostring(e.chanPos), tostring(e.chanID), tostring(e.lastCast))
    end
    return table.concat(out, "\n")
end

HuaGuDuo.Executor = Executor
return Executor
