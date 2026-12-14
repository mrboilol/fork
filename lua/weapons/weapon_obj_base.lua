if SERVER then AddCSLuaFile() end

SWEP.Base = "weapon_base"
SWEP.PrintName = "Object"
SWEP.Instructions = ""
SWEP.Category = "Stripped Objects"
SWEP.Spawnable = false
SWEP.AdminOnly = false

SWEP.Primary.ClipSize = -1
SWEP.Primary.DefaultClip = -1
SWEP.Primary.Automatic = false
SWEP.Primary.Ammo = "none"
SWEP.Secondary.ClipSize = -1
SWEP.Secondary.DefaultClip = -1
SWEP.Secondary.Automatic = false
SWEP.Secondary.Ammo = "none"

SWEP.HoldType = "slam"
SWEP.ViewModel = ""
SWEP.WorldModel = "models/bandages.mdl"
SWEP.ModelSkin = 0
SWEP.ModelScale = 1
SWEP.BodyGroupString = nil

SWEP.Weight = 0
SWEP.AutoSwitchTo = false
SWEP.AutoSwitchFrom = false
SWEP.DrawAmmo = false
SWEP.DrawCrosshair = false
SWEP.Slot = 3
SWEP.SlotPos = 1

SWEP.WorkWithFake = true
SWEP.offsetVec = Vector(4, -3.5, 0)
SWEP.offsetAng = Angle(90, 90, 0)

SWEP.DrawHolstered = false
SWEP.holsteredBone = "ValveBiped.Bip01_Spine2"
SWEP.holsteredPos = Vector(-2, -9, 0)
SWEP.holsteredAng = Angle(0, -70, -90)

SWEP.DeploySnd = "physics/body/body_medium_impact_soft5.wav"
SWEP.HolsterSnd = ""
SWEP.FallSnd = "physics/body/body_medium_impact_soft5.wav"

function SWEP:SetupDataTables()
	self:NetworkVar("Float", 0, "Holding")
end

function SWEP:SetHold(value)
	self:SetWeaponHoldType(value)
	self:SetHoldType(value)
	self.holdtype = value
end

function SWEP:Initialize()
	self:SetHold(self.HoldType)
	self:SetSkin(tonumber(self.ModelSkin) or 0)

	if self.BodyGroupString then
		self:SetBodyGroups(self.BodyGroupString)
	end

	if self.FallSnd ~= "" then
		util.PrecacheSound(self.FallSnd)
		self:AddCallback("PhysicsCollide", function(ent, data)
			if data.Speed > 200 then
				ent:EmitSound(self.FallSnd, 65, math.random(90, 110))
			end
		end)
	end
end

function SWEP:IsLocal()
	return CLIENT and self:GetOwner() == LocalPlayer()
end

function SWEP:Deploy()
	if self.DeploySnd ~= "" and (SERVER or self:IsLocal()) then
		self:EmitSound(self.DeploySnd, 50, math.random(90, 110))
	end

	return true
end

function SWEP:Holster(wep)
	if self.HolsterSnd ~= "" and IsValid(wep) and wep ~= self and (SERVER or self:IsLocal()) then
		self:EmitSound(self.HolsterSnd, 50)
	end

	return true
end

function SWEP:BoneSet(lookup_name, vec, ang)
	local owner = self:GetOwner()
	if IsValid(owner) and not owner:IsPlayer() then return end
	hg.bone.Set(owner, lookup_name, vec, ang, "bandage", 0.01)
end

function SWEP:Animation()
	local owner = self:GetOwner()
	if not IsValid(owner) then return end
	if owner.zmanipstart ~= nil and owner.organism and not owner.organism.larmamputated then return end

	local aimvec = owner:GetAimVector()
	local hold = self:GetHolding()
	self:BoneSet("r_upperarm", vector_origin, Angle(30 - hold / 4, -30 + hold / 2 + 20 * aimvec[3], 5 - hold / 3.5))
	self:BoneSet("r_forearm", vector_origin, Angle(hold / 10, -hold / 2.5, 35 - hold / 1.5))
end

if CLIENT then
	function SWEP:GetDrawModel()
		local mdl = self.csModel
		if not IsValid(mdl) then
			mdl = ClientsideModel(self.WorldModel)
			if not IsValid(mdl) then return end
			mdl:SetNoDraw(true)
			self.csModel = mdl
		end

		mdl:SetSkin(tonumber(self.ModelSkin) or 0)
		for _, group in ipairs(self:GetBodyGroups()) do
			mdl:SetBodygroup(group.id, self:GetBodygroup(group.id))
		end
		mdl:SetModelScale(self.ModelScale or 1, 0)

		return mdl
	end

	function SWEP:DrawAt(pos, ang)
		local mdl = self:GetDrawModel()
		if not mdl then return end

		mdl:SetPos(pos)
		mdl:SetAngles(ang)
		mdl:SetupBones()
		mdl:DrawModel()
	end

	function SWEP:DrawHolsteredModel(owner)
		local character = hg.GetCurrentCharacter(owner)
		if not IsValid(character) then return end

		local bone = character:LookupBone(self.holsteredBone)
		if not bone then return end

		local matrix = character:GetBoneMatrix(bone)
		if not matrix then return end

		local pos, ang = LocalToWorld(self.holsteredPos, self.holsteredAng, matrix:GetTranslation(), matrix:GetAngles())
		self:DrawAt(pos, ang)
	end

	function SWEP:DrawWorldModel()
		local owner = self:GetOwner()
		if not IsValid(owner) then
			self:DrawAt(self:GetPos(), self:GetAngles())
			return
		end

		if self.DrawHolstered and owner.GetActiveWeapon and owner:GetActiveWeapon() ~= self then
			self:DrawHolsteredModel(owner)
		end
	end

	function SWEP:DrawWorldModel2()
		local owner = self:GetOwner()
		if not IsValid(owner) then return end

		local character = hg.GetCurrentCharacter(owner)
		if not IsValid(character) then return end

		local rightGone = owner.organism and owner.organism.rarmamputated
		local bone = character:LookupBone(rightGone and "ValveBiped.Bip01_L_Hand" or "ValveBiped.Bip01_R_Hand")
		if not bone then return end

		local matrix = character:GetBoneMatrix(bone)
		if not matrix then return end

		local pos, ang = LocalToWorld(self.offsetVec, self.offsetAng, matrix:GetTranslation(), matrix:GetAngles())
		self:DrawAt(pos, ang)
	end

	function SWEP:OnRemove()
		if IsValid(self.csModel) then
			self.csModel:Remove()
		end
	end
end
