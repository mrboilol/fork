local enabled = {GetBool = function() return not hg.SubRosaEnabled or hg.SubRosaEnabled() end}

local IsValid = IsValid
local CurTime = CurTime
local FrameTime = FrameTime
local FrameNumber = FrameNumber
local ScrH = ScrH
local math_sqrt = math.sqrt
local math_sin = math.sin
local math_cos = math.cos
local math_atan2 = math.atan2
local math_exp = math.exp
local math_Clamp = math.Clamp
local K = include("homigrad/hud/cl_body_status_data.lua")
local DRAW = include("homigrad/hud/cl_body_status_draw.lua")
local polyCapsule, polyHalfCircle, polyRoundBox, drawLine = DRAW.Capsule, DRAW.HalfCircle, DRAW.RoundBox, DRAW.Line

















local worldPos = {}
local hitboxCenter = {}
local boneCache
local chestBone, chestBox, pelvisBox
local skullRadius, chestRadius, pelvisRadius = K.RADIUS.SKULL, K.RADIUS.CHEST, K.RADIUS.PELVIS
local eyesPos, eyesForward
local captureFrame, captureBody = -1, nil
local trackedBody

local poseX, poseY, poseZ = {}, {}, {}
local pointValid = {}
local smoothX, smoothY, smoothZ = {}, {}, {}
local smoothValid = {}
local smoothYaw = 0
local lastBody
local lastDrawTime = 0


local severity, broken, tissue, partial = {}, {}, {}, {}
local dislocated = {}
local arterial, missing = {}, {}
local organDamage = {
	brain = 0, brainFrontal = 0, brainParietal = 0, brainTemporal = 0, brainOccipital = 0,
	heart = 0, trachea = 0, lungsL = 0, lungsR = 0,
}
local bleedLevel, tourniquet, stress = {}, {}, {}
local splint = {}
local regionBleed, regionArterial = {}, {}
local nextMedicalUpdate = 0
local pulseHz = K.DEFAULT_PULSE / K.SECONDS_PER_MINUTE
local currentOrg, woundSource

local emitters = {}
local emitterCount = 0
local armorBoxes, armorBoxCount = {}, 0

local circles, circleOrder = {}, {}
local circleCount = 0
local coarse = {detailed = true}
local function getBodyEntity(ply)
	if not IsValid(ply) then return end

	local body = hg.GetCurrentCharacter and hg.GetCurrentCharacter(ply) or ply
	if IsValid(body) and body ~= ply then return body end
	if ply:GetNWBool("FakeGettingUp", false) and IsValid(ply.OldRagdoll) then return ply.OldRagdoll end
	if ply:Alive() then return ply end

	local deathRagdoll = ply:GetNWEntity("RagdollDeath")
	if IsValid(deathRagdoll) then return deathRagdoll end
end

local function readHitboxes(ent)
	local boxes = {}
	local set = ent:GetHitboxSet() or 0
	for index = 0, (ent:GetHitBoxCount(set) or 0) - 1 do
		local bone = ent:GetHitBoxBone(index, set)
		local mins, maxs = ent:GetHitBoxBounds(index, set)
		if bone and mins and maxs then
			local size = maxs - mins
			local extents = {math.abs(size.x), math.abs(size.y), math.abs(size.z)}
			table.sort(extents, function(a, b) return a > b end)
			local volume = extents[1] * extents[2] * extents[3]
			local existing = boxes[bone]
			if not existing or volume > existing.volume then
				boxes[bone] = {
					extents[1], extents[2], extents[3],
					volume = volume,
					center = (mins + maxs) * 0.5,
				}
			end
		end
	end

	return boxes
end

local function getBoneCache(ent)
	local model = ent:GetModel()
	local cache = ent.hgBodyStatusBones
	if cache and cache.model == model then return cache end

	cache = {model = model}
	for index = 1, K.BONE_COUNT do
		local id = -1
		for _, name in ipairs(K.BONE_CANDIDATES[index]) do
			local found = ent:LookupBone(name)
			if found then
				id = found
				break
			end
		end
		cache[index] = id
	end
	local eyes = ent:LookupAttachment("eyes")
	cache.eyes = eyes and eyes > 0 and eyes or -1
	cache.hitbox = readHitboxes(ent)
	ent.hgBodyStatusBones = cache

	return cache
end

local function resolveWoundRegion(bone)
	if not isstring(bone) then return end

	return K.TORSO_BONE_REGIONS[bone] or (hg.amputeetable and hg.amputeetable[bone])
end

local focus = {frame = -10}

local function lookupNamedBone(ent, cache, bone)
	if isnumber(bone) then return bone end
	if not isstring(bone) then return end

	cache.named = cache.named or {}
	local id = cache.named[bone]
	if id == nil then
		id = ent:LookupBone(bone) or false
		cache.named[bone] = id
	end

	return id or nil
end

local function addEmitter(ent, cache, wound, region, arterialWound)
	if not region or not isvector(wound[2]) then return end

	local id = lookupNamedBone(ent, cache, wound[4])
	local matrix = id and ent:GetBoneMatrix(id)
	if not matrix then return end

	emitterCount = emitterCount + 1
	local emitter = emitters[emitterCount]
	if not emitter then
		emitter = {}
		emitters[emitterCount] = emitter
	end
	emitter.world = LocalToWorld(wound[2], angle_zero, matrix:GetTranslation(), matrix:GetAngles())
	emitter.region, emitter.size, emitter.arterial = region, tonumber(wound[1]) or 0, arterialWound
	emitter.valid = false
end

local function captureWounds(ent, cache)
	emitterCount = 0
	if not IsValid(woundSource) or not istable(currentOrg) then return end

	local wounds, arterialWounds = woundSource.wounds, woundSource.arterialwounds
	if istable(wounds) then
		for index, wound in ipairs(wounds) do
			if (tonumber(wound[1]) or 0) > 0 then
				addEmitter(ent, cache, wound, resolveWoundRegion(wound[4]), false)
			end
		end
	end
	if not istable(arterialWounds) then return end

	for index, wound in ipairs(arterialWounds) do
		if (tonumber(wound[1]) or 0) > 0 then
			local region = K.ARTERY_REGIONS[wound[7]] or resolveWoundRegion(wound[4])
			addEmitter(ent, cache, wound, region, true)
		end
	end
end

local function captureBones(ent)
	local cache = getBoneCache(ent)
	for index = 1, K.BONE_COUNT do
		local id = cache[index]
		local matrix = id >= 0 and ent:GetBoneMatrix(id)
		worldPos[index] = matrix and matrix:GetTranslation() or false
	end

	for index = 1, K.BONE_COUNT do
		local id = cache[index]
		local box = id >= 0 and cache.hitbox[id]
		local matrix = box and ent:GetBoneMatrix(id)
		hitboxCenter[index] = matrix
			and LocalToWorld(box.center, angle_zero, matrix:GetTranslation(), matrix:GetAngles())
			or false
	end
	boneCache = cache

	eyesPos, eyesForward = nil, nil
	if cache.eyes > 0 then
		local attachment = ent:GetAttachment(cache.eyes)
		if attachment then eyesPos, eyesForward = attachment.Pos, attachment.Ang:Forward() end
	end

	captureWounds(ent, cache)
	captureFrame, captureBody = FrameNumber(), ent
end

hook.Add("PostDrawAppearance", "homigrad/body-status/capture-rendered-pose", function(ent)
	if ent ~= trackedBody or not IsValid(ent) then return end

	captureBones(ent)
end)

local frameRoot, frameUp, frameForward, frameSpineLength, yawCos, yawSin

local function buildFrame()
	local pelvis, neck = worldPos[K.BONE.PELVIS], worldPos[K.BONE.NECK] or worldPos[K.BONE.SPINE4]
	if not pelvis or not neck then return false end

	local up = neck - pelvis
	local spineLength = up:Length()
	if spineLength < K.CFG.MIN_SPINE_LENGTH or spineLength > K.CFG.MAX_SPINE_LENGTH then return false end
	up:Div(spineLength)

	local lThigh, rThigh = worldPos[K.BONE.L_THIGH], worldPos[K.BONE.R_THIGH]
	local lArm, rArm = worldPos[K.BONE.L_UPPERARM], worldPos[K.BONE.R_UPPERARM]
	local hipRight = lThigh and rThigh and rThigh - lThigh or lArm and rArm and rArm - lArm
	if not hipRight then return false end

	local hipUp = (worldPos[K.BONE.SPINE1] or neck) - pelvis
	if hipUp:Length() < K.MIN_AXIS_LENGTH then hipUp = Vector(up) end
	hipUp:Normalize()
	hipRight:Sub(hipUp * hipRight:Dot(hipUp))
	if hipRight:Length() < K.MIN_AXIS_LENGTH then return false end
	hipRight:Normalize()

	local hipForward = hipUp:Cross(hipRight)
	local headingX, headingY = hipRight.x + hipForward.y, hipRight.y - hipForward.x
	if headingX * headingX + headingY * headingY < K.MIN_AXIS_LENGTH * K.MIN_AXIS_LENGTH then return false end

	local torsoRight = lArm and rArm and rArm - lArm or Vector(hipRight)
	torsoRight:Sub(up * torsoRight:Dot(up))
	local forward = torsoRight:Length() < K.MIN_AXIS_LENGTH and hipForward or up:Cross(torsoRight:GetNormalized())

	frameRoot, frameUp, frameForward, frameSpineLength = pelvis, up, forward, spineLength

	return true, math.deg(math_atan2(headingX, -headingY))
