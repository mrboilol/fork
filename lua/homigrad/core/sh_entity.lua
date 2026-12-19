local ChangedTable = {}

function hg.IsChanged(val, id, meta)
	if (meta == nil) then
		meta = ChangedTable
	end

	if (meta.ChangedTable == nil) then
		meta["ChangedTable"] = {}
	end

	if (meta.ChangedTable[id] == val) then
		return false
	end

	meta.ChangedTable[id] = val
	return true
end

function ishgweapon(wep)
	if not wep or not IsValid(wep) then return false end
	return wep.ishgweapon
end

function hg.isVisible(pos1, pos2, filter, mask)
	return not util.TraceLine({
		start = pos1,
		endpos = pos2,
		filter = filter,
		mask = mask
	}).Hit
end

function hg.GetWorldSize()
	local world = game.GetWorld()
	local worldMin, worldMax = world:GetModelBounds()
	local size = worldMin:Distance(worldMax)
	return size
end

function hg.IsLocal(ent)
	if SERVER then return true end
	return lply:Alive() and (lply == ent) or (lply:GetNWEntity("spect") == ent)
end

local chairclasses = {
	["prop_vehicle_prisoner_pod"] = true,
}

function hg.isdriveablevehicle(veh)
	if not IsValid(veh) then return false end
	if chairclasses[veh:GetClass()] then return false end
	return true
end

function hg.ExplosionTrace(start, endpos, filter)
	return util.TraceLine({
		start = start,
		endpos = endpos,
		filter = filter,
		mask = MASK_SHOT
	})
end

if SERVER then
	if not hg.BlastDamageWithShockwave then
		function hg.BlastDamageWithShockwave(inflictor, attacker, origin, radius, damage)
			util.BlastDamage(IsValid(inflictor) and inflictor or game.GetWorld(), IsValid(attacker) and attacker or game.GetWorld(), origin, radius, damage)
		end
	end

	if not hg.GetBlastWallAttenuation then
		function hg.GetBlastWallAttenuation(tr)
			return 1.5
		end
	end

	if not hg.ApplyExplosionShockwave then
		function hg.ApplyExplosionShockwave(options)
			if not options or not options.Origin then return end
			local origin = options.Origin
			local radius = options.Radius or 100
			local damage = options.Damage or 0
			local filter = options.Filter or {}
			local inflictor = IsValid(filter[1]) and filter[1] or game.GetWorld()
			util.BlastDamage(inflictor, inflictor, origin, radius, damage)
		end
	end
end

hg.MaxLookX, hg.MinLookX = 55, -55
hg.MaxLookY, hg.MinLookY = 45, -45

