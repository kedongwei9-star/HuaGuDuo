--[[
  花咕朵 APL 加载器 (APL_Loader)
  ============================================================
  多版本自适应 (MoP 5.5.4 / TBC 2.5.6 / 经典60 1.15.9 共用本文件; WLK时光服3.8.0 走原逻辑)
  自动识别玩家职业 + 当前专精, 从 HuaGuDuo.APLs 注册表加载对应 APL; 专精变化(脱战)自动切换。
  内部用 WOW_PROJECT_ID 运行时分支; 项目常量在下方自定义, 不依赖客户端常量是否定义。
  版本分支点: VERSION_CONFIG[projectId] (SPEC_MAP/SPEC_SPELLS/SPEC_IDX_ORDER/DEFAULT_SPEC/BurstDefs);
             GetSpecNameByGroup 识别顺序 (WLK 天赋树优先 vs 60/TBC/MoP C_SpecializationInfo 优先);
             PreloadSpecGroups (GetNumSpecGroups -> C_SpecializationInfo.GetNumSpecGroups)。
  专精识别统一路径(60/TBC/MoP, 逐级降级 pcall):
    1) C_SpecializationInfo.GetSpecialization(false,false,group) -> SPEC_IDX_ORDER
    2) C_SpecializationInfo.GetSpecializationInfo(specIdx) 名称匹配 SPEC_MAP (MoP 不带 groupIndex)
    3) IsSpellKnown(SPEC_SPELLS) 关键技能 (MAGE/DRUID/PALADIN 特殊优先路径, 按版本ID)
    4) GetTalentTabInfo 天赋树点数 (pcall, 旧API仅 CVar 开启时存在, 最后兜底)
  证据: Blizzard_DeprecatedSpecialization\Deprecated_Specialization_{Vanilla,TBC,Mists}.lua
       (旧天赋API均为调 C_SpecializationInfo.* 的回退); SpecializationInfoDocumentation.lua
  ============================================================
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APLLoader then return HuaGuDuo.APLLoader end

local APLLoader = {}

-- ===== 多版本项目常量 (自定, 不依赖客户端 WOW_PROJECT_* 是否定义) =====
local PROJECT_ERA    = 2    -- 经典60 (1.15.9)  WOW_PROJECT_CLASSIC=2 (ProjectConstants.lua 实证)
local PROJECT_TBC   = 5    -- TBC (2.5.6)
local PROJECT_WRATH = 11   -- WLK时光服 (3.8.0, 非标准值)
local PROJECT_MOP   = 115  -- 熊猫人 (5.5.4)
local PROJECT_ID = (type(WOW_PROJECT_ID) == "number") and WOW_PROJECT_ID or 0
local function IsWrath() return PROJECT_ID == PROJECT_WRATH end

-- 法师专属优先顺序: 深度冻结/燃尽为专精天赋独有, 奥术冲击为法师通用技能, 奥术必须最后兜底
local MAGE_SPEC_ORDER = { "冰霜", "火焰", "奥术" }

-- ===== 各版本职业/专精表 =====
-- 60/TBC: 无 DK/武僧; 德鲁伊野性树名 "野性战斗"
local SPEC_MAP_ERA_TBC = {
    PALADIN = { ["惩戒"] = "RETRIBUTION", ["防护"] = "PROTECTION", ["神圣"] = "HOLY" },
    WARRIOR = { ["武器"] = "ARMS", ["狂暴"] = "FURY", ["防护"] = "PROTECTION" },
    HUNTER  = { ["野兽控制"] = "BEASTMASTERY", ["射击"] = "MARKSMANSHIP", ["生存"] = "SURVIVAL" },
    SHAMAN  = { ["元素"] = "ELEMENTAL", ["增强"] = "ENHANCEMENT", ["恢复"] = "RESTORATION" },
    PRIEST  = { ["戒律"] = "DISCIPLINE", ["神圣"] = "HOLY", ["暗影"] = "SHADOW" },
    ROGUE   = { ["刺杀"] = "ASSASSINATION", ["战斗"] = "COMBAT", ["敏锐"] = "SUBTLETY" },
    DRUID   = { ["平衡"] = "BALANCE", ["野性战斗"] = "FERAL", ["恢复"] = "RESTORATION" },
    WARLOCK = { ["痛苦"] = "AFFLICTION", ["恶魔学识"] = "DEMONOLOGY", ["毁灭"] = "DESTRUCTION" },
    MAGE    = { ["奥术"] = "ARCANE", ["火焰"] = "FIRE", ["冰霜"] = "FROST" },
}
-- MoP: 有 DK+武僧; 德鲁伊野性改名 "野性" 并新增 "守护"
local SPEC_MAP_MOP = {
    PALADIN = { ["惩戒"] = "RETRIBUTION", ["防护"] = "PROTECTION", ["神圣"] = "HOLY" },
    WARRIOR = { ["武器"] = "ARMS", ["狂暴"] = "FURY", ["防护"] = "PROTECTION" },
    HUNTER  = { ["野兽控制"] = "BEASTMASTERY", ["射击"] = "MARKSMANSHIP", ["生存"] = "SURVIVAL" },
    DEATHKNIGHT = { ["鲜血"] = "BLOOD", ["冰霜"] = "FROST", ["邪恶"] = "UNHOLY" },
    SHAMAN  = { ["元素"] = "ELEMENTAL", ["增强"] = "ENHANCEMENT", ["恢复"] = "RESTORATION" },
    PRIEST  = { ["戒律"] = "DISCIPLINE", ["神圣"] = "HOLY", ["暗影"] = "SHADOW" },
    ROGUE   = { ["刺杀"] = "ASSASSINATION", ["战斗"] = "COMBAT", ["敏锐"] = "SUBTLETY" },
    DRUID   = { ["平衡"] = "BALANCE", ["野性"] = "FERAL", ["守护"] = "GUARDIAN", ["恢复"] = "RESTORATION" },
    WARLOCK = { ["痛苦"] = "AFFLICTION", ["恶魔学识"] = "DEMONOLOGY", ["毁灭"] = "DESTRUCTION" },
    MAGE    = { ["奥术"] = "ARCANE", ["火焰"] = "FIRE", ["冰霜"] = "FROST" },
    MONK    = { ["酒仙"] = "BREWMASTER", ["织雾"] = "MISTWEAVER", ["踏风"] = "WINDWALKER" },
}
-- WLK: 原表 (DK有, 武僧无; 德鲁伊 "野性战斗")
local SPEC_MAP_WRATH = {
    PALADIN = { ["惩戒"] = "RETRIBUTION", ["防护"] = "PROTECTION", ["神圣"] = "HOLY" },
    WARRIOR = { ["武器"] = "ARMS", ["狂暴"] = "FURY", ["防护"] = "PROTECTION" },
    HUNTER  = { ["野兽控制"] = "BEASTMASTERY", ["射击"] = "MARKSMANSHIP", ["生存"] = "SURVIVAL" },
    DEATHKNIGHT = { ["鲜血"] = "BLOOD", ["冰霜"] = "FROST", ["邪恶"] = "UNHOLY" },
    SHAMAN  = { ["元素"] = "ELEMENTAL", ["增强"] = "ENHANCEMENT", ["恢复"] = "RESTORATION" },
    PRIEST  = { ["戒律"] = "DISCIPLINE", ["神圣"] = "HOLY", ["暗影"] = "SHADOW" },
    ROGUE   = { ["刺杀"] = "ASSASSINATION", ["战斗"] = "COMBAT", ["敏锐"] = "SUBTLETY" },
    DRUID   = { ["平衡"] = "BALANCE", ["野性战斗"] = "FERAL", ["恢复"] = "RESTORATION" },
    WARLOCK = { ["痛苦"] = "AFFLICTION", ["恶魔学识"] = "DEMONOLOGY", ["毁灭"] = "DESTRUCTION" },
    MAGE    = { ["奥术"] = "ARCANE", ["火焰"] = "FIRE", ["冰霜"] = "FROST" },
}

