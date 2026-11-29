hg.EquipmentImpact = hg.EquipmentImpact or {}
local impact = hg.EquipmentImpact

impact.Config = {
    traumaMinDamage = 5,
    traumaFullDamage = 65,
    rightChance = 0.025,
    leftChance = 0.01,
    traumaSeverityChance = 0.11,
    traumaInjuryChance = 0.38,
    leftInjuryMultiplier = 0.65,
    soleArmSignificantDamage = 18,
    soleArmChance = 0.92,
    weaponPowerChance = 0.52,
    braceInjuryMultiplier = 0.3,
    damagePowerWeight = 0.8,
    forcePowerWeight = 0.2,
    grazingPower = 0.15,
    impactDamage = 80,
    impactForce = 120,
    dislocationImpulse = 18,
    maxDropChance = 0.98,
    dropCooldown = 0.35,
    maxImpulseSpeed = 520,
    weaponThrowChance = 0.5,
    meleeDropChance = 0.08,
    meleeThrowChance = 0.25,
    meleeStaggerMin = 0.2,
    meleeStaggerPower = 0.45,
    gunDropChance = 0.35,
    gunDropPowerChance = 0.5,
    gunThrowChance = 0.85,
    otherDropChance = 0.4,
    smallDropBonus = 0.3,
    smallRadius = 6,
    largeRadius = 24,
    handHitRadius = 6,
    handHitChance = 0.05,
    handBreakChance = 0.25,
    inheritedSpeed = 160,
    weaponHitPadding = 1,
    weaponWearerSlack = 6,
    armHitPadding = 1.25,
    weaponSolidFraction = 0.25,
    weaponMaxThickness = 8,
    contactAbsorption = 0.55,
    blockAbsorption = 0.82,
    parryFallBreakSpeed = 950,
    defaultHardness = 0.9,
    heldDurabilityMultiplier = 1.75,
}

impact.ProcessedDamage = setmetatable({}, {__mode = "k"})
local geometryCache = {}
local materialProfiles = {
    metal = {mat = MAT_METAL, hardness = 0.9, ballisticResistance = 9, contactAbsorption = 0.5, blockAbsorption = 0.82, durability = 150, bulletWear = 0.42, meleeWear = 0.22},
    wood = {mat = MAT_WOOD, hardness = 0.5, ballisticResistance = 1.25, contactAbsorption = 0.12, blockAbsorption = 0.48, durability = 65, bulletWear = 0.7, meleeWear = 0.5},
    plastic = {mat = MAT_PLASTIC, hardness = 0.35, ballisticResistance = 0.7, contactAbsorption = 0.08, blockAbsorption = 0.35, durability = 45, bulletWear = 0.85, meleeWear = 0.65},
    glass = {mat = MAT_GLASS, hardness = 0.2, ballisticResistance = 0.25, contactAbsorption = 0.03, blockAbsorption = 0.18, durability = 18, bulletWear = 1.4, meleeWear = 1.3},
    ceramic = {mat = MAT_CONCRETE, hardness = 0.75, ballisticResistance = 4.5, contactAbsorption = 0.28, blockAbsorption = 0.55, durability = 42, bulletWear = 1.05, meleeWear = 0.8},
    fabric = {mat = MAT_FLESH, hardness = 0.15, ballisticResistance = 0.12, contactAbsorption = 0.02, blockAbsorption = 0.12, durability = 28, bulletWear = 0.95, meleeWear = 0.75},
}

local function NormalizeMaterialName(name)
    name = string.lower(tostring(name or ""))
    if string.find(name, "metal", 1, true) or string.find(name, "iron", 1, true) or string.find(name, "steel", 1, true) then return "metal" end
    if string.find(name, "wood", 1, true) or string.find(name, "chair", 1, true) or string.find(name, "furniture", 1, true) then return "wood" end
    if string.find(name, "glass", 1, true) then return "glass" end
    if string.find(name, "concrete", 1, true) or string.find(name, "stone", 1, true) or string.find(name, "brick", 1, true) or string.find(name, "ceramic", 1, true) or string.find(name, "mug", 1, true) then return "ceramic" end
    if string.find(name, "cloth", 1, true) or string.find(name, "fabric", 1, true) or string.find(name, "leather", 1, true) then return "fabric" end
    if string.find(name, "plastic", 1, true) or string.find(name, "rubber", 1, true) then return "plastic" end
end

function hg.GetEquipmentMaterialProfile(ent, materialName)
    local normalized = NormalizeMaterialName(materialName)
    if not normalized and IsValid(ent) then
        normalized = NormalizeMaterialName(ent.EquipmentMaterial or ent.BlockMaterial or ent.MeleeMaterial)
        if not normalized and isfunction(ent.GetClashMaterial) then normalized = NormalizeMaterialName(ent:GetClashMaterial()) end
        if not normalized then
            local phys = ent:GetPhysicsObject()
            if IsValid(phys) and isfunction(phys.GetMaterial) then normalized = NormalizeMaterialName(phys:GetMaterial()) end
        end
        if not normalized then normalized = NormalizeMaterialName(ent:GetMaterial()) or NormalizeMaterialName((ent:GetModel() or "") .. " " .. tostring(ent.PrintName or "")) end
        if not normalized and ent:IsWeapon() then normalized = "metal" end
    end
    normalized = normalized or "plastic"
    return materialProfiles[normalized], normalized
end

function hg.GetEquipmentCondition(ent, held)
    if not IsValid(ent) then return 0, 1 end
    local profile = hg.GetEquipmentMaterialProfile(ent)
    local maxDurability = math.max(tonumber(ent.EquipmentDurability) or profile.durability, 1)
    if held then maxDurability = maxDurability * impact.Config.heldDurabilityMultiplier end
    local durability = ent.HGEquipmentDurability
    if durability == nil then durability = maxDurability end
    return math.Clamp(durability / maxDurability, 0, 1), maxDurability
end

function hg.DamageEquipmentCondition(ent, damage, damageType, held)
    if not IsValid(ent) or not isnumber(damage) or damage <= 0 then return false end
    local profile = hg.GetEquipmentMaterialProfile(ent)
    local condition, maxDurability = hg.GetEquipmentCondition(ent, held)
    local isBullet = bit.band(damageType or 0, DMG_BULLET + DMG_BUCKSHOT) ~= 0
    local wear = damage * (isBullet and profile.bulletWear or profile.meleeWear)
    local durability = ent.HGEquipmentDurability
    if durability == nil then durability = maxDurability * condition end
    durability = math.max(durability - wear, 0)
    ent.HGEquipmentDurability = durability
    ent:SetNWFloat("HGEquipmentCondition", math.Clamp(durability / maxDurability, 0, 1))
    if durability > 0 then return false end
    local newlyBroken = not ent:GetNWBool("HGEquipmentBroken", false)
    ent:SetNWBool("HGEquipmentBroken", true)
    return newlyBroken
end

