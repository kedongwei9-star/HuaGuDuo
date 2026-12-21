--[2026-11-02 推荐/实按一致性审计: 默认关闭, 仅在 /hgd shadow start 后运行.
-- 零侵入: 不hook任何函数、不驱动任何施放, 只读取 Executor 的当前推荐与
-- UNIT_SPELLCAST_SUCCEEDED 的实际施放, 把"当时推荐"与"实际按下"配对统计,
-- 用于判断推荐链路是否出现错位/漏推/卡死. 报告存 HuaGuDuoDB.shadowReport.
-- 发布版可从 HuaGuDuo.toc 移除本文件; 缺失时 UI 仅提示"模块未加载", 不影响主链路.]
HuaGuDuo = HuaGuDuo or {}
if HuaGuDuo.Shadow then return HuaGuDuo.Shadow end

local Shadow = {}
HuaGuDuo.Shadow = Shadow

local frame = CreateFrame("Frame", "HGDShadowDiagnosticFrame")
frame:Hide()

local sess
local mapCache = setmetatable({}, { __mode = "k" })

local function now()
	return GetTime()
end

local function normTex(tex)
	if tex == nil then return nil end
	local n = tonumber(tex)
	if n then return tostring(math.floor(n)) end
	local s = tostring(tex):lower():gsub("\\", "/")
	s = s:gsub("%s+", "")
	return s
end

local function spellName(id)
	if id == nil then return "无推荐" end
	local Expansion = HuaGuDuo.Expansion
	if Expansion and Expansion.GetSpellName then
		local n = Expansion.GetSpellName(id)
		if n then return tostring(n) end
	end
	if id == "noRec" then return "无推荐" end
	return tostring(id)
end

--[2026-11-02 当前APL候选图标集合: spell行读技能图标, macro/item行优先用ActionList第4列固定图标.
-- 用于判断推荐是否属于本专精模板, 避免把"空推荐"误记为分歧]
local function buildTexMap(apl)
	if type(apl) ~= "table" or type(apl.ActionList) ~= "table" then return nil end
	local cached = mapCache[apl]
	if cached then return cached end
	local byId, texSet = {}, {}
	local function put(id, tex)
		if id == nil or tex == nil then return end
		local key = normTex(tex)
		if not key or key == "" then return end
		byId[tostring(id)] = key
		texSet[key] = true
	end
	for _, row in ipairs(apl.ActionList) do
		local id, kind, payload, icon = row[1], row[2], row[3], row[4]
		if kind == "spell" then
			local Expansion = HuaGuDuo.Expansion
			local tex
			if Expansion and Expansion.GetSpellTexture then tex = Expansion.GetSpellTexture(id) end
			if tex then put(id, tex) end
		elseif kind == "macro" or kind == "item" then
			if icon then
				put(id, icon)
			elseif kind == "item" and type(id) == "number" and id <= 19 then
				local ok, tex = pcall(GetInventoryItemTexture, "player", id)
				if ok and tex then put(id, tex) end
			elseif kind == "macro" then
				-- 少数宏未填第4列时, 从宏文本里的第一个/cast技能名兜底取图标
				local name = tostring(payload or ""):match("/cast%s+%b[]%s*(.+)")
					or tostring(payload or ""):match("/cast%s+(.+)")
				if name then
					name = name:match("^%s*(.-)%s*$"):gsub(";.*$", ""):gsub("\n.*$", "")
					if name ~= "" then
						local Expansion = HuaGuDuo.Expansion
						local tex
						if Expansion and Expansion.GetSpellTexture then tex = Expansion.GetSpellTexture(name) end
						if tex then put(id, tex) end
					end
				end
			end
		end
	end
	cached = { byId = byId, texSet = texSet }
	mapCache[apl] = cached
	return cached
end

local function currentRecommendation(apl, map)
	local Executor = HuaGuDuo.Executor
	if type(Executor) ~= "table" then return nil, nil, nil end
	local id = Executor.lastSpellID
	local tex = Executor.lastIcon
	if not tex and id and type(apl.ActionList) == "table" then
		for _, row in ipairs(apl.ActionList) do
			if tonumber(row[1]) == tonumber(id) then
				tex = row[4]
				if not tex and row[2] == "spell" then
					local Expansion = HuaGuDuo.Expansion
					if Expansion and Expansion.GetSpellTexture then tex = Expansion.GetSpellTexture(id) end
				end
				break
			end
		end
	end
	return id, tex, map and map.byId and map.byId[tostring(id)] or normTex(tex)
