local hg_selfpreservation = ConVarExists("hg_selfpreservation") and GetConVar("hg_selfpreservation") or CreateConVar("hg_selfpreservation", "1", FCVAR_ARCHIVE + FCVAR_REPLICATED + FCVAR_NOTIFY, "controls stumbling and cool wound holding", 0, 1)
local function euphoriaOn(cvar) return hg_selfpreservation:GetBool() and cvar:GetBool() end

local hg_euphoria_tension = CreateConVar("hg_euphoria_tension", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "euphoria tension on fake ragdolls", 0, 1)
local hg_euphoria_stumble = CreateConVar("hg_euphoria_stumble", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "euphoria landing absorb and settle on fake ragdolls", 0, 1)
local hg_euphoria_detail = CreateConVar("hg_euphoria_detail", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "euphoria detail reactions (wound grab, wall grab, get-up)", 0, 1)

local EUPHORIA_TENSION_TIME = 0.6
local EUPHORIA_TENSION_ANG = 12
local EUPHORIA_TENSION_LIN = 3
local EUPHORIA_LANDING_MIN_SPEED = 180
local EUPHORIA_LANDING_MIN_HS = 110
local EUPHORIA_LANDING_ABSORB = 0.15
local EUPHORIA_LANDING_ABSORB_CONTROL = 0.35
local EUPHORIA_SETTLE_TIME = 1.1
local EUPHORIA_SETTLE_LIN = 0.5
local EUPHORIA_SETTLE_ANG = 1.8
local EUPHORIA_WOUND_GRAB_TIME = 4
local EUPHORIA_WOUND_GRAB_EASE = 0.3
local EUPHORIA_WOUND_ARM_MARGIN = 3
local EUPHORIA_WOUND_HAND_DIST = 4
local EUPHORIA_WOUND_PRESS = 2
local EUPHORIA_WOUND_WRIST_BACK = 3
local EUPHORIA_WOUND_PENDING_TIME = 0.75
local EUPHORIA_AGONY_CLUTCH = 0.9
local EUPHORIA_DYING_CLUTCH_TIME = 3.5
local EUPHORIA_DYING_CLUTCH_MUL = 0.6
local EUPHORIA_WOUND_GRAB_PULL = 700
local EUPHORIA_WOUND_GRAB_MIN_DMG = 12
local EUPHORIA_WALL_GRAB_SPEED = -170
local EUPHORIA_WALL_GRAB_DIST = 130
local EUPHORIA_WALL_GRAB_TIME = 0.9
local EUPHORIA_WALL_GRAB_PULL = 460
local EUPHORIA_WALL_GRAB_COOLDOWN = 1.2
local EUPHORIA_GETUP_TIME = 0.7
local EUPHORIA_GETUP_PUSH = 160
local EUPHORIA_GETUP_ROLL = 80
local EUPHORIA_GETUP_MIN_CONSCIOUSNESS = 0.35
local EUPHORIA_BERSERK_JERK = 160
local EUPHORIA_AMPUTEE_ANGLE = 15
local EUPHORIA_AMPUTEE_STIFFNESS = 4
local EUPHORIA_AMPUTEE_DAMP = 2.5
local EUPHORIA_WALL_MIN_SPEED = 200
local EUPHORIA_WALL_SMEAR_TIME = 0.9
local EUPHORIA_WALL_SMEAR_STICK = 8
local EUPHORIA_WALL_SLIDE_SPEED = 55
local EUPHORIA_WALL_STICK = 20

local EUPHORIA_MAX_RELATIVE_VELOCITY = 200
local EUPHORIA_MAX_COMMON_ANGULAR = 85
local EUPHORIA_MAX_RELATIVE_ANGULAR = 180
local EUPHORIA_MAX_REACTION_IMPULSE = 65
local EUPHORIA_MAX_TIMESTEP = 0.05

local TRIP_CATCH = {
	TIME = 2,
	MIN_CONSCIOUSNESS = 0.45,
	MAX_PAIN = 60,
	REACH = 24,
	DROP = 90,
	SHOULDER = 9,
	LIFT = 3,
	PULL = 260,
	DAMP = 14,
	CONTACT = 8,
	LOW_FRACTION = 0.3,
	BRACE = 0.55,
	MAX_SPEED = 200,
	CARRY_SPEED = 60,
	MAX_TIME = 6,
	WALL_NORMAL_Z = 0.6,
	WALL_MEMORY = 0.3,
	MIN_DIR_SPEED = 20,
	TRIP_STUN = 1.2,
	PUSHOVER_DOWN_TIME = 3,
}

local function clampVec(vec, max)
	local len = vec:Length()
	if len > max then return vec * (max / len) end
	return vec
end

hook.Add("Think", "HG_EuphoriaSafety", function()
	for i, ply in player.Iterator() do
		local ragdoll = ply.FakeRagdoll
		if not IsValid(ragdoll) then continue end
		if ragdoll.isSliding or ragdoll.isDropkicking then continue end
		if ragdoll:IsPlayerHolding() then continue end

		local commonVelocity = Vector(0, 0, 0)
		local commonAngular = Vector(0, 0, 0)
		local totalMass = 0
		for j = 0, ragdoll:GetPhysicsObjectCount() - 1 do
			local phys = ragdoll:GetPhysicsObjectNum(j)
			if not IsValid(phys) or not phys:IsMotionEnabled() then continue end
			local mass = math.max(phys:GetMass(), 1)
			commonVelocity = commonVelocity + phys:GetVelocity() * mass
			commonAngular = commonAngular + phys:GetAngleVelocity() * mass
			totalMass = totalMass + mass
		end
		if totalMass <= 0 then continue end

		commonVelocity = commonVelocity / totalMass
		commonAngular = commonAngular / totalMass
		local safeCommonAngular = clampVec(commonAngular, EUPHORIA_MAX_COMMON_ANGULAR)
		local commonAngularCorrection = safeCommonAngular - commonAngular

		for j = 0, ragdoll:GetPhysicsObjectCount() - 1 do
			local phys = ragdoll:GetPhysicsObjectNum(j)
			if not IsValid(phys) or not phys:IsMotionEnabled() then continue end

			local relativeVelocity = phys:GetVelocity() - commonVelocity
			if relativeVelocity:LengthSqr() > EUPHORIA_MAX_RELATIVE_VELOCITY * EUPHORIA_MAX_RELATIVE_VELOCITY then
				phys:SetVelocity(commonVelocity + clampVec(relativeVelocity, EUPHORIA_MAX_RELATIVE_VELOCITY))
			end

			local angular = phys:GetAngleVelocity() + commonAngularCorrection
			local relativeAngular = angular - safeCommonAngular
			local angularChanged = commonAngularCorrection:LengthSqr() > 0.0001
			if relativeAngular:LengthSqr() > EUPHORIA_MAX_RELATIVE_ANGULAR * EUPHORIA_MAX_RELATIVE_ANGULAR then
				angular = safeCommonAngular + clampVec(relativeAngular, EUPHORIA_MAX_RELATIVE_ANGULAR)
				angularChanged = true
			end
			if angularChanged then phys:SetAngleVelocity(angular) end
		end
	end
end)

