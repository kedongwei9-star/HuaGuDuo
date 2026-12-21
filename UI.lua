

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.UI then return HuaGuDuo.UI end

local Engine = HuaGuDuo.Engine
local Executor = HuaGuDuo.Executor
local updateStatusText

local UI = {}
--[2026-10-19 质检修复U8: 前向声明局部函数, 避免showPage/clampCfg/relayoutBurst/relayoutHeal泄漏全局]
--[2026-10-20 L4修复: setDisclaimerVisible原为全局赋值泄漏, 并入此前向声明列表]
local showPage, clampCfg, relayoutBurst, relayoutHeal, setDisclaimerVisible
--[2026-10-21 D05整改: 设置面板惰性化——面板及5页签全部控件延迟到首次打开才构建(buildConfig/ensureConfig).
-- 以下名字提升为文件级前向声明, 供syncUI/导入/openConfig/斜杠命令等块外读写; 未构建前为nil,
-- 块外读写点均已加nil守卫或先ensureConfig, 行为与原加载期构建一致]
local cfg
local activePage = 1
local syncBurst, rebuildBurst, syncHeal, rebuildHeal
local enableCb, bindBtn, bindBtn2, bindBtn3, aoeCb
local scaleSlider, alphaSlider, showCb, nameCb, borderCb, dimCb, showIconCb, lockCb, hideAutoCb
local autoRacialCb, autoTrinketCb, autoPotionCb
--[2026-10-30 工具页: 团队CD/提示音勾选框需在syncUI(导入/重载后)回填状态]
-- raidCDCb, sndCb 移到 UI._raidCDCb / UI._sndCb 字段, 避免 buildConfig 新增 upvalue]

--[2026-10-30 档案页入口: 档案页内容(保存/载入/删除/短码)一直在pages[3], 但无页签可进入,
-- 只能靠 /hgd profile 命令——现提为第5页签. refreshProfileList在保存按钮闭包里被引用且
-- showPage(定义更早)切页时要刷新列表, updateModeShow在载入档案时要刷新模式显示,
-- 两者均需早于使用点可见, 提升为文件级前向声明]
--[2026-11-03 爆发策略控件: buildConfig已引用UI表, 控件引用挂UI._policy*字段供syncUI访问.
-- 不可提升为文件级local——buildConfig已接近Lua 5.1的60 upvalue上限, 再加upvalue会编译失败]
local refreshProfileList, updateModeShow
--[2026-11-15 TBC保留: 自动找背辅助控件引用]
local behindFinderCb
HuaGuDuoDB = HuaGuDuoDB or {}
--[2026-10-19 质检修复U7: LianYunDB迁移原在文件加载期执行, 此时SavedVariables未回填恒nil. 移至VARIABLES_LOADED后执行一次]
local db = HuaGuDuoDB
--[2026-10-20 H6修复: LianYunDB迁移原以next(HuaGuDuoDB)==nil判"无存档", 但加载期applyDefaults
-- 已向本表写入keybind/scale等默认key, 条件恒假成死代码. 改用表身份判定: 本客户端SV在
-- VARIABLES_LOADED才回填(替换全局表), 届时若全局仍===加载期表即证明无HuaGuDuo存档, 可安全迁移;
-- 身份不同则说明已有真实存档, 绝不迁移覆盖]
local loadTimeDB = db

--[2026-10-13 v3.0 配置版本迁移: 用户覆盖安装新版插件后, WTF里旧版SavedVariables不会自动更新,
-- 旧结构字段/旧默认值会经syncDecision等链路覆盖新版逻辑, 表现为"装了新版还是有问题".
-- 引入meta.cfgVersion版本标记, 版本不符时执行迁移(幂等):
-- 1) 决策/爆发/治疗辅助开关表整体重置: 引擎侧以==false判关(缺key=开), UI复选框按APL默认渲染,
--    重置后两者一致且回到新代码默认; 旧版bug期间写入的异常值/废弃key一并清除
-- 2) 语义变过的标量字段重置: throttleInterval旧版残留0.1/0.05会让新版推荐被节流卡顿, 强制回0
-- 3) 用户自定义保留: enabled/keybind/scale/alpha/显示开关/位置/lockPos/poolSize等不受影响
-- /hgd import导入旧版设置串后也会调用本函数, 保证导入配置同样经过迁移]
local CONFIG_VERSION = 30
function HuaGuDuo.migrateConfig(d)
if type(d) ~= "table" then return false end
d.meta = d.meta or {}
if d.meta.cfgVersion == CONFIG_VERSION then return false end
d.decisionFlags = {}
d.burstFlags = {}
d.healFlags = {}
d.throttleInterval = 0
d.envReport = nil
d.meta.cfgVersion = CONFIG_VERSION
return true
end
--[2026-10-13 迁移时序修正: SavedVariables在VARIABLES_LOADED事件才回填进HuaGuDuoDB,
-- 若在UI.lua加载期(回填前)执行迁移, 重置字段会被存档旧值覆盖回去, 迁移失效.
-- 迁移延后到PLAYER_LOGIN(晚于VARIABLES_LOADED, 回填已完成)执行一次.
-- 同时补两处加载期快照残留: Executor.KEYBIND在加载期快照恒为"F8"(自定义键位失效,
-- 需回填后重设), setEnabled同理按存档值重设; poolSize/throttleInterval运行时直读全局无需处理]
local migF = CreateFrame("Frame")
migF:RegisterEvent("PLAYER_LOGIN")
migF:SetScript("OnEvent", function(self)
self:UnregisterEvent("PLAYER_LOGIN")
--[2026-10-15 Bug修复: 此处原用文件级local db——该引用捕获于文件加载期(SV回填前),
-- 回填后全局HuaGuDuoDB被替换, db成孤儿表: 迁移作用于孤儿表(真实存档未迁移,
-- throttleInterval残留0.05实证), setKeybind读到默认"F8"并写回全局覆盖用户键位.
-- 改为每次实时读全局]
local gdb = _G.HuaGuDuoDB or {}
if HuaGuDuo.migrateConfig(gdb) then
print("花咕朵: 检测到旧版配置, 已自动迁移到v3.0设置结构 (界面自定义已保留)")
end
if Executor and Executor.setKeybind then Executor.setKeybind(gdb.keybind or "F8") end
if Executor and Executor.setKeybind2 and gdb.keybind2 then Executor.setKeybind2(gdb.keybind2) end
if Executor and Executor.setKeybindCycle then Executor.setKeybindCycle(gdb.keybindCycle) end
if Executor and Executor.setEnabled then Executor.setEnabled(gdb.enabled ~= false) end
--[2026-10-30 换肤: 存档皮肤此前只在打开设置面板(buildConfig末尾)时才应用, 用户不打开设置
-- 就永远看到默认配色(切换过皮肤也"跟没换一样"). SV回填后立即按存档皮肤全量重绘一次]
if HuaGuDuo.UI and HuaGuDuo.UI.applySkin then pcall(HuaGuDuo.UI.applySkin, gdb.skin or "default") end
end)

--[2026-10-18 修复设置不保存: 本文件加载期(上文)创建的表在SavedVariables回填(VARIABLES_LOADED)
-- 时会被存档表整体替换, 文件级db若不重绑即成孤儿表, UI面板所有写入落进孤儿表, 登出即丢
-- (存档实证: burstFlags/decisionFlags/healFlags全空, 而Executor直写全局的keybind幸存).
-- 默认值应用抽成幂等函数; db在VARIABLES_LOADED/ADDON_LOADED/PLAYER_LOGIN三处重绑到真实存档表]
local function applyDefaults(t)
t.enabled = t.enabled ~= nil and t.enabled or true
t.keybind = t.keybind or "F8"
if t.keybind == "ALT-1" then t.keybind = "F8" end
t.scale = t.scale or 1.0
t.alpha = t.alpha ~= nil and t.alpha or 0.6
t.showCD = t.showCD ~= nil and t.showCD or true
--[2026-11-13 安全按钮直投: 默认开启; 关闭后回退旧GAP派发, 供真机A/B回归]
t.useDirectDispatch = t.useDirectDispatch ~= false
t.showName = t.showName ~= nil and t.showName or true
t.showBorder = t.showBorder ~= nil and t.showBorder or true
t.dimCooldown = t.dimCooldown ~= nil and t.dimCooldown or true
t.autoBurst = t.autoBurst ~= nil and t.autoBurst or true
t.autoRacial = t.autoRacial ~= nil and t.autoRacial or true
t.autoTrinket = t.autoTrinket ~= nil and t.autoTrinket or true
t.autoPotion = t.autoPotion ~= nil and t.autoPotion or true
--[2026-11-15 TBC保留: 自动找背辅助(时光服4.5已下线该模块, TBC版保留, 默认关闭)]
t.behindFinderEnabled = t.behindFinderEnabled ~= nil and t.behindFinderEnabled or false
t.keybindCycle = t.keybindCycle ~= nil and t.keybindCycle or nil
t.poolSize = t.poolSize or 500
--[2026-10-08 v0.2 性能优化: throttleInterval默认改为0，每帧更新保证提示零延迟]
t.throttleInterval = t.throttleInterval ~= nil and t.throttleInterval or 0
t.showIcon = t.showIcon ~= nil and t.showIcon or true
t.x = t.x or -200
t.y = t.y or 100
t.burstFlags = t.burstFlags or {}
t.healFlags = t.healFlags or {}
t.decisionFlags = t.decisionFlags or {}
--[2026-11-12 彻底移除序列模式: 清理历史存档中的相关字段]
t.loopMode = nil
t.sequences = nil
t.indexMode = nil
--[2026-11-12 清理: 手套附魔开关统一由 decisionFlags.useGlovesAuto 承载;
-- 旧存档的顶层 useGlovesAuto 迁移一次后删除, Engine/Executor 只读一个入口]
if t.useDirectDispatch ~= nil then
local ex = _G.HuaGuDuo and _G.HuaGuDuo.Executor
if ex then ex.useDirectDispatch = t.useDirectDispatch end
end
if t.useGlovesAuto ~= nil then
if t.decisionFlags.useGlovesAuto == nil then t.decisionFlags.useGlovesAuto = t.useGlovesAuto end
t.useGlovesAuto = nil
end
--[2026-11-03 爆发策略默认值: 默认"智能窗口+全部条件", 等待超时自动降级, 兼顾收益与不漏爆发]
t.burstPolicy = t.burstPolicy or {}
local bp = t.burstPolicy
bp.mode = bp.mode or "smart"
if bp.waitRaid == nil then bp.waitRaid = true end
if bp.waitTrinket == nil then bp.waitTrinket = true end
if bp.waitSelf == nil then bp.waitSelf = true end
if bp.avoidBoss == nil then bp.avoidBoss = true end
if bp.maxWait == nil then bp.maxWait = 10 end
--[2026-11-03 错峰/急速重叠: 默认开启, 爆发间隔2秒, 已有急速剩余>5秒时暂缓下一个急速爆发]
if bp.stagger == nil then bp.stagger = true end
if bp.staggerGap == nil then bp.staggerGap = 2 end
if bp.hasteGuard == nil then bp.hasteGuard = true end
if bp.hasteKeep == nil then bp.hasteKeep = 5 end
t.lockPos = t.lockPos or false
--[2026-10-21 4.2新增配置字段默认值: 目标模式/皮肤/档案/音效/团队CD/时间轴/战斗日志]
t.targetMode = t.targetMode or "smart"
t.skin = t.skin or "default"
t.skinCustom = t.skinCustom or {}
t.profiles = t.profiles or {}
t.activeProfile = t.activeProfile or nil
t.sounds = t.sounds or {}
--[2026-10-21 4.2回归修复: 提示音新增主开关且默认关闭——原实现无任何开关且默认全开, 目标≤35%的斩杀期
-- 每次推荐切换(1.5s节流)都响一次, 长时间BOSS战持续提示音; 关闭后行为与4.1完全一致]
t.sounds.enabled = t.sounds.enabled or false
--[2026-10-21 T3新增: 自定义规则表(按"CLASS:SPEC"存), 默认空表=不介入推荐]
t.customAPL = t.customAPL or {}
--[2026-10-31 技能级自动释放开关: castOff[specKey][spellID]=true 表示该技能不自动释放;
-- 表默认空(缺失key=全部允许), 存档按"CLASS:SPEC"分专精保存, 切换专精互不影响]
t.castOff = t.castOff or {}
--[2026-11-04 隐藏普攻兜底: hideAutoAttack[specKey]=true 时APL回落6603不切换图标(保持上一技能显示),
-- 仅影响显示层, 施放载荷不变; 猎人系默认开启, 其余专精默认关闭, 输出页复选框可按专精改]
t.hideAutoAttack = t.hideAutoAttack or {}
t.sounds.burst = t.sounds.burst or "IG_MAINMENU_OPTION_CHECKBOX_ON"
t.sounds.execute = t.sounds.execute or "IG_MAINMENU_OPTION_CHECKBOX_ON"
t.sounds.overflow = t.sounds.overflow or "IG_MAINMENU_OPTION_CHECKBOX_ON"
t.raidCD = t.raidCD or { enabled = false, x = 0, y = 0, rows = 8, filter = {} }
t.fightLogs = t.fightLogs or {}
t.maxFightLogs = t.maxFightLogs or 10
--[2026-11-01 默认打开位置固定屏幕中间: 旧存档里残留的cfgX/cfgY会把设置面板开在偏移位置,
-- 首次升级清一次(meta.cfgCentered标记), 之后用户拖动仍照旧记忆]
t.meta = t.meta or {}
if not t.meta.cfgCentered then
t.cfgX = 0
t.cfgY = 0
t.meta.cfgCentered = true
end
return t
end
--[2026-10-18 db重绑: 把文件级db upvalue指向真实存档表(全文件闭包共享此upvalue, 一次赋值全生效);
-- 幂等, 同表时无操作. 若全局尚无表(极端时序)则兜底建表写回全局, 保证登出序列化的就是这张表]
local function rebindDB()
local g = _G.HuaGuDuoDB
if type(g) ~= "table" then g = {} _G.HuaGuDuoDB = g end
if db ~= g then
db = g
applyDefaults(db)
if Executor and Executor.setEnabled then Executor.setEnabled(db.enabled) end
return true
end
return false
end

applyDefaults(db)

if Executor and Executor.setEnabled then Executor.setEnabled(db.enabled) end

--[2026-10-21 4.2皮肤系统: C表抽为UI.C可写引用, 新增皮肤预设与applySkin应用函数;
-- 默认皮肤保持原值, 用户切换后无需重建Frame即可全量刷新]
--[2026-10-30 换肤修复: 原实现只有主面板bg/glow/技能名/模式钮4处取皮肤色, 且"暗夜"与"默认"
-- 色差极小, 切换后几乎看不出变化; 设置面板整窗颜色又全部硬编码, 完全不跟随皮肤. 现补齐完整
-- 色板(窗体/标题栏/页签/按钮/勾选/滑条/输入框/弹窗/提示框/列表行), 三套皮肤色相明显区分,
-- 全部创建点都登记到UI.skinWidgets, 切换皮肤即时全量重绘主面板与设置界面]
--[2026-11-02 美化重配默认皮肤(用户选定"深色+冷蓝银"): 底色加深压成炭黑蓝, 主强调改银蓝,
-- 金色全部退役; 文字对比整体拉开一档, 按钮/页签/滑条同套冷银体系. 三套皮肤(默认/暗夜/鎏金)结构不变]
--[2026-11-03 配色升级(用户选定"冷蓝银+双点缀/精致内敛"): 冷蓝银仍是主色, 新增薄荷青与暖琥珀
--两个第二强调色族——薄荷青只用于"成功/就绪/已勾选"这类状态点, 暖琥珀只用于品牌与重点文字;
--轮廓与文字对比整体上调半档, 深底色略微提亮并降低饱和度, 消除"纯黑+高饱和蓝"的刺眼感]
local C = {
surface = { 0.050, 0.058, 0.074, 0.88 },
surfaceHi = { 0.074, 0.088, 0.112, 0.97 },
border = { 0.245, 0.310, 0.385, 0.85 },
line = { 0.150, 0.200, 0.265, 0.52 },
accent = { 0.600, 0.730, 0.900, 1.0 },
ready = { 0.460, 0.860, 0.760, 0.95 },
readyDim = { 0.460, 0.860, 0.760, 0.0 },
textHi = { 0.940, 0.965, 1.000 },
textMid = { 0.645, 0.715, 0.815 },
textAccent = { 0.850, 0.905, 0.985 },
checkOff = { 0.100, 0.130, 0.175, 0.95 },
checkOn = { 0.460, 0.860, 0.760, 1.0 },
iconDim = { 0.480, 0.520, 0.580, 1.0 },
titleBar = { 0.048, 0.056, 0.072, 0.99 },
titleText = { 0.920, 0.955, 1.000 },
brand = { 0.950, 0.800, 0.500, 0.95 },
inset = { 0.068, 0.082, 0.105, 1.0 },
insetBd = { 0.255, 0.330, 0.430, 0.85 },
tabOn = { 0.105, 0.150, 0.205, 1.0 },
tabOff = { 0.052, 0.062, 0.080, 0.95 },
btn = { 0.098, 0.122, 0.158, 0.98 },
btnHover = { 0.145, 0.185, 0.235, 0.99 },
btnDown = { 0.185, 0.235, 0.300, 1.0 },
btnBd = { 0.255, 0.325, 0.415, 0.85 },
btnBdHover = { 0.520, 0.640, 0.820, 0.95 },
track = { 0.145, 0.180, 0.230, 0.95 },
thumb = { 0.600, 0.730, 0.900, 1.0 },
thumbHover = { 0.820, 0.900, 1.000, 1.0 },
checkHover = { 0.155, 0.205, 0.275, 1.0 },
popBg = { 0.052, 0.062, 0.080, 0.99 },
tipBg = { 0.028, 0.036, 0.050, 0.97 },
tipBd = { 0.310, 0.410, 0.545, 0.90 },
row = { 0.072, 0.090, 0.118, 0.55 },
highlight = { 0.300, 0.450, 0.650, 0.30 },
accentDim = { 0.400, 0.500, 0.650, 0.90 },
success = { 0.460, 0.860, 0.760, 1.0 },
successDim = { 0.460, 0.860, 0.760, 0.0 },
warm = { 0.950, 0.800, 0.500, 1.0 },
warmDim = { 0.950, 0.800, 0.500, 0.0 },
--[2026-11-03 边框/转角专用色: 与外框border、强调accent解耦, 每套皮肤可单独微调内衬线/角标/铆钉,
-- 换肤时由makeFrameTrim的skinAdd统一重绘]
trimLine = { 0.245, 0.310, 0.385, 0.55 },
trimCorner = { 0.600, 0.730, 0.900, 0.62 },
trimStud = { 0.950, 0.800, 0.500, 0.50 },
--[2026-11-03 贴图材质: 窗框九宫格为灰阶蚀刻贴图, 用独立frameTint染色, 不再跟随border(过暗导致浮雕糊成一片)]
frameTint = { 0.470, 0.585, 0.740, 0.88 },
iconTint = { 1.0, 1.0, 1.0 },
}
UI.C = C
UI.skins = {
default = {
surface = { 0.050, 0.058, 0.074, 0.88 }, surfaceHi = { 0.074, 0.088, 0.112, 0.97 },
border = { 0.245, 0.310, 0.385, 0.85 }, line = { 0.150, 0.200, 0.265, 0.52 },
accent = { 0.600, 0.730, 0.900, 1.0 }, ready = { 0.460, 0.860, 0.760, 0.95 },
readyDim = { 0.460, 0.860, 0.760, 0.0 },
textHi = { 0.940, 0.965, 1.000 }, textMid = { 0.645, 0.715, 0.815 },
textAccent = { 0.850, 0.905, 0.985 }, checkOff = { 0.100, 0.130, 0.175, 0.95 },
checkOn = { 0.460, 0.860, 0.760, 1.0 }, iconDim = { 0.480, 0.520, 0.580, 1.0 },
titleBar = { 0.048, 0.056, 0.072, 0.99 }, titleText = { 0.920, 0.955, 1.000 },
brand = { 0.950, 0.800, 0.500, 0.95 }, inset = { 0.068, 0.082, 0.105, 1.0 },
insetBd = { 0.255, 0.330, 0.430, 0.85 }, tabOn = { 0.105, 0.150, 0.205, 1.0 },
tabOff = { 0.052, 0.062, 0.080, 0.95 }, btn = { 0.098, 0.122, 0.158, 0.98 },
btnHover = { 0.145, 0.185, 0.235, 0.99 }, btnDown = { 0.185, 0.235, 0.300, 1.0 },
btnBd = { 0.255, 0.325, 0.415, 0.85 }, btnBdHover = { 0.520, 0.640, 0.820, 0.95 },
track = { 0.145, 0.180, 0.230, 0.95 }, thumb = { 0.600, 0.730, 0.900, 1.0 },
thumbHover = { 0.820, 0.900, 1.000, 1.0 }, checkHover = { 0.155, 0.205, 0.275, 1.0 },
popBg = { 0.052, 0.062, 0.080, 0.99 }, tipBg = { 0.028, 0.036, 0.050, 0.97 },
tipBd = { 0.310, 0.410, 0.545, 0.90 }, row = { 0.072, 0.090, 0.118, 0.55 },
highlight = { 0.300, 0.450, 0.650, 0.30 }, accentDim = { 0.400, 0.500, 0.650, 0.90 },
success = { 0.460, 0.860, 0.760, 1.0 }, successDim = { 0.460, 0.860, 0.760, 0.0 },
warm = { 0.950, 0.800, 0.500, 1.0 }, warmDim = { 0.950, 0.800, 0.500, 0.0 },
trimLine = { 0.245, 0.310, 0.385, 0.55 },
trimCorner = { 0.600, 0.730, 0.900, 0.62 },
trimStud = { 0.950, 0.800, 0.500, 0.50 },
frameTint = { 0.470, 0.585, 0.740, 0.88 },
iconTint = { 1.0, 1.0, 1.0 },
},
dark = {
surface = { 0.01, 0.02, 0.03, 0.92 }, surfaceHi = { 0.02, 0.04, 0.06, 0.98 },
border = { 0.07, 0.20, 0.24, 0.95 }, line = { 0.10, 0.28, 0.32, 0.60 },
accent = { 0.25, 0.80, 0.90, 1.0 }, ready = { 0.35, 0.95, 0.90, 0.9 },
readyDim = { 0.35, 0.95, 0.90, 0.0 },
textHi = { 0.90, 0.97, 0.99 }, textMid = { 0.45, 0.60, 0.66 },
textAccent = { 0.60, 0.92, 0.96 }, checkOff = { 0.04, 0.10, 0.12, 0.95 },
checkOn = { 0.25, 0.80, 0.90, 1.0 }, iconDim = { 0.22, 0.30, 0.34, 1.0 },
titleBar = { 0.02, 0.05, 0.07, 0.98 }, titleText = { 0.40, 0.92, 0.96 },
brand = { 0.40, 0.88, 0.92, 0.9 }, inset = { 0.02, 0.06, 0.08, 1.0 },
insetBd = { 0.10, 0.26, 0.30, 0.8 }, tabOn = { 0.04, 0.16, 0.19, 1.0 },
tabOff = { 0.01, 0.03, 0.04, 0.95 }, btn = { 0.03, 0.09, 0.11, 0.98 },
btnHover = { 0.05, 0.16, 0.19, 0.98 }, btnDown = { 0.08, 0.22, 0.26, 1.0 },
btnBd = { 0.10, 0.26, 0.30, 0.8 }, btnBdHover = { 0.25, 0.80, 0.90, 0.9 },
track = { 0.04, 0.12, 0.15, 0.95 }, thumb = { 0.20, 0.65, 0.75, 1.0 },
thumbHover = { 0.40, 0.90, 0.96, 1.0 }, checkHover = { 0.08, 0.22, 0.26, 1.0 },
popBg = { 0.02, 0.05, 0.07, 1.0 }, tipBg = { 0.01, 0.03, 0.04, 0.97 },
tipBd = { 0.15, 0.45, 0.50, 0.9 }, row = { 0.02, 0.05, 0.07, 0.6 },
highlight = { 0.10, 0.35, 0.42, 0.35 }, accentDim = { 0.15, 0.40, 0.45, 0.9 },
--[2026-11-03 双点缀: 暗夜皮肤用更冷的薄荷青做成功色 + 暖金做重点色, 与青色主调拉开而不冲突]
success = { 0.520, 0.950, 0.820, 1.0 }, successDim = { 0.520, 0.950, 0.820, 0.0 },
warm = { 1.000, 0.800, 0.450, 1.0 }, warmDim = { 1.000, 0.800, 0.450, 0.0 },
--[2026-11-03 暗夜皮肤边框: 内衬线用深青、角标用亮青、铆钉用暖金, 与青色主调同温但更克制]
trimLine = { 0.070, 0.200, 0.240, 0.60 },
trimCorner = { 0.250, 0.800, 0.900, 0.65 },
trimStud = { 1.000, 0.800, 0.450, 0.55 },
frameTint = { 0.220, 0.660, 0.790, 0.86 },
iconTint = { 0.72, 0.94, 1.0 },
},
gold = {
surface = { 0.14, 0.10, 0.05, 0.90 }, surfaceHi = { 0.19, 0.13, 0.06, 0.97 },
border = { 0.48, 0.34, 0.13, 0.90 }, line = { 0.52, 0.38, 0.16, 0.55 },
accent = { 0.95, 0.76, 0.36, 1.0 }, ready = { 1.00, 0.86, 0.45, 0.9 },
readyDim = { 1.00, 0.86, 0.45, 0.0 },
textHi = { 1.00, 0.97, 0.90 }, textMid = { 0.80, 0.70, 0.55 },
textAccent = { 0.98, 0.86, 0.60 }, checkOff = { 0.40, 0.29, 0.11, 0.90 },
checkOn = { 0.95, 0.76, 0.36, 1.0 }, iconDim = { 0.55, 0.42, 0.22, 1.0 },
titleBar = { 0.24, 0.17, 0.07, 0.98 }, titleText = { 1.00, 0.88, 0.50 },
brand = { 0.98, 0.82, 0.45, 0.9 }, inset = { 0.16, 0.11, 0.05, 1.0 },
insetBd = { 0.55, 0.40, 0.16, 0.8 }, tabOn = { 0.32, 0.22, 0.09, 1.0 },
tabOff = { 0.14, 0.10, 0.04, 0.95 }, btn = { 0.24, 0.17, 0.08, 0.98 },
btnHover = { 0.33, 0.24, 0.11, 0.98 }, btnDown = { 0.40, 0.29, 0.13, 1.0 },
btnBd = { 0.50, 0.37, 0.15, 0.8 }, btnBdHover = { 0.95, 0.76, 0.36, 0.9 },
track = { 0.28, 0.20, 0.09, 0.95 }, thumb = { 0.85, 0.66, 0.30, 1.0 },
thumbHover = { 1.00, 0.88, 0.50, 1.0 }, checkHover = { 0.42, 0.31, 0.13, 1.0 },
popBg = { 0.16, 0.11, 0.05, 1.0 }, tipBg = { 0.10, 0.07, 0.03, 0.97 },
tipBd = { 0.55, 0.42, 0.18, 0.9 }, row = { 0.18, 0.13, 0.06, 0.6 },
highlight = { 0.55, 0.42, 0.18, 0.35 }, accentDim = { 0.60, 0.46, 0.20, 0.9 },
--[2026-11-03 双点缀: 金辉皮肤用青柠绿做成功色 + 橙金做重点色, 在暖金主调里补一点冷色平衡]
success = { 0.720, 0.920, 0.560, 1.0 }, successDim = { 0.720, 0.920, 0.560, 0.0 },
warm = { 1.000, 0.780, 0.380, 1.0 }, warmDim = { 1.000, 0.780, 0.380, 0.0 },
--[2026-11-03 金辉皮肤边框: 内衬线压深铜色、角标用亮金、铆钉转橙, 暖金体系里再分三档明度]
trimLine = { 0.480, 0.340, 0.130, 0.55 },
trimCorner = { 0.950, 0.760, 0.360, 0.70 },
trimStud = { 1.000, 0.650, 0.250, 0.55 },
frameTint = { 0.780, 0.620, 0.320, 0.90 },
iconTint = { 1.0, 0.88, 0.60 },
},
}
UI.skinWidgets = UI.skinWidgets or {}
local function copyColor(src, dst)
dst[1] = src[1] dst[2] = src[2] dst[3] = src[3] if src[4] then dst[4] = src[4] end
end
--[2026-10-30 换肤: 新增登记助手——创建点登记后, 切换皮肤时applySkin会无序遍历全部登记项重绘]
function UI.skinAdd(fn)
if type(fn) ~= "function" then return end
UI.skinWidgets[#UI.skinWidgets+1] = { apply = fn }
if UI.applySkin then fn() end
return fn
end
function UI.applySkin(name)
name = name or db.skin or "default"
local sk = (name ~= "custom") and UI.skins[name] or nil
--[2026-10-30 换肤修复: 先回填默认皮肤再叠目标皮肤——原实现只覆盖本皮肤定义的键,
-- 切换后会残留上一套皮肤的颜色(尤其自定义皮肤缺键时)]
for k, v in pairs(UI.skins.default) do
if C[k] and type(v) == "table" and #v >= 3 then copyColor(v, C[k]) end
end
if name == "custom" and db.skinCustom then
for k, v in pairs(db.skinCustom) do
if C[k] and type(v) == "table" and #v >= 3 then copyColor(v, C[k]) end
end
--[2026-11-03 边框细节皮肤适配: 自定义皮肤若没单独给trim色, 就按它自己的外框/主色/重点色派生,
-- 否则自定义配色下会残留默认冷蓝的内衬线与角标]
if not db.skinCustom.trimLine then copyColor(C.border, C.trimLine); C.trimLine[4] = 0.55 end
if not db.skinCustom.trimCorner then copyColor(C.accent, C.trimCorner); C.trimCorner[4] = 0.62 end
if not db.skinCustom.trimStud then copyColor(C.warm, C.trimStud); C.trimStud[4] = 0.50 end
if not db.skinCustom.frameTint then copyColor(C.accent, C.frameTint); C.frameTint[4] = 0.85 end
elseif sk then
for k, v in pairs(sk) do
if C[k] and type(v) == "table" and #v >= 3 then copyColor(v, C[k]) end
end
end
for _, w in ipairs(UI.skinWidgets) do
if w.apply then pcall(w.apply) end
end
end
local WHITE = "Interface\\Buttons\\WHITE8X8"
local TEX = "Interface\\AddOns\\HuaGuDuo\\"
--[2026-11-03 材质重制: 全部为灰阶/低饱和 TGA, 由顶点色随皮肤染色; 九宫格贴图避免拉伸变形]
local TEX_WINFRAME = TEX .. "HGD_WinFrame"
local TEX_STONE = TEX .. "HGD_Stone"
local TEX_BTN = TEX .. "HGD_Btn"
local TEX_TAB = TEX .. "HGD_Tab"
local TEX_SOCKET = TEX .. "HGD_Socket"
local TEX_SEAL = TEX .. "HGD_Seal"
local TEX_CHECK = TEX .. "HGD_Check"
local TEX_THUMB = TEX .. "HGD_Thumb"
local TEX_HEADER = TEX .. "HGD_Header"
--[2026-11-03 主HUD专用蚀刻边框: 128×128 九宫格, 32px角区内收成10px薄倒角带+小折角铆钉;
--不能直接用 HGD_WinFrame(24px角饰会压住44px图标并与银底座环打架)]
local TEX_HUDFRAME = TEX .. "HGD_HudFrame"

local function cv(t, a) return t[1], t[2], t[3], a or t[4] end

--[2026-10-30 新增功能窗口统一关闭钮: HGD_CDTimeline/HGD_APLEditor 原用 UIPanelCloseButton 模板,
-- 本客户端该模板点击不生效(部分窗口等于没有关闭入口). 现统一自绘 × 钮并显式调用 onClick/Hide,
-- 不依赖模板脚本; 与主设置面板关闭钮同一样式, 且随皮肤重绘]
function UI.makeCloseButton(parent, onClick)
local b = CreateFrame("Button", nil, parent)
b:SetSize(24, 24)
b:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -4, -4)
b:SetFrameLevel(parent:GetFrameLevel() + 10)
local bg = b:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints(b); bg:SetTexture(WHITE)
bg:SetVertexColor(cv(C.inset))
local x1 = b:CreateTexture(nil, "ARTWORK")
x1:SetPoint("CENTER", b, "CENTER", 0, 0); x1:SetSize(14, 2); x1:SetTexture(WHITE)
x1:SetVertexColor(cv(C.textMid)); x1:SetRotation(math.pi / 4)
local x2 = b:CreateTexture(nil, "ARTWORK")
x2:SetPoint("CENTER", b, "CENTER", 0, 0); x2:SetSize(14, 2); x2:SetTexture(WHITE)
x2:SetVertexColor(cv(C.textMid)); x2:SetRotation(-math.pi / 4)
b:SetScript("OnClick", onClick or function() parent:Hide() end)
b:SetScript("OnEnter", function()
bg:SetVertexColor(cv(C.btnHover)); x1:SetVertexColor(cv(C.textHi)); x2:SetVertexColor(cv(C.textHi))
end)
b:SetScript("OnLeave", function()
bg:SetVertexColor(cv(C.inset)); x1:SetVertexColor(cv(C.textMid)); x2:SetVertexColor(cv(C.textMid))
end)
b:SetScript("OnMouseDown", function() bg:SetVertexColor(cv(C.btnDown)) end)
UI.skinAdd(function()
bg:SetVertexColor(cv(C.inset))
x1:SetVertexColor(cv(C.textMid)); x2:SetVertexColor(cv(C.textMid))
end)
return b
end

--[2026-11-03 细节(边框/转角): 在面板外侧1px描边的基础上, 再补一圈内衬细框 + 四角L形角标
--+ 一枚小铆钉, 形成"外框—内衬—角铸件"三层边缘; 全部画在BORDER层, 随皮肤整体重绘]
function UI.makeFrameTrim(parent, inset, arm, skip)
inset = inset or 5
arm = arm or 14
local frameLines, cornerLines, studs = {}, {}, {}
local function mk(w, h)
local t = parent:CreateTexture(nil, "BORDER")
t:SetTexture(WHITE)
if w then t:SetWidth(w) end
if h then t:SetHeight(h) end
return t
end
--内衬细框: 与外框同向、内缩inset像素, 四条1px线围成第二道边
local tTop = mk(nil, 1)
tTop:SetPoint("TOPLEFT", parent, "TOPLEFT", inset, -inset)
tTop:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -inset, -inset)
local tBot = mk(nil, 1)
tBot:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", inset, inset)
tBot:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -inset, inset)
local tLeft = mk(1, nil)
tLeft:SetPoint("TOPLEFT", parent, "TOPLEFT", inset, -inset)
tLeft:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", inset, inset)
local tRight = mk(1, nil)
tRight:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -inset, -inset)
tRight:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -inset, inset)
frameLines[1], frameLines[2], frameLines[3], frameLines[4] = tTop, tBot, tLeft, tRight
--四角L形角标: 比内衬框再内缩1px, 与内衬线并行成双线转角
local corners = {
{ "TOPLEFT", 1, -1 },
{ "TOPRIGHT", -1, -1 },
{ "BOTTOMLEFT", 1, 1 },
{ "BOTTOMRIGHT", -1, 1 },
}
local i2 = inset + 1
for _, c in ipairs(corners) do
if not (skip and skip[c[1]]) then
local h = mk(arm, 1)
h:SetPoint(c[1], parent, c[1], c[2] * i2, c[3] * i2)
local v = mk(1, arm)
v:SetPoint(c[1], parent, c[1], c[2] * i2, c[3] * i2)
cornerLines[#cornerLines + 1] = h
cornerLines[#cornerLines + 1] = v
end
end
--四角铆钉: 3x3小方点压在转角内侧, 给纯金属底板一点"装配件"细节
for _, c in ipairs(corners) do
if not (skip and skip[c[1]]) then
local s = mk(3, 3)
s:SetPoint(c[1], parent, c[1], c[2] * (i2 - 1), c[3] * (i2 - 1))
studs[#studs + 1] = s
end
end
UI.skinAdd(function()
--[2026-11-03 皮肤适配: 边框细节走独立trim色族; 三套内置皮肤各自成组, 自定义皮肤见applySkin派生]
local line = C.trimLine or C.border
local corner = C.trimCorner or C.accent
local stud = C.trimStud or C.warm
for _, t in ipairs(frameLines) do t:SetVertexColor(cv(line)) end
for _, t in ipairs(cornerLines) do t:SetVertexColor(cv(corner)) end
for _, t in ipairs(studs) do t:SetVertexColor(cv(stud)) end
end)
end

--[2026-11-03 材质重制: 九宫格窗框——256x256贴图切成四角(24px)+四边(可拉伸)+透明中心,
-- 四角装饰不再随窗口尺寸拉伸变形; 返回全部texture供皮肤染色]
local function makeNineSlice(parent, texture, corner, layer)
corner = corner or 24
local u = 0.25
local list = {}
local function mk(u1, u2, v1, v2, point, x, y, w, h)
local t = parent:CreateTexture(nil, layer or "BORDER")
t:SetTexture(texture)
t:SetTexCoord(u1, u2, v1, v2)
t:SetPoint(point, parent, point, x or 0, y or 0)
if w then t:SetWidth(w) end
if h then t:SetHeight(h) end
list[#list + 1] = t
return t
end
mk(0, u, 0, u, "TOPLEFT", 0, 0, corner, corner)
mk(1 - u, 1, 0, u, "TOPRIGHT", 0, 0, corner, corner)
mk(0, u, 1 - u, 1, "BOTTOMLEFT", 0, 0, corner, corner)
mk(1 - u, 1, 1 - u, 1, "BOTTOMRIGHT", 0, 0, corner, corner)
local top = mk(u, 1 - u, 0, u, "TOPLEFT", corner, 0, nil, corner)
top:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -corner, 0)
local bot = mk(u, 1 - u, 1 - u, 1, "BOTTOMLEFT", corner, 0, nil, corner)
bot:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -corner, 0)
local left = mk(0, u, u, 1 - u, "TOPLEFT", 0, -corner, corner, nil)
left:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, corner)
local right = mk(1 - u, 1, u, 1 - u, "TOPRIGHT", 0, -corner, corner, nil)
right:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, corner)
return list
end

local UI_TEXT_PT = 11
local function setSmall(fs, pt)
local font, _, flags = fs:GetFont()
fs:SetFont(font, pt or UI_TEXT_PT, flags)
return fs
end

local panel = CreateFrame("Frame", "HuaGuDuoPanel", UIParent)
panel:SetSize(58 * db.scale, 58 * db.scale)
panel:SetPoint("CENTER", UIParent, "CENTER", db.x, db.y)
panel:EnableMouse(true)
panel:SetMovable(true)
--[2026-11-15 TBC保留: 自动找背辅助指示器(时光服4.5已下线该模块, TBC版作为近战走位辅助保留)]
-- 上半圆=BOSS背面半球(绿), 下半圆=正面半球(红), 黄点=玩家相对背面的角度
local behindFrame = CreateFrame("Frame", nil, panel)
behindFrame:SetSize(84, 100)
behindFrame:SetPoint("BOTTOM", panel, "TOP", 0, 4)
behindFrame:Hide()

