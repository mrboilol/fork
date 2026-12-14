if SERVER then AddCSLuaFile() end
SWEP.Base = "weapon_bandage_sh"
SWEP.PrintName = "Fentanyl"
SWEP.Instructions = "Fentanyl is a highly potent synthetic piperidine opioid primarily used as an analgesic. Fentanyl dose must be strictly observed, as it can quickly lead to opiate overdose. Label says that ~20% is a maximum daily dose. RMB to inject into someone else. Press R while looking at dropped food, painkillers, or morphine to lace it with half the tube."
SWEP.Category = "ZCity Medicine"
SWEP.Spawnable = true
SWEP.Primary.Wait = 1
SWEP.Primary.Next = 0
SWEP.HoldType = "normal"
SWEP.ViewModel = ""
SWEP.WorldModel = "models/morphine_syrette/morphine.mdl"
if CLIENT then
	SWEP.WepSelectIcon = Material("fentanyl.png")
	SWEP.IconOverride = "entities/weapon_fentanyl_injector.png"
	SWEP.BounceWeaponIcon = false
end
SWEP.AutoSwitchTo = false
SWEP.AutoSwitchFrom = false
SWEP.Slot = 5
SWEP.SlotPos = 1
SWEP.WorkWithFake = true
SWEP.offsetVec = Vector(4.3, -1, -1)
SWEP.offsetAng = Angle(0, 0, -90)
SWEP.modeNames = {
	[1] = "analgesic"
}

SWEP.BandageTPIK = false
SWEP.supportTPIK = true
SWEP.isTPIKBase = true
SWEP.WorldModelReal = SWEP.WorldModel
SWEP.WorldModel = "models/zcity/medical/injector_field.mdl"
SWEP.HideMeshBones = {}

SWEP.UseSpeed = 3
SWEP.CallbackTimeAdjust = 0.5
SWEP.AnalgesiaPerDose = 6
SWEP.MaxAnalgesia = 6

SWEP.AnimList = {
	["deploy"] = { "deploy", 0.5, false },
	["use"] = { "use", 3, true },
	["idle"] = { "idle", 5, true }
}

SWEP.TimedSoundsSelf = {
	{"weapons/universal/uni_crawl_l_02.wav", 0.3},
	{"snd_jack_hmcd_needleprick.wav", 0.8},
	{"cof/weapons/syringe/syringe_insert.wav", 1.0},
}

SWEP.TimedSoundsOther = {
	{"cof/weapons/syringe/syringe_insert.wav", 0.5},
}

SWEP.modeValuesdef = {
	[1] = {1, true},
}
SWEP.ShouldDeleteOnFullUse = false

SWEP.showstats = true

SWEP.HoldType = "slam"


sound.Add({
	name = "pshiksnd",
	channel = CHAN_AUTO,
	volume = 0.02,
	level = 65,
	pitch = {5555, 5555},
	sound = "snd_jack_sss.wav",
})

function SWEP:CanPrimaryAttack()
	return true
end

function SWEP:SetupDataTables()
	self:NetworkVar("Float", 0, "Holding")
	self:NetworkVar("Float", 1, "RemainingAmount")
	self:NetworkVar("Float", 2, "Dose")
	self:NetworkVar("Bool", 0, "HealingOther")
end

function SWEP:InitializeAdd()
	self:SetHold(self.HoldType)
	self:SetDose(1)
	self:SetRemainingAmount(1)
	self.modeValues = {
		[1] = 1
	}
	self.ModelScale = 1
end

function SWEP:Deploy()
	return true
end

function SWEP:Holster()
	self._deploySndPlayed = false
	self:SetHealingOther(false)
	self.setlh = true
	self.healing = false
	self.callback = nil
	hook.Remove("Think", "AnimCallback" .. self:EntIndex())
	self._wasInUse = false
	self._injectStartTime = nil
	self._slowed = false
	self._animStarted = false
	return true
end

function SWEP:Think()
	if not self:GetOwner():KeyDown(IN_ATTACK) then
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

function SWEP:Reload()
	if not SERVER or not self:GetOwner():KeyPressed(IN_RELOAD) then return end
	if not self.modeValues or (self.modeValues[1] or 0) < 0.5 then return end

	local owner = self:GetOwner()
	local trace = owner:GetEyeTrace()
	local target = trace.Entity
	if not IsValid(target) or target:GetPos():DistToSqr(owner:GetPos()) > 14400 then return end

	local validTargets = {
		weapon_bigconsumable = true,
		weapon_smallconsumable = true,
		weapon_painkillers = true,
		weapon_morphine = true,
	}
	if not validTargets[target:GetClass()] or (target.HG_FentanylLacedAmount or 0) > 0 then return end

	self.modeValues[1] = math.max(self.modeValues[1] - 0.5, 0)
	self:SetRemainingAmount(self.modeValues[1])
	target.HG_FentanylLacedAmount = 3
	owner:EmitSound("pshiksnd", 60, math.random(95, 105))
	owner:ChatPrint("You laced the item with fentanyl.")
end
function SWEP:Animation()
	local hold = self:GetHolding()
    self:BoneSet("r_upperarm", vector_origin, Angle(0, -hold + (100 * (hold / 100)), 0))
    self:BoneSet("r_forearm", vector_origin, Angle(-hold / 6, -hold * 2, -15))
end

function SWEP:OwnerChanged()
	local owner = self:GetOwner()
	if IsValid(owner) and owner:IsNPC() then
		self:SpawnGarbage()
		self:NPCHeal(owner, 0.4, "snd_jack_hmcd_needleprick.ogg")
	end

	local base = weapons.GetStored("weapon_bandage_sh")
	if base and base.OwnerChanged then base.OwnerChanged(self) end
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
end
