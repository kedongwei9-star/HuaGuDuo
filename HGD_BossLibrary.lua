--[2026-11-01 P0-2 数据来源：圣光之花 Lun_BossAbilities（运行时解密明文），
-- 转换挂到 HuaGuDuo.BossAbilities，并补 npcID 反向索引与爆发阻断查询。仅做只读数据与查询，不自动操作角色。]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo

HuaGuDuo.BossAbilities={["玛洛加尔领主"]={npcID=36612,berserk=600,phases={{phase=1,trigger={type="combat_start"},note="站桩阶段"},{phase=2,trigger={type="spell",spellID=69076},note="骨风暴旋风阶段"},},abilities={{spellID=69057,category="add",danger=2,type="cast",cd=18,note="骨刺墓地，钉人需救"},{spellID=69076,category="movement",danger=3,type="aura",cd=90,duration=20,burstBlock=20,note="骨风暴，全团跑开，英雄约25秒"},{spellID=69146,category="movement",danger=1,type="aura",note="寒焰，地面火线躲避"},{spellID=72669,category="debuff",danger=2,type="instant",note="穿刺，骨刺钉人"},},},["亡语者女士"]={npcID=36855,berserk=600,phases={{phase=1,trigger={type="combat_start"},note="P1：法力屏障阶段，打护盾"},{phase=2,trigger={type="buff_remove",spellID=70842},note="P2：护盾破，近战BOSS"},},abilities={{spellID=71420,category="interrupt",danger=2,type="cast",note="寒冰箭，需打断"},{spellID=71289,category="debuff",danger=3,type="instant",cd=40,duration=12,note="支配心灵，控制玩家"},{spellID=70900,category="add",danger=2,type="cast",note="黑暗变形，狂热者变大"},{spellID=70901,category="add",danger=2,type="cast",note="黑暗强化，信徒变大"},{spellID=71001,category="movement",danger=1,type="aura",note="死亡凋零，地面AOE躲避"},{spellID=71236,category="raid_damage",danger=3,type="cast",note="黑暗殉难，近战需跑开"},{spellID=71237,category="debuff",danger=2,type="instant",note="迟钝诅咒，减速Debuff"},{spellID=71204,category="tank_buster",danger=2,type="instant",duration=30,note="渺小之触，坦克叠层Debuff",phases={2}},},},["冰冠炮舰战斗"]={npcID=37215,phases=nil,abilities={{spellID=69705,category="raid_damage",danger=3,type="cast",cd=33.5,note="零度以下，冻结己方大炮"},},},["死亡使者萨鲁法尔"]={npcID=37813,berserk=480,phases=nil,abilities={{spellID=72378,category="raid_damage",danger=2,type="cast",cd=20,note="鲜血新星，全团AOE"},{spellID=72410,category="tank_buster",danger=3,type="instant",cd=20,note="鲜血符文，需换坦"},{spellID=72385,category="debuff",danger=1,type="instant",cd=15.5,note="沸腾之血，治疗注意"},{spellID=72173,category="add",danger=3,type="instant",cd=40,note="召唤血兽"},{spellID=72293,category="debuff",danger=3,type="instant",note="萨鲁法尔之印，不可驱散"},{spellID=72737,category="enrage",danger=2,type="aura",note="狂乱，30%血量触发"},},},["烂肠"]={npcID=36626,berserk=300,phases=nil,abilities={{spellID=69195,category="raid_damage",danger=3,type="cast",castTime=3,cd=33,note="恶臭荒疫，3层吸入后全团大AOE"},{spellID=69166,category="tank_buster",danger=2,type="instant",cd=34,maxStacks=3,note="吸入荒疫，叠3层后触发恶臭荒疫"},{spellID=72219,category="tank_buster",danger=2,type="instant",cd=11,duration=100,note="胃膨胀，坦克叠层10层爆炸"},{spellID=69279,category="debuff",danger=2,type="instant",cd=40,duration=12,note="毒气孢子，需分散接种"},{spellID=69240,category="debuff",danger=2,type="instant",note="恶性毒气，英雄模式",heroicOnly=true},{spellID=72297,category="movement",danger=2,type="instant",cd=10,note="可塑黏液，英雄模式近战躲避，10人CD15秒",heroicOnly=true},},},["腐面"]={npcID=36627,phases=nil,abilities={{spellID=69508,category="raid_damage",danger=2,type="cast",cd=21,note="软泥喷射，正面锥形AOE"},{spellID=69674,category="debuff",danger=3,type="instant",duration=12,note="变异感染，需跑向OT"},{spellID=69839,category="movement",danger=3,type="cast",castTime=4,note="不稳定的软泥爆炸，大软泥爆炸"},{spellID=69774,category="movement",danger=1,type="cast",cd=16,note="粘性软泥，减速"},{spellID=69789,category="movement",danger=2,type="instant",cd=20,note="管道软泥，墙壁喷射需躲避"},{spellID=72272,category="debuff",danger=2,type="instant",cd=30,note="恶性毒气，英雄模式",heroicOnly=true},},},["普崔塞德教授"]={npcID=36678,berserk=600,phases={{phase=1,trigger={type="combat_start"}},{phase="transition_1",trigger={type="spell",spellID=71617},note="催泪毒气过渡（约80%血量触发）"},{phase=2,trigger={type="buff_remove",spellID=71615},note="催泪毒气结束进入P2"},{phase="transition_2",trigger={type="spell",spellID=71617},note="催泪毒气过渡（约35%血量触发）"},{phase=3,trigger={type="buff_remove",spellID=71615},note="催泪毒气结束进入P3"},},abilities={{spellID=70351,category="add",danger=3,type="cast",cd=38,note="不稳定的实验体",phases={1,2}},{spellID=70341,category="movement",danger=1,type="instant",cd=35,note="软泥水坑"},{spellID=71255,category="raid_damage",danger=2,type="instant",cd=35.5,note="窒息毒气炸弹，近战躲避",phases={2,3}},{spellID=72295,category="movement",danger=2,type="instant",cd=20,note="可塑黏液，需躲避，普通CD25秒",phases={2,3}},{spellID=72451,category="tank_buster",danger=3,type="instant",cd=10,note="变异瘟疫，坦克叠层需换坦",phases={3}},{spellID=70911,category="debuff",danger=3,type="instant",cd=60,duration=12,note="无限瘟疫，英雄模式需传递",heroicOnly=true},},},["瓦拉纳尔王子"]={npcID={37970,37972,37973},berserk=600,phases=nil,abilities={{spellID=72037,category="movement",danger=2,type="cast",cd=16.5,note="震荡漩涡，点名需跑开"},{spellID=72039,category="movement",danger=3,type="cast",note="强化震荡漩涡，全团分散"},{spellID=71718,category="raid_damage",danger=2,type="cast",cd=20,note="召唤烈焰"},{spellID=72040,category="movement",danger=3,type="cast",note="强化烈焰，追踪点名玩家"},{spellID=72053,category="add",danger=2,type="instant",cd=18,note="动能炸弹，远程需接"},{spellID=71807,category="debuff",danger=2,type="instant",cd=20,note="闪烁火花，减速DoT（凯雷塞斯激活时危险）"},{spellID=72999,category="debuff",danger=2,type="aura",duration=10,note="暗影牢笼，英雄模式移动叠层",heroicOnly=true},},},["鲜血女王兰娜瑟尔"]={npcID=37955,berserk=320,phases={{phase=1,trigger={type="combat_start"}},{phase="air",trigger={type="spell",spellID=73070},duration=4,note="恐惧+飞空阶段"},},abilities={{spellID=73070,category="raid_damage",danger=3,type="instant",cd=100,burstBlock=6,note="煽动恐惧，全团恐惧+飞空阶段，10人120秒CD"},{spellID=71340,category="debuff",danger=3,type="instant",cd=30.5,note="堕落者契约，点名需靠近"},{spellID=71266,category="movement",danger=2,type="instant",cd=30.5,note="蜂拥暗影，点名需跑开"},{spellID=70946,category="debuff",danger=2,type="instant",note="吸血鬼之咬，首次咬人"},{spellID=70877,category="debuff",danger=3,type="aura",duration=10,note="嗜血，需要咬人否则MC，10人15秒"},{spellID=70867,category="debuff",danger=2,type="aura",duration=60,note="鲜血女王精华，DPS增伤buff，到期需咬人，10人75秒"},{spellID=71772,category="raid_damage",danger=2,type="aura",duration=6,note="鲜血之箭，飞空阶段全团AOE"},{spellID=71510,category="tank_buster",danger=2,type="instant",note="鲜血镜像，坦克伤害链接"},},},["踏梦者瓦莉瑟瑞娅"]={npcID=36789,berserk=420,phases=nil,abilities={{spellID=69325,category="raid_damage",danger=2,type="aura",duration=12,note="荒芜，全团持续AOE"},{spellID=70633,category="tank_buster",danger=2,type="instant",duration=12,note="内脏喷射，坦克Debuff"},{spellID=70754,category="raid_damage",danger=3,type="cast",note="烈焰之柱，骷髅法师施法需集火"},{spellID=72483,category="debuff",danger=1,type="instant",cd=46.5,note="梦境传送门，治疗进入回复BOSS"},{spellID=70751,category="tank_buster",danger=2,type="instant",duration=6,note="腐蚀，坦克叠层Debuff（腐烂虫）"},},},["辛达苟萨"]={npcID=36853,berserk=600,phases={{phase=1,trigger={type="combat_start"},note="地面阶段（含空中子阶段循环）"},{phase="air",trigger={type="yell"},duration=45,note="空中阶段，约110秒循环一次"},{phase=2,trigger={type="yell"},note="P2：约35%血量，BOSS喊话触发，不再飞天"},},abilities={{spellID=69649,category="tank_buster",danger=2,type="cast",cd=22,note="冰霜吐息"},{spellID=70123,category="movement",danger=3,type="cast",castTime=6,cd=67,note="彻骨严寒，先拉近(70117冰冷之握)再AOE，需跑开",detectSpellID=70117},{spellID=70126,category="debuff",danger=3,type="instant",cd=16,note="冰霜信标，点名冰墓",phases={"air",2}},{spellID=69762,category="debuff",danger=2,type="instant",cd=30,note="解除魔法，施法者叠层Debuff"},{spellID=70127,category="debuff",danger=2,type="aura",cd=6,note="神秘打击，P2全团叠层",phases={2}},},},["巫妖王"]={npcID=36597,berserk=900,phases={{phase=1,trigger={type="combat_start"}},{phase="transition_1",trigger={type="spell",spellID=68981},duration=62.5,note="寒冬之怒过渡"},{phase=2,trigger={type="spell",spellID=72262},note="地震结束进入P2"},{phase="transition_2",trigger={type="spell",spellID=68981},duration=62.5,note="寒冬之怒过渡"},{phase=3,trigger={type="spell",spellID=72262},note="地震结束进入P3"},},abilities={{spellID=69409,category="tank_buster",danger=3,type="instant",cd=30.5,duration=5.1,note="灵魂收割者，坦克大伤害"},{spellID=70337,category="debuff",danger=3,type="instant",cd=30,note="亡域瘟疫，需驱散传给小怪",phases={1,2,3}},{spellID=70541,category="raid_damage",danger=2,type="cast",cd=22.5,note="感染，全团AOE需刷满",phases={1,2}},{spellID=70372,category="add",danger=2,type="cast",cd=60,note="蹒跚的恐惧",phases={1}},{spellID=70358,category="add",danger=1,type="cast",cd=20,note="召唤苦工食尸鬼",phases={1}},{spellID=72762,category="movement",danger=3,type="cast",cd=32.5,note="凋零，点名AOE需跑开",phases={2,3}},{spellID=71844,category="add",danger=3,type="instant",cd=45,note="召唤瓦格里",phases={2}},{spellID=70498,category="add",danger=2,type="cast",cd=30.5,note="召唤邪恶灵魂",phases={3}},{spellID=68980,category="debuff",danger=3,type="instant",cd=75,duration=6,note="收割灵魂，进入冰封王座内部",phases={3}},{spellID=69200,category="debuff",danger=2,type="instant",cd=22,note="狂暴之魂，过渡阶段点名",phases={"transition_1","transition_2"}},{spellID=73539,category="movement",danger=3,type="cast",cd=15.5,note="暗影陷阱，英雄模式",heroicOnly=true,phases={1}},{spellID=73654,category="raid_damage",danger=3,type="instant",note="收割灵魂（英雄），全团进入冰封王座",heroicOnly=true,phases={3}},{spellID=73650,category="raid_damage",danger=3,type="cast",castTime=40,note="恢复灵魂（英雄），40秒读条完成则团灭",heroicOnly=true,phases={3}},},},["诺森德猛兽"]={npcID={34796,35144,34799,34797},berserk=223,phases={{phase=1,trigger={type="combat_start"},note="P1：戈莫克"},{phase=2,trigger={type="yell"},note="P2：双虫（酸喉+恐鳞）"},{phase=3,trigger={type="yell"},note="P3：冰吼"},},abilities={{spellID=66331,category="tank_buster",danger=2,type="instant",cd=10,note="穿刺，坦克叠层",phases={1}},{spellID=66330,category="raid_damage",danger=2,type="cast",cd=20,note="践踏，沉默+AOE",phases={1}},{spellID=66636,category="debuff",danger=2,type="instant",cd=20.5,note="怒火渐涨，叠层增伤",phases={1}},{spellID=66689,category="raid_damage",danger=2,type="cast",castTime=5,note="火焰吐息，正面锥形",phases={1}},{spellID=66883,category="movement",danger=1,type="instant",cd=12,note="软泥水坑",phases={2}},{spellID=66869,category="debuff",danger=2,type="instant",note="燃烧胆汁，需传递",phases={2}},{spellID=66823,category="debuff",danger=2,type="instant",note="麻痹毒素，需传递",phases={2}},{spellID=52311,category="movement",danger=3,type="instant",cd=55,note="冲锋，点名需跑开",phases={3}},{spellID=66759,category="enrage",danger=3,type="aura",note="狂怒，冲锋后激怒需驱散",phases={3}},},},["加拉克苏斯大王"]={npcID=34780,berserk=600,phases=nil,abilities={{spellID=66532,category="interrupt",danger=2,type="cast",note="邪能火球，需打断"},{spellID=66237,category="debuff",danger=3,type="instant",cd=23,duration=12,note="焚烧血肉，需治疗吸收"},{spellID=66197,category="movement",danger=3,type="instant",cd=30,duration=8,note="军团烈焰，点名需跑开"},{spellID=67009,category="enrage",danger=2,type="instant",cd=42,note="虚空之力，需驱散BOSS"},{spellID=66269,category="add",danger=2,type="instant",cd=120,note="虚空传送门，召唤小怪"},{spellID=66258,category="add",danger=2,type="instant",cd=120,note="地狱火山，召唤小怪"},},},["光明克星"]={npcID={34497,34496},berserk=480,phases=nil,abilities={{spellID=66046,category="raid_damage",danger=3,type="cast",cd=45,note="光明漩涡，需切换光暗"},{spellID=66058,category="raid_damage",danger=3,type="cast",cd=45,note="黑暗漩涡，需切换光暗"},{spellID=65875,category="interrupt",danger=3,type="cast",castTime=15,note="双子治疗，必须打断"},{spellID=65950,category="debuff",danger=2,type="instant",duration=20,note="光明之触，点名Debuff"},{spellID=66001,category="debuff",danger=2,type="instant",duration=20,note="黑暗之触，点名Debuff"},{spellID=65916,category="tank_buster",danger=2,type="aura",note="双子之力，坦克增伤"},},},["阿努巴拉克"]={npcID=34564,berserk=570,phases={{phase=1,trigger={type="combat_start"},note="地面阶段"},{phase=2,trigger={type="emote"},note="潜地阶段，地下65秒后出土（地面75秒后潜地）"},{phase=3,trigger={type="spell",spellID=66118},note="P3：30%血量，虫群"},},abilities={{spellID=66134,category="raid_damage",danger=3,type="cast",cd=30.5,note="暗影打击，英雄模式需控制",heroicOnly=true},{spellID=67574,category="debuff",danger=3,type="instant",note="追击，点名追踪"},{spellID=66013,category="debuff",danger=2,type="instant",duration=15,note="刺骨之寒，需治疗"},{spellID=66012,category="tank_buster",danger=2,type="instant",cd=20,note="冰冻斩击，坦克Debuff"},},},["海里昂"]={npcID=39863,berserk=480,phases={{phase=1,trigger={type="combat_start"},note="P1：物质界（火焰）"},{phase=2,trigger={type="yell"},note="P2：暗影界（约75%血量触发）"},{phase=3,trigger={type="spell",spellID=75063},note="P3：双界同时（约50%血量触发暮光分裂）"},},abilities={{spellID=74562,category="debuff",danger=3,type="instant",cd=30.3,note="烈焰燃烧，点名需跑开引爆"},{spellID=74648,category="movement",danger=3,type="cast",castTime=7,cd=40,note="流星打击，需躲避落点"},{spellID=74525,category="tank_buster",danger=2,type="cast",cd=12.1,note="烈焰吐息，正面锥形"},{spellID=74792,category="debuff",danger=3,type="instant",cd=25,note="暗影消耗，点名需跑开引爆，英雄CD20.6秒",phases={2,3}},{spellID=74769,category="movement",danger=3,type="aura",castTime=4.5,cd=15,duration=10,note="暮光裁切，4.5秒预警后旋转光束需躲避",phases={2,3}},{spellID=74806,category="tank_buster",danger=2,type="cast",cd=12.1,note="暗影吐息，正面锥形",phases={2,3}},},},["萨塔里奥"]={npcID=28860,phases=nil,abilities={{spellID=43113,category="movement",danger=3,type="instant",cd=30,note="火墙，需躲避（左右交替）"},{spellID=59127,category="movement",danger=3,type="instant",castTime=5,note="暗影裂隙，5秒后爆炸需跑开"},},},}HuaGuDuo.BossAbilities["掌炉者伊格尼斯"]={npcID=33118,abilities={{spellID=63472,category="raid_damage",danger=3,type="cast",castTime=2.7,cd=23.5,note="熔渣灌注"},{spellID=63473,category="movement",danger=2,type="cast",cd=20.5,note="烈焰喷射"},{spellID=63477,category="tank_buster",danger=2,type="instant",duration=10,note="熔渣坩埚"},}}HuaGuDuo.BossAbilities["锋鳞"]={npcID=33186,berserk=900,abilities={{spellID=64021,category="raid_damage",danger=2,type="cast",castTime=2.5,cd=21,note="火焰吐息"},{spellID=64771,category="movement",danger=2,type="instant",cd=12.1,note="旋风斩"},}}HuaGuDuo.BossAbilities["XT-002拆解者"]={npcID=33293,berserk=600,abilities={{spellID=62776,category="raid_damage",danger=3,type="cast",cd=61,note="暴怒，全团AOE+眩晕"},{spellID=63849,category="debuff",danger=3,type="instant",castTime=30,note="心碎，暴露心脏DPS窗口"},{spellID=65121,category="debuff",danger=2,type="instant",duration=9,note="灼热之光"},}}HuaGuDuo.BossAbilities["断钢者"]={npcID={32867,32927,32857},berserk=900,abilities={{spellID=63481,category="raid_damage",danger=3,type="instant",castTime=6,cd=70,note="超载"},{spellID=61903,category="tank_buster",danger=3,type="cast",castTime=3,note="融合打击"},{spellID=63490,category="movement",danger=2,type="instant",cd=47.3,note="死亡符文"},{spellID=64320,category="movement",danger=2,type="cast",cd=32.3,note="符文之力"},{spellID=62273,category="add",danger=2,type="cast",cd=24.1,note="召唤符文"},{spellID=63967,category="debuff",danger=2,type="instant",cd=15,note="符文之盾"},}}HuaGuDuo.BossAbilities["科隆加恩"]={npcID=32930,abilities={{spellID=64003,category="tank_buster",danger=2,type="instant",cd=20.4,note="石头猛击"},{spellID=63346,category="movement",danger=2,type="instant",cd=18.2,note="聚焦眼光"},{spellID=63982,category="raid_damage",danger=2,type="instant",cd=15.9,note="震荡波"},{spellID=64292,category="debuff",danger=2,type="instant",cd=20,note="石头之握"},{spellID=64002,category="tank_buster",danger=2,type="instant",note="碎甲，坦克叠层"},}}HuaGuDuo.BossAbilities["欧尔莉亚"]={npcID=33515,berserk=600,abilities={{spellID=64386,category="raid_damage",danger=3,type="cast",cd=35.5,burstBlock=4,note="恐惧尖啸"},{spellID=64389,category="interrupt",danger=2,type="cast",note="哨兵冲击，需打断"},{spellID=64396,category="movement",danger=2,type="instant",cd=36,note="守护者蜂拥"},{spellID=64688,category="raid_damage",danger=2,type="cast",cd=27,note="音速尖啸"},}}HuaGuDuo.BossAbilities["霍迪尔"]={npcID=32845,berserk=475,abilities={{spellID=61968,category="raid_damage",danger=3,type="cast",castTime=9,cd=50,burstBlock=10,note="急冻"},{spellID=63512,category="tank_buster",danger=2,type="aura",duration=20,note="冰冻吐息"},}}HuaGuDuo.BossAbilities["托里姆"]={npcID=32865,berserk=369,abilities={{spellID=62042,category="debuff",danger=2,type="instant",duration=16,note="风暴之锤"},{spellID=62466,category="raid_damage",danger=2,type="instant",cd=16,note="闪电充能"},{spellID=62130,category="tank_buster",danger=2,type="instant",cd=15,note="解除武装"},}}HuaGuDuo.BossAbilities["弗蕾亚"]={npcID=32906,berserk=600,abilities={{spellID=62678,category="add",danger=2,type="instant",cd=25,note="召唤树人"},{spellID=62859,category="movement",danger=2,type="cast",cd=22.9,note="自然炸弹"},{spellID=62869,category="raid_damage",danger=2,type="instant",cd=38.2,note="铁根"},{spellID=62438,category="debuff",danger=2,type="instant",cd=13.6,note="铁根debuff"},}}HuaGuDuo.BossAbilities["米米尔隆"]={npcID=33432,berserk=900,phases={{phase=1,trigger={type="combat_start"},note="P1坦克"},{phase=2,trigger={type="yell"},note="P2躯干"},{phase=3,trigger={type="yell"},note="P3头部"},{phase=4,trigger={type="yell"},note="P4合体"},},abilities={{spellID=63631,category="movement",danger=3,type="cast",castTime=4,cd=35,note="等离子冲击",phases={1,4}},{spellID=63027,category="raid_damage",danger=2,type="instant",cd=30.2,note="地雷",phases={1,4}},{spellID=64402,category="movement",danger=2,type="instant",cd=20,note="火箭打击",phases={2,4}},{spellID=63414,category="movement",danger=3,type="instant",castTime=4,cd=48,note="急速射击",phases={3,4}},{spellID=64529,category="movement",danger=2,type="instant",cd=30,note="激光弹幕",phases={3,4}},{spellID=64570,category="movement",danger=3,type="cast",cd=60,note="P3X2激光",phases={3,4}},{spellID=64623,category="movement",danger=3,type="cast",cd=80,note="急速射击（合体）",phases={4}},{spellID=65333,category="raid_damage",danger=3,type="cast",castTime=15,note="自爆（英雄）",heroicOnly=true},}}HuaGuDuo.BossAbilities["维扎克斯将军"]={npcID=33271,berserk=600,abilities={{spellID=62662,category="tank_buster",danger=3,type="cast",cd=62,duration=10,note="暗影涌动，坦克减伤"},{spellID=62660,category="movement",danger=3,type="instant",cd=10,note="暗影冲撞，点名需跑开"},{spellID=63276,category="debuff",danger=2,type="instant",cd=20.4,duration=10,note="标记面容"},}}HuaGuDuo.BossAbilities["尤格-萨隆"]={npcID=33288,berserk=900,phases={{phase=1,trigger={type="combat_start"},note="P1萨拉"},{phase=2,trigger={type="spell",spellID=63894},note="P2触手+脑内"},{phase=3,trigger={type="buff_remove",spellID=63894},note="P3尤格本体"},},abilities={{spellID=63138,category="debuff",danger=2,type="cast",duration=15,note="萨拉的狂热",phases={1}},{spellID=63830,category="debuff",danger=2,type="instant",note="心灵疾病"},{spellID=63802,category="debuff",danger=2,type="instant",note="脑连接"},{spellID=64163,category="raid_damage",danger=2,type="instant",castTime=4,cd=8.5,note="疯狂凝视",phases={3}},{spellID=64465,category="debuff",danger=3,type="instant",cd=46,note="暗影信标",phases={3}},{spellID=64059,category="raid_damage",danger=3,type="cast",castTime=60,note="引发疯狂",phases={2}},{spellID=64189,category="raid_damage",danger=2,type="cast",castTime=2.3,cd=60,note="震耳咆哮",phases={3}},}}HuaGuDuo.BossAbilities["观察者奥尔加隆"]={npcID=32871,berserk=360,abilities={{spellID=64584,category="raid_damage",danger=3,type="cast",castTime=8,cd=90.5,note="宇宙奇点"},{spellID=64596,category="movement",danger=2,type="cast",castTime=4.5,cd=24.6,note="活体星座"},{spellID=64412,category="debuff",danger=2,type="instant",cd=15.5,duration=45,note="相位拳击"},}}HuaGuDuo.BossAbilities["阿努布雷坎"]={npcID=15956,abilities={{spellID=28785,category="raid_damage",danger=3,type="cast",cd=80,duration=19,burstBlock=19,note="蝗虫群，全团AOE+BOSS移动需跑，25人持续23秒"},}}HuaGuDuo.BossAbilities["黑女巫法琳娜"]={npcID=15953,abilities={{spellID=28131,category="enrage",danger=2,type="instant",cd=56,note="狂乱"}}}HuaGuDuo.BossAbilities["迈克斯纳"]={npcID=15952,abilities={{spellID=29484,category="raid_damage",danger=3,type="instant",cd=40.0,burstBlock=8,note="蛛网喷射，全团AOE+昏迷",detectSpellID=54125},{spellID=28622,category="debuff",danger=2,type="instant",cd=39.6,note="蛛网裹体，点名包裹"},}}HuaGuDuo.BossAbilities["药剂师诺斯"]={npcID=15954,abilities={{spellID=29213,category="debuff",danger=2,type="instant",cd=53.3,note="诅咒"}}}HuaGuDuo.BossAbilities["肮脏的希尔盖"]={npcID=15936,abilities={}}HuaGuDuo.BossAbilities["洛欧塞布"]={npcID=16011,abilities={{spellID=29234,category="debuff",danger=2,type="instant",cd=16,note="孢子，DPS增伤需分散接种，10人CD35.5秒"},{spellID=29204,category="raid_damage",danger=3,type="instant",cd=29,note="不洁之影，全团伤害递减CD"},}}HuaGuDuo.BossAbilities["教官拉苏维奥斯"]={npcID=16061,abilities={{spellID=29107,category="raid_damage",danger=2,type="instant",cd=16,note="打击"},{spellID=29060,category="tank_buster",danger=2,type="instant",cd=20,note="扰乱打击"},{spellID=29061,category="debuff",danger=2,type="instant",cd=20,duration=20,note="服从水晶"},}}HuaGuDuo.BossAbilities["收割者戈提克"]={npcID=16060,abilities={}}HuaGuDuo.BossAbilities["瑟里耶克爵士"]={npcID={16063,16064,16065,30549},abilities={{spellID=28835,category="raid_damage",danger=2,type="instant",cd=12.9,note="印记"},{spellID=28884,category="raid_damage",danger=2,type="cast",cd=12.9,note="流星"},{spellID=28863,category="raid_damage",danger=2,type="instant",cd=12.9,note="虚空地带"},{spellID=28883,category="raid_damage",danger=2,type="instant",cd=11.3,note="神圣之火"},}}HuaGuDuo.BossAbilities["帕奇维克"]={npcID=16028,berserk=360,abilities={}}HuaGuDuo.BossAbilities["格罗布鲁斯"]={npcID=15931,berserk=720,abilities={{spellID=28169,category="debuff",danger=2,type="instant",duration=10,note="变异注射"},{spellID=28240,category="movement",danger=2,type="instant",cd=15,note="毒云"},}}HuaGuDuo.BossAbilities["格拉斯"]={npcID=15932,berserk=420,abilities={{spellID=28374,category="raid_damage",danger=2,type="instant",cd=104,note="腐烂光环"},{spellID=19451,category="enrage",danger=2,type="instant",duration=8,note="狂乱，需驱散激怒"},}}HuaGuDuo.BossAbilities["塔迪乌斯"]={npcID=15928,berserk=365,phases={{phase=1,trigger={type="combat_start"},note="P1双小怪"},{phase=2,trigger={type="unit_died"},note="P2本体"},},abilities={{spellID=28089,category="raid_damage",danger=3,type="cast",castTime=3,cd=30,note="极性转换"},{spellID=28338,category="tank_buster",danger=2,type="instant",cd=20.6,note="链闪电"},}}HuaGuDuo.BossAbilities["萨菲隆"]={npcID=15989,berserk=900,abilities={{spellID=28542,category="raid_damage",danger=2,type="instant",cd=22,note="生命吸取"},{spellID=28524,category="raid_damage",danger=3,type="cast",castTime=9.3,note="冰霜吐息"},}}HuaGuDuo.BossAbilities["克尔苏加德"]={npcID=15990,phases={{phase=1,trigger={type="combat_start"},note="P1小怪"},{phase=2,trigger={type="health"},note="P2本体"},},abilities={{spellID=27819,category="raid_damage",danger=3,type="instant",cd=20,note="法力引爆，点名需跑开"},{spellID=27808,category="raid_damage",danger=3,type="instant",cd=35,duration=4,note="冰霜新星，冻结4秒需集中治疗"},{spellID=28410,category="debuff",danger=3,type="instant",cd=90,duration=20,note="寒冰锁链，MC控制玩家20秒"},}}HuaGuDuo.BossAbilities["岩石看守者阿尔卡冯"]={npcID=31125,abilities={{spellID=60880,category="raid_damage",danger=2,type="cast",cd=45,note="践踏"},{spellID=58678,category="tank_buster",danger=2,type="instant",duration=4,note="碎石"},}}HuaGuDuo.BossAbilities["风暴看守者埃玛尔隆"]={npcID=33993,abilities={{spellID=65279,category="raid_damage",danger=2,type="cast",cd=45,note="闪电新星"},{spellID=64218,category="add",danger=2,type="instant",cd=45,note="召唤小怪"},}}HuaGuDuo.BossAbilities["火焰看守者科拉隆"]={npcID=35013,abilities={{spellID=66725,category="raid_damage",danger=2,type="cast",cd=16.9,note="流星拳"},{spellID=66721,category="movement",danger=2,type="instant",cd=20,note="烈焰裂隙"},{spellID=66665,category="raid_damage",danger=2,type="cast",cd=35,note="燃烧之怒"},}}HuaGuDuo.BossAbilities["寒冰看守者图拉旺"]={npcID=38433,abilities={{spellID=72004,category="raid_damage",danger=2,type="instant",cd=5,duration=20,note="白霜"},{spellID=72034,category="raid_damage",danger=2,type="cast",cd=38,note="冰冻法球"},{spellID=72091,category="movement",danger=2,type="cast",cd=32,note="寒冰之握"},}}HuaGuDuo.BossAbilities["玛里苟斯"]={npcID=28859,berserk=615,phases={{phase=1,trigger={type="combat_start"},note="P1地面"},{phase=2,trigger={type="yell"},note="P2空中"},{phase=3,trigger={type="yell"},note="P3龙背"},},abilities={{spellID=56140,category="raid_damage",danger=2,type="instant",cd=30,note="奥术风暴",phases={1}},{spellID=56105,category="raid_damage",danger=3,type="instant",castTime=11,cd=60,note="奥术吐息",phases={1}},{spellID=56505,category="movement",danger=2,type="cast",cd=59,note="深度呼吸",phases={2}},{spellID=57430,category="raid_damage",danger=2,type="instant",cd=15.5,note="奥术脉冲",phases={3}},}}HuaGuDuo.BossAbilities["奥妮克希亚"]={npcID=10184,phases={{phase=1,trigger={type="combat_start"},note="P1地面"},{phase=2,trigger={type="yell"},note="P2空中（约65%血量喊话触发）"},{phase=3,trigger={type="yell"},note="P3地面（约40%血量喊话触发）"},},abilities={{spellID=18435,category="raid_damage",danger=2,type="cast",cd=13.3,note="火球术"},{spellID=18584,category="raid_damage",danger=3,type="cast",castTime=8,cd=35,note="烈焰吐息"},}}HuaGuDuo.BossAbilities["战争之子巴尔萨鲁斯"]={npcID=39751,abilities={{spellID=74509,category="raid_damage",danger=2,type="cast",castTime=4,note="旋风斩"}}}HuaGuDuo.BossAbilities["塞维娅娜·怒火"]={npcID=39747,abilities={{spellID=74452,category="enrage",danger=2,type="instant",cd=50,note="狂暴"},{spellID=74403,category="raid_damage",danger=2,type="cast",cd=25,note="烈焰吐息"},}}HuaGuDuo.BossAbilities["萨瑞瑟里安将军"]={npcID=39746,abilities={{spellID=74367,category="tank_buster",danger=2,type="instant",duration=30,note="撕裂护甲"},{spellID=74384,category="add",danger=2,type="cast",cd=33,note="召唤小怪"},}}HuaGuDuo.BossAbilities["迷失者的圣骨匣"]={npcID=23420,phases={{phase=1,trigger={type="combat_start"},note="P1苦难"},{phase=2,trigger={type="yell"},note="P2欲望"},{phase=3,trigger={type="yell"},note="P3愤怒"},},abilities={{spellID=41305,category="raid_damage",danger=2,type="instant",cd=40,note="灵魂震击",phases={1}},{spellID=41410,category="debuff",danger=2,type="instant",cd=31,duration=10,note="灵魂消耗",phases={2}},{spellID=41426,category="raid_damage",danger=2,type="cast",cd=12,note="灵魂尖啸",phases={2}},{spellID=41431,category="debuff",danger=2,type="instant",cd=15,note="灵魂枯竭",phases={2}},{spellID=41545,category="raid_damage",danger=3,type="instant",cd=10,note="灵魂之刺",phases={3}},}}HuaGuDuo.BossAbilities["莎赫拉丝主母"]={npcID=22947,abilities={{spellID=41001,category="raid_damage",danger=2,type="instant",cd=20.7,note="致命投掷"},{spellID=40823,category="debuff",danger=2,type="instant",cd=15.8,note="灵光"},}}HuaGuDuo.BossAbilities["玛兰达女士"]={npcID={22949,22950,22951,22952},berserk=900,abilities={{spellID=41450,category="debuff",danger=2,type="instant",duration=15,note="祝福"},{spellID=41455,category="debuff",danger=2,type="instant",cd=14,note="毒箭"},}}HuaGuDuo.BossAbilities["伊利丹·怒风"]={npcID=22917,berserk=1500,phases={{phase=1,trigger={type="combat_start"},note="P1地面"},{phase=2,trigger={type="health",threshold=0.65},note="P2空中"},{phase=3,trigger={type="unit_died",npcID=22997,count=2},note="P3人/恶魔交替"},{phase=4,trigger={type="health",threshold=0.30},note="P4最终"},},abilities={{spellID=41917,category="debuff",danger=2,type="instant",duration=10,note="寄生虫"},{spellID=40585,category="movement",danger=2,type="instant",cd=44,duration=10,note="暗影弹幕",phases={2}},{spellID=41131,category="raid_damage",danger=2,type="instant",cd=20,note="烈焰爆发",phases={3}},{spellID=41117,category="add",danger=3,type="cast",cd=34,note="暗影恶魔",phases={3}},{spellID=40683,category="enrage",danger=3,type="aura",cd=40,duration=10,note="激怒",phases={3,4}},}}HuaGuDuo.BossAbilities["卡雷苟斯"]={npcID=24850,abilities={{spellID=44799,category="debuff",danger=2,type="cast",cd=15,note="奥术打击"},{spellID=45018,category="movement",danger=2,type="instant",cd=8,note="暗影之箭"},}}HuaGuDuo.BossAbilities["布鲁塔卢斯"]={npcID=24882,berserk=360,abilities={{spellID=45150,category="tank_buster",danger=3,type="instant",cd=12,note="流星斩"},{spellID=45185,category="raid_damage",danger=2,type="instant",cd=31,note="践踏"},{spellID=46394,category="debuff",danger=2,type="instant",cd=20,duration=60,note="灼烧"},}}HuaGuDuo.BossAbilities["菲米丝"]={npcID=25038,berserk=600,abilities={{spellID=45855,category="raid_damage",danger=2,type="cast",cd=19,note="毒气喷射"},{spellID=45866,category="debuff",danger=2,type="instant",duration=10,note="腐蚀"},{spellID=45665,category="debuff",danger=2,type="instant",duration=7,note="包围"},}}HuaGuDuo.BossAbilities["大术士奥蕾塞丝"]={npcID={25165,25166},berserk=360,abilities={{spellID=45248,category="raid_damage",danger=2,type="cast",cd=11.5,note="暗影打击"},{spellID=45256,category="raid_damage",danger=2,type="instant",cd=20,note="迷惑打击"},{spellID=45333,category="raid_damage",danger=3,type="cast",castTime=3.5,cd=31,note="烈焰之触"},{spellID=45329,category="raid_damage",danger=3,type="cast",castTime=3.5,cd=31,note="暗影之触"},}}HuaGuDuo.BossAbilities["穆鲁"]={npcID=25741,berserk=600,phases={{phase=1,trigger={type="combat_start"},note="P1穆鲁"},{phase=2,trigger={type="yell"},note="P2熵魔"},},abilities={{spellID=45996,category="add",danger=2,type="instant",cd=45,note="召唤暗影之门",phases={1}},{spellID=46282,category="raid_damage",danger=2,type="instant",cd=15,note="暗影脉冲",phases={2}},}}HuaGuDuo.BossAbilities["基尔加丹"]={npcID=25315,berserk=900,phases={{phase=1,trigger={type="combat_start"},note="P1"},{phase=2,trigger={type="health",threshold=0.85},note="P2"},{phase=3,trigger={type="health",threshold=0.55},note="P3"},{phase=4,trigger={type="health",threshold=0.25},note="P4"},},abilities={{spellID=45641,category="raid_damage",danger=2,type="instant",cd=20,note="灵魂之火"},{spellID=45740,category="raid_damage",danger=2,type="instant",cd=20,note="黑暗之球"},{spellID=46605,category="raid_damage",danger=3,type="cast",castTime=9,cd=45,note="军团闪电",phases={2,3,4}},{spellID=46680,category="raid_damage",danger=3,type="cast",castTime=28,note="烈焰飞矢",phases={3,4}},}}HuaGuDuo.BossAbilities["奥"]={npcID=19514,berserk=600,phases={{phase=1,trigger={type="combat_start"},note="P1平台飞行"},{phase=2,trigger={type="spell",spellID=34342},note="P2自愈后"},},abilities={{spellID=34229,category="raid_damage",danger=3,type="aura",castTime=10,cycleEffect={kind="stop"},note="烈焰淬火，10秒全团躲避",phases={1}},{spellID=35181,category="movement",danger=3,type="cast",cd=52,burstBlock=8,note="俯冲炸弹，BOSS飞天砸下",phases={2}},{spellID=35410,category="debuff",danger=2,type="instant",duration=60,note="熔甲，坦克Debuff"},}}HuaGuDuo.BossAbilities["大星术师索兰莉安"]={npcID=18805,berserk=600,abilities={{spellID=42783,category="movement",danger=2,type="instant",note="愤怒，点名需跑开"},{spellID=37135,category="interrupt",danger=2,type="cast",note="支配，需打断"},}}HuaGuDuo.BossAbilities["凯尔萨斯·逐日者"]={npcID=19622,phases={{phase=1,trigger={type="combat_start"},note="P1顾问"},{phase=2,trigger={type="yell"},note="P2武器"},{phase=3,trigger={type="yell"},note="P3顾问+武器"},{phase=4,trigger={type="yell"},note="P4凯尔萨斯"},{phase=5,trigger={type="yell"},note="P5空中+重力"},},abilities={{spellID=44863,category="raid_damage",danger=2,type="cast",cd=31,note="恐惧",phases={4}},{spellID=37027,category="debuff",danger=2,type="instant",duration=60,note="远古诅咒"},{spellID=36723,category="add",danger=2,type="instant",cd=45,note="凤凰",phases={4,5}},{spellID=36815,category="debuff",danger=2,type="aura",cd=60,note="护盾+炎爆",phases={4}},{spellID=35941,category="movement",danger=3,type="cast",cd=92,duration=32,note="重力塌缩",phases={5}},}}HuaGuDuo.BossAbilities["不稳定的海度斯"]={npcID=21216,berserk=600,abilities={{spellID=38235,category="debuff",danger=2,type="instant",note="墓穴"},{spellID=38246,category="debuff",danger=2,type="instant",duration=24,note="淤泥"},}}HuaGuDuo.BossAbilities["鱼斯拉"]={npcID=21217,phases={{phase=1,trigger={type="combat_start"},note="地面阶段，90秒后首次潜水"},{phase=2,trigger={type="spell",spellID=28819},noDPS=true,note="潜水60秒+小怪"},},abilities={{spellID=37433,category="movement",danger=3,type="aura",cd=50,duration=22,burstBlock=22,note="喷水，旋转22秒需躲避"},{spellID=37363,category="raid_damage",danger=2,type="instant",cd=18,note="旋风斩"},}}HuaGuDuo.BossAbilities["盲眼者莱欧瑟拉斯"]={npcID=21215,berserk=600,phases={{phase=1,trigger={type="combat_start"},note="人形"},{phase=2,trigger={type="yell"},note="恶魔形态"},},abilities={{spellID=37640,category="movement",danger=2,type="instant",cd=27,duration=12,note="旋风斩"},{spellID=37676,category="debuff",danger=2,type="instant",cd=23,duration=30,note="混沌之火"},}}HuaGuDuo.BossAbilities["瓦丝琪"]={npcID=21212,phases={{phase=1,trigger={type="combat_start"},note="P1"},{phase=2,trigger={type="yell"},note="P2护盾+小怪"},{phase=3,trigger={type="yell"},note="P3"},},abilities={{spellID=38280,category="debuff",danger=2,type="instant",duration=20,note="静电充能"},{spellID=38316,category="raid_damage",danger=2,type="instant",note="纠缠"},}}HuaGuDuo.BossAbilities["卡兹洛加"]={npcID=17888,abilities={{spellID=31480,category="raid_damage",danger=2,type="instant",cd=10,note="战争践踏"},{spellID=31447,category="debuff",danger=3,type="cast",cd=45,duration=6.2,note="印记，递减CD"},}}HuaGuDuo.BossAbilities["莫加尔大王"]={npcID={18831,18832,18834,18835,18836},abilities={{spellID=33238,category="movement",danger=3,type="instant",cd=55,duration=15,note="旋风斩"},{spellID=33131,category="add",danger=2,type="instant",cd=48.5,note="召唤地狱猎犬"},}}HuaGuDuo.BossAbilities["玛瑟里顿"]={npcID=17257,phases={{phase=1,trigger={type="combat_start"},note="P1小怪+120秒倒计时"},{phase=2,trigger={type="yell"},note="P2释放"},},abilities={{spellID=30616,category="raid_damage",danger=3,type="cast",cd=54,note="爆炸新星，需用方块打断"},{spellID=30528,category="interrupt",danger=2,type="cast",castTime=2,note="治疗，需打断"},}}HuaGuDuo.BossAbilities["纳洛拉克"]={npcID=23576,berserk=600,abilities={}}HuaGuDuo.BossAbilities["埃基尔松"]={npcID=23574,berserk=600,abilities={{spellID=43648,category="raid_damage",danger=2,type="aura",castTime=8,cd=34.1,note="电风暴"}}}HuaGuDuo.BossAbilities["加亚莱"]={npcID=23578,berserk=600,abilities={{spellID=42630,category="raid_damage",danger=2,type="cast",castTime=12,note="火焰吐息"},{spellID=43962,category="add",danger=2,type="instant",cd=92,note="孵化所有蛋"},}}HuaGuDuo.BossAbilities["哈尔拉兹"]={npcID=23577,berserk=600,abilities={{spellID=43303,category="debuff",danger=2,type="instant",duration=12,note="灵魂虹吸"}}}HuaGuDuo.BossAbilities["妖术领主玛拉卡斯"]={npcID=24239,abilities={{spellID=43501,category="debuff",danger=2,type="instant",duration=30,note="灵魂虹吸"},{spellID=43383,category="raid_damage",danger=2,type="instant",castTime=10,cd=41,note="灵魂箭"},}}HuaGuDuo.BossAbilities["祖尔金"]={npcID=23863,phases={{phase=1,trigger={type="combat_start"},note="P1巨魔"},{phase=2,trigger={type="health",threshold=0.80},note="P2熊"},{phase=3,trigger={type="health",threshold=0.60},note="P3鹰"},{phase=4,trigger={type="health",threshold=0.40},note="P4山猫"},{phase=5,trigger={type="health",threshold=0.20},note="P5龙鹰"},},abilities={{spellID=43095,category="raid_damage",danger=2,type="instant",cd=27,note="旋风斩"}}}HuaGuDuo.BossAbilities["猎手阿图门"]={npcID={16151,16152},abilities={{spellID=29833,category="tank_buster",danger=2,type="instant",cd=27,note="冲锋"}}}HuaGuDuo.BossAbilities["莫罗斯"]={npcID=15687,abilities={{spellID=29448,category="debuff",danger=2,type="instant",cd=35,note="消失"},{spellID=29425,category="debuff",danger=2,type="instant",duration=6,note="凿击"},}}HuaGuDuo.BossAbilities["虚空幽龙"]={npcID=15689,berserk=540,abilities={{spellID=38523,category="raid_damage",danger=2,type="cast",castTime=2.5,note="虚空吐息"}}}HuaGuDuo.BossAbilities["大灰狼"]={npcID=17521,abilities={{spellID=30753,category="debuff",danger=2,type="instant",duration=20,cd=30,note="小红帽"},{spellID=30752,category="raid_damage",danger=2,type="instant",cd=24,note="恐惧"},}}HuaGuDuo.BossAbilities["罗密欧与朱丽叶"]={npcID={17534,17533},phases={{phase=1,trigger={type="combat_start"},note="P1朱丽叶"},{phase=2,trigger={type="unit_died"},note="P2罗密欧"},{phase=3,trigger={type="unit_died"},note="P3双人"},},abilities={{spellID=30878,category="raid_damage",danger=2,type="cast",castTime=2.5,note="毒药瓶"},{spellID=30841,category="debuff",danger=2,type="instant",duration=8,note="诱惑"},{spellID=30887,category="debuff",danger=2,type="instant",duration=10,note="致命一击"},}}HuaGuDuo.BossAbilities["绿野仙踪"]={npcID=18168,abilities={{spellID=31013,category="raid_damage",danger=2,type="instant",cd=19,note="旋风斩"}}}HuaGuDuo.BossAbilities["鲁西弗隆"]={npcID=12118,abilities={{spellID=20604,category="debuff",danger=3,type="cast",duration=15,note="精神控制"},{spellID=19702,category="debuff",danger=2,type="instant",cd=21,note="末日"},{spellID=19703,category="debuff",danger=2,type="instant",cd=21,note="鲁西弗隆的诅咒"},}}HuaGuDuo.BossAbilities["玛格曼达"]={npcID=11982,abilities={{spellID=19408,category="raid_damage",danger=2,type="instant",cd=37.3,note="恐慌，全团恐惧"},{spellID=19451,category="enrage",danger=2,type="instant",cd=16.1,duration=8,note="狂乱，需驱散"},}}HuaGuDuo.BossAbilities["基赫纳斯"]={npcID=12259,abilities={{spellID=19716,category="debuff",danger=2,type="instant",cd=25.9,note="基赫纳斯的诅咒"},{spellID=19717,category="raid_damage",danger=2,type="instant",cd=4.8,note="火焰之雨"},}}HuaGuDuo.BossAbilities["加尔"]={npcID=12057,abilities={{spellID=19492,category="raid_damage",danger=2,type="instant",cd=16.2,note="反魔法脉冲"},{spellID=19496,category="debuff",danger=2,type="instant",cd=11.3,note="岩浆束缚"},}}HuaGuDuo.BossAbilities["迦顿男爵"]={npcID=12056,abilities={{spellID=20475,category="debuff",danger=3,type="instant",cd=11.3,duration=8,note="活动炸弹，点名爆炸"},{spellID=20478,category="raid_damage",danger=3,type="cast",castTime=8,note="末日，8秒读条团灭"},{spellID=19695,category="raid_damage",danger=2,type="instant",cd=21,duration=8,note="地狱火，近战AOE"},{spellID=19659,category="debuff",danger=2,type="instant",cd=25.9,note="点燃法力"},}}HuaGuDuo.BossAbilities["沙斯拉尔"]={npcID=12264,abilities={{spellID=19713,category="debuff",danger=2,type="instant",cd=21,note="沙斯拉尔的诅咒"},{spellID=19714,category="enrage",danger=2,type="aura",duration=30,note="减弱魔法，BOSS自身buff需驱散"},{spellID=19715,category="interrupt",danger=2,type="instant",cd=15.7,note="法术反制"},{spellID=23138,category="movement",danger=2,type="instant",cd=42.1,note="传送门，清仇恨"},}}HuaGuDuo.BossAbilities["萨弗隆先驱者"]={npcID=12098,abilities={{spellID=19779,category="enrage",danger=2,type="instant",duration=10,note="鼓舞，增强小怪"},{spellID=19775,category="interrupt",danger=2,type="cast",castTime=2,note="治疗，需打断"},}}HuaGuDuo.BossAbilities["焚化者古雷曼格"]={npcID=11988,abilities={{spellID=19798,category="raid_damage",danger=2,type="instant",note="地震"},}}HuaGuDuo.BossAbilities["管理者埃克索图斯"]={npcID=12018,abilities={{spellID=20619,category="debuff",danger=2,type="instant",duration=10,note="魔法反射"},{spellID=21075,category="debuff",danger=2,type="instant",duration=10,note="伤害护盾"},{spellID=20534,category="movement",danger=2,type="instant",cd=25.9,note="传送"},}}HuaGuDuo.BossAbilities["拉格纳罗斯"]={npcID=11502,phases={{phase=1,trigger={type="combat_start"},note="P1地面，180秒后潜水"},{phase=2,trigger={type="yell"},noDPS=true,note="P2潜水+火焰之子，90秒或8个小怪死后出水"},},abilities={{spellID=20566,category="raid_damage",danger=3,type="instant",cd=25.9,note="拉格纳罗斯之怒，击退+AOE"},}}HuaGuDuo.BossAbilities["狂野的拉佐格尔"]={npcID=12435,phases={{phase=1,trigger={type="combat_start"},note="P1控制，打蛋"},{phase=2,trigger={type="spell",spellID=23040},note="P2本体"},},abilities={{spellID=22425,category="raid_damage",danger=2,type="cast",note="火球齐射"},{spellID=23023,category="debuff",danger=2,type="instant",note="燃烧"},}}HuaGuDuo.BossAbilities["堕落的瓦拉斯塔兹"]={npcID=13020,abilities={{spellID=18173,category="debuff",danger=3,type="instant",cd=16,duration=20,note="燃烧，点名爆炸"},{spellID=23461,category="tank_buster",danger=2,type="cast",note="烈焰吐息"},}}HuaGuDuo.BossAbilities["勒什雷尔"]={npcID=12017,abilities={{spellID=24573,category="tank_buster",danger=2,type="instant",duration=5,note="致死打击"},{spellID=23331,category="raid_damage",danger=2,type="instant",note="冲击波"},{spellID=18670,category="tank_buster",danger=2,type="instant",note="击退"},}}HuaGuDuo.BossAbilities["费尔默"]={npcID=11983,abilities={{spellID=23339,category="raid_damage",danger=2,type="cast",cd=31,note="翼击"},{spellID=22539,category="tank_buster",danger=2,type="cast",cd=12.5,note="暗影烈焰"},{spellID=23341,category="debuff",danger=2,type="aura",note="烈焰打击，叠层"},}}HuaGuDuo.BossAbilities["埃博诺克"]={npcID=14601,abilities={{spellID=23339,category="raid_damage",danger=2,type="cast",cd=31,note="翼击"},{spellID=22539,category="tank_buster",danger=2,type="cast",cd=12.5,note="暗影烈焰"},{spellID=23340,category="tank_buster",danger=2,type="instant",duration=8,note="暗影之焰，坦克Debuff需换坦"},}}HuaGuDuo.BossAbilities["弗莱格尔"]={npcID=11981,abilities={{spellID=23339,category="raid_damage",danger=2,type="cast",cd=31,note="翼击"},{spellID=22539,category="tank_buster",danger=2,type="cast",cd=12.3,note="暗影烈焰"},{spellID=23342,category="enrage",danger=2,type="instant",duration=10,note="狂乱，需驱散"},}}HuaGuDuo.BossAbilities["克洛玛古斯"]={npcID=14020,phases={{phase=1,trigger={type="combat_start"},note="P1"},{phase=2,trigger={type="health",threshold=0.20},note="P2狂暴（20%血量）"},},abilities={{spellID=23316,category="raid_damage",danger=3,type="cast",castTime=2,cd=62,note="吐息（随机两种）"},{spellID=23128,category="enrage",danger=2,type="instant",duration=8,note="狂乱，需驱散"},}}HuaGuDuo.BossAbilities["奈法利安"]={npcID=11583,phases={{phase=1,trigger={type="combat_start"},note="P1小怪阶段"},{phase=2,trigger={type="yell"},note="P2奈法利安落地"},{phase=3,trigger={type="health",threshold=0.20},note="P3（20%血量）"},},abilities={{spellID=22539,category="tank_buster",danger=2,type="cast",note="暗影烈焰",phases={2,3}},{spellID=22686,category="raid_damage",danger=2,type="cast",cd=23,note="恐惧",phases={2,3}},{spellID=22687,category="debuff",danger=2,type="instant",note="暗影面纱，诅咒",phases={2,3}},{spellID=22667,category="debuff",danger=3,type="instant",note="暗影命令，MC",phases={2,3}},}}HuaGuDuo.BossAbilities["库林纳克斯"]={npcID=15348,abilities={{spellID=25646,category="tank_buster",danger=2,type="instant",duration=15,note="致死打击，坦克叠层"},{spellID=25656,category="movement",danger=2,type="instant",cd=8,note="沙陷"},{spellID=26527,category="enrage",danger=2,type="instant",note="狂乱"},}}HuaGuDuo.BossAbilities["拉贾克斯将军"]={npcID=15341,abilities={{spellID=25471,category="debuff",danger=2,type="instant",duration=10,note="命令"},{spellID=26550,category="raid_damage",danger=2,type="instant",duration=15,note="雷云"},{spellID=25599,category="raid_damage",danger=2,type="instant",note="雷霆碎击"},}}HuaGuDuo.BossAbilities["莫阿姆"]={npcID=15340,abilities={{spellID=25685,category="raid_damage",danger=2,type="aura",cd=90,duration=90,note="石化形态，BOSS无敌+召唤小怪"},}}HuaGuDuo.BossAbilities["吞咽者布鲁"]={npcID=15370,abilities={}}HuaGuDuo.BossAbilities["狩猎者阿亚米斯"]={npcID=15369,phases={{phase=1,trigger={type="combat_start"},note="P1空中"},{phase=2,trigger={type="health",threshold=0.70},note="P2地面（70%血量）"},},abilities={{spellID=25725,category="debuff",danger=2,type="instant",duration=10,note="毒刺"},}}HuaGuDuo.BossAbilities["无疤者奥斯里安"]={npcID=15339,abilities={{spellID=25176,category="enrage",danger=3,type="aura",note="至高无上，BOSS增伤"},{spellID=25189,category="debuff",danger=2,type="instant",duration=10,note="旋风"},{spellID=25195,category="debuff",danger=2,type="instant",cd=21,note="语言诅咒"},}}HuaGuDuo.BossAbilities["预言者斯克拉姆"]={npcID=15263,abilities={{spellID=785,category="debuff",danger=3,type="instant",duration=20,note="精神控制"},{spellID=20449,category="movement",danger=2,type="instant",note="传送"},}}HuaGuDuo.BossAbilities["沙尔图拉"]={npcID=15516,abilities={{spellID=26083,category="movement",danger=2,type="instant",note="旋风斩"},{spellID=8269,category="enrage",danger=3,type="instant",note="激怒，30%血量触发"},}}HuaGuDuo.BossAbilities["顽强的范克瑞斯"]={npcID=15510,abilities={{spellID=25646,category="tank_buster",danger=2,type="instant",duration=20,note="致死打击"},{spellID=25831,category="add",danger=2,type="instant",note="召唤虫子"},}}HuaGuDuo.BossAbilities["哈霍兰公主"]={npcID=15509,abilities={{spellID=26180,category="debuff",danger=3,type="instant",cd=25,duration=12,note="毒刺"},{spellID=26053,category="raid_damage",danger=2,type="instant",cd=11,duration=8,note="毒箭"},{spellID=26051,category="enrage",danger=2,type="instant",cd=12,duration=8,note="激怒，需驱散"},{spellID=26068,category="enrage",danger=3,type="aura",note="狂暴，30%血量触发"},{spellID=26050,category="tank_buster",danger=2,type="instant",duration=30,note="酸性喷射，坦克叠层"},}}HuaGuDuo.BossAbilities["维克洛尔大帝"]={npcID={15276,15275},berserk=900,abilities={{spellID=800,category="movement",danger=2,type="instant",cd=29,note="传送"},{spellID=26613,category="tank_buster",danger=2,type="instant",note="虫群打击"},{spellID=802,category="add",danger=2,type="instant",cd=11,note="变异虫"},{spellID=804,category="movement",danger=2,type="instant",cd=5,note="爆炸虫"},}}HuaGuDuo.BossAbilities["维希度斯"]={npcID=15299,abilities={{spellID=25991,category="raid_damage",danger=2,type="instant",cd=11.3,note="毒箭齐射"},}}HuaGuDuo.BossAbilities["奥罗"]={npcID=15517,phases={{phase=1,trigger={type="combat_start"},note="地面阶段，184秒后潜地"},{phase=2,trigger={type="spell",spellID=26058},noDPS=true,note="潜地30秒"},},abilities={{spellID=26102,category="raid_damage",danger=2,type="cast",cd=22.6,note="沙暴"},{spellID=26103,category="tank_buster",danger=2,type="cast",cd=20.5,note="横扫"},{spellID=26615,category="enrage",danger=3,type="aura",note="狂暴，20%血量触发"},}}HuaGuDuo.BossAbilities["克苏恩"]={npcID={15589,15727},phases={{phase=1,trigger={type="combat_start"},note="P1眼睛"},{phase=2,trigger={type="unit_died",npcID=15589},note="P2本体（眼睛死后）"},},abilities={{spellID=26029,category="raid_damage",danger=3,type="instant",cd=86,duration=39,burstBlock=39,cycleEffect={kind="stop"},note="暗黑光束，39秒旋转激光"},{spellID=26134,category="raid_damage",danger=2,type="cast",note="眼光"},}}HuaGuDuo.BossAbilities["哈卡"]={npcID=14834,berserk=585,abilities={{spellID=24324,category="raid_damage",danger=3,type="instant",cd=90,note="堕落之血，虹吸全团"},{spellID=24327,category="debuff",danger=3,type="instant",cd=20,duration=10,note="疯狂"},{spellID=24328,category="movement",danger=2,type="instant",note="堕落之血，点名需跑开"},{spellID=24689,category="enrage",danger=2,type="instant",cd=16,duration=8,note="塞卡尔化身，激怒需驱散"},}}HuaGuDuo.BossAbilities["高阶祭司温诺希斯"]={npcID=14507,abilities={{spellID=23895,category="enrage",danger=2,type="instant",duration=15,note="恢复，BOSS自身HOT需驱散"},{spellID=23860,category="interrupt",danger=2,type="cast",duration=8,note="神圣之火，需打断"},}}HuaGuDuo.BossAbilities["高阶祭司耶克里克"]={npcID=14517,abilities={{spellID=23952,category="debuff",danger=2,type="instant",duration=18,note="痛苦"},{spellID=23954,category="interrupt",danger=2,type="cast",cd=20,note="治疗，需打断"},}}HuaGuDuo.BossAbilities["血领主曼多基尔"]={npcID={11382,14988},abilities={{spellID=24314,category="debuff",danger=3,type="instant",duration=6,note="威吓凝视，停止施法"},}}HuaGuDuo.BossAbilities["高阶祭司塞卡尔"]={npcID=14509,phases={{phase=1,trigger={type="combat_start"},note="P1三人"},{phase=2,trigger={type="yell"},note="P2虎形态"},},abilities={{spellID=21060,category="debuff",danger=2,type="instant",duration=10,note="致盲"},{spellID=24208,category="interrupt",danger=2,type="cast",note="治疗，需打断"},}}HuaGuDuo.BossAbilities["妖术师金度"]={npcID=11380,abilities={{spellID=17172,category="debuff",danger=2,type="instant",duration=5,note="妖术"},{spellID=24306,category="debuff",danger=2,type="instant",duration=20,note="驱散魔法"},}}HuaGuDuo.BossAbilities["高阶祭司娅尔罗"]={npcID=14515,abilities={{spellID=24212,category="debuff",danger=2,type="instant",duration=18,note="标记"},}}HuaGuDuo.BossAbilities["高阶祭司玛尔里"]={npcID=14510,abilities={{spellID=24300,category="debuff",danger=2,type="instant",duration=7,note="蜘蛛之毒"},{spellID=24111,category="add",danger=2,type="instant",duration=30,note="蜘蛛形态"},}}
-- ===== 2026-11-03 熊猫人之谜（5.5.4 / Interface 50504）BOSS 机制补录 =====
-- 数据来源：BigWigs_MistsOfPandaria 同分支模块（RegisterEnableMob 的 npcID + 模块注释中的 spellID），
-- 仅录入可核对的 NPC / 技能 ID；未能确证的机制不写入。字段语义与上方 WLK/TBC 数据一致。

