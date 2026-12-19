local max, min, Round, Lerp = math.max, math.min, math.Round, Lerp

--local Organism = hg.organism

hg.organism.module.lungs = {}

local module = hg.organism.module.lungs

local cardiacArrestO2DrainTime = 120
local o2BloodZeroVolume = 1250
local o2BloodRefVolume = 2000
local o2BloodRefValue = 5
local o2BloodMidVolume = 2500
local o2BloodMidValue = 15
local o2BloodExponent = math.log(o2BloodMidValue / o2BloodRefValue) / math.log((o2BloodMidVolume - o2BloodZeroVolume) / (o2BloodRefVolume - o2BloodZeroVolume))
local o2BloodScale = o2BloodRefValue / (o2BloodRefVolume - o2BloodZeroVolume) ^ o2BloodExponent

local function getBloodVolumeO2Limit(blood)
	local excess = (tonumber(blood) or 0) - o2BloodZeroVolume
	if excess <= 0 then return 0 end
	return o2BloodScale * excess ^ o2BloodExponent
end
local lowStaminaO2Start = 50
-- Ordinary fatigue should make breathing harder, not turn a short sprint into
-- an immediate blackout.  Only sustained, near-total exhaustion is allowed to
-- build enough oxygen debt to cause hypoxia on its own.
local criticalStaminaO2Start = 10
local lowStaminaO2DebtMax = 4
local opioidRespiratoryArrestThreshold = 0.85
local respiratoryArrestAdrenaline = 1.4
local tracheaHealingTime = 90
local needleAirwayO2Penalty = 15

function hg.organism.ApplyMannitol(org, dose)
	if not org then return false end
	org.mannitol = math.Approach(org.mannitol or 0, 4, (tonumber(dose) or 1) * 2)
	org.headtrauma = 0
	org.brainHemorrhage = max((org.brainHemorrhage or 0) - 0.12 * (tonumber(dose) or 1), 0)
	return true
end

function hg.organism.ApplyInstantCerebralRelief(org)
	if not org then return false end
	local relief = 0.25
	org.brain = max((org.brain or 0) - relief, 0)
	org.brainFrontal = max((org.brainFrontal or 0) - relief, 0)
	org.brainParietal = max((org.brainParietal or 0) - relief, 0)
	org.brainTemporal = max((org.brainTemporal or 0) - relief, 0)
	org.brainOccipital = max((org.brainOccipital or 0) - relief, 0)
	org.brainHemorrhage = max((org.brainHemorrhage or 0) - 0.4, 0)
	org.brainBleedRate = 0
	org.brainSwelling = (org.brainSwelling or 0) * 0.2
	org.intracranialPressure = (org.intracranialPressure or 0) * 0.2
	org.headtrauma = 0
	org.lastSeizureBrain = org.brain
	return true
end

module[1] = function(org)

	org.lungsL = {

		0, --состояние,пневмотаракс

		0

	}



	org.lungsR = {0, 0}

	org.trachea = 0

	org.pneumothorax = 0

	org.hemothorax = 0
	org.hemothoraxTrauma = 0
	org.hemothoraxL = 0
	org.hemothoraxR = 0
	org.internalBleedLungSide = nil
	if hg.organism.ResetPneumonia then hg.organism.ResetPneumonia(org) end

	org.needle = 0
	org.chestSealUntil = nil

	org.tracheaPath = nil -- "trachea" or "pneumothorax" determined when first > 0.5

	org.nextCough = nil

	org.o2 = {

		range = 30,

		regen = 4,

		k = 0.5,

	}



	



			org.lungsfunction = true



	org.o2.curregen = org.o2.regen

	

	org.o2[1] = org.o2.range
	org.bloodO2Cap = org.o2.range
	org.perfusionO2Cap = org.o2.range
	org.cardiacArrestO2Start = nil

	org.CO = 0
	org.co2 = 0
	org.paco2 = 40
	org.etco2 = nil
	org.lactaid = 1
	org.breathPanic = 0
	org.tourniquetPoison = 0
	org.sharpieOnTourniquet = nil

	org.COregen = 0
	org.fireCOExposure = 0

	org.lastCOBreathe = nil
	org.exertionO2Debt = 0
	org.breathHeldTime = 0
	org.breathRecovery = 0
	org.opioidRespiratoryDepression = 0
	org.drugRespiratoryDepression = 0
	org.bradyapnea = 0
	org.respiratoryRate = 14
	org.respiratoryArrest = false
	org.circulatoryO2Reserve = 1



	org.mannitol = 0

end



local function hasScubaOxygen(owner)
	local armors = owner.armors or owner:GetNetVar("Armor", {})
	local backArmor = istable(armors) and armors.back
	local armorData = backArmor and hg.armor and hg.armor.back and hg.armor.back[backArmor]
	return armorData and armorData.underwaterOxygen == true or false
end

local function hasHEVAir(owner)
	return owner:IsPlayer() and owner.PlayerClassName == "Gordon" and owner:GetNetVar("HEVSuit") == true and hg.HasHEVHelmet ~= nil and hg.HasHEVHelmet(owner)
end

function hg.organism.HasUnderwaterOxygen(org)
	local owner = org and org.owner
	if not IsValid(owner) then return false end
	return hasHEVAir(owner) or hasScubaOxygen(owner)
end



function hg.organism.CanRescueRespiratoryArrest(org)
	local now = CurTime()
	local rescued = (org.adrenaline or 0) >= respiratoryArrestAdrenaline
		or (org.cprResuscitationUntil or 0) > now
		or (org.defibSupportUntil or 0) > now
	if not rescued then return false end

	local airwayBlown = (org.trachea or 0) >= 1 and (org.needle or 0) <= 0
	local lungsBlown = (tonumber(org.lungsL[1]) or 0) >= 1 and (tonumber(org.lungsR[1]) or 0) >= 1

	return not (airwayBlown or lungsBlown or (org.hemothorax or 0) >= 0.9 or org.vomitInThroat)
end

function hg.organism.ApplyNeedle(org)
	org.needle = 1
	if (org.trachea or 0) <= 0 then return end

	org.trachea = 0
	org.tracheaPath = nil
	if not (org.heartstop or org.respiratoryArrest or (org.hemothorax or 0) >= 0.9
		or org.lungsL[1] >= 1 and org.lungsR[1] >= 1) then
		org.lungsfunction = true
	end
end

function hg.organism.GetAirwayOxygenCap(org)
	local needleAirwayActive = (org.needle or 0) > 0 and (org.trachea or 0) > 0
	local oxygenRange = tonumber(org.o2.range) or 30

	return math.max(oxygenRange - (needleAirwayActive and needleAirwayO2Penalty or 0), 0)
end

function hg.organism.OxygenateBlood(org)

	local canDrawBreath = org.owner:WaterLevel() < 3 or hg.organism.HasUnderwaterOxygen(org)
	local lungFunction = math.Clamp(((1 - org.lungsL[1]) + (1 - org.lungsR[1])) / 2, 0, 1)
	local tracheaDamage = (org.needle or 0) > 0 and 0 or org.trachea

	return lungFunction * (1 - tracheaDamage * 0.8) * org.o2.regen / 4 * (canDrawBreath and 1 or 0)

end



function hg.organism.CanBreath(org)

	return org.o2 and org.o2.curregen >= org.losing_oxy

end



local function insta_send_holdingbreath(org)

	net.Start("organism_send") // отправляем только дизориентацию (чтобы не нагружать нет), и сразу

	

	local tbl = {}

	tbl.holdingbreath = org.holdingbreath

	tbl.owner = org.owner



	net.WriteTable(tbl)

	net.WriteBool(true)

	net.WriteBool(false)

	net.WriteBool(false)

	net.WriteBool(true) // вот эта шняга отвечает за то чтобы оно просто мерджнуло и всё

	net.Send(org.owner)

end



local function togglebreath(ply, toggle)

	local org = ply.organism

	

	if isbool(toggle) then

		if toggle then

			if not ply.organism.holdingbreath then

				ply.organism.holdingbreath = true

				ply:EmitSound(ThatPlyIsFemale(ply) and "breathing/inhale/female/inhale_0"..math.random(5)..".ogg" or "breathing/inhale/male/inhale_0"..math.random(4)..".ogg",65)

				insta_send_holdingbreath(ply.organism)

			end

		else

			if ply.organism.holdingbreath then

				ply:EmitSound(ThatPlyIsFemale(ply) and "breathing/exhale/female/exhale_0"..math.random(5)..".ogg" or "breathing/exhale/male/exhale_0"..math.random(5)..".ogg",65)

				ply.organism.holdingbreath = false

				ply.releasebreathe = nil

				insta_send_holdingbreath(ply.organism)

			end

		end

	else

		if ply.organism.holdingbreath then

			ply:EmitSound(ThatPlyIsFemale(ply) and "breathing/exhale/female/exhale_0"..math.random(5)..".ogg" or "breathing/exhale/male/exhale_0"..math.random(5)..".ogg",65)

			ply.organism.holdingbreath = false

			ply.releasebreathe = nil

			insta_send_holdingbreath(ply.organism)

		else

			ply.organism.holdingbreath = true

			ply:EmitSound(ThatPlyIsFemale(ply) and "breathing/inhale/female/inhale_0"..math.random(5)..".ogg" or "breathing/inhale/male/inhale_0"..math.random(4)..".ogg",65)

			insta_send_holdingbreath(ply.organism)

		end

	end



	ply.phrCld = 0

end



concommand.Add("hmcd_holdbreath",function(ply)

	if not ply.organism then return end

	if not ply:Alive() then return end

	if ply.organism.stamina[1] < 90 then return end

	if ply.organism.o2.curregen == 0 then return end



	if (ply.cooldownbreathe or 0) > CurTime() then return end

	ply.cooldownbreathe = CurTime() + 0.5



	togglebreath(ply)

end)



