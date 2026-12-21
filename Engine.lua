--[[
  花咕朵 引擎核心 (HuaGuDuo Engine)
  ============================================================
  多版本自适应 (MoP 5.5.4 / TBC 2.5.6 / 经典60 1.15.9 共用本文件; WLK时光服3.8.0 走原逻辑)
  内部用 WOW_PROJECT_ID 运行时分支; 项目常量在下方自定义, 不依赖客户端常量是否定义。
  版本分支点: 见各 "[多版本]" 注释 (GCD急速 / 种族爆发ID表 / 爆发药水ID表 / 圣印优先级 / GetHaste存在性 /
             IsEncounterInProgress存在性 / C_Item.GetItemSpell兜底 / hasDispellableDebuff UnitAura兜底)。
  花咕朵引擎独立实现 (旧式全局API), 测距/GUID 均已内置, 不依赖外部 WA 插件
  ============================================================
]]

-- 跨文件共享表: 必须先写全局, 再取局部 (否则各文件持有独立表)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.Engine then return HuaGuDuo.Engine end

-- ===== 多版本项目常量 (自定, 不依赖客户端 WOW_PROJECT_* 常量是否定义) =====
local PROJECT_ERA    = 2    -- 经典60 (1.15.9)      WOW_PROJECT_CLASSIC=2 (Blizzard_ProjectConstants\ProjectConstants.lua 实证)
local PROJECT_TBC   = 5    -- TBC (2.5.6)
local PROJECT_WRATH = 11   -- WLK时光服 (3.8.0, 非标准值, 走原逻辑)
local PROJECT_MOP   = 115  -- 熊猫人 (5.5.4)
local PROJECT_ID = (type(WOW_PROJECT_ID) == "number") and WOW_PROJECT_ID or 0
local function IsEra()   return PROJECT_ID == PROJECT_ERA end
local function IsTBC()   return PROJECT_ID == PROJECT_TBC end
local function IsWrath() return PROJECT_ID == PROJECT_WRATH end
-- local function IsMop() return PROJECT_ID == PROJECT_MOP end  -- 预留

local Engine = {}

-- 全局受保护 API 白名单引用 (怀旧服旧式)
local UnitBuff = UnitBuff
local UnitDebuff = UnitDebuff
local GetSpellCooldown = GetSpellCooldown
local GetItemCooldown = GetItemCooldown
local GetTime = GetTime
local GetSpellInfo = GetSpellInfo
local UnitExists = UnitExists
local UnitHealth = UnitHealth
local UnitHealthMax = UnitHealthMax

-- 通用 GCD 技能 ID (怀旧服: 61304 是通用1.5s GCD占位)
local GCD_SPELL = 61304

-- ===== 状态缓存层(同帧去重 + 事件作废 + 懒刷新) =====
--  状态缓存机制本质: 事件驱动更新状态缓存 + 帧驱动决策读缓存
--  最优实现(不照抄WA全量轮询): 懒采样(用才查客户端) + 同帧去重(同一决策内同状态只查一次)
--    + 事件作废缓存(状态变化立即失效, 下帧决策自动重读最新, 不滞后) + 帧驱动决策(稳不震荡)
--  收益: 减重复API调用(性能) + 状态变化<=1帧反映(运行, 解决轨道炮不放/推荐滞后)
local StateCache = { cd = {}, buff = {}, item = {} }
local cacheEpoch = 0
--- 决策/帧开始: 递增epoch(同帧内缓存有效, 跨帧自动过期)
function Engine.beginFrame()
    cacheEpoch = cacheEpoch + 1
    if cacheEpoch > 99999999 then cacheEpoch = 1 end
end
--- 事件作废缓存: 状态变化立即失效, 下帧读到自动重查最新
---  kind: "cd"(spellID) / "item"(itemID) / "buff"(unit可选, 空=全部) / "power"(占位)
function Engine.invalidate(kind, key)
    if kind == "cd" then
        if key then StateCache.cd[key] = nil else StateCache.cd = {} end
    elseif kind == "item" then
        if key then StateCache.item[key] = nil else StateCache.item = {} end
    elseif kind == "buff" then
        if key then
            local prefix = key .. ":"
            for k in pairs(StateCache.buff) do
                if k:sub(1, #prefix) == prefix then StateCache.buff[k] = nil end
            end
        else
            StateCache.buff = {}
        end
    elseif kind == "power" then
        -- 能量不缓存(APL直接UnitPower, 决策一次读一次, 无需去重)
    end
end

--- 技能剩余冷却秒 (旧式 GetSpellCooldown: start, duration, enable)
function Engine.getSpellCD(spellID)
    if not spellID or spellID <= 0 then return 0 end
    -- 同帧去重: 同一决策内重复读同技能CD只查一次客户端(减高频API调用)
    local cc = StateCache.cd[spellID]
    if cc and cc.e == cacheEpoch then return cc.v end
    -- 多路读取CD: 新API C_Spell > 旧GetSpellCooldown(ID) > 技能名(GetSpellCooldown接受spellID/name)
    -- 时光服魔改技能(如月神轨道炮1309397)旧GetSpellCooldown(ID)可能读不到, C_Spell或技能名可读到(CD数据在客户端)
    local start, duration
    if C_Spell and C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, spellID)
        if ok and info and info.duration and info.duration > 0 then
            start, duration = info.startTime, info.duration
        end
    end
    if not start then
        start, duration = GetSpellCooldown(spellID)
    end
    if not start then
        local nm = GetSpellInfo(spellID)
        if nm then start, duration = GetSpellCooldown(nm) end
    end
    if not start or not duration or duration <= 0 then return 0 end
    local remain = duration - (GetTime() - start)
    if remain < 0 then remain = 0 end
    StateCache.cd[spellID] = { v = remain, e = cacheEpoch }
    return remain
end

