--[[
AuraQuery.lua 花咕朵输出助手 - 光环查询与桥接层
职责:
  1. 提供全局 HGD_* 桥接函数, 供各 APL 模块统一调用 (施法CD/buff查询/距离/AOE计数/饰品CD等)
  2. 提供 HGD_GetUnitBuff / HGD_GetUnitDebuff 多返回值光环查询 (兼容新旧客户端 UnitAura 接口)
加载位置: Engine.lua 之后, 各 APL 之前
]]


HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.AuraQuery then return HuaGuDuo.AuraQuery end

local Engine = HuaGuDuo.Engine
if not Engine then return end
local Expansion = HuaGuDuo.Expansion

--[2026-11-15 熊猫人移植: 现代客户端(含5.5.4)取技能信息/资源成本须走 C_接口, 全局函数可能缺失]
local function GetSpellPowerCostSafe(spellId)
if C_Spell and C_Spell.GetSpellPowerCost then
local ok, info = pcall(C_Spell.GetSpellPowerCost, spellId)
if ok and info then return info end
end
if GetSpellPowerCost then
local ok, info = pcall(GetSpellPowerCost, spellId)
if ok then return info end
end
return nil
end

local UnitBuff = UnitBuff
local UnitDebuff = UnitDebuff
local UnitExists = UnitExists
local GetSpellInfo = GetSpellInfo

--[核心桥接: APL 模块只认 HGD_* 全局, 实际转发到 Engine 内部实现]
HGD_getSpellCD = function(id) return Engine.getSpellCD(id) end

