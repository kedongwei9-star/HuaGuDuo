
-- ============================================================
-- 花咕朵 · 自动找背辅助 (HGD_BehindFinder)
--
-- 路线B: 姓名板屏幕坐标法 (不依赖任何地图/朝向API, 适配魔改客户端)
--
-- 原理:
--   BOSS永远面朝当前仇恨目标(T). 玩家在BOSS背后 ⟺ 玩家-BOSS-T三点共线
--   且BOSS居中. 此时从玩家视角看, T的姓名板与BOSS的姓名板水平重合
--   (T在BOSS正后方, 屏幕上T板在BOSS板正上方).
--
--   T板偏BOSS板右侧 → 玩家偏右 → 需向左绕
--   T板偏左侧       → 玩家偏左 → 需向右绕
--   T板明显低于BOSS板 → T在玩家与BOSS之间 → 玩家在正面区, 需大绕
--
--   水平偏移用BOSS板宽度归一化(透视下两者都随距离线性缩放, 比值与距离无关)
--
-- 前提: 开启敌方姓名板(V) + 友方姓名板(Shift+V), 且BOSS与T都在视野内
-- ============================================================

HuaGuDuo = HuaGuDuo or {}

local BehindFinder = {}
HuaGuDuo.BehindFinder = BehindFinder

local UnitExists = UnitExists
local UnitName = UnitName
local UnitGUID = UnitGUID
local UnitIsUnit = UnitIsUnit
local sin, cos, sqrt, abs, pi = math.sin, math.cos, math.sqrt, math.abs, math.pi

BehindFinder.backScore = 0          -- 当前背部分数 [-1, 1]
BehindFinder.direction = "unavailable"
BehindFinder.angleDiff = 0          -- 相对BOSS背面的角度差(度, 估算值)
BehindFinder.updateInterval = 0.15  -- 更新间隔(秒)


-- ============================================================
-- 主入口: update()
-- ============================================================
local lastUpdate = 0

function BehindFinder.update()
    local now = GetTime()
    if now - lastUpdate < BehindFinder.updateInterval then return end
    lastUpdate = now

    if not (HuaGuDuoDB and HuaGuDuoDB.behindFinderEnabled) then
        BehindFinder.direction = "unavailable"
        BehindFinder.backScore = 0
        BehindFinder._failReason = "开关未开启"
        BehindFinder._showHint = false
        return
    end

    if not UnitExists("target") then
        BehindFinder.direction = "unavailable"
        BehindFinder.backScore = 0
        BehindFinder._lastTarget = nil
        BehindFinder._failReason = "无目标"
        BehindFinder._showHint = false
        return
    end

    -- 切换目标时重置平滑状态
    local curTarget = UnitGUID("target")
    if curTarget ~= BehindFinder._lastTarget then
        BehindFinder._lastTarget = curTarget
        BehindFinder._outInit = nil
    end

    BehindFinder.tryNameplates()
end


-- ============================================================
-- 在WorldFrame子对象中按名字查找姓名板
-- 返回: 找到的frame, 或nil
-- 识别规则: 同时含"非空FontString名字"和"TargetingFrame血条纹理"
-- (聊天泡泡只有FontString没有血条纹理, 可区分)
-- ============================================================
local function findNameplate(unitToken, unitName)
    --[2026-11-04 熊猫人适配: 5.5.4 姓名板由 C_NamePlate 管理, WorldFrame:GetChildren 里
    -- 已不再挂姓名板. 优先按单位令牌直接取板, 取不到再回退旧版扫描(时光服/旧客户端)]
    if C_NamePlate and C_NamePlate.GetNamePlateForUnit and unitToken then
        local plate = C_NamePlate.GetNamePlateForUnit(unitToken)
        if plate and plate:IsShown() then return plate end
    end
    --[2026-11-04 护栏: 部分客户端/沙箱没有 WorldFrame, 不能让姓名板查找每帧抛错]
    if not WorldFrame then return nil end
    local okChildren, children = pcall(WorldFrame.GetChildren, WorldFrame)
    if not okChildren or type(children) ~= "table" then return nil end
    for _, frame in ipairs(children) do
        if frame:IsShown() then
            local nameText, hasBar = nil, false
            for i = 1, select("#", frame:GetRegions()) do
                local r = select(i, frame:GetRegions())
                if r then
                    local ot = r:GetObjectType()
                    if ot == "FontString" and not nameText then
                        local t = r:GetText()
                        if t and t ~= "" then nameText = t end
                    elseif ot == "Texture" and not hasBar then
                        local tex = r:GetTexture()
                        --[5.5.4 贴图句柄返回 fileID(number), 旧客户端返回路径(string)]
                        if tex and type(tex) == "string" and tex:find("TargetingFrame") then
                            hasBar = true
                        elseif tex and type(tex) == "number" then
                            hasBar = true
                        end
                    end
                end
                if nameText and hasBar then break end
            end
            if nameText == unitName and hasBar then
                return frame
            end
        end
    end
    return nil
end