end

local function projectRaw(pos)
	local scale = K.DISPLAY_SPINE / frameSpineLength
	local dx, dy = pos.x - frameRoot.x, pos.y - frameRoot.y

	return (dx * yawCos + dy * yawSin) * scale, (dy * yawCos - dx * yawSin) * scale, (pos.z - frameRoot.z) * scale
end

local function projectPoint(index, pos)
	if not pos then
		pointValid[index] = false
		return
	end

	poseX[index], poseY[index], poseZ[index] = projectRaw(pos)
	pointValid[index] = true
end

local function placeEmitter(emitter)
	local segment = K.REGION_SEGMENTS[emitter.region]
	if not segment or missing[emitter.region] then return end

	local a, b = segment[1], segment[2]
	if not smoothValid[a] or not smoothValid[b] or not pointValid[a] or not pointValid[b] then return end

	local wx, wy, wz = projectRaw(emitter.world)
	local ax, ay, az = poseX[a], poseY[a], poseZ[a]
	local abx, aby, abz = poseX[b] - ax, poseY[b] - ay, poseZ[b] - az
	local lengthSqr = abx * abx + aby * aby + abz * abz
	local along = (wx - ax) * abx + (wy - ay) * aby + (wz - az) * abz
	local t = lengthSqr > 0.001 and math_Clamp(along / lengthSqr, 0, 1) or 0

	local rx = wx - (ax + abx * t) + K.CFG.WOUND_CAMERA_BIAS
	local ry = wy - (ay + aby * t)
	local rz = wz - (az + abz * t)
	local radialLength = math_sqrt(rx * rx + ry * ry + rz * rz)
	if radialLength < 0.001 then rx, ry, rz, radialLength = 1, 0, 0, 1 end

	local surface = segment[3] * K.DISPLAY_SPINE / radialLength
	local sx, sy, sz = smoothX[a], smoothY[a], smoothZ[a]
	emitter.x = sx + (smoothX[b] - sx) * t + rx * surface
	emitter.y = sy + (smoothY[b] - sy) * t + ry * surface
	emitter.z = sz + (smoothZ[b] - sz) * t + rz * surface

	local planeLength = math_sqrt(ry * ry + rz * rz)
	if planeLength < 0.001 then
		emitter.dirX, emitter.dirZ = 0, -1
	else
		emitter.dirX, emitter.dirZ = ry / planeLength, rz / planeLength
	end
	emitter.valid = true
end

local function backOffset(pos)
	return pos and pos - frameForward * (K.CFG.SPINE_BACK_OFFSET * frameSpineLength)
end

local function insetPoint(index, side, center, inset)
	projectPoint(index, side and LerpVector(inset, side, center) or center)
end

local function boneBox(bone)
	local id = boneCache and boneCache[bone]

	return id and id >= 0 and boneCache.hitbox[id] or nil
end

local function limbRadius(bone, fallback, round)
	local box = boneBox(bone)
	if not box then return fallback end

	local size = round and (box[1] + box[2] + box[3]) / 6 or (box[2] + box[3]) * 0.25

	return size / frameSpineLength
end

local function projectTorsoShape(leftIndex, rightIndex, center, box, sideLeft, sideRight, inset)
	local left, right = sideLeft, sideRight
	if not box or not left or not right then
		insetPoint(leftIndex, left, center, inset)
		insetPoint(rightIndex, right, center, inset)
		return
	end

	local across = right - left
	across:Normalize()
	local halfSpan = math.max(box[1] - box[2], 0) * 0.5
	projectPoint(leftIndex, center - across * halfSpan)
	projectPoint(rightIndex, center + across * halfSpan)
end

local function findChestBox()
	for _, bone in ipairs(K.CHEST_BOX_BONES) do
		local box = boneBox(bone)
		if box then return bone, box end
	end
end

local function updateProportions()
	chestBone, chestBox = findChestBox()
	pelvisBox = boneBox(K.BONE.PELVIS)
	local headBox = boneBox(K.BONE.HEAD)
	skullRadius = headBox and (headBox[1] + headBox[2] + headBox[3]) / 6 / frameSpineLength or K.RADIUS.SKULL
	chestRadius = chestBox and chestBox[2] * 0.5 / frameSpineLength or K.RADIUS.CHEST
	pelvisRadius = pelvisBox and pelvisBox[2] * 0.5 / frameSpineLength or K.RADIUS.PELVIS
end

local function getHeadPoints(neck)
	local head = worldPos[K.BONE.HEAD]
	if not head then return end

	local headUp = head - neck
	if headUp:Length() > 0 then headUp:Normalize() end
	local face = eyesForward or frameForward
	local skull = head + headUp * (K.SKULL_LIFT * frameSpineLength)
	local jaw = worldPos[K.BONE.JAW] or skull + (face * K.CFG.JAW_FORWARD - headUp * K.CFG.JAW_DROP) * frameSpineLength

	return skull, jaw
end

local function updatePose(snap)
	local ok, targetYaw = buildFrame()
	if not ok then return false end

	if snap then
		smoothYaw = targetYaw
	else
		local blend = 1 - math_exp(-FrameTime() * K.CFG.YAW_SMOOTH_RATE)
		smoothYaw = math.NormalizeAngle(smoothYaw + math.AngleDifference(targetYaw, smoothYaw) * blend)
	end
	local yawRadians = math.rad(smoothYaw)
	yawCos, yawSin = math_cos(yawRadians), math_sin(yawRadians)

	local neck = worldPos[K.BONE.NECK] or worldPos[K.BONE.SPINE4]
	local upperChest = worldPos[K.BONE.SPINE4] or neck
	local midChest = worldPos[K.BONE.SPINE2] or LerpVector(0.5, frameRoot, neck)
	local chestCenter = LerpVector(0.5, upperChest, midChest)
	projectPoint(K.POINT.PELVIS, frameRoot)
	projectPoint(K.POINT.CHEST, chestCenter)
	projectPoint(K.POINT.NECK, neck)
	projectPoint(K.POINT.SPINE_TOP, backOffset(midChest))
	projectPoint(K.POINT.SPINE_MID, backOffset(LerpVector(0.5, midChest, frameRoot)))
	projectPoint(K.POINT.SPINE_LOW, backOffset(frameRoot))
	updateProportions()
	local chestShapeCenter = chestBone and hitboxCenter[chestBone] or chestCenter
	local pelvisShapeCenter = hitboxCenter[K.BONE.PELVIS] or frameRoot
	local lArm, rArm = worldPos[K.BONE.L_UPPERARM], worldPos[K.BONE.R_UPPERARM]
	local lThigh, rThigh = worldPos[K.BONE.L_THIGH], worldPos[K.BONE.R_THIGH]
	projectTorsoShape(K.POINT.CHEST_L, K.POINT.CHEST_R, chestShapeCenter, chestBox, lArm, rArm, K.CFG.CHEST_INSET)
	projectTorsoShape(K.POINT.PELVIS_L, K.POINT.PELVIS_R, pelvisShapeCenter, pelvisBox, lThigh, rThigh, K.CFG.PELVIS_INSET)

	local skull, jaw = getHeadPoints(neck)
	projectPoint(K.POINT.SKULL, skull or neck + frameUp * (K.SKULL_LIFT * 2 * frameSpineLength))
	projectPoint(K.POINT.JAW, jaw)

	for point, bone in pairs(K.LIMB_POINT_BONES) do
		projectPoint(point, worldPos[bone])
	end

	local lFoot, rFoot = worldPos[K.BONE.L_FOOT], worldPos[K.BONE.R_FOOT]
	local lToe, rToe = worldPos[K.BONE.L_TOE], worldPos[K.BONE.R_TOE]
	projectPoint(K.POINT.L_FOOT, lFoot and (lToe and LerpVector(0.5, lFoot, lToe) or lFoot))
	projectPoint(K.POINT.R_FOOT, rFoot and (rToe and LerpVector(0.5, rFoot, rToe) or rFoot))

	local blend = 1 - math_exp(-FrameTime() * K.CFG.POSE_SMOOTH_RATE)
	for index = 1, K.POINT_COUNT do
		if pointValid[index] then
			if snap or not smoothValid[index] then
				smoothX[index], smoothY[index], smoothZ[index] = poseX[index], poseY[index], poseZ[index]
			else
				smoothX[index] = smoothX[index] + (poseX[index] - smoothX[index]) * blend
				smoothY[index] = smoothY[index] + (poseY[index] - smoothY[index]) * blend
				smoothZ[index] = smoothZ[index] + (poseZ[index] - smoothZ[index]) * blend
			end
		end
		smoothValid[index] = pointValid[index]
	end

	for i = 1, emitterCount do
		placeEmitter(emitters[i])
	end

	return true
