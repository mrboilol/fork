local min, max, halfValue2 = math.min, math.max, util.halfValue2
local Clamp, Approach, Remap = math.Clamp, math.Approach, math.Remap
--local Organism = hg.organism
hg.organism.module.pulse = {}
local module = hg.organism.module.pulse

hg.organism.AdrenalineRhythm = {
	fibrillationRiskCut = 0.6,
	arrestDelay = 20,
	minArrestDelay = 10,
}

hg.organism.AdrenalineHypoxia = {
	start = 0.3,
	full = 2.5,
	oxygenUseCut = 0.2,
	oxygenDebtCut = 0.35,
	brainOxygenBoost = 0.2,
	brainDamageCut = 0.45,
	myocardialBoost = 0.3,
}

function hg.organism.GetAdrenalineHypoxiaMul(org, key)
	local config = hg.organism.AdrenalineHypoxia
	local guard = math.Clamp(((tonumber(org.adrenaline) or 0) - config.start) / (config.full - config.start), 0, 1)
	return 1 - guard * config[key]
end

local terminalHeartRate = 320
local peaDuration = 6
hg.organism.TERMINAL_HEART_RATE = terminalHeartRate
hg.organism.PEA_DURATION = peaDuration
local rhythmState = {}
local cardiacArrestMechanicalDecayTime = 14
local hypotensionExposureTime = 90
local arrhythmiaComplicationTime = 75

function hg.organism.BeginCardiacArrestMechanicalDecay(org)
	if not org or org.cardiacArrestMechanicalInitial then return end

	org.cardiacArrestMechanicalStart = CurTime()
	org.cardiacArrestMechanicalInitial = {
		pulse = math.max(tonumber(org.pulse) or 0, 0),
		bloodPressure = math.max(tonumber(org.bloodPressure) or 0, 0),
		cardiacOutput = math.max(tonumber(org.cardiacOutput) or 0, 0)
	}
end

function hg.organism.ClearCardiacArrestMechanicalDecay(org)
	if not org then return end
	org.cardiacArrestMechanicalStart = nil
	org.cardiacArrestMechanicalInitial = nil
end

function hg.organism.GetCardiacArrestMechanicalFactor(org)
	if not org then return 0, nil end
	if not org.cardiacArrestMechanicalInitial then
		hg.organism.BeginCardiacArrestMechanicalDecay(org)
	end

	local initial = org.cardiacArrestMechanicalInitial
	if not initial then return 0, nil end
	local elapsed = math.max(CurTime() - (org.cardiacArrestMechanicalStart or CurTime()), 0)
	return math.Clamp(1 - elapsed / cardiacArrestMechanicalDecayTime, 0, 1), initial
end

local function getNormalBloodVolume()
	return math.max(tonumber((hg.organism.config or {}).NORMAL_BLOOD_VOLUME_ML) or hg.organism.normalBloodVolume or 5000, 1)
end

local function getHemorrhageDelivery(blood)
	local normal = getNormalBloodVolume()
	local pulseless = Clamp(tonumber(hg.organism.PULSELESS_BLOOD_VOLUME) or 2000, 0, normal - 1)
	local volume = tonumber(blood) or normal
	return Clamp((volume - pulseless) / (normal - pulseless), 0, 1) ^ 0.65
end

function hg.organism.GetHemorrhageRateDrive(blood)
	local normal = getNormalBloodVolume()
	local death = Clamp(tonumber(hg.organism.BLEEDOUT_DEATH_BLOOD) or normal * 0.4, 0, normal - 1)
	return Clamp((normal - (tonumber(blood) or normal)) / (normal - death), 0, 1) ^ 1.35
end

function hg.organism.GetBloodDeliveryFraction(blood, scale)
	return math.Clamp(getHemorrhageDelivery(blood) * (tonumber(scale) or 1), 0, 1)
end

local function getCPRBloodReserve(blood)
	local normal = getNormalBloodVolume()
	local cprMin = Clamp(tonumber(hg.organism.CPR_MIN_BLOOD) or 1750, 0, normal - 1)
	return Clamp(((tonumber(blood) or normal) - cprMin) / (normal - cprMin), 0, 1) ^ 0.65
end

function hg.organism.GetSupportedCirculationFloor(org)
	if not org or not org.alive then return 0 end
	local blood = tonumber(org.blood) or getNormalBloodVolume()
	local floor = 0
	local cprMin = tonumber(hg.organism.CPR_MIN_BLOOD) or 1750
	if (org.cprSupportUntil or 0) > CurTime() and blood > cprMin then
		floor = Lerp(Clamp((blood - cprMin) / 1250, 0, 1), 0.2, 0.55)
	end
	local pulseless = tonumber(hg.organism.PULSELESS_BLOOD_VOLUME) or 2000
	if not org.heartstop and (tonumber(org.heartbeat) or 0) > 0 and blood > pulseless then
		floor = max(floor, Lerp(Clamp((blood - pulseless) / 1000, 0, 1), 0.1, 0.3))
	end
	return floor
end

function hg.organism.EnforceBloodCirculationLimit(org)
	if not org or org.alive == false then return false end
	local cutoff = hg.organism.PULSELESS_BLOOD_VOLUME or 2000
	if (tonumber(org.blood) or getNormalBloodVolume()) > cutoff then
		org.circulationLimitTime = nil
		return false
	end

	local now = CurTime()
	local fade = math.max(now - (org.circulationLimitTime or now), 0)
	org.circulationLimitTime = now

	org.pulse = math.Approach(tonumber(org.pulse) or 0, 0, fade * 9)
	org.bloodPressure = math.Approach(tonumber(org.bloodPressure) or 0, 0, fade * 8)
	org.systolic = math.Approach(tonumber(org.systolic) or 0, 0, fade * 11)
	org.diastolic = math.Approach(tonumber(org.diastolic) or 0, 0, fade * 7)
	org.cardiacOutput = math.Approach(tonumber(org.cardiacOutput) or 0, 0, fade * 0.125)
	org.strokeVolume = math.Approach(tonumber(org.strokeVolume) or 0, 0, fade * 9)
	org.mechanicalPulseCapture = 0
	org.pulseDeficit = math.max(org.heartbeat or 0, 0)
	org.circulatoryO2Reserve = 0
	org.perfusionO2Cap = 0

	return true
end

function hg.organism.GetHemorrhageCompensationDrive(blood)
	local reserve = hg.organism.GetBloodDeliveryFraction(blood, 1)
	local cfg = hg.organism.config or {}
	local bradyReserve = math.Clamp(tonumber(cfg.HEMORRHAGE_BRADYCARDIA_RESERVE) or 0.14, 0.05, 0.9)
	return math.Clamp((1 - reserve) / math.max(1 - bradyReserve, 0.05), 0, 1)
end

local function getHemorrhageDanger(blood)
	local normalBlood = math.max(tonumber((hg.organism.config or {}).NORMAL_BLOOD_VOLUME_ML) or hg.organism.normalBloodVolume or 5000, 1)
	local volumeFraction = math.Clamp((tonumber(blood) or normalBlood) / normalBlood, 0, 1)
	local startFraction = math.Clamp((hg.organism.BLEEDOUT_START_BLOOD or 2500) / normalBlood, 0, 1)
	local deathFraction = math.min((hg.organism.BLEEDOUT_DEATH_BLOOD or 2000) / normalBlood, math.max(startFraction - 0.01, 0))
	return math.Clamp((startFraction - volumeFraction) / math.max(startFraction - deathFraction, 0.01), 0, 1) ^ 1.2
end

local function updateStrokeRisk(org, timeValue)
	local bloodPressureRisk = math.max(
		Remap(tonumber(org.bloodPressure) or 90, 110, 155, 0, 1),
		Remap(tonumber(org.systolic) or 120, 160, 220, 0, 1),
		math.Clamp(tonumber(org.hypertension) or 0, 0, 1)
	)
	if not org.otrub then bloodPressureRisk = bloodPressureRisk * 0.8 end
	local brainDamage = math.Clamp(math.max(
		tonumber(org.brain) or 0,
		tonumber(org.brainFrontal) or 0,
		tonumber(org.brainParietal) or 0,
		tonumber(org.brainTemporal) or 0,
		tonumber(org.brainOccipital) or 0
	), 0, 1)
	local brainDamageRisk = Remap(brainDamage, 0.18, 0.65, 0, 1)
	local cranialPressureRisk = math.max(
		Remap(tonumber(org.intracranialPressure) or 0, 0.2, 0.75, 0, 1),
		Remap(tonumber(org.brainSwelling) or 0, 0.35, 0.85, 0, 1)
	)
	local internalBleed = math.max(tonumber(org.internalBleedPeak) or 0, tonumber(org.internalBleed) or 0, 0)
	local internalBleedRisk = Remap(internalBleed, 4, 12, 0, 1)
	local internalBleedComplication = math.Clamp(tonumber(org.internalBleedComplication) or 0, 0, 1)
	local cerebralPerfusionRisk = math.max(
		Remap(1 - math.Clamp(tonumber(org.cerebralPerfusion) or 1, 0, 1), 0.35, 0.8, 0, 1),
		Remap(1 - math.Clamp(tonumber(org.brainoxygen) or 1, 0, 1), 0.4, 0.85, 0, 1)
	)
	local internalStrokeRisk = math.Clamp(internalBleedRisk * 0.75 + internalBleedComplication * 0.25 + cerebralPerfusionRisk * 0.25, 0, 1)
	local adrenalineStrokeRisk = (tonumber(org.adrenaline) or 0) >= 4 and 0.5 + math.Clamp((org.adrenaline or 0) - 4, 0, 1) * 0.5 or 0
	local nonPressureStrokeRisk = math.max(
		brainDamageRisk * 0.85,
		cranialPressureRisk * 0.9,
		internalStrokeRisk,
		adrenalineStrokeRisk
	)
	local strokeRisk = math.Clamp(math.max(
		bloodPressureRisk,
		nonPressureStrokeRisk
	), 0, 1)

	org.strokeRisk = strokeRisk
	local exposure = tonumber(org.strokeExposure) or 0
	if strokeRisk > 0.35 then
		local pressureDominance = math.Clamp((bloodPressureRisk - nonPressureStrokeRisk) / 0.65, 0, 1)
		local exposureTime = 18 + 72 * pressureDominance
		local hypertensiveEmergency = math.Clamp(tonumber(org.hypertensiveEmergency) or 0, 0, 1)
		if hypertensiveEmergency > 0 and org.otrub then
			exposureTime = math.min(exposureTime, Lerp(hypertensiveEmergency, 60, 12))
		end
		local lysisMul = 1 - Clamp(tonumber(org.streptokinase) or 0, 0, 1) * 0.6
		exposure = math.min(exposure + timeValue * (strokeRisk - 0.35) / exposureTime * lysisMul, 1)
		org.strokeBadTime = (tonumber(org.strokeBadTime) or 0) + timeValue * (0.5 + (strokeRisk - 0.35) / 0.65)
	else
		exposure = math.max(exposure - timeValue / 45, 0)
		org.strokeBadTime = math.max((tonumber(org.strokeBadTime) or 0) - timeValue / 2, 0)
	end
	org.strokeExposure = exposure
	if exposure < 1 or (org.nextStrokeTime or 0) > CurTime() then return end

	local severity = math.Clamp((strokeRisk - 0.35) / 0.65, 0, 1)
	local sustained = math.Clamp((tonumber(org.strokeBadTime) or 0) / 120, 0, 1)
	local harm = math.Clamp(severity * 0.6 + sustained * 0.5, 0, 1)
	if hg.organism.AddBrainHemorrhage then
		hg.organism.AddBrainHemorrhage(org, 0.025 + harm * 0.095, 0.00035 + harm * 0.00165)
	else
		org.brainHemorrhage = math.min((org.brainHemorrhage or 0) + 0.025 + harm * 0.095, 1)
		org.brainBleedRate = math.min((org.brainBleedRate or 0) + 0.00035 + harm * 0.00165, 0.008)
	end
	org.brain = math.min((org.brain or 0) + 0.03 + harm * 0.3, 1)
	if math.Rand(0, 1) < 0.5 + harm * 0.5 then hg.organism.AddSeizure(org, 1) end
	org.strokeBadTime = 0
	org.strokeExposure = 0
	org.nextStrokeTime = CurTime() + 8 + (1 - severity) * 16
end

