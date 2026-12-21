--[[
  花咕朵 UI (HuaGuDuo UI) — 极简现代风重做版
  多版本自适应 (MoP 5.5.4 / TBC 2.5.6 / 经典60 1.15.9 共用; WLK时光服3.8.0 同逻辑)
  版本分支: 无(grep 复核仅 5 处 C_UnitAuras 诊断匹配且已 pcall; 纯 CreateTexture 方案, 无 BackdropTemplate;
            爆发面板动态读 HuaGuDuo.BurstDefs[key] 与 APL.config, 无硬编码专精/技能数据, 故三版本同字节可用)
  设计语言:
    1) 扁平克制: 深灰蓝底 + 细边框 + 中性强调线, 弱化大面积金/紫, 信息优先
    2) 强调色仅用于"语义": 就绪(微金)、结构线(钢蓝)、文字(冷白/灰)
    3) 无任何残留 grip/cornerBtn; 配置面板仅 /hgd 打开, 绝无自动弹出
    4) 纯 CreateTexture + WHITE8X8 (跨版本, 不依赖 SetBackdrop)
    5) 全部设置持久化 HuaGuDuoDB, 重载保留
  结构: 主面板(推荐技能) + 配置面板(/ly)
  Slash: /hgd(开面板) /hgd diag /hgd log /hgd detect /hgd data /hgd verifyids /hgd db
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.UI then return HuaGuDuo.UI end

local Engine = HuaGuDuo.Engine
local Executor = HuaGuDuo.Executor
local updateStatusText   -- I9 状态行, 运行时赋值

local UI = {}
HuaGuDuoDB = HuaGuDuoDB or {}
-- [迁移兼容] 若新DB为空且旧LianYunDB存在, 深拷贝迁移玩家配置, 后续版本移除
if (type(HuaGuDuoDB) ~= "table" or next(HuaGuDuoDB) == nil) and type(LianYunDB) == "table" and next(LianYunDB) ~= nil then
    local function deepCopy(src)
        local dst = {}
        for k, v in pairs(src) do
            if type(v) == "table" then dst[k] = deepCopy(v) else dst[k] = v end
        end
        return dst
    end
    HuaGuDuoDB = deepCopy(LianYunDB)
end
local db = HuaGuDuoDB

-- ===== 默认设置 (全部持久化) =====
db.enabled      = db.enabled      ~= nil and db.enabled or true
db.keybind      = db.keybind      or "F8"
if db.keybind == "ALT-1" then db.keybind = "F8" end   -- 旧默认迁移
db.scale        = db.scale        or 1.0
db.alpha        = db.alpha        ~= nil and db.alpha or 0.6
db.showCD       = db.showCD       ~= nil and db.showCD or true
db.showName     = db.showName     ~= nil and db.showName or true
db.showBorder   = db.showBorder   ~= nil and db.showBorder or true
db.glowReady    = db.glowReady     ~= nil and db.glowReady or true
db.dimCooldown  = db.dimCooldown   ~= nil and db.dimCooldown or true
db.autoBurst    = db.autoBurst     ~= nil and db.autoBurst or true
db.autoRacial   = db.autoRacial    ~= nil and db.autoRacial or true
db.autoTrinket  = db.autoTrinket   ~= nil and db.autoTrinket or true
db.autoPotion   = db.autoPotion    ~= nil and db.autoPotion or true
db.poolSize     = db.poolSize      or 500
db.throttleInterval = db.throttleInterval ~= nil and db.throttleInterval or 0.05  -- 决策节流(秒, Hekili机制)
db.cooldownClash = db.cooldownClash ~= nil and db.cooldownClash or 0              -- 冷却冲突阈值(秒, 0=关, Hekili机制)
db.showIcon     = db.showIcon     ~= nil and db.showIcon or true  -- 主图标默认显示(可点/可拖/右键开面板)
db.x            = db.x            or -200
db.y            = db.y            or 100
db.burstFlags = db.burstFlags or {}   -- 每个爆发技能独立开关(config键 -> true/false, 缺省视为开)
db.healFlags = db.healFlags or {}     -- 治疗辅助(减伤/驱散/回蓝)独立开关(config键 -> true/false, 缺省视为关, 防误操作)
db.decisionFlags = db.decisionFlags or {} -- 输出决策(打断/AOE/特殊机制)独立开关(config键 -> true/false, 缺省沿用 DecisionMap 默认)
db.lockPos = db.lockPos or false          -- 锁定主面板位置(防脱战误拖, I4)

if Executor and Executor.setEnabled then Executor.setEnabled(db.enabled) end

-- ============================================================
-- 主题常量 (统一, 一处修改全局生效)
-- ============================================================
local C = {
    surface      = { 0.06, 0.07, 0.09, 0.86 },  -- 面板表面(深灰蓝)
    surfaceHi    = { 0.09, 0.10, 0.13, 0.96 },  -- 配置面板表面(更深)
    border       = { 0.16, 0.18, 0.24, 0.9 },   -- 外框(中性细)
    line         = { 0.20, 0.22, 0.29, 0.55 },  -- 分隔线
    accent       = { 0.40, 0.50, 0.68, 1.0 },   -- 结构强调(钢蓝)
    ready        = { 0.82, 0.72, 0.35, 0.9 },   -- 就绪(微金, 克制)
    readyDim     = { 0.82, 0.72, 0.35, 0.0 },
    textHi       = { 0.92, 0.93, 0.95 },        -- 主文字(冷白)
    textMid      = { 0.66, 0.70, 0.76 },        -- 次文字(灰)
    textAccent   = { 0.80, 0.84, 0.90 },        -- 标题/强调文字
    checkOff     = { 0.16, 0.18, 0.24, 0.9 },
    checkOn      = { 0.40, 0.50, 0.68, 1.0 },
    iconDim      = { 0.42, 0.44, 0.48, 1.0 },
}
local WHITE = "Interface\\Buttons\\WHITE8X8"

local function cv(t, a) return t[1], t[2], t[3], a or t[4] end

-- 统一界面正文小字号: 除标题(花咕朵输出助手)与关闭按钮(×)外, 所有文字按钮/文本尽量小
--   保留原字体与旗标, 仅覆盖字号; pt 缺省 11(紧凑可读)
local UI_TEXT_PT = 11
local function setSmall(fs, pt)
    local font, _, flags = fs:GetFont()
    fs:SetFont(font, pt or UI_TEXT_PT, flags)
    return fs
end

-- ============================================================
-- 主面板 (推荐技能图标)
-- ============================================================
local panel = CreateFrame("Frame", "HuaGuDuoPanel", UIParent)
panel:SetSize(58 * db.scale, 58 * db.scale)
panel:SetPoint("CENTER", UIParent, "CENTER", db.x, db.y)
panel:EnableMouse(true)
panel:SetMovable(true)

-- 中心施放区同步: castBtn 由 Executor 稍后创建, 这里在 panel 尺寸变化时同步其中心60%覆盖
--   (castBtn 铺满时左键按下即被施放抢占, 边缘拖动失效; 缩到中心后点边缘=拖动, 点中心=施放)
local function resizeCastBtn()
    local cb = _G.HuaGuDuoCastButton
    if cb then
        cb:SetPoint("CENTER", panel, "CENTER", 0, 0)
        cb:SetSize(panel:GetWidth() * 0.6, panel:GetHeight() * 0.6)
    end
end

-- 表面: 深灰蓝, 带轻微上部高光(现代扁平感)
local bg = panel:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints(panel)
bg:SetTexture(WHITE)
bg:SetVertexColor(cv(C.surface))
local bgTop = panel:CreateTexture(nil, "BACKGROUND")
bgTop:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
bgTop:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
bgTop:SetHeight(1)
bgTop:SetTexture(WHITE)
bgTop:SetVertexColor(0.35, 0.42, 0.55, 0.5)  -- 顶部冷光细线

-- 技能图标
local icon = panel:CreateTexture(nil, "ARTWORK")
icon:SetPoint("TOPLEFT", 3, -3)
icon:SetPoint("BOTTOMRIGHT", -3, 3)
icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")

-- 就绪外框 (微金细框, 克制动效, 非大面积铺光)
local glow = panel:CreateTexture(nil, "BORDER")
glow:SetPoint("TOPLEFT", panel, "TOPLEFT", 1, -1)
glow:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -1, 1)
glow:SetTexture(WHITE)
glow:SetVertexColor(cv(C.readyDim))
glow:Hide()

-- 冷却转圈 (原生, 只转圈不显示数字)
local cooldown = CreateFrame("Cooldown", "HuaGuDuoCooldown", panel, "CooldownFrameTemplate")
cooldown:SetAllPoints(icon)
cooldown:SetFrameLevel(panel:GetFrameLevel() + 5)
cooldown:SetFrameStrata(panel:GetFrameStrata())
cooldown:SetHideCountdownNumbers(true)
-- 时光服Cooldown C层可能不遵守SetHideCountdownNumbers(实测仍显示秒数"2"):
--   双保险: SetMinimumCountdownDuration(毫秒)设极大为24h, 任何剩余时长都低于阈值 -> 冷却数字永不显示
cooldown:SetMinimumCountdownDuration(86400000)
cooldown:EnableMouse(false)

-- 技能名 (底部, 可开关)
local label = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
setSmall(label)
label:SetPoint("BOTTOM", panel, "BOTTOM", 0, -4)
label:SetTextColor(cv(C.textMid))
label:SetText("")

-- 待机文字图标: 无残血目标时, 用"无残血目标"文字替换问号图标, 居中显示在图标框内
--  字号随图标框尺寸动态缩放: "无残血"3字(最宽)宽度铺满面板 ~90%, 让文字填满图标(醒目, 一眼可读)
local noopLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
local _nf = noopLabel:GetFont()
local noopPt = 0
local function fitNoop()
    local w = panel:GetWidth() or 52
    local pt = math.max(16, math.floor(w * 0.90 / 3))  -- 3字满宽; 下限16保证最小可读醒目
    if pt ~= noopPt then
        noopPt = pt
        noopLabel:SetFont(_nf, pt, "OUTLINE")
    end
end
noopLabel:SetFont(_nf, 16, "OUTLINE")
noopLabel:SetPoint("CENTER", panel, "CENTER", 0, 0)
noopLabel:SetJustifyH("CENTER")
noopLabel:SetTextColor(0.95, 0.82, 0.42, 1)  -- 暖金, 与品牌呼应
noopLabel:SetText("无残血\n目标")
noopLabel:Hide()

-- 品牌水印: "花咕朵" 显示于技能图标框上方(居中, 小字outline, 不进图标框内)
local brand = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
brand:SetPoint("BOTTOM", panel, "TOP", 0, 3)
brand:SetJustifyH("CENTER")
local _bf = brand:GetFont()
brand:SetFont(_bf, 11, "OUTLINE")
brand:SetTextColor(0.85, 0.72, 0.40, 0.9)   -- 暖金(与插件图标金色呼应)
brand:SetText("花咕朵")
-- 水印字号随主面板缩放(A1): 缩放越大水印越大, 保底0.8倍防过小; 由 scale 滑块即时调用
local function applyBrandScale(v)
    local s = math.max(0.8, v or db.scale or 1)
    brand:SetFont(_bf, math.floor(11 * s), "OUTLINE")
end
applyBrandScale(db.scale)