--- GCD 剩余时间: 时光服GCD分职业(实测+社区核实):
--  读条法系(法师/术士/鸟德/暗牧/元素萨/射击/生存猎): GCD受急速, 1.5/(1+急速), 下限1s(39%急速到1s, 嗜血1s)
--  能量职业(盗贼/猫德): GCD固定1s
--  其他物理职业(战士/骑士/猎人/增强萨等): GCD固定1.5s
--  故不用固定GCD_BASE: 决策时(非受限)按专精+急速预计算存Executor.curGCDBase, 受限侧只读字段防taint
Engine.GCD_BASE = 1.5   -- 默认/物理职业基础(保守防重复)
local CASTER_SPECS = { ["MAGE:FROST"]=1,["MAGE:FIRE"]=1,["MAGE:ARCANE"]=1,
    ["WARLOCK:DESTRUCTION"]=1,["WARLOCK:AFFLICTION"]=1,["WARLOCK:DEMONOLOGY"]=1,
    ["PRIEST:SHADOW"]=1,["DRUID:BALANCE"]=1,["SHAMAN:ELEMENTAL"]=1,
    ["HUNTER:MARKSMANSHIP"]=1,["HUNTER:SURVIVAL"]=1 }
local ENERGY_SPECS = { ["ROGUE:COMBAT"]=1,["ROGUE:ASSASSINATION"]=1,["ROGUE:SUBTLETY"]=1,["DRUID:FERAL"]=1 }
--- 分职业GCD基础(秒): 决策时按当前APL专精计算; 读条法系受急速, 能量固定1s, 其他物理1.5s
-- [多版本] 经典60 无法术急速: 读条法系GCD固定1.5(射击/生存猎在60亦固定1.5, 此处与物理同值, 归类无影响);
--          TBC/MoP 读条法系受急速 (GetHaste 存在性判断兜底, 60 即使 GetHaste 缺失也走 IsEra() 分支不调用)
function Engine.getGCDBaseForSpec(specKey)
    specKey = specKey or ""
    if CASTER_SPECS[specKey] then
        if IsEra() then return 1.5 end   -- 经典60: 无法术急速, 读条法系GCD恒1.5
        local haste = (GetHaste and GetHaste()) or 0   -- 存在性判断: 经典服/TBC早期 GetHaste 可能缺失
        local g = 1.5 / (1 + haste / 100)
        return math.max(1.0, math.min(1.5, g))
    end
    if ENERGY_SPECS[specKey] then return 1.0 end
    return 1.5
