if SERVER then AddCSLuaFile() end

SWEP.Base = "weapon_obj_use"
SWEP.PrintName = "Car First Aid Kit"
SWEP.Instructions = "A basic roadside kit: patches a little bleeding and tissue damage, two uses. Only closes non-arterial wounds. RMB to use on someone else."
SWEP.Category = "ZCity Medicine"
SWEP.UseCost = 50
SWEP.Uses = 100
SWEP.modeNames = {
	[1] = "first aid"
}
SWEP.Spawnable = true
SWEP.HoldType = "slam"
SWEP.WorldModel = "models/weapons/sweps/eft/automedkit/w_item_automedkit.mdl"
SWEP.Slot = 3
SWEP.SlotPos = 1
SWEP.offsetVec = Vector(4, 1.7, -1)
SWEP.offsetAng = Angle(-10, 0, 90)
SWEP.DeploySnd = "weapons/eft/item_medkit_grizzly_00_draw.wav"

if CLIENT then
	SWEP.WepSelectIcon = Material("vgui/hud/vgui_carfirstaidkit")
	SWEP.IconOverride = "entities/weapon_eft_automedkit.png"
	SWEP.BounceWeaponIcon = false
end

if SERVER then
	function SWEP:ApplyEffect(org, ent)
		hg.MedFX.Kit(org, "car")
	end
end
