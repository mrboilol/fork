if SERVER then AddCSLuaFile() end

SWEP.Base = "weapon_obj_use"
SWEP.PrintName = "Salewa First Aid Kit"
SWEP.Instructions = "A mid-size kit: dresses moderate bleeding and tissue damage, three uses. Only closes non-arterial wounds. RMB to use on someone else."
SWEP.Category = "ZCity Medicine"
SWEP.UseCost = 34
SWEP.Uses = 100
SWEP.modeNames = {
	[1] = "first aid"
}
SWEP.Spawnable = true
SWEP.HoldType = "slam"
SWEP.WorldModel = "models/weapons/sweps/eft/salewa/w_item_meds_salewa.mdl"
SWEP.Slot = 3
SWEP.SlotPos = 1
SWEP.offsetVec = Vector(4.5, -4.5, 5)
SWEP.offsetAng = Angle(0, 200, 170)
SWEP.DeploySnd = "weapons/eft/item_medkit_salewa_00_draw.wav"

if CLIENT then
	SWEP.WepSelectIcon = Material("vgui/hud/vgui_salewa")
	SWEP.IconOverride = "entities/weapon_eft_salewa.png"
	SWEP.BounceWeaponIcon = false
end

if SERVER then
	function SWEP:ApplyEffect(org, ent)
		hg.MedFX.Kit(org, "salewa")
	end
end
