hg.organism.module = hg.organism.module or {}
local module = hg.organism.module
hg.organism.lastindex = hg.organism.lastindex or 1000000
local hg_huyorgans = ConVarExists("hg_huyorgans") and GetConVar("hg_huyorgans") or CreateConVar("hg_huyorgans", "1", FCVAR_ARCHIVE + FCVAR_REPLICATED + FCVAR_NOTIFY, "Enables the full cardiopulmonary organ-failure model; 0 keeps simplified stable vitals", 0, 1)
local hg_incapacitation = ConVarExists("hg_incapacitation") and GetConVar("hg_incapacitation") or CreateConVar("hg_incapacitation", "1", FCVAR_ARCHIVE + FCVAR_REPLICATED + FCVAR_NOTIFY, "Enables incapacitation and its terminal death timer", 0, 1)
local hg_deathtimer_restart = ConVarExists("hg_deathtimer_restart") and GetConVar("hg_deathtimer_restart") or CreateConVar("hg_deathtimer_restart", "1", FCVAR_ARCHIVE + FCVAR_REPLICATED + FCVAR_NOTIFY, "1 = death timer restarts every time the organism wakes up, 0 = remaining time carries over", 0, 1)

function hg.organism.OrganSystemsEnabled()
	return hg_huyorgans:GetBool()
end

hg.organism.INCAP_SOFT_TIME = 25
hg.organism.INCAP_TRACK_TIME = 20

function hg.organism.IncapacitationEnabled()
	return hg_incapacitation:GetBool()
end

function hg.organism.CanTouchHealth(org)
	if org and org.simpleMode then return false end

	return not hg.organism.OrganSystemsEnabled() or (org and org.superfighter)
end

function hg.organism.RecoveryMul(org)
	local calmTime = CurTime() - (org.lastSignificantDamage or 0) - 20
	return Lerp(math.Clamp(calmTime / 180, 0, 1), 1.25, 2.5)
end

hook.Add("HomigradDamage", "NaturalRecoveryCalm", function(ply, dmgInfo)
	local org = IsValid(ply) and ply.organism
	if org and dmgInfo:GetDamage() > 5 then org.lastSignificantDamage = CurTime() end
end)

local hg_panic = CreateConVar("hg_panic", "1", FCVAR_ARCHIVE + FCVAR_REPLICATED + FCVAR_NOTIFY, "im panic", 0, 1)
local hg_painsound = ConVarExists("hg_painsound") and GetConVar("hg_painsound") or CreateConVar("hg_painsound", "1", FCVAR_ARCHIVE + FCVAR_REPLICATED + FCVAR_NOTIFY, "look at the ones you like (press sound icon for preview)", 0, 6)
local hg_dyingsound = ConVarExists("hg_dyingsound") and GetConVar("hg_dyingsound") or CreateConVar("hg_dyingsound", "12", FCVAR_ARCHIVE + FCVAR_REPLICATED + FCVAR_NOTIFY, "look at the ones you like (press sound icon for preview)", 0, 12)
if not ConVarExists("hg_oldsoundoptions") then CreateConVar("hg_oldsoundoptions", "0", FCVAR_ARCHIVE + FCVAR_REPLICATED + FCVAR_NOTIFY, "Unlock old dying/pain sound modes (hg_dyingsound, hg_painsound)", 0, 1) end
local hg_otrubsound = ConVarExists("hg_otrubsound") and GetConVar("hg_otrubsound") or CreateConVar("hg_otrubsound", "0", FCVAR_ARCHIVE + FCVAR_REPLICATED + FCVAR_NOTIFY, "look at the ones you like (press sound icon for preview)", 0, 7)
local panicattack_threshold = 0.35
local panicattack_add_decay_time = 45
local panicattack_decay_hold_time = 4
local panicattack_combat_decay_mul = 1.3
local panicattack_rise_time = 2.5
local panicattack_decay_time = 4
local panicattack_gain_chance = 1
local panicattack_gain_mul = 0.45
local panicattack_event_cap = 0.14
local panicattack_streak_window = 12
local panicattack_streak_step = 0.15
local panicattack_streak_max = 6
local panicattack_threat_adrenaline_cap = 1.5
local panicattack_threat_adrenaline_min = 0.1
local panicattack_threat_adrenaline_max = 0.4
local panicattack_fire_adrenaline_target = 1.2
local panicattack_focus_adrenaline = 2.5
local panicattack_fire_adrenaline_rise_time = 1.5
local panicattack_fire_panic_rate = 0.4
local panicattack_damage_scale = 0.02
local panicattack_damage_cooldown = 0.75
local panicattack_witness_radius = 700
local panicattack_death_radius = 900
local panicattack_gunfight_hold_time = 8
local panicattack_sustained_fear_time = 10
local panicattack_grenade_radius = 750
local seizure_min_duration = 13
local seizure_max_duration = 36
local seizure_recovery_duration = 20
local seizure_pose_force = 850
local seizure_pose_damp = 42
local seizure_leg_buckle = 46
local seizure_brain_trauma_gain_mul = 2
local seizure_temperature_gain_mul = 0.013
local seizure_temperature_low_start = 35
local seizure_temperature_high_start = 39
local seizure_brain_roll_delay = 20
local seizure_brain_roll_chance_min = 0.015
local seizure_brain_roll_chance_max = 0.12
local seizure_head_trauma_window = 9
local seizure_head_trauma_min_concussion = 1.25
local seizure_karma_roll_delay = 30
local seizure_karma_start = 70
local seizure_karma_roll_chance_min = 0.015
local seizure_karma_roll_chance_max = 0.1
local organismModuleInitOrder = {
	"pulse",
	"blood",
	"pain",
	"stamina",
	"lungs",
	"liver",
	"metabolism",
	"random_events",
	"concussion",
	"goodmood",
	"medical_system",
	"teeth",
	"depression",
	"psyche",
	"softtissue",
	"simplehealth"
}

local faintThoughts = {
	"Everything is going dark...",
	"I'm about to pass out...",
	"My head is spinning, I'm going down...",
	"I can't stay awake...",
}

local function runOrganismModule(name, stage, owner, org, timeValue)
	local current = module[name]
	local callback = current and current[stage]
	if not isfunction(callback) then return end
	if stage == 1 then
		callback(org)
		return
	end
	local simpleOverride = org.simpleMode and hg.SimpleHealth.ModuleOverrides[name]
	if simpleOverride then
		simpleOverride(owner, org, timeValue, callback)
		return
	end
	callback(owner, org, timeValue)
end

