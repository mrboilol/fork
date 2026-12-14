-- Ragdoll High-Speed Impact Damage System
-- Handles damage when ragdoll striking bones hit players/ragdolls at high speeds

if not SERVER then return end

-- Configuration
local LEG_SHOVE_SPEED_THRESHOLD = 100
local DROP_KICK_SPEED_THRESHOLD = 360
local TACKLE_SPEED_THRESHOLD = 160
local KICK_DAMAGE_COOLDOWN = 0.5 -- Cooldown between kick damage hits (seconds)
local DROP_KICK_STAMINA_COST = 38
local FAKE_KICK_SPEED_DAMAGE_START = 110
local FAKE_KICK_SPEED_DAMAGE_PER_UNIT = 0.06
local FAKE_KICK_SPEED_DAMAGE_MAX = 4

-- Hit tracking to prevent damage multiplication
local kickHitTracker = {}

-- Bones that can deal collision damage during kicks, tackles, and flailing hits.
local KICK_BONES = {
    ["ValveBiped.Bip01_L_UpperArm"] = true,
    ["ValveBiped.Bip01_R_UpperArm"] = true,
    ["ValveBiped.Bip01_L_Forearm"] = true,
    ["ValveBiped.Bip01_R_Forearm"] = true,
    ["ValveBiped.Bip01_L_Hand"] = true,
    ["ValveBiped.Bip01_R_Hand"] = true,
    ["ValveBiped.Bip01_L_Calf"] = true,
    ["ValveBiped.Bip01_R_Calf"] = true,
    ["ValveBiped.Bip01_L_Foot"] = true,
    ["ValveBiped.Bip01_R_Foot"] = true,
    ["ValveBiped.Bip01_L_Thigh"] = true, -- Added missing thigh bones
    ["ValveBiped.Bip01_R_Thigh"] = true, -- Added missing thigh bones
    ["ValveBiped.Bip01_Head1"] = true,
    ["ValveBiped.Bip01_Pelvis"] = true,
    ["ValveBiped.Bip01_Spine"] = true,
    ["ValveBiped.Bip01_Spine1"] = true,
    ["ValveBiped.Bip01_Spine2"] = true,
}

local LEG_BONES = {
    ["ValveBiped.Bip01_L_Thigh"] = true,
    ["ValveBiped.Bip01_L_Calf"] = true,
    ["ValveBiped.Bip01_L_Foot"] = true,
    ["ValveBiped.Bip01_R_Thigh"] = true,
    ["ValveBiped.Bip01_R_Calf"] = true,
    ["ValveBiped.Bip01_R_Foot"] = true,
}

local BONE_HITGROUPS = {
    ["ValveBiped.Bip01_L_UpperArm"] = HITGROUP_LEFTARM,
    ["ValveBiped.Bip01_L_Forearm"] = HITGROUP_LEFTARM,
    ["ValveBiped.Bip01_L_Hand"] = HITGROUP_LEFTARM,
    ["ValveBiped.Bip01_R_UpperArm"] = HITGROUP_RIGHTARM,
    ["ValveBiped.Bip01_R_Forearm"] = HITGROUP_RIGHTARM,
    ["ValveBiped.Bip01_R_Hand"] = HITGROUP_RIGHTARM,
    ["ValveBiped.Bip01_L_Thigh"] = HITGROUP_LEFTLEG,
    ["ValveBiped.Bip01_L_Calf"] = HITGROUP_LEFTLEG,
    ["ValveBiped.Bip01_L_Foot"] = HITGROUP_LEFTLEG,
    ["ValveBiped.Bip01_R_Thigh"] = HITGROUP_RIGHTLEG,
    ["ValveBiped.Bip01_R_Calf"] = HITGROUP_RIGHTLEG,
    ["ValveBiped.Bip01_R_Foot"] = HITGROUP_RIGHTLEG,
    ["ValveBiped.Bip01_Head1"] = HITGROUP_HEAD,
    ["ValveBiped.Bip01_Pelvis"] = HITGROUP_STOMACH,
    ["ValveBiped.Bip01_Spine"] = HITGROUP_CHEST,
    ["ValveBiped.Bip01_Spine1"] = HITGROUP_CHEST,
    ["ValveBiped.Bip01_Spine2"] = HITGROUP_CHEST,
}

