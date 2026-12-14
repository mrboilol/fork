local IsValid, Vector, Angle, Matrix, Lerp, LerpVector, CurTime = IsValid, Vector, Angle, Matrix, Lerp, LerpVector, CurTime
local WorldToLocal, LocalToWorld = WorldToLocal, LocalToWorld
local math_Clamp, math_max, math_min, math_abs, math_sqrt, math_sin, math_exp, math_floor = math.Clamp, math.max, math.min, math.abs, math.sqrt, math.sin, math.exp, math.floor
local math_AngleDifference = math.AngleDifference
local FrameTime = SERVER and engine.TickInterval or FrameTime
local FrameNumber = SERVER and engine.TickCount or FrameNumber

IKFoot = IKFoot or {}

local K = include("homigrad/render/sh_footik_config.lua")

local LEGS = {
	{
		sign = -1,
		thigh = "ValveBiped.Bip01_L_Thigh",
		calf = "ValveBiped.Bip01_L_Calf",
		foot = "ValveBiped.Bip01_L_Foot",
		toe = "ValveBiped.Bip01_L_Toe0",
		amputated = "llegamputated",
		amputatedUpper = "llegupamputated",
	},
	{
		sign = 1,
		thigh = "ValveBiped.Bip01_R_Thigh",
		calf = "ValveBiped.Bip01_R_Calf",
		foot = "ValveBiped.Bip01_R_Foot",
		toe = "ValveBiped.Bip01_R_Toe0",
		amputated = "rlegamputated",
		amputatedUpper = "rlegupamputated",
	},
}

local GROUND_TRACE_UP = 22
local GROUND_TRACE_DOWN = 32
local SLOPE_TRACE_PER_UNIT = 1
local SLOPE_TRACE_MAX = 18
local MAX_RISE_CLEARANCE = 20
local WALL_TRACE_HEIGHT = 10
local WALL_BACKOFF = 4
local WALKABLE_NORMAL_Z = 0.6
local RETRACE_DIST_SQR = 16
local OVERREACH_RESTEP_MOVE_SQR = 9
local TARGET_SMOOTH = 14
local MOVING_SPEED = 12
local REACH_FRACTION = 0.97
local STANDING_REACH_FRACTION = 0.995
local LEAD_REACH_FRACTION = 0.98
local STRIDE_REACH_FRACTION = 0.9
local MAX_STRIDE_DROP = 2
local STRIDE_BODY_SCALE = 0.25
local RUN_HOP_SCALE = 0.4
local MIN_PHASE_SPAN = 0.3
local PHASE_WRAP = 1.8
local REMOTE_MAX_AHEAD = 1.5
local ONE_LEG_WIDTH = 0.35
local ONE_LEG_SWING = 0.85
local ONE_LEG_HOP = 2
local SWING_ALIGN_RELEASE = 0.5
local LANDING_SPREAD_FRACTION = 0.8
local SETTLE_SWING_TIME = 0.28
local SETTLE_COOLDOWN = 0.12
local PHASE_CORRECTION = 8
local GAIT_STALE_TIME = 0.3
local DRIFT_STEP_FRACTION = 0.5
local DROP_SMOOTH = 10
local VELOCITY_SMOOTH = 10
local HIP_SHIFT_SMOOTH = 3
local MAX_HIP_SHIFT = 10
local TOE_HEIGHT = 1
local MAX_TOE_DROP = 0.9
local TOE_OFF_RELEASE = 0.35
local TOE_OFF_SEARCH_STEPS = 8
local MIN_ANKLE_HEIGHT = 1.5
local MAX_ANKLE_HEIGHT = 8
local ANKLE_LEARN_RATE = 2
local MIN_HALF_WIDTH = 2.5
local MAX_HALF_WIDTH = 9
local DROP_DEADZONE = 2
local DROP_TERRAIN_SCALE = 0.8
local CROUCH_DROP_SCALE = 0.3
local POLE_FORWARD_BIAS = 4
local MIN_LATERAL_FRACTION = 0.5
local LEDGE_SEARCH = {0.6, 0.3}
local TURN_LEAD_MAX = 35
local TURN_RATE_SMOOTH = 12
local TURN_FAST_RATE = 360
local TURN_STEP_SPEEDUP = 0.4
local CROUCH_STEP_SCALE = 0.55
local CROUCH_SETTLE_SCALE = 0.75
local LIMP_STRIDE_CUT = 0.25
local LIMP_DRAG = 0.45
local LIMP_DIP = 1.6
local SPRINT_HOP_SCALE = 1.4
local SPRINT_COMPRESS = 2.2
local SPRINT_SWING_LIFT = 2.4
local SPRINT_SWING_PEAK = 0.5
local WALK_SWING_PEAK = 0.75
local JOG_SWING_PEAK = 0.62
local JOG_SWING_LIFT = 1.4
local JOG_BLEND_START = 120
local JOG_BLEND_END = 200
local HEEL_STRIKE_PITCH = 14
local RUN_STRIKE_PITCH = 3
local STRIKE_PITCH_START = 0.5
local FOOT_FLAT_TIME = 0.12
local FOOT_SPLAY = 7
local BROKEN_POWER_START = 0.6
local BROKEN_POWER_RANGE = 0.5
local BROKEN_FOOT_TWIST = 28
local BROKEN_FOOT_ROLL = 16
local BROKEN_KNEE_TWIST = 22
local BROKEN_CALF_TWIST = 20
local WALK_BOB = 0.5
local WALK_BOB_SPEED = 120
local PELVIS_SMOOTH_TIME = 0.08
local MIN_STEP_LENGTH = 8
local STAGGER_STEP_TIME = 0.22
local STAGGER_STEP_DIST = 26
local STAGGER_FOLLOW_MIN = 0.12
local STAGGER_FOLLOW_SCALE = 0.7
local STAGGER_DROP = 4
local STAGGER_LEAN = 16
local STAGGER_LEAN_IMPULSE = 160
local BODY_SPRING = 55
local BODY_DAMPING = 8
local BODY_MAX_LEAN = 16
local BODY_ACCEL_GAIN = 0.25
local BODY_ACCEL_CLAMP = 900
local BODY_ACCEL_SMOOTH = 10
local BODY_SPRINT_LEAN = 8
local BODY_LEAN_START_SPEED = 180
local BODY_LEAN_FULL_SPEED = 420
local LAND_SPRING = 150
local LAND_DAMPING = 13
local LAND_MAX_DROP = 9
local LAND_MIN_SPEED = 220
local LAND_MAX_SPEED = 900
local LAND_GAIN = 0.09
local FOOT_POSE_SMOOTH = 32
local FOOT_MAX_LAG = 3
local SPINE_BONE= "ValveBiped.Bip01_Spine"

local cl_interp = CLIENT and GetConVar("cl_interp")
local cl_interp_ratio = CLIENT and GetConVar("cl_interp_ratio")
local cl_updaterate = CLIENT and GetConVar("cl_updaterate")

local function interpDelay()
	if not cl_interp then return 0 end
	local ratioDelay = cl_interp_ratio and cl_updaterate and cl_interp_ratio:GetFloat() / math_max(cl_updaterate:GetFloat(), 1) or 0

	return math_Clamp(math_max(cl_interp:GetFloat(), ratioDelay), 0, 0.5)
end

local groundHullMins, groundHullMaxs = Vector(-2, -2, 0), Vector(2, 2, 1)
local boneCache = {}
local playerFilter = {frame = -1}

local function traceFilter()
	local frame = FrameNumber()
	if playerFilter.frame ~= frame then
		playerFilter.frame = frame
		playerFilter.list = player.GetAll()
	end

	return playerFilter.list
end

local function resetPelvisOffset(ply)
	if SERVER and ply.hg_IKPelvisOffset ~= 0 then
		ply.hg_IKPelvisOffset = 0
		ply:SetNWFloat("HGIKPelvisOffset", 0)
	end
end

local function applyMatrix(ent, bone, matrix)
	if CLIENT then
		hg.bone_apply_matrix(ent, bone, matrix)
		return
	end
	local original = ent:GetBoneMatrix(bone)
	local inverse = original and original:GetInverse()
	if not inverse then return end
	local edits = ent.edits
	local count = #edits + 1
	edits[count] = {bone = bone, transform = matrix * inverse}
	ent.matrices[bone] = matrix
	ent.applied[bone] = count
end

