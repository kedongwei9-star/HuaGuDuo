--[2026-11-03 爆发策略引擎: 统一接管"什么时候该开爆发".
-- 设计目标:
-- 1) 每个BOSS的爆发窗口不同: 用 HGD_BossLibrary 的 cd/duration/burstBlock/cycleEffect
--    和实战观测到的施放时刻, 推算下一次免伤/转阶段/强制走位窗口; 窗口内或即将进入时压住爆发.
-- 2) 既看时间也看触发: 团队嗜血/英勇、被动饰品触发/主动饰品就绪、自身关键Buff.
-- 3) 收益最大化优先: 默认要求所选条件全部满足; 等待超时后按 3→2→1 个条件逐级降级,
--    既不无限等待也不错过一次爆发.
-- 4) 只读查询, 不直接施法; Executor 在策略压住时临时关闭 APL 的爆发配置键并重跑求值.]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.BurstPolicy then return HuaGuDuo.BurstPolicy end

local Engine = HuaGuDuo.Engine
local Expansion = HuaGuDuo.Expansion
local GetTime = GetTime
local UnitExists = UnitExists
local UnitIsDeadOrGhost = UnitIsDeadOrGhost
local UnitBuff = UnitBuff
local UnitCastingInfo = UnitCastingInfo
local UnitChannelInfo = UnitChannelInfo
local GetInventoryItemTexture = GetInventoryItemTexture
local GetInventoryItemID = GetInventoryItemID

local M = {}
HuaGuDuo.BurstPolicy = M

local DEFAULTS = {
    mode = "smart",
    waitRaid = true,
    waitTrinket = true,
    waitSelf = true,
    avoidBoss = true,
    maxWait = 10,
    blockLead = 6,
    --[2026-11-03 错峰释放: 爆发技能不一次性全开, 避免把多个GCD花在开爆发上;
    -- 急速类还要避开已有的急速效果, 否则读条快于GCD下限, 多出来的急速实际被浪费]
    stagger = true,
    staggerGap = 2,
    hasteGuard = true,
    hasteKeep = 5,
}

--团队爆发类Buff: 嗜血/英勇/时间扭曲/远古狂乱 + 能量灌注(常见单体爆发信号)
local RAID_BUFFS = {
    [2825] = "嗜血",
    [32182] = "英勇",
    [80353] = "时间扭曲",
    [90355] = "远古狂乱",
    [10060] = "能量灌注",
}
local RAID_CAST_IDS = {
    [2825] = true,
    [32182] = true,
    [80353] = true,
    [90355] = true,
}

--自身关键触发Buff: 按专精给"等它触发再爆发"的短时Proc. 找不到对应专精时视为已满足,
--避免默认全选条件下让不相关专精白等. 名字走客户端本地化, 不写死技能ID.
local SELF_PROC = {
    ["MAGE:FIRE"] = { { "法术连击" } },
    ["MAGE:FROST"] = { { "寒冰指" } },
    ["MAGE:ARCANE"] = { { "飞弹速射" } },
    ["WARRIOR:FURY"] = { { "血涌" } },
    ["WARRIOR:ARMS"] = { { "猝死" } },
    ["DEATHKNIGHT:FROST"] = { { "杀戮机器" } },
    ["HUNTER:BEASTMASTERY"] = { { "荷枪实弹" } },
    ["HUNTER:MARKSMANSHIP"] = { { "荷枪实弹" } },
    ["HUNTER:SURVIVAL"] = { { "荷枪实弹" } },
    ["SHAMAN:ENHANCEMENT"] = { { "漩涡武器", 4 } },
    ["WARLOCK:DEMONOLOGY"] = { { "熔火之心" } },
    ["WARLOCK:DESTRUCTION"] = { { "反冲" } },
    ["WARLOCK:AFFLICTION"] = { { "夜幕" } },
    ["PALADIN:RETRIBUTION"] = { { "战争艺术" } },
    ["DRUID:FERAL"] = { { "清晰预兆" } },
    ["DRUID:BALANCE"] = { { "月蚀" } },
}

