AddCSLuaFile()
--
function SWEP:ResetTransientAimState()
	self.EyeSpray = Angle(0, 0, 0)
	self.EyeSprayVel = Angle(0, 0, 0)
	self.sprayAngles = Angle(0, 0, 0)
	self.SprayI = 0
	self.LastRecoilDirection = Angle(0, 0, 0)
	self.ShotMuzzleWobble = Angle(0, 0, 0)
	self.ShotMuzzleOffset = Vector(0, 0, 0)
	self.ShotMuzzleWobbleVelocity = Angle(0, 0, 0)
	self.ShotMuzzlePerceived = Angle(0, 0, 0)
	self.ShotMuzzlePerceivedVelocity = Angle(0, 0, 0)
	self.ShotMuzzleOffsetVelocity = Vector(0, 0, 0)
	self.recoilShotIndex = 0
	self.shotRecoveryScale = 1
	self.inertialAim = nil
	self.inertialAimVelocity = Angle(0, 0, 0)
	self.weaponReadiness = nil
	self.recoilAimPenalty = 0
	self.recoilTail = 0
	self.aimHoldTime = 0
	self.cache_trace = nil
	self:SetLastShootTime(0)
end

function SWEP:Initialize_Spray()
	self:ResetTransientAimState()
	self.dmgStack = 0
	self.dmgStack2 = 0
end

SWEP.SpreadMulZoom = 1.5
SWEP.SpreadMul = 2
SWEP.CrouchMul = 0.75
SWEP.Spray = {}
for i = 1, 150 do
	SWEP.Spray[i] = Angle(-0.02 - math.cos(i) * 0.01, math.cos(i * i) * 0.01, 0)
end

SWEP.SprayRand = {Angle(0, 0, 0), Angle(0, 0, 0)}
SWEP.addSprayMul = 1

SWEP.RecoilMul = 0.8
SWEP.ScreenRecoilMul = 0.7
SWEP.WeaponRecoilMul = 1.45

function SWEP:GetPrimaryMul()
	local owner = self:GetOwner()
	local caliberMul, weightMul = self:GetRecoilImpulseFactors()
	local mul = math.Clamp(caliberMul * weightMul * 0.48, 0.16, 2.4) * (self:IsOwnerCrouching(owner) and self.CrouchMul or 1)
	self:ApplyForce(mul)
	local experienceMul = self.GetWeaponExperienceMul and self:GetWeaponExperienceMul(owner) or 1
	mul = (mul or 0) * (owner.organism and owner.organism.recoilmul or 1) * experienceMul
	mul = mul * Lerp(hg.GetLimbFatigue(owner.organism, "arms"), 1, 1.5)
	return mul
end

SWEP.sprayAngles = Angle(0,0,0)

SWEP.weaponSway = Angle(0,0,0)

local hg_coolcamera = ConVarExists("hg_coolcamera") and GetConVar("hg_coolcamera") or CreateConVar("hg_coolcamera", 0, FCVAR_ARCHIVE + FCVAR_REPLICATED, "Cool camera movement", 0, 1)

local function rollOneHandRecoilInjury(self, owner, org, arm)
	local caliberMul, weightMul = self:GetRecoilImpulseFactors()
	local load = caliberMul * math.sqrt(weightMul) - 1.3
	if load <= 0 then return end

	local trained = self.HasFirearmTraining and self:HasFirearmTraining(owner)
	local proficiency = self.GetFirearmProficiency and self:GetFirearmProficiency(owner) or 0
	local skillMul = trained and 0.45 or Lerp(proficiency, 1.25, 0.7)
	local armMul = 2 - math.Clamp(hg.GetArmEffectiveness and hg.GetArmEffectiveness(owner, arm) or 1, 0, 1)
	local risk = load * skillMul * armMul * (self.OneHandRecoilRiskMul or 1)

	if math.Rand(0, 1) < math.min(risk * 0.04, 0.18) then
		local hurt = math.random() < 0.6 and hg.TryDislocateLimb and hg.TryDislocateLimb(org, arm, "down", 1.2 + load * 0.4)
		if not hurt and hg.FractureArmSegment then hurt = hg.FractureArmSegment(org, arm, "down", 0.6 + load * 0.3) end
		if hurt then
			if hg.drop then hg.drop(owner, self, nil, -120, true) end
			return
		end
	end

	if hg.drop and math.Rand(0, 1) < math.min(risk * 0.11, 0.4) then
		hg.drop(owner, self, nil, -120, true)
	end
