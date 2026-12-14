if SERVER then AddCSLuaFile() end

SWEP.Base = "weapon_obj_use"
SWEP.PrintName = "Cephalex"
SWEP.Instructions = "Cephalosporin antibiotic. Fast and strong against skin and wound infections, and makes new wounds far less likely to get infected while it lasts. Weak against internal infections, and the course is short. Two doses per bottle. RMB to use on someone else."
SWEP.Category = "ZCity Medicine"
SWEP.Spawnable = true
SWEP.HoldType = "slam"
SWEP.WorldModel = "models/suetafrontieres/medkit/omega4d2/antibiotics_cephalex.mdl"
SWEP.Slot = 3
SWEP.SlotPos = 1
SWEP.offsetVec = Vector(3.2, -1.6, -1.2)
SWEP.offsetAng = Angle(160, 50, 10)
SWEP.DeploySnd = "snd_jack_hmcd_pillsbounce.ogg"
SWEP.FallSnd = "snd_jack_hmcd_pillsbounce.ogg"

SWEP.Uses = 2

if CLIENT then
	SWEP.WepSelectIcon = Material("cephalex.png")
	SWEP.IconOverride = "entities/weapon_cephalex.png"
	SWEP.BounceWeaponIcon = false
end

if SERVER then
	function SWEP:ApplyEffect(org, ent)
		hg.MedFX.Cephalexin(org)
	end
end