--急速类爆发标签: 与已生效的急速叠在一起会撞GCD下限, 需错峰放
local HASTE_LABEL = {
    ["冰冷血脉"] = true,
    ["急速射击"] = true,
    ["元素掌握"] = true,
    ["能量灌注"] = true,
    ["嗜血"] = true,
    ["英勇"] = true,
    ["时间扭曲"] = true,
    ["远古狂乱"] = true,
}
--玩家身上可查询的急速Buff(自身爆发 + 团队爆发), 用于判断"已有急速还剩多久"
local HASTE_BUFF_IDS = { 2825, 32182, 80353, 90355, 12472, 3045, 16166, 10060 }

--额外需要压住的爆发配置键. BurstDefs 已覆盖大部分, 这里补 APL 内部的总开关/起手开关.
local EXTRA_BURST_KEYS = {
    "autoBurst",
    "autoFirstBurst",
    "enableAutoBurst",
}

local state = {
    npcID = nil,
    bossName = nil,
    unit = nil,
    data = nil,
    idMap = nil,
    timers = {},          -- spellID -> { nextAt = 预测下一次施放, ab = 对应技能 }
    combatStart = nil,
    lastRaidBurst = nil,  -- 观测到团队爆发施放的时刻
    forceUntil = 0,
    graceUntil = 0,
    holdStart = nil,
    lastReason = "",
    lastHold = false,
    lastBurstCast = nil,  -- 最近一次爆发技能施放时刻(用于错峰)
}

local function getCfg()
    local db = _G.HuaGuDuoDB
    local p = type(db) == "table" and db.burstPolicy or nil
    if type(p) ~= "table" then return nil end
    return p
end

local function opt(name)
    local p = getCfg()
    local v = p and p[name]
    if name == "mode" then
        return v or DEFAULTS.mode
    elseif name == "maxWait" then
        return tonumber(v) or DEFAULTS.maxWait
    elseif name == "blockLead" then
        return tonumber(v) or DEFAULTS.blockLead
    elseif name == "staggerGap" then
        return tonumber(v) or DEFAULTS.staggerGap
    elseif name == "hasteKeep" then
        return tonumber(v) or DEFAULTS.hasteKeep
    end
    if type(v) == "boolean" then return v end
    return DEFAULTS[name]
end

local function auraRemain(idOrName, filter)
    if HGD_getBuff then
        local remain, count = HGD_getBuff("player", idOrName, filter)
        if remain and remain > 0 then return remain, count end
    end
    return 0, 0
end

local function buffActive(idOrName, minCount)
    local _, count = auraRemain(idOrName, "HELPFUL")
    if count and count > 0 then
        return (not minCount) or count >= minCount
    end
    return false
end

--被动饰品/触发类Buff: 用装备图标匹配玩家身上的短时Buff, 避免维护一长串饰品ID.
--客户端UnitBuff字段: name, icon, count, debuffType, duration, expirationTime...
local function trinketProcActive()
    if not GetInventoryItemTexture or not UnitBuff then return false end
    local icons = {}
    for _, slot in ipairs({ 13, 14 }) do
        local tex = GetInventoryItemTexture("player", slot)
        if tex then icons[tex] = true end
    end
    if not next(icons) then return false end
    local now = GetTime()
    for i = 1, 40 do
        local a = { UnitBuff("player", i) }
        local name = a[1]
        if not name then break end
        if icons[a[2]] or icons[a[3]] then
            --兼容两种客户端字段布局: duration/expirationTime 可能是 5/6 或 6/7
            local d, e = a[5], a[6]
            if not (d and e and e > 1) then d, e = a[6], a[7] end
            if d and d > 0 and e and e > 1 then
                local remain = e - now
                if remain > 0 and remain <= 30 then return true end
            end
        end
    end
    return false
end

local function trinketReady()
    if Engine and Engine.hasBurstReady then
        return Engine.hasBurstReady(nil, { 13, 14 })
    end
    return false
