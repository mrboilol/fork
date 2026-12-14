if SERVER then AddCSLuaFile() end



SWEP.Base = "weapon_base"
local function RagdollOwner(ent)
	return hg.RagdollOwner(ent)
end

local function addHandsGestureSafe(owner, sequenceName)
	if not IsValid(owner) then return end

	local seqID = owner:LookupSequence(sequenceName)
	if not isnumber(seqID) or seqID < 0 or seqID >= owner:GetSequenceCount() then return end

	owner:AddVCDSequenceToGestureSlot(GESTURE_SLOT_ATTACK_AND_RELOAD, seqID, 0, true)
end

SWEP.Category = "ZCity Other"
SWEP.Instructions = "LMB - raise fists\nRELOAD - lower fists\n\nIn the raised state:\nLMB - strike\nE+LMB - heavy punch\nE+RMB - shove (also while sprinting)\nRMB - block\n\nIn the lowered state: RMB - raise the object, RMB+R - check the pulse (when used on someone's head or hand)\n\nWhen holding the object: RELOAD - fix the object in air, E - spin the object in the air."
SWEP.Spawnable = true
SWEP.AdminOnly = false
SWEP.HoldType = "normal"
SWEP.ViewModel = ""
SWEP.WorldModel = "models/weapons/c_arms.mdl"
SWEP.UseHands = true
SWEP.AttackSlowDown = .5
SWEP.SwingCooldown = 0.75
SWEP.SwingGateTime = 0.28
SWEP.AttackTime = 0.10
local LIGHT_PUNCH_STAMINA_COST = 9
local HEAVY_PUNCH_STAMINA_COST = 17
local MELEE_IMPACT_DAMAGE_MULT = 1.22
local CHARGE_HOLD_TIME = 0.12
local SHOVE_ANIM_TIME = 0.7
local SHOVE_COOLDOWN_PRIMARY = 1
local SHOVE_COOLDOWN_SECONDARY = 1.25
local SHOVE_RANGE = 50
local SHOVE_FORCE = 230
local SHOVE_RAGDOLL_CHANCE = 6
local SHOVE_STUMBLE_CHANCE = 1
SWEP.SwingBackDuration = 1
SWEP.JabAnimTime = 1
SWEP.Primary.ClipSize = -1
SWEP.Primary.DefaultClip = -1
SWEP.Primary.Automatic = true
SWEP.Primary.Ammo = "none"
SWEP.Secondary.ClipSize = -1
SWEP.Secondary.DefaultClip = -1
SWEP.Secondary.Automatic = false
SWEP.Secondary.Ammo = "none"
SWEP.ReachDistance = 40
SWEP.HomicideSWEP = true
SWEP.NoDrop = true
SWEP.ShockMultiplier = 1
SWEP.PainMultiplier = 1
SWEP.BreakBoneMul = 0.33
SWEP.Penetration = 1
SWEP.DamageMul = 1

local function GetCombatStrengthMul(ply)
	if not IsValid(ply) then return 1 end

	local mul = (ply.MeleeDamageMul or 1) * (hg.GetSubRolePerk and hg.GetSubRolePerk(ply, "MeleeDamageMul", 1) or 1) * (ply.GetTraitMultiplier and ply:GetTraitMultiplier("melee_damage", 1) or 1)
	local org = ply.organism
	if ply:IsBerserk() and org then
		mul = mul * (1 + (org.berserk or 0) * 5)
	end
	local combat = hg.GetCombatCondition and hg.GetCombatCondition(ply) or nil
	if combat then mul = mul * combat.power end

	return math.max(mul, 0)
end

local function GetThrowStrengthMul(ply)
	local mul = GetCombatStrengthMul(ply)
	local org = IsValid(ply) and ply.organism
	if org and (org.fury13 or 0) > 0 then
		mul = math.min(mul, 2)
	end
	return mul * hg.GetThrowArmMultiplier(ply)
end

local function ProtectThrownRagdoll(ent)
	if not IsValid(ent) then return end

	local expires = CurTime() + 1.25
	ent.hgThrowImpulseUntil = expires

	local owner = ent:IsPlayer() and ent or ent:IsRagdoll() and hg.RagdollOwner(ent)
	if IsValid(owner) then owner.hgThrowImpulseUntil = expires end
end
SWEP.animtime = 0

SWEP.BlockTier = 1
SWEP.MeleeMaterial = "none"
SWEP.BlockImpactSound = nil

SWEP.lefthandmodel = "models/weapons/gleb/w_firematch.mdl"
SWEP.offsetVec2 = Vector(4,-1.2,1)
SWEP.offsetAng2 = Angle(10,0,90)
SWEP.ModelScale2 = 1.5

SWEP.blockinganim = 0

local clawClasses = {
	["furry"] = 0.5,
	["headcrabzombie"] = 1.5
}

local zombieHandsClasses = {
	["headcrabzombie"] = true
}

local function IsZombieHandsClass(className)
	return zombieHandsClasses[className] == true
end

local function qerp(delta, a, b)
	local qdelta = -(delta ^ 2) + (delta * 2)
	qdelta = math.Clamp(qdelta, 0, 1)

	return Lerp(qdelta, a, b)
end

function SWEP:Initialize()
	self:SetNextIdle(CurTime() + 5)
	self:SetNextDown(CurTime() + 5)
	self:SetHoldType(self.HoldType)
	self:SetFists(false)
	self:SetBlocking(false)
end

-- Helper function to get arm damage multiplier for item interaction
-- Returns a multiplier from 1.0 (healthy) to 0.0 (useless)
function SWEP:GetArmDamageMultiplier(limb)
	local owner = self:GetOwner()
	if not IsValid(owner) or not owner:IsPlayer() then return 1.0 end

	if limb then return hg.GetArmEffectiveness(owner, limb, "down") end
	return math.max(hg.GetArmEffectiveness(owner, "rarm", "down"), hg.GetArmEffectiveness(owner, "larm", "down"))
end

function SWEP:CanShove()
	local owner = self:GetOwner()
	if not IsValid(owner) or owner:InVehicle() or not hg.HasUsableArm(owner.organism) then return false end
	if IsZombieHandsClass(owner.PlayerClassName) then return false end

	local sprintShove = owner:KeyDown(IN_SPEED) and owner:KeyDown(IN_USE)
	if (not self:GetFists() and not sprintShove) or self:GetBlocking() or self.Charging then return false end
	if owner:GetNetVar("handcuffed", false) or owner:GetNetVar("ducttaped_hands", false) then return false end
	if (self.ShoveEnd or 0) > CurTime() then return false end
	if (self.SpecialAttackUntil or 0) > CurTime() then return false end

	return self:GetNextPrimaryFire() < CurTime() and self:GetNextSecondaryFire() < CurTime()
end

function SWEP:CanCharge()
	local owner = self:GetOwner()
	if not IsValid(owner) then return false end
	if owner.PlayerClassName == "furry" or IsZombieHandsClass(owner.PlayerClassName) then return false end

	return true
end

function SWEP:ChokeThink(ply, victim, org)
	local coolHands = weapons.GetStored("weapon_hg_coolhands")
	if not coolHands or not coolHands.ChokeThink then return false end

	return coolHands.ChokeThink(self, ply, victim, org)
end

function SWEP:ClearSuperadminGrab()
	local owner = self:GetOwner()
	local victim = self.AdminGrabVictim

	if IsValid(victim) and victim.AdminHandsGrabber == owner then
		victim.AdminHandsGrabber = nil
	end

	if IsValid(owner) and owner.AdminHandsGrabVictim == victim then
		owner.AdminHandsGrabVictim = nil
	end

	self.AdminGrabVictim = nil
	self.AdminGrabRefresh = nil
end

function SWEP:SetSuperadminGrab(victim)
	local owner = self:GetOwner()

	if self.AdminGrabVictim == victim then return end

	self:ClearSuperadminGrab()

	if not IsValid(owner) or not IsValid(victim) then return end

	self.AdminGrabVictim = victim
	self.AdminGrabRefresh = 0
	owner.AdminHandsGrabVictim = victim
	victim.AdminHandsGrabber = owner
end

function SWEP:OnRemove()
	self:StopWoundPressure()
	self:ClearSuperadminGrab()
	--[[if IsValid(self.worldModel) then
		self.worldModel:Remove()
	end--]]
end

if CLIENT then
	local blocking_ang = Angle(-40,0,0)
	local function initializeSequenceState(mdl)
		if not IsValid(mdl) then return end

		mdl.ZCLastSequenceModel = mdl:GetModel()
		mdl.ZCSequenceReadyAt = CurTime() + 0.25
		mdl.ZCAnimAssigned = false

		if mdl.ResetSequenceInfo then
			mdl:ResetSequenceInfo()
		end
	end

	local function normalizeSequenceState(mdl, desiredModel)
		if not IsValid(mdl) then return false end

		if desiredModel and mdl:GetModel() ~= desiredModel then
			mdl:SetModel(desiredModel)
		end

		local currentModel = mdl:GetModel()
		if mdl.ZCLastSequenceModel ~= currentModel then
			mdl.ZCLastSequenceModel = currentModel
			mdl.ZCSequenceReadyAt = CurTime() + 0.1
			mdl.ZCAnimAssigned = false
		end

		if (mdl.ZCSequenceReadyAt or 0) > CurTime() then return false end

		local seqCount = mdl.GetSequenceCount and mdl:GetSequenceCount() or 0
		if seqCount <= 0 then return false end

		local seq = mdl:GetSequence()
		if not isnumber(seq) or seq < 0 or seq >= seqCount then
			mdl.ZCAnimAssigned = false
			return false
		end

		return true
	end

	--[[if IsValid(modelHands) then
		modelHands:Remove()
	end--]]

	function SWEP:GetWM()
		if not IsValid(self.worldModel) then
			self.worldModel = ClientsideModel(self.WorldModel)
			if not IsValid(self.worldModel) then return end

			self.worldModel:SetNoDraw(true)
			initializeSequenceState(self.worldModel)

			local model = self.worldModel
			self:CallOnRemove("remove_hands_worldmodel", function()
				if IsValid(model) then
					model:Remove()
				end
			end)
		end

		self.worldModel:SetNoDraw(true)

		return self.worldModel
	end

	-- Settings...

	function SWEP:DrawWorldModel()
		local owner = self:GetOwner()
		local WorldModel = self:GetWM()
		if not IsValid(WorldModel) then return end

		if IsValid(owner) and clawClasses[owner.PlayerClassName] and WorldModel:GetModel() ~= "models/weapons/salat/anims/furry_fists.mdl" then
			WorldModel:SetModel("models/weapons/salat/anims/furry_fists.mdl")
		end

		if not self:GetFists() then return end

		if not normalizeSequenceState(WorldModel) then return end

		if WorldModel.ZCAnimAssigned then
			if self.animduration and self.animduration > 0 then
				local progress = 1 - (self.animtime - CurTime()) / self.animduration
				WorldModel:SetCycle(math.Clamp(progress, 0, 1))
			else
				WorldModel:SetCycle(1 - math.Clamp(self.animtime - CurTime(),0,1))
			end
		end

		self.blockinganim = qerp(0.05 * FrameTime() / engine.TickInterval(),self.blockinganim,self:GetBlocking() and 1 or 0)

		if (IsValid(owner)) then
			local ang = owner:EyeAngles()
			local posa, aimvec = hg.eye(owner)--hg.eyeTrace(owner)

			local admire_offset = Vector(0, 0, 0)
			local admiring = owner:GetNWBool("mcd_admiring", false) and not owner.mcd_admire_local_cancel
			if admiring and not self:GetBlocking() then
				self.admire_lerp = Lerp(FrameTime() * 3, self.admire_lerp or 0, 1)
			else
				self.admire_lerp = Lerp(FrameTime() * 5, self.admire_lerp or 0, 0)
			end
			
			local pos = posa + ang:Forward() * (-14) + ang:Up() * -9 * self.blockinganim

			local ang = owner:EyeAngles()

			local _,ang = LocalToWorld(vector_origin,blocking_ang * self.blockinganim,vector_origin,ang)

			local pos, ang = self:ModelAnim(WorldModel, pos, ang)

			if clawClasses[owner.PlayerClassName] then
				pos = pos + ang:Forward() * 10
			end

			WorldModel:SetRenderOrigin(pos)
			WorldModel:SetRenderAngles(ang)
		else
			WorldModel:SetPos(self:GetPos())
			WorldModel:SetAngles(self:GetAngles())
		end

		WorldModel:SetupBones()
		--WorldModel:DrawModel()
	end
end

local host_timescale = game.GetTimeScale

local addAng = Angle()
local addPos = Vector()
//local velpunch = Vector()

local vechuy = Vector(-12, 0, 0)
local zombHandOffset = Vector(5, -2, -7)

SWEP.BlockPushPos = Vector(0,0,0)
SWEP.BlockPushVel = Vector(0,0,0)
SWEP.BlockPushAng = Angle(0,0,0)
SWEP.BlockPushAngVel = Angle(0,0,0)

function SWEP:AddBlockPush(normal)
    -- normal is the direction of the attack (world space)
    -- We want to push the viewmodel in that direction relative to the player
    
    local ply = self:GetOwner()
    if not IsValid(ply) then return end
    
    local eyeAng = ply:EyeAngles()
    local localDir = WorldToLocal(ply:GetPos() + normal * 10, Angle(0,0,0), ply:GetPos(), eyeAng)
    localDir:Normalize()
    
    -- Push back
    
    self.BlockPushVel = self.BlockPushVel + localDir * 40 -- Strength
    
    -- Add some random rotation
    self.BlockPushAngVel = self.BlockPushAngVel + Angle(math.Rand(-20,20), math.Rand(-10,10), math.Rand(-20,20))
end

function SWEP:UpdateBlockPush()
    local dt = FrameTime()
    
    -- Spring constants
    local stiffness = 100
    local damping = 10
    
    -- Position Spring
    local force = -self.BlockPushPos * stiffness
    self.BlockPushVel = self.BlockPushVel + force * dt
    self.BlockPushVel = self.BlockPushVel - self.BlockPushVel * damping * dt
    self.BlockPushPos = self.BlockPushPos + self.BlockPushVel * dt
    
    -- Angle Spring
    local torque = -self.BlockPushAng * stiffness
    self.BlockPushAngVel = self.BlockPushAngVel + torque * dt
    self.BlockPushAngVel = self.BlockPushAngVel - self.BlockPushAngVel * damping * dt
    self.BlockPushAng = self.BlockPushAng + self.BlockPushAngVel * dt
end

function SWEP:ModelAnim(model, pos, ang)
	local owner = self:GetOwner()

	if !IsValid(owner) or !owner:IsPlayer() then return end

	local ent = hg.GetCurrentCharacter(owner)
	local pos, aimvec = hg.eye(owner, 60, ent)--hg.eyeTrace(owner, 60, ent)
	local eyeAng = owner:EyeAngles()

	local vel = ent:GetVelocity()
	local vellen = vel:Length()

	local vellenlerp = self.velocityAdd and self.velocityAdd:Length() or vellen

	if !pos then return end

    if CLIENT then
        self.BlockPushPos = self.BlockPushPos or Vector(0,0,0)
        self.BlockPushVel = self.BlockPushVel or Vector(0,0,0)
        self.BlockPushAng = self.BlockPushAng or Angle(0,0,0)
        self.BlockPushAngVel = self.BlockPushAngVel or Angle(0,0,0)

        self:UpdateBlockPush()
        addPos:Add(self.BlockPushPos)
        addAng:Add(self.BlockPushAng)
    end

	self.walkLerped = LerpFT(0.1, self.walkLerped or 0, (owner:InVehicle()) and 0 or vellenlerp * 200)
	self.walkTime = self.walkTime or 0

	local walk = math.Clamp(self.walkLerped / 200, 0, 1)

	self.walkTime = self.walkTime + walk * FrameTime() * 1 * game.GetTimeScale() * (owner:OnGround() and 1 or 0)

	self.velocityAdd = self.velocityAdd or Vector()
	self.velocityAddVel = self.velocityAddVel or Vector()

	self.velocityAddVel = LerpFT(0.9, self.velocityAddVel * 0.99, -vel * 0.01)
	self.velocityAddVel[3] = self.velocityAddVel[3]

	self.velocityAdd = LerpFT(0.03, self.velocityAdd, self.velocityAddVel)

	local huy = self.walkTime

	local x, y = math.cos(huy) * math.sin(huy) * walk + math.cos(CurTime() * 5) * walk * math.sin(CurTime() * 2) * 0.5, math.sin(huy) * walk * 1 + math.sin(CurTime() * 5) * walk * math.cos(CurTime() * 4) * 0.5

	x = x * 0.5
	y = y * 0.5

	if self:IsLocal() then
		addPos:Zero()
		addAng:Zero()

		addPos.z = x * 2 * vellenlerp * 0.3 - vellenlerp * 1
		addPos.y = y * 2 * vellenlerp * 0.3

		addAng.z = -x * 2// * vellenlerp * 0.3
		addAng.y = -y * 2// * vellenlerp * 0.3

		addPos.y = addPos.y - angle_difference.y * 2
		addAng.y = addAng.y + angle_difference.y * 4

		addPos.z = addPos.z + angle_difference.p * 2
		addAng.p = addAng.p + angle_difference.p * 4

		addAng.p = addAng.p + math.cos(CurTime() * 2) * 1

		//addPos.z = addPos.z + eyeAng[1] * 0.05
		addPos.x = addPos.x + eyeAng[1] * 0.05

		local veldot = self.velocityAdd:Dot(aimvec:Angle():Right())

		addAng.r = addAng.r - veldot * 5 + math.cos(CurTime() * 5) * walk * 2

		//addAng.p = addAng.p + math.cos(CurTime() * 2) * 1

		self.lastAddPos = addPos
	end


	//local inattack1 = self:GetAttackType() == 1 and math.max(self:GetLastAttack() - CurTime(),0) / self.AttackTime > 0 or false
	//local inattack2 = self:GetAttackType() == 2 and math.max(self:GetLastAttack() - CurTime(),0) / self.AttackTime > 0 or false

	//self.attackanim = LerpFT(0.1, self.attackanim, (inattack1 and 0.8 or 0) - (inattack2 and 0.3 or 0))
	//self.sprintanim = LerpFT(0.05, self.sprintanim, self:IsSprinting() and 1 or 0)

	local hpos = (self.HoldPos or vector_origin) + vechuy
	local hang = (self.HoldAng or angle_zero)
	
	local admire_offset_pos = Vector(0, 0, 0)
	local admire_offset_ang = Angle(0, 0, 0)
	if self.admire_lerp and self.admire_lerp > 0.01 and not owner.mcd_admire_local_cancel and not self:GetBlocking() then
		admire_offset_pos = Vector(5 * self.admire_lerp, 0, 3.45 * self.admire_lerp)
		admire_offset_ang = Angle(0, 0, 0)
	end

	local pos, ang = LocalToWorld(hpos + addPos + admire_offset_pos, hang + addAng + admire_offset_ang, pos + self.velocityAdd, eyeAng)
	if owner.PlayerClassName == "headcrabzombie" then
		self.HoldPos = zombHandOffset
		ang.x = math.Clamp(ang.x, -60, 60)
	end

	return pos, ang
