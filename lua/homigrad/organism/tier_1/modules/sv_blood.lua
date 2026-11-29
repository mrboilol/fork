local CurTime = CurTime
local time
local max, min, Round = math.max, math.min, math.Round
local internalBleedCatastrophicThreshold = 10
local internalBleedDefaultComplicationDelay = 120
--local Organism = hg.organism
hg.organism.module.blood = {}
local module = hg.organism.module.blood 
local hg_infections = ConVarExists("hg_infections") and GetConVar("hg_infections") or CreateConVar("hg_infections",1,FCVAR_ARCHIVE + FCVAR_NOTIFY,"Enable infections system",0,1)
local hg_blood_ground_limit = ConVarExists("hg_blood_ground_limit") and GetConVar("hg_blood_ground_limit") or CreateConVar("hg_blood_ground_limit", 8000, FCVAR_ARCHIVE + FCVAR_REPLICATED, "Maximum persistent ground blood stains", 1, 20000)
local tranexamicOnsetDelay = 8

function hg.organism.AdministerTranexamic(org, dose)
	dose = tonumber(dose) or 0
	if not org or dose <= 0 then return false end

	org.tranexamic_acid_pending = math.min((tonumber(org.tranexamic_acid_pending) or 0) + dose, 20)
	org.tranexamic_acid_onset = math.max(
		tonumber(org.tranexamic_acid_onset) or 0,
		CurTime() + tranexamicOnsetDelay
	)
	return true
end

hg.organism.bloodtypes = {
	["o-"] = {["o-"] = true,["o+"] = true,["a-"] = true,["a+"] = true,["b-"] = true,["b+"] = true,["ab-"] = true,["ab+"] = true},
	["o+"] = {["o+"] = true,["a+"] = true,["b+"] = true,["ab+"] = true},
	["a-"] = {["a+"] = true,["a-"] = true,["ab+"] = true,["ab-"] = true},
	["a+"] = {["a+"] = true,["ab+"] = true},
	["b-"] = {["b+"] = true,["b-"] = true,["ab+"] = true,["ab-"] = true},
	["b+"] = {["b+"] = true,["ab+"] = true},
	["ab-"] = {["ab+"] = true,["ab-"] = true},
	["ab+"] = {["ab+"] = true},
	["c-"] = {["c-"] = true,["o-"] = true,["o+"] = true,["a-"] = true,["a+"] = true,["b-"] = true,["b+"] = true,["ab-"] = true,["ab+"] = true},
}

module[1] = function(org)
	local owner = org.owner
	local bloodCapacity = (hg.organism.normalBloodVolume or 5000) + (IsValid(owner) and owner.GetTraitBonus and owner:GetTraitBonus("blood_capacity", 0) or 0)
	org.maxblood = math.max(bloodCapacity, 1)
	org.blood = org.maxblood
	org.bleed = 0
	org.bleedVasoconstriction = 0
	org.venousBleed = 0
	org.arterialBleed = 0
	org.woundBleedRates = {}
	org.arterialWoundBleedRates = {}
	org.internalBleedRate = 0
	org.lastBleedTime = CurTime()
	org.bloodRegenRate = 0
	org.internalBleed = 0
	org.internalBleedHeal = 0
	org.tranexamic_acid = 0
	org.tranexamic_acid_pending = 0
	org.tranexamic_acid_onset = 0
	org.arteria = 0
	org.rarmartery = 0
	org.larmartery = 0
	org.rlegartery = 0
	org.llegartery = 0
	org.aorta = 0
	org.bleedStart = 0
	org.wounds = {}
	org.arterialwounds = {}
	org.holdWound = nil
	org.holdWoundArterial = nil
	org.externalWoundPressure = {}
	org.woundPressureMultipliers = {}
	org.arterialWoundPressureMultipliers = {}
	org.wantToVomit = 0
	org.vomitInThroat = nil

	org.bloodtype = table.GetKeys(hg.organism.bloodtypes)[math.random(8)]
	
	if org.bloodtype == "c-" then
		org.bloodtype = "o-" --эпик
	end

	org.hemotransfusionshock = 0
	org.sepsisBloodPrev = nil
	org.sepsisSource = 0
	org.sepsisOrganPrev = nil
	hg.organism.AcidBase.Init(org)
	hg.organism.Infection.Init(org)
	hg.organism.Rhabdo.Init(org)
	org.ischemia = 0
	org.internalBleedDuration = 0
	org.internalBleedPeak = 0
	org.internalBleedComplication = 0
	org.internalBleedComplicationDelay = internalBleedDefaultComplicationDelay
	org.internalBleedHemothoraxRoll = nil
	org.internalBleedHemothoraxRisk = false
	org.internalBleedThoughtLevel = 0
	org.nextInternalBleedThought = 0

	org.hemothorax = 0
	org.hemothoraxTrauma = 0
	org.hemothoraxL = 0
	org.hemothoraxR = 0
	org.cardiacTamponade = 0
	org.lastBleedTime = CurTime()
	org.arterialO2Drain = false
	org.arteriaO2Drain = false
	org.arterialO2Impairment = 0
	org.throatcut = false
	org.throatCutTime = 0
	org.throatCutUntil = 0
	org.throatCutSeverity = 0
	org.throatCutPressureShock = 0
end

local about_to_puke = {
	"I feel like I'm gonna puke any second now...",
	"Not feeling good...",
	"Gonna puke right now...",
	"I want to vomit...",
}

local internalBleedThoughts = {
	"Im feeling something weird inside.",
	"My gut is killing me...",
	"Something is wrong inside me.",
	"I feel like something ripped inside.",
	"I think something moved wrong inside.",
}
local nosebleedThoughts = {
	"My nose is bleeding...",
	"I can taste blood in my throat...",
	"Something's making my nose bleed.",
}
local vecZero = Vector(0, 0, 0)
local limbArteryWeakness = {
	rarmartery = {limb = "rarm", damage = 0.65},
	larmartery = {limb = "larm", damage = 0.65},
	rlegartery = {limb = "rleg", damage = 0.7},
	llegartery = {limb = "lleg", damage = 0.7},
}

local o2DebuffArteries = {
	-- Legacy state flags only; oxygen delivery is derived elsewhere.
	arteria = true,
	aorta = true,
}

local arteryStatusKeys = {
	"arteria",
	"rarmartery",
	"larmartery",
	"rlegartery",
	"llegartery",
	"aorta",
}

function hg.organism.RebuildArteryWoundState(org, syncNow)
	if not org then return end

	local active = {}
	for _, wound in pairs(org.arterialwounds or {}) do
		local artery = wound and wound[7]
		if artery and (wound[1] or 0) > 0 then
			active[artery] = true
		end
	end

	for _, artery in ipairs(arteryStatusKeys) do
		org[artery] = active[artery] and 1 or 0
	end

	org.arteriaO2Drain = active.arteria and true or false
	org.arterialO2Drain = false
	for artery in pairs(o2DebuffArteries) do
		if active[artery] then
			org.arterialO2Drain = true
			break
		end
	end

	local owner = org.owner
	if IsValid(owner) then
		hg.organism.SyncArterialWoundsNet(org)

		if syncNow and hg.send_organism then
			hg.send_organism(org, owner)
		end
	end
end

