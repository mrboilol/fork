local hg_prop_momentum = CreateConVar("hg_prop_momentum", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "props hitting a standing player transfer their momentum and deal impact damage", 0, 1)
local hg_ragdoll_mass = GetConVar("hg_ragdoll_mass")

local MOMENTUM_MIN_DV = 60
local MOMENTUM_FAKE_DV = 220
local MOMENTUM_MAX_DV = 1400
local MOMENTUM_RESTITUTION = 0.25
local MOMENTUM_REHIT = 0.4
local MOMENTUM_UP_MAX = 0.6

local function bodyMass(ply)
	hg_ragdoll_mass = hg_ragdoll_mass or GetConVar("hg_ragdoll_mass")
	local scale = ply:GetModelScale() or 1
	return (hg_ragdoll_mass and hg_ragdoll_mass:GetFloat() or 75) * scale * scale * scale
end

local function nearestPhys(ragdoll, pos)
	local best, bestDist
	for i = 0, ragdoll:GetPhysicsObjectCount() - 1 do
		local phys = ragdoll:GetPhysicsObjectNum(i)
		if not IsValid(phys) then continue end
		local dist = phys:GetPos():DistToSqr(pos)
		if not bestDist or dist < bestDist then
			best, bestDist = phys, dist
		end
	end
	return best
end

local function applyMomentum(ply, ent, dv, hitPos, surfaceProps)
	if not IsValid(ply) or not ply:Alive() or ply:InVehicle() then return end

	local dvLen = dv:Length()
	if dvLen < MOMENTUM_FAKE_DV and not IsValid(ply.FakeRagdoll) then
		ply:SetVelocity(dv)
		return
	end

	if ply.IsBerserk and ply:IsBerserk() then
		ply:SetVelocity(dv * 0.35)
		return
	end

	hg.LightStunPlayer(ply, math.Clamp(dvLen / 300, 1, 4))

	local ragdoll = ply.FakeRagdoll
	if not IsValid(ragdoll) then
		ply:SetVelocity(dv)
		return
	end

	for i = 0, ragdoll:GetPhysicsObjectCount() - 1 do
		local phys = ragdoll:GetPhysicsObjectNum(i)
		if IsValid(phys) then
			phys:AddVelocity(dv)
			phys:Wake()
		end
	end

	if not hg.velocityDamage or not IsValid(ent) then return end
	local entPhys = ent:GetPhysicsObject()
	local hitPhys = nearestPhys(ragdoll, hitPos)
	if not IsValid(entPhys) or not IsValid(hitPhys) then return end

	hg.velocityDamage(ragdoll, {
		OurOldVelocity = Vector(0, 0, 0),
		TheirOldVelocity = Vector(dv),
		HitEntity = ent,
		HitObject = entPhys,
		PhysObject = hitPhys,
		HitPos = hitPos,
		HitNormal = dv:GetNormalized(),
		TheirSurfaceProps = surfaceProps or 0,
		Speed = dvLen,
	})
end

hook.Add("PlayerCollide", "HG_PropMomentum", function(ply, ent, data)
	if not hg_prop_momentum:GetBool() then return end
	if not IsValid(ply) or not ply:Alive() or IsValid(ply.FakeRagdoll) or ply:InVehicle() then return end
	if not IsValid(ent) or ent:IsPlayer() or ent:IsRagdoll() or ent:IsVehicle() or ent:IsPlayerHolding() then return end
	if ply:GetGroundEntity() == ent then return end

	local phys = data.HitObject
	if not IsValid(phys) or not phys:IsMoveable() then return end

	local hitPos = Vector(data.HitPos)
	local relVel = data.TheirOldVelocity - ply:GetVelocity()
	if relVel:Dot(ply:WorldSpaceCenter() - hitPos) <= 0 then return end

	local propMass = phys:GetMass()
	local dv = relVel * (propMass / (propMass + bodyMass(ply)) * (1 + MOMENTUM_RESTITUTION))
	local dvLen = dv:Length()
	if dvLen < MOMENTUM_MIN_DV then return end

	local now = CurTime()
	ply.hgPropMomentumHits = ply.hgPropMomentumHits or setmetatable({}, {__mode = "k"})
	if (ply.hgPropMomentumHits[ent] or 0) > now then return end
	ply.hgPropMomentumHits[ent] = now + MOMENTUM_REHIT

	if dvLen > MOMENTUM_MAX_DV then
		dv:Mul(MOMENTUM_MAX_DV / dvLen)
		dvLen = MOMENTUM_MAX_DV
	end

	local side = math.sqrt(dv.x * dv.x + dv.y * dv.y)
	if dv.z > side * MOMENTUM_UP_MAX + 80 then
		dv.z = side * MOMENTUM_UP_MAX + 80
	end

	local surfaceProps = data.TheirSurfaceProps
	timer.Simple(0, function()
		applyMomentum(ply, ent, dv, hitPos, surfaceProps)
	end)
end)