end

SWEP.supportTPIK = true
SWEP.ismelee = true
function SWEP:Camera(eyePos, eyeAng, view, vellen)
	self:DrawWorldModel()
	self:SetHandPos()
	local owner = self:GetOwner()
	if not IsValid(owner) then return end

	self.walkinglerp = Lerp(hg.lerpFrameTime2(0.1),self.walkinglerp or 0, owner.InVehicle and owner:InVehicle() and 0 or hg.GetCurrentCharacter(owner):GetVelocity():LengthSqr())
	self.huytime = self.huytime or 0
	local walk = math.Clamp(self.walkinglerp / 10000,0,1)

	self.huytime = self.huytime + walk * FrameTime() * 4 * host_timescale()
	if owner:IsSprinting() then
		walk = walk * 2
	end

	local huy = self.huytime

	local x,y = math.cos(huy) * math.sin(huy) * walk * 1,math.sin(huy) * walk * 1
	eyePos = eyePos - eyeAng:Up() * walk
	eyePos = eyePos - eyeAng:Up() * x * 0.5
	eyePos = eyePos - eyeAng:Right() * y * 0.5

	view.origin = (eyePos - (angle_difference_localvec * 150) - (position_difference * 0.5))

	return view
end

SWEP.rhandik = false
SWEP.lhandik = false

if CLIENT then
	if IsValid(handcuffmodel) then
		handcuffmodel:Remove()
	end

	local lpos,lang = Vector(-3.5,0,0),Angle(0,0,-90)

	--hook.Add("PostDrawPlayerRagdoll","Drawhandcuffs", function(ply,ent)
	function hg.CuffedAnim(ent, ply)
		if ply:IsRagdoll() or ent:IsRagdoll() then return end
		if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or not ply:GetNetVar("handcuffed",false) then return end

		local rh,lh = ply:LookupBone("ValveBiped.Bip01_R_Hand"),ply:LookupBone("ValveBiped.Bip01_L_Hand")
		local rhmat,lhmat = ply:GetBoneMatrix(rh),ply:GetBoneMatrix(lh)

		if not rhmat then return end

		handcuffmodel = IsValid(handcuffmodel) and handcuffmodel or ClientsideModel( "models/weapons/spy/w_handcuffs.mdl" )
		handcuffmodel:SetNoDraw( true )

		local model = handcuffmodel

		model:SetModelScale(1, 0)

		local angle = (rhmat:GetTranslation() - lhmat:GetTranslation()):Angle()
		angle[3] = -rhmat:GetAngles()[1]
		local pos,ang = LocalToWorld(lpos,lang,rhmat:GetTranslation(),angle)

		model:SetPos(pos)
		model:SetAngles(ang)

		model:SetRenderOrigin(pos)
		model:SetRenderAngles(ang)
		model:SetupBones()
		model:DrawModel()
		--model:SetRenderOrigin()
		--model:SetRenderAngles()
		return
	end
	--end)
end

local ang1 = Angle(90,-15,180)
local ang2 = Angle(90,15,0)

local ang4 = Angle(0,0,180)
local ang5 = Angle(0,0,0)

local ang3 = Angle(0,0,180)
local clamp = math.Clamp

function hg.handcuffedhands(ply)
	local posi, ang = ply:GetBonePosition(0)
	local dtime = SysTime() - (ply.dtimehandcuffs or SysTime())
	ply.crouchinglerp = Lerp(hg.lerpFrameTime2(0.1,dtime),ply.crouchinglerp or 0, (ply:IsFlagSet(FL_ANIMDUCKING)) and 1 or 0)
	ply.dtimehandcuffs = SysTime()
	ang1[1] = 90 - 50 * ply.crouchinglerp
	ang2[1] = 90 - 50 * ply.crouchinglerp

	local pos = posi + ang:Up() * (6 + 12 * ply.crouchinglerp) + ang:Right() * (2 + -14 * ply.crouchinglerp) + ang:Forward() * 4 * ply.crouchinglerp
	local pointpos = hg.torsoTrace(ply,20)
	--[[if hg.KeyDown(ply,IN_ATTACK2) then
		pos = pointpos.HitPos
		ply.lerphandpos = Lerp(hg.lerpFrameTime2(0.1,dtime), ply.lerphandpos or Vector(0,0,0), pos)
		hg.DragHandsToPos(ply,ply:GetActiveWeapon(),ply.lerphandpos,true,4.5,pointpos.Normal,ang3,angle_zero)
	else
		ply.lerphandpos = Lerp(hg.lerpFrameTime2(0.1,dtime), ply.lerphandpos or Vector(0,0,0), pos)
		hg.DragHandsToPos(ply,ply:GetActiveWeapon(),ply.lerphandpos,true,4.5,ang:Up(),ang1,ang2)
	end--]]
	hg.DragHandsToPos(ply, ply:GetActiveWeapon(), pos, true, 3.5, ang:Up(), ang1, ang2)
end

SWEP.KnuckleModel = "models/mosi/fallout4/props/weapons/melee/knuckles.mdl"
SWEP.offsetVec = Vector(2.2, -0.5, 0)
SWEP.offsetAng = Angle(0, 90, 90)
SWEP.idleVec = Vector(4.5, -2, -0.2)
SWEP.idleAng = Angle(0, 0, -80)

local blockingR = Vector()
local blockingL = Vector()
local vecBlockingR = Vector(-1, 1, 2)
local vecBlockingL = Vector(-2, -3.5, 6)

local vecIdleR = Vector(0, -1, 2)
local vecIdleL = Vector(0, 1, 0.5)
local vecSwingBackR = Vector(-1.6, 0.8, -0.15)
local vecSwingBackL = Vector(-1.6, -0.8, -0.15)

local blockAng = Angle(80,0,70)
local idleAng = Angle(60,0,50)

local ang180, ang1, ang2 = Angle(0,180,0), Angle(-110,-90,0), Angle(-70,-90,0)
function SWEP:SetHandPos(noset)
	local ply = self:GetOwner()
	local pressure = self:GetNetVar("WoundPressure")
	if IsValid(ply) and pressure and IsValid(pressure.body) and not IsValid(ply.FakeRagdoll) then
		local pos, ang = hg.organism.GetWoundTransform(pressure.body, pressure.wound)
		if pos and ang then
			self.rhandik = pressure.right
			self.lhandik = pressure.left
			for _, side in ipairs({"L", "R"}) do
				local enabled = side == "L" and pressure.left or side == "R" and pressure.right
				local bone = enabled and ply:LookupBone("ValveBiped.Bip01_" .. side .. "_Hand")
				local matrix = bone and bone >= 0 and ply:GetBoneMatrix(bone)
				if matrix then
					matrix:SetTranslation(pos + ang:Right() * (side == "L" and -1 or 1))
					matrix:SetAngles(ang)
					hg.bone_apply_matrix(ply, bone, matrix)
				end
			end
			return
		end
	end
	if CLIENT and self.IsLocal and not self:IsLocal() and IsValid(ply) and IsZombieHandsClass(ply.PlayerClassName) and not IsValid(ply:GetNetVar("carryent")) then return end

	if IsValid(ply) and (not ply.shouldTransmit or ply.NotSeen) then return end
	-- ply:SetupBones()

	local ent = self:GetNWEntity("carryent")
	self.rhandik = (self:GetFists() and hg.CanUseRightHand(ply)) or (IsValid(ent) and twohands)
	self.lhandik = (self:GetFists() and hg.CanUseLeftHand(ply)) or IsValid(ent)

	local bones2 = hg.TPIKBonesOther

	local ply_spine_index = ply:LookupBone("ValveBiped.Bip01_Spine4")
	if !ply_spine_index then return end
	local ply_spine_matrix = ply:GetBoneMatrix(ply_spine_index)
	if !ply_spine_matrix then return end
	local wmpos = ply_spine_matrix:GetTranslation()

	local inv = ply:GetNetVar("Inventory",{})
	local havekastet = inv["Weapons"] and inv["Weapons"]["hg_brassknuckles"]

	if havekastet then
		self.model = IsValid(self.model) and self.model or ClientsideModel(self.KnuckleModel)
		self.model:SetNoDraw(true)
	end

	if ply:GetNetVar("handcuffed",false) then
		hg.handcuffedhands(ply)

		return
	end

	local break_data = ply.Ability_NeckBreak

	if(break_data and IsValid(break_data.Victim))then
		local victim = break_data.Victim
		local head, anga = victim:GetBonePosition(victim:LookupBone("ValveBiped.Bip01_Head1"))
		head = head + anga:Right() * -3 + anga:Forward() * 2 - anga:Up() * break_data.Progress / 40
		local ang = victim:EyeAngles()

		ang[2] = ang[2] - break_data.Progress / 5

		hg.DragHandsToPos(ply, ply:GetActiveWeapon(), head, true, 2, ang:Forward(), ang4, ang5)
	end

	local choke_data = ply.Ability_Choke

	if(choke_data and IsValid(choke_data.Victim) and victim.BeingVictimOfChoke)then
		local victim = choke_data.Victim
		local poseEnt = (IsValid(victim.FakeRagdoll) and victim.FakeRagdoll) or victim
		local head, anga = poseEnt:GetBonePosition(poseEnt:LookupBone("ValveBiped.Bip01_Head1"))
		head = head + anga:Right() * -3 + anga:Forward() * 2 + anga:Up() * (choke_data.Progress / 25)
		local ang = victim:EyeAngles()

		ang[2] = ang[2] - choke_data.Progress / 8

		hg.DragHandsToPos(ply, ply:GetActiveWeapon(), head, true, 2, ang:Forward(), ang4, ang5)
	end

	local ang = ply:EyeAngles()

	local rhmat, lhmat = ply:GetBoneMatrix(ply:LookupBone("ValveBiped.Bip01_R_Hand")), ply:GetBoneMatrix(ply:LookupBone("ValveBiped.Bip01_L_Hand"))

	ply.rhold = rhmat
	ply.lhold = lhmat

	if hg.PlayerInteractHands and hg.PlayerInteractHands(ply, self) then return end

	local wm = self:GetFists() and self:GetWM()
	if IsValid(wm) then
		local bones = hg.TPIKBonesRH

		local lastaddpos = self:IsLocal() and self.lastAddPos or vector_origin
		local posadd, _ = LocalToWorld(lastaddpos, angle_zero, vector_origin, ply:EyeAngles())
		//local posadd = self:IsLocal() and self.lastAddPos and -(-self.lastAddPos) or -(-vector_origin)

		local vecR = vector_origin
		if ply.PlayerClassName == "headcrabzombie" then
			vecR = vecIdleR
		end

		self.swingBackRightLerp = LerpFT(0.22, self.swingBackRightLerp or 0, ((self.swingBackRightEnd or 0) > CurTime()) and 1 or 0)
		self.blockingR = LerpFT(0.1, self.blockingR or vecR, (self:GetBlocking() and vecBlockingR or vecR))
		local blocking = -(-self.blockingR)
		blocking:Add(vecSwingBackR * self.swingBackRightLerp)
		blocking:Rotate(ang)

		if self.rhandik then
			for _, bone in ipairs(bones) do
				local wm_boneindex = wm:LookupBone(bone)
				if !wm_boneindex then continue end
				local wm_bonematrix = wm:GetBoneMatrix(wm_boneindex)
				if !wm_bonematrix then continue end

				local ply_boneindex = ply:LookupBone(bone)
				if !ply_boneindex then continue end
				local ply_bonematrix = ply:GetBoneMatrix(ply_boneindex)
				if !ply_bonematrix then continue end

				local bonepos = wm_bonematrix:GetTranslation()
				local boneang = wm_bonematrix:GetAngles()

				bonepos.x = clamp(bonepos.x, wmpos.x - 38, wmpos.x + 38) -- clamping if something gone wrong so no stretching (or animator is fleshy)
				bonepos.y = clamp(bonepos.y, wmpos.y - 38, wmpos.y + 38)
				bonepos.z = clamp(bonepos.z, wmpos.z - 38, wmpos.z + 38)

				ply_bonematrix:SetTranslation(bonepos + posadd * -0.2 - ang:Right() * 2 + blocking)
				ply_bonematrix:SetAngles(boneang)

				ply:SetBoneMatrix(ply_boneindex, ply_bonematrix)
				--ply:SetBonePosition(ply_boneindex, bonepos, boneang)
			end
		end

		local bones = hg.TPIKBonesLH

		posadd:Rotate(Angle(0,0,0))

		local vecL = vector_origin
		if ply.PlayerClassName == "headcrabzombie" then
			vecL = vecIdleL
		end

		self.swingBackLeftLerp = LerpFT(0.22, self.swingBackLeftLerp or 0, ((self.swingBackLeftEnd or 0) > CurTime()) and 1 or 0)
		self.blockingL = LerpFT(0.1, self.blockingL or vecL, (self:GetBlocking() and vecBlockingL or vecL))
		local blocking = -(-self.blockingL)
		blocking:Add(vecSwingBackL * self.swingBackLeftLerp)

		blocking:Rotate(ang)

		if self.lhandik then
			for _, bone in ipairs(bones) do
				local wm_boneindex = wm:LookupBone(bone)
				if !wm_boneindex then continue end
				local wm_bonematrix = wm:GetBoneMatrix(wm_boneindex)
				if !wm_bonematrix then continue end

				local ply_boneindex = ply:LookupBone(bone)
				if !ply_boneindex then continue end
				local ply_bonematrix = ply:GetBoneMatrix(ply_boneindex)
				if !ply_bonematrix then continue end

				local bonepos = wm_bonematrix:GetTranslation()
				local boneang = wm_bonematrix:GetAngles()

				bonepos.x = clamp(bonepos.x, wmpos.x - 38, wmpos.x + 38) -- clamping if something gone wrong so no stretching (or animator is fleshy)
				bonepos.y = clamp(bonepos.y, wmpos.y - 38, wmpos.y + 38)
				bonepos.z = clamp(bonepos.z, wmpos.z - 38, wmpos.z + 38)

				ply_bonematrix:SetTranslation(bonepos + posadd * -0.7 + ang:Right() * 2 + blocking)
				ply_bonematrix:SetAngles(boneang)

				ply:SetBoneMatrix(ply_boneindex, ply_bonematrix)
				--ply:SetBonePosition(ply_boneindex, bonepos, boneang)
			end
		end
	end

	if IsValid(ply) and havekastet and not IsValid(ply:GetNetVar("carryent")) then
		local offsetVec = self:GetFists() and self.offsetVec or self.idleVec
		local offsetAng = self:GetFists() and self.offsetAng or self.idleAng
		local boneid = ply:LookupBone("ValveBiped.Bip01_R_Hand")
		if not boneid then return end
		local matrix = ply:GetBoneMatrix(boneid)
		if not matrix then return end
		local newPos, newAng = LocalToWorld(offsetVec, offsetAng, matrix:GetTranslation(), matrix:GetAngles())
		local kastet = self.model
		kastet:SetRenderOrigin(newPos)
		kastet:SetRenderAngles(newAng)
		kastet:SetPos(newPos)
		kastet:SetAngles(newAng)
		kastet:SetupBones()
		kastet:DrawModel()
		kastet:SetModelScale(0.9) -- с новыми руками можно будет 1 оставить
	end

	hg.DragHands(self:GetOwner(), self)

	if true then return end
	if self:GetFists() or self:GetBlocking() or IsValid(ply:GetNetVar("carryent")) then return end

	local wmpos2 = ply_spine_matrix:GetTranslation() - ply:EyeAngles():Right() * -5
	local tr2 = {}
	tr2.start = wmpos2
	tr2.endpos = wmpos2 + ply:GetAimVector() * 30
	tr2.filter = ply
	local trace2 = util.TraceLine(tr2)
	if IsValid(ply:GetNetVar("carryent2")) and trace2.Entity == ply:GetNetVar("carryent2") then return end

	if trace2.Hit and not (trace2.Entity:IsPlayer() or trace2.Entity:IsNPC()) then -- freaky
		-- hg.DragRightHand(ply, self, trace2.HitPos - ply:GetAimVector() * 5, ply:GetAimVector(), (trace2.Entity:IsWorld() and Lerp(1, trace2.HitNormal:Angle(), ply:EyeAngles() + ang180) or ply:EyeAngles() + ang180) + ang2 - ply:EyeAngles())
	end

	local wmpos1 = ply_spine_matrix:GetTranslation() - ply:EyeAngles():Right() * 5
	local tr1 = {}
	tr1.start = wmpos1
	tr1.endpos = wmpos1 + ply:GetAimVector() * 30
	tr1.filter = ply
	local trace = util.TraceLine(tr1)
	if trace.Entity:IsPlayer() or trace.Entity:IsNPC() then return end -- freaky

	if trace.Hit and not trace2.Hit and not IsValid(ply:GetNetVar("carryent2")) then
		-- hg.DragLeftHand(ply, self, trace.HitPos - ply:GetAimVector() * 5, ply:GetAimVector(), (trace.Entity:IsWorld() and Lerp(1, trace.HitNormal:Angle(), ply:EyeAngles() + ang180) or ply:EyeAngles() + ang180) + ang1 - ply:EyeAngles())
	end
