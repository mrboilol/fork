local K = {
	threshold = 520,
	range = 900,
	standingVerticalMul = 0.4,
	vehicleMul = 0.8,
	maxDelta = 4000,
	cooldown = 0.3,
	settle = 0.6,
	confirmDelay = 0.1,
	impactWindow = 0.25,
	baseIntensity = 0.2,
	intensityPerSev = 1.3,
	maxIntensity = 3,
	torsoThreshold = 750,
	limbThreshold = 1150,
	bruteRange = 1000,
	bruteMul = 25,
	bruteMax = 40,
	neckThreshold = 1150,
	neckRange = 3000,
	neckMax = 0.35,
}
hg.HeadJerkConfig = K

local parts = {
	{bone = "ValveBiped.Bip01_Head1", limb = "head"},
	{bone = "ValveBiped.Bip01_Spine2", limb = "torso"},
	{bone = "ValveBiped.Bip01_Pelvis", limb = "torso"},
	{bone = "ValveBiped.Bip01_L_UpperArm", limb = "larm"},
	{bone = "ValveBiped.Bip01_L_Forearm", limb = "larm"},
	{bone = "ValveBiped.Bip01_R_UpperArm", limb = "rarm"},
	{bone = "ValveBiped.Bip01_R_Forearm", limb = "rarm"},
	{bone = "ValveBiped.Bip01_L_Thigh", limb = "lleg"},
	{bone = "ValveBiped.Bip01_L_Calf", limb = "lleg"},
	{bone = "ValveBiped.Bip01_R_Thigh", limb = "rleg"},
	{bone = "ValveBiped.Bip01_R_Calf", limb = "rleg"},
}

local function partPhys(rag, part)
	local bone = rag:LookupBone(part.bone)
	if not bone then return end
	local index = rag:TranslateBoneToPhysBone(bone)
	local phys = index and index >= 0 and rag:GetPhysicsObjectNum(index)
	if IsValid(phys) then return phys, index end
end

hook.Add("Ragdoll Collide", "HG_JerkCollideMark", function(ragdoll, data)
	for i = 0, ragdoll:GetPhysicsObjectCount() - 1 do
		if ragdoll:GetPhysicsObjectNum(i) == data.PhysObject then
			ragdoll.hgJerkHit = ragdoll.hgJerkHit or {}
			ragdoll.hgJerkHit[i] = CurTime()
			return
		end
	end
end)

local function concussion(ply, org, delta, detectedAt)
	local module = hg.organism and hg.organism.module and hg.organism.module.concussion
	if not module then return end
	local last = org.concussion_lastImpact or 0
	if last >= detectedAt - K.impactWindow and last ~= org.hgHeadJerkAt then return end

	local sev = (delta - K.threshold) / K.range
	local intensity = math.Clamp(K.baseIntensity + sev * K.intensityPerSev, K.baseIntensity, K.maxIntensity)
	module.AddConcussion(org, intensity, math.Clamp(8 + intensity * 14, 8, 50))
	org.hgHeadJerkAt = org.concussion_lastImpact

	if delta > K.neckThreshold and hg.organism.input_list and hg.organism.input_list.spine3 then
		local dmgInfo = DamageInfo()
		dmgInfo:SetDamageType(DMG_CRUSH)
		dmgInfo:SetInflictor(game.GetWorld())
		dmgInfo:SetAttacker(game.GetWorld())
		hg.organism.input_list.spine3(org, 0, math.Clamp((delta - K.neckThreshold) / K.neckRange, 0, K.neckMax), dmgInfo)
	end
end

local function strain(org, limb, delta, threshold)
	local SoftTissue = hg.SoftTissue
	if not SoftTissue or not SoftTissue.Add or org.simpleMode then return end
	local amount = math.min((delta - threshold) / K.bruteRange * K.bruteMul, K.bruteMax)
	if amount > 0 then SoftTissue.Add(org, "brute", limb, amount) end
end

local function hitRecently(rag, index, detectedAt)
	local t = rag and rag.hgJerkHit and rag.hgJerkHit[index]
	return t and t >= detectedAt - K.impactWindow
end

local function applyJerk(ply, org, limb, delta, detectedAt, rag, index)
	timer.Simple(K.confirmDelay, function()
		if not IsValid(ply) or not ply:Alive() or ply.organism ~= org then return end
		if IsValid(rag) and hitRecently(rag, index, detectedAt) then return end

		if limb == "head" then
			concussion(ply, org, delta, detectedAt)
		else
			strain(org, limb, delta, limb == "torso" and K.torsoThreshold or K.limbThreshold)
		end
	end)
end

local function thresholdFor(limb)
	if limb == "head" then return K.threshold end
	return limb == "torso" and K.torsoThreshold or K.limbThreshold
end

local function trackRagdoll(ply, org, rag, state, now)
	for i, part in ipairs(parts) do
		local phys, index = partPhys(rag, part)
		if not phys then continue end
		local vel = phys:GetVelocity()
		local prev = state.vel[i]
		state.vel[i] = vel
		if not prev or now < state.settle or now < (state.next[part.limb] or 0) then continue end

		local delta = (vel - prev):Length()
		if delta < thresholdFor(part.limb) or delta > K.maxDelta then continue end
		state.next[part.limb] = now + K.cooldown
		applyJerk(ply, org, part.limb, delta, now, rag, index)
	end
end

local function trackBody(ply, org, vel, mul, state, now)
	local prev = state.vel[0]
	state.vel[0] = vel
	if not prev or now < state.settle or now < (state.next[0] or 0) then return end

	local dv = vel - prev
	if not mul then
		dv.z = dv.z * K.standingVerticalMul
		mul = 1
	end
	local delta = dv:Length() * mul
	if delta < K.threshold or delta > K.maxDelta then return end

	state.next[0] = now + K.cooldown
	applyJerk(ply, org, "head", delta, now)
	if delta >= K.torsoThreshold then applyJerk(ply, org, "torso", delta, now) end
end

hook.Add("Think", "HG_HeadJerkConcussion", function()
	local now = CurTime()
	for _, ply in player.Iterator() do
		local org = ply.organism
		if not org or not ply:Alive() then
			ply.hgJerk = nil
			continue
		end

		local rag = ply.FakeRagdoll
		local source, vel, mul
		if IsValid(rag) then
			source = rag
		elseif ply:InVehicle() then
			local veh = ply:GetVehicle()
			if IsValid(veh) then
				source = IsValid(veh:GetParent()) and veh:GetParent() or veh
				vel, mul = source:GetVelocity(), K.vehicleMul
			end
		elseif ply:GetMoveType() == MOVETYPE_WALK then
			source, vel = ply, ply:GetVelocity()
		end

		if not source then
			ply.hgJerk = nil
			continue
		end

		local state = ply.hgJerk
		if not state or state.source ~= source then
			state = {source = source, settle = now + K.settle, vel = {}, next = {}}
			ply.hgJerk = state
		end

		if source == rag then
			trackRagdoll(ply, org, rag, state, now)
		else
			trackBody(ply, org, vel, mul, state, now)
		end
	end
end)
