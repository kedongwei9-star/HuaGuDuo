--[[
Core/HudProfile.lua  花咕朵 HUD 版本化配置档（Adaptive HUD P3）

定位（实施计划 §5.4）:
  把 HUD 的显示配置打包成一份**带版本号**的纯文本配置档，支持 导出 / 预览 / 应用 / 取消：
    profile = { version, density, adaptive,
                global = { roleLayout, scale, sideScale, alpha, modules },
                roles, specs }
  与扁平 db.* 双向映射：
    capture(db) → profile       （读存档，纯函数）
    apply(profile, db) → 扁平键 （写存档，版本不符时零写入）
  存档侧只依赖既有键 + 2 个新增 map 键：
    db.hudDensity / hudAutoAdapt / hudRoleLayout / scale / hudSideScale / hudAlpha /
    db.hudRoleOverride（职责覆盖）/ db.hudModules（模块独立开关）/ db.hudProfile（版本戳）

边界（与 P0–P2 同一套纪律）:
  - 导入串是纯文本 k=v，**不执行任何 Lua**：全文件不调用任何 Lua 解释/编译入口，
    也不把串拼成代码；未知字段/未知模块 id/未声明专精键只记报告后忽略；
  - 版本不匹配 → 整份拒绝，一个字段都不写（原配置与版本戳原样保留）；
  - 值域只用 UI.SETTINGS 注册表的 min/max/enum：数值超界**限幅**（记 clamped），
    非法枚举**不落盘**（记 rejected，保留原值）；
  - 模块开关是"关闭清单"（只存 false，未列出=开启）；按专精块同样是关闭清单，
    且不覆盖全局关闭（全局关 = 整体关），避免"两个方向互相翻"；
  - 不改 APL/**、Core/Engine.lua、Core/Executor.lua、Libs/**；不升 CONFIG_VERSION；
  - 只写显示配置键，不碰 Engine/Executor 字段、不施法、不选目标；
  - 本文件属 Core/ 数据层：不建 Frame、不注册事件、不新增 OnUpdate；
    对 UI 的依赖只有"读注册表做校验"，全部在函数调用期解析（UI.lua 在本文件之后加载）。

对外（HuaGuDuo.HudProfile）:
  VERSION / MAGIC / MODULES / MODULE_SET
  capture([db])            → profile
  serialize(profile)       → "HGDP1 ver=1 ..."（纯文本 k=v）
  parse(str)               → profile, report（不读写 db）
  preview(str[, db])       → { ok, reason, profile, changes, ignored, rejected, clamped }（不写 db）
  apply(profile[, db])     → ok, report（版本不符 = false + reason="version"，零写入）
  stage(str[, db])         → 预览并暂存（仍不写 db）
  pending() / cancel() / commit([db])   命令两步式：预览 → 应用 / 取消
  moduleSwitch(id[, db])   → true/false/nil（nil = 没登记）
  moduleOn(id[, db])       → bool（没登记按开启）
  report()                 → { last = 最近一次 apply 报告, pending = bool }
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.HudProfile then return HuaGuDuo.HudProfile end

local HudProfile = {}
HuaGuDuo.HudProfile = HudProfile

--[配置档格式版本: 与 CONFIG_VERSION(存档迁移版本)完全无关, 不因新增设置键而变.
-- 串里 ver 必须严格等于它, 否则整份拒绝(不做"猜着读"的跨版本迁移)]
HudProfile.VERSION = 1
HudProfile.MAGIC = "HGDP1"
--[P3-fix(D1): 上限必须容得下自家最坏导出. 6 模块 × 35 专精全关约 9.9k 字,
-- 旧值 4096 会把自家导出以 too-long 拒掉; 32k 留足余量(串仍是纯文本, 解析是线性扫描)]
HudProfile.MAX_LEN = 32768

--[可独立开关的 HUD 模块（与 HudManager 注册的 id 一一对应）.
-- 只登记用户可见的显示模块: 紧急提示(hud.temp)按验收口径"常开不可关", 故意不在此表]
HudProfile.MODULES = {
	"hud.band", "hud.resource", "hud.cast", "hud.target", "hud.aura", "hud.party",
}
HudProfile.MODULE_SET = {}
for i = 1, #HudProfile.MODULES do HudProfile.MODULE_SET[HudProfile.MODULES[i]] = true end

local ROLE_FALLBACK = { healer = true, tank = true, ranged = true, melee = true }
local ENUM_FALLBACK = {
	hudDensity = { minimal = true, standard = true, assist = true },
	hudRoleLayout = { classic = true, auto = true },
}

local function now()
	return (type(GetTime) == "function" and GetTime()) or 0
end
local function gdb(d)
	if type(d) == "table" then return d end
	local g = _G.HuaGuDuoDB
	return type(g) == "table" and g or nil
end
--[注册表条目: UI.SETTINGS 在本文件之后加载, 所以每次调用期现查, 不缓存键表引用]
local function regEntry(key)
	local UI = HuaGuDuo.UI
	local S = UI and UI.SETTINGS
	if not (type(S) == "table" and type(S.keys) == "table") then return nil end
	for i = 1, #S.keys do
		if S.keys[i].key == key then return S.keys[i] end
	end
	return nil
end
local function copyMap(t)
	local o = {}
	if type(t) == "table" then
		for k, v in pairs(t) do
			if type(v) == "table" then
				local inner = {}
				for k2, v2 in pairs(v) do inner[k2] = v2 end
				o[k] = inner
			else
				o[k] = v
			end
		end
	end
	return o
end
local function deepEq(a, b)
	if type(a) ~= type(b) then return false end
	if type(a) ~= "table" then return a == b end
	for k, v in pairs(a) do if not deepEq(v, b[k]) then return false end end
	for k in pairs(b) do if a[k] == nil then return false end end
	return true
end

--[专精键只认声明表(Data/SpecRole)里存在的键: 不在表里的键 = 未知, 忽略而不是猜]
local function validSpec(key)
	if type(key) ~= "string" or key == "" then return false end
	local SR = HuaGuDuo.SpecRole
	if type(SR) == "table" and type(SR.get) == "function" then
		return SR.get(key) ~= nil
	end
	return key:match("^%u[%u_]*:%u[%u_]*$") ~= nil
end
local function roleSet()
	local SR = HuaGuDuo.SpecRole
	if type(SR) == "table" and type(SR.ROLES) == "table" then return SR.ROLES end
	return ROLE_FALLBACK
end
--[当前专精键: 与 HudLayout 用同一个来源(APL.key), 不重做专精识别]
local function currentSpecKey()
	local HL = HuaGuDuo.HudLayout
	if type(HL) == "table" and type(HL.currentSpecKey) == "function" then
		local ok, k = pcall(HL.currentSpecKey)
		if ok and type(k) == "string" and k ~= "" then return k end
	end
	local a = HuaGuDuo.APL
	local k = a and a.key
	if type(k) == "string" and k ~= "" then return k end
	return nil
end

-- ============================================================
-- §1 解析: 纯文本 k=v（绝不执行 Lua）
-- ============================================================
local function parseBool(v)
	if v == "true" then return true end
	if v == "false" then return false end
	return nil, true
end

function HudProfile.parse(str)
	local report = { ignored = {}, rejected = {}, clamped = {} }
	if type(str) ~= "string" then return nil, { reason = "type", ignored = report.ignored } end
	str = str:gsub("^%s+", ""):gsub("%s+$", "")
	if str == "" then return nil, { reason = "empty", ignored = report.ignored } end
	if #str > HudProfile.MAX_LEN then return nil, { reason = "too-long", ignored = report.ignored } end
	local tokens = {}
	for tok in str:gmatch("%S+") do tokens[#tokens + 1] = tok end
	if tokens[1] ~= HudProfile.MAGIC then return nil, { reason = "format", ignored = report.ignored } end
	local profile = { global = {}, roles = nil, specs = nil }
	local function ignore(tok) report.ignored[#report.ignored + 1] = tok end
	local function reject(tok) report.rejected[#report.rejected + 1] = tok end
	for i = 2, #tokens do
		local k, v = tokens[i]:match("^([%w_:%.%-]+)=(.+)$")
		if not k or v == nil or v == "" then
			ignore(tokens[i])
		elseif k == "ver" then
			local n = tonumber(v)
			if n and n == n then profile.version = n else reject(tokens[i]) end
		elseif k == "density" then
			profile.density = v
		elseif k == "adaptive" then
			local b, bad = parseBool(v)
			if bad then reject(tokens[i]) else profile.adaptive = b end
		elseif k == "roleLayout" then
			profile.global.roleLayout = v
		elseif k == "scale" or k == "sideScale" or k == "alpha" then
			local n = tonumber(v)
			if n and n == n then profile.global[k] = n else reject(tokens[i]) end
		elseif k == "modules.clear" then
			profile.global.modules = {}
		elseif k == "roles.clear" then
			profile.roles = {}
		elseif k == "specs.clear" then
			profile.specs = {}
		elseif k:match("^modules%.") then
			local id = k:sub(9)
			local b, bad = parseBool(v)
			if bad then reject(tokens[i]) else
				profile.global.modules = profile.global.modules or {}
				profile.global.modules[id] = b
			end
		elseif k:match("^roles%.") then
			profile.roles = profile.roles or {}
			profile.roles[k:sub(7)] = v
		elseif k:match("^specs%.") then
			local spec, id = k:match("^specs%.([%w_]+:[%w_]+)%.modules%.(.+)$")
			local b, bad = parseBool(v)
			if spec and id and not bad then
				profile.specs = profile.specs or {}
				local cfg = profile.specs[spec]
				if type(cfg) ~= "table" then cfg = { modules = {} }; profile.specs[spec] = cfg end
				cfg.modules = cfg.modules or {}
				cfg.modules[id] = b
			else
				ignore(tokens[i])
			end
		else
			ignore(tokens[i])
		end
	end
	return profile, report
end

-- ============================================================
-- §2 校验与扁平化: 只读注册表（min/max/enum），不写 db
-- ============================================================
local function resolve(profile, d, pre)
	local report = { ignored = {}, rejected = {}, clamped = {}, applied = 0 }
	--[P3-fix(D2): 解析阶段的未知字段/非法字面量也要进报告(调用方给的 pre 先并入),
	-- 否则 preview/apply 的 ignored/rejected 会永远是 0, 与契约 §14.3 不符]
	if type(pre) == "table" then
		for i = 1, #(pre.ignored or {}) do report.ignored[#report.ignored + 1] = pre.ignored[i] end
		for i = 1, #(pre.rejected or {}) do report.rejected[#report.rejected + 1] = pre.rejected[i] end
	end
	if type(profile) ~= "table" then return nil, { reason = "type", rejected = report.rejected } end
	local ver = tonumber(profile.version)
	if ver ~= HudProfile.VERSION then
		return nil, { reason = "version", got = profile.version, rejected = report.rejected,
			ignored = report.ignored, clamped = report.clamped }
	end
	local ops = { scalars = {}, maps = {} }

	local function enumOf(key)
		local e = regEntry(key)
		if e and type(e.enum) == "table" and #e.enum > 0 then
			local set = {}
			for i = 1, #e.enum do set[e.enum[i]] = true end
			return set
		end
		return ENUM_FALLBACK[key]
	end
	local function takeEnum(v, key, label)
		if v == nil then return nil end
		local allowed = enumOf(key)
		if type(allowed) ~= "table" then return v end
		if allowed[v] then return v end
		report.rejected[#report.rejected + 1] = label .. "=" .. tostring(v)
		return nil
	end
	local function takeNum(v, key, label)
		if v == nil then return nil end
		local n = tonumber(v)
		if not n or n ~= n then
			report.rejected[#report.rejected + 1] = label .. "=" .. tostring(v)
			return nil
		end
		local e = regEntry(key)
		if e and e.min and e.max then
			if n < e.min then n = e.min; report.clamped[#report.clamped + 1] = label
			elseif n > e.max then n = e.max; report.clamped[#report.clamped + 1] = label end
		end
		return n
	end
	--[模块关闭清单: 只认声明过的模块 id, 只存 false（true/未列出 = 开启）]
	local function takeModules(src)
		local out = {}
		for id, on in pairs(src) do
			if HudProfile.MODULE_SET[id] then
				if on == false then out[id] = false end
			else
				report.ignored[#report.ignored + 1] = "modules." .. tostring(id)
			end
		end
		return out
	end

	local dv = takeEnum(profile.density, "hudDensity", "density")
	if dv ~= nil then ops.scalars.hudDensity = dv end
	if profile.adaptive ~= nil then ops.scalars.hudAutoAdapt = profile.adaptive and true or false end

	local g = type(profile.global) == "table" and profile.global or nil
	if g then
		local rl = takeEnum(g.roleLayout, "hudRoleLayout", "roleLayout")
		if rl ~= nil then ops.scalars.hudRoleLayout = rl end
		local sv = takeNum(g.scale, "scale", "scale")
		if sv ~= nil then ops.scalars.scale = sv end
		local ss = takeNum(g.sideScale, "hudSideScale", "sideScale")
		if ss ~= nil then ops.scalars.hudSideScale = ss end
		local al = takeNum(g.alpha, "hudAlpha", "alpha")
		if al ~= nil then ops.scalars.hudAlpha = al end
	end

	local hasMods = g and type(g.modules) == "table"
	local hasSpecs = type(profile.specs) == "table"
	if hasMods or hasSpecs then
		local out = {}
		local cur = type(d) == "table" and type(d.hudModules) == "table" and d.hudModules or nil
		if hasMods then
			out["*"] = takeModules(g.modules)
		else
			out["*"] = copyMap(cur and cur["*"] or nil)
		end
		if hasSpecs then
			for spec, cfg in pairs(profile.specs) do
				if validSpec(spec) and type(cfg) == "table" and type(cfg.modules) == "table" then
					out[spec] = takeModules(cfg.modules)
				else
					report.ignored[#report.ignored + 1] = "specs." .. tostring(spec)
				end
			end
		elseif cur then
			for k, v in pairs(cur) do
				if k ~= "*" and type(v) == "table" then out[k] = copyMap(v) end
			end
		end
		ops.maps.hudModules = out
	end

	if type(profile.roles) == "table" then
		local out = {}
		local roles = roleSet()
		for spec, role in pairs(profile.roles) do
			if validSpec(spec) and roles[role] then
				out[spec] = role
			elseif not validSpec(spec) then
				report.ignored[#report.ignored + 1] = "roles." .. tostring(spec)
			else
				report.rejected[#report.rejected + 1] = "roles." .. tostring(spec) .. "=" .. tostring(role)
			end
		end
		ops.maps.hudRoleOverride = out
	end
	return ops, report
end

local function diffOps(ops, d)
	local out = {}
	if type(d) ~= "table" then return out end
	for k, v in pairs(ops.scalars) do
		if d[k] ~= v then out[#out + 1] = { key = k, from = d[k], to = v } end
	end
	for k, v in pairs(ops.maps) do
		if not deepEq(v, d[k]) then out[#out + 1] = { key = k, from = d[k], to = v } end
	end
	table.sort(out, function(a, b) return tostring(a.key) < tostring(b.key) end)
	return out
end

-- ============================================================
-- §3 双向映射: capture / apply
-- ============================================================
function HudProfile.capture(d)
	d = gdb(d) or {}
	local mods = type(d.hudModules) == "table" and d.hudModules or {}
	local out = {
		version = HudProfile.VERSION,
		density = d.hudDensity,
		adaptive = d.hudAutoAdapt,
		global = {
			roleLayout = d.hudRoleLayout,
			scale = d.scale,
			sideScale = d.hudSideScale,
			alpha = d.hudAlpha,
			modules = {},
		},
		roles = copyMap(d.hudRoleOverride),
		specs = {},
	}
	local gm = mods["*"]
	if type(gm) == "table" then
		for id, on in pairs(gm) do
			if HudProfile.MODULE_SET[id] and on == false then out.global.modules[id] = false end
		end
	end
	for spec, cfg in pairs(mods) do
		if spec ~= "*" and type(cfg) == "table" and validSpec(spec) then
			local inner = {}
			for id, on in pairs(cfg) do
				if HudProfile.MODULE_SET[id] and on == false then inner[id] = false end
			end
			if next(inner) ~= nil then out.specs[spec] = { modules = inner } end
		end
	end
	return out
end

function HudProfile.serialize(profile)
	profile = type(profile) == "table" and profile or HudProfile.capture()
	local t = { HudProfile.MAGIC, "ver=" .. tostring(HudProfile.VERSION) }
	local function add(k, v) t[#t + 1] = k .. "=" .. tostring(v) end
	local function num(v) return string.format("%.6g", tonumber(v) or 0) end
	if profile.density ~= nil then add("density", profile.density) end
	if profile.adaptive ~= nil then add("adaptive", profile.adaptive and "true" or "false") end
	local g = type(profile.global) == "table" and profile.global or {}
	if g.roleLayout ~= nil then add("roleLayout", g.roleLayout) end
	if tonumber(g.scale) then add("scale", num(g.scale)) end
	if tonumber(g.sideScale) then add("sideScale", num(g.sideScale)) end
	if tonumber(g.alpha) then add("alpha", num(g.alpha)) end
	local offs = {}
	local gm = type(g.modules) == "table" and g.modules or {}
	for id, on in pairs(gm) do
		if HudProfile.MODULE_SET[id] and on == false then offs[#offs + 1] = id end
	end
	table.sort(offs)
	if #offs == 0 then
		add("modules.clear", "1")
	else
		for i = 1, #offs do add("modules." .. offs[i], "false") end
	end
	local roles = type(profile.roles) == "table" and profile.roles or {}
	local rk = {}
	for k in pairs(roles) do rk[#rk + 1] = k end
	table.sort(rk)
	if #rk == 0 then
		add("roles.clear", "1")
	else
		for i = 1, #rk do add("roles." .. rk[i], roles[rk[i]]) end
	end
	local specs = type(profile.specs) == "table" and profile.specs or {}
	local sk = {}
	for k, cfg in pairs(specs) do
		if type(cfg) == "table" and type(cfg.modules) == "table" and next(cfg.modules) ~= nil then
			sk[#sk + 1] = k
		end
	end
	table.sort(sk)
	if #sk == 0 then
		add("specs.clear", "1")
	else
		for i = 1, #sk do
			local inner = specs[sk[i]].modules
			local ids = {}
			for id, on in pairs(inner) do
				if HudProfile.MODULE_SET[id] and on == false then ids[#ids + 1] = id end
			end
			table.sort(ids)
			for j = 1, #ids do add("specs." .. sk[i] .. ".modules." .. ids[j], "false") end
		end
	end
	return table.concat(t, " ")
end

function HudProfile.preview(str, d)
	d = gdb(d)
	local profile, prep = HudProfile.parse(str)
	local pre = {
		ignored = (type(prep) == "table" and prep.ignored) or {},
		rejected = (type(prep) == "table" and prep.rejected) or {},
	}
	if type(profile) ~= "table" then
		return { ok = false, reason = (type(prep) == "table" and prep.reason) or "format",
			ignored = pre.ignored, rejected = pre.rejected,
			parseIgnored = pre.ignored, parseRejected = pre.rejected }
	end
	local ops, report = resolve(profile, d, pre)
	if not ops then
		return { ok = false, reason = (type(report) == "table" and report.reason) or "reject",
			got = type(report) == "table" and report.got or nil,
			ignored = type(report) == "table" and report.ignored or {},
			rejected = type(report) == "table" and report.rejected or {},
			clamped = type(report) == "table" and report.clamped or {},
			parseIgnored = pre.ignored, parseRejected = pre.rejected }
	end
	return {
		ok = true, profile = profile, changes = diffOps(ops, d),
		ignored = report.ignored, rejected = report.rejected, clamped = report.clamped,
		parseIgnored = pre.ignored, parseRejected = pre.rejected,
	}
end

local lastReport = nil
local pendingResult = nil

function HudProfile.apply(profile, d, pre)
	d = gdb(d)
	if not d then return false, { reason = "db" } end
	local ops, report = resolve(profile, d, pre)
	if not ops then
		--[版本不符/类型不符: 一个字段都不写, 版本戳也不动(原配置原样保留)]
		lastReport = report
		return false, report
	end
	local n = 0
	for k, v in pairs(ops.scalars) do d[k] = v; n = n + 1 end
	for k, v in pairs(ops.maps) do d[k] = v; n = n + 1 end
	d.hudProfile = { version = HudProfile.VERSION, scheme = HudProfile.MAGIC,
		appliedAt = now(), fields = n }
	report.applied = n
	lastReport = report
	return true, report
end

function HudProfile.stage(str, d)
	local pv = HudProfile.preview(str, d)
	pendingResult = pv.ok and pv or nil
	return pv
end
function HudProfile.pending() return pendingResult end
function HudProfile.cancel()
	pendingResult = nil
	return true
end
function HudProfile.commit(d)
	local pv = pendingResult
	if type(pv) ~= "table" then return false, { reason = "no-pending" } end
	--[P3-fix(D2): 暂存里保留"解析阶段"的忽略/拒绝, 让 apply 的报告与预览同口径]
	local ok, report = HudProfile.apply(pv.profile, d,
		{ ignored = pv.parseIgnored, rejected = pv.parseRejected })
	pendingResult = nil
	return ok, report
end
function HudProfile.report()
	return { last = lastReport, pending = pendingResult ~= nil }
end

-- ============================================================
-- §4 模块独立开关（供 UI/HudManager 在调度时查询）
-- ============================================================
--[解析顺序: 按专精块 > 全局 "*" > 未登记(nil).
-- 只有显式 false 才关闭; 没登记的模块完全不受影响（沿用密度/状态/能力门）]
function HudProfile.moduleSwitch(id, d)
	d = gdb(d)
	if not d then return nil end
	local m = d.hudModules
	if type(m) ~= "table" then return nil end
	local key = currentSpecKey()
	if key then
		local s = m[key]
		if type(s) == "table" and type(s[id]) == "boolean" then return s[id] end
	end
	local g = m["*"]
	if type(g) == "table" and type(g[id]) == "boolean" then return g[id] end
	return nil
end
function HudProfile.moduleOn(id, d)
	local v = HudProfile.moduleSwitch(id, d)
	if v == nil then return true end
	return v
end
