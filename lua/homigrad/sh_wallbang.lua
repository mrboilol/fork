hg.WallBang = hg.WallBang or {}
local WB = hg.WallBang

WB.ConcussionScale = 0.4
WB.BrainScale = 0.4
WB.SkullHit = 0.4
WB.AdrenalinePerHit = 0.45
WB.AdrenalineMax = 4
WB.WoundMul = 1.6
WB.SimpleSkullMul = 2.25

local vecUp = Vector(0, 0, 1)

function WB.Active(ply)
	return IsValid(ply) and ply:GetNWBool("hg_wallbang", false)
end

if CLIENT then return end

local handsClasses = {
	weapon_hands_sh = true,
	weapon_hg_coolhands = true,
}

local function holdingHands(ply)
	local wep = ply:GetActiveWeapon()
	return IsValid(wep) and handsClasses[wep:GetClass()] and wep or nil
end

local function headPos(ply)
	local bone = ply:LookupBone("ValveBiped.Bip01_Head1")
	return bone and ply:GetBonePosition(bone) or ply:EyePos()
end

local function scaleGain(org, key, before, scale)
	local now = org[key] or 0
	if now > before then org[key] = before + (now - before) * scale end
end

local function impact(ply, wallPos, norm, scale)
	local org = ply.organism
	if not org or not hg.organism or not hg.organism.input_list then return end

	local pos = headPos(ply)
	local hit = pos - norm * (pos - wallPos):Dot(norm)

	ply.wallbangCount = (ply.wallbangCount or 0) + 1

	local helmet = ply.armors and ply.armors["head"]
	local mul = (helmet and 0.25 or 1) * (scale or 1)

	local dmgInfo = DamageInfo()
	dmgInfo:SetDamageType(DMG_CLUB)
	dmgInfo:SetAttacker(ply)
	dmgInfo:SetInflictor(ply)
	dmgInfo:SetDamage(12 * mul)
	dmgInfo:SetDamagePosition(hit)
	dmgInfo:SetDamageForce(-norm * 50)

	local oldSkull = org.skull or 0
	local oldConsciousness = org.consciousness or 1
	local input = hg.organism.input_list
	local fakeBefore = org.needfake
	local concussionBefore = org.concussion or 0
	local onsetBefore = org.concussion_onset or 0
	local brainBefore = org.brain or 0
	local frontalBefore = org.brainFrontal or 0

	local simple = hg.SimpleHealth and hg.SimpleHealth.GetState(org)
	local skullImpact = simple and {boneMul = WB.SimpleSkullMul, noStun = true} or nil

	local otrubBefore = org.needotrub
	if input.skull then input.skull(org, 0, (oldSkull < 1 and WB.SkullHit * math.Rand(0.7, 1.3) or 0.38) * mul, dmgInfo, nil, -norm, nil, nil, skullImpact) end
	if oldSkull >= 1 and input.brainFrontal then input.brainFrontal(org, 0, math.Rand(0.1, 0.18) * mul, dmgInfo) end
	if oldSkull < 1 and (org.skull or 0) >= 1 and not otrubBefore then org.needotrub = false end

	local skull = org.skull or 0
	if skull >= 1 then
		local opened = oldSkull >= 1
		org.brain = math.min((org.brain or 0) + (opened and 0.07 or 0.04) * mul, 1)
		if hg.organism.AddBrainHemorrhage then hg.organism.AddBrainHemorrhage(org, (opened and 0.12 or 0.08) * mul, 0.004 * mul) end
	end

	local concussion = hg.organism.module and hg.organism.module.concussion
	if concussion and concussion.AddConcussion then
		local intensity = math.Clamp(0.5 + ply.wallbangCount * 0.05, 0.5, 1.5) * mul
		concussion.AddConcussion(org, intensity, math.Clamp(10 + intensity * 15, 12, 60))
	end

	if not org.otrub then
		if hg.organism.SpendAdrenaline(org, WB.AdrenalinePerHit * mul * hg.organism.GetAdrenalineGainMul(org), WB.AdrenalineMax) > 0 then
			org._adrenalineHoldUntil = math.max(org._adrenalineHoldUntil or 0, CurTime() + 8)
		end
	end

	if hg.organism.AddInstantPain then
		hg.organism.AddInstantPain(org, (35 + (skull >= 1 and 15 or 0)) * mul, "head")
	end

	scaleGain(org, "concussion", concussionBefore, WB.ConcussionScale)
	scaleGain(org, "concussion_onset", onsetBefore, WB.ConcussionScale)
	scaleGain(org, "brain", brainBefore, WB.BrainScale)
	scaleGain(org, "brainFrontal", frontalBefore, WB.BrainScale)
	if not fakeBefore and not org.seizureActive then org.needfake = false end

	org.consciousness = math.max(org.consciousness or 0, math.min(oldConsciousness, math.max(oldConsciousness - 0.1 * mul, 0.25)))
	org.disorientation = (org.disorientation or 0) + 0.5 * mul

	if skull > 0 then
		local headBone = ply:LookupBone("ValveBiped.Bip01_Head1")
		local headMat = headBone and ply:GetBoneMatrix(headBone)
		local forehead = headMat and WorldToLocal(hit + norm + vecUp * 3, angle_zero, headMat:GetTranslation(), headMat:GetAngles()) or Vector()
		hg.organism.AddWoundManual(ply, (14 + skull * 16) * WB.WoundMul * mul, forehead, angle_zero, "ValveBiped.Bip01_Head1", CurTime())
		hg.BloodDecal(hit + norm * 4, hit - norm * 8, ply)
	end

	ply:ViewPunch(Angle(math.Rand(6, 9), math.Rand(-2, 2), math.Rand(-4, 4)))

	ply:EmitSound("physics/body/body_medium_impact_hard" .. math.random(1, 6) .. ".wav", 70, math.random(90, 105))
	ply:EmitSound("physics/flesh/flesh_impact_hard" .. math.random(1, 6) .. ".wav", 65, math.random(85, 100), 0.7)

	dmgInfo:SetDamage(12 * mul)
	hook.Run("HomigradDamage", ply, dmgInfo, HITGROUP_HEAD, ply, 4 * mul)

	return oldSkull, simple
