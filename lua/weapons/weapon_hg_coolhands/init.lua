AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

SWEP.Weight = 0
SWEP.AutoSwitchTo = false
SWEP.AutoSwitchFrom = false
SWEP.SpecialTime = 0

util.AddNetworkString("hg_coolhands_hit_stop")

local math = math -- owo
local math_random, math_Clamp, CurTime, Color = math.random, math.Clamp, CurTime, Color

local COLOR_CHECK_BAD = Color(255, 90, 90)

local function NotePrint(ply, text)
	if ply.zChatPrint then ply:zChatPrint(color_white, text) else ply:ChatPrint(text) end
end

local function BadPrint(ply, text)
	if ply.zChatPrint then ply:zChatPrint(COLOR_CHECK_BAD, text) else ply:ChatPrint(text) end
end

hg.CheckNotePrint = NotePrint
hg.CheckBadPrint = BadPrint

local function PrintPerfusionDiagnosis(ply, org)
	if not IsValid(ply) or not org then return end

	local hypotension = math.Clamp(tonumber(org.hypotension) or 0, 0, 1)
	local perfusion = math.Clamp(tonumber(org.perfusion) or (1 - hypotension), 0, 1)
	local peripheral = math.Clamp(tonumber(org.peripheralperfusion) or perfusion, 0, 1)
	local brainoxygen = math.Clamp(tonumber(org.brainoxygen) or perfusion, 0, 1)
	local arterial = tonumber(org.arterialBleed) or 0
	local venous = tonumber(org.venousBleed) or tonumber(org.bleed) or 0
	local pulse = tonumber(org.pulse) or 0

	if pulse >= 105 and (hypotension > 0.5 or perfusion < 0.5 or (org.shock or 0) > 20) then
		BadPrint(ply, "Pulse is fast and weak.")
	elseif pulse > 0 and pulse <= 45 and hypotension > 0.42 then
		BadPrint(ply, "Pulse is slow and weak.")
	elseif pulse > 0 and hypotension > 0.74 then
		BadPrint(ply, "Pulse is weak.")
	end
	if peripheral < 0.45 or (org.blood or 5000) < 3500 then BadPrint(ply, "Skin is pale and cold.") end
	if (org.shock or 0) > 35 or perfusion < 0.35 or hypotension > 0.78 then BadPrint(ply, "They are in shock.") end
	if peripheral < 0.24 and hypotension < 0.99 and pulse > 18 then BadPrint(ply, "No radial pulse, but carotid pulse is present.") end
	if hypotension > 0.92 or perfusion < 0.22 or arterial > 3 or venous > 12 then BadPrint(ply, "Circulation is crashing.") end
	if arterial > 0.5 then BadPrint(ply, "Active arterial bleeding needs immediate control.") elseif venous > 4 then BadPrint(ply, "They have significant venous bleeding.") end
	if org.throatcut then BadPrint(ply, "Their throat is cut; control the neck bleeding and airway.") end
	if (tonumber(org.cardiacTamponade) or 0) > 0.1 then BadPrint(ply, "Their heart sounds muffled.") end
	if (org.intracranialPressure or 0) >= 0.72 then BadPrint(ply, "Signs suggest critically raised pressure inside the skull.") end
	if (org.cerebralPerfusion or perfusion) < 0.35 or brainoxygen < 0.35 then BadPrint(ply, "Their brain is being poorly oxygenated and perfused.") end
end

local function PrintReactionCheck(ply, org, head)
	if not IsValid(ply) or not org or not org.alive then return end

	local brain = tonumber(org.brain) or 0
	local brainIgnored = hg.organism.IsBrainDamageIgnored and hg.organism.IsBrainDamageIgnored(org)
	if not brainIgnored and (brain >= 0.85 or (brain >= 0.55 and org.otrub)) then
		BadPrint(ply, "No response to anything.")
		if head then BadPrint(ply, "Pupils are fixed and dilated.") end
		return
	end

	local pain = tonumber(org.pain) or 0
	if org.otrub then
		BadPrint(ply, "No reaction.")
		BadPrint(ply, pain > 30 and "They groan when you pinch them." or "They do not react to pain.")
	else
		NotePrint(ply, "Reaction present.")
		if pain > 70 then
			BadPrint(ply, "They are in agony.")
		elseif pain > 30 then
			BadPrint(ply, "They wince in pain.")
		end
		if (tonumber(org.disorientation) or 0) > 1 then BadPrint(ply, "They seem confused.") end
		if (tonumber(org.consciousness) or 1) < 0.6 then BadPrint(ply, "They are drowsy and slow to respond.") end
		if (tonumber(org.o2 and org.o2[1]) or 30) < 15 then BadPrint(ply, "They are gasping for air.") end
		if org.critical or org.incapacitated then BadPrint(ply, "They are barely hanging on.") end
	end

	if not head then return end

	local opioids = (tonumber(org.analgesia) or 0) > 1 or (tonumber(org.painkiller) or 0) > 1 or (tonumber(org.zerlkersOverdose) or 0) > 0.1
	if opioids then
		BadPrint(ply, "Pupils are pinpoint.")
	elseif (tonumber(org.adrenaline) or 0) >= 1.5 then
		NotePrint(ply, "Pupils are dilated.")
	else
		NotePrint(ply, "Pupils react normally.")
	end

	local notBreathing = (org.o2 and org.o2.curregen == 0) or org.holdingbreath or org.respiratoryArrest
	if notBreathing then
		BadPrint(ply, "Not breathing.")
	else
		NotePrint(ply, "Breathing.")
	end
end

local function PrintBodyCheck(ply, org, head)
	if not IsValid(ply) or not org then return end

	local blood = tonumber(org.blood) or 5000
	if blood < 2500 then
		BadPrint(ply, "The skin looks almost white.")
	elseif blood < 3500 then
		BadPrint(ply, "The skin is pale.")
	end

	local bleed = tonumber(org.bleed) or 0
	if bleed > 0 then
		BadPrint(ply, "The body is bleeding " .. ((bleed > 10 and "profusely.") or (bleed > 5 and "moderately.") or "slightly."))
	end

	PrintPerfusionDiagnosis(ply, org)
	if hg.ChatLog and hg.ChatLog.InspectInjuries then hg.ChatLog.InspectInjuries(ply, org) end

	local wounds = {
		{"bulletwounds", "Bullet wounds on this body: %d."},
		{"stabwounds", "Stab wounds on this body: %d."},
		{"slashwounds", "Slash wounds on this body: %d."},
		{"bruises", "Bruises on this body: %d."},
	}
	for _, wound in ipairs(wounds) do
		local count = tonumber(org[wound[1]]) or 0
		if count > 0 then BadPrint(ply, string.format(wound[2], count)) end
	end

	if (tonumber(org.burns) or 0) > 0 then BadPrint(ply, "The body was burned.") end
	if (tonumber(org.explosionwounds) or 0) > 0 then BadPrint(ply, "The body appears to have blast trauma.") end

	PrintReactionCheck(ply, org, head)
end

hg.PrintPerfusionDiagnosis = PrintPerfusionDiagnosis
hg.PrintReactionCheck = PrintReactionCheck
hg.PrintBodyCheck = PrintBodyCheck

local chokeMinStrength = 0.15
local chokeStunTime = 3
local chokeStruggleGain = 0.1
local chokeInterruptDrop = 0.1
local chokeStruggleArmCost = 5
local chokeStruggleCoreCost = 2.5