-- 各职业专精标准顺序 (specIdx 1/2/3... -> 中文名), 用于按 C_SpecializationInfo.GetSpecialization 返回值映射
local SPEC_IDX_ORDER_ERA_TBC = {
    PALADIN = { "神圣", "防护", "惩戒" },
    WARRIOR = { "武器", "狂暴", "防护" },
    HUNTER  = { "野兽控制", "射击", "生存" },
    SHAMAN  = { "元素", "增强", "恢复" },
    PRIEST  = { "戒律", "神圣", "暗影" },
    ROGUE   = { "刺杀", "战斗", "敏锐" },
    DRUID   = { "平衡", "野性战斗", "恢复" },
    WARLOCK = { "痛苦", "恶魔学识", "毁灭" },
    MAGE    = { "奥术", "火焰", "冰霜" },
}
local SPEC_IDX_ORDER_MOP = {
    PALADIN = { "神圣", "防护", "惩戒" },
    WARRIOR = { "武器", "狂暴", "防护" },
    HUNTER  = { "野兽控制", "射击", "生存" },
    DEATHKNIGHT = { "鲜血", "冰霜", "邪恶" },
    SHAMAN  = { "元素", "增强", "恢复" },
    PRIEST  = { "戒律", "神圣", "暗影" },
    ROGUE   = { "刺杀", "战斗", "敏锐" },
    DRUID   = { "平衡", "野性", "守护", "恢复" },   -- MoP: 4专精, 平衡1/野性2/守护3/恢复4 (研究核实顺序)
    WARLOCK = { "痛苦", "恶魔学识", "毁灭" },
    MAGE    = { "奥术", "火焰", "冰霜" },
    MONK    = { "酒仙", "织雾", "踏风" },
}
local SPEC_IDX_ORDER_WRATH = {
    PALADIN = { "神圣", "防护", "惩戒" },
    WARRIOR = { "武器", "狂暴", "防护" },
    HUNTER  = { "野兽控制", "射击", "生存" },
    DEATHKNIGHT = { "鲜血", "冰霜", "邪恶" },
    SHAMAN  = { "元素", "增强", "恢复" },
    PRIEST  = { "戒律", "神圣", "暗影" },
    ROGUE   = { "刺杀", "战斗", "敏锐" },
    DRUID   = { "平衡", "野性战斗", "恢复" },
    WARLOCK = { "痛苦", "恶魔学识", "毁灭" },
    MAGE    = { "奥术", "火焰", "冰霜" },
}

