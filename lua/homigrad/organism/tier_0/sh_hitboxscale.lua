hg.organism = hg.organism or {}

local referenceMale = "models/player/group01/male_07.mdl"
local referenceFemale = "models/player/group01/female_01.mdl"
local headBone = "ValveBiped.Bip01_Head1"
local minVerts = 24
local maxSamples = 12000
local trim = 0.03
local deadzone = 0.08
local minScale, maxScale = 0.55, 1.9

local prefix = "ValveBiped.Bip01_"
local tracked = {}
for _, name in ipairs({"Pelvis", "Spine", "Spine1", "Spine2", "Neck1", "Head1",
	"L_UpperArm", "L_Forearm", "L_Hand", "R_UpperArm", "R_Forearm", "R_Hand",
	"L_Thigh", "L_Calf", "L_Foot", "R_Thigh", "R_Calf", "R_Foot"}) do
	tracked[prefix .. name] = true
end

local lengthChild = {}
for _, side in ipairs({"L_", "R_"}) do
	lengthChild[prefix .. side .. "UpperArm"] = prefix .. side .. "Forearm"
	lengthChild[prefix .. side .. "Forearm"] = prefix .. side .. "Hand"
	lengthChild[prefix .. side .. "Thigh"] = prefix .. side .. "Calf"
	lengthChild[prefix .. side .. "Calf"] = prefix .. side .. "Foot"
end

local helperPatterns = {"spine4", "finger", "twist", "ulna", "wrist", "bicep", "tricep", "elbow", "knee", "helper", "roll"}

local measured, pending = {}, {}

local function IsHelperBone(name)
	name = string.lower(name)
	for _, pattern in ipairs(helperPatterns) do
		if string.find(name, pattern, 1, true) then return true end
	end
	return false
end

local function TrimmedExtent(values)
	table.sort(values)
	local count = #values
	local low = math.max(math.floor(count * trim), 1)
	local high = math.min(math.ceil(count * (1 - trim)), count)
	return values[high] - values[low]
end

