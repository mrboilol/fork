local hg_selfpreservation = ConVarExists("hg_selfpreservation") and GetConVar("hg_selfpreservation") or CreateConVar("hg_selfpreservation", "1", FCVAR_ARCHIVE + FCVAR_REPLICATED + FCVAR_NOTIFY, "controls stumbling and cool wound holding", 0, 1)
local function euphoriaOn(cvar) return hg_selfpreservation:GetBool() and cvar:GetBool() end

local hg_euphoria_getup_stumble = CreateConVar("hg_euphoria_getup_stumble", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "fake ragdoll stumbling (Artagdoll-style)", 0, 1)
local hg_euphoria_cover = CreateConVar("hg_euphoria_cover", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "fake ragdolls cover their face when hit, falling or tumbling fast (Artagdoll Cower)", 0, 1)
local hg_euphoria_death_throes = CreateConVar("hg_euphoria_death_throes", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "players writhe briefly when they die conscious (Artagdoll Dying)", 0, 1)
local hg_euphoria_tumble = CreateConVar("hg_euphoria_tumble", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "fake ragdolls tuck and roll when tumbling fast along the ground (Artagdoll Tumble)", 0, 1)
local hg_euphoria_holdenv = CreateConVar("hg_euphoria_holdenv", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "fake ragdolls reach for nearby surfaces and grab them with the fake hands (Artagdoll HoldEnv)", 0, 1)
local hg_euphoria_windmill = CreateConVar("hg_euphoria_windmill", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "fake ragdolls windmill while airborne (Artagdoll Falling)", 0, 1)
local hg_euphoria_brace = CreateConVar("hg_euphoria_brace", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "fake ragdolls put their hands out to catch the ground right before they hit it", 0, 1)
local hg_euphoria_headshot_fade = CreateConVar("hg_euphoria_headshot_fade", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "players killed standing by a headshot sometimes stumble or drop to their knees before collapsing", 0, 1)
local hg_euphoria_writhe = CreateConVar("hg_euphoria_writhe", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "fake ragdolls writhe and clutch their wounds on the ground when in extreme pain", 0, 1)
local hg_euphoria_fallcatch = CreateConVar("hg_euphoria_fallcatch", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "falling fake ragdolls keep their head up, kick their feet out when falling backwards and sometimes slide feet first forwards", 0, 1)
local hg_hit_knockdown_energy = CreateConVar("hg_hit_knockdown_energy", "65", FCVAR_ARCHIVE + FCVAR_NOTIFY, "hit energy (damage summed over a short window) that knocks a standing player over, 0 disables", 0, 10000)

local IKSystem = include("external/system_/utils/IKChain.lua")
local K = include("homigrad/fake/sv_stumble_config.lua")

util.PrecacheModel(K.AR_MODEL)

local stumbling = {}
local falling = {}
local reacting = {}
local dying = {}
local fading = {}
local posing = {}
local catching = {}

local function massMul(ragdoll)
	if not hg.RagdollTotalMass then return 1 end
	local tuned = hg.RagdollTunedMass()
	if tuned <= 0 then return 1 end
	return math.Clamp(hg.RagdollTotalMass(ragdoll) / tuned, 0.2, 20)
end

local function readConfig(ragdoll)
	local cfg = {}
	for key, default in pairs(K.AR_DEFAULTS) do
		local cv = GetConVar("hg_stumble_" .. key)
		cfg[key] = cv and cv:GetFloat() or default
	end

	cfg.PushPeakForce = cfg.PushPeakForce * K.STUMBLE_PUSH_MUL * massMul(ragdoll)
	cfg.PushDuration = cfg.PushDuration * K.STUMBLE_PUSH_TIME_MUL
	cfg.StepTriggerForward = cfg.StepTriggerForward * K.STUMBLE_STEP_TRIGGER_MUL
	cfg.MinStepInterval = cfg.MinStepInterval * K.STUMBLE_STEP_INTERVAL_MUL
	cfg.MaxDriveSpeed = cfg.MaxDriveSpeed * K.STUMBLE_DRIVE_SPEED_MUL
	cfg.DriveAccel = cfg.DriveAccel * K.STUMBLE_DRIVE_ACCEL_MUL
	cfg.MomentumGain = cfg.MomentumGain * K.STUMBLE_MOMENTUM_MUL
	cfg.MinDriveSpeed = cfg.MinDriveSpeed * K.STUMBLE_MIN_DRIVE_MUL
	cfg.Duration = cfg.Duration * K.STUMBLE_DURATION_MUL

	return cfg
end

local function isValidNumber(n)
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function sanitizeVector(vec, fallback)
	if not vec or not isvector(vec) then return fallback end
	if not isValidNumber(vec.x) or not isValidNumber(vec.y) or not isValidNumber(vec.z) then return fallback end
	return vec
end

local function getBonePhys(ragdoll, boneName)
	local boneID = ragdoll:LookupBone(boneName)
	if not boneID then return nil end
	for i = 0, ragdoll:GetPhysicsObjectCount() - 1 do
		local phys = ragdoll:GetPhysicsObjectNum(i)
		if IsValid(phys) and ragdoll:TranslatePhysBoneToBone(i) == boneID then
			return phys
		end
	end
end

local function groundFromTrace(cfg, tr, pos, currentFootZ)
	if not tr.Hit or tr.StartSolid or not sanitizeVector(tr.HitPos, nil) then return end

	local normal = tr.HitNormal
	local slopeAngle = math.deg(math.acos(math.Clamp(normal.z, -1, 1)))
	if slopeAngle > cfg.MaxSlopeAngle then return end

	local heightChange = tr.HitPos.z - currentFootZ
	if heightChange <= cfg.MaxStepUpHeight and heightChange >= -cfg.MaxStepDownHeight then
		return tr.HitPos, normal
	end
end

local function findGroundPosition(cfg, pos, ragdoll, currentFootZ, pelvisZ)
	if not sanitizeVector(pos, nil) then return nil, nil end

	currentFootZ = isValidNumber(currentFootZ) and currentFootZ or pos.z
	pelvisZ = isValidNumber(pelvisZ) and pelvisZ or currentFootZ

	local searchUp = math.max(cfg.MaxStepUpHeight, math.abs(pelvisZ - currentFootZ) * 0.5)
	local searchStart = Vector(pos.x, pos.y, pos.z + searchUp + cfg.SearchHeightBuffer)
	local searchEnd = Vector(pos.x, pos.y, pos.z - cfg.AbsoluteTraceDepth)

	local ground, normal = groundFromTrace(cfg, util.TraceHull({
		start = searchStart,
		endpos = searchEnd,
		mins = K.FOOT_HULL_MINS,
		maxs = K.FOOT_HULL_MAXS,
		mask = MASK_SOLID_BRUSHONLY,
		filter = ragdoll,
	}), pos, currentFootZ)
	if ground then return ground, normal end

	ground, normal = groundFromTrace(cfg, util.TraceLine({
		start = searchStart,
		endpos = searchEnd,
		mask = MASK_SOLID_BRUSHONLY,
		filter = ragdoll,
	}), pos, currentFootZ)
	if ground then return ground, normal end
end

local function groundTrace(ply, ragdoll, dist)
	local center = ragdoll:WorldSpaceCenter()
	return util.TraceLine({
		start = center,
		endpos = center - Vector(0, 0, dist),
		mask = MASK_SOLID_BRUSHONLY,
		filter = {ply, ragdoll},
	})
end

local function isUpright(ply, ragdoll)
	local spine = getBonePhys(ragdoll, "ValveBiped.Bip01_Spine2")
	if not IsValid(spine) then return false end
	local ang = spine:GetAngles()
	if type(ang) ~= "Angle" or ang:Forward().z <= K.UPRIGHT_THRESHOLD then return false end

	local tr = groundTrace(ply, ragdoll, K.UPRIGHT_TRACE)
	return tr.Hit and K.UPRIGHT_TRACE * tr.Fraction > K.UPRIGHT_MIN_HEIGHT
end

local function isAirborne(ply, ragdoll)
	local root = ragdoll:GetPhysicsObject()
	if not IsValid(root) or math.abs(root:GetVelocity().z) <= K.REACT_AIR_SPEED then return false end
	return not groundTrace(ply, ragdoll, K.REACT_AIR_TRACE).Hit
end

local function limbState(org, limb)
	if org[limb .. "amputated"] or org[limb .. "upamputated"] then return "gone" end
	if hg.IsLimbFractured(org, limb) then return "broken" end
	if org[limb .. "dislocation"] then return "dislocated" end
end

local function limbStrength(org, limb)
	return hg.GetLimbEffectiveness(org, limb)
end

local function legTripChance(org, limb)
	local state = limbState(org, limb)
	if state then return K.LEG_TRIP_CHANCE[state] or 1 end
	local dmg = org[limb] or 0
	if dmg < K.LIMB_HURT_MIN then return 0 end

	return dmg * K.LEG_HURT_TRIP_MUL
end

local function bodyStrength(org)
	local maxBlood = math.max(org.maxblood or 5000, 1)
	local bloodFrac = (org.blood or maxBlood) / maxBlood
	local bloodMul = math.Clamp((bloodFrac - K.BLOOD_WEAK_FRAC) / (K.BLOOD_FULL_FRAC - K.BLOOD_WEAK_FRAC), 0, 1)
	local consciousMul = math.Clamp(((org.consciousness or 1) - K.CONSCIOUS_WEAK) / (K.CONSCIOUS_FULL - K.CONSCIOUS_WEAK), 0, 1)
	local stamina = org.stamina
	local staminaFrac = stamina and stamina[1] and stamina[1] / (stamina.max or K.STAMINA_MAX_FALLBACK) or 1
	local staminaMul = math.Clamp(staminaFrac, K.STAMINA_FLOOR, 1)

	return bloodMul * consciousMul * staminaMul
end

local function vigor(org)
	local ragdoll = IsValid(org.owner) and org.owner.FakeRagdoll
	local controlMul = IsValid(ragdoll) and math.Clamp(ragdoll.power or 1, 0, 1) or 1
	return bodyStrength(org) * controlMul
end

local function legsUsable(org)
	local left = limbState(org, "lleg")
	local right = limbState(org, "rleg")
	if left == "gone" or right == "gone" then return false end

	return not (left and right)
end

local function isAware(ply)
	if not ply:Alive() then return false end
	local org = ply.organism
	if not org or org.otrub or not org.canmove or org.brainfuckv2Posture then return false end

	return vigor(org) >= K.VIGOR_MIN
end

local function painAgony(org)
	return math.Clamp(((org.pain or 0) - K.AGONY_PAIN_START) / (K.AGONY_PAIN_FULL - K.AGONY_PAIN_START), 0, 1)
end

local function agony(ply)
	if not IsValid(ply) or not ply:Alive() then return 0 end
	local org = ply.organism
	if not org or org.otrub or not org.canmove or org.brainfuckv2Posture then return 0 end

	return painAgony(org)
end

hg.RagdollReflex = {
	Vigor = vigor,
	BodyStrength = bodyStrength,
	LimbStrength = limbStrength,
	IsAware = isAware,
	Agony = agony,
}

local function canStumble(ply, ragdoll)
	if not isAware(ply) or not legsUsable(ply.organism) then return false end
	if ragdoll.isSliding or ragdoll.isDropkicking or ply:InVehicle() or ragdoll.welds then return false end
	return true
end

local function limbControl(ply)
	return hg.KeyDown(ply, IN_ATTACK) or hg.KeyDown(ply, IN_ATTACK2) or hg.KeyDown(ply, IN_DUCK)
end

local function moveControl(ply)
	return hg.KeyDown(ply, IN_FORWARD) or hg.KeyDown(ply, IN_BACK)
		or hg.KeyDown(ply, IN_MOVELEFT) or hg.KeyDown(ply, IN_MOVERIGHT)
end

local function wishDir(ply)
	local ang = Angle(0, ply:EyeAngles().y, 0)
	local dir = Vector()
	if hg.KeyDown(ply, IN_FORWARD) then dir:Add(ang:Forward()) end
	if hg.KeyDown(ply, IN_BACK) then dir:Sub(ang:Forward()) end
	if hg.KeyDown(ply, IN_MOVERIGHT) then dir:Add(ang:Right()) end
	if hg.KeyDown(ply, IN_MOVELEFT) then dir:Sub(ang:Right()) end
	if dir:LengthSqr() < 0.01 then return end
	return dir:GetNormalized()
end

local function hasMomentum(ply, ragdoll)
	local hit = ply.hgStumbleHit
	if hit and CurTime() - hit.time < K.HIT_WINDOW then return true end
	local pelvis = getBonePhys(ragdoll, "ValveBiped.Bip01_Pelvis")
	if not IsValid(pelvis) then return false end
	local vel = pelvis:GetVelocity()

	return vel.x * vel.x + vel.y * vel.y > K.START_MIN_SPEED * K.START_MIN_SPEED
end

local function triggerCover(ragdoll, duration)
	ragdoll.hgCoverUntil = math.max(ragdoll.hgCoverUntil or 0, CurTime() + duration)
end

local function hurtCovering(ply)
	if not euphoriaOn(hg_euphoria_cover) or limbControl(ply) or moveControl(ply) then return false end
	local hit = ply.hgStumbleHit

	return hit and CurTime() - hit.time < K.REACT_HURT_COVER_TIME or false
end

local function startCatch(ply, ragdoll)
	catching[ragdoll] = {ply = ply, start = CurTime(), untilT = CurTime() + K.CATCH_TIME, slide = math.random() < K.CATCH_SLIDE_CHANCE}
end