-- 关键专精标志技能 (IsSpellKnown 回退识别路径3): 每专精取该版本专精独有主动技能
-- [多版本] 60/TBC/MoP 下表暂沿用 WLK 基准ID(已核 WLK 真实ID); 旧版本法术 rank ID 不同时 IsSpellKnown 仅返false,
--   识别自动降级到路径1(C_SpecializationInfo, 三版本原生可靠), 不会误判。
--   待研究数据 staging\research\mop\*.md 与 staging\research\hekili\ 产出后逐版本替换为本版本真实标志技能ID。
-- 关键专精标志技能 (IsSpellKnown 回退识别路径3): 每专精取该版本专精独有主动技能
-- [多版本] 路径1(C_SpecializationInfo)在60/TBC/MoP 三版本原生可靠, 为识别主力; 本表仅路径3兜底。
--   TBC 法术(熔岩爆裂51505/奇美拉射击53209/烧尽29722/奥术冲击30451/召唤恶魔卫士30146 等)在经典60不存在,
--   60 上 IsSpellKnown 仅返false, 识别自动降级到路径1(CSI), 不会误判。
--   ID 来源: TBC 取 staging\research\hekili\tbc\fallback_wowsims 法术文件(以 SpellID 为准);
--   经典60 无 TBC 新增技能者沿用经典稳定ID(致死打击12294/嗜血23881/毁伤1329/风暴打击17364/腐蚀术172/火球术133/寒冰箭116)。
local SPEC_SPELLS_ERA_TBC = {
    PALADIN = { ["惩戒"] = { 35395 }, ["防护"] = { 23922 }, ["神圣"] = { 20473 } },  -- 十字军打击/盾牌猛击/神圣震击
    WARRIOR = { ["武器"] = { 12294 }, ["狂暴"] = { 23881 }, ["防护"] = { 23922 } },  -- 致死打击/嗜血/盾牌猛击 (经典稳定)
    HUNTER  = { ["野兽控制"] = { 19574 }, ["射击"] = { 53209 }, ["生存"] = { 60053 } }, -- 狂野怒火(era+tbc)/奇美拉射击(TBC)/爆炸射击(TBC); era后两者不存在→CSI兜底
    SHAMAN  = { ["元素"] = { 51505 }, ["增强"] = { 17364 }, ["恢复"] = { 61301 } },  -- 熔岩爆裂(TBC)/风暴打击/激流(TBC)
    PRIEST  = { ["戒律"] = { 10901 }, ["神圣"] = { 2061 }, ["暗影"] = { 34914 } },  -- 真言术:盾/恢复/吸血鬼之触(TBC); era暗影→暗影形态15473由CSI识别
    ROGUE   = { ["刺杀"] = { 1329 }, ["战斗"] = { 13877 }, ["敏锐"] = { 16511 } },    -- 毁伤/剑刃乱舞/出血 (TBC)
    DRUID   = { ["平衡"] = { 24977 }, ["野性战斗"] = { 33876 }, ["恢复"] = { 18562 } }, -- 虫群(TBC平衡)/裂伤·猫(TBC野性)/迅捷治愈
    WARLOCK = { ["痛苦"] = { 172 }, ["恶魔学识"] = { 30146 }, ["毁灭"] = { 29722 } },  -- 腐蚀术/召唤恶魔卫士(TBC)/烧尽(TBC)
    MAGE    = { ["奥术"] = { 30451 }, ["火焰"] = { 11366 }, ["冰霜"] = { 12472 } },  -- 奥术冲击(TBC)/炎爆术(火焰天赋)/冰冷血脉(TBC冰霜天赋)
}
local SPEC_SPELLS_MOP = {
    PALADIN = { ["惩戒"] = { 85256 }, ["防护"] = { 31935 }, ["神圣"] = { 20473 } },  -- 圣殿骑士的裁决(PALADIN.md:44)/复仇之盾/神圣震击
    WARRIOR = { ["武器"] = { 12294 }, ["狂暴"] = { 23881 }, ["防护"] = { 23922 } },  -- 致死打击/嗜血(WARRIOR.md:156,93)
    HUNTER  = { ["野兽控制"] = { 34026 }, ["射击"] = { 53209 }, ["生存"] = { 53301 } }, -- 杀戮命令/奇美拉射击/爆炸射击(HUNTER.md:151-153)
    DEATHKNIGHT = { ["鲜血"] = { 49998 }, ["冰霜"] = { 49184 }, ["邪恶"] = { 55090 } }, -- 凛风冲击(DEATHKNIGHT.md:78)/天灾打击(DEATHKNIGHT.md:144)
    SHAMAN  = { ["元素"] = { 51505 }, ["增强"] = { 17364 }, ["恢复"] = { 114074 } },  -- 熔岩爆裂/风暴打击(SHAMAN.md:118-119)
    PRIEST  = { ["戒律"] = { 139 }, ["神圣"] = { 2061 }, ["暗影"] = { 2944 } },      -- 噬灵疫病(PRIEST.md:86)
    ROGUE   = { ["刺杀"] = { 1329 }, ["战斗"] = { 84617 }, ["敏锐"] = { 51713 } },   -- 毁伤/揭露打击/暗影之舞(ROGUE.md:150-152)
    DRUID   = { ["平衡"] = { 78674 }, ["野性"] = { 5221 }, ["守护"] = { 135703 }, ["恢复"] = { 18562 } }, -- 星涌术(DRUID.md:92)/撕碎(DRUID.md:128)
    WARLOCK = { ["痛苦"] = { 48181 }, ["恶魔学识"] = { 103958 }, ["毁灭"] = { 116858 } }, -- 鬼影缠身/恶魔变身/混乱之箭(WARLOCK.md:82,155,213)
    MAGE    = { ["奥术"] = { 12042 }, ["火焰"] = { 11129 }, ["冰霜"] = { 44572 } },  -- 奥术强化/燃烧/深度冻结(MAGE.md:146-148)
    MONK    = { ["踏风"] = { 107428 } },  -- 旭日东升踢(MONK.md:81); 酒仙/织雾为坦/治疗, 无DPS APL
}
local SPEC_SPELLS_WRATH = {
    PALADIN = { ["惩戒"] = { 35395 }, ["防护"] = { 23922 }, ["神圣"] = { 20473 } },
    WARRIOR = { ["武器"] = { 47486 }, ["狂暴"] = { 23881 }, ["防护"] = { 47498 } },
    HUNTER  = { ["野兽控制"] = { 19574 }, ["射击"] = { 53209 }, ["生存"] = { 60053 } },
    DEATHKNIGHT = { ["鲜血"] = { 49998 }, ["冰霜"] = { 55268 }, ["邪恶"] = { 55271 } },
    SHAMAN  = { ["元素"] = { 60043 }, ["增强"] = { 17364 }, ["恢复"] = { 61301 } },
    PRIEST  = { ["戒律"] = { 53007 }, ["神圣"] = { 47788 }, ["暗影"] = { 48160 } },
    ROGUE   = { ["刺杀"] = { 48666 }, ["战斗"] = { 13877 }, ["敏锐"] = { 51713 } },
    DRUID   = { ["平衡"] = { 53201 }, ["野性战斗"] = { 50334 }, ["恢复"] = { 18562, 33891 } },
    WARLOCK = { ["痛苦"] = { 48193 }, ["恶魔学识"] = { 47241 }, ["毁灭"] = { 59172 } },
    MAGE    = { ["奥术"] = { 42897 }, ["火焰"] = { 11129 }, ["冰霜"] = { 44572 } },
}

