--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)


HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_AfflictionWarlock then return HuaGuDuo.APL_AfflictionWarlock end

local config = { autoBurst = true, smartAOE = true }
local HGDParam = { config = config }
local hgd_env = { config = config }
local Engine = HuaGuDuo.Engine

local function getAdaptiveAOEThreshold(base)
local haste = Engine.getHastePercent() or 0
local gearScore = Engine.getGearScore() or 0
local reduction = haste / 100 * 0.2
if gearScore > 250 then reduction = reduction + 0.1 end
return math.max(2, math.floor(base * (1 - reduction)))
end

local function getAdaptiveManaThreshold(base)
local gearScore = Engine.getGearScore() or 0
if gearScore > 250 then return base - 10 end
if gearScore > 225 then return base - 5 end
return base
end

local function getAdaptiveRefreshWindow()
local gearScore = Engine.getGearScore() or 0
if gearScore > 250 then return 6 end
if gearScore > 225 then return 5 end
return 4
end
--[2026-11-02] getAdaptiveRefreshWindow 已随痛苦诅咒门控重构弃用, 保留函数以免外部引用断链
local BurstMacroID = 9990000
local BurstMacro = "/cqs\\n"..HuaGuDuo.Engine.getBurstDynamicPart().."/cqs"
--[2026-11-04 清单对齐: 35%斩杀期重上腐蚀标志位(目标GUID变化或腐蚀消失时重置, 只重上一次)]
local executeCorrDone = false
local lastCorrGUID = nil

local ActionList = {
{ 47893, "spell", "邪甲术" },
{ 57946, "macro", "/cast 生命分流", GetSpellTexture("生命分流") },
{ 47841, "macro", "/cast 痛苦无常", GetSpellTexture("痛苦无常") },
{ 48181, "macro", "/cast 鬼影缠身", GetSpellTexture("鬼影缠身") },
{ 47864, "macro", "/cast 痛苦诅咒", GetSpellTexture("痛苦诅咒") },
{ 47813, "macro", "/cast 腐蚀术", GetSpellTexture("腐蚀术") },
{ 47855, "macro", "/cast [nochanneling] 吸取灵魂", GetSpellTexture("吸取灵魂") },
{ 47809, "macro", "/cast 暗影箭", GetSpellTexture("暗影箭") },
{ 47836, "macro", "/cast [@cursor] 腐蚀之种", GetSpellTexture("腐蚀之种") },
{ 691, "macro", "/cast 召唤地狱犬", GetSpellTexture("召唤地狱犬") },
{ BurstMacroID, "macro", BurstMacro, GetSpellTexture("鬼影缠身") },
{ 6603, "macro", "/targetenemy [dead][noharm]\\n/startattack" },
}

local function APLCallback()
local win = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
local GCD = HGD_getSpellCD(61304) or 0
--[2026-10-12 修复: 吸取灵魂(47855)为引导法术, 引导时长>GCD, 后段GCD空窗时APL继续推荐
-- 新技能打断吸取灵魂(斩杀回血场景). 加UnitCastingInfo+UnitChannelInfo回退锁GCD至引导结束]
local _castName, _, _, _, _endMs = UnitCastingInfo("player")
if not _castName and UnitChannelInfo then
_castName, _, _, _, _endMs = UnitChannelInfo("player")
end
if _castName ~= nil then
GCD = math.max((_endMs/1000 - GetTime()), GCD)
end
--[2026-11-22] 引导中DoT剩余判定基准: 上限2.5s(见rem注释), 其余场合与GCD一致
local remBasis = GCD
if UnitChannelInfo and UnitChannelInfo("player") then remBasis = math.min(GCD, 2.5) end
local isCombat = UnitAffectingCombat("player")
local manaPct = (UnitPower("player", 0) / UnitPowerMax("player", 0)) * 100
local hpPct = 100
if UnitExists("target") then
local chp = UnitHealth("target")
local mhp = UnitHealthMax("target")
if mhp > 0 then hpPct = math.floor((chp / mhp) * 1000) / 10 end
end
local targetDeadTime = HGD_getTargetDeadTime() or 999
local isBoss = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))