end

WB.HeadImpact = impact

WB.HeadbuttGlassScale = 0.2
WB.GlassCutMin = 30
WB.GlassCutMax = 45
WB.GlassShardClass = "weapon_hg_glassshard"
WB.GlassShardMaxLodged = 8

local function isBreakableGlass(ent)
	if not IsValid(ent) or not string.find(ent:GetClass(), "break", 1, true) then return false end
	if ent:GetClass() == "func_breakable_surf" then return true end
	local surfaces = ent:GetBrushSurfaces()
	local surface = surfaces and surfaces[1]
	return surface ~= nil and string.find(surface:GetMaterial():GetName(), "glass", 1, true) ~= nil
end

local function breakGlass(ent, ply, pos)
	if ent:GetClass() == "func_breakable_surf" then
		local dmg = DamageInfo()
		dmg:SetDamage(500)
		dmg:SetDamageType(DMG_CRUSH)
		dmg:SetAttacker(ply)
		dmg:SetInflictor(ply)
		dmg:SetDamagePosition(pos)
		ent:TakeDamageInfo(dmg)
		return
	end
	ent:Fire("Break")
end

local function glassForeheadWound(ply, norm)
	local org = ply.organism
	if not org or not hg.organism or not hg.organism.AddWoundManual or (ply.armors and ply.armors["head"]) then return end

	local bone = ply:LookupBone("ValveBiped.Bip01_Head1")
	local matrix = bone and ply:GetBoneMatrix(bone)
	if not matrix then return end

	local origin, boneAng = matrix:GetTranslation(), matrix:GetAngles()
	local world = origin - norm * 5 + vecUp * 4
	local localPos = WorldToLocal(world, angle_zero, origin, boneAng)
	hg.organism.AddWoundManual(ply, math.Rand(WB.GlassCutMin, WB.GlassCutMax), localPos, angle_zero, "ValveBiped.Bip01_Head1", CurTime())

	org.LodgedEntities = org.LodgedEntities or {}
	if #org.LodgedEntities >= WB.GlassShardMaxLodged then return end

	local stored = weapons.GetStored(WB.GlassShardClass)
	local model = stored and (stored.WorldModelExchange or stored.WorldModel)
	if not isstring(model) or model == "" then return end

	local shardAng = (norm + VectorRand() * 0.2):GetNormalized():Angle()
	shardAng.r = math.Rand(0, 360)
	local offsetPos, offsetAng = WorldToLocal(world, shardAng, origin, boneAng)
	org.LodgedEntities[#org.LodgedEntities + 1] = {
		PhysBoneID = math.max(ply:TranslateBoneToPhysBone(bone) or 0, 0),
		BoneName = "ValveBiped.Bip01_Head1",
		OffsetPos = offsetPos,
		OffsetAng = offsetAng,
		model = model,
		modelscale = stored.modelscale or 1,
		takeent = WB.GlassShardClass,
		FitModel = true,
		LodgeDepth = 3,
	}

	net.Start("organism_send")
	net.WriteTable({LodgedEntities = org.LodgedEntities, owner = org.owner})
	net.WriteBool(true)
	net.WriteBool(false)
	net.WriteBool(false)
	net.WriteBool(true)
	net.Broadcast()