local hold_wound_size_threshold = 4
local hold_wound_pain_threshold = 72
local hold_wound_painadd_threshold = 8
local hold_wound_bleed_threshold = 0.35
local wound_bleed_rate_mul = 2
local venous_bleed_cap = 7
local venous_type_mul = {slash = 0.45, trauma = 0.3}
local arterial_bleed_ml_s_per_severity = (hg.organism.config and hg.organism.config.ARTERIAL_BLEED_ML_S_PER_SEVERITY) or 28
local amputation_arterial_bleed_mul = (hg.organism.config and hg.organism.config.ARTERIAL_AMPUTATION_BLEED_MULTIPLIER) or 1
local headgib_arterial_bleed_mul = (hg.organism.config and hg.organism.config.ARTERIAL_HEADGIB_BLEED_MULTIPLIER) or 1.65
local arteryBleedMultipliers = {
	arteria = 0.4,
	aorta = 0.2,
	rarmartery = 0.13,
	larmartery = 0.13,
	rlegartery = 0.165,
	llegartery = 0.165,
}
local proximalArteryBleedMultipliers = {
	UpperArm = 0.32,
	Thigh = 0.44,
}

local stump_arterial_bleed_mul = (hg.organism.config and hg.organism.config.ARTERIAL_STUMP_BLEED_MULTIPLIER) or 0.15

local function getArteryBleedMultiplier(wound, ent)
	local artery = wound[7]
	if isstring(artery) and not arteryBleedMultipliers[artery] and string.StartsWith(artery, "ValveBiped.") then return stump_arterial_bleed_mul end
	local mul = arteryBleedMultipliers[artery] or 1
	if not limbArteryWeakness[artery] then return mul end
	local bone = wound[4]
	if isnumber(bone) and IsValid(ent) then bone = ent:GetBoneName(bone) end
	if not isstring(bone) then return mul end
	for key, proximalMul in pairs(proximalArteryBleedMultipliers) do
		if string.find(bone, key, 1, true) then return proximalMul end
	end
	return mul
end

local function getPressureK(org)
	return math.Clamp((tonumber(org.bloodPressure) or 92) / 92, 0, 1.5)
end

local function hasWound(wounds, target)
	if not target or not wounds then return false end

	for i, wound in pairs(wounds) do
		if wound == target then
			return true
		end
	end

	return false
end

local function getLargestWound(wounds)
	local best
	local bestSize = 0

	for i, wound in pairs(wounds or {}) do
		local size = wound[1] or 0
		if size > bestSize then
			best = wound
			bestSize = size
		end
	end

	return best, bestSize
end

local function updateHoldWound(org)
	local arteryWound = getLargestWound(org.arterialwounds)
	if arteryWound then
		org.holdWound = arteryWound
		org.holdWoundArterial = true
		return
	end

	if org.holdWoundArterial then
		org.holdWound = nil
		org.holdWoundArterial = nil
	end

	if org.holdWound and hasWound(org.wounds, org.holdWound) then
		return
	end

	org.holdWound = nil
	org.holdWoundArterial = nil

	local wound, woundSize = getLargestWound(org.wounds)
	if not wound then return end

	local intensePain = org.pain >= hold_wound_pain_threshold or org.painadd >= hold_wound_painadd_threshold
	local profuseBleeding = org.bleed >= hold_wound_bleed_threshold

	if woundSize >= hold_wound_size_threshold and (intensePain or profuseBleeding) then
		org.holdWound = wound
		org.holdWoundArterial = false
	end
end

function hg.organism.GetWoundPressureStrength(org, wound)
	local strength = 0
	if org.manualHoldWound and org.manualHoldWoundTarget == wound then
		strength = tonumber(org.manualHoldWoundStrength) or 0
	end
	for source, pressure in pairs(org.externalWoundPressure or {}) do
		if not IsValid(source) or pressure.expires <= CurTime() then
			org.externalWoundPressure[source] = nil
		elseif pressure.wound == wound then
			strength = math.max(strength, pressure.strength)
		end
	end

	return math.Clamp(strength, 0, 1)
end

function hg.organism.GetWoundPressureBleedMultiplier(org, wound, arterial)
	return Lerp(hg.organism.GetWoundPressureStrength(org, wound), 1, arterial and 0.15 or 0.2)
end

local function getHeldWoundBleedMul(org, wound)
	return hg.organism.GetWoundPressureBleedMultiplier(org, wound, wound[7] ~= nil)
end

local function getHeldWoundClotMul(org, wound)
	return Lerp(hg.organism.GetWoundPressureStrength(org, wound), 1, 1.6)
end

-- Systemic hemostatic treatment accelerates clot formation; it never restores
-- blood that has already been lost. internalBleedHeal is also treated as an
-- active clotting-assistance pool so surgery/medical actions and TXA converge on
-- the same mechanism instead of owning unrelated healing rules.
local function getHemostaticTreatmentDrive(org)
	local txa = math.Clamp((tonumber(org.tranexamic_acid) or 0) / 10, 0, 1)
	local internalAid = math.Clamp((tonumber(org.internalBleedHeal) or 0) / 6, 0, 1)
	return 1 - (1 - txa) * (1 - internalAid), txa, internalAid
end

local function initializeWoundHemostasis(wound, now)
	if not wound then return end
	if wound.openedAt == nil then
		local recorded = tonumber(wound[5]) or now
		wound.openedAt = math.min(recorded, now)
	end
	if wound.initialSeverity == nil then
		wound.initialSeverity = math.max(tonumber(wound[1]) or 0, 0.01)
	end
end

-- Returns the amount by which the open wound score should change this tick.
-- Negative means clotting; positive means an uncontrolled severe wound is
-- mechanically opening further. The growth branch is capped from the original
-- wound size so it cannot become a runaway positive-feedback bleed.
local function getWoundHemostasisDelta(org, wound, dt, now, arterial, catastrophic, compressionMul, bandaged)
	initializeWoundHemostasis(wound, now)

	local cfg = hg.organism.config or {}
	local severity = math.max(tonumber(wound[1]) or 0, 0)
	if severity <= 0 then return 0, 0, 0 end
	local initial = math.max(tonumber(wound.initialSeverity) or severity, 0.01)
	local age = math.max(now - (tonumber(wound.openedAt) or now), 0)
	local treatment = getHemostaticTreatmentDrive(org)
	bandaged = wound.bandaged or bandaged
	local treatedArterialWound = not arterial or bandaged or (tonumber(compressionMul) or 1) > 1
	local temperature = tonumber(org.temperature) or 36.7
	local temperatureCoag = math.Clamp((temperature - 27) / 9.7, 0.25, 1)
	local coag = math.Clamp(tonumber(org.coagulation_multiplier) or 1, 0.15, 2.5) * temperatureCoag
	local nutrition = math.Clamp(0.75 + (tonumber(org.satiety) or 50) / 200, 0.75, 1.25)

	local severeStart = tonumber(cfg.WOUND_UNSTABLE_START_SCORE) or 12
	local severeFull = math.max(tonumber(cfg.WOUND_UNSTABLE_FULL_SCORE) or 30, severeStart + 0.01)
	local severityK = math.Clamp((initial - severeStart) / (severeFull - severeStart), 0, 1)
	if arterial then severityK = 1 end
	local delay = Lerp(math.Clamp(initial / severeFull, 0, 1), tonumber(cfg.WOUND_CLOT_DELAY_MIN_S) or 6, tonumber(cfg.WOUND_CLOT_DELAY_MAX_S) or 18)
	if arterial then delay = delay * (tonumber(cfg.ARTERIAL_CLOT_DELAY_MULTIPLIER) or 1.6) end
	delay = math.max(delay * (1 - treatment * (tonumber(cfg.HEMOSTATIC_TREATMENT_DELAY_REDUCTION) or 0.82)), 1.5)
	if bandaged then delay = math.max(delay * 0.55 / math.max(tonumber(compressionMul) or 1, 1), 1.5) end

	local rampSeconds = math.max(tonumber(cfg.WOUND_CLOT_RAMP_S) or 12, 0.1)
	local maturity = math.Clamp((age - delay) / rampSeconds, 0, 1)
	maturity = math.max(maturity, treatment * 0.88)
	if not treatedArterialWound then maturity = 0 end

	local clotAbility = arterial and 1 or 1 - severityK
	if bandaged or (tonumber(compressionMul) or 1) > 1.05 then clotAbility = 1 end
	clotAbility = math.max(clotAbility, treatment)
	maturity = maturity * clotAbility

	local clotRate = ((tonumber(cfg.WOUND_CLOT_RATE_SCORE_S) or 0.11) + severity * (tonumber(cfg.WOUND_CLOT_FRACTION_S) or 0.012)) * coag * nutrition * maturity
	clotRate = clotRate * math.max(tonumber(compressionMul) or 1, 0.1)
	clotRate = clotRate * (1 + treatment * (tonumber(cfg.HEMOSTATIC_TREATMENT_CLOT_GAIN) or 7))
	if bandaged then clotRate = clotRate * 1.8 end
	if arterial then clotRate = clotRate * (tonumber(cfg.ARTERIAL_CLOT_RATE_MULTIPLIER) or 0.32) end
	if catastrophic then clotRate = clotRate * (tonumber(cfg.CATASTROPHIC_ARTERIAL_CLOT_MULTIPLIER) or 0.08) end

	local clot = clotRate * dt
	local growth = 0
	if severityK > 0 and not bandaged then
		local maxGrowthFraction = (arterial and (tonumber(cfg.ARTERIAL_UNSTABLE_MAX_GROWTH_FRACTION) or 0.6)
			or (tonumber(cfg.WOUND_UNSTABLE_MAX_GROWTH_FRACTION) or 0.35)) * severityK
		local maxSeverity = initial * (1 + maxGrowthFraction)
		if severity < maxSeverity then
			local pressure = math.Clamp((tonumber(org.bloodPressure) or 92) / 92, 0.25, 1.4)
			local growthTime = math.max(arterial and (tonumber(cfg.ARTERIAL_UNSTABLE_GROWTH_TIME_S) or 60)
				or (tonumber(cfg.WOUND_UNSTABLE_GROWTH_TIME_S) or 90), 1)
			local openFraction = 1 - maturity
			local treatmentSuppression = 1 - treatment * 0.95
			growth = initial * maxGrowthFraction / growthTime * severityK * pressure * openFraction * treatmentSuppression * dt
			growth = math.min(growth, maxSeverity - severity)
		end
	end

	return growth - clot, maturity, treatment
