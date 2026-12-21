--[2026-10-21 4.2新增: HGD_Profiles.lua——多配置档案/皮肤预设/跨角色短码共享;
-- 惰性加载, 不创建Frame, 仅提供数据操作函数供UI调用]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.Profiles then return HuaGuDuo.Profiles end

local Profiles = {}
HuaGuDuo.Profiles = Profiles

local db = _G.HuaGuDuoDB or {}

--[2026-10-21 档案字段白名单: 与export/import保持一致, 防止任意key注入]
local profileKeys = {
enabled=true, keybind=true, keybind2=true, scale=true, alpha=true,
showCD=true, showName=true, showBorder=true, glowReady=true, dimCooldown=true,
showIcon=true, lockPos=true, autoRacial=true, autoTrinket=true, autoPotion=true,
disableAOE=true, targetMode=true, skin=true, skinCustom=true,
burstFlags=true, healFlags=true, decisionFlags=true, burstPolicy=true,
--[2026-10-31 技能级自动释放开关随档案/短码一并保存与恢复]
castOff=true,
sounds=true, raidCD=true,
}

local function deepCopy(src, dst)
dst = dst or {}
for k, v in pairs(src) do
if type(v) == "table" then
dst[k] = deepCopy(v, dst[k] or {})
else
dst[k] = v
end
end
return dst
end

local function shallowCopyFiltered(src, keys)
local out = {}
for k in pairs(keys) do
local v = src[k]
if v ~= nil then
if type(v) == "table" then out[k] = deepCopy(v) else out[k] = v end
end
end
return out
end

function Profiles.getDB()
if not db or db ~= _G.HuaGuDuoDB then db = _G.HuaGuDuoDB or {} end
return db
end

function Profiles.list()
local d = Profiles.getDB()
d.profiles = d.profiles or {}
local out = {}
for name in pairs(d.profiles) do out[#out+1] = name end
table.sort(out)
return out
end

function Profiles.save(name)
if not name or name == "" then return false, "档案名不能为空" end
local d = Profiles.getDB()
d.profiles = d.profiles or {}
d.profiles[name] = shallowCopyFiltered(d, profileKeys)
return true
end

function Profiles.load(name)
local d = Profiles.getDB()
d.profiles = d.profiles or {}
local p = d.profiles[name]
if not p then return false, "档案不存在: " .. tostring(name) end
for k in pairs(profileKeys) do
local v = p[k]
if v ~= nil then
if type(v) == "table" then d[k] = deepCopy(v) else d[k] = v end
end
end
d.activeProfile = name
return true
end

function Profiles.delete(name)
local d = Profiles.getDB()
d.profiles = d.profiles or {}
if not d.profiles[name] then return false, "档案不存在: " .. tostring(name) end
d.profiles[name] = nil
if d.activeProfile == name then d.activeProfile = nil end
return true
end

function Profiles.rename(oldName, newName)
local d = Profiles.getDB()
d.profiles = d.profiles or {}
local p = d.profiles[oldName]
if not p then return false, "档案不存在: " .. tostring(oldName) end
if d.profiles[newName] then return false, "档案名已存在: " .. tostring(newName) end
d.profiles[newName] = p
d.profiles[oldName] = nil
if d.activeProfile == oldName then d.activeProfile = newName end
return true
end

--[2026-10-21 短码共享: 复用 HGD_StringDecode 的序列化/压缩链路;
-- 仅序列化白名单字段, 前缀!HGD:2!]
local function getSerializeLibs()
local AceSerializer = LibStub and LibStub("AceSerializer-3.0", true)
local LibDeflate = LibStub and LibStub("LibDeflate", true)
return AceSerializer, LibDeflate
end

function Profiles.encode()
local d = Profiles.getDB()
local payload = shallowCopyFiltered(d, profileKeys)
payload._v = 2 --[短码版本号, 后续兼容用]
local AceSerializer, LibDeflate = getSerializeLibs()
if not AceSerializer or not LibDeflate then return nil, "AceSerializer/LibDeflate 不可用" end
local serialized = AceSerializer:Serialize(payload)
local compressed = LibDeflate:CompressDeflate(serialized)
local encoded = LibDeflate:EncodeForPrint(compressed)
return "!HGD:2!" .. encoded
end

function Profiles.decode(str)
if type(str) ~= "string" then return nil, "输入必须是字符串" end
if not str:match("^!HGD:2!") then return nil, "无效的花咕朵短码(需以!HGD:2!开头)" end
local encoded = str:sub(9)
local AceSerializer, LibDeflate = getSerializeLibs()
if not AceSerializer or not LibDeflate then return nil, "AceSerializer/LibDeflate 不可用" end
local compressed = LibDeflate:DecodeForPrint(encoded)
if not compressed then return nil, "短码解码失败(base64)" end
local serialized = LibDeflate:DecompressDeflate(compressed)
if not serialized then return nil, "短码解压失败" end
local ok, payload = AceSerializer:Deserialize(serialized)
if not ok or type(payload) ~= "table" then return nil, "短码反序列化失败" end
return payload
end

function Profiles.apply(str)
local payload, err = Profiles.decode(str)
if not payload then return false, err end
local d = Profiles.getDB()
for k in pairs(profileKeys) do
local v = payload[k]
if v ~= nil then
if type(v) == "table" then d[k] = deepCopy(v) else d[k] = v end
end
end
return true
end

return Profiles