local function makePush(st, dmgpos, hitDir, energy)
	local pelvisPos = st.pelvis:GetPos()

	local dir = hitDir and Vector(hitDir.x, hitDir.y, 0)
	if (not dir or dir:LengthSqr() < 0.01) and dmgpos and dmgpos:DistToSqr(pelvisPos) < 200 * 200 then
		dir = pelvisPos - dmgpos
		dir.z = 0
	end
	if not dir or dir:LengthSqr() < 0.01 then return end
	dir:Normalize()

	local scale = math.Clamp((energy or K.ENERGY_REF) / K.ENERGY_REF, K.ENERGY_PUSH_MIN, K.ENERGY_PUSH_MAX)
	st.push = {dir = dir, scale = scale, startTime = CurTime(), duration = st.cfg.PushDuration}
	st.pushDir = dir
end

local function initLegs(st, ragdoll)
	st.footPositions = {}
	st.ghostPositions = {}
	st.lockedFootPositions = {}
	st.groundNormals = {Vector(0, 0, 1), Vector(0, 0, 1)}
	st.hasGroundContact = {false, false}
	st.legState = {
		[1] = {isStepping = false, progress = 0, isLocked = false, lastStepTime = 0},
		[2] = {isStepping = false, progress = 0, isLocked = false, lastStepTime = 0},
	}

	local pelvisPos = st.pelvis:GetPos()
	local pelvisAng = st.pelvis:GetAngles()
	pelvisAng.p = 0
	pelvisAng.r = 0

	local startVel = st.pelvis:GetVelocity()
	local flatStartVel = Vector(startVel.x, startVel.y, 0)

	for i = 1, 2 do
		local phys = getBonePhys(ragdoll, i == 1 and "ValveBiped.Bip01_L_Foot" or "ValveBiped.Bip01_R_Foot")
		local idealPos = sanitizeVector(LocalToWorld(Vector((i == 1 and 1 or -1) * 6, 0, 0), angle_zero, pelvisPos, pelvisAng), pelvisPos)

		if flatStartVel:Length() > 20 then
			local offset = flatStartVel * 0.4
			if offset:Length() > 45 then offset = offset:GetNormalized() * 45 end
			idealPos = idealPos + offset
		end

		local currentFootZ = IsValid(phys) and phys:GetPos().z or pelvisPos.z
		local ground, normal = findGroundPosition(st.cfg, Vector(idealPos.x, idealPos.y, currentFootZ), ragdoll, currentFootZ, pelvisPos.z)
		local finalPos = ground or (IsValid(phys) and phys:GetPos() or idealPos)

		st.ghostPositions[i] = Vector(finalPos.x, finalPos.y, finalPos.z)
		st.groundNormals[i] = normal or Vector(0, 0, 1)
		st.hasGroundContact[i] = ground ~= nil
		st.footPositions[i] = IsValid(phys) and phys:GetPos() - Vector(0, 0, K.FOOT_ANKLE_HEIGHT) or finalPos
		st.lockedFootPositions[i] = Vector(st.footPositions[i].x, st.footPositions[i].y, st.footPositions[i].z)
	end
end

local function stepReach(chain, height)
	local reach = chain.completeLength * K.LEG_REACH_MUL
	height = math.min(height, chain.completeLength * K.HIP_SUPPORT_HEIGHT_MUL)

	return math.sqrt(reach * reach - height * height)
end

local function updateFacing(st, vel)
	local left, right = st.hipPhys[1], st.hipPhys[2]
	if IsValid(left) and IsValid(right) then
		local side = left:GetPos() - right:GetPos()
		side.z = 0
		if side:LengthSqr() > 1 then
			side:Normalize()
			st.side = side
			st.facing = side:Cross(vector_up)
		end
	end

	local back = 0
	if vel:LengthSqr() > 1 then back = math.max(-vel:GetNormalized():Dot(st.facing), 0) end
	st.strideMul = Lerp(back, 1, K.STUMBLE_BACK_STRIDE)
end

local function stepLead(st, i, vel)
	local state = st.legState[i]
	local remaining = state.isStepping and (1 - state.progress) / state.stepSpeed or 1 / st.stepSpeed
	local lead = vel * remaining
	if lead:LengthSqr() > K.STUMBLE_STEP_LEAD_MAX * K.STUMBLE_STEP_LEAD_MAX then
		lead = lead:GetNormalized() * K.STUMBLE_STEP_LEAD_MAX
	end

	return lead
end

local function stepIdeal(st, i, vel, lead)
	local cfg = st.cfg
	local unstable = math.max(st.instability or 0, st.offBalance or 0)
	local ahead = vel * (cfg.PredictionTime * K.STUMBLE_STRIDE_MUL * st.profile.stride * (1 + K.STUMBLE_FOOT_REACH * unstable))
	if ahead:LengthSqr() > K.STUMBLE_STRIDE_MAX * K.STUMBLE_STRIDE_MAX then
		ahead = ahead:GetNormalized() * K.STUMBLE_STRIDE_MAX
	end

	local root = st.ikChains[i].physObjects[1]
	local base = IsValid(root) and root:GetPos() or st.pelvis:GetPos()

	return base + st.side * ((i == 1 and 1 or -1) * K.STUMBLE_STANCE) + lead + ahead
end

local function findStepGround(st, ragdoll, i, pos, currentZ, lead)
	local chain = st.ikChains[i]
	local root = chain and chain.physObjects[1]
	if not IsValid(root) then return end

	local pelvisPos = st.pelvis:GetPos()
	local ground, normal = findGroundPosition(st.cfg, pos, ragdoll, currentZ, pelvisPos.z)
	if not ground then return end

	local rootPos = root:GetPos()
	rootPos:Add(lead)
	local reach = chain.completeLength * K.LEG_REACH_MUL
	local height = rootPos.z - ground.z - K.FOOT_ANKLE_HEIGHT
	if height >= reach + K.STUMBLE_DOWNHILL_DROP or -height >= reach then return end

	local offset = Vector(ground.x - rootPos.x, ground.y - rootPos.y, 0)
	local horizontalReach = stepReach(chain, height) * st.strideMul
	if offset:LengthSqr() > horizontalReach * horizontalReach then
		offset = offset:GetNormalized() * horizontalReach
		local clampedPos = Vector(rootPos.x + offset.x, rootPos.y + offset.y, ground.z)
		ground, normal = findGroundPosition(st.cfg, clampedPos, ragdoll, currentZ, pelvisPos.z)
	end
	if not ground then return end
	local anklePos = ground + Vector(0, 0, K.FOOT_ANKLE_HEIGHT)
	local maxDist = chain.completeLength + K.STUMBLE_DOWNHILL_DROP
	if rootPos:DistToSqr(anklePos) > maxDist * maxDist then return end

	return ground, normal
end

local function updateGhostPositions(st, ragdoll, isMoving, horizontalVel)
	local pelvisPos = st.pelvis:GetPos()

	for i = 1, 2 do
		local state = st.legState[i]
		if not st.ikChains[i] then
			st.hasGroundContact[i] = false
			continue
		end
		if not isMoving and state.isLocked then continue end

		local lead = stepLead(st, i, horizontalVel)
		local idealPos = sanitizeVector(stepIdeal(st, i, horizontalVel, lead), pelvisPos)
		local currentZ = st.ghostPositions[i] and st.ghostPositions[i].z or pelvisPos.z

		local ground, normal = findStepGround(st, ragdoll, i, Vector(idealPos.x, idealPos.y, currentZ), currentZ, lead)
		st.hasGroundContact[i] = ground ~= nil
		if ground and state.isStepping and state.progress < K.STUMBLE_RETARGET_END then
			state.targetPos = LerpVector(K.STUMBLE_RETARGET, state.targetPos, ground)
		end

		if ground then
			st.ghostPositions[i] = LerpVector(FrameTime() * (isMoving and 20 or 5), st.ghostPositions[i], ground)
			st.groundNormals[i] = normal or Vector(0, 0, 1)
		else
			st.ghostPositions[i] = Vector(idealPos.x, idealPos.y, st.ghostPositions[i] and st.ghostPositions[i].z or pelvisPos.z - st.cfg.HipTargetHeight)
			st.groundNormals[i] = Vector(0, 0, 1)
		end
	end
end

local function stumbleLifetime(st)
	return (st.hit and K.STUMBLE_HIT_TIME or math.max(st.cfg.Duration, 0.1)) * st.profile.life
end

local function stumbleRelease(st, now)
	if not st.stepsDoneAt or not (st.hit or not st.profile.steer or not moveControl(st.ply)) then return 0 end
	return (now - st.stepsDoneAt) / K.STUMBLE_RELEASE_TIME
end

local function fadeGroundZ(ragdoll, pos)
	local tr = util.TraceLine({
		start = pos,
		endpos = pos - Vector(0, 0, K.FADE_GROUND_TRACE),
		mask = MASK_SOLID_BRUSHONLY,
		filter = ragdoll,
	})
	if tr.Hit and not tr.StartSolid then return tr.HitPos.z end
end

local function uprightAngle(cur, want)
	local fwd = cur:Forward()
	local axis = fwd:Cross(want)
	local len = axis:Length()
	if len < 0.001 then return cur end
	axis:Div(len)

	local deg = math.deg(math.atan2(len, fwd:Dot(want)))
	local ang = Angle(cur.p, cur.y, cur.r)
	ang:RotateAroundAxis(axis, deg)
	if ang:Forward():Dot(want) >= fwd:Dot(want) then return ang end

	ang = Angle(cur.p, cur.y, cur.r)
	ang:RotateAroundAxis(axis, -deg)
	return ang
end

local function driveFadeSpine(fs, want, torque, dt)
	torque = torque * massMul(fs.spine:GetEntity())
	fs.spine:Wake()
	fs.spine:ComputeShadowControl({
		secondstoarrive = K.FADE_SPINE_ARRIVE,
		pos = fs.spine:GetPos(),
		angle = uprightAngle(fs.spine:GetAngles(), want),
		maxangular = torque,
		maxangulardamp = torque,
		maxspeed = 0,
		maxspeeddamp = 0,
		dampfactor = 0.8,
		teleportdistance = 0,
		deltatime = dt,
	})
end