local function reactionDelta(now, previous)
	return math.Clamp((now - (previous or now)) * game.GetTimeScale(), 0, EUPHORIA_MAX_TIMESTEP)
end

local function isFloppyBone(ragdoll, physNum)
	local floppy = ragdoll.hg_floppy_bones
	if not floppy then return false end
	local bone = ragdoll:TranslatePhysBoneToBone(physNum)
	if bone < 0 then return false end
	return floppy[ragdoll:GetBoneName(bone)] == true
end

local function springPull(phys, target, stiffness, damping, dtime)
	local pos = phys:GetPos()
	local vel = phys:GetVelocity()
	local toTarget = target - pos
	local force = toTarget * stiffness - vel * damping
	phys:AddVelocity(clampVec(force * dtime, EUPHORIA_MAX_REACTION_IMPULSE))
end

local function tensionBones(ragdoll, strength, dtime, allowLinear)
	local angK = math.min(strength * EUPHORIA_TENSION_ANG * dtime, 1)
	local linK = allowLinear and math.min(strength * EUPHORIA_TENSION_LIN * dtime, 0.85) or 0
	if angK <= 0 and linK <= 0 then return end

	local commonVelocity, totalMass = Vector(0, 0, 0), 0
	if linK > 0 then
		for i = 0, ragdoll:GetPhysicsObjectCount() - 1 do
			if isFloppyBone(ragdoll, i) then continue end
			local phys = ragdoll:GetPhysicsObjectNum(i)
			if not IsValid(phys) or not phys:IsMotionEnabled() then continue end
			local mass = phys:GetMass()
			commonVelocity = commonVelocity + phys:GetVelocity() * mass
			totalMass = totalMass + mass
		end
		if totalMass > 0 then commonVelocity = commonVelocity / totalMass end
	end

	for i = 0, ragdoll:GetPhysicsObjectCount() - 1 do
		if isFloppyBone(ragdoll, i) then continue end
		local phys = ragdoll:GetPhysicsObjectNum(i)
		if not IsValid(phys) or not phys:IsMotionEnabled() then continue end

		if angK > 0 then
			local av = phys:GetAngleVelocity()
			if av:LengthSqr() > 1 then
				phys:AddAngleVelocity(-av * angK)
			end
		end

		if linK > 0 then
			local lv = phys:GetVelocity() - commonVelocity
			if lv:LengthSqr() > 16 then
				phys:AddVelocity(-lv * linK)
			end
		end
	end
end

local function armStrength(ragdoll, org, limb, cons, minControl)
	if IsValid(ragdoll[cons]) then return 0 end
	if not org then return 1 end
	local reflex = hg.RagdollReflex
	local controlMul = math.max(math.Clamp(ragdoll.power or 1, 0, 1), minControl or 0)
	if reflex then return reflex.LimbStrength(org, limb) * controlMul end

	return (org[limb .. "amputated"] or org[limb .. "upamputated"]) and 0 or controlMul
end

local function grabHand(ragdoll, org, pos)
	local lMul = armStrength(ragdoll, org, "larm", "ConsLH")
	local rMul = armStrength(ragdoll, org, "rarm", "ConsRH")
	local lHand = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 5))
	local rHand = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 7))
	local lValid = lMul > 0 and IsValid(lHand)
	local rValid = rMul > 0 and IsValid(rHand)
	if lValid and (not rValid or lHand:GetPos():Distance(pos) <= rHand:GetPos():Distance(pos)) then
		return lHand, 4, lMul
	end
	if rValid then return rHand, 6, rMul end
	return nil
end

local function armControl(ply)
	return hg.KeyDown(ply, IN_ATTACK) or hg.KeyDown(ply, IN_ATTACK2) or hg.KeyDown(ply, IN_USE)
end

local function canWoundGrab(ply)
	if armControl(ply) then return false end
	local reflex = hg.RagdollReflex
	if reflex then return reflex.IsAware(ply) or reflex.Agony(ply) > 0 end
	local org = ply.organism

	return org and not org.otrub and org.canmove and true or false
end

local WOUND_BONES = {
	"ValveBiped.Bip01_Pelvis", "ValveBiped.Bip01_Spine", "ValveBiped.Bip01_Spine1", "ValveBiped.Bip01_Spine2",
	"ValveBiped.Bip01_Spine4", "ValveBiped.Bip01_Neck1", "ValveBiped.Bip01_Head1",
	"ValveBiped.Bip01_L_UpperArm", "ValveBiped.Bip01_L_Forearm", "ValveBiped.Bip01_L_Hand",
	"ValveBiped.Bip01_R_UpperArm", "ValveBiped.Bip01_R_Forearm", "ValveBiped.Bip01_R_Hand",
	"ValveBiped.Bip01_L_Thigh", "ValveBiped.Bip01_L_Calf", "ValveBiped.Bip01_L_Foot",
	"ValveBiped.Bip01_R_Thigh", "ValveBiped.Bip01_R_Calf", "ValveBiped.Bip01_R_Foot",
}

local function physBoneName(ragdoll, physNum)
	local bone = ragdoll:TranslatePhysBoneToBone(physNum)
	return bone and bone >= 0 and ragdoll:GetBoneName(bone) or ""
end

local function physByName(ragdoll, name)
	local bone = ragdoll:LookupBone(name)
	local num = bone and ragdoll:TranslateBoneToPhysBone(bone)
	local phys = num and num >= 0 and ragdoll:GetPhysicsObjectNum(num)
	return IsValid(phys) and phys or nil
end

local function isArmBone(name)
	return string.find(name, "_Clavicle", 1, true) or string.find(name, "_UpperArm", 1, true) or string.find(name, "_Forearm", 1, true)
end

local function woundPart(ragdoll, pos)
	local body, bodyDist, arm, armDist, armName, handDist
	for i = 0, ragdoll:GetPhysicsObjectCount() - 1 do
		if isFloppyBone(ragdoll, i) then continue end
		local phys = ragdoll:GetPhysicsObjectNum(i)
		if not IsValid(phys) then continue end
		local name = physBoneName(ragdoll, i)
		local dist = phys:GetPos():Distance(pos)
		if string.find(name, "_Hand", 1, true) then
			handDist = math.min(handDist or dist, dist)
		elseif isArmBone(name) then
			if not armDist or dist < armDist then arm, armDist, armName = phys, dist, name end
		elseif not bodyDist or dist < bodyDist then
			body, bodyDist = phys, dist
		end
	end

	local part, best, name = body, bodyDist, nil
	if arm and (not body or armDist < bodyDist - EUPHORIA_WOUND_ARM_MARGIN) then part, best, name = arm, armDist, armName end
	if not part or (handDist and handDist < EUPHORIA_WOUND_HAND_DIST and handDist < best) then return end
	return part, name
