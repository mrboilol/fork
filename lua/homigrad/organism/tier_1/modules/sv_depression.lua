local max, min, Clamp, Approach = math.max, math.min, math.Clamp, math.Approach
hg.organism.module.depression = {}
local module = hg.organism.module.depression
local hg_depression = CreateConVar("hg_depression", "1", FCVAR_ARCHIVE + FCVAR_REPLICATED + FCVAR_NOTIFY, "Enable depression and its mechanics", 0, 1)
local depression_happiness_cost = 1.5

local depression_max = 1
local depression_drain_time = 210
local depression_drain_calm_mul = 3
local depression_drain_treated_mul = 3.5
local depression_treated_gain_mul = 0.25
local depression_cotard_gain = 0.012
local depression_held_drain_mul = 3
local life_hold = {
	adrenalineStart = 0.3,
	adrenalineFull = 1,
	dyingMin = 0.05,
	grace = 30,
	graceHappiness = 45,
	fade = 40,
	recoverMul = 2,
	treatmentRelief = 30,
	surge = 1,
	surgeCap = 1.2,
	surgeCooldown = 120,
}
local depression_wake_relief = 0.2
local depression_wake_relief_time = 35
local depression_untreated_bleed_delay = 45
local depression_stages = {0.25, 0.6, 0.85}
local depression_succumb_max = 0.3
local depression_calm_dying = 0.2
local depression_panic_strain = {
	suppressedPanic = 0.12,
	suppressedStart = 6,
	suppressedRamp = 10,
	suppressedGain = 0.045,
	overPanic = 0.6,
	overGain = 0.07,
	recoverMul = 2,
}

local depression_stage_cooldown = 30
local depression_after_panic_window = 60
local depression_dark_thought_min = 45
local depression_dark_thought_max = 120
local depression_thought_pools = {
	fight = {
		{"How are they winning!?", "I can't keep up with this...", "This is bad..."},
		{"Nothing's working... why is NOTHING working?!", "They're going to kill me. They're really going to kill me.", "Why isn't anything working!?"},
		{"I can't win this... I'm done for.", "Nothing I do is changing anything.", "Why is this even happening to me?"},
	},
	grief = {
		{"Holy shit.. I just saw them die...","I'm next aren't I?", "They just died in front of me..."},
		{"Jesus christ.. He just died...", "I keep seeing their face...", "Oh god- I just saw them fucking die..."},
		{"They're gone... they're really gone.", "I can't stop picturing it.", "I should have been able to do something."},
	},
	guilt = {
		{"WHAT THE FUCK DID I JUST DO.", "I DIDN'T MEAN TO DO THAT!", "THAT WAS ME WASN'T IT!?"},
		{"I KILLED THEM. I JUST KILLED THEM.", "WHAT IS WRONG WITH ME", "DID I JUST KILL MY FRIEND?"},
		{"WHY THE FUCK DID I DO THAT!?", "THEY'RE GONE BECAUSE OF ME", "HOW WILL I EVER LIVE WITH THIS"},
	},
	recovery = {
		{"I feel a little better... I think I'm going to be okay.", "The weight is lifting... slowly.", "Breathe... Just breathe..."},
		{"I can think again... it's not as dark as it was.", "My mind feels a little less cluttered...", "I feel a little happier now..."},
		{"I'm not that far down anymore... I can hold on.", "It's easing... a bit.", "Maybe I have a chance."},
	},
	aftermath = {
		{"My mind feels a little more clear...", "That was way too close...", "I need a second..."},
		{"Next time I won't be this lucky...", "I can't get it out of my head...", "I almost died back there. I ALMOST DIED."},
		{"I can't keep doing this...", "I won't survive the next one...", "Why am I even still trying..."},
	},
}

local function isDepressionImmune(org)
	local owner = org and org.owner

	return IsValid(owner) and owner.HasTrait and owner:HasTrait("apathetic")
end

local GOOD_EMOTION_IDS = {
	witness_hope = true,
	witness_relief = true,
	buddy_heal = true,
	emotion_chance = true,
	emotion_disarm = true,
}
local GOOD_EMOTION_COLOR = Color(110, 170, 255)