-- ============================================================
-- 主方案: 姓名板屏幕坐标三角定位
-- ============================================================
function BehindFinder.tryNameplates()
    local bossName = UnitName("target")
    if not bossName then
        BehindFinder._failReason = "无法获取目标名字"
        BehindFinder._showHint = false
        return false
    end

    --[BOSS正盯着玩家 = 玩家直接在正面区, 无需查姓名板]
    if UnitIsUnit("targettarget", "player") then
        BehindFinder._setOutput(150, 1)
        BehindFinder._failReason = nil
        BehindFinder._showHint = false
        BehindFinder._resolveDirection()
        return true
    end

    local tankName = UnitName("targettarget")
    local tankUnit = "targettarget"
    --[2026-11-04 木桩/无仇恨目标时: 用焦点(focus)作为虚拟T, 木桩测试流程=队友站对面+/focus他]
    if not tankName and UnitExists("focus") and UnitIsFriend("player", "focus") and UnitIsPlayer("focus") then
        tankName = UnitName("focus")
        tankUnit = "focus"
    end
    if not tankName then
        BehindFinder._failReason = "BOSS无仇恨目标(可将坦克设为焦点)"
        BehindFinder._showHint = true
        return false
    end

    local bossPlate = findNameplate("target", bossName)
    if not bossPlate then
        BehindFinder._failReason = "按V开敌方姓名板"
        BehindFinder._showHint = true
        BehindFinder.direction = "unavailable"
        return false
    end

    local tankPlate = findNameplate(tankUnit, tankName)
    if not tankPlate then
        BehindFinder._failReason = "按Shift+V开友方姓名板"
        BehindFinder._showHint = true
        BehindFinder.direction = "unavailable"
        return false
    end

    local bossX, bossY = bossPlate:GetCenter()
    local tankX, tankY = tankPlate:GetCenter()
    if not bossX or not tankX then
        BehindFinder._failReason = "姓名板坐标无效"
        BehindFinder._showHint = false
        BehindFinder.direction = "unavailable"
        return false
    end

    local bossW = bossPlate:GetWidth()
    if not bossW or bossW <= 0 then bossW = 100 end

    local dx = tankX - bossX
    local dy = tankY - bossY
    local ratio = dx / bossW   -- 无量纲水平偏移

    --[垂直校验: T板明显低于BOSS板 → T在玩家和BOSS之间 → 玩家在正面区]
    local angleDeg
    if dy < -(bossW * 0.25) then
        angleDeg = 150
    else
        --[经验系数60: ratio≈1.67×tan(θ/2)近战反推, 实测可微调]
        angleDeg = abs(ratio) * 60
        if angleDeg > 130 then angleDeg = 130 end
    end

    BehindFinder._setOutput(angleDeg, dx >= 0 and 1 or -1)
    BehindFinder._failReason = nil
    BehindFinder._showHint = false
    BehindFinder._resolveDirection()
    return true
end


-- ============================================================
-- 输出写入(EMA平滑防抖动) + 背部分数换算
-- ============================================================
function BehindFinder._setOutput(angleDeg, sideSign)
    local backScore = cos(angleDeg * pi / 180)
    if BehindFinder._outInit then
        BehindFinder.backScore = BehindFinder.backScore + (backScore - BehindFinder.backScore) * 0.4
        BehindFinder.angleDiff = BehindFinder.angleDiff + (angleDeg - BehindFinder.angleDiff) * 0.4
    else
        BehindFinder.backScore = backScore
        BehindFinder.angleDiff = angleDeg
        BehindFinder._outInit = true
    end
    -- sideSign: 1=玩家偏右(需向左绕), -1=玩家偏左(需向右绕)
    BehindFinder._sideSign = sideSign
end


-- ============================================================
-- 根据 backScore 解析方向建议
-- ============================================================
local BEHIND_THRESHOLD = 0.5   -- backScore ≥ 0.5 背半球(约60°扇形)
local BEHIND_STRICT = 0.7      -- backScore ≥ 0.7 完美背面(约45°扇形)
local FRONT_THRESHOLD = -0.2   -- backScore < -0.2 正面区域

function BehindFinder._resolveDirection()
    local bs = BehindFinder.backScore
    local sideSign = BehindFinder._sideSign or 1

    if bs >= BEHIND_STRICT then
        BehindFinder.direction = "behind"
    elseif bs >= FRONT_THRESHOLD then
        -- 背半球微调 或 侧面绕行, 统一按偏向给出
        if sideSign > 0 then
            BehindFinder.direction = "left"
        else
            BehindFinder.direction = "right"
        end
    else
        BehindFinder.direction = "front"
    end
end


-- ============================================================
-- 调试: 打印当前状态 + 失败原因
-- ============================================================
function BehindFinder.debug()
    print(string.format("花咕朵[找背] score=%.2f angle=%.1f° dir=%s reason=%s",
        BehindFinder.backScore, BehindFinder.angleDiff, BehindFinder.direction,
        tostring(BehindFinder._failReason or "无")))
    local bossName = UnitExists("target") and UnitName("target") or "无"
    local tankName = UnitExists("targettarget") and UnitName("targettarget") or "无"
    print(string.format("  BOSS=%s T=%s 开关=%s",
        tostring(bossName), tostring(tankName),
        tostring(HuaGuDuoDB and HuaGuDuoDB.behindFinderEnabled)))
    local bp = bossName ~= "无" and findNameplate("target", bossName) or nil
    local tankUnit = UnitExists("targettarget") and "targettarget" or (UnitExists("focus") and "focus" or nil)
    local tp = (tankName ~= "无" and tankUnit) and findNameplate(tankUnit, tankName) or nil
    if bp then
        local x, y = bp:GetCenter()
        print(string.format("  BOSS板: %.0f,%.0f 宽%.0f", x or -1, y or -1, bp:GetWidth() or -1))
    else
        print("  BOSS板: 未找到")
    end
    if tp then
        local x, y = tp:GetCenter()
        print(string.format("  T板: %.0f,%.0f", x or -1, y or -1))
    else
        print("  T板: 未找到")
    end
end


return BehindFinder