end

local function woundHand(ragdoll, org, pos, armName, minControl)
	local lMul = armStrength(ragdoll, org, "larm", "ConsLH", minControl)
	local rMul = armStrength(ragdoll, org, "rarm", "ConsRH", minControl)
	local lHand = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 5))
	local rHand = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 7))
	local lValid = lMul > 0 and IsValid(lHand) and not (armName and string.find(armName, "_L_", 1, true))
	local rValid = rMul > 0 and IsValid(rHand) and not (armName and string.find(armName, "_R_", 1, true))

	local useLeft = lValid
	if lValid and rValid then
		local lShoulder = physByName(ragdoll, "ValveBiped.Bip01_L_UpperArm") or lHand
		local rShoulder = physByName(ragdoll, "ValveBiped.Bip01_R_UpperArm") or rHand
		useLeft = lShoulder:GetPos():DistToSqr(pos) <= rShoulder:GetPos():DistToSqr(pos)
	end
	if useLeft then return lHand, 4, lMul end
	if rValid then return rHand, 6, rMul end
end

local function pressPoint(phys, pos)
	local d = pos - phys:GetPos()
	local axis = phys:GetAngles():Forward()
	local n = d - axis * d:Dot(axis)
	if n:LengthSqr() < 0.01 then n = d end
	if n:LengthSqr() < 0.01 then return pos end
	return pos + n:GetNormalized() * EUPHORIA_WOUND_PRESS
end

local function playerHitLocal(ply, pos)
	local best, bestDist, bestPos, bestAng
	for _, name in ipairs(WOUND_BONES) do
		local bone = ply:LookupBone(name)
		local bonePos, boneAng
		if bone then bonePos, boneAng = ply:GetBonePosition(bone) end
		if not bonePos or not boneAng then continue end
		local dist = bonePos:DistToSqr(pos)
		if not bestDist or dist < bestDist then best, bestDist, bestPos, bestAng = name, dist, bonePos, boneAng end
	end
	if not best then return end
	return { bone = best, pos = WorldToLocal(pos, angle_zero, bestPos, bestAng) }
end

local function resolveHit(ragdoll, hit)
	if not hit then return end
	local bone = ragdoll:LookupBone(hit.bone)
	local bonePos, boneAng
	if bone then bonePos, boneAng = ragdoll:GetBonePosition(bone) end
	if not bonePos or not boneAng then return end
	return LocalToWorld(hit.pos, angle_zero, bonePos, boneAng)
end

local function bleederPos(org, ragdoll)
	local wound = hg.GetHoldWound and hg.GetHoldWound(org, ragdoll)
	return wound and hg.GetHoldWoundPos(ragdoll, wound)
end

local function buildWoundGrab(ragdoll, org, woundPos, drive, duration)
	local bonePhys, armName = woundPart(ragdoll, woundPos)
	if not bonePhys then return end
	local handPhys, forearm, armMul = woundHand(ragdoll, org, woundPos, armName, drive)
	if not handPhys then return end
	return { hand = handPhys, forearm = forearm, bone = bonePhys, press = bonePhys:WorldToLocal(pressPoint(bonePhys, woundPos)), mul = armMul * drive, untilT = SysTime() + duration, dur = duration }
end

local function startWoundGrab(ply, ragdoll, hitPos, force, duration)
	if not euphoriaOn(hg_euphoria_detail) or not canWoundGrab(ply) then return end
	local pending = ply.hgPendingWoundGrab
	if pending and SysTime() <= pending.untilT then
		hitPos = resolveHit(ragdoll, pending.hit) or hitPos
		force = force or pending.force
	end
	local rootPhys = ragdoll:GetPhysicsObject()
	local rootPos = IsValid(rootPhys) and rootPhys:GetPos() or ragdoll:GetPos()
	local org = ply.organism
	local woundPos = hitPos or bleederPos(org, ragdoll)
	if not woundPos or woundPos:Distance(rootPos) >= 200 then
		local fDir = force and force:Length() > 1 and force:GetNormalized() or Vector(math.Rand(-1, 1), math.Rand(-1, 1), math.Rand(-0.3, 0.6)):GetNormalized()
		woundPos = rootPos + fDir * 25
	end
	local reflex = hg.RagdollReflex
	local drive = reflex and org and math.max(reflex.Vigor(org), reflex.Agony(ply) * EUPHORIA_AGONY_CLUTCH * reflex.BodyStrength(org)) or 1
	local grab = buildWoundGrab(ragdoll, org, woundPos, drive, math.max(duration or 0, EUPHORIA_WOUND_GRAB_TIME))
	if grab then ragdoll.hgWoundGrab = grab end
end

hg.EuphoriaWoundGrab = startWoundGrab

local function landingReaction(ragdoll, ply, hSpeed)
	local org = ply.organism
	local conscious = org and org.consciousness or 1
	local pain = org and org.pain or 0
	local shock = org and org.shock or 0
	local berserk = math.min(org and org.berserk or 0, 3)

	local controlling = org and org.canmove ~= false and (
		hg.KeyDown(ply, IN_FORWARD) or hg.KeyDown(ply, IN_BACK) or
		hg.KeyDown(ply, IN_MOVELEFT) or hg.KeyDown(ply, IN_MOVERIGHT)
	)

	local absorb = (ragdoll.hgStumbleActive or ragdoll.hgStumblePending or ragdoll.hgStumbleFalling) and 0 or EUPHORIA_LANDING_ABSORB * math.min(hSpeed / EUPHORIA_LANDING_MIN_HS, 1)
	if controlling then absorb = absorb * EUPHORIA_LANDING_ABSORB_CONTROL end
	absorb = math.Clamp(absorb * (0.5 + conscious * 0.5) * (1 - berserk * 0.12), 0, EUPHORIA_LANDING_ABSORB)

	for i = 0, ragdoll:GetPhysicsObjectCount() - 1 do
		if isFloppyBone(ragdoll, i) then continue end
		local phys = ragdoll:GetPhysicsObjectNum(i)
		if not IsValid(phys) then continue end
		local v = phys:GetVelocity()
		if v:LengthSqr() > 16 then
			phys:AddVelocity(Vector(-v.x * absorb, -v.y * absorb, 0))
		end
	end

	ragdoll.hgSettleUntil = SysTime() + EUPHORIA_SETTLE_TIME * (controlling and 0.4 or 1) * (1 - berserk * 0.2)
	ragdoll.hgSettleStrength = 1

	local awareness = conscious * (1 - math.min(shock / 60, 1)) * (1 - math.min(math.max(pain - 30, 0) / 70, 1))

	if awareness > 0.25 and not controlling then
		local flail = (70 + 90 * math.min(hSpeed / 700, 1)) * awareness
		local rHand = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 7))
		local lHand = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 5))
		local spine = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 1))
		local flailV = Vector(0, 0, 1) * flail
		if IsValid(rHand) then rHand:AddAngleVelocity(flailV) end
		if IsValid(lHand) then lHand:AddAngleVelocity(-flailV) end
		if IsValid(spine) then spine:AddAngleVelocity(-flailV * 0.4) end
	end

	if IsValid(ply) and ply:Alive() and awareness > 0.1 then
		ply:ViewPunch(Angle(-3 - 4 * math.min(hSpeed / 700, 1) * awareness, math.Rand(-2, 2), math.Rand(-1.5, 1.5)))
	end