end

local function orgNumber(org, key)
	local value = org[key]

	return isnumber(value) and value or 0
end

local function combine(a, b)
	return 1 - (1 - math_Clamp(a, 0, 1)) * (1 - math_Clamp(b, 0, 1))
end

local function boneSeverity(value)
	return math_Clamp(value, 0, 1)
end

local function collectWounds(org, wounds, arterialWounds)
	for _, region in ipairs(K.REGIONS) do
		regionBleed[region] = 0
		regionArterial[region] = 0
	end

	if istable(wounds) then
		local rates = org.woundBleedRates
		for index, wound in ipairs(wounds) do
			local region = resolveWoundRegion(wound[4])
			local size = tonumber(wound[1]) or 0
			if region and size > 0 then
				local rate = istable(rates) and tonumber(rates[index])
					or tonumber(wound.visualBleedRate)
					or size * K.CFG.WOUND_SIZE_TO_RATE
				regionBleed[region] = regionBleed[region] + math.max(rate, 0)
			end
		end
	end

	if istable(arterialWounds) then
		local rates = org.arterialWoundBleedRates
		for index, wound in ipairs(arterialWounds) do
			local region = K.ARTERY_REGIONS[wound[7]] or resolveWoundRegion(wound[4])
			if region and (tonumber(wound[1]) or 0) > 0 then
				local rate = istable(rates) and tonumber(rates[index])
				local active = not rate or rate > K.CFG.ARTERIAL_ACTIVE_RATE
				local value = active and K.WEIGHT.ARTERIAL or K.WEIGHT.ARTERIAL_CONTROLLED
				regionArterial[region] = math.max(regionArterial[region], value)
			end
		end
	end

	for artery, region in pairs(K.ARTERY_REGIONS) do
		if orgNumber(org, artery) > 0 then
			regionArterial[region] = math.max(regionArterial[region], K.WEIGHT.ARTERIAL)
		end
	end

	for _, region in ipairs(K.REGIONS) do
		local venous = math_Clamp(regionBleed[region] / K.CFG.BLEED_RATE_CRITICAL, 0, 1)
		bleedLevel[region] = combine(venous, regionArterial[region])
		arterial[region] = regionArterial[region] > 0
	end
end

local function segmentValue(org, base, segment)
	local value = org[base .. "_" .. segment]
	if isnumber(value) then return value end

	return orgNumber(org, base)
end

local function segmentDislocated(org, base, segment)
	local flagged = org[base .. "_" .. segment .. "_disl"]
	if flagged ~= nil then return flagged == true end

	return segment == "up" and org[base .. "dislocation"] == true
end

local function updateLimbState(org, limb)
	local upperValue = segmentValue(org, limb.base, "up")
	local lowerValue = segmentValue(org, limb.base, "down")
	local upperSev, lowerSev = boneSeverity(upperValue), boneSeverity(lowerValue)
	local upperBroken, lowerBroken = upperValue >= 1, lowerValue >= 1
	local hasTourniquet = hg.HasTourniquetOnLimb and hg.HasTourniquetOnLimb(woundSource, limb.base) or false
	local upper, lower, hand = limb.upper, limb.lower, limb.hand

	severity[upper] = upperSev
	severity[lower] = lowerSev
	broken[upper], broken[lower] = upperBroken, lowerBroken
	tourniquet[upper], tourniquet[lower] = hasTourniquet, hasTourniquet
	missing[upper] = org[upper .. "amputated"] == true
	missing[lower] = missing[upper] or org[lower .. "amputated"] == true
	dislocated[limb.dislocKeys.up] = not missing[upper] and segmentDislocated(org, limb.base, "up")
	dislocated[limb.dislocKeys.down] = not missing[upper] and segmentDislocated(org, limb.base, "down")
	if not hand then return end

	severity[hand] = lowerSev * K.WEIGHT.HAND_BONE_SHARE
	broken[hand] = lowerBroken
	tourniquet[hand] = hasTourniquet
	missing[hand] = missing[lower] or org[hand .. "amputated"] == true
end

local function updateTorsoState(org)
	local headMissing = org.headamputated == true
	local jawDislocation = org.jawdislocation == true and K.WEIGHT.DISLOCATION or 0
	local skull, jaw = orgNumber(org, "skull"), orgNumber(org, "jaw")
	local ribs, pelvis = orgNumber(org, "chest"), orgNumber(org, "pelvis")
	local spine1, spine2, spine3 = orgNumber(org, "spine1"), orgNumber(org, "spine2"), orgNumber(org, "spine3")

	severity.skull = boneSeverity(skull)
	severity.jaw = combine(boneSeverity(jaw), jawDislocation)
	severity.neck = boneSeverity(spine3)
	severity.chest = boneSeverity(ribs)
	severity.spine2 = boneSeverity(spine2)
	severity.spine1 = boneSeverity(spine1)
	severity.pelvis = boneSeverity(pelvis)
	local jawDislocated = org.jawdislocation == true
	broken.skull, broken.jaw, broken.neck = skull >= 0.6, jaw >= 1 or jawDislocated, spine3 >= 1
	broken.chest, broken.pelvis = ribs >= 0.75, pelvis >= 1
	partial.skull, partial.jaw, partial.chest = skull >= 0.6 and skull < 1, jaw < 1 and jawDislocated, ribs >= 0.75 and ribs < 1
	broken.spine2, broken.spine1 = spine2 >= 1, spine1 >= 1
	missing.skull, missing.jaw = headMissing, headMissing
end

local function readWearable(ent, field, netKey)
	if not IsValid(ent) then return end

	local state = ent[field]
	if istable(state) and next(state) then return state end
	state = ent.GetNetVar and ent:GetNetVar(netKey)
	if istable(state) and next(state) then return state end
end

local function updateSplints(ply, body)
	local owner = body
	local bones = readWearable(body, "splints", "Splints")
	if not bones and body ~= ply then
		owner = ply
		bones = readWearable(ply, "splints", "Splints")
	end
	if not bones then return end

	for _, bone in ipairs(bones) do
		local region = resolveWoundRegion(hg.GetSplintDrawBone and hg.GetSplintDrawBone(owner, bone) or bone)
		if region then
			splint[region] = hg.GetSplintDurability and hg.GetSplintDurability(owner, bone) or 1
		end
	end
end

local function vitalDamage(org, key)
	local damage = orgNumber(org, key)

	return damage > K.ORGAN.SHOW_DAMAGE and damage or 0
end

local function lungDamage(org, key)
	local lung = org[key]
	if not istable(lung) then return 0 end

	local damage = tonumber(lung[1]) or 0
	local punctured = (tonumber(lung[2]) or 0) >= 1
	if punctured then return math.max(damage, K.ORGAN.PUNCTURE_DAMAGE) end

	return damage > K.ORGAN.LUNG_SHOW_DAMAGE and damage or 0
end

local function updateOrganState(org)
	organDamage.brainFrontal = vitalDamage(org, "brainFrontal")
	organDamage.brainParietal = vitalDamage(org, "brainParietal")
	organDamage.brainTemporal = vitalDamage(org, "brainTemporal")
	organDamage.brainOccipital = vitalDamage(org, "brainOccipital")
	organDamage.brain = math.max(vitalDamage(org, "brain"), organDamage.brainFrontal, organDamage.brainParietal,
		organDamage.brainTemporal, organDamage.brainOccipital)
	organDamage.heart = vitalDamage(org, "heart")
	organDamage.trachea = vitalDamage(org, "trachea")
	organDamage.lungsL = lungDamage(org, "lungsL")
	organDamage.lungsR = lungDamage(org, "lungsR")
end

