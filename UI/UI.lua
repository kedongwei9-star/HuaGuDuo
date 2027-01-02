

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.UI then return HuaGuDuo.UI end

local Engine = HuaGuDuo.Engine
local Executor = HuaGuDuo.Executor
--[M1 兼容层: 材质路径与客户端版本标签统一取 Core/Compat（本文件不判 flavor）]
local Compat = HuaGuDuo.Compat
if not Compat then return end
local updateStatusText

local UI = {}
--[2026-10-19 质检修复U8: 前向声明局部函数, 避免showPage/clampCfg/relayoutBurst/relayoutHeal泄漏全局]
--[2026-10-20 L4修复: setDisclaimerVisible原为全局赋值泄漏, 并入此前向声明列表]
local showPageClassic, clampCfg, relayoutBurst, relayoutHeal, setDisclaimerVisible
--[2026-12-29 角标菜单: 弹窗需要 EnableKeyboard+OnKeyDown 处理 ESC, 而 deferKeyboardEnable 定义在
-- 本文件更靠后(设置面板段落), 这里提前声明, 定义处改为对同名 upvalue 赋值]
local deferKeyboardEnable
--[2026-10-21 D05整改: 设置面板惰性化——面板及5页签全部控件延迟到首次打开才构建(buildConfig/ensureConfig).
-- 以下名字提升为文件级前向声明, 供syncUI/导入/openConfig/斜杠命令等块外读写; 未构建前为nil,
-- 块外读写点均已加nil守卫或先ensureConfig, 行为与原加载期构建一致]
local cfg
local activePage = 1
local syncBurst, rebuildBurst, syncHeal, rebuildHeal
local enableCb, bindBtn, bindBtn2, bindBtn3, aoeCb
local scaleSlider, showCb, dimCb, showIconCb, lockCb, hideAutoCb, fadeCb, hideHudCb, sideSlider
local autoRacialCb, autoTrinketCb, autoPotionCb
--[2026-11-29 精简: 档案/工具/说明页已移除, 相关前向声明与过时注释一并清理;
-- updateModeShow仍需早于使用点可见(同步配置时刷新目标模式显示), 保留为文件级前向声明]
--[2026-11-03 爆发策略控件: buildConfig已引用UI表, 控件引用挂UI._policy*字段供syncUI访问.
-- 不可提升为文件级local——buildConfig已接近Lua 5.1的60 upvalue上限, 再加upvalue会编译失败]
local updateModeShow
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
-- 3) 用户自定义保留: enabled/keybind/scale/显示开关/位置/lockPos/poolSize等不受影响
-- /hgd import导入旧版设置串后也会调用本函数, 保证导入配置同样经过迁移]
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
--[2026-12-29 主题/皮肤下架: 原"SV 回填后按存档皮肤全量重绘一次"的入口随 applySkin 一并删除;
-- 默认外观在各控件创建点由 UI.paintDefault 一次成型, 加载后无需再重绘]
end)

--[2026-10-18 修复设置不保存: 本文件加载期(上文)创建的表在SavedVariables回填(VARIABLES_LOADED)
-- 时会被存档表整体替换, 文件级db若不重绑即成孤儿表, UI面板所有写入落进孤儿表, 登出即丢
-- (存档实证: burstFlags/decisionFlags/healFlags全空, 而Executor直写全局的keybind幸存).
-- 默认值应用抽成幂等函数; db在VARIABLES_LOADED/ADDON_LOADED/PLAYER_LOGIN三处重绑到真实存档表]
--[2026-12-29 HUD最小化: 角标只贴屏幕四角之一(拖动后吸附最近角并存档), 非法值回默认右下角.
-- 放在 applyDefaults 之前, 供默认值校验与角标布局共用同一份合法角名]
local HUD_CORNERS = { TOPLEFT = true, TOPRIGHT = true, BOTTOMLEFT = true, BOTTOMRIGHT = true }

