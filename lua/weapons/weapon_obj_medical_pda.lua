if SERVER then AddCSLuaFile() end

SWEP.Base = "weapon_tpik1_base"
SWEP.PrintName = "Medical Diagnosis Tablet"
SWEP.Category = "Stripped Objects"
SWEP.Spawnable = true
SWEP.AdminOnly = false
SWEP.Slot = 5

if CLIENT then
	SWEP.WepSelectIcon = Material("vgui/wep_jack_hmcd_phone")
	SWEP.IconOverride = "vgui/wep_jack_hmcd_phone.png"
	SWEP.BounceWeaponIcon = false
end

SWEP.WorldModel = "models/nirrti/tablet/tablet_sfm.mdl"
SWEP.ViewModel = ""
SWEP.HoldType = "normal"

SWEP.setrhik = true
SWEP.setlhik = true

SWEP.LHPos = Vector(0, -6.6, 0)
SWEP.LHAng = Angle(0, 0, 180)
SWEP.RHPosOffset = Vector(0, 0, -7.6)
SWEP.RHAngOffset = Angle(0, 15, -90)
SWEP.LHPosOffset = Vector(0, 0, -0.4)
SWEP.LHAngOffset = Angle(5, 0, 15)
SWEP.offsetVec = Vector(5, -7, -1)
SWEP.offsetAng = Angle(0, 90, 195)
SWEP.HeadPosOffset = Vector(15, 1.7, -5)
SWEP.HeadAngOffset = Angle(-90, 0, -90)
SWEP.BaseBone = "ValveBiped.Bip01_Head1"
SWEP.HoldLH = "normal"
SWEP.HoldRH = "normal"
SWEP.HoldClampMax = 35
SWEP.HoldClampMin = 35
SWEP.Skin = 1