-- Sound effects for different impact types
local KICK_SOUNDS = {
    flesh = "physics/flesh/flesh_impact_hard1.wav",
    body = "physics/body/body_medium_impact_hard1.wav",
    generic = "physics/concrete/concrete_impact_hard3.wav",
}

-- Get the bone name from physics bone number
local function GetBoneNameFromPhysBone(ragdoll, physBone)
    local bone = ragdoll:TranslatePhysBoneToBone(physBone)
    if bone < 0 then return nil end
    return ragdoll:GetBoneName(bone)
end

-- Door collisions happen before the ordinary damage path, so identify a real
-- leg-first airborne hit here instead of treating every ragdoll impact alike.
local function IsRagdollDropkick(ragdoll, data)
    if data.OurOldVelocity:Length() < DROP_KICK_SPEED_THRESHOLD then return false end

    for i = 0, ragdoll:GetPhysicsObjectCount() - 1 do
        if ragdoll:GetPhysicsObjectNum(i) == data.PhysObject then
            return LEG_BONES[GetBoneNameFromPhysBone(ragdoll, i)] == true
        end
    end

    return false
end

-- Generate unique key for attacker-target pair
local function GetHitKey(attacker, target)
    local attackerID = IsValid(attacker) and attacker:SteamID() or "unknown"
    local targetID = ""
    
    if target:IsPlayer() then
        targetID = target:SteamID()
    elseif target:IsRagdoll() then
        local owner = hg.RagdollOwner(target)
        targetID = IsValid(owner) and owner:SteamID() or tostring(target:EntIndex())
    else
        targetID = tostring(target:EntIndex())
    end
    
    return attackerID .. "_" .. targetID
end

-- Check if kick damage is on cooldown
local function IsKickOnCooldown(attacker, target)
    local expires = kickHitTracker[GetHitKey(attacker, target)]

    return expires ~= nil and CurTime() < expires
end

-- Record kick damage hit
local function RecordKickHit(attacker, target, duration)
    local key = GetHitKey(attacker, target)
    kickHitTracker[key] = math.max(kickHitTracker[key] or 0, CurTime() + (duration or KICK_DAMAGE_COOLDOWN))
end

hg.StartRagdollKickCooldown = RecordKickHit

-- Clean up old entries from hit tracker (called periodically)
local function CleanupHitTracker()
    local currentTime = CurTime()
    for key, expires in pairs(kickHitTracker) do
        if currentTime >= expires then
            kickHitTracker[key] = nil
        end
    end
end

-- Check if entity can take kick damage
local function CanTakeKickDamage(ent)
    if not IsValid(ent) then return false end
    
    -- Players and NPCs can take damage
    if ent:IsPlayer() then return true end
    if ent:IsNPC() then return true end
    
    -- Ragdolls can take damage if they have a valid owner
    if ent:IsRagdoll() then
        local owner = hg.RagdollOwner(ent)
        return IsValid(owner) and owner:IsPlayer()
    end
    
    return false
end

-- Leg extensions are primarily shoves, while a fast airborne leg impact becomes a dropkick.
-- Body, arm, and head contacts are tackles: reliable knockback with deliberately low damage.
local function CalculateImpact(boneName, speed)
    if LEG_BONES[boneName] then
        if speed >= DROP_KICK_SPEED_THRESHOLD then
            return math.min(34 + (speed - DROP_KICK_SPEED_THRESHOLD) * 0.14, 65),
                math.max(3200, speed * 14),
                math.Clamp(500 + (speed - DROP_KICK_SPEED_THRESHOLD) * 2, 500, 1100),
                "dropkick"
        end

        if speed >= LEG_SHOVE_SPEED_THRESHOLD then
            return math.min(1 + (speed - LEG_SHOVE_SPEED_THRESHOLD) * 0.035, 9),
                math.max(2200, speed * 12),
                math.Clamp(400 + speed * 1.8, 450, 850),
                "leg shove"
        end
    elseif speed >= TACKLE_SPEED_THRESHOLD then
        return math.min(2 + (speed - TACKLE_SPEED_THRESHOLD) * 0.04, 13),
            math.max(1000, speed * 5),
            math.Clamp(200 + speed, 300, 600),
            "tackle"
    end

    return 0, 0, 0, nil