local BF_CY = 13
local BF_R = 30

local bgTop = behindFrame:CreateTexture(nil, "BACKGROUND")
bgTop:SetSize(74, 74)
bgTop:SetPoint("CENTER", behindFrame, "CENTER", 0, BF_CY)
bgTop:SetTexture("Interface\\Minimap\\Minimap-Background")
bgTop:SetTexCoord(0, 1, 0, 0.5)
bgTop:SetVertexColor(0.35, 0.75, 0.35)
bgTop:SetAlpha(0.22)

local bgBottom = behindFrame:CreateTexture(nil, "BACKGROUND")
bgBottom:SetSize(74, 74)
bgBottom:SetPoint("CENTER", behindFrame, "CENTER", 0, BF_CY)
bgBottom:SetTexture("Interface\\Minimap\\Minimap-Background")
bgBottom:SetTexCoord(0, 1, 0.5, 1)
bgBottom:SetVertexColor(0.8, 0.35, 0.35)
bgBottom:SetAlpha(0.22)

local crossH = behindFrame:CreateTexture(nil, "BORDER")
crossH:SetSize(74, 1)
crossH:SetPoint("CENTER", behindFrame, "CENTER", 0, BF_CY)
crossH:SetTexture("Interface\\Buttons\\WHITE8X8")
crossH:SetVertexColor(0.6, 0.6, 0.6)
crossH:SetAlpha(0.25)

local crossV = behindFrame:CreateTexture(nil, "BORDER")
crossV:SetSize(1, 74)
crossV:SetPoint("CENTER", behindFrame, "CENTER", 0, BF_CY)
crossV:SetTexture("Interface\\Buttons\\WHITE8X8")
crossV:SetVertexColor(0.6, 0.6, 0.6)
crossV:SetAlpha(0.25)

local playerDot = behindFrame:CreateTexture(nil, "OVERLAY")
playerDot:SetSize(8, 8)
playerDot:SetPoint("CENTER", behindFrame, "CENTER", 0, BF_CY + BF_R)
playerDot:SetTexture("Interface\\Buttons\\UI-Quickslot2")
playerDot:SetVertexColor(1, 0.9, 0.25)
playerDot:SetAlpha(0.95)

local behindLabel = behindFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
behindLabel:SetPoint("BOTTOM", behindFrame, "BOTTOM", 0, 2)
behindLabel:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
behindLabel:SetTextColor(1, 0.85, 0.35)
behindLabel:SetText("")

function updateBehindDisplay()
    if not HuaGuDuoDB or not HuaGuDuoDB.behindFinderEnabled then
        behindFrame:Hide()
        return
    end
    if not HuaGuDuo.BehindFinder then behindFrame:Hide(); return end
    local BF = HuaGuDuo.BehindFinder
    local dir = BF.direction
    if dir == "unavailable" then
        if BF._showHint and BF._failReason then
            bgTop:Hide(); bgBottom:Hide()
            crossH:Hide(); crossV:Hide(); playerDot:Hide()
            behindLabel:SetText(BF._failReason)
            behindLabel:SetTextColor(0.95, 0.7, 0.3)
            behindFrame:Show()
        else
            behindFrame:Hide()
        end
        return
    end
    bgTop:Show(); bgBottom:Show()
    crossH:Show(); crossV:Show(); playerDot:Show()

    local rad = BF.angleDiff * math.pi / 180 * (BF._sideSign or 1)
    local dotX = math.sin(rad) * BF_R
    local dotY = math.cos(rad) * BF_R
    playerDot:ClearAllPoints()
    playerDot:SetPoint("CENTER", behindFrame, "CENTER", dotX, dotY + BF_CY)

    if dir == "behind" then
        bgTop:SetAlpha(0.35)
        bgBottom:SetAlpha(0.14)
        behindLabel:SetText("✓ 已在背面")
        behindLabel:SetTextColor(0.5, 0.95, 0.5)
    else
        bgTop:SetAlpha(0.22)
        bgBottom:SetAlpha(0.28)
        if dir == "left" then
            behindLabel:SetText("← 向左绕")
        elseif dir == "right" then
            behindLabel:SetText("→ 向右绕")
        else
            behindLabel:SetText("↓ 需大绕圈")
        end
        behindLabel:SetTextColor(1, 0.85, 0.35)
    end
    behindFrame:Show()
end


local function resizeCastBtn()
local cb = _G.HuaGuDuoCastButton
if cb then
cb:SetPoint("CENTER", panel, "CENTER", 0, 0)
cb:SetSize(panel:GetWidth() * 0.6, panel:GetHeight() * 0.6)
end
end

--[2026-11-01 移除图标底色贴图: 主面板不再绘制任何底色(皮肤surface), 只保留图标本体与外围跑马灯]

--[2026-11-01 图标外露边距改为按面板尺寸等比(12%, 最小6px): 原固定7px, 面板放大后跑马灯只剩
--一条发丝宽的细环, 远看只有光点经过的那一角亮, 其它边角几乎看不见. 边距与灯线同步放大]
--[2026-11-03 前移到边框之前: 蚀刻边框的边宽要跟着图标边距走(恰好吃满图标外的空当)]
local function iconPad(w)
return math.max(6, math.floor((w or 58) * 0.12 + 0.5))
end

--[2026-11-03 主面板同套蚀刻边框: 与设置窗同族的一圈机加工倒角带, 边宽直接对齐图标边距——
--内缘正好压在银底座外圈上, 图标与边框之间不再留一条空荡荡的暗带; 贴图角区32px内实际带宽9px,
--故角区尺寸按 (图标边距-3)*32/9 反算; 画在BACKGROUND层且先于图标底座建立, 保证银环/图标/跑马灯
--全部压在边框之上; 面板缩放时按宽度等比重排(见layoutHudFrame), 避免放大后边框细成一根发丝]
local hudFrame = makeNineSlice(panel, TEX_HUDFRAME, 10, "BACKGROUND")
UI.skinAdd(function()
local r, g, b, a = cv(C.frameTint)
for _, t in ipairs(hudFrame) do t:SetVertexColor(r, g, b, a) end
end)
local function layoutHudFrame(w)
-- 32/12: 贴图128px角区(32px)内倒角带+内凹槽实际占12px, 反算成显示尺寸
local c = math.max(9, math.floor((iconPad(w) - 3) * 32 / 12 + 0.5))
for i = 1, 4 do
hudFrame[i]:SetWidth(c)
hudFrame[i]:SetHeight(c)
end
-- 上/下边: 两端各让出 c, 厚度固定 c
local top, bot = hudFrame[5], hudFrame[6]
top:ClearAllPoints()
top:SetPoint("TOPLEFT", panel, "TOPLEFT", c, 0)
top:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -c, 0)
top:SetHeight(c)
bot:ClearAllPoints()
bot:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", c, 0)
bot:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -c, 0)
bot:SetHeight(c)
-- 左/右边: 两端各让出 c, 宽度固定 c
local left, right = hudFrame[7], hudFrame[8]
left:ClearAllPoints()
left:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -c)
left:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, c)
left:SetWidth(c)
right:ClearAllPoints()
right:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, -c)
right:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, c)
right:SetWidth(c)
end
layoutHudFrame(panel:GetWidth())

--[2026-11-04 HUD资源显示: 去掉跑马灯与外圈刻痕环, 改为图标四边四向资源条——
-- 上: 符文(死亡骑士)/连击星(盗贼/德鲁伊); 左: 自身血量; 右: 蓝/能量/怒气; 下: 施法进度条]
local BAR_TEX = "Interface\\Buttons\\WHITE8X8"
local POWER_COLORS = { [0]={0.20,0.45,1.0}, [1]={1.0,0.30,0.25}, [3]={1.0,0.85,0.30}, [6]={0.32,0.75,0.90} }
local function powerColor(pt)
  return POWER_COLORS[pt] or { C.accent[1], C.accent[2], C.accent[3] }
end
-- 资源条直接建在 panel 上, OVERLAY 最高子层, 确保在最顶层可见
-- 前向声明 icon: layoutResBars 定义在 local icon 赋值之前, 不加前向声明会让函数内的 icon 解析成全局 nil
local icon
-- makeBar 返回 边框(极细金属描边) / 轨道(深色凹槽底) / 填充(主色) / 高光(1px亮色, 营造圆柱吸管立体感)
local function makeBar()
  local border = panel:CreateTexture(nil, "OVERLAY")
  border:SetDrawLayer("OVERLAY", 7)
  border:SetTexture(BAR_TEX)
  border:SetVertexColor(C.frameTint[1], C.frameTint[2], C.frameTint[3], 0.85)
  local track = panel:CreateTexture(nil, "OVERLAY")
  track:SetDrawLayer("OVERLAY", 7)
  track:SetTexture(BAR_TEX)
  track:SetVertexColor(0.10, 0.12, 0.16, 0.92)
  local fill = panel:CreateTexture(nil, "OVERLAY")
  fill:SetDrawLayer("OVERLAY", 7)
  fill:SetTexture(BAR_TEX)
  local hl = panel:CreateTexture(nil, "OVERLAY")
  hl:SetDrawLayer("OVERLAY", 7)
  hl:SetTexture(BAR_TEX)
  hl:SetVertexColor(1, 1, 1, 0.40)
  return border, track, fill, hl
end
local hpBorder, hpTrack, hpFill, hpHigh = makeBar()
local pwBorder, pwTrack, pwFill, pwHigh = makeBar()
local castBorder, castTrack, castFill, castHigh = makeBar()
-- 上边框(符文/连击轨道)也加描边
local topBorder = panel:CreateTexture(nil, "OVERLAY")
topBorder:SetDrawLayer("OVERLAY", 7)
topBorder:SetTexture(BAR_TEX)
topBorder:SetVertexColor(C.frameTint[1], C.frameTint[2], C.frameTint[3], 0.85)
topBorder:Hide()
local topTrack = panel:CreateTexture(nil, "OVERLAY")
topTrack:SetDrawLayer("OVERLAY", 7)
topTrack:SetTexture(BAR_TEX)
topTrack:SetVertexColor(0.10, 0.12, 0.16, 0.92)
topTrack:Hide()
-- 符文(6, 分血/冰/邪三色灯)与连击星(5, 金色五角星)
local runePips, comboPips = {}, {}
-- 符文三种颜色: 1-2血(红), 3-4冰(蓝), 5-6邪(绿)
local RUNE_COLORS = { [1]={0.85,0.25,0.20}, [2]={0.85,0.25,0.20}, [3]={0.30,0.55,0.95}, [4]={0.30,0.55,0.95}, [5]={0.30,0.85,0.40}, [6]={0.30,0.85,0.40} }
for i = 1, 6 do
  local fs = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetText("●")
  fs:SetShadowColor(0,0,0,0.9); fs:SetShadowOffset(1,-1)
  runePips[i] = fs
end
for i = 1, 5 do
  local fs = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetText("★")
  fs:SetShadowColor(0,0,0,0.9); fs:SetShadowOffset(1,-1)
  comboPips[i] = fs
end
local castText = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
castText:SetTextColor(cv(C.textHi))
castText:SetShadowColor(0,0,0,0.9); castText:SetShadowOffset(1,-1)
castFill:Hide(); castText:Hide()

local _, playerClass = UnitClass("player")
local isDK = (playerClass == "DEATHKNIGHT")
local isComboClass = (playerClass == "ROGUE" or playerClass == "DRUID")

local function layoutResBars()
  local w = panel:GetWidth() or 58
  if w <= 0 then w = 58 end
  local p = iconPad(w)
  -- 吸管粗细: 边框空白带(p)的 40%, 细而不弱
  local thick = math.max(3, math.floor(p * 0.4 + 0.5))
  local c = math.max(9, math.floor((iconPad(w) - 3) * 32 / 12 + 0.5))
  -- 条的长度 = 图标边长 + 施法条厚度, 竖条向下延伸与施法条底部齐平, 形成L形闭环
  local iw = math.max(10, w - 2 * p)
  local barLen = iw + thick
  local fThick = math.max(2, thick - 2)        -- 填充比轨道窄2px, 两侧露暗边
  local hlW = math.max(1, math.floor(fThick * 0.4 + 0.5))  -- 高光宽度
  -- 左: 血量(竖, 自下而上) — 底端与施法条底部齐平, 右侧贴图标左边
  hpBorder:ClearAllPoints(); hpBorder:SetPoint("TOPLEFT", hpTrack, "TOPLEFT", -1, 1); hpBorder:SetPoint("BOTTOMRIGHT", hpTrack, "BOTTOMRIGHT", 1, -1); hpBorder:Show()
  hpTrack:ClearAllPoints(); hpTrack:SetPoint("BOTTOM", castTrack, "BOTTOM", 0, 0); hpTrack:SetPoint("RIGHT", icon, "LEFT", -1, 0); hpTrack:SetSize(thick, barLen); hpTrack:Show()
  hpFill:ClearAllPoints(); hpFill:SetPoint("CENTER", hpTrack, "CENTER", 0, 0); hpFill:SetSize(fThick, barLen); hpFill:Show()
  hpHigh:ClearAllPoints(); hpHigh:SetPoint("BOTTOMLEFT", hpFill, "BOTTOMLEFT", 1, 0); hpHigh:SetSize(hlW, barLen); hpHigh:Show()
  -- 右: 能量(竖, 自下而上) — 底端与施法条底部齐平, 左侧贴图标右边
  pwBorder:ClearAllPoints(); pwBorder:SetPoint("TOPLEFT", pwTrack, "TOPLEFT", -1, 1); pwBorder:SetPoint("BOTTOMRIGHT", pwTrack, "BOTTOMRIGHT", 1, -1); pwBorder:Show()
  pwTrack:ClearAllPoints(); pwTrack:SetPoint("BOTTOM", castTrack, "BOTTOM", 0, 0); pwTrack:SetPoint("LEFT", icon, "RIGHT", 1, 0); pwTrack:SetSize(thick, barLen); pwTrack:Show()
  pwFill:ClearAllPoints(); pwFill:SetPoint("CENTER", pwTrack, "CENTER", 0, 0); pwFill:SetSize(fThick, barLen); pwFill:Show()
  pwHigh:ClearAllPoints(); pwHigh:SetPoint("BOTTOMLEFT", pwFill, "BOTTOMLEFT", 1, 0); pwHigh:SetSize(hlW, barLen); pwHigh:Show()
  -- 下: 施法条(横, 自左而右) — 顶部贴图标底部(p), 左右端对齐竖条内侧, 矩形包围图标
  local castW = iw + 2
  local castBottom = p - thick
  castBorder:ClearAllPoints(); castBorder:SetPoint("TOPLEFT", castTrack, "TOPLEFT", -1, 1); castBorder:SetPoint("BOTTOMRIGHT", castTrack, "BOTTOMRIGHT", 1, -1); castBorder:Show()
  castTrack:ClearAllPoints(); castTrack:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", p - 1, castBottom); castTrack:SetSize(castW, thick)
  castFill:ClearAllPoints(); castFill:SetPoint("CENTER", castTrack, "CENTER", 0, 0); castFill:SetSize(castW, fThick)
  castHigh:ClearAllPoints(); castHigh:SetPoint("TOPLEFT", castFill, "TOPLEFT", 0, -1); castHigh:SetSize(castW, hlW)
  castText:ClearAllPoints(); castText:SetPoint("CENTER", castTrack, "CENTER", 0, 0)
  -- 上: 符文/连击轨道(横) — 左起icon左边, 右至模式钮左侧, 填满上边框带
  local modeSz = math.max(10, math.floor(c * 0.42))
  local topW = math.max(thick * 2, w - p - modeSz - 4)
  topBorder:ClearAllPoints(); topBorder:SetPoint("TOPLEFT", topTrack, "TOPLEFT", -1, 1); topBorder:SetPoint("BOTTOMRIGHT", topTrack, "BOTTOMRIGHT", 1, -1)
  topTrack:ClearAllPoints(); topTrack:SetPoint("BOTTOMLEFT", icon, "TOPLEFT", 0, 1); topTrack:SetSize(topW, thick)
  -- pip(星/灯) 尺寸与排布
  local function layoutPips(arr, count, colorFn)
    local avail = topW - 2
    local gap = avail / count
    local fs = math.max(6, math.floor(gap * 0.7 + 0.5))
    for i = 1, count do
      local t = arr[i]
      local font, _, flags = t:GetFont()
      t:SetFont(font, fs, flags)
      t:ClearAllPoints()
      t:SetPoint("CENTER", topTrack, "LEFT", gap * (i - 0.5), 0)
      local col = colorFn(i)
      t:SetTextColor(col[1], col[2], col[3], 0.3)
    end
  end
  if isDK then
    layoutPips(runePips, 6, function(i) return RUNE_COLORS[i] end)
    for i = 1, 5 do comboPips[i]:Hide() end
    for i = 1, 6 do runePips[i]:Show() end
    topTrack:Show(); topBorder:Show()
  elseif isComboClass then
    layoutPips(comboPips, 5, function() return {0.95, 0.72, 0.30} end)
    for i = 1, 6 do runePips[i]:Hide() end
    for i = 1, 5 do comboPips[i]:Show() end
    topTrack:Show(); topBorder:Show()
  else
    for i = 1, 6 do runePips[i]:Hide() end
    for i = 1, 5 do comboPips[i]:Hide() end
    topTrack:Hide(); topBorder:Hide()
  end
end

local function updateResBars()
  if not panel:IsShown() then return end
  local h, hm = UnitHealth("player"), UnitHealthMax("player")
  local hp = (hm and hm > 0) and (h / hm) or 0
  local hpTrkH = hpTrack:GetHeight() or 0
  local hpFillH = hpTrkH * hp
  hpFill:SetHeight(hpFillH)
  hpFill:SetVertexColor(hp > 0.3 and 0.25 or 0.9, hp > 0.3 and 0.85 or 0.25, 0.30, 1)
  hpHigh:SetHeight(hpFillH)
  hpHigh:SetShown(hpFillH > 0)
  local pt = UnitPowerType("player")
  local pp, pm = UnitPower("player", pt), UnitPowerMax("player", pt)
  local pct = (pm and pm > 0) and (pp / pm) or 0
  local pwCol = powerColor(pt)
  pwFill:SetVertexColor(pwCol[1], pwCol[2], pwCol[3], 1)
  local trackH = (pwTrack:GetHeight() or 0)
  local pwFillH = trackH * pct
  pwFill:SetHeight(pwFillH)
  pwHigh:SetHeight(pwFillH)
  pwHigh:SetShown(pwFillH > 0)
  -- 符文(三色灯: 血/冰/邪)
  if isDK then
    for i = 1, 6 do
      local start, dur, ready = GetRuneCooldown(i)
      local t = runePips[i]
      local col = RUNE_COLORS[i]
      if ready then
        t:SetTextColor(col[1], col[2], col[3], 1)
      else
        local prog = (start and dur and dur > 0) and math.min(1, (GetTime() - start) / dur) or 0
        t:SetTextColor(col[1] * 0.4, col[2] * 0.4, col[3] * 0.4, 0.35 + 0.55 * prog)
      end
    end
  elseif isComboClass then
    local cp = UnitExists("target") and GetComboPoints("player", "target") or 0
    for i = 1, 5 do
      comboPips[i]:SetTextColor(0.95, 0.72, 0.30, (i <= cp) and 1 or 0.22)
    end
  end
  -- 施法条
  local name, _, _, startTime, endTime = UnitCastingInfo("player")
  if not name then name, _, _, startTime, endTime = UnitChannelInfo("player") end
  if name and startTime and endTime then
    castTrack:Show()
    local now = GetTime() * 1000
    local total = endTime - startTime
    local prog = (total > 0) and math.min(1, (now - startTime) / total) or 0
    local castW = (castTrack:GetWidth() or 0) * prog
    castFill:Show()
    castFill:SetWidth(castW)
    castHigh:Show()
    castHigh:SetWidth(castW)
    castText:Show()
    castText:SetText(string.format("%.1f", (endTime - now) / 1000))
  else
    castFill:Hide(); castHigh:Hide(); castText:Hide()
  end
end
local resTicker = CreateFrame("Frame")
local resAcc = 0
resTicker:SetScript("OnUpdate", function(self, dt)
  resAcc = resAcc + dt
  if resAcc < 0.08 then return end
  resAcc = 0
  if panel:IsShown() then updateResBars() end
end)
resTicker:Show()
--[2026-11-13 性能: 面板隐藏时停掉资源条ticker, 不再空转OnUpdate; 显示时恢复]
panel:HookScript("OnShow", function() resTicker:Show() end)
panel:HookScript("OnHide", function() resTicker:Hide() end)
-- 初始着色, 避免第一拍(≤0.08s)内填充条全白
hpFill:SetVertexColor(0.25, 0.85, 0.30, 1)
pwFill:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)


--[2026-11-01 高清图标包支持: 客户端自带图标只有64×64, 放大必然模糊; 若本地装了第三方高清图标包
--(把 Interface\Icons\xxx 同名的 128/256px 贴图放在插件目录), 这里把路径自动映射到高清版本。
-- 逐条路径探测一次并缓存; 探测用隐形贴图 + GetTexture 判空。先自检探测机制是否可靠
--(本客户端若对不存在的贴图也返回路径, 说明无法判空, 则整体关闭映射, 绝不把图标换成空贴图)]
local HD_PACKS = {
"Interface\\AddOns\\CleanIconsHD\\",
"Interface\\AddOns\\CleanIcons\\",
"Interface\\AddOns\\CleanIcons_WOTLK\\",
"Interface\\AddOns\\HDIcons\\",
"Interface\\AddOns\\Aptech_HDIcons\\",
"Interface\\AddOns\\CleanIconsMechagnomeEdition\\",
"Interface\\AddOns\\CleanIcons-MechagnomeEdition\\",
"Interface\\AddOns\\CleanIcons_MechagnomeEdition\\",
"Interface\\AddOns\\CleanIconsMechagnomeEditionWOTLKC\\",
"Interface\\AddOns\\CleanIcons-MechagnomeEdition-WOTLKC\\",
}
local hdProbe = CreateFrame("Frame"):CreateTexture(nil, "BACKGROUND")
local hdCache = {}
local hdChecked, hdReliable = false, false
local function probeFile(path)
hdProbe:SetTexture(path)
local got = hdProbe:GetTexture()
hdProbe:SetTexture(nil)
return got ~= nil
end
function HuaGuDuo.hdIcon(tex)
if type(tex) ~= "string" then return tex end
local cached = hdCache[tex]
if cached ~= nil then if cached == false then return tex end return cached end
if not hdChecked then
hdChecked = true
hdReliable = not probeFile("Interface\\Icons\\__HGD_MISSING_PROBE__")
end
hdCache[tex] = false
if not hdReliable then return tex end
local name = tex:match("^Interface\\Icons\\(.+)$")
if not name then return tex end
for _, prefix in ipairs(HD_PACKS) do
local cand = prefix .. "Icons\\" .. name
if probeFile(cand) then hdCache[tex] = cand return cand end
cand = prefix .. name
if probeFile(cand) then hdCache[tex] = cand return cand end
end
return tex
end
icon = panel:CreateTexture(nil, "ARTWORK")
local function layoutIcon()
local p = iconPad(panel:GetWidth() or 58)
icon:ClearAllPoints()
icon:SetPoint("TOPLEFT", panel, "TOPLEFT", p, -p)
icon:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -p, p)
end
layoutIcon()
icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")

--[2026-11-03 材质重制: 技能图标外圈加一枚银质镶嵌底座(只露环, 不压图标), 让日常图标有"装进卡槽"的立体感;
-- 底座比图标外扩3px, 跑马灯正好压在环上, 互不遮挡]
local iconSocket = panel:CreateTexture(nil, "BACKGROUND")
iconSocket:SetTexture(TEX_SOCKET)
iconSocket:SetPoint("TOPLEFT", icon, "TOPLEFT", -3, 3)
iconSocket:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 3, -3)
UI.skinAdd(function() iconSocket:SetVertexColor(cv(C.trimCorner, 0.55)) end)

--[2026-11-02 美化: 纯图标加深色金属描边(1.5px), 在炭黑背景上勾出清晰轮廓, 不再糊成一片]
local iconBd = panel:CreateTexture(nil, "BACKGROUND")
iconBd:SetTexture(WHITE)
iconBd:SetVertexColor(cv(C.border, 0.85))
iconBd:SetPoint("TOPLEFT", icon, "TOPLEFT", -1.5, 1.5)
iconBd:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 1.5, -1.5)
UI.skinAdd(function() iconBd:SetVertexColor(cv(C.border, 0.85)) end)

--[2026-11-02 猫头鹰浮雕整体移除(用户要求简洁): 技能图标恢复纯图标显示, 无浮雕/无品牌字,
-- 跑马灯后来也整体移除, 改为图标四边资源条(见 layoutResBars)]

--[2026-11-01 移除就绪呼吸灯: 原实现是一整块金色矩形贴在图标下方(BORDER层), 图标盖住中间,
-- 只在四周露出一圈7px宽的金边来回呼吸——观感像"贴在图标上的贴纸在明暗变化", 图标本身没有任何
-- 反馈, 且该贴图四边外扩2px 伸到面板外, 溢出后更不美观. 整体删除并一并移除"就绪发光"开关]

--[2026-11-04 跑马灯整体移除: 原灯泡环绕图标四边并由霓虹效果驱动; 现改为图标四边四向资源条
--(上: 符文/连击星, 左: 血量, 右: 能量, 下: 施法条), 见上方 layoutResBars / updateResBars]
local layoutModeBtn
local function relinkFrameTex()
-- 缩放后重排图标、蚀刻边框、四边资源条与模式切换钮
layoutIcon()
layoutHudFrame(panel:GetWidth())
layoutResBars()
if layoutModeBtn then layoutModeBtn() end
if UI.layoutTexts then UI.layoutTexts() end
end

local cooldown = CreateFrame("Cooldown", "HuaGuDuoCooldown", panel, "CooldownFrameTemplate")
cooldown:SetAllPoints(icon)
cooldown:SetFrameLevel(panel:GetFrameLevel() + 5)
cooldown:SetFrameStrata(panel:GetFrameStrata())
cooldown:SetHideCountdownNumbers(true)
--[2026-11-12 显示平滑: 显式开启转圈+外缘, 并给外缘上皮肤强调色; 数字一直隐藏, 不再设置无意义的
-- MinimumCountdownDuration(该参数只影响倒计时文字, 原值86400000属误用)]
if cooldown.SetDrawSwipe then cooldown:SetDrawSwipe(true) end
if cooldown.SetDrawEdge then cooldown:SetDrawEdge(true) end
if cooldown.SetEdgeColor then
cooldown:SetEdgeColor(cv(C.accent, 0.55))
UI.skinAdd(function() cooldown:SetEdgeColor(cv(C.accent, 0.55)) end)
end
cooldown:EnableMouse(false)

local label = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
setSmall(label)
--[2026-11-04 技能名刻入下边框体: 不再悬浮在面板下方, 而是居中落在下边框蚀刻带内;
-- 文字用蚀刻色(冷银蓝)+暗投影, 与边框金属质感统一]
label:SetTextColor(cv(C.accent))
label:SetShadowColor(0, 0, 0, 0.9)
label:SetShadowOffset(1, -1)
UI.skinWidgets[#UI.skinWidgets+1] = { apply = function() label:SetTextColor(cv(C.accent)) end }
label:SetText("")

--[2026-11-04 模式切换刻入上边框体: 按钮做成凹陷蚀刻槽——深色底+银亮内描边, 文字像刻在金属里;
-- 尺寸随蚀刻边框角厚c等比缩放, 垂直居中于上边框带, 贴右端]
local modeBtn = CreateFrame("Button", "HuaGuDuoModeBtn", panel)
layoutModeBtn = function()
  local w = panel:GetWidth() or 58
  local c = math.max(9, math.floor((iconPad(w) - 3) * 32 / 12 + 0.5))
  -- 缩小模式钮, 贴右上角, 不挡上边框资源条
  local sz = math.max(10, math.floor(c * 0.42))
  modeBtn:SetSize(sz, sz)
  modeBtn:ClearAllPoints()
  modeBtn:SetPoint("CENTER", panel, "TOPRIGHT", -sz / 2, -sz / 2)
  local font, _, flags = modeBtnLabel:GetFont()
  modeBtnLabel:SetFont(font, math.max(8, math.floor(sz * 0.6)), flags)
end
modeBtn:SetFrameLevel(panel:GetFrameLevel() + 3)
-- 凹陷底: 比边框深, 营造"挖进去"的凹槽感
local modeBtnBg = modeBtn:CreateTexture(nil, "BACKGROUND")
modeBtnBg:SetAllPoints()
modeBtnBg:SetTexture(WHITE)
modeBtnBg:SetVertexColor(0.08, 0.09, 0.12, 0.92)
-- 蚀刻描边: 四条1px银亮细线勾出凹槽口沿, 与边框同色系
local function mkEdge(point, relPoint, x, y, w, h)
  local t = modeBtn:CreateTexture(nil, "BORDER")
  t:SetTexture(WHITE)
  t:SetVertexColor(C.frameTint[1], C.frameTint[2], C.frameTint[3], 0.7)
  t:SetPoint(point, modeBtn, relPoint, x, y)
  if w then t:SetWidth(w) end
  if h then t:SetHeight(h) end
  return t
end
local edgeT = mkEdge("TOPLEFT", "TOPLEFT", 0, 0, nil, 1)
edgeT:SetPoint("TOPRIGHT", modeBtn, "TOPRIGHT", 0, 0)
local edgeB = mkEdge("BOTTOMLEFT", "BOTTOMLEFT", 0, 0, nil, 1)
edgeB:SetPoint("BOTTOMRIGHT", modeBtn, "BOTTOMRIGHT", 0, 0)
local edgeL = mkEdge("TOPLEFT", "TOPLEFT", 0, 0, 1, nil)
edgeL:SetPoint("BOTTOMLEFT", modeBtn, "BOTTOMLEFT", 0, 0)
local edgeR = mkEdge("TOPRIGHT", "TOPRIGHT", 0, 0, 1, nil)
edgeR:SetPoint("BOTTOMRIGHT", modeBtn, "BOTTOMRIGHT", 0, 0)
UI.skinWidgets[#UI.skinWidgets+1] = { apply = function()
  for _, t in ipairs({edgeT, edgeB, edgeL, edgeR}) do t:SetVertexColor(C.frameTint[1], C.frameTint[2], C.frameTint[3], 0.7) end
end }
modeBtnLabel = modeBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
modeBtnLabel:SetPoint("CENTER", 0, 1)
-- 蚀刻文字投影: 左上亮右下暗, 模拟金属刻字的光影
modeBtnLabel:SetShadowColor(0, 0, 0, 0.85)
modeBtnLabel:SetShadowOffset(1, -1)
local modeLabels = { single = "单", aoe = "群", smart = "智" }
--[2026-11-03 配色多样化: 模式钮文字随模式取色——单体=冷蓝银, AOE=暖琥珀, 智能=薄荷青,
-- 三种模式在主面板上直接用颜色区分, 不用点开就懂当前处于哪一档]
local function modeColor()
local m = db.targetMode or "smart"
if m == "aoe" then return C.warm elseif m == "single" then return C.accent end
return C.success
end
local function updateModeBtn()
modeBtnLabel:SetText(modeLabels[db.targetMode or "smart"] or "?")
modeBtnLabel:SetTextColor(cv(modeColor()))
end
UI.skinWidgets[#UI.skinWidgets+1] = { apply = function() modeBtnLabel:SetTextColor(cv(modeColor())) end }
modeBtn:SetScript("OnClick", function(_, btn)
if btn == "LeftButton" then
local cur = db.targetMode or "smart"
if cur == "smart" then db.targetMode = "single"
elseif cur == "single" then db.targetMode = "aoe"
else db.targetMode = "smart" end
updateModeBtn()
elseif btn == "RightButton" then
print("花咕朵: 目标模式已锁定为 " .. (modeLabels[db.targetMode or "smart"] or "智能"))
end
end)
modeBtn:SetScript("OnEnter", function(self)
GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
GameTooltip:AddLine("目标模式")
GameTooltip:AddLine("左键: 循环切换 单/群/智", 0.7, 0.7, 0.7)
GameTooltip:AddLine("右键: 锁定当前模式", 0.7, 0.7, 0.7)
GameTooltip:Show()
end)
modeBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
--[2026-11-04 模式钮刻入上边框后: 平时保持0.6透明度(作为边框的一部分始终可见),
-- 鼠标进入面板或按钮淡入到1(0.15s), 离开后留0.35s缓冲再淡回0.6]
local MODE_REST_ALPHA = 0.6
local modeFadeTarget = MODE_REST_ALPHA
local modeFadeDelay = 0
local function modeHoverIn()
modeFadeDelay = 0
modeFadeTarget = 1
modeBtn:Show()
end
local function modeHoverOut()
modeFadeDelay = 0.35
end
modeBtn:SetAlpha(MODE_REST_ALPHA)
modeBtn:Show()
modeBtn:SetScript("OnUpdate", function(self, elapsed)
if modeFadeDelay > 0 then
modeFadeDelay = modeFadeDelay - elapsed
if modeFadeDelay > 0 then return end
modeFadeDelay = 0
modeFadeTarget = MODE_REST_ALPHA
end
local a = self:GetAlpha() or MODE_REST_ALPHA
if a == modeFadeTarget then return end
local step = elapsed / 0.15
if a < modeFadeTarget then
a = math.min(modeFadeTarget, a + step)
else
a = math.max(modeFadeTarget, a - step)
end
self:SetAlpha(a)
end)
panel:HookScript("OnEnter", modeHoverIn)
panel:HookScript("OnLeave", modeHoverOut)
modeBtn:HookScript("OnEnter", modeHoverIn)
modeBtn:HookScript("OnLeave", modeHoverOut)
--[2026-11-03 面板隐藏时把按钮透明度复位, 避免再次显示时还停在悬停亮度]
panel:HookScript("OnHide", function()
modeFadeDelay = 0
modeFadeTarget = MODE_REST_ALPHA
modeBtn:SetAlpha(MODE_REST_ALPHA)
end)
updateModeBtn()
layoutModeBtn()

local noopLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
local _nf = noopLabel:GetFont()
local noopPt = 0
local function fitNoop()
local w = panel:GetWidth() or 52
local pt = math.max(16, math.floor(w * 0.80 / 2))
if pt ~= noopPt then
noopPt = pt
noopLabel:SetFont(_nf, pt, "OUTLINE")
end
end
noopLabel:SetFont(_nf, 16, "OUTLINE")
noopLabel:SetPoint("CENTER", panel, "CENTER", 0, 0)
noopLabel:SetJustifyH("CENTER")
noopLabel:SetTextColor(cv(C.brand))
UI.skinAdd(function() noopLabel:SetTextColor(cv(C.brand)) end)
--[2026-11-04 治疗坦克改造: 治疗专精待机文案区分, 避免"待机"被误解为无掉血时完全空等]
local HEALER_SPEC_KEYS = {
["PALADIN:HOLY"] = true, ["PRIEST:DISCIPLINE"] = true, ["PRIEST:HOLY"] = true,
["SHAMAN:RESTORATION"] = true, ["DRUID:RESTORATION"] = true,
}
noopLabel:SetText("待机")
noopLabel:Hide()

--[2026-11-04 技能名缩小到不超过边框厚度, 放在底部边框带内]
local function layoutTexts()
  local w = panel:GetWidth() or 58
  local p = iconPad(w)
  local c = math.max(9, math.floor((iconPad(w) - 3) * 32 / 12 + 0.5))
  local thick = math.max(3, math.floor(p * 0.4 + 0.5))
  -- 字号不超过施法条下方边框带的可用高度(p-thick)
  local labelH = p - thick
  label:ClearAllPoints()
  label:SetPoint("CENTER", panel, "BOTTOM", 0, labelH / 2)
  local font, _, flags = label:GetFont()
  label:SetFont(font, math.max(7, math.floor(labelH * 0.85)), flags)
end
UI.layoutTexts = layoutTexts
layoutTexts()

local function applyBrandScale(v)
--[2026-11-04 缩放后重排图标/蚀刻边框/四边资源条/技能名]
-- 显式设尺寸, 防止 GetWidth 在面板首次显示前返回 0 导致资源条尺寸为负
panel:SetSize(58 * (v or db.scale or 1), 58 * (v or db.scale or 1))
if relinkFrameTex then relinkFrameTex() end
end
applyBrandScale(db.scale)
-- 立即刷新一次资源条高度/颜色, 不等 resTicker 第一拍
updateResBars()

--[2026-11-01 去掉边框: 四边框贴图与layoutEdges整体移除. 保留空表edges, 旧存档/导入/重载路径
--里遍历边框的代码仍会跑但不再有任何可见元素]
local edges = {}

--[2026-11-01 拖动跟手修复v2: 上一版加了 SetClampedToScreen(true), 拖动时会被持续钳制在屏幕内,
-- 贴近边缘就"拉不动/弹回", 与其它可拖动窗口手感不一致。现改为:
--   1) 拖动期间不做任何钳制(RegisterForDrag + StartMoving, 与 HGD_CDTimeline 的 cdFrame 同构);
--   2) 松手时只在"完全拖出屏幕"的情况下才拉回, 保证图标至少有一小块可见;
--   3) 正常松手不重锚, 图标停在指尖松开的位置(零跳动)。
-- 右击打开设置保持不变; 战斗中/锁定位置不响应拖动。]
panel:RegisterForDrag("LeftButton")
panel:SetScript("OnDragStart", function(self)
if InCombatLockdown() or db.lockPos then return end
self:StartMoving()
end)
panel:SetScript("OnDragStop", function(self)
self:StopMovingOrSizing()
local x, y = self:GetCenter()
local ux, uy = UIParent:GetCenter()
if not (x and y and ux and uy) then return end
local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
local pw, ph = self:GetWidth(), self:GetHeight()
local MIN_VIS = 20
local cx, cy = x, y
if cx + pw/2 < MIN_VIS then cx = MIN_VIS - pw/2 end
if cx - pw/2 > sw - MIN_VIS then cx = sw - MIN_VIS + pw/2 end
if cy + ph/2 < MIN_VIS then cy = MIN_VIS - ph/2 end
if cy - ph/2 > sh - MIN_VIS then cy = sh - MIN_VIS + ph/2 end
db.x, db.y = cx - ux, cy - uy
if cx ~= x or cy ~= y then
self:ClearAllPoints()
self:SetPoint("CENTER", UIParent, "CENTER", db.x, db.y)
end
end)
panel:SetScript("OnMouseUp", function(self, b)
if b == "RightButton" then
if HuaGuDuo.UI and HuaGuDuo.UI.openConfig then
HuaGuDuo.UI.openConfig()
end
end
end)

