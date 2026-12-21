

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.Engine then return HuaGuDuo.Engine end

--[2026-11-01 污点修复: 不再向 _G 注入 IsEncounterInProgress 兜底。
-- 原做法把插件函数挂到正式服同名 API 上, 任何调用该全局的其它插件其执行路径都会被判定为受污染,
-- 战斗中触发 ADDON_ACTION_BLOCKED: ... Frame:SetHeight.
-- 改为命名空间函数, 仅本插件与导入沙箱使用]
local rawInEncounter = IsEncounterInProgress

local Engine = {}
--[2026-11-02 熊猫人移植: 版本适配层(HGD_Expansion.lua, TOC 首位加载)]
local Expansion = HuaGuDuo.Expansion

local UnitBuff = UnitBuff
local UnitDebuff = UnitDebuff
local GetSpellCooldown = GetSpellCooldown
local GetItemCooldown = GetItemCooldown
local GetTime = GetTime
local GetSpellInfo = GetSpellInfo
local UnitExists = UnitExists
local UnitHealth = UnitHealth
local UnitHealthMax = UnitHealthMax

local GCD_SPELL = 61304

--[2026-10-08 v2.0 性能优化: 标量缓存替代table缓存, 减少GC压力]
local StateCache = { cdVal = {}, cdEpoch = {}, buffVal = {}, buffStack = {}, buffEpoch = {}, itemVal = {}, itemEpoch = {} }
local cacheEpoch = 0
--[2026-11-15 同步4.5: 缓存世代号对外只读, 供 Executor 的屏蔽CD缓存/AuraQuery 索引缓存判定是否过期]
function Engine.getCacheEpoch() return cacheEpoch end
--[2026-11-15 同步4.5: 光环世代号. 光环变化时自增, AuraQuery 的(单位,过滤)索引缓存据此立即失效]
local auraGen = 0
function Engine.getAuraGen() return auraGen end
local lastCacheCleanup = 0
local CACHE_CLEANUP_INTERVAL = 30  -- 每30秒清理一次旧缓存
local CACHE_MAX_SIZE = 500  -- 缓存超过500个key就清空重建

function Engine.beginFrame()
cacheEpoch = cacheEpoch + 1
--[2026-11-02 熊猫人移植: 每帧重置适配层光环缓存, 与 StateCache 同拍]
if Expansion and Expansion.ResetAuraCache then Expansion.ResetAuraCache() end
if cacheEpoch > 99999999 then cacheEpoch = 1 end

--[2026-10-08 v2.0 性能优化: 脱战时定期清理旧缓存, 防止内存膨胀, 战斗中不跑]
local now = GetTime()
if now - lastCacheCleanup > CACHE_CLEANUP_INTERVAL then
lastCacheCleanup = now
if not InCombatLockdown() then  -- 只在脱战时清理
-- 清理过期的CD缓存(超过10秒没被用到的)
for id, epoch in pairs(StateCache.cdEpoch) do
if epoch < cacheEpoch - 600 then  -- 超过600帧(10秒)没用到
StateCache.cdVal[id] = nil
StateCache.cdEpoch[id] = nil
end
end
-- 清理过期的buff缓存
for key, epoch in pairs(StateCache.buffEpoch) do
if epoch < cacheEpoch - 600 then
StateCache.buffVal[key] = nil
StateCache.buffStack[key] = nil
StateCache.buffEpoch[key] = nil
end
end
-- 清理过期的item缓存
for id, epoch in pairs(StateCache.itemEpoch) do
if epoch < cacheEpoch - 600 then
StateCache.itemVal[id] = nil
StateCache.itemEpoch[id] = nil
end
end
-- 如果清理后还有很多key, 直接全部清空重建
local buffCount = 0
for _ in pairs(StateCache.buffEpoch) do buffCount = buffCount + 1 end
if buffCount > CACHE_MAX_SIZE then
--[2026-11-15 同步4.5: 用 wipe 复用表, 避免清理期新建表造成GC抖动]
wipe(StateCache.buffVal)
wipe(StateCache.buffStack)
wipe(StateCache.buffEpoch)
end
end
end
end