local function getBones(ply)
	local model = ply:GetModel()
	local cached = boneCache[model]
	if cached ~= nil then return cached end

	local bones = {pelvis = ply:LookupBone("ValveBiped.Bip01_Pelvis"), legs = {}}
	for i, leg in ipairs(LEGS) do
		local thigh, calf, foot = ply:LookupBone(leg.thigh), ply:LookupBone(leg.calf), ply:LookupBone(leg.foot)
		if not (thigh and calf and foot and bones.pelvis) then
			boneCache[model] = false

			return false
		end
		bones.legs[i] = {thigh = thigh, calf = calf, foot = foot, toe = ply:LookupBone(leg.toe)}
	end
	boneCache[model] = bones

	return bones
end

local function smoothstep(t)
	return t * t * (3 - 2 * t)
end

local function rebase(ang, fromForward, fromUp, toForward, toUp)
	local _, localAng = WorldToLocal(vector_origin, ang, vector_origin, fromForward:AngleEx(fromUp))
	local _, worldAng = LocalToWorld(vector_origin, localAng, vector_origin, toForward:AngleEx(toUp))

	return worldAng
end

local function setBone(ent, bone, pos, ang, scale)
	local mat = Matrix()
	mat:SetTranslation(pos)
	mat:SetAngles(ang)
	mat:Scale(scale)
	applyMatrix(ent, bone, mat)
end

local function kickAnimActive(ply)
	if ply:GetNWFloat("InLegKick", 0) > CurTime() then return true end
	local anim = ply:GetNWString("hg_CustomAnim", "")

	return anim ~= "" and (anim:find("kick", 1, true) ~= nil or anim:find("curbstomp", 1, true) ~= nil)
end

local function hardBlocked(ply)
	return not ply:Alive()
		or IsValid(ply.FakeRagdoll)
		or IsValid(ply.OldRagdoll)
		or ply:GetNWBool("FakeGettingUp", false)
		or kickAnimActive(ply)
		or ply:InVehicle()
		or ply:GetMoveType() ~= MOVETYPE_WALK
end

local function softEligible(ply)
	if IKFoot.GetFloat("enabled") <= 0 then return false end
	if not ply:OnGround() or ply:WaterLevel() >= 2 then return false end
	local maxDist = IKFoot.GetFloat("draw_distance")

	return SERVER or ply:GetPos():DistToSqr(EyePos()) <= maxDist * maxDist
end

local function legUsable(ply, legIndex)
	local org = ply.organism
	if not org then return true end
	local leg = LEGS[legIndex]

	return not (org[leg.amputated] or org[leg.amputatedUpper])
end

local function traceGround(state, origin, x, y)
	local tr = state.groundTrace
	local dx, dy = x - origin.x, y - origin.y
	local slopeReach = math_min(math_sqrt(dx * dx + dy * dy) * SLOPE_TRACE_PER_UNIT, SLOPE_TRACE_MAX)
	tr.filter = traceFilter()
	tr.start = Vector(x, y, origin.z + GROUND_TRACE_UP + slopeReach)
	tr.endpos = Vector(x, y, origin.z - GROUND_TRACE_DOWN - slopeReach)
	local result = util.TraceHull(tr)
	if result.Hit and not result.StartSolid and result.HitNormal.z >= WALKABLE_NORMAL_Z then
		return result.HitPos, result.HitNormal, not result.HitWorld and result.Entity or nil, true
	end

	return Vector(x, y, origin.z), vector_up, nil, false
end

local function traceSupport(state, origin, target)
	local pos, normal, groundEnt, hit = traceGround(state, origin, target.x, target.y)
	if hit then return pos, normal, groundEnt end

	for _, fraction in ipairs(LEDGE_SEARCH) do
		local inward = origin + (target - origin) * fraction
		local inwardPos, inwardNormal, inwardEnt, inwardHit = traceGround(state, origin, inward.x, inward.y)
		if inwardHit then return inwardPos, inwardNormal, inwardEnt end
	end

	return pos, normal, groundEnt
end

local function clampToWalls(state, origin, target)
	local tr = state.wallTrace
	tr.start = origin + vector_up * WALL_TRACE_HEIGHT
	tr.endpos = Vector(target.x, target.y, tr.start.z)
	tr.filter = traceFilter()
	local result = util.TraceLine(tr)
	if not result.Hit or result.StartSolid then return target end
	local dir = tr.endpos - tr.start
	dir:Normalize()
	local pos = result.HitPos - dir * WALL_BACKOFF

	return Vector(pos.x, pos.y, target.z)
end

local function treadPlacement(state, ctx, foot, desired, pos, normal, groundEnt)
	local toeLength = state.toeLength or 0
	if foot.stagger or toeLength < K.TREAD_MIN_TOE or ctx.speed <= MOVING_SPEED then return pos, normal, groundEnt end
	local forward = ctx.forward
	local toeReach, heelReach = toeLength * K.TREAD_TOE_REACH, -toeLength * K.TREAD_HEEL_REACH

	local function flatAt(ground, n)
		local nz = math_max(n.z, 0.5)
		for _, reach in ipairs({toeReach, heelReach}) do
			local probe = ground + forward * reach
			local hitPos, _, _, hit = traceGround(state, ctx.origin, probe.x, probe.y)
			local planeZ = ground.z - (n.x * (probe.x - ground.x) + n.y * (probe.y - ground.y)) / nz
			if not hit or math_abs(hitPos.z - planeZ) > K.TREAD_FLAT_TOLERANCE then return false end
		end

		return true
	end

	if flatAt(pos, normal) then return pos, normal, groundEnt end
	local shift = toeLength * K.TREAD_SHIFT
	for _, mul in ipairs(K.TREAD_SEARCH) do
		local probe = desired + forward * (shift * mul)
		local shiftedPos, shiftedNormal, shiftedEnt, hit = traceGround(state, ctx.origin, probe.x, probe.y)
		if hit and flatAt(shiftedPos, shiftedNormal) then return shiftedPos, shiftedNormal, shiftedEnt end
	end

	return pos, normal, groundEnt
end

local function newState()
	return {
		weight = 0,
		phase = 0,
		drop = 0,
		hop = 0,
		lastPlant = 0,
		frame = -1,
		feet = {{}, {}},
		groundTrace = {mins = groundHullMins, maxs = groundHullMaxs, mask = MASK_SOLID},
		wallTrace = {mask = MASK_PLAYERSOLID},
	}
end

local function plantFoot(state, foot, pos, normal, groundEnt, bodyYaw)
	foot.planted = pos
	foot.normal = normal
	foot.groundEnt = groundEnt
	foot.localPos = IsValid(groundEnt) and groundEnt:WorldToLocal(pos) or nil
	foot.bodyYaw = bodyYaw
	foot.needsYaw = true
	foot.swinging = false
	foot.plantOrigin = nil
	state.lastPlant = CurTime()
end

local function startStep(state, index, duration, allowOverlap, gait)
	local foot, other = state.feet[index], state.feet[3 - index]
	if not foot or foot.disabled then return end
	if foot.swinging then
		if gait and not foot.gait then
			foot.gait, foot.phaseFrom, foot.t0 = true, state.phase, foot.t
		end

		return
	end
	if not foot.planted or (other.swinging and not allowOverlap) then
		foot.pending, foot.pendingGait = duration, gait

		return
	end

	foot.pending, foot.pendingGait = nil, nil
	foot.swinging = true
	foot.t, foot.t0 = 0, 0
	foot.gait, foot.phaseFrom = gait, state.phase
	foot.duration = duration * (1 + (state.sluggish or 0) * 0.3)
	foot.start = Vector(foot.planted)
	foot.startNormal = foot.normal
	foot.startYaw = foot.toeYaw
	foot.target = nil
	foot.tracedPos = nil
end

local function beginStaggerStep(state, stagger, index, dist, final)
	if state.feet[index].disabled then index = 3 - index end
	local foot = state.feet[index]
	if foot.disabled then return end
	foot.stagger = {dir = stagger.dir, dist = dist, final = final}
	foot.pending = nil
	startStep(state, index, STAGGER_STEP_TIME, true)
end

local function plantedWorldPos(foot)
	if not foot.localPos then return foot.planted end
	if not IsValid(foot.groundEnt) then return nil end
	foot.planted = foot.groundEnt:LocalToWorld(foot.localPos)

	return foot.planted
end

local function toeOffAnkle(ankle, toeDir, toeLength, base, pitch)
	local toe = ankle + toeDir * (math.cos(base) * toeLength) - vector_up * (math_sin(base) * toeLength)

	return toe - toeDir * (math.cos(pitch) * toeLength) + vector_up * (math_sin(pitch) * toeLength)
end