local function updateStumble(st, ragdoll)
	local cfg = st.cfg
	local dt = FrameTime()
	local now = CurTime()
	st.vigor = st.ply.organism and vigor(st.ply.organism) or 0
	st.instability = math.Clamp((now - st.startTime) / stumbleLifetime(st), 0, 1)
	if st.steps < st.minSteps then
		st.instability = math.min(st.instability, K.STUMBLE_DRIVEN_INSTABILITY)
	else
		st.instability = math.Clamp(math.max(st.instability, stumbleRelease(st, now)), 0, 1)
	end

	local pelvisPos = st.pelvis:GetPos()
	local rawVel = st.pelvis:GetVelocity()
	if not isValidNumber(pelvisPos.x) then return end

	if st.push then
		local elapsed = now - st.push.startTime
		if elapsed < st.push.duration then
			local room = math.Clamp(1 - rawVel:Dot(st.push.dir) / st.legSpeed, 0, 1)
			local force = st.push.dir * (cfg.PushPeakForce * st.push.scale * math.sin(elapsed / st.push.duration * math.pi) * room)
			if sanitizeVector(force, nil) then
				st.pelvis:ApplyForceCenter(force)
				st.spine:ApplyForceCenter(force * 0.5)
			end
		else
			st.push = nil
		end
	end

	st.smoothedVelocity = LerpVector(dt * cfg.VelocitySmoothing, st.smoothedVelocity, Vector(rawVel.x, rawVel.y, 0))
	local safeVel = Vector(st.smoothedVelocity.x, st.smoothedVelocity.y, 0)
	local speed = safeVel:Length()
	if speed > cfg.MaxVelocityClamp then
		safeVel = safeVel:GetNormalized() * cfg.MaxVelocityClamp
		speed = cfg.MaxVelocityClamp
	end
	local flatVel = Vector(rawVel.x, rawVel.y, 0)
	local wish = not st.hit and st.profile.steer and wishDir(st.ply)
	if wish then
		wish:Rotate(Angle(0, math.sin((now - st.startTime) * K.STUMBLE_SWAY_RATE + st.swayPhase) * K.STUMBLE_SWAY_ANGLE, 0))
		st.driveDir = LerpVector(math.min(dt * K.STUMBLE_STEER, 1), st.driveDir or wish, wish):GetNormalized()
	elseif flatVel:LengthSqr() > K.START_MIN_SPEED * K.START_MIN_SPEED then
		st.driveDir = flatVel:GetNormalized()
	end
	local moveDir = st.driveDir or st.pushDir
	local carried = moveDir and math.max(flatVel:Dot(moveDir), 0) or 0
	st.carrySpeed = math.max((st.carrySpeed or carried) * (1 - math.min(dt * K.STUMBLE_CARRY_DECAY, 1)), carried)

	if speed < cfg.StationaryThreshold and not st.push then
		st.stillSince = st.stillSince or now
	else
		st.stillSince = nil
	end

	local p = st.profile
	local stepSpeed = math.Clamp(K.STEP_RATE_MIN + speed / K.STEP_RATE_SPEED, K.STEP_RATE_MIN, K.STEP_RATE_MAX) * p.rate
	st.stepSpeed = stepSpeed
	updateFacing(st, safeVel)

	if now - st.lastGroundCheckTime > 0.05 then
		updateGhostPositions(st, ragdoll, speed > cfg.MinMovementSpeed, safeVel)
		st.lastGroundCheckTime = now
	end

	if speed > cfg.MinMovementSpeed then
		st.offBalance = math.min(st.offBalance + dt * p.tip * math.max(speed / st.legSpeed, 1), 1)
	end

	for i = 1, 2 do
		local state = st.legState[i]
		if state.isStepping then
			state.progress = state.progress + dt * (state.stepSpeed or stepSpeed)
			if state.progress >= 1 then
				state.isStepping = false
				state.lastStepTime = now
				st.steps = st.steps + 1
				if st.steps >= st.minSteps and not st.stepsDoneAt then st.stepsDoneAt = now end
				st.footPositions[i] = state.targetPos
				st.lockedFootPositions[i] = state.targetPos
				if moveDir and st.hasGroundContact[i] then
					local cap = p.steer and st.legSpeed or st.carrySpeed
					local room = cap > 1 and math.Clamp(1 - rawVel:Dot(moveDir) / cap, 0, 1) or 0
					st.lungeVel = (st.lungeVel or Vector()) + moveDir * math.min(speed * K.STUMBLE_LUNGE_MUL, K.STUMBLE_LUNGE_MAX) * K.FOOT_PUSHOFF * p.lunge * room
					local plantSide = moveDir:Cross(state.targetPos - pelvisPos).z
					st.spine:AddAngleVelocity(moveDir * math.Clamp(plantSide, -12, 12) * 2 * p.sway)
				end
			else
				local t = state.progress
				local nextPos = LerpVector(t * t * (3 - 2 * t), state.startPos, state.targetPos)
				nextPos.z = nextPos.z + math.sin(t * math.pi) * state.lift
				st.footPositions[i] = nextPos
			end
		elseif speed < cfg.StationaryThreshold then
			if state.isLocked then
				st.footPositions[i] = LerpVector(0.3, st.footPositions[i], st.lockedFootPositions[i])
			else
				state.isLocked = true
				st.lockedFootPositions[i] = st.footPositions[i]
			end
		else
			state.isLocked = false

			local trigger = cfg.StepTriggerForward * p.trigger
			local chain = st.ikChains[i]
			local root = chain and chain.physObjects[1]
			local overreach = IsValid(root) and chain.completeLength * K.STUMBLE_OVERREACH
			local stretched = overreach and st.footPositions[i]:DistToSqr(root:GetPos()) > overreach * overreach
			local otherStepping = st.legState[i == 1 and 2 or 1].isStepping
			local trailing = overreach and moveDir
				and (root:GetPos() - st.footPositions[i]):Dot(moveDir) > chain.completeLength * K.STUMBLE_TRAIL_MUL
			if chain and not otherStepping and (stretched or trailing or st.hasGroundContact[i]
				and st.footPositions[i]:DistToSqr(st.ghostPositions[i]) > trigger * trigger
				and now - state.lastStepTime > cfg.MinStepInterval * p.interval) then
				local lead = stepLead(st, i, safeVel)
				local ideal = stepIdeal(st, i, safeVel, lead)
				ideal.z = st.ghostPositions[i].z
				local target = findStepGround(st, ragdoll, i, ideal, ideal.z, lead)
				if not target and (stretched or trailing) then
					local rootPos = root:GetPos()
					target = findStepGround(st, ragdoll, i, Vector(rootPos.x, rootPos.y, st.footPositions[i].z), st.footPositions[i].z, vector_origin)
				end
				if not target then
					if stretched then
						local rootPos = root:GetPos()
						local trail = st.footPositions[i] - rootPos
						trail:Normalize()
						st.footPositions[i] = rootPos + trail * overreach
						st.lockedFootPositions[i] = st.footPositions[i]
					end
					continue
				end
				if st.steps >= st.minSteps and math.Rand(0, 1) < st.legTrip[i] then
					st.tripLeg = i
					return
				end

				state.isStepping = true
				state.progress = 0
				local footPhys = st.footPhys[i]
				state.startPos = IsValid(footPhys) and footPhys:GetPos() - Vector(0, 0, K.FOOT_ANKLE_HEIGHT) or st.footPositions[i]
				state.targetPos = target
				state.lift = cfg.StepHeight * K.STUMBLE_STEP_LIFT
					* math.Clamp(state.startPos:Distance(target) / K.STUMBLE_LIFT_STRIDE, K.STUMBLE_LIFT_MIN, 1)
				state.stepSpeed = stepSpeed
			end
		end
	end

	if st.lungeVel then
		local share = st.lungeVel * math.min(dt / K.STUMBLE_LUNGE_TIME, 1)
		st.pelvis:AddVelocity(share)
		st.spine:AddVelocity(share * 0.5)
		st.lungeVel:Sub(share)
		if st.lungeVel:LengthSqr() < 1 then st.lungeVel = nil end
	end

	local hips = {}
	for i = 1, 2 do
		local chain = st.ikChains[i]
		hips[i] = chain and ragdoll:GetBonePosition(chain.boneIndices[1])
	end

	local planted = 0
	for i = 1, 2 do
		local chain = st.ikChains[i]
		local target = sanitizeVector(st.footPositions[i], pelvisPos)
		if chain then
			for _, phys in pairs(chain.physObjects) do
				if IsValid(phys) then phys:Wake() end
			end
			local hip = hips[i]
			if hip then
				chain.poleTarget = hip + st.facing * K.KNEE_POLE_FORWARD - vector_up * (chain.completeLength * K.KNEE_POLE_DROP)
				local reach = chain.completeLength * K.LEG_REACH_MUL
				local toFoot = target + Vector(0, 0, K.FOOT_ANKLE_HEIGHT) - hip
				if toFoot:LengthSqr() > reach * reach then
					toFoot:Normalize()
					target = hip + toFoot * reach - Vector(0, 0, K.FOOT_ANKLE_HEIGHT)
				end
			end
			chain:SetTarget(target + Vector(0, 0, K.FOOT_ANKLE_HEIGHT))
			chain:Update(dt)
		end

		local foot = st.footPhys[i]
		if chain and IsValid(foot) then
			local stepping = st.legState[i].isStepping
			local goal = target + Vector(0, 0, K.FOOT_ANKLE_HEIGHT)
			foot:Wake()
			foot:ComputeShadowControl({
				pos = goal,
				angle = foot:GetAngles(),
				secondstoarrive = stepping
					and math.min(K.FOOT_STEP_ARRIVE, 0.5 / (st.legState[i].stepSpeed or stepSpeed))
					or K.FOOT_PLANT_ARRIVE,
				maxspeed = K.FOOT_MAX_SPEED,
				maxspeeddamp = K.FOOT_MAX_SPEED * 2,
				maxangular = 0,
				maxangulardamp = 0,
				dampfactor = 0.8,
				teleportdistance = 0,
				deltatime = dt,
			})
			if not stepping and foot:GetPos():DistToSqr(goal) < K.FOOT_PLANT_DIST * K.FOOT_PLANT_DIST then
				local footPos = foot:GetPos()
				local ground = groundFromTrace(cfg, util.TraceHull({
					start = footPos,
					endpos = footPos - Vector(0, 0, K.FOOT_ANKLE_HEIGHT + K.FOOT_PLANT_DIST),
					mins = K.FOOT_HULL_MINS,
					maxs = K.FOOT_HULL_MAXS,
					mask = MASK_SOLID_BRUSHONLY,
					filter = ragdoll,
				}), footPos, footPos.z - K.FOOT_ANKLE_HEIGHT)
				if ground then planted = planted + 1 end
			end
		end
	end
	local instability = st.instability
	st.spine:AddAngleVelocity(Vector(math.Rand(-1, 1), math.Rand(-1, 1), 0) * K.STUMBLE_WOBBLE * p.wobble * (0.5 + instability) * dt)
	local grounded = planted > 0
	local support = math.min(planted, 1) + (planted > 1 and 0.25 or 0)

	local hold = st.steps < st.minSteps and 1 or 1 - instability ^ K.STUMBLE_CARRY_POW
	hold = hold * math.max(st.vigor, K.STUMBLE_HOLD_VIGOR_FLOOR) * (1 - st.offBalance * p.sag)
	if st.spine:GetAngles():Forward().z < K.FADE_LOST_UPRIGHT then hold = 0 end

	local floorZ = st.hipHeight and fadeGroundZ(ragdoll, pelvisPos)
	if floorZ and now - st.startTime > K.STUMBLE_KNEEL_GRACE and pelvisPos.z - floorZ < st.hipHeight * K.STUMBLE_KNEEL_FRAC then
		st.lowSince = st.lowSince or now
		if now - st.lowSince > K.STUMBLE_KNEEL_TIME then st.kneeling = true end
	else
		st.lowSince = nil
	end

	local groundZ = cfg.Carry > 0 and hold > 0 and floorZ
	if groundZ then
		local gravity = physenv.GetGravity():Length()
		local heightDeficit = groundZ + st.hipHeight - pelvisPos.z
		local accel = gravity + heightDeficit * K.HIP_SUPPORT_SPRING * math.Clamp(cfg.Carry, 0, 1) - rawVel.z * K.HIP_SUPPORT_DAMP
		local lift = Vector(0, 0, math.Clamp(accel * hold, 0, gravity * K.HIP_SUPPORT_MAX_GRAVITY) * dt)
		st.pelvis:AddVelocity(lift)
		st.spine:AddVelocity(lift)
	end

	if hold > 0 then
		local lean = (Lerp(instability, K.STUMBLE_LEAN[1], K.STUMBLE_LEAN[2]) + st.offBalance * p.tipLean) * cfg.Pitch / K.STUMBLE_PITCH_REF
		local leanDir = moveDir or vector_origin
		local want = Vector(leanDir.x * lean, leanDir.y * lean, 1)
		want:Normalize()
		driveFadeSpine(st, want, K.STUMBLE_SPINE_TORQUE * hold, dt)
	end

	if moveDir then
		st.driveSpeed = math.min(math.max(st.driveSpeed + cfg.MomentumGain * dt, flatVel:Dot(moveDir)), cfg.MaxDriveSpeed, st.legSpeed)
		local deficit = st.driveSpeed - rawVel:Dot(moveDir)
		if deficit > 0 and grounded then
			local add = moveDir * math.min(deficit, cfg.DriveAccel * dt) * math.min(support, 1) * p.drive
			st.pelvis:AddVelocity(add)
			st.spine:AddVelocity(add)
		end
	end
end

local function topple(st)
	local vel = st.pelvis:GetVelocity()
	local dir = Vector(vel.x, vel.y, 0)
	if dir:LengthSqr() < K.START_MIN_SPEED * K.START_MIN_SPEED then dir = st.pushDir or st.spine:GetAngles():Forward() end
	dir.z = 0
	if dir:LengthSqr() < 0.01 then return end
	dir = dir:GetNormalized()

	local tripFoot = st.tripLeg and st.footPositions[st.tripLeg]
	if tripFoot then
		local side = tripFoot - st.pelvis:GetPos()
		side.z = 0
		if side:LengthSqr() > 0.01 then dir = (dir + side:GetNormalized() * K.TRIP_SIDE_MUL * 0.25):GetNormalized() end
	end

	st.spine:AddVelocity(dir * K.TOPPLE_PUSH + Vector(0, 0, -K.TOPPLE_DOWN))
	st.pelvis:AddVelocity(dir * K.TOPPLE_PUSH * 0.3)

	local axis = dir:Cross(Vector(0, 0, 1))
	if axis:LengthSqr() > 0.01 then st.spine:AddAngleVelocity(-axis * K.TOPPLE_ROLL) end
end

local function stopStumble(ragdoll, reason)
	local st = stumbling[ragdoll]
	stumbling[ragdoll] = nil
	if not IsValid(ragdoll) then return end

	ragdoll.hgStumbleActive = nil
	if not st then return end

	if IKSystem and IKSystem.RemoveEntityChains then IKSystem.RemoveEntityChains(ragdoll) end
	if not IsValid(st.pelvis) or not IsValid(st.spine) then return end

	if reason == "dive" then
		local dir = IsValid(st.ply) and st.ply:EyeAngles():Forward() or st.driveDir or st.spine:GetAngles():Forward()
		dir = Vector(dir.x, dir.y, 0)
		if dir:LengthSqr() < 0.01 then return end
		local vel = dir:GetNormalized() * K.DIVE_PUSH + Vector(0, 0, K.DIVE_UP)
		st.pelvis:AddVelocity(vel)
		st.spine:AddVelocity(vel * 1.2)
		return
	end

	local falls = reason == "decay" or reason == "trip" or reason == "getup"
	if falls then
		ragdoll.hgWoundGrab = nil
		if IsValid(st.ply) then startCatch(st.ply, ragdoll) end
		topple(st)
		local vel = st.pelvis:GetVelocity()
		local dir = Vector(vel.x, vel.y, 0)
		if dir:LengthSqr() < K.START_MIN_SPEED * K.START_MIN_SPEED then dir = st.pushDir or st.driveDir or st.spine:GetAngles():Forward() end
		dir = Vector(dir.x, dir.y, 0)
		if dir:LengthSqr() > 0.01 then
			falling[ragdoll] = {ply = st.ply, pelvis = st.pelvis, spine = st.spine, head = getBonePhys(ragdoll, "ValveBiped.Bip01_Head1"), dir = dir:GetNormalized(), untilT = CurTime() + K.FALL_LOCK_TIME}
			ragdoll.hgStumbleFalling = true
		end
	end
	if falls or reason == "fell" then triggerCover(ragdoll, K.REACT_COVER_TIME) end
end

