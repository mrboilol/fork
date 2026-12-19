
local allowedchars = {
	"ah",
	"AH",
	"ghh",
	"GH",
	"AHHH",
}

local hg_showthoughts = ConVarExists("hg_showthoughts") and GetConVar("hg_showthoughts") or CreateClientConVar("hg_showthoughts", "1", true, true, "Show the thoughts of your character", 0, 1)

function hg.IsActivelyBleeding(org)
	return istable(org) and (tonumber(org.bleed) or 0) > 0.2
end

function string.Random(length)
	local length = tonumber(length)

    if length < 1 then return end

    local result = {}

    for i = 1, length do
        result[i] = allowedchars[math.random(#allowedchars)]
    end

    return table.concat(result)
end

function hg.nothing_happening(ply)
	if not IsValid(ply) then return end

	return ply.organism and ply.organism.fear < -0.6
end

function hg.fearful(ply)
	if not IsValid(ply) then return end

	local org = ply.organism
	return org and (org.fear or 0) > 0.5 and (org.adrenaline or 0) > 0.5
end

function hg.situation_fear(ply)
	if not IsValid(ply) then return end

	local org = ply.organism
	return org and (org.fear or 0) > 0.75 and (org.adrenaline or 0) > 0.5
end

local function isNearDeath(org)
	return org.fibrillation
		or (tonumber(org.brainoxygen) or 1) < 0.3
		or (tonumber(org.pulse) or 70) < 30
		or (tonumber(org.bloodPressure) or 90) < 40
		or (tonumber(org.myocardialOxygen) or 1) < 0.35
end

function hg.likely_to_phrase(ply)
	local org = ply.organism

	local pain = org.pain
	local brain = org.brain
	local blood = org.blood
	local fear = org.fear
	local panicattack = org.panicattack or 0
	local arrhythmia = org.arrhythmia or 0
	local temperature = org.temperature
	local o2 = org.o2 and org.o2[1] or 30
	local bleedingOut = hg.IsActivelyBleeding(org)
	local bleedoutStartBlood = hg.organism.BLEEDOUT_START_BLOOD or 2500
	local bleedoutDeathBlood = hg.organism.BLEEDOUT_DEATH_BLOOD or 2000
	local terminalBloodLoss = blood <= bleedoutDeathBlood
	local boneThoughtAge = org.just_damaged_bone and (CurTime() - org.just_damaged_bone)
	local broken_dislocated = boneThoughtAge and boneThoughtAge >= 0 and boneThoughtAge <= 8
	local adrenaline = org.adrenaline or 0

	local fearBoost = (fear > 0.75 and adrenaline > 0.5) and 2.0 or 0

	-- Terminal states need thoughts quickly.  They commonly force unconsciousness
	-- before the normal low-blood cadence can reach its next phrase.
	return (org.heartstop) and 6
		or (o2 <= 12) and 6
		or terminalBloodLoss and 4.5
		or isNearDeath(org) and 5
		or (o2 <= 22) and 1.5
		or (bleedingOut and blood <= bleedoutStartBlood and blood > bleedoutDeathBlood) and 4
		or (bleedingOut and blood <= bleedoutDeathBlood) and 3
		or (broken_dislocated) and 5
		or (pain > 65) and 5
		or (panicattack > 0.55 and 1.2)
		or (panicattack > 0.3 and 0.55)
		or (panicattack > 0.1 and 0.2)
		or (temperature < 35 and (temperature < 31 and 1.25 or 0.65))
		or (temperature > 38 and (temperature >= 40 and 1.25 or 0.65))
		or (blood <= bleedoutStartBlood and 0.3)
		or (fearBoost > 0 and fearBoost)
		or (brain > 0.1 and brain * 5)
		or (fear < -0.5 and 0.05)
		or -0.1
end

function IsAimedAt(ply)
    return ply.aimed_at or 0
end

local DYING_POOLS = {
	near_death_light = true,
	near_death_moderate = true,
	near_death_severe = true,
	near_death_positive = true,
}

local STATUS_KEY_BY_POOL = {
	panic_attack = "panicattack",
	panic_anxious = "panicattack",
	panic_uneasy = "panicattack",
	panic_fight = "panicattack",
	panic_flight = "panicattack",
	fear = "fear",
	fear_ironic = "fear",
	fear_situation = "fear",
	aimed_at = "threatened",
}

local function get_status_message(ply)
	if not IsValid(ply) then
		if CLIENT then
			ply = lply
		else
			return
		end
	end

	local nomessage = hook.Run("HG_CanThoughts", ply) --ply.PlayerClassName == "Gordon" || ply.PlayerClassName == "Combine"
	if nomessage ~= nil and nomessage == false then return "" end

    if ply:GetInfoNum("hg_showthoughts", 1) == 0 then return "" end

	local org = ply.organism
	
	if not org or not org.brain then return "" end

	local pain = org.pain
	local brain = org.brain
	local temperature = org.temperature
	local blood = org.blood or 5000
	local hungry = org.hungry
	local thirst = org.thirst
	local goodmood = org.goodmood
	local panicattack = org.panicattack or 0
	local boneThoughtAge = org.just_damaged_bone and (CurTime() - org.just_damaged_bone)
	local broken_dislocated = boneThoughtAge and boneThoughtAge >= 0 and boneThoughtAge <= 8
	local o2 = org.o2 and org.o2[1] or 30
	local bleedingOut = hg.IsActivelyBleeding(org)
	local bleedoutStartBlood = hg.organism.BLEEDOUT_START_BLOOD or 2500
	local bleedoutDeathBlood = hg.organism.BLEEDOUT_DEATH_BLOOD or 2000
	local terminalBloodLoss = blood <= bleedoutDeathBlood
	local fear = org.fear or 0
	local adrenaline = org.adrenaline or 0
	local demeanor = hg.Thoughts.GetDemeanor(ply)
	local positive_thinking = demeanor and demeanor.id == "hopeful"

	if broken_dislocated and org.just_damaged_bone then
        org.just_damaged_bone = nil
    end
	
	local broken_notify = (hg.IsLimbFractured(org, "rarm")) or (hg.IsLimbFractured(org, "larm")) or (hg.IsLimbFractured(org, "rleg")) or (hg.IsLimbFractured(org, "lleg"))
	local dislocated_notify = org.rarmdislocation or org.larmdislocation or org.rlegdislocation or org.llegdislocation
	local after_unconscious_notify = org.after_otrub
	local heartbeat = org.heartbeat or 70
	local nearDeath = isNearDeath(org)

	if not isnumber(pain) then return "" end

	local poolId
	local statusThoughtKey

	if not (org.heartstop or nearDeath or o2 <= 22 or terminalBloodLoss or (bleedingOut and blood <= bleedoutStartBlood)) then
		org.dying_phrases_used = nil
	end

	if org.heartstop then
		poolId = "near_death_severe"
		statusThoughtKey = "heartstop"
	elseif o2 <= 12 then
		poolId = "near_death_severe"
		statusThoughtKey = "lowoxy"
	elseif nearDeath or terminalBloodLoss then
		poolId = terminalBloodLoss and "near_death_severe" or "near_death_moderate"
		statusThoughtKey = terminalBloodLoss and "blood2" or "neardeath"
	elseif o2 <= 22 then
		poolId = math.random(2) == 1 and "near_death_light" or "short_breath"
		statusThoughtKey = "lowoxy_mild"
	elseif bleedingOut and blood <= bleedoutStartBlood then
		poolId = "near_death_light"
		statusThoughtKey = "blood_mild"
	elseif pain > 100 then
		poolId = "pain_sharp"
		statusThoughtKey = "pain_severe"
	elseif pain > 75 then
		poolId = "pain_audible"
		statusThoughtKey = "pain"
	elseif o2 < 24 then
		poolId = "short_breath"
		statusThoughtKey = "shortbreath"
	elseif temperature < 35 then
		poolId = temperature < 29 and "numb" or temperature < 31 and "freezing" or "cold"
		statusThoughtKey = poolId
	elseif temperature > 38 then
		poolId = temperature >= 40 and "heatstroke" or "hot"
		statusThoughtKey = poolId
	elseif ((bleedingOut and blood <= bleedoutStartBlood and heartbeat >= 30 and heartbeat <= 250) or (broken_dislocated) or (broken_notify) or (dislocated_notify)) then
		if pain > 75 then
			poolId = "pain_audible"
		elseif (broken_notify or dislocated_notify) and bleedingOut and blood <= bleedoutDeathBlood then
			poolId = "near_death_severe"
		elseif bleedingOut and blood <= bleedoutStartBlood then
			poolId = positive_thinking and "near_death_positive" or "near_death_moderate"
		end
	elseif after_unconscious_notify then
		poolId = "wake_after_otrub"
	elseif org.panicattackActive and (org.panicMode == "fight" or org.panicMode == "flight") and not (panicattack > 0.55 and math.random(3) == 1) then
		poolId = org.panicMode == "fight" and "panic_fight" or "panic_flight"
	elseif panicattack > 0.55 then
		poolId = "panic_attack"
	elseif panicattack > 0.3 then
		poolId = "panic_anxious"
	elseif panicattack > 0.1 then
		poolId = "panic_uneasy"
	elseif adrenaline > 1.5 then
		poolId = "adrenaline"
	elseif hg.nothing_happening(ply) then
		poolId = goodmood and goodmood > 0.8 and math.random(5) == 1 and "good_mood" or "idle"
	elseif hg.situation_fear(ply) then
		poolId = "fear_situation"
	elseif hg.fearful(ply) then
		if positive_thinking and math.random(3) == 1 then
			poolId = "near_death_positive"
		else
			poolId = IsAimedAt(ply) > 0.9 and "aimed_at" or math.random(10) == 1 and "fear_ironic" or "fear"
		end
	end

	if not poolId then return "" end

	local pool = hg.Thoughts.Pool(ply, poolId)
	if not istable(pool) or #pool == 0 then return "" end

	if DYING_POOLS[poolId] then
		statusThoughtKey = statusThoughtKey or (bleedingOut and "blood2" or "fear")
	else
		statusThoughtKey = STATUS_KEY_BY_POOL[poolId] or statusThoughtKey
	end

	local str
	if DYING_POOLS[poolId] then
		org.dying_phrases_used = org.dying_phrases_used or {}
		local candidates = {}
		for i, phrase in ipairs(pool) do
			if not org.dying_phrases_used[phrase] then candidates[#candidates + 1] = i end
		end
		if #candidates == 0 then
			local last = org.last_status_phrase
			org.dying_phrases_used = {}
			for i, phrase in ipairs(pool) do
				if phrase ~= last then candidates[#candidates + 1] = i end
			end
		end
		str = pool[candidates[math.random(#candidates)]]
		org.dying_phrases_used[str] = true
		org.last_status_phrase = str

		return str, statusThoughtKey
	end

	org.recent_status_phrases = org.recent_status_phrases or {}
	local candidates = {}
	for i, phrase in ipairs(pool) do
		if not org.recent_status_phrases[phrase] then candidates[#candidates + 1] = i end
	end
	if #candidates == 0 then
		org.recent_status_phrases = {}
		for i = 1, #pool do candidates[#candidates + 1] = i end
	end
	str = pool[candidates[math.random(#candidates)]]
	org.recent_status_phrases[str] = CurTime()
	org.last_status_phrase = str

	local recentCount = 0
	for phrase, stamp in pairs(org.recent_status_phrases) do
		if CurTime() - stamp > 45 then
			org.recent_status_phrases[phrase] = nil
		else
			recentCount = recentCount + 1
		end
	end
	if recentCount >= math.max(#pool - 1, 3) then
		for phrase, stamp in pairs(org.recent_status_phrases) do
			if phrase ~= str and CurTime() - stamp > 8 then org.recent_status_phrases[phrase] = nil end
		end
	end

	return str, statusThoughtKey
end

local allowedlist_types = {
	heatvomit = "heatvomit",
	hg_situationfear = "fear_situation",
}

function hg.get_phraselist(ply, type)
	if not IsValid(ply) then
		if CLIENT then
			ply = lply
		else
			return
		end
	end
	
	local nomessage = ply.PlayerClassName == "Gordon" || ply.PlayerClassName == "Combine"

	if nomessage then return "" end
    if ply:GetInfoNum("hg_showthoughts", 1) == 0 then return "" end

	local org = ply.organism	
	if not org or not org.brain then return "" end

	if not isstring(type) or not allowedlist_types[type] then return "" end

	return hg.Thoughts.Pick(ply, allowedlist_types[type]) or ""
end

function hg.get_notify_color(ply)
	if not IsValid(ply) then return Color(255, 255, 255) end
	local org = ply.organism
	if not org then return Color(255, 255, 255) end

	local pain = org.pain or 0
	local shock = org.shock or 0
	local adrenaline = org.adrenaline or 0
	local fear = org.fear or 0
	local analgesia = org.analgesia or 0
	local consciousness = org.consciousness or 1
	local o2 = (org.o2 and org.o2[1]) or 30
	local pulse = org.pulse or 70
	local blood = org.blood or 5000
	local hurt = org.hurt or 0
	local lasthit = org.lasthit or 0
	local recentDamage = lasthit > 0 and (CurTime() - lasthit) < 3

	local bleedoutStartBlood = hg.organism.BLEEDOUT_START_BLOOD or 2500
	local bleedoutDeathBlood = hg.organism.BLEEDOUT_DEATH_BLOOD or 2000
	local dyingBlood = blood <= bleedoutStartBlood
	local dyingO2 = o2 <= 22
	local dyingPulse = pulse < 40 and pulse > 0
	local dying = dyingO2 or dyingPulse or blood <= bleedoutDeathBlood or dyingBlood
	local inPain = pain > 30
	local inShock = shock > 20
	local inAdrenalineOrFear = (adrenaline > 0.5) or (fear > 0.5)
	local highAnalgesia = analgesia > 1.0
	local lowConsciousness = consciousness < 0.6

	if highAnalgesia then
		return Color(255, 100, 255)
	end

	if dying then
		local tO2 = dyingO2 and math.Clamp(1 - (o2 / 12), 0, 1) or 0
		local tBlood = dyingBlood and math.Clamp((bleedoutStartBlood - blood) / math.max(bleedoutStartBlood - bleedoutDeathBlood, 1), 0, 1) or 0
		local t = math.max(tO2, tBlood)
		local gray = math.floor(220 - t * 70)
		return Color(
			math.min(gray + 25, 255),
			math.max(gray - 12, 0),
			math.max(gray - 12, 0)
		)
	end

	if inPain or recentDamage then
		local t = math.Clamp(pain / 100, 0, 1)
		return Color(255, math.floor(255 * (1 - t * 0.85)), math.floor(255 * (1 - t * 0.85)))
	end

	if inShock then
		local t = math.Clamp(shock / 80, 0, 1)
		return Color(255, math.floor(255 * (1 - t * 0.5)), math.floor(255 * (1 - t * 0.5)))
	end

	if lowConsciousness then
		local t = math.Clamp(1 - consciousness / 0.6, 0, 1)
		local gray = math.floor(255 * (1 - t * 0.55))
		return Color(gray, gray, gray)
	end

	if inAdrenalineOrFear then
		return Color(255, 230, 180)
	end

	return Color(255, 255, 255)
end

function hg.get_status_message(ply)
	local txt, statusThoughtKey = get_status_message(ply)

	return txt, statusThoughtKey
end

hg.VoicedStatusKeys = {
	pain = true,
	pain_severe = true,
	heartstop = true,
	lowoxy = true,
	lowoxy_mild = true,
	blood2 = true,
	blood_mild = true,
	neardeath = true,
}

function hg.DescribeStatusThought(ply, key)
	if not IsValid(ply) then return end
	if hg.VoicedStatusKeys[key] then return end
	local pool = hg.Thoughts.Pool(ply, "descriptive_status", key)
	if not istable(pool) or #pool == 0 then return end

	local org = ply.organism
	local pick
	for _ = 1, 4 do
		pick = pool[math.random(#pool)]
		if not org or pick ~= org.lastDescriptiveStatus then break end
	end

	if org then org.lastDescriptiveStatus = pick end

	return pick
end