-- 低等级/未定专精兜底的职业默认输出专精 (暂静默, 见 Select/Check 注释)
local DEFAULT_SPEC_ERA_TBC = {
    PALADIN = "RETRIBUTION", WARRIOR = "ARMS", HUNTER = "BEASTMASTERY",
    SHAMAN = "ELEMENTAL", PRIEST = "SHADOW", ROGUE = "ASSASSINATION",
    DRUID = "BALANCE", WARLOCK = "DEMONOLOGY", MAGE = "FROST",
}
local DEFAULT_SPEC_MOP = {
    PALADIN = "RETRIBUTION", WARRIOR = "ARMS", HUNTER = "BEASTMASTERY",
    DEATHKNIGHT = "FROST", SHAMAN = "ELEMENTAL", PRIEST = "SHADOW",
    ROGUE = "ASSASSINATION", DRUID = "BALANCE", WARLOCK = "DEMONOLOGY",
    MAGE = "FROST", MONK = "WINDWALKER",
}
local DEFAULT_SPEC_WRATH = {
    PALADIN = "RETRIBUTION", WARRIOR = "ARMS", HUNTER = "BEASTMASTERY",
    DEATHKNIGHT = "FROST", SHAMAN = "ELEMENTAL", PRIEST = "SHADOW",
    ROGUE = "ASSASSINATION", DRUID = "BALANCE", WARLOCK = "DEMONOLOGY",
    MAGE = "FROST",
}