end

-- Get appropriate sound for the target
local function GetKickSound(target)
    if target:IsPlayer() then
        return KICK_SOUNDS.flesh
    elseif target:IsRagdoll() then
        return KICK_SOUNDS.body
    else
        return KICK_SOUNDS.generic
    end
end

-- Apply kick damage to target
local function ApplyKickDamage(attacker, target, damage, hitPos, force, boneName, knockback)
	damage = damage * (IsValid(attacker) and attacker.GetTraitMultiplier and attacker:GetTraitMultiplier("melee_damage", 1) or 1)
	force = force * (IsValid(attacker) and attacker.GetTraitMultiplier and attacker:GetTraitMultiplier("kick_force", 1) or 1)
	if damage <= 0 then return end
    
    -- Create damage info similar to weapon_melee
    local dmginfo = DamageInfo()
    dmginfo:SetAttacker(attacker)
    dmginfo:SetInflictor(attacker.FakeRagdoll or attacker) -- Use ragdoll as inflictor if available
    dmginfo:SetDamage(damage)
    dmginfo:SetDamageForce(force)
    dmginfo:SetDamageType(DMG_CLUB) -- Blunt damage like melee weapons
    dmginfo:SetDamagePosition(hitPos)
    
    -- Apply damage
    target:TakeDamageInfo(dmginfo)

    local harm = dmginfo:GetDamage() / 100
    local hitgroup = HITGROUP_GENERIC
    hitgroup = BONE_HITGROUPS[boneName] or HITGROUP_GENERIC
    hook.Run("HomigradDamage", target, dmginfo, hitgroup, target, harm)
    
    -- Add knockback effect similar to weapon_melee
    if target:IsPlayer() or target:IsRagdoll() then
        local targetPlayer = hg.RagdollOwner(target) or target
        if IsValid(targetPlayer) and targetPlayer:IsPlayer() then
            -- Apply view punch and velocity like melee weapons
            local forceDir = force:GetNormalized()
            targetPlayer:ViewPunch(Angle(damage * 0.3, 0, 0))
            targetPlayer:SetVelocity(forceDir * knockback)
        end
    end
    
    -- Apply physics force to ragdolls
    if target:IsRagdoll() then
        local phys = target:GetPhysicsObject()
        if IsValid(phys) then
            phys:ApplyForceOffset(force, hitPos)
        end
    end
    
    -- Play impact sound
    local sound = GetKickSound(target)
    target:EmitSound(sound, 75, math.random(95, 105))
    
	-- A committed ragdoll kick shares the same short attack-adrenaline window and cap.
	if IsValid(attacker) and attacker.organism then
		local attackerOrg = attacker.organism
		local now = CurTime()

		if now >= (attackerOrg._attackAdrenalineCooldownUntil or 0) then
			attackerOrg._attackAdrenalineGainUntil = now + 2
			attackerOrg._attackAdrenalineCooldownUntil = attackerOrg._attackAdrenalineGainUntil + 5
		end

		if now <= (attackerOrg._attackAdrenalineGainUntil or 0) then
			local adrenalineGain = math.Clamp(damage * 0.01, 0.1, 0.15) * hg.organism.GetAdrenalineGainMul(attackerOrg)
			attackerOrg.adrenalineAdd = math.min((attackerOrg.adrenalineAdd or 0) + adrenalineGain, 1.5)
		end
	end
end

