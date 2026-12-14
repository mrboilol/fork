AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local GOOD_COLOR = Color(120, 175, 255)

function ENT:Initialize()
	self:SetModel("models/props_junk/cardboard_box003a.mdl")
	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_VPHYSICS)
	self:SetSolid(SOLID_VPHYSICS)
	self:SetUseType(SIMPLE_USE)

	local phys = self:GetPhysicsObject()
	if IsValid(phys) then
		phys:SetMass(5)
		phys:Wake()
	end
end

function ENT:Use(ply)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return end

	if ply:GetNWBool("hg_chipped") then
		ply:Notify("You already have a chip.", 4, "hg_chip_have", 0, nil, GOOD_COLOR)

		return
	end

	ply:SetNWBool("hg_chipped", true)
	ply:Notify("A chip settles under your skin. You can feel everything your body is doing now.", 8, "hg_chip_on", 0, nil, GOOD_COLOR)
	ply:EmitSound("buttons/button14.wav", 60, 90)
	self:Remove()
end

local function ClearChip(ply)
	if OverrideSpawn then return end

	ply:SetNWBool("hg_chipped", false)
end

hook.Add("PlayerSpawn", "hg/chip/reset", ClearChip)
hook.Add("PlayerDeath", "hg/chip/reset", ClearChip)