end

local function getBleedingBody(owner)
	if not IsValid(owner) or not owner:IsPlayer() then return owner end

	local bodies = {
		owner.FakeRagdoll,
		owner:GetNWEntity("FakeRagdoll"),
		owner.RagdollDeath,
		owner:GetNWEntity("RagdollDeath"),
	}

	for _, body in ipairs(bodies) do
		if IsValid(body) then return body end
	end

	return owner
end

local function gutOrganNausea(value)
	value = tonumber(value) or 0
	if value >= 1 then return 0.35 end
	return value
end

function hg.organism.GutNauseaLevel(org)
	return gutOrganNausea(org.gut) * 0.875
end

function hg.organism.AddGutHitNausea(org, delta, previousDamage, dmg)
	local bump
	if (previousDamage or 0) >= 1 then
		bump = math.min((dmg or 0) * 0.15, 0.08)
	else
		bump = math.min(delta * (0.6 + previousDamage * 1.2), 0.5)
	end
	if bump <= 0 then return end
	org.wantToVomit = (org.wantToVomit or 0) + bump
end

hg.organism.BleedSurge = {
	bloodStart = 4250,
	bloodFull = 2750,
	bloodAlways = 3500,
	bloodFail = 2000,
	bloodFailFade = 500,
	activeBleed = 1,
	adrenalineMin = 1,
	adrenalineMax = 2.5,
	secretionRate = 0.15,
	riseTime = 6,
	fallTime = 15,
	limbBleedCut = 0.35,
	coreBleedCut = 0.1,
	cerebralBoost = 0.5,
	peripheralLoss = 0.45,
	heartRateRelief = 45,
	coronaryBoost = 0.35,
	flatlineProtection = 0.5,
	consciousnessProtection = 0.35,
}

local SURGE_LIMBS = {larm = true, rarm = true, lleg = true, rleg = true}

function hg.organism.UpdateBleedAdrenaline(org, timeValue)
	local config = hg.organism.BleedSurge
	local blood = tonumber(org.blood) or 5000
	local bleeding = (tonumber(org.bleed) or 0) > config.activeBleed or blood < config.bloodAlways
	local now = CurTime()
	local response = 0

	if bleeding and org.alive and not org.heartstop and now >= (org.betaBlockerUntil or 0) then
		local severity = math.Clamp((config.bloodStart - blood) / (config.bloodStart - config.bloodFull), 0, 1)
		if severity > 0 then
			local target = Lerp(severity, config.adrenalineMin, config.adrenalineMax)
			local adrenaline = tonumber(org.adrenaline) or 0
			local storage = tonumber(org.adrenalineStorage) or 0
			local secreted = math.max(math.min(config.secretionRate * timeValue, target - adrenaline, storage), 0)
			if secreted > 0 then
				org.adrenaline = adrenaline + secreted
				org.adrenalineStorage = storage - secreted
				org._adrenalineHoldUntil = math.max(org._adrenalineHoldUntil or 0, now + 2)
			end

			local reserve = math.Clamp((blood - config.bloodFail) / config.bloodFailFade, 0, 1)
			response = severity * math.Clamp((tonumber(org.adrenaline) or 0) / target, 0, 1) * reserve
		end
	end

	local current = tonumber(org.bleedVasoconstriction) or 0
	local shiftTime = response > current and config.riseTime or config.fallTime
	org.bleedVasoconstriction = math.Approach(current, response, timeValue / shiftTime)
end

function hg.organism.GetSurgeBleedMul(org, bone)
	local config = hg.organism.BleedSurge
	local surge = tonumber(org.bleedVasoconstriction) or 0
	if surge <= 0 then return 1 end

	local limb = hg.SoftTissue.LimbFromBone(bone)

	return 1 - surge * (SURGE_LIMBS[limb] and config.limbBleedCut or config.coreBleedCut)
end