end

function SWEP:PrimarySpread()
	self.Primary.Force2 = (hg.ammotypeshuy[self.Primary.Ammo] and hg.ammotypeshuy[self.Primary.Ammo].BulletSettings and hg.ammotypeshuy[self.Primary.Ammo].BulletSettings.Force) or self.Primary.Force
	self:SetLastShootTime(CurTime())
	self.lastShoot = RealTime()--SysTime()
	
	local owner = self:GetOwner()

	if not IsValid(owner) then return end

	local mul = self:GetPrimaryMul()
	self.SprayI = self.SprayI + 1
	self.dmgStack = self.dmgStack + self.Primary.Damage
	self.dmgStack2 = math.min(self.dmgStack2 + 0.2, 60)
	local sprayI = self.SprayI
	if not self.norecoil then
		local _, _, _, _, _, disturbance = self:GetRecoilImpulseFactors()
		local supportMul = self:GetRecoilSupportMul()
		local handlingMul = self:GetArmHealthHandlingMul()
		local stanceMul = self:GetPostureStabilityMul(self:IsZoom())
		local experienceMul = self.GetWeaponExperienceMul and self:GetWeaponExperienceMul(owner) or 1
		local attachmentMul = self:GetAttachmentRecoilMul()
		local restMul = self:IsResting() and 0.3 or 1
		local recoveryImpulse = math.Clamp(disturbance * supportMul * math.sqrt(handlingMul) * stanceMul * experienceMul * attachmentMul * restMul, 0.1, 7)
		self.recoilAimPenalty = math.Clamp((self.recoilAimPenalty or 0) + recoveryImpulse * 0.22, 0, 6)
		self.weaponReadiness = math.min(self.weaponReadiness or 1, 1 - math.Clamp(recoveryImpulse * 0.055, 0.02, 0.48))
		self.weaponStability = 0
		self.recoilTail = 0.5
	end
	
	if SERVER then
		if owner:IsNPC() then return end
		local org = owner.organism
		if org then
			local support = self.GetHandSupportState and self:GetHandSupportState(owner) or {}
			local firingArm = support.firingArm or "rarm"
			local effectiveness = hg.GetArmEffectiveness and hg.GetArmEffectiveness(owner, firingArm) or 1
			local recoilForce = self.Primary.Force
			if self.GetRecoilImpulseFactors then
				local _, _, resolvedForce = self:GetRecoilImpulseFactors()
				recoilForce = resolvedForce
			end
			local injuryPain = math.max(0, 1 - effectiveness) * math.Clamp((recoilForce or self.Primary.Force or 30) / 15, 0.5, 6)
			local fractured = (org[firingArm] or 0) >= 1
			local dislocated = org[firingArm .. "dislocation"] or org[firingArm .. "dislocated"]
			if dislocated then injuryPain = injuryPain * 0.42 end
			if fractured then injuryPain = injuryPain * 1.25 end
			if support.oneHanded and not self.IgnoreOneArmPenalties then injuryPain = injuryPain + math.max((recoilForce or 0) - 25, 0) * 0.035 end
			if support.wantsTwoHands and not self.IgnoreOneArmPenalties then
				local braceArm = firingArm == "larm" and "rarm" or "larm"
				if (org[braceArm] or 0) >= 1 and not (braceArm == "larm" and org.larmamputated) then injuryPain = injuryPain + 0.9 end
			end
			org.painadd = (org.painadd or 0) + injuryPain
			if support.oneHanded and not self.IgnoreOneArmPenalties and owner:IsPlayer() then
				rollOneHandRecoilInjury(self, owner, org, firingArm)
			end
		end
	end

	if not self.norecoil then
		local caliberMul, weightMul = self:GetRecoilImpulseFactors()
		local supportMul = self:GetRecoilSupportMul()
		local handlingMul = self:GetArmHealthHandlingMul()
		local stanceMul = self:GetPostureStabilityMul(self:IsZoom())
		local cantedHold = not self:IsZoom() and (owner.posture == 7 or owner.posture == 9)
		local cantedDirection = owner.posture == 7 and -1 or 1
		local longGun = not self:IsPistolHoldType() and not self.PistolKinda
		local restMul = self:IsResting() and 0.35 or 1
		local recoilImpulse = math.Clamp(caliberMul * weightMul * supportMul * handlingMul * stanceMul * (0.78 + math.min(sprayI / 11, 0.82)) * restMul * (self.WeaponRecoilMul or 1) * self:GetAttachmentRecoilMul() * 1.3, 0.18, 7)
		self.shotRecoveryScale = math.Clamp(0.75 + recoilImpulse * (longGun and not cantedHold and 0.375 or 0.25), 0.8, 2.5)
		local lateralImpulse = recoilImpulse * math.Clamp(self.addSprayMul or 1, 0.08, 2.5)
		self.recoilShotIndex = (self.recoilShotIndex or 0) + 1
		if sprayI <= 1 or not self.recoilBurstSalt then
			self.recoilBurstSalt = math.floor(CurTime() * 997) % 65536 + self:EntIndex() * 131
			self.recoilWalk = util.SharedRandom("hg_recoil_walk_start", -0.6, 0.6, self.recoilBurstSalt)
		end
		local seed = self.recoilShotIndex * 43 + self.recoilBurstSalt
		local roll = util.SharedRandom("hg_recoil_impulse_roll", -1, 1, seed + 991)
		local walkStep = util.SharedRandom("hg_recoil_walk", -1, 1, seed + 313)
		self.recoilWalk = math.Clamp((self.recoilWalk or 0) * 0.7 + walkStep * 0.55, -1, 1)
		local side = math.Clamp(self.recoilWalk + util.SharedRandom("hg_recoil_impulse_side", -0.45, 0.45, seed), -1.3, 1.3)
		local climb = util.SharedRandom("hg_recoil_impulse_climb", 0.75, 1.2, seed + 577)
		local kick = util.SharedRandom("hg_recoil_impulse_kick", 0.8, 1.35, seed + 211)
		local wobbleVelocity = self.ShotMuzzleWobbleVelocity or Angle(0, 0, 0)
		local offsetVelocity = self.ShotMuzzleOffsetVelocity or Vector(0, 0, 0)

		if cantedHold then
			wobbleVelocity[1] = wobbleVelocity[1] - recoilImpulse * 8
			wobbleVelocity[2] = wobbleVelocity[2] - lateralImpulse * (29 + math.abs(side) * 7) * cantedDirection
			wobbleVelocity[3] = wobbleVelocity[3] - lateralImpulse * (5 + math.abs(roll) * 4)
			offsetVelocity[1] = offsetVelocity[1] - recoilImpulse * 10
			offsetVelocity[2] = offsetVelocity[2] + recoilImpulse * 4
			offsetVelocity[3] = offsetVelocity[3] + lateralImpulse * 6 * cantedDirection
		else
			wobbleVelocity[1] = wobbleVelocity[1] - recoilImpulse * (longGun and 78 or 32) * climb
			wobbleVelocity[2] = wobbleVelocity[2] + side * lateralImpulse * 19
			wobbleVelocity[3] = wobbleVelocity[3] + (roll * 0.6 + side * 0.4) * lateralImpulse * 5
			offsetVelocity[1] = offsetVelocity[1] - recoilImpulse * (longGun and 26 or 20) * kick
			offsetVelocity[2] = offsetVelocity[2] + side * lateralImpulse * 4
			offsetVelocity[3] = offsetVelocity[3] + recoilImpulse * 5 * climb
		end

		self.ShotMuzzleWobbleVelocity = wobbleVelocity
		self.ShotMuzzleOffsetVelocity = offsetVelocity
	end

	if CLIENT and (owner == LocalPlayer() or (not LocalPlayer():Alive() and owner == LocalPlayer():GetNWEntity("spect"))) and !self.norecoil then
		local organism = owner.organism or {}
		local caliberMul, weightMul = 1, 1
		if self.GetRecoilImpulseFactors then
			caliberMul, weightMul = self:GetRecoilImpulseFactors()
		end
		local supportMul = self.GetRecoilSupportMul and self:GetRecoilSupportMul() or 1
		local handlingMul = self.GetArmHealthHandlingMul and self:GetArmHealthHandlingMul() or 1
		local experienceMul = self.GetWeaponExperienceMul and self:GetWeaponExperienceMul(owner) or 1
		local stanceMul = self.GetPostureStabilityMul and self:GetPostureStabilityMul(self:IsZoom()) or 1
		local combat = hg.GetCombatCondition and hg.GetCombatCondition(owner) or nil
		local combatAimMul = combat and combat.aim or 1
		local cantedHold = not self:IsZoom() and (owner.posture == 7 or owner.posture == 9)
		local cantedDirection = owner.posture == 7 and -1 or 1
		local longGun = not self:IsPistolHoldType() and not self.PistolKinda
		local force = math.Clamp(caliberMul * weightMul * supportMul * handlingMul * experienceMul * stanceMul * (0.75 + math.min(sprayI / 10, 0.75)) * 1.18, 0.18, 5.5)
		if longGun and not cantedHold then force = force * 1.4 end
		local panicRecoilMul = combat and combat.recoil or 1
		force = force * panicRecoilMul * combatAimMul
		mul = mul * math.Clamp(supportMul * handlingMul, 0.65, 3.75)
		mul = mul * self.RecoilMul
		mul = mul * panicRecoilMul * combatAimMul
		local screenRecoilMul = self.ScreenRecoilMul or 1
		mul = mul * (self:IsOwnerCrouching(owner) and 0.75 or 1)
		--mul = mul * (hg.IsOnGround(hg.GetCurrentCharacter(owner)) and 1 or 5)
		mul = mul * (self:IsResting() and 0.1 or 1)

		local firstShotMul = sprayI == 1 and 0.45 or sprayI == 2 and 0.7 or 1
		local angRand = AngleRand(0.03, 0.05) * firstShotMul
		angRand[1] = -math.abs(angRand[1])
		angRand[2] = (math.random(2) == 1 and 1 or -1) * angRand[2]
		angRand[3] = 0
		local spray

		if sprayI < 3 then
			spray = angRand
		else
			spray = Angle(-math.Rand(0.025, 0.055), math.Rand(-0.065, 0.065), 0) * math.Clamp(sprayI / 4, 0.5, 1.25)
		end
		
		local angranda = AngleRand(self.SprayRand[1], self.SprayRand[2])
		angranda[3] = 0
		spray = spray + angranda * self.addSprayMul * mul * (self.randmul or 1)

		local angrand2
		if cantedHold then
			angrand2 = Angle(math.Rand(-force * 0.12, force * 0.05), -math.Rand(force * 0.85, force * 1.25) * cantedDirection, -math.Rand(force * 0.12, force * 0.35))
		else
			local downwardKick = util.SharedRandom("hg_recoil_downward", 0, 1, (self.recoilShotIndex or 0) * 79) < 0.025
			local pitch = downwardKick
				and math.Rand(force * 0.06, force * 0.18)
				or -math.Rand(force * 1.0, force * 1.45)
			angrand2 = Angle(pitch, math.Rand(-force * 0.12, force * 0.12), math.Rand(-force * 0.05, force * 0.05))
		end
		self.LastRecoilDirection = Angle(angrand2[1] / math.max(force, 0.001), angrand2[2] / math.max(force, 0.001), angrand2[3] / math.max(force, 0.001))
		
		local angrand3 = -(-angrand2)
		angrand3[3] = 0
		if not self.SprayRandOnly then
			if not cantedHold then
				if angrand2[1] < 0 then
					angrand2[1] = math.Clamp(angrand2[1], -10, -force / 1.5)
				end
				angrand2[2] = math.Clamp(angrand2[2], -1, 1)
				angrand2[3] = -angrand2[2]
			end
			mul = mul * self:GetAttachmentRecoilMul()
			spray = spray + angRand * 2 * (self.randmul or 1)
		end

		local prank3 = math.Rand(-self.Primary.Force2,self.Primary.Force2) / (self.Primary.Force2 != 0 and self.Primary.Force2 or 1) * 2
		local angleprikol = Angle(0,0,prank3)

		//ViewPunch2(angleprikol)

		local eyeang = owner:EyeAngles()
		local sprayAng = (spray * (self:IsResting() and 0.1 or 1) * 8 + angrand3 * self.addSprayMul) * (eyeang.z == 180 and -1 or 1)
		sprayAng[3] = 0

		sprayAng:RotateAroundAxis(angle_zero:Forward(), eyeang.roll)
		sprayAng.roll = 0

		owner:SetEyeAngles(eyeang + sprayAng * (organism.recoilmul or 1) * Lerp(hg.GetLimbFatigue(organism, "arms"), 1, 1.5) * experienceMul * (owner.posture == 1 and not self:IsZoom() and 0.1 or 1) * 0.18 * screenRecoilMul)
		
		local max_clip1 = self:GetMaxClip1()
		
		if(max_clip1 == 0)then
			max_clip1 = 1
		end
		
		local sprayvel = spray * mul * math.max(sprayI / max_clip1, 0.5) * self.addSprayMul * (self.cameraShakeMul or 1) * 10 * 1.2//(self.Primary.Automatic and 1 or 1)
		
		--self.weaponSway = self.weaponSway + sprayvel

		self.sprayAngles[3] = self.sprayAngles[3] + math.Clamp(caliberMul * weightMul, 0.25, 4) * self.addSprayMul * (self.cameraShakeMul or 1) * ((((self.NumBullet or 1) - 1) / 2) + 1) * (((self.podkid or 1) - 1) / 3 + 1) / 40

		if self.Primary.Automatic and sprayI > 1 then
			ViewPunch2(Angle(0, 0, angrand2[2] * 0.6 * math.min(sprayI / math.max(max_clip1, 1), 1) * (self.cameraShakeMul or 1) * screenRecoilMul))
		end

		self:ApplyEyeSprayVel(sprayvel * 1)
		--self:AnimApply_RecoilCameraZoom()
	end
