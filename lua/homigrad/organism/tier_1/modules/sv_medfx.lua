hg.MedFX = hg.MedFX or {}
local MedFX = hg.MedFX

local Clamp, Approach, max, min = math.Clamp, math.Approach, math.max, math.min

local ATROPINE_HEART_RATE = 45
local ATROPINE_PULSE_BOOST = 0.4
local ATROPINE_DECAY = 120
local MILDRONATE_SECONDS = 150
local MIDAZOLAM_SECONDS = 200
local MIDAZOLAM_MAX = 2.5
local CHLORHEXIDINE_SECONDS = 420

local ANTIBIOTICS = {
	amoxicillin = {key = "amoxicillinUntil", dose = 240, cap = 540, skin = 0.35, internal = 1, simple = 1.5, nausea = 0.3, seed = 0.6},
	cephalexin = {key = "cephalexinUntil", dose = 120, cap = 300, skin = 1.3, internal = 0.25, simple = 0.35, nausea = 0, seed = 0.15},
}

local KITS = {
	car = {bleed = 30, tissue = 8, pain = 8, antiseptic = 0},
	salewa = {bleed = 40, tissue = 12, pain = 12, antiseptic = 0},
	afak = {bleed = 50, tissue = 16, pain = 16, antiseptic = 0},
	grizzly = {bleed = 60, tissue = 22, pain = 20, antiseptic = 120},
	aptechka = {bleed = 80, tissue = 30, pain = 25, antiseptic = 240},
}

local function dirty(org)
	if IsValid(org.owner) then org.owner.fullsend = true end
end

local function extend(org, profile)
	local now = CurTime()
	org[profile.key] = min(max(org[profile.key] or 0, now) + profile.dose, now + profile.cap)
	if profile.nausea > 0 then org.wantToVomit = (org.wantToVomit or 0) + profile.nausea end
end

function MedFX.GetSeedMul(org)
	local now = CurTime()
	local mul = 1
	for _, profile in pairs(ANTIBIOTICS) do
		if (org[profile.key] or 0) > now then mul = min(mul, profile.seed) end
	end
	return mul
end

function MedFX.GetToxinPotency(org)
	local now = CurTime()
	local potency = 0
	for _, profile in pairs(ANTIBIOTICS) do
		if (org[profile.key] or 0) > now then potency = max(potency, profile.simple) end
	end
	return potency
end

function MedFX.Atropine(org, dose)
	org.atropine = min((org.atropine or 0) + (dose or 1), 1.5)
	org.wantToVomit = max((org.wantToVomit or 0) - (dose or 1), 0)

	for index = 1, 4 do
		org["poison" .. index] = nil
		org["poison" .. index .. "notificate"] = nil
	end
	org.Poison_KCN = nil
	if istable(org.o2) and (org.o2.regen or 0) <= 0 then org.o2.regen = 4 end

	dirty(org)
end

function MedFX.Mildronate(org)
	org.mildronateUntil = CurTime() + MILDRONATE_SECONDS
	org.heart = max((org.heart or 0) - 0.2, 0)
	org.heartStrain = max((org.heartStrain or 0) - 0.3, 0)
	org.ischemia = max((org.ischemia or 0) - 0.4, 0)
	if org.heartstop then
		org.epinephrineResuscitationUntil = max(org.epinephrineResuscitationUntil or 0, CurTime() + 15)
		if hg.organism.TryRestartHeartWithResuscitation then hg.organism.TryRestartHeartWithResuscitation(org) end
	end

	dirty(org)
end

function MedFX.Amoxicillin(org)
	extend(org, ANTIBIOTICS.amoxicillin)
	dirty(org)
end

function MedFX.Cephalexin(org)
	extend(org, ANTIBIOTICS.cephalexin)
	dirty(org)
end