-- ---- 魔古山宝库 ----
HuaGuDuo.BossAbilities["石头守卫"]={npcID={60051,60047,60043,59915},berserk=480,phases={{phase=1,trigger={type="combat_start"},note="四守卫同场，按能量与石化轮换击杀"}},abilities={
 {spellID=130395,category="debuff",danger=2,type="instant",duration=19,note="翡翠锁链，被连住的两人必须贴近"},
 {spellID=129424,category="movement",danger=3,type="cast",note="钴蓝地雷，需踩掉或绕行"},
 {spellID=130774,category="movement",danger=2,type="instant",note="紫水晶水池，站在其中会持续受伤"},
 {spellID=115852,category="tank_buster",danger=3,type="aura",note="钴蓝守卫石化免伤，需换目标"},
 {spellID=116057,category="tank_buster",danger=3,type="aura",note="紫晶守卫石化免伤，需换目标"},
 {spellID=116006,category="tank_buster",danger=3,type="aura",note="翡翠守卫石化免伤，需换目标"},
 {spellID=116036,category="tank_buster",danger=3,type="aura",note="碧玉守卫石化免伤，需换目标"},
 {spellID=116541,category="raid_damage",danger=2,type="aura",maxStacks=100,note="能量地砖，踩砖会为守卫充能"},
}}
HuaGuDuo.BossAbilities["受诅者魂灵"]={npcID=60009,berserk=480,phases={{phase=1,trigger={type="combat_start"},note="P1 法杖：震中与燃烧之刃"},{phase=2,trigger={type="spell",spellID=115817},note="P2 护盾：虚无屏障需打掉"},{phase=3,trigger={type="spell",spellID=115911},note="P3 拳套：闪电之拳"}},abilities={
 {spellID=116018,category="movement",danger=3,type="cast",cd=18,note="震中，读条后地面AOE需跑开"},
 {spellID=116157,category="tank_buster",danger=2,type="cast",cd=12,note="闪电之拳，正面坦克伤害"},
 {spellID=116711,category="raid_damage",danger=2,type="cast",cd=35,note="聚焰，全团火焰伤害"},
 {spellID=116793,category="movement",danger=2,type="instant",note="野火，脚下火圈需移动"},
 {spellID=116417,category="debuff",danger=2,type="instant",note="奥术共振，点名需分散"},
 {spellID=116364,category="raid_damage",danger=2,type="instant",note="奥术加速，全团持续伤害"},
 {spellID=118071,category="add",danger=2,type="instant",cd=4,note="虹吸护盾，需快速打掉"},
 {spellID=115817,category="add",danger=3,type="instant",note="虚无屏障，吸收伤害需集火打破"},
 {spellID=115911,category="debuff",danger=2,type="instant",note="逆转之影，需停手防反弹"},
}}
HuaGuDuo.BossAbilities["缚魂者加拉克"]={npcID=60143,phases={{phase=1,trigger={type="combat_start"},note="灵魂世界与物质世界交替，进入灵魂世界需击杀灵魂"}},abilities={
 {spellID=116161,category="debuff",danger=3,type="aura",duration=30,note="穿越灵魂世界，30秒内需击杀灵魂返回"},
 {spellID=122151,category="debuff",danger=2,type="instant",note="巫毒娃娃，伤害需由队友分担"},
 {spellID=117752,category="enrage",danger=2,type="aura",note="狂暴，BOSS伤害提高"},
}}
HuaGuDuo.BossAbilities["王之魂"]={npcID={60701,61421,60708,61429,60709,61423,60710,61427},berserk=480,phases={{phase=1,trigger={type="combat_start"},note="四王按顺序激活：强、苏贝台、孟、齐昂"}},abilities={
 {spellID=119521,category="raid_damage",danger=3,type="cast",castTime=10,note="歼灭，读条后全团大伤害需开减伤",detectSpellID=117948},
 {spellID=117961,category="enrage",danger=3,type="aura",note="无敌护盾，护盾期间该王免伤"},
 {spellID=117910,category="add",danger=2,type="cast",cd=25,note="侧翼突袭，召唤小怪"},
 {spellID=117921,category="tank_buster",danger=2,type="instant",cd=8,note="重击，坦克高额伤害"},
 {spellID=117697,category="tank_buster",danger=2,type="aura",note="黑暗之盾，需换坦"},
 {spellID=118094,category="raid_damage",danger=2,type="cast",cd=5,note="齐射，全团伤害"},
 {spellID=118122,category="movement",danger=3,type="cast",cd=15,note="箭雨，地面红圈需躲避",burstBlock=10},
 {spellID=117708,category="debuff",danger=3,type="cast",cd=21,note="疯狂咆哮，恐惧并打断施法"},
 {spellID=118047,category="add",danger=2,type="instant",cd=30,note="掠夺，召唤小怪"},
}}
HuaGuDuo.BossAbilities["伊拉贡"]={npcID=60410,berserk=360,phases={{phase=1,trigger={type="combat_start"},note="本体阶段，需踩能量地砖并打能量球"},{phase=2,trigger={type="yell"},note="过载阶段，全团躲避并且停止叠加"}},abilities={
 {spellID=117960,category="tank_buster",danger=3,type="cast",castTime=8.5,note="天界吐息，坦克高额伤害"},
 {spellID=117878,category="raid_damage",danger=3,type="aura",maxStacks=10,note="过载，叠层过高会触发全团毁灭"},
}}
HuaGuDuo.BossAbilities["皇帝的意志"]={npcID={60399,60400},berserk=480,phases={{phase=1,trigger={type="combat_start"},note="双王同场，需按弧形提示走位"}},abilities={
 {spellID=132425,category="tank_buster",danger=2,type="cast",note="践踏，坦克范围伤害"},
 {spellID=118365,category="enrage",danger=2,type="aura",note="充能，BOSS伤害提高"},
 {spellID=116779,category="raid_damage",danger=3,type="aura",heroicOnly=true,note="泰坦气体，英雄模式全团持续伤害"},
 {spellID=116968,category="movement",danger=3,type="instant",note="弧形攻击（左），按箭头方向躲避"},
 {spellID=116971,category="movement",danger=3,type="instant",note="弧形攻击（右），按箭头方向躲避"},
 {spellID=116972,category="movement",danger=3,type="instant",note="弧形攻击（中），按箭头方向躲避"},
}}
-- ---- 恐惧之心 ----
HuaGuDuo.BossAbilities["皇家宰相佐尔洛克"]={npcID=62980,phases={{phase=1,trigger={type="combat_start"},note="三平台轮换，平台间需转场"}},abilities={
 {spellID=122713,category="raid_damage",danger=3,type="cast",note="力量与激情，全团AOE需集中减伤",burstBlock=6},
 {spellID=122740,category="debuff",danger=3,type="instant",note="转化，精神控制队友需打断/击杀"},
 {spellID=122497,category="movement",danger=3,type="instant",note="声波衰减环（右），需找空隙穿过",burstBlock=5},
 {spellID=122496,category="movement",danger=3,type="instant",note="声波衰减环（左），需找空隙穿过",burstBlock=5},
}}
HuaGuDuo.BossAbilities["刀锋领主塔亚克"]={npcID=62543,phases={{phase=1,trigger={type="combat_start"},note="P1 刀刃风暴与疾风步"},{phase=2,trigger={type="spell",spellID=123814},note="P2 风暴释放后进入收尾"}},abilities={
 {spellID=125310,category="raid_damage",danger=3,type="aura",duration=60,burstBlock=60,note="刀刃风暴，全团持续AOE需减伤"},
 {spellID=122842,category="tank_buster",danger=2,type="cast",cd=9.8,note="暴风斩，坦克高额伤害"},
 {spellID=123175,category="movement",danger=2,type="instant",note="疾风步，BOSS瞬移需重新定位"},
 {spellID=122994,category="tank_buster",danger=2,type="instant",cd=53,note="无形打击，坦克叠层"},
 {spellID=123814,category="raid_damage",danger=3,type="cast",note="风暴释放，进入P2的转场伤害"},
}}
HuaGuDuo.BossAbilities["加拉隆"]={npcID=63191,berserk=360,phases={{phase=1,trigger={type="combat_start"},note="四条腿可断，断腿可减少碾压频率"}},abilities={
 {spellID=122774,category="raid_damage",danger=3,type="cast",castTime=3.6,cd=36,burstBlock=3.6,note="碾压，全团大伤害，需及时断腿"},
 {spellID=122735,category="tank_buster",danger=2,type="cast",cd=11,note="狂怒横扫，正面锥形"},
 {spellID=123495,category="add",danger=2,type="cast",cd=30,note="修复腿部，需打断或快速击杀"},
}}
HuaGuDuo.BossAbilities["唤风者梅尔加拉克"]={npcID={62397,62408,62402,62405},phases={{phase=1,trigger={type="combat_start"},note="四个虫群精英同场，需逐个击杀"}},abilities={
 {spellID=121881,category="debuff",danger=2,type="instant",note="琥珀牢笼，被包裹需打碎救人"},
 {spellID=121896,category="movement",danger=2,type="cast",cd=36,note="旋风刀刃，近战需躲避"},
 {spellID=122406,category="raid_damage",danger=3,type="cast",cd=60,note="刀雨，全团AOE需集中减伤"},
 {spellID=122409,category="tank_buster",danger=3,type="instant",cd=30,maxStacks=5,note="科夏打击，坦克叠层需换坦",detectSpellID=123963},
 {spellID=131830,category="movement",danger=3,type="instant",note="风雷炸弹，5码内需远离"},
}}
HuaGuDuo.BossAbilities["琥珀塑形者安苏克"]={npcID={62511,62711},phases={{phase=1,trigger={type="combat_start"},note="P1 人体转化"},{phase=2,trigger={type="unit_died"},note="P2 巨兽登场，需在爆炸读条前击杀"}},abilities={
 {spellID=122784,category="debuff",danger=3,type="cast",cd=20,note="重塑生命，被变形为琥珀怪物"},
 {spellID=121949,category="debuff",danger=3,type="instant",cd=24,note="寄生生长，需传递并治疗"},
 {spellID=121995,category="tank_buster",danger=2,type="cast",cd=10,note="琥珀手术刀，坦克高额伤害"},
 {spellID=122402,category="raid_damage",danger=3,type="cast",castTime=55,burstBlock=55,note="巨兽爆炸，55秒读条需击杀巨兽"},
 {spellID=122408,category="raid_damage",danger=2,type="cast",cd=22,note="巨兽践踏，全团AOE"},
 {spellID=122413,category="debuff",danger=2,type="instant",cd=30,note="投掷，被扔向琥珀池"},
}}
HuaGuDuo.BossAbilities["大女皇夏柯希尔"]={npcID=62837,berserk=600,phases={{phase=1,trigger={type="combat_start"},note="P1 人形阶段"},{phase=2,trigger={type="health",threshold=0.30},note="P2 虫群阶段，全团持续伤害"}},abilities={
 {spellID=124748,category="debuff",danger=2,type="instant",maxStacks=10,note="粘性树脂，叠层减速"},
 {spellID=125826,category="movement",danger=3,type="instant",note="琥珀陷阱，被困需队友打碎"},
 {spellID=124849,category="movement",danger=3,type="instant",cd=10,note="吞噬恐惧，点名需远离人群"},
 {spellID=123627,category="raid_damage",danger=3,type="aura",burstBlock=20,note="谐振场，全团AOE需减伤"},
}}
-- ---- 永春台 ----
HuaGuDuo.BossAbilities["永春台守护者"]={npcID={60583,60585,60586},phases={{phase=1,trigger={type="combat_start"},note="三名守护者同场，击杀顺序决定剩余技能"}},abilities={
 {spellID=117309,category="raid_damage",danger=2,type="aura",note="净化之水，持续治疗守卫需打断/驱散"},
 {spellID=117436,category="debuff",danger=3,type="instant",note="闪电牢笼，被困需打碎救人",detectSpellID=111850},
 {spellID=117986,category="movement",danger=3,type="cast",cd=11,note="污染之地，脚下黑水需移动",burstBlock=5},
 {spellID=118077,category="raid_damage",danger=3,type="cast",cd=26,note="闪电风暴，全团AOE需集中减伤"},
 {spellID=117227,category="tank_buster",danger=2,type="instant",cd=11,note="腐蚀之水，坦克叠层Debuff"},
 {spellID=117975,category="raid_damage",danger=2,type="instant",cd=6,note="排出腐蚀，全团伤害"},
}}
HuaGuDuo.BossAbilities["楚龙"]={npcID=62442,phases={{phase="day",trigger={type="combat_start"},note="白昼阶段：阳光吐息，需治疗NPC"},{phase="night",trigger={type="spell",spellID=122767},note="黑夜阶段：暗影吐息与召唤不稳定煞"}},abilities={
 {spellID=122777,category="debuff",danger=3,type="aura",cd=15.6,note="梦魇，需驱散并集中治疗"},
 {spellID=122752,category="raid_damage",danger=2,type="cast",cd=10,note="暗影吐息，正面锥形"},
 {spellID=122855,category="raid_damage",danger=2,type="cast",cd=32,note="阳光吐息，正面锥形"},
 {spellID=123011,category="movement",danger=2,type="cast",cd=5,note="恐惧，需打断或躲避"},
 {spellID=122953,category="add",danger=3,type="instant",note="召唤不稳定煞，需优先击杀"},
 {spellID=123813,category="raid_damage",danger=3,type="cast",heroicOnly=true,note="黑夜降临，英雄模式读条伤害"},
}}
HuaGuDuo.BossAbilities["雷什"]={npcID=62983,phases={{phase=1,trigger={type="combat_start"},note="P1 本体阶段"},{phase=2,trigger={type="spell",spellID=127524},note="P2 隐藏阶段，BOSS不可选中，转打小怪",noDPS=true}},abilities={
 {spellID=127524,category="add",danger=2,type="cast",note="变身，隐藏阶段开始"},
 {spellID=123244,category="movement",danger=3,type="aura",note="隐藏，BOSS不可选中，需清小怪"},
 {spellID=123250,category="debuff",danger=2,type="aura",note="保护，目标免伤需换目标"},
 {spellID=123505,category="add",danger=2,type="instant",note="保护小怪，需拉住并击杀"},
}}
HuaGuDuo.BossAbilities["惧煞"]={npcID=60999,phases={{phase=1,trigger={type="combat_start"},note="P1 平台阶段，需在平台间转场"},{phase=2,trigger={type="yell"},note="P2 主平台，恐惧之息与不祥狂笑"}},abilities={
 {spellID=119414,category="raid_damage",danger=3,type="cast",castTime=3,cd=33,note="恐惧之息，正面锥形大伤害"},
 {spellID=129147,category="raid_damage",danger=3,type="instant",cd=41,note="不祥狂笑，召唤恐惧之物"},
 {spellID=119888,category="movement",danger=3,type="cast",note="死亡绽放，地面伤害需躲避"},
 {spellID=131996,category="tank_buster",danger=2,type="instant",note="痛击，坦克叠层"},
}}
-- ---- 雷神王座 ----
HuaGuDuo.BossAbilities["击碎者金罗克"]={npcID=69465,phases={{phase=1,trigger={type="combat_start"},note="导电水坑阶段，闪电风暴时需站水坑"}},abilities={
 {spellID=137313,category="raid_damage",danger=3,type="aura",cd=93,note="闪电风暴，需站入导电水坑减伤"},
 {spellID=137175,category="tank_buster",danger=3,type="instant",cd=30,note="雷霆投掷，坦克被抛飞需接住"},
 {spellID=137162,category="debuff",danger=2,type="instant",cd=13,note="静电爆发，叠层需分散"},
 {spellID=138732,category="debuff",danger=3,type="instant",cd=60,note="电离，点名需远离人群"},
 {spellID=137399,category="raid_damage",danger=3,type="cast",note="聚焦闪电，需分摊/挡柱",detectSpellID=137422},
 {spellID=139467,category="movement",danger=3,type="instant",note="闪电裂隙，地面持续伤害需移动",detectSpellID=137485},
}}
HuaGuDuo.BossAbilities["霍里顿"]={npcID=68476,phases={{phase=1,trigger={type="combat_start"},note="四道门依次开启：法拉基/古拉巴什/达卡莱/阿曼尼"}},abilities={
 {spellID=136741,category="tank_buster",danger=2,type="cast",cd=19,note="横扫，正面锥形",detectSpellID=136770},
 {spellID=137458,category="add",danger=2,type="instant",cd=61,note="恐怖召唤，召唤援军"},
 {spellID=136817,category="enrage",danger=2,type="instant",cd=5,note="兽性呐喊，战神贾拉克强化"},
}}
HuaGuDuo.BossAbilities["长者议会"]={npcID={69132,69131,69134,69078},phases={{phase=1,trigger={type="combat_start"},note="四长者同场，需按威胁逐个击杀"}},abilities={
 {spellID=137303,category="raid_damage",danger=3,type="instant",note="祝福之赐，治疗BOSS需打断/驱散"},
 {spellID=137122,category="debuff",danger=3,type="instant",note="附身，精神控制队友"},
 {spellID=136992,category="debuff",danger=2,type="instant",cd=45,note="刺骨严寒，需远离人群"},
 {spellID=136990,category="raid_damage",danger=3,type="cast",cd=9.7,note="霜冻，全团AOE"},
 {spellID=137085,category="movement",danger=3,type="instant",note="骨寒，需持续跑动解除"},
 {spellID=137641,category="debuff",danger=2,type="instant",maxStacks=10,note="灵魂碎片，叠层增伤"},
 {spellID=137650,category="debuff",danger=2,type="aura",maxStacks=10,heroicOnly=true,note="暗影之魂，英雄模式叠层"},
}}
HuaGuDuo.BossAbilities["托尔托斯"]={npcID=67977,phases={{phase=1,trigger={type="combat_start"},note="需踢龟壳打断狂暴石息"}},abilities={
 {spellID=133939,category="raid_damage",danger=3,type="cast",cd=46,note="狂暴石息，正面锥形需踢壳打断"},
 {spellID=134920,category="raid_damage",danger=3,type="instant",cd=28,note="地震践踏，全团AOE"},
 {spellID=136294,category="add",danger=2,type="instant",cd=21,note="托尔托斯之唤，召唤小怪"},
 {spellID=136685,category="add",danger=2,type="instant",cd=46,note="召唤蝙蝠",detectSpellID=136686},
 {spellID=133971,category="debuff",danger=2,type="instant",note="龟壳格挡，被踢开需重新定位"},
}}
HuaGuDuo.BossAbilities["墨格瑞拉"]={npcID=68065,phases={{phase=1,trigger={type="combat_start"},note="多头共用血条，需按元素头部分配输出"}},abilities={
 {spellID=139458,category="raid_damage",danger=3,type="cast",note="狂暴，全团AOE需减伤"},
 {spellID=137731,category="tank_buster",danger=3,type="instant",note="燃烧血肉，坦克叠层"},
 {spellID=139840,category="tank_buster",danger=3,type="instant",note="腐蚀护甲，坦克叠层需换坦"},
 {spellID=139993,category="debuff",danger=2,type="instant",note="扩散，点名需分散"},
}}
HuaGuDuo.BossAbilities["吉库恩"]={npcID=69712,phases={{phase=1,trigger={type="combat_start"},note="巢穴平台轮换，需上下传送"}},abilities={
 {spellID=134380,category="raid_damage",danger=3,type="instant",cd=60,note="飞羽，全团AOE需减伤"},
 {spellID=134370,category="movement",danger=2,type="cast",cd=90,note="下沉气流，被吹落需回位"},
 {spellID=134366,category="tank_buster",danger=2,type="instant",cd=24,note="利爪撕裂，坦克伤害"},
}}
HuaGuDuo.BossAbilities["被遗忘的杜鲁穆"]={npcID=68036,phases={{phase=1,trigger={type="combat_start"},note="需引导光束照出真身"}},abilities={
 {spellID=134626,category="debuff",danger=3,type="instant",cd=76,note="残留凝视，需引导光束"},
 {spellID=133597,category="debuff",danger=3,type="instant",cd=60,note="黑暗寄生虫，点名需远离"},
 {spellID=133798,category="raid_damage",danger=3,type="aura",cd=41,note="吸取生命，全团持续掉血"},
 {spellID=134169,category="movement",danger=3,type="aura",note="分解光束，需躲避旋转光束",burstBlock=15},
 {spellID=137747,category="tank_buster",danger=3,type="instant",cd=80,heroicOnly=true,note="湮灭，英雄模式坦克高伤"},
}}
HuaGuDuo.BossAbilities["普利莫迪乌斯"]={npcID=69017,phases={{phase=1,trigger={type="combat_start"},note="吸收变异池增益后输出"}},abilities={
 {spellID=136037,category="tank_buster",danger=3,type="instant",cd=18,note="原始打击，坦克伤害"},
 {spellID=136245,category="debuff",danger=2,type="aura",maxStacks=10,note="代谢加速，增益叠层"},
 {spellID=137000,category="movement",danger=3,type="instant",cd=12,note="粘稠恐魔，需击杀或躲避"},
 {spellID=136218,category="enrage",danger=2,type="aura",note="酸性棘刺，需停手/打断"},
 {spellID=136246,category="raid_damage",danger=3,type="aura",heroicOnly=true,note="喷发脓包，英雄模式高伤"},
}}
HuaGuDuo.BossAbilities["黑暗安尼姆斯"]={npcID={69427,69699,69700,69701},phases={{phase=1,trigger={type="combat_start"},note="需控制小型灵魂体数量，避免BOSS能量过快"}},abilities={
 {spellID=136954,category="raid_damage",danger=3,type="cast",note="灵魂之环，需快速击杀被点名目标"},
 {spellID=138644,category="enrage",danger=3,type="aura",cd=120,note="虹吸灵魂，能量满则灭团"},
 {spellID=138691,category="raid_damage",danger=3,type="instant",note="灵魂喷泉，大范围伤害"},
 {spellID=138763,category="interrupt",danger=3,type="cast",note="打断震击，必须打断"},
 {spellID=138729,category="enrage",danger=3,type="aura",note="能量全满，进入狂暴"},
 {spellID=138485,category="tank_buster",danger=3,type="instant",note="猩红之醒，大型灵魂体坦克伤害"},
}}
HuaGuDuo.BossAbilities["铁穹"]={npcID={68078,68079,68080,68081},phases={{phase=1,trigger={type="combat_start"},note="P1 四犬依次击杀"},{phase=2,trigger={type="yell"},note="P2 铁穹本体"}},abilities={
 {spellID=134926,category="tank_buster",danger=2,type="instant",cd=33,note="投掷长矛，坦克伤害"},
 {spellID=136192,category="raid_damage",danger=3,type="instant",cd=20,burstBlock=8,note="闪电风暴，需集中或分散避雷"},
 {spellID=77333,category="movement",danger=2,type="aura",cd=17,note="旋风，近战需躲避"},
 {spellID=136146,category="raid_damage",danger=3,type="cast",cd=20,note="重拳砸击，全团AOE需减伤"},
 {spellID=137221,category="raid_damage",danger=3,type="cast",note="熔岩过载，全团AOE"},
 {spellID=139181,category="movement",danger=2,type="cast",note="冰刺，地面伤害需躲",detectSpellID=139180},
}}
HuaGuDuo.BossAbilities["双子皇后"]={npcID={68905,68904},phases={{phase=1,trigger={type="combat_start"},note="P1 双后同场"},{phase=2,trigger={type="spell",spellID=137440},note="P2 分离阶段"},{phase=3,trigger={type="spell",spellID=137187},note="P3 合体，核能地狱火"}},abilities={
 {spellID=137408,category="tank_buster",danger=3,type="instant",cd=11,note="烈焰扇，正面锥形坦克伤害"},
 {spellID=137491,category="raid_damage",danger=3,type="cast",castTime=12,cd=50,burstBlock=12,note="核能地狱火，全团大伤害需减伤/躲避"},
 {spellID=137531,category="raid_damage",danger=3,type="instant",cd=34,note="潮汐之力，全团AOE"},
 {spellID=137404,category="raid_damage",danger=2,type="aura",note="太阳之泪，持续伤害"},
 {spellID=138306,category="add",danger=2,type="instant",note="天神之助，召唤助战单位"},
}}
HuaGuDuo.BossAbilities["雷神"]={npcID=68397,phases={{phase=1,trigger={type="combat_start"},note="P1 导体阶段，需按符文顺序处理"},{phase=2,trigger={type="yell"},note="P2 本体阶段"},{phase=3,trigger={type="yell"},note="P3 最终阶段，球状闪电"}},abilities={
 {spellID=134912,category="tank_buster",danger=3,type="instant",cd=40,note="斩首，坦克必须躲避/换坦"},
 {spellID=135095,category="raid_damage",danger=3,type="instant",cd=25,note="雷击，全团AOE需减伤"},
 {spellID=136478,category="tank_buster",danger=3,type="cast",cd=46,note="融合斩，坦克叠层"},
 {spellID=136850,category="tank_buster",danger=2,type="instant",cd=22,note="闪电鞭，正面锥形"},
 {spellID=136543,category="movement",danger=3,type="instant",cd=41,note="球状闪电，需击杀或躲避",detectSpellID=136620},
 {spellID=136889,category="raid_damage",danger=2,type="aura",cd=20,note="狂风，需持续移动"},
 {spellID=135991,category="add",danger=2,type="instant",note="扩散链，召唤小怪"},
 {spellID=139011,category="debuff",danger=3,type="cast",heroicOnly=true,note="统御之盔，英雄模式点名"},
 {spellID=135695,category="debuff",danger=2,type="instant",note="静电震击，需分散"},
}}
HuaGuDuo.BossAbilities["拉登"]={npcID=69473,phases={{phase=1,trigger={type="combat_start"},note="灵魂与生命两种充能交替"}},abilities={
 {spellID=138333,category="tank_buster",danger=3,type="instant",cd=35,note="凶残打击，坦克高额伤害"},
 {spellID=138288,category="debuff",danger=3,type="instant",note="不稳定灵魂，叠层需位移"},
 {spellID=138297,category="debuff",danger=3,type="instant",note="不稳定生命，会跳跃传染",detectSpellID=138308},
 {spellID=138339,category="add",danger=2,type="cast",cd=8,note="召唤爆裂潜伏者"},
 {spellID=138334,category="tank_buster",danger=3,type="instant",cd=10,note="致命打击，坦克高额伤害"},
 {spellID=138372,category="debuff",danger=2,type="instant",note="生命敏感，需注意站位"},
}}
-- ---- 围攻奥格瑞玛 ----
HuaGuDuo.BossAbilities["伊默瑞斯"]={npcID=71543,phases={{phase=1,trigger={type="combat_start"},note="P1 本体"},{phase=2,trigger={type="spell",spellID=143469},note="P2 分裂，需清理小软泥"}},abilities={
 {spellID=143436,category="tank_buster",danger=3,type="cast",castTime=10,cd=20.8,note="腐蚀冲击，正面锥形大伤害"},
 {spellID=143309,category="movement",danger=3,type="instant",cd=20.8,note="漩涡，需躲避地面旋涡"},
 {spellID=143574,category="debuff",danger=3,type="instant",cd=10,note="膨胀腐蚀，需驱散/远离"},
}}
HuaGuDuo.BossAbilities["堕落守护者"]={npcID={71475,71479,71480},phases={{phase=1,trigger={type="combat_start"},note="P1 三名守护者同场"},{phase="intermission",trigger={type="spell",spellID=143546},note="中场：黑暗冥想/痛苦印记"}},abilities={
 {spellID=144396,category="tank_buster",danger=3,type="instant",cd=7,note="复仇打击，坦克叠层"},
 {spellID=143019,category="movement",danger=3,type="cast",cd=18,note="腐化酒，地面AOE需躲避"},
 {spellID=143027,category="movement",danger=3,type="instant",cd=44,note="冲突，点名需分散",burstBlock=5},
 {spellID=143446,category="debuff",danger=3,type="cast",cd=14,note="剧毒，需驱散"},
 {spellID=143491,category="raid_damage",danger=3,type="cast",cd=29,note="灾难，全团AOE"},
 {spellID=143330,category="tank_buster",danger=2,type="instant",cd=23,note="凿击，坦克控制"},
 {spellID=143958,category="movement",danger=3,type="instant",cd=5,note="腐蚀冲击，地面伤害需移动"},
}}
HuaGuDuo.BossAbilities["诺鲁舍"]={npcID={71967,72276},phases={{phase=1,trigger={type="combat_start"},note="P1 本体，需进入内心世界试炼"},{phase=2,trigger={type="spell",spellID=146179},note="P2 腐蚀释放，需处理大怪"}},abilities={
 {spellID=145226,category="raid_damage",danger=3,type="cast",cd=25,note="盲目仇恨，全团AOE"},
 {spellID=144628,category="tank_buster",danger=3,type="instant",note="泰坦猛击，坦克高额伤害"},
 {spellID=144649,category="raid_damage",danger=2,type="instant",note="投掷腐蚀，点名伤害"},
 {spellID=144514,category="debuff",danger=3,type="aura",note="残留腐蚀，持续伤害"},
 {spellID=144482,category="movement",danger=3,type="cast",note="撕裂现实，地面伤害需躲避"},
 {spellID=145769,category="add",danger=3,type="instant",note="释放腐蚀，召唤大怪"},
 {spellID=144849,category="debuff",danger=2,type="aura",note="试炼，进入内心世界"},
}}
HuaGuDuo.BossAbilities["傲慢之煞"]={npcID=71734,phases={{phase=1,trigger={type="combat_start"},note="P1 本体，需控制傲慢值"}},abilities={
 {spellID=144400,category="raid_damage",danger=3,type="cast",cd=74,note="膨胀傲慢，全团AOE需减伤"},
 {spellID=144563,category="debuff",danger=3,type="instant",cd=43.6,note="囚禁，被困需队友解救"},
 {spellID=145215,category="debuff",danger=3,type="instant",cd=29,note="放逐，需驱散"},
 {spellID=144358,category="debuff",danger=2,type="instant",cd=11,note="受伤的傲慢，持续伤害"},
 {spellID=144911,category="movement",danger=3,type="instant",note="爆裂傲慢，需远离人群"},
 {spellID=146817,category="debuff",danger=2,type="aura",maxStacks=10,note="傲慢光环，叠层提高伤害"},
 {spellID=144379,category="add",danger=3,type="aura",note="大型傲慢之煞小怪"},
}}
HuaGuDuo.BossAbilities["加拉卡斯"]={npcID={72249,72358},phases={{phase=1,trigger={type="combat_start"},note="P1 塔防阶段，需护送并摧毁炮台"},{phase=2,trigger={type="yell"},note="P2 加拉卡斯落地"}},abilities={
 {spellID=147068,category="debuff",danger=2,type="aura",maxStacks=10,note="加拉卡斯之火，叠层持续伤害"},
}}
HuaGuDuo.BossAbilities["钢铁战车"]={npcID=71466,phases={{phase=1,trigger={type="combat_start"},note="P1 攻击模式"},{phase=2,trigger={type="spell",spellID=144498},note="P2 攻城模式，弹药耗尽后切换"}},abilities={
 {spellID=144459,category="debuff",danger=3,type="instant",cd=8,note="激光灼烧，坦克需减伤"},
 {spellID=144467,category="tank_buster",danger=3,type="instant",note="点燃护甲，坦克叠层"},
 {spellID=144485,category="raid_damage",danger=3,type="instant",cd=15,note="震荡脉冲，全团AOE需减伤"},
 {spellID=144498,category="movement",danger=3,type="cast",cd=10,note="爆炸焦油，地面需躲避"},
 {spellID=144296,category="tank_buster",danger=3,type="cast",note="钻头，坦克高额伤害"},
 {spellID=144673,category="movement",danger=3,type="instant",cd=30,note="爬行地雷，需打掉或躲避"},
 {spellID=144718,category="raid_damage",danger=3,type="aura",note="引爆序列，地雷爆炸全团伤害"},
}}
HuaGuDuo.BossAbilities["科克罗恩暗影萨满"]={npcID={71859,71858,71923,71921},phases={{phase=1,trigger={type="combat_start"},note="双萨满同场，需按土/水元素分别处理"}},abilities={
 {spellID=144090,category="tank_buster",danger=3,type="cast",note="污秽之流，正面锥形高伤"},
 {spellID=143973,category="movement",danger=2,type="instant",note="落灰，地面伤害需移动"},
}}
HuaGuDuo.BossAbilities["纳兹格林将军"]={npcID=71515,phases={{phase=1,trigger={type="combat_start"},note="P1 本体，随姿态切换改变增伤"}},abilities={
 {spellID=143494,category="tank_buster",danger=3,type="cast",cd=10,note="裂地重击，坦克高额伤害"},
 {spellID=143638,category="debuff",danger=3,type="instant",cd=15.5,note="碎骨，坦克需换坦/重点治疗"},
 {spellID=143872,category="movement",danger=3,type="instant",note="劫掠者，旋风斩需远离"},
 {spellID=143500,category="movement",danger=3,type="cast",note="英雄冲击波，需躲开正面"},
 {spellID=143589,category="enrage",danger=2,type="aura",note="战斗姿态，BOSS伤害提高",detectSpellID=143593},
}}
HuaGuDuo.BossAbilities["玛尔考洛克"]={npcID=71454,phases={{phase=1,trigger={type="combat_start"},note="P1 常规阶段"},{phase="rage",trigger={type="spell",spellID=142879},note="怒气阶段，BOSS增伤并需分散"}},abilities={
 {spellID=142826,category="tank_buster",danger=3,type="cast",cd=12,note="弧形猛击，坦克高额伤害"},
 {spellID=142842,category="raid_damage",danger=3,type="cast",cd=67.7,note="亚煞极之息，正面锥形大伤害"},
 {spellID=142851,category="movement",danger=3,type="instant",note="地震猛击，地面伤害需躲避"},
 {spellID=142986,category="raid_damage",danger=3,type="instant",cd=9,note="内爆能量，需分散/减伤"},
 {spellID=142913,category="debuff",danger=2,type="instant",note="位移能量，需吸收处理"},
 {spellID=143199,category="raid_damage",danger=3,type="cast",note="排出瘴气，怒气阶段结束伤害"},
}}
HuaGuDuo.BossAbilities["潘达利亚的战利品"]={npcID={73152,73720,71512},phases={{phase=1,trigger={type="combat_start"},note="两侧货箱分批开启，需分配输出"}},abilities={
 {spellID=146217,category="movement",danger=3,type="instant",note="酒桶投掷，落点需躲避"},
 {spellID=146815,category="add",danger=3,type="instant",note="不稳定火花，需优先击杀"},
 {spellID=142765,category="raid_damage",danger=2,type="cast",note="脉冲，范围伤害"},
 {spellID=149277,category="raid_damage",danger=3,type="instant",note="新星，死亡爆炸需远离"},
}}
HuaGuDuo.BossAbilities["索克"]={npcID=71529,phases={{phase=1,trigger={type="combat_start"},note="P1 蝙蝠与恐惧咆哮"},{phase=2,trigger={type="yell"},note="P2 冰/酸/灼息阶段，需换坦"}},abilities={
 {spellID=143428,category="tank_buster",danger=2,type="instant",note="尾击，坦克伤害"},
 {spellID=143426,category="raid_damage",danger=3,type="cast",note="恐惧咆哮，全团AOE需减伤"},
 {spellID=143780,category="tank_buster",danger=3,type="aura",note="酸息，坦克叠层"},
 {spellID=143773,category="debuff",danger=3,type="aura",note="冰息，攻击速度降低"},
 {spellID=143767,category="debuff",danger=3,type="aura",note="灼息，受到伤害提高"},
 {spellID=143766,category="debuff",danger=3,type="aura",note="恐慌，施法/移动加速"},
}}
HuaGuDuo.BossAbilities["攻城匠布莱克福兹"]={npcID=71504,phases={{phase=1,trigger={type="combat_start"},note="P1 传送带与小怪处理"}},abilities={
 {spellID=144208,category="movement",danger=3,type="cast",cd=16,note="天降杀机，落点需躲避"},
 {spellID=145444,category="raid_damage",danger=3,type="instant",cd=7,note="过载，全团AOE需分散"},
}}
HuaGuDuo.BossAbilities["卡拉克西英杰"]={npcID={71161,71157,71156,71155,71160,71154,71152,71158,71153},phases={{phase=1,trigger={type="combat_start"},note="九名英杰依次苏醒，需逐个击杀"}},abilities={
 {spellID=148677,category="tank_buster",danger=3,type="instant",cd=42,note="撕裂，坦克叠层"},
 {spellID=143974,category="tank_buster",danger=3,type="cast",cd=20,note="盾击，坦克高额伤害"},
 {spellID=143243,category="raid_damage",danger=3,type="cast",cd=49,note="速射，正面锥形"},
 {spellID=143701,category="movement",danger=3,type="instant",cd=11,note="旋风，近战需躲避"},
 {spellID=143339,category="debuff",danger=3,type="instant",note="注射，寄生虫需远离人群"},
 {spellID=143337,category="raid_damage",danger=3,type="cast",cd=23,note="变异，需打断或击杀"},
 {spellID=142671,category="debuff",danger=3,type="cast",note="催眠，需打断"},
 {spellID=142564,category="debuff",danger=3,type="cast",note="琥珀裹体，被困需打碎"},
 {spellID=142532,category="debuff",danger=2,type="aura",maxStacks=10,note="毒性注射（蓝），叠层伤害"},
 {spellID=142533,category="debuff",danger=2,type="aura",maxStacks=10,note="毒性注射（红），叠层伤害"},
 {spellID=142534,category="debuff",danger=2,type="aura",maxStacks=10,note="毒性注射（黄），叠层伤害"},
 {spellID=142232,category="movement",danger=3,type="instant",note="天降杀机，落点需躲避"},
}}
HuaGuDuo.BossAbilities["加尔鲁什·地狱咆哮"]={npcID=71865,phases={{phase=1,trigger={type="combat_start"},note="P1 本体与钢铁之星"},{phase="intermission_1",trigger={type="spell",spellID=144945},note="中场：亚煞极领域"},{phase=2,trigger={type="spell",spellID=145065},note="P2 腐蚀旋风"},{phase=3,trigger={type="spell",spellID=145647},note="P3 亚煞极领域"},{phase=4,trigger={type="spell",spellID=146984},note="P4 加尔鲁什领域，恶意与轰炸"}},abilities={
 {spellID=144758,category="movement",danger=3,type="instant",cd=8.5,note="亵渎，地面黑水需移动"},
 {spellID=144821,category="enrage",danger=2,type="instant",cd=22,note="战歌，BOSS增伤"},
 {spellID=144985,category="raid_damage",danger=3,type="aura",note="腐蚀旋风，全团AOE需分散"},
 {spellID=145065,category="debuff",danger=3,type="instant",cd=35,note="精神控制，需打断/击杀队友"},
 {spellID=144616,category="raid_damage",danger=3,type="cast",note="充能钢铁之星，需处理铁星"},
 {spellID=144653,category="movement",danger=3,type="instant",note="钢铁之星撞击，需躲避"},
 {spellID=147209,category="debuff",danger=3,type="instant",cd=30,note="恶意，点名需处理",phases={4}},
 {spellID=147126,category="movement",danger=2,type="instant",note="聚集检测，需分散站位"},
 {spellID=144584,category="raid_damage",danger=2,type="cast",note="闪电链，需分散"},
}}
-- ---- 熊猫人世界 BOSS ----
HuaGuDuo.BossAbilities["怒之煞"]={npcID=60491,abilities={
 {spellID=119622,category="debuff",danger=2,type="aura",maxStacks=10,note="怒气渐长，叠层提高伤害"},
 {spellID=119626,category="debuff",danger=3,type="instant",note="攻击性行为，精神控制"},
 {spellID=119488,category="raid_damage",danger=3,type="cast",note="释放怒火，全团AOE"},
 {spellID=119610,category="debuff",danger=2,type="instant",note="苦涩思想，需驱散"},
}}
HuaGuDuo.BossAbilities["萨利斯的战团"]={npcID=62346,abilities={
 {spellID=121600,category="raid_damage",danger=3,type="instant",cd=23,note="炮击，全团AOE"},
 {spellID=121787,category="raid_damage",danger=2,type="instant",cd=50,note="践踏，范围伤害"},
}}
HuaGuDuo.BossAbilities["斡尔多斯"]={npcID=72057,abilities={
 {spellID=144688,category="tank_buster",danger=3,type="instant",cd=10,note="熔岩碾压，坦克高额伤害"},
 {spellID=144689,category="debuff",danger=3,type="instant",cd=23,note="燃烧之魂，需远离人群"},
 {spellID=144695,category="raid_damage",danger=3,type="cast",cd=44,note="远古烈焰，全团AOE"},
}}

