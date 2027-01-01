--[[
Core/Feedback.lua  实机一键采集（/hgd feedback | /hgd fb）

用途: 把"当前专精这段时间的推荐/施放/光环/资源/目标/战斗/专精/载具/HUD"记成一段纯文本,
      停止后交给设置页预览窗（EditBox 选中 + 用户 Ctrl+C）。给作者排查"为什么推荐这个/为什么没打出去"
      提供一份可粘贴的现场快照。

边界（与 DESIGN.md 一致）:
  - 只读消费: 不模拟点击、不自动施法、不自动选目标、不改 APL/Engine/Executor 决策;
  - 推荐通道复用 Executor 既有但从未赋值的观测挂钩 HuaGuDuo.Trace（只在它为 nil 时占用, 停止只清自己的）;
  - 不订阅任何事件直到用户点"开始采集"; 停止即销毁自建帧并复原 Trace（关闭态零帧零开销）;
  - 隐私: 不写玩家名/服务器/队友名; UnitName 取一次只用于把名字替换成 <me>/<target>;
  - 不写 SavedVariables（唯一例外: 连 EditBox 都不可用时, 落到 HuaGuDuoDB.feedbackExport 供退出游戏后取文件）;
  - 剪贴板: 四端都没有可核实的写剪贴板接口, 因此任何路径都不打印"已复制", 只报通道。

数据格式: 首行 HGD-FB 头 + 单行一条 k=v 事件 + 末行 X 汇总, 全文 ≤ FB.MAX_CHARS(48000),
按 FB.SEG_CHARS(4000) 切段; 超预算时整行丢头、只保留最近窗口, 头部 truncated=1 且 kept_from=窗口起点(相对秒)。
]]
local HuaGuDuo = HuaGuDuo
if type(HuaGuDuo) ~= "table" then return end
if HuaGuDuo.Feedback then return HuaGuDuo.Feedback end
local Compat = HuaGuDuo.Compat

local FB = {}
HuaGuDuo.Feedback = FB

FB.VERSION = 1          -- schema 版本（头部 v=）
FB.MAX_CHARS = 48000    -- 全文硬上限（含头/尾行）: 覆盖 120 s 真实战斗(~34k 字符), 再长只保留尾部窗口
FB.SEG_CHARS = 4000     -- 单段上限（EditBox 安全值，老客户端也能整段选中）
FB.SEG_CHARS = 4000     -- 单段上限（规避老客户端 EditBox 字符上限）
--[录制上限(三者必须互相自洽: 环形缓冲先兜住, 聚合上限只做兜底, 不允许在 120 s 前触发).
-- 每类环形上限合计 1040 条, 单条成本 ≈40+名字(≤40)+mods(≤120) → 满配保留成本上界 ≈72k 字符,
-- 因此 MAX_BYTES=80000 只会在"名字/mods 异常长"时兜底; MAX_EVENTS=1200 高于 1040, 同样只兜底.
-- 结论: 正常战斗里时长(600 s)才是唯一可达上限; 120 s 战斗必然不会被条数/字节提前掐断]
FB.MAX_SECONDS = 600    -- 单次录制最长 10 分钟
FB.MAX_EVENTS = 1200    -- 事件条数兜底(高于每类环形上限合计 1040)
FB.MAX_BYTES = 80000    -- 保留集成本兜底(高于满配理论上界 ≈72k)
FB.OWNER = "HuaGuDuo.Feedback"

-- ============================================================
-- §1 缓冲与上限
-- 每类事件按 DESIGN.md §7 的额度做环形缓冲：超限丢同类最旧一条并 drop+1。
-- ============================================================
local CAP = { R = 300, C = 200, A = 200, P = 120, T = 120, E = 40, S = 20, V = 20, H = 20 }
local FIELD_ORDER = {
	R = { "id", "name", "row", "src", "gcd" },
	C = { "id", "name", "st" },
	A = { "u", "name", "kind", "st", "rem" },
	P = { "pt", "cur", "max", "pct" },
	T = { "ex", "lvl", "cls", "hp", "dist" },
	E = { "st", "enc" },
	S = { "from", "to", "apl" },
	V = { "in", "via", "paused" },
	H = { "shown", "dens", "role", "susp", "mods" },
}
local NAME_BYTES = 40
local DENS_TAG = { minimal = "min", standard = "std", assist = "aux" }
--[与 Core/Executor.lua 的 BURST_PLACEHOLDER_IDS 同口径(此处只用于给 R 行打 src, 不参与决策)]
local BURST_IDS = {
	[9999993] = true, [9999994] = true, [9999996] = true,
	[9999997] = true, [9999998] = true, [9999999] = true,
}

local state = {
	active = false,
	t0 = 0,
	acc = 0,
	seq = 0,
	drop = 0,
	events = {},
	counts = {},
	frames = nil,
	sink = nil,
	rec = "trace",
	checked = false,
	spec = nil,
	vehicle = false,
	hudSig = nil,
	playerName = nil,
	targetName = nil,
	result = nil,
	segIndex = 1,
	clip = "editbox",
}
local auraPrev = {}

-- ============================================================
-- §2 字符串与隐私
-- ============================================================
-- 单行化(换行/竖线会破坏 k=v|行), 并按字节截断且不切断 UTF-8 多字节序列
local function clipText(s, maxBytes)
	if type(s) ~= "string" then return "" end
	s = s:gsub("[\r\n|]", " ")
	if maxBytes and #s > maxBytes then
		local cut = maxBytes
		while cut > 1 do
			local b = s:byte(cut + 1)
			if b and b >= 0x80 and b < 0xC0 then cut = cut - 1 else break end
		end
		s = s:sub(1, cut)
	end
	return s