end

function SWEP:ApplyForce(mul)
	//mul = mul * self.Primary.Damage / 60 * (self.NumBullet or 1)
	local ply = self:GetOwner()

	if IsValid(ply.FakeRagdoll) then
		if SERVER then
			local ent = ply.FakeRagdoll
			local phys = ent:GetPhysicsObjectNum(ent:TranslateBoneToPhysBone(ent:LookupBone("ValveBiped.Bip01_R_Hand")))
			local tr, pos, ang = self:GetTrace(nil, nil, nil, true)
			local dir = ang:Forward()
			local caliberMul, weightMul = self:GetRecoilImpulseFactors()
			local feltRecoilForce = math.Clamp(caliberMul * weightMul * 35, 8, 90)
			phys:ApplyForceCenter(-dir * feltRecoilForce * 5)
		end

		return true
	end
end

--if CLIENT then
local angZero = Angle(0, 0, 0)
function SWEP:ApplyEyeSprayVel(value)
	self.EyeSprayVel = self.EyeSprayVel + value * 0.2
	self:ApplyEyeSpray(self.EyeSprayVel)
	--self.AdditionalAng = self.AdditionalAng + Angle(-math.Rand(self.EyeSprayVel[1] * 1 ,self.EyeSprayVel[1] * 2),math.Rand(self.EyeSprayVel[2] * 2 ,self.EyeSprayVel[2] * 5),-self.EyeSprayVel[2] * 10)
	--self.AdditionalPos[1] = self.AdditionalPos[1] + self.EyeSprayVel[1] * 15