-- 细边框 (4条, db.showBorder 控制, 中性色)
local edges = {}
local function makeEdge(anchor)
    local e = panel:CreateTexture(nil, "BORDER")
    e:SetTexture(WHITE)
    e:SetVertexColor(cv(C.border))
    if anchor == "TOP" then
        e:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
        e:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
        e:SetHeight(1); e:SetPoint("TOP", panel, "TOP", 0, -0.5)
    elseif anchor == "BOTTOM" then
        e:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 0)
        e:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
        e:SetHeight(1); e:SetPoint("BOTTOM", panel, "BOTTOM", 0, 0.5)
    elseif anchor == "LEFT" then
        e:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
        e:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 0)
        e:SetWidth(1); e:SetPoint("LEFT", panel, "LEFT", 0.5, 0)
    else
        e:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
        e:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
        e:SetWidth(1); e:SetPoint("RIGHT", panel, "RIGHT", -0.5, 0)
    end
    edges[#edges + 1] = e
end
makeEdge("TOP"); makeEdge("BOTTOM"); makeEdge("LEFT"); makeEdge("RIGHT")

-- 拖动主面板 (标准 StartMoving/StopMovingOrSizing; 左键拖动; 右键单击打开配置面板)
-- 说明: 之前用手动 GetCursorPosition+SetPoint 拖动, 坐标系换算不匹配导致拖动后 panel 跑飞/看不到;
--       改用引擎级 StartMoving 由系统管理位置, 稳定且不会跑出屏。castBtn 仅覆盖中心施放,
--       边缘(panel 本体)拖动与中心施放互不冲突。
panel:SetScript("OnMouseDown", function(self, b)
    if b == "LeftButton" then
        if InCombatLockdown() or db.lockPos then return end  -- 战斗中或已锁定位置时不拖动(防误拖移位)
        self.lmb = true
        self.lmbT = GetTime()
        self:StartMoving()
    end
end)
panel:SetScript("OnMouseUp", function(self, b)
    if b == "LeftButton" and self.lmb then
        self.lmb = false
        self:StopMovingOrSizing()
        -- 拖动后保存位置(以 CENTER 相对 UIParent 记, 与创建时锚点一致)
        local x, y = panel:GetCenter()
        local ux, uy = UIParent:GetCenter()
        if ux and uy and x and y then db.x = x - ux; db.y = y - uy end
    elseif b == "RightButton" then
        -- 右键单击: 打开配置面板(主界面)
        -- 注: cfg/rebuildBurst/clampCfg 在文件后部才声明(local), 此处闭包无法直接引用,
        --     必须通过后部赋值的 UI.openConfig 转发(运行时 HuaGuDuo.UI.openConfig 已就绪)
        if HuaGuDuo.UI and HuaGuDuo.UI.openConfig then
            HuaGuDuo.UI.openConfig()
        end
    end
end)
-- (StartMoving 模式下无需手动 OnUpdate 拖动)

local function applyPanelAlpha(v)
    db.alpha = v
    bg:SetVertexColor(C.surface[1], C.surface[2], C.surface[3], C.surface[4] * v)
    for _, e in ipairs(edges) do e:SetVertexColor(C.border[1], C.border[2], C.border[3], C.border[4] * v) end
    icon:SetAlpha(v)
    bgTop:SetAlpha(v)
end
applyPanelAlpha(db.alpha or 0.6)

local function recommendReady(cdRemain)
    if db.glowReady == false then return false end
    local win = (Engine.getSpellQueueWindow and Engine.getSpellQueueWindow()) or 0.4
    return (cdRemain or 999) <= win
end

local noopBreath = false  -- 待机呼吸标志(上移声明, updateDisplay/OnUpdate 共享同一 upvalue)

local function updateDisplay()
    if not db.enabled or not Executor or db.showIcon == false then
        if panel:IsShown() then panel:Hide() end
        return
    end
    if not panel:IsShown() then panel:Show() end
    local spellID, macro = Executor.getLastSpell()
    if spellID and spellID > 0 then
        local name = GetSpellInfo(spellID)
        local tex = name and GetSpellTexture(spellID) or nil
        if not tex then tex = Executor.lastIcon end
        if not tex then tex = "Interface\\Icons\\INV_Misc_Book_01" end
        icon:SetTexture(tex)
        if Executor.lastMacro == "待机" then
            -- 待机: 文字图标替换问号 -> 隐藏问号图标, 居中显示"无残血目标"(字号随框缩放铺满), 隐藏底部技能名
            icon:SetTexture(nil)
            fitNoop()
            noopLabel:Show()
            label:SetText("")
        elseif db.showName then
            noopLabel:Hide()
            label:SetText(name or "")
        else
            noopLabel:Hide()
            label:SetText("")
        end
        local c1, c2 = GetSpellCooldown(spellID)
        if recommendReady(c1) then glow:Show() else glow:Hide() end
        local dimmed = (db.dimCooldown ~= false) and c1 and c1 > 0
        icon:SetVertexColor(dimmed and cv(C.iconDim) or 1, dimmed and cv(C.iconDim) or 1, dimmed and cv(C.iconDim) or 1, 1)
        if not noopBreath then icon:SetAlpha(db.alpha or 0.6) end
        if c1 and c1 > 0 then
            if db.showCD then cooldown:SetCooldown(c1, c2) else cooldown:Clear() end
        else
            cooldown:Clear()
        end
    else
        icon:SetTexture(Executor.lastIcon or "Interface\\Icons\\INV_Misc_QuestionMark")
        label:SetText("")
        cooldown:Clear()
        glow:Hide()
        icon:SetVertexColor(1, 1, 1, 1)
        if not noopBreath then icon:SetAlpha(db.alpha or 0.6) end
    end
    -- 待机判定: 沙漏+呼吸(图标明暗起伏), 让用户直观看出"插件在运行等待目标", 而非卡死
    noopBreath = (Executor.lastMacro == "待机")
end

local updater = CreateFrame("Frame")
local glowTimer = 0
local dispTimer = 0
local specTimer = 0
local noopPrev = false
updater:SetScript("OnUpdate", function(self, elapsed)
    glowTimer = glowTimer + elapsed
    dispTimer = dispTimer + elapsed
    specTimer = specTimer + elapsed
    if glowTimer >= 0.05 and glow:IsShown() then
        glowTimer = 0
        glow:SetAlpha(0.35 + 0.3 * (0.5 + 0.5 * math.sin(GetTime() * 4)))  -- 更克制的呼吸
    end
    -- 待机呼吸: "无残血目标"文字缓慢明暗起伏, 表达"运行中等待目标", 非卡死
    if noopBreath ~= noopPrev then
        noopPrev = noopBreath
        if not noopBreath then icon:SetAlpha(db.alpha or 0.6) end
    end
    if noopBreath then
        noopLabel:SetAlpha(0.5 + 0.5 * (0.5 + 0.5 * math.sin(GetTime() * 2.6)))
    end
    if dispTimer >= 0.05 then
        dispTimer = 0
        updateDisplay()
    end
    if specTimer >= 2 then
        specTimer = 0
        if HuaGuDuo.APLLoader and HuaGuDuo.APLLoader.Check then HuaGuDuo.APLLoader.Check() end
    end
end)

-- ============================================================
-- 配置面板
-- ============================================================
-- 布局网格常量: 两列充分利用横向空间, 动态面板高度自适应内容
local CFG_W = 480        -- 面板宽度
local COL1 = 16          -- 左列控件起始 x
local COL2 = 250         -- 右列控件起始 x
local SPEC_ROW_H = 30    -- 爆发技能行高(单列)
local BURST_MAX = 6      -- 爆发技能开关最多行数
-- 多页签: 标题栏+页签栏固定, 内容区分成独立页(基本/显示/引擎/专精)
--   通用页永不随天赋重排; 专精页承载爆发/治疗, 切天赋只重建专精页
local TITLE_H = 34       -- 标题栏高
local TABS_H  = 30       -- 页签栏高
local PAGE_Y  = -(TITLE_H + TABS_H)  -- 内容区顶部相对 cfg 的 y
local pages, tabs, activePage = {}, {}, 1
local PAGE_FULL_H = {}   -- 各页 cfg 总高(基本/显示/引擎固定, 专精动态)
local cfg = CreateFrame("Frame", "HuaGuDuoConfig", UIParent)
cfg:SetSize(CFG_W, 640)
cfg:SetFrameStrata("DIALOG")
cfg:EnableMouse(true)
cfg:SetMovable(true)

local cbg = cfg:CreateTexture(nil, "BACKGROUND")
cbg:SetAllPoints(cfg)
cbg:SetTexture(WHITE)
cbg:SetVertexColor(cv(C.surfaceHi))

-- 顶部冷光细线 + 中性边框
local cTopLight = cfg:CreateTexture(nil, "BACKGROUND")
cTopLight:SetPoint("TOPLEFT", cfg, "TOPLEFT", 0, 0)
cTopLight:SetPoint("TOPRIGHT", cfg, "TOPRIGHT", 0, 0)
cTopLight:SetHeight(1)
cTopLight:SetTexture(WHITE)
cTopLight:SetVertexColor(0.35, 0.42, 0.55, 0.5)

local cEdges = {}
local function cEdge(anchor)
    local e = cfg:CreateTexture(nil, "BORDER")
    e:SetTexture(WHITE)
    e:SetVertexColor(cv(C.border))
    if anchor == "TOP" then
        e:SetPoint("TOPLEFT", cfg, "TOPLEFT", 0, 0)
        e:SetPoint("TOPRIGHT", cfg, "TOPRIGHT", 0, 0)
        e:SetHeight(1); e:SetPoint("TOP", cfg, "TOP", 0, -0.5)
    elseif anchor == "BOTTOM" then
        e:SetPoint("BOTTOMLEFT", cfg, "BOTTOMLEFT", 0, 0)
        e:SetPoint("BOTTOMRIGHT", cfg, "BOTTOMRIGHT", 0, 0)
        e:SetHeight(1); e:SetPoint("BOTTOM", cfg, "BOTTOM", 0, 0.5)
    elseif anchor == "LEFT" then
        e:SetPoint("TOPLEFT", cfg, "TOPLEFT", 0, 0)
        e:SetPoint("BOTTOMLEFT", cfg, "BOTTOMLEFT", 0, 0)
        e:SetWidth(1); e:SetPoint("LEFT", cfg, "LEFT", 0.5, 0)
    else
        e:SetPoint("TOPRIGHT", cfg, "TOPRIGHT", 0, 0)
        e:SetPoint("BOTTOMRIGHT", cfg, "BOTTOMRIGHT", 0, 0)
        e:SetWidth(1); e:SetPoint("RIGHT", cfg, "RIGHT", -0.5, 0)
    end
    cEdges[#cEdges + 1] = e
end
cEdge("TOP"); cEdge("BOTTOM"); cEdge("LEFT"); cEdge("RIGHT")

-- 标题栏 (可拖动 + 关闭): 扁平, 左侧强调竖线 + 冷白标题
local titleBar = cfg:CreateTexture(nil, "BACKGROUND")
titleBar:SetPoint("TOPLEFT", cfg, "TOPLEFT", 0, 0)
titleBar:SetPoint("TOPRIGHT", cfg, "TOPRIGHT", 0, 0)
titleBar:SetHeight(34)
titleBar:SetTexture(WHITE)
titleBar:SetVertexColor(0.09, 0.10, 0.13, 0.98)
local titleAccent = cfg:CreateTexture(nil, "ARTWORK")
titleAccent:SetPoint("LEFT", cfg, "TOPLEFT", 0, -17)
titleAccent:SetSize(3, 20)
titleAccent:SetTexture(WHITE)
titleAccent:SetVertexColor(cv(C.accent))
local titleText = cfg:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
titleText:SetPoint("LEFT", cfg, "TOPLEFT", 14, -17)
titleText:SetText("花咕朵输出助手")
titleText:SetTextColor(0.95, 0.80, 0.40)  -- 主标题: 暖金强调(与图标金色呼应)
-- 作者信息: 标题栏右侧, 关闭按钮左侧 (送审规范: 标注作者)
local authorText = cfg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(authorText)
authorText:SetPoint("RIGHT", cfg, "TOPRIGHT", -34, -17)
authorText:SetText("by 大咕咕")
authorText:SetTextColor(cv(C.textMid))

cfg:SetScript("OnMouseDown", function(self, b)
    if b == "LeftButton" and not InCombatLockdown() then self:StartMoving() end
end)
cfg:SetScript("OnMouseUp", function(self, b)
    if b == "LeftButton" then
        self:StopMovingOrSizing()
        local x, y = cfg:GetCenter()
        local ux, uy = UIParent:GetCenter()
        if ux and uy and x and y then db.cfgX = x - ux; db.cfgY = y - uy end
        clampCfg()
    end
end)

-- 关闭按钮: 扁平自绘 × (与整体极简风一致, 弃用暴雪原生 UIPanelCloseButton 圆形×)
local closeBtn = CreateFrame("Button", nil, cfg)
closeBtn:SetSize(24, 24)
closeBtn:SetPoint("TOPRIGHT", cfg, "TOPRIGHT", -4, -4)
closeBtn:SetScript("OnClick", function() cfg:Hide() end)
local closeBg = closeBtn:CreateTexture(nil, "BACKGROUND")
closeBg:SetAllPoints(closeBtn)
closeBg:SetTexture(WHITE)
closeBg:SetVertexColor(0.10, 0.12, 0.16, 0.9)
local closeX = closeBtn:CreateTexture(nil, "ARTWORK")
closeX:SetPoint("CENTER", closeBtn, "CENTER", 0, 0)
closeX:SetSize(14, 2)
closeX:SetTexture(WHITE)
closeX:SetVertexColor(cv(C.textMid))
closeX:SetRotation(math.pi / 4)     -- 第一条斜条 +45°(TrueType SimpleTexture:SetRotation, 弧度)
-- ×: 两条细斜条各自旋转 ±45° 交叉成叉(不再是"一条横+一条竖"的加号)
local closeX2 = closeBtn:CreateTexture(nil, "ARTWORK")
closeX2:SetPoint("CENTER", closeBtn, "CENTER", 0, 0)
closeX2:SetSize(14, 2)
closeX2:SetTexture(WHITE)
closeX2:SetVertexColor(cv(C.textMid))
closeX2:SetRotation(-math.pi / 4)    -- 第二条斜条 -45°
-- 悬停高亮
closeBtn:SetScript("OnEnter", function(self) closeBg:SetVertexColor(0.22, 0.28, 0.36, 1); closeX:SetVertexColor(cv(C.textHi)); closeX2:SetVertexColor(cv(C.textHi)) end)
closeBtn:SetScript("OnLeave", function(self) closeBg:SetVertexColor(0.10, 0.12, 0.16, 0.9); closeX:SetVertexColor(cv(C.textMid)); closeX2:SetVertexColor(cv(C.textMid)) end)
closeBtn:SetScript("OnMouseDown", function(self) closeBg:SetVertexColor(0.28, 0.36, 0.46, 1) end)

-- 时光服 DIALOG 自动附加原生按钮边框(Left/Right/Middle), 强制隐藏并持续压制
local hideTick = 0
local hideDone = false   -- S1: 边框清理只做一次后停, 不再持续轮询
local function hideNativeCfgBorders()
    -- 1) 隐藏命名纹理 (Left/Right/Middle/Top/Bottom 边框)
    for i = 1, cfg:GetNumRegions() do
        local r = select(i, cfg:GetRegions())
        if r and r:GetObjectType() == "Texture" and r:GetName() then
            local n = r:GetName()
            if n:find("Left") or n:find("Right") or n:find("Middle") or n:find("Top") or n:find("Bottom") then
                r:Hide()
            end
        end
    end
    -- 2) 隐藏命名子帧 (暴雪原生边框/柄常以子帧形式附加, 双竖线残留多为原生缩放/拖动柄)
    for i = 1, cfg:GetNumChildren() do
        local c = select(i, cfg:GetChildren())
        local cn = c and c:GetName()
        if c and cn then
            local lower = cn:lower()
            if lower:find("left") or lower:find("right") or lower:find("middle")
                or lower:find("top") or lower:find("bottom") or lower:find("grip")
                or lower:find("resize") or lower:find("scale") or lower:find("move") then
                c:Hide()
            end
        end
    end
    -- 3) 兜底: 隐藏已知的暴雪 DIALOG 原生字段(仅限父帧直接子对象)
    for _, key in ipairs({ "Left", "Right", "Middle", "Top", "Bottom", "ResizeButton", "Grip", "MoveHandle" }) do
        local c = cfg[key]
        if c then c:Hide() end
    end