end

local function plainReplace(s, needle, repl)
	if type(needle) ~= "string" or needle == "" or type(s) ~= "string" then return s end
	local out, i = {}, 1
	while true do
		local a, b = s:find(needle, i, true)
		if not a then
			out[#out + 1] = s:sub(i)
			break
		end
		out[#out + 1] = s:sub(i, a - 1)
		out[#out + 1] = repl
		i = b + 1
	end
	return table.concat(out)
end

--[服务器名有两种常见形态: 客户端原样(可能带空格, 如 "Area 52")与归一化去空格("Area52").
-- UnitName 第二返回值在部分客户端已是去空格形态, 只按它剔除会漏掉导入方案名里的带空格写法;
-- 因此把 UnitName 第二返回值 / GetRealmName() / GetNormalizedRealmName() 的**原始值 + 去空格值**
-- 都收进剔除集, 并按长度从长到短替换(先整串再去空格, 避免半截残留)]
local function realmVariants()
	local out, seen = {}, {}
	local function add(v)
		if type(v) ~= "string" or v == "" then return end
		local stripped = v:gsub("%s+", "")
		local cands = { v, stripped }
		for i = 1, #cands do
			local s = cands[i]
			if s ~= "" and not seen[s] then
				seen[s] = true
				out[#out + 1] = s
			end
		end
	end
	if type(UnitName) == "function" then
		local ok, _, realm = pcall(UnitName, "player")
		if ok then add(realm) end
	end
	if type(GetRealmName) == "function" then
		local ok, r = pcall(GetRealmName)
		if ok then add(r) end
	end
	if type(GetNormalizedRealmName) == "function" then
		local ok, r = pcall(GetNormalizedRealmName)
		if ok then add(r) end
	end
	table.sort(out, function(a, b) return #a > #b end)
	return out
end

--[隐私唯一出口: 名字类字段在序列化时统一走这里。
-- 角色名/服务器名只在录制开始时取一次, 只参与剔除, 自身绝不进缓冲。
-- 头部字段(尤其 specname= 导入方案名)也必须过这里: 导入方案常带"角色名-服务器"后缀]
local function scrub(v)
	if type(v) ~= "string" then return v end
	v = clipText(v, 240)
	if state.playerName then v = plainReplace(v, state.playerName, "<me>") end
	if state.targetName then v = plainReplace(v, state.targetName, "<target>") end
	if state.realms then
		for i = 1, #state.realms do v = plainReplace(v, state.realms[i], "<realm>") end
	end
	return v
end

-- 技能/光环名等在写入缓冲区时就截断, 避免长宏文本占满预算
local function nameOf(v)
	if type(v) ~= "string" then return nil end
	v = clipText(v, NAME_BYTES)
	if v == "" then return nil end
	return v
end

-- ============================================================
-- §3 会话元信息（专精 / APL 来源 / 版本）
-- ============================================================
local function specKey()
	local APL = HuaGuDuo.APL
	local k = APL and APL.key
	if type(k) ~= "string" or k == "" then return nil end
	return k
end

local function aplKind()
	local k = specKey()
	if not k then return "none" end
	local db = _G.HuaGuDuoDB
	local sel = type(db) == "table" and type(db.selectedAPL) == "table" and db.selectedAPL[k]
	return sel and "imported" or "builtin"
end

local function inVehicle()
	if type(Compat.InVehicle) ~= "function" then return false, nil end
	local ok, v, via = pcall(Compat.InVehicle, "player")
	if ok and v then return true, via end
	return false, via
end

local function encounterFlag()
	local E = HuaGuDuo.Engine
	if E and type(E.inEncounter) == "function" then
		local ok, v = pcall(E.inEncounter)
		if ok and v then return 1 end
	end
	return 0
end

-- ============================================================
-- §4 录制缓冲
-- ============================================================
local function rel()
	local t = GetTime() - state.t0
	if t < 0 then t = 0 end
	return t
end

local function push(tag, fields)
	if not state.active then return false end
	local cap = CAP[tag] or 50
	local n = (state.counts[tag] or 0) + 1
	if n > cap then
		-- 丢同类最旧一条, 同时把它的成本从保留集里扣掉(否则预算会被已丢事件虚占, 提前 trigger limit)
		for i = 1, #state.events do
			local old = state.events[i]
			if old.tag == tag then
				table.remove(state.events, i)
				if old.cost then state.cost = (state.cost or 0) - old.cost end
				break
			end
		end
		state.drop = state.drop + 1
		n = n - 1
	end
	state.counts[tag] = n
	state.seq = state.seq + 1
	-- 保留集成本估算: 固定行开销 + 名字长度 + mods 长度(与 formatEvent 的输出量同量级)
	local cost = 40
	if type(fields.name) == "string" then cost = cost + #fields.name end
	if type(fields.mods) == "string" then cost = cost + #fields.mods end
	state.cost = (state.cost or 0) + cost
	state.events[#state.events + 1] = { tag = tag, t = rel(), f = fields, cost = cost }
	return true
end
--[审计/测试口: 与各事件处理器同一个写入函数, 保证"断言的就是真实路径"]
function FB.add(tag, fields)
	if type(tag) ~= "string" or type(FIELD_ORDER[tag]) ~= "table" or type(fields) ~= "table" then
		return false
	end
	return push(tag, fields)
end

-- R 频控: 10 条/秒 + 同 id 250ms 去重
local function takeRecWindow()
	local nowT = GetTime()
	if nowT - (state.recWin or 0) >= 1 then
		state.recWin, state.recWinN = nowT, 0
	end
	if (state.recWinN or 0) >= 10 then return false end
	state.recWinN = (state.recWinN or 0) + 1
	return true
end

local function srcOf(id)
	if id == 6603 then return "auto" end
	if id < 0 or id >= 8000000 or BURST_IDS[id] then return "burst" end
	local ex = HuaGuDuo.Executor
	if not (ex and ex._displayPos) then return "fallback" end
	return "apl"
end

local function gcdMs()
	local E = HuaGuDuo.Engine
	if not (E and type(E.getGCD) == "function") then return 0 end
	local ok, v = pcall(E.getGCD)
	if ok and tonumber(v) then return math.floor(tonumber(v) * 1000 + 0.5) end
	return 0
end

local function recordR(id)
	id = tonumber(id)
	if not id then return false end
	local nowT = GetTime()
	if id == state.lastRID and (nowT - (state.lastRAt or 0)) < 0.25 then return false end
	if not takeRecWindow() then return false end
	state.lastRID, state.lastRAt = id, nowT
	local ex = HuaGuDuo.Executor
	local row = (ex and tonumber(ex._displayPos)) or 0
	local nm
	if ex and ex.lastSpellID == id then nm = ex.lastMacro end
	if type(nm) ~= "string" or nm == "" then nm = Compat.SpellName(id) end
	return push("R", { id = id, name = nameOf(nm) or "-", row = row, src = srcOf(id), gcd = gcdMs() })
end

local function recordC(id, st)
	id = tonumber(id) or 0
	local nm
	if id > 0 then nm = Compat.SpellName(id) end
	return push("C", { id = id, name = nameOf(nm) or "-", st = st or "unknown" })
end

-- ============================================================
-- §5 光环（1 事件 1 扫描；只写"层数或剩余秒变了"的条目）
-- ============================================================
local function takeAuraWindow()
	local nowT = GetTime()
	if nowT - (state.auraWin or 0) >= 1 then
		state.auraWin, state.auraWinN = nowT, 0
	end
	if (state.auraWinN or 0) >= 20 then return false end
	state.auraWinN = (state.auraWinN or 0) + 1
	return true
end

local function scanAuras(unit, primeOnly)
	if not state.active then return end
	if type(Compat.AuraScan) ~= "function" then return end
	local prev = auraPrev[unit]
	if not prev then prev = {}; auraPrev[unit] = prev end
	for k = 1, 2 do
		local isDebuff = (k == 2)
		local kind = isDebuff and "debuff" or "buff"
		local slot = prev[kind]
		if not slot then slot = {}; prev[kind] = slot end
		local seen = {}
		for i = 1, 40 do
			local ok, name, _, count, _, duration, exp =
				pcall(Compat.AuraScan, unit, i, isDebuff)
			if not ok or not name then break end
			local rem = -1
			duration, exp = tonumber(duration), tonumber(exp)
			if exp and exp > 0 and duration and duration > 0 then
				rem = exp - GetTime()
				if rem < 0 then rem = 0 end
				rem = math.floor(rem * 10 + 0.5) / 10
			end
			count = tonumber(count) or 1
			if count <= 0 then count = 1 end
			seen[name] = true
			local old = slot[name]
			if not old or old.st ~= count or old.rem ~= rem then
				if primeOnly then
					slot[name] = { st = count, rem = rem }
				elseif takeAuraWindow() then
					slot[name] = { st = count, rem = rem }
					push("A", { u = unit, name = nameOf(name), kind = kind, st = count, rem = rem })
				end
			end
		end
		for name in pairs(slot) do
			if not seen[name] then
				if primeOnly then
					slot[name] = nil
				elseif takeAuraWindow() then
					slot[name] = nil
					push("A", { u = unit, name = nameOf(name), kind = kind, st = 0, rem = 0 })
				end
			end
		end
	end
end

-- ============================================================
-- §6 1 Hz 采样（资源 / 目标 / HUD）
-- ============================================================
local function samplePower()
	local cur = 0
	local maxP = 0
	local pt = 0
	local ok1, c = pcall(UnitPower, "player")
	if ok1 then cur = tonumber(c) or 0 end
	local ok2, m = pcall(UnitPowerMax, "player")
	if ok2 then maxP = tonumber(m) or 0 end
	local ok3, t = pcall(UnitPowerType, "player")
	if ok3 then pt = tonumber(t) or 0 end
	local pct = 0
	if maxP > 0 then pct = math.floor(cur / maxP * 100 + 0.5) end
	push("P", { pt = pt, cur = cur, max = maxP, pct = pct })
end

-- 目标只写分桶（等级/分类/血量百分比/距离档），绝不写名字/GUID
local function targetBucket()
	local exists = false
	if type(UnitExists) == "function" then
		local ok, v = pcall(UnitExists, "target")
		exists = (ok and v) and true or false
	end
	if not exists then return { ex = 0 }, false end
	local lvl = 0
	if type(UnitLevel) == "function" then
		local ok, v = pcall(UnitLevel, "target")
		if ok then lvl = tonumber(v) or 0 end
	end
	local cls = "normal"
	if type(UnitIsPlayer) == "function" then
		local ok, v = pcall(UnitIsPlayer, "target")
		if ok and v then cls = "player" end
	end
	if type(UnitClassification) == "function" then
		local ok, v = pcall(UnitClassification, "target")
		if ok then
			if v == "worldboss" then
				cls, lvl = "boss", -1
			elseif (v == "elite" or v == "rareelite" or v == "rare") and cls ~= "player" then
				cls = "elite"
			end
		end
	end
	if lvl == -1 then cls = "boss" end
	local hp = 0
	local E = HuaGuDuo.Engine
	if E and type(E.targetHpPct) == "function" then
		local ok, v = pcall(E.targetHpPct, "target")
		if ok then hp = tonumber(v) or 0 end
	end
	hp = math.floor(hp * 10 + 0.5) / 10
	local dist = 9
	if type(Compat.Range) == "function" then
		local ok, d = pcall(Compat.Range, "target")
		if ok then
			d = tonumber(d) or 999
			if d == 10 then dist = 0
			elseif d == 11 then dist = 1
			elseif d == 28 then dist = 2
			elseif d == 30 then dist = 3 end
		end
	end
	return { ex = 1, lvl = lvl, cls = cls, hp = hp, dist = dist }, true
end

local function hudSignature()
	local HM = HuaGuDuo.HudManager
	local shown = 0
	if HM and type(HM.hudShown) == "function" then
		local ok, v = pcall(HM.hudShown)
		if ok and v then shown = 1 end
	end
	local densName = "standard"
	if HM and type(HM.density) == "function" then
		local ok, v = pcall(HM.density)
		if ok and type(v) == "string" then densName = v end
	end
	local role = "none"
	local HL = HuaGuDuo.HudLayout
	if HL and type(HL.state) == "function" then
		local ok, st = pcall(HL.state)
		if ok and type(st) == "table" then
			if st.role == "healer" then role = "healer"
			elseif st.role == "tank" then role = "tank"
			elseif st.role == "ranged" or st.role == "melee" then role = "dps" end
		end
	end
	local susp = 0
	if HM and type(HM.isSuspended) == "function" then
		local ok, v = pcall(HM.isSuspended)
		if ok and v then susp = 1 end
	end
	local offs = {}
	local db = _G.HuaGuDuoDB
	local g = type(db) == "table" and type(db.hudModules) == "table" and db.hudModules["*"]
	if type(g) == "table" then
		for id, v in pairs(g) do
			if v == false and #offs < 8 then offs[#offs + 1] = tostring(id) end
		end
		table.sort(offs)
	end
	return {
		shown = shown,
		dens = DENS_TAG[densName] or "std",
		role = role,
		susp = susp,
		mods = (#offs > 0) and table.concat(offs, ",") or nil,
	}
end

local function sampleHud(force)
	local s = hudSignature()
	local sig = table.concat({ tostring(s.shown), s.dens, s.role, tostring(s.susp), s.mods or "" }, "|")
	if not force and sig == state.hudSig then return false end
	state.hudSig = sig
	push("H", s)
	return true
end

function FB.sampleNow()
	if not state.active then return false end
	samplePower()
	push("T", (targetBucket()))
	sampleHud(false)
	return true
end

--[上限自停: 由 0.1 s 的 OnUpdate 每拍调用一次(也可由命令/测试手动调).
-- 命中时长/条数/字节任一上限即停止, X 行 reason=limit, 并走"停止→预览"同一路径]
function FB.checkLimits()
	if not state.active then return nil end
	if rel() >= FB.MAX_SECONDS then
		FB.stopAndPreview("limit", true)
		return "limit"
	end
	if #state.events >= FB.MAX_EVENTS or (state.cost or 0) > FB.MAX_BYTES then
		FB.stopAndPreview("limit", true)
		return "limit"
	end
	return nil
end

-- ============================================================
-- §7 事件处理
-- ============================================================
local function noteSpec()
	if not state.active then return end
	local k = specKey()
	if k == state.spec then return end
	local from = state.spec or "none"
	state.spec = k
	push("S", { from = from, to = k or "none", apl = aplKind() })
end

local function noteVehicle(inside)
	if not state.active then return end
	local v = (inside == true)
	if v == state.vehicle then return end
	state.vehicle = v
	local _, via = inVehicle()
	local paused = 0
	local ex = HuaGuDuo.Executor
	if ex and ex._vehiclePaused then paused = 1 end
	push("V", { ["in"] = v and 1 or 0, via = clipText(tostring(via or "event"), 24), paused = paused })
end

local function noteCombat(start)
	if not state.active then return end
	push("E", { st = start and "start" or "end", enc = encounterFlag() })
end

-- ============================================================
-- §8 自建帧（只在录制期存在；停止即销毁）
-- ============================================================
local function newFrame()
	local f = CreateFrame("Frame")
	f._hgdFeedback = true
	state.frames[#state.frames + 1] = f
	return f
end

local function buildFrames()
	state.frames = {}

	local auraF = newFrame()
	--[四端事件名/注册面不完全一致: 一律 pcall 注册, 注册不上的只是少一个触发口, 不报错]
	pcall(function() auraF:RegisterUnitEvent("UNIT_AURA", "player", "target") end)
	auraF:SetScript("OnEvent", function(_, _, unit)
		if unit == "player" or unit == "target" then scanAuras(unit, false) end
	end)

	local lifeF = newFrame()
	pcall(function() lifeF:RegisterEvent("PLAYER_REGEN_DISABLED") end)
	pcall(function() lifeF:RegisterEvent("PLAYER_REGEN_ENABLED") end)
	pcall(function() lifeF:RegisterEvent("PLAYER_LOGOUT") end)
	lifeF:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_REGEN_DISABLED" then
			noteCombat(true)
		elseif event == "PLAYER_REGEN_ENABLED" then
			noteCombat(false)
		elseif event == "PLAYER_LOGOUT" then
			FB.stop("logout", true)
			FB.clear()
		end
	end)

	--[专精: 事件名在部分经典端不保证存在, 注册失败只意味着少一个触发口(1 s 轮询 APL.key 兜底)]
	local specF = newFrame()
	pcall(function() specF:RegisterEvent("PLAYER_TALENT_UPDATE") end)
	pcall(function() specF:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED") end)
	specF:SetScript("OnEvent", function() noteSpec() end)

	--[载具: 本端没有载具 API 时整项不注册, 不产生 V 行也不报错]
	if Compat.Caps and Compat.Caps.VehicleAPI then
		local vF = newFrame()
		pcall(function() vF:RegisterEvent("UNIT_ENTERED_VEHICLE") end)
		pcall(function() vF:RegisterEvent("UNIT_EXITED_VEHICLE") end)
		vF:SetScript("OnEvent", function(_, event, unit)
			if unit and unit ~= "player" then return end
			noteVehicle(event == "UNIT_ENTERED_VEHICLE")
		end)
	end

	--[施放: 自建帧采集, 不再依赖 HuaGuDuo.Trace.cast.
	-- 理由: Trace 可能被其它观测层占用(此时我们按约定不抢占), 但施放不能静默丢;
	-- 这里覆盖 Executor 的三个读点(读条 casting / 成功 success / 打断 interrupted) + CLEU 的 failed]
	local castF = newFrame()
	pcall(function() castF:RegisterUnitEvent("UNIT_SPELLCAST_START", "player") end)
	pcall(function() castF:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player") end)
	pcall(function() castF:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player") end)
	pcall(function() castF:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player") end)
	pcall(function() castF:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player") end)
	pcall(function() castF:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player") end)
	castF:SetScript("OnEvent", function(_, event, unit, ...)
		if unit and unit ~= "player" then return end
		if event == "UNIT_SPELLCAST_SUCCEEDED" then
			--[3.3.5 (unit, spellName, rank, lineID, spellID) 取第4; BFA+ (unit, castGUID, spellID) 取第2]
			local id = select(4, ...)
			if type(id) ~= "number" then id = select(2, ...) end
			recordC(id, "success")
		elseif event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" then
			local id = select(4, ...)
			if type(id) ~= "number" then id = select(2, ...) end
			recordC(id, "casting")
		else
			-- 打断/停止事件不携带 ID, 与 Executor 口径一致: 只记回执
			recordC(nil, "interrupted")
		end
	end)

	--[失败回执: 与 Executor 同口径只认 CLEU 的 SPELL_CAST_FAILED, 且必须是本人;
	-- 取参差异(3.3.5 事件带参 / 现代端调 CombatLogGetCurrentEventInfo)统一交给 Compat]
	local cleuF = newFrame()
	pcall(function() cleuF:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED") end)
	cleuF:SetScript("OnEvent", function(_, _, _timestamp, ...)
		if not state.active then return end
		local sub, src, spell = Compat.CombatLogEvent(...)
		if sub ~= "SPELL_CAST_FAILED" then return end
		if state.playerGUID and src ~= state.playerGUID then return end
		recordC(spell, "failed")
	end)

	local tickF = newFrame()
	tickF:SetScript("OnUpdate", function(_, elapsed)
		if not state.active then return end
		if FB.checkLimits() then return end
		-- 推荐通道自检: 3 s 内一条 R 都没有 → 头部 rec=poll, 改 0.1 s 轮询 lastSpellID 自愈
		if not state.checked and rel() >= 3 then
			state.checked = true
			if (state.counts.R or 0) == 0 then state.rec = "poll" end
		end
		if state.rec == "poll" then
			local ex = HuaGuDuo.Executor
			local id = ex and tonumber(ex.lastSpellID)
			if id and id > 0 and id ~= state.pollID then
				state.pollID = id
				recordR(id)
			end
		end
		state.acc = state.acc + (tonumber(elapsed) or 0)
		if state.acc < 1 then return end
		state.acc = 0
		FB.sampleNow()
		noteSpec()
	end)
end

local function teardownFrames()
	local list = state.frames
	state.frames = nil
	if not list then return end
	for i = 1, #list do
		local f = list[i]
		pcall(function() f:UnregisterAllEvents() end)
		pcall(function() f:SetScript("OnUpdate", nil) end)
		pcall(function() f:SetScript("OnEvent", nil) end)
	end
end

-- ============================================================
-- §9 Trace 挂钩（只占用 nil, 只清自己的）
-- 施放数据已改为自建帧采集, 这里只借 decide 拿"每拍推荐";
-- cast 必须保留但空实现: Executor 只判 HuaGuDuo.Trace 非 nil 就调 .cast, 缺字段会直接报错,
-- 而我们自己再收一次会与自建施放帧重复计数。
-- ============================================================
local function installSink()
	if HuaGuDuo.Trace ~= nil then return false end
	state.sink = {
		owner = FB.OWNER,
		decide = function(id) recordR(id) end,
		cast = function() end,
	}
	HuaGuDuo.Trace = state.sink
	return true
end

local function removeSink()
	if state.sink and HuaGuDuo.Trace == state.sink then HuaGuDuo.Trace = nil end
	state.sink = nil
end

--[禁用插件清理: 只在录制期包一层 Executor.setEnabled, 停止即还原(不改 Executor 一行代码)]
local function hookEnable()
	local ex = HuaGuDuo.Executor
	if not ex or type(ex.setEnabled) ~= "function" then return end
	if state.originSetEnabled then return end
	local orig = ex.setEnabled
	state.originSetEnabled = orig
	state.enableWrapper = function(v)
		local r = orig(v)
		if v == false and state.active then FB.stop("disabled", true) end
		return r
	end
	ex.setEnabled = state.enableWrapper
end

local function unhookEnable()
	local ex = HuaGuDuo.Executor
	if ex and state.enableWrapper and ex.setEnabled == state.enableWrapper then
		ex.setEnabled = state.originSetEnabled
	end
	state.enableWrapper, state.originSetEnabled = nil, nil
end

-- ============================================================
-- §10 序列化（预算 + 截断 + 切段）
-- ============================================================
local function fmtNum(v)
	if type(v) ~= "number" then return nil end
	if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
	return string.format("%.2f", v)
end

--[秒数对外统一 1 位小数: 避免 57.799999999947 这种浮点尾巴进面板与文本]
local function round1(v)
	v = tonumber(v) or 0
	return math.floor(v * 10 + 0.5) / 10
end

local function formatEvent(e)
	local parts = { e.tag, string.format("t=%.2f", e.t) }
	local order = FIELD_ORDER[e.tag] or {}
	for i = 1, #order do
		local k = order[i]
		local v = e.f[k]
		if v ~= nil then
			local s
			if type(v) == "number" then
				s = fmtNum(v)
			elseif type(v) == "string" then
				local cap = (k == "mods") and 120 or ((k == "name") and NAME_BYTES or 60)
				s = clipText(scrub(v), cap)
				if s == "" then s = nil end
			end
			if s then parts[#parts + 1] = tostring(k) .. "=" .. s end
		end
	end
	return clipText(table.concat(parts, " "), 240)
end

local function headLine(n, dropN, truncated, keptFrom, clipChannel)
	local addonV = "unknown"
	if type(Compat.AddonVersion) == "function" then
		local ok, v = pcall(Compat.AddonVersion, "HuaGuDuo")
		if ok and type(v) == "string" and v ~= "" then addonV = v end
	end
	local dateStr = "unknown"
	local okD, d = pcall(os.date, "%Y-%m-%d %H:%M")
	if okD and type(d) == "string" then dateStr = d end
	local APL = HuaGuDuo.APL
	--[specname 空值写 "-"(不写空串): 空值会让 k=v 行出现孤立 "specname=" 破坏解析;
	-- 导入方案名一律先去敏再截断, 防止角色名/服务器从头部泄漏]
	local specname = "-"
	if APL and type(APL.Name) == "string" and APL.Name ~= "" then
		specname = clipText(scrub(APL.Name), 60)
		if specname == "" then specname = "-" end
	end
	local headAddon = clipText(scrub(addonV), 24)
	local headFlavor = clipText(scrub(tostring(Compat.Flavor or "UNKNOWN")), 24)
	local headSpec = clipText(scrub(tostring(state.spec or "none")), 40)
	local headDate = clipText(scrub(dateStr), 24)
	return string.format(
		"HGD-FB v=%d addon=%s iface=%s flavor=%s proj=%s spec=%s specname=%s apl=%s rec=%s clip=%s date=%s dur=%.1f n=%d drop=%d truncated=%d kept_from=%.1f",
		FB.VERSION, headAddon, tostring(Compat.Interface or 0), headFlavor,
		tostring(Compat.ProjectID or 0), headSpec, specname, aplKind(),
		tostring(state.rec), tostring(clipChannel), headDate, state.dur or rel(), n, dropN,
		tonumber(truncated) or 0, tonumber(keptFrom) or 0)
end

local function assemble(body, dropN, truncated, keptFrom, clipChannel, reason)
	local n = #body
	local lines = { headLine(n, dropN, truncated, keptFrom, clipChannel) }
	for i = 1, n do lines[#lines + 1] = body[i] end
	lines[#lines + 1] = string.format("X t=%.2f n=%d drop=%d truncated=%d reason=%s",
		state.dur or rel(), n, dropN, truncated, tostring(reason))
	return table.concat(lines, "\n")
end

local function buildText(clipChannel, reason)
	local body = {}
	for i = 1, #state.events do body[#body + 1] = formatEvent(state.events[i]) end
	local dropN = state.drop
	local truncated = 0
	local keptFrom = 0
	local keptN = #body
	local text = assemble(body, dropN, 0, 0, clipChannel, reason)
	if #text > FB.MAX_CHARS then
		--[超预算: 整行丢头, 保留尾部(最近的事件对复盘最有用).
		-- 只用"整行丢 + 重新组装", 绝不做按字节 sub: 字节切会把末行切成 "reason=user_sto"
		-- 这种半行, 既解析不了也会让 X 行丢失. 头部 n/drop/kept_from 位数变化会让长度抖动,
		-- 所以每轮都重新组装并复核, 直到放得下(最多再多丢几行)]
		truncated = 1
		local i = 1
		local over = #text - FB.MAX_CHARS
		while over > 0 and i <= #body do
			over = over - (#body[i] + 1)
			i = i + 1
		end
		local function rebuild(startIdx)
			local rest = {}
			for k = startIdx, #body do rest[#rest + 1] = body[k] end
			local ev = state.events[startIdx]
			local kf = (ev and ev.t) or (state.dur or rel())
			return assemble(rest, state.drop + (startIdx - 1), 1, kf, clipChannel, reason), kf
		end
		text, keptFrom = rebuild(i)
		while #text > FB.MAX_CHARS and i < #body do
			i = i + 1
			text, keptFrom = rebuild(i)
		end
		keptN = #body - i + 1
		if keptN < 0 then keptN = 0 end
		dropN = state.drop + (i - 1)
	end
	return text, truncated, keptFrom, keptN, dropN
end

--[切段: 只在行边界切, 每段 ≤ maxBytes; 拼回必须与原文一致(预览"上一段/下一段"不丢内容)]
function FB.splitSegments(text, maxBytes)
	maxBytes = tonumber(maxBytes) or FB.SEG_CHARS
	local segs = {}
	if type(text) ~= "string" or text == "" then return segs end
	local cur = {}
	local len = 0
	for line in (text .. "\n"):gmatch("([^\n]*)\n") do
		local l = #line
		if len > 0 and len + 1 + l > maxBytes then
			segs[#segs + 1] = table.concat(cur, "\n")
			cur, len = {}, 0
		end
		cur[#cur + 1] = line
		len = len + (len > 0 and 1 or 0) + l
	end
	if #cur > 0 then segs[#segs + 1] = table.concat(cur, "\n") end
	return segs
end

-- ============================================================
-- §11 生命周期
-- ============================================================
function FB.isRecording()
	return state.active == true
end

function FB.frameCount()
	return state.frames and #state.frames or 0
end

function FB.start()
	if state.active then return false, "already-recording" end
	state.active = true
	state.t0 = GetTime()
	state.acc = 0
	state.seq, state.drop = 0, 0
	state.cost = 0
	state.events, state.counts = {}, {}
	state.recWin, state.recWinN = nil, 0
	state.auraWin, state.auraWinN = nil, 0
	state.lastRID, state.lastRAt, state.pollID = nil, nil, nil
	state.rec, state.checked = "trace", false
	state.spec = specKey()
	state.vehicle = false
	state.hudSig = nil
	state.result = nil
	state.segIndex = 1
	state.clip = "editbox"
	auraPrev = {}
	state.playerName = (type(UnitName) == "function") and select(1, UnitName("player")) or nil
	state.targetName = (type(UnitName) == "function") and select(1, UnitName("target")) or nil
	if type(state.playerName) ~= "string" or state.playerName == "" then state.playerName = nil end
	if type(state.targetName) ~= "string" or state.targetName == "" then state.targetName = nil end
	--[服务器名剔除集: 原始值 + 去空格值(见 realmVariants 注释)]
	state.realms = realmVariants()
	state.playerGUID = nil
	if type(UnitGUID) == "function" then
		local okG, g = pcall(UnitGUID, "player")
		if okG and type(g) == "string" then state.playerGUID = g end
	end

	buildFrames()
	if not installSink() then
		-- Trace 被其它观测层占用: 不抢, 直接走轮询通道并在头部如实写 rec=poll
		state.rec, state.checked = "poll", true
	end
	hookEnable()
	scanAuras("player", true)
	scanAuras("target", true)
	samplePower()
	push("T", (targetBucket()))
	sampleHud(true)
	if inVehicle() then noteVehicle(true) end
	return true
end

function FB.stop(reason, noCopy)
	if not state.active then return false, "not-recording" end
	state.active = false
	state.reason = reason or "user_stop"
	state.dur = rel()
	removeSink()
	unhookEnable()
	teardownFrames()
	local text, truncatedN, keptFrom, keptN, droppedN = buildText("editbox", state.reason)
	--[剪贴板: 先按调用期能力试一次; 成功则把头部 clip= 改成 api(并把同一份文本重写一次, 保持剪贴板与预览一致).
	-- noCopy: 非用户主动"停止并复制"的收尾(登出/禁用/上限自停/清空)不碰用户剪贴板.
	-- 无论成败都不打印"已复制": 没有回读手段, 只能告诉用户"走了哪个通道"]
	local clipChannel = "editbox"
	if not noCopy and type(Compat.ClipboardWrite) == "function" then
		local okW, ch = pcall(Compat.ClipboardWrite, text)
		if okW and ch == "api" then
			clipChannel = "api"
			text = text:gsub("clip=%a+", "clip=api", 1)
			pcall(Compat.ClipboardWrite, text)
		end
	end
	state.clip = clipChannel
	--[计数单一事实源: n/drop 取自实际写进文本的行数(buildText 的返回值), 面板/命令只读这里,
	-- 否则截断后面板会显示"事件数"= 缓冲条数, 与文本头 n= 对不上]
	local keptCount = keptN or #state.events
	local dropCount = droppedN or state.drop
	state.result = {
		text = text,
		clip = clipChannel,
		segments = FB.splitSegments(text, FB.SEG_CHARS),
		reason = state.reason,
		dur = round1(state.dur or 0),
		n = keptCount,
		drop = dropCount,
		truncated = truncatedN or 0,
		keptFrom = round1(keptFrom or 0),
		--[面板提示用: 超预算时只保留最近这么长一段(秒, 1 位小数)]
		keptSecs = (truncatedN == 1)
			and round1((state.dur or 0) - (keptFrom or 0))
			or round1(state.dur or 0),
	}
	state.segIndex = 1
	return true, state.result
end

--[面板与命令共用同一条"停止→预览"路径, 避免两套状态机]
function FB.stopAndPreview(reason, noCopy)
	local ok, res = FB.stop(reason, noCopy)
	if not ok then return false end
	if type(InCombatLockdown) == "function" and InCombatLockdown() then
		-- 战斗中不弹窗(避免受保护调用风险), 脱战后补弹一次
		FB._pendingPreview = true
		FB.armPendingPreview()
	else
		FB.open()
	end
	return true, res
end

function FB.clear()
	if state.active then FB.stop("user_stop", true) end
	state.events, state.counts = {}, {}
	state.cost = 0
	state.result, state.segIndex = nil, 1
	state.drop, state.seq = 0, 0
	auraPrev = {}
	FB._pendingPreview = false
	return true
end

-- ============================================================
-- §12 结果读取 / 剪贴板通道
-- ============================================================
function FB.text()
	return state.result and state.result.text or nil
end

function FB.segments()
	return state.result and state.result.segments or {}
end

function FB.segment(i)
	local segs = FB.segments()
	local n = #segs
	if n == 0 then return nil end
	i = tonumber(i) or state.segIndex or 1
	if i < 1 then i = 1 end
	if i > n then i = n end
	state.segIndex = i
	return segs[i]
end

function FB.segmentCount()
	return #FB.segments()
end

function FB.segmentIndex()
	return state.segIndex or 1
end

function FB.setSegment(i)
	local n = FB.segmentCount()
	if n == 0 then return false end
	i = tonumber(i) or 1
	if i < 1 then i = 1 end
	if i > n then i = n end
	state.segIndex = i
	return true
end

function FB.clip()
	return (state.result and state.result.clip) or state.clip
end

-- 只报通道, 不承诺"已写入"
function FB.copyText(text)
	if type(text) ~= "string" or text == "" then return nil end
	if type(Compat.ClipboardWrite) ~= "function" then return "editbox" end
	local ok, ch = pcall(Compat.ClipboardWrite, text)
	if ok and ch == "api" then return "api" end
	return "editbox"
end

function FB.copySegment(i)
	local seg = FB.segment(i)
	if not seg then return nil end
	local ch = FB.copyText(seg)
	if ch == "api" then
		FB.markClip("api")
	else
		FB.markClip("editbox")
	end
	return ch, seg
end

--[通道标注: 头部 clip= 永远写"实际走的那条", 便于作者判断这份文本是怎么来的]
function FB.markClip(ch)
	if type(ch) ~= "string" or not state.result then return false end
	if ch == "editbox" and state.result.clip == "api" then return false end
	local text = state.result.text:gsub("clip=%a+", "clip=" .. ch, 1)
	state.result.clip = ch
	state.result.text = text
	state.result.segments = FB.splitSegments(text, FB.SEG_CHARS)
	state.clip = ch
	return true
end

-- 文件通道: 连 EditBox 都不可用时的最后兜底（退出游戏后从 WTF 取）
function FB.exportFile()
	local db = _G.HuaGuDuoDB
	if not state.result or type(db) ~= "table" then return false end
	FB.markClip("file")
	db.feedbackExport = state.result.text
	return true
end

function FB.status()
	return {
		active = state.active == true,
		--[与文本头同源: 有结果时用结果里的 n/drop(截断后的真实行数), 录制中才用缓冲计数]
		n = (state.result and state.result.n) or #state.events,
		secs = state.active and rel() or (state.result and state.result.dur) or (state.dur or 0),
		drop = (state.result and state.result.drop) or (state.drop or 0),
		rec = state.rec,
		clip = FB.clip(),
		segments = FB.segmentCount(),
		segIndex = state.segIndex or 1,
		chars = state.result and #state.result.text or 0,
		truncated = state.result and state.result.truncated or 0,
		keptFrom = state.result and state.result.keptFrom or 0,
		keptSecs = state.result and state.result.keptSecs or 0,
	}
end

-- ============================================================
-- §13 入口（UI 只负责画, 这里负责开/停）
-- ============================================================
local pendingFrame

function FB.armPendingPreview()
	if pendingFrame then return end
	pendingFrame = CreateFrame("Frame")
	pendingFrame._hgdFeedback = true
	pcall(function() pendingFrame:RegisterEvent("PLAYER_REGEN_ENABLED") end)
	pendingFrame:SetScript("OnEvent", function(self)
		self:UnregisterAllEvents()
		pendingFrame = nil
		if FB._pendingPreview then
			FB._pendingPreview = false
			FB.open()
		end
	end)
end

function FB.open()
	local S6 = HuaGuDuo.Settings6
	if S6 and type(S6.showFeedback) == "function" then
		local ok, dlg = pcall(S6.showFeedback)
		if ok and dlg then return dlg end
	end
	-- EditBox 路径不可用 → 文件通道 + 只打印头 3 行(不打印全文, 避免刷屏)
	if state.result then
		FB.exportFile()
		print("花咕朵[采集] 预览窗不可用，已写入 HuaGuDuoDB.feedbackExport（退出游戏后从 WTF 取文件）")
		local shown = 0
		for ln in state.result.text:gmatch("[^\n]+") do
			print("花咕朵[采集] " .. ln)
			shown = shown + 1
			if shown >= 3 then break end
		end
	end
	return nil
end

return FB
