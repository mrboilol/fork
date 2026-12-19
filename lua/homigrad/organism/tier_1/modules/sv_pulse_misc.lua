local max = math.max
local Clamp = math.Clamp

local ADRENALINE_OVERDOSE_START = 4
local ADRENALINE_DIZZY_START = 3.5
local ADRENALINE_SLIGHT_DIZZY = 0.3
local OVERLOAD_ADRENALINE_START = 3.5
local OVERLOAD_PANIC_START = 0.65
local OVERLOAD_BUILD_TIME = 45
local OVERLOAD_RECOVERY_TIME = 15
local OVERLOAD_SHOCK_PEAK = 105
local OVERLOAD_FIGHT_MUL = 0.5
local OVERLOAD_SEIZURE_CHANCE = 0.35
local OVERLOAD_SUSTAIN = {start = 40, ramp = 40, floor = 0.4, panicStart = 0.35}
local SYNCOPE_FIGHT_MUL = 0.5

local ENCLOSURE_SAMPLE_INTERVAL = 2
local ENCLOSURE_TRACE_LEN = 32768
local ENCLOSURE_ROCK_FULL = 768
local ALTITUDE_COLD_START = 400
local ALTITUDE_HEIGHT_COLD = 0.008
local ALTITUDE_HEIGHT_COLD_MAX = 24
local ALTITUDE_DEPTH_COLD = 0.003
local ALTITUDE_DEPTH_COLD_MAX = 6
local enclosureUp =Vector(0, 0, ENCLOSURE_TRACE_LEN)
local enclosureTrace = {mask = MASK_SOLID_BRUSHONLY}

local function measureOverheadRock(start)
	local rock, enclosed = 0, false
	for _ = 1, 6 do
		enclosureTrace.start = start
		enclosureTrace.endpos = start + enclosureUp
		local tr = util.TraceLine(enclosureTrace)
		if not tr.Hit or tr.HitSky then return rock, enclosed end
		enclosed = true
		local entry = tr.HitPos + vector_up
		enclosureTrace.start = entry
		enclosureTrace.endpos = entry + enclosureUp
		local inside = util.TraceLine(enclosureTrace)
		if inside.AllSolid then return ENCLOSURE_ROCK_FULL, true end
		if not inside.StartSolid then return rock, true end
		local thickness = inside.FractionLeftSolid * ENCLOSURE_TRACE_LEN
		rock = rock + thickness + 1
		if rock >= ENCLOSURE_ROCK_FULL then return rock, true end
		start = entry + vector_up * (thickness + 1)
	end
	return rock, enclosed
end

local function getShelterRock(ent)
	local now = CurTime()
	if (ent.hgShelterNext or 0) > now then return ent.hgShelterRock end
	ent.hgShelterNext = now + ENCLOSURE_SAMPLE_INTERVAL

	local rock, enclosed = measureOverheadRock(ent:WorldSpaceCenter())
	ent.hgShelterRock = enclosed and Clamp(rock / ENCLOSURE_ROCK_FULL, 0, 1) or nil

	return ent.hgShelterRock
end

local hypertensionCrisisThoughts = {
	"My vision keeps swimming in and out...",
	"I'm going to black out if this keeps up...",
	"My head is pounding so hard I can't think...",
}