-- 每专精爆发开关键清单 (UI 据此渲染逐技能勾选; 键 = 专精 key)
-- 值 = { {APL.config 键, 中文名}, ... }; 开关值经 UI.syncBurst 写入 APL.config 对应键
-- [多版本] 60/TBC/MoP 爆发技能与 WLK 不同; 爆发中文名已按 research\mop\*.md 各职业研究文件核实回填。
--   APL_SPEC 强制所有写手用 config.autoBurst 作为爆发总开关; 下表所有DPS专精统一 {"autoBurst", 中文名}。
--   未列出/无爆发技能的专精走"专精爆发"总开关兜底。
-- [多版本] APL_SPEC 强制所有写手用 config.autoBurst 作为爆发总开关; 下表所有DPS专精统一 {"autoBurst", 中文名},
--   中文名仅 UI 显示标签(=本版本该专精真实爆发技能), 不再出现异形键(autoKuangyenuhuo/autoBinglengxuemai/useFeralSpirit/Innervate 等)。
--   TBC/ERA 爆发技能与 MoP 不同: TBC 术士无黑暗灵魂(那是MoP), 用末日守卫/恶魔变身; 火法 TBC 无燃烧(Cata才加)。
local BurstDefs_ERA_TBC = {
    ["MAGE:ARCANE"]          = { {"autoBurst","奥术强化"} },
    ["MAGE:FIRE"]            = { {"autoBurst","燃烧(饰品/药水对齐)"} },
    ["MAGE:FROST"]           = { {"autoBurst","冰冷血脉"} },
    ["WARLOCK:AFFLICTION"]   = { {"autoBurst","召唤末日守卫"} },
    ["WARLOCK:DESTRUCTION"]   = { {"autoBurst","召唤末日守卫"} },
    ["WARLOCK:DEMONOLOGY"]   = { {"autoBurst","恶魔变身"} },
    ["WARRIOR:ARMS"]         = { {"autoBurst","鲁莽"} },
    ["WARRIOR:FURY"]         = { {"autoBurst","死亡之愿"} },
    ["PALADIN:RETRIBUTION"]  = { {"autoBurst","复仇之怒"} },
    ["HUNTER:BEASTMASTERY"]  = { {"autoBurst","狂野怒火"} },
    ["HUNTER:MARKSMANSHIP"]  = { {"autoBurst","急速射击"} },
    ["HUNTER:SURVIVAL"]      = { {"autoBurst","急速射击"} },
    ["ROGUE:ASSASSINATION"]  = { {"autoBurst","冷血"} },
    ["ROGUE:COMBAT"]         = { {"autoBurst","冲动"} },
    ["ROGUE:SUBTLETY"]       = { {"autoBurst","冷血/预备"} },
    ["DRUID:BALANCE"]        = { {"autoBurst","爆发(饰品/药水)"} },
    ["DRUID:FERAL"]          = { {"autoBurst","猛虎之怒"} },
    ["PRIEST:SHADOW"]        = { {"autoBurst","能量灌注"} },
    ["SHAMAN:ELEMENTAL"]     = { {"autoBurst","元素掌握"} },
    ["SHAMAN:ENHANCEMENT"]   = { {"autoBurst","野性狼魂"} },
    ["PALADIN:HOLY"]         = {},
    ["PRIEST:HOLY"]          = {},
    ["PRIEST:DISCIPLINE"]    = {},
    ["SHAMAN:RESTORATION"]   = {},
    ["DRUID:RESTORATION"]    = {},
}
local BurstDefs_MOP = {
    ["MAGE:ARCANE"]          = { {"autoBurst","奥术强化"} },          -- MAGE.md:137
    ["MAGE:FIRE"]            = { {"autoBurst","燃烧"} },              -- MAGE.md:57
    ["MAGE:FROST"]           = { {"autoBurst","冰冷血脉"} },          -- MAGE.md:96
    ["WARLOCK:AFFLICTION"]   = { {"autoBurst","黑暗灵魂:苦难"} },     -- WARLOCK.md:113860
    ["WARLOCK:DEMONOLOGY"]   = { {"autoBurst","黑暗灵魂:知识"} },     -- WARLOCK.md:113861
    ["WARLOCK:DESTRUCTION"]  = { {"autoBurst","黑暗灵魂:不稳"} },     -- WARLOCK.md:113858
    ["WARRIOR:ARMS"]         = { {"autoBurst","鲁莽"} },              -- WARRIOR.md:130
    ["WARRIOR:FURY"]         = { {"autoBurst","鲁莽"} },              -- WARRIOR.md:130 (MoP狂暴共享鲁莽; 死亡之愿Cata已删)
    ["PALADIN:RETRIBUTION"]  = { {"autoBurst","复仇之怒"} },          -- PALADIN.md:73
    ["HUNTER:BEASTMASTERY"]  = { {"autoBurst","狂野怒火"} },          -- HUNTER.md:124
    ["HUNTER:MARKSMANSHIP"]  = { {"autoBurst","急速射击"} },          -- HUNTER.md:125
    ["HUNTER:SURVIVAL"]      = { {"autoBurst","急速射击"} },          -- HUNTER.md:76
    ["DEATHKNIGHT:FROST"]    = { {"autoBurst","冰霜之柱"} },          -- DEATHKNIGHT.md:72
    ["DEATHKNIGHT:UNHOLY"]   = { {"autoBurst","召唤石像鬼"} },        -- DEATHKNIGHT.md:115
    ["ROGUE:ASSASSINATION"]  = { {"autoBurst","宿怨"} },              -- ROGUE.md:15 (ID79140待核)
    ["ROGUE:COMBAT"]         = { {"autoBurst","冲动"} },              -- ROGUE.md:79
    ["ROGUE:SUBTLETY"]       = { {"autoBurst","暗影之刃"} },           -- ROGUE.md:120 (ID121471待核)
    ["DRUID:BALANCE"]        = { {"autoBurst","超凡之盟"} },          -- DRUID.md:112071
    ["DRUID:FERAL"]          = { {"autoBurst","狂暴"} },              -- DRUID.md:106951
    ["PRIEST:SHADOW"]        = { {"autoBurst","能量灌注"} },          -- PRIEST.md:10060
    ["SHAMAN:ELEMENTAL"]     = { {"autoBurst","元素掌握"} },          -- SHAMAN.md:16166
    ["SHAMAN:ENHANCEMENT"]   = { {"autoBurst","野性狼魂"} },          -- SHAMAN.md:51533
    ["MONK:WINDWALKER"]      = { {"autoBurst","虎眼酒"} },            -- MONK.md:116740
    ["DEATHKNIGHT:BLOOD"]    = {},
    ["MONK:BREWMASTER"]      = {},
    ["MONK:MISTWEAVER"]      = {},
    ["PALADIN:HOLY"]         = {},
    ["PRIEST:HOLY"]          = {},
    ["PRIEST:DISCIPLINE"]    = {},
    ["SHAMAN:RESTORATION"]   = {},
    ["DRUID:RESTORATION"]    = {},
}
local BurstDefs_WRATH = {
    ["MAGE:FROST"]           = { {"autoJingxiang","镜像"}, {"autoBinglengxuemai","冰冷血脉"}, {"autoJisulengque","急速冷却"} },
    ["MAGE:FIRE"]            = { {"autoBurst","燃尽"} },
    ["MAGE:ARCANE"]          = { {"autoBurst","奥术强化"} },
    ["WARLOCK:AFFLICTION"]   = { {"autoBurst","爆发(饰品/药水)"} },
    ["WARLOCK:DESTRUCTION"]  = { {"autoBurst","专精爆发"}, {"autoInferno","地狱火"} },
    ["WARLOCK:DEMONOLOGY"]   = { {"autoBurst","恶魔变身"} },
    ["WARRIOR:FURY"]         = { {"autoBurst","死亡之愿"} },
    ["WARRIOR:ARMS"]         = { {"AutoBladestorm","剑刃风暴"} },
    ["WARRIOR:PROTECTION"]   = { {"autoBurst","专精爆发"} },
    ["PALADIN:RETRIBUTION"]  = { {"autoBurst","复仇之怒"} },
    ["PALADIN:PROTECTION"]   = { {"AutoBurst","专精爆发"} },
    ["HUNTER:BEASTMASTERY"]  = { {"autoKuangyenuhuo","狂野怒火"}, {"autoFirstJisusheji","急速射击"} },
    ["HUNTER:MARKSMANSHIP"]  = { {"autoBurst","急速射击"} },
    ["HUNTER:SURVIVAL"]      = { {"enableAutoBurst","专精爆发"} },
    ["DEATHKNIGHT:FROST"]    = { {"autoBurst","冰霜巨龙之怒"} },
    ["DEATHKNIGHT:UNHOLY"]   = { {"autoBossBurst","首领爆发"} },
    ["ROGUE:COMBAT"]         = { {"autoBurst","剑刃乱舞"} },
    ["ROGUE:ASSASSINATION"]  = { {"autoBurst","剑刃乱舞"} },
    ["ROGUE:SUBTLETY"]       = { {"autoBurst","暗影爆发"} },
    ["DRUID:BALANCE"]        = { {"ForceOfNature","自然之力"}, {"Innervate","激活"}, {"Starfall","星辰坠落"} },
    ["DRUID:FERAL"]          = { {"autoFirstBerserk","狂暴"} },
    ["PRIEST:SHADOW"]        = { {"autoBurst","暗影爆发"}, {"auto_shadow_fiend","暗影魔"} },
    ["SHAMAN:ELEMENTAL"]     = { {"auto_burst","元素掌握"}, {"auto_volcano","火山"} },
    ["SHAMAN:ENHANCEMENT"]   = { {"useFeralSpirit","野性之魂"} },
    ["DEATHKNIGHT:BLOOD"]    = {},
    ["PALADIN:HOLY"]         = {},
    ["PRIEST:HOLY"]          = {},
    ["PRIEST:DISCIPLINE"]    = {},
    ["SHAMAN:RESTORATION"]   = {},
    ["DRUID:RESTORATION"]    = {},
}

