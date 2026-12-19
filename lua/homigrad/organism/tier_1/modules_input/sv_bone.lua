--local Organism = hg.organism
if SERVER then util.AddNetworkString("headtrauma_flash") end

local player_crush_amputation_threshold = 7
local melee_skull_bone_mul = 0.42
local skull_break_brain_mul = 0.8
local skull_break_neck_mul = 2.5
local greenstick_threshold = hg.GreenstickThreshold or 0.85
local greenstick_break_per_stamina = 0.006
local greenstick_chance = 0.35
local greenstick_hit_mul = 3
local greenstick_rest_time = 15
local greenstick_heal_mul = 3

local bluntTuning = {
	limbRetain = 0.85,
	koStart = 0.2,
	koSlope = 1.5,
	koMax = 0.85,
	dazeStart = 0.22,
	brainStart = 0.5,
	brainSlope = 0.55,
	brainMax = 0.5,
	contactMul = 0.75,
	contactBones = {
		["ValveBiped.Bip01_L_UpperArm"] = "larmup",
		["ValveBiped.Bip01_R_UpperArm"] = "rarmup",
		["ValveBiped.Bip01_L_Forearm"] = "larmdown",
		["ValveBiped.Bip01_R_Forearm"] = "rarmdown",
		["ValveBiped.Bip01_L_Thigh"] = "llegup",
		["ValveBiped.Bip01_R_Thigh"] = "rlegup",
		["ValveBiped.Bip01_L_Calf"] = "llegdown",
		["ValveBiped.Bip01_R_Calf"] = "rlegdown",
	},
}

function bluntTuning.retention(dmgInfo)
	return dmgInfo:IsDamageType(DMG_CLUB) and bluntTuning.limbRetain or 0.5
end

local function resolveGreenstick(org, healthKey, oldValue, hitValue)
	local wasGreenstick = oldValue >= greenstick_threshold and oldValue < 1
	if wasGreenstick then
		if hitValue >= 1 then return false end
	elseif hitValue >= greenstick_threshold and math.Rand(0, 1) < greenstick_chance then
		org[healthKey] = math.Rand(greenstick_threshold, 0.97)
	else
		return false
	end
	org.greenstickHurt = org.greenstickHurt or {}
	org.greenstickHurt[healthKey] = CurTime()
	return true
end

util.AddNetworkString("hg_play_client_sound_file")

local function isCrush(dmgInfo)
	return (not dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT + DMG_BLAST)) or dmgInfo:GetInflictor().RubberBullets
end

local function isMelee(dmgInfo)
	return dmgInfo:IsDamageType(DMG_SLASH + DMG_CLUB + DMG_GENERIC)
end

local halfValue2 = util.halfValue2

local function getBurstPos(org, dmgInfo, hit)
	if isvector(hit) and not hit:IsZero() then return hit end
	local pos = dmgInfo:GetDamagePosition()
	if not pos:IsZero() then return pos end
	local body = IsValid(org.owner) and hg.GetCurrentCharacter(org.owner)
	if IsValid(body) then return body:WorldSpaceCenter() end
end

local severe_burst_bones = {skull = true, spine3 = true}
local repeat_burst_cooldown = 0.12
local repeat_burst_min_dmg = 0.12
local brutal_blunt_dmg = 1.2
local rare_decal_chance = 0.15

local function bloodDecals(pos, dir, count, filter)
	for _ = 1, count do
		local decalDir = (dir * 0.6 + VectorRand() - vector_up * 0.5):GetNormalized()
		hg.BloodDecal(pos, pos + decalDir * 150, filter)
	end
end
hg.organism.BoneBloodDecals = bloodDecals

local function isBrutalHit(dmgInfo, dmg)
	if dmgInfo:IsDamageType(DMG_BUCKSHOT + DMG_BLAST) then return true end
	return (dmg or 0) >= brutal_blunt_dmg and dmgInfo:IsDamageType(DMG_CLUB + DMG_CRUSH + DMG_FALL)
end

local function bloodBurst(org, dmgInfo, amount, hit, severe, dmg, skullBreak)
	local pos = getBurstPos(org, dmgInfo, hit)
	if not pos then return end
	local force = dmgInfo:GetDamageForce():GetNormalized()
	if force:IsZero() then force = vector_up end

	for _ = 1, (skullBreak and math.random(3, 4) or 1) do
		local normal = (force + VectorRand(-0.9, 0.9)):GetNormalized()
		local effect = EffectData()
		effect:SetOrigin(pos)
		effect:SetNormal(normal)
		effect:SetMagnitude(severe and 2 or 1)
		effect:SetScale(severe and 1.2 or 0.5)
		effect:SetRadius(severe and 3 or 1)
		if skullBreak then
			hg.ForcedBloodImpactEffect(effect, true, true)
		else
			hg.BloodImpactEffect(effect, true, true)
		end
		local amt = skullBreak and math.random(4, 6) or (severe and math.random(3, 5) or 1)
		net.Start("hg_bloodimpact")
		net.WriteVector(pos)
		net.WriteVector(normal * (severe and math.Rand(0.2, 0.35) or 0.15))
		net.WriteFloat(math.Clamp(amount, 1, severe and 6 or 3))
		net.WriteInt(skullBreak and -amt or amt, 8)
		net.SendPVS(pos)
	end

	local decals = 0
	if isBrutalHit(dmgInfo, dmg) then
		decals = severe and math.random(4, 7) or math.random(1, 3)
	elseif severe and math.Rand(0, 1) < rare_decal_chance then
		decals = math.random(1, 2)
	end
	if decals > 0 then bloodDecals(pos, force, decals, IsValid(org.owner) and hg.GetCurrentCharacter(org.owner) or nil) end
end

local function repeatBloodBurst(org, dmgInfo, key, dmg, hit)
	if dmg < repeat_burst_min_dmg or dmgInfo:IsDamageType(DMG_CRUSH + DMG_FALL) then return end
	org.boneBurstTimes = org.boneBurstTimes or {}
	local now = CurTime()
	if (org.boneBurstTimes[key] or 0) > now then return end
	org.boneBurstTimes[key] = now + repeat_burst_cooldown
	local severe = severe_burst_bones[key]
	bloodBurst(org, dmgInfo, severe and math.Clamp(3 + dmg * 4, 4, 10) or math.Clamp(1 + dmg * 2, 1, 3), hit, severe, dmg)
end

local function damageBone(org, bone, dmg, dmgInfo, key, boneindex, dir, hit, ricochet, nodmgchange)
	local crush = isCrush(dmgInfo)
	local owner = org.owner
	local rawDmg = dmg
	if IsValid(owner) and owner.GetTraitMultiplier then dmg = dmg * owner:GetTraitMultiplier("bone_damage", 1) end
	
	if dmgInfo:IsDamageType(DMG_SLASH) and dmg > 1.5 then
		//crush = false
	end
	
	local inflictor = dmgInfo:GetInflictor()
	local breakBoneMul = inflictor.BreakBoneMul or 1
	if dmgInfo:IsDamageType(DMG_CLUB) then
		breakBoneMul = breakBoneMul * 0.8
		if inflictor.MeleeDamageContact then breakBoneMul = breakBoneMul * (inflictor.MeleeBoneMul or 1) end
	end
	dmg = dmg * breakBoneMul / math.max(org.boneStrengthMul or 1, 1)
	
	if crush then
		crush = halfValue2(1 - org[key], 1, 0.5)
		dmg = dmg / math.max(6.5 * crush * (bone or 1), 1)
		if dmgInfo:GetInflictor().RubberBullets then dmg = dmg * dmgInfo:GetInflictor().Penetration end
	end

	local val = org[key]
	if val >= greenstick_threshold and val < 1 and (string.EndsWith(key, "_up") or string.EndsWith(key, "_down")) then
		dmg = dmg * greenstick_hit_mul
		org.greenstickHurt = org.greenstickHurt or {}
		org.greenstickHurt[key] = CurTime()
	end
	org[key] = math.min(org[key] + dmg, 1)
	if key ~= "skull" then
		if val < 1 and org[key] >= 1 then
			bloodBurst(org, dmgInfo, severe_burst_bones[key] and 6 or 2, hit, severe_burst_bones[key], rawDmg)
		elseif val >= 1 then
			repeatBloodBurst(org, dmgInfo, key, rawDmg, hit)
		end
	end
	local scale = 1 - (org[key] - val)
	
	if !nodmgchange then dmgInfo:ScaleDamage(1 - (crush and 1 * crush * math.max((1 - org[key]) ^ 0.1, 0.5) or (1 - org[key]) * (bone))) end

	return (crush and 1 * crush * math.max((1 - org[key]) ^ 0.1, 0.5) or (1 - org[key]) * (bone)), VectorRand(-0.2,0.2) / math.Clamp(dmg,0.4,0.8), dmg
end

local bonefracture_sounds = {
	"bonefracture/rem_bonebreak1.wav",
	"bonefracture/rem_bonebreak2.wav",
	"bonefracture/rem_bonebreak3.wav",
}

local severe_bonebreak_sounds = {
	"gore/rotten_break.mp3",
	"gore/rotten_break2.mp3",
	"gore/rotten_break3.mp3",
}