local npcGunForceMax = CreateConVar("hg_npc_gunforce_max", "2500", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Largest damage force a bullet carries when an NPC fires it or an NPC is hit by it.", 0)

function hg.ClampNPCGunForce(dmgInfo, target, attacker)
	local involvesNPC = IsValid(attacker) and attacker:IsNPC() or IsValid(target) and (target:IsNPC() or target.zcnpc_npcbody)
	if not involvesNPC then return end

	local force = dmgInfo:GetDamageForce()
	local maximum = npcGunForceMax:GetFloat()
	local lengthSqr = force:LengthSqr()
	if lengthSqr > maximum * maximum then
		dmgInfo:SetDamageForce(force * (maximum / math.sqrt(lengthSqr)))
	end
end

function hg.ClampRagdollReactionForce(ragdoll, force)
	if not isvector(force) then return vector_origin end

	local forceLength = force:Length()
	if forceLength <= 0 then return vector_origin end

	local mass = 0
	for physbone = 0, ragdoll:GetPhysicsObjectCount() - 1 do
		local phys = ragdoll:GetPhysicsObjectNum(physbone)
		if IsValid(phys) then mass = mass + phys:GetMass() end
	end

	local maximum = math.max(mass * 350, 12000)
	return force * math.min(forceLength, maximum) / forceLength
end

hg.RagdollLocalForce = hg.RagdollLocalForce or {share = 0.55, maxDeltaV = 480}

local function applyLocalShare(ragdoll, physbone, force)
	local phys = isnumber(physbone) and physbone >= 0 and ragdoll:GetPhysicsObjectNum(physbone)
	if not IsValid(phys) or not phys:IsMotionEnabled() then return force end

	local cfg = hg.RagdollLocalForce
	local localForce = force * cfg.share
	local mass = math.max(phys:GetMass(), 1)
	local dv = localForce:Length() / mass
	if dv > cfg.maxDeltaV then localForce = localForce * (cfg.maxDeltaV / dv) end

	phys:ApplyForceCenter(localForce)
	phys:Wake()
	return force - localForce
end
hg.ApplyRagdollLocalShare = applyLocalShare

function hg.ApplyRagdollReactionForce(ragdoll, force, physbone)
	if not IsValid(ragdoll) then return end

	force = hg.ClampRagdollReactionForce(ragdoll, force)
	if force:LengthSqr() <= 0 then return end

	if physbone then force = applyLocalShare(ragdoll, physbone, force) end

	local totalMass = 0
	for physbone = 0, ragdoll:GetPhysicsObjectCount() - 1 do
		local phys = ragdoll:GetPhysicsObjectNum(physbone)
		if IsValid(phys) and phys:IsMotionEnabled() then
			totalMass = totalMass + math.max(phys:GetMass(), 0)
		end
	end

	if totalMass <= 0 then return end

	for physbone = 0, ragdoll:GetPhysicsObjectCount() - 1 do
		local phys = ragdoll:GetPhysicsObjectNum(physbone)
		if IsValid(phys) and phys:IsMotionEnabled() then
			phys:ApplyForceCenter(force * (math.max(phys:GetMass(), 0) / totalMass))
			phys:Wake()
		end
	end
end

function hg.AddForceRag(ent, physbone, force, time)
	if !IsValid(ent) then return end
	physbone = physbone or 0

	local ragdoll = nil

	if ent:IsPlayer() then
		local fakeRagdoll = ent.FakeRagdoll
		local deathRagdoll = ent:GetNWEntity("RagdollDeath")
		ragdoll = IsValid(fakeRagdoll) and fakeRagdoll or IsValid(deathRagdoll) and deathRagdoll or nil

		if not IsValid(ragdoll) then
			ent.AddForceRag = ent.AddForceRag or {}
			ent.AddForceRag[physbone] = ent.AddForceRag[physbone] or {}

			local restforce = math.max((ent.AddForceRag[physbone][1] or CurTime()) - CurTime(), 0) / 0.25 * (ent.AddForceRag[physbone][2] or vector_origin)

			ent.AddForceRag[physbone][2] = restforce + force
			ent.AddForceRag[physbone][1] = CurTime() + 0.25

			return
		end
	elseif ent:IsRagdoll() then
		ragdoll = ent
	else
		return
	end

	hg.ApplyRagdollReactionForce(ragdoll, force, physbone)
end

function hg.IsOnGround(ent)
	local tr = {}
	tr.start = ent:GetPos()
	tr.endpos = ent:GetPos() - vector_up * 10
	tr.filter = ent
	tr.mask = MASK_PLAYERSOLID
	return util.TraceEntityHull(tr, ent).Hit
end

local bloodImpactsCvar
function hg.BloodImpactsEnabled()
	bloodImpactsCvar = bloodImpactsCvar or GetConVar("hg_bloodimpacts") or CreateConVar("hg_bloodimpacts", 0, FCVAR_ARCHIVE + FCVAR_REPLICATED, "Enable custom blood impact effects spray cool kill death", 0, 1)
	return bloodImpactsCvar:GetBool()
end

function hg.BloodImpactEffect(data, ...)
	if not hg.BloodImpactsEnabled() then return end
	util.Effect("BloodImpact", data, ...)
end

function hg.ForcedBloodImpactEffect(data, ...)
	util.Effect("BloodImpact", data, ...)
end

if SERVER then util.AddNetworkString("hg_blood_splat") end

local splatTrace = {mask = MASK_SOLID}
function hg.BloodDecal(startPos, endPos, filter, size, artery)
	splatTrace.start = startPos
	splatTrace.endpos = endPos
	splatTrace.filter = filter
	local tr = util.TraceLine(splatTrace)
	if not tr.Hit or tr.HitSky then return end
	size = size or 24
	if SERVER then
		net.Start("hg_blood_splat")
		net.WriteVector(tr.HitPos)
		net.WriteVector(tr.HitNormal)
		net.WriteEntity(tr.Entity)
		net.WriteFloat(size)
		net.WriteBool(artery or false)
		net.SendPVS(tr.HitPos)
	elseif hg.BigBloodSplat then
		hg.BigBloodSplat(tr.HitPos, tr.HitNormal, tr.Entity, size, artery)
	end
end

local fleshMats = {[MAT_FLESH] = true, [MAT_BLOODYFLESH] = true, [MAT_ALIENFLESH] = true, [MAT_ANTLION] = true}
function hg.SuppressFleshImpact(tr)
	return not hg.BloodImpactsEnabled() and fleshMats[tr.MatType] == true
end