local function GetChokeArmStrength(ply)
	local arms = (hg.GetArmEffectiveness(ply, "larm") + hg.GetArmEffectiveness(ply, "rarm")) * 0.5
	local stamina = ply.organism and ply.organism.stamina
	local armStamina = stamina and (stamina.arms or hg.LIMB_STAMINA_MAX) or hg.LIMB_STAMINA_MAX

	return arms * (0.35 + 0.65 * math.Clamp(armStamina / hg.LIMB_STAMINA_MAX, 0, 1))
end

local function GetChokeMobility(victim)
	local org = victim.organism
	if not org then return 0 end

	local arms = (hg.GetArmEffectiveness(victim, "larm") + hg.GetArmEffectiveness(victim, "rarm")) * 0.5
	local legs = (hg.GetLimbEffectiveness(org, "lleg") + hg.GetLimbEffectiveness(org, "rleg")) * 0.5
	local mobility = arms * 0.6 + legs * 0.15 + math.Clamp(tonumber(org.consciousness) or 1, 0, 1) * 0.25
	if org.o2 and org.o2.range and org.o2.range > 0 then
		mobility = mobility * (0.4 + 0.6 * math.Clamp((org.o2[1] or 0) / org.o2.range, 0, 1))
	end

	return math.Clamp(mobility, 0, 1)
end

local function GetActiveChoke(victim)
	local state = victim.hgChoke
	if state and state.untilTime > CurTime() and IsValid(state.by) then return state end
end

function hg.ChokeStruggle(victim)
	if not IsValid(victim) then return false end
	local state = GetActiveChoke(victim)
	if not state then return false end

	local org = victim.organism
	if not org or org.otrub or not victim:Alive() then return true end

	local strength = GetChokeArmStrength(state.by)
	local ability = math.Clamp((GetChokeMobility(victim) - 0.3) / 0.7, 0, 1)
	state.bar = state.bar + chokeStruggleGain * ability ^ 1.5 * (1.6 - 0.9 * strength)

	local chokerOrg = state.by.organism
	if chokerOrg and chokerOrg.stamina and ability > 0 then
		hg.organism.ConsumeLimbStamina(chokerOrg, "arms", chokeStruggleArmCost * ability)
		chokerOrg.stamina.subadd = (chokerOrg.stamina.subadd or 0) + chokeStruggleCoreCost * ability
	end

	if state.bar >= 1 then
		local choker = state.by
		victim.hgChoke = nil
		choker.hgChokeUntil = nil
		choker:SetNWFloat("hgChokeUntil", 0)
		hg.LightStunPlayer(choker, chokeStunTime)
		victim:Notify("You break free.", 4, "hand_choke_free")
		choker:Notify("They broke your hold.", 4, "hand_choke_broken")
	end

	return true
end

function SWEP:ChokeThink(ply, victim, org)
	if not (IsValid(victim) and victim:IsPlayer() and victim ~= ply and victim:Alive() and org and org.alive) then return false end

	local strength = GetChokeArmStrength(ply)
	if strength < chokeMinStrength then return false end

	local now = CurTime()
	local state = victim.hgChoke
	if not state or state.by ~= ply or state.untilTime < now then
		state = {by = ply, bar = 0, last = now}
		victim.hgChoke = state
		victim:Notify("Someone is choking you. Mash the fake key to break free.", 6, "hand_choke_start")
	end

	local dt = math.min(now - state.last, 0.1)
	state.last = now
	state.untilTime = now + 0.3
	state.bar = math.max(state.bar - 0.12 * (0.3 + 0.7 * strength) * dt, 0)
	ply.hgChokeUntil = now + 0.3
	ply.hgChokeVictim = victim
	if ply:GetNWFloat("hgChokeUntil", 0) < now + 0.2 then ply:SetNWFloat("hgChokeUntil", now + 0.5) end

	if org.o2 and org.o2[1] then
		org.o2[1] = math.max(org.o2[1] - 7 * strength * dt, 0)
		if strength > 0.4 then org.o2.curregen = 0 end
	end
	if org.stamina and org.stamina.subadd ~= nil then
		org.stamina.subadd = org.stamina.subadd + 6 * dt
	end

	return true
end

hook.Add("EntityTakeDamage", "HG_ChokeInterrupt", function(ent, dmginfo)
	if not IsValid(ent) or dmginfo:GetDamage() <= 0 then return end
	local attacker = dmginfo:GetAttacker()

	if ent:IsPlayer() and (ent.hgChokeUntil or 0) > CurTime() then
		local victim = ent.hgChokeVictim
		if attacker == ent or attacker == victim then return end
		ent.hgChokeUntil = nil
		ent:SetNWFloat("hgChokeUntil", 0)
		if IsValid(victim) then victim.hgChoke = nil end
		timer.Simple(0, function()
			if IsValid(ent) then hg.LightStunPlayer(ent, chokeStunTime) end
		end)
		return
	end

	local owner = ent:IsRagdoll() and hg.RagdollOwner(ent) or ent
	local state = IsValid(owner) and owner:IsPlayer() and GetActiveChoke(owner)
	if state and attacker ~= state.by then
		state.bar = math.max(state.bar - chokeInterruptDrop, 0)
	end
end)

local ang4 = Angle(0,0,180)
local ang5 = Angle(0,0,0)

local ang3 = Angle(0,0,180)
local clamp = math_Clamp
local chargeHoldTime = 0.12
local chargeAnimTime = 0.5
local shoveAnimTime = 0.7
local shoveCooldownPrimary = 1
local shoveCooldownSecondary = 1.25
local shoveRange = 50
local shoveForce = 230
local shoveRagdollChance = 6
local shoveStumbleChance = 1
local specialDamageMul = 1.5
local runningSpecialDamageMul = 2
local incomingVelocityDamageMul = 1.5

local function GetCombatStrengthMul(ply)
	if not IsValid(ply) then return 1 end

	local mul = (ply.MeleeDamageMul or 1) * (hg.GetSubRolePerk and hg.GetSubRolePerk(ply, "MeleeDamageMul", 1) or 1)
	local org = ply.organism
	if ply:IsBerserk() and org then
		mul = mul * (1 + (org.berserk or 0) * 5)
	end

	return math.max(mul, 0)
end

local function PlayPunchSound(pos, level, highPitch)
        local id = math_random(1, 11)
        sound.Play("punch/Punch-" .. (id < 10 and "0" or "") .. id .. ".wav", pos, level or 70, highPitch and math_random(125, 140) or math_random(110, 125))
end

local function PlayShoveBodyImpact(pos, level)
        sound.Play("physics/body/body_medium_impact_soft" .. math_random(1, 7) .. ".wav", pos, level or 72, math_random(110, 125))
end

local function PlayKnuckledusterSound(pos, level, highPitch)
        sound.Play("knuckledusters/knuckledustershit" .. math_random(1, 4) .. ".mp3", pos, level or 75, highPitch and math_random(110, 125) or math_random(95, 110))
end

local function SendCoolHandsHitStop(wep, normal, special_attack)
        net.Start("hg_coolhands_hit_stop")
        net.WriteEntity(wep)
        net.WriteFloat(special_attack and 0.1 or 0.07)
        net.WriteVector(normal and normal:GetNormalized() or vector_up)
        net.SendPVS(wep:GetPos())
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