function hg.organism.UpdateCirculatoryEffects(owner, org, timeValue, o2Value, arrhythmiaComplication)
	local totalAdrenaline = (org.adrenaline or 0) + (org.noradrenaline or 0)
	local starvation = org.coronaryStarvation or 0
	local adrenalineStabilizer = totalAdrenaline > 0.8 and starvation < 0.15
	local starvationIschemia = starvation * hg.organism.HemorrhageHeart.starvationIschemia

	local hasAntiIschemia = (org.tranexamic_acid or 0) > 0 or (org.thiamine or 0) > 0

	if org.ischemia > 0 then
		if org.ischemia > 1 and not adrenalineStabilizer and not hasAntiIschemia then
			local ischemiaK = math.Clamp((org.ischemia - 1) / 5, 0, 1)
			local damage = timeValue * ischemiaK * 0.007
			org.brain = math.min(org.brain + damage * 0.2, 1)
			org.heart = math.min(org.heart + damage, 1)
			org.liver = math.min(org.liver + damage * 0.5, 1)
			org.gut = math.min(org.gut + damage * 0.3, 1)
		end

		local decayRate = (adrenalineStabilizer or hasAntiIschemia) and timeValue / 4 or timeValue / 10
		decayRate = decayRate * (1 - math.Clamp(arrhythmiaComplication * 0.9, 0, 0.9))
		org.ischemia = math.max(org.ischemia - decayRate, math.min(org.ischemia, starvationIschemia))
	end

	if org.hypotension > 0.55 then
		local disorientK = math.Clamp((org.hypotension - 0.55) / 0.35, 0, 1)
		org.disorientation = math.max(org.disorientation, 0.25 + disorientK * 1.25)
	end

	if org.hypotension > 0.64 then
		local shockK = math.Clamp((org.hypotension - 0.64) / 0.36, 0, 1)
		org.shock = math.Approach(org.shock, math.max(org.shock, shockK * 20), timeValue * (0.5 + shockK * 1.5))
	end

	if org.hypotension > 0.5 and o2Value <= 15 then
		local lowK = math.Clamp((org.hypotension - 0.35) / 0.5, 0, 1)
		org.consciousness = math.Approach(org.consciousness, 0.75, timeValue * (0.08 + lowK * 0.11))
	end

	local panicLoad = org.panicattackActive and Clamp(((org.panicattack or 0) - 0.35) / 0.65, 0, 1) or 0
	org.hypertensionPanicLoad = math.max(math.Approach(org.hypertensionPanicLoad or 0, 0, timeValue / 120), panicLoad)

	local adrenaline = org.adrenaline or 0
	local naturallyHypertensive = IsValid(owner) and owner.HasTrait and owner:HasTrait("naturally_hypertensive")
	local volumePressure = max(org.hypervolemia or 0, naturallyHypertensive and 0.7 or 0)
	local adrenalineOnlyPressure = volumePressure < 0.35 and adrenaline > 0.5 and adrenaline < ADRENALINE_OVERDOSE_START
	local adrenalinePressureK = adrenalineOnlyPressure and Clamp((adrenaline - ADRENALINE_DIZZY_START) / (ADRENALINE_OVERDOSE_START - ADRENALINE_DIZZY_START), 0, 1) or 1

	local crisisK = Clamp(((org.hypertension or 0) - 0.35) / 0.65, 0, 1) * adrenalinePressureK
	if crisisK > 0 and not org.otrub then
		org.hypertensionCrisis = math.min((org.hypertensionCrisis or 0) + timeValue * crisisK * (1 + org.hypertensionPanicLoad * 3) / 240, 1)
	else
		org.hypertensionCrisis = math.max((org.hypertensionCrisis or 0) - timeValue / 90, 0)
	end
	local crisis = org.hypertensionCrisis

	if org.hypertension > 0 then
		if adrenalineOnlyPressure then
			org.disorientation = math.max(org.disorientation, adrenalinePressureK * ADRENALINE_SLIGHT_DIZZY)
		else
			local highK = math.Clamp(org.hypertension * 1.27, 0, 1)
			local adrenalineMitigation = math.Clamp(org.adrenaline / 3, 0, 1) * 0.25
			local effectiveHighK = highK * (1 - adrenalineMitigation)
			org.disorientation = math.max(org.disorientation, 0.4 + effectiveHighK * 1.9 + crisis * 0.6)
		end
	end

	if adrenaline >= ADRENALINE_OVERDOSE_START and not org.otrub then
		local overdoseK = Clamp(adrenaline - ADRENALINE_OVERDOSE_START, 0, 1)
		org.disorientation = math.max(org.disorientation, 0.35 + overdoseK * 0.65)
	end

	local panicK = org.panicattackActive and Clamp(((org.panicattack or 0) - OVERLOAD_PANIC_START) / (1 - OVERLOAD_PANIC_START), 0, 1) or 0
	local adrenalineK = Clamp((adrenaline - OVERLOAD_ADRENALINE_START) / (ADRENALINE_OVERDOSE_START - OVERLOAD_ADRENALINE_START), 0, 1)
	local fightingBack = org.panicattackActive and org.panicMode == "fight"
	org.panicActiveTime = (org.panicattackActive and not org.otrub) and (org.panicActiveTime or 0) + timeValue or math.max((org.panicActiveTime or 0) - timeValue * 2, 0)
	local sustainK = org.panicattackActive and Clamp((org.panicActiveTime - OVERLOAD_SUSTAIN.start) / OVERLOAD_SUSTAIN.ramp, 0, 1) * Lerp(Clamp(((org.panicattack or 0) - OVERLOAD_SUSTAIN.panicStart) / (1 - OVERLOAD_SUSTAIN.panicStart), 0, 1), OVERLOAD_SUSTAIN.floor, 1) or 0
	local overloadDrive = math.max(panicK * adrenalineK, sustainK) * (fightingBack and OVERLOAD_FIGHT_MUL or 1)
	local overload = org.panicOverload or 0
	if org.otrub then
		org.panicActiveTime = 0
		if overload > 0.5 or org.panicOverloadPending then
			if math.Rand(0, 1) < OVERLOAD_SEIZURE_CHANCE then hg.organism.AddSeizure(org, 1) end
			org.panicattackadd = math.min(org.panicattackadd or 0, 0.25)
			org.panicattack = math.min(org.panicattack or 0, 0.4)
			org.adrenalineAdd = math.min(org.adrenalineAdd or 0, 0)
		end
		org.panicOverloadPending = false
		overload = 0
	elseif overloadDrive > 0 then
		overload = math.min(overload + timeValue * overloadDrive / OVERLOAD_BUILD_TIME, 1)
	else
		overload = math.max(overload - timeValue / OVERLOAD_RECOVERY_TIME, 0)
	end
	org.panicOverload = overload
	if overload > 0.5 then org.panicOverloadPending = true end

	if overload > 0 and not org.otrub then
		org.shock = math.max(org.shock, overload * overload * OVERLOAD_SHOCK_PEAK)
		if overload >= 1 then
			org.needotrub = true
			org.consciousness = math.min(org.consciousness or 1, 0.04)
		end
	end

	if crisis > 0.3 then
		org.consciousness = math.min(org.consciousness, Lerp((crisis - 0.3) / 0.7, 1, 0.2))
		if org.isPly and not org.otrub then
			org.owner:Notify(hypertensionCrisisThoughts[math.random(#hypertensionCrisisThoughts)], 30, "hypertension_crisis", 0, nil, Color(230, 150, 150))
		end
	end

	if not adrenalineOnlyPressure and (org.hypertension or 0) > 0.4 and not org.otrub and (org.nextHypertensionSyncopeRoll or 0) <= CurTime() then
		org.nextHypertensionSyncopeRoll = CurTime() + 5
		if math.Rand(0, 1) < ((org.hypertension - 0.4) * 0.025 + crisis * 0.04) * (fightingBack and SYNCOPE_FIGHT_MUL or 1) then
			org.consciousness = math.min(org.consciousness or 1, 0.2)
			org.needotrub = true
		end
	end

	if crisis > 0.5 and org.otrub and not org.seizureActive and (org.nextHypertensionSeizureRoll or 0) <= CurTime() then
		org.nextHypertensionSeizureRoll = CurTime() + 5
		if math.Rand(0, 1) < (crisis - 0.5) * 0.12 then hg.organism.AddSeizure(org, 1) end
	end

	hg.organism.UpdateFear(owner, org, timeValue)
end

function hg.organism.UpdateFear(owner, org, timeValue)
	local fearless = IsValid(owner) and owner.HasTrait and owner:HasTrait("gurajchaka_child")
	if fearless then
		org.fear = 0
		org.fearadd = 0
		return
	end

	org.fear = math.Approach(org.fear, (org.otrub and 0 or (org.fearadd > 0 and 1 or -1)), org.otrub and timeValue * 0.5 or (org.fearadd > 0 and (org.fear < 0 and timeValue * 5 * org.fearadd or timeValue / 5 * org.fearadd) or (org.fear <= 0 and timeValue / 240 or timeValue / 50)))
	-- less time to start fearing, more time to become calm again
	-- if no fear, in 3 minutes become slightly talkative, so would say random phrases to calm themselves in a current situation
	local gainfear = hg.organism.should_gain_fear(org)
	org.fearadd = math.Approach(org.fearadd, 0, gainfear and timeValue or timeValue / 4.9) -- 15 seconds to stop fearing something and start to calm down
	local fearGainRate = gainfear and timeValue / 5 or 0
	org.fearadd = math.Approach(org.fearadd, 1, fearGainRate)
end

local BLOOD_COLD = {start = 4000, full = 2000, drop = 5.7, perSecond = 0.015, clothingFull = 0.5, classFull = 25, warmRange = 6, heartHeatFade = 4}
local HYPERTHERMIA = {gain = 0.012, shed = 0.012, shelterShed = 0.025, waterShed = 0.08, waterCooling = 2, clothingShield = 0.6}
local FIRE_TEMPERATURE = 43
local FIRE_HEAT_PER_SECOND = 0.25
local NORMAL_TEMPERATURE = 36.7
local WEATHER = {default = 22, bodySafe = 37.8, heatPerDegree = 0.15, heatMax = 4, windCover = 4, waterPenalty = 6}
local SHELTER = {temp = 22, blend = 0.75, rockDrop = 3}
local COLD_CURVE = {
	{ambient = -40, body = 20, cool = 0.07, drain = 5},
	{ambient = -17.8, body = 22, cool = 0.035, drain = 3},
	{ambient = 4.4, body = 29, cool = 0.008, drain = 1},
	{ambient = 10, body = 33.5, cool = 0.004, drain = 0.7},
	{ambient = 18.3, body = 35.4, cool = 0.0025, drain = 0.4},
	{ambient = 21, body = NORMAL_TEMPERATURE, cool = 0.002, drain = 0.25},
}
local COMFORT_AMBIENT = COLD_CURVE[#COLD_CURVE].ambient
local HEAT_BUFFER = {max = 180, gain = 2, fireGain = 6, waterDrainMul = 2}
local REWARM = {perSecond = 0.025, insulationGain = 1, warmGain = 1, warmRange = 16}
local BODY_WARMTH = {heart = 3, demand = 4, demandMax = 5, shiver = 2, starve = 4}
local CLASS_WARMTH = {Gordon = 45, furry = 35, Combine = 35, Metrocop = 25}
local CLASS_GEAR = {Gordon = 1, Combine = 0.9, nationalguard = 0.7, Metrocop = 0.6}
local EXERTION_HEAT = {rise = 2.4, gearRise = 1.4, riseMax = 3.5, rate = 0.002, ratePerWork = 0.008, gearRate = 0.8, gearMax = 1.6}
local SWEAT = {start = 37, range = 1.2, workDrive = 0.6, gearDrive = 0.5, dryStart = 40, dryMin = 0.2, up = 0.05, down = 0.015, evaporation = 0.45, gearBlock = 0.6, shed = 0.015, gearShedLoss = 0.5}

local function getWeatherTemperature()
	if not (StormFox2 and StormFox2.Loaded and StormFox2.Setting.SFEnabled()) then return end

	return StormFox2.Temperature.Get()
end

local FIRE_WARMTH = {
	radius = 450,
	interval = 1,
	proximityGain = 2,
	baseStrength = 0.45,
	strengthGain = 2,
	coverGain = 1.5,
	ambient = 28,
	heatPerSecond = 0.12,
}
local CLOTHING = {degrees = 24, wetKeep = 0.3, coolSlow = 0.4}
local FIRE_CLASSES = {vfire = true, entityflame = true}

local function getFireWarmth(ent)
	local now = CurTime()
	if (ent.hgFireWarmthNext or 0) > now then return ent.hgFireWarmth or 0 end
	ent.hgFireWarmthNext = now + FIRE_WARMTH.interval

	local pos = ent:WorldSpaceCenter()
	local best = 0
	for _, fire in ipairs(ents.FindInSphere(pos, FIRE_WARMTH.radius)) do
		if not FIRE_CLASSES[fire:GetClass()] or fire:GetParent() == ent then continue end
		local proximity = Clamp((1 - pos:Distance(fire:GetPos()) / FIRE_WARMTH.radius) * FIRE_WARMTH.proximityGain, 0, 1)
		local life = (fire.life or 0) / (vFireMaxLife or 1)
		local strength = Clamp(FIRE_WARMTH.baseStrength + life * FIRE_WARMTH.strengthGain, 0, 1)
		best = max(best, proximity * strength)
	end
	ent.hgFireWarmth = best

	return best
end

local function isBurning(owner)
	if not IsValid(owner) then return false end
	if owner:IsOnFire() then return true end
	local character = hg.GetCurrentCharacter(owner)

	return IsValid(character) and character:IsOnFire()
end

local function sampleColdCurve(ambient)
	local low = COLD_CURVE[1]
	if ambient <= low.ambient then return low.body, low.cool, low.drain end

	for i = 2, #COLD_CURVE do
		local high = COLD_CURVE[i]
		if ambient <= high.ambient then
			local k = (ambient - low.ambient) / (high.ambient - low.ambient)
			return Lerp(k, low.body, high.body), Lerp(k, low.cool, high.cool), Lerp(k, low.drain, high.drain)
		end
		low = high
	end

	return low.body, low.cool, low.drain
end

local function getClassWarmth(owner)
	local class = owner.PlayerClassName
	if class == "Gordon" and not (owner.GetNetVar and owner:GetNetVar("HEVSuit")) then return 0 end

	return CLASS_WARMTH[class] or 0
end

local function getClassGear(owner)
	local class = owner.PlayerClassName
	if class == "Gordon" and not (owner.GetNetVar and owner:GetNetVar("HEVSuit")) then return 0 end

	return CLASS_GEAR[class] or 0
end

local function getExposure(owner, character, insulation)
	local weather = getWeatherTemperature()
	local ambient = weather or WEATHER.default
	local seaLevelSet = ZCityWind and ZCityWind.Config and (ZCityWind.Config.MapSeaLevelZ or 0) ~= 0
	local altitude = seaLevelSet and ZCityWind.GetGameplayAltitude and ZCityWind.GetGameplayAltitude(owner:GetPos().z) or 0
	local rock = getShelterRock(character)
	local inWind = false
	if rock then
		local depthCold = Clamp(-altitude * ALTITUDE_DEPTH_COLD, 0, ALTITUDE_DEPTH_COLD_MAX)
		local shelterTemp = SHELTER.temp - rock * SHELTER.rockDrop - depthCold
		ambient = max(ambient, Lerp(SHELTER.blend, ambient, shelterTemp))
	else
		ambient = ambient - Clamp((altitude - ALTITUDE_COLD_START) * ALTITUDE_HEIGHT_COLD, 0, ALTITUDE_HEIGHT_COLD_MAX)
		inWind = weather ~= nil and StormFox2.Wind.IsEntityInWind(character)
		if weather and not inWind then ambient = ambient + WEATHER.windCover end
	end

	local submerged = character:WaterLevel() >= 2
	if submerged and weather then ambient = math.min(ambient, weather - WEATHER.waterPenalty) end

	local fireWarmth = submerged and 0 or getFireWarmth(character)
	local fireCover = math.min(fireWarmth * FIRE_WARMTH.coverGain, 1)
	ambient = Lerp(fireCover, ambient, max(ambient, FIRE_WARMTH.ambient))
	ambient = ambient + insulation * CLOTHING.degrees * (submerged and CLOTHING.wetKeep or 1) + getClassWarmth(owner)

	local outdoorHeat = 0
	if inWind and not submerged then
		outdoorHeat = Clamp((weather - WEATHER.bodySafe) * WEATHER.heatPerDegree, 0, WEATHER.heatMax)
			* (1 - insulation * HYPERTHERMIA.clothingShield)
	end

	return ambient, fireWarmth, submerged, outdoorHeat, rock ~= nil
end

function hg.organism.UpdateBodyTemperature(owner, org, timeValue)
	local heartbeat = org.heartstop and 0 or (tonumber(org.heartbeat) or 70)
	local bloodLoss = org.heartstop and 1 or Clamp((BLOOD_COLD.start - (tonumber(org.blood) or 5000)) / (BLOOD_COLD.start - BLOOD_COLD.full), 0, 1)
	local insulation = IsValid(owner) and hg.GetClothingInsulation and hg.GetClothingInsulation(owner) or 0
	local temperature = tonumber(org.temperature) or NORMAL_TEMPERATURE
	local fever = tonumber(org.fever) or 0
	local work = hg.organism.GetExertionWork(org)
	local thermalHeartRate = (tonumber(org.feverHeartRate) or 0) + 100 * Clamp((temperature - 40) / 2, 0, 1)
		+ max(hg.organism.GetExertionHeartRate(org) - hg.organism.CardiacDrive.exertionRestRate, 0)
	local heartHeat = Clamp((heartbeat - thermalHeartRate - 100) / 80, 0, 1) * Clamp(1 - bloodLoss * BLOOD_COLD.heartHeatFade, 0, 1)
	local shiver = org.otrub and 0 or Clamp((35.5 - temperature) / 2.5, 0, 1) * (1 - Clamp((32 - temperature) / 4, 0, 1))
	local fuel = Clamp(tonumber(org.metabolicFuel) or 1, 0, 1)
	local demand = tonumber(org.metabolicDemand) or 1
	local heat = (0.3 + heartHeat * 1.5 + Clamp((demand - 1) * 1.5, 0, 2) + shiver * 1.2 + max(fever, 0) * 0.5) * fuel
	org.heatProduction = heat
	org.shivering = shiver

	local ambient, fireWarmth, submerged, outdoorHeat, indoors = COMFORT_AMBIENT, 0, false, 0, false
	local gear = 0
	if IsValid(owner) then
		local character = hg.GetCurrentCharacter(owner)
		if not IsValid(character) then character = owner end
		ambient, fireWarmth, submerged, outdoorHeat, indoors = getExposure(owner, character, insulation)
		gear = Clamp(insulation + getClassGear(owner), 0, EXERTION_HEAT.gearMax)
	end

	local sweatTarget = 0
	if org.alive ~= false and not org.heartstop then
		local hydrationK = Clamp((tonumber(org.hydration) or 100) / SWEAT.dryStart, SWEAT.dryMin, 1)
		sweatTarget = Clamp(max((temperature - SWEAT.start) / SWEAT.range, work * SWEAT.workDrive) * (1 + gear * SWEAT.gearDrive), 0, 1) * hydrationK
	end
	local sweat = tonumber(org.sweat) or 0
	sweat = math.Approach(sweat, sweatTarget, timeValue * (sweatTarget > sweat and SWEAT.up or SWEAT.down))
	org.sweat = sweat
	local evaporation = submerged and 0 or sweat * SWEAT.evaporation * (1 - math.min(gear, 1) * SWEAT.gearBlock)
	local exertionRise = math.min(work * EXERTION_HEAT.rise * (1 + gear * EXERTION_HEAT.gearRise) * (1 - evaporation), EXERTION_HEAT.riseMax)
	org.exertionHeat = exertionRise
	ambient = ambient + heartHeat * BODY_WARMTH.heart + Clamp((demand - 1) * BODY_WARMTH.demand, 0, BODY_WARMTH.demandMax)
		+ shiver * BODY_WARMTH.shiver - (1 - fuel) * BODY_WARMTH.starve

	local shield = math.min(fireWarmth * FIRE_WARMTH.coverGain, 1)
	if not org.heartstop then
		local warmDay = Clamp(((getWeatherTemperature() or WEATHER.default) - WEATHER.default) / BLOOD_COLD.warmRange, 0, 1)
		local classCover = IsValid(owner) and Clamp(getClassWarmth(owner) / BLOOD_COLD.classFull, 0, 1) or 0
		shield = max(shield, indoors and 1 or 0, Clamp(insulation / BLOOD_COLD.clothingFull, 0, 1), warmDay, classCover)
	end
	local circulationDrop = bloodLoss * BLOOD_COLD.drop * (1 - shield)
	local chilled = ambient < COMFORT_AMBIENT
	local coldTarget, coolPerSecond, bufferDrain = sampleColdCurve(ambient)
	local needed_temp = math.min(NORMAL_TEMPERATURE - circulationDrop, org.lowBloodTemperatureTarget or NORMAL_TEMPERATURE)
		+ (fever + heartHeat * 0.8) * fuel + outdoorHeat + exertionRise
	if chilled then needed_temp = math.min(needed_temp, coldTarget + fever * fuel) end
	if submerged and needed_temp > NORMAL_TEMPERATURE then
		needed_temp = max(NORMAL_TEMPERATURE, needed_temp - HYPERTHERMIA.waterCooling)
	end

	local bufferChange = chilled and -bufferDrain * (submerged and HEAT_BUFFER.waterDrainMul or 1) or HEAT_BUFFER.gain
	bufferChange = bufferChange + HEAT_BUFFER.fireGain * fireWarmth
	org.heatbuff = Clamp((org.heatbuff or HEAT_BUFFER.max) + bufferChange * timeValue, 0, HEAT_BUFFER.max)
	if org.heatbuff > 0 and circulationDrop <= 0 then
		needed_temp = max(needed_temp, math.min(temperature, NORMAL_TEMPERATURE))
	end

	local changeRate = timeValue * HYPERTHERMIA.gain
	if temperature < needed_temp then
		if temperature < NORMAL_TEMPERATURE then
			local warmBoost = Clamp((ambient - COMFORT_AMBIENT) / REWARM.warmRange, 0, 1) * REWARM.warmGain
			changeRate = timeValue * REWARM.perSecond * (1 + insulation * REWARM.insulationGain) * (1 + warmBoost)
			changeRate = max(changeRate, timeValue * FIRE_WARMTH.heatPerSecond * fireWarmth)
		elseif needed_temp - exertionRise <= temperature then
			changeRate = timeValue * (EXERTION_HEAT.rate + work * EXERTION_HEAT.ratePerWork * (1 + gear * EXERTION_HEAT.gearRate))
		end
	elseif temperature > NORMAL_TEMPERATURE then
		local shed = submerged and HYPERTHERMIA.waterShed
			or (indoors and HYPERTHERMIA.shelterShed or HYPERTHERMIA.shed) * (1 - math.min(gear, 1) * SWEAT.gearShedLoss) + evaporation * SWEAT.shed
		changeRate = timeValue * shed
	else
		local perSecond = chilled and coolPerSecond or BLOOD_COLD.perSecond
		if temperature > NORMAL_TEMPERATURE - circulationDrop then perSecond = max(perSecond, BLOOD_COLD.perSecond) end
		changeRate = timeValue * perSecond * (1 - insulation * CLOTHING.coolSlow)
		changeRate = hook.Run("ZC_BodyTemperature", owner, org, timeValue, changeRate, 1, 1) or changeRate
	end
	if isBurning(owner) then
		needed_temp = max(needed_temp, FIRE_TEMPERATURE)
		changeRate = max(changeRate, timeValue * FIRE_HEAT_PER_SECOND)
	end
	org.needed_temp = needed_temp
	org.temperature = math.Approach(temperature, needed_temp, changeRate)
end