-- ===== 版本配置表: 按 WOW_PROJECT_ID 选取 =====
local VERSION_CONFIG = {
    [PROJECT_ERA]    = { SPEC_MAP = SPEC_MAP_ERA_TBC, SPEC_SPELLS = SPEC_SPELLS_ERA_TBC, SPEC_IDX_ORDER = SPEC_IDX_ORDER_ERA_TBC, DEFAULT_SPEC = DEFAULT_SPEC_ERA_TBC, BurstDefs = BurstDefs_ERA_TBC },
    [PROJECT_TBC]    = { SPEC_MAP = SPEC_MAP_ERA_TBC, SPEC_SPELLS = SPEC_SPELLS_ERA_TBC, SPEC_IDX_ORDER = SPEC_IDX_ORDER_ERA_TBC, DEFAULT_SPEC = DEFAULT_SPEC_ERA_TBC, BurstDefs = BurstDefs_ERA_TBC },
    [PROJECT_MOP]    = { SPEC_MAP = SPEC_MAP_MOP,    SPEC_SPELLS = SPEC_SPELLS_MOP,    SPEC_IDX_ORDER = SPEC_IDX_ORDER_MOP,    DEFAULT_SPEC = DEFAULT_SPEC_MOP,    BurstDefs = BurstDefs_MOP },
    [PROJECT_WRATH]  = { SPEC_MAP = SPEC_MAP_WRATH,  SPEC_SPELLS = SPEC_SPELLS_WRATH,  SPEC_IDX_ORDER = SPEC_IDX_ORDER_WRATH,  DEFAULT_SPEC = DEFAULT_SPEC_WRATH,  BurstDefs = BurstDefs_WRATH },
}
local VC = VERSION_CONFIG[PROJECT_ID] or VERSION_CONFIG[PROJECT_WRATH]

HuaGuDuo.BurstDefs = VC.BurstDefs

-- 输出决策开关中央映射: config键 -> {中文名, 缺省值(默认开/关)}
-- UI 扫描当前 APL.config, 对"当前专精存在且未在爆发/治疗辅助暴露"的键自动生成复选框, 实时注入 APL.config
-- [多版本] 该表跨版本通用(仅UI复选框元数据; 当前APL.config不含的键自动忽略, 无害)
HuaGuDuo.DecisionMap = {
    autoInterrupt        = { "自动打断", true },
    autoKick             = { "自动脚踢", true },
    autoPummel           = { "自动拳击", true },
    auto_windshear       = { "自动风剪", true },
    autoThunderstorm     = { "雷霆风暴", false },
    SmartAOE             = { "智能AOE", true },
    smartSwipe           = { "横扫AOE", true },
    smartDecimation      = { "亡者大军AOE", true },
    smart_chainlightning = { "闪电链AOE", true },
    autoBomb             = { "工程炸弹", false },
    enableSealTwisting   = { "圣印舞", false },
    autoMetaUtility      = { "恶魔变形工具", false },
    useDeathCoil         = { "死亡缠绕", true },
    usePestilence        = { "传染", true },
    autoDnD              = { "死亡凋零", true },
    autoExposeArmor      = { "破甲", true },
    autoTricksTrade      = { "嫁祸", true },
    autoTrap             = { "陷阱", true },
    autoViper            = { "蝰蛇舞", true },
    enableAutoViper      = { "自动守护(龙鹰/蝰蛇)", true },
    enablePreTrap        = { "战前预铺陷阱", true },
    enableAutoTrap       = { "战斗自动爆炸陷阱", true },
    alwaysWisdom         = { "奥术智慧", true },
    auto_watershield     = { "水之护盾", true },
    VolcanoAtCursor      = { "火山光标", false },
    autoEvoke            = { "唤醒", true },
    summonWaterElemental = { "召唤水元素", true },
    useFrostfire         = { "霜火之箭", true },
    autoShieldBlock      = { "盾牌格挡", true },
    autoHaozhu           = { "豪猪诱饵", false },
    useGlovesAuto        = { "手套附魔", true },
}

-- 职业默认 APL key (如 PALADIN:RETRIBUTION); 精确专精识别不出(低等级代表性技能未学)时兜底使用
function APLLoader.GetDefaultSpecKey()
    local class = APLLoader.GetClassToken()
    if class == "" or not VC.DEFAULT_SPEC[class] then return nil end
    return class .. ":" .. VC.DEFAULT_SPEC[class]
end

-- 玩家职业 token (如 PALADIN)
function APLLoader.GetClassToken()
    return UnitClassBase("player") or ""
end

-- 获取当前专精名 (中文, 如 惩戒/防护/神圣) — 纯 IsSpellKnown 关键技能识别(路径3)
function APLLoader.GetSpecName()
    local class = APLLoader.GetClassToken()
    local spells = VC.SPEC_SPELLS[class]
    if spells and IsSpellKnown then
        -- 确定性遍历(非pairs随机): 法师专属优先(冰霜/火焰先匹配), 奥术(奥冲通用)最后兜底, 防通用技能误判
        if class == "MAGE" then
            for i = 1, #MAGE_SPEC_ORDER do
                local specName = MAGE_SPEC_ORDER[i]
                local ids = spells[specName] or {}
                for _, id in ipairs(ids) do
                    if IsSpellKnown(id) then return specName end
                end
            end
        else
            for specName, ids in pairs(spells) do
                for _, id in ipairs(ids) do
                    if IsSpellKnown(id) then return specName end
                end
            end
        end
    end
    return nil
end