end
hideNativeCfgBorders()
cfg:HookScript("OnShow", function()
    hideDone = false
    hideNativeCfgBorders()
end)
cfg:HookScript("OnUpdate", function(self, elapsed)
    if hideDone or not cfg:IsShown() then return end
    hideTick = hideTick + elapsed
    if hideTick > 0.3 then
        hideTick = 0
        hideNativeCfgBorders()
        hideDone = true
    end
end)

cfg:Hide()

-- 页签栏: 5 个扁平按钮(基本/显示/引擎/DPS/治疗), 点击切页; 治疗与DPS物理隔离, 互不重建
local tabNames = { "基本", "显示", "引擎", "输出", "治疗" }
local tabW = (CFG_W - 4) / 5
for i = 1, 5 do
    local tb = CreateFrame("Button", nil, cfg)
    tb:SetSize(tabW, TABS_H - 2)
    tb:SetPoint("TOPLEFT", cfg, "TOPLEFT", (i - 1) * tabW + 2, -(TITLE_H + 1))
    local bg = tb:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(tb)
    bg:SetTexture(WHITE)
    local lab = tb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    setSmall(lab)
    lab:SetAllPoints(tb)
    lab:SetJustifyH("CENTER")
    lab:SetJustifyV("MIDDLE")
    lab:SetText(tabNames[i])
    tb.bg, tb.lab = bg, lab
    tb:SetScript("OnClick", function() showPage(i) end)
    tabs[i] = tb
end
-- 页面帧: 各自承载一组控件, 仅活动页显示(通用页稳定; DPS页/治疗页各自独立, 切天赋只重建对应页)
for i = 1, 5 do
    local pg = CreateFrame("Frame", nil, cfg)
    pg:SetPoint("TOPLEFT", cfg, "TOPLEFT", 0, PAGE_Y)
    pg:SetSize(CFG_W, 200)
    pages[i] = pg
end
pages[1]:SetSize(CFG_W, 76)
pages[2]:SetSize(CFG_W, 198)
pages[3]:SetSize(CFG_W, 46)
PAGE_FULL_H[1] = (-PAGE_Y) + 76 + 24
PAGE_FULL_H[2] = (-PAGE_Y) + 198 + 24
PAGE_FULL_H[3] = (-PAGE_Y) + 46 + 24
-- 统一面板高度: cfg 恒定为 5 页所需高度的最大值(基本/显示/引擎固定, 专精页取最近内容高)
--   页签切换时高度不再忽高忽低; 专精切换后各页重算, 高度随之一致更新
local lastContentH = {}   -- 专精页最近一次内容高(供统一面板高度)
local function unifyPanelHeight()
    local h = 0
    for i = 1, 3 do if (PAGE_FULL_H[i] or 0) > h then h = PAGE_FULL_H[i] end end
    local dpsH = math.max((-PAGE_Y) + 160 + 24, (-PAGE_Y) + (lastContentH[4] or 0) + 24)
    local healH = math.max((-PAGE_Y) + 84 + 24, (-PAGE_Y) + (lastContentH[5] or 0) + 24)
    if dpsH > h then h = dpsH end
    if healH > h then h = healH end
    cfg:SetSize(CFG_W, h)
end
-- 活动页切换: 显示目标页/隐藏其余, 重设面板高度, 防出屏
function showPage(i)
    activePage = i
    for k = 1, 5 do pages[k]:SetShown(k == i) end
    for k = 1, 5 do
        local tb = tabs[k]
        if k == i then
            tb.bg:SetVertexColor(0.14, 0.20, 0.30, 1)
            tb.lab:SetTextColor(cv(C.textAccent))
        else
            tb.bg:SetVertexColor(0.08, 0.09, 0.12, 0.95)
            tb.lab:SetTextColor(cv(C.textMid))
        end
    end
    if i == 4 then
        relayoutBurst()
    elseif i == 5 then
        relayoutHeal()
    end
    if setDisclaimerVisible then setDisclaimerVisible(i == 1) end   -- 免责声明仅基本页显示
    unifyPanelHeight()
    if updateStatusText then updateStatusText() end
    clampCfg()
end

-- 自定义 tooltip (自建 Frame, 扁平)
local tipFrame = CreateFrame("Frame", nil, UIParent)
tipFrame:SetFrameStrata("TOOLTIP")
tipFrame:EnableMouse(false)
local tipBg = tipFrame:CreateTexture(nil, "BACKGROUND")
tipBg:SetAllPoints(tipFrame)
tipBg:SetTexture(WHITE)
tipBg:SetVertexColor(0.04, 0.05, 0.07, 0.97)
local tipBorder = tipFrame:CreateTexture(nil, "BORDER")
tipBorder:SetPoint("TOPLEFT", tipFrame, "TOPLEFT", -1, 1)
tipBorder:SetPoint("BOTTOMRIGHT", tipFrame, "BOTTOMRIGHT", 1, -1)
tipBorder:SetTexture(WHITE)
tipBorder:SetVertexColor(0.30, 0.36, 0.46, 0.9)
local tipTxt = tipFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(tipTxt)
tipTxt:SetPoint("TOPLEFT", tipFrame, "TOPLEFT", 8, -6)
tipTxt:SetPoint("BOTTOMRIGHT", tipFrame, "BOTTOMRIGHT", -8, 6)
tipTxt:SetJustifyH("LEFT")
tipTxt:SetJustifyV("TOP")
tipTxt:SetTextColor(cv(C.textMid))
tipTxt:SetText("")
tipFrame:Hide()
local function makeTip(frame, text)
    frame:SetScript("OnEnter", function(self)
        tipTxt:SetText(text)
        local w = math.min(320, tipTxt:GetStringWidth() + 20)
        tipFrame:SetWidth(math.max(120, w))
        tipFrame:SetHeight(tipTxt:GetStringHeight() + 12)
        tipFrame:ClearAllPoints()
        tipFrame:SetPoint("BOTTOMLEFT", self, "TOPLEFT", -6, 10)
        tipFrame:Show()
    end)
    frame:SetScript("OnLeave", function() tipFrame:Hide() end)
end

-- ===== 辅助: 分组标题 / 复选框 / 滑块 / 扁平按钮 =====
-- (分组标题统一用下方 makeHeader; makeSection 已随多页签改造弃用)

-- 可重定位分组标题: 返回 place(y) 闭包, 供流式下推布局在任意 Y 重新摆放(bar竖线/t标题/line分隔线)
local function makeHeader(parent, caption)
    local bar = parent:CreateTexture(nil, "ARTWORK")
    bar:SetTexture(WHITE)
    bar:SetVertexColor(cv(C.accent))
    local t = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    setSmall(t, 12)
    t:SetHeight(16)
    t:SetJustifyV("MIDDLE")
    t:SetText(caption)
    t:SetTextColor(cv(C.accent))
    local line = parent:CreateTexture(nil, "BORDER")
    line:SetTexture(WHITE)
    line:SetVertexColor(cv(C.line))
    return function(y)
        bar:ClearAllPoints(); bar:SetPoint("LEFT", parent, "TOPLEFT", 14, y + 3)
        bar:SetSize(3, 16)
        t:ClearAllPoints(); t:SetPoint("LEFT", parent, "TOPLEFT", 24, y + 3)
        line:ClearAllPoints()
        line:SetPoint("LEFT", parent, "TOPLEFT", 0, y - 18)
        line:SetPoint("RIGHT", parent, "TOPRIGHT", 0, y - 18)
        line:SetHeight(1)
    end
end

local function makeCheck(parent, x, y, caption, get, set, tipText)
    local cb = CreateFrame("CheckButton", nil, parent)
    cb:SetPoint("LEFT", parent, "TOPLEFT", x, y)
    cb:SetSize(16, 16)
    -- 扁平方形: 未选深灰, 选中钢蓝填充
    local box = cb:CreateTexture(nil, "BACKGROUND")
    box:SetAllPoints(cb)
    box:SetTexture(WHITE)
    box:SetVertexColor(cv(C.checkOff))
    local checkTex = cb:CreateTexture(nil, "ARTWORK")
    checkTex:SetPoint("CENTER", cb, "CENTER", 0, 0)
    checkTex:SetSize(10, 10)
    checkTex:SetTexture(WHITE)
    checkTex:SetVertexColor(cv(C.checkOn))
    checkTex:Hide()
    cb:SetChecked(get())
    local function refresh()
        if cb:GetChecked() then checkTex:Show() else checkTex:Hide() end
    end
    refresh()
    cb:SetScript("OnClick", function(self) set(self:GetChecked()); refresh() end)
    local lbl = cb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    setSmall(lbl)
    lbl:SetPoint("LEFT", cb, "RIGHT", 6, 0)
    lbl:SetText(caption)
    lbl:SetTextColor(cv(C.textHi))
    -- 防名称过长跨列/跨行重叠: 按所在列限宽截断(不换行), 任何专精名称都不越界
    local _lw = (x == COL1) and (COL2 - x - 6 - 16 - 4) or (CFG_W - x - 6 - 16 - 4)
    lbl:SetWidth(math.max(60, _lw))
    lbl:SetWordWrap(false)
    if tipText then makeTip(cb, tipText) end
    return cb, lbl, refresh
end

local function makeSlider(parent, x, y, min, max, step, get, set, tipText, fmt)
    local s = CreateFrame("Slider", nil, parent)
    s:SetPoint("LEFT", parent, "TOPLEFT", x, y)
    s:SetWidth(110)
    s:SetHeight(20)
    s:SetOrientation("HORIZONTAL")
    s:SetMinMaxValues(min, max)
    s:SetValueStep(step)
    s:SetObeyStepOnDrag(true)
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT", s, "LEFT", 2, 0)
    track:SetPoint("RIGHT", s, "RIGHT", -2, 0)
    track:SetHeight(3)
    track:SetTexture(WHITE)
    track:SetVertexColor(0.22, 0.26, 0.32, 0.9)
    -- 扁平拇指: 细竖条(钢蓝)
    local thumb = s:CreateTexture(nil, "ARTWORK")
    thumb:SetWidth(3)
    thumb:SetHeight(14)
    thumb:SetTexture(WHITE)
    thumb:SetVertexColor(cv(C.accent))
    s:SetThumbTexture(thumb)
    s:SetValue(get())
    local vt = s:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    setSmall(vt)
    vt:SetPoint("LEFT", s, "RIGHT", 6, 0)
    vt:SetTextColor(cv(C.textMid))
    local function fmtv(v)
        if fmt then return fmt(v) end
        return string.format("%.2f", v)
    end
    vt:SetText(fmtv(get()))
    s:SetScript("OnValueChanged", function(self, v)
        set(v)
        vt:SetText(fmtv(v))
    end)
    if tipText then makeTip(s, tipText) end
    return s
end

