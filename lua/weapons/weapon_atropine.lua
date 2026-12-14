if SERVER then AddCSLuaFile() end
SWEP.Base = "weapon_obj_use"
SWEP.PrintName = "Atropine"
SWEP.Instructions = "Raises heart rate and cures poisons. RMB to use on someone else."
SWEP.Category = "ZCity Medicine"
SWEP.Spawnable = true
SWEP.HoldType = "slam"
SWEP.WorldModel = "models/suetafrontieres/medkit/omega4d2/atropine.mdl"
SWEP.Slot = 3
SWEP.SlotPos = 1
SWEP.offsetVec = Vector(2.8, -1.6, -0.5)
SWEP.offsetAng = Angle(160, -30, -20)
SWEP.DeploySnd = "GlassBottle.ImpactSoft"
SWEP.FallSnd = "GlassBottle.ImpactSoft"

SWEP.Uses = 1

if CLIENT then
	SWEP.WepSelectIcon = Material("atropine.png")
	SWEP.IconOverride = "entities/weapon_atropine.png"
	SWEP.BounceWeaponIcon = false
end

if SERVER then
	function SWEP:ApplyEffect(org, ent)
		hg.MedFX.Atropine(org)
	end
end