end

function SWEP:Step_SprayVel(dtime)
	self.EyeSprayVel = self.EyeSprayVel or Angle(0, 0, 0)
	self.EyeSprayVel = self.EyeSprayVel - self.EyeSprayVel * hg.lerpFrameTime2(0.95,dtime)--self.EyeSpray * 0.04
	self:ApplyEyeSpray(self.EyeSprayVel)
end

function SWEP:ApplyEyeSpray(value)
	if CLIENT and self:GetOwner() ~= LocalPlayer() then return end
	self.EyeSpray = self.EyeSpray + value * 0.2 * (FrameTime() / engine.TickInterval())
end

function SWEP:Step_Spray(time,dtime)
	if self.Primary.Next + 0.22 < time then self.SprayI = 0 end
	
	if SERVER then return end

	local eyeSpray = self.EyeSpray
	local owner = self:GetOwner()
	local eyeang = owner:EyeAngles()

	owner:SetEyeAngles(eyeang + (eyeSpray * (eyeang.z == 180 and -1 or 1)))
	eyeSpray:Set(LerpAngle(hg.lerpFrameTime2(0.1,dtime), eyeSpray, angZero))
end

--[[else
	function SWEP:ApplyEyeSpray(value) end
	function SWEP:ApplyEyeSprayVel(value) end
end--]]
SWEP.ZoomFOV = 20
function SWEP:AdjustMouseSensitivity()
	--return self:IsZoom() and self:HasAttachment("sight") and (math.min(self.ZoomFOV / 10, 0.5) or 0.5) or 1
end
