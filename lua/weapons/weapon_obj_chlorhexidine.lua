if SERVER then AddCSLuaFile() end

SWEP.Base = "weapon_obj_use"
SWEP.PrintName = "Chlorhexidine"
SWEP.Instructions = "Antiseptic. Cleans out some existing infection and makes new wounds much less likely to get infected for a while. RMB to use on someone else."
SWEP.Category = "ZCity Medicine"
SWEP.Spawnable = true
SWEP.HoldType = "slam"
SWEP.WorldModel = "models/suetafrontieres/medkit/omega4d2/chlorhexidine.mdl"
SWEP.Slot = 3
SWEP.SlotPos = 4
SWEP.offsetVec = Vector(2.8, -1.6, -0.5)
SWEP.offsetAng = Angle(180, -70, -30)
SWEP.DeploySnd = "GlassBottle.ImpactSoft"
SWEP.FallSnd = "GlassBottle.ImpactSoft"
SWEP.UseSound = "snd_jack_hmcd_pillsuse.ogg"
SWEP.modeNames = {
	[1] = "chlorhexidine"
}

SWEP.Uses = 2

if CLIENT then
	SWEP.WepSelectIcon = Material("chlorhexidine.png")
	SWEP.IconOverride = "entities/weapon_chlorhexidine.png"
	SWEP.BounceWeaponIcon = false
end

if SERVER then
	function SWEP:ApplyEffect(org, ent)
		hg.MedFX.Chlorhexidine(org)
	end
end