local function toeOffTarget(foot, hip, ankle, reach, toeLength, ankleHeight, bodyYaw)
	local reachSqr = reach * reach
	if toeLength < 0.5 or ankle:DistToSqr(hip) <= reachSqr then return ankle, 0 end
	local toeDir = Angle(0, foot.toeYaw or bodyYaw, 0):Forward()
	if (ankle - hip):Dot(toeDir) >= 0 then return ankle, 0 end

	local base = math.asin(math_Clamp((ankleHeight - TOE_HEIGHT) / toeLength, 0, MAX_TOE_DROP))
	local lo, hi = base, math.asin(MAX_TOE_DROP)
	if toeOffAnkle(ankle, toeDir, toeLength, base, hi):DistToSqr(hip) <= reachSqr then
		for _ = 1, TOE_OFF_SEARCH_STEPS do
			local mid = (lo + hi) * 0.5
			if toeOffAnkle(ankle, toeDir, toeLength, base, mid):DistToSqr(hip) <= reachSqr then hi = mid else lo = mid end
		end
	end

	return toeOffAnkle(ankle, toeDir, toeLength, base, hi), (math_sin(hi) - math_sin(base)) * toeLength
end

local function reachLead(state, ctx, index)
	local height = ctx.anim[index].hip.z - ctx.origin.z - state.ankleHeight - ctx.strideDrop
	local reach = ctx.legLength * LEAD_REACH_FRACTION

	return math_sqrt(math_max(reach * reach - height * height - ctx.halfWidth * ctx.halfWidth, 0))
end

local function landingTarget(ply, state, ctx, foot, index, remaining)
	local sign = LEGS[index].sign
	local rest = ctx.stance + ctx.right * (sign * ctx.halfWidth)

	local stagger = foot.stagger
	if stagger then
		local stepDist = math_min(stagger.dist, ctx.legLength * LANDING_SPREAD_FRACTION)

		return rest + ctx.vel * remaining + stagger.dir * stepDist
	end

	if ctx.speed <= MOVING_SPEED then
		local ahead = Angle(0, ctx.bodyYaw + math_Clamp(ctx.yawRate * remaining, -TURN_LEAD_MAX, TURN_LEAD_MAX), 0)

		return ctx.stance + ahead:Right() * (sign * ctx.halfWidth)
	end

	local bodyAtLanding = ctx.stance + ctx.vel * remaining
	local lead = math_min(ctx.strideLead * (1 - ctx.limp[index] * LIMP_STRIDE_CUT), reachLead(state, ctx, index))
	local offset = ctx.right * (sign * ctx.halfWidth) + ctx.moveDir * lead
	local intendedLateral = sign * offset:Dot(ctx.right)
	local maxSpread = ctx.legLength * LANDING_SPREAD_FRACTION
	if offset:Length() > maxSpread then
		offset:Normalize()
		offset:Mul(maxSpread)
	end

	local lateral = offset:Dot(ctx.right)
	local minLateral = math_min(ctx.halfWidth * MIN_LATERAL_FRACTION, intendedLateral)
	if sign * lateral < minLateral then
		offset:Add(ctx.right * (sign * minLateral - lateral))
	end

	return bodyAtLanding + offset
end

local function swingWindow(ctx)
	return ctx.oneLeg and math_min(ctx.swingFraction, ONE_LEG_SWING) or ctx.swingFraction
end

local function advanceSwing(state, ctx, foot, index, dt)
	local rate = state.rate or 0
	if foot.gait and rate > 0 then
		local offset = (foot.phaseFrom - (index - 1)) % 2
		if offset > PHASE_WRAP then offset = offset - 2 end
		local span = math_max(swingWindow(ctx) - offset, MIN_PHASE_SPAN)
		local elapsed = (state.phase - foot.phaseFrom) % 2
		if elapsed > PHASE_WRAP then elapsed = 0 end
		foot.t = math_max(foot.t, foot.t0 + (1 - foot.t0) * math_min(elapsed / span, 1))

		return math_max(span - elapsed, 0) / rate
	end
	foot.t = math_min(foot.t + dt / foot.duration, 1)

	return (1 - foot.t) * foot.duration
end

local function updateSwing(ply, state, ctx, index, dt)
	local foot = state.feet[index]
	local remaining = advanceSwing(state, ctx, foot, index, dt)

	local desired = clampToWalls(state, ctx.origin, landingTarget(ply, state, ctx, foot, index, remaining))
	if not foot.tracedPos or foot.tracedAt:DistToSqr(desired) > RETRACE_DIST_SQR then
		foot.tracedPos, foot.targetNormal, foot.targetEnt = treadPlacement(state, ctx, foot, desired, traceSupport(state, ctx.origin, desired))
		foot.tracedAt = desired
	end
	foot.target = foot.target and LerpVector(math_min(dt * TARGET_SMOOTH * (1 - (state.sluggish or 0) * 0.5), 1), foot.target, foot.tracedPos) or Vector(foot.tracedPos)

	if foot.t >= 1 then
		plantFoot(state, foot, foot.tracedPos, foot.targetNormal, foot.targetEnt, ctx.bodyYaw)
		foot.ground = foot.planted
		foot.groundNormal = foot.normal
		foot.landPitch, foot.landTime, foot.pitch = foot.pitch or 0, CurTime(), nil

		if foot.stagger then
			if not foot.stagger.final then state.staggerFollow = 3 - index end
			foot.stagger = nil
		elseif ctx.speed <= MOVING_SPEED then
			foot.plantOrigin = Vector(ctx.origin)
		end

		return
	end

	local t = foot.t
	local s = smoothstep(t)
	local start, target = foot.start, foot.target
	local rise = target.z - start.z
	local zProgress = rise > 1 and smoothstep(math_min(t * 1.6, 1)) or s
	local clearance = (IKFoot.GetFloat("step_height") * (0.6 + 0.4 * ctx.speedFraction) + math_min(math_abs(rise), MAX_RISE_CLEARANCE) * 0.3) * (1 - ctx.limp[index] * LIMP_DRAG) * (ctx.crouching and CROUCH_STEP_SCALE or 1)
	local sprint = ctx.sprintBlend
	local moving = foot.gait and ctx.speed > MOVING_SPEED
	local jog = moving and math_Clamp((ctx.speed - JOG_BLEND_START) / (JOG_BLEND_END - JOG_BLEND_START), 0, 1) or 0
	clearance = clearance * Lerp(sprint, Lerp(jog, 1, JOG_SWING_LIFT), SPRINT_SWING_LIFT)
	local peak = moving and Lerp(sprint, Lerp(jog, WALK_SWING_PEAK, JOG_SWING_PEAK), SPRINT_SWING_PEAK) or 1
	local pos = LerpVector(s, start, target)
	pos.z = Lerp(zProgress, start.z, target.z) + math_sin(math.pi * t ^ peak) * clearance
	foot.ground = pos
	foot.groundNormal = LerpVector(s, foot.startNormal or vector_up, foot.targetNormal)

	local strike = moving and Lerp(smoothstep(hg.GaitRunBlend(ctx.speed)), HEEL_STRIKE_PITCH, RUN_STRIKE_PITCH) * (1 - ctx.limp[index] * LIMP_DRAG) or 0
	foot.pitch = strike * smoothstep(math_Clamp((t - STRIKE_PITCH_START) / (1 - STRIKE_PITCH_START), 0, 1))
end

local function remoteGait(ply, state, dt)
	local netStep = ply:GetNW2Int("HGGaitStep", -1)
	if netStep < 0 then return end
	local rate = ply:GetNW2Float("HGGaitRate", 0)
	if netStep ~= state.netStep then
		local nextStep = state.netStep and (math_floor(state.netStep / 2) + 1) % 4096 == math_floor(netStep / 2)
		state.netAhead = nextStep and math_Clamp((state.netAhead or 0) - 1, 0, 1) or 0
		state.netBase = netStep % 2
		state.netStep = netStep
	end
	local ahead = state.netAhead
	state.netAhead = math_min(ahead + rate * hg.GaitLimpRateMul(ply, state.netBase + ahead) * dt, REMOTE_MAX_AHEAD)

	return rate, (state.netBase + state.netAhead - rate * interpDelay()) % 2
end