end
--- 法术队列窗口(秒): 客户端SpellQueueWindow, GCD结束前该窗口内按键被客户端排队施放; 决策侧预计算存Executor.queueWindow(受限侧只读防taint)
function Engine.getSpellQueueWindow()
    if C_Spell and C_Spell.GetSpellQueueWindow then
        local ok, win = pcall(C_Spell.GetSpellQueueWindow)
        if ok and win and win > 0 then return win / 1000 end  -- 毫秒->秒
    end
    return (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
end
function Engine.getGCD()
    -- 自计时兜底: 最近施放后 curGCDBase 秒内视为GCD中; 无施放/脱战返0不拦截
    --  curGCDBase 由决策(非受限)按专精+急速预计算, 覆盖物理1.5s/能量1s/读条法系受急速
    if HuaGuDuo.Executor and HuaGuDuo.Executor.lastGCDStart then
        local base = (HuaGuDuo.Executor.curGCDBase and HuaGuDuo.Executor.curGCDBase > 0) and HuaGuDuo.Executor.curGCDBase or Engine.GCD_BASE
        local fallback = base - (GetTime() - HuaGuDuo.Executor.lastGCDStart)
        if fallback > 0 then return fallback end
    end
    return 0
end

-- 核心GCD锁(含反应+网络延迟余量): GCD未真正转好(含延迟)前, 决策/施放保持不变
--  用于 chanSend(施放锁) 与 updateRecommend(决策冻结); APL内cd()计算仍用getGCD()(不加余量)
Engine.GCD_LOCK_MARGIN = 0.1   -- GCD锁余量(反应+网络), 锁长=实时GCD+余量; 由0.2调回0.1(依赖客户端GCD排队, 减小对瞬发节奏的拖慢)
function Engine.getGCDLock()
    -- 只在GCD中(施放后)才加余量; 无GCD时返回0不拦截(否则0.4>0恒拦,无法施放)
    local g = Engine.getGCD()
    if g <= 0 then return 0 end
    return g + Engine.GCD_LOCK_MARGIN
end

-- 施法时间(秒, 随急速): GetSpellInfo第4参数castTime(毫秒) / (1 + GetHaste()/100)
--  时光服 GetHaste() 返回百分比(实测20.03=20.03%急速), 实际施法=基础/(1+急速/100)
-- [多版本] GetHaste 存在性判断兜底(经典60 无此API)
function Engine.getCastTime(id)
    local _,_,_,ct = GetSpellInfo(id)
    if not ct or ct <= 0 then return 0 end
    local haste = (GetHaste and GetHaste()) or 0
    return ct / 1000 / (1 + haste / 100)
end
-- CD锁时长已由 Executor 施放层精细处理(只对"读条>GCD"技能设施法锁+去重锁, 瞬发/短读条免除, 随急速实时);
--  原 Engine.getCDLock 无任何调用者, 属被取代的早期实现, 已移除(死代码清理)

-- 判断物品是否为主动释放(on-use): C_Item.GetItemSpell 有使用法术才是; 被动饰品无使用法术(防把被动饰品也拼进/use导致卡死)
-- [多版本] C_Item 经典服可能无 -> 回退全局 GetItemSpell(Deprecated_ItemScript.lua:18 实证其为 C_Item.GetItemSpell 的全局别名); 两者皆无则返回false
local function hasOnUseSpell(itemID)
    if not itemID then return false end
    local getSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    if not getSpell then return false end   -- 双API皆缺(极端老客户端)兜底, 防 pcall(nil)
    local ok, name = pcall(getSpell, itemID)
    return ok and name ~= nil and strlen(name) > 0
end
--- 物品剩余冷却秒 (旧式 GetItemCooldown)
function Engine.getItemCD(itemID)
    if not itemID then return 0 end
    -- 槽位双用: 参数若是有效装备槽(10手套/13,14饰品), 取该槽物品; 被动装备(无使用法术)返回大CD(不触发爆发, 防恒0卡死); 物品ID走真实CD
    local cc = StateCache.item[itemID]
    if cc and cc.e == cacheEpoch then return cc.v end
    local slotItemID = GetInventoryItemID("player", itemID)
    if slotItemID then
        if not hasOnUseSpell(slotItemID) then return 86400 end
        itemID = slotItemID
    end
    -- 时光服用 C_Container.GetItemCooldown; 旧式 GetItemCooldown 已废弃可能为 nil
    local fn = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    if not fn then return 0 end
    local ok, start, duration, enable = pcall(fn, itemID)
    if not ok or not start or not duration or duration <= 0 or (enable ~= nil and enable == 0) then
        return 0
    end
    local remain = duration - (GetTime() - start)
    if remain < 0 then remain = 0 end
    StateCache.item[itemID] = { v = remain, e = cacheEpoch }
    return remain
end

-- ===== 装备/角色属性动态检测: 统一封装 + 同帧缓存(复用 cacheEpoch) =====
--  各APL不再直接调 GetInventoryItemID/IsSpellKnown(重复代码+高频API), 统一走这里;
--  PLAYER_EQUIPMENT_CHANGED 立即清装备缓存 -> 战斗内换饰品/武器即时生效, 无需等重载/下帧
local equipWatchFrame = nil
local EQUIP_SLOTS = { 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19 } -- HEAD..TABARD

--- 读取装备槽物品ID(带同帧缓存; slot 可传 INVSLOT_* 常量或数字)
function Engine.getInventoryItemID(slot)
    if not slot or slot <= 0 then return nil end
    local cc = StateCache.equip and StateCache.equip[slot]
    if cc and cc.e == cacheEpoch then return cc.v end
    local id = GetInventoryItemID("player", slot)
    if not StateCache.equip then StateCache.equip = {} end
    StateCache.equip[slot] = { v = id, e = cacheEpoch }
    return id
end

--- 是否装备了指定物品(任一装备槽; 同帧缓存命中不再遍历) -> 橙弓/饰品/套装检测统一入口
function Engine.hasItemEquipped(itemID)
    if not itemID or itemID <= 0 then return false end
    local cc = StateCache.equipHit and StateCache.equipHit[itemID]
    if cc and cc.e == cacheEpoch then return cc.v end
    local found = false
    for _, slot in ipairs(EQUIP_SLOTS) do
        if GetInventoryItemID("player", slot) == itemID then found = true break end
    end
    if not StateCache.equipHit then StateCache.equipHit = {} end
    StateCache.equipHit[itemID] = { v = found, e = cacheEpoch }
    return found
end

--- 技能是否已学(IsSpellKnown 封装 + 同帧缓存; 时光服魔改技能可能读不到, 调用方可配合GetSpellInfo兜底)
function Engine.isSpellKnown(spellID)
    if not spellID or spellID <= 0 then return false end
    local cc = StateCache.known and StateCache.known[spellID]
    if cc and cc.e == cacheEpoch then return cc.v end
    local ok, knownRaw = pcall(IsSpellKnown, spellID)
    -- Titan 源码实证: IsSpellKnown -> C_SpellBook.IsSpellInSpellBook 返回 boolean;
    -- 兼容时光服魔改返回 1/0/nil 的旧式语义, 双形式都认
    local known = ok and (knownRaw == true or knownRaw == 1)
    if not StateCache.known then StateCache.known = {} end
    StateCache.known[spellID] = { v = known, e = cacheEpoch }
    return known
end

-- 换装事件: 立即清装备缓存, 战斗内实时反映新装备
local function ensureEquipWatch()
    if equipWatchFrame then return end
    equipWatchFrame = CreateFrame("Frame")
    equipWatchFrame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    equipWatchFrame:SetScript("OnEvent", function()
        if StateCache.equip then StateCache.equip = {} end
        if StateCache.equipHit then StateCache.equipHit = {} end
    end)
end
function Engine.enableEquipWatch()
    ensureEquipWatch()
end

--- 检测 unit 是否带可驱散 debuff(自动驱散用)
--  types: 表 {"Magic","Curse","Poison","Disease"}; UnitAura 第5返回值为 dispelType
--  只遍历有限层数(40), 避免高频开销; 供治疗APL自动驱散复用
-- [多版本] UnitAura 在 60/TBC 为废弃回退(仅 loadDeprecationFallbacks CVar 开启时存在); 缺失则直接返回false
function Engine.hasDispellableDebuff(unit, types)
    if not unit or not types or #types == 0 then return false end
    if not UnitAura then return false end
    for i = 1, 40 do
        local dType = select(5, UnitAura(unit, i, "HARMFUL"))
        if not dType then break end
        for _, t in ipairs(types) do
            if dType == t then return true end
        end
    end
    return false
end

--- 遍历查找 BUFF/DEBUFF, 返回 (剩余秒, 层数)
-- filter: "HELPFUL"/"HARMFUL" (可含 |PLAYER, 怀旧UnitBuff不接受|后缀, 剥离)
local function normalizeFilter(filter)
    if not filter then return "HELPFUL" end
    -- 剥离 |PLAYER / |RAID 等后缀
    local base = filter:match("^%s*([A-Za-z]+)")
    if base == "HARMFUL" then return "HARMFUL" end
    return "HELPFUL"
end

-- 名称规范化: 去空格/标点/控制符, 忽略大小写 (高ID BUFF名称本地化差异兜底)
local function normName(n)
    if not n then return "" end
    return (n:gsub("[%s%p%c]", "")):lower()
end

local function findAura(unit, auraID, filter, isDebuff)
    if not UnitExists(unit) or not auraID then return nil end
    local scan = isDebuff and UnitDebuff or UnitBuff
    local baseFilter = normalizeFilter(filter)
    -- 来源限定(R1修复): 过滤器含 PLAYER 时, 只认"玩家本人/宠物/载具"施放的光环(客户端 AuraUtil.lua:274 语义)
    --  修复前 normalizeFilter 剥离 |PLAYER 且 findAura 不校验来源 -> 他人同名 DoT/debuff 被当自己的
    local wantPlayer = filter and (filter:find("PLAYER", 1, true) ~= nil)
    -- 名称兜底: 怀旧服/时光服 UnitBuff 的 spellID 返回值对高ID BUFF(如时光服新增1299090等)不可靠,
    --   用 GetSpellInfo 名称 + 规范化匹配 (去空格/大小写), 确保正义/虔诚/重担等高ID buff能读到
    local targetName = GetSpellInfo(auraID)
    local targetNorm = normName(targetName)
    -- C_UnitAuras 完整扫描(含被动/隐藏BUFF): 时光服/60/TBC/MoP 均原生存在(Deprecated_1_15_8/2_5_5.lua 回退直接调它); 无/失败则回退 UnitBuff
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        -- C 层原生支持 AuraFilters 复合串(含 |PLAYER): 完整透传, 由 C 层做来源过滤
        --  (客户端 GetAuraDataByIndex filter 参数类型 = AuraFilters, UnitAuraDocumentation.lua:198)
        local cf = filter or (isDebuff and "HARMFUL" or "HELPFUL")
        local idx = 1
        while true do
            local ok, info = pcall(C_UnitAuras.GetAuraDataByIndex, unit, idx, cf)
            if not ok or not info then break end
            local sid = info.spellId or 0
            local nm = normName(info.name)
            if (sid and sid == auraID) or (targetNorm ~= "" and nm == targetNorm) then
                -- 来源校验(防御): 要求PLAYER且C层给了sourceUnit时, 必须为玩家本人; sourceUnit缺失则放行(C层已按filter过滤)
                local srcOK = (not wantPlayer) or (not info.sourceUnit) or UnitIsUnit("player", info.sourceUnit)
                if srcOK then
                -- 时光服层数真实语义(用户实测): 只在 applications 字段, count/stackCount恒nil
                --  count若返回0(truthy)会覆盖app导致层数错(曾致正义/能量层数读错), 故强制优先applications
                local cnt = tonumber(info.applications)
                if not cnt or cnt <= 0 then
                    cnt = tonumber(info.count) or tonumber(info.stackCount) or 1
                end
                if cnt <= 0 then cnt = 1 end  -- 存在即视为1层
                local dur = tonumber(info.duration) or 0
                local exp = tonumber(info.expirationTime) or 0
                if dur == 0 or exp <= 0 then return 999, cnt end
                local remain = exp - GetTime()
                return remain > 0 and remain or 0, cnt
                end  -- srcOK(来源校验通过)
            end
            idx = idx + 1
            if idx > 200 then break end
        end
    end
    local index = 1
    while true do
        local name, _, _, count, _, duration, expirationTime, source, _, _, spellID = scan(unit, index)
        if not name then break end
        local hit = (spellID and spellID == auraID)
            or (targetNorm ~= "" and normName(name) == targetNorm)
        if hit then
            -- 来源校验(回退分支): 要求PLAYER时 source(第7返回值=施放者) 必须为玩家; 缺失则放行(旧接口不保证提供)
            local srcOK = (not wantPlayer) or (not source) or UnitIsUnit("player", source)
            if srcOK then
            local cnt = tonumber(count) or 1  -- 层数可能返回字符串, 归一为数字
            if cnt <= 0 then cnt = 1 end  -- 存在即视为1层(无叠层BUFF count返回0/空)
            if not duration or duration == 0 then
                return 999, cnt  -- 常驻BUFF
            end
            local exp = tonumber(expirationTime)
            if exp and exp > 1 then
                local remain = exp - GetTime()
                return remain > 0 and remain or 0, cnt
            end
            return 999, cnt  -- BUFF存在但到期时间不可靠/常驻: 视为常驻, 圣印在不补
            end  -- srcOK(来源校验通过)
        end
        index = index + 1
        if index > 200 then break end  -- 保护
    end
    return nil
end

function Engine.getBuff(unit, auraID, filter)
    -- key 用完整 filter(含 |PLAYER): 防止 "HARMFUL" 与 "HARMFUL|PLAYER" 共用缓存互相击穿(R1)
    local key = unit .. ":" .. auraID .. ":" .. (filter or "HELPFUL")
    local c = StateCache.buff[key]
    if c and c.e == cacheEpoch then return c.v, c.n end
    local r, n = findAura(unit, auraID, filter or "HELPFUL", false)
    StateCache.buff[key] = { v = r, n = n, e = cacheEpoch }
    return r, n
end

function Engine.getDebuff(unit, auraID, filter)
    local key = unit .. ":" .. auraID .. ":" .. (filter or "HARMFUL")
    local c = StateCache.buff[key]
    if c and c.e == cacheEpoch then return c.v, c.n end
    local r, n = findAura(unit, auraID, filter or "HARMFUL", true)
    StateCache.buff[key] = { v = r, n = n, e = cacheEpoch }
    return r, n
end

--- 技能可用性检查 (兜底用): 未学/CD/无物品 视为不可用; 占位宏(爆发)放行
function Engine.canUse(id, APL)
    if not id or id == 0 then return false end
    if id == 6603 then return true end
    if id < 0 then
        -- 负数 item 槽位: 查 ActionList 结构; item=装备槽检查有无物品; macro 需有实质内容(防推荐空爆发/空炸弹宏)
        if APL and APL.ActionList then
            for i, row in ipairs(APL.ActionList) do
                if tonumber(row[1]) == id then
                    if row[2] == "item" then
                        local slot = tonumber(row[3]) or 0
                        return GetInventoryItemID("player", slot) ~= nil
                    end
                    if row[2] == "macro" then
                        local name = row[3]
                        if type(name) ~= "string" or name == "" then return false end
                        return true
                    end
                    return true
                end
            end
        end
        return true
    end
    if id >= 8000000 then
        -- 占位爆发宏(9/8开头,GetSpellInfo nil): 动态爆发段非空才可推荐, 空则不可(防推荐空爆发)
        -- 128万-132万真实技能(<8000000)走下方正常检查
        if APL and APL.ActionList then
            for i, row in ipairs(APL.ActionList) do
                if tonumber(row[1]) == id then
                    local name = row[3]
                    if type(name) == "string" and name ~= "" then return true end
                    return false
                end
            end
        end
        return true
    end
    if APL and APL.ActionList then
        for i, row in ipairs(APL.ActionList) do
            if tonumber(row[1]) == id and row[2] == "macro" then
                local name = row[3]
                if type(name) ~= "string" or name == "" then return false end
                -- 物品宏(/use 法力青玉等): 不查IsSpellKnown(物品非技能); 技能宏(/cast)仍查已学
                if name:find("/cast", 1, true) and not name:find("[target=focus]", 1, true) and not IsSpellKnown(id) then
                    -- IsSpellKnown读不到(时光服魔改技能如月神轨道炮1309397), 但GetSpellInfo有真名 => 真实已用技能, 放行(宏用技能名, 客户端按名判定)
                    -- 真正不存在/占位的假技能(GetSpellInfo nil)仍拦截
                    if GetSpellInfo(id) then return true end
                    return false
                end
                return true
            end
        end
    end
    if not IsSpellKnown(id) then return false end
    local gcd = Engine.getGCD()
    -- CD检查已移除: 决策树已用cd()精确判断施放时机(引擎决策逻辑); canUse兜底只拦未学/无物品/空宏/灰技能,
    -- 不拦CD中预读(否则鸟德轨道炮月蚀内CD剩15s预读/读条职业预读被canUse判false→pickFallback换成别的技能→推荐A却施放B)
    -- 技能发光可用(前置BUFF/资源/姿态/月蚀等): 引擎自实现直接用IsUsableSpell查询, 更简单准
    -- GCD转圈时不降级(保护预读条)
    if gcd <= 0 then
        local ok2, usable = pcall(IsUsableSpell, id)
        if ok2 and not usable then return false end
    end
    return true
end

--- 兜底技能: 推荐不可用(canUse=false)时选 ActionList 第一个可用技能; 无则 6603; 再无则第一个。
---  (魔改技能CD由各自APL内单独门控处理, 不走引擎通用层)
function Engine.pickFallback(APL)
    if not APL or not APL.ActionList then return nil end
    for i, row in ipairs(APL.ActionList) do
        local id = tonumber(row[1]) or 0
        if id > 0 and id < 8000000 and Engine.canUse(id, APL) then return id end
    end
    for i, row in ipairs(APL.ActionList) do
        if tonumber(row[1]) == 6603 then return 6603 end
    end
    local first = APL.ActionList[1]
    if first then return tonumber(first[1]) or nil end
    return nil
end

--- 技能是否发光可用(IsUsableSpell): 前置BUFF/资源/姿态不足时技能灰
--- 引擎直接以 IsUsableSpell 查询更简单准; 平砍/负数item/占位宏放行
function Engine.isUsable(id)
    if not id or id == 0 then return true end
    if id == 6603 or id < 0 or id >= 8000000 then return true end
    local ok, usable = pcall(IsUsableSpell, id)
    return ok and usable or false
end

--- 圣印检测: 名称匹配 (UnitBuff spellID 提取可能不可靠, 圣印BUFF名含"圣印"/"Seal")
function Engine.hasSeal(unit)
    if not UnitExists(unit) then return false end
    for i=1, 200 do
        local name = UnitBuff(unit, i)
        if not name then break end
        if name:find("Seal") or name:find("圣印") then return true end
    end
    return false
end

--- 选择玩家已学的圣印 (低等级可能未学复仇/腐蚀圣印)
-- [多版本] 按版本给圣印优先级表 (IsSpellKnown 门控, 取第一个已学; 全未学兜底最后一项):
--   经典60: 命令20375 > 正义20164 (无鲜血/复仇; 殉忙Seal of Martyrdom 经典60无, 不列入)
--   TBC:    鲜血31892 > 复仇31801 > 命令20375 > 正义20164
--   MoP:    真理42463 > 正义20154 (PALADIN.md:40 真理圣印=42463, :50 正义圣印=20154; 惩戒单体真理/AOE正义; 洞察为防护/神圣圣印, 不入DPS优先级)
--   WLK:    复仇31801 > 腐蚀348704 > 命令20375 > 正义20164 (原逻辑)
local SEAL_PRIORITY_BY_PROJECT = {
    [PROJECT_ERA]    = { 20375, 20164 },
    [PROJECT_TBC]    = { 31892, 31801, 20375, 20164 },
    [PROJECT_MOP]    = { 42463, 20154 },  -- 真理圣印(PALADIN.md:40)/正义圣印(PALADIN.md:50); 研究数据已覆盖
    [PROJECT_WRATH]  = { 31801, 348704, 20375, 20164 },
}
function Engine.pickSeal()
    local order = SEAL_PRIORITY_BY_PROJECT[PROJECT_ID] or SEAL_PRIORITY_BY_PROJECT[PROJECT_WRATH]
    for _, id in ipairs(order) do
        if IsSpellKnown(id) then return id end
    end
    return order[#order]
end

--- 目标死亡剩余时间 (估算, 支持百分比参数)
-- VF_getTargetDeadTime(HPpercent) 语义: 目标预计死亡需时 (秒)
-- 参数 HPpercent(可选): 指定目标血量百分比(0-100)查表; 缺省用 target 当前血量
-- R4修复: 原静态粗表(95/70/40/20四档)+VFCompat丢弃参数 -> 斩杀/爆发窗口偏粗;
--  现细化分档, 并按传入百分比(如 SubRogue VF_getTargetDeadTime(35) 目标血量35%时)精确取值
function Engine.getTargetDeadTime(HPpercent)
    local pct = HPpercent
    if not pct then
        if not UnitExists("target") then return 999 end
        local hp = UnitHealth("target")
        local max = UnitHealthMax("target")
        if not max or max <= 0 then return 0 end
        pct = hp / max * 100
    end
    if pct >= 95 then return 999
    elseif pct >= 80 then return 60
    elseif pct >= 60 then return 30
    elseif pct >= 50 then return 20
    elseif pct >= 40 then return 12
    elseif pct >= 35 then return 8
    elseif pct >= 30 then return 6
    elseif pct >= 25 then return 5
    elseif pct >= 20 then return 4
    elseif pct >= 15 then return 3
    elseif pct >= 10 then return 2
    else return 1 end
end

--- 距离检测 (最大探测距离近似档位)
-- 旧测距接口返回 (minRange, maxRange); 时光服无精确码数API
-- 用 CheckInteractDistance 档位近似: 1=5码 2=10码 3=15码 4=25码 5=30码
-- 返回最大探测距离(近似), 不在任何档位返回 999
function Engine.getRange(unit)
    unit = unit or "target"
    if not UnitExists(unit) then return 999 end
    if CheckInteractDistance then
        if CheckInteractDistance(unit, 1) then return 5 end
        if CheckInteractDistance(unit, 2) then return 10 end
        if CheckInteractDistance(unit, 3) then return 15 end
        if CheckInteractDistance(unit, 4) then return 25 end
        if CheckInteractDistance(unit, 5) then return 30 end
    end
    return 999
end

--- 附近可攻击目标数量 (8码近似: nameplate 档位1=5码 + 档位2=10码)
-- 近战探测: 用 CheckInteractDistance 档位1(5码)+档位2(10码) 判定8码范围
function Engine.getAOECount()
    local count = 0
    local counted = {}
    for i = 1, 40 do
        local unitid = "nameplate" .. i
        if UnitExists(unitid) and UnitCanAttack("player", unitid) and not UnitIsDead(unitid) then
            local guid = UnitGUID(unitid)
            if guid and not counted[guid] then
                local inRange = false
                if CheckInteractDistance then
                    inRange = CheckInteractDistance(unitid, 1) or CheckInteractDistance(unitid, 2)
                end
                if inRange then
                    counted[guid] = true
                    count = count + 1
                end
            end
        end
    end
    return count
end

-- ===== 种族爆发 / 爆发药水 (按版本ID表; IsSpellKnown/GetItemCount 门控, 未学/无物品自动跳过) =====
-- 写死全种族种族特长进爆发宏时, 玩家未学的技能在宏里无效/报错; 引擎动态过滤更准
-- [多版本] 各族种族特长ID按版本:
--   狂暴(巨魔)=26297 / 血性狂怒(兽人)=20572 / 石像形态(矮人)=20594 / 战争践踏(牛头人)=20554 / 奥术洪流(血精灵)=28730
--   60 无血精灵/德莱尼(两族TBC加入), 故ERA表不含奥术洪流; TBC/MoP 加入; WLK 保留原表(含人类狮心20599等)
--   MoP 沿用TBC各族(无新增DPS种族); ID 已由 research\mop 核实:
--     狂暴26297(巨魔) / 血性狂怒20572(兽人AP) / 血性狂怒33697(兽人萨满AP+法伤) /
--     奥术洪流28730(回蓝) / 25046(回集中/能量) / 80483(MoP通用) / 石像形态20594(矮人) / 战争践踏20554(牛头) / 火箭弹幕69041(地精)
local RACIAL_BURST_BY_PROJECT = {
    [PROJECT_ERA]    = { 26297, 20572, 20594, 20554 },
    [PROJECT_TBC]    = { 26297, 20572, 20594, 20554, 28730 },
    [PROJECT_MOP]    = { 26297, 20572, 33697, 28730, 25046, 80483, 20594, 20554, 69041 },  -- research\mop\{PALADIN,WARRIOR,HUNTER,SHAMAN,DRUID}.md 种族爆发节
    [PROJECT_WRATH]  = { 20599, 20594, 26297, 20572, 20554, 33697, 33702, 28730 },  -- 狮心(人)/石像形态(矮)/狂暴(兽)/血性狂怒(兽近战)/狂暴(巨魔)/血性狂怒(兽萨满)/血性狂怒(兽法系33702)/奥术洪流(血精)
}
local RACIAL_BURST_IDS = RACIAL_BURST_BY_PROJECT[PROJECT_ID] or RACIAL_BURST_BY_PROJECT[PROJECT_WRATH]
-- 种族爆发行拼 "/cast <名字>(种族特长)": 客户端种族技能名本身不带此后缀(GetSpellInfo 只返 "狂暴"), 故自行加标记;
-- 该标记供 Executor 注入爆发宏时剥离嵌入时的旧副本, 注入真实宏文本前再剥掉后缀还原为可施放名(见 Executor.lua)
function Engine.getRacialBurstPart()
    local parts = {}
    for _, id in ipairs(RACIAL_BURST_IDS) do
        if IsSpellKnown(id) then
            local name = GetSpellInfo(id)
            if name then table.insert(parts, "/cast " .. name .. "(种族特长)") end
        end
    end
    if #parts == 0 then return "" end
    return table.concat(parts, "\\n") .. "\\n"
end

-- offGCD(不占公共CD)技能: 打断类 + 种族爆发; 释放层对这些免除GCD锁
--  (Hekili机制: 打断类忽略GCD即时响应, 其他offGCD按max(CD,GCD)判断可用; 战斗中GCD期间也能放爆发/打断)
local OFFGCD_IDS = {}
for _, rid in ipairs(RACIAL_BURST_IDS) do OFFGCD_IDS[rid] = true end
for _, iid in ipairs({ 2139, 57994, 47528, 1766, 6552, 19647, 15487 }) do  -- 法术反制/风剪/心智冰冻/脚踢/拳击/法术封锁/沉默
    OFFGCD_IDS[iid] = true
end
function Engine.isOffGCD(id)
    return OFFGCD_IDS[id] == true
end
-- 技能就绪所需时间(Hekili timeToReady简化): 综合CD剩余(+GCD), 决策/CooldownClash用
function Engine.getReadyIn(id)
    if not id or id <= 0 then return 0 end
    local start, duration = GetSpellCooldown(id)
    if duration and duration > 0 then
        local rem = start + duration - GetTime()
        if rem > 0 then return rem end
    end
    return 0
end

-- 动态爆发辅助段: 种族爆发 + 饰品槽(有物品才/use) + 爆发药水(拥有才/use) 按玩家实际动态生成
-- 写死 种族/饰品槽/药水名(统称占位) 易出错, 引擎按玩家游戏内实际拥有的生成, 未学/未装备/没有的一律不进宏
-- [多版本] 爆发药水ID按版本 (物品ID; GetItemCount 门控, 玩家只持有本职业属性对应的那瓶, 其余自动跳过):
--   经典60 无战斗DPS爆发药水 -> 空表; TBC 毁灭药水28447(加速药水40211为WLK新增,TBC无);
--   MoP: 碧玉蛇药水76093(智力系, MAGE.md:139/SHAMAN.md:100, buff法术105702) /
--        蘑菇之力药水76095(力量系, PALADIN.md:80/WARRIOR.md:138, buff法术105706) /
--        兔妖之咬76094(敏捷系, HUNTER.md:132, 物品ID按序列推断待核); WLK 加速药水40211
local BURST_POTION_BY_PROJECT = {
    [PROJECT_ERA]    = {},
    [PROJECT_TBC]    = { 28447 },
    [PROJECT_MOP]    = { 76093, 76095, 76094 },
    [PROJECT_WRATH]  = { 40211 },
}
local BURST_POTION_IDS = BURST_POTION_BY_PROJECT[PROJECT_ID] or BURST_POTION_BY_PROJECT[PROJECT_WRATH]
function Engine.getBurstDynamicPart()
    local db = HuaGuDuoDB
    local parts = {}
    -- 种族爆发(独立开关 autoRacial, 默认开)
    if not (db and db.autoRacial == false) then
        local racial = Engine.getRacialBurstPart()
        if racial ~= "" then parts[#parts + 1] = racial end
    end
    -- 饰品开关: 关则不拼 /use 饰品槽
    if not (db and db.autoTrinket == false) then
        for _, slot in ipairs({ 10, 13, 14 }) do
            local itemID = GetInventoryItemID("player", slot)
            if itemID and hasOnUseSpell(itemID) then parts[#parts + 1] = "/use " .. slot end
        end
    end
    -- 药水开关: 关则不拼 /use 爆发药水
    if not (db and db.autoPotion == false) then
        for _, pid in ipairs(BURST_POTION_IDS) do
            if GetItemCount(pid, true) > 0 then
                local pname = GetItemInfo(pid)
                if pname then parts[#parts + 1] = "/use " .. pname end
            end
        end
    end
    if #parts == 0 then return "" end
    return table.concat(parts, "\\n") .. "\\n"
end

--- 玩家实际拥有的爆发元素是否就绪(CD转好): 种族(已学) + 饰品(已装备) + 药水(拥有)
--- 没学种族/没装备饰品/没有药水一律不算, 防"CD=0"误触发空爆发(写死种族CD判断的坑)
--- raceIds 种族技能ID表; trinketSlots 饰品槽位表; potionIds 药水ID表
function Engine.hasBurstReady(raceIds, trinketSlots, potionIds)
    local db = HuaGuDuoDB
    -- 种族爆发(独立开关 autoRacial, 默认开)
    if raceIds and not (db and db.autoRacial == false) then
        for _, id in ipairs(raceIds) do
            if IsSpellKnown(id) then
                local ok, start, dur = pcall(GetSpellCooldown, id)
                if ok and not (start and dur and dur - (GetTime() - start) > 0) then return true end
            end
        end
    end
    if trinketSlots and not (db and db.autoTrinket == false) then
        for _, slot in ipairs(trinketSlots) do
            local itemID = GetInventoryItemID("player", slot)
            if itemID and hasOnUseSpell(itemID) then
                local fn = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
                local ok, start, dur = pcall(fn, itemID)
                if ok and not (start and dur and dur - (GetTime() - start) > 0) then return true end
            end
        end
    end
    if potionIds and not (db and db.autoPotion == false) then
        for _, pid in ipairs(potionIds) do
            if GetItemCount(pid, true) > 0 then
                local fn = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
                local ok, start, dur = pcall(fn, pid)
                if ok and not (start and dur and dur - (GetTime() - start) > 0) then return true end
            end
        end
    end
    return false
end

-- ===== [可选增强] 层数/资源/图腾查询封装 (供 MoP APL 写手; 底层API缺失时安全返回默认值) =====
-- 燃烧/古尔丹之手等充能层数: GetSpellCharges(spellID) -> charges, maxCharges
function Engine.getSpellCharges(id)
    if not id or not GetSpellCharges then return 0, 0 end
    local ok, charges, maxCharges = pcall(GetSpellCharges, id)
    if ok then return charges or 0, maxCharges or 0 end
    return 0, 0
end

-- 武僧真气 SPELL_POWER_CHI=12 (MoP新增); 盗贼/猫德能量 SPELL_POWER_ENERGY=3
local POWER_CHI = 12
local POWER_ENERGY = 3
function Engine.getChi()
    if not UnitPower then return 0 end
    local ok, v = pcall(UnitPower, "player", POWER_CHI)
    return (ok and type(v) == "number") and v or 0
end
function Engine.getEnergy()
    if not UnitPower then return 0 end
    local ok, v = pcall(UnitPower, "player", POWER_ENERGY)
    return (ok and type(v) == "number") and v or 0
end

-- 元素萨图腾探测: GetTotemInfo(slot 1-4) -> name, start, duration, icon
function Engine.getTotemInfo(slot)
    if not GetTotemInfo then return nil end
    local ok, name, start, duration, icon = pcall(GetTotemInfo, slot)
    if ok then return name, start, duration, icon end
    return nil
end

Engine.enabled = true
Engine.enableEquipWatch()  -- 注册 PLAYER_EQUIPMENT_CHANGED: 换装备立即清装备缓存, 战斗内实时反映(橙弓/饰品/套装动态)

-- ===== 治疗目标监视: 跳过已被其他治疗者施法的目标(防治疗重叠/溢出) =====
--  WoW 无直接API读其他治疗者正在治疗谁; 用 COMBAT_LOG SPELL_CAST_START 监听其他玩家对团队友方的治疗施法,
--  记录 {目标GUID -> 施法结束时刻}, 治疗APL遍历目标时跳过"正被其他治疗者读条/引导施法"的成员。
--  只认治疗法术集(跨专精主要治疗技能 + registerHealSpell 可扩展), 减少误判与CPU; Frame 惰性创建(仅在治疗APL登记时启用)。
-- [多版本] HEAL_SPELL_BASE 为 WLK 基准ID, 新由 registerHealSpell 按本版本治疗APL登记本版本法术(WLK ID 在旧版本仅多几个永不命中的键, 无害)
local healWatch = {}          -- destGUID -> 施法结束时刻(GetTime量纲)
local healSpells = {}         -- spellID -> true (跨专精治疗法术集)
local healWatchFrame = nil
local HEAL_WATCH_PAD = 0.4    -- 施法后缓冲(秒), 覆盖读条+部分引导/客户端延迟

-- 跨专精主要治疗法术(来自各治疗APL技能定义, 用于识别"其他治疗者正在治疗谁")
local HEAL_SPELL_BASE = {
    48441, 53251, 18562, 50464, 48443, 48378, 48451, -- 奶德: 回春/野性成长/迅捷/滋养/愈合/治疗之触/生命绽放
    48782, 48785, 53563, -- 奶骑: 圣光术/圣光闪现/圣光道标
    55459, 49284, 61301, 16188, -- 奶萨: 治疗链/大地之盾/激流/自然迅捷
    48066, 53007, 48071, 48113, 48071, 48174, 48078, 48069, 48073, 48072, 47788, -- 牧师: 盾/苦修/快速/愈合祷言/恢复/环/联结/祷言/强效/守护之魂
}
for _, id in ipairs(HEAL_SPELL_BASE) do healSpells[id] = true end

--- 登记治疗法术(供APL扩展: 其他治疗者施法命中该法术即视为"正在治疗目标")
function Engine.registerHealSpell(id)
    if id and id > 0 then healSpells[id] = true end
end

--- 目标是否正被其他治疗者施法(读条/引导中, 含缓冲窗口) -> 治疗APL跳过该目标
function Engine.isTargetBeingHealed(guid)
    if not guid then return false end
    local t = healWatch[guid]
    if t then
        if t > GetTime() then return true end
        healWatch[guid] = nil  -- 清理过期
    end
    return false
end

local function ensureHealWatch()
    if healWatchFrame then return end
    healWatchFrame = CreateFrame("Frame")
    healWatchFrame:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
    healWatchFrame:SetScript("OnEvent", function(_, _, _, subevent, _, sourceGUID,
            _, _, _, destGUID, _, destFlags, _, spellId, _, _, _, castTime)
        if subevent ~= "SPELL_CAST_START" then return end
        if not sourceGUID or sourceGUID == UnitGUID("player") then return end -- 跳过自己
        if not destGUID or not spellId or not healSpells[spellId] then return end
        -- 目标必须是团队/小队友方成员(治疗目标)
        if destFlags then
            local affil = bit.band(destFlags, COMBATLOG_OBJECT_AFFILIATION_MASK)
            if bit.band(affil, COMBATLOG_OBJECT_AFFILIATION_PARTY) == 0
            and bit.band(affil, COMBATLOG_OBJECT_AFFILIATION_RAID) == 0 then return end
        end
        local dur = (castTime and castTime > 0 and castTime / 1000) or 2.0
        healWatch[destGUID] = GetTime() + dur + HEAL_WATCH_PAD
    end)
end

-- 供各治疗APL在模块加载时调用(惰性启用监听)
local healWatchEnsured = false
function Engine.enableHealWatch()
    if not healWatchEnsured then
        healWatchEnsured = true
        ensureHealWatch()
    end
end

-- ===== 通用状态辅助 (供各APL复用, 替代各APL各自重复实现的 TargetHpPct/PlayerManaPct/inBossFight/打断检测) =====
-- 目标剩余血量百分比 (0-100, 保留1位小数; 目标不存在返100)
function Engine.targetHpPct(unit)
    unit = unit or "target"
    if not UnitExists(unit) then return 100 end
    local hp = UnitHealth(unit)
    local max = UnitHealthMax(unit)
    if not max or max <= 0 then return 0 end
    local pct = math.floor(hp / max * 100 * 10) / 10
    return math.max(0, math.min(100, pct))
end

-- 玩家剩余资源百分比 (powerType 默认0=法力; 盗贼/猫德等能量也走0)
function Engine.manaPct(powerType)
    powerType = powerType or 0
    local p = UnitPower("player", powerType)
    local m = UnitPowerMax("player", powerType)
    if not m or m <= 0 then return 100 end
    return (p / m) * 100
end

-- 是否处于BOSS战 (战斗中/休息 且 目标为BOSS等级-1)
-- [多版本] IsEncounterInProgress 存在性判断兜底(InstanceEncounterDocumentation.lua:11 实证为正式API; 经典服可能缺失)
function Engine.inBossFight()
    local boss = UnitExists("target") and UnitLevel("target") == -1
    local enc = (IsEncounterInProgress and IsEncounterInProgress()) or false
    return (enc or IsResting()) and boss
end

HuaGuDuo.Engine = Engine
return Engine