end

local function stateSnapshot(extra)
	local snap = {}
	local Engine = HuaGuDuo.Engine
	if type(Engine) == "table" then
		pcall(function()
			snap.gcd = Engine.getGCD and Engine.getGCD() or nil
			snap.range = Engine.getRange and Engine.getRange("target") or nil
			if Engine.getAOECount then snap.aoe = Engine.getAOECount() end
		end)
	end
	pcall(function()
		if UnitExists("target") then
			local hp, maxHP = UnitHealth("target"), UnitHealthMax("target")
			snap.targetHP = maxHP and maxHP > 0 and math.floor(100 * hp / maxHP + 0.5) or nil
		end
		snap.power = UnitPower("player") or 0
		snap.powerMax = UnitPowerMax("player") or 0
		snap.combat = UnitAffectingCombat("player") and 1 or 0
		snap.cast = (UnitCastingInfo("player") or UnitChannelInfo("player") or "") ~= "" and 1 or 0
	end)
	for k, v in pairs(extra or {}) do snap[k] = v end
	return snap
end

local function texLabel(tex)
	local s = tostring(tex or "nil")
	if #s > 72 then s = s:sub(-72) end
	return s
end

local function countPair(tbl, a, b)
	local key = tostring(a) .. "||" .. tostring(b)
	tbl[key] = (tbl[key] or 0) + 1
	return key
end

local function splitPair(key)
	local pos = tostring(key):find("||", 1, true)
	if not pos then return key, "" end
	return key:sub(1, pos - 1), key:sub(pos + 2)
end