end

WB.HeadbuttReach = 25
WB.HeadbuttTilt = 20
WB.HeadbuttWindow = 0.35
WB.HeadbuttCooldown = 2.35
WB.HeadbuttMissCooldown = 0.6
WB.HeadbuttWallScale = 0.3
WB.HeadbuttDamage = 19
WB.HeadbuttBaseForce = 55000
WB.HeadbuttSpeedForceMul = 225
WB.HeadbuttVelocityForceMul = 110
WB.HeadbuttTargetVelocityMul = 95
WB.HeadbuttSelfVelocityMul = 65
WB.HeadbuttConcussionTarget = 1.85
WB.HeadbuttConcussionSelf = 1
WB.HeadbuttDisorientationTarget = 1.15
WB.HeadbuttDisorientationSelf = 0.55

local headbuttMins, headbuttMaxs = Vector(-10, -10, -10), Vector(10, 10, 10)

local function standingHeadbutter(ply)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or ply:InVehicle() or ply:Crouching() or not ply:OnGround() then return false end
	local org = ply.organism
	return not (ply.fake or IsValid(ply.FakeRagdoll) or (org and (org.fake or org.otrub)))
end

local function headbuttNeuro(ply, concussion, disorientation)
	local org = ply.organism
	if not org then return end
	local module = hg.organism.module and hg.organism.module.concussion
	if module and module.AddImmediateConcussion then module.AddImmediateConcussion(org, concussion) end
	org.disorientation = math.min((org.disorientation or 0) + disorientation, 10)
end