end

local function startGetUp(ragdoll, ply)
	if not euphoriaOn(hg_euphoria_detail) then return end
	if not IsValid(ply) or not ply:Alive() then return end
	local org = ply.organism
	if not org or not org.canmove then return end
	if (org.consciousness or 0) < EUPHORIA_GETUP_MIN_CONSCIOUSNESS then return end
	if ragdoll.hgGetUp then return end

	local berserk = math.min(org.berserk or 0, 3)
	local dur = EUPHORIA_GETUP_TIME * (1 - berserk * 0.2)
	ragdoll.hgGetUp = { untilT = SysTime() + dur, dur = dur, berserk = berserk }
end

hook.Add("EntityTakeDamage", "HG_EuphoriaHit", function(ent, dmgInfo)
	if not IsValid(ent) then return end

	local ply, ragdoll
	if ent:IsPlayer() then
		if not ent:Alive() then return end
		ragdoll = ent.FakeRagdoll
		ply = ent
	elseif ent:IsRagdoll() then
		ply = hg.RagdollOwner(ent)
		if not IsValid(ply) then return end
		ragdoll = ent
	else
		return
	end

	local dmgType = dmgInfo:GetDamageType()
	if bit.band(dmgType, DMG_FALL + DMG_CRUSH + DMG_BURN + DMG_POISON + DMG_DROWN) ~= 0 then return end

	local dmg = dmgInfo:GetDamage()

	local now = SysTime()
	if not IsValid(ragdoll) then
		if ent:IsPlayer() and bit.band(dmgType, DMG_BULLET + DMG_BUCKSHOT + DMG_SLASH + DMG_CLUB) ~= 0 and dmg >= EUPHORIA_WOUND_GRAB_MIN_DMG and hg_selfpreservation:GetBool() then
			local pos = dmgInfo:GetDamagePosition()
			ply.hgPendingWoundGrab = {pos = pos, hit = playerHitLocal(ply, pos), force = dmgInfo:GetDamageForce(), untilT = now + EUPHORIA_WOUND_PENDING_TIME}
		end
		return
	end
	ply.hgPendingWoundGrab = nil

	if dmg < 8 then return end

	local strength = math.Clamp(dmg / 30, 0.4, 1.4)

	if euphoriaOn(hg_euphoria_tension) then
		ragdoll.hgTensionUntil = SysTime() + EUPHORIA_TENSION_TIME * strength
		ragdoll.hgTensionStrength = strength
		ragdoll.hgTensionLinear = true
	end

	if dmg >= EUPHORIA_WOUND_GRAB_MIN_DMG then
		startWoundGrab(ply, ragdoll, dmgInfo:GetDamagePosition(), dmgInfo:GetDamageForce())
	end
end)

hook.Add("Fake", "HG_EuphoriaShotWoundGrab", function(ply, ragdoll)
	local pending = ply.hgPendingWoundGrab
	if pending and IsValid(ragdoll) and SysTime() <= pending.untilT then
		startWoundGrab(ply, ragdoll, pending.pos, pending.force)
	end
end)

hook.Add("Ragdoll Collide", "HG_EuphoriaLanding", function(ragdoll, data)
	if not euphoriaOn(hg_euphoria_stumble) then return end
	if not IsValid(ragdoll) then return end
	if ragdoll.isSliding or ragdoll.isDropkicking or ragdoll.hgLeap then return end
	if not IsValid(data.HitEntity) or not data.HitEntity:IsWorld() then return end
	if (data.HitNormal.z or 0) < 0.7 then return end

	local vel = data.OurOldVelocity
	if not vel then return end

	local speed = vel:Length()
	if speed < EUPHORIA_LANDING_MIN_SPEED then return end
	if (ragdoll.hgNextLandingReaction or 0) > CurTime() then return end

	local hSpeed = Vector(vel.x, vel.y, 0):Length()

	local ply = hg.RagdollOwner(ragdoll)
	if not IsValid(ply) then return end

	ragdoll.hgNextLandingReaction = CurTime() + 0.2
	landingReaction(ragdoll, ply, hSpeed)
end)

hook.Add("Think", "HG_EuphoriaSettle", function()
	if not euphoriaOn(hg_euphoria_stumble) then return end

	local now = SysTime()
	for i, ply in player.Iterator() do
		local ragdoll = ply.FakeRagdoll
		if not IsValid(ragdoll) then continue end

		local untilT = ragdoll.hgSettleUntil
		if not untilT then continue end
		if ragdoll.hgStumbleActive or ragdoll.hgStumblePending or ragdoll.hgStumbleFalling then ragdoll.hgSettleUntil = nil continue end

		if untilT <= now or ragdoll.isSliding or ragdoll.isDropkicking then
			ragdoll.hgSettleUntil = nil
			continue
		end

		if hg.KeyDown(ply, IN_FORWARD) or hg.KeyDown(ply, IN_BACK) or
			hg.KeyDown(ply, IN_MOVELEFT) or hg.KeyDown(ply, IN_MOVERIGHT) then
			startGetUp(ragdoll, ply)
			ragdoll.hgSettleUntil = nil
			continue
		end

		if hg.KeyDown(ply, IN_USE) or hg.KeyDown(ply, IN_ATTACK) or hg.KeyDown(ply, IN_ATTACK2) or hg.KeyDown(ply, IN_DUCK) then
			ragdoll.hgSettleUntil = nil
			continue
		end

		local dtime = reactionDelta(now, ragdoll.hgSettleLast)
		ragdoll.hgSettleLast = now
		if dtime <= 0 then continue end

		local strength = (ragdoll.hgSettleStrength or 1) * math.Clamp(ragdoll.power or 1, 0, 1)
		local linK = math.min(EUPHORIA_SETTLE_LIN * dtime * strength, 1)
		local angK = math.min(EUPHORIA_SETTLE_ANG * dtime * strength, 1)

		local pelvis = hg.realPhysNum(ragdoll, 0)
		local spine = hg.realPhysNum(ragdoll, 1)
		local spine1 = hg.realPhysNum(ragdoll, 2)
		local spine2 = hg.realPhysNum(ragdoll, 3)

		for j = 0, ragdoll:GetPhysicsObjectCount() - 1 do
			if isFloppyBone(ragdoll, j) then continue end
			local phys = ragdoll:GetPhysicsObjectNum(j)
			if not IsValid(phys) then continue end

			local v = phys:GetVelocity()
			if v:LengthSqr() > 16 then
				phys:AddVelocity(Vector(-v.x * linK, -v.y * linK, 0))
			end

			if j == pelvis or j == spine or j == spine1 or j == spine2 then
				local av = phys:GetAngleVelocity()
				if av:LengthSqr() > 1 then
					phys:AddAngleVelocity(-av * angK)
				end
			end
		end
	end
end)