function hg.organism.UpdateVitalHealthToll(owner, org, timeValue)
	if not IsValid(owner) or not owner:IsPlayer() or not owner:Alive() then return end
	if not hg.organism.OrganSystemsEnabled() or not hg.organism.CanTouchHealth or not hg.organism.CanTouchHealth(org) then
		org.vitalHealthStress = 0
		org.vitalHealthCeiling = nil
		org.vitalHealthDamageCarry = 0
		return
	end

	local normalBlood = math.max(tonumber((hg.organism.config or {}).NORMAL_BLOOD_VOLUME_ML) or hg.organism.normalBloodVolume or 5000, 1)
	local bloodLoss = math.Clamp(1 - (tonumber(org.blood) or normalBlood) / normalBlood, 0, 1)
	local bloodLossK = hg.organism.GetSmoothSeverity(bloodLoss, 0.12, 0.72, 1.35)
	local hypotensionK = hg.organism.GetSmoothSeverity(org.hypotension or 0, 0.18, 0.80, 1.20)
	local arrhythmiaK = math.Clamp(tonumber(org.arrhythmia) or 0, 0, 1)
	if org.unstableRhythm then arrhythmiaK = math.max(arrhythmiaK, 0.35) end
	if org.fibrillation then arrhythmiaK = 1 end
	local pulse = math.max(tonumber(org.pulse) or 0, 0)
	local bradycardiaK = hg.organism.GetSmoothSeverity(70 - pulse, 0, 45, 1.10)
	local tachycardiaK = hg.organism.GetSmoothSeverity(pulse, 130, 220, 1.20)
	local activeBleedK = hg.organism.GetSmoothSeverity(org.bleed or 0, 0.15, 4, 1.10)

	local circulationK = math.max(bloodLossK, hypotensionK, bradycardiaK, arrhythmiaK * 0.8)
	local tachycardiaStress = tachycardiaK * math.max(bloodLossK, hypotensionK, arrhythmiaK * 0.65)
	local vitalStress = math.Clamp(math.max(circulationK, tachycardiaStress) + activeBleedK * circulationK * 0.25, 0, 1)
	org.vitalHealthStress = vitalStress

	local maxHealth = math.max(owner:GetMaxHealth(), 1)
	org.vitalHealthCeiling = math.max(maxHealth * (1 - vitalStress * 0.8), maxHealth * 0.2)
	if vitalStress <= 0 then return end

	org.vitalHealthDamageCarry = (org.vitalHealthDamageCarry or 0) + (0.12 + vitalStress ^ 1.55 * 3.9) * timeValue
	local healthLoss = math.floor(org.vitalHealthDamageCarry)
	if healthLoss > 0 then
		org.vitalHealthDamageCarry = org.vitalHealthDamageCarry - healthLoss
		owner:SetHealth(math.max(owner:Health() - healthLoss, 1))
	end
end

local function canReceiveResuscitationBreathing(org)
	if not org or not org.alive or org.deathStateKilled or not org.o2 then return false end
	local owner = org.owner
	if IsValid(owner) and owner.noHead then return false end
	local leftLung = istable(org.lungsL) and (tonumber(org.lungsL[1]) or 0) or 0
	local rightLung = istable(org.lungsR) and (tonumber(org.lungsR[1]) or 0) or 0
	if leftLung >= 1 and rightLung >= 1 then return false end
	if (tonumber(org.trachea) or 0) >= 1 and (tonumber(org.needle) or 0) <= 0 then return false end
	if (tonumber(org.hemothorax) or 0) >= 0.9 then return false end
	if (tonumber(org.brain) or 0) >= 0.85 then return false end
	if (tonumber(org.spine3) or 0) >= 1 then return false end
	if IsValid(owner) and owner:WaterLevel() >= 3
		and not (hg.organism.HasUnderwaterOxygen and hg.organism.HasUnderwaterOxygen(org)) then return false end
	return true
end

function hg.organism.RestoreSupportedOxygen(org, amount, targets)
	if not org or not org.o2 then return false end

	amount = math.Clamp(tonumber(amount) or 0, 0, 1)
	if amount <= 0 then return false end
	targets = targets or {}
	if org.oxygenIntakeAvailable == false
		and not (targets.artificialSupport == true and canReceiveResuscitationBreathing(org)) then return false end
	local bloodReserve = targets.cpr == true and getCPRBloodReserve(org.blood) or hg.organism.GetBloodDeliveryFraction(org.blood, 1)
	local support = amount * bloodReserve
	if support <= 0 then return false end

	local oxygenCap = hg.organism.GetAirwayOxygenCap and hg.organism.GetAirwayOxygenCap(org) or org.o2.range or 30
	local oxygenTarget = math.Clamp(tonumber(targets.oxygenTarget) or targets.oxygen or org.o2[1], 0, oxygenCap)
	if targets.oxygen then
		org.o2[1] = math.min(oxygenTarget, math.max(org.o2[1] or 0, tonumber(targets.oxygen) or 0))
	end

	for _, key in ipairs({"bodyoxygen", "brainoxygen", "perfusion", "peripheralperfusion", "cerebralPerfusion", "myocardialOxygen"}) do
		local target = tonumber(targets[key .. "Target"]) or tonumber(targets[key])
		if target then
			org[key] = math.Approach(tonumber(org[key]) or 0, math.Clamp(target, 0, 1), support)
		end
	end

	for _, key in ipairs({"hypoxiaTime", "severeHypoxiaTime", "systemicIschemiaTime"}) do
		local reduction = tonumber(targets[key])
		if reduction then
			org[key] = math.max((tonumber(org[key]) or 0) - reduction * support, 0)
		end
	end

	return true
end

function hg.organism.TryRestoreBreathingWithResuscitation(org, strength)
	if not canReceiveResuscitationBreathing(org) or org.heartstop or org.respiratoryArrest then return false end
	strength = math.Clamp(tonumber(strength) or 0.5, 0.1, 1)
	org.lungsfunction = true
	org.oxygenIntakeAvailable = true
	org.bradyapnea = math.Approach(tonumber(org.bradyapnea) or 0, 0, 0.35 * strength)
	org.respiratoryRate = math.max(tonumber(org.respiratoryRate) or 0, math.Round(8 + 6 * strength))
	if hg.organism.OxygenateBlood then
		org.o2.curregen = math.max(tonumber(org.o2.curregen) or 0, hg.organism.OxygenateBlood(org))
	end
	local oxygenFloor = math.min(tonumber(org.o2.range) or 30, 4 + 6 * strength)
	org.o2[1] = math.max(tonumber(org.o2[1]) or 0, oxygenFloor)
	return true
end

local function getBloodPerfusion(blood)
	-- Preserve enough central circulation at moderate loss while allowing an
	-- almost empty circulation to become correspondingly ineffective.
	return hg.organism.GetBloodDeliveryFraction(blood, 1)
end

local function getRateOutput(heartbeat, bloodReserve)
	local rate = math.Clamp(tonumber(heartbeat) or 0, 0, terminalHeartRate)
	-- Cardiac output is fundamentally rate x stroke volume. Bradycardia can gain
	-- some stroke volume from extra filling time, but that compensation is capped;
	-- a 20-30 BPM escape rhythm cannot provide normal minute output merely because
	-- circulating volume is still adequate.
	local normalizedRate = rate / 70
	local slowRateDepth = math.Clamp((70 - rate) / 55, 0, 1)
	local fillingCompensation = Lerp(slowRateDepth, 1, 1.25)
	local fastFillingLoss = 1 - math.Clamp((rate - 150) / 150, 0, 0.82) * (1 - Clamp(tonumber(bloodReserve) or 1, 0, 1))
	return math.Clamp(normalizedRate * fillingCompensation * fastFillingLoss, 0, 1.35)
end

function hg.organism.GetPulseOxygenPerfusion(pulse)
	return Clamp((tonumber(pulse) or 0) / 45, 0, 1)
end

function hg.organism.GetCirculatoryOxygenReserve(pulse, pressure, blood)
	local normalBlood = getNormalBloodVolume()
	local bleedoutStart = tonumber(hg.organism.BLEEDOUT_START_BLOOD) or normalBlood * 0.5
	local bloodLoss = Clamp((normalBlood - (tonumber(blood) or normalBlood)) / math.max(normalBlood - bleedoutStart, 1), 0, 1)
	local peripheralReserve = math.max(getHemorrhageDelivery(blood), 0.01)
	local oxygenReserve = 1 - bloodLoss ^ 0.65 * 0.5
	return math.min(
		hg.organism.GetPulseOxygenPerfusion((tonumber(pulse) or 0) * peripheralReserve),
		Clamp((tonumber(pressure) or 0) * peripheralReserve / 45, 0, 1),
		oxygenReserve
	)
end

function hg.organism.GetHypertensionPerfusionFloor(org)
	if not org or org.heartstop or org.fibrillation then return 0 end
	local hypertension = Clamp(tonumber(org.hypertension) or 0, 0, 1)
	if hypertension <= 0 then return 0 end
	local pressureK = Clamp(((tonumber(org.bloodPressure) or 0) - 80) / 15, 0, 1)
	return Clamp(hypertension * 4, 0, 1) * pressureK * getHemorrhageDelivery(org.blood)
end

local function getHypovolemicFailureBlood()
	return tonumber(hg.organism.HYPOVOLEMIC_FAILURE_BLOOD) or 3000
end

local function getCompensatedLossTolerance(blood)
	local failure = getHypovolemicFailureBlood()
	local bleedout = tonumber(hg.organism.BLEEDOUT_START_BLOOD) or 2500
	return Clamp(((tonumber(blood) or 5000) - bleedout) / math.max(failure - bleedout, 1), 0, 1)
end

local function getHypovolemicFailureDrive(blood)
	local failure = getHypovolemicFailureBlood()
	return Clamp((failure + 250 - (tonumber(blood) or 5000)) / 500, 0, 1)
end

hg.organism.HemorrhageHeart = {
	onsetLoss = 200,
	compensationBlood = 3500,
	compensationRate = 200,
	deepBlood = 2500,
	deepRate = 235,
	unaidedRateLimit = 220,
	guaranteedStopRate = 315,
	riseRate = 6,
	adrenalineStart = 0.75,
	adrenalineSpan = 2.25,
	adrenalineMaxDrive = 1.4,
	adrenalinePush = 10,
	adrenalinePushDeep = 20,
	adrenalinePressure = 6,
	pressureCurve = {{5000, 92}, {3500, 63}, {3000, 52}, {2500, 40}, {2000, 25}},
	rateRiskStart = 195,
	rateRiskAdrenaline = 85,
	rateRiskBase = 0.003,
	rateRiskGain = 0.05,
	protectionFadeBlood = 3000,
	protectionFadeRange = 1000,
	protectionFade = 0.6,
	starvationBlood = 3000,
	starvationRange = 800,
	starvationRateStart = 180,
	starvationRateRange = 120,
	starvationOxygenCut = 0.65,
	starvationIschemia = 3.5,
	starvationIschemiaRate = 0.1,
}

function hg.organism.GetHemorrhageOwnership(blood)
	local normal = getNormalBloodVolume()
	return Clamp((normal - (tonumber(blood) or normal)) / hg.organism.HemorrhageHeart.onsetLoss, 0, 1)
end

local function getDeepHemorrhage(blood)
	local config = hg.organism.HemorrhageHeart
	return Clamp((config.compensationBlood - blood) / (config.compensationBlood - config.deepBlood), 0, 1)
end

function hg.organism.GetHemorrhageHeartRate(blood)
	local config = hg.organism.HemorrhageHeart
	local normal = getNormalBloodVolume()
	local volume = math.min(tonumber(blood) or normal, normal)

	if volume < config.compensationBlood then
		return Lerp(getDeepHemorrhage(volume), config.compensationRate, config.deepRate)
	end

	return Remap(volume, normal, config.compensationBlood, 70, config.compensationRate)
end

function hg.organism.GetAdrenalineDrive(adrenaline)
	local config = hg.organism.HemorrhageHeart
	return Clamp((adrenaline - config.adrenalineStart) / config.adrenalineSpan, 0, config.adrenalineMaxDrive)
end

function hg.organism.GetAdrenalineRatePush(blood, adrenaline)
	local config = hg.organism.HemorrhageHeart
	local push = config.adrenalinePush + config.adrenalinePushDeep * getDeepHemorrhage(blood)
	return hg.organism.GetAdrenalineDrive(adrenaline) * push
end