function MedFX.Chlorhexidine(org)
	local now = CurTime()
	org.antisepticUntil = max(org.antisepticUntil or 0, now) + CHLORHEXIDINE_SECONDS
	org.infection = max((tonumber(org.infection) or 0) - 0.25, 0)
	org.medical_infection = max((tonumber(org.medical_infection) or 0) - 0.3, 0)
	if hg.WashBloodDecals and IsValid(org.owner) then hg.WashBloodDecals(org.owner, 0.7) end
	dirty(org)
end

function MedFX.Kit(org, name)
	local kit = KITS[name]
	if not kit then return end

	local budget = kit.bleed
	for _, wound in ipairs(org.wounds or {}) do
		if budget <= 0 then break end
		local size = tonumber(wound[1]) or 0
		if size > 0 then
			local healed = min(size, budget)
			budget = budget - healed
			wound[1] = size - healed
			org.bleed = max((org.bleed or 0) - healed, 0)
			if hg.SimpleHealth and hg.SimpleHealth.OnWoundHealed then hg.SimpleHealth.OnWoundHealed(org, wound, healed / size) end
		end
	end

	for index = #(org.wounds or {}), 1, -1 do
		if (tonumber(org.wounds[index][1]) or 0) <= 0 then table.remove(org.wounds, index) end
	end

	if org.simpleMode and hg.SimpleHealth then
		hg.SimpleHealth.Heal(org, "brute", kit.tissue)
		hg.SimpleHealth.Heal(org, "burn", kit.tissue * 0.5)
	elseif hg.SoftTissue then
		hg.SoftTissue.Heal(org, "brute", nil, kit.tissue)
		hg.SoftTissue.Heal(org, "burn", nil, kit.tissue * 0.5)
	end

	org.painadd = max((org.painadd or 0) - kit.pain, 0)
	if kit.antiseptic > 0 then org.antisepticUntil = max(org.antisepticUntil or 0, CurTime()) + kit.antiseptic end
	dirty(org)
end

function MedFX.Resuscitate(org)
	if org.simpleMode and hg.SimpleHealth then
		hg.SimpleHealth.Heal(org, "oxy", 90)
	end

	if hg.organism.RestoreSupportedOxygen then
		hg.organism.RestoreSupportedOxygen(org, 0.5, {
			artificialSupport = true,
			oxygen = 10, oxygenTarget = 22,
			bodyoxygen = 0.4, bodyoxygenTarget = 0.7,
			brainoxygen = 0.4, brainoxygenTarget = 0.7,
			myocardialOxygen = 0.4, myocardialOxygenTarget = 0.7,
			hypoxiaTime = 2, severeHypoxiaTime = 1
		})
	end

	dirty(org)
end

function MedFX.Dexpanthenol(org)
	if org.simpleMode and hg.SimpleHealth then
		hg.SimpleHealth.Heal(org, "brute", 30)
		hg.SimpleHealth.Heal(org, "burn", 75)
	elseif hg.SoftTissue then
		hg.SoftTissue.Heal(org, "brute", nil, 20)
		hg.SoftTissue.Heal(org, "burn", nil, 50)
	end

	org.painadd = max((org.painadd or 0) - 10, 0)
	dirty(org)
end

function MedFX.Midazolam(org)
	org.midazolam = min((org.midazolam or 0) + 1, MIDAZOLAM_MAX)
	org.brain = max((tonumber(org.brain) or 0) - 0.01, 0)
	org.panicattackadd = max((tonumber(org.panicattackadd) or 0) - 0.5, 0)
	org.fear = max((tonumber(org.fear) or 0) - 0.3, 0)
	org.anger = max((tonumber(org.anger) or 0) - 0.3, 0)
	org.adrenalineAdd = min(org.adrenalineAdd or 0, 0)
	if hg.organism.SuppressSeizure then hg.organism.SuppressSeizure(org, 150) end
	dirty(org)
end

