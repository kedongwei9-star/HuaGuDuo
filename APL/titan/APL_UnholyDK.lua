--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)
--[A6 2026-12-30 数据审计: CLEU 取参统一走兼容层(HuaGuDuo.Compat.CombatLog)。
--直调 CombatLogGetCurrentEventInfo 在该端没有这个全局、或战斗日志 CVar 被关掉时会抛
--"attempt to call a nil value", 整个 CLEU 回调(挥砍计时/触发统计)随之失效, 其它事件分支也一起停;
--兼容层缺失时返回 nil, 下面各分支的 subEvent 判定会自然早退, 不报错、不伪造数据.]
local Compat = HuaGuDuo.Compat
local function CLEU()
	if Compat and Compat.CombatLog then return Compat.CombatLog() end
end
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
if HuaGuDuo.APL_UnholyDK then return HuaGuDuo.APL_UnholyDK end
local config = { autoBossBurst=true,pestilenceTargets=2,useDeathCoil=true,useGlovesAuto=true,usePestilence=true,useSpeedPotion=true,autoInterrupt=true }
local hgd_env = { config = config }
local HGDParam = hgd_env

local function getAdaptiveAOEThreshold(base)
    local haste = Engine.getHastePercent() or 0
    local gearScore = Engine.getGearScore() or 0
    local reduction = haste / 100 * 0.2
    if gearScore > 250 then reduction = reduction + 0.1 end
    return math.max(1, math.floor(base * (1 - reduction)))
end

local function getAdaptiveResourceThreshold(base)
    local gearScore = Engine.getGearScore() or 0
    if gearScore > 250 then return base - 10 end
    if gearScore > 225 then return base - 5 end
    return base
end

local S = {
IC = 49909,
PS = 49921,
BS = 49930,
SS = 55271,
BB = 49941,
DN = 49938,
DC = 49895,
HN = 57623,
GA = 49206,
EW = 47568,
AR = 42650,
BSH = 49222,
BT = 45529,
GF = 63560,
PE = 50842,
BP = 48266,
FP = 48263,
UP = 48265,
RD = 46584,
STR = 47476,
--[2026-11-01 校准: 补心灵冰冻(10sCD短打断; 原仅有绞袭2min长CD)]
MF = 47528,
CI = 45524,
GLOVES = -112,
IC_DEBUFF = 55095
}

local _flexBlood = { [S.BP] = true, [S.BS] = true, [S.BB] = true, [S.PE] = true, [S.STR] = true }

local _flexUnholy = { [S.UP] = true, [S.PS] = true, [S.GF] = true, [S.BSH] = true }

local _flexFrost = { [S.IC] = true, [S.CI] = true }

local phase = "idle"
local oStep, nRound, nSub
local _isBoss, _roundAOE, _armyReplace, _openerTable, _startRound
local _openerStartAt
local _stepAt, _stepAtIdx
local _isFilling
local _lastSID, _lastST
local _expectedID, _expectedName
local _hasImprovedUP

--[2026-11-04 技能自动释放开关: 本专精是唯一的事件驱动状态机(opener按oStep推进/循环按nSub推进,
-- 靠SPELL_CAST_SUCCESS前进). 被用户关闭的技能永远不会被施放→对应步骤永远推进不了, 旧实现会在该步
-- 无限等待填充, 表现为开场/循环卡死. 这里读取Executor求值期下发的屏蔽集, 命中即跳过该步推进]
local function IsOff(id)
local m = HGD_castOffMask
if not m or not id then return false end
return m[tonumber(id)] == true
end

local function IsCD(spellID)
return (math.max(0, HGD_getSpellCD(spellID)-HGD_getSpellCD(61304)) >= 1)
end

local function GetRP()
return UnitPower("player", 6) or 0
end

local function PestInfo()

return math.max(0, Engine.getAOECount() - 1)
end

local function IsGlovesReady()
--[2026-11-16 修复死分支: Engine.getRange 最细档为10(9.9码), <=5恒假 → 手套填充永不触发.
-- 取最近档<=10(真实生效范围), 与其它专精的近距离判定口径一致]
return _isBoss and HGDParam.config.useGlovesAuto and (HGD_getItemCD(10) == 0) and Engine.getRange("target") <= 10
end

local function mks(s, i, r)
return { spell = s, id = i, r = r }
end

