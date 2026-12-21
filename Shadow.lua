--[2026-10-16 影子双跑诊断: 默认关闭, 仅在/hgd shadow start后运行.
-- 零侵入: 不hook、不修改、不驱动虚空之花WA, 只通过WeakAuras官方API WeakAuras.GetRegion
-- 与WeakAurasSaved.displays只读WA当前图标, 再与花咕朵当前推荐图标静默比对.
-- 发布版可从HuaGuDuo.toc移除本文件; 缺失时UI仅提示"模块未加载", 不影响主链路.]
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

local function safeCall(fn, ...)
	if type(fn) ~= "function" then return false, nil end
	return pcall(fn, ...)
end

--[2026-10-16 建立当前APL"可推荐技能纹理集合": spell行读技能图标, macro行优先使用ActionList第4列固定图标.
-- WA出现但不属于该集合的纹理直接忽略, 避免其他WA区域/触发光环污染比对.]
local function buildTexMap(apl)
	if type(apl) ~= "table" or type(apl.ActionList) ~= "table" then return nil end
	local cached = mapCache[apl]
	if cached then return cached end
	local byId, byTex, texSet = {}, {}, {}
	local function put(id, tex)
		if id == nil or tex == nil then return end
		local key = normTex(tex)
		if not key or key == "" then return end
		byId[tostring(id)] = key
		byTex[key] = byTex[key] or {}
		byTex[key][tostring(id)] = true
		texSet[key] = true
	end
	for _, row in ipairs(apl.ActionList) do
		local id, kind, payload, icon = row[1], row[2], row[3], row[4]
		if kind == "spell" then
			local ok, tex = pcall(GetSpellTexture, id)
			if ok and tex then put(id, tex) end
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
						local ok, tex = pcall(GetSpellTexture, name)
						if ok and tex then put(id, tex) end
					end
				end
			end
		end
	end
	cached = { byId = byId, byTex = byTex, texSet = texSet }
	mapCache[apl] = cached
	return cached
end

local function objectTexture(obj)
	if type(obj) ~= "table" then return nil end
	if type(obj.GetTexture) == "function" then
		local ok, tex = pcall(obj.GetTexture, obj)
		if ok and tex then return tex end
	end
	return nil
end

local function regionTexture(region)
	if type(region) ~= "table" then return nil end
	for _, key in ipairs({ "icon", "iconTexture", "texture", "Texture" }) do
		local tex = objectTexture(region[key])
		if tex then return tex end
	end
	if type(region.GetTexture) == "function" then
		local ok, tex = pcall(region.GetTexture, region)
		if ok and tex then return tex end
	end
	return nil
end

local function regionVisible(region)
	if type(region) ~= "table" then return false end
	if type(region.IsShown) == "function" then
		local ok, shown = pcall(region.IsShown, region)
		if ok and shown then return true end
	end
	if type(region.IsVisible) == "function" then
		local ok, visible = pcall(region.IsVisible, region)
		if ok and visible then return true end
	end
	return false
end

local function waAPIGetRegion(id)
	local WA = _G.WeakAuras
	if type(WA) ~= "table" or type(WA.GetRegion) ~= "function" then return nil end
	local ok, region = pcall(WA.GetRegion, id)
	if ok then return region end
	return nil
end