concommand.Add("+hmcd_holdbreath",function(ply)

	if not ply.organism then return end

	if not ply:Alive() then return end

	if ply.organism.stamina[1] < 90 then return end

	if ply.organism.o2.curregen == 0 then return end



	if (ply.cooldownbreathe or 0) > CurTime() then return end

	ply.cooldownbreathe = CurTime() + 0.5



	togglebreath(ply,true)

end)



concommand.Add("-hmcd_holdbreath",function(ply)

	if not ply.organism then return end

	if ply.organism.stamina[1] < 90 then return end

	if ply.organism.o2.curregen == 0 then return end



	if (ply.cooldownbreathe or 0) > CurTime() then ply.releasebreathe = ply.cooldownbreathe return end



	togglebreath(ply,false)

end)



local lowoxy = {
	"I NEED AIR... I CAN'T BREATHE...",
	"IM SUFFOCATING TO FUCKING DEATH.",
	"WHY CANT I BREATHE. I NEED AIR...",
	"IT'S GETTING HARDER TO BREATHE... I NEED AIR...",
	"I CANT FUCKING BREATHE."
}

local multiCauseDying = {
	"Everything is fading... I don't think I can keep going.",
	"My body is shutting down...",
	"I can't stay awake much longer...",
}

local function notifyCriticalHypoxia(org)
	local owner = org.owner
	if not IsValid(owner) or not owner:IsPlayer() then return end
	local now = CurTime()
	if (org.nextCriticalStatusNotify or 0) > now then return end

	local bleedingOut = (tonumber(org.blood) or 5000) <= 3000
	local dying = bleedingOut and not org.lastCriticalThoughtDying
	org.lastCriticalThoughtDying = dying

	if dying then
		owner:Thought(multiCauseDying[math.random(#multiCauseDying)], 28, "hypoxia_critical_dying", 0, color_red3)
	else
		owner:Thought(lowoxy[math.random(#lowoxy)], 28, "hypoxia_critical_air", 0, color_red3)
	end
	org.nextCriticalStatusNotify = now + 24
end

local not_enough_intake = {

	//"I have to breathe...",

	//"I gotta take a break...",

	//"Need a break from this... to breathe...",

	//"Resting sounds like a nice idea.",
	"I need to breathe...",
	"I'm struggling to get air.",
}

local barely_breathing = {
	"Breathing is so hard for some reason...",
	"I can't get enough air in...",
	"Every breath feels weak...",
}

local function oxygenIntakeThoughtExpired(ply)
	local current = IsValid(ply) and ply.organism
	if not current or not current.o2 then return true end

	local oxygen = tonumber(current.o2[1]) or 30
	local intake = tonumber(current.o2.curregen) or 0
	local demand = tonumber(current.losing_oxy) or 0
	return current.heartstop or current.otrub or (current.analgesia or 0) > 1.5 or intake >= demand or oxygen <= 12 or oxygen >= 25
end

local function barelyBreathingThoughtExpired(ply)
	local current = IsValid(ply) and ply.organism
	if not current or not current.o2 then return true end

	local intake = tonumber(current.o2.curregen) or 0
	local demand = tonumber(current.losing_oxy) or 0
	return current.heartstop or current.otrub or current.choking or (current.analgesia or 0) > 1.5 or intake < demand or intake >= demand * 1.3
end

local hypercapnia_phrases = {
	"My head is pounding and I feel so drowsy...",
	"Everything is spinning... I can't breathe it out...",
	"I feel heavy... like I'm suffocating slowly...",
}

local low_stamina = {
	"I'm tired of this...",
	"I need to slow down and catch my breath...",
	"I can barely keep going...",
}

local drop_mask = {
	"Drop the fucking mask.",
	"I cant breathe in this mask...",
	"It's fucking disgusting in this mask, I cant breathe...",
	"Fucking stinks... Gotta take this mask off...",
}

local intracranial_bleed_phrases = {
	"I have a really bad pounding headache...",
	"My head feels like it's about to burst...",
	"There's this awful pressure building in my skull...",
	"Something's really wrong inside my head...",
	"My head is throbbing like crazy...",
}



local drugged = {

	"Ohhh hohoohoooo Ie-like it.....",

	"Fukkenh awesomee..... ffffeeelin gooooood..",

	"That's theh sStuffff DUDeeee",

	"I reallly like whatEvER I'm feeling right now....",

	"Oh yeahhhh this feels gooood!",

	"I want to feel likhe this for theRRRREST of my life",

	"Why am I here even?.. wWhatever whuhhh heh",

	"Whoa re you? Gett outtaheree...",

	"Don't want anything else... this is pERRRfect!..",

}



local fireCOCheckInterval = 0.5
local fireCORadius = 450
local fireCOOpenAirMax = 2
local fireCOEnclosedMax = 10
local fireCORampRate = 0.4

local function HasGasMaskProtection(owner)
	return owner.armors and owner.armors["face"] == "mask2"
end

local function GetNearbyFireCOExposure(owner)
	local pos = owner:GetPos()
	local exposure = 0

	for _, fire in ipairs(ents.FindInSphere(pos, fireCORadius)) do
		if IsValid(fire) and fire:GetClass() == "vfire" then
			local dist = pos:Distance(fire:GetPos())
			local proximity = math.Clamp(1 - dist / fireCORadius, 0, 1)
			local fireStrength = math.Clamp((fire.life or 0) / vFireMaxLife, 0.15, 1)
			exposure = math.max(exposure, proximity * fireStrength)
		end
	end

	if exposure <= 0 then return 0 end

	local tr = util.TraceLine({
		start = pos,
		endpos = pos + Vector(0, 0, 8192),
		mask = MASK_SOLID_BRUSHONLY,
	})

	local openAir = tr.HitSky or not tr.Hit

	return exposure * (openAir and fireCOOpenAirMax or fireCOEnclosedMax)
end

local BREATH_RECOVERY = {minHold = 4, fullHold = 14, fadeTime = 12}
local BREATH_HOLD_USE_MUL = 0.3

function hg.organism.GetBreathHoldUseMul(org)
	return org.holdingbreath and BREATH_HOLD_USE_MUL or 1
end

function hg.organism.UpdateBreathRecovery(org, timeValue)
	if org.holdingbreath then
		org.breathHeldTime = (org.breathHeldTime or 0) + timeValue
		local strain = (org.breathHeldTime - BREATH_RECOVERY.minHold) / (BREATH_RECOVERY.fullHold - BREATH_RECOVERY.minHold)
		org.breathRecovery = math.max(org.breathRecovery or 0, math.Clamp(strain, 0, 1))
		return 0
	end

	org.breathHeldTime = 0
	org.breathRecovery = math.Approach(org.breathRecovery or 0, 0, timeValue / BREATH_RECOVERY.fadeTime)

	return org.breathRecovery
end

local bit_band,util_PointContents = bit.band,util.PointContents



local color_white, color_red, color_red2, color_red3 = Color(255, 255, 255), Color(255, 0, 0), Color(200, 55, 55), Color(255, 100, 100)

local co2Config = {
	normal = 40,
	min = 15,
	max = 110,
	startAdjust = 45,
	pressureAdjustion = 0.5,
	upRate = 0.8,
	downRate = 1.2,
	perfusionBlowOffMin = 0.4,
	driveStart = 42,
	driveRange = 25,
	panicStart = 8,
	panicGain = 0.05,
	etco2Rate = 8,
	etco2FlowFull = 0.7,
	etco2VasodilationStart = 45,
	etco2VasodilationRange = 30,
	etco2VasodilationPressure = 0.5,
	cprMin = 10,
	cprMax = 20,
	lactateNormal = 1,
	lactateMax = 20,
	lactateClear = 0.01,
	ischemiaMax = 600,
	reperfusionLactate = 120,
	reperfusionCO2 = 60,
	tourniquetLimbs = {"larm", "rarm", "lleg", "rleg"},
	amputationKeys = {"larmamputated", "rarmamputated", "llegamputated", "rlegamputated"},
}

local function countTourniquetHuys(owner)
	if not hg.GetTourniquetCountOnLimb then return 0 end
	local count = 0
	for _, limb in ipairs(co2Config.tourniquetLimbs) do
		count = count + hg.GetTourniquetCountOnLimb(owner, limb)
	end
	return count
end

local function updateCO2(owner, org, timeValue, ventilating, exerting, staminaValue, metabolismMul)
	local cfg = co2Config
	local perfusion = math.Clamp(tonumber(org.circulatoryO2Reserve) or 1, 0, 1)
	local hypoxia = math.Clamp((15 - (tonumber(org.o2[1]) or 30)) / 15, 0, 1)
	local seizure = org.seizureActive and 1 or 0
	local exhausted = exerting and staminaValue < 20 and 1 or 0

	local lactate = math.max(tonumber(org.lactaid) or cfg.lactateNormal, 0)
	lactate = lactate + timeValue * ((1 - perfusion) * 0.06 + hypoxia * 0.05 + exhausted * 0.03 + seizure * 0.04)
	lactate = math.Approach(lactate, cfg.lactateNormal, timeValue * math.max(lactate - cfg.lactateNormal, 0) * cfg.lactateClear * perfusion * (1 - math.Clamp(tonumber(org.hepaticFailure) or 0, 0, 1) * 0.75))

	local tourniquets = countTourniquetHuys(owner)
	local lastCount = org.sharpieOnTourniquet or tourniquets
	local ischemia = math.min((tonumber(org.tourniquetPoison) or 0) + timeValue * tourniquets, cfg.ischemiaMax)
	local spike = 0
	if tourniquets < lastCount then
		spike = ischemia * (lastCount - tourniquets) / lastCount
		ischemia = ischemia - spike
	end
	org.tourniquetPoison = ischemia
	org.sharpieOnTourniquet = tourniquets
	lactate = math.min(lactate + spike / cfg.reperfusionLactate, cfg.lactateMax)
	org.lactaid = lactate

	local muscle = 0
	for _, limb in ipairs(hg.SoftTissue.LIMBS) do
		muscle = muscle + math.Clamp(tonumber(hg.SoftTissue.GetMuscle(org, limb)) or 0, 0, 1)
	end
	local lost = 0
	for _, key in ipairs(cfg.amputationKeys) do
		if org[key] then lost = lost + 1 end
	end
	local temperature = tonumber(org.temperature) or 36.7
	local production = metabolismMul * (1
		+ (exerting and Lerp(math.Clamp(staminaValue / 100, 0, 1), 0.8, 0.3) or 0)
		+ math.Clamp((temperature - 37.5) * 0.1, 0, 0.4)
		+ seizure * 0.8
		+ math.Clamp((lactate - 2) * 0.05, 0, 0.4)
		+ math.min(muscle * 0.08, 0.3)
		- (org.paralyzed and 0.25 or 0)
		- math.Clamp((33 - temperature) * 0.05, 0, 0.45)
		- lost * 0.06)
	production = math.max(production, 0.3)
	org.metabolicDemand = production

	local lungDamage = (math.Clamp(tonumber(org.lungsL[1]) or 0, 0, 1) + math.Clamp(tonumber(org.lungsR[1]) or 0, 0, 1)) / 2
	local deadSpace = math.Clamp(lungDamage * 0.5 + (org.pneumothorax or 0) * 0.6 + (org.hemothorax or 0) * 0.5, 0, 0.9)
	local airway = (org.needle or 0) > 0 and 1 or math.Clamp(1 - (org.trachea or 0) * 0.8, 0.1, 1)
	local ventilation = 0
	if ventilating then
		ventilation = (tonumber(org.respiratoryRate) or 14) / 14 * (org.breathDepth or 1) * (org.breathEfficiency or 1) * airway * (1 - deadSpace)
			* (1 - math.Clamp(tonumber(org.chest) or 0, 0, 1) * 0.3)
	end
	local blowOff = ventilation * Lerp(perfusion, cfg.perfusionBlowOffMin, 1)

	local paco2 = math.Clamp(tonumber(org.paco2) or cfg.normal, cfg.min, cfg.max) + spike / cfg.reperfusionCO2
	if blowOff > 0.05 then
		local target = math.Clamp(cfg.normal * production / blowOff, cfg.min, cfg.max)
		local downRate = cfg.downRate * (1 + (org.breathRecovery or 0) * 3)
		paco2 = math.Approach(paco2, target, timeValue * (target > paco2 and cfg.upRate * production or downRate))
	else
		paco2 = paco2 + timeValue * cfg.upRate * production * hg.organism.GetBreathHoldUseMul(org)
	end
	paco2 = math.Clamp(paco2, cfg.min, cfg.max)
	org.paco2 = paco2

	local drugDrive = 1 - math.Clamp(tonumber(org.drugRespiratoryDepression) or 0, 0, 1)
	local chemoDrive = math.max((paco2 - cfg.driveStart) / cfg.driveRange, (lactate - 2) / 6, hypoxia)
	org.breathPanic = math.Clamp(math.Clamp(chemoDrive, 0, 1) * drugDrive + math.Clamp(tonumber(org.panicattack) or 0, 0, 1) * 0.6, 0, 1)

	local etco2Target = 0
	if org.heartstop or (tonumber(org.pulse) or 0) <= 0 then
		if (org.cprSupportUntil or 0) > CurTime() then
			etco2Target = Lerp(math.Clamp(hg.organism.GetSupportedCirculationFloor(org) / 0.55, 0, 1), cfg.cprMin, cfg.cprMax)
		end
	elseif ventilating then
		local flow = math.Clamp(tonumber(org.cardiacOutput) or perfusion, 0, 1)
		etco2Target = paco2 * (1 - deadSpace * 0.6) * math.Clamp(flow / cfg.etco2FlowFull, 0, 1)
	end
	org.etco2 = math.Approach(tonumber(org.etco2) or etco2Target, etco2Target, timeValue * cfg.etco2Rate)

	local excess = math.Clamp((paco2 - cfg.startAdjust) * cfg.pressureAdjustion, 0, 30)
	if excess > cfg.panicStart and not org.otrub and hg.organism.AddPanicAttack then
		hg.organism.AddPanicAttack(org, timeValue * (excess - cfg.panicStart) / (30 - cfg.panicStart) * cfg.panicGain, true)
	end
	return excess
end

---@param org table<string, any>
module[2] = function(owner, org, timeValue)

	local o2 = org.o2
	if not org.alive then
		if hg.organism and hg.organism.BeginPostMortemDecay then
			hg.organism.BeginPostMortemDecay(org)
		end
		o2.curregen = 0
		org.oxygenIntakeAvailable = false
		org.lungsfunction = false
		org.etco2 = 0
		return
	end

	if hg.organism.OrganSystemsEnabled and not hg.organism.OrganSystemsEnabled() then
		o2[1] = o2.range
		o2.curregen = o2.regen
		org.bloodO2Cap = o2.range
		org.oxygenIntakeAvailable = true
		org.lungsfunction = true
		org.exertionO2Debt = 0
		org.exertionWork = 0
		org.opioidRespiratoryDepression = 0
		org.drugRespiratoryDepression = 0
		org.bradyapnea = 0
		org.respiratoryRate = 14
		org.respiratoryArrest = false
		org.circulatoryO2Reserve = 1
		org.co2 = 0
		org.paco2 = 40
		org.etco2 = nil
		org.breathPanic = 0
		org._zeroO2Time = 0
		if org.brain >= hg.organism.BRAIN_DEATH and org.alive then
			if hg.organism.KillFatalBrainDamage then
				hg.organism.KillFatalBrainDamage(org)
			else
				org.alive = false
			end
		end
		return
	end

	if (org.spawnOxygenGraceUntil or 0) > CurTime() then
		o2[1] = o2.range
		o2.curregen = o2.regen
		org.exertionO2Debt = 0
		org.co2 = 0
		org.paco2 = 40
		org.etco2 = nil
		org.breathPanic = 0
		org.oxygenIntakeAvailable = true
		org.lungsfunction = true
		org.bloodO2Cap = o2.range
		org.perfusionO2Cap = o2.range
		org.circulatoryO2Reserve = 1
		return
	end

	local staminaValue = org.stamina and org.stamina[1] or lowStaminaO2Start
	local activelyExerting = org.stamina and (org.stamina.sub or 0) > 0.05 or false
	if owner:IsPlayer() and not owner:InVehicle() then
		local deliberatelyMoving = owner:KeyDown(IN_FORWARD) or owner:KeyDown(IN_BACK) or owner:KeyDown(IN_MOVELEFT) or owner:KeyDown(IN_MOVERIGHT)
		activelyExerting = activelyExerting or (deliberatelyMoving and owner:GetVelocity():Length2D() > 25)
	end
	org.exertionWork = (activelyExerting and 0.1 + math.Clamp((org.stamina and tonumber(org.stamina.sub) or 0) / 15, 0, 1) * 0.7 + math.Clamp(1 - staminaValue / 100, 0, 1) * 0.2 or 0)
		+ (org.seizureActive and 0.8 or 0)
	local activity = org.stamina and tonumber(org.stamina.activitySub) or 0
	local loadTarget = activity > 0.05 and math.min(0.1 + math.Clamp(activity / 15, 0, 1) * 0.7 + math.Clamp(1 - staminaValue / 100, 0, 1) * 0.2, 1) or 0
	org.exertionLoad = math.Approach(org.exertionLoad or 0, loadTarget, timeValue * (loadTarget > (org.exertionLoad or 0) and 0.08 or 0.025))

	local exertionO2Debt = math.Clamp(org.exertionO2Debt or 0, 0, o2.range)
	local exertionO2Mul = owner.GetTraitMultiplier and owner:GetTraitMultiplier("exertion_oxygen_debt", 1) or 1
	if activelyExerting and staminaValue < lowStaminaO2Start then
		if staminaValue > criticalStaminaO2Start then
			local severity = math.Clamp((lowStaminaO2Start - staminaValue) / (lowStaminaO2Start - criticalStaminaO2Start), 0, 1)
			exertionO2Debt = math.Approach(exertionO2Debt, lowStaminaO2DebtMax * severity * exertionO2Mul, timeValue * 0.45 * exertionO2Mul)
		else
			local criticalSeverity = math.Clamp((criticalStaminaO2Start - staminaValue) / criticalStaminaO2Start, 0, 1)
			-- Reaching zero stamina is dangerous only if the player keeps pushing.
			-- At full exhaustion this takes roughly forty seconds to reach the
			-- blackout band, giving the player a meaningful chance to stop and rest.
				exertionO2Debt = math.min(exertionO2Debt + timeValue * (0.2 + criticalSeverity * 0.35) * exertionO2Mul, o2.range)
		end
	else
		exertionO2Debt = math.Approach(exertionO2Debt, 0, timeValue * 1.5)
	end
	exertionO2Debt = math.max(exertionO2Debt, math.Approach(exertionO2Debt, org.stamina and (org.stamina.o2Strain or 0) * exertionO2Mul or 0, timeValue * 2.5))
	org.exertionO2Debt = exertionO2Debt
	local exertionO2Cap = math.max(o2.range - exertionO2Debt, 0)

	-- Opioid overdose suppresses breathing directly. Naloxone lowers the active
	-- load, and a sufficiently severe overdose stops respiration until the load
	-- falls again; death then proceeds through the normal hypoxia/O2 path.
	local analgesiaLoad = math.Clamp(((org.analgesia or 0) - 1.5) / 2.5, 0, 1)
	local painkillerLoad = math.Clamp(((org.painkiller or 0) - 2.4) / 1.6, 0, 1)
	local naloxoneProtection = math.Clamp((org.naloxone or 0) / 4, 0, 1)
	local mildOpioidLoad = math.Clamp(org.analgesia or 0, 0, 1.5) / 1.5 * 0.1 + math.Clamp(org.painkiller or 0, 0, 2.4) / 2.4 * 0.1
	local opioidRespiratoryDepression = math.Clamp((analgesiaLoad + painkillerLoad + mildOpioidLoad) * (1 - naloxoneProtection), 0, 1)
	local zerlkersRespiratoryDepression = math.Clamp(org.zerlkersOverdose or 0, 0, 1)
	local drugRespiratoryDepression = math.max(opioidRespiratoryDepression, zerlkersRespiratoryDepression)
	local leftLungDamage = math.Clamp(tonumber(org.lungsL[1]) or 0, 0, 1)
	local rightLungDamage = math.Clamp(tonumber(org.lungsR[1]) or 0, 0, 1)
	local lungDamage = (leftLungDamage + rightLungDamage) / 2
	local lungBradyapnea = math.Clamp(lungDamage ^ 1.35, 0, 1)
	local drugBradyapnea = math.Clamp((drugRespiratoryDepression - 0.08) / 0.92, 0, 1)
	local bradyapnea = math.max(drugBradyapnea, lungBradyapnea, math.Clamp(tonumber(org.spinalBradypnea) or 0, 0, 1))
	org.opioidRespiratoryDepression = opioidRespiratoryDepression
	org.drugRespiratoryDepression = drugRespiratoryDepression
	org.bradyapnea = bradyapnea
	org.respiratoryRate = math.Round(Lerp(bradyapnea, 14, 4))
	hg.organism.Breathing.Apply(owner, org)
	if drugRespiratoryDepression >= opioidRespiratoryArrestThreshold then
		org.respiratoryArrest = true
	elseif org.respiratoryArrest and hg.organism.CanRescueRespiratoryArrest(org) then
		org.respiratoryArrest = false
	end

	local bloodO2Cap = org.bloodO2Cap or o2.range

	local bodyTemperature = org.temperature or 36.7
	local coldO2Stress = bodyTemperature < 35 and math.Clamp(math.Remap(bodyTemperature, 35, 26, 0, 1), 0, 1) or 0
	-- Shivering raises demand early in hypothermia, then deeper cooling reduces
	-- whole-body metabolism and oxygen consumption. This is protective only while
	-- the lungs and circulation still provide oxygen; the cold lung penalties
	-- below continue to limit regeneration and maximum O2.
	local shiveringO2Demand = bodyTemperature < 35 and math.Clamp(math.Remap(bodyTemperature, 35, 32, 0, 0.25), 0, 0.25) or 0
	local coldMetabolicPreservation = bodyTemperature < 32 and math.Clamp(math.Remap(bodyTemperature, 32, 28, 0, 0.45), 0, 0.45) or 0
	local altitudeO2K = 1
	org.altitudeMeters = 0
	if ZCityWind and ZCityWind.Config and ZCityWind.Config.AtmosphereEnabled and ZCityWind.GetAtmosphereAtZ then
		local altitude = ZCityWind.GetGameplayAltitude(owner:GetPos().z)
		org.altitudeMeters = altitude
		altitudeO2K = math.Clamp(ZCityWind.GetGameplayPressureRatio(altitude), 0.35, 1)
	end
	org.airPressureRatio = altitudeO2K
	local coldOxygenUseMul = (1 + shiveringO2Demand) * (1 - coldMetabolicPreservation)
	local losing_oxy = timeValue * math.Clamp(org.o2[1] / 30, 0.25, 1) * coldOxygenUseMul * (org.hopelessO2Mul or 1) * (1 + (org.feverK or 0) * 0.2)
		* hg.organism.GetAdrenalineHypoxiaMul(org, "oxygenUseCut")

	org.losing_oxy = losing_oxy

	if not org.heartstop then
		o2[1] = max(o2[1] - losing_oxy * hg.organism.GetBreathHoldUseMul(org), 0)
	end

	local ent = hg.GetCurrentCharacter(owner)

	local bone = ent:LookupBone("ValveBiped.Bip01_Head1")



	if (not bone) or (bone < 0) then bone = 6 end



	local head = ent:GetBonePosition(bone)

	

	if not head then

		head = ent:GetBonePosition(0)

	end



	if org.o2.curregen == 0 and org.holdingbreath then

		togglebreath(owner, false)

	end



	if org.holdingbreath then

		//org.stamina[1] = max(org.stamina[1] - timeValue * 15,0)

		if org.stamina[1] < 90 or org.o2[1] <= 10 then

			togglebreath(owner, false)

		end

		

		if owner.releasebreathe and owner.releasebreathe < CurTime() then

			togglebreath(owner, false)

			owner.releasebreathe = nil

		end

	end



	if not head then head = owner:GetPos() end

	

	local inwater = bit_band(util_PointContents(head),CONTENTS_WATER) == CONTENTS_WATER
	local scubaOxygenActive = owner:IsPlayer() and inwater and hasScubaOxygen(owner)
	org.scubaOxygenActive = scubaOxygenActive
	org.hyperoxia = math.Approach(tonumber(org.hyperoxia) or 0, scubaOxygenActive and 1 or 0, timeValue / (scubaOxygenActive and 120 or 60))

	

	org.needle = math.Approach(math.max(tonumber(org.needle) or 0, 0), 0, timeValue / 1200)
	local needleActive = org.needle > 0
	local needleAirwayActive = needleActive and (org.trachea or 0) > 0
	if needleAirwayActive then
		org.trachea = math.Approach(org.trachea, 0, timeValue / tracheaHealingTime)
		if org.trachea == 0 then org.tracheaPath = nil end
		if not (org.heartstop or org.respiratoryArrest or (org.hemothorax or 0) >= 0.9
			or org.lungsL[1] >= 1 and org.lungsR[1] >= 1) then
			org.lungsfunction = true
		end
	end
	local success = owner:IsBerserk() or (not org.heartstop and not org.respiratoryArrest and org.alive and org.lungsfunction)

	local couldBreathe = success

	if inwater and owner:IsPlayer() and hg.organism.HasUnderwaterOxygen(org) then inwater = false end
	if success and owner:IsPlayer() and inwater then success = false end
	if hg.organism.UpdatePneumonia then hg.organism.UpdatePneumonia(owner, org, timeValue, inwater) end

	if success and org.choking then org.needfake = true success = false end

	if success and org.vomitInThroat then success = false end

	if hg.organism.TmpBrainstemBreath(org, timeValue) > 0 then
		success = false
		if org.tmpApnea then couldBreathe = false end
	end

	org.breathObstructed = couldBreathe and not success
	org.breathFailed = not couldBreathe
	org.breathStateAt = CurTime()

	org.choking = false

	org.pneumothorax = math.Clamp(tonumber(org.pneumothorax) or 0, 0, 1)
	org.hemothorax = math.Clamp(tonumber(org.hemothorax) or 0, 0, 1)
	org.hemothoraxTrauma = math.Clamp(tonumber(org.hemothoraxTrauma) or 0, 0, 1)
	org.hemothoraxL = math.Clamp(tonumber(org.hemothoraxL) or 0, 0, 1)
	org.hemothoraxR = math.Clamp(tonumber(org.hemothoraxR) or 0, 0, 1)

	local owner = org.owner
	if (org.brokenribs or 0) > 0 and org.lungsL[2] ~= 1 and org.lungsR[2] ~= 1 and IsValid(owner) and owner:IsPlayer() and owner:GetVelocity():Length2D() > 150 then
		if math.Rand(0, 1) < timeValue * org.brokenribs * 0.002 then
			local tissueOnly = hg.SimpleHealth.RibTissueDamage(org, 1)
			if not tissueOnly then
				local lung = math.random(2) == 1 and org.lungsL or org.lungsR
				lung[2] = 1
				org.internalBleed = math.min((org.internalBleed or 0) + math.Rand(0.15, 0.35), 10)
			end
			if owner.Thought then
				owner:Thought(tissueOnly and "My broken ribs are tearing me up." or "A broken rib punctured my lung.", 4, "thought_ribs_lung", 0, Color(255, 210, 210))
			end
		end
	end

	local hasPneumothorax = org.lungsR[2] == 1 or org.lungsL[2] == 1

	-- A decompression needle vents an existing pneumothorax; it must never make
	-- an uninjured lung become punctured. The actual puncture remains until the
	-- lung is repaired, so the condition can return after the temporary vent ends.
	local chestSealed = (org.chestSealUntil or 0) > CurTime()
	if hasPneumothorax and not needleActive and not chestSealed then
		org.pneumothorax = min(org.pneumothorax + timeValue / 12 * (org.lungsL[2] + org.lungsR[2]) * math.Clamp(org.conditionResistanceMul or 1, 0.05, 1), (org.lungsL[2] + org.lungsR[2]) / 2)
	else
		org.pneumothorax = max(org.pneumothorax - timeValue / ((chestSealed and not needleActive) and 45 or 10), 0)
	end

	local tensionPneumothorax = math.Clamp((org.pneumothorax - 0.5) / 0.5, 0, 1)
	if tensionPneumothorax > 0 and org.alive and not org.heartstop then
		org.heartStrain = math.Clamp((org.heartStrain or 0) + timeValue * tensionPneumothorax / 60, 0, 1)
		if org.heartStrain > 0.4 and (org.heart or 0) < 0.35 then
			org.heart = math.min((org.heart or 0) + timeValue * tensionPneumothorax ^ 2 * 0.0015, 0.35)
		end
	end

	local internalBleedPeak = math.max(tonumber(org.internalBleedPeak) or 0, tonumber(org.internalBleed) or 0, 0)
	local internalBleedComplication = math.Clamp(tonumber(org.internalBleedComplication) or 0, 0, 1)
	local thoracicOrganDamage = math.Clamp(math.max(
		org.heart or 0,
		org.trachea or 0,
		org.lungsL[1] or 0,
		org.lungsR[1] or 0
	), 0, 1)
	local bleedSeverity = math.Clamp((internalBleedPeak - 0.5) / 5.5, 0, 1)
	local traumaHemothorax = thoracicOrganDamage > 0.05 and math.Clamp(0.35 + thoracicOrganDamage * 1.1, 0, 1) * math.Clamp(internalBleedPeak / 2.5, 0, 1) or 0
	local incidentalHemothorax = org.internalBleedHemothoraxRisk and (org.internalBleedDuration or 0) > 30 and math.Clamp(0.5 + (internalBleedPeak - 4) / 12, 0, 0.9) or 0
	local hemothoraxDrive = math.max(traumaHemothorax, incidentalHemothorax)
	if hemothoraxDrive > 0.005 and (org.internalBleed or 0) > 0.05 then
		if org.internalBleedLungSide != "L" and org.internalBleedLungSide != "R" then
			org.internalBleedLungSide = math.random(2) == 1 and "L" or "R"
		end

		local fillTime = Lerp(math.max(bleedSeverity, internalBleedComplication), 240, 90)
		local bilateral = bleedSeverity >= 0.8 and thoracicOrganDamage >= 0.75
		local hemothoraxTarget = hemothoraxDrive
		local targetL = (bilateral or org.internalBleedLungSide == "L") and hemothoraxTarget or 0
		local targetR = (bilateral or org.internalBleedLungSide == "R") and hemothoraxTarget or 0

		local conditionMul = math.Clamp(org.conditionResistanceMul or 1, 0.05, 1)
		org.hemothoraxL = max(org.hemothoraxL, math.Approach(org.hemothoraxL, targetL, timeValue / fillTime * conditionMul))
		org.hemothoraxR = max(org.hemothoraxR, math.Approach(org.hemothoraxR, targetR, timeValue / fillTime * conditionMul))
	end

	local hemothoraxSides = max(org.hemothoraxL, org.hemothoraxR) * 0.75 + math.min(org.hemothoraxL, org.hemothoraxR) * 0.25
	org.hemothorax = math.Clamp(max(org.hemothoraxTrauma, hemothoraxSides), 0, 1)

	-- Relative arterial oxygenation (0..30 game scale). The nonlinear reserve
	-- means moderate gas-exchange impairment does not immediately equal severe
	-- arterial desaturation.
	local lungGasExchange = 1 - lungDamage
	local airwayGasExchange = needleActive and 1 or math.Clamp(1 - (org.trachea or 0) * 0.8, 0, 1)
	local thoracicGasExchange = math.Clamp(1 - (org.pneumothorax or 0) * 0.70 - (org.hemothorax or 0) * 0.65 - (tonumber(org.pulmonaryEmbolism) or 0) * 0.6 - (tonumber(org.lungWater) or 0) * 0.65 - (tonumber(org.pneumonia) or 0) * 0.35, 0, 1)
	local respiratoryDrive = math.Clamp(1 - math.max(drugRespiratoryDepression * 0.95, math.Clamp(tonumber(org.spinalBradypnea) or 0, 0, 1) * 0.85), 0, 1)
	local ventilationAvailable = success and 1 or 0
	local rawGasExchange = math.Clamp(lungGasExchange * airwayGasExchange * thoracicGasExchange * respiratoryDrive * ventilationAvailable * org.breathEfficiency * org.breathDepth, 0, 1)
	local saturationReserve = rawGasExchange > 0 and (1 - (1 - rawGasExchange) ^ 3.2) or 0
	local altitudeSaturation = Lerp(altitudeO2K, 0.55, 1)
	local airwayO2Cap = hg.organism.GetAirwayOxygenCap(org)
	local arterialO2Target = math.min(o2.range * saturationReserve * altitudeSaturation, airwayO2Cap)
	-- Desaturation/reoxygenation takes time instead of teleporting with one tick.
	local currentBloodO2 = math.Clamp(tonumber(org.bloodO2Cap) or o2.range, 0, o2.range)
	local breathRecovery = hg.organism.UpdateBreathRecovery(org, timeValue)
	local arterialChangeRate = arterialO2Target < currentBloodO2 and 0.055 or 0.22 * (1 + breathRecovery * 2)
	bloodO2Cap = math.Approach(currentBloodO2, arterialO2Target, timeValue * o2.range * arterialChangeRate)
	org.bloodO2Cap = bloodO2Cap



		if org.lastCOBreathe and org.lastCOBreathe + 1 > CurTime() then

		org.COregen = math.Approach(org.COregen, 30, timeValue * 1)

	else

		org.COregen = math.Approach(org.COregen, 0, timeValue * 0.5)

	end

	if (org._nextFireCOCheck or 0) <= CurTime() then
		org._nextFireCOCheck = CurTime() + fireCOCheckInterval
		if not HasGasMaskProtection(owner) then
			local exposure = GetNearbyFireCOExposure(owner)
			if exposure > 0 then
				org.fireCOExposure = math.Approach(org.fireCOExposure or 0, exposure, fireCOCheckInterval * fireCORampRate)
				org._lastFireCOExposure = CurTime()
			end
		end
	end

	if not org._lastFireCOExposure or org._lastFireCOExposure + 1.5 < CurTime() then
		org.fireCOExposure = math.Approach(org.fireCOExposure or 0, 0, timeValue * 8)
	end

	

	org.CO = max(org.CO - timeValue, 0)

	local ventilating = success and not org.holdingbreath and not (org.is_sprayed_at or owner:GetNetVar("zableval_masku", false))
	local co2 = math.Clamp(tonumber(org.co2) or 0, 0, 30)
	if not org.simpleMode then
		co2 = updateCO2(owner, org, timeValue, ventilating, activelyExerting, staminaValue, coldOxygenUseMul)
	elseif ventilating then
		local gasImpairment = 1 - math.Clamp(lungGasExchange * airwayGasExchange * thoracicGasExchange, 0, 1)
		local retention = math.Clamp(bradyapnea * 0.6 + gasImpairment * 0.5, 0, 1)
		local co2Target = 30 * retention
		co2 = math.Approach(co2, co2Target, timeValue * (co2Target > co2 and 0.4 or 0.6 * (1 + breathRecovery * 3)))
	else
		co2 = math.min(co2 + timeValue * 0.4 * hg.organism.GetBreathHoldUseMul(org), 30)
	end
	org.co2 = co2

	local hypercapnia = math.Clamp((co2 - 6) / 14, 0, 1)
	local hypercapniaO2Cap = o2.range * (1 - math.Clamp((co2 - 6) / 24, 0, 0.6))
	if hypercapnia > 0 then
		org.disorientation = math.max(org.disorientation or 0, hypercapnia * 1.2)
	end
	if co2 > 18 and not org.heartstop then
		org.heartStrain = math.Clamp((org.heartStrain or 0) + timeValue * (co2 - 18) / 12 / 90, 0, 1)
	end
	if co2 > 12 then
		org.consciousness = math.min(org.consciousness, math.Clamp(1 - (co2 - 12) / 12, 0, 1))
	end
	if org.isPly and not org.otrub and not org.heartstop and co2 > 8 then
		org.owner:Notify(hypercapnia_phrases[math.random(#hypercapnia_phrases)], 40, "hypercapnia", 2)
	end

	if success then

		local oxygenate = hg.organism.OxygenateBlood(org) * 0.5

		local lerp = math.Clamp((org.pulse or 0) / 30, 0, 1) ^ 0.5

		local regen = Lerp(lerp, 0, o2.regen * oxygenate * math.Rand(0.95, 1.05))



		org.CO = min(org.CO + (org.COregen > 0 and timeValue * 1.5 or 0), 30)

		if (org.fireCOExposure or 0) > 0 and not org.holdingbreath then
			local breathMul = math.Clamp(regen / math.max(o2.regen or 4, 1), 0.25, 2)
			org.CO = min(org.CO + timeValue * org.fireCOExposure * 0.17 * breathMul, 30)
		end



		-- CO poisoning only affects consciousness once meaningful (above ~10).
		-- Below that, hemoglobin still carries enough oxygen.
		if org.CO > 10 then
			org.consciousness = math.min(org.consciousness, (30 - org.CO) / 30)
		end

		local totalAdrenaline = (org.adrenaline or 0) + (org.noradrenaline or 0)
		if totalAdrenaline > 0.5 then
			org.CO = math.max(org.CO - timeValue * math.Clamp(totalAdrenaline * 0.5, 0.25, 2), 0)
			org.COregen = math.max(org.COregen - timeValue * math.Clamp(totalAdrenaline * 0.5, 0.25, 2), 0)
		end



		local mask_blevota = owner:GetNetVar("zableval_masku", false)



		local sprayed = org.is_sprayed_at

		org.is_sprayed_at = nil



		local pulseMultiplier = math.Clamp((org.heartbeat or 75) / 75, 0.8, 1.5)
		local pulsePerfusionK = math.Clamp(((org.pulse or 70) - 15) / 55, 0.12, 1)
		local circulationK = math.Clamp(org.cardiacOutput or (pulseMultiplier * pulsePerfusionK), 0.05, 1.5)

		local coBreathePenalty = org.CO > 0 and (1 - math.Clamp(org.CO / 15, 0, 0.8)) or 1
		local coldO2RegenK = Lerp(coldO2Stress, 1, 0.55)
		local opioidBreathingK = math.Clamp(1 - drugRespiratoryDepression * 1.15, 0.05, 1)
		local roleO2RegenMul = hg.GetSubRolePerk and hg.GetSubRolePerk(owner, "O2RegenMul", 1) or 1
		local regenerate = regen * timeValue * 4 * circulationK * (mask_blevota and 0 or 1) * ((org.temperature > 38) and math.Clamp(math.Remap(org.temperature, 38, 41, 1, 0.1), 0.1, 1) or 1) * coldO2RegenK * altitudeO2K * coBreathePenalty * opioidBreathingK * roleO2RegenMul
		-- Berserk repairs the airway and makes it immune to both the ongoing
		-- breathing deterioration below and its associated oxygen penalties.
		local berserkAirwayProtected = owner:IsBerserk()
		if berserkAirwayProtected then
			org.trachea = 0
			org.tracheaPath = nil
		end
		local tracheaDamage = (berserkAirwayProtected or needleActive) and 0 or math.Clamp(org.trachea or 0, 0, 1)
		local tracheaIntakeK = 1 - (tracheaDamage * 0.15 + tracheaDamage * tracheaDamage * 0.55)
		regenerate = regenerate * math.Clamp(tracheaIntakeK, 0.3, 1) * (1 + (org.breathRecovery or 0) * 2)

		local coldO2Cap = o2.range * Lerp(coldO2Stress, 1, 0.7)
		-- Thin air reduces intake directly, while blood saturation falls more
		-- gradually than ambient pressure itself.
		local altitudeO2Cap = o2.range * Lerp(altitudeO2K, 0.5, 1)
		-- The reserve cap must follow remaining lung tissue as well as the intake
		-- rate above.  A small floor keeps a critically injured but not yet fully
		-- failed lung from snapping to zero in one tick.
		if org.heartstop then regenerate = 0 end
		local lungO2Cap = o2.range * math.max(1 - org.pneumothorax * org.pneumothorax, 0.1) * math.max(1 - (org.hemothorax or 0) * (org.hemothorax or 0), 0.1) * math.max(1 - (tonumber(org.lungWater) or 0) ^ 2, 0.1) * math.max(1 - lungDamage, 0.1)
		o2[1] = min(o2[1] + regenerate * math.Clamp(org.o2[1] / 30, 0.25, 1) * (org.holdingbreath and 0 or 1) * (sprayed and 0 or 1) * min((10 / max(org.CO,1)),1), min(lungO2Cap, bloodO2Cap, coldO2Cap, altitudeO2Cap, exertionO2Cap, airwayO2Cap, hypercapniaO2Cap))



		-- Hypotension/low pulse are applied once through current cardiac output
		-- and the delivery cap below; do not drain tissue O2 a second time here.

		-- Trachea damage from breathing - damages trachea when breathing, more breathing = more damage

		-- Needle prevents trachea damage, only triggers when trachea > 0.65

		if not berserkAirwayProtected and org.trachea > 0.65 and org.trachea < 1.0 and org.needle <= 0 then

			local breatheAmount = regenerate * 0.008

			if breatheAmount > 0.005 then

				org.trachea = min(org.trachea + breatheAmount, 1)

			end

		end



		-- Trachea gradual deterioration from 0.5+ based on lung function (hyperventilating = more damage)

		if not berserkAirwayProtected and org.trachea >= 0.5 and org.trachea < 1.0 and org.needle <= 0 then

			local breatheIntensity = math.max((regenerate / math.max(timeValue, 0.001)) / (o2.regen or 4), 0.1) * math.Clamp((org.pulse or 70) / 70, 0.8, 2.0)

			local damageFactor = (org.trachea - 0.4) / 0.6

			org.trachea = min(org.trachea + timeValue * 0.06 * breatheIntensity * damageFactor, 1)

		end



		-- Any trachea damage leaks O2. Above 0.5 the airway becomes progressively
		-- lethal: intake is already weaker and O2 is lost increasingly quickly.
		if tracheaDamage > 0 then
			local lethalSeverity = math.Clamp((tracheaDamage - 0.5) / 0.5, 0, 1)
			local tracheaDrain = tracheaDamage * tracheaDamage * 0.25 + lethalSeverity * lethalSeverity * 1.2
			o2[1] = max(o2[1] - timeValue * tracheaDrain, 0)
		end



		-- Open central arteries reduce cerebral inflow locally. Their systemic
		-- effect is already represented by actual blood loss -> preload/output ->
		-- perfusion, so do not delete arterial O2 here as a second hemorrhage path.
		if org.arterialwounds then
			local centralImpairment = 0
			for _, wound in pairs(org.arterialwounds) do
				local artery = wound[7]
				local boneName = string.lower(tostring(wound[4] or ""))
				local isCerebralInflow = artery == "arteria"
					and (string.find(boneName, "neck", 1, true) or string.find(boneName, "head", 1, true) or string.find(boneName, "spine4", 1, true))
				if isCerebralInflow and (wound[1] or 0) > 0 then
					local heldMul = hg.organism.GetWoundPressureBleedMultiplier(org, wound, true)
					if hg.GetTourniquetBleedMultiplier then
						heldMul = heldMul * hg.GetTourniquetBleedMultiplier(owner, wound[4], true)
					end
					centralImpairment = centralImpairment + heldMul
				end
			end

			local impairmentTarget = math.Clamp(centralImpairment, 0, 1)
			local impairmentNow = math.Clamp(org.arterialO2Impairment or 0, 0, 1)
			local impairmentRate = impairmentTarget > impairmentNow and timeValue / 18 or timeValue / 8
			org.arterialO2Impairment = math.Approach(impairmentNow, impairmentTarget, impairmentRate)
			org.arteriaO2Drain = false
			org.arterialO2Drain = false
		else
			org.arterialO2Impairment = math.Approach(org.arterialO2Impairment or 0, 0, timeValue / 8)
		end



		-- Trachea > 0.65: determine path once, then stick with it

		-- Needle prevents both

		if not berserkAirwayProtected and org.trachea > 0.65 and org.trachea < 1.0 and org.needle <= 0 and regenerate > 0 then

			-- First time above 0.65: choose path

			if not org.tracheaPath then

				org.tracheaPath = math.random() < 0.5 and "trachea" or "pneumothorax"

			end



			local damageSeverity = (org.trachea - 0.65) / 0.35

			local drainRate = regenerate * 0.003 * damageSeverity



			if org.tracheaPath == "trachea" then

				org.trachea = min(org.trachea + drainRate, 1)

			else

				org.pneumothorax = min(org.pneumothorax + drainRate * 0.5 * math.Clamp(org.conditionResistanceMul or 1, 0.05, 1), 1)

			end

		end



		o2.curregen = regenerate
		-- Downstream delivery values must only recover while the lungs are
		-- actually supplying oxygen. Keeping this separate from the stored O2
		-- pool prevents stale reserve from making vitals rebound after breathing
		-- has stopped.
		org.oxygenIntakeAvailable = regenerate > 0



		-- Struggling to catch breath: when curregen can't match O2 demand, extra drain from shallow breathing

		if not org.heartstop and o2.curregen >= 0 and o2.curregen < losing_oxy then

			local struggleRatio = 1 - (o2.curregen / losing_oxy)

			o2[1] = max(o2[1] - timeValue * struggleRatio * 0.65, 0)

		end

		if bradyapnea > 0 and not org.heartstop then
			o2[1] = max(o2[1] - timeValue * bradyapnea ^ 1.35 * 0.55, 0)
		end



		o2[1] = max(o2[1] - (org.CO > 0 and o2.curregen * 1.1 * (org.CO / 30) or 0),0)



		//org.owner:ResetNotification("oxygen_cantbreathe")

		//org.owner:ResetNotification("oxygen_cantbreathe2")

	else

		o2.curregen = 0
		org.oxygenIntakeAvailable = false

	end

	if not org.heartstop and o2[1] < 15 and o2.curregen * math.Clamp(o2[1] / 30, 0.25, 1) < losing_oxy then
		local hypoxia = (15 - o2[1]) / 15
		o2[1] = max(o2[1] - timeValue * (0.4 + hypoxia * 1.2), 0)
	end



	if owner:IsBerserk() and not org.heartstop then

		o2[1] = math.max(5, o2[1])

	end

	local bloodVolumeO2Reserve = math.Clamp(getBloodVolumeO2Limit(org.blood) / o2.range, 0, 1)
	local circulationFloor = hg.organism.GetSupportedCirculationFloor(org)
	local rawTissuePerfusion = max(math.min(
		hg.organism.GetCirculatoryOxygenReserve(org.pulse, tonumber(org.bloodPressure) or 90, org.blood),
		bloodVolumeO2Reserve
	) * (1 - hg.organism.UpdateExertionDeficit(org, timeValue)), circulationFloor, hg.organism.GetHypertensionPerfusionFloor and hg.organism.GetHypertensionPerfusionFloor(org) or 0)
	local tissuePerfusionTarget = rawTissuePerfusion
	local currentTissuePerfusion = math.Clamp(tonumber(org.circulatoryO2Reserve) or 1, 0, 1)
	local transitionTime = tissuePerfusionTarget < currentTissuePerfusion
		and 1
		or 5
	local tissuePerfusion = currentTissuePerfusion
		+ (tissuePerfusionTarget - currentTissuePerfusion) * (1 - math.exp(-timeValue / transitionTime))
	org.circulatoryO2Reserve = math.Clamp(tissuePerfusion, 0, 1)
	if hg.organism.EnforceBloodCirculationLimit(org) then
		tissuePerfusion = max(bloodVolumeO2Reserve, circulationFloor)
	end
	local perfusionO2Cap = o2.range * tissuePerfusion
	org.perfusionO2Cap = perfusionO2Cap
	local deliveryReserve = hg.organism.GetLimitingReserve(
		bloodO2Cap / o2.range,
		perfusionO2Cap / o2.range,
		exertionO2Cap / o2.range
	)
	local deliveryO2Cap = o2.range * deliveryReserve
	if not org.heartstop and o2[1] > deliveryO2Cap then
		local deliveryResponse = 1 - math.exp(-timeValue * 2)
		o2[1] = o2[1] + (deliveryO2Cap - o2[1]) * deliveryResponse
	end

	o2[1] = math.Clamp(o2[1], 0, o2.range)
	if org.heartstop then
		org.cardiacArrestO2Start = math.Clamp(org.cardiacArrestO2Start or o2[1], 0, o2.range)
		-- Arrest stops new delivery, but it does not erase already oxygenated tissue.
		-- Drain the captured reserve over the arrest window without snapping it to
		-- an arbitrary low cap first.
		o2[1] = min(o2[1], max(org.cardiacArrestO2Start, o2.range * circulationFloor))
		local arrestDrainRate = max(org.cardiacArrestO2Start, 0.1) / cardiacArrestO2DrainTime
		o2[1] = math.Approach(o2[1], 0, timeValue * arrestDrainRate * (1 - circulationFloor))
	end
	if circulationFloor <= 0 and (tonumber(org.pulse) or 0) <= 0 and (tonumber(org.bloodPressure) or 0) <= 0 then
		o2[1] = math.Approach(o2[1], 0, timeValue * o2.range / cardiacArrestO2DrainTime)
	end

	

	if org.isPly and not org.otrub and not org.holdingbreath and o2.curregen < losing_oxy and org.analgesia <= 1.5 and !org.heartstop then

		if mask_blevota then

			if o2[1] < 15 then

				org.owner:Notify("DROP THE FUCKING MASK", 25, "take_gasmask2", 0, nil, color_red2)

			else

				org.owner:Notify(drop_mask[math.random(#drop_mask)], 15, "take_gasmask", 0)

			end

		else

			if o2[1] < 25 and o2[1] > 12 then

				org.owner:Notify(not_enough_intake[math.random(#not_enough_intake)], 61, "oxygen_lowintake", 3, oxygenIntakeThoughtExpired)

			end

		end



	end

	if org.isPly and not org.otrub and not org.heartstop and o2[1] <= 15 then
		notifyCriticalHypoxia(org)
	end



	-- Barely breathing (low curregen but just enough) - 2nd priority, bypassed if choking

	if org.isPly and not org.otrub and not org.holdingbreath and not org.choking and o2.curregen >= losing_oxy and o2.curregen < losing_oxy * 1.3 and org.analgesia <= 1.5 and !org.heartstop then

		org.owner:Notify(barely_breathing[math.random(#barely_breathing)], 45, "barely_breathing", 2, barelyBreathingThoughtExpired)

	end



	-- Low stamina - 3rd priority, bypassed if choking

	local exertionLoad = org.exertionLoad or 0
	if org.isPly and not org.otrub and not org.choking and (exertionLoad > 0.45 or staminaValue < 30 and exertionLoad > 0.2) and org.analgesia <= 1.5 and !org.heartstop then

		org.owner:Notify(low_stamina[math.random(#low_stamina)], 50, "low_stamina", 3)

	end



	local analgesia = tonumber(org.analgesia) or 0
	local painkiller = tonumber(org.painkiller) or 0
	if analgesia > 1.5 or painkiller > 2.4 then

		org.owner:Notify(drugged[math.random(#drugged)], 30, "drugged", 0, nil, color_white)

	end

	-- Complete Judge's latest overdose path using this repository's existing
	-- respiration and blood-module owners. Accumulators make the effects scale
	-- with sustained dose without relying on tick-rate-dependent random rolls.
	if analgesia > 1.5 or painkiller > 2.4 then
		if org.isPly and org.alive then
			local overdose = analgesia + painkiller
			org.overdoseNausea = (org.overdoseNausea or 0) + timeValue * overdose * 0.08
			org.overdoseShit = (org.overdoseShit or 0) + timeValue * overdose * 0.05

			if org.overdoseNausea > 1.1 then
				org.overdoseNausea = 0
				hg.organism.Vomit(owner)
			end
			if org.overdoseShit > 2 then
				org.overdoseShit = 0
				hg.organism.Defecate(owner)
			end
		end
	else
		org.overdoseNausea = nil
		org.overdoseShit = nil
	end



	if o2[1] == 0 then
		if math.random(50) == 1 then
			org.lungsfunction = false
		end
	else
		local lungsLost = (org.lungsL[1] or 0) >= 1 and (org.lungsR[1] or 0) >= 1
		local tracheaLost = (org.trachea or 0) >= 1 and not needleActive
		if not (lungsLost or tracheaLost or org.heartstop or org.respiratoryArrest) then
			org.lungsfunction = true
		end
	end



	if (org.lungsL[1] == 1 and org.lungsR[1] == 1) or org.heartstop or org.respiratoryArrest or (org.hemothorax or 0) >= 0.9 or (tonumber(org.lungWater) or 0) >= 0.9 then

		org.lungsfunction = false

	end



	if org.trachea >= 1.0 and not needleActive then

		org.lungsfunction = false

	end



	--[[if (pneumothorax or org.trachea >= 0.6 or org.lungsR[1] >= 0.6 or org.lungsL[1] >= 0.6) and org.alive and o2[1] > 0 then

		local timeSub = org.pneumothorax + org.trachea + org.lungsR[1] + org.lungsL[1]

		org.nextCough = org.nextCough and org.nextCough or (CurTime() + 5)

		

		if org.nextCough < CurTime() then

			org.nextCough = CurTime() + math.random(15,30 - timeSub + math.max(10 - o2[1],0))

			owner:EmitSound("homigrad/player/male/male_cough"..math.random(5)..".ogg",50 + Round(timeSub * 2.5))
kaz
		end

	end--]]



	if org.isPly then

		if org.pneumothorax > 0 then
			org.owner:Notify("I can feel something filling my lungs.", true, "pneumothorax1",10) // delay of 10 seconds before typing that
		else
			org.owner:ResetNotification("pneumothorax1")

			org.nextPneumothoraxNotify1 = nil

		end



		if org.pneumothorax > 0.3 then
			org.owner:Notify("It's getting harder to breathe.", true, "pneumothorax2", 5)
		else

			org.owner:ResetNotification("pneumothorax2")

			org.nextPneumothoraxNotify2 = nil

		end



		if org.pneumothorax > 0.5 then
			org.owner:Notify("I'm really struggling to breathe.", true, "pneumothorax3", 5)
		else

			org.owner:ResetNotification("pneumothorax3")

			org.nextPneumothoraxNotify3 = nil

		end



		-- Trachea damage notifications

		if org.trachea > 0.3 and org.trachea <= 0.6 then

			org.owner:Notify("My throat feels like it has a hole in it.", true, "trachea1", 15)

		else

			org.owner:ResetNotification("trachea1")

		end



		if org.trachea > 0.6 and org.trachea < 1.0 then

			org.owner:Notify("I can't get any air through my trachea...", true, "trachea2", 5)

		else

			org.owner:ResetNotification("trachea2")

		end



		if org.trachea >= 1.0 then

			org.owner:Notify("MY TRACHEA IS COMPLETELY DESTROYED!", true, "trachea_critical", 0, nil, color_red)

		else

			org.owner:ResetNotification("trachea_critical")

		end

	end



	local tissueO2 = math.Clamp(o2[1], 0, o2.range)
	local resilience = hg.organism.GetResilience and hg.organism.GetResilience(org) or 0
	local staminaMax = org.stamina and math.max(org.stamina.max or 180, 1) or 180
	local tissueFraction = tissueO2 / math.max(o2.range, 1)
	local tissueHypoxia = math.Clamp((0.84 - tissueFraction) / 0.84, 0, 1)
	local healthFraction = not org.simpleMode and IsValid(owner) and math.Clamp(owner:Health() / math.max(owner:GetMaxHealth(), 1), 0, 1) or 1
	local lowHealthHypoxia = math.Clamp((0.55 - healthFraction) / 0.55, 0, 1)
	local functionalLoss = math.max(tissueHypoxia, lowHealthHypoxia) ^ (1.45 + resilience * 0.35)
	if functionalLoss > 0 then
		org.disorientation = math.max(org.disorientation or 0, functionalLoss * 1.4)
		org.immobilization = math.max(org.immobilization or 0, functionalLoss ^ 1.35 * 6)
		if org.stamina and org.stamina[1] then
			org.stamina[1] = math.max(org.stamina[1] - timeValue * functionalLoss ^ 1.2 * staminaMax / 55, 0)
		end
		-- Tissue hypoxia disables posture and movement. It never requests OTRUB;
		-- that decision is made from brainoxygen in UpdatePerfusion.
		if functionalLoss > 0.62 then org.needfake = true end
		if org.isPly and functionalLoss > 0.72 then hg.LightStunPlayer(owner, 3) end
	end



	if org.lungsR[1] < 0.5 then

		//org.lungsR[1] = max(org.lungsR[1] - timeValue / 240, 0)

	end



	if org.lungsL[1] < 0.5 then

		//org.lungsL[1] = max(org.lungsL[1] - timeValue / 240, 0)

	end



	if owner:IsBerserk() then

		org.brain = math.min(0.5, org.brain)

	end



	local frontal = org.brainFrontal or 0
	local parietal = org.brainParietal or 0
	local temporal = org.brainTemporal or 0
	local occipital = org.brainOccipital or 0
	local hemorrhage = org.brainHemorrhage or 0
	local bleedRate = org.brainBleedRate or 0
	local zerlkersResistance = hg.organism.GetZerlkersResistance and hg.organism.GetZerlkersResistance(org) or 0

	-- Mannitol is the main emergency treatment here: it rapidly lowers edema
	-- and bleeding pressure so recoverable brain trauma can stabilize before it
	-- reaches the fatal damage path. Tranexamic acid remains useful as a slower
	-- direct bleed stabilizer.
	local mannitolK = math.Clamp((org.mannitol or 0) / 4, 0, 1)
	if (org.tranexamic_acid or 0) > 0 then
		bleedRate = max(bleedRate - timeValue / 60000, 0)
		org.brainBleedRate = bleedRate
	end
	if mannitolK > 0 then
		bleedRate = max(bleedRate - timeValue * (1 / 180) * mannitolK, 0)
		org.brainBleedRate = bleedRate
	end

	local hemorrhageReliefRate = 0
	if mannitolK > 0 then hemorrhageReliefRate = hemorrhageReliefRate + (1 / 60) * mannitolK end
	if (org.tranexamic_acid or 0) > 0 then hemorrhageReliefRate = hemorrhageReliefRate + 1 / 1200 end

	local skullDamage = math.Clamp(tonumber(org.skull) or 0, 0, 1)
	local activeConcussion = math.max(tonumber(org.concussion) or 0, tonumber(org.concussion_onset) or 0)
	local lobeDamage = math.max(frontal, parietal, temporal, occipital)
	local skullBroken = skullDamage >= 1
	local skullCrisis = skullBroken and 1 or 0
	local concussionCrisis = math.Clamp((activeConcussion - 3.0) / 3.0, 0, 1)
	local brainCrisis = math.Clamp((lobeDamage - 0.35) / 0.65, 0, 1)
	local cranialCrisis = math.max(skullCrisis, concussionCrisis, brainCrisis)
	local skullProtection = org.bandagedskull and 0.22 or 1
	local medicationMul = (1 - mannitolK * 0.8) * ((org.tranexamic_acid or 0) > 0 and 0.65 or 1)
	local resistanceMul = 1 - zerlkersResistance * 0.75
	local crisisBleedRate = skullCrisis * (0.00004 + skullCrisis * 0.0005) * skullProtection
		+ concussionCrisis * 0.00004
		+ brainCrisis * 0.00008
	crisisBleedRate = crisisBleedRate * medicationMul * resistanceMul

	if crisisBleedRate > 0 then
		hemorrhage = min(hemorrhage + timeValue * crisisBleedRate, 1)
		bleedRate = mannitolK > 0 and math.min(bleedRate, crisisBleedRate) or math.max(bleedRate, crisisBleedRate)
	else
		bleedRate = 0
	end
	org.brainHemorrhage = hemorrhage
	org.brainBleedRate = bleedRate

	org.immobilization = math.max(org.immobilization, parietal * 8)
	local severeLobe = math.Clamp((lobeDamage - 0.6) / 0.4, 0, 1)
	if severeLobe > 0 then
		org.consciousness = math.min(org.consciousness, 1 - severeLobe * 0.75)
	end
	local skullDebuffMul = org.bandagedskull and 0.5 or 1
	if skullBroken then
		org.immobilization = math.max(org.immobilization, 5 * skullDebuffMul)
		org.consciousness = math.min(org.consciousness, 1 - 0.4 * skullDebuffMul)
	end
	if hemorrhage > 0 then
		org.brain = min(org.brain + timeValue * hemorrhage / (hemorrhage < 0.3 and 900 or 300), 1)
	end

	if hg.organism.AddSeizure and temporal > 0.2 then
		hg.organism.AddSeizure(org, timeValue * temporal / 1200)
	end

	if bleedRate > 0 then
		local traumaProgression = 1 - zerlkersResistance * 0.55
		local cranialDamage = math.Clamp(math.max(org.brain or 0, org.skull or 0, hemorrhage), 0, 1)
		-- The source accumulates gradually.  Its danger ramps with existing cranial
		-- damage and trapped blood, rather than making a small fresh bleed fatal in
		-- seconds.  Severe/open-skull trauma still escalates rapidly if untreated.
		local hemorrhageRate = 0.25 + cranialDamage * 0.65
		local brainDamageRate = 0.35 + cranialDamage * 1.65
		org.brainHemorrhage = min(hemorrhage + timeValue * bleedRate * hemorrhageRate * traumaProgression, 1)
		org.brain = min(org.brain + timeValue * bleedRate * brainDamageRate * traumaProgression, 1)
		org.brainBleedRate = max(bleedRate - timeValue / (cranialCrisis > 0 and 600000 or 1200), 0)
	end

	if cranialCrisis <= 0 then hemorrhageReliefRate = hemorrhageReliefRate + 1 / 360 end
	if hemorrhageReliefRate > 0 and (org.brainHemorrhage or 0) > 0 then
		org.brainHemorrhage = max(org.brainHemorrhage - timeValue * hemorrhageReliefRate, 0)
	end
	local swellingTarget = math.Clamp((org.brainHemorrhage or 0) * 0.55 + cranialCrisis * 0.3, 0, 1)
	if mannitolK > 0 then swellingTarget = swellingTarget * (1 - mannitolK * 0.8) end
	local swelling = math.Clamp(tonumber(org.brainSwelling) or 0, 0, 1)
	local swellingRate = mannitolK > 0 and 1 / 35 or (swellingTarget > swelling and 1 / 90 or 1 / 260)
	org.brainSwelling = math.Approach(swelling, swellingTarget, timeValue * swellingRate)

	local pressureTarget = math.Clamp((org.brainHemorrhage or 0) * 0.75 + org.brainSwelling * 0.65 + cranialCrisis * 0.1, 0, 1)
	if mannitolK > 0 then pressureTarget = pressureTarget * (1 - mannitolK * 0.85) end
	local pressure = math.Clamp(tonumber(org.intracranialPressure) or 0, 0, 1)
	local pressureRate = mannitolK > 0 and 1 / 30 or (pressureTarget > pressure and 1 / 75 or 1 / 220)
	org.intracranialPressure = math.Approach(pressure, pressureTarget, timeValue * pressureRate)
	if mannitolK > 0 then
		local mannitolBrainRecovery = timeValue * (1 / 170) * mannitolK
		org.brain = max(org.brain - mannitolBrainRecovery, 0)
		org.brainFrontal = max(frontal - mannitolBrainRecovery, 0)
		org.brainParietal = max(parietal - mannitolBrainRecovery, 0)
		org.brainTemporal = max(temporal - mannitolBrainRecovery, 0)
		org.brainOccipital = max(occipital - mannitolBrainRecovery, 0)
	end

	if org.skull < 1 and org.skull > 0 and org.bandagedskull then

		org.skull = math.Approach(org.skull, 0, timeValue / 600)

	end



	if org.brain >= 0.7 and not (hg.organism.IsBrainDamageIgnored and hg.organism.IsBrainDamageIgnored(org)) then
		local brainCap = hg.organism.BRAIN_COMA
		local brainSeverity = math.Clamp((org.brain - brainCap) / (1 - brainCap), 0.1, 1)
		org.consciousness = math.max((org.consciousness or 1) - timeValue * brainSeverity * 0.6, 0)
	end

	local death_from_braindamage = false

	if org.brain >= hg.organism.BRAIN_DEATH and org.alive then

		death_from_braindamage = true
		if hg.organism.KillFatalBrainDamage then
			hg.organism.KillFatalBrainDamage(org)
			return
		end
		org.alive = false
	end

	if org.isPly then

		if org.brain > 0.1 and org.brain < hg.organism.BRAIN_COMA then
			org.owner:Notify(math.random(2) == 1 and "My head hurts..." or "Where am I?", true, "brain", 5)
		else

			org.owner:ResetNotification("brain")

		end

		if org.brainHemorrhage > 0.08 then
			org.owner:Notify(intracranial_bleed_phrases[math.random(#intracranial_bleed_phrases)], true, "intracranial_bleed", 8)
		else

			org.owner:ResetNotification("intracranial_bleed")

		end

	end



	local brainRecovery = timeValue / 400 * ((mannitolK > 0 and org.brain < 0.85) and 1 or (org.brain > 0.1 and 0.1 or 0))
	org.brain = max(org.brain - brainRecovery, 0)
	if mannitolK > 0 then
		org.brainFrontal = max(org.brainFrontal - brainRecovery, 0)
		org.brainParietal = max(org.brainParietal - brainRecovery, 0)
		org.brainTemporal = max(org.brainTemporal - brainRecovery, 0)
		org.brainOccipital = max(org.brainOccipital - brainRecovery, 0)
	end

	org.mannitol = math.Approach(org.mannitol, 0, timeValue / 600)
	
	local hemorrhageInjury = math.Clamp(org.brainHemorrhage or 0, 0, 1)
	if hemorrhageInjury > 0 then
		local injuryTime = org.brain < hg.organism.BRAIN_COMA and 300 or 120
		org.brain = min(org.brain + timeValue / injuryTime * hemorrhageInjury, 1)
	end

end
