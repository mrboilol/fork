hg.organism_ents = hg.organism_ents or {}

-- organism_send net message flags (must match sv_organism.lua)
local ORG_NET_FORCE = 1
local ORG_NET_SPECTATOR_SKIP = 2
local ORG_NET_MORE_INFO = 3
local ORG_NET_MERGE = 4

local function syncOrganism(target, source, previous)
	if previous then
		for key in pairs(previous) do
			if source[key] == nil then target[key] = nil end
		end
	end
	for key, value in pairs(source) do
		target[key] = value
	end
end

net.Receive("organism_send", function()
	local org = net.ReadTable()
	local force = net.ReadBool()
	local spectatorSkip = net.ReadBool()
	local moreInfo = net.ReadBool()
	local merge = net.ReadBool()
	local ply = org.owner
	if !IsValid(ply) then return end
	
	if ply:IsNPC() then
		hg.organism_ents[ply] = true
		if hg.RegisterRelevantEntity then hg.RegisterRelevantEntity(ply) end
	end

	if merge and istable(org.LodgedEntities) then
		local lodged = org.LodgedEntities
		local bodies = {ply, ply:GetNWEntity("FakeRagdoll"), ply:GetNWEntity("RagdollDeath")}
		for _, body in ipairs(bodies) do
			if IsValid(body) then
				if istable(body.organism) then body.organism.LodgedEntities = lodged end
				if istable(body.new_organism) then body.new_organism.LodgedEntities = lodged end
			end
		end
	end

	if merge and org.owner.organism and org.owner.new_organism then
		hook.Run("HG_OrganismChanged", org.owner.organism, org)
		
		table.Merge(org.owner.organism, org, true)
		table.Merge(org.owner.new_organism, org, true)
		
		return 
	end

	if ply.is_lookedat and not moreInfo then return end
	if spectatorSkip and (ply == LocalPlayer():GetNWEntity("spect",nil)) and not LocalPlayer():Alive() then return end

	if ply:IsPlayer() and ply:Alive() then
		org.health = ply:Health()
	end

	local previous = ply.new_organism
	ply.new_organism = org
	
	if not ply.organism or force then
		ply.organism = org
	else
		syncOrganism(ply.organism, org, previous)
	end
	
	local rag = ply:GetNWEntity("FakeRagdoll")
	if IsValid(rag) then
		rag.organism = ply.organism
		rag.new_organism = org
	end
end)

hook.Add("Player_Death","removeorg",function(ply)
	ply.organism = nil
	ply.new_organism = nil

	local rag = ply.FakeRagdoll
	if IsValid(rag) and not (istable(rag.organism) and rag.organism.owner == rag) then
		ply.FakeRagdoll.organism = nil
		ply.FakeRagdoll.new_organism = nil
	end
end)

--organism_otherply = organism_otherply or {}
--net.Receive("organism_sendply", function() organism_otherply = net.ReadTable() end)
local white = Color(255, 255, 255)
local black = Color(0, 0, 0, 200)
local list = {
	{"alive", true},
	{"otrub", true, true},
	{"health", 100, false},
	{"incapacitated", true, true},
	{"critical", true, true},
	{"consciousness", 1, false},
	"incapReason",
	"deathCause",
	{"uncon_timer", 20, true},
	0,
	{"o2", {"o2", "range"}},
	{"co2", 30, true},
	{"CO", 1, true},
	{"hypoxiaTime", 1, true},
	{"brainoxygen", 1},
	{"losing_oxy", true, true},
	{"respiratoryArrest", true, true},
	{"respiratoryRate", 14},
	{"bradyapnea", 1, true},
	{"drugRespiratoryDepression", 1, true},
	{"exertionO2Debt", 30, true},
	{"exertionWork", 1.5, true},
	{"exertionPerfusionDeficit", 1, true},
	{"exertionHeat", 3.5, true},
	{"sweat", 1, true},
	{"circulatoryO2Reserve", 1},
	{"lungsfunction", true, false},
	{"oxygenIntakeAvailable", true, false},
	{"vomitInThroat", true, true},
	{"needle", 1, false},
	{"lungsL", 1, true},
	{"lungsR", 1, true},
	{"trachea", 1, true},
	{"pneumothorax", 1, true},
	{"hemothorax", 1, true},
	{"lungWater", 1, true},
	{"pneumonia", 1, true},
	0,
	{"heart", 1, true},
	{"heartstop", true, true},
	{"fibrillation", true, true},
	{"arrhythmia", 1, true},
	{"cardiacTamponade", true, true},
	"ecgState",
	{"palpitations", 1, true},
	"unstableRhythm",
	"ventricularTachycardia",
	"terminalRhythm",
	{"arrhythmiaComplication", 1, true},
	{"cardiacStressExposure", 1, true},
	{"hypotensionExposure", 90, true},
	{"pulse", 70},
	{"bloodPressure", 90},
	{"systolic", 120},
	{"diastolic", 80},
	{"cardiacOutput", 1},
	{"strokeVolume", 1},
	{"myocardialOxygen", 1},
	{"perfusion", 1},
	{"peripheralperfusion", 1},
	{"cerebralPerfusion", 1},
	{"heartStrain", 1, true},
	{"ischemia", 1, true},
	{"hypotension", 1, true},
	{"hypertension", 1, true},
	0,
	{"blood", 5000},
	{"bleed", 100, true},
	{"internalBleed", 10, true},
	{"internalBleedComplication", 1, true},
	{"arteria", 1, true},
	{"aorta", 1, true},
	{"rarmartery", 1, true},
	{"larmartery", 1, true},
	{"rlegartery", 1, true},
	{"llegartery", 1, true},
	"hemotransfusionshock",
	0,
	{"pain", 90, true},
	{"shock", 10, true},
	{"painkiller", 3, true},
	{"analgesia", 0, true},
	{"naloxone", 0, true},
	{"adrenaline", 5, true},
	{"noradrenaline", 5, true},
	{"zerlkersOverdose", 1, true},
	{"temperature", 40},
	0,
	{"concussion", 3, true},
	{"concussion_tinnitus", 1, true},
	{"brain", 1, true},
	{"brainRate", 0.01, true},
	{"brainBleedRate", 0.01, true},
	{"brainHemorrhage", 1, true},
	{"brainSwelling", 1, true},
	{"intracranialPressure", 1, true},
	{"seizureActive", true, true},
	{"disorientation", 1, true},
	{"skull", 1, true},
	{"cervicalParalysis", true, true},
	{"paralyzed", true, true},
	0,
	{"spine1", 1, true},
	{"spine2", 1, true},
	{"spine3", 1, true},
	{"chest", 1, true},
	{"pelvis", 1, true},
	{"gut", 1, true},
	{"liver", 1, true},
	{"flank", 1, true},
}
local function LerpColor(lerp, source, set)
	return Lerp(lerp, source.r, set.r), Lerp(lerp, source.g, set.g), Lerp(lerp, source.b, set.b)
