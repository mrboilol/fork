hg = hg or {}
hg.organism = hg.organism or {}
hg.organism.fake_spine1 = 1
hg.organism.fake_spine2 = 1
hg.organism.fake_spine3 = 0.75
hg.organism.fake_legs = 1
hg.organism.input_list = hg.organism.input_list or {}

local vecZero, angZero = Vector(), Angle()
local hook_Run = hook.Run
local input_list = hg.organism.input_list
local K = include("homigrad/organism/tier_1/sv_input_config.lua")

local function getDamageAmmoSettings(dmgInfo, bullet)
	local ammoName
	local ammoID = dmgInfo:GetAmmoType()
	if ammoID and ammoID >= 0 then
		ammoName = game.GetAmmoName(ammoID)
	end

	ammoName = ammoName or (bullet and bullet.AmmoType)
	local ammo = ammoName and hg.ammotypeshuy[ammoName]
	return ammo and ammo.BulletSettings
end

local function getBallisticProfile(dmgInfo, bullet, damage, penetration)
	local settings = getDamageAmmoSettings(dmgInfo, bullet) or {}
	local source = bullet or settings
	local diameter = math.max(tonumber(source.Diameter) or tonumber(settings.Diameter) or 7.62, 0.1)
	local speed = math.max(tonumber(source.ImpactSpeed) or tonumber(source.Speed) or tonumber(settings.Speed) or 0, 0)
	local mass = math.max(tonumber(source.Mass) or tonumber(settings.Mass) or 0, 0)
	local kineticEnergy = tonumber(source.KineticEnergy) or (mass > 0 and speed > 0 and mass / 2000 * speed * speed) or damage * 18
	local damageFactor = math.Clamp(math.sqrt(math.max(damage, 1) / 25), 0.55, 2.5)
	local caliberFactor = math.Clamp(math.sqrt(diameter / 9), 0.45, 2.25)
	local energyFactor = math.Clamp((math.max(kineticEnergy, 1) / 500) ^ 0.22, 0.65, 1.8)
	local penetrationTransfer = math.Clamp(damage / math.max(penetration, 1), 0.03, 1)
	local expansionFactor = source.ExpansionMultiplier or settings.ExpansionMultiplier or math.Clamp(0.8 + damageFactor * 0.35 + caliberFactor * 0.2 - penetration / 120 + math.max(damage - 35, 0) / 150 * penetrationTransfer, 0.85, 2.8)
	local permanentRadius = source.PermanentCavityRadius or settings.PermanentCavityRadius or diameter / 50.8 * expansionFactor
	local expansionTrauma = math.max(permanentRadius * 50.8 / diameter - 1, 0)
	local temporaryCavity = source.TemporaryCavity or settings.TemporaryCavity or math.Clamp(0.2 + energyFactor * 0.45 + math.Clamp(speed / 900, 0, 1) * 0.45, 0.35, 1.8)
	local fragmentation = source.BulletFragmentation
	if fragmentation == nil then fragmentation = settings.BulletFragmentation end
	if fragmentation == nil then
		local chance = math.Clamp(math.max(damage - 38, 0) / 180 + math.max(speed - 500, 0) / 2400, 0, 0.32)
		fragmentation = chance > 0 and {
			chance = chance,
			energyThreshold = 0.48,
			energyFraction = math.Clamp(0.1 + damage / 500, 0.1, 0.32),
			damageMul = math.Clamp(0.25 + damage / 220, 0.25, 0.8)
		} or false
	end

	return {
		diameter = diameter,
		speed = speed,
		mass = mass,
		kineticEnergy = kineticEnergy,
		tissueDamage = source.TissueDamage or settings.TissueDamage or math.Clamp(0.45 + damageFactor * 0.3 + caliberFactor * 0.25 + energyFactor * 0.12, 0.65, 2.25),
		temporaryCavity = temporaryCavity,
		fragmentation = fragmentation,
		energyRetention = source.EnergyRetention or settings.EnergyRetention or math.Clamp(0.82 + penetration / (penetration + 50) * 0.14 - math.max(expansionFactor - 1, 0) * 0.3, 0.18, 0.97),
		expansionTrauma = expansionTrauma,
		permanentCavityRadius = permanentRadius,
		expansionRadius = source.ExpansionRadius or settings.ExpansionRadius or math.Clamp(permanentRadius * (0.5 + temporaryCavity) + math.max(damage - 35, 0) / 45, 0, 4.5),
		expansionChance = source.ExpansionChance or settings.ExpansionChance or math.Clamp(0.08 + math.max(damage - 25, 0) / 130 + temporaryCavity * 0.08, 0.08, 0.9),
		nearbyDamageMul = source.NearbyDamageMul or settings.NearbyDamageMul or math.Clamp(0.2 + damageFactor * 0.13 + temporaryCavity * 0.12, 0.25, 0.72),
		grazeDamageMul = source.GrazeDamageMul or settings.GrazeDamageMul or math.Clamp(0.35 + caliberFactor * 0.16 + damageFactor * 0.08, 0.4, 0.82),
		woundMultiplier = source.WoundMultiplier or settings.WoundMultiplier or math.Clamp(damageFactor * 0.45 + caliberFactor * 0.35 + energyFactor * 0.2 + expansionTrauma * 0.65, 0.55, 3.5),
		painMultiplier = source.PainMultiplier or settings.PainMultiplier or math.Clamp(damageFactor * 0.5 + energyFactor * 0.35 + temporaryCavity * 0.15, 0.6, 2.3),
		destructiveMultiplier = source.DestructiveMultiplier or settings.DestructiveMultiplier or math.Clamp(damageFactor * 0.55 + caliberFactor * 0.3 + energyFactor * 0.15 + expansionTrauma * 0.25, 0.55, 2.5) * penetrationTransfer
	}
end

-- Batched timer system to reduce timer overhead
hg.organism.timerQueue = hg.organism.timerQueue or {}
local timerQueue = hg.organism.timerQueue

local function queueTimer(ent, name, delay, func)
	if not IsValid(ent) then return end
	local idx = ent:EntIndex()
	local queue = timerQueue[idx]

	if queue and queue.timerRunning == ent then
		queue[name] = {delay = delay, func = func, time = CurTime() + delay}
		return
	end

	queue = {timerRunning = ent, [name] = {delay = delay, func = func, time = CurTime() + delay}}
	timerQueue[idx] = queue

	local timerName = "hg_org_batch_" .. idx
	timer.Create(timerName, 0.02, 0, function()
		if not IsValid(ent) then
			timerQueue[idx] = nil
			timer.Remove(timerName)
			return
		end

		local cur = CurTime()
		for queuedName, data in pairs(queue) do
			if queuedName ~= "timerRunning" and cur >= data.time then
				queue[queuedName] = nil
				pcall(data.func)
			end
		end

		local key = next(queue)
		if key == "timerRunning" then key = next(queue, key) end
		if key == nil then
			timerQueue[idx] = nil
			timer.Remove(timerName)
		end
	end)
end

local function getHeadshotBloodBody(ent, ply)
	if IsValid(ent) and (ent:IsRagdoll() or ent:IsNPC()) then return ent end
	if not IsValid(ply) then return end

	if IsValid(ply.FakeRagdoll) then return ply.FakeRagdoll end

	local deathRagdoll = ply:GetNWEntity("RagdollDeath")
	if IsValid(deathRagdoll) then return deathRagdoll end

	return ply
end

local function getShotTravelDirection(dmgInfo, inputHole, outputHole, damagePos, ent)
	local entry = inputHole and inputHole[1]
	local exit = outputHole and outputHole[1]
	if entry and exit then
		local direction = exit - entry
		if direction:LengthSqr() > 0 then return direction:GetNormalized() end
	end

	local attacker = dmgInfo:GetAttacker()
	if IsValid(attacker) and attacker != ent then
		local origin = attacker.ShootPos and attacker:ShootPos() or attacker:WorldSpaceCenter()
		local direction = damagePos - origin
		if direction:LengthSqr() > 0 then return direction:GetNormalized() end
	end

	local direction = dmgInfo:GetDamageForce()
	if direction:LengthSqr() > 0 then return direction:GetNormalized() end
	direction = damagePos - ent:WorldSpaceCenter()
	return direction:LengthSqr() > 0 and direction:GetNormalized() or ent:GetForward()
end

local function isFatalHeadshot(org)
	return org.alive == false or (org.brain or 0) >= 0.7
end

local function shouldSquirtHeadshotBlood(org, impact, hitgroup, damage, outputHole)
	if hitgroup ~= HITGROUP_HEAD or impact.armorStopped then return false end
	local throughHead = outputHole and #outputHole > 0
	if isFatalHeadshot(org) then return math.Rand(0, 1) < (throughHead and 0.55 or 0.3) end
	if damage <= 0 then return false end
	local brainDestroyed = impact.brainHit and (org.brain or 0) >= 0.7
	local skullPunch = (impact.skullHit or (org.skull or 0) >= 1) and damage >= 20
	if not throughHead and not (brainDestroyed and skullPunch) then return false end
	local chance = throughHead and 0.7 or math.Clamp(damage / 80, 0.25, 0.8)

	return math.Rand(0, 1) < chance
end

local function sendHeadshotBloodSquirt(ent, ply, damagePos, direction, outputHole, smallCaliber, fatal)
	local headBoneName = "ValveBiped.Bip01_Head1"
	local bone = IsValid(ent) and ent:LookupBone(headBoneName)
	local mat = bone and ent:GetBoneMatrix(bone)
	if not mat then return end
	local localPos, localAng = WorldToLocal(damagePos, direction:Angle(), mat:GetTranslation(), mat:GetAngles())
	local localExit = outputHole and outputHole[1]
	if localExit then localExit = WorldToLocal(localExit, direction:Angle(), mat:GetTranslation(), mat:GetAngles()) end
	local org = IsValid(ent) and ent.organism
	local attempts = 0
	local function send()
		attempts = attempts + 1
		if org and IsValid(ply) and ply.organism ~= org then return end
		local rag = getHeadshotBloodBody(ent, ply)
		if not IsValid(rag) or (rag == ply and (ply.headExplodePending or (fatal and not ply:Alive() and attempts < 20))) then
			if attempts < 20 then timer.Simple(0.05, send) end
			return
		end

		local holder = org or rag
		if rag.headexploded or (holder.bloodsquirtedAt and CurTime() - holder.bloodsquirtedAt < 1) then return end

		bone = rag:LookupBone(headBoneName)
		mat = bone and rag:GetBoneMatrix(bone)
		if not mat then
			if attempts < 20 then timer.Simple(0.05, send) end
			return
		end

		holder.bloodsquirtedAt = CurTime()

		local function sendJet(pos, dir)
			net.Start("bloodsquirt")
			net.WriteEntity(rag)
			net.WriteUInt(rag:EntIndex(), 16)
			net.WriteString(headBoneName)
			net.WriteMatrix(mat)
			net.WriteVector(pos)
			net.WriteVector(dir)
			net.WriteUInt(0, 8)
			net.SendPVS(pos)
		end

		local strength = smallCaliber and 4 or 2
		local pos, ang = LocalToWorld(localPos, localAng, mat:GetTranslation(), mat:GetAngles())
		local travel = ang:Forward()
		sendJet(pos, -travel * strength)
		if localExit then
			local exitPos = LocalToWorld(localExit, localAng, mat:GetTranslation(), mat:GetAngles())
			sendJet(exitPos, travel * strength)
		end
	end

	timer.Simple(0, send)
end

local torsoSquirtOrganChance = {
	heart = 0.7,
	aorta = 0.8,
	arteria = 0.7,
	rarmartery = 0.6,
	larmartery = 0.6,
	rlegartery = 0.6,
	llegartery = 0.6,
	lungsL = 0.35,
	lungsR = 0.35,
	liver = 0.4,
	flank = 0.3,
	gut = 0.2,
}

local function rollTorsoBloodSquirt(org, impact, hitgroup)
	if impact.armorStopped or org.alive == false or (tonumber(org.pulse) or 0) < 20 then return false end
	local chance = impact.squirtChance or 0
	if hitgroup == HITGROUP_CHEST or hitgroup == HITGROUP_STOMACH then chance = math.max(chance, 0.08) end
	return chance > 0 and math.Rand(0, 1) < chance
end

local function sendTorsoBloodSquirt(ent, ply, boneName, damagePos, direction, outputHole)
	local org = IsValid(ent) and ent.organism
	if not org or not boneName or (org.torsoSquirtAt and CurTime() - org.torsoSquirtAt < 0.4) then return end
	org.torsoSquirtAt = CurTime()

	timer.Simple(0, function()
		local rag = getHeadshotBloodBody(ent, ply)
		if not IsValid(rag) then return end
		local bone = rag:LookupBone(boneName)
		local mat = bone and rag:GetBoneMatrix(bone)
		if not mat then return end

		local function sendJet(pos, dir)
			net.Start("bloodsquirt")
			net.WriteEntity(rag)
			net.WriteUInt(rag:EntIndex(), 16)
			net.WriteString(boneName)
			net.WriteMatrix(mat)
			net.WriteVector(pos)
			net.WriteVector(dir)
			net.WriteUInt(math.random(22, 40), 8)
			net.SendPVS(pos)
		end

		local strength = math.Rand(2.5, 4)
		sendJet(damagePos, -direction * strength)
		local exitPos = outputHole and outputHole[1]
		if exitPos and math.random() < 0.5 then sendJet(exitPos, direction * strength) end
	end)
end

local function ApplyFatalOrganismDamage(org, dmgInfo)
	local owner = org and org.owner
	if not IsValid(owner) or org.fatalDamageQueued then return end
	org.fatalDamageQueued = true
	org.alive = false

	local attacker = IsValid(dmgInfo:GetAttacker()) and dmgInfo:GetAttacker() or game.GetWorld()
	local inflictor = IsValid(dmgInfo:GetInflictor()) and dmgInfo:GetInflictor() or attacker
	timer.Simple(0, function()
		if not IsValid(owner) then return end
		if owner:IsPlayer() then
			if owner:Alive() and not owner.headExplodePending then owner:Kill() end
			return
		end
		if owner:IsNPC() or owner:IsNextBot() then
			local fatal = DamageInfo()
			fatal:SetDamage(math.max(owner:Health(), 1) + 10000)
			fatal:SetDamageType(DMG_GENERIC)
			fatal:SetAttacker(attacker)
			fatal:SetInflictor(inflictor)
			owner.hgFatalOrganismDamage = true
			owner:TakeDamageInfo(fatal)
			owner.hgFatalOrganismDamage = nil
		end
	end)
end

local softLayerEnergy = {
	lungsL = 0.02,
	lungsR = 0.02,
	trachea = 0.01,
	heart = 0.05,
	liver = 0.05,
	flank = 0.05,
	gut = 0.04,
}

local function getLayerEnergyFraction(name, bone, impact)
	if name == "aorta" or string.find(name, "arter", 1, true) then return 0.01 end
	if bone <= 0 then return softLayerEnergy[name] or 0.035 end
	local fraction = 0.06 + bone * 0.28
	if name == "chest" then fraction = fraction * 0.75 end
	local penetrationFactor = math.Clamp(math.sqrt(10 / impact.initialPenetration), 0.6, 1.3)
	return math.Clamp(fraction * penetrationFactor * math.Rand(0.85, 1.15), 0.01, 0.4)
end

