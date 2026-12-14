-- arghahghahaha randgdol tumbel melecity so tuff
local player_GetAll = player.GetAll
local util_TraceLine = util.TraceLine
local util_TraceHull = util.TraceHull
local IsValid = IsValid
local CurTime = CurTime

local tumbleBoneBreakSounds = {
    "owfuck1.mp3",
    "owfuck2.mp3",
    "owfuck3.mp3",
    "owfuck4.mp3",
    "owfuck5.mp3",
    "owfuck6.mp3",
    "owfuck7.mp3",
    "owfuck8.mp3",
    "owfuck9.mp3",
    "owfuck10.mp3",
    "newbonebreak/break1.wav",
    "newbonebreak/break2.wav",
    "newbonebreak/break3.wav",
    "newbonebreak/break4.wav",
    "newbonebreak/break5.wav",
    "newbonebreak/break6.wav",
    "newbonebreak/break7.wav",
    "newbonebreak/break8.wav",
    "newbonebreak/break9.wav",
    "newbonebreak/break10.wav",
}

local function PlayBoneBreakSound(entity)
    entity:EmitSound(tumbleBoneBreakSounds[math.random(#tumbleBoneBreakSounds)])
end

local TUMBLE_SPEED_THRESHOLD = 250
local TUMBLE_COOLDOWN = 2
local GAP_CHECK_DIST = 30

local BASE_TRIP_CHANCE = 0.05
local MAX_TRIP_CHANCE = 0.6
local BODY_TRIP_CHANCE = 0.3
local CLUMSY_BODY_TRIP_CHANCE = 0.55
local WALL_BASE_TRIP_CHANCE = 0.15
local WALL_HIGH_TRIP_CHANCE = 0.6
local WALL_LOW_TRIP_CHANCE = 0.3
local DOOR_TRIP_MUL = 0.6
local DOOR_CRASH_DAMAGE = 220
local DOOR_CRASH_FULL_SPEED = 450
local LEDGE_BASE_TRIP_CHANCE = 0.01
local LEDGE_CLUMSY_TRIP_CHANCE = 0.25
local LEDGE_LIMP_TRIP_CHANCE = 0.2
local LEDGE_IMPAIRMENT_SCALE = 0.4
local SLIP_TRIP_CHANCE = 0.4
local TRIP_BREAK_CHANCE = 0.15
local GAP_CHECK_AHEAD = 18
local COLLISION_TRACE_MINS = Vector(-15, -15, -16)
local COLLISION_TRACE_MAXS = Vector(15, 15, 24)
local COLLISION_CONTACT_SKIN = 2
local COLLISION_MIN_HEAD_ON = 0.5
local COLLISION_COOLDOWN = 1
local COLLISION_STUMBLE_SLOWDOWN = 450
local COLLISION_STUMBLE_TIME = 0.18
local COLLISION_DAMAGE_MUL = 0.08
local COLLISION_DAMAGE_TIME = 0.9
local SHOVE_RECOVERY_DELAY = 2
local SHOVE_STAGGER_POWER = 0.65
local COLLISION_SOUNDS = {
    "raminto/ram1.wav",
    "raminto/ram2.wav",
    "raminto/ram3.wav"
}

local function PlayCollisionSound(ply)
    ply:EmitSound(COLLISION_SOUNDS[math.random(#COLLISION_SOUNDS)], 75, math.random(96, 104), 1)
end

local function StumbleFromCollision(ply)
    PlayCollisionSound(ply)
    ply:SetNetVar("slowDown", COLLISION_STUMBLE_SLOWDOWN)
    ply:ViewPunch(Angle(math.random(2) == 1 and -18 or 18, math.random(-2, 2), math.random(-4, 4)))

    timer.Create("hg_tumble_collision_slowdown_" .. ply:EntIndex(), COLLISION_STUMBLE_TIME, 1, function()
        if IsValid(ply) and ply:GetNetVar("slowDown", 0) <= COLLISION_STUMBLE_SLOWDOWN then
            ply:SetNetVar("slowDown", 0)
        end
    end)
end

local function GetRagdollBonePhysics(ragdoll, boneName)
    local bone = ragdoll:LookupBone(boneName)
    if not bone then return end

    local physbone = ragdoll:TranslateBoneToPhysBone(bone)
    if not physbone or physbone < 0 then return end

    local phys = ragdoll:GetPhysicsObjectNum(physbone)
    return IsValid(phys) and phys or nil
end

local function PreserveRagdollMomentum(ragdoll, velocity)
    local totalMass = 0
    local momentum = Vector(0, 0, 0)

    for physbone = 0, ragdoll:GetPhysicsObjectCount() - 1 do
        local phys = ragdoll:GetPhysicsObjectNum(physbone)
        if not IsValid(phys) or not phys:IsMotionEnabled() then continue end

        local mass = math.max(phys:GetMass(), 0)
        totalMass = totalMass + mass
        momentum = momentum + phys:GetVelocity() * mass
    end

    if totalMass <= 0 then return end
    local correction = velocity - momentum / totalMass

    for physbone = 0, ragdoll:GetPhysicsObjectCount() - 1 do
        local phys = ragdoll:GetPhysicsObjectNum(physbone)
        if not IsValid(phys) or not phys:IsMotionEnabled() then continue end
        phys:AddVelocity(correction)
        phys:Wake()
    end
end

local function ApplyTripInertia(ply, ragdoll, tripType, velocity, collisionTrace, highWallHit)
    local direction = Vector(velocity.x, velocity.y, 0)
    if direction:LengthSqr() <= 0.001 then
        direction = ply:EyeAngles():Forward()
        direction.z = 0
    end
    if direction:LengthSqr() <= 0.001 then return end
    direction:Normalize()

    local fallsBackward = tripType == "slip" or (tripType == "wall" and highWallHit)
    local fallDirection = direction * (fallsBackward and -1 or 1)
    local strength = math.Clamp(velocity:Length2D() * 0.45, 100, 190)
    local spine = GetRagdollBonePhysics(ragdoll, "ValveBiped.Bip01_Spine2")
    local pelvis = GetRagdollBonePhysics(ragdoll, "ValveBiped.Bip01_Pelvis")
    local leftCalf = GetRagdollBonePhysics(ragdoll, "ValveBiped.Bip01_L_Calf")
    local rightCalf = GetRagdollBonePhysics(ragdoll, "ValveBiped.Bip01_R_Calf")

    if IsValid(spine) then spine:AddVelocity(fallDirection * strength + Vector(0, 0, -strength * 0.45)) end
    if IsValid(pelvis) then pelvis:AddVelocity(fallDirection * strength * 0.35 + Vector(0, 0, -strength * 0.2)) end

    local legVelocity = -fallDirection * strength * 0.7 + Vector(0, 0, strength * 0.08)
    if IsValid(leftCalf) then leftCalf:AddVelocity(legVelocity) end
    if IsValid(rightCalf) then rightCalf:AddVelocity(legVelocity) end

    if collisionTrace then
        ply.hgSprintCollisionDamageMul = COLLISION_DAMAGE_MUL
        ply.hgSprintCollisionDamageUntil = CurTime() + COLLISION_DAMAGE_TIME
    end

    PreserveRagdollMomentum(ragdoll, velocity)
end

function hg.TriggerSprintCollisionRagdoll(ply, trace, velocity)
    if not IsValid(ply) or not ply:Alive() or ply:InVehicle() or IsValid(ply.FakeRagdoll) then return false end

    hg.Fake(ply, nil, nil, nil, "shove")
    local ragdoll = ply.FakeRagdoll
    if not IsValid(ragdoll) then return false end

    ApplyTripInertia(ply, ragdoll, "ragdoll", velocity, trace)
    ply.fakecd = CurTime() + SHOVE_RECOVERY_DELAY
    ply.nextTumbleCheck = CurTime() + TUMBLE_COOLDOWN
    ply.hgNextCollisionTrip = CurTime() + TUMBLE_COOLDOWN

    return true
end

function hg.TriggerSprintCollisionStumble(ply, direction, power)
    if not IsValid(ply) or not ply:Alive() or IsValid(ply.FakeRagdoll) then return false end

    StumbleFromCollision(ply)

    return hg.StartStagger(ply, direction or -ply:GetForward(), power or SHOVE_STAGGER_POWER)
end

local function ScaleTripChance(ply, org, tripChance, ignorePanic)
    local disorientation = org.disorientation or 0
    if disorientation > 0.1 then
        tripChance = tripChance + disorientation * 0.05
    end

    local stamina = org.stamina and org.stamina[1] or 100
    local maxStamina = (org.stamina and org.stamina.max) or 100
    if stamina < maxStamina then
        local staminaPenalty = (maxStamina - stamina) / maxStamina
        tripChance = tripChance + staminaPenalty * 0.2
    end

    local panic = not ignorePanic and hg.GetPanicLevel and hg.GetPanicLevel(org) or 0
    if panic > 0 then
        local K = hg.PsycheCombat
        tripChance = (tripChance + panic * K.panicTripAdd) * (1 + panic * K.panicTripMul)
    end

    if org.superfighter then
        tripChance = tripChance * 0.1
    end
    if org.noradrenaline and org.noradrenaline > 0 then
        tripChance = tripChance * 0.1
    end
    if org.berserk and org.berserk > 0 then
        tripChance = tripChance * 0.1
    end

    local traumaChanceMul = hg.organism.GetTraumaRagdollChanceMul and hg.organism.GetTraumaRagdollChanceMul(org) or 1
    tripChance = tripChance * traumaChanceMul
    tripChance = tripChance * (ply.GetTraitMultiplier and ply:GetTraitMultiplier("terrain_trip_chance", 1) or 1)

    return math.Clamp(tripChance, 0, MAX_TRIP_CHANCE)
end

hg.ScaleTripChance = ScaleTripChance

local function LedgeTripChance(ply, org)
    local base = LEDGE_BASE_TRIP_CHANCE
    if ply.HasTrait and ply:HasTrait("clumsy") then base = base + LEDGE_CLUMSY_TRIP_CHANCE end
    if ply.organism and hg.GaitLegLimp then
        base = base + math.max(hg.GaitLegLimp(ply.organism, "lleg"), hg.GaitLegLimp(ply.organism, "rleg")) * LEDGE_LIMP_TRIP_CHANCE
    end

    local scaled = ScaleTripChance(ply, org, base)
    if scaled <= base then return scaled end

    return math.min(base + (scaled - base) * LEDGE_IMPAIRMENT_SCALE, MAX_TRIP_CHANCE)
end

local function ExecuteTrip(ply, org, tripType, velocity, collisionTrace, trHighHit, breakChance)
    hg.Fake(ply, nil, nil, nil, "trip_" .. tripType)
    --mcity reference?
    if not org.superfighter then
        if math.random() < breakChance then
            PlayBoneBreakSound(ply)

            if tripType == "wall" then
                if trHighHit then
                    org.jaw = 1
                else
                    if math.random(1, 2) == 1 then
                        org.rleg = 1
                    else
                        org.lleg = 1
                    end
                end
            elseif tripType == "ragdoll" then
                if math.random(1, 2) == 1 then
                    org.rarm = 1
                else
                    org.larm = 1
                end
            else
                ply:EmitSound("physics/body/body_medium_break"..math.random(2,4)..".wav")
            end
        end
    end

    local ragdoll = ply.FakeRagdoll
    if IsValid(ragdoll) then
        if collisionTrace then
            PlayCollisionSound(ply)
        end
        ApplyTripInertia(ply, ragdoll, tripType, velocity, collisionTrace, trHighHit)

        timer.Simple(0, function()
            if IsValid(ply) then hg.StunPlayer(ply) end
        end)

        local recoveryDelay = 2
        if (org.consciousness or 1) < 0.5 then recoveryDelay = 4 end
        ply.fakecd = CurTime() + recoveryDelay
    end

    ply.nextTumbleCheck = CurTime() + TUMBLE_COOLDOWN
    ply.hgNextCollisionTrip = CurTime() + TUMBLE_COOLDOWN
end

local TRIP_FORWARD_MIN_SPEED = 130

function hg.TripForward(ply)
    if not IsValid(ply) or not ply:Alive() or ply:InVehicle() or IsValid(ply.FakeRagdoll) then return false end

    local org = ply.organism
    if not org then return false end

    local velocity = ply:GetVelocity()
    velocity.z = 0
    local forward = ply:EyeAngles():Forward()
    forward.z = 0
    forward:Normalize()

    if velocity:Length2D() < 30 or velocity:Dot(forward) < 0 then
        velocity = forward * TRIP_FORWARD_MIN_SPEED
    elseif velocity:Length2D() < TRIP_FORWARD_MIN_SPEED then
        velocity = velocity:GetNormalized() * TRIP_FORWARD_MIN_SPEED
    end

    ExecuteTrip(ply, org, "weak", velocity, nil, nil, 0)

    return IsValid(ply.FakeRagdoll)
end

local function TumbleThreshold(org)
    local stamina = org.stamina and org.stamina[1] or 100
    local threshold = TUMBLE_SPEED_THRESHOLD * math.Clamp(org.consciousness or 1, 0.5, 1.0)
    if stamina < 20 then
        threshold = threshold * 0.8
    end

    return threshold * math.Clamp(1 - (org.disorientation or 0) * 0.05, 0.5, 1.0)
end

local function CollisionTripCheck(ply, org, velocity)
    local speed = velocity:Length2D()
    local threshold = TumbleThreshold(org)
    if speed < threshold then return false end

    local forward = Vector(velocity.x / speed, velocity.y / speed, 0)
    local center = ply:WorldSpaceCenter()
    local trWall = util_TraceHull({
        start = center,
        endpos = center + forward * (speed * engine.TickInterval() + COLLISION_CONTACT_SKIN),
        mins = COLLISION_TRACE_MINS,
        maxs = COLLISION_TRACE_MAXS,
        filter = {ply, ply:GetVehicle()},
        mask = MASK_PLAYERSOLID
    })
    if not trWall.Hit or trWall.HitSky or trWall.StartSolid or trWall.HitNormal.z >= 0.3 then return false end

    local headOn = -trWall.HitNormal:Dot(forward)
    local impactSpeed = speed * headOn
    if headOn < COLLISION_MIN_HEAD_ON or impactSpeed < threshold then return false end

    local ent = trWall.Entity
    local isBody = IsValid(ent) and (ent:IsPlayer() or ent:IsNPC() or ent:IsRagdoll())
    if IsValid(ent) and not isBody then
        local phys = ent:GetPhysicsObject()
        if IsValid(phys) and phys:GetMass() < 8 then return false end
    end

    local clumsy = ply.HasTrait and ply:HasTrait("clumsy")
    local isDoor = IsValid(ent) and not isBody and hgIsDoor and hgIsDoor(ent) and not ent:GetNoDraw()
    if isDoor then
        local impact = math.Clamp(impactSpeed / DOOR_CRASH_FULL_SPEED, 0.5, 1.5)
        hgKickDoor(ent, ply, impact, forward, false)
        hgDamageDoor(ent, impact * DOOR_CRASH_DAMAGE * math.Rand(0.8, 1.2), forward)
    end

    local tripType, trHighHit, tripChance = "ragdoll", false, clumsy and CLUMSY_BODY_TRIP_CHANCE or BODY_TRIP_CHANCE
    if not isBody then
        local highStart = ply:GetPos() + Vector(0, 0, 35)
        trHighHit = util_TraceLine({
            start = highStart,
            endpos = highStart + forward * 30,
            filter = ply,
            mask = MASK_PLAYERSOLID
        }).Hit
        tripType = "wall"
        tripChance = WALL_BASE_TRIP_CHANCE + math.Clamp((impactSpeed - 250) / 300, 0, 1) * (trHighHit and WALL_HIGH_TRIP_CHANCE or WALL_LOW_TRIP_CHANCE)
        if isDoor then tripChance = tripChance * DOOR_TRIP_MUL end
    end

    if (ply.hg_isSprinting or clumsy) and math.random() < ScaleTripChance(ply, org, tripChance) then
        ExecuteTrip(ply, org, tripType, velocity, trWall, trHighHit, TRIP_BREAK_CHANCE)
    else
        StumbleFromCollision(ply)
        hg.StartStagger(ply, -forward, math.Clamp(impactSpeed / 320, 0.35, 1))
        ply.hgNextCollisionTrip = CurTime() + COLLISION_COOLDOWN
    end

    return true
end

hook.Add("Think", "stanleytumbler", function()
    for _, ply in ipairs(player_GetAll()) do
        local prevVelocity = ply.hgTumblePrevVelocity
        ply.hgTumblePrevVelocity = nil

        if not IsValid(ply) or not ply:Alive() or ply:InVehicle() then continue end

        if IsValid(ply.FakeRagdoll) then continue end

        if ply:GetMoveType() == MOVETYPE_NOCLIP or not ply:IsOnGround() then continue end

        local velocity = ply:GetVelocity()
        ply.hgTumblePrevVelocity = velocity
        local org = ply.organism or {}

        if (ply.hgNextCollisionTrip or 0) <= CurTime() then
            local impactVelocity = prevVelocity and prevVelocity:Length2DSqr() > velocity:Length2DSqr() and prevVelocity or velocity
            if CollisionTripCheck(ply, org, impactVelocity) then continue end
        end

        if (ply.nextTumbleCheck or 0) > CurTime() then continue end
        ply.nextTumbleCheck = CurTime() + 0.1
        local speed = velocity:Length2D()

        if speed < TumbleThreshold(org) then continue end

        local tripChance = BASE_TRIP_CHANCE
        local shouldTrip = false
        local tripType = "none"

        local forward = Vector(velocity.x, velocity.y, 0)
        if forward:LengthSqr() <= 0.001 then continue end
        forward.z = 0
        forward:Normalize()

        local pos = ply:GetPos()

        do
            local checkPos = pos + forward * GAP_CHECK_AHEAD
            local trGround = util_TraceLine({
                start = checkPos + Vector(0,0,10),
                endpos = checkPos - Vector(0,0,GAP_CHECK_DIST),
                filter = ply,
                mask = MASK_SOLID
            })

            if not trGround.Hit then
                shouldTrip = true
                tripType = "gap"
                tripChance = LedgeTripChance(ply, org)
            end
        end

        if not shouldTrip then
            ply.eyeAnglesOld = ply.eyeAnglesOld or ply:EyeAngles()
            local cosine = ply:EyeAngles():Forward():Dot(ply.eyeAnglesOld:Forward())

            if speed > 200 and cosine <= 0.99 then
                local tr = util_TraceLine({ start = pos, endpos = pos - Vector(0,0,1), filter = ply })
                local surfaceData = tr and tr.Hit and tr.SurfaceProps and util.GetSurfaceData(tr.SurfaceProps)
                if surfaceData and surfaceData.friction < 0.2 then
                    shouldTrip = true
                    tripType = "slip"
                    tripChance = tripChance + SLIP_TRIP_CHANCE
                end
            end
            ply.eyeAnglesOld = ply:EyeAngles()
        end

        if tripType ~= "gap" then tripChance = ScaleTripChance(ply, org, tripChance) end

        if shouldTrip then
            if math.random() < tripChance then
                ExecuteTrip(ply, org, tripType, velocity, nil, false, TRIP_BREAK_CHANCE)
            else
                ply:ViewPunch(Angle(2, 0, 0))
                if tripType ~= "gap" then
                    hg.StartStagger(ply, tripType == "slip" and -forward or forward, math.Clamp(speed / 320, 0.35, 1))
                end
                ply.nextTumbleCheck = CurTime() + 1
            end
        end
    end
end)

local STEP_TRIP_MIN_SPEED = 160
local STEP_STEEP_MIN_SPEED = 40
local STEP_STEEP_SPEED_FLOOR = 0.2
local STEP_TRIP_FULL_SPEED = 300
local STEP_TRIP_COOLDOWN = 0.6
local STEP_HALF_WIDTH = 4.5
local STEP_TOE_HEIGHT = 3
local STEP_UP_LIMIT = 18
local STEP_LEDGE_DROP = 24
local STEP_LEVEL_TOLERANCE = 2
local STEP_UNEVEN_HEIGHT = 7
local STEP_FLIGHT_RISK = 1
local STEP_SPRINTER_MUL = 0.5
local STEP_BREAK_CHANCE = 0.05
local STEP_HULL_MINS = Vector(-2, -2, 0)
local STEP_HULL_MAXS = Vector(2, 2, 2)
local STEP_HAZARD_CHANCE = {
    wall = 0.15,
    toe = 0.07,
    steep = 0.25,
    slope = 0.05,
    uneven = 0.01,
}
local STEP_SLOPE_FLAT_Z = 0.9
local STEP_PLANE_DOT = 0.97
local STEP_CONTACT_REACH = 24
local UP = Vector(0, 0, 1)

local function StepTraceFilter(ply)
    return function(ent)
        return ent ~= ply and not ent:IsPlayer() and not ent:IsNPC()
    end
end

local function GroundNormal(pos, filter)
    local tr = util_TraceLine({
        start = pos + Vector(0, 0, 2),
        endpos = pos - Vector(0, 0, STEP_LEDGE_DROP),
        filter = filter,
        mask = MASK_PLAYERSOLID,
    })
    if tr.Hit and tr.HitNormal.z >= 0.5 then return tr.HitNormal end

    return UP
end

local function PlaneZ(pos, normal, x, y)
    return pos.z - (normal.x * (x - pos.x) + normal.y * (y - pos.y)) / normal.z
end

local function GroundAt(x, y, topZ, bottomZ, filter)
    return util_TraceLine({
        start = Vector(x, y, topZ),
        endpos = Vector(x, y, bottomZ),
        filter = filter,
        mask = MASK_PLAYERSOLID,
    })
end

local function StepHazard(ply, pos, landing, filter)
    local normal = GroundNormal(pos, filter)
    local expectedZ = PlaneZ(pos, normal, landing.x, landing.y)
    local footStart = Vector(pos.x, pos.y, pos.z + STEP_TOE_HEIGHT)
    local trWall = util_TraceLine({
        start = footStart + Vector(0, 0, STEP_UP_LIMIT),
        endpos = Vector(landing.x, landing.y, expectedZ + STEP_TOE_HEIGHT + STEP_UP_LIMIT),
        filter = filter,
        mask = MASK_PLAYERSOLID,
    })
    if trWall.Hit and not trWall.StartSolid and trWall.HitNormal.z < 0.7 then return "wall", trWall end

    local trGround = GroundAt(landing.x, landing.y, math.max(pos.z, expectedZ) + STEP_UP_LIMIT + 2, math.min(pos.z, expectedZ) - STEP_LEDGE_DROP, filter)
    if not trGround.Hit then return "gap" end
    local clumsy = ply.HasTrait and ply:HasTrait("clumsy")
    local heightDiff = trGround.HitPos.z - pos.z
    local deviation = trGround.HitPos.z - expectedZ
    local coplanar = normal:Dot(trGround.HitNormal) >= STEP_PLANE_DOT and math.abs(deviation) < STEP_UNEVEN_HEIGHT
    local walkableZ = hg.WalkableNormalZ and hg.WalkableNormalZ(ply) or hg.WALKABLE_NORMAL_Z or 0.7
    if trGround.HitNormal.z < walkableZ then
        if coplanar and not clumsy then return end

        return "steep"
    end
    local slopeSeverity = math.Clamp((STEP_SLOPE_FLAT_Z - trGround.HitNormal.z) / (STEP_SLOPE_FLAT_Z - walkableZ), 0, 1)

    local trToe = util_TraceHull({
        start = footStart,
        endpos = Vector(landing.x, landing.y, expectedZ + STEP_TOE_HEIGHT),
        mins = STEP_HULL_MINS,
        maxs = STEP_HULL_MAXS,
        filter = filter,
        mask = MASK_PLAYERSOLID,
    })
    local toeHit = trToe.Hit and not trToe.StartSolid and trToe.HitNormal.z < 0.7
    if toeHit and deviation <= STEP_LEVEL_TOLERANCE then return "toe", trToe end
    if coplanar then
        if clumsy and slopeSeverity > 0 and math.abs(heightDiff) >= STEP_UNEVEN_HEIGHT then return "slope", nil, slopeSeverity end

        return
    end
    if slopeSeverity > 0 and math.abs(deviation) >= STEP_UNEVEN_HEIGHT then return "slope", nil, slopeSeverity end
    if toeHit or math.abs(deviation) >= STEP_UNEVEN_HEIGHT then return "uneven" end
end

local function StepContact(ply, hazard, moveDir, filter)
    if hazard ~= "wall" and hazard ~= "toe" and hazard ~= "gap" then return true end
    if not ply:IsOnGround() then return hazard == "gap" end

    local pos = ply:GetPos()
    local normal = GroundNormal(pos, filter)
    local ahead = pos + moveDir * STEP_CONTACT_REACH
    local aheadZ = PlaneZ(pos, normal, ahead.x, ahead.y)

    if hazard == "wall" then
        local tr = util_TraceLine({
            start = pos + Vector(0, 0, STEP_TOE_HEIGHT + STEP_UP_LIMIT),
            endpos = Vector(ahead.x, ahead.y, aheadZ + STEP_TOE_HEIGHT + STEP_UP_LIMIT),
            filter = filter,
            mask = MASK_PLAYERSOLID,
        })

        return tr.Hit and not tr.StartSolid and tr.HitNormal.z < 0.7
    end

    if hazard == "toe" then
        local tr = util_TraceHull({
            start = pos + Vector(0, 0, STEP_TOE_HEIGHT),
            endpos = Vector(ahead.x, ahead.y, aheadZ + STEP_TOE_HEIGHT),
            mins = STEP_HULL_MINS,
            maxs = STEP_HULL_MAXS,
            filter = filter,
            mask = MASK_PLAYERSOLID,
        })

        return tr.Hit and not tr.StartSolid and tr.HitNormal.z < 0.7
    end

    return not GroundAt(ahead.x, ahead.y, math.max(pos.z, aheadZ) + 2, math.min(pos.z, aheadZ) - STEP_LEDGE_DROP, filter).Hit
end

local LIMP_TRIP_MIN_LIMP = 0.3
local LIMP_TRIP_SAFE_SPEED = 105
local LIMP_TRIP_FULL_SPEED = 230
local LIMP_TRIP_CHANCE = 0.55
local LIMP_TRIP_COOLDOWN = 0.4

local function LimpTripCheck(ply, stepIndex, speed, velocity, moveDir)
    if speed <= LIMP_TRIP_SAFE_SPEED or ply:Crouching() then return false end
    local org = ply.organism
    if not org or not hg.GaitLegLimp then return false end

    local limp = hg.GaitLegLimp(org, stepIndex == 1 and "rleg" or "lleg")
    if limp < LIMP_TRIP_MIN_LIMP then return false end

    local overspeed = math.Clamp((speed - LIMP_TRIP_SAFE_SPEED) / (LIMP_TRIP_FULL_SPEED - LIMP_TRIP_SAFE_SPEED), 0, 1)
    local tripChance = math.min(ScaleTripChance(ply, org, LIMP_TRIP_CHANCE * limp * overspeed), MAX_TRIP_CHANCE)

    if math.random() < tripChance then
        ply.hgNextStepTrip = CurTime() + LIMP_TRIP_COOLDOWN
        timer.Simple(0, function()
            if not IsValid(ply) or not ply:Alive() or IsValid(ply.FakeRagdoll) or ply:GetMoveType() ~= MOVETYPE_WALK then return end
            ExecuteTrip(ply, org, "limp", velocity, nil, false, 0)
        end)

        return true
    end
    if math.random() > overspeed then return false end
    ply.hgNextStepTrip = CurTime() + LIMP_TRIP_COOLDOWN

    ply:ViewPunch(Angle(2 + overspeed * 4, 0, (stepIndex == 1 and 1 or -1) * (1 + overspeed * 2)))
    hg.StartStagger(ply, moveDir, 0.3 + overspeed * 0.5)

    return true
end

function hg.FootstepTripCheck(ply, stepIndex, rate, swingFraction)
    if not ply:Alive() or IsValid(ply.FakeRagdoll) or ply:InVehicle() or ply:GetMoveType() ~= MOVETYPE_WALK then return end
    if (ply.hgNextStepTrip or 0) > CurTime() or (ply.nextTumbleCheck or 0) > CurTime() + 1 then return end

    local velocity = ply:GetVelocity()
    local speed = velocity:Length2D()
    if speed < STEP_STEEP_MIN_SPEED then return end

    local moveDir = Vector(velocity.x / speed, velocity.y / speed, 0)
    if LimpTripCheck(ply, stepIndex, speed, velocity, moveDir) then return end
    local right = Vector(moveDir.y, -moveDir.x, 0)
    local side = stepIndex == 1 and -1 or 1
    local pos = ply:GetPos()
    local reach = speed * hg.GaitSwingTime(rate, swingFraction) + hg.GaitLandingLead(speed, swingFraction)
    local landing = pos + moveDir * reach + right * (side * STEP_HALF_WIDTH)

    local filter = StepTraceFilter(ply)
    local hazard, hazardTrace, severity = StepHazard(ply, pos, landing, filter)
    if not hazard then return end
    if hazard ~= "steep" and speed < STEP_TRIP_MIN_SPEED then return end

    local org = ply.organism or {}
    local speedFactor = math.Clamp((speed - STEP_TRIP_MIN_SPEED) / (STEP_TRIP_FULL_SPEED - STEP_TRIP_MIN_SPEED), 0, 1)
    if hazard == "steep" then speedFactor = math.max(speedFactor, STEP_STEEP_SPEED_FLOOR) end
    local flightFactor = 1 + hg.GaitFlightFraction(swingFraction) * STEP_FLIGHT_RISK
    local hazardChance = hazard == "gap" and LedgeTripChance(ply, org) or ScaleTripChance(ply, org, STEP_HAZARD_CHANCE[hazard] * (severity or 1))
    local tripChance = hazardChance * speedFactor * flightFactor
    if ply.HasTrait and ply:HasTrait("sprinter") then
        tripChance = tripChance * STEP_SPRINTER_MUL
    end
    tripChance = math.min(tripChance, MAX_TRIP_CHANCE)
    ply.hgNextStepTrip = CurTime() + STEP_TRIP_COOLDOWN

    local tripped = math.random() < tripChance
    if not tripped and (hazard == "slope" or hazard == "uneven") and ply.HasTrait and ply:HasTrait("vibrams") then return end

    local contactDelay = hg.GaitSwingTime(rate, swingFraction) * (hazardTrace and hazardTrace.Fraction or 1)
    timer.Simple(contactDelay, function()
        if not IsValid(ply) or not ply:Alive() or IsValid(ply.FakeRagdoll) or ply:GetMoveType() ~= MOVETYPE_WALK then return end
        local contactVelocity = ply:GetVelocity()
        if contactVelocity:Length2D() < STEP_STEEP_MIN_SPEED then return end
        if not StepContact(ply, hazard, moveDir, filter) then return end

        if tripped then
            ExecuteTrip(ply, org, hazard, contactVelocity, hazardTrace, false, STEP_BREAK_CHANCE)

            return
        end

        if hazard == "wall" or hazard == "toe" then
            StumbleFromCollision(ply)
        else
            ply:ViewPunch(Angle(2 + speedFactor * 3, 0, math.Rand(-2, 2)))
        end
        if hazard == "slope" or hazard == "uneven" or hazard == "gap" then return end

        hg.StartStagger(ply, moveDir, 0.3 + speedFactor * 0.6)
    end)
end

local SUPPORT_CHECK_INTERVAL = 0.1
local SUPPORT_FOOT_HALF_WIDTH = 4.5
local SUPPORT_TOE = 6
local SUPPORT_HEEL = -3
local SUPPORT_PROBE_HEIGHT = 8
local SUPPORT_DROP = 20
local SUPPORT_EDGE_RADIUS = 14
local SUPPORT_LOSS_TIME = 0.3
local SUPPORT_RETRY_TIME = 0.6
local SUPPORT_TRIP_SPEED = 200
local SUPPORT_PROBE_OFFSETS = {SUPPORT_TOE, SUPPORT_HEEL}
local SUPPORT_EDGE_DIRECTIONS = {}
for i = 0, 7 do
    local yaw = math.rad(i * 45)
    SUPPORT_EDGE_DIRECTIONS[i + 1] = Vector(math.cos(yaw), math.sin(yaw), 0)
end

local function ProbeSupport(ply, x, y, z)
    local trace = util_TraceLine({
        start = Vector(x, y, z + SUPPORT_PROBE_HEIGHT),
        endpos = Vector(x, y, z - SUPPORT_DROP),
        filter = ply,
        mask = MASK_PLAYERSOLID,
    })

    return trace.Hit
end

local function FootSupported(ply, origin, right, forward, side)
    local base = origin + right * (side * SUPPORT_FOOT_HALF_WIDTH)
    for _, offset in ipairs(SUPPORT_PROBE_OFFSETS) do
        local probe = base + forward * offset
        if ProbeSupport(ply, probe.x, probe.y, origin.z) then return true end
    end

    return false
end

local function UnsupportedDirection(ply, origin, fallback)
    local direction = Vector()
    for _, dir in ipairs(SUPPORT_EDGE_DIRECTIONS) do
        if not ProbeSupport(ply, origin.x + dir.x * SUPPORT_EDGE_RADIUS, origin.y + dir.y * SUPPORT_EDGE_RADIUS, origin.z) then
            direction:Add(dir)
        end
    end
    if direction:LengthSqr() < 0.01 then return fallback end
    direction:Normalize()

    return direction
end

hook.Add("Think", "hg_foot_support_trip", function()
    local now = CurTime()
    for _, ply in ipairs(player_GetAll()) do
        if (ply.hgNextSupportCheck or 0) > now then continue end
        ply.hgNextSupportCheck = now + SUPPORT_CHECK_INTERVAL

        if not ply:Alive() or IsValid(ply.FakeRagdoll) or ply:InVehicle() or ply:GetMoveType() ~= MOVETYPE_WALK
            or not ply:IsOnGround() or ply:Crouching() or ply:WaterLevel() >= 2 or (ply.nextTumbleCheck or 0) > now then
            ply.hgUnsupportedSince = nil
            continue
        end

        local origin = ply:GetPos()
        local yaw = Angle(0, ply:EyeAngles().y, 0)
        local forward, right = yaw:Forward(), yaw:Right()
        if FootSupported(ply, origin, right, forward, -1) or FootSupported(ply, origin, right, forward, 1) then
            ply.hgUnsupportedSince = nil
            continue
        end

        ply.hgUnsupportedSince = ply.hgUnsupportedSince or now
        if now - ply.hgUnsupportedSince < SUPPORT_LOSS_TIME then continue end
        ply.hgUnsupportedSince = now + SUPPORT_RETRY_TIME - SUPPORT_LOSS_TIME

        local org = ply.organism or {}
        local dir = UnsupportedDirection(ply, origin, forward)
        if math.random() < LedgeTripChance(ply, org) then
            ExecuteTrip(ply, org, "gap", dir * SUPPORT_TRIP_SPEED, nil, false, STEP_BREAK_CHANCE)
        else
            ply:ViewPunch(Angle(3, 0, math.Rand(-2, 2)))
            hg.StartStagger(ply, dir, 0.7)
        end
    end
end)