local function clearMedicalState()
	for key in pairs(organDamage) do
		organDamage[key] = 0
	end
	for _, region in ipairs(K.REGIONS) do
		severity[region], bleedLevel[region] = 0, 0
		broken[region], arterial[region], missing[region], tourniquet[region] = false, false, false, false
		partial[region] = false
		splint[region] = nil
		tissue[region] = nil
		coarse[region] = 0
	end
	for _, limb in ipairs(K.LIMBS) do
		dislocated[limb.dislocKeys.up], dislocated[limb.dislocKeys.down] = false, false
	end
end

function coarse.Tier(region)
	local boneLoss = broken[region] and not partial[region] and K.COARSE.BROKEN_LOSS or (severity[region] or 0) * K.COARSE.BONE_LOSS

	return K.COARSE.Stage(combine(boneLoss, tissue[region] or 0))
end

function coarse.Update()
	for _, region in ipairs(K.REGIONS) do
		coarse[region] = coarse.Tier(region)
	end
	for _, limb in ipairs(K.LIMBS) do
		if limb.hand then coarse[limb.hand] = coarse[limb.lower] end
	end
end

local function updateMedicalState(ply, body)
	clearMedicalState()
	local localPly = LocalPlayer()
	coarse.detailed = not IsValid(localPly) or (hg.IsHudChipped and hg.IsHudChipped(localPly) or localPly:GetNWBool("hg_chipped"))

	local org = ply.new_organism or ply.organism
	if not istable(org) and IsValid(body) and body ~= ply then org = body.new_organism or body.organism end
	currentOrg = istable(org) and org or nil
	if not currentOrg then return end

	local source = ply:Alive() and ply or body
	collectWounds(org, source.wounds, source.arterialwounds)
	updateTorsoState(org)
	for _, limb in ipairs(K.LIMBS) do
		updateLimbState(org, limb)
	end
	updateSplints(ply, body)
	for region, limb in pairs(K.TISSUE_REGIONS) do
		local damage = combine(hg.SoftTissue.GetLimb(org, limb) / K.SHAPE.TISSUE_FULL, hg.SoftTissue.GetMuscle(org, limb))
		tissue[region] = damage > 0 and damage or nil
	end
	if not coarse.detailed then coarse.Update() end

	pulseHz = math_Clamp((tonumber(org.pulse) or K.DEFAULT_PULSE) / K.SECONDS_PER_MINUTE, 0.5, 3)
end

local function limbCanDislocate(base, segment)
	if not currentOrg then return false end

	return not segmentDislocated(currentOrg, base, segment) and segmentValue(currentOrg, base, segment) < 1
end

local function updateStress(ragdolled, snap)
	local dt = FrameTime()
	local blend = 1 - math_exp(-dt * K.STRESS.SMOOTH_RATE)
	for _, segment in ipairs(K.STRESS_SEGMENTS) do
		local child, parent = worldPos[segment.child], worldPos[segment.parent]
		local value = 0
		segment.speed = segment.speed or 0
		if ragdolled and not snap and child and parent and dt > 0 then
			local ox, oy, oz = child.x - parent.x, child.y - parent.y, child.z - parent.z
			if segment.valid then
				local dx, dy, dz = ox - segment.ox, oy - segment.oy, oz - segment.oz
				local speed = math_sqrt(dx * dx + dy * dy + dz * dz) / dt
				segment.speed = segment.speed + (speed - segment.speed) * blend
			end
			segment.ox, segment.oy, segment.oz, segment.valid = ox, oy, oz, true
			local pull = (segment.speed - K.STRESS.START_SPEED) / (K.STRESS.PULL_SPEED - K.STRESS.START_SPEED)
			value = limbCanDislocate(segment.base, segment.segment) and math_Clamp(pull, 0, 1) or 0
		else
			segment.valid, segment.speed = false, 0
		end
		for _, region in ipairs(segment.regions) do
			stress[region] = value
		end
	end
end

local function lerpColor(from, to, t)
	return from[1] + (to[1] - from[1]) * t, from[2] + (to[2] - from[2]) * t, from[3] + (to[3] - from[3]) * t
end

local displayGray = 0
local displayFade = 1

local function setDrawColor(red, green, blue, alpha)
	local luma = red * 0.299 + green * 0.587 + blue * 0.114
	surface.SetDrawColor(
		red + (luma - red) * displayGray,
		green + (luma - green) * displayGray,
		blue + (luma - blue) * displayGray,
		alpha * displayFade
	)
end

local function updateDisplayState(ply)
	if focus.active or not ply:Alive() then
		displayGray, displayFade = 0, 1
		return
	end

	local org = ply.organism or ply.new_organism
	local replicated = ply.new_organism
	local otrub = org and org.otrub or replicated and replicated.otrub or false
	local grayTarget = 0
	if org then
		local consciousness = tonumber(org.consciousness) or 1
		local consciousnessSeverity = math_Clamp((K.CFG.GRAY_CONSCIOUSNESS_START - consciousness) / (K.CFG.GRAY_CONSCIOUSNESS_START - K.CFG.OTRUB_CONSCIOUSNESS), 0, 1)
		local shockSeverity = math_Clamp(((tonumber(org.shock) or 0) - K.CFG.GRAY_SHOCK_START) / K.CFG.GRAY_SHOCK_RANGE, 0, 1)
		grayTarget = math.max(consciousnessSeverity, shockSeverity)
	end
	if otrub then grayTarget = 1 end

	local dt = FrameTime()
	displayGray = displayGray + (grayTarget - displayGray) * (1 - math_exp(-dt * K.CFG.GRAY_RATE))
	local fadeTarget = otrub and 0 or 1
	local fadeRate = otrub and K.CFG.FADE_OUT_RATE or K.CFG.FADE_IN_RATE
	displayFade = displayFade + (fadeTarget - displayFade) * (1 - math_exp(-dt * fadeRate))
end

local function queueShape(fromPoint, toPoint, region, radius, splitRegion, splitToward, limb)
	if not smoothValid[fromPoint] or not smoothValid[toPoint] or missing[region] then return end

	circleCount = circleCount + 1
	local shape = circles[circleCount]
	if not shape then
		shape = {}
		circles[circleCount] = shape
	end
	shape.ax, shape.az = smoothY[fromPoint], smoothZ[fromPoint]
	shape.bx, shape.bz = smoothY[toPoint], smoothZ[toPoint]
	shape.depth = (smoothX[fromPoint] + smoothX[toPoint]) * 0.5
	shape.radius, shape.region, shape.limb = radius, region, limb
	shape.splitRegion = splitToward and smoothValid[splitToward] and not missing[splitRegion] and splitRegion or nil
	if shape.splitRegion then shape.sx, shape.sz = smoothY[splitToward], smoothZ[splitToward] end
	circleOrder[circleCount] = circleCount
end

local function queueLimb(limb)
	local points, radii, bones = limb.points, limb.radii, limb.bones
	queueShape(points[1], points[2], limb.upper, limbRadius(bones[1], radii[1]), nil, nil, true)
	if missing[limb.upper] then return end

	queueShape(points[2], points[3], limb.lower, limbRadius(bones[2], radii[2]), nil, nil, true)
	if missing[limb.lower] then return end

	local endRadius = limbRadius(bones[3], radii[3], true)
	local foot = points[4]
	if foot then
		queueShape(foot, foot, limb.lower, endRadius)
		return
	end
	queueShape(points[3], points[3], limb.hand, endRadius)
end

local function queueBody()
	for i = 1, #circleOrder do
		circleOrder[i] = nil
	end
	circleCount = 0

	queueShape(K.POINT.PELVIS_L, K.POINT.PELVIS_R, "pelvis", pelvisRadius)
	queueShape(K.POINT.CHEST_L, K.POINT.CHEST_R, "chest", chestRadius)
	queueShape(K.POINT.NECK, K.POINT.NECK, "neck", K.RADIUS.NECK)
	queueShape(K.POINT.SPINE_TOP, K.POINT.SPINE_MID, "spine2", K.RADIUS.SPINE)
	queueShape(K.POINT.SPINE_MID, K.POINT.SPINE_LOW, "spine1", K.RADIUS.SPINE)
	queueShape(K.POINT.SKULL, K.POINT.SKULL, "skull", skullRadius, "jaw", K.POINT.NECK)
	for _, limb in ipairs(K.LIMBS) do
		queueLimb(limb)
	end
end

local function farthestFirst(a, b)
	return circles[a].depth < circles[b].depth
end

local strapPoly = {{x = 0, y = 0}, {x = 0, y = 0}, {x = 0, y = 0}, {x = 0, y = 0}}
local outlineWidth = K.SHAPE.OUTLINE_WIDTH

