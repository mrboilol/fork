hg = hg or {}
hg.organism = hg.organism or {}

hg.organism.HYPOVOLEMIC_FAILURE_BLOOD = 2500
hg.organism.BLEEDOUT_START_BLOOD = 2500
hg.organism.BLEEDOUT_DEATH_BLOOD = 2000
hg.organism.PULSELESS_BLOOD_VOLUME = 2000
hg.organism.CPR_MIN_BLOOD = 1750
hg.organism.MAX_TRANSFUSION_BLOOD = 6500
hg.organism.BRAIN_COMA = 0.4
hg.organism.BRAIN_DEATH = 1
hg.organism.TMP_BRAINLOSS = {
	stemPartial = 0.85,
	gaspWindow = 20,
	gaspGap = {4, 8},
	gaspGapStretch = 1.5,
	gaspRateStart = 6,
	gaspRateEnd = 2,
	pressureFallTime = 8,
	pressureFallExp = 1.6,
	palpableK = 4,
	peaEndTime = 20,
	dyingTime = 10,
	intrinsicRate = 50,
	dyingJitter = 0.35,
	stressSpeedMax = 2,
	heavyBleed = 40,
	bleedBloodStart = 4500,
	bleedBloodFull = 2500,
	lowO2Start = 0.6,
	lowO2Full = 0.15,
}

function hg.organism.GetLimitingReserve(...)
	local reserve = 1
	for index = 1, select("#", ...) do
		local rawValue = select(index, ...)
		local value = tonumber(rawValue)
		if value ~= nil then
			reserve = math.min(reserve, math.Clamp(value, 0, 1))
		end
	end
	return reserve
end

function hg.organism.GetSmoothSeverity(value, startValue, fullValue, exponent)
	value = tonumber(value) or 0
	startValue = tonumber(startValue) or 0
	fullValue = math.max(tonumber(fullValue) or 1, startValue + 0.0001)
	local normalized = math.Clamp((value - startValue) / (fullValue - startValue), 0, 1)
	return normalized ^ math.max(tonumber(exponent) or 1, 0.01)
end