local function updatePhase(ply, state, ctx, dt)
	local rate
	local refPhase
	if SERVER or ply == LocalPlayer() then
		if ply.hg_GaitPhase and CurTime() - (ply.hg_GaitTime or 0) < GAIT_STALE_TIME then
			rate, refPhase = ply.hg_GaitRate or 0, ply.hg_GaitPhase
		end
	else
		rate, refPhase = remoteGait(ply, state, dt)
	end

	state.baseRate = rate
	if rate then
		rate = rate * hg.GaitLimpRateMul(ply, state.phase)
		state.phase = (state.phase + rate * dt) % 2
		local diff = (refPhase - state.phase + 1) % 2 - 1
		state.phase = (state.phase + diff * math_min(dt * PHASE_CORRECTION, 1)) % 2
	end

	if not rate then
		if ctx.speed <= MOVING_SPEED then
			state.rate, state.baseRate = 0, 0

			return
		end
		state.baseRate = hg.GaitStepRate(ctx.speed, true)
		rate = state.baseRate * hg.GaitLimpRateMul(ply, state.phase)
		state.phase = (state.phase + rate * dt) % 2
	end
	state.rate = rate

	if rate <= 0 then
		state.stepIndex = nil

		return
	end

	local stepIndex = math_floor(state.phase) % 2 + 1
	if stepIndex == state.stepIndex then return end
	state.stepIndex = stepIndex
	local foot = state.feet[stepIndex]
	if foot.planted and not foot.swinging and ctx.speed / rate < MIN_STEP_LENGTH then
		local rest = ctx.stance + ctx.right * (LEGS[stepIndex].sign * ctx.halfWidth)
		if (foot.planted - rest):Length2D() < IKFoot.GetFloat("settle_distance") then return end
	end
	startStep(state, stepIndex, hg.GaitSwingTime(rate, ctx.swingFraction), ctx.swingFraction > 1, true)
end

local function settleIdleFeet(state, ctx)
	if ctx.speed > MOVING_SPEED or CurTime() - state.lastPlant < SETTLE_COOLDOWN then return end
	local settleScale = ctx.crouching and CROUCH_SETTLE_SCALE or 1
	local settleDist = IKFoot.GetFloat("settle_distance") * settleScale
	local settleAngle = IKFoot.GetFloat("settle_angle") * settleScale
	local worstIndex, worstError = nil, 1

	for index = 1, 2 do
		local foot = state.feet[index]
		if not foot.disabled then
			if foot.swinging or not foot.planted then return end
			local rest = ctx.stance + ctx.right * (LEGS[index].sign * ctx.halfWidth)
			local distError = (foot.plantOrigin and (ctx.origin - foot.plantOrigin):Length2D() or (foot.planted - rest):Length2D()) / settleDist
			local yawError = math_abs(math_AngleDifference(ctx.bodyYaw, foot.bodyYaw or ctx.bodyYaw)) / settleAngle
			local err = math_max(distError, yawError)
			if err > worstError then
				worstIndex, worstError = index, err
			end
		end
	end

	if worstIndex then
		startStep(state, worstIndex, SETTLE_SWING_TIME * (1 - TURN_STEP_SPEEDUP * math_Clamp(math_abs(ctx.yawRate) / TURN_FAST_RATE, 0, 1)), false)
	end
end

local function releaseFeet(state, ctx)
	for index = 1, 2 do
		local foot = state.feet[index]
		foot.planted, foot.swinging, foot.pending = nil, false, nil
		foot.ground = ctx.anim[index].ankle - vector_up * state.ankleHeight
		foot.groundNormal = vector_up
	end
end

local function absorbOriginJump(ply, state, ctx)
	local last, lastTime, wasOnGround = state.lastOrigin, state.lastOriginTime, state.wasOnGround
	local now = CurTime()
	state.lastOrigin, state.lastOriginTime, state.wasOnGround = ctx.origin, now, ctx.onGround
	if not last then return 0 end
	local elapsed = now - lastTime
	if elapsed < 0 or elapsed > 0.25 then return 0 end

	local vel = ply:GetVelocity()
	local groundEnt = ply:GetGroundEntity()
	if IsValid(groundEnt) then vel:Add(groundEnt:GetVelocity()) end
	local unexplained = ctx.origin - last - vel * elapsed
	if unexplained:LengthSqr() > K.TELEPORT_DIST * K.TELEPORT_DIST then
		releaseFeet(state, ctx)
		state.pelvis = nil

		return 0
	end

	local rise = unexplained.z
	if not (ctx.onGround and wasOnGround) or math_abs(rise) < K.ORIGIN_POP_MIN or math_abs(rise) <= unexplained:Length2D() * K.ORIGIN_POP_SLOPE + 1 then return 0 end

	return rise
end

local function rawPelvisOffset(ply, state)
	return (state.hop - state.drop - (ply.hg_Body and ply.hg_Body.drop or 0)) * state.weight
end

local function pelvisOffsetOf(ply, state)
	return state.pelvis or rawPelvisOffset(ply, state)
end

local function springScalar(current, velocity, target, smoothTime, dt)
	local omega = 2 / smoothTime
	local x = omega * dt
	local decay = 1 / (1 + x + 0.48 * x * x + 0.235 * x * x * x)
	local change = current - target
	local temp = (velocity + omega * change) * dt
	local value = target + (change + temp) * decay
	if value ~= value or math_abs(value) > 1e4 then return target, 0 end

	return value, (velocity - omega * temp) * decay
end

local function updatePelvis(ply, state, dt, rise)
	local target = rawPelvisOffset(ply, state)
	if not state.pelvis then
		state.pelvis, state.pelvisVel = target, 0

		return
	end
	if rise ~= 0 then
		state.pelvis = math_Clamp(state.pelvis - rise * state.weight, target - K.MAX_POP_LAG, target + K.MAX_POP_LAG)
	end
	state.pelvis, state.pelvisVel = springScalar(state.pelvis, state.pelvisVel, target, PELVIS_SMOOTH_TIME, dt)
end

local function updateFeet(ply, state, ctx, dt)
	for index = 1, 2 do
		local foot = state.feet[index]
		foot.disabled = not ctx.anim[index].usable
		if foot.disabled then
			foot.planted, foot.swinging, foot.pending, foot.stagger = nil, false, nil, nil
		end
	end

	updatePhase(ply, state, ctx, dt)
	if not ctx.onGround then
		releaseFeet(state, ctx)

		return
	end

	local pelvisLift = pelvisOffsetOf(ply, state)
	for index = 1, 2 do
		local foot = state.feet[index]
		local other = state.feet[3 - index]
		if not foot.disabled then
			if not foot.planted then
				local anim = ctx.anim[index]
				plantFoot(state, foot, traceSupport(state, ctx.origin, anim.ankle))
				foot.bodyYaw = ctx.bodyYaw
			end

			if foot.pending and not other.swinging then
				startStep(state, index, foot.pending, false, foot.pendingGait)
			end

			if not foot.swinging then
				local planted = plantedWorldPos(foot)
				local reachFraction = ctx.crouching and REACH_FRACTION or STANDING_REACH_FRACTION
				local reach = ctx.anim[index].length * reachFraction
				local settledInPlace = foot.plantOrigin and (ctx.origin - foot.plantOrigin):Length2DSqr() < OVERREACH_RESTEP_MOVE_SQR
				local overreach = not planted
				if planted and not settledInPlace then
					local hip = ctx.anim[index].hip + vector_up * pelvisLift
					local ankle = toeOffTarget(foot, hip, planted + vector_up * state.ankleHeight, reach, state.toeLength or 0, state.ankleHeight, ctx.bodyYaw)
					overreach = ankle:DistToSqr(hip) > reach * reach
				end
				if overreach then
					if not planted or not other.swinging then startStep(state, index, SETTLE_SWING_TIME, false) end
				elseif ctx.speed > MOVING_SPEED and not foot.stagger and not other.swinging then
					local rest = ctx.stance + ctx.right * (LEGS[index].sign * ctx.halfWidth)
					local behind = (rest - planted):Dot(ctx.moveDir)
					if behind > ctx.strideLead + hg.GaitStepLength(ctx.speed) * DRIFT_STEP_FRACTION then
						startStep(state, index, hg.GaitSwingTime(math_max(state.rate or 0, 1), ctx.swingFraction), false)
					end
				end
				foot.ground = foot.planted
				foot.groundNormal = foot.normal
			end
		end
	end

	local stagger = ctx.stagger
	if stagger and state.staggerStart ~= stagger.start then
		state.staggerStart = stagger.start
		state.staggerFollow = nil
		beginStaggerStep(state, stagger, stagger.left and 1 or 2, STAGGER_STEP_DIST * (0.4 + 0.6 * stagger.power), false)
	end

	local follow = state.staggerFollow
	if follow then
		if not stagger or stagger.amount < STAGGER_FOLLOW_MIN then
			state.staggerFollow = nil
		elseif not state.feet[follow].swinging then
			state.staggerFollow = nil
			beginStaggerStep(state, stagger, follow, STAGGER_STEP_DIST * (0.4 + 0.6 * stagger.power) * STAGGER_FOLLOW_SCALE, true)
		end
	end

	settleIdleFeet(state, ctx)

	for index = 1, 2 do
		if state.feet[index].swinging then updateSwing(ply, state, ctx, index, dt) end
	end
