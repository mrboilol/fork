local K = include("homigrad/hud/cl_body_status_data.lua")
local DRAW = include("homigrad/hud/cl_body_status_draw.lua")

local IsValid = IsValid
local CurTime = CurTime
local FrameTime = FrameTime
local FrameNumber = FrameNumber
local ScrH = ScrH
local math_Clamp = math.Clamp
local math_exp = math.exp
local math_max = math.max

local cvar = CreateClientConVar("hg_simplesubrosa", "1", true, false, "1 - sub rosa shows your real pose as flat layered body parts tinted by damage instead of circles", 0, 1)

function hg.SimpleSubRosaEnabled()
	return cvar:GetBool() and (not hg.SubRosaEnabled or hg.SubRosaEnabled())
end

local CFG = {
	WIDTH_FRACTION = 0.3,
	HEIGHT_FRACTION = 0.3,
	FIT_PAD = 0.35,
	REFERENCE_HALF = 44,
	COLLAPSED_SCALE = 0.05,
	STRETCH_FACTOR = 4,
	STRETCH_SLACK = 12,
	FIT_SMOOTH_RATE = 6,
	DISLOCATION = 0.85,
	TISSUE_BLACK = 0.95,
	QUANT = 20,
	JAW_PLANE_LIFT = 0.35,
	JAW_PLANE_TILT = 0.5,
	STALE_CAPTURE = 2,
	CAMERA_DISTANCE = 500,
	RT_SIZE = 512,
	SHOULDER_SCALE = 0.6,
	SHOULDER_SMOOTH_RATE = 10,
	SHOULDER_BONES = {"ValveBiped.Bip01_L_Clavicle", "ValveBiped.Bip01_L_UpperArm"},
}

local TP = {
	idleCvar = CreateClientConVar("hg_subrosa_tpidle", "1", true, false, "1 - the body figure stays in an idle pose instead of copying your pose", 0, 1),
	shoulderCvar = CreateClientConVar("hg_subrosa_shoulder", "1", true, false, "1 - in third person the body figure floats over your left shoulder", 0, 1),
	SHOULDER_SCALE = CFG.SHOULDER_SCALE,
}
hg.BodyStatusTP = TP

function TP.Active()
	return hg.ThirdPersonActive and hg.ThirdPersonActive() or false
end

function TP.IdleOn()
	return TP.idleCvar:GetBool()
end

function TP.ShoulderAnchor(body)
	if not TP.shoulderCvar:GetBool() or not TP.Active() or not IsValid(body) then
		TP.sx = nil
		return
	end

	local bone
	for _, name in ipairs(CFG.SHOULDER_BONES) do
		bone = body:LookupBone(name)
		if bone then break end
	end
	local matrix = bone and body:GetBoneMatrix(bone)
	if not matrix then return end

	local screen = matrix:GetTranslation():ToScreen()
	if not screen.visible then return end

	if TP.sx then
		local blend = 1 - math_exp(-FrameTime() * CFG.SHOULDER_SMOOTH_RATE)
		TP.sx = TP.sx + (screen.x - TP.sx) * blend
		TP.sy = TP.sy + (screen.y - TP.sy) * blend
	else
		TP.sx, TP.sy = screen.x, screen.y
	end

	return TP.sx, TP.sy
end

function TP.ShoulderRect(body)
	if not TP.ShoulderAnchor(body) then return end

	local hudScale = (hg.HudEdit and hg.HudEdit.Scale("subrosa") or 1) * CFG.SHOULDER_SCALE
	local w, h = ScrH() * CFG.WIDTH_FRACTION * hudScale, ScrH() * CFG.HEIGHT_FRACTION * hudScale
	local x = math_Clamp(TP.sx - w * 0.5, 0, ScrW() - w)
	local y = math_Clamp(TP.sy - h, 0, ScrH() - h)

	return math.floor(x), math.floor(y), math.floor(w), math.floor(h)
end

function TP.IdleEntity(model)
	local ent = TP.idleEnt
	if IsValid(ent) and ent:GetModel() == model then return ent end
	if IsValid(ent) then ent:Remove() end

	ent = ClientsideModel(model, RENDERGROUP_OPAQUE)
	TP.idleEnt = ent
	if not IsValid(ent) then return end

	ent:SetNoDraw(true)
	ent:SetPos(vector_origin)
	ent:SetAngles(angle_zero)
	local seq = ent:SelectWeightedSequence(ACT_HL2MP_IDLE)
	if not seq or seq < 0 then seq = ent:LookupSequence("idle_all_01") end
	if seq and seq >= 0 then ent:ResetSequence(seq) end

	return ent
end

function TP.IdlePose(body)
	if not TP.idleCvar:GetBool() then
		if IsValid(TP.idleEnt) then TP.idleEnt:Remove() end
		TP.idleEnt = nil
		return
	end

	local ent = TP.IdleEntity(body:GetModel())
	if not ent then return end

	local duration = ent:SequenceDuration()
	ent:SetCycle(duration > 0 and (CurTime() / duration) % 1 or 0)
	ent:InvalidateBoneCache()
	ent:SetupBones()

	return ent
end

local STOPS = {}
for index, stop in ipairs(K.FLAT.STOPS) do
	STOPS[index] = {stop[1], stop[2] / 255, stop[3] / 255, stop[4] / 255}
