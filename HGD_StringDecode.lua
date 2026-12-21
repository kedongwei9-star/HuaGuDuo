--[2026-11-02 外部模板导入: 社区通用导入串解码器.
-- 流程: 自定义base64解码 -> deflate解压 -> 序列化反序列化 -> 递归提取模板代码段.
-- 设计原则: 自包含纯Lua实现(不依赖任何外部库); 若运行时存在 LibStub 注册的
-- LibDeflate/LibSerialize 则优先复用(更稳健), 否则走内置实现.
-- 提取策略: 反序列化得到数据表后, 递归搜索所有字符串值, 命中模板特征词
-- (APLCallback / ActionList / APLActionList) 即认定为模板明文返回.]

local M = {}

-- ===== 外部导入串的base64字母表 (EncodeForPrint 口径) =====
-- 顺序: a-z, A-Z, 0-9, (, )  注意数字在字母之后!
local IMPORT_B64 = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789()"
--[2026-11-15 同步4.5: 旧世代WeakAuras(2.x, 未用LibDeflate)导出串用标准base64字母表.
-- 两种字母表索引顺序不同, 单一表解码另一种会静默丢字符→解压失败. 两种都建表, 解压失败时回退重试]
local STD_B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function makeB64Lookup(alphabet)
	local t = {}
	for i = 1, #alphabet do
		t[alphabet:sub(i, i)] = i - 1
	end
	return t
end
local b64_lookup = makeB64Lookup(IMPORT_B64)
local std_b64_lookup = makeB64Lookup(STD_B64)

