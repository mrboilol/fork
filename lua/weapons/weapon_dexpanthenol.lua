if SERVER then AddCSLuaFile() end

SWEP.Base = "weapon_obj_use"
SWEP.PrintName = "Dexpanthenol spray"
SWEP.Instructions = "Spray that heals tissue damage and burns. RMB to use on someone else."
SWEP.Category = "ZCity Medicine"
SWEP.Spawnable = true
SWEP.HoldType = "slam"
SWEP.WorldModel = "models/zcity/medical/spray_tall.mdl"
SWEP.Slot = 5
SWEP.SlotPos = 1
SWEP.offsetVec = Vector(3, -1.5, 1)
SWEP.offsetAng = Angle(20, -150, -180)
SWEP.DeploySnd = ""
SWEP.HolsterSnd = ""

SWEP.Uses = 1
SWEP.UseSound = "weapons/medspray.wav"
SWEP.GarbageSound = "snd_jack_hmcd_needleprick.ogg"

if CLIENT then
	SWEP.WepSelectIcon = Material("dexpanthenol.png")
	SWEP.IconOverride = "entities/weapon_dexpanthenol.png"
	SWEP.BounceWeaponIcon = false
end

local lang1, lang2 = Angle(0, -10, 0), Angle(0, 10, 0)
function SWEP:Animation()
	local owner = self:GetOwner()
	if (owner.zmanipstart ~= nil and not owner.organism.larmamputated) then return end
	local aimvec = owner:GetAimVector()
	if not aimvec then return end
	local hold = self:GetHolding()
	local ducking = owner:IsFlagSet(FL_ANIMDUCKING)
	self:BoneSet("r_upperarm", vector_origin, Angle(30 - hold / 5, -30 + hold / 2 + 20 * aimvec[3] * (ducking and -3 or -1), 5 - hold / 4))
	self:BoneSet("r_forearm", vector_origin, Angle(hold / 25, -hold / 2.5, 35 - hold / 1.4))
	self:BoneSet("l_upperarm", vector_origin, lang1)
	self:BoneSet("l_forearm", vector_origin, lang2)
end

if SERVER then
	function SWEP:ApplyEffect(org, ent)
		hg.MedFX.Dexpanthenol(org)
	end
end