end

local function strideDrop(state, ctx, index, ground)
	local hip = ctx.anim[index].hip
	local dx, dy = hip.x - ground.x, hip.y - ground.y
	local reach = ctx.legLength * STRIDE_REACH_FRACTION
	local height = hip.z - ground.z - state.ankleHeight

	return height - math_sqrt(math_max(reach * reach - dx * dx - dy * dy, 0)) - DROP_DEADZONE
end

local function updateDrop(state, ctx, dt)
	local terrainDrop, stride = 0, 0
	for index = 1, 2 do
		local foot = state.feet[index]
		local supporting = not foot.swinging or foot.t > 0.5
		if ctx.anim[index].usable and supporting and foot.ground then
			terrainDrop = math_max(terrainDrop, ctx.origin.z - foot.ground.z - DROP_DEADZONE)
			stride = math_max(stride, strideDrop(state, ctx, index, foot.ground))
		end
	end

	local maxDrop = IKFoot.GetFloat("max_body_drop") * (ctx.crouching and CROUCH_DROP_SCALE or 1)
	stride = math_min(stride, ctx.maxStrideDrop) * STRIDE_BODY_SCALE
	local targetDrop = math_max(terrainDrop * DROP_TERRAIN_SCALE, stride, ctx.strideDrop) + (ctx.stagger and ctx.stagger.amount * STAGGER_DROP or 0)
	targetDrop = math_Clamp(targetDrop, 0, maxDrop)
	state.drop = state.drop + (targetDrop - state.drop) * (1 - math_exp(-dt * DROP_SMOOTH))
end

local function gaitBob(state, ctx)
	if not ctx.onGround or (state.rate or 0) <= 0 then return 0 end
	local stepProgress = state.phase % 1
	local stepIndex = math_floor(state.phase) % 2 + 1
	if ctx.oneLeg then
		local window = swingWindow(ctx)
		if stepIndex ~= ctx.oneLeg or stepProgress >= window then return 0 end

		return math_sin(math.pi * stepProgress / window) * ONE_LEG_HOP * math_min(ctx.speed / WALK_BOB_SPEED, 1)
	end
	local stanceIndex = 3 - stepIndex
	local dip = ctx.limp[stanceIndex] * LIMP_DIP * math_sin(math.pi * stepProgress)
	local flight = hg.GaitFlightFraction(ctx.swingFraction)
	local runFraction = smoothstep(hg.GaitRunBlend(ctx.speed))
	local sprint = ctx.sprintBlend
	local vaultScale = WALK_BOB * math_min(ctx.speed / WALK_BOB_SPEED, 1) * (1 - runFraction)
	if stepProgress >= flight then
		local support = (stepProgress - flight) / (1 - flight)

		return -dip - (1 - math_sin(math.pi * support)) * vaultScale - math_sin(math.pi * support) * SPRINT_COMPRESS * sprint
	end

	return math_sin(math.pi * stepProgress / flight) * IKFoot.GetFloat("flight_hop") * runFraction * Lerp(sprint, RUN_HOP_SCALE, SPRINT_HOP_SCALE) - dip - vaultScale
end

local function readAnim(ent, ply, bones)
	local anim = {}
	for index, ids in ipairs(bones.legs) do
		local hipMat, kneeMat, ankleMat = ent:GetBoneMatrix(ids.thigh), ent:GetBoneMatrix(ids.calf), ent:GetBoneMatrix(ids.foot)
		if not (hipMat and kneeMat and ankleMat) then return nil end
		local hip, knee, ankle = hipMat:GetTranslation(), kneeMat:GetTranslation(), ankleMat:GetTranslation()
		anim[index] = {
			hip = hip,
			ankle = ankle,
			length = hip:Distance(knee) + knee:Distance(ankle),
			usable = legUsable(ply, index),
		}
	end

	return anim
end

local function staggerInfo(ply)
	local finish = ply:GetNWFloat("HGStaggerEnd", 0)
	local now = CurTime()
	if finish <= now or not hg.StaggerEnvelope then return end

	local start = ply:GetNWFloat("HGStaggerStart", 0)
	local power = ply:GetNWFloat("HGStaggerPower", 0.5)
	local amount = hg.StaggerEnvelope(now, start, finish) * power
	if amount <= 0.01 then return end

	return {
		amount = amount,
		power = power,
		start = start,
		dir = ply:GetNWVector("HGStaggerDir", vector_origin),
		left = ply:GetNWBool("HGStaggerLeft"),
	}
end

local function buildContext(ply, state, anim, dt)
	local origin = ply:GetPos()
	local vel = ply:GetVelocity()
	vel.z = 0
	if CLIENT and ply ~= LocalPlayer() then
		state.vel = state.vel and LerpVector(math_min(dt * VELOCITY_SMOOTH, 1), state.vel, vel) or vel
		vel = Vector(state.vel)
	end
	local speed = vel:Length()
	local speedFraction = math_Clamp(speed / math_max(ply:GetRunSpeed(), 1), 0, 1)
	local bodyYaw = (SERVER and ply:GetAngles() or ply:GetRenderAngles()).y
	local bodyAng = Angle(0, bodyYaw, 0)
	local yawRate = state.yawRate or 0
	if state.lastYaw then
		local rawRate = math_AngleDifference(bodyYaw, state.lastYaw) / math_max(dt, 0.001)
		yawRate = yawRate + (rawRate - yawRate) * math_min(dt * TURN_RATE_SMOOTH, 1)
	end
	state.lastYaw, state.yawRate = bodyYaw, yawRate
	local forward, right = bodyAng:Forward(), bodyAng:Right()
	local hipShift = (anim[1].hip + anim[2].hip) * 0.5 - origin
	local shiftForward = math_Clamp(hipShift:Dot(forward), -MAX_HIP_SHIFT, MAX_HIP_SHIFT)
	local shiftRight = math_Clamp(hipShift:Dot(right), -MAX_HIP_SHIFT, MAX_HIP_SHIFT)
	local shiftBlend = 1 - math_exp(-dt * HIP_SHIFT_SMOOTH)
	state.hipForward = state.hipForward and state.hipForward + (shiftForward - state.hipForward) * shiftBlend or shiftForward
	state.hipRight = state.hipRight and state.hipRight + (shiftRight - state.hipRight) * shiftBlend or shiftRight
	local stance = origin + forward * state.hipForward + right * state.hipRight
	local hipSpan = (anim[1].hip - anim[2].hip):Length2D() * 0.5 * IKFoot.GetFloat("stance_width")
	local measuredAnkle = math_Clamp(math_min(anim[1].ankle.z, anim[2].ankle.z) - origin.z, MIN_ANKLE_HEIGHT, MAX_ANKLE_HEIGHT)

	if not state.ankleHeight then
		state.ankleHeight = speed > MOVING_SPEED and MIN_ANKLE_HEIGHT or measuredAnkle
	elseif speed < MOVING_SPEED and not ply:Crouching() then
		state.ankleHeight = state.ankleHeight + (measuredAnkle - state.ankleHeight) * math_min(dt * ANKLE_LEARN_RATE, 1)
	end

	local oneLeg = anim[1].usable ~= anim[2].usable and (anim[1].usable and 1 or 2) or nil
	local halfWidth = math_Clamp(hipSpan, MIN_HALF_WIDTH, MAX_HALF_WIDTH) * (oneLeg and ONE_LEG_WIDTH or 1)
	local legLength = math_max(anim[1].length, anim[2].length)
	local swingFraction = hg.GaitSwingFraction(speed)
	local runStance = math_Clamp(hg.GaitFlightFraction(swingFraction) / K.RUN_STANCE_FULL_FLIGHT, 0, 1)
	local maxStrideDrop = math_min(Lerp(runStance, MAX_STRIDE_DROP, K.RUN_STRIDE_DROP), IKFoot.GetFloat("max_body_drop")) * (ply:Crouching() and CROUCH_DROP_SCALE or 1)
	local strideLead, plannedDrop = 0, 0
	local rate = state.baseRate or 0
	if speed > MOVING_SPEED and rate > 0 then
		strideLead = speed * math_max(2 - swingFraction, 0) / (2 * rate) * IKFoot.GetFloat("stride_scale")
		local reach = legLength * LEAD_REACH_FRACTION
		local flat = math_min(strideLead * strideLead + halfWidth * halfWidth, reach * reach)
		local hipHeight = math_max(anim[1].hip.z, anim[2].hip.z) - origin.z - state.ankleHeight
		plannedDrop = math_Clamp(hipHeight - math_sqrt(reach * reach - flat), 0, maxStrideDrop)
	end

	return {
		origin = origin,
		vel = vel,
		speed = speed,
		moveDir = speed > 0 and vel / speed or bodyAng:Forward(),
		speedFraction = speedFraction,
		bodyYaw = bodyYaw,
		yawRate = yawRate,
		stance = stance,
		forward = forward,
		right = right,
		halfWidth = halfWidth,
		legLength = legLength,
		maxStrideDrop = maxStrideDrop,
		strideLead = strideLead,
		strideDrop = plannedDrop,
		oneLeg = oneLeg,
		onGround = ply:OnGround(),
		crouching = ply:Crouching(),
		sprintBlend = (ply.hg_isSprinting or ply:GetNWBool("hg_isSprinting", false)) and smoothstep(hg.GaitRunBlend(speed)) or 0,
		limp = {hg.GaitLegLimp(ply.organism, "lleg"), hg.GaitLegLimp(ply.organism, "rleg")},
		swingFraction = swingFraction,
		stagger = staggerInfo(ply),
		anim = anim,
	}