local function WhomILookinAt(ply, cone, dist)
	local CreatureTr, ObjTr, OtherTr
	for i = 1, 150 * cone do
		local Tr = hg.eyeTrace(ply,dist)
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

local function RefineFistTrace(owner, Ent, trace, pos)
	if not IsValid(Ent) or not (Ent:IsPlayer() or Ent:IsNPC() or Ent:IsRagdoll()) then return trace end

	local dir = trace.HitPos - pos
	if dir:LengthSqr() < 1 then return trace end
	dir:Normalize()

	local line = util.TraceLine({
		start = pos,
		endpos = trace.HitPos + dir * 24,
		filter = {owner, hg.GetCurrentCharacter(owner)},
	})
	if line.Entity == Ent and (line.HitBoxBone ~= nil or (line.PhysicsBone or -1) >= 0) then return line end

	local boneGroups = hg.bonetohitgroup
	if not boneGroups then return trace end

	local bestBone, bestName, bestDist
	for name in pairs(boneGroups) do
		local bone = Ent:LookupBone(name)
		local matrix = bone and Ent:GetBoneMatrix(bone)
		if matrix then
			local dist = matrix:GetTranslation():DistToSqr(trace.HitPos)
			if not bestDist or dist < bestDist then bestBone, bestName, bestDist = bone, name, dist end
		end
	end
	if not bestBone then return trace end

	local refined = table.Copy(trace)
	refined.HitBox = nil
	refined.HitBoxBone = bestBone
	refined.HitGroup = boneGroups[bestName]
	if Ent:IsRagdoll() then
		local physBone = Ent:TranslateBoneToPhysBone(bestBone)
		if physBone and physBone >= 0 then refined.PhysicsBone = physBone end
	end

	return refined
end

function SWEP:Deploy()
	local owner = self:GetOwner()
	if not IsFirstTimePredicted() then
		self:PlayAnim("draw",1)
		local owner = self:GetOwner()
		if not IsValid(owner:GetViewModel()) then
			owner:GetViewModel():SetPlaybackRate(.1)
		end
		return true
	end

	self:SetNextPrimaryFire(CurTime() + .5)
	self:UpdateNextIdle()
	self:SetFists(false)
	self:SetNextDown(CurTime())
	self:PlayAnim("draw",1)
	return true
end

local clawClasses = {
	["furry"] = 0.5,
	["headcrabzombie"] = 1.5
}

local trMins, trMaxs = Vector(-5, -5, -5), Vector(5, 5, 5)
local trMinsClaws, trMaxsClaws = Vector(-8, -8, -8), Vector(8, 8, 8)
function SWEP:SecondaryAttack()
	local owner = self:GetOwner()
	if owner:InVehicle() then return end
	local owner = self:GetOwner()
	if owner:InVehicle() then return end
	if not IsFirstTimePredicted() then return end
        if self:CanShove() and self:GetOwner():KeyDown(IN_USE) then
                local sprintShove = self:GetOwner():KeyDown(IN_SPEED)
                self.ShoveEnd = CurTime() + shoveAnimTime
                self.Charging = nil
                self.ChargeStarted = nil
                self.ChargeIdlePlayed = nil
                self.ChargeComfort = nil
                if sprintShove then self:SetFists(true) end
                self:SetBlocking(false)
                self:SetNextPrimaryFire(CurTime() + shoveCooldownPrimary)
                self:SetNextSecondaryFire(CurTime() + shoveCooldownSecondary)
                self:SetLastShootTime(CurTime())
                self.attacked = CurTime() + 0.2
                self:UpdateNextIdle(shoveAnimTime)
                self:PlayAnim("Shove",1)
                self:GetOwner():ViewPunch(Angle(2, 0, 0))
                sound.Play("player/shove_0"..math_random(5)..".wav", self:GetPos(), 65, math_random(105, 115))
                self:ShoveFront(sprintShove)
                return
        end
	if self:GetFists() and self:GetOwner().PlayerClassName == "sc_infiltrator" then
		self:PrimaryAttack(true)
	end
	if self:GetFists() then return end
	if self:GetOwner():GetNetVar("handcuffed",false) or self:GetOwner():GetNetVar("ducttaped_hands",false) then return end
	if SERVER then
		self:SetCarrying()
		local ply = owner
		local pos = hg.eye(owner)
		local org = owner.organism
		local chosenArm, isRight, isBroken = hg.GetPrioritizedArm(owner)
		if org and not hg.IsArmUsable(org, isRight and "rarm" or "larm") then return end
		local reachDist = self.ReachDistance
		if isRight then
			reachDist = reachDist * 1.25 -- 25% better reach with right arm!
		end

		local tr = util.QuickTrace(pos, owner:GetAimVector() * reachDist, {owner})

		if ply.PlayerClassName == "furry" then
			tr = util.TraceHull({
				start = pos,
				endpos = pos + owner:GetAimVector() * reachDist,
				filter = {owner},
				mins = Vector(-5, -5, -5),
				maxs = Vector(5, 5, 5),
			})
		end

		--if (IsValid(tr.Entity) or game.GetWorld() == tr.Entity) and self:CanPickup(tr.Entity) and not tr.Entity:IsPlayer() then
		if (IsValid(tr.Entity)) and self:CanPickup(tr.Entity) and not tr.Entity:IsPlayer() then
			local Dist = (select(1, hg.eye(owner)) - tr.HitPos):Length()
			local Dist = (select(1, hg.eye(owner)) - tr.HitPos):Length()
			--if Dist < self.ReachDistance then
				sound.Play("weapons/melee/blunt_light"..math_random(8)..".wav", owner:GetShootPos(), 65, math_random(90, 110))
				sound.Play("weapons/melee/blunt_light"..math_random(8)..".wav", owner:GetShootPos(), 65, math_random(90, 110))
				self:SetCarrying(tr.Entity, tr.PhysicsBone, tr.HitPos, Dist)
				tr.Entity.Touched = true
				self:ApplyForce()

				if org then
					local impairment = 1 - hg.GetArmEffectiveness(ply, isRight and "rarm" or "larm", "down")
					local painAmount = (isRight and 38.5 or 55) * impairment ^ 2
					org.painadd = (org.painadd or 0) + painAmount
				end
			--end
		elseif IsValid(tr.Entity) and tr.Entity:IsPlayer() then
			local Dist = (select(1, hg.eye(owner)) - tr.HitPos):Length()
			if Dist < self.ReachDistance then
				sound.Play("weapons/melee/blunt_light"..math_random(8)..".wav", owner:GetShootPos(), 65, math_random(90, 110))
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