end
local BLACK = {K.FLAT.BROKEN[1] / 255, K.FLAT.BROKEN[2] / 255, K.FLAT.BROKEN[3] / 255}

local flatMat = CreateMaterial("hg_simplesubrosa_layer", "UnlitGeneric", {
	["$basetexture"] = "color/white",
	["$model"] = 1,
	["$nocull"] = 1,
	["$translucent"] = 1,
	["$vertexalpha"] = 1,
	["$ignorez"] = 1,
})

local NAMED_REGIONS = {
	["ValveBiped.Bip01_Head1"] = "skull",
	["ValveBiped.Bip01_Neck1"] = "neck",
	["ValveBiped.Bip01_Spine4"] = "chest",
	["ValveBiped.Bip01_Spine2"] = "chest",
	["ValveBiped.Bip01_L_Clavicle"] = "chest",
	["ValveBiped.Bip01_R_Clavicle"] = "chest",
	["ValveBiped.Bip01_Spine1"] = "abdomen",
	["ValveBiped.Bip01_Spine"] = "abdomen",
	["ValveBiped.Bip01_Pelvis"] = "pelvis",
	["ValveBiped.Bip01_L_Thigh"] = "llegup",
	["ValveBiped.Bip01_L_Calf"] = "lleg",
	["ValveBiped.Bip01_L_Foot"] = "lleg",
	["ValveBiped.Bip01_L_Toe0"] = "lleg",
	["ValveBiped.Bip01_R_Thigh"] = "rlegup",
	["ValveBiped.Bip01_R_Calf"] = "rleg",
	["ValveBiped.Bip01_R_Foot"] = "rleg",
	["ValveBiped.Bip01_R_Toe0"] = "rleg",
	["ValveBiped.Bip01_L_UpperArm"] = "larmup",
	["ValveBiped.Bip01_L_Forearm"] = "larm",
	["ValveBiped.Bip01_L_Hand"] = "lhand",
	["ValveBiped.Bip01_R_UpperArm"] = "rarmup",
	["ValveBiped.Bip01_R_Forearm"] = "rarm",
	["ValveBiped.Bip01_R_Hand"] = "rhand",
}
for _, name in ipairs(K.BONE_CANDIDATES[K.BONE.JAW]) do
	NAMED_REGIONS[name] = "jaw"
end

