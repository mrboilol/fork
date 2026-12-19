local K = {
	life = 0.8,
	outTime = 0.07,
	decay = 0.16,
	wobble = 9,
	armPush = 7,
	armHandWeaponMul = 0.35,
	maxImpulses = 6,
}
hg.HitRecoilConfig = K

if SERVER then
	util.AddNetworkString("hg_hit_recoil")

	local recoilTypes = bit.bor(DMG_BULLET, DMG_BUCKSHOT, DMG_CLUB, DMG_SLASH, DMG_CRUSH, DMG_SNIPER, DMG_AIRBOAT)
	local bluntTypes = bit.bor(DMG_CLUB, DMG_CRUSH)

	hook.Add("EntityTakeDamage", "HG_HitRecoilRaw", function(ply, dmgInfo)
		if not ply:IsPlayer() then return end
		local now = CurTime()
		local raw = ply.hgRecoilRawAt == now and ply.hgRecoilRaw or 0
		ply.hgRecoilRaw = math.max(raw, dmgInfo:GetDamage())
		ply.hgRecoilRawAt = now
	end)

	hook.Add("PostEntityTakeDamage", "HG_HitRecoil", function(ply, dmgInfo)
		if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or IsValid(ply.FakeRagdoll) then return end
		local dmgType = dmgInfo:GetDamageType()
		if bit.band(dmgType, recoilTypes) == 0 or bit.band(dmgType, DMG_FALL) ~= 0 then return end
		local dmg = math.max(dmgInfo:GetDamage(), ply.hgRecoilRawAt == CurTime() and ply.hgRecoilRaw or 0)
		if dmg < 1 then return end

		local center = ply:WorldSpaceCenter()
		local pos = dmgInfo:GetDamagePosition()
		if pos:IsZero() or pos:DistToSqr(center) > 80 * 80 then pos = center end

		local dir = dmgInfo:GetDamageForce()
		if dir:LengthSqr() <= 1 then
			local attacker = dmgInfo:GetAttacker()
			if not IsValid(attacker) or attacker == ply then return end
			dir = center - attacker:WorldSpaceCenter()
		end
		dir:Normalize()

		local strength = math.Clamp(0.35 + dmg / 40, 0.35, 1.4)
		if bit.band(dmgType, bluntTypes) ~= 0 then strength = math.min(strength * 1.2, 1.5) end

		net.Start("hg_hit_recoil", true)
			net.WritePlayer(ply)
			net.WriteVector(pos)
			net.WriteNormal(dir)
			net.WriteUInt(math.Round(strength * 100), 8)
		net.SendPVS(pos)
	end)

	return
end

local regions = {
	head = {{"ValveBiped.Bip01_Head1", 28}, {"ValveBiped.Bip01_Neck1", 10}, {"ValveBiped.Bip01_Spine2", 4}},
	chest = {{"ValveBiped.Bip01_Spine2", 14}, {"ValveBiped.Bip01_Spine1", 6}},
	belly = {{"ValveBiped.Bip01_Spine1", 12}, {"ValveBiped.Bip01_Spine", 8}},
	pelvis = {{"ValveBiped.Bip01_Spine", 10}},
	larm = {{"ValveBiped.Bip01_L_Clavicle", 18}},
	rarm = {{"ValveBiped.Bip01_R_Clavicle", 18}},
	lleg = {{"ValveBiped.Bip01_L_Thigh", 12}, {"ValveBiped.Bip01_L_Calf", 6}},
	rleg = {{"ValveBiped.Bip01_R_Thigh", 12}, {"ValveBiped.Bip01_R_Calf", 6}},
}

local probes = {
	{"ValveBiped.Bip01_Head1", "head"},
	{"ValveBiped.Bip01_Spine4", "chest"},
	{"ValveBiped.Bip01_Spine2", "chest"},
	{"ValveBiped.Bip01_Spine1", "belly"},
	{"ValveBiped.Bip01_Pelvis", "pelvis"},
	{"ValveBiped.Bip01_L_UpperArm", "larm"},
	{"ValveBiped.Bip01_L_Forearm", "larm"},
	{"ValveBiped.Bip01_L_Hand", "larm"},
	{"ValveBiped.Bip01_R_UpperArm", "rarm"},
	{"ValveBiped.Bip01_R_Forearm", "rarm"},
	{"ValveBiped.Bip01_R_Hand", "rarm"},
	{"ValveBiped.Bip01_L_Thigh", "lleg"},
	{"ValveBiped.Bip01_L_Calf", "lleg"},
	{"ValveBiped.Bip01_R_Thigh", "rleg"},
	{"ValveBiped.Bip01_R_Calf", "rleg"},
}