local dyingClutch = {}

local function driveWoundGrab(ragdoll, grab, now, dtime)
	local handPhys = grab.hand
	local bonePhys = grab.bone
	if not IsValid(handPhys) or not IsValid(bonePhys) then return false end

	local forearmPhys = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, grab.forearm))

	local frac = math.min((grab.untilT - now) / (grab.dur * EUPHORIA_WOUND_GRAB_EASE), 1) * (grab.mul or 1)
	local handPos = handPhys:GetPos()
	local target = bonePhys:LocalToWorld(grab.press)
	if IsValid(forearmPhys) then
		local back = forearmPhys:GetPos() - handPos
		if back:LengthSqr() > 0.01 then target = target + back:GetNormalized() * EUPHORIA_WOUND_WRIST_BACK end
	end

	local toTarget = target - handPos
	local dist = toTarget:Length()
	if dist > 1 then
		local pull = toTarget / dist * EUPHORIA_WOUND_GRAB_PULL * frac * dtime
		handPhys:AddVelocity(pull)
		if IsValid(forearmPhys) then
			forearmPhys:AddVelocity(pull * 0.6)
		end
	end

	springPull(handPhys, target, 600 * frac, 30, dtime)

	if IsValid(forearmPhys) then
		local forearmTarget = target + (forearmPhys:GetPos() - handPos)
		springPull(forearmPhys, forearmTarget, 400 * frac, 20, dtime)
	end
	return true
end

hook.Add("Think", "HG_EuphoriaWound", function()
	if not euphoriaOn(hg_euphoria_detail) then return end

	local now = SysTime()
	for i, ply in player.Iterator() do
		local ragdoll = ply.FakeRagdoll
		if not IsValid(ragdoll) or dyingClutch[ragdoll] then continue end

		local grab = ragdoll.hgWoundGrab
		if not grab then continue end

		if now >= grab.untilT or not ply:Alive() or not canWoundGrab(ply) or ragdoll.hgGetUp or ragdoll:IsPlayerHolding() then
			ragdoll.hgWoundGrab = nil
			continue
		end

		local dtime = reactionDelta(now, ragdoll.hgWoundLast)
		ragdoll.hgWoundLast = now
		if dtime <= 0 then continue end

		if not driveWoundGrab(ragdoll, grab, now, dtime) then ragdoll.hgWoundGrab = nil end
	end

	for ragdoll, grab in pairs(dyingClutch) do
		if not IsValid(ragdoll) or ragdoll.hgWoundGrab ~= grab or now >= grab.untilT or ragdoll:IsPlayerHolding() then
			if IsValid(ragdoll) and ragdoll.hgWoundGrab == grab then ragdoll.hgWoundGrab = nil end
			dyingClutch[ragdoll] = nil
			continue
		end

		local dtime = reactionDelta(now, ragdoll.hgWoundLast)
		ragdoll.hgWoundLast = now
		if dtime <= 0 then continue end

		if not driveWoundGrab(ragdoll, grab, now, dtime) then
			ragdoll.hgWoundGrab = nil
			dyingClutch[ragdoll] = nil
		end
	end
end)

hook.Add("RagdollDeath", "HG_EuphoriaDyingClutch", function(ply, ragdoll)
	if not IsValid(ply) or not ply:IsPlayer() or not IsValid(ragdoll) then return end
	if not euphoriaOn(hg_euphoria_detail) then return end
	local org = ply.organism
	if not org or org.otrub then return end

	local now = SysTime()
	local grab = ragdoll.hgWoundGrab
	local pending = ply.hgPendingWoundGrab
	if not grab and pending and now <= pending.untilT then
		local pos = resolveHit(ragdoll, pending.hit) or pending.pos
		grab = pos and buildWoundGrab(ragdoll, org, pos, EUPHORIA_DYING_CLUTCH_MUL, EUPHORIA_DYING_CLUTCH_TIME)
	end
	ply.hgPendingWoundGrab = nil
	if not grab then return end

	grab.untilT = now + EUPHORIA_DYING_CLUTCH_TIME
	grab.dur = EUPHORIA_DYING_CLUTCH_TIME
	grab.mul = math.max(grab.mul or 0, EUPHORIA_DYING_CLUTCH_MUL)
	ragdoll.hgWoundGrab = grab
	dyingClutch[ragdoll] = grab
end)

function hg.EuphoriaHeadClutch(ragdoll, org, pos, duration, drive)
	if not euphoriaOn(hg_euphoria_detail) or not IsValid(ragdoll) or not org or not pos then return end
	local grab = buildWoundGrab(ragdoll, org, pos, drive, duration)
	if not grab then return end
	ragdoll.hgWoundGrab = grab
	dyingClutch[ragdoll] = grab
	return grab
end

local function legRestShadow(phys, target, stiffness, damping, dtime)
	springPull(phys, target, stiffness, damping, dtime)
end

