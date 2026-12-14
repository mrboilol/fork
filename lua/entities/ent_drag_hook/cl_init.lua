include("shared.lua")

ENT.HookModel = "models/phobias/general/snaphook/snap_hook.mdl"
local clr = Color(10, 10, 10, 255)

function ENT:Initialize()
	self.RModel = ClientsideModel(self.HookModel)
	if IsValid(self.RModel) then
		self.RModel:SetNoDraw(true)
		self.RModel:SetMaterial("models/shiny")
		self.RModel:SetColor(clr)
		self.RModel:SetParent(self)
	end

	self:CallOnRemove("Remove_CLMDL", function()
		if IsValid(self.RModel) then self.RModel:Remove() end
	end)
end

function ENT:Draw()
	if not IsValid(self.RModel) then return end

	local Vel, Ang = self:GetVelocity(), self:GetAngles()
	if Vel:Length() > 100 then
		Ang = Vel:Angle()
		Ang:RotateAroundAxis(Ang:Right(), -90)
	end

	self.RModel:SetRenderAngles(Ang)
	self.RModel:SetRenderOrigin(self:GetPos())
	self.RModel:DrawModel()
end