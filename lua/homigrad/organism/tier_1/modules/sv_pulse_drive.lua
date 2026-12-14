local Clamp = math.Clamp

hg.organism.CardiacDrive = {
	normalTemp = 36.7,
	coldStart = 36.2,
	coldFull = 30,
	coldBlunt = 0.8,
	coldSlowStart = 36.5,
	coldSlowPerDegree = 7,
	coldSlowMax = 60,
	hypoxiaStart = 26,
	hypoxiaRange = 10,
	hypoxiaContractility = 0.12,
	hypoxiaDemand = 0.15,
	lossStart = 4800,
	lossFull = 3000,
	fragileShift = 2.5,
	vfShift = 3,
	vfFastArrest = 12,
	giveUpTime = 20,
	giveUpRecovery = 60,
	giveUpAsystole = 0.5,
	coagPerDegree = 0.19,
	coagMin = 0.15,
	acidCoag = 1.5,
	acidCoagMin = 0.5,
}

local CONFIG = hg.organism.CardiacDrive

local function getTemp(org)
	return tonumber(org.temperature) or CONFIG.normalTemp
end

function hg.organism.GetColdHeart(org)
	return Clamp((CONFIG.coldStart - getTemp(org)) / (CONFIG.coldStart - CONFIG.coldFull), 0, 1)
end

function hg.organism.GetCardiacLoss(org)
	return Clamp((CONFIG.lossStart - (tonumber(org.blood) or 5000)) / (CONFIG.lossStart - CONFIG.lossFull), 0, 1)
end

function hg.organism.GetCardiacReserveMul(org)
	return 1 - hg.organism.GetColdHeart(org) * CONFIG.coldBlunt
end

function hg.organism.GetColdRateSlowing(org)
	return Clamp((CONFIG.coldSlowStart - getTemp(org)) * CONFIG.coldSlowPerDegree, 0, CONFIG.coldSlowMax)
end

function hg.organism.GetColdArrhythmiaTemp(org)
	return 32 + hg.organism.GetCardiacLoss(org) * CONFIG.fragileShift
end

function hg.organism.GetColdVFTemp(org)
	return 30 + hg.organism.GetCardiacLoss(org) * CONFIG.vfShift
end

function hg.organism.GetColdFragility(org)
	local loss = hg.organism.GetCardiacLoss(org)
	return hg.organism.GetColdHeart(org) * (0.35 + loss * 0.65)
end

function hg.organism.BluntCompensation(org, rate, floor)
	floor = floor or 70
	if rate <= floor then return rate end
	return floor + (rate - floor) * hg.organism.GetCardiacReserveMul(org)
end

function hg.organism.UpdateHypoxicDrive(org, arterialO2, heart, timeValue)
	local hypoxemia = Clamp((CONFIG.hypoxiaStart - (tonumber(arterialO2) or 30)) / CONFIG.hypoxiaRange, 0, 1)
	local target = org.heartstop and 0 or hypoxemia * hg.organism.GetCardiacReserveMul(org) * Clamp(heart / 0.5, 0, 1)
	org.hypoxicDrive = math.Approach(tonumber(org.hypoxicDrive) or 0, target, timeValue / (target > (org.hypoxicDrive or 0) and 3 or 8))
	return org.hypoxicDrive
end

function hg.organism.GetColdCoagulation(org)
	local temp = getTemp(org)
	local coldMul = temp >= CONFIG.normalTemp and 1 or math.exp(-CONFIG.coagPerDegree * (CONFIG.normalTemp - temp))
	local ph = tonumber(org.bloodph) or 7.4
	local acidMul = Clamp(1 - math.max(7.35 - ph, 0) * CONFIG.acidCoag, CONFIG.acidCoagMin, 1)
	return math.max(coldMul * acidMul, CONFIG.coagMin)
end

function hg.organism.UpdateColdPumpFailure(org, timeValue, o2Value)
	local cold = hg.organism.GetColdHeart(org)
	local hypoxia = Clamp((16 - (tonumber(o2Value) or 30)) / 12, 0, 1)
	local lowOutput = Clamp((0.6 - (tonumber(org.cardiacOutput) or 1)) / 0.6, 0, 1)
	local load = math.max(hg.organism.GetCardiacLoss(org), hypoxia, lowOutput)
	local gain = org.heartstop and 0 or cold ^ 1.5 * load / CONFIG.giveUpTime
	if gain > 0.0005 then
		org.coldPumpFailure = math.min((org.coldPumpFailure or 0) + gain * timeValue, 1)
	else
		org.coldPumpFailure = math.Approach(org.coldPumpFailure or 0, 0, timeValue / CONFIG.giveUpRecovery)
	end
	return org.coldPumpFailure >= 1, cold
end