local function treatInfection(org, dt, skin, internal, simple)
	local infectionConfig = hg.organism.Infection and hg.organism.Infection.Config
	local pneumoniaConfig = hg.organism.Pneumonia and hg.organism.Pneumonia.Config
	if not infectionConfig then return end

	if skin > 0 then
		org.infection = Approach(tonumber(org.infection) or 0, 0, dt * infectionConfig.antibioticInfectionClear * skin)
		org.medical_infection = Approach(tonumber(org.medical_infection) or 0, 0, dt / 30 * skin)
	end

	if internal > 0 then
		org.sepsisSource = Approach(tonumber(org.sepsisSource) or 0, 0, dt * infectionConfig.antibioticSourceClear * internal)
		if pneumoniaConfig then
			org.pneumonia = Approach(tonumber(org.pneumonia) or 0, 0, dt * pneumoniaConfig.antibioticClear * internal)
		end
		if not org.simpleMode then
			org.hemotransfusionshock = max((tonumber(org.hemotransfusionshock) or 0) - dt * infectionConfig.antibioticSepsisClear * internal, 0)
		end
	end

	if org.simpleMode and simple > 0 and hg.SimpleHealth and hg.SimpleHealth.GetState then
		local state = hg.SimpleHealth.GetState(org)
		if state and state.contamination then
			state.contamination = max(state.contamination - dt * infectionConfig.simpleAntibioticClear * simple, 0)
		end
	end
end

hook.Add("Org Think", "zc_medfx_think", function(owner, org, dt)
	if not org or not org.alive then return end
	dt = tonumber(dt) or 0
	local now = CurTime()

	local atropine = org.atropine or 0
	org.drugHeartRate = atropine * ATROPINE_HEART_RATE
	org.drugPulseBoost = atropine * ATROPINE_PULSE_BOOST
	if atropine > 0 then
		org.atropine = max(atropine - dt / ATROPINE_DECAY, 0)
	end

	for _, profile in pairs(ANTIBIOTICS) do
		if (org[profile.key] or 0) > now then
			treatInfection(org, dt, profile.skin, profile.internal, profile.simple)
		end
	end

	if (org.mildronateUntil or 0) > now and not org.heartstop then
		org.ischemia = Approach(org.ischemia or 0, 0, dt / 15)
		org.heartStrain = Approach(org.heartStrain or 0, 0, dt / 40)
		org.heart = Approach(org.heart or 0, 0, dt / 200)
		org.myocardialOxygen = min((org.myocardialOxygen or 1) + dt * 0.03, 1)
	end

	local midazolam = org.midazolam or 0
	if midazolam > 0 then
		org.midazolam = max(midazolam - dt / MIDAZOLAM_SECONDS, 0)
		org.panicattackadd = Approach(tonumber(org.panicattackadd) or 0, 0, dt * 0.1 * midazolam)
		org.fear = Approach(tonumber(org.fear) or 0, 0, dt * 0.05 * midazolam)
		org.anger = Approach(tonumber(org.anger) or 0, 0, dt * 0.05 * midazolam)
		org.adrenalineAdd = min(org.adrenalineAdd or 0, 0)

		if midazolam > 1 then
			org.disorientation = max(tonumber(org.disorientation) or 0, (midazolam - 1) * 0.15)
		end

		if midazolam > 1.8 then
			org.consciousness = Approach(org.consciousness or 1, 0.7, dt * 0.05)
			if (org.painkiller or 0) >= 2 and istable(org.o2) then
				org.o2[1] = max((org.o2[1] or 0) - dt * midazolam * 0.8, 0)
			end
		end
	end
end)

hook.Add("Org Clear", "zc_medfx_clear", function(org)
	if type(org) ~= "table" then return end
	org.atropine = 0
	org.amoxicillinUntil = 0
	org.cephalexinUntil = 0
	org.mildronateUntil = 0
	org.midazolam = 0
	org.drugHeartRate = 0
	org.drugPulseBoost = 0
end)
