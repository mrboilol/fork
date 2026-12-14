if SERVER then AddCSLuaFile() end
SWEP.Base = "weapon_bandage_sh"
SWEP.BandageTPIK = false
SWEP.PrintName = "Bloodbag"
SWEP.Instructions = "A plastic bag containing neccesary instruments to acknowledge blood and transfuse it. Can be used to help with large blood loss. In drainage mode it works as a decompression needle and clears blood from the chest."
SWEP.Category = "ZCity Medicine"
SWEP.Spawnable = true
SWEP.Primary.Wait = 1
SWEP.Primary.Next = 0
SWEP.HoldType = "slam"
SWEP.ViewModel = ""
SWEP.WorldModel = "models/zcity/medical/iv_blood.mdl"
SWEP.EmptyWorldModel = "models/zcity/medical/iv_empty.mdl"
SWEP.BagVolume = 500
if CLIENT then
	SWEP.WepSelectIcon = Material("largebloodbag.png")
	SWEP.IconOverride = "entities/weapon_largebloodbag.png"
	SWEP.BounceWeaponIcon = false
end
SWEP.AutoSwitchTo = false
SWEP.AutoSwitchFrom = false
SWEP.Slot = 3
SWEP.SlotPos = 1
SWEP.WorkWithFake = true
SWEP.offsetVec = Vector(4, -3, -1)
SWEP.offsetAng = Angle(-80, 190, 180)
SWEP.modeNames = {
	[1] = "blood"
}

SWEP.ofsV = Vector(-1,3,11)
SWEP.ofsA = Angle(-0,-90,90)

function SWEP:SetupDataTablesAdd()
	self:NetworkVar( "Bool", 0, "HasBlood" )
end