end

local function hasTrinketEquipped()
    if not GetInventoryItemID then return true end --客户端无API时按"有饰品"处理, 避免条件被当成满足
    local ok1, id1 = pcall(GetInventoryItemID, "player", 13)
    local ok2, id2 = pcall(GetInventoryItemID, "player", 14)
    return (ok1 and id1) or (ok2 and id2) or false
end

--单人不可能有团队爆发(嗜血/英勇/能量灌注), 此时该条件视为满足, 避免单人内容白等10秒
--[2026-11-04 熊猫人适配: 5.5.4 现代引擎优先 IsInRaid/IsInGroup/GetNumGroupMembers,
-- 旧 GetNumRaidMembers/GetNumPartyMembers 可能已移除; 原实现缺 API 时按单人处理,
-- 会让团队副本里"等团队爆发"条件被误判满足, 策略在副本内失效]
local function inGroup()
    if IsInRaid and IsInRaid() then return true end
    if IsInGroup and IsInGroup() then return true end
    if GetNumGroupMembers then
        local ok, v = pcall(GetNumGroupMembers)
        if ok and (tonumber(v) or 0) > 1 then return true end
    end
    local n = 0
    if GetNumPartyMembers then
        local ok, v = pcall(GetNumPartyMembers)
        if ok then n = n + (tonumber(v) or 0) end
    end
    if GetNumRaidMembers then
        local ok, v = pcall(GetNumRaidMembers)
        if ok then n = n + (tonumber(v) or 0) end
    end
    return n > 0
end

local function selfProcActive(apl)
    local key = apl and apl.key
    local list = key and SELF_PROC[key]
    if not list then return true end -- 未知专精不阻塞
    for _, entry in ipairs(list) do
        if buffActive(entry[1], entry[2]) then return true end
    end
    return false
end

local function raidBurstActive()
    local now = GetTime()
    if state.lastRaidBurst and (now - state.lastRaidBurst) <= 4 then return true, "团队爆发" end
    for id, label in pairs(RAID_BUFFS) do
        local remain = auraRemain(id, "HELPFUL")
        if remain > 0 then return true, label end
    end
    return false
end

--==================== 急速重叠 / 错峰 ====================

--当前生效的急速效果最长剩余秒数(0=没有)
local function hasteRemaining()
    local maxR = 0
    for i = 1, #HASTE_BUFF_IDS do
        local r = auraRemain(HASTE_BUFF_IDS[i], "HELPFUL")
        if r > maxR then maxR = r end
    end
    return maxR
end

--当前专精的爆发技能名集合(用于识别玩家刚放的是哪个爆发)与急速类键
local labelCache = { key = "?", set = {}, haste = {} }
local function getBurstDefs(apl)
    if not apl then return nil end
    if apl.BurstSkills and #apl.BurstSkills > 0 then return apl.BurstSkills end
    return HuaGuDuo.BurstDefs and HuaGuDuo.BurstDefs[apl.key]
end

