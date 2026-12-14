if SERVER then AddCSLuaFile() end

SWEP.Base = "weapon_obj_use"
SWEP.PrintName = "AFAK First Aid Kit"
SWEP.Instructions = "A trauma kit: dresses heavy bleeding and tissue damage, four uses. Only closes non-arterial wounds. RMB to use on someone else."
SWEP.Category = "ZCity Medicine"
SWEP.UseCost = 25
SWEP.Uses = 100
SWEP.modeNames = {
	[1] = "first aid"
}
SWEP.Spawnable = true
SWEP.HoldType = "slam"
SWEP.WorldModel = "models/weapons/sweps/eft/afak/w_item_meds_afak.mdl"
SWEP.Slot = 3
SWEP.SlotPos = 1
SWEP.offsetVec = Vector(5.5, -3, -6)
SWEP.offsetAng = Angle(10, 180, 0)
SWEP.DeploySnd = "weapons/eft/item_medkit_grizzly_00_draw.wav"

if CLIENT then
	SWEP.WepSelectIcon = Material("vgui/hud/vgui_afak")
	SWEP.IconOverride = "entities/weapon_eft_afak.png"
	SWEP.BounceWeaponIcon = false
end

if SERVER then
	function SWEP:ApplyEffect(org, ent)
		hg.MedFX.Kit(org, "afak")
	end
end