local OP_BOSS = {
mks("冰冷触摸", S.IC, "起1"),
mks("暗影打击", S.PS, "起2"),
mks("食尸鬼狂乱", S.GF, "起3"),
mks("鲜血打击", S.BS, "起4"),
mks("活力分流", S.BT, "起5"),
mks("天灾打击", S.SS, "起6"),
mks("鲜血打击", S.BS, "起7"),
mks("寒冬号角", S.HN, "起8"),
mks("召唤石像鬼", S.GA, "天鬼"),
mks("符文武器增效", S.EW, "符武"),
mks("枯萎凋零", S.DN, "凋零"),
mks("亡者大军", S.AR, "大军"),
mks("冰冷触摸", S.IC, "过1"),
mks("暗影打击", S.PS, "过2"),
mks("鲜血打击", S.BS, "过3"),
mks("枯萎凋零", S.DN, "过4"),
mks("天灾打击", S.SS, "过5"),
mks("血液沸腾", S.BB, "过6"),
mks("冰冷触摸", S.IC, "过7"),
mks("暗影打击", S.PS, "过8"),
mks("鲜血打击", S.BS, "过9"),
mks("枯萎凋零", S.DN, "过10"),
mks("天灾打击", S.SS, "过11"),
mks("鲜血灵气", S.BP, "切红脸"),
}
local OP_BOSS_AOE = {
mks("冰冷触摸", S.IC, "起1A"),
mks("暗影打击", S.PS, "起2A"),
mks("食尸鬼狂乱", S.GF, "起3A"),
mks("传染", S.PE, "起4A"),
mks("活力分流", S.BT, "起5A"),
mks("天灾打击", S.SS, "起6A"),
mks("鲜血打击", S.BS, "起7A"),
mks("寒冬号角", S.HN, "起8A"),
mks("召唤石像鬼", S.GA, "天鬼A"),
mks("符文武器增效", S.EW, "符武A"),
mks("枯萎凋零", S.DN, "凋零A"),
mks("亡者大军", S.AR, "大军A"),
mks("冰冷触摸", S.IC, "过1A"),
mks("暗影打击", S.PS, "过2A"),
mks("鲜血打击", S.BS, "过3A"),
mks("枯萎凋零", S.DN, "过4A"),
mks("天灾打击", S.SS, "过5A"),
mks("传染", S.PE, "过6A"),
mks("冰冷触摸", S.IC, "过7A"),
mks("暗影打击", S.PS, "过8A"),
mks("鲜血打击", S.BS, "过9A"),
mks("枯萎凋零", S.DN, "过10A"),
mks("天灾打击", S.SS, "过11A"),
mks("鲜血灵气", S.BP, "切红脸A"),
}
local OP_NONBOSS = {
mks("冰冷触摸", S.IC, "无爆1"),
mks("暗影打击", S.PS, "无爆2"),
mks("鲜血打击", S.BS, "无爆3"),
mks("枯萎凋零", S.DN, "无爆4"),
mks("天灾打击", S.SS, "无爆5"),
mks("鲜血打击", S.BS, "无爆6"),
}
local OP_NONBOSS_AOE = {
mks("冰冷触摸", S.IC, "无爆1A"),
mks("暗影打击", S.PS, "无爆2A"),
mks("传染", S.PE, "无爆3A"),
mks("枯萎凋零", S.DN, "无爆4A"),
mks("天灾打击", S.SS, "无爆5A"),
mks("鲜血打击", S.BS, "无爆6A"),
}
local OP_NOBURST = {
mks("冰冷触摸", S.IC, "蓄1"),
mks("暗影打击", S.PS, "蓄2"),
mks("食尸鬼狂乱", S.GF, "蓄3"),
mks("鲜血打击", S.BS, "蓄4"),
mks("活力分流", S.BT, "蓄5"),
mks("天灾打击", S.SS, "蓄6"),
mks("鲜血打击", S.BS, "蓄7"),
mks("寒冬号角", S.HN, "蓄8"),
mks("凋零缠绕", S.DC, "蓄9"),
mks("枯萎凋零", S.DN, "蓄10"),
}
local OP_NOBURST_AOE = {
mks("冰冷触摸", S.IC, "蓄1A"),
mks("暗影打击", S.PS, "蓄2A"),
mks("食尸鬼狂乱", S.GF, "蓄3A"),
mks("传染", S.PE, "蓄4A"),
mks("活力分流", S.BT, "蓄5A"),
mks("天灾打击", S.SS, "蓄6A"),
mks("鲜血打击", S.BS, "蓄7A"),
mks("寒冬号角", S.HN, "蓄8A"),
mks("凋零缠绕", S.DC, "蓄9A"),
mks("枯萎凋零", S.DN, "蓄10A"),
}
local N1 = {
mks("冰冷触摸", S.IC, "R1-1"),
mks("暗影打击", S.PS, "R1-2"),
mks("鲜血打击", S.BS, "R1-3"),
mks("枯萎凋零", S.DN, "R1-4"),
mks("天灾打击", S.SS, "R1-5"),
mks("血液沸腾", S.BB, "R1-6"),
}
local N2 = {
mks("冰冷触摸", S.IC, "R2-1"),
mks("暗影打击", S.PS, "R2-2"),
mks("鲜血打击", S.BS, "R2-3"),
mks("枯萎凋零", S.DN, "R2-4"),
}
local N3 = {
mks("冰冷触摸", S.IC, "R3-1"),
mks("暗影打击", S.PS, "R3-2"),
mks("血液沸腾", S.BB, "R3-3"),
mks("天灾打击", S.SS, "R3-4"),
mks("鲜血打击", S.BS, "R3-5"),
mks("枯萎凋零", S.DN, "R3-6"),
}
local N4 = {
mks("冰冷触摸", S.IC, "R4-1"),
mks("暗影打击", S.PS, "R4-2"),
mks("血液沸腾", S.BB, "R4-3"),
mks("冰冷触摸", S.IC, "R4-4"),
mks("食尸鬼狂乱", S.GF, "R4-5"),
mks("鲜血打击", S.BS, "R4-6"),
mks("枯萎凋零", S.DN, "R4-7"),
mks("天灾打击", S.SS, "R4-8"),
mks("血液沸腾", S.BB, "R4-9"),
}
local NA1 = {
mks("冰冷触摸", S.IC, "RA1-1"),
mks("暗影打击", S.PS, "RA1-2"),
mks("传染", S.PE, "RA1-3"),
mks("枯萎凋零", S.DN, "RA1-4"),
mks("天灾打击", S.SS, "RA1-5"),
mks("鲜血打击", S.BS, "RA1-6"),
}
local NA2 = {
mks("冰冷触摸", S.IC, "RA2-1"),
mks("暗影打击", S.PS, "RA2-2"),
mks("传染", S.PE, "RA2-3"),
mks("枯萎凋零", S.DN, "RA2-4"),
}
local NA3 = {
mks("冰冷触摸", S.IC, "RA3-1"),
mks("暗影打击", S.PS, "RA3-2"),
mks("鲜血打击", S.BS, "RA3-3"),
mks("天灾打击", S.SS, "RA3-4"),
mks("传染", S.PE, "RA3-5"),
mks("枯萎凋零", S.DN, "RA3-6"),
}
local NA4 = {
mks("冰冷触摸", S.IC, "RA4-1"),
mks("暗影打击", S.PS, "RA4-2"),
mks("鲜血打击", S.BS, "RA4-3"),
mks("冰冷触摸", S.IC, "RA4-4"),
mks("食尸鬼狂乱", S.GF, "RA4-5"),
mks("传染", S.PE, "RA4-6"),
mks("枯萎凋零", S.DN, "RA4-7"),
mks("天灾打击", S.SS, "RA4-8"),
mks("鲜血打击", S.BS, "RA4-9"),
}
local N_ROUNDS = { N1, N2, N3, N4 }
local NA_ROUNDS = { NA1, NA2, NA3, NA4 }