local function applyPanelAlpha(v)
db.alpha = v
--[2026-11-04 跑马灯移除后: v 改为控制四边资源条轨道(底色)的不透明度,
-- 填充条(血量/能量/施法进度)保持不透明以保证可读性]
local trkA = 0.25 + 0.65 * (v or 0.6)
local br, bg, bb = C.frameTint[1], C.frameTint[2], C.frameTint[3]
for _, t in ipairs({hpTrack, pwTrack, castTrack, topTrack}) do
t:SetAlpha(trkA)
end
for _, t in ipairs({hpBorder, pwBorder, castBorder, topBorder}) do
t:SetVertexColor(br, bg, bb, 0.85)
t:SetAlpha(trkA)
end
for _, e in ipairs(edges) do
e:SetVertexColor(C.insetBd[1], C.insetBd[2], C.insetBd[3], C.insetBd[4])
end
icon:SetAlpha(1)
end
applyPanelAlpha(db.alpha or 0.6)
--[2026-10-30 换肤: 四边框随皮肤重绘(原实现边框完全不跟随皮肤, 切肤后仍是默认蓝灰)]
--[2026-11-01 底板贴图已移除, 皮肤不再绘制主面板底色]
UI.skinAdd(function() applyPanelAlpha(db.alpha or 0.6) end)

local noopBreath = false

--[2026-10-11 v2.3 性能优化: updateDisplay变更检测——SetText/SetTexture/SetCooldown/SetVertexColor
-- 即使参数相同也会触发布局与渲染提交, 20Hz刷新下是最大CPU热点. 状态未变化时全部跳过]
local lastDisp = {
id = -1, macro = nil, tex = nil, nameText = nil,
cdS = -1, cdE = -1, dimmed = nil, noopOn = nil, switchAt = 0
}
--[2026-11-12 显示平滑: 图标切换时做 0.1 秒淡入(0.45→1), 避免硬切; 不做闪烁/发光]
local ICON_FADE = 0.10
local iconFadeLeft = 0

--[2026-10-30 换肤: 主图标是面板唯一的大面积视觉元素, 原来永远纯白不受皮肤影响(用户感知"跟没换一样").
-- 现按皮肤iconTint相乘着色(默认=纯白保持原图), 冷却变暗时再乘iconDim; 切换皮肤即时重绘]
local function applyIconTint(dim)
local t = C.iconTint or { 1, 1, 1 }
local d = C.iconDim or { 1, 1, 1 }
if dim then
icon:SetVertexColor(d[1] * t[1], d[2] * t[2], d[3] * t[3], 1)
else
icon:SetVertexColor(t[1], t[2], t[3], 1)
end
end
UI.skinAdd(function() applyIconTint(lastDisp.dimmed) end)

--[2026-11-04 隐藏普攻兜底判定: 按当前APL专精key查db.hideAutoAttack; 未设置过时默认开启.
-- 例外: 6603兜底行的宏里带真实/cast(血DK符文打击/邪DK亡者复生/痛苦毁灭宠物火焰箭)时默认关闭,
-- 避免把真实技能推荐一并藏掉. 结果缓存在APL表上, updateDisplay每帧调用需保持轻量]
local function hideAutoAttackOn()
local apl = HuaGuDuo.APL
local key = apl and apl.key
if not key then return false end
local v = db.hideAutoAttack and db.hideAutoAttack[key]
if v ~= nil then return v == true end
if apl._fbHide == nil then
local pure = true
for _, row in ipairs(apl.ActionList or {}) do
if tonumber(row[1]) == 6603 then
pure = not tostring(row[3] or ""):find("/cast", 1, true)
break
end
end
apl._fbHide = pure
end
return apl._fbHide
end

local function updateDisplay()
if not db.enabled or not Executor or db.showIcon == false then
if panel:IsShown() then panel:Hide() end
return
end
if not panel:IsShown() then panel:Show() end
local spellID, macro = Executor.getLastSpell()
--[2026-11-04 隐藏普攻兜底: 推荐为6603或猎人NOOP(9999990, /stopmacro)时
-- 保持上一个技能的图标显示(施放载荷不受影响), 不显示"待机"占位——与4.4行为一致;
-- 注意9999993是惩戒骑"无翅膀爆发"占位ID, 走正常显示; 猎人NOOP用专用ID 9999990.
-- 仅当还没有任何上一技能(战斗刚开始就回落兜底)时才按无推荐处理]
local hideFallback = false
local isFallback = (spellID == 6603) or (spellID == 9999990)
if isFallback and hideAutoAttackOn() then
local prev = lastDisp.id
if prev and prev ~= 0 and prev ~= 6603 and not (prev == 9999990 and lastDisp.noopOn) then
spellID = prev
macro = lastDisp.macro
hideFallback = true
else
spellID = nil
end
end
--[2026-10-21 4.2回归修复"斩杀阶段显示错乱/卡死": 原判据 spellID>0 把负ID合成宏当成"无推荐"落入下方else死分支,
-- 该分支只在 lastDisp.id~=0 时刷新一次图标, 之后图标/技能名/发光/冷却全部定格. 负ID并不是"无推荐", 而是APL的
-- 合法推荐行: 战士 -100000-id / -200000-id (英勇打击/顺劈斩+斩杀连招, 斩杀期因怒气溢出大量产出)、影牧 -10000/-20000
-- (切焦点)、盗贼 -113、工程手套 -112、炸弹 -100. 战士斩杀期推荐长期停留在负ID连招 → 图标一直不刷新(卡死),
-- 或停留在上一个正ID技能图标(错乱), 而实际按键施放正常, 与用户反馈完全吻合.
-- 修复: 负ID按"宏推荐"正常刷新——图标取 Executor.lastIcon(由ActionList行[4]), 技能名取宏内首个/cast,
-- 负ID调用GetSpellCooldown无意义故冷却圈直接清空(发光已随呼吸灯一并移除)]
if spellID and spellID ~= 0 then
local isNeg = spellID < 0
local isNoop = (Executor.lastMacro == "待机") and not hideFallback
local stateChanged = lastDisp.id ~= spellID or lastDisp.macro ~= macro or lastDisp.noopOn ~= isNoop
--[2026-11-12 显示平滑: 非施放驱动的切换做100ms合并, 避免APL在GCD内反复改判导致图标抖动;
-- 施放成功后0.15s内不受限制, 保持"放完即换"的响应速度]
local nowT = GetTime()
local justCast = Executor._justCastAt and (nowT - Executor._justCastAt) < 0.15
if stateChanged and not justCast and lastDisp.id ~= -1 and lastDisp.switchAt and nowT - lastDisp.switchAt < 0.10 then
return
end
if stateChanged then
lastDisp.switchAt = nowT
local name, tex
--[2026-11-12 CD显示: 物品行(饰品13/14、工程手套10)按槽位取物品名/图标/冷却,
-- 不再对槽位号调用 GetSpellInfo/GetSpellCooldown(槽位不是技能, 永远拿不到冷却)]
local itemSlot = Executor.lastItemSlot
if itemSlot and itemSlot > 0 then
local iid = GetInventoryItemID and GetInventoryItemID("player", itemSlot)
name = iid and GetItemInfo(iid) or nil
tex = GetInventoryItemTexture and GetInventoryItemTexture("player", itemSlot) or nil
elseif not isNeg then
name = GetSpellInfo(spellID)
tex = name and GetSpellTexture(spellID) or nil
end
if not tex then tex = Executor.lastIcon end
if not tex then tex = "Interface\\Icons\\INV_Misc_Book_01" end
if not name and isNeg and macro and macro ~= "" then
local first = tostring(macro):match("/cast%s+([^\n]+)")
if first then
first = first:gsub("%b[]%s*", ""):gsub("^!%s*", ""):gsub("%s+$", "")
if first ~= "" then name = first end
end
end
local prevNoop = lastDisp.noopOn
lastDisp.id = spellID
lastDisp.macro = macro
lastDisp.noopOn = isNoop
if isNoop then
icon:SetTexture(nil)
lastDisp.tex = nil
fitNoop()
if prevNoop ~= true then
local aplNow = HuaGuDuo.APL
noopLabel:SetText((aplNow and HEALER_SPEC_KEYS[aplNow.key]) and "无残血目标" or "待机")
noopLabel:Show()
end
if lastDisp.nameText ~= "" then label:SetText(""); lastDisp.nameText = "" end
else
if prevNoop == true then noopLabel:Hide() end
if lastDisp.tex ~= tex then
local hadTex = lastDisp.tex ~= nil
icon:SetTexture(HuaGuDuo.hdIcon(tex)); lastDisp.tex = tex
--[2026-11-12 显示平滑: 已有图标时切换做淡入, 首次显示不做]
if hadTex then iconFadeLeft = ICON_FADE; icon:SetAlpha(0.45) end
end
if db.showName then
local t = name or ""
if lastDisp.nameText ~= t then label:SetText(t); lastDisp.nameText = t end
elseif lastDisp.nameText ~= "" then
label:SetText("")
lastDisp.nameText = ""
end
end
end
local c1, c2 = 0, 0
local dimmedCD = false
--[2026-11-13 显示口径: 推荐永远是"此刻可施放"的技能(CD中的技能不会被推荐), 所以冷却圈不画技能CD,
-- 只画GCD——用来给玩家按键节奏(转圈=这个GCD还剩多少). 技能自身CD仅用于"冷却暗化"判断.
-- GCD取自探针61304(客户端在GCD期间可能把GCD当技能CD返回, 直接读技能会既不准又把真CD混进来)]
local cdSlot = Executor.lastItemSlot
if cdSlot and cdSlot > 0 then
if GetInventoryItemCooldown then
local s0, d0 = GetInventoryItemCooldown("player", cdSlot)
if s0 and s0 > 0 and d0 and d0 > 0 and (s0 + d0 - GetTime()) > 0.1 then dimmedCD = true end
end
elseif not isNeg then
local s0, d0 = GetSpellCooldown(spellID)
--时长>2s才算技能自身真CD(≤2s按GCD口径, 不暗化)
if s0 and s0 > 0 and d0 and d0 > 2 and (s0 + d0 - GetTime()) > 0.1 then dimmedCD = true end
end
local gs, gd = GetSpellCooldown(61304)
if gs and gs > 0 and gd and gd > 0 then
local remG = gs + gd - GetTime()
if remG > 0 and remG <= 2 then c1, c2 = gs, gd end
elseif not isNeg and not (cdSlot and cdSlot > 0) then
--[探针不可用: 退回技能CD且时长≤1.5s(近似GCD), 避免个别客户端完全无转圈]
local s0, d0 = GetSpellCooldown(spellID)
if s0 and s0 > 0 and d0 and d0 > 0 and d0 <= 1.5 then c1, c2 = s0, d0 end
end
--[2026-11-13 诊断: /hgd cd 读取最近一次绘制依据(复用一张表, 无每帧分配)]
UI._lastCd = UI._lastCd or {}
local lcd = UI._lastCd
lcd.id, lcd.s, lcd.d, lcd.dim = spellID, c1, c2, dimmedCD
local dimmed = (db.dimCooldown ~= false) and dimmedCD or false
if dimmed ~= lastDisp.dimmed then
lastDisp.dimmed = dimmed
applyIconTint(dimmed)
end
--[2026-10-30 图标不再随面板透明度淡出(见applyPanelAlpha注释)]
if c1 and c1 > 0 then
if db.showCD then
if lastDisp.cdS ~= c1 or lastDisp.cdE ~= c2 then
cooldown:SetCooldown(c1, c2)
lastDisp.cdS = c1
lastDisp.cdE = c2
end
elseif lastDisp.cdS ~= 0 then
cooldown:Clear()
lastDisp.cdS = 0
end
elseif lastDisp.cdS ~= 0 then
cooldown:Clear()
lastDisp.cdS = 0
end
else
if lastDisp.id ~= 0 then
lastDisp.id = 0
lastDisp.cdS = -1
lastDisp.dimmed = nil
icon:SetTexture(HuaGuDuo.hdIcon(Executor.lastIcon or "Interface\\Icons\\INV_Misc_QuestionMark"))
if lastDisp.nameText ~= "" then label:SetText(""); lastDisp.nameText = "" end
cooldown:Clear()
applyIconTint(false)
end
end

noopBreath = (Executor.lastMacro == "待机") and not hideFallback
end

--[2026-11-06 切换提速: 对外暴露即时重绘入口. Executor 一换推荐位就调用, 主图标当帧切换,
-- 不再等下面 updater 的0.05s轮询(释放技能后"慢半拍"的主要来源之一)]
UI.refreshNow = updateDisplay

local updater = CreateFrame("Frame")
local animTimer = 0
local dispTimer = 0
local specTimer = 0
local _GetTime, _sin = GetTime, math.sin
updater:SetScript("OnUpdate", function(self, elapsed)
--[2026-10-11 v2.3 性能优化: 插件禁用且面板已隐藏时跳过全部每帧工作]
if db.enabled == false and not panel:IsShown() then return end
--[2026-11-12 显示平滑: 图标切换淡入(仅切换后0.1秒内写Alpha, 平时零开销)]
if iconFadeLeft > 0 then
iconFadeLeft = iconFadeLeft - elapsed
if iconFadeLeft <= 0 then
iconFadeLeft = 0
icon:SetAlpha(1)
else
icon:SetAlpha(1 - 0.55 * (iconFadeLeft / ICON_FADE))
end
end
animTimer = animTimer + elapsed
dispTimer = dispTimer + elapsed
specTimer = specTimer + elapsed
if animTimer >= 0.05 then
animTimer = 0
if noopBreath then
noopLabel:SetAlpha(0.5 + 0.5 * (0.5 + 0.5 * _sin(_GetTime() * 2.6)))
end
end
if dispTimer >= 0.05 then
dispTimer = 0
updateDisplay()
--[2026-11-15 TBC保留: 自动找背每0.05s刷新(BehindFinder内部有150ms节流)]
if HuaGuDuo.BehindFinder then
    pcall(HuaGuDuo.BehindFinder.update)
    updateBehindDisplay()
end
end
if specTimer >= 2 then
specTimer = 0
if HuaGuDuo.APLLoader and HuaGuDuo.APLLoader.Check then HuaGuDuo.APLLoader.Check() end
end
end)

--[2026-11-01 加宽面板480→540、左边距16→20，解决内容贴金属边框/叠加]
local CFG_W = 540
local COL1 = 20
local COL2 = 250
local SPEC_ROW_H = 30
local BURST_MAX = 6

--[2026-11-01 标题移出窗体顶部后, 窗内顶部只留关闭按钮的窄条(36px), 页签紧接其下]
local TITLE_H = 36
local TABS_H = 30
--[2026-11-04 页签按钮与内容之间留10px间距, 不再挤在一起]
local PAGE_Y = -(TITLE_H + TABS_H + 10)
local pages, tabs = {}, {}
local PAGE_FULL_H = {}
--[2026-10-30 治疗辅助开关定义提升为文件级: 原先定义在buildConfig内部(local), 登录回灌与Executor
-- applyStoredConfig在面板构建前无法取得合法key → 治疗辅助开关关闭后重登/切专精失效.
-- 现暴露为HuaGuDuo.HealSupportDefs, 面板构建与Executor回灌共用同一份定义]
HuaGuDuo.HealSupportDefs = {
--[2026-11-04 治疗坦克改造: 治疗辅助开关全量Slot化, [3]=默认值需与APL内C表默认一致]
["PALADIN:HOLY"] = {
{ "autoGuard", "自动减伤(圣疗术)", true },
{ "autoDispel", "自动驱散(清洁术)" },
{ "autoMana", "自动回蓝(神圣恳求)", true },
{ "autoHolyShock", "自动神圣震击", true },
{ "autoSacredShield", "自动圣洁护盾", true },
{ "autoAvengingWrath", "自动复仇之怒", true },
{ "autoSealOfLight", "自动光明圣印", true },
{ "autoHandOfProtection", "自动保护之手" },
{ "autoDivineProtection", "自动圣佑术" },
{ "autoCastBeaconOfLightToFocus", "道标自动给焦点", true },
{ "enablePrepPhase", "开启准备阶段", true },
},
["SHAMAN:RESTORATION"] = {
{ "autoDispel", "自动驱散(净化术)" },
{ "autoMana", "自动回蓝(法力之潮)", true },
{ "autoEarthShield", "自动大地之盾", true },
{ "autoRiptide", "自动激流", true },
{ "autoHealingWave", "自动治疗波", true },
{ "autoWaterShield", "自动水之护盾", true },
{ "autoPrecastOnTank", "焦点预铺", true },
{ "enablePrepPhase", "开启准备阶段", true },
},
["PRIEST:DISCIPLINE"] = {
{ "autoGuard", "自动减伤(痛苦压制)" },
{ "autoDispel", "自动驱散(驱散魔法)" },
{ "autoInnerFire", "自动内心之火", true },
{ "autoFearWard", "自动反恐结界" },
{ "autoBarrier", "自动真言术：障" },
{ "autoShadowfiend", "自动暗影魔", true },
{ "autoPrecastOnTank", "焦点预铺", true },
{ "enablePrepPhase", "开启准备阶段", true },
},
["PRIEST:HOLY"] = {
{ "autoGuard", "自动减伤(守护之魂)", true },
{ "autoDispel", "自动驱散(驱散魔法)" },
{ "autoInnerFire", "自动内心之火", true },
{ "autoFearWard", "自动反恐结界" },
{ "autoDivineHymn", "自动神圣赞美诗", true },
{ "autoShadowfiend", "自动暗影魔", true },
{ "autoPrecastOnTank", "焦点预铺", true },
{ "enablePrepPhase", "开启准备阶段", true },
},
["DRUID:RESTORATION"] = {
{ "autoBarkskin", "自动减伤(树皮术)", true },
{ "autoDispel", "自动驱散(解除诅咒)" },
{ "autoMana", "自动回蓝(激活)", true },
{ "autoNaturesSwiftness", "自然迅捷急救", true },
{ "autoMarkOfTheWild", "自动野性印记", true },
{ "autoPrecastOnTank", "焦点预铺", true },
{ "enablePrepPhase", "开启准备阶段", true },
},
}
--[2026-10-21 D05整改: 面板/页签/控件构建整体包入buildConfig, 由ensureConfig在首次打开时调用一次(幂等);
-- 构建内容与调用时机解耦, 全部构建逻辑保持原顺序不变. activePage提升文件级(见文件头部)]
local buildConfig
--[2026-11-01 安全修复: 本客户端 EnableKeyboard / SetPropagateKeyboardInput 在战斗锁定期属受保护调用.
-- 在副本内 /reload(重载后仍处于战斗)时构建设置面板会执行到这两个调用 → 被拦截并弹黄字
-- "插件导致界面行为失效"(诊断实录: 被拦函数=HGDAPlImportDialog:?).
-- 战斗中跳过, 注册一次性脱战事件补挂, 键盘功能不丢(平时脱战构建行为完全不变)]
local function deferKeyboardEnable(f, propagate)
local function apply()
if propagate then pcall(f.SetPropagateKeyboardInput, f, true) end
pcall(f.EnableKeyboard, f, true)
end
if not InCombatLockdown() then
apply()
return
end
local hook = CreateFrame("Frame")
hook:RegisterEvent("PLAYER_REGEN_ENABLED")
hook:SetScript("OnEvent", function(self)
self:UnregisterAllEvents()
self:SetScript("OnEvent", nil)
apply()
end)
end
--[2026-11-03 Lua5.1 upvalue上限修复: 客户端Lua5.1单函数最多60个upvalue(报错"function at line 1273 has more than 60 upvalues"),
-- buildConfig捕获了68个. 把只在构建期使用的贴图/版式常量并入本表, 每个名字改为一次表字段访问,
-- 使buildConfig的upvalue回落到上限以内; 常量定义本身不变, 其他函数仍引用原局部名]
local TXC = { 
TEX_STONE = TEX_STONE, TEX_WINFRAME = TEX_WINFRAME, TEX_HEADER = TEX_HEADER,
TEX_SEAL = TEX_SEAL, TEX_TAB = TEX_TAB, TEX_CHECK = TEX_CHECK,
TEX_THUMB = TEX_THUMB, TEX_BTN = TEX_BTN, SPEC_ROW_H = SPEC_ROW_H,
BURST_MAX = BURST_MAX, PAGE_FULL_H = PAGE_FULL_H, TABS_H = TABS_H, TITLE_H = TITLE_H,
}
buildConfig = function()
cfg = CreateFrame("Frame", "HuaGuDuoConfig", UIParent)
cfg:SetSize(CFG_W, 640)
cfg:SetFrameStrata("DIALOG")
cfg:EnableMouse(true)
cfg:SetMovable(true)

--[2026-11-03 材质重制: 版面拆成三层——磨砂石面(底色) + 九宫格蚀刻窗框(四角铸件/双层内衬线/铆钉) + 顶部饰带;
-- 原 HGD_Panel 整张拉伸会导致边框粗细随窗口高度变形, 且烘死的暖棕底色与冷银皮肤冲突, 已弃用]
local cPanelBg = cfg:CreateTexture(nil, "BACKGROUND")
cPanelBg:SetAllPoints(cfg)
cPanelBg:SetTexture(TXC.TEX_STONE)
cPanelBg:SetVertexColor(cv(C.surfaceHi))
UI.skinAdd(function() cPanelBg:SetVertexColor(cv(C.surfaceHi)) end)

local cFrame = makeNineSlice(cfg, TXC.TEX_WINFRAME, 24)
UI.skinAdd(function()
local r, g, b, a = cv(C.frameTint)
for _, t in ipairs(cFrame) do t:SetVertexColor(r, g, b, a) end
end)

--顶部饰带: 一条蚀刻横线+中心菱形, 填满原来空着的36px标题带, 右侧让开关闭钮
local cHeaderOrn = cfg:CreateTexture(nil, "ARTWORK")
cHeaderOrn:SetTexture(TXC.TEX_HEADER)
--[居中锚定: 若左右各留不同内缩(右侧要让关闭钮), 贴图中心菱形会偏离窗口中线]
cHeaderOrn:SetPoint("TOP", cfg, "TOP", 0, -8)
cHeaderOrn:SetWidth(474)
cHeaderOrn:SetHeight(16)
UI.skinAdd(function() cHeaderOrn:SetVertexColor(cv(C.trimCorner, 0.55)) end)

--[2026-11-01 标题移到窗体外部顶部: 从上到下依次是 猫头鹰浮雕 / 名称(加大立体浮雕) / 版本号 两行;
-- 立体浮雕做法=同一文字画三层(右下暗色阴影层 + 左上亮色高光层 + 中间本体层), 偏移1px产生凸起感]
local titleOwl = cfg:CreateTexture(nil, "OVERLAY")
titleOwl:SetTexture("Interface\\AddOns\\HuaGuDuo\\HGD_Owl")
titleOwl:SetSize(56, 56)
titleOwl:SetPoint("BOTTOM", cfg, "TOP", 0, 40)
titleOwl:SetVertexColor(cv(C.trimCorner, 0.92))
UI.skinAdd(function() titleOwl:SetVertexColor(cv(C.trimCorner, 0.92)) end)
--[2026-11-03 材质重制: 猫头鹰后面补一枚暖金刻纹印章, 冷银猫头鹰压在暖色环上形成品牌焦点;
-- 印章在窗框外, 用BACKGROUND层仍能显示(纹理不受父框裁剪)]
local titleSeal = cfg:CreateTexture(nil, "BACKGROUND")
titleSeal:SetTexture(TXC.TEX_SEAL)
titleSeal:SetSize(78, 78)
titleSeal:SetPoint("CENTER", titleOwl, "CENTER", 0, 0)
UI.skinAdd(function() titleSeal:SetVertexColor(cv(C.warm, 0.45)) end)

local addonVer = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("HuaGuDuo", "Version")) or "4.5"
local titleSh = cfg:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
local titleFont = titleSh:GetFont()
local titleNameStr = "花咕朵输出助手"
titleSh:SetFont(titleFont, 24, "")
titleSh:SetPoint("BOTTOM", cfg, "TOP", 2, 17)
titleSh:SetText(titleNameStr)
titleSh:SetTextColor(0.010, 0.018, 0.030)
local titleHi = cfg:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
titleHi:SetFont(titleFont, 24, "")
titleHi:SetPoint("BOTTOM", cfg, "TOP", -2, 21)
titleHi:SetText(titleNameStr)
titleHi:SetTextColor(0.90, 0.96, 1.0)
local titleName = cfg:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
titleName:SetFont(titleFont, 24, "OUTLINE")
titleName:SetPoint("BOTTOM", cfg, "TOP", 0, 19)
titleName:SetText(titleNameStr)
titleName:SetTextColor(cv(C.titleText))
UI.skinAdd(function() titleName:SetTextColor(cv(C.titleText)) end)

local titleVerSh = cfg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(titleVerSh, 12)
titleVerSh:SetPoint("BOTTOM", cfg, "TOP", 1, 4)
titleVerSh:SetText("v" .. addonVer)
titleVerSh:SetTextColor(0.010, 0.018, 0.030)
local titleVer = cfg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(titleVer, 12)
titleVer:SetPoint("BOTTOM", cfg, "TOP", 0, 5)
titleVer:SetText("v" .. addonVer)
titleVer:SetTextColor(cv(C.brand))
UI.skinAdd(function() titleVer:SetTextColor(cv(C.brand)) end)

--[2026-11-01 作者行: 文案改为"作者: 大咕咕", 并放大到15pt+描边+暗色投影三层, 金色显示以醒目;
-- 同时把免责声明整体上移8px, 给加高的作者行让位, 避免压字]
local authorShadow = cfg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
authorShadow:SetFont(select(1, authorShadow:GetFont()), 15, "OUTLINE")
authorShadow:SetPoint("BOTTOM", cfg, "BOTTOM", 1, 9)
authorShadow:SetText("作者:大咕咕")
authorShadow:SetTextColor(0, 0, 0, 0.95)
local authorText = cfg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
authorText:SetFont(select(1, authorText:GetFont()), 15, "OUTLINE")
authorText:SetPoint("BOTTOM", cfg, "BOTTOM", 0, 10)
authorText:SetText("作者:大咕咕")
authorText:SetTextColor(cv(C.brand))
authorText:SetShadowColor(0, 0, 0, 0.9)
authorText:SetShadowOffset(1, -1)
UI.skinAdd(function() authorText:SetTextColor(cv(C.brand)) end)

--[2026-11-01 设置面板拖动对齐悬浮图标: 统一改为 RegisterForDrag + StartMoving/StopMovingOrSizing,
-- 拖动期间不做任何钳制/缩放/重锚, 松手才记录位置, 与 HuaGuDuoPanel 同一套手感]
cfg:RegisterForDrag("LeftButton")
cfg:SetScript("OnDragStart", function(self)
if not InCombatLockdown() then self:StartMoving() end
end)
cfg:SetScript("OnDragStop", function(self)
self:StopMovingOrSizing()
clampCfg()
end)

local closeBtn = CreateFrame("Button", nil, cfg)
closeBtn:SetSize(24, 24)
--[2026-11-01 关闭按钮收进边框内缘，不再压右上角金属框]
closeBtn:SetPoint("TOPRIGHT", cfg, "TOPRIGHT", -20, -12)
closeBtn:SetScript("OnClick", function() cfg:Hide() end)
local closeBg = closeBtn:CreateTexture(nil, "BACKGROUND")
closeBg:SetAllPoints(closeBtn)
closeBg:SetTexture(WHITE)
closeBg:SetVertexColor(cv(C.inset))
UI.skinAdd(function() closeBg:SetVertexColor(cv(C.inset)) end)
local closeX = closeBtn:CreateTexture(nil, "ARTWORK")
closeX:SetPoint("CENTER", closeBtn, "CENTER", 0, 0)
closeX:SetSize(14, 2)
closeX:SetTexture(WHITE)
closeX:SetVertexColor(cv(C.textMid))
closeX:SetRotation(math.pi / 4)

local closeX2 = closeBtn:CreateTexture(nil, "ARTWORK")
closeX2:SetPoint("CENTER", closeBtn, "CENTER", 0, 0)
closeX2:SetSize(14, 2)
closeX2:SetTexture(WHITE)
closeX2:SetVertexColor(cv(C.textMid))
closeX2:SetRotation(-math.pi / 4)

closeBtn:SetScript("OnEnter", function(self) closeBg:SetVertexColor(cv(C.btnHover)); closeX:SetVertexColor(cv(C.textHi)); closeX2:SetVertexColor(cv(C.textHi)) end)
closeBtn:SetScript("OnLeave", function(self) closeBg:SetVertexColor(cv(C.inset)); closeX:SetVertexColor(cv(C.textMid)); closeX2:SetVertexColor(cv(C.textMid)) end)
closeBtn:SetScript("OnMouseDown", function(self) closeBg:SetVertexColor(cv(C.btnDown)) end)
UI.skinAdd(function() closeX:SetVertexColor(cv(C.textMid)); closeX2:SetVertexColor(cv(C.textMid)) end)