-- 天赋树点数识别 (路径4, pcall 旧API; 仅当 loadDeprecationFallbacks CVar 开启时 GetTalentTabInfo 才存在)
local function detectByTalentTabs(group, map)
    if not (GetNumTalentTabs and GetTalentTabInfo) then return nil end
    local okn, n = pcall(GetNumTalentTabs, false, false, group)
    local numTabs = okn and n or 0
    if numTabs and numTabs > 0 then
        local bestName, bestPts = nil, -1
        for tab = 1, numTabs do
            local ok, specId, name, desc, icon, pts = pcall(GetTalentTabInfo, tab, false, false, group)
            if ok and name then
                local p = tonumber(pts) or 0
                if p > bestPts then bestPts = p; bestName = tostring(name) end
            end
        end
        if bestName then
            if map and map[bestName] then return bestName end
            local clean = bestName:gsub("%s+", "")
            if map and map[clean] then return clean end
            for k in pairs(map or {}) do
                if bestName:find(k, 1, true) or k:find(bestName, 1, true) then return k end
            end
        end
    end
    return nil
end

-- 按 C_SpecializationInfo 识别 (路径1+2, 60/TBC/MoP 原生可靠)
local function detectByCSI(group, class, map)
    if not (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization) then return nil end
    local ok, specIdx = pcall(C_SpecializationInfo.GetSpecialization, false, false, group)
    if not (ok and type(specIdx) == "number" and specIdx > 0) then return nil end
    local order = VC.SPEC_IDX_ORDER[class]
    if order and order[specIdx] then return order[specIdx] end
    -- GetSpecializationInfo: MoP 5.5.x 起 groupIndex 不再支持(Mists.lua 注释), 单参调用; Vanilla/TBC 多传的 groupIndex 由 pcall 兜底
    local on, name = pcall(C_SpecializationInfo.GetSpecializationInfo, specIdx)
    if on and type(name) == "string" and name ~= "" then
        name = name:gsub("%s+", "")
        if map and map[name] then return name end
        for k in pairs(map or {}) do
            if name:find(k, 1, true) or k:find(name, 1, true) then return k end
        end
    end
    return nil
end

-- 按天赋组(groupIndex)识别专精中文名
-- [多版本] WLK时光服: C_SpecializationInfo 索引损坏, 天赋树点数优先(原逻辑);
--          60/TBC/MoP: C_SpecializationInfo 原生可靠(路径1/2)优先, 天赋树(路径4)最后兜底
function APLLoader.GetSpecNameByGroup(group)
    local class = APLLoader.GetClassToken()
    local map = VC.SPEC_MAP[class]

    -- 法师/德鲁伊/骑士: 深天赋技能天然互斥, 关键技能识别最准; 仅当前激活组可用 IsSpellKnown(只反映激活专精)
    --  非激活组(预加载另一天赋)必须按 CSI/天赋树点数识别, 否则两组缓存都存成激活专精
    if class == "MAGE" or class == "DRUID" or class == "PALADIN" then
        local activeG = APLLoader.GetActiveGroup()
        if group == nil or group == activeG then
            local dn = APLLoader.GetSpecName()
            if dn then return dn end
        end
    end

    if IsWrath() then
        -- WLK 时光服原逻辑: 天赋树点数优先, CSI 尽力
        local tn = detectByTalentTabs(group, map)
        if tn then return tn end
        local cn = detectByCSI(group, class, map)
        if cn then return cn end
        return nil
    end

    -- 60/TBC/MoP: CSI 优先
    local cn = detectByCSI(group, class, map)
    if cn then return cn end
    -- 关键技能(非激活组降级兜底)
    local dn = APLLoader.GetSpecName()
    if dn then return dn end
    -- 天赋树点数最后兜底
    local tn = detectByTalentTabs(group, map)
    if tn then return tn end
    return nil
end

-- 按天赋组识别专精 key (如 PALADIN:RETRIBUTION)
function APLLoader.GetSpecKeyForGroup(group)
    local class = APLLoader.GetClassToken()
    local specName = APLLoader.GetSpecNameByGroup(group)
    if class == "" or not specName then return nil end
    local map = VC.SPEC_MAP[class]
    local token = map and map[specName]
    if not token then return nil end
    return class .. ":" .. token
end

-- 当前激活天赋组
-- C_SpecializationInfo.GetActiveSpecGroup 无参优先; GetActiveTalentGroup(旧别名) pcall 兜底; 默认 1
function APLLoader.GetActiveGroup()
    if C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup then
        local ok, g = pcall(C_SpecializationInfo.GetActiveSpecGroup)
        if ok and g and g >= 1 then return g end
    end
    if GetActiveTalentGroup then
        local ok, g = pcall(GetActiveTalentGroup)
        if ok and g and g >= 1 then return g end
    end
    return 1
end

-- 当前专精唯一标识 (如 PALADIN:RETRIBUTION)
function APLLoader.GetSpecKey()
    local class = APLLoader.GetClassToken()
    local specName = APLLoader.GetSpecName()
    if class == "" or not specName then return nil end
    local map = VC.SPEC_MAP[class]
    local token = map and map[specName]
    if not token then return nil end
    return class .. ":" .. token
end

-- 选定当前专精 APL 并设 HuaGuDuo.APL (供 Executor 初始化读取)
function APLLoader.Select()
    local class = APLLoader.GetClassToken()
    local specName = APLLoader.GetSpecNameByGroup(APLLoader.GetActiveGroup())
    if not specName then specName = APLLoader.GetSpecName() end
    if class == "" then return nil, nil end
    local map = VC.SPEC_MAP[class]
    local token = map and map[specName]
    if token and HuaGuDuo.APLs and HuaGuDuo.APLs[class] and HuaGuDuo.APLs[class][token] then
        HuaGuDuo.APL = HuaGuDuo.APLs[class][token]
        return HuaGuDuo.APL, token
    end
    return nil, nil
end