local function makeFlatButton(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(b)
    bg:SetTexture(WHITE)
    bg:SetVertexColor(0.13, 0.15, 0.19, 0.95)
    local border = b:CreateTexture(nil, "BORDER")
    border:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    border:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
    border:SetTexture(WHITE)
    border:SetVertexColor(0.28, 0.34, 0.42, 0.8)
    local t = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    setSmall(t)
    t:SetAllPoints(b)
    t:SetJustifyH("CENTER")
    t:SetJustifyV("MIDDLE")
    t:SetText(text)
    t:SetTextColor(cv(C.textAccent))
    b:SetScript("OnEnter", function(self) bg:SetVertexColor(0.18, 0.22, 0.28, 0.98) end)
    b:SetScript("OnLeave", function(self) bg:SetVertexColor(0.13, 0.15, 0.19, 0.95) end)
    b:SetScript("OnMouseDown", function(self) bg:SetVertexColor(0.22, 0.28, 0.36, 1) end)
    b:SetScript("OnMouseUp", function(self) bg:SetVertexColor(0.18, 0.22, 0.28, 0.98) end)
    b.text = t
    return b
end

-- ===== 页1: 基本 =====
local pageBasic, pageShow, pageEngine, pageDPS, pageHeal = pages[1], pages[2], pages[3], pages[4], pages[5]
local y = -8
makeCheck(pageBasic, COL1, y, "启用插件", function() return db.enabled end, function(v)
    db.enabled = v
    if Executor.setEnabled then Executor.setEnabled(v) end
end, "开启/关闭整个一键输出功能")
local bindBtn = makeFlatButton(pageBasic, "按键绑定: " .. tostring(db.keybind or "F8"), 170, 22)
bindBtn:SetPoint("LEFT", pageBasic, "TOPLEFT", COL2, y)
makeTip(bindBtn, "点击后按下要使用的按键(如 F8/1/ALT-1). 战斗中可记录, 脱战自动生效")
-- 全屏按键捕获: 支持 键盘键 + 鼠标滚轮(MOUSEWHEELUP/DOWN) + 侧键/中键(BUTTON4/5/BUTTON3)
--  键名已按客户端权威表核实(Blizzard_SharedXML/BindingUtil.lua): Button4->BUTTON4, Button5->BUTTON5, MiddleButton->BUTTON3
--  滚轮键名 SetBinding("MOUSEWHEELUP/DOWN") (Blizzard_Commentator) 与 SetOverrideBindingClick 一致
local capframe = CreateFrame("Button", nil, cfg)
capframe:SetAllPoints(UIParent)
capframe:SetFrameStrata("HIGH")
capframe:EnableMouse(true)
capframe:EnableMouseWheel(true)   -- 滚轮绑定必需: 普通帧缺此则 OnMouseWheel 不触发
capframe:EnableKeyboard(true)
capframe:Hide()
local mouseBindMap = {
    MiddleButton = "BUTTON3",
    Button4 = "BUTTON4",
    Button5 = "BUTTON5",
}
local function applyBind(combo)
    capframe:Hide()
    if not combo then return end
    db.keybind = combo
    bindBtn.text:SetText("按键绑定: " .. combo)
    if Executor and Executor.setKeybind then
        Executor.setKeybind(combo)
    end
    print("花咕朵: 已绑定按键 = " .. combo)   -- 仅修改键位时提示(I6)
end
local function modsPrefix()
    local mods = ""
    if IsAltKeyDown() then mods = "ALT-" end
    if IsControlKeyDown() then mods = mods .. "CTRL-" end
    if IsShiftKeyDown() then mods = mods .. "SHIFT-" end
    return mods
end
bindBtn:SetScript("OnClick", function()
    capframe:Show()
    print("花咕朵: 请按下要绑定的按键/滚轮/侧键 (点空白取消)")
end)
-- 注意: OnEscapePressed 仅 EditBox 类(InputBoxTemplate)有, 普通 Button 无此脚本(会报错)。
-- 取消统一走 OnKeyDown(ESC) + 鼠标左键点空白(OnMouseDown 已处理)。
capframe:SetScript("OnKeyDown", function(self, key)
    if key == "ESCAPE" then applyBind(nil); print("花咕朵: 已取消绑定"); return end
    applyBind(modsPrefix() .. key)
end)
capframe:SetScript("OnMouseDown", function(self, button)
    -- 左/右键 = 取消; 侧键/中键由 OnUpdate 轮询捕获(怀旧服 OnMouseDown 不保证分发 Button4/5)
    if button ~= "LeftButton" and button ~= "RightButton" then return end
    applyBind(nil)
    print("花咕朵: 已取消绑定(请用滚轮上/下、侧键或中键)")
end)
capframe:SetScript("OnMouseWheel", function(self, delta)
    applyBind(modsPrefix() .. (delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN"))
end)
-- 侧键/中键捕获: 怀旧服帧不保证把 Button4/5 分发给 OnMouseDown, 用 OnUpdate 轮询 IsMouseButtonDown 兜底
--  (轮询键为鼠标侧键/中键, 与滚轮(OnMouseWheel)互补; 仅在捕获态运行, 绑定完成即停)
local wheelPollSides = { "MiddleButton", "Button4", "Button5" }
local wheelPollBtn = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }
capframe:SetScript("OnUpdate", function(self, elapsed)
    for _, b in ipairs(wheelPollSides) do
        if IsMouseButtonDown(b) then
            applyBind(modsPrefix() .. wheelPollBtn[b])
            return
        end
    end
end)

-- ===== 基本页: 插件状态行 (I9) =====
-- 显示当前识别到的专精与已加载 APL, 便于用户确认是否加载对了循环
local y = y - 34
local statusLbl = pageBasic:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(statusLbl)
statusLbl:SetPoint("LEFT", pageBasic, "TOPLEFT", COL1, y)
statusLbl:SetTextColor(cv(C.textMid))
statusLbl:SetText("当前专精: --   |   APL: --")
updateStatusText = function()
    local spec = (HuaGuDuo.APLLoader and HuaGuDuo.APLLoader.GetSpecName and HuaGuDuo.APLLoader.GetSpecName()) or "--"
    local a = (HuaGuDuo.APL and HuaGuDuo.APL.Name) or "--"
    statusLbl:SetText(string.format("当前专精: %s   |   APL: %s", tostring(spec), tostring(a)))
end

-- ===== 基本页: 免责声明 + 反馈途径 (I11) =====
-- 锚在 cfg 底部、诊断命令/检测对比提示顶部之上, 从下往上排3行; 仅基本页显示(由 showPage 控制)
local function smallHint2(text, y)
    local fs = cfg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    setSmall(fs)
    fs:SetWidth(440)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    fs:SetWordWrap(true)
    fs:SetPoint("BOTTOMLEFT", cfg, "BOTTOMLEFT", 16, y)
    fs:SetTextColor(1, 0.85, 0.2, 1)   -- 黄色, 醒目
    fs:SetText(text)
    return fs
end
-- 诊断提示顶部 ≈ cfg 底部 +22 (BOTTOM 16 + 字号高 16); 免责声明从此处向上叠排
local disclaimerRow = { -- {文本, y(BOTTOMLEFT偏移), 初始可见}
    { "免责声明：本插件为魔兽世界时光服输出辅助工具，仅供玩家个人使用。请勿用于任何违反游戏规则的行为；因使用本插件产生的一切后果由使用者自行承担。", 42 },
    { "反馈途径：GitHub 仓库 Issues，欢迎提出建议与反馈。", 24 },
}
local disclaimerFs = {}
for _, row in ipairs(disclaimerRow) do
    table.insert(disclaimerFs, smallHint2(row[1], row[2]))
end
local disclaimerVisible = false
setDisclaimerVisible = function(v)   -- 全局: showPage(定义在前) 在运行时调用
    if disclaimerVisible == v then return end
    disclaimerVisible = v
    for _, fs in ipairs(disclaimerFs) do fs:SetShown(v) end
end

-- ===== 页2: 显示 =====
y = -8
local scaleSlider = makeSlider(pageShow, COL1, y, 0.5, 3.0, 0.1, function() return db.scale end, function(v)
    db.scale = v
    panel:SetSize(58 * v, 58 * v)
    resizeCastBtn()
    applyBrandScale(v)
end, "主面板大小(0.5~3倍, 含图标, 即时生效)", function(v) return math.floor(v * 100) .. "%" end)
local alphaSlider = makeSlider(pageShow, COL2, y, 0.1, 1.0, 0.05, function() return db.alpha end, function(v)
    applyPanelAlpha(v)
end, "主面板背景与图标透明度(0.1~1, 即时生效)", function(v) return math.floor(v * 100) .. "%" end)
y = y - 36
local showCb = makeCheck(pageShow, COL1, y, "冷却转圈", function() return db.showCD end, function(v) db.showCD = v end, "技能冷却时图标显示转圈动画(不显示数字)")
local nameCb = makeCheck(pageShow, COL2, y, "技能名称", function() return db.showName end, function(v) db.showName = v end, "图标下方显示当前技能名称")
y = y - 32
local borderCb = makeCheck(pageShow, COL1, y, "边框", function() return db.showBorder end, function(v)
    db.showBorder = v
    for _, e in ipairs(edges) do
        if v then e:Show() else e:Hide() end
    end
end, "图标四边显示细边框")
local glowCb = makeCheck(pageShow, COL2, y, "就绪发光", function() return db.glowReady end, function(v) db.glowReady = v end, "推荐技能可施放时图标外圈微金细框呼吸")
y = y - 32
local dimCb = makeCheck(pageShow, COL1, y, "冷却暗化", function() return db.dimCooldown end, function(v) db.dimCooldown = v end, "技能冷却中图标自动压暗, 就绪恢复全彩")
local showIconCb = makeCheck(pageShow, COL2, y, "显示技能图标", function() return db.showIcon end, function(v)
    db.showIcon = v
    if v then panel:Show() else panel:Hide() end
end, "主面板技能图标显示/隐藏. 隐藏后仍可按键施放, 用 /hgd 打开面板")
y = y - 32
local lockCb = makeCheck(pageShow, COL1, y, "锁定位置", function() return db.lockPos end, function(v) db.lockPos = v end, "锁定后主面板不可拖动(防误拖移位). 取消勾选即可重新拖动, 战斗中自动禁止拖动")

-- ===== 显示页: 恢复默认设置 (I1) =====
-- 置于显示页底部(所有显示控件已声明, 闭包可安全引用); 只重置显示/交互类设置, 不触碰专精开关/引擎阈值
y = y - 32
local resetBtn = makeFlatButton(pageShow, "恢复默认设置", 180, 24)
resetBtn:SetPoint("LEFT", pageShow, "TOPLEFT", COL1, y)
makeTip(resetBtn, "将主面板大小/透明度/冷却转圈/技能名/边框/发光/暗化/图标显示/锁定/键位 恢复默认并即时生效")
resetBtn:SetScript("OnClick", function()
    db.scale = 1.0; db.alpha = 0.6
    db.showCD = true; db.showName = true; db.showBorder = true
    db.glowReady = true; db.dimCooldown = true; db.showIcon = true
    db.lockPos = false; db.keybind = "F8"
    panel:SetSize(58, 58); resizeCastBtn(); applyPanelAlpha(0.6); applyBrandScale(1)
    scaleSlider:SetValue(1.0); alphaSlider:SetValue(0.6)
    showCb:SetChecked(true); nameCb:SetChecked(true); borderCb:SetChecked(true)
    glowCb:SetChecked(true); dimCb:SetChecked(true); showIconCb:SetChecked(true); lockCb:SetChecked(false)
    bindBtn.text:SetText("按键绑定: F8")
    if Executor and Executor.setKeybind then Executor.setKeybind("F8") end
    panel:Show()
    print("花咕朵: 已恢复默认显示/交互设置")
end)

-- ===== 页3: 引擎/高级 (Hekili机制配置) =====
y = -8
local throttleSlider = makeSlider(pageEngine, COL1, y, 0.02, 0.2, 0.01, function() return db.throttleInterval end, function(v)
    db.throttleInterval = v
end, "推荐决策刷新间隔(秒, Hekili默认0.1). 越小越灵敏但CPU稍增; 越大越省资源(0.05推荐)", function(v) return string.format("%.2g", v) end)
local clashSlider = makeSlider(pageEngine, COL2, y, 0, 1.0, 0.05, function() return db.cooldownClash end, function(v)
    db.cooldownClash = v
end, "冷却冲突阈值(秒, 0=关). 防推荐在即将就绪的低收益技能间震荡, 0.5~0.7推荐", function(v) return string.format("%.2g", v) end)

-- ===== 组3: 爆发管理 + 组4: 治疗辅助 (流式下推: 任何专精数量都不重叠) =====
local syncBurst, rebuildBurst, getBurstList, syncDecision   -- 前向声明(闭包引用)
-- 流式布局: 组3+组4 从 FLOW_Y0 起逐行下推, 组4 永远在组3 实际底部之后, 高度由最底部控件推导
local FLOW_Y0 = -8            -- 组3 标题块顶部(相对专精页内容区顶部)
local SEC_H = 28              -- 分组标题块高
local ROW_H = 28              -- 勾选/按钮行高
local HINT_H = 20             -- 提示行高
local burstSec = makeHeader(pageDPS, "爆发管理")
local healSec  = makeHeader(pageHeal, "治疗辅助")
local burstHint = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(burstHint)
burstHint:SetTextColor(cv(C.textMid))
burstHint:SetText("开启 = 就绪时自动释放；关闭 = 手动")
-- 当前专精的每个爆发技能 → 一个独立开关 (来自 APL.BurstSkills = { {config键, 中文名} })
local burstY0 = FLOW_Y0       -- 兼容旧引用(实际位置由 relayoutBurst 决定)
local burstCbs, burstLbls, burstRefs = {}, {}, {}
for i = 1, BURST_MAX do
    local holder = {}
    holder.cb, holder.lbl, holder.ref = makeCheck(pageDPS, COL1, burstY0 - i * SPEC_ROW_H, "",
        function()
            local c = holder.cb
            if not c or not c.key then return true end
            return (db.burstFlags and db.burstFlags[c.key]) ~= false
        end,
        function(v)
            local c = holder.cb
            if not c or not c.key then return end
            db.burstFlags = db.burstFlags or {}
            db.burstFlags[c.key] = v
            -- 实时注入 APL.config, 让该爆发技能决策立即生效
            local apl = HuaGuDuo.APL
            if apl and apl.config then apl.config[c.key] = v end
            syncBurst()
        end,
        "当前专精的爆发技能: 开启=就绪时自动释放; 关闭=手动, 不自动释放")
    holder.cb:Hide()
    burstCbs[i], burstLbls[i], burstRefs[i] = holder.cb, holder.lbl, holder.ref
end
-- 无独立爆发技能的专精提示(替代原"专精爆发"总开关)
local burstNone = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(burstNone)
burstNone:SetTextColor(cv(C.textMid))
burstNone:SetText("该专精无独立爆发技能")
burstNone:Hide()
-- 辅助爆发(种族/饰品/药水): 动态下移到爆发技能下方
local auxHead = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(auxHead)
auxHead:SetTextColor(cv(C.textAccent))
local autoRacialCb = makeCheck(pageDPS, COL1, 0, "种族爆发", function() return db.autoRacial end, function(v) db.autoRacial = v end, "种族特长爆发(如人类/兽人/矮人种族技能)是否自动加入循环. 关闭后由你手动开种族爆发")
local autoTrinketCb = makeCheck(pageDPS, COL2, 0, "主动饰品", function() return db.autoTrinket end, function(v) db.autoTrinket = v end, "主动释放饰品是否自动加入爆发(关闭后由你手动使用)")
local autoPotionCb = makeCheck(pageDPS, COL1, 0, "爆发药水", function() return db.autoPotion end, function(v) db.autoPotion = v end, "爆发药水是否自动使用(关闭后由你手动喝)")

-- 解析当前专精的爆发技能清单: 优先 APL 自带 BurstSkills, 否则查中央表 HuaGuDuo.BurstDefs[key]
-- 返回 (清单, 是否已注册); 已注册但清单为空 = 该专精无独立爆发技能
getBurstList = function()
    local apl = HuaGuDuo.APL
    if apl and apl.BurstSkills and #apl.BurstSkills > 0 then return apl.BurstSkills, true end
    local def = (HuaGuDuo.BurstDefs and HuaGuDuo.BurstDefs[apl and apl.key])
    if def then return def, true end
    return {}, false
end

-- 同步: 将 db.burstFlags 注入当前 APL.config; 无清单时注入 autoBurst
syncBurst = function()
    local apl = HuaGuDuo.APL
    local bs = getBurstList()
    if apl and apl.config then
        if #bs > 0 then
            for _, e in ipairs(bs) do
                local key = e and e[1]
                if key then apl.config[key] = (db.burstFlags and db.burstFlags[key]) ~= false end
            end
        else
            apl.config.autoBurst = db.autoBurst ~= false
        end
    end
    -- 总开关 autoBurst: 任意爆发技能开启则为 true (供读 db.autoBurst 的宏/APL)
    local anyOn = true
    if #bs > 0 then
        anyOn = false
        for _, e in ipairs(bs) do
            local key = e and e[1]
            if key and (db.burstFlags and db.burstFlags[key]) ~= false then anyOn = true break end
        end
    end
    db.autoBurst = anyOn
end

-- 流式下推: relayoutBurst(DPS页爆发+辅助爆发) / relayoutHeal(治疗页治疗辅助) 分别定义在各自控件创建之后
--   (均全局, 供早于其声明处定义的 showPage/rebuildBurst 在运行时调用; 函数体仍捕获局部 upvalue)
relayoutBurst = nil
relayoutHeal = nil

-- ===== DPS页爆发组: 全开/全关 (I7) =====
-- 按钮在 relayoutBurst 里随标题行定位; 点击后置位 db.burstFlags 并重排刷新所有爆发开关
local burstAllOn = makeFlatButton(pageDPS, "全开", 40, 18)
local burstAllOff = makeFlatButton(pageDPS, "全关", 40, 18)
burstAllOn:SetScript("OnClick", function()
    local bs = getBurstList()
    if #bs == 0 then print("花咕朵: 该专精无独立爆发技能"); return end
    for _, e in ipairs(bs) do
        local key = e and e[1]
        if key then db.burstFlags = db.burstFlags or {}; db.burstFlags[key] = true end
    end
    if relayoutBurst then relayoutBurst() end
end)
burstAllOff:SetScript("OnClick", function()
    local bs = getBurstList()
    if #bs == 0 then print("花咕朵: 该专精无独立爆发技能"); return end
    for _, e in ipairs(bs) do
        local key = e and e[1]
        if key then db.burstFlags = db.burstFlags or {}; db.burstFlags[key] = false end
    end
    if relayoutBurst then relayoutBurst() end
end)
burstAllOn:Hide()
burstAllOff:Hide()

-- 配置面板技能名解析: 优先用客户端技能名(GetSpellInfo), 避免硬编码中文名与客户端译名不一致
--  输入: "自动减伤(圣疗术)" / "冰冷血脉" / "自动打断" 等; 提取括号内纯技能名再查客户端, 取不到保留原文本
local function clientSkillName(label)
    local raw = tostring(label or "")
    local inner = raw:match("%(([^()]+)%)")
    local name = inner or raw
    if name ~= "" then
        local cn = GetSpellInfo(name)
        if cn then return cn end
    end
    return label
end
rebuildBurst = function()
    syncBurst()
    relayoutBurst()
end

-- ===== 组4: 治疗辅助 (减伤/驱散/回蓝独立开关, 仅治疗专精显示) =====
local HEAL_SUPPORT_MAX = 3
local HealSupportDefs = {
    ["PALADIN:HOLY"] = {
        { "autoGuard", "自动减伤(圣疗术)" },
        { "autoDispel", "自动驱散(清洁术)" },
        { "autoMana", "自动回蓝(神圣恳求)" },
    },
    ["SHAMAN:RESTORATION"] = {
        { "autoDispel", "自动驱散(净化术)" },
        { "autoMana", "自动回蓝(法力之潮)" },
    },
    ["PRIEST:DISCIPLINE"] = {
        { "autoGuard", "自动减伤(痛苦压制)" },
        { "autoDispel", "自动驱散(驱散魔法)" },
    },
    ["PRIEST:HOLY"] = {
        { "autoGuard", "自动减伤(守护之魂)" },
        { "autoDispel", "自动驱散(驱散魔法)" },
    },
    ["DRUID:RESTORATION"] = {
        { "autoBarkskin", "自动减伤(树皮术)", true },
        { "autoDispel", "自动驱散(驱除诅咒)" },
        { "autoMana", "自动回蓝(激活)" },
    },
}
local healY0 = 0
local healCbs = {}
local healNone
local syncHeal, rebuildHeal, getHealList

-- 治疗辅助开关读取: db.healFlags 缺省时返回 defaultOn(树皮术=现状默认开, 其余默认关防误操作)
local function healOn(key, defaultOn)
    local v = db.healFlags and db.healFlags[key]
    if v == nil then return defaultOn or false end
    return v == true
end

getHealList = function()
    local apl = HuaGuDuo.APL
    if apl and apl.key and HealSupportDefs[apl.key] then return HealSupportDefs[apl.key] end
    return {}
end

-- 注入当前专精的治疗辅助开关到 APL.config (树皮术缺省开, 其余缺省关)
syncHeal = function()
    local apl = HuaGuDuo.APL
    local hs = getHealList()
    if apl and apl.config then
        for _, e in ipairs(hs) do
            local key = e and e[1]
            if key then apl.config[key] = healOn(key, e and e[3] or false) end
        end
    end
end

-- 组4 治疗辅助: 独立页(pageHeal), 与DPS爆发页物理隔离; 控件位置由 relayoutHeal 流式下推
local healHint = pageHeal:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(healHint)
healHint:SetTextColor(cv(C.textMid))
healHint:SetText("开启 = 满足条件时自动释放；关闭 = 手动(默认关, 防误操作)")
for i = 1, HEAL_SUPPORT_MAX do
    local holder = {}
    holder.cb, holder.lbl, holder.ref = makeCheck(pageHeal, COL1, 0, "",
        function()
            local c = holder.cb
            if not c or not c.key then return false end
            return healOn(c.key, holder.defaultOn or false)
        end,
        function(v)
            local c = holder.cb
            if not c or not c.key then return end
            db.healFlags = db.healFlags or {}
            db.healFlags[c.key] = v
            local apl = HuaGuDuo.APL
            if apl and apl.config then apl.config[c.key] = v end
            syncHeal()
        end,
        "治疗辅助技能: 开启=满足条件时自动释放; 关闭=手动施放(减伤/驱散/回蓝均默认关)")
    holder.cb:Hide()
    healCbs[i] = holder
end
healNone = pageHeal:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(healNone)
healNone:SetTextColor(cv(C.textMid))
healNone:SetText("该专精无治疗辅助开关")
healNone:Hide()

-- ===== 治疗页: 全开/全关 (I7) =====
-- 按钮在 relayoutHeal 里随标题行定位; 默认关(防误操作), 全开用于一次启用减伤/驱散/回蓝
local healAllOn = makeFlatButton(pageHeal, "全开", 40, 18)
local healAllOff = makeFlatButton(pageHeal, "全关", 40, 18)
healAllOn:SetScript("OnClick", function()
    local hs = getHealList()
    if #hs == 0 then print("花咕朵: 该专精无治疗辅助开关"); return end
    for _, e in ipairs(hs) do
        local key = e and e[1]
        if key then db.healFlags = db.healFlags or {}; db.healFlags[key] = true end
    end
    if relayoutHeal then relayoutHeal() end
end)
healAllOff:SetScript("OnClick", function()
    local hs = getHealList()
    if #hs == 0 then print("花咕朵: 该专精无治疗辅助开关"); return end
    for _, e in ipairs(hs) do
        local key = e and e[1]
        if key then db.healFlags = db.healFlags or {}; db.healFlags[key] = false end
    end
    if relayoutHeal then relayoutHeal() end
end)
healAllOn:Hide()
healAllOff:Hide()

rebuildHeal = function()
    syncHeal()
    relayoutHeal()
end

-- ===== 决策开关 (打断/AOE/特殊机制): 追加在 DPS 页辅助爆发下方, 复用流式下推 =====
-- 覆盖全部布尔决策类自定义设置; 仅渲染"当前专精 APL.config 存在且未在爆发/治疗辅助暴露"的键
local DECISION_MAX = 12
local decisionHead = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(decisionHead)
decisionHead:SetTextColor(cv(C.textAccent))
decisionHead:SetText("输出决策(打断/AOE/特殊)")
local decisionHint = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(decisionHint)
decisionHint:SetTextColor(cv(C.textMid))
decisionHint:SetText("开启 = 满足条件时自动执行；关闭 = 手动")
local decisionCbs, decisionLbls = {}, {}
for i = 1, DECISION_MAX do
    local holder = {}
    holder.cb, holder.lbl, holder.ref = makeCheck(pageDPS, COL1, 0, "",
        function()
            local c = holder.cb
            if not c or not c.key then return true end
            local apl = HuaGuDuo.APL
            if apl and apl.config and apl.config[c.key] ~= nil and type(apl.config[c.key]) == "boolean" then
                return apl.config[c.key] == true
            end
            local def = HuaGuDuo.DecisionMap and HuaGuDuo.DecisionMap[c.key]
            return not (def and def[2] == false)
        end,
        function(v)
            local c = holder.cb
            if not c or not c.key then return end
            db.decisionFlags = db.decisionFlags or {}
            db.decisionFlags[c.key] = v
            local apl = HuaGuDuo.APL
            if apl and apl.config then apl.config[c.key] = v end
            syncDecision()
        end,
        "输出决策开关: 开启=满足条件时自动执行; 关闭=手动")
    holder.cb:Hide()
    decisionCbs[i], decisionLbls[i] = holder.cb, holder.lbl
end
local decisionNone = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(decisionNone)
decisionNone:SetTextColor(cv(C.textMid))
decisionNone:SetText("该专精无额外输出决策开关")
decisionNone:Hide()
-- 决策过多超出屏幕时显示截断提示(I3): 其余决策仍可通过 /hgd diag 命令行或手动开关
local decisionMore = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(decisionMore)
decisionMore:SetTextColor(cv(C.warn or C.textMid))
decisionMore:SetText("部分决策开关超出屏幕(低分辨率), 已隐藏, 可在 /hgd diag 中查看")
decisionMore:Hide()

-- 将 db.decisionFlags 注入当前 APL.config (仅注入用户显式设置过的键, 未设置保持 APL 默认, 不改变现有行为)
syncDecision = function()
    local apl = HuaGuDuo.APL
    if not (apl and apl.config) then return end
    for key in pairs(HuaGuDuo.DecisionMap or {}) do
        local uv = db.decisionFlags and db.decisionFlags[key]
        if uv ~= nil and apl.config[key] ~= nil and type(apl.config[key]) == "boolean" then
            apl.config[key] = uv == true
        end
    end
end

-- ===== 决策映射增补 (运行期扩充 HuaGuDuo.DecisionMap) =====
-- 背景: 动态决策复选框只渲染"存在于 DecisionMap 且当前专精 APL.config 中为布尔"的键(见 relayoutBurst)。
-- 本块在 Loader(先于 UI 加载) 已建好 DecisionMap 之后, 补齐/纠正键名不一致的项:
--   1) 键名笔误: 元素萨雷霆风暴 明文/读取均为蛇形 auto_thunderstorm, 旧映射 camel autoThunderstorm 作废
--   2) 大小写别名: smartAOE(多数专精小写) 与 SmartAOE(武器战/增强) 并存; AutoViper(兽王) 与 autoViper(射击) 并存
--   3) 缺失布尔项: 起手爆发/祈求圣光/战前预读/速度药水 已在对应 APL.config 声明且被决策层读取, 但原映射未收录
-- 说明: 仅在键确实存在于当前专精 APL.config 为布尔时才生成复选框, 故跨专精不会出现多余开关。
do
    local DM = HuaGuDuo.DecisionMap
    if DM then
        DM.autoThunderstorm = nil                 -- 作废旧 camel 键(元素萨已统一为 snake)
        DM.auto_thunderstorm = { "雷霆风暴", false }   -- 元素萨, 默认关(明文 xk618:4190 / APL:206)
        DM.smartAOE          = { "智能AOE", true }     -- 小写别名: DK/贼/术 默认开(武器战仍用 SmartAOE)
        DM.AutoViper         = { "蝰蛇舞(兽王)", true } -- 兽王专用 camel(射击仍用 autoViper)
        DM.autoFirstBurst    = { "起手爆发", true }     -- 冰法/兽王, 默认开
        DM.enableDivinePrayer= { "祈求圣光", true }     -- 惩戒, 默认开
        DM.Prepull           = { "战前预读", true }     -- 平衡德, 默认开
        DM.useSpeedPotion   = { "速度药水", true }     -- 邪恶DK, 默认开
        DM.preAction        = { "开怪前预备", true }    -- 射击猎, 布尔化(原字符串"", 空串为真=默认开; APL:141 纯门控)
        -- 生存猎(HUNTER:SURVIVAL): enable* 前缀键, 与 APL_SurvivalHunter.config / APL_Loader.DecisionMap 三处同名
        DM.enableAutoViper   = { "自动守护(龙鹰/蝰蛇)", true } -- 切龙鹰守护(:128)+40%蓝蝰蛇舞(:208)
        DM.enablePreTrap     = { "战前预铺陷阱", true }        -- 脱战预铺爆炸陷阱(:143)
        DM.enableAutoTrap    = { "战斗自动爆炸陷阱", true }    -- 静止目标战斗中陷阱(:198)
    end