function SWEP:StartPulseCheck(ply, org, target)
	target = IsValid(target) and target or self.CarryEnt
	if not IsValid(ply) or not org or not IsValid(target) then return end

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
	local target = self:GetOwner():GetAimVector() * self.CarryDist + select(1, hg.eye(ply))
	if not IsValid(self.CarryEnt) then return end
	local phys = self.CarryEnt:GetPhysicsObjectNum(self.CarryBone)

	if hg.UsesLeftHand(ply) and ply:IsTyping() then
		self:SetCarrying()

		return
	end

	if IsValid(phys) then
		local TargetPos = phys:GetPos()

		if self.CarryEnt.poisoned then
			if ply.organism then
				ply.organism.poison2 = CurTime() - (self.CarryEnt.poisonedByChemist and 10 or 0)
				self.CarryEnt.poisoned = nil
				self.CarryEnt.poisonedByChemist = nil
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

		local vec = target - TargetPos
		local len, mul = vec:Length(), phys:GetMass()

		vec:Normalize()

		if (ply.organism and ply.organism.superfighter) then
			mul = mul * 5
		end

		if (ply.organism and ply:IsBerserk()) then
			mul = mul * (1 + ply.organism.berserk / 5)
		end

		if (ply.organism and ply.organism.noradrenaline >= 0.5) then
			mul = mul * (1 + ply.organism.noradrenaline / 5)
		end

		local avec = vec * len * 8 - phys:GetVelocity()

		local Force = avec * mul
		local ForceMagnitude = math.min(Force:Length(), 3000) * (1 / math.max(phys:GetVelocity():Dot(vec) / 25, 1))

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
			if (ply:GetGroundEntity() == self.CarryEnt) or (ply:GetEntityInUse() == self.CarryEnt) or IsValid(ply.FakeRagdoll) or self.CarryEnt:IsPlayerHolding() then
				self:SetCarrying()
				return
			end
		end

		if self.CarryEnt:GetClass() == "ent_hg_cyanide_canister" then
			ply.Guilt = math.max(ply.Guilt or 0, 5)
			ply.Guilt = math.max(ply.Guilt or 0, 5)
		end

		if self.CarryEnt:GetClass() == "prop_ragdoll" then
			local ply2 = hg.RagdollOwner(self.CarryEnt) or self.CarryEnt
			local bone = self.CarryEnt:GetBoneName(self.CarryEnt:TranslatePhysBoneToBone(self.CarryBone))

			if ply:KeyPressed(IN_RELOAD) then
				if not ply2.noHead and ply2.organism then

					if ply2.organism.CantCheckPulse then
						--ply:ChatPrint("The armor is too thick to feel the pulse.")
						--ply:ChatPrint("The armor is too thick to feel the pulse.")
					elseif ((bone == "ValveBiped.Bip01_L_Hand") or (bone == "ValveBiped.Bip01_R_Hand") or (bone == "ValveBiped.Bip01_Head1")) then
						local org = ply2.organism
						self:StartPulseCheck(ply, org)

						if org.heartstop then
							--ply:ChatPrint("No pulse.")
							--ply:ChatPrint("No pulse.")
						else
							--ply:ChatPrint(org.pulse < 20 and "Barely can feel the pulse." or (org.pulse <= 50 and "Low pulse.") or (org.pulse <= 90 and "Normal pulse.") or "High pulse.")
							--ply:ChatPrint(org.pulse < 20 and "Barely can feel the pulse." or (org.pulse <= 50 and "Low pulse.") or (org.pulse <= 90 and "Normal pulse.") or "High pulse.")
						end

						if (org.last_heartbeat + 60) > CurTime() then
							NotePrint(ply, "The body is still warm.")
						else
							if (org.last_heartbeat + 180) < CurTime() then BadPrint(ply, "The body has been here for awhile.") else NotePrint(ply, "The body is slightly warm") end
						end

						PrintBodyCheck(ply, org, bone == "ValveBiped.Bip01_Head1")
						if hg.ChatLog and hg.ChatLog.SendCheck then hg.ChatLog.SendCheck(ply, self.CarryEnt, true, true, bone == "ValveBiped.Bip01_Head1") end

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
				tr.endpos = TargetPos - vector_up * 32
				tr.mask = MASK_SOLID
				tr.filter = {self.CarryEnt, self, ply}
				local trace = util.TraceLine(tr)
				
				local choking = bone == "ValveBiped.Bip01_Head1" and not IsValid(ply.FakeRagdoll) and self:ChokeThink(ply, hg.RagdollOwner(self.CarryEnt), org)

				if not choking and (bone != "ValveBiped.Bip01_Spine2" or !trace.Hit) then
					phys:ApplyForceCenter(ply:GetAimVector() * math.min(5000, phys:GetMass() * 800) * GetCombatStrengthMul(ply))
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
						ply.organism.stamina.subadd = (ply.organism.stamina.subadd or 0) + 0.05
					end

					if (self.CPRThink or 0) < CurTime() then
						self.CPRThink = CurTime() + (1 / 120) * 60
						if org.alive then
							local skillMult = ply.Profession == "doctor" and 2 or 1
							self.CPRDuration = (self.CPRDuration or 0) + (1 / 120) * 60
							org.palpitationTreatmentUntil = CurTime() + 1
							
							-- CPR improves oxygen delivery gradually, but cannot bypass a
							-- destroyed heart, airway, lungs, or critically low blood volume.
							if hg.organism.RestoreSupportedOxygen then
								hg.organism.RestoreSupportedOxygen(org, 0.018 * skillMult, {
									artificialSupport = true, cpr = true,
									oxygen = math.min(24, org.o2.range or 30), bodyoxygen = 0.52,
									brainoxygen = 0.48, perfusion = 0.42, peripheralperfusion = 0.38,
									cerebralPerfusion = 0.42, myocardialOxygen = 0.45,
									hypoxiaTime = 14, severeHypoxiaTime = 4, systemicIschemiaTime = 14
								})
							end
							
							-- Compressions provide temporary circulation without implying a restart.
							org.cprSupportUntil = CurTime() + 0.75
							org.cprSupportPulse = skillMult > 1 and 50 or 40
							org.cprResuscitationUntil = CurTime() + 2
							if hg.organism and hg.organism.CPRClearVomit then hg.organism.CPRClearVomit(org) end
							if hg.organism and hg.organism.TryRestartHeartWithResuscitation then hg.organism.TryRestartHeartWithResuscitation(org, self.CPRDuration) end
							if hg.organism and hg.organism.TryRestoreBreathingWithResuscitation then hg.organism.TryRestoreBreathingWithResuscitation(org, 0.5 * skillMult) end
							
							-- Chest compressions temporarily improve hypotension.
							org.hypotension = math.Approach(org.hypotension or 1, 0, 0.05 * skillMult)
							org.arrhythmia = math.Approach(org.arrhythmia or 0, 0, 0.025 * skillMult)
							org.heartStrain = math.Approach(org.heartStrain or 0, 0, 0.015 * skillMult)
							org.myocardialOxygen = math.Approach(org.myocardialOxygen or 0, 1, 0.02 * skillMult)
							
							-- CO removal
							org.CO = math.Approach(org.CO, 0, skillMult)
							org.COregen = math.Approach(org.COregen, 0, skillMult)
							org.co2 = math.Approach(org.co2 or 0, 0, skillMult)
							
							-- Blood regeneration boost during CPR
							if org.blood < 5000 and org.bleed < 1 then
								org.blood = math.min(org.blood + 2 * skillMult, 5000)
							end
							
							-- Reduced chest damage chance for doctors
							if math.random(50) == 1 and (ply.Profession != "doctor") then
								local dmginfo = DamageInfo()
								dmginfo:SetDamageType(DMG_CRUSH)
								dmginfo:SetInflictor(self)
								hg.organism.input_list.chest(org, 1, 5, dmginfo)
							end

						end

						phys:ApplyForceCenter(-vector_up * 6000)

						--self.CarryEnt:EmitSound("physics/body/body_medium_impact_soft" .. tostring(math.random(7)) .. ".wav")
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
				phys:ApplyForceCenter(ply:GetAimVector() * 40000 * self.Penetration * GetCombatStrengthMul(ply))
				self:SetCarrying()
			end
		end

		if self.CarryPos then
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
		phys:AddAngleVelocity(-phys:GetAngleVelocity() / 10)
	end