HuaGuDuo.BossAbilityIndex={}for _a,_b in pairs(HuaGuDuo.BossAbilities) do if _b.abilities then for _c,_d in ipairs(_b.abilities) do HuaGuDuo.BossAbilityIndex[_d.spellID]={bossName=_a,ability=_d,}if _d.detectSpellID then HuaGuDuo.BossAbilityIndex[_d.detectSpellID]={bossName=_a,ability=_d,} end end end end

-- ===== 2026-11-01 P0-2 辅助查询层 =====

--- 从单位 GUID 解析 npcID（返回 number，失败返回 nil）
--- 从单位解析 npcID（返回 number，失败返回 nil）
--- 优先 UnitCreatureID(直接返回十进制 npcID); 回退按 GUID 第6段十进制解析.
--- 旧代码 guid:sub(-12,-7) 必跨 '-' 分隔符 → tonumber 恒 nil → 全仓 boss 查询失效.
function HuaGuDuo.GetNpcID(unit)
    if not UnitExists(unit) then return nil end
    if UnitCreatureID then
        local id = UnitCreatureID(unit)
        if id and id > 0 then return id end
    end
    local guid = UnitGUID(unit)
    if not guid then return nil end
    -- 格式: Creature-0-xxxx-xxxx-xxxx-<npcID>-xxxx → 第6段(十进制)
    local n = 0
    for seg in guid:gmatch("[^%-]+") do
        n = n + 1
        if n == 6 then
            local id = tonumber(seg)
            if id and id > 0 then return id end
            break
        end
    end
    return nil