end

local function brokenAmount(power)
	return math_Clamp((BROKEN_POWER_START - power) / BROKEN_POWER_RANGE, 0, 1)
end

local function alignFoot(foot, carriedAng, animAng, animToe, weight, ankleHeight, toeLength, restYaw, roll)
	local normal = foot.groundNormal or vector_up
	if foot.needsYaw then
		foot.toeYaw = restYaw
		foot.needsYaw = nil
	end

	local yaw = foot.toeYaw or restYaw
	local pitch = 0
	if foot.swinging then
		local startYaw = foot.startYaw or restYaw
		yaw = startYaw + math_AngleDifference(restYaw, startYaw) * smoothstep(foot.t)
		weight = weight * (1 - SWING_ALIGN_RELEASE * math_sin(math.pi * foot.t))
		pitch = foot.pitch or 0
	elseif foot.landPitch and foot.landPitch > 0 then
		pitch = foot.landPitch * (1 - smoothstep(math_min((CurTime() - foot.landTime) / FOOT_FLAT_TIME, 1)))
		if pitch <= 0 then foot.landPitch = nil end
	end
	if weight <= 0 then return carriedAng end

	local flat = Angle(0, yaw, 0):Forward()
	flat = flat - normal * flat:Dot(normal)
	flat:Normalize()
	local toeDown = math.asin(math_Clamp((ankleHeight - TOE_HEIGHT) / math_max(toeLength, 1), 0, MAX_TOE_DROP)) - math.rad(pitch)
	local desired = flat * math.cos(toeDown) - normal * math_sin(toeDown)
	local aligned = rebase(animAng, animToe, vector_up, desired, normal)
	if roll ~= 0 then aligned:RotateAroundAxis(desired, roll) end
	if weight >= 1 then return aligned end

	return LerpVector(weight, carriedAng:Forward(), aligned:Forward()):AngleEx(LerpVector(weight, carriedAng:Up(), aligned:Up()))
end

local function solveLeg(ent, ids, foot, ankleTarget, weight, ctx, state, alignWeight, upperPower, lowerPower, sign)
	local hipMat, kneeMat, ankleMat = ent:GetBoneMatrix(ids.thigh), ent:GetBoneMatrix(ids.calf), ent:GetBoneMatrix(ids.foot)
	if not (hipMat and kneeMat and ankleMat) then return end

	local hip, knee0, ankle0 = hipMat:GetTranslation(), kneeMat:GetTranslation(), ankleMat:GetTranslation()
	local upperLength, lowerLength = hip:Distance(knee0), knee0:Distance(ankle0)
	if upperLength < 1 or lowerLength < 1 then return end

	local reachFraction = ctx.crouching and REACH_FRACTION or STANDING_REACH_FRACTION
	local maxReach = (upperLength + lowerLength) * reachFraction
	local toeMat = ids.toe and ent:GetBoneMatrix(ids.toe)
	local toeLength = toeMat and toeMat:GetTranslation():Distance(ankle0) or 0
	state.toeLength = toeLength
	local liftHeight = 0
	if foot.swinging then
		if foot.lift then
			local fade = 1 - smoothstep(math_min(foot.t / TOE_OFF_RELEASE, 1))
			ankleTarget = ankleTarget + foot.lift * fade
			liftHeight = foot.liftHeight * fade
		end
	else
		local lifted
		lifted, liftHeight = toeOffTarget(foot, hip, ankleTarget, maxReach, toeLength, state.ankleHeight, ctx.bodyYaw)
		foot.lift, foot.liftHeight = lifted - ankleTarget, liftHeight
		ankleTarget = lifted
	end

	local target = LerpVector(weight, ankle0, ankleTarget)
	target = LerpVector(0.3 + lowerPower * 0.7, ankle0, target)
	local toTarget = target - hip
	if toTarget:LengthSqr() > maxReach * maxReach then
		local flatLength = toTarget:Length2D()
		local maxFlat = math_sqrt(math_max(maxReach * maxReach - toTarget.z * toTarget.z, 0))
		if flatLength > maxFlat and flatLength > 0.01 then
			local pull = maxFlat / flatLength
			target = Vector(hip.x + toTarget.x * pull, hip.y + toTarget.y * pull, target.z)
			toTarget = target - hip
		end
	end
	local dist = toTarget:Length()
	if dist < 0.01 then return end
	local dir = toTarget / dist
	dist = math_Clamp(dist, math_abs(upperLength - lowerLength) + 0.5, maxReach)
	local ankle = hip + dir * dist

	local animAxis = (ankle0 - hip):GetNormalized()
	local bend0 = knee0 - hip
	local pole0 = bend0 - animAxis * bend0:Dot(animAxis) + ctx.forward * POLE_FORWARD_BIAS
	pole0 = pole0 - animAxis * pole0:Dot(animAxis)
	if pole0:LengthSqr() < 0.0001 then pole0 = ctx.right:Cross(animAxis) end
	pole0:Normalize()
	local pole = pole0 - dir * pole0:Dot(dir)
	if pole:LengthSqr() < 0.0001 then pole = ctx.forward - dir * ctx.forward:Dot(dir) end
	pole:Normalize()

	local along = (upperLength * upperLength - lowerLength * lowerLength + dist * dist) / (2 * dist)
	local injuredPole = (knee0 - hip) - dir * (knee0 - hip):Dot(dir)
	if injuredPole:LengthSqr() > 0.0001 then
		pole = LerpVector(upperPower, injuredPole:GetNormalized(), pole):GetNormalized()
	end
	local brokenUpper, brokenLower = brokenAmount(upperPower), brokenAmount(lowerPower)
	if brokenUpper > 0 then
		local twist = math.rad(sign * BROKEN_KNEE_TWIST * brokenUpper)
		pole = pole * math.cos(twist) + dir:Cross(pole) * math_sin(twist)
	end
	local knee = hip + dir * along + pole * math_sqrt(math_max(upperLength * upperLength - along * along, 0))
	local plane0, plane1 = animAxis:Cross(pole0), dir:Cross(pole)

	local footAng0 = ankleMat:GetAngles()
	local thighAng = rebase(hipMat:GetAngles(), bend0, plane0, knee - hip, plane1)
	local calfAng = rebase(kneeMat:GetAngles(), ankle0 - knee0, plane0, ankle - knee, plane1)
	local footAng = rebase(footAng0, ankle0 - knee0, plane0, ankle - knee, plane1)
	if brokenLower > 0 then
		local calfAxis = ankle - knee
		calfAxis:Normalize()
		calfAng:RotateAroundAxis(calfAxis, sign * BROKEN_CALF_TWIST * brokenLower)
	end

	if toeMat and alignWeight > 0 then
		local animToe = toeMat:GetTranslation() - ankle0
		if toeLength > 0.5 then
			animToe:Div(toeLength)
			local restYaw = ctx.bodyYaw - sign * (FOOT_SPLAY + BROKEN_FOOT_TWIST * brokenLower)
			footAng = alignFoot(foot, footAng, footAng0, animToe, alignWeight * weight, state.ankleHeight + liftHeight, toeLength, restYaw, sign * BROKEN_FOOT_ROLL * brokenLower)
		end
	end

	setBone(ent, ids.thigh, hip, thighAng, hipMat:GetScale())
	setBone(ent, ids.calf, knee, calfAng, kneeMat:GetScale())
	setBone(ent, ids.foot, ankle, footAng, ankleMat:GetScale())

	return knee
