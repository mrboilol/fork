if SERVER then AddCSLuaFile() end
SWEP.Base = "weapon_bandage_sh"
SWEP.PrintName = "Morphine"
SWEP.Instructions = "A very strong medicine used primarily to lower the pressure and/or as an anesthetic. Morphine dose must be strictly observed, as it can lead to opiate overdose. Contains the maximum daily dose. RMB to inject into someone else."
SWEP.Category = "ZCity Medicine"
SWEP.Spawnable = true
SWEP.Primary.Wait = 1
SWEP.Primary.Next = 0
SWEP.HoldType = "normal"
SWEP.ViewModel = ""
SWEP.WorldModel = "models/morphine_syrette/morphine.mdl"
if CLIENT then
	SWEP.WepSelectIcon = Material("vgui/hud/vgui_morphine")
	SWEP.IconOverride = "entities/weapon_eft_injectormorphine.png"
	SWEP.BounceWeaponIcon = false
end
SWEP.AutoSwitchTo = false
SWEP.AutoSwitchFrom = false
SWEP.Slot = 5
SWEP.SlotPos = 1
SWEP.WorkWithFake = true
SWEP.offsetVec = Vector(4.5, -1, -6)
SWEP.offsetAng = Angle(0, 0, 0)
SWEP.modeNames = {
	[1] = "analgesic"
}

SWEP.BandageTPIK = false
SWEP.supportTPIK = true
SWEP.isTPIKBase = true
SWEP.WorldModelReal = SWEP.WorldModel
SWEP.WorldModel = "models/weapons/sweps/eft/injector/w_item_syringe.mdl"
SWEP.HideMeshBones = {}
SWEP.UseSpeed = 3
SWEP.CallbackTimeAdjust = 0.5
SWEP.AnimList = {
	["deploy"] = { "deploy", 0.5, false },
	["use"] = { "use", 3, true },
	["idle"] = { "idle", 5, true }
}

SWEP.DeploySnd = ""
SWEP.HolsterSnd = ""

function SWEP:SetupDataTables()
    self:NetworkVar("Float", 0, "Holding")
    self:NetworkVar("Float", 1, "RemainingAmount")
    self:NetworkVar("Float", 2, "Dose")
    self:NetworkVar("Bool", 0, "HealingOther")
end

function SWEP:InitializeAdd()
	self:SetHold(self.HoldType)

	self.modeValues = {
		[1] = 1,
	}
	self:SetDose(self.modeValues[1])
	self:SetRemainingAmount(self.modeValues[1])
	self.ModelScale = 1
end

SWEP.ofsV = Vector(0,8,-3)
SWEP.ofsA = Angle(-90,-90,90)

SWEP.modeValuesdef = {
	[1] = {1, true},
}
SWEP.ShouldDeleteOnFullUse = false

SWEP.showstats = true


function SWEP:Think()
	local owner = self:GetOwner()
	if not IsValid(owner) then return end
	if not owner:KeyDown(IN_ATTACK) then
		self:SetHolding(math.max(self:GetHolding() - 4, 0))
	end
	
	-- Update model scale based on remaining amount (use networked value on client)
	local remaining = SERVER and self.modeValues[1] or self:GetRemainingAmount()
	if self.modeValuesdef and self.modeValuesdef[1] and self.modeValuesdef[1][1] then
		self.ModelScale = math.Clamp(remaining / (self.modeValuesdef[1][1] * 0.8), 0.5, 1)
	else
		self.ModelScale = self.ModelScale or 1
	end

end

function SWEP:Animation()
	local hold = self:GetHolding()
    self:BoneSet("r_upperarm", vector_origin, Angle(0, -hold + (100 * (hold / 100)), 0))
    self:BoneSet("r_forearm", vector_origin, Angle(-hold / 6, -hold * 2, -15))
end

sound.Add( {
	name = "pshiksnd",
	channel = CHAN_AUTO,
	volume = 0.02,
	level = 65,
	pitch = {5555, 5555},
	sound = "snd_jack_sss.ogg",
} )

function SWEP:Deploy()
	return true
end

function SWEP:Holster()
	self:SetHealingOther(false)
	self.setlh = true
	self.healing = false
	self.callback = nil
	hook.Remove("Think", "AnimCallback" .. self:EntIndex())
	self._injectStartTime = nil
	self._slowed = false
	self._animStarted = false
	return true
end

function SWEP:OwnerChanged()
	local owner = self:GetOwner()
	if IsValid(owner) and owner:IsNPC() then
		self:SpawnGarbage()
		self:NPCHeal(owner, 0.3, "snd_jack_hmcd_needleprick.ogg")
	end
end

function SWEP:SetHandPos(noset)
end

function SWEP:PostSetHandPos()
end

