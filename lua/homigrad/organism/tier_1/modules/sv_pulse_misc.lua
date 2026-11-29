local max = math.max
local Clamp = math.Clamp

local function getLowPulseSeverity(pulse)
	return Clamp((70 - max(tonumber(pulse) or 0, 0)) / 70, 0, 1)
end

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
local ENCLOSURE_INDOOR_COLD = 0.35
local ENCLOSURE_ROCK_COLD = 1.9
local ENCLOSURE_ROCK_FULL = 768
local ALTITUDE_COLD_START = 400
local ALTITUDE_HEIGHT_COLD = 0.004
local ALTITUDE_HEIGHT_COLD_MAX = 12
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

local function getEnclosureCold(ent)
	local now = CurTime()
	if (ent.hgEnclosureColdNext or 0) > now then return ent.hgEnclosureCold or 0 end
	ent.hgEnclosureColdNext = now + ENCLOSURE_SAMPLE_INTERVAL

	local rock, enclosed = measureOverheadRock(ent:WorldSpaceCenter())
	local cold = enclosed and ENCLOSURE_INDOOR_COLD + Clamp(rock / ENCLOSURE_ROCK_FULL, 0, 1) * ENCLOSURE_ROCK_COLD or 0
	ent.hgEnclosureCold = cold
	return cold
end

local hypertensionCrisisThoughts = {
	"My vision keeps swimming in and out...",
	"I'm going to black out if this keeps up...",
	"My head is pounding so hard I can't think...",
}

function hg.organism.UpdateCirculatoryEffects(owner, org, timeValue, o2Value, arrhythmiaComplication)
	local totalAdrenaline = (org.adrenaline or 0) + (org.noradrenaline or 0)
	local adrenalineStabilizer = totalAdrenaline > 0.8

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
		org.ischemia = math.max(org.ischemia - decayRate, 0)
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

local TEMPERATURE_SHIFT_TIME = 15
local FIRE_TEMPERATURE = 43
local FIRE_HEAT_PER_SECOND = 0.25

local function isBurning(owner)
	if not IsValid(owner) then return false end
	if owner:IsOnFire() then return true end
	local character = hg.GetCurrentCharacter(owner)

	return IsValid(character) and character:IsOnFire()
end

function hg.organism.UpdateBodyTemperature(owner, org, timeValue)
	local heartbeat = org.heartstop and 0 or (tonumber(org.heartbeat) or 70)
	local lowPulseCold = Clamp(getLowPulseSeverity(org.pulse) / (55 / 70), 0, 1) * (1 - Clamp((heartbeat - 110) / 60, 0, 1) * 0.6)
	local temperature = tonumber(org.temperature) or 36.7
	local fever = tonumber(org.fever) or 0
	local heartHeat = Clamp((heartbeat - 100) / 80, 0, 1)
	local shiver = org.otrub and 0 or Clamp((35.5 - temperature) / 2.5, 0, 1) * (1 - Clamp((32 - temperature) / 4, 0, 1))
	local fuel = Clamp(tonumber(org.metabolicFuel) or 1, 0, 1)
	local heat = (0.3 + heartHeat * 1.5 + Clamp(((tonumber(org.metabolicDemand) or 1) - 1) * 1.5, 0, 2) + shiver * 1.2 + max(fever, 0) * 0.5) * fuel
	org.heatProduction = heat
	org.shivering = shiver
	local needed_temp = math.min(36.7 - lowPulseCold * 5.7, org.lowBloodTemperatureTarget or 36.7) + (fever + heartHeat * 0.8) * fuel - (1 - fuel) * 2
	if IsValid(owner) then
		local character = hg.GetCurrentCharacter(owner)
		if not IsValid(character) then character = owner end
		local envCold = getEnclosureCold(character)
		local altitude = ZCityWind and ZCityWind.GetGameplayAltitude and ZCityWind.GetGameplayAltitude(owner:GetPos().z) or 0
		local depthCold = envCold > 0 and Clamp(-altitude * ALTITUDE_DEPTH_COLD, 0, ALTITUDE_DEPTH_COLD_MAX) or 0
		local heightCold = envCold > 0 and 0 or Clamp((altitude - ALTITUDE_COLD_START) * ALTITUDE_HEIGHT_COLD, 0, ALTITUDE_HEIGHT_COLD_MAX)
		envCold = envCold + depthCold + heightCold
		if envCold > 0 then needed_temp = math.min(needed_temp, 36.7 - max(envCold - heat, 0)) end
	end
	if StormFox2 and StormFox2.Loaded and StormFox2.Setting.SFEnabled() and IsValid(owner) then
		local character = hg.GetCurrentCharacter(owner)
		if not IsValid(character) then character = owner end
		local inWater = character:WaterLevel() > 0
		if inWater or StormFox2.Wind.IsEntityInWind(character) then
			local cold = math.max(10 - StormFox2.Temperature.Get(), 0)
			needed_temp = math.min(needed_temp, math.max(20, 36.7 - max(cold * (inWater and 0.4 or 0.25) - heat * (inWater and 0.5 or 1), 0)))
		end
	end
	local changeRate = timeValue / TEMPERATURE_SHIFT_TIME
	changeRate = changeRate * (org.temperature < needed_temp and math.Clamp(org.heatbuff / 60, 1, 2) or 1)
	local equipmentChangeRate = hook.Run("ZC_BodyTemperature", owner, org, timeValue, changeRate, 1, 1)
	changeRate = equipmentChangeRate or changeRate
	if isBurning(owner) then
		needed_temp = max(needed_temp, FIRE_TEMPERATURE)
		changeRate = max(changeRate, timeValue * FIRE_HEAT_PER_SECOND)
	end
	if math.abs(org.tempchanging) < changeRate then
		org.temperature = math.Approach(org.temperature, needed_temp, changeRate)
	else
		org.needed_temp = needed_temp
	end
end