local function waDisplayIDs()
	local ids, seen = {}, {}
	local sv = _G.WeakAurasSaved
	if type(sv) == "table" and type(sv.displays) == "table" then
		for id in pairs(sv.displays) do
			if type(id) == "string" then seen[id] = true; ids[#ids + 1] = id end
		end
	end
	-- 极少数情况下WeakAuras尚未把SV表交回全局, 但当前内存区域仍可读
	local WA = _G.WeakAuras
	if type(WA) == "table" and type(WA.displays) == "table" then
		for id in pairs(WA.displays) do
			if type(id) == "string" and not seen[id] then ids[#ids + 1] = id; seen[id] = true end
		end
	end
	table.sort(ids)
	return ids
end

local function resolveRegion(preferred, texSet)
	local WA = _G.WeakAuras
	if type(WA) ~= "table" or type(WA.GetRegion) ~= "function" then
		return nil, nil, "waMissing"
	end
	if preferred and preferred ~= "" then
		local region = waAPIGetRegion(preferred)
		if region then return region, preferred, regionVisible(region) and "visible" or "hidden" end
		local low = preferred:lower()
		for _, id in ipairs(waDisplayIDs()) do
			if id:lower() == low then
				region = waAPIGetRegion(id)
				if region then return region, id, regionVisible(region) and "visible" or "hidden" end
			end
		end
		return nil, preferred, "waMissing"
	end
	-- 自动选择: 优先"当前可见且图标属于本APL候选集"的区域, 避免拾取无关WA
	local fallbackVF, fallbackVisible
	for _, id in ipairs(waDisplayIDs()) do
		local region = waAPIGetRegion(id)
		local tex = region and regionTexture(region) or nil
		local key = tex and normTex(tex) or nil
		if region and key and texSet and texSet[key] and regionVisible(region) then
			return region, id, "visible"
		end
		local lid = id:lower()
		if region and (lid:find("vf", 1, true) and lid:find("core", 1, true)) then
			fallbackVF = fallbackVF or {}
			fallbackVF.region = region; fallbackVF.id = id; fallbackVF.visible = regionVisible(region)
		end
		if region and regionVisible(region) and tex and not fallbackVisible then
			fallbackVisible = { region = region, id = id, visible = true }
		end
	end
	if fallbackVF then return fallbackVF.region, fallbackVF.id, fallbackVF.visible and "visible" or "hidden" end
	if fallbackVisible then return fallbackVisible.region, fallbackVisible.id, "visible" end
	return nil, nil, "waMissing"
end

local function hgdRecommendation(apl, map)
	local Executor = HuaGuDuo.Executor
	if type(Executor) ~= "table" then return nil, nil, nil end
	local id = Executor.lastSpellID
	local tex = Executor.lastIcon
	if not tex and id and type(apl.ActionList) == "table" then
		for _, row in ipairs(apl.ActionList) do
			if tonumber(row[1]) == tonumber(id) then
				tex = row[4]
				if not tex and row[2] == "spell" then
					local ok, t = pcall(GetSpellTexture, id)
					if ok then tex = t end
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
		local hgd, wa = splitPair(key)
		arr[#arr + 1] = { key = key, count = count, hgd = hgd, wa = wa }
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

local function tick()
	if not sess then return end
	sess.frames = (sess.frames or 0) + 1
	local apl = HuaGuDuo.APL
	if type(apl) ~= "table" then
		sess.hgdMissing = (sess.hgdMissing or 0) + 1
		return
	end
	local map = buildTexMap(apl)
	if not map then
		sess.hgdMissing = (sess.hgdMissing or 0) + 1
		return
	end
	local region, regionID, regionStatus = resolveRegion(sess.preferredRegion, map.texSet)
		sess.regionID = regionID or sess.regionID
		if not region then
			--[2026-10-19 质检修复I4: region=nil时resolveRegion已返回"waMissing", 原逻辑误用_G.WeakAuras存在性判断导致WA已加载但找不到区域时错记为waHidden]
			sess.waMissing = (sess.waMissing or 0) + 1
			return
		end
	if regionStatus ~= "visible" then
		sess.waHidden = (sess.waHidden or 0) + 1
		return
	end
	local waTexRaw = regionTexture(region)
	local waTex = normTex(waTexRaw)
	if not waTex then
		sess.waHidden = (sess.waHidden or 0) + 1
		return
	end
	if not map.texSet[waTex] then
		sess.waUnknown = (sess.waUnknown or 0) + 1
		return
	end
	local hgdID, hgdTexRaw, hgdTex = hgdRecommendation(apl, map)
	if not hgdTex then
		sess.hgdMissing = (sess.hgdMissing or 0) + 1
		return
	end
	sess.compared = (sess.compared or 0) + 1
	sess.hgdTex = hgdTexRaw
	sess.waTex = waTexRaw
	if hgdTex == waTex then
		sess.match = (sess.match or 0) + 1
		sess.lastMatchT = now()
	else
		sess.rawMismatch = (sess.rawMismatch or 0) + 1
		-- 两边纹理都在当前APL候选集内才计为确认分歧; 未知纹理已在上方waUnknown忽略
		if map.texSet[hgdTex] then
			sess.confirmed = (sess.confirmed or 0) + 1
			local key = countPair(sess.pairs, hgdTex, waTex)
			if #sess.snapshots < 40 or (sess.pairs[key] or 0) <= 2 then
				table.insert(sess.snapshots, stateSnapshot({
					t = now() - sess.start,
					hgd = hgdID,
					hgdTex = texLabel(hgdTexRaw),
					waTex = texLabel(waTexRaw),
					region = regionID,
				}))
				if #sess.snapshots > 80 then table.remove(sess.snapshots, 1) end
			end
		end
	end
end

local function guardedTick()
	if not sess then return end
	--[2026-10-20 L7修复: 耗时统计从tick末尾移到守卫层——原实现早退路径(无APL/区域缺失/纹理不匹配)
	-- 不计入tickMS, 性能统计系统性低估; 移到这里后所有帧(含早退与报错帧)都被统计]
	local t0 = now()
	local ok, err = pcall(tick)
	local dt = (now() - t0) * 1000
	sess.tickMS = (sess.tickMS or 0) + dt
	if dt > (sess.maxTickMS or 0) then sess.maxTickMS = dt end
	if not ok then
		sess.tickErrors = (sess.tickErrors or 0) + 1
		if sess.tickErrors <= 5 then print("花咕朵[shadow] tick错误: " .. tostring(err)) end
	end
end

frame:SetScript("OnUpdate", function(self, elapsed)
	if not sess then self:Hide(); return end
	sess.acc = (sess.acc or 0) + elapsed
	if sess.acc >= 0.05 then
		sess.acc = 0
		guardedTick()
	end
end)

local function buildReport()
	if not sess then return HuaGuDuoDB and HuaGuDuoDB.shadowReport end
	local apl = HuaGuDuo.APL
	local key = apl and apl.key or "unknown"
	local profile = currentProfileName(key)
	local duration = now() - sess.start
	local minutes = duration / 60
	local lines = {}
	lines[#lines + 1] = string.format(
		"专精=%s profile=%s 对标区域=%s 时长=%.1f分 帧数=%d 一致=%d 原始不一致帧=%d 确认分歧=%d；tgtMissing=%d tgtHidden=%d tgtUnknown=%d hgdMissing=%d cbErrors=%d tickErrors=%d",
		tostring(key), tostring(profile), tostring(sess.regionID or "未命中"),
		minutes, sess.frames or 0, sess.match or 0, sess.rawMismatch or 0, sess.confirmed or 0,
		sess.waMissing or 0, sess.waHidden or 0, sess.waUnknown or 0, sess.hgdMissing or 0,
		(HuaGuDuo.Executor and HuaGuDuo.Executor.cbErrors) or 0, sess.tickErrors or 0)
	lines[#lines + 1] = string.format("性能: 总比对耗时=%.1fms 平均=%.3fms/帧 最大=%.3fms",
		sess.tickMS or 0, (sess.compared or 0) > 0 and (sess.tickMS or 0) / sess.compared or 0, sess.maxTickMS or 0)
	for _, rec in ipairs(topPairs(sess.pairs, 8)) do
		lines[#lines + 1] = string.format("分歧x%d: HGD=%s | 对标=%s", rec.count,
			tostring(rec.hgd):gsub("|", ""), tostring(rec.wa):gsub("|", ""))
	end
	for i, snap in ipairs(sess.snapshots) do
		if i > 8 then break end
		lines[#lines + 1] = string.format(
			"  @%.2fs hgd=%s[%s] tgt=[%s] hp=%s%% power=%s/%s range=%s aoe=%s gcd=%.2f combat=%s cast=%s",
			snap.t or 0, tostring(snap.hgd), tostring(snap.hgdTex), tostring(snap.waTex),
			tostring(snap.targetHP), tostring(snap.power), tostring(snap.powerMax),
			tostring(snap.range), tostring(snap.aoe), tonumber(snap.gcd) or -1,
			tostring(snap.combat), tostring(snap.cast))
	end
	return {
		text = table.concat(lines, "\n"),
		lines = lines,
		spec = key,
		profile = profile,
		region = sess.regionID,
		duration = duration,
		frames = sess.frames or 0,
		match = sess.match or 0,
		rawMismatch = sess.rawMismatch or 0,
		confirmed = sess.confirmed or 0,
		waMissing = sess.waMissing or 0,
		waHidden = sess.waHidden or 0,
		waUnknown = sess.waUnknown or 0,
		hgdMissing = sess.hgdMissing or 0,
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

local function start(preferred)
	if sess then Shadow.cmd("stop") end
	HuaGuDuoDB = HuaGuDuoDB or {}
	sess = {
		start = now(), acc = 0, frames = 0, compared = 0, match = 0, rawMismatch = 0, confirmed = 0,
		waMissing = 0, waHidden = 0, waUnknown = 0, hgdMissing = 0, tickErrors = 0,
		tickMS = 0, maxTickMS = 0, pairs = {}, snapshots = {}, preferredRegion = preferred,
	}
	frame:Show()
	guardedTick()
	local apl = HuaGuDuo.APL
	local map = apl and buildTexMap(apl) or nil
	local region, id, status = resolveRegion(preferred, map and map.texSet or {})
	local hgdID, hgdTex = hgdRecommendation(apl or {}, map)
	local waTex = region and regionTexture(region) or nil
	print(string.format("花咕朵[shadow] 已启动 对标区域=%s 状态=%s 专精=%s",
		tostring(id or preferred or "自动"), tostring(status), tostring(apl and apl.key or "unknown")))
	print(string.format("花咕朵[shadow] 首拍: HGD=%s[%s] 对标=[%s] %s",
		tostring(hgdID), texLabel(hgdTex), texLabel(waTex),
		(hgdTex and waTex and normTex(hgdTex) == normTex(waTex)) and "MATCH" or "WAIT/DIFF"))
end

local function stop()
	if not sess then print("花咕朵[shadow] 当前未在运行"); return end
	frame:Hide()
	local report = buildReport()
	HuaGuDuoDB = HuaGuDuoDB or {}
	HuaGuDuoDB.shadowReport = report
	print("花咕朵[shadow] 已停止, 报告如下(已存HuaGuDuoDB.shadowReport):")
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
	print(string.format("花咕朵[shadow] 运行中 区域=%s 时长=%.1f秒 帧数=%d 一致=%d 确认分歧=%d tgtMissing=%d tgtHidden=%d tgtUnknown=%d hgdMissing=%d cbErrors=%d tickErrors=%d",
		tostring(sess.regionID or "未命中"), now() - sess.start, sess.frames or 0, sess.match or 0,
		sess.confirmed or 0, sess.waMissing or 0, sess.waHidden or 0, sess.waUnknown or 0,
		sess.hgdMissing or 0, (HuaGuDuo.Executor and HuaGuDuo.Executor.cbErrors) or 0, sess.tickErrors or 0))
end

function Shadow.cmd(sub, rest)
	sub = (sub or ""):lower()
	rest = (rest or ""):match("^%s*(.-)%s*$")
	if sub == "start" then
		start(rest ~= "" and rest or nil)
	elseif sub == "stop" then
		stop()
	elseif sub == "report" then
		report()
	elseif sub == "status" or sub == "" then
		status()
	else
		print("花咕朵[shadow] 用法: /hgd shadow start [对标区域名] | stop | report | status")
	end
end

function Shadow.isRunning() return sess ~= nil end

return Shadow
