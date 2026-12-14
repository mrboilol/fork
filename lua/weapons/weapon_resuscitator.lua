if SERVER then AddCSLuaFile() end

SWEP.Base = "weapon_obj_use"
SWEP.PrintName = "Resuscitator"
SWEP.Instructions = "free oxicodone :money_mouth: RMB to use on someone else."
SWEP.Category = "ZCity Medicine"
SWEP.Spawnable = true
SWEP.HoldType = "slam"
SWEP.WorldModel = "models/codmw2022/explosives&devices/nebulizer.mdl"
SWEP.Slot = 3
SWEP.SlotPos = 4
SWEP.offsetVec = Vector(5, -1, -2.5)
SWEP.offsetAng = Angle(20, -160, 185)
SWEP.DeploySnd = "weapons/eft/item_injector_00_draw.wav"
SWEP.FallSnd = "weapons/eft/item_injector_03_putaway.wav"

SWEP.Uses = 99999
SWEP.InfiniteUses = true
SWEP.UseSound = "weapons/resuscitator.wav"
SWEP.GarbageSound = "snd_jack_hmcd_needleprick.ogg"

if CLIENT then
	SWEP.WepSelectIcon = Material("resuscitator.png")
	SWEP.IconOverride = "entities/weapon_resuscitator.png"
	SWEP.BounceWeaponIcon = false
end

if SERVER then
	function SWEP:ApplyEffect(org, ent)
		hg.MedFX.Resuscitate(org)
	end
end