end

local function set(set)
	return set.r, set.g, set.b
end
-- твое говно вообще-то это глуаинтер дурак лучше бы вы его не использовали я бы

local Round = math.Round -- Тут были плохие слова от деке...
local red, green = Color(255, 0, 0), Color(0, 255, 0)

local DEV_LIST = {
	{"alive", true}, {"otrub", true, true}, {"incapacitated", true, true}, {"critical", true, true},
	{"consciousness", 1}, {"health", 100}, "incapReason", "deathCause", {"uncon_timer", 20, true},
	{"heart", 1, true}, {"heartbeat", 200, true}, {"pulse", 70}, {"pulseDeficit", 60, true}, {"heartstop", true, true},
	{"fibrillation", true, true}, "ecgState", "unstableRhythm", "ventricularTachycardia", "terminalRhythm",
	{"arrhythmia", 1, true}, {"arrhythmiaComplication", 1, true}, {"palpitations", 1, true}, {"heartStrain", 1, true},
	{"cardiacTamponade", 1, true}, {"cardiacStressExposure", 1, true}, {"hypotensionExposure", 90, true},
	{"bloodPressure", 90}, {"systolic", 120}, {"diastolic", 80}, {"cardiacOutput", 1}, {"strokeVolume", 1},
	{"myocardialOxygen", 1}, {"perfusion", 1}, {"peripheralperfusion", 1}, {"cerebralPerfusion", 1},
	{"hypotension", 1, true}, {"hypertension", 1, true}, {"ischemia", 1, true}, {"clotBurden", 1, true}, {"pulmonaryEmbolism", 1, true},
	{"blood", 5000}, {"bleed", 100, true}, {"venousBleed", 100, true}, {"arterialBleed", 100, true}, {"internalBleed", 10, true},
	{"internalBleedComplication", 1, true}, {"arteria", 1, true}, {"aorta", 1, true}, {"rarmartery", 1, true}, {"larmartery", 1, true},
	{"rlegartery", 1, true}, {"llegartery", 1, true},
	{"o2.1", "o2.range"}, {"brainoxygen", 1}, {"circulatoryO2Reserve", 1}, {"exertionO2Debt", 30, true}, {"paco2", 80, true},
	{"etco2", 60, true}, {"co2", 30, true}, {"CO", 1, true}, {"lactaid", 10, true}, {"respiratoryRate", 14}, {"respiratoryArrest", true, true},
	{"bradyapnea", 1, true}, {"drugRespiratoryDepression", 1, true}, {"lungsfunction", true}, {"oxygenIntakeAvailable", true},
	{"vomitInThroat", true, true}, {"needle", 1}, {"lungsL.1", 1, true}, {"lungsR.1", 1, true}, {"trachea", 1, true},
	{"pneumothorax", 1, true}, {"hemothorax", 1, true}, {"lungWater", 1, true}, {"pneumonia", 1, true},
	{"temperature", 40}, {"fever", 3.6, true}, {"heatProduction", 3, false}, {"shivering", 1, true}, {"metabolicDemand", 2, true},
	{"wbc", 7.5}, {"leukopenia", 1, true}, {"infection", 1, true}, {"antibiotics", 420}, {"sepsisSource", 1, true},
	{"hemotransfusionshock", 2, true}, {"septicShock", 1, true}, {"bloodph", 7.4}, {"bicarb", 24}, {"acidosis", 1, true},
	{"alkalosis", 1, true}, {"hepaticFailure", 1, true}, {"hepaticToxin", 1, true}, {"renalFailure", 1, true},
	{"liver", 1, true}, {"flank", 1, true}, {"gut", 1, true}, {"myoglobin", 2, true}, {"rhabdo", 1, true}, {"hyperkalemia", 1, true},
	{"peritonitis", 1, true}, {"gutPerforation", 1, true}, {"uremia", 1, true},
	{"acidContractility", 1}, {"catecholamineResponse", 1}, {"cerebralFlowMul", 1}, {"cerebralHypoperfusion", 1, true}, {"brainFog", 1, true},
	{"pain", 90, true}, "painStage", {"shock", 10, true}, {"analgesia", 2, true}, {"painkiller", 3, true}, {"adrenaline", 5, true},
	{"noradrenaline", 5, true}, {"tranquilizer", 1, true}, {"zerlkersOverdose", 1, true}, {"thiamine", 1}, {"tranexamic_acid", 1},
	{"brain", 1, true}, {"brainRate", 0.01, true}, {"brainHemorrhage", 1, true}, {"brainBleedRate", 0.01, true}, {"brainSwelling", 1, true},
	{"intracranialPressure", 1, true}, {"concussion", 3, true}, {"disorientation", 1, true}, {"seizureActive", true, true},
	{"skull", 1, true}, {"spine1", 1, true}, {"spine2", 1, true}, {"spine3", 1, true}, {"cervicalParalysis", true, true}, {"paralyzed", true, true},
	{"chest", 1, true}, {"pelvis", 1, true}, {"lleg", 1, true}, {"rleg", 1, true}, {"larm", 1, true}, {"rarm", 1, true},
	{"stamina.1", "stamina.max"}, {"satiety", 100}, {"hydration", 100}, {"thirst", 100, true}, {"bodyoxygen", 1}, {"regeneratehp", 1}, {"nausea", 1, true},
	{"fear", 1, true}, {"panicattack", 1, true}, {"goodmood", 1}, {"depression", 1, true}, {"anger", 1, true}, {"chronicStrain", 1, true},
	{"hopelessness", 1, true}, {"desolation", 1, true}, {"resignation", 1, true},
}

