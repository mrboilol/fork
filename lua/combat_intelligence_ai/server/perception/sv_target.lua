CAI.Target = CAI.Target or {}
local T = CAI.Target

local AIM_PREDICTION_PASSES = 8
local MAX_AIM_ERROR_DEGREES = 9
local AIM_ERROR_CURVE = 1.4
local COVER_FIRE_ERROR_DEGREES = 2.5
local AIM_SETTLE_SECONDS = 2.2
local AIM_SETTLE_ERROR = 1.5
local AIM_RESETTLE_AFTER = 2.5

local function AimSettle(data, enemy, skill)
	local now = CurTime()
	if data.aimTarget ~= enemy or now - (data.aimLastShot or 0) > AIM_RESETTLE_AFTER then
		data.aimTarget, data.aimSince = enemy, now
	end
	data.aimLastShot = now
	local settle = (1 - skill) * AIM_SETTLE_SECONDS
	if settle <= 0 then return 1 end
	return 1 + math.max(1 - (now - data.aimSince) / settle, 0) * AIM_SETTLE_ERROR
end

local TURN_RATE_BASE = 220
local TURN_RATE_SKILL_MIN = 0.7
local TURN_WEIGHT_REF = 3
local TURN_WEIGHT_EXP = 0.8
local TURN_WEIGHT_MIN = 0.3
local TURN_WEIGHT_MAX = 1.5
local SLEW_STALE_AFTER = 4
local SLEW_MAX_STEP_TIME = 1
local RECOIL_CONTROL_CAP = 0.65

local function WeaponHandlingWeight(weapon)
	if not IsValid(weapon) or not weapon.GetHandlingWeight then return TURN_WEIGHT_REF end
	return math.max(weapon:GetHandlingWeight(), 0.5)
end

local function RotateToward(from, to, maxDegrees)
	local dot = math.Clamp(from:Dot(to), -1, 1)
	local angle = math.deg(math.acos(dot))
	if angle <= maxDegrees then return to, 0 end
	local t = maxDegrees / angle
	local sine = math.sin(math.rad(angle))
	if sine < 0.001 then return from, angle - maxDegrees end
	local a = math.sin(math.rad(angle * (1 - t))) / sine
	local b = math.sin(math.rad(angle * t)) / sine
	return (from * a + to * b):GetNormalized(), angle - maxDegrees
end

local function SlewAim(data, npc, weapon, desired, skill)
	local now = CurTime()
	local current = data.aimSlewDir
	if not current or now - (data.aimSlewAt or 0) > SLEW_STALE_AFTER then
		current = npc:GetAimVector()
		data.aimSlewAt = now
	end
	local elapsed = math.Clamp(now - data.aimSlewAt, 0, SLEW_MAX_STEP_TIME)
	local weightMul = math.Clamp((TURN_WEIGHT_REF / WeaponHandlingWeight(weapon)) ^ TURN_WEIGHT_EXP, TURN_WEIGHT_MIN, TURN_WEIGHT_MAX)
	local rate = TURN_RATE_BASE * weightMul * (TURN_RATE_SKILL_MIN + (1 - TURN_RATE_SKILL_MIN) * skill)
	local slewed = RotateToward(current, desired, rate * elapsed)
	data.aimSlewDir, data.aimSlewAt = slewed, now
	return slewed
end