-- Main kick damage handler
hook.Add("Ragdoll Collide", "RagdollKickDamage", function(ragdoll, data)
    if ragdoll == data.HitEntity then return end
    if not ragdoll:IsRagdoll() then return end
    -- Do not delay a deliberately posed fake kick; its first contact is the
    -- moment the extension must win over ordinary ragdoll collision handling.
    local fakeKickActive = ragdoll.fakeLegKick and not ragdoll.fakeLegKick.hit
    if data.DeltaTime < 0.25 and not fakeKickActive then return end
    if not IsValid(data.HitEntity) then return end
    if data.HitEntity:IsPlayerHolding() then return end

    local attacker = hg.RagdollOwner(ragdoll)

    -- Ragdoll/dropkick door impacts use the same structural model as ordinary kicks.
    if hgIsDoor(data.HitEntity) then
        local isDropkick = IsRagdollDropkick(ragdoll, data)
        if isDropkick or fakeKickActive or data.Speed >= 320 then
            local impact = math.Clamp((data.Speed - 170) / 310, 0, 1.5)
            if fakeKickActive then impact = math.max(impact, 0.35) end
            if isDropkick then impact = math.min(impact * 1.15, 1.5) end
            hgKickDoor(data.HitEntity, attacker, impact, data.HitNormal, isDropkick)
        end
        return
    end

    -- Get the ragdoll owner for kick damage
    if not IsValid(attacker) or not attacker:IsPlayer() then return end
    
    local target = data.HitEntity
    
    -- Only process if we hit something that can take damage
    if not CanTakeKickDamage(target) then return end
    
    -- Don't damage yourself
    local targetPlayer = hg.RagdollOwner(target) or target
    if attacker == targetPlayer then return end
    
    -- Find which physics bone hit
    local physBone = nil
    for i = 0, ragdoll:GetPhysicsObjectCount() - 1 do
        local phys = ragdoll:GetPhysicsObjectNum(i)
        if phys == data.PhysObject then
            physBone = i
            break
        end
    end
    
    if not physBone then return end
    
    -- Check if it's a kick bone
    local boneName = GetBoneNameFromPhysBone(ragdoll, physBone)
    if not boneName or not KICK_BONES[boneName] then return end
    
    -- A fake-ragdoll kick is intentional: unfold the leg at first contact and
    -- turn its carried momentum into a proper kick, not an incidental limb hit.
    local speed = data.OurOldVelocity:Length()
    local fakeKick = ragdoll.fakeLegKick
    local damage, impactForce, knockback, impactType

    if LEG_BONES[boneName] and fakeKick and not fakeKick.hit then
        local duration = math.max(fakeKick.finish - fakeKick.start, 0.001)
        local phase = math.Clamp((CurTime() - fakeKick.start) / duration, 0, 1)
        local timedExtension = phase >= 0.25 and phase <= 0.75
        local kickSpeed = math.max(speed, fakeKick.launchSpeed or 0)
        local speedMul = math.Clamp(1 + math.max(kickSpeed - FAKE_KICK_SPEED_DAMAGE_START, 0) * FAKE_KICK_SPEED_DAMAGE_PER_UNIT, 1, FAKE_KICK_SPEED_DAMAGE_MAX)
        local timingMul = timedExtension and 1.45 or 1

        damage = math.min(fakeKick.dmg * speedMul * timingMul, 65)
        hg.TriggerFakeLegKickExtension(attacker, ragdoll, kickSpeed, damage)
        impactForce = math.max(3200, kickSpeed * 14) * timingMul
        knockback = math.Clamp(400 + kickSpeed * 2, 500, 1100) * timingMul
        impactType = timedExtension and "timed fake kick" or "fake kick"
    elseif LEG_BONES[boneName] and ragdoll.isDropkicking and not fakeKick and ragdoll:GetVelocity():Length() < DROP_KICK_SPEED_THRESHOLD then
        if IsKickOnCooldown(attacker, target) then return end

        local kickDmg = hg.FakeLegContactKick(attacker, BONE_HITGROUPS[boneName] == HITGROUP_LEFTLEG and "lleg" or "rleg")
        if not kickDmg then return end

        local kickSpeed = math.max(speed, ragdoll:GetVelocity():Length())
        local speedMul = math.Clamp(1 + math.max(kickSpeed - FAKE_KICK_SPEED_DAMAGE_START, 0) * FAKE_KICK_SPEED_DAMAGE_PER_UNIT, 1, FAKE_KICK_SPEED_DAMAGE_MAX)

        damage = math.min(kickDmg * speedMul, 65)
        impactForce = math.max(3200, kickSpeed * 14)
        knockback = math.Clamp(400 + kickSpeed * 2, 500, 1100)
        impactType = "ground kick"
    elseif LEG_BONES[boneName] and fakeKick and ragdoll:GetVelocity():Length() < DROP_KICK_SPEED_THRESHOLD then
        return
    else
        damage, impactForce, knockback, impactType = CalculateImpact(boneName, speed)
    end
    
    if damage <= 0 then return end
    
    -- Check if kick damage is on cooldown for this attacker-target pair
    if IsKickOnCooldown(attacker, target) then return end

    if fakeKick and (impactType == "timed fake kick" or impactType == "fake kick") then
        fakeKick.hit = true -- The collision is the kick's one authoritative hit.
    end
    
    -- Calculate force direction and magnitude
    local forceDir = data.OurOldVelocity:GetNormalized()
    local force = forceDir * impactForce
    
    -- Apply the damage
    ApplyKickDamage(attacker, target, damage, data.HitPos, force, boneName, knockback)

    if impactType == "dropkick" then
        local attackerOrg = attacker.organism
        if attackerOrg and (attackerOrg._ragdollDropkickStaminaUntil or 0) < CurTime() then
            attackerOrg._ragdollDropkickStaminaUntil = CurTime() + 0.75
            attackerOrg.stamina.subadd = (attackerOrg.stamina.subadd or 0) + DROP_KICK_STAMINA_COST
            hg.organism.ConsumeLimbStamina(attackerOrg, "legs", DROP_KICK_STAMINA_COST * 0.6)

            if attackerOrg.lleg == 1 or attackerOrg.rleg == 1 or attackerOrg.llegdislocation or attackerOrg.rlegdislocation then
                attackerOrg.painadd = (attackerOrg.painadd or 0) + 35
            end
        end

        local targetPlayer = hg.RagdollOwner(target) or target
        if IsValid(targetPlayer) and targetPlayer:IsPlayer() and targetPlayer:Alive() then
            timer.Simple(0, function()
                if IsValid(targetPlayer) and targetPlayer:Alive() then
                    hg.Fake(targetPlayer)
                end
            end)
        end
    elseif impactType == "leg shove" then
        local targetPlayer = hg.RagdollOwner(target) or target
        local ragdollChance = math.Clamp(0.08 + (speed - LEG_SHOVE_SPEED_THRESHOLD) / 900, 0.08, 0.18)
        if IsValid(targetPlayer) and targetPlayer:IsPlayer() and targetPlayer:Alive() and math.Rand(0, 1) <= ragdollChance then
            timer.Simple(0, function()
                if IsValid(targetPlayer) and targetPlayer:Alive() then
                    hg.Fake(targetPlayer)
                end
            end)
        end
    end
    
    -- Record this hit to prevent rapid successive hits
    RecordKickHit(attacker, target)
    
    -- Debug output for developers
    if GetConVar("developer"):GetInt() == 1 then
        local targetPlayer = hg.RagdollOwner(target) or target
        print(string.format("[KICK DAMAGE] %s landed a %s on %s with %s for %.1f damage (speed: %.1f)",
            attacker:GetName(), 
            impactType,
            targetPlayer:GetName(), 
            boneName, 
            damage, 
            speed))
    end
end)

-- Periodic cleanup of hit tracker to prevent memory leaks
timer.Create("KickDamageCleanup", KICK_DAMAGE_COOLDOWN * 2, 0, function()
    CleanupHitTracker()
end)

print("[RAGDOLL KICK DAMAGE] System loaded successfully with simplified door kicking")