local function showDepressionThought(owner, text, duration, id)
	local clr = GOOD_EMOTION_IDS[id] and GOOD_EMOTION_COLOR or nil
	if owner:GetInfoNum("hg_newthoughts", 0) > 0 then
		owner:Thought(text, duration, id, 0, clr)
	else
		owner:Notify(text, duration, id, 0, nil, clr)
	end
end

function hg.organism.EmotionThought(owner, text, duration, id)
	if not IsValid(owner) or not owner:IsPlayer() or not owner:Alive() then return end
	local now = CurTime()
	local K = hg.PsycheCombat
	if K and owner.hgLastEmotionText == text and now - (owner.hgLastEmotionTime or 0) < K.thoughtRepeatWindow then return end
	owner.hgLastEmotionText = text
	owner.hgLastEmotionTime = now

	showDepressionThought(owner, text, duration, id)
end

module[1] = function(org)
	org.depression = 0
	org.depressionadd = 0
	org.depressionCause = nil
	org.depressionHopeless = nil
	org.depressionSuccumb = 0
	org.hopelessO2Mul = nil
	org.depressionThoughtStage = nil
	org.depressionNextStageThought = nil
	org.depressionNextDarkThought = nil
	org.depressionWakeReliefUntil = nil
	org.depressionUntreatedBleedSince = nil
	org.depressionTreatmentUntil = nil
	org.depressionWasUnconscious = false
	org.dyingFor = 0
	org.willToLive = 0
	org.dyingInstinctNext = nil
end

function hg.organism.RecordDepressionTreatment(org, failed)
	if not org then return end
	if isDepressionImmune(org) then return end

	org.depressionTreatmentUntil = CurTime() + depression_untreated_bleed_delay
	org.depressionUntreatedBleedSince = nil
	if failed then
		org.depressionWakeReliefUntil = nil
	else
		org.dyingFor = max((org.dyingFor or 0) - life_hold.treatmentRelief, 0)
	end
end

local function applyWakeRelief(org)
	if (org.bleed or 0) <= 0 and (org.internalBleed or 0) <= 0 then return end

	org.depression = max((org.depression or 0) - depression_wake_relief, 0)
	org.depressionWakeReliefUntil = CurTime() + depression_wake_relief_time
	org.depressionUntreatedBleedSince = nil
	org.depressionTreatmentUntil = CurTime() + depression_wake_relief_time
end

local function getDyingLevel(org)
	local blood = Clamp((4000 - (org.blood or 5000)) / 1500, 0, 1)
	local bleed = Clamp(((org.bleed or 0) - 2) / 8, 0, 1)
	local o2 = Clamp((18 - (org.o2 and org.o2[1] or 30)) / 12, 0, 1)
	local fading = Clamp((0.7 - (org.consciousness or 1)) / 0.4, 0, 1)
	local internal = (org.internalBleed or 0) > 0.5 and 0.5 or 0

	return max(blood, bleed, o2, fading, internal)
end
hg.organism.GetDyingLevel = getDyingLevel

function hg.organism.GetLifeHold(org)
	if not org then return 0 end
	local pumped = Clamp(((org.adrenaline or 0) - life_hold.adrenalineStart) / (life_hold.adrenalineFull - life_hold.adrenalineStart), 0, 1)

	return max(pumped, org.willToLive or 0)
end

local function updateWillToLive(org, dying, timeValue)
	local dyingFor = org.dyingFor or 0

	if dying <= life_hold.dyingMin then
		org.dyingFor = max(dyingFor - timeValue * life_hold.recoverMul, 0)
		org.willToLive = 0
		return
	end

	if not org.otrub then
		local now = CurTime()
		if dyingFor <= 0 and now >= (org.dyingInstinctNext or 0) and now >= (org.betaBlockerUntil or 0) then
			local current = org.adrenalineAdd or 0
			if current >= 0 and current < life_hold.surgeCap then
				org.dyingInstinctNext = now + life_hold.surgeCooldown
				org.adrenalineAdd = min(current + life_hold.surge * hg.organism.GetAdrenalineGainMul(org), life_hold.surgeCap)
			end
		end

		dyingFor = min(dyingFor + timeValue, life_hold.grace + life_hold.graceHappiness + life_hold.fade)
		org.dyingFor = dyingFor
	end

	local grace = life_hold.grace + life_hold.graceHappiness * Clamp(tonumber(org.goodmood) or 0, 0, 1)
	org.willToLive = 1 - Clamp((dyingFor - grace) / life_hold.fade, 0, 1)