function Engine.invalidate(kind, key)
if kind == "cd" then
if key then StateCache.cdVal[key] = nil; StateCache.cdEpoch[key] = nil
else wipe(StateCache.cdVal); wipe(StateCache.cdEpoch) end
elseif kind == "item" then
if key then StateCache.itemVal[key] = nil; StateCache.itemEpoch[key] = nil
else wipe(StateCache.itemVal); wipe(StateCache.itemEpoch) end
elseif kind == "buff" then
--[2026-11-15 同步4.5: 光环世代号自增, 使 AuraQuery 的(单位,过滤)光环索引缓存立即失效]
auraGen = auraGen + 1
if key then
local prefix = key .. ":"
for k in pairs(StateCache.buffVal) do
if k:sub(1, #prefix) == prefix then StateCache.buffVal[k] = nil; StateCache.buffStack[k] = nil; StateCache.buffEpoch[k] = nil end
end
else
--[2026-11-15 同步4.5: wipe 复用表, 避免每次光环事件新建3张表造成GC抖动]
wipe(StateCache.buffVal)
wipe(StateCache.buffStack)
wipe(StateCache.buffEpoch)
end
elseif kind == "power" then

end
end

--[2026-10-08 v2.0 Bug修复: CD检测逻辑完善]
--[2026-11-04 技能自动释放开关的引擎侧统一屏蔽: 被关闭技能在APL求值期伪装成"长CD不可用",
-- 让任意APL的 cd(X)<=win / IsCD(X) 判定自然失败并回落下一分支, 避免Executor事后换成
-- 无关技能(推荐定格在同一技能上, 连点全部fizzle, 表现为循环卡死)]
local function castOffMasked(id)
local m = HGD_castOffMask
if not m or not id then return false end
return m[id] == true
end
function Engine.getSpellCD(spellID)
if not spellID then return 0 end
--[2026-11-02 熊猫人移植: 兼容字符串技能名查询(部分APL用名字兜底, 避免ID漂移卡死)]
if type(spellID) ~= "number" then
if type(spellID) == "string" and spellID ~= "" and Expansion then
local s, d = Expansion.GetSpellCooldown(spellID)
if not d or d <= 1.5 then return 0 end
local rem = d - (GetTime() - (s or 0))
if rem < 0 then rem = 0 end
return rem
end
return 0
end
if spellID <= 0 then return 0 end
--[2026-10-21 别名表接入: 先解析到实际可学的ID再查CD/缓存——查错rank会得到0冷却的"假就绪",
-- 使低rank/泰坦重编号技能被当成永远可用]
if spellID ~= 6603 and spellID < 8000000 and Engine.resolveID then
spellID = Engine.resolveID(spellID) or spellID
end
if castOffMasked(spellID) then return 999 end

local ce = StateCache.cdEpoch[spellID]
if ce == cacheEpoch then return StateCache.cdVal[spellID] or 0 end

local startTimeCooldown, durationCooldown, enabled
if C_Spell and C_Spell.GetSpellCooldown then
local ok, info = pcall(C_Spell.GetSpellCooldown, spellID)
if ok and info then
startTimeCooldown = info.startTime
durationCooldown = info.duration
enabled = info.isEnabled
end
end

if not startTimeCooldown then
--[2026-10-20 L10修复: 旧API路径补捕获第3返回enabled——原丢弃后下方138行"not enabled"恒真,
-- 任何duration≤0.5s的CD(含正常进行中的短CD)都被清空恒报就绪(C_Spell缺失时的fallback路径)]
startTimeCooldown, durationCooldown, enabled = GetSpellCooldown(spellID)
end

if not startTimeCooldown then
local nm = GetSpellInfo(spellID)
if nm then startTimeCooldown, durationCooldown, enabled = GetSpellCooldown(nm) end
end

startTimeCooldown = startTimeCooldown or 0
durationCooldown = durationCooldown or 0

-- WORKAROUND: Sometimes the API returns very high bogus numbers causing client freezes
if (durationCooldown > 604800) then
durationCooldown = 0
startTimeCooldown = 0
end

if (startTimeCooldown > GetTime() + 2^31 / 1000) then
-- WoW wraps around negative values with 2^32/1000
startTimeCooldown = startTimeCooldown - 2^32 / 1000
end

-- Paused cooldowns: treat anything with less than 0.5 as not on cd
if not enabled and durationCooldown <= 0.5 then
startTimeCooldown, durationCooldown = 0, 0
end

if not durationCooldown or durationCooldown <= 0 then
StateCache.cdVal[spellID] = 0
StateCache.cdEpoch[spellID] = cacheEpoch
return 0
end

local remain = durationCooldown - (GetTime() - startTimeCooldown)
if remain < 0 then remain = 0 end
StateCache.cdVal[spellID] = remain
StateCache.cdEpoch[spellID] = cacheEpoch
return remain
end

Engine.GCD_BASE = 1.5
local CASTER_SPECS = { ["MAGE:FROST"]=1,["MAGE:FIRE"]=1,["MAGE:ARCANE"]=1,
["WARLOCK:DESTRUCTION"]=1,["WARLOCK:AFFLICTION"]=1,["WARLOCK:DEMONOLOGY"]=1,
["PRIEST:SHADOW"]=1,["DRUID:BALANCE"]=1,["SHAMAN:ELEMENTAL"]=1,
["HUNTER:MARKSMANSHIP"]=1,["HUNTER:SURVIVAL"]=1,["HUNTER:BEASTMASTERY"]=1,
--[熊猫人 5.5.4: 补武僧/守护专精]
["MONK:MISTWEAVER"]=1 }
local ENERGY_SPECS = { ["ROGUE:COMBAT"]=1,["ROGUE:ASSASSINATION"]=1,["ROGUE:SUBTLETY"]=1,["DRUID:FERAL"]=1,
--[熊猫人: 踏风/酒仙为能量/能量+真气; 守护德为怒气]
["MONK:WINDWALKER"]=1,["MONK:BREWMASTER"]=1,["DRUID:GUARDIAN"]=1 }

local HEALER_SPECS = { ["PALADIN:HOLY"]=1,["SHAMAN:RESTORATION"]=1,["DRUID:RESTORATION"]=1,
["PRIEST:DISCIPLINE"]=1,["PRIEST:HOLY"]=1,["MONK:MISTWEAVER"]=1 }

--[2026-11-15 同步4.5 性能: healWatch 的 CLEU 处理原本被各治疗APL在加载期无条件注册,
-- 所有专精都要跑一遍战斗日志解析. 现由 Executor.applyManagerEvents 按当前APL写入本标记,
-- 非治疗专精在 handler 首行早退(治疗专精行为不变)]
function Engine.isHealerSpec(specKey)
return HEALER_SPECS[specKey or ""] ~= nil
end
Engine.healWatchActive = false

function Engine.getHoldTimeForSpec(specKey, aplObj)

if aplObj and type(aplObj.holdTime) == "number" and aplObj.holdTime >= 0 then
return aplObj.holdTime
end
specKey = specKey or ""
if HEALER_SPECS[specKey] then return 0.2 end
if ENERGY_SPECS[specKey] then return 0.3 end
if CASTER_SPECS[specKey] then return 0.3 end

local gcdBase = Engine.getGCDBaseForSpec(specKey)
local win = Engine.getSpellQueueWindow()
return math.max(0.2, gcdBase - win)
end

function Engine.getGCDBaseForSpec(specKey)
specKey = specKey or ""
if CASTER_SPECS[specKey] then
local haste = GetHaste() or 0
local g = 1.5 / (1 + haste / 100)
return math.max(1.0, math.min(1.5, g))
end
if ENERGY_SPECS[specKey] then return 1.0 end
return 1.5
end

--[2026-10-11 v2.3 性能优化: SQW 5秒缓存——原实现每次调用都 pcall+GetCVar字符串解析,
-- 该函数被UI推荐判定和所有APL回调高频调用(每秒数十次)]
local sqwCache, sqwAt = nil, 0
function Engine.getSpellQueueWindow()
local now = GetTime()
if sqwCache and now - sqwAt < 5 then return sqwCache end
local v
if C_Spell and C_Spell.GetSpellQueueWindow then
local ok, win = pcall(C_Spell.GetSpellQueueWindow)
if ok and win and win > 0 then v = win / 1000 end
end
v = v or (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
sqwCache, sqwAt = v, now
return v
end
function Engine.getGCD()

if HuaGuDuo.Executor and HuaGuDuo.Executor.lastGCDStart then
local base = (HuaGuDuo.Executor.curGCDBase and HuaGuDuo.Executor.curGCDBase > 0) and HuaGuDuo.Executor.curGCDBase or Engine.GCD_BASE
local fallback = base - (GetTime() - HuaGuDuo.Executor.lastGCDStart)
if fallback > 0 then return fallback end
end
return 0
end

Engine.GCD_LOCK_MARGIN = 0.1
function Engine.getGCDLock()

local g = Engine.getGCD()
if g <= 0 then return 0 end
return g + Engine.GCD_LOCK_MARGIN
end

--[2026-10-25 S1修复: 删除急速除法。真机数据校准(2026-10-15阶段2.3)已实证本客户端
-- GetSpellInfo返回的castTime已含天赋+急速修正(寒冰箭2.02s=基础2.5×0.808),
-- 再除(1+haste/100)属双重计数, 返回值偏短。内置链路无调用方, 但导入APL沙箱
-- vfEngine以__index=HuaGuDuo.Engine透传本函数(APL_Importer.lua:396),
-- 导入APL调用Engine.getCastTime将拿到错误值。修正后直接返回客户端口径]
function Engine.getCastTime(id)
--[2026-11-18 重编号/不同rank: 先解析成已学ID再取读条时间, 否则原ID不在DBC时返回0(被当成瞬发)]
local rid = (Engine.resolveID and Engine.resolveID(id)) or id
--[2026-11-02 熊猫人移植: 技能信息走适配层(C_Spell.GetSpellInfo 优先, 统一 rank 位识别)]
if Expansion and Expansion.GetCastTime then
local t = Expansion.GetCastTime(rid)
if t and t > 0 then return t end
return 0
end
local _,_,_,ct = GetSpellInfo(rid)
if not ct or ct <= 0 then return 0 end
return ct / 1000
end

local function hasOnUseSpell(itemID)
if not itemID then return false end
local getSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
if not getSpell then return false end
local ok, a, b = pcall(getSpell, itemID)
if not ok then return false end
--[2026-11-02 熊猫人移植: C_Item.GetItemSpell 可能返回 table 或 spellID(number), 统一判定]
if type(a) == "table" then a = a.name or a.spellName end
if type(a) == "string" then return a ~= "" end
if type(a) == "number" and a > 0 then return true end
return type(b) == "string" and b ~= ""
end

--[2026-11-01 BDPVE校准: 物品失败熔断状态 (30秒, 对标BDPVE 10_Potion SKIP_SEC)]
Engine.ITEM_FAIL_SKIP = 30
Engine.itemFuseUntil = {}

function Engine.markItemFail(itemID, sec)
itemID = tonumber(itemID)
if not itemID or itemID <= 0 then return end
local skip = tonumber(sec) or Engine.ITEM_FAIL_SKIP
Engine.itemFuseUntil[itemID] = GetTime() + skip
end

function Engine.getItemFuseRemain(itemID)
local t = Engine.itemFuseUntil[itemID]
if not t then return 0 end
local rem = t - GetTime()
if rem <= 0 then
Engine.itemFuseUntil[itemID] = nil
return 0
end
return rem
end

--[2026-11-01 BDPVE校准: /use 物品名 → itemID 映射(宏文本只能拿到名字, APL熔断按ID判定).
-- 只登记APL里会以宏形式自动使用的消耗品, 未登记的物品不参与熔断(不影响原有行为)]
Engine.USE_ITEM_IDS = {
["萨隆邪铁炸弹"] = 41119,
["通用热力工程炸药"] = 42641,
["速度药水"] = 40211,
["狂野魔法药水"] = 40212,
["不灭药水"] = 40093,
["菊花茶"] = 7676,
}

function Engine.getItemCD(itemID)
if not itemID then return 0 end
--[2026-11-01 BDPVE校准: 物品失败熔断(对标BDPVE 10_Potion 的 SKIP_SEC).
-- 原先APL只用"背包有货+物品CD已好"判断可推荐, 但物品可能因距离/LoS/形态/战斗中禁用
-- 等原因使用失败, 数量不变但APL每帧继续推荐 → 按键反复空转. 使用失败后此处假装物品
-- 仍在CD, APL所有 `HGD_getItemCD(id) <= 0` 门自然失效, 到期自动恢复]
local fuse = Engine.getItemFuseRemain(itemID)
if fuse > 0 then return fuse end

local ie = StateCache.itemEpoch[itemID]
if ie == cacheEpoch then return StateCache.itemVal[itemID] or 0 end

local slotItemID = GetInventoryItemID("player", itemID)
if slotItemID then
if not hasOnUseSpell(slotItemID) then
--[2026-10-14 修复"工程手套第二次不自动使用": 超级加速器等工程附魔的Use效果挂在附魔上,
-- GetItemSpell(手套itemID)读不到→hasOnUseSpell恒false→getItemCD(10)恒86400→独立手套分支永不触发
-- (第一次能用是爆发宏/use 10不经过此检测). 回退用槽位CD API: 正在CD中(duration>0)即证明有Use效果, 返回真实CD;
-- 从未进入CD(未使用过)仍返回86400, 保持非工程手套不被误推荐的行为]
--[2026-10-19 修复"工程手套第二次不自动使用"(第二次失效根因): 物品CD转好后GetInventoryItemCooldown
-- 返回(start=0, duration=0), 上方d>0不成立→落回86400→HGD_getItemCD(10)<=0永假→独立手套分支
-- (恶魔术/防骑/邪DK等)CD转好后永不触发. 修复=门闩: 首次观察到槽位进CD时记录当前装备itemID;
-- 之后duration==0且槽位装备未变即证明CD已转好, 返回0. 换装备后门闩自动失效回到86400保守态]
local s, d = GetInventoryItemCooldown("player", itemID)
if s and d and d > 0 then
if not StateCache.gloveLatch then StateCache.gloveLatch = {} end
StateCache.gloveLatch[itemID] = slotItemID
local remain = d - (GetTime() - s)
if remain < 0 then remain = 0 end
StateCache.itemVal[itemID] = remain
StateCache.itemEpoch[itemID] = cacheEpoch
return remain
end
if StateCache.gloveLatch and StateCache.gloveLatch[itemID] == slotItemID then
StateCache.itemVal[itemID] = 0
StateCache.itemEpoch[itemID] = cacheEpoch
return 0
end
StateCache.itemVal[itemID] = 86400
StateCache.itemEpoch[itemID] = cacheEpoch
return 86400
end
itemID = slotItemID
end

local fn = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
if not fn then
StateCache.itemVal[itemID] = 0
StateCache.itemEpoch[itemID] = cacheEpoch
return 0
end
local ok, start, duration, enable = pcall(fn, itemID)
if not ok or not start or not duration or duration <= 0 or (enable ~= nil and enable == 0) then
StateCache.itemVal[itemID] = 0
StateCache.itemEpoch[itemID] = cacheEpoch
return 0
end
local remain = duration - (GetTime() - start)
if remain < 0 then remain = 0 end
StateCache.itemVal[itemID] = remain
StateCache.itemEpoch[itemID] = cacheEpoch
return remain
end

local equipWatchFrame = nil
local EQUIP_SLOTS = { 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19 }

function Engine.getInventoryItemID(slot)
if not slot or slot <= 0 then return nil end
local cc = StateCache.equip and StateCache.equip[slot]
if cc and cc.e == cacheEpoch then return cc.v end
local id = GetInventoryItemID("player", slot)
if not StateCache.equip then StateCache.equip = {} end
StateCache.equip[slot] = { v = id, e = cacheEpoch }
return id
end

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

--[2026-11-02 熊猫人移植: 已学判定统一走适配层级联(C_SpellBook.IsSpellKnown → IsPlayerSpell → IsSpellKnown)]
local function rawKnownSpell(id)
if Expansion and Expansion.IsSpellKnown then return Expansion.IsSpellKnown(id) end
local ok, knownRaw = pcall(IsSpellKnown, id)
return ok and (knownRaw == true or knownRaw == 1)
end

function Engine.isSpellKnown(spellID)
if not spellID or spellID <= 0 then return false end
--[2026-10-21 别名表接入: 走名称桥解析到实际可学ID——APL里写死的旧rank/泰坦重编号ID
-- 不再被误判为"未学会"; 解析失败保留原ID, 结果与旧逻辑一致]
if spellID ~= 6603 and spellID < 8000000 and Engine.resolveID then
spellID = Engine.resolveID(spellID) or spellID
end
local cc = StateCache.known and StateCache.known[spellID]
if cc and cc.e == cacheEpoch then return cc.v end
local known = rawKnownSpell(spellID)
if not StateCache.known then StateCache.known = {} end
StateCache.known[spellID] = { v = known, e = cacheEpoch }
return known
end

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

function Engine.hasDispellableDebuff(unit, types)
if not unit or not types or #types == 0 then return false end
--[2026-11-02 熊猫人移植: 驱散类型读取统一走适配层, 不再依赖 UnitAura 元组第4位]
if Expansion and Expansion.HasDispellableDebuff then
return Expansion.HasDispellableDebuff(unit, types)
end
for i = 1, 40 do
--[2026-10-15 光环元组修复: retail布局驱散类型在#4(原#5读到的是duration数值, 恒不等于类型串→本函数恒false);
-- 列表尾改按#1名称判断, 避免无驱散类型的光环提前截断遍历]
local dName, _, _, dType = UnitAura(unit, i, "HARMFUL")
if not dName then break end
for _, t in ipairs(types) do
if dType == t then return true end
end
end
return false
end

local function normalizeFilter(filter)
if not filter then return "HELPFUL" end

local base = filter:match("^%s*([A-Za-z]+)")
if base == "HARMFUL" then return "HARMFUL" end
return "HELPFUL"
end

local function normName(n)
if not n then return "" end
return (n:gsub("[%s%p%c]", "")):lower()
end

--[2026-10-08 v2.0 性能优化: 缓存SpellInfo和normName, 避免每帧重复调用]
local spellNameCache = {}
local spellNormNameCache = {}
local function getSpellNameCached(auraID)
local n = spellNameCache[auraID]
if n ~= nil then return n end
n = GetSpellInfo(auraID)
--[2026-11-18 重编号/不同rank: 原ID不在本端DBC时, 按名称桥解析成已学ID再取名,
-- 保证 findAura 的"按名匹配"仍然生效(否则只能按ID匹配, 重编号光环永远查不到)]
if not n and type(auraID) == "number" and auraID > 0 then
local rid = Engine.resolveID and Engine.resolveID(auraID)
if rid and rid ~= auraID then n = GetSpellInfo(rid) end
end
spellNameCache[auraID] = n or false
return n
end
local function getNormNameCached(auraID)
local n = spellNormNameCache[auraID]
if n ~= nil then return n end
local name = getSpellNameCached(auraID)
n = name and normName(name) or ""
spellNormNameCache[auraID] = n
return n
end

local function findAura(unit, auraID, filter, isDebuff)
if not UnitExists(unit) or not auraID then return nil end
--[2026-11-02 熊猫人移植: 光环查询统一走适配层(C_UnitAuras 规范化字段 + 元组布局自动识别)]
if Expansion and Expansion.FindAura then
return Expansion.FindAura(unit, auraID, filter, isDebuff)
end
local scan = isDebuff and UnitDebuff or UnitBuff
local baseFilter = normalizeFilter(filter)

local wantPlayer = filter and (filter:find("PLAYER", 1, true) ~= nil)

local targetNorm = getNormNameCached(auraID)

--[2026-10-08 v2.0 Bug修复: C_UnitAuras在WotLK行为和正式服不一样, 导致buff/debuff检测错误, 禁用, 只用经典API]
-- if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
if false and C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then

local cf = filter or (isDebuff and "HARMFUL" or "HELPFUL")
local idx = 1
while true do
local ok, info = pcall(C_UnitAuras.GetAuraDataByIndex, unit, idx, cf)
if not ok or not info then break end
local sid = info.spellId or 0
local nm = normName(info.name)
if (sid and sid == auraID) or (targetNorm ~= "" and nm == targetNorm) then

local srcOK = (not wantPlayer) or (not info.sourceUnit) or UnitIsUnit("player", info.sourceUnit)
if srcOK then

local cnt = tonumber(info.applications)
if not cnt or cnt <= 0 then
cnt = tonumber(info.count) or tonumber(info.stackCount) or 1
end
if cnt <= 0 then cnt = 1 end
local dur = tonumber(info.duration) or 0
local exp = tonumber(info.expirationTime) or 0
if dur == 0 or exp <= 0 then return 999, cnt end
local remain = exp - GetTime()
return remain > 0 and remain or 0, cnt
end
end
idx = idx + 1
if idx > 200 then break end
end
end
local index = 1
while true do
--[2026-10-15 光环元组修复: 时光服UnitBuff/UnitDebuff为retail 15值布局(AuraUtil.UnpackAuraData):
-- #1名 #3层数 #4驱散类型 #5时长 #6到期 #7来源 #10技能ID. 原按旧3.3.5布局取位全部错位:
-- 层数读到#4驱散串(→层数恒1), 到期读到#7来源串(→剩余恒999), 已由离线桩双路径同帧对拍实证;
-- 新取位与AuraQuery.HGD_getBuff/Executor:1034的正确解包对齐]
local name, _, count, _, duration, expirationTime, source, _, _, spellID = scan(unit, index)
if not name then break end
local hit = (spellID and spellID == auraID)
or (targetNorm ~= "" and normName(name) == targetNorm)
if hit then

local srcOK = (not wantPlayer) or (not source) or UnitIsUnit("player", source)
if srcOK then
local cnt = tonumber(count) or 1
if cnt <= 0 then cnt = 1 end
if not duration or duration == 0 then
return 999, cnt
end
local exp = tonumber(expirationTime)
if exp and exp > 1 then
local remain = exp - GetTime()
return remain > 0 and remain or 0, cnt
end
return 999, cnt
end
end
index = index + 1
if index > 200 then break end
end
return nil
end

function Engine.getBuff(unit, auraID, filter)
--[2026-10-19 质检修复G6: 缓存key拼接前补nil防御, 避免"nil"字符串key]
--[2026-10-20 L9修复: unit同样走tostring, 与G6的nil防御口径一致]
local key = tostring(unit) .. ":" .. tostring(auraID) .. ":" .. (filter or "HELPFUL")
local be = StateCache.buffEpoch[key]
if be == cacheEpoch then return StateCache.buffVal[key], StateCache.buffStack[key] end
local r, n = findAura(unit, auraID, filter or "HELPFUL", false)
StateCache.buffVal[key] = r
StateCache.buffStack[key] = n
StateCache.buffEpoch[key] = cacheEpoch
return r, n
end

function Engine.getDebuff(unit, auraID, filter)
--[2026-10-19 质检修复G6: 缓存key拼接前补nil防御, 避免"nil"字符串key]
--[2026-10-20 L9修复: unit同样走tostring, 与G6的nil防御口径一致]
local key = tostring(unit) .. ":" .. tostring(auraID) .. ":" .. (filter or "HARMFUL")
local be = StateCache.buffEpoch[key]
if be == cacheEpoch then return StateCache.buffVal[key], StateCache.buffStack[key] end
local r, n = findAura(unit, auraID, filter or "HARMFUL", true)
StateCache.buffVal[key] = r
StateCache.buffStack[key] = n
StateCache.buffEpoch[key] = cacheEpoch
return r, n
end

-- ============================================================
-- [2026-10-21 ID别名表(名称桥)] APL里写死的是某个rank/版本的ID, 客户端实际可学的可能是另一个ID
-- (泰坦服重编号如毒蛇钉刺49001→56832, 或角色只学了低rank). 直接拿错ID做 IsSpellKnown /
-- GetSpellCooldown 会得到"未学会/无冷却"的假结果→技能永不推荐或常驻"就绪".
-- 方案: 以技能名为桥 —— GetSpellInfo(APL的ID)取名, 再到玩家法术书里找同名已学ID.
-- 名称跨rank/跨版本稳定, 故本表零维护; 解析失败返回nil, 调用方保留原ID, 不劣化现有行为.
-- 回滚开关: Engine.aliasEnabled = false 即完全回到旧行为.
-- ============================================================
Engine.aliasEnabled = true
local aliasNames = {}   -- 技能名 -> 已学法术ID(法术书升序遍历, 后者覆盖前者=最高rank)
local aliasCache = {}   -- 待解析ID -> 可学ID / false(不可解析, 负缓存)
--[宠物技能豁免: 宠物法术不在玩家法术书内且IsSpellKnown恒假, 按"宠物在场"视为可用]
local ALIAS_PET_IDS = { [53401]=true, [53582]=true, [64495]=true, [55499]=true, [52474]=true }

local function aliasRebuild()
local idx = {}
--[2026-11-02 熊猫人移植: 法术书枚举走适配层(C_SpellBook 优先, 旧 GetSpellTabInfo 兜底)]
if Expansion and Expansion.EnumerateSpellBook then
local ok, table0 = pcall(Expansion.EnumerateSpellBook)
if ok and type(table0) == "table" and next(table0) then
aliasNames = table0
aliasCache = {}
return
end
end
local book = BOOKTYPE_SPELL or "spell"
local numTabs = 0
if GetNumSpellTabs then
local okTabs, n = pcall(GetNumSpellTabs)
if okTabs then numTabs = n or 0 end
end
for i = 1, numTabs do
local okTab, _, _, offset, numSlots = pcall(GetSpellTabInfo, i)
if okTab and numSlots then
for j = 1, numSlots do
local slotIndex = (offset or 0) + j
local okItem, nm, _, sid = pcall(GetSpellBookItemName, slotIndex, book)
--[API差异兜底: 部分客户端GetSpellBookItemName不返回第3位spellID, 改走GetSpellBookItemInfo]
if okItem and (type(sid) ~= "number" or sid <= 0) then
sid = nil
if GetSpellBookItemInfo then
local ok2, _, infoID = pcall(GetSpellBookItemInfo, slotIndex, book)
if ok2 and type(infoID) == "number" and infoID > 0 then sid = infoID end
end
end
if okItem and nm and nm ~= "" and type(sid) == "number" and sid > 0 then
idx[nm] = sid
end
end
end
end
aliasNames = idx
aliasCache = {}
end

function Engine.rebuildAliasIndex()
if not Engine.aliasEnabled then return end
-- 重建失败(登录早期法术书API未就绪)保留旧索引, 不影响推荐
pcall(aliasRebuild)
end

function Engine.resolveID(id)
id = tonumber(id)
if not id or id <= 0 then return nil end
-- 豁免直通: 普攻/APL合成ID(含物品负ID由上层先处理)
if id == 6603 then return id end
if id >= 8000000 then return id end
if not Engine.aliasEnabled then
return IsSpellKnown(id) and id or nil
end
local cached = aliasCache[id]
if cached ~= nil then
if cached == false then return nil end
return cached
end
local resolved = nil
if rawKnownSpell(id) then
resolved = id
elseif ALIAS_PET_IDS[id] and UnitExists("pet") and GetSpellInfo(id) then
resolved = id
else
local nm = GetSpellInfo(id)
if nm and aliasNames[nm] then resolved = aliasNames[nm] end
end
aliasCache[id] = resolved or false
return resolved
end

--[2026-11-02 名称桥公开入口: 供安全按钮注入按APL行的技能名兜底解析.
-- 用于同名重复定义/泰坦重编号且原ID不在本客户端DBC(GetSpellInfo原ID返回nil)的场景,
-- 如冰法深结在部分角色实际学会的是71757而非44572]
function Engine.resolveIDByName(name)
if type(name) ~= "string" or name == "" then return nil end
return aliasNames[name]
end

function Engine.isKnownSpell(id)
return Engine.resolveID(id) ~= nil
end

function Engine.isAnyKnown(idList)
if type(idList) ~= "table" then return false end
for _, one in ipairs(idList) do
if Engine.isKnownSpell(one) then return true end
end
return false
end

local aliasFrame = CreateFrame("Frame")
aliasFrame:RegisterEvent("PLAYER_LOGIN")
aliasFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
aliasFrame:RegisterEvent("SPELLS_CHANGED")
aliasFrame:RegisterEvent("PLAYER_TALENT_UPDATE")
aliasFrame:RegisterEvent("UNIT_PET")
aliasFrame:SetScript("OnEvent", function(_, event, unit)
if event == "UNIT_PET" and unit ~= "player" then return end
Engine.rebuildAliasIndex()
end)

function Engine.canUse(id, APL)
if not id or id == 0 then return false end
if id == 6603 then return true end
if id < 0 then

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

--[2026-10-25 C1修复: 宏行known判定统一走isKnownSpell(内部经resolveID名称桥)——
	-- 原裸IsSpellKnown+GetSpellInfo兜底对泰坦重编号(如49001→56832)/低rank场景
	-- 与下方L664主判定口径不一致, 同一技能两条路径可能给出相反结论]
	if name:find("/cast", 1, true) and not name:find("[target=focus]", 1, true) and not Engine.isKnownSpell(id) then
	--[2026-11-04 名称桥兜底: 行ID未解析(泰坦重编号/本端DBC无名)时, 提取宏内第一个/cast技能名走
	-- 法术书别名索引(resolveIDByName仅映射已学会技能), 名字在法术书即放行——宏按名施放不依赖行ID.
	-- 根因场景: 鸟德BOSS路径正ID轨道炮(1309397)未解析→canUse=false→蚀窗口塌陷为6603白刀,
	-- 非BOSS路径负ID按名可放, BOSS/木桩表现不一致]
	local castName = name:match("/cast%s+([^\n]+)")
	if castName then
	castName = castName:gsub("%b[]", ""):gsub("%s*;.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
	end
	if not castName or castName == "" or not Engine.resolveIDByName(castName) then
	return false
	end
	end
return true
end
end
end
--[2026-10-21 别名表接入: 改用名称桥解析后的"实际可学ID"判定——泰坦重编号(如49001→56832)
-- 或角色只学了低rank时, 不再误判为"未学会"导致技能永不推荐]
--[2026-11-03 P1 资源门修正: 原实现仅在 gcd<=0 时校验 IsUsableSpell——GCD 期间(占战斗时间
-- 约60%+)不校验资源, APL 返回的"法力/怒气/能量不足"技能照样被推荐, 点击即 power fizzle
-- (全量回归 power 失败 5034 次的主因之一). IsUsableSpell 只看资源/形态, 与 GCD 无关,
-- GCD 期间校验同样准确. 不可用时由 Executor 退到 6603 死区兜底, 不再推荐按不出的技能]
local ok2, usable = pcall(IsUsableSpell, Engine.resolveID(id) or id)
if ok2 and not usable then return false end
return true
end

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

function Engine.isUsable(id)
if not id or id == 0 then return true end
if id == 6603 or id < 0 or id >= 8000000 then return true end
--[2026-10-25 C1修复: 统一走resolveID名称桥——泰坦重编号/低rank技能原ID直接IsUsableSpell
-- 会返回不可用(未学会原ID), 与canUse的isKnownSpell口径对齐, 避免同一技能两处结论相反]
local ok, usable = pcall(IsUsableSpell, Engine.resolveID(id) or id)
return ok and usable or false
end

function Engine.hasSeal(unit)
if not UnitExists(unit) then return false end
for i=1, 200 do
local name = UnitBuff(unit, i)
if not name then break end
if name:find("Seal") or name:find("圣印") then return true end
end
return false
end

function Engine.pickSeal()
--[2026-11-18 重编号/不同rank: 裸IsSpellKnown对"角色学的是另一个ID"会判未学会, 一路落到最后的
-- 20164(可能同样未学会) → 推荐一个放不出的圣印. 改走名称桥, 并把解析后的已学ID返回给调用方]
local candidates = { 31801, 348704, 20375, 20164 }
for i = 1, #candidates do
local id = candidates[i]
if Engine.isKnownSpell(id) then return Engine.resolveID(id) or id end
end
return 20164
end

--[2026-10-21 TTD重构: 旧阶梯表(95/80/60/.../10共12档)跨档瞬间跳变(95%→94.9%跳939秒),
-- BOSS血量每跨一档APL里targetDeadTime>X/<=X门控批量翻转→推荐抖动/跳技能(木桩满血恒999故木桩正常);
-- 改为基于真实掉血速率的连续估算: 每0.5s采样目标血量百分比, 不对称EMA平滑速率(pct/秒):
-- 加速快跟(0.45,斩杀/爆发期及时收紧门控)、减速慢回(0.15)、停手极慢衰减(0.97/次), TTD=血量%/速率;
-- 木桩/不掉血→速率≈0→999(与旧表高血量档一致);
-- 换目标(GUID变化)自动重置重新采样; 显式pct参数语义=从当前血量降到pct%所需秒数(已低于pct→0);
-- 返回值域保持[0,999], 边界行为不变: 无目标999/血上限非法0/目标已死1]
local ttdState = { guid = nil, lastPct = 0, lastT = 0, rate = 0 }

function Engine.getTargetDeadTime(HPpercent)
if not UnitExists("target") then return 999 end
local hp = UnitHealth("target")
local max = UnitHealthMax("target")
if not max or max <= 0 then return 0 end
local curPct = hp / max * 100
if curPct <= 0 then return 1 end

local now = GetTime()
local guid = UnitGUID("target")
if guid ~= ttdState.guid then
ttdState.guid = guid
ttdState.lastPct = curPct
ttdState.lastT = now
ttdState.rate = 0
else
local dt = now - ttdState.lastT
if dt >= 0.5 then
local delta = ttdState.lastPct - curPct
if delta > 0 then
local instant = delta / dt
if instant >= ttdState.rate then
--[加速掉血(斩杀期/爆发/嗜血): 快跟上, 约2s收敛, 保证收尾门控及时收紧]
ttdState.rate = 0.45 * instant + 0.55 * ttdState.rate
else
--[减速掉血(转阶段/跑位/停手): 慢回落, 防TTD虚涨重开已关闭的DOT/爆发门控→抖动]
ttdState.rate = 0.15 * instant + 0.85 * ttdState.rate
end
else
--[无伤害期: 极慢衰减(0.97/次, 半衰约11s), 免疫/转阶段10s内速率仅降~45%而非0.9的88%]
ttdState.rate = ttdState.rate * 0.97
end
ttdState.lastPct = curPct
ttdState.lastT = now
end
end

local rate = ttdState.rate
if rate <= 0.01 then return 999 end

local rem
if HPpercent then
if curPct <= HPpercent then return 0 end
rem = (curPct - HPpercent) / rate
else
rem = curPct / rate
end
if rem > 999 then rem = 999 end
return rem
end

function Engine.getRange(unit)
unit = unit or "target"
if not UnitExists(unit) then return 999 end
if CheckInteractDistance then
--[2026-10-12 重大修复: CheckInteractDistance档位真实距离为 1=30码(Inspect) 2=11.1码(Trade) 3=9.9码(Duel) 4=28码(Follow),
-- 旧映射 1→5/2→10/3→15/4→25 全错且按1→5顺序先查30码, 导致30码内目标全部误报为"5码",
-- 远程法系近战AOE(法师冰锥/新星 MaxRange<=10, 术士暗影烈焰 isSFRange<=10)对30码目标乱放.
-- 修正: 必须由近到远按 3→2→4→1 顺序查询]
if CheckInteractDistance(unit, 3) then return 10 end
if CheckInteractDistance(unit, 2) then return 11 end
if CheckInteractDistance(unit, 4) then return 28 end
if CheckInteractDistance(unit, 1) then return 30 end
end
return 999
end

--[2026-10-08 v0.2 性能优化: AOE计数改为精确距离检测，阈值8码]
--[2026-11-01 BDPVE校准: AOE命中监听(对标BDPVE 21_Base AOEJustHappened).
-- 记录本专精常见AOE技能最近一次成功施放, 用于多目标数量抖动时保持AOE模式]
Engine.AOE_CAST_IDS = {
[47520] = true, [1680] = true, [44949] = true,        -- 顺劈斩/旋风斩
[53385] = true, [53600] = true,                        -- 神圣风暴/正义盾击(AOE向)
[48819] = true, [26573] = true,                        -- 奉献
[49271] = true, [49238] = true, [60043] = true,       -- 闪电链
[51723] = true,                                        -- 刀扇
[49048] = true, [58434] = true,                        -- 多重射击/乱射
[42925] = true, [42208] = true,                        -- 烈焰风暴/暴风雪
[48721] = true, [49941] = true,                        -- 血液沸腾
[43265] = true, [49938] = true,                        -- 枯萎凋零
[50589] = true,                                        -- 献祭光环
[54829] = true,                                        -- 火山(元素萨)
[62078] = true,                                        -- 横扫(熊)
[77758] = true,                                        -- 痛击
[13813] = true,                                        -- 爆炸陷阱
[47422] = true,                                        -- 凛风冲击(AOE向)
}
function Engine.noteAOECast(spellId)
if not spellId or not Engine.AOE_CAST_IDS[spellId] then return end
Engine._aoeCastAt = GetTime()
-- 记录施放当拍的原始多目标数量(只取≥2, 单体永不进入粘滞, 避免单体BOSS被误判AOE)
local raw = tonumber(Engine._aoeRawCount) or 0
if raw >= 2 then
Engine._aoePeak = raw
else
Engine._aoePeak = nil
end
end

function Engine.getAOECount(range)
--[2026-10-10 应需求: 全局"禁用AOE"开关——开启后恒返回1, 所有依赖多目标数量的AOE分支自动失效]
if HuaGuDuoDB and HuaGuDuoDB.disableAOE then return 1 end
--[2026-10-21 4.2新增: 目标模式过滤器——single强制1(单体), aoe强制99(多目标), smart透传原值;
-- 不改任何APL文件, 只在Engine入口统一拦截, 保证smart模式下与原行为完全一致]
local mode = (HuaGuDuoDB and HuaGuDuoDB.targetMode) or "smart"
if mode == "single" then return 1 end
if mode == "aoe" then return 99 end
--[2026-10-12 重大修复: 原CheckInteractDistance(unitid,1)为Inspect=30码, 与"近战范围"注释不符,
-- 远程职业30码内有怪即误判为身边多目标, 乱放近战AOE. 现按range参数分档:
-- range>=15(如元素萨传30)用distIndex=1(30码); 缺省/小距离用distIndex=3(9.9码, 真实近战范围)]
local distIndex = 3
if range and range >= 15 then distIndex = 1 end
local count = 0
local counted = {}
for i = 1, 40 do
local unitid = "nameplate" .. i
if UnitExists(unitid) and UnitCanAttack("player", unitid) and not UnitIsDead(unitid) then
local guid = UnitGUID(unitid)
if guid and not counted[guid] then
local inRange = false
if CheckInteractDistance then
inRange = CheckInteractDistance(unitid, distIndex)
end
if inRange then
counted[guid] = true
count = count + 1
end
end
end
end
Engine._aoeRawCount = count
--[2026-11-01 BDPVE校准: AOE粘滞——AOE技能施放后1.5秒内若多目标数量回落(怪物死亡/名牌被裁剪),
-- 保持施放当拍的数量峰值, 避免阈值3在 3→2 之间反复抖动导致推荐在AOE与单体之间跳变。
-- 仅在施放当拍数量≥2时生效, 单体BOSS永远不触发]
if count >= 2 then
local at = Engine._aoeCastAt or 0
local peak = Engine._aoePeak or 0
if peak > count and (GetTime() - at) <= 1.5 then
count = peak
end
end
return count
end

--[2026-11-01 BDPVE校准: 统一的移动判定(对标BDPVE 12_Mobility)——优先GetUnitSpeed,
-- 3.3.5无IsPlayerMoving时也不会报错; 供Executor位移熔断复用]
function Engine.isMoving()
if GetUnitSpeed then
local ok, s = pcall(GetUnitSpeed, "player")
if ok and s and s > 0 then return true end
return false
end
return false
end

local RACIAL_BURST_IDS = { 20599, 20594, 26297, 20572, 20554, 33697, 33702, 28730 }
function Engine.getRacialBurstPart()
local parts = {}
for _, id in ipairs(RACIAL_BURST_IDS) do
if IsSpellKnown(id) then
local name = GetSpellInfo(id)
if name then table.insert(parts, "/cast " .. name) end
end
end
if #parts == 0 then return "" end
return table.concat(parts, "\\n") .. "\\n"
end

local OFFGCD_IDS = {}
for _, rid in ipairs(RACIAL_BURST_IDS) do OFFGCD_IDS[rid] = true end
for _, iid in ipairs({ 2139, 57994, 47528, 1766, 6552, 19647, 15487 }) do
OFFGCD_IDS[iid] = true
end
function Engine.isOffGCD(id)
return OFFGCD_IDS[id] == true
end

function Engine.getReadyIn(id)
if not id or id <= 0 then return 0 end
--[2026-10-21 别名表接入: 解析到实际可学ID再查, 否则跨rank/重编号ID恒返回0(假就绪)]
if id ~= 6603 and id < 8000000 and Engine.resolveID then
id = Engine.resolveID(id) or id
end
--[2026-11-02 熊猫人移植: 5.5.4 全局 GetSpellCooldown 为旧签名(法术书槽位), 优先走适配层 C_Spell 封装]
local start, duration = 0, 0
if Expansion and Expansion.GetSpellCooldown then
start, duration = Expansion.GetSpellCooldown(id)
else
start, duration = GetSpellCooldown(id)
end
if duration and duration > 0 then
local rem = start + duration - GetTime()
if rem > 0 then return rem end
end
return 0
end

--[2026-10-20 P2修复: 原仅40211速度药水, 法系DPS狂野魔法(40212)/坦克不灭(40093)永不进爆发宏
-- 与hasBurstReady的就绪判定. 按主能量类型定优先级: 法力职业40212>40211>40093,
-- 物理40211>40212>40093; 只选背包实际有的第一种, 避免宏里叠多条/use互相顶掉]
local BURST_POTION_MANA = { 40212, 40211, 40093 }
local BURST_POTION_PHYS = { 40211, 40212, 40093 }
function Engine.pickBurstPotion()
local pt = UnitPowerType and UnitPowerType("player") or 1
local order = (pt == 0) and BURST_POTION_MANA or BURST_POTION_PHYS
for _, pid in ipairs(order) do
--[2026-11-01 BDPVE校准: 熔断期内不再把该药水写进爆发宏, 避免每条爆发宏都带一条无效/use]
if GetItemCount(pid, true) > 0 and Engine.getItemFuseRemain(pid) <= 0 then return pid end
end
return nil
end
function Engine.getBurstDynamicPart()
local db = HuaGuDuoDB
local parts = {}

if not (db and db.autoRacial == false) then
local racial = Engine.getRacialBurstPart()
if racial ~= "" then parts[#parts + 1] = racial end
end

--[2026-10-12 修复: /use 10为手套附魔, 改由"手套附魔"开关(useGlovesAuto)控制, 与"主动饰品"解耦;
-- 饰品(13/14)仍由autoTrinket控制, 保证两个开关各自独立生效]
local glovesOn = not (db and (db.useGlovesAuto == false or (db.decisionFlags and db.decisionFlags.useGlovesAuto == false)))
if glovesOn then
local itemID = GetInventoryItemID("player", 10)
if itemID and hasOnUseSpell(itemID) then parts[#parts + 1] = "/use 10" end
end

if not (db and db.autoTrinket == false) then
for _, slot in ipairs({ 13, 14 }) do
local itemID = GetInventoryItemID("player", slot)
if itemID and hasOnUseSpell(itemID) then parts[#parts + 1] = "/use " .. slot end
end
end

if not (db and db.autoPotion == false) then
local pid = Engine.pickBurstPotion()
if pid then
local pname = GetItemInfo(pid)
if pname then parts[#parts + 1] = "/use " .. pname end
end
end
if #parts == 0 then return "" end
return table.concat(parts, "\\n") .. "\\n"
end

function Engine.hasBurstReady(raceIds, trinketSlots, potionIds)
local db = HuaGuDuoDB

if raceIds and not (db and db.autoRacial == false) then
for _, id in ipairs(raceIds) do
if IsSpellKnown(id) then
local ok, start, dur = pcall(GetSpellCooldown, id)
if ok and not (start and dur and dur - (GetTime() - start) > 0) then return true end
end
end
end
if trinketSlots then
	--[2026-10-25 U3修复: 槽位10=手套附魔, 应由useGlovesAuto门控; 原实现统一套autoTrinket,
	-- 用户关闭"手套附魔"后爆发提示音仍因手套就绪触发(hasAnyBurstReady传入{10,13,14})]
	local glovesOff = db and (db.useGlovesAuto == false or (db.decisionFlags and db.decisionFlags.useGlovesAuto == false))
	for _, slot in ipairs(trinketSlots) do
	local switchOff = (slot == 10 and glovesOff) or (slot ~= 10 and db and db.autoTrinket == false)
	if not switchOff then
	local itemID = GetInventoryItemID("player", slot)
	if itemID and hasOnUseSpell(itemID) then
	local fn = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
	local ok, start, dur = pcall(fn, itemID)
	if ok and not (start and dur and dur - (GetTime() - start) > 0) then return true end
	end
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

--[2026-10-21 4.2回归修复: hasBurstReady(raceIds, trinketSlots, potionIds)三个入参均为表, 空参调用时
-- 全部分支被跳过恒返回false(Executor音效钩子原写法) → 爆发提示音永不触发. 此无参封装复用通用清单]
function Engine.hasAnyBurstReady()
return Engine.hasBurstReady(RACIAL_BURST_IDS, { 10, 13, 14 }, { 40211, 40212, 40093 })
end

Engine.enabled = true
Engine.enableEquipWatch()

local healWatch = {}
local healSpells = {}
local healWatchFrame = nil
local HEAL_WATCH_PAD = 0.4

local HEAL_SPELL_BASE = {
48441, 53251, 18562, 50464, 48443, 48378, 48451,
48782, 48785, 53563,
55459, 49284, 61301, 16188,
48066, 53007, 48071, 48113, 48174, 48078, 48069, 48073, 48072, 47788,
}
for _, id in ipairs(HEAL_SPELL_BASE) do healSpells[id] = true end

function Engine.registerHealSpell(id)
if id and id > 0 then healSpells[id] = true end
end

function Engine.isTargetBeingHealed(guid)
if not guid then return false end
local t = healWatch[guid]
if t then
if t > GetTime() then return true end
healWatch[guid] = nil
end
return false
end

local function ensureHealWatch()
if healWatchFrame then return end
healWatchFrame = CreateFrame("Frame")
healWatchFrame:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
healWatchFrame:SetScript("OnEvent", function()
--[2026-11-15 同步4.5 + 熊猫人移植修复: 5.5.4 不再把 CLEU 参数塞进事件回调(原实现 subevent 恒nil,
-- 导致"目标正在被治疗"预测完全失效). 统一走 CombatLogGetCurrentEventInfo, 并按治疗开关早退]
if not Engine.healWatchActive then return end
local _, subevent, _, sourceGUID, _, _, _, destGUID, _, destFlags, _, spellId = CombatLogGetCurrentEventInfo()
if subevent ~= "SPELL_CAST_START" then return end
if not sourceGUID or sourceGUID == UnitGUID("player") then return end
if not destGUID or not spellId or not healSpells[spellId] then return end

if destFlags then
local affil = bit.band(destFlags, COMBATLOG_OBJECT_AFFILIATION_MASK)
if bit.band(affil, COMBATLOG_OBJECT_AFFILIATION_PARTY) == 0
and bit.band(affil, COMBATLOG_OBJECT_AFFILIATION_RAID) == 0 then return end
end
--[2026-10-20 P1修复: 原第18位取castTime, 但retail/WotLK的CLEU SPELL_CAST_START负载
-- 仅spellId/spellName/spellSchool三项, castTime恒为nil→dur恒走2.0兜底(大治疗watch偏短,
-- 快速治疗watch偏长). 改用GetSpellInfo取该法术读条时间(ms), 取不到再兜底2.0]
local ct = select(4, GetSpellInfo(spellId))
local dur = (ct and ct > 0 and ct / 1000) or 2.0
healWatch[destGUID] = GetTime() + dur + HEAL_WATCH_PAD
end)
end

local healWatchEnsured = false
function Engine.enableHealWatch()
if not healWatchEnsured then
healWatchEnsured = true
ensureHealWatch()
end
end

function Engine.targetHpPct(unit)
unit = unit or "target"
if not UnitExists(unit) then return 100 end
local hp = UnitHealth(unit)
local max = UnitHealthMax(unit)
if not max or max <= 0 then return 0 end
local pct = math.floor(hp / max * 100 * 10) / 10
return math.max(0, math.min(100, pct))
end

function Engine.manaPct(powerType)
powerType = powerType or 0
local p = UnitPower("player", powerType)
local m = UnitPowerMax("player", powerType)
if not m or m <= 0 then return 100 end
return (p / m) * 100
end

function Engine.powerRegen(powerType)
powerType = powerType or 0
if GetPowerRegen then
local ok, base, casting = pcall(GetPowerRegen)
if ok and type(base) == "number" and base > 0 then
return base
end
end
return 0
end

function Engine.predictedPowerPct(powerType, seconds)
powerType = powerType or 0
seconds = seconds or 0
local p = UnitPower("player", powerType)
local m = UnitPowerMax("player", powerType)
if not m or m <= 0 then return 100 end
local regen = Engine.powerRegen(powerType)
local predicted = p + seconds * regen
if predicted < 0 then predicted = 0 end
if predicted > m then predicted = m end
return (predicted / m) * 100
end

--[2026-11-03 资源规划: DK符文状态统计。5.5.4 客户端 GetRuneCooldown(slot) -> (start,duration,isReady),]
--[GetRuneType(slot) -> 1血/2冰/3邪/4死亡。符文槽固定: 1,2=血 3,4=冰 5,6=邪。]
--[返回: blood/frost/unholy/death=各系就绪数(死亡符文单列), total=就绪总数,]
--[xxFull=true 表示该系两枚都就绪(正在浪费回复, 应尽快消费), 以及 oblitPair]
--[(冰+邪各1的成对可用判定, 死亡符文可顶替) 供湮灭/死亡打击用。]
function Engine.getRuneState()
local st = { blood=0, frost=0, unholy=0, death=0, total=0,
bloodFull=false, frostFull=false, unholyFull=false, oblitPair=false }
if not GetRuneCooldown then return st end
for slot = 1, 6 do
local ok, start, duration, isReady = pcall(GetRuneCooldown, slot)
if ok and isReady then
local t = GetRuneType and GetRuneType(slot) or 0
if t == 4 then st.death = st.death + 1
elseif t == 1 then st.blood = st.blood + 1
elseif t == 2 then st.frost = st.frost + 1
elseif t == 3 then st.unholy = st.unholy + 1 end
st.total = st.total + 1
end
end
st.bloodFull = st.blood >= 2
st.frostFull = st.frost >= 2
st.unholyFull = st.unholy >= 2
-- 冰+邪成对判定(死亡符文作万能): 扣除1枚万能补缺口后两边都>=1
local d = st.death
local f = st.frost
local u = st.unholy
if f < 1 and d > 0 then f = 1; d = d - 1 end
if u < 1 and d > 0 then u = 1; d = d - 1 end
st.oblitPair = (f >= 1 and u >= 1)
return st
end

function Engine.pickByScore(candidates)
if not candidates or #candidates == 0 then return nil end
local best, bestScore = candidates[1].id, candidates[1].score
for i = 2, #candidates do
local c = candidates[i]
if c.score > bestScore then best, bestScore = c.id, c.score end
end
return best
end

function Engine.inEncounter()
--[2026-11-01 污点修复: 客户端缺失正式服 IsEncounterInProgress 时返回 false, 不再挂全局兜底]
if rawInEncounter then return rawInEncounter() and true or false end
--[2026-11-02 熊猫人移植: MoP 5.5.4 客户端没有 IsEncounterInProgress。降级判据:
-- 目标为 BOSS(UnitLevel == -1) 或 处于副本实例 即视为"首领战斗环境", 避免进副本后判定失效]
local boss = UnitExists("target") and UnitLevel("target") == -1
if boss then return true end
if IsInInstance then
local ok, inInstance = pcall(IsInInstance)
if ok and inInstance then return true end
end
return false
end

function Engine.inBossFight()
--[2026-10-19 质检修复G9: 移除IsResting混入, 休息区不应判定为BOSS战]
--[2026-11-02 熊猫人移植: BOSS 等级 -1 为通用判据; 满级 90 的精英首领也纳入]
local boss = UnitExists("target") and (UnitLevel("target") == -1 or UnitLevel("target") > 85)
return Engine.inEncounter() and boss
end

--[2026-11-01 装备自适应系统: 查询玩家属性用于动态调整APL阈值]
--[2026-11-25 修复: 旧版仅 getHastePercent 写 statCache.epoch, 其余属性共用该 epoch 却不写它
-- → 同一帧内 haste 先刷新后, crit/sp/ap/主手速度全部命中缓存返回初值(ap 恒 0 → 战斗贼 AP 门失效).
-- 改为各属性独立 epoch: 每个 getter 只在自己的 epoch 未到当前帧时刷新, 互不干扰.
-- getHastePercent 行为与旧版完全一致(核心四专精不受影响)]
local statCache = { haste = 0, crit = 0, spellPower = 0, attackPower = 0, mainhandSpeed = 0 }
local statEpoch = { haste = 0, crit = 0, spellPower = 0, attackPower = 0, mainhandSpeed = 0 }

function Engine.getHastePercent()
	local now = cacheEpoch
	if statEpoch.haste == now then return statCache.haste end
	local haste = GetHaste and GetHaste() or 0
	statCache.haste = haste or 0
	statEpoch.haste = now
	return statCache.haste
end

function Engine.getCritPercent()
	local now = cacheEpoch
	if statEpoch.crit == now then return statCache.crit end
	local crit = GetCritChance and GetCritChance() or 5
	statCache.crit = crit or 5
	statEpoch.crit = now
	return statCache.crit
end

function Engine.getSpellPower()
	local now = cacheEpoch
	if statEpoch.spellPower == now then return statCache.spellPower end
	local sp = GetSpellBonusDamage and GetSpellBonusDamage(6) or 0
	statCache.spellPower = sp or 0
	statEpoch.spellPower = now
	return statCache.spellPower
end

function Engine.getAttackPower()
	local now = cacheEpoch
	if statEpoch.attackPower == now then return statCache.attackPower end
	local base, posBuff, negBuff = UnitAttackPower("player")
	local ap = (base or 0) + (posBuff or 0) - (negBuff or 0)
	statCache.attackPower = ap
	statEpoch.attackPower = now
	return ap
end

function Engine.getMainhandSpeed()
	local now = cacheEpoch
	if statEpoch.mainhandSpeed == now then return statCache.mainhandSpeed end
	local speed = UnitAttackSpeed("player")
	statCache.mainhandSpeed = speed or 2.0
	statEpoch.mainhandSpeed = now
	return statCache.mainhandSpeed
end

function Engine.getEffectiveGCD(specKey)
	local base = Engine.getGCDBaseForSpec(specKey)
	local haste = Engine.getHastePercent()
	if base == 1.0 then return 1.0 end
	local gcd = base / (1 + haste / 100)
	return math.max(1.0, math.min(base, gcd))
end

function Engine.getAdaptiveThreshold(baseThreshold, scaleFactor)
	scaleFactor = scaleFactor or 1.0
	local haste = Engine.getHastePercent()
	local adjusted = baseThreshold * (1 - haste / 200 * scaleFactor)
	return math.max(0.1, adjusted)
end

function Engine.getGearScore()
	local score = 0
	local count = 0
	for slot = 1, 18 do
		if slot ~= 4 then
			local itemID = GetInventoryItemID("player", slot)
			if itemID then
				local iLevel = select(4, GetItemInfo(itemID))
				if iLevel and type(iLevel) == "number" then
					score = score + iLevel
					count = count + 1
				end
			end
		end
	end
	if count == 0 then return 0 end
	return math.floor(score / count)
end

HuaGuDuo.Engine = Engine
return Engine
