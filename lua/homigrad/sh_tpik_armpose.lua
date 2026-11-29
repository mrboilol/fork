local anchorName = "ValveBiped.Bip01_Spine2"
local maxAge = 0.4
local armBones = {
	{"ValveBiped.Bip01_R_UpperArm", "ValveBiped.Bip01_R_Forearm", "ValveBiped.Bip01_R_Hand"},
	{"ValveBiped.Bip01_L_UpperArm", "ValveBiped.Bip01_L_Forearm", "ValveBiped.Bip01_L_Hand"},
}

function hg.GetTPIKArmMatrix(ent, bone)
	local pose = ent.hg_ArmPose
	if not pose then return end
	local data = pose.bones[bone]
	if not data or CurTime() > pose.expires or pose.model ~= ent:GetModel() then return end
	local owner = pose.owner
	if not IsValid(owner) or not owner:Alive() or owner:GetActiveWeapon() ~= pose.weapon then return end
	local anchor = ent:LookupBone(anchorName)
	local anchorMatrix = anchor and hg.GetIKBoneMatrix(ent, anchor)
	if not anchorMatrix then return end
	local pos, ang = LocalToWorld(data[1], data[2], anchorMatrix:GetTranslation(), anchorMatrix:GetAngles())
	local matrix = Matrix()
	matrix:SetTranslation(pos)
	matrix:SetAngles(ang)
	return matrix
end

local function StorePose(ent, owner, weapon, bones)
	ent.hg_ArmPose = {bones = bones, owner = owner, weapon = weapon, model = ent:GetModel(), expires = CurTime() + maxAge}
end

if CLIENT then
	local sendDelay = 0.05
	local nextSend = 0

	function hg.CaptureTPIKArmPose(ent, ply)
		if not IsValid(ent) or not IsValid(ply) or not ply:IsPlayer() then return end
		local weapon = ply:GetActiveWeapon()
		local engaged = {(ply.lerp_rh or 0) > 0.5, (ply.lerp_lh or 0) > 0.5}
		local anchor = ent:LookupBone(anchorName)
		local anchorMatrix = anchor and ent:GetBoneMatrix(anchor)
		if not IsValid(weapon) or not anchorMatrix or not (engaged[1] or engaged[2]) then
			ent.hg_ArmPose = nil
			return
		end

		local anchorPos, anchorAng = anchorMatrix:GetTranslation(), anchorMatrix:GetAngles()
		local bones, arms = {}, {}
		for side, names in ipairs(armBones) do
			if not engaged[side] then continue end
			local arm, indices = {}, {}
			for i, name in ipairs(names) do
				local bone = ent:LookupBone(name)
				local matrix = bone and ent:GetBoneMatrix(bone)
				if not matrix then break end
				local pos, ang = WorldToLocal(matrix:GetTranslation(), matrix:GetAngles(), anchorPos, anchorAng)
				indices[i], arm[i] = bone, {pos, ang}
			end
			if #arm ~= #names then continue end
			for i = 1, #arm do
				bones[indices[i]] = arm[i]
			end
			arms[side] = arm
		end

		StorePose(ent, ply, weapon, bones)

		if ply ~= LocalPlayer() or CurTime() < nextSend or not (arms[1] or arms[2]) then return end
		nextSend = CurTime() + sendDelay
		net.Start("hg_tpik_arms", true)
		net.WriteEntity(weapon)
		net.WriteBool(ent:IsRagdoll())
		for side = 1, #armBones do
			local arm = arms[side]
			net.WriteBool(arm ~= nil)
			if not arm then continue end
			for i = 1, #arm do
				net.WriteVector(arm[i][1])
				net.WriteAngle(arm[i][2])
			end
		end
		net.SendToServer()
	end

	return
end

util.AddNetworkString("hg_tpik_arms")

local maxShoulder = 24
local maxSegment = 22

net.Receive("hg_tpik_arms", function(_, ply)
	if not IsValid(ply) or not ply:Alive() then return end
	local weapon = net.ReadEntity()
	local ragdolled = net.ReadBool()
	if not IsValid(weapon) or weapon ~= ply:GetActiveWeapon() then return end
	local body = hg.GetCurrentCharacter(ply)
	if not IsValid(body) or body:IsRagdoll() ~= ragdolled then return end

	local modelScale = body:GetModelScale()
	local bones = {}
	for _, names in ipairs(armBones) do
		if not net.ReadBool() then continue end
		local arm, valid = {}, true
		for i = 1, #names do
			arm[i] = {net.ReadVector(), net.ReadAngle()}
			local reach = i == 1 and arm[1][1]:Length() or arm[i][1]:Distance(arm[i - 1][1])
			if not (reach <= (i == 1 and maxShoulder or maxSegment) * modelScale) then valid = false end
		end
		if not valid then continue end
		for i, name in ipairs(names) do
			local bone = body:LookupBone(name)
			if bone then bones[bone] = arm[i] end
		end
	end

	StorePose(body, ply, weapon, bones)
end)