end

function SWEP:IsLocal()
	if SERVER then return end
	return not game.SinglePlayer() and CLIENT and self:GetOwner() == LocalPlayer() and LocalPlayer() == GetViewEntity()
end

if SERVER then
	SWEP.Weight = 0
	SWEP.AutoSwitchTo = false
	SWEP.AutoSwitchFrom = false
else
	SWEP.PrintName = "Hands"
	SWEP.Slot = 0
	SWEP.SlotPos = 1
	SWEP.DrawAmmo = false
	SWEP.DrawCrosshair = false
	SWEP.ViewModelFOV = 45
	SWEP.BounceWeaponIcon = false
	SWEP.WepSelectIcon = Material("vgui/wep_jack_hmcd_hands")
	SWEP.IconOverride = "vgui/wep_jack_hmcd_hands.vmt"
	local colWhite = Color(255, 255, 255, 255)
	local colGray = Color(200, 200, 200, 200)
	local lerpthing = 1
	local lerpalpha = 0
	local lerpalpha2 = 0
	local colwhite = Color(0, 0, 0, 0)
	local colred = Color(122, 0, 0, 0)

	function SWEP:DrawHUD()
		local owner = LocalPlayer()

		if GetViewEntity() ~= owner then return end
		if owner:InVehicle() then return end
		local Tr = hg.eyeTrace(owner, self.ReachDistance)
		if not Tr then return end
		local Size = math.max(math.min(1 - (Tr and Tr.Fraction or 0), 1), 0.1)
		local x, y = Tr.HitPos:ToScreen().x, Tr.HitPos:ToScreen().y

		lerpthing = Lerp(0.1, lerpthing, Tr.Hit and not self:GetFists() and self:CanPickup(Tr.Entity) and 1 or 0)
		colWhite.a = 255 * Size * lerpthing
		surface.SetDrawColor(colWhite)
		surface.DrawRect(x - 25 * lerpthing * 0.1, y - 2.5, 50 * lerpthing * 0.1, 5)
		surface.DrawRect(x - 2.5, y - 25 * lerpthing * 0.1, 5, 50 * lerpthing * 0.1)

		do return end // mannytko stupid UwU

		local ent = IsValid(Tr.Entity) and Tr.Entity.organism and Tr.Entity or owner
		if ent.organism then
			if Tr.Entity == ent then ent.is_lookedat = hg.KeyDown(owner, IN_RELOAD) end
			lerpalpha = LerpFT(0.1, lerpalpha, hg.KeyDown(owner, IN_RELOAD) and 255 + 2000 or 0)
			local lerpalpha = lerpalpha - 2000
			local org = ent.organism
			local add_x = 0
			local scrw, scrh = ScrW(), ScrH()
			local w, h = ScreenScale(30), ScreenScale(30)
			local add = ScreenScale(2)
			local posx, posy = scrw * 0.05, scrh * 0.95
			colwhite.a = lerpalpha / 1.1
			colred.a = lerpalpha / 1.1

			draw.RoundedBox(0, posx - 4, posy - h * 1.5 - 4, w * 10 + add * 10 + 8, 1.5 * h + 8, colred)
			draw.RoundedBox(0, posx, posy - h * 1.5, w * 10 + add * 10, 1.5 * h, colwhite)

			surface.SetFont("HomigradFontLarge")
			surface.SetTextColor(255, 255, 255, lerpalpha)
			local txt = "Afflictions shown for "..ent:GetPlayerName()..":"
			local w1, h1 = surface.GetTextSize(txt)
			surface.SetTextPos(scrw * 0.05, scrh * 0.95 - h - h1)
			surface.DrawText(txt)

			if org.blood and org.blood < 4000 then
				hg.DrawAffliction(posx + add_x, posy - h, w, h, (4000 - org.blood) / 4000, hg.afflictions.pale, lerpalpha, "Pale skin")

				add_x = add_x + w + add
			end

			if org.bleed and org.bleed > 0.1 then
				hg.DrawAffliction(posx + add_x, posy - h, w, h, math.min(org.bleed / 10, 1), hg.afflictions.bleeding, lerpalpha, "Bleeding")

				add_x = add_x + w + add
			end

			if org.disorientation and org.disorientation > 0.1 and ent == owner then
				hg.DrawAffliction(posx + add_x, posy - h, w, h, math.min(org.disorientation / 2, 1), hg.afflictions.concussion, lerpalpha, "Concussion")

				add_x = add_x + w + add
			end

			if org.rleg and org.rleg > 0 then
				hg.DrawAffliction(posx + add_x, posy - h, w, h, org.rleg, hg.IsLimbFractured(org, "rleg") and hg.afflictions.lfracture or hg.afflictions.lblunt, lerpalpha, hg.IsLimbFractured(org, "rleg") and "Right leg fracture" or "Right leg blunt trauma")

				add_x = add_x + w + add
			end

			if org.lleg and org.lleg > 0 then
				hg.DrawAffliction(posx + add_x, posy - h, w, h, org.lleg, hg.IsLimbFractured(org, "lleg") and hg.afflictions.lfracture or hg.afflictions.lblunt, lerpalpha, hg.IsLimbFractured(org, "lleg") and "Left leg fracture" or "Left leg blunt trauma")

				add_x = add_x + w + add
			end

			if org.rarm and org.rarm > 0 then
				hg.DrawAffliction(posx + add_x, posy - h, w, h, org.rarm, hg.IsLimbFractured(org, "rarm") and hg.afflictions.afracture or hg.afflictions.ablunt, lerpalpha, hg.IsLimbFractured(org, "rarm") and "Right arm fracture" or "Right arm blunt trauma")

				add_x = add_x + w + add
			end

			if org.larm and org.larm > 0 then
				hg.DrawAffliction(posx + add_x, posy - h, w, h, org.larm, hg.IsLimbFractured(org, "larm") and hg.afflictions.afracture or hg.afflictions.ablunt, lerpalpha, hg.IsLimbFractured(org, "larm") and "Left arm fracture" or "Left arm blunt trauma")

				add_x = add_x + w + add
			end

			if org.pain and org.pain > 20 and not org.otrub then
				hg.DrawAffliction(posx + add_x, posy - h, w, h, (org.pain - 20) / 30, hg.afflictions.pain, lerpalpha, "Pain")

				add_x = add_x + w + add
			end

			if org.o2 and org.o2[1] < 5 then
				hg.DrawAffliction(posx + add_x, posy - h, w, h, (5 - org.o2[1]) / 5, hg.afflictions.lung_failure, lerpalpha, "Lung failure")

				add_x = add_x + w + add
			end

			--hg.DrawAffliction(scrw * 0.05 + add_x, scrh * 0.95 - h, w, h, 1, 3, 255)

			if add_x == 0 then
				surface.SetFont("HomigradFontLarge")
				surface.SetTextColor(255, 255, 255, lerpalpha)
				surface.SetTextPos(scrw * 0.05, scrh * 0.95 - h)
				surface.DrawText("No afflictions.")
			end
		end
	end
end

local function WhomILookinAt(ply, cone, dist)
	local CreatureTr, ObjTr, OtherTr
	for i = 1, 150 * cone do
		local Tr = hg.eyeTrace(ply, dist)
		if Tr.Hit and not Tr.HitSky and Tr.Entity then
			local Ent, Class = Tr.Entity, Tr.Entity:GetClass()
			if Ent:IsPlayer() or Ent:IsNPC() then
				CreatureTr = Tr
			elseif (Class == "prop_physics") or (Class == "prop_physics_multiplayer") or (Class == "prop_ragdoll") then
				ObjTr = Tr
			else
				OtherTr = Tr
			end
		end
	end

	if CreatureTr then return CreatureTr.Entity, CreatureTr.HitPos, CreatureTr.HitNormal, CreatureTr.PhysicsBone, CreatureTr end
	if ObjTr then return ObjTr.Entity, ObjTr.HitPos, ObjTr.HitNormal, ObjTr.PhysicsBone, ObjTr end
	if OtherTr then return OtherTr.Entity, OtherTr.HitPos, OtherTr.HitNormal, OtherTr.PhysicsBone, OtherTr end

	return
end


function SWEP:SetupDataTables()
	self:NetworkVar("Float", 0, "NextIdle")
	self:NetworkVar("Bool", 2, "Fists")
	self:NetworkVar("Float", 1, "NextDown")
	self:NetworkVar("Bool", 3, "Blocking")
	self:NetworkVar("Bool", 4, "IsCarrying")
	self:NetworkVar("Bool", 5, "Blocking")
	self:NetworkVar("Float", 6, "LastBlocked")
	self:NetworkVar("Float", 7, "StartedBlocking")
end

function SWEP:Deploy()
	if not IsFirstTimePredicted() then
		self:DoBFSAnimation("fists_draw",1)
		local owner = self:GetOwner()
                if IsValid(owner) and IsValid(owner:GetViewModel()) then
			owner:GetViewModel():SetPlaybackRate(.1)
		end
		return true
	end

	self:SetNextPrimaryFire(CurTime() + .5)
	self:SetFists(false)
	self:SetNextDown(CurTime())
	self:DoBFSAnimation("fists_draw",1)
	return true
end

function SWEP:CanPrimaryAttack()
	return true
end

function SWEP:CanSecondaryAttack()
	return true
end

local pickupWhiteList = {
	["prop_ragdoll"] = true,
	["prop_physics"] = true,
	["prop_physics_multiplayer"] = true
}

function SWEP:CanPickup(ent)
	if ent:IsNPC() then return false end
	if ent:IsPlayer() then return false end
	if ent:IsWorld() then return false end
	local class = ent:GetClass()
	if pickupWhiteList[class] then return true end
	if CLIENT then return true end
	if IsValid(ent:GetPhysicsObject()) then return true end
	return false
end

local trMins, trMaxs = Vector(-5, -5, -5), Vector(5, 5, 5)
local trMinsClaws, trMaxsClaws = Vector(-8, -8, -8), Vector(8, 8, 8)
local smallCarryMaxSize = 20
local smallCarryMaxMass = 35
local smallCarryAngleDamping = 0.35
local function ShouldCenterCarry(ent, phys)
	if not IsValid(ent) or ent:GetClass() == "prop_ragdoll" or not IsValid(phys) then return false end
	local size = ent:OBBMaxs() - ent:OBBMins()
	return math.max(size[1], size[2], size[3]) <= smallCarryMaxSize and phys:GetMass() <= smallCarryMaxMass
end

function SWEP:StopWoundPressure()
	if not SERVER or not self.WoundPressure then return end
	local org = self.WoundPressure.org
	if org.externalWoundPressure then org.externalWoundPressure[self] = nil end
	self.WoundPressure = nil
	self:SetNetVar("WoundPressure", nil)
end

function SWEP:StartWoundPressure()
	if not SERVER then return false end
	local owner = self:GetOwner()
	if IsValid(owner.FakeRagdoll) or IsValid(owner:GetNetVar("carryent2")) then return false end
	local eye = hg.eye(owner)
	local trace = util.TraceLine({start = eye, endpos = eye + owner:GetAimVector() * self.ReachDistance, filter = owner})
	local body = trace.Entity
	local org = IsValid(body) and body.organism
	if not org or body == owner or not org.alive then return false end
	local bestWound, bestArterial, bestDistance
	for _, arterial in ipairs({false, true}) do
		for _, wound in pairs((arterial and org.arterialwounds or org.wounds) or {}) do
			local pos = hg.organism.GetWoundTransform(body, wound)
			local distance = pos and pos:DistToSqr(trace.HitPos)
			local treatment = hg.GetTourniquetBleedMultiplier(org.owner, wound[4], arterial)
			if distance and distance <= 100 and (wound[1] or 0) > 0 and treatment > 0
				and (not bestDistance or arterial and not bestArterial
					or arterial == bestArterial and distance < bestDistance) then
				bestWound, bestArterial, bestDistance = wound, arterial, distance
			end
		end
	end
	if not bestWound then return false end
	self:SetCarrying()
	self.WoundPressure = {body = body, org = org, wound = bestWound, arterial = bestArterial}
	self:UpdateWoundPressure()

	return self.WoundPressure ~= nil
end

function SWEP:UpdateWoundPressure()
	if not SERVER or not self.WoundPressure then return end
	local pressure = self.WoundPressure
	local owner = self:GetOwner()
	local org = IsValid(owner) and owner.organism
	local pos = IsValid(pressure.body) and hg.organism.GetWoundTransform(pressure.body, pressure.wound)
	local eye = IsValid(owner) and hg.eye(owner)
	if not org or not owner:Alive() or not org.canmove or owner:GetActiveWeapon() ~= self
		or self:GetFists() or not owner:KeyDown(IN_ATTACK2) or IsValid(owner.FakeRagdoll)
		or owner:GetNetVar("handcuffed", false) or owner:GetNetVar("ducttaped_hands", false)
		or not pos or not pressure.org.alive or pressure.body.organism ~= pressure.org
		or (pressure.wound[1] or 0) <= 0 or pos:DistToSqr(eye) > self.ReachDistance ^ 2 then
		self:StopWoundPressure()
		return
	end
	local trace = util.TraceLine({start = eye, endpos = pos, filter = owner})
	if trace.Hit and trace.Entity ~= pressure.body then
		self:StopWoundPressure()
		return
	end
	if not table.HasValue(pressure.arterial and pressure.org.arterialwounds or pressure.org.wounds, pressure.wound) then
		self:StopWoundPressure()
		return
	end
	local left = hg.CanUseLeftHand(owner) and hg.GetArmEffectiveness(owner, "larm") or 0
	local right = hg.CanUseRightHand(owner) and hg.GetArmEffectiveness(owner, "rarm") or 0
	if left + right <= 0 or IsValid(owner:GetNetVar("carryent2")) then
		self:StopWoundPressure()
		return
	end
	pressure.org.externalWoundPressure = pressure.org.externalWoundPressure or {}
	pressure.org.externalWoundPressure[self] = {wound = pressure.wound, strength = (left + right) / 2, expires = CurTime() + 0.15}
	if pressure.left ~= (left > 0) or pressure.right ~= (right > 0) then
		pressure.left, pressure.right = left > 0, right > 0
		local wound = pressure.wound
		self:SetNetVar("WoundPressure", {body = pressure.body, wound = {0, wound[2], wound[3], wound[4]},
			left = pressure.left, right = pressure.right})
	end
end