local DEV_TIMERS = {{"DEATH TIMER", "deathStateEnd"}, {"defib grace", "defibDeathGrace"}, {"rhythm recovery", "rhythmRecoveryUntil"}, {"otrub min", "otrubMinUntil"}}

local SIMPLE_KEYS = {
	{"blood", 5000}, {"bleed", 100, true}, {"pulse", 70}, {"heartbeat", 200, true}, {"bloodPressure", 90}, {"temperature", 40},
	{"o2.1", "o2.range"}, {"stamina.1", "stamina.max"}, {"pain", 90, true}, {"shock", 10, true}, {"consciousness", 1}, {"brain", 1, true},
	{"heartstop", true, true}, {"fibrillation", true, true}, {"otrub", true, true}, {"incapacitated", true, true}, {"needle", 1},
	{"tranquilizer", 1, true}, {"analgesia", 2, true}, {"adrenaline", 5, true}, {"infection", 1, true}, {"wbc", 7.5}, {"fever", 3.6, true},
	{"internalBleed", 10, true}, {"satiety", 100}, {"fear", 1, true}, {"panicattack", 1, true}, {"depression", 1, true}, {"goodmood", 1},
}

local SIMPLE_STATE_KEYS = {
	{"brute", 200, true}, {"burn", 200, true}, {"toxin", 200, true}, {"oxy", 200, true}, "crit", {"contamination", 1, true},
	{"heartEfficiency", 1}, {"heartRate", 70}, "rhythm", {"consciousnessCap", 1}, {"oxyGain", 5, true}, {"oxyGainBonus", 5},
	{"lungOxyRate", 5, true}, {"toxinRegenMul", 1}, {"airwayBlocked", true, true}, {"gasping", true, true}, {"flatline", true, true},
	{"fibrillating", true, true}, {"thiamineActive", true}, {"critImmune", true}, {"lethalCrit", true, true},
}

local SIMPLE_STATE_TIMERS = {
	{"countdown", "countdownEnd"}, {"wrong blood", "wrongBloodUntil"}, {"flatline grace", "flatlineGraceUntil"},
	{"rhythm grace", "rhythmGraceUntil"}, {"aed resist", "aedResistUntil"}, {"rhythm degrade", "rhythmDegradeAt"},
}

local function devValue(source, key)
	local group, sub = string.match(key, "^([%a%d_]+)%.([%a%d_]+)$")
	if group then
		local container = source[group]
		return istable(container) and container[tonumber(sub) or sub] or nil
	end
	local value = source[key]
	if istable(value) then value = value[1] end
	return value
end

local function devFormat(value)
	if isnumber(value) then return (string.gsub(string.format("%.3f", value), "%.?0+$", "")) end
	return tostring(value)
end