end

function SWEP:GetCarrying()
	return self.CarryEnt
end

function SWEP:SetCarrying(ent, bone, pos, dist)
	local owner = self:GetOwner()
	if not IsValid(owner) then return end

	if IsValid(ent) or game.GetWorld() == ent then
		local grabbed = ent:IsPlayer() and ent or ent:IsRagdoll() and hg.RagdollOwner(ent)
		if hg.ChatLog and IsValid(grabbed) and grabbed:IsPlayer() and grabbed ~= owner and self.CarryEnt ~= ent then
			hg.ChatLog.Emit("grab", owner, grabbed)
		end

		self.CarryEnt = ent
		self.CarryBone = bone
		self.CarryDist = dist

		local phys = self.CarryEnt:GetPhysicsObjectNum(self.CarryBone)

		if ent:GetClass() ~= "prop_ragdoll" then
			self.CarryPos = ent:WorldToLocal(pos)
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
	end
end

SWEP.DamagePrimary = 10

function SWEP:BlockingLogic(ent, mul, attacktype, trace)
	local ent = hg.RagdollOwner(ent) or ent
	local shieldBlock = hook.Run("hg_MeleeShieldBlock", self, ent, attacktype, trace)
	if shieldBlock then return 0 end

	if ent:IsPlayer() then
		local wep = ent:GetActiveWeapon()

		local owner = self:GetOwner()

		local pos, aimvec = hg.eye(ent)
		local pos2, aimvec2 = hg.eye(owner)

		local dist, posHit, distLine = util.DistanceToLine(pos + aimvec * 100, pos, trace.HitPos)

		//print(dist, distLine)

		local dmg = math.max(wep.DamagePrimary or self.DamagePrimary or 1, 1)
		local selfdmg = self.DamagePrimary * 0.2

		if wep.GetBlocking and wep:GetBlocking() and wep.SetStartedBlocking and (trace.HGEquipmentIntercept or dist < 10) then
			if hg.organism and hg.organism.ConsumeStamina then hg.organism.ConsumeStamina(ent.organism, mul * math_Clamp(selfdmg / dmg, 0.1, 1) * selfdmg * (1 - math_Clamp((self:GetStartedBlocking() - CurTime() + 0.1), 0, 0.1) / 0.1)) end

			wep:SetLastBlocked(CurTime())

			//viewpunch the attacker maybe?
                        if self.PunchPlayer then
                                self:PunchPlayer(owner, attacktype, -owner:GetAimVector(), selfdmg / 2)
                                self:PunchPlayer(ent, attacktype, owner:GetAimVector(), selfdmg / 2)
                        end

			ent:EmitSound("physics/body/body_medium_impact_soft6.wav") -- parry sound

			if wep.SetLastBlocked then
				wep:SetLastBlocked(CurTime())
			end

			local inv = owner:GetNetVar("Inventory",{})
			local havekastet = inv["Weapons"] and inv["Weapons"]["hg_brassknuckles"]
			local kastetCount = isnumber(havekastet) and havekastet or (havekastet and 1 or 0)

			if kastetCount <= 0 then return 0 end

			return math_Clamp(selfdmg / dmg / math_Clamp(ent.organism.stamina[1] / (ent.organism.stamina.max * 0.66), 0.1, 1), 0.1, 1)
		end
	end

	return 1
end

function SWEP:Think()
	local owner = self:GetOwner()

	self.Secondary.Automatic = false//owner.PlayerClassName == "furry"

	self.Checking = math.max(self.Checking - FrameTime(), 0)
	self:SetCheckingAfflictions(not IsValid(self.CarryEnt) and not IsValid(owner:GetNetVar("carryent2")) and owner:KeyDown(IN_RELOAD) and not owner:KeyDown(IN_USE) and not owner:InVehicle())

	if self:GetOwner():GetNWBool("TauntHolsterWeapons", false) then
		self:SetCheckingAfflictions(false)
		self:SetFists(false)
		self:SetBlocking(false)
		self:SetCarrying()
		self:Reload()
		return
	end

	if IsValid(owner) and ((owner:KeyDown(IN_ATTACK2) and not self:GetFists()) or owner.Ability_Choke) then
		if IsValid(self.CarryEnt) or game.GetWorld() == self.CarryEnt then self:ApplyForce() end
	elseif self.CarryEnt then
		self:SetCarrying()
	end

        if self:GetFists() and (owner:KeyDown(IN_ATTACK2) or (self.ForceBlockUntil or 0) > CurTime()) and (self:GetNextSecondaryFire() < CurTime()) and owner.PlayerClassName ~= "sc_infiltrator" and hg.HasUsableArm(owner.organism) and not owner:KeyDown(IN_USE) and not self.Charging and (self.SpecialAttackUntil or 0) <= CurTime() and (self.ShoveEnd or 0) <= CurTime() then
		self:SetNextPrimaryFire(CurTime() + .5)
		if not self:GetBlocking() then self:SetStartedBlocking(CurTime()) end
		self:SetBlocking(true)
	else
		self:SetBlocking(false)
	end

        local chargeHeld = owner:KeyDown(IN_USE) and owner:KeyDown(IN_ATTACK)
        local wantsCharge = owner.PlayerClassName ~= "furry" and chargeHeld and self:GetFists() and not owner:KeyDown(IN_SPEED)
        if self.Charging and self.ChargeComfort and wantsCharge then
                self.Charging = nil
                self.ChargeStarted = nil
                self.ChargeIdlePlayed = nil
                self.ChargeComfort = nil
                self:PrimaryAttack(true)
                return
        elseif self.Charging and (not chargeHeld or self:GetBlocking() or owner:InVehicle()) then
                local startedAt = self.ChargeStarted or CurTime()
                self.Charging = nil
                self.ChargeStarted = nil
                self.ChargeIdlePlayed = nil
                self.ChargeComfort = nil

                if not self:GetBlocking() and not owner:InVehicle() and CurTime() - startedAt >= chargeHoldTime then
                        self:PrimaryAttack(true)
                        return
                end
        elseif self.Charging and chargeHeld and not wantsCharge then
                self.ChargeComfort = true
        elseif wantsCharge and not self.Charging and not self:GetBlocking() and self:GetNextPrimaryFire() < CurTime() and self:GetNextSecondaryFire() < CurTime() and (self.attacked or 0) <= CurTime() then
                self:SetFists(true)
                self.Charging = true
                self.ChargeStarted = CurTime()
                self.ChargeIdlePlayed = nil
                self.ChargeComfort = nil
                self:PlayAnim("attack_charge_begin", chargeAnimTime)
        elseif self.Charging and not self.ChargeIdlePlayed and (self.ChargeStarted or 0) + chargeAnimTime <= CurTime() then
                self.ChargeIdlePlayed = true
                self:PlayAnim("attack_charge_idle", 1)
        end

	local HoldType = "normal"
	if self:GetFists() then
		if CLIENT and self:GetHoldType() != "revolver" and self:GetHoldType() != "slam" then
			self:PlayAnim("draw",1)
		end
		HoldType = "revolver"
		local Time = CurTime()
		--[[if self:GetNextIdle() < Time and not self:GetBlocking() then
			if owner:GetVelocity():LengthSqr() > 11000 then
				self:PlayAnim("walk",1.4)
				self:UpdateNextIdle(1.4)
			else
				self:PlayAnim("idle",1.5)
				self:UpdateNextIdle()
			end
		end]]

                self.SpecialTime = 0
                self.SpecialAttack = nil
                self.SpecialRand = nil
		
		if self:GetBlocking() then
			self:SetNextDown(Time + 1)

			//owner:DoAnimationEvent(ACT_HL2MP_FIST_BLOCK)
			HoldType = "slam"
		end

		//if (self:GetNextDown() < Time) or owner:KeyDown(IN_SPEED) then
		if owner:KeyDown(IN_SPEED) and not self.Charging and (self.ShoveEnd or 0) <= Time and (self.SpecialAttackUntil or 0) <= Time and (owner.PlayerClassName != "furry" or owner:KeyDown(IN_WALK)) then
			self:SetNextDown(Time + 1)
			self:SetFists(false)
			self:SetBlocking(false)
		end
	else
		HoldType = "normal"
	end

	if IsValid(self.CarryEnt) or self.CarryEnt then HoldType = "normal" end
	if owner:KeyDown(IN_SPEED) and (self.ShoveEnd or 0) <= CurTime() and (self.SpecialAttackUntil or 0) <= CurTime() and (owner.PlayerClassName != "furry" or owner:KeyDown(IN_WALK)) then HoldType = "normal" end
	if SERVER then self:SetHoldType(HoldType) end