--[2026-11-03 P1 统一CD/锁语义: APL 的 cd() 旧口径是 math.max(0, 剩余CD - 锁剩余),
-- 等价于允许"剩余CD <= 锁剩余 + 排队窗口"就推荐。但客户端判定的真实门槛是
-- max(技能CD剩余, GCD剩余, 读条剩余) <= 排队窗口 才可入队; 且点击瞬间只要
-- 技能CD剩余 > 0 而 GCD 剩余 > 窗口, 就会直接弹"技能还没准备好"(cd fizzle)。
-- 旧口径在 GCD 尾段(0~0.4s)把"CD 还没转好"的技能的 cd 算成 0 -> 推荐它 -> 点击 fizzle。
-- 新语义: 返回"该技能真正可施放/可排队还需多久"。
--   CD 已完全转好(rem<=0) -> 0: 此时点击最多被 GCD/读条静默吞掉, 不会报错, 保留
--   "GCD 中仍显示下一技能"的体验;
--   CD 未转好 -> max(0, CD剩余-锁剩余): 锁转完时技能还剩多少CD, 进入排队窗口就算就绪(4.4口径)。
-- 调用点一律写 X <= win, 语义即"锁转完时还要等这么久才可按键"。按键瞬间实际剩余≈0,
-- 因此任意时刻点击都不会再触发 cd fizzle。
HGD_cdOf = function(id, lock)
local rem = HGD_getSpellCD(id)
if rem == nil then rem = 999 end
if rem <= 0 then return 0 end
lock = tonumber(lock) or 0
if lock < 0 then lock = 0 end
--[2026-11-06 恢复4.4口径: 返回 max(0, rem-lock) = "GCD转完时技能还剩多少CD".
-- 之前写成 max(rem,lock) 会把推荐时机推迟到GCD末尾(GCD剩1.0s时, 技能CD剩0.1s也返回1.0,
-- cd(X)<=win 判定全灭), 导致所有技能都慢半拍. 该口径同样防fizzle: 按键时(rem-lock)≈0]
return math.max(0, rem - lock)
end

--[2026-11-03 P1 名称口径版本: Engine.getSpellCD 对字符串做 <= 0 比较会报错,
-- 而 3.3.5 存在 rank 重映射, 部分技能必须按名称取 CD(免疫 rank 失配)。语义与 HGD_cdOf 完全一致]
--[2026-11-13 性能: 按帧缓存名称CD(与Engine.getSpellCD同生命周期), 避免每次求值都直接调
-- GetSpellCooldown(name). 同一帧内剩余时间差<1帧, 对<=win判定无影响]
local nameCdCache, nameCdEpoch = {}, -1
HGD_cdOfName = function(name, lock)
local epoch = Engine.getCacheEpoch and Engine.getCacheEpoch() or 0
if epoch ~= nameCdEpoch then
nameCdEpoch = epoch
wipe(nameCdCache)
end
local rem = nameCdCache[name]
if rem == nil then
--[2026-11-15 熊猫人移植: 5.5.4 的 GetSpellCooldown 不接受技能名, 先经名称桥解析成ID;
-- 否则名称CD恒为0, 按名称写的爆发/长CD判断会永远"已就绪"]
local start, duration = 0, 0
local id = Engine.resolveIDByName and Engine.resolveIDByName(name) or nil
if type(id) == "number" and id > 0 then
if Expansion and Expansion.GetSpellCooldown then
start, duration = Expansion.GetSpellCooldown(id)
else
start, duration = GetSpellCooldown(id)
end
else
start, duration = GetSpellCooldown(name)
end
rem = 0
if start and start ~= 0 then rem = math.max(0, start + duration - GetTime()) end
nameCdCache[name] = rem
end
if rem <= 0 then return 0 end
lock = tonumber(lock) or 0
if lock < 0 then lock = 0 end
--[2026-11-06 同 HGD_cdOf 恢复4.4口径: max(0, rem-lock)]
return math.max(0, rem - lock)
end
--[2026-11-03 P1 资源门: APL层 affordability 预校验. Engine.canUse 虽已每帧调 IsUsableSpell,
-- 但它只看"点击瞬间"资源; 读条/排队技能到 execAt 时资源可能被前序施法花掉 → power fizzle.
-- APL 在推荐前调用本函数, 资源不足则跳过该行(走下一个优先级或6603兜底), 从源头消除推荐即fizzle.
-- 支持多资源成本(如同时耗法力+材料), 任一不足即返回false; 无成本技能(平砍/姿态)返回true.
-- in-flight 修正: 若玩家正在读条/引导, 该法术资源尚未扣除(客户端在施法成功瞬间扣), APL此时看到的
-- 是"扣前"资源, 直接比较会乐观 → 排队第二发到execAt时第一发已扣资源导致第二发fizzle。
-- 故把正在施法的法术成本从当前资源中预扣, 再判断推荐技能是否负担得起]
HGD_canAfford = function(id)
--[2026-11-16 重编号/不同rank: 客户端对未知ID的 GetSpellPowerCost 返回空 → 资源门被跳过,
-- 推荐出资源不足的技能. 按名称桥解析成本角色已学ID再查(已知ID原样直通)]
id = (Engine.resolveID and Engine.resolveID(id)) or id
local costs = GetSpellPowerCostSafe(id)
if not costs or #costs == 0 then return true end
-- 预扣正在施法/引导的法术成本(它在execAt才扣, APL看到的是扣前值)
local inflightCost = 0
local inflightType
--[2026-11-04 修复: UnitCastingInfo/UnitChannelInfo 第8返回值是 notInterruptible(布尔),
-- 法术ID在第9个返回值(读条/引导一致); 旧代码取错位置导致 castId>0 数字比布尔报错]
local castName, _, _, _, _, _, _, _, castId = UnitCastingInfo("player")
if not castName then castName, _, _, _, _, _, _, _, castId = UnitChannelInfo("player") end
if castId and type(castId) == "number" and castId > 0 then
local ic = GetSpellPowerCostSafe(castId)
if ic and #ic > 0 then inflightCost = ic[1].cost or 0; inflightType = ic[1].type end
end
for _, c in ipairs(costs) do
local need = c.cost or 0
if need > 0 then
local ptype = c.type or 0
local cur = UnitPower("player", ptype) or 0
if ptype == inflightType then cur = cur - inflightCost end
if cur < need then return false end
end
end
return true
end
HGD_getBuff = function(unit, id, filter)
local name, _, count, _, duration, expirationTime = HGD_GetUnitBuff(unit, id, filter)
if name then
count = tonumber(count) or 1
if count <= 0 then count = 1 end
if duration and duration > 0 and expirationTime and expirationTime > 1 then
--[2026-10-19 质检修复G8: 桥接剩余时间补负值钳制, 与Engine.findAura行为一致]
return math.max(0, expirationTime - GetTime()), count
else
return 999, count
end
end
return 0, 0
end
HGD_getDebuff = function(unit, id, filter)
local name, _, count, _, duration, expirationTime = HGD_GetUnitDebuff(unit, id, filter)
if name then
count = tonumber(count) or 1
if count <= 0 then count = 1 end
if duration and duration > 0 and expirationTime and expirationTime > 1 then
--[2026-10-19 质检修复G8: 桥接剩余时间补负值钳制, 与Engine.findAura行为一致]
return math.max(0, expirationTime - GetTime()), count
else
return 999, count
end
end
return 0, 0
end
HGD_getTargetDeadTime = function(pct) return Engine.getTargetDeadTime(pct) end
HGD_getItemCD = function(id) return Engine.getItemCD(id) end
HGD_getRange = function(unit) return Engine.getRange(unit) end
HGD_getAOECount = function(range) return Engine.getAOECount(range) end
HGD_hasSeal = function(unit) return Engine.hasSeal(unit) end
HGD_pickSeal = function() return Engine.pickSeal() end
HGD_getGCD = function() return Engine.getGCD() end

--[光环查询核心: 按技能名/ID遍历单位光环, 命中后原样返回该条目完整多返回值
-- 必须返回多返回值而不能只取name: 下游 HGD_getBuff 依赖 count/duration/expirationTime]
local UnitAura = UnitAura
if UnitAura == nil then
-- 新客户端(C_接口)兼容: 旧签名不存在时按索引解包aura数据
--[2026-11-15 熊猫人移植: 5.5.4 走 C_UnitAuras; AuraUtil.UnpackAuraData 缺失时按字段手工拼元组,
-- 避免"取不到光环→所有buff判定失效"的整链失效]
local Unpack = AuraUtil and AuraUtil.UnpackAuraData
UnitAura = function(unitToken, index, filter)
if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return nil end
local ok, auraData = pcall(C_UnitAuras.GetAuraDataByIndex, unitToken, index, filter)
if not ok or not auraData then
return nil
end
if Unpack then return Unpack(auraData) end
return auraData.name, auraData.icon, auraData.applications or auraData.charges,
auraData.dispelName, auraData.duration, auraData.expirationTime,
auraData.sourceUnit, auraData.isStealable, auraData.nameplateShowPersonal, auraData.spellId
end
end

--[2026-11-05 性能修复(周期性卡顿/鼠标顿挫): 原实现对每次查询都从 index=1 线性扫描 UnitAura,
-- 且命中后再调用一次 UnitAura 取完整元组。各 APL 单帧内调用 HGD_getBuff/HGD_GetUnitBuff 数十次,
-- 推荐每帧求值 -> 每秒数千次 UnitAura 调用 + 大量返回值解包, 是掉帧主因之一。
-- 现改为"按 (unit, filter) 的单帧索引缓存": 同一帧内首次查询做一次扫描, 建立 名称->元组 / ID->元组
-- 两张索引(均取首个命中, 与原线性扫描的"首个匹配即返回"语义完全一致), 后续查询直接查表。
-- 缓存分片键 = Engine.getCacheEpoch()(每次 updateRecommend 的 beginFrame 自增) + 光环世代号
-- (UNIT_AURA 失效时自增), 保证不会跨帧读到旧光环; 另加 0.2s 墙钟兜底(插件关闭时 beginFrame 不跑,
-- UI 侧直接调用也能刷新)。]
local AURA_INDEX_TTL = 0.2
local auraIndex = {}   -- [unit][filter or false] = { epoch, gen, t, byId, byName, rec }
--[2026-11-16 光环ID->名称memo: 供"APL原ID查不到光环时按名称兜底"使用(名称稳定, 无需失效)]
local auraNameMemo = {}

--[过滤器串归一化memo: 调用点用的都是固定字面量, 缓存后每次查询零字符串拼接开销]
local normFilterCache = {}
local function normFilter(filter)
if not filter then return nil end
local c = normFilterCache[filter]
if c then return c end
local f = filter
if not f:upper():find("FUL") then f = f.."|HELPFUL" end
normFilterCache[filter] = f
return f
end
local buffFilterCache, debuffFilterCache = {}, {}
local function buffFilter(filter)
if not filter then return "HELPFUL" end
local c = buffFilterCache[filter]
if c then return c end
c = filter.."|HELPFUL"
buffFilterCache[filter] = c
return c
end
local function debuffFilter(filter)
if not filter then return "HARMFUL" end
local c = debuffFilterCache[filter]
if c then return c end
c = filter.."|HARMFUL"
debuffFilterCache[filter] = c
return c
end

local function buildAuraIndex(unit, filter)
local u = auraIndex[unit]
if not u then u = {} auraIndex[unit] = u end
local key = filter or false
local c = u[key]
if not c then
c = { byId = {}, byName = {}, rec = {} }
u[key] = c
end
local epoch = Engine.getCacheEpoch and Engine.getCacheEpoch() or 0
local gen = (Engine.getAuraGen and Engine.getAuraGen()) or 0
local now = GetTime()
--[player/target/targettarget 的光环变化都有 UNIT_AURA 事件(见 Executor.stateEvt/auraFrame),
-- 事件会自增 auraGen, 因此这三个单位可以跨帧复用索引; 其它单位(focus/pet/mouseover等)
-- 没有事件保证, 仍按帧世代号(epoch)每帧重建, 保证数据与逐次扫描完全等价]
local eventCovered = (unit == "player" or unit == "target" or unit == "targettarget")
if c.gen == gen and (eventCovered or c.epoch == epoch) and (now - c.t) <= AURA_INDEX_TTL then return c end
c.epoch, c.gen, c.t = epoch, gen, now
wipe(c.byId)
wipe(c.byName)
local recs = c.rec
local i = 1
while i <= 255 do
--[retail 15值布局: #1名 #3层数 #5时长 #6到期 #7来源 #10技能ID; 全部原样留存,
-- 命中时按原返回值个数回吐, 下游解包口径不变]
local a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, a15 = UnitAura(unit, i, filter)
--[与原实现一致: 遇到空位即结束扫描(后面的索引不再视为存在)]
if not a1 then break end
local r = recs[i]
if not r then r = {} recs[i] = r end
r[1], r[2], r[3], r[4], r[5] = a1, a2, a3, a4, a5
r[6], r[7], r[8], r[9], r[10] = a6, a7, a8, a9, a10
r[11], r[12], r[13], r[14], r[15] = a11, a12, a13, a14, a15
--[首个命中优先: 仅在该键尚未登记时写入, 与线性扫描顺序语义一致]
if not c.byName[a1] then c.byName[a1] = r end
if type(a10) == "number" and not c.byId[a10] then c.byId[a10] = r end
i = i + 1
end
return c
end

local HGD_GetUnitAura = function(unit, spell, filter)
if not spell then return end
filter = normFilter(filter)
local c = buildAuraIndex(unit, filter)
local r
if type(spell) == "number" then
r = c.byId[spell]
--[2026-11-16 重编号/不同rank光环(与直投校验同一类ID问题): 角色身上挂的光环ID可能是同一技能的
-- "已学ID", 只按APL原ID查会漏 → APL误判"没上DOT"反复补. 未命中时先按名称桥解析已学ID再查,
-- 仍不中则按技能名匹配(与Engine.findAura同口径); 仅未命中才走兜底, 命中路径零开销]
if not r and Engine.resolveID then
local rid = Engine.resolveID(spell)
if rid and rid ~= spell then r = c.byId[rid] end
if not r then
local nm = auraNameMemo[spell]
if nm == nil then
nm = GetSpellInfo(spell) or false
auraNameMemo[spell] = nm
end
if nm then r = c.byName[nm] end
end
end
else
r = c.byName[spell]
--[兼容: 以字符串形式传入的数字ID也按ID匹配(原实现是 spell==spellId 数值比较, 此类调用原本不命中;
-- 这里只在名称未命中时兜底, 不改变既有字符串名称调用结果)]
if not r then
local num = tonumber(spell)
if num then r = c.byId[num] end
end
end
if not r then return end
return r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9], r[10], r[11], r[12], r[13], r[14], r[15]
end

function HGD_GetUnitBuff(unit, spell, filter)
return HGD_GetUnitAura(unit, spell, buffFilter(filter))
end

function HGD_GetUnitDebuff(unit, spell, filter)
return HGD_GetUnitAura(unit, spell, debuffFilter(filter))
end

--[瞬发判定: 读条时间0或缺失视为瞬发]
--[2026-11-18 重编号/不同rank: 先按名称桥解析成已学ID再取读条时间; 原ID在本端DBC缺失时
-- 取不到读条时间, 会把这个技能误判成瞬发(读条预读/GCD尾段换显/移动熔断都会跟着错)]
HGD_isInstantCast = function(spellID)
if not spellID or spellID <= 0 then return true end
local rid = (Engine.resolveID and Engine.resolveID(spellID)) or spellID
--[2026-11-15 熊猫人移植: 技能信息走适配层(C_Spell.GetSpellInfo 返回table, 全局可能缺失)]
local castTime
if Expansion and Expansion.GetCastTime then
castTime = Expansion.GetCastTime(rid)
else
local _, _, _, ct = GetSpellInfo(rid)
castTime = ct
end
if not castTime or castTime == 0 then return true end
return false
end

HuaGuDuo.AuraQuery = true
return HuaGuDuo.AuraQuery
