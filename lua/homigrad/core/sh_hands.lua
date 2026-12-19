hg.GreenstickThreshold = 0.85

function hg.GetLimbSegmentDamage(org, limb)
	if not org then return 0, 0 end
	local up, down = tonumber(org[limb .. "_up"]), tonumber(org[limb .. "_down"])
	if up == nil and down == nil then
		local aggregate = math.Clamp(tonumber(org[limb]) or 0, 0, 1)
		if aggregate > 0.75 then up = aggregate else down = aggregate / 0.75 end
	end
	return math.Clamp(up or 0, 0, 1), math.Clamp(down or 0, 0, 1)
end

function hg.IsLimbBoneFractured(org, limb)
	local up, down = hg.GetLimbSegmentDamage(org, limb)
	return math.max(up, down) >= 1
end

local function isTissueDisabled(org, limb)
	return hg.SoftTissue ~= nil and hg.SoftTissue.IsDisabled(org, limb)
end

function hg.IsLimbFractured(org, limb)
	return hg.IsLimbBoneFractured(org, limb) or isTissueDisabled(org, limb)
end

function hg.IsLimbIncapacitated(org, limb)
	if not org then return false end
	if hg.GetSplintType and IsValid(org.owner) and hg.GetSplintType(org.owner, limb) == "immob" then return true end
	local up, down = hg.GetLimbSegmentDamage(org, limb)
	local upBroken = up >= 0.95
	local downBroken = down >= 0.95
	local dislocated = org[limb .. "_up_disl"] or org[limb .. "_down_disl"] or org[limb .. "dislocation"] or org[limb .. "dislocated"]
	return upBroken and downBroken or dislocated and (upBroken or downBroken) or false
end

function hg.IsArmUsable(org, limb)
	if not org then return true end
	local hand = limb == "larm" and "lhand" or "rhand"
	if org[limb .. "amputated"] or org[limb .. "upamputated"] or org[hand .. "amputated"] then return false end
	return not hg.IsLimbIncapacitated(org, limb)
end

function hg.HasUsableArm(org)
	return hg.IsArmUsable(org, "larm") or hg.IsArmUsable(org, "rarm")
end

function hg.UsesLeftHand(ply)
	local org = IsValid(ply) and ply.organism

	if not org or not (org.rarmamputated or org.rarmupamputated or org.rhandamputated) then return false end

	return hg.IsArmUsable(org, "larm")
end

function hg.GetLimbDebuffMultiplier(org)
	local analgesia = math.Clamp((tonumber(org.analgesia) or 0) + (tonumber(org.painkiller) or 0) * 0.3, 0, 1)
	return Lerp(analgesia, 1, 0.35)
end

local function baseLimbEffectiveness(org, limb, segment)
	if not org then return 1 end
	if hg.IsLimbIncapacitated(org, limb) then return 0 end
	local leg = limb == "lleg" or limb == "rleg"
	local extremity = limb == "lleg" and "lfoot" or limb == "rleg" and "rfoot" or limb == "larm" and "lhand" or "rhand"
	if org[limb .. "upamputated"] or (segment ~= "up" and (org[limb .. "amputated"] or org[extremity .. "amputated"])) then return 0 end

	local up, down = hg.GetLimbSegmentDamage(org, limb)
	if isTissueDisabled(org, limb) then down = 1 end
	local upDislocated = org[limb .. "_up_disl"]
	local downDislocated = org[limb .. "_down_disl"]
	if (org[limb .. "dislocation"] or org[limb .. "dislocated"]) and not upDislocated and not downDislocated then upDislocated = true end

	local debuff = leg and 1 or hg.GetLimbDebuffMultiplier(org)
	local function strength(damage, dislocated)
		local mechanical = 1 - (leg and 0.82 or 0.78) * damage ^ 1.3
		local power = math.min(1 - (1 - mechanical) * debuff, 1 - damage ^ 4 * 0.75)
		return dislocated and math.min(power, leg and 0.15 or 0.18) or power
	end
	local tissue = hg.SoftTissue and hg.SoftTissue.GetLimbFunction(org, limb) or 1
	up, down = strength(up, upDislocated), strength(down, downDislocated)
	if segment == "up" then return up * (0.85 + down * 0.15) * tissue end
	if segment == "down" then return down * up ^ 0.5 * tissue end
	return up ^ (leg and 0.9 or 0.75) * down ^ (leg and 0.75 or 0.9) * tissue
end

function hg.GetLimbEffectiveness(org, limb, segment)
	local value = baseLimbEffectiveness(org, limb, segment)
	if value > 0 and org and hg.GetSplintType and IsValid(org.owner) and hg.GetSplintType(org.owner, limb) == "mould" then
		return value * 0.75
	end
	return value
end

local arteryWeakness = {larm = 0.7, rarm = 0.7, lleg = 0.82, rleg = 0.82}

function hg.GetArteryWeakness(org, limb)
	local floor = arteryWeakness[limb]
	if not org or not floor then return 1 end
	return Lerp(math.Clamp(tonumber(org[limb .. "artery"]) or 0, 0, 1), 1, floor)