function hg.GetHeldEquipmentEntities(ply)
    local held, seen = {}, {}
    local function Add(ent)
        if not IsValid(ent) or ent:IsWorld() or ent:IsPlayer() or ent:IsRagdoll() or seen[ent] then return end
        seen[ent] = true
        held[#held + 1] = ent
    end
    local wep = IsValid(ply) and ply:GetActiveWeapon()
    if IsValid(wep) and isfunction(wep.GetCarrying) then Add(wep:GetCarrying()) end
    if IsValid(ply) and isfunction(ply.GetNetVar) then
        Add(ply:GetNetVar("carryent"))
        Add(ply:GetNetVar("carryent2"))
    end
    if IsValid(ply) and isfunction(ply.GetEntityInUse) then
        local ent = ply:GetEntityInUse()
        if IsValid(ent) and ent:IsPlayerHolding() then Add(ent) end
    end
    return held
end

local function DropHeldEquipment(ply, ent)
    if not IsValid(ply) or not IsValid(ent) then return end
    local wep = ply:GetActiveWeapon()
    local primaryCarry = ply:GetNetVar("carryent") == ent
    if IsValid(wep) and isfunction(wep.GetCarrying) and isfunction(wep.SetCarrying) and (wep:GetCarrying() == ent or primaryCarry) then
        wep:SetCarrying()
    elseif primaryCarry then
        ply:SetNetVar("carryent", nil)
        ply:SetNetVar("carrybone", nil)
        ply:SetNetVar("carrymass", nil)
        ply:SetNetVar("carrypos", nil)
    end
    if ply:GetNetVar("carryent2") == ent and hg.SetCarryEnt2 then hg.SetCarryEnt2(ply) end
    if ent:IsPlayerHolding() and isfunction(ply.DropObject) then ply:DropObject(ent) end
end

local function ApplyEquipmentRecovery(wep, ply, direction, power)
    if not IsValid(wep) then return end
    local recovery = CurTime() + math.Clamp(power * 0.65, 0.08, 0.65)
    wep:SetNWFloat("HGEquipmentRecovery", math.max(wep:GetNWFloat("HGEquipmentRecovery", 0), recovery))
    wep:SetNWVector("HGEquipmentImpulse", direction * power)
    wep:SetNextPrimaryFire(math.max(wep:GetNextPrimaryFire(), recovery))
    wep:SetNextSecondaryFire(math.max(wep:GetNextSecondaryFire(), recovery))
end

local function HeldEntityImpact(ply, ent, hit, damage, direction, damageType)
    local broken = hg.DamageEquipmentCondition(ent, damage, damageType, true)
    local power = math.Clamp(damage / impact.Config.impactDamage, 0, 1)
    local wep = IsValid(ply) and ply:GetActiveWeapon() or nil
    ApplyEquipmentRecovery(wep, ply, direction, power)
    if IsValid(ply) and ply.ViewPunch then ply:ViewPunch(Angle(-power * 2, direction:Dot(ply:EyeAngles():Right()) * power * 3, power * 0.5)) end
    local phys = ent:GetPhysicsObject()
    if IsValid(phys) and phys.ApplyForceOffset then
        phys:Wake()
        phys:ApplyForceOffset(direction * math.min(phys:GetMass() * power * 80, 2400), hit.position)
    end
    local bulletHit = bit.band(damageType or 0, DMG_BULLET + DMG_BUCKSHOT) ~= 0
    if bulletHit or broken or math.Rand(0, 1) < power * power * impact.Config.weaponPowerChance then DropHeldEquipment(ply, ent) end
    ent.HGHeldEquipmentResistanceUntil = CurTime() + 0.1
end

local function SetupEntityBones(entity)
    if IsValid(entity) and isfunction(entity.SetupBones) then
        entity:SetupBones()
    end
end

local function BuildGeometry(model)
    local probe = ents.Create("base_anim")
    if not IsValid(probe) then geometryCache[model] = false return end
    probe:SetModel(model)
    probe:SetPos(vector_origin)
    probe:SetAngles(angle_zero)
    probe:Spawn()
    local mins, maxs = probe:GetModelBounds()
    local geometry = {mins = mins, maxs = maxs, convexes = {}, boxes = {}}
    local meshes = {}
    if util.IsValidProp(model) then
        probe:PhysicsInit(SOLID_VPHYSICS)
        local phys = probe:GetPhysicsObject()
        meshes = IsValid(phys) and phys:GetMeshConvexes() or {}
    end
    for _, mesh in ipairs(meshes or {}) do
        local center = Vector()
        for _, vertex in ipairs(mesh) do center = center + vertex.pos end
        center = center / math.max(#mesh, 1)
        local planes = {}
        for i = 1, #mesh - 2, 3 do
            local a, b, c = mesh[i].pos, mesh[i + 1].pos, mesh[i + 2].pos
            local normal = (b - a):Cross(c - a)
            if normal:LengthSqr() <= 0.000001 then continue end
            normal:Normalize()
            if normal:Dot(center - a) > 0 then normal = -normal end
            planes[#planes + 1] = {normal = normal, distance = normal:Dot(a)}
        end
        if #planes > 0 then geometry.convexes[#geometry.convexes + 1] = planes end
    end
    if #geometry.convexes == 0 and isfunction(probe.GetHitBoxCount) and isfunction(probe.GetHitBoxBone) and isfunction(probe.GetHitBoxBounds) and isfunction(probe.GetBoneMatrix) then
        SetupEntityBones(probe)
        for i = 0, (probe:GetHitBoxCount(0) or 0) - 1 do
            local bone = probe:GetHitBoxBone(i, 0)
            local matrix = bone and probe:GetBoneMatrix(bone)
            local boxMin, boxMax = probe:GetHitBoxBounds(i, 0)
            if matrix and boxMin and boxMax then
                geometry.boxes[#geometry.boxes + 1] = {pos = matrix:GetTranslation(), ang = matrix:GetAngles(), mins = boxMin, maxs = boxMax}
            end
        end
    end
    SetupEntityBones(probe)
    geometry.bones = {}
    for i = 0, (probe:GetBoneCount() or 0) - 1 do
        local name = probe:GetBoneName(i)
        local matrix = name and probe:GetBoneMatrix(i)
        if matrix then geometry.bones[name] = matrix end
    end
    probe:Remove()
    geometryCache[model] = geometry
    return geometry
end

local geometryQueue, geometryQueued = {}, {}

local function QueueGeometry(model)
    if not isstring(model) or model == "" or geometryCache[model] ~= nil or geometryQueued[model] then return end
    geometryQueued[model] = true
    geometryQueue[#geometryQueue + 1] = model
end

hook.Add("Think", "HG_EquipmentGeometryBuild", function()
    local model = table.remove(geometryQueue, 1)
    if not model then return end
    geometryQueued[model] = nil
    if geometryCache[model] == nil then BuildGeometry(model) end
end)

local function GetGeometry(model)
    if geometryCache[model] ~= nil then return geometryCache[model] or nil end
    QueueGeometry(model)
end

hook.Add("WeaponEquip", "HG_EquipmentGeometryPrewarm", function(wep)
    if not IsValid(wep) then return end
    QueueGeometry(wep.WorldModel)
    QueueGeometry(wep.WorldModelFake)
    QueueGeometry(wep.WorldModelReal)
end)

hook.Add("InitPostEntity", "HG_EquipmentGeometryPrewarm", function()
    for _, accessory in pairs(hg.Accessories or {}) do
        if istable(accessory) then
            QueueGeometry(accessory.model)
            QueueGeometry(accessory.femmodel)
        end
    end
end)

local function ClipConvex(startPos, ray, planes)
    local entry, leave, normal = 0, math.huge, -ray:GetNormalized()
    for _, plane in ipairs(planes) do
        local distance = plane.distance - plane.normal:Dot(startPos)
        local slope = plane.normal:Dot(ray)
        if math.abs(slope) < 0.000001 then
            if distance < 0 then return end
        elseif slope < 0 then
            local fraction = distance / slope
            if fraction > entry then entry, normal = fraction, plane.normal end
        else
            leave = math.min(leave, distance / slope)
        end
        if entry > leave then return end
    end
    if leave <= 0 or entry > 1 then return end
    return entry, leave, normal
end

function hg.TraceEquipmentModel(model, pos, ang, scale, startPos, endPos, padding, forceBounds)
    if not isstring(model) or model == "" then return end
    local geometry = GetGeometry(model)
    if not geometry or not geometry.mins or not geometry.maxs then return end
    scale = math.max(tonumber(scale) or 1, 0.001)
    local startLocal = WorldToLocal(startPos, angle_zero, pos, ang) / scale
    local endLocal = WorldToLocal(endPos, angle_zero, pos, ang) / scale
    local ray = endLocal - startLocal
    padding = math.max(tonumber(padding) or 0, 0) / scale
    if ray:LengthSqr() < 0.000001 then return end
    local paddingVector = Vector(padding, padding, padding)
    if #geometry.convexes == 0 and #geometry.boxes == 0 and not util.IntersectRayWithOBB(startLocal, ray, vector_origin, angle_zero, geometry.mins - paddingVector, geometry.maxs + paddingVector) then return end
    local best, exit, normal
    for _, planes in ipairs(geometry.convexes) do
        local expandedPlanes = planes
        if padding > 0 then
            expandedPlanes = {}
            for _, plane in ipairs(planes) do
                expandedPlanes[#expandedPlanes + 1] = {normal = plane.normal, distance = plane.distance + padding}
            end
        end
        local entry, leave, hitNormal = ClipConvex(startLocal, ray, expandedPlanes)
        if entry and (not best or entry < best) and (startLocal + ray * entry):WithinAABox(geometry.mins - paddingVector, geometry.maxs + paddingVector) then
            best, exit, normal = entry, leave, hitNormal
        end
    end
    if #geometry.convexes == 0 or forceBounds and not best then
        local boxes = #geometry.boxes > 0 and geometry.boxes or {{pos = vector_origin, ang = angle_zero, mins = geometry.mins, maxs = geometry.maxs}}
        for _, box in ipairs(boxes) do
            local hit, hitNormal, entry = util.IntersectRayWithOBB(startLocal, ray, box.pos, box.ang, box.mins - paddingVector, box.maxs + paddingVector)
            if hit and (not best or entry < best) then
                local beyond = hit + ray:GetNormalized() * ((box.maxs - box.mins):Length() + 1)
                local back = util.IntersectRayWithOBB(beyond, hit - beyond, box.pos, box.ang, box.mins - paddingVector, box.maxs + paddingVector)
                best, exit, normal = entry, entry + (back and back:Distance(hit) or 0.1) / ray:Length(), hitNormal
            end
        end
    end
    if not best then return end
    local worldNormal = LocalToWorld(normal, angle_zero, vector_origin, ang)
    return {
        fraction = best,
        position = startPos + (endPos - startPos) * best,
        normal = worldNormal,
        thickness = math.max((exit - best) * ray:Length() * scale, 0.05),
    }
end

local function TraceEquipmentEntityBounds(ent, pos, ang, scale, startPos, endPos, padding)
    if not IsValid(ent) or not isvector(pos) or not isangle(ang) then return end
    local mins, maxs
    if isfunction(ent.OBBMins) and isfunction(ent.OBBMaxs) then
        mins, maxs = ent:OBBMins(), ent:OBBMaxs()
    elseif isfunction(ent.GetModelBounds) then
        local ok
        ok, mins, maxs = pcall(ent.GetModelBounds, ent)
        if not ok then mins, maxs = nil, nil end
    end
    if not isvector(mins) or not isvector(maxs) then return end
    scale = math.max(tonumber(scale) or 1, 0.001)
    local startLocal = WorldToLocal(startPos, angle_zero, pos, ang) / scale
    local endLocal = WorldToLocal(endPos, angle_zero, pos, ang) / scale
    local ray = endLocal - startLocal
    if ray:LengthSqr() < 0.000001 then return end
    local expand = math.max(tonumber(padding) or 0, 0) / scale
    local paddingVector = Vector(expand, expand, expand)
    local hitPos, hitNormal, fraction = util.IntersectRayWithOBB(startLocal, ray, vector_origin, angle_zero, mins - paddingVector, maxs + paddingVector)
    if not hitPos then return end
    local thickness = math.max((maxs - mins):Length() * scale, 0.05)
    return {
        fraction = fraction,
        position = startPos + (endPos - startPos) * fraction,
        normal = hitNormal and LocalToWorld(hitNormal, angle_zero, vector_origin, ang) or -ray:GetNormalized(),
        thickness = thickness,
    }
end

local function GetArmorWearer(ent)
    if not IsValid(ent) then return end
    if ent:IsPlayer() or ent:IsNPC() then return ent end
    local owner = hg.RagdollOwner and hg.RagdollOwner(ent)
    return IsValid(owner) and owner or ent
end

local function TraceArmorManualBox(body, armor, placement, startPos, endPos, padding)
    if not hg.organism or not hg.organism.GetHitBoxOrgans or not hg.organism.ShootMatrix then return end
    local organs = hg.organism.GetHitBoxOrgans(body:GetModel(), body)
    if not organs then return end
    local boxes = hg.organism.ShootMatrix(body, organs)
    if not boxes then return end

    local ray = endPos - startPos
    local expand = Vector(padding or 0, padding or 0, padding or 0)
    local best
    for _, box in ipairs(boxes) do
        local organ = box[6] and organs[box[6]] and organs[box[6]][box[7]]
        if not organ or (organ[1] ~= armor and organ[7] ~= placement) then continue end
        local position, normal, fraction = util.IntersectRayWithOBB(startPos, ray, box[1], box[2], box[3] - expand, box[4] + expand)
        if position and (not best or fraction < best.fraction) then
            best = {fraction = fraction, position = position, normal = normal, thickness = (box[4] - box[3]):Length()}
        end
    end
    return best
end

local zcityArmorMargin, zcityArmorReach = 3, 12

local function GetZCityArmorRenderTransform(body, armor)
    local data = ThatPlyIsFemale(body) and armor.FeMale or armor.Male
    if not istable(data) or not isstring(data.Model) or data.Model == "" then return end
    local mergedHead = data.BoneMerge and istable(armor.SlotOccupation) and armor.SlotOccupation[ZC_ARMOR_SLOT_HEAD]
    if data.BoneMerge and not mergedHead then return end
    local bone = body:LookupBone(mergedHead and "ValveBiped.Bip01_Head1" or data.ParentBone)
    if not bone or body:GetManipulateBoneScale(bone):LengthSqr() < 0.1 then return end
    local matrix = hg.GetIKBoneMatrix and hg.GetIKBoneMatrix(body, bone) or body:GetBoneMatrix(bone)
    if not matrix then return end
    if mergedHead then
        local geometry = GetGeometry(data.Model)
        local refMatrix = geometry and geometry.bones and geometry.bones["ValveBiped.Bip01_Head1"]
        local inverse = refMatrix and refMatrix:GetInverse()
        if not inverse then return end
        local merged = matrix * inverse
        return data.Model, merged:GetTranslation(), merged:GetAngles(), 1
    end
    local pos, ang = LocalToWorld(data.OffsetPos or vector_origin, data.OffsetAng or angle_zero, matrix:GetTranslation(), matrix:GetAngles())
    return data.Model, pos, ang, data.ModelSize or 1
end

local function GetZCityArmorBoxes(body, armor)
    local organs = hg.organism.GetHitBoxOrgans(body:GetModel(), body)
    local boxes = organs and hg.organism.ShootMatrix(body, organs)
    if not boxes then return end
    local found = {}
    for _, box in ipairs(boxes) do
        local organ = box[8] or (box[6] and organs[box[6]] and organs[box[6]][box[7]])
        if organ and organ[1] == armor.HitBoxSet then found[#found + 1] = {box = box, organ = organ} end
    end
    return found
end

local function GetZCityArmorSlot(wearer, armor)
    for slot in pairs(armor.SlotOccupation or {}) do
        if isnumber(slot) and wearer:GetEquipmentBySlot(slot) == armor then return slot end
    end
end

local function DistanceToBox(point, box)
    local localPoint = WorldToLocal(point, angle_zero, box[1], box[2])
    local clamped = Vector(math.Clamp(localPoint.x, box[3].x, box[4].x), math.Clamp(localPoint.y, box[3].y, box[4].y), math.Clamp(localPoint.z, box[3].z, box[4].z))
    return localPoint:Distance(clamped)
end

function hg.TraceZCityArmorShot(body, startPos, endPos, seen, hits, padding, bodyHit, shot)
    if not IsValid(body) or not hg.organism or not hg.organism.GetHitBoxOrgans or not hg.organism.ShootMatrix then return end
    local damageType = shot and shot.DamageType or DMG_BULLET
    if shot and shot.Contact or bit.band(damageType, DMG_BULLET + DMG_BUCKSHOT) == 0 then return end
    local wearer = GetArmorWearer(body)
    if not IsValid(wearer) or not wearer.GetNetVar then return end
    local equipment = wearer:GetNetVar("zc_equipment", {})
    if not istable(equipment) or #equipment == 0 then return end

    local ray = endPos - startPos
    local rayLength = ray:Length()
    if rayLength < 0.001 then return end
    local dir = ray / rayLength
    local reach = rayLength + 64
    for _, index in ipairs(equipment) do
        local armor = Entity(index)
        if not IsValid(armor) or not armor.HitBoxSet or not string.StartWith(armor:GetClass(), "ent_new_armor_") then continue end
        local armorKey = "zcarmor:" .. armor:EntIndex()
        if seen[armorKey] then continue end
        local model, pos, ang, scale = GetZCityArmorRenderTransform(body, armor)
        if not model then continue end
        local hit = hg.TraceEquipmentModel(model, pos, ang, scale, startPos, endPos, padding, true)
        if not hit then continue end
        local placement = GetZCityArmorSlot(wearer, armor)
        local boxes = placement and GetZCityArmorBoxes(body, armor)
        if not boxes or #boxes == 0 then continue end

        local modelDistance = hit.fraction * rayLength
        local catchStart = endPos - dir * 5
        local nearest, nearestDistance, caught
        for _, entry in ipairs(boxes) do
            local box = entry.box
            local distance = DistanceToBox(hit.position, box)
            if not nearestDistance or distance < nearestDistance then nearest, nearestDistance = entry, distance end
            if bodyHit and not caught and util.IntersectRayWithOBB(catchStart, dir * 64, box[1], box[2], box[3], box[4]) then
                local _, _, fraction = util.IntersectRayWithOBB(startPos, dir * reach, box[1], box[2], box[3], box[4])
                if distance <= 0.5 or fraction and math.abs(fraction * reach - modelDistance) <= zcityArmorMargin then caught = true end
            end
        end
        if caught or not nearest or nearestDistance > zcityArmorReach then continue end

        local plateKey = hg.GetZCityArmorPlateKey(armor, armor.PlatesLinks and armor.PlatesLinks[nearest.organ[9]])
        if seen[plateKey] then continue end
        hit.zcityArmor, hit.armor, hit.placement = armor, armor, placement
        hit.organ, hit.box, hit.armorKey = nearest.organ, nearest.box, armorKey
        hit.body, hit.wearer, hit.key = body, wearer, plateKey
        hits[#hits + 1] = hit
    end
end

hook.Add("hg/armor/registered", "HG_ZCityArmorGeometryPrewarm", function()
    for class, entry in pairs(scripted_ents.GetList()) do
        if not string.StartWith(class, "ent_new_armor_") then continue end
        local data = entry.t
        if not istable(data) then continue end
        QueueGeometry(istable(data.Male) and data.Male.Model)
        QueueGeometry(istable(data.FeMale) and data.FeMale.Model)
    end
end)

function hg.TraceArmorShot(body, startPos, endPos, seen, hits, padding, bodyHit, shot)
    if not IsValid(body) then return end
    seen = seen or {}
    hits = hits or {}
    padding = math.max(tonumber(padding) or 0, 0)
    if hg.TraceZCityArmorShot then hg.TraceZCityArmorShot(body, startPos, endPos, seen, hits, padding, bodyHit, shot) end
    if not istable(hg.armor) then return hits end
    local wearer = GetArmorWearer(body)
    local armors = istable(body.armors) and body.armors or IsValid(wearer) and wearer.armors
    if not istable(armors) then return hits end

    for placement, armor in pairs(armors) do
        local armorData = hg.armor[placement] and hg.armor[placement][armor]
        local key = "armor:" .. tostring(wearer:EntIndex()) .. ":" .. tostring(armor)
        if not armorData or seen[key] then continue end

        local best = TraceArmorManualBox(body, armor, placement, startPos, endPos, padding)
        if not best then continue end
        best.armor, best.placement, best.data = armor, placement, armorData
        best.body, best.wearer, best.key = body, wearer, key
        hits[#hits + 1] = best
    end
    return hits
end

local function ArmState(org, arm)
    local side = arm:sub(1, 1)
    local missing = org[arm .. "amputated"] or org[arm .. "upamputated"] or org[side .. "handamputated"]
    local damage = math.max(tonumber(org[arm]) or 0, tonumber(org[side .. "wrist"]) or 0)
    local dislocated = org[arm .. "dislocation"] or org[arm .. "dislocated"] or org[side .. "wristdislocation"]
    return missing, math.Clamp(math.max(damage, (dislocated or missing) and 1 or 0), 0, 1)
end

function hg.GetFallBraceState(ply, body)
    if not IsValid(ply) then return end
    if IsValid(body) and body.HGFallCoverActive then
        local coverWep = ply.GetActiveWeapon and ply:GetActiveWeapon()
        return true, IsValid(coverWep) and coverWep.GetBlocking and coverWep:GetBlocking() or false
    end

    local wep = ply.GetActiveWeapon and ply:GetActiveWeapon()
    local blocking = IsValid(wep) and wep.GetBlocking and wep:GetBlocking() or false
    local handsOut = ply.KeyDown and ply:KeyDown(IN_USE)
    if not handsOut and ply.KeyDown and ply:KeyDown(IN_ATTACK2) then
        handsOut = not IsValid(wep) or wep:GetClass() == "weapon_hands_sh" or wep.ismelee2 == true
    end

    return blocking or handsOut, blocking
end

local braceContactBones = {
    rarmup = {"ValveBiped.Bip01_R_Hand", "ValveBiped.Bip01_R_Forearm"},
    larmup = {"ValveBiped.Bip01_L_Hand", "ValveBiped.Bip01_L_Forearm"},
}
local BRACE_CONTACT_REACH = 14

function hg.GetFallBraceContactArms(body, hitPos, hitNormal)
    local arms = {}
    if not IsValid(body) or not body:IsRagdoll() or not isvector(hitPos) or not isvector(hitNormal) then return arms end

    local org = body.organism
    for arm, boneNames in pairs(braceContactBones) do
        if org and (org[arm:sub(1, 1) .. "armamputated"] or org[arm:sub(1, 1) .. "armupamputated"]) then continue end
        for _, boneName in ipairs(boneNames) do
            local bone = body:LookupBone(boneName)
            local physBone = bone and body:TranslateBoneToPhysBone(bone)
            local phys = physBone and physBone >= 0 and body:GetPhysicsObjectNum(physBone)
            if IsValid(phys) and math.abs((phys:GetPos() - hitPos):Dot(hitNormal)) <= BRACE_CONTACT_REACH then
                arms[#arms + 1] = arm
                break
            end
        end
    end

    return arms
end

function hg.ApplyFallBraceDamage(ply, body, dmgInfo, damage, arms)
    if not IsValid(ply) or not isnumber(damage) or damage <= 0 then return 0 end
    local target = IsValid(body) and body or ply
    local org = target.organism or ply.organism
    local input = hg.organism and hg.organism.input_list
    if not org or not input then return 0 end

    if not arms then
        arms = {}
        if not org.rarmamputated and not org.rarmupamputated then arms[#arms + 1] = "rarmup" end
        if not org.larmamputated and not org.larmupamputated then arms[#arms + 1] = "larmup" end
    end
    if #arms == 0 then return 0 end

    local perArm = damage / #arms
    for _, arm in ipairs(arms) do
        if input[arm] then input[arm](org, 0, perArm, dmgInfo) end
    end

    return damage
end

function hg.GetWeaponImpactGrip(ply, wep)
    local org = ply.organism or {}
    local rightMissing, rightInjury = ArmState(org, "rarm")
    local leftMissing, leftInjury = ArmState(org, "larm")
    local support = wep.GetHandSupportState and wep:GetHandSupportState(ply)
    if support and support.rightSupport ~= nil and support.leftSupport ~= nil then
        local right = support.rightSupport and not rightMissing and rightInjury < 1
        local left = support.leftSupport and not leftMissing and leftInjury < 1
        return {
            firingArm = not right and left and "larm" or "rarm",
            injury = not right and left and leftInjury or rightInjury,
            braceInjury = right and left and leftInjury or 0,
            sole = not (right and left),
            leftRelevant = left,
            rightRelevant = right,
            noHands = not right and not left,
        }
    end
    local twoHands = wep.TwoHanded == true or (wep.TwoHanded == nil and wep.OneHandedOnly ~= true and wep.IsPistolHoldType and not wep:IsPistolHoldType()) or false
    local rightBusy = support and support.rightBusy
    local leftBusy = support and support.leftBusy
    local onlyLeft = not leftMissing and not leftBusy and (rightMissing or rightInjury >= 1 or rightBusy)
    local firingArm = onlyLeft and "larm" or "rarm"
    local brace = twoHands and not onlyLeft and not leftMissing and not leftBusy and not (support and support.postureOneHanded)
    return {
        firingArm = firingArm,
        injury = onlyLeft and leftInjury or rightInjury,
        braceInjury = brace and leftInjury or 0,
        sole = onlyLeft or not brace or leftInjury >= 1,
        leftRelevant = onlyLeft or brace,
        rightRelevant = not onlyLeft,
        noHands = (rightMissing or rightBusy) and (leftMissing or leftBusy),
    }
end

function hg.GetHeldWeaponImpactModel(ply, wep)
    if not IsValid(wep) then return end
    if wep:GetClass() == "weapon_hands_sh" or wep:GetClass() == "weapon_hg_coolhands" then return end
    if wep.GetEquipmentImpactModel and IsValid(ply.FakeRagdoll) then return end
    if wep.GetEquipmentImpactModel then
        local model, pos, ang, scale, pose = wep:GetEquipmentImpactModel()
        if model and isvector(pos) and isangle(ang) then return model, pos, ang, scale, pose end
    end
    local transformedPos, transformedAng, worldPos, worldAng
    if wep.WorldModel_Transform then transformedPos, transformedAng = wep:WorldModel_Transform() end
    if hg.ApplyReportedWeaponPose and isvector(transformedPos) and isangle(transformedAng) then
        local reportedPos, reportedAng = hg.ApplyReportedWeaponPose(wep, transformedPos, transformedAng)
        if reportedPos then
            transformedPos, transformedAng = reportedPos, reportedAng
            if IsValid(wep.worldModel) then
                wep.worldModel:SetPos(reportedPos)
                wep.worldModel:SetAngles(reportedAng)
            end
        end
    end
    if wep.WorldModelFake and isvector(transformedPos) and isangle(transformedAng) then
        local inversePos, inverseAng = WorldToLocal(vector_origin, angle_zero, wep.FakePos or vector_origin, wep.FakeAng or angle_zero)
        worldPos, worldAng = LocalToWorld(inversePos, inverseAng, transformedPos, transformedAng)
    end
    local model = wep.worldModel
    if IsValid(model) then
        local modelName = model:GetModel()
        local modelScale = model:GetModelScale()
        if isstring(wep.WorldModelExchange) and wep.WorldModelExchange ~= "" then
            modelName = wep.WorldModelExchange
            modelScale = wep.modelscale or modelScale
            return modelName, transformedPos or model:GetPos(), transformedAng or model:GetAngles(), modelScale
        end
        local animation = wep.HGEquipmentAnimation
        model:SetSequence(animation and animation.sequence or wep.AnimList and wep.AnimList.idle or "idle")
        if animation then
            local timing = (CurTime() - animation.start) / animation.duration
            timing = animation.cycling and timing % 1 or math.Clamp(timing, 0, 1)
            if animation.reverse and not animation.cycling then timing = 1 - timing end
            model:SetCycle(timing)
        end
        if model.InvalidateBoneCache then model:InvalidateBoneCache() end
        SetupEntityBones(model)
        return modelName, transformedPos or model:GetPos(), transformedAng or model:GetAngles(), modelScale, model, worldPos, worldAng
    end
    local body = hg.GetCurrentCharacter(ply)
    if not IsValid(body) then return end
    SetupEntityBones(body)
    local grip = hg.GetWeaponImpactGrip(ply, wep)
    local bone = body:LookupBone(grip.firingArm == "larm" and "ValveBiped.Bip01_L_Hand" or "ValveBiped.Bip01_R_Hand")
    local matrix = bone and (hg.GetIKBoneMatrix and hg.GetIKBoneMatrix(body, bone) or body:GetBoneMatrix(bone))
    if not matrix then return end
    local pos, ang = LocalToWorld(wep.weaponPos or wep.WorldPos or vector_origin, wep.weaponAng or wep.WorldAng or angle_zero, matrix:GetTranslation(), matrix:GetAngles())
    local modelName = wep.WorldModelExchange or wep.WorldModel or wep:GetModel()
    local scale = (wep.WorldModelExchange and wep.modelscale or wep.modelscale2) or wep:GetModelScale()
    if hg.EquipmentImpactPose then pos, ang = hg.EquipmentImpactPose(wep, pos, ang) end
    if hg.ResolveEquipmentClearance then pos = hg.ResolveEquipmentClearance(wep, ply, modelName, pos, ang, scale, wep.LocalMuzzlePos and LocalToWorld(wep.LocalMuzzlePos, angle_zero, pos, ang)) end
    return modelName, pos, ang, scale
end

local POSE_BOX_ISOLATION = 12
local POSE_BOX_HUMAN_PARTS = {"hand", "arm", "palm", "finger", "clavicle", "spine"}

local function IsPoseBoxHumanBone(name)
    if not (name:find("valvebiped", 1, true) or name:find("human", 1, true) or name:find("bip01", 1, true)) then return false end
    for _, part in ipairs(POSE_BOX_HUMAN_PARTS) do
        if name:find(part, 1, true) then return true end
    end
    return false
end

local function CollectPoseBoxes(pose, scale)
    local boxes = {}
    if not IsValid(pose) then return boxes end
    local set = pose.GetHitboxSet and pose:GetHitboxSet() or 0
    for index = 0, (pose:GetHitBoxCount(set) or 0) - 1 do
        local bone = pose:GetHitBoxBone(index, set)
        if not bone or IsPoseBoxHumanBone(string.lower(pose:GetBoneName(bone) or "")) then continue end
        local matrix = pose:GetBoneMatrix(bone)
        local mins, maxs = pose:GetHitBoxBounds(index, set)
        if not matrix or not mins or not maxs then continue end
        mins, maxs = mins * scale, maxs * scale
        local pos, ang = matrix:GetTranslation(), matrix:GetAngles()
        boxes[#boxes + 1] = {pos = pos, ang = ang, mins = mins, maxs = maxs, center = LocalToWorld((mins + maxs) * 0.5, angle_zero, pos, ang), radius = (maxs - mins):Length() * 0.5}
    end
    if #boxes < 2 then return boxes end
    local attached = {}
    for i, box in ipairs(boxes) do
        for j, other in ipairs(boxes) do
            if i ~= j and box.center:Distance(other.center) - box.radius - other.radius <= POSE_BOX_ISOLATION then
                attached[#attached + 1] = box
                break
            end
        end
    end
    return attached
end

local function TraceHeldWeaponModel(ply, wep, startPos, endPos, padding)
    local model, pos, ang, scale, pose, worldPos, worldAng = hg.GetHeldWeaponImpactModel(ply, wep)
    if not model then return end
    local best, hasPoseGeometry
    local poseBoxes = CollectPoseBoxes(pose, scale or 1)
    if #poseBoxes > 0 then
        hasPoseGeometry = true
        local expand = Vector(padding, padding, padding)
        local ray = endPos - startPos
        for _, box in ipairs(poseBoxes) do
            local position, normal, fraction = util.IntersectRayWithOBB(startPos, ray, box.pos, box.ang, box.mins - expand, box.maxs + expand)
            if position and (not best or fraction < best.fraction) then
                best = {position = position, normal = normal, fraction = fraction, thickness = math.max((box.maxs - box.mins):Length(), 0.05)}
            end
        end
    end
    if IsValid(pose) and istable(wep.ModularParts) and isfunction(wep.DrawModularParts) then
        local resolved, resolving = {}, {}
        local function TracePart(name)
            if resolved[name] then return resolved[name] end
            local part = wep.ModularParts[name]
            if not istable(part) or resolving[name] then return end
            resolving[name] = true
            local path = wep.GetModularPartModel and wep:GetModularPartModel(name, part.model, "held") or part.model
            local basePos, baseAng
            if isstring(path) and path ~= "" then
                if part.parent then
                    local parent = TracePart(part.parent)
                    if parent then basePos, baseAng = parent.pos, parent.ang end
                else
                    local bone = pose:LookupBone(part.bone or "")
                    local matrix = bone and pose:GetBoneMatrix(bone)
                    if matrix then basePos, baseAng = matrix:GetTranslation(), matrix:GetAngles() end
                end
            end
            resolving[name] = nil
            if not basePos then return end
            local partPos, partAng = LocalToWorld(part.pos or vector_origin, part.ang or angle_zero, basePos, baseAng)
            if wep.ApplyManagedStockPartOffset then partPos, partAng = wep:ApplyManagedStockPartOffset(name, partPos, partAng) end
            resolved[name] = {pos = partPos, ang = partAng}
            local hit = hg.TraceEquipmentModel(path, partPos, partAng, 1, startPos, endPos, padding)
            if hit and (not best or hit.fraction < best.fraction) then best = hit end
            return resolved[name]
        end
        for name in pairs(wep.ModularParts) do TracePart(name) end
    end
    local traceModel, tracePos, traceAng, traceScale = model, pos, ang, scale
    if not wep.GetEquipmentImpactModel and wep.WorldModelFake and isstring(wep.WorldModel) and wep.WorldModel ~= "" then
        traceModel, tracePos, traceAng, traceScale = wep.WorldModel, worldPos or pos, worldAng or ang, 1
    end
    local geometry = GetGeometry(traceModel)
    if not hasPoseGeometry or geometry and #geometry.convexes > 0 then
        local hit = hg.TraceEquipmentModel(traceModel, tracePos, traceAng, traceScale, startPos, endPos, padding)
        if hit and (not best or hit.fraction < best.fraction) then best = hit end
    end
    if traceModel ~= model then
        local visible = GetGeometry(model)
        if visible and #visible.convexes > 0 then
            local hit = hg.TraceEquipmentModel(model, pos, ang, scale, startPos, endPos, padding)
            if hit and (not best or hit.fraction < best.fraction) then best = hit end
        end
    end
    return best, pose
end

function hg.DropWeaponFromImpact(ply, wep, direction, strength)
    if not IsValid(ply) or not ply:Alive() or not IsValid(wep) or wep.NoDrop or wep:GetOwner() ~= ply then return false end
    local cfg = impact.Config
    if (ply.hgNextImpactDrop or 0) > CurTime() then return false end
    local _, pos, ang = hg.GetHeldWeaponImpactModel(ply, wep)
    pos, ang = pos or wep:GetPos(), ang or wep:GetAngles()
    local body = hg.GetCurrentCharacter(ply)
    wep.HGImpactDropNotificationPending = true
    hook.Run("PlayerDropWeapon", ply, wep)
    if IsValid(wep) then wep.HGImpactDropNotificationPending = nil end
    if not IsValid(wep) or IsValid(wep:GetOwner()) then return false end
    ply.hgNextImpactDrop = CurTime() + cfg.dropCooldown
    local safePos = wep:GetPos()
    local tr = util.TraceHull({
        start = safePos,
        endpos = pos,
        mins = wep:OBBMins(),
        maxs = wep:OBBMaxs(),
        filter = {ply, wep, body},
        mask = MASK_SOLID
    })
    if not (tr.StartSolid or tr.AllSolid) then
        safePos = tr.Hit and (tr.HitPos + tr.HitNormal * 2) or pos
    end
    if not util.IsInWorld(safePos) then safePos = ply:EyePos() end
    wep:SetPos(safePos)
    wep:SetAngles(ang)
    wep.init = true
    wep.IsSpawned = true
    local phys = wep:GetPhysicsObject()
    if IsValid(phys) then
        local inherited = IsValid(body) and body:GetVelocity() or ply:GetVelocity()
        inherited = inherited:GetNormalized() * math.min(inherited:Length(), cfg.inheritedSpeed)
        local dir = isvector(direction) and direction:GetNormalized() or vector_origin
        local speed = math.Clamp(strength or 0, 0, 1) * cfg.maxImpulseSpeed
        phys:Wake()
        phys:SetVelocity(inherited + dir * speed)
    end
    if hg.NotifyPickupHistoryDrop then
        local name = wep.GetPrintName and wep:GetPrintName() or wep.PrintName or wep:GetClass()
        hg.NotifyPickupHistoryDrop(ply, name)
    end
    return true
end

local function IsWeaponHandHit(wep, body, side, pos)
    if not isvector(pos) or pos:IsZero() then return false end
    local radius = impact.Config.handHitRadius
    local rightPos, leftPos = hg.GetWeaponHandPoints(wep)
    local handPos = side == "rarm" and rightPos or leftPos
    if isvector(handPos) and handPos:Distance(pos) <= radius then return true end
    local bone = IsValid(body) and body:LookupBone(side == "rarm" and "ValveBiped.Bip01_R_Hand" or "ValveBiped.Bip01_L_Hand")
    local bonePos = bone and body:GetBonePosition(bone)
    return isvector(bonePos) and bonePos:Distance(pos) <= radius
end

local function HeldWeaponKind(wep)
    if wep.ismelee or wep.ismelee2 or wep.Base == "weapon_melee" then return "melee" end
    if wep.ishgweapon then return "gun" end
    return "other"
end

function hg.TryArmTraumaDrop(ent, dmgInfo, hitgroup, body, rawDamage)
    if hitgroup ~= HITGROUP_RIGHTARM and hitgroup ~= HITGROUP_LEFTARM then return end
    local ply = IsValid(ent) and ent:IsPlayer() and ent or hg.RagdollOwner(IsValid(body) and body or ent)
    if not IsValid(ply) or not ply:Alive() then return end
    local wep = ply:GetActiveWeapon()
    if not IsValid(wep) or wep.NoDrop then return end
    local cfg = impact.Config
    local damage = rawDamage or dmgInfo:GetDamage()
    if damage < cfg.traumaMinDamage or not dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT + DMG_CLUB + DMG_SLASH + DMG_CRUSH + DMG_FALL + DMG_BLAST + DMG_VEHICLE) then return end
    local grip = hg.GetWeaponImpactGrip(ply, wep)
    local right = hitgroup == HITGROUP_RIGHTARM
    local side = right and "rarm" or "larm"
    local main = grip.firingArm == side
    if not main and not (right and grip.rightRelevant or not right and grip.leftRelevant) then return end
    local _, injury = ArmState(ply.organism or {}, side)
    local severity = math.Clamp(damage / cfg.traumaFullDamage, 0, 1)
    local chance = (main and cfg.rightChance or cfg.leftChance) + severity ^ 2 * cfg.traumaSeverityChance
    chance = chance + injury * cfg.traumaInjuryChance * math.Clamp(damage / cfg.soleArmSignificantDamage, 0, 1) * (main and 1 or cfg.leftInjuryMultiplier)
    if main and IsWeaponHandHit(wep, body, side, dmgInfo:GetDamagePosition()) then
        chance = chance + cfg.handHitChance + (injury >= 1 and cfg.handBreakChance or 0)
    end
    if grip.firingArm == "larm" and not right and damage >= cfg.soleArmSignificantDamage then chance = math.max(chance, cfg.soleArmChance) end
    if grip.noHands then chance = cfg.maxDropChance end
    if math.Rand(0, 1) < math.min(chance, cfg.maxDropChance) then hg.DropWeaponFromImpact(ply, wep, dmgInfo:GetDamageForce(), severity * 0.35) end
end

local function WeaponImpact(ply, wep, hit, damage, force, direction)
    local cfg = impact.Config
    local grip = hg.GetWeaponImpactGrip(ply, wep)
    local directness = math.Clamp(-hit.normal:Dot(direction), 0, 1)
    local power = math.Clamp(damage / cfg.impactDamage * cfg.damagePowerWeight + math.max(force or 0, 0) / cfg.impactForce * cfg.forcePowerWeight, 0, 1)
    power = power * (cfg.grazingPower + directness * (1 - cfg.grazingPower))
    local shot = hit.shot
    local impulse = hit.impulse or shot and tonumber(shot.ImpactImpulse) or 0
    local hands = (grip.rightRelevant and 1 or 0) + (grip.leftRelevant and 1 or 0)
    local perHand = impulse * directness / math.max(hands, 1)
    if hands > 0 and perHand >= cfg.dislocationImpulse and hg.TryDislocateLimb then
        local severity = math.Clamp(perHand / cfg.dislocationImpulse - 0.5, 0, 2)
        if grip.rightRelevant then hg.TryDislocateLimb(ply.organism, "rarm", "up", severity) end
        if grip.leftRelevant then hg.TryDislocateLimb(ply.organism, "larm", "up", severity) end
        grip = hg.GetWeaponImpactGrip(ply, wep)
    end
    wep:SetNWFloat("HGEquipmentHitTime", CurTime())
    hook.Run("HGHeldWeaponHit", ply, wep, hit, damage, direction)

    ApplyEquipmentRecovery(wep, ply, direction, power)
    if wep.AbortBlockedAttack and not (hit.shot and hit.shot.Contact) then wep:AbortBlockedAttack() end
    local kind = HeldWeaponKind(wep)
    local side = direction:Dot(ply:EyeAngles():Right())
    if ply.ViewPunch then
        if kind == "melee" then
            if math.abs(side) < 0.3 then side = side < 0 and -0.3 or 0.3 end
            ply:ViewPunch(Angle(-power * 1.5, -side * power * 12, -side * power * 6))
        elseif kind == "gun" then
            ply:ViewPunch(Angle(-power * 8, -side * power * 10, -side * power * 4))
        else
            ply:ViewPunch(Angle(-power * 3, -side * power * 6, power))
        end
    end

    if isfunction(wep.OnHeldWeaponImpact) then
        wep:OnHeldWeaponImpact(hit, damage, force, direction, hit.shot)
    end

    local damageType = hit.damageType or (hit.shot and (hit.shot.DamageType or (not hit.shot.Contact and DMG_BULLET))) or DMG_CLUB
    local broken = hg.DamageEquipmentCondition(wep, damage, damageType, true)
    if broken then
        hg.DropWeaponFromImpact(ply, wep, direction, 1)
        return
    end

    if kind == "melee" and hg.StartStagger and power >= cfg.meleeStaggerMin then
        hg.StartStagger(ply, direction, power * cfg.meleeStaggerPower)
    end

    local chance, throw
    if kind == "melee" then
        chance, throw = power * power * cfg.meleeDropChance, cfg.meleeThrowChance
    elseif kind == "gun" then
        chance, throw = cfg.gunDropChance + power * cfg.gunDropPowerChance, cfg.gunThrowChance
    else
        local radius = wep.GetModelRadius and wep:GetModelRadius() or cfg.largeRadius
        local small = 1 - math.Clamp((radius - cfg.smallRadius) / (cfg.largeRadius - cfg.smallRadius), 0, 1)
        chance, throw = (cfg.otherDropChance + small * cfg.smallDropBonus) * Lerp(power, 0.7, 1.15), cfg.weaponThrowChance + small * 0.3
    end
    if grip.noHands then chance = cfg.maxDropChance end
    if math.Rand(0, 1) >= math.min(chance, cfg.maxDropChance) then return end
    hg.DropWeaponFromImpact(ply, wep, direction, math.Rand(0, 1) < throw and 1 or 0.3)
end

local function GetWeaponImpactAbsorption(wep, hit, direction, dmgInfo)
    local directness = math.Clamp(-hit.normal:Dot(direction), 0, 1)
    local profile = hg.GetEquipmentMaterialProfile(wep)
    local contactAbsorption = tonumber(wep.EquipmentContactAbsorption) or profile.contactAbsorption or impact.Config.contactAbsorption
    local absorbed = contactAbsorption * directness * math.Clamp(hit.thickness / 2, 0, 1)
    local blocking = wep.GetBlocking and wep:GetBlocking() or false
    local parry = false
    if blocking and wep.GetStartedBlocking and wep.GetBlockParryWindow then
        local elapsed = CurTime() - wep:GetStartedBlocking()
        parry = elapsed >= 0 and elapsed <= wep:GetBlockParryWindow()
    end
    local highFall = dmgInfo and dmgInfo:IsDamageType(DMG_FALL) and dmgInfo:GetDamageForce():Length() >= impact.Config.parryFallBreakSpeed
    if blocking then absorbed = math.max(absorbed, tonumber(wep.EquipmentBlockAbsorption) or profile.blockAbsorption or impact.Config.blockAbsorption) end
    if parry and not highFall then return 1, true end
    return math.Clamp(absorbed, 0, 1), false
end

local function GetHeldEntityImpactAbsorption(ent, hit, direction)
    local profile = hg.GetEquipmentMaterialProfile(ent)
    local directness = math.Clamp(-hit.normal:Dot(direction), 0, 1)
    local thickness = math.Clamp(hit.thickness / 3, 0.15, 1)
    return math.Clamp((tonumber(ent.EquipmentContactAbsorption) or profile.contactAbsorption) * directness * thickness, 0, 0.9)
end

local function GetEquipmentBallisticRemaining(ent, hit, shot, damage, scale, absorbed)
    local profile = hg.GetEquipmentMaterialProfile(ent)
    local condition = hg.GetEquipmentCondition(ent, true)
    if ent:GetNWBool("HGEquipmentBroken", false) then condition = math.min(condition, 0.15) end
    local penetration = math.max(tonumber(shot.Penetration) or damage * scale / 8, 0.1)
    local resistance = (tonumber(ent.EquipmentBallisticResistance) or profile.ballisticResistance) * Lerp(condition, 0.2, 1)
    local solidFraction = tonumber(ent.EquipmentSolidFraction) or impact.Config.weaponSolidFraction
    local maxThickness = tonumber(ent.EquipmentMaxThickness) or impact.Config.weaponMaxThickness
    local thickness = math.min(hit.thickness * solidFraction, maxThickness)
    local geometricDistance = math.min(penetration * 3 / math.max(profile.hardness, 0.05) * 0.4, 100)
    local remaining = math.Clamp(1 - thickness / math.max(geometricDistance, 0.01), 0, 1)
    remaining = math.min(remaining, math.Clamp((penetration - resistance) / penetration, 0, 1))
    if shot.Vel and hg.PhysBullet and hg.PhysBullet.CalcVelocityLostInMaterial then
        local speed = shot.Vel:Length()
        local after = hg.PhysBullet.CalcVelocityLostInMaterial(profile.mat, thickness * thickness, speed)
        remaining = math.min(remaining, (after / math.max(speed, 1)) ^ 2)
    end
    remaining = remaining * (1 - absorbed)
    if remaining < 0.02 then remaining = 0 end
    return remaining, penetration, profile
end

local function TraceReachesEquipmentWearer(trace, hit)
    if not trace or not IsValid(trace.Entity) or not hit or not IsValid(hit.body) then return false end
    if trace.Entity == hit.body or trace.Entity == hit.wearer then return true end
    local owner = hg.RagdollOwner and hg.RagdollOwner(trace.Entity)
    return IsValid(owner) and owner == hit.wearer
end

function hg.TryAbsorbEquipmentImpact(ent, dmgInfo, hitPos, direction, impactRadius)
    if impact.ProcessedDamage[dmgInfo] then return end
    if not IsValid(ent) or not isvector(hitPos) or not isvector(direction) or direction:LengthSqr() < 0.001 then return end
    if not dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT + DMG_CLUB + DMG_SLASH + DMG_CRUSH + DMG_FALL + DMG_VEHICLE) then return end
    local damage = dmgInfo:GetDamage()
    local ply = ent:IsPlayer() and ent or hg.RagdollOwner(ent)
    local wep = IsValid(ply) and ply:GetActiveWeapon()
    local parried = false
    local armorHit, armorResult
    if IsValid(ply) then
        local dir = direction:GetNormalized()
        local radius = math.max(tonumber(impactRadius) or 0, 0)
        local startPos = hitPos - dir * (48 + radius)
        local traceFilter = {ent, ply}
        if IsValid(wep) then
            traceFilter[#traceFilter + 1] = wep
            if IsValid(wep.worldModel) then traceFilter[#traceFilter + 1] = wep.worldModel end
        end
        local obstruction = util.TraceLine({start = hitPos, endpos = startPos, filter = traceFilter})
        if obstruction.Hit then startPos = obstruction.HitPos end
        local equipmentHits = {}
        if IsValid(wep) and wep ~= dmgInfo:GetInflictor() then
            local weaponHit = TraceHeldWeaponModel(ply, wep, startPos, hitPos + dir, impact.Config.weaponHitPadding + radius)
            if weaponHit then weaponHit.weapon, weaponHit.ply = wep, ply; equipmentHits[#equipmentHits + 1] = weaponHit end
        end
        for _, heldEnt in ipairs(hg.GetHeldEquipmentEntities(ply)) do
            local model = heldEnt:GetModel()
            local heldHit = model and hg.TraceEquipmentModel(model, heldEnt:GetPos(), heldEnt:GetAngles(), heldEnt:GetModelScale(), startPos, hitPos + dir, radius)
            if heldHit then heldHit.heldEntity, heldHit.ply = heldEnt, ply; equipmentHits[#equipmentHits + 1] = heldHit end
        end
        if hg.TraceArmorShot then
            SetupEntityBones(ent)
            hg.TraceArmorShot(ent, startPos, hitPos + dir, {}, equipmentHits, radius, true, {DamageType = dmgInfo:GetDamageType()})
        end
        table.sort(equipmentHits, function(a, b) return a.fraction < b.fraction end)
        local hit = equipmentHits[1]
        if hit then
            hit.damageType = dmgInfo:GetDamageType()
            local absorbed
            if hit.armor then
                local inflictor = dmgInfo:GetInflictor()
                local bullet = IsValid(inflictor) and inflictor.bullet or nil
                local armorShot = {
                    DamageType = dmgInfo:GetDamageType(),
                    Diameter = bullet and bullet.Diameter,
                    Penetration = bullet and bullet.Penetration or damage / 2,
                    bullet = bullet,
                }
                armorResult = hg.ProcessArmorModelHit and hg.ProcessArmorModelHit(hit, damage, dmgInfo:GetDamageForce(), dir, armorShot)
                armorHit = hit
                absorbed = 1 - math.Clamp(armorResult and armorResult.scale or 1, 0, 1)
            elseif hit.weapon then
                if hit.weapon.HGEquipmentContactTick ~= engine.TickCount() then
                    WeaponImpact(ply, hit.weapon, hit, damage, dmgInfo:GetDamageForce():Length(), dir)
                end
                hit.weapon.HGEquipmentContactTick = nil
                local weaponParry
                absorbed, weaponParry = GetWeaponImpactAbsorption(hit.weapon, hit, dir, dmgInfo)
                if dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT) then absorbed = 1 end
                if IsValid(ply) and ply:IsPlayer() and hg.organism.CombatSuccess and (weaponParry or absorbed > 0.3) then
                    hg.organism.CombatSuccess(ply.organism, weaponParry and hg.PsycheCombat.parryRelief or hg.PsycheCombat.blockRelief)
                end
                if weaponParry then
                    parried = true
                    if hit.weapon.PlayBlockImpactEffect then
                        hit.weapon:PlayBlockImpactEffect({HitPos = hit.position, HitNormal = hit.normal}, hit.weapon, "parry")
                    end
                end
            else
                absorbed = GetHeldEntityImpactAbsorption(hit.heldEntity, hit, dir)
                HeldEntityImpact(ply, hit.heldEntity, hit, damage, dir, dmgInfo:GetDamageType())
            end
            dmgInfo:ScaleDamage(1 - absorbed)
            dmgInfo:SetDamageForce(dmgInfo:GetDamageForce() * (1 - absorbed))
        end
    end
    if hg.Appearance and hg.Appearance.TryAbsorbAccessoryImpact then
        hg.Appearance.TryAbsorbAccessoryImpact(ent, dmgInfo, hitPos, direction, nil, impactRadius)
    end
    local state = parried and {parried = true} or {}
    if armorHit then
        state.armorHits = {[armorHit.key] = true}
        state.penetration = armorResult and armorResult.penetration
    end
    impact.ProcessedDamage[dmgInfo] = state
    return dmgInfo:GetDamage() < damage
end

function hg.GetWeaponHandPoints(wep)
    if hg.GetReportedHandPoints then
        local reportedRight, reportedLeft = hg.GetReportedHandPoints(wep)
        if reportedRight then return reportedRight, reportedLeft end
    end
    local handPos, handAng = wep.handPos, wep.handAng
    if not isvector(handPos) or not isangle(handAng) then return end
    local gripPos = handPos + handAng:Up() * -1
    local rightPos = LocalToWorld(wep.RHPosOffset or vector_origin, wep.RHAngOffset or angle_zero, gripPos, handAng)
    local leftPos
    if isvector(wep.LHPos) and isangle(wep.LHAng) then
        local leftAng = Angle(handAng)
        leftAng:RotateAroundAxis(handAng:Forward(), -90)
        local basePos, baseAng = LocalToWorld(wep.LHPos, wep.LHAng, gripPos, leftAng)
        leftPos = LocalToWorld(wep.LHPosOffset or vector_origin, wep.LHAngOffset or angle_zero, basePos, baseAng)
    end

    return rightPos, leftPos
end

function hg.TraceOrganismArms(body, startPos, endPos, padding, wep, pose)
    if not IsValid(body) or not isvector(startPos) or not isvector(endPos) then return end
    padding = math.max(tonumber(padding) or 0, 0)
    local ray = endPos - startPos
    local best
    local owner = hg.RagdollOwner and hg.RagdollOwner(body)
    local org = body.organism or IsValid(owner) and owner.organism or {}
    local set = body.GetHitboxSet and body:GetHitboxSet() or 0
    local armHitboxBones = {}
    local modelScale = body.GetModelScale and body:GetModelScale() or 1
    local function IsArmBone(name)
        name = string.lower(tostring(name or ""))
        local side = name:find("_l_", 1, true) and "l" or name:find("_r_", 1, true) and "r"
        if not side then return end
        local isHand = name:find("hand", 1, true) ~= nil
        local isForearm = name:find("forearm", 1, true) ~= nil
        local isUpper = name:find("upperarm", 1, true) ~= nil
        local isClavicle = name:find("clavicle", 1, true) ~= nil
        if not (isHand or isForearm or isUpper or isClavicle) then return end
        return side, isHand, isForearm, isUpper, isClavicle
    end
    local function IsAmputated(side, isHand, isForearm, isUpper, isClavicle)
        if org[side .. "armupamputated"] then return true end
        if (isClavicle or isUpper) and org[side .. "armupamputated"] then return true end
        if (isForearm or isHand) and org[side .. "armamputated"] then return true end
        return isHand and org[side .. "handamputated"] or false
    end
    local function AddArmTrace(index, bone, mins, maxs, hitSide, fallback)
        if not bone or not mins or not maxs then return end
        if body.GetManipulateBoneScale then
            local manipulatedScale = body:GetManipulateBoneScale(bone)
            if isvector(manipulatedScale) and manipulatedScale:LengthSqr() < 0.1 then return end
        end
        local matrix = body.GetBoneMatrix and (hg.GetIKBoneMatrix and hg.GetIKBoneMatrix(body, bone) or body:GetBoneMatrix(bone))
        if IsValid(wep) and IsValid(pose) and body:IsPlayer() then
            local support = wep.GetHandSupportState and wep:GetHandSupportState()
            local hand = body:GetBoneName(bone)
            local supported = support and (hitSide == "l" and support.leftSupport or hitSide == "r" and support.rightSupport)
            local enabled = hitSide == "l" and wep.setlhik ~= false or hitSide == "r" and wep.setrhik ~= false
            if supported and enabled and hand:find("_Hand", 1, true) and isfunction(pose.LookupBone) then
                local poseBone = pose:LookupBone(hand)
                matrix = poseBone and pose:GetBoneMatrix(poseBone) or matrix
            end
        end
        local bonePos, boneAng = matrix and matrix:GetTranslation(), matrix and matrix:GetAngles()
        if not bonePos and body.GetBonePosition then bonePos, boneAng = body:GetBonePosition(bone) end
        if not isvector(bonePos) or not isangle(boneAng) then return end
        local expand = Vector(padding, padding, padding)
        mins, maxs = mins * modelScale, maxs * modelScale
        local position, normal, fraction = util.IntersectRayWithOBB(startPos, ray, bonePos, boneAng, mins - expand, maxs + expand)
        if not position or best and fraction >= best.Fraction then return end
        local physicsBone
        if isfunction(body.TranslateBoneToPhysBone) then physicsBone = body:TranslateBoneToPhysBone(bone) end
        best = {Hit = true, HitWorld = false, HitSky = false, StartSolid = false, AllSolid = false,
            Entity = body, HitPos = position, HitNormal = normal, Normal = ray:GetNormalized(), StartPos = startPos,
            Fraction = fraction, HitBox = fallback and 0 or index, HitBoxBone = bone, PhysicsBone = physicsBone or 0,
            HGArmFallback = fallback, SurfaceProps = util.GetSurfaceIndex("flesh"),
            HitGroup = hitSide == "l" and HITGROUP_LEFTARM or HITGROUP_RIGHTARM, MatType = MAT_FLESH}
        if fallback then
            best.HGArmBounds = {pos = bonePos, ang = boneAng, mins = mins - expand, maxs = maxs + expand}
        end
    end
    if body.GetHitBoxCount and body.GetHitBoxBone and body.GetHitBoxBounds and body.GetBoneName then
        for index = 0, (body:GetHitBoxCount(set) or 0) - 1 do
            local bone = body:GetHitBoxBone(index, set)
            local name = bone and body:GetBoneName(bone) or ""
            local hitSide, isHand, isForearm, isUpper, isClavicle = IsArmBone(name)
            if not hitSide or IsAmputated(hitSide, isHand, isForearm, isUpper, isClavicle) then continue end
            local mins, maxs = body:GetHitBoxBounds(index, set)
            if mins and maxs then
                armHitboxBones[bone] = true
                AddArmTrace(index, bone, mins, maxs, hitSide, false)
            end
        end
    end
    if body.GetBoneCount and body.GetBoneName then
        for bone = 0, (body:GetBoneCount() or 0) - 1 do
            local name = body:GetBoneName(bone)
            local hitSide, isHand, isForearm, isUpper, isClavicle = IsArmBone(name)
            if not hitSide or armHitboxBones[bone] or IsAmputated(hitSide, isHand, isForearm, isUpper, isClavicle) then continue end
            local extent = isHand and 3 or isClavicle and 4 or 6
            AddArmTrace(nil, bone, Vector(-extent, -3, -3), Vector(extent, 3, 3), hitSide, true)
        end
    end
    if IsValid(wep) and body:IsPlayer() then
        local support = wep.GetHandSupportState and wep:GetHandSupportState(body) or {}
        local rightPos, leftPos = hg.GetWeaponHandPoints(wep)
        for side, handPos in pairs({r = rightPos, l = leftPos}) do
            local supported = side == "l" and support.leftSupport or side == "r" and support.rightSupport
            local bone = body:LookupBone(side == "l" and "ValveBiped.Bip01_L_Hand" or "ValveBiped.Bip01_R_Hand")
            if not supported or not bone or IsAmputated(side, true, false, false, false) then continue end
            local expand = Vector(padding, padding, padding)
            local mins, maxs = Vector(-3.5, -3.5, -3.5) - expand, Vector(3.5, 3.5, 3.5) + expand
            local position, normal, fraction = util.IntersectRayWithOBB(startPos, ray, handPos, angle_zero, mins, maxs)
            if not position or best and fraction >= best.Fraction then continue end
            best = {Hit = true, HitWorld = false, HitSky = false, StartSolid = false, AllSolid = false,
                Entity = body, HitPos = position, HitNormal = normal, Normal = ray:GetNormalized(), StartPos = startPos,
                Fraction = fraction, HitBox = 0, HitBoxBone = bone, PhysicsBone = body:TranslateBoneToPhysBone(bone) or 0,
                HGArmFallback = true, SurfaceProps = util.GetSurfaceIndex("flesh"),
                HitGroup = side == "l" and HITGROUP_LEFTARM or HITGROUP_RIGHTARM, MatType = MAT_FLESH,
                HGArmBounds = {pos = handPos, ang = angle_zero, mins = mins, maxs = maxs}}
        end
    end
    return best
end

function hg.IsSmallEquipmentRound(shot)
    local ammoName = shot.AmmoType or shot.AmmoID
    if isnumber(ammoName) then ammoName = game.GetAmmoName(ammoName) end
    local data = hg.ammotypeshuy and hg.ammotypeshuy[ammoName] or {}
    local diameter = tonumber(shot.Diameter) or tonumber(data.Diameter)
    local speed = tonumber(shot.Speed) or tonumber(data.Speed) or (shot.Vel and shot.Vel:Length() / 52.5)
    local ammo = string.lower(tostring(ammoName or ""))
    if ammo:find("rifle", 1, true) or ammo:find("5.56", 1, true) or ammo:find("7.62", 1, true) or ammo:find("9x39", 1, true) then return false end
    local namedPistol = ammo:find("9x19", 1, true) or ammo:find("9mm", 1, true) or ammo:find("pistol", 1, true)
    if not namedPistol and speed and speed > 450 then return false end
    return diameter and diameter <= 9.1 and speed and speed > 0 or false
end

local impactEffects = {
    [MAT_METAL] = "metal",
    [MAT_WOOD] = "wood",
    [MAT_GLASS] = "glass",
    [MAT_FLESH] = "flesh",
    [MAT_PLASTIC] = "concrete",
    [MAT_CONCRETE] = "concrete",
}

local function PlayEquipmentBulletImpact(hit, material, direction)
    local effectName = impactEffects[material]
    if effectName then
        local effect = EffectData()
        effect:SetOrigin(hit.position)
        effect:SetStart(hit.position + direction * 2)
        effect:SetNormal(hit.normal)
        effect:SetMagnitude(1)
        effect:SetScale(1)
        util.Effect("zippy_impact_" .. effectName, effect, true, true)
    end

    if material == MAT_METAL then
        local sparks = EffectData()
        sparks:SetOrigin(hit.position)
        sparks:SetNormal(hit.normal)
        sparks:SetMagnitude(1)
        sparks:SetScale(1)
        util.Effect("Sparks", sparks, true, true)
    end
end

local function TraceBelongsToPlayer(trace, ply)
    local ent = trace and trace.Hit and trace.Entity
    if not IsValid(ent) or ent:IsWorld() then return false end
    if ent == ply or ent == hg.GetCurrentCharacter(ply) then return true end
    return hg.RagdollOwner and hg.RagdollOwner(ent) == ply or false
end

local function IsUnposedArmTrace(trace, body)
    if not trace or not trace.Hit or trace.HGArmFallback or not IsValid(body) or not body:IsPlayer() or trace.Entity ~= body then return false end
    return trace.HitGroup == HITGROUP_LEFTARM or trace.HitGroup == HITGROUP_RIGHTARM
end

local function BodyHitboxFraction(body, startPos, endPos)
    local set = body:GetHitboxSet() or 0
    local scale = body:GetModelScale() or 1
    local ray = endPos - startPos
    local best
    for index = 0, (body:GetHitBoxCount(set) or 0) - 1 do
        local group = body:GetHitBoxHitGroup(index, set)
        if group == HITGROUP_LEFTARM or group == HITGROUP_RIGHTARM then continue end
        local bone = body:GetHitBoxBone(index, set)
        local matrix = bone and (hg.GetIKBoneMatrix and hg.GetIKBoneMatrix(body, bone) or body:GetBoneMatrix(bone))
        local mins, maxs = body:GetHitBoxBounds(index, set)
        if not matrix or not mins or not maxs then continue end
        local position, _, fraction = util.IntersectRayWithOBB(startPos, ray, matrix:GetTranslation(), matrix:GetAngles(), mins * scale, maxs * scale)
        if position and (not best or fraction < best) then best = fraction end
    end
    return best
end

local debugWeaponHits = CreateConVar("hg_debug_weaponhits", "0", FCVAR_NONE)

local OWN_GRIP_RADIUS_SQR = 40 * 40

local function IsOwnGripHit(trace, shooter)
    local ent = trace.Entity
    local bone = ent:IsPlayer() and trace.HitBoxBone
    if not bone and ent:IsRagdoll() and isfunction(ent.TranslatePhysBoneToBone) then bone = ent:TranslatePhysBoneToBone(trace.PhysicsBone or 0) end
    local name = bone and bone >= 0 and string.lower(ent:GetBoneName(bone) or "") or ""
    if not (name:find("hand", 1, true) or name:find("forearm", 1, true)) then return false end
    local wep = shooter:GetActiveWeapon()
    local ref = IsValid(wep) and (isvector(wep.handPos) and wep.handPos or wep:GetPos()) or shooter:EyePos()
    return trace.HitPos:DistToSqr(ref) <= OWN_GRIP_RADIUS_SQR
end

function hg.SkipOwnGripHit(trace, startPos, endPos, shooter, filter, mask)
    if IsValid(shooter) and shooter:IsWeapon() then shooter = shooter:GetOwner() end
    if not IsValid(shooter) or not shooter:IsPlayer() or shooter.suiciding then return trace end
    local direction = (endPos - startPos):GetNormalized()
    for _ = 1, 4 do
        if not trace or not trace.Hit or not TraceBelongsToPlayer(trace, shooter) or not IsOwnGripHit(trace, shooter) then break end
        trace = util.TraceLine({start = trace.HitPos + direction * 2, endpos = endPos, mask = mask or MASK_SHOT, filter = filter})
    end
    return trace
end

local function DebugWeaponTrace(ply, wep, startPos, endPos, hit, obstructionFraction, originalTrace)
    local model, pos, ang, scale, pose = hg.GetHeldWeaponImpactModel(ply, wep)
    local ray = endPos - startPos
    local rayLength = math.max(ray:Length(), 0.001)
    local closest = isvector(pos) and (pos - startPos):Cross(ray / rayLength):Length() or -1
    local set = IsValid(pose) and pose.GetHitboxSet and pose:GetHitboxSet() or 0
    local poseBoxes = IsValid(pose) and pose:GetHitBoxCount(set) or -1
    local realGeometry = isstring(wep.WorldModel) and GetGeometry(wep.WorldModel)
    local reported = wep.HGReportedPose
    local entity = originalTrace and originalTrace.Entity
    print(string.format("[HGWeaponDebug] victim=%s wep=%s model=%s pose=%s boxes=%d realConvex=%s ray->pose=%.1f hit=%s obstruction=%.3f traceEnt=%s reportedAge=%s",
        ply:Nick(), wep:GetClass(), tostring(model), tostring(IsValid(pose)), poseBoxes, realGeometry and #realGeometry.convexes or "nil", closest,
        hit and string.format("%.3f", hit.fraction) or "MISS", obstructionFraction, IsValid(entity) and entity:GetClass() or tostring(entity),
        reported and string.format("%.2f", CurTime() - reported.time) or "none"))
    debugoverlay.Line(startPos, endPos, 6, Color(255, 255, 0), true)
    if isvector(pos) and isangle(ang) then debugoverlay.Axis(pos, ang, 12, 6, true) end
    if IsValid(pose) and poseBoxes > 0 then
        for _, box in ipairs(CollectPoseBoxes(pose, scale or 1)) do
            debugoverlay.BoxAngles(box.pos, box.mins, box.maxs, box.ang, 6, Color(255, 0, 0, 40))
        end
    end
end

local function TraceHeldWeaponShot(startPos, endPos, shooter, damage, force, originalTrace, shot)
    if not isvector(startPos) or not isvector(endPos) or startPos:DistToSqr(endPos) < 0.000001 then return originalTrace end
    originalTrace = originalTrace or {}
    shot = shot or {}
    local firingWeapon = IsValid(shot.Inflictor) and shot.Inflictor:IsWeapon() and shot.Inflictor or nil
    if IsValid(shooter) and shooter:IsWeapon() then
        firingWeapon = firingWeapon or shooter
        shooter = shooter:GetOwner()
    end
    shot.EquipmentHits = shot.EquipmentHits or {}
    local seen, hits, checkedBodies, armTraces = shot.EquipmentHits, {}, {}, {}
    local segment = endPos - startPos
    local segmentLength = segment:Length()
    local direction = segment / segmentLength
    local obstructionFraction = 1
    if originalTrace and originalTrace.Hit and isvector(originalTrace.HitPos) then
        obstructionFraction = math.Clamp(startPos:Distance(originalTrace.HitPos) / segmentLength, 0, 1)
    end
    local cfg = impact.Config
    local projectileRadius = math.max(tonumber(shot.EquipmentRadius) or 0, 0)
    local filter = shot.TraceFilter or shot.Filter
    local function CanHit(ent)
        if ent == shot.IgnoreEntity then return false end
        if isfunction(filter) then return filter(ent) == true end
        if istable(filter) then return not table.HasValue(filter, ent) end
        return ent ~= filter
    end
    for _, ply in ipairs(player.GetAll()) do
        if ply == shooter or not ply:Alive() then continue end
        local body = hg.GetCurrentCharacter(ply)
        if not IsValid(body) or not CanHit(ply) or not CanHit(body) then continue end
        SetupEntityBones(body)
        checkedBodies[body] = true
        checkedBodies[ply] = true
        local wep = ply:GetActiveWeapon()
        local pose
        local wearerSlack = 0
        local weaponEnd = endPos
        if not shot.Contact and TraceBelongsToPlayer(originalTrace, ply) then
            local slackUnits = cfg.weaponWearerSlack
            if IsUnposedArmTrace(originalTrace, body) then
                local bodyFraction = BodyHitboxFraction(body, startPos, endPos) or 1
                slackUnits = math.max(slackUnits, (bodyFraction - obstructionFraction) * segmentLength)
            end
            wearerSlack = slackUnits / segmentLength
            weaponEnd = endPos + direction * slackUnits
        end
        local weaponRatio = 1 + wearerSlack
        if debugWeaponHits:GetBool() and wearerSlack > 0 and not (IsValid(wep) and wep ~= firingWeapon and CanHit(wep) and (shot.Contact or not seen[wep])) then
            print(string.format("[HGWeaponDebug] SKIPPED victim=%s wepValid=%s isFiring=%s canHit=%s seen=%s", ply:Nick(), tostring(IsValid(wep)), tostring(wep == firingWeapon), tostring(IsValid(wep) and CanHit(wep)), tostring(IsValid(wep) and seen[wep] == true)))
        end
        if IsValid(wep) and wep ~= firingWeapon and CanHit(wep) and (shot.Contact or not seen[wep]) then
            local hit
            hit, pose = TraceHeldWeaponModel(ply, wep, startPos, weaponEnd, cfg.weaponHitPadding + projectileRadius)
            if debugWeaponHits:GetBool() and (hit or TraceBelongsToPlayer(originalTrace, ply)) then
                DebugWeaponTrace(ply, wep, startPos, weaponEnd, hit, obstructionFraction, originalTrace)
            end
            if hit then
                hit.fraction = hit.fraction * weaponRatio
                if hit.fraction <= obstructionFraction + wearerSlack + 0.0001 then
                    hit.weapon, hit.ply, hit.key = wep, ply, wep
                    hit.shot, hit.slack = shot, wearerSlack
                    hits[#hits + 1] = hit
                end
            end
        end
        local armTrace = hg.TraceOrganismArms(body, startPos, endPos, (shot.Contact and cfg.armHitPadding or 0) + projectileRadius, wep, pose)
        if armTrace then armTraces[#armTraces + 1] = armTrace end
        for _, heldEnt in ipairs(hg.GetHeldEquipmentEntities(ply)) do
            if not CanHit(heldEnt) or seen[heldEnt] and not shot.Contact then continue end
            local model = heldEnt:GetModel()
            local hit = model and hg.TraceEquipmentModel(model, heldEnt:GetPos(), heldEnt:GetAngles(), heldEnt:GetModelScale(), startPos, weaponEnd, cfg.weaponHitPadding + projectileRadius)
            if hit then
                hit.fraction = hit.fraction * weaponRatio
                if hit.fraction <= obstructionFraction + wearerSlack + 0.0001 then
                    hit.heldEntity, hit.ply, hit.key, hit.shot, hit.slack = heldEnt, ply, heldEnt, shot, wearerSlack
                    hits[#hits + 1] = hit
                end
            end
        end
        if hg.Appearance and hg.Appearance.TraceAccessoryShot then
            hg.Appearance.TraceAccessoryShot(body, startPos, endPos, seen, hits, projectileRadius)
        end
        if hg.TraceArmorShot then
            hg.TraceArmorShot(body, startPos, endPos, seen, hits, projectileRadius, TraceBelongsToPlayer(originalTrace, ply), shot)
        end
    end
    local fullFraction = originalTrace.Hit and (originalTrace.Fraction or 1) / math.max(obstructionFraction, 0.000001) or 1
    for _, armTrace in ipairs(armTraces) do
        local overlapsEquipment = false
        local unposed = IsUnposedArmTrace(armTrace, armTrace.Entity)
        if armTrace.HGArmFallback or unposed then
            for _, hit in ipairs(hits) do
                if (hit.weapon or hit.heldEntity) and IsValid(hit.ply) and hg.GetCurrentCharacter(hit.ply) == armTrace.Entity then
                    if unposed then
                        overlapsEquipment = true
                        break
                    end
                    local bounds = armTrace.HGArmBounds
                    local inside = bounds and WorldToLocal(hit.position, angle_zero, bounds.pos, bounds.ang):WithinAABox(bounds.mins, bounds.maxs)
                    if hit.fraction <= armTrace.Fraction + 0.0001 or inside then
                        overlapsEquipment = true
                        break
                    end
                end
            end
        end
        if not overlapsEquipment and armTrace.Fraction < obstructionFraction then
            obstructionFraction = armTrace.Fraction
            originalTrace = armTrace
        end
    end
    if originalTrace.HGArmFallback ~= nil then originalTrace.Fraction = obstructionFraction * fullFraction end
    for index = #hits, 1, -1 do
        local hit = hits[index]
        local slack = hit.slack and TraceBelongsToPlayer(originalTrace, hit.ply) and hit.slack or 0
        if hit.fraction > obstructionFraction + slack + 0.0001 then table.remove(hits, index) end
    end
    table.sort(hits, function(a, b) return a.fraction < b.fraction end)
    local scale = 1
    shot.ArmorModelHits = shot.ArmorModelHits or {}
    for _, hit in ipairs(hits) do
        local alreadyHit = seen[hit.key]
        seen[hit.key] = true
        if shot.Contact then
            local contactScale = 1
            local armorResult
            if hit.armor then
                armorResult = hg.ProcessArmorModelHit and hg.ProcessArmorModelHit(hit, damage, force, direction, shot)
                contactScale = armorResult and armorResult.scale or 1
                shot.ArmorModelHits[hit.key] = true
            elseif hit.weapon then
                if not alreadyHit then WeaponImpact(hit.ply, hit.weapon, hit, damage, force, direction) end
                hit.weapon.HGEquipmentContactTick = engine.TickCount()
            elseif hit.heldEntity then
                if not alreadyHit then HeldEntityImpact(hit.ply, hit.heldEntity, hit, damage, direction, shot.DamageType or DMG_CLUB) end
            else
                local info = DamageInfo()
                info:SetDamage(damage)
                info:SetDamageType(shot.DamageType or DMG_CLUB)
                hg.Appearance.TryAbsorbAccessoryImpact(hit.body, info, hit.position, direction * (force or damage), hit)
                contactScale = info:GetDamage() / math.max(damage, 0.001)
                if not GetConVar("hg_hatprotect"):GetBool() then continue end
            end

            if (hit.armor or not hit.weapon and not hit.heldEntity) and TraceReachesEquipmentWearer(originalTrace, hit) and not (armorResult and armorResult.stopped) then
                local tr = table.Copy(originalTrace or {})
                tr.HGEquipmentScale = contactScale
                tr.HGEquipmentProcessed = true
                tr.HGArmorModelHits = shot.ArmorModelHits
                tr.HGArmorModelContact = true
                tr.HGArmorModelBlocked = false
                return tr
            end
            local tr = table.Copy(originalTrace or {})
            tr.Hit, tr.HitWorld, tr.HitSky = true, false, false
            if hit.armor and hg.organism.ApplyBlockedHelmetNeckLoad then
                hg.organism.ApplyBlockedHelmetNeckLoad(hit, damage, direction, shot.Inflictor)
            end
            tr.Entity = hit.weapon or hit.heldEntity or game.GetWorld()
            tr.HitPos, tr.HitNormal, tr.Normal = hit.position, hit.normal, direction
            tr.StartSolid, tr.AllSolid = false, false
            tr.HitGroup, tr.PhysicsBone, tr.HitBox, tr.HitBoxBone = HITGROUP_GENERIC, 0, 0, 0
            local equipment = hit.weapon or hit.heldEntity
            local profile = equipment and hg.GetEquipmentMaterialProfile(equipment)
            tr.MatType, tr.Fraction = hit.armor and MAT_METAL or profile and profile.mat or MAT_PLASTIC, hit.fraction
            tr.HGEquipmentContact = true
            tr.HGEquipmentScale = contactScale
            tr.HGEquipmentProcessed = true
            tr.HGArmorModelHits = shot.ArmorModelHits
            tr.HGArmorModelContact = hit.armor ~= nil
            tr.HGArmorModelBlocked = hit.armor ~= nil
            if hit.weapon then
                local directness = math.Clamp(-hit.normal:Dot(direction), 0, 1)
                local absorbed = impact.Config.contactAbsorption * directness * math.Clamp(hit.thickness / 2, 0, 1)
                tr.HGEquipmentScale = 1 - absorbed
                tr.HGEquipmentWeapon = hit.weapon
                tr.HGEquipmentIntercept = true
            elseif hit.heldEntity then
                tr.HGEquipmentHeldEntity = hit.heldEntity
                tr.HGEquipmentIntercept = true
            else
                tr.HGEquipmentAccessory = hit
                tr.HGEquipmentIntercept = true
            end
            return tr
        end
        if hit.armor then
            local result = hg.ProcessArmorModelHit and hg.ProcessArmorModelHit(hit, damage * scale, (force or 0) * scale, direction, shot)
            shot.ArmorModelHits[hit.key] = true
            if result then
                scale = scale * math.Clamp(result.scale or 1, 0, 1)
                if result.penetration ~= nil then
                    shot.Penetration = result.penetration
                    shot.EquipmentPenetration = result.penetration
                end
                if result.stopped or scale <= 0.001 then
                    local tr = table.Copy(originalTrace or {})
                    tr.Hit, tr.HitWorld, tr.HitSky = true, false, false
                    tr.Entity, tr.HitPos, tr.HitNormal, tr.Normal = game.GetWorld(), hit.position, hit.normal, direction
                    tr.StartSolid, tr.AllSolid, tr.MatType = false, false, result.material or MAT_METAL
                    tr.Fraction = hit.fraction
                    tr.HGEquipmentBlocked, tr.HGEquipmentScale = true, 0
                    tr.HGEquipmentProcessed, tr.HGEquipmentIntercept = true, true
                    tr.HGArmorModelHits = shot.ArmorModelHits
                    tr.HGArmorModelContact = true
                    tr.HGArmorModelBlocked = true
                    return tr
                end
            end
        elseif hit.weapon or hit.heldEntity then
            local equipment = hit.weapon or hit.heldEntity
            local absorbed, parry
            if hit.weapon then
                absorbed, parry = GetWeaponImpactAbsorption(hit.weapon, hit, direction)
                if shot.ImpactImpulse then hit.impulse = shot.ImpactImpulse * math.sqrt(scale) end
                WeaponImpact(hit.ply, hit.weapon, hit, damage * scale, (force or 0) * scale, direction)
            else
                absorbed = GetHeldEntityImpactAbsorption(hit.heldEntity, hit, direction)
                HeldEntityImpact(hit.ply, hit.heldEntity, hit, damage * scale, direction, shot.DamageType or DMG_BULLET)
            end
            local remaining, penetration, profile = GetEquipmentBallisticRemaining(equipment, hit, shot, damage, scale, absorbed)
            if hit.weapon or equipment.HGAccessoryID and hg.IsSmallEquipmentRound(shot) then remaining = 0 end
            local material = profile.mat
            shot.Penetration = penetration * remaining
            shot.EquipmentPenetration = shot.Penetration
            scale = scale * remaining
            PlayEquipmentBulletImpact(hit, material, direction)
            if HG_BulletImpactSounds then HG_BulletImpactSounds.PlayMaterialImpact({HitPos = hit.position, MatType = material}) end
            if hit.weapon and hit.weapon:GetClass() == "weapon_pan" and remaining <= 0.001 then
                hook.Run("HGEquipmentBulletBlocked", hit.ply, "pan", hit.weapon, hit.position)
            end
            if parry then
                local tr = table.Copy(originalTrace or {})
                tr.Hit, tr.HitWorld, tr.HitSky = true, false, false
                tr.Entity, tr.HitPos, tr.HitNormal, tr.Normal = game.GetWorld(), hit.position, hit.normal, direction
                tr.StartSolid, tr.AllSolid, tr.MatType = false, false, material
                tr.Fraction = hit.fraction
                tr.HGEquipmentBlocked, tr.HGEquipmentScale = true, 0
                tr.HGEquipmentProcessed, tr.HGEquipmentIntercept = true, true
                tr.HGEquipmentWeapon = hit.weapon
                if hit.weapon.PlayBlockImpactEffect then
                    hit.weapon:PlayBlockImpactEffect({HitPos = hit.position, HitNormal = hit.normal}, hit.weapon, "parry")
                end
                return tr
            end
            if scale <= 0.001 then
                local tr = table.Copy(originalTrace or {})
                tr.Hit, tr.HitWorld, tr.HitSky = true, false, false
                tr.Entity, tr.HitPos, tr.HitNormal, tr.Normal = game.GetWorld(), hit.position, hit.normal, direction
                tr.StartSolid, tr.AllSolid, tr.MatType = false, false, material
                local endsAtOriginalHit = originalTrace and originalTrace.Hit and isvector(originalTrace.HitPos) and endPos:DistToSqr(originalTrace.HitPos) < 0.0001
                tr.Fraction = endsAtOriginalHit and originalTrace.Fraction * hit.fraction or hit.fraction
                tr.HGEquipmentBlocked, tr.HGEquipmentScale = true, 0
                tr.HGEquipmentProcessed, tr.HGEquipmentIntercept = true, true
                tr.HGEquipmentWeapon = hit.weapon
                tr.HGEquipmentHeldEntity = hit.heldEntity
                return tr
            end
        else
            local info = DamageInfo()
            info:SetDamage(damage * scale)
            info:SetDamageType(shot.DamageType or DMG_BULLET)
            hg.Appearance.TryAbsorbAccessoryImpact(hit.body, info, hit.position, direction * (force or damage), hit)
            scale = scale * info:GetDamage() / math.max(damage * scale, 0.001)
            if hg.IsSmallEquipmentRound(shot) and GetConVar("hg_hatprotect"):GetBool() then
                local tr = table.Copy(originalTrace)
                tr.Hit, tr.HitWorld, tr.HitSky = true, false, false
                tr.Entity, tr.HitPos, tr.HitNormal, tr.Normal = game.GetWorld(), hit.position, hit.normal, direction
                tr.StartSolid, tr.AllSolid, tr.Fraction = false, false, hit.fraction
                tr.HGEquipmentBlocked, tr.HGEquipmentScale, tr.HGEquipmentProcessed = true, 0, true
                return tr
            end
        end
    end
    originalTrace.HGEquipmentScale = scale
    originalTrace.HGEquipmentPenetration = shot.EquipmentPenetration
    originalTrace.HGEquipmentProcessed = checkedBodies[originalTrace.Entity] == true
    originalTrace.HGArmorModelHits = shot.ArmorModelHits
    return originalTrace
end

function hg.TraceHeldWeaponShot(startPos, endPos, shooter, damage, force, originalTrace, shot)
    local trace = TraceHeldWeaponShot(startPos, endPos, shooter, damage, force, originalTrace, shot)
    if not trace or not trace.Hit then return trace end
    if trace.HGEquipmentIntercept or trace.HGArmFallback ~= nil then
        local surface = trace.MatType == MAT_FLESH and "flesh" or trace.MatType == MAT_METAL and "metal" or trace.MatType == MAT_WOOD and "wood" or "plastic"
        trace.SurfaceProps = util.GetSurfaceIndex(surface)
        trace.StartPos = startPos
        trace.HitBox = trace.HitBox or 0
        trace.PhysicsBone = trace.PhysicsBone or 0
        trace.HitBoxBone = trace.HitBoxBone or 0
    end
    return trace
end

hook.Add("EntityTakeDamage", "HG_HeldEquipmentResistance", function(ent, dmgInfo)
    if not IsValid(ent) or (ent.HGHeldEquipmentResistanceUntil or 0) < CurTime() then return end
    dmgInfo:ScaleDamage(1 / impact.Config.heldDurabilityMultiplier)
end)

if SERVER then
    hook.Add("EntityFireBullets", "HG_EquipmentNativeBulletRoute", function(source, bullet)
        if not istable(bullet) or bullet.HGEquipmentNativeRouted then return end
        if hg.PhysBullet and hg.PhysBullet.CreateBullet and not bullet.DontUsePhysBullets and not bullet.ZCityWindDisablePhysBullets then return end
        if ZCityWind and ZCityWind.IsSandboxGamemode and ZCityWind.IsSandboxGamemode() and ZCityWind.Config and ZCityWind.Config.ReplaceSandboxBullets and not bullet.DontUsePhysBullets and not bullet.ZCityWindDisablePhysBullets then return end

        local attacker = bullet.Attacker
        if IsValid(attacker) and attacker:IsWeapon() then attacker = attacker:GetOwner() end
        if not IsValid(attacker) and IsValid(source) then
            attacker = source:IsWeapon() and source:GetOwner() or source:IsPlayer() and source or nil
        end
        if IsValid(source) and source:IsPlayer() and (not IsValid(attacker) or not attacker:IsPlayer()) then attacker = source end
        if not IsValid(attacker) or not attacker:IsPlayer() or not attacker.FireLuaBullets then return end
        local weapon = attacker:GetActiveWeapon()
        if IsValid(weapon) and weapon.UsePhysBullets then return end

        local routed = table.Copy(bullet)
        routed.HGEquipmentNativeRouted = true
        routed.Attacker = attacker
        routed.Inflictor = routed.Inflictor or (IsValid(source) and source or weapon)
        routed.Src = routed.Src or attacker:GetShootPos()
        routed.Dir = routed.Dir or attacker:GetAimVector()
        attacker:FireLuaBullets(routed)
        return false
    end)
end