end

local function getTreatment(org)
	if CurTime() < (org.betaBlockerUntil or 0) then return 1 end

	return Clamp(max(org.analgesia or 0, (org.painkiller or 0) * 0.4), 0, 1)
end

local function getStage(dep)
	for i = #depression_stages, 1, -1 do
		if dep >= depression_stages[i] then return i end
	end

	return 0
end

local function clearDepression(owner, org)
	org.depression = 0
	org.depressionadd = 0
	org.depressionCause = nil
	org.depressionHopeless = nil
	org.depressionSuccumb = 0
	org.hopelessO2Mul = nil
	org.depressionThoughtStage = nil
	org.depressionNextStageThought = nil
	org.depressionNextDarkThought = nil
	org.depressionUntreatedBleedSince = nil
	org.depressionPanicStrain = nil
end

local function updateDepressionThoughts(owner, org, dying, inFight)
	local now = CurTime()
	if org.panicattackActive then
		org.depressionPanicSeen = now
	end
	local stage = getStage(org.depression or 0)
	local shown = org.depressionThoughtStage or 0
	if stage < shown then
		org.depressionThoughtStage = stage
		if not org.otrub and now >= (org.depressionNextStageThought or 0) then
			org.depressionNextStageThought = now + depression_stage_cooldown
			local recovery = depression_thought_pools.recovery[stage + 1]
			showDepressionThought(owner, recovery[math.random(#recovery)], 6, "depression_recovery")
		end
		return
	end
	if stage == 0 or org.otrub then return end

	local afterPanic = not org.panicattackActive and now - (org.depressionPanicSeen or -1000) < depression_after_panic_window

	local cause = org.depressionCause
	local context = dying >= 0.35 and "dying" or inFight and "fight" or afterPanic and "aftermath" or depression_thought_pools[cause] and cause or "aftermath"
	local pool = (context == "dying" and hg.DepressionDyingThoughts or depression_thought_pools[context])[stage]

	if stage > shown and now >= (org.depressionNextStageThought or 0) then
		org.depressionThoughtStage = stage
		org.depressionNextStageThought = now + depression_stage_cooldown
		org.depressionNextDarkThought = now + math.Rand(depression_dark_thought_min, depression_dark_thought_max)
		showDepressionThought(owner, pool[math.random(#pool)], 6, "depression_stage")
	elseif now >= (org.depressionNextDarkThought or now + 1) then
		org.depressionNextDarkThought = now + math.Rand(depression_dark_thought_min, depression_dark_thought_max)
		showDepressionThought(owner, pool[math.random(#pool)], 6, "depression_dark")
	end
end

module[2] = function(owner, org, timeValue)
	if isDepressionImmune(org) then
		clearDepression(owner, org)
		return
	end

	if not org.alive then return end
	if org.heartstop then return end
	if org.depressionWasUnconscious and not org.otrub then
		applyWakeRelief(org)
	end
	org.depressionWasUnconscious = org.otrub and true or false

	local now = CurTime()
	local dying = getDyingLevel(org)
	local treatment = getTreatment(org)
	local inFight = (org.panicGunfightUntil or 0) > now or (org.hgLosing or 0) > 0
	local add = 0
	updateWillToLive(org, dying, timeValue)
	local hold = hg.organism.GetLifeHold(org)

	if (org.depressionadd or 0) > 0 then
		local applied = min(org.depressionadd, timeValue / 5)
		org.depressionadd = max(org.depressionadd - applied, 0)
		add = add + applied
	end

	local strainConfig = depression_panic_strain
	local panic = Clamp(tonumber(org.panicattack) or 0, 0, 1)
	local strain = org.depressionPanicStrain or 0
	if not org.otrub and (org.panicGunfightUntil or 0) > now and panic >= strainConfig.suppressedPanic then
		strain = strain + timeValue
	else
		strain = max(strain - timeValue * strainConfig.recoverMul, 0)
	end
	org.depressionPanicStrain = strain
	if not org.otrub then
		add = add + strainConfig.suppressedGain * Clamp((strain - strainConfig.suppressedStart) / strainConfig.suppressedRamp, 0, 1) * timeValue
		add = add + strainConfig.overGain * Clamp((panic - strainConfig.overPanic) / (1 - strainConfig.overPanic), 0, 1) * timeValue
		if add > 0 and not org.depressionCause then org.depressionCause = "fight" end
	end

	add = add * (1 - hold)
	if (org.cotard or 0) > 0 then
		add = add + depression_cotard_gain * org.cotard * timeValue
	end
	add = add * Lerp(treatment, 1, depression_treated_gain_mul)

	if now < (org.depressionWakeReliefUntil or 0) then
		add = 0
	end
	if add > 0 and hg.organism.ShieldEmotion then
		add = hg.organism.ShieldEmotion(org, add, depression_happiness_cost)
	end
	if add > 0 then
		org.panicattackadd = max((org.panicattackadd or 0) - add, 0)
		org.panicattack = max((org.panicattack or 0) - add, 0)
	end

	org.depression = Clamp((org.depression or 0) + add, 0, depression_max)

	local drainRate = timeValue / depression_drain_time
	if not inFight and dying < depression_calm_dying and not org.otrub then
		drainRate = drainRate * depression_drain_calm_mul
	end
	drainRate = drainRate * Lerp(treatment, 1, depression_drain_treated_mul)
	drainRate = drainRate * Lerp(Clamp(tonumber(org.goodmood) or 0, 0, 1), 1, 1.75)
	drainRate = drainRate * Lerp(hold, 1, depression_held_drain_mul)
	if org.superfighter then
		drainRate = drainRate * 4
	end

	org.depression = max((org.depression or 0) - drainRate, 0)

	local dep = org.depression
	org.depressionHopeless = nil
	org.hopelessO2Mul = nil
	org.depressionSuccumb = Clamp((dep - depression_stages[1]) / (depression_stages[3] - depression_stages[1]), 0, 1) * depression_succumb_max

	if owner:IsPlayer() then
		updateDepressionThoughts(owner, org, dying, inFight)
	end
end

function hg.organism.GetWitnessTrauma(org)
	local trauma = org and tonumber(org.witnessTrauma) or 0
	if trauma <= 0 then return 0 end
	return trauma * math.exp(-(CurTime() - (org.witnessTraumaAt or 0)) / hg.PsycheCombat.noDepressionTraumaDecay)
end

function hg.organism.AddDepression(org, amount, cause)
	if not org then return 0 end
	if isDepressionImmune(org) then
		org.depression = 0
		org.depressionadd = 0
		return 0
	end
	if not isnumber(amount) or amount <= 0 then return org.depressionadd or 0 end
	if hg.GetPsycheTraining then amount = amount * Lerp(hg.GetPsycheTraining(org.owner), 1, hg.PsycheCombat.trainedDepressionMul) end
	if org.buddyNear and hg.Buddy then amount = amount * (1 - hg.Buddy.Config.moodResist) end

	if not hg_depression:GetBool() and cause and cause ~= "dying" then
		local K = hg.PsycheCombat
		local current = org.adrenalineAdd or 0
		if current >= 0 and current < K.noDepressionSurgeCap then
			org.adrenalineAdd = min(current + amount * K.noDepressionSurge, K.noDepressionSurgeCap)
		end
		org.goodmood = max(Clamp(tonumber(org.goodmood) or 1, 0, 1) - amount * K.noDepressionHappinessCost * (1 - hg.organism.GetLifeHold(org)), 0)
		org.witnessTrauma = min(hg.organism.GetWitnessTrauma(org) + amount * K.noDepressionTraumaGain, 1)
		org.witnessTraumaAt = CurTime()
	end

	org.depressionadd = Clamp((org.depressionadd or 0) + amount, 0, depression_max)
	if cause then org.depressionCause = cause end

	return org.depressionadd
end