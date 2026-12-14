if SERVER then AddCSLuaFile() end

SWEP.Base = "weapon_obj_use"
SWEP.PrintName = "Aptechka Surgical Kit"
SWEP.Instructions = "A surgical kit: the strongest dressing, tissue repair and pain relief, antiseptic included, five uses. Only closes non-arterial wounds. RMB to use on someone else."
SWEP.Category = "ZCity Medicine"
SWEP.UseCost = 20
SWEP.Uses = 100
SWEP.modeNames = {
	[1] = "first aid"
}
SWEP.Spawnable = true
SWEP.HoldType = "slam"
SWEP.WorldModel = "models/se_ex/dev_aptechka_low.mdl"
SWEP.Slot = 3
SWEP.SlotPos = 1
SWEP.offsetVec = Vector(4.5, -4, -1)
SWEP.offsetAng = Angle(0, -90, 110)
SWEP.DeploySnd = "weapons/eft/item_medkit_salewa_00_draw.wav"

if CLIENT then
	SWEP.WepSelectIcon = Material("aptechka.png")
	SWEP.IconOverride = "entities/weapon_aptechka.png"
	SWEP.BounceWeaponIcon = false
end

if SERVER then
	function SWEP:ApplyEffect(org, ent)
		hg.MedFX.Kit(org, "aptechka")
	end
end