local armSide = {larm = "l", rarm = "r"}

local function nearestRegion(ply, pos)
	local best, bestDist
	for _, probe in ipairs(probes) do
		local bone = ply:LookupBone(probe[1])
		local bonePos = bone and ply:GetBonePosition(bone)
		if bonePos then
			local dist = bonePos:DistToSqr(pos)
			if not bestDist or dist < bestDist then
				best, bestDist = probe[2], dist
			end
		end
	end
	return best
end

local function curve(t)
	if t < K.outTime then return math.sin(t / K.outTime * math.pi * 0.5) end
	local s = t - K.outTime
	return math.exp(-s / K.decay) * math.cos(s * K.wobble)
end

local function yawAngle(ply)
	return Angle(0, ply:GetAngles().y, 0)
end

net.Receive("hg_hit_recoil", function()
	local ply = net.ReadPlayer()
	local pos = net.ReadVector()
	local dir = net.ReadNormal()
	local strength = net.ReadUInt(8) / 100
	if not IsValid(ply) or not ply:Alive() or IsValid(ply.FakeRagdoll) then return end

	local region = nearestRegion(ply, pos)
	if not region then return end

	local yaw = yawAngle(ply)
	local bones = {}
	for _, entry in ipairs(regions[region]) do
		local bone = ply:LookupBone(entry[1])
		local pivot = bone and ply:GetBonePosition(bone)
		if pivot then
			local lever = pos - pivot
			local axis = lever:LengthSqr() > 1 and lever:GetNormalized():Cross(dir) or vector_origin
			if axis:LengthSqr() < 0.04 then axis = vector_up:Cross(dir) end
			if axis:LengthSqr() > 0.0001 then
				axis:Normalize()
				bones[#bones + 1] = {bone = bone, deg = entry[2], axis = WorldToLocal(axis, angle_zero, vector_origin, yaw)}
			end
		end
	end

	ply.hgHitRecoil = ply.hgHitRecoil or {}
	local list = ply.hgHitRecoil
	if #list >= K.maxImpulses then table.remove(list, 1) end
	list[#list + 1] = {
		start = CurTime(),
		amp = strength,
		bones = bones,
		side = armSide[region],
		dir = WorldToLocal(dir, angle_zero, vector_origin, yaw),
	}
end)

function hg.GetHitRecoilArm(ply, side)
	local list = ply.hgHitRecoil
	if not list or #list == 0 then return end
	local now = CurTime()
	local yaw = yawAngle(ply)
	local sum
	for _, imp in ipairs(list) do
		local t = now - imp.start
		if imp.side == side and t < K.life then
			local dir = LocalToWorld(imp.dir, angle_zero, vector_origin, yaw)
			local off = dir * (K.armPush * imp.amp * curve(t))
			sum = sum and sum + off or off
		end
	end
	return sum
end

hook.Add("Bones", "HG_HitRecoil", function(ply, dtime)
	local list = ply.hgHitRecoil
	local last = ply.hgHitRecoilBones
	if not list and not last then return end

	local now = CurTime()
	local touched = {}
	if list then
		for i = #list, 1, -1 do
			if now - list[i].start >= K.life then table.remove(list, i) end
		end
		if #list == 0 or IsValid(ply.FakeRagdoll) then
			ply.hgHitRecoil = nil
			list = nil
		end
	end

	if list then
		local yaw = yawAngle(ply)
		for _, imp in ipairs(list) do
			local f = curve(now - imp.start) * imp.amp
			for _, b in ipairs(imp.bones) do
				local mat = ply:GetBoneMatrix(b.bone)
				if mat then
					local ang = mat:GetAngles()
					local axis = LocalToWorld(b.axis, angle_zero, vector_origin, yaw)
					local theta = b.deg * f
					local add = Angle(-theta * axis:Dot(ang:Right()), theta * axis:Dot(ang:Up()), theta * axis:Dot(ang:Forward()))
					touched[b.bone] = touched[b.bone] and touched[b.bone] + add or add
				end
			end
		end
	end

	for bone, ang in pairs(touched) do
		hg.bone.Set(ply, bone, vector_origin, ang, "hitrecoil")
	end
	if last then
		for bone in pairs(last) do
			if not touched[bone] then hg.bone.Set(ply, bone, vector_origin, angle_zero, "hitrecoil") end
		end
	end
	ply.hgHitRecoilBones = next(touched) and touched or nil
end)