local legacy_bonebreak_sounds = {}
for i = 1, 10 do
	legacy_bonebreak_sounds[#legacy_bonebreak_sounds + 1] = "owfuck" .. i .. ".mp3"
	legacy_bonebreak_sounds[#legacy_bonebreak_sounds + 1] = "newbonebreak/break" .. i .. ".wav"
end

local skullfracture_sounds = {
	"skullfracture/skullfracture-1.wav",
	"skullfracture/skullfracture-2.wav",
	"skullfracture/skullfracture-3.wav",
	"skullfracture/skullfracture-4.wav",
	"skullfracture/skullfracture-5.wav",
	"skullfracture/skullfracture-6.wav",
	"skullfracture/skullfracture-7.wav",
}

local function playBoneFractureSound(ent, soundList)
	if not IsValid(ent) then return end
	local org = ent.organism
	local soundEnt = org and IsValid(org.forcedBoneBreakSoundEnt) and org.forcedBoneBreakSoundEnt or ent
	local recipient = org and org.forcedBoneBreakRecipient
	local filter
	if IsValid(recipient) and recipient:IsPlayer() then
		filter = RecipientFilter()
		filter:AddPAS(soundEnt:GetPos())
		filter:AddPlayer(recipient)
	end
	if soundList then
		soundEnt:EmitSound(soundList[math.random(#soundList)], 75, 100, 1, CHAN_AUTO, 0, 0, filter)
		return
	end
	if math.random(2) == 1 then
		soundEnt:EmitSound(bonefracture_sounds[math.random(#bonefracture_sounds)], 75, math.random(135, 155), 1, CHAN_AUTO, 0, 0, filter)
	else
		soundEnt:EmitSound(legacy_bonebreak_sounds[math.random(#legacy_bonebreak_sounds)], 75, 100, 1, CHAN_AUTO, 0, 0, filter)
	end
end

local function playSkullFractureSound(pos)
	sound.Play(skullfracture_sounds[math.random(#skullfracture_sounds)], pos, 75, math.random(90, 110), 1)
end

local limbName = {
	rleg = "right leg",
	lleg = "left leg",
	rarm = "right arm",
	larm = "left arm",
}

local function hasNewThoughts(org)
	local owner = org.owner
	return IsValid(owner) and owner:IsPlayer()
end

local function notifyPlayer(ply, ...)
	if IsValid(ply) and ply:IsPlayer() and ply.Notify then
		return ply:Notify(...)
	end
end

local function notifyOwner(org, ...)
	return notifyPlayer(org and org.owner, ...)
end

local function notifyBoneBreak(org, limb, msg, msgKey)
	org.boneBreakNotifyUntil = org.boneBreakNotifyUntil or {}
	local now = CurTime()
	org.injuryThoughtTime = now
	if (org.boneBreakNotifyUntil[limb] or 0) > now then return end
	if notifyOwner(org, msg, true, msgKey, 2) then org.boneBreakNotifyUntil[limb] = now + 5 end
end

local function deliverThought(org, msg, key, delay, clr)
	if hasNewThoughts(org) then
		local owner = org.owner
		if owner.Thought then return owner:Thought(msg, delay or 1, key, 0, clr) end
		return notifyOwner(org, msg, delay or 1, key, 0, nil, clr)
	end
end

local function limbInjuryText(org, exact, broadKey)
	local owner = org.owner
	if not IsValid(owner) or not owner:IsPlayer() or owner:GetNWBool("hg_chipped") then return exact end

	local options = hg.Thoughts.Condition(owner, broadKey, true)
	if not istable(options) or #options == 0 then return exact end

	return options[math.random(#options)]
end

local RIB_WORDS = {"one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven"}

local function describeBrokenRibs(count)
	if count >= 12 then return "Your whole ribcage is crushed." end
	if count <= 1 then return "You broke a rib." end
	local word = RIB_WORDS[count] or tostring(count)
	if count <= 3 then return "You broke " .. word .. " ribs." end
	if count <= 6 then return "You broke " .. word .. " ribs, it hurts to move." end
	if count <= 9 then return "You broke " .. word .. " ribs, your chest is wrecked." end
	return "You broke " .. word .. " ribs, your ribcage is caving in."
end

local traumaBurstWindow = 0.3
local traumaBurstWeight = 2

local function traumaWeight(key)
	if string.StartWith(key, "thought_dislocated") or key == "thought_jawdislocated" or key == "thought_teeth" then return 0.5 end
	if string.StartWith(key, "thought_double_broke") or string.StartWith(key, "thought_spine") then return 2 end
	if key == "thought_skull" or key == "thought_pelvis" or key == "thought_ribs_lung" then return 2 end
	return 1
end

local function flushTraumaThoughts(org)
	local pending = org.pendingTraumaThoughts
	org.pendingTraumaThoughts = nil
	if not pending or #pending == 0 then return end

	local owner = org.owner
	if not IsValid(owner) or not owner:Alive() or org.otrub then return end

	local weight, worst = 0, pending[1]
	for _, thought in ipairs(pending) do
		weight = weight + thought.weight
		if thought.weight > worst.weight then worst = thought end
	end

	if weight >= traumaBurstWeight and hg.TraumaThought and hg.TraumaThought(owner, worst.msg, worst.clr) then return end

	for _, thought in ipairs(pending) do
		deliverThought(org, thought.msg, thought.key, thought.delay, thought.clr)
	end
end

local function sendThought(org, msg, key, delay, clr)
	if not hasNewThoughts(org) then return end

	if not org.pendingTraumaThoughts then
		org.pendingTraumaThoughts = {}
		timer.Simple(traumaBurstWindow, function() flushTraumaThoughts(org) end)
	end

	local pending = org.pendingTraumaThoughts
	pending[#pending + 1] = {msg = msg, key = key, delay = delay, clr = clr, weight = traumaWeight(key)}
	org.injuryThoughtTime = CurTime()
	return true
end

local function addPain(org, amount, region)
	if hg.organism.AddPain then return hg.organism.AddPain(org, amount, region) end
	org.painadd = math.min((org.painadd or 0) + amount, 150)
	return amount
end

local function addBoneFracturePain(org, amount, region)
	amount = amount * 0.75
	addPain(org, amount, region)
	if hg.organism.AddInstantPain then
		hg.organism.AddInstantPain(org, amount * 0.5, region)
	else
		org.avgpain = math.min((org.avgpain or 0) + amount * 0.5, 150)
	end
end

local function addJawSpeechPain(ply, isChat)
	local org = ply.organism
	if not org or (org.jaw ~= 1 and not org.jawdislocation) then return end

	local now = CurTime()
	if (org.nextJawSpeechPain or 0) > now then return end

	local broken = org.jaw == 1
	local pain = broken and (isChat and 22 or 16) or (isChat and 11 or 8)
	org.nextJawSpeechPain = now + (isChat and 0.8 or 0.5)
	addPain(org, pain, "head")
	if hg.organism.AddInstantPain then hg.organism.AddInstantPain(org, pain * 0.45, "head") end
end

local function canFeelPain(org, region)
	return not hg.organism.CanFeelPain or hg.organism.CanFeelPain(org, region)
end

local limbSegments = {"up", "down"}

local segmentName = {
	rleg = {up = "right thigh", down = "right shin"},
	lleg = {up = "left thigh", down = "left shin"},
	rarm = {up = "right upper arm", down = "right forearm"},
	larm = {up = "left upper arm", down = "left forearm"},
}

local jointName = {
	rleg = {up = "hip", down = "knee"},
	lleg = {up = "hip", down = "knee"},
	rarm = {up = "shoulder", down = "elbow"},
	larm = {up = "shoulder", down = "elbow"},
}

local function otherSegment(segment)
	return segment == "up" and "down" or "up"
end

local function segmentHealthKey(key, segment)
	return key .. "_" .. segment
end

local function segmentDislocationKey(key, segment)
	return key .. "_" .. segment .. "_disl"
end

local function refreshLimbAggregate(org, key)
	local worst = math.max(tonumber(org[segmentHealthKey(key, "up")]) or 0, (tonumber(org[segmentHealthKey(key, "down")]) or 0) * 0.75)
	org[key] = worst
	org[key .. "_agg"] = worst
end

function hg.organism.SyncLimbSegments(org, key)
	local up, down = segmentHealthKey(key, "up"), segmentHealthKey(key, "down")
	local aggregate = tonumber(org[key]) or 0
	local last = org[key .. "_agg"]
	if last == nil then
		org[up], org[down] = hg.GetLimbSegmentDamage(org, key)
	elseif math.abs(aggregate - last) > 0.00001 then
		if aggregate <= 0 then
			org[up], org[down] = 0, 0
		elseif aggregate < last then
			local scale = aggregate / last
			org[up], org[down] = (org[up] or 0) * scale, (org[down] or 0) * scale
		else
			local target = (aggregate > 0.75 or (org[up] or 0) > (org[down] or 0) * 0.75) and up or down
			org[target] = math.min(aggregate / (target == down and 0.75 or 1), 1)
		end
	end
	refreshLimbAggregate(org, key)

	local upFlag, downFlag = segmentDislocationKey(key, "up"), segmentDislocationKey(key, "down")
	local dislocated = org[key .. "dislocation"] == true
	local lastDislocated = org[key .. "_disl_agg"]
	if lastDislocated ~= nil and dislocated ~= lastDislocated then
		if dislocated then
			if not org[upFlag] and not org[downFlag] then org[upFlag] = true end
		else
			org[upFlag], org[downFlag] = false, false
		end
	elseif lastDislocated == nil and dislocated and not org[upFlag] and not org[downFlag] then
		org[upFlag] = true
	end
	org[key .. "dislocation"] = (org[upFlag] or org[downFlag]) and true or false
	org[key .. "_disl_agg"] = org[key .. "dislocation"]
end

function hg.organism.HealLimbSegments(org, key, amount, healFractures, treated)
	hg.organism.SyncLimbSegments(org, key)
	if org[key .. "upamputated"] then return end
	for _, segment in ipairs(limbSegments) do
		local healthKey = segmentHealthKey(key, segment)
		if (segment == "up" or not org[key .. "amputated"]) and (org[healthKey] < 1 or healFractures) then
			local value = org[healthKey]
			local step = amount
			if value >= greenstick_threshold and value < 1 then
				local hurtAt = org.greenstickHurt and org.greenstickHurt[healthKey] or 0
				step = (treated or CurTime() - hurtAt >= greenstick_rest_time) and amount * greenstick_heal_mul or 0
			end
			local healed = math.max(value - step, 0)
			if value >= 1 then healed = math.max(healed, greenstick_threshold) end
			org[healthKey] = healed
		end
	end
	refreshLimbAggregate(org, key)
end

function hg.organism.ClearLimbDislocation(org, key)
	if not org or not key then return false end
	if not limbName[key] then
		if not org[key .. "dislocation"] then return false end
		org[key .. "dislocation"] = false
		return true
	end

	hg.organism.SyncLimbSegments(org, key)
	local cleared
	for _, segment in ipairs(limbSegments) do
		if not cleared and org[segmentDislocationKey(key, segment)] then
			org[segmentDislocationKey(key, segment)] = false
			cleared = segment
		end
	end
	if not cleared then return false end

	org[key .. "dislocation"] = (org[segmentDislocationKey(key, "up")] or org[segmentDislocationKey(key, "down")]) and true or false
	if hg.fakeBoneFlop then hg.fakeBoneFlop.SetLimbSegmentDislocation(org, key, cleared, false) end
	return true
end

function hg.organism.IsLimbCompoundFractured(org, key)
	return org and (org[segmentHealthKey(key, "up")] or 0) >= 1 and (org[segmentHealthKey(key, "down")] or 0) >= 1 or false
end

hook.Add("Org Think", "homigrad_limb_segments", function(owner, org)
	if not org then return end
	for key in pairs(limbName) do
		hg.organism.SyncLimbSegments(org, key)
	end
end)

function hg.organism.CantHoldWeapon(org)
	local function unusable(key) return hg.IsLimbFractured(org, key) or hg.IsLimbIncapacitated(org, key) end
	return unusable("larm") and unusable("rarm")
end

local function compoundFractureResponse(org, key, region, stabilized)
	if not stabilized then
		addBoneFracturePain(org, 40, region)
		org.immobilization = org.immobilization + 65
	else
		addBoneFracturePain(org, 15, region)
		org.immobilization = org.immobilization + 15
	end
	org.owner:AddTraumaAdrenaline(0.5)
	org.fearadd = org.fearadd + 0.5

	if hasNewThoughts(org) then
		sendThought(org, "Your " .. limbName[key] .. " is broken in two places.", "thought_double_broke" .. key, 2, Color(255, 150, 150))
	else
		notifyBoneBreak(org, key, "MY " .. string.upper(limbName[key]) .. " IS BROKEN IN TWO PLACES!", "double_broke" .. key)
	end
	if hg.QueuePainScream and canFeelPain(org, region) then hg.QueuePainScream(org.owner) end
	playBoneFractureSound(org.owner, severe_bonebreak_sounds)
end

local function doDislocate(org, key, dmg, segment)
	segment = segment == "down" and "down" or "up"
	local flag = segmentDislocationKey(key, segment)
	if org[flag] then return false end
	org[flag] = true
	org[key.."dislocation"] = true
	if hg.fakeBoneFlop then
		hg.fakeBoneFlop.SetLimbSegmentDislocation(org, key, segment, not org[key.."stabilized"])
	end

	local stabilized = org[key.."stabilized"]
	if not stabilized then
		addPain(org, 27, (key == "lleg" or key == "rleg") and "lower" or "body")
		org.immobilization = org.immobilization + dmg * 10
	else
		addPain(org, 10, (key == "lleg" or key == "rleg") and "lower" or "body")
		org.immobilization = org.immobilization + dmg * 3
	end
	org.owner:AddTraumaAdrenaline(0.5)
	org.fearadd = org.fearadd + 0.5

	if hasNewThoughts(org) then
		sendThought(org, limbInjuryText(org, "Your " .. limbName[key] .. " is dislocated at the " .. jointName[key][segment] .. ".", "dislocated_" .. key), "thought_dislocated" .. key .. segment, 1, Color(255, 220, 220))
	else
		org.injuryThoughtTime = CurTime()
		notifyOwner(org, hg.Thoughts.Pick(org.owner, (key == "rarm" or key == "larm") and "dislocated_arm" or "dislocated_leg") or "", true, "dislocated" .. key, 2)
	end

	timer.Simple(0, function() hg.LightStunPlayer(org.owner,2) end)
	playBoneFractureSound(org.owner)
	if org.isPly and hg.QueuePainScream and canFeelPain(org, (key == "lleg" or key == "rleg") and "lower" or "body") then hg.QueuePainScream(org.owner) end
	return true
end

function hg.TryDislocateLimb(org, key, segment, severity)
	if not org or not limbName[key] or org[key .. "amputated"] or org[key .. "upamputated"] then return false end
	segment = segment == "down" and "down" or "up"
	hg.organism.SyncLimbSegments(org, key)
	local healthKey = segmentHealthKey(key, segment)
	if org[segmentDislocationKey(key, segment)] or (org[healthKey] or 0) >= 1 then return false end

	severity = math.max(tonumber(severity) or 0, 0)
	if severity < 0.18 then return false end
	local chance = math.Clamp((severity - 0.15) * 0.72, 0.08, 0.82)
	if math.Rand(0, 1) > chance then return false end

	org[healthKey] = math.min(math.max(org[healthKey] or 0, severity * 0.38), 0.82)
	refreshLimbAggregate(org, key)
	return doDislocate(org, key, severity, segment)
end

local function shouldDislocateLimb(org, key, segment, dmgInfo, hit)
	if not dmgInfo:IsDamageType(DMG_CLUB + DMG_CRUSH) or dmgInfo:GetDamageForce():Length() < 40 then return false end
	if org[segmentDislocationKey(key, segment)] then return false end

	local owner = org.owner
	if not IsValid(owner) then return false end
	if IsValid(owner.FakeRagdoll) then owner = owner.FakeRagdoll end
	local pos = isvector(hit) and hit or dmgInfo:GetDamagePosition()
	if !isvector(pos) or pos:LengthSqr() < 1 then return false end

	local side = key:sub(1, 1) == "r" and "R" or "L"
	local arm = key:find("arm", 1, true) ~= nil
	local joints = arm and (segment == "up" and {"UpperArm", "Forearm"} or {"Forearm", "Hand"})
		or (segment == "up" and {"Thigh", "Calf"} or {"Calf", "Foot"})
	for _, joint in ipairs(joints) do
		local index = owner:LookupBone("ValveBiped.Bip01_" .. side .. "_" .. joint)
		if index then
			local jointPos = owner:GetBonePosition(index)
			if isvector(jointPos) and pos:DistToSqr(jointPos) <= 144 then return true end
		end
	end
	return false
end

local function fractureLegSegment(org, key, segment, dmg, otherBroken)
	local stabilized = org[key.."stabilized"]
	org[segmentHealthKey(key, segment)] = 1
	if hg.fakeBoneFlop then
		hg.fakeBoneFlop.SetLimbSegmentState(org, key, segment, not stabilized)
	end

	if not stabilized then
		addBoneFracturePain(org, 55, "lower")
		org.immobilization = org.immobilization + dmg * 25
	else
		addBoneFracturePain(org, 10, "lower")
		org.immobilization = org.immobilization + dmg * 5
	end
	org.owner:AddTraumaAdrenaline(1)
	org.fearadd = org.fearadd + 0.5

	if hasNewThoughts(org) then
		sendThought(org, limbInjuryText(org, "Your " .. segmentName[key][segment] .. " is broken.", "broken_" .. key), "thought_broke" .. key .. segment, 1, Color(255, 210, 210))
	else
		notifyBoneBreak(org, key, hg.Thoughts.Pick(org.owner, "broke_leg") or "", "broke" .. key .. segment)
	end

	timer.Simple(0, function() hg.LightStunPlayer(org.owner,2) end)
	playBoneFractureSound(org.owner)
	if org.isPly and hg.QueuePainScream and canFeelPain(org, "lower") then hg.QueuePainScream(org.owner) end
	if otherBroken then compoundFractureResponse(org, key, "lower", stabilized) end
end

local function legs(org, bone, dmg, dmgInfo, key, segment, boneindex, dir, hit, ricochet)
	hg.organism.SyncLimbSegments(org, key)
	local healthKey = segmentHealthKey(key, segment)
	local otherBroken = (org[segmentHealthKey(key, otherSegment(segment))] or 0) >= 1
	local oldDmg = org[healthKey]
	local dmg = dmg * 2.5
	local amputateThreshold = org.isPly and player_crush_amputation_threshold or 4

	if (tonumber(org.NoDismembermentPhysics) or 0) <= CurTime() and dmgInfo:IsDamageType(DMG_CRUSH) and dmg > amputateThreshold and !org[key.."amputated"] then
		hg.organism.AmputateLimb(org, key, nil, dmgInfo)

		return 0
	end

	if org[healthKey] == 1 then return 0 end

	local result, vecrand = damageBone(org, 0.3, dmg, dmgInfo, healthKey, boneindex, dir, hit, ricochet)

	local dmg = org[healthKey]

	if resolveGreenstick(org, healthKey, oldDmg, dmg) then return result, vecrand end

	org[healthKey] = org[healthKey] * bluntTuning.retention(dmgInfo)

	if dmg < 0.5 then return 0 end
	if dmg < 1 then return result, vecrand end

	if IsValid(org.owner) and org.owner:IsPlayer() and !org[key.."amputated"] then org.just_damaged_bone = CurTime() end

	if not shouldDislocateLimb(org, key, segment, dmgInfo, hit) then
		fractureLegSegment(org, key, segment, dmg, otherBroken)
	else
		doDislocate(org, key, dmg, segment)
	end

	hg.AddHarmToAttacker(dmgInfo, (org[healthKey] - oldDmg) * 2, "Legs bone damage harm")

	return result, vecrand
end

local function fractureArmSegment(org, key, segment, dmg, otherBroken)
	local stabilized = org[key.."stabilized"]
	org[segmentHealthKey(key, segment)] = 1
	if hg.fakeBoneFlop then
		hg.fakeBoneFlop.SetLimbSegmentState(org, key, segment, not stabilized)
	end

	if not stabilized then
		addBoneFracturePain(org, 55, "body")
		org.immobilization = org.immobilization + dmg * 25
	else
		addBoneFracturePain(org, 10, "body")
		org.immobilization = org.immobilization + dmg * 5
	end
	org.owner:AddTraumaAdrenaline(1)
	org.fearadd = org.fearadd + 0.5

	if hasNewThoughts(org) then
		sendThought(org, limbInjuryText(org, "Your " .. segmentName[key][segment] .. " is broken.", "broken_" .. key), "thought_broke" .. key .. segment, 1, Color(255, 210, 210))
	else
		notifyBoneBreak(org, key, hg.Thoughts.Pick(org.owner, "broke_arm") or "", "broke" .. key .. segment)
	end

	playBoneFractureSound(org.owner)
	if org.isPly and hg.QueuePainScream and canFeelPain(org, "body") then hg.QueuePainScream(org.owner) end
	if otherBroken then compoundFractureResponse(org, key, "body", stabilized) end
end

function hg.FractureArmSegment(org, key, segment, dmg)
	if not org or (key ~= "rarm" and key ~= "larm") or not IsValid(org.owner) or org[key .. "amputated"] or org[key .. "upamputated"] then return false end
	segment = segment == "up" and "up" or "down"
	hg.organism.SyncLimbSegments(org, key)
	if (org[segmentHealthKey(key, segment)] or 0) >= 1 then return false end
	local otherBroken = (org[segmentHealthKey(key, otherSegment(segment))] or 0) >= 1
	if org.isPly then org.just_damaged_bone = CurTime() end
	fractureArmSegment(org, key, segment, math.max(tonumber(dmg) or 1, 0), otherBroken)
	refreshLimbAggregate(org, key)
	return true
end

function hg.organism.BreakGreenstick(org, key, segment)
	if not org or not limbName[key] or org[key .. "amputated"] or org[key .. "upamputated"] then return false end
	segment = segment == "up" and "up" or "down"
	hg.organism.SyncLimbSegments(org, key)
	local value = org[segmentHealthKey(key, segment)] or 0
	if value < greenstick_threshold or value >= 1 then return false end

	local otherBroken = (org[segmentHealthKey(key, otherSegment(segment))] or 0) >= 1
	if org.isPly then org.just_damaged_bone = CurTime() end
	if key == "rarm" or key == "larm" then
		fractureArmSegment(org, key, segment, 1, otherBroken)
	else
		fractureLegSegment(org, key, segment, 1, otherBroken)
	end
	refreshLimbAggregate(org, key)
	return true
end

local greenstick_pool_limbs = {legs = {"lleg", "rleg"}, arms = {"larm", "rarm"}}

function hg.organism.StressGreenstickLimbs(org, pool, load)
	local limbs = greenstick_pool_limbs[pool]
	if not org or not limbs or not (load > 0) then return end
	for _, key in ipairs(limbs) do
		for _, segment in ipairs(limbSegments) do
			local healthKey = segmentHealthKey(key, segment)
			local value = org[healthKey] or 0
			if value >= greenstick_threshold and value < 1 then
				org.greenstickHurt = org.greenstickHurt or {}
				org.greenstickHurt[healthKey] = CurTime()
			end
			if value >= greenstick_threshold and value < 1 and math.Rand(0, 1) < load * greenstick_break_per_stamina then
				timer.Simple(0, function()
					if IsValid(org.owner) then hg.organism.BreakGreenstick(org, key, segment) end
				end)
				break
			end
		end
	end
end

local function arms(org, bone, dmg, dmgInfo, key, segment, boneindex, dir, hit, ricochet)
	hg.organism.SyncLimbSegments(org, key)
	local healthKey = segmentHealthKey(key, segment)
	local otherBroken = (org[segmentHealthKey(key, otherSegment(segment))] or 0) >= 1
	local oldDmg = org[healthKey]
	local dmg = dmg * 2.5
	local amputateThreshold = org.isPly and player_crush_amputation_threshold or 4

	if (tonumber(org.NoDismembermentPhysics) or 0) <= CurTime() and dmgInfo:IsDamageType(DMG_CRUSH) and dmg > amputateThreshold and !org[key.."amputated"] then
		hg.organism.AmputateLimb(org, key, nil, dmgInfo)

		return 0
	end

	if org[healthKey] == 1 then return 0 end

	local result, vecrand = damageBone(org, 0.3, dmg, dmgInfo, healthKey, boneindex, dir, hit, ricochet)

	local dmg = org[healthKey]

	if resolveGreenstick(org, healthKey, oldDmg, dmg) then return result, vecrand end

	org[healthKey] = org[healthKey] * bluntTuning.retention(dmgInfo)

	if dmg < 0.5 then return 0 end
	if dmg < 1 then return result, vecrand end

	if IsValid(org.owner) and org.owner:IsPlayer() and !org[key.."amputated"] then org.just_damaged_bone = CurTime() end

	if not shouldDislocateLimb(org, key, segment, dmgInfo, hit) then
		fractureArmSegment(org, key, segment, dmg, otherBroken)
	else
		doDislocate(org, key, dmg, segment)
	end

	hg.AddHarmToAttacker(dmgInfo, (org[healthKey] - oldDmg) * 1.5, "Arms bone damage harm")

	if org[healthKey] == 1 and key == "rarm" and org.isPly then
		local wep = org.owner.GetActiveWeapon and org.owner:GetActiveWeapon()
		
		/*if IsValid(wep) then
			local inv = org.owner:GetNetVar("Inventory",{})
			if not (inv["Weapons"] and inv["Weapons"]["hg_sling"] and ishgweapon(wep) and not wep:IsPistolHoldType()) then
				hg.drop(org.owner)
			else
				org.owner:SetActiveWeapon(org.owner:GetWeapon("weapon_hands_sh"))
			end
		end*/
	end

	return result, vecrand
end

local spine_partial_break_floppiness = 0.3
local spine_neck_death = {default = 0.35, light = 0.25, extreme = 0.97, lightCordMul = 0.15}
local spine_early_break_threshold = 0.5
local spine_early_break_chance = 0.3
local spinal_cord_failure = {
	spine2 = {bradypnea = 0.25, bradycardia = 0.35},
	spine3 = {bradypnea = 0.6, bradycardia = 0.45},
}
local spinal_failure_onset = 25
local spine_heal_time = 480
local spine_splint_heal_mul = 1.35
local spine_thiamine_heal_time = 180
local spine_thiamine_mend_time = 150

function hg.organism.RollSpinalCordFailure(org, name)
	local chances = spinal_cord_failure[name]
	if not org or not chances or org[name .. "CordRolled"] then return end
	org[name .. "CordRolled"] = true

	local cordMul = name == "spine3" and org.neckImpact and Lerp(org.neckImpact, spine_neck_death.lightCordMul, 1) or 1
	local bradypnea = math.Rand(0, 1) < chances.bradypnea * cordMul
	if bradypnea then
		org.spinalBradypneaTarget = math.max(org.spinalBradypneaTarget or 0, math.Rand(0.8, 1))
	end
	if math.Rand(0, 1) < chances.bradycardia * cordMul then
		org.spinalBradycardiaTarget = math.max(org.spinalBradycardiaTarget or 0, math.Rand(0.85, 1))
	end
	if bradypnea and org.isPly and IsValid(org.owner) and org.owner:IsPlayer() then
		org.owner:Notify("I can barely breathe... every breath is weaker...", true, "spinal_bradypnea", 3, nil, Color(255, 120, 120))
	end
end

function hg.organism.StabilizeSpine(org, name, amount, splint)
	if not hg.IsSpinePartiallyBroken or not hg.IsSpinePartiallyBroken(org, name) then return 0 end
	local current = org[name]
	org[name] = math.max(current - (amount or 0.25), 0)
	org[name .. "stabilized"] = true
	if splint then org[name .. "splinted"] = true end
	if name == "spine3" and org[name] < (hg.organism.fake_spine3 or 0.75) then
		org.paralyzed = false
		org.cervicalParalysis = false
	end
	if hg.fakeBoneFlop and hg.fakeBoneFlop.ReconcileSpine and hg.fakeBoneFlop.ReconcileSpine(org) then
		hg.fakeBoneFlop.ScheduleRebuild(org.owner)
	end
	return current - org[name]
end

local function spine(org, bone, dmg, dmgInfo, number, boneindex, dir, hit, ricochet)
	if dmgInfo:IsDamageType(DMG_BLAST) then dmg = dmg / 3 end

	local name = "spine" .. number
	local name2 = "fake_spine" .. number
	local damageLimit = name == "spine3" and 1 or hg.organism[name2]
	if org[name] >= damageLimit then return 0 end
	local oldDmg = org[name]

	local result, vecrand = damageBone(org, 0.1, dmgInfo:IsDamageType(DMG_SLASH) and dmg * 0.6 or dmg * 0.4, dmgInfo, name, boneindex, dir, hit, ricochet)
	
	hg.AddHarmToAttacker(dmgInfo, (org[name] - oldDmg) * 5, "Spine bone damage harm")
	
	if (name == "spine3" || name == "spine2") then
		hg.AddHarmToAttacker(dmgInfo, (org[name] - oldDmg) * 8, "Broken spine harm")
	end

	local breakThreshold = name == "spine3" and 1 or hg.organism[name2]
	if oldDmg < breakThreshold and org[name] >= breakThreshold and hg.fakeBoneFlop then
		local fractureBone = number == 1 and "ValveBiped.Bip01_Pelvis"
			or (number == 2 and "ValveBiped.Bip01_Spine2" or "ValveBiped.Bip01_Neck1")
		hg.fakeBoneFlop.SetOpenFracture(org, fractureBone, true)
	end
	if name == "spine2" and oldDmg < breakThreshold and org[name] >= breakThreshold and hg.fakeBoneFlop then
		hg.fakeBoneFlop.SetBoneState(org, "ValveBiped.Bip01_Spine2", true, spine_partial_break_floppiness)
	end
	if name == "spine2" and oldDmg < breakThreshold and org[name] >= breakThreshold then
		hg.organism.RollSpinalCordFailure(org, name)
	end

	if oldDmg < breakThreshold and org[name] >= breakThreshold and org.isPly then
		if name ~= "spine3" then playBoneFractureSound(org.owner) end
		if hg.QueuePainScream then hg.QueuePainScream(org.owner) end
		if IsValid(org.owner) and org.owner:IsPlayer() and !hasNewThoughts(org) then
			notifyOwner(org, hg.Thoughts.Pool(org.owner, "spine_paralysis", name) or "", true, name, 2)
		end
		sendThought(org, "Your spine is broken.", "thought_" .. name, 4, Color(255, 210, 210))
		if name == "spine3" then
			org.spine3AcutePainUntil = CurTime() + 1.5
			org.spine3AcutePain = 95
			addPain(org, 95, "spine3acute")
			if hg.QueuePainScream then hg.QueuePainScream(org.owner) end
		else
			if name == "spine2" then
				org.painadd = 0
				org.avgpain = 0
			end
			addPain(org, 25, "body")
		end
	end

	if name == "spine3" then
		local cervicalLimit = hg.organism.fake_spine3 or 0.75
		if oldDmg < spine_early_break_threshold and org.spine3 >= spine_early_break_threshold and org.spine3 < cervicalLimit and math.Rand(0, 1) < spine_early_break_chance then
			org.spine3 = cervicalLimit
		end
		if oldDmg < cervicalLimit and org.spine3 >= cervicalLimit then
			org.cervicalParalysis = true
			org.paralyzed = true
			if hg.fakeBoneFlop then
				hg.fakeBoneFlop.SetBoneState(org, "ValveBiped.Bip01_Head1", true, spine_partial_break_floppiness)
			end
			if org.isPly then
				if hasNewThoughts(org) then
					notifyOwner(org, "Your neck is broken. You can't move.", 20, "cervical_paralysis", 0, nil, Color(255, 190, 190))
				else
					notifyOwner(org, "I CANT MOVE, I CANT MOVE PLEASE HELP!", 20, "cervical_paralysis", 0, nil, Color(255, 190, 190))
				end
			end
		end
		if oldDmg < 1 and org.spine3 >= 1 then
			org.cervicalParalysis = true
			org.paralyzed = true
			if org.isPly then
				notifyOwner(org, "I CAN'T MOVE...", true, "cervical_respiratory_arrest", 0, nil, Color(255, 95, 95))
			end
			if hg.BreakNeck and IsValid(org.owner) then
				local deathChance = org.neckImpact and Lerp(org.neckImpact, spine_neck_death.light, spine_neck_death.extreme) or spine_neck_death.default
				hg.BreakNeck(org.owner, nil, nil, deathChance)
			end
		end
	end
	
	if dmg > 0.2 then
		--org.owner:Notify("Your spinal cord is damaged.",true,"spinalcord",4)
	end

	addPain(org, dmg * 2, "body")
	timer.Simple(0, function() hg.LightStunPlayer(org.owner) end)
	org.shock = org.shock + dmg * 5
	return result,vecrand
end

local function shouldTriggerTinnitus(dmgInfo, damage, hasHelmet)
	if damage < 0.1 then return false end
	local chance = 30
	if dmgInfo:IsDamageType(DMG_CLUB) then
		chance = hasHelmet and 12 or 50
	elseif dmgInfo:IsDamageType(DMG_SLASH) then
		chance = hasHelmet and 8 or 20
	end
	return math.random(100) <= chance
end

local function applySkullTinnitus(targetPlayer, skullDamage, impactDamage)
	if not IsValid(targetPlayer) or not targetPlayer:IsPlayer() or not targetPlayer.AddTinnitus then return end
	local duration = math.Clamp(skullDamage * 9 + impactDamage * 0.45, 0.75, 5)
	targetPlayer:AddTinnitus(duration, true)
end

local function sendHeadTraumaFlash(org, dmg, dmgInfo, boneDelta, concussionGain, brainGain, forceSevere)
	if not org.isPly or not IsValid(org.owner) or not org.owner:IsPlayer() then return end

	local target = org.owner
	if (dmg or 0) > 0.15 then org.headBlowAt = CurTime() end
	if (target.HeadDisorientFlashCooldown or 0) > CurTime() then return end

	dmg = math.max(dmg or 0, 0)
	boneDelta = math.max(boneDelta or 0, 0)
	concussionGain = math.max(concussionGain or 0, 0)
	brainGain = math.max(brainGain or 0, 0)
	if boneDelta <= 0.01 and concussionGain <= 0.05 and brainGain <= 0 and dmg < 0.05 then return end

	local hasBrainDamage = brainGain > 0
	local hasConcussion = concussionGain > 0.05
	local isSevere = forceSevere or hasBrainDamage or boneDelta >= 0.35 or concussionGain >= 1.5
	local skullNow = org.skull or 0
	local skullFissured = boneDelta > 0.01 and skullNow >= 0.6 and skullNow - boneDelta < 0.6
	local playConcussionSound = brainGain > 0.01 or boneDelta >= 0.35 or skullFissured or concussionGain >= 1.5 or org.needotrub or org.otrub
	local timeScale = math.Clamp(0.35 + boneDelta * 0.8 + concussionGain * 0.2 + brainGain, 0.35, isSevere and 1.35 or 0.5)
	local flashSize = math.Clamp(400 + dmg * 260 + boneDelta * 1500 + concussionGain * 180 + brainGain * 900, 400, isSevere and 3200 or 1000)
	if isSevere then
		timeScale = math.max(timeScale, 1)
		flashSize = math.max(flashSize, 2400)
	end

	local eyePos = target:EyePos()
	local eyeAng = target:EyeAngles()
	local worldPos = eyePos + eyeAng:Forward() * 16
	local incomingPos = dmgInfo:GetDamagePosition()
	if incomingPos ~= vector_origin then
		local incomingDir = (incomingPos - eyePos):GetNormalized()
		worldPos = eyePos + eyeAng:Right() * (eyeAng:Right():Dot(incomingDir) * 160) + eyeAng:Up() * (eyeAng:Up():Dot(incomingDir) * 100) + eyeAng:Forward() * 16
	end

	target.HeadDisorientFlashCooldown = CurTime() + 0.15

	timer.Simple(0, function()
		if not IsValid(target) or not target:Alive() or target.organism ~= org or not org.alive or org.otrub then return end

		net.Start("headtrauma_flash")
			net.WriteVector(worldPos)
			net.WriteFloat(timeScale)
			net.WriteInt(math.floor(flashSize), 20)
			net.WriteBool(isSevere)
			net.WriteBool(false)
			net.WriteBool(hasBrainDamage)
			net.WriteBool(hasConcussion)
			net.WriteBool(playConcussionSound and true or false)
			net.WriteBool(isSevere)
		net.Send(target)
	end)
end

util.AddNetworkString("hg_sudden_blackout")

hook.Add("HG_OnOtrub", "hg/blackout/sudden-head-hit", function(ply)
	if not IsValid(ply) or not ply:IsPlayer() then return end

	local org = ply.organism
	if not org or CurTime() - (org.headBlowAt or -math.huge) > 1.5 then return end

	org.headBlowAt = nil
	if math.Rand(0, 1) > 0.4 then return end

	net.Start("hg_sudden_blackout")
	net.Send(ply)
end)

local input_list = hg.organism.input_list
local toothModel = Model("models/phobias/general/tooth/tooth.mdl")
local toothFallbackModel = Model("models/grub_nugget_small.mdl")

local function SpawnTeeth(org, count, hitPos, forceDir, violent)
	local owner = org.owner
	if not IsValid(owner) then return end

	local character = hg.GetCurrentCharacter(owner)
	if not IsValid(character) then character = owner end

	local pos = isvector(hitPos) and hitPos or nil
	if not pos then
		local headBone = character:LookupBone("ValveBiped.Bip01_Head1")
		pos = headBone and character:GetBonePosition(headBone) or character:WorldSpaceCenter()
	end

	local direction = isvector(forceDir) and forceDir:GetNormalized() or character:GetForward()
	local baseVelocity = character:GetVelocity()
	local model = util.IsValidModel(toothModel) and toothModel or toothFallbackModel

	local speedMul = violent and 1.8 or 1
	local spread = violent and 110 or 55

	local total = math.min(count, violent and 8 or 4)

	local function spawnOne()
		local tooth = ents.Create("prop_physics")
		if not IsValid(tooth) then return end

		tooth:SetModel(model)
		tooth:SetPos(pos + VectorRand(-2, 2))
		tooth:SetAngles(AngleRand())
		tooth:SetModelScale(math.Rand(0.85, 1.1), 0)
		tooth:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
		tooth:Spawn()
		tooth:Activate()

		local phys = tooth:GetPhysicsObject()
		if IsValid(phys) then
			phys:SetMass(0.05)
			phys:SetVelocity(baseVelocity + direction * math.Rand(90, 180) * speedMul + VectorRand(-spread, spread) + vector_up * math.Rand(20, 70) * speedMul)
			phys:AddAngleVelocity(VectorRand(-500, 500))
		end

		tooth:AddCallback("PhysicsCollide", function(ent, data)
			if ent.toothLanded or data.Speed < 45 then return end
			ent.toothLanded = true
			ent:EmitSound("physics/plaster/drywall_impact_hard" .. math.random(3) .. ".wav", 45, math.random(145, 165), 0.25)
		end)

		timer.Simple(18, function()
			if IsValid(tooth) then tooth:SetModelScale(0, 2) end
		end)
		SafeRemoveEntityDelayed(tooth, 20)
	end

	for i = 1, total do
		timer.Simple(0.03 * i, spawnOne)
	end

	timer.Simple(0, function()
		local effect = EffectData()
		effect:SetOrigin(pos)
		effect:SetNormal(direction)
		hg.BloodImpactEffect(effect, true, true)
	end)
end

local heavyBlow = {jaw = 0.3, skull = 0.4, chargeSpeed = 160, jawConcussion = 1.9, skullConcussion = 2.4}

local function addBadConcussion(org, intensity)
	local concussion = hg.organism.module.concussion
	if not concussion or not concussion.AddConcussion then return end
	if hg.organism.IsBrainDamageIgnored and hg.organism.IsBrainDamageIgnored(org) then return end
	local tick = engine.TickCount()
	if org.badConcussionTick == tick then return end
	org.badConcussionTick = tick
	concussion.AddConcussion(org, intensity, 25)
end

local function isChargingHit(org, dmgInfo)
	local attacker = dmgInfo:GetAttacker()
	local owner = org.owner
	if not IsValid(attacker) or not IsValid(owner) or attacker == owner or not attacker:IsPlayer() then return false end
	local toVictim = hg.GetCurrentCharacter(owner):WorldSpaceCenter() - attacker:WorldSpaceCenter()
	toVictim.z = 0
	toVictim:Normalize()
	return attacker:GetVelocity():Dot(toVictim) >= heavyBlow.chargeSpeed
end

input_list.jaw = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet, impact)
	local oldDmg = org.jaw
	local incomingDmg = dmg
	local rawDamageType = dmgInfo:GetDamageType()

	local result, vecrand = damageBone(org, 0.25, dmg, dmgInfo, "jaw", boneindex, dir, hit, ricochet)
	local jawDelta = math.max(org.jaw - oldDmg, 0)
	org.teethLost = math.Clamp(org.teethLost or 0, 0, 32)

	local jawPain = math.Clamp(incomingDmg * 10 + jawDelta * 28, 0, 38)
	addPain(org, jawPain, "head")
	if hg.organism.AddInstantPain then hg.organism.AddInstantPain(org, jawPain * 0.45, "head") else org.avgpain = math.min((org.avgpain or 0) + jawPain * 0.45, 150) end
	org.shock = math.min((org.shock or 0) + jawPain * 0.5, 95)

	if org.consciousness then
		local consciousnessDrain = math.Clamp(incomingDmg * 0.015 + jawDelta * 0.18, 0, 0.18)
		org.consciousness = math.max(org.consciousness - consciousnessDrain, 0)
	end

	if org.alive and not org.otrub and incomingDmg > 0.25 then
		local knockoutChance = math.Clamp((incomingDmg - 0.15) * 0.9 + jawDelta * 0.4, 0, 0.7)
		if math.Rand(0, 1) < knockoutChance then
			org.needotrub = true
			org.consciousness = math.min(org.consciousness or 1, 0.18)
		end
	end

	if incomingDmg >= 0.08 and org.teethLost < 32 then
		local typeMul = 0.35
		local blunt = false
		local ballistic = false
		if bit.band(rawDamageType, DMG_CLUB) ~= 0 then
			typeMul = 1.35
			blunt = true
		elseif bit.band(rawDamageType, DMG_CRUSH) ~= 0 or bit.band(rawDamageType, DMG_FALL) ~= 0 then
			typeMul = 1.15
			blunt = true
		elseif bit.band(rawDamageType, DMG_BUCKSHOT) ~= 0 then
			typeMul = 1
			ballistic = true
		elseif bit.band(rawDamageType, DMG_BULLET) ~= 0 then
			typeMul = 0.75
			ballistic = true
		elseif bit.band(rawDamageType, DMG_BLAST) ~= 0 then
			typeMul = 0.55
		elseif bit.band(rawDamageType, DMG_SLASH) ~= 0 then
			typeMul = 0.25
		end

		local severity = math.Clamp(incomingDmg * 0.55 + jawDelta * 1.6, 0, 2)
		local hitEnergy = istable(impact) and impact.ballisticVersion and (impact.energyBefore or 0) or 0
		local catastrophic = (ballistic and (hitEnergy >= 38 or incomingDmg >= 1.6)) or (blunt and incomingDmg >= 2.2) or incomingDmg >= 3

		local lost = 0
		if catastrophic then
			lost = 32 - org.teethLost
		elseif ballistic or blunt or math.Rand(0, 1) < math.Clamp(severity * typeMul * 1.5, 0.1, 0.85) then
			lost = math.random(1, math.Clamp(math.ceil(severity * 3.5 * typeMul), 1, 8))
			if (org.jaw == 1 and oldDmg < 1) or severity > 1.25 then
				lost = lost + math.random(1, 4)
			end
		end

		if lost > 0 then
			local teethBefore = 32 - org.teethLost
			lost = math.min(lost, teethBefore)
			org.teethLost = org.teethLost + lost
			SpawnTeeth(org, lost, hit, dir, catastrophic)

			if catastrophic and org.teethLost >= 32 and teethBefore >= 16 then
				local attacker = dmgInfo:GetAttacker()
				if IsValid(attacker) and attacker:IsPlayer() and attacker ~= org.owner then
					hook.Run("HG_AllTeethKnockedOut", attacker, org.owner)
				end
			end
			bloodBurst(org, dmgInfo, math.min(2 + lost * 0.5, 8), hit)
			addPain(org, math.min(4 + lost * 3, 45), "head")
			org.shock = math.min((org.shock or 0) + math.min(1 + lost * 1.5, 30), 95)
			hg.AddHarmToAttacker(dmgInfo, lost * 0.08, "Teeth loss harm")

			if IsValid(org.owner) and hg.organism.AddWoundManual then
				hg.organism.AddWoundManual(org.owner, math.min(4 + lost * 2, 18), Vector(1, -3, 0), angle_zero, "ValveBiped.Bip01_Head1", CurTime())
				org.owner:EmitSound("physics/flesh/flesh_bloody_impact_hard1.wav", 65, math.random(105, 120), 0.7)
			end

			if org.isPly then
				local allGone = org.teethLost >= 32 and lost > 1
				local message = allGone and "All of your teeth are gone." or lost == 1 and "You lost a tooth." or ("You lost " .. lost .. " teeth.")
				if hasNewThoughts(org) then
					sendThought(org, message, "thought_teeth", 3, Color(255, 210, 210))
				else
					notifyOwner(org, allGone and "MY TEETH... ALL OF THEM ARE GONE" or lost == 1 and "I lost a tooth." or ("I lost " .. lost .. " teeth."), true, "teeth", 2)
				end
			end
		end
	end

	hg.AddHarmToAttacker(dmgInfo, (org.jaw - oldDmg) * 3, "Jaw bone damage harm")

	if org.jaw == 1 and (org.jaw - oldDmg) > 0 and org.isPly then
		if !hasNewThoughts(org) then notifyOwner(org, hg.Thoughts.Pick(org.owner, "jaw_broken") or "", true, "jaw", 2) end
		sendThought(org, "Your jaw is broken.", "thought_jaw", 4, Color(255, 210, 210))
	end

	local dislocated = (org.jaw - oldDmg) > math.Rand(0.1, 0.3)

	if org.jaw == 1 then
		org.shock = org.shock + dmg * 40
		if hg.organism.AddInstantPain then hg.organism.AddInstantPain(org, dmg * 30, "head") else org.avgpain = org.avgpain + dmg * 30 end

		if oldDmg != 1 then
			addPain(org, 45, "head")
			if hg.organism.AddInstantPain then hg.organism.AddInstantPain(org, 30, "head") else org.avgpain = math.min((org.avgpain or 0) + 30, 150) end
			playBoneFractureSound(org.owner)
			if org.isPly and hg.QueuePainScream then hg.QueuePainScream(org.owner) end
			playBoneFractureSound(org.owner, severe_bonebreak_sounds)
		end
	end

	org.shock = org.shock + dmg * 3

	if dislocated then
		org.shock = org.shock + dmg * 20
		if hg.organism.AddInstantPain then hg.organism.AddInstantPain(org, dmg * 20, "head") else org.avgpain = org.avgpain + dmg * 20 end
		
		if !org.jawdislocation then
			playBoneFractureSound(org.owner)
			if org.isPly and hg.QueuePainScream then hg.QueuePainScream(org.owner) end
		end

		org.jawdislocation = true

		if org.isPly then
			if !hasNewThoughts(org) then notifyOwner(org, hg.Thoughts.Pick(org.owner, "jaw_dislocated") or "", true, "jaw", 2) end
			sendThought(org, "Your jaw is dislocated.", "thought_jawdislocated", 4, Color(255, 220, 220))
		end
	end

	if dmg > (bit.band(rawDamageType, DMG_CLUB + DMG_SLASH) ~= 0 and 0.36 or 0.26) then
		if org.isPly then timer.Simple(0, function() if org.alive and IsValid(org.owner) and org.owner:Alive() then hg.LightStunPlayer(org.owner,1 + dmg) end end) end
	end

	if org.alive and incomingDmg >= heavyBlow.jaw and bit.band(rawDamageType, DMG_CLUB) ~= 0 then
		addBadConcussion(org, heavyBlow.jawConcussion)
	end

	if (org.jaw - oldDmg) > 0.15 then
		local disorientationAdd = dmg * 0.5
		org.disorientation = math.min(org.disorientation + disorientationAdd, 1.5)

		if org.isPly and (org.jaw == 1 or (org.jaw - oldDmg) > 0.4) then
			org.owner.HeadDisorientFlashCooldown = nil
			sendHeadTraumaFlash(org, dmg, dmgInfo, org.jaw - oldDmg, 0, 0, true)
		end
	end

	if hg.organism.ApplyOrganTrauma then
		hg.organism.ApplyOrganTrauma(org, dmgInfo, incomingDmg, org.jaw - oldDmg, oldDmg, "brain")
	end

	return result, vecrand
end

hook.Add("CanListenOthers", "CantHaveShitInDetroit", function(output, input, isChat, teamonly, text)
	if IsValid(output) and output.organism and (output.organism.jaw == 1 or output.organism.jawdislocation) and output:Alive() and (output:IsSpeaking() or isChat) then
		addJawSpeechPain(output, isChat)
	end
end)


local function getSkullBurstPos(org, dmgInfo)
	local body = hg.GetCurrentCharacter(org.owner)
	local pos = dmgInfo:GetDamagePosition()
	if IsValid(body) and (pos:IsZero() or pos:DistToSqr(body:WorldSpaceCenter()) > 200 * 200) then
		local head = body:LookupBone("ValveBiped.Bip01_Head1")
		pos = head and body:GetBonePosition(head) or body:WorldSpaceCenter()
	end
	return pos
end

input_list.skull = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet, impact)
	local oldDmg = org.skull
	local oldBrain = org.brain or 0
	local ignoreBrainDamage = hg.organism.IsBrainDamageIgnored and hg.organism.IsBrainDamageIgnored(org)
	local brainEnergy = impact and impact.source == "physics" and math.max(impact.brainEnergy or impact.residualEnergy or 0, 0) or dmg
	local headOutcomeHandled = impact and impact.headOutcomeHandled
	local bluntMelee = dmgInfo:IsDamageType(DMG_CLUB) and not (impact and impact.source == "physics")
	local meleeContact = IsValid(dmgInfo:GetInflictor()) and dmgInfo:GetInflictor().MeleeDamageContact
	local fullCharge = meleeContact and meleeContact.fullCharge and not (impact and impact.source == "physics")
	local brainTransfer = hg.organism.SkullBrainTransfer and hg.organism.SkullBrainTransfer(oldDmg) or 1

	local result, vecrand, appliedSkullDmg = damageBone(org, 0.25, (bluntMelee and dmg * melee_skull_bone_mul or dmg) * (impact and impact.boneMul or 1), dmgInfo, "skull", boneindex, dir, hit, ricochet, oldDmg >= 1)
	if oldDmg >= 1 then
		result = 0
		if not (impact and impact.source == "physics") then
			repeatBloodBurst(org, dmgInfo, "skull", dmg, getSkullBurstPos(org, dmgInfo))
			if not dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT + DMG_BLAST) and hg.organism.input_list.brainFrontal then
				hg.organism.input_list.brainFrontal(org, bone, dmg, dmgInfo)
			end
		end
	end
	local inflictor = dmgInfo:GetInflictor()
	local rawDamageType = impact and impact.rawDamageType or dmgInfo:GetDamageType()
	local isStab = bit.band(rawDamageType, DMG_SLASH) != 0 and not (IsValid(inflictor) and inflictor.slash)
	local helmet = org.owner.armors and org.owner.armors["head"]
	local functionalHelmet = helmet and hg.armor.head and hg.armor.head[helmet]
		and not (org.owner.armors_broken and org.owner.armors_broken[helmet])
	local helmetApplied = (org.lastHeadArmorMitigation or 1) < 1
	local helmetProtectedHit = functionalHelmet and helmetApplied

	if isStab and functionalHelmet and helmetApplied then
		org.skull = oldDmg
	end
	if fullCharge and not helmetProtectedHit and oldDmg < 1 then
		org.skull = 1
		if bit.band(rawDamageType, DMG_SLASH) ~= 0 then
			if hg.organism.input_list.brainFrontal then hg.organism.input_list.brainFrontal(org, bone, dmg, dmgInfo) end
			if hg.organism.AddBrainHemorrhage then hg.organism.AddBrainHemorrhage(org, 0.12, 0.003) end
			for i = 1, 3 do
				hg.organism.AddWoundManual(org.owner, 40, VectorRand(-2, 2), angle_zero, "ValveBiped.Bip01_Head1", CurTime())
			end
		end
	end
	if oldDmg < 1 and org.skull >= 1 and not dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT + DMG_BLAST) then
		local excess = math.max((appliedSkullDmg or 0) - (1 - oldDmg), 0)
		if excess > 0 then
			if impact and impact.lane == "spine3" and hg.organism.input_list.spine3 then
				hg.organism.input_list.spine3(org, bone, excess * skull_break_neck_mul, dmgInfo)
			else
				if hg.organism.input_list.brainFrontal then hg.organism.input_list.brainFrontal(org, bone, excess, dmgInfo) end
				if not ignoreBrainDamage then org.brain = math.min((org.brain or 0) + excess * skull_break_brain_mul, 1) end
			end
		end
		if (bluntMelee or dmgInfo:IsDamageType(DMG_SLASH)) and not fullCharge then result = 1 end
	end
	if isMelee(dmgInfo) and oldDmg < 1 and org.skull < 1 and dmg > 0.3 and dmg < 1.35 then result = 1 end

	hg.AddHarmToAttacker(dmgInfo, (org.skull - oldDmg) * 4, "Skull bone damage harm")

	if org.skull == 1 then
		org.shock = org.shock + dmg * 40
		if hg.organism.AddInstantPain then hg.organism.AddInstantPain(org, dmg * 30, "head") else org.avgpain = org.avgpain + dmg * 30 end

		if oldDmg != 1 then
			local pos = getSkullBurstPos(org, dmgInfo)
			playSkullFractureSound(pos)
			if not (impact and impact.source == "physics") then
				bloodBurst(org, dmgInfo, math.Clamp(4 + dmg * 2, 7, 10), pos, true, dmg, true)
			end
			sendThought(org, "Your skull is broken.", "thought_skull", 4, Color(255, 180, 180))
			if org.isPly and hg.QueuePainScream then hg.QueuePainScream(org.owner) end

			if bluntMelee and org.alive and not org.otrub and not helmetProtectedHit then
				org.needotrub = true
				org.consciousness = math.min(org.consciousness or 1, 0.08)
				headOutcomeHandled = true
			end
		end
	end

	org.shock = org.shock + dmg * 3

	local rnd = not headOutcomeHandled and (math.random(10) == 1 or dmgInfo:IsDamageType(DMG_CRUSH)) and brainEnergy > 0.05

	org.brain = math.min(org.brain + (rnd and dmg * 0.05 * brainTransfer or 0), 1)
	if not ignoreBrainDamage and impact and impact.source == "physics" and oldDmg >= 1 and brainEnergy > 0.05 then
		org.brain = math.min(org.brain + math.Clamp(brainEnergy * 0.06, 0.005, 0.12), 1)
	end

	if math.random(1, 4) == 1 then
		local eye_dmg = dmg * math.Rand(0.8, 1.5)
		if math.random(1, 2) == 1 then
			if hg.organism.input_list.eyeL then hg.organism.input_list.eyeL(org, bone, eye_dmg, dmgInfo) end
		else
			if hg.organism.input_list.eyeR then hg.organism.input_list.eyeR(org, bone, eye_dmg, dmgInfo) end
		end
	end

	if (org.skull - oldDmg) > 0.6 and brainEnergy > 0.05 then
		org.brain = math.min(org.brain + 0.1 * (hg.organism.SkullBrainTransfer and hg.organism.SkullBrainTransfer(org.skull) or 1), 1)
	end

	if not ignoreBrainDamage and brainEnergy > 0.05 and org.brain >= hg.organism.BRAIN_COMA and math.random(3) == 1 and (rnd or (org.skull - oldDmg) > 0.6) then
		org.shock = 70
	end

	if dmg > (bit.band(rawDamageType, DMG_CLUB + DMG_SLASH) ~= 0 and 0.52 or 0.4) and not (impact and impact.noStun) then
		if org.isPly then
			timer.Simple(0, function()
				hg.LightStunPlayer(org.owner,1 + dmg)
			end)
		end
	end
	
	org.shock = org.shock + (dmg > 1 and 50 or dmg * 10)

	org.disorientation = math.min(org.disorientation + (isCrush(dmgInfo) and dmg * 1 or dmg * 1), 1.5)

	local skullDelta = math.max(org.skull - oldDmg, 0)
	local brainDelta = math.max(org.brain - oldBrain, 0)
	local skullBrokeNow = oldDmg < 1 and org.skull >= 1
	local skullConsciousDelta = skullBrokeNow and skullDelta or 0
	local hasHelmet = org.owner.armors and org.owner.armors["head"] != nil
	local concussionGain = 0
	local headTraumaSeverity = skullConsciousDelta * 2.8 + brainDelta * 5.5 + math.Clamp(brainEnergy * 0.1, 0, 1)
	if not headOutcomeHandled and org.alive and not org.otrub and headTraumaSeverity >= 0.85 then
		local knockoutChance = math.Clamp((headTraumaSeverity - 0.65) * 0.18 + brainDelta * 0.35, 0, helmetProtectedHit and 0.06 or 0.34)
		if math.Rand(0, 1) < knockoutChance then
			org.needotrub = true
			org.consciousness = math.min(org.consciousness or 1, 0.08)
			org.shock = math.min((org.shock or 0) + 12 + brainDelta * 20, 95)
			headOutcomeHandled = true
		end
	end
	if org.alive and not org.otrub and not isStab and not (impact and impact.source == "physics")
		and dmgInfo:IsDamageType(DMG_CLUB + DMG_CRUSH) and dmg > bluntTuning.dazeStart then
		local helmetMul = helmetProtectedHit and 0.25 or 1
		if not ignoreBrainDamage then
			local brainChance = math.Clamp((dmg - bluntTuning.brainStart) * bluntTuning.brainSlope, 0, bluntTuning.brainMax) * helmetMul * brainTransfer
			if math.Rand(0, 1) < brainChance then
				org.brain = math.min((org.brain or 0) + dmg * math.Rand(0.04, 0.14), 1)
				brainDelta = math.max(org.brain - oldBrain, 0)
			end
		end
		if not headOutcomeHandled and not org.needotrub then
			local knockoutChance = math.Clamp((dmg - bluntTuning.koStart) * bluntTuning.koSlope, 0, bluntTuning.koMax) * helmetMul
			if math.Rand(0, 1) < knockoutChance then
				org.needotrub = true
				org.consciousness = math.min(org.consciousness or 1, 0.12)
				org.shock = math.min((org.shock or 0) + 10, 95)
				headOutcomeHandled = true
			else
				local dazed = math.min(dmg * 1.4, 1.1) * (helmetProtectedHit and 0.4 or 1)
				org.disorientation = math.min((org.disorientation or 0) + dazed, 1.5)
				org.consciousness = math.max((org.consciousness or 1) - math.min(dmg * 0.3, 0.45) * helmetMul, 0.2)
			end
		end
	end
	if not headOutcomeHandled and not org.needotrub and hg.organism.BrainHitKnockout and hg.organism.BrainHitKnockout(org, brainDelta) then
		org.shock = math.min((org.shock or 0) + 12 + brainDelta * 20, 95)
		headOutcomeHandled = true
	end
	if not (impact and impact.headOutcomeHandled) and hg.organism.module.concussion and hg.organism.module.concussion.AddHeadTrauma then
		concussionGain = hg.organism.module.concussion.AddHeadTrauma(org, skullConsciousDelta, brainDelta, brainEnergy * (helmetProtectedHit and 1.8 or 1), dmgInfo)
	end

	if not ignoreBrainDamage and not isStab and brainEnergy > 0.05 then
		local headDmg = math.min(dmg, brainEnergy) * (hasHelmet and 0.3 or 1)
		org.disorientation = math.min(org.disorientation + math.min(headDmg * 0.15, 1.5), 1.5)
		if hg.organism.ApplyOrganTrauma then
			hg.organism.ApplyOrganTrauma(org, dmgInfo, headDmg, org.skull - oldDmg, oldDmg, "brain")
		end
	end

	sendHeadTraumaFlash(org, dmg, dmgInfo, skullDelta, concussionGain, brainDelta)

	if (org.skull - oldDmg) > 0.02 then
		local disorientationAdd = math.min(dmg * 1.5, 2.0)
		local hasHelmet = org.owner.armors and org.owner.armors["head"] != nil
		local effectiveDisorient = hasHelmet and disorientationAdd * 0.3 or disorientationAdd
		org.disorientation = math.min(org.disorientation + effectiveDisorient, 1.5)

	end

	if bluntMelee and meleeContact and org.alive and dmg >= heavyBlow.skull then
		addBadConcussion(org, helmetProtectedHit and 1 or heavyBlow.skullConcussion)
		if not helmetProtectedHit and isChargingHit(org, dmgInfo) then
			local tick = engine.TickCount()
			if not ignoreBrainDamage and org.chargedHeadTick ~= tick then
				org.chargedHeadTick = tick
				org.brain = math.min((org.brain or 0) + math.Clamp(dmg * 0.15, 0.06, 0.16), 1)
			end
			org.needotrub = true
			org.consciousness = math.min(org.consciousness or 1, 0.08)
		end
	end

	return result,vecrand
end

local function damageLungFromRibs(org, brokenRibs)
	if not org.lungsL or not org.lungsR then return end

	local chance = math.Clamp(0.04 + brokenRibs * 0.035, 0, 0.46)
	if math.Rand(0, 1) > chance then return end

	local lung = math.random(2) == 1 and org.lungsL or org.lungsR
	local punctured = math.random(3) ~= 1
	if punctured then
		lung[2] = 1
	else
		lung[1] = math.min((lung[1] or 0) + math.Rand(0.05, 0.12) * (1 + brokenRibs / 12), 1)
	end

	org.internalBleed = math.min((org.internalBleed or 0) + math.Rand(0.15, 0.35) * (1 + brokenRibs / 12), 10)

	local msg = punctured and "A broken rib punctured my lung." or "I felt a broken rib dig into my lung."
	if hasNewThoughts(org) then
		org.injuryThoughtTime = CurTime()
		deliverThought(org, msg, punctured and "thought_ribs_lung" or "thought_ribs_lung_bruise", 4, Color(255, 210, 210))
	else
		notifyOwner(org, msg, 5, "ribs", 4)
	end
end

input_list.chest = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet)	
	local oldDmg = org.chest

	if dmgInfo:IsDamageType(DMG_SLASH+DMG_BULLET+DMG_BUCKSHOT) and math.random(5) == 1 then return 0, vector_origin end --random chance it passed through ribs

	if dmgInfo:IsDamageType(DMG_SLASH+DMG_BULLET+DMG_BUCKSHOT) and org.lungsL and org.lungsR and math.Rand(0, 1) < math.Clamp(0.15 + dmg * 0.5, 0.15, 0.6) then
		local pleura = math.random(2) == 1 and org.lungsL or org.lungsR
		pleura[2] = 1
	end

	local inflictor = dmgInfo:GetInflictor()
	local ribDmg = dmg
	local ribThreshold = inflictor.RibBreakThreshold
	if ribThreshold then
		local tick = engine.TickCount()
		if org.ribImpactTick == tick then
			ribDmg = 0
		else
			org.ribImpactTick = tick
			ribDmg = math.max(dmg - ribThreshold, 0)
		end
	end

	local result, vecrand = damageBone(org, 0.1, ribDmg / 4 * (inflictor.RibBreakMul or 1), dmgInfo, "chest", boneindex, dir, hit, ricochet, true)
	
	hg.AddHarmToAttacker(dmgInfo, (org.chest - oldDmg) * 3, "Ribs bone damage harm")

	if oldDmg < 1 and org.chest >= 1 then playBoneFractureSound(org.owner, severe_bonebreak_sounds) end

	addPain(org, dmg * 1.5, "body")
	org.shock = org.shock + dmg * 1.5

	if org.isPly and (not org.brokenribs or (org.brokenribs ~= math.Round(org.chest * 12))) then
		local previousRibs = org.brokenribs or 0
		org.brokenribs = math.Round(org.chest * 12)

		if org.brokenribs > 0 then
			if org.brokenribs > previousRibs and hasNewThoughts(org) and not org.otrub then
				org.injuryThoughtTime = CurTime()
				deliverThought(org, describeBrokenRibs(org.brokenribs), "thought_ribs_broken", 2, Color(255, 210, 210))
			end

			if not hg.SimpleHealth.RibTissueDamage(org, org.brokenribs - previousRibs) then
				damageLungFromRibs(org, org.brokenribs)
			end

			playBoneFractureSound(org.owner)
			if org.brokenribs > previousRibs and hg.QueuePainScream then hg.QueuePainScream(org.owner) end

			return math.min(0, result)
		end
	end

	return result * 0.5, vecrand
end

input_list.pelvis = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet)
	local oldDmg = org.pelvis
	addPain(org, dmg * 1, "lower")
	org.shock = org.shock + dmg * 1

	local result = damageBone(org, 0.15, dmg * 0.5, dmgInfo, "pelvis", boneindex, dir, hit, ricochet)
	
	hg.AddHarmToAttacker(dmgInfo, (org.pelvis - oldDmg) / 2, "Pelvis bone damage harm")

	if oldDmg < 1 and org.pelvis == 1 then playBoneFractureSound(org.owner, severe_bonebreak_sounds) end

	if org.isPly and oldDmg < 1 and org.pelvis == 1 then
		org.internalBleed = math.min((org.internalBleed or 0) + 4.5, 10)
		if hg.QueuePainScream and canFeelPain(org, "lower") then hg.QueuePainScream(org.owner) end

		if hasNewThoughts(org) then
			sendThought(org, "You broke your pelvis.", "thought_pelvis", 4, Color(255, 210, 210))
		else
			notifyOwner(org, hg.Thoughts.Pick(org.owner, "pelvis_broken") or "", 5, "pelvis", 4)
		end
	end

	return result
end

local function upper_limb(org, bone, dmg, dmgInfo, amputate_key, limb_key, segment, boneindex, dir, hit, ricochet)
	hg.organism.SyncLimbSegments(org, limb_key)
	local healthKey = segmentHealthKey(limb_key, segment)
	local otherBroken = (org[segmentHealthKey(limb_key, otherSegment(segment))] or 0) >= 1
	local oldDmg = org[healthKey]
	local dmg = dmg * 2.0
	local amputateThreshold = org.isPly and player_crush_amputation_threshold or 4

	if dmgInfo:IsDamageType(DMG_CRUSH) and dmg > amputateThreshold then
		local targetLimb = org[limb_key.."amputated"] and amputate_key or limb_key
		if !org[targetLimb.."amputated"] then hg.organism.AmputateLimb(org, targetLimb, nil, dmgInfo) end
		return 0
	end

	if org[healthKey] == 1 then return 0 end

	local result, vecrand = damageBone(org, 0.3, dmg, dmgInfo, healthKey, boneindex, dir, hit, ricochet)

	local d = org[healthKey]
	if resolveGreenstick(org, healthKey, oldDmg, d) then return result, vecrand end
	org[healthKey] = org[healthKey] * bluntTuning.retention(dmgInfo)

	if d < 0.5 then return 0 end
	if d < 1 then return result, vecrand end

	if IsValid(org.owner) and org.owner:IsPlayer() and !org[amputate_key.."amputated"] then org.just_damaged_bone = CurTime() end

	local stabilized = org[limb_key.."stabilized"]

	if not shouldDislocateLimb(org, limb_key, segment, dmgInfo, hit) then
		org[healthKey] = 1
		if hg.fakeBoneFlop then
			hg.fakeBoneFlop.SetLimbSegmentState(org, limb_key, segment, not stabilized)
		end

		if not stabilized then
			addBoneFracturePain(org, 55, (limb_key == "lleg" or limb_key == "rleg") and "lower" or "body")
			org.immobilization = org.immobilization + d * 25
		else
			addBoneFracturePain(org, 10, (limb_key == "lleg" or limb_key == "rleg") and "lower" or "body")
			org.immobilization = org.immobilization + d * 5
		end
		org.owner:AddTraumaAdrenaline(1)
		org.fearadd = org.fearadd + 0.5

		if hasNewThoughts(org) then
			sendThought(org, limbInjuryText(org, "Your " .. segmentName[limb_key][segment] .. " is broken.", "broken_" .. limb_key), "thought_broke" .. limb_key .. segment, 1, Color(255, 210, 210))
		else
			notifyBoneBreak(org, limb_key, hg.Thoughts.Pick(org.owner, (limb_key == "rarm" or limb_key == "larm") and "broke_arm" or "broke_leg") or "", "broke" .. limb_key .. segment)
		end

		playBoneFractureSound(org.owner)
		local region = (limb_key == "lleg" or limb_key == "rleg") and "lower" or "body"
		if org.isPly and hg.QueuePainScream and canFeelPain(org, region) then hg.QueuePainScream(org.owner) end
		if otherBroken then compoundFractureResponse(org, limb_key, region, stabilized) end
	else
		doDislocate(org, limb_key, d, segment)
	end

	hg.AddHarmToAttacker(dmgInfo, (org[healthKey] - oldDmg) * 1.5, "Upper limb bone damage harm")

	return result, vecrand
end

local function settleLimb(org, key, ...)
	refreshLimbAggregate(org, key)
	return ...
end

input_list.rarmup = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet) return settleLimb(org, "rarm", upper_limb(org, bone * 1.25, dmg, dmgInfo, "rarmup", "rarm", "up", boneindex, dir, hit, ricochet)) end
input_list.rarmdown = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet) return settleLimb(org, "rarm", arms(org, bone, dmg, dmgInfo, "rarm", "down", boneindex, dir, hit, ricochet)) end
input_list.larmup = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet) return settleLimb(org, "larm", upper_limb(org, bone * 1.25, dmg, dmgInfo, "larmup", "larm", "up", boneindex, dir, hit, ricochet)) end
input_list.larmdown = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet) return settleLimb(org, "larm", arms(org, bone, dmg, dmgInfo, "larm", "down", boneindex, dir, hit, ricochet)) end
input_list.rlegup = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet) return settleLimb(org, "rleg", upper_limb(org, bone, dmg * 1.25, dmgInfo, "rlegup", "rleg", "up", boneindex, dir, hit, ricochet)) end
input_list.rlegdown = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet) return settleLimb(org, "rleg", legs(org, bone, dmg, dmgInfo, "rleg", "down", boneindex, dir, hit, ricochet)) end
input_list.llegup = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet) return settleLimb(org, "lleg", upper_limb(org, bone, dmg * 1.25, dmgInfo, "llegup", "lleg", "up", boneindex, dir, hit, ricochet)) end
input_list.llegdown = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet) return settleLimb(org, "lleg", legs(org, bone, dmg, dmgInfo, "lleg", "down", boneindex, dir, hit, ricochet)) end
input_list.spine1 = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet) return spine(org, bone, dmg, dmgInfo, 1, boneindex, dir, hit, ricochet) end
input_list.spine2 = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet) return spine(org, bone, dmg, dmgInfo, 2, boneindex, dir, hit, ricochet) end
input_list.spine3 = function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet) return spine(org, bone, dmg, dmgInfo, 3, boneindex, dir, hit, ricochet) end

