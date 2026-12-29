--[2026-12-29 技能朗读(用户新增): 客户端不能调系统 TTS, 也不能运行期合成语音,
-- 只能把技能名离线合成成音频随包分发, 运行期用 PlaySoundFile 播放.
-- 数据源: Data/VoiceIndex.lua(由 tools/gen_voice.py 从四端 APL 提取技能名后生成)
--         Media/Voice/<voice>/<vol>/<hash>.mp3(3 音色 × 3 音量)
-- 规则:
--   1) 只在"推荐变化"时读(由 UI 在 stateChanged 分支调用), 节流 ≥0.5s;
--   2) 音量: 客户端没有逐次播放音量 API(3.3.5 只有 PlaySoundFile(path, channel)), 三档为预生成增益文件;
--   3) 缺音频的技能名静默跳过并计数(不刷屏、不报错、不打断施法);
--   4) 只用 PlaySoundFile, 不碰受保护函数, 不产生 taint]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.Voice then return HuaGuDuo.Voice end
local Compat = HuaGuDuo.Compat

local V = {}
local IDX = HuaGuDuo.VoiceIndex

V.voiceOrder = { "female_calm", "female_bright", "male_calm" }
V.voiceLabel = { female_calm = "女声沉稳", female_bright = "女声明亮", male_calm = "男声沉稳" }
V.volumeOrder = { "low", "mid", "high" }
V.volumeLabel = { low = "低", mid = "中", high = "高" }
V.scopeOrder = { "current", "next", "both" }
V.scopeLabel = { current = "当前", next = "下一个", both = "两者" }

local MIN_INTERVAL = 0.5      -- 两次朗读之间的最短间隔(用户要求 ≥0.5s)
local QUEUE_GAP = 0.9         -- "两者"模式下 当前→下一个 的间隔(近似一句技能名时长)
local lastNotifyAt = 0
local queue = {}
local queueAt = 0
local ticker

V.stats = {
	played = 0, missing = 0, throttled = 0, skipped = 0,
	lastPlayed = nil, lastMissing = nil, lastAt = 0,
}

local function gdb()
	return _G.HuaGuDuoDB or {}
end

function V.available()
	return type(IDX) == "table" and type(IDX.names) == "table"
end

function V.has(name)
	return V.available() and IDX.names[name] ~= nil
end

--[宏文本里取第一个 /cast|/use 目标名(与 Executor 的宏名解析同一口径: 去条件括号/去分号后段)]
local function parseMacroName(text)
	text = tostring(text or ""):gsub("\\n", "\n")
	local first = text:match("/[Cc][Aa][Ss][Tt]%s+([^\r\n]+)") or text:match("/[Uu][Ss][Ee]%s+([^\r\n]+)")
	if not first then return nil end
	first = first:gsub("%[[^%]]*%]", " ")
	first = first:match("^([^,;]+)") or first
	first = first:gsub("^%s+", ""):gsub("%s+$", "")
	first = first:gsub("%(%s*等级%s*%d+%s*%)$", ""):gsub("%s+$", "")
	if first == "" then return nil end
	return first
end

--[把一次推荐解析成"该读哪个技能名": APL 行第三列(名字)优先, 其次客户端技能名, 最后宏里的 /cast 名.
-- 只返回索引里确实有音频的名字; 返回 nil = 缺音频(调用方静默跳过并计数)]
function V.resolveName(id, aplName)
	if type(aplName) == "string" and aplName ~= "" then
		if aplName:sub(1, 1) ~= "/" then
			if V.has(aplName) then return aplName end
		else
			local nm = parseMacroName(aplName)
			if nm and V.has(nm) then return nm end
		end
	end
	id = tonumber(id)
	if id and id > 0 then
		local rid = id
		if HuaGuDuo.Engine and HuaGuDuo.Engine.resolveID then
			rid = HuaGuDuo.Engine.resolveID(id) or id
		end
		local nm = Compat and Compat.SpellName and Compat.SpellName(rid)
		if nm and V.has(nm) then return nm end
	end
	return nil
end

--[索引校验 + 返回值校验的双门播放.
-- 2026-12-30 修复(c029de1 泰坦实测): 原来只用 pcall 判"调用没抛错",
-- 而 3.3.5 的 PlaySoundFile 在文件缺失时是"正常返回 false", pcall 仍是 true →
-- 缺文件既不计 missing 也不静默, QA 侧看到 noindex 但 missing=0. 现在:
--   1) 名字必须在索引里且哈希形态合法(索引校验);
--   2) PlaySoundFile 的 willPlay 显式返回 false 视为缺文件(返回值校验);
-- 两门任一不过都记 missing 并返回 false(调用方静默, 不刷屏).
-- 注: 少数客户端 PlaySoundFile 不返回 willPlay(nil) → 只能靠索引校验兜底, 这一点写进报告]
local function hashOk(name)
	if not V.available() then return nil end
	local h = IDX.names[name]
	if type(h) ~= "string" or h == "" then return nil end
	if not h:match("^[0-9a-f]+$") then return nil end
	return h