hook.Add("Think", "HG_EuphoriaLegRest", function()
	if not euphoriaOn(hg_euphoria_detail) then return end

	for i, ply in player.Iterator() do
		local ragdoll = ply.FakeRagdoll
		if not IsValid(ragdoll) then continue end
		if not ply:Alive() then continue end

		if ragdoll.hgGetUp or ragdoll.hgStumbleActive or
			ragdoll.isSliding or ragdoll.isDropkicking or ragdoll.hgWallSmear or ragdoll.hgArteryKick then continue end

		if hg.KeyDown(ply, IN_FORWARD) or hg.KeyDown(ply, IN_BACK) or
			hg.KeyDown(ply, IN_MOVELEFT) or hg.KeyDown(ply, IN_MOVERIGHT) then continue end

		local pelvis = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 0))
		local head = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 10))
		if not IsValid(pelvis) or not IsValid(head) then continue end
		local pelvisPos = pelvis:GetPos()
		local headPos = head:GetPos()
		if not pelvisPos or not headPos then continue end
		if math.abs(pelvisPos.z - headPos.z) >= 45 then continue end

		local root = ragdoll:GetPhysicsObject()
		if not IsValid(root) then continue end
		if root:GetVelocity():Length() > 70 then continue end

		local lFoot = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 13))
		local rFoot = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 14))
		if not IsValid(lFoot) or not IsValid(rFoot) then continue end

		local lFootPos = lFoot:GetPos()
		local rFootPos = rFoot:GetPos()
		if not lFootPos or not rFootPos then continue end

		local footHeight = math.min(lFootPos.z, rFootPos.z)
		if footHeight > pelvisPos.z - 30 then continue end

		local mid = (lFootPos + rFootPos) / 2
		local target = mid + Vector(0, 0, 5)
		local dir = lFootPos - rFootPos
		local right
		if dir:LengthSqr() > 0.01 then
			right = dir:GetNormalized()
		else
			right = Vector(1, 0, 0)
		end

		local stepNow = SysTime()
		local dtime = reactionDelta(stepNow, ragdoll.hgLegRestLast)
		ragdoll.hgLegRestLast = stepNow
		if dtime <= 0 or dtime > 0.1 then continue end

		legRestShadow(lFoot, target - right * 3, 800, 40, dtime)
		legRestShadow(rFoot, target + right * 3, 800, 40, dtime)
	end
end)

hook.Add("Think", "HG_EuphoriaWallGrab", function()
	if not euphoriaOn(hg_euphoria_detail) then return end

	local now = SysTime()
	for i, ply in player.Iterator() do
		local ragdoll = ply.FakeRagdoll
		if not IsValid(ragdoll) then continue end
		if not ply:Alive() then continue end
		local org = ply.organism
		if not org or not org.canmove then continue end

		local rootPhys = ragdoll:GetPhysicsObject()
		if not IsValid(rootPhys) then continue end

		local grab = ragdoll.hgWallGrab
		if grab then
			if now >= grab.untilT or rootPhys:GetVelocity().z > -60 then
				ragdoll.hgWallGrab = nil
				ragdoll.hgWallGrabCooldown = now + EUPHORIA_WALL_GRAB_COOLDOWN
				continue
			end

			local dtime = reactionDelta(now, ragdoll.hgWallGrabLast)
			ragdoll.hgWallGrabLast = now
			if dtime <= 0 then continue end

			local handPhys = grab.hand
			if IsValid(handPhys) then
				local toWall = grab.pos - handPhys:GetPos()
				local dist = toWall:Length()
				if dist > 1 then
					handPhys:AddVelocity(toWall / dist * EUPHORIA_WALL_GRAB_PULL * ((grab.untilT - now) / grab.dur) * dtime)
				end
			end
			continue
		end

		if ragdoll.hgTripCatch or ragdoll.hgWallGrabCooldown and now < ragdoll.hgWallGrabCooldown then continue end

		local vel = rootPhys:GetVelocity()
		if vel.z > EUPHORIA_WALL_GRAB_SPEED then continue end
		if not (hg.KeyDown(ply, IN_FORWARD) or hg.KeyDown(ply, IN_BACK) or hg.KeyDown(ply, IN_MOVELEFT) or hg.KeyDown(ply, IN_MOVERIGHT)) then continue end

		local angles = ply:EyeAngles()
		local moveDir
		if hg.KeyDown(ply, IN_FORWARD) then
			moveDir = angles:Forward()
		elseif hg.KeyDown(ply, IN_BACK) then
			moveDir = -angles:Forward()
		elseif hg.KeyDown(ply, IN_MOVELEFT) then
			moveDir = -angles:Right()
		elseif hg.KeyDown(ply, IN_MOVERIGHT) then
			moveDir = angles:Right()
		end
		moveDir.z = 0
		moveDir = moveDir:GetNormalized()

		local spinePhys = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 1))
		local start = IsValid(spinePhys) and spinePhys:GetPos() or ragdoll:GetPos()

		local tr = util.TraceLine({
			start = start,
			endpos = start + moveDir * EUPHORIA_WALL_GRAB_DIST,
			filter = {ply, ragdoll},
			mask = MASK_SOLID,
		})
		if not tr.Hit or tr.HitSky then continue end
		if tr.Normal.z > 0.6 then continue end

		local handPhys, forearm = grabHand(ragdoll, org, tr.HitPos)
		if not handPhys then continue end
		ragdoll.hgWallGrab = { hand = handPhys, forearm = forearm, pos = tr.HitPos, untilT = now + EUPHORIA_WALL_GRAB_TIME, dur = EUPHORIA_WALL_GRAB_TIME }
	end
end)

hook.Add("Think", "HG_EuphoriaGetUp", function()
	if not euphoriaOn(hg_euphoria_detail) then return end

	local now = SysTime()
	for i, ply in player.Iterator() do
		local ragdoll = ply.FakeRagdoll
		if not IsValid(ragdoll) then continue end

		local getup = ragdoll.hgGetUp
		if not getup then continue end
		if ragdoll.hgStumbleActive or ragdoll.hgStumbleFalling then
			ragdoll.hgGetUp = nil
			continue
		end

		if now >= getup.untilT or not ply:Alive() then
			ragdoll.hgGetUp = nil
			continue
		end

		if not (hg.KeyDown(ply, IN_FORWARD) or hg.KeyDown(ply, IN_BACK) or
			hg.KeyDown(ply, IN_MOVELEFT) or hg.KeyDown(ply, IN_MOVERIGHT)) then
			ragdoll.hgGetUp = nil
			continue
		end

		local dtime = reactionDelta(now, ragdoll.hgGetUpLast)
		ragdoll.hgGetUpLast = now
		if dtime <= 0 then continue end

		local frac = (getup.untilT - now) / getup.dur
		local boost = 1 + getup.berserk * 0.3
		local pelvis = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 0))
		local spine = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 1))
		if not IsValid(pelvis) or not IsValid(spine) then
			ragdoll.hgGetUp = nil
			continue
		end

		local push = EUPHORIA_GETUP_PUSH * frac * boost * dtime
		pelvis:AddVelocity(Vector(0, 0, 1) * push)
		spine:AddVelocity(Vector(0, 0, 1) * push * 0.5)

		local spineAng = spine:GetAngles()
		if type(spineAng) ~= "Angle" then continue end
		local up = spineAng:Up()
		if up.z > 0.3 then
			local axis = up:Cross(Vector(0, 0, -1))
			if axis:LengthSqr() < 0.01 then
				axis = spineAng:Forward()
			else
				axis = axis:GetNormalized()
			end
			local roll = EUPHORIA_GETUP_ROLL * frac * boost * dtime
			pelvis:AddAngleVelocity(axis * roll)
			spine:AddAngleVelocity(axis * roll * 0.5)
		end

		if getup.berserk > 1 and math.random() < 0.6 then
			local jitter = EUPHORIA_BERSERK_JERK * frac * getup.berserk * dtime
			local rHand = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 7))
			local lHand = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 5))
			if IsValid(rHand) then rHand:AddAngleVelocity(VectorRand() * jitter) end
			if IsValid(lHand) then lHand:AddAngleVelocity(VectorRand() * jitter) end
		end
	end