local function EnterCombat()
phase = "opener"
oStep = 1
nRound, nSub = 1, 1
_openerStartAt = GetTime()
_stepAt, _stepAtIdx = nil, nil
_isFilling, _expectedID, _expectedName = nil,nil,nil
_armyReplace = nil
_lastSID, _lastST = nil, 0
_roundAOE = nil
_isBoss = HuaGuDuo.Engine.inEncounter() or (IsResting() and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
_hasImprovedUP = IsPlayerSpell(50392)
local useAOE = HGDParam.config.usePestilence and PestInfo() >= getAdaptiveAOEThreshold(HGDParam.config.pestilenceTargets or 1)
if _isBoss then
if HGDParam.config.autoBossBurst then
_openerTable = useAOE and OP_BOSS_AOE or OP_BOSS
_startRound = 1
else
_openerTable = useAOE and OP_NOBURST_AOE or OP_NOBURST
_startRound = 3
end
else
_openerTable = useAOE and OP_NONBOSS_AOE or OP_NONBOSS
_startRound = 2
end
end

local function LeaveCombat()
phase = "idle"
_lastSID, _lastST = nil, 0
_expectedID, _expectedName = nil,nil
end

local function OnCastSuccess(spellName, spellID)
if phase == "idle" then
return
end
if _isFilling then
return
end
if _lastSID == spellID and _lastST and GetTime() - _lastST < 0.5 then
return
end
_lastSID, _lastST = spellID, GetTime()
if _expectedID and spellID and spellID ~= _expectedID then
local en = _expectedName or (_expectedID and GetSpellInfo(_expectedID))

local sameGroup = (_flexBlood[_expectedID] and _flexBlood[spellID])
or (_flexUnholy[_expectedID] and _flexUnholy[spellID])
or (_flexFrost[_expectedID] and _flexFrost[spellID])
if not sameGroup and (not spellName or spellName ~= en) then
return
end
end
if phase == "opener" then
if _armyReplace then
_armyReplace = _armyReplace + 1
else
oStep = oStep + 1
end
else
nSub = nSub + 1
end
end

local function OnCLEU()
local _, sub, _, srcG, _, _, _, dstG, _, _, _, sID, sName, _, miss = CLEU()
if sub == "SPELL_CAST_SUCCESS" and srcG == UnitGUID("player") then
OnCastSuccess(sName, sID)
end
if sub == "SPELL_MISSED" or sub == "SWING_MISSED" then
if srcG == UnitGUID("player") and dstG ~= UnitGUID("player") then
if
type(sName) ~= "string"
or sName == "枯萎凋零"
or sName == "血液沸腾"
or sName:find("^浸血")
then
return
end
if miss == "MISS" or miss == "DODGE" or miss == "PARRY" or miss == "RESIST" then
if phase == "opener" and oStep > 1 then
oStep = oStep - 1
end
if phase == "normal" and not _isFilling and nSub > 1 then
nSub = nSub - 1
end
end
end
end
end

local Manager = CreateFrame("Frame", "HuaGuDuo_UnholyDK_Manager", UIParent)
--[2026-10-08 v2.0 Bug修复: 恢复COMBAT_LOG_EVENT_UNFILTERED事件]
Manager:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
Manager:RegisterEvent("PLAYER_REGEN_ENABLED")
Manager:RegisterEvent("PLAYER_REGEN_DISABLED")
Manager:SetScript("OnEvent", function(_, ev)
if ev == "COMBAT_LOG_EVENT_UNFILTERED" then
OnCLEU()
elseif ev == "PLAYER_REGEN_DISABLED" then
EnterCombat()
elseif ev == "PLAYER_REGEN_ENABLED" then
LeaveCombat()
end
end)

local function GetFiller()
if HGDParam.config.useDeathCoil and GetRP() >= getAdaptiveResourceThreshold(55) and not IsCD(S.DC) then
return { spell = "凋零缠绕", id = S.DC, r = "空窗-缠绕" }
end
if GetRP() < 90 and not IsCD(S.HN) then
return { spell = "寒冬号角", id = S.HN, r = "空窗-号角" }
end
if IsGlovesReady() then
return { spell = "加速手套", id = S.GLOVES, r = "空窗-手套" }
end
return { spell = "等待", id = nil, r = "空窗-等待" }
end

local function GetNormal()
--[2026-11-04 防死循环: 若用户把本专精循环里的技能关得只剩跳过(4轮24步全被跳过),
-- 旧的 while true 会无限遍历(每帧空转, 表现为卡死). 超过一轮总步数即退出并交给填充,
-- 填充本身只会返回凋零缠绕/号角/手套/等待, 保证函数一定返回]
local _loopGuard = 0
while true do
_loopGuard = _loopGuard + 1
if _loopGuard > 40 then
_isFilling = true
local f = GetFiller()
_isFilling = false
return f
end
if nSub == 1 then
if _isBoss and HGDParam.config.autoBossBurst and not IsCD(S.GA) and GetRP() >= getAdaptiveResourceThreshold(60) then
_expectedID = S.GA
_expectedName = "召唤石像鬼"
return { spell = "召唤石像鬼", id = S.GA, r = "战斗中天鬼" }
end
local pestCount = PestInfo()
local pestTargets = HGDParam.config.pestilenceTargets or 1
_roundAOE = HGDParam.config.usePestilence and pestCount >= getAdaptiveAOEThreshold(pestTargets)
end

local rounds = _roundAOE and NA_ROUNDS or N_ROUNDS
local round = rounds[nRound]
local step = round and round[nSub]
if not step then
nRound = nRound % 4 + 1
nSub = 1
elseif step.id and IsOff(step.id) then
--[2026-11-04 技能自动释放开关: 本步技能已被用户关闭, 直接跳过推进(否则会永远等这一步施放)]
nSub = nSub + 1
elseif step.id == S.GF and not _isBoss then
_expectedID = S.PS
_expectedName = "暗影打击"
return { spell = "暗影打击", id = S.PS, r = step.r }
elseif step.id and IsCD(step.id) then
_isFilling = true
local f = GetFiller()
_isFilling = false
if f and f.id then return f end
_expectedID = step.id
_expectedName = step.spell
return f
elseif step.id ~= S.DC and HGDParam.config.useDeathCoil and GetRP() >= getAdaptiveResourceThreshold(100) and not IsCD(S.DC) then
_isFilling = true
return { spell = "凋零缠绕", id = S.DC, r = "泄能" }
elseif not _isFilling and IsGlovesReady() and (step.id == S.SS or step.id == S.DN) then
_expectedID = S.GLOVES
_expectedName = "加速手套"
return { spell = "加速手套", id = S.GLOVES, r = "循环手套" }

elseif step.id == S.PE and PestInfo() < getAdaptiveAOEThreshold(HGDParam.config.pestilenceTargets or 1) then
_expectedID = S.BS
_expectedName = "鲜血打击"
_isFilling = false
return { spell = "鲜血打击", id = S.BS, r = "AOE退回" }
else
_expectedID = step.id
_expectedName = step.spell
_isFilling = false
return step
end
end
end

local function GetOpener()
while true do
--[2026-11-04 单步停滞熔断: opener是事件驱动状态机, 某一步若因技能被用户关闭/目标debuff未出现/
-- 资源始终不足而无法推进, 旧实现会无限停在该步的填充里(表现为开场卡死).
-- 注意必须按"单步停留时长"判定而不是"整场总时长": 正常OP_BOSS有24步(约30~40秒),
-- 用整场20秒会把正常开场后半段直接砍断. 单步8秒远大于正常一步耗时(1.5~3秒), 不误伤正常流程]
--[2026-11-04 补充: 熔断只在"本专精确有技能被关闭"时启用(此时Executor已下发屏蔽集).
-- 无技能关闭时完全不介入——正常开场等符文能量攒够天鬼(60符能)可能超过8秒, 无条件熔断会误跳过爆发]
local _masked = HGD_castOffMask
if _masked then
if _stepAtIdx ~= oStep then
_stepAtIdx = oStep
_stepAt = GetTime()
elseif _stepAt and (GetTime() - _stepAt) > 8 then
oStep = oStep + 1
_stepAtIdx = oStep
_stepAt = GetTime()
end
if _openerStartAt and (GetTime() - _openerStartAt) > 60 then
phase = "normal"
nRound = _startRound
nSub = 1
return GetNormal()
end
end
if oStep == 1 and (UnitExists("target") and ((HGD_getDebuff("target", S.IC_DEBUFF, "HARMFUL|PLAYER") or 0) > 0)) then
oStep = 2
end
if oStep == 8 and HGD_getSpellCD(S.HN) > 1 and GetRP() >= getAdaptiveResourceThreshold(60) then
oStep = 9
end
if _isBoss then
if _armyReplace then
local repl = {
{ spell = "冰冷触摸", id = S.IC, r = "代大军1" },
{ spell = "暗影打击", id = S.PS, r = "代大军2" },
{ spell = "鲜血打击", id = S.BS, r = "代大军3" },
}
--[2026-11-04 技能自动释放开关: 替换步技能已被关闭时直接剥离, 否则会一直推被关技能/卡在填充]
while _armyReplace <= 3 and repl[_armyReplace] and repl[_armyReplace].id and IsOff(repl[_armyReplace].id) do
_armyReplace = _armyReplace + 1
end
if _armyReplace <= 3 then
local r = repl[_armyReplace]
if r.id and IsCD(r.id) then
_isFilling = true
local f = GetFiller()
_isFilling = false
if f and f.id then return f end
_expectedID = r.id
_expectedName = r.spell
return f
end
_expectedID = r.id
_expectedName = r.spell
_isFilling = false
return r
end
_armyReplace = nil
oStep = 13
end
if oStep == 9 and IsCD(S.GA) then
oStep = 10
end
if oStep == 10 and IsCD(S.EW) then
if IsCD(S.AR) then
oStep = 16
else
oStep = 12
end
end
if oStep == 12 and IsCD(S.AR) then
_armyReplace = 1
end
end

local step = _openerTable[oStep]
--[2026-11-04 技能自动释放开关: 该步技能已被用户关闭→连续剥离到下一个未关闭的步骤
-- (被关闭技能永远不会施放, 不剥离则oStep永不推进, 开场会无限停在该步的填充里)]
local _skipGuard = 0
while step and step.id and IsOff(step.id) and _skipGuard < 40 do
oStep = oStep + 1
step = _openerTable[oStep]
_skipGuard = _skipGuard + 1
end
if not step then
phase = "normal"
nRound = _startRound
nSub = 1
return GetNormal()
end
if step.id == S.DN and IsCD(S.DN) then
_isFilling = true
local f = GetFiller()
_isFilling = false
if f and f.id then return f end
_expectedID = S.DN
_expectedName = "枯萎凋零"
return f
end
if step.id == S.BT and IsCD(S.BT) then
oStep = oStep + 1
_isFilling = false
end
if step.id == S.BP then

if _hasImprovedUP or GetShapeshiftForm() == 1 then
step = { spell = "鲜血打击", id = S.BS, r = "已红脸" }
end
end
if step.id ~= S.DC and HGDParam.config.useDeathCoil and GetRP() >= getAdaptiveResourceThreshold(100) and not IsCD(S.DC) then
_isFilling = true
return { spell = "凋零缠绕", id = S.DC, r = "泄能" }
end
_expectedID = step.id
_expectedName = step.spell
_isFilling = false
return step
end
end
--[2026-11-01 校准: 目标可打断判定(施法/引导且非免疫打断)]
local function TargetIsCasting()
local name, _, _, _, _, _, _, notInterruptible = UnitCastingInfo("target")
if name and not notInterruptible then return true end
local channelName, _, _, _, _, _, notInterruptible2 = UnitChannelInfo("target")
if channelName and not notInterruptible2 then return true end
return false
end

local function APLCallback()
if phase == "idle"then
if (not UnitExists("pet")) and (HGD_getSpellCD(S.RD) <= 0) then
return S.RD
end
if HGD_getSpellCD(S.GA) < 10 and GetShapeshiftForm() ~= 3 then
return S.UP
end
if HGD_getSpellCD(S.BSH) <= 0 and (HGD_getBuff("player", S.BSH, "HELPFUL") or 0) <= 60 then
return S.BSH
end
if not UnitExists("target") or UnitIsDeadOrGhost("target")
or (UnitExists("target") and ((HGD_getDebuff("target", S.IC_DEBUFF, "HARMFUL|PLAYER") or 0) <= 4)) then
return S.IC
end
return 6603
end

if HGDParam.config.autoInterrupt and (HGD_getSpellCD(S.MF) or 999) <= 0 and TargetIsCasting() then return S.MF end

--[Execute phase: target < 20% HP - prioritize damage abilities]
local targetHPPercent = 100
if UnitHealth and UnitHealthMax then
local hp = UnitHealth("target")
local hpMax = UnitHealthMax("target")
if hpMax and hpMax > 0 then targetHPPercent = hp / hpMax * 100 end
end
if targetHPPercent <= 20 and UnitAffectingCombat("player") then
--[2026-11-22 斩杀期补全] 原实现只放 凋零缠绕/天灾打击/血液沸腾, 完全跳过双病与鲜血打击:
-- 1) 断病时天灾打击失去按疾病数加成, 且冰疫/血疫DoT全丢(斩杀期新增目标尤其致命);
-- 2) 单目标下血液沸腾(DPET≈256)远弱于鲜血打击(武器伤害+按疾病加成), 仅多目标才该用.
-- 补: 断病补病 → 泄能够用 → 天灾打击 → 单目标鲜血打击/多目标血液沸腾, 都不可用时回落到正常循环.
local ffDur = (HGD_getDebuff("target", 55095, "HARMFUL|PLAYER") or 0)
local bpDur = (HGD_getDebuff("target", 55078, "HARMFUL|PLAYER") or 0)
if ffDur <= 1 and not IsCD(S.IC) then
return S.IC
end
if bpDur <= 1 and not IsCD(S.PS) then
return S.PS
end
--[2026-11-22] 长斩杀阶段(>3分钟)里石像鬼CD会转好, 原实现整段斩杀期都不会再召唤 → 补回(与正常循环nSub==1同条件)
if _isBoss and HGDParam.config.autoBossBurst and not IsCD(S.GA) and GetRP() >= getAdaptiveResourceThreshold(60) then
return S.GA
end
if HGDParam.config.useDeathCoil and GetRP() >= getAdaptiveResourceThreshold(40) and not IsCD(S.DC) then
return S.DC
end
if not IsCD(S.SS) then
return S.SS
end
if PestInfo() >= getAdaptiveAOEThreshold(HGDParam.config.pestilenceTargets or 1) then
if not IsCD(S.BB) then
return S.BB
end
elseif not IsCD(S.BS) then
return S.BS
end
end