local function rem(id)
--[2026-11-22 引导期提前量上限] GCD 已被上面拉到引导结束(最长15s), 若直接用作DoT剩余的计算基准,
-- 所有剩余<15s的DoT都会判到期 → 每1.5s打断一次引导去刷新 → 吸取灵魂永远跑不完.
-- 引导中只对"即将到期(<2.5s)"的DoT提前补, 其余交给引导结束后的正常循环.
return math.max(0, (HGD_getDebuff("target", id, "HARMFUL|PLAYER") or 0) - remBasis)
end
local function cd(id)
return HGD_cdOf(id, GCD)
end
--[2026-10-14 修复rank失配: 痛苦无常47841(rank4,max=47843)/痛苦诅咒47866(DBC不存在,max=47864)/
-- 鬼影缠身47897(实为暗影烈焰,max=59164). 检测点改按名称(施放本就走按名宏, ActionList ID仅作内部key);
--[2026-11-03 更正: 上述ID错位已按客户端DBC修正为 鬼影缠身48181 / 痛苦诅咒47864 / 吸取灵魂47855,
-- 因为canUse()按ID校验是否已学, ID不存在或标错会被判定不可用→推荐被清空(卡技能)]
-- 名称CD不走HGD_getSpellCD(Engine.getSpellCD对字符串做<=0比较会报错), 用本地cdOf]
local function cdOf(name)
local start, duration = GetSpellCooldown(name)
if not start or start == 0 then return 0 end
return math.max(0, start + duration - GetTime())
end

local corr = rem(47813)
local ua = rem("痛苦无常")
local agony = rem("痛苦诅咒")
local haunt = rem("鬼影缠身")

if not isCombat or not UnitExists("target") or not UnitCanAttack("player", "target") or UnitIsDead("target") then
if (HGD_getBuff("player", 47893, "HELPFUL|PLAYER") or 0) < 300 then return 47893 end
if not isCombat and not IsMounted() and (not UnitExists("pet") or UnitIsDead("pet")) then return 691 end
--[2026-10-08 v0.2 Bug修复: 痛苦术脱战分流阈值从85%降到30%]
if manaPct <= getAdaptiveManaThreshold(30) then return 57946 end
--[2026-11-04 清单对齐: 脱战分流预灌——63321法强buff缺失且蓝量安全(>60%)时先分流一次拿快照buff]
if not isCombat and (HGD_getBuff("player", 63321, "HELPFUL|PLAYER") or 0) <= 0 and manaPct > 60 then return 57946 end
if not isCombat and manaPct > 85 then return 47809 end
return 6603
end

if HGDParam.config.autoBurst and isBoss and targetDeadTime > 20 and cd(BurstMacroID) <= win then
if HuaGuDuo.Engine.hasBurstReady({20599,20594,26297,20572,20554,33697,33702,28730},{10,13,14},{40211,40212,40093}) then return BurstMacroID end
end

--[2026-11-02 结构对齐参考痛苦APL: 鬼影(预读)>分流(63321buff)>腐蚀>无常(预读)>痛苦诅咒>斩杀吸取灵魂>暗影箭填充]
--[2026-11-02 分流血保护改读玩家HP: 旧代码误用目标hpPct(目标血量)做"分流加血保护", 语义错误]
local playerHpPct = 100
do
local php = UnitHealth("player")
local pmhp = UnitHealthMax("player")
if pmhp > 0 then playerHpPct = math.floor((php / pmhp) * 1000) / 10 end
end