end)

local function tripCatchArms(ragdoll, org)
	local arms = {}
	for _, side in ipairs({{"larm", "ConsLH", 5, -1}, {"rarm", "ConsRH", 7, 1}}) do
		local mul = armStrength(ragdoll, org, side[1], side[2], 0.5)
		local phys = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, side[3]))
		if mul > 0 and IsValid(phys) then arms[#arms + 1] = {phys = phys, mul = mul, sign = side[4]} end
	end

	return arms
end

hook.Add("Fake", "HG_EuphoriaTripCatch", function(ply, ragdoll)
	if not euphoriaOn(hg_euphoria_detail) or not IsValid(ragdoll) then return end
	local reason = ragdoll.HGFakeReason
	if not isstring(reason) or not reason:StartWith("trip_") then return end

	local org = ply.organism
	if not org or org.otrub or not org.canmove or (org.consciousness or 0) < TRIP_CATCH.MIN_CONSCIOUSNESS then return end
	if (org.pain or 0) > TRIP_CATCH.MAX_PAIN then return end
	if org.llegamputated or org.rlegamputated or org.llegupamputated or org.rlegupamputated then return end

	local arms = tripCatchArms(ragdoll, org)
	if #arms == 0 then return end

	local vel = ply:GetVelocity()
	local dir = Vector(vel.x, vel.y, 0)
	if dir:LengthSqr() < 1 then
		dir = ply:GetForward()
		dir.z = 0
	end
	dir:Normalize()

	local now = SysTime()
	ragdoll.hgTripCatch = {arms = arms, dir = dir, untilT = now + TRIP_CATCH.TIME, hardT = now + TRIP_CATCH.MAX_TIME, stunUntil = CurTime() + TRIP_CATCH.TRIP_STUN}
end)

hook.Add("Ragdoll Collide", "HG_EuphoriaTripWallCatch", function(ragdoll, data)
	if not IsValid(ragdoll) then return end
	local catch = ragdoll.hgTripCatch
	if not catch or ragdoll.hgStumbleActive then return end
	local normal = data.HitNormal
	if not normal or math.abs(normal.z) >= TRIP_CATCH.WALL_NORMAL_Z then return end

	local hit = data.HitEntity
	if hit ~= game.GetWorld() and not (IsValid(hit) and not hit:IsPlayer() and not hit:IsNPC() and not hit:IsRagdoll()) then return end

	for _, arm in ipairs(catch.arms) do
		if arm.phys == data.PhysObject then
			catch.wallT = SysTime()
			return
		end
	end
end)

local function tripMoveHeld(ply)
	return hg.KeyDown(ply, IN_FORWARD) or hg.KeyDown(ply, IN_BACK) or hg.KeyDown(ply, IN_MOVELEFT) or hg.KeyDown(ply, IN_MOVERIGHT)
end

local function tripEnvGrab(ragdoll)
	if IsValid(ragdoll.ConsLH) or IsValid(ragdoll.ConsRH) then return true end
	local reach = ragdoll.hgEnvReach
	return reach and ((reach.l and reach.l.grabAt) or (reach.r and reach.r.grabAt)) and true or false
end

hook.Add("Think", "HG_EuphoriaTripCatch", function()
	if not euphoriaOn(hg_euphoria_detail) then return end

	local now = SysTime()
	for _, ply in player.Iterator() do
		local ragdoll = ply.FakeRagdoll
		if not IsValid(ragdoll) then continue end
		local catch = ragdoll.hgTripCatch
		if not catch then continue end

		local org = ply.organism
		if now >= catch.untilT or not ply:Alive() or not org or org.otrub or not org.canmove or armControl(ply) or ragdoll.isSliding or ragdoll.isDropkicking then
			ragdoll.hgTripCatch = nil
			continue
		end
		if ragdoll.hgStumbleActive then
			catch.untilT = math.max(catch.untilT, now + TRIP_CATCH.TIME * 0.5)
			catch.last = now
			continue
		end

		local dtime = reactionDelta(now, catch.last)
		catch.last = now
		if dtime <= 0 then continue end

		local spine = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 1))
		if not IsValid(spine) then
			ragdoll.hgTripCatch = nil
			continue
		end

		local spinePos = spine:GetPos()
		local vel = spine:GetVelocity()
		local dir = Vector(vel.x, vel.y, 0)
		local flatSpeed = dir:Length()
		if flatSpeed > TRIP_CATCH.MIN_DIR_SPEED then
			dir:Normalize()
			catch.dir = dir
		else
			dir = catch.dir
		end

		local contact = (catch.wallT and now - catch.wallT < TRIP_CATCH.WALL_MEMORY) or tripEnvGrab(ragdoll)

		if not contact and tripMoveHeld(ply) then
			if flatSpeed > TRIP_CATCH.CARRY_SPEED then catch.untilT = math.min(math.max(catch.untilT, now + TRIP_CATCH.TIME * 0.5), catch.hardT) end
			continue
		end

		if not contact then
			local right = dir:Cross(vector_up)
			local ground = util.TraceLine({
				start = spinePos,
				endpos = spinePos + dir * TRIP_CATCH.REACH - vector_up * TRIP_CATCH.DROP,
				filter = {ply, ragdoll},
				mask = MASK_SOLID,
			})
			local target = ground.HitPos + vector_up * TRIP_CATCH.LIFT

			contact = ground.Hit and ground.Fraction < TRIP_CATCH.LOW_FRACTION
			for _, arm in ipairs(catch.arms) do
				local hand = arm.phys
				if not IsValid(hand) then continue end
				local goal = target + right * (arm.sign * TRIP_CATCH.SHOULDER)
				springPull(hand, goal, TRIP_CATCH.PULL * arm.mul, TRIP_CATCH.DAMP, dtime)
				if ground.Hit and hand:GetPos():DistToSqr(goal) < TRIP_CATCH.CONTACT * TRIP_CATCH.CONTACT then contact = true end
			end
			if not contact then continue end
			if vel.z < 0 then spine:AddVelocity(Vector(0, 0, -vel.z * TRIP_CATCH.BRACE)) end
		end

		if ragdoll.hgStumblePending then continue end
		if ragdoll:GetVelocity():Length() > TRIP_CATCH.MAX_SPEED then continue end
		if (org.pain or 0) > TRIP_CATCH.MAX_PAIN then
			ragdoll.hgTripCatch = nil
			continue
		end

		local cur = CurTime()
		if ply:HasTrait("pushover") then
			ply.fakecd = math.max(ply.fakecd or 0, cur + TRIP_CATCH.PUSHOVER_DOWN_TIME)
			ragdoll.hgTripCatch = nil
			continue
		end
		if (org.stun or 0) <= catch.stunUntil then org.stun = math.min(org.stun or 0, cur) end
		if (org.lightstun or 0) <= catch.stunUntil then org.lightstun = math.min(org.lightstun or 0, cur) end
		ply.fakecd = 0
		hg.FakeUp(ply)
		if not IsValid(ply.FakeRagdoll) then ragdoll.hgTripCatch = nil end
	end