end

local depang = Angle(0.5, 0, 0)
function SWEP:PrimaryAttack(forcespecial)
	local owner = self:GetOwner()
	if not IsValid(owner) or owner:InVehicle() or hg.WallBang.Active(owner) then return end
	if (self.attacked or 0) > CurTime() then return end
	local leftOut = owner.organism and not hg.IsArmUsable(owner.organism, "larm")
	local rightOut = owner.organism and not hg.IsArmUsable(owner.organism, "rarm")
	if leftOut and rightOut then return end

	local isfur = owner.PlayerClassName == "furry"
	local side = isfur and "fists_left" or "attack_quick_2"
	local rand = math.Round(util.SharedRandom( "fist_Punching", 1, 2 ),0) == 1
	local twohands = (owner:GetNetVar("carrymass",0) ~= 0 and owner:GetNetVar("carrymass",0) or owner:GetNetVar("carrymass2",0)) > 15
	local org = owner.organism

	local inv = owner:GetNetVar("Inventory",{})
	if not inv then return end
	local havekastet = inv["Weapons"] and inv["Weapons"]["hg_brassknuckles"]
        local kastetCount = isnumber(havekastet) and havekastet or (havekastet and 1 or 0)

        if rand or (CLIENT and ((owner:GetTable().ChatGestureWeight and owner:GetTable().ChatGestureWeight >= 0.1) or twohands)) or kastetCount == 1 then
		if isfur then
			if leftOut then
				rand = true
				side = "fists_right"
			end
		
			if rightOut then
				rand = false
				side = "fists_left"
			end
		else
			side = "attack_quick_1"

			if leftOut then
				rand = true
				side = "attack_quick_1"
			end
		
			if rightOut then
				rand = false
				side = "attack_quick_2"
			end
		end
	end

	if leftOut then
		rand = true
		side = isfur and "fists_right" or "attack_quick_1"
	elseif rightOut then
		rand = false
		side = isfur and "fists_left" or "attack_quick_2"
	end

	if owner:KeyDown(IN_ATTACK2) and owner.PlayerClassName ~= "sc_infiltrator" then return end
	if owner:GetNetVar("handcuffed",false) or owner:GetNetVar("ducttaped_hands",false) then return end
	local olddown = self:GetNextDown()
	self:SetNextDown(CurTime() + 7)
	if not self:GetFists() then
		self:SetFists(true)
		self:EmitSound("pwb2/weapons/matebahomeprotection/mateba_cloth.wav", 60, math_random(90, 100), 1, CHAN_BODY)
		owner:ViewPunch(depang)
		if not isfur then
			self:PlayAnim("draw",1)
		else
			self:PlayAnim("fists_draw",1)
		end
		self:SetNextPrimaryFire(CurTime() + .35)
		return
	end

	if self:GetBlocking() then return end
	if self.Charging and not forcespecial then return end
	if owner:KeyDown(IN_SPEED) then return end

	if not forcespecial and not isfur and owner:KeyDown(IN_USE) then
                if not self.Charging then
                        self.Charging = true
                        self.ChargeStarted = CurTime()
                        self.ChargeIdlePlayed = nil
                end
                return
        end

	if not IsFirstTimePredicted() then return end
	self.attacked = CurTime() + 0.2

        local special_attack = forcespecial and true or false
	if rightOut then
		special_attack = false
	end
        self.SpecialAttackUntil = special_attack and (CurTime() + 0.6) or 0

	self:UpdateNextIdle()

	local combat = hg.GetCombatCondition and hg.GetCombatCondition(owner) or nil
	local combatTempo = combat and (combat.speed or combat.tempo) or 1
	self:SetNextPrimaryFire(CurTime() + .6 * math_Clamp((180 - owner.organism.stamina[1]) / 90,1,2) / math.max((owner.organism.meleespeed or 1) * combatTempo, 0.1) + (special_attack and 0.5 or isfur and 0.4 or 0))
	self:SetNextSecondaryFire(CurTime() + .6 / math.max((owner.organism.meleespeed or 1) * combatTempo, 0.1) + (special_attack and 0.5 or isfur and 0.4 or 0))
	self:SetLastShootTime(CurTime())

	if isfur then
		local Ent = WhomILookinAt(owner, .3, 45)
		if IsValid(Ent) then
			local ent_org = Ent.organism -- ServerLog: Mr. Point: я люблю плывиски mrrrph~~
			if ent_org and ent_org.owner.PlayerClassName == "furry" then
				if (owner.cooldownlick or 0) < CurTime() and SERVER then
					owner.cooldownlick = CurTime() + 1

					ent_org.avgpain = math.Approach(ent_org.avgpain, 0, 15)
					ent_org.painadd = math.Approach(ent_org.painadd, 0, 15)

					owner:EmitSound("zbattle/furry/lick"..math_random(3)..".wav")
					self:SetNextPrimaryFire(CurTime() + .5)
				end

				//self:SetFists(false)
				return
			end
		end
	end

	if special_attack then
		if not isfur then
                        self:PlayAnim("attack_charge_end",0.9)
                        if SERVER then
                                self:AttackFront(special_attack,rand)
                                sound.Play("player/shove_0"..math_random(5)..".wav", self:GetPos(), 75, math_random(115, 125))
                        end
		else
			self:PlayAnim(side,1)
			if SERVER then
				self:AttackFront(special_attack,rand)
				sound.Play("player/shove_0"..math_random(5)..".wav", self:GetPos(), 60, math_random(120, 130))
				sound.Play("weapons/melee/swing_light_sharp_0"..math_random(2)..".wav", self:GetPos(), 65, math_random(130, 140))
			end
		end
	else
		self:PlayAnim(side,isfur and 1.05 or 0.9)
		if SERVER then
			self:AttackFront(special_attack,rand)
                        if isfur then
                                sound.Play("player/shove_0"..math_random(5)..".wav", self:GetPos(), 60, math_random(110, 120))
                        else
                                sound.Play("player/shove_0"..math_random(5)..".wav", self:GetPos(), 60, math_random(110, 120))
                        end
		end
	end