hook.Add("Org Clear", "Main", function(org)
	org.alive = true
	org.otrub = false
	org.needotrub = false
	org.postureOtrubUntil = 0
	org.uncon_timer = 0
	org.entindex = IsValid(org.owner) and org.owner:EntIndex() or hg.organism.lastindex + 1
	for _, name in ipairs(organismModuleInitOrder) do
		runOrganismModule(name, 1, nil, org)
	end
	org.brain = 0
	org.brainFrontal = 0
	org.brainParietal = 0
	org.brainTemporal = 0
	org.brainOccipital = 0
	org.brainHemorrhage = 0
	org.brainBleedRate = 0
	org.eyeL = 0
	org.eyeR = 0
	org.consciousness = 1
	org.spawnOxygenGraceUntil = CurTime() + 0.75
	org.disorientation = 0
	org.cotard = 0
	org.cotardType = 0
	org.cotardStarted = 0
	org.cotardWasUnconscious = false
	org.cotardUnconTimer = 0
	org.cotardTest = false
	org.jaw = 0
	org.teethLost = 0
	org.spine1 = 0
	org.spine2 = 0
	org.spine3 = 0
	org.chest = 0
	org.pelvis = 0
	org.skull = 0
	org.gut = 0
	org.thiamine = 0
	org.lleg = 0
	org.rleg = 0
	org.larm = 0
	org.rarm = 0
	org.llegdislocation = false
	org.rlegdislocation = false
	org.rarmdislocation = false
	org.larmdislocation = false
	org.jawdislocation = false
	for _, limb in ipairs({"lleg", "rleg", "larm", "rarm"}) do
		org[limb .. "_up"], org[limb .. "_down"], org[limb .. "_agg"] = 0, 0, 0
		org[limb .. "_up_disl"], org[limb .. "_down_disl"] = false, false
		org[limb .. "_disl_agg"] = false
	end

	org.llegamputated = false
	org.torsoamputated = false
	org.rlegamputated = false
	org.rarmamputated = false
	org.larmamputated = false
	org.rhandamputated = false
	org.lhandamputated = false
	org.larmupamputated = false
	org.rarmupamputated = false
	org.llegupamputated = false
	org.rlegupamputated = false
	org.headamputated = false
	org.furryinfected = false
	org.health = 100
	org.canmove = true
	org.paralyzed = false
	org.cervicalParalysis = false
	org.cervicalRespiratoryArrest = false
	org.cervicalArrestAnnounced = false
	org.spine2stabilized = false
	org.spine3stabilized = false
	org.spine2splinted = false
	org.spine3splinted = false
	org.spine2CordRolled = nil
	org.spine3CordRolled = nil
	org.spinalBradypnea = 0
	org.spinalBradypneaTarget = 0
	org.spinalBradycardia = 0
	org.spinalBradycardiaTarget = 0
	org.recoilmul = 1
	org.legstrength = 1
	org.meleespeed = 1
	org.temperature = 36.7
	org.superfighter = false
	org.CantCheckPulse = nil
	org.muteChat = nil
	org.dialectCombine = nil
	org.dialect = nil
	org.HEV = nil
	org.bleedingmul = 1
	org.neckslitStunUntil = nil
	org.last_heartbeat = CurTime()
	org.fibrillation = false
	org.fibrillationStart = 0
	org.arrhythmia = 0
	org.arrhythmiaComplication = 0
	org.heartStrain = 0
	org.bloodPressure = 90
	org.systolic = 120
	org.diastolic = 80
	org.cardiacOutput = 1
	org.myocardialOxygen = 1
	org.hypertension = 0
	org.hypotension = 0
	org.nextArrhythmiaRoll = 0
	org.lastCardiacPain = 0
	org.defibDeathGrace = nil
	org.bulletwounds = 0
	org.stabwounds = 0
	org.slashwounds = 0
	org.bruises = 0
	org.burns = 0
	org.explosionwounds = 0
	org.fear = 0
	org.fearadd = 0
	org.assimilated = 0
	org.berserk = 0
	org.noradrenaline = 0
	org.panicOverload = 0
	org.panicOverloadPending = false
	org.panicattackadd = 0
	org.panicattack = 0
	org.panicattackActive = false
	org.panicMode = nil
	org.panicAdrenalineUntil = 0
	org.panicGunfightUntil = 0
	org.panicSustainedFearSince = 0
	org.adrenalineCrash = 0
	org.psycheAdrenalinePeak = 0
	org.seizure = 0
	org.seizureActive = false
	org.convulsing = false
	org.convulsionCure = 0
	org.nextConvulsionRoll = 0
	org.nextConvulsionSound = 0
	org.seizureStart = 0
	org.seizureEnd = 0
	org.seizureFakeCooldownEnd = 0
	org.nextSeizureSpasm = 0
	org.nextSeizureRoll = 0
	org.nextKarmaSeizureRoll = 0
	org.seizureSuppressedUntil = 0
	org.seizureHeadTraumaStart = 0
	org.seizureHeadTraumaHits = 0
	org.lastSeizureBrain = 0
	org.lastSeizureLobeDamage = 0
	org.lastSeizureTemperature = org.temperature
	org.deathStateEnd = nil
	org.deathStateRemaining = nil
	org.incapSoft = nil
	org.incapSoftRemaining = nil
	org.deathStateKilled = nil
	org.fatalBrainDeath = nil
	org.tmpBrainLossBase = nil
	org.tmpBrainLossClock = nil
	org.tmpBrainLossDone = nil
	org.tmpBeatNext = nil
	org.tmpBeatJitter = nil
	org.tmpStemClock = nil
	org.tmpAgonalGap = nil
	org.tmpApnea = nil
	org.fatalDamageQueued = nil
	org.deathCause = nil
	org.incapReason = nil
	org.brainRate = 0
	org.lastBrainSample = nil
	org.postMortemElapsed = nil
	org.postMortemSendTime = nil
	org.postMortemVitals = nil
	org.postMortemStart = nil
	org.circulationLimitTime = nil
	org.terminalHeartbeat = nil
	org.lastWoundsSig = nil
	org.lastArterialWoundsSig = nil
	org.lastObserverSig = nil
	org.lastObserverCriticalSig = nil
	org.nextObserverHeartbeat = nil
	org.woundNetGeneration = (org.woundNetGeneration or 0) + 1
	org.woundNetFlushPending = nil
	org.woundsNetDirty = nil
	org.arterialWoundsNetDirty = nil
	org.mirrorWoundsToDeathRagdoll = nil


	org.blindness = nil
	if IsValid(org.owner) then
		if org.owner:IsPlayer() and org.owner:Alive() then
			org.owner:SetHealth(100)
			org.owner:SetNetVar("wounds",{})
			org.owner:SetNetVar("arterialwounds",{})
			org.lastWoundsSig = "0"
			org.lastArterialWoundsSig = "0"
		end
		org.owner:SetNetVar("zableval_masku", false)
	end
	org.allowholster = false
	org.just_damaged_bone = nil
	org.LodgedEntities = nil
	org.dmgstack = {}
	org.SpawnedBrainChunks = nil
	org.brainSwelling = 0
	org.intracranialPressure = 0
	for _, key in ipairs({
		"_zeroO2Time", "cervicalOxygenLoss", "spine3OxygenLossAt", "spine3OxygenLossWarned", "spine3AcutePain", "spine3AcutePainUntil", "choking", "scubaOxygenActive", "neckslit", "neckslitDeadline", "neckslitWarned", "neckBrainOxygenPenalty", "hypoxiaTime", "heartstoptime", "terminalRhythm", "terminalCirculatoryFailure", "unstableRhythm", "hemorrhagicDecompensation", "hemorrhageCompensation", "hemostaticTreatment", "hypovolemia", "hypovolemicShock", "cardiacArrestMechanicalStart", "cardiacArrestMechanicalInitial", "cardiacRestartUntil", "resuscitationAttemptUntil", "sedativePressureRelief", "drugBradycardia", "critical", "incapacitated", "needfake", "needotrub", "uncon_timer", "overdoseShit", "overdoseNausea", "is_sprayed_at", "brokenribs", "gibdmgstack", "gibhealth", "stamina_damage", "panic", "witnessTrauma", "witnessTraumaAt"
	}) do
		org[key] = nil
	end
end)
hook.Add("Should Fake Up", "organism", function(ply)
	local org = ply.organism
	if hg.IsLimbIncapacitated(org, "lleg") or hg.IsLimbIncapacitated(org, "rleg") then return false end
	local hitImmune = hg.organism.IsHitKnockdownImmune(org)
	if org.seizureActive or org.otrub or org.fake or (not hitImmune and (org.nearpainlimit or org.shock > 40)) or org.spine1 >= hg.organism.fake_spine1 or org.spine2 >= hg.organism.fake_spine2 or org.spine3 >= hg.organism.fake_spine3 or (hg.IsLimbFractured(org, "lleg") and hg.IsLimbFractured(org, "rleg")) and org.berserk <= 0.3 or org.consciousness <= 0.4 then
		return false
	end
end)
local hg_unreliable_nets = ConVarExists("hg_unreliable_nets") and GetConVar("hg_unreliable_nets") or CreateConVar("hg_unreliable_nets", 0, FCVAR_ARCHIVE + FCVAR_SERVER_CAN_EXECUTE, "Toggle unreliable net messages for some of the expensive nets", 0, 1)
util.AddNetworkString("organism_send")
util.AddNetworkString("organism_sendply")
util.AddNetworkString("hg_dislocation_minigame_pain")
util.AddNetworkString("hg_dislocation_minigame_success")
util.AddNetworkString("rem_deathstate_sound")
local CurTime = CurTime
local nullTbl = {}
local limbSegmentNetKeys = {}
for _, limb in ipairs({"lleg", "rleg", "larm", "rarm"}) do
	for _, suffix in ipairs({"_up", "_down", "_up_disl", "_down_disl"}) do
		limbSegmentNetKeys[#limbSegmentNetKeys + 1] = limb .. suffix
	end
end
local hg_developer = ConVarExists("hg_developer") and GetConVar("hg_developer") or CreateConVar("hg_developer", 0, FCVAR_SERVER_CAN_EXECUTE, "Toggle developer mode (enables damage traces)", 0, 1)

-- organism_send net message flags (must match cl_statistics.lua)
local ORG_NET_FORCE = 1        -- force full send (org.owner.fullsend)
local ORG_NET_SPECTATOR_SKIP = 2  -- skip spectator view update
local ORG_NET_MORE_INFO = 3     -- send more info for spectator
local ORG_NET_MERGE = 4         -- merge with existing organism

local function wounds_signature(wounds)
	if not wounds or #wounds == 0 then return "0" end
	local sig = tostring(#wounds)
	for i = 1, #wounds do
		local wound = wounds[i]
		if wound then
			sig = sig .. ":" .. tostring(wound[4]) .. ":" .. tostring(math.Round((wound[1] or 0) * 100)) .. ":" .. tostring(math.Round((wound.bandageCoverage or 0) * 100)) .. ":" .. tostring(wound[7])
		end
	end
	return sig
end
hg.organism.WoundsSignature = wounds_signature
function hg.organism.SyncWoundsNet(org)
	return hg.organism.FlushWoundsNet(org)
end

function hg.organism.SyncArterialWoundsNet(org)
	return hg.organism.FlushArterialWoundsNet(org)
end

local function mirrorWoundsToRagdolls(org, key, wounds)
	local owner = org and org.owner
	if not IsValid(owner) or not owner:IsPlayer() then return end
	local rags = {
		owner.FakeRagdoll,
		owner:GetNWEntity("FakeRagdoll"),
		owner.RagdollDeath,
		owner:GetNWEntity("RagdollDeath"),
	}
	local mirrored = {}
	for _, rag in pairs(rags) do
		if IsValid(rag) and not mirrored[rag] then
			rag:SetNetVar(key, wounds or {})
			mirrored[rag] = true
		end
	end
end

function hg.organism.FlushWoundsNet(org, force, mirrorDeathRagdoll)
	if not org or not IsValid(org.owner) then return end
	local signature = wounds_signature(org.wounds)
	if not force and org.lastWoundsSig == signature then
		if mirrorDeathRagdoll then mirrorWoundsToRagdolls(org, "wounds", org.wounds) end
		return false
	end
	org.lastWoundsSig = signature
	org.owner:SetNetVar("wounds", org.wounds or {})
	mirrorWoundsToRagdolls(org, "wounds", org.wounds)
	return true
end


function hg.organism.FlushArterialWoundsNet(org, force)
	if not org or not IsValid(org.owner) then return end
	local signature = wounds_signature(org.arterialwounds)
	if not force and org.lastArterialWoundsSig == signature then return false end
	org.lastArterialWoundsSig = signature
	org.owner:SetNetVar("arterialwounds", org.arterialwounds or {})
	mirrorWoundsToRagdolls(org, "arterialwounds", org.arterialwounds)
	return true
end

local function scheduleWoundNetFlush(org)
	if not org or org.woundNetFlushPending then return end
	org.woundNetFlushPending = true
	local generation = org.woundNetGeneration or 0
	timer.Simple(0, function()
		if (org.woundNetGeneration or 0) != generation then return end
		org.woundNetFlushPending = nil
		local normalDirty = org.woundsNetDirty
		local arterialDirty = org.arterialWoundsNetDirty
		local mirrorDeathRagdoll = org.mirrorWoundsToDeathRagdoll
		org.woundsNetDirty = nil
		org.arterialWoundsNetDirty = nil
		org.mirrorWoundsToDeathRagdoll = nil
		if normalDirty then hg.organism.FlushWoundsNet(org, false, mirrorDeathRagdoll) end
		if arterialDirty then hg.organism.FlushArterialWoundsNet(org) end
	end)
end

function hg.organism.MarkWoundsNetDirty(org, mirrorDeathRagdoll)
	if not org then return end
	org.woundsNetDirty = true
	org.mirrorWoundsToDeathRagdoll = org.mirrorWoundsToDeathRagdoll or mirrorDeathRagdoll
	scheduleWoundNetFlush(org)
end

function hg.organism.MarkArterialWoundsNetDirty(org)
	if not org then return end
	org.arterialWoundsNetDirty = true
	scheduleWoundNetFlush(org)
end
local poisonOnsetDelay = {poison1 = 20, poison2 = 15, poison3 = 20, poison4 = 20}
function hg.organism.GetPoisonLoad(org)
	local time = CurTime()
	local load = 0
	for key, delay in pairs(poisonOnsetDelay) do
		local started = org[key]
		if isnumber(started) and started + delay < time then load = load + 1 end
	end
	local kcn = org.Poison_KCN
	if istable(kcn) and isnumber(kcn.StartTime) then
		local potency = math.max(tonumber(kcn.Potency) or 1, 0.1)
		if kcn.StartTime + 20 / potency < time then load = load + (potency > 1 and 2 or 1) end
	end
	return load
end

local function send_organism(org, ply, recipientForce, reliable)
	if not IsValid(org.owner) then return end
	hg.organism.EnforceBloodCirculationLimit(org)
	org.poisonLoad = hg.organism.GetPoisonLoad(org)
	local sendtable = {}
	sendtable.tranquilizer = org.tranquilizer
	sendtable.poisonLoad = org.poisonLoad
	sendtable.alive = org.alive
	sendtable.otrub = org.otrub
	sendtable.torsoamputated = org.torsoamputated
	sendtable.owner = org.owner
	sendtable.stamina = org.stamina
	sendtable.immobilization = org.immobilization
	sendtable.adrenaline = org.adrenaline
	sendtable.adrenalineAdd = org.adrenalineAdd
	sendtable.analgesia = org.analgesia
	sendtable.lleg = org.lleg
	sendtable.rleg = org.rleg
	sendtable.rarm = org.rarm
	sendtable.larm = org.larm
	sendtable.chest = org.chest
	sendtable.spine1 = org.spine1
	sendtable.spine2 = org.spine2
	sendtable.spine3 = org.spine3
	sendtable.pelvis = org.pelvis
	sendtable.disorientation = org.disorientation
	sendtable.rehab_dizzy_until = org.rehab_dizzy_until
	sendtable.brain = org.brain
	sendtable.brainFrontal = org.brainFrontal
	sendtable.brainParietal = org.brainParietal
	sendtable.brainTemporal = org.brainTemporal
	sendtable.brainOccipital = org.brainOccipital
	sendtable.brainHemorrhage = org.brainHemorrhage
	sendtable.brainBleedRate = org.brainBleedRate
	sendtable.o2 = org.o2
	sendtable.CO = org.CO
	sendtable.co2 = org.co2
	sendtable.etco2 = org.etco2
	sendtable.blood = org.blood
	sendtable.bloodtype = org.bloodtype
	sendtable.bleed = org.bleed
	sendtable.venousBleed = org.venousBleed
	sendtable.arterialBleed = org.arterialBleed
	sendtable.woundBleedRates = org.woundBleedRates
	sendtable.arterialWoundBleedRates = org.arterialWoundBleedRates
	sendtable.woundPressureMultipliers = org.woundPressureMultipliers
	sendtable.arterialWoundPressureMultipliers = org.arterialWoundPressureMultipliers
	sendtable.hurt = org.hurt
	sendtable.pain = org.pain
	sendtable.shock = org.shock
	sendtable.pulse = org.pulse
	sendtable.heartbeat = org.heartbeat
	sendtable.heartstop = org.heartstop
	sendtable.fibrillation = org.fibrillation
	sendtable.arrhythmia = org.arrhythmia
	sendtable.bloodPressure = org.bloodPressure
	sendtable.systolic = org.systolic
	sendtable.diastolic = org.diastolic
	sendtable.cardiacOutput = org.cardiacOutput
	sendtable.myocardialOxygen = org.myocardialOxygen
	sendtable.perfusion = org.perfusion
	sendtable.cerebralPerfusion = org.cerebralPerfusion
	sendtable.brainoxygen = org.brainoxygen
	sendtable.heartStrain = org.heartStrain
	sendtable.hypertension = org.hypertension
	sendtable.hypotension = org.hypotension
	sendtable.timeValue = org.timeValue
	sendtable.holdingbreath = org.holdingbreath
	sendtable.arteria = org.arteria
	sendtable.aorta = org.aorta
	sendtable.recoilmul = org.recoilmul
	sendtable.aiming_fatigue = org.aiming_fatigue
	sendtable.meleespeed = org.meleespeed
	sendtable.temperature = org.temperature
	sendtable.canmove = org.canmove
	sendtable.fear = org.fear
	sendtable.llegdislocation = org.llegdislocation
	sendtable.rlegdislocation = org.rlegdislocation
	sendtable.rarmdislocation = org.rarmdislocation
	sendtable.larmdislocation = org.larmdislocation
	sendtable.jawdislocation = org.jawdislocation
	sendtable.jaw = org.jaw
	sendtable.teethLost = org.teethLost
	sendtable.llegamputated = org.llegamputated
	sendtable.rlegamputated = org.rlegamputated
	sendtable.rarmamputated = org.rarmamputated
	sendtable.larmamputated = org.larmamputated
	sendtable.lhandamputated = org.lhandamputated
	sendtable.rhandamputated = org.rhandamputated
	sendtable.larmupamputated = org.larmupamputated
	sendtable.rarmupamputated = org.rarmupamputated
	sendtable.llegupamputated = org.llegupamputated
	sendtable.rlegupamputated = org.rlegupamputated
	sendtable.headamputated = org.headamputated
	sendtable.lungsfunction = org.lungsfunction
	sendtable.eyeL = org.eyeL
	sendtable.eyeR = org.eyeR
	sendtable.eyePoppedL = org.eyePoppedL
	sendtable.eyePoppedR = org.eyePoppedR
	sendtable.consciousness = org.consciousness
	sendtable.assimilated = org.assimilated
	sendtable.berserk = org.silentBerserk and 0 or org.berserk
	sendtable.noradrenaline = org.noradrenaline
	sendtable.panicattackadd = org.panicattackadd
	sendtable.panicattack = org.panicattack
	sendtable.adrenalineCrash = org.adrenalineCrash
	sendtable.psycheAnger = org.psycheAnger or 0
	sendtable.seizure = org.seizure
	sendtable.seizureActive = org.seizureActive
	sendtable.seizureStart = org.seizureStart
	sendtable.seizureEnd = org.seizureEnd
	sendtable.convulsing = org.convulsing or false
	sendtable.LodgedEntities = org.LodgedEntities
	sendtable.CantCheckPulse = org.CantCheckPulse
	sendtable.blindness = org.blindness
	sendtable.critical = org.critical
	sendtable.incapacitated = org.incapacitated
	sendtable.deathStateEnd = org.deathStateEnd or 0
	sendtable.incapSoft = org.incapSoft or 0
	sendtable.berserkActive2 = org.silentBerserk and false or org.berserkActive2
	sendtable.noradrenalineActive = org.noradrenalineActive
	sendtable.superfighter = org.superfighter
	sendtable.depression = org.depression
	sendtable.hopelessness = org.hopelessness
	sendtable.desolation = org.desolation
	sendtable.resignation = org.resignation
	sendtable.despairShake = org.despairShake
	sendtable.concussion = org.concussion
	sendtable.nausea = org.nausea
	sendtable.concussion_tinnitus = org.concussion_tinnitus
	for _, key in ipairs({
		"painkiller", "goodmood", "hungry", "satiety", "palpitations", "unstableRhythm", "ecgState",
		"strokeVolume", "strokeRisk", "strokeExposure", "breathObstructed", "painHabit", "stun", "paralyzed", "hypoxiaTime", "intracranialPressure", "peripheralperfusion", "perfusionMoveMul",
		"legstrength", "armstrength", "losing_oxy", "respiratoryArrest", "pneumothorax", "hemothorax", "lungWater", "pneumonia",
		"skull", "chest", "heart", "trachea", "liver", "flank", "gut", "lungsL", "lungsR",
		"spine1", "spine2", "spine3", "spine2stabilized", "spine3stabilized", "spine2splinted", "spine3splinted",
		"spinalBradypnea", "spinalBradycardia", "internalBleed", "internalBleedComplication", "wantToVomit",
		"weight", "maxweight", "ischemia", "hemotransfusionshock", "zerlkers", "zerlkersOverdose", "anger",
		"brainSwelling", "cardiacTamponade", "needle", "respiratoryRate", "bradyapnea", "drugRespiratoryDepression",
		"exertionO2Debt", "circulatoryO2Reserve", "oxygenIntakeAvailable", "vomitInThroat", "otrub", "alive",
		"incapReason", "deathCause", "defibDeathGrace", "brainRate", "uncon_timer", "otrubMinUntil", "fatalDamageQueued",
		"softBrute", "softBurn", "deepBrute", "deepBurn", "permTissue", "muscle", "painStage", "breathLabored",
		"bloodph", "bicarb", "hepaticFailure", "hepaticToxin", "septicShock", "acidosis", "alkalosis", "infection", "antibiotics", "wbc", "leukopenia",
		"simpleMode", "simple", "fever", "paco2", "lactaid", "sepsisSource", "renalFailure", "heatProduction", "shivering", "metabolicDemand", "sweat", "exertionWork", "exertionHeat", "exertionPerfusionDeficit",
		"chronicStrain", "pulseDeficit", "clotBurden", "pulmonaryEmbolism", "streptokinase", "hydration", "hemothoraxL", "hemothoraxR",
		"citrate", "thiamine", "stimulant", "tranexamic_acid", "naloxone", "fearadd", "goodmood", "hopelessness", "desolation", "resignation", "medical_infection",
		"brainFog", "cerebralHypoperfusion", "cerebralFlowMul", "rhabdo", "myoglobin", "hyperkalemia", "peritonitis", "gutPerforation", "uremia", "acidContractility", "catecholamineResponse", "thirst", "regeneratehp", "bodyoxygen"
	}) do
		sendtable[key] = org[key]
	end
	for _, key in ipairs(limbSegmentNetKeys) do
		sendtable[key] = org[key]
	end
	sendtable.cotard = org.cotard or 0
	sendtable.cotardType = org.cotardType or 0
	sendtable.cotardStarted = org.cotardStarted or 0
	net.Start("organism_send", not reliable and hg_unreliable_nets:GetBool())
	net.WriteTable(not hg_developer:GetBool() and sendtable or org)
	net.WriteBool(recipientForce or org.owner.fullsend or false)  -- ORG_NET_FORCE
	net.WriteBool(false)  -- ORG_NET_SPECTATOR_SKIP
	net.WriteBool(true)  -- ORG_NET_MORE_INFO
	net.WriteBool(false)  -- ORG_NET_MERGE
	if IsValid(ply) and ply:IsPlayer() then
		net.Send(ply)
	elseif IsValid(org.owner) then
		local rf = RecipientFilter()
		rf:AddPVS((hg.GetCurrentCharacter(org.owner) or org.owner):GetPos())
		net.Send(rf)
	else
		net.Broadcast()
	end
	if not recipientForce and (org.owner == ply or not IsValid(ply) or not ply:IsPlayer()) then
		org.owner.fullsend = nil
	end
end
local function observerValue(value, precision)
	if isnumber(value) then return math.Round(value / (precision or 1)) end
	if isbool(value) then return value and 1 or 0 end
	if IsValid(value) then return value:EntIndex() end
	return tostring(value)
end

local function lodged_signature(lodged)
	local signature = tostring(#lodged)
	for i = 1, #lodged do
		local entry = lodged[i]
		if entry then
			signature = signature .. ":" .. table.concat({
				observerValue(entry.PhysBoneID), observerValue(entry.BoneName),
				observerValue(entry.model), observerValue(entry.takeent),
				observerValue(entry.modelscale, 0.01),
				observerValue(entry.CrossbowBolt), observerValue(entry.OffsetPos),
				observerValue(entry.OffsetAng)
			}, ",")
		end
	end
	return signature
end

local function limb_segment_signature(org)
	local parts = {}
	for index, key in ipairs(limbSegmentNetKeys) do
		parts[index] = observerValue(org[key], 0.01)
	end
	return table.concat(parts, ",")
end

local function observer_signature(org)
	local o2 = org.o2 or {}
	local lodged = org.LodgedEntities or {}
	return table.concat({
		limb_segment_signature(org),
		observerValue(org.alive), observerValue(org.otrub), observerValue(org.bloodtype),
		observerValue(org.blood, 5), observerValue(org.bleed, 0.01), observerValue(org.pulse, 1),
		observerValue(org.heartbeat, 1), observerValue(org.heartstop), observerValue(org.fibrillation),
		observerValue(org.timeValue, 0.1),
		observerValue(org.arrhythmia, 0.01), observerValue(org.bloodPressure, 1),
		observerValue(org.systolic, 1), observerValue(org.diastolic, 1),
		observerValue(org.cardiacOutput, 0.01), observerValue(org.myocardialOxygen, 0.01),
		observerValue(org.perfusion, 0.01), observerValue(org.cerebralPerfusion, 0.01),
		observerValue(org.brainoxygen, 0.01),
		observerValue(org.heartStrain, 0.01), observerValue(org.hypertension),
		observerValue(org.hypotension), observerValue(org.analgesia, 0.01),
		observerValue(o2[1], 0.1), observerValue(o2[2], 0.1),
		observerValue(o2.regen, 0.01), observerValue(o2.curregen, 0.01), observerValue(org.superfighter),
		observerValue(org.lungsfunction), observerValue(org.eyeL, 0.01), observerValue(org.eyeR, 0.01),
		observerValue(org.lleg, 0.01), observerValue(org.rleg, 0.01),
		observerValue(org.rarm, 0.01), observerValue(org.larm, 0.01),
		observerValue(org.llegdislocation), observerValue(org.rlegdislocation),
		observerValue(org.rarmdislocation), observerValue(org.larmdislocation),
		observerValue(org.jawdislocation), observerValue(org.llegamputated),
		observerValue(org.rlegamputated), observerValue(org.rarmamputated),
		observerValue(org.larmamputated), observerValue(org.lhandamputated),
		observerValue(org.rhandamputated), observerValue(org.larmupamputated),
		observerValue(org.rarmupamputated), observerValue(org.llegupamputated),
		observerValue(org.rlegupamputated), observerValue(org.headamputated),
		observerValue(org.silentBerserk and false or org.berserkActive2), observerValue(org.CantCheckPulse),
		observerValue(org.noradrenalineActive), observerValue(org.panicattackadd, 0.01),
		observerValue(org.panicattack, 0.01), observerValue(org.seizure, 0.01),
		observerValue(org.seizureStart, 0.1), observerValue(org.seizureEnd, 0.1),
		observerValue(org.seizureActive), observerValue(org.brainFrontal, 0.01),
		observerValue(org.brainParietal, 0.01), observerValue(org.brainTemporal, 0.01),
		observerValue(org.brainOccipital, 0.01), observerValue(org.brainHemorrhage, 0.01),
		observerValue(org.brainBleedRate, 0.01), lodged_signature(lodged),
		observerValue(org.strokeVolume, 0.01), observerValue(org.ecgState),
		observerValue(org.cardiacTamponade), observerValue(org.ischemia, 0.01),
		observerValue(org.brainSwelling, 0.01), observerValue(org.intracranialPressure, 0.01),
		observerValue(org.hypoxiaTime, 0.1), observerValue(org.respiratoryArrest),
		observerValue(org.pneumothorax, 0.01), observerValue(org.hemothorax, 0.01),
		observerValue(org.internalBleed, 0.01), observerValue(org.pain, 0.01),
		observerValue(org.shock, 0.01), observerValue(org.consciousness, 0.01),
		observerValue(org.deathStateEnd, 0.1), observerValue(org.critical),
		observerValue(org.incapacitated), observerValue(org.brain, 0.01),
		observerValue(org.co2, 0.1), observerValue(org.cardiacStressExposure, 0.01),
		observerValue(org.hypotensionExposure, 1), observerValue(org.arrhythmiaComplication, 0.01),
		observerValue(org.ventricularTachycardia), observerValue(org.terminalRhythm)
	}, ":")
end

local function observer_critical_signature(org)
	return table.concat({
		observerValue(org.alive), observerValue(org.otrub), observerValue(org.heartstop),
		observerValue(org.fibrillation), observerValue(org.seizureActive),
		observerValue(org.critical), observerValue(org.incapacitated),
		observerValue(org.headamputated), observerValue(org.llegamputated),
		observerValue(org.rlegamputated), observerValue(org.larmamputated),
		observerValue(org.rarmamputated), observerValue(org.llegupamputated),
		observerValue(org.rlegupamputated), observerValue(org.larmupamputated),
		observerValue(org.rarmupamputated)
	}, ":")
end

local function send_bareinfo(org, force, reliable)
	if not IsValid(org.owner) then return end
	hg.organism.EnforceBloodCirculationLimit(org)
	if force == nil then force = true end
	local time = CurTime()
	local signature = observer_signature(org)
	if not force and org.lastObserverSig == signature and (org.nextObserverHeartbeat or 0) > time then return false end
	local sendtable = {}
	sendtable.alive = org.alive
	sendtable.otrub = org.otrub
	sendtable.owner = org.owner
	sendtable.bloodtype = org.bloodtype
	sendtable.blood = org.blood
	sendtable.bleed = org.bleed
	sendtable.venousBleed = org.venousBleed
	sendtable.arterialBleed = org.arterialBleed
	sendtable.woundBleedRates = org.woundBleedRates
	sendtable.arterialWoundBleedRates = org.arterialWoundBleedRates
	sendtable.woundPressureMultipliers = org.woundPressureMultipliers
	sendtable.arterialWoundPressureMultipliers = org.arterialWoundPressureMultipliers
	sendtable.pulse = org.pulse
	sendtable.heartbeat = org.heartbeat
	sendtable.heartstop = org.heartstop
	sendtable.fibrillation = org.fibrillation
	sendtable.arrhythmia = org.arrhythmia
	sendtable.bloodPressure = org.bloodPressure
	sendtable.systolic = org.systolic
	sendtable.diastolic = org.diastolic
	sendtable.cardiacOutput = org.cardiacOutput
	sendtable.strokeVolume = org.strokeVolume
	sendtable.ecgState = org.ecgState
	sendtable.palpitations = org.palpitations
	sendtable.unstableRhythm = org.unstableRhythm
	sendtable.myocardialOxygen = org.myocardialOxygen
	sendtable.perfusion = org.perfusion
	sendtable.cerebralPerfusion = org.cerebralPerfusion
	sendtable.brainoxygen = org.brainoxygen
	sendtable.heartStrain = org.heartStrain
	sendtable.hypertension = org.hypertension
	sendtable.hypotension = org.hypotension
	sendtable.analgesia = org.analgesia
	sendtable.o2 = org.o2
	sendtable.timeValue = org.timeValue
	sendtable.superfighter = org.superfighter
	sendtable.lungsfunction = org.lungsfunction
	sendtable.eyeL = org.eyeL
	sendtable.eyeR = org.eyeR
	sendtable.eyePoppedL = org.eyePoppedL
	sendtable.eyePoppedR = org.eyePoppedR
	sendtable.lleg = org.lleg
	sendtable.rleg = org.rleg
	sendtable.rarm = org.rarm
	sendtable.larm = org.larm
	sendtable.llegdislocation = org.llegdislocation
	sendtable.rlegdislocation = org.rlegdislocation
	sendtable.rarmdislocation = org.rarmdislocation
	sendtable.larmdislocation = org.larmdislocation
	sendtable.jawdislocation = org.jawdislocation
	sendtable.jaw = org.jaw
	sendtable.teethLost = org.teethLost
	sendtable.llegamputated = org.llegamputated
	sendtable.rlegamputated = org.rlegamputated
	sendtable.rarmamputated = org.rarmamputated
	sendtable.larmamputated = org.larmamputated
	sendtable.lhandamputated = org.lhandamputated
	sendtable.rhandamputated = org.rhandamputated
	sendtable.larmupamputated = org.larmupamputated
	sendtable.rarmupamputated = org.rarmupamputated
	sendtable.llegupamputated = org.llegupamputated
	sendtable.rlegupamputated = org.rlegupamputated
	sendtable.headamputated = org.headamputated
	sendtable.LodgedEntities = org.LodgedEntities
	sendtable.berserkActive2 = org.silentBerserk and false or org.berserkActive2
	sendtable.CantCheckPulse = org.CantCheckPulse
	sendtable.noradrenalineActive = org.noradrenalineActive
	sendtable.panicattackadd = org.panicattackadd
	sendtable.panicattack = org.panicattack
	sendtable.adrenalineCrash = org.adrenalineCrash
	sendtable.panicattackActive = org.panicattackActive
	sendtable.panicMode = org.panicMode or false
	sendtable.seizure = org.seizure
	sendtable.seizureActive = org.seizureActive
	sendtable.seizureStart = org.seizureStart
	sendtable.seizureEnd = org.seizureEnd
	sendtable.convulsing = org.convulsing or false
	sendtable.brainFrontal = org.brainFrontal
	sendtable.brainParietal = org.brainParietal
	sendtable.brainTemporal = org.brainTemporal
	sendtable.brainOccipital = org.brainOccipital
	sendtable.brainHemorrhage = org.brainHemorrhage
	sendtable.brainBleedRate = org.brainBleedRate
	sendtable.critical = org.critical
	sendtable.incapacitated = org.incapacitated
	sendtable.deathStateEnd = org.deathStateEnd or 0
	for _, key in ipairs({
		"stamina", "immobilization", "adrenaline", "adrenalineAdd", "pain", "shock", "hurt",
		"pelvis", "chest", "skull", "heart", "gut", "liver", "flank", "trachea",
		"lungsL", "lungsR", "spine1", "spine2", "spine3", "internalBleed", "internalBleedHeal",
		"arteria", "rarmartery", "larmartery", "rlegartery", "llegartery", "aorta",
		"cardiacTamponade", "ischemia", "brainSwelling", "intracranialPressure", "hypoxiaTime",
		"peripheralperfusion", "perfusionMoveMul", "legstrength", "armstrength", "losing_oxy",
		"respiratoryArrest", "pneumothorax", "hemothorax", "lungWater", "pneumonia", "strokeVolume", "ecgState",
		"palpitations", "unstableRhythm", "concussion", "nausea", "consciousness", "temperature",
		"fear", "satiety", "hemotransfusionshock", "weight", "maxweight", "health", "canmove",
		"brain", "co2", "etco2", "CO", "bradyapnea", "respiratoryRate", "oxygenIntakeAvailable",
		"cardiacStressExposure", "hypotensionExposure", "arrhythmiaComplication",
		"ventricularTachycardia", "terminalRhythm", "rhythmRecoveryUntil", "defibDeathGrace",
		"softBrute", "softBurn", "deepBrute", "deepBurn", "permTissue", "muscle", "painStage", "breathLabored",
		"bloodph", "bicarb", "hepaticFailure", "hepaticToxin", "septicShock", "acidosis", "alkalosis", "infection", "antibiotics", "wbc", "leukopenia",
		"simpleMode", "simple", "fever", "paco2", "lactaid", "sepsisSource", "renalFailure", "heatProduction", "shivering", "metabolicDemand", "sweat", "exertionWork", "exertionHeat", "exertionPerfusionDeficit",
		"chronicStrain", "pulseDeficit", "clotBurden", "pulmonaryEmbolism", "streptokinase", "hydration", "hemothoraxL", "hemothoraxR",
		"citrate", "thiamine", "stimulant", "tranexamic_acid", "naloxone", "fearadd", "goodmood", "hopelessness", "desolation", "resignation", "medical_infection",
		"brainFog", "cerebralHypoperfusion", "cerebralFlowMul", "rhabdo", "myoglobin", "hyperkalemia", "peritonitis", "gutPerforation", "uremia", "acidContractility", "catecholamineResponse", "thirst", "regeneratehp", "bodyoxygen"
	}) do
		sendtable[key] = org[key]
	end
	for _, key in ipairs(limbSegmentNetKeys) do
		sendtable[key] = org[key]
	end
	sendtable.depression = org.depression

	local rf = RecipientFilter()
	rf:AddPVS((hg.GetCurrentCharacter(org.owner) or org.owner):GetPos())
	if org.owner:IsPlayer() then rf:RemovePlayer(org.owner) end
	net.Start("organism_send", not reliable and hg_unreliable_nets:GetBool())
	net.WriteTable(not hg_developer:GetBool() and sendtable or org)
	net.WriteBool(force or org.owner.fullsend or false)  -- ORG_NET_FORCE
	net.WriteBool(true)  -- ORG_NET_SPECTATOR_SKIP
	net.WriteBool(false)  -- ORG_NET_MORE_INFO
	net.WriteBool(false)  -- ORG_NET_MERGE
	net.Send(rf)
	org.lastObserverSig = signature
	org.lastObserverCriticalSig = observer_critical_signature(org)
	org.nextObserverHeartbeat = time + 4
	return true
end
hg.send_organism = send_organism
hg.send_bareinfo = send_bareinfo

function hg.organism.GetResilience(org)
	if not org then return 0 end

	local zerlkers = math.Clamp(org.zerlkers or 0, 0, 1)
	local adrenaline = math.Clamp((org.adrenaline or 0) / 1.5, 0, 1)
	local rage = hg.GetAngerShield(org) * hg.PsycheCombat.angerResilience
	return math.max(zerlkers, adrenaline, rage) - math.Clamp((tonumber(org.depressionSuccumb) or 0) + (tonumber(org.despairSuccumb) or 0), 0, 0.6)
end

local adrenalineBraceGroups = {
	[HITGROUP_CHEST] = true,
	[HITGROUP_STOMACH] = true,
	[HITGROUP_LEFTARM] = true,
	[HITGROUP_RIGHTARM] = true,
	[HITGROUP_HEAD] = 0.6,
}

function hg.organism.AdrenalineBrace(org, hitgroup)
	local groupMul = hitgroup == nil and 1 or adrenalineBraceGroups[hitgroup]
	if not org or not groupMul then return 0 end
	groupMul = groupMul == true and 1 or groupMul
	local panic = hg.GetPanicLevel and hg.GetPanicLevel(org) or 0
	local shockFade = 1 - math.Clamp(((org.shock or 0) - 30) / 30, 0, 1)
	return math.max(hg.organism.GetResilience(org), panic, 0) * 0.8 * groupMul * shockFade
end

function hg.organism.IsHitKnockdownImmune(org)
	if not org then return false end
	return (org.zerlkers or 0) > 0 or (org.adrenaline or 0) >= 3
end

local BRACE_ANNOUNCE_COOLDOWN = 5
local BRACE_ANNOUNCE_COLOR = Color(120, 175, 255)

function hg.organism.AnnounceBrace(org, what)
	local owner = org and org.owner
	if not IsValid(owner) or not owner:IsPlayer() or not owner:Alive() then return end

	local now = CurTime()
	if (org.braceAnnounceAt or 0) > now then return end
	org.braceAnnounceAt = now + BRACE_ANNOUNCE_COOLDOWN

	local stimulants = math.Clamp(org.zerlkers or 0, 0, 1)
	local adrenaline = math.Clamp((org.adrenaline or 0) / 1.5, 0, 1)
	local rage = hg.GetAngerShield(org) * hg.PsycheCombat.angerResilience
	local panic = hg.GetPanicLevel and hg.GetPanicLevel(org) or 0

	local broken = what == "break"
	local text
	if stimulants > 0 and stimulants >= adrenaline and stimulants >= rage then
		text = broken and "Whatever is in your blood numbs the break and keeps you up." or "Whatever is in your blood keeps you on your feet."
	elseif adrenaline >= rage and adrenaline >= panic then
		text = broken and "Adrenaline numbs the broken bone and you stay on your feet." or "Adrenaline keeps you on your feet."
	elseif rage >= panic then
		text = broken and "Your rage keeps the broken bone from dropping you." or "Your rage keeps you on your feet."
	else
		text = broken and "Panic keeps you moving on the broken bone." or "Panic keeps your legs moving."
	end

	owner:Thought(text, BRACE_ANNOUNCE_COOLDOWN, "hggood_brace", 0, BRACE_ANNOUNCE_COLOR)
end

function hg.organism.GetZerlkersResistance(org)
	if not org or (org.zerlkersOverdose or 0) > 0 then return 0 end
	return math.Clamp(org.zerlkers or 0, 0, 1)
end

function hg.organism.SetDeathCause(org, cause)
	if not org or org.deathCause then return end
	org.deathCause = cause

	local o2 = istable(org.o2) and org.o2 or {}
	local snapshot = string.format("[organism] %s died: %s | incap=%s brain=%.3f brainRate=%.4f/s brainO2=%.3f cerebralPerf=%.3f o2=%.1f/%.1f co2=%.1f CO=%.2f heartstop=%s fib=%s pulse=%.0f bp=%.0f blood=%.0f trachea=%.2f needle=%s spine2=%.2f spine3=%.2f unconFor=%.1fs",
		IsValid(org.owner) and (org.owner.Nick and org.owner:Nick() or tostring(org.owner)) or "?",
		cause, tostring(org.incapReason or "-"), org.brain or 0, org.brainRate or 0, org.brainoxygen or 1, org.cerebralPerfusion or 1,
		o2[1] or 0, o2.range or 0, org.co2 or 0, org.CO or 0, tostring(org.heartstop), tostring(org.fibrillation),
		org.pulse or 0, org.bloodPressure or 0, org.blood or 0, org.trachea or 0, tostring(org.needle), org.spine2 or 0, org.spine3 or 0, org.uncon_timer or 0)

	MsgN(snapshot)
end

function hg.organism.KillFatalBrainDamage(org, silent)
	if not org or org.fatalBrainDeath then return false end
	if org.tmpBrainLossBase and not org.tmpBrainLossDone then return true end

	local owner = org.owner
	if not silent and IsValid(owner) then
		local char = hg.GetCurrentCharacter(owner)
		local pos = IsValid(char) and char:GetPos() or owner:GetPos()
		local bone = IsValid(char) and char:LookupBone("ValveBiped.Bip01_Head1")
		if bone then pos = char:GetBonePosition(bone) or pos end
		sound.Play("gore/headshot/headshot" .. math.random(1, 5) .. ".wav", pos, 85, 100, 1)
	end

	if not org.tmpBrainLossDone and org.alive ~= false and IsValid(owner) and owner:IsPlayer() and owner:Alive() then
		org.tmpBrainLossBase = {
			heartbeat = tonumber(org.heartbeat) or 70,
			bloodPressure = tonumber(org.bloodPressure) or 90,
			systolic = tonumber(org.systolic) or 120,
			diastolic = tonumber(org.diastolic) or 80,
			cardiacOutput = tonumber(org.cardiacOutput) or 1,
			strokeVolume = tonumber(org.strokeVolume) or 1,
		}
		org.tmpBrainLossClock = 0
		org.needotrub = true
		return true
	end

	hg.organism.SetDeathCause(org, "fatal brain damage (brain >= " .. hg.organism.BRAIN_DEATH .. " or fatal head hit)")
	org.fatalBrainDeath = true
	org.alive = false
	org.needotrub = false
	org.otrub = false
	org.incapacitated = false
	hg.organism.BeginPostMortemDecay(org)

	if IsValid(owner) and owner:IsPlayer() and owner:Alive() then
		owner:Kill()
	end

	return true
end

local function tmpBrainLossSpeed(org, cfg)
	local tmpBleedK = math.max(
		math.Clamp((tonumber(org.bleed) or 0) / cfg.heavyBleed, 0, 1),
		math.Clamp((cfg.bleedBloodStart - (tonumber(org.blood) or 5000)) / (cfg.bleedBloodStart - cfg.bleedBloodFull), 0, 1))
	local o2 = org.o2
	local tmpO2Frac = istable(o2) and (tonumber(o2[1]) or 0) / math.max(tonumber(o2.range) or 30, 1) or 1
	local tmpO2K = math.Clamp((cfg.lowO2Start - tmpO2Frac) / (cfg.lowO2Start - cfg.lowO2Full), 0, 1)
	return 1 + math.max(tmpBleedK, tmpO2K) * (cfg.stressSpeedMax - 1)
end

function hg.organism.TmpBrainstemBreath(org, timeValue)
	local cfg = hg.organism.TMP_BRAINLOSS
	local tmpState = 0
	if org.tmpBrainLossBase then
		tmpState = 2
	elseif (tonumber(org.brain) or 0) >= cfg.stemPartial and not (hg.organism.IsBrainDamageIgnored and hg.organism.IsBrainDamageIgnored(org)) then
		org.tmpStemClock = (org.tmpStemClock or 0) + (timeValue or 0) * tmpBrainLossSpeed(org, cfg)
		local tmpProgress = org.tmpStemClock / cfg.gaspWindow
		if tmpProgress < 1 then
			tmpState = 1
			org.tmpAgonalGap = math.Rand(cfg.gaspGap[1], cfg.gaspGap[2]) * (1 + tmpProgress * cfg.gaspGapStretch)
			org.respiratoryRate = math.Round(Lerp(tmpProgress, cfg.gaspRateStart, cfg.gaspRateEnd))
		else
			tmpState = 2
		end
	else
		org.tmpStemClock = nil
	end

	if tmpState ~= 1 then org.tmpAgonalGap = nil end
	org.tmpApnea = tmpState == 2
	if org.tmpApnea then org.respiratoryRate = 0 end
	return tmpState
end

function hg.organism.TmpBrainLossHeart(org, timeValue)
	local tmpBase = org.tmpBrainLossBase
	if not tmpBase or org.tmpBrainLossDone or org.alive == false then return end

	local cfg = hg.organism.TMP_BRAINLOSS
	org.tmpBrainLossClock = (org.tmpBrainLossClock or 0) + (timeValue or 0) * tmpBrainLossSpeed(org, cfg)
	local tmpClock = org.tmpBrainLossClock
	local tmpRate = cfg.intrinsicRate

	org.needotrub = true
	org.consciousness = 0
	org.heartstop = false

	if tmpClock < cfg.pressureFallTime then
		local tmpK = tmpClock / cfg.pressureFallTime
		local tmpFall = (1 - tmpK) ^ cfg.pressureFallExp
		org.heartbeat = Lerp(tmpK, tmpBase.heartbeat, tmpRate)
		org.pulse = org.heartbeat * math.min(tmpFall * cfg.palpableK, 1)
		org.bloodPressure = tmpBase.bloodPressure * tmpFall
		org.systolic = math.Round(tmpBase.systolic * tmpFall)
		org.diastolic = math.Round(tmpBase.diastolic * tmpFall)
		org.cardiacOutput = tmpBase.cardiacOutput * tmpFall
		org.strokeVolume = tmpBase.strokeVolume * tmpFall
		org.ecgState = "normal_sinus"
		return
	end

	org.pulse = 0
	org.bloodPressure = 0
	org.systolic = 0
	org.diastolic = 0
	org.cardiacOutput = 0
	org.strokeVolume = 0

	if tmpClock < cfg.peaEndTime then
		org.heartbeat = tmpRate
		org.ecgState = "pea"
		return
	end

	local tmpK = (tmpClock - cfg.peaEndTime) / cfg.dyingTime
	if tmpK < 1 then
		local now = CurTime()
		if (org.tmpBeatNext or 0) <= now then
			org.tmpBeatJitter = math.Rand(1 - cfg.dyingJitter, 1 + cfg.dyingJitter)
			org.tmpBeatNext = now + 60 / math.max(tmpRate * (1 - tmpK), 5)
		end
		org.heartbeat = tmpRate * (1 - tmpK) * (org.tmpBeatJitter or 1)
		org.ecgState = "pea"
		return
	end

	org.heartbeat = 0
	org.ecgState = "asystole"
	org.heartstop = true
	org.tmpBrainLossDone = true
	hg.organism.KillFatalBrainDamage(org, true)
end

hg.organism.postMortemCascadeTime = 30
hg.organism.postMortemO2Cascade = {5, 25}
hg.organism.postMortemCascade = {
	{"pulse", 0, 8},
	{"cardiacOutput", 0, 8},
	{"strokeVolume", 0, 8},
	{"heartbeat", 0, 10},
	{"bloodPressure", 1, 11},
	{"systolic", 1, 11},
	{"diastolic", 1, 11},
	{"peripheralperfusion", 2, 10},
	{"perfusion", 2, 12},
	{"cerebralPerfusion", 2, 12},
	{"brainoxygen", 3, 19},
	{"brainoxygenTarget", 3, 19},
	{"myocardialOxygen", 4, 16},
	{"bodyoxygen", 5, 23},
}

function hg.organism.BeginPostMortemDecay(org, timeValue)
	if not org then return end

	org.alive = false
	org.otrub = true
	org.incapacitated = true
	org.heartstop = true
	org.mechanicalPulseCapture = 0
	org.pulseDeficit = 0
	org.oxygenIntakeAvailable = false
	org.lungsfunction = false

	local cascade = hg.organism.postMortemCascade
	local o2 = org.o2
	local now = CurTime()
	local initial = org.postMortemVitals
	if not initial then
		initial = {o2 = o2 and tonumber(o2[1]) or 0}
		for _, entry in ipairs(cascade) do
			initial[entry[1]] = tonumber(org[entry[1]]) or 0
		end
		org.postMortemVitals = initial
		org.postMortemStart = now
	end

	local elapsed = math.max(now - (org.postMortemStart or now), 0)
	for _, entry in ipairs(cascade) do
		local key = entry[1]
		org[key] = initial[key] * (1 - math.Clamp((elapsed - entry[2]) / entry[3], 0, 1))
	end
	org.systolic = math.Round(org.systolic)
	org.diastolic = math.Round(org.diastolic)
	org.ecgState = org.heartbeat < 1 and "asystole" or "pea"

	if o2 then
		local o2Cascade = hg.organism.postMortemO2Cascade
		o2[1] = initial.o2 * (1 - math.Clamp((elapsed - o2Cascade[1]) / o2Cascade[2], 0, 1))
		o2.curregen = 0
	end
	org.postMortemElapsed = (org.postMortemElapsed or 0) + math.max(timeValue or 0, 0)
end

hook.Add("Org PostMortem Think", "Main", function(owner, org, timeValue)
	hg.organism.BeginPostMortemDecay(org, timeValue)

	local now = CurTime()
	if (org.postMortemSendTime or 0) > now then return end
	org.postMortemSendTime = now + ((now - (org.postMortemStart or now)) < hg.organism.postMortemCascadeTime and 0.5 or 1)
	send_bareinfo(org, true, true)
end)

local META = FindMetaTable("Player")
function META:IsBerserk()
	if !IsValid(self) then return false end
	if self:IsPlayer() and not self:Alive() then return false end
	local org = self.organism
	return org and (org.berserkActive2 or false) or false
end
function META:IsStimulated()
	if !IsValid(self) then return false end
	if self:IsPlayer() and not self:Alive() then return false end
	local org = self.organism
	return org and (org.noradrenalineActive or false) or false
end
local META2 = FindMetaTable("Entity")
function META2:IsBerserk()
	return false
end
function META2:IsStimulated()
	return false
end
function hg.organism.MarkPanicGunfight(org, duration)
	if not org then return end
	org.panicGunfightUntil = math.max(org.panicGunfightUntil or 0, CurTime() + (duration or panicattack_gunfight_hold_time))
end

local function panic_has_usable_firearm(org)
	local owner = org.owner
	if not IsValid(owner) or not owner:IsPlayer() or not owner:Alive() or org.otrub or org.canmove == false then return false end
	local wep = owner:GetActiveWeapon()
	if not IsValid(wep) or not wep:IsWeapon() then return false end

	local primary = wep.Primary or {}
	local ammoName = primary.Ammo
	local clip = wep.Clip1 and wep:Clip1() or -1
	local maxClip = wep.GetMaxClip1 and wep:GetMaxClip1() or -1
	local hasFirearmAmmo = isstring(ammoName) and ammoName != "" and string.lower(ammoName) != "none"
	if not wep.ishgweapon and maxClip <= 0 then return false end
	if clip <= 0 and not hasFirearmAmmo then return false end

	if wep.GetHandSupportState then
		local support = wep:GetHandSupportState(owner)
		if support and (support.supportHands or 0) <= 0 then return false end
	end
	if clip > 0 then return true end

	local ammoType = wep.GetPrimaryAmmoType and wep:GetPrimaryAmmoType() or -1
	if hasFirearmAmmo and owner:GetAmmoCount(ammoName) > 0 then return true end
	return ammoType >= 0 and owner:GetAmmoCount(ammoType) > 0
end

local function panic_has_sustained_fear(org)
	local since = org.panicSustainedFearSince or 0
	return since > 0 and since <= CurTime() - panicattack_sustained_fear_time
end

local function panic_has_gunfight_protection(org)
	return (org.panicGunfightUntil or 0) > CurTime() and panic_has_usable_firearm(org) and not panic_has_sustained_fear(org)
end

local function apply_panic_disabled_stress(org, amount)
	if org.otrub then return end
	org.fearadd = math.min((org.fearadd or 0) + math.Clamp(amount * 2.5, 0.04, 0.6), 3)
end

local function panic_threat_adrenaline_spike(org, amount)
	local spike = math.Clamp(amount * 1.5, panicattack_threat_adrenaline_min, panicattack_threat_adrenaline_max) * hg.organism.GetAdrenalineGainMul(org)
	org.adrenalineAdd = math.max(org.adrenalineAdd or 0, math.min((org.adrenalineAdd or 0) + spike, panicattack_threat_adrenaline_cap))
end

function hg.organism.AddPanicAttack(org, amount, silent, combatEvent, ignoreGunfightProtection, universalStressApplied, unshieldedStress)
	if not org then return 0 end
	if IsValid(org.owner) and org.owner.HasTrait and (org.owner:HasTrait("gurajchaka_child") or org.owner:HasTrait("apathetic")) then return 0 end
	if (org.fury13 or 0) > 0 then
		org.panicattackadd = 0
		org.panicattack = 0
		org.panicattackActive = false
		org.panicAdrenalineUntil = 0
		return 0
	end
	if not isnumber(amount) or amount <= 0 then return org.panicattackadd or 0 end
	if IsValid(org.owner) and org.owner.GetTraitMultiplier then amount = amount * org.owner:GetTraitMultiplier("panic_gain", 1) end
	if hg.organism.PsychePanicGainMul then amount = amount * hg.organism.PsychePanicGainMul(org, combatEvent) end
	if combatEvent then
		hg.organism.MarkPanicGunfight(org)
		if (org.panicLastHit or 0) > CurTime() - panicattack_streak_window then
			amount = amount * (1 + math.min(org.panicHitStreak or 0, panicattack_streak_max) * panicattack_streak_step)
		end
		panic_threat_adrenaline_spike(org, amount)
		local K = hg.PsycheCombat
		local owner = org.owner
		local fightChance = hg.organism.GetFightLean(org)
		if hg.organism.RileAnger and math.Rand(0, 1) < fightChance then
			local att = IsValid(owner) and owner.lastPanicAttacker
			hg.organism.RileAnger(org, math.min(amount * 1.5, 0.3), 0, IsValid(att) and att:IsPlayer() and att or nil)
			return org.panicattackadd or 0
		end
		ignoreGunfightProtection = true
		if hg.organism.AddDepression then hg.organism.AddDepression(org, amount * K.fightDepressionMul, "fight") end
	end
	if CurTime() < (org.betaBlockerUntil or 0) then amount = amount * hg.PsycheCombat.betaBlockMul end
	local disabledStress = not hg_panic:GetBool() and not universalStressApplied
	if disabledStress and unshieldedStress then apply_panic_disabled_stress(org, amount) end
	local goodmood = math.Clamp(tonumber(org.goodmood) or 0, 0, 1)
	if goodmood > 0 then
		local absorbed = math.min(amount, goodmood / 2.5)
		org.goodmood = math.max(goodmood - absorbed * 2.5, 0)
		amount = amount - absorbed
		if amount <= 0 then return org.panicattackadd or 0 end
	end
	if disabledStress and not unshieldedStress then apply_panic_disabled_stress(org, amount) end
	if not ignoreGunfightProtection and panic_has_gunfight_protection(org) then return org.panicattackadd or 0 end
	if silent and IsValid(org.owner) and org.owner:IsPlayer() and (org.owner.lastKillTime or 0) > CurTime() - 4 then
		return org.panicattackadd or 0
	end
	if math.random(panicattack_gain_chance) != 1 then return org.panicattackadd or 0 end
	org.panicattackadd = math.Clamp((org.panicattackadd or 0) + math.min(amount * panicattack_gain_mul, panicattack_event_cap), 0, 1)
	org.panicLastGain = CurTime()
	return org.panicattackadd
end

function hg.organism.PanicGrenadeThreat(grenade)
	if not IsValid(grenade) or grenade.Exploded or not grenade.timer then return end
	local pos = grenade:WorldSpaceCenter()
	local owner = IsValid(grenade.owner) and grenade.owner or nil
	grenade.panicThreatTargets = grenade.panicThreatTargets or {}

	for _, ply in player.Iterator() do
		if ply == owner or not ply:Alive() or not ply.organism or ply.organism.otrub then continue end
		local distance = ply:EyePos():Distance(pos)
		if distance > panicattack_grenade_radius then continue end
		if grenade.panicThreatTargets[ply] and grenade.panicThreatTargets[ply] > CurTime() then continue end
		local direction = pos - ply:EyePos()
		if ply:GetAimVector():Dot(direction:GetNormalized()) < 0.3 then continue end
		local character = hg.GetCurrentCharacter(ply)
		local trace = util.TraceLine({
			start = ply:EyePos(),
			endpos = pos,
			filter = {ply, character, grenade, owner},
			mask = MASK_SHOT
		})
		if trace.Hit then continue end
		local amount = math.Clamp(math.Remap(distance, 70, panicattack_grenade_radius, 0.22, 0.05), 0.05, 0.22)
		hg.organism.AddPanicAttack(ply.organism, amount, true, false, true)
		grenade.panicThreatTargets[ply] = CurTime() + 1.25
	end
end

function hg.organism.PanicFlyingObjectThreat(object, thrower, velocity)
	if not IsValid(object) or not isvector(velocity) or velocity:Length() < 350 then return end
	local pos = object:WorldSpaceCenter()
	local direction = velocity:GetNormalized()
	object.panicFlybyTargets = object.panicFlybyTargets or {}

	for _, ply in player.Iterator() do
		if ply == thrower or not ply:Alive() or not ply.organism or ply.organism.otrub then continue end
		if object.panicFlybyTargets[ply] and object.panicFlybyTargets[ply] > CurTime() then continue end
		local distance, closest = util.DistanceToLine(pos - direction * 120, pos + direction * 180, ply:EyePos())
		if distance > 90 or closest:DistToSqr(ply:EyePos()) > 600 ^ 2 then continue end
		local character = hg.GetCurrentCharacter(ply)
		local trace = util.TraceLine({
			start = closest,
			endpos = ply:EyePos(),
			filter = {object, thrower, ply, character},
			mask = MASK_SHOT
		})
		if trace.Hit then continue end
		local amount = math.Clamp(math.Remap(distance, 15, 90, 0.14, 0.045), 0.045, 0.14)
		hg.organism.AddPanicAttack(ply.organism, amount, true, true, true)
		object.panicFlybyTargets[ply] = CurTime() + 1.25
	end
end
function hg.organism.AddSeizure(org, amount)
	if not org then return 0 end
	if not isnumber(amount) or amount <= 0 then return org.seizure or 0 end
	if (org.seizureSuppressedUntil or 0) > CurTime() then return org.seizure or 0 end
	org.seizure = math.Clamp((org.seizure or 0) + amount, 0, 1)
	return org.seizure
end

function hg.organism.AddHeadTraumaSeizureRisk(org, concussionGain, impactDamage)
	if not org or org.seizureActive or (org.seizureSuppressedUntil or 0) > CurTime() then return false end

	concussionGain = math.max(tonumber(concussionGain) or 0, 0)
	if concussionGain < seizure_head_trauma_min_concussion then return false end

	local time = CurTime()
	if time - (org.seizureHeadTraumaStart or 0) > seizure_head_trauma_window then
		org.seizureHeadTraumaStart = time
		org.seizureHeadTraumaHits = 0
	end

	org.seizureHeadTraumaHits = (org.seizureHeadTraumaHits or 0) + 1
	local concussionSeverity = math.Clamp((org.concussion or 0) + (org.concussion_onset or 0), 0, 6)
	local impactSeverity = math.Clamp(tonumber(impactDamage) or 0, 0, 8)
	local chance = math.Clamp(
		(concussionSeverity - 1.75) * 0.07
		+ (concussionGain - seizure_head_trauma_min_concussion) * 0.05
		+ (impactSeverity - 1.5) * 0.025
		+ ((org.seizureHeadTraumaHits or 1) - 1) * 0.06
		+ math.Clamp((org.brain or 0) * 0.08, 0, 0.08),
		0,
		0.5
	)

	if chance > 0 and math.Rand(0, 1) < chance then
		hg.organism.AddSeizure(org, 1)
		return true
	end

	return false
end

local function getSeizureLobeDamage(org)
	return math.Clamp((org.brainFrontal or 0) + (org.brainParietal or 0) + (org.brainTemporal or 0) + (org.brainOccipital or 0), 0, 1)
end

hg.organism.convulsionConfig = {
	rollDelay = 3,
	riskStart = 0.25,
	chanceMin = 0.03,
	chanceMax = 0.25,
	recoveryRisk = 0.1,
	brainStart = hg.organism.BRAIN_COMA,
	brainFull = 0.7,
	brainChanceMin = 0.05,
	brainChanceMax = 0.5,
	brainQuicken = 3,
	brainQuickenMaxRate = 0.05,
	maxDuration = 45,
	seizureBrainDamage = 0.012,
	hypoxiaBrainRate = 1 / 300,
	hypoxiaPenalty = 0.35,
	mannitolBlock = 0.25,
	mannitolBrainShield = 1.6,
	mannitolCureProgress = 15,
	soundMin = 5,
	soundMax = 9,
	otrubDelayMin = 1,
	otrubDelayMax = 3,
	sounds = {"rotten_agony/convulse1.ogg", "rotten_agony/convulse2.ogg"}
}

hg.organism.seizureBurdenConfig = {
	max = 4,
	brainFull = 0.5,
	bloodStart = 3000,
	bloodRange = 1000,
	severityPer = 0.25,
	durationPer = 18,
	extendStep = 0.25,
	damageStart = 1,
	damageRate = 0.002
}

function hg.organism.GetSeizureBurden(org, ignoreBrainDamage)
	local cfg = hg.organism.seizureBurdenConfig
	local burden = (tonumber(org.seizureStress) or 0)
		+ math.Clamp(tonumber(org.acidosis) or 0, 0, 1)
		+ math.Clamp(tonumber(org.hypertensiveEmergency) or 0, 0, 1)
		+ math.Clamp((cfg.bloodStart - (tonumber(org.blood) or 5000)) / cfg.bloodRange, 0, 1)
	if not ignoreBrainDamage then
		local damage = math.max(org.brain or 0, getSeizureLobeDamage(org), org.brainHemorrhage or 0, org.intracranialPressure or 0, (org.brainSwelling or 0) * 0.8)
		burden = burden + math.Clamp(damage / cfg.brainFull, 0, 1)
	end
	return math.min(burden, cfg.max)
end

function hg.organism.TickSeizureBurden(org, timeValue, ignoreBrainDamage)
	local cfg = hg.organism.seizureBurdenConfig
	local previous = org.seizureBurden or 0
	local burden = math.max(previous, hg.organism.GetSeizureBurden(org, ignoreBrainDamage))
	org.seizureBurden = burden
	org.seizureSeverity = math.min((org.seizureSeverity or 0.2) + (burden - previous) * cfg.severityPer, 1)

	local added = burden - (org.seizureTimedBurden or burden)
	if added >= cfg.extendStep then
		org.seizureTimedBurden = burden
		if not org.convulsing then
			org.seizureEnd = (org.seizureEnd or CurTime()) + added * cfg.durationPer
			org.seizureFakeCooldownEnd = org.seizureEnd
		end
	end

	if ignoreBrainDamage or burden <= cfg.damageStart then return end
	local mannitolK = math.Clamp((org.mannitol or 0) / 4, 0, 1)
	local shield = math.Clamp(1 - mannitolK * hg.organism.convulsionConfig.mannitolBrainShield, 0, 1)
	org.brain = math.min((org.brain or 0) + timeValue * (burden - cfg.damageStart) * cfg.damageRate * shield, 1)
	org.convulsionLastBrain = org.brain
end

local function apply_seizure_pose(rag, org)
	if hg.applySeizurePostureToRagdoll then hg.applySeizurePostureToRagdoll(rag, org) end
end
local function stop_seizure(owner, org)
	local wasActive = org.seizureActive
	local seizureFakeCooldownEnd = tonumber(org.seizureFakeCooldownEnd) or tonumber(org.seizureEnd) or 0
	org.convulsing = false
	org.convulsionCure = 0
	org.seizure = 0
	org.seizureActive = false
	org.seizureStart = 0
	org.seizureSeverity = nil
	org.seizureBurden = 0
	org.seizureTimedBurden = nil
	org.seizureEnd = 0
	org.seizureFakeCooldownEnd = 0
	org.seizureOtrubAt = nil
	org.nextSeizureSpasm = 0
	if wasActive then
		org.seizureSuppressedUntil = math.max(org.seizureSuppressedUntil or 0, CurTime() + seizure_recovery_duration)
	end
	if wasActive and IsValid(owner) and owner:IsPlayer() and owner:Alive() then
		if (owner.fakecd or 0) <= seizureFakeCooldownEnd then owner.fakecd = CurTime() end
		owner.fullsend = true
		send_organism(org, owner)
	end
end

function hg.organism.SuppressSeizure(org, duration)
	if not org then return end

	duration = math.max(tonumber(duration) or 0, 0)
	org.seizureSuppressedUntil = math.max(org.seizureSuppressedUntil or 0, CurTime() + duration)
	stop_seizure(org.owner, org)
end

local function start_seizure(owner, org)
	if org.seizureActive or (org.seizureSuppressedUntil or 0) > CurTime() or not IsValid(owner) or not owner:IsPlayer() or not owner:Alive() then return end
	local time = CurTime()
	local severity = math.Clamp(math.max(org.brain or 0, getSeizureLobeDamage(org)), 0, 1)
	local ignoreBrainDamage = hg.organism.IsBrainDamageIgnored and hg.organism.IsBrainDamageIgnored(org)
	local burdenConfig = hg.organism.seizureBurdenConfig
	local burden = hg.organism.GetSeizureBurden(org, ignoreBrainDamage)
	org.seizure = 1
	org.seizureActive = true
	org.seizureStart = time
	org.seizureBurden = burden
	org.seizureTimedBurden = burden
	org.seizureSeverity = math.Clamp(severity + burden * burdenConfig.severityPer, 0.2, 1)
	org.seizureEnd = time + seizure_min_duration + (seizure_max_duration - seizure_min_duration) * severity + burden * burdenConfig.durationPer
	org.seizureFakeCooldownEnd = org.seizureEnd
	org.nextSeizureSpasm = time
	org.seizureOtrubAt = time + (org.seizureEnd - time) * math.Rand(0.5, 1)
	org.needfake = true
	if not ignoreBrainDamage then
		org.brain = math.min((org.brain or 0) + hg.organism.convulsionConfig.seizureBrainDamage * (1 + burden), 1)
	end
	owner.fullsend = true
	send_organism(org, owner)
end

function hg.organism.GetConvulsionRisk(org, ignoreBrainDamage)
	local risk = 0
	if not ignoreBrainDamage then
		risk = math.Clamp(math.Remap(org.brain or 0, 0.3, 0.7, 0, 1), 0, 1)
	end
	risk = math.max(risk, math.Clamp((0.28 - (org.brainoxygen or 1)) / 0.28, 0, 1))
	local bleedoutDeathBlood = hg.organism.BLEEDOUT_DEATH_BLOOD or 2000
	risk = math.max(risk, math.Clamp((3000 - (org.blood or 5000)) / (3000 - bleedoutDeathBlood), 0, 1))
	if org.heartstop then risk = math.max(risk, 0.8) end
	if org.incapacitated then risk = math.max(risk, 0.5) end
	if org.otrub and risk >= 0.15 then
		risk = math.min(risk + math.Clamp(((org.uncon_timer or 0) - 30) / 120, 0, 0.5), 1)
	end
	return risk
end

function hg.organism.StartConvulsion(owner, org)
	if org.convulsing then return end
	local time = CurTime()
	if not org.seizureActive then start_seizure(owner, org) end
	if not org.seizureActive then return end
	local cfg = hg.organism.convulsionConfig
	org.convulsing = true
	org.seizureSeverity = math.max(org.seizureSeverity or 0, 0.85)
	org.convulsionStart = time
	org.convulsionLastBrain = org.brain or 0
	org.convulsionCure = 0
	org.nextConvulsionSound = 0
	org.seizureOtrubAt = math.min(tonumber(org.seizureOtrubAt) or math.huge, time + math.Rand(cfg.otrubDelayMin, cfg.otrubDelayMax))
	org.seizureEnd = time + seizure_min_duration
	org.seizureFakeCooldownEnd = org.seizureEnd
	owner.fullsend = true
end

function hg.organism.TickConvulsion(owner, org, timeValue, ignoreBrainDamage)
	if not IsValid(owner) or not owner:IsPlayer() or not owner:Alive() then return end
	local cfg = hg.organism.convulsionConfig
	local time = CurTime()
	local risk = hg.organism.GetConvulsionRisk(org, ignoreBrainDamage)
	local mannitolK = math.Clamp((org.mannitol or 0) / 4, 0, 1)

	if not org.convulsing then
		if time < (org.nextConvulsionRoll or 0) then return end
		org.nextConvulsionRoll = time + cfg.rollDelay
		if mannitolK > cfg.mannitolBlock or (org.seizureSuppressedUntil or 0) > time then return end
		local chance = risk >= cfg.riskStart and math.Remap(risk, cfg.riskStart, 1, cfg.chanceMin, cfg.chanceMax) or 0
		if not ignoreBrainDamage and (org.brain or 0) >= cfg.brainStart then
			chance = math.max(chance, math.Remap(math.min(org.brain, cfg.brainFull), cfg.brainStart, cfg.brainFull, cfg.brainChanceMin, cfg.brainChanceMax))
		end
		if chance > 0 and math.Rand(0, 1) < chance then hg.organism.StartConvulsion(owner, org) end
		return
	end

	if not org.seizureActive then
		org.convulsing = false
		return
	end

	if (risk < cfg.recoveryRisk and (ignoreBrainDamage or (org.brain or 0) < cfg.brainStart)) or time - (org.convulsionStart or time) >= cfg.maxDuration + (org.seizureBurden or 0) * hg.organism.seizureBurdenConfig.durationPer then
		stop_seizure(owner, org)
		return
	end

	if mannitolK > 0 then
		org.convulsionCure = (org.convulsionCure or 0) + timeValue * mannitolK
		if org.convulsionCure >= cfg.mannitolCureProgress then
			stop_seizure(owner, org)
			return
		end
	end

	local brainNow = org.brain or 0
	local brainGrowth = brainNow - (org.convulsionLastBrain or brainNow)
	if not ignoreBrainDamage and brainGrowth > 0 and brainGrowth < timeValue * cfg.brainQuickenMaxRate then
		local shield = math.Clamp(1 - mannitolK * cfg.mannitolBrainShield, 0, 1)
		org.brain = math.min(brainNow + brainGrowth * (cfg.brainQuicken - 1) * shield, 1)
	end
	org.convulsionLastBrain = org.brain or 0

	if (org.seizureEnd or 0) - time < 5 then
		org.seizureEnd = time + seizure_min_duration
		org.seizureFakeCooldownEnd = org.seizureEnd
	end

	if time >= (org.nextConvulsionSound or 0) then
		org.nextConvulsionSound = math.huge
		local source = IsValid(owner.FakeRagdoll) and owner.FakeRagdoll or owner
		source:EmitSound(cfg.sounds[math.random(#cfg.sounds)], 75, math.random(95, 105))
	end
end
local function resolve_panic_attacker(victim, attacker)
	if IsValid(attacker) then
		if attacker:IsPlayer() then
			return attacker
		end
		local owner = attacker.GetOwner and attacker:GetOwner()
		if IsValid(owner) and owner:IsPlayer() then
			return owner
		end
	end
	if IsValid(victim) and victim.GetPhysicsAttacker then
		local physicsAttacker = victim:GetPhysicsAttacker()
		if IsValid(physicsAttacker) and physicsAttacker:IsPlayer() then
			return physicsAttacker
		end
	end
end
local function panic_witness_event(victim, attacker, amount, radius, combatEvent)
	if not IsValid(victim) then return end
	if not isnumber(amount) or amount <= 0 then return end
	local victimEnt = hg.GetCurrentCharacter(victim) or victim
	local victimPos = victimEnt.WorldSpaceCenter and victimEnt:WorldSpaceCenter() or victimEnt:GetPos()
	for _, watcher in ipairs(ents.FindInSphere(victimPos, radius)) do
		if not watcher:IsPlayer() or watcher == victim then continue end
		if not watcher:Alive() or not watcher.organism or watcher.organism.otrub then continue end
		if watcher.isTraitor then continue end
		if IsValid(attacker) and watcher == attacker then continue end
		if IsValid(victim.killedBy) and watcher == victim.killedBy then continue end
		local watcherEnt = hg.GetCurrentCharacter(watcher) or watcher
		local tr = util.TraceLine({
			start = watcher:EyePos(),
			endpos = victimPos,
			filter = {watcher, watcherEnt, victim, victimEnt, attacker},
			mask = MASK_SHOT
		})
		if tr.Hit then continue end
		hg.organism.AddPanicAttack(watcher.organism, amount, true, combatEvent)
	end
end
hook.Add("EntityTakeDamage", "PanicTrackLastAttacker", function(target, dmgInfo)
	local owner = target:IsPlayer() and target or (IsValid(target.ply) and target.ply) or nil
	if not IsValid(owner) or not owner:IsPlayer() then return end
	local att = resolve_panic_attacker(owner, dmgInfo:GetAttacker())
	if IsValid(att) then
		owner.lastPanicAttacker = att
		owner.lastPanicAttackTime = CurTime()
		if att != owner and dmgInfo:GetDamage() > 0 and dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT + DMG_BLAST) then
			hg.organism.MarkPanicGunfight(owner.organism)
			hg.organism.MarkPanicGunfight(att.organism)
		end
	end
end)
hook.Add("EntityFireBullets", "PanicTrackGunfightFire", function(ent)
	if not IsValid(ent) then return end
	local owner = ent:IsPlayer() and ent or (ent.GetOwner and ent:GetOwner()) or nil
	if IsValid(owner) and owner:IsPlayer() then hg.organism.MarkPanicGunfight(owner.organism) end
end)
local numerical = {
	"One.",
	"Two.",
	"Three.",
	"Four.",
	"Five.",
	"Six.",
	"Seven.",
	"Eight.",
	"Nine.",
	"Ten.",
	"Eleven.",
	"Twelve.",
	"Thirteen.",
	"Fourteen.",
	"Fifteen.",
	"Sixteen.",
	"Seventeen.",
	"Eighteen.",
	"Nineteen.",
	"Twenty."
}
hook.Add("HomigradDamage", "Berserk", function(ply, dmgInfo, hitgroup, ent)
	local attacker, victim = dmgInfo:GetAttacker(), ply
	if !attacker or !IsValid(attacker) or (IsValid(attacker) and !attacker:IsPlayer()) then
		attacker = ply:GetPhysicsAttacker()
	end
	if not IsValid(attacker) or not attacker:IsPlayer() then return end
	if not IsValid(victim) or not victim:IsPlayer() then return end
	if attacker == victim then return end
	if !attacker:IsBerserk() then return end
	timer.Simple(0, function()
		if IsValid(attacker) and IsValid(victim) and not victim:Alive() then
			attacker.BerserkKills = (attacker.BerserkKills or 0) + 1
			attacker:NotifyBerserk(numerical[attacker.BerserkKills] or (attacker.BerserkKills .. "."))
			attacker.organism.berserk = attacker.organism.berserk + 0.5
		end
	end)
end)
hook.Add("HomigradDamage", "PanicAttackDamage", function(ply, dmgInfo)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return end
	if not ply.organism then return end
	if (ply.nextPanicAttackTime or 0) > CurTime() then return end
	local attacker = resolve_panic_attacker(ply, dmgInfo:GetAttacker())
	if not IsValid(attacker) and IsValid(ply.lastPanicAttacker) and (ply.lastPanicAttackTime or 0) > CurTime() - 30 then
		attacker = ply.lastPanicAttacker
	end
	local combatEvent = dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT + DMG_BLAST)
		or (IsValid(attacker) and attacker != ply and dmgInfo:IsDamageType(DMG_SLASH + DMG_CLUB))
	local amount = math.Clamp(dmgInfo:GetDamage() * panicattack_damage_scale + (dmgInfo:IsDamageType(DMG_BLAST) and 0.08 or 0), 0.03, 0.55)
	if hg.organism.PsycheHitPanicMul then amount = amount * hg.organism.PsycheHitPanicMul(ply, attacker) end
	local victimOrg = ply.organism
	if combatEvent then
		local streakActive = (victimOrg.panicLastHit or 0) > CurTime() - panicattack_streak_window
		victimOrg.panicHitStreak = (streakActive and (victimOrg.panicHitStreak or 0) or 0) + 1
		victimOrg.panicLastHit = CurTime()
	end
	hg.organism.AddPanicAttack(ply.organism, amount, false, combatEvent, combatEvent, true)
	if dmgInfo:GetDamage() <= 0 and not dmgInfo:IsDamageType(DMG_BLAST) then return end
	panic_witness_event(ply, attacker, math.Clamp(amount * 0.75, 0.04, 0.2), panicattack_witness_radius, combatEvent)
	ply.nextPanicAttackTime = CurTime() + panicattack_damage_cooldown
end)

---@param org table<string, any>
hook.Add("Org Think", "Main", function(owner, org, timeValue)
	if not IsValid(owner) then
		hg.organism.list[owner] = nil
		return
	end
	if owner:IsPlayer() and not owner:Alive() then return end
	local isPly = owner:IsPlayer()
	org.isPly = isPly
	if isPly or org.fakePlayer then
		if not org.fakePlayer then
			org.alive = owner:Alive()
		end
	else
		org.alive = false
	end
	org.needotrub = false
	org.needfake = false
	if isPly then
		org.ownerFake = org.FakeRagdoll and true
	else
		org.ownerFake = false
	end
	org.timeValue = timeValue
	if timeValue > 0 then
		local brainNow = org.brain or 0
		org.brainRate = Lerp(0.2, org.brainRate or 0, (brainNow - (org.lastBrainSample or brainNow)) / timeValue)
		org.lastBrainSample = brainNow
	end
	org.incapacitated = false
	org.critical = false
	if isPly then
		runOrganismModule("goodmood", 2, owner, org, timeValue)
		runOrganismModule("medical_system", 2, owner, org, timeValue)
		runOrganismModule("teeth", 2, owner, org, timeValue)
		runOrganismModule("stamina", 2, owner, org, timeValue)
	end
	if isPly or org.fakePlayer then
		runOrganismModule("lungs", 2, owner, org, timeValue)
	end
	local eyeL = org.eyeL or 0
	local eyeR = org.eyeR or 0
	if eyeL < 1 and eyeR < 1 then
		org.blindness = nil
	elseif eyeL >= 1 and eyeR < 1 then
		org.blindness = 2
	elseif eyeR >= 1 and eyeL < 1 then
		org.blindness = 1
	elseif eyeL >= 1 and eyeR >= 1 then
		org.blindness = 0
	end
	if isPly then
		runOrganismModule("liver", 2, owner, org, timeValue)
	end
	runOrganismModule("blood", 2, owner, org, timeValue)
	local neckslit = false
	if org.arterialwounds then
		for i, wound in pairs(org.arterialwounds) do
			if wound[7] == "arteria" and wound[1] > 0 then
				neckslit = true
				break
			end
		end
	end
	org.neckslit = neckslit

	if org.neckslit and not org.otrub then
		if (org.neckslitStunUntil or 0) > CurTime() then org.needfake = true end
		if not org.neckslitDeadline then
			org.neckslitDeadline = CurTime() + 15
			org.neckslitWarned = nil
		elseif org.neckslitWarned ~= true and org.neckslitDeadline - CurTime() <= 4 then
			org.neckslitWarned = true
			if isPly and owner:Alive() then
				owner:Notify("I CAN'T STOP THE BLEEDING I CAN'T I JUST CAN'T PLEASE HELP ME", true, "neckslit_save", 0)
			end
		end
	elseif org.neckslitDeadline then
		org.neckslitDeadline = nil
		org.neckslitWarned = nil
	end

	local compoundLeg = hg.organism.IsLimbCompoundFractured and (hg.organism.IsLimbCompoundFractured(org, "lleg") or hg.organism.IsLimbCompoundFractured(org, "rleg"))
	local incapacitatedLeg = hg.IsLimbIncapacitated(org, "lleg") or hg.IsLimbIncapacitated(org, "rleg")
	if isPly and incapacitatedLeg and not org.NoKnockdown then org.needfake = true end
	local brokenLeg = hg.IsLimbFractured(org, "lleg") or hg.IsLimbFractured(org, "rleg")
	local clumsy = isPly and owner:HasTrait("clumsy")
	if isPly and (brokenLeg or clumsy) and not org.NoKnockdown then
		if (org.legBreakFallNext or 0) < CurTime() then
			org.legBreakFallNext = CurTime() + 0.5
			local spd = owner:GetVelocity():Length()
			local tripSpeed = clumsy and 130 or 200
			local tripChance = compoundLeg and math.Clamp((spd - 80) / 1.25, 35, 100) or (clumsy and math.Clamp((spd - tripSpeed) / 2.5, 12, 65) or math.Clamp((spd - tripSpeed) / 4, 2, 30))
			if not IsValid(owner.FakeRagdoll) and spd > (compoundLeg and 80 or tripSpeed) and math.random(100) < tripChance then
				org.needfake = true
			end
		end
	end

	runOrganismModule("softtissue", 2, owner, org, timeValue)
	runOrganismModule("pain", 2, owner, org, timeValue)
	if isPly then
		runOrganismModule("metabolism", 2, owner, org, timeValue)
		runOrganismModule("random_events", 2, owner, org, timeValue)
	end
	runOrganismModule("pulse", 2, owner, org, timeValue)
	hg.organism.TmpBrainLossHeart(org, timeValue)
	runOrganismModule("concussion", 2, owner, org, timeValue)
	runOrganismModule("psyche", 2, owner, org, timeValue)
	runOrganismModule("depression", 2, owner, org, timeValue)
	runOrganismModule("simplehealth", 2, owner, org, timeValue)
	if org.owner.PlayerClassName == "furry" then
		org.assimilated = 0
	end
	if org.owner.PlayerClassName != "furry" and org.furryinfected then
		org.assimilated = math.Approach(org.assimilated, 1, timeValue / 30 * org.pulse / 70)
		if org.assimilated == 1 then
			hg.Furrify(org.owner)
			org.furryinfected = false
		end
	else
		if (org.lightstun - CurTime()) <= 0 then
			org.assimilated = math.Approach(org.assimilated, 0, (timeValue / 60 * org.pulse / 70) * 6)
		end
	end
	if org.assimilated == 1 then
		org.assimilated = 0
		org.owner:SetPlayerClass("furry")
	end
	org.berserk = math.Approach(org.berserk, 0, timeValue / 60)
	org.fury13 = math.Approach(org.fury13 or 0, 0, timeValue / 60)
	org.noradrenaline = math.Approach(tonumber(org.noradrenaline) or 0, 0, timeValue / 45)
	local fear = org.fear or 0
	local fearAdd = org.fearadd or 0
	if fear >= 0.65 or fearAdd >= 0.85 then
		if (org.panicSustainedFearSince or 0) <= 0 then org.panicSustainedFearSince = CurTime() end
	elseif fear < 0.4 and fearAdd < 0.35 then
		org.panicSustainedFearSince = 0
	end
	local oldPanicAttack = org.panicattack or 0
	if org.fury13 > 0 then
		org.panicattackadd = 0
		org.panicattack = 0
		org.panicattackActive = false
		org.panicAdrenalineUntil = 0
	else
		if (org.panicLastGain or 0) + panicattack_decay_hold_time <= CurTime() then
			local decayTime = panicattack_add_decay_time * ((org.panicGunfightUntil or 0) > CurTime() and panicattack_combat_decay_mul or 1) / (hg.organism.PsychePanicDecayMul and hg.organism.PsychePanicDecayMul(org) or 1)
			org.panicattackadd = math.Approach(org.panicattackadd or 0, 0, timeValue / decayTime)
		end
		org.panicattack = math.Approach(oldPanicAttack, org.panicattackadd or 0, timeValue / ((org.panicattackadd or 0) > oldPanicAttack and panicattack_rise_time or panicattack_decay_time))
		org.panicattackadd = math.min(org.panicattackadd or 0, 1 - math.Clamp(tonumber(org.depression) or 0, 0, 1))
		org.panicattack = math.min(org.panicattack, 1 - math.Clamp(tonumber(org.depression) or 0, 0, 1))
	end
	local oldSeizureBrain = org.lastSeizureBrain or (org.brain or 0)
	local lobeDamage = getSeizureLobeDamage(org)
	local oldSeizureLobeDamage = org.lastSeizureLobeDamage or lobeDamage
	if org.berserk > 0 and !org.berserkActive then
		org.berserkActive = true
		owner.lastBerserkLaughSoundCD = CurTime() + 5
		timer.Simple(3.95, function()
			org.berserkActive2 = true
		end)
	elseif org.berserk <= 0 then
		org.berserkActive = false
		org.berserkActive2 = false
		owner.BerserkKills = nil
	end
	if org.noradrenaline > 0 and !org.noradrenalineActive then
		org.noradrenalineActive = true
	elseif org.noradrenaline <= 0 then
		org.noradrenalineActive = false
	end
	if oldPanicAttack < panicattack_threshold and org.panicattack >= panicattack_threshold and isPly and owner:Alive() then
		owner:Notify("I can't calm down.", 2, "panicattack_start", 2, nil, Color(255, 140, 140))
	end
	local panicDying = org.otrub or org.incapacitated or org.deathStateKilled or (isPly and not owner:Alive())
	local panicOnFire = false
	if not panicDying and org.fury13 <= 0 then
		local panicChar = hg.GetCurrentCharacter(owner)
		panicOnFire = IsValid(panicChar) and panicChar:IsOnFire()
	end
	if panicOnFire then
		hg.organism.AddPanicAttack(org, timeValue * panicattack_fire_panic_rate, true, false, true, true)
		if (org.adrenalineAdd or 0) < panicattack_fire_adrenaline_target then
			org.adrenalineAdd = math.Approach(org.adrenalineAdd or 0, panicattack_fire_adrenaline_target, timeValue / panicattack_fire_adrenaline_rise_time)
		end
	end
	if org.panicattack >= panicattack_threshold then
		org.panicattackActive = not panicDying
		if not org.panicattackActive then
			org.panicMode = nil
		else
			org.panicMode = ((tonumber(org.adrenaline) or 0) < panicattack_focus_adrenaline or (tonumber(org.anger) or 0) >= (hg.PsycheCombat and hg.PsycheCombat.angerFightAt or 0.3)) and "fight" or "flight"
		end
	else
		org.panicattackActive = false
		org.panicMode = nil
		org.panicAdrenalineUntil = 0
	end
	local ignoreBrainDamage = hg.organism.IsBrainDamageIgnored and hg.organism.IsBrainDamageIgnored(org)
	local brainDelta = ignoreBrainDamage and 0 or (org.brain or 0) - oldSeizureBrain
	local lobeDelta = ignoreBrainDamage and 0 or lobeDamage - oldSeizureLobeDamage
	local traumaDelta = math.max(brainDelta, lobeDelta)
	if traumaDelta > 0 then
		hg.organism.AddSeizure(org, math.Clamp(traumaDelta * seizure_brain_trauma_gain_mul, 0, 1))
	end
	-- Отключено: перепад температуры (холод/жара) больше не вызывает судороги.
	-- Раньше на зимних картах это давало случайные припадки из-за переохлаждения.
	local temperature = org.temperature or 36.7
	local curTime = CurTime()
	local cerebralStress = math.max(org.brainHemorrhage or 0, org.intracranialPressure or 0, (org.brainSwelling or 0) * 0.8)
	local seizureBrainDamage = ignoreBrainDamage and 0 or math.max(org.brain or 0, lobeDamage, cerebralStress)
	if seizureBrainDamage > 0.05 then
		org.nextSeizureRoll = org.nextSeizureRoll or (curTime + seizure_brain_roll_delay)
		if curTime >= org.nextSeizureRoll then
			org.nextSeizureRoll = curTime + seizure_brain_roll_delay
			local randomSeizureChance = math.Clamp(math.Remap(seizureBrainDamage, 0.05, 1, seizure_brain_roll_chance_min, seizure_brain_roll_chance_max), seizure_brain_roll_chance_min, seizure_brain_roll_chance_max)
			if math.Rand(0, 1) < randomSeizureChance then
				hg.organism.AddSeizure(org, 1)
			end
		end
	else
		org.nextSeizureRoll = curTime + seizure_brain_roll_delay
	end
	local karma = isPly and tonumber(owner.Karma) or nil
	if karma and karma < seizure_karma_start then
		org.nextKarmaSeizureRoll = org.nextKarmaSeizureRoll or (curTime + seizure_karma_roll_delay)
		if curTime >= org.nextKarmaSeizureRoll then
			org.nextKarmaSeizureRoll = curTime + seizure_karma_roll_delay
			local karmaSeizureChance = math.Clamp(math.Remap(karma, seizure_karma_start, 0, seizure_karma_roll_chance_min, seizure_karma_roll_chance_max), seizure_karma_roll_chance_min, seizure_karma_roll_chance_max)
			if math.Rand(0, 1) < karmaSeizureChance then
				hg.organism.AddSeizure(org, 1)
			end
		end
	else
		org.nextKarmaSeizureRoll = curTime + seizure_karma_roll_delay
	end
	org.lastSeizureBrain = org.brain or 0
	org.lastSeizureLobeDamage = lobeDamage
	org.lastSeizureTemperature = temperature
	hg.organism.TickConvulsion(owner, org, timeValue, ignoreBrainDamage)
	if org.seizure >= 1 and !org.seizureActive and isPly and owner:Alive() then
		start_seizure(owner, org)
	elseif org.seizureActive and org.seizure <= 0 then
		stop_seizure(owner, org)
	end
	if org.seizureActive then
		local time = CurTime()
		hg.organism.TickSeizureBurden(org, timeValue, ignoreBrainDamage)
		local previousSeizureEnd = tonumber(org.seizureEnd)
		local seizureStart = tonumber(org.seizureStart)
		if not seizureStart or seizureStart != seizureStart or seizureStart <= 0 or seizureStart > time then
			seizureStart = time
			org.seizureStart = time
		end
		local maximumEnd = org.convulsing and math.huge or seizureStart + seizure_max_duration + (org.seizureBurden or 0) * hg.organism.seizureBurdenConfig.durationPer
		local seizureEnd = tonumber(org.seizureEnd)
		if not seizureEnd or seizureEnd != seizureEnd or seizureEnd <= seizureStart or seizureEnd > maximumEnd then
			seizureEnd = maximumEnd
			org.seizureEnd = seizureEnd
		end
		if previousSeizureEnd and (owner.fakecd or 0) == previousSeizureEnd and seizureEnd < previousSeizureEnd then
			owner.fakecd = seizureEnd
		end
		org.seizureFakeCooldownEnd = seizureEnd
		org.needfake = true
		if time >= (tonumber(org.seizureOtrubAt) or seizureEnd) then
			org.needotrub = true
			org.consciousness = math.min(org.consciousness or 1, 0.04)
		end
		owner.fakecd = math.max(owner.fakecd or 0, seizureEnd)
		if time >= seizureEnd then
			stop_seizure(owner, org)
		else
			local rag = owner.FakeRagdoll
			if IsValid(rag) then
				apply_seizure_pose(rag, org)
			end
		end
	end
	if (org.llegamputated or org.rlegamputated or org.llegupamputated or org.rlegupamputated) and org.berserk <= 0.3 then
		org.needfake = true
	end
	if (org.rarmamputated and org.larmamputated) or (org.rarmupamputated and org.larmupamputated) then
		if owner:IsPlayer() then
			local hands = owner:GetWeapon("weapon_hands_sh")
			if owner:GetActiveWeapon() != hands then
				owner:SetActiveWeapon(hands)
			end
		end
	end
	if org.otrub then
		org.uncon_timer = org.uncon_timer or 0
		org.uncon_timer = org.uncon_timer + timeValue
	else
		org.uncon_timer = 0
	end
	if (org.postureOtrubUntil or 0) > CurTime() then
		org.needotrub = true
		org.needfake = true
	end
	if org.needotrub and not org.otrub and org.alive and (org.wallbangGritUntil or 0) > CurTime() and (org.consciousness or 0) > 0.04 then
		org.needotrub = false
	end
	local just_went_uncon = not org.otrub and org.needotrub and not org.NoKnockdown
	local just_woke_up = not org.needotrub and org.otrub
	if isPly and just_went_uncon then hook.Run("HG_OnOtrub", owner); hook.Run("PlayerDropWeapon", owner) end
	if isPly and just_woke_up then hook.Run("HG_OnWakeOtrub", owner) end
	if org.NoKnockdown then
		org.canmove = true
		org.canmovehead = true
	else
		if isPly and owner:GetMoveType() == MOVETYPE_WALK and not owner:InVehicle() then
			local movementFailure = (owner.hg_OrganismMovementMul or 1) <= 0.1
			local tissueO2 = org.o2 and (org.o2[1] or 30) / math.max(org.o2.range or 30, 1) or 1
			if movementFailure or tissueO2 <= 0.25 then org.needfake = true end
		end
		org.paralyzed = (org.spine3 or 0) >= (hg.organism.fake_spine3 or 0.75)
		org.cervicalParalysis = org.paralyzed
		org.canmove = (org.spine2 < hg.organism.fake_spine2 and not org.paralyzed) and not org.otrub
		org.canmovehead = (org.spine3 < hg.organism.fake_spine3) and not org.otrub
		if not (org.canmove and org.canmovehead and (org.stun - CurTime()) < 0) then org.needfake = true end
		if org.neckslit and (org.neckslitStunUntil or 0) > CurTime() and not org.otrub then org.needfake = true end
	end
	local just_went_uncon = not org.otrub and org.needotrub
	if org.brain < 0.4 then
		local naturalHeal = (org.thiamine > 0 and timeValue / 140 * (1 + (org.thiamineBoost or 0)) or timeValue / 1800) * hg.organism.RecoveryMul(org)
		org.thiamine = math.Approach(org.thiamine, 0, timeValue / 240 * (1 + (org.thiamineFast or 0)))
		if org.liver < 1 then org.liver = math.Approach(org.liver, 0, naturalHeal) end
		if (org.flank or 0) < 1 then org.flank = math.Approach(org.flank or 0, 0, naturalHeal) end
		if org.heart < 1 then org.heart = math.Approach(org.heart, 0, naturalHeal) end
		org.heartStrain = math.Approach(org.heartStrain or 0, 0, naturalHeal * 0.5)
		org.arrhythmia = math.Approach(org.arrhythmia or 0, 0, naturalHeal)
		if org.gut < 1 then org.gut = math.Approach(org.gut, 0, naturalHeal) end
		if org.lungsR[1] < 1 then org.lungsR[1] = math.Approach(org.lungsR[1], 0, naturalHeal) end
		if org.lungsL[1] < 1 then org.lungsL[1] = math.Approach(org.lungsL[1], 0, naturalHeal) end
		if (org.eyeL or 0) < 1 then org.eyeL = math.Approach(org.eyeL or 0, 0, naturalHeal) end
		if (org.eyeR or 0) < 1 then org.eyeR = math.Approach(org.eyeR or 0, 0, naturalHeal) end
	end
	if org.otrub and isPly and org.owner:Alive() then
	end
	if not org.otrub and isPly and org.owner:Alive() then
	end

	local incapacitationEnabled = not hg.organism.IncapacitationEnabled or hg.organism.IncapacitationEnabled()
	local terminalIncapacitation = (incapacitationEnabled or org.simpleMode) and org.otrub and org.incapacitated
	if isPly and owner:Alive() and terminalIncapacitation then
		local now = CurTime()
		local lastTick = org.deathStateLastTick or now
		org.deathStateLastTick = now
		local elapsedTick = math.max(now - lastTick, 0)

		if not org.deathStateEnd and not org.simpleMode then
			if org.deathStateRemaining then
				org.deathStateEnd = now + org.deathStateRemaining
				org.deathStateRemaining = nil
				org.incapSoft = nil
			else
				local soft = org.incapSoft or org.incapSoftRemaining or hg.organism.INCAP_SOFT_TIME
				org.incapSoftRemaining = nil
				local rescue = math.Clamp(((tonumber(org.brainoxygen) or 0) - 0.16) / 0.54, 0, 1)
				local rate = Lerp(rescue, -1, 0.5)
				if owner.DefibInProgress or (org.epinephrineResuscitationUntil or 0) > now then rate = math.max(rate, 0) end
				soft = math.min(soft + rate * elapsedTick, hg.organism.INCAP_SOFT_TIME)
				if soft <= 0 or org.critical then
					org.incapSoft = nil
					org.deathStateEnd = now + hg.organism.INCAP_TRACK_TIME
				else
					org.incapSoft = soft
				end
			end
		end
		if not org.incapSoft then
			org.deathStateEnd = org.deathStateEnd or now + (org.deathStateRemaining or hg.organism.INCAP_TRACK_TIME)
			org.deathStateRemaining = nil
			if (org.defibDeathGrace or 0) > now then org.deathStateEnd = math.max(org.deathStateEnd, org.defibDeathGrace) end
		end

		if org.deathStateEnd and now >= org.deathStateEnd and not org.deathStateKilled then
			org.deathStateKilled = true
			hg.organism.SetDeathCause(org, "death-state timer expired (unconscious + incapacitated)")
			if org.analgesia > 1.5 or org.painkiller > 2.4 then
				hg.achievements.AddPlayerAchievement(owner, "drugs", 1)
			end
			owner:Kill()
			return
		end
	else
		if hg_deathtimer_restart:GetBool() then
			org.deathStateRemaining = nil
			org.incapSoftRemaining = nil
		elseif org.deathStateEnd then
			org.deathStateRemaining = math.max(org.deathStateEnd - CurTime(), 0)
		elseif org.incapSoft then
			org.incapSoftRemaining = org.incapSoft
		end
		org.deathStateEnd = nil
		org.incapSoft = nil
		org.deathStateLastTick = nil
		org.deathStateKilled = nil
	end

	if isPly and (((org.brain or 0) >= hg.organism.BRAIN_DEATH and not org.tmpBrainLossBase) or (org.blood or 5000) < 10) and owner:Alive() and not org.deathStateKilled then
		org.deathStateKilled = true
		hg.organism.SetDeathCause(org, (org.brain or 0) >= hg.organism.BRAIN_DEATH and "brain >= " .. hg.organism.BRAIN_DEATH or "blood < 10")
		if org.analgesia > 1.5 or org.painkiller > 2.4 then
			hg.achievements.AddPlayerAchievement(owner, "drugs", 1)
		end
		owner:Kill()
		return
	end

	if just_went_uncon then
		org.owner.fullsend = true
	end
	if not ignoreBrainDamage and org.brain >= hg.organism.BRAIN_COMA and (org.otrub or org.needotrub) then
		if math.random(600) < org.brain * 20 then
			org.needfake = true
		end
	end
	if org.needfake and isPly and not ((org.llegamputated or org.rlegamputated or org.llegupamputated or org.rlegupamputated) and (org.berserk or 0) <= 0.3) and (org.adrenaline or 0) > 0 and not (org.seizureActive or org.convulsing or org.needotrub) and hg.WallBang and hg.WallBang.Active(owner) then
		org.needfake = false
	end
	if org.NoKnockdown then
		org.otrub = false
		org.needotrub = false
		org.fake = false
		org.needfake = false
	elseif (org.spawnKnockdownGraceUntil or 0) > CurTime() then
		org.otrub = false
		org.needotrub = false
		org.fake = org.needfake
	else
		org.otrub = org.needotrub
		org.fake = org.needfake
	end
	if org.needfake and owner:IsNPC() then
		local dmgInfo = DamageInfo()
		dmgInfo:SetDamage(10000)
		dmgInfo:SetAttacker(owner)
		owner:TakeDamageInfo(dmgInfo)
	end
	if owner:IsPlayer() and hg.organism.CanTouchHealth(org) and (org.healthRegen or 0) < CurTime() then
		org.healthRegen = CurTime() + 30
		local healthCeiling = owner:GetMaxHealth()
		if hg.organism.OrganSystemsEnabled() then
			healthCeiling = math.min(healthCeiling, org.vitalHealthCeiling or healthCeiling)
		end
		owner:SetHealth(math.min(healthCeiling, owner:Health() + math.max(1.5 - org.hurt, 0) * hg.organism.RecoveryMul(org)))
	end
	org.health = owner:Health()
	local rag = owner:IsPlayer() and owner.FakeRagdoll or owner
	if IsValid(rag) and rag:IsRagdoll() and (not owner.lastFake or owner.lastFake == 0) and not rag.hgCollisionGroupPending then
		local group = (rag:GetVelocity():LengthSqr() > (200 * 200)) and COLLISION_GROUP_NONE or COLLISION_GROUP_WEAPON
		if rag:GetCollisionGroup() ~= group then
			rag.hgCollisionGroupPending = true
			timer.Simple(0, function()
				if not IsValid(rag) then return end
				rag.hgCollisionGroupPending = nil
				if rag:GetCollisionGroup() ~= group then rag:SetCollisionGroup(group) end
			end)
		end
	end
	if isPly then
		if org.otrub or org.fake then hg.Fake(owner,nil,true) end
		if not org.alive and owner:Alive() then
			hg.organism.SetDeathCause(org, org.fatalDamageQueued and "fatal damage queued" or "org.alive set false")
			if org.analgesia > 1.5 or org.painkiller > 2.4 then
				hg.achievements.AddPlayerAchievement(owner, "drugs", 1)
			end
			owner:Kill()
		end
	end
	if not org.otrub and isPly then
		if hg.DespairThought then
			local bleedingToDeath = (org.blood or 5000) <= (hg.organism.BLEEDOUT_DEATH_BLOOD or 2000)
			if bleedingToDeath or (org.shock or 0) >= 70 then
				hg.DespairThought(owner, not bleedingToDeath)
			end
		end
		local mul = hg.likely_to_phrase(owner)
		if not org.likely_phrase then org.likely_phrase = 0 end
		org.likely_phrase = math.max(org.likely_phrase + math.Rand(0, mul) / 100, 0)
		if org.likely_phrase >= 1 and CurTime() >= (org.nextStatusThought or 0) and !hg.GetCurrentCharacter(owner):IsOnFire() then
			org.likely_phrase = 0
			local str, statusThoughtKey = hg.get_status_message(owner)
			if str and str != "" then
				str = hg.DescribeStatusThought(owner, statusThoughtKey) or str
				local dyingThought = statusThoughtKey == "heartstop" or statusThoughtKey == "lowoxy" or statusThoughtKey == "blood2" or statusThoughtKey == "neardeath"
				local statusCooldown = dyingThought and math.Rand(9, 13) or math.Rand(15, 22)
				org.nextStatusThought = CurTime() + statusCooldown
				owner:Thought(str, statusCooldown, hg.VoicedStatusKeys[statusThoughtKey] and "voice_" .. statusThoughtKey or statusThoughtKey or "phrase", 1, Color(255, math.Clamp(1 / hg.likely_to_phrase(owner) * 255, 0, 255), math.Clamp(1 / hg.likely_to_phrase(owner) * 255, 0, 255), 255))
			end
		end
		if not org.otrub and not org.heartstop and CurTime() >= (org.nextFaintThought or 0)
			and (org.needotrub or (org.consciousness or 1) < 0.48 or (org.brainoxygen or 1) < 0.24) then
			org.nextFaintThought = CurTime() + math.Rand(14, 20)
			owner:InterruptThought(faintThoughts[math.random(#faintThoughts)], Color(255, 90, 90, 255))
		end
	end
	if !org.alive then org.otrub = true end
	if !org.alive then
		org.lungsfunction = false
		org.heartstop = true
	end
	local now = CurTime()
	if IsValid(owner) then
		local criticalSignature = observer_critical_signature(org)
		if org.lastObserverCriticalSig != criticalSignature then
			send_bareinfo(org, true, true)
			if isPly and owner:Alive() then send_organism(org, owner, true, true) end
			for _, spectator in player.Iterator() do
				local spectTarget = IsValid(spectator.chosenSpectEntity) and spectator.chosenSpectEntity or spectator:GetNWEntity("spect")
				if not spectator:Alive() and spectator.viewmode == 1 and spectTarget == owner then
					send_organism(org, spectator, true, true)
				end
			end
		end
		org.sendPlyTime = org.sendPlyTime or CurTime()
		if (org.sendPlyTime > now) and !just_went_uncon then return end
		org.sendPlyTime = CurTime() + 1 + (not isPly and 2 or 0)
		send_bareinfo(org, false)
		local woundsSig = wounds_signature(org.wounds)
		if org.lastWoundsSig != woundsSig or org.owner.fullsend then
			hg.organism.FlushWoundsNet(org, org.owner.fullsend)
		end
		local arterialWoundsSig = wounds_signature(org.arterialwounds)
		if org.lastArterialWoundsSig != arterialWoundsSig or org.owner.fullsend then
			hg.organism.FlushArterialWoundsNet(org, org.owner.fullsend)
		end
		if isPly and owner:Alive() then
			send_organism(org, owner)
		else
			owner.fullsend = nil
		end
	end
end)
hook.Add("Org Think", "regenerationberserk", function(owner, org, timeValue)
	if not owner:IsPlayer() or not owner:Alive() then return end
	if zb and zb.modes and zb.modes.juggernaut and zb.modes.juggernaut:IsJuggernaut(owner) then return end
	if !owner:IsBerserk() then return end
	org.blood = math.Approach(org.blood, 5000, timeValue * 60)
	for i, wound in pairs(org.wounds) do
		wound[1] = math.max(wound[1] - timeValue * 10,0)
	end
	for i, wound in pairs(org.arterialwounds) do
		wound[1] = math.max(wound[1] - timeValue * 10,0)
	end
	org.internalBleed = math.max(org.internalBleed - timeValue * 10, 0)
	local regen = timeValue / 120 * org.berserk
	for _, limb in ipairs({"lleg", "rleg", "rarm", "larm"}) do
		hg.organism.HealLimbSegments(org, limb, regen, true)
	end
	org.chest = math.max(org.chest - regen, 0)
	org.pelvis = math.max(org.pelvis - regen, 0)
	org.spine1 = math.max(org.spine1 - regen, 0)
	org.spine2 = math.max(org.spine2 - regen, 0)
	org.spine3 = math.max(org.spine3 - regen, 0)
	org.skull = math.max(org.skull - regen, 0)
	org.liver = math.max(org.liver - regen, 0)
	org.flank = math.max((org.flank or 0) - regen, 0)
	org.heart = math.max(org.heart - regen, 0)
	org.gut = math.max(org.gut - regen, 0)
	org.lungsR[1] = math.max(org.lungsR[1] - regen, 0)
	org.lungsL[1] = math.max(org.lungsL[1] - regen, 0)
	org.lungsR[2] = math.max((org.lungsR[2] or 0) - regen, 0)
	org.lungsL[2] = math.max((org.lungsL[2] or 0) - regen, 0)
	org.eyeL = math.max((org.eyeL or 0) - regen, 0)
	org.eyeR = math.max((org.eyeR or 0) - regen, 0)
	local oldBrain = org.brain or 0
	org.brain = math.max(oldBrain - regen, 0)
	org.lastSeizureBrain = org.brain
	org.hungry = 0
	org.pain = math.Approach(org.pain, 0, timeValue * 10)
	org.painadd = math.Approach(org.painadd, 0, timeValue * 10)
	org.avgpain = math.Approach(org.avgpain, 0, timeValue * 10)
	org.shock = math.Approach(org.shock, 0, timeValue * 10)
	org.immobilization = math.Approach(org.immobilization, 0, timeValue * 10)
	org.disorientation = math.Approach(org.disorientation, 0, timeValue * 10)
	org.lungsfunction = true
	org.heartstop = false
	org.fibrillation = false
	org.arrhythmia = 0
	org.heartStrain = math.max((org.heartStrain or 0) - regen, 0)
	hg.organism.RageClearConditions(org, timeValue)
	owner:SetRunSpeed(math.min(500, 400 + (25 * org.berserk)))
end)
hook.Add("Org Think", "regenerationnoradrenaline", function(owner, org, timeValue)
	if not owner:IsPlayer() or not owner:Alive() then return end
	local noradrenaline = tonumber(org.noradrenaline) or 0
	if noradrenaline <= 0 then return end
	local regen = timeValue / 60 * noradrenaline
	org.lungsR[1] = math.max(org.lungsR[1] - regen, 0)
	org.lungsL[1] = math.max(org.lungsL[1] - regen, 0)
	org.lungsR[2] = math.max((org.lungsR[2] or 0) - regen, 0)
	org.lungsL[2] = math.max((org.lungsL[2] or 0) - regen, 0)
	org.eyeL = math.max((org.eyeL or 0) - regen, 0)
	org.eyeR = math.max((org.eyeR or 0) - regen, 0)
	org.hungry = 0
	org.pain = math.Approach(org.pain, 0, regen * 10)
	org.painadd = math.Approach(org.painadd, 0, regen * 10)
	org.avgpain = math.Approach(org.avgpain, 0, regen * 10)
	org.shock = math.Approach(org.shock, 0, regen * 10)
	org.immobilization = math.Approach(org.immobilization, 0, regen * 10)
	org.disorientation = math.Approach(org.disorientation, 0, regen * 10)
	hg.organism.SpendAdrenaline(org, regen * 100, 5)
	org.analgesia = math.Approach(org.analgesia, 1, regen * 10)
	if noradrenaline > 2 then
		local oldBrain = org.brain or 0
		org.brain = math.Approach(oldBrain, 0.3, timeValue / 60)
		org.lastSeizureBrain = org.brain
	end
	org.pulse = math.Approach(org.pulse, 70, regen * 10)
	org.heartbeat = math.Approach(org.heartbeat, 220, regen * 10)
	org.lungsfunction = true
	org.heartstop = false
	org.fibrillation = false
end)

local function set_organism_value(org, key, value)
	local limb, segment = key:match("^(%a%a%a%a)_?(%a+)$")
	if (limb == "lleg" or limb == "rleg" or limb == "larm" or limb == "rarm") and (segment == "up" or segment == "down") then
		hg.organism.SyncLimbSegments(org, limb)
		org[limb .. "_" .. segment] = math.Clamp(value, 0, 1)
		hg.organism.SyncLimbSegments(org, limb)
		return
	end
	if key == "o2" then
		hg.organism.EnsureO2(org)[1] = value
		return
	end

	local current = org[key]
	if istable(current) then
		if isnumber(current[1]) then current[1] = value end
		return
	end

	if isbool(current) then
		org[key] = value ~= 0
	else
		org[key] = value
	end
end

concommand.Add("hg_organism_setvalue", function(ply, cmd, args)
	if not ply:IsAdmin() then return end
	if not ply.organism or not args[1] then return end

	local value = tonumber(args[2])
	if value == nil then return end

	if not args[3] then
		set_organism_value(ply.organism, args[1], value)
	end
	if args[3] then
		for i,pl in pairs(player.GetListByName(args[3])) do
			if pl.organism then set_organism_value(pl.organism, args[1], value) end
		end
	end
end)
concommand.Add("hg_organism_setvalue2", function(ply, cmd, args)
	if not ply:IsAdmin() then return end
	if not ply.organism or not args[1] then return end

	local index = tonumber(args[2])
	local value = tonumber(args[3])
	if index == nil or value == nil then return end

	local target = args[1] == "o2" and hg.organism.EnsureO2(ply.organism) or ply.organism[args[1]]
	if not istable(target) then return end

	target[index] = value
end)
concommand.Add("hg_organism_clear", function(ply, cmd, args)
	if not ply:IsAdmin() then return end
	if not args[1] then
		hg.organism.Clear(ply.organism)
	end
	if args[1] then
		for i,pl in pairs(player.GetListByName(args[1])) do
			hg.organism.Clear(pl.organism)
		end
	end
end)
hook.Add("SetupMove", "hg-speed", function(ply, mv) end)
hook.Add("StartCommand","hg_lol",function(ply,cmd)
	if not ply:Alive() or not ply.organism then return end
	if ply.organism.seizureActive then
		cmd:ClearMovement()
		if not IsValid(ply.FakeRagdoll) then cmd:ClearButtons() end
	elseif ply.organism.otrub then
		cmd:ClearMovement()
	end
end)
hook.Add("PlayerDeath","next-respawn-full",function(ply)
	ply.fullsend = true
end)
hook.Add("PlayerDeath", "PanicAttackWitnessDeath", function(victim, inflictor, attacker)
	local realAttacker = resolve_panic_attacker(victim, attacker)
	if not IsValid(realAttacker) and IsValid(victim.lastPanicAttacker) and (victim.lastPanicAttackTime or 0) > CurTime() - 30 then
		realAttacker = victim.lastPanicAttacker
	end
	victim.killedBy = realAttacker
	if IsValid(realAttacker) then
		realAttacker.lastKillTime = CurTime()
	end
end)
hook.Add("OnNPCKilled", "PanicAttackWitnessNPCDeath", function(victim, attacker, inflictor)
	local realAttacker = resolve_panic_attacker(victim, attacker)
	if not IsValid(realAttacker) and IsValid(victim.lastPanicAttacker) and (victim.lastPanicAttackTime or 0) > CurTime() - 30 then
		realAttacker = victim.lastPanicAttacker
	end
	if IsValid(realAttacker) then
		realAttacker.lastKillTime = CurTime()
	end
end)
hook.Add("HG_OnWakeOtrub", "afterOtrub", function( owner )
	owner.organism.after_otrub = true
	local str = hg.get_status_message(owner)
	owner.organism.after_otrub = nil
	timer.Simple(0.1,function()
		if not IsValid(owner) then return end
		owner:Notify(str, 1, "wake", 1, nil, Color(255, math.Clamp(1 / hg.likely_to_phrase(owner) * 255, 0, 255), math.Clamp(1 / hg.likely_to_phrase(owner) * 255, 0, 255)) )
	end)
	owner.organism.fearadd = owner.organism.fearadd + 5
	owner:SendLua("system.FlashWindow()")
end)
local unlucky_dislocations = {
	"Why can't I fix this goddamn dislocation...",
	"Please... why is it so hard.",
	"Just go back in place already...",
	"This is irritating",
	"I should try again",
}
local finally_fixed = {
	"Finally.",
	"That was harder than I thought",
	"One dislocation away.",
}
local function fixlimb(org, key, fixer)
	if math.random(100) > (97 + (fixer != org.owner and (fixer.organism and fixer.organism.pain or 0) or 0) - (org.analgesia * 50 + org.painkiller * 15) - (fixer != org.owner and 30 or 0) - (fixer.tries or 0) * 10 - (fixer.Profession == "doctor" and 100 or 0) - (org.owner == fixer and (IsValid(org.owner.FakeRagdoll) or (org.owner.Crouching and org.owner:Crouching())) and 10 or 0)) then
		hg.organism.ClearLimbDislocation(org, key)
		if hg.fakeBoneFlop and hg.fakeBoneFlop.ReconcileLimb and hg.fakeBoneFlop.ReconcileLimb(org, key) then
			hg.fakeBoneFlop.ScheduleRebuild(org.owner)
		end
		org.painadd = org.painadd + 5 * math.random(1, 3)
		org.fearadd = org.fearadd + 0.1
		org.owner:EmitSound("physics/flesh/flesh_impact_hard6.wav", 65)
		if fixer == org.owner and (fixer.tries or 0) > 3 and math.random(3) == 1 then
			fixer:Notify(finally_fixed[math.random(#finally_fixed)], 1, "dislocations_unlucky", 1, nil, Color(255, 255, 255, 255))
		end
		fixer.tries = 0
		if hg.ChatLog and hg.ChatLog.Medical then hg.ChatLog.Medical(fixer, org.owner, "medfixdisloc") end
	else
		fixer.tries = (fixer.tries or 0) + 1
		org.painadd = org.painadd + 15 * math.random(1, 3)
		org.fearadd = org.fearadd + 0.3
		org.owner:EmitSound("physics/body/body_medium_impact_soft"..math.random(7)..".wav", 65)
		if fixer.Profession != "doctor" and math.random(5) == 1 then
			local dmgInfo = DamageInfo()
			dmgInfo:SetDamage(50)
			dmgInfo:SetDamageType(DMG_CLUB)
			local func = hg.organism.input_list[key.."down"]
			if func then func(org.owner.organism, 1, 6, dmgInfo, 0, vector_up) end
		end
		if fixer == org.owner and fixer.tries > 3 and math.random(3) == 1 then
			fixer:Notify(unlucky_dislocations[math.random(#unlucky_dislocations)], 1, "dislocations_unlucky", 1, nil, Color(255, 255, 255, 255))
		end
	end
end
concommand.Add("hg_fixdislocation", function(ply, cmd, args)
	local fixer = ply
	local limb = tonumber(args[1])
	local targetMode = tonumber(args[2])
	if not IsValid(fixer) or not fixer:IsPlayer() or not fixer:Alive() or not limb then return end

	if math.Round(targetMode or 0) == 1 then
		ply = hg.eyeTrace(fixer).Entity
	end
	if !IsValid(ply) or !ply.organism then return end
	ply = ply.organism.owner
	if !IsValid(ply) or !ply.organism then return end
	local org = ply.organism
	if !fixer.organism or !fixer:Alive() or !org or fixer.organism.otrub then return end
	if (fixer.tried_fixing_limb or 0) > CurTime() then return end
	if !fixer.organism.canmove or !fixer.organism.canmovehead then return end
	fixer.tried_fixing_limb = CurTime() + fixer.organism.pain / 30
	if math.Round(limb) == 1 then
		if org.llegdislocation then
			fixlimb(org, "lleg", fixer)
		elseif org.rlegdislocation then
			fixlimb(org, "rleg", fixer)
		end
	elseif math.Round(limb) == 2 then
		if org.larmdislocation then
			fixlimb(org, "larm", fixer)
		elseif org.rarmdislocation then
			fixlimb(org, "rarm", fixer)
		end
	elseif math.Round(limb) == 3 then
		if org.jawdislocation then
			fixlimb(org, "jaw", fixer)
		end
	end
end)

local function hg_ResolveDislocationPatient(target)
	if not IsValid(target) then return nil end
	if target:IsPlayer() then return target, target end
	if target.organism and IsValid(target.organism.owner) then return target.organism.owner, target end
	local plyref = target:GetNWEntity("ply")
	if IsValid(plyref) and plyref:IsPlayer() then return plyref, target end
	return nil
end

net.Receive("hg_dislocation_minigame_pain", function(len, ply)
	if not IsValid(ply) or not ply:Alive() then return end

	local target = net.ReadEntity()
	local patient, interactionEnt = hg_ResolveDislocationPatient(target)

	if IsValid(patient) and patient:IsPlayer() and patient != ply then
		if ply:GetPos():DistToSqr(interactionEnt:GetPos()) > 200 * 200 then return end
		local org = patient.organism
		if not org then return end

		org.painadd = org.painadd + 5
		org.fearadd = org.fearadd + 0.1
		patient:EmitSound("physics/body/body_medium_impact_hard1.wav", 60, 100, 1, CHAN_AUTO)
		return
	end

	local org = ply.organism
	if not org then return end

	org.painadd = org.painadd + 5
	org.fearadd = org.fearadd + 0.1
	ply:EmitSound("physics/body/body_medium_impact_hard1.wav", 60, 100, 1, CHAN_AUTO)
end)

net.Receive("hg_dislocation_minigame_success", function(len, ply)
	if not IsValid(ply) or not ply:Alive() then return end

	local target = net.ReadEntity()
	local patient, interactionEnt = hg_ResolveDislocationPatient(target)
	if not IsValid(patient) or not patient:IsPlayer() then return end
	if patient != ply and ply:GetPos():DistToSqr(interactionEnt:GetPos()) > 200 * 200 then return end

	local org = patient.organism
	if not org then return end

	local limbType = net.ReadInt(4)
	local failures = net.ReadInt(16)

	local key
	if limbType == 1 then
		if org.llegdislocation then key = "lleg"
		elseif org.rlegdislocation then key = "rleg" end
	elseif limbType == 2 then
		if org.larmdislocation then key = "larm"
		elseif org.rarmdislocation then key = "rarm" end
	elseif limbType == 3 then
		if org.jawdislocation then key = "jaw" end
	end

	if key then
		hg.organism.ClearLimbDislocation(org, key)
		if hg.fakeBoneFlop and hg.fakeBoneFlop.ReconcileLimb and hg.fakeBoneFlop.ReconcileLimb(org, key) then
			hg.fakeBoneFlop.ScheduleRebuild(org.owner)
		end

		org.painadd = org.painadd + 5
		org.fearadd = org.fearadd + 0.1

		if failures > 0 then
			org.painadd = org.painadd + (failures * 2)
		end

		patient:EmitSound("physics/body/body_medium_impact_soft1.wav", 60, 100, 1, CHAN_AUTO)
		if hg.ChatLog and hg.ChatLog.Medical then hg.ChatLog.Medical(ply, patient, "medfixdisloc") end

		if patient == ply then
			ply:Notify("You fixed your dislocation.", 3, "fix", 2)
		else
			ply:Notify("You fixed " .. patient:GetName() .. "'s dislocation.", 3, "fix", 2)
			patient:Notify(ply:GetName() .. " fixed your dislocation.", 3, "fix", 2)
		end
	end
end)

hook.Add("OnEntityWaterLevelChanged", "ClearBlood", function(ent, old, new)
	if new >= 2 then
		if ent:IsOnFire() then ent:Extinguish() end
		if hg.WashBloodDecals then hg.WashBloodDecals(ent) end
	end
end)

local function rainingOn(character)
	local sf = StormFox2
	if not (sf and sf.Loaded and sf.Weather and sf.Wind and sf.Weather.GetCurrent) then return false end
	local weather = sf.Weather.GetCurrent()
	if not weather or not (weather.Name == "Rain" or weather.Inherit == "Rain") then return false end
	return sf.Wind.IsEntityInWind(character) and true or false
end

timer.Create("irishspring3in1", 1.5, 0, function()
	if not hg.WashBloodDecals then return end
	for _, ply in player.Iterator() do
		if not ply:Alive() then continue end
		local character = hg.GetCurrentCharacter(ply)
		if not IsValid(character) then continue end
		if character:WaterLevel() >= 2 or ply:WaterLevel() >= 2 or bit.band(util.PointContents(character:WorldSpaceCenter()), MASK_WATER) ~= 0 then
			hg.WashBloodDecals(ply, 1)
		elseif rainingOn(character) then
			hg.WashBloodDecals(ply, 0.3)
		end
	end
end)