--[2026-10-12 v2.3 缩放调整角块: 右下角拖拽缩放整个设置面板(0.7~1.6倍), 记忆到存档]
db.cfgScale = db.cfgScale or 1
cfg:SetScale(db.cfgScale)
local grip = CreateFrame("Frame", nil, cfg)
grip:SetSize(18, 18)
grip:SetPoint("BOTTOMRIGHT", cfg, "BOTTOMRIGHT", -1, 1)
grip:EnableMouse(true)
grip:SetFrameLevel(cfg:GetFrameLevel() + 20)
local gripDots = {}
for i = 1, 3 do
local d = grip:CreateTexture(nil, "ARTWORK")
d:SetTexture(WHITE)
d:SetSize(3, 3)
d:SetPoint("BOTTOMRIGHT", grip, "BOTTOMRIGHT", -(i - 1) * 5 - 2, (i - 1) * 5 + 2)
d:SetVertexColor(cv(C.accentDim))
gripDots[#gripDots + 1] = d
end
UI.skinAdd(function() for _, d in ipairs(gripDots) do d:SetVertexColor(cv(C.accentDim)) end end)
grip:SetScript("OnMouseDown", function(self, b)
if b ~= "LeftButton" or InCombatLockdown() then return end
self.dragging = true
self.startX, self.startY = GetCursorPosition()
self.startScale = cfg:GetScale()
end)
grip:SetScript("OnMouseUp", function(self)
if self.dragging then
self.dragging = false
db.cfgScale = cfg:GetScale()
--[2026-10-21 缩放释放后立即过一遍屏幕适配, 防止手动放大超出屏幕导致拖拽被吸附]
if clampCfg then clampCfg() end
print("花咕朵: 面板缩放 " .. math.floor(db.cfgScale * 100 + 0.5) .. "% (右下角拖拽可调)")
end
end)
grip:SetScript("OnUpdate", function(self)
if not self.dragging then return end
local cx = GetCursorPosition()
local dx = cx - (self.startX or cx)
local ns = math.max(0.7, math.min(1.6, (self.startScale or 1) + dx / 150))
cfg:SetScale(ns)
end)

local hideTick = 0
local hideDone = false
local function hideNativeCfgBorders()

for i = 1, cfg:GetNumRegions() do
local r = select(i, cfg:GetRegions())
if r and r:GetObjectType() == "Texture" and r:GetName() then
local n = r:GetName()
if n:find("Left") or n:find("Right") or n:find("Middle") or n:find("Top") or n:find("Bottom") then
r:Hide()
end
end
end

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

for _, key in ipairs({ "Left", "Right", "Middle", "Top", "Bottom", "ResizeButton", "Grip", "MoveHandle" }) do
local c = cfg[key]
if c then c:Hide() end
end
end
hideNativeCfgBorders()
--[2026-10-12 v2.3 勾选状态重同步: 面板打开/设置导入后强制刷新, 防止"看着开了实际是关的"]
local stateResync = {}
--[2026-11-04 前置声明: syncUI定义在文件尾部, 档案载入/短码导入路径(定义点之前)需回调全量控件同步]
local syncUI
cfg:HookScript("OnShow", function()
hideDone = false
hideNativeCfgBorders()
for _, f in ipairs(stateResync) do pcall(f) end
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

--[2026-10-12 v2.3 引擎页移除: 循环参数滑条并入显示页]
--[2026-11-29 精简: 移除「档案」「工具」「说明」三个页签, 仅保留基本/显示/输出/治疗]
local tabNames = { "基本", "显示", "输出", "治疗" }
--[2026-11-01 页签收进边框安全区: 左右各留20，tabW按500宽计算]
local tabW = (CFG_W - 40) / 4
for i = 1, 4 do
local tb = CreateFrame("Button", nil, cfg)
tb:SetSize(tabW - 3, TXC.TABS_H - 2)
tb:SetPoint("TOPLEFT", cfg, "TOPLEFT", (i - 1) * tabW + 21, -(TXC.TITLE_H + 1))
local bg = tb:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints(tb)
--[2026-11-03 材质重制: 页签用浮雕铭牌贴图(端部竖向刻槽+顶部棱线), 与按钮同一套灰阶材质]
bg:SetTexture(TXC.TEX_TAB)
--[2026-11-01 页签改立体按钮: 与设置页按钮同款(边框+顶部倒角高光+底部压暗线), 增加悬浮/按下反馈]
local bd = tb:CreateTexture(nil, "BORDER")
bd:SetAllPoints(tb)
bd:SetTexture(WHITE)
local topHi = tb:CreateTexture(nil, "ARTWORK")
topHi:SetPoint("TOPLEFT", 1, -1)
topHi:SetPoint("TOPRIGHT", -1, -1)
topHi:SetHeight(2)
topHi:SetTexture(WHITE)
topHi:SetVertexColor(1, 1, 1, 0.28)
local botSh = tb:CreateTexture(nil, "ARTWORK")
botSh:SetPoint("BOTTOMLEFT", 1, 1)
botSh:SetPoint("BOTTOMRIGHT", -1, 1)
botSh:SetHeight(2)
botSh:SetTexture(WHITE)
botSh:SetVertexColor(0, 0, 0, 0.35)
local lab = tb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(lab)
lab:SetAllPoints(tb)
lab:SetJustifyH("CENTER")
lab:SetJustifyV("MIDDLE")
lab:SetText(tabNames[i])
local ul = tb:CreateTexture(nil, "ARTWORK")
ul:SetPoint("BOTTOMLEFT", tb, "BOTTOMLEFT", 6, 2)
ul:SetPoint("BOTTOMRIGHT", tb, "BOTTOMRIGHT", -6, 2)
ul:SetHeight(2)
ul:SetTexture(WHITE)
ul:SetVertexColor(cv(C.ready))
ul:Hide()
tb.bg, tb.bd, tb.lab, tb.ul = bg, bd, lab, ul
tb:SetScript("OnClick", function() showPage(i) end)
tabs[i] = tb
end
--[2026-10-30 换肤: 页签选中/未选中配色抽成paintTabs, 皮肤切换与翻页共用同一套色板]
local function paintTabs()
for k = 1, 4 do
local tb = tabs[k]
if not tb then break end
if k == activePage then
tb.bg:SetVertexColor(cv(C.tabOn))
tb.bd:SetVertexColor(cv(C.btnBdHover, 0.24))
tb.lab:SetTextColor(cv(C.textAccent))
tb.ul:SetVertexColor(cv(C.ready))
tb.ul:Show()
else
tb.bg:SetVertexColor(cv(C.tabOff))
tb.bd:SetVertexColor(cv(C.btnBd, 0.10))
tb.lab:SetTextColor(cv(C.textMid))
tb.ul:Hide()
end
end
end
UI.skinAdd(paintTabs)
--[2026-11-01 页签立体按钮交互: 悬浮提亮底色/描边, 按下压深; 选中页签不参与悬浮变色]
for k = 1, 4 do
local tb = tabs[k]
tb:HookScript("OnEnter", function()
if k ~= activePage then
tb.bg:SetVertexColor(cv(C.btnHover))
tb.bd:SetVertexColor(cv(C.btnBdHover, 0.22))
end
end)
tb:HookScript("OnLeave", function() paintTabs() end)
tb:HookScript("OnMouseDown", function()
if k ~= activePage then tb.bg:SetVertexColor(cv(C.btnDown)) end
end)
tb:HookScript("OnMouseUp", function()
if k ~= activePage then
tb.bg:SetVertexColor(cv(C.btnHover))
tb.bd:SetVertexColor(cv(C.btnBdHover, 0.22))
end
end)
end

local tabDiv = cfg:CreateTexture(nil, "BORDER")
tabDiv:SetPoint("TOPLEFT", cfg, "TOPLEFT", 2, -(TXC.TITLE_H + TXC.TABS_H))
tabDiv:SetPoint("TOPRIGHT", cfg, "TOPRIGHT", -2, -(TXC.TITLE_H + TXC.TABS_H))
tabDiv:SetHeight(1)
tabDiv:SetTexture(WHITE)
tabDiv:SetVertexColor(cv(C.line))
UI.skinAdd(function() tabDiv:SetVertexColor(cv(C.line)) end)

for i = 1, 7 do
local pg = CreateFrame("Frame", nil, cfg)
pg:SetPoint("TOPLEFT", cfg, "TOPLEFT", 0, PAGE_Y)
pg:SetSize(CFG_W, 200)
pages[i] = pg
end
--[2026-10-14 外部APL导入: 基本页新增"APL方案"行(y-98, 按钮高20), 页高76->122]
pages[1]:SetSize(CFG_W, 122)
pages[2]:SetSize(CFG_W, 226) --[2026-11-01 滑块下移+标题占用高度+28]
pages[3]:SetSize(CFG_W, 46)
TXC.PAGE_FULL_H[1] = (-PAGE_Y) + 122 + 24
TXC.PAGE_FULL_H[2] = (-PAGE_Y) + 226 + 24
TXC.PAGE_FULL_H[3] = (-PAGE_Y) + 46 + 24

local lastContentH = {}
local function unifyPanelHeight()
local h = 0
for i = 1, 2 do if (TXC.PAGE_FULL_H[i] or 0) > h then h = TXC.PAGE_FULL_H[i] end end
local dpsH = math.max((-PAGE_Y) + 160 + 24, (-PAGE_Y) + (lastContentH[4] or 0) + 24)
local healH = math.max((-PAGE_Y) + 84 + 24, (-PAGE_Y) + (lastContentH[5] or 0) + 24)
if dpsH > h then h = dpsH end
if healH > h then h = healH end
--[2026-10-08 v2.0 UI调整: 加上致谢和声明的高度]
h = h + 140
cfg:SetSize(CFG_W, h)
end

local PAGE_MAP = { 1, 2, 4, 5 }
showPage = function(i)
activePage = i
--[2026-10-31 切页/关面板时收起"技能自动释放"列表浮层, 防浮层残留盖住其它页签]
if UI.hideSpellPop then UI.hideSpellPop() end
for k = 1, 7 do pages[k]:SetShown(false) end
pages[PAGE_MAP[i]]:SetShown(true)
paintTabs()
if i == 3 then
relayoutBurst()
elseif i == 4 then
relayoutHeal()
end
if setDisclaimerVisible then setDisclaimerVisible(i == 1) end
--[2026-11-01 作者行/高级诊断行只在基本页显示, 其它页签不再占用底部空间]
if UI.syncFooter then UI.syncFooter(i) end
unifyPanelHeight()
if updateStatusText then updateStatusText() end
clampCfg()
end

local tipFrame = CreateFrame("Frame", nil, UIParent)
tipFrame:SetFrameStrata("TOOLTIP")
tipFrame:EnableMouse(false)
local tipBg = tipFrame:CreateTexture(nil, "BACKGROUND")
tipBg:SetAllPoints(tipFrame)
tipBg:SetTexture(WHITE)
tipBg:SetVertexColor(cv(C.tipBg))
UI.skinAdd(function() tipBg:SetVertexColor(cv(C.tipBg)) end)
local tipBorder = tipFrame:CreateTexture(nil, "BORDER")
tipBorder:SetPoint("TOPLEFT", tipFrame, "TOPLEFT", -1, 1)
tipBorder:SetPoint("BOTTOMRIGHT", tipFrame, "BOTTOMRIGHT", 1, -1)
tipBorder:SetTexture(WHITE)
tipBorder:SetVertexColor(cv(C.tipBd))
UI.skinAdd(function() tipBorder:SetVertexColor(cv(C.tipBd)) end)
local tipTxt = tipFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(tipTxt)
tipTxt:SetPoint("TOPLEFT", tipFrame, "TOPLEFT", 8, -6)
tipTxt:SetPoint("BOTTOMRIGHT", tipFrame, "BOTTOMRIGHT", -8, 6)
tipTxt:SetJustifyH("LEFT")
tipTxt:SetJustifyV("TOP")
tipTxt:SetTextColor(cv(C.textMid))
tipTxt:SetText("")
tipFrame:Hide()
--[2026-11-03 修复hover失效: 原SetScript会覆盖控件自身的OnEnter/OnLeave(按钮悬停变色、离开回弹),
-- 导致按钮点完停在hover亮色、再次悬停无反馈. 改HookScript追加, 保留控件原有交互反馈]
local function makeTip(frame, text)
frame:HookScript("OnEnter", function(self)
tipTxt:SetText(text)
local w = math.min(320, tipTxt:GetStringWidth() + 20)
tipFrame:SetWidth(math.max(120, w))
tipFrame:SetHeight(tipTxt:GetStringHeight() + 12)
tipFrame:ClearAllPoints()
tipFrame:SetPoint("BOTTOMLEFT", self, "TOPLEFT", -6, 10)
tipFrame:Show()
end)
frame:HookScript("OnLeave", function() tipFrame:Hide() end)
end
makeTip(grip, "按住拖拽调整设置面板缩放(70%~160%), 自动记忆")

local function makeHeader(parent, caption)
--[2026-11-02 美化: 分区标题再拉层级——左侧竖条加一层柔光, 标题13pt银蓝+暗投影,
-- 分隔线下移距离18->16, 标题与内容之间留出呼吸]
local glow = parent:CreateTexture(nil, "ARTWORK")
glow:SetTexture(WHITE)
glow:SetVertexColor(cv(C.accent, 0.22))
local bar = parent:CreateTexture(nil, "ARTWORK")
bar:SetTexture(WHITE)
bar:SetVertexColor(cv(C.accent))
local t = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
setSmall(t, 13)
t:SetHeight(16)
t:SetJustifyV("MIDDLE")
t:SetText(caption)
t:SetTextColor(cv(C.textAccent))
t:SetShadowColor(0, 0, 0, 0.85)
t:SetShadowOffset(1, -1)
local line = parent:CreateTexture(nil, "BORDER")
line:SetTexture(WHITE)
line:SetVertexColor(cv(C.line))
UI.skinAdd(function()
glow:SetVertexColor(cv(C.accent, 0.22))
bar:SetVertexColor(cv(C.accent))
t:SetTextColor(cv(C.textAccent))
line:SetVertexColor(cv(C.line))
end)
return function(y)
bar:ClearAllPoints(); bar:SetPoint("LEFT", parent, "TOPLEFT", 14, y + 4)
bar:SetSize(3, 18)
glow:ClearAllPoints(); glow:SetPoint("LEFT", parent, "TOPLEFT", 10, y + 1)
glow:SetSize(11, 24)
t:ClearAllPoints(); t:SetPoint("LEFT", parent, "TOPLEFT", 26, y + 4)
line:ClearAllPoints()
line:SetPoint("LEFT", parent, "TOPLEFT", 0, y - 16)
line:SetPoint("RIGHT", parent, "TOPRIGHT", 0, y - 16)
line:SetHeight(1)
end
end

local function makeCheck(parent, x, y, caption, get, set, tipText)
local cb = CreateFrame("CheckButton", nil, parent)
cb:SetPoint("LEFT", parent, "TOPLEFT", x, y)
cb:SetSize(16, 16)

--[2026-11-01 立体勾选框: 金属外框 + 内凹底 + 顶部高光/底部阴影，呈凹槽感]
local frame = cb:CreateTexture(nil, "BACKGROUND")
frame:SetAllPoints(cb)
frame:SetTexture(WHITE)
frame:SetVertexColor(0, 0, 0, 0.55)
local box = cb:CreateTexture(nil, "BORDER")
box:SetPoint("TOPLEFT", 1, -1)
box:SetPoint("BOTTOMRIGHT", -1, 1)
box:SetTexture(WHITE)
box:SetVertexColor(cv(C.checkOff))
local topHi = cb:CreateTexture(nil, "ARTWORK")
topHi:SetPoint("TOPLEFT", 2, -2)
topHi:SetPoint("TOPRIGHT", -2, -2)
topHi:SetHeight(1)
topHi:SetTexture(WHITE)
topHi:SetVertexColor(1, 1, 1, 0.3)
local botSh = cb:CreateTexture(nil, "ARTWORK")
botSh:SetPoint("BOTTOMLEFT", 2, 2)
botSh:SetPoint("BOTTOMRIGHT", -2, 2)
botSh:SetHeight(1)
botSh:SetTexture(WHITE)
botSh:SetVertexColor(0, 0, 0, 0.4)
local checkTex = cb:CreateTexture(nil, "OVERLAY")
checkTex:SetPoint("CENTER", cb, "CENTER", 0, 0)
--[2026-11-03 材质重制: 勾选标记改为浮雕对勾贴图(亮面+暗底), 仍由checkOn染色]
checkTex:SetSize(11, 11)
checkTex:SetTexture(TXC.TEX_CHECK)
checkTex:SetVertexColor(cv(C.checkOn))
checkTex:Hide()
cb:SetChecked(get())
local function refresh()
--[2026-11-03 细节: 勾选后内凹底铺一层薄荷青薄底纹(18%), 让"已开启"在远处也能一眼分辨;
-- 未勾选回到底色凹槽]
if cb:GetChecked() then
checkTex:Show()
box:SetVertexColor(cv(C.checkOn, 0.18))
else
checkTex:Hide()
box:SetVertexColor(cv(C.checkOff))
end
end
refresh()
--[2026-10-20 H5修复: checkTex显隐原只在refresh()内同步, 而refresh仅创建时与OnClick调用;
-- 恢复默认/syncUI/import三处外部SetChecked不触发refresh→勾选框视觉与实际值失同步.
-- 包装SetChecked使任何外部SetChecked自动同步checkTex; OnClick的自动切换由C侧完成不经Lua SetChecked, 无递归]
local origSetChecked = cb.SetChecked
cb.SetChecked = function(self, v)
origSetChecked(self, v)
refresh()
end
cb:SetScript("OnClick", function(self) set(self:GetChecked()); refresh() end)
local lbl = cb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(lbl)
lbl:SetPoint("LEFT", cb, "RIGHT", 6, 0)
lbl:SetJustifyH("LEFT") --[2026-11-01 修复标签在宽框内居中导致与勾选框分离，强制左对齐]
lbl:SetText(caption)
lbl:SetTextColor(cv(C.textHi))

local _lw = (x == COL1) and (COL2 - x - 6 - 16 - 4) or (CFG_W - x - 6 - 16 - 4)
lbl:SetWidth(math.max(60, _lw))
lbl:SetWordWrap(false)
if tipText then makeTip(cb, tipText) end
UI.skinAdd(function()
checkTex:SetVertexColor(cv(C.checkOn))
lbl:SetTextColor(cv(C.textHi))
refresh()
end)
cb:HookScript("OnEnter", function() box:SetVertexColor(cv(C.checkHover)); lbl:SetTextColor(1, 1, 1) end)
cb:HookScript("OnLeave", function() lbl:SetTextColor(cv(C.textHi)); refresh() end)
return cb, lbl, refresh
end

local function makeSlider(parent, x, y, min, max, step, get, set, tipText, fmt, reuse)
if reuse then
--[2026-10-11 v2.3 修复: relayout反复执行时复用已创建的滑块帧, 不再叠加新帧导致原地残留固定滑块]
local s = reuse
s:ClearAllPoints()
s:SetPoint("LEFT", parent, "TOPLEFT", x, y)
s:SetMinMaxValues(min, max)
s:SetValueStep(step)
s.hgdGet, s.hgdSet, s.hgdFmt = get, set, fmt
s:SetValue(s.hgdGet())
s.valueLabel:SetText(s.fmtv(s.hgdGet()))
if s.paintFill then s.paintFill() end
s:Show()
return s
end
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
track:SetHeight(4)
track:SetTexture(WHITE)
track:SetVertexColor(cv(C.track))

local thumb = s:CreateTexture(nil, "ARTWORK")
--[2026-11-03 材质重制: 滑条拇指改为菱形刻面贴图, 中间一道竖向凹槽, 比纯色方块更像实体滑动件]
thumb:SetWidth(10)
thumb:SetHeight(18)
thumb:SetTexture(TXC.TEX_THUMB)
thumb:SetVertexColor(cv(C.thumb))
s:SetThumbTexture(thumb)
s.thumb = thumb
--[2026-11-03 细节: 轨道已读值部分增加浅蓝进度填充, 宽度随当前值实时换算; 换肤时同步色相]
local fill = s:CreateTexture(nil, "BORDER")
fill:SetPoint("LEFT", track, "LEFT", 0, 0)
fill:SetHeight(4)
fill:SetTexture(WHITE)
fill:SetVertexColor(cv(C.accent, 0.55))
s.fill = fill
s.paintFill = function()
local minV, maxV = s:GetMinMaxValues()
local v = s:GetValue()
local pct = 0
if maxV and maxV > minV then pct = (v - minV) / (maxV - minV) end
if pct < 0 then pct = 0 elseif pct > 1 then pct = 1 end
fill:SetWidth(math.max(1, (s:GetWidth() - 4) * pct))
end
s.hgdGet, s.hgdSet, s.hgdFmt = get, set, fmt
s:SetValue(s.hgdGet())
s.paintFill()
local vt = s:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(vt)
vt:SetPoint("LEFT", s, "RIGHT", 6, 0)
vt:SetTextColor(cv(C.textHi))
s.valueLabel = vt
local function fmtv(v)
if s.hgdFmt then return s.hgdFmt(v) end
return string.format("%.2f", v)
end
s.fmtv = fmtv
vt:SetText(fmtv(s.hgdGet()))
s:EnableMouse(true)
s:SetScript("OnValueChanged", function(self, v)
s.hgdSet(v)
vt:SetText(fmtv(v))
if s.paintFill then s.paintFill() end
end)
if tipText then makeTip(s, tipText) end
UI.skinAdd(function()
track:SetVertexColor(cv(C.track))
thumb:SetVertexColor(cv(C.thumb))
fill:SetVertexColor(cv(C.accent, 0.55))
vt:SetTextColor(cv(C.textHi))
end)
s:HookScript("OnEnter", function() thumb:SetVertexColor(cv(C.thumbHover)) end)
s:HookScript("OnLeave", function() thumb:SetVertexColor(cv(C.thumb)) end)
return s
end

local function makeFlatButton(parent, text, w, h)
local b = CreateFrame("Button", nil, parent)
b:SetSize(w, h)
local bg = b:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints(b)
--[2026-11-03 材质重制: 按钮改用灰阶冲压铜牌贴图(双向倒角+蚀刻内框+拉丝), 顶点色随皮肤;
-- 原border是整面覆盖色, 会把浮雕糊平, 现降为16%薄纱只做冷银罩色]
bg:SetTexture(TXC.TEX_BTN)
bg:SetVertexColor(cv(C.btn))
local border = b:CreateTexture(nil, "BORDER")
border:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
border:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
border:SetTexture(WHITE)
border:SetVertexColor(cv(C.btnBd, 0.16))
--[2026-11-01 立体按钮: 顶部倒角高光 + 底部压暗线，模拟受光/投影]
local topHi = b:CreateTexture(nil, "ARTWORK")
topHi:SetPoint("TOPLEFT", 1, -1)
topHi:SetPoint("TOPRIGHT", -1, -1)
topHi:SetHeight(2)
topHi:SetTexture(WHITE)
topHi:SetVertexColor(1, 1, 1, 0.28)
local botSh = b:CreateTexture(nil, "ARTWORK")
botSh:SetPoint("BOTTOMLEFT", 1, 1)
botSh:SetPoint("BOTTOMRIGHT", -1, 1)
botSh:SetHeight(2)
botSh:SetTexture(WHITE)
botSh:SetVertexColor(0, 0, 0, 0.35)
local t = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(t)
t:SetAllPoints(b)
t:SetJustifyH("CENTER")
t:SetJustifyV("MIDDLE")
t:SetText(text)
t:SetTextColor(cv(C.textAccent))
--[2026-10-30 换肤: 按钮底/边/字全部走皮肤色板, 切换皮肤后设置界面所有按钮一起变]
UI.skinAdd(function()
bg:SetVertexColor(cv(C.btn))
border:SetVertexColor(cv(C.btnBd, 0.16))
t:SetTextColor(cv(C.textAccent))
end)
b:SetScript("OnEnter", function(self)
bg:SetVertexColor(cv(C.btnHover))
border:SetVertexColor(cv(C.btnBdHover, 0.22))
t:SetTextColor(cv(C.textHi))
end)
b:SetScript("OnLeave", function(self)
bg:SetVertexColor(cv(C.btn))
border:SetVertexColor(cv(C.btnBd, 0.16))
t:SetTextColor(cv(C.textAccent))
end)
b:SetScript("OnMouseDown", function(self)
bg:SetVertexColor(cv(C.btnDown))
border:SetVertexColor(cv(C.ready, 0.24))
--[2026-11-01 按压反馈: 隐藏顶部高光、文字下沉1px，模拟物理按下]
topHi:Hide()
t:ClearAllPoints()
t:SetPoint("CENTER", b, "CENTER", 0, -1)
end)
b:SetScript("OnMouseUp", function(self)
bg:SetVertexColor(cv(C.btnHover))
border:SetVertexColor(cv(C.btnBdHover, 0.22))
topHi:Show()
t:ClearAllPoints()
t:SetAllPoints(b)
end)
b.text = t
return b
end

local pageBasic, pageShow, pageDPS, pageHeal = pages[1], pages[2], pages[4], pages[5]
--[2026-10-21 4.2新增: 档案页(基本页下方扩展区)]
local pageProfile = pages[3]

--[2026-10-10 说明页: 使用说明]
local pageHelp = pages[6]
if false then --[2026-11-29 说明页已移除, 以下构建代码保留但不执行]
--[2026-10-20 修复说明页排版错乱: 说明书加入对拍/影子双跑章节后文本高约600px, 原固定275px
-- 预留下FontString按内容自动向下生长, 溢出面板底部压住致谢/声明区. 改为滚动区(复用导入弹窗
-- ScrollFrame+手写滚轮模式): 面板尺寸不变, 任意文本长度都在可视区内滚动, 不再溢出]
local helpScroll = CreateFrame("ScrollFrame", nil, pageHelp)
--[2026-11-01 右边距12→20(与COL1对称), 原来滚动区贴到右侧金属边框上]
helpScroll:SetSize(CFG_W - COL1 - 20, 275)
helpScroll:SetPoint("TOPLEFT", pageHelp, "TOPLEFT", COL1, -6)
local helpBg = helpScroll:CreateTexture(nil, "BACKGROUND")
helpBg:SetAllPoints(helpScroll); helpBg:SetTexture(WHITE); helpBg:SetVertexColor(cv(C.inset)) --[滚动区背景全不透明防透底]
local helpBd = helpScroll:CreateTexture(nil, "BORDER")
helpBd:SetPoint("TOPLEFT", helpScroll, "TOPLEFT", -1, 1)
helpBd:SetPoint("BOTTOMRIGHT", helpScroll, "BOTTOMRIGHT", 1, -1)
helpBd:SetTexture(WHITE); helpBd:SetVertexColor(cv(C.insetBd))
UI.skinAdd(function() helpBg:SetVertexColor(cv(C.inset)); helpBd:SetVertexColor(cv(C.insetBd)) end)
local helpChild = CreateFrame("Frame", nil, helpScroll)
helpChild:SetPoint("TOPLEFT", helpScroll, "TOPLEFT", 8, -6)
helpChild:SetWidth(CFG_W - COL1 - 36)
helpScroll:SetScrollChild(helpChild)
local helpText = helpChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
setSmall(helpText)
helpText:SetPoint("TOPLEFT", helpChild, "TOPLEFT", 0, 0)
helpText:SetWidth(helpChild:GetWidth())
helpText:SetJustifyH("LEFT")
helpText:SetJustifyV("TOP")
--[2026-11-01 说明文字右边溢出到金属边框: 原FontString未开自动换行, 长行直接顶到滚动区外.
-- 现开启按宽度自动换行(含无空格长串), 保证文字始终在滚动区内]
helpText:SetWordWrap(true)
helpText:SetNonSpaceWrap(true)
helpText:SetSpacing(3)
helpText:SetText(
"|cffffd100【打开设置】|r\n" ..
"输入 /hgd 或 /ly 打开本面板；各页签：基本/显示/输出/治疗/档案/工具/说明\n" ..
"|cffffd100【设置快捷键】|r\n" ..
"1. 基本页点「按键绑定1」或「按键绑定2」按钮\n" ..
"2. 屏幕变暗后按下你想用的键：\n" ..
"   - 键盘单键：如 F8、1、G、T\n" ..
"   - 组合键：ALT-1、SHIFT-F、CTRL-鼠标滚轮 等\n" ..
"   - 鼠标键：中键、侧键4、侧键5\n" ..
"3. 战斗中也可先按，脱战后自动生效\n" ..
"4. 键位2可设可不设：捕捉时按 ESC 清除键位2，点空白处取消\n" ..
"5. 战斗中按绑定的键 = 释放当前大图标推荐的技能\n" ..
"|cffffd100【移动/缩放图标】|r\n" ..
"- 直接鼠标左键拖拽大图标到任意位置\n" ..
"- 显示页「锁定位置」勾选后防止误拖\n" ..
"- 显示页滑条调缩放(0.5~3.0)和资源条轨道明暗\n" ..
"|cffffd100【图标含义】|r\n" ..
"大图标=当前推荐技能 | 小图标=下一推荐 | 变暗=冷却/不可用\n" ..
"|cffffd100【工具页】|r\n" ..
"- 「团队CD监视」勾选=团本显示队友关键技能冷却(窗口可拖动)\n" ..
"- 「提示音」勾选=斩杀/爆发/资源溢出时提醒(默认关)\n" ..
"- 「BOSS时间轴」「战斗复盘」=查看脱战后自动记录的战斗日志与评分\n" ..
"- 「自定义规则」=在指定场景把某技能插到内置APL之前\n" ..
"|cffffd100【档案页】|r\n" ..
"- 输入档案名点「保存」= 把当前全部设置存成一套方案(可存多套)\n" ..
"- 每套档案右侧「载入」/「删除」；「导出短码」生成一串配置码可分享\n" ..
"- 「导入短码」= 把他人分享的配置码粘贴进输入框后点按钮\n" ..
"|cffffd100【AOE/爆发开关】|r\n" ..
"输出页：\n" ..
"- 「禁用AOE」= 所有专精只打单体循环(团本防ADD)\n" ..
"- 每个爆发技能单独开关：全开=就绪自动放，全关=手动\n" ..
"- 种族爆发/主动饰品/爆发药水也可单独开关\n" ..
"|cffffd100【爆发策略(输出页顶部)】|r\n" ..
"- 「智能窗口」= 勾选条件全满足才开；等太久自动逐级降级(先放宽自身Buff，再放宽饰品)\n" ..
"- 「就绪即用」= 不管条件，CD好就进爆发序列\n" ..
"- 「只手动」= 爆发完全不自动，点「立即爆发」或 /hgd burst now 才放行\n" ..
"- 条件：团队嗜血/英勇、饰品触发或主动饰品就绪、自身关键Buff、避开BOSS免伤/转阶段\n" ..
"- 错峰释放：爆发技能不会一次性全开，按\"爆发间隔\"逐个放，避免连续几个GCD只用来开爆发\n" ..
"- 急速重叠保护：已有嗜血/英勇/冰脉等急速剩余超过5秒时，暂缓下一个急速类爆发，避免读条快于GCD\n" ..
"- 命令：/hgd burst 看当前状态；/hgd burst smart|eager|manual 切模式\n" ..
"|cffffd100【治疗辅助】|r\n" ..
"治疗页：各辅助技能(减伤/驱散/回蓝)单独开关，可设血量阈值\n" ..
"|cffffd100【木桩判定】|r\n" ..
"83级以上木桩按BOSS处理，启用完整BOSS循环\n" ..
"|cffffd100【恢复默认】|r\n" ..
"显示页「恢复默认设置」= 重置大小/资源条轨道/边框/图标显示/锁定/键位；\n" ..
"彻底重置：删除 WTF\\Account\\账号\\SavedVariables\\HuaGuDuo.lua\n" ..
"|cffffd100【对拍：推荐与实际施放是否一致】|r\n" ..
"木桩或BOSS正常输出1分钟后输入 /hgd detect\n" ..
"- 逐条列出最近15次「实际施放 vs 当时推荐」并自动研判\n" ..
"- 出现「错位/命令被吞」行 = 异常，请把全文复制反馈\n" ..
"|cffffd100【影子双跑：与外部版本对拍】|r\n" ..
"前提：同时加载本插件与对标的外部图标(同专精)，两边图标都显示\n" ..
"1. /hgd shadow start 开始双跑(可不加参数自动匹配对标区域)\n" ..
"2. 正常打怪3~5分钟(木桩/BOSS均可)\n" ..
"3. /hgd shadow stop 停止并生成报告；/hgd shadow report 重看\n" ..
"- 报告含一致率/分歧技能对/分歧时刻状态快照，请全文复制反馈\n" ..
"|cffffd100【问题反馈】|r\n" ..
"请依次输入并复制聊天框输出：/hgd env(环境) /hgd diag(专精)\n" ..
"/hgd status(实时状态) /hgd detect(对拍) + 影子双跑报告(如有)"
)
--[官方ScrollTemplates.lua:325同款模式: 文本设置后按实际串高撑起滚动子框架, +12为底部留白]
helpChild:SetHeight(helpText:GetStringHeight() + 12)
helpScroll:SetScript("OnMouseWheel", function(self, delta)
local cur = self:GetVerticalScroll()
local max = self:GetVerticalScrollRange()
self:SetVerticalScroll(math.max(0, math.min(max, cur - delta * 40)))
end)
--[2026-11-01 说明页下部留白过多: 滚动区原固定275px, 切到说明页时下方空出一大块背景.
-- 现随窗口高度自适应: 顶部距页签栏固定, 底部留36px避开金属下边框. 说明页不显示免责声明/作者/诊断行, 无需为其让位]
UI.fitHelpScroll = function()
local h = (cfg:GetHeight() or 640) - (-PAGE_Y) - 6 - 36
helpScroll:SetHeight(math.max(240, h))
end
UI.fitHelpScroll()
end --[说明页构建结束]

--[2026-10-30 新增功能入口: 团队CD监视/战斗时间轴/战斗复盘/自定义规则/提示音此前只有斜杠命令
-- (/hgd raidcd|timeline|report|rules|sound), 用户无从发现. 新增"工具"页签, 全部给勾选框/按钮]
if false then --[2026-11-29 工具页已移除, 以下构建代码保留但不执行]
local pageTool = pages[7]
--[2026-10-30 工具页改为"列表 + 内嵌子页": 原点击按钮弹独立窗口(DIALOG层), 与主面板重叠且窗口半透明时
-- 下方游戏文本穿透. 现工具主机(toolHost)与工具列表(toolList)都在工具页内, 顶部留一条"返回工具箱"栏,
-- 时间轴/复盘/自定义规则直接嵌进 toolHost, 不再创建任何独立窗口]
local toolList = CreateFrame("Frame", nil, pageTool)
toolList:SetPoint("TOPLEFT", pageTool, "TOPLEFT", 0, 0)
toolList:SetSize(CFG_W, 150)
local toolHost = CreateFrame("Frame", nil, pageTool)
toolHost:SetPoint("TOPLEFT", pageTool, "TOPLEFT", 0, 0)
toolHost:SetSize(CFG_W, 150)
toolHost:Hide()
local backBtn = makeFlatButton(toolHost, "← 返回工具箱", 96, 20)
backBtn:SetPoint("TOPLEFT", toolHost, "TOPLEFT", COL1, -3)
backBtn:SetScript("OnClick", function() if UI.showToolList then UI.showToolList() end end)
makeTip(backBtn, "返回工具列表: 团队CD/提示音/BOSS时间轴/战斗复盘/自定义规则")
local toolSec = makeHeader(toolList, "辅助面板")
toolSec(-8)
local ty = -34
UI._raidCDCb = makeCheck(toolList, COL1, ty, "团队CD监视",
function() return (_G.HuaGuDuoDB and _G.HuaGuDuoDB.raidCD and _G.HuaGuDuoDB.raidCD.enabled) and true or false end,
function(v)
local CD = HuaGuDuo.CDTimeline
local gd = _G.HuaGuDuoDB or {}
gd.raidCD = gd.raidCD or {}
if CD and CD.setRaidCDEnabled then CD.setRaidCDEnabled(v) else gd.raidCD.enabled = v end
end, "团本中显示队友关键技能(打断/嗜血/战复等)剩余冷却, 窗口可拖动")
UI._sndCb = makeCheck(toolList, COL2, ty, "提示音",
function() return (_G.HuaGuDuoDB and _G.HuaGuDuoDB.sounds and _G.HuaGuDuoDB.sounds.enabled) and true or false end,
function(v)
local gd = _G.HuaGuDuoDB or {}
gd.sounds = gd.sounds or {}
gd.sounds.enabled = v
end, "斩杀(目标≤35%)/爆发就绪/资源溢出时播放提示音, 默认关闭")
ty = ty - 30
--[2026-11-15 TBC保留: 自动找背辅助开关(时光服4.5已下线该模块)]
behindFinderCb, _, behindFinderRefresh = makeCheck(toolList, COL1, ty, "自动找背辅助", function() return db.behindFinderEnabled end, function(v)
db.behindFinderEnabled = v
end, "开启后主面板上方显示方向指示, 提示你向左/向右/大绕圈到BOSS背面(近战背位输出时辅助走位). 关闭后隐藏提示")
stateResync[#stateResync + 1] = behindFinderRefresh
--[2026-11-04 新增: BOSS机制停手图形开关, 与HGD_Mechanism.lua的db.config.bossMechanism对接(默认开启, 显式false才关闭)]
local mechCb, _, mechRefresh = makeCheck(toolList, COL2, ty, "BOSS机制停手", function()
local gd = _G.HuaGuDuoDB; local c = gd and gd.config
return not (c and c.bossMechanism == false)
end, function(v)
local gd = _G.HuaGuDuoDB or {}
gd.config = gd.config or {}
gd.config.bossMechanism = v
end, "开启后检测到BOSS高危机制(无合法输出窗口/动作被无效化)时自动熄灭或抑制当次推荐, 默认开启. 诊断见 /hgd mech")
stateResync[#stateResync + 1] = mechRefresh
local toolHint = toolList:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(toolHint)
toolHint:SetPoint("LEFT", toolList, "TOPLEFT", COL1, ty)
toolHint:SetWidth(CFG_W - COL1 - 20)
toolHint:SetJustifyH("LEFT")
toolHint:SetText("团队CD: 团本监控队友关键技能; 提示音: 推荐变化时提醒(可在下方子页查看记录)")
toolHint:SetTextColor(cv(C.textMid))
UI.skinAdd(function() toolHint:SetTextColor(cv(C.textMid)) end)
ty = ty - 34
local tlBtn = makeFlatButton(toolList, "BOSS时间轴", 84, 20)
tlBtn:SetPoint("LEFT", toolList, "TOPLEFT", COL1, ty)
tlBtn:SetScript("OnClick", function()
if UI.openToolPage then UI.openToolPage("timeline") else print("花咕朵: 时间轴模块未加载") end
end)
makeTip(tlBtn, "在本页查看最近的BOSS战记录: 每次推荐/预读/打断/施成的完整时间线")
local rpBtn = makeFlatButton(toolList, "战斗复盘", 84, 20)
rpBtn:SetPoint("LEFT", toolList, "TOPLEFT", COL1 + 92, ty)
rpBtn:SetScript("OnClick", function()
if UI.openToolPage then UI.openToolPage("report") else print("花咕朵: 复盘模块未加载") end
end)
makeTip(rpBtn, "在本页按场次统计有效施法/最长空窗/切换频率/抖动并给出0-100评分与改进建议")
local ruleBtn = makeFlatButton(toolList, "自定义规则", 84, 20)
ruleBtn:SetPoint("LEFT", toolList, "TOPLEFT", COL1 + 184, ty)
ruleBtn:SetScript("OnClick", function()
if UI.openToolPage then UI.openToolPage("rules") else print("花咕朵: 规则模块未加载") end
end)
makeTip(ruleBtn, "在某个场景(始终/斩杀/AOE/资源溢出)把指定技能插到内置APL之前; 不加规则则完全走内置APL")
ty = ty - 26
local toolHint2 = toolList:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(toolHint2)
toolHint2:SetPoint("LEFT", toolList, "TOPLEFT", COL1, ty)
toolHint2:SetWidth(CFG_W - COL1 - 20)
toolHint2:SetJustifyH("LEFT")
toolHint2:SetText("时间轴/复盘基于脱战后自动记录的战斗日志(最多保留10场); 自定义规则不改变施法链路")
toolHint2:SetTextColor(cv(C.textMid))
UI.skinAdd(function() toolHint2:SetTextColor(cv(C.textMid)) end)
pageTool:SetSize(CFG_W, 150)
stateResync[#stateResync + 1] = function()
if UI._raidCDCb then UI._raidCDCb:SetChecked((_G.HuaGuDuoDB and _G.HuaGuDuoDB.raidCD and _G.HuaGuDuoDB.raidCD.enabled) and true or false) end
if UI._sndCb then UI._sndCb:SetChecked((_G.HuaGuDuoDB and _G.HuaGuDuoDB.sounds and _G.HuaGuDuoDB.sounds.enabled) and true or false) end
end

--[2026-10-30 回到工具列表: 收起内嵌子页并恢复工具页基准高度]
UI.showToolList = function()
if not toolList then return end
local CD = HuaGuDuo.CDTimeline
if CD then
if CD.closeTimeline then pcall(CD.closeTimeline) end
if CD.closeReport then pcall(CD.closeReport) end
end
local AE = HuaGuDuo.APLEditor
if AE and AE.close then pcall(AE.close) end
toolHost:Hide()
toolList:Show()
pages[7]:SetSize(CFG_W, 150)
if unifyPanelHeight then unifyPanelHeight() end
if clampCfg then clampCfg() end
end

--[2026-10-30 打开工具子页: 主面板内嵌, 不弹新窗口; 子页高度=内容高度+返回栏28px.
-- 内部实现(_toolOpen)在buildConfig里, 文件末尾的UI.openToolPage负责先ensureConfig再调用]
UI._toolOpen = function(key)
cfg:Show()
showPage(6)
local CD = HuaGuDuo.CDTimeline
local AE = HuaGuDuo.APLEditor
local h
toolList:Hide()
toolHost:Show()
if key == "timeline" and CD and CD.openTimeline then
if CD.closeReport then pcall(CD.closeReport) end
if AE and AE.close then pcall(AE.close) end
CD.openTimeline(toolHost)
h = 300
elseif key == "report" and CD and CD.openReport then
if CD.closeTimeline then pcall(CD.closeTimeline) end
if AE and AE.close then pcall(AE.close) end
CD.openReport(toolHost)
h = 340
elseif key == "rules" and AE and AE.open then
if CD and CD.closeTimeline then pcall(CD.closeTimeline) end
if CD and CD.closeReport then pcall(CD.closeReport) end
AE.open(toolHost)
h = 392
else
print("花咕朵: 工具模块未加载")
if UI.showToolList then UI.showToolList() end
return
end
local ph = h + 28
toolHost:SetSize(CFG_W, ph)
pages[7]:SetSize(CFG_W, ph)
if unifyPanelHeight then unifyPanelHeight() end
if clampCfg then clampCfg() end
end
end

local y = -8
local enableLbl, enableRefresh
enableCb, enableLbl, enableRefresh = makeCheck(pageBasic, COL1, y, "启用插件", function() return db.enabled end, function(v)
db.enabled = v
if Executor.setEnabled then Executor.setEnabled(v) end
end, "开启/关闭整个循环提示功能")
stateResync[#stateResync + 1] = enableRefresh
--[2026-11-29 提示音勾选框从已移除的工具页迁移至基本页: 功能完好(Executor按db.sounds播放), 保留GUI入口]
local sndCb, _, sndRefresh = makeCheck(pageBasic, COL2, y, "提示音", function() return db.sounds and db.sounds.enabled end, function(v)
db.sounds = db.sounds or {}
db.sounds.enabled = v
end, "斩杀/爆发/资源溢出时播放提示音; 也可用 /hgd sound on|off")
stateResync[#stateResync + 1] = sndRefresh
UI._sndCb = sndCb
--[2026-11-01 布局优化: 三个绑定按钮移到独立一行，统一145x22，横向等宽排列，减少竖向占用]
local bindRowY = y - 30
bindBtn = makeFlatButton(pageBasic, "按键绑定1: " .. tostring(db.keybind or "F8"), 162, 22)
bindBtn:SetPoint("LEFT", pageBasic, "TOPLEFT", COL1, bindRowY)
makeTip(bindBtn, "点击后按下要使用的按键(如 F8/1/ALT-1). 战斗中可记录, 脱战自动生效")
bindBtn2 = makeFlatButton(pageBasic, "按键绑定2: " .. tostring(db.keybind2 or "未设置"), 162, 22)
bindBtn2:SetPoint("TOPLEFT", bindBtn, "TOPRIGHT", 6, 0)
makeTip(bindBtn2, "第二按键(可选): 与键位1等效, 按下任意一个都触发推荐施法. 捕捉时按ESC清除键位2, 点空白取消")
bindBtn3 = makeFlatButton(pageBasic, "切换APL: " .. tostring(db.keybindCycle or "未设置"), 162, 22)
bindBtn3:SetPoint("TOPLEFT", bindBtn2, "TOPRIGHT", 6, 0)
makeTip(bindBtn3, "切换APL方案键(可选): 按下在当前专精的内置/导入方案间循环切换. 捕捉时按ESC清除, 点空白取消")

local captureTarget = 1 -- 1=键位1, 2=键位2, 3=切换APL键
local capframe = CreateFrame("Button", nil, cfg)
capframe:SetAllPoints(UIParent)
--[2026-11-04 修复: 捕捉层strata原HIGH低于设置面板DIALOG, 捕捉期间点击面板区域不取消且误触下方控件;
-- 提升strata+frameLevel并补半透明遮罩(历史修复项回归), 捕捉态清晰可见、点任意处可取消]
capframe:SetFrameStrata("FULLSCREEN_DIALOG")
capframe:SetFrameLevel(500)
local capMask = capframe:CreateTexture(nil, "BACKGROUND")
capMask:SetAllPoints()
capMask:SetTexture(WHITE)
capMask:SetVertexColor(0, 0, 0, 0.35)
capframe:EnableMouse(true)
capframe:EnableMouseWheel(true)
deferKeyboardEnable(capframe, false)
capframe:Hide()
local mouseBindMap = {
MiddleButton = "BUTTON3",
Button4 = "BUTTON4",
Button5 = "BUTTON5",
}
local function applyBind(combo)
capframe:Hide()
if not combo then return end
if captureTarget == 3 then
db.keybindCycle = combo
bindBtn3.text:SetText("切换APL: " .. combo)
if Executor and Executor.setKeybindCycle then
Executor.setKeybindCycle(combo)
end
elseif captureTarget == 2 then
db.keybind2 = combo
bindBtn2.text:SetText("按键绑定2: " .. combo)
if Executor and Executor.setKeybind2 then
Executor.setKeybind2(combo)
end
else
db.keybind = combo
bindBtn.text:SetText("按键绑定1: " .. combo)
if Executor and Executor.setKeybind then
Executor.setKeybind(combo)
end
end
print("花咕朵: 已绑定" .. (captureTarget == 3 and "切换APL键" or "按键" .. tostring(captureTarget)) .. " = " .. combo)
end
local function modsPrefix()
local mods = ""
if IsAltKeyDown() then mods = "ALT-" end
if IsControlKeyDown() then mods = mods .. "CTRL-" end
if IsShiftKeyDown() then mods = mods .. "SHIFT-" end
return mods
end
bindBtn:SetScript("OnClick", function()
captureTarget = 1
capframe:Show()
print("花咕朵: 请按下键位1要绑定的按键/滚轮/侧键 (点空白取消)")
end)
bindBtn2:SetScript("OnClick", function()
captureTarget = 2
capframe:Show()
print("花咕朵: 请按下键位2要绑定的按键/滚轮/侧键 (ESC清除键位2, 点空白取消)")
end)
bindBtn3:SetScript("OnClick", function()
captureTarget = 3
capframe:Show()
print("花咕朵: 请按下切换APL要绑定的按键/滚轮/侧键 (ESC清除, 点空白取消)")
end)

capframe:SetScript("OnKeyDown", function(self, key)
if key == "ESCAPE" then
if captureTarget == 3 then
db.keybindCycle = nil
bindBtn3.text:SetText("切换APL: 未设置")
if Executor and Executor.setKeybindCycle then Executor.setKeybindCycle(nil) end
capframe:Hide()
print("花咕朵: 切换APL键位已清除")
elseif captureTarget == 2 then
db.keybind2 = nil
bindBtn2.text:SetText("按键绑定2: 未设置")
if Executor and Executor.setKeybind2 then Executor.setKeybind2(nil) end
capframe:Hide()
print("花咕朵: 键位2已清除")
else
applyBind(nil)
print("花咕朵: 已取消绑定")
end
return
end
--[2026-10-20 M4修复: 单按修饰键时IsShift/Ctrl/AltKeyDown亦为真, modsPrefix会拼出"SHIFT-LSHIFT"
-- 等非法绑定串(修饰键本身不可作为绑定键, SetOverrideBindingClick静默失败表现为"绑定没保存").
-- 直接忽略纯修饰键, 等待后续真正按键]
if key == "LSHIFT" or key == "RSHIFT" or key == "LCTRL" or key == "RCTRL" or key == "LALT" or key == "RALT" then
return
end
applyBind(modsPrefix() .. key)
end)
capframe:SetScript("OnMouseDown", function(self, button)

if button ~= "LeftButton" and button ~= "RightButton" then return end
applyBind(nil)
print("花咕朵: 已取消绑定(请用滚轮上/下、侧键或中键)")
end)
capframe:SetScript("OnMouseWheel", function(self, delta)
applyBind(modsPrefix() .. (delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN"))
end)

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

local y = y - 68 --[2026-11-01 三按钮改横向独立一行，占位由92缩减为68]
local statusLbl = pageBasic:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(statusLbl)
statusLbl:SetPoint("LEFT", pageBasic, "TOPLEFT", COL1, y)
statusLbl:SetTextColor(cv(C.textMid))
statusLbl:SetText("当前专精: --")
--[2026-11-04 分区重排: 禁用AOE→输出页]
updateStatusText = function()
local spec = (HuaGuDuo.APLLoader and HuaGuDuo.APLLoader.GetSpecName and HuaGuDuo.APLLoader.GetSpecName()) or "--"
--[2026-11-03 细节: 专精名用当前皮肤的薄荷青描色, 与标签文字分层; 色值实时取自C表, 换肤同步]
local c = C.success or C.accent
local col = string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
statusLbl:SetText("当前专精: " .. col .. tostring(spec) .. "|r")
end
UI.skinAdd(function() if updateStatusText then updateStatusText() end end)

--[2026-10-14 外部APL导入: do块隔离本节locals, 避免主chunk突破200局部变量上限(updateStatusText/stateResync/UI均为外层upvalue, 赋值与回调不受影响)]
do
--[2026-10-14 外部APL导入: 基本页"APL方案"行——当前专精方案下拉 + 导入/删除/查看按钮]
-- 数据源=HuaGuDuo.APLImporter(注册表在APL_Importer.lua); 下拉为自绘弹层, 不用UIDropDownMenu避免污染
y = y - 28
local aplRowLbl = pageBasic:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(aplRowLbl)
aplRowLbl:SetPoint("LEFT", pageBasic, "TOPLEFT", COL1, y)
aplRowLbl:SetTextColor(cv(C.textAccent))
aplRowLbl:SetText("APL方案")
local aplDropBtn = makeFlatButton(pageBasic, "--", 186, 20)
aplDropBtn:SetPoint("LEFT", pageBasic, "TOPLEFT", COL1 + 50, y)
local aplImportBtn = makeFlatButton(pageBasic, "导入", 44, 20)
aplImportBtn:SetPoint("LEFT", pageBasic, "TOPLEFT", COL1 + 240, y)
local aplDeleteBtn = makeFlatButton(pageBasic, "删除", 44, 20)
aplDeleteBtn:SetPoint("LEFT", pageBasic, "TOPLEFT", COL1 + 288, y)
local aplViewBtn = makeFlatButton(pageBasic, "查看", 44, 20)
aplViewBtn:SetPoint("LEFT", pageBasic, "TOPLEFT", COL1 + 336, y)
makeTip(aplDropBtn, "当前专精的APL方案(内置1套+导入N套), 点击展开选择. 导入APL与内置共用同一已验证施放链")
makeTip(aplImportBtn, "粘贴导入外部APL文本(需为 return apl 表格式). 同id重复导入=替换更新")
makeTip(aplDeleteBtn, "删除当前选中的导入方案(内置方案不可删除), 删除后自动回落内置方案")
makeTip(aplViewBtn, "查看当前选中方案的来源与文本内容")

--[2026-11-04 分区重排: 目标模式 + 锁定位置 从显示页移到基本页]
y = y - 32
local modeLbl = pageBasic:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(modeLbl)
modeLbl:SetPoint("LEFT", pageBasic, "TOPLEFT", COL1, y)
modeLbl:SetText("目标模式")
local modeBtnShow = makeFlatButton(pageBasic, "--", 60, 20)
modeBtnShow:SetPoint("LEFT", pageBasic, "TOPLEFT", COL2, y)
local modeLabels = { single = "单体", aoe = "AOE", smart = "智能" }
updateModeShow = function()
local m = db.targetMode or "smart"
modeBtnShow.text:SetText(modeLabels[m] or "智能")
end
modeBtnShow:SetScript("OnClick", function()
local cur = db.targetMode or "smart"
if cur == "smart" then db.targetMode = "single"
elseif cur == "single" then db.targetMode = "aoe"
else db.targetMode = "smart" end
updateModeShow()
if updateModeBtn then updateModeBtn() end
end)
makeTip(modeBtnShow, "单体=只打单体循环; AOE=只打多目标; 智能=按实际目标数自动判断(默认)")
updateModeShow()

y = y - 32
local lockRefresh
lockCb, _, lockRefresh = makeCheck(pageBasic, COL1, y, "锁定位置", function() return db.lockPos end, function(v) db.lockPos = v end, "锁定后主面板不可拖动(防误拖移位). 取消勾选即可重新拖动, 战斗中自动禁止拖动")
stateResync[#stateResync + 1] = lockRefresh
--[2026-11-29 BOSS机制停手勾选框从已移除的工具页迁移至基本页(锁定行右侧): 功能完好
-- (Executor调用Mechanism.Override抑制推荐), 保留GUI入口; 控件引用挂UI._mechCb供syncUI回填]
local mechCb, _, mechRefresh = makeCheck(pageBasic, COL2, y, "BOSS机制停手", function()
return not (db.config and db.config.bossMechanism == false)
end, function(v)
db.config = db.config or {}
db.config.bossMechanism = v
end, "开启后检测到BOSS高危机制(无合法输出窗口/动作被无效化)时自动熄灭或抑制当次推荐, 默认开启. 诊断见 /hgd mech")
stateResync[#stateResync + 1] = mechRefresh
UI._mechCb = mechCb

if false then --[2026-11-29 档案页已移除, 以下构建代码保留但不执行]
--[2026-10-21 4.2新增: 档案页内容(pages[3])——多配置档案管理, 与基本页/显示页并列]
local profileY = -8
local profileTitle = pageProfile:CreateFontString(nil, "OVERLAY", "GameFontNormal")
setSmall(profileTitle)
profileTitle:SetPoint("LEFT", pageProfile, "TOPLEFT", COL1, profileY)
profileTitle:SetText("配置档案")
profileTitle:SetTextColor(cv(C.textAccent))
local profileDesc = pageProfile:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(profileDesc)
profileDesc:SetPoint("LEFT", pageProfile, "TOPLEFT", COL1, profileY - 18)
profileDesc:SetText("保存/切换不同场景的配置方案")
profileDesc:SetTextColor(cv(C.textMid))

profileY = profileY - 42
local profileNameEdit = CreateFrame("EditBox", nil, pageProfile)
profileNameEdit:SetSize(160, 20)
profileNameEdit:SetPoint("LEFT", pageProfile, "TOPLEFT", COL1, profileY)
profileNameEdit:SetAutoFocus(false)
profileNameEdit:SetFontObject(GameFontNormalSmall)
profileNameEdit:SetTextInsets(6, 6, 0, 0)
profileNameEdit:SetMaxLetters(30)
local pneBg = profileNameEdit:CreateTexture(nil, "BACKGROUND")
pneBg:SetAllPoints(); pneBg:SetTexture(WHITE); pneBg:SetVertexColor(cv(C.inset))
local pneBd = profileNameEdit:CreateTexture(nil, "BORDER")
pneBd:SetPoint("TOPLEFT", profileNameEdit, "TOPLEFT", -1, 1)
pneBd:SetPoint("BOTTOMRIGHT", profileNameEdit, "BOTTOMRIGHT", 1, -1)
pneBd:SetTexture(WHITE); pneBd:SetVertexColor(cv(C.insetBd))
UI.skinAdd(function() pneBg:SetVertexColor(cv(C.inset)); pneBd:SetVertexColor(cv(C.insetBd)) end)
profileNameEdit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

local profileSaveBtn = makeFlatButton(pageProfile, "保存", 52, 20)
profileSaveBtn:SetPoint("LEFT", pageProfile, "TOPLEFT", COL1 + 166, profileY)
makeTip(profileSaveBtn, "将当前所有设置保存为指定名称的档案")
profileSaveBtn:SetScript("OnClick", function()
local name = profileNameEdit:GetText()
if not name or name == "" then print("花咕朵[档案] 请输入档案名") return end
local P = HuaGuDuo.Profiles
if not P then print("花咕朵[档案] Profiles模块未加载") return end
local ok, err = P.save(name)
if ok then
print("花咕朵[档案] 已保存: " .. name)
profileNameEdit:SetText("")
if refreshProfileList then refreshProfileList() end
else
print("花咕朵[档案] 保存失败: " .. tostring(err))
end
end)

--[2026-10-30 短码共享上移: 原放在档案列表下方且位置在构建期写死, 档案条数增加后按钮与列表行
-- 互相压盖; 现固定在保存行下方, 列表在其下方向下展开, 页高按条数增长.
-- 本段局部收进do块(buildConfig主chunk已接近200局部上限), profileY为外层upvalue可正常推进]
profileY = profileY - 28
do
local shareTitle = pageProfile:CreateFontString(nil, "OVERLAY", "GameFontNormal")
setSmall(shareTitle)
shareTitle:SetPoint("LEFT", pageProfile, "TOPLEFT", COL1, profileY)
shareTitle:SetText("短码共享")
shareTitle:SetTextColor(cv(C.textAccent))
local shareY = profileY - 22
local codeEdit = CreateFrame("EditBox", nil, pageProfile)
codeEdit:SetSize(200, 20)
codeEdit:SetPoint("LEFT", pageProfile, "TOPLEFT", COL1, shareY)
codeEdit:SetAutoFocus(false)
codeEdit:SetFontObject(GameFontNormalSmall)
codeEdit:SetTextInsets(6, 6, 0, 0)
codeEdit:SetMaxLetters(400)
local ceBg = codeEdit:CreateTexture(nil, "BACKGROUND")
ceBg:SetAllPoints(); ceBg:SetTexture(WHITE); ceBg:SetVertexColor(cv(C.inset))
local ceBd = codeEdit:CreateTexture(nil, "BORDER")
ceBd:SetPoint("TOPLEFT", codeEdit, "TOPLEFT", -1, 1)
ceBd:SetPoint("BOTTOMRIGHT", codeEdit, "BOTTOMRIGHT", 1, -1)
ceBd:SetTexture(WHITE); ceBd:SetVertexColor(cv(C.insetBd))
UI.skinAdd(function() ceBg:SetVertexColor(cv(C.inset)); ceBd:SetVertexColor(cv(C.insetBd)) end)
codeEdit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
local shareExportBtn = makeFlatButton(pageProfile, "导出短码", 74, 20)
shareExportBtn:SetPoint("LEFT", pageProfile, "TOPLEFT", COL1 + 206, shareY)
makeTip(shareExportBtn, "把当前全部设置编码为短码并填入左侧输入框, Ctrl+C 复制后可分享给他人")
shareExportBtn:SetScript("OnClick", function()
local P = HuaGuDuo.Profiles
if not P then print("花咕朵[短码] Profiles模块未加载") return end
local code, err = P.encode()
if code then
codeEdit:SetText(code)
codeEdit:HighlightText()
codeEdit:SetFocus()
print("花咕朵[短码] 已生成并填入输入框, Ctrl+C 复制")
else
print("花咕朵[短码] 导出失败: " .. tostring(err))
end
end)
local shareImportBtn = makeFlatButton(pageProfile, "导入短码", 74, 20)
shareImportBtn:SetPoint("LEFT", pageProfile, "TOPLEFT", COL1 + 284, shareY)
makeTip(shareImportBtn, "把他人分享的短码粘贴到左侧输入框, 点此按钮直接导入(无需命令)")
shareImportBtn:SetScript("OnClick", function()
local P = HuaGuDuo.Profiles
if not P then print("花咕朵[短码] Profiles模块未加载") return end
local code = codeEdit:GetText() or ""
code = code:gsub("%s+", "")
if code == "" then print("花咕朵[短码] 请先把短码粘贴到输入框") return end
local ok, err = P.apply(code)
if ok then
print("花咕朵[短码] 导入成功, 已即时生效")
if UI.applyRuntimeConfig then UI.applyRuntimeConfig() elseif UI.applySkin then UI.applySkin() end
--[2026-11-04 修复: 短码导入后补syncUI(true)全量回填显示/输出页勾选与滑块, 原仅applyRuntimeConfig+stateResync(7项)导致视觉与实际配置不一致]
if syncUI then pcall(syncUI, true) end
if refreshProfileList then refreshProfileList() end
for _, f in ipairs(stateResync) do if type(f) == "function" then pcall(f) end end
codeEdit:SetText("")
else
print("花咕朵[短码] 导入失败: " .. tostring(err))
end
end)
local profileListLbl = pageProfile:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(profileListLbl)
profileListLbl:SetPoint("LEFT", pageProfile, "TOPLEFT", COL1, profileY - 46)
profileListLbl:SetText("已有档案")
profileListLbl:SetTextColor(cv(C.textMid))
profileY = profileY - 68
end
local profileRows = {}
refreshProfileList = function()
local P = HuaGuDuo.Profiles
if not P then return end
local list = P.list()
for _, r in ipairs(profileRows) do r:Hide() end
profileRows = {}
local d = P.getDB()
for i, name in ipairs(list) do
local row = CreateFrame("Frame", nil, pageProfile)
row:SetSize(CFG_W - COL1 - 12, 20)
row:SetPoint("LEFT", pageProfile, "TOPLEFT", COL1, profileY - (i - 1) * 24)
local rowBg = row:CreateTexture(nil, "BACKGROUND")
rowBg:SetAllPoints(); rowBg:SetTexture(WHITE)
rowBg:SetVertexColor(cv(C.row))
UI.skinAdd(function() rowBg:SetVertexColor(cv(C.row)) end)
local rowName = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(rowName)
rowName:SetPoint("LEFT", row, "LEFT", 6, 0)
rowName:SetText(name)
if d.activeProfile == name then rowName:SetTextColor(cv(C.accent)) end
local loadBtn = makeFlatButton(row, "载入", 40, 18)
loadBtn:SetPoint("RIGHT", row, "RIGHT", -88, 0)
loadBtn:SetScript("OnClick", function()
local ok, err = P.load(name)
if ok then
print("花咕朵[档案] 已载入: " .. name)
--[2026-10-30 载入即生效: 原只刷皮肤, 键位/爆发开关/目标模式要/reload才生效]
if UI.applyRuntimeConfig then UI.applyRuntimeConfig() elseif UI.applySkin then UI.applySkin() end
--[2026-11-04 修复: 档案载入后补syncUI(true)全量回填显示/输出页勾选与滑块, 原路径不含显示页控件同步]
if syncUI then pcall(syncUI, true) end
if updateModeBtn then updateModeBtn() end
if updateModeShow then updateModeShow() end
refreshProfileList()
else
print("花咕朵[档案] 载入失败: " .. tostring(err))
end
end)
local delBtn = makeFlatButton(row, "删除", 40, 18)
delBtn:SetPoint("RIGHT", row, "RIGHT", -44, 0)
delBtn:SetScript("OnClick", function()
local ok, err = P.delete(name)
if ok then
print("花咕朵[档案] 已删除: " .. name)
refreshProfileList()
else
print("花咕朵[档案] 删除失败: " .. tostring(err))
end
end)
profileRows[i] = row
end
pages[3]:SetSize(CFG_W, 150 + #list * 24)
TXC.PAGE_FULL_H[3] = (-PAGE_Y) + 150 + #list * 24 + 24
if unifyPanelHeight then unifyPanelHeight() end
end
stateResync[#stateResync + 1] = refreshProfileList
end --[档案页构建结束]

--[2026-10-30 短码共享已上移至保存行下方, 原底部重复控件删除(避免与档案列表互相压盖)]

-- APL方案下拉弹层(自绘, 挂在cfg上, DIALOG层级浮于面板之上)
local aplDropPop = CreateFrame("Frame", nil, cfg)
aplDropPop:SetFrameStrata("DIALOG")
aplDropPop:EnableMouse(true)
aplDropPop:Hide()
local aplPopBg = aplDropPop:CreateTexture(nil, "BACKGROUND")
aplPopBg:SetAllPoints(aplDropPop)
aplPopBg:SetTexture(WHITE)
aplPopBg:SetVertexColor(cv(C.popBg))
UI.skinAdd(function() aplPopBg:SetVertexColor(cv(C.popBg)) end)
local aplPopBd = aplDropPop:CreateTexture(nil, "BORDER")
aplPopBd:SetPoint("TOPLEFT", aplDropPop, "TOPLEFT", -1, 1)
aplPopBd:SetPoint("BOTTOMRIGHT", aplDropPop, "BOTTOMRIGHT", 1, -1)
aplPopBd:SetTexture(WHITE)
aplPopBd:SetVertexColor(cv(C.insetBd))
UI.skinAdd(function() aplPopBd:SetVertexColor(cv(C.insetBd)) end)
local aplPopRows = {}
cfg:HookScript("OnHide", function() aplDropPop:Hide() end)

local refreshAPLRow -- 前置声明(导入弹窗确认后回调刷新)
local function buildAPLPopRows()
for _, r in ipairs(aplPopRows) do r:Hide() end
local IM = HuaGuDuo.APLImporter
if not IM then return end
local key = IM.getCurrentSpecKey and IM.getCurrentSpecKey()
if not key then return end
local list = IM.getProfiles(key)
local selId = IM.getSelectedId(key)
local ROW_H = 18
for i, p in ipairs(list) do
local r = aplPopRows[i]
if not r then
r = CreateFrame("Button", nil, aplDropPop)
r:SetHeight(ROW_H)
r:SetPoint("TOPLEFT", aplDropPop, "TOPLEFT", 2, -2 - (i - 1) * ROW_H)
r:SetPoint("TOPRIGHT", aplDropPop, "TOPRIGHT", -2, -2 - (i - 1) * ROW_H)
local hl = r:CreateTexture(nil, "HIGHLIGHT")
hl:SetAllPoints(r)
hl:SetTexture(WHITE)
hl:SetVertexColor(cv(C.highlight))
UI.skinAdd(function() hl:SetVertexColor(cv(C.highlight)) end)
local t = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(t)
t:SetPoint("LEFT", r, "LEFT", 6, 0)
t:SetJustifyH("LEFT")
r.text = t
aplPopRows[i] = r
end
local mark = (p.id == selId) and "|cffffd100[当前]|r " or "       "
local src = (p.source == "builtin") and "内置" or tostring(p.source)
r.text:SetText(mark .. tostring(p.name) .. "  |cff8899aa(" .. src .. ")|r")
r:SetScript("OnClick", function()
IM.select(key, p.id)
aplDropPop:Hide()
refreshAPLRow()
end)
r:Show()
end
aplDropPop:SetSize(240, #list * ROW_H + 4)
end

refreshAPLRow = function()
local IM = HuaGuDuo.APLImporter
if not IM then
aplDropBtn.text:SetText("模块未加载")
return
end
local key = IM.getCurrentSpecKey and IM.getCurrentSpecKey()
if not key then
aplDropBtn.text:SetText("未识别专精")
return
end
local selId = IM.getSelectedId(key)
local shown = "--"
for _, p in ipairs(IM.getProfiles(key)) do
if p.id == selId then shown = tostring(p.name) .. ((p.source == "builtin") and "(内置)" or "(导入)") break end
end
aplDropBtn.text:SetText(shown)
if aplDropPop:IsShown() then buildAPLPopRows() end
end
stateResync[#stateResync + 1] = refreshAPLRow
local _updStatusWithAPL = updateStatusText
updateStatusText = function() _updStatusWithAPL(); refreshAPLRow() end

aplDropBtn:SetScript("OnClick", function()
if aplDropPop:IsShown() then aplDropPop:Hide() return end
buildAPLPopRows()
aplDropPop:ClearAllPoints()
aplDropPop:SetPoint("TOPLEFT", aplDropBtn, "BOTTOMLEFT", 0, -2)
aplDropPop:Show()
end)
aplDeleteBtn:SetScript("OnClick", function()
local IM = HuaGuDuo.APLImporter
if not IM then return end
local key = IM.getCurrentSpecKey and IM.getCurrentSpecKey()
if not key then print("花咕朵[apl] 未识别当前专精") return end
local selId = IM.getSelectedId(key)
local ok, res = IM.delete(key, selId)
if ok then
print("花咕朵[apl] 已删除方案: " .. tostring(res.name))
else
print("花咕朵[apl] " .. tostring(res))
end
refreshAPLRow()
end)

--[2026-10-14 外部APL导入: 导入/查看弹窗(HGDAPLImportDialog, 双模式)
-- import=粘贴APL文本导入(名称/ID/正文, 走APLImporter.importAndPersist, 成功后到"APL方案"下拉手动启用)
-- view=查看当前选中方案的来源与文本(内置方案为插件自带文件无文本体, 导入项body取自HuaGuDuoDB.importedAPLs, 只读)]
local aplDlg = CreateFrame("Frame", "HGDAPLImportDialog", cfg)
aplDlg:SetSize(452, 392)
aplDlg:SetPoint("CENTER", cfg, "CENTER", 0, 0)
aplDlg:SetFrameStrata("DIALOG")
--[2026-10-14 外部APL导入: 抬高FrameLevel压住面板内高level子控件, 避免底层文字穿插]
aplDlg:SetFrameLevel(500)
aplDlg:EnableMouse(true)
--[2026-10-14 外部APL导入: 不注册UISpecialFrames(本客户端ESC处理为安全链路, 插件写入会污染→"界面行为失效"提示);
-- 改为弹窗自身EnableKeyboard+OnKeyDown处理ESC关闭(EditBox持焦点时按键优先进输入框, 其OnEscapePressed先清焦点, 再按ESC才走这里)]
deferKeyboardEnable(aplDlg, true)
aplDlg:SetScript("OnKeyDown", function(self, key)
if key == "ESCAPE" then self:Hide() end
end)
aplDlg:Hide()
local dlgBg = aplDlg:CreateTexture(nil, "BACKGROUND")
dlgBg:SetAllPoints(aplDlg)
dlgBg:SetTexture(WHITE)
--[2026-10-14 外部APL导入: 弹窗背景全不透明(alpha 1), 修复底层文字透底干扰]
dlgBg:SetVertexColor(cv(C.popBg))
UI.skinAdd(function() dlgBg:SetVertexColor(cv(C.popBg)) end)
local dlgBd = aplDlg:CreateTexture(nil, "BORDER")
dlgBd:SetPoint("TOPLEFT", aplDlg, "TOPLEFT", -1, 1)
dlgBd:SetPoint("BOTTOMRIGHT", aplDlg, "BOTTOMRIGHT", 1, -1)
dlgBd:SetTexture(WHITE)
dlgBd:SetVertexColor(cv(C.insetBd))
UI.skinAdd(function() dlgBd:SetVertexColor(cv(C.insetBd)) end)
local dlgTitle = aplDlg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(dlgTitle)
dlgTitle:SetPoint("TOPLEFT", aplDlg, "TOPLEFT", 14, -10)
dlgTitle:SetTextColor(cv(C.textAccent))
local function mkDlgEdit(parent, w, h)
local eb = CreateFrame("EditBox", nil, parent)
eb:SetSize(w, h)
eb:SetAutoFocus(false)
eb:SetFontObject(GameFontNormalSmall)
eb:SetTextInsets(6, 6, 0, 0)
eb:SetJustifyH("LEFT")
eb:SetJustifyV("TOP")
eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
local b = eb:CreateTexture(nil, "BACKGROUND")
b:SetAllPoints(eb); b:SetTexture(WHITE); b:SetVertexColor(cv(C.inset)) --[2026-10-14 外部APL导入: 输入框背景全不透明防透底]
local d = eb:CreateTexture(nil, "BORDER")
d:SetPoint("TOPLEFT", eb, "TOPLEFT", -1, 1)
d:SetPoint("BOTTOMRIGHT", eb, "BOTTOMRIGHT", 1, -1)
d:SetTexture(WHITE); d:SetVertexColor(cv(C.insetBd))
UI.skinAdd(function() b:SetVertexColor(cv(C.inset)); d:SetVertexColor(cv(C.insetBd)) end)
return eb
end
local dlgNameLbl = aplDlg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(dlgNameLbl)
dlgNameLbl:SetPoint("TOPLEFT", aplDlg, "TOPLEFT", 14, -32)
dlgNameLbl:SetText("名称")
dlgNameLbl:SetTextColor(cv(C.textMid))
local dlgNameEdit = mkDlgEdit(aplDlg, 180, 20)
dlgNameEdit:SetPoint("TOPLEFT", aplDlg, "TOPLEFT", 48, -30)
dlgNameEdit:SetMultiLine(false)
dlgNameEdit:SetMaxLetters(40)
local dlgIdLbl = aplDlg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(dlgIdLbl)
dlgIdLbl:SetPoint("TOPLEFT", aplDlg, "TOPLEFT", 244, -32)
dlgIdLbl:SetText("ID")
dlgIdLbl:SetTextColor(cv(C.textMid))
local dlgIdEdit = mkDlgEdit(aplDlg, 176, 20)
dlgIdEdit:SetPoint("TOPLEFT", aplDlg, "TOPLEFT", 264, -30)
dlgIdEdit:SetMultiLine(false)
dlgIdEdit:SetMaxLetters(40)
local dlgIdHint = aplDlg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(dlgIdHint)
dlgIdHint:SetPoint("TOPLEFT", aplDlg, "TOPLEFT", 264, -52)
dlgIdHint:SetText("留空自动生成; 同id重复导入=替换更新")
dlgIdHint:SetTextColor(cv(C.textMid))
local dlgBodyScroll = CreateFrame("ScrollFrame", nil, aplDlg)
dlgBodyScroll:SetSize(424, 264)
dlgBodyScroll:SetPoint("TOPLEFT", aplDlg, "TOPLEFT", 14, -72)
local sbBg = dlgBodyScroll:CreateTexture(nil, "BACKGROUND")
sbBg:SetAllPoints(dlgBodyScroll); sbBg:SetTexture(WHITE); sbBg:SetVertexColor(cv(C.inset)) --[2026-10-14 外部APL导入: 滚动区背景全不透明防透底]
local sbBd = dlgBodyScroll:CreateTexture(nil, "BORDER")
sbBd:SetPoint("TOPLEFT", dlgBodyScroll, "TOPLEFT", -1, 1)
sbBd:SetPoint("BOTTOMRIGHT", dlgBodyScroll, "BOTTOMRIGHT", 1, -1)
sbBd:SetTexture(WHITE); sbBd:SetVertexColor(cv(C.insetBd))
UI.skinAdd(function() sbBg:SetVertexColor(cv(C.inset)); sbBd:SetVertexColor(cv(C.insetBd)) end)
local dlgBodyEdit = CreateFrame("EditBox", nil, dlgBodyScroll)
dlgBodyEdit:SetWidth(424)
dlgBodyEdit:SetAutoFocus(false)
dlgBodyEdit:SetMultiLine(true)
dlgBodyEdit:SetMaxLetters(0)
dlgBodyEdit:SetFontObject(GameFontNormalSmall)
dlgBodyEdit:SetTextInsets(6, 6, 4, 4)
dlgBodyEdit:SetJustifyH("LEFT")
dlgBodyEdit:SetJustifyV("TOP")
dlgBodyEdit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
dlgBodyScroll:SetScrollChild(dlgBodyEdit)
dlgBodyScroll:SetScript("OnMouseWheel", function(self, delta)
local cur = self:GetVerticalScroll()
local max = self:GetVerticalScrollRange()
self:SetVerticalScroll(math.max(0, math.min(max, cur - delta * 40)))
end)
--[2026-10-14 外部APL导入: OnHide统一清三个输入框焦点(须定义在EditBox创建之后, 否则闭包捕获不到local).
-- 隐藏的EditBox仍持有键盘焦点, 不清焦点会把后续按键全吞掉, 表现为"键位绑定无法保存"(捕捉框收不到OnKeyDown)]
aplDlg:SetScript("OnHide", function()
dlgNameEdit:ClearFocus()
dlgIdEdit:ClearFocus()
dlgBodyEdit:ClearFocus()
end)
local dlgStatus = aplDlg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(dlgStatus)
dlgStatus:SetPoint("BOTTOMLEFT", aplDlg, "BOTTOMLEFT", 14, 12)
dlgStatus:SetWidth(424)
dlgStatus:SetJustifyH("LEFT")
dlgStatus:SetTextColor(1, 0.35, 0.35, 1)
local dlgOkBtn = makeFlatButton(aplDlg, "导入", 64, 22)
dlgOkBtn:SetPoint("BOTTOMRIGHT", aplDlg, "BOTTOMRIGHT", -92, 34)
local dlgCancelBtn = makeFlatButton(aplDlg, "关闭", 64, 22)
dlgCancelBtn:SetPoint("BOTTOMRIGHT", aplDlg, "BOTTOMRIGHT", -14, 34)
dlgCancelBtn:SetScript("OnClick", function()
aplDlg:Hide()
dlgStatus:SetText("")
end)
local dlgMode = "import"
local function findImportedBody(key, id)
local db = _G.HuaGuDuoDB
local lst = db and db.importedAPLs and db.importedAPLs[key]
if not lst then return nil end
local lid = tostring(id):lower()
for _, e in ipairs(lst) do
if tostring(e and e.id):lower() == lid then return e.body end
end
return nil
end
local function openAPLImportDlg(mode)
local IM = HuaGuDuo.APLImporter
dlgMode = (mode == "view") and "view" or "import"
dlgStatus:SetText("")
dlgBodyScroll:SetVerticalScroll(0)
local key = IM and IM.getCurrentSpecKey and IM.getCurrentSpecKey() or nil
if dlgMode == "view" then
dlgTitle:SetText("查看APL方案")
dlgOkBtn:Hide()
dlgNameEdit:ClearFocus(); dlgIdEdit:ClearFocus(); dlgBodyEdit:ClearFocus()
if not key then
dlgNameEdit:SetText("--"); dlgIdEdit:SetText("--")
dlgBodyEdit:SetText("-- 未识别当前专精")
elseif IM.getSelectedId(key) == "builtin" then
dlgNameEdit:SetText("花咕朵内置"); dlgIdEdit:SetText("builtin")
dlgBodyEdit:SetText("-- 内置方案为插件自带APL文件, 无可粘贴文本体\r\n-- 如需研究其逻辑请直接查看插件目录下对应 APL_*.lua 文件")
else
local selId = IM.getSelectedId(key)
local body = findImportedBody(key, selId)
local nm = tostring(selId)
for _, p in ipairs(IM.getProfiles(key)) do
if p.id == selId then nm = tostring(p.name) break end
end
dlgNameEdit:SetText(nm); dlgIdEdit:SetText(tostring(selId))
dlgBodyEdit:SetText(body or "-- 未在HuaGuDuoDB.importedAPLs中找到该方案文本(可能为旧版本导入, 删除后重新导入即可)")
end
dlgStatus:SetText("|cffffd100查看模式: 此处修改不会被保存|r")
else
dlgTitle:SetText("导入APL方案")
dlgOkBtn:Show()
dlgNameEdit:SetText("")
dlgIdEdit:SetText("")
dlgBodyEdit:SetText("")
if not key then
dlgStatus:SetText("未识别当前专精, 请先切换到目标专精再导入")
end
end
aplDropPop:Hide()
aplDlg:Show()
end
UI.openAPLImport = openAPLImportDlg
dlgOkBtn:SetScript("OnClick", function()
if dlgMode ~= "import" then aplDlg:Hide() return end
local IM = HuaGuDuo.APLImporter
if not IM then dlgStatus:SetText("APL导入模块未加载") return end
local key = IM.getCurrentSpecKey and IM.getCurrentSpecKey()
if not key then dlgStatus:SetText("未识别当前专精") return end
local body = dlgBodyEdit:GetText()
if not body or body == "" then dlgStatus:SetText("正文为空, 请粘贴APL文本") return end
local id = (dlgIdEdit:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
if id == "" then id = "imp_" .. tostring(time()) end
if not id:match("^[%w_%-]+$") then dlgStatus:SetText("ID只允许字母/数字/下划线/中划线") return end
local name = (dlgNameEdit:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
if name == "" then name = id end
local ok, res = IM.importAndPersist(key, { id = id, name = name, source = "paste", body = body })
if ok then
aplDlg:Hide()
dlgStatus:SetText("")
refreshAPLRow()
print("花咕朵[apl] 导入成功: " .. name .. " (" .. tostring(key) .. "), 请到基本页'APL方案'下拉中启用")
else
dlgStatus:SetText(tostring(res))
end
end)
aplImportBtn:SetScript("OnClick", function() openAPLImportDlg("import") end)
aplViewBtn:SetScript("OnClick", function() openAPLImportDlg("view") end)
end --[/2026-10-14 外部APL导入: APL方案行+弹窗 do块]

--[2026-10-20 L4修复: 删除无任何调用的死函数smallHint2]
--[2026-10-08 v2.0 UI调整: 致谢和声明作为一个整体排版, 放在配置窗口最底部]
local disclaimerText = cfg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(disclaimerText)
--[2026-11-01 宽440→500适配加宽面板，底边距16→24→32(作者行加高后上移避让)，左16→20，避免压金属下边框]
disclaimerText:SetWidth(500)
disclaimerText:SetJustifyH("LEFT")
disclaimerText:SetJustifyV("BOTTOM")
disclaimerText:SetWordWrap(true)
disclaimerText:SetPoint("BOTTOMLEFT", cfg, "BOTTOMLEFT", 20, 32)
--[2026-11-03 配色: 原硬编码金色改为皮肤暖色族, 换肤后声明区不再固定金色]
disclaimerText:SetTextColor(cv(C.warm))
UI.skinAdd(function() disclaimerText:SetTextColor(cv(C.warm)) end)
disclaimerText:SetText(
"本插件为魔兽世界时光服全职业全专精技能循环提示助手。\n" ..
"免责声明：本插件为魔兽世界时光服输出辅助工具，仅供玩家个人使用。\n" ..
"请勿用于任何违反游戏规则的行为；因使用本插件产生的一切后果由使用者自行承担。\n" ..
"反馈途径：GitHub 仓库 Issues，欢迎提出建议与反馈。"
)
local disclaimerVisible = false
setDisclaimerVisible = function(v)
if disclaimerVisible == v then return end
disclaimerVisible = v
--[2026-10-08 v2.0 Bug修复: disclaimerFs改成了disclaimerText]
--[2026-10-30 3.3.5兼容: FontString无SetShown(Region级Show/Hide恒可用), 改用显式Show/Hide]
if v then disclaimerText:Show() else disclaimerText:Hide() end
end

--[2026-11-01 显示页滑块下移并加功能标题: 原滑块中心仅距页顶8px, 紧贴页签分隔线; 现整体下移并在滑块上方标注功能]
y = -14
local scaleLbl = pageShow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(scaleLbl)
scaleLbl:SetPoint("TOPLEFT", pageShow, "TOPLEFT", COL1 + 2, y)
scaleLbl:SetText("主面板大小")
scaleLbl:SetTextColor(cv(C.textMid))
local alphaLbl = pageShow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(alphaLbl)
alphaLbl:SetPoint("TOPLEFT", pageShow, "TOPLEFT", COL2 + 2, y)
alphaLbl:SetText("资源条轨道")
alphaLbl:SetTextColor(cv(C.textMid))
UI.skinAdd(function()
scaleLbl:SetTextColor(cv(C.textMid))
alphaLbl:SetTextColor(cv(C.textMid))
end)
y = -36
scaleSlider = makeSlider(pageShow, COL1, y, 0.5, 3.0, 0.1, function() return db.scale end, function(v)
db.scale = v
panel:SetSize(58 * v, 58 * v)
resizeCastBtn()
applyBrandScale(v)
end, "主面板大小(0.5~3倍, 含图标, 即时生效)", function(v) return math.floor(v * 100) .. "%" end)
alphaSlider = makeSlider(pageShow, COL2, y, 0.1, 1.0, 0.05, function() return db.alpha end, function(v)
db.alpha = v
applyPanelAlpha(v)
end, "资源条轨道不透明度(0.1~1, 即时生效; 控制图标四边血量/能量/施法条底色的明暗)", function(v) return math.floor(v * 100) .. "%" end)
y = y - 36
showCb = makeCheck(pageShow, COL1, y, "冷却转圈", function() return db.showCD end, function(v) db.showCD = v end, "技能冷却时图标显示转圈动画(不显示数字)")
--[2026-10-30 技能名开关即时生效: 原回调只改db, 而名字刷新被"推荐变化"检测挡在stateChanged分支里
-- → 推荐长时间不变时, 关闭/开启"技能名称"看不出任何区别. 现强制下一拍全量刷新]
nameCb = makeCheck(pageShow, COL2, y, "技能名称", function() return db.showName end, function(v)
db.showName = v
lastDisp.id = -1
end, "图标下方显示当前技能名称")
y = y - 32
--[2026-11-01 边框功能已移除, 原"边框"勾选框整行删除]
dimCb = makeCheck(pageShow, COL1, y, "冷却暗化", function() return db.dimCooldown end, function(v) db.dimCooldown = v end, "技能冷却中图标自动压暗, 就绪恢复全彩")
showIconCb = makeCheck(pageShow, COL2, y, "显示技能图标", function() return db.showIcon end, function(v)
db.showIcon = v
if v then panel:Show() else panel:Hide() end
end, "主面板技能图标显示/隐藏. 隐藏后仍可按键施放, 用 /hgd 打开面板")
--[2026-11-04 隐藏普攻兜底: 按专精保存; 勾选后APL回落普攻(6603)时图标保持上一个技能不切换,
-- 避免图标频繁闪"自动攻击"显得杂乱. 默认: 6603兜底行不含真实/cast时开启(绝大多数专精),
-- 含真实/cast的(血DK/邪DK/毁灭)默认关闭]
hideAutoCb = makeCheck(pageShow, COL1, y - 32, "隐藏普攻兜底", function()

return hideAutoAttackOn()
end, function(v)
local apl = HuaGuDuo.APL
local key = apl and apl.key
if not key then return end
db.hideAutoAttack = db.hideAutoAttack or {}
db.hideAutoAttack[key] = v
end, "按专精保存. 勾选后推荐回落到普攻时保持显示上一个技能图标(施放不受影响); 默认开启, 兜底行含实际施法(血DK符文打击等)的专精默认关闭")
ddCb = makeCheck(pageShow, COL2, y - 32, "安全直投(测试)", function()
return db.useDirectDispatch ~= false
end, function(v)
db.useDirectDispatch = v
local ex = HuaGuDuo.Executor
if ex then ex.useDirectDispatch = v end
end, "开启后点击当拍直接把当前可施放技能写入安全按钮, 绕过旧GAP队列; 关闭可回退旧派发方式做真机A/B对比")
y = y - 32
--[2026-11-04 分区重排: 锁定位置→基本页, 目标模式→基本页]

--[皮肤选择]
y = y - 32
local skinLbl = pageShow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(skinLbl)
skinLbl:SetPoint("LEFT", pageShow, "TOPLEFT", COL1, y)
skinLbl:SetText("皮肤")
local skinNames = { default = "默认", dark = "暗夜", gold = "金辉" }
local skinOrder = { "default", "dark", "gold" }
local skinBtns = {}
--[2026-10-30 换肤: 选中态由"只改透明度"改为"高亮描边色+文字提亮", 并登记到skinWidgets,
-- 切肤后选中标记也跟着新皮肤配色刷新]
local function paintSkinSel()
local cur = db.skin or "default"
for sk, b in pairs(skinBtns) do
local on = (sk == cur)
b:SetAlpha(on and 1 or 0.55)
--[2026-10-30 报错修复: 原写法 SetTextColor(on and cv(C.ready) or cv(C.textMid)) 中
-- and/or 表达式不是函数调用, 多重返回值会被截断为1个 → SetTextColor 只收到 r 数字,
-- 客户端报 "bad argument #1 to 'SetTextColor'"; 改为分支显式传完整 RGBA]
if b.text then
if on then b.text:SetTextColor(cv(C.ready)) else b.text:SetTextColor(cv(C.textMid)) end
end
end
end
for i, sk in ipairs(skinOrder) do
local btn = makeFlatButton(pageShow, skinNames[sk], 52, 20)
btn:SetPoint("LEFT", pageShow, "TOPLEFT", COL2 + (i - 1) * 56, y)
btn:SetScript("OnClick", function()
db.skin = sk
UI.applySkin(sk)
paintSkinSel()
end)
skinBtns[sk] = btn
end
paintSkinSel()
UI.skinAdd(paintSkinSel)

--[恢复默认设置]
y = y - 32
local resetBtn = makeFlatButton(pageShow, "恢复默认设置", 180, 24)
resetBtn:SetPoint("LEFT", pageShow, "TOPLEFT", COL1, y)
makeTip(resetBtn, "将主面板大小/冷却转圈/技能名/边框/暗化/图标显示/锁定/隐藏普攻兜底/键位 恢复默认并即时生效")
resetBtn:SetScript("OnClick", function()
db.scale = 1.0; db.alpha = 0.6
db.showCD = true; db.showName = true; db.showBorder = true
db.dimCooldown = true; db.showIcon = true
--[2026-11-04 隐藏普攻兜底也属于显示设置: 清空按专精覆盖, 回到随兜底行性质的默认值]
db.hideAutoAttack = {}
db.lockPos = false; db.keybind = "F8"; db.keybind2 = nil; db.keybindCycle = nil
db.behindFinderEnabled = false
panel:SetSize(58, 58); resizeCastBtn(); applyPanelAlpha(0.6); applyBrandScale(1)
relinkFrameTex(); if UI.layoutTexts then UI.layoutTexts() end
scaleSlider:SetValue(1.0); alphaSlider:SetValue(0.6)
showCb:SetChecked(true); nameCb:SetChecked(true)
dimCb:SetChecked(true); showIconCb:SetChecked(true); lockCb:SetChecked(false)
if hideAutoCb then hideAutoCb:SetChecked(hideAutoAttackOn()) end
if behindFinderCb then behindFinderCb:SetChecked(false) end
bindBtn.text:SetText("按键绑定1: F8")
bindBtn2.text:SetText("按键绑定2: 未设置")
bindBtn3.text:SetText("切换APL: 未设置")
if Executor and Executor.setKeybind then Executor.setKeybind("F8") end
if Executor and Executor.setKeybind2 then Executor.setKeybind2(nil) end
if Executor and Executor.setKeybindCycle then Executor.setKeybindCycle(nil) end
panel:Show()
print("花咕朵: 已恢复默认显示/交互设置")
end)

--[2026-10-12 v2.3 引擎参数滑条彻底移除(对用户无意义), db值保留引擎默认]

--[2026-10-21 D05: syncBurst/rebuildBurst提升文件级前向声明(见文件头部), 供syncUI与UI导出包装调用]
local getBurstList, syncDecision

--[2026-11-04 输出页/治疗页整体下移, 避免顶部与页签拥挤]
local FLOW_Y0 = -18
local SEC_H = 28
local ROW_H = 28
local HINT_H = 20

--[2026-11-03 爆发策略区: 把"什么时候开爆发"从逐技能开关里独立出来.
-- 用户只需要选模式+等待条件, 具体是否让技能进入爆发序列由下方"爆发管理"逐技能开关决定]
local policySec = makeHeader(pageDPS, "爆发策略")
local policyHint = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(policyHint)
policyHint:SetTextColor(cv(C.textMid))
policyHint:SetText("智能=满足条件再开；就绪即用=CD好就放；只手动=点\"立即爆发\"才放")

local policyStatus = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(policyStatus)
policyStatus:SetText("状态: 未进战斗")

local POLICY_MODES = {
{ key = "smart", label = "智能窗口", tip = "优先满足勾选条件再开爆发；等待超时自动降级，兼顾收益与不漏爆发" },
{ key = "eager", label = "就绪即用", tip = "不等待任何条件，CD一好就加入爆发序列" },
{ key = "manual", label = "只手动", tip = "爆发技能不自动释放；点\"立即爆发\"或输入 /hgd burst now 才放行" },
}

local policyModeBtns = {}
local policyCbs = {}
local policyMaxLbl, policySlider, policyForceBtn
local policyGapLbl, policyGapSlider

local function policyCfg()
db.burstPolicy = db.burstPolicy or {}
return db.burstPolicy
end

local function policyChanged()
if HuaGuDuo.BurstPolicy and HuaGuDuo.BurstPolicy.ResetHold then
HuaGuDuo.BurstPolicy.ResetHold()
end
end

local updatePolicyModes
updatePolicyModes = function()
local p = policyCfg()
for i, e in ipairs(POLICY_MODES) do
local b = policyModeBtns[i]
if b then b.text:SetText((p.mode == e.key and "● " or "○ ") .. e.label) end
end
local smart = p.mode == "smart"
policyHint:SetAlpha(smart and 1 or 0.55)
for key, holder in pairs(policyCbs) do
--错峰/急速保护在智能与就绪即用模式均生效, 不做变灰
local a = 1
if not smart and key ~= "stagger" and key ~= "hasteGuard" then a = 0.45 end
if holder.cb then holder.cb:SetAlpha(a) end
if holder.lbl then holder.lbl:SetAlpha(a) end
end
if policyMaxLbl then policyMaxLbl:SetAlpha(smart and 1 or 0.45) end
if policySlider then policySlider:SetAlpha(smart and 1 or 0.45) end
local staggerOn = p.stagger ~= false
if policyGapLbl then policyGapLbl:SetAlpha(staggerOn and 1 or 0.45) end
if policyGapSlider then policyGapSlider:SetAlpha(staggerOn and 1 or 0.45) end
end

for i, e in ipairs(POLICY_MODES) do
local b = makeFlatButton(pageDPS, "", 82, 18)
b.text:SetText("○ " .. e.label)
b:SetScript("OnClick", function()
policyCfg().mode = e.key
updatePolicyModes()
policyChanged()
end)
local oldEnter = b:GetScript("OnEnter")
b:SetScript("OnEnter", function(self)
if oldEnter then oldEnter(self) end
GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
GameTooltip:SetText(e.label, 1, 1, 1, 1, true)
GameTooltip:AddLine(e.tip, nil, nil, nil, true)
GameTooltip:Show()
end)
local oldLeave = b:GetScript("OnLeave")
b:SetScript("OnLeave", function(self)
if oldLeave then oldLeave(self) end
GameTooltip:Hide()
if self.text then self.text:SetTextColor(cv(C.textHi)) end
end)
policyModeBtns[i] = b
end

policyCbs.raid = { makeCheck(pageDPS, COL1, 0, "等待团队嗜血/英勇",
function() return policyCfg().waitRaid ~= false end,
function(v) policyCfg().waitRaid = v policyChanged() end,
"等待团队嗜血/英勇/时间扭曲等团队爆发Buff出现后再开；单人(无队伍)时自动视为满足") }
policyCbs.raid.cb, policyCbs.raid.lbl, policyCbs.raid.ref = policyCbs.raid[1], policyCbs.raid[2], policyCbs.raid[3]

policyCbs.trinket = { makeCheck(pageDPS, COL2, 0, "等待饰品触发/就绪",
function() return policyCfg().waitTrinket ~= false end,
function(v) policyCfg().waitTrinket = v policyChanged() end,
"等待被动饰品触发，或主动饰品就绪后再开；没有可用饰品时视为满足") }
policyCbs.trinket.cb, policyCbs.trinket.lbl, policyCbs.trinket.ref = policyCbs.trinket[1], policyCbs.trinket[2], policyCbs.trinket[3]

policyCbs.self = { makeCheck(pageDPS, COL1, 0, "等待自身关键Buff",
function() return policyCfg().waitSelf ~= false end,
function(v) policyCfg().waitSelf = v policyChanged() end,
"等待本专精关键短时Proc(如法术连击/杀戮机器/漩涡武器4层)后再开；该专精无对应Proc时视为满足") }
policyCbs.self.cb, policyCbs.self.lbl, policyCbs.self.ref = policyCbs.self[1], policyCbs.self[2], policyCbs.self[3]

policyCbs.avoidBoss = { makeCheck(pageDPS, COL2, 0, "避开BOSS免伤/转阶段",
function() return policyCfg().avoidBoss ~= false end,
function(v) policyCfg().avoidBoss = v policyChanged() end,
"BOSS免伤/转阶段/强制走位窗口内或即将进入时压住爆发，避免把爆发浪费在无法输出的时间") }
policyCbs.avoidBoss.cb, policyCbs.avoidBoss.lbl, policyCbs.avoidBoss.ref = policyCbs.avoidBoss[1], policyCbs.avoidBoss[2], policyCbs.avoidBoss[3]

--[2026-11-03 错峰/急速重叠: 避免所有爆发挤在同一GCD窗口, 也避免急速叠到读条快于GCD造成浪费]
policyCbs.stagger = { makeCheck(pageDPS, COL1, 0, "错峰释放爆发",
function() return policyCfg().stagger ~= false end,
function(v) policyCfg().stagger = v policyChanged() end,
"每放完一个爆发技能后至少间隔设定秒数再放下一个；避免一次性把多个GCD花在开爆发上。智能/就绪即用模式均生效") }
policyCbs.stagger.cb, policyCbs.stagger.lbl, policyCbs.stagger.ref = policyCbs.stagger[1], policyCbs.stagger[2], policyCbs.stagger[3]

policyCbs.hasteGuard = { makeCheck(pageDPS, COL2, 0, "急速重叠保护",
function() return policyCfg().hasteGuard ~= false end,
function(v) policyCfg().hasteGuard = v policyChanged() end,
"已有嗜血/英勇或冰脉等急速效果剩余超过5秒时，暂缓下一个急速类爆发；避免读条快于GCD、急速实际被浪费") }
policyCbs.hasteGuard.cb, policyCbs.hasteGuard.lbl, policyCbs.hasteGuard.ref = policyCbs.hasteGuard[1], policyCbs.hasteGuard[2], policyCbs.hasteGuard[3]

policyMaxLbl = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(policyMaxLbl)
policyMaxLbl:SetTextColor(cv(C.textMid))
policyMaxLbl:SetText("最长等待(秒)")

policySlider = makeSlider(pageDPS, COL2, 0, 0, 30, 1,
function() return policyCfg().maxWait or 10 end,
function(v) policyCfg().maxWait = v policyChanged() end,
"等待超时后按条件数量逐级降级：先放宽自身Buff，再放宽饰品，最后只等团队爆发；到时间必定放行(BOSS免伤窗口除外)",
function(v) return tostring(math.floor(v + 0.5)) .. "s" end)

policyGapLbl = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(policyGapLbl)
policyGapLbl:SetTextColor(cv(C.textMid))
policyGapLbl:SetText("爆发间隔(秒)")

policyGapSlider = makeSlider(pageDPS, COL2, 0, 0, 6, 1,
function() return policyCfg().staggerGap or 2 end,
function(v) policyCfg().staggerGap = v policyChanged() end,
"两个爆发技能之间的最短间隔；2秒约等于隔一个GCD再开下一个爆发，避免连续几个GCD只用来开爆发",
function(v) return tostring(math.floor(v + 0.5)) .. "s" end)

policyForceBtn = makeFlatButton(pageDPS, "立即爆发", 78, 18)
policyForceBtn:SetScript("OnClick", function()
local ok = HuaGuDuo.Executor and HuaGuDuo.Executor.forceBurst and HuaGuDuo.Executor.forceBurst(8)
if ok then
print("花咕朵: 已强制开启8秒爆发窗口")
else
print("花咕朵: 需在战斗中才能强制爆发")
end
end)
policyForceBtn:SetScript("OnEnter", function(self)
GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
GameTooltip:SetText("立即爆发", 1, 1, 1, 1, true)
GameTooltip:AddLine("跳过等待条件, 8秒内允许APL立即释放爆发技能; BOSS免伤窗口仍会被压住", nil, nil, nil, true)
GameTooltip:Show()
end)
policyForceBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

--[2026-11-03 供页面闭包外的syncUI/斜杠命令回填: 挂UI表字段, 不新增buildConfig upvalue]
UI._policyCbs = policyCbs
UI._policySlider = policySlider
UI._policyGapSlider = policyGapSlider
UI._policyUpdateModes = updatePolicyModes

--FontString不支持OnUpdate, 用1x1驱动帧按0.25秒刷新状态文本
local policyStatusDriver = CreateFrame("Frame", nil, pageDPS)
policyStatusDriver:SetSize(1, 1)
policyStatusDriver:SetScript("OnUpdate", function(self, elapsed)
self._t = (self._t or 0) + elapsed
if self._t < 0.25 then return end
self._t = 0
if not pageDPS:IsShown() then return end
local BP = HuaGuDuo.BurstPolicy
if not BP then return end
local line = BP.GetStatusLine(HuaGuDuo.APL)
policyStatus:SetText(line)
local st = BP.GetStatus(HuaGuDuo.APL)
if st and (st.block or st.imminent or st.lastHold) then
policyStatus:SetTextColor(1, 0.55, 0.35)
else
policyStatus:SetTextColor(cv(C.textMid))
end
end)

local burstSec = makeHeader(pageDPS, "爆发管理")
local healSec = makeHeader(pageHeal, "治疗辅助")
--[2026-10-12 v2.3 修复: 血量阈值标题提到relayout外只创建一次, 原写法每次切页/开关/切专精都新建纹理并永久堆叠, 造成标题重影与帧泄漏]
local healThreshSec = makeHeader(pageHeal, "血量阈值设置")
local burstHint = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(burstHint)
burstHint:SetTextColor(cv(C.textMid))
burstHint:SetText("逐技能：开启=允许自动释放；关闭=手动。何时释放由上方爆发策略决定")

local burstY0 = FLOW_Y0
local burstCbs, burstLbls, burstRefs = {}, {}, {}
for i = 1, TXC.BURST_MAX do
local holder = {}
holder.cb, holder.lbl, holder.ref = makeCheck(pageDPS, COL1, burstY0 - i * TXC.SPEC_ROW_H, "",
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

local apl = HuaGuDuo.APL
if apl and apl.config then apl.config[c.key] = v end
syncBurst()
end,
"当前专精的爆发技能: 开启=就绪时自动释放; 关闭=手动, 不自动释放")
holder.cb:Hide()
burstCbs[i], burstLbls[i], burstRefs[i] = holder.cb, holder.lbl, holder.ref
end

local burstNone = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(burstNone)
burstNone:SetTextColor(cv(C.textMid))
burstNone:SetText("该专精无独立爆发技能")
burstNone:Hide()

local auxHead = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(auxHead)
auxHead:SetTextColor(cv(C.textAccent))
--[2026-10-12 修复: 开关变更后通知Executor重注入ActionList宏, 使饰品/药水/种族/手套过滤即时生效]
local function reinjectExec()
local E = HuaGuDuo.Executor
if E and E.reinject then E.reinject() end
end
--[2026-11-04 分区重排: 禁用AOE从基本页移到输出页]
local aoeRefresh
aoeCb, _, aoeRefresh = makeCheck(pageDPS, COL1, 0, "禁用AOE", function() return db.disableAOE end, function(v) db.disableAOE = v end, "勾选后所有专精不再推荐多目标AOE技能(闪电链/顺劈斩/多重射击/横扫等), 只打单体")
stateResync[#stateResync + 1] = aoeRefresh
autoRacialCb = makeCheck(pageDPS, COL1, 0, "种族爆发(自动)", function() return db.autoRacial end, function(v) db.autoRacial = v reinjectExec() end, "种族特长爆发(如人类/兽人/矮人种族技能)是否自动加入循环. 关闭后由你手动开种族爆发")
autoTrinketCb = makeCheck(pageDPS, COL2, 0, "主动饰品(自动)", function() return db.autoTrinket end, function(v) db.autoTrinket = v reinjectExec() end, "主动释放饰品是否自动加入爆发(关闭后由你手动使用)")
autoPotionCb = makeCheck(pageDPS, COL1, 0, "爆发药水(自动)", function() return db.autoPotion end, function(v) db.autoPotion = v reinjectExec() end, "爆发药水是否自动使用(关闭后由你手动喝)")

getBurstList = function()
local apl = HuaGuDuo.APL
if apl and apl.BurstSkills and #apl.BurstSkills > 0 then return apl.BurstSkills, true end
local def = (HuaGuDuo.BurstDefs and HuaGuDuo.BurstDefs[apl and apl.key])
if def then return def, true end
return {}, false
end

--[2026-11-02 修复爆发开关不保存: 原syncBurst末尾无条件db.autoBurst=anyOn,
-- 对无独立爆发技能的专精(冰法/术士等#bs==0), anyOn恒为true→用户手动勾掉autoBurst总开关后
-- 只要打开设置面板/切专精/syncBurst触发就被强制写回true, 下次登录恢复默认.
-- 修正: 仅当专精有独立爆发技能(#bs>0)时, anyOn才作为burstFlags的聚合态写回autoBurst
-- (总开关=所有技能开/关的聚合, 语义正确); #bs==0时autoBurst是用户独立设置, 绝不覆盖]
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

if #bs > 0 then
local anyOn = false
for _, e in ipairs(bs) do
local key = e and e[1]
if key and (db.burstFlags and db.burstFlags[key]) ~= false then anyOn = true break end
end
db.autoBurst = anyOn
end
-- #bs==0时不写db.autoBurst, 保护用户独立设置
end

relayoutBurst = nil
relayoutHeal = nil

local burstAllOn = makeFlatButton(pageDPS, "全开", 40, 18)
local burstAllOff = makeFlatButton(pageDPS, "全关", 40, 18)
--[2026-11-04 全开/全关控制整个输出页: 爆发技能 + 辅助爆发 + 输出决策 + 禁用AOE]
local function setAllDPS(v)
-- 爆发技能
local bs = getBurstList()
for _, e in ipairs(bs) do
local key = e and e[1]
if key then db.burstFlags = db.burstFlags or {}; db.burstFlags[key] = v end
end
-- 辅助爆发
db.autoRacial = v; db.autoTrinket = v; db.autoPotion = v
-- 输出决策(所有DecisionMap key + apl.config布尔key)
db.decisionFlags = db.decisionFlags or {}
for k in pairs(HuaGuDuo.DecisionMap or {}) do db.decisionFlags[k] = v end
local aplD = HuaGuDuo.APL
if aplD and type(aplD.config) == "table" then
for k, val in pairs(aplD.config) do
if type(val) == "boolean" then db.decisionFlags[k] = v end
end
end
-- 禁用AOE
db.disableAOE = v
reinjectExec()
if syncBurst then syncBurst() end
if syncDecision then syncDecision() end
if relayoutBurst then relayoutBurst() end
end
burstAllOn:SetScript("OnClick", function() setAllDPS(true) end)
burstAllOff:SetScript("OnClick", function() setAllDPS(false) end)
burstAllOn:Hide()
burstAllOff:Hide()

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
--[2026-11-04 切专精/切APL后回填"隐藏普攻兜底"勾选态(该开关按专精保存, 默认值随兜底行性质)]
if hideAutoCb then
hideAutoCb:SetChecked(hideAutoAttackOn())
end
relayoutBurst()
end

local HEAL_SUPPORT_MAX = 12
--[2026-10-30 改为引用文件级定义(见HuaGuDuo.HealSupportDefs), 供登录/切专精回灌共用]
local HealSupportDefs = HuaGuDuo.HealSupportDefs
local healY0 = 0
local healCbs = {}
local healNone
--[2026-10-21 D05: syncHeal/rebuildHeal提升文件级前向声明(见文件头部), 供syncUI与UI导出包装调用]
local getHealList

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

local DECISION_MAX = 12
local decisionHead = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(decisionHead)
decisionHead:SetTextColor(cv(C.textAccent))
decisionHead:SetText("输出决策(打断/AOE/特殊)")
local decisionHint = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(decisionHint)
decisionHint:SetTextColor(cv(C.textMid))
decisionHint:SetText("开启 = 满足条件时自动执行；关闭 = 手动")
--[2026-10-19 质检修复U3补充: decisionRefs与decisionCbs/decisionLbls同为本地表, 缺声明会解析为全局nil导致加载期索引报错]
local decisionCbs, decisionLbls, decisionRefs = {}, {}, {}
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
--[2026-10-12 修复: 决策开关(如手套附魔useGlovesAuto)变更后同步重注入宏过滤]
reinjectExec()
end,
"输出决策开关: 开启=满足条件时自动执行; 关闭=手动")
holder.cb:Hide()
decisionCbs[i], decisionLbls[i], decisionRefs[i] = holder.cb, holder.lbl, holder.ref
end
local decisionNone = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(decisionNone)
decisionNone:SetTextColor(cv(C.textMid))
decisionNone:SetText("该专精无额外输出决策开关")
decisionNone:Hide()

local decisionMore = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(decisionMore)
decisionMore:SetTextColor(cv(C.warn or C.textMid))
decisionMore:SetText("部分决策开关未显示(超出屏幕或数量上限), 可在 /hgd diag 中查看")
decisionMore:Hide()

syncDecision = function()
local apl = HuaGuDuo.APL
if not (apl and apl.config) then return end
--[2026-10-21 统一回灌: 委托Executor.applyStoredConfig(decisionFlags全量布尔key +
-- pestilenceTargets/swlBossNames). 原实现只遍历DecisionMap, 导入APL自有开关回灌落空]
local E = HuaGuDuo.Executor
if E and E.applyStoredConfig then
E.applyStoredConfig(apl)
return
end
for key in pairs(HuaGuDuo.DecisionMap or {}) do
local uv = db.decisionFlags and db.decisionFlags[key]
if uv ~= nil and apl.config[key] ~= nil and type(apl.config[key]) == "boolean" then
apl.config[key] = uv == true
end
end
end

do
local DM = HuaGuDuo.DecisionMap
if DM then
DM.autoThunderstorm = nil
DM.auto_thunderstorm = { "雷霆风暴", false }
DM.smartAOE = { "智能AOE", true }
DM.AutoViper = { "蝰蛇舞(兽王)", true }
DM.autoFirstBurst = { "起手爆发", true }
DM.enableDivinePrayer= { "祈求圣光", true }
DM.Prepull = { "战前预读", true }
DM.useSpeedPotion = { "速度药水", true }
DM.preAction = { "开怪前预备", true }

DM.enableAutoViper = { "自动守护(龙鹰/蝰蛇)", true }
DM.enablePreTrap = { "战前预铺陷阱", true }
DM.enableAutoTrap = { "战斗自动爆炸陷阱", true }
end
end

local pestSecLbl, pestSlider, swlLbl, swlEdit
do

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
ebg:SetAllPoints(swlEdit); ebg:SetTexture(WHITE); ebg:SetVertexColor(cv(C.inset))
local ebd = swlEdit:CreateTexture(nil, "BORDER")
ebd:SetPoint("TOPLEFT", swlEdit, "TOPLEFT", -1, 1)
ebd:SetPoint("BOTTOMRIGHT", swlEdit, "BOTTOMRIGHT", 1, -1)
ebd:SetTexture(WHITE); ebd:SetVertexColor(cv(C.insetBd))
UI.skinAdd(function() ebg:SetVertexColor(cv(C.inset)); ebd:SetVertexColor(cv(C.insetBd)) end)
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

--[2026-10-31 技能级自动释放开关: 输出页新增"技能自动释放"下拉列表(面板内浮层, 不新建窗口).
-- 列表取当前专精 ActionList, 按 spellID + 技能名去重(同一技能多行只展示一次);
-- 默认全部勾选, 取消勾选写入 db.castOff[specKey][spellID]=true,
-- Executor 在推荐求值处拦截(既不推荐也不自动释放), 重新勾选立即恢复]
local spellSecLbl, spellDropBtn, spellHint2, spellPop, spellScroll, spellHold
local spellPool = {}

spellSecLbl = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(spellSecLbl)
spellSecLbl:SetTextColor(cv(C.textAccent))
spellSecLbl:SetText("技能自动释放")

spellDropBtn = makeFlatButton(pageDPS, "展开技能列表 ▾", 150, 18)
makeTip(spellDropBtn, "逐技能控制是否自动释放: 取消勾选后该技能不再被推荐, 按键也不会施放; 默认全部勾选")

spellHint2 = pageDPS:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(spellHint2)
spellHint2:SetTextColor(cv(C.textMid))
spellHint2:SetJustifyH("LEFT")
spellHint2:SetWidth(CFG_W - COL1 - 172)
spellHint2:SetHeight(14)
spellHint2:SetText("取消勾选=不释放; 已有独立开关的不列入")

local function hideSpellPop()
if spellPop then spellPop:Hide() end
end
UI.hideSpellPop = hideSpellPop

spellPop = CreateFrame("Frame", nil, cfg)
spellPop:SetSize(372, 272)
spellPop:SetFrameStrata(cfg:GetFrameStrata())
spellPop:SetFrameLevel(cfg:GetFrameLevel() + 30)
spellPop:Hide()
local popBg = spellPop:CreateTexture(nil, "BACKGROUND")
popBg:SetAllPoints(spellPop)
popBg:SetTexture(WHITE)
popBg:SetVertexColor(C.surfaceHi[1], C.surfaceHi[2], C.surfaceHi[3], 1)
UI.skinAdd(function()
local c = C.surfaceHi
popBg:SetVertexColor(c[1], c[2], c[3], 1)
end)
local popBd = spellPop:CreateTexture(nil, "BORDER")
popBd:SetPoint("TOPLEFT", spellPop, "TOPLEFT", -1, 1)
popBd:SetPoint("BOTTOMRIGHT", spellPop, "BOTTOMRIGHT", 1, -1)
popBd:SetTexture(WHITE)
popBd:SetVertexColor(cv(C.insetBd))
UI.skinAdd(function() popBd:SetVertexColor(cv(C.insetBd)) end)
local popTitle = spellPop:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(popTitle)
popTitle:SetPoint("TOPLEFT", spellPop, "TOPLEFT", 10, -9)
popTitle:SetTextColor(cv(C.textAccent))
popTitle:SetText("技能自动释放 (取消勾选 = 不释放)")
if UI.makeCloseButton then UI.makeCloseButton(spellPop, hideSpellPop) end

local popAllOn = makeFlatButton(spellPop, "全开", 44, 16)
popAllOn:SetPoint("TOPLEFT", spellPop, "TOPLEFT", 10, -30)
local popAllOff = makeFlatButton(spellPop, "全关", 44, 16)
popAllOff:SetPoint("TOPLEFT", spellPop, "TOPLEFT", 58, -30)

spellScroll = CreateFrame("ScrollFrame", nil, spellPop)
spellScroll:SetPoint("TOPLEFT", spellPop, "TOPLEFT", 6, -52)
spellScroll:SetPoint("BOTTOMRIGHT", spellPop, "BOTTOMRIGHT", -6, 8)
spellScroll:EnableMouseWheel(true)
spellScroll:SetScript("OnMouseWheel", function(self, delta)
local cur = self:GetVerticalScroll() or 0
local maxv = self:GetVerticalScrollRange() or 0
local nv = cur - (delta or 0) * 30
if nv < 0 then nv = 0 elseif nv > maxv then nv = maxv end
self:SetVerticalScroll(nv)
end)
spellHold = CreateFrame("Frame", nil, spellScroll)
spellHold:SetWidth(352)
spellHold:SetHeight(1)
spellScroll:SetScrollChild(spellHold)

local function newSpellRow()
local st = { ids = {}, key = nil }
local cb = CreateFrame("CheckButton", nil, spellHold)
cb:SetSize(16, 16)
local box = cb:CreateTexture(nil, "BACKGROUND")
box:SetAllPoints(cb)
box:SetTexture(WHITE)
box:SetVertexColor(cv(C.checkOff))
local chk = cb:CreateTexture(nil, "ARTWORK")
chk:SetPoint("CENTER", cb, "CENTER", 0, 0)
chk:SetSize(10, 10)
chk:SetTexture(WHITE)
chk:SetVertexColor(cv(C.checkOn))
chk:Hide()
--[2026-11-03 细节: 技能行勾选框与设置页统一——勾选后薄荷青薄底纹, 悬停标签提亮]
local function rowRefresh()
if cb:GetChecked() then
chk:Show()
box:SetVertexColor(cv(C.checkOn, 0.18))
else
chk:Hide()
box:SetVertexColor(cv(C.checkOff))
end
end
rowRefresh()
local origRowSetChecked = cb.SetChecked
cb.SetChecked = function(self, v)
origRowSetChecked(self, v)
rowRefresh()
end
cb:SetScript("OnClick", function(self)
local on = self:GetChecked() and true or false
local d = _G.HuaGuDuoDB
if d and st.key then
d.castOff = d.castOff or {}
local off = d.castOff[st.key]
if not off then off = {} d.castOff[st.key] = off end
--[同一技能可能对应多条 ActionList 行(治疗类按 player/target/focus 各一行, 行ID不同);
-- 开关是"技能级", 必须同时写/清该技能名下所有行ID, 否则只挡其中一行, 其余仍会自动释放]
for _, sid in ipairs(st.ids) do
if on then off[sid] = nil else off[sid] = true end
end
end
if on then chk:Show() else chk:Hide() end
rowRefresh()
end)
local lbl = cb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(lbl)
lbl:SetPoint("LEFT", cb, "RIGHT", 6, 0)
lbl:SetJustifyH("LEFT")
lbl:SetWidth(252)
lbl:SetHeight(12)
lbl:SetTextColor(cv(C.textHi))
cb:SetScript("OnEnter", function() box:SetVertexColor(cv(C.checkHover)); lbl:SetTextColor(1, 1, 1) end)
cb:SetScript("OnLeave", function() lbl:SetTextColor(cv(C.textHi)); rowRefresh() end)
local icon = spellHold:CreateTexture(nil, "ARTWORK")
icon:SetSize(16, 16)
UI.skinAdd(function()
chk:SetVertexColor(cv(C.checkOn))
lbl:SetTextColor(cv(C.textHi))
rowRefresh()
end)
return { cb = cb, chk = chk, lbl = lbl, icon = icon, st = st }
end

--[2026-10-31 排除已有独立开关的技能: 爆发管理/治疗辅助里已有逐技能勾选框的技能,
-- 以及饰品/药水/手套/炸弹/种族特长等已有类别开关的辅助行, 不在本列表重复展示]
local AUX_NAME_KEYS = { "饰品", "药水", "手套", "炸弹", "种族特长", "生命之血" }
local function buildExcludeNames()
local t = {}
local okb, bs = pcall(getBurstList)
if okb and type(bs) == "table" then
for _, e in ipairs(bs) do
if type(e) == "table" and type(e[2]) == "string" then t[e[2]] = true end
end
end
local okh, hs = pcall(getHealList)
if okh and type(hs) == "table" then
for _, e in ipairs(hs) do
local n = type(e) == "table" and e[2] or nil
if type(n) == "string" then
t[n] = true
local inner = n:match("%((.-)%)")
if inner and inner ~= "" then t[inner] = true end
end
end
end
return t
end
local function isAuxSkillName(n)
for _, k in ipairs(AUX_NAME_KEYS) do
if n:find(k, 1, true) then return true end
end
return false
end

local function rebuildSpellPop()
--[2026-11-01 修复技能列表图标缺失: 各APL行第4项的写法不统一——有的存GetSpellTexture()结果(路径字符串),
-- 有的存零售版FileDataID(数字, 本客户端图标体系不认识→SetTexture后渲染为空白), 有的直接是nil.
-- 统一按 行图标字符串 → 技能ID → 客户端中文名 → APL原名 四级回退; 数字一律不直接用(不可靠),
-- 全部取不到就隐藏(不留空槽遮挡)]
local function tryTex(v)
if v == nil then return nil end
local numCand
local ok, tex = pcall(GetSpellTexture, v)
if ok then
if type(tex) == "string" and tex ~= "" then return tex end
--[若客户端本身就是 FileDataID 图标体系, 这里返回的数字是有效贴图; 先记为候选,
-- 优先用后面能拿到的路径字符串(兼容性更好), 拿不到再回退数字]
if type(tex) == "number" and tex > 0 then numCand = tex end
end
--[GetSpellTexture不可用时回退GetSpellInfo的图标字段(本仓口径第3返回, 但不同客户端顺序有差异,
-- 按"含Interface的字符串"扫描前3个返回, 避免错位取值)]
local ok2, a, b, c = pcall(GetSpellInfo, v)
if ok2 then
--[显式按下标取(不用ipairs): rank 等中间位可能是 nil, ipairs 会在 nil 处截断而漏掉图标字段]
local arr = { a, b, c }
for i = 1, 3 do
local x = arr[i]
if type(x) == "string" and x:find("Interface", 1, true) then return x end
if not numCand and type(x) == "number" and x > 0 then numCand = x end
end
end
return numCand
end
local function resolveRowIcon(it)
if type(it.icon) == "string" and it.icon ~= "" then return it.icon end
for _, sid in ipairs(it.ids or {}) do
if sid and sid > 0 and sid < 8000000 then
local tex = tryTex(sid)
if tex then return tex end
end
end
local cn = (clientSkillName and clientSkillName(it.name)) or it.name
local tex = tryTex(cn)
if tex then return tex end
return tryTex(it.name)
end
local apl = HuaGuDuo.APL
local keyNow = apl and apl.key
local off = (keyNow and db.castOff and db.castOff[keyNow]) or {}
local items, seenId, byKey = {}, {}, {}
--[2026-11-02 修复技能自动释放面板:
-- ① 不再排除爆发/治疗辅助页已有独立开关的技能(旧逻辑 exNames 把镜像/冰脉/急速冷却/打断等全排除,
--   用户面板里只看到一半技能). 语义分层: 爆发页开关管"爆发序列里要不要用这个技能",
--   技能自动释放面板管"任何场景下要不要自动释放", 两层开关互不冲突都应展示.
-- ② 只保留辅助件排除(isAuxSkillName: 饰品/药水/手套/炸弹/种族特长/生命之血——这些类别开关已在UI别处).
-- ③ 行ID放宽: 接受负数物品ID(法力宝石等物品行ID为负数), 拒绝合成ID(>8000000, 7M+ 是 Executor 自造ID,
--   不是可学技能/物品); 平砍6603继续排除.
-- ④ 合并 key 改用稳定ID优先: 行ID若是有效法术/物品ID → 用它做合并键(稳定, 不随名字解析变化);
--   否则回退主技能名. 旧 byName[primary] 用名字做键, 宏解析/客户端翻译变化会导致同一技能
--   在两次 rebuild 中被合并到不同条目 → ids 集合漂移 → castOff 勾选状态对不上 → "错位"]
local function rowSpells(row)
local raw = row and row[3]
if type(raw) ~= "string" or raw == "" then return nil end
if not raw:find("/", 1, true) then return { { name = raw, bang = false } }, false end
raw = raw:gsub("\\n", "\n"):gsub("\\r", "")
local out = {}
for seg in raw:gmatch("/cast%s+([^\n]+)") do
local nm = seg:gsub("%b[]%s*", ""):gsub("%s+$", "")
local bang = (nm:sub(1, 1) == "!")
nm = nm:gsub("^!%s*", "")
if nm ~= "" then out[#out + 1] = { name = nm, bang = bang } end
end
if #out == 0 then return nil, raw:find("/use", 1, true) ~= nil end
return out, raw:find("/use", 1, true) ~= nil
end
--[合成ID范围: >8000000 是 Executor 自造 ID(治疗 player/target/focus 各一行), 7000000 是 /petattack]
local function isRawID(id)
return id and id ~= 0 and id ~= 6603 and id < 8000000
end
--[2026-11-05 治疗专精开关粒度: 合成行ID(>8000000, 单位宏每个治疗目标一行)按"技能名"合并成一个勾选项,
-- 与'技能自动释放'的语义(按技能关)一致; 同一技能若另有真实ID行(如奶德回春术)也并入同名分组,
-- 避免一个技能在面板里出现几十条、勾选状态互相冲突]
local synthName = {}
if apl and apl.ActionList then
for _, row in ipairs(apl.ActionList) do
local sid = tonumber(row and row[1])
if sid and sid > 8000000 then
local sps = rowSpells(row)
if sps then
local p
for _, sp in ipairs(sps) do
if not sp.bang and not isAuxSkillName(sp.name) then p = sp.name break end
end
p = p or sps[1].name
if p then synthName[p] = true end
end
end
end
end
if apl and apl.ActionList then
for _, row in ipairs(apl.ActionList) do
local id = tonumber(row and row[1])
--[排除平砍6603和无效ID; 合成ID(>8000000, 治疗player/target/focus各一行)保留——
-- 它们代表不同目标的独立施放场景, 按技能名合并成同一个勾选项]
if id and id ~= 0 and id ~= 6603 then
local spells, hasUse = rowSpells(row)
local primary, anyEx = nil, false
--[2026-11-02 猎人陷阱不全修复: 原 if hasUse then anyEx=true end 假设"带/use的都是爆发辅助宏",
--  对猎人陷阱不成立——陷阱发射器宏: /cast 陷阱发射器：爆炸陷阱 + /use 萨隆邪铁炸弹(raid可选).
--  主技能是陷阱(应展示), /use 只是可选辅助. 修正: 只在主技能名本身命中辅助件关键词时排除;
--  纯 /use 宏(无任何 /cast)也排除, 它们由爆发辅助开关单独管辖]
if spells then
for _, sp in ipairs(spells) do
if isAuxSkillName(sp.name) then
anyEx = true
elseif not sp.bang and not primary then
primary = sp.name
end
end
if not primary and not anyEx then primary = spells[1].name end
elseif hasUse then
-- 纯 /use 宏(无 /cast), 整行排除
anyEx = true
end
if anyEx and id and id ~= 7000000 and off[id] then off[id] = nil end
if primary and not anyEx and id ~= 7000000 then
--[合并键: 优先用行ID(正法术ID/负物品ID都稳定); 合成行ID(>8000000)及其同名真实ID行统一按技能名合并,
-- 7000000(/petattack) 和纯名字行(无有效ID) 回退主技能名]
local key = ((id > 8000000 or synthName[primary]) and ("N" .. primary) or ("R" .. id))
local g = byKey[key]
if not g then
g = { name = primary, ids = {}, icon = row[4], _key = key }
byKey[key] = g
items[#items + 1] = g
end
if not seenId[id] then
seenId[id] = true
g.ids[#g.ids + 1] = id
end
if not g.icon and row[4] then g.icon = row[4] end
end
end
end
local n = #items
for i = 1, n do
local it = items[i]
local r = spellPool[i]
if not r then r = newSpellRow() spellPool[i] = r end
r.st.ids = it.ids
r.st.key = keyNow
r.cb:ClearAllPoints()
r.cb:SetPoint("TOPLEFT", spellHold, "TOPLEFT", 44, -(i - 1) * 24 - 6)
r.icon:ClearAllPoints()
r.icon:SetPoint("TOPLEFT", spellHold, "TOPLEFT", 18, -(i - 1) * 24 - 6)
local tex = resolveRowIcon(it)
if tex then
--[数字型贴图在旧客户端可能不被 SetTexture 接受, pcall 兜底避免刷错]
local okS = pcall(r.icon.SetTexture, r.icon, tex)
if okS then r.icon:Show() else r.icon:Hide() end
else
r.icon:Hide()
end
r.lbl:SetText(clientSkillName(it.name) or it.name)
local on = true
for _, sid in ipairs(it.ids) do
if off[sid] then on = false break end
end
r.cb:SetChecked(on)
if on then r.chk:Show() else r.chk:Hide() end
r.cb:Show()
end
for i = n + 1, #spellPool do
spellPool[i].cb:Hide()
spellPool[i].icon:Hide()
end
spellHold:SetHeight(math.max(1, n * 24 + 8))
spellScroll:SetVerticalScroll(0)
spellDropBtn.text:SetText(("展开技能列表 ▾ (%d)"):format(n))
end
end

spellDropBtn:SetScript("OnClick", function()
if spellPop:IsShown() then hideSpellPop() return end
rebuildSpellPop()
spellPop:ClearAllPoints()
-- 按钮下方放不下整套列表(272px)时改为向上弹出, 避免列表越过屏幕底边
local below = spellDropBtn:GetBottom() or 0
if (below - 272) < 0 then
spellPop:SetPoint("BOTTOMLEFT", spellDropBtn, "TOPLEFT", 0, 0)
else
spellPop:SetPoint("TOPLEFT", spellDropBtn, "BOTTOMLEFT", 0, -2)
end
spellPop:Show()
spellPop:Raise()
end)

popAllOn:SetScript("OnClick", function()
local apl = HuaGuDuo.APL
if apl and apl.key then
db.castOff = db.castOff or {}
db.castOff[apl.key] = {}
rebuildSpellPop()
end
end)
popAllOff:SetScript("OnClick", function()
local apl = HuaGuDuo.APL
if apl and apl.key then
db.castOff = db.castOff or {}
local off = {}
for _, r in pairs(spellPool) do
if r.cb:IsShown() then
for _, sid in ipairs(r.st.ids) do off[sid] = true end
end
end
db.castOff[apl.key] = off
rebuildSpellPop()
end
end)

relayoutBurst = function()
local y = FLOW_Y0
--[2026-11-03 爆发策略区: 模式三选一 + 条件复选 + 最长等待 + 立即爆发 + 实时状态]
policySec(y); y = y - SEC_H
for i, b in ipairs(policyModeBtns) do
b:ClearAllPoints()
b:SetPoint("TOPLEFT", pageDPS, "TOPLEFT", COL1 + (i - 1) * 88, y + 4)
b:Show()
end
y = y - ROW_H
policyHint:ClearAllPoints(); policyHint:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y); policyHint:Show()
y = y - HINT_H

local function placePolicyCb(holder, x, yy)
if not holder then return end
holder.cb:ClearAllPoints()
holder.cb:SetPoint("LEFT", pageDPS, "TOPLEFT", x, yy)
holder.cb:Show()
if holder.lbl then holder.lbl:Show() end
if holder.ref then holder.ref() end
end
placePolicyCb(policyCbs.raid, COL1, y)
placePolicyCb(policyCbs.trinket, COL2, y)
y = y - ROW_H
placePolicyCb(policyCbs.self, COL1, y)
placePolicyCb(policyCbs.avoidBoss, COL2, y)
y = y - ROW_H
placePolicyCb(policyCbs.stagger, COL1, y)
placePolicyCb(policyCbs.hasteGuard, COL2, y)
y = y - ROW_H

policyMaxLbl:ClearAllPoints(); policyMaxLbl:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y + 6); policyMaxLbl:Show()
policySlider:ClearAllPoints(); policySlider:SetPoint("LEFT", pageDPS, "TOPLEFT", COL2, y)
policySlider:SetValue(policyCfg().maxWait or 10)
if policySlider.paintFill then policySlider.paintFill() end
if policySlider.valueLabel then policySlider.valueLabel:SetText(math.floor((policyCfg().maxWait or 10) + 0.5) .. "s") end
policySlider:Show()
policyForceBtn:ClearAllPoints(); policyForceBtn:SetPoint("TOPLEFT", pageDPS, "TOPLEFT", COL2 + 125, y + 4); policyForceBtn:Show()
y = y - ROW_H

policyGapLbl:ClearAllPoints(); policyGapLbl:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y + 6); policyGapLbl:Show()
policyGapSlider:ClearAllPoints(); policyGapSlider:SetPoint("LEFT", pageDPS, "TOPLEFT", COL2, y)
policyGapSlider:SetValue(policyCfg().staggerGap or 2)
if policyGapSlider.paintFill then policyGapSlider.paintFill() end
if policyGapSlider.valueLabel then policyGapSlider.valueLabel:SetText(math.floor((policyCfg().staggerGap or 2) + 0.5) .. "s") end
policyGapSlider:Show()
y = y - ROW_H

policyStatus:ClearAllPoints(); policyStatus:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y); policyStatus:Show()
y = y - HINT_H
updatePolicyModes()

burstSec(y); y = y - SEC_H

local bs0 = getBurstList()
if #bs0 > 0 then
--[2026-10-12 v2.3 修复: 同治疗页, TOPLEFT锚点避免按钮顶部越界与页签重叠]
burstAllOn:ClearAllPoints(); burstAllOn:SetPoint("TOPLEFT", pageDPS, "TOPLEFT", COL2, FLOW_Y0 - 2)
burstAllOff:ClearAllPoints(); burstAllOff:SetPoint("TOPLEFT", pageDPS, "TOPLEFT", COL2 + 46, FLOW_Y0 - 2)
burstAllOn:Show(); burstAllOff:Show()
else
burstAllOn:Hide(); burstAllOff:Hide()
end
burstHint:ClearAllPoints(); burstHint:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y); y = y - HINT_H
local bs = getBurstList(); local n = #bs
for i = 1, TXC.BURST_MAX do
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

auxHead:ClearAllPoints(); auxHead:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
auxHead:SetText("辅助爆发(独立自动开关)"); auxHead:Show(); y = y - HINT_H
autoRacialCb:ClearAllPoints(); autoRacialCb:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
autoTrinketCb:ClearAllPoints(); autoTrinketCb:SetPoint("LEFT", pageDPS, "TOPLEFT", COL2, y)
y = y - ROW_H
autoPotionCb:ClearAllPoints(); autoPotionCb:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
y = y - ROW_H

decisionHead:ClearAllPoints(); decisionHead:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
decisionHead:Show(); y = y - HINT_H
decisionHint:ClearAllPoints(); decisionHint:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y); y = y - HINT_H
--[2026-11-04 禁用AOE归入输出决策区]
aoeCb:ClearAllPoints(); aoeCb:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
aoeCb:Show()
if aoeRefresh then aoeRefresh() end
y = y - ROW_H
local aplD = HuaGuDuo.APL
local dshown = 0
local dkeys = {}
for k in pairs(HuaGuDuo.DecisionMap or {}) do table.insert(dkeys, k) end
--[2026-10-21 导入APL自有开关: 补充枚举apl.config中既不在DecisionMap也不在当前APL
-- BurstDefs/BurstSkills(避免与爆发区复选框重复)的布尔key, 标签回退原始key名.
-- 否则导入APL的WA配置开关虽被存档回灌, 面板却永远不可见/不可编辑, 配置无法影响导入APL]
if aplD and type(aplD.config) == "table" then
local DM = HuaGuDuo.DecisionMap or {}
local burstKeys = {}
local bdef = aplD.BurstSkills
if not (bdef and #bdef > 0) then
bdef = HuaGuDuo.BurstDefs and HuaGuDuo.BurstDefs[aplD.key]
end
if bdef then
for _, e in ipairs(bdef) do
local bk = e and e[1]
if bk then burstKeys[bk] = true end
end
end
--[2026-11-04 治疗坦克改造: 治疗辅助开关已在治疗页展示, 输出决策页不再重复枚举]
local healKeys = {}
local hdef = HuaGuDuo.HealSupportDefs and HuaGuDuo.HealSupportDefs[aplD.key]
if hdef then
for _, e in ipairs(hdef) do
local hk = e and e[1]
if hk then healKeys[hk] = true end
end
end
for k, v in pairs(aplD.config) do
if type(v) == "boolean" and DM[k] == nil and not burstKeys[k] and not healKeys[k] then table.insert(dkeys, k) end
end
end
table.sort(dkeys)

local maxContentH = (UIParent:GetHeight() or 900) * 0.95 - (TXC.TITLE_H + TXC.TABS_H + 24)
local dTruncated = false
for _, key in ipairs(dkeys) do
if aplD and aplD.config and aplD.config[key] ~= nil and type(aplD.config[key]) == "boolean" then
--[2026-10-20 修复输出页按钮重叠: 池满/屏幕截断先判定再计数, dshown只统计实际分配的槽位
-- (原实现计数先于break, 截断时dshown多算1, 且池满超出12个时静默丢弃无任何提示)]
if dshown >= DECISION_MAX then dTruncated = true break end
if (-y) > maxContentH then dTruncated = true break end
dshown = dshown + 1
local cb, lbl, ref = decisionCbs[dshown], decisionLbls[dshown], decisionRefs[dshown]
cb.key = key
local def = HuaGuDuo.DecisionMap[key]
lbl:SetText(clientSkillName(def and def[1] or key))
cb:ClearAllPoints()
cb:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1, y)
local aplV = aplD and aplD.config and aplD.config[key]
--[2026-10-19 质检修复U3: aplV=false时原回退到def默认true, 与getter语义不一致. 显式分支处理]
if aplV ~= nil then cb:SetChecked(aplV == true) else cb:SetChecked(def and def[2] ~= false) end
if ref then ref() end
cb:Show()
y = y - ROW_H
end
end
--[2026-10-20 修复输出页按钮重叠: 决策池原缺未用槽位Hide兜底(爆发/治疗池均有), 从决策项多的
-- 专精或导入APL切到少的后, 多余旧复选框残留原位与下方区块重叠造成排版错乱. 此处统一隐藏]
for i = dshown + 1, DECISION_MAX do
local cb = decisionCbs[i]
if cb then cb.key = nil; cb:Hide() end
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
--[2026-10-31 技能自动释放开关入口: 只占一行(按钮+说明), 勾选列表为点击后展开的浮层]
--[2026-11-04 去掉"技能自动释放"标题方框, "展开技能列表"按钮已说明功能]
spellSecLbl:Hide()
spellDropBtn:ClearAllPoints(); spellDropBtn:SetPoint("TOPLEFT", pageDPS, "TOPLEFT", COL1, y)
spellDropBtn:Show()
spellHint2:ClearAllPoints(); spellHint2:SetPoint("LEFT", pageDPS, "TOPLEFT", COL1 + 158, y + 2)
spellHint2:Show()
y = y - ROW_H
rebuildSpellPop()

syncDecision()
syncBurst()
local contentH = (-y)
pages[4]:SetSize(CFG_W, contentH + 8)
lastContentH[4] = contentH
unifyPanelHeight()
end

--[2026-10-11 v2.3 修复: 治疗页滑块池化——原实现每次relayout都CreateFrame新建滑块+标签,
-- 旧帧永久叠在原位, 拖动新滑块时旧滑块拇指表现为"原地固定滑块". 按标签名索引复用]
local healSliderPool = {}

relayoutHeal = function()
local y = FLOW_Y0
healSec(y); y = y - SEC_H

local hs0 = getHealList()
if #hs0 > 0 then
--[2026-10-12 v2.3 修复: 全开/全关锚到"治疗辅助"标题行右侧; 用TOPLEFT锚点(FLOW_Y0-2), 原LEFT垂直居中锚点使18px按钮顶部越出页面5px与页签下沿重叠, 且旧位置与长说明文字同行压字]
healAllOn:ClearAllPoints(); healAllOn:SetPoint("TOPLEFT", pageHeal, "TOPLEFT", COL2, FLOW_Y0 - 2)
healAllOff:ClearAllPoints(); healAllOff:SetPoint("TOPLEFT", pageHeal, "TOPLEFT", COL2 + 46, FLOW_Y0 - 2)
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

--[2026-10-08 v2.0 UI调整: 加治疗血量阈值设置section, 每个滑块左边加label, 按专精显示]
y = y - 8
healThreshSec(y)
y = y - SEC_H

local usedHealSliders = {}
local function makeHealSlider(labelText, yPos, min, max, step, get, set, fmt)
usedHealSliders[labelText] = true
--[2026-10-21 阈值即时生效: 滑块写入db后立即回灌当前治疗APL的C表阈值(经APL.applyThresholds),
-- 否则改动要等重登才生效; 且原加载期`local db = HuaGuDuoDB`为nil捕获, 阈值实际从未生效]
local setPoke = function(v)
set(v)
local apl = HuaGuDuo.APL
if apl and apl.applyThresholds then apl.applyThresholds(db) end
end
local slot = healSliderPool[labelText]
local s
if slot then
s = makeSlider(pageHeal, COL1 + 130, yPos, min, max, step, get, setPoke, labelText, fmt, slot.s)
slot.lbl:ClearAllPoints()
slot.lbl:SetPoint("LEFT", pageHeal, "TOPLEFT", COL1, yPos + 2)
slot.lbl:SetText(labelText)
slot.lbl:Show()
else
s = makeSlider(pageHeal, COL1 + 130, yPos, min, max, step, get, setPoke, labelText, fmt)
local lbl = pageHeal:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(lbl)
lbl:SetPoint("LEFT", pageHeal, "TOPLEFT", COL1, yPos + 2)
lbl:SetText(labelText)
lbl:SetTextColor(cv(C.textMid))
healSliderPool[labelText] = { s = s, lbl = lbl }
end
end

--[2026-10-08 v2.0 UI调整: 根据专精显示对应的滑块]
--[2026-10-19 质检修复U1: 原裸全局APL恒nil, 改HuaGuDuo.APL]
local aplD = HuaGuDuo.APL
local curKey = aplD and aplD.key or ""

-- 苦修血量阈值（只有戒律牧有）
if curKey == "PRIEST:DISCIPLINE" then
makeHealSlider("苦修血量阈值:", y, 0, 100, 1, function() return db.healThreshold_penance or 50 end, function(v)
db.healThreshold_penance = v
end, function(v) return v .. "%" end); y = y - ROW_H
end

-- 盾血量阈值（只有戒律牧有）
if curKey == "PRIEST:DISCIPLINE" then
makeHealSlider("盾血量阈值:", y, 0, 100, 1, function() return db.healThreshold_shield or 85 end, function(v)
db.healThreshold_shield = v
end, function(v) return v .. "%" end); y = y - ROW_H
end

--[2026-10-20 M14修复: 快速治疗滑块原无专精守卫, 纯DPS专精的治疗页也显示该无效滑块
-- (healThreshold_flash仅5个治疗APL消费: 奶骑/奶萨/奶德/戒律/神牧). 加治疗专精守卫]
-- 快速治疗血量阈值（治疗专精才有）
if curKey == "PALADIN:HOLY" or curKey == "SHAMAN:RESTORATION" or curKey == "DRUID:RESTORATION"
or curKey == "PRIEST:DISCIPLINE" or curKey == "PRIEST:HOLY" then
makeHealSlider("快速治疗血量阈值:", y, 0, 100, 1, function() return db.healThreshold_flash or 50 end, function(v)
db.healThreshold_flash = v
end, function(v) return v .. "%" end); y = y - ROW_H
end

-- 愈合祷言血量阈值（只有戒律牧和神圣牧有）
if curKey == "PRIEST:DISCIPLINE" or curKey == "PRIEST:HOLY" then
makeHealSlider("愈合祷言血量阈值:", y, 0, 100, 1, function() return db.healThreshold_pom or 50 end, function(v)
db.healThreshold_pom = v
end, function(v) return v .. "%" end); y = y - ROW_H
end

-- 坦克血量阈值（只有戒律牧和神圣牧有）
if curKey == "PRIEST:DISCIPLINE" or curKey == "PRIEST:HOLY" then
makeHealSlider("坦克血量阈值:", y, 0, 100000, 1000, function() return db.healThreshold_tank or 40000 end, function(v)
db.healThreshold_tank = v
end, function(v) return v end); y = y - ROW_H
end

--[2026-11-04 治疗坦克改造: 坦克自保/蓝量门控滑块, 写入db.tankCfg并按专精回灌config]
local function tankCfgGet(field, def)
local t = db.tankCfg and db.tankCfg[curKey]
local v = t and t[field]
if v == nil and aplD and aplD.config then v = aplD.config[field] end
if v == nil then v = def end
return v
end
local function tankCfgSet(field, v)
db.tankCfg = db.tankCfg or {}
db.tankCfg[curKey] = db.tankCfg[curKey] or {}
db.tankCfg[curKey][field] = v
if aplD and aplD.config then aplD.config[field] = v end
end
--[2026-11-15 TBC移植: TBC 无死亡骑士, 自保滑块只对防护战/防护骑出现]
if curKey == "PALADIN:PROTECTION" or curKey == "WARRIOR:PROTECTION" then
local defSelfSave = 35
if curKey == "WARRIOR:PROTECTION" then defSelfSave = 30 end
makeHealSlider("自保触发血量:", y, 5, 70, 5,
function() return tankCfgGet("selfSaveHealthPercent", defSelfSave) end,
function(v) tankCfgSet("selfSaveHealthPercent", v) end,
function(v) return v .. "%" end); y = y - ROW_H
end
if curKey == "PALADIN:PROTECTION" then
--[2026-11-15 TBC移植: 只对APL实际声明且消费的字段出滑块(TBC防护骑无命令圣印AOE循环,
-- 该滑块会写进永不读取的config → 隐藏, 避免"有按钮无效果")]
if aplD and aplD.config and type(aplD.config.consecrationManaPercent) == "number" then
makeHealSlider("奉献蓝量门控:", y, 0, 100, 5,
function() return tankCfgGet("consecrationManaPercent", 30) end,
function(v) tankCfgSet("consecrationManaPercent", v) end,
function(v) return v .. "%" end); y = y - ROW_H
end
if aplD and aplD.config and type(aplD.config.avengersShieldManaPercent) == "number" then
makeHealSlider("复仇盾蓝量门控:", y, 0, 100, 5,
function() return tankCfgGet("avengersShieldManaPercent", 0) end,
function(v) tankCfgSet("avengersShieldManaPercent", v) end,
function(v) return v .. "%" end); y = y - ROW_H
end
if aplD and aplD.config and type(aplD.config.commandSealAoeCount) == "number" then
makeHealSlider("命令圣印怪数:", y, 2, 6, 1,
function() return tankCfgGet("commandSealAoeCount", 3) end,
function(v) tankCfgSet("commandSealAoeCount", v) end,
function(v) return v end); y = y - ROW_H
end
end

--[2026-10-11 v2.3 隐藏本次relayout未用到的池内滑块(专精切换后数量变化)]
for k, p in pairs(healSliderPool) do
if not usedHealSliders[k] then
p.s:Hide()
p.lbl:Hide()
end
end

syncHeal()
local contentH = (-y)
pages[5]:SetSize(CFG_W, contentH + 8)
lastContentH[5] = contentH
unifyPanelHeight()
end
relayoutBurst()
relayoutHeal()

clampCfg = function()
local ucx, ucy = UIParent:GetCenter()
if not (ucx and ucy) then return end
local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
if not (sw and sh) then return end

local us = db.cfgScale
if not us or us <= 0.1 or us > 4 then
us = 1
db.cfgScale = 1
end
--[2026-10-21 修复面板超出屏幕/拖到左下角被吸附卡死: 原仅在h>sh时SetHeight硬缩(宽度不管, 且内容溢出被裁),
-- 面板有效尺寸>=屏幕时四边钳制把每次拖拽都吸回同一位置→无法再拖. 改为按屏幕等比压缩scale,
-- 保证面板永远小于屏幕, 钳制只在单边生效, 拖拽不再被吸住]
local uw = cfg:GetWidth() or 400
local uh = cfg:GetHeight() or 560
local fit = math.min((sw * 0.98) / uw, (sh * 0.95) / uh)
--[2026-10-21 审查修复#3: 自动适配结果只作运行时缩放, 不再回写db.cfgScale——
-- 原写法会在小窗口/高面板时把用户手动设定的缩放偏好永久压低, 恢复大窗口后也无法还原;
-- db.cfgScale 仅由用户拖拽右下角角块时写入(UI.lua grip OnMouseUp)]
if fit < us then
us = math.max(fit, 0.4)
end
cfg:SetScale(us)

local w = uw * us
local h = uh * us
--[2026-11-01 拖动对齐修复: 一律以"当前实际屏幕位置"为基准, 只有真的越界时才重锚 ——
-- 正常松手完全不发生 ClearAllPoints/SetPoint, 因此不会回弹; 最小可见量下调到 20px,
-- 与悬浮图标的"拖到哪停哪"保持一致]
local x, y = cfg:GetCenter()
local needAnchor = false
if not (x and y) then
--[面板首次显示尚未锚定: 用存档偏移兜底, 并强制锚定一次]
x, y = ucx + (db.cfgX or 0) * us, ucy + (db.cfgY or 0) * us
needAnchor = true
end
local ncx, ncy = x, y
local MIN_VIS = 20
if ncx + w/2 < MIN_VIS then ncx = MIN_VIS - w/2 end
if ncx - w/2 > sw - MIN_VIS then ncx = sw - MIN_VIS + w/2 end
if ncy + h/2 < MIN_VIS then ncy = MIN_VIS - h/2 end
if ncy - h/2 > sh - MIN_VIS then ncy = sh - MIN_VIS + h/2 end
--[2026-11-03 材质重制: 标题猫头鹰+印章挂在窗体上方约112px(随cfgScale缩放), 原clamp只算窗框自身,
-- 768p 居中打开时顶部品牌会被截断; 只有整组(窗+上挂件)确实放得下时才下压, 不会把底部挤出屏]
local chromeTop = 112 * us
if (h + chromeTop + 4) <= (sh - MIN_VIS) then
local topNeed = h/2 + chromeTop + 4
if ncy < topNeed then ncy = topNeed end
end
--[2026-11-01 修复面板飞出屏幕: SetPoint 偏移是物理像素、不随 frame scale 缩放，不能再除以 us；
-- 原写法在 cfgScale=0.7 时把偏移放大 1/0.7，clamp 后仍落在屏幕外，表现为"打不开配置"]
db.cfgX = ncx - ucx
db.cfgY = ncy - ucy
if needAnchor or ncx ~= x or ncy ~= y then
cfg:ClearAllPoints()
cfg:SetPoint("CENTER", UIParent, "CENTER", db.cfgX, db.cfgY)
end
cfg:Show()
end

cfg:SetScale(db.cfgScale or 1)
--[2026-11-01 默认打开位置固定屏幕正中: 直接按存档偏移(默认0,0)居中锚定, 不再留待clampCfg首次显示兜底]
cfg:SetPoint("CENTER", UIParent, "CENTER", db.cfgX or 0, db.cfgY or 0)

local tip = cfg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(tip)
--[2026-11-01 底边距6→92，移到免责声明上方，不再压金属下边框/与声明重叠]
tip:SetPoint("BOTTOMLEFT", cfg, "BOTTOMLEFT", 20, 92)
tip:SetTextColor(cv(C.textMid))
tip:SetText("高级诊断: /hgd diag 检测对比: /hgd detect")
--[2026-11-01 高级诊断行与作者行只在基本页(页签1)显示, 其它页签底部留白不再有这两行]
UI.syncFooter = function(i)
local basic = (i == 1)
tip:SetShown(basic)
authorShadow:SetShown(basic)
authorText:SetShown(basic)
end
UI.syncFooter(activePage)

--[2026-10-21 D05: 构建完成后回填UI导出(config/showPage), 与原加载期导出一致]
UI.config = cfg
UI.showPage = showPage
end
--[2026-10-21 D05整改: 幂等确保面板已构建——/hgd打开/UI.openConfig/导入设置/诊断命令等首次读写面板前调用.
-- 构建仅CreateFrame普通框架, 非受保护, 战斗中首次打开也安全; 拖拽/缩放原有InCombatLockdown守卫不变]
local function ensureConfig()
if cfg then return end
buildConfig()
end

SLASH_HUAGUDUO1 = "/hgd"
SLASH_HUAGUDUO2 = "/ly"
SlashCmdList["HUAGUDUO"] = function(msg)
--[2026-10-20 M6修复: msg整体lower会破坏大小写敏感参数——shadow的区域名(WA.GetRegion按原名精确查)、
-- import的设置串(含keybind=F8等大写值)、apl的方案id. 保留原文rawMsg供取参, 命令分发仍走lower]
local rawMsg = msg or ""
msg = rawMsg:lower()
if msg == "" or msg == "open" or msg == "cfg" or msg == "panel" or msg == "config" then
ensureConfig()
cfg:ClearAllPoints()
cfg:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
cfg:Show()
showPage(activePage)
elseif msg == "help" or msg == "?" then
print("花咕朵: /hgd 打开配置面板")
print("花咕朵: /hgd diag 专精诊断 /hgd detect 施放对比 /hgd data 数据诊断 /hgd status 实时状态 /hgd rec 推荐刷新记录 /hgd mech 机制诊断 /hgd ab on|off|report 真机A/B /hgd cd 冷却圈判定")
print("花咕朵: /hgd test 查看APL状态 /hgd test w 监控推荐10秒 /hgd export 导出设置 /hgd import <串> 导入设置 /hgd evalfloor <ms> 空闲求值下限")
--[2026-10-14 外部APL导入: help补充apl命令组说明]
print("花咕朵: /hgd apl list 查看方案 /hgd apl use <id> 切换方案 /hgd apl delete <id> 删除导入方案")
--[2026-10-15 外部APL导入: help补充shadow影子双跑说明]
print("花咕朵: /hgd shadow start [WA区域名] 影子双跑 /hgd shadow stop|report|status")
--[2026-10-21 4.2新增: help补充T1/T2功能命令组说明]
print("花咕朵: /hgd timeline BOSS战时间轴 /hgd raidcd [on|off] 团队CD监视 /hgd profile <名> 切换档案 /hgd apply <短码> 导入短码")
--[2026-10-21 4.2回归修复: 提示音默认关闭, 补命令开关(面板暂无音效控件)]
print("花咕朵: /hgd sound [on|off] 推荐提示音(斩杀/爆发/资源溢出, 默认关闭)")
--[2026-10-21 T3新增: 复盘评分与自定义规则入口]
print("花咕朵: /hgd report 战斗复盘评分 /hgd rules 自定义规则编辑器")
--[2026-11-12 彻底移除序列模式: /hgd loop 命令已下架]
--[2026-11-06 事件触发索引(惩戒骑试点)已于2026-11-12移除: 惩戒骑放弃固定循环, 始终走APL优先级]
--[2026-10-08 v2.0 调试工具: 一键环境采集, 输出到文件]
--[2026-11-06 A/B对照: 关闭本轮"快速切换"补丁, 回到4.4原始优先级行为]
elseif msg == "fast" then
Executor.noFastSwitch = not Executor.noFastSwitch
print("花咕朵: 快速切换补丁 = " .. (Executor.noFastSwitch and "已关闭 (4.4 原始行为)" or "已开启"))
print("   切换一次后对比手感: /hgd fast 可来回切换")
elseif msg == "dispatch" or msg:sub(1, 9) == "dispatch " then
--[2026-11-13 安全按钮直投 A/B开关(真机回归用)]
local sub = msg:match("^dispatch%s+(%S+)") or ""
local function ddState()
local ex = HuaGuDuo.Executor or {}
return (ex.useDirectDispatch ~= false) and "开启" or "关闭"
end
if sub == "on" then
db.useDirectDispatch = true
if HuaGuDuo.Executor then HuaGuDuo.Executor.useDirectDispatch = true end
elseif sub == "off" then
db.useDirectDispatch = false
if HuaGuDuo.Executor then HuaGuDuo.Executor.useDirectDispatch = false end
end
local ex = HuaGuDuo.Executor or {}
print("花咕朵: 安全按钮直投 = " .. ddState())
print(string.format("   直投尝试=%s 成功=%s 陈旧兜底=%s 最近失败原因=%s", tostring(ex._ddTry or 0), tostring(ex._ddOK or 0), tostring(ex._staleCover or 0), tostring(ex._ddWhy or "-")))
print("   用法: /hgd dispatch on|off (关闭=回退旧GAP派发, 用于真机A/B对比)")
elseif msg == "ab" or msg:sub(1, 3) == "ab " then
--[2026-11-13 真机A/B回归: 一条命令切换派发模式并清零计数, 打完一轮用 report 输出对比数据]
local sub = msg:match("^ab%s+(%S+)") or ""
local ex = HuaGuDuo.Executor or {}
if sub == "on" or sub == "off" then
db.useDirectDispatch = (sub == "on")
ex.useDirectDispatch = db.useDirectDispatch
ex._abActive = true
ex._abStartT = GetTime()
ex._abClicks = 0
ex._abCasts = 0
ex._ddTry = 0
ex._ddOK = 0
ex._ddWhy = nil
print(string.format("花咕朵[A/B] 安全按钮直投=%s, 计数已清零, 开始战斗吧 (结束输入 /hgd ab report)",
sub == "on" and "开启" or "关闭(兼容模式: 保留旧队列扫掠)"))
if sub == "off" then
print("花咕朵: [降级] 关闭直投仅用于排查受保护调用; 载荷仍按当前推荐更新, 但不保证零失败, 长期请用 /hgd ab on")
end
elseif sub == "report" or sub == "stop" then
local dur = ex._abStartT and (GetTime() - (ex._abStartT or GetTime())) or 0
ex._abActive = false
print(string.format("花咕朵[A/B] 直投=%s 时长=%.0fs 点击=%s 施放=%s 直投尝试=%s 成功=%s 最近失败=%s",
(ex.useDirectDispatch ~= false) and "开启" or "关闭(GAP)", dur,
tostring(ex._abClicks or 0), tostring(ex._abCasts or 0),
tostring(ex._ddTry or 0), tostring(ex._ddOK or 0), tostring(ex._ddWhy or "-")))
print("   对比口径: 同样时长/同一套按键频率下, 施放次数与本条数据越稳定越好; /hgd castlog 可看重复施放")
else
print("花咕朵[A/B] 用法: /hgd ab on|off 开始一轮(自动清零), /hgd ab report 结束并输出对比数据")
end
elseif msg == "cd" then
--[2026-11-13 诊断: HUD冷却圈=GCD转圈(不画技能CD), 这里给出最近绘制与当前探针数值]
local lcd = UI._lastCd or {}
local id = lcd.id or (Executor and Executor.lastSpellID) or 0
local nm = id ~= 0 and (GetSpellInfo(id) or tostring(id)) or "无推荐"
local nowT = GetTime()
local gs, gd = GetSpellCooldown(61304)
local s0, d0 = GetSpellCooldown(id)
local function rem(s, d) if not s or not d or d <= 0 then return 0 end return math.max(0, s + d - nowT) end
print(string.format("花咕朵[CD] 推荐=%s(%s)", tostring(nm), tostring(id)))
print(string.format("   转圈(GCD): 最近=%.2f/%.2f 剩余=%.2f | 当前探针=%.2f/%.2f 剩余=%.2f",
lcd.s or 0, lcd.d or 0, rem(lcd.s, lcd.d), gs or 0, gd or 0, rem(gs, gd)))
print(string.format("   技能自身CD=%.2f/%.2f 剩余=%.2f (仅用于暗化) | 暗化=%s",
s0 or 0, d0 or 0, rem(s0, d0), lcd.dim and "是" or "否"))
elseif msg == "evalfloor" then
--[2026-11-13 性能开关: GCD空闲期APL周期求值下限(毫秒). 0=每帧(旧行为), 建议50]
local arg = msg:match("^evalfloor%s+(%d+)$")
if arg then
HuaGuDuoDB.idleEvalFloor = (tonumber(arg) or 0) / 1000
end
print(string.format("花咕朵: 空闲期求值下限 = %d ms (0=每帧求值)", math.floor((HuaGuDuoDB.idleEvalFloor or 0) * 1000 + 0.5)))
print("   用法: /hgd evalfloor 50 设置50ms; /hgd evalfloor 0 恢复每帧")
elseif msg == "env" then
print("花咕朵[env] 开始采集客户端环境信息...")
local o = {}
o[#o+1] = "=== 1. 客户端基本信息 ==="
o[#o+1] = string.format("游戏版本=%s", (GetBuildInfo and select(1, GetBuildInfo())) or "未知")
o[#o+1] = string.format("玩家=%s 职业=%s 等级=%d",
UnitName("player") or "未知",
UnitClass("player") or "未知",
UnitLevel("player") or 0)
o[#o+1] = string.format("GCD基础=%.2f秒", Engine and Engine.GCD_BASE or 1.5)

o[#o+1] = "=== 2. API存在性检查 ==="
local apis = {
"IsEncounterInProgress", "C_UnitAuras", "C_Spell", "C_Container",
"UnitBuff", "UnitDebuff", "GetSpellCooldown", "GetSpellInfo",
"IsSpellInRange", "UnitPower", "UnitPowerMax", "GetComboPoints",
"GetShapeshiftForm", "IsPlayerSpell", "UnitAffectingCombat",
"UnitIsDeadOrGhost", "UnitCanAttack", "UnitIsUnit",
}
for _, api in ipairs(apis) do
local exists = _G[api] ~= nil
o[#o+1] = string.format("  %s = %s", api, exists and "存在" or "不存在")
end

o[#o+1] = "=== 3. 关键技能spellID验证 (全职业) ==="
local allTestIDs = {
-- 惩戒骑
[35395]="十字军打击", [53408]="智慧审判", [53385]="神圣风暴", [48819]="奉献", [48801]="驱邪术", [24239]="复仇者之盾",
-- 防骑
[61490]="正义之锤", [53600]="复仇圣印",
-- 冰DK
[51425]="湮没", [55268]="冰霜打击", [49909]="冰冷触摸", [49921]="暗影打击", [50842]="传染", [55095]="冰霜疫病", [55078]="血之疫病", [49184]="凛风冲击",
-- 兽王猎
[4998]="杀戮命令", [19574]="狂野怒火", [34026]="野兽之心",
-- 毁灭术
[47811]="献祭", [47813]="腐蚀术", [17962]="燃烧", [686]="暗影箭",
-- 通用
[61304]="GCD",
}
--[2026-10-15 外部APL导入: L0泰坦服魔改ID核实(旧版光环系WA引用的1298xxx系列)
-- 需确认这些ID在泰坦客户端真实存在且对应预期技能名]
local titanTestIDs = {
[1298728]="祈求圣光(技能)",
[1299090]="正义层数(buff)",
[1298723]="裁决爆发/神圣意志(buff)",
[1299086]="重担(debuff)",
[1298725]="虔诚层数(buff)",
}
for id, expectedName in pairs(allTestIDs) do
local actualName = GetSpellInfo(id)
o[#o+1] = string.format("  %d: 期望=%s 实际=%s %s",
id, expectedName, tostring(actualName),
actualName == expectedName and "OK" or "!!!不匹配!!!")
end
o[#o+1] = "=== 3b. 泰坦服魔改ID核实 ==="
for id, expectedName in pairs(titanTestIDs) do
local actualName = GetSpellInfo(id)
local mark
if actualName == nil then mark = "!!!不存在!!!"
elseif actualName == expectedName then mark = "OK"
else mark = "名称不符(仅供参考)" end
o[#o+1] = string.format("  %d: 预期=%s 实际=%s %s",
id, expectedName, tostring(actualName), mark)
end

o[#o+1] = "=== 4. 资源系统验证 (全部) ==="
local powerTypes = {
[0]="法力", [1]="怒气", [2]="集中值", [3]="能量", [6]="符文能量", [9]="圣能",
}
for pType, pName in pairs(powerTypes) do
local cur = UnitPower("player", pType)
local max = UnitPowerMax("player", pType)
o[#o+1] = string.format("  [%d] %s: %d/%d", pType, pName, cur, max)
end
o[#o+1] = string.format("  连击点: %d", GetComboPoints("player", "target"))

o[#o+1] = "=== 5. 形态/姿态/战斗状态验证 ==="
o[#o+1] = string.format("  ShapeshiftForm=%d", GetShapeshiftForm())
o[#o+1] = string.format("  战斗中=%s", tostring(UnitAffectingCombat("player")))
o[#o+1] = string.format("  休息=%s", tostring(IsResting()))
o[#o+1] = string.format("  移动速度=%.0f", GetUnitSpeed("player") or 0)
o[#o+1] = string.format("  施法中=%s", tostring(UnitCastingInfo("player") ~= nil))
o[#o+1] = string.format("  引导中=%s", tostring(UnitChannelInfo("player") ~= nil))

o[#o+1] = "=== 6. 距离检测验证 ==="
if UnitExists("target") then
o[#o+1] = string.format("  目标=%s", UnitName("target"))
o[#o+1] = string.format("  近战范围(攻击)=%s", tostring(IsSpellInRange("攻击", "target") == 1))
o[#o+1] = string.format("  远程范围(射击)=%s", tostring(IsSpellInRange("射击", "target") == 1))
end

o[#o+1] = "=== 6. 玩家所有BUFF列表 (含原始字段) ==="
for i = 1, 40 do
local name, _, count, _, duration, exp, source = UnitBuff("player", i)
if not name then break end
local remain = exp and exp > 1 and math.floor((exp - GetTime())*10)/10 or 0
o[#o+1] = string.format("  [%d] %s x%d dur=%s exp=%s remain=%.1f",
i, name, count or 1, tostring(duration), tostring(exp), remain or 0)
end

o[#o+1] = "=== 7. 目标所有DEBUFF列表 ==="
if UnitExists("target") then
for i = 1, 40 do
local name, _, count, _, duration, exp, source = UnitDebuff("target", i)
if not name then break end
local remain = exp and exp > 1 and math.floor((exp - GetTime())*10)/10 or 0
o[#o+1] = string.format("  [%d] %s x%d 剩余=%.1f秒", i, name, count or 1, remain or 0)
end
else
o[#o+1] = "  (无目标)"
end

--[2026-10-08 v2.0 调试工具: 输出到SavedVariables, 直接从文件读]
local content = table.concat(o, "\n")
HuaGuDuoDB = HuaGuDuoDB or {}
HuaGuDuoDB.envReport = content
if WriteFile then
WriteFile("HuaGuDuo_env.txt", content, true)
print("花咕朵[env] 已输出到文件: HuaGuDuo_env.txt")
end
print("花咕朵[env] 也已保存到SavedVariables, 路径: WTF\\Account\\你的账号\\SavedVariables\\HuaGuDuo.lua")
print("花咕朵[env] 请退出游戏后, 打开上面那个文件, 把HuaGuDuoDB.envReport内容发给我")
print("花咕朵: /hgd aura <spellID> 对比buff/debuff检测 /hgd cd <spellID> 对比技能CD检测")
elseif msg:match("^shadow") then
--[2026-10-15 外部APL导入: 影子双跑命令组(Shadow.lua, 原插件WA正常显示+花咕朵静默比对)]
local sub, rest = rawMsg:match("^%S+%s*(%S*)%s*(.-)$")
if HuaGuDuo.Shadow then HuaGuDuo.Shadow.cmd(sub, rest) else print("花咕朵[shadow] 模块未加载") end
elseif msg:match("^aura%s") then
--[2026-10-08 v2.0 调试工具: buff/debuff检测对比]
local id = tonumber(msg:match("^aura%s+(%d+)$"))
if not id then print("花咕朵[aura] 用法: /hgd aura <spellID>"); return end
local name = GetSpellInfo(id)
print(string.format("=== 检测 spellID=%d name=%s ===", id, name or "未知"))
-- 方式1: Engine.getBuff
if Engine and Engine.getBuff then
local dur, cnt = Engine.getBuff("player", id, "HELPFUL|PLAYER")
print(string.format("Engine.getBuff(player): dur=%s cnt=%s", tostring(dur), tostring(cnt)))
end
-- 方式2: C_UnitAuras
if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
local found = false
for i = 1, 100 do
local ok, info = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
if not ok or not info then break end
if info.spellId == id then
print(string.format("C_UnitAuras(player): name=%s count=%s dur=%s exp=%s src=%s",
tostring(info.name), tostring(info.applications), tostring(info.duration),
tostring(info.expirationTime), tostring(info.sourceUnit)))
found = true
break
end
end
if not found then print("C_UnitAuras(player): 未找到") end
else
print("C_UnitAuras: 不可用")
end
-- 方式3: UnitBuff经典API
local found3 = false
for i = 1, 100 do
local n, _, c, _, d, e, s = UnitBuff("player", i, "PLAYER")
if not n then break end
if n == name then
print(string.format("UnitBuff(player): name=%s count=%s dur=%s exp=%s src=%s",
tostring(n), tostring(c), tostring(d), tostring(e), tostring(s)))
found3 = true
break
end
end
if not found3 then print("UnitBuff(player): 未找到") end
-- 目标debuff
print("--- 目标DEBUFF ---")
if UnitExists("target") then
if Engine and Engine.getDebuff then
local dur2, cnt2 = Engine.getDebuff("target", id, "HARMFUL|PLAYER")
print(string.format("Engine.getDebuff(target): dur=%s cnt=%s", tostring(dur2), tostring(cnt2)))
end
if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
local found4 = false
for i = 1, 100 do
local ok, info = pcall(C_UnitAuras.GetAuraDataByIndex, "target", i, "HARMFUL")
if not ok or not info then break end
if info.spellId == id then
print(string.format("C_UnitAuras(target): name=%s count=%s dur=%s exp=%s src=%s",
tostring(info.name), tostring(info.applications), tostring(info.duration),
tostring(info.expirationTime), tostring(info.sourceUnit)))
found4 = true
break
end
end
if not found4 then print("C_UnitAuras(target): 未找到") end
end
local found5 = false
for i = 1, 100 do
local n, _, c, _, d, e, s = UnitDebuff("target", i, "PLAYER")
if not n then break end
if n == name then
print(string.format("UnitDebuff(target): name=%s count=%s dur=%s exp=%s src=%s",
tostring(n), tostring(c), tostring(d), tostring(e), tostring(s)))
found5 = true
break
end
end
if not found5 then print("UnitDebuff(target): 未找到") end
end
elseif msg:match("^cd%s") then
--[2026-10-08 v2.0 调试工具: 技能CD检测对比]
local id2 = tonumber(msg:match("^cd%s+(%d+)$"))
if not id2 then print("花咕朵[cd] 用法: /hgd cd <spellID>"); return end
local name2 = GetSpellInfo(id2)
print(string.format("=== CD检测 spellID=%d name=%s ===", id2, name2 or "未知"))
if Engine and Engine.getSpellCD then
print(string.format("Engine.getSpellCD: %s", tostring(Engine.getSpellCD(id2))))
end
local s, d = GetSpellCooldown(id2)
print(string.format("GetSpellCooldown: start=%s dur=%s remain=%s", tostring(s), tostring(d), tostring(d and s and (d - (GetTime() - s)) or 0)))
if C_Spell and C_Spell.GetSpellCooldown then
local ok, c = pcall(C_Spell.GetSpellCooldown, id2)
if ok and c then
print(string.format("C_Spell.GetSpellCooldown: start=%s dur=%s", tostring(c.startTime), tostring(c.duration)))
end
end
elseif msg == "export" then

local parts = {}
local scalars = { "enabled","keybind","keybind2","keybindCycle","scale","alpha","showCD","showName","showBorder","dimCooldown","showIcon","lockPos","autoRacial","autoTrinket","autoPotion","disableAOE","behindFinderEnabled" }
for _, k in ipairs(scalars) do
local v = db[k]
if v ~= nil then parts[#parts+1] = k .. "=" .. tostring(v) end
end
print("花咕朵[导出] 复制以下设置串, 换角色后执行: /hgd import <串>")
print("花咕朵[导出] " .. table.concat(parts, " "))
elseif msg == "import" or msg:match("^import%s") then

local arg = rawMsg:match("^%S+%s+(.+)$")
if not arg or arg == "" then print("花咕朵[导入] 用法: /hgd import <导出的设置串>"); return end
--[2026-10-20 L1修复: 导入串key原样写入db, 任意key注入(如meta=x)会让migrateConfig把meta当表索引而崩溃.
-- 仅接受与导出一致的标量白名单key, 其余静默跳过]
local importAllow = { enabled=true,keybind=true,keybind2=true,keybindCycle=true,scale=true,alpha=true,showCD=true,showName=true,showBorder=true,dimCooldown=true,showIcon=true,lockPos=true,autoRacial=true,autoTrinket=true,autoPotion=true,disableAOE=true,behindFinderEnabled=true }
for k, v in string.gmatch(arg, "([%w_]+)=([^%s]+)") do
if not importAllow[k] then
-- 非白名单key跳过
elseif v == "true" then db[k] = true
elseif v == "false" then db[k] = false
elseif tonumber(v) then db[k] = tonumber(v)
else db[k] = v end
end
panel:SetSize(58 * (db.scale or 1), 58 * (db.scale or 1)); resizeCastBtn(); applyPanelAlpha(db.alpha or 0.6); applyBrandScale(db.scale or 1)
if db.showIcon == false then panel:Hide() else panel:Show() end
if Executor and Executor.setKeybind then Executor.setKeybind(db.keybind or "F8") end
if Executor and Executor.setKeybind2 then Executor.setKeybind2(db.keybind2) end
if Executor and Executor.setKeybindCycle then Executor.setKeybindCycle(db.keybindCycle) end
if Executor and Executor.setEnabled then Executor.setEnabled(db.enabled ~= false) end
--[2026-10-21 D05: 导入后同步控件勾选态, 需确保面板已构建(原加载期已建好, 惰性化后此处补建)]
ensureConfig()
bindBtn.text:SetText("按键绑定1: " .. tostring(db.keybind or "F8"))
bindBtn2.text:SetText("按键绑定2: " .. tostring(db.keybind2 or "未设置"))
bindBtn3.text:SetText("切换APL: " .. tostring(db.keybindCycle or "未设置"))
scaleSlider:SetValue(db.scale or 1); alphaSlider:SetValue(db.alpha or 0.6)
showCb:SetChecked(db.showCD ~= false); nameCb:SetChecked(db.showName ~= false)
if borderCb then borderCb:SetChecked(db.showBorder ~= false) end
dimCb:SetChecked(db.dimCooldown ~= false); showIconCb:SetChecked(db.showIcon ~= false); lockCb:SetChecked(db.lockPos == true)
enableCb:SetChecked(db.enabled ~= false)
aoeCb:SetChecked(db.disableAOE == true)
HuaGuDuo.migrateConfig(db)
print("花咕朵[导入] 设置已应用")
elseif msg == "wf" then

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

local sf, sfi = GetShapeshiftForm(), GetShapeshiftFormID()
local inTree = sfi == 2
print(string.format("花咕朵[tree] 形态检测 GetShapeshiftForm()=%s GetShapeshiftFormID()=%s isTreeForm=%s", tostring(sf), tostring(sfi), tostring(inTree)))

local tn = GetSpellInfo(33891) or ""
print("花咕朵[tree] 树形态光环诊断 GetSpellInfo(33891)=" .. tostring(tn))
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
print(string.format(" C命中[%d] name=%q id=%s dur=%s exp=%s", idx, tostring(info.name), tostring(info.spellId), tostring(info.duration), tostring(info.expirationTime)))
end
end
idx = idx + 1
if idx > 200 then break end
end
end
print(" C_UnitAuras(HELPFUL)命中=" .. foundC)
local index = 1
while true do
--[2026-10-15 光环元组修复: retail布局spellId在#10, 原取#11读到的是canApplyAura(布尔)→id恒true, dur/exp取位本就正确]
local name, _, _, _, dur, exp, _, _, _, spellID = UnitBuff("player", index)
if not name then break end
local nm = name .. ""
local hit = (spellID and spellID == 33891) or (tn ~= "" and (nm:find(tn, 1, true) or (nm:gsub("%s","") == tn:gsub("%s",""))))
if hit then
foundU = foundU + 1
if foundU <= 5 then
print(string.format(" U命中[%d] name=%q id=%s dur=%s exp=%s", index, tostring(name), tostring(spellID), tostring(dur), tostring(exp)))
end
end
index = index + 1
if index > 200 then break end
end
print(" UnitBuff命中=" .. foundU)
elseif msg == "db" then
print("花咕朵: [内存db] 键位=" .. tostring(db.keybind) .. " 缩放=" .. tostring(db.scale) .. " 透明度=" .. tostring(db.alpha))
elseif msg == "ui" then

local frames = { "HuaGuDuoPanel", "HuaGuDuoConfig", "HuaGuDuoCooldown", "HuaGuDuoBridge" }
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

if cfg then
for i = 1, cfg:GetNumChildren() do
local c = select(i, cfg:GetChildren())
local cn = c and c:GetName() or "(无名)"
local ct = c and (c:GetObjectType() or "?")
local cs = c and c:IsShown() and "显示" or "隐藏"
print(string.format("花咕朵[ui] cfg子 #%d name=%s type=%s %s", i, cn, ct, cs))
end
else
--[2026-10-21 D05: 面板惰性化后未打开过时cfg为nil, 如实报告而非报错]
print("花咕朵[ui] cfg 尚未创建(配置面板惰性加载, 首次 /hgd 打开后才有子控件)")
end

local _ex = HuaGuDuo.Executor
print("花咕朵[ui] 主面板状态: IsShown=" .. tostring(panel:IsShown())
.. " showIcon=" .. tostring(db.showIcon)
.. " enabled=" .. tostring(db.enabled)
.. " Executor存在=" .. tostring(_ex ~= nil))
local _panelL, _panelT = panel:GetLeft(), panel:GetTop()
local _ux, _uy = UIParent:GetWidth(), UIParent:GetHeight()
print("花咕朵[ui] 位置: left=" .. tostring(_panelL) .. " top=" .. tostring(_panelT)
.. " 屏=" .. tostring(_ux) .. "x" .. tostring(_uy)
.. " (越界即图标跑出屏外)")
print("花咕朵[ui] 以上为主面板帧布局信息, 供位置异常排查")
elseif msg == "diag" then
if HuaGuDuo.APLLoader and HuaGuDuo.APLLoader.Debug then HuaGuDuo.APLLoader.Debug() end
local cls = HuaGuDuo.APLLoader and HuaGuDuo.APLLoader.GetClassToken() or "?"
local spec = HuaGuDuo.APLLoader and HuaGuDuo.APLLoader.GetSpecName() or "?"
print("花咕朵: 职业=" .. tostring(cls) .. " 专精=" .. tostring(spec) .. (HuaGuDuo.APL and " 循环已挂载" or " 循环未挂载"))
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
_extra = " [父链] " .. table.concat(_pp, " <- ")
end
table.insert(_out, string.format("%s%s=%q @(%.0f,%.0f) %.0fx%.0f%s",
string.rep(" ", _dep or 0), _r:GetName() or "(无名)", _tx,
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
if cfg then
_scanText(cfg, "cfg", _lines, 0)
else
--[2026-10-21 D05: 面板惰性化后未打开过时cfg为nil, 如实记录]
table.insert(_lines, "(尚未创建, 惰性加载)")
end
for _, _line in ipairs(_lines) do print(_line) end
print("花咕朵[ui] 以上为两个面板全部可见文本, 供显示异常排查")
elseif msg == "status" then
if not Executor then print("花咕朵: Executor未初始化") return end
local now = GetTime()
local cr = Executor.castLockUntil and (Executor.castLockUntil - now) or 0
local dd = Executor.lastCastDedupUntil and (Executor.lastCastDedupUntil - now) or 0
local pos = HuaGuDuo.DebugSnapshot --[2026-10-21 B06整改: 原_G.HuaGuDuo_Snapshot, 随Executor改挂命名表]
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
elseif msg == "mech" then
--[2026-11-01 机制层诊断: 实时重算当前BOSS机制窗口(不走0.2s缓存), 并输出本次登录命中统计]
local MECH = HuaGuDuo.Mechanism
if not MECH or not MECH.GetStatus then print("花咕朵[机制] 机制层未加载(检查 toc 是否包含 HGD_Mechanism.lua)") return end
local st = MECH.GetStatus()
print("花咕朵[机制] 开关=" .. (st.enabled and "开" or "关") .. " 当前目标=" .. tostring(st.unit) .. " npcID=" .. tostring(st.npcID) .. " BOSS库收录=" .. (st.inBossLib and "是" or "否"))
if #st.windows == 0 then
print("花咕朵[机制] 当前无生效机制窗口")
else
for _, w in ipairs(st.windows) do
print(string.format("花咕朵[机制] 生效中: [%s] %s(%d) 判定来源=%s", w.kind, w.name, w.spellID, w.source))
end
end
if MECH.lastHit then
print(string.format("花咕朵[机制] 最近命中: [%s] %d @%.1f秒", MECH.lastHit.kind, MECH.lastHit.spellID, MECH.lastHit.t))
else
print("花咕朵[机制] 最近命中: 无")
end
print(string.format("花咕朵[机制] 本次登录累计: stop=%d suppress=%d", MECH.stats.stop or 0, MECH.stats.suppress or 0))
elseif msg == "probe" or msg:match("^probe%s") then
local num = msg:match("^probe%s+(%d+)")
if Executor and Executor.probe then print(Executor.probe(num and tonumber(num) or 20)) end
elseif msg == "burst" or msg:match("^burst%s") then
local sub = msg:match("^burst%s+(%S+)")
sub = sub and sub:lower() or "status" --裸 /hgd burst 直接看状态
local BP = HuaGuDuo.BurstPolicy
if sub == "now" then
local ok = Executor and Executor.forceBurst and Executor.forceBurst(8)
if ok then print("花咕朵: 已强制开启8秒爆发窗口") else print("花咕朵: 需在战斗中才能强制爆发") end
elseif sub == "trace" then
if Executor and Executor.burstTrace then print(Executor.burstTrace()) end
elseif sub == "status" then
if BP then
print("花咕朵[爆发策略] " .. BP.GetStatusLine(HuaGuDuo.APL))
local st = BP.GetStatus(HuaGuDuo.APL)
print(string.format("  模式=%s 战斗=%s 最长等待=%s秒 已等待=%.1f秒",
tostring(st.mode), st.combat and "是" or "否", tostring(st.maxWait), st.elapsed or 0))
print(string.format("  错峰=%s 间隔=%s秒 急速保护=%s 已有急速剩余=%.0f秒",
st.stagger and "开" or "关", tostring(st.staggerGap),
st.hasteGuard and "开" or "关", st.hasteRemain or 0))
for _, c in ipairs(st.conditions or {}) do
print("  " .. c.label .. "=" .. (c.ok and "是" or "否"))
end
end
elseif sub == "smart" or sub == "eager" or sub == "manual" then
db.burstPolicy = db.burstPolicy or {}
db.burstPolicy.mode = sub
if BP then BP.ResetHold() end
--[2026-11-03 面板未构建时无控件可刷新, 仅写db; 已构建则立即重绘]
if UI._policyUpdateModes then UI._policyUpdateModes() end
print("花咕朵: 爆发模式已切换为 " .. sub)
else
print("花咕朵: 用法 /hgd burst(看状态) | burst now | burst smart|eager|manual")
end
elseif msg == "rec" then

if Executor and Executor._recLog then
print("=== 花咕朵 推荐刷新追踪 (最近" .. #Executor._recLog .. "条, t从第1条起, force=1常规 2读条预读 3打断 4施成) ===")
local t0 = Executor._recLog[1] and Executor._recLog[1].t or 0
--[2026-10-21 调试埋点配套(debug-boss-fight-display-bug): rec输出解析技能名, 证据自解释]
local recList = HuaGuDuo.APL and HuaGuDuo.APL.ActionList or {}
local function recName(p)
local row = p and recList[p]
if row then
local rid = tonumber(row[1]) or 0
local g = rid > 0 and GetSpellInfo(rid) or nil
return (g or tostring(row[3] or rid)) .. "(" .. p .. ")"
end
return "-(" .. tostring(p) .. ")"
end
for i, r in ipairs(Executor._recLog) do
print(string.format("[%d] t=%.2f 旧=%s -> 新=%s force=%d 读条=%d gcd=%.2f",
i, r.t - t0, recName(r.from), recName(r.to), r.force, r.casting, r.gcd))
end
else
print("花咕朵: 暂无推荐刷新记录(尚未切换过技能)")
end
elseif msg == "castlog" or msg:match("^castlog%s") then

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
{9999993, "惩戒骑-无翅膀爆发变体"},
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
elseif msg == "test" or msg:match("^test%s") then

local mode = msg:match("^test%s+(%a+)") or "once"
local APL = HuaGuDuo.APL
if not APL or not APL.Callback then print("花咕朵[test] APL未加载") return end

Engine.invalidate("cd"); Engine.invalidate("buff")
local gcdRemain = (Engine.getSpellCD(61304) or 0)
local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
local ok, result = pcall(APL.Callback)
local resName = ""
if result and result > 0 then
resName = GetSpellInfo(result) or ("id="..result)
elseif result and result < 0 then
resName = "物品/宏("..result..")"
else
resName = "平砍"
end

if mode == "once" or mode == "" then
print(string.format("花咕朵[test] GCD剩=%.3f win=%.3f APL返回=%d(%s) 显示=%s",
gcdRemain, win, result or -1, resName,
(Executor and Executor.chanID and GetSpellInfo(Executor.chanID)) or "nil"))

if APL.key == "PALADIN:RETRIBUTION" then
local ids = {
{"十字军", 35395}, {"智慧审判", 53408}, {"风暴", 53385},
{"奉献", 48819}, {"驱邪", 48801}, {"愤怒之锤", 48806},
{"恳求", 54428}, {"翅膀", 31884}, {"神圣愤怒", 48817},
}
for _, s in ipairs(ids) do
local cd = Engine.getSpellCD(s[2]) or 0
local cdPred = math.max(0, cd - gcdRemain)
local mark = cdPred <= win and "✓就绪" or string.format("%.1fs", cdPred)
print(string.format(" %s(%d) CD=%.2f 预测=%.2f %s", s[1], s[2], cd, cdPred, mark))
end

local aow = HGD_getBuff("player", 59578, "HELPFUL|PLAYER") or 0
print(string.format(" 战争艺术buff=%.1f", aow))
end
elseif mode == "watch" or mode == "w" then

local dur = tonumber(msg:match("^test%s+w%s+(%d+)")) or 10
print(string.format("花咕朵[test] 开始监控%ds...", dur))
local t0 = GetTime()
local lastResult = nil
local frames = 0
local f = CreateFrame("Frame")
f:SetScript("OnUpdate", function(self, el)
frames = frames + 1
if frames % 2 ~= 0 then return end
Engine.invalidate("cd"); Engine.invalidate("buff")
local gcdR = Engine.getSpellCD(61304) or 0
local ok2, res = pcall(APL.Callback)
if res ~= lastResult then
local nm = (res and res > 0) and (GetSpellInfo(res) or "?") or (res or "nil")
print(string.format("[%.1f] GCD=%.2f → %d(%s) 显示=%s",
GetTime()-t0, gcdR, res or -1, nm,
(Executor and Executor.chanID and GetSpellInfo(Executor.chanID)) or "nil"))
lastResult = res
end
if GetTime() - t0 >= dur then
f:SetScript("OnUpdate", nil)
print("花咕朵[test] 监控结束")
end
end)
end
--[2026-10-14 外部APL导入: /hgd apl list|use|delete|import 命令组, 后端在APL_Importer.lua]
elseif msg == "apl" or msg:match("^apl%s") then
local IM = HuaGuDuo.APLImporter
if not IM then
print("花咕朵[apl] 导入模块未加载")
else
local sub, arg = rawMsg:match("^%S+%s+(%S+)%s*(.-)$")
sub = (sub or "list"):lower()
if sub == "list" then
IM.cmdList()
elseif sub == "use" then
IM.cmdUse(arg)
elseif sub == "delete" or sub == "del" or sub == "remove" then
IM.cmdDelete(arg)
elseif sub == "import" then
IM.cmdImport(arg)
else
print("花咕朵[apl] 用法: /hgd apl list | use <id> | delete <id> | import")
end
end
--[2026-10-21 4.2回归修复: 提示音开关命令(hgd sound), 主开关默认关]
elseif msg == "sound" or msg:match("^sound%s") then
local d = _G.HuaGuDuoDB
if d then
d.sounds = d.sounds or {}
d.sounds.burst = d.sounds.burst or "IG_MAINMENU_OPTION_CHECKBOX_ON"
d.sounds.execute = d.sounds.execute or "IG_MAINMENU_OPTION_CHECKBOX_ON"
d.sounds.overflow = d.sounds.overflow or "IG_MAINMENU_OPTION_CHECKBOX_ON"
local arg = rawMsg:match("^%S+%s+(%S+)")
if not arg then
print("花咕朵[sound] 当前=" .. (d.sounds.enabled and "开" or "关") .. " 用法: /hgd sound on|off")
elseif arg:lower() == "on" then
d.sounds.enabled = true
print("花咕朵[sound] 已开启: 斩杀/爆发/资源溢出提示音")
elseif arg:lower() == "off" then
d.sounds.enabled = false
print("花咕朵[sound] 已关闭")
else
print("花咕朵[sound] 用法: /hgd sound on|off")
end
end
--[2026-10-21 T3新增: 战斗复盘评分面板(+.report)/自定义规则编辑器(+.rules), 后端在HGD_CDTimeline.lua与HGD_APLEditor.lua]
--[2026-10-30 改为在主设置面板的工具页内嵌打开, 不再弹独立窗口]
elseif msg == "report" or msg == "rp" then
if UI.openToolPage then UI.openToolPage("report") else print("花咕朵[report] 模块未加载") end
elseif msg == "rules" or msg == "rule" then
if UI.openToolPage then UI.openToolPage("rules") else print("花咕朵[rules] 模块未加载") end
--[2026-10-21 4.2新增: T1/T2功能命令组——timeline/raidcd/profile/apply, 后端在HGD_CDTimeline.lua与HGD_Profiles.lua]
elseif msg == "timeline" or msg == "tl" then
if UI.openToolPage then UI.openToolPage("timeline") else print("花咕朵[timeline] 模块未加载") end
elseif msg == "raidcd" or msg:match("^raidcd%s") then
local CD = HuaGuDuo.CDTimeline
if not CD or not CD.setRaidCDEnabled then
print("花咕朵[raidcd] 模块未加载")
else
local arg = rawMsg:match("^%S+%s+(%S+)")
local d = _G.HuaGuDuoDB or {}
d.raidCD = d.raidCD or { enabled = false, x = 0, y = 0, rows = 8, filter = {} }
if not arg then
print("花咕朵[raidcd] 当前=" .. (d.raidCD.enabled and "开" or "关") .. " 用法: /hgd raidcd on|off")
elseif arg:lower() == "on" or arg == "1" then
CD.setRaidCDEnabled(true)
print("花咕朵[raidcd] 已开启")
elseif arg:lower() == "off" or arg == "0" then
CD.setRaidCDEnabled(false)
print("花咕朵[raidcd] 已关闭")
else
print("花咕朵[raidcd] 用法: /hgd raidcd on|off")
end
end
elseif msg == "profile" or msg:match("^profile%s") then
local P = HuaGuDuo.Profiles
if not P then
print("花咕朵[profile] 模块未加载")
else
local sub, arg = rawMsg:match("^%S+%s+(%S+)%s*(.-)$")
sub = (sub or "list"):lower()
if sub == "list" then
local d = _G.HuaGuDuoDB or {}
local ps = d.profiles or {}
local cnt = 0
print("花咕朵[profile] 已存档案:")
for name in pairs(ps) do
cnt = cnt + 1
local mark = (d.activeProfile == name) and " (当前)" or ""
print("  " .. name .. mark)
end
if cnt == 0 then print("  (无)") end
print("用法: /hgd profile save <名> / load <名> / delete <名>")
elseif sub == "save" then
if not arg or arg == "" then print("花咕朵[profile] 用法: /hgd profile save <名>")
else
P.save(arg)
print("花咕朵[profile] 已保存: " .. arg)
end
elseif sub == "load" then
if not arg or arg == "" then print("花咕朵[profile] 用法: /hgd profile load <名>")
elseif P.load(arg) then
--[2026-11-04 修复: 命令行档案载入即时生效, 原提示需重载界面; 与面板载入路径一致补applyRuntimeConfig+syncUI]
if UI.applyRuntimeConfig then pcall(UI.applyRuntimeConfig) end
if syncUI then pcall(syncUI, true) end
print("花咕朵[profile] 已载入: " .. arg)
else
print("花咕朵[profile] 不存在: " .. arg)
end
elseif sub == "delete" or sub == "del" then
if not arg or arg == "" then print("花咕朵[profile] 用法: /hgd profile delete <名>")
elseif P.delete and P.delete(arg) then
print("花咕朵[profile] 已删除: " .. arg)
else
print("花咕朵[profile] 不存在: " .. arg)
end
else
print("花咕朵[profile] 用法: /hgd profile list | save <名> | load <名> | delete <名>")
end
end
elseif msg == "apply" or msg:match("^apply%s") then
local P = HuaGuDuo.Profiles
if not P then
print("花咕朵[apply] 模块未加载")
else
local code = rawMsg:match("^%S+%s+(.+)$")
if not code or code == "" then
print("花咕朵[apply] 用法: /hgd apply <短码>")
else
local ok, err = P.apply(code)
if ok then
if UI.applyRuntimeConfig then pcall(UI.applyRuntimeConfig) end
--[2026-11-04 修复: /hgd apply 同步补syncUI(true), 与面板导入短码路径一致]
if syncUI then pcall(syncUI, true) end
print("花咕朵[apply] 导入成功, 已即时生效")
else
print("花咕朵[apply] 失败: " .. tostring(err))
end
end
end
else
print("花咕朵: 所有功能在配置面板, 输入 /hgd 打开")
end
end

--[2026-11-04 改为前置声明的upvalue赋值; keepCfg=true时跳过cfg:Hide(档案载入/短码导入在面板内操作, 不应关面板)]
syncUI = function(keepCfg)
--[2026-10-18 统一走rebindDB(含nil兜底/幂等/默认值补齐), 原裸赋值无nil保护]
rebindDB()
UI.db = db
if cfg and not keepCfg then cfg:Hide() end --[2026-10-21 D05: 惰性加载下cfg可能尚未创建, 加nil守卫]
if db.keybind == "ALT-1" then db.keybind = "F8" end
local sc = db.scale or 1
panel:SetSize(58 * sc, 58 * sc)
resizeCastBtn()
applyPanelAlpha(db.alpha or 0.6)
--[2026-11-01 跑马灯"只有一个角"的根因: 登录/重载后此处只改了面板尺寸, 从未调用relinkFrameTex,
-- 灯环仍是加载期58px时的坐标, 于是整圈灯全挤在左上角一小块里. 现按存档缩放重建灯环+图标边距]
applyBrandScale(sc)
--[2026-10-19 质检修复U4: 恢复面板拖拽保存的位置, 原仅加载期SetPoint导致登录后重置]
panel:ClearAllPoints()
panel:SetPoint("CENTER", UIParent, "CENTER", db.x or 0, db.y or 0)
if db.showBorder then for _, e in ipairs(edges) do e:Show() end else for _, e in ipairs(edges) do e:Hide() end end
if HuaGuDuo.Executor and HuaGuDuo.Executor.setKeybind then
HuaGuDuo.Executor.setKeybind(db.keybind or "F8")
end
if HuaGuDuo.Executor and HuaGuDuo.Executor.setKeybind2 and db.keybind2 then
HuaGuDuo.Executor.setKeybind2(db.keybind2)
end
if HuaGuDuo.Executor and HuaGuDuo.Executor.setKeybindCycle then
HuaGuDuo.Executor.setKeybindCycle(db.keybindCycle)
end
if scaleSlider then scaleSlider:SetValue(db.scale or 1) end
if alphaSlider then alphaSlider:SetValue(db.alpha or 0.6) end
if bindBtn and bindBtn.text then bindBtn.text:SetText("按键绑定1: " .. (db.keybind or "F8")) end
if bindBtn2 and bindBtn2.text then bindBtn2.text:SetText("按键绑定2: " .. (db.keybind2 or "未设置")) end
if bindBtn3 and bindBtn3.text then bindBtn3.text:SetText("切换APL: " .. (db.keybindCycle or "未设置")) end
if showCb then showCb:SetChecked(db.showCD ~= false) end
if nameCb then nameCb:SetChecked(db.showName ~= false) end
if borderCb then borderCb:SetChecked(db.showBorder ~= false) end
if dimCb then dimCb:SetChecked(db.dimCooldown ~= false) end
if autoRacialCb then autoRacialCb:SetChecked(db.autoRacial ~= false) end
if autoTrinketCb then autoTrinketCb:SetChecked(db.autoTrinket ~= false) end
if autoPotionCb then autoPotionCb:SetChecked(db.autoPotion ~= false) end
if showIconCb then showIconCb:SetChecked(db.showIcon == true) end
if lockCb then lockCb:SetChecked(db.lockPos == true) end

--[2026-10-19 质检修复U2: syncUI补enableCb/aoeCb的SetChecked, 与导入后应用分支(2406-2407)一致]
if enableCb then enableCb:SetChecked(db.enabled ~= false) end
if aoeCb then aoeCb:SetChecked(db.disableAOE == true) end
--[2026-11-29 回填提示音勾选框(基本页), db.sounds.enabled由applyDefaults补全为布尔]
if UI._sndCb then UI._sndCb:SetChecked((db.sounds and db.sounds.enabled) and true or false) end
--[2026-11-29 回填BOSS机制停手勾选框(基本页), 默认开启(bossMechanism!=false)]
if UI._mechCb then UI._mechCb:SetChecked(not (db.config and db.config.bossMechanism == false)) end
--[2026-11-15 TBC保留: 找背开关回填]
if behindFinderCb then behindFinderCb:SetChecked(db.behindFinderEnabled == true) end
if rebuildBurst then rebuildBurst() end
if rebuildHeal then rebuildHeal() end
--[2026-11-03 档案载入/重载后回填爆发策略控件; 控件引用挂在UI._policy*(面板未构建时为nil)]
if UI._policyUpdateModes then UI._policyUpdateModes() end
if UI._policyCbs then
for _, holder in pairs(UI._policyCbs) do
if holder.ref then holder.ref() end
end
end
if UI._policySlider then UI._policySlider:SetValue((db.burstPolicy and db.burstPolicy.maxWait) or 10) end
if UI._policyGapSlider then UI._policyGapSlider:SetValue((db.burstPolicy and db.burstPolicy.staggerGap) or 2) end
end

local loadedF = CreateFrame("Frame")
loadedF:RegisterEvent("ADDON_LOADED")
loadedF:SetScript("OnEvent", function(self, ev, addon)
--[2026-10-18 修复: 原比较"huaguduo"(小写)与实际插件名"HuaGuDuo"恒不相等, ADDON_LOADED分支从未执行]
if (addon or ""):lower() ~= "huaguduo" then return end
self:UnregisterEvent(ev)
rebindDB()
syncUI()
end)

--[2026-10-18 SV回填最早信号: 变量回填完成即把db绑到真实存档表, 不等PLAYER_LOGIN]
local varsF = CreateFrame("Frame")
varsF:RegisterEvent("VARIABLES_LOADED")
varsF:SetScript("OnEvent", function(self)
self:UnregisterEvent("VARIABLES_LOADED")
--[2026-10-19 质检修复U7: LianYunDB迁移移至VARIABLES_LOADED后执行, 原加载期执行因SV未回填恒nil]
if _G.HuaGuDuoDB == loadTimeDB and type(LianYunDB) == "table" and next(LianYunDB) ~= nil then
local function deepCopy(src)
local dst = {}
for k, v in pairs(src) do
if type(v) == "table" then dst[k] = deepCopy(v) else dst[k] = v end
end
return dst
end
HuaGuDuoDB = deepCopy(LianYunDB)
end
rebindDB()
--[2026-10-20 L3修复: VARIABLES_LOADED重绑后补syncUI——ADDON_LOADED先于本事件触发时
-- 其syncUI作用于回填前旧表, 此处补齐使复选框/滑块立即反映真实存档值, 不必等PLAYER_LOGIN]
syncUI()
end)

local loginF = CreateFrame("Frame")
loginF:RegisterEvent("PLAYER_LOGIN")
loginF:SetScript("OnEvent", function(self, ev)
self:UnregisterEvent(ev)
rebindDB()
syncUI()
--[2026-10-30 登录首专精开关回灌: 统一走Executor.applyStoredConfig(内含爆发/治疗/决策/专精参数
-- 全量回灌且按HealSupportDefs取默认值). 原此处自建的burst/heal回灌与Executor口径重复, 且治疗
-- key未设置时被误判为开(nil~=false) → 统一收敛, 避免两处语义不一致]
local apl0 = HuaGuDuo.APL
if apl0 and HuaGuDuo.Executor and HuaGuDuo.Executor.applyStoredConfig then
pcall(HuaGuDuo.Executor.applyStoredConfig, apl0)
end
end)

function UI.openConfig()
--[2026-10-21 D05: 首次打开时惰性构建配置面板(含面板右键打开与APL_Importer跳转打开两条入口)]
ensureConfig()
--[2026-11-04 每次打开强制屏幕正中: 忽略存档偏移, 不论拖动过多少次都居中显示]
cfg:ClearAllPoints()
cfg:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
cfg:Show()
showPage(activePage)
end

--[2026-11-29 工具页已移除: 斜杠命令(/hgd timeline|report|rules)仅提示, 不再打开内嵌面板]
UI.openToolPage = function(key)
print("花咕朵: 工具页已移除。")
end

--[2026-10-30 团队CD监视窗关闭联动: 关闭浮动条等价于关掉该功能(否则下次CLEU又会弹回来),
-- 设置面板未构建时(raidCDCb为nil)为no-op]
UI.syncRaidCDCheckbox = function()
if UI._raidCDCb then
UI._raidCDCb:SetChecked((_G.HuaGuDuoDB and _G.HuaGuDuoDB.raidCD and _G.HuaGuDuoDB.raidCD.enabled) and true or false)
end
end

UI.db = db
--[2026-10-30 档案/短码生效: Profiles.load/apply 只替换db字段, 运行层(APL配置回灌/宏注入/键位/
-- 面板缩放/皮肤/团队CD监听)不会自动跟随, 用户表现为"载入档案后没反应, 必须/reload".
-- 统一入口在此把新db推给运行层一次]
UI.applyRuntimeConfig = function()
local d = _G.HuaGuDuoDB or {}
local E = HuaGuDuo.Executor
local apl = HuaGuDuo.APL
if E then
if E.setEnabled then pcall(E.setEnabled, d.enabled ~= false) end
if E.setKeybind then pcall(E.setKeybind, d.keybind or "F8") end
if E.setKeybind2 then pcall(E.setKeybind2, d.keybind2) end
if E.setKeybindCycle then pcall(E.setKeybindCycle, d.keybindCycle) end
if apl and E.applyStoredConfig then pcall(E.applyStoredConfig, apl) end
if E.reinject then pcall(E.reinject) end
end
local CD = HuaGuDuo.CDTimeline
if CD and CD.setRaidCDEnabled then pcall(CD.setRaidCDEnabled, (d.raidCD and d.raidCD.enabled) and true or false) end
if UI.syncBurst then pcall(UI.syncBurst) end
if UI.syncHeal then pcall(UI.syncHeal) end
if UI.applySkin then pcall(UI.applySkin) end
local sc = d.scale or 1
panel:SetSize(58 * sc, 58 * sc)
resizeCastBtn()
applyBrandScale(sc)
applyPanelAlpha(d.alpha or 0.6)
--[2026-10-30 档案/短码载入后边框显隐同步: 原applyRuntimeConfig只推缩放/透明度, showBorder未跟随,
-- 载入后"边框"勾选框与实际显示不一致]
local sb = d.showBorder ~= false
for _, e in ipairs(edges) do
if sb then e:Show() else e:Hide() end
end
end
UI.panel = panel
UI.resizeCast = resizeCastBtn
--[2026-10-21 D05整改: sync系列在面板构建前为nil, 导出包装函数空转不构建——Loader/Importer切APL时调用,
-- 面板未打开无需刷新; 首次buildConfig末尾会各跑一次syncBurst/syncHeal, 打开面板时内容即为最新.
-- UI.config/UI.showPage在buildConfig末尾回填, 与原加载期导出一致]
UI.syncBurst = function() if syncBurst then syncBurst() end end
UI.rebuildBurst = function() if rebuildBurst then rebuildBurst() end end
UI.syncHeal = function() if syncHeal then syncHeal() end end
UI.rebuildHeal = function() if rebuildHeal then rebuildHeal() end end
HuaGuDuo.UI = UI
return UI