end

local concrete = {
	"physics/concrete/boulder_impact_hard1.wav",
	"physics/concrete/boulder_impact_hard2.wav",
	"physics/concrete/boulder_impact_hard3.wav",
	"physics/concrete/boulder_impact_hard4.wav"
}

function SWEP:ShoveFront(sprintShove)
        if CLIENT then return end
        local owner = self:GetOwner()
        owner:LagCompensation(true)

        local pos = hg.eye(owner)
        local trace = util.TraceHull({
                start = pos,
                endpos = pos + owner:GetAimVector() * shoveRange,
                filter = {owner, hg.GetCurrentCharacter(owner)},
                mins = Vector(-10, -10, -10),
                maxs = Vector(10, 10, 10),
        })

		local ent = trace.Entity
		local target = hg.RagdollOwner(ent) or ent
		local pushVel = owner:GetAimVector()
        pushVel.z = math.max(pushVel.z, 0.08)
        pushVel:Normalize()
		pushVel = pushVel * shoveForce * (sprintShove and 1.3 or 1)

		if IsValid(target) and target:IsPlayer() and target ~= owner and hook.Run("hg_ShieldKickBlock", target, owner, self, owner:EyePos(), trace.HitPos or target:WorldSpaceCenter()) then
				owner:LagCompensation(false)
				return
		end

		if IsValid(ent) and ent:IsRagdoll() then
                sound.Play("physics/body/body_medium_impact_soft" .. math_random(1, 7) .. ".wav", trace.HitPos, 75, 110)
                PushRagdoll(ent, trace.PhysicsBone or 0, pushVel * 0.65, trace.HitPos)
                WriteShoveHarm(owner, ent, self, sprintShove and 2 or 1.25)
                if hg.ChatLog and IsValid(target) and target:IsPlayer() then hg.ChatLog.Emit("shove", owner, target) end
                owner:LagCompensation(false)
                return
        end

		if IsValid(ent) and IsValid(target) and target:IsPlayer() and target ~= owner then
                sound.Play("physics/body/body_medium_impact_soft" .. math_random(1, 7) .. ".wav", trace.HitPos, 75, 110)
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

			local baseRagdollChance = 1 / (sprintShove and math.max(math.floor(shoveRagdollChance * 0.5), 1) or shoveRagdollChance)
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

                if not ragdolled and math_random(shoveStumbleChance) == 1 then
                        hg.TriggerSprintCollisionStumble(target, pushVel, sprintShove and 0.9 or 0.65)
                end
        elseif hg.IsStaggerTarget and hg.IsStaggerTarget(ent) then
                local strengthMul = math.max(tonumber(owner.strengthMul) or tonumber(owner.MeleeDamageMul) or 1, 0)
                local floorChance = math.Clamp((1 / (sprintShove and math.max(math.floor(shoveRagdollChance * 0.5), 1) or shoveRagdollChance)) * math.sqrt(strengthMul), 0, 1)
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

