if SERVER then AddCSLuaFile() end

local modelBoundsCache = {}

local CLEARANCE_GROW = 700
local CLEARANCE_SHRINK = 90
local CLEARANCE_MAX = 45
local CLEARANCE_PADDING = 0.75
local CLEARANCE_PROBES = 5
local DEFLECT_MAX = 38
local DEFLECT_GAIN = 1.6
local DEFLECT_STIFFNESS = 170
local DEFLECT_DAMPING = 13
local DEFLECT_PUSH_SHARE = 0.55
local DEFLECT_MAX_SPEED = 900
local CONTACT_GROW = 250
local CONTACT_HOLD = 0.25
local CONTACT_SLACK = 1
local MESH_POINT_RANGE_SQR = 128 * 128

local meshPointCache = {}
local DIRECTIONS = {}
for x = -1, 1 do
    for y = -1, 1 do
        for z = -1, 1 do
            local axes = math.abs(x) + math.abs(y) + math.abs(z)
            if axes == 1 or axes == 3 then DIRECTIONS[#DIRECTIONS + 1] = Vector(x, y, z) end
        end
    end
end

local function GetMainWeight(vertex)
    local main
    for _, weight in ipairs(vertex.weights or {}) do
        if not main or weight.weight > main.weight then main = weight end
    end
    return main
end

local function GetBoneSpaceMatrices(meshes, binds)
    local base = binds[0] and 0 or 1
    local direct, inverse = {}, {}
    for id, bind in pairs(binds) do
        if not istable(bind) or not bind.matrix then continue end
        direct[id - base] = bind.matrix
        inverse[id - base] = bind.matrix:GetInverseTR()
    end
    local directSum, inverseSum = 0, 0
    for _, part in ipairs(meshes) do
        for index = 1, #part.triangles, 50 do
            local vertex = part.triangles[index]
            local main = GetMainWeight(vertex)
            if main and direct[main.bone] then
                directSum = directSum + (direct[main.bone] * vertex.pos):Length()
                inverseSum = inverseSum + (inverse[main.bone] * vertex.pos):Length()
            end
        end
    end
    return directSum < inverseSum and direct or inverse
end

local function GetMeshPoints(model, skinned)
    local key = skinned and model .. "|skinned" or model
    local cached = meshPointCache[key]
    if cached ~= nil then return cached end

    local meshes, binds = util.GetModelMeshes(model)
    local extremes = {}
    local boneSpace = skinned and meshes and binds and GetBoneSpaceMatrices(meshes, binds) or {}
    for _, part in ipairs(meshes or {}) do
        for _, vertex in ipairs(part.triangles) do
            local bone, pos = 0, vertex.pos
            if skinned then
                local main = GetMainWeight(vertex)
                if not main then continue end
                bone = main.bone
                if not boneSpace[bone] then continue end
                pos = boneSpace[bone] * pos
            end
            local set = extremes[bone]
            if not set then
                set = {}
                extremes[bone] = set
            end
            for index, direction in ipairs(DIRECTIONS) do
                local score = pos:Dot(direction)
                if not set[index] or score > set[index].score then set[index] = {score = score, pos = pos} end
            end
        end
    end

    local points = {}
    for bone, set in pairs(extremes) do
        for _, extreme in ipairs(set) do
            points[#points + 1] = {bone = bone, pos = extreme.pos}
        end
    end
    cached = #points > 0 and points or false
    meshPointCache[key] = cached
    return cached
end

local function GetWorldMeshPoints(pose, model, skinned, pos, ang, scale)
    local points = GetMeshPoints(model, skinned)
    if not points then return end
    local world, matrices = {}, {}
    for _, point in ipairs(points) do
        local result
        if skinned then
            local matrix = matrices[point.bone]
            if matrix == nil then
                matrix = pose:GetBoneMatrix(point.bone) or false
                matrices[point.bone] = matrix
            end
            if matrix then result = matrix * point.pos end
        else
            result = LocalToWorld(point.pos * scale, angle_zero, pos, ang)
        end
        if result and result:DistToSqr(pos) <= MESH_POINT_RANGE_SQR then world[#world + 1] = result end
    end
    if #world > 0 then return world end
end

local function GetEquipmentModelBounds(ent, model)
    local cached = modelBoundsCache[model]
    if cached then return cached[1], cached[2] end

    local candidates = {}
    if IsValid(ent) then
        if IsValid(ent.worldModel) then candidates[#candidates + 1] = ent.worldModel end
        if IsValid(ent.worldModel2) then candidates[#candidates + 1] = ent.worldModel2 end
        candidates[#candidates + 1] = ent
    end

    local fallbackCandidate
    for _, candidate in ipairs(candidates) do
        if not isfunction(candidate.GetModelBounds) then continue end
        local candidateModel = candidate.GetModel and candidate:GetModel() or nil
        if candidateModel and candidateModel ~= "" and candidateModel ~= model then
            fallbackCandidate = fallbackCandidate or candidate
        else
            local ok, mins, maxs = pcall(candidate.GetModelBounds, candidate)
            if ok and isvector(mins) and isvector(maxs) then
                modelBoundsCache[model] = {mins, maxs}
                return mins, maxs
            end
        end
    end

    if util.GetModelBounds then
        local ok, mins, maxs = pcall(util.GetModelBounds, model)
        if ok and isvector(mins) and isvector(maxs) then
            modelBoundsCache[model] = {mins, maxs}
            return mins, maxs
        end
    end
    if IsValid(fallbackCandidate) then
        local ok, mins, maxs = pcall(fallbackCandidate.GetModelBounds, fallbackCandidate)
        if ok and isvector(mins) and isvector(maxs) then
            modelBoundsCache[model] = {mins, maxs}
            return mins, maxs
        end
    end
end

local function FrameKey()
    return CLIENT and FrameNumber() or engine.TickCount()
end

local function ApplyDeflection(ent, pos, ang, aim, pivot)
    local pitch, yaw = ent.HGDeflectP or 0, ent.HGDeflectY or 0
    if not isvector(pivot) or (pitch == 0 and yaw == 0) then return pos, ang end
    local eye = aim:Angle()
    local localPos, localAng = WorldToLocal(pos, ang, pivot, eye)
    local _, rotated = LocalToWorld(vector_origin, Angle(pitch, yaw, 0), vector_origin, eye)
    return LocalToWorld(localPos, localAng, pivot, rotated)
end

local function StepDeflection(ent, pitchTarget, yawTarget)
    local dt = math.Clamp(FrameTime and FrameTime() or 0.015, 0.001, 0.05)
    local pitch, yaw = ent.HGDeflectP or 0, ent.HGDeflectY or 0
    local pitchVel, yawVel = ent.HGDeflectVP or 0, ent.HGDeflectVY or 0
    pitchVel = math.Clamp(pitchVel + ((pitchTarget - pitch) * DEFLECT_STIFFNESS - pitchVel * DEFLECT_DAMPING) * dt, -DEFLECT_MAX_SPEED, DEFLECT_MAX_SPEED)
    yawVel = math.Clamp(yawVel + ((yawTarget - yaw) * DEFLECT_STIFFNESS - yawVel * DEFLECT_DAMPING) * dt, -DEFLECT_MAX_SPEED, DEFLECT_MAX_SPEED)
    pitch = math.Clamp(pitch + pitchVel * dt, -DEFLECT_MAX * 1.3, DEFLECT_MAX * 1.3)
    yaw = math.Clamp(yaw + yawVel * dt, -DEFLECT_MAX * 1.3, DEFLECT_MAX * 1.3)
    if pitchTarget == 0 and yawTarget == 0 and math.abs(pitch) + math.abs(yaw) < 0.02 and math.abs(pitchVel) + math.abs(yawVel) < 0.2 then
        pitch, yaw, pitchVel, yawVel = 0, 0, 0, 0
    end
    ent.HGDeflectP, ent.HGDeflectY, ent.HGDeflectVP, ent.HGDeflectVY = pitch, yaw, pitchVel, yawVel
end

function hg.ResolveEquipmentClearance(ent, owner, model, pos, ang, scale, muzzle, pivot, points)
    if not IsValid(owner) or not isstring(model) or model == "" then return pos, ang end
    local mins, maxs
    if not points then mins, maxs = GetEquipmentModelBounds(ent, model) end
    if not isvector(muzzle) then muzzle = nil end
    if not (mins and maxs) and not muzzle and not points then return pos, ang end
    local aim = owner.GetAimVector and owner:GetAimVector() or ang:Forward()
    if not isvector(aim) or aim:LengthSqr() <= 0.000001 then aim = ang:Forward() end
    aim = aim:GetNormalized()

    local frame = FrameKey()
    if ent.HGEquipmentClearanceFrame == frame then
        local push = aim * (ent.HGEquipmentClearance or 0)
        return ApplyDeflection(ent, pos - push, ang, aim, isvector(pivot) and pivot - push or nil)
    end
    ent.HGEquipmentClearanceFrame = frame

    scale = math.max(tonumber(scale) or 1, 0.001)
    local body = hg.GetCurrentCharacter(owner)
    local filter = {owner, ent}
    if IsValid(body) then filter[#filter + 1] = body end
    if IsValid(ent.worldModel) then filter[#filter + 1] = ent.worldModel end
    if IsValid(ent.worldModel2) then filter[#filter + 1] = ent.worldModel2 end
    local start = owner.EyePos and owner:EyePos() or pos

    local probes = {}
    if mins and maxs then
        for x = 0, 1 do
            for y = 0, 1 do
                for z = 0, 1 do
                    local corner = Vector(x == 0 and mins.x or maxs.x, y == 0 and mins.y or maxs.y, z == 0 and mins.z or maxs.z) * scale
                    local world = LocalToWorld(corner, angle_zero, pos, ang)
                    probes[#probes + 1] = {pos = world, distance = (world - start):Dot(aim)}
                end
            end
        end
    end
    for _, world in ipairs(points or {}) do
        probes[#probes + 1] = {pos = world, distance = (world - start):Dot(aim)}
    end
    table.sort(probes, function(a, b) return a.distance > b.distance end)
    local probeCount = math.min(CLEARANCE_PROBES, #probes)
    if muzzle then
        probeCount = probeCount + 1
        table.insert(probes, probeCount, {pos = muzzle, distance = (muzzle - start):Dot(aim)})
    end

    local eye = aim:Angle()
    local right, up = eye:Right(), eye:Up()
    local originDistance = (pos - start):Dot(aim)
    local desired, slideMax, weight, sideRight, sideUp = 0, 0, 0, 0, 0
    for index = 1, probeCount do
        local probe = probes[index]
        if probe.distance <= 0 then continue end
        local trace = util.TraceLine({start = start, endpos = probe.pos, filter = filter, mask = points and MASK_SOLID or MASK_PLAYERSOLID, collisiongroup = COLLISION_GROUP_PLAYER})
        if trace.Hit then
            local depth = (probe.pos - trace.HitPos):Dot(aim) + CLEARANCE_PADDING
            desired = math.max(desired, depth)
            local slide = trace.HitNormal - aim * trace.HitNormal:Dot(aim)
            local slideLength = slide:Length()
            if depth > 0 and slideLength > 0.05 then
                local lever = math.max(probe.distance - originDistance, 6)
                local swing = math.deg(math.atan2(depth * slideLength * DEFLECT_GAIN, lever))
                slide:Mul(1 / slideLength)
                sideRight = sideRight + slide:Dot(right) * swing * depth
                sideUp = sideUp + slide:Dot(up) * swing * depth
                weight = weight + depth
                slideMax = math.max(slideMax, slideLength)
            end
        end
    end

    local pitchTarget, yawTarget = 0, 0
    if weight > 0 and isvector(pivot) then
        pitchTarget, yawTarget = -sideUp / weight, -sideRight / weight
        local magnitude = math.sqrt(pitchTarget * pitchTarget + yawTarget * yawTarget)
        if magnitude > DEFLECT_MAX then
            pitchTarget, yawTarget = pitchTarget * DEFLECT_MAX / magnitude, yawTarget * DEFLECT_MAX / magnitude
        end
        local reached = math.Clamp((math.abs(ent.HGDeflectP or 0) + math.abs(ent.HGDeflectY or 0)) / math.max(math.abs(pitchTarget) + math.abs(yawTarget), 0.001), 0, 1)
        desired = desired * (1 - DEFLECT_PUSH_SHARE * slideMax * reached)
    end
    StepDeflection(ent, pitchTarget, yawTarget)
    desired = math.min(desired, CLEARANCE_MAX)

    local current = ent.HGEquipmentClearance or desired
    if points then
        if desired > 0 and desired >= current - CONTACT_SLACK then ent.HGEquipmentClearanceHold = CurTime() + CONTACT_HOLD end
        if desired < current and (ent.HGEquipmentClearanceHold or 0) > CurTime() then desired = current end
    end
    local step = (FrameTime and FrameTime() or 0.015) * (desired > current and (points and CONTACT_GROW or CLEARANCE_GROW) or CLEARANCE_SHRINK)
    ent.HGEquipmentClearance = current + math.Clamp(desired - current, -step, step)

    local push = aim * ent.HGEquipmentClearance
    return ApplyDeflection(ent, pos - push, ang, aim, isvector(pivot) and pivot - push or nil)
end

function hg.ResolveAnimatedEquipmentClearance(ent, owner, pose, exchange, pos, ang, scale, bone, offsetPos, offsetAng, hold)
    if not hg.ResolveEquipmentClearance or not IsValid(owner) or not IsValid(pose) then return pos end
    if hold then return pos - owner:GetAimVector() * (ent.HGEquipmentClearance or 0) end

    pose:SetPos(pos)
    pose:SetAngles(ang)
    if pose.InvalidateBoneCache then pose:InvalidateBoneCache() end
    if pose.SetupBones then pose:SetupBones() end

    local model, modelPos, modelAng = pose:GetModel(), pos, ang
    if exchange then
        local matrix = pose:GetBoneMatrix(bone)
        model = exchange
        modelPos, modelAng = LocalToWorld(offsetPos or vector_origin, offsetAng or angle_zero, matrix and matrix:GetTranslation() or pos, matrix and matrix:GetAngles() or ang)
    end
    local points = GetWorldMeshPoints(pose, model, not exchange, modelPos, modelAng, scale or 1)
    local resolved = pos
    if points or exchange then
        resolved = pos + hg.ResolveEquipmentClearance(ent, owner, model, modelPos, modelAng, scale, nil, nil, points) - modelPos
    end
    if pose.InvalidateBoneCache then pose:InvalidateBoneCache() end
    return resolved
end

function hg.EquipmentImpactPose(wep, pos, ang)
    local remaining = math.Clamp(wep:GetNWFloat("HGEquipmentRecovery", 0) - CurTime(), 0, 0.8)
    if remaining <= 0 then return pos, ang end
    local impulse = wep:GetNWVector("HGEquipmentImpulse", vector_origin)
    local kick = math.sin(remaining * 24) * remaining
    return pos + impulse * remaining * 3, ang + Angle(-kick * 7, kick * 5, kick * 9)
end

hook.Add("StartCommand", "HGEquipmentRecovery", function(ply, cmd)
    local wep = ply:GetActiveWeapon()
    if not IsValid(wep) or wep:GetNWFloat("HGEquipmentRecovery", 0) <= CurTime() then return end
    cmd:RemoveKey(IN_ATTACK)
    cmd:RemoveKey(IN_ATTACK2)
    cmd:RemoveKey(IN_RELOAD)
end)