local REGIONS = {"abdomen"}
for _, region in ipairs(K.REGIONS) do
	if region ~= "spine1" and region ~= "spine2" then REGIONS[#REGIONS + 1] = region end
end
local TISSUE_REGIONS = table.Copy(K.TISSUE_REGIONS)
TISSUE_REGIONS.abdomen = "torso"
local BELOW_SPINE1 = {"abdomen", "pelvis", "llegup", "lleg", "rlegup", "rleg"}
local BELOW_SPINE2 = {"chest", "abdomen", "pelvis", "llegup", "lleg", "rlegup", "rleg"}

local level, black, missing = {}, {}, {}
local dislocatedPoints, jointBones = {}, {}
local bleed, bleedArterial = {}, {}
local bleedPulse = 1.2
local detailed = true
local baseVisible = {}
local tinted, tintedCount = {}, 0
local skullKey, jawKey = 0, 0

local proxy, boneRegion, boneCount, hasJawBone
local regionProxies = {}
local ids = {}
local worldMats, haveWorld = {}, {}
local localMats, hiddenMats = {}, {}
local writable = {}
local parentOf, refLocal = {}, {}
local eyesPos = Vector()
local haveEyes = false
local zeroScale = Vector(0, 0, 0)
local frameAng = Angle()
local captureFrame, capturePriority, captureBody = -10, 0, nil
local trackedBody

local smoothYaw = 0
local boundsMin, boundsMax = Vector(), Vector()
local fitHalf, fitY, fitZ = 0, 0, 0
local lastBody, lastDrawTime, nextMedicalUpdate = nil, 0, 0
local displayGray, displayFade = 0, 1

local function orgNumber(org, key)
	local value = org[key]

	return isnumber(value) and value or 0
end

local function combine(a, b)
	return 1 - (1 - math_Clamp(a, 0, 1)) * (1 - math_Clamp(b, 0, 1))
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

local function mark(region, value, isBlack)
	level[region] = math_max(level[region] or 0, math_Clamp(value, 0, 1))
	if isBlack then black[region] = true end
end

local function markAll(list)
	for _, region in ipairs(list) do
		black[region] = true
	end
end

local function regionKey(region)
	if black[region] then return -1 end

	if not detailed then
		local stage = K.COARSE.Stage(level[region] or 0)
		return stage > 0 and CFG.QUANT + stage or 0
	end

	return math.floor((level[region] or 0) * CFG.QUANT + 0.5)
end

local function keyColor(key)
	if key < 0 then return BLACK[1], BLACK[2], BLACK[3] end
	if key > CFG.QUANT then
		local color = K.COARSE.STAGES[key - CFG.QUANT][2]
		return color[1], color[2], color[3]
	end

	local value = key / CFG.QUANT
	for index = 2, #STOPS do
		local high = STOPS[index]
		if value <= high[1] then
			local low = STOPS[index - 1]
			local t = (value - low[1]) / (high[1] - low[1])

			return low[2] + (high[2] - low[2]) * t, low[3] + (high[3] - low[3]) * t, low[4] + (high[4] - low[4]) * t
		end
	end
	local last = STOPS[#STOPS]

	return last[2], last[3], last[4]
end

local function updateLimbs(org)
	for _, limb in ipairs(K.LIMBS) do
		local up, down = segmentValue(org, limb.base, "up"), segmentValue(org, limb.base, "down")
		local upper, lower, hand = limb.upper, limb.lower, limb.hand
		missing[upper] = org[upper .. "amputated"] == true
		missing[lower] = missing[upper] or org[lower .. "amputated"] == true
		mark(upper, up, up >= 1)
		mark(lower, down, down >= 1)
		if hand then
			missing[hand] = missing[lower] or org[hand .. "amputated"] == true
		end
		if not missing[upper] then
			for segment, point in pairs(limb.joints) do
				if segmentDislocated(org, limb.base, segment) then dislocatedPoints[#dislocatedPoints + 1] = point end
			end
		end
	end
end

local function updateTorso(org)
	local skull, jaw = orgNumber(org, "skull"), orgNumber(org, "jaw")
	local ribs, pelvis = orgNumber(org, "chest"), orgNumber(org, "pelvis")
	local spine1, spine2, spine3 = orgNumber(org, "spine1"), orgNumber(org, "spine2"), orgNumber(org, "spine3")

	mark("skull", skull, skull >= 1)
	mark("jaw", jaw, jaw >= 1)
	if org.jawdislocation == true then mark("jaw", CFG.DISLOCATION) end
	mark("neck", spine3, spine3 >= 1)
	mark("chest", math_max(ribs, spine2), ribs >= 1 or spine2 >= 1)
	mark("abdomen", spine1, spine1 >= 1)
	mark("pelvis", pelvis, pelvis >= 1)
	missing.skull = org.headamputated == true
	missing.jaw = missing.skull

	if spine3 >= 1 then
		markAll(REGIONS)
	elseif spine2 >= 1 then
		markAll(BELOW_SPINE2)
	elseif spine1 >= 1 then
		markAll(BELOW_SPINE1)
	end
end

local function buildGroups()
	tintedCount = 0
	skullKey, jawKey = regionKey("skull"), regionKey("jaw")

	for _, region in ipairs(REGIONS) do
		baseVisible[region] = not missing[region]
		local headSplit = not hasJawBone and (region == "skull" or region == "jaw")
		local key = regionKey(region)
		if not missing[region] and not headSplit and key ~= 0 then
			tintedCount = tintedCount + 1
			tinted[tintedCount] = region
		end
	end
end

local function updateMedicalState(ply, body)
	local localPly = LocalPlayer()
	detailed = not IsValid(localPly) or (hg.IsHudChipped and hg.IsHudChipped(localPly) or localPly:GetNWBool("hg_chipped"))
	for _, region in ipairs(REGIONS) do
		level[region], black[region], missing[region] = 0, false, false
	end

	table.Empty(dislocatedPoints)
	local org = ply.new_organism or ply.organism
	if not istable(org) and IsValid(body) and body ~= ply then org = body.new_organism or body.organism end
	if istable(org) then
		for region, limb in pairs(TISSUE_REGIONS) do
			local damage = combine(hg.SoftTissue.GetLimb(org, limb) / K.SHAPE.TISSUE_FULL, hg.SoftTissue.GetMuscle(org, limb))
			mark(region, damage, damage >= CFG.TISSUE_BLACK)
		end
		updateLimbs(org)
		updateTorso(org)
	end

	if hg.BodyStatus and hg.BodyStatus.ReadBleeding then
		bleedPulse = hg.BodyStatus.ReadBleeding(ply, body, bleed, bleedArterial)
		bleed.abdomen, bleedArterial.abdomen = bleed.pelvis, bleedArterial.pelvis
	end
	buildGroups()
end

local function lookupFirst(ent, index)
	for _, name in ipairs(K.BONE_CANDIDATES[index]) do
		local found = ent:LookupBone(name)
		if found then return found end
	end
end

local function buildRefPose(model)
	refLocal = {}
	local ent = ClientsideModel(model, RENDERGROUP_OPAQUE)
	if not IsValid(ent) then return end

	ent:SetNoDraw(true)
	ent:SetupBones()
	local ref = {}
	for i = 0, boneCount - 1 do
		ref[i] = ent:GetBoneMatrix(i)
	end
	for i = 0, boneCount - 1 do
		local parent = parentOf[i]
		if ref[i] and parent and ref[parent] then refLocal[i] = ref[parent]:GetInverseTR() * ref[i] end
	end
	ent:Remove()
end

local function mapRegions(ent)
	local direct, linked = {}, false
	hasJawBone = false
	for name, region in pairs(NAMED_REGIONS) do
		local id = ent:LookupBone(name)
		if id and id >= 0 and id < boneCount then
			direct[id] = region
			if region == "jaw" then hasJawBone = true end
		end
	end
	for i = 0, boneCount - 1 do
		local name = ent:GetBoneName(i) or ""
		if not direct[i] and name:find("Finger", 1, true) then
			direct[i] = name:find("_L_", 1, true) and "lhand" or name:find("_R_", 1, true) and "rhand" or nil
		end
		local parent = ent:GetBoneParent(i)
		parentOf[i] = parent and parent >= 0 and parent or nil
		if parentOf[i] then linked = true end
	end
	for i = 0, boneCount - 1 do
		local bone, region = i, direct[i]
		while not region and parentOf[bone] do
			bone = parentOf[bone]
			region = direct[bone]
		end
		boneRegion[i] = region or "pelvis"
	end
	if linked then buildRefPose(ent:GetModel()) end

	return linked
end

local regionMapReady = false

local function buildBoneMap(ent)
	boneCount = ent:GetBoneCount() or 0
	boneRegion = {}
	for i = 0, boneCount - 1 do
		writable[i] = ent:BoneHasFlag(i, BONE_USED_BY_VERTEX_LOD0)
		worldMats[i] = worldMats[i] or Matrix()
		localMats[i] = localMats[i] or Matrix()
		hiddenMats[i] = hiddenMats[i] or Matrix()
	end
	regionMapReady = mapRegions(ent)

	local B = K.BONE
	ids.pelvis, ids.spine1 = lookupFirst(ent, B.PELVIS), lookupFirst(ent, B.SPINE1)
	ids.neck = lookupFirst(ent, B.NECK) or lookupFirst(ent, B.SPINE4)
	ids.head = lookupFirst(ent, B.HEAD)
	ids.lThigh, ids.rThigh = lookupFirst(ent, B.L_THIGH), lookupFirst(ent, B.R_THIGH)
	ids.lArm, ids.rArm = lookupFirst(ent, B.L_UPPERARM), lookupFirst(ent, B.R_UPPERARM)
	for point, bone in pairs(K.LIMB_POINT_BONES) do
		jointBones[point] = lookupFirst(ent, bone)
	end
	local eyes = ent:LookupAttachment("eyes")
	ids.eyes = eyes and eyes > 0 and eyes or nil
end

local boneAnchor = {}

local function updateBoneAnchors(visible)
	local entry = 0
	for i = 0, boneCount - 1 do
		if visible[boneRegion[i]] then
			entry = i
			break
		end
	end
	for i = 0, boneCount - 1 do
		local parent = parentOf[i]
		if visible[boneRegion[i]] then
			boneAnchor[i] = nil
		elseif not parent then
			boneAnchor[i] = entry
		else
			boneAnchor[i] = boneAnchor[parent] or i
		end
	end
end

local function buildProxyBones(ent, count)
	local visible = ent.hgBodyStatusVisible
	if not visible or not boneCount then return end

	updateBoneAnchors(visible)
	for i = 0, math.min(count, boneCount) - 1 do
		local anchor = boneAnchor[i]
		local matrix = anchor and hiddenMats[anchor] or localMats[i]
		if writable[i] and not pcall(ent.SetBoneMatrix, ent, i, matrix) then writable[i] = false end
	end
end

local function createProxy(model, visible)
	local ent = ClientsideModel(model, RENDERGROUP_OPAQUE)
	if not IsValid(ent) then return end

	ent:SetNoDraw(true)
	ent:SetLOD(0)
	ent:SetPos(vector_origin)
	ent:SetAngles(angle_zero)
	ent:SetRenderBounds(Vector(-128, -128, -128), Vector(128, 128, 128))
	ent.hgBodyStatusVisible = visible
	ent:AddCallback("BuildBonePositions", buildProxyBones)

	return ent
end

local function removeProxies()
	if IsValid(proxy) then proxy:Remove() end
	proxy = nil
	for region, ent in pairs(regionProxies) do
		if IsValid(ent) then ent:Remove() end
		regionProxies[region] = nil
	end
end

local function getProxy(body)
	local model = body:GetModel()
	if not isstring(model) or model == "" then return end

	if not IsValid(proxy) or proxy:GetModel() ~= model then
		removeProxies()
		proxy = createProxy(model, baseVisible)
		if not proxy then return end
		buildBoneMap(proxy)
		captureBody = nil
	elseif not regionMapReady then
		regionMapReady = mapRegions(proxy)
	end

	return proxy
end

local function regionProxy(region)
	local ent = regionProxies[region]
	if not IsValid(ent) then
		ent = createProxy(proxy:GetModel(), {[region] = true})
		regionProxies[region] = ent
	end

	return ent
end

local parentRot = Matrix()
local rebuiltBone = {}

local function boneBroken(world, parentWorld, rel, modelScale)
	local scale = world:GetScale()
	if math.min(scale.x, scale.y, scale.z) < CFG.COLLAPSED_SCALE then return true end

	local pos = world:GetTranslation()
	if pos.x ~= pos.x or pos.y ~= pos.y or pos.z ~= pos.z then return true end

	local reach = rel:GetTranslation():Length() * modelScale * CFG.STRETCH_FACTOR + CFG.STRETCH_SLACK

	return pos:DistToSqr(parentWorld:GetTranslation()) > reach * reach
end

local function restoreCollapsedBones(ent)
	local modelScale = ent:GetModelScale() or 1
	for i = 0, boneCount - 1 do
		rebuiltBone[i] = false
		local parent, rel = parentOf[i], refLocal[i]
		if haveWorld[i] and parent and rel and haveWorld[parent] then
			local world = worldMats[i]
			if rebuiltBone[parent] or boneBroken(world, worldMats[parent], rel, modelScale) then
				local parentWorld = worldMats[parent]
				local parentPos = parentWorld:GetTranslation()
				parentRot:Identity()
				parentRot:SetAngles(parentWorld:GetAngles())
				parentRot:SetTranslation(parentPos)
				local rebuilt = parentRot * rel
				rebuilt:SetTranslation(parentPos + (rebuilt:GetTranslation() - parentPos) * modelScale)
				world:Set(rebuilt)
				rebuiltBone[i] = true
			end
		end
	end
end

local function captureBones(ent)
	for i = 0, boneCount - 1 do
		local matrix = ent:GetBoneMatrix(i)
		if matrix then worldMats[i]:Set(matrix) end
		haveWorld[i] = matrix ~= nil
	end
	restoreCollapsedBones(ent)

	haveEyes = false
	local attachment = ids.eyes and ent:GetAttachment(ids.eyes)
	if attachment then
		eyesPos:Set(attachment.Pos)
		haveEyes = true
	end
	captureBody = ent
end

hook.Add("PostDrawAppearance", "homigrad/body-status-model/capture-rendered-pose", function(ent)
	if ent ~= trackedBody or not IsValid(ent) or not IsValid(proxy) or proxy:GetModel() ~= ent:GetModel() then return end

	local priority = render.GetRenderTarget() == nil and 2 or 1
	local frame = FrameNumber()
	if captureFrame == frame and capturePriority > priority then return end

	captureBones(ent)
	captureFrame, capturePriority = frame, priority
end)

local function bonePos(id)
	return id and haveWorld[id] and worldMats[id]:GetTranslation() or nil
end

local function buildFrame()
	local pelvis, neck = bonePos(ids.pelvis), bonePos(ids.neck)
	if not pelvis or not neck then return false end

	local up = neck - pelvis
	local length = up:Length()
	if length < K.MIN_AXIS_LENGTH then return false end
	up:Div(length)

	local lThigh, rThigh = bonePos(ids.lThigh), bonePos(ids.rThigh)
	local lArm, rArm = bonePos(ids.lArm), bonePos(ids.rArm)
	local hipRight = lThigh and rThigh and rThigh - lThigh or lArm and rArm and rArm - lArm
	if not hipRight then return false end

	local hipUp = (bonePos(ids.spine1) or neck) - pelvis
	if hipUp:Length() < K.MIN_AXIS_LENGTH then hipUp = Vector(up) end
	hipUp:Normalize()
	hipRight:Sub(hipUp * hipRight:Dot(hipUp))
	if hipRight:Length() < K.MIN_AXIS_LENGTH then return false end
	hipRight:Normalize()

	local hipForward = hipUp:Cross(hipRight)
	local headingX, headingY = hipRight.x + hipForward.y, hipRight.y - hipForward.x
	if headingX * headingX + headingY * headingY < K.MIN_AXIS_LENGTH * K.MIN_AXIS_LENGTH then return false end

	return true, math.deg(math.atan2(headingX, -headingY)), pelvis, length
end

local function updateLocalMatrices(body, root)
	local scale = body:GetModelScale() or 1
	local scaleVec = Vector(scale, scale, scale)
	local haveBounds = false
	for i = 0, boneCount - 1 do
		local lm, hm = localMats[i], hiddenMats[i]
		lm:Identity()
		if haveWorld[i] then
			local world = worldMats[i]
			local pos, ang = WorldToLocal(world:GetTranslation(), world:GetAngles(), root, frameAng)
			lm:SetAngles(ang)
			lm:SetTranslation(pos)
			lm:Scale(scaleVec)
			if writable[i] then
				if haveBounds then
					boundsMin.x, boundsMin.y, boundsMin.z = math.min(boundsMin.x, pos.x), math.min(boundsMin.y, pos.y), math.min(boundsMin.z, pos.z)
					boundsMax.x, boundsMax.y, boundsMax.z = math_max(boundsMax.x, pos.x), math_max(boundsMax.y, pos.y), math_max(boundsMax.z, pos.z)
				else
					boundsMin:Set(pos)
					boundsMax:Set(pos)
					haveBounds = true
				end
			end
		else
			lm:Scale(zeroScale)
		end
		hm:Set(lm)
		hm:Scale(zeroScale)
	end
	if not haveBounds then
		boundsMin:Zero()
		boundsMax:Zero()
	end
end

local function headClipPlane(root)
	local head, neck = ids.head and localMats[ids.head], ids.neck and localMats[ids.neck]
	if not head or not neck then return end

	local headPos = head:GetTranslation()
	local up = headPos - neck:GetTranslation()
	if up:Length() < 0.01 then return end
	up:Normalize()

	local lift, face = 2, Vector(1, 0, 0)
	if haveEyes then
		local offset = WorldToLocal(eyesPos, angle_zero, root, frameAng) - headPos
		lift = offset:Dot(up) * CFG.JAW_PLANE_LIFT
		offset:Sub(up * offset:Dot(up))
		if offset:Length() > 0.01 then face = offset:GetNormalized() end
	end

	local normal = up - face * CFG.JAW_PLANE_TILT
	normal:Normalize()

	return normal, normal:Dot(headPos + up * lift)
end

local function updateDisplayState(ply)
	local org = ply.organism or ply.new_organism
	local otrub = org and org.otrub or false
	local grayTarget = 0
	if org then
		local consciousness = tonumber(org.consciousness) or 1
		local consciousnessSeverity = math_Clamp((K.CFG.GRAY_CONSCIOUSNESS_START - consciousness) / (K.CFG.GRAY_CONSCIOUSNESS_START - K.CFG.OTRUB_CONSCIOUSNESS), 0, 1)
		local shockSeverity = math_Clamp(((tonumber(org.shock) or 0) - K.CFG.GRAY_SHOCK_START) / K.CFG.GRAY_SHOCK_RANGE, 0, 1)
		grayTarget = math_max(consciousnessSeverity, shockSeverity)
	end
	if otrub then grayTarget = 1 end

	local dt = FrameTime()
	displayGray = displayGray + (grayTarget - displayGray) * (1 - math_exp(-dt * K.CFG.GRAY_RATE))
	local fadeRate = otrub and K.CFG.FADE_OUT_RATE or K.CFG.FADE_IN_RATE
	displayFade = displayFade + ((otrub and 0 or 1) - displayFade) * (1 - math_exp(-dt * fadeRate))
end

local function drawPass(ent, r, g, b)
	if not IsValid(ent) then return end

	local luma = r * 0.299 + g * 0.587 + b * 0.114
	render.SetColorModulation(r + (luma - r) * displayGray, g + (luma - g) * displayGray, b + (luma - b) * displayGray)
	ent:SetLOD(0)
	ent:InvalidateBoneCache()
	ent:SetupBones()
	ent:DrawModel()
end

local function keyPass(ent, key)
	drawPass(ent, keyColor(key))
end

local function drawSplitHead(root)
	local head = regionProxy("skull")
	local normal, distance = headClipPlane(root)
	if not normal then
		keyPass(head, skullKey)
		return
	end

	local previous = render.EnableClipping(true)
	render.PushCustomClipPlane(normal, distance)
	keyPass(head, skullKey)
	render.PopCustomClipPlane()
	render.PushCustomClipPlane(-normal, -distance)
	keyPass(head, jawKey)
	render.PopCustomClipPlane()
	render.EnableClipping(previous)
end

local regionHasBones = {}

local function drawRegions(root)
	for _, region in ipairs(REGIONS) do
		regionHasBones[region] = false
	end
	for i = 0, boneCount - 1 do
		if haveWorld[i] and writable[i] then regionHasBones[boneRegion[i]] = true end
	end

	render.SetStencilEnable(true)
	render.SetStencilWriteMask(255)
	render.SetStencilTestMask(255)
	render.ClearStencil()
	render.SetStencilCompareFunction(STENCIL_NOTEQUAL)
	render.SetStencilPassOperation(STENCIL_REPLACE)
	render.SetStencilFailOperation(STENCIL_KEEP)
	render.SetStencilZFailOperation(STENCIL_KEEP)
	DRAW.LayerBlend()
	render.SetBlend(K.FLAT.LAYER_ALPHA)

	local layer = 0
	for _, region in ipairs(REGIONS) do
		if regionHasBones[region] and not missing[region] then
			layer = layer + 1
			render.SetStencilReferenceValue(layer)
			if region == "skull" and not hasJawBone then
				drawSplitHead(root)
			else
				keyPass(regionProxy(region), regionKey(region))
			end
		end
	end

	render.SetBlend(1)
	render.OverrideBlend(false)
	render.SetStencilEnable(false)
end

local function startCam(x, y, w, h, half, dy, dz)
	local halfW = half * w / h
	local camX = math_max(CFG.CAMERA_DISTANCE, boundsMax.x + half)
	cam.Start({
		type = "3D",
		x = x, y = y, w = w, h = h,
		origin = Vector(camX, fitY + (dy or 0), fitZ + (dz or 0)),
		angles = Angle(0, 180, 0),
		ortho = {left = -halfW, right = halfW, top = -half, bottom = half},
		znear = 1, zfar = camX - boundsMin.x + half,
	})
end

local OUTLINE_DIRS = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}, {1, 1}, {-1, 1}, {1, -1}, {-1, -1}}

local function regionBleedAlpha(region)
	if missing[region] or not regionHasBones[region] then return 0 end

	local level, art = bleed[region], bleedArterial[region]
	if region == "skull" and not hasJawBone then
		level, art = math_max(level or 0, bleed.jaw or 0), art or bleedArterial.jaw
	end

	return DRAW.BleedOutlineAlpha(level, art, bleedPulse)
end

local function drawBleedOutlines(w, h, half)
	local cell = 2 * half / h
	local color = K.FLAT.BLEED_OUTLINE
	render.SetStencilEnable(true)
	DRAW.StencilOutsideBody()
	DRAW.OverBlend()
	for _, region in ipairs(REGIONS) do
		local alpha = regionBleedAlpha(region)
		if alpha > 0 then
			render.SetBlend(alpha)
			for _, dir in ipairs(OUTLINE_DIRS) do
				startCam(0, 0, w, h, half, dir[1] * cell, dir[2] * cell)
				drawPass(regionProxy(region), color[1] / 255, color[2] / 255, color[3] / 255)
				cam.End()
			end
		end
	end
	render.SetBlend(1)
	render.OverrideBlend(false)
	render.SetStencilEnable(false)
end

local jointColor = Color(K.COLOR.DISLOCATION[1], K.COLOR.DISLOCATION[2], K.COLOR.DISLOCATION[3])

local function drawDislocations(spineLength)
	local radius = K.RADIUS.JOINT * spineLength
	render.MaterialOverride()
	render.SetColorModulation(1, 1, 1)
	render.SetBlend(1)
	render.SetColorMaterial()
	cam.IgnoreZ(true)
	for _, point in ipairs(dislocatedPoints) do
		local bone = jointBones[point]
		if bone and haveWorld[bone] then
			render.DrawSphere(localMats[bone]:GetTranslation(), radius, 8, 8, jointColor)
		end
	end
	cam.IgnoreZ(false)
	render.MaterialOverride(flatMat)
end

local pixelTarget, pixelMaterial

local function ensureTarget()
	if pixelTarget then return end

	pixelTarget = GetRenderTargetEx("hg_simplesubrosa_pixel", CFG.RT_SIZE, CFG.RT_SIZE, RT_SIZE_LITERAL, MATERIAL_RT_DEPTH_SHARED, 1 + 4 + 8 + 256 + 512, 0, IMAGE_FORMAT_RGBA8888)
	pixelMaterial = CreateMaterial("hg_simplesubrosa_pixel", "UnlitGeneric", {
		["$basetexture"] = pixelTarget:GetName(),
		["$translucent"] = "1",
		["$vertexalpha"] = "1",
		["$vertexcolor"] = "1",
	})
end

local function panelRect()
	local hudScale = hg.HudEdit and hg.HudEdit.Scale("subrosa") or 1
	local w, h = ScrH() * CFG.WIDTH_FRACTION * hudScale, ScrH() * CFG.HEIGHT_FRACTION * hudScale
	local x = ScrH() * K.CFG.PANEL_MARGIN_FRACTION + w * 0.5
	local y = ScrH() * 0.5
	if hg.MoodlesEnabled and not hg.MoodlesEnabled() then
		local face = hg.SimpleHealth and hg.SimpleHealth.Config.face
		local faceScale = hg.HudEdit and hg.HudEdit.Scale("face") or 1
		local faceSize = ScrH() * (face and face.size or 0.075) * faceScale
		local margin = ScrH() * (face and face.y or 0.012)
		x = ScrW() * 0.5
		y = ScrH() - margin * 2 - faceSize - h * 0.5
	end
	if hg.HudEdit then
		local ox, oy = hg.HudEdit.Offset("subrosa")
		x = math.Clamp(x + ox, w * 0.25, ScrW() - w * 0.25)
		y = math.Clamp(y + oy, h * 0.5, ScrH() - h * 0.5)
		hg.HudEdit.Rect("subrosa", x - w * 0.5, y - h * 0.5, w, h)
	end

	return math.floor(x - w * 0.5), math.floor(y - h * 0.5), math.floor(w), math.floor(h)
end

local function getBodyEntity(ply)
	local body = hg.GetCurrentCharacter and hg.GetCurrentCharacter(ply) or ply
	if IsValid(body) and body ~= ply then return body end
	if ply:GetNWBool("FakeGettingUp", false) and IsValid(ply.OldRagdoll) then return ply.OldRagdoll end

	return ply
end

local function drawFigure(alpha)
	local ply = LocalPlayer()
	local body = getBodyEntity(ply)
	trackedBody = body
	if not IsValid(body) or body:IsDormant() or not getProxy(body) then return end

	local idle = TP.IdlePose(body)
	if idle then
		trackedBody = nil
		captureBones(idle)
		captureFrame, capturePriority = FrameNumber(), 0
	elseif captureBody ~= body or FrameNumber() - captureFrame > CFG.STALE_CAPTURE then
		captureBones(body)
		captureFrame, capturePriority = FrameNumber(), 0
	end

	local ok, yaw, root, spineLength = buildFrame()
	if not ok then return end

	local now = CurTime()
	local snap = body ~= lastBody or now - lastDrawTime > K.CFG.SNAP_AFTER_HIDDEN
	lastBody, lastDrawTime = body, now
	if snap then
		smoothYaw = yaw
	else
		local blend = 1 - math_exp(-FrameTime() * K.CFG.YAW_SMOOTH_RATE)
		smoothYaw = math.NormalizeAngle(smoothYaw + math.AngleDifference(yaw, smoothYaw) * blend)
	end
	frameAng.y = smoothYaw
	root = Vector(root)
	updateLocalMatrices(body, root)

	if snap or now >= nextMedicalUpdate then
		updateMedicalState(ply, body)
		nextMedicalUpdate = now + K.CFG.MEDICAL_UPDATE_INTERVAL
	end
	updateDisplayState(ply)
	if displayFade < 0.01 then return end

	local x, y, w, h = TP.ShoulderRect(body)
	if not x then x, y, w, h = panelRect() end
	local pad = spineLength * CFG.FIT_PAD
	local half = math_max((boundsMax.z - boundsMin.z) * 0.5 + pad, ((boundsMax.y - boundsMin.y) * 0.5 + pad) * h / w, CFG.REFERENCE_HALF)
	local centerY, centerZ = (boundsMin.y + boundsMax.y) * 0.5, (boundsMin.z + boundsMax.z) * 0.5
	if snap or fitHalf <= 0 then
		fitHalf, fitY, fitZ = half, centerY, centerZ
	else
		local blend = 1 - math_exp(-FrameTime() * CFG.FIT_SMOOTH_RATE)
		fitHalf = fitHalf + (half - fitHalf) * blend
		fitY = fitY + (centerY - fitY) * blend
		fitZ = fitZ + (centerZ - fitZ) * blend
	end
	half = fitHalf

	local rtSize = CFG.RT_SIZE
	local pixel = math_max(math.floor(K.FLAT.PIXEL * ScrH() / K.REFERENCE_SCREEN_HEIGHT + 0.5), 1)
	pixel = pixel * math.ceil(math_max(w, h) / (rtSize * pixel))
	local originX, originY = math.floor(x / pixel) * pixel, math.floor(y / pixel) * pixel
	local cellsW = math.min(math.ceil((x + w - originX) / pixel), rtSize)
	local cellsH = math.min(math.ceil((y + h - originY) / pixel), rtSize)

	ensureTarget()
	render.PushRenderTarget(pixelTarget)
	render.OverrideAlphaWriteEnable(true, true)
	render.Clear(0, 0, 0, 0, true, true)
	render.SuppressEngineLighting(true)
	render.MaterialOverride(flatMat)
	render.SetBlend(1)
	startCam(0, 0, cellsW, cellsH, half * cellsH * pixel / h)
	local drawn, err = pcall(drawRegions, root)
	cam.End()
	if drawn then drawn, err = pcall(drawBleedOutlines, cellsW, cellsH, half * cellsH * pixel / h) end
	if drawn and #dislocatedPoints > 0 then
		startCam(0, 0, cellsW, cellsH, half * cellsH * pixel / h)
		drawn, err = pcall(drawDislocations, spineLength)
		cam.End()
	end
	if not drawn then
		render.SetStencilEnable(false)
		render.OverrideBlend(false)
		render.SetBlend(1)
	end
	render.MaterialOverride()
	render.SetColorModulation(1, 1, 1)
	render.SuppressEngineLighting(false)
	render.OverrideAlphaWriteEnable(false)
	render.PopRenderTarget()
	if not drawn then
		ErrorNoHalt(err, "\n")
		return
	end

	local bias = 0.25 / (rtSize * pixel)
	DRAW.DrawLayered(pixelMaterial, originX, originY, cellsW * pixel, cellsH * pixel, bias, bias, cellsW / rtSize + bias, cellsH / rtSize + bias, alpha * displayFade * K.FLAT.ALPHA)
end

hook.Add("HUDPaint", "homigrad/body-status-model/draw", function()
	if not hg.SimpleSubRosaEnabled() then
		trackedBody = nil
		return
	end

	local ply = LocalPlayer()
	if not IsValid(ply) or not ply:Alive() then
		trackedBody = nil
		return
	end

	local alpha = hg.DeathHUDAlpha and hg.DeathHUDAlpha() or 1
	if alpha <= 0 then return end

	local ok, err = pcall(drawFigure, alpha)
	if not ok then ErrorNoHalt(err, "\n") end
end)

concommand.Add("hg_simplesubrosa_debug", function()
	local parts = {}
	for index = 1, tintedCount do
		local region = tinted[index]
		parts[#parts + 1] = region .. "=" .. regionKey(region)
	end
	print("[subrosa] proxy", IsValid(proxy), "bones", boneCount, "tinted", tintedCount, table.concat(parts, " "))
	local ply = LocalPlayer()
	local org = ply.new_organism or ply.organism
	if istable(org) then print("[subrosa] org rarm", org.rarm, org.rarm_up, org.rarm_down, "larm", org.larm, org.larm_up, org.larm_down) else print("[subrosa] no org") end
	local unwritable = {}
	for i = 0, (boneCount or 0) - 1 do
		if not writable[i] and IsValid(proxy) and proxy:BoneHasFlag(i, BONE_USED_BY_VERTEX_LOD0) then unwritable[#unwritable + 1] = proxy:GetBoneName(i) end
	end
	print("[subrosa] latched unwritable", table.concat(unwritable, ", "))
	for index = 1, tintedCount do
		local region = tinted[index]
		local ent = regionProxies[region]
		if IsValid(ent) then
			ent:InvalidateBoneCache()
			ent:SetupBones()
			local shown, hidden = 0, 0
			for i = 0, boneCount - 1 do
				local m = ent:GetBoneMatrix(i)
				local name = ent:GetBoneName(i) or ""
				if boneRegion[i] == region or NAMED_REGIONS[name] == region then
					print("[subrosa] bone", i, name, "map", boneRegion[i], "lod0", ent:BoneHasFlag(i, BONE_USED_BY_VERTEX_LOD0), "world", haveWorld[i], "mat", m and tostring(m:GetTranslation()) or "nil", m and tostring(m:GetScale()) or "", "local", tostring(localMats[i]:GetTranslation()))
				end
				if m and boneRegion[i] == region then
					shown = shown + 1
					if shown <= 2 then print("[subrosa]", region, ent:GetBoneName(i), m:GetTranslation(), localMats[i]:GetTranslation(), m:GetScale()) end
				elseif m and m:GetScale():Length() < 0.01 then
					hidden = hidden + 1
				end
			end
			print("[subrosa]", region, "visible bones", shown, "collapsed others", hidden)
		else
			print("[subrosa]", region, "proxy invalid")
		end
	end
end)