function SWEP:InitializeAdd()
	self:SetHold(self.HoldType)

	self.modeValues = {
		[1] = 0
	}

	if SERVER then
		local salineRoll = 10
		local roll = math.random(hg.SpawningFromMenu and salineRoll + 1 or 1, 100)
		if self.SpawnWithSaline or roll <= salineRoll then
			self.bloodtype = "saline"
			self.modeValues[1] = math.min(500 / self.BagVolume, 1)
			self:SetNetVar("mode", 1)
		elseif roll <= 75 then
			self.bloodtype = "o-"
			self.modeValues[1] = 1
		elseif roll <= 95 then
			self.bloodtype = nil
			self.modeValues[1] = 0
		else
			local types = {"o+", "a-", "a+", "b-", "b+", "ab-", "ab+"}
			self.bloodtype = types[math.random(#types)]
			self.modeValues[1] = 1
		end
		if self.modeValues[1] > 0 and self.bloodtype ~= "saline" then
			self.bloodph = hg.organism.AcidBase.RollBagPh()
			self.bacteria = hg.organism.Infection.RollBagBacteria(self.bloodph)
		end
	end
end

SWEP.modeValuesdef = {
	[1] = {1,true},
}

SWEP.showstats = true
SWEP.StatsFont = "ZCity_Tiny"

SWEP.modeNames2 = {
	[1] = "give blood",
	[2] = "take blood",
	[3] = "drainage / needle"
}

function SWEP:GetInfo()
	if not IsValid(self) then
		local modevalues = {}
		for i,val in ipairs(self.modeValuesdef) do
			modevalues[i] = istable(val) and val[1] or val
		end
		if self.SpawnWithSaline then modevalues.bloodtype = "saline" end
		return modevalues
	end
	local tblcopy = table.Copy(self.modeValues)
	tblcopy.bloodtype = self.bloodtype
	tblcopy.bloodph = self.bloodph
	tblcopy.bacteria = self.bacteria
	return tblcopy
end

function SWEP:SetInfo(info)
	self.modeValues = {math.Clamp(tonumber(info[1]) or 0, 0, 1)}
	local filled = self.modeValues[1] > 0
	self.bloodtype = filled and (info.bloodtype or (self.SpawnWithSaline and "saline" or "o-")) or nil
	self.bloodph = filled and self.bloodtype ~= "saline" and tonumber(info.bloodph) or nil
	self.bacteria = filled and self.bloodtype ~= "saline" and tonumber(info.bacteria) or nil
	self:SetNetVar("modeValues", self.modeValues)
	self:SetNetVar("type", self.bloodtype)
	self:SetNetVar("mode", self.bloodtype == "saline" and 1 or 2)
end

function SWEP:OwnerChanged()
	local owner = self:GetOwner()
	if IsValid(owner) and owner:IsNPC() then
		self:SpawnGarbage()
		self:NPCHeal(owner, 0.3, "zcity/healing/bloodbag_spear_0.ogg")
	end
end

local math = math
local maxTransfusionBlood = hg and hg.organism and hg.organism.MAX_TRANSFUSION_BLOOD or 6500

local drainKarmaThreshold = 250
local drainKarmaPerMl = 0.04
local drainClearCooldown = 5
local punctureChance = 0.25

if SERVER then
	local function infuseBag(self, ent)
		local org = ent.organism
		local stored = self.modeValues[1] * self.BagVolume
		local dose = math.min(stored, FrameTime() * 750 * math.max((org.pulse or 70) / 70, 0.3))
		if self.bloodtype == "saline" then return hg.organism.InfuseSaline(org, dose), true end

		local compatible = hg.organism.bloodtypes[self.bloodtype or "o-"][org.bloodtype or "o-"]
		local bloodPerMl = compatible and 1 or 0.4
		local used = math.min(dose, math.max(maxTransfusionBlood - org.blood, 0) / bloodPerMl)
		if used <= 0 then return 0 end

		local gain = used * bloodPerMl
		org.blood = org.blood + gain
		if compatible then
			local clean = 1 - math.Clamp(self.bacteria or 0, 0, 1)
			org.hemotransfusionshock = math.max(org.hemotransfusionshock - gain / 600 * clean, 0)
		else
			org.hemotransfusionshock = math.min(org.hemotransfusionshock + math.min(FrameTime() * 1.5, stored / 500), 2)
		end
		hg.organism.TransfuseBlood(org, gain, self.bloodph, self.bacteria)
		if (self.bloodtype == "c-" or self.furryinfected) and ent.PlayerClassName ~= "furry" then
			org.furryinfected = true
		end

		return used, compatible
	end

	function SWEP:DrainThink(owner)
		if (self.drainCooldown or 0) > CurTime() then return end

		local takingSelf = owner:KeyDown(IN_ATTACK)
		if not takingSelf and not owner:KeyDown(IN_ATTACK2) then return end

		local ent = takingSelf and owner or hg.eyeTrace(owner).Entity
		if not IsValid(ent) or not ent.organism then return end
		ent = hg.GetCurrentCharacter(ent)
		local org = ent.organism
		if not org or ent:GetVelocity():LengthSqr() >= 1000 then return end

		local pleuralBlood = (org.hemothorax or 0) > 0.01 or (org.cardiacTamponade or 0) > 0.01
		local needleReady = (org.needle or 0) <= 0
		local pleuralAir = needleReady and ((org.pneumothorax or 0) > 0.01 or org.lungsL[2] == 1 or org.lungsR[2] == 1)
		local blockedAirway = needleReady and (org.trachea or 0) >= 0.5

		if pleuralBlood or pleuralAir or blockedAirway then
			if not owner:KeyPressed(takingSelf and IN_ATTACK or IN_ATTACK2) then return end

			if pleuralBlood then
				org.hemothorax = 0
				org.hemothoraxTrauma = 0
				org.hemothoraxL = 0
				org.hemothoraxR = 0
				org.internalBleedLungSide = nil
				org.cardiacTamponade = 0
			end

			if org.lungsL[2] ~= 1 and org.lungsR[2] ~= 1 and math.random() < punctureChance then
				if math.random(2) == 1 then
					org.lungsL[2] = 1
				else
					org.lungsR[2] = 1
				end
			end

			if pleuralAir or blockedAirway then
				hg.organism.ApplyNeedle(org)
				if self.poisoned2 then
					org.poison4 = CurTime()
					self.poisoned2 = nil
				end
			end

			self.drainCooldown = CurTime() + drainClearCooldown
			self.sndcd = CurTime() + 1
			owner:EmitSound("zcity/healing/bloodbag_spear_0.ogg")
			self:RefreshPerfusionTreatment(ent, 0.3)
			return
		end

		if (org.blood or 0) <= 0 then return end

		local drained = hg.organism.DrainBlood(org, FrameTime() * math.max((org.pulse or 70) / 70, 0.3) * 750)

		local victim = hg.RagdollOwner(ent) or ent
		self.drainedFrom = self.drainedFrom or {}
		local total = (self.drainedFrom[victim] or 0) + drained
		self.drainedFrom[victim] = total

		if total > drainKarmaThreshold and zb and zb.DrainKarma then
			zb.DrainKarma(owner, victim, math.min(drained, total - drainKarmaThreshold) * drainKarmaPerMl)
		end

		if (self.nextPerfusionRefresh or 0) < CurTime() then
			self.nextPerfusionRefresh = CurTime() + 0.25
			self:RefreshPerfusionTreatment(ent, 0.18)
		end
		if self.sndcd < CurTime() then
			owner:EmitSound("zcity/healing/bloodbag_loop_".. math.random(8) ..".ogg")
			self.sndcd = CurTime() + 0.7
		end
	end

	function SWEP:SecondaryAttack()
		if not self:GetOwner():KeyPressed(IN_ATTACK2) then return end
		local ent = hg.eyeTrace(self:GetOwner()).Entity
		if ent:IsPlayer() or ent:IsRagdoll() then
			self.sndcd = CurTime() + 1
			self:GetOwner():EmitSound("zcity/healing/bloodbag_spear_0.ogg")
			self:SetNextSecondaryFire(CurTime() + 1)
		end
	end

	function SWEP:PrimaryAttack()
		local owner = self:GetOwner()
		self:SetHolding(math.min(self:GetHolding() + 50, 100))

		if self:GetHolding() < 100 then return end

		if not self:GetOwner():KeyPressed(IN_ATTACK) then return end

		self.sndcd = CurTime() + 1
		self:GetOwner():EmitSound("zcity/healing/bloodbag_spear_0.ogg")
		self:SetNextPrimaryFire(CurTime() + 1)
	end

	function SWEP:Reload()
		if self:GetOwner():KeyPressed(IN_RELOAD) then
			local mode = self:GetNetVar("mode",2)
			self:SetNetVar("mode",((mode + 1) > 3) and 1 or (mode + 1))
			--self:GetOwner():ChatPrint("You have chosen the " .. self.modeNames2[mode] .. " mode")
		end
	end

	SWEP.sndcd = 0

	function SWEP:Think()
		self:SetHold(self.HoldType)

		self.net_cooldown = self.net_cooldown or CurTime()
		local owner = self:GetOwner()
		if not IsValid(owner) then return end

		if not owner:KeyDown(IN_ATTACK) then
			self:SetHolding(math.max(self:GetHolding() - 12, 0))
		end
		
		local mode = self:GetNetVar("mode",2)
		if mode == 3 then
			self:DrainThink(owner)
		elseif mode == 2 then
			if self.modeValues[1] < 1 and self.bloodtype ~= "saline" then
				if owner:KeyDown(IN_ATTACK) or owner:KeyDown(IN_ATTACK2) then
					local takingSelf = owner:KeyDown(IN_ATTACK)
					local ent = takingSelf and owner or hg.eyeTrace(self:GetOwner()).Entity
					if not ent.organism then return end
					local ent = hg.GetCurrentCharacter(ent)
					if ent:GetVelocity():LengthSqr() < 25 and ent.organism.blood > 2000 and (not self.bloodtype or ent.organism.bloodtype == self.bloodtype) then
						local old = -(-self.modeValues[1])
						self.modeValues[1] = math.min(self.modeValues[1] + FrameTime() * (math.max(ent.organism.pulse / 70,0.3)) * 1.5 * 500 / self.BagVolume,1)
						self.bloodtype = ent.organism.bloodtype
						local added = self.modeValues[1] - old
						if added > 0 then
							local donorPh = hg.organism.AcidBase.GetPh(ent.organism)
							self.bloodph = old > 0 and ((self.bloodph or donorPh) * old + donorPh * added) / self.modeValues[1] or donorPh
							local donorBacteria = hg.organism.Infection.GetBloodBacteria(ent.organism)
							self.bacteria = ((self.bacteria or 0) * old + donorBacteria * added) / self.modeValues[1]
						end

						if ent.organism.furryinfected then
							self.furryinfected = true
						end
						
						if self.poisoned2 then
							ent.organism.poison4 = CurTime()
				
							self.poisoned2 = nil
						end
						
						hg.organism.DrainBlood(ent.organism, (self.modeValues[1] - old) * self.BagVolume)
						if old ~= self.modeValues[1] and (self.nextPerfusionRefresh or 0) < CurTime() then
							self.nextPerfusionRefresh = CurTime() + 0.25
							self:RefreshPerfusionTreatment(ent, 0.18)
						end
						if self.sndcd < CurTime() and old ~= self.modeValues[1] then
							owner:EmitSound("zcity/healing/bloodbag_loop_".. math.random(8) ..".ogg")
							self.sndcd = CurTime() + 0.7
						end
					end
				end
			end
		else
			if self.modeValues[1] > 0 then
				if owner:KeyDown(IN_ATTACK) or owner:KeyDown(IN_ATTACK2) then
					local target = owner:KeyDown(IN_ATTACK) and owner or hg.eyeTrace(owner).Entity
					local ent = hg.GetCurrentCharacter(target)
					if not IsValid(ent) or not ent.organism then return end
					if ent:GetVelocity():LengthSqr() < 1000 then
						local used, compatible = infuseBag(self, ent)
						if self.poisoned2 then
							ent.organism.poison4 = CurTime()
							self.poisoned2 = nil
						end
						self.modeValues[1] = math.max(self.modeValues[1] - used / self.BagVolume, 0)
						if used > 0 and (self.nextPerfusionRefresh or 0) < CurTime() then
							self.nextPerfusionRefresh = CurTime() + 0.25
							self:RefreshPerfusionTreatment(ent, compatible and 0.3 or 0.12)
						end
						if used > 0 and self.sndcd < CurTime() then
							owner:EmitSound("zcity/healing/bloodbag_loop_".. math.random(8) ..".ogg")
							self.sndcd = CurTime() + 0.7
						end
					end
				end
			end
		end

		if self.modeValues[1] < 0.00001 then
			self.modeValues[1] = 0
			self.bloodtype = nil
			self.bloodph = nil
			self.bacteria = nil
			self.furryinfected = nil
			self:SetHasBlood(false)
			self:SetBodygroup(1,1)
		else
			self:SetHasBlood(true)
			self:SetBodygroup(1,0)
		end

		if self.net_cooldown < CurTime() then
			self:SetNetVar("modeValues",self.modeValues)
			self:SetNetVar("type",self.bloodtype)
			self.net_cooldown = CurTime() + 0.1
		end
	end
else
	local lang1, lang2 = Angle(0, -10, 0), Angle(0, 10, 0)
	function SWEP:Animation()
		local owner = self:GetOwner()
		if (owner.zmanipstart ~= nil and not ( owner.organism and owner.organism.larmamputated )) then return end

		local aimvec = owner:GetAimVector()
		if not aimvec then return end

		local hold = self:GetHolding()
		local ducking = owner:IsFlagSet(FL_ANIMDUCKING)

		self:BoneSet("r_upperarm", vector_origin, Angle(30 - hold / 5, -40 + hold / 2 + 20 * aimvec[3] * (ducking and -3 or -1), 5 - hold / 4))
		self:BoneSet("r_forearm", vector_origin, Angle(hold / 25, -hold / 2.5, 35 -hold / 1.4))

		self:BoneSet("l_upperarm", vector_origin, lang1)
		self:BoneSet("l_forearm", vector_origin, lang2)
	end

	function SWEP:Think()
		local owner = self:GetOwner()
		if not IsValid(owner) then return end

		local fill = self:GetNetVar("modeValues", {})[1] or 0
		self.modeNames[1] = (fill > 0 and self:GetNetVar("type", "o-") == "saline") and "saline" or "blood"
	end

	function SWEP:GetDetailText()
		local owner = self:GetOwner()
		if not IsValid(owner) then return end

		local ent = hg.eyeTrace(owner).Entity
		ent = IsValid(ent) and ent.organism and ent or owner
		local fill = self:GetNetVar("modeValues", {})[1] or 0
		local fluid = self:GetNetVar("type", "o-")
		local mode = self:GetNetVar("mode", 2)
		local action = self.modeNames2[mode] or self.modeNames2[2]
		if fill > 0 and fluid == "saline" then
			if mode == 1 then action = "give saline" end
			if mode == 2 then action = "empty saline before taking blood" end
			return string.upper(string.sub(action, 1, 1)) .. string.sub(action, 2) .. " | Saline: " .. math.Round(fill * self.BagVolume) .. " mL"
		end

		local recipient = string.upper(tostring(ent.organism and ent.organism.bloodtype or "unknown"))
		action = string.upper(string.sub(action, 1, 1)) .. string.sub(action, 2)
		return action .. (fill > 0 and " | Blood Type: " .. string.upper(tostring(fluid)) or "") .. " | Recipient: " .. recipient
	end

	function SWEP:AfterDrawModel(wm,nodraw)
		if not IsValid(wm) then return end
		local model = self:GetHasBlood() and self.WorldModel or self.EmptyWorldModel or self.WorldModel
		if string.lower(tostring(wm:GetModel())) ~= string.lower(model) then
			wm:SetModel(model)
		end
	end
end