end

-- ===== 非布尔专精参数控件 (按专精显隐, 与决策复选框同页) =====
-- 邪恶DK 传染目标数 pestilenceTargets(数字) + 兽王 不多重射击BOSS名 swl_notUseDuochongsheji(字符串)
-- 这两个键非布尔, 不进 DecisionMap 复选框体系; 单独建控件, 在 relayoutBurst 里按当前专精 key 显隐并流式下推。
-- 写回目标 = HuaGuDuo.APL.config[同键](与 APL 决策层读取同一表), 并持久化 db。
local pestSecLbl, pestSlider, swlLbl, swlEdit
do
    -- 邪恶DK: 传染目标数 (数字滑块 1~10)
    pestSecLbl = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    setSmall(pestSecLbl); pestSecLbl:SetTextColor(cv(C.textAccent))
    pestSecLbl:SetText("传染目标数")
    pestSecLbl:Hide()
    pestSlider = makeSlider(pageDPS, COL2, 0, 1, 10, 1,
        function()
            local c = HuaGuDuo.APL and HuaGuDuo.APL.config
            local v = c and tonumber(c.pestilenceTargets)
            return v or 2
        end,
        function(v)
            v = math.floor(tonumber(v) or 2)
            db.pestilenceTargets = v
            local c = HuaGuDuo.APL and HuaGuDuo.APL.config
            if c then c.pestilenceTargets = v end
        end,
        "邪恶DK: 脓疮蔓延/传染生效所需目标数(1~10, 默认2). 决策层读 config.pestilenceTargets(:259/:376/:406)", function(v) return tostring(math.floor(v)) end)
    pestSlider:Hide()

    -- 兽王: 不多重射击的BOSS名(逗号分隔字符串), 文本框
    swlLbl = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    setSmall(swlLbl); swlLbl:SetTextColor(cv(C.textAccent))
    swlLbl:SetText("不多重的BOSS名")
    swlLbl:Hide()
    swlEdit = CreateFrame("EditBox", nil, pageDPS)
    swlEdit:SetSize(200, 22)
    swlEdit:SetAutoFocus(false)
    swlEdit:SetMultiLine(false)
    swlEdit:SetMaxLetters(120)
    swlEdit:SetFontObject(GameFontNormalSmall)
    swlEdit:SetTextInsets(6, 6, 0, 0)
    swlEdit:SetJustifyH("LEFT")
    local ebg = swlEdit:CreateTexture(nil, "BACKGROUND")
    ebg:SetAllPoints(swlEdit); ebg:SetTexture(WHITE); ebg:SetVertexColor(0.10, 0.12, 0.16, 0.95)
    local ebd = swlEdit:CreateTexture(nil, "BORDER")
    ebd:SetPoint("TOPLEFT", swlEdit, "TOPLEFT", -1, 1)
    ebd:SetPoint("BOTTOMRIGHT", swlEdit, "BOTTOMRIGHT", 1, -1)
    ebd:SetTexture(WHITE); ebd:SetVertexColor(0.28, 0.34, 0.42, 0.8)
    local function commitSwl()
        local txt = swlEdit:GetText() or ""
        db.swlBossNames = txt
        local c = HuaGuDuo.APL and HuaGuDuo.APL.config
        if c then c.swl_notUseDuochongsheji = txt end
    end
    swlEdit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); commitSwl() end)
    swlEdit:SetScript("OnEditFocusLost", commitSwl)
    swlEdit:Hide()