local function Trace_Bullet(box, hit, ricochet, impact, org, organs, dmg, dmgInfo, dir, isRifleBullet)
	local organ = box[8] or (box[6] and organs[box[6]][box[7]])
	if not organ then return 0 end
	local name = organ[1]
	if not name then return 0 end
	local armorContact = string.find(name, "vest", 1, true) or string.find(name, "helmet", 1, true) or string.find(name, "armor", 1, true) or string.find(name, "visor", 1, true)
	if impact.tissueOnly and not (armorContact or string.find(name, "mask", 1, true)) then return 0 end
	if impact.ballisticVersion then
		local energyFraction = math.Clamp(impact.energyBefore / impact.initialEnergy, 0, 1)
		local expansionTrauma = not armorContact and (impact.expansionTrauma or 0) or 0
		local organDamageMul = impact.tissueDamage * (1 + impact.temporaryCavity * 0.35 + expansionTrauma * 0.5)
		organDamageMul = organDamageMul * (impact.contactDamageMul or 1)
		local fragmentation = impact.fragmentation
		if istable(fragmentation) and not impact.fragmentationOccurred and energyFraction >= (fragmentation.energyThreshold or 0.65) and math.Rand(0, 1) <= (fragmentation.chance or 0) then
			impact.fragmentationOccurred = true
			impact.fragmentationActive = true
			impact.fragmentationEnergy = math.Clamp(fragmentation.energyFraction or 0.2, 0, 0.6)
			organDamageMul = organDamageMul * (1 + (fragmentation.damageMul or 0.5))
		end
		dmgInfo:SetDamageType(impact.rawDamageType)
		dmgInfo:SetDamage(impact.rawDamage * energyFraction * organDamageMul)
	end
	dmg = dmgInfo:GetDamage() / 25
	if org.superfighter and not (string.find(name,"vest") or string.find(name,"helmet")) then return 0 end
	if name == "gut" then
		org.lastGibHitGroup = HITGROUP_STOMACH
		org.lastGibHitTime = CurTime()
	end
	local bone = organ[2] or 0
	local func = input_list[name]
	local isBrainLobe = string.StartWith(name, "brain")
	local oldBrainLobe = isBrainLobe and (org[name] or 0) or 0
	local hook_info = {
		restricted = false,
		dmg = dmg,
	}
	
	hook_Run("PreTraceOrganBulletDamage", org, bone, dmg, dmgInfo, box, dir, hit, ricochet, organ, hook_info, impact)
	
	dmg = hook_info.dmg
	
	if func and !hook_info.restricted then
		if isBrainLobe and impact.organContact == "direct" then impact.brainPenetrated = true end
		local oldSkull = name == "skull" and org.skull or 0
		local resistance = func(org, bone, dmg, dmgInfo, box[6], dir, hit, ricochet, impact, organ)
		if string.find(name, "^[rl][al][re][mg][ud]") then impact.limbBoneHit = true end
		if name == "skull" and (org.skull or 0) > oldSkull then impact.skullHit = true end
		local hitSoundLevel = isBrainLobe and (org[name] or 0) > oldBrainLobe and 3 or hg.organism.HitSoundOrgans[name]
		if hitSoundLevel then impact.hitSoundLevel = math.max(impact.hitSoundLevel or 0, hitSoundLevel) end
		local squirtChance = torsoSquirtOrganChance[name]
		if squirtChance then impact.squirtChance = math.max(impact.squirtChance or 0, squirtChance) end

		if isRifleBullet and name == "skull" then resistance = (resistance or 0) * 0.35 end
		local brainDelta = isBrainLobe and math.max((org[name] or 0) - oldBrainLobe, 0) or 0
		if isBrainLobe and brainDelta > 0 and dmgInfo:IsDamageType(DMG_CLUB) then
			impact.brainHit = true
		end
		if name == "jaw" and impact.bullet and impact.bullet.StopsInJaw then
			return {
				penetrationCost = impact.penetrationBefore,
				energyCost = impact.energyBefore,
				stopped = true
			}
		end

		if istable(resistance) or not impact.ballisticVersion then return resistance end

		local penetrationCost = math.max((resistance or 0) * impact.penetrationBefore, 0)
		local layerCost = bone > 0 and math.max(bone * 2, 0.35) or 0.2
		local skullBroken = name == "skull" and org.skull >= 1
		if skullBroken then layerCost = 0.2 end
		local layerEnergyFraction = getLayerEnergyFraction(name, bone, impact)
		local energyCost = impact.energyBefore * layerEnergyFraction
		local expansionCost = math.Clamp((impact.expansionTrauma or 0) * 0.22, 0, 0.6)
		energyCost = math.min(impact.energyBefore, energyCost + impact.energyBefore * ((1 - math.Clamp(impact.energyRetention or 0.85, 0.05, 1)) * 0.35 + expansionCost))
		if bone > 0 then penetrationCost = penetrationCost + impact.penetrationBefore * layerEnergyFraction * 0.5 end
		if skullBroken then energyCost = energyCost * (oldSkull >= 1 and 0.15 or 0.4) end
		local bullet = impact.bullet or {}
		local caliberFactor = math.Clamp(math.sqrt(math.max(bullet.Diameter or 7.62, 1) / 7.62), 0.6, 1.35)
		local penetrationFactor = math.Clamp((bullet.Penetration or impact.initialPenetration) / 8, 0.35, 1.8)
		local pelletFactor = 1 + math.Clamp((bullet.Pellets or 1) - 1, 0, 12) * 0.025
		local brainTransfer = caliberFactor * penetrationFactor * pelletFactor
		if isBrainLobe then
			if brainDelta > 0 and hg.organism.AddBrainHemorrhage then
				hg.organism.AddBrainHemorrhage(org, math.Clamp(0.01 + brainDelta * 0.35, 0.01, 0.14), math.Clamp(0.0003 + brainDelta * 0.003, 0.0003, 0.004))
			end
			impact.brainHit = impact.brainHit or brainDelta > 0
			if brainDelta > 0 then
				impact.brainLobesHit = impact.brainLobesHit or {}
				impact.brainLobesHit[name] = true
			end
			local brainEnergyRetention = math.Clamp(tonumber(bullet.BrainEnergyRetention) or 0, 0, 1)
			if brainEnergyRetention > 0 then
				energyCost = math.max(energyCost, impact.energyBefore * (1 - brainEnergyRetention))
			else
				local maxBrainCost = math.Clamp(0.95 - math.Clamp((brainTransfer - 0.45) * 0.22, 0, 0.35), 0.58, 0.95)
				energyCost = math.max(energyCost, impact.energyBefore * math.Clamp(0.28 + brainDelta * 0.3, 0.28, maxBrainCost))
			end
		end
		if impact.fragmentationActive then
			energyCost = math.min(impact.energyBefore, energyCost + impact.initialEnergy * impact.fragmentationEnergy)
			impact.fragmentationActive = nil
		end
		local result = {
			penetrationCost = penetrationCost + layerCost,
			energyCost = energyCost,
			stopped = (impact.expansionTrauma or 0) > 0 and impact.energyBefore - energyCost <= impact.initialEnergy * 0.05
		}
		if isBrainLobe and brainDelta > 0 then
			local energyAfter = math.max(impact.energyBefore - energyCost, 0)
			local energyAfterFraction = energyAfter / math.max(impact.initialEnergy, 0.01)
			local passesBrain = energyAfterFraction > 0.08 and energyAfterFraction * brainTransfer > 0.06
			if bullet.StopsInBrain or not passesBrain then
				result.stopped = true
				local lobes = impact.brainLobesHit
				if table.Count(lobes) == 1 and math.Rand(0, 1) < math.Clamp(1 - brainTransfer * 0.9, 0.05, 0.85) then
					local others = {}
					for _, lobe in ipairs({"brainFrontal", "brainParietal", "brainTemporal", "brainOccipital"}) do
						if not lobes[lobe] then others[#others + 1] = lobe end
					end
					local other = others[math.random(#others)]
					input_list[other](org, bone, dmg * 0.7, dmgInfo, box[6], dir, hit, ricochet, impact, organ)
					lobes[other] = true
				end
			end
			if table.Count(impact.brainLobesHit or {}) >= 2 or (org.brain or 0) >= 0.95 then
				org.brain = 1
				if not (org.alive ~= false and IsValid(org.owner) and org.owner:IsPlayer() and hg.organism.KillFatalBrainDamage(org, true)) then
					org.alive = false
					ApplyFatalOrganismDamage(org, dmgInfo)
				end
			end
		end
		return result
	else
		return 0
	end
end

local exitProbeLength = 40
local exitTissueDrag = 0.005

local function resolveBulletExit(ent, entryPos, travel, impact, reach, naturalExit)
	if impact.stopped or impact.armorStopped or impact.energy <= 0 then return {} end
	travel = travel:GetNormalized()
	local tr = util.TraceLine({
		start = entryPos + travel * exitProbeLength,
		endpos = entryPos + travel,
		filter = function(hitEnt) return hitEnt == ent end,
		mask = MASK_SHOT,
		ignoreworld = true,
	})
	if not tr.Hit or tr.StartSolid or tr.Entity ~= ent then return naturalExit end

	local pathLength = tr.HitPos:Distance(entryPos)
	local exitCos = travel:Dot(tr.HitNormal)
	local tissueRetention = math.Clamp(impact.energyRetention or 1, 0.05, 1) ^ (pathLength / 12)
	local expansionDrag = math.exp(-(impact.expansionTrauma or 0) * pathLength / 18)
	local exitEnergy = impact.energy / impact.initialEnergy * (1 - math.Clamp(pathLength * exitTissueDrag, 0, 0.25)) * tissueRetention * expansionDrag
	impact.energy = impact.initialEnergy * exitEnergy
	impact.energyAfter = impact.energy
	local reachFactor = math.Clamp((reach - pathLength) / math.max(pathLength * 0.3, 2) + 0.5, 0, 1)
	local energyFactor = math.Clamp((exitEnergy - 0.05) / 0.15, 0, 1)
	local angleFactor = math.Clamp((exitCos - 0.08) * 1.9, 0, 1)
	if math.Rand(0, 1) >= reachFactor * energyFactor * angleFactor then return {} end

	impact.exitHitNormal = tr.HitNormal
	return {tr.HitPos}
end

local function Trace_Blast(box, amt, organ, org, organs, dmg, dmgInfo)
	dmg = dmgInfo:GetDamage() / 25
	if not organ then return 0 end
	local name = organ[1]
	if not name then return 0 end
	if org.superfighter and not (string.find(name,"vest") or string.find(name,"helmet")) then return 0 end
	local bone = organ[2] or 0
	local func = input_list[name]

	local amount = amt * dmg
	
	return func and (func(org, 1, amount, dmgInfo, box[6], vector_origin, true, false, nil, organ) or 0) or 0
end

local dir = Vector(0, 0, 0)
local CurTime = CurTime
local angZero = Angle(0, 0, 0)

local function AddGibDamageStack(org, hitgroup, damage)
	org.gibdmgstack = org.gibdmgstack or {}
	org.gibdmgstack[hitgroup] = org.gibdmgstack[hitgroup] or {0, CurTime()}
	local stack = org.gibdmgstack[hitgroup]
	local curtime = CurTime()
	stack[1] = math.max((stack[1] or 0) - (curtime - (stack[2] or curtime)) * (K.gib_damage_decay[hitgroup] or 0), 0) + damage
	stack[2] = curtime
	return stack[1]
end

local function DamageBodyPart(org, hitgroup, damage, maxHealth)
	maxHealth = maxHealth or K.body_part_health[hitgroup]
	if not maxHealth then return end
	org.gibhealth = org.gibhealth or {}
	org.gibhealth[hitgroup] = org.gibhealth[hitgroup] or {maxHealth, CurTime()}

	local health = org.gibhealth[hitgroup]
	local curtime = CurTime()
	health[1] = math.min((health[1] or maxHealth) + (curtime - (health[2] or curtime)) * (K.body_part_heal[hitgroup] or 0), maxHealth)
	health[1] = math.max(health[1] - damage, 0)
	health[2] = curtime
	return maxHealth - health[1]
end

local RagdollDamageBoneMul = {
	[HITGROUP_LEFTLEG] = 0.25,
	[HITGROUP_RIGHTLEG] = 0.25,
	[HITGROUP_GENERIC] = 1,
	[HITGROUP_LEFTARM] = 0.25,
	[HITGROUP_RIGHTARM] = 0.25,
	[HITGROUP_CHEST] = 1,
	[HITGROUP_STOMACH] = 1,
	[HITGROUP_HEAD] = 2
}

local RagdollForceBoneMul = {
	[HITGROUP_LEFTLEG] = 0.5,
	[HITGROUP_RIGHTLEG] = 0.5,
	[HITGROUP_GENERIC] = 1,
	[HITGROUP_LEFTARM] = 0.5,
	[HITGROUP_RIGHTARM] = 0.5,
	[HITGROUP_CHEST] = 1,
	[HITGROUP_STOMACH] = 1,
	[HITGROUP_HEAD] = 0.5
}

local bonetohitgroup = {
	["ValveBiped.Bip01_Head1"] = HITGROUP_HEAD,
	["ValveBiped.Bip01_L_UpperArm"] = HITGROUP_LEFTARM,
	["ValveBiped.Bip01_L_Forearm"] = HITGROUP_LEFTARM,
	["ValveBiped.Bip01_L_Hand"] = HITGROUP_LEFTARM,
	["ValveBiped.Bip01_R_UpperArm"] = HITGROUP_RIGHTARM,
	["ValveBiped.Bip01_R_Forearm"] = HITGROUP_RIGHTARM,
	["ValveBiped.Bip01_R_Hand"] = HITGROUP_RIGHTARM,
	["ValveBiped.Bip01_Pelvis"] = HITGROUP_STOMACH,
	["ValveBiped.Bip01_Spine2"] = HITGROUP_CHEST,
	["ValveBiped.Bip01_Spine1"] = HITGROUP_STOMACH,
	["ValveBiped.Bip01_Spine4"] = HITGROUP_CHEST,
	["ValveBiped.Bip01_Spine"] = HITGROUP_STOMACH,
	["ValveBiped.Bip01_L_Thigh"] = HITGROUP_LEFTLEG,
	["ValveBiped.Bip01_L_Calf"] = HITGROUP_LEFTLEG,
	["ValveBiped.Bip01_L_Foot"] = HITGROUP_LEFTLEG,
	["ValveBiped.Bip01_R_Thigh"] = HITGROUP_RIGHTLEG,
	["ValveBiped.Bip01_R_Calf"] = HITGROUP_RIGHTLEG,
	["ValveBiped.Bip01_R_Foot"] = HITGROUP_RIGHTLEG
}

local stomachFallbackBones = {
	"ValveBiped.Bip01_Spine1",
	"ValveBiped.Bip01_Spine",
	"ValveBiped.Bip01_Pelvis",
}

local function getDamageHitgroup(ent, bone, dmgPos, contactBoneName)
	local translatedBone = bone and bone >= 0 and ent:TranslatePhysBoneToBone(bone) or -1
	local bonename = contactBoneName or (translatedBone and translatedBone >= 0 and ent:GetBoneName(translatedBone) or nil)
	local hitgroup = bonetohitgroup[bonename] or HITGROUP_GENERIC
	if not ent:IsRagdoll() or hitgroup ~= HITGROUP_GENERIC then return hitgroup, bonename end

	for _, physNum in ipairs({0, 1}) do
		local realPhysNum = hg.realPhysNum and hg.realPhysNum(ent, physNum) or physNum
		local phys = ent:GetPhysicsObjectNum(realPhysNum)
		if IsValid(phys) and isvector(dmgPos) and dmgPos:DistToSqr(phys:GetPos()) < 1225 then return HITGROUP_STOMACH, "ValveBiped.Bip01_Pelvis" end
	end
	for _, name in ipairs(stomachFallbackBones) do
		local fallbackBone = ent:LookupBone(name)
		local matrix = fallbackBone and ent:GetBoneMatrix(fallbackBone)
		if matrix and isvector(dmgPos) and dmgPos:DistToSqr(matrix:GetTranslation()) < 625 then return HITGROUP_STOMACH, name end
	end
	return hitgroup, bonename
end

local function getHeadImpactAxis(ent)
	local headBone = ent:LookupBone("ValveBiped.Bip01_Head1")
	local neckBone = ent:LookupBone("ValveBiped.Bip01_Neck1") or ent:LookupBone("ValveBiped.Bip01_Spine4")
	if not headBone or not neckBone then return end

	local headPhysBone = ent:TranslateBoneToPhysBone(headBone)
	local headPhys = headPhysBone and headPhysBone >= 0 and ent:GetPhysicsObjectNum(headPhysBone)
	local headPos = IsValid(headPhys) and headPhys:GetPos() or ent:GetBonePosition(headBone)
	local neckPos = ent:GetBonePosition(neckBone)
	if not isvector(headPos) or not isvector(neckPos) then return end

	local axis = headPos - neckPos
	if axis:LengthSqr() <= 1 then return end
	return axis:GetNormalized()
end

function hg.GetHeadWeightLoad(ent, direction)
	local headBone = ent:LookupBone("ValveBiped.Bip01_Head1")
	local headPhys = headBone and ent:GetPhysicsObjectNum(ent:TranslateBoneToPhysBone(headBone))
	if not IsValid(headPhys) then return 0 end

	local center, mass = Vector(), 0
	for i = 0, ent:GetPhysicsObjectCount() - 1 do
		local phys = ent:GetPhysicsObjectNum(i)
		if IsValid(phys) then
			center:Add(phys:GetPos() * phys:GetMass())
			mass = mass + phys:GetMass()
		end
	end
	if mass <= 0 then return 0 end
	center:Div(mass)

	return math.Clamp(((headPhys:GetPos() - center):GetNormalized():Dot(direction) - 0.5) * 2, 0, 1)
end

local function getBoneAxis(ent, bonename)
	if not bonename or not ent.LookupBone then return end

	local bone = ent:LookupBone(bonename)
	if not bone or bone < 0 then return end

	local bonePos = ent:GetBonePosition(bone)
	local parent = ent:GetBoneParent(bone)
	local parentPos = parent and parent >= 0 and ent:GetBonePosition(parent)
	if isvector(bonePos) and isvector(parentPos) then
		local axis = bonePos - parentPos
		if axis:LengthSqr() > 1 then return axis:GetNormalized() end
	end

	local matrix = ent:GetBoneMatrix(bone)
	return matrix and matrix:GetAngles():Forward():GetNormalized()
end

local function getGibbedHeadForcePhys(ent, physBone)
	if not ent.headexploded then return physBone end
	local bone = ent:TranslatePhysBoneToBone(physBone or 0)
	if bone ~= ent:LookupBone("ValveBiped.Bip01_Head1") then return physBone end
	for _, name in ipairs({"ValveBiped.Bip01_Neck1", "ValveBiped.Bip01_Spine4", "ValveBiped.Bip01_Spine2"}) do
		local fallback = ent:LookupBone(name)
		local translated = fallback and ent:TranslateBoneToPhysBone(fallback)
		if translated and translated >= 0 and IsValid(ent:GetPhysicsObjectNum(translated)) then return translated end
	end
	return physBone
end

local hitgrouptolimb = {
	[HITGROUP_LEFTLEG] = "lleg",
	[HITGROUP_RIGHTLEG] = "rleg",
	[HITGROUP_LEFTARM] = "larm",
	[HITGROUP_RIGHTARM] = "rarm",
}

local function injuredPartPainMul(org, hitgroup)
	local limb = hitgrouptolimb[hitgroup]
	local bone = 0
	if limb then
		local up, down = hg.GetLimbSegmentDamage(org, limb)
		bone = math.max(up, down)
		if org[limb .. "_up_disl"] or org[limb .. "_down_disl"] or org[limb .. "dislocation"] then bone = math.max(bone, 0.6) end
	end

	local soft = 0
	local softLimb = hg.SoftTissue and hg.SoftTissue.HITGROUP_LIMBS[hitgroup]
	if softLimb then soft = math.Clamp(hg.SoftTissue.GetLimb(org, softLimb) / hg.SoftTissue.Config.limbMax, 0, 1) end

	return math.min(1 + bone * 1.5 + soft * 1.0, 3)
end

hg.bonetohitgroup = bonetohitgroup

function hg.SetMeleeDamageContact(inflictor, ent, trace, forceHead, trauma)
	if not IsValid(inflictor) or not IsValid(ent) or not trace then return end

	local traceEnt = IsValid(trace.Entity) and trace.Entity or ent
	local boneName
	local hitBoxBone = trace.HitBoxBone
	if hitBoxBone == nil and not traceEnt:IsRagdoll() and trace.HitBox ~= nil and traceEnt.GetHitBoxBone then
		hitBoxBone = traceEnt:GetHitBoxBone(trace.HitBox, traceEnt.GetHitboxSet and traceEnt:GetHitboxSet() or 0)
	end
	if hitBoxBone ~= nil and hitBoxBone >= 0 and traceEnt.GetBoneName then
		boneName = traceEnt:GetBoneName(hitBoxBone)
	elseif traceEnt:IsRagdoll() and trace.PhysicsBone ~= nil and traceEnt.TranslatePhysBoneToBone and traceEnt.GetBoneName then
		local bone = traceEnt:TranslatePhysBoneToBone(trace.PhysicsBone)
		if bone and bone >= 0 then boneName = traceEnt:GetBoneName(bone) end
	end

	local boneHitGroup = boneName and bonetohitgroup[boneName]
	local head = boneHitGroup == HITGROUP_HEAD or (not boneHitGroup and (forceHead or trace.HitGroup == HITGROUP_HEAD))
	local hitGroup = boneHitGroup or (head and HITGROUP_HEAD or trace.HitGroup)

	inflictor.MeleeDamageContact = {
		entity = ent,
		physicsBone = trace.PhysicsBone,
		boneName = boneName,
		hitGroup = hitGroup,
		head = head,
		trauma = trauma,
		hitPos = trace.HitPos,
		normal = trace.Normal,
		hitNormal = trace.HitNormal,
		impactRadius = math.Clamp(tonumber(inflictor.AccessoryImpactRadius or inflictor.PenetrationSize) or 1, 0, 3),
		equipmentProcessed = trace.HGEquipmentProcessed,
		equipmentPenetration = trace.HGEquipmentPenetration,
		armorModelHits = trace.HGArmorModelHits,
		armorModelContact = trace.HGArmorModelContact,
		equipmentScale = trace.HGEquipmentScale,
		expires = CurTime() + 0.1,
	}
end

function hg.LightHitShrugs(ply)
	if not IsValid(ply) or (ply.hgLightHitUntil or 0) <= CurTime() then return false end
	return ply.organism and ply.organism.alive or false
end

function hg.TakeLightHit(ent, dmgInfo)
	local ply = ent:IsRagdoll() and hg.RagdollOwner(ent) or ent
	local org = IsValid(ply) and ply:IsPlayer() and ply.organism
	if not org or ply:HasTrait("pushover") then
		ent:TakeDamageInfo(dmgInfo)
		return
	end

	local needfake, needotrub = org.needfake, org.needotrub
	local consciousness, posture = org.consciousness, org.postureOtrubUntil
	ply.hgLightHitUntil = CurTime() + 0.15
	ent:TakeDamageInfo(dmgInfo)
	if org.needotrub and not needotrub then
		org.consciousness, org.postureOtrubUntil = consciousness, posture
	end
	org.needfake, org.needotrub = needfake, needotrub
end

function hg.ClearMeleeDamageContact(inflictor)
	if IsValid(inflictor) then inflictor.MeleeDamageContact = nil end
end

hg.amputeetable = {
	["ValveBiped.Bip01_L_Forearm"] = "larm",
	["ValveBiped.Bip01_L_Hand"] = "larm",
	["ValveBiped.Bip01_R_Forearm"] = "rarm",
	["ValveBiped.Bip01_R_Hand"] = "rarm",
	["ValveBiped.Bip01_L_Calf"] = "lleg",
	["ValveBiped.Bip01_L_Foot"] = "lleg",
	["ValveBiped.Bip01_R_Calf"] = "rleg",
	["ValveBiped.Bip01_R_Foot"] = "rleg"
}

local hitgrouptobone = {}
for bon,hitgroup in pairs(bonetohitgroup) do
	hitgrouptobone[hitgroup] = hitgrouptobone[hitgroup] or {}
	table.insert(hitgrouptobone[hitgroup],bon)
end

local function getBulletContactBone(ent, trace, dmgPos)
	local forwardedBone = trace.HGContactBoneName and ent:LookupBone(trace.HGContactBoneName)
	local boneIndex = forwardedBone or trace.HitBoxBone
	if not forwardedBone and ent:IsRagdoll() and trace.PhysicsBone and trace.PhysicsBone >= 0 then boneIndex = nil end
	if boneIndex == nil and not ent:IsRagdoll() and trace.HitBox ~= nil and ent.GetHitBoxBone then
		boneIndex = ent:GetHitBoxBone(trace.HitBox, ent.GetHitboxSet and ent:GetHitboxSet() or 0)
	end
	if boneIndex and boneIndex < 0 then boneIndex = nil end
	local boneName = boneIndex and boneIndex >= 0 and ent:GetBoneName(boneIndex) or nil
	local physicsBone = trace.PhysicsBone
	if not boneName and physicsBone and physicsBone >= 0 then
		local translatedBone = ent:TranslatePhysBoneToBone(physicsBone)
		boneName = translatedBone and translatedBone >= 0 and ent:GetBoneName(translatedBone) or nil
	end
	local hitgroup = trace.HitGroup
	if not forwardedBone and trace.HitBoxBone == nil and not ent:IsRagdoll()
		and hitgrouptobone[hitgroup] and bonetohitgroup[boneName] ~= hitgroup then
		local nearestDistance = math.huge
		for _, name in ipairs(hitgrouptobone[hitgroup]) do
			local candidate = ent:LookupBone(name)
			local matrix = candidate and ent:GetBoneMatrix(candidate)
			local distance = matrix and matrix:GetTranslation():DistToSqr(dmgPos)
			if distance and distance < nearestDistance then
				boneIndex, boneName, nearestDistance = candidate, name, distance
			end
		end
	end
	boneIndex = boneIndex or (boneName and ent:LookupBone(boneName))
	if boneIndex and boneIndex >= 0 then
		local translated = ent:TranslateBoneToPhysBone(boneIndex)
		if translated and translated >= 0 then physicsBone = translated end
	end
	return physicsBone, boneName
end

local function forwardOrganismDamage(ent, rag, dmgInfo)
	local traces = hg.BallisticDamageTrace
	local original = traces and traces[dmgInfo]
	if original and original.Entity == ent then
		local _, boneName = getBulletContactBone(ent, original, original.HitPos)
		local trace = table.Copy(original)
		trace.Entity = rag
		trace.HitBox = nil
		trace.HitBoxBone = nil
		trace.HGContactBoneName = boneName
		local bone = boneName and rag:LookupBone(boneName)
		trace.PhysicsBone = bone and rag:TranslateBoneToPhysBone(bone) or nil
		trace.HitGroup = bonetohitgroup[boneName] or HITGROUP_GENERIC
		local sourceBone = boneName and ent:LookupBone(boneName)
		local sourceMatrix = sourceBone and ent:GetBoneMatrix(sourceBone)
		local targetMatrix = bone and rag:GetBoneMatrix(bone)
		if sourceMatrix and targetMatrix then
			local direction = isvector(original.Normal) and original.Normal:Angle() or angle_zero
			local pos, ang = WorldToLocal(original.HitPos, direction, sourceMatrix:GetTranslation(), sourceMatrix:GetAngles())
			local targetPos, targetAng = LocalToWorld(pos, ang, targetMatrix:GetTranslation(), targetMatrix:GetAngles())
			trace.HitPos = targetPos
			if isvector(original.Normal) then trace.Normal = targetAng:Forward() end
		end
		traces[dmgInfo] = trace
	end
	local activeHit = hg.ActiveBallisticHit
	local activeTrace = activeHit and activeHit.trace
	if activeHit and traces then activeHit.trace = traces[dmgInfo] end
	rag:TakeDamageInfo(dmgInfo)
	if activeHit then activeHit.trace = activeTrace end
	if traces then traces[dmgInfo] = original end
end

local function adoptActiveBallisticHit(dmgInfo)
	local activeHit = hg.ActiveBallisticHit
	if not activeHit or not dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT + DMG_SNIPER) then return end
	local traces = hg.BallisticDamageTrace
	if traces and activeHit.trace and not traces[dmgInfo] then traces[dmgInfo] = activeHit.trace end
	local processed = hg.EquipmentImpact and hg.EquipmentImpact.ProcessedDamage
	if processed and activeHit.processed and not processed[dmgInfo] then processed[dmgInfo] = activeHit.processed end
end

hg.DeathCam = false

function hg.organism.GasDamage(org, dmg, dmgInfo)
	hg.organism.input_list.lungsR(org, 1, dmg / 10, dmgInfo)
	hg.organism.input_list.lungsL(org, 1, dmg / 10, dmgInfo)
	hg.organism.input_list.trachea(org, 1, dmg / 10, dmgInfo)

end

function hg.organism.RadDamage(org, dmg, dmgInfo)
	hg.organism.GasDamage(org, dmg, dmgInfo)

	hg.organism.input_list.liver(org,nil,dmg / 20,dmgInfo)
	hg.organism.input_list.flank(org,nil,dmg / 20,dmgInfo)
	hg.organism.input_list.gut(org,nil,dmg / 20,dmgInfo)
end

local limbs = {
	["lleg"] = "ValveBiped.Bip01_L_Calf",
	["rleg"] = "ValveBiped.Bip01_R_Calf",
	["larm"] = "ValveBiped.Bip01_L_Forearm",
	["rarm"] = "ValveBiped.Bip01_R_Forearm",
	["lhand"] = "ValveBiped.Bip01_L_Hand",
	["rhand"] = "ValveBiped.Bip01_R_Hand",
	["llegup"] = "ValveBiped.Bip01_L_Thigh",
	["rlegup"] = "ValveBiped.Bip01_R_Thigh",
	["larmup"] = "ValveBiped.Bip01_L_UpperArm",
	["rarmup"] = "ValveBiped.Bip01_R_UpperArm",
}

local function getHeadImpactPos(ent, fallback)
	local headBone = ent:LookupBone("ValveBiped.Bip01_Head1")
	if headBone then
		local matrix = ent:GetBoneMatrix(headBone)
		if matrix then return matrix:GetTranslation() end
		local pos = ent:GetBonePosition(headBone)
		if pos and pos ~= ent:GetPos() then return pos end
	end

	return fallback
end

local sounds = {
	Sound("gore/blast.mp3"),
	Sound("gore/blast2.mp3"),
	Sound("gore/blast3.mp3"),
	Sound("gore/blast4.mp3"),
	Sound("gore/chop2.mp3"),
	Sound("gore/chop3.mp3"),
	Sound("gore/chop4.mp3"),
	Sound("gore/chop5.mp3"),
	Sound("gore/chop6.mp3"),
}

local function painRegionForHitgroup(hitgroup)
	if hitgroup == HITGROUP_HEAD then return "head" end
	if hitgroup == HITGROUP_LEFTLEG or hitgroup == HITGROUP_RIGHTLEG then return "lower" end
	return "body"
end

local function hypoxiaShockMultiplier(org)
	local o2 = org.o2 and tonumber(org.o2[1]) or 30
	return 1 + math.Clamp((15 - o2) / 15, 0, 1) * 0.5
end

function hg.organism.AddTraumaticShock(org, trauma, multiplier)
	if not org then return 0 end

	trauma = math.max(tonumber(trauma) or 0, 0)
	local excess = trauma - K.traumatic_shock_threshold
	if excess <= 0 then return 0 end

	local resistance = math.max(tonumber(org.traumaResistanceMul) or 1, 1)
	local shock = math.Clamp(excess * 0.55 + math.sqrt(excess) * 0.75, 0, 30)
	shock = shock * math.max(tonumber(multiplier) or 1, 0) * hypoxiaShockMultiplier(org) / resistance / (1 + math.max(org.adrenaline or 0, 0) * 0.45)
	org.shock = math.min((org.shock or 0) + shock, 95)

	return shock
end

local ents_Create = ents.Create
local childLimbs = {
	["larmup"] = {"larm", "lhand"},
	["rarmup"] = {"rarm", "rhand"},
	["larm"] = {"lhand"},
	["rarm"] = {"rhand"},
	["llegup"] = {"lleg"},
	["rlegup"] = {"rleg"},
}

local requestedLimbBase = {
	lhand = "larm",
	rhand = "rarm",
	larmup = "larm",
	rarmup = "rarm",
	llegup = "lleg",
	rlegup = "rleg",
}

local upperBoneLimbs = {
	["ValveBiped.Bip01_L_UpperArm"] = "larmup",
	["ValveBiped.Bip01_R_UpperArm"] = "rarmup",
	["ValveBiped.Bip01_L_Thigh"] = "llegup",
	["ValveBiped.Bip01_R_Thigh"] = "rlegup",
}

local amputationDamageEvents = setmetatable({}, {__mode = "k"})

local function skullAllowsHeadGib(org)
	return not org or org.skull == nil or org.skull >= 1
end

local function headGibJawMul(org)
	return org and (org.skull or 0) >= 1 and (org.jaw or 0) >= 1 and 0.75 or 1
end

local function limbSegmentsAllowAmputation(org, limb)
	local base = requestedLimbBase[limb] or limb
	if org[base .. "_up"] == nil then return true end
	if org[base .. "amputated"] then return (org[base .. "_up"] or 0) >= 1 end
	return (org[base .. "_up"] or 0) >= 1 and (org[base .. "_down"] or 0) >= 1
end

function hg.organism.ResolveAmputationLimb(org, bonename, hitgroup)
	if not org then return end
	local upperLimb = upperBoneLimbs[bonename]
	local baseLimb = upperLimb and requestedLimbBase[upperLimb]
	if upperLimb and org[baseLimb.."amputated"] and not org[upperLimb.."amputated"] then
		return upperLimb
	end

	local resolvedHitgroup = hitgroup
	if not hitgrouptolimb[resolvedHitgroup] then resolvedHitgroup = bonetohitgroup[bonename] end
	return hg.amputeetable[bonename] or hitgrouptolimb[resolvedHitgroup]
end

function hg.organism.AmputateLimb(org, limb, noShake, dmgInfo)
	local baseLimb = requestedLimbBase[limb]
	if limb == "lhand" or limb == "rhand" or (baseLimb and not org[baseLimb.."amputated"]) then
		limb = baseLimb
	end
	if not limb then return false end

	local damageLimb = requestedLimbBase[limb] or limb
	local damageCuts = dmgInfo and amputationDamageEvents[dmgInfo]
	if damageCuts and damageCuts[damageLimb] then return false end

	local amputatedKey = limb.."amputated"
	if org[amputatedKey] == nil or org[amputatedKey] then return false end

	local owner = org.owner
	local ply = owner
	if IsValid(ply) and not ply:IsPlayer() then
		ply = (hg.RagdollOwner and hg.RagdollOwner(ply)) or (IsValid(ply.ply) and ply.ply) or ply:GetNWEntity("ply")
	end
	if org.torsoamputated or (IsValid(ply) and (ply.__hgTorsoPending or ply.__hgTorsoBlastQueued or ply:GetNWBool("hgTorsoSevered", false))) then return end

	local bone = limbs[limb]
	if !bone or !IsValid(org.owner) then return false end
	local boneIdx = org.owner:LookupBone(bone)
	local len = boneIdx and boneIdx > 0 and org.owner:BoneLength(boneIdx) or 10
	local vec = Vector(len, 0, 0)
	local ang = Angle()
	local boneup = (boneIdx and boneIdx > 0 and org.owner:GetBoneName(boneIdx - 1)) or bone

	local obsoleteArteries = {}
	local obsoleteWoundBones = {}
	for _, childLimb in ipairs(childLimbs[limb] or {}) do
		if org[childLimb.."amputated"] then
			local childBone = limbs[childLimb]
			obsoleteArteries[childBone.."artery"] = true
			local childBoneIdx = org.owner:LookupBone(childBone)
			if childBoneIdx and childBoneIdx > 0 then
				obsoleteWoundBones[org.owner:GetBoneName(childBoneIdx - 1)] = true
			end
		end
	end
	
	if not org.superfighter then
		local wnds = {}

		for i, tbl in pairs(org.arterialwounds) do
			if tbl[7] != bone.."artery" and not obsoleteArteries[tbl[7]] then
				table.insert(wnds, tbl)
			end
		end
		table.insert(wnds, {10, vec, ang, boneup, CurTime(), Vector(-100, 0, 0), bone.."artery"})

		org.arterialwounds = wnds
		hg.organism.MarkArterialWoundsNetDirty(org)

		if next(obsoleteWoundBones) then
			local wounds = {}
			for _, wound in pairs(org.wounds) do
				if not obsoleteWoundBones[wound[4]] then table.insert(wounds, wound) end
			end
			org.wounds = wounds
			hg.organism.MarkWoundsNetDirty(org, true)
		end
	elseif not noShake and hg.organism.CanTouchHealth(org) and org.owner:IsPlayer() then
		org.owner:SetHealth(math.max(org.owner:Health() - 25, 1))
	end

	org[amputatedKey] = true
	if dmgInfo then
		damageCuts = damageCuts or {}
		damageCuts[damageLimb] = true
		amputationDamageEvents[dmgInfo] = damageCuts
	end

	local region = (limb == "lleg" or limb == "rleg" or limb == "llegup" or limb == "rlegup") and "lower" or "body"
	if hg.organism.AddPain then hg.organism.AddPain(org, 80, region) else org.painadd = math.min((org.painadd or 0) + 80, 150) end
	if hg.organism.AddInstantPain then hg.organism.AddInstantPain(org, 40, region) else org.avgpain = math.min((org.avgpain or 0) + 40, 150) end
	org.shock = math.min((org.shock or 0) + 40, 95)
	org.immobilization = math.min((org.immobilization or 0) + 45, 100)
	org.fearadd = math.min((org.fearadd or 0) + 2, 3)
	if IsValid(org.owner) and org.owner:IsPlayer() and org.owner:Alive() then
		org.owner:AddTraumaAdrenaline(1)
		if hg.QueuePainScream and (not hg.organism.CanFeelPain or hg.organism.CanFeelPain(org, region)) then hg.QueuePainScream(org.owner) end
		if hg.LightStunPlayer then hg.LightStunPlayer(org.owner, 3) end
	end

	if not org.superfighter then
		for i = 1, 5 do
			hg.organism.AddWoundManual(org.owner, 50, vec + VectorRand(-2, 2), ang, boneup, CurTime() + math.Rand(0, 2))
		end
	end

    if hg.organism.input_list[limb.."up"] then
        local dmgInfo = DamageInfo()
        hg.organism.input_list[limb.."up"](org, 0, 5, dmgInfo)
    end

	org.owner:EmitSound(sounds[math.random(#sounds)], 95, math.random(95, 105), 2)
	
	local ent = hg.GetCurrentCharacter(org.owner)
	if not IsValid(ent) then ent = org.owner end
	local gibBone = ent:LookupBone(bone)
	local gibPos = ent:WorldSpaceCenter()
	if gibBone and gibBone > 0 then
		local bpos = ent:GetBonePosition(gibBone)
		if bpos and bpos:DistToSqr(ent:GetPos()) > 1 then gibPos = bpos end
	end
	SpawnMeatGore(ent, gibPos, 4)

	if not noShake then
		util.ScreenShake(ent:GetPos(), 12, 8, 0.8, 400, false, nil, 1, true, true, true)
	end

	hook.Run("OnAmputateLimb", org, ent, limb)

	if org.owner:IsNPC() then
		org.shock = 100
	end

	net.Start("organism_send")
	local tbl = {}
	tbl[limb.."amputated"] = true
	tbl.owner = org.owner
	net.WriteTable(tbl)
	net.WriteBool(true)
	net.WriteBool(false)
	net.WriteBool(false)
	net.WriteBool(true) // вот эта шняга отвечает за то чтобы оно просто мерджнуло и всё
	net.SendPVS(IsValid(org.owner) and org.owner:GetPos() or ent:GetPos())
	return true
end

function hg.organism.SetMissingLimb(org, limb)
	local baseLimb = requestedLimbBase[limb]
	if limb == "lhand" or limb == "rhand" or (baseLimb and not org[baseLimb .. "amputated"]) then
		limb = baseLimb
	end
	if not limb then return false end

	local amputatedKey = limb .. "amputated"
	if org[amputatedKey] == nil or org[amputatedKey] then return false end
	if not IsValid(org.owner) then return false end

	org[amputatedKey] = true

	net.Start("organism_send")
	local tbl = {}
	tbl[amputatedKey] = true
	tbl.owner = org.owner
	net.WriteTable(tbl)
	net.WriteBool(true)
	net.WriteBool(false)
	net.WriteBool(false)
	net.WriteBool(true)
	net.SendPVS(org.owner:GetPos())
	return true
end

--hg.organism.AmputateLimb(Entity(2).organism, "rarm")

local function chooseWoundBleedStyle(severity)
	if severity < 6 then return 1 end
	local venousChance = math.Clamp(0.16 + (severity - 6) / 30, 0.16, 0.52)
	return math.Rand(0, 1) < venousChance and 2 or 1
end

local function findNearbyWound(org, bone, localPos)
	local nearest, nearestDistance
	for _, wound in pairs(org.wounds or {}) do
		if wound[4] ~= bone or not isvector(wound[2]) then continue end
		local distance = wound[2]:DistToSqr(localPos)
		if distance <= 6.25 and (not nearestDistance or distance < nearestDistance) then
			nearest, nearestDistance = wound, distance
		end
	end
	return nearest
end

local function worsenWound(org, wound, severity)
	local now = CurTime()
	wound[1] = math.max(tonumber(wound[1]) or 0, 0) + math.max(severity, 0.01)
	wound[5] = now
	wound.openedAt = now
	wound.initialSeverity = math.max(tonumber(wound.initialSeverity) or 0, wound[1])
	wound.visualBleedRate = math.max(wound[1] * 0.24, 0.1)
	return wound
end

local function addOrReopenWound(org, severity, localPos, localAng, bone, time, woundType)
	local wound = findNearbyWound(org, bone, localPos)
	if wound then
		wound.woundType = woundType or wound.woundType
		return worsenWound(org, wound, severity)
	end

	if #org.wounds >= 30 then
		for index = #org.wounds, 1, -1 do
			if (tonumber(org.wounds[index][1]) or 0) <= 0 then
				table.remove(org.wounds, index)
				break
			end
		end
	end

	if #org.wounds >= 30 then
		if not org.wounds[1] then return end
		org.wounds[1].woundType = woundType or org.wounds[1].woundType
		return worsenWound(org, org.wounds[1], severity)
	end

	wound = {severity, localPos, localAng, bone, time, chooseWoundBleedStyle(severity)}
	wound.woundType = woundType or "trauma"
	wound.visualBleedRate = math.max(severity * 0.24, 0.1)
	table.insert(org.wounds, wound)
	return wound
end

local function emitWoundImpact(ent, wound)
	if not IsValid(ent) or not wound then return end
	local body = ent
	if ent:IsPlayer() and hg.GetCurrentCharacter then
		local current = hg.GetCurrentCharacter(ent)
		if IsValid(current) then body = current end
	end
	if not IsValid(body) then return end

	local bone = body:LookupBone(wound[4] or "")
	local matrix = bone and bone >= 0 and body:GetBoneMatrix(bone)
	local pos, normal = body:WorldSpaceCenter(), vector_up
	if matrix then
		pos = LocalToWorld(wound[2] or vector_origin, wound[3] or angle_zero, matrix:GetTranslation(), matrix:GetAngles())
		normal = matrix:GetAngles():Forward()
	end

	local effect = EffectData()
	effect:SetOrigin(pos)
	effect:SetNormal(normal)
	effect:SetMagnitude(1)
	effect:SetScale(0.8)
	effect:SetRadius(2)
	hg.BloodImpactEffect(effect, true, true)
end

local woundDecals = {
	bullet = "Impact.Flesh",
	slash = "ManhackCut",
	trauma = "Impact.Flesh",
}

local function placeWoundDecal(ent, pos, normal, woundType)
	local body = ent
	if ent:IsPlayer() and hg.GetCurrentCharacter then
		local current = hg.GetCurrentCharacter(ent)
		if IsValid(current) then body = current end
	end
	if not IsValid(body) or body:WaterLevel() >= 2 then return end
	util.Decal(woundDecals[woundType] or woundDecals.trauma, pos + normal * 2, pos - normal * 2)
end

local function arteryOpenedThisHit(org)
	local now = CurTime()
	for _, wound in ipairs(org.arterialwounds or {}) do
		if (tonumber(wound[5]) or 0) >= now then return true end
	end
	return false
end

local function entryBleedShare(org, impact, hasExit)
	local share = 0.5
	if not arteryOpenedThisHit(org) then
		local caliber = (impact and impact.woundMultiplier or 1) + math.min(impact and impact.expansionTrauma or 0, 3) * 0.5
		share = math.Clamp(caliber * 0.12, 0.1, 0.5)
	end
	if not hasExit then share = math.Clamp(share * 2.5, 0.25, 1) end
	return share
end

function hg.organism.AddWound(ent, tr, bone, dmgInfo, dmgPos, dmgBlood, inputHole, outputHole, impact)
	local org = ent.organism
	if org.superfighter then return end
	local traceNormal = isvector(tr.Normal) and tr.Normal:GetNormalized() or nil
	if traceNormal and traceNormal:LengthSqr() == 0 then traceNormal = nil end
	local hitNormal = isvector(tr.HitNormal) and tr.HitNormal:GetNormalized() or nil
	if hitNormal and hitNormal:LengthSqr() == 0 then hitNormal = nil end
	hitNormal = hitNormal or (traceNormal and -traceNormal) or vector_up
	traceNormal = traceNormal or -hitNormal
	local woundType = dmgInfo:IsDamageType(DMG_SLASH) and "slash"
		or dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT) and "bullet"
		or "trauma"
	
	local hasHitBone = isnumber(bone) and bone >= 0
	local physBone = hasHitBone and bone or 0
	local bone = ent:TranslatePhysBoneToBone(physBone)
	if bone and dmgInfo:IsDamageType(DMG_CLUB + DMG_VEHICLE + DMG_CRUSH + DMG_FALL) then
		local localPos, _, woundBone = hg.organism.GetWoundAnchor(ent, dmgPos + hitNormal, (-traceNormal):Angle(), hasHitBone and bone or nil)
		local wound = localPos and findNearbyWound(org, woundBone, localPos)
		if wound and (tonumber(wound[1]) or 0) > 0 then
			worsenWound(org, wound, math.Clamp(dmgInfo:GetDamage() / 18, 0.15, 6))
				hg.SimpleHealth.TagWoundBrute(org, wound, dmgInfo, 1)
			table.sort(org.wounds, function(a, b) return a[1] > b[1] end)
			hg.organism.MarkWoundsNetDirty(org, true)
			return wound
		end
	end
	
	if bone and dmgBlood > 0 then
		local surfacePos = isvector(dmgPos) and dmgPos or nil
		local ballistic = dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT)
		local hasExit = ballistic and outputHole[1] ~= nil
		local entryShare = ballistic and entryBleedShare(org, impact, hasExit) or 1
		local forceBonePos = dmgInfo:IsDamageType(DMG_BLAST) or (dmgInfo:GetAttacker():IsNPC() and not ballistic) or (ent:IsPlayer() and ent:InVehicle())
		for i = 1, 2 do
			local matrix = bone >= 0 and ent:GetBoneMatrix(bone)
			local bonePos = matrix and matrix:GetTranslation()

			if not bonePos then return end

			if i == 2 and not hasExit then continue end

			dmgPos = (i == 1 and (surfacePos or inputHole[1]) or outputHole[1]) or bonePos

			if forceBonePos then dmgPos = bonePos end

			local localPos, localAng, woundBone = hg.organism.GetWoundAnchor(ent, dmgPos + ((i == 1 and 1 or -1) * hitNormal), ((i == 1 and -1 or 1) * traceNormal):Angle(), i == 1 and hasHitBone and bone or nil)
			if not localPos then continue end
			local exitBleedMul = i == 2 and impact and 1 + math.min(impact.expansionTrauma or 0, 3) * 0.75 or 1
			local woundShare = i == 1 and entryShare or 1 - entryShare
			local made = addOrReopenWound(org, dmgBlood * woundShare * exitBleedMul, localPos, localAng, woundBone, CurTime(), woundType)
				hg.SimpleHealth.TagWoundBrute(org, made, dmgInfo, hasExit and 0.5 or 1)
			placeWoundDecal(ent, dmgPos, i == 1 and hitNormal or (impact and impact.exitHitNormal or -hitNormal), woundType)
			
			table.sort(org.wounds, function(a, b) return a[1] > b[1] end)

			hg.organism.MarkWoundsNetDirty(org, true)
		end
	end
end

function hg.organism.AddWoundManual(ent,dmgBlood,localPos,localAng,bone,time)
	local org = ent.organism
	if org.superfighter then return end
	
	if isnumber(bone) then bone = ent:GetBoneName(bone) end
	local wound

	wound = addOrReopenWound(org, dmgBlood / 2, localPos, localAng, bone, time)
	
	table.sort(org.wounds, function(a, b) return a[1] > b[1] end)

	hg.organism.MarkWoundsNetDirty(org, true)
	emitWoundImpact(ent, wound)
	return wound
end

--[[hook.Add( "PlayerDeath", "GlobalDeathMessage", function( victim, inflictor, attacker )
	if victim:IsAdmin() or victim:IsSuperAdmin() then return end
    victim:Kick("uh... you died")
end )
PrintMessage(HUD_PRINTCENTER,"SYNC ON")]]--
--

local headcrabs = {
	["npc_headcrab"] = true,
	["npc_headcrab_fast"] = true,
	["npc_headcrab_black"] = true,
}

local headcrabsmodels = {
	["npc_headcrab"] = "models/nova/w_headcrab.mdl",
	["npc_headcrab_fast"] = "models/headcrab.mdl",
	["npc_headcrab_black"] = "models/headcrabblack.mdl",
}

local hg_norespawn = ConVarExists("hg_norespawn") and GetConVar("hg_norespawn") or CreateConVar("hg_norespawn",0,FCVAR_SERVER_CAN_EXECUTE,"Disable respawns in any gamemode (useful for hg_sync)",0,1)

hook.Add("PlayerDeathThink","stoprespawning",function()
	if hg_norespawn:GetBool() then return true end
end)

--util.AddNetworkString("tracePosesSend")
--util.AddNetworkString("wound_debug")
util.AddNetworkString("hg_bloodimpact")
util.AddNetworkString("hg_gore_spray")
util.AddNetworkString("hg_damage_flash")

function hg.SendDamageFlash(ply, strength, dmgInfo)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return end
	local hitPos = dmgInfo and dmgInfo:GetDamagePosition() or vector_origin
	if hitPos:IsZero() and dmgInfo then
		local source = IsValid(dmgInfo:GetInflictor()) and dmgInfo:GetInflictor() or dmgInfo:GetAttacker()
		if IsValid(source) and source ~= ply then hitPos = source:WorldSpaceCenter() end
	end
	net.Start("hg_damage_flash")
	net.WriteFloat(strength)
	net.WriteVector(hitPos)
	net.Send(ply)
end

function hg.GoreSpray(pos, dir, intensity, radial, exitPos)
	if not isvector(pos) or not intensity or intensity < 0.75 then return end
	dir = isvector(dir) and dir:LengthSqr() > 0.0001 and dir:GetNormalized() or vector_up
	net.Start("hg_gore_spray")
	net.WriteVector(pos)
	net.WriteNormal(dir)
	net.WriteFloat(math.min(intensity, 24))
	net.WriteBool(radial and true or false)
	net.WriteBool(isvector(exitPos))
	if isvector(exitPos) then net.WriteVector(exitPos) end
	net.SendPVS(pos)
end
--util.AddNetworkString("blood particle explode")
util.AddNetworkString("bloodsquirt")

local hg_developer = ConVarExists("hg_developer") and GetConVar("hg_developer") or CreateConVar("hg_developer",0,FCVAR_SERVER_CAN_EXECUTE,"Toggle developer mode (enables damage traces)",0,1)

local npcDmg = {
	npc_combine_s = {
		["ValveBiped.Bip01_Head1"] = 0.5,
		["ValveBiped.Bip01_L_UpperArm"] = 0.5,
		["ValveBiped.Bip01_L_Forearm"] = 0.5,
		["ValveBiped.Bip01_L_Hand"] = 1,
		["ValveBiped.Bip01_R_UpperArm"] = 0.5,
		["ValveBiped.Bip01_R_Forearm"] = 0.5,
		["ValveBiped.Bip01_R_Hand"] = 1,
		["ValveBiped.Bip01_Pelvis"] = {0.1,{"MetalSpark"}},
		["ValveBiped.Bip01_Spine2"] = {0.1,{"MetalSpark"}},
		["ValveBiped.Bip01_L_Thigh"] = 0.5,
		["ValveBiped.Bip01_L_Calf"] = 1,
		["ValveBiped.Bip01_L_Foot"] = 1,
		["ValveBiped.Bip01_R_Thigh"] = 0.5,
		["ValveBiped.Bip01_R_Calf"] = 1,
		["ValveBiped.Bip01_R_Foot"] = 1,
	},
	npc_hunter = 1,
	npc_metropolice = {
		["ValveBiped.Bip01_Head1"] = 1,
		["ValveBiped.Bip01_L_UpperArm"] = 1,
		["ValveBiped.Bip01_L_Forearm"] = 1,
		["ValveBiped.Bip01_L_Hand"] = 1,
		["ValveBiped.Bip01_R_UpperArm"] = 1,
		["ValveBiped.Bip01_R_Forearm"] = 1,
		["ValveBiped.Bip01_R_Hand"] = 1,
		["ValveBiped.Bip01_Pelvis"] = {0.25,{"Impact",77}},
		["ValveBiped.Bip01_Spine2"] = {0.25,{"Impact",77}},
		["ValveBiped.Bip01_L_Thigh"] = 1,
		["ValveBiped.Bip01_L_Calf"] = 1,
		["ValveBiped.Bip01_L_Foot"] = 1,
		["ValveBiped.Bip01_R_Thigh"] = 1,
		["ValveBiped.Bip01_R_Calf"] = 1,
		["ValveBiped.Bip01_R_Foot"] = 1,
	},
	npc_zombie = 1,
	npc_zombie_torso = 1,
	npc_zombine = 1,
	npc_poisonzombie = 1,
	npc_fastzombie = 1,
}

function hg.NPCDamage(ent,dmgInfo,npcdmg)
	local tr = hg.GetTraceDamage(ent, dmgInfo:GetDamagePosition(), dmgInfo:GetDamageForce())
	local bone = ent:GetBoneName(ent:TranslatePhysBoneToBone(tr.PhysicsBone))
	
	if istable(npcdmg) then
		if npcdmg[bone] then
			local val = istable(npcdmg[bone]) and npcdmg[bone][1] or npcdmg[bone]
			dmgInfo:ScaleDamage(val)
			if istable(npcdmg[bone]) and npcdmg[bone][2] then
				hg.ArmorEffectEx(ent,dmgInfo,unpack(npcdmg[bone][2]))
			end
		end
	else
		dmgInfo:ScaleDamage(npcdmg)
	end
end

hg.organism.HitSoundOrgans = {
	heart = 3,
	lungsL = 2,
	lungsR = 2,
	liver = 2,
}
hg.organism.HitSoundChance = {
	[2] = 0.4,
	[3] = 0.7,
}

function hg.organism.PlayHitSound(org, dmgInfo, impact, inflictor, melee, pos, arteryCount, damage, inputHole)
	local bullet = impact.ballisticVersion ~= nil
	if not bullet and not (melee and dmgInfo:IsDamageType(DMG_SLASH)) then return end

	local level = 0
	if not impact.armorStopped and (not bullet or #inputHole > 0) then
		level = impact.hitSoundLevel or 0

		for i = arteryCount + 1, #org.arterialwounds do
			local artery = org.arterialwounds[i][7]
			level = math.max(level, (artery == "aorta" or artery == "arteria") and 3 or 2)
		end

		if math.random() >= (hg.organism.HitSoundChance[level] or 0) then level = 0 end
	end

	if not bullet and IsValid(inflictor) then
		inflictor.MeleeHitSerious = inflictor.MeleeHitSerious or level > 0
	end

	if IsValid(inflictor) and inflictor.OwnHitSound then
		if level > 0 then inflictor.HitSoundLevel = math.max(inflictor.HitSoundLevel or 0, level) end
		return
	end

	if level <= 0 then return end

	local prefix = bullet and "pierce" or "blood"
	org.pendingHitSounds = org.pendingHitSounds or {}
	local pending = org.pendingHitSounds
	if pending[prefix] then
		pending[prefix] = math.max(pending[prefix], level)
		return
	end

	pending[prefix] = level
	timer.Simple(0, function()
		sound.Play(prefix .. pending[prefix] .. ".ogg", pos, 70, math.random(95, 105), 1)
		pending[prefix] = nil
	end)
end

function hg.AddHarmToAttacker(dmgInfo, harm, reason)
	local ply = dmgInfo:GetAttacker()

	if IsValid(ply) and ply:IsPlayer() then
		hg.AddHarm(ply, harm, reason)
	end
end

function hg.AddHarm(ply, harm, reason)
	if hg_developer:GetBool() and isstring(reason) then
		//ply:ChatPrint(reason..": harm count is "..math.Round(harm,2))
	end

	ply.harm = (ply.harm or 0) + (harm or 0)
end

function hg.ExplodeHead(ent, damage, slash, force)
	if !IsValid(ent) then return end
	if ent.headexploded or ent.headExplodePending then return end
	ent.headExplodePending = true
	local sourceEnt = ent
	local sourceOrg = ent.organism

	local ply = ent:IsRagdoll() and hg.RagdollOwner(ent) or ent
	if IsValid(ply) and ply:IsPlayer() and ply.RemoveHeadcrabFromTrauma then
		ply:RemoveHeadcrabFromTrauma(false)
	end
	if ent:IsNPC() and ent.organism then
		ent.organism.shock = 100
		ent.organism.alive = false
	end

	local function finishHeadExplosion(attempt, entityReady)
		if not IsValid(sourceEnt) then return end
		if sourceOrg and IsValid(ply) and ply.organism ~= sourceOrg then return end
		local ent = sourceEnt
		if sourceEnt:IsPlayer() then
			ent = IsValid(sourceEnt.RagdollDeath) and sourceEnt.RagdollDeath
				or sourceEnt:GetNWEntity("RagdollDeath")
		end
		if not IsValid(ent) then
			if IsValid(sourceEnt) and sourceEnt:IsPlayer() and attempt < 40 then
				timer.Simple(0.025, function()
					finishHeadExplosion(attempt + 1, false)
				end)
				return
			end
			if IsValid(sourceEnt) then sourceEnt.headExplodePending = nil end
			return
		end
		if sourceEnt:IsPlayer() and not entityReady then
			timer.Simple(0.1, function()
				finishHeadExplosion(attempt, true)
			end)
			return
		end
		if ent.headexploded then
			if IsValid(sourceEnt) then sourceEnt.headExplodePending = nil end
			return
		end
		ent.headExplodePending = true
		if hg.Appearance and hg.Appearance.DropAccessoriesByPlacement then
			hg.Appearance.DropAccessoriesByPlacement(ent, {face = true, face2 = true, mask = true}, force)
		end
		local headBone = ent:LookupBone("ValveBiped.Bip01_Head1")
		if not headBone or headBone < 0 then
			ent.headExplodePending = nil
			sourceEnt.headExplodePending = nil
			return
		end
		local mat = headBone and ent:GetBoneMatrix(headBone)
		
		Gib_Input(ent, headBone, force, damage)
		ent:EmitSound(sounds[math.random(#sounds)], 100, math.random(90, 110), 2)

		if IsValid(ent) then
			util.ScreenShake(ent:GetPos(), 16, 8, 1.2, 450, false, nil, 1, true, true, true)
		end
		
		if mat then
			local pos = mat:GetTranslation()
			local neckBone = ent:LookupBone("ValveBiped.Bip01_Neck1")
			local neckMat = neckBone and ent:GetBoneMatrix(neckBone)
			local outward = neckMat and (pos - neckMat:GetTranslation()) or mat:GetAngles():Forward()
			if outward:LengthSqr() < 0.01 then outward = mat:GetAngles():Forward() end
			local dir = outward:GetNormalized() * 5.5
			
			net.Start("bloodsquirt")
			net.WriteEntity(ent)
			net.WriteUInt(ent:EntIndex(), 16)
			net.WriteString("ValveBiped.Bip01_Head1")
			net.WriteMatrix(mat)
			net.WriteVector(pos)
			net.WriteVector(dir)
			net.WriteUInt(0, 8)
			net.SendPVS(pos)
		end
		
		if not ent.organism then
			ent.headexploded = true
			ent.headExplodePending = nil
			if IsValid(sourceEnt) then sourceEnt.headExplodePending = nil end
			return
		end
		ent.organism.headamputated = true
		ent.headexploded = true
		ent.headExplodePending = nil
		if IsValid(sourceEnt) then sourceEnt.headExplodePending = nil end

		if IsValid(ent.organism.owner) then ent.organism.owner.fullsend = true end
		hg.send_bareinfo(ent.organism)
	end

	if IsValid(ply) and ply:IsPlayer() then
		timer.Simple(0, function()
			if not IsValid(ply) or (sourceOrg and ply.organism ~= sourceOrg) then return end
			if ply:Alive() then
				if not IsValid(ply.FakeRagdoll) then hg.Fake(ply, nil, nil, true, "forced") end
				ply:Kill()
			end
			finishHeadExplosion(0, false)
		end)
	else
		finishHeadExplosion(0, false)
	end
end

local blastGoreLimbs = {"lleg", "rleg", "larm", "rarm"}

local function blastGoreBias(ent, boneName, origin, bodyDist)
	local bone = ent:LookupBone(boneName)
	local bonePos = bone and ent:GetBonePosition(bone)
	if not bonePos then return 1 end
	return math.Clamp(bodyDist / math.max(bonePos:Distance(origin), 1), K.blast_gore_bias_min, K.blast_gore_bias_max)
end

function hg.organism.ApplyBlastGore(ent, org, dmgInfo, damage, force)
	local origin = hg.ActiveBlastOrigin or dmgInfo:GetDamagePosition()
	if origin:LengthSqr() < 1 then return false end

	local bodyPos = ent:WorldSpaceCenter()
	local bodyDist = bodyPos:Distance(origin)
	local reach = K.blast_gore_reach + damage * K.blast_gore_reach_per_damage
	local closeness = math.Clamp(1 - (bodyDist - K.blast_gore_point_blank) / (reach - K.blast_gore_point_blank), 0, 1)
	local severity = closeness * math.Clamp(damage / K.blast_gore_full_damage, 0, 1)
	if severity <= 0 then return false end

	local now = CurTime()
	if (org.lastBlastGoreRoll or 0) + K.blast_gore_latch > now then return false end
	org.lastBlastGoreRoll = now

	local blastDir = bodyPos - origin
	blastDir:Normalize()
	local goreForce = blastDir * 3000 * severity + force

	if hg.FullBodyExplode and not org.fullbodyexploded and math.Rand(0, 1) < K.blast_gore_full_body_chance * severity ^ 3 then
		if hg.FullBodyExplode(ent, goreForce, dmgInfo) then return true end
	end

	for _, limb in ipairs(blastGoreLimbs) do
		if math.Rand(0, 1) < K.blast_gore_limb_chance * severity * blastGoreBias(ent, limbs[limb], origin, bodyDist) then
			hg.organism.AmputateLimb(org, org[limb .. "amputated"] and limb .. "up" or limb, nil, dmgInfo)
		end
	end

	if not org.stomachgibbed and hg.AttachStomachGore and math.Rand(0, 1) < K.blast_gore_stomach_chance * severity ^ 2 then
		hg.AttachStomachGore(ent, goreForce)
	end

	if not ent.headexploded and math.Rand(0, 1) < K.blast_gore_head_chance * severity ^ 2 * blastGoreBias(ent, "ValveBiped.Bip01_Head1", origin, bodyDist) then
		hg.ExplodeHead(ent, 175 + 25 * severity, false, goreForce)
	end

	return false
end

local hg_bloodimpacts =ConVarExists("hg_bloodimpacts") and GetConVar("hg_bloodimpacts") or CreateConVar("hg_bloodimpacts", 0, FCVAR_ARCHIVE + FCVAR_REPLICATED, "Enable custom blood impact effects spray cool kill death", 0, 1)

local net, math, hg, IsValid = net, math, hg, IsValid
local takeRagdollDamage
hook.Add("EntityTakeDamage", "homigrad-damage", function(ent, dmgInfo)
	if ent.hgFatalOrganismDamage then return end
	if dmgInfo:IsDamageType(DMG_DISSOLVE) then return end
	adoptActiveBallisticHit(dmgInfo)

	local attacker = dmgInfo:GetAttacker()
	
	local org = ent.organism

	if hg.TryExtinguisherBulletBlock and hg.TryExtinguisherBulletBlock(ent, dmgInfo) then return true end

	-- Glass damage to ragdoll...
	if IsValid(ent) and string.find(ent:GetClass(),"break") and 
		ent:GetBrushSurfaces() and ent:GetBrushSurfaces()[1] and string.find(ent:GetBrushSurfaces()[1]:GetMaterial():GetName(),"glass") and 
		IsValid(dmgInfo:GetInflictor()) and dmgInfo:GetInflictor() == dmgInfo:GetAttacker() and dmgInfo:GetInflictor().organism then
			--hg.organism.AddWoundManual(dmgInfo:GetInflictor(),math.random(15,25),vector_origin,angle_zero,math.random(0,ent:GetBoneCount()),CurTime()) 
	end
	
	if ent:GetClass() == "npc_bullseye" then
		if dmgInfo:IsDamageType(DMG_BLAST) then return true end

		local rag = IsValid(ent.rag) and ent.rag or IsValid(ent.ply) and ent.ply
	
		if IsValid(rag) then
			forwardOrganismDamage(ent, rag, dmgInfo)
		end
		
		return true
	end

	if not org or not IsValid(org.owner) then return end

	if dmgInfo:GetAttacker():GetClass() == "npc_zombie" then
		--if not org then return end 
		dmgInfo:SetDamageType( org and org.immobilization > 50 and DMG_BLAST or DMG_SLASH )
		attacker.ImmobilizationMul = 2
		attacker.PainMultiplier = 0.5
		attacker.BleedMultiplier = 5
		attacker.Penetration = 5
		dmgInfo:ScaleDamage(1.2)
		--dmgInfo:SetDamagePosition(ent:GetPos())
	end

	--[[if hgIsDoor(ent) and ent.LockedDoor and dmgInfo:IsDamageType(DMG_SLASH) then
		ent.LockedDoor = ent.LockedDoor - dmgInfo:GetDamage()
		if ent.LockedDoor <= 0 then
			ent:Fire("unlock","",0)
		end
	end

	if dmgInfo:IsDamageType(DMG_SLASH) and ent.DuctTape and next(ent.DuctTape) then
		local key = next(ent.DuctTape)
		local duct = ent.DuctTape[key]
		
		duct[2] = duct[2] - dmgInfo:GetDamage()
		if duct[2] <= 0 then
			if IsValid(duct[1]) then
				duct[1]:Remove()
				duct[1] = nil
			end
			ent.DuctTape[key] = nil
		end
	end--]]
	
	--if ent:IsNPC() and npcDmg[ent:GetClass()] then hg.NPCDamage(ent,dmgInfo,npcDmg[ent:GetClass()]) return end
	if ent:IsPlayer() and IsValid(ent.FakeRagdoll) then
		forwardOrganismDamage(ent, ent.FakeRagdoll, dmgInfo)
		return true
	end
	
	if dmgInfo:IsDamageType(DMG_CRUSH) then
		return true
		--if ent:GetVelocity():Length() < 500 - math.min( ((IsValid(dmgInfo:GetAttacker():GetPhysicsObject()) and dmgInfo:GetAttacker():GetClass() == "prop_physics") and dmgInfo:GetAttacker():GetPhysicsObject():GetMass() + dmgInfo:GetAttacker():GetVelocity():Length()/2) or 0, 300) then return end
	end

	local dmgtype = dmgInfo:GetDamageType()
	
	local org = ent.organism
	if not org then return end
	
	local ply = (ent:IsPlayer() and ent) or hg.RagdollOwner(ent)

	org.isPly = IsValid(ply) and ply:IsPlayer()
	if org.godmode then return true end

	if ent == ply and IsValid(ply.FakeRagdoll) and dmgInfo:IsDamageType(DMG_BURN) then
		return true
	end

	if hg.PulseShieldBlock and hg.PulseShieldBlock(ply, ent, dmgInfo) then return true end

	local time = CurTime()

	local inf = IsValid(dmgInfo:GetInflictor()) and not dmgInfo:GetInflictor():IsPlayer() and dmgInfo:GetInflictor() or (dmgInfo:GetAttacker():IsPlayer() and dmgInfo:GetAttacker():GetActiveWeapon()) or dmgInfo:GetAttacker()
	inf = IsValid(inf.weapon) and inf.weapon or inf
	if IsValid(inf) then dmgInfo:SetInflictor(inf) end

	local meleeContact = IsValid(inf) and inf.MeleeDamageContact
	if meleeContact then
		local contactOwner = IsValid(meleeContact.entity) and (hg.RagdollOwner(meleeContact.entity) or meleeContact.entity)
		local damageOwner = hg.RagdollOwner(ent) or ent
		if (meleeContact.entity ~= ent and contactOwner ~= damageOwner) or (meleeContact.expires or 0) < CurTime() then
			meleeContact = nil
		end
	end

	-- Damage scaling handled in FireLuaBullets via ammo damage
	local dmg = dmgInfo:GetDamage()

	local bullet = hg.BallisticDamageInfo and hg.BallisticDamageInfo[dmgInfo] or inf.bullet
	
	local pen = 	( bullet ~= nil and (bullet.ImpactPenetration or bullet.Penetration) ) or
					( IsValid(inf) and inf.Penetration ) or dmg / 2

	pen = pen * (dmgInfo:IsDamageType(DMG_CLUB+DMG_GENERIC) and 1 or 1)
	--pen = pen * ( IsValid(inf) and inf.PenetrationMultiplier or 1 )
	
	local size = 	( bullet ~= nil and bullet.Diameter ) or 
					( IsValid(inf) and inf.PenetrationSize ) or pen / 50

	local maxpen = 	( bullet ~= nil and bullet.MaxPenLen ) or 
					( IsValid(inf) and inf.MaxPenLen ) or 0
	
	if PenetrationGlobal then
		pen = PenetrationGlobal
		
		PenetrationGlobal = nil
	end
	local equipmentImpact = hg.EquipmentImpact and hg.EquipmentImpact.ProcessedDamage[dmgInfo]
	if equipmentImpact and equipmentImpact.penetration then pen = math.min(pen, equipmentImpact.penetration) end

	if MaxPenLenGlobal then
		maxpen = MaxPenLenGlobal

		MaxPenLenGlobal = nil
	end

	local shockMul = 	( bullet ~= nil and bullet.ShockMultiplier ) or
						( IsValid(inf) and inf.ShockMultiplier ) or 1

	local bleedMul = 	( bullet ~= nil and bullet.BleedMultiplier ) or
						( IsValid(inf) and inf.BleedMultiplier ) or 1

	local painMul = 	( bullet ~= nil and bullet.PainMultiplier ) or 
						( IsValid(inf) and inf.PainMultiplier ) or 1

	local immobilizationMul = 	( bullet ~= nil and bullet.ImmobilizationMul) or 
								( IsValid(inf) and inf.ImmobilizationMul ) or 1

	local hurtMul = 	( bullet ~= nil and bullet.HurtMultiplier) or 
						( IsValid(inf) and inf.HurtMultiplier ) or 1

	if bullet and bullet.dmgtype then
		dmgInfo:SetDamageType( bullet.dmgtype )
	end

	if org.superfighter then
		dmgInfo:ScaleDamage(1)
	end

	if dmgInfo:IsDamageType(DMG_BURN) then
		painMul = 0.1
		shockMul = 0.1
	end

	if !dmgInfo:IsDamageType(DMG_BURN) then
		queueTimer(org.owner, "send_info", 0.05, function()
			if !IsValid(org.owner) then return end

			org.owner.fullsend = true
			hg.send_bareinfo(org)

			if IsValid(org.owner) and org.owner.Alive and org.owner:Alive() then
				hg.send_organism(org, org.owner)
			end
		end)
	end

	dir:Set(meleeContact and isvector(meleeContact.normal) and meleeContact.normal or dmgInfo:GetDamageForce())
	dir:Normalize()
	dir:Mul(pen)
	--print(bullet.Penetration, pen, bullet ~= nil)
	--print(dmgInfo:GetDamageType() == DMG_BULLET)

	ent.armors = ent.armors or {}

	if not next(ent.armors) then
		local owner = hg.RagdollOwner(ent)
		if not IsValid(owner) and ent:IsPlayer() then owner = ent end
		if IsValid(owner) then
			if istable(owner.armors) and next(owner.armors) then
				ent.armors = table.Copy(owner.armors)
				ent.armors_health = table.Copy(owner.armors_health or {})
				ent.armors_durability = table.Copy(owner.armors_durability or {})
				ent.armors_regions = table.Copy(owner.armors_regions or {})
				ent.armors_broken = table.Copy(owner.armors_broken or {})
				ent.armors_broken_mul = table.Copy(owner.armors_broken_mul or {})
				ent.armors_shots = table.Copy(owner.armors_shots or {})
			else
				local deathRag = owner:GetNWEntity("RagdollDeath", NULL)
				if IsValid(deathRag) and deathRag.armors then
					ent.armors = deathRag.armors
				end
			end
		end
	end
	
	if dmgInfo:GetInflictor().poisoned2 and dmgInfo:IsDamageType(DMG_SLASH) then
		org.poison4 = CurTime()

		local inflictor = dmgInfo:GetInflictor()
		if isnumber(inflictor.poisoned2) and inflictor.poisoned2 > 1 then
			inflictor.poisoned2 = inflictor.poisoned2 - 1
		else
			inflictor.poisoned2 = nil
		end
	end
	
	local dmgPos = meleeContact and meleeContact.hitPos or dmgInfo:GetDamagePosition()
	local accessoryDamage = dmgInfo:GetDamage()
	local impactRadius = meleeContact and meleeContact.impactRadius or nil
	if meleeContact and meleeContact.equipmentProcessed and hg.EquipmentImpact then
		hg.EquipmentImpact.ProcessedDamage[dmgInfo] = {
			penetration = meleeContact.equipmentPenetration,
			armorHits = meleeContact.armorModelHits,
		}
	end
	if hg.TryAbsorbEquipmentImpact and hg.TryAbsorbEquipmentImpact(ent, dmgInfo, dmgPos, dir, impactRadius) then
		local absorbedImpact = hg.EquipmentImpact and hg.EquipmentImpact.ProcessedDamage[dmgInfo]
		if absorbedImpact and absorbedImpact.parried then return true end
		local damageRatio = dmgInfo:GetDamage() / math.max(accessoryDamage, 0.01)
		dmg = dmgInfo:GetDamage()
		pen = pen * damageRatio
	end
	local tr = hg.BallisticDamageTrace and hg.BallisticDamageTrace[dmgInfo]
	if tr and tr.Entity ~= ent then tr = nil end
	if tr then
		dmgPos = tr.HitPos
		dir = (isvector(tr.Normal) and tr.Normal or dmgInfo:GetDamageForce()):GetNormalized() * pen
	elseif meleeContact then
		tr = {
			Entity = ent,
			Hit = true,
			HitPos = dmgPos,
			Normal = dir:GetNormalized(),
			HitNormal = meleeContact.hitNormal or -dir:GetNormalized(),
			PhysicsBone = meleeContact.physicsBone,
			HitGroup = meleeContact.hitGroup,
		}
	elseif dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT) then
		tr = {Entity = ent, Hit = true, HitPos = dmgPos, Normal = dir:GetNormalized()}
	else
		tr = util.QuickTrace(dmgPos, dir:GetNormalized() * 100)
		if tr.Hit and tr.Entity == ent then
			dmgPos = tr.HitPos
		else
			tr = util.QuickTrace(dmgPos, -(dmgPos - (ent:GetPos() + ent:OBBCenter())))
			if tr.Hit and tr.Entity == ent then
				dir = tr.Normal * pen
				dmgPos = tr.HitPos
			end
		end
	end

	attacker.harm = dmgInfo:GetDamage() / 100
	
	if ply or org.fakePlayer then
		hook_Run("PreHomigradDamage", org.fakePlayer and ent or ply, dmgInfo, hitgroup, ent, attacker.harm, hitBoxs, inputHole)
	end
	
	local dmg_before = dmgInfo:GetDamage()
	local bulletDamage = (bullet ~= nil and bullet.Damage) or dmg_before
	local isRifleBullet = dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT) and
		(pen >= K.rifle_penetration_threshold or
		(pen >= K.rifle_low_penetration_threshold and bulletDamage >= K.rifle_low_penetration_damage_threshold))
	local isBallistic = dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT)
	local ballisticProfile = isBallistic and getBallisticProfile(dmgInfo, bullet, dmg_before, pen) or nil
	local impact = {
		ballisticVersion = isBallistic and 1 or nil,
		pierceSoftArmor = isBallistic and hg.BulletPiercesSoftArmor(dmgInfo, bullet) or nil,
		entity = ent,
		tissueOnly = IsValid(inf) and inf.TissueOnlyDamage,
		bullet = bullet,
		rawDamage = dmg_before,
		rawDamageType = dmgInfo:GetDamageType(),
		initialEnergy = math.max(dmg_before, 0.01),
		energy = math.max(dmg_before, 0.01),
		initialPenetration = math.max(pen, 0.01),
		tissueDamage = ballisticProfile and ballisticProfile.tissueDamage or 1,
		temporaryCavity = ballisticProfile and ballisticProfile.temporaryCavity or 0.5,
		fragmentation = ballisticProfile and ballisticProfile.fragmentation or false,
		energyRetention = ballisticProfile and ballisticProfile.energyRetention or 0.85,
		expansionTrauma = ballisticProfile and ballisticProfile.expansionTrauma or 0,
		permanentCavityRadius = ballisticProfile and ballisticProfile.permanentCavityRadius or 0,
		expansionRadius = ballisticProfile and ballisticProfile.expansionRadius or 0,
		expansionChance = ballisticProfile and ballisticProfile.expansionChance or 0,
		nearbyDamageMul = ballisticProfile and ballisticProfile.nearbyDamageMul or 1,
		grazeDamageMul = ballisticProfile and ballisticProfile.grazeDamageMul or 0.5,
		woundMultiplier = ballisticProfile and ballisticProfile.woundMultiplier or 1,
		painMultiplier = ballisticProfile and ballisticProfile.painMultiplier or 1,
		destructiveMultiplier = ballisticProfile and ballisticProfile.destructiveMultiplier or 1,
		modelArmorHits = equipmentImpact and equipmentImpact.armorHits,
		layerIndex = 0
	}

	org.lastArmorMitigation = 1
	org.lastHeadArmorMitigation = 1
	org.lastHelmetImpactScale = 1
	org.lastArmorSharpStopped = false

	-- Cache organs/hitboxes for this damage event
	local skullOpenBeforeTrace = org.skull == 1
	local cachedOrgans = hg.organism.GetHitBoxOrgans(ent:GetModel(), ent)
	local cachedBoxs, cachedPos, cachedSphere = hg.organism.ShootMatrix(ent, cachedOrgans)

	local lastPos, hitBoxs, inputHole, outputHole, outputDir, distance, tracePoses = nil,{},{},{},{},nil,nil
	local arterialWoundCount = #org.arterialwounds
	if dmgInfo:IsDamageType(DMG_BULLET+DMG_BUCKSHOT+DMG_SLASH+DMG_CLUB+DMG_GENERIC) then
		local traceReach
		local organReach = meleeContact and IsValid(inf) and inf.OrganReach
		if organReach and organReach > dir:Length() then
			dir:Normalize()
			dir:Mul(organReach)
		end
		lastPos, hitBoxs, inputHole, outputHole, outputDir, distance, tracePoses, traceReach = hg.organism.Trace(dmgPos, dir, size, maxpen, cachedBoxs, cachedPos, cachedSphere, cachedOrgans, dmgInfo:IsDamageType(DMG_BULLET+DMG_BUCKSHOT), Trace_Bullet, impact, ent.organism, cachedOrgans, dmg / 25, dmgInfo, dir, isRifleBullet)
		if isBallistic then
			dmgInfo:SetDamageType(impact.rawDamageType)
			if not impact.armorStopped then
				outputHole = resolveBulletExit(ent, dmgPos, outputDir, impact, math.max((traceReach or 0) - 5, 0), outputHole)
			end
		end
		if impact.armorStopped then
			inputHole = {}
			outputHole = {}
		end
		if dmgInfo:IsDamageType(DMG_BULLET+DMG_BUCKSHOT) and outputHole[1] and isvector(outputDir) then
			local exitPos, exitAng, exitBone = hg.organism.GetWoundAnchor(ent, outputHole[#outputHole], (-outputDir):Angle())
			if exitPos then
				for i = arterialWoundCount + 1, #org.arterialwounds do
					org.arterialwounds[i].exitWound = {0, exitPos, exitAng, exitBone}
				end
			end
		end
	elseif dmgInfo:IsDamageType(DMG_BLAST) then
		hg.organism.BlastTrace(dmgInfo:GetDamagePosition(), (ent:GetPos() - dmgInfo:GetDamagePosition()):Length() / 200, dmg * 2, cachedBoxs, cachedOrgans, Trace_Blast, ent.organism, cachedOrgans, dmg / 300, dmgInfo)
		hg.organism.AddWoundManual(ent,dmg,vector_origin,angle_zero,math.random(0,ent:GetBoneCount()),CurTime())
		if (ent.hgGoreBlastNext or 0) < CurTime() then
			ent.hgGoreBlastNext = CurTime() + 0.15
			local center = ent:WorldSpaceCenter()
			hg.GoreSpray(center, center - dmgInfo:GetDamagePosition(), dmg / 12, true)
		end
	end

	if attacker:IsPlayer() then
		ent:SetPhysicsAttacker(attacker, 15)
	end

	--\\ rp dopolneniye
	if !inf.ShouldAttackOnce or !inf.attackedOnce then
		if dmgInfo:IsDamageType(DMG_BULLET+DMG_BUCKSHOT) then
			org.bulletwounds = org.bulletwounds + 1
		end

		if dmgInfo:IsDamageType(DMG_SLASH) then
			if dmgInfo:GetInflictor().slash then
				org.slashwounds = org.slashwounds + 1
			else
				org.stabwounds = org.stabwounds + 1
			end
		end

		if dmgInfo:IsDamageType(DMG_CLUB+DMG_GENERIC) then
			org.bruises = org.bruises + 1
		end

		if dmgInfo:IsDamageType(DMG_BURN + DMG_BLAST) then
			org.burns = org.burns + 1
		end

		if dmgInfo:IsDamageType(DMG_BLAST) then
			org.explosionwounds = org.explosionwounds + 1
		end
	end
	--//

	local att = dmgInfo:GetAttacker()
	if true and outputHole and #outputHole > 0 and dmgInfo:IsDamageType(DMG_BULLET+DMG_BUCKSHOT) then
		local bullet = inf.bullet
		ent.bloodamt = ent.bloodamt or 0
		ent.bloodamt = ent.bloodamt + 1
		local exitPos, exitAng, exitBone = hg.organism.GetWoundAnchor(ent, outputHole[#outputHole], (-outputDir):Angle())
		local exitDirection = dir:GetNormalized()
		local exitBloodScale = math.Clamp(impact.energy / impact.initialEnergy, 0.2, 1)

		timer.Simple(0, function()
			if !IsValid(ent) then return end

			/*if IsValid(ent) then
				timer.Create("Blood_burst"..ent:EntIndex(),0.02,1,function()
					if IsValid(ent) and ent.bloodamt then
						net.Start("hg_bloodimpact")
						net.WriteVector(outputHole[#outputHole])
						net.WriteVector(-outputDir)
						net.WriteFloat(dmg)
						net.WriteInt(ent.bloodamt,8)
						net.Broadcast()
						ent.bloodamt = 0
					end
				end)
			end*/
			
			if bullet and true then
					local mul = math.Clamp(impact.energy / impact.initialEnergy, 0, 1)
				local newBullet = table.Copy(bullet)
				newBullet.Src = outputHole[#outputHole]
				newBullet.Dir = exitDirection
				newBullet.Force = newBullet.Force * mul
				newBullet.Damage = newBullet.Damage * mul
				newBullet.Num = 1
				newBullet.Attacker = att
				newBullet.Tracer = 0
				newBullet.TracerName = "nil"
				newBullet.IgnoreEntity = ent
					newBullet.Filter = {ent, ply and ply:InVehicle() and ply:GetVehicle() or nil}
					newBullet.TraceFilter = newBullet.Filter
					newBullet.Pos = newBullet.Src
					newBullet.Key = nil
					newBullet.Spread = vector_origin
				newBullet.penetrated = (newBullet.penetrated or 0) + 1
				newBullet.limit_ricochet = (newBullet.limit_ricochet or 0) + 1
				newBullet.Penetration = distance * impact.energyRetention
				local woundRetention = math.sqrt(math.max(mul, 0))
					newBullet.ImpactSpeed = math.max(newBullet.ImpactSpeed or newBullet.Speed or 0, 0) * woundRetention
					newBullet.Speed = newBullet.ImpactSpeed
					newBullet.Vel = exitDirection * newBullet.Speed * 52.5
					newBullet.StartLen = newBullet.Vel:Length()
				newBullet.KineticEnergy = math.max(newBullet.KineticEnergy or 0, 0) * mul
				newBullet.TemporaryCavity = math.max(newBullet.TemporaryCavity or 0, 0) * woundRetention
				newBullet.ExpansionRadius = math.max(newBullet.ExpansionRadius or 0, 0) * woundRetention
				newBullet.ExpansionChance = math.Clamp((newBullet.ExpansionChance or 0) * woundRetention, 0, 1)
				newBullet.WoundMultiplier = math.max((newBullet.WoundMultiplier or 1) * woundRetention, 0.35)
				newBullet.PainMultiplier = math.max((newBullet.PainMultiplier or 1) * woundRetention, 0.35)
					newBullet.DestructiveMultiplier = math.max((newBullet.DestructiveMultiplier or 1) * woundRetention, 0)
				inf:FireLuaBullets(newBullet, true)

				local tr = util.QuickTrace(outputHole[#outputHole], -outputDir:GetNormalized() * 10, ent)
				local effectdata1 = EffectData()
				effectdata1:SetOrigin(outputHole[#outputHole])
				effectdata1:SetStart(tr.HitPos)
				effectdata1:SetEntity(inf)
				effectdata1:SetMagnitude(2)
				util.Effect("eff_tracer", effectdata1)
			end

			do
				local effdata = EffectData()
				effdata:SetOrigin(outputHole[#outputHole])
				effdata:SetNormal(exitDirection)
				effdata:SetRadius(dmg / 10 * exitBloodScale)
				effdata:SetMagnitude(dmg / 10 * exitBloodScale)
				effdata:SetScale(1)
				hg.BloodImpactEffect(effdata)

				net.Start("hg_bloodimpact")
				net.WriteVector(outputHole[#outputHole])
				net.WriteVector(-outputDir:GetNormalized() * 0.3)
				net.WriteFloat(dmg * exitBloodScale * 1.5)
				net.WriteInt(math.Clamp(math.ceil(dmg / 90 * exitBloodScale) + 1, 2, 7), 8)
				if exitPos then
					net.WriteEntity(ent)
					net.WriteVector(exitPos)
					net.WriteAngle(exitAng)
					net.WriteString(exitBone)
				end
				net.SendPVS(outputHole[#outputHole])

				local exitPoint = outputHole[#outputHole]
				local paint = math.Clamp(dmg / 40 * exitBloodScale, 0.7, 1.4)
				hg.BloodDecal(exitPoint, exitPoint + exitDirection * 220, ent, 26 + 16 * paint)
				for _ = 1, math.random(1, math.ceil(paint * 2) + 1) do
					local spread = (exitDirection + VectorRand(-0.25, 0.25)):GetNormalized()
					hg.BloodDecal(exitPoint, exitPoint + spread * 200, ent, math.Rand(12, 18) * paint)
				end
			end

			--[[local ent = ents.Create("prop_physics")
			ent:SetModel("models/props_c17/lampShade001a.mdl")
			ent:SetPos(outputHole[#outputHole])
			ent:Spawn()
			ent:SetSolidFlags(FSOLID_NOT_SOLID)
			ent:GetPhysicsObject():EnableMotion(false)--]]
		end)

	end
	
	local bone, contactBoneName
	if dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT + DMG_SNIPER) and not meleeContact then
		bone, contactBoneName = getBulletContactBone(ent, tr, dmgPos)
	end
	if meleeContact and meleeContact.boneName then
		contactBoneName = meleeContact.boneName
		local contactBone = ent:LookupBone(meleeContact.boneName)
		local contactPhysBone = contactBone and ent:TranslateBoneToPhysBone(contactBone) or nil
		if contactPhysBone and contactPhysBone >= 0 then bone = contactPhysBone end
	end
	if bone == nil and meleeContact then bone = meleeContact.physicsBone end
	if bone == nil and tr.Entity == ent then bone = tr.PhysicsBone end
	if not bone and not dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT + DMG_SNIPER) then
		local dir = -(dmgPos - (ent:GetPos() + ent:OBBCenter())):GetNormalized()
		local tr = util.QuickTrace(dmgPos, dir * 100)
		bone = tr.PhysicsBone
	end

	-- if tracePoses then
	-- 	local mat = ent:GetBoneMatrix(ent:TranslatePhysBoneToBone(bone))

	-- 	table.insert(tracePoses,1,dmgPos - dir * 100)
	-- 	table.insert(tracePoses,1,dmgPos - dir * 200)

	-- 	local rf = RecipientFilter()
	-- 	if org.owner:IsPlayer() then rf:AddPlayer(org.owner) end
	-- 	if dmgInfo:GetAttacker():IsPlayer() then rf:AddPlayer(dmgInfo:GetAttacker()) end
		
	-- 	local name = dmgInfo:GetAttacker():IsPlayer() and dmgInfo:GetAttacker():Name() or dmgInfo:GetAttacker():GetClass()
	-- 	net.Start("tracePosesSend")
	-- 	net.WriteTable(tracePoses)
	-- 	net.WriteEntity(ent)
	-- 	net.WriteTable(hitBoxs)
	-- 	net.WriteFloat(pen)
	-- 	net.WriteFloat(size)
	-- 	net.WriteInt(ent:TranslatePhysBoneToBone(bone) or 0,32)
	-- 	net.WriteVector(mat:GetTranslation())
	-- 	net.WriteAngle(mat:GetAngles())
	-- 	net.WriteString(ent:GetModel())
	-- 	net.WriteMatrix(ent:GetBoneMatrix(0))
	-- 	net.WriteString(tostring(inf.PrintName or "Unknown"))
	-- 	net.WriteString(tostring(name))
	-- 	net.Send(rf)
	-- end
	
	local dirCool = meleeContact and isvector(meleeContact.normal) and meleeContact.normal:GetNormalized() or dmgInfo:GetDamageForce():GetNormalized()
	local len = math.abs(dmgInfo:GetDamageForce():Length())
	if meleeContact then
		tr.HitGroup = meleeContact.hitGroup or tr.HitGroup
		tr.HGHeadContact = meleeContact.head == true
	end

	local hitgroup, bonename = getDamageHitgroup(ent, bone, dmgPos, contactBoneName)
	if not bonetohitgroup[contactBoneName] and tr.HitGroup and tr.HitGroup ~= HITGROUP_GENERIC then
		hitgroup = tr.HitGroup
	end
	if tr.HGHeadContact then
		hitgroup = HITGROUP_HEAD
	end
	if meleeContact then hg.organism.BluntLimbImpact(org, bonename, dmgInfo, dmgPos, impact) end
	if meleeContact and hitgroup == HITGROUP_HEAD and hg.organism.aaneckhurts then
		hg.organism.aaneckhurts(org, attacker, meleeContact, dmg_before, impact.rawDamageType, dmgPos, dirCool)
	end
	--print(dmg_before, 1)
	--if ent:IsRagdoll() then
		if RagdollForceBoneMul[hitgroup] then len = len * RagdollForceBoneMul[hitgroup] end
		if dmgInfo:IsDamageType(DMG_BULLET) and RagdollDamageBoneMul[hitgroup] then
			dmgInfo:ScaleDamage(RagdollDamageBoneMul[hitgroup])
			dmg_before = dmg_before * RagdollDamageBoneMul[hitgroup]
			-- я даже не знаю, может это снова убрать? ^
			-- у нас это так давно было неправильно, что, наверное,
			-- все уже привыкли
		end
	--end

	if inputHole and inputHole[1] and #org.arterialwounds > arterialWoundCount and dmgInfo:IsDamageType(DMG_BULLET+DMG_BUCKSHOT+DMG_SLASH+DMG_CLUB+DMG_GENERIC) then
		local woundPos, woundAng, woundBone = hg.organism.GetWoundAnchor(ent, isvector(dmgPos) and dmgPos or inputHole[1], dir:Angle(), bone and ent:TranslatePhysBoneToBone(bone) or nil)
		local woundBoneID = woundPos and ent:LookupBone(woundBone)
		local woundMatrix = woundBoneID and woundBoneID >= 0 and ent:GetBoneMatrix(woundBoneID)
		if woundMatrix then
			local _, sprayAng = WorldToLocal(vector_origin, dir:Angle(), vector_origin, woundMatrix:GetAngles())
			for i = arterialWoundCount + 1, #org.arterialwounds do
				local wound = org.arterialwounds[i]
				wound[2], wound[3], wound[4], wound[6] = woundPos, woundAng, woundBone, sprayAng:Forward() * 100
			end
			hg.organism.MarkArterialWoundsNetDirty(org)
		end
	end

	if inputHole and #inputHole > 0 and dmgInfo:IsDamageType(DMG_BULLET+DMG_BUCKSHOT) then
		local entryHole = isvector(dmgPos) and dmgPos or inputHole[1]
		local entrySpray = math.max(entryBleedShare(org, impact, outputHole and outputHole[1] ~= nil), 0.15)
		local effdata = EffectData()
		effdata:SetOrigin(entryHole)
		effdata:SetRadius(dmg / 10 * entrySpray)
		effdata:SetMagnitude(dmg / 10 * entrySpray)
		effdata:SetScale(1)
		hg.BloodImpactEffect(effdata)

		if IsValid(ply) and ply:IsPlayer() and ply:Alive() then
			ply:ViewPunch(AngleRand(-3, 3))
		end

		ent.bloodamt2 = ent.bloodamt2 or 0
		ent.bloodamt2 = ent.bloodamt2 + 1
		local entryPos, entryAng, entryBone = hg.organism.GetWoundAnchor(ent, entryHole, dir:Angle(), bone and ent:TranslatePhysBoneToBone(bone) or nil)

		queueTimer(ent, "blood_input", 0.02, function()
			if not IsValid(ent) then return end
			net.Start("hg_bloodimpact")
			net.WriteVector(entryHole)
			net.WriteVector(dir / 2)
			net.WriteFloat(dmg * entrySpray)
			net.WriteInt(ent.bloodamt2, 8)
			if entryPos then
				net.WriteEntity(ent)
				net.WriteVector(entryPos)
				net.WriteAngle(entryAng)
				net.WriteString(entryBone)
			end
			net.SendPVS(entryHole)
			ent.bloodamt2 = 0
		end)

		local goreMul = 1 + (impact.expansionTrauma or 0) * 0.6 + math.max((impact.temporaryCavity or 0.5) - 0.5, 0) * 0.8 + math.max((impact.woundMultiplier or 1) - 1, 0) * 0.4
		local goreExit = outputHole and outputHole[1] and outputHole[#outputHole] or nil
		hg.GoreSpray(entryHole, dir, dmg / 30 * goreMul, false, goreExit)
	end

	--print(dmg_before, 2)
	local dmgBlood, dmgHurt, instaPain, immobilization = hg.organism.DamageTypeAffliction(dmg_before / 12, dmgInfo, ent, org)
	if impact.armorStopped then dmgBlood = 0 end
	if isBallistic and not impact.armorStopped then
		local fragmentMul = impact.fragmentationOccurred and 1.2 or 1
		dmgBlood = dmgBlood * impact.woundMultiplier * fragmentMul
		dmgHurt = dmgHurt * math.sqrt(impact.destructiveMultiplier)
		instaPain = instaPain * impact.painMultiplier
		if not (bullet and bullet.PainMultiplier ~= nil) then painMul = painMul * impact.painMultiplier end
		immobilization = immobilization * math.sqrt(impact.destructiveMultiplier)
	end

	local armMit = org.lastArmorMitigation or 1
	dmgBlood = dmgBlood * armMit
	dmgHurt = dmgHurt * armMit
	instaPain = instaPain * armMit
	immobilization = immobilization * armMit
	if not org.otrub and org.adrenalineAdd >= 0 then
		org.owner:AddTraumaAdrenaline(instaPain * 0.75 * (dmgInfo:IsDamageType(DMG_BLAST) and 4 or 1)
			* (dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT) and 4 or 1))
	end
	
	local hitbody = #inputHole > 0 or not dmgInfo:IsDamageType(DMG_BULLET+DMG_BUCKSHOT)
	
	--if hitbody then
	if not org.superfighter then
		dmgBlood = dmgBlood * 1.5
		local bleed_add = dmgBlood * bleedMul// / (RagdollDamageBoneMul[hitgroup] or 1)
		--org.bleed = org.bleed + bleed_add
		attacker.harm = (attacker.harm or 0) + bleed_add / 50
		local hurt_add = dmgHurt * 0.5 * hurtMul
		org.hurtadd = org.hurtadd + hurt_add
		local painadd = dmgHurt * painMul * 0.75 * (org.painresist or 1) * injuredPartPainMul(org, hitgroup)
		local instantPainMul = 0.2
		local instant_pain = (instantPainMul or 0) * painadd
		local slow_pain = (1 - (instantPainMul or 0)) * painadd
		
		local instant_pain = instantPainMul * painadd
		local slow_pain = (1 - instantPainMul) * painadd
		local painRegion = painRegionForHitgroup(hitgroup)
		if hg.organism.AddPain then hg.organism.AddPain(org, slow_pain, painRegion) else org.painadd = org.painadd + slow_pain end
		if dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT) then
			if hg.organism.AddInstantPain then hg.organism.AddInstantPain(org, instant_pain * 0.5, painRegion) else org.avgpain = math.min((org.avgpain or 0) + instant_pain * 0.5, 150) end
		end
		if meleeContact and dmgInfo:IsDamageType(DMG_CLUB + DMG_CRUSH) then
			hg.organism.AddTraumaticShock(org, meleeContact.trauma or dmg_before, IsValid(inf) and inf.TraumaShockMultiplier or nil)
		end
		org.shock = math.min(org.shock + instaPain * shockMul * 4.5 * K.instant_pain_shock_scale * math.Clamp(pen / 5,1,2) * hypoxiaShockMultiplier(org) * hg.organism.GetPainShockMul(org) / (1 + math.max(org.adrenaline or 0, 0) * 0.45), 70)
		hg.organism.AddImmobilization(org, immobilization * immobilizationMul)
		if dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT + DMG_SLASH + DMG_CLUB + DMG_CRUSH + DMG_BLAST + DMG_FALL + DMG_VEHICLE) then
			hg.organism.RollHitImmobilization(org, dmg_before, immobilizationMul * armMit)
		end
		if (hitbody or impact.armorStopped) and not (meleeContact and meleeContact.light) then
			local regionMit = hitgroup == HITGROUP_HEAD and (org.lastHeadArmorMitigation or 1) or armMit
			local throughDamage = impact.armorStopped and 0 or dmg_before * regionMit
			hg.organism.QueueHitShock(org, hitgroup, dmg_before, throughDamage, dmgInfo:GetDamageType())
		end
		org.lasthit = CurTime()
		hg.SendDamageFlash(org.owner, math.Clamp(dmg_before / 45, 0.12, 0.7), dmgInfo)
		
		local adrenalineMul = math.min(math.max(1 + org.adrenaline, 1), 1.2)
		local adrenaline = org.adrenaline
		local analgesiaMul = (org.analgesia * 4 + 1)
		local painkillerMul = (org.painkiller * 0.5 + 1)
	
		org.shock_turn = 10 * (!org.otrub and 1 or 0.1)
		local unbracedThreshold = org.shock_turn * 1.5 * analgesiaMul * painkillerMul
			* math.max(org.traumaResistanceMul or 1, 1) * (1 + math.Clamp(adrenaline, 0, 5) * 0.5)
		if meleeContact then unbracedThreshold = unbracedThreshold * 2.5 end
		local collapseThreshold = unbracedThreshold / (1 - hg.organism.AdrenalineBrace(org, hitgroup))
		if meleeContact and hg.organism.IsHitKnockdownImmune(org) then collapseThreshold = math.huge end

		local shrugsBodyMelee = meleeContact and (hitgroup ~= HITGROUP_HEAD or meleeContact.light)
			and not (org.isPly and IsValid(org.owner) and org.owner:HasTrait("pushover"))

		if shrugsBodyMelee then
			collapseThreshold = math.huge
		elseif org.shock > collapseThreshold then
			if hg.ChatLog and hg.ChatLog.FallCause then hg.ChatLog.FallCause(org.owner, "pain") end
			timer.Simple(0, function() hg.Fake(org.owner) end)
		elseif org.shock > unbracedThreshold then
			hg.organism.AnnounceBrace(org)
		end

		local ammoSettings = getDamageAmmoSettings(dmgInfo, bullet)
		if ammoSettings and ammoSettings.tranquilizer then
			org.tranquilizer = org.tranquilizer + dmgInfo:GetDamage()
		end

		if dmgInfo:IsDamageType(DMG_BULLET+DMG_BUCKSHOT+DMG_SLASH+DMG_BURN) then
			org.fearadd = org.fearadd + 0.3
			if IsValid(att) and att.organism and att.organism.fearadd then
				//att.organism.fearadd = att.organism.fearadd + 0.05
			end
		end

		org.fearadd = org.fearadd + hurt_add * 0.5

		if dmgInfo:IsDamageType(DMG_BURN) then
			local bigRand = math.Rand(0.0005,0.0008)
			local smallRand = math.Rand(0.0001,0.0002)
			//org.lungsL[2] = math.min(org.lungsL[2] + bigRand,1)
			//org.lungsR[2] = math.min(org.lungsR[2] + bigRand,1)
			org.lungsL[1] = math.min(org.lungsL[1] + bigRand, 1)
			org.lungsR[1] = math.min(org.lungsR[1] + bigRand, 1)
			hg.organism.input_list.liver(org, nil, smallRand, dmgInfo)
			hg.organism.input_list.gut(org, nil,smallRand, dmgInfo)
			hg.AddHarmToAttacker(dmgInfo, bigRand, "Burns harm")
			//org.trachea = math.min(org.trachea + smallRand, 1)
		end
	else
		local sfd = org.fakePlayer and ent or ply
		if not IsValid(sfd) then return true end
		if sfd:Health() <= 0 then
			sfd:Kill() 
			return true
		elseif sfd ~= ent then
			sfd:SetHealth(sfd:Health()-dmg_before * .15)
		end
	end
	--end
	
	if dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT + DMG_BLAST + DMG_SLASH) or (dmgInfo:IsDamageType(DMG_GENERIC + DMG_VEHICLE + DMG_FALL + DMG_CLUB + DMG_CRUSH)) then
		local hook_info = {
			bleed = dmgBlood,
			input_hole = inputHole,
			output_hole = outputHole,
			bone = bone,
			restricted = false,
		}
		
		hook_Run("PreHomigradDamageBulletBleedAdd", org.fakePlayer and ent or ply, org, dmgInfo, hitgroup, attacker.harm, hitBoxs, inputHole, hook_info)
		
		if(!hook_info.restricted)then
			hg.organism.AddWound(ent, tr, bone, dmgInfo, dmgPos, hook_info.bleed, inputHole, outputHole, impact)
		end
	end
	
	if ply or org.fakePlayer then
		hook_Run("HomigradDamage", org.fakePlayer and ent or ply, dmgInfo, hitgroup, ent, attacker.harm, hitBoxs, inputHole)
	end

	attacker.harm = 0

	if dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT + DMG_BLAST + DMG_SLASH + DMG_CLUB + DMG_GENERIC) then
		local force = dirCool * len
		--print("HIT")
		if ply then
			--if ply.lastFake then ply.lastFake = ply.lastFake - len end
			ply.HitBones = ply.HitBones or {}

			if hitgrouptobone[hitgroup] then
				for i,bon in ipairs(hitgrouptobone[hitgroup]) do
					if hitgroup == HITGROUP_STOMACH or hitgroup == HITGROUP_CHEST then dmg = dmg / 2 end
					ply.HitBones[bon] = CurTime() + dmg
				end
			end
			
			if not ent:IsRagdoll() then
				hg.AddForceRag(ply, bone, force * 0.5, 0.5)
			end

			local afr = ply.AddForceRag
			if not meleeContact and afr and afr[bone] and afr[bone][2] and afr[bone][2]:Length() > 4500 then
				if afr[bone][2]:Length() > 7000 then
					hg.StunPlayer(ply, 0.5)
					hg.LightStunPlayer(ply, 2)
				else
					hg.LightStunPlayer(ply, 2)
				end
			end
		end
		
		if ent:IsRagdoll() then
			hg.AddForceRag(ent, getGibbedHeadForcePhys(ent, bone) or 0, force, 0.25)
		end
	end

	local lend = math.max(0.1, (ent:GetPos() - dmgInfo:GetDamagePosition()):Length())
	local armorMit = hitgroup == HITGROUP_HEAD and (org.lastHeadArmorMitigation or 1) or (org.lastArmorMitigation or 1)
	local isBuckshot = dmgInfo:IsDamageType(DMG_BUCKSHOT)
	local noDismemberment = IsValid(inf) and inf.NoDismemberment
	local damageStack = (dmg_before * armorMit) / (dmgInfo:IsDamageType(DMG_BULLET) and RagdollDamageBoneMul[hitgroup] or 1)
	if IsValid(inf) and inf.NoGoreDamage then damageStack = 0 end
	if noDismemberment then damageStack = 0 end
	--print(damageStack, 3)
	if dmgInfo:IsDamageType(DMG_SLASH) and hitgrouptolimb[hitgroup] then
		damageStack = damageStack * K.slash_limb_gib_damage_mul
	elseif dmgInfo:IsDamageType(DMG_SLASH + DMG_CLUB + DMG_GENERIC) then
		damageStack = damageStack * K.melee_gib_damage_mul
	end
	if hitgroup == HITGROUP_HEAD and IsValid(inf) and inf.HeadGibDamageMul then damageStack = damageStack * inf.HeadGibDamageMul end
	if hitgroup == HITGROUP_HEAD and isRifleBullet then damageStack = damageStack * 1.5 end
	if hitgroup == HITGROUP_HEAD and dmgInfo:IsDamageType(DMG_SLASH) then damageStack = damageStack * 25 end
	local inflictorClass = IsValid(dmgInfo:GetInflictor()) and dmgInfo:GetInflictor():GetClass() or ""
	local grenadeBlastMul = string.find(inflictorClass, "ent_hg_grenade") and 1.8 or 1
	damageStack = damageStack * (dmgInfo:IsDamageType(DMG_BLAST) and K.blast_gib_damage_mul / lend * grenadeBlastMul or 1) * (!dmgInfo:IsDamageType(DMG_CLUB+DMG_SLASH+DMG_BULLET+DMG_BUCKSHOT+DMG_BLAST+DMG_SNIPER+DMG_GENERIC+DMG_CRUSH+DMG_FALL+DMG_VEHICLE) and 0 or 1) * (ent:IsNPC() and not isBallistic and 3 or 1)
	if impact.armorStopped then damageStack = 0 end
	if isBallistic then
		damageStack = damageStack * impact.destructiveMultiplier
		if hitgroup == HITGROUP_HEAD then
			damageStack = damageStack * K.ballistic_head_gib_damage_mul
		elseif hitgrouptolimb[hitgroup] then
			damageStack = damageStack * K.ballistic_limb_gib_damage_mul
		end
	end
	--damageStack = damageStack * (bullet and bullet.AmmoType and hg.ammotypeshuy[bullet.AmmoType] and hg.ammotypeshuy[bullet.AmmoType].BulletSettings and hg.ammotypeshuy[bullet.AmmoType].BulletSettings.Mass or 1) / 8
	local explosiveBlast = dmgInfo:IsDamageType(DMG_BLAST) and dmgInfo:GetAttacker():GetClass() ~= "npc_zombie"
	if explosiveBlast then
		if damageStack > 0 and hg.organism.ApplyBlastGore(ent, org, dmgInfo, dmg_before * armorMit, dirCool * len) then return true end
		damageStack = 0
	end
	local catastrophicImpact = dmgInfo:IsDamageType(DMG_CLUB+DMG_CRUSH+DMG_FALL+DMG_VEHICLE+DMG_GENERIC) and damageStack > 0 and dmg_before * armorMit >= K.full_body_blast_damage_threshold
	if not noDismemberment and hg.FullBodyExplode and not org.fullbodyexploded and ((dmgInfo:IsDamageType(DMG_BLAST) and (damageStack >= K.full_body_blast_gib_threshold or dmg_before >= K.full_body_blast_damage_threshold)) or catastrophicImpact) then
		return hg.FullBodyExplode(ent, dirCool * len, dmgInfo) or true
	end
	
	org.dmgstack = org.dmgstack or {}
	org.dmgstack[hitgroup] = org.dmgstack[hitgroup] or {}
	local bodyPartMaxHealth = K.body_part_health[hitgroup]
	local gibStack
	local headGoreStack
	if bodyPartMaxHealth then
		gibStack = DamageBodyPart(org, hitgroup, damageStack, bodyPartMaxHealth)
		if hitgroup == HITGROUP_HEAD then headGoreStack = AddGibDamageStack(org, hitgroup, damageStack) end
	else
		local mul = (org.dmgstack[hitgroup][3] or 0) + 1
		org.dmgstack[hitgroup][1] = ((org.dmgstack[hitgroup][2] and (ent.organism.dmgstack[hitgroup][2] + 0.05 * mul) > CurTime()) and ent.organism.dmgstack[hitgroup][1] * ((ent.organism.dmgstack[hitgroup][2] + 0.05 * mul) - CurTime()) / (0.05 * mul) or 0) + damageStack * mul
		org.dmgstack[hitgroup][2] = CurTime()
		org.dmgstack[hitgroup][3] = (org.dmgstack[hitgroup][3] or 0) + damageStack / 500
		gibStack = hitgroup == HITGROUP_HEAD and AddGibDamageStack(org, hitgroup, damageStack) or org.dmgstack[hitgroup][1]
	end
	org.dmgstack[hitgroup][1] = headGoreStack or gibStack
	if hitgroup == HITGROUP_HEAD and ent.headexploded and Gib_UpdateHeadGoreStage then Gib_UpdateHeadGoreStage(ent, headGoreStack or gibStack) end
	local hitgroup_max = bodyPartMaxHealth or 100
	if org.isPly or isBallistic then
		hitgroup_max = hitgroup == HITGROUP_HEAD and (isBuckshot and K.player_buckshot_head_gib_threshold or K.player_head_gib_threshold) or hitgrouptolimb[hitgroup] and K.player_limb_gib_threshold or hitgroup == HITGROUP_STOMACH and K.player_stomach_gib_threshold or hitgroup_max
	end
	if dmgInfo:IsDamageType(DMG_BLAST) and hitgrouptolimb[hitgroup] then hitgroup_max = K.player_blast_limb_gib_threshold end
	if hitgroup == HITGROUP_HEAD then hitgroup_max = hitgroup_max * headGibJawMul(org) end
	local instant = not explosiveBlast and (bodyPartMaxHealth and gibStack >= hitgroup_max or gibStack > hitgroup_max)
	--print(damageStack, org.dmgstack[hitgroup][1], org.dmgstack[hitgroup][3])
	local blast = dmgInfo:IsDamageType(DMG_BLAST)
	local slash = dmgInfo:IsDamageType(DMG_SLASH)
	if instant and not noDismemberment then impact.hitSoundLevel = 3 end
	if not noDismemberment and instant and hitgroup == HITGROUP_STOMACH and hg.AmputateTorso then
		hg.AmputateTorso(ent, dirCool * len, blast)
	end
	if not noDismemberment and instant and hitgroup == HITGROUP_STOMACH and not org.stomachgibbed and hg.AttachStomachGore then
		hg.AttachStomachGore(ent, dirCool * len)
	end
	if dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT + DMG_SNIPER)
		and not ent.headexploded and not ent.headExplodePending
		and shouldSquirtHeadshotBlood(org, impact, hitgroup, damageStack, outputHole) then
		local squirtDirection = getShotTravelDirection(dmgInfo, inputHole, outputHole, dmgPos, ent)
		local caliber = tonumber(bullet and bullet.Diameter) or tonumber(IsValid(inf) and inf.PenetrationSize) or 0
		sendHeadshotBloodSquirt(ent, ply, dmgPos, squirtDirection, outputHole, caliber > 0 and caliber <= 5.7, isFatalHeadshot(org))
		impact.hitSoundLevel = math.max(impact.hitSoundLevel or 0, isFatalHeadshot(org) and 3 or 2)
	elseif isBallistic and hitgroup ~= HITGROUP_HEAD and dmg_before * armorMit > 0
		and not ent.headexploded and rollTorsoBloodSquirt(org, impact, hitgroup) then
		impact.hitSoundLevel = math.max(impact.hitSoundLevel or 0, 2)
		sendTorsoBloodSquirt(ent, ply, bonename, dmgPos, getShotTravelDirection(dmgInfo, inputHole, outputHole, dmgPos, ent), outputHole)
	end
	local fullChargeHeadGib = meleeContact and meleeContact.fullCharge and IsValid(inf) and inf.FullChargeHeadExplode
	if not noDismemberment and (instant or fullChargeHeadGib) and hitgroup == HITGROUP_HEAD and not ent.headexploded and skullAllowsHeadGib(org) then
		hg.ExplodeHead(ent, headGoreStack or gibStack, slash, dirCool * len)
	end
	if ply and hitgroup == HITGROUP_HEAD and ply.RemoveHeadcrabFromTrauma
		and ply.organism and ply.organism.headcrabAttached and damageStack > 0 then
		local chanceCap = dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT + DMG_SNIPER) and 0.55 or 0.28
		local hitChance = math.Clamp(0.08 + damageStack / 180, 0.08, chanceCap)
		if math.Rand(0, 1) <= hitChance then ply:RemoveHeadcrabFromTrauma(math.Rand(0, 1) < 0.45) end
	end
	if not noDismemberment and instant and hitgroup ~= HITGROUP_HEAD
		and (hitgrouptolimb[hitgroup] or hg.amputeetable[bonename] or upperBoneLimbs[bonename]) then
		if blast then
			for _, limb in ipairs({"lleg", "rleg", "larm", "rarm"}) do
				if !org[limb.."amputated"] and math.random(5) < 200 / lend then hg.organism.AmputateLimb(org, limb, nil, dmgInfo) end
			end
			local upperLimb = upperBoneLimbs[bonename]
			local baseLimb = upperLimb and requestedLimbBase[upperLimb]
			if upperLimb and org[baseLimb.."amputated"] and !org[upperLimb.."amputated"] then
				hg.organism.AmputateLimb(org, upperLimb, nil, dmgInfo)
			end
		else
			local limbToAmputate = hg.organism.ResolveAmputationLimb(org, bonename, hitgroup)
			if limbToAmputate and !org[limbToAmputate.."amputated"] and limbSegmentsAllowAmputation(org, limbToAmputate) then hg.organism.AmputateLimb(org, limbToAmputate, nil, dmgInfo) end
		end
	end

	if not bodyPartMaxHealth then
		queueTimer(ent, "dmgstack_"..hitgroup, (!instant and 1 or 0), function()
			--if !IsValid(ply) then return end

			local rag = IsValid(ply) and (IsValid(ply:GetNWEntity("RagdollDeath", ply.FakeRagdoll)) and ply:GetNWEntity("RagdollDeath", ply.FakeRagdoll)) or ent:IsRagdoll() and ent or ent:IsNPC() and ent
			local org = rag and rag.organism or ent.organism

			timer.Simple(0.01, function()
				if !org then return end
				if !org.dmgstack then return end
				local hitgroupStack = org.dmgstack[hitgroup]
				if !hitgroupStack then return end
				if !hitgroupStack[1] then return end
				local should = hitgroupStack[1] > hitgroup_max

			local limbs = {
				"lleg",
				"rleg",
				"larm",
				"rarm",
				"lhand",
				"rhand",
				"llegup",
				"rlegup",
				"larmup",
				"rarmup",
			}

			if !IsValid(rag) then
				hitgroupStack[1] = nil
				hitgroupStack[2] = nil

				return
			end

			if IsValid(ply) and ply:Alive() and not (should and hitgroup == HITGROUP_HEAD) then
				hitgroupStack[1] = nil
				hitgroupStack[2] = nil

				return
			end

			should = hitgroupStack[1] > hitgroup_max
			--print(rag, should, hitgroup == HITGROUP_HEAD, bonename, hitgroup, HITGROUP_HEAD)
			if not noDismemberment and should and hitgroup == HITGROUP_HEAD and skullAllowsHeadGib(org) then
				hg.ExplodeHead(ent, hitgroupStack[1], slash, dirCool * len)

				hitgroupStack[1] = nil
				hitgroupStack[2] = nil
			end
			
			hitgroupStack[1] = nil
			hitgroupStack[2] = nil

			if IsValid(org.owner) then
				org.owner.fullsend = true
				hg.send_bareinfo(org)
			end
		end)
	end) end

	--[[if !org.llegamputated and dmgInfo:IsDamageType(DMG_BLAST) then
		hg.organism.AmputateLimb(org, "lleg")
	end

	if !org.rlegamputated and dmgInfo:IsDamageType(DMG_BLAST) then
		hg.organism.AmputateLimb(org, "rleg")
	end

	if !org.larmamputated and dmgInfo:IsDamageType(DMG_BLAST) then
		hg.organism.AmputateLimb(org, "larm")
	end

	if !org.rarmamputated and dmgInfo:IsDamageType(DMG_BLAST) then
		hg.organism.AmputateLimb(org, "rarm")
	end--]]

	if hg.TryArmTraumaDrop then hg.TryArmTraumaDrop(ply, dmgInfo, hitgroup, ent, dmg_before) end
	dmgInfo:ScaleDamage(hg.organism.CanTouchHealth(org) and (dmgInfo:IsDamageType(DMG_BURN) and 0.015 or 0.15) or 0)
	
	takeRagdollDamage(ent, dmgInfo)

	if org.isPly then
		hook.Run("Org Think Call", ply, org)
		
		if (not ply:Alive() or not org.alive) and (math.Round(ply:GetInfoNum("hg_deathfadeout", 1)) == 1) then// or org.otrub or hg.organism.paincheck(org) or (ply:Health() <= 0) then
			if org.skull == 1 then
				//ent:SetNWString("PlayerName", "Unidentifiable person")
			end
			
			ply:ScreenFade(0, color_black, 1, 1)
			ply:ConCommand("soundfade 100 99999")
		end
	end

	local brokenSkullHeadImpact = hitgroup == HITGROUP_HEAD and (skullOpenBeforeTrace or org.skull == 1)
		and not impact.armorStopped and not dmgInfo:IsDamageType(DMG_CRUSH + DMG_FALL)
	if brokenSkullHeadImpact then
		local effect = EffectData()
		effect:SetOrigin(dmgPos)
		effect:SetNormal(-dirCool:GetNormalized())
		effect:SetMagnitude(1)
		effect:SetScale(1)
		effect:SetRadius(4)
		hg.ForcedBloodImpactEffect(effect, true, true)
		impact.hitSoundLevel = math.max(impact.hitSoundLevel or 0, 2)
	end
	hg.organism.PlayHitSound(org, dmgInfo, impact, inf, meleeContact, dmgPos, arterialWoundCount, dmg_before, inputHole)
	if brokenSkullHeadImpact then
		net.Start("hg_bloodimpact")
		net.WriteVector(dmgPos)
		net.WriteVector(dirCool / 15)
		net.WriteFloat(math.max(dmg / 8, 1))
		net.WriteInt(-math.random(3, 5), 8)
		net.SendPVS(dmgPos)
	end
	
	if ply and !ply:GetNetVar("headcrab") and (ply.PlayerClassName != "Gordon" or ply.armors.head != "gordon_helmet") and ply.PlayerClassName ~= "headcrabzombie" then
		local class = dmgInfo:GetAttacker():GetClass()

		if dmgInfo:GetAttacker():IsNPC() and headcrabs[class] then
			local armors = ply:GetNetVar("Armor",{})
			local isHelm = armors["head"] and !hg.armor["head"][armors["head"]].nodrop
			local isMask = armors["face"] and !hg.armor["face"][armors["face"]].nodrop

			if isHelm or isMask then
				hg.DropArmorForce(ply, isHelm and armors["head"] or armors["face"])
				ply.ArmorCD = CurTime() + 5

				return
			end

			ply.PreZombClass = ply.PlayerClassName

			ply:AddHeadcrab(headcrabsmodels[class], class)
			
			dmgInfo:GetAttacker():Remove()
		end
	end
	
	return !ent:IsNPC()
end)

hook.Add("CanEquipArmor", "HeadcrabArmorCD", function(ply, armor_name)
	if IsValid(ply) and ((ply.ArmorCD or 0) > CurTime() or ply:GetNetVar("headcrab")) then
		return false
	end
end)

local paintable = {
	[HITGROUP_STOMACH] = function(ply,ent)
		local snd = (ply.painCD and CurTime() < ply.painCD + 10 ) and "vo/npc/"..(ThatPlyIsFemale(ply) and "female" or "male").."01/pain0"..math.random(1,9)..".wav" or "vo/npc/"..(ThatPlyIsFemale(ply) and "female" or "male").."01/mygut02.wav"
		ent:EmitSound(snd,75,ply.VoicePitch)
		ply.painCD = CurTime() + SoundDuration(snd)
		ply.lastPhr = snd
	end,
	[HITGROUP_CHEST] = function(ply,ent)
		local snd = "vo/npc/"..(ThatPlyIsFemale(ply) and "female" or "male").."01/pain0"..math.random(1,9)..".wav"
		ent:EmitSound(snd,75,ply.VoicePitch)
		ply.painCD = CurTime() + SoundDuration(snd)
		ply.lastPhr = snd
	end,
	[HITGROUP_LEFTARM] = function(ply,ent)
		local snd = (ply.painCD and CurTime() < ply.painCD + 10 ) and "vo/npc/"..(ThatPlyIsFemale(ply) and "female" or "male").."01/pain0"..math.random(1,9)..".wav" or "vo/npc/"..(ThatPlyIsFemale(ply) and "female" or "male").."01/myarm0"..math.random(1,2)..".wav"
		ent:EmitSound(snd,75,ply.VoicePitch)
		ply.painCD = CurTime() + SoundDuration(snd)
		ply.lastPhr = snd
	end,
	[HITGROUP_RIGHTARM] = function(ply,ent)
		local snd = (ply.painCD and CurTime() < ply.painCD + 10 ) and "vo/npc/"..(ThatPlyIsFemale(ply) and "female" or "male").."01/pain0"..math.random(1,9)..".wav" or "vo/npc/"..(ThatPlyIsFemale(ply) and "female" or "male").."01/myarm0"..math.random(1,2)..".wav"
		ent:EmitSound(snd,75,ply.VoicePitch)
		ply.painCD = CurTime() + SoundDuration(snd)
		ply.lastPhr = snd
	end,
	[HITGROUP_RIGHTLEG] = function(ply,ent)
		local snd = (ply.painCD and CurTime() < ply.painCD + 10 ) and "vo/npc/"..(ThatPlyIsFemale(ply) and "female" or "male").."01/pain0"..math.random(1,9)..".wav" or "vo/npc/"..(ThatPlyIsFemale(ply) and "female" or "male").."01/myleg0"..math.random(1,2)..".wav"
		ent:EmitSound(snd,75,ply.VoicePitch)
		ply.painCD = CurTime() + SoundDuration(snd)
		ply.lastPhr = snd
	end,
	[HITGROUP_LEFTLEG] = function(ply,ent)
		local snd = (ply.painCD and CurTime() < ply.painCD + 10 ) and "vo/npc/"..(ThatPlyIsFemale(ply) and "female" or "male").."01/pain0"..math.random(1,9)..".wav" or "vo/npc/"..(ThatPlyIsFemale(ply) and "female" or "male").."01/myleg0"..math.random(1,2)..".wav"
		ent:EmitSound(snd,75,ply.VoicePitch)
		ply.painCD = CurTime() + SoundDuration(snd)
		ply.lastPhr = snd
	end,
}

--[[hook.Add("HomigradDamage", "painsounds",function(ply, dmgInfo, hitgroup, ent) -- Пример использования HomigradDamage
	--ply.painCD = ply.painCD or 0
	--if paintable[hitgroup] and ply.painCD and ply.painCD < CurTime() and ply.organism and !ply.organism.otrub and ply:Alive() and !ply.organism.holdingbreath then 
	--	paintable[hitgroup](ply,ent)
	--end
end)--	]]

function hg.organism.DamageTypeAffliction(dmg, dmgInfo, ply, org)
	local dmgBlood, dmgHurt, instaPain, immobilization = dmg, dmg, dmg, 0
	
	if dmgInfo:IsDamageType(DMG_VEHICLE + DMG_SHOCK) then
		dmgBlood = (math.random(15) == 1) and dmg / 4 or 0
		dmgHurt = dmg * 1
		instaPain = dmg * 1
	end

	if dmgInfo:IsDamageType(DMG_CRUSH + DMG_FALL) then
		dmgBlood = 0
		dmgHurt = 0
		instaPain = 0
	end

	if dmgInfo:IsDamageType(DMG_GENERIC+DMG_SHOCK+DMG_CRUSH) then
		if dmgInfo:GetInflictor():GetClass() == "trigger_hurt" then
			hg.organism.input_list.brain(org, 1, dmg / 50, dmgInfo)
		end
	end

	if dmgInfo:IsDamageType(DMG_GENERIC+DMG_CLUB) then
		dmgBlood = (math.random(15) == 1) and dmg / 4 or 0
		dmgHurt = dmg * 10
		instaPain = dmg * 6
		immobilization = dmg * 5
	end
	
	if dmgInfo:IsDamageType(DMG_BURN) then
		dmgBlood = 0
		dmgHurt = dmg * 3
		instaPain = dmg * 3
	end

	if dmgInfo:IsDamageType(DMG_BULLET) then
		dmgBlood = dmg * 7
		dmgHurt = dmg * 5
		instaPain = dmg * 5
		immobilization = dmg * 5
	end
	
	if dmgInfo:IsDamageType(DMG_SLASH) then
		dmgBlood = dmg * 7
		dmgHurt = dmg * 7
		instaPain = dmg * 6
		immobilization = dmg * 6
	end
	
	if dmgInfo:IsDamageType(DMG_BUCKSHOT) then
		dmgBlood = dmg * 9
		dmgHurt = dmg * 7
		instaPain = dmg * 4
		immobilization = dmg * 5
	end

	if dmgInfo:IsDamageType(DMG_BLAST) then
		dmgBlood = dmg * 5
		dmgHurt = dmg * 4
		instaPain = dmg * 3

		local blastConc = math.Clamp(dmg * 0.6, 0.3, 4.0)
		hg.organism.module.concussion.AddConcussion(org, blastConc, math.Clamp(dmg * 4, 8, 90))
	end

	if dmgInfo:IsDamageType(DMG_VEHICLE) then
		local vehConc = math.Clamp(dmg * 0.4, 0.2, 2.5)
		hg.organism.module.concussion.AddConcussion(org, vehConc, math.Clamp(dmg * 3, 5, 45))
	end

	if dmgInfo:IsDamageType(DMG_FALL) and dmg >= 25 then
		local fallConc = math.Clamp((dmg - 25) * 0.12, 0.1, 2.0)
		hg.organism.module.concussion.AddConcussion(org, fallConc, math.Clamp(fallConc * 5, 5, 30))
	end
	
	if dmgInfo:IsDamageType(DMG_NERVEGAS) then
		if ply.armors.face == "mask2" or ply.PlayerClassName == "Combine" then
			dmgInfo:ScaleDamage(0)
			dmgBlood = 0
			dmgHurt = 0
			instaPain = 0
		else
			hg.organism.GasDamage(org, dmg, dmgInfo)
			dmgBlood = 0
			dmgHurt = dmg * 5
			instaPain = 0
		end
	end

	if dmgInfo:IsDamageType(DMG_ACID + DMG_POISON) then
		if not (ply.armors.face == "mask2" or ply.PlayerClassName == "Combine") then
			hg.organism.GasDamage(org, dmg, dmgInfo)
		end
		dmgBlood = dmg * 2
		dmgHurt = dmg * 5
		instaPain = dmg * 5
		immobilization = dmg * 5
	end

	if dmgInfo:IsDamageType(DMG_RADIATION) then
		dmg = dmg * 2
		hg.organism.RadDamage(org, dmg, dmgInfo)
	end

	local traumaResistance = math.max(org.traumaResistanceMul or 1, 1)
	return dmgBlood * 2, dmgHurt, instaPain / 20 / traumaResistance, immobilization / traumaResistance
end

local util_TraceLine = util.TraceLine
local endpos = Vector(0, 0, 0)
local dir, start
local filterEnt
local tr = {
	ignoreworld = true,
	mins = Vector(-3,-3,-3),
	maxs = Vector(3,3,3),
}
local util_TraceHull = util.TraceHull

local function GetTraceDamage(ent, start, dir)
	dir = -(-dir)
	dir:Normalize()
	dir:Mul(512)
	start = -(-start)
	tr.start = start
	endpos:Set(start)
	endpos:Add(dir) --вероятнее всего х3
	tr.endpos = endpos
	--tr.filter = ent --gunius
	local traceResult = util_TraceLine(tr)
	if not traceResult.Hit then
		endpos:Set(start)
		endpos:Sub(dir)
		traceResult = util_TraceHull(tr)
	end
	return traceResult
end

hg.GetTraceDamage = GetTraceDamage

--local Organism = hg.organism
local abs = math.abs
takeRagdollDamage = function(ent, dmgInfo)
	if not ent:IsRagdoll() then return end
	local ply = hg.RagdollOwner(ent)
	if not IsValid(ply) then return end
	if ply.organism and ply.organism.godmode then return end
	local traceResult = GetTraceDamage(ent, dmgInfo:GetDamagePosition(), dmgInfo:GetDamageForce())
	--я не ебу как

	if not IsValid(ply) or not ply:Alive() then return end

	if traceResult.Hit then
		local bone = traceResult.PhysicsBone
		local hitgroup
		local bonename = ent:GetBoneName(ent:TranslatePhysBoneToBone(bone))
		if bonetohitgroup[bonename] ~= nil then hitgroup = bonetohitgroup[bonename] end
		--if RagdollDamageBoneMul[hitgroup] then dmgInfo:ScaleDamage(RagdollDamageBoneMul[hitgroup]) end
		if RagdollForceBoneMul[hitgroup] then dmgInfo:SetDamageForce(dmgInfo:GetDamageForce() * RagdollForceBoneMul[hitgroup]) end
		
		local org = ply.organism
		if dmgInfo:GetInflictor():IsWeapon() and not dmgInfo:IsDamageType(DMG_CRUSH) then
			if hitgroup == HITGROUP_LEFTARM then
				if IsValid(ent.ConsLH) then
					ent.ConsLH:Remove()
					ent.ConsLH = nil
				end
			end

			if hitgroup == HITGROUP_RIGHTARM then
				if IsValid(ent.ConsRH) then
					ent.ConsRH:Remove()
					ent.ConsRH = nil
				end
			end
		end
	end
	
	//if not dmgInfo:IsDamageType(DMG_CRUSH) then
	//	ply:SetHealth(ply:Health() - dmgInfo:GetDamage())
	//	if ply:Health() <= 0 and ply:Alive() then timer.Simple(0,function() if ply:Alive() then ply:Kill() end end) end
	//end
end

hg.takeRagdollDamage = takeRagdollDamage

local bleedSurfaces = { -- https://developer.valvesoftware.com/wiki/Material_surface_properties
	["boulder"] = true,
	["gravel"] = true,
	["rock"] = true,
	["concrete"] = true,
	["chain"] = true,
	["chainlink"] = true,
	["metalgrate"] = true,
	["glass"] = true,
	["glassbottle"] = true,
	["pottery"] = true,
	["combine_Metal"] = true,
	["cavern_rock"] = true,
	["glassfloor"] = true,
	["asphalt"] = true,
	["clay"] = true,
	["brokenglass"] = true,
	["boncretegrit"] = true,
	["glass_breakable"] = true
}

local hg_safe_landing_legmul = 0.6
local hg_safe_landing_painmul = 0.7
local hg_safe_landing_minspeed = 350
local hg_safe_landing_maxspeed = 900
local physics_internal_bleed_min_damage = 1.1
local physics_internal_bleed_cooldown = 0.5

local function addPhysicsInternalBleed(ent, org, hitgroup, dmg)
	if hitgroup ~= HITGROUP_CHEST and hitgroup ~= HITGROUP_STOMACH then return end
	if dmg <= physics_internal_bleed_min_damage then return end

	local now = CurTime()
	if (ent.hgLastInternalBleedImpact or 0) > now then return end
	ent.hgLastInternalBleedImpact = now + physics_internal_bleed_cooldown

	local amount = math.min((dmg - physics_internal_bleed_min_damage) * 2, 3)
	org.internalBleed = math.min((org.internalBleed or 0) + amount, 10)
end

local function resolvePhysicsImpactLane(ent, hitgroup, bonename, data, relativeVelocity, normalSpeed)
	local velocityDirection = relativeVelocity:GetNormalized()
	local collisionNormal = isvector(data.HitNormal) and data.HitNormal:GetNormalized()

	if hitgroup == HITGROUP_HEAD then
		local headAxis = getHeadImpactAxis(ent)
		local axialLoad = headAxis and math.max(
			math.abs(headAxis:Dot(velocityDirection)),
			collisionNormal and math.abs(headAxis:Dot(collisionNormal)) or 0
		) or 0

		local neckLoadChance = math.Clamp((normalSpeed - 330) / 700, 0.05, 0.6) * axialLoad
		if normalSpeed >= 330 and (axialLoad >= 0.58 or (axialLoad >= 0.3 and math.Rand(0, 1) < neckLoadChance)) then
			return {name = "spine3", reserve = 1.05, scale = 4.6, axialLoad = axialLoad}
		end

		return {name = "skull", reserve = 0.8, scale = 4.5, axialLoad = axialLoad}
	end

	local limb = hitgrouptolimb[hitgroup]
	if limb then
		local axis = getBoneAxis(ent, bonename)
		local shearLoad = axis and (1 - math.abs(axis:Dot(velocityDirection))) or 0
		local lowerName = string.lower(bonename or "")
		local segment = (string.find(lowerName, "forearm", 1, true) or string.find(lowerName, "hand", 1, true) or string.find(lowerName, "calf", 1, true) or string.find(lowerName, "foot", 1, true) or string.find(lowerName, "toe", 1, true)) and "down" or "up"

		if shearLoad >= 0.62 and normalSpeed >= 360 then
			return {name = "dislocation", limb = limb, segment = segment, reserve = 0.4, scale = 1.25, shearLoad = shearLoad}
		end

		return {name = "limb", limb = limb, segment = segment, reserve = 0.55, scale = 2.5, shearLoad = shearLoad}
	end

	if hitgroup == HITGROUP_CHEST or hitgroup == HITGROUP_STOMACH then
		local physAng = IsValid(data.PhysObject) and data.PhysObject:GetAngles()
		local axialLoad = physAng and collisionNormal and math.abs(physAng:Forward():Dot(collisionNormal)) or 0
		if axialLoad >= 0.55 and normalSpeed >= 350 then
			return {name = hitgroup == HITGROUP_CHEST and "spine2" or "spine1", reserve = 0.9, scale = 4.5, axialLoad = axialLoad}
		end

		return {name = hitgroup == HITGROUP_CHEST and "chest" or "pelvis", reserve = 0.55, scale = 2.2, axialLoad = axialLoad}
	end

	return {name = "soft", reserve = 0.25, scale = 1}
end

local function applyPhysicsResidual(ent, org, hitgroup, residual, lane)
	if residual <= 0 then return end

	local painRegion = painRegionForHitgroup(hitgroup)
	if hg.organism.AddPain then hg.organism.AddPain(org, residual * 5, painRegion) else org.painadd = math.min((org.painadd or 0) + residual * 5, 150) end
	org.shock = math.min((org.shock or 0) + residual * 3.5, 95)

	if hitgroup == HITGROUP_CHEST or hitgroup == HITGROUP_STOMACH then
		addPhysicsInternalBleed(ent, org, hitgroup, residual)
	elseif lane == "skull" and (org.skull or 0) >= 0.7 and hg.organism.AddBrainHemorrhage then
		hg.organism.AddBrainHemorrhage(org, math.Clamp(residual * 0.025, 0.01, 0.12), math.Clamp(residual * 0.0008, 0.0002, 0.004))
	end
end

local softImpactSurfaces = {
	{"mattress", 0.25}, {"foam", 0.3}, {"cushion", 0.3}, {"pillow", 0.3}, {"hay", 0.4},
	{"cloth", 0.55}, {"fabric", 0.55}, {"flesh", 0.55}, {"watermelon", 0.6}, {"rubber", 0.6},
	{"cardboard", 0.55}, {"paper", 0.6}, {"foliage", 0.65}, {"slime", 0.6}, {"snow", 0.7},
	{"mud", 0.75}, {"sand", 0.8}, {"carpet", 0.85}, {"plastic_barrel", 0.8}, {"wood_box", 0.85},
	{"wood_crate", 0.85}, {"wood_lowdensity", 0.85}, {"dirt", 0.9}, {"grass", 0.9},
}

local softImpactModels = {
	{"mattress", 0.25}, {"cushion", 0.3}, {"pillow", 0.3}, {"beanbag", 0.3}, {"couch", 0.4},
	{"sofa", 0.4}, {"[/_]bed", 0.35}, {"armchair", 0.45}, {"hay", 0.4}, {"tire", 0.6},
}

local function softnessFromList(name, list)
	local mul = 1
	if not name or name == "" then return mul end
	name = string.lower(name)
	for i = 1, #list do
		if string.find(name, list[i][1]) then mul = math.min(mul, list[i][2]) end
	end
	return mul
end

local function totalPhysMass(ent)
	local mass = 0
	for i = 0, ent:GetPhysicsObjectCount() - 1 do
		local phys = ent:GetPhysicsObjectNum(i)
		if IsValid(phys) then mass = mass + phys:GetMass() end
	end
	return mass
end

function hg.GetImpactTransfer(hitEnt, hitPhys, surfaceProps, ourMass, hitPos, dir)
	local mul = softnessFromList(surfaceProps and util.GetSurfacePropName(surfaceProps), softImpactSurfaces)
	if not IsValid(hitEnt) or hitEnt:IsWorld() then return math.max(mul, 0.1) end

	mul = math.min(mul, softnessFromList(hitEnt:GetModel(), softImpactModels))
	if hitEnt:IsRagdoll() or hitEnt:IsPlayer() then mul = math.min(mul, 0.55) end

	if IsValid(hitPhys) and hitPhys:IsMotionEnabled() and not hitEnt:IsPlayer() then
		local otherMass = hitEnt:IsRagdoll() and totalPhysMass(hitEnt) or hitPhys:GetMass()
		local yield = otherMass / (otherMass + ourMass)
		local reach = hitEnt:IsRagdoll() and 24 or hitEnt:OBBMins():Distance(hitEnt:OBBMaxs()) * 0.5
		local backing = util.TraceLine({
			start = hitPhys:GetPos(),
			endpos = hitPhys:GetPos() + dir * (reach + 12),
			mask = MASK_SOLID_BRUSHONLY,
		})
		if backing.Hit then yield = 0.9 end
		mul = mul * math.min(yield, otherMass / 20, 1)
	end

	return math.max(mul, 0.1)
end

local fullCoverImpactHelmets = {helmet2 = true, helmet3 = true, helmet_riot = true, gordon_helmet = true, cmb_helmet = true, metrocop_helmet = true, protovisor = true}

local function velocityDamage(ent, data)
	local relativeVelocity = data.OurOldVelocity - data.TheirOldVelocity
	local speed = relativeVelocity:Length()
	if speed < 280 then return end
	if IsValid(data.HitEntity) and data.HitEntity.NoDismemberment then
		ent.NoDismembermentPhysics = CurTime() + 1
		return
	end
	local noDismemberment = (tonumber(ent.NoDismembermentPhysics) or 0) > CurTime()
	
	ent.hgLastTouched = ent.hgLastTouched or setmetatable({}, {__mode = "k"})
	local physTouches = ent.hgLastTouched[data.PhysObject]
	if not physTouches then
		physTouches = setmetatable({}, {__mode = "k"})
		ent.hgLastTouched[data.PhysObject] = physTouches
	end

	if physTouches[data.HitEntity] then
		if physTouches[data.HitEntity] + 0.5 > CurTime() then
			return
		end
	end

	physTouches[data.HitEntity] = CurTime()

	--print(data.HitObject:GetEntity():IsWorld())
	local impactTransfer = hg.GetImpactTransfer(data.HitObject:GetEntity(), data.HitObject, data.TheirSurfaceProps, math.Clamp(data.PhysObject:GetMass() * 3, 8, 60), data.HitPos, relativeVelocity:GetNormalized())
	speed = speed * impactTransfer
	local normalSpeed = math.abs(relativeVelocity:Dot(data.HitNormal)) * impactTransfer
	if (ent.hgRollSafeUntil or 0) > CurTime() and normalSpeed < K.ragdoll_roll_safe_speed
		and math.abs(data.HitNormal.z) > 0.5 and data.TheirOldVelocity:LengthSqr() < 10000 then return end
	local dmg = math.max(normalSpeed - 170, 0) / 900
	dmg = dmg ^ 1.28 * 0.95
	if !data.HitObject:GetEntity():IsWorld() && !data.HitObject:GetEntity():IsRagdoll() then
		//dmg = dmg * math.max(data.HitObject:GetMass()*(speed/50000),5)
	end
	
	if !ent.organism then return end
	if dmg * 20 < 0.1 then return end
	dmg = dmg * 2.25
	local rawPhysicsDamage = dmg * 20

	dmg = math.min(dmg, 5)

	local bone
	for i = 0, ent:GetPhysicsObjectCount() - 1 do
		local phys = ent:GetPhysicsObjectNum(i)
		if phys == data.PhysObject then
			bone = i
			break
		end
	end
	if bone and ent.gibRemove and ent.gibRemove[bone] then return end

	local dmgInfo = DamageInfo()
	dmgInfo:SetDamage(dmg * 20)
	dmgInfo:SetDamageForce(relativeVelocity)
	local surfaceType = util.GetSurfacePropName(data["TheirSurfaceProps"])
	--[[if surfaceType and surfaceType ~= nil and bleedSurfaces[surfaceType] then
		--print(surfaceType)
		--print(bleedSurfaces[surfaceType])
		dmgInfo:SetDamageType(DMG_SLASH)
	else]]
		dmgInfo:SetDamageType(DMG_CRUSH + DMG_FALL)
	--end
	local att = data.HitObject:GetEntity():GetPhysicsAttacker(15)
	att = IsValid(att) and att or ent:GetPhysicsAttacker(15)
	att = IsValid(att) and att or game.GetWorld()
	dmgInfo:SetAttacker(att)
	att.harm = dmgInfo:GetDamage() / 15
	-- 100 is kil
	
	local ply = hg.RagdollOwner(ent)
        if IsValid(ply) and ply.hgSprintCollisionDamageUntil and ply.hgSprintCollisionDamageUntil > CurTime() then
                dmg = dmg * (ply.hgSprintCollisionDamageMul or 0.08)
        end

	-- Crouching only softens moderate, mostly vertical impacts.
	local safeLanding = false
	local safeLegMul = hg_safe_landing_legmul
	local safePainMul = hg_safe_landing_painmul
	if normalSpeed >= hg_safe_landing_minspeed and normalSpeed <= hg_safe_landing_maxspeed
		and IsValid(ply) and ply:Alive() and ply:KeyDown(IN_DUCK) then
		safeLanding = true
	end

	local traceResult = GetTraceDamage(ent, data.HitPos, -relativeVelocity)
	
	if not bone or bone < 0 then
		bone = traceResult.PhysicsBone
	end

	if IsValid(att) and att:IsPlayer() and att.organism and att.organism.fear and att.organism.fear < 0 then
		att.organism.fear = 0
	end


	local hitgroup, bonename = getDamageHitgroup(ent, bone, data.HitPos)
	if traceResult.HitGroup == HITGROUP_HEAD or (hitgroup == HITGROUP_GENERIC and traceResult.HitGroup and traceResult.HitGroup ~= HITGROUP_GENERIC) then
		hitgroup = traceResult.HitGroup
	end
	local impactLimb = hitgrouptolimb[hitgroup]
	if impactLimb then
		local now = CurTime()
		local last = ent.hgLimbImpact
		if last and last.entity == data.HitEntity and last.time + 0.25 > now and last.limb ~= impactLimb
			and last.limb:sub(1, 1) ~= impactLimb:sub(1, 1) and last.limb:sub(2) ~= impactLimb:sub(2)
			and normalSpeed <= last.speed then
			return
		end
		if not last or last.entity ~= data.HitEntity or last.time + 0.25 <= now or normalSpeed > last.speed then
			ent.hgLimbImpact = {entity = data.HitEntity, limb = impactLimb, time = now, speed = normalSpeed}
		end
	end
	if (ent.hgStumbleActive or ent.hgStumbleFalling) and (hitgroup == HITGROUP_LEFTLEG or hitgroup == HITGROUP_RIGHTLEG)
		and isvector(data.HitNormal) and math.abs(data.HitNormal.z) > 0.45 then
		dmg = dmg * K.stumble_leg_impact_mul
		dmgInfo:ScaleDamage(K.stumble_leg_impact_mul)
	end
	ent.hgImpactCooldowns = ent.hgImpactCooldowns or {}
	local regionCooldown = ent.hgImpactCooldowns[hitgroup]
	if regionCooldown and regionCooldown.expires > CurTime()
		and normalSpeed < regionCooldown.speed * K.ragdoll_impact_cooldown_override_mul then
		return
	end
	ent.hgImpactCooldowns[hitgroup] = {expires = CurTime() + K.ragdoll_impact_cooldown, speed = normalSpeed}
	local headWeight = hitgroup == HITGROUP_HEAD and hg.GetHeadWeightLoad(ent, relativeVelocity:GetNormalized()) or 0
	if RagdollDamageBoneMul[hitgroup] then dmgInfo:ScaleDamage(RagdollDamageBoneMul[hitgroup]) end
	if hitgroup == HITGROUP_HEAD and hg.RagdollTotalMass then
		local bodyLoad = math.Clamp((hg.RagdollTotalMass(ent) / hg.RagdollTargetMass()) ^ 1.5, 0.5, 2.5)
		dmg = dmg * bodyLoad
		dmgInfo:ScaleDamage(bodyLoad)
	end
	if headWeight > 0 then
		local weightMul = 1 + K.head_weight_damage_bonus * headWeight
		dmg = dmg * weightMul
		dmgInfo:ScaleDamage(weightMul)
	end
	local accessoryDamage = dmgInfo:GetDamage()
	local collisionEnt = IsValid(data.HitObject) and data.HitObject:GetEntity() or nil
	local impactRadius = hg.Appearance and hg.Appearance.GetEntityImpactRadius and hg.Appearance.GetEntityImpactRadius(collisionEnt) or 0
	if hg.TryAbsorbEquipmentImpact and hg.TryAbsorbEquipmentImpact(ent, dmgInfo, data.HitPos, relativeVelocity, impactRadius) then
		dmg = dmg * (dmgInfo:GetDamage() / math.max(accessoryDamage, 0.01))
	end
	local equipmentImpact = hg.EquipmentImpact and hg.EquipmentImpact.ProcessedDamage[dmgInfo]
	if equipmentImpact and equipmentImpact.parried then return end

	local braceActive, braceBlocking = hg.GetFallBraceState and hg.GetFallBraceState(ply, ent)
	local groundImpact = relativeVelocity.z < -120 or (isvector(data.HitNormal) and data.HitNormal.z > 0.45)
	local armImpact = hitgroup == HITGROUP_LEFTARM or hitgroup == HITGROUP_RIGHTARM
	if braceActive and groundImpact and not armImpact and normalSpeed >= 320 and hg.GetFallBraceContactArms then
		local contactArms = hg.GetFallBraceContactArms(ent, data.HitPos, data.HitNormal)
		if #contactArms > 0 then
			local braceMul = math.Clamp(0.55 + math.Clamp((normalSpeed - 320) / 650, 0, 1) * 0.35, 0, 0.92)
			if braceBlocking then braceMul = math.min(braceMul + 0.08, 0.97) end
			local braceDamage = dmg * braceMul * (#contactArms / 2)
			local applied = hg.ApplyFallBraceDamage(ply, ent, dmgInfo, braceDamage, contactArms)
			if applied > 0 then
				dmg = math.max(dmg - braceDamage, 0)
				dmgInfo:SetDamage(dmg * 20)
			end
		end
	end
	local org = ent.organism
	org.NoDismembermentPhysics = math.max(tonumber(org.NoDismembermentPhysics) or 0, tonumber(ent.NoDismembermentPhysics) or 0)
	noDismemberment = noDismemberment or (tonumber(org.NoDismembermentPhysics) or 0) > CurTime()
	if org.godmode then return end
	local throwImpulse = (ent.hgThrowImpulseUntil or 0) > CurTime()
	local ragdollOwner = hg.RagdollOwner(ent)
	if not throwImpulse and IsValid(ragdollOwner) then
		throwImpulse = (ragdollOwner.hgThrowImpulseUntil or 0) > CurTime()
	end
	if not noDismemberment and not throwImpulse and (not ent.hgMeleeImpulseUntil or ent.hgMeleeImpulseUntil <= CurTime()) and hg.FullBodyExplode and not org.fullbodyexploded and (speed >= K.full_body_physics_speed_threshold or rawPhysicsDamage >= K.full_body_physics_damage_threshold) then
		if hg.FullBodyExplode(ent, data.OurOldVelocity - data.TheirOldVelocity, dmgInfo) then return end
	end

	local armorPlacement
	local armorImpactApplied = false
	local unarmoredImpactDamage = dmg
	local preArmorDamage = dmg
	local impactHelmet = org.owner.armors and fullCoverImpactHelmets[org.owner.armors.head] or false
	local equippedHelmet = org.owner.GetEquipmentBySlot and org.owner:GetEquipmentBySlot(ZC_ARMOR_SLOT_HEAD)
	local motorcycleHelmet = IsValid(equippedHelmet) and equippedHelmet.HitBoxSet == "new_helmet2"
	impactHelmet = impactHelmet or motorcycleHelmet
	if hitgroup == HITGROUP_CHEST or hitgroup == HITGROUP_STOMACH then
		armorPlacement = "torso"
	elseif hitgroup == HITGROUP_HEAD then
		armorPlacement = "head"
	end
	if armorPlacement and hg.GetArmorImpactMitigation then
		local armorDmgMul
		local damageBeforeArmor = dmgInfo:GetDamage()
		armorDmgMul, _, armorImpactApplied = hg.GetArmorImpactMitigation(org, armorPlacement, dmgInfo, damageBeforeArmor)
		dmg = dmg * armorDmgMul
		if org.simpleMode and armorImpactApplied and armorDmgMul < 1 and dmgInfo:GetDamage() >= damageBeforeArmor then
			dmgInfo:ScaleDamage(armorDmgMul)
		end
		if armorImpactApplied and armorDmgMul == 0 then unarmoredImpactDamage = dmg end
	end

	if (hitgroup == HITGROUP_LEFTARM and IsValid(ent.ConsLH)) or (hitgroup == HITGROUP_RIGHTARM and IsValid(ent.ConsRH))
		or ((hitgroup == HITGROUP_LEFTARM or hitgroup == HITGROUP_RIGHTARM) and IsValid(ply) and (ply:KeyDown(IN_FORWARD) or ply:KeyDown(IN_BACK))) then
		dmg = dmg * 0.1
	end


	org.fearadd = org.fearadd + dmg * 0.5 * (safeLanding and safePainMul or 1)

	if not org.superfighter then
		local legMul = safeLanding and safeLegMul or 1
		local lane = resolvePhysicsImpactLane(ent, hitgroup, bonename, data, relativeVelocity, normalSpeed)
		local structuralBudget = math.min(dmg, lane.reserve * math.Clamp(normalSpeed / 600, 0.8, 2.5))
		local residual = math.max(dmg - structuralBudget, 0)
		local physicsImpact = {
			source = "physics",
			lane = lane.name,
			residualEnergy = residual,
			headOutcomeHandled = true,
		}

		if lane.name == "dislocation" then
			local severity = structuralBudget * math.Clamp(normalSpeed / 500, 0.85, 2.2)
			if not hg.TryDislocateLimb or not hg.TryDislocateLimb(org, lane.limb, lane.segment, severity) then
				lane.name = "limb"
				lane.scale = 2.5
			end
		end

		if lane.name == "limb" then
			local limbDamage = structuralBudget * legMul
			local segmentSuffix = lane.segment == "down" and "down" or "up"
			if hitgroup == HITGROUP_LEFTLEG then hg.organism.input_list["lleg" .. segmentSuffix](org, bone, limbDamage * math.Rand(1, 2), dmgInfo) end
			if hitgroup == HITGROUP_RIGHTLEG then hg.organism.input_list["rleg" .. segmentSuffix](org, bone, limbDamage * math.Rand(1, 2), dmgInfo) end
			if hitgroup == HITGROUP_LEFTARM then hg.organism.input_list["larm" .. segmentSuffix](org, bone, limbDamage * math.Rand(1, 2), dmgInfo) end
			if hitgroup == HITGROUP_RIGHTARM then hg.organism.input_list["rarm" .. segmentSuffix](org, bone, limbDamage * math.Rand(1, 2), dmgInfo) end

			if hitgroup == HITGROUP_LEFTLEG or hitgroup == HITGROUP_RIGHTLEG then
				local axialLoad = 1 - (lane.shearLoad or 1)
				if axialLoad >= 0.5 and normalSpeed >= 400 then
					local transferred = residual * axialLoad
					hg.organism.input_list.pelvis(org, bone, transferred * 0.9 * legMul, dmgInfo)
					if normalSpeed >= 700 then
						hg.organism.input_list.spine1(org, bone, transferred * 0.25 * legMul, dmgInfo)
					end
					residual = residual - transferred
				end
			end
		elseif lane.name == "chest" then
			hg.organism.input_list.chest(org, bone, structuralBudget * lane.scale, dmgInfo)
		elseif lane.name == "pelvis" then
			hg.organism.input_list.pelvis(org, bone, structuralBudget * lane.scale, dmgInfo)
		elseif lane.name == "spine1" or lane.name == "spine2" then
			hg.organism.input_list[lane.name](org, bone, structuralBudget * lane.scale, dmgInfo)
		end

		if surfaceType and surfaceType ~= nil and bleedSurfaces[surfaceType] and (residual * 3 > 0.17) and math.random(2) == 2 then
			hg.organism.AddWoundManual(ent,residual*5,vector_origin,angle_zero,bonename or "ValveBiped.Bip01_Spine2",CurTime() + (residual * 250))
		end
		org.owner:AddNaturalAdrenaline( math.min( dmg * 0.5, 4) )

		if hitgroup == HITGROUP_HEAD then
			local hadhelmet = armorImpactApplied and not motorcycleHelmet or org.owner.armors and org.owner.armors["head"] ~= nil
			impactHelmet = impactHelmet and armorImpactApplied
			local headDamageMul = hadhelmet and 0.2 or 1
			local oldSkull = org.skull
			physicsImpact.brainEnergy = (structuralBudget + residual) * headDamageMul
			local neckWasBroken = (org.spine3 or 0) >= 1
			local neckImpact = math.Clamp((normalSpeed * (0.85 + 0.3 * headWeight) - K.neck_severity_light_speed) / K.neck_severity_range, 0, 1)
			org.neckImpact = neckImpact
			if lane.name == "spine3" then
				hg.organism.input_list.spine3(org, bone, structuralBudget * lane.scale * (hadhelmet and 0.65 or 1), dmgInfo)
			end

			local skullImpactScale = lane.name == "spine3" and 2.25 or lane.scale
			hg.organism.input_list.skull(org, bone, structuralBudget * skullImpactScale * headDamageMul * K.ragdoll_fall_skull_damage_mul, dmgInfo, nil, nil, nil, nil, physicsImpact)
			org.neckImpact = nil
			if neckWasBroken and neckImpact > 0.5 and (lane.name == "spine3" or headWeight > 0) and math.Rand(0, 1) < neckImpact then
				hg.organism.KillFatalBrainDamage(org, true)
			end
			if lane.name ~= "spine3" then
				if residual > 0.15 then
					hg.organism.input_list.jaw(org, bone, math.min(residual, 0.8) * headDamageMul * K.ragdoll_fall_jaw_damage_mul, dmgInfo)
				end
			end
			local headImpactSeverity = math.Clamp(math.max(impactHelmet and dmg or unarmoredImpactDamage, structuralBudget) * math.Clamp(normalSpeed / 600, 0.7, 2), 0, 3)
			local knockoutChance = math.Clamp((headImpactSeverity - 0.2) * 0.4, 0, 0.65)
			if hadhelmet then knockoutChance = knockoutChance * 0.2 end
			if headImpactSeverity > 0.15 and hg.organism.module.concussion then
				local concussionIntensity = math.Clamp(headImpactSeverity * (impactHelmet and 1.45 or hadhelmet and 2.2 or 1.45), 0.25, hadhelmet and 3.6 or 4.5)
				hg.organism.module.concussion.AddConcussion(org, concussionIntensity, math.Clamp(10 + concussionIntensity * 18, 12, 75))
			end
			if headImpactSeverity > 0.15 and math.Rand(0, 1) < knockoutChance then
				org.needotrub = true
				org.shock = org.shock + 10
				org.consciousness = math.min(org.consciousness, K.head_otrub_consciousness_cap)
			else
				local consciousnessLoss = headImpactSeverity * (hadhelmet and 0.04 or 0.12)
				org.consciousness = math.max((org.consciousness or 1) - consciousnessLoss, hadhelmet and 0.5 or 0.3)
			end

			local skullBroke = oldSkull < 1 and org.skull == 1
			if skullBroke or (oldSkull >= 1 and normalSpeed >= 500 and (org.lastSkullImpactBurst or 0) < CurTime()) then
				org.lastSkullImpactBurst = CurTime() + 0.25
				local skullImpactPos = getHeadImpactPos(ent, data.HitPos)
				local impactDir = (data.OurOldVelocity - data.TheirOldVelocity):GetNormalized()
				for _ = 1, skullBroke and 4 or 1 do
					net.Start("hg_bloodimpact")
					net.WriteVector(skullImpactPos)
					net.WriteVector((impactDir + VectorRand(-0.6, 0.6)):GetNormalized() * math.Rand(0.15, 0.35))
					net.WriteFloat(math.max(dmg * K.ragdoll_fall_skull_break_blood_mul, 4))
					net.WriteInt(skullBroke and -math.random(4, 6) or math.random(2, 4), 8)
					net.SendPVS(skullImpactPos)
				end
				if hg.organism.BoneBloodDecals and (skullBroke or normalSpeed >= 700) then
					hg.organism.BoneBloodDecals(skullImpactPos, impactDir, skullBroke and math.random(4, 7) or math.random(1, 3), ent)
				end
			end

			if not noDismemberment and !ent.headexploded and lane.name == "skull" and skullAllowsHeadGib(org) and structuralBudget * headDamageMul > K.player_fall_head_gib_threshold * headGibJawMul(org) then
				hg.ExplodeHead(ent, structuralBudget * 30, false, data.OurOldVelocity - data.TheirOldVelocity)
			end
		end
		applyPhysicsResidual(ent, org, hitgroup, residual, lane.name)
	else
		local sfd = org.fakePlayer and ent or ply
		if not IsValid(sfd) then return end
		if sfd:Health() > 0 then
			sfd:SetHealth(sfd:Health()-dmg * 1)
		else
			sfd:Kill() 
			return
		end
	end

	if hg.TryArmTraumaDrop then hg.TryArmTraumaDrop(ply, dmgInfo, hitgroup, ent) end
	hg.organism.QueueHitShock(org, hitgroup, preArmorDamage * 20, dmg * 20, dmgInfo:GetDamageType())
	hook_Run("HomigradDamage", ent, dmgInfo, hitgroup, ent, att.harm, {}, {})
	
	if org.isPly and ply then
		hook.Run("Org Think Call", ply, org)
		
		if (not ply:Alive() or not org.alive) and (math.Round(ply:GetInfoNum("hg_deathfadeout", 1)) == 1) then// or org.otrub or hg.organism.paincheck(org) or (ply:Health() <= 0) then
			if org.skull == 1 then
				//ent:SetNWString("PlayerName", "Unidentifiable person")
			end
			
			ply:ScreenFade(0, color_black, 1, 1)
			ply:ConCommand("soundfade 100 99999")
		end
	end

	queueTimer(ent, "send_info_velocity", 0.05, function()
		if !IsValid(ent) or !IsValid(org.owner) then return end

		org.owner.fullsend = true
		hg.send_bareinfo(org)

		if IsValid(ply) and ply.Alive and ply:Alive() then
			hg.send_organism(org, ply)
		end
	end)

	att.harm = 0

	local dmghuy = dmg * 20 * (safeLanding and safePainMul or 1) * (org.painresist or 1)

	if not org.superfighter then
		local painRegion = painRegionForHitgroup(hitgroup)
		if hg.organism.AddPain then hg.organism.AddPain(org, dmghuy, painRegion) else org.painadd = org.painadd + dmghuy end
		org.shock = org.shock + dmghuy
	else
		dmghuy = dmghuy * 0.5
	end

	//if dmghuy >= 1 then
	//	ply:SetHealth(ply:Health() - dmghuy)
	//	if ply:Health() <= 0 and ply:Alive() then ply:Kill() end
	//end
end

function hg.BreakNeck(ent, recipient, soundEnt, deathChance)
	if !IsValid(ent) then return end
	local org = ent.organism
	if not org then return end

	org.spine3 = 1
	org.cervicalParalysis = true
	org.paralyzed = true
	org.heartbeat = math.min(tonumber(org.heartbeat) or 70, 45)
	org.cervicalRespiratoryArrest = false
	org.respiratoryArrest = false
	if hg.organism.RollSpinalCordFailure then hg.organism.RollSpinalCordFailure(org, "spine3") end
	if (org.spine3AcutePainUntil or 0) <= CurTime() then
		org.spine3AcutePainUntil = CurTime() + 1.5
		org.spine3AcutePain = 95
		if hg.organism.AddPain then hg.organism.AddPain(org, 95, "spine3acute") else org.painadd = math.min((org.painadd or 0) + 95, 150) end
		if hg.QueuePainScream then hg.QueuePainScream(org.owner) end
	end
	if hg.fakeBoneFlop then
		hg.fakeBoneFlop.FlagBone(org, "ValveBiped.Bip01_Spine3", true)
		hg.fakeBoneFlop.FlagBone(org, "ValveBiped.Bip01_Head1", true)
	end

	local ply = ent:IsRagdoll() and hg.RagdollOwner(ent) or ent
	if IsValid(ply) and ply:Alive() and not org.cervicalArrestAnnounced then
		org.cervicalArrestAnnounced = true
		ply:Notify("I CAN'T MOVE...", true, "cervical_respiratory_arrest", 0, nil, Color(255, 95, 95))
	end

	soundEnt = IsValid(soundEnt) and soundEnt or ent
	local filter
	if IsValid(recipient) and recipient:IsPlayer() then
		filter = RecipientFilter()
		filter:AddPAS(soundEnt:GetPos())
		filter:AddPlayer(recipient)
	end
	soundEnt:EmitSound("neck_snap_01.wav", 60, 100, 1, CHAN_AUTO, 0, 0, filter)
	local target = ent
	
	timer.Simple(0.1, function()
		if !IsValid(target) then return end
		local ent = target:IsRagdoll() and target or (IsValid(target.FakeRagdoll) and target.FakeRagdoll) or target:GetNWEntity("RagdollDeath")

		if IsValid(ent) and hg.fakeBoneFlop then
			hg.fakeBoneFlop.ScheduleApply(ent, "ValveBiped.Bip01_Spine3", org)
			hg.fakeBoneFlop.ScheduleApply(ent, "ValveBiped.Bip01_Head1", org)
		end
	end)

	if deathChance and math.Rand(0, 1) < deathChance and hg.organism.KillFatalBrainDamage then
		hg.organism.KillFatalBrainDamage(org, true)
	end
end

hook.Add("OnAmputateLimb", "amputate_cuffs", function(org, ent, limb)
	if (limb == "larm" or limb == "rarm" or limb == "larmup" or limb == "rarmup") and (org.handcuffed and ent:GetNetVar("handcuffed", false)) then
		if ent.handcuffs then
			if IsValid(ent.handcuffs[1]) then ent.handcuffs[1]:Remove() end
			if IsValid(ent.handcuffs[2]) then ent.handcuffs[2]:Remove() end
			ent.handcuffed = false
		end

		local ply = hg.RagdollOwner(ent)
		org.handcuffed = false
		ent:SetNetVar("handcuffed", false)
		if ply then ply:SetNetVar("handcuffed", false) end

		local cuffs = ents_Create("weapon_handcuffs")
		cuffs:SetPos(ent:GetPos())
		cuffs.IsSpawned = true
		cuffs.init = true
		cuffs:Spawn()
	end
end)

hook.Add("OnAmputateLimb", "amputate_flashlight", function(org, ent, limb)
	local inv = ent:GetNetVar("Inventory", {})
	if (limb == "larm" or limb == "larmup") and inv["Weapons"] and inv["Weapons"]["hg_flashlight"] and ent:GetNetVar("flashlight", false) then
		local flashlight = ents.Create("hg_flashlight")
		flashlight:SetPos(ent:EyePos())
		flashlight:SetAngles(ent:EyeAngles())
		flashlight:Spawn()
		flashlight:SetNetVar("enabled", ent:GetNetVar("flashlight",false))
		local phys = ent:GetPhysicsObject()
		if IsValid(phys) then
			phys:ApplyForceCenter(ent:GetAimVector() * 150 * phys:GetMass())
		end
		ent:SetNetVar("flashlight",false)
		inv["Weapons"]["hg_flashlight"] = nil
		ent:SetNetVar("Inventory", inv)
	end
end)

hg.velocityDamage = velocityDamage

hook.Add("Ragdoll Collide", "organism", function(ragdoll, data)
	if ragdoll == data.HitEntity then return end
	if not ragdoll:IsRagdoll() then return end
	if data.HitEntity:IsPlayerHolding() then return end
	velocityDamage(ragdoll, data)
	--if data.Speed < 250 then return end
	--if data.HitEntity:IsPlayer() then hg.Fake(data.HitEntity) end
end)

hook.Add("Player Spawn", "huyhuyhuy22", function(ply)
	if OverrideSpawn then return end

	--local wnds = table.Copy(ply.wounds)
	--local artwnds = table.Copy(ply.arterialwounds)
	ply.HitBones = {}
	ply.AddForceRag = {}

	ply.wounds = nil
	ply.arterialwounds = nil

	ply.wounds = {}
	ply.arterialwounds = {}

	timer.Simple(0, function()
		if !IsValid(ply) or !ply.organism then return end
		ply.organism.gibhealth = nil
		ply.organism.gibdmgstack = nil
		ply.organism.stomachgibbed = false
		ply.organism.fullbodyexploded = false
		ply.fullbodyexploded = nil
		ply.organism.lastGibHitGroup = nil
		ply.organism.lastGibHitTime = nil
		ply.headExplodePending = nil
	end)
end)

hook.Add("Player Getup", "huyhhgss", function(ply)
	if ply.callback_physics then ply:RemoveCallback("PhysicsCollide",ply.callback_physics) ply.callback_physics = nil end
	
	ply.callback_physics = ply:AddCallback("PhysicsCollide",function(ply,data)
		if data.HitEntity:IsPlayerHolding() then return end
		if ply:GetGroundEntity() == data.HitEntity then return end
		if data.TheirOldVelocity:Length() < 50 then return end
		--if data.DeltaTime < 0.25 then return end
		local vel = data.TheirOldVelocity
		
		local needed = (data.HitEntity:IsRagdoll() and 200 or 4000)
		local force = vel:Length() * (data.HitObject:GetEntity():GetPhysicsObject():GetMass() / 24)
		if (force) > needed then 
			if ply:IsBerserk() then -- unstoppable
				return
			end
			local ent = data.HitObject:GetEntity()
			if ent:IsRagdoll() and hg.RagdollOwner(ent) then
				local attacker = hg.RagdollOwner(ent)
				hook.Run("ZC_SomeoneGetFallBy",attacker,ply)
				--attacker.Guilt = attacker.Guilt or 0
				--attacker.Guilt = attacker.Guilt < 4 and 5 or attacker.Guilt 
				--print(attacker.Guilt)
			end
			timer.Simple(0, function()
				hg.LightStunPlayer(ply,math.min(force / needed,4)) 
			end)
		end
	end)
end)

--local PLAYER = FindMetaTable("PLAYER")
--function PLAYER:ApplyPain(number)
	--self.organism.painadd = self.organism.painadd + number
--end

function hg.VehicleHitFunc(ent, tr, bullet, details)
	local maxdmg = 0
	local penetration = true
	local bulletPenetration = bullet and bullet.Penetration or 0

	for i, detail in pairs(details) do
		local lpos, lang, mins, maxs = detail.lpos, detail.lang, detail.mins, detail.maxs

		if detail.boxcalc then
			lpos, lang, mins, maxs = detail.boxcalc(ent)
		end
		
		if !lpos then continue end

		local pos, ang = LocalToWorld(lpos, lang, ent:GetPos(), ent:GetAngles())

		local hitpos, hitnormal, frac = util.IntersectRayWithOBB(tr.HitPos, tr.Normal * 1000, pos, ang, mins, maxs)
		
		debugoverlay.BoxAngles(pos, mins, maxs, ang, 1, color_white)
		debugoverlay.Line(tr.HitPos, tr.HitPos + tr.Normal * 1000, 1, color_white, true)
		
		if hitpos then
			maxdmg = math.max(maxdmg, detail.dmgmul)
			penetration = penetration and detail.penetration < bulletPenetration

			-- maybe some other effects
		end
	end
	
	return penetration, maxdmg
end

local defaultEngineMins = Vector(-25, -35, -8)
local defaultEngineMaxs = Vector(35, 35, 35)
local defaultEngineOffset = Vector(65, 0, 0)
hg.vehicledetails = {
	["prop_vehicle_prisoner_pod"] = {},
	["default"] = {
		{
			name = "engine",
			dmgmul = 1, -- how much to damage the vehicle
			penetration = 20, -- will be penetrated with calibers higher than this (damage will still apply)
			boxcalc = function(ent)
				-- we need to calculate the approximate position of the engine
				-- it is usually between 2 front wheels, so let's search for them

				local engineoffset = lpos
				if ent.IsGlideVehicle then
					if ent.wheelCount >= 2 then
						local w1 = ent.wheels[1]
						local w2 = ent.wheels[2]

						local middle = (w2:GetPos() - w1:GetPos()) * 0.5 + w1:GetPos()

						local lpos, _ = WorldToLocal(middle, angle_zero, ent:GetPos(), ent:GetAngles())
					
						engineoffset = lpos
					end
				end

				-- not a glide vehicle, skip to defaults
				return engineoffset, angZero, defaultEngineMins, defaultEngineMaxs
			end
		},
	},
	["gtav_infernus"] = {
		{
			name = "engine",
			dmgmul = 1,
			penetration = 20,
			lpos = Vector(-65, 0, 5),
			lang = Angle(0, 0, 0),
			mins = Vector(-25, -35, -12),
			maxs = Vector(35, 35, 10)
		},
	},
	["gtav_dukes"] = {
		{
			name = "engine",
			dmgmul = 1,
			penetration = 20,
			lpos = Vector(65, 0, 0),
			lang = Angle(0, 0, 0),
			mins = Vector(-25, -35, -12),
			maxs = Vector(35, 35, 10)
		},
	},
}

hook.Add("Think", "jajaja", function()
	if hg_developer:GetBool() then
		for i, ent in pairs(ents.GetAll()) do
			if !ent:IsVehicle() then continue end
			
			local details = hg.GetVehicleDetails(ent)

			if details then
				for i, detail in pairs(details) do
					local lpos, lang, mins, maxs = detail.lpos, detail.lang, detail.mins, detail.maxs
					
					if detail.boxcalc then
						lpos, lang, mins, maxs = detail.boxcalc(ent)
					end

					if !lpos then continue end

					local pos, ang = LocalToWorld(lpos, lang, ent:GetPos(), ent:GetAngles())
										
					debugoverlay.BoxAngles(pos, mins, maxs, ang, 0.1, color_white)
				end
			end
		end
	end
end)

function hg.GetVehicleDetails(ent)
	return hg.vehicledetails[ent:GetClass()] or hg.vehicledetails["default"]
end

function hg.VehiclePenetration(ent, tr, bullet)
	local details = hg.GetVehicleDetails(ent)
	
	return hg.VehicleHitFunc(ent, tr, bullet, details)
end