function T.CalculateShotVelocity(src, aim, targetVelocity, bullet)
	local speed = bullet.Vel:Length()
	if speed < 1 then return bullet.Vel, 0 end
	local stepTime = FrameTime()
	if stepTime <= 0 then stepTime = engine.TickInterval() end
	local gravity = bullet.NoGravity and vector_origin or physenv.GetGravity()
	local resistance = bullet.AirResistMul or 0
	local time = math.Clamp(src:Distance(aim) / speed, 0.000001, bullet.LifeTime or 5)
	local initialVelocity = (aim - src):GetNormalized() * speed
	for _ = 1, AIM_PREDICTION_PASSES do
		local pos, velocity = src, initialVelocity
		local remaining = time
		while remaining > 0 do
			velocity = velocity + gravity * stepTime
			local interval = math.min(remaining, stepTime)
			pos = pos + velocity * interval
			local len = velocity:Length()
			velocity = velocity:GetNormalized() * math.max(len - resistance * stepTime * len * len, 0)
			remaining = remaining - interval
		end
		local error = aim + targetVelocity * time - pos
		if error:LengthSqr() < 0.0001 then break end
		local corrected = initialVelocity + error * (speed / math.max(src:Distance(pos), 1))
		time = math.Clamp(time * corrected:Length() / speed, 0.000001, bullet.LifeTime or 5)
		initialVelocity = corrected:GetNormalized() * speed
	end

	return initialVelocity, time
end

function T.ApplyBulletRecoil(shooter, bullet, physical)
	if not CAI.Enabled() or (bullet.penetrated or 0) > 0 then return end
	if physical and not isvector(bullet.Vel) then return end
	local dir = physical and bullet.Vel or bullet.Dir
	if not isvector(dir) or dir:LengthSqr() < 0.000001 then return end
	local npc = IsValid(bullet.Attacker) and bullet.Attacker
		or IsValid(bullet.Shooter) and bullet.Shooter or shooter
	if IsValid(npc) and npc:IsWeapon() then npc = npc:GetOwner() end
	if not IsValid(npc) or not npc:IsNPC() then return end
	local data = CAI.Manager.Get(npc)
	if not data then return end
	local weapon = npc:GetActiveWeapon()
	if not IsValid(weapon) or weapon.norecoil then return end
	if not data.recoil or data.recoil.weapon ~= weapon then
		data.recoil = {weapon = weapon, pitch = 0, yaw = 0}
	end
	local recoil = data.recoil
	local now = CurTime()
	if recoil.shotAt ~= now then
		local recovery = (1.2 + CAI.AimSkill() * 4) / math.max(weapon.shotRecoveryScale or 1, 0.1)
		local elapsed = math.max(now - (recoil.shotAt or now), 0)
		recoil.shotPitch = math.Approach(recoil.pitch, 0, elapsed * recovery)
		recoil.shotYaw = math.Approach(recoil.yaw, 0, elapsed * recovery)
		local disturbance = 1
		if weapon.GetRecoilImpulseFactors then
			local _, _, _, _, _, value = weapon:GetRecoilImpulseFactors()
			disturbance = value or 1
		end
		local attachment = weapon.GetAttachmentRecoilMul and weapon:GetAttachmentRecoilMul() or 1
		local impulse = math.Clamp(disturbance * (weapon.RecoilMul or 1) * attachment * 0.5, 0.05, 3)
		recoil.pitch = math.Clamp(recoil.shotPitch + impulse * math.Rand(0.85, 1.15), 0, 8)
		recoil.yaw = math.Clamp(recoil.shotYaw + impulse * math.Rand(-0.35, 0.35), -3, 3)
		recoil.shotAt = now
	end
	local uncontrolled = 1 - CAI.AimSkill() * RECOIL_CONTROL_CAP
	local shotPitch, shotYaw = recoil.shotPitch * uncontrolled, recoil.shotYaw * uncontrolled
	if shotPitch == 0 and shotYaw == 0 then return end
	local angle = dir:Angle()
	angle.p = angle.p - shotPitch
	angle.y = angle.y + shotYaw
	local recoiled = angle:Forward()
	if physical then
		bullet.Vel = recoiled * dir:Length()
		bullet.DirOriginal = recoiled
	else
		bullet.Dir = recoiled
	end

	return true
end