function SWEP:AttackFront(special_attack, rand)
        if CLIENT then return end
        local owner = self:GetOwner()
        if hg.ChatLog and hg.ChatLog.Swing then hg.ChatLog.Swing(owner, self) end
        if ZCityWind and ZCityWind.MeleeSwingThreat then ZCityWind.MeleeSwingThreat(owner, self) end
        --self.PenetrationCopy = -(-self.Penetration) -- это как
        owner:LagCompensation(true)
        local attackDist = special_attack and (self.ReachDistance + 8) or 45
        local attackCone = special_attack and 0.4 or 0.3
        local traceMins = special_attack and Vector(-8, -8, -8) or trMins
        local traceMaxs = special_attack and Vector(8, 8, 8) or trMaxs
        local Ent, HitPos, _, physbone, trace = WhomILookinAt(owner, attackCone, attackDist)
        local pos = hg.eye(owner)
        trace = util.TraceHull({
                start = pos,
                endpos = pos + owner:GetAimVector() * attackDist,
                filter = {owner, hg.GetCurrentCharacter(owner)},
                mins = traceMins,
                maxs = traceMaxs,
        })
        Ent = trace.Entity
        HitPos = trace.HitPos

        local AimVec = owner:GetAimVector()
        local isfur = owner.PlayerClassName == "furry"
        if IsValid(Ent) or (Ent and Ent.IsWorld and Ent:IsWorld()) then
                if string.find(Ent:GetClass(),"break") and Ent:GetBrushSurfaces()[1] and string.find(Ent:GetBrushSurfaces()[1]:GetMaterial():GetName(),"glass") then
                        //Ent:EmitSound("physics/glass/glass_sheet_impact_hard"..math_random(3)..".wav")

                        //if math_random(1,8) == 8 and Ent:Health() < 250 then
                                hg.organism.AddWoundManual(owner, math.Rand(50,75) * 1, vector_origin, AngleRand(), owner:LookupBone("ValveBiped.Bip01_"..(rand and "R" or "L").."_Hand"), CurTime())
                                //Ent:Fire("Break")
                                //Ent.Broken = true
                        //end

                        //owner:LagCompensation(false) // idiot

                        //return
                end

                local inv = owner:GetNetVar("Inventory",{})
                local havekastet = inv["Weapons"] and inv["Weapons"]["hg_brassknuckles"]
                local SelfForce, Mul = 110, 1 * (havekastet and 1.7 or 1)
                if self:IsEntSoft(Ent) then
                        SelfForce = 25
                    if Ent:IsPlayer() and IsValid(Ent:GetActiveWeapon()) and Ent:GetActiveWeapon().GetBlocking and Ent:GetActiveWeapon():GetBlocking() and not hg.RagdollOwner(Ent) then
                                if owner.PlayerClassName == "furry" then
                                        sound.Play("pwb/weapons/knife/hit"..math_random(1,4)..".ogg", HitPos, 60, math_random(90, 110))
                                elseif special_attack then
                                        sound.Play("weapons/melee/blunt_light"..math_random(8)..".wav", HitPos, 58, math_random(90, 110))
                                        PlayPunchSound(HitPos, 60)
                                else
                                        PlayPunchSound(HitPos, 65, true)
                                end
                                if owner:IsBerserk() then
                                        sound.Play("zbattle/berserk/unarmed" .. math_random(1, 9) .. ".wav", HitPos, 90, math_random(90, 110), 0.1 + owner.organism.berserk / 2)
                                end
                        else
                                local snd = special_attack and "weapons/melee/blunt_heavy"..math_random(6)..".wav" or "Flesh.ImpactHard"
                                if owner.PlayerClassName == "furry" then
                                        sound.Play("pwb/weapons/knife/hit"..math_random(1,4)..".ogg", HitPos, 80, math_random(105, 125))
                                elseif special_attack then
                                        sound.Play(snd, HitPos, 60, math_random(90, 110))
                                        PlayPunchSound(HitPos, 62)
                                else
                                        PlayPunchSound(HitPos, 75, true)
                                end
                                if owner:IsBerserk() then
                                        sound.Play("zbattle/berserk/unarmed" .. math_random(1, 9) .. ".wav", HitPos, 90, math_random(90, 110), 0.1 + owner.organism.berserk / 2)
                                end
                        end
                        if havekastet and owner.PlayerClassName ~= "furry" then
                                PlayKnuckledusterSound(HitPos, special_attack and 62 or 74, not special_attack)
                        end
                        if owner.PlayerClassName == "furry" then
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
                        if not isfur and not owner.organism.superfighter and not havekastet and not owner:IsBerserk() and math.random(special_attack and 2 or 1, special_attack and 6 or 4) > 3 then
                                owner.organism.painadd = owner.organism.painadd + (math.random(3, 6) * (special_attack and 2.5 or 1.5))
                                hg.organism.AddWoundManual(owner, math_random(6, 8) * (special_attack and 2 or 1), vector_origin, AngleRand(), owner:LookupBone("ValveBiped.Bip01_"..(rand and "R" or "L").."_Hand"), CurTime())
                        end
                        sound.Play(owner.PlayerClassName == "furry" and "pwb/weapons/knife/hitwall.ogg" or "weapons/melee/blunt_light"..math_random(8)..".wav", HitPos, 65, special_attack and math_random(90, 110) or math_random(105, 125))
                        if owner:IsBerserk() then
                                sound.Play(table.Random(concrete), HitPos, 90, math_random(90, 110), 0.1 + owner.organism.berserk / 2)
                                util.Decal("Rollermine.Crater",HitPos + owner:EyeAngles():Forward() * -1,HitPos - owner:EyeAngles():Forward() * -1, Ent)
                        end
                end

				local runningChargeMul = special_attack and (1 + math_Clamp((owner:GetVelocity():Length() - 100) / 200, 0, 1) * (runningSpecialDamageMul - 1)) or 1
				local incomingSpeed = math.max(Ent:GetVelocity():Dot(-AimVec), 0)
				local incomingDamageMul = 1 + math_Clamp((incomingSpeed - 150) / 450, 0, 1) * (incomingVelocityDamageMul - 1)
				local DamageAmt = ((math_random(special_attack and 6 or 5, special_attack and 8 or 6) * (special_attack and specialDamageMul * runningChargeMul or 1) * incomingDamageMul) * ((isfur and (owner:IsBerserk() and 10 or 0.85)) or 1)) * (self.DamageMul or 1)
                local ent = Ent
                local vec = AimVec

                Ent:PrecacheGibs()

                if string.find(ent:GetClass(),"prop_") and not ent:IsRagdoll() then
                        ent:CallOnRemove("gibbreak",function()
                                ent:GibBreakClient( vec * 100 )
                        end)

                        timer.Simple(1,function()
                                if IsValid(ent) then ent:RemoveCallOnRemove("gibbreak") end
                        end)
                end
                local hitForceVec = AimVec

                if special_attack and not isfur then
                        hitForceVec = (AimVec + owner:EyeAngles():Right() * 0.45):GetNormalized()
                end
                Mul = Mul * (owner.MeleeDamageMul or 1)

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

                local Dam = DamageInfo()
                Dam:SetAttacker(owner)
                Dam:SetInflictor(self)
                Dam:SetDamage(DamageAmt * Mul * 0.85 * (owner.PlayerClassName == "furry" and 5 or 1))
                Dam:SetDamageForce(hitForceVec * Mul ^ 2)
                Dam:SetDamageType((owner.PlayerClassName == "furry" or (Ent:GetClass() == "func_breakable_surf")) and DMG_SLASH or DMG_CLUB)
                Dam:SetDamagePosition(HitPos)
				local isClub = special_attack and Dam:GetDamageType() == DMG_CLUB
				if hg.SetMeleeDamageContact then hg.SetMeleeDamageContact(self, Ent, RefineFistTrace(owner, Ent, trace, pos)) end
				local lightPunch = not special_attack and not isfur and not owner.organism.superfighter and not owner:IsBerserk()
				if self.MeleeDamageContact then
					self.MeleeDamageContact.light = lightPunch
					self.MeleeDamageContact.heavy = not lightPunch
				end
				if lightPunch and hg.TakeLightHit then hg.TakeLightHit(Ent, Dam) else Ent:TakeDamageInfo(Dam) end
				if hg.ClearMeleeDamageContact then hg.ClearMeleeDamageContact(self) end
				SendCoolHandsHitStop(self, trace.HitNormal, special_attack)

				if isClub then
					if Ent:IsPlayer() then
						hg.ApplyBruiseTo(Ent, Ent, HitPos, trace.HitNormal)
					elseif Ent:GetClass() == "prop_ragdoll" then
						local ragOwner = hg.RagdollOwner(Ent)
						if IsValid(ragOwner) and ragOwner:IsPlayer() then
							hg.ApplyBruiseTo(Ent, ragOwner, HitPos, trace.HitNormal)
						end
					end
				end

                SendCoolHandsHitStop(self, trace.HitNormal, special_attack)

                local Phys = Ent:IsPlayer() and Ent:GetPhysicsObject() or Ent:GetPhysicsObjectNum(physbone or 0)

                if Ent:IsPlayer() then
                        Ent:ViewPunch(special_attack and Angle(0, -14, -8) or Angle(-5,0,0))
                end

                if IsValid(Phys) then
                        if Ent:IsPlayer() then Ent:SetVelocity(hitForceVec * SelfForce * 1.5 * (owner.organism.superfighter and 5 or 1) * (1 + owner.organism.berserk * 5)) end
                        Phys:ApplyForceOffset(hitForceVec * 5000 * Mul, HitPos)
                        owner:SetVelocity(AimVec * SelfForce * .8 * (owner.organism.superfighter and 2 or 1) * (1 + owner.organism.berserk / 10))
                end
        end

        if SERVER then
				local combat = hg.GetCombatCondition and hg.GetCombatCondition(owner) or nil
				local org = owner.organism
				local cost = (special_attack and owner:KeyDown(IN_SPEED) and 18 or 5) * (combat and combat.exertion or 1) * hg.GetArmEffortMul(org, {hg.UsesLeftHand(owner) and "larm" or "rarm"})
				org.stamina.subadd = org.stamina.subadd + cost
				hg.organism.ConsumeStamina(org, cost * 0.6 / (org.superfighter and 4 or 1), true)
				hg.organism.RecordMeleeExertion(org, cost)
				hg.organism.ConsumeLimbStamina(org, "arms", cost)
        end

        owner:LagCompensation(false)
end

function SWEP:StartAfflictionAnimation()
	self:SetFists(false)
	self:SetBlocking(false)
	self:SetCheckingAfflictions(false)
	self.admire_started = CurTime()
end

function SWEP:StopAfflictionAnimation()
	self:SetCheckingAfflictions(false)
	self.admire_started = nil
end

function SWEP:Reload()
	if not IsFirstTimePredicted() then return end
	self:SetFists(false)
	self:SetBlocking(false)

	local ent = self:GetCarrying()

	if SERVER then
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

local hg_coolhands = CreateConVar("hg_coolhands", 1, {FCVAR_ARCHIVE, FCVAR_NOTIFY, FCVAR_REPLICATED}, "Give cool hands instead of default hands on spawn")
hook.Add("PlayerSpawn", "Toggle_CoolHands", function(ply)
	if not IsValid(ply) then return end
	if not hg_coolhands:GetBool() or ply.PlayerClassName and ply.PlayerClassName == "headcrabzombie" then return end

	if ply:HasWeapon("weapon_hands_sh") then
		ply:StripWeapon("weapon_hands_sh")
	end
	local hands = ply:Give("weapon_hg_coolhands")
	ply:SelectWeapon("weapon_hg_coolhands")
end)
