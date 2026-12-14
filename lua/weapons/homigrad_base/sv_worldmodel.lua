--
util.AddNetworkString("addpredictable")
function SWEP:CreateWorldModel()
	local model = ents.Create("base_anim")
	if not IsValid(model) then return end

	model:SetNoDraw(not hg.show_weapons)
	model:SetModel(self.WorldModelFake or self.WorldModel)
	model:SetModelScale(self.WorldModelFake and self.FakeScale or 1, 0)
	model:SetMaterial("models/wireframe")
	model:Spawn()
	model:SetMoveType(MOVETYPE_NONE)
	model:SetSolid(SOLID_NONE)
	model:SetNWBool("nophys", true)
	model:SetSolidFlags(FSOLID_NOT_SOLID)
	model:AddEFlags(EFL_NO_DISSOLVE + EFL_NO_DAMAGE_FORCES + EFL_DONTBLOCKLOS)
	self:DeleteOnRemove(model)
	self.worldModel = model
	self:SetLagCompensated(true)
	model:SetLagCompensated(true)
	model.weapon = self
	return model
end

local math_max = math.max
local vecZero = Vector(0, 0, 0)
local angZero = Angle(0, 0, 0)
local hook_Run = hook.Run
function SWEP:WorldModel_Transform(bNoApply, bNoAdditional)
	local model, owner = self.worldModel, self:GetOwner()
	
	if not IsValid(model) then model = self:CreateWorldModel() end
	if not IsValid(model) then return false end
	if not IsValid(owner) then return false end
	
	if owner:IsNPC() then
        return false
    end
	
	if IsValid(owner) and (IsValid(owner:GetActiveWeapon()) and self == owner:GetActiveWeapon()) then
		local ent = IsValid(owner.FakeRagdoll) and owner.FakeRagdoll or owner
		ent = owner:GetNWBool("FakeGettingUp", false) and IsValid(owner.OldRagdoll) and owner.OldRagdoll:IsRagdoll() and owner.OldRagdoll or ent
		
		local dtime = SysTime() - (self.last_transform or SysTime())
		self.last_transform = SysTime()

		local RHand = ent:LookupBone("ValveBiped.Bip01_R_Hand")
		
		if not RHand then return end

		local matrixR = ent:GetBoneMatrix(RHand)
		
		if not matrixR then return end
		
		local aimvec = ent:IsNPC() and matrixR:GetAngles() or owner:GetAimVector():Angle()

		//self:ChangeGunPos()
		
		local matrixRAngRot = matrixR:GetAngles()
		matrixRAngRot:RotateAroundAxis(matrixRAngRot:Forward(),180)
		local lerp = self:KeyDown(IN_ATTACK2) and 1 or 1
		local _,ang = WorldToLocal(vecZero,matrixRAngRot,vecZero,aimvec)
		ang = ang * lerp
		local _,ang = LocalToWorld(vecZero,ang,vecZero,aimvec)
		ang[3] = matrixRAngRot[3]
		local desiredAng = ((ent~=owner)) and ang or aimvec
		desiredAng[3] = desiredAng[3] + (owner:EyeAngles()[3])
		desiredAng:RotateAroundAxis(desiredAng:Forward(), ent:IsNPC() and 0 or 180)
		local desiredPos = matrixR:GetTranslation()
		
		--local oldPos = -(-desiredPos)
		--local oldAng = -(-desiredAng)
		
		if !owner:IsNPC() then
			local desiredPos1, desiredAng1 = self:PosAngChanges(owner, desiredPos, desiredAng, bNoAdditional, nil, dtime)
			
			desiredPos = LerpVector(self.lerped_positioning or 0, desiredPos, desiredPos1)
			desiredAng = LerpAngle(self.lerped_angle or 0, desiredAng, desiredAng1)
			--self.lastTpikPos = desiredPos
			--self.lastTpikAng = desiredAng
		end

		--self.fuckhands = LerpFT(0.1, self.fuckhands, self.setrhik and 1 or 0)

		--desiredPos = LerpVector(self.fuckhands, oldPos, self.lastTpikPos or desiredPos)
		--desiredAng = LerpAngle(self.fuckhands, oldAng, self.lastTpikAng or desiredAng)

		local newPos,newAng = LocalToWorld(self.WorldPos, self.WorldAng + (self.WorldAng2 or angle_zero), desiredPos, desiredAng)
		newAng:RotateAroundAxis(newAng:Forward(), 180)

		local muzzlePos = self.LocalMuzzlePos and LocalToWorld(self.LocalMuzzlePos, angle_zero, newPos, newAng)

		if self:ShouldUseFakeModel() then
			newPos, newAng = LocalToWorld(self.FakePos, self.FakeAng, newPos, newAng)
		end

		if hg.EquipmentImpactPose then newPos, newAng = hg.EquipmentImpactPose(self, newPos, newAng) end
		if hg.ResolveEquipmentClearance then
			local clearedPos, clearedAng = hg.ResolveEquipmentClearance(self, owner, model:GetModel(), newPos, newAng, model:GetModelScale(), muzzlePos, desiredPos)
			local handLocalPos, handLocalAng = WorldToLocal(desiredPos, desiredAng, newPos, newAng)
			desiredPos, desiredAng = LocalToWorld(handLocalPos, handLocalAng, clearedPos, clearedAng)
			newPos, newAng = clearedPos, clearedAng
		end

		self.desiredPos, self.desiredAng = newPos, newAng

		if bNoApply then
			return newPos, newAng, desiredPos, desiredAng
		end

		self.handPos, self.handAng = desiredPos, desiredAng
		
		model:SetPos(newPos)
		model:SetAngles(newAng)
		
		return newPos,newAng
	else
		model:SetPos(self:GetPos())
		model:SetAngles(self:GetAngles())
	end
end

local weaponsList = hg.weapons
concommand.Add("hg_show_weapons", function(ply, cmd, args)
	if IsValid(ply) and not ply:IsAdmin() then return end
	hg.show_weapons = tonumber(args[1]) > 0
	for i,wep in ipairs(weaponsList) do
		if not IsValid(wep.worldModel) then continue end
		wep.worldModel:SetNoDraw(not hg.show_weapons)
	end
end)