local function startStumble(ply, ragdoll)
	local pelvis = getBonePhys(ragdoll, "ValveBiped.Bip01_Pelvis")
	local spine = getBonePhys(ragdoll, "ValveBiped.Bip01_Spine2")
	if not IsValid(pelvis) or not IsValid(spine) then return end

	local org = ply.organism
	local st = {
		ply = ply,
		cfg = readConfig(ragdoll),
		pelvis = pelvis,
		startPos = pelvis:GetPos(),
		spine = spine,
		startTime = CurTime(),
		lastGroundCheckTime = 0,
		smoothedVelocity = pelvis:GetVelocity(),
		ikChains = {},
		steps = 0,
		offBalance = 0,
		footPhys = {getBonePhys(ragdoll, "ValveBiped.Bip01_L_Foot"), getBonePhys(ragdoll, "ValveBiped.Bip01_R_Foot")},
		hipPhys = {getBonePhys(ragdoll, "ValveBiped.Bip01_L_Thigh"), getBonePhys(ragdoll, "ValveBiped.Bip01_R_Thigh")},
		side = vector_origin,
		facing = vector_origin,
		strideMul = 1,
		vigor = vigor(org),
		legTrip = {legTripChance(org, "lleg"), legTripChance(org, "rleg")},
	}

	local hit = ply.hgStumbleHit
	if hit and CurTime() - hit.time < K.HIT_WINDOW then
		st.hit = true
		makePush(st, hit.pos, hit.dir, hit.energy)
		if hg.EuphoriaWoundGrab and math.random() < K.STUMBLE_CLUTCH_CHANCE then
			hg.EuphoriaWoundGrab(ply, ragdoll, hit.pos, hit.dir, K.STUMBLE_HIT_TIME + K.FALL_LOCK_TIME)
		end
	end
	st.swayPhase = math.Rand(0, math.pi * 2)
	st.profile = K.STUMBLE_PROFILES[not st.hit and ragdoll.HGFakeReason == "voluntary" and "will" or "struggle"]
	st.minSteps = math.random(st.profile.minSteps[1], st.profile.minSteps[2])

	local startVel = pelvis:GetVelocity()
	startVel.z = 0
	local startSpeed = startVel:Length()
	if startSpeed > K.START_MIN_SPEED then st.driveDir = startVel / startSpeed end
	if st.hit and st.pushDir then st.driveDir = st.pushDir end
	st.driveSpeed = math.Clamp(startSpeed, st.cfg.MinDriveSpeed, math.max(st.cfg.MaxDriveSpeed, st.cfg.MinDriveSpeed))

	initLegs(st, ragdoll)

	if IKSystem and IKSystem.CreateChain then
		if not limbState(org, "lleg") then
			st.ikChains[1] = IKSystem.CreateChain(ragdoll, K.LIMB_BONES.lleg, "leftLeg", Vector(0, 0, 50), IKSystem.LEG_CONFIG)
		end
		if not limbState(org, "rleg") then
			st.ikChains[2] = IKSystem.CreateChain(ragdoll, K.LIMB_BONES.rleg, "rightLeg", Vector(0, 0, 50), IKSystem.LEG_CONFIG)
		end
	end

	if not (st.ikChains[1] and st.ikChains[2]) then st.minSteps = math.min(st.minSteps, K.STUMBLE_HURT_STEPS) end

	local supportChain = st.ikChains[1] or st.ikChains[2]
	local legReach = supportChain and stepReach(supportChain, math.huge) or K.STUMBLE_LIFT_STRIDE
	st.legSpeed = legReach * 2 * K.STEP_RATE_MAX * st.profile.rate
	local supportRoot = supportChain and supportChain.physObjects[1]
	if IsValid(supportRoot) then
		local legHeight = supportChain.completeLength * K.HIP_SUPPORT_HEIGHT_MUL + K.FOOT_ANKLE_HEIGHT
		st.hipHeight = math.min(st.cfg.HipTargetHeight, legHeight + pelvis:GetPos().z - supportRoot:GetPos().z)
	end

	stumbling[ragdoll] = st
	catching[ragdoll] = nil
	ragdoll.hgStumbleActive = true
	ragdoll.hgStumblePending = nil
end

local function queueStumble(ply, ragdoll)
	local now = CurTime()
	if not (ragdoll.hgStumbleRollAt and now - ragdoll.hgStumbleRollAt < K.START_WINDOW) then
		ragdoll.hgStumbleRollAt = now
		ragdoll.hgStumbleSkip = math.random() < K.STUMBLE_SKIP_CHANCE
	end
	if ragdoll.hgStumbleSkip then
		ragdoll.hgStumblePending = nil
		if euphoriaOn(hg_euphoria_fallcatch) and not (catching[ragdoll] and catching[ragdoll].style) then
			startCatch(ply, ragdoll)
			local cs = catching[ragdoll]
			cs.style = math.random() < K.STUMBLE_SKIP_LIMP_CHANCE and "limp" or "slide"
			cs.slide = cs.style == "slide"
		end
		return
	end
	ragdoll.hgStumblePending = {from = now + K.START_DELAY, untilT = now + K.START_DELAY + K.START_WINDOW}
end

local function isFloppy(ragdoll, org, bone)
	local ragFloppy = ragdoll.hg_floppy_bones
	local orgFloppy = org.fake_floppy_bones
	local fractures = org.open_fractures

	return (ragFloppy and ragFloppy[bone])
		or (orgFloppy and orgFloppy[bone])
		or (fractures and fractures[bone])
		or false
end

local function handBusy(ragdoll, limb)
	local side = K.LIMB_HAND[limb]
	if not side then return false end
	if IsValid(ragdoll[K.HANDS[side].cons]) then return true end
	if ragdoll.hgWoundGrips and ragdoll.hgWoundGrips[side] then return true end
	local wound = ragdoll.hgWoundGrab
	if wound and wound.hand == ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, K.HANDS[side].phys)) then return true end
	local reach = ragdoll.hgEnvReach

	return reach and reach[side] and true or false
end

