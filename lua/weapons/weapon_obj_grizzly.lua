if SERVER then AddCSLuaFile() end

SWEP.Base = "weapon_obj_use"
SWEP.PrintName = "Grizzly Medical Kit"
SWEP.Instructions = "A large field kit: dresses severe bleeding, treats tissue damage and pain, antiseptic included, four uses. Only closes non-arterial wounds. RMB to use on someone else."
SWEP.Category = "ZCity Medicine"
SWEP.UseCost = 25
SWEP.Uses = 100
SWEP.modeNames = {
	[1] = "first aid"
}
SWEP.Spawnable = true
SWEP.HoldType = "normal"
SWEP.WorldModel = "models/weapons/sweps/eft/grizzly/w_item_meds_grizly.mdl"
SWEP.Slot = 3
SWEP.SlotPos = 1
SWEP.DrawHolstered = true
SWEP.holsteredPos = Vector(-2, -9, 0)
SWEP.holsteredAng = Angle(0, -70, -90)
SWEP.offsetVec = Vector(13, -7.5, 2)
SWEP.offsetAng = Angle(0, 60, 260)
SWEP.DeploySnd = "weapons/eft/item_medkit_grizzly_00_draw.wav"

if CLIENT then
	SWEP.WepSelectIcon = Material("vgui/hud/vgui_grizzly")
	SWEP.IconOverride = "entities/weapon_eft_grizzly.png"
	SWEP.BounceWeaponIcon = false
end

if SERVER then
	function SWEP:ApplyEffect(org, ent)
		hg.MedFX.Kit(org, "grizzly")
	end
end