local function topPairs(tbl, limit)
	local arr = {}
	for key, count in pairs(tbl) do
		local rec, cast = splitPair(key)
		arr[#arr + 1] = { key = key, count = count, rec = rec, cast = cast }
	end
	table.sort(arr, function(a, b) return a.count > b.count end)
	local out = {}
	for i = 1, math.min(limit or 8, #arr) do out[i] = arr[i] end
	return out
end

local function currentProfileName(key)
	local Importer = HuaGuDuo.APLImporter
	if key and type(Importer) == "table" and type(Importer.getSelectedId) == "function" then
		local ok, id = pcall(Importer.getSelectedId, key)
		if ok and id then return tostring(id) end
	end
	return "builtin"
end

-- 每次采样记录"当前推荐"及其保持时长, 供施放配对时计算"推荐提前量"
local function sample()
	sess.samples = (sess.samples or 0) + 1
	local apl = HuaGuDuo.APL
	if type(apl) ~= "table" then return end
	local id, tex, key = currentRecommendation(apl, buildTexMap(apl))
	if id ~= sess.recId then
		if sess.recId ~= nil then
			sess.recChanges = (sess.recChanges or 0) + 1
		end
		sess.recId = id
		sess.recSince = now()
		sess.recTex = key or tex
	elseif id ~= nil then
		local age = now() - (sess.recSince or now())
		if age > (sess.maxRecAge or 0) then sess.maxRecAge = age end
	end
end

local function onCast(spellID)
	if not sess then return end
	sess.casts = (sess.casts or 0) + 1
	local recId = sess.recId
	local recName = spellName(recId)
	local castName = spellName(spellID)
	local lead = sess.recSince and (now() - sess.recSince) or 0
	if recId == nil then
		sess.noRecCasts = (sess.noRecCasts or 0) + 1
		local key = countPair(sess.pairs, "无推荐", castName)
		sess.lastPair = key
		return
	end
	if tonumber(recId) == tonumber(spellID) then
		sess.hits = (sess.hits or 0) + 1
		sess.leadSum = (sess.leadSum or 0) + lead
		sess.lastMatchT = now()
	else
		sess.misses = (sess.misses or 0) + 1
		local key = countPair(sess.pairs, recName, castName)
		-- 只保留前 40 个不同组合的快照, 避免内存无限增长
		if #sess.snapshots < 40 or (sess.pairs[key] or 0) <= 2 then
			table.insert(sess.snapshots, stateSnapshot({
				t = now() - sess.start,
				rec = recId,
				recName = recName,
				cast = spellID,
				castName = castName,
				lead = math.floor(lead * 100) / 100,
				profile = currentProfileName(HuaGuDuo.APL and HuaGuDuo.APL.key),
			}))
			if #sess.snapshots > 80 then table.remove(sess.snapshots, 1) end
		end
	end
end

frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
frame:SetScript("OnEvent", function(self, event, unit, a2, a3, a4, a5)
	if not sess then return end
	-- 签名兼容: 现代(unit, castGUID, spellID) / 旧版(unit, name, rank, lineID, spellID)
	local E = HuaGuDuo.Expansion
	local spellID
	if E and E.ParseSpellcastArgs then
		spellID = E.ParseSpellcastArgs(unit, a2, a3, a4, a5)
	elseif type(a3) == "number" then
		spellID = a3
	else
		spellID = a5
	end
	pcall(onCast, spellID)
end)

local function guardedTick(elapsed)
	if not sess then return end
	sess.frames = (sess.frames or 0) + 1
	--[2026-10-20 L7修复: 耗时统计放守卫层——早退路径也计入, 避免性能统计系统性低估]
	local t0 = now()
	local ok, err = pcall(sample)
	local dt = (now() - t0) * 1000
	sess.tickMS = (sess.tickMS or 0) + dt
	if dt > (sess.maxTickMS or 0) then sess.maxTickMS = dt end
	if not ok then
		sess.tickErrors = (sess.tickErrors or 0) + 1
		if sess.tickErrors <= 5 then print("花咕朵[shadow] 采样错误: " .. tostring(err)) end
	end
end

frame:SetScript("OnUpdate", function(self, elapsed)
	if not sess then self:Hide(); return end
	sess.acc = (sess.acc or 0) + elapsed
	if sess.acc >= 0.05 then
		sess.acc = 0
		guardedTick(elapsed)
	end
end)

local function buildReport()
	if not sess then return HuaGuDuoDB and HuaGuDuoDB.shadowReport end
	local apl = HuaGuDuo.APL
	local key = apl and apl.key or "unknown"
	local profile = currentProfileName(key)
	local duration = now() - sess.start
	local minutes = duration / 60
	local casts = sess.casts or 0
	local hits = sess.hits or 0
	local rate = casts > 0 and (100 * hits / casts) or 0
	local avgLead = hits > 0 and (sess.leadSum or 0) / hits or 0
	local lines = {}
	lines[#lines + 1] = string.format(
		"专精=%s 方案=%s 时长=%.1f分 采样=%d帧 施放=%d 命中=%d 错位=%d 无推荐施放=%d 命中率=%.1f%%",
		tostring(key), tostring(profile), minutes, sess.frames or 0, casts, hits,
		sess.misses or 0, sess.noRecCasts or 0, rate)
	lines[#lines + 1] = string.format(
		"推荐提前量: 平均=%.2f秒 最长=%.2f秒 推荐变更=%d cbErrors=%d 采样错误=%d",
		avgLead, sess.maxRecAge or 0, sess.recChanges or 0,
		(HuaGuDuo.Executor and HuaGuDuo.Executor.cbErrors) or 0, sess.tickErrors or 0)
	lines[#lines + 1] = string.format("性能: 采样总耗时=%.1fms 平均=%.3fms/帧 最大=%.3fms",
		sess.tickMS or 0, (sess.samples or 0) > 0 and (sess.tickMS or 0) / sess.samples or 0, sess.maxTickMS or 0)
	for _, rec in ipairs(topPairs(sess.pairs, 8)) do
		lines[#lines + 1] = string.format("错位x%d: 推荐<%s> → 实按<%s>", rec.count,
			tostring(rec.rec):gsub("|", ""), tostring(rec.cast):gsub("|", ""))
	end
	for i, snap in ipairs(sess.snapshots) do
		if i > 8 then break end
		lines[#lines + 1] = string.format(
			"  @%.2fs 推荐=%s → 实按=%s 提前=%.2fs hp=%s%% power=%s/%s range=%s aoe=%s gcd=%.2f combat=%s cast=%s",
			snap.t or 0, tostring(snap.recName), tostring(snap.castName), tonumber(snap.lead) or 0,
			tostring(snap.targetHP), tostring(snap.power), tostring(snap.powerMax),
			tostring(snap.range), tostring(snap.aoe), tonumber(snap.gcd) or -1,
			tostring(snap.combat), tostring(snap.cast))
	end
	return {
		text = table.concat(lines, "\n"),
		lines = lines,
		spec = key,
		profile = profile,
		duration = duration,
		frames = sess.frames or 0,
		samples = sess.samples or 0,
		casts = casts,
		hits = hits,
		mismatch = sess.misses or 0,
		noRecCasts = sess.noRecCasts or 0,
		hitRate = rate,
		avgLead = avgLead,
		maxRecAge = sess.maxRecAge or 0,
		cbErrors = (HuaGuDuo.Executor and HuaGuDuo.Executor.cbErrors) or 0,
		tickErrors = sess.tickErrors or 0,
	}
end

local function printReport(report)
	if type(report) ~= "table" then
		print("花咕朵[shadow] 暂无报告")
		return
	end
	if report.text then
		for line in (report.text .. "\n"):gmatch("(.-)\n") do print(line) end
	else
		print("花咕朵[shadow] 暂无报告")
	end
end

local function start()
	if sess then Shadow.cmd("stop") end
	HuaGuDuoDB = HuaGuDuoDB or {}
	sess = {
		start = now(), acc = 0, frames = 0, samples = 0, casts = 0, hits = 0, misses = 0,
		noRecCasts = 0, tickErrors = 0, recChanges = 0, leadSum = 0, maxRecAge = 0,
		tickMS = 0, maxTickMS = 0, pairs = {}, snapshots = {},
	}
	frame:Show()
	guardedTick(0)
	local apl = HuaGuDuo.APL
	local id, tex = currentRecommendation(apl or { ActionList = {} }, apl and buildTexMap(apl) or nil)
	print(string.format("花咕朵[shadow] 已启动 专精=%s 当前推荐=%s[%s]",
		tostring(apl and apl.key or "unknown"), tostring(spellName(id)), texLabel(tex)))
	print("花咕朵[shadow] 正常输出 1~3 分钟后 /hgd shadow stop 生成报告")
end

local function stop()
	if not sess then print("花咕朵[shadow] 当前未在运行"); return end
	frame:Hide()
	local report = buildReport()
	HuaGuDuoDB = HuaGuDuoDB or {}
	HuaGuDuoDB.shadowReport = report
	print("花咕朵[shadow] 已停止, 报告如下(已存 HuaGuDuoDB.shadowReport):")
	printReport(report)
	sess = nil
end

local function report()
	if sess then
		print("花咕朵[shadow] 运行中实时快照:")
		printReport(buildReport())
	else
		printReport(HuaGuDuoDB and HuaGuDuoDB.shadowReport)
	end
end

local function status()
	if not sess then
		local saved = HuaGuDuoDB and HuaGuDuoDB.shadowReport
		print("花咕朵[shadow] 未运行" .. (saved and "；已有上次报告, /hgd shadow report 查看" or ""))
		return
	end
	local casts = sess.casts or 0
	local rate = casts > 0 and (100 * (sess.hits or 0) / casts) or 0
	print(string.format("花咕朵[shadow] 运行中 专精=%s 时长=%.1f秒 采样=%d帧 施放=%d 命中=%d 错位=%d 无推荐=%d 命中率=%.1f%% cbErrors=%d 采样错误=%d",
		tostring(HuaGuDuo.APL and HuaGuDuo.APL.key or "unknown"), now() - sess.start, sess.frames or 0,
		casts, sess.hits or 0, sess.misses or 0, sess.noRecCasts or 0, rate,
		(HuaGuDuo.Executor and HuaGuDuo.Executor.cbErrors) or 0, sess.tickErrors or 0))
end

function Shadow.cmd(sub, rest)
	sub = (sub or ""):lower()
	rest = (rest or ""):match("^%s*(.-)%s*$")
	if sub == "start" then
		start()
	elseif sub == "stop" then
		stop()
	elseif sub == "report" then
		report()
	elseif sub == "status" or sub == "" then
		status()
	else
		print("花咕朵[shadow] 用法: /hgd shadow start | stop | report | status")
	end
end

function Shadow.isRunning() return sess ~= nil end

return Shadow
