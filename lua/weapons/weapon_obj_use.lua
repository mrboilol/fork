if SERVER then AddCSLuaFile() end
SWEP.Base = "weapon_painkillers"
SWEP.PrintName = "Medicine"
SWEP.Category = "ZCity Medicine"
SWEP.Spawnable = false
SWEP.HGMedicalMinigameType = "syringe"
SWEP.HGPillMinigame = true
SWEP.Uses = 1
SWEP.UseCost = 1
SWEP.UseSound = "snd_jack_hmcd_pillsuse.ogg"
SWEP.GarbageSound = "snd_jack_hmcd_foodbounce.ogg"
SWEP.modeNames = {
	[1] = "medicine"
}
SWEP.showstats = false

function SWEP:InitializeAdd()
	self:SetHold(self.HoldType)
	self.modeValues = {[1] = self.Uses}
	self.modeValuesdef = {[1] = self.Uses}
end

function SWEP:ApplyEffect(org, ent)
end

if SERVER then
	function SWEP:Heal(ent, mode)
		if ent:IsNPC() then
			self:SpawnGarbage(nil, nil, self.GarbageSound)
			self:NPCHeal(ent, 0.2, self.UseSound)
			return
		end

		local org = ent.organism
		if not org or not self.modeValues or not self.modeValues[1] then return end
		if (self.NextActionTime or 0) > CurTime() then return end

		local owner = self:GetOwner()
		if ent == hg.GetCurrentCharacter(owner) then
			self:SetHolding(math.min(self:GetHolding() + 4, 100))
			if self:GetHolding() < 100 then return end
		end

		local entOwner = IsValid(owner.FakeRagdoll) and owner.FakeRagdoll or owner
		entOwner:EmitSound(self.UseSound, 60, math.random(95, 105))

		self:ApplyEffect(org, ent)

		self.NextActionTime = CurTime() + 1
		if self.InfiniteUses then
			self:SetHolding(0)
			return true
		end

		self.modeValues[1] = self.modeValues[1] - self.UseCost
		if self.modeValues[1] <= 0 then
			owner:SelectWeapon("weapon_hands_sh")
			self:SpawnGarbage(nil, nil, self.GarbageSound)
			self:Remove()
		else
			self:SetHolding(0)
		end

		return true
	end
end