function SWEP:SecondaryAttack()
	local owner = self:GetOwner()
	if owner:InVehicle() then return end
	if not IsFirstTimePredicted() then return end
	if owner:KeyDown(IN_USE) and self:CanShove() then
		local sprintShove = owner:KeyDown(IN_SPEED)
		self.ShoveEnd = CurTime() + SHOVE_ANIM_TIME
		self.Charging = nil
		self.ChargeStarted = nil
		self.ChargeComfort = nil
		if sprintShove then self:SetFists(true) end
		self:SetBlocking(false)
		self:SetNextPrimaryFire(CurTime() + SHOVE_COOLDOWN_PRIMARY)
		self:SetNextSecondaryFire(CurTime() + SHOVE_COOLDOWN_SECONDARY)
		self:SetLastShootTime(CurTime())
		self.attacked = CurTime() + 0.2
		self:UpdateNextIdle()
		self:DoBFSAnimation("fists_right", SHOVE_ANIM_TIME)
		if SERVER then
			owner:ViewPunch(Angle(2, 0, 0))
			sound.Play("player/shove_0" .. math.random(5) .. ".wav", self:GetPos(), 65, math.random(105, 115))
			self:ShoveFront(sprintShove)
		elseif self.IsLocal and self:IsLocal() then
			ViewPunch(Angle(2, 0, 0))
		end
		return
	end
	if self:GetFists() and owner.PlayerClassName == "sc_infiltrator" then
		self:PrimaryAttack(true)
	end

	if self:GetFists() --[[and owner.PlayerClassName ~= "headcrabzombie"]] then return end
	--[[if self:GetFists() and owner.PlayerClassName == "headcrabzombie" then
		self:SetFists(false)
	end--]]
	if owner:GetNetVar("handcuffed",false) or owner:GetNetVar("ducttaped_hands",false) then return end
	if SERVER and (self.WoundPressure or self:StartWoundPressure()) then return end
	if CLIENT and self:GetNetVar("WoundPressure") then return end
	local org = owner.organism
	if org and (org.larmamputated or org.rarmamputated) then
		if IsValid(owner:GetNetVar("carryent")) or IsValid(owner:GetNetVar("carryent2")) then return end
		if owner:KeyDown(IN_USE) then return end
	end

	-- Check for partial arm damage affecting item interaction
	local arm_mult = self:GetArmDamageMultiplier()
	if arm_mult < 0.3 then
		-- Very damaged arms - prevent heavy lifting
		if IsValid(owner:GetNetVar("carryent")) or IsValid(owner:GetNetVar("carryent2")) then return end
	end

	if SERVER then
		self:SetCarrying()
		local ply = owner
		local pos = hg.eye(ply)
		local org = owner.organism

		-- Determine which hands to use for picking up
		local useBothHands = true
		local useRightHand = true
		local useLeftHand = true
		local isRightBroken = false
		local isLeftBroken = false
		local bothArmsBroken = false

		if org then
			isRightBroken = (org.rarm and hg.IsLimbFractured(org, "rarm")) or org.rarmamputated or org.rarmdislocation or org.rarmdislocated
			isLeftBroken = (org.larm and hg.IsLimbFractured(org, "larm")) or org.larmamputated or org.larmdislocation or org.larmdislocated
			bothArmsBroken = isRightBroken and isLeftBroken

			local rightEff = hg.GetArmEffectiveness(owner, "rarm", "down")
			local leftEff = hg.GetArmEffectiveness(owner, "larm", "down")
			local alreadyHolding = IsValid(owner:GetNetVar("carryent2"))
			local hasRightArm = not org.rarmamputated
			local hasLeftArm = not org.larmamputated

			local rightUsable = hasRightArm and rightEff > 0
			local leftUsable = hasLeftArm and leftEff > 0
			local rightStrong = rightEff >= 0.5
			local leftStrong = leftEff >= 0.5

			if alreadyHolding then
				-- Offhanding needs the free left hand; if it is broken, fall back to right and hurt.
				useBothHands = false
				if leftStrong then
					useRightHand = false
					useLeftHand = true
				elseif rightUsable then
					useRightHand = true
					useLeftHand = false
				else
					useRightHand = false
					useLeftHand = leftUsable
				end
			elseif rightUsable and leftUsable then
				-- Dragging uses both arms whenever both exist; broken arms still hurt below.
				useBothHands = true
				useRightHand = true
				useLeftHand = true
			elseif not rightUsable then
				-- Right arm unusable, must use left
				useBothHands = false
				useRightHand = false
				useLeftHand = leftUsable
			elseif not leftUsable then
				-- Left arm unusable, must use right
				useBothHands = false
				useRightHand = true
				useLeftHand = false
			else
				-- Both arms are strong, use both for best grip
				useBothHands = true
				useRightHand = true
				useLeftHand = true
			end
		else
			-- No organism, default to both hands
			useBothHands = true
			useRightHand = true
			useLeftHand = true
		end

		local reachDist = self.ReachDistance
		if useRightHand and not useLeftHand then
			reachDist = reachDist * 1.1 -- Right hand has slightly better reach
		elseif useLeftHand and not useRightHand then
			reachDist = reachDist * 0.95 -- Left hand has slightly worse reach
		elseif useBothHands then
			reachDist = reachDist * 1.2 -- Both hands have best reach
		end

		local tr = util.QuickTrace(pos, owner:GetAimVector() * reachDist, {owner})

		if clawClasses[ply.PlayerClassName] then
			tr = util.TraceHull({
				start = pos,
				endpos = pos + owner:GetAimVector() * reachDist,
				filter = {ply, hg.GetCurrentCharacter(ply)},
				mins = trMinsClaws,
				maxs = trMaxsClaws,
			})
		else
			tr = util.TraceHull({
				start = pos,
				endpos = pos + owner:GetAimVector() * reachDist,
				filter = {ply, hg.GetCurrentCharacter(ply)},
				mins = trMins,
				maxs = trMaxs,
			})
		end

		--if (IsValid(tr.Entity) or game.GetWorld() == tr.Entity) and self:CanPickup(tr.Entity) and not tr.Entity:IsPlayer() then
		if (IsValid(tr.Entity)) and self:CanPickup(tr.Entity) and not tr.Entity:IsPlayer() then
			local Dist = (select(1, hg.eye(owner)) - tr.HitPos):Length()
			--if Dist < self.ReachDistance then
				sound.Play("Flesh.ImpactSoft", owner:GetShootPos(), 65, math.random(90, 110))
				self:SetCarrying(tr.Entity, tr.PhysicsBone, tr.HitPos, Dist)
				tr.Entity.Touched = true
				self:ApplyForce()

				if org then
					local painAmount = 0
					if useRightHand then painAmount = 29 * (1 - hg.GetArmEffectiveness(ply, "rarm", "down")) ^ 2 end
					if useLeftHand then painAmount = painAmount + 26 * (1 - hg.GetArmEffectiveness(ply, "larm", "down")) ^ 2 end
					org.painadd = (org.painadd or 0) + painAmount

					self.UsingBothHands = useBothHands
					self.UsingRightHand = useRightHand
					self.UsingLeftHand = useLeftHand
					self.IsRightBroken = isRightBroken
					self.IsLeftBroken = isLeftBroken
					self.BothArmsBroken = bothArmsBroken
					self.RightArmEff = rightEff
					self.LeftArmEff = leftEff
				end
			--end
		elseif IsValid(tr.Entity) and tr.Entity:IsPlayer() then
			local Dist = (select(1, hg.eye(owner)) - tr.HitPos):Length()
			if Dist < self.ReachDistance then
				sound.Play("Flesh.ImpactSoft", owner:GetShootPos(), 65, math.random(90, 110))
				owner:SetVelocity(owner:GetAimVector() * 20)
				tr.Entity:SetVelocity((owner:KeyDown(IN_SPEED) and 1 or -1) * owner:GetAimVector() * 50)
				self:SetNextSecondaryFire(CurTime() + .25)
				if owner.organism.superfighter or owner.PlayerClassName == "sc_infiltrator" or (clawClasses[owner.PlayerClassName] and !(tr.Entity.PlayerClassName == "furry" or (tr.Entity.IsBerserk and tr.Entity:IsBerserk()))) or owner:IsBerserk() then
					hg.LightStunPlayer(tr.Entity, 3)
					timer.Simple(0,function()
						local rag = hg.GetCurrentCharacter(tr.Entity)
						if IsValid(rag) and rag ~= tr.Entity then
							self:SetCarrying(rag, tr.PhysicsBone, tr.HitPos, Dist)
						end
					end)
				end
			end
		end
	end
end

SWEP.Checking = 0
SWEP.PulseCheckDuration = 10
SWEP.PulseCheckTick = 0.02