end

function hg.GetArmEffectiveness(ply, limb, segment)
	local org = IsValid(ply) and ply.organism
	if not org then return 1 end

	local hand = limb == "larm" and "lhand" or "rhand"
	if org[limb .. "amputated"] or org[limb .. "upamputated"] or org[hand .. "amputated"] then return 0 end

	local effectiveness = hg.GetLimbEffectiveness(org, limb, segment)

	local tourniquetCount = hg.GetTourniquetCountOnLimb and hg.GetTourniquetCountOnLimb(ply, limb) or 0
	if tourniquetCount == 0 then
		effectiveness = effectiveness * hg.GetArteryWeakness(org, limb)
	elseif tourniquetCount == 1 then
		effectiveness = effectiveness * 0.55
	elseif tourniquetCount >= 2 then
		effectiveness = effectiveness * 0.18
	end

	return math.Clamp(effectiveness, 0, 1)
end

local SHOCK_IMPAIR_START = 10
local SHOCK_IMPAIR_FULL = 60
local SHOCK_HANDLING_LOSS = 0.5
local PERFUSION_IMPAIR_START = 0.9
local PERFUSION_IMPAIR_FULL = 0.3
local MOBILITY_LOSS_MAX = 0.35
local BROKEN_EFFORT_START = 0.6
local BROKEN_EFFORT_BONUS = 0.5
local DISLOCATED_EFFORT_DAMAGE = 0.85

function hg.GetShockImpairment(org)
	if not istable(org) then return 0 end

	local shock = tonumber(org.shock) or 0

	return math.Clamp((shock - SHOCK_IMPAIR_START) / (SHOCK_IMPAIR_FULL - SHOCK_IMPAIR_START), 0, 1)
end

function hg.GetCirculatoryImpairment(org)
	if not istable(org) then return 0 end

	local perfusion = tonumber(org.perfusion) or 1
	local perfusionLoss = math.Clamp((PERFUSION_IMPAIR_START - perfusion) / (PERFUSION_IMPAIR_START - PERFUSION_IMPAIR_FULL), 0, 1)
	local mobilityLoss = math.Clamp((1 - (tonumber(org.perfusionMoveMul) or 1)) / MOBILITY_LOSS_MAX, 0, 1)

	return 1 - (1 - perfusionLoss) * (1 - mobilityLoss * 0.8) * (1 - hg.GetShockImpairment(org) * 0.8)
end

function hg.GetArmEffortMul(org, arms)
	if not istable(org) then return 1 end

	local worst = 0
	for _, arm in ipairs(arms) do
		local up, down = hg.GetLimbSegmentDamage(org, arm)
		local damage = math.max(up, down)
		if org[arm .. "dislocation"] or org[arm .. "dislocated"] then damage = math.max(damage, DISLOCATED_EFFORT_DAMAGE) end
		worst = math.max(worst, damage)
	end

	return 1 + math.Clamp((worst - BROKEN_EFFORT_START) / (1 - BROKEN_EFFORT_START), 0, 1) * BROKEN_EFFORT_BONUS
end

function hg.GetPerfusionHandlingLoss(org)
	if not istable(org) then return 0 end

	local perfusionLoss = 1 - math.Clamp(tonumber(org.perfusion) or 1, 0, 1)
	local mobilityLoss = 1 - math.Clamp(tonumber(org.perfusionMoveMul) or 1, 0, 1)

	return math.max(perfusionLoss * 0.9, mobilityLoss * 1.2) + hg.GetShockImpairment(org) * SHOCK_HANDLING_LOSS
end

function hg.GetPerfusionHandlingMul(org)
	return 1 / (1 + hg.GetPerfusionHandlingLoss(org))
end

function hg.GetThrowArmMultiplier(ply)
	return 0.35 + 0.65 * hg.GetArmEffectiveness(ply, "rarm")
end

