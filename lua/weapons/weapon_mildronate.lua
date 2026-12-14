if SERVER then AddCSLuaFile() end

SWEP.Base = "weapon_obj_use"
SWEP.PrintName = "Mildronate Injector"
SWEP.Instructions = "Restarts a stopped heart, heals the heart over time and treats myocardial hypoxia. RMB to use on someone else."
SWEP.Category = "ZCity Medicine"
SWEP.Spawnable = true
SWEP.HoldType = "normal"
SWEP.WorldModel = "models/weapons/sweps/eft/injector/mildronate.mdl"
SWEP.Slot = 5
SWEP.SlotPos = 1
SWEP.offsetVec = Vector(4.5, -0.75, -4)
SWEP.offsetAng = Angle(0, 0, 0)
SWEP.DeploySnd = "weapons/eft/item_injector_00_draw.wav"
SWEP.FallSnd = "weapons/eft/item_injector_03_putaway.wav"

SWEP.Uses = 1
SWEP.UseSound = "weapons/eft/item_injector_02_injection.wav"

if CLIENT then
	SWEP.WepSelectIcon = Material("vgui/hud/vgui_mildronate")
	SWEP.IconOverride = "entities/weapon_eft_mildronate.png"
	SWEP.BounceWeaponIcon = false
end

function SWEP:Animation()
	local hold = self:GetHolding()
    self:BoneSet("r_upperarm", vector_origin, Angle(0, -hold + (100 * (hold / 100)), 0))
    self:BoneSet("r_forearm", vector_origin, Angle(-hold / 6, -hold * 2, -15))
end

if SERVER then
	function SWEP:ApplyEffect(org, ent)
		hg.MedFX.Mildronate(org)
	end
end