--[2026-12-30 P0-02 设置串数值边界(与设置页滑杆区间同口径), 集中在一张表里:
-- scale 滑杆 0.5~3.0; hudSideScale 0.5~1.0; HUD 位置偏移允许 ±4096;
-- 面板像素尺寸再兜一道(scale=50 会让信息带变成 5700×2500 px, 全屏被一块透明底板盖住).
-- 注意: UI.lua 主 chunk 已接近 Lua 5.1 的 200 个 local 上限, 这里只占 1 个 local]
local SETTINGS = {
	version = 1,
	scaleMin = 0.5, scaleMax = 3.0,
	sideMin = 0.5, sideMax = 1.0,
	posLimit = 4096,
	panelMaxW = 420, panelMaxH = 220,
	--[哨兵: 该键的"默认状态"就是不存在(清掉), 用于 keybind2/keybindCycle]
	unset = {},
}
--[2026-12-30 总览修复(设置键单一来源): 逐键注册表是"恢复默认 / 导出 / 导入 / 迁移 / 控件映射"的
-- 唯一清单. 此前这四处各抄一份:
--   · 恢复默认 19 项, 导出 26 项 → enabled/autoRacial/autoTrinket/autoPotion/disableAOE/hudCorner/x/y
--     这 8 个键"能导出但不能恢复默认";
--   · 迁移另有一份写死的重置键(decisionFlags/burstFlags/healFlags/throttleInterval/envReport);
--   · 控件与页签是手工建的, 没有"键→页面/控件"的对照, 漏了也没人发现.
-- 字段口径:
--   key    存档键名
--   kind   bool / str / num / enum / corner / map / legacy
--   def    默认值(仅标量); SETTINGS.unset = 默认删除该键; map 类型不写默认值(只保证是表)
--   group  setting=用户设置(参与 reset/export/import 三方); spec=按专精表; internal=内部/调试;
--          legacy=已删功能残键(只在 applyDefaults 清理, 幂等)
--   page   设置页(1 基本 / 2 显示 / 3 输出 / 4 治疗; 0=无页面控件, 由拖动/命令写入)
--   ctl    UI.ctl 里的控件键(buildConfig 末尾回填; 无控件则不给该字段)
--   dep    依赖键: 只有依赖键为"真"时该键才有意义(覆盖守卫按此断言, 本轮不改视觉)
--   enum   合法值列表(enum 类型); min/max 数值边界(num 类型)
--   flavors 该键有意义的客户端列表(TITAN/MOP/TBC/VANILLA); 缺省 = 全端适用
--   caps   依赖的设置层能力位(见 SETTINGS.caps); 缺省 = 无额外要求
--          两者只决定"界面是否置灰 + 说明原因", 不改存档值、不改支持端的默认值与行为
--   export / reset / imp  三类清单的开关(缺省: group=="setting" 时均为 true)
-- 清单与源码/存档的一致性由 tools/ui_smoke.lua §11 与 tools/apl_data_audit_test.lua 断言]
SETTINGS.keys = {
	-- 基本页
	{ key = "enabled", kind = "bool", def = true, group = "setting", page = 1, ctl = "enableCb", spage = 2 },
	{ key = "keybind", kind = "str", def = "F8", group = "setting", page = 1, ctl = "bindBtn", spage = 2 },
	{ key = "keybind2", kind = "str", def = SETTINGS.unset, group = "setting", page = 1, ctl = "bindBtn2", spage = 2 },
	{ key = "keybindCycle", kind = "str", def = SETTINGS.unset, group = "setting", page = 1, ctl = "bindBtn3", spage = 2 },
	-- 显示页
	--[P0-02: 主面板缩放 0.5~3.0, 导入串超界值/旧存档脏值在此限幅]
	{ key = "scale", kind = "num", def = 1.0, min = 0.5, max = 3.0, group = "setting", page = 2, ctl = "scaleSlider", spage = 3 },
	{ key = "showCD", kind = "bool", def = true, group = "setting", page = 2, ctl = "showCb", spage = 3 },
	{ key = "dimCooldown", kind = "bool", def = true, group = "setting", page = 2, ctl = "dimCb", spage = 3 },
	{ key = "showIcon", kind = "bool", def = true, group = "setting", page = 2, ctl = "showIconCb", spage = 3 },
	--[hudFade: 非战斗且鼠标不在信息带上时整条淡出到 0, 进战/移入淡入到 1; 只 SetAlpha 不 Hide]
	{ key = "hudFade", kind = "bool", def = true, group = "setting", page = 2, ctl = "fadeCb", spage = 3 },
	--[hideHud: 只隐藏信息带显示; 推荐计算/按键/模式切换照常跑]
	{ key = "hideHud", kind = "bool", def = false, group = "setting", page = 2, ctl = "hideHudCb", spage = 3 },
	--[2026-12-30 六页设置面板: 战斗中隐藏信息带(默认关; 只影响显示, 推荐/按键照常).
	-- 进出战斗由 PLAYER_REGEN_* 重新应用可见性, 与 hudFade/showIcon 同一出口]
	{ key = "hideInCombat", kind = "bool", def = false, group = "setting", page = 2, spage = 3 },
	--[3槽HUD: 两侧槽相对中心槽缩放, 0.5~1.0]
	{ key = "hudSideScale", kind = "num", def = 0.75, min = 0.5, max = 1.0, group = "setting", page = 2,
		ctl = "sideSlider", dep = "showIcon", spage = 3 },
	--[信息密度三档: 只决定"显示哪些模块", 不参与推荐/施法判定]
	{ key = "hudDensity", kind = "enum", def = "minimal", enum = { "minimal", "standard", "assist" },
		group = "setting", page = 2, ctl = "hudDensityBtn", dep = "showIcon", spage = 3 },
	--[场景自动适配: 关闭后仅保留"不显示过期信息"硬规则]
	{ key = "hudAutoAdapt", kind = "bool", def = true, group = "setting", page = 2,
		ctl = "hudAutoAdaptCb", dep = "showIcon", spage = 3 },
	--[2027-01-02 Adaptive HUD P1: 职责布局. classic=保持 P0 三槽(默认) / auto=按 Data/SpecRole 的
	-- 职责选槽位模板(治疗另含队伍列); 只改显示组合, 不影响推荐与施法. 默认 classic 即 P0 行为]
	{ key = "hudRoleLayout", kind = "enum", def = "classic", enum = { "classic", "auto" },
		group = "setting", page = 2, spage = 3 },
	--[治疗一键驱散: 默认关闭; P0-04 安全隔离 → 导入串不写回(imp=false), 只能设置页手动开.
	--[版本隔离 A04: 经典旧世没有治疗专精 APL/驱散法术矩阵(Compat.DispelMatrix.VANILLA 为空),
	-- 本端不适用 → 置灰并写明原因; 其它端默认值(false)与行为一字不改]
	{ key = "dispelEnabled", kind = "bool", def = false, group = "setting", page = 2, ctl = "dispelCb",
		imp = false, spage = 4, flavors = { "TITAN", "MOP", "TBC" }, caps = { "Dispel" },
		why = "经典旧世没有治疗专精循环数据, 驱散动作无处插入" },
	-- 角标贴角/信息带位置: 由拖动写入(无页面控件), 但属于用户设置, 必须能导出/导入/恢复默认
	--[角标贴角: 默认左上(右下与 ElvUI 小地图热区重叠); 已有合法角名不强制改写]
	{ key = "hudCorner", kind = "corner", def = "TOPLEFT", group = "setting", page = 0, ctl = "badge", spage = 3 },
	--[x/y: 信息带位置偏移, ±4096 限幅(防导入串把信息带丢到屏幕外)]
	{ key = "x", kind = "num", def = -200, min = -4096, max = 4096, group = "setting", page = 0, ctl = "panel", spage = 3 },
	{ key = "y", kind = "num", def = 100, min = -4096, max = 4096, group = "setting", page = 0, ctl = "panel", spage = 3 },
	-- 输出页
	{ key = "lockPos", kind = "bool", def = false, group = "setting", page = 1, ctl = "lockCb", spage = 3 },
	--[版本隔离 A04: 自动种族爆发/自动药水用的是泰坦(3.80.2)体系的种族技能与爆发药水 ID 表
	-- (Core/Engine.lua 的 RACIAL_BURST_IDS / BURST_POTION_*), TBC/Vanilla/MoP 的对应的 ID 不在这张表里,
	-- 打开也不会有任何效果 → 本端置灰并说明; 泰坦端默认值(true)与运行期行为不变]
	{ key = "autoRacial", kind = "bool", def = true, group = "setting", page = 3, ctl = "autoRacialCb", spage = 2,
		flavors = { "TITAN" }, why = "本端没有对应的种族爆发技能 ID（引擎 ID 表只覆盖泰坦）" },
	{ key = "autoTrinket", kind = "bool", def = true, group = "setting", page = 3, ctl = "autoTrinketCb", spage = 2 },
	{ key = "autoPotion", kind = "bool", def = true, group = "setting", page = 3, ctl = "autoPotionCb", spage = 2,
		flavors = { "TITAN" }, why = "本端没有对应的爆发药水 ID（引擎 ID 表只覆盖泰坦）" },
	{ key = "disableAOE", kind = "bool", def = false, group = "setting", page = 3, ctl = "aoeCb", spage = 2 },
	-- 按专精表(不导出; 恢复默认清空)
	{ key = "hideAutoAttack", kind = "map", group = "spec", page = 2, ctl = "hideAutoCb", reset = true, spage = 3 },
	--[2027-01-02 Adaptive HUD P1: 玩家职责覆盖(按专精表: CLASS:SPEC -> healer/tank/ranged/melee).
	-- 不进设置串(跨端/跨专精的临时覆盖不该跟着导出串走), 也不参与恢复默认(避免误清玩家的熊德覆盖);
	-- DRUID:FERAL 猫/熊同 token, 熊德只能靠这张表显式覆盖为 tank, 不做自动判定]
	{ key = "hudRoleOverride", kind = "map", group = "spec", page = 2 },
	--[2027-01-02 Adaptive HUD P3: HUD 模块独立开关(map: "*"=全局 / "CLASS:SPEC"=按专精覆盖;
	-- 只存关闭项 false, 未列出=开启). 非标量不进平铺设置串, 由 Core/HudProfile 的配置档导入/导出;
	-- spage=3 落在 HUD 显示页, 参与"恢复全部默认"(清成空表 = 全部开启)]
	{ key = "hudModules", kind = "map", group = "internal", page = 2, spage = 3 },
	--[2027-01-02 Adaptive HUD P3: 最近一次应用的配置档版本戳({version,scheme,appliedAt,fields}).
	-- 只做审计与展示, 不作真源(扁平 db.* 永远是唯一真源)]
	{ key = "hudProfile", kind = "map", group = "internal", page = 2, spage = 3 },
	-- 内部/调试/按专精调参: 登记在册(禁止再散写), 不参与设置串
	{ key = "autoBurst", kind = "bool", def = true, group = "internal", page = 3 },
	{ key = "useDirectDispatch", kind = "bool", def = true, group = "internal", page = 2, ctl = "ddCb", spage = 5 },
	{ key = "targetMode", kind = "enum", def = "smart", enum = { "smart", "single", "aoe" },
		group = "internal", page = 1, spage = 2 },
	{ key = "poolSize", kind = "num", def = 500, group = "internal", page = 0 },
	{ key = "throttleInterval", kind = "num", def = 0, group = "internal", page = 0, migrate = true },
	{ key = "idleEvalFloor", kind = "num", group = "internal", page = 0 },
	{ key = "cfgScale", kind = "num", group = "internal", page = 0 },
	{ key = "cfgX", kind = "num", group = "internal", page = 0 },
	{ key = "cfgY", kind = "num", group = "internal", page = 0 },
	{ key = "maxFightLogs", kind = "num", def = 10, group = "internal", page = 0 },
--[2027-01-02 实机反馈: 仅当预览窗/EditBox 都不可用时, 采集全文落到这个字段(退出游戏后取文件).
-- 只做兜底, 不参与导出/导入/恢复默认, 也不进设置串]
{ key = "feedbackExport", kind = "str", group = "internal", page = 0 },
	{ key = "selectedAPL", kind = "str", group = "internal", page = 1 },
	{ key = "pestilenceTargets", kind = "num", group = "internal", page = 3 },
	{ key = "swlBossNames", kind = "bool", group = "internal", page = 3 },
	{ key = "swiftmendHealthDiff", kind = "num", group = "internal", page = 4 },
	{ key = "healThreshold_tank", kind = "num", def = 40000, min = 0, max = 100000, group = "internal", page = 4, spage = 4 },
	{ key = "healThreshold_shield", kind = "num", def = 85, min = 0, max = 100, group = "internal", page = 4, spage = 4 },
	{ key = "healThreshold_flash", kind = "num", def = 50, min = 0, max = 100, group = "internal", page = 4, spage = 4 },
	{ key = "healThreshold_pom", kind = "num", def = 50, min = 0, max = 100, group = "internal", page = 4, spage = 4 },
	{ key = "healThreshold_penance", kind = "num", def = 50, min = 0, max = 100, group = "internal", page = 4, spage = 4 },
	{ key = "debugMT", kind = "bool", group = "internal", page = 0, spage = 5 },
	{ key = "debugPower", kind = "bool", group = "internal", page = 0, spage = 5 },
	{ key = "noQueueMM", kind = "bool", group = "internal", page = 0 },
	{ key = "noRuneGate", kind = "bool", group = "internal", page = 0 },
	{ key = "sounds", kind = "map", group = "internal", page = 1, ctl = "sndCb" },
	{ key = "config", kind = "map", group = "internal", page = 1, ctl = "mechCb" },
	{ key = "burstPolicy", kind = "map", group = "internal", page = 3 },
	{ key = "decisionFlags", kind = "map", group = "internal", page = 3, migrate = true },
	{ key = "burstFlags", kind = "map", group = "internal", page = 3, migrate = true },
	{ key = "healFlags", kind = "map", group = "internal", page = 4, migrate = true },
	{ key = "castOff", kind = "map", group = "spec", page = 3 },
	{ key = "tankCfg", kind = "map", group = "spec", page = 4 },
	{ key = "customAPL", kind = "map", group = "internal", page = 3 },
	{ key = "profiles", kind = "map", group = "internal", page = 0 },
	{ key = "activeProfile", kind = "str", group = "internal", page = 0 },
	{ key = "raidCD", kind = "map", group = "internal", page = 0 },
	{ key = "fightLogs", kind = "map", group = "internal", page = 0 },
	{ key = "importedAPLs", kind = "map", group = "internal", page = 1 },
	{ key = "envReport", kind = "str", group = "internal", page = 0, migrate = true },
	{ key = "meta", kind = "map", group = "internal", page = 0 },
	--[2026-12-30 六页设置面板: 新增键(只加不改, 旧键语义/默认值一字不动)]
	-- db.ui: 面板自身偏好(置顶项 db.ui.pinned); 不参与导出/恢复默认(重置常用页时单独恢复默认置顶)
	{ key = "ui", kind = "map", group = "internal", page = 0, spage = 1, reset = false },
	--[HUD 透明度: 30%~100%, 乘在渐隐状态机上(渐隐/战斗中规则不变); 用户显示设置, 可导出/恢复默认]
	{ key = "hudAlpha", kind = "num", def = 1.0, min = 0.3, max = 1.0, group = "setting", page = 2, spage = 3 },
	--[性能档: 只映射到既有 throttleInterval(0/30/60ms), 不引入第二套求值节流; 内部字段不进设置串.
	-- 默认 full=每帧, 与旧版本行为一致(不给老存档悄悄加 30ms 节流)]
	{ key = "perfTier", kind = "enum", def = "full", enum = { "full", "balanced", "economy" },
		group = "internal", page = 0, spage = 5, reset = true },
	--[M7 载具战(feat/ui-vehicle): 进入载具后的三档策略. 只加不改, 旧键语义/默认值一字不动.
	-- autoOff=进载具即休眠(默认) / keep=保持本职循环 / custom=载具循环(只提示, 不代打).
	-- 归 setting 组 → 参与导出/导入/恢复默认; spage=2 落在「循环与推荐」页]
	{ key = "vehicleMode", kind = "enum", def = "autoOff", enum = { "autoOff", "keep", "custom" },
		group = "setting", page = 3, spage = 2 },
	-- 已删功能的存档残键: 只在 applyDefaults 里一次性清掉(幂等), 不写默认值
	{ key = "alpha", kind = "legacy" },
	{ key = "showName", kind = "legacy" },
	{ key = "showBorder", kind = "legacy" },
	{ key = "skin", kind = "legacy" },
	{ key = "skinCustom", kind = "legacy" },
	{ key = "hud", kind = "legacy" },
	{ key = "loopMode", kind = "legacy" },
	{ key = "sequences", kind = "legacy" },
	{ key = "indexMode", kind = "legacy" },
	{ key = "useGlovesAuto", kind = "legacy" },
	{ key = "traceDump", kind = "legacy" },
	{ key = "traceMeta", kind = "legacy" },
}
--[版本隔离 A04(设置 flavor 门控): flavors/caps 缺省 = 全端适用.
-- 文案与判定只依赖 Core/Compat(客户端识别与驱散矩阵), 不写死 Interface 号;
-- 两套面板(六页/经典)共用同一份判定, 避免各写一套置灰规则]
SETTINGS.flavorName = {
	TITAN = "泰坦", MOP = "熊猫人怀旧", TBC = "燃烧远征", VANILLA = "经典旧世",
	RETAIL = "正式服", UNKNOWN = "未知客户端",
}
-- 设置层能力位: 参数是"当前端有没有这个能力", 不是"哪个版本号"
SETTINGS.caps = {
	-- 治疗驱散需要**当前 flavor** 存在治疗驱散法术表;
	-- [2026-12-31 A04 P2] 原实现判整张矩阵非空 → 任何一端有表就恒 true, 经典旧世永远不置灰;
	-- 现按 Compat.Flavor 取本端子表判定(footer 矩阵键: TITAN/MOP/TBC/VANILLA),
	-- 不回落 TITAN: 未识别/正式服没有本端表就是"不适用", 与 DispelSpells 的调用边界一致。
	Dispel = {
		test = function()
			local C = HuaGuDuo.Compat
			if not (C and C.DispelMatrix) then return false end
			local m = C.DispelMatrix()
			if type(m) ~= "table" then return false end
			local f = C.Flavor
			local byFlavor = f and m[f]
			return type(byFlavor) == "table" and next(byFlavor) ~= nil
		end,
		why = "本端没有治疗驱散法术表",
	},
}
-- 返回 ok, reason; reason 只在 ok=false 时有值(界面据此显示"本端不适用：<reason>")
function SETTINGS.applicable(e)
	if type(e) ~= "table" then return true, nil end
	local cur = HuaGuDuo.Compat and HuaGuDuo.Compat.Flavor or "UNKNOWN"
	if type(e.flavors) == "table" and #e.flavors > 0 then
		local hit = false
		for i = 1, #e.flavors do
			if e.flavors[i] == cur then hit = true break end
		end
		if not hit then
			return false, e.why or ("只有" .. table.concat(e.flavors, "/") .. " 支持")
		end
	end
	if type(e.caps) == "table" then
		for i = 1, #e.caps do
			local c = SETTINGS.caps[e.caps[i]]
			if c and c.test and not c.test() then
				return false, e.why or c.why or ("缺少能力位 " .. tostring(e.caps[i]))
			end
		end
	end
	return true, nil
end
-- 供诊断/冒烟: 当前端不适用的键清单
function SETTINGS.unsupportedKeys()
	local out = {}
	for i = 1, #SETTINGS.keys do
		local e = SETTINGS.keys[i]
		local ok = SETTINGS.applicable(e)
		if not ok then out[#out + 1] = e.key end
	end
	return out
end
--[经典面板 flavor 门控: 把"本端不适用"的控件置灰, 并在标签后写明原因.
-- 只改呈现: 不写存档、不调 set()、不接受点击; 支持端的默认值与运行期行为不变.
-- 六页面板在 UI/Settings6.lua 的 baseRow/addBool 里做同一件事(同一份 SETTINGS.applicable)]
function UI.applyFlavorGates()
	if not (UI.ctl and SETTINGS.applicable) then return 0 end
	local n = 0
	for i = 1, #SETTINGS.keys do
		local e = SETTINGS.keys[i]
		local c = e.ctl and UI.ctl[e.ctl]
		if c then
			local ok, why = SETTINGS.applicable(e)
			if not ok then
				n = n + 1
				if c.Disable then c:Disable() end
				if c.SetAlpha then c:SetAlpha(0.45) end
				if c._hgdLabel then
					c._hgdLabel:SetText((c._hgdCaption or e.key) .. "（本端不适用：" .. tostring(why) .. "）")
					c._hgdLabel:SetTextColor(0.55, 0.55, 0.55)
				end
			end
		end
	end
	UI.flavorGatedCount = n
	return n
end
--[用挂到 SETTINGS 上的函数做派生: 内部局部变量不占主 chunk 的 200 local 配额]
SETTINGS.initRegistry = function(S)
	-- 由注册表派生导入/导出/默认值校验用的索引表(不再手写第二份)
	S.fields, S.enum, S.bounds, S.imp = {}, {}, {}, {}
	for _, e in ipairs(S.keys) do
		S.fields[e.key] = e.kind
		if e.enum then
			local set = {}
			for _, v in ipairs(e.enum) do set[v] = true end
			S.enum[e.key] = set
		end
		if e.min and e.max then S.bounds[e.key] = { e.min, e.max } end
		if e.group == "setting" then
			if e.export == nil then e.export = true end
			if e.reset == nil then e.reset = true end
			if e.imp == nil then e.imp = true end
			S.imp[e.key] = e.imp
		end
	end
end
SETTINGS.initRegistry(SETTINGS)
SETTINGS.initRegistry = nil
local CONFIG_VERSION = 30
--[2026-12-30 六页设置面板: 迁移状态只读展示要读同一个常量, 不再由面板手抄版本号]
UI.CONFIG_VERSION = CONFIG_VERSION
--[F5: 性能档 ↔ 节流毫秒的唯一映射表. 经典面板重置/新面板重置/旧档归一都走这里,
-- 避免"perfTier 回 full 但 throttleInterval 仍 0.06"的半复位状态]
UI.perfTierMs = { full = 0, balanced = 0.03, economy = 0.06 }
--[旧档兼容: 0.1/0.05 这类历史残留不属于任何档 → 归 full(0); 有档无毫秒时按档回填.
-- 幂等: 对已归一的数据再跑一遍值不变. 注意 UI.lua 主 chunk 已到 200 local 上限,
-- 这里不新增文件级 local(映射表放 UI 表上, 归一逻辑不抽helper)]
function UI.normalizePerf(d)
	d = d or db
	if type(d) ~= "table" then return "full" end
	local tier = d.perfTier
	if UI.perfTierMs[tier] == nil then tier = nil end
	if not tier then
		local ms = tonumber(d.throttleInterval)
		if type(ms) == "number" and ms == ms then
			if math.abs(ms) < 1e-9 then tier = "full"
			elseif math.abs(ms - 0.03) < 1e-6 then tier = "balanced"
			elseif math.abs(ms - 0.06) < 1e-6 then tier = "economy" end
		end
	end
	tier = tier or "full"
	d.perfTier = tier
	d.throttleInterval = UI.perfTierMs[tier]
	return tier
end
--[2026-12-30 总览修复(设置键单一来源): 迁移要重置的键不再另抄一份, 由注册表的 migrate 标记驱动.
-- 注册表里 migrate=true 的条目: map 类型清成空表, 标量清成 nil(缺省值由 applyDefaults 重新补)]
function HuaGuDuo.migrateConfig(d)
if type(d) ~= "table" then return false end
if type(d.meta) ~= "table" then d.meta = {} end
if d.meta.cfgVersion == CONFIG_VERSION then return false end
for _, e in ipairs(SETTINGS.keys) do
	if e.migrate then
		if e.kind == "map" then
			d[e.key] = {}
		elseif e.def ~= nil and e.def ~= SETTINGS.unset then
			d[e.key] = e.def
		else
			d[e.key] = nil
		end
	end
end
d.meta.cfgVersion = CONFIG_VERSION
return true
end
local function clampNum(v, minV, maxV, def)
	v = tonumber(v)
	if not v or v ~= v then return def end
	if v < minV then return minV end
	if v > maxV then return maxV end
	return v
end
local function applyDefaults(t)
--[2026-12-29 M6 P2缺陷修复(开关复位): 原写法 `t.x = t.x ~= nil and t.x or true` 在 t.x==false 时
-- 因 Lua 的 and/or 取值规则落到 `or true`, 用户关掉开关后 /reload 又被重置为开(enabled/showCD/
-- dimCooldown/autoBurst/autoRacial/autoTrinket/autoPotion/showIcon 全中).
-- 统一改为"仅在缺省(nil)时补默认值", 显式 false 原样保留; 各键默认值与修复前完全一致]
--[2026-12-30 总览修复(设置键单一来源): 标量默认值/限幅/枚举回落改为遍历 SETTINGS.keys,
-- 与"恢复默认/导出/导入"共用同一份注册表. 口径与逐行写法完全一致:
--   bool/str: 仅缺省补默认; num: clampNum 限幅(缺省用默认); enum/corner: 非法值回落默认;
--   legacy: 直接清成 nil(幂等清理已删功能的残键); map: 只保证是表, 子默认值仍在下面逐项补齐]
for _, e in ipairs(SETTINGS.keys) do
	local k, kind, def = e.key, e.kind, e.def
	if kind == "legacy" then
		t[k] = nil
	elseif kind == "map" then
		if type(t[k]) ~= "table" then t[k] = {} end
	elseif def ~= nil and kind ~= "unset" then
		if def ~= SETTINGS.unset then
			if kind == "num" then
				if e.min and e.max then
					t[k] = clampNum(t[k], e.min, e.max, def)
				else
					local n = tonumber(t[k])
					if not n or n ~= n then t[k] = def end
				end
			elseif kind == "enum" then
				local hit = false
				for _, v in ipairs(e.enum or {}) do
					if t[k] == v then hit = true break end
				end
				if not hit then t[k] = def end
			elseif kind == "corner" then
				if not HUD_CORNERS[t[k]] then t[k] = def end
			elseif t[k] == nil then
				t[k] = def
			end
		end
	end
end
if t.keybind == "ALT-1" then t.keybind = "F8" end
--[F5: 旧档 throttleInterval=0.1/0.05 等非档位值在此归一, 不再留到运行时卡推荐]
if UI.normalizePerf then UI.normalizePerf(t) end
--[2026-11-13 安全按钮直投: 默认开启; 关闭后回退旧GAP派发, 供真机A/B回归(值由注册表补齐, 这里只做镜像)]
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
--[2026-12-30 总览修复: lockPos/targetMode/profiles/sounds/customAPL/castOff/hideAutoAttack/
-- fightLogs/maxFightLogs 的表与默认值已由上方注册表循环补齐(map 类型只保证是表),
-- 这里只保留"表内子项"的默认值, 不再出现第二份逐键默认值]
--[2026-10-21 4.2回归修复: 提示音新增主开关且默认关闭——原实现无任何开关且默认全开, 目标≤35%的斩杀期
-- 每次推荐切换(1.5s节流)都响一次, 长时间BOSS战持续提示音; 关闭后行为与4.1完全一致]
t.sounds.enabled = t.sounds.enabled or false
t.sounds.burst = t.sounds.burst or "IG_MAINMENU_OPTION_CHECKBOX_ON"
t.sounds.execute = t.sounds.execute or "IG_MAINMENU_OPTION_CHECKBOX_ON"
t.sounds.overflow = t.sounds.overflow or "IG_MAINMENU_OPTION_CHECKBOX_ON"
t.raidCD = t.raidCD or {}
if t.raidCD.enabled == nil then t.raidCD.enabled = false end
if t.raidCD.x == nil then t.raidCD.x = 0 end
if t.raidCD.y == nil then t.raidCD.y = 0 end
if t.raidCD.rows == nil then t.raidCD.rows = 8 end
if type(t.raidCD.filter) ~= "table" then t.raidCD.filter = {} end
--[2026-11-01 默认打开位置固定屏幕中间: 旧存档里残留的cfgX/cfgY会把设置面板开在偏移位置,
-- 首次升级清一次(meta.cfgCentered标记), 之后用户拖动仍照旧记忆]
if not t.meta.cfgCentered then
t.cfgX = 0
t.cfgY = 0
t.meta.cfgCentered = true
end
return t
end
--[2026-12-29 M6 回归入口: 默认值补齐/存档清理是"每次加载与重载都会跑"的纯函数,
-- 导出只读引用供 tools/ui_smoke.lua 直测"显式 false 不被重置"与"废弃键被清理"]
UI.applyDefaults = applyDefaults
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
--[2026-12-29 主题/皮肤下架(用户决定, 只保留默认外观):
-- 原「默认/暗夜/金辉」三套皮肤预设、自定义皮肤(db.skinCustom)、applySkin 全量重绘、
-- skinWidgets 登记表整体删除. 各控件创建点原来"登记后由换肤统一重绘"的调用改为 paintDefault:
-- 创建时按默认配色(C 表即唯一配色)画一次, 运行期不再重绘, 视觉与"默认皮肤"完全一致.
-- 保留的默认外观初始化路径: C 色表 + Media 下的浮雕 TGA(主面板/设置窗/HUD 功能带仍在用)]
function UI.paintDefault(fn)
if type(fn) ~= "function" then return nil end
fn()
return fn
end
local WHITE = "Interface\\Buttons\\WHITE8X8"
--[2026-11-03 材质重制: 全部为灰阶/低饱和 TGA, 由顶点色随皮肤染色; 九宫格贴图避免拉伸变形]
--[M1 兼容层: 贴图路径统一由 Core/Compat.Media.Texture 解析——素材清单里没有的项或
-- "纯色档"会回退 WHITE8X8, 由顶点色画出同色纯色面, 立体浮雕/HUD 版式本身不变]
local TEX_WINFRAME = Compat.Media.Texture("HGD_WinFrame")
local TEX_STONE = Compat.Media.Texture("HGD_Stone")
local TEX_BTN = Compat.Media.Texture("HGD_Btn")
local TEX_TAB = Compat.Media.Texture("HGD_Tab")
local TEX_SEAL = Compat.Media.Texture("HGD_Seal")
local TEX_CHECK = Compat.Media.Texture("HGD_Check")
local TEX_THUMB = Compat.Media.Texture("HGD_Thumb")
local TEX_HEADER = Compat.Media.Texture("HGD_Header")
local TEX_OWL = Compat.Media.Texture("HGD_Owl")
--[2026-12-29 HUD最小化: HUD 不再使用蚀刻边框(HGD_HudFrame)与银质镶嵌底座(HGD_Socket)素材,
-- 两处 TEX_* 引用随之删除; 设置面板仍用 HGD_WinFrame 九宫格, 主面板浮雕视觉不受影响]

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
UI.paintDefault(function()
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
UI.paintDefault(function()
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

--[2026-12-29 HUD最小化(用户取舍): HUD 主体改为一条横向"技能信息带"——
-- 稳定 3 个槽位(不每帧重建 frame): 左=刚释放过的推荐, 中=当前推荐, 右=后继推荐(二轮修订: 5→3).
-- 中心槽 100% 不透明, 两侧按距中心距离渐变到 0.54(整槽 frame alpha, 子元素整体继承).
-- 版式: 上=符文/连击带(纯轨道+点), 中=信息带, 下=施法条(纯轨道+填充); 无边框/底纹/雕花/名字/模式钮]
local HUD_SLOTS = 3
local HUD_MID = 2                                   -- 中心槽下标((3+1)/2)
local HUD_SLOT = 40
local HUD_GAP = 2
local HUD_PAD = 5
--[2026-12-29 3槽HUD(用户新增): 左=已释放(上一推荐) / 中=当前 / 右=将释放(后继);
-- 原左2/右2整段移除. 两侧槽尺寸由 hudSideScale 控制(0.5~1.0, 默认0.75), 中心槽恒为 1.0.
-- 面板尺寸 = 信息带宽 + 两侧留白, 随 db.scale 与 hudSideScale 动态计算(不再用固定常量)]
local HUD_SIDE_MIN, HUD_SIDE_MAX, HUD_SIDE_DEF = 0.5, 1.0, 0.75
local function hudSideScale()
local v = tonumber(db.hudSideScale) or HUD_SIDE_DEF
if v < HUD_SIDE_MIN then v = HUD_SIDE_MIN elseif v > HUD_SIDE_MAX then v = HUD_SIDE_MAX end
return v
end
UI.hudSideScale = hudSideScale
--[bandW=信息带总宽, slot=中心槽边长, side=两侧槽边长, gap=槽间距, pad=面板内边距(均已乘缩放)]
local function hudMetrics(v, sideScale)
v = v or db.scale or 1
local slot = HUD_SLOT * v
--[2026-12-30 P0-02: 可选 sideScale 让导入校验在"写存档前"按候选值算面板尺寸]
local side = slot * (tonumber(sideScale) or hudSideScale())
local gap = HUD_GAP * v
local pad = HUD_PAD * v
local bandW = slot + 2 * (side + gap)
return bandW, slot, side, gap, pad
end
local function hudPanelSize(v, sideScale)
local bandW, slot, _, _, pad = hudMetrics(v, sideScale)
return bandW + 2 * pad, slot + 2 * pad
end

local slotFrames = {}
--[2026-12-30 M6 阶段1: 资源带/施法条的可显示开关由 UI/HudManager 的场景调度决定;
-- 关闭后既不显示也不计算(隐藏不空转), 布局重排时不会被重新 Show 回来]
local resOn, castOn = true, true
local layoutHud

local panel = CreateFrame("Frame", "HuaGuDuoPanel", UIParent)
local _pw0, _ph0 = hudPanelSize(db.scale)
panel:SetSize(_pw0, _ph0)
panel:SetPoint("CENTER", UIParent, "CENTER", db.x, db.y)
panel:EnableMouse(true)
panel:SetMovable(true)

--[技能点击按钮(Executor 的安全按钮)只覆盖中心槽: 与"当前推荐"的位置/尺寸一致]
local function resizeCastBtn()
local cb = _G.HuaGuDuoCastButton
if cb then
local mid = slotFrames[HUD_MID]
local sz = (mid and mid:GetWidth()) or (HUD_SLOT * (db.scale or 1))
cb:SetPoint("CENTER", panel, "CENTER", 0, 0)
cb:SetSize(sz, sz)
end
end

--[2026-12-29 M6 UI取舍(用户决定): 删除跑马灯、蓝条(法力/能量/怒气)、血条三处显示.
-- 契约 c1.0 §4.4 里「跑马灯」= 四边资源条轨道+高亮; 本次连同左(血条)/右(蓝条)两条竖条整段删除,
-- 只保留「下: 施法条」(用户点名不动)与「上: 符文/连击带」(属 HUD 其余信息).
-- 左右两条删除后不再有环绕图标的闭环, 原「资源条轨道」透明度设置项随之删除(见显示页/applyDefaults)]
local BAR_TEX = "Interface\\Buttons\\WHITE8X8"
-- 上下功能带直接建在 panel 上, OVERLAY 最高子层, 确保在最顶层可见
--[2026-12-29 HUD最小化: 每条只剩"深色轨道 + 进度填充"两件功能性材质;
-- 金属描边(castBorder/topBorder)与圆柱高光(castHigh)属装饰, 已删除]
local function makeBar()
  local track = panel:CreateTexture(nil, "OVERLAY")
  track:SetDrawLayer("OVERLAY", 7)
  track:SetTexture(BAR_TEX)
  track:SetVertexColor(0.10, 0.12, 0.16, 0.92)
  local fill = panel:CreateTexture(nil, "OVERLAY")
  fill:SetDrawLayer("OVERLAY", 7)
  fill:SetTexture(BAR_TEX)
  return track, fill
end
local castTrack, castFill = makeBar()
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
--[2026-12-29 M6 UI取舍: 原「资源条轨道」透明度滑条已删除, 剩余轨道固定为旧默认档观感
--(旧公式 0.25+0.65*alpha, alpha 默认 0.6 → 0.64); 填充保持不透明以保证可读性]
local HUD_TRACK_ALPHA = 0.64
for _, t in ipairs({ castTrack, topTrack }) do t:SetAlpha(HUD_TRACK_ALPHA) end

local _, playerClass = UnitClass("player")
local isDK = (playerClass == "DEATHKNIGHT")
local isComboClass = (playerClass == "ROGUE" or playerClass == "DRUID")

--[2026-12-29 HUD最小化 横向信息带版式: 5 个稳定槽位等距排开, 上下各一条功能带;
-- 槽位随 panel 尺寸缩放重排, 不重建 frame. 尺寸全部按存档缩放 v 等比计算]
local function layoutResBars()
  local bandW, slot, side, gap, pad = hudMetrics()
  local thick = math.max(2, math.floor(4 * (db.scale or 1) + 0.5))
  local fThick = math.max(1, thick - 1)
  --[2026-12-29 3槽布局: 中心槽居中(边长 slot), 两侧槽边长 side=hudSideScale*slot,
  -- 以中心槽左右边为基准各留 gap 锚定; 三槽中心同一水平线, 任何比例下都不重叠、整体居中]
  local midF = slotFrames[HUD_MID]
  midF:SetSize(slot, slot)
  midF:ClearAllPoints()
  midF:SetPoint("CENTER", panel, "CENTER", 0, 0)
  local lf = slotFrames[HUD_MID - 1]
  lf:SetSize(side, side)
  lf:ClearAllPoints()
  lf:SetPoint("RIGHT", midF, "LEFT", -gap, 0)
  local rf = slotFrames[HUD_MID + 1]
  rf:SetSize(side, side)
  rf:ClearAllPoints()
  rf:SetPoint("LEFT", midF, "RIGHT", gap, 0)
  -- 下: 施法条(横) — 与信息带同宽, 贴在面板底边留白内
  castTrack:ClearAllPoints(); castTrack:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", pad, 0); castTrack:SetSize(bandW, thick)
  castFill:ClearAllPoints(); castFill:SetPoint("CENTER", castTrack, "CENTER", 0, 0); castFill:SetSize(bandW, fThick)
  castText:ClearAllPoints(); castText:SetPoint("CENTER", castTrack, "CENTER", 0, 0)
  -- 上: 符文/连击带(横) — 与信息带同宽, 对称贴在面板顶边留白内
  local topY = pad + slot + math.max(0, (pad - thick) / 2)
  topTrack:ClearAllPoints(); topTrack:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", pad, topY); topTrack:SetSize(bandW, thick)
  -- pip(星/灯) 尺寸与排布
  local function layoutPips(arr, count, colorFn)
    local avail = bandW - 2
    local step = avail / count
    local fs = math.max(6, math.floor(step * 0.7 + 0.5))
    for i = 1, count do
      local t = arr[i]
      local font, _, flags = t:GetFont()
      t:SetFont(font, fs, flags)
      t:ClearAllPoints()
      t:SetPoint("CENTER", topTrack, "LEFT", step * (i - 0.5), 0)
      local col = colorFn(i)
      t:SetTextColor(col[1], col[2], col[3], 0.3)
    end
  end
  if isDK then
    layoutPips(runePips, 6, function(i) return RUNE_COLORS[i] end)
    for i = 1, 5 do comboPips[i]:Hide() end
    for i = 1, 6 do runePips[i]:Show() end
    topTrack:Show()
  elseif isComboClass then
    layoutPips(comboPips, 5, function() return {0.95, 0.72, 0.30} end)
    for i = 1, 6 do runePips[i]:Hide() end
    for i = 1, 5 do comboPips[i]:Show() end
    topTrack:Show()
  else
    for i = 1, 6 do runePips[i]:Hide() end
    for i = 1, 5 do comboPips[i]:Hide() end
    topTrack:Hide()
  end
  --[2026-12-30 M6 阶段1: 场景调度把资源带判为"当前不该显示"时(如连击职业无有效目标),
  -- 布局重排也不把它 Show 回来; 恢复显示由 HudManager 的模块 Show 触发重排]
  if not resOn then
    topTrack:Hide()
    for i = 1, 6 do runePips[i]:Hide() end
    for i = 1, 5 do comboPips[i]:Hide() end
  end
  --[2027-01-02 P1: auto 模式下由职责模板接管实际布局(只改已有 frame 的锚点/尺寸/显隐, 不新建常驻元素);
  -- classic(默认)时 reapply 直接返回, 本函数的 P0 几何就是最终结果 → 与 P0 逐项一致]
  if HuaGuDuo.HudLayout and HuaGuDuo.HudLayout.reapply then HuaGuDuo.HudLayout.reapply() end
end

--[2026-12-30 QA 只读调试入口: 预览态. 仅用于在没有真实读条时驱动同一套施法条帧,
-- 不伪造 UNIT_SPELLCAST_* 事件, 不参与正常施法与推荐链路]
local castPreview = nil
local function updateResBars()
  if not panel:IsShown() then return end
  --[2026-12-29 M6 UI取舍: 血条/蓝条读取(UnitHealth/UnitPower)随两条竖条一并删除, 无残留刷新]
  -- 符文(三色灯: 血/冰/邪)
  if resOn and isDK then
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
  elseif resOn and isComboClass then
    local cp = UnitExists("target") and GetComboPoints("player", "target") or 0
    for i = 1, 5 do
      comboPips[i]:SetTextColor(0.95, 0.72, 0.30, (i <= cp) and 1 or 0.22)
    end
  end
  -- 施法条
  --[2026-12-30 M6 阶段1: 施法条被场景调度关闭时不再读 CastInfo/ChannelInfo(隐藏不计算)]
  --[2026-12-30 复验项1: 隐藏时同时把填充宽度清零,
  -- 保证"结束/中断 → 填充=0"(不留上一拍的残宽, 诊断口径一致)]
  if not castOn then
    castFill:Hide(); castFill:SetWidth(0); castText:Hide()
    return
  end
  --[2026-12-30 QA 调试入口: preview 用真实时间从 0→dur 驱动同一套轨道/填充/文本;
  -- 到时自动归零隐藏, 中途 preview(nil) 即模拟中断. 真实读条期间只覆盖显示, 不改 CastInfo]
  if castPreview then
    local pel = GetTime() - castPreview.start
    if pel >= castPreview.dur then
      castPreview = nil
      castFill:Hide(); castFill:SetWidth(0); castText:Hide()
      return
    end
    local pprog = math.max(0, math.min(1, pel / castPreview.dur))
    castTrack:Show()
    castFill:Show()
    castFill:SetWidth((castTrack:GetWidth() or 0) * pprog)
    castText:Show()
    castText:SetText(string.format("%.1f", castPreview.dur - pel))
    return
  end
  --[M4 兼容层收敛: 读条/引导统一走 Compat(返回 name, spellID, startMS, endMS),
  -- 客户端间"第几位是起始/结束时间"的差异只在 Core/Compat.lua 里处理]
  local name, _, startTime, endTime = Compat.CastInfo("player")
  if not name then name, _, startTime, endTime = Compat.ChannelInfo("player") end
  if name and startTime and endTime then
    castTrack:Show()
    local now = GetTime() * 1000
    local total = endTime - startTime
    local prog = (total > 0) and math.min(1, (now - startTime) / total) or 0
    local castW = (castTrack:GetWidth() or 0) * prog
    castFill:Show()
    castFill:SetWidth(castW)
    castText:Show()
    castText:SetText(string.format("%.1f", (endTime - now) / 1000))
  else
    castFill:Hide(); castFill:SetWidth(0); castText:Hide()
  end
end
--[2026-12-30 供冒烟门禁: 直接驱动一次资源/施法条刷新并读回施法条三件套,
--用于断言"开始施法→填充>0 / 结束→归零隐藏 / 中断→清零"而不依赖 OnUpdate 计时]
UI.updateResBars = updateResBars
UI.hudCast = { track = castTrack, fill = castFill, text = castText,
on = function() return castOn end,
fillWidth = function() return (castFill:IsShown() and (castFill:GetWidth() or 0)) or 0 end }
--[2026-12-30 QA 只读调试入口: 与真实读条同一套 track/fill/text, 按真实时间 0→dur 驱动;
-- name 为空 / dur<=0 / preview(nil) 立即清零并隐藏(等价中断), 不触发施法、不改推荐]
function UI.hudCast.preview(name, dur)
  local d = tonumber(dur) or 0
  if not name or name == "" or d <= 0 then
    castPreview = nil
    castFill:Hide(); castFill:SetWidth(0); castText:Hide()
    return false
  end
  castPreview = { name = tostring(name), start = GetTime(), dur = d }
  updateResBars()
  return true
end
function UI.hudCast.previewInfo()
  if not castPreview then return nil end
  local el = GetTime() - castPreview.start
  return castPreview.name, castPreview.dur, math.max(0, castPreview.dur - el)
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
panel:HookScript("OnShow", function() resTicker:Show(); if bandRepaint then bandRepaint() end end)
panel:HookScript("OnHide", function() resTicker:Hide(); if bandHideSlots then bandHideSlots() end end)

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
--[2026-12-30 信息带重绘/清屏入口: panel 显隐钩子与 bandApply 共用(在 band 段落后回填)]
local bandRepaint, bandHideSlots
--[2026-12-29 hideHud: 信息带可见性统一入口. 关闭总开关/关闭技能带/开启 hideHud 三者都只是
-- 不显示信息带(不占视觉), 推荐计算与按键施放照旧; 用 Hide 而非 alpha 0, 避免残留鼠标命中区]
local function applyHudVisibility()
if not panel then return end
--[M7 载具: 休眠期间整条信息带不显示(与 hideHud 同一条出口, 不另造隐藏逻辑);
-- 载具提示是 Vehicle 自己的独立一行文本, 不受这里影响]
local base = not (db.enabled == false or db.showIcon == false or db.hideHud == true
	or (db.hideInCombat == true and InCombatLockdown())
	or (HuaGuDuo.Vehicle and HuaGuDuo.Vehicle.hidesHud()))
--[2026-12-30 M6 阶段1: 可见性交给统一调度层(HudManager.setHudShown 只在值变化时重算),
-- 隐藏时调度层会把所有模块 Hide 并停掉采样帧(隐藏不空转); 调度层缺失时退回直接 SetShown]
local hm = HuaGuDuo.HudManager
if hm and hm.setHudShown then
hm.setHudShown(base)
return
end
if not base then
if panel:IsShown() then panel:Hide() end
else
if not panel:IsShown() then panel:Show() end
end
end
UI.applyHudVisibility = applyHudVisibility
--[2026-12-29 HUD最小化 横向信息带: 3 个稳定槽位在此一次性创建, 之后只换贴图/透明度,
-- 不随推荐推进增删 frame(避免每帧重建造成的闪断). 槽位本身无边框/无底纹, 只有图标贴图]
for i = 1, HUD_SLOTS do
  local f = CreateFrame("Frame", nil, panel)
  f:SetFrameLevel(panel:GetFrameLevel() + 1)
  local tex = f:CreateTexture(nil, "ARTWORK")
  tex:SetAllPoints(f)
  tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  tex:Hide()
  f.tex = tex
  slotFrames[i] = f
end
--[2026-12-29 HUD最小化(用户取舍): 图标银质镶嵌底座(HGD_Socket)与1.5px深色描边一并删除.
-- 现在只画图标本体本身——没有底座、没有描边、没有底纹, 与"只保留功能必需信息"的要求一致]

--[2026-11-02 猫头鹰浮雕整体移除(用户要求简洁): 技能图标恢复纯图标显示, 无浮雕/无品牌字;
-- 2026-11-04 起曾改为图标四边资源条, 2026-12-29(M6) 又按用户取舍删掉跑马灯/血条/蓝条,
-- 现只剩施法条与符文/连击带(见 layoutResBars)]

--[2026-11-01 移除就绪呼吸灯: 原实现是一整块金色矩形贴在图标下方(BORDER层), 图标盖住中间,
-- 只在四周露出一圈7px宽的金边来回呼吸——观感像"贴在图标上的贴纸在明暗变化", 图标本身没有任何
-- 反馈, 且该贴图四边外扩2px 伸到面板外, 溢出后更不美观. 整体删除并一并移除"就绪发光"开关]

--[2026-11-04 跑马灯整体移除: 原灯泡环绕图标四边并由霓虹效果驱动, 改为四向资源条;
-- 2026-12-29(M6) 再删血条/蓝条两条竖条; 2026-12-29 HUD最小化后只剩信息带+上下两条功能带,
-- 缩放重排统一由 layoutHud 负责(原 relinkFrameTex 已无调用者, 一并删除)]

local cooldown = CreateFrame("Cooldown", "HuaGuDuoCooldown", panel, "CooldownFrameTemplate")
--[GCD 节奏圈只画在中心槽(当前推荐)上; 具体锚点在 layoutHud 里随槽位尺寸重设]
cooldown:SetPoint("CENTER", panel, "CENTER", 0, 0)
cooldown:SetSize(HUD_SLOT, HUD_SLOT)
cooldown:SetFrameLevel(panel:GetFrameLevel() + 5)
cooldown:SetFrameStrata(panel:GetFrameStrata())
cooldown:SetHideCountdownNumbers(true)
--[2026-11-12 显示平滑: 显式开启转圈+外缘, 并给外缘上皮肤强调色; 数字一直隐藏, 不再设置无意义的
-- MinimumCountdownDuration(该参数只影响倒计时文字, 原值86400000属误用)]
if cooldown.SetDrawSwipe then cooldown:SetDrawSwipe(true) end
if cooldown.SetDrawEdge then cooldown:SetDrawEdge(true) end
if cooldown.SetEdgeColor then
cooldown:SetEdgeColor(cv(C.accent, 0.55))
UI.paintDefault(function() cooldown:SetEdgeColor(cv(C.accent, 0.55)) end)
end
cooldown:EnableMouse(false)

--[2026-12-29 HUD最小化(用户取舍): 技能名标签随"技能名称"设置项一起删除;
-- 图标本身就是推荐结果, 名字属冗余标签, 只保留功能信息(图标/GCD圈/施法条/符文连击)]

--[2026-12-29 HUD最小化(用户取舍): 原来长在HUD上边框里的模式钮(凹陷蚀刻槽)整体删除,
-- 模式切换并入屏幕角落的唯一角标. 角标交互沿用 HUD 现有习惯:
--   左键 = 切目标模式(单/群/智, 与设置页"目标模式"同一份数据, 双向同步)
--   右键 = 打开主界面(与主面板右键打开配置一致, 一次点击直达)
--   悬停 = 提示当前模式/操作/锁定状态
--   拖动 = 与主面板同一套规则(db.lockPos 锁定时不可拖, 战斗中不可拖, 脱战后补做收尾),
--          松手吸附到最近的屏幕角落并记忆(db.hudCorner)
-- 角标自身只有一块深色底+当前模式字符+指向屏幕内侧的箭头, 无边框/雕花/第二个按钮]
local BADGE_SIZE = 28
local badgeNames = { single = "单体", aoe = "AOE", smart = "智能" }
local badgeChars = { single = "单", aoe = "群", smart = "智" }
--[2026-12-29 角标朝向修正(用户明确要求"角标朝屏幕内侧"): 原实现只让模式字符朝内偏1px, 指向不够明确.
-- 改为在内侧画一条明确的斜向实心箭头, apex 指向屏幕中心, 四角镜像; 仍只有一个按钮, 不新增素材/设置项.
-- 客户端没有纹理旋转(3.3.5 无 Texture:SetRotation), 箭头用4条逐级收窄、对角错位的色块拼出三角]
local BADGE_ARROW_DIR = {
TOPLEFT = "BOTTOMRIGHT", TOPRIGHT = "BOTTOMLEFT",
BOTTOMLEFT = "TOPRIGHT", BOTTOMRIGHT = "TOPLEFT",
}
--[t=色块中心距角标中心的轴向距离(px), w=该行宽度(px): 越靠内侧越窄, 形成指向内侧的三角]
local BADGE_ARROW_ROWS = {
{ t = 9, w = 7 }, { t = 7, w = 5 }, { t = 5, w = 3 }, { t = 3, w = 1 },
}
local BADGE_ARROW_APEX = 10
--[前向声明: 角标拖动脚本在渐隐状态机之前定义, 需要提前拿到 hover 控制入口]
local setHudHover, refreshHudHover
--[模式配色沿用原主面板口径: 单体=冷蓝银, AOE=暖琥珀, 智能=薄荷青]
local function modeColor()
local m = db.targetMode or "smart"
if m == "aoe" then return C.warm elseif m == "single" then return C.accent end
return C.success
end

--[2026-12-29 抽出"战斗内延后执行"工具: 主面板拖动收尾与角标吸附共用同一实现,
--避免在两处各写一份 PLAYER_REGEN_ENABLED 延迟逻辑]
local function runOutOfCombat(fn)
if not InCombatLockdown() then fn(); return end
local hook = CreateFrame("Frame")
hook:RegisterEvent("PLAYER_REGEN_ENABLED")
hook:SetScript("OnEvent", function(self)
self:UnregisterAllEvents()
self:SetScript("OnEvent", nil)
fn()
end)
end

local badge = CreateFrame("Button", "HuaGuDuoCornerBadge", UIParent)
badge:SetSize(BADGE_SIZE, BADGE_SIZE)
--[2026-12-30 修复(c029de1 泰坦实测): 原 LOW 层级会被 ElvUI 小地图等第三方框体盖住,
-- 表现为 IsMouseOver()=true 但 OnEnter/OnClick 不触发(鼠标事件被上层 frame 吃掉).
-- 角标是"必须可悬停可点"的交互入口, 提到 TOOLTIP 层(与提示同级, 高于 HIGH/DIALOG 的常规UI);
-- 菜单与 catcher 同步提到 TOOLTIP, 用 frameLevel 维持"菜单 > catcher"的先后关系]
badge:SetFrameStrata("TOOLTIP")
badge:SetFrameLevel(100)
badge:SetMovable(true)
badge:EnableMouse(true)
badge:RegisterForDrag("LeftButton")
badge:RegisterForClicks("LeftButtonUp", "RightButtonUp")
local badgeBg = badge:CreateTexture(nil, "BACKGROUND")
badgeBg:SetAllPoints(badge)
badgeBg:SetTexture(WHITE)
badgeBg:SetVertexColor(0.08, 0.09, 0.12, 0.85)
local badgeArrowTex = {}
for i = 1, #BADGE_ARROW_ROWS do
local tex = badge:CreateTexture(nil, "ARTWORK")
tex:SetTexture(WHITE)
badgeArrowTex[i] = tex
end
local badgeLabel = badge:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
badgeLabel:SetShadowColor(0, 0, 0, 0.85)
badgeLabel:SetShadowOffset(1, -1)
--[模式配色沿用原主面板口径: 单体=冷蓝银, AOE=暖琥珀, 智能=薄荷青; 字符与箭头同一色, 不加装饰色]
local function refreshBadgeColor()
local r, g, b = cv(modeColor())
badgeLabel:SetTextColor(r, g, b)
for i = 1, #badgeArrowTex do badgeArrowTex[i]:SetVertexColor(r, g, b) end
end
local function updateModeBadge()
badgeLabel:SetText(badgeChars[db.targetMode or "smart"] or "?")
refreshBadgeColor()
end
UI.updateModeBadge = updateModeBadge
refreshBadgeColor()
--[角标锚点: 贴屏幕四角之一, 整块压在屏幕边缘内侧; (sx,sy) 是"朝屏幕内侧"的单位方向.
-- 模式字符朝外侧让位, 箭头(连同 apex)指向内侧——默认右下角时箭头指左上, 其余三角按 sx/sy 镜像]
local function applyBadgeCorner()
local corner = HUD_CORNERS[db.hudCorner] and db.hudCorner or "TOPLEFT"
db.hudCorner = corner
local onRight = corner:find("RIGHT") ~= nil
local onTop = corner:find("TOP") ~= nil
local sx = onRight and -1 or 1
local sy = onTop and -1 or 1
badge:ClearAllPoints()
badge:SetPoint(corner, UIParent, corner, onRight and -2 or 2, onTop and -2 or 2)
badgeLabel:ClearAllPoints()
badgeLabel:SetPoint("CENTER", badge, "CENTER", -sx * 5, -sy * 5)
for i, row in ipairs(BADGE_ARROW_ROWS) do
local tex = badgeArrowTex[i]
tex:ClearAllPoints()
tex:SetSize(row.w, 2)
tex:SetPoint("CENTER", badge, "CENTER", sx * row.t, sy * row.t)
end
--[朝向审计口: 冒烟按四个角落逐一断言 dir/apex 确实指向屏幕内侧(不依赖像素)]
UI.badgeArrow = {
corner = corner,
dir = BADGE_ARROW_DIR[corner],
sx = sx, sy = sy,
apex = { x = sx * BADGE_ARROW_APEX, y = sy * BADGE_ARROW_APEX },
rows = BADGE_ARROW_ROWS,
}
end
UI.applyBadgeCorner = applyBadgeCorner
local function snapBadgeCorner()
badge:StopMovingOrSizing()
local x, y = badge:GetCenter()
local ux, uy = UIParent:GetCenter()
if not (x and y and ux and uy) then applyBadgeCorner(); return end
db.hudCorner = (y >= uy and "TOP" or "BOTTOM") .. (x >= ux and "RIGHT" or "LEFT")
applyBadgeCorner()
end
badge:SetScript("OnDragStart", function(self)
if InCombatLockdown() or db.lockPos then return end
setHudHover(true)
self:StartMoving()
end)
badge:SetScript("OnDragStop", function(self)
runOutOfCombat(snapBadgeCorner)
refreshHudHover()
end)
badge:SetScript("OnClick", function(_, btn)
if btn == "LeftButton" then
--[2026-12-29 角标菜单: 左键改为打开功能菜单(切换APL/自定义技能/切换模式/打开主界面/设置);
-- 模式切换从"左键直接循环"移进菜单, 右键仍是直接开主界面]
if UI.openBadgeMenu then UI.openBadgeMenu() end
elseif btn == "RightButton" then
if HuaGuDuo.UI and HuaGuDuo.UI.openConfig then HuaGuDuo.UI.openConfig() end
end
end)
badge:SetScript("OnEnter", function(self)
badgeBg:SetVertexColor(0.16, 0.18, 0.22, 0.95)
GameTooltip:SetOwner(self, (db.hudCorner or ""):find("TOP") and "ANCHOR_BOTTOM" or "ANCHOR_TOP")
GameTooltip:ClearLines()
GameTooltip:AddLine("花咕朵 角标")
GameTooltip:AddLine("当前目标模式: " .. (badgeNames[db.targetMode or "smart"] or "智能"), 0.7, 0.7, 0.7)
GameTooltip:AddLine("左键: 打开功能菜单(切换APL/技能/模式/主界面/设置)", 0.7, 0.7, 0.7)
GameTooltip:AddLine("右键: 直接打开主界面", 0.7, 0.7, 0.7)
GameTooltip:AddLine(db.lockPos and "已锁定位置(设置里解锁后可拖动)" or "拖动: 吸附到最近的屏幕角落", 0.7, 0.7, 0.7)
GameTooltip:Show()
end)
badge:SetScript("OnLeave", function()
badgeBg:SetVertexColor(0.08, 0.09, 0.12, 0.85)
GameTooltip:Hide()
end)
applyBadgeCorner()
updateModeBadge()
--[HUD 总开关关闭时不显示角标(updateDisplay 每拍也会维持这个状态, 这里保证创建后第一拍前就一致)]
if db.enabled == false then badge:Hide() end

--[2026-12-29 HUD渐隐(用户新增, 2026-12-29 二轮修订: 角标解耦): 状态机
--   目标 alpha: db.hudFade==false → 1(常显); InCombatLockdown() → 1(战斗中锁定可见);
--              hudHover(鼠标在信息带热区内) → 1; 其余(非战斗且鼠标不在 HUD 上) → 0
--   实际 alpha: OnUpdate 线性插值(0.25s), 只 SetAlpha, 绝不 Hide
--[2026-12-30 P0-05 隐形挡鼠标修复: 原实现渐隐到 alpha 0 后仍 EnableMouse(true) 全程保持,
--  一块"看不见的信息带"照旧吃点击(屏幕中央点选/转视角都会先被它吞掉). 现在:
--    · alpha 0 → panel:EnableMouse(false)(完全点击穿透, 不挡下面任何东西);
--    · alpha > 0(有可见度/战斗中/常显) → EnableMouse(true)(悬停与拖动照旧);
--    · 透明期间 OnEnter 不会再触发, 所以每帧用"光标几何落在信息带矩形内"判定重新淡入,
--      鼠标移回来仍能淡入, 不需要额外热区帧]
--   作用对象: 只作用信息带(主面板 = 信息带 + 上下功能带); 角标改由独立的 hover 可见性状态机
--              控制(见下方 badge 可见性), 不再随整条 HUD 一起淡出, 也不再共用本 alpha
--   热区: 信息带整块(尺寸恒定); 角标另有自己的热区, 不参与本状态机]
local HUD_FADE_TIME = 0.25
local hudAlpha = 1
local hudHover = false
local hudMouseOn = true
local function hudFadeTarget()
if db.hudFade == false then return 1 end
if InCombatLockdown() then return 1 end
return hudHover and 1 or 0
end
setHudHover = function(v)
hudHover = v and true or false
end
--[透明时才关闭鼠标命中: 只改鼠标不改显隐, 与"绝不 Hide"的既有口径一致]
local function setHudMouse(on)
on = on and true or false
if hudMouseOn == on then return end
hudMouseOn = on
panel:EnableMouse(on)
end
--[光标是否落在信息带矩形内(纯几何, 不依赖 frame 是否吃鼠标):
-- 透明期 EnableMouse(false) 后 IsMouseOver/OnEnter 都可能失效, 用屏幕坐标兜住"移回来即淡入"]
local function pointerOverHud()
if panel.IsMouseOver and panel:IsMouseOver() then return true end
local gcp = _G.GetCursorPosition
if type(gcp) ~= "function" then return false end
local ok, x, y = pcall(gcp)
if not ok or not (x and y) then return false end
local scale = (panel.GetEffectiveScale and panel:GetEffectiveScale()) or 1
if scale <= 0 then scale = 1 end
local left, right, top, bottom = panel:GetLeft(), panel:GetRight(), panel:GetTop(), panel:GetBottom()
if not (left and right and top and bottom) then return false end
x, y = x / scale, y / scale
return x >= left and x <= right and y >= bottom and y <= top
end
--[整条信息带的 alpha 只落在主面板上(角标已解耦, 不再共用); 鼠标命中跟着可见度走]
--[2026-12-30 六页设置面板: 新增用户透明度(db.hudAlpha, 30%~100%)乘在渐隐状态机上;
-- 渐隐目标仍是 0/1, 透明度只封顶"可见时最亮能到多少"; 限幅与注册表同口径]
--[挂在 UI 上而不是再占一个主 chunk local: 主 chunk 已到 200 个 local 上限]
function UI.hudUserAlpha()
	local d = db
	if type(d) ~= "table" then return 1 end
	local v = tonumber(d.hudAlpha)
	if not v or v ~= v then return 1 end
	if v < 0.3 then return 0.3 end
	if v > 1 then return 1 end
	return v
end
local function applyHudAlpha()
	panel:SetAlpha(hudAlpha * UI.hudUserAlpha())
	setHudMouse(hudAlpha > 0.001)
end
local function stepHudFade(dt)
local target = hudFadeTarget()
if hudAlpha == target then
--[透明静止态: 每拍检查光标有没有重新进入信息带, 否则渐隐后永远回不来]
if hudAlpha <= 0.001 then setHudHover(pointerOverHud()) end
return
end
local step = (dt or 0) / HUD_FADE_TIME
if hudAlpha < target then
hudAlpha = math.min(target, hudAlpha + step)
else
hudAlpha = math.max(target, hudAlpha - step)
end
applyHudAlpha()
if hudAlpha <= 0.001 then setHudHover(pointerOverHud()) end
end
local function hudFadeState()
return {
alpha = hudAlpha,
userAlpha = UI.hudUserAlpha(),
target = hudFadeTarget(),
hover = hudHover,
enabled = db.hudFade ~= false,
combat = InCombatLockdown() and true or false,
mouse = hudMouseOn,
}
end
--[拖动期间强制视为 hover(面板被鼠标抓住时不能淡出); 松手后按鼠标实际位置复位.
-- 角标已与信息带渐隐解耦, 不再参与本热区判定]
refreshHudHover = function()
setHudHover(pointerOverHud())
end
--[对外审计口: 冒烟直接驱动 hover/插值/战斗态, 不依赖真实鼠标或战斗]
UI.hudFade = { state = hudFadeState, tick = stepHudFade, setHover = setHudHover, refreshHover = refreshHudHover }
--[2026-12-30 六页设置面板: 透明度滑块改完立即重画(不等待下一拍渐隐插值)]
UI.applyHudAlpha = applyHudAlpha
panel:HookScript("OnEnter", function() setHudHover(true) end)
panel:HookScript("OnLeave", function() setHudHover(false) end)
applyHudAlpha()

--[2026-12-29 角标可见性(用户新增, 与信息带渐隐解耦):
--   默认隐藏(视觉 alpha 0), 但 frame 仍 Show + EnableMouse(true) —— alpha 0 也能被鼠标命中;
--   仅"非战斗 且 鼠标经过角标热区"时 alpha → 1, 离开后淡出到 0;
--   战斗中强制不可见(alpha 0)且 EnableMouse(false)(完全不响应鼠标), 脱战后按鼠标实际位置恢复;
--   菜单打开期间保持可见(否则鼠标移进菜单角标就消失), 菜单关闭后按实际 hover 复位]
local BADGE_FADE_TIME = 0.15
local badgeAlpha = 0
local badgeHover = false
local badgeMenuShown = false
local function badgeTarget()
if db.enabled == false then return 0 end
if InCombatLockdown() then return 0 end
if badgeMenuShown then return 1 end
return badgeHover and 1 or 0
end
local function applyBadgeAlpha()
if badge then badge:SetAlpha(badgeAlpha) end
end
local function stepBadgeFade(dt)
local target = badgeTarget()
if badgeAlpha == target then return end
local step = (dt or 0) / BADGE_FADE_TIME
if badgeAlpha < target then
badgeAlpha = math.min(target, badgeAlpha + step)
else
badgeAlpha = math.max(target, badgeAlpha - step)
end
applyBadgeAlpha()
end
--[鼠标开关与 hover 复位: 战斗中 EnableMouse(false); 脱战后 EnableMouse(true) 并按 IsMouseOver 恢复.
-- EnableMouse 只作用于本插件自绘的普通按钮, 不涉及受保护函数]
local function refreshBadgeHover()
if not badge then return end
local combat = InCombatLockdown() and true or false
badge:EnableMouse(not combat)
badgeHover = (not combat) and (badge.IsMouseOver and badge:IsMouseOver()) and true or false
end
UI.badgeVis = {
tick = stepBadgeFade,
alpha = function() return badgeAlpha end,
setHover = function(v) badgeHover = v and true or false end,
refresh = refreshBadgeHover,
state = function()
return {
alpha = badgeAlpha,
target = badgeTarget(),
hover = badgeHover,
combat = InCombatLockdown() and true or false,
mouse = badge and badge.IsMouseEnabled and badge:IsMouseEnabled() or false,
menu = badgeMenuShown,
}
end,
}
--[战斗中/脱战: 只切鼠标开关与可见性, 不改信息带状态机]
local badgeCombat = CreateFrame("Frame")
badgeCombat:RegisterEvent("PLAYER_REGEN_DISABLED")
badgeCombat:RegisterEvent("PLAYER_REGEN_ENABLED")
badgeCombat:SetScript("OnEvent", function()
	refreshBadgeHover()
	--[2026-12-30 六页设置面板: 战斗中隐藏信息带开关, 进出战斗立即重算可见性]
	if db.hideInCombat then applyHudVisibility() end
end)
badge:HookScript("OnEnter", function() if not InCombatLockdown() then badgeHover = true end end)
badge:HookScript("OnLeave", function() badgeHover = false end)
refreshBadgeHover()
applyBadgeAlpha()

--[2026-12-29 角标菜单(用户新增): 左键弹出简洁菜单(普通 Frame/Button, 无贴图装饰, 不碰受保护函数);
-- 五项: 切换APL / 自定义技能 / 切换模式 / 打开主界面 / 设置 —— 前三项复用现有面板/编辑入口.
-- 关闭: 点菜单外部(全屏透明 catcher) 或 Esc(登记 UISpecialFrames, 由 FrameXML 的
-- CloseSpecialWindows 在游戏菜单之前关掉它, 不再双弹; 见 buildBadgeMenu 内注释);
-- 右键仍是直接开主界面; 不新增第二个常驻按钮]
local BADGE_MENU_ROW = 20
local BADGE_MENU_W = 150
local badgeMenu
local function closeBadgeMenu()
badgeMenuShown = false
if UI.badgeMenuCatcher then UI.badgeMenuCatcher:Hide() end
if badgeMenu and badgeMenu:IsShown() then badgeMenu:Hide() end
refreshBadgeHover()
end
UI.closeBadgeMenu = closeBadgeMenu
--[模式循环: single→aoe→smart(与设置页"目标模式"同一份 db.targetMode, 双向同步)]
local function cycleTargetMode()
local cur = db.targetMode or "smart"
if cur == "smart" then db.targetMode = "single"
elseif cur == "single" then db.targetMode = "aoe"
else db.targetMode = "smart" end
updateModeBadge()
--[与设置页"目标模式"同一份 db.targetMode: 有面板时同步按钮文案(双向一致)]
if updateModeShow then updateModeShow() end
end
UI.cycleTargetMode = cycleTargetMode
local BADGE_MENU_ITEMS = {
{ "切换 APL", function()
local u = HuaGuDuo.UI
if u and u.openAPLPicker then u.openAPLPicker() elseif u and u.openConfig then u.openConfig() end
end },
{ "自定义技能", function()
local u = HuaGuDuo.UI
if u and u.openSpellList then u.openSpellList() elseif u and u.openConfig then u.openConfig() end
end },
{ "切换模式", function() cycleTargetMode() end },
{ "打开主界面", function() if HuaGuDuo.UI and HuaGuDuo.UI.openConfig then HuaGuDuo.UI.openConfig() end end },
{ "设置", function()
local u = HuaGuDuo.UI
if u and u.openSettings then u.openSettings() elseif u and u.openConfig then u.openConfig() end
end },
--[2027-01-02 实机反馈: 第六项"实机采集…"打开采集/预览窗(只读, 不施法不选目标)]
{ "实机采集…", function()
local FB = HuaGuDuo.Feedback
if FB and FB.open then FB.open() end
end },
}
local function buildBadgeMenu()
if badgeMenu then return badgeMenu end
local menu = CreateFrame("Frame", "HuaGuDuoBadgeMenu", UIParent)
menu:SetSize(BADGE_MENU_W, #BADGE_MENU_ITEMS * BADGE_MENU_ROW + 6)
menu:SetFrameStrata("TOOLTIP")
menu:SetFrameLevel(120)
menu:EnableMouse(true)
menu:SetClampedToScreen(true)
-- 纯色底: 只为可读性, 无边框/雕花/贴图装饰
local bg = menu:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints(menu)
bg:SetTexture(WHITE)
bg:SetVertexColor(0.06, 0.07, 0.09, 0.97)
for i, it in ipairs(BADGE_MENU_ITEMS) do
local b = CreateFrame("Button", nil, menu)
b:SetSize(BADGE_MENU_W - 8, BADGE_MENU_ROW)
b:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -3 - (i - 1) * BADGE_MENU_ROW)
local hl = b:CreateTexture(nil, "HIGHLIGHT")
hl:SetAllPoints(b)
hl:SetTexture(WHITE)
hl:SetVertexColor(cv(C.highlight))
local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(fs)
fs:SetPoint("LEFT", b, "LEFT", 6, 0)
fs:SetText(it[1])
fs:SetTextColor(cv(C.textHi))
b:SetScript("OnClick", function() closeBadgeMenu(); it[2]() end)
end
menu:SetScript("OnShow", function() badgeMenuShown = true end)
menu:SetScript("OnHide", function()
badgeMenuShown = false
--[标准 Hide 路径(含 FrameXML 的 CloseSpecialWindows 关特殊窗口)也要把 catcher 收掉,
--否则透明全屏 catcher 会残留, 变成"点哪都先关一次菜单"的鬼影]
if UI.badgeMenuCatcher then UI.badgeMenuCatcher:Hide() end
if refreshBadgeHover then refreshBadgeHover() end
end)
--[2026-12-30 修复(c029de1 泰坦实测): 按 Esc 关菜单会同时弹出游戏菜单(双弹).
--原因: 原实现用 EnableKeyboard+SetFocus+OnKeyDown 抢先关菜单, 这一下消费了按键但
--ESC 的绑定仍会继续走到 ToggleGameMenu; 此时没有"特殊窗口"可关, 于是打开游戏菜单.
--改为标准机制: 把菜单名登记进 UISpecialFrames, 由 FrameXML 的 CloseSpecialWindows
--在 ToggleGameMenu 之前把它关掉并返回 1, 游戏菜单因此不会弹出.
--菜单是普通 Frame(无受保护属性/无安全模板), 只往普通全局数组插一个名字, 不写受保护帧,
--不产生 taint; 同时删掉 ToggleGameMenu 后置钩子, 从根上避免"关一次又开一次".
if type(UISpecialFrames) == "table" then
local listed = false
for _, v in ipairs(UISpecialFrames) do
if v == "HuaGuDuoBadgeMenu" then listed = true; break end
end
if not listed then table.insert(UISpecialFrames, "HuaGuDuoBadgeMenu") end
end
menu:Hide()
badgeMenu = menu
return menu
end
--[全屏透明 catcher: 接住菜单外的任何点击 → 关闭菜单(不拦截其它键, 不改变镜头/输入)]
local catcher = CreateFrame("Frame", "HuaGuDuoBadgeMenuCatcher", UIParent)
catcher:SetAllPoints(UIParent)
catcher:SetFrameStrata("TOOLTIP")
catcher:SetFrameLevel(110)
catcher:EnableMouse(true)
catcher:SetScript("OnMouseDown", function() closeBadgeMenu() end)
catcher:Hide()
UI.badgeMenuCatcher = catcher
function UI.openBadgeMenu()
local menu = buildBadgeMenu()
if menu:IsShown() then closeBadgeMenu(); return end
catcher:Show()
menu:SetFrameLevel((catcher:GetFrameLevel() or 1) + 5)
menu:ClearAllPoints()
local corner = HUD_CORNERS[db.hudCorner] and db.hudCorner or "TOPLEFT"
local right = corner:find("RIGHT") ~= nil
local top = corner:find("TOP") ~= nil
if top then
if right then
menu:SetPoint("TOPRIGHT", badge, "BOTTOMRIGHT", 0, -2)
else
menu:SetPoint("TOPLEFT", badge, "BOTTOMLEFT", 0, -2)
end
else
if right then
menu:SetPoint("BOTTOMRIGHT", badge, "TOPRIGHT", 0, 2)
else
menu:SetPoint("BOTTOMLEFT", badge, "TOPLEFT", 0, 2)
end
end
badgeMenuShown = true
menu:Show()
if menu.Raise then menu:Raise() end
end
--[审计口: 冒烟据此断言"五项菜单/无空菜单/开合状态/ESC 走 UISpecialFrames"]
UI.badgeMenu = {
count = #BADGE_MENU_ITEMS,
labels = (function() local o = {} for i, it in ipairs(BADGE_MENU_ITEMS) do o[i] = it[1] end return o end)(),
open = function() UI.openBadgeMenu() end,
close = closeBadgeMenu,
isOpen = function() return badgeMenu and badgeMenu:IsShown() and true or false end,
escVia = "UISpecialFrames",
}

local noopLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
local _nf = noopLabel:GetFont()
local noopPt = 0
local function fitNoop()
local w = (slotFrames[HUD_MID] and slotFrames[HUD_MID]:GetWidth()) or (HUD_SLOT * (db.scale or 1))
local pt = math.max(10, math.floor(w * 0.42 + 0.5))
if pt ~= noopPt then
noopPt = pt
noopLabel:SetFont(_nf, pt, "OUTLINE")
end
end
noopLabel:SetFont(_nf, 16, "OUTLINE")
--[待机提示画在中心槽上(信息带唯一保留的文字状态)]
noopLabel:SetPoint("CENTER", panel, "CENTER", 0, 0)
noopLabel:SetJustifyH("CENTER")
noopLabel:SetTextColor(cv(C.brand))
UI.paintDefault(function() noopLabel:SetTextColor(cv(C.brand)) end)
--[2026-11-04 治疗坦克改造: 治疗专精待机文案区分, 避免"待机"被误解为无掉血时完全空等]
local HEALER_SPEC_KEYS = {
["PALADIN:HOLY"] = true, ["PRIEST:DISCIPLINE"] = true, ["PRIEST:HOLY"] = true,
["SHAMAN:RESTORATION"] = true, ["DRUID:RESTORATION"] = true,
}
noopLabel:SetText("待机")
noopLabel:Hide()

--[2026-12-29 HUD最小化: 技能名标签与 layoutTexts 一并删除(showName 设置项已清理);
-- 版式只剩信息带+上下功能带, 缩放时统一由 layoutHud 重排]
--[2027-01-02 P1: 职责布局的几何出口 —— 交给 HudLayout 的全部是"已有 frame", 它只改锚点/尺寸/显隐]
UI._hudElements = {
panel = panel, slots = slotFrames, mid = HUD_MID,
topTrack = topTrack, castTrack = castTrack, castFill = castFill, castText = castText,
cooldown = cooldown, noopLabel = noopLabel,
castBtn = function() return _G.HuaGuDuoCastButton end,
pad = HUD_PAD,
}
layoutHud = function()
local v = db.scale or 1
local w, h = hudPanelSize(v)
local bandW, slot, side, gap, pad = hudMetrics(v)
--[2027-01-02 Adaptive HUD P1: 职责布局只决定"槽位清单/队伍列", 3 槽几何仍由本函数按原路径执行.
-- classic(默认)时 HudLayout.apply 只回一份 P0 描述符: 不建 Frame、不注册事件, 与 P0 逐项一致]
if HuaGuDuo.HudLayout and HuaGuDuo.HudLayout.apply then
HuaGuDuo.HudLayout.apply(db.hudRoleLayout, { w = w, h = h, bandW = bandW, slot = slot,
side = side, gap = gap, pad = pad, scale = v })
end
panel:SetSize(w, h)
layoutResBars()
-- GCD 节奏圈跟随中心槽
local mid = slotFrames[HUD_MID]
cooldown:ClearAllPoints()
cooldown:SetPoint("TOPLEFT", mid, "TOPLEFT", 0, 0)
cooldown:SetPoint("BOTTOMRIGHT", mid, "BOTTOMRIGHT", 0, 0)
noopLabel:ClearAllPoints()
noopLabel:SetPoint("CENTER", mid, "CENTER", 0, 0)
fitNoop()
resizeCastBtn()
--[2027-01-02 P1: auto 模式在这里收口(核心槽可能已被放大/移位, GCD 圈与安全按钮要跟着走);
-- classic 直接返回, P0 的锚点结果保持不变]
if HuaGuDuo.HudLayout and HuaGuDuo.HudLayout.reapply then HuaGuDuo.HudLayout.reapply() end
--[2026-12-30 M6 阶段1: 缩放/侧槽变化后把辅助信息与临时提示层一起重排(字号随缩放)]
if HuaGuDuo.HudManager then HuaGuDuo.HudManager.layout() end
end
UI.layoutHud = layoutHud

local function applyBrandScale(v)
-- 显式设尺寸, 防止 GetWidth 在面板首次显示前返回 0 导致条尺寸为负
local w, h = hudPanelSize(v or db.scale)
panel:SetSize(w, h)
layoutHud()
end
applyBrandScale(db.scale)
--[2026-12-30 六页设置面板: 新面板的主面板缩放滑块走同一个出口, 不复制布局逻辑]
UI.applyScale = applyBrandScale
-- 立即刷新一次施法条/符文状态, 不等 resTicker 第一拍
updateResBars()

--[2026-12-29 HUD最小化: 四边框空表 edges 与 db.showBorder/showName 一并删除, 不留死配置]


--[2026-11-01 拖动跟手修复v2: 上一版加了 SetClampedToScreen(true), 拖动时会被持续钳制在屏幕内,
-- 贴近边缘就"拉不动/弹回", 与其它可拖动窗口手感不一致。现改为:
--   1) 拖动期间不做任何钳制(RegisterForDrag + StartMoving, 与 HGD_CDTimeline 的 cdFrame 同构);
--   2) 松手时只在"完全拖出屏幕"的情况下才拉回, 保证图标至少有一小块可见;
--   3) 正常松手不重锚, 图标停在指尖松开的位置(零跳动)。
-- 右击打开设置保持不变; 战斗中/锁定位置不响应拖动。]
panel:RegisterForDrag("LeftButton")
--[2026-11-29 战斗中拖动 taint 修复: StopMovingOrSizing 是受保护函数, 战斗中由插件调用会
-- 触发污染导致"界面行为失效"被拦(诊断实录: 被拦函数=HuaGuDuoPanel:StopMovingOrSizing)。
-- OnDragStart 虽有 InCombatLockdown 守卫, 但存在"非战斗开始拖动→途中进战→战斗中松手"
-- 的窗口, OnDragStop 仍会在战斗中触发。把收尾逻辑抽成 applyDragStop, 战斗中 defer 到
-- PLAYER_REGEN_ENABLED 脱战后执行, 与本文件 deferKeyboardEnable 同构; 战斗期间面板暂随
-- 光标, 脱战后一次性停止+存位置, 零报错]
local function applyDragStop()
panel:StopMovingOrSizing()
local x, y = panel:GetCenter()
local ux, uy = UIParent:GetCenter()
if not (x and y and ux and uy) then return end
local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
local pw, ph = panel:GetWidth(), panel:GetHeight()
local MIN_VIS = 20
local cx, cy = x, y
if cx + pw/2 < MIN_VIS then cx = MIN_VIS - pw/2 end
if cx - pw/2 > sw - MIN_VIS then cx = sw - MIN_VIS + pw/2 end
if cy + ph/2 < MIN_VIS then cy = MIN_VIS - ph/2 end
if cy - ph/2 > sh - MIN_VIS then cy = sh - MIN_VIS + ph/2 end
db.x, db.y = cx - ux, cy - uy
if cx ~= x or cy ~= y then
panel:ClearAllPoints()
panel:SetPoint("CENTER", UIParent, "CENTER", db.x, db.y)
end
end
local function deferDragStop()
runOutOfCombat(applyDragStop)
end
panel:SetScript("OnDragStart", function(self)
if InCombatLockdown() or db.lockPos then return end
setHudHover(true)
self:StartMoving()
end)
panel:SetScript("OnDragStop", function(self)
deferDragStop()
refreshHudHover()
end)
panel:SetScript("OnMouseUp", function(self, b)
if b == "RightButton" then
if HuaGuDuo.UI and HuaGuDuo.UI.openConfig then
HuaGuDuo.UI.openConfig()
end
end
end)

local noopBreath = false

--[2026-10-11 v2.3 性能优化: updateDisplay变更检测——SetText/SetTexture/SetCooldown/SetVertexColor
-- 即使参数相同也会触发布局与渲染提交, 20Hz刷新下是最大CPU热点. 状态未变化时全部跳过]
local lastDisp = {
id = -1, macro = nil, tex = nil,
cdS = -1, cdE = -1, dimmed = nil, noopOn = nil
}

--[2026-12-29 HUD最小化 信息带状态:
-- hist  = 已释放过的推荐(最近在前, 最多1项) → 中心左侧槽
-- chain = 后继推荐(不含当前, 最多1项)    → 中心右侧槽
-- band  = 当前这一拍要显示的槽内容(索引与 slotFrames 对齐), 只在推荐序列变化时重建]
local hist = {}
local chain = {}
local chainAt = 0
local CHAIN_MIN_INTERVAL = 0.5   -- 后继链求值代价高, 契约要求调用方节流(≥0.5s)
local band = {}
local BAND_FADE = 0.12           -- 槽位 alpha 插值时长(秒), 避免推进时硬切

--[alpha 渐变公式: d = 距中心槽的格数; a = max(0.08, 1 - 0.46*d).
-- 3 槽时 d=0→1.00 / d=1→0.54, 中心清晰、两侧半透; 公式保留 d≥2 分支(0.08)以兼容将来扩槽]
local function bandAlpha(i)
local d = math.abs(i - HUD_MID)
return math.max(0.08, 1 - 0.46 * d)
end

--[2026-10-30 换肤: 图标按皮肤iconTint相乘着色(默认=纯白保持原图), 冷却变暗时再乘iconDim;
-- 只作用于中心槽(当前推荐), 两侧历史/后继槽保持原色, 切换皮肤即时重绘]
local function applyIconTint(dim)
local t = C.iconTint or { 1, 1, 1 }
local d = C.iconDim or { 1, 1, 1 }
local mid = slotFrames[HUD_MID]
local tex = mid and mid.tex
if not tex then return end
if dim then
tex:SetVertexColor(d[1] * t[1], d[2] * t[2], d[3] * t[3], 1)
else
tex:SetVertexColor(t[1], t[2], t[3], 1)
end
end
UI.paintDefault(function() applyIconTint(lastDisp.dimmed) end)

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

--[2026-12-30 QA 71b7d67 修复: 空槽统一清理入口. id/tex 任一为空(含 hist=1 但 id=nil 的
-- 历史槽)时整槽 alpha=0、贴图置 nil 并隐藏、文本(若有)隐藏, 同时清掉 _id/_target/_alpha,
-- 不再可能"只清了 id/贴图, frame 的 0.54 alpha 还留着"]
local function bandClearSlot(f)
if not f then return end
f._id = nil
f._target = nil
f._alpha = nil
f:SetAlpha(0)
if f.tex then
f.tex:SetAlpha(0)
f.tex:SetTexture(nil)
f.tex:Hide()
end
end
bandHideSlots = function()
for i = 1, HUD_SLOTS do bandClearSlot(slotFrames[i]) end
end

--[2026-12-29 HUD最小化 信息带刷新: 只在推荐序列变化时重建 band 并逐槽写贴图;
-- 槽位 frame 恒定, 一次调用内把所有槽位改完(不会出现"中心已换、左右还是空"的中间帧)]
--[R1(D1 修复补漏): 推荐内容能不能画, 由状态层统一回答(HudManager.bandContentAllowed).
-- updateDisplay 每 0.05s 都会走 bandApply, 若不问状态, 紧急(S3)时刚清掉的槽位会被"按 Executor
-- 当前推荐重绘"重新填满, S3 就会和低血提示并列.
--[2027-01-02 实机修复: 抑制只对 S3/暂停生效 —— S0(脱战)必须照常画推荐, 否则脱战悬停唤回是空面板]
-- 这里只做一个只读查询, 不缓存、不改任何状态, 开销是一次表查找]
local function bandApply()
--[面板不可见时一律清空槽位: 隐藏期间 ticker 停转, 若只在重建时改 alpha, 隐藏/重显之间
--会保留上一拍的 0.54 残影(QA 读数 BAND hist=1 1:-:0.54)]
if not panel:IsShown() then bandHideSlots() return end
--[R1: 状态判定"推荐不该占屏"(S3/暂停)时, 同一拍就把槽位清掉, 不留一次重绘窗口.
-- 内联查询而不另立函数: UI.lua 主 chunk 的 local 数已到 200 上限]
local hmc = HuaGuDuo.HudManager
if hmc and type(hmc.bandContentAllowed) == "function" then
local oko, allow = pcall(hmc.bandContentAllowed)
if not (oko and allow == true) then bandHideSlots() return end
end
for i = 1, HUD_SLOTS do
local f = slotFrames[i]
local e = band[i]
if e and e.id and e.id ~= 0 and e.tex then
if f._id ~= e.id then
f.tex:SetTexture(HuaGuDuo.hdIcon(e.tex))
f._id = e.id
end
f._target = bandAlpha(i)
f._alpha = f._target
--[2026-12-29 整槽 alpha(用户新增): 渐变落在"槽 frame"上, 图标/文字/边框等子元素整体继承淡出,
-- 不再只改 texture(子元素各自不透明会把渐变打散)]
f:SetAlpha(f._target)
f.tex:SetAlpha(1)
f.tex:Show()
else
--[2026-12-30 判定: "id+icon 都存在"才算有内容; 空槽走统一清理(整槽 alpha=0 + 清贴图)]
bandClearSlot(f)
end
end
end
bandRepaint = function() bandApply() end
--[清历史/后继链并同拍重绘: 脱战/换目标/切专精共用. 原来只清表、等下一拍 updateDisplay,
-- 面板隐藏或停帧时左槽会一直保持上一拍的 0.54 alpha——QA 现场残留就出在这条路径]
local function bandResetHistory()
hist = {}
chain = {}
chainAt = 0
lastDisp.id = -1
lastDisp.tex = nil
for i = 1, HUD_SLOTS do band[i] = nil end
bandApply()
end
--[对外只读导出: 冒烟门禁据此校验槽位顺序/中心alpha=1/两侧递减/最外接近0]
UI.hudBand = {
slots = slotFrames, mid = HUD_MID, total = HUD_SLOTS,
alphaAt = bandAlpha,
--[仅供冒烟: 注入脏数据(半空槽/空槽)后立刻重绘, 断言空槽 alpha=0 与贴图清理]
apply = bandApply,
--[整槽 alpha 现值(读框架本身), 冒烟据此断言"中心1.0/两侧递减/最外接近0"]
slotAlpha = function(i) return slotFrames[i] and slotFrames[i]:GetAlpha() or nil end,
current = function() return band end,
resetHistory = bandResetHistory,
historyCount = function() return #hist end,
chainCount = function() return #chain end,
}

--[2026-12-30 M6 阶段1 统一调度层接入(方案 §8.1/§8.2): 只把"已有元素"注册进 HudManager,
-- 由它统一决定显隐/排序/限额/生命周期; 这里不新建任何视觉元素, 也不复制职业或推荐判断.
-- 元素本身创建一次复用, 模块的 Show/Hide 只改已有 frame 的显隐标志, 不重建 Frame]
local HM = HuaGuDuo.HudManager
if HM then
HM.attach(panel)
-- 信息带(核心推荐, P1): 基础可见性 = 总开关 & 技能带 & !hideHud(由 applyHudVisibility 送入)
HM.register("hud.band", {
priority = 1, category = "recommend", desc = "横向信息带(已释放/当前/将释放)",
--[2027-01-02 P0: 核心推荐归 core 组(组限额不挤掉核心)]
displayGroup = "core",
densities = { "minimal", "standard", "assist" },
cond = function() return HuaGuDuo.HudManager.hudShown() end,
--[2027-01-02 P2-fix(D1): 本模块只管"面板里的推荐内容", 不再管宿主面板的显隐.
-- 面板显隐的唯一所有者是可见性层(HudManager.setHudShown; hudFade 只改 alpha):
-- 否则 S0/S3/S4 一旦把 band 判成"不该显示", 会把面板里的施法条/职业资源/紧急提示
-- 一起 Hide 掉 —— 表现为"名义活跃但看不见", 脱战悬停也唤不回来]
Show = function() if bandRepaint then bandRepaint() end end,
Hide = function() if bandHideSlots then bandHideSlots() end end,
})
-- 职业资源(符文/连击点, P1): 只在职业确有资源时显示; 连击点依赖有效目标, 无目标不显示
HM.register("hud.resource", {
priority = 1, category = "resource", desc = "职业资源(符文/连击点)",
--[2027-01-02 P0: 职业资源单独成组(resource 组限额 1, 不与队伍/辅助抢名额)]
displayGroup = "resource",
densities = { "minimal", "standard", "assist" },
cond = function() return HuaGuDuo.HudManager.hudShown() and (isDK or isComboClass) end,
autoCond = function(sc)
if isComboClass and not isDK then return sc.hasTarget and not sc.targetDead end
return true
end,
Show = function()
resOn = true
layoutResBars()
end,
Hide = function()
resOn = false
topTrack:Hide()
for i = 1, 6 do runePips[i]:Hide() end
for i = 1, 5 do comboPips[i]:Hide() end
end,
})
-- 施法条(P1): 自身读条/引导状态属当前决策必需信息, 各密度都保留; 关闭时不读 CastInfo
HM.register("hud.cast", {
priority = 1, category = "state", desc = "施法条(读条/引导进度)",
--[2027-01-02 P0: 施法条与信息带同属 core(决策必需信息, 组限额不挤掉)]
displayGroup = "core",
densities = { "minimal", "standard", "assist" },
cond = function() return HuaGuDuo.HudManager.hudShown() end,
Show = function() castOn = true end,
Hide = function()
castOn = false
castFill:Hide(); castText:Hide(); castTrack:Hide()
end,
})
-- 场景变化清理(方案 §4.2 "状态解除恢复原样, 不留残余"): 脱战/换目标时已释放与后继链作废,
-- 并强制下一拍按新场景整条重建, 不把上一目标的技能当成"已释放"继续显示
HM.onScene(function(kinds)
if kinds.combat or kinds.target then
--[2026-12-30 统一走 bandResetHistory: 清历史/后继链的同时同拍重绘, 左槽立刻 alpha=0,
-- 不再依赖下一拍 updateDisplay(隐藏/停帧时那正是残留 0.54 的来源)]
bandResetHistory()
end
end)
end

local function updateDisplay()
if badge then
if db.enabled and Executor then badge:Show() else badge:Hide() end
end
if not db.enabled or not Executor or db.showIcon == false then
--[2026-12-30 M6 阶段1: 统一走显隐入口, 让调度层记录到"当前不该显示"(否则之后恢复开关时
-- 调度层还以为一直是显示的, 不会把面板 Show 回来)]
applyHudVisibility()
return
end
--[hideHud: 只影响信息带显示; 这里不提前 return, 推荐序列照常推进(按键/模式不受影响)]
applyHudVisibility()
--[切换专精/APL: 历史(已释放)与后继链作废, 避免把上一专精的技能当成"已释放"继续显示;
-- lastDisp.id 置 -1 强制下一拍整条信息带重建]
local aplCur = HuaGuDuo.APL
local aplKey = aplCur and aplCur.key or nil
if lastDisp.aplKey ~= aplKey then
lastDisp.aplKey = aplKey
--[2026-12-30 切专精同样同拍清理, 避免旧专精历史槽残留半透明 alpha]
bandResetHistory()
end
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
--[2026-11-16 显示保持标记: 这里是"设计性保持"(推荐回落到隐藏普攻兜底时沿用上一技能图标),
-- 不是显示滞后. 对外标记保持窗口, 供真机/回归判定区分"插件故意保持"与"显示没跟上推荐"]
Executor._dispHoldUntil = GetTime() + 0.2
else
spellID = nil
end
end
--[2026-10-21 4.2回归修复"斩杀阶段显示错乱/卡死": 负ID是APL合法推荐行(合成宏), 仍按宏推荐刷新,
-- 图标取 Executor.lastIcon(由ActionList行[4]); 负ID调用GetSpellCooldown无意义故冷却圈直接清空]
if spellID and spellID ~= 0 then
local isNeg = spellID < 0
local isNoop = (Executor.lastMacro == "待机") and not hideFallback
local stateChanged = lastDisp.id ~= spellID or lastDisp.macro ~= macro or lastDisp.noopOn ~= isNoop
--[2026-11-16 修复"显示A实际放B": 载荷与显示必须同拍, 不做时间合并;
-- stateChanged 本身已过滤掉无变化的每帧调用, 不引入额外重绘开销]
if stateChanged then
lastDisp.updatedAt = GetTime()
--[2026-11-18 真机定位"推荐在快要按键时突然切换": /hgd recwatch 开启后打印每次可见变化]
if Executor and Executor._recWatch then
local _cEnd = select(4, Compat.CastInfo("player"))
print(string.format("花咕朵[显示切换] t=%.2f %s→%s 推荐=%s GCD=%.2f 读条剩=%.2f 蓝=%s",
GetTime(), tostring(lastDisp.id), tostring(spellID), tostring(Executor.lastSpellID),
(HuaGuDuo.Engine and HuaGuDuo.Engine.getGCD and HuaGuDuo.Engine.getGCD() or -1) + 0,
(_cEnd and _cEnd / 1000 - GetTime()) or 0,
tostring(UnitPower and UnitPower("player", 0))))
end
local tex
--[2026-11-12 CD显示: 物品行(饰品13/14、工程手套10)按槽位取物品图标/冷却,
-- 不再对槽位号调用 GetSpellInfo/GetSpellCooldown(槽位不是技能, 永远拿不到冷却)]
local itemSlot = Executor.lastItemSlot
if itemSlot and itemSlot > 0 then
tex = GetInventoryItemTexture and GetInventoryItemTexture("player", itemSlot) or nil
elseif not isNeg and spellID < 8000000 then
--[2026-11-16 重编号/不同rank: 图标按名称桥解析后的已学ID查询]
local dispID = (Engine and Engine.resolveID and Engine.resolveID(spellID)) or spellID
if Compat.SpellName(dispID) then tex = Compat.SpellTexture(dispID) end
end
--[2026-12-30 修复(5ff3e3a 复验): 合成动作ID(>=8000000, 治疗"单位宏"/伪action)不是真实技能ID,
-- 对它调 SpellTexture 在部分客户端会拿到资源/占位图标(名字却能解析出真实技能, 表现为
-- "解析成生命绽放却显示资源图标"). 这类行的图标权威来源是 ActionList 行[4] → Executor.lastIcon,
-- 与负ID宏行走同一口径, 因此上面一排只对真实技能ID做名字/贴图查询]
if not tex then tex = Executor.lastIcon end
if not tex then tex = "Interface\\Icons\\INV_Misc_Book_01" end
local prevNoop = lastDisp.noopOn
--[推进: 上一拍的"当前"进入历史槽(已释放), 最多保留2项; 同一技能不重复入栈]
if not isNoop and lastDisp.tex and lastDisp.id and lastDisp.id ~= 0 then
if not (hist[1] and hist[1].id == lastDisp.id) then
table.insert(hist, 1, { id = lastDisp.id, tex = lastDisp.tex })
while #hist > HUD_MID - 1 do table.remove(hist) end
end
end
--[后继链: 仅在推荐序列变化时重取, 且遵守 ≥0.5s 的节流(契约 §4.2); 首项=当前, 跳过]
local now = GetTime()
if now - chainAt >= CHAIN_MIN_INTERVAL then
chainAt = now
chain = {}
if not isNoop and Executor.getRecommendationChain then
local ok, list = pcall(Executor.getRecommendationChain, HUD_SLOTS - HUD_MID + 1)
if ok and type(list) == "table" then
for k = 2, #list do
if #chain >= HUD_SLOTS - HUD_MID then break end
chain[#chain + 1] = { id = list[k].id, tex = list[k].icon, name = list[k].name }
end
end
end
end
lastDisp.id = spellID
lastDisp.macro = macro
lastDisp.noopOn = isNoop
if isNoop then
lastDisp.tex = nil
fitNoop()
if prevNoop ~= true then
local aplNow = HuaGuDuo.APL
noopLabel:SetText((aplNow and HEALER_SPEC_KEYS[aplNow.key]) and "无残血目标" or "待机")
noopLabel:Show()
end
else
if prevNoop == true then noopLabel:Hide() end
lastDisp.tex = tex
end
--[重建信息带: 从左到右 = 已释放(历史) → 当前 → 将要释放(后继链)]
for i = 1, HUD_SLOTS do band[i] = nil end
if not isNoop then band[HUD_MID] = { id = spellID, tex = tex } end
band[HUD_MID - 1] = hist[1]
if not isNoop then
band[HUD_MID + 1] = chain[1]
end
bandApply()
--[2026-12-30 M6 阶段1: 推荐变化时通知调度层(仅"辅助"密度会推一条 P3 诊断摘要, 3s 自动消退)]
if HuaGuDuo.HudManager then HuaGuDuo.HudManager.onRecommendationChanged() end
end
local c1, c2 = 0, 0
local dimmedCD = false
--[2026-11-13 显示口径: 推荐永远是"此刻可施放"的技能(CD中的技能不会被推荐), 所以冷却圈不画技能CD,
-- 只画GCD——用来给玩家按键节奏(转圈=这个GCD还剩多少). 技能自身CD仅用于"冷却暗化"判断.
-- GCD取自探针61304(客户端在GCD期间可能把GCD当技能CD返回, 直接读技能会既不准又把真CD混进来)]
local cdID = spellID
local cdSlot = Executor.lastItemSlot
if cdSlot and cdSlot > 0 then
--[M1: 装备槽冷却选路交给 Compat; 接口缺失返回 nil, 不进入暗化]
local s0, d0 = Compat.InventoryCooldown("player", cdSlot)
if s0 and s0 > 0 and d0 and d0 > 0 and (s0 + d0 - GetTime()) > 0.1 then dimmedCD = true end
elseif not isNeg then
--[2026-11-16 重编号/不同rank: 读冷却/暗化也要按名称桥解析后的已学ID, 否则原ID查不到CD]
local cdIDResolved = (Engine and Engine.resolveID and Engine.resolveID(spellID)) or spellID
cdID = cdIDResolved
--[M4 兼容层收敛: 冷却读取走 Compat(C_Spell/旧全局/按名称三条路只在兼容层级联)]
local s0, d0 = Compat.SpellCooldown(cdIDResolved)
--时长>2s才算技能自身真CD(≤2s按GCD口径, 不暗化)
if s0 and s0 > 0 and d0 and d0 > 2 and (s0 + d0 - GetTime()) > 0.1 then dimmedCD = true end
end
local gs, gd = Compat.SpellCooldown(61304)
if gs and gs > 0 and gd and gd > 0 then
local remG = gs + gd - GetTime()
if remG > 0 and remG <= 2 then c1, c2 = gs, gd end
elseif not isNeg and not (cdSlot and cdSlot > 0) then
--[探针不可用: 退回技能CD且时长≤1.5s(近似GCD), 避免个别客户端完全无转圈]
local s0, d0 = Compat.SpellCooldown(cdID or spellID)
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
--[无推荐: 整条信息带一起清空, 不残留上一拍的槽位(避免"空帧"观感)]
for i = 1, HUD_SLOTS do band[i] = nil end
bandApply()
cooldown:Clear()
applyIconTint(false)
end
end

noopBreath = (Executor.lastMacro == "待机") and not hideFallback
end

--[2026-11-06 切换提速: 对外暴露即时重绘入口. Executor 一换推荐位就调用, 主图标当帧切换,
-- 不再等下面 updater 的0.05s轮询(释放技能后"慢半拍"的主要来源之一)]
UI.refreshNow = updateDisplay
--[2026-11-16 回归可观测: 对外只读当前"玩家可见图标"对应的技能ID/宏文本(与HUD同源 lastDisp).
-- 用于校验"看到什么就放什么"——之前 HUD 的100ms合并让可见图标滞后于按钮载荷, 只有读 lastDisp 才能覆盖]
UI.getDisplayedSpell = function() return lastDisp.id, lastDisp.macro, lastDisp.updatedAt end

local updater = CreateFrame("Frame")
local animTimer = 0
local dispTimer = 0
local specTimer = 0
local _GetTime, _sin = GetTime, math.sin
updater:SetScript("OnUpdate", function(self, elapsed)
--[2026-10-11 v2.3 性能优化: 插件禁用且面板已隐藏时跳过全部每帧工作]
if db.enabled == false and not panel:IsShown() then return end
--[2026-12-29 HUD渐隐: 每帧按真实 elapsed 插值(不随 0.05s 节流跳变), 只改 alpha 不改显隐]
stepHudFade(elapsed)
--[角标可见性独立插值(15 档淡入淡出), 与信息带渐隐互不影响]
stepBadgeFade(elapsed)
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
deferKeyboardEnable = function(f, propagate)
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
TEX_OWL = TEX_OWL,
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
UI.paintDefault(function() cPanelBg:SetVertexColor(cv(C.surfaceHi)) end)

local cFrame = makeNineSlice(cfg, TXC.TEX_WINFRAME, 24)
UI.paintDefault(function()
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
UI.paintDefault(function() cHeaderOrn:SetVertexColor(cv(C.trimCorner, 0.55)) end)

--[2026-11-01 标题移到窗体外部顶部: 从上到下依次是 猫头鹰浮雕 / 名称(加大立体浮雕) / 版本号 两行;
-- 立体浮雕做法=同一文字画三层(右下暗色阴影层 + 左上亮色高光层 + 中间本体层), 偏移1px产生凸起感]
local titleOwl = cfg:CreateTexture(nil, "OVERLAY")
titleOwl:SetTexture(TXC.TEX_OWL)
titleOwl:SetSize(56, 56)
titleOwl:SetPoint("BOTTOM", cfg, "TOP", 0, 40)
titleOwl:SetVertexColor(cv(C.trimCorner, 0.92))
UI.paintDefault(function() titleOwl:SetVertexColor(cv(C.trimCorner, 0.92)) end)
--[2026-11-03 材质重制: 猫头鹰后面补一枚暖金刻纹印章, 冷银猫头鹰压在暖色环上形成品牌焦点;
-- 印章在窗框外, 用BACKGROUND层仍能显示(纹理不受父框裁剪)]
local titleSeal = cfg:CreateTexture(nil, "BACKGROUND")
titleSeal:SetTexture(TXC.TEX_SEAL)
titleSeal:SetSize(78, 78)
titleSeal:SetPoint("CENTER", titleOwl, "CENTER", 0, 0)
UI.paintDefault(function() titleSeal:SetVertexColor(cv(C.warm, 0.45)) end)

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
UI.paintDefault(function() titleName:SetTextColor(cv(C.titleText)) end)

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
UI.paintDefault(function() titleVer:SetTextColor(cv(C.brand)) end)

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
UI.paintDefault(function() authorText:SetTextColor(cv(C.brand)) end)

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
UI.paintDefault(function() closeBg:SetVertexColor(cv(C.inset)) end)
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
UI.paintDefault(function() closeX:SetVertexColor(cv(C.textMid)); closeX2:SetVertexColor(cv(C.textMid)) end)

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
UI.paintDefault(function() for _, d in ipairs(gripDots) do d:SetVertexColor(cv(C.accentDim)) end end)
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
--[2026-11-29 精简: 页签4个(基本/显示/输出/治疗), 档案/工具/说明已移除入口]
local tabNames = { "基本", "显示", "输出", "治疗" }
--[2026-11-01 页签收进边框安全区: 左右各留20，tabW按500宽计算]
--[2026-11-29 精简: 移除档案/工具/说明三个页签, 只保留基本/显示/输出/治疗]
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
tb:SetScript("OnClick", function() showPageClassic(i) end)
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
UI.paintDefault(paintTabs)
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
UI.paintDefault(function() tabDiv:SetVertexColor(cv(C.line)) end)

--[2026-12-30 总览修复(showPage 错位): 原先建 7 个页帧, 公开页 1..4 经 PAGE_MAP={1,2,4,5} 映射到
-- 内部帧, 3/6/7 三个"档案/工具/说明"空帧仍随面板创建(纯残留, 无任何控件). 现只建 4 帧,
-- 公开页号与内部帧下标一一对应(PAGE_MAP 恒等), 旧入口 /hgd + UI.showPage(1..4) 行为不变]
local PAGE_MAP = { 1, 2, 3, 4 }
for i = 1, 4 do
local pg = CreateFrame("Frame", nil, cfg)
pg:SetPoint("TOPLEFT", cfg, "TOPLEFT", 0, PAGE_Y)
pg:SetSize(CFG_W, 200)
pages[i] = pg
end
--[2026-10-14 外部APL导入: 基本页新增"APL方案"行(y-98, 按钮高20), 页高76->122]
pages[1]:SetSize(CFG_W, 122)
pages[2]:SetSize(CFG_W, 290) --[2026-12-29 新增两侧槽滑块/hideHud 两行后加高; 2026-12-30 再增一键驱散一行; 2026-12-31 该页下线一块分区后再减 112]
TXC.PAGE_FULL_H[1] = (-PAGE_Y) + 122 + 24
TXC.PAGE_FULL_H[2] = (-PAGE_Y) + 402 + 24

local lastContentH = {}
local function unifyPanelHeight()
local h = 0
for i = 1, 2 do if (TXC.PAGE_FULL_H[i] or 0) > h then h = TXC.PAGE_FULL_H[i] end end
local dpsH = math.max((-PAGE_Y) + 160 + 24, (-PAGE_Y) + (lastContentH[3] or 0) + 24)
local healH = math.max((-PAGE_Y) + 84 + 24, (-PAGE_Y) + (lastContentH[4] or 0) + 24)
--[2026-11-29 精简: 移除档案/工具/说明页, 面板高度只按基本/显示/输出/治疗四页计算]
if dpsH > h then h = dpsH end
if healH > h then h = healH end
--[2026-10-08 v2.0 UI调整: 加上致谢和声明的高度]
h = h + 140
cfg:SetSize(CFG_W, h)
end

showPageClassic = function(i)
--[2026-12-30 总览修复: 页号归一到公开页 1..4; 非法/旧的内部页号按 PAGE_MAP 兜底到基本页]
i = tonumber(i) or 1
if i < 1 or i > 4 then i = PAGE_MAP[i] or 1 end
activePage = i
--[2026-10-31 切页/关面板时收起"技能自动释放"列表浮层, 防浮层残留盖住其它页签]
if UI.hideSpellPop then UI.hideSpellPop() end
for k = 1, 4 do pages[k]:SetShown(false) end
pages[PAGE_MAP[i]]:SetShown(true)
paintTabs()
if i == 3 then
relayoutBurst()
elseif i == 4 then
relayoutHeal()
end
--[2026-11-29 精简: 移除档案/工具页签, 不再需要 refreshProfileList / showToolList 切页回调]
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
UI.paintDefault(function() tipBg:SetVertexColor(cv(C.tipBg)) end)
local tipBorder = tipFrame:CreateTexture(nil, "BORDER")
tipBorder:SetPoint("TOPLEFT", tipFrame, "TOPLEFT", -1, 1)
tipBorder:SetPoint("BOTTOMRIGHT", tipFrame, "BOTTOMRIGHT", 1, -1)
tipBorder:SetTexture(WHITE)
tipBorder:SetVertexColor(cv(C.tipBd))
UI.paintDefault(function() tipBorder:SetVertexColor(cv(C.tipBd)) end)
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
UI.paintDefault(function()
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
--[版本隔离 A04: 经典面板按 SETTINGS.flavors/caps 置灰时要改标签文案, 这里把标签与原文留在控件上,
-- 由 UI.applyFlavorGates 统一处理(避免两套面板各写一份判定)]
cb._hgdLabel, cb._hgdCaption = lbl, caption

local _lw = (x == COL1) and (COL2 - x - 6 - 16 - 4) or (CFG_W - x - 6 - 16 - 4)
lbl:SetWidth(math.max(60, _lw))
lbl:SetWordWrap(false)
if tipText then makeTip(cb, tipText) end
UI.paintDefault(function()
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
UI.paintDefault(function()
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
UI.paintDefault(function()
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

local pageBasic, pageShow, pageDPS, pageHeal = pages[1], pages[2], pages[3], pages[4]


local y = -8
local enableLbl, enableRefresh
enableCb, enableLbl, enableRefresh = makeCheck(pageBasic, COL1, y, "启用插件", function() return db.enabled end, function(v)
db.enabled = v
if Executor.setEnabled then Executor.setEnabled(v) end
end, "开启/关闭整个循环提示功能")
stateResync[#stateResync + 1] = enableRefresh
--[2026-11-29 提示音勾选框从已移除的工具页迁移至基本页: 功能完好(Executor按db.sounds播放), 保留GUI入口;
-- 控件引用挂UI._sndCb字段供syncUI回填, 避免新增buildConfig upvalue]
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
UI.paintDefault(function() if updateStatusText then updateStatusText() end end)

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
if UI.updateModeBadge then UI.updateModeBadge() end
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

-- APL方案下拉弹层(自绘, 挂在cfg上, DIALOG层级浮于面板之上)
local aplDropPop = CreateFrame("Frame", nil, cfg)
aplDropPop:SetFrameStrata("DIALOG")
aplDropPop:EnableMouse(true)
aplDropPop:Hide()
local aplPopBg = aplDropPop:CreateTexture(nil, "BACKGROUND")
aplPopBg:SetAllPoints(aplDropPop)
aplPopBg:SetTexture(WHITE)
aplPopBg:SetVertexColor(cv(C.popBg))
UI.paintDefault(function() aplPopBg:SetVertexColor(cv(C.popBg)) end)
local aplPopBd = aplDropPop:CreateTexture(nil, "BORDER")
aplPopBd:SetPoint("TOPLEFT", aplDropPop, "TOPLEFT", -1, 1)
aplPopBd:SetPoint("BOTTOMRIGHT", aplDropPop, "BOTTOMRIGHT", 1, -1)
aplPopBd:SetTexture(WHITE)
aplPopBd:SetVertexColor(cv(C.insetBd))
UI.paintDefault(function() aplPopBd:SetVertexColor(cv(C.insetBd)) end)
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
UI.paintDefault(function() hl:SetVertexColor(cv(C.highlight)) end)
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
--[2026-12-29 角标菜单"切换 APL": 复用基本页 APL 方案下拉(打开面板→基本页→展开下拉),
-- 不另造一套选择器, 切换结果与手动点下拉完全一致]
UI.openAPLPicker = function()
if HuaGuDuo.UI and HuaGuDuo.UI.openConfig then HuaGuDuo.UI.openConfig() end
showPageClassic(1)
buildAPLPopRows()
aplDropPop:ClearAllPoints()
aplDropPop:SetPoint("TOPLEFT", aplDropBtn, "BOTTOMLEFT", 0, -2)
aplDropPop:Show()
end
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
UI.paintDefault(function() dlgBg:SetVertexColor(cv(C.popBg)) end)
local dlgBd = aplDlg:CreateTexture(nil, "BORDER")
dlgBd:SetPoint("TOPLEFT", aplDlg, "TOPLEFT", -1, 1)
dlgBd:SetPoint("BOTTOMRIGHT", aplDlg, "BOTTOMRIGHT", 1, -1)
dlgBd:SetTexture(WHITE)
dlgBd:SetVertexColor(cv(C.insetBd))
UI.paintDefault(function() dlgBd:SetVertexColor(cv(C.insetBd)) end)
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
UI.paintDefault(function() b:SetVertexColor(cv(C.inset)); d:SetVertexColor(cv(C.insetBd)) end)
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
UI.paintDefault(function() sbBg:SetVertexColor(cv(C.inset)); sbBd:SetVertexColor(cv(C.insetBd)) end)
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
UI.paintDefault(function() disclaimerText:SetTextColor(cv(C.warm)) end)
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
UI.paintDefault(function() scaleLbl:SetTextColor(cv(C.textMid)) end)
y = -36
scaleSlider = makeSlider(pageShow, COL1, y, 0.5, 3.0, 0.1, function() return db.scale end, function(v)
db.scale = v
--[信息带/上下功能带/点击按钮全部按新缩放重排]
applyBrandScale(v)
end, "主面板大小(0.5~3倍, 含信息带, 即时生效)", function(v) return math.floor(v * 100) .. "%" end)
--[2026-12-29 M6 UI取舍: 原「资源条轨道」透明度滑条随血条/蓝条/跑马灯一并删除(设置项+存档键)]
y = y - 36
--[2026-12-29 HUD最小化: 「技能名称」勾选框随技能名标签一并删除(showName 存档键已清理);
-- 冷却暗化移到第2列, 与冷却转圈同一行, 不留空洞]
showCb = makeCheck(pageShow, COL1, y, "冷却转圈", function() return db.showCD end, function(v) db.showCD = v end, "GCD期间中心槽显示转圈节奏(不显示数字)")
dimCb = makeCheck(pageShow, COL2, y, "冷却暗化", function() return db.dimCooldown end, function(v) db.dimCooldown = v end, "技能冷却中中心槽图标自动压暗, 就绪恢复全彩")
y = y - 32
showIconCb = makeCheck(pageShow, COL1, y, "显示技能带", function() return db.showIcon end, function(v)
db.showIcon = v
applyHudVisibility()
end, "横向技能信息带显示/隐藏. 隐藏后仍可按键施放, 用 /hgd 打开面板")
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
--[2026-12-29 HUD渐隐: 设置面板可见开关, 默认开启; 关闭则整条 HUD 常显]
fadeCb = makeCheck(pageShow, COL1, y - 64, "非战斗渐隐", function()
return db.hudFade ~= false
end, function(v)
db.hudFade = v
end, "非战斗且鼠标不在HUD上时整条HUD平滑淡出(仍可悬停唤回), 进战或鼠标移入立即淡入; 关闭则常显")
y = y - 64
--[2026-11-04 分区重排: 锁定位置→基本页, 目标模式→基本页]

--[2026-12-29 hideHud(用户新增): 信息带显示开关, 默认关. 隐藏只影响信息带显示(Hide, 不占视觉),
-- 推荐计算/按键施放/模式切换全部继续; 角标仍按 hover 规则可点开菜单]
hideHudCb = makeCheck(pageShow, COL2, y, "隐藏信息带", function() return db.hideHud == true end, function(v)
db.hideHud = v and true or false
applyHudVisibility()
end, "只影响信息带显示: 隐藏后不占视觉, 推荐计算/按键/模式切换照常; 角标悬停仍可打开菜单")

--[2026-12-29 3槽HUD: 两侧槽缩放(0.5~1.0, 默认0.75); 中心槽恒 100%, 空槽 alpha 0]
y = y - 30
local sideLbl = pageShow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(sideLbl)
sideLbl:SetPoint("TOPLEFT", pageShow, "TOPLEFT", COL1 + 2, y)
sideLbl:SetText("两侧槽大小")
sideLbl:SetTextColor(cv(C.textMid))
UI.paintDefault(function() sideLbl:SetTextColor(cv(C.textMid)) end)
y = y - 20
sideSlider = makeSlider(pageShow, COL1, y, 0.5, 1.0, 0.05, function() return hudSideScale() end, function(v)
db.hudSideScale = v
--[侧槽缩放改了要重排信息带(尺寸/锚点/上下功能带宽度), 中心槽与 GCD 圈仍锚中心]
applyBrandScale(db.scale or 1)
end, "信息带两侧槽相对中心槽的大小(0.5~1.0); 中心槽恒为 100%, 布局自动居中不重叠",
function(v) return math.floor(v * 100 + 0.5) .. "%" end)

--[2026-12-30 M6 阶段1(方案 §7): 信息密度三档 + 场景自动适配开关.
-- 密度只改"显示组合"(极简=推荐+必要资源+P0 / 标准=+关键状态 / 辅助=+诊断摘要), 不改推荐与施法]
local HUD_DENSITY_TXT = { minimal = "极简", standard = "标准", assist = "辅助" }
UI._hudDensityBtn = makeFlatButton(pageShow, "信息密度: " .. (HUD_DENSITY_TXT[db.hudDensity] or "极简"), 150, 20)
UI._hudDensityBtn:SetPoint("LEFT", pageShow, "TOPLEFT", COL1, y)
makeTip(UI._hudDensityBtn, "信息密度(点击循环): 极简(推荐+必要资源+P0) / 标准(+关键状态) / 辅助(+诊断摘要, 显示 3 秒自动消退); 只改显示组合, 不影响推荐与施法")
UI._hudDensityBtn:SetScript("OnClick", function()
local hm = HuaGuDuo.HudManager
if hm and hm.cycleDensity then hm.cycleDensity() else db.hudDensity = "minimal" end
if UI.hudDensityRefresh then UI.hudDensityRefresh() end
end)
UI._hudAutoAdaptCb = makeCheck(pageShow, COL2, y, "场景自动适配", function() return db.hudAutoAdapt ~= false end, function(v)
db.hudAutoAdapt = v and true or false
if HuaGuDuo.HudManager then HuaGuDuo.HudManager.refresh(true) end
end, "按战斗/有效目标/队伍规模/单多目标/移动/危险自动调整显示组合; 关闭后只保留'不显示过期信息'的最小规则")
function UI.hudDensityRefresh()
if UI._hudDensityBtn then UI._hudDensityBtn.text:SetText("信息密度: " .. (HUD_DENSITY_TXT[db.hudDensity] or "极简")) end
if UI._hudAutoAdaptCb then UI._hudAutoAdaptCb:SetChecked(db.hudAutoAdapt ~= false) end
end

--[2026-12-30 M6 治疗一键驱散: 开关默认关. 仅治疗专精+开启时把队友可驱散debuff提升为
-- 最高优先级动作; 关闭时对 APL/推荐/按键/HUD 零改动. 目标优先级/去重规则见 docs/design/m6-dispel.md]
y = y - 30
UI._dispelCb = makeCheck(pageShow, COL1, y, "一键驱散(治疗)", function()
return db.dispelEnabled == true
end, function(v)
db.dispelEnabled = v and true or false
local d = HuaGuDuo.Dispel
if d and d.Sync then d.Sync() end
end, "仅治疗专精生效: 队伍/团队成员带可驱散debuff时, 按键优先对其驱散(每次处理一个目标); 战斗中切换开关会在脱战后生效")
local dispelHint = pageShow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
setSmall(dispelHint)
dispelHint:SetPoint("LEFT", UI._dispelCb, "RIGHT", 10, 0)
dispelHint:SetText("坦克/治疗 > 自己 > 其他")
dispelHint:SetTextColor(cv(C.textMid))
UI.paintDefault(function() dispelHint:SetTextColor(cv(C.textMid)) end)
UI.dispelHint = dispelHint

--[恢复默认设置]
y = y - 32
local resetBtn = makeFlatButton(pageShow, "恢复默认设置", 180, 24)
resetBtn:SetPoint("LEFT", pageShow, "TOPLEFT", COL1, y)
do
local _rn = 0
for _, e in ipairs(SETTINGS.keys) do if e.reset then _rn = _rn + 1 end end
makeTip(resetBtn, string.format("把设置注册表里 %d 个用户设置键(含主面板大小/两侧槽/冷却/渐隐/信息密度/驱散/键位/自动种族饰品药水/禁用AOE/贴角/信息带位置)恢复默认并即时生效；新面板“恢复全部默认”的“全部可见设置”还包含治疗阈值/调试日志/性能档等内部可见项，两个面板口径不同", _rn))
end
--[2026-12-30 总览修复: 恢复默认改为遍历 SETTINGS.keys(与 /hgd export 同一键集),
-- 不再手抄一份"恢复默认清单" —— 原清单漏了 enabled/autoRacial/autoTrinket/autoPotion/
-- disableAOE/hudCorner/x/y 共 8 个键, 出现"能导出却不能恢复默认"]
UI.resetSettings = function()
for _, e in ipairs(SETTINGS.keys) do
if e.reset then
if e.kind == "map" then
db[e.key] = {}
elseif e.def == nil or e.def == SETTINGS.unset then
db[e.key] = nil
else
db[e.key] = e.def
end
end
end
-- 运行层重放: 缩放/位置/贴角/键位/启用/信息带/HUD 调度/驱散
applyBrandScale(db.scale or 1)
panel:ClearAllPoints()
panel:SetPoint("CENTER", UIParent, "CENTER", db.x or 0, db.y or 0)
if UI.applyBadgeCorner then UI.applyBadgeCorner() end
if UI.updateModeBadge then UI.updateModeBadge() end
if Executor and Executor.setKeybind then Executor.setKeybind(db.keybind or "F8") end
if Executor and Executor.setKeybind2 then Executor.setKeybind2(db.keybind2) end
if Executor and Executor.setKeybindCycle then Executor.setKeybindCycle(db.keybindCycle) end
if Executor and Executor.setEnabled then Executor.setEnabled(db.enabled ~= false) end
if HuaGuDuo.Dispel and HuaGuDuo.Dispel.Sync then HuaGuDuo.Dispel.Sync() end
applyHudVisibility()
if HuaGuDuo.HudManager then HuaGuDuo.HudManager.refresh(true) end
-- 控件回填(与 syncUI 同口径, 只覆盖本页/本键相关的控件)
if scaleSlider then scaleSlider:SetValue(db.scale or 1) end
if showCb then showCb:SetChecked(db.showCD ~= false) end
if dimCb then dimCb:SetChecked(db.dimCooldown ~= false) end
if showIconCb then showIconCb:SetChecked(db.showIcon ~= false) end
if lockCb then lockCb:SetChecked(db.lockPos == true) end
if fadeCb then fadeCb:SetChecked(db.hudFade ~= false) end
if hideHudCb then hideHudCb:SetChecked(db.hideHud == true) end
if sideSlider then sideSlider:SetValue(hudSideScale()) end
if enableCb then enableCb:SetChecked(db.enabled ~= false) end
if aoeCb then aoeCb:SetChecked(db.disableAOE == true) end
if autoRacialCb then autoRacialCb:SetChecked(db.autoRacial ~= false) end
if autoTrinketCb then autoTrinketCb:SetChecked(db.autoTrinket ~= false) end
if autoPotionCb then autoPotionCb:SetChecked(db.autoPotion ~= false) end
if hideAutoCb then hideAutoCb:SetChecked(hideAutoAttackOn()) end
if UI._dispelCb then UI._dispelCb:SetChecked(db.dispelEnabled == true) end
if UI.hudDensityRefresh then UI.hudDensityRefresh() end
if bindBtn and bindBtn.text then bindBtn.text:SetText("按键绑定1: " .. tostring(db.keybind or "F8")) end
if bindBtn2 and bindBtn2.text then bindBtn2.text:SetText("按键绑定2: " .. tostring(db.keybind2 or "未设置")) end
if bindBtn3 and bindBtn3.text then bindBtn3.text:SetText("切换APL: " .. tostring(db.keybindCycle or "未设置")) end
--[F5: 经典重置把 perfTier 复位 full 后, 必须同步 throttleInterval=0; 旧档非档位值也在此归一]
if UI.normalizePerf then UI.normalizePerf(db) end
end
resetBtn:SetScript("OnClick", function()
UI.resetSettings()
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
local cn = Compat.SpellName(name)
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
UI.paintDefault(function() ebg:SetVertexColor(cv(C.inset)); ebd:SetVertexColor(cv(C.insetBd)) end)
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
UI.paintDefault(function()
local c = C.surfaceHi
popBg:SetVertexColor(c[1], c[2], c[3], 1)
end)
local popBd = spellPop:CreateTexture(nil, "BORDER")
popBd:SetPoint("TOPLEFT", spellPop, "TOPLEFT", -1, 1)
popBd:SetPoint("BOTTOMRIGHT", spellPop, "BOTTOMRIGHT", 1, -1)
popBd:SetTexture(WHITE)
popBd:SetVertexColor(cv(C.insetBd))
UI.paintDefault(function() popBd:SetVertexColor(cv(C.insetBd)) end)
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
UI.paintDefault(function()
chk:SetVertexColor(cv(C.checkOn))
lbl:SetTextColor(cv(C.textHi))
rowRefresh()
end)
return { cb = cb, chk = chk, lbl = lbl, icon = icon, st = st }
end

--[M4 2026-12-29 死代码清理: buildExcludeNames 全仓无调用点。其产物 exNames 已被 2026-11 的
-- "不再排除爆发/治疗辅助页已有独立开关的技能"改造取代(见下方 rebuildCastList 的 ①/② 注释),
-- 现只剩辅助件关键词排除 isAuxSkillName 在用, 故删除函数本体, 保留 AUX_NAME_KEYS/isAuxSkillName]
local AUX_NAME_KEYS = { "饰品", "药水", "手套", "炸弹", "种族特长", "生命之血" }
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
local ok, tex = pcall(Compat.SpellTexture, v)
if ok then
if type(tex) == "string" and tex ~= "" then return tex end
--[若客户端本身就是 FileDataID 图标体系, 这里返回的数字是有效贴图; 先记为候选,
-- 优先用后面能拿到的路径字符串(兼容性更好), 拿不到再回退数字]
if type(tex) == "number" and tex > 0 then numCand = tex end
end
--[GetSpellTexture不可用时回退GetSpellInfo的图标字段(本仓口径第3返回, 但不同客户端顺序有差异,
-- 按"含Interface的字符串"扫描前3个返回, 避免错位取值)]
local ok2, a, b, c = pcall(Compat.SpellInfo, v)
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
--[2026-12-29 角标菜单"自定义技能": 复用输出页"技能自动释放"逐技能列表(打开面板→输出页→展开列表),
-- 不新增独立编辑器; 勾选状态与手动展开完全一致]
UI.openSpellList = function()
if HuaGuDuo.UI and HuaGuDuo.UI.openConfig then HuaGuDuo.UI.openConfig() end
showPageClassic(3)
rebuildSpellPop()
spellPop:ClearAllPoints()
spellPop:SetPoint("TOPLEFT", spellDropBtn, "BOTTOMLEFT", 0, -2)
spellPop:Show()
spellPop:Raise()
end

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
pages[3]:SetSize(CFG_W, contentH + 8)
lastContentH[3] = contentH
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
if curKey == "PALADIN:PROTECTION" or curKey == "DEATHKNIGHT:BLOOD" or curKey == "WARRIOR:PROTECTION" then
local defSelfSave = 35
if curKey == "DEATHKNIGHT:BLOOD" then defSelfSave = 40
elseif curKey == "WARRIOR:PROTECTION" then defSelfSave = 30 end
makeHealSlider("自保触发血量:", y, 5, 70, 5,
function() return tankCfgGet("selfSaveHealthPercent", defSelfSave) end,
function(v) tankCfgSet("selfSaveHealthPercent", v) end,
function(v) return v .. "%" end); y = y - ROW_H
end
if curKey == "PALADIN:PROTECTION" then
makeHealSlider("奉献蓝量门控:", y, 0, 100, 5,
function() return tankCfgGet("consecrationManaPercent", 30) end,
function(v) tankCfgSet("consecrationManaPercent", v) end,
function(v) return v .. "%" end); y = y - ROW_H
makeHealSlider("复仇盾蓝量门控:", y, 0, 100, 5,
function() return tankCfgGet("avengersShieldManaPercent", 0) end,
function(v) tankCfgSet("avengersShieldManaPercent", v) end,
function(v) return v .. "%" end); y = y - ROW_H
makeHealSlider("命令圣印怪数:", y, 2, 6, 1,
function() return tankCfgGet("commandSealAoeCount", 3) end,
function(v) tankCfgSet("commandSealAoeCount", v) end,
function(v) return v end); y = y - ROW_H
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
pages[4]:SetSize(CFG_W, contentH + 8)
lastContentH[4] = contentH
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
--[2026-12-30 总览修复(控件注册表): 设置键→页面/控件的对照表. 键在注册表里登记了 ctl 名字,
-- 这里把真控件回填到 UI.ctl, 离线冒烟据此断言"控件数正确 / 无遗漏 / 依赖条件存在"]
UI.ctl = {
	enableCb = enableCb, bindBtn = bindBtn, bindBtn2 = bindBtn2, bindBtn3 = bindBtn3,
	scaleSlider = scaleSlider, showCb = showCb, dimCb = dimCb, showIconCb = showIconCb,
	fadeCb = fadeCb, hideHudCb = hideHudCb, sideSlider = sideSlider, lockCb = lockCb,
	hudDensityBtn = UI._hudDensityBtn, hudAutoAdaptCb = UI._hudAutoAdaptCb,
	dispelCb = UI._dispelCb,
	autoRacialCb = autoRacialCb, autoTrinketCb = autoTrinketCb, autoPotionCb = autoPotionCb,
	aoeCb = aoeCb, hideAutoCb = hideAutoCb, ddCb = ddCb,
	sndCb = UI._sndCb, mechCb = UI._mechCb,
	-- 非控件键(拖动/取数入口), 供覆盖守卫核对该键确有落点
	panel = panel, badge = badge,
}
UI.pages = pages
UI.pageMap = PAGE_MAP
UI.config = cfg
--[2026-12-30 六页设置面板: 经典面板构建时不再抢 UI.showPage —— 六页调度器在
-- UI/Settings6.lua 加载时就占用了这个出口; 只有它缺席(单独拆包)时才回落到经典页签]
if UI.showPage == nil then UI.showPage = showPageClassic end
UI.showPageClassic = showPageClassic
--[版本隔离 A04: 经典面板的 flavor 门控在控件回填之后统一执行(与六页面板共用 SETTINGS.applicable)]
UI.applyFlavorGates()
end
--[2026-10-21 D05整改: 幂等确保面板已构建——/hgd打开/UI.openConfig/导入设置/诊断命令等首次读写面板前调用.
-- 构建仅CreateFrame普通框架, 非受保护, 战斗中首次打开也安全; 拖拽/缩放原有InCombatLockdown守卫不变]
local function ensureConfig()
if cfg then return end
buildConfig()
end

--[2026-12-30 六页设置面板: 设置串生成抽成函数, /hgd export 与新面板"导出设置"共用同一份键集]
function UI.settingsExportString()
	local parts = { "ver=" .. SETTINGS.version }
	for _, e in ipairs(SETTINGS.keys) do
		if e.group == "setting" and e.export ~= false then
			local v = db[e.key]
			if v ~= nil then parts[#parts + 1] = e.key .. "=" .. tostring(v) end
		end
	end
	return table.concat(parts, " ")
end

--[2027-01-02 实机反馈(feat/feedback-snapshot): /hgd fb|feedback 与设置页按钮/角标菜单同源,
-- 全部走 Core/Feedback 的同一对 start/stop, 不另立状态机; 本函数只打印, 不复制全文。
-- 文案铁律: 任何分支都不打印"已复制"(没有回读手段), 只报通道并提示 Ctrl+C。
-- 注意: 主 chunk 已接近 Lua5.1 的 200 个局部变量上限, 这里挂 UI 表, 不新增顶层 local]
function UI.feedbackCommand(rawMsg)
	local FB = HuaGuDuo.Feedback
	if not FB then
		print("花咕朵[采集] 采集模块未加载（检查 TOC 是否登记 Core\\Feedback.lua）")
		return
	end
	local sub = tostring(rawMsg or ""):match("^%S+%s*(.-)%s*$") or ""
	local low = sub:lower()
	if low == "feedback" then
		low = ""
	elseif low:sub(1, 9) == "feedback " then
		low = low:sub(10)
	end
	local stage, rest = low:match("^(%S*)%s*(.-)$")
	stage = stage or ""
	rest = rest or ""
	if stage == "" then
		-- 不带参数 = 开/停切换（与面板主按钮同源）
		if FB.isRecording() then
			FB.stopAndPreview("user_stop")
			print("花咕朵[采集] 已停止并打开预览（选中文本后按 Ctrl+C）")
		else
			local ok, why = FB.start()
			if ok then
				print("花咕朵[采集] 开始采集（再输入 /hgd fb 停止并复制）")
			else
				print("花咕朵[采集] 无法开始: " .. tostring(why))
			end
		end
	elseif stage == "start" then
		local ok, why = FB.start()
		print(ok and "花咕朵[采集] 开始采集" or ("花咕朵[采集] 无法开始: " .. tostring(why)))
	elseif stage == "stop" then
		local ok = FB.stopAndPreview("user_stop")
		print(ok and "花咕朵[采集] 已停止并打开预览（选中文本后按 Ctrl+C）"
			or "花咕朵[采集] 当前没有在采集")
	elseif stage == "copy" then
		local i = tonumber(rest)
		local ch, seg = FB.copySegment(i or FB.segmentIndex())
		if not ch or not seg then
			print("花咕朵[采集] 暂无可复制的结果（先 /hgd fb start，再 /hgd fb stop）")
		elseif ch == "api" then
			print(string.format("花咕朵[采集] 第 %d/%d 段已调用剪贴板接口（未回读校验）；若未生效请按 Ctrl+C",
				FB.segmentIndex(), FB.segmentCount()))
		else
			print(string.format("花咕朵[采集] 第 %d/%d 段已选中，请按 Ctrl+C",
				FB.segmentIndex(), FB.segmentCount()))
		end
	elseif stage == "preview" then
		FB.setSegment(tonumber(rest) or FB.segmentIndex())
		if not FB.text() then
			print("花咕朵[采集] 暂无可预览的结果")
		elseif not FB.open() then
			print("花咕朵[采集] 预览窗不可用，已落文件通道（见 HuaGuDuoDB.feedbackExport）")
		end
	elseif stage == "status" then
		local st = FB.status()
		print(string.format("花咕朵[采集] %s · 事件=%d 丢弃=%d 通道=%s 段=%d/%d 字符=%d 推荐通道=%s",
			st.active and "采集中" or "未采集", tonumber(st.n) or 0, tonumber(st.drop) or 0,
			tostring(st.clip), tonumber(st.segments) or 0, tonumber(st.segIndex) or 1,
			tonumber(st.chars) or 0, tostring(st.rec)))
		if st.active then
			print(string.format("   已录制 %.1fs；停止用 /hgd fb stop", tonumber(st.secs) or 0))
		end
	elseif stage == "clear" then
		FB.clear()
		print("花咕朵[采集] 已清空采集缓冲与结果")
	else
		print("花咕朵[采集] 用法: /hgd fb [start|stop|copy [段号]|preview [段号]|status|clear]")
	end
end

SLASH_HUAGUDUO1 = "/hgd"
SLASH_HUAGUDUO2 = "/ly"
SlashCmdList["HUAGUDUO"] = function(msg)
--[2026-10-20 M6修复: msg整体lower会破坏大小写敏感参数——shadow的区域名(WA.GetRegion按原名精确查)、
-- import的设置串(含keybind=F8等大写值)、apl的方案id. 保留原文rawMsg供取参, 命令分发仍走lower]
local rawMsg = msg or ""
msg = rawMsg:lower()
if msg == "" or msg == "open" or msg == "cfg" or msg == "panel" or msg == "config"
	or msg == "settings" or msg == "set" then
	--[2026-12-30 六页设置面板: 默认入口改为新面板; 旧四页签面板保留一版, 用 /hgd classic 进入]
	if HuaGuDuo.Settings6 and HuaGuDuo.Settings6.open then
		HuaGuDuo.Settings6.open()
	else
		ensureConfig()
		cfg:ClearAllPoints()
		cfg:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
		cfg:Show()
		showPageClassic(activePage)
	end
elseif msg == "classic" or msg == "old" then
	--[旧面板入口(保留一版): 与新面板共用同一份设置键/存档/即时生效出口]
	ensureConfig()
	cfg:ClearAllPoints()
	cfg:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	cfg:Show()
	showPageClassic(activePage)
elseif msg == "help" or msg == "?" then
print("花咕朵: /hgd 打开设置面板(五页) /hgd classic 旧面板(保留一版)")
print("花咕朵: /hgd diag 专精诊断 /hgd detect 施放对比 /hgd data 数据诊断 /hgd status 实时状态 /hgd rec 推荐刷新记录 /hgd mech 机制诊断 /hgd ab on|off|report 真机A/B /hgd cd 冷却圈判定")
print("花咕朵: /hgd test 查看APL状态 /hgd test w 监控推荐10秒 /hgd export 导出设置 /hgd import <串> 导入设置 /hgd evalfloor <ms> 空闲求值下限")
--[2026-12-30 M6 阶段1: HUD 调度层性能/场景读数(方案 §9 建议记录项); perf 为 QA 习惯叫法的别名]
print("花咕朵: /hgd hudstats(/hgd perf) HUD 调度统计(密度/场景/刷新/活跃模块/Frame/错误)")
--[2027-01-02 Adaptive HUD P3: HUD 配置档(先预览后应用; 纯文本, 不执行 Lua)]
print("花咕朵: /hgd profile [export|import <串>|apply|cancel] HUD 配置档(导出/预览/应用/取消)")
--[2026-12-30 M6 一键驱散: 开关/本端法术表/动作行/当前选择]
print("花咕朵: /hgd dispel 一键驱散状态(开关/本端驱散法术/动作行/当前选择)")
--[M7 载具战: 状态与三档切换]
print("花咕朵: /hgd vehicle [autoOff|keep|custom] 载具战状态与切档(只提示, 不代打)")
--[2027-01-02 实机反馈: 一键采集当前专精现场并预览复制(只读; 选中文本后自行 Ctrl+C)]
print("花咕朵: /hgd fb [start|stop|copy [段号]|preview [段号]|status|clear] 实机采集推荐/施放/光环并预览复制")
--[2026-12-30 施法条诊断: 面板显隐/alpha/调度开关/CastInfo 元组/填充宽度, 排查"看不到填充"]
print("花咕朵: /hgd cast 施法条状态(面板/开关/读条元组/填充宽度)")
print("花咕朵: /hgd debugcast <技能名> <秒>|stop 施法条只读预览(不触发施法)")
--[2026-10-14 外部APL导入: help补充apl命令组说明]
print("花咕朵: /hgd apl list 查看方案 /hgd apl use <id> 切换方案 /hgd apl delete <id> 删除导入方案")
--[2026-10-15 外部APL导入: help补充shadow影子双跑说明]
print("花咕朵: /hgd shadow start [WA区域名] 影子双跑 /hgd shadow stop|report|status")
--[2026-11-29 精简: timeline/raidcd/apply/report/rules 后端模块未随插件发布, 相关命令已下架]
--[2027-01-02 P3: profile 不在下架之列——/hgd profile 由 Core/HudProfile 重新提供(见下方 profile 分支)]
--[2026-10-21 4.2回归修复: 提示音默认关闭, 命令开关与基本页勾选框均可切换]
print("花咕朵: /hgd sound [on|off] 推荐提示音(斩杀/爆发/资源溢出, 默认关闭)")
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
local nm = id ~= 0 and (Compat.SpellName(id) or tostring(id)) or "无推荐"
local nowT = GetTime()
local gs, gd = Compat.SpellCooldown(61304)
local s0, d0 = Compat.SpellCooldown(id)
local function rem(s, d) if not s or not d or d <= 0 then return 0 end return math.max(0, s + d - nowT) end
print(string.format("花咕朵[CD] 推荐=%s(%s)", tostring(nm), tostring(id)))
print(string.format("   转圈(GCD): 最近=%.2f/%.2f 剩余=%.2f | 当前探针=%.2f/%.2f 剩余=%.2f",
lcd.s or 0, lcd.d or 0, rem(lcd.s, lcd.d), gs or 0, gd or 0, rem(gs, gd)))
print(string.format("   技能自身CD=%.2f/%.2f 剩余=%.2f (仅用于暗化) | 暗化=%s",
s0 or 0, d0 or 0, rem(s0, d0), lcd.dim and "是" or "否"))
elseif msg == "hudstats" or msg == "perf" then
--[2026-12-30 M6 阶段1: HUD 调度层只读读数(更新次数/活跃模块/Frame/布局/采样/错误/场景).
-- 先手动触发一拍采样, 让"多目标/移动/危险"这几个没有事件的量在本条命令里也是当下的]
local hm = HuaGuDuo.HudManager
if not hm then
print("花咕朵[HUD] 调度层未加载(检查 TOC 是否登记 UI\\HudManager.lua / Core\\HudData.lua)")
else
pcall(hm.sampleTick)
pcall(function() hm.refresh(true) end)
for _, line in ipairs(hm.report()) do print(line) end
--[2027-01-02 P1: 职责布局读数(模式/职责/来源 override|declared|nil/槽位/队伍列), 实机排查用]
do
local hl = HuaGuDuo.HudLayout
if hl and type(hl.report) == "function" then
for _, line in ipairs(hl.report()) do print(line) end
end
end
end
elseif msg == "debugcast" or msg:sub(1, 10) == "debugcast " then
--[2026-12-30 QA 只读调试: 真机建立不了真实读条时, 用同一套施法条帧跑 0→100% 预览;
-- 不伪造事件、不碰安全按钮/执行器, 正常施法与推荐链路零影响]
local sub = rawMsg:match("^%S+%s*(.*)$") or ""
local subLow = sub:lower()
local hc = UI.hudCast
if subLow == "" or subLow == "stop" then
if hc and hc.preview then hc.preview(nil) end
print("花咕朵[施法条] 调试预览已停止(填充清零并隐藏)")
else
local nm, sec = sub:match("^(.-)%s+([%d%.]+)%s*$")
sec = tonumber(sec)
if not nm or nm == "" or not sec or sec <= 0 then
print("花咕朵[施法条] 用法: /hgd debugcast <技能名> <秒>  例: /hgd debugcast 愈合 2.5")
print("            /hgd debugcast stop 立即清零; 预览只用本机施法条帧, 不触发施法/不改推荐")
elseif not (hc and hc.preview) then
print("花咕朵[施法条] 预览不可用(UI.hudCast.preview 未导出)")
else
hc.preview(nm, sec)
print(string.format("花咕朵[施法条] 调试预览: %s %.1f 秒(0→100%%), 到时自动归零", nm, sec))
print("   看不到时先看 /hgd cast: 非战斗渐隐(alpha=0)/hideHud/施法条开关都会让整条不可见")
end
end
elseif msg == "cast" then
--[2026-12-30 施法条诊断(QA 复验项1): 一次打印"该不该显示/为什么没显示"的全部输入 ——
--面板显隐与 alpha、调度层开关(castOn)、hideHud/showIcon、CastInfo/ChannelInfo 原样元组、
--填充宽度与显隐。真机如果看不到填充, 用这条命令即可区分"逻辑没画"还是"整条 HUD 本就不可见"]
local p = UI.panel or _G.HuaGuDuoPanel
local ci, cn, cs, ce = Compat.CastInfo("player")
local chi, chn, chs, che = Compat.ChannelInfo("player")
print(string.format("花咕朵[施法条] 面板显示=%s alpha=%.2f 施法条开关=%s",
p and (p:IsShown() and "是" or "否") or "无", p and p:GetAlpha() or -1, castOn and "开" or "关"))
print(string.format("   设置: enabled=%s showIcon=%s hideHud=%s hudFade=%s 密度=%s",
tostring(db.enabled ~= false), tostring(db.showIcon ~= false), tostring(db.hideHud == true),
tostring(db.hudFade ~= false), tostring(db.hudDensity)))
print(string.format("   读条: name=%s id=%s start=%s end=%s", tostring(ci), tostring(cn), tostring(cs), tostring(ce)))
print(string.format("   引导: name=%s id=%s start=%s end=%s", tostring(chi), tostring(chn), tostring(chs), tostring(che)))
if UI.hudCast and UI.hudCast.previewInfo then
local pvn, pvd, pvr = UI.hudCast.previewInfo()
if pvn then
print(string.format("   调试预览: %s 剩余=%.1f/%.1fs (/hgd debugcast stop 结束)", pvn, pvr, pvd))
end
end
if castTrack and castFill then
print(string.format("   轨道: 显示=%s 宽=%.1f | 填充: 显示=%s 有效宽=%.1f | 文本: 显示=%s",
castTrack:IsShown() and "是" or "否", castTrack:GetWidth() or 0,
castFill:IsShown() and "是" or "否",
(castFill:IsShown() and (castFill:GetWidth() or 0)) or 0,
castText and (castText:IsShown() and "是" or "否") or "无"))
end
if p and (p:GetAlpha() or 1) <= 0.01 then
print("   >> 整条 HUD 当前 alpha=0(非战斗渐隐): 施法条逻辑上在绘制, 但整条不可见; 鼠标移入 HUD 或关闭 hudFade 即可看到")
end
print("   提示: 非战斗渐隐(hudFade)开启且鼠标不在 HUD 上时整条 alpha=0, 施法条同样不可见(设计行为);")
print("         hideHud/关闭技能带时整条 HUD 不显示, 施法条一并隐藏; 战斗中或鼠标悬停时应可见")
--[M7 载具战: /hgd vehicle 打印检测/档位/休眠/载具循环状态; 带参数可在载具内切档.
-- 切档只写存档并重算休眠(不自动施法、不自动选目标)]
elseif msg == "vehicle" or msg == "zaiju" or msg:sub(1, 8) == "vehicle " then
local V = HuaGuDuo.Vehicle
if not (V and V.state) then
print("花咕朵[载具] 载具模块未加载")
else
local arg = (rawMsg:match("^%S+%s+(.-)%s*$") or ""):lower()
if arg == "autooff" or arg == "off" or arg == "pause" then V.setMode("autoOff")
elseif arg == "keep" or arg == "on" then V.setMode("keep")
elseif arg == "custom" then V.setMode("custom")
end
local s = V.state()
print(string.format("花咕朵[载具] 在载具=%s 命中=%s 档位=%s 休眠=%s 载具循环=%s",
tostring(s.inVehicle), tostring(s.via or "-"), tostring(s.mode), tostring(s.paused),
tostring(s.aplConfigured and "已配置" or "未配置")))
print(string.format("花咕朵[载具] 本端载具API=%s 提示=%s 进入/退出=%d/%d 状态变化=%d",
tostring(s.supported), tostring(s.text or "-"), s.enters, s.exits, s.changes))
print("花咕朵[载具] 切档: /hgd vehicle autoOff|keep|custom（只提示，不代打）")
end
elseif msg == "dispel" then
--[2026-12-30 M6 一键驱散: 只读诊断(开关/专精/本端法术表/动作行/当前选择/是否被推迟)]
local d = HuaGuDuo.Dispel
if not d then
print("花咕朵[驱散] 模块未加载(检查 TOC 是否登记 Core\\Dispel.lua)")
else
for _, line in ipairs(d.Status()) do print(line) end
end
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
--@compat-allow 诊断只读探测: env/buffs/cast/data 等调查命令逐接口对拍原始返回值, 不参与业务分支
o[#o+1] = "=== 1. 客户端基本信息 ==="
o[#o+1] = string.format("游戏版本=%s", Compat.FlavorLabel())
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
--[2026-10-15 外部APL导入: L0泰坦服魔改ID核实(1298xxx系列)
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
local name, _, count, _, duration, exp = UnitBuff("player", i)
if not name then break end
local remain = exp and exp > 1 and math.floor((exp - GetTime())*10)/10 or 0
o[#o+1] = string.format("  [%d] %s x%d dur=%s exp=%s remain=%.1f",
i, name, count or 1, tostring(duration), tostring(exp), remain or 0)
end

o[#o+1] = "=== 7. 目标所有DEBUFF列表 ==="
if UnitExists("target") then
for i = 1, 40 do
local name, _, count, _, duration, exp = UnitDebuff("target", i)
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
elseif msg == "profile" or msg:match("^profile%s") then

--[2027-01-02 Adaptive HUD P3: HUD 版本化配置档(纯文本 k=v, 不执行任何 Lua).
-- 子命令: 空=状态 / export=导出 / import <串>=预览(不落盘) / apply=应用暂存 / cancel=取消暂存]
local HP = HuaGuDuo.HudProfile
if not (HP and type(HP.preview) == "function") then
print("花咕朵[配置档] 模块未加载(Core/HudProfile.lua)")
else
local sub = rawMsg:match("^%S+%s+(.*)$") or ""
if sub == "" then
local r = HP.report()
print(string.format("花咕朵[配置档] 版本=%s 暂存=%s 最近应用=%s", tostring(HP.VERSION),
r.pending and "有(apply 应用 / cancel 取消)" or "无",
r.last and (r.last.applied and (tostring(r.last.applied) .. " 个字段") or tostring(r.last.reason)) or "从未"))
elseif sub == "export" then
print("花咕朵[配置档] " .. HP.serialize(HP.capture(db)))
elseif sub:match("^import%s") then
local pv = HP.stage(sub:match("^import%s+(.+)$") or "", db)
if not pv.ok then
print("花咕朵[配置档] 已拒绝: " .. tostring(pv.reason) .. "（未改动任何设置）")
else
local parts = {}
for i = 1, #pv.changes do
parts[#parts + 1] = tostring(pv.changes[i].key) .. "=" .. tostring(pv.changes[i].to)
end
print(string.format("花咕朵[配置档] 预览 %d 项变更（尚未写入）: %s", #pv.changes, table.concat(parts, " ")))
print("花咕朵[配置档] 确认无误后执行 /hgd profile apply; 放弃执行 /hgd profile cancel")
end
elseif sub == "apply" then
local okA, repA = HP.commit(db)
if okA then
applyBrandScale(db.scale or 1)
applyHudVisibility()
if db.x or db.y then
panel:ClearAllPoints()
panel:SetPoint("CENTER", UIParent, "CENTER", db.x or 0, db.y or 0)
end
if HuaGuDuo.HudManager then HuaGuDuo.HudManager.refresh(true) end
if UI.layoutHud then UI.layoutHud() end
print(string.format("花咕朵[配置档] 已应用 %d 个字段", tonumber(repA and repA.applied) or 0))
else
print("花咕朵[配置档] 未应用: " .. tostring(repA and repA.reason or "无暂存"))
end
elseif sub == "cancel" then
HP.cancel()
print("花咕朵[配置档] 已取消暂存（未改动任何设置）")
else
print("花咕朵[配置档] 用法: /hgd profile | export | import <串> | apply | cancel")
end
end
elseif msg == "export" then

--[2026-12-30 P0-02: 串首带版本字段(导入侧据此拒绝"未来版本"的串), 并补齐 hudCorner/x/y,
-- 换角色后贴角与信息带位置也能还原; dispelEnabled 仍导出(便于核对), 但导入侧按 P0-04 安全隔离拒绝]
--[2026-12-30 总览修复: 导出键集改为遍历 SETTINGS.keys(group=="setting" 且 export~=false),
-- 与"恢复默认/导入白名单"同源; 键集合不再由本处手抄]
print("花咕朵[导出] 复制以下设置串, 换角色后执行: /hgd import <串>")
print("花咕朵[导出] " .. UI.settingsExportString())
elseif msg == "import" or msg:match("^import%s") then

local arg = rawMsg:match("^%S+%s+(.+)$")
if not arg or arg == "" then print("花咕朵[导入] 用法: /hgd import <导出的设置串>"); return end
--[2026-10-20 L1修复: 导入串key原样写入db, 任意key注入(如meta=x)会让migrateConfig把meta当表索引而崩溃.
-- 仅接受与导出一致的标量白名单key]
--[2026-12-30 P0-02 重写: 白名单只算第一道门, 还要按字段类型/边界逐条校验:
--   · 版本字段 ver 高于本插件支持的版本 → 整串拒绝(不猜着读);
--   · scale/hudSideScale/x/y 有明确区间, 且缩放折算出的面板像素不得超界(scale=50 → 5700×2500 px);
--   · 角标必须落在四个合法角名; 枚举字段只认合法值; 布尔字段只认 true/false;
--   · 一键驱散(dispelEnabled)移出导入白名单(安全隔离), 只能由用户在设置页手动开启;
--   · 被拒字段汇总成一行提示, 不静默吞掉]
local incoming = {}
for k, v in string.gmatch(arg, "([%w_]+)=([^%s]+)") do
incoming[#incoming+1] = { key = k, raw = v }
end
local declaredVer
for i = 1, #incoming do
if incoming[i].key == "ver" then declaredVer = tonumber(incoming[i].raw) end
end
if declaredVer and (declaredVer ~= declaredVer or declaredVer < 1 or declaredVer > SETTINGS.version) then
print(string.format("花咕朵[导入] 版本不符: 串 ver=%s, 本插件支持 1~%d; 已拒绝整串",
tostring(declaredVer), SETTINGS.version))
return
end
local accepted, rejected = {}, {}
local function reject(label, why) rejected[#rejected+1] = label .. "(" .. why .. ")" end
for i = 1, #incoming do
local k, raw = incoming[i].key, incoming[i].raw
local kind = SETTINGS.fields[k]
if k == "ver" then
-- 版本字段只用于校验, 不落存档
elseif SETTINGS.imp[k] == false then
--[P0-04 安全隔离: 一键驱散只能由用户在设置页手动开启(注册表 imp=false 唯一来源)]
reject(k .. "=" .. raw, "安全隔离, 请在设置页手动开启")
elseif not kind then
reject(k, "不在白名单")
elseif kind == "legacy" or kind == "map" then
--[2026-12-30 总览修复: 已删功能残键(legacy)与非标量表(map)不接受导入串写入]
reject(k, "已废弃/非标量键, 不接受导入")
elseif kind == "bool" then
if raw == "true" then accepted[k] = true
elseif raw == "false" then accepted[k] = false
else reject(k .. "=" .. raw, "只接受 true/false") end
elseif kind == "num" then
local n = tonumber(raw)
local b = SETTINGS.bounds[k]
if not n or n ~= n then reject(k .. "=" .. raw, "不是数字")
elseif b and (n < b[1] or n > b[2]) then
reject(k .. "=" .. raw, string.format("超出 %.2f~%.2f", b[1], b[2]))
else accepted[k] = n end
elseif kind == "enum" then
local set = SETTINGS.enum[k]
if set and set[raw] then accepted[k] = raw else reject(k .. "=" .. raw, "非法取值") end
elseif kind == "corner" then
if HUD_CORNERS[raw] then accepted[k] = raw else reject(k .. "=" .. raw, "非法角名") end
else
if raw == "" then reject(k, "空值") else accepted[k] = raw end
end
end
--[尺寸兜底: 用"即将生效的 scale × hudSideScale"折算面板像素, 超界就拒绝这个 scale]
local effScale = tonumber(accepted.scale) or tonumber(db.scale) or 1
local effSide = tonumber(accepted.hudSideScale) or hudSideScale()
local pw, ph = hudPanelSize(effScale, effSide)
if pw > SETTINGS.panelMaxW or ph > SETTINGS.panelMaxH then
accepted.scale = nil
reject(string.format("scale=%s", tostring(effScale)),
string.format("面板 %.0f×%.0f px 超出 %d×%d", pw, ph, SETTINGS.panelMaxW, SETTINGS.panelMaxH))
end
local applied = 0
for k, v in pairs(accepted) do db[k] = v applied = applied + 1 end
if #rejected > 0 then
print("花咕朵[导入] 已拒绝 " .. #rejected .. " 项: " .. table.concat(rejected, "; "))
end
if applied == 0 then
print("花咕朵[导入] 没有可应用的合法字段, 设置未改动")
return
end
applyBrandScale(db.scale or 1)
applyHudVisibility()
if accepted.x or accepted.y then
panel:ClearAllPoints()
panel:SetPoint("CENTER", UIParent, "CENTER", db.x or 0, db.y or 0)
end
if accepted.hudCorner then applyBadgeCorner() end
if Executor and Executor.setKeybind then Executor.setKeybind(db.keybind or "F8") end
if Executor and Executor.setKeybind2 then Executor.setKeybind2(db.keybind2) end
if Executor and Executor.setKeybindCycle then Executor.setKeybindCycle(db.keybindCycle) end
if Executor and Executor.setEnabled then Executor.setEnabled(db.enabled ~= false) end
--[2026-10-21 D05: 导入后同步控件勾选态, 需确保面板已构建(原加载期已建好, 惰性化后此处补建)]
ensureConfig()
bindBtn.text:SetText("按键绑定1: " .. tostring(db.keybind or "F8"))
bindBtn2.text:SetText("按键绑定2: " .. tostring(db.keybind2 or "未设置"))
bindBtn3.text:SetText("切换APL: " .. tostring(db.keybindCycle or "未设置"))
scaleSlider:SetValue(db.scale or 1)
showCb:SetChecked(db.showCD ~= false)
dimCb:SetChecked(db.dimCooldown ~= false); showIconCb:SetChecked(db.showIcon ~= false); lockCb:SetChecked(db.lockPos == true)
enableCb:SetChecked(db.enabled ~= false)
aoeCb:SetChecked(db.disableAOE == true)
--[2026-12-30 M6 一键驱散: 导入后开关勾选态与注入状态一起刷新(脱战即时生效).
-- P0-04 起导入串不再能打开驱散, 这里读到的仍是用户手动设置的值]
if UI._dispelCb then UI._dispelCb:SetChecked(db.dispelEnabled == true) end
if HuaGuDuo.Dispel and HuaGuDuo.Dispel.Sync then HuaGuDuo.Dispel.Sync() end
HuaGuDuo.migrateConfig(db)
print("花咕朵[导入] 设置已应用(" .. applied .. " 项)")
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
--@compat-end
elseif msg == "db" then
print("花咕朵: [内存db] 键位=" .. tostring(db.keybind) .. " 缩放=" .. tostring(db.scale))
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
--[版本隔离 A03: 未识别客户端必须显眼, 不能只靠读加载期那条日志(可能被其它输出顶掉);
-- 红色高亮 + 明确给出补映射位置, 避免"能跑但循环不像本端"被当成 APL 数据问题排查]
local _unk = HuaGuDuo.APLLoader and HuaGuDuo.APLLoader.UnknownFlavor and HuaGuDuo.APLLoader.UnknownFlavor()
if _unk then
print("|cffff5555花咕朵[警告] 未识别客户端: Flavor=" .. tostring(_unk)
.. ", 循环按泰坦池兜底; 本端 TOC 与 APL 池可能不匹配. 请在 Core/Compat.lua 补 PROJECT_FLAVOR 映射|r")
end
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
local g = rid > 0 and Compat.SpellName(rid) or nil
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
elseif msg == "recwatch" then
--[2026-11-18 真机定位"推荐在快要按键时突然切换": 打印每次可见图标变化与当时的GCD/读条/资源]
local ex = HuaGuDuo.Executor or {}
ex._recWatch = not ex._recWatch
print("花咕朵: 推荐切换日志 = " .. (ex._recWatch and "开启(复现几秒后把最近十几行发我; 再输一次关闭)" or "关闭"))
elseif msg == "clicklog" then
--[2026-11-16 真机排查"快速连按重复放上个技能": 逐次点击打印 可见图标/实际投递行/推荐位,
-- 用于区分"看到旧技能"(推荐/显示滞后) 与 "看到新技能却投递旧的"(载荷陈旧)]
local ex = HuaGuDuo.Executor or {}
ex._clickLog = not ex._clickLog
print("花咕朵: 点击链路日志 = " .. (ex._clickLog and "开启(按几下复现, 把最近几行发我; 再输一次关闭)" or "关闭"))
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
local name = Compat.SpellName(item[1])
if name then
print("花咕朵[✓] " .. item[1] .. " " .. item[2] .. " = " .. tostring(name))
else
print("花咕朵[✗] " .. item[1] .. " " .. item[2] .. " = 无(需改ID)")
end
end
print("花咕朵[B组占位宏ID]预期✗(走宏执行)---")
for _, item in ipairs(B) do
local name = Compat.SpellName(item[1])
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
resName = Compat.SpellName(result) or ("id="..result)
elseif result and result < 0 then
resName = "物品/宏("..result..")"
else
resName = "平砍"
end

if mode == "once" or mode == "" then
print(string.format("花咕朵[test] GCD剩=%.3f win=%.3f APL返回=%d(%s) 显示=%s",
gcdRemain, win, result or -1, resName,
(Executor and Executor.chanID and Compat.SpellName(Executor.chanID)) or "nil"))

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
local nm = (res and res > 0) and (Compat.SpellName(res) or "?") or (res or "nil")
print(string.format("[%.1f] GCD=%.2f → %d(%s) 显示=%s",
GetTime()-t0, gcdR, res or -1, nm,
(Executor and Executor.chanID and Compat.SpellName(Executor.chanID)) or "nil"))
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
--[2027-01-02 实机反馈(feat/feedback-snapshot): /hgd fb 与 /hgd feedback 同源, 分支放在兜底 else 之前]
elseif msg == "fb" or msg:match("^fb%s") or msg == "feedback" or msg:match("^feedback%s") then
UI.feedbackCommand(rawMsg)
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
--[2026-12-29 HUD最小化: 尺寸/信息带/上下功能带/点击按钮统一由 applyBrandScale→layoutHud 重排]
--[2026-12-29 M6 UI取舍: 原此处按 db.alpha 重设资源条轨道透明度, 设置项删除后轨道固定为默认档]
applyBrandScale(sc)
--[2026-10-19 质检修复U4: 恢复面板拖拽保存的位置, 原仅加载期SetPoint导致登录后重置]
panel:ClearAllPoints()
panel:SetPoint("CENTER", UIParent, "CENTER", db.x or 0, db.y or 0)
--[2026-12-29 HUD最小化: 角标按存档角落重新吸附(根角标锚点, 不依赖主面板位置)]
if UI.applyBadgeCorner then UI.applyBadgeCorner() end
if UI.updateModeBadge then UI.updateModeBadge() end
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
if bindBtn and bindBtn.text then bindBtn.text:SetText("按键绑定1: " .. (db.keybind or "F8")) end
if bindBtn2 and bindBtn2.text then bindBtn2.text:SetText("按键绑定2: " .. (db.keybind2 or "未设置")) end
if bindBtn3 and bindBtn3.text then bindBtn3.text:SetText("切换APL: " .. (db.keybindCycle or "未设置")) end
if showCb then showCb:SetChecked(db.showCD ~= false) end
if dimCb then dimCb:SetChecked(db.dimCooldown ~= false) end
if autoRacialCb then autoRacialCb:SetChecked(db.autoRacial ~= false) end
if autoTrinketCb then autoTrinketCb:SetChecked(db.autoTrinket ~= false) end
if autoPotionCb then autoPotionCb:SetChecked(db.autoPotion ~= false) end
if showIconCb then showIconCb:SetChecked(db.showIcon == true) end
if fadeCb then fadeCb:SetChecked(db.hudFade ~= false) end
if hideHudCb then hideHudCb:SetChecked(db.hideHud == true) end
if UI.hudDensityRefresh then UI.hudDensityRefresh() end
if HuaGuDuo.HudManager then HuaGuDuo.HudManager.refresh(true) end
if sideSlider then sideSlider:SetValue(hudSideScale()) end
if UI._dispelCb then UI._dispelCb:SetChecked(db.dispelEnabled == true) end
if lockCb then lockCb:SetChecked(db.lockPos == true) end

--[2026-10-19 质检修复U2: syncUI补enableCb/aoeCb的SetChecked, 与导入后应用分支(2406-2407)一致]
if enableCb then enableCb:SetChecked(db.enabled ~= false) end
--[2026-11-29 回填提示音勾选框(基本页), db.sounds.enabled由applyDefaults补全为布尔]
if UI._sndCb then UI._sndCb:SetChecked((db.sounds and db.sounds.enabled) and true or false) end
--[2026-11-29 回填BOSS机制停手勾选框(基本页), 默认开启(bossMechanism!=false)]
if UI._mechCb then UI._mechCb:SetChecked(not (db.config and db.config.bossMechanism == false)) end
if aoeCb then aoeCb:SetChecked(db.disableAOE == true) end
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

	--[2026-12-29 角标菜单"设置": 打开面板并直接落到显示页(HUD 信息带/渐隐都在这一页)]
function UI.openSettings()
UI.openConfig()
showPageClassic(2)
end

function UI.openConfig()
--[2026-10-21 D05: 首次打开时惰性构建配置面板(含面板右键打开与APL_Importer跳转打开两条入口)]
ensureConfig()
--[2026-11-04 每次打开强制屏幕正中: 忽略存档偏移, 不论拖动过多少次都居中显示]
cfg:ClearAllPoints()
cfg:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
cfg:Show()
showPageClassic(activePage)
end


--[2026-12-30 总览修复: 设置键注册表的只读审计口(离线冒烟/实体核对用).
-- 返回四组清单 + 控件覆盖 + 依赖实况, 供断言"reset 与 export 键集一致 / 旧键无遗漏 /
-- 控件数正确 / 依赖条件存在"; 不写存档、不改控件]
function UI.settingsAudit()
local out = {
	total = #SETTINGS.keys,
	setting = 0, internal = 0, spec = 0, legacy = 0,
	exportKeys = {}, resetKeys = {}, importKeys = {}, migrateKeys = {},
	withCtl = {}, missingCtl = {}, controls = 0, deps = {},
}
local function on(k)
	if k == nil then return false end
	local v = db[k]
	return v ~= false
end
for _, e in ipairs(SETTINGS.keys) do
	if e.group == "setting" then out.setting = out.setting + 1
	elseif e.group == "internal" then out.internal = out.internal + 1
	elseif e.group == "spec" then out.spec = out.spec + 1
	elseif e.group == "legacy" then out.legacy = out.legacy + 1 end
	if e.export then out.exportKeys[#out.exportKeys + 1] = e.key end
	if e.reset then out.resetKeys[#out.resetKeys + 1] = e.key end
	if e.group == "setting" and e.imp ~= false then out.importKeys[#out.importKeys + 1] = e.key end
	if e.migrate then out.migrateKeys[#out.migrateKeys + 1] = e.key end
	if e.ctl then
		if UI.ctl and UI.ctl[e.ctl] then
			out.withCtl[#out.withCtl + 1] = e.key
			out.controls = out.controls + 1
		else
			out.missingCtl[#out.missingCtl + 1] = e.key .. "→" .. tostring(e.ctl)
		end
	end
	if e.dep then
		out.deps[#out.deps + 1] = { key = e.key, dep = e.dep, active = on(e.dep) }
	end
end
return out
end
--[设置键注册表本体: 只读引用(冒烟/文档核对用; 运行期不通过它写存档)]
UI.SETTINGS = SETTINGS

UI.db = db
--[2026-11-29 applyRuntimeConfig 已移除: 原为档案/短码载入后推送运行层的统一入口, 档案/短码功能下架后无调用者]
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