end

-- 建立 npcID -> boss 数据 反向索引（一次性）
local byNpcID = {}
for _, data in pairs(HuaGuDuo.BossAbilities) do
    if type(data) == "table" and data.npcID then
        --[2026-11-01 兼容 npcID 为单值或多 BOSS 表（如断钢者/诺森德猛兽）]
        if type(data.npcID) == "table" then
            for _, id in ipairs(data.npcID) do byNpcID[id] = data end
        else
            byNpcID[data.npcID] = data
        end
    end
end

function HuaGuDuo.GetBossByNpcID(npcID)
    return npcID and byNpcID[npcID] or nil
end

--- 当前目标是否处于爆发阻断窗口（只读判定）
-- 规则：目标 BOSS 的技能带 burstBlock 字段，且该技能正在被目标施放，
-- 或对应 aura 当前存在于玩家/目标身上 → 返回 true 及命中的 spellID。
function HuaGuDuo.IsBurstBlocked(unit)
    unit = unit or "target"
    local npcID = HuaGuDuo.GetNpcID(unit)
    local data = byNpcID[npcID]
    if not data or not data.abilities then return false end

    --[2026-11-01 本客户端 UnitCastingInfo 第8位=notInterruptible，第9位=castingSpellID（见 APL_CombatRogue 实测注释）]
    local _, _, _, _, _, _, _, _, castSpellID = UnitCastingInfo(unit)
    for _, ab in ipairs(data.abilities) do
        if ab.burstBlock and ab.spellID then
            if castSpellID == ab.spellID then
                return true, ab.spellID
            end
            if (HGD_getBuff("player", ab.spellID, "HELPFUL") or 0) > 0 then
                return true, ab.spellID
            end
        end
    end
    return false
end