end

-- ===== DPS 页流式下推 (爆发管理 + 辅助爆发), 与治疗页彻底隔离 =====
-- 从 FLOW_Y0 起, 分组标题/提示行/逐技能开关/辅助爆发 按可见性逐行下推, 行高固定 -> 任何专精数量/名称都不重叠
relayoutBurst = function()
    local y = FLOW_Y0
    burstSec(y); y = y - SEC_H
    -- 全开/全关按钮: 标题行右侧(COL2 起), 无独立爆发时不显示
    local bs0 = getBurstList()
    if #bs0 > 0 then
        burstAllOn:ClearAllPoints(); burstAllOn:SetPoint("LEFT", pageDPS, "TOPLEFT", COL2, y + 4)
        burstAllOff:ClearAllPoints(); burstAllOff:SetPoint("LEFT", pageDPS, "TOPLEFT", COL2 + 46, y + 4)
        burstAllOn:Show(); burstAllOff:Show()
    else
        burstAllOn:Hide(); burstAllOff:Hide()
    end
    burstHint:ClearAllPoints(); burstHint:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y); y = y - HINT_H
    local bs = getBurstList(); local n = #bs
    for i = 1, BURST_MAX do
        local cb, lbl, ref = burstCbs[i], burstLbls[i], burstRefs[i]
        local e = bs[i]
        if e then
            local key, name = e[1], e[2]
            cb.key = key
            lbl:SetText(clientSkillName(name) or "爆发")
            cb:ClearAllPoints()
            cb:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
            cb:SetChecked((db.burstFlags and db.burstFlags[key]) ~= false)
            if ref then ref() end
            cb:Show()
            y = y - ROW_H
        else
            cb.key = nil
            cb:Hide()
        end
    end
    if n == 0 then
        burstNone:ClearAllPoints(); burstNone:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
        burstNone:Show(); y = y - ROW_H
    else
        burstNone:Hide()
    end
    -- 辅助爆发 (种族/饰品/药水): 紧接爆发开关下方
    auxHead:ClearAllPoints(); auxHead:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
    auxHead:SetText("辅助爆发(种族/饰品/药水)"); auxHead:Show(); y = y - HINT_H
    autoRacialCb:ClearAllPoints(); autoRacialCb:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
    autoTrinketCb:ClearAllPoints(); autoTrinketCb:SetPoint("LEFT", pageDPS, "TOPLEFT", COL2, y)
    y = y - ROW_H
    autoPotionCb:ClearAllPoints(); autoPotionCb:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
    y = y - ROW_H
    -- 决策开关(打断/AOE/特殊): 动态追加在辅助爆发下方, 仅渲染当前专精存在的键
    decisionHead:ClearAllPoints(); decisionHead:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
    decisionHead:Show(); y = y - HINT_H
    decisionHint:ClearAllPoints(); decisionHint:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y); y = y - HINT_H
    local aplD = HuaGuDuo.APL
    local dshown = 0
    local dkeys = {}
    for k in pairs(HuaGuDuo.DecisionMap or {}) do table.insert(dkeys, k) end
    table.sort(dkeys)
    -- 决策行可用高度限制(I3): 面板超高时截断剩余决策, 避免整体缩放到0.4导致字过小/不可读
    local maxContentH = (UIParent:GetHeight() or 900) * 0.95 - (TITLE_H + TABS_H + 24)
    local dTruncated = false
    for _, key in ipairs(dkeys) do
        if aplD and aplD.config and aplD.config[key] ~= nil and type(aplD.config[key]) == "boolean" then
            dshown = dshown + 1
            if dshown > DECISION_MAX then break end
            if (-y) > maxContentH then dTruncated = true break end
            local cb, lbl = decisionCbs[dshown], decisionLbls[dshown]
            cb.key = key
            local def = HuaGuDuo.DecisionMap[key]
            lbl:SetText(clientSkillName(def and def[1] or key))
            cb:ClearAllPoints()
            cb:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
            local aplV = aplD and aplD.config and aplD.config[key]
            cb:SetChecked(aplV ~= nil and aplV == true or (def and def[2] ~= false))
            cb:Show()
            y = y - ROW_H
        end
    end
    if dshown == 0 then
        decisionNone:ClearAllPoints(); decisionNone:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
        decisionNone:Show(); y = y - ROW_H
    else
        decisionNone:Hide()
    end
    if dTruncated then
        decisionMore:ClearAllPoints(); decisionMore:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
        decisionMore:Show(); y = y - ROW_H
    else
        decisionMore:Hide()
    end
    -- 非布尔专精参数: 邪恶DK 传染目标数(滑块) / 兽王 不多重BOSS名(文本框), 按当前专精 key 显隐
    local aplKeyN = aplD and aplD.key
    if aplKeyN == "DEATHKNIGHT:UNHOLY" then
        pestSecLbl:ClearAllPoints(); pestSecLbl:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
        pestSecLbl:Show()
        pestSlider:ClearAllPoints(); pestSlider:SetPoint("LEFT", pageDPS, "TOPLEFT", COL2, y - 2)
        local pv = aplD.config and tonumber(aplD.config.pestilenceTargets)
        pestSlider:SetValue(pv or 2)
        pestSlider:Show(); y = y - ROW_H
    else
        pestSecLbl:Hide(); pestSlider:Hide()
    end
    if aplKeyN == "HUNTER:BEASTMASTERY" then
        swlLbl:ClearAllPoints(); swlLbl:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
        swlLbl:Show()
        swlEdit:ClearAllPoints(); swlEdit:SetPoint("LEFT", pageDPS, "TOPLEFT", COL2, y - 2)
        local sv = aplD.config and aplD.config.swl_notUseDuochongsheji
        swlEdit:SetText((sv ~= nil) and tostring(sv) or "")
        swlEdit:Show(); y = y - ROW_H
    else
        swlLbl:Hide(); swlEdit:Hide()
    end
    syncDecision()
    syncBurst()
    local contentH = (-y)
    pages[4]:SetSize(CFG_W, contentH + 8)
    lastContentH[4] = contentH
    unifyPanelHeight()
end