if CLIENT then
	local colWhite = Color(255, 255, 255, 255)
	local colGray = Color(200, 200, 200, 200)
	local lerpthing = 1
	local colBrown = Color(40,40,40)
	SWEP.showstats = true
	local vector_one = Vector(1,1,1)
	function SWEP:DrawHUD()
		local owner = self:GetOwner()
		if !owner:IsPlayer() then return end
		if GetViewEntity() ~= owner then return end
		if owner:InVehicle() then return end
		local Tr = hg.eyeTrace(owner)
		if !Tr then return end
		local Size = math.max(math.min(1 - Tr.Fraction, 0.5), 0.1)
		local x, y = Tr.HitPos:ToScreen().x, Tr.HitPos:ToScreen().y
		if Tr.Hit then
			lerpthing = Lerp(0.1, lerpthing, 1)
			colWhite.a = 255 * Size
			surface.SetDrawColor(colGray)
			draw.NoTexture()
			surface.SetDrawColor(colWhite)
			draw.NoTexture()
			surface.DrawRect(x - 25 * lerpthing, y - 2.5, 50 * lerpthing, 5)
			surface.DrawRect(x - 2.5, y - 25 * lerpthing, 5, 50 * lerpthing)
		end
		self:DrawWorldModel2(true)
		if self.showstats and self.modeValues and istable(self.modeValues) then
			render.PushFilterMag( TEXFILTER.LINEAR )
			render.PushFilterMin( TEXFILTER.LINEAR )
			local m = Matrix()
			m:Translate( Vector(  ScrW() / 2-ScreenScale(60), ScrH() / 2 + ScreenScaleH(125), 0 ) )
			m:Scale( vector_one * 0.5 )

			cam.PushModelMatrix( m, true )
				local dose = self:GetDose() or 0
				local maxDose = self.modeValuesdef and self.modeValuesdef[1] and self.modeValuesdef[1][1] or 1
				local val = math.Round(dose / maxDose * 100)
				local x,y = 0, ScrH() / 20
				local reveal = 1
				colBrown.a = reveal * 185
				draw.RoundedBox(2,x,y,x + ScreenScale(210) + ScrW() / 10,ScrH() / 25,colBrown)
				surface.SetFont("ZCity_Small")
				surface.SetTextPos(x,y)
				surface.SetTextColor(255,255,255,255 * reveal)
				local txt = string.NiceName(tostring(self.modeNames[1]))
				local w, h = surface.GetTextSize(txt)
				colBrown.a = reveal * 255
				draw.SimpleTextOutlined(txt, "ZCity_Small", x, y, Color(255,50,50, 255 * reveal), TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP, 1.5, colBrown)

				surface.SetDrawColor(0,100,0,255 * reveal)
				surface.DrawRect(x + ScreenScale(210),y,ScrW() / 10 * val / 100,ScrH() / 25)
				surface.SetDrawColor(0,0,0,255 * reveal)
				surface.DrawOutlinedRect(x + ScreenScale(210),y,ScrW() / 10,ScrH() / 25, 4)
			cam.PopModelMatrix()

			render.PopFilterMag()
			render.PopFilterMin()
		end
	end
end

if SERVER then
	function SWEP:Heal(ent, mode)
		if ent:IsNPC() then
			self:SpawnGarbage()
			self:NPCHeal(ent, 0.3, "snd_jack_hmcd_needleprick.ogg")
		end

		local org = ent.organism
		if not org then return end

		if self.modeValues[1] <= 0 then return end

		local owner = self:GetOwner()
		if ent == hg.GetCurrentCharacter(owner) then
			self:SetHolding(math.min(self:GetHolding() + 4, 100))

			if self:GetHolding() < 100 then return end
		end

		local entOwner = IsValid(owner.FakeRagdoll) and owner.FakeRagdoll or owner

		local lacedAmount = self.HG_FentanylLacedAmount or 0
		if lacedAmount > 0 then
			org.analgesiaAdd = math.min((org.analgesiaAdd or 0) + lacedAmount, 25)
			self.HG_FentanylLacedAmount = nil
		end
		local injected = math.min(FrameTime() * 0.5, self.modeValues[1])
		org.analgesiaAdd = math.min(org.analgesiaAdd + injected, 4)
		self.modeValues[1] = math.max(self.modeValues[1] - injected, 0)

		owner.injectedinto = owner.injectedinto or {}
		owner.injectedinto[org.owner] = owner.injectedinto[org.owner] or 0
		owner.injectedinto[org.owner] = owner.injectedinto[org.owner] + injected

		if owner.injectedinto[org.owner] > 1 and injected > 0 then
			local dmgInfo = DamageInfo()
			dmgInfo:SetAttacker(owner)
			hook.Run("HomigradDamage", org.owner, dmgInfo, HITGROUP_RIGHTARM, hg.GetCurrentCharacter(org.owner), injected * (zb and zb.MaximumHarm or 1))
		end

		if self.poisoned2 then
			org.poison4 = CurTime()

			self.poisoned2 = nil
		end

		-- Sync remaining amount to client
		self:SetRemainingAmount(self.modeValues[1])
		
		if self.modeValues[1] != 0 then
			entOwner:EmitSound("pshiksnd")
		else
			-- No deletion - syringe stays even when empty
			-- owner:SelectWeapon("weapon_hands_sh")
			-- self:Remove()
		end
	end
end
