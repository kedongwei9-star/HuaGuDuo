-- Extract Blizzard generated API documentation tables into JSON.
-- Usage: luajit tools/extract_apidocs.lua <manifest.txt> <out.json>
-- manifest.txt: one Lua documentation file path per line.
local manifestPath, outPath = arg[1], arg[2]
if not manifestPath or not outPath then
  io.stderr:write('usage: luajit extract_apidocs.lua <manifest.txt> <out.json>\n')
  os.exit(1)
end

local docs = {}
local currentFile = ''
APIDocumentation = {}
function APIDocumentation:AddDocumentationTable(t)
  t.__sourceFile = currentFile
  table.insert(docs, t)
end

local files = {}
for line in io.lines(manifestPath) do
  line = line:gsub('\r$', '')
  if line ~= '' then files[#files + 1] = line end
end
table.sort(files)

local loaded, failed = 0, 0
for _, path in ipairs(files) do
  currentFile = path
  local f, err = loadfile(path)
  if not f then
    failed = failed + 1
    io.stderr:write('LOADFAIL ' .. path .. ': ' .. tostring(err) .. '\n')
  else
    local ok, e = pcall(f)
    if not ok then
      failed = failed + 1
      io.stderr:write('RUNFAIL ' .. path .. ': ' .. tostring(e) .. '\n')
    else
      loaded = loaded + 1
    end
  end
end

local function esc(s)
  s = s:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n'):gsub('\r', '\\r'):gsub('\t', '\\t')
  return '"' .. s .. '"'
end

local function encode(v, depth)
  depth = depth or 0
  local t = type(v)
  if t == 'nil' then return 'null'
  elseif t == 'boolean' then return v and 'true' or 'false'
  elseif t == 'number' then
    if v ~= v then return 'null' end
    return tostring(v)
  elseif t == 'string' then return esc(v)
  elseif t == 'table' then
    if depth > 24 then return 'null' end
    local n = 0
    for k in pairs(v) do
      if type(k) ~= 'number' then n = -1; break end
      if k > n then n = k end
    end
    if n >= 0 then
      local parts = {}
      for i = 1, n do parts[#parts + 1] = encode(v[i], depth + 1) end
      return '[' .. table.concat(parts, ',') .. ']'
    else
      local parts = {}
      for k, val in pairs(v) do
        if type(k) == 'string' then
          parts[#parts + 1] = esc(k) .. ':' .. encode(val, depth + 1)
        end
      end
      table.sort(parts)
      return '{' .. table.concat(parts, ',') .. '}'
    end
  end
  return 'null'
end

local fh = assert(io.open(outPath, 'wb'))
fh:write('{"loaded":' .. loaded .. ',"failed":' .. failed .. ',"docs":' .. encode(docs) .. '}')
fh:close()
io.stderr:write('loaded=' .. loaded .. ' failed=' .. failed .. '\n')