-- ===== 治疗页流式下推 (治疗辅助: 减伤/驱散/回蓝), 与DPS爆发页彻底隔离 =====
relayoutHeal = function()
    local y = FLOW_Y0
    healSec(y); y = y - SEC_H
    -- 全开/全关按钮: 标题行右侧(COL2 起), 无治疗辅助时不显示
    local hs0 = getHealList()
    if #hs0 > 0 then
        healAllOn:ClearAllPoints(); healAllOn:SetPoint("LEFT", pageHeal, "TOPLEFT", COL2, y + 4)
        healAllOff:ClearAllPoints(); healAllOff:SetPoint("LEFT", pageHeal, "TOPLEFT", COL2 + 46, y + 4)
        healAllOn:Show(); healAllOff:Show()
    else
        healAllOn:Hide(); healAllOff:Hide()
    end
    healHint:ClearAllPoints(); healHint:SetPoint("LEFT", pageHeal, "TOPLEFT", COL1, y); y = y - HINT_H
    local hs = getHealList(); local m = #hs
    for i = 1, HEAL_SUPPORT_MAX do
        local holder = healCbs[i]
        local e = hs[i]
        if e then
            local key, name, defaultOn = e[1], e[2], e[3]
            holder.defaultOn = defaultOn or false
            holder.cb.key = key
            holder.lbl:SetText(clientSkillName(name))
            holder.cb:ClearAllPoints()
            holder.cb:SetPoint("LEFT", pageHeal, "TOPLEFT", COL1, y)
            holder.cb:SetChecked(healOn(key, holder.defaultOn))
            if holder.ref then holder.ref() end
            holder.cb:Show()
            y = y - ROW_H
        else
            holder.cb.key = nil
            holder.cb:Hide()
        end
    end
    if m == 0 then
        healNone:ClearAllPoints(); healNone:SetPoint("LEFT", pageHeal, "TOPLEFT", COL1, y)
        healNone:Show(); y = y - ROW_H
    else
        healNone:Hide()
    end
    syncHeal()
    local contentH = (-y)
    pages[5]:SetSize(CFG_W, contentH + 8)
    lastContentH[5] = contentH
    unifyPanelHeight()
end
relayoutBurst()
relayoutHeal()

-- 防出屏
-- 防出屏 (基于 db.cfgX/cfgY 计算目标, 不依赖 GetCenter, 因 cfg:Show() 后首帧 GetCenter 可能为 nil 导致漏修正)
function clampCfg()
    local ucx, ucy = UIParent:GetCenter()
    if not (ucx and ucy) then return end
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    if not (sw and sh) then return end
    -- 校验/重置 uiScale (防某些角色存了异常缩放导致面板不可见)
    local us = db.uiScale
    if not us or us <= 0.1 or us > 4 then
        us = 1
        db.uiScale = 1
        cfg:SetScale(1)
    end
    local w = (cfg:GetWidth() or 400) * (cfg:GetScale() or us)
    local h = (cfg:GetHeight() or 560) * (cfg:GetScale() or us)
    -- 面板过高时仅限制高度到屏幕内(不再缩放整个面板导致字太小/不可读, I2/I3)
    if h > sh * 0.98 then
        local nh = math.floor(sh * 0.95)
        cfg:SetHeight(nh)
        w = (cfg:GetWidth() or 400) * (cfg:GetScale() or us)
        h = nh * (cfg:GetScale() or us)
    end
    -- 期望中心 = UIParent 中心 + db 偏移; clamp 到屏幕内
    local ncx = ucx + (db.cfgX or 0)
    local ncy = ucy + (db.cfgY or 0)
    if ncx - w/2 < 0 then ncx = w/2 end
    if ncx + w/2 > sw then ncx = sw - w/2 end
    if ncy - h/2 < 0 then ncy = h/2 end
    if ncy + h/2 > sh then ncy = sh - h/2 end
    db.cfgX = ncx - ucx
    db.cfgY = ncy - ucy
    cfg:ClearAllPoints()
    cfg:SetPoint("CENTER", UIParent, "CENTER", db.cfgX, db.cfgY)
    cfg:Show()
end

cfg:SetScale(db.uiScale or 1)
if db.cfgX and db.cfgY then
    cfg:SetPoint("CENTER", UIParent, "CENTER", db.cfgX, db.cfgY)
end

-- 底部提示
local tip = cfg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(tip)
tip:SetPoint("BOTTOMLEFT", cfg, "BOTTOMLEFT", 16, 6)
tip:SetTextColor(cv(C.textMid))
tip:SetText("高级诊断: /hgd diag  检测对比: /hgd detect")