end

local function tryPlay(path)
	local okc, willPlay = pcall(PlaySoundFile, path, "Dialog")
	if okc and willPlay ~= false then return true end
	local ok2, will2 = pcall(PlaySoundFile, path, "Master")
	if ok2 and will2 ~= false then return true end
	return false
end

--[拼路径并播放; channel 优先 Dialog(语音通道), 失败回落 Master. 全程 pcall, 缺文件不报错]
function V.play(name)
	if not name then return false end
	local hash = hashOk(name)
	if not hash then
		V.stats.missing = V.stats.missing + 1
		V.stats.lastMissing = name
		V.stats.lastMissingAt = GetTime()
		return false
	end
	local d = gdb()
	local voice = V.voiceLabel[d.ttsVoice] and d.ttsVoice or "female_calm"
	local vol = V.volumeLabel[d.ttsVolume] and d.ttsVolume or "mid"
	local path = "Interface\\AddOns\\HuaGuDuo\\Media\\Voice\\" .. voice .. "\\" .. vol .. "\\" .. hash .. ".mp3"
	if tryPlay(path) then
		V.stats.played = V.stats.played + 1
		V.stats.lastPlayed = name
		V.stats.lastAt = GetTime()
		return true
	end
	--[索引有登记但客户端放不出来(文件缺失/编码不被支持) → 同样计入 missing, 静默]
	V.stats.missing = V.stats.missing + 1
	V.stats.lastMissing = name
	V.stats.lastMissingAt = GetTime()
	return false
end

--[队列推进: "两者"模式先读当前、0.9s 后读下一个; 队列空则停 ticker(不空转)]
local function stepQueue(dt)
	if #queue == 0 then
		if ticker then ticker:Hide() end
		return
	end
	queueAt = queueAt + (dt or 0)
	if queueAt < QUEUE_GAP then return end
	queueAt = 0
	local nm = table.remove(queue, 1)
	V.play(nm)
	if #queue == 0 and ticker then ticker:Hide() end
end

local function ensureTicker()
	if ticker then return ticker end
	ticker = CreateFrame("Frame")
	ticker:SetScript("OnUpdate", function(_, dt) stepQueue(dt) end)
	ticker:Hide()
	return ticker
end

--[对外唯一入口: 推荐变化时调用. isNoop=true(待机)不读; 节流按真实时间 ≥0.5s;
-- scope=current/next/both 决定读当前、下一个还是两者]
function V.notify(curId, curName, isNoop, nextId, nextName)
	local d = gdb()
	if d.ttsEnabled ~= true then return false end
	if isNoop then
		V.stats.skipped = V.stats.skipped + 1
		return false
	end
	local now = GetTime()
	if now - lastNotifyAt < MIN_INTERVAL then
		V.stats.throttled = V.stats.throttled + 1
		return false
	end
	local scope = V.scopeLabel[d.ttsScope] and d.ttsScope or "both"
	local names = {}
	if scope ~= "next" then
		local nm = V.resolveName(curId, curName)
		if nm then names[#names + 1] = nm end
	end
	if scope ~= "current" then
		local nm = V.resolveName(nextId, nextName)
		if nm and (scope == "both") and names[1] == nm then nm = nil end
		if nm then names[#names + 1] = nm end
	end
	if #names == 0 then
		V.stats.missing = V.stats.missing + 1
		V.stats.lastMissing = tostring(curName or curId or "?")
		return false
	end
	lastNotifyAt = now
	-- 立即读第一个, 其余入队; 队列由内部 OnUpdate 按 QUEUE_GAP 推进
	queue = {}
	V.play(names[1])
	for i = 2, #names do queue[#queue + 1] = names[i] end
	if #queue > 0 then
		queueAt = 0
		ensureTicker():Show()
	end
	return true
end

--[审计口: 冒烟/诊断读取(只读)]
function V.state()
	local d = gdb()
	return {
		enabled = d.ttsEnabled == true,
		voice = d.ttsVoice,
		volume = d.ttsVolume,
		scope = d.ttsScope,
		available = V.available(),
		indexed = V.available() and (IDX.files or nil) or 0,
		names = V.available() and (function() local n = 0 for _ in pairs(IDX.names) do n = n + 1 end return n end)() or 0,
		queued = #queue,
		throttle = MIN_INTERVAL,
		stats = V.stats,
	}
end

function V.flush()
	queue = {}
	if ticker then ticker:Hide() end
end

HuaGuDuo.Voice = V
HuaGuDuo.voicePlay = V.play
return V
