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

--[2026-12-30 总览修复(音色元数据单一来源): 音色/音量的 ID、显示名、分组、文件前缀只来自
-- Data/VoiceIndex.lua(生成物, 由 tools/gen_voice.py 写出), 本文件不再抄第二份;
-- 朗读范围(scope)三档是播放行为自带的枚举, 也只在下面定义一次(UI 通过 HuaGuDuo.Voice 读取).
-- 预设解析不到(索引缺失/音色或音量 key 不在索引里)时: 显式提示 + 计数, 禁止静默回落 female_calm]
local function buildCatalog()
	local cat = {
		voiceOrder = {}, voiceLabel = {}, voiceGroup = {}, voicePrefix = {},
		volumeOrder = {}, volumeLabel = {}, volumePrefix = {},
	}
	if type(IDX) ~= "table" then return cat end
	for _, v in ipairs(IDX.voices or {}) do
		if type(v) == "table" and type(v.key) == "string" and v.key ~= "" then
			cat.voiceOrder[#cat.voiceOrder + 1] = v.key
			cat.voiceLabel[v.key] = v.label or v.key
			cat.voiceGroup[v.key] = v.group or (v.key:match("^female") and "female" or "male")
			cat.voicePrefix[v.key] = v.prefix or v.key
		end
	end
	for _, v in ipairs(IDX.volumes or {}) do
		if type(v) == "table" and type(v.key) == "string" and v.key ~= "" then
			cat.volumeOrder[#cat.volumeOrder + 1] = v.key
			cat.volumeLabel[v.key] = v.label or v.key
			cat.volumePrefix[v.key] = v.prefix or v.key
		end
	end
	return cat
end
local CAT = buildCatalog()
V.catalog = CAT
V.voiceOrder, V.voiceLabel = CAT.voiceOrder, CAT.voiceLabel
V.voiceGroup, V.voicePrefix = CAT.voiceGroup, CAT.voicePrefix
V.volumeOrder, V.volumeLabel = CAT.volumeOrder, CAT.volumeLabel
V.volumePrefix = CAT.volumePrefix
V.scopeOrder = { "current", "next", "both" }
V.scopeLabel = { current = "当前", next = "下一个", both = "两者" }

local MIN_INTERVAL = 0.5      -- 两次朗读之间的最短间隔(用户要求 ≥0.5s)
local QUEUE_GAP = 0.9         -- "两者"模式下 当前→下一个 的间隔(近似一句技能名时长)
--[2026-12-30 总览修复(语音出口): 试听上限 2.5s(超过即停), 设置面板关闭时立即停]
V.PREVIEW_MAX = 2.5
local lastNotifyAt = 0
local queue = {}
local queueAt = 0
local ticker
local previewDriver, previewUntil

V.stats = {
	played = 0, missing = 0, throttled = 0, skipped = 0,
	lastPlayed = nil, lastMissing = nil, lastAt = 0,
	badPreset = 0, lastBadPreset = nil, preview = 0,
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

--[拼路径: 音色/音量的"文件前缀"只在索引里(见 catalog), 路径不再假设 key==目录名]
function V.presetPath(voice, vol, hash)
	local vp = V.voicePrefix[voice]
	local lp = V.volumePrefix[vol]
	if not vp or not lp then return nil end
	hash = hash or "0"
	return "Interface\\AddOns\\HuaGuDuo\\Media\\Voice\\" .. vp .. "\\" .. lp .. "\\" .. hash .. ".mp3"
end

--[全预设解析自检: 3 音色 × 3 音量 是否都能拼出路径(只读, 不发声).
-- 返回 ok, missing(list). 缺任何一个预设 = 设置页会显示出来但点不动, 必须显式暴露]
function V.verifyPresets()
	local missing, ok = {}, true
	for _, vk in ipairs(V.voiceOrder) do
		for _, lk in ipairs(V.volumeOrder) do
			if not V.presetPath(vk, lk, "0") then
				ok = false
				missing[#missing + 1] = tostring(vk) .. "/" .. tostring(lk)
			end
		end
	end
	return ok, missing
end

--[音色/音量预设在当前存档里无效时: 显式提示一次并计数, 绝不静默回落到 female_calm]
local warnedBadPreset = false
local function badPreset(voice, vol)
	V.stats.badPreset = (V.stats.badPreset or 0) + 1
	V.stats.lastBadPreset = tostring(voice) .. "/" .. tostring(vol)
	if not warnedBadPreset then
		warnedBadPreset = true
		print("花咕朵[朗读] 音色/音量预设无效(" .. tostring(voice) .. "/" .. tostring(vol)
			.. "), 已跳过播放; 用 /hgd voice list 查看可用预设")
	end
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
	local path = V.presetPath(d.ttsVoice, d.ttsVolume, hash)
	if not path then return badPreset(d.ttsVoice, d.ttsVolume) end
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

--[2026-12-30 总览修复(语音出口): 试听 / 停止.
-- 约束: 只 PlaySoundFile, 不碰受保护函数(战斗中调用也不产生 taint); 不弹任何 UI;
-- 试听最长 V.PREVIEW_MAX(2.5s), 到点自动停; 设置面板关闭时由 UI 侧回调 stopPreview 立即停]
local function ensurePreviewDriver()
	if previewDriver then return previewDriver end
	previewDriver = CreateFrame("Frame")
	previewDriver:SetScript("OnUpdate", function() V.previewTick() end)
	previewDriver:Hide()
	return previewDriver
end

--[试听计时: 到 2.5s 自动停(驱动帧与离线冒烟共用这一个入口)]
function V.previewTick()
	if previewUntil and GetTime() >= previewUntil then V.stopPreview() end
end
V.ensurePreviewDriver = ensurePreviewDriver

function V.stopPreview()
	local wasPreview = previewUntil ~= nil
	previewUntil = nil
	if previewDriver then previewDriver:Hide() end
	if not wasPreview then return end
	--[只在"确实有试听在播"时停通道, 避免面板关闭顺手掐掉正在播的推荐朗读;
	-- 3.3.5 起 PlaySoundFile(file, channel) 可用 StopSound(channel) 停同通道, 部分客户端没有
	-- StopSound 或通道名不同 → 全部 pcall 兜住(停不掉也不报错, 最长 2.5s 自然结束)]
	pcall(StopSound, "Dialog")
	pcall(StopSound, "Master")
end

--[试听入口(供 /hgd voice test 与设置页使用): 返回 ok, 说明/路径
-- voice/vol 省略时用当前存档音色/音量; name 省略时用 V.sample() 的代表性技能名]
function V.preview(name, voice, vol)
	local d = gdb()
	voice = voice or d.ttsVoice
	vol = vol or d.ttsVolume
	if not V.voicePrefix[voice] then
		return false, "音色无效: " .. tostring(voice) .. "(可用: " .. table.concat(V.voiceOrder, "/") .. ")"
	end
	if not V.volumePrefix[vol] then
		return false, "音量档无效: " .. tostring(vol) .. "(可用: " .. table.concat(V.volumeOrder, "/") .. ")"
	end
	if not name then name = V.sample() end
	local hash = name and hashOk(name)
	if not hash then
		return false, "技能名没有朗读音频: " .. tostring(name)
	end
	local path = V.presetPath(voice, vol, hash)
	V.stopPreview()
	if not tryPlay(path) then
		return false, "播放失败(可能缺音频文件): " .. tostring(path)
	end
	V.stats.preview = (V.stats.preview or 0) + 1
	V.stats.lastPreview = name
	V.stats.lastPreviewAt = GetTime()
	previewUntil = GetTime() + V.PREVIEW_MAX
	ensurePreviewDriver():Show()
	return true, path
end

--[试听用的代表性技能名: 优先取几个常见技能, 否则取索引里的第一个名字(确定性: 按 key 排序后取首个)]
function V.sample()
	if not V.available() then return nil end
	for _, nm in ipairs({ "冲锋", "寒冰箭", "闪现", "治疗术", "圣光术" }) do
		if V.has(nm) then return nm end
	end
	local first
	for nm in pairs(IDX.names) do
		if not first or nm < first then first = nm end
	end
	return first
end

--[停止: 清空队列 + 停试听(命令 /hgd voice stop 用)]
function V.stopAll()
	V.flush()
	V.stopPreview()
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
		previewing = previewUntil ~= nil,
		previewMax = V.PREVIEW_MAX,
		voices = V.voiceOrder,
		volumes = V.volumeOrder,
		scopes = V.scopeOrder,
		catalog = {
			voicePrefix = V.voicePrefix, volumePrefix = V.volumePrefix,
			voiceGroup = V.voiceGroup, voiceLabel = V.voiceLabel,
			volumeLabel = V.volumeLabel,
		},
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