function T.ApplyBulletAim(shooter, bullet, physical)
	if not CAI.Enabled() or (bullet.penetrated or 0) > 0 then return end
	if physical and not isvector(bullet.Vel) then return end
	local currentDir = physical and bullet.DirOriginal or bullet.Dir
	if not isvector(currentDir) and physical and isvector(bullet.Vel) then
		currentDir = bullet.Vel:GetNormalized()
	end
	if not isvector(currentDir) then return end
	local npc = IsValid(bullet.Attacker) and bullet.Attacker
		or IsValid(bullet.Shooter) and bullet.Shooter or shooter
	if IsValid(npc) and npc:IsWeapon() then npc = npc:GetOwner() end
	if not IsValid(npc) or not npc:IsNPC() then return end
	local data = CAI.Manager.Get(npc)
	if not data then return end
	local skill = CAI.AimSkill()
	local godAim = skill == 1
	local speed = isvector(bullet.Vel) and bullet.Vel:Length() or 0
	if godAim then
		bullet.Spread = vector_origin
		bullet.NoHiddenSpread = true
		bullet.Flags = bit.bor(bullet.Flags or 0, FIRE_BULLETS_FIRST_SHOT_ACCURATE)
		if physical then bullet.Vel = currentDir:GetNormalized() * speed end
	end
	local enemy = npc:GetEnemy()
	if not CAI.Util.IsTargetable(enemy) then return godAim or nil end
	local coverFire = enemy:GetClass() == "npc_bullseye"
	local target = IsValid(enemy.zcnpc_rag) and enemy.zcnpc_rag
		or hg and hg.GetCurrentCharacter and hg.GetCurrentCharacter(enemy) or enemy
	if not IsValid(target) then return godAim or nil end
	local src = bullet.Src or bullet.Pos
	if not isvector(src) then return godAim or nil end
	local filter = {npc}
	local weapon = npc:GetActiveWeapon()
	if IsValid(weapon) then filter[#filter + 1] = weapon end
	local aim = target:WorldSpaceCenter()
	if CAI.CVBool("cai_prioritize_head") then
		local bone = target:LookupBone("ValveBiped.Bip01_Head1")
		local head = bone and target:GetBonePosition(bone) or target:EyePos()
		if isvector(head) then
			local trace = util.TraceLine({start = src, endpos = head, filter = filter, mask = MASK_SHOT})
			if not trace.Hit or trace.Entity == target then aim = head end
		end
	end
	if not isvector(aim) then return godAim or nil end
	local trace = util.TraceLine({start = src, endpos = aim, filter = filter, mask = MASK_SHOT})
	if trace.Hit and trace.Entity ~= target then coverFire = true end
	local dir = aim - src
	if dir:LengthSqr() < 1 then return godAim or nil end
	if not godAim or coverFire then
		local errorDegrees = MAX_AIM_ERROR_DEGREES * (1 - skill) ^ AIM_ERROR_CURVE
		if coverFire then
			errorDegrees = errorDegrees + COVER_FIRE_ERROR_DEGREES
		else
			errorDegrees = errorDegrees * AimSettle(data, enemy, skill)
		end
		local radius = dir:Length() * math.tan(math.rad(errorDegrees))
		local proficiency = math.Clamp(npc:GetCurrentWeaponProficiency(), 0, WEAPON_PROFICIENCY_PERFECT)
		radius = radius * (1 + (WEAPON_PROFICIENCY_GOOD - proficiency) * 0.35)
		local horizontal = (math.Rand(-radius, radius) + math.Rand(-radius, radius)) * 0.5
		local vertical = (math.Rand(-radius, radius) + math.Rand(-radius, radius)) * 0.5
		if skill == 0 and not coverFire then
			radius = math.max(radius, target:BoundingRadius() * 1.5)
			horizontal = radius * math.Rand(0.8, 1.2) * (math.random() < 0.5 and -1 or 1)
		end
		aim = aim - target:GetVelocity() * (1 - skill) * 0.35
		local right = dir:GetNormalized():Cross(vector_up)
		if right:LengthSqr() < 0.0001 then right = Vector(1, 0, 0) end
		right = right:GetNormalized()
		local up = right:Cross(dir:GetNormalized())
		aim = aim + right * horizontal + up * vertical * 0.6
		dir = aim - src
	end
	dir = dir:GetNormalized()
	if physical then
		if skill > 0.5 and not coverFire then
			local calculated = T.CalculateShotVelocity(src, aim, target:GetVelocity(), bullet)
			local prediction = (skill - 0.5) * 2
			dir = (dir * (1 - prediction) + calculated:GetNormalized() * prediction):GetNormalized()
		end
		dir = SlewAim(data, npc, weapon, dir, skill)
		bullet.Vel = dir * speed
		bullet.DirOriginal = dir
	else
		dir = SlewAim(data, npc, weapon, dir, skill)
		bullet.Dir = dir
	end
	bullet.Spread = vector_origin
	bullet.NoHiddenSpread = true

	return true
end


local ARCH_THREAT = { rocket = 3, lmg = 2.2, sniper = 2, shotgun = 1.6, smg = 1.3, rifle = 1.2, pistol = 0.8 }

function T.Score(data, enemy, rec)
    local npc = data.ent
    local score = 0

    local dist = npc:GetPos():Distance(rec.pos or enemy:GetPos())
    score = score + (1 - math.Clamp(dist / 2500, 0, 1)) * 2

    if enemy.GetActiveWeapon then
        local arch = CAI.WeaponIntel.Classify(enemy:GetActiveWeapon())
        score = score + (ARCH_THREAT[arch] or 1)
    end

    if CAI.Util.CanSee(npc, enemy) then score = score + 1.5 end
    if enemy:Health() < 40 then score = score + 0.7 end
    if not rec.heardOnly then score = score + 0.5 end

    if dist < 250 and enemy:IsNPC() then
        local ew = enemy.GetActiveWeapon and enemy:GetActiveWeapon()
        if not IsValid(ew) then score = score + 2.5 end
    end
    if npc.GetEnemy and npc:GetEnemy() == enemy then score = score * 1.25 end
    if data.lastAttacker == enemy and CurTime() - (data.lastHurtAt or 0) < 1.5 then
        score = score + 4.0
    end

    return score
end

function T.Evaluate(data)
    local npc = data.ent
    local best, bestScore = nil, -math.huge
    local bestRec

    for enemy, rec in pairs(data.memory.enemies) do

        local allied = IsValid(enemy) and npc:Disposition(enemy) == D_LI
        if not IsValid(enemy) or allied or not CAI.Util.IsTargetable(enemy) then

            data.memory.enemies[enemy] = nil
            if IsValid(enemy) then
                if npc.ClearEnemyMemory then
                    npc:ClearEnemyMemory(enemy)
                end
                if npc.GetEnemy and npc:GetEnemy() == enemy then
                    npc:SetEnemy(NULL)
                end
            end
        else
            local s = T.Score(data, enemy, rec)
            if s > bestScore then best, bestScore, bestRec = enemy, s, rec end
        end
    end

    local cur = npc.GetEnemy and npc:GetEnemy()
    if IsValid(cur) and not CAI.Util.IsTargetable(cur) then
        if npc.ClearEnemyMemory then npc:ClearEnemyMemory(cur) end
        npc:SetEnemy(NULL)
    end

    local suppressing = CAI.PhaseIs(data, CAI.PHASE.ENGAGE, "suppress")
    if suppressing and IsValid(data.suppBullseye) then
        return best, bestRec
    end

    if IsValid(best) and npc.SetEnemy then
        if npc:GetEnemy() ~= best then
            npc:SetEnemy(best)
            if npc.UpdateEnemyMemory and npc:GetEnemy() == best then
                npc:UpdateEnemyMemory(best, bestRec.pos or best:GetPos())
            end
        end
    end
    return best, bestRec
end

CAI.Prof.WrapFn(T, "Evaluate", "target_evaluate")
CAI.Prof.WrapFn(T, "Score", "target_score")