---@param org table<string, any>
module[2] = function(owner, org, mulTime)
	local bloodCapacity =(hg.organism.normalBloodVolume or 5000) + (owner:IsPlayer() and owner.GetTraitBonus and owner:GetTraitBonus("blood_capacity", 0) or 0)
	org.maxblood = math.max(bloodCapacity, 1)
	org.blood = math.max(tonumber(org.blood) or org.maxblood, 0)
	local bloodBeforeLoss = org.blood
	hg.organism.UpdateBleedAdrenaline(org, mulTime)
	local adrenaline = math.Clamp(org.adrenaline or 0, 0, 2)
	local isPlayer = owner:IsPlayer()
	local now = CurTime()
	if (tonumber(org.tranexamic_acid_pending) or 0) > 0 and now >= (tonumber(org.tranexamic_acid_onset) or 0) then
		local pendingDose = tonumber(org.tranexamic_acid_pending) or 0
		org.tranexamic_acid = math.min((tonumber(org.tranexamic_acid) or 0) + pendingDose, 10)
		org.internalBleedHeal = math.min((tonumber(org.internalBleedHeal) or 0) + pendingDose, 20)
		org.tranexamic_acid_pending = 0
		org.tranexamic_acid_onset = 0
	end
	if not (isPlayer and org.alive) then
		org.coagulation_multiplier, org.blood_regeneration_multiplier, org.bleedingmul = nil, nil, nil
	end
	org.coagulation_multiplier = tonumber(org.coagulation_multiplier) or 1.2
	org.blood_regeneration_multiplier = tonumber(org.blood_regeneration_multiplier) or 1.2
	org.bleedingmul = tonumber(org.bleedingmul) or 1
	if owner:IsPlayer() and owner.GetTraitMultiplier then
		org.coagulation_multiplier = org.coagulation_multiplier * owner:GetTraitMultiplier("clotting", 1)
		org.blood_regeneration_multiplier = org.blood_regeneration_multiplier * owner:GetTraitMultiplier("blood_regeneration", 1)
		org.bleedingmul = org.bleedingmul * owner:GetTraitMultiplier("bleeding", 1)
	end
	local streptokinase = math.Clamp(tonumber(org.streptokinase) or 0, 0, 2)
	if streptokinase > 0 then
		org.bleedingmul = org.bleedingmul * (1 + streptokinase * 0.75)
		org.coagulation_multiplier = org.coagulation_multiplier * (1 - math.min(streptokinase, 1) * 0.4)
	end
	local hemostaticTreatment, txaHemostasis, internalHemostasis = getHemostaticTreatmentDrive(org)
	org.hemostaticTreatment = hemostaticTreatment

	-- Internal bleeding increases external wound bleeding rate
	if org.internalBleed > 0 then
		org.bleedingmul = org.bleedingmul * math.min(1 + org.internalBleed * 0.15, 1.5)
	end

	if org.vomitInThroat then
		local ent = hg.GetCurrentCharacter(owner)
		
		local bon = "ValveBiped.Bip01_Head1"
		local bone = ent:LookupBone(bon)
		local mat = ent:GetBoneMatrix(bone)
	
		if mat and mat:GetAngles():Right()[3] < 0.25 then
			org.vomitInThroat = nil

			net.Start("bloodsquirt2")
			net.WriteEntity(ent)
			net.WriteString(bon)
			net.WriteMatrix(mat)
			net.WriteVector(mat:GetTranslation() + mat:GetAngles():Right() * 6 + mat:GetAngles():Forward() * 1)
			net.WriteVector(mat:GetAngles():Right() * 2 * math.Clamp(org.pulse / 70, 0.4, 1))
			net.Broadcast()

			ent:EmitSound("vomit/vomit5.ogg")
		end
	end

	local totalAdrenaline = (org.adrenaline or 0) + (org.noradrenaline or 0)
	local adrenalineStabilizer = totalAdrenaline > 0.2
	local hasAntiIschemia = (org.tranexamic_acid or 0) > 0 or (org.thiamine or 0) > 0

	hg.organism.UpdateSystemic(owner, org, mulTime, adrenalineStabilizer)

	if org.arterialwounds and #org.arterialwounds > 0 then
		for _, wound in pairs(org.arterialwounds) do
			local artery = wound[7]
			if wound[1] and wound[1] > 0 then
				local weakness = limbArteryWeakness[artery]
				if weakness and not org[weakness.limb .. "amputated"] then
					org[weakness.limb] = math.max(org[weakness.limb] or 0, weakness.damage)
				end
			end
		end
	end

	-- Internal bleeding has a delayed complication curve. The worst severity in
	-- the current episode owns the grace period, so a catastrophic bleed can
	-- begin compromising circulation quickly while a small persistent bleed
	-- takes much longer to become dangerous.
	local internalBleedSeverity = math.max(tonumber(org.internalBleed) or 0, 0)
	local internalThoughtLevel = internalBleedSeverity >= 3 and 3 or internalBleedSeverity >= 1.5 and 2 or internalBleedSeverity > 0.75 and 1 or 0
	if internalThoughtLevel > 0 and org.isPly and IsValid(owner) and not org.otrub then
		if internalThoughtLevel > (org.internalBleedThoughtLevel or 0) and (org.nextInternalBleedThought or 0) <= CurTime() and (org.nextCriticalStatusNotify or 0) <= CurTime() and (owner.traumaThoughtUntil or 0) <= CurTime() then
			owner:Notify(internalBleedThoughts[math.random(#internalBleedThoughts)], 45, "internalbleed", 0, nil, Color(220, 170, 170))
			org.internalBleedThoughtLevel = internalThoughtLevel
			org.nextInternalBleedThought = CurTime() + 45
			org.nextCriticalStatusNotify = CurTime() + 12
		end
	elseif internalBleedSeverity <= 0.05 then
		org.internalBleedThoughtLevel = 0
	end

	if internalBleedSeverity > 0.05 then
		org.internalBleedDuration = (org.internalBleedDuration or 0) + mulTime
		org.internalBleedPeak = math.max(org.internalBleedPeak or 0, internalBleedSeverity)

		local internalBleedPeak = org.internalBleedPeak or 0
		local catastrophic = internalBleedPeak >= internalBleedCatastrophicThreshold
		local severityK = math.Clamp(internalBleedPeak / internalBleedCatastrophicThreshold, 0, 1)
		local abdominalDamage = math.Clamp((tonumber(org.liver) or 0) + (tonumber(org.flank) or 0) * 0.6 + (tonumber(org.gut) or 0) * 0.425, 0, 1)
		local complicationDelay = catastrophic and 0 or Lerp(severityK, 100, 50) * (1 - abdominalDamage * 0.4)
		local progressionTime = catastrophic and 1 or Lerp(severityK, 300, 200) * (1 - abdominalDamage * 0.4)
		local severityLimit = catastrophic and 1 or math.Clamp(severityK + abdominalDamage * 0.35, 0.05, 0.9)
		local complicationTarget = math.Clamp(((org.internalBleedDuration or 0) - complicationDelay) / progressionTime, 0, 1) * severityLimit

		org.internalBleedComplicationDelay = complicationDelay
		org.internalBleedComplication = math.Approach(org.internalBleedComplication or 0, complicationTarget, mulTime / progressionTime)

		-- An abdominal/internal bleed only reaches the pleural space as a rare
		-- catastrophic complication. Roll once after the episode becomes severe;
		-- routine and moderate internal bleeding cannot create a hemothorax.
		if (org.internalBleedPeak or 0) >= 4 then
			if org.internalBleedHemothoraxRoll == nil then
				org.internalBleedHemothoraxRoll = math.Rand(0, 1)
			end
			local incidentalHemothoraxChance = math.Clamp(((org.internalBleedPeak or 0) - 4) / 8, 0, 1) * 0.08
			org.internalBleedHemothoraxRisk = org.internalBleedHemothoraxRoll <= incidentalHemothoraxChance
		else
			org.internalBleedHemothoraxRisk = false
		end
	else
		org.internalBleedDuration = 0
		org.internalBleedPeak = 0
		org.internalBleedComplicationDelay = internalBleedDefaultComplicationDelay
		org.internalBleedComplication = math.Approach(org.internalBleedComplication or 0, 0, mulTime / internalBleedDefaultComplicationDelay)
		org.internalBleedHemothoraxRoll = nil
		org.internalBleedHemothoraxRisk = false
	end

	local heartDamage = math.Clamp(tonumber(org.heart) or 0, 0, 1)
	local severeCardiacBleed = math.Clamp(org.internalBleedComplication or 0, 0, 1) * math.Clamp(((org.internalBleedPeak or internalBleedSeverity) - 7.5) / 2.5, 0, 1)
	local tamponadeTarget = heartDamage * severeCardiacBleed * 0.65
	if tamponadeTarget > (org.cardiacTamponade or 0) then
		org.cardiacTamponade = math.Approach(org.cardiacTamponade or 0, tamponadeTarget, mulTime / 24 * math.Clamp(org.conditionResistanceMul or 1, 0.05, 1))
	end

	-- Nosebleed from severe internal bleeding
	if org.internalBleed > 0.75 and hg.applyNosebleed and math.random() < org.internalBleed * 0.02 * mulTime then
		hg.applyNosebleed(owner, org.internalBleed * 8)
		if org.isPly and IsValid(owner) and not org.otrub then
			owner:Notify(nosebleedThoughts[math.random(#nosebleedThoughts)], 30, "nosebleed", 0, nil, Color(220, 170, 170))
		end
	end

	-- Blood volume supplies circulation inputs only. Consequences such as
	-- weakness, disorientation, shock, and loss of consciousness are applied by
	-- the resulting pressure, pulse, and oxygen failures in their owning modules.
	local blood = math.max(tonumber(org.blood) or 5000, 0)
	local preloadReserve = hg.organism.GetBloodDeliveryFraction and hg.organism.GetBloodDeliveryFraction(blood, 1)
		or math.Clamp(blood / (hg.organism.normalBloodVolume or 5000), 0, 1)
	local reserveLoss = 1 - preloadReserve
	local criticalReserve = math.Clamp((hg.organism.config and hg.organism.config.CRITICAL_CIRCULATION_RESERVE) or 0.31, 0.1, 0.95)
	local normalBlood = math.max(org.maxblood or (hg.organism.config and hg.organism.config.NORMAL_BLOOD_VOLUME_ML) or 5000, 1)
	local rawLossFraction = math.Clamp(1 - blood / normalBlood, 0, 1)
	-- Subtle weakness begins with the first real loss. Catastrophic shock is still
	-- derived below from preload reserve, so this does not create an early death band.
	local symptomaticLoss = hg.organism.GetSmoothSeverity(rawLossFraction, 0.04, 0.55, 1.10)
	local decompensation = math.Clamp((criticalReserve - preloadReserve) / criticalReserve, 0, 1) ^ 1.35
	local compensationDemand = hg.organism.GetHemorrhageCompensationDrive and hg.organism.GetHemorrhageCompensationDrive(blood)
		or math.Clamp(reserveLoss / math.max(1 - criticalReserve, 0.05), 0, 1)

	org.hypovolemia = symptomaticLoss
	org.hemorrhageCompensation = compensationDemand * (1 - decompensation)
	org.hypovolemicShock = decompensation
	time = CurTime()

	local bleedoutspeed = 0
	local woundBleedRates = {}
	org.woundPressureMultipliers = {}
	org.arterialWoundPressureMultipliers = {}
	local pulse = org.pulse
	local bleedMul = org.bleedingmul
	local coagMul = org.coagulation_multiplier
	local isAlive = isPlayer and owner:Alive()
	local pressureK = getPressureK(org)
	local venousPressureFactor = math.max(math.sqrt(pressureK), 0.03)
	local arterialPressureFactor = pressureK ^ 0.8
	local bloodLeftK = math.Clamp((blood - 10) / 290, 0, 1)
	
	if #org.wounds > 0 then
		local ent = getBleedingBody(owner)
		local entVel = ent:GetVelocity()
		
		for i, wound in pairs(org.wounds) do
			local tourniquetBleedMul = hg.GetTourniquetBleedMultiplier and hg.GetTourniquetBleedMultiplier(owner, wound[4], false) or 1
			local bandageBleedMul = hg.GetBandageBleedMultiplier and hg.GetBandageBleedMultiplier(owner, wound[4]) or 1
			local bandageClotMul = hg.GetBandageClotMultiplier and hg.GetBandageClotMultiplier(owner, wound[4]) or 1
			local heldClotMul = getHeldWoundClotMul(org, wound)
			local rand1 = math.Rand(4, 10)
			local bleed = rand1 * wound[1] * mulTime * venousPressureFactor * wound_bleed_rate_mul * (1 - math.min(adrenaline / 6, 0.5)) * bleedMul * 0.02 * tourniquetBleedMul * bandageBleedMul * bloodLeftK
			local heldBleedMul = getHeldWoundBleedMul(org, wound)
			org.woundPressureMultipliers[i] = heldBleedMul
			bleed = bleed * heldBleedMul
			if mulTime > 0 then
				local rate = bleed / mulTime * (wound.vessel and 1 or venous_type_mul[wound.woundType] or 1)
				bleed = venous_bleed_cap * (1 - math.exp(-rate / venous_bleed_cap)) * mulTime
			end
			bleed = bleed * hg.organism.GetSurgeBleedMul(org, wound[4])
			local compressionClotMul = heldClotMul * bandageClotMul * Lerp(math.Clamp(1 - tourniquetBleedMul, 0, 1), 1, 2.4)
			local hemostasisDelta = getWoundHemostasisDelta(org, wound, mulTime, time, false, false, compressionClotMul, bandageClotMul > 1)
			local visualWoundBleedRate = bleed / math.max(mulTime, 0.001)
			bleedoutspeed = bleedoutspeed + visualWoundBleedRate
			woundBleedRates[i] = visualWoundBleedRate
			wound.visualBleedRate = visualWoundBleedRate
			
			wound[5] = time
			org.blood = max(org.blood - bleed, 1)
				
			if tourniquetBleedMul > 0 and visualWoundBleedRate > 0.002 and (isAlive or not isPlayer) then
				hg.organism.BloodDroplet2(owner, org, wound, entVel + VectorRand(-50, 50), false)
			end
			if isAlive or not isPlayer then
				wound[1] = math.Clamp((wound[1] or 0) + hemostasisDelta, 0, math.max((wound.initialSeverity or wound[1] or 0) * 1.35, wound[1] or 0))
				if txaHemostasis > 0.05 and wound[1] > 0 and (wound.initialSeverity or wound[1]) <= 4 then
					wound[1] = math.max(wound[1] - mulTime * 0.8 * txaHemostasis, 0)
				end
			end

			if wound[1] <= 0.001 then
				wound[1] = 0
				woundBleedRates[i] = 0
				wound.visualBleedRate = 0
			end
		end
	end

	if org.heart == 1 then
		org.blood = math.max(org.blood - mulTime * 100 * org.pulse / 70,0)
		bleedoutspeed = bleedoutspeed + 100 * org.pulse / 70
	end

	local bleedoutspeed2 = 0
	local arterialWoundBleedRates = {}
	local next_arterypump = 60 / math.max(pulse, 10)
	local ent = getBleedingBody(owner)
	local ownerVel = ent:GetVelocity()

	local hasCarotidWound = false
	local healedArtery = false
	for i, wound in pairs(org.arterialwounds) do
		local tourniquetBleedMul = hg.GetTourniquetBleedMultiplier and hg.GetTourniquetBleedMultiplier(owner, wound[4], true) or 1
		local bandageBleedMul = hg.GetBandageBleedMultiplier and hg.GetBandageBleedMultiplier(owner, wound[4]) or 1
		local bandageClotMul = hg.GetBandageClotMultiplier and hg.GetBandageClotMultiplier(owner, wound[4]) or 1
		local isAmputation = wound[9] == true
		local isHeadGib = wound[10] == "headgib"
		local woundSeverityMul = isAmputation and amputation_arterial_bleed_mul or (isHeadGib and headgib_arterial_bleed_mul or getArteryBleedMultiplier(wound, ent))
		initializeWoundHemostasis(wound, time)
		local circulationOutput = math.max(tonumber(org.cardiacOutput) or 0, 0)
		local pressureFactor = math.Clamp((tonumber(org.bloodPressure) or 0) / 92, 0, 1.5)
		local pulseFactor = math.Clamp((tonumber(org.pulse) or 0) / 70, 0, 1.5)
		local arterialDrive = math.Clamp(math.sqrt(math.max(circulationOutput * pressureFactor * pulseFactor, 0)), 0, 1.5)
		if wound[7] == "arteria" and (wound[1] or 0) > 0 then hasCarotidWound = true end
		local heldBleedMul = getHeldWoundBleedMul(org, wound)
		org.arterialWoundPressureMultipliers[i] = heldBleedMul
		local bandageCoverage = math.Clamp(tonumber(wound.bandageCoverage) or 0, 0, 1)
		local renalRemaining = tonumber(wound.renalRemaining)
		local woundBleedRate
		if renalRemaining then
			woundBleedRate = math.min((tonumber(wound.renalRate) or 0) * tourniquetBleedMul * bandageBleedMul * heldBleedMul * (1 - bandageCoverage),
				math.max(renalRemaining, 0) / math.max(mulTime, 0.001))
			wound.renalRemaining = renalRemaining - woundBleedRate * mulTime
			if wound.renalRemaining <= 0.5 then wound[1] = 0 end
		else
			woundBleedRate = math.max(wound[1] or 0, 0)
				* arterial_bleed_ml_s_per_severity
				* woundSeverityMul
				* arterialPressureFactor
				* tourniquetBleedMul
				* bandageBleedMul
				* heldBleedMul
				* (1 - bandageCoverage)
				* hg.organism.GetSurgeBleedMul(org, wound[4])
		end
		woundBleedRate = woundBleedRate * bloodLeftK
		bleedoutspeed2 = bleedoutspeed2 + woundBleedRate
		org.blood = max(org.blood - woundBleedRate * mulTime, 1)

		-- Visual spurts occur at the effective palpable-pulse cadence, but they do
		-- not subtract a second packet of blood. That prevents the old tick-rate-
		-- dependent double loss while preserving pressure-synchronized spraying.
		if wound[5] + next_arterypump < time then
			local woundBone = wound[4]
			local bone = isnumber(woundBone) and woundBone or isstring(woundBone) and ent:LookupBone(woundBone)
			wound[5] = time
			if bone and bone >= 0 and tourniquetBleedMul > 0 and woundBleedRate > 0.002 and (isAlive or not isPlayer) and arterialDrive > 0.01 then
				local _, ang = ent:GetBonePosition(bone)
				if ang then
					local dir = wound[6]
					local len = dir:Length()
					local _, dir = LocalToWorld(vecZero, dir:Angle(), vecZero, ang)
					dir = -dir:Forward() * len
					hg.organism.BloodDroplet2(owner, org, wound, ownerVel + VectorRand(-10, 10) + dir, true)
				end
			end
		end

		if (isAlive or not isPlayer) and not renalRemaining then
			local heldClotMul = getHeldWoundClotMul(org, wound)
			local compressionClotMul = heldClotMul * bandageClotMul * Lerp(math.Clamp(1 - tourniquetBleedMul, 0, 1), 1, 3.0)
			local catastrophic = isAmputation or isHeadGib
			local hemostasisDelta = getWoundHemostasisDelta(org, wound, mulTime, time, true, catastrophic, compressionClotMul, bandageClotMul > 1)
			wound[1] = math.Clamp((wound[1] or 0) + math.max(hemostasisDelta, 0), 0,
				math.max((wound.initialSeverity or wound[1] or 0) * 1.65, wound[1] or 0))
		end

		if (wound[1] or 0) <= 0.001 then
			wound[1] = 0
			woundBleedRate = 0
			if not wound.markHealed then
				wound.markHealed = true
				healedArtery = true
			end
		end
		arterialWoundBleedRates[i] = woundBleedRate
		wound.visualBleedRate = woundBleedRate
	end
	if healedArtery then hg.organism.RebuildArteryWoundState(org) end

	if org.throatcut then
		local severity = math.Clamp(org.throatCutSeverity or 1, 0.35, 1.25)
		local carotidPressureMul = 1
		for _, wound in pairs(org.arterialwounds) do
			if wound[7] == "arteria" then
				carotidPressureMul = math.min(carotidPressureMul, getHeldWoundBleedMul(org, wound))
			end
		end
		local pressureTarget = hasCarotidWound and severity * carotidPressureMul or 0
		local brainPenaltyTarget = hasCarotidWound and math.min(severity * 0.3, 0.45) * carotidPressureMul or 0
		local pressureRate = hasCarotidWound and mulTime / 14 or mulTime / 8
		local brainPenaltyRate = hasCarotidWound and mulTime / 18 or mulTime / 8
		org.throatCutPressureShock = math.Approach(org.throatCutPressureShock or 0, pressureTarget, pressureRate)
		org.neckBrainOxygenPenalty = math.Approach(org.neckBrainOxygenPenalty or 0, brainPenaltyTarget, brainPenaltyRate)
		-- Airway damage is owned by the trachea/ventilation model. Do not drain O2
		-- again here just because the same throat injury also opened an artery.
	end

	if hasAntiIschemia then
		org.ischemia = math.max((org.ischemia or 0) - mulTime * 0.05, 0)
	end
	if adrenalineStabilizer then
		org.ischemia = math.max((org.ischemia or 0) - mulTime * 0.01 * totalAdrenaline, 0)
	end

	-- Internal-bleed severity is an injury score, not a direct mL/sec value.
	-- It is multiplied by 100 when applied below. Keep the resulting loss in a
	-- range where a serious injury needs treatment, but does not empty a player
	-- from a few stacked organ hits before the delayed complications can matter.
	local bleed = math.Clamp(org.internalBleed / 300, 0, 0.11) * bloodLeftK
	
	local canHealInternalBleed = (org.liver <= 0 and (org.flank or 0) <= 0) or (org.tranexamic_acid or 0) > 0
	local internalBleedHeal = org.internalBleedHeal or 0

	local bleedBeforeHeal = math.max(org.internalBleed or 0, 0)
	local internalSeverityK = math.Clamp(bleedBeforeHeal / 6, 0, 1)
	local internalClotDelay = Lerp(internalSeverityK, 10, 32)
	internalClotDelay = math.max(internalClotDelay * (1 - hemostaticTreatment * 0.86), 1.5)
	local internalClotMaturity = math.Clamp(((org.internalBleedDuration or 0) - internalClotDelay) / 16, 0, 1)
	internalClotMaturity = math.max(internalClotMaturity, hemostaticTreatment * 0.92)
	local naturalHeal = mulTime / (canHealInternalBleed and 150 or 300) * internalClotMaturity
	naturalHeal = naturalHeal * (1 + txaHemostasis * 8 + internalHemostasis * 4)
	if owner:IsPlayer() and owner.GetTraitMultiplier then naturalHeal = naturalHeal * owner:GetTraitMultiplier("internal_bleed_recovery", 1) end
	local treatmentHeal = 0
	if internalBleedHeal > 0 then
		local treatmentRate = math.Clamp(0.35 + internalBleedHeal * 0.15, 0.35, 1.1)
		treatmentRate = treatmentRate * (0.8 + internalClotMaturity * 0.7)
		treatmentHeal = math.min(internalBleedHeal, mulTime * treatmentRate)
	end

	local treatmentApplied = math.min(bleedBeforeHeal, treatmentHeal)
	local naturalApplied = math.min(math.max(bleedBeforeHeal - treatmentApplied, 0), naturalHeal)
	org.internalBleed = math.max(bleedBeforeHeal - naturalApplied - treatmentApplied, 0)
	org.internalBleedHeal = math.max(internalBleedHeal - treatmentApplied, 0)
	if org.internalBleed <= 0 then org.internalBleedHeal = 0 end

	if bleed > 0 then org.blood = max(org.blood - bleed * mulTime * 100 * org.pulse / 70, 1) end

	org.gutNausea = hg.organism.GutNauseaLevel(org)
	if (org.internalBleed > 1 or org.pneumothorax > 0 or (org.hemothorax or 0) > 0.3 or org.gutNausea > 0.15) and org.blood > 0 and org.o2[1] > 0 then
		org.wantToVomit = org.wantToVomit or 0

		org.wantToVomit = org.wantToVomit + math.Rand(0, org.internalBleed * (1 + org.gutNausea) / 1000 + org.pneumothorax / 200 + (org.hemothorax or 0) / 150 + org.gutNausea / 150) * mulTime * 6.5
		
		if org.wantToVomit > 0.90 then
			//owner:Notify(about_to_puke[math.random(#about_to_puke)], 15, "internalbleed_pre")
		end
	end

	if org.wantToVomit > 1 then
		org.wantToVomit = 0

		if org.vomitTypeHeadTrauma then
			org.vomitTypeHeadTrauma = nil
			if math.random(6) == 1 then
				hg.organism.Vomit(owner)
			else
				hg.organism.VomitNormal(owner)
			end
		elseif org.gutNausea > 0.15 and org.internalBleed <= 1 and org.pneumothorax <= 0 and (org.hemothorax or 0) <= 0.3 then
			hg.organism.VomitNormal(owner)
		else
			hg.organism.Vomit(owner)
		end
	end

	org.bleed = (bleedoutspeed + bleedoutspeed2 + bleed)--в секунду

	local incapacitationEnabled = not hg.organism.IncapacitationEnabled or hg.organism.IncapacitationEnabled()
	-- Blood volume and tissue O2 never start the terminal OTRUB timer directly.
	-- Cerebral oxygen, brain/airway injury, cardiac arrest, and spinal failure do.
	local cerebralFailure = (org.brainoxygen or 1) < 0.16
	local ignoreBrainDamage = hg.organism.IsBrainDamageIgnored and hg.organism.IsBrainDamageIgnored(org)
	org.incapacitated = incapacitationEnabled and org.otrub and (cerebralFailure or (org.trachea >= 0.5 and org.needle <= 0) or org.heartstop or (org.spine3 >= 1) or (org.spine2 >= hg.organism.fake_spine2)) or false
	local incapReasons = {}
	if cerebralFailure then incapReasons[#incapReasons + 1] = "brainO2<0.16" end
	if org.trachea >= 0.5 and org.needle <= 0 then incapReasons[#incapReasons + 1] = "trachea" end
	if org.heartstop then incapReasons[#incapReasons + 1] = "heartstop" end
	if org.spine3 >= 1 then incapReasons[#incapReasons + 1] = "spine3" end
	if org.spine2 >= hg.organism.fake_spine2 then incapReasons[#incapReasons + 1] = "spine2" end
	org.incapReason = #incapReasons > 0 and table.concat(incapReasons, ",") or nil

	local noNeedle = org.needle <= 0
	local tracheaBlocking = org.trachea > 0.5 and noNeedle
	local tracheaNoO2Regen = org.trachea > 0.5 and (org.o2.curregen or 0) <= 0

	if (not ignoreBrainDamage and org.brain > 0.55) or (org.heart > 0.6) or tracheaBlocking or tracheaNoO2Regen then
		org.critical = true
	else
		org.critical = false
	end

	org.bleed = (bleedoutspeed + bleedoutspeed2 + bleed)
	org.venousBleed = bleedoutspeed
	org.arterialBleed = bleedoutspeed2
	org.woundBleedRates = woundBleedRates
	org.arterialWoundBleedRates = arterialWoundBleedRates
	org.internalBleedRate = bleed
	if org.bleed > 0 or org.blood < bloodBeforeLoss then org.lastBleedTime = now end
	local recoveryTime = math.max(now - (org.lastBleedTime or now) - 15, 0)
	local recoveryBoost = 1 + 0.75 * (1 - math.exp(-recoveryTime / 60))
	local regenRate = (hg.organism.config and hg.organism.config.BLOOD_REGEN_RATE_ML_S) or 4.6
	local regenerationMul = math.Clamp(tonumber(org.blood_regeneration_multiplier) or 1, 0.1, 2)
	local hemorrhageRegenMul = org.bleed > 0.2 and 0 or 1
	local internalBleedRegenMul = 1 - math.Clamp(math.max(tonumber(org.internalBleed) or 0, 0) / 1.5, 0, 1)
	hemorrhageRegenMul = hemorrhageRegenMul * internalBleedRegenMul
	org.bloodRegenRate = org.alive and not org.heartstop and org.pulse > 5 and org.blood < org.maxblood and regenRate * regenerationMul * recoveryBoost * hemorrhageRegenMul or 0
	if org.bloodRegenRate > 0 then org.blood = min(org.blood + mulTime * org.bloodRegenRate, org.maxblood) end
	if hg.organism.UpdateVitalHealthToll then
		hg.organism.UpdateVitalHealthToll(owner, org, mulTime)
	end
	updateHoldWound(org)
end

util.AddNetworkString("bloodsquirt2")
util.AddNetworkString("vomitsquirt2")
util.AddNetworkString("vomitConcussionMouth")
util.AddNetworkString("hg_organism_defecate")

local function GetVomitDecal()
	return math.random(6) == 1 and "Organism.VomitMedium" or "Organism.VomitSmall"
end

local function VomitDecalSpray(owner, ent, mat)
	if not IsValid(ent) or not mat then return end

	local basePos = mat:GetTranslation() + mat:GetAngles():Right() * 6 + mat:GetAngles():Forward() * 1
	local forward = mat:GetAngles():Right()
	local step = 0
	local steps = 4
	local timerName = "hg_vomit_decal_" .. owner:EntIndex() .. "_" .. math.floor(CurTime() * 1000) .. "_" .. math.random(1000, 9999)
	timer.Create(timerName, 0.025, steps, function()
		if not IsValid(owner) or not IsValid(ent) then timer.Remove(timerName) return end
		step = step + 1

		local spread = VectorRand(-0.14, 0.14)
		spread[3] = spread[3] * 0.3
		local dir = (forward * 0.58 + Vector(0, 0, -0.72) + spread):GetNormalized()
		local endPos = basePos + dir * (130 + step * 85)
		local tr = util.TraceLine({
			start = basePos,
			endpos = endPos,
			filter = {ent, owner, owner.FakeRagdoll},
			mask = MASK_SOLID_BRUSHONLY
		})

		if tr.Hit then
			util.Decal(GetVomitDecal(), tr.HitPos + tr.HitNormal, tr.HitPos - tr.HitNormal, tr.Entity)
		else
			local trDown = util.TraceLine({
				start = endPos,
				endpos = endPos + Vector(0, 0, -360),
				filter = {ent, owner, owner.FakeRagdoll},
				mask = MASK_SOLID_BRUSHONLY
			})

			if trDown.Hit then
				util.Decal(GetVomitDecal(), trDown.HitPos + trDown.HitNormal, trDown.HitPos - trDown.HitNormal, trDown.Entity)
			end
		end
	end)
end

local function applyVomitBloodLoss(org)
	org.blood = math.max((org.blood or hg.organism.normalBloodVolume or 5000) - 120, 1)
end

function hg.organism.Vomit(owner, snd)
	if !hg.IsValidPlayer(owner) then return end
	
	local org = owner.organism
	if not org then return end
	local ent = hg.GetCurrentCharacter(owner)
	if not IsValid(ent) then return end
	applyVomitBloodLoss(org)

	local bon = "ValveBiped.Bip01_Head1"
	local bone = ent:LookupBone(bon)
	local mat = bone and ent:GetBoneMatrix(bone)

	if not mat then return end

	local on_spine = mat:GetAngles():Right()[3] > 0.25
	if on_spine then
		org.vomitInThroat = true
	end

	owner:SetNetVar("vomiting", CurTime() + 1.5)

	ent:EmitSound(snd or "vomit/vomit5.ogg")
	
	local faceArmor = owner.armors and owner.armors.face and hg.armor and hg.armor.face and hg.armor.face[owner.armors.face]
	if faceArmor and faceArmor.voice_change then
		owner:SetNetVar("zableval_masku", true)
	else
		if !on_spine then
			net.Start("bloodsquirt2")
			net.WriteEntity(ent)
			net.WriteString(bon)
			net.WriteMatrix(mat)
			net.WriteVector(mat:GetTranslation() + mat:GetAngles():Right() * 6 + mat:GetAngles():Forward() * 1)
			net.WriteVector(mat:GetAngles():Right() * 2 * math.Clamp(org.pulse / 70, 0.4, 1))
			net.Broadcast()
		end
	end
end

function hg.organism.VomitConcussion(owner)
	if not hg.IsValidPlayer(owner) then return end

	local org = owner.organism
	local ent = hg.GetCurrentCharacter(owner)
	applyVomitBloodLoss(org)
	if not IsValid(ent) then return end

	local bon = "ValveBiped.Bip01_Head1"
	local bone = ent:LookupBone(bon)
	local mat = isnumber(bone) and bone >= 0 and ent:GetBoneMatrix(bone)
	if not mat then return end

	local onSpine = mat:GetAngles():Right()[3] > 0.25
	if onSpine then
		org.vomitInThroat = true
		return
	end

	owner:SetNetVar("vomiting", CurTime() + 1.5)
	ent:EmitSound("vomit/vomit5.ogg")

	if owner.armors and owner.armors.face and hg.armor.face[owner.armors.face].voice_change then
		owner:SetNetVar("zableval_masku", true)
		return
	end

	net.Start("vomitConcussionMouth")
		net.WriteEntity(ent)
		net.WriteString(bon)
		net.WriteMatrix(mat)
		net.WriteVector(mat:GetTranslation() + mat:GetAngles():Right() * 6 + mat:GetAngles():Forward())
		net.WriteVector(mat:GetAngles():Right() * 2 * math.Clamp((org.pulse or 0) / 70, 0.4, 1))
	net.SendPVS(mat:GetTranslation())
end

function hg.organism.VomitNormal(owner, snd)
	if !hg.IsValidPlayer(owner) then return end

	local org = owner.organism
	local ent = hg.GetCurrentCharacter(owner)

	local bon = "ValveBiped.Bip01_Head1"
	local bone = ent:LookupBone(bon)
	local mat = ent:GetBoneMatrix(bone)

	if not mat then return end

	local on_spine = mat:GetAngles():Right()[3] > 0.25
	if on_spine then
		org.vomitInThroat = true
	end

	owner:SetNetVar("vomiting", CurTime() + 1.5)
	org.disorientation = math.min((org.disorientation or 0) + 1.5, 6)
	org.consciousness = math.max((org.consciousness or 1) - 0.08, 0)
	applyVomitBloodLoss(org)

	ent:EmitSound(snd or "vomit/vomit5.ogg")

	if owner.armors and owner.armors.face and hg.armor.face[owner.armors.face].voice_change then
		owner:SetNetVar("zableval_masku", true)
	else
		if !on_spine then
			net.Start("vomitsquirt2")
			net.WriteEntity(ent)
			net.WriteString(bon)
			net.WriteMatrix(mat)
			net.WriteVector(mat:GetTranslation() + mat:GetAngles():Right() * 6 + mat:GetAngles():Forward() * 1)
			net.WriteVector(mat:GetAngles():Right() * 2 * math.Clamp(org.pulse / 70, 0.4, 1))
			net.Broadcast()

			local name = "hg_normal_vomit_" .. owner:EntIndex()
			timer.Create(name, 0.09, 2, function()
				if not IsValid(owner) then return end
				local entNow = hg.GetCurrentCharacter(owner)
				if not IsValid(entNow) then return end
				local boneNow = entNow:LookupBone(bon)
				if not boneNow then return end
				local matNow = entNow:GetBoneMatrix(boneNow)
				if not matNow then return end
				VomitDecalSpray(owner, entNow, matNow)
			end)
		end
	end
end

-- Judge's overdose client effect already has a matching decal receiver in this
-- branch. Keep the server event with the blood module that owns vomiting and
-- other expelled-fluid effects instead of loading the overlapping circulation
-- module from Judge.
function hg.organism.Defecate(owner)
	if !hg.IsValidPlayer(owner) then return end

	owner:EmitSound("snd_jack_hmcd_fart.ogg", 75)
	owner:ViewPunch(AngleRand(-0.3, 0.3))
	net.Start("hg_organism_defecate")
		net.WriteEntity(owner)
	net.SendPVS(owner:GetPos())
end

local CPR_VOMIT_CLEAR_CHANCE = 0.2

function hg.organism.CPRClearVomit(org)
	if not org.vomitInThroat then return false end
	if math.Rand(0, 1) > CPR_VOMIT_CLEAR_CHANCE then return false end

	local ply = org.owner
	if not IsValid(ply) then return false end

	local ent = hg.GetCurrentCharacter(ply)
	if not IsValid(ent) then return false end

	local bon = "ValveBiped.Bip01_Head1"
	local bone = ent:LookupBone(bon)
	local mat = bone and ent:GetBoneMatrix(bone)

	org.vomitInThroat = nil

	ply:EmitSound("zcitysnd/real_sonar/" .. (ThatPlyIsFemale(ply) and "female" or "male") .. "_cough" .. math.random(4) .. ".ogg")
	ply.phrCld = CurTime() + 2

	if mat then
		net.Start("bloodsquirt2")
		net.WriteEntity(ent)
		net.WriteString(bon)
		net.WriteMatrix(mat)
		net.WriteVector(mat:GetTranslation() + mat:GetAngles():Right() * 6 + mat:GetAngles():Forward())
		net.WriteVector(mat:GetAngles():Right() * 2 * math.Clamp((org.pulse or 0) / 70, 0.4, 1))
		net.Broadcast()
	end

	ent:EmitSound("vomit/vomit5.ogg")
	return true
end

function hg.organism.CoughBlood(org)
	local ply = org.owner
	if not IsValid(ply) then return end
	if math.random(5) == 1 then
		local phr = "zcitysnd/real_sonar/" .. (ThatPlyIsFemale(ply) and "female" or "male") .. "_cough" .. math.random(4) .. ".ogg"
		ply:EmitSound(phr)
		ply.phrCld = CurTime() + 2
		ply.lastPhr = phr

		local ent = hg.GetCurrentCharacter(ply)
		if not IsValid(ent) then return end
		local bon = "ValveBiped.Bip01_Head1"
		local bone = ent:LookupBone(bon)
		local mat = bone and ent:GetBoneMatrix(bone)
		if not mat then return end

		org.vomitInThroat = nil
		net.Start("bloodsquirt2")
		net.WriteEntity(ent)
		net.WriteString(bon)
		net.WriteMatrix(mat)
		net.WriteVector(mat:GetTranslation() + mat:GetAngles():Right() * 6 + mat:GetAngles():Forward())
		net.WriteVector(mat:GetAngles():Right() * 2 * math.Clamp((org.pulse or 0) / 70, 0.4, 1))
		net.Broadcast()

		ent:EmitSound("vomit/vomit5.ogg")
	end
end

function hg.organism.BloodDroplet2(owner, org, wound, dir, artery)
	hook.Run("HG_BloodParticleStartedDropping", owner, org, wound, dir, artery)
end