function hg.CanUseLeftHand(ply)
	local ent = IsValid(ply.FakeRagdoll) and ply.FakeRagdoll or ply

	if IsValid(ply.FakeRagdoll) and ply:GetNWBool("hg_hold_wound_manual", false)
		and (ply:GetNWBool("hg_hold_wound_twohand", false) or not ply:GetNWBool("hg_hold_wound_right", false)) then
		if hg.DebugTPIK then hg.DebugTPIK(ply, "lh_off", "wound_manual") end
		return false
	end

	if ent.organism and (ent.organism.larmamputated or ent.organism.lhandamputated or ent.organism.larmupamputated or hg.IsLimbIncapacitated(ent.organism, "larm")) then
		if hg.DebugTPIK then hg.DebugTPIK(ply, "lh_off", "amputated") end
		return false
	end

	local wep = IsValid(ply:GetActiveWeapon()) and ply:GetActiveWeapon()
	local Car = (ply.GetSimfphys and IsValid(ply:GetSimfphys()) and ply:GetSimfphys()) or (ply.GlideGetVehicle and IsValid(ply:GlideGetVehicle()) and ply:GlideGetVehicle()) or ply:GetVehicle()

	if (IsValid(Car) and hg.GetCarSteering(Car)) then
		holdingwheel = hg.GetCarSteering(Car) > 0
	end

	local leftOnly = hg.UsesLeftHand(ply)
	local chatgesture = not leftOnly and (ply:GetTable().ChatGestureWeight or 0) > 0.1
	local tauntleft = not leftOnly and ply:GetNWBool("TauntLeftHand", false) and ply:GetNWFloat("StartTaunt", 0) + 0.1 < CurTime()
	local flashlight = not leftOnly and IsValid(ply.flashlight)
	local nothandcuffed = !ply:GetNetVar("handcuffed")
	local notreload = wep and not wep.reload
	local fingerpose = ent != ply and math.abs(ent:GetManipulateBoneAngles(ent:LookupBone("ValveBiped.Bip01_L_Finger11"))[2]) > 5 and !ply:InVehicle()
	local vehiclenowep = (ply:InVehicle() and (wep and not IsValid(wep)) and not wep.reload) and hg.isdriveablevehicle(ply:GetVehicle())

	if not ply.zmanipstart and hg.DebugTPIK then
		local reasons = {}
		if (chatgesture or tauntleft or flashlight) and nothandcuffed and notreload then
			if chatgesture then reasons[#reasons + 1] = "chat" end
			if tauntleft then reasons[#reasons + 1] = "taunt" end
			if flashlight then reasons[#reasons + 1] = "flashlight" end
		end
		if fingerpose then reasons[#reasons + 1] = "fingerpose" end
		if vehiclenowep then reasons[#reasons + 1] = "vehicle" end
		if #reasons > 0 then
			hg.DebugTPIK(ply, "lh_off", table.concat(reasons, ", "))
		end
	end

	return (not (((chatgesture or tauntleft or flashlight) and nothandcuffed and notreload) or (fingerpose) or (vehiclenowep))) or ply.zmanipstart
end

function hg.CanUseRightHand(ply)
	local ent = IsValid(ply.FakeRagdoll) and ply.FakeRagdoll or ply

	if IsValid(ply.FakeRagdoll) and ply:GetNWBool("hg_hold_wound_right", false) then
		if hg.DebugTPIK then hg.DebugTPIK(ply, "rh_off", "wound_right") end
		return false
	end

	if ent.organism and (ent.organism.rarmamputated or ent.organism.rhandamputated or ent.organism.rarmupamputated or hg.IsLimbIncapacitated(ent.organism, "rarm")) then
		if hg.DebugTPIK then hg.DebugTPIK(ply, "rh_off", "amputated") end
		return false
	end

	return true
end

function hg.NeedsRightHand(ply)
	local wep = IsValid(ply) and ply:GetActiveWeapon()
	if not IsValid(wep) or not wep.rhandik or (wep.GetFists and wep:GetFists()) then return false end
	local fake = IsValid(ply.FakeRagdoll)
	if fake and ply:GetNWBool("hg_hold_wound_right", false) then return false end
	local org = (fake and ply.FakeRagdoll.organism) or ply.organism
	if not org or org.rarmamputated or org.rhandamputated or org.rarmupamputated then return false end
	return not (hg.UsesLeftHand(ply) and hg.CanUseLeftHand(ply))
end

function hg.CanGripRightHand(ply)
	return hg.CanUseRightHand(ply) or hg.NeedsRightHand(ply)
end

function hg.GetPrioritizedArm(ply)
	if not IsValid(ply) or not ply.organism then return "left", false, false end

	local org = ply.organism
	if not hg.IsArmUsable(org, "larm") and hg.IsArmUsable(org, "rarm") then
		local rightBroken = ((org.rarm and hg.IsLimbFractured(org, "rarm")) or org.rarmdislocation) == true
		return "right", true, rightBroken
	end

	local isBroken = ((org.larm and hg.IsLimbFractured(org, "larm")) or org.larmdislocation) == true
	return "left", false, isBroken
end

function hg.earanim(ply)
	local plyTable = ply:GetTable()

	plyTable.ChatGestureWeight = plyTable.ChatGestureWeight || 0

	if (ply:IsPlayingTaunt()) then return end

	local wep = ply:GetActiveWeapon()

	if (ply:IsTyping()) or (ply:GetNetVar("flashlight", false) and (!wep.IsPistolHoldType or wep:IsPistolHoldType() or ply.PlayerClassName == "Gordon")) then
		plyTable.ChatGestureWeight = math.Approach(plyTable.ChatGestureWeight, 1, FrameTime() * 3.0)
	else
		plyTable.ChatGestureWeight = math.Approach(plyTable.ChatGestureWeight, 0, FrameTime() * 3.0)
	end

	if (plyTable.ChatGestureWeight > 0) then
		ply:AnimRestartGesture(GESTURE_SLOT_VCD, ACT_GMOD_IN_CHAT, true)
		ply:AnimSetGestureWeight(GESTURE_SLOT_VCD, plyTable.ChatGestureWeight)
	end
end