local function reactBones(mode, org, ragdoll)
	local bones = {}
	local strength = {}
	for _, bone in ipairs(mode.bones) do
		if not isFloppy(ragdoll, org, bone) then bones[#bones + 1] = bone end
	end

	for limb, limbBones in pairs(K.LIMB_BONES) do
		local isLeg = limb == "lleg" or limb == "rleg"
		if isLeg and not mode.legs then continue end
		if not isLeg and mode.arms == false then continue end
		local mul = limbStrength(org, limb)
		if mul <= 0 or handBusy(ragdoll, limb) then continue end

		for index, bone in ipairs(limbBones) do
			if isFloppy(ragdoll, org, bone) then continue end
			bones[#bones + 1] = bone
			strength[bone] = hg.GetLimbEffectiveness(org, limb, index == 1 and "up" or "down")
		end
	end

	return bones, strength
end

local function limbKey(org, ragdoll)
	local floppy = ragdoll.hg_floppy_bones and table.Count(ragdoll.hg_floppy_bones) or 0

	return table.concat({
		hg.GetLimbEffectiveness(org, "larm", "up"), hg.GetLimbEffectiveness(org, "larm", "down"),
		hg.GetLimbEffectiveness(org, "rarm", "up"), hg.GetLimbEffectiveness(org, "rarm", "down"),
		hg.GetLimbEffectiveness(org, "lleg", "up"), hg.GetLimbEffectiveness(org, "lleg", "down"),
		hg.GetLimbEffectiveness(org, "rleg", "up"), hg.GetLimbEffectiveness(org, "rleg", "down"),
		floppy,
		handBusy(ragdoll, "larm") and 1 or 0,
		handBusy(ragdoll, "rarm") and 1 or 0,
	}, "/")
end

local function spawnController(ragdoll)
	local saved = {}
	for i = 0, ragdoll:GetPhysicsObjectCount() - 1 do
		local phys = ragdoll:GetPhysicsObjectNum(i)
		if IsValid(phys) then saved[phys] = {phys:GetMass(), phys:GetInertia()} end
	end

	local ctrl = ents.Create("active_ragdoll_controller")
	if not IsValid(ctrl) then return end
	ctrl:SetModel(K.AR_MODEL)
	ctrl:SetTarget(ragdoll)
	ctrl:SetPos(ragdoll:GetPos())
	ctrl:SetAngles(angle_zero)
	ctrl:Spawn()
	ctrl:Activate()

	for phys, data in pairs(saved) do
		if IsValid(phys) then
			phys:SetMass(data[1])
			phys:SetInertia(data[2])
		end
	end

	return ctrl
end

local function removeReaction(ragdoll)
	local rs = reacting[ragdoll]
	reacting[ragdoll] = nil
	if rs and IsValid(rs.ent) then rs.ent:Remove() end
end

local function bindReactBones(rs, mode, org)
	local bones, strength = reactBones(mode, org, rs.ragdoll)
	rs.ent:SetBoneList(bones)
	rs.ent:SetBoneStrength(strength)
	rs.limbKey = limbKey(org, rs.ragdoll)
	rs.held = nil
end

local function setReactMode(rs, modeName, org)
	if rs.mode == modeName then return end

	if not modeName then
		rs.mode = nil
		rs.weight = 0
		rs.idleSince = CurTime()
		rs.ent:SetControllerEnabled(false)
		return
	end

	local mode = K.REACT_MODES[modeName]
	local seq = rs.ent:LookupSequence(mode.sequences[math.random(#mode.sequences)])
	if not seq or seq == -1 then return end

	if rs.mode then rs.weight = math.min(rs.weight, K.REACT_SWITCH_WEIGHT) end
	bindReactBones(rs, mode, org)
	rs.ent:SetReactionStrength(mode.strength * vigor(org) * rs.weight)
	rs.ent:ResetSequence(seq)
	rs.ent:SetPlaybackRate(mode.rate)
	rs.ent:SetCycle(0)

	rs.mode = modeName
	rs.localInv = nil
	rs.alignAfter = CurTime()
end

local function alignController(rs, pelvis)
	local ctrl = rs.ent
	if not rs.pelvisBone then return end

	if not rs.localInv then
		if CurTime() <= rs.alignAfter then return end
		local boneM = ctrl:GetBoneMatrix(rs.pelvisBone)
		if not boneM then return end
		rs.localInv = (ctrl:GetWorldTransformMatrix():GetInverseTR() * boneM):GetInverseTR()
	end

	local pelvisM = Matrix()
	pelvisM:SetAngles(pelvis:GetAngles())
	ctrl:SetPos(pelvis:GetPos())
	ctrl:SetAngles((pelvisM * rs.localInv):GetAngles())
end

local function writheWanted(ply, ragdoll, pain)
	if not euphoriaOn(hg_euphoria_writhe) or limbControl(ply) then return false end
	if moveControl(ply) and pain < K.WRITHE_OVERRIDE_AGONY then return false end

	local org = ply.organism
	if not org.critical and pain < K.WRITHE_TRIGGER_AGONY then return false end

	return not isUpright(ply, ragdoll)
end

local function writheDrive(ply, org)
	local pain = agony(ply)
	local body = math.max(bodyStrength(org), K.WRITHE_WEAK_FLOOR)

	return (K.WRITHE_BASE + (1 - K.WRITHE_BASE) * pain) * body, body
end

local function wantedReaction(ply, ragdoll)
	if fading[ragdoll] then return end
	local pain = agony(ply)
	if not isAware(ply) then
		if pain > 0 and writheWanted(ply, ragdoll, pain) then return "writhe" end
		return
	end
	if euphoriaOn(hg_euphoria_windmill) and not limbControl(ply) and not hg.KeyDown(ply, IN_USE) then
		if isAirborne(ply, ragdoll) and not ragdoll.hgLeap then return "flail" end
	end
	if hurtCovering(ply) then return "cover" end
	if euphoriaOn(hg_euphoria_windmill) and not limbControl(ply) and not hg.KeyDown(ply, IN_USE) and falling[ragdoll] then return "topple" end
	if stumbling[ragdoll] then return "stumble" end

	if limbControl(ply) then
		ragdoll.hgCoverUntil = nil
		return
	end

	local root = ragdoll:GetPhysicsObject()
	if euphoriaOn(hg_euphoria_tumble) and IsValid(root) and not moveControl(ply) then
		local vel = root:GetVelocity()
		local grounded = groundTrace(ply, ragdoll, K.REACT_AIR_TRACE).Hit
		if grounded and vel.x * vel.x + vel.y * vel.y > K.TUMBLE_SPEED * K.TUMBLE_SPEED then return "tumble" end
	end

	if euphoriaOn(hg_euphoria_cover) then
		if IsValid(root) and root:GetVelocity():LengthSqr() > K.REACT_FAST_SPEED * K.REACT_FAST_SPEED then
			triggerCover(ragdoll, K.REACT_FAST_COVER_TIME)
		end

		if (ragdoll.hgCoverUntil or 0) > CurTime() then return "cover" end
	end

	if writheWanted(ply, ragdoll, pain) then return "writhe" end
end

local function updateWrithe(ply, ragdoll, rs, org, body)
	local now = CurTime()
	if now >= (rs.writheSwitch or 0) then
		if rs.writheSwitch then rs.mode = "stale" end
		rs.writheSwitch = now + math.Rand(K.WRITHE_SWITCH[1], K.WRITHE_SWITCH[2])
	end

	if ragdoll.hgWoundGrab or now < (rs.writheClutchAt or 0) then return end
	rs.writheClutchAt = now + math.Rand(K.WRITHE_CLUTCH_GAP[1], K.WRITHE_CLUTCH_GAP[2]) * (2 - body)
	if hg.EuphoriaWoundGrab and hg.GetHoldWound and hg.GetHoldWound(org, ragdoll) then
		hg.EuphoriaWoundGrab(ply, ragdoll, nil, nil, math.Rand(K.WRITHE_CLUTCH_TIME[1], K.WRITHE_CLUTCH_TIME[2]))
	end
end

local function updateReaction(ply, ragdoll)
	local modeName = wantedReaction(ply, ragdoll)
	local rs = reacting[ragdoll]

	if not rs then
		if not modeName then return end
		local pelvis = getBonePhys(ragdoll, "ValveBiped.Bip01_Pelvis")
		local ctrl = IsValid(pelvis) and spawnController(ragdoll)
		if not ctrl then return end
		rs = {
			ply = ply,
			ragdoll = ragdoll,
			ent = ctrl,
			pelvis = pelvis,
			pelvisBone = ctrl:LookupBone("ValveBiped.Bip01_Pelvis"),
			idleSince = CurTime(),
			weight = 0,
		}
		reacting[ragdoll] = rs
	end

	if not IsValid(rs.ent) or not IsValid(rs.pelvis) then
		removeReaction(ragdoll)
		return
	end

	local now = CurTime()
	local dt = now - (rs.lastUpdate or now)
	rs.lastUpdate = now
	if rs.mode then
		if modeName then
			rs.weight = math.min(rs.weight + dt / K.REACT_BLEND_IN, 1)
		else
			rs.weight = math.max(rs.weight - dt / K.REACT_BLEND_OUT, 0)
		end
	end

	local org = ply.organism
	if K.REACT_MODES[rs.mode] and rs.limbKey ~= limbKey(org, ragdoll) then
		bindReactBones(rs, K.REACT_MODES[rs.mode], org)
	end
	if modeName or rs.weight <= 0 then setReactMode(rs, modeName, org) end

	if not rs.mode then
		if now - rs.idleSince > K.REACT_IDLE_REMOVE then removeReaction(ragdoll) end
		return
	end

	local mode = K.REACT_MODES[rs.mode]
	if not mode then return end
	if rs.mode == modeName or not rs.baseStrength then
		local strength = mode.strength * vigor(org)
		local st = stumbling[ragdoll]
		if rs.mode == "stumble" and st then
			strength = strength * (1 - 0.8 * math.Clamp((now - st.startTime) / stumbleLifetime(st), 0, 1))
		elseif rs.mode == "writhe" then
			local drive, body = writheDrive(ply, org)
			strength = mode.strength * drive
			if modeName == "writhe" then updateWrithe(ply, ragdoll, rs, org, body) end
		end
		rs.baseStrength = strength
	end
	rs.ent:SetReactionStrength(rs.baseStrength * rs.weight)

	local held = (ragdoll.HGFallCoverActive or (ragdoll.hgBraceUntil or 0) > CurTime()) and true or false
	if held ~= rs.held then
		rs.held = held
		rs.ent:SetControllerEnabled(not held)
	end

	alignController(rs, rs.pelvis)
end

hook.Add("KeyPress", "HG_EuphoriaLeapJump", function(ply, key)
	if key == IN_JUMP and ply:OnGround() and not IsValid(ply.FakeRagdoll) then ply.hgLeapJumpAt = CurTime() end
end)

local LEAP_LEGS = {
	{"ValveBiped.Bip01_L_Thigh", "ValveBiped.Bip01_L_Calf", "ValveBiped.Bip01_L_Foot", limb = "lleg"},
	{"ValveBiped.Bip01_R_Thigh", "ValveBiped.Bip01_R_Calf", "ValveBiped.Bip01_R_Foot", limb = "rleg"},
}

local function startLeap(ply, ragdoll)
	local dir = ply:EyeAngles():Forward()
	dir.z = 0
	if dir:LengthSqr() < 0.01 then return end
	dir:Normalize()

	local org = ply.organism
	local legs = {}
	for _, leg in ipairs(LEAP_LEGS) do
		if org and limbState(org, leg.limb) then continue end
		legs[#legs + 1] = {getBonePhys(ragdoll, leg[1]), getBonePhys(ragdoll, leg[2]), getBonePhys(ragdoll, leg[3])}
	end

	ragdoll.hgLeap = {dir = dir, start = CurTime(), untilT = CurTime() + K.LEAP_MAX_TIME, legs = legs}

	timer.Simple(0, function()
		if not IsValid(ragdoll) or not ragdoll.hgLeap then return end
		local power = org and vigor(org) or 1
		local up = Vector(0, 0, 1)
		local torsoVel = (dir * K.LEAP_PUSH + up * K.LEAP_UP) * power
		local pelvis = getBonePhys(ragdoll, "ValveBiped.Bip01_Pelvis")
		local spine = getBonePhys(ragdoll, "ValveBiped.Bip01_Spine2")
		local head = getBonePhys(ragdoll, "ValveBiped.Bip01_Head1")
		if IsValid(pelvis) then pelvis:AddVelocity(torsoVel) end
		if IsValid(spine) then spine:AddVelocity(torsoVel - up * K.LEAP_HEAD_DIP * 0.5 * power) end
		if IsValid(head) then head:AddVelocity(torsoVel - up * K.LEAP_HEAD_DIP * power) end

		local legVel = (up * K.LEAP_LEG_LIFT - dir * K.LEAP_LEG_BACK) * power
		for _, leg in ipairs(ragdoll.hgLeap.legs) do
			for i = 1, 3 do
				if IsValid(leg[i]) then leg[i]:AddVelocity(legVel * (i / 3)) end
			end
		end
	end)
end

hook.Add("Fake", "HG_EuphoriaStumble", function(ply, ragdoll)
	if not IsValid(ragdoll) then return end

	ragdoll.hgLeap = nil
	if ragdoll.HGFakeReason == "voluntary" and not ply:OnGround() and ply.hgLeapJumpAt and CurTime() - ply.hgLeapJumpAt < K.LEAP_JUMP_WINDOW then
		ply.hgLeapJumpAt = nil
		startLeap(ply, ragdoll)
		if ragdoll.hgLeap then return end
	end

	if euphoriaOn(hg_euphoria_fallcatch) then startCatch(ply, ragdoll) end
	if euphoriaOn(hg_euphoria_getup_stumble) then queueStumble(ply, ragdoll) end
end)

hook.Add("Think", "HG_EuphoriaLeap", function()
	local now = CurTime()
	local dt = FrameTime()
	for _, ply in player.Iterator() do
		local ragdoll = ply.FakeRagdoll
		if not IsValid(ragdoll) then continue end
		local leap = ragdoll.hgLeap
		if not leap then continue end

		local pelvis = getBonePhys(ragdoll, "ValveBiped.Bip01_Pelvis")
		local landed = now - leap.start > K.LEAP_MIN_TIME and groundTrace(ply, ragdoll, K.LEAP_LAND_TRACE).Hit
		if now > leap.untilT or landed or not IsValid(pelvis) or not ply:Alive() or IsValid(ragdoll.ConsLH) or IsValid(ragdoll.ConsRH) then
			ragdoll.hgLeap = nil
			continue
		end
		if limbControl(ply) or (ply.organism and ply.organism.otrub) then continue end

		local pelvisPos = pelvis:GetPos()
		local pelvisVel = pelvis:GetVelocity()
		local k = math.min(dt * K.LEAP_HOLD_RATE, 1)
		local maxStep = K.LEAP_HOLD_MAX * dt
		for _, leg in ipairs(leap.legs) do
			for i = 2, 3 do
				local phys = leg[i]
				if not IsValid(phys) then continue end
				local reach = K.LEAP_LEG_REACH * (i - 1) * 0.5
				local target = pelvisPos - leap.dir * reach + Vector(0, 0, K.LEAP_LEG_RAISE)
				local dv = ((target - phys:GetPos()) * K.LEAP_HOLD_RATE + pelvisVel - phys:GetVelocity()) * k
				local len = dv:Length()
				if len > maxStep then dv:Mul(maxStep / len) end
				phys:AddVelocity(dv)
			end
		end
	end
end)

hook.Add("Fake Up", "HG_EuphoriaStumble", function(ply, ragdoll)
	if not IsValid(ragdoll) then return end
	ragdoll.hgLeap = nil
	falling[ragdoll] = nil
	catching[ragdoll] = nil
	ragdoll.hgStumbleFalling = nil
	fading[ragdoll] = nil
	ragdoll.hgHeadshotFade = nil
	stopStumble(ragdoll)
	removeReaction(ragdoll)
	ragdoll.hgReflexGrab = nil
	ragdoll.hgEnvReach = nil
end)

local function hitEnergy(dmgInfo)
	for _, entry in ipairs(K.ENERGY_TYPES) do
		if dmgInfo:IsDamageType(entry[1]) then return dmgInfo:GetDamage() * entry[2] end
	end
	return 0
end

local function addHitEnergy(ply, energy, flatDir)
	local now = CurTime()
	local acc = ply.hgHitEnergy
	if not acc then
		acc = {energy = 0, pushed = 0, dir = Vector(0, 0, 0), time = now}
		ply.hgHitEnergy = acc
	end

	local keep = math.Clamp(1 - (now - acc.time) / K.ENERGY_WINDOW, 0, 1)
	acc.energy = acc.energy * keep + energy
	acc.pushed = acc.pushed * keep
	acc.dir:Mul(keep)
	if flatDir then acc.dir:Add(flatDir * energy) end
	acc.time = now

	return acc
end

local function takePush(acc, amount, cap)
	amount = math.min(amount, math.max(cap - acc.pushed, 0))
	acc.pushed = acc.pushed + amount
	return amount
end

local function knockDown(ply)
	local acc = ply.hgHitEnergy
	if acc.knockdown then return end
	acc.knockdown = true
	if hg.ChatLog and hg.ChatLog.FallCause then hg.ChatLog.FallCause(ply, "blow") end

	timer.Simple(0, function()
		if not IsValid(ply) then return end
		acc.knockdown = nil
		if not ply:Alive() or IsValid(ply.FakeRagdoll) then return end

		hg.Fake(ply)
		local ragdoll = ply.FakeRagdoll
		if not IsValid(ragdoll) or acc.dir:LengthSqr() < 0.01 then return end

		local fling = math.min(acc.energy * K.ENERGY_FLING, K.ENERGY_FLING_MAX)
		local vel = Vector(acc.dir.x, acc.dir.y, 0):GetNormalized() * fling
		for i = 0, ragdoll:GetPhysicsObjectCount() - 1 do
			local phys = ragdoll:GetPhysicsObjectNum(i)
			if IsValid(phys) then phys:AddVelocity(vel) end
		end
	end)
end

local function brokenBones(org)
	return {
		pelvis = (org.pelvis or 0) >= 1,
		chest = (org.chest or 0) >= 1,
		lleg = hg.IsLimbFractured(org, "lleg"),
		rleg = hg.IsLimbFractured(org, "rleg"),
		larm = hg.IsLimbFractured(org, "larm"),
		rarm = hg.IsLimbFractured(org, "rarm"),
	}
end

hook.Add("PreHomigradDamage", "HG_StumbleBreakSnapshot", function(ply, dmgInfo, hitgroup)
	if not IsValid(ply) or not ply:IsPlayer() or not ply.organism then return end
	ply.hgBonesBefore = brokenBones(ply.organism)

	local brace = hg.organism.AdrenalineBrace(ply.organism, hitgroup)
	if ply.hgHitBraceAt == CurTime() then brace = math.min(brace, ply.hgHitBrace) end
	ply.hgHitBrace, ply.hgHitBraceAt = brace, CurTime()

	local inflictor = dmgInfo:GetInflictor()
	local contact = IsValid(inflictor) and inflictor.MeleeDamageContact
	if contact and (hitgroup ~= HITGROUP_HEAD or contact.light) then
		ply.hgBodyMeleeAt = CurTime()
	else
		ply.hgDropHitAt = CurTime()
	end
end)

hook.Add("HomigradDamage", "HG_StumbleFreshBreak", function(ply)
	local before = IsValid(ply) and ply:IsPlayer() and ply.hgBonesBefore
	if not before or not ply.organism then return end
	ply.hgBonesBefore = nil

	local chance, breakBone, braced = 0, nil, false
	for bone, broken in pairs(brokenBones(ply.organism)) do
		if broken and not before[bone] then
			local fall = K.FRESH_BREAK_FALL[bone] or 0
			if K.FRESH_BREAK_BRACED[bone] then
				local unbraced = fall
				fall = fall * (1 - hg.organism.AdrenalineBrace(ply.organism))
				if fall < unbraced * 0.9 then braced = true end
			end
			if fall > chance then breakBone = bone end
			chance = math.max(chance, fall)
		end
	end
	if chance <= 0 then return end

	local fresh = ply.hgFreshBreak
	if fresh and CurTime() - fresh.time < K.HIT_WINDOW then
		if fresh.chance > chance then breakBone = fresh.bone end
		chance = math.max(chance, fresh.chance)
		braced = braced or fresh.braced
	end
	ply.hgFreshBreak = {chance = chance, time = CurTime(), bone = breakBone, braced = braced}
end)

local function standingHitReact(ply)
	local pending = ply.hgPendingHitEnergy or 0
	local brace = CurTime() - (ply.hgHitBraceAt or 0) < 0.25 and ply.hgHitBrace or 0
	ply.hgPendingHitEnergy = nil
	local acc = ply.hgHitEnergy
	if not acc or acc.knockdown or not ply:Alive() or IsValid(ply.FakeRagdoll) then return end
	local unbracedEnergy = acc.energy
	acc.energy = math.max(acc.energy - pending * brace, 0)
	if acc.dir:LengthSqr() < 0.01 then return end
	local flatDir = Vector(acc.dir.x, acc.dir.y, 0):GetNormalized()

	local knockdown = hg_hit_knockdown_energy:GetFloat()
	local _, momentum = hg.StaggerMomentum(ply)
	local severity = acc.energy * (1 + momentum * K.MOMENTUM_SEVERITY)
	local shrugsBodyMelee = CurTime() - (ply.hgBodyMeleeAt or 0) < 0.25
		and CurTime() - (ply.hgDropHitAt or 0) >= 0.25
		and not ply:HasTrait("pushover")
	if not shrugsBodyMelee and knockdown > 0 and severity >= knockdown * K.KNOCKDOWN_INSTANT_MUL then
		knockDown(ply)
		return
	end

	local org = ply.organism or {}
	local staggerScale = severity / (knockdown > 0 and knockdown or 100)
	local falls = knockdown > 0 and staggerScale >= 1
	if knockdown > 0 and not falls and staggerScale >= K.FALL_CHANCE_FRAC then
		local chance = (staggerScale - K.FALL_CHANCE_FRAC) / (1 - K.FALL_CHANCE_FRAC) * K.FALL_CHANCE_MAX
		chance = hg.ScaleTripChance and hg.ScaleTripChance(ply, org, chance, true) or chance
		chance = chance + math.max(legTripChance(org, "lleg"), legTripChance(org, "rleg")) * K.FALL_LEG_MUL
		falls = math.random() < chance
	end
	if shrugsBodyMelee then falls = false end

	local fresh = ply.hgFreshBreak
	ply.hgFreshBreak = nil
	local freshBreak = fresh and CurTime() - fresh.time < K.HIT_WINDOW and not falls
		and not (shrugsBodyMelee and K.FRESH_BREAK_BRACED[fresh.bone])
		and math.random() < fresh.chance

	if hg.ChatLog and hg.ChatLog.FallCause then
		if freshBreak and fresh.bone then hg.ChatLog.FallCauseBone(ply, fresh.bone) elseif falls then hg.ChatLog.FallCause(ply, "blow") end
	end

	if falls or freshBreak then
		local delay = math.Rand(K.STAGGER_FALL_DELAY[1], K.STAGGER_FALL_DELAY[2]) / (1 + momentum)
		if freshBreak then delay = delay * K.FRESH_BREAK_DELAY_MUL end
		if not hg.StartStagger(ply, flatDir, 1, delay) then knockDown(ply) end
		return
	end

	if fresh and CurTime() - fresh.time < K.HIT_WINDOW and not falls and not freshBreak then
		if fresh.braced then
			hg.organism.AnnounceBrace(org, "break")
		elseif hg.ChatLog and hg.ChatLog.BreakHeld then
			hg.ChatLog.BreakHeld(ply, fresh.bone)
		end
	end

	if brace > 0 and knockdown > 0 and unbracedEnergy * (1 + momentum * K.MOMENTUM_SEVERITY) >= knockdown * K.FALL_CHANCE_FRAC and unbracedEnergy > acc.energy then
		hg.organism.AnnounceBrace(org)
	end

	if staggerScale >= K.HIT_STAGGER_MIN_FRAC then
		hg.StartStagger(ply, flatDir, math.Clamp(staggerScale, K.HIT_STAGGER_POWER_MIN, 1))
	end
end

hook.Add("EntityTakeDamage", "HG_EuphoriaStumbleHit", function(ent, dmgInfo)
	if not hg_selfpreservation:GetBool() or not IsValid(ent) then return end

	local ply
	if ent:IsPlayer() then
		if IsValid(ent.FakeRagdoll) then return end
		ply = ent
	elseif ent:IsRagdoll() then
		ply = hg.RagdollOwner(ent)
		if IsValid(ply) and ply.FakeRagdoll ~= ent then return end
	end
	if not IsValid(ply) or not ply:Alive() then return end

	if bit.band(dmgInfo:GetDamageType(), DMG_FALL + DMG_CRUSH + DMG_BURN + DMG_POISON + DMG_DROWN) ~= 0 then return end

	local dir = dmgInfo:GetDamageForce()
	if dir:LengthSqr() <= 1 then
		local attacker = dmgInfo:GetAttacker()
		dir = IsValid(attacker) and ply:GetPos() - attacker:GetPos() or nil
	end

	local flatDir = dir and Vector(dir.x, dir.y, 0)
	if flatDir and flatDir:LengthSqr() > 0.01 then flatDir:Normalize() else flatDir = nil end

	local energy = hitEnergy(dmgInfo)
	local acc = addHitEnergy(ply, energy, flatDir)
	local dmg = dmgInfo:GetDamage()
	ply.hgStumbleHit = {pos = dmgInfo:GetDamagePosition(), dir = dir, dmg = dmg, energy = acc.energy, time = CurTime()}

	local ragdoll = ply.FakeRagdoll
	if not IsValid(ragdoll) then
		if energy <= 0 or not flatDir or acc.knockdown then return end

		ply.hgPendingHitEnergy = (ply.hgPendingHitEnergy or 0) + energy
		local push = takePush(acc, energy * K.ENERGY_PLAYER_PUSH, K.ENERGY_PLAYER_PUSH_MAX)
		if push > 0 then ply:SetVelocity(flatDir * push) end

		if ply.hgStaggerHitPending then return end
		ply.hgStaggerHitPending = true
		timer.Simple(0, function()
			if not IsValid(ply) then return end
			ply.hgStaggerHitPending = nil
			standingHitReact(ply)
		end)
		return
	end

	if energy > 0 and flatDir then
		local push = takePush(acc, energy * K.ENERGY_RAG_PUSH, K.ENERGY_RAG_PUSH_MAX)
		if push > 0 then
			local pelvis = getBonePhys(ragdoll, "ValveBiped.Bip01_Pelvis")
			local spine = getBonePhys(ragdoll, "ValveBiped.Bip01_Spine2")
			if IsValid(pelvis) then pelvis:AddVelocity(flatDir * push) end
			if IsValid(spine) then spine:AddVelocity(flatDir * push * 0.5) end
		end
	end

	if math.max(dmg, acc.energy) < K.HIT_MIN_DMG then return end

	if not euphoriaOn(hg_euphoria_getup_stumble) then return end

	local st = stumbling[ragdoll]
	if st then
		makePush(st, ply.hgStumbleHit.pos, dir, acc.energy)
	else
		queueStumble(ply, ragdoll)
	end
end)

local function armControl(ply)
	return limbControl(ply) or moveControl(ply)
		or hg.KeyDown(ply, IN_SPEED) or hg.KeyDown(ply, IN_WALK) or hg.KeyDown(ply, IN_USE)
end

local function handPhys(ragdoll, hand)
	return ragdoll:GetPhysicsObjectNum(hg.realPhysNum(ragdoll, hand.phys))
end

local function handFree(ply, ragdoll, org, side, hand)
	if limbStrength(org, hand.limb) <= 0 or IsValid(ragdoll[hand.cons]) then return false end
	local phys = handPhys(ragdoll, hand)
	if not IsValid(phys) then return false end
	local wound, wall = ragdoll.hgWoundGrab, ragdoll.hgWallGrab
	if wound and wound.hand == phys or wall and wall.hand == phys then return false end
	if side ~= "r" then return true end
	local wep = ply:GetActiveWeapon()

	return not (IsValid(wep) and (ishgweapon(wep) or wep.ismelee2))
end

local function findHoldPoint(ply, ragdoll, handPos, moveDir)
	local best, bestScore
	for _, dir in ipairs(K.HOLD_DIRS) do
		if dir:Dot(moveDir) < K.HOLD_DIR_MIN_DOT then continue end
		local tr = util.TraceLine({
			start = handPos,
			endpos = handPos + dir * K.HOLD_SEARCH_RADIUS,
			filter = {ply, ragdoll},
			mask = MASK_SOLID,
		})
		if not tr.Hit or tr.HitSky then continue end
		if tr.Fraction * K.HOLD_SEARCH_RADIUS < K.HOLD_MIN_DIST then continue end
		local ent = tr.Entity
		if IsValid(ent) and (ent:IsPlayer() or ent:IsNPC() or ent:IsRagdoll()) then continue end

		local score = 1 - tr.Fraction
		if not bestScore or score > bestScore then best, bestScore = tr, score end
	end

	return best
end

local function clearReach(ragdoll, side)
	ragdoll.hgEnvReach[side] = nil
	ragdoll.hgEnvCooldown = ragdoll.hgEnvCooldown or {}
	ragdoll.hgEnvCooldown[side] = CurTime() + K.HOLD_COOLDOWN
end

local function releaseHoldEnv(ragdoll)
	ragdoll.hgReflexGrab = nil
	ragdoll.hgEnvReach = nil
end

local function updateHeldHand(ragdoll, reach, side, hand, now)
	local reflex = ragdoll.hgReflexGrab
	local holding = (reflex[side] or 0) > now
	local welded = IsValid(ragdoll[hand.cons])
	if holding and (welded or now - reach.grabAt < K.HOLD_CONFIRM_TIME) then return end

	reflex[side] = nil
	clearReach(ragdoll, side)
end

local function updateReachingHand(ragdoll, org, reach, side, hand, now)
	local phys = handPhys(ragdoll, hand)
	local armMul = limbStrength(org, hand.limb)
	if now > reach.untilT or not IsValid(phys) or armMul <= 0 then
		clearReach(ragdoll, side)
		return
	end

	local distSqr = phys:GetPos():DistToSqr(reach.pos)
	if distSqr > K.HOLD_GIVE_UP_DIST * K.HOLD_GIVE_UP_DIST then
		clearReach(ragdoll, side)
		return
	end

	local vig = vigor(org)
	if distSqr < K.HOLD_GRAB_DIST * K.HOLD_GRAB_DIST then
		reach.grabAt = now
		ragdoll.hgReflexGrab[side] = now + math.Rand(K.HOLD_TIME_MIN, K.HOLD_TIME_MAX) * math.max(vig, K.DECAY_VIGOR_FLOOR)
		return
	end

	local mul = armMul * vig
	hg.ShadowControl(ragdoll, hand.phys, K.HOLD_REACH_SS, nil, nil, nil, reach.pos, K.HOLD_REACH_SPEED * mul, K.HOLD_REACH_DAMP * mul)
end

local function updateIdleHand(ply, ragdoll, org, side, hand, now, moveDir)
	local cooldown = ragdoll.hgEnvCooldown
	if cooldown and (cooldown[side] or 0) > now then return end
	if not handFree(ply, ragdoll, org, side, hand) then return end

	local tr = findHoldPoint(ply, ragdoll, handPhys(ragdoll, hand):GetPos(), moveDir)
	if not tr then return end

	ragdoll.hgEnvReach[side] = {pos = tr.HitPos + tr.HitNormal * K.HOLD_SURFACE_OFFSET, untilT = now + K.HOLD_REACH_TIME}
end

local function updateHoldEnv(ply, ragdoll)
	if not euphoriaOn(hg_euphoria_holdenv) or not isAware(ply) or armControl(ply) or moveControl(ply) or ragdoll.HGFallCoverActive or stumbling[ragdoll] or hurtCovering(ply) then
		releaseHoldEnv(ragdoll)
		return
	end

	local now = CurTime()
	local org = ply.organism
	ragdoll.hgEnvReach = ragdoll.hgEnvReach or {}
	ragdoll.hgReflexGrab = ragdoll.hgReflexGrab or {}

	local root = ragdoll:GetPhysicsObject()
	local vel = IsValid(root) and root:GetVelocity() or vector_origin
	local moveDir = Vector(vel.x, vel.y, 0)
	local moving = moveDir:LengthSqr() > K.HOLD_MIN_SPEED * K.HOLD_MIN_SPEED
	if moving then moveDir:Normalize() end
	if not moving then
		ragdoll.hgEnvKlepto = nil
	elseif ragdoll.hgEnvKlepto == nil then
		ragdoll.hgEnvKlepto = ragdoll.hgTripCatch and true or math.random() < K.HOLD_GRAB_CHANCE
	end
	local search = moving and ragdoll.hgEnvKlepto and (ragdoll.hgEnvNextSearch or 0) <= now
	if search then ragdoll.hgEnvNextSearch = now + K.HOLD_SEARCH_INTERVAL end

	for side, hand in pairs(K.HANDS) do
		local reach = ragdoll.hgEnvReach[side]
		if reach and reach.grabAt then
			updateHeldHand(ragdoll, reach, side, hand, now)
		elseif reach then
			updateReachingHand(ragdoll, org, reach, side, hand, now)
		elseif search then
			updateIdleHand(ply, ragdoll, org, side, hand, now, moveDir)
		end
	end
end

local function updateBrace(ply, ragdoll)
	if not euphoriaOn(hg_euphoria_brace) or not isAware(ply) or limbControl(ply) or moveControl(ply) or stumbling[ragdoll] then return end
	if catching[ragdoll] and catching[ragdoll].style == "limp" then return end
	if ragdoll.HGFallCoverActive or isAirborne(ply, ragdoll) then return end

	local spine = getBonePhys(ragdoll, "ValveBiped.Bip01_Spine2")
	if not IsValid(spine) then return end
	local vel = spine:GetVelocity()
	if vel.z > -K.BRACE_MIN_FALL then return end

	local from = spine:GetPos()
	local flat = Vector(vel.x, vel.y, 0)
	local tr = util.TraceLine({
		start = from,
		endpos = from + flat * K.BRACE_LEAD - Vector(0, 0, K.BRACE_TRACE),
		filter = {ply, ragdoll},
		mask = MASK_SOLID,
	})
	if not tr.Hit or tr.HitSky or tr.HitNormal.z < 0.5 then return end

	local side = flat:LengthSqr() > 1 and flat:GetNormalized():Cross(Vector(0, 0, 1)) or spine:GetAngles():Right()
	local org = ply.organism
	local vig = math.max(vigor(org), K.DECAY_VIGOR_FLOOR)
	local braced = false
	for sideKey, hand in pairs(K.HANDS) do
		if not handFree(ply, ragdoll, org, sideKey, hand) then continue end
		local mul = limbStrength(org, hand.limb) * vig
		if mul <= 0 then continue end
		local target = tr.HitPos + tr.HitNormal * K.BRACE_LIFT + side * (sideKey == "l" and -K.BRACE_SPREAD or K.BRACE_SPREAD)
		hg.ShadowControl(ragdoll, hand.phys, K.BRACE_SS, nil, nil, nil, target, K.BRACE_SPEED * mul, K.BRACE_DAMP * mul)
		braced = true
	end
	if braced then ragdoll.hgBraceUntil = CurTime() + K.BRACE_HOLD end
end

local function bodyFacing(ragdoll)
	local left = getBonePhys(ragdoll, "ValveBiped.Bip01_L_Thigh")
	local right = getBonePhys(ragdoll, "ValveBiped.Bip01_R_Thigh")
	if not IsValid(left) or not IsValid(right) then return end
	local side = left:GetPos() - right:GetPos()
	side.z = 0
	if side:LengthSqr() < 1 then return end
	side:Normalize()

	return side:Cross(vector_up)
end

local function legsCanCatch(org)
	return limbStrength(org, "lleg") > K.CATCH_LEG_MIN and limbStrength(org, "rleg") > K.CATCH_LEG_MIN
end

local function catchHead(ragdoll, yaw, pitch, power)
	local ang = Angle(pitch, yaw, 0)
	ang:RotateAroundAxis(ang:Forward(), 90)
	ang:RotateAroundAxis(ang:Up(), 90)
	hg.ShadowControl(ragdoll, 10, K.HEAD_UP_SS, ang, K.HEAD_UP_TORQUE * power, K.HEAD_UP_DAMP)
end

local function catchLegs(ragdoll, yaw, power)
	local base = Angle(0, yaw, 0)
	local right, fwd, up = base:Right(), base:Forward(), base:Up()
	for _, leg in ipairs(K.CATCH_LEGS) do
		local thigh = Angle(0, yaw, 0)
		thigh:RotateAroundAxis(right, leg.lift)
		thigh:RotateAroundAxis(fwd, -40)
		thigh:RotateAroundAxis(up, -70)
		local calf = Angle(thigh.p, thigh.y, thigh.r)
		calf:RotateAroundAxis(right, -90)
		hg.ShadowControl(ragdoll, leg.thigh, K.CATCH_LEG_SS, thigh, K.CATCH_THIGH_TORQUE * power, K.CATCH_THIGH_DAMP)
		hg.ShadowControl(ragdoll, leg.calf, K.CATCH_LEG_SS, calf, K.CATCH_CALF_TORQUE * power, K.CATCH_CALF_DAMP)
	end
end

local function updateSelfPreserve(ply, ragdoll)
	local st = stumbling[ragdoll]
	local cs = catching[ragdoll]
	if not (st or cs or falling[ragdoll]) or not euphoriaOn(hg_euphoria_fallcatch) then return end
	if not isAware(ply) or limbControl(ply) or hg.KeyDown(ply, IN_USE) then return end
	if ragdoll.isSliding or ragdoll.isDropkicking or ragdoll.hgGetUp or ragdoll.fakeKickCharge then return end

	local now = CurTime()
	local upright = isUpright(ply, ragdoll)
	if cs and not st then
		cs.downSince = not upright and (cs.downSince or now) or nil
		if now > cs.untilT or cs.downSince and now - cs.downSince > K.CATCH_SETTLE then
			catching[ragdoll] = nil
			cs = nil
		end
	end
	if not (st or cs or falling[ragdoll]) then return end

	local facing = st and st.facing:LengthSqr() > 0.5 and st.facing or bodyFacing(ragdoll)
	local spine = getBonePhys(ragdoll, "ValveBiped.Bip01_Spine2")
	if not facing or not IsValid(spine) then return end

	local vel = spine:GetVelocity()
	local along = vel.x * facing.x + vel.y * facing.y
	if cs and not cs.dir and math.abs(along) > K.CATCH_DIR_SPEED then cs.dir = along < 0 and "back" or "front" end
	local back = cs and cs.dir == "back" or not (cs and cs.dir) and along < -K.CATCH_DIR_SPEED

	local org = ply.organism
	local power = math.max(vigor(org), K.DECAY_VIGOR_FLOOR)
	local yaw = facing:Angle().y
	local limp = cs and cs.style == "limp"
	if not limp then catchHead(ragdoll, yaw, back and K.CATCH_HEAD_TUCK or K.HEAD_UP_PITCH, power) end
	if st or not cs or not cs.dir then return end

	if back then
		local committed = ragdoll.hgStumblePending and canStumble(ply, ragdoll) and hasMomentum(ply, ragdoll)
		if upright and not falling[ragdoll] and not committed and now - cs.start < K.CATCH_FLOP_TIME then
			spine:AddVelocity(facing * (-K.CATCH_FLOP_PUSH * FrameTime()))
		end
		if not limp and legsCanCatch(org) then catchLegs(ragdoll, yaw, power) end
	elseif cs.slide and not limp and legsCanCatch(org) then
		catchLegs(ragdoll, yaw, power)
	end
end

local function stumbleEndReason(ply, ragdoll, st)
	if not euphoriaOn(hg_euphoria_getup_stumble) then return "off" end
	if not IsValid(ragdoll) or not IsValid(ply) or ply.FakeRagdoll ~= ragdoll then return "gone" end
	if not IsValid(st.pelvis) or not IsValid(st.spine) or not canStumble(ply, ragdoll) then return "gone" end
	if st.tripLeg then return "trip" end
	if st.kneeling then return "decay" end
	if st.hit or not st.profile.steer then
		local travel = st.pelvis:GetPos() - st.startPos
		if travel.x * travel.x + travel.y * travel.y > K.STUMBLE_MAX_TRAVEL * K.STUMBLE_MAX_TRAVEL then return "decay" end
	end

	local now = CurTime()
	local elapsed = now - st.startTime
	if elapsed > K.STUMBLE_INTENT_GRACE then
		if hg.KeyDown(ply, IN_JUMP) and not hg.KeyDown(ply, IN_USE) then return "dive" end
	end
	if stumbleRelease(st, now) >= 1 then return "decay" end
	if st.stillSince and now - st.stillSince > K.STILL_GRACE then return "decay" end

	st.vigor = vigor(ply.organism)
	if elapsed >= K.STUMBLE_FALL_GRACE and not isUpright(ply, ragdoll) then return "fell" end
	if st.steps < st.minSteps and elapsed < K.STUMBLE_MIN_STEP_TIMEOUT then return end
	if elapsed >= stumbleLifetime(st) then return "decay" end
end

hook.Add("Should Fake Up", "HG_EuphoriaStumble", function(ply)
	local ragdoll = ply.FakeRagdoll
	if not IsValid(ragdoll) then return end
	if falling[ragdoll] then return false end
	if not stumbling[ragdoll] then return end
	stopStumble(ragdoll, "getup")
	return false
end)

local function stopFalling(ragdoll)
	falling[ragdoll] = nil
	if IsValid(ragdoll) then ragdoll.hgStumbleFalling = nil end
end

local function updateFalling(ragdoll, fs)
	local ply = fs.ply
	if not IsValid(ragdoll) or not IsValid(ply) or ply.FakeRagdoll ~= ragdoll or not IsValid(fs.pelvis) or not IsValid(fs.spine) then
		stopFalling(ragdoll)
		return
	end
	if CurTime() > fs.untilT or not isUpright(ply, ragdoll) then
		stopFalling(ragdoll)
		return
	end

	local dt = FrameTime()
	local weight = massMul(ragdoll)
	fs.spine:AddVelocity(fs.dir * K.FALL_FOLLOW_PUSH * weight * dt)
	fs.pelvis:AddVelocity(Vector(0, 0, -K.FALL_BUCKLE * weight * dt))
	if IsValid(fs.head) then
		fs.head:AddVelocity((fs.dir * K.FALL_HEAD_PUSH + Vector(0, 0, -K.FALL_HEAD_DOWN)) * weight * dt)
	end
end

local function removeDying(ragdoll)
	local ds = dying[ragdoll]
	dying[ragdoll] = nil
	if ds and IsValid(ds.ent) then ds.ent:Remove() end
end

local function canDieReacting(org)
	if not org or org.otrub or org.brainfuckv2Posture or org.headamputated then return false end
	if (org.spine3 or 0) >= 1 then return false end

	return vigor(org) >= K.VIGOR_MIN or painAgony(org) >= K.WRITHE_MIN_AGONY
end

local function deathDrive(org)
	local pain = painAgony(org)

	return math.max(vigor(org), pain > 0 and K.WRITHE_BASE + (1 - K.WRITHE_BASE) * pain or 0)
end

local function startDeathThroes(ragdoll, org)
	removeReaction(ragdoll)
	removeDying(ragdoll)

	local pelvis = getBonePhys(ragdoll, "ValveBiped.Bip01_Pelvis")
	local ctrl = IsValid(pelvis) and spawnController(ragdoll)
	if not ctrl then return end

	local mode = K.REACT_MODES.writhe
	local seq = ctrl:LookupSequence(mode.sequences[math.random(#mode.sequences)])
	if not seq or seq == -1 then
		ctrl:Remove()
		return
	end

	local bones, strength = reactBones(mode, org, ragdoll)
	ctrl:SetBoneList(bones)
	ctrl:SetBoneStrength(strength)
	ctrl:SetReactionStrength(0)
	ctrl:ResetSequence(seq)
	ctrl:SetPlaybackRate(mode.rate)
	ctrl:SetCycle(0)

	local now = CurTime()
	dying[ragdoll] = {
		ent = ctrl,
		pelvis = pelvis,
		pelvisBone = ctrl:LookupBone("ValveBiped.Bip01_Pelvis"),
		alignAfter = now,
		startTime = now,
		strength = K.DEATH_STRENGTH * deathDrive(org),
	}
end

local function updateDying(ragdoll, ds)
	if not IsValid(ragdoll) or not IsValid(ds.ent) or not IsValid(ds.pelvis) then
		removeDying(ragdoll)
		return
	end

	local t = CurTime() - ds.startTime
	local frac = t / K.DEATH_TIME
	if frac >= 1 then
		removeDying(ragdoll)
		return
	end

	ds.ent:SetReactionStrength(ds.strength * (1 - frac) ^ K.DEATH_FADE_POW * math.min(t / K.REACT_BLEND_IN, 1))
	alignController(ds, ds.pelvis)
end

local function stopFade(ragdoll)
	local fs = fading[ragdoll]
	fading[ragdoll] = nil
	if not IsValid(ragdoll) then return end
	ragdoll.hgHeadshotFade = nil
	if fs and fs.posture then
		local now = CurTime()
		posing[ragdoll] = {posture = fs.posture, startTime = now, untilT = now + K.FADE_FREEZE_ARMS_AFTER}
	end
end

local function driveFreezeArms(ragdoll, posture, strength)
	if strength <= 0 or not hg.brainfuckv2 or not hg.brainfuckv2.DriveUpper then return end
	hg.brainfuckv2.DriveUpper(ragdoll, posture, K.FADE_FREEZE_ARM_TORQUE * strength, K.FADE_FREEZE_TREMOR * strength)
end

local function updatePosing(ragdoll, ps)
	local now = CurTime()
	if not IsValid(ragdoll) or now >= ps.untilT or ragdoll.brainfuckv2PoseStart or ragdoll.noHead or ragdoll.headexploded then
		posing[ragdoll] = nil
		return
	end

	driveFreezeArms(ragdoll, ps.posture, (1 - (now - ps.startTime) / (ps.untilT - ps.startTime)) ^ K.FADE_FREEZE_ARMS_POW)
end

local function freezePosture(org, posture)
	if posture == "decorticate" or posture == "decerebrate" then return posture end
	posture = org and org.brainfuckv2Posture
	if posture == "decorticate" or posture == "decerebrate" then return posture end

	return math.random() < 0.5 and "decorticate" or "decerebrate"
end

local function isFatalHeadshot(ply, ragdoll, org)
	if not org or org.headamputated or (org.brain or 0) < hg.organism.BRAIN_DEATH then return false end

	return not (ragdoll.noHead or ragdoll.headexploded or ragdoll.headExplodePending or ply.headExplodePending)
end

local function fadeDir(ply, ragdoll)
	local root = ragdoll:GetPhysicsObject()
	local vel = IsValid(root) and root:GetVelocity() or Vector()
	vel.z = 0
	if vel:LengthSqr() > K.START_MIN_SPEED * K.START_MIN_SPEED then return vel:GetNormalized() end

	local hit = ply.hgStumbleHit
	if hit and hit.dir and CurTime() - hit.time < K.HIT_WINDOW then
		local hitDir = Vector(hit.dir.x, hit.dir.y, 0)
		if hitDir:LengthSqr() > 0.01 then return hitDir:GetNormalized() end
	end

	local aim = ply:GetAimVector()
	aim.z = 0
	if aim:LengthSqr() < 0.01 then return ragdoll:GetForward() end

	return aim:GetNormalized()
end

local fadeSpans = {freeze = K.FADE_FREEZE_TIME, kneel = K.FADE_KNEEL_TIME, stagger = K.FADE_STAGGER_TIME, jerk = K.FADE_JERK_TIME}

local function pickFadeStyle(weights)
	local total = 0
	for _, w in pairs(weights) do total = total + w end
	local roll = math.Rand(0, total)
	for name, w in SortedPairs(weights) do
		roll = roll - w
		if roll <= 0 then return name end
	end

	return "stagger"
end

local function startFadeClutch(ragdoll, org, fs)
	if not hg.EuphoriaHeadClutch or not org then return end
	local head = getBonePhys(ragdoll, "ValveBiped.Bip01_Head1")
	if not IsValid(head) then return end
	local span = fs.jerk and fs.jerkAt or math.Rand(K.FADE_CLUTCH_SPAN[1], K.FADE_CLUTCH_SPAN[2])
	hg.EuphoriaHeadClutch(ragdoll, org, head:GetPos(), fs.duration * span, K.FADE_CLUTCH_DRIVE)
end

local function startHeadshotFade(ply, ragdoll, style, posture)
	local pelvis = getBonePhys(ragdoll, "ValveBiped.Bip01_Pelvis")
	local spine = getBonePhys(ragdoll, "ValveBiped.Bip01_Spine2")
	if not IsValid(pelvis) or not IsValid(spine) or not isUpright(ply, ragdoll) then return end

	local groundZ = fadeGroundZ(ragdoll, pelvis:GetPos())
	if not groundZ then return end
	local height = pelvis:GetPos().z - groundZ
	if height < K.FADE_MIN_HEIGHT then return end

	removeDying(ragdoll)
	removeReaction(ragdoll)
	stopStumble(ragdoll)
	falling[ragdoll] = nil
	posing[ragdoll] = nil
	ragdoll.hgStumbleFalling = nil
	ragdoll.hgStumblePending = nil

	style = style or pickFadeStyle(K.FADE_STYLE_WEIGHTS)
	local span = fadeSpans[style]
	local dir = fadeDir(ply, ragdoll)
	local freeze = style == "freeze"
	local jerk = style == "jerk"
	local org = ragdoll.organism or ply.organism
	local clutch = not freeze and math.random() < K.FADE_CLUTCH_CHANCE
	local duration = math.Rand(span[1], span[2])
	if clutch and style == "stagger" then duration = duration * K.FADE_STAGGER_CLUTCH_STRETCH end
	local now = CurTime()
	local fs = {
		pelvis = pelvis,
		spine = spine,
		calves = {getBonePhys(ragdoll, "ValveBiped.Bip01_L_Calf"), getBonePhys(ragdoll, "ValveBiped.Bip01_R_Calf")},
		dir = dir,
		kneel = style == "kneel" or jerk,
		freeze = freeze,
		jerk = jerk,
		jerkAt = jerk and math.Rand(K.FADE_JERK_AT[1], K.FADE_JERK_AT[2]) or nil,
		side = freeze and dir:Cross(vector_up) * (math.random() < 0.5 and 1 or -1) or nil,
		posture = (freeze or jerk) and freezePosture(org, posture or (jerk and (math.random() < 0.7 and "decerebrate" or "decorticate") or nil)) or nil,
		height = height,
		groundZ = groundZ,
		startTime = now,
		duration = duration,
		nextLurch = now + math.Rand(K.FADE_LURCH_INTERVAL[1], K.FADE_LURCH_INTERVAL[2]) * 0.5,
	}
	fading[ragdoll] = fs
	ragdoll.hgHeadshotFade = true
	if clutch then startFadeClutch(ragdoll, org, fs) end

	return fs
end

local function releaseFade(ragdoll, fs)
	stopFade(ragdoll)

	local dir = Vector(fs.freeze and fs.side or (fs.jerk and -fs.dir or fs.dir))
	local spread = fs.freeze and K.FADE_FREEZE_SPREAD or K.FADE_TOPPLE_SPREAD
	local push = fs.freeze and K.FADE_FREEZE_TOPPLE or (fs.jerk and K.FADE_JERK_TOPPLE or K.FADE_TOPPLE_PUSH)
	dir:Rotate(Angle(0, math.Rand(-spread, spread), 0))
	fs.spine:AddVelocity(dir * push + Vector(0, 0, -K.FADE_TOPPLE_DOWN))
	fs.pelvis:AddVelocity(dir * push * 0.25)
end

local function fadeLift(fs, pelvisPos, height, hold, dt)
	local gravity = physenv.GetGravity():Length()
	local accel = gravity + (fs.groundZ + height - pelvisPos.z) * K.FADE_SPRING - fs.pelvis:GetVelocity().z * K.FADE_DAMP
	local lift = Vector(0, 0, math.Clamp(accel * hold, 0, gravity * K.FADE_MAX_GRAVITY) * dt)
	fs.pelvis:AddVelocity(lift)
	fs.spine:AddVelocity(lift)
end

local function updateFreeze(ragdoll, fs, t, dt, pelvisPos)
	local u = math.max(t - K.FADE_FREEZE_LOCK, 0) / (1 - K.FADE_FREEZE_LOCK)
	local hold = (1 - u) ^ K.FADE_HOLD_POW
	fadeLift(fs, pelvisPos, fs.height * Lerp(u * u, 1, K.FADE_FREEZE_SAG), hold, dt)

	if u <= 0 then
		local brake = math.min(K.FADE_FREEZE_BRAKE * dt, 1)
		for _, phys in ipairs({fs.pelvis, fs.spine}) do
			local vel = phys:GetVelocity()
			phys:AddVelocity(Vector(-vel.x * brake, -vel.y * brake, 0))
		end
	end

	local lean = K.FADE_FREEZE_TILT * u * u
	local want = fs.side * lean + fs.dir * (lean * K.FADE_FREEZE_FORWARD) + vector_up
	want:Normalize()
	driveFadeSpine(fs, want, K.FADE_SPINE_TORQUE * K.FADE_FREEZE_STIFF * (K.FADE_FREEZE_MIN_STIFF + (1 - K.FADE_FREEZE_MIN_STIFF) * hold), dt)
	fs.spine:AddAngleVelocity(VectorRand() * K.FADE_FREEZE_SHAKE * dt)
	fs.spine:AddVelocity(fs.side * (K.FADE_FREEZE_DRIFT * u * dt))

	driveFreezeArms(ragdoll, fs.posture, math.Clamp(t / K.FADE_FREEZE_ARM_RAMP, 0, 1))
end

local function updateJerk(ragdoll, fs, t, dt, pelvisPos)
	local now = CurTime()
	if not fs.jerked then
		fs.jerked = now
		ragdoll.hgWoundGrab = nil
		local back = -fs.dir
		fs.spine:AddVelocity(back * K.FADE_JERK_PUSH + Vector(0, 0, K.FADE_JERK_UP))
		local head = getBonePhys(ragdoll, "ValveBiped.Bip01_Head1")
		if IsValid(head) then head:AddVelocity(back * (K.FADE_JERK_PUSH * K.FADE_JERK_HEAD)) end
	end

	local u = (t - fs.jerkAt) / (1 - fs.jerkAt)
	local hold = (1 - u) ^ K.FADE_HOLD_POW
	fadeLift(fs, pelvisPos, fs.height * K.FADE_KNEEL_HEIGHT, hold, dt)

	local arch = K.FADE_JERK_ARCH * math.min(u * 4, 1)
	local want = Vector(-fs.dir.x * arch, -fs.dir.y * arch, 1)
	want:Normalize()
	driveFadeSpine(fs, want, K.FADE_SPINE_TORQUE * K.FADE_JERK_STIFF * (0.35 + 0.65 * hold), dt)
	fs.spine:AddAngleVelocity(VectorRand() * K.FADE_FREEZE_SHAKE * dt)
	driveFreezeArms(ragdoll, fs.posture, math.Clamp((now - fs.jerked) / K.FADE_FREEZE_ARM_RAMP, 0, 1))
end

local function updateFade(ragdoll, fs)
	if not IsValid(ragdoll) or not IsValid(fs.pelvis) or not IsValid(fs.spine) or ragdoll.noHead or ragdoll.headexploded then
		stopFade(ragdoll)
		return
	end

	local now = CurTime()
	local t = (now - fs.startTime) / fs.duration
	if t >= 1 then
		releaseFade(ragdoll, fs)
		return
	end
	if fs.spine:GetAngles():Forward().z < (fs.freeze and K.FADE_FREEZE_LOST_UPRIGHT or K.FADE_LOST_UPRIGHT) then
		stopFade(ragdoll)
		return
	end

	local dt = FrameTime()
	local pelvisPos = fs.pelvis:GetPos()
	fs.groundZ = fadeGroundZ(ragdoll, pelvisPos) or fs.groundZ

	if fs.freeze then
		updateFreeze(ragdoll, fs, t, dt, pelvisPos)
		return
	end

	if fs.jerk and t >= fs.jerkAt then
		updateJerk(ragdoll, fs, t, dt, pelvisPos)
		return
	end

	local hold = (1 - t) ^ K.FADE_HOLD_POW
	local sink = fs.kneel and math.Clamp(t / K.FADE_KNEEL_DROP, 0, 1) or t
	fadeLift(fs, pelvisPos, fs.height * Lerp(sink * (2 - sink), 1, fs.kneel and K.FADE_KNEEL_HEIGHT or K.FADE_STAGGER_SAG), hold, dt)

	local lean = Lerp(t, K.FADE_LEAN[1], K.FADE_LEAN[2])
	local want = Vector(fs.dir.x * lean, fs.dir.y * lean, 1)
	want:Normalize()
	driveFadeSpine(fs, want, K.FADE_SPINE_TORQUE * hold, dt)
	fs.spine:AddAngleVelocity(VectorRand() * K.FADE_SWAY * dt)

	if fs.kneel then
		if sink >= 1 then return end
		for i = 1, 2 do
			local calf = fs.calves[i]
			if IsValid(calf) then calf:AddVelocity(fs.dir * K.FADE_KNEE_PUSH * dt) end
		end
		return
	end

	if now < fs.nextLurch then return end
	fs.nextLurch = now + math.Rand(K.FADE_LURCH_INTERVAL[1], K.FADE_LURCH_INTERVAL[2])
	local push = (fs.dir + fs.dir:Cross(vector_up) * math.Rand(-0.5, 0.5)) * K.FADE_LURCH * hold
	fs.pelvis:AddVelocity(push)
	fs.spine:AddVelocity(push * 1.2)
end

function hg.EuphoriaBrainFreeze(ply, ragdoll, posture)
	if not euphoriaOn(hg_euphoria_headshot_fade) then return end
	timer.Simple(0, function()
		if IsValid(ply) and IsValid(ragdoll) and ply.FakeRagdoll == ragdoll and not fading[ragdoll] then startHeadshotFade(ply, ragdoll, pickFadeStyle(K.FADE_BRAIN_STYLE_WEIGHTS), posture) end
	end)
end

hook.Add("RagdollDeath", "HG_EuphoriaDeathThroes", function(ply, ragdoll)
	if not IsValid(ply) or not ply:IsPlayer() or not IsValid(ragdoll) or fading[ragdoll] then return end

	if euphoriaOn(hg_euphoria_headshot_fade) and isFatalHeadshot(ply, ragdoll, ply.organism) then
		if math.random() >= K.FADE_CHANCE then return end
		timer.Simple(0, function()
			if not IsValid(ply) or not IsValid(ragdoll) then return end
			local fs = startHeadshotFade(ply, ragdoll)
			if not fs then return end
			ragdoll.hgFadePosture = fs.posture or (math.random() < K.FADE_END_POSTURE_CHANCE and freezePosture(ragdoll.organism or ply.organism)) or false
		end)
		return
	end

	if not euphoriaOn(hg_euphoria_death_throes) or not canDieReacting(ply.organism) then return end

	local org = ply.organism
	timer.Simple(K.DEATH_DELAY, function()
		if not IsValid(ragdoll) then return end
		local deadOrg = ragdoll.organism or org
		if not canDieReacting(deadOrg) then return end

		startDeathThroes(ragdoll, deadOrg)
	end)
end)

local function ctrlCancel(ply, ragdoll)
	local pelvis = getBonePhys(ragdoll, "ValveBiped.Bip01_Pelvis")
	local spine = getBonePhys(ragdoll, "ValveBiped.Bip01_Spine2")
	local push = stumbling[ragdoll] or falling[ragdoll]
		or (ragdoll.hgStumblePending and not groundTrace(ply, ragdoll, K.UPRIGHT_TRACE).Hit)

	stopStumble(ragdoll, "ctrl")
	stopFalling(ragdoll)
	ragdoll.hgStumblePending = nil

	if not push or ragdoll.hgCtrlPushed or not IsValid(pelvis) or not IsValid(spine) then return end
	ragdoll.hgCtrlPushed = true
	local dir = ply:EyeAngles():Forward()
	dir.z = 0
	if dir:LengthSqr() < 0.01 then return end
	dir:Normalize()
	pelvis:AddVelocity(dir * K.CTRL_PUSH)
	spine:AddVelocity(dir * (K.CTRL_PUSH * 1.2))
end

hook.Add("Think", "HG_EuphoriaStumble", function()
	for ragdoll, st in pairs(stumbling) do
		local reason = stumbleEndReason(st.ply, ragdoll, st)
		if reason then
			stopStumble(ragdoll, reason)
			continue
		end

		updateStumble(st, ragdoll)
	end

	for ragdoll, fs in pairs(falling) do
		updateFalling(ragdoll, fs)
	end

	for ragdoll, rs in pairs(reacting) do
		if not IsValid(ragdoll) or not IsValid(rs.ply) or rs.ply.FakeRagdoll ~= ragdoll then
			removeReaction(ragdoll)
		end
	end

	for ragdoll, ds in pairs(dying) do
		updateDying(ragdoll, ds)
	end

	for ragdoll, fs in pairs(fading) do
		updateFade(ragdoll, fs)
	end

	for ragdoll, ps in pairs(posing) do
		updatePosing(ragdoll, ps)
	end

	for ragdoll, cs in pairs(catching) do
		if not IsValid(ragdoll) or not IsValid(cs.ply) or cs.ply.FakeRagdoll ~= ragdoll then catching[ragdoll] = nil end
	end

	local now = CurTime()
	local stumbleEnabled = euphoriaOn(hg_euphoria_getup_stumble)
	for _, ply in player.Iterator() do
		local ragdoll = ply.FakeRagdoll
		if not IsValid(ragdoll) then continue end

		if hg.KeyDown(ply, IN_DUCK) and (stumbling[ragdoll] or falling[ragdoll] or ragdoll.hgStumblePending) then
			ctrlCancel(ply, ragdoll)
		end

		updateReaction(ply, ragdoll)
		updateHoldEnv(ply, ragdoll)
		updateBrace(ply, ragdoll)
		updateSelfPreserve(ply, ragdoll)

		local pending = ragdoll.hgStumblePending
		if not stumbleEnabled or stumbling[ragdoll] or not pending or now < pending.from then continue end

		local ground = groundTrace(ply, ragdoll, K.UPRIGHT_TRACE)
		if not ground.Hit then
			pending.untilT = now + K.START_WINDOW
			continue
		end
		if now > pending.untilT then
			ragdoll.hgStumblePending = nil
			continue
		end

		if canStumble(ply, ragdoll) and hasMomentum(ply, ragdoll)
			and ground.Hit and K.UPRIGHT_TRACE * ground.Fraction > K.UPRIGHT_MIN_HEIGHT then
			startStumble(ply, ragdoll)
		end
	end
end)
