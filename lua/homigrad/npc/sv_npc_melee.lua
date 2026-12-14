hg = hg or {}

function hg.IsStaggerTarget(ent)
	if not IsValid(ent) or ent:IsPlayer() or ent:IsRagdoll() then return false end
	if not (ent:IsNPC() or ent:IsNextBot()) then return false end

	return ent:Health() > 0
end

local function TryFloor(npc, vel)
	if not (ZCNPC and ZCNPC.Enabled and ZCNPC.Enabled() and ZCNPC.Floor) then return end
	if not npc:IsNPC() or IsValid(npc.zcnpc_rag) or ZCNPC.IsZombie(npc) then return end
	if not npc.organism and not (ZCNPC.ShouldManage and ZCNPC.ShouldManage(npc)) then return end

	timer.Simple(0, function()
		if not IsValid(npc) or IsValid(npc.zcnpc_rag) then return end

		local org = ZCNPC.HangOrganism and ZCNPC.HangOrganism(npc) or npc.organism
		if not org or org.alive == false then return end

		ZCNPC.Floor(npc, nil, vel)
	end)

	return true
end

function hg.StaggerNPC(ent, vel, stun, floorChance)
	if not hg.IsStaggerTarget(ent) then return false end

	local flat = Vector(vel.x, vel.y, 0)
	local push = flat:Length()
	if push < 1 then return false end

	vel = Vector(flat.x, flat.y, math.max(vel.z, push * 0.2))
	stun = stun or 0

	if isfunction(ent.HGStagger) then
		ent:HGStagger(flat / push, vel, stun)
		return true
	end

	if ent:IsNextBot() then
		if ent.loco then ent.loco:SetVelocity(vel) end

		return true
	end

	if floorChance and floorChance > 0 and math.Rand(0, 1) <= floorChance and TryFloor(ent, vel) then
		return true
	end

	ent:SetGroundEntity(NULL)
	ent:SetVelocity(vel)

	if stun > 0 then ent:SetSchedule(SCHED_BIG_FLINCH) end

	return true
end