function hg.organism.BluntLimbImpact(org, boneName, dmgInfo, hit, impact)
	local name = bluntTuning.contactBones[boneName or ""]
	if not name or org.superfighter or impact.limbBoneHit or not dmgInfo:IsDamageType(DMG_CLUB) then return end
	local inflictor = dmgInfo:GetInflictor()
	if not IsValid(inflictor) or not inflictor.MeleeBoneMul then return end
	local damage = dmgInfo:GetDamage()
	input_list[name](org, 1, damage / 25 * bluntTuning.contactMul, dmgInfo, nil, vector_origin, hit, false, impact)
	dmgInfo:SetDamage(damage)
end

local function spineThresholds(name)
	if name == "spine3" then return 1, hg.organism.fake_spine3 or 0.75 end

	return hg.organism["fake_" .. name] or 1
end

local function repairSpines(owner, org, timeValue)
	if hg.organism.GetRepairPower(owner, org) <= 0 then return end

	local heal = timeValue / spine_thiamine_heal_time * hg.organism.RecoveryMul(org)
	local crossed = false
	for _, name in ipairs({"spine1", "spine2", "spine3"}) do
		local current = tonumber(org[name]) or 0
		local limit = select(2, spineThresholds(name)) or spineThresholds(name)
		if current >= limit then
			local mend = (org[name .. "ThiamineMend"] or 0) + timeValue * hg.organism.RecoveryMul(org)
			if mend >= spine_thiamine_mend_time then
				org[name .. "ThiamineMend"] = nil
				org[name] = limit - 0.001
				crossed = true
			else
				org[name .. "ThiamineMend"] = mend
			end
		elseif current > 0 then
			org[name] = math.max(current - heal, 0)
		end
	end

	if crossed and hg.fakeBoneFlop and hg.fakeBoneFlop.ReconcileSpine and hg.fakeBoneFlop.ReconcileSpine(org) then
		hg.fakeBoneFlop.ScheduleRebuild(owner)
	end