-- 供 UI OnUpdate 定期调用: 专精变化且脱战则自动切换
function APLLoader.Check()
    if InCombatLockdown() then return end
    if HuaGuDuo._skipCheckUntil and GetTime() < HuaGuDuo._skipCheckUntil then return end
    local key = APLLoader.GetSpecKeyForGroup(APLLoader.GetActiveGroup())
    if not key then key = APLLoader.GetSpecKey() end
    if not key then return end
    local class, token = key:match("^(.-):(.*)$")
    local apl = class and token and HuaGuDuo.APLs and HuaGuDuo.APLs[class]
        and HuaGuDuo.APLs[class][token] or nil
    if not apl then return end
    local curKey = HuaGuDuo.APL and HuaGuDuo.APL.key
    if HuaGuDuo.APL == apl or curKey == key then return end
    if HuaGuDuo.Executor and HuaGuDuo.Executor.setAPL then
        HuaGuDuo.Executor.setAPL(apl)
    end
    if apl and HuaGuDuo.UI and HuaGuDuo.UI.syncBurst then
        HuaGuDuo.UI.syncBurst()
        if HuaGuDuo.UI.rebuildBurst then HuaGuDuo.UI.rebuildBurst() end
        if HuaGuDuo.UI.syncHeal then HuaGuDuo.UI.syncHeal() end
        if HuaGuDuo.UI.rebuildHeal then HuaGuDuo.UI.rebuildHeal() end
    end
end

-- 诊断: 输出专精识别原始值
function APLLoader.Debug()
    print("花咕朵[识别诊断]")
    print("  WOW_PROJECT_ID=" .. tostring(PROJECT_ID) .. " (ERA=2/TBC=5/WRATH=11/MOP=115)")
    print("  职业(UnitClassBase)=" .. tostring(UnitClassBase("player")))
    print("  C_SpecializationInfo.GetSpecialization=" .. tostring(C_SpecializationInfo and C_SpecializationInfo.GetSpecialization and "存在" or "无"))
    if C_SpecializationInfo and C_SpecializationInfo.GetSpecialization then
        local idx = C_SpecializationInfo.GetSpecialization()
        print("  C.GetSpecialization()=" .. tostring(idx))
        if idx then local _, n = C_SpecializationInfo.GetSpecializationInfo(idx); print("  C.spec["..idx.."]=" .. tostring(n)) end
    end
    print("  GetActiveSpecGroup=" .. tostring(APLLoader.GetActiveGroup()))
    print("  GetSpecName=" .. tostring(APLLoader.GetSpecName()))
    print("  GetSpecKey=" .. tostring(APLLoader.GetSpecKey()))
    print("  当前APL=" .. tostring(HuaGuDuo.APL and HuaGuDuo.APL.Name or "nil"))
end

-- 加载时选定当前专精 APL, 供随后加载的 Executor 初始化读取
APLLoader.Select()

-- 预加载所有天赋组的 APL 缓存 (双天赋: 切换天赋组立即用缓存, 不重新扫描导致卡住)
-- [多版本] 双天赋组数: 旧 GetNumSpecGroups pcall -> C_SpecializationInfo.GetNumSpecGroups pcall -> 默认 1
HuaGuDuo.SpecGroups = HuaGuDuo.SpecGroups or {}
function APLLoader.PreloadSpecGroups()
    HuaGuDuo.SpecGroups = HuaGuDuo.SpecGroups or {}
    local num = 1
    if GetNumSpecGroups then
        local okn, n = pcall(GetNumSpecGroups, false)
        if okn and n and n > 1 then num = n end
    end
    if num <= 1 and C_SpecializationInfo and C_SpecializationInfo.GetNumSpecGroups then
        local okn, n = pcall(C_SpecializationInfo.GetNumSpecGroups)
        if okn and n and n > 1 then num = n end
    end
    for g = 1, num do
        local key = APLLoader.GetSpecKeyForGroup(g)
        if key then
            local cls, tok = key:match("^(.-):(.*)$")
            local apl = cls and tok and HuaGuDuo.APLs and HuaGuDuo.APLs[cls] and HuaGuDuo.APLs[cls][tok] or nil
            HuaGuDuo.SpecGroups[g] = { key = key, apl = apl }
        end
    end
end

-- 天赋组切换事件: 立即从缓存切到对应 APL
local sgF = CreateFrame("Frame")
sgF:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED")
sgF:SetScript("OnEvent", function(self, ev)
    HuaGuDuo._skipCheckUntil = GetTime() + 3
    local group = APLLoader.GetActiveGroup()
    local key = APLLoader.GetSpecKey()
    local rec
    if key then
        local cls, tok = key:match("^(.-):(.*)$")
        local apl = cls and tok and HuaGuDuo.APLs and HuaGuDuo.APLs[cls] and HuaGuDuo.APLs[cls][tok] or nil
        rec = { key = key, apl = apl }
        if HuaGuDuo.SpecGroups then HuaGuDuo.SpecGroups[group] = rec end
    else
        rec = HuaGuDuo.SpecGroups and HuaGuDuo.SpecGroups[group]
    end
    if rec and rec.apl then
        local switched = false
        if HuaGuDuo.Executor and HuaGuDuo.Executor.setAPL then
            switched = HuaGuDuo.Executor.setAPL(rec.apl) == true
            if switched and HuaGuDuo.Executor.forceRecommend then HuaGuDuo.Executor.forceRecommend(true) end
        end
        if switched and HuaGuDuo.UI and HuaGuDuo.UI.syncBurst then
            HuaGuDuo.UI.syncBurst()
            if HuaGuDuo.UI.rebuildBurst then HuaGuDuo.UI.rebuildBurst() end
            if HuaGuDuo.UI.syncHeal then HuaGuDuo.UI.syncHeal() end
            if HuaGuDuo.UI.rebuildHeal then HuaGuDuo.UI.rebuildHeal() end
        end
    end
end)

-- 登录后数据就绪: 预加载双天赋 APL + 确保选定当前专精 APL
local rtF = CreateFrame("Frame")
rtF:RegisterEvent("PLAYER_LOGIN")
rtF:SetScript("OnEvent", function(self, ev)
    self:UnregisterEvent(ev)
    APLLoader.PreloadSpecGroups()
    if not HuaGuDuo.APL then
        APLLoader.Select()
    end
end)

HuaGuDuo.APLLoader = APLLoader
return APLLoader
