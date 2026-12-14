if SERVER then AddCSLuaFile() end

SWEP.Base = "weapon_obj_use"
SWEP.PrintName = "Amoxicilin"
SWEP.Instructions = "Penicillin antibiotic. Strong against internal infections, sepsis and pneumonia, with a long course that keeps working for minutes. Weak against skin and wound infections, and upsets the stomach. Three doses per bottle. RMB to use on someone else."
SWEP.Category = "ZCity Medicine"
SWEP.Spawnable = true
SWEP.HoldType = "slam"
SWEP.WorldModel = "models/suetafrontieres/medkit/omega4d2/antibiotics_amoxicilin.mdl"
SWEP.Slot = 3
SWEP.SlotPos = 1
SWEP.offsetVec = Vector(3.5, -1.6, -1.1)
SWEP.offsetAng = Angle(160, 50, 10)
SWEP.DeploySnd = "snd_jack_hmcd_pillsbounce.ogg"
SWEP.FallSnd = "snd_jack_hmcd_pillsbounce.ogg"

SWEP.Uses = 1

if CLIENT then
	SWEP.WepSelectIcon = Material("amoxicilin.png")
	SWEP.IconOverride = "entities/weapon_amoxicilin.png"
	SWEP.BounceWeaponIcon = false
end

if SERVER then
	function SWEP:ApplyEffect(org, ent)
		hg.MedFX.Amoxicillin(org)
	end
end
