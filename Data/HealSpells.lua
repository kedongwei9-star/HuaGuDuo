--[[ Data/HealSpells.lua 治疗技能表（按 flavor 分键）

职责:
  1. 保存"哪些技能算治疗"的 ID 表, 按客户端分键(TITAN/MOP/TBC/VANILLA);
  2. 加载期把本端那张表逐条登记进 Core/Engine.lua 的 healSpells —— 引擎的
     COMBAT_LOG_EVENT_UNFILTERED 监听只认登记过的 ID, 未登记则 isTargetBeingHealed 恒 false;
  3. 只做数据与登记, 不含任何判定逻辑, 不写 _G, 不改变推荐序列。

为什么从 Core/Engine.lua 迁出:
  原表是 24 个 WotLK rank 硬编码在引擎里, 且 registerHealSpell 全仓零调用,
  于是 TBC 五个治疗专精的 isTargetBeingHealed 恒 false(重复治疗/顶掉大治疗)。
  版本差异只写在数据/兼容层, 不散落进业务文件 —— 引擎不再持有任何端专属 ID。

登记来源(逐条可回溯):
  · TITAN: 原 Core/Engine.lua 的 HEAL_SPELL_BASE 24 条, 逐字迁移, 保持泰坦行为不变;
  · MOP  : 熊猫人治疗 APL 尚未调用 isTargetBeingHealed, 本表沿用泰坦 24 条以保持行为不变;
           端专属 ID 表属下一项(A05), 不用空表充数;
  · TBC  : 由 APL/tbc/ 五个治疗专精的 Spell 表 + ActionList/治疗行反推, 逐条注明 文件:行;
  · VANILLA: 经典旧世池内没有治疗专精 APL, 空表(不登记、不报错)。

注意: 盾/吸收类(真言术:盾、大地之盾)与原泰坦表口径一致, 计入 "正在被治疗";
      增益/驱散/回蓝(韧、祝福、智慧圣印、驱散魔法、激活、法力之潮等)不计入。
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.HealSpells then return HuaGuDuo.HealSpells end

local Engine = HuaGuDuo.Engine

--[泰坦 3.80.2: 原 Core/Engine.lua HEAL_SPELL_BASE, 24 条, 顺序与数值一字未改]
local TITAN = {
	48441, 53251, 18562, 50464, 48443, 48378, 48451,
	48782, 48785, 53563,
	55459, 49284, 61301, 16188,
	48066, 53007, 48071, 48113, 48174, 48078, 48069, 48073, 48072, 47788,
}

--[熊猫人: 治疗 APL 暂未接 isTargetBeingHealed, 沿用泰坦表保持"行为不变"(A01 回归要求)。
-- 不伪造端专属 ID: A05(共享层端专属 ID 表)落地后再按 APL/mop 的真实法术重写]
local MOP = {
	48441, 53251, 18562, 50464, 48443, 48378, 48451,
	48782, 48785, 53563,
	55459, 49284, 61301, 16188,
	48066, 53007, 48071, 48113, 48174, 48078, 48069, 48073, 48072, 47788,
}

--[燃烧远征 2.5.6: 五个治疗专精实际会施放的治疗技能, 全部来自 APL/tbc 的治疗行]
local TBC = {
	-- 戒律牧 APL/tbc/APL_DiscPriest.lua: Spell 表 40-48, ActionList 105-111, 自施宏 125/127, pickHeal 249-288
	25218, -- 真言术：盾 r12      Spell:40  行动行 105 / pickHeal 253-255
	25222, -- 恢复               Spell:41  行动行 106 / pickHeal 258-260
	25235, -- 快速治疗           Spell:42  行动行 107 / pickHeal 273-275
	25213, -- 强效治疗术 r7      Spell:43  行动行 108 / pickGreaterHeal 236-237
	10963, -- 强效治疗术 r2 降级 Spell:44  行动行 109 / pickGreaterHeal 233-234
	2060,  -- 强效治疗术 r1 降级 Spell:45  行动行 110 / pickGreaterHeal 226-227
	32546, -- 联结治疗           Spell:46  行动行 111 / pickHeal 263-265
	25331, -- 神圣新星 r7        Spell:47  自施宏 127  / 神圣新星行 309-312
	25308, -- 治疗祷言           Spell:48  自施宏 125  / pickHeal 283-285
	-- 神圣牧 APL/tbc/APL_HolyPriest.lua: Spell 表 41-51, ActionList 106-116, 自施宏 126-129
	34866, -- 治疗之环           Spell:49  行动行 113
	33076, -- 愈合祷言           Spell:50  行动行 112
	25437, -- 绝望祷言           Spell:51  自施宏 127
	-- 神圣骑 APL/tbc/APL_HolyPaladin.lua: Spell 表 38-43, ActionList 90-95
	27136, -- 圣光术 r11         Spell:38  行动行 90 / pickHeal 212-217
	25292, -- 圣光术 r9 降级     Spell:39  行动行 91 / 降级选择 212-215
	27137, -- 圣光闪现 r7        Spell:40  行动行 92 / pickHeal 219-223
	19943, -- 圣光闪现 r6 降级   Spell:41  行动行 93 / 降级选择 219-221
	33072, -- 神圣震击 r5        Spell:42  行动行 94 / pickHeal 209-210
	27154, -- 圣疗术             Spell:43  行动行 95 / pickHeal 202-203
	-- 恢复德 APL/tbc/APL_RestoDruid.lua: Spell 表 37-43, ActionList 90-94, 自施宏 107, pickHeal 202-245
	26979, -- 治疗之触           Spell:37  行动行 90 / pickHeal 237-239
	26982, -- 回春术             Spell:38  行动行 91 / pickHeal 225-228
	26980, -- 愈合               Spell:39  行动行 92 / pickHeal 231-234
	33763, -- 生命绽放           Spell:40  行动行 93 / pickHeal 218-222
	18562, -- 迅捷治愈           Spell:41  行动行 94 / pickHeal 210-213
	26983, -- 宁静               Spell:43  自施宏 107 / pickHeal 242-244
	-- 恢复萨 APL/tbc/APL_RestoShaman.lua: Spell 表 35-41, ActionList 90-95, 自施宏 108
	25396, -- 治疗波 r12         Spell:35  行动行 90 / pickHeal 211-215
	10396, -- 治疗波 r8 降级     Spell:36  行动行 91 / 低蓝降级 212-213
	25420, -- 次级治疗波 r7      Spell:37  行动行 92 / pickHeal 217-221
	10468, -- 次级治疗波 r6 降级 Spell:38  行动行 93 / 低蓝降级 218-219
	25423, -- 治疗链 r5          Spell:39  行动行 94 / pickHeal 206-209
	32594, -- 大地之盾           Spell:40  行动行 95 / 坦克护盾 236-239
	25567, -- 治疗之泉图腾       Spell:41  自施宏 108
}

--[经典旧世 1.15.9: APL/vanilla 只有 DPS 专精, 没有治疗推荐链路 → 空表(不登记, 不报错)]
local VANILLA = {}

local BY_FLAVOR = { TITAN = TITAN, MOP = MOP, TBC = TBC, VANILLA = VANILLA }
--[键名统一按 Compat.Flavor 的大写口径(TITAN/MOP/TBC/VANILLA); 调用方传小写(titan/mop/tbc/vanilla)
--也接受, 避免本表与 TOC/文档里的写法不一致时静默落到兜底]
local function keyOf(flavor)
	if type(flavor) ~= "string" then return nil end
	local up = flavor:upper()
	if BY_FLAVOR[up] then return up end
	return nil
end

local M = {
	BY_FLAVOR = BY_FLAVOR,
	--[未识别客户端沿用拉动加载器同一口径(泰坦池), 便于与 APLLoader.PoolName 对账]
	FALLBACK = "TITAN",
	lastFlavor = nil,
	lastCount = 0,
}
HuaGuDuo.HealSpells = M

-- 某 flavor 的治疗表; 未知 flavor 走兜底键(只读, 不要就地修改)
function M.ForFlavor(flavor)
	return BY_FLAVOR[keyOf(flavor) or M.FALLBACK]
end

function M.Count(flavor)
	local t = M.ForFlavor(flavor)
	return t and #t or 0
end

-- 把某 flavor 的表登记进引擎; 返回 登记条数, 实际采用的 flavor
function M.Register(flavor)
	local use = keyOf(flavor) or M.FALLBACK
	local list = BY_FLAVOR[use]
	local n = 0
	if Engine and Engine.registerHealSpell and list then
		for i = 1, #list do
			Engine.registerHealSpell(list[i])
			n = n + 1
		end
	end
	M.lastFlavor, M.lastCount = use, n
	return n, use
end

-- 加载期入口: 按本端 flavor 登记(未知客户端按兜底键, 与 APL 池兜底一致)
function M.RegisterCurrent()
	local Compat = HuaGuDuo.Compat
	local flavor = Compat and Compat.Flavor or nil
	return M.Register(flavor)
end

M.RegisterCurrent()
return M