local function drawStrap(ax, ay, bx, by, r, t, red, green, blue, horizontal)
	local dx, dy = bx - ax, by - ay
	local length = math_sqrt(dx * dx + dy * dy)
	local ux, uy = 0, 1
	if length > 0.001 and not horizontal then ux, uy = dx / length, dy / length end
	local cx, cy = ax + dx * t, ay + dy * t
	local half = math.min(r * K.SHAPE.STRAP_THICKNESS, math.max(length * K.SHAPE.STRAP_MAX_SEGMENT_SHARE, r * 0.5)) * 0.5
	local px, py = -uy * r * 1.1, ux * r * 1.1
	local fx, fy = ux * half, uy * half

	strapPoly[1].x, strapPoly[1].y = cx - fx - px, cy - fy - py
	strapPoly[2].x, strapPoly[2].y = cx + fx - px, cy + fy - py
	strapPoly[3].x, strapPoly[3].y = cx + fx + px, cy + fy + py
	strapPoly[4].x, strapPoly[4].y = cx - fx + px, cy - fy + py
	setDrawColor(red, green, blue, 255)
	surface.DrawPoly(strapPoly)
end

local function drawSplintBox(ax, ay, bx, by, r, red, green, blue)
	local dx, dy = bx - ax, by - ay
	local length = math_sqrt(dx * dx + dy * dy)
	local ux, uy = 0, 1
	if length > 0.001 then ux, uy = dx / length, dy / length end
	local px, py = -uy * r * 1.1, ux * r * 1.1
	local fx, fy = dx * 0.45, dy * 0.45
	local cx, cy = ax + dx * 0.5, ay + dy * 0.5

	strapPoly[1].x, strapPoly[1].y = cx - fx - px, cy - fy - py
	strapPoly[2].x, strapPoly[2].y = cx + fx - px, cy + fy - py
	strapPoly[3].x, strapPoly[3].y = cx + fx + px, cy + fy + py
	strapPoly[4].x, strapPoly[4].y = cx - fx + px, cy - fy + py
	setDrawColor(red, green, blue, 255)
	surface.DrawPoly(strapPoly)
end

local function lerpColor(from, to, t)
	return from[1] + (to[1] - from[1]) * t, from[2] + (to[2] - from[2]) * t, from[3] + (to[3] - from[3]) * t
end

local centerX, centerY, pixelScale, targetZ = 0, 0, 1, 0
local rasterScale = 1

local function boneRod(region, inner)
	local fraction = K.BIG_BONE_REGIONS[region] and K.SHAPE.BONE_ROD_BIG or K.SHAPE.BONE_ROD

	return math.max(inner * fraction, 1)
end

local function splitAngle(shape, x, y)
	local towardX = centerX + shape.sx * pixelScale - x
	local towardY = centerY - (shape.sz - targetZ) * pixelScale - y

	return math_atan2(towardY, towardX)
end