-- 自定义base64解码 -> 字节数组({[1]=byte,...})
-- EncodeForPrint: 每4字符(24bit)->3字节, 首字符占最低6位
local function b64Decode(s, lookup)
	lookup = lookup or b64_lookup
	local out = {}
	local cache = 0
	local bitlen = 0
	for i = 1, #s do
		local v = lookup[s:sub(i, i)]
		if v then
			cache = cache + v * 2 ^ bitlen
			bitlen = bitlen + 6
			while bitlen >= 8 do
				local b = cache % 256
				out[#out + 1] = b
				cache = (cache - b) / 256
				bitlen = bitlen - 8
			end
		end
	end
	return out
end

-- ===== 纯Lua deflate inflate =====
-- 返回解压后的字节数组. 外部导入串使用 raw deflate(无zlib头).
-- 兼容zlib封装: 若首字节为0x78则跳过2字节CMF+FLG.
local function inflateZlib(data)
	local pos = 1
	if (data[1] or 0) == 0x78 then
		pos = 3 -- zlib头: 跳过CMF+FLG
	end
	local bitBuf = 0
	local bitCount = 0

	local function readBits(n)
		while bitCount < n do
			local b = data[pos] or 0
			pos = pos + 1
			bitBuf = bitBuf + b * 2 ^ bitCount
			bitCount = bitCount + 8
		end
		local val = bitBuf % 2 ^ n
		bitBuf = math.floor(bitBuf / 2 ^ n)
		bitCount = bitCount - n
		return val
	end

	-- 构建Huffman表: codeLengths为{[symbol]=length}
	-- canonical Huffman要求按symbol升序分配码字, 必须排序后遍历
	local function buildHuffman(codeLengths)
		local maxBits = 0
		local syms = {}
		for sym, len in pairs(codeLengths) do
			syms[#syms + 1] = sym
			if len > maxBits then maxBits = len end
		end
		table.sort(syms)
		local blCount = {}
		for i = 0, maxBits do blCount[i] = 0 end
		for _, len in pairs(codeLengths) do
			if len > 0 then blCount[len] = blCount[len] + 1 end
		end
		local nextCode = {}
		local code = 0
		blCount[0] = 0
		for bits = 1, maxBits do
			code = (code + blCount[bits - 1]) * 2
			nextCode[bits] = code
		end
		local table = {}
		for _, sym in ipairs(syms) do
			local len = codeLengths[sym]
			if len > 0 then
				table[nextCode[len]] = { sym = sym, len = len }
				nextCode[len] = nextCode[len] + 1
			end
		end
		return table, maxBits
	end

	local function decodeSymbol(huffTable, maxBits)
		local code = 0
		for len = 1, maxBits do
			code = code * 2 + readBits(1)
			local entry = huffTable[code]
			if entry and entry.len == len then
				return entry.sym
			end
		end
		return nil
	end

	-- 长度码额外位表 (257..285)
	local lengthBase = {}
	local lengthExtra = {}
	do
		local bases = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 }
		local extras = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 }
		for i = 1, 29 do
			lengthBase[256 + i] = bases[i]
			lengthExtra[256 + i] = extras[i]
		end
	end
	-- 距离码表 (0..29)
	local distBase = {}
	local distExtra = {}
	do
		local bases = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 }
		local extras = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 }
		for i = 0, 29 do
			distBase[i] = bases[i + 1]
			distExtra[i] = extras[i + 1]
		end
	end

	local output = {}
	local final = 0
	--[2026-10-19 质检修复G2: 畸形/恶意输入护栏. readBits保持越界补0兼容(合法流末尾半字节需容忍),
	-- 主循环加双重上限: pos越界(补0超8字节即判非法, 防空stored块死循环)与输出上限(8MB, 防zip炸弹撑爆内存).
	-- 两处护栏仅拦截畸形数据, 合法导入串解码路径不触及]
	while final == 0 do
		if pos > #data + 8 then error("inflate: unexpected end of data") end
		final = readBits(1)
		local btype = readBits(2)
		if btype == 0 then
			-- stored block: 对齐到字节
			bitBuf = 0
			bitCount = 0
			local len = (data[pos] or 0) + (data[pos + 1] or 0) * 256
			pos = pos + 4 -- 跳过LEN+NLEN
			for i = 1, len do
				output[#output + 1] = data[pos] or 0
				pos = pos + 1
			end
		elseif btype == 1 or btype == 2 then
			local litTable, distTable
			if btype == 1 then
				-- 固定Huffman
				local litLengths = {}
				for i = 0, 143 do litLengths[i] = 8 end
				for i = 144, 255 do litLengths[i] = 9 end
				for i = 256, 279 do litLengths[i] = 7 end
				for i = 280, 287 do litLengths[i] = 8 end
				litTable = buildHuffman(litLengths)
				local distLengths = {}
				for i = 0, 31 do distLengths[i] = 5 end
				distTable = buildHuffman(distLengths)
			else
				-- 动态Huffman
				local hlit = readBits(5) + 257
				local hdist = readBits(5) + 1
				local hclen = readBits(4) + 4
				local codeLenOrder = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }
				local clLengths = {}
				for i = 1, hclen do
					clLengths[codeLenOrder[i]] = readBits(3)
				end
				local clTable, clMax = buildHuffman(clLengths)
				-- 解码literal/length + distance的码长
				local allLengths = {}
				local idx = 0
				while idx < hlit + hdist do
					local sym = decodeSymbol(clTable, clMax)
					if sym < 16 then
						allLengths[idx] = sym
						idx = idx + 1
					elseif sym == 16 then
						local prev = allLengths[idx - 1] or 0
						local rep = readBits(2) + 3
						for _ = 1, rep do allLengths[idx] = prev; idx = idx + 1 end
					elseif sym == 17 then
						local rep = readBits(3) + 3
						for _ = 1, rep do allLengths[idx] = 0; idx = idx + 1 end
					elseif sym == 18 then
						local rep = readBits(7) + 11
						for _ = 1, rep do allLengths[idx] = 0; idx = idx + 1 end
					end
				end
				local litLengths = {}
				for i = 0, hlit - 1 do litLengths[i] = allLengths[i] end
				litTable = buildHuffman(litLengths)
				local distLengths = {}
				for i = 0, hdist - 1 do distLengths[i] = allLengths[hlit + i] end
				distTable = buildHuffman(distLengths)
			end
			local litMax = 15
			local distMax = 15
			while true do
				if #output > 8388608 then error("inflate: output too large") end
				local sym = decodeSymbol(litTable, litMax)
				if sym == nil then error("inflate: bad literal symbol") end
				if sym < 256 then
					output[#output + 1] = sym
				elseif sym == 256 then
					break
				else
					local len = lengthBase[sym] + readBits(lengthExtra[sym])
					local distSym = decodeSymbol(distTable, distMax)
					if distSym == nil then error("inflate: bad distance symbol") end
					local dist = distBase[distSym] + readBits(distExtra[distSym])
					local start = #output - dist + 1
					for i = 1, len do
						output[#output + 1] = output[start + i - 1]
					end
				end
			end
		else
			error("inflate: reserved block type")
		end
	end
	return output
end

-- 字节数组 -> 字符串
local function bytesToString(bytes)
	local parts = {}
	-- 按块拼接避免长字符串性能问题
	for i = 1, #bytes do
		parts[i] = string.char(bytes[i])
	end
	return table.concat(parts)
end

-- ===== AceSerializer 反序列化 (v1, ^分隔) =====
-- 输入为解压后的字符串, 输出Lua value
local function aceDeserialize(s)
	if s:sub(1, 3) ~= "^1^" then return nil, "非AceSerializer v1格式" end
	local pos = 4
	local function parseValue()
		-- 跳过开头的^分隔符(若存在)
		if s:sub(pos, pos) == "^" then pos = pos + 1 end
		local tchar = s:sub(pos, pos)
		pos = pos + 1
		if tchar == "N" then
			-- number: N<number>  下个^为分隔符
			local _, e, num = s:find("^([^^]*)", pos)
			if not _ then return nil end
			pos = e + 1
			return tonumber(num)
		elseif tchar == "S" then
			-- string: S<escaped data>  遇未转义^结束(消费该^作为下一字段分隔符)
			--[2026-11-04 同步修复: 转义符按AceSerializer官方口径为"~"(已核实):
			-- ~+char(n+64)=控制字符/空格, ~z=30, ~{=127(DEL), ~|=~自身, ~}=^分隔符.
			-- 原实现误用反斜杠(\n/\r), legacy串会残留~q字面量且串内~被吞]
			local str = ""
			while pos <= #s do
				local ch = s:sub(pos, pos)
				pos = pos + 1
				if ch == "~" then
					if pos > #s then return nil end --[截断护栏: ~后无字节属畸形输入]
					local nxt = s:sub(pos, pos)
					pos = pos + 1
					local nb = string.byte(nxt)
					if nxt == "z" then str = str .. string.char(30)
					elseif nxt == "{" then str = str .. string.char(127)
					elseif nxt == "|" then str = str .. "~"
					elseif nxt == "}" then str = str .. "^"
					elseif nb and nb < 122 then str = str .. string.char(nb - 64)
					else return nil end --[非法转义序列, 判畸形输入]
				elseif ch == "^" then
					break
				else
					str = str .. ch
				end
			end
			return str
		elseif tchar == "B" then
			return true
		elseif tchar == "b" then
			return false
		elseif tchar == "Z" then
			return nil
		elseif tchar == "T" then
			local tbl = {}
			while true do
				--[2026-10-20 H4修复: 截断输入护栏. 原循环仅靠"t"结尾跳出, 畸形数据EOF后
				-- pos只增不减→死循环卡死客户端. 越界即判非法返回nil(上层提示反序列化失败)]
				if pos > #s then return nil end
				-- 跳过可选的^分隔符
				if s:sub(pos, pos) == "^" then pos = pos + 1 end
				-- 表尾标记 t
				if s:sub(pos, pos) == "t" then
					pos = pos + 1
					if s:sub(pos, pos) == "^" then pos = pos + 1 end
					break
				end
				local k = parseValue()
				local v = parseValue()
				if k ~= nil then
					tbl[k] = v
				end
			end
			return tbl
		end
		return nil
	end
	return parseValue()
end

-- ===== LibSerialize 反序列化 (二进制格式) =====
-- 外部导入串使用该二进制序列化格式
-- 首字节为版本号(=1), 之后为对象流
local function libDeserialize(input)
	local inputLen = #input
	local pos = 1
	local stringRefs = {}
	local tableRefs = {}

	local function readBytes(n)
		local r = input:sub(pos, pos + n - 1)
		pos = pos + n
		return r
	end
	local function readByte()
		local b = input:byte(pos)
		pos = pos + 1
		return b
	end
	local function readInt(required)
		if required == 1 then return readByte() end
		local b = { input:byte(pos, pos + required - 1) }
		pos = pos + required
		local v = 0
		for i = 1, required do v = v * 256 + (b[i] or 0) end
		return v
	end
	local function stringToFloat(str)
		local b1, b2, b3, b4, b5, b6, b7, b8 = str:byte(1, 8)
		local sign = b1 > 0x7F and -1 or 1
		local expo = (b1 % 0x80) * 0x10 + math.floor(b2 / 0x10)
		local mant = ((((((b2 % 0x10) * 256 + b3) * 256 + b4) * 256 + b5) * 256 + b6) * 256 + b7) * 256 + b8
		if mant == 0 and expo == 0 then return sign * 0.0 end
		if expo == 0x7FF then return mant == 0 and sign * math.huge or 0/0 end
		return sign * (1.0 + mant / 4503599627370496.0) * 2 ^ (expo - 0x3FF)
	end
	local function addRef(refs, value)
		refs[#refs + 1] = value
	end
	local function readString(len)
		local v = readBytes(len)
		if len > 2 then addRef(stringRefs, v) end
		return v
	end

	local readObject -- 前向声明

	local function readTable(entryCount, value)
		if not value then
			value = {}
			addRef(tableRefs, value)
		end
		for _ = 1, entryCount do
			local k = readObject()
			local v = readObject()
			value[k] = v
		end
		return value
	end
	local function readArray(entryCount, value)
		if not value then
			value = {}
			addRef(tableRefs, value)
		end
		for i = 1, entryCount do
			value[i] = readObject()
		end
		return value
	end
	local function readMixed(arrayCount, mapCount)
		local value = {}
		addRef(tableRefs, value)
		readArray(arrayCount, value)
		readTable(mapCount, value)
		return value
	end

	function readObject()
		local value = readByte()
		if value % 2 == 1 then
			return (value - 1) / 2
		elseif value % 4 == 2 then
			local typ = (value - 2) / 4
			local count = math.floor(typ / 4)
			typ = typ % 4
			if typ == 0 then return readString(count)
			elseif typ == 1 then return readTable(count)
			elseif typ == 2 then return readArray(count)
			else return readMixed((count % 4) + 1, math.floor(count / 4) + 1) end
		elseif value % 8 == 4 then
			local packed = readByte() * 256 + value
			if value % 16 == 12 then return -(packed - 12) / 16
			else return (packed - 4) / 16 end
		else
			local typ = math.floor(value / 8)
			if typ == 0 then return nil
			elseif typ == 1 then return readInt(2)
			elseif typ == 2 then return -readInt(2)
			elseif typ == 3 then return readInt(3)
			elseif typ == 4 then return -readInt(3)
			elseif typ == 5 then return readInt(4)
			elseif typ == 6 then return -readInt(4)
			elseif typ == 7 then return readInt(7)
			elseif typ == 8 then return -readInt(7)
			elseif typ == 9 then return stringToFloat(readBytes(8))
			elseif typ == 10 then return tonumber(readBytes(readByte()))
			elseif typ == 11 then return -tonumber(readBytes(readByte()))
			elseif typ == 12 then return true
			elseif typ == 13 then return false
			elseif typ == 14 then return readString(readByte())
			elseif typ == 15 then return readString(readInt(2))
			elseif typ == 16 then return readString(readInt(3))
			elseif typ == 17 then return readTable(readByte())
			elseif typ == 18 then return readTable(readInt(2))
			elseif typ == 19 then return readTable(readInt(3))
			elseif typ == 20 then return readArray(readByte())
			elseif typ == 21 then return readArray(readInt(2))
			elseif typ == 22 then return readArray(readInt(3))
			elseif typ == 23 then return readMixed(readByte(), readByte())
			elseif typ == 24 then return readMixed(readInt(2), readInt(2))
			elseif typ == 25 then return readMixed(readInt(3), readInt(3))
			elseif typ == 26 then return stringRefs[readByte()]
			elseif typ == 27 then return stringRefs[readInt(2)]
			elseif typ == 28 then return stringRefs[readInt(3)]
			elseif typ == 29 then return tableRefs[readByte()]
			elseif typ == 30 then return tableRefs[readInt(2)]
			elseif typ == 31 then return tableRefs[readInt(3)]
			end
		end
	end

	local version = readByte()
	if version ~= 1 then return nil, "LibSerialize版本不支持: " .. tostring(version) end
	-- 读取所有顶层对象(通常只有一个表)
	local results = {}
	while pos <= inputLen do
		results[#results + 1] = readObject()
	end
	return results[1]
end

-- ===== 递归提取模板代码段 =====
--[2026-10-15 外部模板导入: 一份导入串可能含多段代码(公共接口+各专精模板), 必须按顺序全部执行.
-- 原findAPLCode只返回第一个匹配(接口文件), 导致公共接口函数未定义. 改为收集所有含标记的代码段并按序返回]
--[2026-11-15 同步4.5: 增补 aura_env.APL 标记, 覆盖以该表名组织循环的导入串]
local IMPORT_MARKERS = { "APLCallback", "ActionList", "aura_env.APL", "APLActionList", "local SpellId" }
local function findAPLCode(value, seen, list)
	seen = seen or {}
	list = list or {}
	local t = type(value)
	if t == "string" then
		for _, m in ipairs(IMPORT_MARKERS) do
			if value:find(m, 1, true) then
				table.insert(list, value)
				break
			end
		end
	elseif t == "table" then
		if seen[value] then return list end
		seen[value] = true
		-- 数组部分按序遍历(保证公共接口先于专精模板执行)
		local n = #value
		for i = 1, n do
			findAPLCode(value[i], seen, list)
		end
		-- 非数组键
		--[2026-10-20 M2修复: 哈希键pairs遍历顺序随Lua哈希种子跨会话随机, 多代码段拼接次序不定
		-- →同一导入串不同会话解码结果可能不同. 收集后按tostring排序保证确定性(仅影响新导入)]
		local hkeys = {}
		for k in pairs(value) do
			if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then
				hkeys[#hkeys + 1] = k
			end
		end
		table.sort(hkeys, function(a, b) return tostring(a) < tostring(b) end)
		for _, k in ipairs(hkeys) do
			findAPLCode(value[k], seen, list)
		end
	end
	return list
end

-- ===== 主解码入口 =====
-- 尝试用LibStub注册的库(若已加载), 失败则走内置实现
-- 导入串协议前缀: 社区模板通用的 "!WA:N!" 格式(纯外部数据格式标识)
local IMPORT_PREFIX = "!WA:"
function M.decodeImportString(input)
	if type(input) ~= "string" then return nil, "输入非字符串" end
	-- 去除BOM; 允许前后带说明文字(聊天/网页复制), 从第一个 !WA:n! 开始截取
	--[2026-11-15 同步4.5: 支持在整段文本里扫描 !WA:%d+! 前缀取出编码体]
	local s = input:gsub("^\239\187\191", "")
	if not s:match("^%s*" .. IMPORT_PREFIX:gsub("%p", "%%%0")) then
		local p = s:find("!WA:%d+!")
		if not p then
			return nil, "非可识别的导入字符串(缺少协议前缀)"
		end
		s = s:sub(p)
	end
	s = s:gsub("%s", "")
	-- 去掉前缀
	local encoded = s:match("^!WA:%d+!(.*)$")
	if not encoded or encoded == "" then
		return nil, "导入串内容为空"
	end

	-- 优先尝试 LibStub 注册的库
	local ok, libDeflate, libSerialize
	if LibStub then
		ok, libDeflate = pcall(function() return LibStub:GetLibrary("LibDeflate", true) end)
		if not ok then libDeflate = nil end
		ok, libSerialize = pcall(function() return LibStub:GetLibrary("LibSerialize", true) end)
		if not ok then libSerialize = nil end
	end

	local dataTable
	if libDeflate and libSerialize then
		local decoded = libDeflate:DecodeForPrint(encoded)
		if not decoded then return nil, "LibDeflate解码失败" end
		local decompressed = libDeflate:DecompressDeflate(decoded)
		if not decompressed then return nil, "LibDeflate解压失败" end
		local succ, result = libSerialize:Deserialize(decompressed)
		if not succ then return nil, "LibSerialize反序列化失败: " .. tostring(result) end
		dataTable = result
	else
		-- 内置实现
		--[2026-11-15 同步4.5: 先按LibDeflate字母表, 失败再按标准base64字母表重试,
		-- 覆盖旧世代WeakAuras导出串(见文件头字母表说明)]
		local function decodeBuiltin(lookup)
			local bytes = b64Decode(encoded, lookup)
			local iok, inflated = pcall(inflateZlib, bytes)
			if not iok then return nil, "解压失败: " .. tostring(inflated) end
			local str = bytesToString(inflated)
			-- 自动检测序列化格式: 首字节0x01=LibSerialize, 0x5E('^')=AceSerializer
			local firstByte = str:byte(1) or 0
			local succ, result
			if firstByte == 0x5E then
				succ, result = pcall(aceDeserialize, str)
			else
				succ, result = pcall(libDeserialize, str)
			end
			if not succ or not result then
				return nil, "反序列化失败: " .. tostring(result)
			end
			return result
		end
		local r1, e1 = decodeBuiltin(b64_lookup)
		if r1 then
			dataTable = r1
		else
			local r2, e2 = decodeBuiltin(std_b64_lookup)
			if r2 then
				dataTable = r2
			else
				return nil, e1 or e2
			end
		end
	end

	-- 递归提取所有模板代码段(按序)
	local segments = findAPLCode(dataTable)
	if not segments or #segments == 0 then
		return nil, "已解码但未找到模板代码(请确认导入内容是否为有效模板)"
	end
	--[2026-10-15 外部模板导入: 返回段列表而非拼接字符串.
	-- 原因: 一份导入串可含数十段代码, 拼接后局部变量超Lua5.1上限(200).
	-- APL_Importer需逐段loadstring+setfenv到同一env执行.
	-- 第二返回值=完整解码数据表(供诊断读取配置默认值等)]
	return segments, dataTable
end

-- 判断输入是否为外部导入串
function M.isImportString(input)
	if type(input) ~= "string" then return false end
	local s = input:gsub("^\239\187\191", "")
	if s:match("^%s*" .. IMPORT_PREFIX:gsub("%p", "%%%0")) then return true end
	--[2026-11-15 同步4.5: 允许前后带说明文字/引号(聊天或网页复制), 只要含完整 !WA:n!+正文]
	local p, e = s:find("!WA:%d+!")
	if p and e and (#s - e) >= 16 then return true end
	return false
end

HuaGuDuo = HuaGuDuo or {}
HuaGuDuo.StringDecode = M
return M