function WB.Headbutt(ply, swingSpeed)
	local now = CurTime()
	local speed = ply:GetVelocity():Length()
	local start = ply:EyePos()
	local aim = ply:GetAimVector()
	local filter = {ply, hg.GetCurrentCharacter(ply)}
	local tr = util.TraceHull({
		start = start,
		endpos = start + aim * WB.HeadbuttReach,
		filter = filter,
		mins = headbuttMins,
		maxs = headbuttMaxs,
		mask = MASK_SHOT_HULL
	})
	local target, hitPos = tr.Entity, tr.HitPos
	if not (IsValid(target) and target:IsPlayer()) then
		local trLine = util.TraceLine({
			start = start,
			endpos = start + aim * (WB.HeadbuttReach + 16),
			filter = filter,
			mask = MASK_SHOT
		})
		if IsValid(trLine.Entity) and trLine.Entity:IsPlayer() then
			target, hitPos = trLine.Entity, trLine.HitPos
		end
	end

	if IsValid(target) and target:IsPlayer() and target ~= ply and standingHeadbutter(target) then
		local forceDir = (ply:EyeAngles():Forward() - Vector(0, 0, 0.85)):GetNormalized()
		local dmg = DamageInfo()
		dmg:SetDamage(WB.HeadbuttDamage)
		dmg:SetAttacker(ply)
		dmg:SetInflictor(ply)
		dmg:SetDamageType(DMG_CRUSH)
		dmg:SetDamagePosition(hitPos)
		dmg:SetDamageForce(forceDir * (WB.HeadbuttBaseForce + swingSpeed * WB.HeadbuttSpeedForceMul + speed * WB.HeadbuttVelocityForceMul))
		target:TakeDamageInfo(dmg)
		target:SetVelocity(forceDir * (WB.HeadbuttTargetVelocityMul + speed * 0.25))
		ply:SetVelocity(-forceDir * (WB.HeadbuttSelfVelocityMul + speed * 0.08))
		sound.Play("Flesh.ImpactHard", hitPos, 75, math.random(96, 104), 1)
		ply:ViewPunch(Angle(8, 0, 0))
		target:ViewPunch(Angle(14, 0, 0))
		headbuttNeuro(target, WB.HeadbuttConcussionTarget, WB.HeadbuttDisorientationTarget)
		headbuttNeuro(ply, WB.HeadbuttConcussionSelf, WB.HeadbuttDisorientationSelf)
		ply.headbuttNext = now + WB.HeadbuttCooldown
		return true
	end

	if tr.Hit and (tr.HitWorld or (IsValid(target) and not (target:IsPlayer() or target:IsNPC() or target:IsRagdoll()))) then
		local glass = isBreakableGlass(target)
		impact(ply, tr.HitPos, tr.HitNormal, glass and WB.HeadbuttGlassScale or WB.HeadbuttWallScale)
		if glass then
			breakGlass(target, ply, tr.HitPos)
			glassForeheadWound(ply, tr.HitNormal)
		else
			ply:SetVelocity(-aim * WB.HeadbuttSelfVelocityMul)
		end
		ply.headbuttNext = now + WB.HeadbuttCooldown
		return true
	end

	ply:ViewPunch(Angle(6, 0, 0))
	ply.headbuttNext = now + WB.HeadbuttMissCooldown
	return false
end

hook.Add("Player Think", "hg_headbutt_think", function(ply)
	local now = CurTime()
	if not ply:KeyDown(IN_USE) or ply:KeyDown(IN_ATTACK2) or (ply.headbuttNext or 0) > now or WB.Active(ply)
		or not standingHeadbutter(ply) or IsValid(ply:GetNetVar("carryent")) or IsValid(ply:GetNetVar("carryent2")) then
		ply.headbuttPitch = nil
		return
	end
	local wep = holdingHands(ply)
	if not wep or IsValid(wep.CarryEnt) then
		ply.headbuttPitch = nil
		return
	end

	local pitch = math.NormalizeAngle(ply:EyeAngles().p)
	local anchor = ply.headbuttPitch
	if not anchor or pitch < anchor or now - ply.headbuttPitchTime > WB.HeadbuttWindow then
		ply.headbuttPitch, ply.headbuttPitchTime = pitch, now
		return
	end

	local delta = pitch - anchor
	if delta < WB.HeadbuttTilt then return end
	ply.headbuttPitch = nil
	WB.Headbutt(ply, delta / math.max(now - ply.headbuttPitchTime, 0.01))
end)

hook.Add("PlayerDeath", "hg_wallbang_death", function(ply)
	ply.wallbangCount = nil
end)

hook.Add("PlayerSpawn", "hg_wallbang_spawn", function(ply)
	ply.wallbangCount = nil
end)