local function flatStops(value)
	local stops = K.FLAT.STOPS
	value = math_Clamp(value, 0, 1)
	for index = 2, #stops do
		local high = stops[index]
		if value <= high[1] then
			local low = stops[index - 1]
			local t = (value - low[1]) / (high[1] - low[1])

			return low[2] + (high[2] - low[2]) * t, low[3] + (high[3] - low[3]) * t, low[4] + (high[4] - low[4]) * t
		end
	end
	local last = stops[#stops]

	return last[2], last[3], last[4]
end

local function setFlatFill(region)
	local red, green, blue
	local stage = not coarse.detailed and K.COARSE.STAGES[coarse[region] or 0]
	if stage then
		local tier = stage[2]
		red, green, blue = tier[1], tier[2], tier[3]
	elseif coarse.detailed then
		red, green, blue = flatStops(tissue[region] or 0)
	else
		red, green, blue = K.FLAT.HEALTHY[1], K.FLAT.HEALTHY[2], K.FLAT.HEALTHY[3]
	end

	setDrawColor(red, green, blue, 255 * K.FLAT.LAYER_ALPHA)
end

local function setBoneFill(region)
	if not partial[region] then
		local color = K.FLAT.BROKEN
		setDrawColor(color[1], color[2], color[3], 255)
		return
	end

	local red, green, blue = flatStops(severity[region] or 0)
	setDrawColor(red, green, blue, 255)
end

local function drawShapeExtras(shape, ax, ay, bx, by, r)
	local region = shape.region
	local durability = splint[region]
	if durability then
		local red, green, blue = lerpColor(K.COLOR.SPLINT_WORN, K.COLOR.SPLINT_NEW, math_Clamp(durability, 0, 1))
		drawSplintBox(ax, ay, bx, by, r, red, green, blue)
	end

	local limbTop = region == "larmup" or region == "rarmup" or region == "llegup" or region == "rlegup"
	if limbTop and tourniquet[region] then
		local color = K.COLOR.TOURNIQUET_STRAP
		drawStrap(ax, ay, bx, by, r, K.SHAPE.TOURNIQUET_STRAP_T, color[1], color[2], color[3])
	end
end

local wasAlive = true
local deathShakeEnd = 0

local function placeShape(shape)
	local ax = centerX + shape.ax * pixelScale
	local ay = centerY - (shape.az - targetZ) * pixelScale
	local bx = centerX + shape.bx * pixelScale
	local by = centerY - (shape.bz - targetZ) * pixelScale
	local depthScale = math_Clamp(1 + shape.depth * K.CFG.DEPTH_SCALE, K.CFG.DEPTH_SCALE_MIN, K.CFG.DEPTH_SCALE_MAX)
	local r = shape.radius * K.DISPLAY_SPINE * pixelScale * depthScale
	local shake = stress[shape.region] or 0
	if shake > K.STRESS.VISIBLE and (wasAlive or CurTime() < deathShakeEnd) then
		local amount = shake * shake * K.STRESS.SHAKE_PIXELS / rasterScale
		local jx, jy = math.Rand(-amount, amount), math.Rand(-amount, amount)
		ax, ay, bx, by = ax + jx, ay + jy, bx + jx, by + jy
	end

	shape.px, shape.py, shape.qx, shape.qy, shape.pr = ax, ay, bx, by, r
end

local function drawSplitFill(shape, x, y, r)
	local angle = splitAngle(shape, x, y)
	setFlatFill(shape.region)
	polyHalfCircle(x, y, r, angle + math.pi * 0.5)
	setFlatFill(shape.splitRegion)
	polyHalfCircle(x, y, r, angle - math.pi * 0.5)
end

local function drawSplitBones(shape, x, y, r)
	local angle = splitAngle(shape, x, y)
	if broken[shape.region] then
		setBoneFill(shape.region)
		polyHalfCircle(x, y, boneRod(shape.region, r), angle + math.pi * 0.5)
	end
	if broken[shape.splitRegion] then
		setBoneFill(shape.splitRegion)
		polyHalfCircle(x, y, boneRod(shape.splitRegion, r), angle - math.pi * 0.5)
	end
end

local function shapeExtend(shape, r)
	return shape.limb and r * K.FLAT.LIMB_EXTEND or r
end

local function shapeRound(shape)
	return shape.region == "skull" and 1 or K.FLAT.CORNER
end

local function drawShapeFill(shape)
	placeShape(shape)
	local ax, ay, bx, by, r = shape.px, shape.py, shape.qx, shape.qy, shape.pr
	if shape.splitRegion then
		drawSplitFill(shape, ax, ay, r)
		return
	end

	setFlatFill(shape.region)
	polyRoundBox(ax, ay, bx, by, r, shapeExtend(shape, r), r * shapeRound(shape))
end

local function drawShapeDetail(shape)
	local ax, ay, bx, by, r = shape.px, shape.py, shape.qx, shape.qy, shape.pr
	if coarse.detailed then
		if shape.splitRegion then
			drawSplitBones(shape, ax, ay, r)
		elseif broken[shape.region] then
			local rod = boneRod(shape.region, r)
			setBoneFill(shape.region)
			polyRoundBox(ax, ay, bx, by, rod, shape.limb and shapeExtend(shape, r) or rod, rod * shapeRound(shape))
		end
	end

	drawShapeExtras(shape, ax, ay, bx, by, r)
end

local function drawShapeBleed(shape)
	local region, split = shape.region, shape.splitRegion
	local ax, ay, bx, by = shape.px, shape.py, shape.qx, shape.qy
	local r = shape.pr + 1
	local color = K.FLAT.BLEED_OUTLINE
	if split then
		local angle = splitAngle(shape, ax, ay)
		for side = 1, 2 do
			local part = side == 1 and region or split
			local alpha = not tourniquet[part] and DRAW.BleedOutlineAlpha(bleedLevel[part], arterial[part], pulseHz) or 0
			if alpha > 0 then
				setDrawColor(color[1], color[2], color[3], 255 * alpha)
				polyHalfCircle(ax, ay, r, angle + (side == 1 and 0.5 or -0.5) * math.pi)
			end
		end
		return
	end

	local alpha = not tourniquet[region] and DRAW.BleedOutlineAlpha(bleedLevel[region], arterial[region], pulseHz) or 0
	if alpha <= 0 then return end

	setDrawColor(color[1], color[2], color[3], 255 * alpha)
	polyRoundBox(ax, ay, bx, by, r, shapeExtend(shape, shape.pr) + 1, shape.pr * shapeRound(shape) + 1)
end

local function drawCircles()
	table.sort(circleOrder, farthestFirst)
	DRAW.StencilMarkBody()
	DRAW.LayerBlend()
	for i = 1, circleCount do
		drawShapeFill(circles[circleOrder[i]])
	end
	DRAW.StencilOutsideBody()
	DRAW.OverBlend()
	for i = circleCount, 1, -1 do
		drawShapeBleed(circles[circleOrder[i]])
	end
	render.SetStencilEnable(false)
	for i = 1, circleCount do
		drawShapeDetail(circles[circleOrder[i]])
	end
end

local function drawDislocations()
	local radius = K.RADIUS.JOINT * K.DISPLAY_SPINE * pixelScale
	local color = K.COLOR.DISLOCATION
	setDrawColor(color[1], color[2], color[3], 255)
	for _, limb in ipairs(K.LIMBS) do
		for segment, point in pairs(limb.joints) do
			if dislocated[limb.dislocKeys[segment]] and smoothValid[point] then
				local x = centerX + smoothY[point] * pixelScale
				local y = centerY - (smoothZ[point] - targetZ) * pixelScale
				polyRoundBox(x, y, x, y, radius, radius, radius * K.FLAT.CORNER)
			end
		end
	end
end

local function pointScreen(point)
	return centerX + smoothY[point] * pixelScale, centerY - (smoothZ[point] - targetZ) * pixelScale
end

local arcQuad = {{x = 0, y = 0}, {x = 0, y = 0}, {x = 0, y = 0}, {x = 0, y = 0}}

local function drawHealthArc(x, y, outer, inner, fraction)
	local segments = math.max(math.ceil(K.ORGAN.ARC_SEGMENTS * fraction), 1)
	local span = fraction * math.pi * 2
	for i = 0, segments - 1 do
		local a1 = -math.pi * 0.5 + span * i / segments
		local a2 = -math.pi * 0.5 + span * (i + 1) / segments
		local c1, s1, c2, s2 = math_cos(a1), math_sin(a1), math_cos(a2), math_sin(a2)
		arcQuad[1].x, arcQuad[1].y = x + c1 * outer, y + s1 * outer
		arcQuad[2].x, arcQuad[2].y = x + c2 * outer, y + s2 * outer
		arcQuad[3].x, arcQuad[3].y = x + c2 * inner, y + s2 * inner
		arcQuad[4].x, arcQuad[4].y = x + c1 * inner, y + s1 * inner
		surface.DrawPoly(arcQuad)
	end
end

local function drawOrgan(ax, ay, bx, by, radius, color, damage)
	damage = math_Clamp(damage or 0, 0, 1)
	local ring = math.max(outlineWidth * K.ORGAN.ARC_WIDTH, 2)
	setDrawColor(K.COLOR.OUTLINE[1], K.COLOR.OUTLINE[2], K.COLOR.OUTLINE[3], K.OUTLINE_ALPHA)
	polyCapsule(ax, ay, bx, by, radius + ring)
	setDrawColor(color[1], color[2], color[3], 255)
	polyCapsule(ax, ay, bx, by, radius)
	if damage >= 0.995 then return end

	local red, green, blue
	if damage < 0.5 then
		red, green, blue = lerpColor(K.COLOR.ORGAN_RING_HEALTHY, K.COLOR.ORGAN_RING_HURT, damage * 2)
	else
		red, green, blue = lerpColor(K.COLOR.ORGAN_RING_HURT, K.COLOR.ORGAN_RING_CRITICAL, (damage - 0.5) * 2)
	end
	setDrawColor(red, green, blue, 255)
	drawHealthArc(ax, ay, radius + ring, radius, 1 - damage)
end

local callouts, calloutCount = {}, 0

local function addCallout(ax, ay, kind, key, color)
	calloutCount = calloutCount + 1
	local entry = callouts[calloutCount]
	if not entry then
		entry = {}
		callouts[calloutCount] = entry
	end
	entry.ax, entry.ay, entry.kind, entry.key, entry.color = ax, ay, kind, key, color
	entry.y = ay
end

local function calloutByY(a, b)
	return a.ay < b.ay
end

local function drawCallout(entry, x, radius)
	local lineColor = K.COLOR.ORGAN_LINE
	local width = math.max(outlineWidth, 1)
	setDrawColor(K.COLOR.OUTLINE[1], K.COLOR.OUTLINE[2], K.COLOR.OUTLINE[3], K.OUTLINE_ALPHA)
	drawLine(entry.ax, entry.ay, x, entry.y, width * 2.5)
	setDrawColor(lineColor[1], lineColor[2], lineColor[3], K.OUTLINE_ALPHA)
	drawLine(entry.ax, entry.ay, x, entry.y, width)

	if entry.kind == "brain" then
		local big = radius * K.ORGAN.CALLOUT_BRAIN_SCALE
		local y = entry.y
		drawOrgan(x, y, x, y, big, K.COLOR.ORGAN_BRAIN, organDamage.brain)

		local lobeRadius = big * K.ORGAN.LOBE_RADIUS / K.ORGAN.BRAIN_RADIUS
		local offsetX, offsetY = big * K.ORGAN.LOBE_OFFSET_X / K.ORGAN.BRAIN_RADIUS, big * K.ORGAN.LOBE_OFFSET_Y / K.ORGAN.BRAIN_RADIUS
		if organDamage.brainFrontal > 0 then
			drawOrgan(x, y - offsetY, x, y - offsetY, lobeRadius, K.COLOR.LOBE_FRONTAL, organDamage.brainFrontal)
		end
		if organDamage.brainParietal > 0 then
			drawOrgan(x, y, x, y, lobeRadius, K.COLOR.LOBE_PARIETAL, organDamage.brainParietal)
		end
		if organDamage.brainOccipital > 0 then
			drawOrgan(x, y + offsetY, x, y + offsetY, lobeRadius, K.COLOR.LOBE_OCCIPITAL, organDamage.brainOccipital)
		end
		if organDamage.brainTemporal > 0 then
			drawOrgan(x - offsetX, y, x - offsetX, y, lobeRadius, K.COLOR.LOBE_TEMPORAL, organDamage.brainTemporal)
			drawOrgan(x + offsetX, y, x + offsetX, y, lobeRadius, K.COLOR.LOBE_TEMPORAL, organDamage.brainTemporal)
		end
		return
	end

	drawOrgan(x, entry.y, x, entry.y, radius, entry.color, organDamage[entry.key])
end

local function drawOrgans()
	calloutCount = 0
	local unit = K.DISPLAY_SPINE * pixelScale

	if organDamage.brain > 0 and not missing.skull and smoothValid[K.POINT.SKULL] then
		local x, y = pointScreen(K.POINT.SKULL)
		addCallout(x, y, "brain")
	end

	if organDamage.trachea > 0 and not missing.neck and smoothValid[K.POINT.NECK] and smoothValid[K.POINT.CHEST] then
		local ax, ay = pointScreen(K.POINT.NECK)
		local cx, cy = pointScreen(K.POINT.CHEST)
		addCallout(ax + (cx - ax) * K.ORGAN.TRACHEA_DROP * 0.5, ay + (cy - ay) * K.ORGAN.TRACHEA_DROP * 0.5, "organ", "trachea", K.COLOR.ORGAN_TRACHEA)
	end

	if not missing.chest and smoothValid[K.POINT.CHEST] then
		local x, y = pointScreen(K.POINT.CHEST)
		local chestUnit = chestRadius * unit
		local side = 1
		if smoothValid[K.POINT.CHEST_L] and smoothValid[K.POINT.CHEST_R] and smoothY[K.POINT.CHEST_L] > smoothY[K.POINT.CHEST_R] then
			side = -1
		end

		local spread = chestUnit * K.ORGAN.LUNG_SPREAD * side
		local rise = chestUnit * K.ORGAN.LUNG_RISE
		if organDamage.lungsL > 0 then
			addCallout(x - spread, y - rise, "organ", "lungsL", K.COLOR.ORGAN_LUNG)
		end
		if organDamage.lungsR > 0 then
			addCallout(x + spread, y - rise, "organ", "lungsR", K.COLOR.ORGAN_LUNG)
		end
		if organDamage.heart > 0 then
			addCallout(x - spread * 0.3, y + chestUnit * K.ORGAN.HEART_DROP, "organ", "heart", K.COLOR.ORGAN_HEART)
		end
	end

	if calloutCount == 0 then return end

	for i = calloutCount + 1, #callouts do
		callouts[i] = nil
	end
	table.sort(callouts, calloutByY)

	local size = ScrH() * K.CFG.PANEL_SIZE_FRACTION
	local radius = size * K.ORGAN.CALLOUT_RADIUS
	local column = centerX - size * K.ORGAN.CALLOUT_COLUMN
	local previous
	for i = 1, calloutCount do
		local entry = callouts[i]
		local own = entry.kind == "brain" and radius * K.ORGAN.CALLOUT_BRAIN_SCALE or radius
		if previous then
			local minY = previous.y + previous.own + own + radius * K.ORGAN.CALLOUT_GAP
			if entry.y < minY then entry.y = minY end
		end
		entry.own = own
		previous = entry
	end

	for i = 1, calloutCount do
		local entry = callouts[i]
		drawCallout(entry, column, radius)
	end
end

local function armorWear(ply, body, slot)
	local armors = body:GetNetVar("Armor") or ply:GetNetVar("Armor")
	local armor = istable(armors) and (isstring(slot) and armors[slot] or nil)
	if not isstring(armor) then return 0 end

	local wear = body ~= ply and body:GetNWFloat("ArmorWear" .. armor, -1) or -1
	if wear < 0 then wear = ply:GetNWFloat("ArmorWear" .. armor, 0) end

	return math_Clamp(wear, 0, 1)
end

local function collectArmorBoxes(ply, body)
	armorBoxCount = 0
	if not IsValid(body) or not hg.organism.GetHitBoxOrgans or not hg.organism.ShootMatrix then return end

	local organs = hg.organism.GetHitBoxOrgans(body:GetModel(), body)
	local boxes = hg.organism.ShootMatrix(body, organs)
	if not boxes then return end

	for _, box in ipairs(boxes) do
		local organ = box[8] or box[6] and organs[box[6]] and organs[box[6]][box[7]]
		if organ and organ[7] and not organ[10] then
			armorBoxCount = armorBoxCount + 1
			local entry = armorBoxes[armorBoxCount]
			if not entry then
				entry = {}
				armorBoxes[armorBoxCount] = entry
			end
			entry.bone, entry.pos, entry.ang, entry.size = box[6], organ[3], organ[4], organ[5]
			local wearer = body:IsRagdoll() and IsValid(hg.RagdollOwner(body)) and hg.RagdollOwner(body) or body
			entry.wear = organ[7] == true and hg.GetZCityArmorBoxWear and hg.GetZCityArmorBoxWear(wearer, organ) or armorWear(ply, body, organ[7])
		end
	end
end

local function armorColor(wear)
	if wear <= 0.5 then return lerpColor(K.COLOR.ARMOR_GOOD, K.COLOR.ARMOR_DAMAGED, wear * 2) end

	return lerpColor(K.COLOR.ARMOR_DAMAGED, K.COLOR.ARMOR_RUINED, (wear - 0.5) * 2)
end

local armorPoints, armorHull = {}, {}
local armorPoly, armorPolyPool = {}, {}
local armorCorner = Vector()
for i = 1, #K.ARMOR_SIGNS do
	armorPoints[i] = {x = 0, y = 0}
	armorPolyPool[i] = {x = 0, y = 0}
end

local function cross2(o, a, b)
	return (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
end

local function hullPointOrder(a, b)
	if a.x ~= b.x then return a.x < b.x end
	return a.y < b.y
end

local function buildHull()
	table.sort(armorPoints, hullPointOrder)

	local n = 0
	for i = 1, #armorPoints do
		while n >= 2 and cross2(armorHull[n - 1], armorHull[n], armorPoints[i]) <= 0 do
			n = n - 1
		end
		n = n + 1
		armorHull[n] = armorPoints[i]
	end
	local lower = n + 1
	for i = #armorPoints - 1, 1, -1 do
		while n >= lower and cross2(armorHull[n - 1], armorHull[n], armorPoints[i]) <= 0 do
			n = n - 1
		end
		n = n + 1
		armorHull[n] = armorPoints[i]
	end

	return n - 1
end

local function smoothDelta(x, y, z)
	local best, bestDistance
	for index = 1, K.POINT_COUNT do
		if pointValid[index] and smoothValid[index] then
			local dx, dy, dz = poseX[index] - x, poseY[index] - y, poseZ[index] - z
			local distance = dx * dx + dy * dy + dz * dz
			if not bestDistance or distance < bestDistance then best, bestDistance = index, distance end
		end
	end
	if not best then return 0, 0 end

	return smoothY[best] - poseY[best], smoothZ[best] - poseZ[best]
end

local function drawArmor()
	local body = captureBody
	if armorBoxCount == 0 or not IsValid(body) or not boneCache then return end

	for index = 1, armorBoxCount do
		local box = armorBoxes[index]
		local id = lookupNamedBone(body, boneCache, box.bone)
		local matrix = id and body:GetBoneMatrix(id)
		if matrix then
			local pos, ang = LocalToWorld(box.pos, box.ang, matrix:GetTranslation(), matrix:GetAngles())
			local deltaY, deltaZ = smoothDelta(projectRaw(pos))
			local size = box.size
			for corner = 1, #K.ARMOR_SIGNS do
				local sign = K.ARMOR_SIGNS[corner]
				armorCorner:SetUnpacked(size.x * sign[1], size.y * sign[2], size.z * sign[3])
				local world = LocalToWorld(armorCorner, angle_zero, pos, ang)
				local _, py, pz = projectRaw(world)
				local point = armorPoints[corner]
				point.x, point.y = centerX + (py + deltaY) * pixelScale, centerY - (pz + deltaZ - targetZ) * pixelScale
			end

			local count = buildHull()
			if count >= 3 then
				local red, green, blue = armorColor(box.wear or 0)
				setDrawColor(red, green, blue, K.COLOR.ARMOR_FILL_ALPHA)
				for i = 1, count do
					local vertex, hull = armorPolyPool[i], armorHull[count - i + 1]
					vertex.x, vertex.y = hull.x, hull.y
					armorPoly[i] = vertex
				end
				for i = count + 1, #armorPoly do
					armorPoly[i] = nil
				end
				surface.DrawPoly(armorPoly)
				setDrawColor(red, green, blue, K.COLOR.ARMOR_LINE_ALPHA)
				for i = 1, count do
					local a, b = armorHull[i], armorHull[i % count + 1]
					drawLine(a.x, a.y, b.x, b.y, outlineWidth)
				end
			end
		end
	end
end

local pixelTarget, pixelMaterial

local function renderFigure()
	local hudScale = hg.HudEdit and hg.HudEdit.Scale("subrosa") or 1
	local tpHud = not focus.active and hg.BodyStatusTP
	local sx, sy
	if tpHud then sx, sy = tpHud.ShoulderAnchor(getBodyEntity(LocalPlayer())) end
	local size = ScrH() * K.CFG.PANEL_SIZE_FRACTION * (focus.active and focus.scale or hudScale) * (sx and tpHud.SHOULDER_SCALE or 1)
	pixelScale = size / (K.CFG.FIGURE_EXTENT * K.DISPLAY_SPINE)
	outlineWidth = math.max(K.SHAPE.OUTLINE_WIDTH * ScrH() / K.REFERENCE_SCREEN_HEIGHT, 1)
	centerX = focus.active and focus.x or ScrH() * K.CFG.PANEL_MARGIN_FRACTION + size * 0.5
	centerY = focus.active and focus.y or ScrH() * 0.5
	if not focus.active and hg.MoodlesEnabled and not hg.MoodlesEnabled() then
		local face = hg.SimpleHealth and hg.SimpleHealth.Config.face
		local faceScale = hg.HudEdit and hg.HudEdit.Scale("face") or 1
		local faceSize = ScrH() * (face and face.size or 0.075) * faceScale
		local margin = ScrH() * (face and face.y or 0.012)
		centerX = ScrW() * 0.5
		centerY = ScrH() - margin * 2 - faceSize - size * 0.5
	end
	targetZ = K.CFG.TARGET_HEIGHT * K.DISPLAY_SPINE

	if sx then
		centerX = math.Clamp(sx, size * 0.5, ScrW() - size * 0.5)
		centerY = math.Clamp(sy - size * 0.5, size * 0.5, ScrH() - size * 0.5)
	elseif not focus.active and hg.HudEdit then
		local ox, oy = hg.HudEdit.Offset("subrosa")
		centerX = math.Clamp(centerX + ox, size * 0.25, ScrW() - size * 0.25)
		centerY = math.Clamp(centerY + oy, size * 0.5, ScrH() - size * 0.5)
		hg.HudEdit.Rect("subrosa", centerX - size * 0.5, centerY - size * 0.5, size, size)
	end

	if focus.active and focus.shake > 0 then
		local now = CurTime()
		local amount = focus.shake * ScrH() * K.CFG.PAIN_SHAKE_FRACTION
		centerX = centerX + (math_sin(now * 13.1) + math_sin(now * 7.7)) * 0.5 * amount
		centerY = centerY + (math_sin(now * 11.3 + 1.7) + math_sin(now * 5.9)) * 0.5 * amount
	end

	local rtSize = K.FLAT.RT_SIZE
	if not pixelTarget then
		pixelTarget = GetRenderTargetEx("hg_bodystatus_pixel_stencil", rtSize, rtSize, RT_SIZE_LITERAL, MATERIAL_RT_DEPTH_SHARED, 1 + 4 + 8 + 256 + 512, 0, IMAGE_FORMAT_RGBA8888)
		pixelMaterial = CreateMaterial("hg_bodystatus_pixel_stencil", "UnlitGeneric", {
			["$basetexture"] = pixelTarget:GetName(),
			["$translucent"] = "1",
			["$vertexalpha"] = "1",
			["$vertexcolor"] = "1",
		})
	end

	local span = size * K.FLAT.REGION
	local pixel = math.max(math.floor(K.FLAT.PIXEL * ScrH() / K.REFERENCE_SCREEN_HEIGHT + 0.5), 1)
	pixel = pixel * math.ceil(span / (rtSize * pixel))
	local cells = math.min(math.ceil(span / pixel), rtSize)
	local originX = math.floor((centerX - cells * pixel * 0.5) / pixel) * pixel
	local originY = math.floor((centerY - cells * pixel * 0.5) / pixel) * pixel
	local screenX, screenY, screenScale = centerX, centerY, pixelScale
	centerX, centerY = (screenX - originX) / pixel, (screenY - originY) / pixel
	pixelScale, rasterScale = screenScale / pixel, pixel

	local alphaMul, fade = surface.GetAlphaMultiplier(), displayFade
	render.PushRenderTarget(pixelTarget)
	render.OverrideAlphaWriteEnable(true, true)
	render.Clear(0, 0, 0, 0, true, true)
	cam.Start2D()
	surface.SetAlphaMultiplier(1)
	displayFade = 1
	draw.NoTexture()
	queueBody()
	local ok, err = pcall(drawCircles)
	if ok and not focus.active then ok, err = pcall(drawDislocations) end
	render.OverrideBlend(false)
	render.SetStencilEnable(false)
	displayFade = fade
	surface.SetAlphaMultiplier(alphaMul)
	cam.End2D()
	render.OverrideAlphaWriteEnable(false)
	render.PopRenderTarget()
	centerX, centerY, pixelScale, rasterScale = screenX, screenY, screenScale, 1
	if not ok then error(err, 0) end

	local uv, bias = cells / rtSize, 0.25 / (rtSize * pixel)
	DRAW.DrawLayered(pixelMaterial, originX, originY, cells * pixel, cells * pixel, bias, bias, uv + bias, uv + bias, displayFade * K.FLAT.ALPHA)
end

local idleProxy

local function getIdleProxy(model)
	if not isstring(model) or model == "" then return end

	if not IsValid(idleProxy) or idleProxy:GetModel() ~= model then
		if IsValid(idleProxy) then idleProxy:Remove() end
		idleProxy = ClientsideModel(model, RENDERGROUP_OTHER)
		if not IsValid(idleProxy) then return end
		idleProxy:SetNoDraw(true)
		idleProxy:SetPos(vector_origin)
		idleProxy:SetAngles(angle_zero)
		local sequence = idleProxy:LookupSequence("idle_all_01")
		if not sequence or sequence < 0 then sequence = idleProxy:LookupSequence("idle_all") end
		if not sequence or sequence < 0 then sequence = idleProxy:SelectWeightedSequence(ACT_HL2MP_IDLE) end
		if not sequence or sequence < 0 then sequence = 0 end
		idleProxy:ResetSequence(sequence)
		idleProxy:SetCycle(0)
		idleProxy:SetPlaybackRate(0)
	end
	idleProxy:SetupBones()

	return idleProxy
end

local function drawBodyStatus(subject)
	if not enabled:GetBool() then
		trackedBody = nil
		return
	end

	local ply = subject or LocalPlayer()
	local body = getBodyEntity(ply)
	local idle = focus.active or (hg.BodyStatusTP and hg.BodyStatusTP.IdleOn())
	trackedBody = not idle and body or nil
	if not IsValid(body) or body:IsDormant() then return end
	woundSource = ply:Alive() and ply or body

	local now = CurTime()
	local snap = body ~= lastBody or now - lastDrawTime > K.CFG.SNAP_AFTER_HIDDEN
	if snap then smoothValid[K.POINT.PELVIS] = false end
	if idle then
		local proxy = getIdleProxy(body:GetModel())
		if not proxy then return end
		captureBones(proxy)
	elseif captureBody ~= body or captureFrame ~= FrameNumber() then
		captureBones(body)
	end
	if updatePose(snap) then lastBody = body end
	lastDrawTime = now
	if not smoothValid[K.POINT.PELVIS] then return end

	if snap or now >= nextMedicalUpdate then
		updateMedicalState(ply, body)
		collectArmorBoxes(ply, body)
		nextMedicalUpdate = now + K.CFG.MEDICAL_UPDATE_INTERVAL
	end
	updateStress(not focus.active and body ~= ply and body:IsRagdoll(), snap)

	updateDisplayState(ply)
	if displayFade < 0.01 then return end

	renderFigure()
end

hg.BodyStatus = hg.BodyStatus or {}

function hg.BodyStatus.ReadBleeding(ply, body, outLevel, outArterial)
	for _, region in ipairs(K.REGIONS) do
		outLevel[region], outArterial[region] = 0, false
	end

	local org = ply.new_organism or ply.organism
	if not istable(org) and IsValid(body) and body ~= ply then org = body.new_organism or body.organism end
	if not istable(org) then return K.DEFAULT_PULSE / K.SECONDS_PER_MINUTE end

	local source = ply:Alive() and ply or body
	collectWounds(org, source.wounds, source.arterialwounds)
	for _, region in ipairs(K.REGIONS) do
		outLevel[region], outArterial[region] = bleedLevel[region], arterial[region]
	end

	return math_Clamp((tonumber(org.pulse) or K.DEFAULT_PULSE) / K.SECONDS_PER_MINUTE, 0.5, 3)
end

function hg.BodyStatus.DrawOther(subject, x, y, scale, alpha)
	if IsValid(subject) and subject:IsRagdoll() and hg.RagdollOwner then subject = hg.RagdollOwner(subject) or subject end
	if not IsValid(subject) or not subject:IsPlayer() then return end

	local org = subject.new_organism or subject.organism
	focus.active = true
	focus.x, focus.y, focus.scale = x, y, scale or 1
	focus.shake = math_Clamp((istable(org) and tonumber(org.pain) or 0) / K.CFG.PAIN_SHAKE_FULL, 0, 1)
	focus.frame = FrameNumber()
	surface.SetAlphaMultiplier(alpha or 1)
	local ok, err = pcall(drawBodyStatus, subject)
	surface.SetAlphaMultiplier(1)
	focus.active = false
	if not ok then ErrorNoHalt(err, "\n") end
end

hook.Add("HUDPaint", "homigrad/body-status/draw", function()
	if not enabled.GetBool() or hg.SimpleSubRosaEnabled and hg.SimpleSubRosaEnabled() then
		trackedBody = nil
		return
	end
	if FrameNumber() - focus.frame <= 2 then return end
	local alive = LocalPlayer():Alive()
	if wasAlive and not alive then deathShakeEnd = CurTime() + 0.6 end
	wasAlive = alive
	if not alive then return end

	local alpha = hg.DeathHUDAlpha and hg.DeathHUDAlpha() or 1
	if alpha <= 0 then return end

	surface.SetAlphaMultiplier(alpha)
	local ok, err = pcall(drawBodyStatus)
	surface.SetAlphaMultiplier(1)
	if not ok then ErrorNoHalt(err, "\n") end
end)