-- ============================================================
-- Slash 命令
-- ============================================================
SLASH_HUAGUDUO1 = "/hgd"   -- 主命令
SLASH_HUAGUDUO2 = "/ly"    -- 兼容别名(长期习惯), 提示文本统一用 /hgd
SlashCmdList["HUAGUDUO"] = function(msg)
    msg = (msg or ""):lower()
    if msg == "" or msg == "open" or msg == "cfg" or msg == "panel" or msg == "config" then
        cfg:Show()
        showPage(activePage)
    elseif msg == "help" or msg == "?" then
        print("花咕朵: /hgd 打开配置面板")
        print("花咕朵: /hgd diag 专精诊断  /hgd detect 施放对比检测  /hgd data 数据诊断  /hgd learn 学习采集  /hgd tree 树形态诊断  /hgd wf 形态波动诊断  /hgd export 导出设置  /hgd import <串> 导入设置")
    elseif msg == "export" then
        -- 导出显示/交互设置(I8): 换角色迁移用
        local parts = {}
        local scalars = { "enabled","keybind","scale","alpha","showCD","showName","showBorder","glowReady","dimCooldown","showIcon","lockPos","throttleInterval","cooldownClash","autoRacial","autoTrinket","autoPotion" }
        for _, k in ipairs(scalars) do
            local v = db[k]
            if v ~= nil then parts[#parts+1] = k .. "=" .. tostring(v) end
        end
        print("花咕朵[导出] 复制以下设置串, 换角色后执行: /hgd import <串>")
        print("花咕朵[导出] " .. table.concat(parts, " "))
    elseif msg == "import" or msg:match("^import%s") then
        -- 导入显示/交互设置(I8): 解析 key=value 串并应用+即时刷新
        local arg = msg:match("^import%s+(.+)$")
        if not arg or arg == "" then print("花咕朵[导入] 用法: /hgd import <导出的设置串>"); return end
        for k, v in string.gmatch(arg, "([%w_]+)=([^%s]+)") do
            if v == "true" then db[k] = true
            elseif v == "false" then db[k] = false
            elseif tonumber(v) then db[k] = tonumber(v)
            else db[k] = v end
        end
        panel:SetSize(58 * (db.scale or 1), 58 * (db.scale or 1)); resizeCastBtn(); applyPanelAlpha(db.alpha or 0.6); applyBrandScale(db.scale or 1)
        if db.showIcon == false then panel:Hide() else panel:Show() end
        if Executor and Executor.setKeybind then Executor.setKeybind(db.keybind or "F8") end
        if Executor and Executor.setEnabled then Executor.setEnabled(db.enabled ~= false) end
        bindBtn.text:SetText("按键绑定: " .. tostring(db.keybind or "F8"))
        scaleSlider:SetValue(db.scale or 1); alphaSlider:SetValue(db.alpha or 0.6)
        showCb:SetChecked(db.showCD ~= false); nameCb:SetChecked(db.showName ~= false)
        borderCb:SetChecked(db.showBorder ~= false); glowCb:SetChecked(db.glowReady ~= false)
        dimCb:SetChecked(db.dimCooldown ~= false); showIconCb:SetChecked(db.showIcon ~= false); lockCb:SetChecked(db.lockPos == true)
        throttleSlider:SetValue(db.throttleInterval or 0.05); clashSlider:SetValue(db.cooldownClash or 0)
        print("花咕朵[导入] 设置已应用")
    elseif msg == "wf" then
        -- 形态波动诊断: 持续8秒采样 GetShapeshiftForm()/GetShapeshiftFormID(), 施放治疗技能时观察是否瞬时波动
        local start = GetTime()
        local lastStr = ""
        local f = CreateFrame("Frame")
        f:SetScript("OnUpdate", function()
            local now = GetTime()
            local sf, sfi = GetShapeshiftForm(), GetShapeshiftFormID()
            local casting = UnitCastingInfo("player") ~= nil
            local chann = UnitChannelInfo("player") ~= nil
            local str = string.format("t=%+.1f form=%s formID=%s cast=%s", now-start, tostring(sf), tostring(sfi), (casting and "Y" or (chann and "C" or "n")))
            if str ~= lastStr then
                print("花咕朵[wf] " .. str)
                lastStr = str
            end
            if now - start >= 8 then
                f:SetScript("OnUpdate", nil)
                print("花咕朵[wf] 采集结束(8s)")
            end
        end)
        print("花咕朵[wf] 开始采集8s: 请在期间施放治疗技能(cast=Y读条/C引导/n空闲)")
    elseif msg == "tree" then
        -- 形态检测诊断: GetShapeshiftFormID()==DRUID_TREE_FORM(2)=树形态(官方TutorialLogic同款判断)
        --  实测: 生命之树形态 GetShapeshiftForm()=5(旧索引), GetShapeshiftFormID()=2(现代常量, 判定用这个)
        local sf, sfi = GetShapeshiftForm(), GetShapeshiftFormID()
        local inTree = sfi == 2
        print(string.format("花咕朵[tree] 形态检测 GetShapeshiftForm()=%s GetShapeshiftFormID()=%s isTreeForm=%s", tostring(sf), tostring(sfi), tostring(inTree)))
        -- 生命之树光环诊断(保留对照): 打印33891光环在时光服的真实数据(名字/ID/时长), 确认为何检测不稳定
        local tn = GetSpellInfo(33891) or ""
        print("花咕朵[tree] 树形态光环诊断  GetSpellInfo(33891)=" .. tostring(tn))
        local foundC, foundU = 0, 0
        if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
            local idx = 1
            while true do
                local ok, info = pcall(C_UnitAuras.GetAuraDataByIndex, "player", idx, "HELPFUL")
                if not ok or not info then break end
                local sid = tonumber(info.spellId or 0)
                local nm = (info.name or "") .. ""
                local hit = (sid == 33891) or (tn ~= "" and (nm:find(tn, 1, true) or (nm:gsub("%s","") == tn:gsub("%s",""))))
                if hit then
                    foundC = foundC + 1
                    if foundC <= 5 then
                        print(string.format("  C命中[%d] name=%q id=%s dur=%s exp=%s", idx, tostring(info.name), tostring(info.spellId), tostring(info.duration), tostring(info.expirationTime)))
                    end
                end
                idx = idx + 1
                if idx > 200 then break end
            end
        end
        print("  C_UnitAuras(HELPFUL)命中=" .. foundC)
        local index = 1
        while true do
            local name, _, _, _, dur, exp, _, _, _, _, spellID = UnitBuff("player", index)
            if not name then break end
            local nm = name .. ""
            local hit = (spellID and spellID == 33891) or (tn ~= "" and (nm:find(tn, 1, true) or (nm:gsub("%s","") == tn:gsub("%s",""))))
            if hit then
                foundU = foundU + 1
                if foundU <= 5 then
                    print(string.format("  U命中[%d] name=%q id=%s dur=%s exp=%s", index, tostring(name), tostring(spellID), tostring(dur), tostring(exp)))
                end
            end
            index = index + 1
            if index > 200 then break end
        end
        print("  UnitBuff命中=" .. foundU)
    elseif msg == "db" then
        print("花咕朵: [内存db] 键位=" .. tostring(db.keybind) .. " 缩放=" .. tostring(db.scale) .. " 透明度=" .. tostring(db.alpha))
    elseif msg == "ui" then
        -- 只读诊断: 枚举花咕朵创建的全部顶层帧, 用于定位屏幕残留来源
        local frames = { "HuaGuDuoPanel", "HuaGuDuoConfig", "HuaGuDuoCooldown", "HuaGuDuoComm", "HuaGuDuoBridge" }
        for _, nm in ipairs(frames) do
            local f = _G[nm]
            if f then
                local shown = f:IsShown() and "显示" or "隐藏"
                local left, top = f:GetLeft(), f:GetTop()
                local w, h = f:GetWidth(), f:GetHeight()
                print(string.format("花咕朵[ui] %s type=%s %s pos=(%.0f,%.0f) size=%.0fx%.0f",
                    nm, f:GetObjectType() or "?", shown, left or 0, top or 0, w or 0, h or 0))
            else
                print("花咕朵[ui] " .. nm .. " 不存在")
            end
        end
        -- 枚举配置面板子帧(含可能的暴雪原生残留)
        for i = 1, cfg:GetNumChildren() do
            local c = select(i, cfg:GetChildren())
            local cn = c and c:GetName() or "(无名)"
            local ct = c and (c:GetObjectType() or "?")
            local cs = c and c:IsShown() and "显示" or "隐藏"
            print(string.format("花咕朵[ui]  cfg子 #%d name=%s type=%s %s", i, cn, ct, cs))
        end
        -- 主面板隐藏根因快检(updateDisplay 隐藏条件: !enabled 或 !Executor 或 showIcon==false)
        local _ex = HuaGuDuo.Executor
        print("花咕朵[ui]  主面板状态: IsShown=" .. tostring(panel:IsShown())
            .. " showIcon=" .. tostring(db.showIcon)
            .. " enabled=" .. tostring(db.enabled)
            .. " Executor存在=" .. tostring(_ex ~= nil))
        local _panelL, _panelT = panel:GetLeft(), panel:GetTop()
        local _ux, _uy = UIParent:GetWidth(), UIParent:GetHeight()
        print("花咕朵[ui]  位置: left=" .. tostring(_panelL) .. " top=" .. tostring(_panelT)
            .. " 屏=" .. tostring(_ux) .. "x" .. tostring(_uy)
            .. " (越界即图标跑出屏外)")
        print("花咕朵: 如看到某个帧名字出现在残留位置, 告诉我该名字即可精准删除")
    elseif msg == "diag" then
        if HuaGuDuo.APLLoader and HuaGuDuo.APLLoader.Debug then HuaGuDuo.APLLoader.Debug() end
        local cls = HuaGuDuo.APLLoader and HuaGuDuo.APLLoader.GetClassToken() or "?"
        local spec = HuaGuDuo.APLLoader and HuaGuDuo.APLLoader.GetSpecName() or "?"
        print("花咕朵: 职业=" .. tostring(cls) .. " 专精=" .. tostring(spec) .. " 当前APL=" .. tostring(HuaGuDuo.APL and HuaGuDuo.APL.Name or "nil"))
        if Executor and Executor.diag then print(Executor.diag()) end
    elseif msg == "log" then
        if Executor and Executor.log then print(Executor.log()) end
    elseif msg == "buffs" or msg == "buff" then
        if Executor and Executor.buffs then print(Executor.buffs()) end
    elseif msg == "cast" then
        if Executor and Executor.castdiag then print(Executor.castdiag()) end
    elseif msg == "detect" or msg == "check" then
        if Executor and Executor.detect then print(Executor.detect()) end
    elseif msg == "data" then
        if Executor and Executor.datadiag then print(Executor.datadiag()) end
    elseif msg == "find2" then
        -- 运行时精确定位"2": 扫描主面板与配置面板所有可见非空文本(含子帧递归)
        local function _scanText(_f, _tag, _out, _dep)
            for _i = 1, _f:GetNumRegions() do
                local _r = select(_i, _f:GetRegions())
                if _r and _r:GetObjectType() == "FontString" and _r:IsShown() then
                    local _tx = _r:GetText() or ""
                    if _tx ~= "" then
                        local _l, _t = _r:GetLeft(), _r:GetTop()
                        local _w, _h = _r:GetWidth(), _r:GetHeight()
                        local _extra = ""
                        if _tx:find("2") then
                            local _pp = {}
                            local _p = _r:GetParent()
                            while _p do
                                local _pl, _pt = _p:GetLeft(), _p:GetTop()
                                table.insert(_pp, string.format("%s/%s@(%.0f,%.0f)", _p:GetObjectType() or "?", _p:GetName() or "(无名)", _pl or 0, _pt or 0))
                                _p = _p:GetParent()
                            end
                            _extra = "  [父链] " .. table.concat(_pp, " <- ")
                        end
                        table.insert(_out, string.format("%s%s=%q @(%.0f,%.0f) %.0fx%.0f%s",
                            string.rep("  ", _dep or 0), _r:GetName() or "(无名)", _tx,
                            _l or 0, _t or 0, _w or 0, _h or 0, _extra))
                    end
                end
            end
            for _i = 1, _f:GetNumChildren() do
                local _c = select(_i, _f:GetChildren())
                if _c then _scanText(_c, _tag, _out, (_dep or 0) + 1) end
            end
        end
        local _lines = {}
        table.insert(_lines, "== 主面板 ==")
        _scanText(panel, "panel", _lines, 0)
        table.insert(_lines, "== 配置面板 ==")
        _scanText(cfg, "cfg", _lines, 0)
        for _, _line in ipairs(_lines) do print(_line) end
        print("花咕朵: 以上为两个面板全部可见文本, 请把含'2'的行的完整信息发我")
    elseif msg == "status" then
        if not Executor then print("花咕朵: Executor未初始化") return end
        local now = GetTime()
        local cr = Executor.castLockUntil and (Executor.castLockUntil - now) or 0
        local dd = Executor.lastCastDedupUntil and (Executor.lastCastDedupUntil - now) or 0
        local pos = _G.HuaGuDuo_Snapshot
        print("花咕朵[状态] enabled=" .. tostring(Executor.enabled) .. " protect=" .. tostring(Executor.protect) .. " castRemain=" .. tostring(Executor.castRemain) .. " castLock剩=" .. tostring(math.floor(cr*100)/100) .. " dedup剩=" .. tostring(math.floor(dd*100)/100) .. " gcdBase=" .. tostring(Executor.curGCDBase))
        print("花咕朵[状态] chanPos=" .. tostring(pos) .. " display=" .. tostring(Executor._displayPos) .. " chanID=" .. tostring(Executor.chanID) .. " lastCastID=" .. tostring(Executor.lastCastID))
        if pos and pos >= 1 and HuaGuDuo and HuaGuDuo.APL and HuaGuDuo.APL.ActionList and HuaGuDuo.APL.ActionList[pos] then
            local row = HuaGuDuo.APL.ActionList[pos]
            print("花咕朵[状态] 推荐" .. pos .. " id=" .. tostring(row[1]) .. " type=" .. tostring(row[2]) .. " val=" .. tostring(row[3]))
        elseif pos then
            print("花咕朵[状态] 推荐位置" .. pos .. " 未注册在ActionList(不施放=按钮失效根因)")
        else
            print("花咕朵[状态] 无推荐(chanPos=nil)")
        end
    elseif msg == "probe" or msg:match("^probe%s") then
        local num = msg:match("^probe%s+(%d+)")
        if Executor and Executor.probe then print(Executor.probe(num and tonumber(num) or 20)) end
    elseif msg == "burst" then
        -- 爆发/瞬发施放追踪: 查看瞬发爆发施放后逐帧释放层状态(定位瞬发后断档静默根因)
        if Executor and Executor.burstTrace then print(Executor.burstTrace()) end
    elseif msg == "rec" then
        -- 推荐刷新追踪: 查看最近推荐变化(旧->新技能/触发源/读条/gcd), 定位"疯狂刷新推荐"根因
        if Executor and Executor._recLog then
            print("=== 花咕朵 推荐刷新追踪 (最近" .. #Executor._recLog .. "条, t从第1条起) ===")
            local t0 = Executor._recLog[1] and Executor._recLog[1].t or 0
            for i, r in ipairs(Executor._recLog) do
                print(string.format("[%d] t=%.2f 旧=%d -> 新=%d force=%d 读条=%d gcd=%.2f",
                    i, r.t - t0, r.from, r.to, r.force, r.casting, r.gcd))
            end
        else
            print("花咕朵: 暂无推荐刷新记录(尚未切换过技能)")
        end
    elseif msg == "castlog" or msg:match("^castlog%s") then
        -- 客户端实际施放日志: 核对插件信道施放 vs 客户端实际施放, 定位重复施法(探针只看信道帧, 客户端施放是盲区)
        if Executor and Executor.printClientCast then Executor.printClientCast() end
    elseif msg == "verifyids" or msg == "verify" then
        local A = {
            {1284379, "兽王猎-雄鹰射击BUFF(极高)"},
            {1298728, "惩戒-祈求圣光"}, {1299090, "惩戒-正义buff"}, {1298723, "惩戒-圣光裁决buff"},
            {1299086, "惩戒-buff"}, {1298725, "惩戒-buff"},
            {1283507, "武器战-破坏能手buff"}, {413763, "武器战-重伤debuff"},
            {1299469, "暗牧-暗言术：渊"}, {1283513, "恢复德-树皮buff"},
            {1284421, "冰法-寒冰宝珠"}, {1320276, "元素萨-火山"}, {1309397, "平衡德-轨道炮"},
            {48660, "战斗贼-出血"}, {53601, "防骑-圣洁护盾"}, {49284, "恢复萨-大地之盾"},
            {47450, "防战-英勇打击泄怒"},
        }
        local B = {
            {9999998, "爆发占位(骑/战/贼)"}, {9999999, "猎-远程爆发"}, {9999994, "生存猎爆发"},
            {9999996, "冰法爆发A"}, {9999997, "冰法爆发B"}, {999006, "恶魔术爆发"},
            {1295386, "毁灭术爆发(=混沌流星,宏按名施放)"}, {1282540, "毁伤贼爆发(=转嫁,spell直按ID)"},
            {1284199, "兽王-雄鹰宏"}, {1284198, "兽王-豪猪宏"}, {425777, "猎-陷阱发射器宏"},
        }
        print("花咕朵[A组判定用ID]必须真实---")
        for _, item in ipairs(A) do
            local name = GetSpellInfo(item[1])
            if name then
                print("花咕朵[✓] " .. item[1] .. " " .. item[2] .. " = " .. tostring(name))
            else
                print("花咕朵[✗] " .. item[1] .. " " .. item[2] .. " = 无(需改ID)")
            end
        end
        print("花咕朵[B组占位宏ID]预期✗(走宏执行)---")
        for _, item in ipairs(B) do
            local name = GetSpellInfo(item[1])
            if name then
                print("花咕朵[✓] " .. item[1] .. " " .. item[2] .. " = " .. tostring(name))
            else
                print("花咕朵[✗] " .. item[1] .. " " .. item[2] .. " = 无(预期)")
            end
        end
    else
        print("花咕朵: 所有功能在配置面板, 输入 /hgd 打开")
    end
end

-- ============================================================
-- 持久化: ADDON_LOADED / PLAYER_LOGIN 注入保存值并刷新控件
-- ============================================================
local function syncUI()
    db = HuaGuDuoDB
    cfg:Hide()   -- 加载后配置面板强制隐藏(仅 /hgd 打开)
    if db.keybind == "ALT-1" then db.keybind = "F8" end
    local sc = db.scale or 1
    panel:SetSize(52 * sc, 52 * sc)
    resizeCastBtn()
    applyPanelAlpha(db.alpha or 0.6)
    if db.showBorder then for _, e in ipairs(edges) do e:Show() end else for _, e in ipairs(edges) do e:Hide() end end
    if HuaGuDuo.Executor and HuaGuDuo.Executor.setKeybind then
        HuaGuDuo.Executor.setKeybind(db.keybind or "F8")
    end
    if scaleSlider then scaleSlider:SetValue(db.scale or 1) end
    if alphaSlider then alphaSlider:SetValue(db.alpha or 0.6) end
    if throttleSlider then throttleSlider:SetValue(db.throttleInterval or 0.05) end
    if clashSlider then clashSlider:SetValue(db.cooldownClash or 0) end
    if bindBtn and bindBtn.text then bindBtn.text:SetText("按键绑定: " .. (db.keybind or "F8")) end
    if showCb then showCb:SetChecked(db.showCD ~= false) end
    if nameCb then nameCb:SetChecked(db.showName ~= false) end
    if borderCb then borderCb:SetChecked(db.showBorder ~= false) end
    if glowCb then glowCb:SetChecked(db.glowReady ~= false) end
    if dimCb then dimCb:SetChecked(db.dimCooldown ~= false) end
    if autoRacialCb then autoRacialCb:SetChecked(db.autoRacial ~= false) end
    if autoTrinketCb then autoTrinketCb:SetChecked(db.autoTrinket ~= false) end
    if autoPotionCb then autoPotionCb:SetChecked(db.autoPotion ~= false) end
    if showIconCb then showIconCb:SetChecked(db.showIcon == true) end
    if rebuildBurst then rebuildBurst() end
    if rebuildHeal then rebuildHeal() end
end

local loadedF = CreateFrame("Frame")
loadedF:RegisterEvent("ADDON_LOADED")
loadedF:SetScript("OnEvent", function(self, ev, addon)
    if addon ~= "huaguduo" then return end
    self:UnregisterEvent(ev)
    syncUI()
end)

local loginF = CreateFrame("Frame")
loginF:RegisterEvent("PLAYER_LOGIN")
loginF:SetScript("OnEvent", function(self, ev)
    self:UnregisterEvent(ev)
    syncUI()
end)

-- 打开配置面板(主界面): 供 panel 右键单击调用 (此处 cfg/showPage/clampCfg 均已定义)
function UI.openConfig()
    cfg:Show()
    showPage(activePage)
end

UI.db = db
UI.panel = panel
UI.resizeCast = resizeCastBtn
UI.config = cfg
UI.showPage = showPage         -- 供外部/调试/mock 切页(与 openConfig 内一致)
UI.syncBurst = syncBurst       -- 供 APL_Loader 在专精切换时重新注入爆发开关
UI.rebuildBurst = rebuildBurst  -- 供 APL_Loader 在专精切换时刷新面板爆发开关
UI.syncHeal = syncHeal          -- 供 APL_Loader 在专精切换时重新注入治疗辅助开关
UI.rebuildHeal = rebuildHeal    -- 供 APL_Loader 在专精切换时刷新面板治疗辅助开关
HuaGuDuo.UI = UI
return UI