end

local function applyPelvis(ent, ply, state, bones)
	local pelvisOffset = pelvisOffsetOf(ply, state)
	if SERVER then
		local networkOffset = math.Round(pelvisOffset, 2)
		if ply.hg_IKPelvisOffset ~= networkOffset then
			ply.hg_IKPelvisOffset = networkOffset
			ply:SetNWFloat("HGIKPelvisOffset", networkOffset)
		end
	elseif state ~= ply.hg_FootIK then
		pelvisOffset = ply:GetNWFloat("HGIKPelvisOffset", pelvisOffset)
	end
	local pelvisMat = ent:GetBoneMatrix(bones.pelvis)
	if pelvisMat and math_abs(pelvisOffset) > 0.01 then
		local current = pelvisMat:GetTranslation()
		local alreadyOffset = state.pelvisFrame == FrameNumber() and current:DistToSqr(state.pelvisSet) < 0.0001
		if not alreadyOffset then
			local moved = Matrix(pelvisMat)
			moved:SetTranslation(current + vector_up * pelvisOffset)
			applyMatrix(ent, bones.pelvis, moved)
			state.pelvisSet = moved:GetTranslation()
			state.pelvisFrame = FrameNumber()
		end
	end

end

local function applyPose(ent, ply, state, bones, ctx)
	applyPelvis(ent, ply, state, bones)
	local weight = state.weight
	local alignWeight = IKFoot.GetFloat("align_feet") > 0 and 1 or 0
	state.appliedKnee = nil
	for index, ids in ipairs(bones.legs) do
		local foot = state.feet[index]
		if ctx.anim[index].usable and foot.ground then
			local normal = foot.groundNormal or vector_up
			local ground = foot.ground
			if foot.smoothGround and weight > 0 then
				if foot.smoothFrame ~= FrameNumber() then
					foot.smoothFrame = FrameNumber()
					local lag = LerpVector(1 - math_exp(-FOOT_POSE_SMOOTH * math_Clamp(FrameTime(), 0, 0.1)), foot.smoothGround, ground) - ground
					local lagLength = lag:Length()
					if lagLength > FOOT_MAX_LAG then lag:Mul(FOOT_MAX_LAG / lagLength) end
					foot.smoothGround = ground + lag
				end
			else
				foot.smoothGround = Vector(ground)
				foot.smoothFrame = FrameNumber()
			end
			if ground and not foot.swinging then foot.smoothGround.z = ground.z end
			local ankleTarget = foot.smoothGround + normal * state.ankleHeight
			local limb = index == 1 and "lleg" or "rleg"
			local upperPower = hg.GetLimbEffectiveness(ply.organism, limb, "up")
			local lowerPower = hg.GetLimbEffectiveness(ply.organism, limb, "down")
			local knee = solveLeg(ent, ids, foot, ankleTarget, weight, ctx, state, alignWeight, upperPower, lowerPower, LEGS[index].sign)
			state.appliedKnee = state.appliedKnee or knee and {bone = ids.calf, pos = knee}
		end
	end
end

local function alreadyApplied(ent, state)
	local applied = state.appliedKnee
	if not applied then return false end
	local mat = ent:GetBoneMatrix(applied.bone)

	return mat ~= nil and mat:GetTranslation():DistToSqr(applied.pos) < 0.0001
end

local function drawDebug(state)
	for index = 1, 2 do
		local foot = state.feet[index]
		if foot.planted then
			render.DrawWireframeBox(foot.planted, angle_zero, -K.DEBUG_BOX, K.DEBUG_BOX, K.DEBUG_PLANTED, true)
		end
		if foot.swinging and foot.target then
			render.DrawWireframeBox(foot.target, angle_zero, -K.DEBUG_BOX, K.DEBUG_BOX, K.DEBUG_SWING, true)
		end
	end
end

local function stepBody(ply, body, dt)
	local vel = ply:GetVelocity()
	local onGround = ply:OnGround()
	local flatVel = Vector(vel.x, vel.y, 0)
	if CLIENT and ply ~= LocalPlayer() then
		body.smoothVel = body.smoothVel and LerpVector(math_min(dt * VELOCITY_SMOOTH, 1), body.smoothVel, flatVel) or flatVel
		flatVel = Vector(body.smoothVel)
	end
	local rawAccel = (flatVel - body.lastVel) / dt
	local accelLength = rawAccel:Length()
	if accelLength > BODY_ACCEL_CLAMP then rawAccel:Mul(BODY_ACCEL_CLAMP / accelLength) end
	body.accel = body.accel + (rawAccel - body.accel) * math_min(dt * BODY_ACCEL_SMOOTH, 1)
	body.lastVel = flatVel

	local stagger = staggerInfo(ply)
	local speed = flatVel:Length()
	local target = Vector()
	if speed > BODY_LEAN_START_SPEED then
		local ramp = math_min((speed - BODY_LEAN_START_SPEED) / (BODY_LEAN_FULL_SPEED - BODY_LEAN_START_SPEED), 1)
		target = flatVel * (BODY_SPRINT_LEAN * ramp * ramp / speed)
	end
	if stagger then
		target = target + stagger.dir * STAGGER_LEAN * stagger.amount
		if body.staggerStart ~= stagger.start then
			body.staggerStart = stagger.start
			body.leanVel = body.leanVel + stagger.dir * STAGGER_LEAN_IMPULSE * stagger.power
		end
	end

	local force = (target - body.lean) * BODY_SPRING - body.leanVel * BODY_DAMPING - body.accel * BODY_ACCEL_GAIN
	body.leanVel = body.leanVel + force * dt
	body.lean = body.lean + body.leanVel * dt
	local leanLength = body.lean:Length()
	if leanLength > BODY_MAX_LEAN then body.lean:Mul(BODY_MAX_LEAN / leanLength) end

	if onGround then
		if body.airborne then
			if body.fallSpeed > LAND_MIN_SPEED then
				body.dropVel = body.dropVel + math_min(body.fallSpeed, LAND_MAX_SPEED) * LAND_GAIN
				body.landTime = CurTime()
			end
			body.fallSpeed = 0
		end
		body.airborne = false
	else
		body.airborne = true
		body.fallSpeed = math_max(body.fallSpeed, -vel.z)
	end

	body.dropVel = body.dropVel + (-body.drop * LAND_SPRING - body.dropVel * LAND_DAMPING) * dt
	body.drop = math_Clamp(body.drop + body.dropVel * dt, 0, LAND_MAX_DROP)
end

local function applyLean(ent, ply, body)
	local lean = body.lean
	local leanLength = lean:Length()
	if leanLength < 0.2 then return end

	if body.model ~= ply:GetModel() then
		body.model = ply:GetModel()
		body.spine = ply:LookupBone(SPINE_BONE)
	end
	if not body.spine then return end

	local mat = ent:GetBoneMatrix(body.spine)
	if not mat then return end
	mat = Matrix(mat)

	local current = mat:GetAngles()
	if body.leanFrame == FrameNumber() and body.leanSet and current:Forward():DistToSqr(body.leanSet:Forward()) < 0.00001 and current:Up():DistToSqr(body.leanSet:Up()) < 0.00001 then return end

	local ang = Angle(current)
	ang:RotateAroundAxis(vector_up:Cross(lean / leanLength), leanLength)
	mat:SetAngles(ang)
	applyMatrix(ent, body.spine, mat)
	body.leanSet = ang
	body.leanFrame = FrameNumber()
end

local function updateBody(ent, ply)
	if IKFoot.GetFloat("enabled") <= 0 then
		ply.hg_Body = nil

		return
	end
	if CLIENT and ply:GetPos():DistToSqr(EyePos()) > IKFoot.GetFloat("draw_distance") ^ 2 then return end

	local body = ply.hg_Body
	if not body then
		body = {
			lean = Vector(), leanVel = Vector(), accel = Vector(), lastVel = Vector(),
			drop = 0, dropVel = 0, fallSpeed = 0, frame = -1,
		}
		ply.hg_Body = body
	end

	if body.frame ~= FrameNumber() then
		body.frame = FrameNumber()
		stepBody(ply, body, math_Clamp(FrameTime(), 1 / 300, 1 / 20))
	end

	applyLean(ent, ply, body)

	return body