local function Measure(model, names)
	if not util.GetModelMeshes then return end
	local meshes, binds = util.GetModelMeshes(model)
	if not meshes or not binds then return end
	local base = binds[0] and 0 or 1

	local resolved = {}
	local function Resolve(id)
		local result = resolved[id]
		if result ~= nil then return result end
		result = false
		local current = id
		for _ = 1, 6 do
			local name = current and names[current]
			if not name then break end
			if tracked[name] then
				result = current
				break
			end
			if not IsHelperBone(name) then break end
			local bind = binds[current + base]
			current = bind and bind.parent
		end
		resolved[id] = result
		return result
	end

	local total = 0
	for _, mesh in ipairs(meshes) do
		local vertices = mesh.verticies or mesh.triangles
		total = total + (vertices and #vertices or 0)
	end
	if total == 0 then return end
	local stride = math.max(math.floor(total / maxSamples), 1)

	local samples = {}
	for _, mesh in ipairs(meshes) do
		local vertices = mesh.verticies or mesh.triangles
		if not vertices then continue end
		for i = 1, #vertices, stride do
			local vertex = vertices[i]
			local dominant, best = nil, 0
			for _, weight in ipairs(vertex.weights or {}) do
				if weight.weight > best then dominant, best = weight.bone, weight.weight end
			end
			local bone = dominant and Resolve(dominant)
			if bone and binds[bone + base] then
				samples[#samples + 1] = {bone, vertex.pos}
			end
		end
	end
	if #samples == 0 then return end

	local direct, inverted = {}, {}
	for id, name in pairs(names) do
		local bind = tracked[name] and binds[id + base]
		if bind and bind.matrix then
			direct[id] = bind.matrix
			inverted[id] = bind.matrix:GetInverseTR()
		end
	end

	local directSum, invertedSum = 0, 0
	for i = 1, #samples, math.max(math.floor(#samples / 300), 1) do
		local bone, pos = samples[i][1], samples[i][2]
		if direct[bone] then
			directSum = directSum + (direct[bone] * pos):Length()
			invertedSum = invertedSum + (inverted[bone] * pos):Length()
		end
	end
	local toLocal, toModel = inverted, direct
	if directSum < invertedSum then toLocal, toModel = direct, inverted end

	local axes = {}
	for _, sample in ipairs(samples) do
		local bone = sample[1]
		if not toLocal[bone] then continue end
		local pos = toLocal[bone] * sample[2]
		local set = axes[bone]
		if not set then
			set = {{}, {}, {}}
			axes[bone] = set
		end
		set[1][#set[1] + 1] = pos.x
		set[2][#set[2] + 1] = pos.y
		set[3][#set[3] + 1] = pos.z
	end

	local ids = {}
	for id, name in pairs(names) do
		if tracked[name] then ids[name] = id end
	end

	local sizes = {}
	for name, id in pairs(ids) do
		local size = {}
		local set = axes[id]
		if set and #set[1] >= minVerts then
			size[1], size[2], size[3] = TrimmedExtent(set[1]), TrimmedExtent(set[2]), TrimmedExtent(set[3])
		end
		local child = lengthChild[name] and ids[lengthChild[name]]
		if child and toModel[id] and toModel[child] then
			size[1] = toModel[id]:GetTranslation():Distance(toModel[child]:GetTranslation())
		end
		sizes[name] = size
	end
	return sizes
end

local function BoneNames(ent)
	local head = ent:LookupBone(headBone)
	if not head or ent:GetBoneName(head) ~= headBone then return end
	local names = {}
	for bone = 0, ent:GetBoneCount() - 1 do
		names[bone] = ent:GetBoneName(bone)
	end
	return names
end

local function ProbeBoneNames(model)
	local probe
	if CLIENT then
		probe = ClientsideModel(model, RENDERGROUP_OTHER)
	else
		probe = ents.Create("base_anim")
		if IsValid(probe) then
			probe:SetModel(model)
			probe:SetNoDraw(true)
			probe:Spawn()
		end
	end
	if not IsValid(probe) then return end
	local names = BoneNames(probe)
	probe:Remove()
	return names
end

local function RequestMeasure(model, ent)
	if measured[model] ~= nil or pending[model] then return end
	local names
	if ent then
		names = BoneNames(ent)
		if not names then return end
	end
	pending[model] = true
	timer.Simple(0, function()
		pending[model] = nil
		names = names or ProbeBoneNames(model)
		if not names then
			measured[model] = false
			return
		end
		local ok, sizes = pcall(Measure, model, names)
		if not ok then ErrorNoHalt("[HitboxScale] " .. model .. ": " .. tostring(sizes) .. "\n") end
		measured[model] = ok and sizes or false
	end)
end

local function Ratio(value, reference)
	if not value or not reference or reference < 0.1 then return 1 end
	local ratio = value / reference
	if math.abs(ratio - 1) <= deadzone then return 1 end
	return math.Clamp(ratio, minScale, maxScale)
end

local function ReferenceFor(model)
	local female = hg.organism.GetHitBoxOrgans(model) ~= hg.organism.GetHitBoxOrgans(referenceMale)
	return female and referenceFemale or referenceMale
end

function hg.organism.RequestHitboxScale(ent)
	local model = ent:GetModel()
	if not model then return end
	local reference = ReferenceFor(model)
	RequestMeasure(reference)
	RequestMeasure(model, ent)
	return model, reference
end

function hg.organism.GetBoneHitboxScale(ent, boneName, bone)
	local modelScale = ent:GetModelScale() or 1
	local x, y, z = modelScale, modelScale, modelScale

	local model, reference = hg.organism.RequestHitboxScale(ent)
	if model and model ~= reference then
		local sizes, referenceSizes = measured[model], measured[reference]
		local size = sizes and sizes[boneName]
		local referenceSize = referenceSizes and referenceSizes[boneName]
		if size and referenceSize then
			x = x * Ratio(size[1], referenceSize[1])
			y = y * Ratio(size[2], referenceSize[2])
			z = z * Ratio(size[3], referenceSize[3])
		end
	end

	local manipulated = ent:GetManipulateBoneScale(bone)
	if manipulated.x >= 0.5 and manipulated.y >= 0.5 and manipulated.z >= 0.5 then
		x, y, z = x * manipulated.x, y * manipulated.y, z * manipulated.z
	end

	if math.abs(x - 1) < 0.001 and math.abs(y - 1) < 0.001 and math.abs(z - 1) < 0.001 then return end
	return Vector(x, y, z)
end

local function AxisScale(axis, angle, scale)
	axis:Rotate(angle)
	return Vector(axis.x * scale.x, axis.y * scale.y, axis.z * scale.z):Length()
end

function hg.organism.ScaleHitbox(offset, angle, half, scale)
	return Vector(offset.x * scale.x, offset.y * scale.y, offset.z * scale.z),
		Vector(half.x * AxisScale(Vector(1, 0, 0), angle, scale),
			half.y * AxisScale(Vector(0, 1, 0), angle, scale),
			half.z * AxisScale(Vector(0, 0, 1), angle, scale))
end

timer.Create("hg_hitbox_scale_prewarm", 2, 0, function()
	if not hg.organism.GetHitBoxOrgans then return end
	for _, ply in player.Iterator() do
		hg.organism.RequestHitboxScale(ply)
	end
end)