--[2026-11-02 斩杀期DoT行不做引导抑制: DoT优先级高于吸取灵魂是参考结构——引导期间GCD锁(Oct-12)
-- 使rem()按"引导结束剩余"坍缩, 将在引导内到期的DoT自然浮现到推荐首位, 玩家/排队在引导尾段
-- 接住DoT刷新(打断引导补DoT是斩杀期正确打法); 若做成引导期推荐粘住吸取灵魂, 队列会在引导
-- 末尾无缝续接下一个引导, DoT永远抢不到执行权(模拟器180s实测: 斩杀期腐蚀/无常/诅咒全0)]
--[2026-11-03 缺蓝分流前置: 鬼影缠身单发耗12%法力, 原鬼影分支排分流之前——缺蓝时鬼影门恒真→
-- 每帧返回48181→点击全部power fizzle(模拟器实测连卡8次, 分流永远轮不到). 参考同为"先分流再补DoT"]
--[2026-11-02 生命分流: 对齐参考补63321雕文buff; 缺蓝分流去TTD门(斩杀期TTD<10恒真, 旧门挡死分流→
-- 斩杀期mana枯竭power fizzle×11实测), buff分流保留TTD门(目标将死不补40s雕文buff);
-- 缺蓝阈值15→20(15%窗口实测仅1帧, 2.5CPS玩家拍不到→错过→崩盘)]
if manaPct <= getAdaptiveManaThreshold(20) and playerHpPct > 30 then return 57946 end
--[2026-11-02 鬼影缠身: 剩余<读条(1.5s)预读刷新并提至第1优先级(原<=0才补且排第5, 180s仅3次)]
if haunt <= 1.5 + win and cdOf("鬼影缠身") <= win and HGD_canAfford(48181) then return 48181 end
if (HGD_getBuff("player", 63321, "HELPFUL|PLAYER") or 0) <= 2 and targetDeadTime > 10 and playerHpPct > 30 then return 57946 end
--[2026-11-04 清单对齐: 35%斩杀期(死亡拥抱线)重上腐蚀吃快照; 目标GUID变化或腐蚀消失时重置标志, 只重上一次防死循环]
local tgtGUID = UnitGUID("target")
if tgtGUID ~= lastCorrGUID then lastCorrGUID = tgtGUID executeCorrDone = false end
local corrActive = (HGD_getDebuff("target", 47813, "HARMFUL|PLAYER") or 0) > 0
if not corrActive then executeCorrDone = false end
if hpPct <= 35 and corrActive and not executeCorrDone and cd(47813) <= win and HGD_canAfford(47813) then executeCorrDone = true return 47813 end
if corr <= win and cd(47813) <= win and HGD_canAfford(47813) then return 47813 end
--[2026-11-02 痛苦无常: 剩余<读条(1.5s)预读(原<=win窗口过晚); 读条在飞时抑制本行——
-- 施法成功才刷新debuff, 读条期间旧debuff剩余仍≤阈值, 玩家在施法尾段排队窗口再点一次→
-- 第二发顶掉刚刷新的15s debuff(模拟器实测每循环双击, 每次夹4跳, 180s共剪裁28跳)]
if ua <= 1.5 + win and cdOf("痛苦无常") <= win and _castName ~= "痛苦无常" and HGD_canAfford(47841) then return 47841 end
--[2026-11-02 痛苦诅咒: TTD门24→10(单体木桩TTD常年<24致旧门永不放行, 180s仅1次)]
if agony <= win and targetDeadTime > 10 and cdOf("痛苦诅咒") <= win and HGD_canAfford(47864) then return 47864 end

--[2026-11-02 斩杀填充: 目标<25%以吸取灵魂替代暗影箭(位于DoT行之下, 引导间隙由上方DoT行接管)]
if hpPct < 25 and cd(47855) <= win and HGD_canAfford(47855) then return 47855 end

--[2026-11-24 修复夜幕ID错用: 夜幕触发的是"暗影冥思"(Shadow Trance), 客户端ID=17941.
-- 旧值18093在客户端数据挖掘表与现有参考实现中都不存在,
-- 导致 nightfall 恒假, 瞬发暗影箭/腐蚀之种分支从未生效.]
local nightfall = (HGD_getBuff("player", 17941, "HELPFUL|PLAYER") or 0) > 0
if nightfall and config.smartAOE and Engine.getAOECount() >= getAdaptiveAOEThreshold(2) and cd(47836) <= win and HGD_canAfford(47836) then return 47836 end
if nightfall and cd(47809) <= win and HGD_canAfford(47809) then return 47809 end
--[2026-11-02 腐蚀之种: 仅智能AOE(≥3目标)启用; 原无CD门恒真致其抢占单体填充位, 暗影箭成死代码(180s 0次)]
if config.smartAOE and Engine.getAOECount() >= getAdaptiveAOEThreshold(3) and cd(47836) <= win and HGD_canAfford(47836) then return 47836 end

if cd(47809) <= win and HGD_canAfford(47809) then return 47809 end
--[2026-11-03 P1 资源兜底: 所有伤害技能均因法力不足被跳过时, 落回生命分流回蓝而非6603空转
-- (6603行是/targetenemy, BOSS战目标存活时恒为macro-nothing fizzle). HP门限20%: 低于此值
-- 分流可能致死, 宁可不施法也不冒死]
if playerHpPct > 20 then return 57946 end
return 6603
end

HuaGuDuo.APL_AfflictionWarlock = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback,
Name = "痛苦术士",
config = config,
Specials = { {BurstMacroID, "爆发(饰品/药水)", "auto"} },
}
HuaGuDuo.APL_AfflictionWarlock.key = "WARLOCK:AFFLICTION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARLOCK = HuaGuDuo.APLs.WARLOCK or {}
HuaGuDuo.APLs.WARLOCK.AFFLICTION = HuaGuDuo.APL_AfflictionWarlock
return HuaGuDuo.APL_AfflictionWarlock