end

hook.Add("Org Think", "homigrad_spinal_cord", function(owner, org, timeValue)
	if not org.alive then return end

	repairSpines(owner, org, timeValue)

	local anyFull = false
	for _, name in ipairs({"spine2", "spine3"}) do
		if hg.IsSpineFullyBroken and hg.IsSpineFullyBroken(org, name) then
			anyFull = true
			org[name .. "stabilized"] = false
			org[name .. "splinted"] = false
		else
			org[name .. "CordRolled"] = nil
			if org[name .. "stabilized"] then
				local healMul = (org[name .. "splinted"] and spine_splint_heal_mul or 1) * hg.organism.RecoveryMul(org)
				org[name] = math.max((org[name] or 0) - timeValue / spine_heal_time * healMul, 0)
				if org[name] < 0.05 then
					org[name] = 0
					org[name .. "stabilized"] = false
					org[name .. "splinted"] = false
				end
			end
		end
	end

	if not anyFull then
		org.spinalBradypneaTarget = 0
		org.spinalBradycardiaTarget = 0
	end
	org.spinalBradypnea = math.Approach(org.spinalBradypnea or 0, org.spinalBradypneaTarget or 0, timeValue / spinal_failure_onset)
	org.spinalBradycardia = math.Approach(org.spinalBradycardia or 0, org.spinalBradycardiaTarget or 0, timeValue / spinal_failure_onset)
end)

