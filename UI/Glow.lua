--[2026-11-22 新增 HGD_Glow.lua: LibCustomGlow 统一接入封装 + 无库降级.
-- 对外 Start(frame, semantic, key)/Stop(frame, key); 语义色集中管理, 调用方不直接碰 LCG.
-- 无 LCG 时降级为 ADD 发光子纹理 OnUpdate 呼吸, 保证核心功能不依赖第三方库.]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.Glow then return HuaGuDuo.Glow end
local Glow = HuaGuDuo.Glow or {}
HuaGuDuo.Glow = Glow

-- 语义色表(0-1), 与三套主题语义口径一致
local SEMANTIC = {
  ready = { 1.0, 0.82, 0.0, 1 },     -- 可用/金
  proc = { 1.0, 0.502, 0.0, 1 },     -- 触发/橙
  interrupt = { 1.0, 0.125, 0.125, 1 }, -- 打断/红
  dispel = { 0.251, 0.878, 0.816, 1 },  -- 驱散/青
  defense = { 0.125, 1.0, 0.125, 1 },   -- 防御/绿
}
Glow.SEMANTIC = SEMANTIC

local function getLCG()
  if LibStub then return LibStub("LibCustomGlow-1.0", true) end
  return nil
end

-- 降级状态: frame -> { tex, driver, active }
local fallback = {}

local function stopFallback(frame)
  local st = fallback[frame]
  if not st then return end
  if st.driver then st.driver:SetScript("OnUpdate", nil) end
  if st.tex then st.tex:Hide() end
  st.active = false
end

local function startFallback(frame, color)
  local st = fallback[frame]
  if not st then
    local tex = frame:CreateTexture(nil, "OVERLAY")
    tex:SetTexture("Interface\\Buttons\\WHITE8X8")
    tex:SetBlendMode("ADD")
    tex:SetPoint("TOPLEFT", frame, "TOPLEFT", -3, 3)
    tex:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 3, -3)
    local driver = CreateFrame("Frame")
    st = { tex = tex, driver = driver, active = false }
    fallback[frame] = st
    local t = 0
    driver:SetScript("OnUpdate", function(_self, dt)
      t = t + dt
      -- 呼吸 0.2~0.8 alpha
      local a = 0.2 + 0.6 * (0.5 + 0.5 * math.sin(t * 3))
      tex:SetVertexColor(color[1], color[2], color[3], a)
    end)
  end
  st.tex:SetVertexColor(color[1], color[2], color[3], 0.5)
  st.tex:Show()
  st.active = true
end

--[2026-11-22 启动发光: semantic 见 SEMANTIC; key 支持同帧多发光, 默认 "hgd"]
function Glow.Start(frame, semantic, key)
  if type(frame) ~= "table" then return false end
  local color = SEMANTIC[semantic] or SEMANTIC.ready
  key = key or "hgd"
  local LCG = getLCG()
  if LCG and LCG.PixelGlow_Start then
    -- N=4 线, frequency=0.8, length=8, th=1; 与外部方案 PixelGlow 规格对齐
    LCG.PixelGlow_Start(frame, color, 4, 0.8, 8, 1, nil, nil, nil, key)
    return true
  end
  startFallback(frame, color)
  return false
end

function Glow.Stop(frame, key)
  if type(frame) ~= "table" then return end
  key = key or "hgd"
  local LCG = getLCG()
  if LCG and LCG.PixelGlow_Stop then LCG.PixelGlow_Stop(frame, key) end
  stopFallback(frame)
end

function Glow.HasLibrary()
  return getLCG() ~= nil
end