local function buildPerfusionDiagnosis(org, countedBPM)
	if not org then return nil end
	local messages = {}
	local pulse = countedBPM or tonumber(org.pulse) or tonumber(org.heartbeat) or 0
	local hypotension = math.Clamp(tonumber(org.hypotension) or 0, 0, 1)
	local perfusion = math.Clamp(tonumber(org.perfusion) or (1 - hypotension), 0, 1)
	local peripheral = math.Clamp(tonumber(org.peripheralperfusion) or perfusion, 0, 1)
	local brainoxygen = math.Clamp(tonumber(org.brainoxygen) or perfusion, 0, 1)
	local cerebral = math.Clamp(tonumber(org.cerebralPerfusion) or perfusion, 0, 1)
	local arterial = tonumber(org.arterialBleed) or 0
	local venous = tonumber(org.venousBleed) or tonumber(org.bleed) or 0
	local shock = tonumber(org.shock) or 0
	local brainDamage = math.Clamp(tonumber(org.brain) or 0, 0, 1)

	if pulse >= 105 and (hypotension > 0.5 or perfusion < 0.5 or shock > 20) then
		messages[#messages + 1] = "Pulse is fast and weak."
	elseif pulse > 0 and pulse <= 45 and hypotension > 0.42 then
		messages[#messages + 1] = "Pulse is slow and weak."
	elseif pulse > 0 and hypotension > 0.74 then
		messages[#messages + 1] = "Pulse is weak."
	end
	if peripheral < 0.45 or (org.blood or 5000) < 3500 then messages[#messages + 1] = "Skin is pale and cold." end
	if shock > 35 or perfusion < 0.35 or hypotension > 0.78 then messages[#messages + 1] = "They are in shock." end
	if peripheral < 0.24 and hypotension < 0.99 and pulse > 18 then messages[#messages + 1] = "No radial pulse, but carotid pulse is present." end
	if hypotension > 0.92 or perfusion < 0.22 or arterial > 3 or venous > 12 then messages[#messages + 1] = "Circulation is crashing." end
	if arterial > 0.5 then messages[#messages + 1] = "Active arterial bleeding needs immediate control." elseif venous > 4 then messages[#messages + 1] = "They have significant venous bleeding." end
	if org.throatcut then messages[#messages + 1] = "Their throat is cut; control the neck bleeding and airway." end
	if (tonumber(org.cardiacTamponade) or 0) > 0.1 then messages[#messages + 1] = "Their heart sounds muffled." end
	if brainDamage > hg.organism.BRAIN_COMA then
		messages[#messages + 1] = "Their pupils show signs of catastrophic brain damage."
	elseif brainDamage > 0.25 then
		messages[#messages + 1] = "Their pupils show signs of severe brain damage."
	elseif brainDamage > 0.15 then
		messages[#messages + 1] = "Their pupils show signs of moderate brain damage."
	elseif brainDamage > 0.01 then
		messages[#messages + 1] = "Their pupils show signs of small brain damage."
	end
	if (org.intracranialPressure or 0) >= 0.72 then messages[#messages + 1] = "Signs suggest critically raised pressure inside the skull."
	elseif (org.intracranialPressure or 0) >= 0.45 then messages[#messages + 1] = "Their neurological responses suggest rising pressure inside the skull." end
	if cerebral < 0.35 or brainoxygen < 0.35 then messages[#messages + 1] = "Their brain is being poorly oxygenated and perfused." end
	return messages
end

local function printPerfusionDiagnosis(ply, org, countedBPM)
	for _, message in ipairs(buildPerfusionDiagnosis(org, countedBPM) or {}) do ply:ChatPrint(message) end
end

function SWEP:StopPulseCheck(targetPly, skipNotify)
	if not self.ActivePulseChecks then return end

	for ply, data in pairs(self.ActivePulseChecks) do
		if not targetPly or targetPly == ply then
			if data and data.timerName then
				timer.Remove(data.timerName)
			end

			if not skipNotify and IsValid(ply) and data and data.completed and data.counted then
				local bpm = data.counted * 6
				ply:Notify(data.counted .. " x 6 = " .. bpm .. " BPM", 3, "vitals_bpm")
				printPerfusionDiagnosis(ply, data.org, bpm)
			end

			self.ActivePulseChecks[ply] = nil
		end
	end
end

function SWEP:StartPulseCheck(ply, org, target)
	if not IsValid(ply) or not org then return end
	target = IsValid(target) and target or self.CarryEnt
	if not IsValid(target) then return end

	self.ActivePulseChecks = self.ActivePulseChecks or {}

	local active = self.ActivePulseChecks[ply]
	if active then
		ply:Notify("Interrupted.", 1, "vitals_interrupted")
		return
	end

	if org.heartstop or (tonumber(org.pulse) or 0) <= 0 then
		ply:Notify("No Pulse.", 2, "vitals_nopulse")
		return
	end
    
    umsg.Start("hg_StartPulseCheckECG", ply)
    umsg.Entity(target)
    umsg.End()
end

-- function SWEP:AdjustMouseSensitivity()
-- 	local owner = self:GetOwner()
-- 	local ent = owner:GetNetVar("carryent", nil)
-- 	if IsValid(ent) and ent:IsRagdoll() and owner.PlayerClassName ~= "sc_infiltrator" and owner.PlayerClassName ~= "superfighter" then
-- 		local entPos = ent:GetPos()
-- 		local vecPos = owner:GetAimVector()

-- 		local diff = entPos - owner:GetShootPos()

-- 		local dot = vecPos:Dot( diff )/ diff:Length()
-- 		return math.max(dot-0.5,0.01)
-- 	end
-- end -- nope

function SWEP:ApplyForce()
	local ply = self:GetOwner()
	local target = self:GetOwner():GetAimVector() * (self.CarryDist or 50) + select(1, hg.eye(ply))
	if not IsValid(self.CarryEnt) or self.CarryBone == nil then return end
	local phys = self.CarryEnt:GetPhysicsObjectNum(self.CarryBone)

	-- Apply arm damage multiplier to carrying force
	local arm_mult = self:GetArmDamageMultiplier()
	if arm_mult < 1.0 then
		-- Reduce carrying capability based on arm damage
		if not IsValid(phys) then return end
		local mass = phys:GetMass()
		if mass > 15 * arm_mult then
			-- Too heavy for damaged arms
			self:SetCarrying()
			return
		end
	end

	if ply.organism and ply.organism.rarmamputated and ply:IsTyping() then
		self:SetCarrying()

		return
	end
	
	if IsValid(phys) then
		local TargetPos = phys:GetPos()

		if self.CarryEnt.poisoned then
			if ply.organism then
				ply.organism.poison2 = CurTime()
				self.CarryEnt.poisoned = nil
			end
		end

		if self.CarryEnt.organism and ((ply.sendTimeOrg or 0) < CurTime()) then
			ply.sendTimeOrg = CurTime() + 0.5

			//hg.send_organism(self.CarryEnt.organism, ply)
		end

		if self.CarryPos then
			if self.CarryEnt:IsRagdoll() then
				TargetPos = LocalToWorld(self.CarryPos, angle_zero, phys:GetPos(), phys:GetAngles())
			else
				TargetPos = self.CarryEnt:LocalToWorld(self.CarryPos)
			end
		end

		if not self.CarryEnt:IsRagdoll() and hg.ResolveEquipmentClearance then
			local origin = self.CarryEnt:GetPos()
			local resolved = hg.ResolveEquipmentClearance(self.CarryEnt, ply, self.CarryEnt:GetModel(), origin + target - TargetPos, self.CarryEnt:GetAngles(), self.CarryEnt:GetModelScale())
			target = resolved - origin + TargetPos
		end
		local vec = target - TargetPos
		local len, mul = vec:Length(), phys:GetMass()

		vec:Normalize()

		if (ply.organism and ply.organism.superfighter) then
			mul = mul * 5
		end

		if (ply.organism and ply:IsBerserk()) then
			mul = mul * (1 + ply.organism.berserk / 5)
		end

		-- Apply armstrength penalty from spine2 damage
		if ply.organism and ply.organism.armstrength and ply.organism.armstrength < 1 then
			mul = mul * ply.organism.armstrength
		end

		-- Apply strength multiplier based on which hands are being used and their effectiveness
		local rightEff = hg.GetArmEffectiveness(ply, "rarm", "down")
		local leftEff = hg.GetArmEffectiveness(ply, "larm", "down")
		if (self.UsingRightHand and rightEff <= 0) or (self.UsingLeftHand and leftEff <= 0) then
			self:SetCarrying()
			return
		end

		if self.UsingBothHands then
			mul = mul * 1.5 * ((rightEff + leftEff) / 2)
		elseif self.UsingRightHand and not self.UsingLeftHand then
			mul = mul * 1.25 * rightEff
		elseif self.UsingLeftHand and not self.UsingRightHand then
			mul = mul * 0.85 * leftEff
		end

		-- Apply leg tourniquet penalty to dragging effectiveness
		if hg.GetTourniquetCountOnLimb then
			local leftTourniquets = hg.GetTourniquetCountOnLimb(ply, "lleg")
			local rightTourniquets = hg.GetTourniquetCountOnLimb(ply, "rleg")
			mul = mul * (leftTourniquets >= 2 and 0.25 or leftTourniquets == 1 and 0.6 or 1)
			mul = mul * (rightTourniquets >= 2 and 0.25 or rightTourniquets == 1 and 0.6 or 1)
		end

		if ply.organism then
			local org = ply.organism
			local continuousPain = 0
			if self.UsingRightHand then continuousPain = 24 * (1 - hg.GetArmEffectiveness(ply, "rarm", "down")) ^ 2 end
			if self.UsingLeftHand then continuousPain = continuousPain + 19 * (1 - hg.GetArmEffectiveness(ply, "larm", "down")) ^ 2 end
			org.painadd = (org.painadd or 0) + continuousPain * FrameTime()
		end

		if (ply.organism and ply.organism.noradrenaline >= 0.5) then
			mul = mul * (1 + ply.organism.noradrenaline / 5)
		end

		local avec = vec * len * 8 - phys:GetVelocity()

		local Force = avec * mul
		local gripForceCap = self.TwoHandGrip and 4500 or 3000
		local ForceMagnitude = math.min(Force:Length(), gripForceCap) * (1 / math.max(phys:GetVelocity():Dot(vec) / 25, 1))

		Force = Force:GetNormalized() * ForceMagnitude

		local maxlen = self.ReachDistance * 2.5 * (ply.organism.superfighter and 2 or 1) * (1 + ply.organism.berserk) * (1 + ply.organism.noradrenaline)
		if len > maxlen then
			self:SetCarrying()
			return
		end

		phys:Wake()
		self.CarryEnt:SetPhysicsAttacker(ply, 15)

		if SERVER then
			if self.CarryEnt.welds then
				for i, weld in pairs(self.CarryEnt.welds) do
					if IsValid(weld) then weld:Remove() end
				end
				self.CarryEnt.welds = nil
			end
			if (ply:GetGroundEntity() == self.CarryEnt) or (ply:GetEntityInUse() == self.CarryEnt) or self.CarryEnt:IsPlayerHolding() then
				self:SetCarrying()
				return
			end
		end

		if self.CarryEnt:GetClass() == "ent_hg_cyanide_canister" then
			ply.Guilt = math.max(ply.Guilt, 5)
		end

		if self.CarryEnt:GetClass() == "prop_ragdoll" then
			local ply2 = RagdollOwner(self.CarryEnt) or self.CarryEnt
			local bone = self.CarryEnt:GetBoneName(self.CarryEnt:TranslatePhysBoneToBone(self.CarryBone))

			if ply:KeyPressed(IN_RELOAD) then
				if not ply2.noHead and ply2.organism then

					if ply2.organism.CantCheckPulse then
						--ply:ChatPrint("The armor is too thick to feel the pulse.")
					elseif ((bone == "ValveBiped.Bip01_L_Hand") or (bone == "ValveBiped.Bip01_R_Hand") or (bone == "ValveBiped.Bip01_Head1")) then
						local org = ply2.organism
						self:StartPulseCheck(ply, org)

						if SERVER then
							if (org.last_heartbeat + 60) > CurTime() then
								hg.CheckNotePrint(ply, "The body is still warm.")
							elseif (org.last_heartbeat + 180) < CurTime() then
								hg.CheckBadPrint(ply, "The body has been here for awhile.")
							else
								hg.CheckNotePrint(ply, "The body is slightly warm")
							end

							hg.PrintBodyCheck(ply, org, bone == "ValveBiped.Bip01_Head1")
							if hg.ChatLog and hg.ChatLog.SendCheck then hg.ChatLog.SendCheck(ply, self.CarryEnt, true, true, bone == "ValveBiped.Bip01_Head1") end
						end

						if (bone == "ValveBiped.Bip01_Head1") then
							if org.isPly and not org.otrub then
								org.owner:ChatPrint("You were checked for reaction.")
							end
						end
					end

					self.Checking = math.min(self.Checking + FrameTime() * 2, 10)
				else
					ply:Notify("I dont think I need to check their vitals.", 10, "vitals_unneeded")
				end
			end
		end

		if SERVER then
			local ply2 = self.CarryEnt
			local org = ply2.organism
			if ply:KeyDown(IN_ATTACK) and !ply.organism.superfighter and !(org and ply.PlayerClassName == "furry" and org.owner.PlayerClassName != "furry") and !ply:IsBerserk() then
				local bone = self.CarryEnt:GetBoneName(self.CarryEnt:TranslatePhysBoneToBone(self.CarryBone))

				local tr = {}
				tr.start = TargetPos
				tr.endpos = TargetPos - vector_up * 32
				tr.mask = MASK_SOLID
				tr.filter = {self.CarryEnt, self, ply}
				local trace = util.TraceLine(tr)
				
				local choking = bone == "ValveBiped.Bip01_Head1" and not IsValid(ply.FakeRagdoll) and self:ChokeThink(ply, RagdollOwner(self.CarryEnt), org)

				if not choking and (bone != "ValveBiped.Bip01_Spine2" or !trace.Hit) then
					local throwCap = self.TwoHandGrip and 8000 or 5000
					local throwMassScale = self.TwoHandGrip and 1200 or 800
					phys:ApplyForceCenter(ply:GetAimVector() * math.min(throwCap, phys:GetMass() * throwMassScale) * GetThrowStrengthMul(ply))
					ProtectThrownRagdoll(self.CarryEnt)
					self:SetCarrying()
				end

				if org and bone == "ValveBiped.Bip01_Spine2" and trace.Hit then
					if self.firstTimePrint then
						if not ply2.noHead then
							ply:ChatPrint("You are beginning to perform CPR.")
						else
							ply:Notify("I dont think CPR would help here...", 10, "cpr_useless")
						end
					end

					self.firstTimePrint = false

					if ply.organism and ply.organism.stamina then
						ply.organism.stamina.subadd = (ply.organism.stamina.subadd or 0) + 0.25
					end

					if (self.CPRThink or 0) < CurTime() then
						self.CPRThink = CurTime() + (1 / 120) * 60
						if org.alive then
							local skillMult = ply.Profession == "doctor" and 2 or 1

							-- Track CPR duration
							self.CPRDuration = (self.CPRDuration or 0) + (1 / 120) * 60
							org.palpitationTreatmentUntil = CurTime() + 1
							
							-- CPR improves oxygen delivery gradually; destroyed heart, airway,
							-- lungs or critically low blood volume still require treatment first.
							if hg.organism.RestoreSupportedOxygen then
								hg.organism.RestoreSupportedOxygen(org, 0.03 * skillMult, {
									artificialSupport = true, cpr = true,
									oxygen = math.min(24, org.o2.range or 30), bodyoxygen = 0.6,
									brainoxygen = 0.56, perfusion = 0.5, peripheralperfusion = 0.45,
									cerebralPerfusion = 0.5, myocardialOxygen = 0.52,
									hypoxiaTime = 14, severeHypoxiaTime = 4, systemicIschemiaTime = 14
								})
							end
							
							-- Compressions provide temporary circulation; they do not prove that the
							-- heart itself has restarted.
							org.cprSupportUntil = CurTime() + 0.75
							org.cprSupportPulse = skillMult > 1 and 50 or 40
							org.cprResuscitationUntil = CurTime() + 2
							if hg.organism and hg.organism.CPRClearVomit then hg.organism.CPRClearVomit(org) end
							if hg.organism and hg.organism.TryRestartHeartWithResuscitation then hg.organism.TryRestartHeartWithResuscitation(org, self.CPRDuration) end
							if hg.organism and hg.organism.TryRestoreBreathingWithResuscitation then hg.organism.TryRestoreBreathingWithResuscitation(org, 0.5 * skillMult) end
							
							-- Chest compressions temporarily improve hypotension.
							local severeRhythm = org.heartstop or org.fibrillation or (org.arrhythmia or 0) > 0.6
							local rhythmMul = severeRhythm and 0.15 or 1
							org.hypotension = math.Approach(org.hypotension or 1, 0, 0.08 * skillMult)
							org.arrhythmia = math.Approach(org.arrhythmia or 0, 0, 0.03 * skillMult * rhythmMul)
							org.heartStrain = math.Approach(org.heartStrain or 0, 0, 0.025 * skillMult)
							org.myocardialOxygen = math.Approach(org.myocardialOxygen or 0, 1, 0.035 * skillMult)
							
							-- CO removal
							org.CO = math.Approach(org.CO, 0, skillMult)
							org.COregen = math.Approach(org.COregen, 0, skillMult)
							org.co2 = math.Approach(org.co2 or 0, 0, skillMult)
							
							-- Reduced chest damage chance for doctors
							if math.random(50) == 1 and (ply.Profession != "doctor") and (org.chest or 0) < 0.4 then
								local dmginfo = DamageInfo()
								dmginfo:SetDamageType(DMG_CRUSH)
								dmginfo:SetInflictor(self)
								hg.organism.input_list.chest(org, 1, 5, dmginfo)
							end
							
							-- Reduce ischemia during CPR
							org.ischemia = math.max((org.ischemia or 0) - 0.5 * skillMult, 0)
							if hg.organism.UpdatePerfusion then
								hg.organism.UpdatePerfusion(org.owner or ply2, org, 0.2 * skillMult)
							end
						end

						phys:ApplyForceCenter(-vector_up * 6000)

						--self.CarryEnt:EmitSound("physics/body/body_medium_impact_soft" .. tostring(math.random(7)) .. ".wav")
					end
				end
			else
				self.firstTimePrint = true
				self.firstTimePrint2 = true
				self.CPRDuration = 0
			end

			if ply:KeyDown(IN_ATTACK) and ply.PlayerClassName == "furry" and org ~= nil and org.alive and org.owner.PlayerClassName != "furry" and !(org.owner.IsBerserk and org.owner:IsBerserk()) then
				org.assimilated = math.Approach(org.assimilated, 1, FrameTime() / 6)
				ply:SetLocalVar("assimilation", org.assimilated)

				hg.LightStunPlayer(org.owner, 1)

				//phys:ApplyForceCenter(ply:GetAimVector() * 40000 * self.Penetration)
				//self:SetCarrying()
			end

			if ply:KeyDown(IN_ATTACK) and (ply.organism.superfighter or ply:IsBerserk()) then
				local thrownEnt = self.CarryEnt
				phys:ApplyForceCenter(ply:GetAimVector() * 40000 * self.Penetration * GetThrowStrengthMul(ply))
				ProtectThrownRagdoll(thrownEnt)
				self:SetCarrying()
			end
		end

		if self.CarryPos and not self.CarryCentered then
			phys:ApplyForceOffset(Force, TargetPos)
		else
			phys:ApplyForceCenter(Force)
		end

		--[[if IsValid(self.CarryEnt) and self.CarryBone then
			hg.ShadowControl(self.CarryEnt, self.CarryBone, 0.1, angle_zero, 0, 0, target, 60, 40)
		end]]

		if ply:KeyDown(IN_USE) then
			SetAng = SetAng or ply:EyeAngles()
			local commands = ply:GetCurrentCommand()
			local x, y = commands:GetMouseX(), commands:GetMouseY()
			if IsValid(self.CarryEnt) and self.CarryEnt:IsRagdoll() then
				rotate = Vector(0, -x, -y) / 6
			else
				rotate = Vector(0, -x, -y) / 4
			end

			//phys:AddAngleVelocity(rotate * phys:GetMass() / 10)
		end

		phys:ApplyForceCenter(Vector(0, 0, mul))
		phys:AddAngleVelocity(-phys:GetAngleVelocity() * (self.CarryCentered and smallCarryAngleDamping or 0.1))
	end
end

function SWEP:GetCarrying()
	return self.CarryEnt
end

function SWEP:SetCarrying(ent, bone, pos, dist)
	-- Carry physics and custom netvars are authoritative server state. Think also
	-- reaches this cleanup path clientside, where Entity:SetNetVar does not exist.
	if not SERVER then return end

	local owner = self:GetOwner()
	if not IsValid(owner) then return end

	if IsValid(ent) or game.GetWorld() == ent then
		self.CarryEnt = ent
		self.CarryBone = bone
		self.CarryDist = dist

		local phys = self.CarryEnt:GetPhysicsObjectNum(self.CarryBone)
		self.CarryCentered = ShouldCenterCarry(ent, phys)

		if ent:GetClass() ~= "prop_ragdoll" then
			self.CarryPos = self.CarryCentered and ent:OBBCenter() or ent:WorldToLocal(pos)
		else
			self.CarryPos = WorldToLocal(pos, angle_zero, phys:GetPos(), phys:GetAngles())
		end

		if not IsValid(owner:GetNetVar("carryent")) then
			owner:SetNetVar("carryent", self.CarryEnt)
			owner:SetNetVar("carrybone", self.CarryBone)
			owner:SetNetVar("carrymass", phys:GetMass())
			owner:SetNetVar("carrypos", self.CarryPos)
		end

		if not self.CarryEnt:GetCustomCollisionCheck() then
			hg.SafeSetCustomCollisionCheck(self.CarryEnt, true)
			hg.SafeCollisionRulesChanged(self.CarryEnt)
			hg.SafeCollisionRulesChanged(owner)

			self.CarryEnt:CallOnRemove("removenarsla",function()
				if not IsValid(owner) then return end
				hg.SafeCollisionRulesChanged(owner)
				owner:SetNetVar("carryent",nil)
				owner:SetNetVar("carrybone",nil)
				owner:SetNetVar("carrymass",nil)
				owner:SetNetVar("carrypos",nil)
			end)

			owner:SetNetVar("carrymass",self.CarryEnt:GetPhysicsObjectNum(self.CarryBone):GetMass())
		end
	else
		self:StopPulseCheck(owner, true)

		if IsValid(self.CarryEnt) and self.CarryEnt:GetCustomCollisionCheck() then
			hg.SafeCollisionRulesChanged(self.CarryEnt)
			hg.SafeCollisionRulesChanged(owner)
			//self.CarryEnt:SetCustomCollisionCheck(false)
		end

		if IsValid(owner:GetNetVar("carryent")) then
			owner:SetNetVar("carryent",nil)
			owner:SetNetVar("carrybone",nil)
			owner:SetNetVar("carrypos",nil)
			owner:SetNetVar("carrymass",0)
		end

		self.CarryEnt = nil
		self.CarryBone = nil
		self.CarryPos = nil
		self.CarryDist = nil

		-- Clear hand usage info when dropping
		self.UsingBothHands = nil
		self.UsingRightHand = nil
		self.UsingLeftHand = nil
		self.TwoHandGrip = nil
		self.IsRightBroken = nil
		self.IsLeftBroken = nil
		self.BothArmsBroken = nil
		self.CarryCentered = nil
	end
end

if SERVER then
	hook.Add("PlayerButtonDown", "hg_two_hand_object_grip", function(ply, button)
		if button ~= KEY_F or not IsValid(ply) or ply:InVehicle() then return end

		local wep = ply:GetActiveWeapon()
		if not IsValid(wep) or wep:GetClass() ~= "weapon_hands_sh" then return end
		if hg.GetArmEffectiveness(ply, "rarm") <= 0 or hg.GetArmEffectiveness(ply, "larm") <= 0 then return end

		if not IsValid(wep:GetCarrying()) then
			local eyePos = hg.eye(ply)
			local tr = util.TraceHull({
				start = eyePos,
				endpos = eyePos + ply:GetAimVector() * wep.ReachDistance,
				filter = {ply, hg.GetCurrentCharacter(ply)},
				mins = trMins,
				maxs = trMaxs,
			})
			if not IsValid(tr.Entity) or not wep:CanPickup(tr.Entity) then return end
			wep:SecondaryAttack()
		end

		if not IsValid(wep:GetCarrying()) then return end
		wep.TwoHandGrip = true
		wep.UsingBothHands = true
		wep.UsingRightHand = true
		wep.UsingLeftHand = true
		wep.RightArmEff = hg.GetArmEffectiveness(ply, "rarm")
		wep.LeftArmEff = hg.GetArmEffectiveness(ply, "larm")
	end)
end

SWEP.DamagePrimary = 10
SWEP.BlockHandsOnly = true

function SWEP:CanBlockWeapon(attackerWep)
	return not self.BlockHandsOnly or (IsValid(attackerWep) and attackerWep:GetClass() == self:GetClass())
end

function SWEP:BlockingLogic(ent, mul, attacktype, trace)
	local ent = hg.RagdollOwner(ent) or ent
    local owner = self:GetOwner()

	local shieldBlock = hook.Run("hg_MeleeShieldBlock", self, ent, attacktype, trace)
	if shieldBlock then return 0 end

	if ent:IsPlayer() then
        local wep = ent:GetActiveWeapon()

        local pos, aimvec = hg.eye(ent)
        local pos2, aimvec2 = hg.eye(owner)

        if not aimvec or not aimvec2 then return 1 end

        local dist, posHit, distLine = util.DistanceToLine(pos + aimvec * 100, pos, trace.HitPos)

        //print(dist, distLine)

        local dmg = math.max(wep.DamagePrimary or self.DamagePrimary or 1, 1)
        local selfdmg = self.DamagePrimary * 0.2
        local attackerBlockTier = self.GetBlockTier and self:GetBlockTier() or math.max(self.BlockTier or 1, 1)
        local defenderBlockTier = wep.GetBlockTier and wep:GetBlockTier() or math.max(wep.BlockTier or 1, 1)

		if wep.GetBlocking and wep:GetBlocking() and wep.SetStartedBlocking and (trace.HGEquipmentIntercept or dist < 10) then
			if wep.CanBlockWeapon and not wep:CanBlockWeapon(self) then
				return 1
			end

			if hg.organism and hg.organism.ConsumeStamina then hg.organism.ConsumeStamina(ent.organism, mul * math.Clamp(selfdmg / dmg, 0.1, 1) * selfdmg * (1 - math.Clamp((self:GetStartedBlocking() - CurTime() + 0.1), 0, 0.1) / 0.1)) end

            if defenderBlockTier >= attackerBlockTier then
                if wep.BlockImpactSound then
                    ent:EmitSound(wep.BlockImpactSound, 60)
                end

                if SERVER then
                    net.Start("MeleeBlockEffect")
                    net.WriteVector(trace.HitPos)
                    net.WriteString(wep.MeleeMaterial or "none")
                    net.Broadcast()
                    
                    net.Start("MeleeBlockPush")
                    net.WriteVector(trace.Normal)
                    net.Send(ent)
                end

                local perfectblock = CurTime() - wep:GetStartedBlocking() < 0.5
                
                if perfectblock then
                    -- ent:EmitSound("tasty/empty.ogg")
                else
					if ent.organism and hg.organism and hg.organism.ConsumeStamina then hg.organism.ConsumeStamina(ent.organism, 15) end
                end

				if hg.organism and hg.organism.ConsumeStamina then hg.organism.ConsumeStamina(ent.organism, mul * math.Clamp(selfdmg / dmg, 0.1, 1) * selfdmg * (perfectblock and 0 or 1)) end

                if wep.SetLastBlocked then
                    -- wep:SetLastBlocked(CurTime()) -- Removing this to ensure block doesn't stop
                end

                return 0
            end
        end
    end

	return 1
end

--[[hook.Add("UpdateAnimation", "blockingfists", function(ply , vel, seq)//salat balbes
	if IsValid(ply:GetActiveWeapon()) and ply:GetActiveWeapon().GetBlocking and ply:GetActiveWeapon():GetBlocking() then
		//ply:DoAnimationEvent(ACT_HL2MP_FIST_BLOCK)
	end
end)]]

SWEP.blockSound = nil
function SWEP:IsClient()
	return CLIENT and self:GetOwner() == LocalPlayer()
end

local customClassInfo = {
	["sc_infiltrator"] = {
		PrintName = "CQC",
		WepSelectIcon = Material("vgui/inventory/perk_quick_reload"),
		handsDesc = "infiltrator",
		Instructions = "beta test test beta"
	},
	["furry"] = {
		PrintName = "Paws",
		WepSelectIcon = Material("zbattle/paw_hmcd.png"),
		handsDesc = "furry",
		Instructions = "LMB - raise paws\nRELOAD - lower paws\n\nIn the raised state:\nLMB - strike\nRMB - block\n\n<color=91,121,229>As a bearer of a pathowogen infection, you have new abilities.\n\nIn lowered state, hold RMB to grab uninfected prey, then hold LMB to assimilate them.\n\nYou can press LMB to lick your fellow mates, doing so helps them alleviate their pain.\n\n:3<color=180,180,180>"
	},
	["headcrabzombie"] = {
		PrintName = "Claws",
		WepSelectIcon = Material("vgui/wep_jack_hmcd_zombhands"),
		handsDesc = "zombie",
		Instructions = "LMB - strike\nRMB - block/grab player\n\n<color=150,0,0>These are your zombified hands. They're no energy sword, but they still pack a wallop."
	}
}

local blockvp = Angle(-1,-1,0.5)
function SWEP:Think()
	local owner = self:GetOwner()
	if SERVER then self:UpdateWoundPressure() end
	if self.WoundPressure or CLIENT and self:GetNetVar("WoundPressure") then return end

    if CLIENT then
        self.CarryEnt = owner:GetNetVar("carryent")
    end

	self.handsDesc = "default"
	local classInfo = customClassInfo[owner.PlayerClassName]
	if classInfo and self.handsDesc != classInfo.handsDesc then
		self.PrintName = classInfo.PrintName
		self.WepSelectIcon = classInfo.WepSelectIcon
		self.handsDesc = classInfo.handsDesc
		if classInfo.Instructions and classInfo.Instructions ~= nil then
			self.Instructions = classInfo.Instructions
		end
		self.InfoMarkup = nil
	elseif self.handsDesc != "default" then
		self.PrintName = "Hands"
		self.handsDesc = "default"
		self.InfoMarkup = nil
	end

	self.Checking = math.max(self.Checking - FrameTime(), 0)

	if self:GetOwner():GetNWBool("TauntHolsterWeapons", false) then
		self:SetFists(false)
		self:SetBlocking(false)
		self:SetCarrying()
		self:Reload()
		return
	end

	if owner:GetNWBool("mcd_admiring", false) then
		return
	end

	if owner.PlayerClassName == "headcrabzombie" and not self:GetCarrying() then
		self:SetFists(true)
	end

	if IsValid(owner) and ((owner:KeyDown(IN_ATTACK2) and (not self:GetFists() or IsZombieHandsClass(owner.PlayerClassName))) or owner.Ability_Choke) then
		if IsValid(self.CarryEnt) or game.GetWorld() == self.CarryEnt then self:ApplyForce() end
	elseif self.CarryEnt then
		if IsValid(self.CarryEnt) and self.CarryEnt.organism and self.CarryEnt.organism.alive then
			if zb and zb.hostage and self.CarryEnt == zb.hostage then
				zb.hostageLastTouched = owner
			end
		end
		self:SetCarrying()
	end

	if self:GetFists() and owner:KeyDown(IN_ATTACK2) and (self:GetNextSecondaryFire() < CurTime()) and owner.PlayerClassName ~= "sc_infiltrator" and owner.PlayerClassName ~= "headcrabzombie" and not owner:KeyDown(IN_USE) and not self.Charging and (self.SpecialAttackUntil or 0) <= CurTime() and (self.ShoveEnd or 0) <= CurTime() then
		self:SetNextPrimaryFire(CurTime() + .5)
		if not self:GetBlocking() then self:SetStartedBlocking(CurTime()) end
		self:SetBlocking(true)
	else
		self:SetBlocking(false)
	end

	local chargeHeld = owner:KeyDown(IN_USE) and owner:KeyDown(IN_ATTACK)
	local wantsCharge = chargeHeld and self:CanCharge() and self:GetFists() and not owner:KeyDown(IN_SPEED)
	if self.Charging and self.ChargeComfort and wantsCharge then
		self.Charging = nil
		self.ChargeStarted = nil
		self.ChargeComfort = nil
		self:PrimaryAttack(true)
		return
	elseif self.Charging and (not chargeHeld or self:GetBlocking() or owner:InVehicle()) then
		local startedAt = self.ChargeStarted or CurTime()
		self.Charging = nil
		self.ChargeStarted = nil
		self.ChargeComfort = nil

		if not self:GetBlocking() and not owner:InVehicle() and CurTime() - startedAt >= CHARGE_HOLD_TIME then
			self:PrimaryAttack(true)
			return
		end
	elseif self.Charging and chargeHeld and not wantsCharge then
		self.ChargeComfort = true
	elseif wantsCharge and not self.Charging and not self:GetBlocking() and self:GetNextPrimaryFire() < CurTime() and self:GetNextSecondaryFire() < CurTime() and (self.attacked or 0) <= CurTime() then
		self.Charging = true
		self.ChargeStarted = CurTime()
		self.ChargeComfort = nil
	end

	local HoldType = "normal"
	if self:GetFists() then
		if CLIENT and self:GetHoldType() != "revolver" and not owner:GetNWBool("mcd_admiring", false) then
			self:DoBFSAnimation("fists_draw",1)
		end
		HoldType = "revolver"
		local Time = CurTime()
		if self:GetNextIdle() < Time then
			//self:DoBFSAnimation("fists_idle_0" .. math.random(1, 2),2)
			self:UpdateNextIdle()
		end

		if self:GetBlocking() then
			self:SetNextDown(Time + 1)

			if CLIENT then
				if not self.blockSound then
					sound.Play("pwb2/weapons/matebahomeprotection/mateba_cloth.ogg", self:GetPos(), 65)
					self.blockSound = true
					if self:IsClient() then
						ViewPunch2(blockvp)
					end
				end
			end
			//owner:DoAnimationEvent(ACT_HL2MP_FIST_BLOCK)
			--HoldType = "camera"
		else
			if self.blockSound then
				sound.Play("pwb2/weapons/mac11/draw.ogg", self:GetPos(), 55)
				if self:IsClient() then
					ViewPunch2(-blockvp)
				end
			end
			self.blockSound = nil
		end

		//if (self:GetNextDown() < Time) or owner:KeyDown(IN_SPEED) then
		if owner:KeyDown(IN_SPEED) and (owner.PlayerClassName != "furry" or owner:KeyDown(IN_WALK)) and owner.PlayerClassName ~= "headcrabzombie" and not self.Charging and (self.ShoveEnd or 0) <= Time and (self.SpecialAttackUntil or 0) <= Time then
			self:SetNextDown(Time + 1)
			self:SetFists(false)
			self:SetBlocking(false)
		end
	else
		HoldType = --[[owner:EyeAngles().p > 70 and "slam" or]] "normal"
	end

	if IsValid(self.CarryEnt) or self.CarryEnt then
		HoldType = "normal"
	end
	if owner:KeyDown(IN_SPEED) and ((owner.PlayerClassName != "furry" or !owner:IsBerserk()) or owner:KeyDown(IN_WALK)) and (self.ShoveEnd or 0) <= CurTime() and (self.SpecialAttackUntil or 0) <= CurTime() then
		HoldType = "normal"
	end
	if SERVER then self:SetHoldType(HoldType) end
end

local function ApexSoundPath(prefix, maxCount, suffix)
	suffix = suffix or ".wav"
	return prefix .. math.random(1, maxCount) .. suffix
end

local function GetApexMeleeSwingSound(special_attack, rand)
	if special_attack then
		return ApexSoundPath("weapons/pilot_mvmt_melee_uppercut_1p_2ch_v1_", 3)
	end

	return ApexSoundPath(rand and "weapons/pilot_mvmt_melee_righthook_1p_2ch_v1_" or "weapons/pilot_mvmt_melee_lefthook_1p_2ch_v1_", 3)
end

local function GetApexImpactSound(trace, hitSoft)
	if hitSoft then
		return ApexSoundPath("weapons/pilot_mvmt_melee_hit_flesh_1p_2ch_v1_", 6)
	end

	local matType = trace and trace.MatType
	if matType == MAT_METAL then
		return ApexSoundPath("weapons/imp_player_meleepunch_metal_1ch_v1_", 4)
	elseif matType == MAT_CONCRETE then
		return ApexSoundPath("weapons/imp_player_meleepunch_concrete_1ch_v1_", 4)
	elseif matType == MAT_SLOSH or matType == MAT_WADE then
		return ApexSoundPath("weapons/imp_player_meleepunch_water_1ch_v1_", 4)
	end

	return ApexSoundPath("weapons/imp_player_meleepunch_default_1ch_v1_", 4)
end

local function PlayShoveBodyImpact(pos, level)
	sound.Play("physics/body/body_medium_impact_soft" .. math.random(1, 7) .. ".wav", pos, level or 72, math.random(110, 125))
end

local function WriteShoveHarm(owner, target, wep, harm)
	target = hg.RagdollOwner(target) or target
	if not IsValid(owner) or not IsValid(target) or not target:IsPlayer() or target == owner then return end

	local dmginfo = DamageInfo()
	dmginfo:SetAttacker(owner)
	dmginfo:SetInflictor(wep)
	dmginfo:SetDamage(harm * 2)
	dmginfo:SetDamageType(DMG_CLUB)
	dmginfo:SetDamagePosition(target:GetPos())
	dmginfo:SetDamageCustom(1)

	hook.Run("HomigradDamage", target, dmginfo, HITGROUP_CHEST, target, harm)
end

local function PushRagdoll(rag, physbone, pushVel, hitPos)
	if not IsValid(rag) then return end

	local torsoBone = rag:LookupBone("ValveBiped.Bip01_Spine2")
	torsoBone = torsoBone and rag:TranslateBoneToPhysBone(torsoBone) or 0

	local hitPhys = rag:GetPhysicsObjectNum(physbone or 0)
	local torsoPhys = rag:GetPhysicsObjectNum(torsoBone)
	if not IsValid(hitPhys) then
		hitPhys = rag:GetPhysicsObjectNum(0)
	end

	if IsValid(hitPhys) then
		hitPhys:Wake()
		hitPhys:ApplyForceOffset(pushVel * hitPhys:GetMass() * 3, hitPos)
		hitPhys:ApplyForceCenter(pushVel * hitPhys:GetMass() * 1.75)
	end

	if IsValid(torsoPhys) then
		torsoPhys:Wake()
		torsoPhys:ApplyForceCenter(pushVel * torsoPhys:GetMass() * 2.25)
	end
end

function SWEP:ShoveFront(sprintShove)
	if CLIENT then return end
	local owner = self:GetOwner()
	if not IsValid(owner) then return end

	owner:LagCompensation(true)

	local pos = hg.eye(owner)
	local trace = util.TraceHull({
		start = pos,
		endpos = pos + owner:GetAimVector() * SHOVE_RANGE,
		filter = {owner, hg.GetCurrentCharacter(owner)},
		mins = Vector(-10, -10, -10),
		maxs = Vector(10, 10, 10),
	})

	local ent = trace.Entity
	local target = hg.RagdollOwner(ent) or ent
	local pushVel = owner:GetAimVector()
	pushVel.z = math.max(pushVel.z, 0.08)
	pushVel:Normalize()
	pushVel = pushVel * SHOVE_FORCE * (sprintShove and 1.3 or 1)

	if IsValid(target) and target:IsPlayer() and target ~= owner and hook.Run("hg_ShieldKickBlock", target, owner, self, owner:EyePos(), trace.HitPos or target:WorldSpaceCenter()) then
		owner:LagCompensation(false)
		return
	end

	if IsValid(ent) and ent:IsRagdoll() then
		sound.Play("physics/body/body_medium_impact_soft" .. math.random(1, 7) .. ".wav", trace.HitPos, 75, 110)
		PushRagdoll(ent, trace.PhysicsBone or 0, pushVel * 0.65, trace.HitPos)
		WriteShoveHarm(owner, ent, self, sprintShove and 2 or 1.25)
		if hg.ChatLog and IsValid(target) and target:IsPlayer() then hg.ChatLog.Emit("shove", owner, target) end
		owner:LagCompensation(false)
		return
	end

	if IsValid(ent) and IsValid(target) and target:IsPlayer() and target ~= owner then
		sound.Play("physics/body/body_medium_impact_soft" .. math.random(1, 7) .. ".wav", trace.HitPos, 75, 110)
	elseif IsValid(ent) and not ent:IsWorld() then
		PlayShoveBodyImpact(trace.HitPos, 72)
	end

	if IsValid(target) and target:IsPlayer() and target ~= owner then
		WriteShoveHarm(owner, target, self, sprintShove and 2 or 1.25)
		if hg.ChatLog then hg.ChatLog.Emit("shove", owner, target) end

		local ragdolled = false

		local heldWep = target:GetActiveWeapon()
		if IsValid(heldWep) and heldWep ~= self and not heldWep.NoDrop and hg.DropWeaponFromImpact and heldWep:GetClass() ~= "weapon_hg_coolhands" and heldWep:GetClass() ~= "weapon_hands_sh" then
			local disarmChance = 0.2
			local rightPos, leftPos = hg.GetWeaponHandPoints(heldWep)
			local hit = trace.HitPos
			if (isvector(rightPos) and rightPos:DistToSqr(hit) < 400) or (isvector(leftPos) and leftPos:DistToSqr(hit) < 400) then
				disarmChance = 0.65
			end
			if sprintShove then disarmChance = math.min(disarmChance * 1.3, 0.9) end
			if math.Rand(0, 1) < disarmChance then hg.DropWeaponFromImpact(target, heldWep, pushVel, 0.7) end
		end

		local victimSprinting = target:KeyDown(IN_SPEED) or (target.IsSprinting and target:IsSprinting())
		local targetWep = target:GetActiveWeapon()
		local victimBlocking = IsValid(targetWep) and targetWep.GetBlocking and targetWep:GetBlocking()
		local victimVel = victimSprinting and target:GetVelocity() * 0.5 or vector_origin
		local ragdollPushVel = pushVel * (victimSprinting and 1.5 or 1) + victimVel

		local baseRagdollChance = 1 / (sprintShove and math.max(math.floor(SHOVE_RAGDOLL_CHANCE * 0.5), 1) or SHOVE_RAGDOLL_CHANCE)
		local strengthMul = math.max(tonumber(owner.strengthMul) or tonumber(owner.MeleeDamageMul) or 1, 0)
		local strengthRagdoll = math.Rand(0, 1) <= math.Clamp(baseRagdollChance * math.sqrt(strengthMul), 0, 1)
		if (victimBlocking or victimSprinting or strengthRagdoll) and hg.TriggerSprintCollisionRagdoll(target, trace, ragdollPushVel) then
			ragdolled = true
			timer.Simple(0, function()
				if not IsValid(target) then return end
				local rag = hg.GetCurrentCharacter(target)
				if not IsValid(rag) or rag == target then return end
				PushRagdoll(rag, trace.PhysicsBone or 0, ragdollPushVel * 0.75, trace.HitPos)
			end)
		end

		if not ragdolled then
			target:SetVelocity(pushVel * 1.2)
			target:ViewPunch(Angle(6, 0, 0))
		end

		if not ragdolled and math.random(SHOVE_STUMBLE_CHANCE) == 1 then
			hg.TriggerSprintCollisionStumble(target, pushVel, sprintShove and 0.9 or 0.65)
		end
	elseif hg.IsStaggerTarget and hg.IsStaggerTarget(ent) then
		local strengthMul = math.max(tonumber(owner.strengthMul) or tonumber(owner.MeleeDamageMul) or 1, 0)
		local floorChance = math.Clamp((1 / (sprintShove and math.max(math.floor(SHOVE_RAGDOLL_CHANCE * 0.5), 1) or SHOVE_RAGDOLL_CHANCE)) * math.sqrt(strengthMul), 0, 1)
		hg.StaggerNPC(ent, pushVel * 1.2, sprintShove and 1.3 or 0.9, floorChance)
	elseif IsValid(ent) then
		local phys = ent:GetPhysicsObject()
		if IsValid(phys) then
			phys:Wake()
			phys:ApplyForceOffset(pushVel * math.min(phys:GetMass(), 12) * 0.7, trace.HitPos)
		end
	elseif trace.Hit and not trace.HitSky then
		PlayShoveBodyImpact(trace.HitPos, 72)
	end

	owner:LagCompensation(false)
end

function SWEP:PrimaryAttack(forcespecial)
	if self.WoundPressure or CLIENT and self:GetNetVar("WoundPressure") then return end
	local owner = self:GetOwner()
	if not IsValid(owner) or owner:InVehicle() or hg.WallBang.Active(owner) then return end
	if (self.attacked or 0) > CurTime() then return end
	local side = "fists_left"
	local rand = math.Round(util.SharedRandom( "fist_Punching", 1, 2 ), 0) == 1
	local twohands = (owner:GetNetVar("carrymass",0) ~= 0 and owner:GetNetVar("carrymass",0) or owner:GetNetVar("carrymass2",0)) > 15

	local inv = owner:GetNetVar("Inventory",{})
	if not inv then return end
	local havekastet = inv["Weapons"] and inv["Weapons"]["hg_brassknuckles"]

	if rand or (CLIENT and (((owner:GetTable().ChatGestureWeight or 0) >= 0.1) or twohands)) or havekastet then
		side = "fists_right"
	end

	local rightUnavailable = hg.GetArmEffectiveness(owner, "rarm") <= 0
	local leftUnavailable = hg.GetArmEffectiveness(owner, "larm") <= 0
	if rightUnavailable and leftUnavailable then return end

	if leftUnavailable then
		rand = true
		side = "fists_right"
	end

	if rightUnavailable then
		rand = false
		side = "fists_left"
	end

	if owner:KeyDown(IN_ATTACK2) and owner.PlayerClassName ~= "sc_infiltrator" and not IsZombieHandsClass(owner.PlayerClassName) then return end
	if owner:GetNetVar("handcuffed",false) or owner:GetNetVar("ducttaped_hands",false) then return end
	local olddown = self:GetNextDown()
	self:SetNextDown(CurTime() + 7)
	if not self:GetFists() then
		self:SetFists(true)
		self:DoBFSAnimation("fists_draw",1)
		self:SetNextPrimaryFire(CurTime() + .35)
		return
	end

	if self:GetBlocking() then return end
	if self.Charging and not forcespecial then return end
	if not forcespecial and self:CanCharge() and owner:KeyDown(IN_USE) then
		self.Charging = true
		self.ChargeStarted = CurTime()
		return
	end
	--if owner:KeyDown(IN_SPEED) then return end

	if not IsFirstTimePredicted() then
		self:DoBFSAnimation(side, clawClasses[owner.PlayerClassName] and 1 or self.JabAnimTime)
		return
	end
	self.attacked = CurTime() + self.SwingGateTime

	local special_attack = (olddown - 5) < CurTime()
	if forcespecial then
		special_attack = true
	end

	if rightUnavailable then
		special_attack = false
	end
	self.SpecialAttackUntil = forcespecial and special_attack and (CurTime() + 0.6) or 0

	if self.IsLocal and self:IsLocal() then
		ViewPunch(special_attack and Angle(0, 0, 0) or Angle((-1), -(rand and 2 or -2), (rand and 6 or -6)))
		//ViewPunch2(special_attack and Angle(5, -2, 2) or Angle((-1), -(rand and 2 or -2), (rand and 6 or -6)))
		if special_attack then
			timer.Simple(0.06, function()
				ViewPunch(Angle(-15, 2, 2))
			end)
		end
	end

	if CLIENT and self.IsLocal and not self:IsLocal() or owner.PlayerClassName == "headcrabzombie" then
		if CLIENT and self.IsLocal and not self:IsLocal() and owner.PlayerClassName == "headcrabzombie" then
			owner:AnimRestartGesture(GESTURE_SLOT_ATTACK_AND_RELOAD, ACT_GMOD_GESTURE_RANGE_ZOMBIE, true)
		else
			addHandsGestureSafe(owner, (special_attack or rand) and "range_fists_r" or "range_fists_l")
		end
	end

	self:UpdateNextIdle()

	local strikingArm = rand and "rarm" or "larm"
	local armSpeedMul = Lerp(hg.GetArmEffectiveness and hg.GetArmEffectiveness(owner, strikingArm) or 1, 0.35, 1)
	local combat = hg.GetCombatCondition and hg.GetCombatCondition(owner) or nil
	armSpeedMul = armSpeedMul * (combat and (combat.speed or combat.tempo) or 1)
	self:SetNextPrimaryFire(CurTime() + self.SwingCooldown / math.max(armSpeedMul, 0.1) * math.Clamp((180 - owner.organism.stamina[1]) / 90,1,2) + (math.max(special_attack and 0.5 or 0, clawClasses[owner.PlayerClassName] or 0)))
	self:SetNextSecondaryFire(CurTime() + self.SwingCooldown / math.max(armSpeedMul, 0.1) + (math.max(special_attack and 0.5 or 0, clawClasses[owner.PlayerClassName] or 0)))
	self:SetLastShootTime(CurTime())
	if SERVER and owner.organism and owner.organism.stamina then owner.organism.stamina.subadd = owner.organism.stamina.subadd + (special_attack and HEAVY_PUNCH_STAMINA_COST or LIGHT_PUNCH_STAMINA_COST) * (combat and combat.exertion or 1) * hg.GetArmEffortMul(owner.organism, {strikingArm}) end
	if rand then
		self.swingBackRightEnd = CurTime() + self.SwingBackDuration
		self.swingBackLeftEnd = CurTime()
	else
		self.swingBackLeftEnd = CurTime() + self.SwingBackDuration
		self.swingBackRightEnd = CurTime()
	end

	local snd, pitch = "weapons/slam/throw.wav", math.random(110, 120)
	if owner.PlayerClassName == "headcrabzombie" then
		snd, pitch = "npc/zombie/claw_miss"..math.random(2)..".wav", math.random(95, 110)
	end
	if owner.PlayerClassName == "furry" then
		local Ent = WhomILookinAt(owner, .3, 45)
		if IsValid(Ent) then
			local ent_org = Ent.organism -- ServerLog: Mr. Point: я люблю плывиски mrrrph~~
			if ent_org and ent_org.owner.PlayerClassName == "furry" then
				if (owner.cooldownlick or 0) < CurTime() and SERVER then
					owner.cooldownlick = CurTime() + 1

					ent_org.avgpain = math.Approach(ent_org.avgpain, 0, 15)
					ent_org.painadd = math.Approach(ent_org.painadd, 0, 15)

					owner:EmitSound("zbattle/furry/lick"..math.random(3)..".wav")
					self:SetNextPrimaryFire(CurTime() + .5)
				end

				//self:SetFists(false)
				return
			else
				if SERVER then sound.Play(snd, self:GetPos(), 65, pitch) end
			end
		else
			if SERVER then sound.Play(snd, self:GetPos(), 65, pitch) end
		end
	else
		if SERVER then sound.Play(snd, self:GetPos(), 65, pitch) end
	end

	if SERVER then
		local attackTime = self.AttackTime or 0
		if attackTime > 0 then
			local attackOwner = owner
			timer.Simple(attackTime, function()
				if not IsValid(self) then return end
				if not IsValid(attackOwner) then return end
				if self:GetOwner() ~= attackOwner then return end
				if attackOwner:GetActiveWeapon() ~= self then return end
				self:AttackFront(special_attack, rand)
			end)
		else
			self:AttackFront(special_attack, rand)
		end
	end

	if special_attack then
		self:DoBFSAnimation("fists_uppercut",1)
	else
		self:DoBFSAnimation(side, clawClasses[owner.PlayerClassName] and 1 or self.JabAnimTime)
	end
end

local concrete = {
	"physics/concrete/boulder_impact_hard1.wav",
	"physics/concrete/boulder_impact_hard2.wav",
	"physics/concrete/boulder_impact_hard3.wav",
	"physics/concrete/boulder_impact_hard4.wav"
}

local vent = {
	"doors/vent_open1.wav",
	"doors/vent_open2.wav",
	"doors/vent_open3.wav"
}

function SWEP:AttackFront(special_attack, rand)
	if CLIENT then return end
	local owner = self:GetOwner()
	--self.PenetrationCopy = -(-self.Penetration) -- это как
	owner:LagCompensation(true)
	local Ent, HitPos, _, physbone, trace = WhomILookinAt(owner, .3, special_attack and 35 or 45)
	if clawClasses[owner.PlayerClassName] then
		local pos = hg.eye(owner)
		trace = util.TraceHull({
			start = pos,
			endpos = pos + owner:GetAimVector() * self.ReachDistance,
			filter = {owner, hg.GetCurrentCharacter(owner)},
			mins = trMinsClaws,
			maxs = trMaxsClaws,
		})
		Ent = trace.Entity
		HitPos = trace.HitPos
	else
		local pos = hg.eye(owner)
		trace = util.TraceHull({
			start = pos,
			endpos = pos + owner:GetAimVector() * self.ReachDistance,
			filter = {owner, hg.GetCurrentCharacter(owner)},
			mins = trMins,
			maxs = trMaxs,
		})
		Ent = trace.Entity
		HitPos = trace.HitPos
	end

	local isZomb = owner.PlayerClassName == "headcrabzombie"
	local AimVec = owner:GetAimVector()
	if IsValid(Ent) or (Ent and Ent.IsWorld and Ent:IsWorld()) then
		local inv = owner:GetNetVar("Inventory",{})
		local havekastet = inv["Weapons"] and inv["Weapons"]["hg_brassknuckles"]
		local SelfForce, Mul = 150, 1 * (havekastet and 1.7 or 1)

		if clawClasses[owner.PlayerClassName] and hgIsDoor(Ent) then
			if (Ent.Clawed or 0) > (isZomb and math.random(6, 12) or math.random(15, 30)) then
				hgBlastThatDoor(Ent,self:GetOwner():GetAimVector() * 50 + self:GetOwner():GetVelocity())
			else
				sound.Play(vent[math.random(#vent)], HitPos, 90, math.random(90, 110), 1)
				sound.Play("physics/wood/wood_crate_impact_hard" .. math.random(4) .. ".wav", HitPos, 90, math.random(90, 110), 1)
			end
			Ent.Clawed = (Ent.Clawed or 0) + 1
		elseif self:IsEntSoft(Ent) then
			SelfForce = 25
			if Ent:IsPlayer() and IsValid(Ent:GetActiveWeapon()) and Ent:GetActiveWeapon().GetBlocking and Ent:GetActiveWeapon():GetBlocking() and not RagdollOwner(Ent) then
				local snd = "Flesh.ImpactSoft"
				if isZomb then
					snd = "npc/zombie/claw_strike"..math.random(3)..".wav"
				elseif owner.PlayerClassName == "furry" then
					snd = "pwb/weapons/knife/hit"..math.random(4)..".ogg"
				end
				sound.Play(snd, HitPos, 65, math.random(90, 110))
				if owner:IsBerserk() then
					sound.Play("zbattle/berserk/unarmed" .. math.random(1, 9) .. ".wav", HitPos, 90, math.random(90, 110), 0.1 + owner.organism.berserk / 2)
				end
			else
				local snd = "Flesh.ImpactHard"
				if isZomb then
					snd = "npc/zombie/claw_strike"..math.random(3)..".wav"
				elseif owner.PlayerClassName == "furry" then
					snd = "pwb/weapons/knife/hit"..math.random(4)..".ogg"
				end
				sound.Play(snd, HitPos, 65, math.random(90, 110))
				if owner:IsBerserk() then
					sound.Play("zbattle/berserk/unarmed" .. math.random(1, 9) .. ".wav", HitPos, 90, math.random(90, 110), 0.1 + owner.organism.berserk / 2)
				end
			end
			if clawClasses[owner.PlayerClassName] then
				hg.BloodDecal(HitPos + owner:EyeAngles():Forward() * -1,HitPos - owner:EyeAngles():Forward() * -1)
				timer.Simple(0,function()
					local effectdata2 = EffectData()
					effectdata2:SetNormal(owner:EyeAngles():Forward() * -1)
					effectdata2:SetStart(HitPos + owner:EyeAngles():Forward() * -1)
					effectdata2:SetMagnitude(1)
					util.Effect("zippy_impact_flesh",effectdata2)
					Mul = Mul + 7.5
				end)
			end
		else
			local snd = "Flesh.ImpactSoft"
			if isZomb then
				snd = "npc/zombie/claw_strike"..math.random(3)..".wav"
			elseif owner.PlayerClassName == "furry" then
				snd = "pwb/weapons/knife/hitwall.wav"
			end
			sound.Play(snd, HitPos, 65, math.random(90, 110))
			if owner:IsBerserk() then
				sound.Play(concrete[math.random(#concrete)], HitPos, 90, math.random(90, 110), 0.1 + owner.organism.berserk / 2)
				util.Decal("Rollermine.Crater",HitPos + owner:EyeAngles():Forward() * -1,HitPos - owner:EyeAngles():Forward() * -1, Ent)
			end
		end

		if isZomb then
			self.DamageMul = special_attack and 1.6 or 3
		end

		local DamageAmt = (math.random(3, 5) * (special_attack and 3 or 1)) * (self.DamageMul or 1) * MELEE_IMPACT_DAMAGE_MULT
		Ent:PrecacheGibs()

		Mul = Mul * (owner.MeleeDamageMul or 1) * Lerp(self:GetArmDamageMultiplier(rand and "rarm" or "larm"), 0.3, 1)

		if Ent:IsPlayer() and IsValid(Ent:GetActiveWeapon()) and Ent:GetActiveWeapon().GetBlocking then
			Mul = Mul * (self:GetBlocking() and 0.5 or 1)
		end

		if owner.organism.superfighter then
			Mul = Mul * 5 * self.Penetration
			if Ent.organism then
				Ent.organism.immobilization = 10
			end
		end

		if owner:IsBerserk() then
			Mul = Mul * (1 + owner.organism.berserk * 5) * self.Penetration
			if Ent.organism then
				Ent.organism.immobilization = 1
			end
		end

		if owner.organism then
			Mul = Mul * (1 + math.Clamp(owner.organism.anger or 0, 0, 1) * 0.18)
		end

		Mul = Mul * self:BlockingLogic(Ent, Mul, 0, trace)
		local physicalMul = Mul
		if owner.organism and (owner.organism.fury13 or 0) > 0 then
			local combatMul = GetCombatStrengthMul(owner)
			if combatMul > 0 then
				physicalMul = Mul * math.min(1, GetThrowStrengthMul(owner) / combatMul)
			end
		end
		
		local glass = false
		if string.find(Ent:GetClass(), "break") and Ent:GetBrushSurfaces()[1] and string.find(Ent:GetBrushSurfaces()[1]:GetMaterial():GetName(), "glass") then
			glass = true
		end

		local Dam = DamageInfo()
		Dam:SetAttacker(owner)
		Dam:SetInflictor(self)
		Dam:SetDamage(DamageAmt * Mul * 0.75 * (clawClasses[owner.PlayerClassName] and 5 or 1))
		Dam:SetDamageForce(AimVec * physicalMul ^ 2)
		Dam:SetDamageType((clawClasses[owner.PlayerClassName] or (Ent:GetClass() == "func_breakable_surf")) and DMG_SLASH or DMG_CLUB)
		Dam:SetDamagePosition(HitPos)
		if hg.SetMeleeDamageContact then hg.SetMeleeDamageContact(self, Ent, trace) end
		local lightPunch = not special_attack and not clawClasses[owner.PlayerClassName] and not owner.organism.superfighter and not owner:IsBerserk()
		if self.MeleeDamageContact then
			self.MeleeDamageContact.light = lightPunch
			self.MeleeDamageContact.heavy = not lightPunch
		end
		if lightPunch and hg.TakeLightHit then hg.TakeLightHit(Ent, Dam) else Ent:TakeDamageInfo(Dam) end
		if hg.ClearMeleeDamageContact then hg.ClearMeleeDamageContact(self) end

		if glass and Ent:Health() <= 0 then
			hg.organism.AddWoundManual(owner, math.Rand(50,75) * 0.5, vector_origin, AngleRand(), owner:LookupBone("ValveBiped.Bip01_"..(rand and "R" or "L").."_Hand"), CurTime())
		end

		local Phys = Ent:IsPlayer() and Ent:GetPhysicsObject() or Ent:GetPhysicsObjectNum(physbone or 0)

		if Ent:IsPlayer() then
			Ent:ViewPunch(Angle(special_attack and -45 or -5,0,0))
		end

		if IsValid(Phys) then
			if Ent:IsPlayer() then
				Ent:SetVelocity(AimVec * SelfForce * 1.5 * (owner.organism.superfighter and 2 or 1) * (isZomb and 4 or 1) * GetThrowStrengthMul(owner))
			end
			Phys:ApplyForceOffset(AimVec * 5000 * physicalMul * (isZomb and 3 or 1), HitPos)
			if owner.organism and (owner.organism.fury13 or 0) > 0 then
				ProtectThrownRagdoll(Ent)
			end
			owner:SetVelocity(AimVec * SelfForce * .8 * (owner.organism.superfighter and 2 or 1) * (isZomb and 2 or 1) * (1 + owner.organism.berserk / 10))
		end
	end

	owner:LagCompensation(false)
end

heldents = heldents or {}

function hg.RemoveCarryEnt2(ent)
	heldents[ent] = nil

	ent.rememberedang = nil
	ent.oldaddang = nil
	ent.addang = nil

	if IsValid(ent) then
		if ent:GetCustomCollisionCheck() then
			--ent:SetCustomCollisionCheck(false)
			--ent:CollisionRulesChanged()
		end
	end

	ent:RemoveCallOnRemove("removenasral")
end

function hg.SetCarryEnt2(ply, ent, bone, mass, carrypos, targetpos, targetang, dist)
	if not IsValid(ent) then
		local ent2 = ply:GetNetVar("carryent2")

		if IsValid(ent2) then
			hg.RemoveCarryEnt2(ent2)
		end

		ply:SetNetVar("carryent2",nil)
		ply:SetNetVar("carrybone2",nil)
		ply:SetNetVar("carrymass2",nil)
		ply:SetNetVar("carrypos2",nil)
	else
		if not heldents[ent:EntIndex()] then
			local physnum = ent:TranslateBoneToPhysBone(bone)
			local phys = bone ~= -1 and ent:GetPhysicsObjectNum(physnum) or ent:GetPhysicsObject()

			ent:CallOnRemove("removenasral",function()
				ply:SetNetVar("carryent2",nil)
				ply:SetNetVar("carrybone2",nil)
				ply:SetNetVar("carrymass2",nil)
				ply:SetNetVar("carrypos2",nil)
			end)

			ent.rememberedang = nil
			ent.oldaddang = nil
			ent.addang = nil

			ply:SetNetVar("carryent2", ent)
			ply:SetNetVar("carrybone2", physnum)
			ply:SetNetVar("carrymass2", mass)
			ply:SetNetVar("carrypos2", carrypos)

			if not ent:GetCustomCollisionCheck() then
				hg.SafeSetCustomCollisionCheck(ent, true)
				hg.SafeCollisionRulesChanged(ent)
			end

			local dist = dist or phys:GetPos():Distance(ply:EyePos())

			local targetpos, _ = WorldToLocal(targetpos or (ply:GetAimVector() * dist + ply:EyeAngles():Up() * 10 + ply:GetShootPos()), angle_zero, ply:EyePos(), ply:EyeAngles())

			local ang = ply:EyeAngles()
			ang[3] = 0
			local _, targetang = WorldToLocal(vector_origin, targetang or phys:GetAngles(), vector_origin, ang)

			heldents[ent:EntIndex()] = {ent, ply, dist, targetpos, bone ~= -1 and physnum or 0, carrypos, targetang}
		end
	end
end

function SWEP:Reload()
	if not IsFirstTimePredicted() then return end

	local owner = self:GetOwner()
	local ent = self:GetCarrying()

	if SERVER and IsValid(ent) and ent:GetClass() == "prop_ragdoll" and self.CarryBone != nil then
		local ply2 = RagdollOwner(ent) or ent
		if not ply2.noHead and ply2.organism then
			local boneId = ent:TranslatePhysBoneToBone(self.CarryBone)
			local boneName = ent:GetBoneName(boneId)
			if boneName == "ValveBiped.Bip01_Head1" then
				self:StartPulseCheck(owner, ply2.organism)
				return
			end
		end
	end

	if self:GetOwner().PlayerClassName ~= "headcrabzombie" then
		self:SetFists(false)
		self:SetBlocking(false)
	end

	if SERVER then
		local org = owner.organism
		if org and (org.larmamputated or org.rarmamputated) then
			-- Single arm amputated: cannot passive-hold and equip something else at the same time
			return
		end

		local target,_ = WorldToLocal(self:GetOwner():GetAimVector() * (self.CarryDist or 50) + self:GetOwner():GetShootPos(),angle_zero,self:GetOwner():EyePos(),self:GetOwner():EyeAngles())

		if IsValid(ent) then
			local owner = self:GetOwner()
			local bon = self.CarryEnt:TranslatePhysBoneToBone(self.CarryBone)
			local bone = self.CarryEnt:GetBoneName(bon)
			local phys = self.CarryEnt:GetPhysicsObjectNum(self.CarryBone)

			if ((bone ~= "ValveBiped.Bip01_L_Hand") and (bone  ~= "ValveBiped.Bip01_R_Hand") and (bone ~= "ValveBiped.Bip01_Head1")) then
				if not heldents[ent:EntIndex()] then
					hg.SetCarryEnt2(owner, ent, bon, phys:GetMass(), self.CarryPos, owner:GetAimVector() * (self.CarryDist or 50) + owner:GetShootPos())
				else
					--hg.SetCarryEnt2(owner)
				end
			end

			--self:SetCarrying()
		end
	end
end

if SERVER then
	local angZero = Angle(0, 0, 0)
	hook.Add("Think", "held-entities", function()
		heldents = heldents or {}
		for i, tbl in pairs(heldents) do
			if not tbl or not IsValid(tbl[1]) then
				if IsValid(tbl[2]) then
					hg.SetCarryEnt2(tbl[2])
				end
				heldents[i] = nil

				continue
			end

			local ent, ply, dist, target, bone, pos, lang = tbl[1], tbl[2], tbl[3], tbl[4], tbl[5], tbl[6], tbl[7]
			local phys = ent:GetPhysicsObjectNum(bone)

			if not IsValid(phys) or not IsValid(ply) or not IsValid(ent) or not ply:Alive() or (ply:GetGroundEntity() == ent) or (ply:GetEntityInUse() == ent) or ply:KeyPressed(IN_RELOAD) then
				hg.SetCarryEnt2(ply)
				heldents[i] = nil

				continue
			end

			local wep = ply:GetActiveWeapon()
			if wep.GetCarrying and wep:GetCarrying() == ent then continue end

			if ply:KeyDown(IN_USE) then
				if not ent.rememberedang or not ent.oldaddang then
					ent.oldaddang = ent.addang or Angle(0,0,0)
					ent.rememberedang = ply:EyeAngles()
				end

				local _,ang = WorldToLocal(vector_origin, ply:EyeAngles(), vector_origin, ent.rememberedang)
				ent.addang = ang + ent.oldaddang
				ent.addang[1] = math.Clamp(ent.addang[1],-80,80)
				ent.addang[2] = math.Clamp(ent.addang[2],-80,80)
				ent.addang[3] = math.Clamp(ent.addang[3],-80,80)
				ent.rememberedang[1] = math.Clamp(ent.rememberedang[1],ply:EyeAngles()[1] - 40,ply:EyeAngles()[1] + 40)
				ent.rememberedang[2] = math.Clamp(ent.rememberedang[2],ply:EyeAngles()[2] - 40,ply:EyeAngles()[2] + 40)
				ent.rememberedang[3] = math.Clamp(ent.rememberedang[3],ply:EyeAngles()[3] - 40,ply:EyeAngles()[3] + 40)
			else
				ent.oldaddang = ent.addang or Angle(0,0,0)
				ent.rememberedang = ply:EyeAngles()
			end

			local TargetPos = phys:GetPos()
			if ent:IsRagdoll() then
				TargetPos = LocalToWorld(pos, angle_zero, phys:GetPos(), phys:GetAngles())
			else
				TargetPos = ent:LocalToWorld(pos)
			end

			local target,_ = LocalToWorld(target,angle_zero,ply:EyePos(),(ent.rememberedang or ply:EyeAngles()) - (not ply:KeyDown(IN_USE) and ent.addang or ent.oldaddang or angle_zero))
			if not ent:IsRagdoll() and hg.ResolveEquipmentClearance then
				local origin = ent:GetPos()
				local resolved = hg.ResolveEquipmentClearance(ent, ply, ent:GetModel(), origin + target - TargetPos, ent:GetAngles(), ent:GetModelScale())
				target = resolved - origin + TargetPos
			end
			local vec = target - TargetPos
			local len, mul = vec:Length(), phys:GetMass()

			vec:Normalize()

			if (ply.organism and ply.organism.superfighter) then
				mul = mul * 5
			end

			if (ply.organism and ply:IsBerserk()) then
				mul = mul * (1 + ply.organism.berserk / 5)
			end

			local avec = vec * len * 8 - phys:GetVelocity()

			local Force = avec * mul
			local ForceMagnitude = math.min(Force:Length(), 3000) * (1 / math.max(phys:GetVelocity():Dot(vec) / 25, 1))

			Force = Force:GetNormalized() * ForceMagnitude
			phys:Wake()

			local maxlen = 100 * (ply.organism.superfighter and 2 or 1) * (1 + ply.organism.berserk) * (1 + ply.organism.noradrenaline)
			if len > maxlen then
				hg.SetCarryEnt2(ply)
				heldents[i] = nil

				continue
			end
	
			ent:SetPhysicsAttacker(ply, 15)

			Force = Force:GetNormalized() * ForceMagnitude

			--ply:SetLocalVelocity(ply:GetVelocity() - (avec - velo / 2))

			local ang = (ent.rememberedang or ply:EyeAngles()) - (ent.oldaddang or angle_zero)
			ang[3] = 0
			local _,huy = WorldToLocal(vector_origin,phys:GetAngles(),vector_origin,ang)
			local _,needed_ang = WorldToLocal(vector_origin,lang,vector_origin,huy)

			local vec = Vector(0,0,0)
			vec[3] = needed_ang[2]
			vec[1] = needed_ang[3]
			vec[2] = needed_ang[1]

			if tbl[6] then
				phys:ApplyForceOffset(Force, TargetPos)
			else
				phys:ApplyForceCenter(Force)
			end

			phys:ApplyForceCenter(Vector(0, 0, mul))
			local m2 = 1 / phys:GetMass() * math.min(phys:GetMass(), 5)
			phys:AddAngleVelocity(-phys:GetAngleVelocity() * m2 + vec / 1 * (ent:IsRagdoll() and 1 or 1) * m2)

			if wep.GetCarrying and ply:KeyDown(IN_ATTACK) then
				phys:ApplyForceCenter(ply:GetAimVector() * math.min(5000, phys:GetMass() * 800))
				ProtectThrownRagdoll(ent)
				hg.SetCarryEnt2(ply)
				heldents[i] = nil
			end
		end
	end)
end

if SERVER then
	hook.Add( "StartCommand", "tuda-suda-hahaha", function( ply, cmd )
		local whl = cmd:GetMouseWheel()
		if ( whl != 0 ) then
			if IsValid(ply:GetNetVar("carryent2")) then
				local ent = ply:GetNetVar("carryent2")
				local target = heldents[ent:EntIndex()][4]
				local targetLen = target:LengthSqr()

				if (targetLen > 40*40 and whl > 0) or (targetLen < 10 * 10 and whl < 0) then return end
				heldents[ent:EntIndex()][4] = target + target:Angle():Forward() * whl * 2
			end
		end
	end )
end

function SWEP:DoBFSAnimation(anim, time, slowmo, force_local)
	if CLIENT and IsValid(self:GetWM()) then
		local mdl = self:GetWM()
		local seq = anim
		if isstring(seq) then
			seq = mdl:LookupSequence(seq)
		end
		if isnumber(seq) and seq >= 0 and (not mdl.GetSequenceCount or seq < mdl:GetSequenceCount()) then
			mdl:SetSequence(seq)
			mdl.ZCAnimAssigned = true
		end
		self.animtime = CurTime() + time
		self.animduration = time
		self.slowmoanim = slowmo and time or nil
	end
	if SERVER then
                local owner = self:GetOwner()
                local pos = IsValid(owner) and owner:GetPos() or self:GetPos()
		net.Start("play_anim")
		net.WriteEntity(self)
		net.WriteString(anim)
		net.WriteFloat(time)
		net.WriteBool(slowmo == true)
		net.WriteBool(force_local == true)
                net.SendPVS(pos)
	end
end

if CLIENT then
	net.Receive("play_anim",function()
		local self = net.ReadEntity()
		local anim = net.ReadString()
		local time = net.ReadFloat()
		local slowmo = net.ReadBool()
		local force_local = net.ReadBool()
		if not IsValid(self) then return end
		if force_local or (self.IsLocal and not self:IsLocal()) then
			if not self.DoBFSAnimation then return end
			self:DoBFSAnimation(anim, time, slowmo)
			if anim == "fists_left" or anim == "fists_right" or anim == "fists_uppercut" then
				local owner = self:GetOwner()
				if CLIENT and self.IsLocal and not self:IsLocal() and owner.PlayerClassName == "headcrabzombie" then
					owner:AnimRestartGesture(GESTURE_SLOT_ATTACK_AND_RELOAD, ACT_GMOD_GESTURE_RANGE_ZOMBIE, true)
				else
					addHandsGestureSafe(owner, anim == "fists_left" and "range_fists_l" or "range_fists_r")
				end
			end
		end
	end)
else
	util.AddNetworkString("play_anim")
end

function SWEP:UpdateNextIdle()
	self:SetNextIdle(CurTime() + 0.5)
end

function SWEP:IsEntSoft(ent)
	return ent:IsNPC() or ent:IsPlayer() or hg.RagdollOwner(ent) or ent:IsRagdoll()
end

hook.Add("ShouldCollide","CustomCollisions",function(ent1,ent2)
	if !IsValid(ent1) or !IsValid(ent2) then return end

	if ent2:IsPlayer() and ent1:IsRagdoll() then
		if (IsValid(ent2:GetNetVar("carryent")) and ent2:GetNetVar("carryent") == ent1) or (IsValid(ent2:GetNetVar("carryent2")) and ent2:GetNetVar("carryent2") == ent1) then
			return false
		end
	end
end)

function SWEP:Animation()
	local owner = self:GetOwner()

	if IsValid(owner.FakeRagdoll) then return end

	if owner:GetNetVar("handcuffed",false) then
	end

	if SERVER then
		if not self:GetBlocking() and self:GetFists() then
		end
	end

	if CLIENT and LocalPlayer() != self:GetOwner() then return end
	if SERVER then return end
	if CLIENT and GetViewEntity() != LocalPlayer() then return end
end

function SWEP:Holster( wep )
	self:StopWoundPressure()
	if not IsFirstTimePredicted() then return true end
	local owner = self:GetOwner()

	if owner:GetNetVar("handcuffed",false) then return false end

	if owner.PlayerClassName == "headcrabzombie" then
		return false
	end

	return true
end

if SERVER then
	local function GetAfflictionHands(ply)
		local class = hg.GetHandsWeaponClass and hg.GetHandsWeaponClass(ply) or "weapon_hands_sh"
		local wep = ply:GetWeapon(class)

		if not IsValid(wep) then
			wep = ply:Give(class)
		end

		return wep, class
	end

	concommand.Add("mcd_admire", function(ply, cmd, args)
		if not IsValid(ply) then return end
		if (ply.mcd_admire_cooldown or 0) > CurTime() then return end
		
		local isAdmiring = not ply:GetNWBool("mcd_admiring", false)
		if args[1] == "cancel" then isAdmiring = false end
		ply:SetNWBool("mcd_admiring", isAdmiring)
		ply.mcd_admire_cooldown = CurTime() + 1.5 -- Prevent spam
		
		if isAdmiring then
			local hands, handsClass = GetAfflictionHands(ply)
			if not IsValid(hands) then return end
			ply:SelectWeapon(handsClass)
			
			timer.Simple(0.1, function()
				if IsValid(ply) and IsValid(ply:GetActiveWeapon()) and ply:GetActiveWeapon():GetClass() == handsClass then
					local wep = ply:GetActiveWeapon()
					if wep.StartAfflictionAnimation then
						wep:StartAfflictionAnimation()
					else
						wep:SetFists(true)
						wep.admire_started = CurTime()
						wep:DoBFSAnimation("seq_admire", 5, true, true)
					end
					
					-- Ensure animation doesn't get interrupted
					wep:SetNextPrimaryFire(CurTime() + 10)
					wep:SetNextSecondaryFire(CurTime() + 10)
				end
			end)
		else
			local handsClass = hg.GetHandsWeaponClass and hg.GetHandsWeaponClass(ply) or "weapon_hands_sh"
			if IsValid(ply) and IsValid(ply:GetActiveWeapon()) and ply:GetActiveWeapon():GetClass() == handsClass then
				local wep = ply:GetActiveWeapon()
				
				wep:SetNextPrimaryFire(CurTime() + 1.5)
				wep:SetNextSecondaryFire(CurTime() + 1.5)
				
				if wep.StopAfflictionAnimation then
					wep:StopAfflictionAnimation()
				else
					-- If they cancelled it, reverse the animation to put the hands away
					wep.slowmoanim = nil
					wep.animtime = CurTime()
					wep:DoBFSAnimation("fists_draw", 1, false, true)
				end
			end
		end
	end)

	hook.Add("PlayerSwitchWeapon", "mcd_admire_prevent_switch", function(ply, oldWep, newWep)
		local handsClass = hg.GetHandsWeaponClass and hg.GetHandsWeaponClass(ply) or "weapon_hands_sh"
		if ply:GetNWBool("mcd_admiring", false) and IsValid(newWep) and newWep:GetClass() ~= handsClass then
			return true -- Prevent switching to anything other than hands
		end
	end)
end

if CLIENT then
	hook.Add("CreateMove", "mcd_admire_lock", function(cmd)
		local ply = LocalPlayer()
		if not IsValid(ply) then return end
		if ply:GetNWBool("mcd_admiring", false) and not ply.mcd_admire_local_cancel and not IsValid(ply.FakeRagdoll) and not IsValid(ply:GetNWEntity("FakeRagdoll")) then
			if not ply.mcd_admire_yaw then
				ply.mcd_admire_yaw = ply:EyeAngles().y
			end
			local targetAng = Angle(75, ply.mcd_admire_yaw, 0) -- Look more down (75 degrees)
			local curAng = cmd:GetViewAngles()
			local newAng = LerpAngle(FrameTime() * 3, curAng, targetAng)
			cmd:SetViewAngles(newAng)
			cmd:ClearMovement()
			cmd:ClearButtons()
		else
			ply.mcd_admire_yaw = nil
		end
	end)

end

-- hook.Add("IKPoleRightArm", "HandsPoles", function(ply, ent)
-- 	local wep = ply.GetActiveWeapon and ply:GetActiveWeapon() or false
-- 	if wep and IsValid(wep) then
-- 		local mdl = wep.GetWM and IsValid(wep:GetWM()) and wep:GetWM() or false
-- 		if mdl then
-- 			local rh = mdl:LookupBone("ValveBiped.Bip01_R_Forearm")
-- 			if not rh then return end
-- 			local rhmat = mdl:GetBoneMatrix(rh)
-- 			if rhmat then
-- 				return rhmat:GetTranslation()
-- 			end
-- 		end
-- 	end
-- end)

-- hook.Add("IKPoleLeftArm", "HandsPoles", function(ply, ent)
-- 	local wep = ply.GetActiveWeapon and ply:GetActiveWeapon() or false
-- 	if wep and IsValid(wep) then
-- 		local mdl = wep.GetWM and IsValid(wep:GetWM()) and wep:GetWM() or false
-- 		if mdl then
-- 			local lh = mdl:LookupBone("ValveBiped.Bip01_L_Forearm")
-- 			if not lh then return end
-- 			local lhmat = mdl:GetBoneMatrix(lh)
-- 			if lhmat then
-- 				return lhmat:GetTranslation()
-- 			end
-- 		end
-- 	end
-- end)