hook.Add("Org Think", "homigrad_bone_stabilization", function(owner, org, timeValue)
	if not org.alive then return end

	org._zsh_stab_prev = org._zsh_stab_prev or {}

	for _, info in ipairs({
		{key = "larm", segs = {"up", "down"}},
		{key = "rarm", segs = {"up", "down"}},
		{key = "lleg", segs = {"up", "down"}},
		{key = "rleg", segs = {"up", "down"}},
	}) do
		local key = info.key
		local stabilized = org[key .. "stabilized"]
		hg.organism.SyncLimbSegments(org, key)
		local broke = hg.IsLimbFractured(org, key) or org[key .. "dislocation"]

		if not stabilized or not broke then
			org._zsh_stab_prev[key] = false
		else
			local prev = org._zsh_stab_prev[key]
			if not prev then
				if hg.fakeBoneFlop then
					for _, seg in ipairs(info.segs) do
						hg.fakeBoneFlop.SetLimbSegmentState(org, key, seg, false)
					end
				end
				org.painadd = math.max(org.painadd - 25, 0)
				org.immobilization = math.max(org.immobilization - (broke and 100 or 40), 0)
			end

			org.painadd = math.Approach(org.painadd, 0, timeValue * 5)
			org.immobilization = math.Approach(org.immobilization, 0, timeValue * 10)

			org._zsh_stab_prev[key] = true
		end
	end
end)