local function addDevRows(textList, source, entries)
	for _, entry in ipairs(entries) do
		local key = istable(entry) and entry[1] or entry
		local value = devValue(source, key)
		if value == nil or istable(value) then continue end
		local r, g, b
		if istable(entry) then
			local limit, badHigh = entry[2], entry[3]
			if isbool(limit) then
				if value then r, g, b = set(badHigh and red or green) else r, g, b = set(badHigh and green or red) end
			elseif isnumber(value) then
				if isstring(limit) then limit = devValue(source, limit) end
				if isnumber(limit) and limit ~= 0 then
					local k = math.Clamp(value / limit, 0, 1)
					r, g, b = LerpColor(badHigh and 1 - k or k, red, green)
				end
			end
		end
		textList[#textList + 1] = {key, devFormat(value), r, g, b}
	end
end

local function addDevTimers(textList, source, timers, now)
	for _, entry in ipairs(timers) do
		local left = (tonumber(source[entry[2]]) or 0) - now
		if left > 0 then textList[#textList + 1] = {entry[1], string.format("%.1fs", left), 255, 0, 0} end
	end
end

local function getSimpleTextTable(org)
	local textList = {}
	local now = CurTime()
	local simple = hg.SimpleHealth
	local state = istable(org.simple) and org.simple or (org.owner == LocalPlayer() and simple.GetLocalState and simple.GetLocalState()) or nil
	local owner = org.owner

	textList[#textList + 1] = {"simple mode", tostring(org.simpleMode or (simple.ConVar and simple.ConVar:GetInt()) or 0), 255, 128, 0}
	if IsValid(owner) and owner:IsPlayer() then
		textList[#textList + 1] = {"health", tostring(owner:Health()), 0, 255, 0}
	end
	addDevTimers(textList, org, {{"DEATH TIMER", "deathStateEnd"}, {"otrub min", "otrubMinUntil"}}, now)

	if state then
		if state.health then textList[#textList + 1] = {"simple health", devFormat(state.health), 0, 255, 0} end
		addDevRows(textList, state, SIMPLE_STATE_KEYS)
		addDevTimers(textList, state, SIMPLE_STATE_TIMERS, now)
	end
	addDevRows(textList, org, SIMPLE_KEYS)

	return textList
end

local function getTextTable(org)
	if org.simpleMode or (org.simpleMode == nil and hg.SimpleHealth and hg.SimpleHealth.ConVar and hg.SimpleHealth.ConVar:GetInt() > 0) then
		return getSimpleTextTable(org)
	end

	local textList = {}
	addDevTimers(textList, org, DEV_TIMERS, CurTime())
	addDevRows(textList, org, DEV_LIST)

	return textList
end

local function LerpVariables(lerp,org_source,org_target)
	if not org_source or not org_target then return end
	for i, v in ipairs(list) do		
		if type(v) == "table" then
			if type(v[1]) == "table" then
				if not org_source[v[1][2]] then continue end
				
				org_source[v[1][2]][v[1][3]] = org_target[v[1][2]] and org_target[v[1][2]][v[1][3]] and Lerp(lerp, org_source[v[1][2]][v[1][3]] or org_target[v[1][2]][v[1][3]], org_target[v[1][2]][v[1][3]]) or nil
			else
				if not org_source[v[1]] then org_source[v[1]] = org_target[v[1]] continue end
				
				if type(org_source[v[1]]) == "table" then
					org_source[v[1]][1] = org_target[v[1]] and org_target[v[1]][1] and Lerp(lerp, org_source[v[1]][1] or org_target[v[1]][1], org_target[v[1]][1]) or nil
				else
					org_source[v[1]] = isnumber(org_source[v[1]]) and isnumber(org_target[v[1]]) and Lerp(lerp, org_source[v[1]],org_target[v[1]]) or org_target[v[1]] or nil
				end
			end
		elseif type(org_target[v]) == "number" and type(org_source[v]) == "number" then
			org_source[v] = Lerp(lerp, org_source[v], org_target[v])
		else
			org_source[v] = org_target[v]
			--print(org_source,org_source[v])
		end
	end
end

hg.LerpVariables = LerpVariables

local littleblack = Color(75, 75, 75, 255)
local trahalgmod = Color(0, 0, 0, 75)
local weight = 200
local developer = GetConVar("developer")
local hg_stats = GetConVar("hg_stats") or CreateClientConVar("hg_stats", 1, true, false, "show stats", 0, 1)
local function drawStatsTable(textList, startX, startY, direction, h)
	local rows = math.max(1, math.floor((ScrH() - startY - 15) / h))
	local columns = math.ceil(#textList / rows)
	for column = 0, columns - 1 do
		local x = startX + direction * column * (weight + 15)
		local count = math.min(rows, #textList - column * rows)
		draw.RoundedBox(0, x, startY, weight, count * h, black)
		for row = 1, count do
			local text = textList[column * rows + row]
			local y = startY + (row - 1) * h
			if row % 2 == 0 then draw.RoundedBox(0, x, y, weight, h, littleblack) end
			if text[3] then
				trahalgmod.r, trahalgmod.g, trahalgmod.b, trahalgmod.a = text[3], text[4], text[5], 75
				draw.RoundedBox(0, x, y, weight, h, trahalgmod)
			end
			if direction > 0 then
				draw.SimpleText(text[1], "DefaultFixedDropShadow", x, y, white)
				draw.SimpleText(text[2], "DefaultFixedDropShadow", x + weight, y, white, TEXT_ALIGN_RIGHT)
			else
				draw.SimpleText(text[1], "DefaultFixedDropShadow", x + weight, y, white, TEXT_ALIGN_RIGHT)
				draw.SimpleText(text[2], "DefaultFixedDropShadow", x, y, white)
			end
		end
	end
end
hook.Add("HUDPaint", "homigrad-organism-debug", function()
	
	local spect = IsValid(lply:GetNWEntity("spect")) and lply:GetNWEntity("spect")
	local organism = lply:Alive() and lply.organism or (viewmode == 1 and IsValid(spect) and spect.organism) or {}
	local new_organism = lply:Alive() and lply.new_organism or (viewmode == 1 and IsValid(spect) and spect.new_organism) or {}
	
	--LerpVariables(FrameTime(),organism,new_organism)
	if !organism then return end
	if not developer:GetBool() then return end
	if not LocalPlayer():IsAdmin() then return end
	if !hg_stats:GetBool() then return end
	local textList = getTextTable(organism)
	local h = math.Round(ScreenScaleH(5.5))
	drawStatsTable(textList, 15, 150, 1, h)

	local tr = hg.eyeTrace(LocalPlayer(), 10000)
	if not hg.eyeTrace or not IsValid(LocalPlayer()) or !tr then return end

	local trent = tr.Entity
	local organism_otherply = trent.organism or {}
	local new_organism_otherply = trent.new_organism or {}
	
	--LerpVariables(FrameTime(),organism_otherply,new_organism_otherply)

	if not organism_otherply or table.IsEmpty(organism_otherply) then return end
	trent = organism_otherply.owner
	local textList = getTextTable(organism_otherply)
	local w = ScrW()
	drawStatsTable(textList, w - 15 - weight, 15, -1, h)
end)

timeHuy = timeHuy or 0
local ent = NULL
local model = "models/Humans/group01/Female_03.mdl"
local pos = Vector(0,0,0)
local bones = {}
local tracePoses,normal = {},Vector(0,0,0)
local hitBoxs = {}
local dmg = 0
local size = 0
local matpos
local matang
if IsValid(csmodel) then
	csmodel:Remove()
end
csmodel = ClientsideModel("models/Humans/group01/Female_03.mdl",RENDERMODE_TRANSCOLOR)
csmodel:SetNoDraw(true)

if IsValid(skiletmodel) then
	skiletmodel:Remove()
end
skiletmodel = ClientsideModel("models/player/skeleton.mdl",RENDERMODE_TRANSCOLOR)
skiletmodel:SetNoDraw(true)
skiletmodel:SetSkin(2)
--skiletmodel:SetBodyGroups("1110")
skiletmodel:AddEffects( EF_BONEMERGE )
skiletmodel:SetParent(csmodel)

--skiletmodel:ManipulateBoneAngles( 0, Angle(0,0,0), false )

if IsValid(bulletmodel) then
	bulletmodel:Remove()
end
bulletmodel = ClientsideModel("models/bullets/w_pbullet1.mdl",RENDERMODE_TRANSCOLOR)
bulletmodel:SetNoDraw(true)

local organs,boxs,pos,sphere,posa
local angle = Angle(25,0,0)

local localpos,localang,bone = Vector(0,0,0),Angle(0,0,0),0

local traveltime = 5
local hitorgans = {}
local angZero = Angle(0,0,0)
local vecFull = Vector(1,1,1)
local bone0 = Vector()
local ricochets = {}
local hg_max_hitshow = ConVarExists("hg_max_hitshow") and GetConVar("hg_max_hitshow") or CreateClientConVar("hg_max_hitshow", 40, true, false, "how many hits to track on your local pc (very bad idea to put this to more than 60)", 0, 150)
--mb make userinfo?
hg.hits = hg.hits or {}
local iter = 1
local inf
local attacker
local function startPlayingHit(i)
	local i = iter
	tracePoses = hg.hits[i].tracePoses
	ent = hg.hits[i].ent
	hitBoxs = hg.hits[i].hitBoxs
	dmg = hg.hits[i].dmg
	size = hg.hits[i].size

	traveltime = hg.hits[i].traveltime
	attacker = hg.hits[i].att
	model = hg.hits[i].model
	bone0 = hg.hits[i].bone0
	bones = hg.hits[i].bones
	ricochets = hg.hits[i].ricochets
	local basebone = hg.hits[i].basebone
	inf = hg.hits[i].inf
	csmodel:SetPos(bone0:GetTranslation())
	csmodel:SetModel(model)
	csmodel.armors = hg.hits[i].armors or {}
	organs = hg.organism.GetHitBoxOrgans(model, csmodel)
	
	boxs,pos,sphere = hg.organism.ShootMatrix(csmodel, organs)
	if boxs == nil then return end

	hitorgans = {}
	for i = 1,#boxs do
		local box = boxs[i]
		local organ = box[6] and organs[box[6]][box[7]]

		if organ and hitBoxs[i] then hitorgans[i] = organ[1] end
	end

	for i,func in pairs(csmodel:GetCallbacks("BuildBonePositions")) do
		csmodel:RemoveCallback("BuildBonePositions",i)
	end

	csmodel:AddCallback("BuildBonePositions",function()
		for i = 0,csmodel:GetBoneCount() do
			if not bones[i] or not csmodel:GetBoneMatrix(i) then continue end
			bones[i]:SetScale(vecFull)
			csmodel:SetBoneMatrix(i,bones[i])
		end
	end)

	timeHuy = 0
end

hook.Add("Player_Death","wowww",function(ply)
	if ply != LocalPlayer() or #hg.hits == 0 then return end

	iter = #hg.hits
	if iter > 0 then
		startPlayingHit(iter)
	end
end)

local snd1
local snd2

hook.Add("Player Spawn","removehuys",function(ply)
	if ply != LocalPlayer() then return end
	hg.hits = {}
end)

/*net.Receive("tracePosesSend", function()
	local tracePoses = net.ReadTable()
	local ent = net.ReadEntity()
	local hitBoxs = net.ReadTable()
	local dmg = net.ReadFloat()--actually pen
	local size = net.ReadFloat()

	local traveltime = math.min(dmg,8)

	local bone = net.ReadInt(32)
	local matpos = net.ReadVector()
	local matang = net.ReadAngle()
	local model = net.ReadString()
	local bone0 = net.ReadMatrix()
	local inf = net.ReadString()
	local att = net.ReadString()

	--timer.Simple(0.1,function()
		local ent = hg.GetCurrentCharacter(ent) or ent
		local basebone = ent:GetBoneMatrix(bone)
		if not basebone then return end

		local _,addang = WorldToLocal(matpos,matang,basebone:GetTranslation(),basebone:GetAngles())
		
		bones = {}

		local addpos2 = (bone0:GetTranslation() - ent:GetBoneMatrix(0):GetTranslation())

		for i = 0,ent:GetBoneCount() do
			bones[i] = ent:GetBoneMatrix(i)
			if bones[i] then
				bones[i]:SetScale(vecFull)
				bones[i]:SetTranslation(bones[i]:GetTranslation() + addpos2)
			end
		end

		local addpos = -(matpos - bones[bone]:GetTranslation())

		local ricochets = {}
		for i = #tracePoses,2,-1 do
			local str = tracePoses[i]
			debugoverlay.Line(tracePoses[i], tracePoses[i - 1], 6, color_white, true)
			if istable(str) then table.insert(ricochets,str) table.remove(tracePoses,i) continue end
			tracePoses[i] = Vector(str)

			local localpos,localang = WorldToLocal(tracePoses[i],basebone:GetAngles(),matpos,matang)
			localpos:Rotate(localang)
			tracePoses[i] = LocalToWorld(localpos,angZero,matpos,matang)
			
			tracePoses[i]:Add(addpos)
		end

		local ricoshits = {}
		for i,tbl in ipairs(ricochets) do
			ricoshits[tbl[2]] = tbl[1]
		end

		if #hg.hits >= hg_max_hitshow:GetInt() then table.remove(hg.hits,1) end
		
		local armors = table.Copy((hg.RagdollOwner(ent) or ent):GetNetVar("Armor"))

		table.insert(hg.hits,{
			tracePoses = tracePoses,
			ent = ent,
			hitBoxs = hitBoxs,
			dmg = dmg,
			size = size,

			traveltime = traveltime,

			att = att,
			model = model,
			bone0 = bone0,
			bones = bones,
			basebone = basebone,
			ricochets = ricoshits,
			armors = armors,
			inf = inf,
		})
	--end)
end)*/

function draw.RotatedText( text, x, y, font, color, ang)
	render.PushFilterMag( TEXFILTER.ANISOTROPIC )
	render.PushFilterMin( TEXFILTER.ANISOTROPIC )

	local m = Matrix()
	m:Translate( Vector( x, y, 0 ) )
	m:Rotate( Angle( 0, ang, 0 ) )

	surface.SetFont( font )
	local w, h = surface.GetTextSize( text )

	m:Translate( -Vector( w / 2, h / 2, 0 ) )

	cam.PushModelMatrix( m )
		draw.DrawText( text, font, 0, 0, color )
	cam.PopModelMatrix()

	render.PopFilterMag()
	render.PopFilterMin()
end

local sizeX, sizeY = ScrW(), ScrH()
local posX, posY = 0, 0
 

function hg.DeathCamAvailable(ply)
	return timeHuy and ((timeHuy + traveltime) > CurTime()) and #hg.hits > 0
end

local delta = 0
hook.Add("CreateMove","delta-counting-hg",function(cmd)
	delta = cmd:GetMouseWheel()
end)

local len = 50
function hg.DeathCam(ply,origin,angles,fov,znear,zfar)
	 
	if not lply:Alive() then
		len = math.Clamp(len - delta * 10,10,50)
		if timeHuy == 0 then timeHuy = CurTime() end
		if lply:KeyDown(IN_RELOAD) then timeHuy = nil hg.hits = {} end
		if timeHuy and ((timeHuy + traveltime) > CurTime()) then
			local tbl = tracePoses

			local part = 1 - ((timeHuy + traveltime) - CurTime()) / traveltime
			local alpha = ((timeHuy + traveltime) - CurTime()) / 0.2
			local alpha2 = math.Clamp(1 - ((timeHuy + traveltime) - CurTime()) / 0.5,0,1)
					
			local firstpoint = tbl[math.min(math.floor(#tbl * part) + 1,#tbl)]
			local secondpoint = tbl[math.min(math.floor(#tbl * part) + 2,#tbl)]

			local nextfirstpoint = tbl[math.min(math.floor(#tbl * part) + 2,#tbl)]
			local nextsecondpoint = tbl[math.min(math.floor(#tbl * part) + 3,#tbl)]
			
			if not firstpoint or not secondpoint or not nextfirstpoint or not nextsecondpoint then return end

			local point1 = LerpVector((#tbl * part) - math.floor(#tbl * part),firstpoint,nextfirstpoint)
			local point2 = LerpVector((#tbl * part) - math.floor(#tbl * part),secondpoint,nextsecondpoint)

			local view = {
				origin = point2 + angles:Forward()*-len,
				angles = angles,
				fov = fov,
				drawviewer = true
			}

			return view
		end
	end
end

local weight = ScreenScale(100)
local colblack = Color(0,0,0,255)
local colyellow = Color(255,217,0)
local colred = Color(135,0,0,255)
local attpressed
local attpressed2
local mathuy = Material("color")
local meat = Material("models/flesh")

surface.CreateFont( "DefaultFixedDropShadowBig",{
	font = "DefaultFixedDropShadow",
	size = ScreenScale(12),
})
local colblacka = Color(22,22,22,255)
hook.Add("HUDPaint","homigrad-wound-debug",function()
	if not lply:Alive() then
		if timeHuy == 0 then timeHuy = CurTime() end

		if lply:KeyDown(IN_RELOAD) then timeHuy = nil hg.hits = {} end

		if (lply:KeyDown(IN_ATTACK2) or lply:KeyDown(IN_MOVERIGHT)) and timeHuy and #hg.hits != 0 then
			if not attpressed then
				local next_ = iter + 1
				iter = next_ > #hg.hits and 1 or next_
				startPlayingHit(i)
				attpressed = true
			end
		else
			attpressed = nil
		end

		if (lply:KeyDown(IN_ATTACK) or lply:KeyDown(IN_MOVELEFT)) and timeHuy and #hg.hits != 0 then
			if not attpressed2 then
				local next_ = iter - 1
				iter = next_ < 1 and #hg.hits or next_
				startPlayingHit(i)
				attpressed2 = true
			end
		else
			attpressed2 = nil
		end
		
		if timeHuy and ((timeHuy + traveltime) > CurTime()) then
			local tbl = tracePoses
			
			--[[snd1 = snd1 or CreateSound(csmodel,"player/general/flesh_burn.wav")
			snd2 = snd2 or CreateSound(csmodel,"ambient/wind/windgust.wav")
			
			if not snd1:IsPlaying() then
				snd1:Play()
			end]]--

			local part = 1 - ((timeHuy + traveltime) - CurTime()) / traveltime
			local alpha = ((timeHuy + traveltime) - CurTime()) / 0.2
			local alpha2 = math.Clamp(1 - ((timeHuy + traveltime) - CurTime()) / 0.5,0,1)	
					
			local firstpoint = tbl[math.min(math.floor(#tbl * part) + 1,#tbl)]
			local secondpoint = tbl[math.min(math.floor(#tbl * part) + 2,#tbl)]

			local nextfirstpoint = tbl[math.min(math.floor(#tbl * part) + 2,#tbl)]
			local nextsecondpoint = tbl[math.min(math.floor(#tbl * part) + 3,#tbl)]
			
			if not firstpoint or not secondpoint or not nextfirstpoint or not nextsecondpoint then return end
			
			local point1 = LerpVector((#tbl * part) - math.floor(#tbl * part),firstpoint,nextfirstpoint)
			local point2 = LerpVector((#tbl * part) - math.floor(#tbl * part),secondpoint,nextsecondpoint)
			colblack.a = 255 * alpha
			--draw.RoundedBox(0,posX,posY,sizeX,sizeY,colblack)
			angle = angle + Angle(0,0.25,0)
			
			cam.Start3D()
			
				render.SetStencilWriteMask( 0xFF )
				render.SetStencilTestMask( 0xFF )
				render.SetStencilReferenceValue( 0 )
				render.SetStencilCompareFunction( STENCIL_ALWAYS )
				render.SetStencilPassOperation( STENCIL_KEEP )
				render.SetStencilFailOperation( STENCIL_KEEP )
				render.SetStencilZFailOperation( STENCIL_KEEP )
				render.ClearStencil()
				
				render.SetStencilEnable( true )
				render.SetStencilReferenceValue( 1 )
				render.SetStencilCompareFunction( STENCIL_ALWAYS )
				render.SetStencilPassOperation( STENCIL_REPLACE )
				--render.SetStencilZFailOperation( STENCIL_DECR )

				csmodel:DrawModel()

				render.SetStencilCompareFunction( STENCIL_EQUAL )
				render.SetStencilPassOperation( STENCIL_INCR )
				render.SetStencilZFailOperation( STENCIL_INCR )
				local huyalpha = alpha * 0.2 / traveltime
				huyalpha = huyalpha > 0.2 and 1 or huyalpha / 0.2
				render.SetMaterial(mathuy)
				render.DrawSphere(point2,7 * huyalpha,50,50,colblacka)
				
				render.SetStencilReferenceValue( 2 )
				--bulletmodel:DrawModel()

				render.SetStencilReferenceValue( 2 )
				render.SetStencilPassOperation( STENCIL_KEEP )
				render.SetStencilZFailOperation( STENCIL_KEEP )
				render.SetStencilCompareFunction( STENCIL_EQUAL )
				render.ClearBuffersObeyStencil( 0, 0, 0, 0, true )

				cam.Start2D()
					surface.SetDrawColor(155,0,0,15)
					surface.DrawTexturedRect(0,0,ScrW(),ScrH(),0)
				cam.End2D()
				--skiletmodel:DrawModel() // надо доделать, когда разберусь в стенсилах // а все уже, работает
				cam.Start2D()
					surface.SetDrawColor(155,0,0,95)
					surface.DrawTexturedRect(0,0,ScrW(),ScrH(),0)
				cam.End2D()

				organs = hg.organism.GetHitBoxOrgans(model, csmodel)
				boxs,pos,sphere = hg.organism.ShootMatrix(csmodel, organs)

				--local endPos, hitBoxs2, inputHole, outputHole = hg.organism.Trace(point1, point2 - point1, boxs, pos, sphere, organs, nil, hg.organism.Trace_Bullet, organs)
				
				for i = 1,#boxs do
					local box = boxs[i]
					local organ = box[6] and organs[box[6]][box[7]]
					if not hitBoxs[i] then continue end
					
					local col = Color((organ and organ[6] or white):Unpack())
					col.a = 50
					render.DrawWireframeBox(box[1], box[2], box[3], box[4], col, false)
				end
				
				render.SetStencilEnable( false )

				for i = 1,#boxs do
					local box = boxs[i]
					local organ = box[6] and organs[box[6]][box[7]]
					if not hitBoxs[i] then continue end

					--if organ and hitorgans[i] then
					--	cam.Start2D()
					--		draw.SimpleText(hg.organism.translationTbl[organ[1]] or organ[1], "HomigradFontSmall", box[1]:ToScreen().x + math.sin(CurTime()%(i))^3 * (5%i),box[1]:ToScreen().y + math.cos(CurTime()%(i)) * (5%i), organ and organ[6])
					--	cam.End2D()
					--end
					
				end
				white.r = 255
				white.g = 255
				white.b = 255
				white.a = 255

				render.SetColorMaterial() 
				render.DrawBox(nextfirstpoint, (nextsecondpoint - nextfirstpoint):Angle(), -Vector(0,size,size),Vector((nextsecondpoint - nextfirstpoint):Length(),size * 0.9,size * 0.9),colyellow)
				render.DrawWireframeBox(nextfirstpoint, (nextsecondpoint - nextfirstpoint):Angle(), -Vector(0,size * 0.9,size * 0.9),Vector((nextsecondpoint - nextfirstpoint):Length(),size * 0.9,size * 0.9),colyellow)
				
				for i=1,#tbl-1 do
					render.DrawWireframeBox(tbl[i], (tbl[i+1] - tbl[i]):Angle(), -Vector(0,size * 0.9,size * 0.9),Vector((tbl[i+1] - tbl[i]):Length(),size * 0.9,size * 0.9),Color(0,0,0,100))
				end

				--bulletmodel:SetPos(point2 - (point2 - point1):GetNormalized() * 0.5)
				--bulletmodel:SetAngles((nextsecondpoint - nextfirstpoint):Angle())
				--bulletmodel:SetModelScale(0.4)
				--bulletmodel:DrawModel()
				--render.DrawLine(point1,point2,color_white,false)
				
			cam.End3D()
			
			draw.SimpleText("R to skip.", "HomigradFontBig", ScrW() / 3 * 2, ScrH() / 7, color_white)
			draw.SimpleText("Hit "..tostring(iter).." of "..tostring(#hg.hits).." by "..inf.." from "..attacker, "HomigradFontBig", ScrW() / 3 * 2, ScrH() / 10, color_white)
			
			local countedorgans = {}
			local organs2 = {}
	
			--for i, text in pairs(hitorgans) do
			--	if countedorgans[text] then continue end
			--	countedorgans[text] = true
			--	
			--	if ricochets[i] then
			--		table.insert(organs2,ricochets[i]..tostring(hg.organism.translationTbl[hitorgans[i]] or hitorgans[i]))
			--	else
			--		table.insert(organs2,"Penetrated "..text)
			--	end
			--end
			--
			--for i, text in ipairs(organs2) do
			--	local y = ScreenScale(200) + ScreenScale((i - 1) * (16))
			--	draw.RoundedBox(0, ScreenScale(10), y, weight * 1.5, ScreenScale(16), littleblack)
	--
			--	draw.RoundedBox(1, ScreenScale(11), y, weight * 1.5 - 5, ScreenScale(16), color_black)
			--	draw.SimpleText((hg.organism.translationTbl[text] or text), "HomigradFont", ScreenScale(12), y, white)
			--end

			--colred.a = 255 * alpha
			--draw.RotatedText("FATAL HIT",posX + 155 ,posY+85,"HomigradFontLarge",colred,15)
		end
	end
end)