end)

hook.Add("Think", "HG_EuphoriaTension", function()
	if not euphoriaOn(hg_euphoria_tension) then return end

	local now = SysTime()
	for i, ply in player.Iterator() do
		local ragdoll = ply.FakeRagdoll
		if not IsValid(ragdoll) then continue end

		local untilT = ragdoll.hgTensionUntil
		if not untilT or untilT <= now then
			ragdoll.hgTensionUntil = nil
			continue
		end
		if ragdoll.hgWallSmear then continue end

		local stepNow = SysTime()
		local dt = reactionDelta(stepNow, ragdoll.hgEuphoriaLast)
		ragdoll.hgEuphoriaLast = stepNow
		tensionBones(ragdoll, (ragdoll.hgTensionStrength or 1) * math.Clamp(ragdoll.power or 1, 0, 1), dt, ragdoll.hgTensionLinear ~= false)
	end
end)

hook.Add("Ragdoll Collide", "HG_EuphoriaWallSmear", function(ragdoll, data)
	if not euphoriaOn(hg_euphoria_detail) then return end
	if not IsValid(ragdoll) then return end
	if ragdoll.isSliding or ragdoll.isDropkicking then return end
	if not IsValid(data.HitEntity) or not data.HitEntity:IsWorld() then return end
	local normal = data.HitNormal
	if not normal or normal.z >= 0.6 then return end

	local vel = data.OurOldVelocity
	if not vel then return end
	if Vector(vel.x, vel.y, 0):Length() < EUPHORIA_WALL_MIN_SPEED then return end

	local ply = hg.RagdollOwner(ragdoll)
	if not IsValid(ply) then return end

	ragdoll.hgWallSmear = { normal = normal, untilT = SysTime() + EUPHORIA_WALL_SMEAR_TIME }
end)

hook.Add("Think", "HG_EuphoriaWallSmear", function()
	if not euphoriaOn(hg_euphoria_detail) then return end

	local now = SysTime()
	for i, ply in player.Iterator() do
		local ragdoll = ply.FakeRagdoll
		if not IsValid(ragdoll) then continue end

		local smear = ragdoll.hgWallSmear
		if not smear then continue end

		if ragdoll.hgWallGrab then continue end

		local rootPhys = ragdoll:GetPhysicsObject()
		if IsValid(rootPhys) and rootPhys:GetVelocity().z < -20 then
			smear.untilT = math.max(smear.untilT, now + 0.25)
		end

		if now >= smear.untilT then
			ragdoll.hgWallSmear = nil
			continue
		end

		local dtime = reactionDelta(now, ragdoll.hgWallSmearLast)
		ragdoll.hgWallSmearLast = now
		if dtime <= 0 then continue end

		local k = math.min(EUPHORIA_WALL_SMEAR_STICK * dtime, 1)
		local n = smear.normal
		for j = 0, ragdoll:GetPhysicsObjectCount() - 1 do
			if isFloppyBone(ragdoll, j) then continue end
			local phys = ragdoll:GetPhysicsObjectNum(j)
			if not IsValid(phys) then continue end
			local v = phys:GetVelocity()
			local into = v:Dot(n)
			if into > 0 then
				phys:AddVelocity(-n * into * k)
			end
			phys:AddVelocity(-n * EUPHORIA_WALL_STICK * dtime)
			phys:AddVelocity(Vector(0, 0, -EUPHORIA_WALL_SLIDE_SPEED) * dtime)
		end
	end
end)

hook.Add("Think", "HG_EuphoriaAmputee", function()
	if not euphoriaOn(hg_euphoria_detail) then return end

	local now = SysTime()
	for i, ply in player.Iterator() do
		local ragdoll = ply.FakeRagdoll
		if not IsValid(ragdoll) then continue end
		if not ply:Alive() then continue end
		local org = ply.organism
		if not org then continue end

		local side = 0
		if org.larmamputated or org.larmupamputated then side = side - 1 end
		if org.rarmamputated or org.rarmupamputated then side = side + 1 end
		if org.llegamputated or org.llegupamputated or hg.IsLimbFractured(org, "lleg") or org.llegdislocation then side = side - 1 end
		if org.rlegamputated or org.rlegupamputated or hg.IsLimbFractured(org, "rleg") or org.rlegdislocation then side = side + 1 end
		if side == 0 then continue end

		if hg.KeyDown(ply, IN_FORWARD) or hg.KeyDown(ply, IN_BACK) or
			hg.KeyDown(ply, IN_MOVELEFT) or hg.KeyDown(ply, IN_MOVERIGHT) or
			hg.KeyDown(ply, IN_USE) or hg.KeyDown(ply, IN_ATTACK) or hg.KeyDown(ply, IN_ATTACK2) then
			continue
		end

		local dtime = reactionDelta(now, ragdoll.hgAmputeeLast)
		ragdoll.hgAmputeeLast = now
		if dtime <= 0 then continue end

		local pelvis = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 0))
		local spine = ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, 1))
		if not IsValid(pelvis) or not IsValid(spine) then continue end

		local ang = spine:GetAngles()
		if type(ang) ~= "Angle" then continue end
		if math.abs(ang.p) > 55 then continue end

		local fwd = ang:Forward()
		local roll = math.asin(math.Clamp(ang:Right().z, -1, 1)) * 57.2958
		local target = -side * EUPHORIA_AMPUTEE_ANGLE
		local rollVel = spine:GetAngleVelocity():Dot(fwd)

		local correction = math.Clamp((target - roll) * EUPHORIA_AMPUTEE_STIFFNESS - rollVel * EUPHORIA_AMPUTEE_DAMP, -20, 20)
		if math.abs(correction) < 0.5 then continue end

		local rot = fwd * correction * dtime
		pelvis:AddAngleVelocity(rot)
		spine:AddAngleVelocity(rot * 0.7)
	end
end)
