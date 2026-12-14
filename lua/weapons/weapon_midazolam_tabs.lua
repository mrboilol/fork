if SERVER then AddCSLuaFile() end

SWEP.Base = "weapon_obj_use"
SWEP.PrintName = "Midazolam Tablets"
SWEP.Instructions = "Benzodiazepine sedative. Calms panic, fear and anger, blunts adrenaline spikes and keeps seizures away for a while. Causes drowsiness, and stacked doses or opioids on top can slow your breathing. RMB to use on someone else."
SWEP.Category = "ZCity Medicine"
SWEP.Spawnable = true
SWEP.HoldType = "slam"
SWEP.WorldModel = "models/suetafrontieres/medkit/omega4d2/alprazolam.mdl"
SWEP.Slot = 3
SWEP.SlotPos = 1
SWEP.offsetVec = Vector(2.9, -1.6, -0.5)
SWEP.offsetAng = Angle(160, 10, -5)
SWEP.DeploySnd = "snd_jack_hmcd_pillsbounce.ogg"
SWEP.FallSnd = "snd_jack_hmcd_pillsbounce.ogg"
SWEP.modeNames = {
	[1] = "midazolam"
}

SWEP.Uses = 2

if CLIENT then
	SWEP.WepSelectIcon = Material("alprazolam.png")
	SWEP.IconOverride = "entities/weapon_alprazolam.png"
	SWEP.BounceWeaponIcon = false
end

if SERVER then
	function SWEP:ApplyEffect(org, ent)
		hg.MedFX.Midazolam(org)
	end
end