local function refreshLabelCache(apl)
    local key = apl and apl.key or "?"
    if labelCache.key == key then return labelCache end
    local set, haste = {}, {}
    local defs = getBurstDefs(apl)
    if defs then
        for _, e in ipairs(defs) do
            local k, label = e and e[1], e and e[2]
            if type(label) == "string" and label ~= "" then
                set[label] = true
                if HASTE_LABEL[label] then haste[#haste + 1] = k end
            end
        end
    end
    labelCache.key = key
    labelCache.set = set
    labelCache.haste = haste
    return labelCache
end

--==================== BOSS 时间轴 ====================

local function isBlocking(ab)
    if ab.burstBlock then return true end
    local ce = ab.cycleEffect
    if ce then
        if ce.kind == "stop" then return true end
        if ce.kind == "suppress" and (ce.suppress == "burst" or type(ce.suppress) == "table") then return true end
    end
    return false
end

local function buildIdMap(data)
    local map = {}
    for _, ab in ipairs(data.abilities or {}) do
        if ab.spellID then map[ab.spellID] = ab end
        if ab.detectSpellID then map[ab.detectSpellID] = ab end
    end
    return map
end

--npcID -> BOSS数据静态索引, 避免每次推荐都遍历整张BossAbilities表
local NPC_TO_BOSS, NPC_TO_NAME = {}, {}
for name, d in pairs(HuaGuDuo.BossAbilities or {}) do
    if type(d) == "table" and d.npcID then
        if type(d.npcID) == "table" then
            for _, v in ipairs(d.npcID) do
                NPC_TO_BOSS[v] = d
                NPC_TO_NAME[v] = name
            end
        else
            NPC_TO_BOSS[d.npcID] = d
            NPC_TO_NAME[d.npcID] = name
        end
    end
end

local function refreshBoss()
    local candidates = { "target", "boss1", "boss2", "boss3", "boss4", "focus" }
    local npcID, unit, data, name
    for _, u in ipairs(candidates) do
        if UnitExists(u) and not UnitIsDeadOrGhost(u) then
            local id = HuaGuDuo.GetNpcID and HuaGuDuo.GetNpcID(u)
            if id and NPC_TO_BOSS[id] then
                npcID, unit, data, name = id, u, NPC_TO_BOSS[id], NPC_TO_NAME[id]
                break
            end
        end
    end
    if npcID ~= state.npcID then
        state.npcID = npcID
        state.data = data
        state.bossName = name
        state.idMap = data and buildIdMap(data) or nil
        state.timers = {}
    end
    state.unit = unit
end

local function targetCasting(spellID)
    if not spellID or not state.unit then return false end
    if UnitCastingInfo then
        local _, _, _, _, _, _, _, _, sid = UnitCastingInfo(state.unit)
        if sid == spellID then return true end
    end
    if UnitChannelInfo then
        local _, _, _, _, _, _, _, _, sid = UnitChannelInfo(state.unit)
        if sid == spellID then return true end
    end
    return false
end

local function activeBlock()
    local data = state.data
    if not data then return false end
    for _, ab in ipairs(data.abilities or {}) do
        if isBlocking(ab) then
            local sid = ab.spellID
            local dsid = ab.detectSpellID
            --BOSS正在施放 / 玩家身上已有对应的强制走位/免伤Debuff
            if targetCasting(sid) or targetCasting(dsid) then
                return true, ab.note or tostring(sid)
            end
            if (sid and auraRemain(sid, "HARMFUL") > 0) or
                (dsid and auraRemain(dsid, "HARMFUL") > 0) or
                (sid and auraRemain(sid, "HELPFUL") > 0) then
                return true, ab.note or tostring(sid)
            end
        end
    end
    if HuaGuDuo.IsBurstBlocked and HuaGuDuo.IsBurstBlocked("target") then
        return true, "爆发阻断窗口"
    end
    return false
end

local function imminentBlock()
    local now = GetTime()
    local lead = opt("blockLead")
    for _, rec in pairs(state.timers) do
        local ab = rec.ab
        if ab and isBlocking(ab) then
            local at = rec.nextAt
            local cd = tonumber(ab.cd)
            --错过预测点则顺延到下一个周期, 避免预测永久停留在过去
            if at and at <= now and cd and cd > 0 then
                local missed = math.floor((now - at) / cd) + 1
                at = at + missed * cd
                rec.nextAt = at
            end
            local delta = at - now
            local castTime = tonumber(ab.castTime) or 0
            if delta >= 0 and delta <= lead + castTime then
                return true, ab.note or tostring(ab.spellID)
            end
        end
    end
    return false
end

local function onBossCast(spellID)
    if not spellID or not state.idMap then return end
    local ab = state.idMap[spellID]
    if not ab then return end
    local cd = tonumber(ab.cd)
    if cd and cd > 0 then
        state.timers[ab.spellID or spellID] = {
            nextAt = GetTime() + cd,
            ab = ab,
        }
    end
end

--==================== 条件与降级 ====================

local function collectConditions(apl)
    local list = {}
    if opt("waitRaid") then
        local ok, label = raidBurstActive()
        if not ok and not inGroup() then ok, label = true, "单人" end
        list[#list + 1] = { key = "raid", label = "团队嗜血/英勇", ok = ok, detail = label }
    end
    if opt("waitTrinket") then
        local ok = trinketProcActive() or trinketReady() or not hasTrinketEquipped()
        list[#list + 1] = { key = "trinket", label = "饰品触发/就绪", ok = ok }
    end
    if opt("waitSelf") then
        list[#list + 1] = { key = "self", label = "自身关键Buff", ok = selfProcActive(apl) }
    end
    return list
end

local function requiredCount(n, frac)
    if frac >= 1 then return 0 end
    if n <= 1 then return n end
    if n == 2 then
        return frac >= 0.5 and 1 or 2
    end
    --n>=3: 40%时放开1个条件, 70%时只保留最强1个, 100%全放开
    if frac >= 0.7 then return 1 end
    if frac >= 0.4 then return 2 end
    return n
end

local function beginGrace(maxWait)
    state.graceUntil = GetTime() + math.max(2, maxWait * 0.3)
    state.holdStart = nil
end

--==================== 对外接口 ====================

function M.ShouldHold(apl)
    if not state.combatStart then
        state.lastHold = false
        state.lastReason = ""
        return false
    end
    refreshBoss()
    local now = GetTime()

    --BOSS窗口是硬约束: 免伤/转阶段/强制走位时不浪费爆发, 即使已超时也不放
    if opt("avoidBoss") then
        local active, name = activeBlock()
        if active then
            state.lastHold = true
            state.lastReason = "避开BOSS窗口: " .. tostring(name)
            return true
        end
        local soon, name2 = imminentBlock()
        if soon then
            state.lastHold = true
            state.lastReason = "临近BOSS窗口: " .. tostring(name2)
            return true
        end
    end

    --手动强制窗口(面板"立即爆发"或 /hgd burst now)只绕过等待条件, 不绕过BOSS窗口
    if now < (state.forceUntil or 0) then
        state.graceUntil = 0
        state.holdStart = nil
        state.lastHold = false
        state.lastReason = "手动爆发"
        return false
    end

    local mode = opt("mode")
    if mode == "eager" then
        state.holdStart = nil
        state.graceUntil = 0
        state.lastHold = false
        state.lastReason = "就绪即用"
        return false
    end
    if mode == "manual" then
        state.lastHold = true
        state.lastReason = "只手动"
        return true
    end
    if now < (state.graceUntil or 0) then
        state.lastHold = false
        state.lastReason = "降级放行"
        return false
    end

    local conds = collectConditions(apl)
    local n = #conds
    if n == 0 then
        state.holdStart = nil
        state.lastHold = false
        state.lastReason = "无等待条件"
        return false
    end

    local okCount = 0
    for _, c in ipairs(conds) do
        if c.ok then okCount = okCount + 1 end
    end
    if okCount >= n then
        state.holdStart = nil
        state.graceUntil = 0
        state.lastHold = false
        state.lastReason = "条件全部满足"
        return false
    end

    if not state.holdStart then state.holdStart = now end
    local elapsed = now - state.holdStart
    local maxWait = opt("maxWait")
    if maxWait <= 0 then
        state.holdStart = nil
        state.lastHold = false
        state.lastReason = "最长等待为0"
        return false
    end
    local frac = elapsed / maxWait
    local need = requiredCount(n, frac)
    if okCount >= need then
        beginGrace(maxWait)
        state.lastHold = false
        state.lastReason = string.format("降级放行 %d/%d", okCount, n)
        return false
    end

    state.lastHold = true
    local missing = {}
    for _, c in ipairs(conds) do
        if not c.ok then missing[#missing + 1] = c.label end
    end
    state.lastReason = string.format("等待 %s (%.0f/%d秒)", table.concat(missing, "/"), elapsed, maxWait)
    return true
end

function M.ForceNow(seconds)
    if not state.combatStart then return false end
    state.forceUntil = GetTime() + (tonumber(seconds) or 8)
    state.graceUntil = 0
    state.holdStart = nil
    return true
end

function M.ResetHold()
    state.forceUntil = 0
    state.graceUntil = 0
    state.holdStart = nil
    state.lastHold = false
    state.lastReason = ""
    --[2026-11-15 同步4.5: 状态变更后作废爆发判定缓存(ResetCombat 走本函数, 无需重复清理)]
    M._gbkCache = nil
end

function M.ResetCombat()
    state.timers = {}
    state.combatStart = nil
    state.lastRaidBurst = nil
    state.lastBurstCast = nil
    M.ResetHold()
end

---策略压住时, 返回需要临时关闭的 APL 爆发配置键.
function M.GetBurstKeys(apl)
    local out, seen = {}, {}
    local function add(k)
        if k and not seen[k] then
            seen[k] = true
            out[#out + 1] = k
        end
    end
    if not apl then return out end
    add("autoBurst")
    local defs = apl.BurstSkills
    if not (defs and #defs > 0) then
        defs = HuaGuDuo.BurstDefs and HuaGuDuo.BurstDefs[apl.key]
    end
    if defs then
        for _, e in ipairs(defs) do add(e and e[1]) end
    end
    for _, k in ipairs(EXTRA_BURST_KEYS) do add(k) end
    --导入APL/未登记的布尔键: 仅兜底抓 key 名里带 burst 的开关
    if type(apl.config) == "table" then
        local keys = {}
        for k, v in pairs(apl.config) do
            if type(v) == "boolean" and type(k) == "string" and k:lower():find("burst", 1, true) then
                keys[#keys + 1] = k
            end
        end
        for _, k in ipairs(keys) do add(k) end
    end
    return out
end

---本帧需要临时关闭的爆发键: 策略压住=全部; 否则只错峰/急速保护相关的子集.
---返回空表表示不干预.
function M.GetBlockedKeys(apl)
    --[2026-11-15 同步4.5: 本函数挂在20Hz求值链路上, 但爆发判定(扫光环/饰品/团队buff)粒度
    -- 只需0.2s(爆发CD以分钟计). 结果按专精缓存0.2s, 消除轻微卡顿的每帧固定开销]
    local now = GetTime()
    local ck = apl and apl.key or "?"
    local c = M._gbkCache
    if c and c.key == ck and (now - c.t) < 0.2 then return c.r end
    local r = M._getBlockedKeysInner(apl)
    M._gbkCache = { key = ck, t = now, r = r }
    return r
end

function M._getBlockedKeysInner(apl)
    if M.ShouldHold(apl) then
        return M.GetBurstKeys(apl)
    end
    local now = GetTime()
    --手动强制窗口内不做错峰干预(用户明确要求立即爆发)
    if now < (state.forceUntil or 0) then return {} end

    local cache = refreshLabelCache(apl)
    if opt("stagger") then
        local gap = opt("staggerGap")
        if gap > 0 and state.lastBurstCast and (now - state.lastBurstCast) < gap then
            return M.GetBurstKeys(apl)
        end
    end
    if opt("hasteGuard") then
        local remain = hasteRemaining()
        if remain > opt("hasteKeep") and #cache.haste > 0 then
            return cache.haste
        end
    end
    return {}
end

---供面板/命令展示的只读状态, 不改变等待计时.
function M.GetStatus(apl)
    refreshBoss()
    local block, blockName = activeBlock()
    local soon, soonName = imminentBlock()
    local conds = collectConditions(apl)
    local status = {
        mode = opt("mode"),
        block = block,
        blockName = blockName,
        imminent = soon,
        imminentName = soonName,
        lastHold = state.lastHold,
        lastReason = state.lastReason,
        bossName = state.bossName,
        combat = state.combatStart ~= nil,
        inGrace = GetTime() < (state.graceUntil or 0),
        elapsed = state.holdStart and (GetTime() - state.holdStart) or 0,
        maxWait = opt("maxWait"),
        conditions = conds,
        stagger = opt("stagger"),
        staggerGap = opt("staggerGap"),
        hasteGuard = opt("hasteGuard"),
        hasteKeep = opt("hasteKeep"),
        hasteRemain = hasteRemaining(),
        sinceBurst = state.lastBurstCast and (GetTime() - state.lastBurstCast) or nil,
    }
    return status
end

function M.GetStatusLine(apl)
    local st = M.GetStatus(apl)
    if not st.combat then return "状态: 未进战斗" end
    if st.block then return "状态: 避开BOSS窗口 · " .. tostring(st.blockName) end
    if st.imminent then return "状态: 临近BOSS窗口 · " .. tostring(st.imminentName) end
    if st.mode == "manual" then return "状态: 只手动 · 点\"立即爆发\"或 /hgd burst now" end
    if st.stagger and st.sinceBurst and st.sinceBurst < st.staggerGap then
        return string.format("状态: 错峰等待 · %.1f秒后可放下一个爆发", st.staggerGap - st.sinceBurst)
    end
    if st.hasteGuard and st.hasteRemain > st.hasteKeep then
        return string.format("状态: 急速重叠保护 · 已有急速剩余%.0f秒, 暂缓急速爆发", st.hasteRemain)
    end
    if st.mode == "eager" then return "状态: 就绪即用" end
    if st.lastHold then return "状态: " .. tostring(st.lastReason) end
    local marks = {}
    for _, c in ipairs(st.conditions) do
        marks[#marks + 1] = c.label .. (c.ok and "=是" or "=否")
    end
    return "状态: 允许爆发 · " .. table.concat(marks, " ")
end

--==================== 事件跟踪 ====================

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
ev:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_REGEN_DISABLED" then
        state.combatStart = GetTime()
        state.timers = {}
        state.lastRaidBurst = nil
        state.forceUntil = 0
        state.graceUntil = 0
        state.holdStart = nil
        state.lastHold = false
        state.lastReason = ""
        state.lastBurstCast = nil
        refreshBoss()
    elseif event == "PLAYER_REGEN_ENABLED" then
        M.ResetCombat()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        --[2026-11-04 熊猫人适配: 5.5.4 事件参数为 (unit, castGUID, spellID, castBarID),
        -- 原 3.3.5 口径 (unit, spellName, rank, lineID, spellID) 在熊猫人会取到 GUID/施法条ID.
        -- 统一走 Expansion.ParseSpellcastArgs 解析, 名称用 GetSpellInfo 从 spellID 反查]
        local unit, a2, a3, a4, a5 = ...
        local spellID
        if Expansion and Expansion.ParseSpellcastArgs then
            spellID = Expansion.ParseSpellcastArgs(a2, a3, a4, a5)
        end
        if type(spellID) ~= "number" then
            if type(a2) == "number" then spellID = a2
            elseif type(a5) == "number" then spellID = a5
            elseif type(a4) == "number" then spellID = a4 end
        end
        if type(spellID) ~= "number" then return end
        local spellName = GetSpellInfo and GetSpellInfo(spellID) or nil
        if type(spellName) ~= "string" and type(a2) == "string" and not a2:find("Cast-", 1, true) then
            spellName = a2
        end
        --[2026-11-03 错峰: 记录玩家刚放的爆发技能, 后续 gap 秒内暂缓其他爆发]
        if unit == "player" and type(spellName) == "string" and state.combatStart then
            local cache = refreshLabelCache(HuaGuDuo.APL)
            if cache.set[spellName] then state.lastBurstCast = GetTime() end
        end
        if RAID_CAST_IDS[spellID] then
            state.lastRaidBurst = GetTime()
        end
        if unit == "target" or unit == "boss1" or unit == "boss2" or unit == "boss3" or unit == "boss4" or unit == "focus" then
            onBossCast(spellID)
        end
    end
end)

return M