function hg.organism.GetHemorrhagePressure(blood)
	local curve = hg.organism.HemorrhageHeart.pressureCurve

	for i = 2, #curve do
		local high, low = curve[i - 1], curve[i]
		if blood >= low[1] then
			return Lerp(Clamp((blood - low[1]) / (high[1] - low[1]), 0, 1), low[2], high[2])
		end
	end

	return curve[#curve][2]
end

function hg.organism.GetAdrenalineProtection(blood, tolerance)
	local config = hg.organism.HemorrhageHeart
	local depth = Clamp((config.protectionFadeBlood - blood) / config.protectionFadeRange, 0, 1)
	return tolerance * (1 - depth * config.protectionFade)
end

function hg.organism.GetCoronaryStarvation(blood, adrenaline, heartbeat)
	local config = hg.organism.HemorrhageHeart
	local depth = Clamp((config.starvationBlood - blood) / config.starvationRange, 0, 1)
	local adrenalineLoad = math.min(hg.organism.GetAdrenalineDrive(adrenaline), 1)
	local rateLoad = Clamp((heartbeat - config.starvationRateStart) / config.starvationRateRange, 0, 1)
	return depth * Clamp(0.3 + adrenalineLoad * 0.4 + rateLoad * 0.5, 0, 1)
end

local function getPalpablePulseTarget(org, heartbeat, circulation, hemorrhageCompensation, effectivePalpitations)
	local cfg = hg.organism.config or {}
	local rate = math.Clamp(tonumber(heartbeat) or 0, 0, terminalHeartRate)
	if rate <= 0 or circulation <= 0 then return 0, 0 end

	-- Cardiac output above already contains blood volume, preload, temperature,
	-- contractility and the fast-rate filling penalty. Derive how much blood each
	-- electrical beat is effectively ejecting instead of multiplying those causes
	-- into the pulse a second time.
	local rateFactor = math.max(rate / 70, 0.1)
	local effectiveStrokeVolume = math.Clamp(circulation / math.min(rateFactor, 1.35), 0, 1)

	-- Arrhythmias/palpitations produce a pulse deficit: some electrical complexes
	-- do not create enough mechanical ejection to be palpable. This is specifically
	-- a beat-capture term, separate from their smaller central-output penalty.
	local arrhythmia = math.Clamp(tonumber(org.arrhythmia) or 0, 0, 1)
	local rhythmCapture = math.Clamp(1
		- arrhythmia * (tonumber(cfg.PALPABLE_ARRHYTHMIA_PENALTY) or 0.60)
		- math.Clamp(effectivePalpitations or 0, 0, 1) * (tonumber(cfg.PALPABLE_PALPITATION_PENALTY) or 0.50), 0.08, 1)
	if org.fibrillation then rhythmCapture = rhythmCapture * 0.08 end
	if rate <= 55 and arrhythmia < 0.15 and (effectivePalpitations or 0) < 0.15 and circulation >= 0.45 then
		return rate, 1
	end

	-- Sympathetic compensation centralizes blood through vasoconstriction. It may
	-- maintain central MAP while making a radial/peripheral pulse much weaker.
	local peripheralVasoconstriction = math.Clamp(1
		- math.Clamp(hemorrhageCompensation or 0, 0, 1) * (tonumber(cfg.PALPABLE_VASOCONSTRICTION_PENALTY) or 0.35), 0.5, 1)
	local peripheralFlow = math.Clamp(circulation / 0.9, 0, 1) ^ 0.35

	local capture = math.Clamp(effectiveStrokeVolume * rhythmCapture * peripheralVasoconstriction * peripheralFlow, 0, 1)
	return rate * capture, capture
end

local brainFogThoughts = {
	"I'm so sleepy... my head is all fuzzy.",
	"Everything feels slow and far away.",
	"I can't keep my eyes open...",
	"My head feels light, like I'm floating.",
}

function hg.organism.UpdatePerfusion(owner, org, timeValue)
	if not org or not org.o2 then return end
	hg.organism.EnforceBloodCirculationLimit(org)

	local o2Range = math.max(tonumber(org.o2.range) or 30, 1)
	local oxygenReserve = Clamp((tonumber(org.o2[1]) or 0) / o2Range, 0, 1)
	local effectiveCirculation = max(hg.organism.GetCirculatoryOxygenReserve(org.pulse, org.bloodPressure, org.blood), hg.organism.GetHypertensionPerfusionFloor(org))
	local surge = Clamp(tonumber(org.bleedVasoconstriction) or 0, 0, 1)
	local centralFlow = min(effectiveCirculation * (1 + surge * hg.organism.BleedSurge.cerebralBoost), max(effectiveCirculation, 1))
	local cerebralPerfusion = max(centralFlow * Clamp(tonumber(org.cerebralFlowMul) or 1, 0.4, 1.2), hg.organism.GetSupportedCirculationFloor(org))
	local peripheralPerfusion = effectiveCirculation * Clamp(1 - (org.sympatheticCompensation or 0) * 0.45, 0.55, 1)
		* (1 - surge * hg.organism.BleedSurge.peripheralLoss)
	local neckPenalty = Clamp(tonumber(org.neckBrainOxygenPenalty) or 0, 0, 0.8)
	local convulsionPenalty = org.convulsing and hg.organism.convulsionConfig.hypoxiaPenalty or 0
	local brainOxygenBoost = 2 - hg.organism.GetAdrenalineHypoxiaMul(org, "brainOxygenBoost")
	local brainSupply = org.heartstop and oxygenReserve or min(min(oxygenReserve, cerebralPerfusion) * brainOxygenBoost, 1)
	local brainTarget = math.max(brainSupply - neckPenalty - convulsionPenalty, 0)
	local bodyTarget = org.heartstop and oxygenReserve or math.min(oxygenReserve, peripheralPerfusion)

	org.perfusion = Approach(tonumber(org.perfusion) or 1, effectiveCirculation, timeValue * 0.9)
	org.cerebralPerfusion = Approach(tonumber(org.cerebralPerfusion) or 1, cerebralPerfusion, timeValue * 1.15)
	org.peripheralperfusion = Approach(tonumber(org.peripheralperfusion) or 1, peripheralPerfusion, timeValue * 0.8)
	org.bodyoxygen = Approach(tonumber(org.bodyoxygen) or 1, bodyTarget, timeValue * (bodyTarget < (org.bodyoxygen or 1) and 1.0 or 0.35))
	org.perfusionMoveMul = 1 - 0.35 * Clamp((0.5 - math.min(org.bodyoxygen, org.peripheralperfusion)) / 0.5, 0, 1)
	org.brainoxygenTarget = brainTarget
	org.brainoxygen = Approach(tonumber(org.brainoxygen) or 1, brainTarget, timeValue * (brainTarget < (org.brainoxygen or 1) and 1.35 or 0.25))

	local severeHypoxia = Clamp((0.28 - org.brainoxygen) / 0.28, 0, 1)
	org.hypoxiaTime = severeHypoxia > 0 and (org.hypoxiaTime or 0) + timeValue or math.max((org.hypoxiaTime or 0) - timeValue * 2, 0)
	org.severeHypoxiaTime = org.brainoxygen < 0.16 and (org.severeHypoxiaTime or 0) + timeValue or math.max((org.severeHypoxiaTime or 0) - timeValue, 0)
	if org.brainoxygen < 0.28 then
		org.consciousness = math.min(org.consciousness or 1, 0.15 + org.brainoxygen / 0.28 * 0.55)
	end
	if org.brainoxygen < 0.08 then
		org.brain = math.min((org.brain or 0) + timeValue * (0.08 - org.brainoxygen) / 0.08 * hg.organism.convulsionConfig.hypoxiaBrainRate
			* hg.organism.GetAdrenalineHypoxiaMul(org, "brainDamageCut"), 1)
	end

	local hypoperfusion = Clamp((0.8 - org.cerebralPerfusion) / 0.4, 0, 1)
	org.cerebralHypoperfusion = hypoperfusion
	local fog = max(hypoperfusion, Clamp(tonumber(org.metabolicDrowsiness) or 0, 0, 1))
	org.brainFog = fog
	if fog > 0.05 and not org.otrub then
		org.disorientation = max(org.disorientation or 0, fog * 0.9)
		org.consciousness = math.min(org.consciousness or 1, 1 - fog * 0.3)
		if org.isPly and fog > 0.35 and (org.nextBrainFogThought or 0) < CurTime() and IsValid(owner) and owner.Notify then
			org.nextBrainFogThought = CurTime() + math.Rand(40, 70)
			owner:Notify(brainFogThoughts[math.random(#brainFogThoughts)], 20, "brain_fog", 0, nil, Color(190, 190, 210))
		end
	end
end

-- Extreme speed and sustained lateral acceleration can briefly reduce venous
-- return.  Keep this separate from blood loss: it is a reversible pressure
-- problem, not a wound or a permanent reduction in blood volume.
local function getMotionVelocity(owner)
	if not IsValid(owner) then return vector_origin end

	local motionEnt = owner
	-- Organism owners are not always players (for example, a ragdoll during a
	-- handoff). InVehicle is a player method, so only call it when present.
	local inVehicle = isfunction(owner.InVehicle) and owner:InVehicle() or false
	if inVehicle then
		local vehicle = owner:GetVehicle()
		if IsValid(vehicle) then
			motionEnt = vehicle
			-- Glide seats are usually parented to the aircraft, while regular seats
			-- may already report the parent velocity. Walk up once so both cases use
			-- the vehicle that is actually doing the turning.
			local parent = vehicle:GetParent()
			if IsValid(parent) then motionEnt = parent end
		end
	end

	return IsValid(motionEnt) and motionEnt:GetVelocity() or vector_origin
end

local function updateHighSpeedPressureShock(owner, org, timeValue)
	if not IsValid(owner) then
		org.highSpeedPressureShock = 0
		org.lastHighSpeedVelocity = nil
		org.lastHighSpeedVelocityTime = nil
		return 0
	end

	-- Noclip movement is administrative/free-camera movement, not a physical
	-- manoeuvre. Clear the cached sample too, so leaving noclip cannot create a
	-- false acceleration spike on the first normal movement update.
	if owner:GetMoveType() == MOVETYPE_NOCLIP then
		org.highSpeedPressureShock = 0
		org.lastHighSpeedVelocity = nil
		org.lastHighSpeedVelocityTime = nil
		return 0
	end

	local now = CurTime()
	local velocity = getMotionVelocity(owner)
	local previousVelocity = org.lastHighSpeedVelocity
	local previousTime = org.lastHighSpeedVelocityTime
	org.lastHighSpeedVelocity = velocity
	org.lastHighSpeedVelocityTime = now

	if not previousVelocity or not previousTime then
		org.highSpeedPressureShock = org.highSpeedPressureShock or 0
		return org.highSpeedPressureShock
	end

	local speed = velocity:Length()
	local speedStress = math.Clamp(math.Remap(speed, 900, 1900, 0, 0.65), 0, 0.65)
	local fallStress = math.Clamp(math.Remap(-velocity.z, 850, 1750, 0, 0.75), 0, 0.75)
	local inVehicle = isfunction(owner.InVehicle) and owner:InVehicle() or false
	if velocity.z >= 0 or (not inVehicle and isfunction(owner.OnGround) and owner:OnGround()) then fallStress = 0 end

	local sampleTime = math.Clamp(now - previousTime, 0.02, 0.5)
	local acceleration = (velocity - previousVelocity) / sampleTime
	local lateralAcceleration = acceleration
	if speed > 1 then
		local direction = velocity / speed
		lateralAcceleration = acceleration - direction * acceleration:Dot(direction)
	end
	-- Aircraft retain most of their speed in a turn, so lateral acceleration is
	-- the useful signal here. Lower thresholds make abrupt high-speed turns
	-- produce a meaningful but reversible pressure drop.
	local turnStress = math.Clamp(math.Remap(speed, 500, 1150, 0, 1), 0, 1)
		* math.Clamp(math.Remap(lateralAcceleration:Length(), 250, 1100, 0, 0.95), 0, 0.95)

	local target = math.max(speedStress, fallStress, turnStress)
	local current = org.highSpeedPressureShock or 0
	-- A sharp manoeuvre takes effect quickly, but circulation recovers gradually
	-- after the aircraft levels out or the player stops falling.
	org.highSpeedPressureShock = math.Approach(current, target, target > current and timeValue * 3.5 or timeValue / 4)
	return org.highSpeedPressureShock
end

local function getRhythmShockPain(org)
	local shock, pain = tonumber(org.shock) or 0, tonumber(org.pain) or 0
	local guard = org.aedShockGuard
	if not guard then return shock, pain end
	if CurTime() > (guard.untilTime or 0) or (shock <= guard.shock and pain <= guard.pain) then
		org.aedShockGuard = nil
		return shock, pain
	end
	return math.min(shock, guard.shock), math.min(pain, guard.pain)
end

local function getPalpitationThreat(org, blood, o2Value, rhythmShock)
	-- Hemorrhage-related rhythm danger follows the same preload reserve as cardiac
	-- output. It stays near zero through compensated loss, then rises through the
	-- 3000-2000 mL danger band instead of switching on around normal volume.
	local lowBlood = getHemorrhageDanger(blood)
	local lowCirculation = math.Clamp(((org.hypotension or 0) - 0.5) / 0.5, 0, 1)
	local hypoxia = math.Clamp((12 - o2Value) / 12, 0, 1)
	local shock = math.Clamp(((rhythmShock or org.shock or 0) - 20) / 40, 0, 1)
	local heartDamage = math.Clamp(org.heart or 0, 0, 1)
	local temperatureStress = math.max(
		math.Clamp((34 - (org.temperature or 36.7)) / 6, 0, 1),
		math.Clamp(((org.temperature or 36.7) - 39) / 3, 0, 1)
	)

	return math.max(lowBlood, lowCirculation, hypoxia, shock, heartDamage, temperatureStress)
end

local heatDamageTargets = {"brain", "heart", "liver", "gut"}
local coldDamageTargets = {"heart", "liver", "gut"}
local function applyTemperatureTrauma(org)
	local temperature = org.temperature or 36.7
	local heatStress = math.Clamp(math.Remap(temperature, 40, 42, 0, 1), 0, 1)
	local coldStress = math.Clamp(math.Remap(temperature, 31, 27, 0, 1), 0, 1)

	if heatStress <= 0 and coldStress <= 0 then
		org.nextTemperatureTrauma = nil
		return
	end

	if (org.nextTemperatureTrauma or 0) > CurTime() then return end
	org.nextTemperatureTrauma = CurTime() + 2

	local stress = heatStress > 0 and heatStress or coldStress
	local targets = heatStress > 0 and heatDamageTargets or coldDamageTargets
	local chance = heatStress > 0 and Lerp(heatStress, 0.08, 0.6) or Lerp(coldStress, 0.04, 0.3)
	if math.Rand(0, 1) > chance then return end

	-- Hyperthermia can injure the brain or a major organ. Hypothermic tissue
	-- damage is deliberately much smaller; its main acute danger remains the
	-- severe bradycardia/arrest progression below.
	local damage = heatStress > 0 and math.Rand(0.0015, 0.004) * stress or math.Rand(0.0004, 0.0012) * stress
	local key = targets[math.random(#targets)]
	org[key] = math.min((org[key] or 0) + damage, 1)
end

local function stabilizeECGState(org, candidate, heartbeat)
	local current = org.ecgState
	if not current then
		org._ecgStateSince = CurTime()
		return candidate
	end
	if current == candidate then
		org._ecgStateSince = org._ecgStateSince or CurTime()
		return candidate
	end

	local immediate = candidate == "asystole" or candidate == "pea"
		or candidate == "ventricular_fibrillation" or candidate == "ventricular_tachycardia"
		or candidate == "torsades_de_pointes"
	if immediate then
		org._ecgStateSince = CurTime()
		return candidate
	end

	if current == "normal_sinus" and candidate == "sinus_tachycardia" and heartbeat < 104 then return current end
	if current == "sinus_tachycardia" and candidate == "normal_sinus" and heartbeat > 96 then return current end
	if current == "normal_sinus" and candidate == "sinus_bradycardia" and heartbeat > 56 then return current end
	if current == "sinus_bradycardia" and candidate == "normal_sinus" and heartbeat < 64 then return current end
	-- Rate bands must never lag behind a clearly different live heartbeat. Keep
	-- hysteresis for borderline noise, but do not show a normal/100 BPM trace
	-- while the actual heart is already running at 180 BPM.
	local currentRateMismatch = (current == "normal_sinus" and heartbeat > 104)
		or (current == "sinus_tachycardia" and (heartbeat > 154 or heartbeat < 96))
		or (current == "compressed_tachycardia" and heartbeat < 145)
		or (current == "extreme_tachycardia" and heartbeat < 215)
		or (current == "terminal_tachycardia" and heartbeat < 245)
	if currentRateMismatch then
		org._ecgStateSince = CurTime()
		return candidate
	end

	local since = org._ecgStateSince or CurTime()
	if CurTime() - since < 1.25 then return current end
	org._ecgStateSince = CurTime()
	return candidate
end

function hg.organism.GetECGState(heartbeat, heartstop, org)
	heartbeat = math.Clamp(tonumber(heartbeat) or 0, 0, terminalHeartRate)
	org = org or {}
	if heartstop then return heartbeat < 1 and "asystole" or "pea" end
	if heartbeat < 1 then return "asystole" end
	if hg.organism.OrganSystemsEnabled and not hg.organism.OrganSystemsEnabled() then
		if heartbeat <= 100 then return "normal_sinus" end
		if heartbeat <= 150 then return "sinus_tachycardia" end
		if heartbeat <= 200 then return "compressed_tachycardia" end
		if heartbeat < 280 then return "extreme_tachycardia" end
		return "terminal_tachycardia"
	end

	local o2 = org.o2 and org.o2[1] or 30
	local hypoxia = math.Clamp((12 - o2) / 12, 0, 1)
	local cerebral = math.Clamp(math.max((org.brain or 0) * 0.8, org.brainHemorrhage or 0), 0, 1)
	local cardiac = math.Clamp(org.heart or 0, 0, 1)
	local cold = math.Clamp((34 - (org.temperature or 36.7)) / 7, 0, 1)
	local hemorrhageReserve = getBloodPerfusion(org.blood or 5000)
	local hemorrhagicDecompensation = math.Clamp((0.25 - hemorrhageReserve) / 0.25, 0, 1)
	local suppression = math.max(cerebral * 0.9, hypoxia, cardiac * 0.9, cold, hemorrhagicDecompensation)
	local output = math.Clamp(tonumber(org.cardiacOutput) or 1, 0, 1.5)
	local perfusion = math.Clamp(tonumber(org.perfusion) or output, 0, 1)
	local pulse = math.max(tonumber(org.pulse) or 0, 0)
	local arrhythmia = math.Clamp(tonumber(org.arrhythmia) or 0, 0, 1)
	local ischemia = math.max(math.Clamp(1 - (org.myocardialOxygen or 1), 0, 1), math.Clamp(org.ischemia or 0, 0, 1))
	-- Conduction failure is derived from myocardial injury, ischemia and electrical instability.
	local conductionFailure = math.Clamp(cardiac * 0.48 + ischemia * 0.42 + arrhythmia * 0.28, 0, 1)
	local candidate

	if org.terminalRhythm == "terminal_tachycardia" and heartbeat >= 220 then
		candidate = "terminal_tachycardia"
	elseif org.fibrillation or org.terminalRhythm == "ventricular_fibrillation" then
		candidate = "ventricular_fibrillation"
	elseif org.ventricularTachycardia == "polymorphic" then
		candidate = "torsades_de_pointes"
	elseif org.ventricularTachycardia == "monomorphic" then
		candidate = "ventricular_tachycardia"
	elseif arrhythmia >= 0.72 and heartbeat >= 140 and (ischemia >= 0.35 or (org.heartStrain or 0) >= 0.3 or heartbeat >= 200) then
		candidate = "terminal_tachycardia"
	elseif pulse <= 5 and output <= 0.08 and perfusion <= 0.08 then
		candidate = "pea"
	elseif conductionFailure >= 0.82 and heartbeat > 25 and heartbeat <= 70 then
		candidate = "av_block_complete"
	elseif conductionFailure >= 0.58 and heartbeat > 35 and heartbeat <= 100 then
		candidate = "av_block_partial"
	elseif org.unstableRhythm == "atrial_fibrillation" then
		candidate = "atrial_fibrillation"
	elseif org.unstableRhythm == "ventricular_ectopy" and arrhythmia >= 0.28 then
		candidate = "ventricular_bigeminy"
	elseif org.unstableRhythm == "ventricular_ectopy" then
		candidate = "ventricular_ectopy"
	elseif arrhythmia >= 0.45 and heartbeat > 50 and heartbeat <= 220 and output > 0.12 and perfusion > 0.12 then
		candidate = "atrial_fibrillation"
	elseif arrhythmia >= 0.28 and heartbeat > 35 and heartbeat <= 220 and output > 0.12 and perfusion > 0.12 then
		candidate = "ventricular_bigeminy"
	elseif arrhythmia >= 0.1 and heartbeat > 35 and heartbeat <= 220 and output > 0.12 and perfusion > 0.12 then
		candidate = "ventricular_ectopy"
	elseif cold >= 0.18 and heartbeat > 40 and cold >= math.max(cerebral * 0.9, hypoxia, cardiac * 0.9) then
		candidate = "hypothermia_bradycardia"
	elseif heartbeat <= 40 and (hypoxia >= 0.65 or cardiac >= 0.65 or cold >= 0.75 or hemorrhagicDecompensation >= 0.75) then
		candidate = "ventricular_escape"
	elseif heartbeat <= 60 and suppression >= 0.52 then
		candidate = "junctional_escape"
	elseif heartbeat < 50 and suppression >= 0.32 then
		candidate = "sinus_pause"
	elseif cerebral >= 0.28 and heartbeat < 60 then
		-- Neurologic injury may alter autonomic rate but is not its own ECG rhythm.
		candidate = "sinus_bradycardia"
	elseif cerebral >= 0.45 and arrhythmia >= 0.28 then
		candidate = "ventricular_ectopy"
	elseif heartbeat < 60 then
		candidate = "sinus_bradycardia"
	elseif heartbeat <= 100 then
		candidate = "normal_sinus"
	elseif heartbeat <= 150 then
		candidate = "sinus_tachycardia"
	elseif heartbeat <= 220 and arrhythmia >= 0.35 and output > 0.12 and perfusion > 0.12 then
		candidate = "compressed_tachycardia"
	elseif heartbeat < 250 and arrhythmia < 0.35 then
		candidate = "sinus_tachycardia"
	elseif heartbeat < 280 then
		candidate = "extreme_tachycardia"
	else
		candidate = "terminal_tachycardia"
	end

	return stabilizeECGState(org, candidate, heartbeat)
end



local CurTime = CurTime
local function getBloodVolume(org)
	return getBloodPerfusion(org.blood)
end

local function getMyocardialFunction(org)
	local damage = Clamp(tonumber(org.heart) or 0, 0, 1)
	local contractility = (1 - damage * 0.84) * (1 - damage) ^ 0.1
	local reflexTachycardia = 120 * (damage * damage * (1 - damage ^ 4)) ^ 0.75
	local conductionFailure = damage ^ 20
	local electricalInstability = damage * damage
	return contractility, reflexTachycardia, conductionFailure, electricalInstability
end

local function getHeartEfficiency(org)
	local heart = getMyocardialFunction(org)
	local ischemia = Clamp(1 - (org.myocardialOxygen or 1), 0, 1)
	local strain = Clamp(org.heartStrain or 0, 0, 1)
	local oxygenDebt = Clamp(org.cardiacStressExposure or 0, 0, 1)
	return Clamp(heart - ischemia * 0.35 - strain * 0.25 - oxygenDebt * 0.4, 0, 1)
end

local function addArrhythmia(org, amount)
	org.arrhythmia = Clamp((org.arrhythmia or 0) + amount, 0, 1)
	org.nextArrhythmiaRoll = math.min(org.nextArrhythmiaRoll or CurTime(), CurTime() + 4)
end

function hg.organism.AddCardiacStress(org, amount)
	if not org or not isnumber(amount) or amount <= 0 then return 0 end
	addArrhythmia(org, amount)
	org.heartStrain = Clamp((org.heartStrain or 0) + amount * 0.45, 0, 1)
	return org.arrhythmia
end

function hg.organism.StartFibrillation(org, force)
	if not org or org.heartstop then return end
	if hg.organism.OrganSystemsEnabled and not hg.organism.OrganSystemsEnabled() then return false end
	if not force and (org.rhythmRecoveryUntil or 0) > CurTime() then return false end
	-- Do not restart the VF clock every Think while the same fibrillation episode
	-- is already active; progression to arrest depends on elapsed VF duration.
	if org.fibrillation then return true end
	org.fibrillation = true
	-- Fibrillation replaces an organized palpitation rhythm; keeping both
	-- active makes circulation, ECG, and status displays disagree.
	org.ventricularTachycardia = nil
	org.palpitations = 0
	org.palpitationTreatmentUntil = 0
	org.arrhythmia = math.max(org.arrhythmia or 0, 0.8)
	org.fibrillationStart = CurTime()
end

function hg.organism.IsFibrillationCauseActive(org)
	if not org then return false end
	local blood = org.blood or 5000
	if getHemorrhageDanger(blood) > 0 then return true end
	if blood < 4000 and (org.bloodLossRate or 0) > 3 then return true end
	return (org.temperature or 36.7) <= hg.organism.GetColdVFTemp(org) or (org.heart or 0) >= 0.85
end

local function maintainSimplifiedCirculation(org, heartbeat, pulse, pressure, arrest)
	pressure = pressure or 90
	org.heartstop = arrest and true or false
	if hg.organism.ClearCardiacArrestMechanicalDecay then hg.organism.ClearCardiacArrestMechanicalDecay(org) end
	org.heartbeat = heartbeat or 70
	org.pulse = pulse or 70
	org.ecgState = "normal_sinus"
	org.bloodPressure = pressure
	org.systolic = 120 * pressure / 90
	org.diastolic = 80 * pressure / 90
	org.cardiacOutput = 1
	org.strokeVolume = 1
	org.compensationPulseMultiplier = 1
	org.compensationHeartRateTarget = 70
	org.mechanicalPulseCapture = 1
	org.pulseDeficit = 0
	org.cardiacArrestStart = nil
	org.cardiacArrestO2Start = nil
	org.terminalRhythm = nil
	org.unstableRhythm = nil
	org.ventricularTachycardia = nil
	org.fibrillation = false
	org.fibrillationStart = 0
	org.arrhythmia = 0
	org.arrhythmiaComplication = 0
	org.palpitations = 0
	org.myocardialOxygen = 1
	org.coronaryStarvation = 0
	org.heartStrain = 0
	org.hypotension = 0
	org.hypotensionExposure = 0
	org.hypertension = 0
	org.hypertensionCrisis = 0
	org.hemorrhagicCollapseExposure = 0
	hg.organism.UpdatePerfusion(org.owner, org, org.timeValue or 0)
end

hg.organism.MaintainSimplifiedCirculation = maintainSimplifiedCirculation

local function restoreHeartAfterResuscitation(org, now, resusBloodK)
	org.heartstop = false
	if hg.SimpleHealth and hg.SimpleHealth.OnHeartRestarted then hg.SimpleHealth.OnHeartRestarted(org) end
	if hg.organism.ClearCardiacArrestMechanicalDecay then hg.organism.ClearCardiacArrestMechanicalDecay(org) end
	org.fibrillation = false
	org.arrestRhythm = nil
	org.arrestRhythmSince = nil
	org.terminalRhythm = nil
	org.unstableRhythm = nil
	org.ventricularTachycardia = nil
	org.rhythmRecoveryUntil = now + 30
	org.arrhythmia = math.min(org.arrhythmia or 0, 0.3)
	org.arrhythmiaComplication = 0
	org.cardiacStressExposure = 0
	org.hypotensionExposure = 0
	org.hemorrhagicCollapseExposure = 0
	org.palpitations = 0
	org.fibrillationStart = 0
	org.nextArrhythmiaRoll = math.max(org.nextArrhythmiaRoll or 0, now + 30)
	org.nextColdRhythmRoll = math.max(org.nextColdRhythmRoll or 0, now + 30)
	org.heart = math.max((org.heart or 0) - 0.08, 0)
	org.heartStrain = math.max((org.heartStrain or 0) - 0.2, 0)
	org.ischemia = math.max((org.ischemia or 0) - 0.15, 0)
	org.heartbeat = Clamp(org.heartbeat or 70, 55, 100)
	org.pulse = max(org.pulse or 0, 35 * resusBloodK)
	org.bloodPressure = max(org.bloodPressure or 0, 40 * resusBloodK)
	org.cardiacOutput = max(org.cardiacOutput or 0, 0.4 * resusBloodK)
	local rateFactor = math.max((org.heartbeat or 0) / 70, 0.1)
	org.strokeVolume = Clamp((org.cardiacOutput or 0) / rateFactor, 0, 1.5)
	org.myocardialOxygen = max(org.myocardialOxygen or 0, 0.5 * resusBloodK)
	org.hypotension = math.min(org.hypotension or 1, 1 - 0.45 * resusBloodK)
	org.cardiacRestartUntil = now + 6
	if hg.organism.TryRestoreBreathingWithResuscitation then
		hg.organism.TryRestoreBreathingWithResuscitation(org, 1)
	end
	if hg.organism.RestoreSupportedOxygen then
		hg.organism.RestoreSupportedOxygen(org, 0.2, {
			artificialSupport = true,
			oxygen = 10, oxygenTarget = 18, bodyoxygen = 0.45, bodyoxygenTarget = 0.7,
			brainoxygen = 0.4, brainoxygenTarget = 0.65, perfusion = 0.4,
			perfusionTarget = 0.65, myocardialOxygen = 0.5, myocardialOxygenTarget = 0.75,
			hypoxiaTime = 5, severeHypoxiaTime = 1, systemicIschemiaTime = 6
		})
	end

	return true
end

local function stabilizeRhythmAfterAED(org, now)
	org.aedStabilizeUntil = now + 90
	org.rhythmRecoveryUntil = now + 60
	org.nextArrhythmiaRoll = now + 60
	org.nextColdRhythmRoll = now + 60
	org.nextVTRoll = now + 60
	org.arrhythmia = 0
	org.arrhythmiaAdapt = 0
	org.palpitationTreatmentUntil = math.max(org.palpitationTreatmentUntil or 0, now + 10)
	org.heartStrain = math.min(org.heartStrain or 0, 0.25)
	org.ischemia = math.min(org.ischemia or 0, 0.25)
	org.cardiacStressExposure = 0
	org.myocardialOxygen = max(org.myocardialOxygen or 0, 0.75)
	org.bradycardicLowOutputTime = 0
	org.terminalHeartbeat = nil
	org.ecgState = "normal_sinus"
	org._ecgStateSince = now
end

function hg.organism.ApplyAEDResuscitation(org)
	if not org or not org.alive or org.deathStateKilled then return false end
	if (org.brain or 0) >= 0.85 or (org.heart or 0) >= 1 then return false end
	if hg.organism.IsAsystole(org) then return false end

	local resusBloodK = getBloodPerfusion(org.blood or 5000)
	if resusBloodK <= 0.03 then return false end
	local now = CurTime()
	restoreHeartAfterResuscitation(org, now, resusBloodK)
	stabilizeRhythmAfterAED(org, now)
	return true
end

function hg.organism.TryRestartHeartWithResuscitation(org, cprDuration)
	if not org or not org.alive or not org.heartstop or org.deathStateKilled then return false end
	if (org.brain or 0) >= 0.85 or (org.heart or 0) >= 1 then return false end

	local now = CurTime()
	local asystole = hg.organism.IsAsystole(org)
	local hasAED = (org.aedResuscitationUntil or 0) > now and not asystole
	local hasEpinephrine = (org.epinephrineResuscitationUntil or 0) > now
	local hasCPR = (org.cprResuscitationUntil or 0) > now
	local vf = not asystole and org.fibrillation and not (hg.SimpleHealth and hg.SimpleHealth.GetState(org))
	if vf and hg.organism.IsFibrillationCauseActive(org) then return false end
	if asystole then
		if not hasEpinephrine then return false end
	elseif not ((hasAED and (hasEpinephrine or hasCPR)) or (hasEpinephrine and hasCPR) or (vf and hasCPR)) then
		return false
	end

	if (org.resuscitationAttemptUntil or 0) > now then return false end
	org.resuscitationAttemptUntil = now + 6

	local chance = asystole and (hasCPR and 80 or 35)
		or hasAED and hasCPR and hasEpinephrine and 100
		or hasAED and hasCPR and 96
		or hasAED and hasEpinephrine and 92
		or hasCPR and hasEpinephrine and 84
		or 20
	chance = chance * Clamp(1 - (org.heart or 0) * 0.2, 0.72, 1)
	if org.o2 and (org.o2[1] or 0) < 3 then chance = chance * 0.9 end
	local resusBloodK = getBloodPerfusion(org.blood or 5000)
	if resusBloodK <= 0.03 then return false end
	chance = chance * (0.6 + resusBloodK * 0.4)
	if math.random(100) > chance then return false end

	return restoreHeartAfterResuscitation(org, now, resusBloodK)
end

module[1] = function(org)
	org.heart = 0
	org.heartstop = false
	org.pulse = 70
	org.heartbeat = 70
	org.bloodPressure = 90
	org.systolic = 120
	org.diastolic = 80
	org.cardiacOutput = 1
	org.strokeVolume = 1
	org.ecgState = "normal_sinus"
	org.compensationPulseMultiplier = 1
	org.compensationHeartRateTarget = 75
	org.mechanicalPulseCapture = 1
	org.pulseDeficit = 0
	org.palpitations = 0
	org.palpitationTreatmentUntil = 0
	org.previousBloodForPulse = nil
	org.bloodLossRate = 0
	org.acuteHemorrhageStress = 0
	org.cardiacStressExposure = 0
	org.internalBleedRhythmRisk = 0
	org.traumaRhythmRisk = 0
	org.cardiacArrestStart = nil
	org.cardiacArrestO2Start = nil
	org.arrhythmia = 0
	org.arrhythmiaComplication = 0
	org.fibrillation = false
	org.fibrillationStart = 0
	org.arrestRhythm = nil
	org.arrestRhythmSince = nil
	org.ventricularTachycardia = nil
	org.nextVTRoll = 0
	org.myocardialOxygen = 1
	org.coronaryStarvation = 0
	org.perfusion = 1
	org.peripheralperfusion = 1
	org.cerebralPerfusion = 1
	org.bodyoxygen = 1
	org.brainoxygen = 1
	org.brainoxygenTarget = 1
	org.hypoxiaTime = 0
	org.severeHypoxiaTime = 0
	org.heartStrain = 0
	org.hypertension = 0
	org.hypertensionCrisis = 0
	org.hypertensionPanicLoad = 0
	org.strokeRisk = 0
	org.strokeExposure = 0
	org.strokeBadTime = 0
	org.nextStrokeTime = 0
	if hg.organism.ResetVascularEvents then hg.organism.ResetVascularEvents(org) end
	org.sympatheticCompensation = 0
	org.hypotension = 0
	org.hypotensionExposure = 0
	org.highSpeedPressureShock = 0
	org.rhythmRecoveryUntil = 0
	org.aedShockGuard = nil
	org.lastHighSpeedVelocity = nil
	org.lastHighSpeedVelocityTime = nil
	org.nextArrhythmiaRoll = 0
	org.lastCardiacPain = 0
	org.hemorrhagicCollapseExposure = 0
	org.vitalHealthStress = 0
	org.vitalHealthCeiling = nil
	org.vitalHealthDamageCarry = 0

	org.heatbuff = 180
	org.needed_temp = 36.7
	org.lowBloodTemperatureTarget = 36.7
end

function hg.organism.should_gain_fear(org)
	local hasRealInjury = (org.blood and org.blood < 4000) or (org.bleed and org.bleed > 1) or (org.pain and org.pain > 30 and (org.blood and org.blood < 4500 or org.bleed and org.bleed > 0))
	if not hasRealInjury then return false end
	return true
end

module[2] = function(owner, org, timeValue)
	org.ischemia = tonumber(org.ischemia) or 0
	local organSystemsEnabled = hg.organism.OrganSystemsEnabled and hg.organism.OrganSystemsEnabled() or true

	local o2Value = org.o2 and org.o2[1] or 30
	local _, myocardialTachycardia, myocardialConductionFailure, myocardialInstability = getMyocardialFunction(org)
	local heart = getHeartEfficiency(org)
	local brain = math.Clamp(1 - org.brain * 1.5,0,1)
	local arterialO2 = math.min(tonumber(org.bloodO2Cap) or org.o2[1], org.oxygenIntakeAvailable == false and org.o2[1] or math.huge)
	local o2 = halfValue2(arterialO2, org.o2.range, org.o2.k)

	if org.isPly and not org.otrub and (heart == 0) then org.owner:Notify("My torso hurts a lot...",true,"heart",6) end

	if not org.alive then
		if hg.organism and hg.organism.BeginPostMortemDecay then
			hg.organism.BeginPostMortemDecay(org)
		end
		org.heartstop = true
		return
	end
	org.postMortemVitals = nil
	org.postMortemStart = nil

	if not organSystemsEnabled then
		maintainSimplifiedCirculation(org)
		return
	end

	if organSystemsEnabled then applyTemperatureTrauma(org) end
	hg.organism.UpdateHypoxicDrive(org, arterialO2, heart, timeValue)
	if not org.heartstop and org.cardiacArrestMechanicalInitial then
		hg.organism.ClearCardiacArrestMechanicalDecay(org)
	end

	local arrestMechanicalFactor, arrestMechanicalInitial = 1, nil
	if hg.organism and hg.organism.GetCardiacArrestMechanicalFactor then
		arrestMechanicalFactor, arrestMechanicalInitial = hg.organism.GetCardiacArrestMechanicalFactor(org)
	end

	local pulse = org.heartstop
		and math.max((arrestMechanicalInitial and arrestMechanicalInitial.pulse or 0) * arrestMechanicalFactor, 0)
		or 70-- + 120 * ((stamina.max or 180) - stamina[1]) / (stamina.max or 180) * (org.lungsfunction and 1 or 0)
	--pulse = pulse + math.min(org.adrenaline, 2) * 40 + (!org.otrub and math.max(org.fear * 50, 0) or 0)
	pulse = org.alive and pulse or 0
	pulse = math.Clamp(pulse, 0, 200)
	
	org.pulse = math.Approach(org.pulse, pulse, pulse > org.pulse and timeValue * 2 or timeValue * 2)
	
	local bloodNow = org.blood or 5000
	local normalBloodVolume = (hg.organism.config and hg.organism.config.NORMAL_BLOOD_VOLUME_ML) or 5000
	local naturallyHypertensive = IsValid(owner) and owner.HasTrait and owner:HasTrait("naturally_hypertensive")
	local toleratedVolume = math.max(normalBloodVolume, tonumber(org.maxblood) or 0)
	local hypervolemia = Clamp(Remap(bloodNow, toleratedVolume, toleratedVolume + 1000, 0, 1), 0, 1)
	local hypertensiveEmergency = Clamp(Remap(bloodNow - toleratedVolume, naturallyHypertensive and 250 or 500, naturallyHypertensive and 500 or 1000, 0, 1), 0, 1)
	org.hypervolemia = hypervolemia
	org.hypertensiveEmergency = hypertensiveEmergency
	local preloadReserve = getBloodPerfusion(bloodNow)
	local bloodVolume = getBloodVolume(org)
	local previousBlood = tonumber(org.previousBloodForPulse) or bloodNow
	local measuredLossRate = math.max(previousBlood - bloodNow, 0) / math.max(timeValue, 0.01)
	org.previousBloodForPulse = bloodNow
	org.bloodLossRate = (org.bloodLossRate or 0) + (measuredLossRate - (org.bloodLossRate or 0)) * (1 - math.exp(-timeValue / 3))
	local acuteHemorrhageStress = (1 - preloadReserve) * Clamp(org.bloodLossRate / 60, 0, 1)
	org.acuteHemorrhageStress = acuteHemorrhageStress
	local hemorrhageDanger = getHemorrhageDanger(bloodNow)
	local hemorrhageRhythmStress = math.max(hemorrhageDanger, acuteHemorrhageStress)
	org.hemorrhageRhythmStress = hemorrhageRhythmStress
	local hemorrhageCompensation = math.Clamp(org.hemorrhageCompensation or 0, 0, 1)
	local hypovolemicShock = math.Clamp(org.hypovolemicShock or 0, 0, 1)
	local palpitations = math.Clamp(org.palpitations or 0, 0, 1)
	local rhythmShock, rhythmPain = getRhythmShockPain(org)
	local palpitationThreat = getPalpitationThreat(org, bloodNow, o2Value, rhythmShock)
	local effectivePalpitations = palpitations * Lerp(palpitationThreat, 0.2, 1)
	-- Compensation raises vascular tone below; it should not simultaneously
	-- suppress the pump. Only true decompensation and rhythm instability reduce it.
	local compensationPulseMultiplier = math.Clamp(1 - hypovolemicShock * 0.18 - effectivePalpitations * 0.3, 0.35, 1)
	org.compensationPulseMultiplier = compensationPulseMultiplier
	local bloodPerfusionK = preloadReserve
	local k = heart * o2 * math.Clamp(bloodPerfusionK, 0, 1)
	if not org.heartstop then
		pulse = pulse * k
		pulse = pulse * compensationPulseMultiplier
		pulse = pulse * (1 + Clamp(tonumber(org.drugPulseBoost) or 0, 0, 1) * 0.35)
		pulse = pulse * (math.Clamp(math.Remap(org.temperature, 28, 36.7, 0.5, 1), 0.5, 1))
	end

	-- Loss of circulation is progressive while the organism is still alive. This
	-- leaves a short treatment window instead of turning a heart stop into an
	-- immediate zero-pulse state on the next organism tick.
	local dropRate = (heart == 0 or org.heartstop) and timeValue * 6 or timeValue * 5
	org.pulse = math.Approach(org.pulse, pulse, dropRate)
	-- Stored O2 may outlast respiration briefly, but it cannot continue to
	-- sustain the myocardium once the lungs have stopped delivering oxygen.
	local oxygenation = Clamp(o2 * (org.oxygenIntakeAvailable == false and 0 or 1), 0, 1)
	local highSpeedPressureShock = updateHighSpeedPressureShock(owner, org, timeValue)
	local activeCatecholamine = max(org.adrenaline or 0, math.min(org.adrenalineAdd or 0, org.adrenalineStorage or 0)) * Clamp(tonumber(org.catecholamineResponse) or 1, 0.3, 1)
	local catecholamineDrive = Clamp(
		max(activeCatecholamine - 0.75, 0) / 4.25 + (org.noradrenaline or 0) / 5,
		0,
		1
	)
	local hemorrhagePulseCeiling = 70 * preloadReserve + catecholamineDrive * 20
	local perfusionNeed = Clamp(max(
		1 - Clamp((org.pulse or 0) / 70, 0, 1),
		1 - bloodVolume,
		1 - oxygenation,
		org.hypotension or 0
	), 0, 1)
	local sympatheticTarget = max(
		Clamp(org.hypertension or 0, 0, 1) * 0.7,
		catecholamineDrive,
		hemorrhageCompensation,
		acuteHemorrhageStress,
		org.hypoxicDrive or 0
	) * perfusionNeed
	local sympatheticCompensation = Approach(
		org.sympatheticCompensation or 0,
		sympatheticTarget,
		timeValue / (sympatheticTarget > (org.sympatheticCompensation or 0) and (acuteHemorrhageStress > 0 and 2 or 6) or 12)
	)
	org.sympatheticCompensation = sympatheticCompensation
	local anestheticRelief = Clamp((math.max(tonumber(org.analgesia) or 0, (tonumber(org.painkiller) or 0) * 0.625) - 0.25) / 2.25, 0, 1)
	local tranquilizerRelief = Clamp((tonumber(org.tranquilizer) or 0) / 12, 0, 1)
	local sedativePressureRelief = math.max(anestheticRelief * 0.32, tranquilizerRelief * 0.42)
	org.sedativePressureRelief = sedativePressureRelief
	local vascularTone = Clamp((1 + hemorrhageCompensation * 0.24 + min(activeCatecholamine, 3) * 0.12 + sympatheticCompensation * 0.26 + Clamp(org.shock, 0, 45) / 360) * (1 - sedativePressureRelief), 0.65, 1.55)
	local accelerationPressureMul = 1 - highSpeedPressureShock * 0.8
	local dehydrationPressureMul = 1 - math.Clamp(org.dehydrationCirculationPenalty or 0, 0, 1) * 0.22
	-- Pericardial blood restricts filling before it directly damages the heart.
	-- Its effect compounds with blood loss, causing obstructive shock and low
	-- cardiac output without treating tamponade as an immediate flatline.
	local tamponade = Clamp(org.cardiacTamponade or 0, 0, 1)
	local tamponadePreload = Clamp(1 - tamponade * 0.82, 0.18, 1)
	local internalBleedComplication = Clamp(org.internalBleedComplication or 0, 0, 1)
	local internalBleedPressureMul = Clamp(1 - internalBleedComplication * 0.35, 0.65, 1)
	local arrhythmia = Clamp(tonumber(org.arrhythmia) or 0, 0, 1)
	local rhythmInstability = arrhythmia
	if org.unstableRhythm then rhythmInstability = math.max(rhythmInstability, 0.35) end
	if org.ventricularTachycardia then rhythmInstability = math.max(rhythmInstability, org.ventricularTachycardia == "polymorphic" and 0.9 or 0.7) end
	if org.fibrillation then rhythmInstability = 1 end
	local rateOutput = getRateOutput(org.heartstop and 0 or (org.heartbeat or 70), preloadReserve)
	local circulationBase = bloodVolume * heart * Clamp(tonumber(org.acidContractility) or 1, 0.5, 1) * compensationPulseMultiplier * rateOutput * vascularTone * accelerationPressureMul * dehydrationPressureMul * tamponadePreload * internalBleedPressureMul * Clamp(Remap(org.temperature, 28, 36.7, 0.55, 1), 0.45, 1.1) * (1 + (org.hypoxicDrive or 0) * hg.organism.CardiacDrive.hypoxiaContractility)
	local rhythm = org.ecgState
	local rhythmMul = org.fibrillation and 0.18 or Clamp(1 - rhythmInstability * 0.42, 0.32, 1)
	if not org.fibrillation then
		if org.ventricularTachycardia == "polymorphic" then
			rhythmMul = math.min(rhythmMul, 0.3)
		elseif org.ventricularTachycardia then
			rhythmMul = math.min(rhythmMul, 0.6)
		elseif rhythm == "ventricular_ectopy" then
			rhythmMul = 0.97 - arrhythmia * 0.12
		elseif rhythm == "ventricular_bigeminy" then
			rhythmMul = 0.8 - arrhythmia * 0.1
		elseif rhythm == "atrial_fibrillation" then
			rhythmMul = 0.88 - arrhythmia * 0.18
		elseif rhythm == "av_block_partial" then
			rhythmMul = math.min(rhythmMul, 0.94)
		elseif rhythm == "av_block_complete" or rhythm == "ventricular_escape" then
			rhythmMul = math.min(rhythmMul, 0.7)
		elseif rhythm == "junctional_escape" or rhythm == "sinus_pause" then
			rhythmMul = math.min(rhythmMul, 0.85)
		end
	end
	local dihSupport = (org.dihSupportUntil or 0) > CurTime()
	local defibGrace = (org.defibDeathGrace or 0) > CurTime() or (org.defibSupportUntil or 0) > CurTime()
	local cprSupport = (org.cprSupportUntil or 0) > CurTime()
	local cprSupportPulse = math.Clamp(tonumber(org.cprSupportPulse) or 40, 0, 70)
	local arrestCirculation = (dihSupport and (70 / 92) or (defibGrace and 0.49 or (cprSupport and cprSupportPulse / 92 or 0))) * bloodVolume
	local residualCirculation = 0
	if org.heartstop and arrestMechanicalInitial then
		local initialPulseFlow = (arrestMechanicalInitial.pulse or 0) / 92
		local initialPressureFlow = (arrestMechanicalInitial.bloodPressure or 0) / 92
		local initialOutput = arrestMechanicalInitial.cardiacOutput or 0
		residualCirculation = Clamp(max(initialPulseFlow, initialPressureFlow, initialOutput) * arrestMechanicalFactor, 0, 1.5)
	end
	local circulation = org.alive and (org.heartstop and max(arrestCirculation, residualCirculation) or circulationBase * rhythmMul) or 0
	local palpablePulseTarget, mechanicalPulseCapture
	if org.heartstop then
		-- During arrest, residual/support circulation owns the fading mechanical pulse.
		palpablePulseTarget = circulation * 92
		mechanicalPulseCapture = (org.heartbeat or 0) > 0 and math.Clamp(palpablePulseTarget / math.max(org.heartbeat, 1), 0, 1) or 0
	else
		palpablePulseTarget, mechanicalPulseCapture = getPalpablePulseTarget(
			org, org.heartbeat or 0, circulation, hemorrhageCompensation, effectivePalpitations
		)
		local sympatheticPulseSupport = sympatheticCompensation
			* 26 * bloodVolume
			* Clamp(heart, 0, 1)
			* Clamp(1 - rhythmInstability * 0.4, 0.3, 1)
		palpablePulseTarget = math.min(palpablePulseTarget + sympatheticPulseSupport, org.heartbeat or 0)
		if bloodNow < normalBloodVolume then palpablePulseTarget = math.min(palpablePulseTarget, hemorrhagePulseCeiling) end
		mechanicalPulseCapture = (org.heartbeat or 0) > 0
			and Clamp(palpablePulseTarget / math.max(org.heartbeat, 1), 0, 1)
			or 0
	end
	org.mechanicalPulseCapture = mechanicalPulseCapture
	org.pulseDeficit = math.max((org.heartbeat or 0) - palpablePulseTarget, 0)
	org.pulse = Approach(org.pulse, palpablePulseTarget, heart == 0 and timeValue * 10 or timeValue * 8)
	local pressureCirculation = circulation * Clamp(1 - rhythmInstability * 0.24, 0.70, 1)
	local pressureTarget = Clamp((92 * pressureCirculation ^ 0.75 + hypervolemia * 55) * (1 - Clamp(org.shockVasoplegia or 0, 0, 0.7)) * (1 + Clamp(tonumber(org.feverPressor) or 0, 0, 0.2))
		* (1 - Clamp(tonumber(org.streptokinase) or 0, 0, 2) * 0.14 - Clamp(tonumber(org.pulmonaryEmbolism) or 0, 0, 1) * 0.3 + Clamp(tonumber(org.clotBurden) or 0, 0, 1) * 0.08), 0, 180)
	local bleedOwnership = hg.organism.GetHemorrhageOwnership(bloodNow)
	local adrenalinePressure = math.min(hg.organism.GetAdrenalineDrive(activeCatecholamine), 1) * hg.organism.HemorrhageHeart.adrenalinePressure
	pressureTarget = Lerp(bleedOwnership, pressureTarget, math.min(pressureTarget, hg.organism.GetHemorrhagePressure(bloodNow) + adrenalinePressure))
	local pressureNow = tonumber(org.bloodPressure) or pressureTarget
	local pressureFallRate = org.heartstop and not (dihSupport or defibGrace or cprSupport) and 22 or 12
	org.bloodPressure = Approach(pressureNow, pressureTarget, timeValue * (pressureTarget > pressureNow and 12 or pressureFallRate))
	local pressurePulseReserve = Clamp(org.bloodPressure / 90, 0, 1)
	local sympatheticSupport = Clamp(math.max(activeCatecholamine - 1.5, 0) / 1.5 + (org.hypertension or 0) * 0.6 + sympatheticCompensation * 0.55, 0, 1)
	local pressurePulseCap = math.min(70 * pressurePulseReserve + 130 * sympatheticSupport + 300 * Clamp((org.bloodPressure - 80) / 10, 0, 1), org.heartbeat or 0)
	if not org.heartstop then
		palpablePulseTarget = math.min(palpablePulseTarget, pressurePulseCap)
		org.pulse = Approach(org.pulse, palpablePulseTarget, timeValue * 8)
		org.pulseDeficit = math.max((org.heartbeat or 0) - palpablePulseTarget, 0)
	end
	-- Treat bloodPressure as mean arterial pressure and derive a pulse pressure
	-- which collapses with circulation. At healthy values this settles near 120/80.
	local pulsePressure = Clamp(40 * Clamp(org.bloodPressure / 92, 0, 1.5) + ((org.heartbeat or 70) - 70) * 0.1, 0, 80)
	org.systolic = math.Round(Clamp(org.bloodPressure + pulsePressure * 2 / 3, 0, 240))
	org.diastolic = math.Round(Clamp(org.bloodPressure - pulsePressure / 3, 0, 160))
	local supportCardiacOutput = (dihSupport and 1 or (defibGrace and 0.35 or (cprSupport and cprSupportPulse / 110 or 0))) * bloodVolume
	if org.heartstop then
		local residualCardiacOutput = (arrestMechanicalInitial and arrestMechanicalInitial.cardiacOutput or 0) * arrestMechanicalFactor
		org.cardiacOutput = Clamp(max(supportCardiacOutput, residualCardiacOutput), 0, 1.5)
	else
		org.cardiacOutput = Clamp(circulation, 0, 1.5)
	end
	local coronaryPerfusion = math.min(Clamp(circulation, 0, 1), Clamp(org.bloodPressure / 70, 0, 1))
	local cardiacSupply = hg.organism.GetLimitingReserve(oxygenation, coronaryPerfusion)
	local compensatedLossTolerance = getCompensatedLossTolerance(bloodNow)
	local compensatoryRate = math.max((org.compensationHeartRateTarget or 70) - 70, 0) * compensatedLossTolerance
	local demandRate = math.min(org.heartbeat or 70, math.max((org.heartbeat or 70) - compensatoryRate, 70))
	local cardiacDemand = 0.55 + 0.45 * (Clamp(demandRate / 70, 0, 4) ^ 1.3) + catecholamineDrive * 0.2 + (org.hypoxicDrive or 0) * hg.organism.CardiacDrive.hypoxiaDemand
	local volumeCompensatedCoronary = Clamp(coronaryPerfusion / math.max(bloodVolume, 0.1), 0, 1)
	cardiacSupply = Lerp(compensatedLossTolerance, cardiacSupply, hg.organism.GetLimitingReserve(oxygenation, volumeCompensatedCoronary))
	local coronaryReserveDrive = math.max(
		Clamp((activeCatecholamine - 0.5) / 2.5, 0, 1),
		Clamp((org.hypertension or 0) * 2, 0, 1)
	)
	local coronaryReserveAdequacy = Clamp((math.min(oxygenation, coronaryPerfusion, bloodVolume) - 0.7) / 0.3, 0, 1)
	cardiacSupply = cardiacSupply * (1 + 0.9 * coronaryReserveDrive * coronaryReserveAdequacy)
	cardiacSupply = cardiacSupply * (1 + (org.bleedVasoconstriction or 0) * hg.organism.BleedSurge.coronaryBoost)
	cardiacSupply = cardiacSupply * (2 - hg.organism.GetAdrenalineHypoxiaMul(org, "myocardialBoost"))
	local oxygenMismatch = Clamp((cardiacDemand - cardiacSupply) / math.max(cardiacDemand, 1), 0, 1)
	local myocardialTarget = Clamp(cardiacSupply / math.max(cardiacDemand, 1), 0, 1)
	local coronaryStarvation = org.heartstop and 0 or hg.organism.GetCoronaryStarvation(bloodNow, activeCatecholamine, org.heartbeat or 70)
	org.coronaryStarvation = coronaryStarvation
	myocardialTarget = myocardialTarget * (1 - coronaryStarvation * hg.organism.HemorrhageHeart.starvationOxygenCut)
	local starvationIschemia = coronaryStarvation * hg.organism.HemorrhageHeart.starvationIschemia
	if starvationIschemia > org.ischemia then
		org.ischemia = Approach(org.ischemia, starvationIschemia, timeValue * hg.organism.HemorrhageHeart.starvationIschemiaRate)
	end
	if org.heartstop and defibGrace then myocardialTarget = math.max(myocardialTarget, 0.25) end
	org.myocardialOxygen = Approach(org.myocardialOxygen or 1, myocardialTarget, timeValue / 8)
	local lowVolumeWork = Clamp((0.8 - bloodNow / math.max(org.maxblood or 5000, 1)) / 0.32, 0, 1)
		* Clamp(((org.heartbeat or 70) - 70) / 70, 0.25, 1)
	local cardiacWorkload = math.max(oxygenMismatch, lowVolumeWork)
	local cardiacRelief = math.max(cardiacSupply - cardiacDemand * 0.8, 0) * (1 - cardiacWorkload) ^ 4
	org.cardiacStressExposure = Clamp((org.cardiacStressExposure or 0) + timeValue * (oxygenMismatch ^ 2 / 85 + lowVolumeWork ^ 2 / 180 - cardiacRelief / 45), 0, 1)
	local strainRecovery = not org.heartstop and not org.fibrillation and (org.arrhythmia or 0) < 0.25
		and (org.myocardialOxygen or 1) > 0.7 and cardiacWorkload < 0.08 and (org.hypovolemicBradyStrain or 0) < 0.1
	org.heartStrain = Clamp((org.heartStrain or 0) + timeValue * (cardiacWorkload ^ 2 / 120 * hg.organism.TraitMul(org, "strain_gain", 1) - (strainRecovery and 1 / 90 or 0)), 0, 1)
	local pressureHypotensionTarget = Clamp(Remap(pressureTarget, 70, 30, 0, 1), 0, 1)
	local hypotensionTarget = pressureHypotensionTarget
	local hypotensionRate = highSpeedPressureShock > 0.25 and timeValue / 2.5 or timeValue / 8
	org.hypotension = Approach(org.hypotension or 0, hypotensionTarget, hypotensionRate)
	local arrhythmiaComplicationTarget = math.Clamp(rhythmInstability * (0.45 + (1 - pressureCirculation) * 0.55), 0, 1)
	local arrhythmiaComplication = Approach(
		org.arrhythmiaComplication or 0,
		arrhythmiaComplicationTarget,
		arrhythmiaComplicationTarget > (org.arrhythmiaComplication or 0) and timeValue / arrhythmiaComplicationTime or timeValue / 120
	)
	org.arrhythmiaComplication = arrhythmiaComplication
	local hypotensionSeverity = Clamp((org.hypotension - 0.35) / 0.65, 0, 1)
	local hypovolemicFailureDrive = getHypovolemicFailureDrive(bloodNow)
	local hypotensionExposureRate = math.max(hypotensionSeverity ^ 1.5 * oxygenMismatch, hypovolemicFailureDrive)
	if hypotensionExposureRate > 0 and not org.heartstop then
		org.hypotensionExposure = math.min((org.hypotensionExposure or 0) + timeValue * hypotensionExposureRate, hypotensionExposureTime)
	else
		org.hypotensionExposure = math.Approach(org.hypotensionExposure or 0, 0, timeValue)
	end
	local hypotensionInstability = Clamp(org.hypotensionExposure / hypotensionExposureTime, 0, 1)
	local volumeHypertension = naturallyHypertensive and 0.7 + hypervolemia * 0.3 or hypervolemia
	local hypertensionTarget = math.max(Clamp(Remap(circulation, 1.25, 1.68, 0, 1), 0, 1), volumeHypertension) * (1 - sedativePressureRelief)
	org.hypertension = Approach(org.hypertension or 0, hypertensionTarget, timeValue / (sedativePressureRelief > 0 and 8 or 20))
	hg.organism.UpdatePerfusion(owner, org, timeValue)
	updateStrokeRisk(org, timeValue)
	if hg.organism.UpdateVascularEvents then hg.organism.UpdateVascularEvents(owner, org, timeValue) end
	-- Normalized stroke volume separates a fast electrical rate from how much
	-- blood each effective beat is actually moving.
	local rateFactor = math.max((org.heartbeat or 0) / 70, 0.1)
	org.strokeVolume = Clamp((org.cardiacOutput or 0) / rateFactor, 0, 1.5)

	-- Epinephrine supports a functioning respiratory/circulatory system; it
	-- must not manufacture cardiac or oxygen recovery after breathing has failed.
	local epinephrineStabilizing = (org.epinephrineStabilizationUntil or 0) > CurTime()
		and org.oxygenIntakeAvailable == true and not org.heartstop
	if epinephrineStabilizing then
		local epiVolumeSupport = math.Clamp(bloodVolume, 0, 1)
		org.cardiacOutput = math.max(org.cardiacOutput or 0, 0.55 * epiVolumeSupport)
		org.strokeVolume = math.max(org.strokeVolume or 0, 0.55 * epiVolumeSupport)
		org.myocardialOxygen = math.max(org.myocardialOxygen or 0, 0.7 * epiVolumeSupport)
		org.hypotension = math.min(org.hypotension or 1, 1 - 0.55 * epiVolumeSupport)
		org.heartStrain = Approach(org.heartStrain or 0, 0, timeValue / 8)
		org.arrhythmia = Approach(org.arrhythmia or 0, 0, timeValue / 18)
	end

	org.fearadd = math.Clamp(org.fearadd, 0, 3)

	local perfusionPulse = org.pulse or 70
	local compensationRate = perfusionPulse < 70 and 70 + (70 - perfusionPulse) * 4 or perfusionPulse
	compensationRate = hg.organism.BluntCompensation(org, Lerp(bleedOwnership, math.Clamp(compensationRate, 45, 300), 70))
	local cardiacCompensationRate = 70 + 230 * Clamp(
		sympatheticCompensation * 0.58 + acuteHemorrhageStress * 0.55 + hypotensionInstability * 0.12,
		0, 1
	)
	cardiacCompensationRate = Lerp(bleedOwnership, cardiacCompensationRate, hg.organism.GetHemorrhageHeartRate(bloodNow))
	cardiacCompensationRate = hg.organism.BluntCompensation(org, math.max(cardiacCompensationRate + (tonumber(org.metabolicHeartRate) or 0), 70))
	org.compensationHeartRateTarget = cardiacCompensationRate
	local lowVolumeInfluence = 1 - preloadReserve
	if cardiacCompensationRate < compensationRate then
		compensationRate = Lerp(lowVolumeInfluence, compensationRate, cardiacCompensationRate)
	end

	local heartbeat = math.max(compensationRate, cardiacCompensationRate)

	local staminaMax = math.max(org.stamina.max or 180, 1)
	local stamina = math.Clamp(org.stamina[1] or staminaMax, 0, staminaMax)
	-- Exertion only elevates the heart rate once 50 stamina has actually been lost.
	local exertionK = org.analgesia < 1 and math.Clamp((staminaMax - 50 - stamina) / math.max(staminaMax - 50, 1), 0, 1) or 0
	local exertionHeartBoost = exertionK * 32
	local runnin_or_exhausted = org.analgesia < 1 and (org.stamina.sub > 0 or org.stamina[1] < (org.stamina.max * 0.66))
	org.heartbeat = math.Approach(org.heartbeat, math.max(heartbeat - 10, runnin_or_exhausted and ((1 - math.min(1, org.stamina[1] / (org.stamina.max * 1))) * 110 + 90) or 60), !runnin_or_exhausted and timeValue * 2 or timeValue * 15)
	
	heartbeat = heartbeat + (owner.hgHeartbeatAdd or 0) + (tonumber(org.drugHeartRate) or 0)
	local injuryRateMul = 1 - bleedOwnership * 0.5
	heartbeat = heartbeat + math.Clamp(rhythmShock - 20, 0, 40) * 0.6 * injuryRateMul
	heartbeat = heartbeat + (math.Clamp(rhythmPain, 40, 80) - 40) * 0.75 * injuryRateMul
	heartbeat = heartbeat + exertionHeartBoost
	heartbeat = math.max(heartbeat, hg.organism.BluntCompensation(org, hg.organism.GetExertionHeartRate(org)))
	local adrenalineHeartBoost = 4 * math.min(math.max(activeCatecholamine - 1.5, 0), 3)
	heartbeat = heartbeat + adrenalineHeartBoost * (1 - bleedOwnership)
	heartbeat = heartbeat + sympatheticCompensation * (10 + 30 * perfusionNeed) * (1 - bleedOwnership)
	heartbeat = heartbeat + myocardialTachycardia
	heartbeat = heartbeat - 40 * math.min(org.analgesia / 2.5, 1)
	heartbeat = heartbeat - 12 * Clamp(tonumber(org.streptokinase) or 0, 0, 2) + 35 * Clamp(tonumber(org.pulmonaryEmbolism) or 0, 0, 1)
	heartbeat = heartbeat + 100 * math.Clamp(math.Remap(org.temperature, 40, 42, 0, 1), 0, 1)
	heartbeat = heartbeat - hg.organism.GetColdRateSlowing(org)
	if bleedOwnership > 0 then
		local unaidedLimit = math.max(cardiacCompensationRate, hg.organism.HemorrhageHeart.unaidedRateLimit)
		heartbeat = Lerp(bleedOwnership, heartbeat, math.min(heartbeat, unaidedLimit))
			+ hg.organism.GetAdrenalineRatePush(bloodNow, activeCatecholamine) * bleedOwnership * hg.organism.GetCardiacReserveMul(org)
	end

	-- Neurologic injury, oxygen starvation, myocardial damage, and cold each
	-- suppress the sinus node differently. This creates bradycardia first, then
	-- pause/junctional and ventricular escape ranges instead of one universal
	-- flatline path.
	local cerebralSuppression = 0
	arterialO2 = math.min(tonumber(org.bloodO2Cap) or o2Value, org.oxygenIntakeAvailable == false and o2Value or math.huge)
	local hypoxiaSuppression = math.Clamp((16 - arterialO2) / 16, 0, 1)
	local cardiacSuppression = myocardialConductionFailure
	-- Compensation remains effective through mild cold. Below 34 C the sinus
	-- node and conduction system progressively lose responsiveness.
	local coldSuppression = math.Clamp((34 - (org.temperature or 36.7)) / 7, 0, 1)
	local hypovolemicGiveUp = Clamp((hypotensionInstability - 0.6) / 0.4, 0, 1) * Clamp(hypovolemicFailureDrive * 2, 0, 1)
	local hemorrhagicDecompensation = math.max(Clamp(org.cardiacStressExposure or 0, 0, 1),
		Clamp((0.3 - (org.myocardialOxygen or 1)) / 0.3, 0, 1) * hypotensionInstability,
		hypovolemicGiveUp)
	local zerlkersSuppression = math.Clamp(org.zerlkersOverdose or 0, 0, 1)
	local drugBradycardia = math.Clamp(((org.drugRespiratoryDepression or 0) - 0.12) / 0.88, 0, 1)
	local cervicalSuppression = math.max(org.cervicalParalysis and 0.58 or 0, math.Clamp(tonumber(org.spinalBradycardia) or 0, 0, 1))
	local bradycardiaSeverity = math.max(cerebralSuppression, hypoxiaSuppression, cardiacSuppression, coldSuppression, zerlkersSuppression, drugBradycardia * 0.9, cervicalSuppression)
	org.bradycardiaSeverity = bradycardiaSeverity
	org.drugBradycardia = drugBradycardia
	org.hemorrhagicDecompensation = hemorrhagicDecompensation

	local bradyTarget
	if bradycardiaSeverity >= 0.10 then
		local conductionLoss = Clamp((bradycardiaSeverity - 0.10) / 0.90, 0, 1)
		bradyTarget = 68 - 43 * conductionLoss ^ 0.8
		heartbeat = math.min(heartbeat, bradyTarget)
	end

	-- Viability limits the maximum rate the body can sustain, but compensation
	-- should still exist. Do not multiply BPM down into impossible states like
	-- 45 pulse / 15 heartbeat unless the heart has actually stopped.
	local survivalK = math.Clamp(k, 0, 1)
	local adrenalineRateTolerance = Clamp((activeCatecholamine - 0.5) / 3.5, 0, 1)
	local maxCompensatedRate = math.Clamp(150 + survivalK * 110 + hemorrhageCompensation * 60 - hypovolemicShock * 12 + adrenalineRateTolerance * 30, 110, terminalHeartRate)
	maxCompensatedRate = math.max(maxCompensatedRate, cardiacCompensationRate, hg.organism.GetExertionHeartRate(org))
	local preloadRateCeiling = cardiacCompensationRate + 35
	if preloadRateCeiling < maxCompensatedRate then
		maxCompensatedRate = Lerp(lowVolumeInfluence, maxCompensatedRate, preloadRateCeiling)
	end
	maxCompensatedRate = Lerp(bleedOwnership, maxCompensatedRate, terminalHeartRate)
	local adrenalineProtection = hg.organism.GetAdrenalineProtection(bloodNow, adrenalineRateTolerance)
	local rateRiskStart = hg.organism.HemorrhageHeart.rateRiskStart + adrenalineProtection * hg.organism.HemorrhageHeart.rateRiskAdrenaline
	if brain < 0.35 then
		maxCompensatedRate = math.min(maxCompensatedRate, 85)
	end
	maxCompensatedRate = Lerp(Clamp(heart / 0.35, 0, 1), math.min(maxCompensatedRate, 85), maxCompensatedRate)
	if org.heartstop then
		maxCompensatedRate = 0
	else
		local minPumpRate = perfusionPulse < 60 and 60 + (60 - perfusionPulse) * 0.4 or 45
		if bradyTarget and cardiacCompensationRate < terminalHeartRate - 20 then minPumpRate = math.min(minPumpRate, bradyTarget) end
		heartbeat = math.max(heartbeat, minPumpRate)
	end

	-- Hard physiological ceiling. Sustained rates above ~250 BPM are ventricular
	-- tachycardia/fibrillation; above ~300 the heart cannot fill and arrests.
	heartbeat = math.Clamp(heartbeat, 0, maxCompensatedRate)

	-- The cardiovascular response accelerates with blood loss. The old fixed
	-- 2.4 BPM/s rise lagged so far behind active bleeding that the target curve
	-- was never reached before pressure collapse.
	local compensationResponse = math.max(1 - preloadReserve, acuteHemorrhageStress)
	local riseRate = math.max(Lerp(bleedOwnership, Lerp(compensationResponse, 5, 35), hg.organism.HemorrhageHeart.riseRate), hg.organism.GetExertionRiseRate(org))
	org.heartbeat = math.Approach(org.heartbeat, heartbeat, heartbeat > org.heartbeat and timeValue * riseRate or timeValue * 4.5)
	org.heartbeat = math.Clamp(org.heartbeat, 0, terminalHeartRate)

	local tachycardiaK = Clamp(((org.heartbeat or 0) - 140) / 110, 0, 1)
	local rhythmRiskMul = math.Clamp(org.conditionResistanceMul or 1, 0.05, 1)
	local palpitationDrive = Clamp(math.max(
		sympatheticCompensation * 0.45,
		tachycardiaK * 0.8,
		oxygenMismatch * 0.65,
		(org.hypotension or 0) * 0.55,
		arrhythmia * 0.75,
		acuteHemorrhageStress * 0.9,
		(org.cardiacStressExposure or 0) * 0.75
	) - 0.2, 0, 1)
	palpitationDrive = palpitationDrive * rhythmRiskMul
	local correctingPalpitations = (org.palpitationTreatmentUntil or 0) > CurTime()
	if org.fibrillation or org.heartstop or correctingPalpitations then palpitationDrive = 0 end
	org.palpitations = Approach(palpitations, palpitationDrive, timeValue / (correctingPalpitations and 4 or palpitationDrive > palpitations and 6 or 14))
	palpitations = org.palpitations
	palpitationThreat = getPalpitationThreat(org, bloodNow, o2Value, rhythmShock)
	effectivePalpitations = palpitations * Lerp(palpitationThreat, 0.2, 1)
	-- Severe hemorrhage decompensates from the circulation it produces. The
	-- weaker of preload reserve and actual pump output owns the collapse curve,
	-- so volume is not counted again after cardiac output has already fallen.
	local cfg = hg.organism.config or {}
	local circulatoryReserve = math.Clamp(circulation, 0, 1)
	local rhythmViability = Clamp(circulatoryReserve / 0.3, 0, 1)
	local hemorrhageO2Transport = circulatoryReserve
	local electricalFlowFailure = math.Clamp((0.62 - circulatoryReserve) / 0.62, 0, 1)
	local electricalO2Failure = math.Clamp((0.58 - hemorrhageO2Transport) / 0.58, 0, 1)
	local myocardialFailure = math.Clamp((0.45 - (org.myocardialOxygen or 1)) / 0.45, 0, 1)
	local bloodOnlyElectricalFailure = math.max(electricalO2Failure, myocardialFailure) * hemorrhageDanger
	local hemorrhageElectricalInstability = math.max(electricalFlowFailure * hemorrhageDanger, bloodOnlyElectricalFailure)
	org.hemorrhageElectricalInstability = hemorrhageElectricalInstability
	local criticalReserve = cfg.CRITICAL_CIRCULATION_RESERVE or 0.31
	local criticalRange = math.max(cfg.CRITICAL_CIRCULATION_RANGE or 0.10, 0.01)
	local criticalHemorrhageDepth = math.Clamp((criticalReserve - circulatoryReserve) / criticalRange, 0, 1)
	local terminalReserve = math.Clamp(cfg.TERMINAL_CIRCULATION_RESERVE or 0.035, 0, 0.25)
	local terminalOutput = math.Clamp(cfg.TERMINAL_CARDIAC_OUTPUT or 0.04, 0, 0.25)
	local terminalCirculatoryFailure = (bloodNow <= (hg.organism.BLEEDOUT_DEATH_BLOOD or 2000)
		or circulatoryReserve <= terminalReserve and math.Clamp(circulation, 0, 1) <= terminalOutput)
		and not (dihSupport or defibGrace or cprSupport)
	org.terminalCirculatoryFailure = terminalCirculatoryFailure
	org.hemorrhagicCollapseExposure = math.Approach(
		org.hemorrhagicCollapseExposure or 0,
		criticalHemorrhageDepth,
		timeValue / (criticalHemorrhageDepth > (org.hemorrhagicCollapseExposure or 0) and 8 or 12)
	)


	-- Blood loss raises the compensation target continuously, but volume does not
	-- flip the heart into an arrest state at an arbitrary threshold.
	local restartCirculationActive = (org.cardiacRestartUntil or 0) > CurTime()

	-- Mild hypothermia produces a slow but organized sinus rhythm. Below 32 C,
	-- conduction becomes electrically unstable; atrial fibrillation and ectopy
	-- can appear before deep hypothermia makes ventricular fibrillation likely.
	-- Keep VF as a no-output electrical arrest rather than a fast effective pulse.
	local hypothermicArrhythmia = organSystemsEnabled and (org.temperature or 36.7) <= hg.organism.GetColdArrhythmiaTemp(org)
	local hypothermiaInstability = math.Clamp((hg.organism.GetColdArrhythmiaTemp(org) - (org.temperature or 36.7)) / 4, 0, 1)
	if not hypothermicArrhythmia then
		org.unstableRhythm = nil
		if org.terminalRhythm ~= "terminal_tachycardia" then org.terminalRhythm = nil end
	elseif not org.heartstop and (org.nextColdRhythmRoll or 0) <= CurTime() then
		local roll = math.Rand(0, 1)
		-- Isolated hypothermia deteriorates less abruptly than hemorrhagic
		-- collapse. Let mild/severe cold show ectopy or AF first; VF becomes a
		-- real but still uncommon event below 30 C.
		org.nextColdRhythmRoll = CurTime() + 6
		local deepCold = math.Clamp((hg.organism.GetColdVFTemp(org) - (org.temperature or 36.7)) / 2, 0, 1)
		if roll < deepCold * 0.08 * rhythmRiskMul then
			-- Deep cold may destabilize into VF, but temperature itself does not
			-- directly flip the heartstop flag. VF and/or the resulting failure of
			-- cardiac output are what progress the organism into arrest.
			hg.organism.StartFibrillation(org)
			org.terminalRhythm = "ventricular_fibrillation"
		elseif roll < (0.03 + hypothermiaInstability * 0.16) * rhythmRiskMul then
			org.unstableRhythm = "atrial_fibrillation"
		elseif roll < (0.15 + hypothermiaInstability * 0.24) * rhythmRiskMul then
			org.unstableRhythm = "ventricular_ectopy"
		else
			org.unstableRhythm = nil
		end
	end

	if org.heartbeat > rateRiskStart and k < 0.75 then
		org._tachycardiaSince = org._tachycardiaSince or CurTime()
	else
		org._tachycardiaSince = nil
	end

	if organSystemsEnabled and not org.heartstop and (not org._heart_rate_check_time or CurTime() > org._heart_rate_check_time) then
		org._heart_rate_check_time = CurTime() + 1

		local hb = org.heartbeat
		local chance = 0
		local sustainedTachy = org._tachycardiaSince and org._tachycardiaSince + 3 < CurTime()
		local highTachyK = math.Clamp((hb - rateRiskStart) / math.max(hg.organism.HemorrhageHeart.guaranteedStopRate - rateRiskStart, 1), 0, 1)
		if highTachyK > 0 then
			chance = (hg.organism.HemorrhageHeart.rateRiskBase + highTachyK * hg.organism.HemorrhageHeart.rateRiskGain) * bleedOwnership
		end
		if effectivePalpitations > 0.05 and highTachyK > 0 then
			chance = math.max(chance, highTachyK * effectivePalpitations * 0.032)
		end
		chance = math.max(chance, highTachyK * hemorrhageDanger * 0.025)
		if sustainedTachy then chance = math.max(chance, highTachyK * oxygenMismatch * 0.06) end
		chance = chance * (1 - adrenalineProtection * hg.organism.AdrenalineRhythm.fibrillationRiskCut)
		chance = chance * (1 + hg.organism.GetColdFragility(org) * 3) + hg.organism.GetColdFragility(org) ^ 2 * hemorrhageDanger * 0.03
		chance = (chance * (1 + (org.despairHeart or 0) * 2) + (org.despairHeart or 0) * hemorrhageDanger * 0.01) * rhythmRiskMul

		if chance > 0 and math.random() < chance then
			hg.organism.StartFibrillation(org)
			org.terminalRhythm = hb >= 220 and "terminal_tachycardia" or "ventricular_fibrillation"
		elseif effectivePalpitations > 0.35
			and math.random() < (effectivePalpitations - 0.35) ^ 2 * 0.04 * rhythmViability * rhythmRiskMul * (1 + (org.despairHeart or 0) * 2) then
			hg.organism.StartFibrillation(org)
		end
	end

	if not org.heartstop then
		-- A compensating heartbeat can only modestly support perfusion. It must
		-- not make a weak pulse look normal simply because the heart is racing.
		local heartbeatNow = org.heartbeat or 70
		local pumpRateK = math.Clamp(heartbeatNow / 70, 0.25, 2.4)
		local fillingK = (1 - math.Clamp((heartbeatNow - 185) / 85, 0, 0.55)) * (1 - effectivePalpitations * 0.2)
		local maxPumpSupport = 1.1 - math.Clamp((heartbeatNow - 100) / 200, 0, 0.35)
		local pumpSupport = math.Clamp(pumpRateK * fillingK, 0.25, maxPumpSupport)
		local supportedPulse = math.Clamp(pulse * pumpSupport, 0, bloodNow < normalBloodVolume and hemorrhagePulseCeiling or 200)
		if supportedPulse > org.pulse then
			org.pulse = math.Approach(org.pulse, supportedPulse, timeValue * 8)
		end
	end
	
	heartbeat = heartbeat + math.max((org.hypotension or 0) - pressureHypotensionTarget, 0) * 55
	heartbeat = heartbeat - (org.myocardialOxygen and (1 - org.myocardialOxygen) or 0) * 35
	if (org.arrhythmia or 0) > 0.05 and not org.fibrillation then heartbeat = heartbeat + math.Rand(-70, 90) * org.arrhythmia end
	if org.seizureActive and not org.fibrillation then heartbeat = heartbeat + 45 end
	if org.fibrillation then heartbeat = math.Rand(180, 360) end
	if bradyTarget and not org.fibrillation then
		heartbeat = math.min(heartbeat, bradyTarget)
	elseif not org.fibrillation then
		heartbeat = math.max(heartbeat, math.min(cardiacCompensationRate - hg.organism.GetColdRateSlowing(org), maxCompensatedRate))
	end
	if not org.fibrillation then heartbeat = heartbeat * (1 - (org.despairHeart or 0) * 0.3) end

	org.heartbeat = math.Approach(org.heartbeat, heartbeat, heartbeat > org.heartbeat and timeValue * 5 or timeValue * 3)
	org.heartbeat = math.Clamp(org.heartbeat, 0, terminalHeartRate)
	
	local s = rhythmState
	s.organSystemsEnabled = organSystemsEnabled
	s.o2Value = o2Value
	s.bloodNow = bloodNow
	s.normalBloodVolume = normalBloodVolume
	s.cfg = cfg
	s.myocardialInstability = myocardialInstability
	s.internalBleedComplication = internalBleedComplication
	s.hemorrhageRhythmStress = hemorrhageRhythmStress
	s.hemorrhageElectricalInstability = hemorrhageElectricalInstability
	s.hypothermiaInstability = hypothermiaInstability
	s.hypotensionInstability = hypotensionInstability
	s.rhythmShock = rhythmShock
	s.rhythmPain = rhythmPain
	s.rhythmViability = rhythmViability
	s.rhythmRiskMul = rhythmRiskMul
	s.restartCirculationActive = restartCirculationActive
	s.rhythmInstability = rhythmInstability
	s.arrhythmiaComplication = arrhythmiaComplication
	s.adrenalineRateTolerance = adrenalineRateTolerance
	s.adrenalineProtection = adrenalineProtection
	s.hypertensiveEmergency = hypertensiveEmergency
	s.cardiacWorkload = cardiacWorkload
	s.criticalHemorrhageDepth = criticalHemorrhageDepth
	s.terminalCirculatoryFailure = terminalCirculatoryFailure
	hg.organism.UpdateCardiacRhythm(owner, org, timeValue, s)
end

--if org.heartstop then org.needotrub = true end --не совсем...
util.AddNetworkString("pulse")
function hg.organism.Pulse(owner, org, timeValue)
	local stamina = org.stamina
	if IsValid(owner) and owner.HasTrait and owner:HasTrait("gurajchaka_child") and not org.heartstop then
		org.pulse = 70
		org.heartbeat = 70
		org.bloodPressure = 82
		org.hypotension = math.min(org.hypotension or 0, 0.1)
	end
	hg.organism.EnforceBloodCirculationLimit(org)
	if org.o2[1] > 1 and org.alive and org.heart < 1 and org.brain < 0.6 then
		--org.brain = max(org.brain - timeValue / 30, 0) --regen
	end--brain damage is usually permanent

	if owner:IsPlayer() and owner:Alive() then
		net.Start("pulse")
		net.Send(owner)
	end
end