end

local function footIK(ent, ply)
	if not ply:IsPlayer() or not IKFoot.GetFloat then return end
	if not IKFoot.Enabled() then
		if ply.hg_FootIK or ply.hg_Body then
			IKFoot.HardReset(ply)
			ply.hg_Body = nil
		end

		return
	end
	if CLIENT and ent ~= ply or hardBlocked(ply) then
		ply.hg_FootIK = nil
		ply.hg_Body = nil
		resetPelvisOffset(ply)

		return
	end

	local body = updateBody(ent, ply)

	local eligible = softEligible(ply)
	local state = ply.hg_FootIK
	local bones = getBones(ply)
	if not bones then resetPelvisOffset(ply) return end
	if not state and not eligible then
		if CLIENT then
			ply.hg_IKHeight = ply.hg_IKHeight or {weight = 0, hop = 0, drop = 0}
			applyPelvis(ent, ply, ply.hg_IKHeight, bones)
		else
			resetPelvisOffset(ply)
		end
		return
	end

	state = state or newState()
	ply.hg_FootIK = state

	if state.frame == FrameNumber() then
		if not state.ctx or alreadyApplied(ent, state) then return end
		applyPose(ent, ply, state, bones, state.ctx)

		return
	end
	state.frame = FrameNumber()

	local dt = math_min(FrameTime(), 0.1)
	local blendSpeed = IKFoot.GetFloat("blend_speed")
	state.weight = math_Clamp(state.weight + (eligible and dt * blendSpeed or -dt * blendSpeed * 2), 0, 1)
	if eligible and body and body.landTime and CurTime() - body.landTime < 0.1 then state.weight = 1 end
	if state.weight <= 0 and not eligible then
		ply.hg_FootIK = nil
		state.pelvis = nil
		resetPelvisOffset(ply)
		if CLIENT then applyPelvis(ent, ply, state, bones) end

		return
	end

	local anim = readAnim(ent, ply, bones)
	if not anim then return end
	local org = ply.organism
	state.sluggish = org and math_max(math_Clamp(((tonumber(org.depression) or 0) - 0.1) / 0.5, 0, 1), math_Clamp(tonumber(org.despairShake) or 0, 0, 1)) or 0
	local ctx = buildContext(ply, state, anim, dt)
	state.ctx = ctx
	local rise = absorbOriginJump(ply, state, ctx)

	updateFeet(ply, state, ctx, dt)
	updateDrop(state, ctx, dt)
	state.hop = gaitBob(state, ctx)
	updatePelvis(ply, state, dt, rise)
	applyPose(ent, ply, state, bones, ctx)

	if CLIENT and IKFoot.GetFloat("debug") > 0 then drawDebug(state) end
end

local headBoneCache = {}

function hg.FootIK(ent, ply)
	if not IKFoot.Enabled or not IKFoot.Enabled() then
		ply.hg_IKHeadOffset = nil

		return footIK(ent, ply)
	end
	if SERVER or ent ~= ply or ply.hg_IKHeadFrame == FrameNumber() then return footIK(ent, ply) end

	local model = ply:GetModel()
	local head = headBoneCache[model]
	if head == nil then
		head = ply:LookupBone("ValveBiped.Bip01_Head1") or false
		headBoneCache[model] = head
	end
	local before = head and ent:GetBoneMatrix(head)
	before = before and before:GetTranslation()

	footIK(ent, ply)

	local after = before and ent:GetBoneMatrix(head)
	after = after and after:GetTranslation()
	ply.hg_IKHeadOffset = after and after - before or nil
	ply.hg_IKHeadPos = after
	ply.hg_IKHeadFrame = FrameNumber()
end

function hg.GetIKHeadOffset(ply)
	local offset = ply.hg_IKHeadOffset
	if not offset or FrameNumber() - (ply.hg_IKHeadFrame or 0) > 2 then return end

	return offset
end

function hg.GetIKGunShift(ent, ply)
	local offset = hg.GetIKHeadOffset(ply)
	if not offset then return end

	local head = headBoneCache[ply:GetModel()]
	local mat = head and ent:GetBoneMatrix(head)
	local applied = ply.hg_IKHeadPos
	if mat and applied and mat:GetTranslation():DistToSqr(applied) < 0.01 then return end

	return offset
end

function IKFoot.HardReset(ply)
	if not IsValid(ply) then return end
	ply.hg_FootIK = nil
	ply.hg_IKPose = nil
	if SERVER then ply.hg_Body = nil end
	resetPelvisOffset(ply)
end

function hg.CaptureIKPose(ent)
	if not CLIENT or not ent:IsPlayer() or not IKFoot.Enabled() then return end
	local matrices = {}
	for bone = 0, ent:GetBoneCount() - 1 do
		local matrix = ent:GetBoneMatrix(bone)
		if matrix then matrices[bone] = Matrix(matrix) end
	end
	ent.hg_IKPose = {frame = FrameNumber(), origin = ent:GetPos(), model = ent:GetModel(), matrices = matrices}
end

local serverPose = {chains = {}}
serverPose.__index = serverPose

function serverPose:GetBoneChain(bone)
	local chains = self.chains[self.model]
	if not chains then
		chains = {}
		self.chains[self.model] = chains
	end
	local chain = chains[bone]
	if not chain then
		chain = {}
		local current = bone
		while current and current >= 0 and not chain[current] do
			chain[current] = true
			current = self.ply:GetBoneParent(current)
		end
		chains[bone] = chain
	end
	return chain
end

function serverPose:GetBoneMatrix(bone)
	local matrix = self.matrices[bone]
	if not matrix then
		local original = self.ply:GetBoneMatrix(bone)
		if not original then return end
		matrix = Matrix(original)
		self.matrices[bone] = matrix
		self.applied[bone] = 0
	end
	local edits = self.edits
	local count = #edits
	local applied = self.applied[bone]
	if applied < count then
		local chain = self:GetBoneChain(bone)
		for i = applied + 1, count do
			local edit = edits[i]
			if chain[edit.bone] then matrix = edit.transform * matrix end
		end
		self.matrices[bone] = matrix
		self.applied[bone] = count
	end
	return matrix
end

local function updateServerPose(ply)
	local origin = ply:GetPos()
	local pose = ply.hg_IKPose
	if pose and pose.frame == FrameNumber() and pose.model == ply:GetModel() and pose.origin:DistToSqr(origin) < 0.0001 then return pose end
	if ply.SetupBones then ply:SetupBones() end
	pose = setmetatable({ply = ply, frame = FrameNumber(), origin = origin, model = ply:GetModel(), matrices = {}, applied = {}, edits = {}}, serverPose)
	ply.hg_IKPose = pose
	if IKFoot.Enabled() then hg.FootIK(pose, ply) end
	return pose
end

function hg.GetIKBoneMatrix(ent, bone)
	if ent.hg_ArmPose then
		local armMatrix = hg.GetTPIKArmMatrix(ent, bone)
		if armMatrix then return armMatrix end
	end
	if not ent:IsPlayer() then return ent:GetBoneMatrix(bone) end
	if CLIENT then
		local pose = ent.hg_IKPose
		local matrix = pose and FrameNumber() - pose.frame <= 2 and pose.model == ent:GetModel() and pose.matrices[bone]
		if not matrix then return ent:GetBoneMatrix(bone) end
		local shift = ent:GetPos() - pose.origin
		if shift:IsZero() then return matrix end
		matrix = Matrix(matrix)
		matrix:SetTranslation(matrix:GetTranslation() + shift)
		return matrix
	end
	local pose = updateServerPose(ent)
	if pose and pose.frame == FrameNumber() and pose.model == ent:GetModel() and pose.origin:DistToSqr(ent:GetPos()) < 0.0001 then
		return pose:GetBoneMatrix(bone) or ent:GetBoneMatrix(bone)
	end
	return ent:GetBoneMatrix(bone)
end

if SERVER then
	hook.Add("Tick", "HGFootIKPose", function()
		if not IKFoot.GetFloat or not hg.GaitStepRate then return end
		if not IKFoot.Enabled() then
			for _, ply in player.Iterator() do
				if ply.hg_FootIK or ply.hg_Body or ply.hg_IKPelvisOffset ~= 0 then IKFoot.HardReset(ply) end
			end

			return
		end
		for _, ply in player.Iterator() do
			if ply:Alive() then updateServerPose(ply) else IKFoot.HardReset(ply) end
		end
	end)
end