local a = (phase == "opener") and GetOpener() or GetNormal()
if a and a.id then
return a.id
end
return 6603
end

--[2026-11-22 修复: 邪DK 缺失符文打击] 真实机制: 符文打击为"下一次挥砍附加", 不占GCD,
-- 伤害/符能高于凋零缠绕 → 挂到技能宏末尾, 与主技能同时发生(血/冰DK同口径).
local RS_SUFFIX = "\\n/cast !符文打击"
local ActionList = { { 6603, "macro", "/startattack\\n/cast [nopet] 亡者复生\\n/petattack [combat]" .. RS_SUFFIX } }
for _, id in ipairs({ S.IC, S.PS, S.BS, S.SS, S.BB, S.DN, S.DC, S.HN, S.GA, S.EW, S.AR, S.BSH, S.BT, S.GF, S.PE, S.BP, S.UP, S.MF }) do
local n = GetSpellInfo(id)
if n then
if id == S.DN then
table.insert(ActionList, { id, "macro", "/cast [@player,nochanneling] 枯萎凋零" .. RS_SUFFIX, GetSpellTexture("枯萎凋零") })
elseif id == S.GA then
table.insert(ActionList, { id, "macro",
"/cqs\\n/cast 石像形态(种族特长)\\n/cast 血性狂怒(种族特长)\\n/use 13\\n/use 14\\n/cast 召唤石像鬼",
GetSpellTexture("召唤石像鬼") })
elseif id == S.AR then
local ARMacro = "/cqs\\n/cast 狮心(种族特长)\\n/cast 狂暴(种族特长)"
if HGDParam.config.useGlovesAuto then ARMacro = ARMacro .. "\\n/use 10" end
if HGDParam.config.useSpeedPotion then ARMacro = ARMacro .. "\\n/use 速度药水" end
ARMacro = ARMacro .. "\\n/cast [nochanneling] 亡者大军"
table.insert(ActionList, { id, "macro", ARMacro, GetSpellTexture("亡者大军") })
else
table.insert(ActionList, { id, "macro", "/cast [nochanneling] "..n.."\\n/startattack [combat]\\n/petattack [combat]\\n/cast [@pettarget,exists] 爪击" .. RS_SUFFIX,GetSpellTexture(n) })
end
end
end
table.insert(ActionList, { S.RD, "spell", "亡者复生" })
table.insert(ActionList, { S.GLOVES, "macro", "/use 10\\n/use 通用热力工程炸药\\n/use [@player] 萨隆邪铁炸弹", 133035 })

HuaGuDuo.APL_UnholyDK = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback,
Name = "邪恶死亡骑士",
config = config,
Specials = {},
key = "DEATHKNIGHT:UNHOLY",
debug = function() return "邪恶死亡骑士" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DEATHKNIGHT = HuaGuDuo.APLs.DEATHKNIGHT or {}
HuaGuDuo.APLs.DEATHKNIGHT.UNHOLY = HuaGuDuo.APL_UnholyDK
return HuaGuDuo.APL_UnholyDK












