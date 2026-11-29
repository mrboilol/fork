hg.organism = hg.organism or {}
local empty = {}
local hook_Run = hook.Run
local Vector = Vector --ыыы
local vecZero, angZero = Vector(0, 0, 0), Angle(0, 0, 0)
local box, _mins = Vector(0, 0, 0), Vector(0, 0, 0)
local center
local function getTransform(pos, ang, mins, maxs, obbCenter)
	box:Set(mins)
	box:Sub(maxs)
	box:Div(2) --holyshit...
	box:Rotate(ang)
	_mins:Set(mins)
	_mins:Rotate(ang)
	_mins:Sub(box)
	center = pos + _mins
	return center, (obbCenter - center):Length() + box:Length() / 2
end

local LocalToWorld = LocalToWorld

local ShowOnlyArmor = false
if CLIENT then
	ShowOnlyArmor = CreateConVar("hg_show_hitbox_onlyarmor", "0")
end

function hg.organism.ShootMatrix(ent, organs)
	if not organs or not istable(organs) or table.IsEmpty(organs) then return end
	local boxs = {}
	local mins, maxs, matrix, box
	local pos, ang, center
	local sphereChunk = 0
	local obbCenter = ent:GetPos() --да какая же хуйня это))0
	obbCenter:Add(ent:OBBCenter())
	local wearer = (ent:IsRagdoll() and IsValid(hg.RagdollOwner(ent)) and hg.RagdollOwner(ent)) or ent
	for i = 0, ent:GetHitBoxCount(0) - 1 do
		local bone = ent:GetHitBoxBone(i, 0)
		matrix = hg.GetIKBoneMatrix and hg.GetIKBoneMatrix(ent, bone) or ent:GetBoneMatrix(bone)
		if not matrix then continue end
		mins, maxs = ent:GetHitBoxBounds(i, 0)
		pos = matrix:GetTranslation()
		ang = matrix:GetAngles()
		local center, disOfCenter = getTransform(pos, ang, mins, maxs, obbCenter)
		if disOfCenter > sphereChunk then sphereChunk = disOfCenter end
		boxs[#boxs + 1] = {pos, ang, mins, maxs, center}
	end

	for nameBone, organs in pairs(organs) do
		local bone = ent:LookupBone(nameBone)
		if not bone then continue end
		matrix = hg.GetIKBoneMatrix and hg.GetIKBoneMatrix(ent, bone) or ent:GetBoneMatrix(bone)
		if not matrix then continue end
		pos = matrix:GetTranslation()
		ang = matrix:GetAngles()
		local boneScale = hg.organism.GetBoneHitboxScale and hg.organism.GetBoneHitboxScale(ent, nameBone, bone)
		for key, organ in pairs(organs) do
			--print(key,organ[1])
			local additional = organ[7]
			if additional then
				local armors = SERVER and wearer.armors or wearer:GetNetVar("Armor", wearer.armors or {})
				local result = hook_Run("HG_OrganAvalible", wearer, organ[1], organ)
				if result != nil and result != true then
					continue
				elseif !result then
					if type(additional) == "string" then
						if not armors or not armors[additional] then continue end
					elseif not armors or not table.HasValue(armors, organ[1]) then
						continue
					end
				end
			elseif ShowOnlyArmor and ShowOnlyArmor:GetBool() then
				continue 
			end
			local adjusted = hg.GetZCityArmorHitBoxes and hg.GetZCityArmorHitBoxes(wearer, organ)
			for _, current in ipairs(adjusted or {organ}) do
				local offset, half = current[3], current[5]
				if boneScale and not adjusted then
					offset, half = hg.organism.ScaleHitbox(offset, current[4], half, boneScale)
				end
				mins = -half
				maxs = -mins
				local boxPos, boxAng = LocalToWorld(offset, current[4], pos, ang)
				local center, disOfCenter = getTransform(adjusted and boxPos or pos, adjusted and boxAng or ang, mins, maxs, obbCenter)
				if disOfCenter > sphereChunk then sphereChunk = disOfCenter end
				boxs[#boxs + 1] = {boxPos, boxAng, mins, maxs, center, nameBone, key, adjusted and current or nil}
			end
		end
	end

	//table.sort(boxs, function(a, b) return (organs[a[6]] and organs[a[6]][a[7]][2] or 0) > (organs[b[6]] and organs[b[6]][b[7]][2] or 0) end)
	//PrintTable(boxs)
	return boxs, obbCenter, sphereChunk
end

--local util_IsOBBIntersectingOBB = util.IsOBBIntersectingOBB --huy not server side
local util_IntersectRayWithOBB = util.IntersectRayWithOBB
local math_ceil = math.ceil
local stepDiv = 1
local tracePos = Vector(0, 0, 0)

function hg.organism.Trace_Bullet(organs)
	local organ = box[6] and organs[box[6]][box[7]]
	return organ and organ[2] or 0
end

local models_female = {
	["models/player/group01/female_01.mdl"] = true,
	["models/player/group01/female_02.mdl"] = true,
	["models/player/group01/female_03.mdl"] = true,
	["models/player/group01/female_04.mdl"] = true,
	["models/player/group01/female_05.mdl"] = true,
	["models/player/group01/female_06.mdl"] = true,
	["models/player/group03/female_01.mdl"] = true,
	["models/player/group03/female_02.mdl"] = true,
	["models/player/group03/female_03.mdl"] = true,
	["models/player/group03/female_04.mdl"] = true,
	["models/player/group03/female_05.mdl"] = true,
	["models/player/group03/police_fem.mdl"] = true
}

if SERVER then return end

local white, red, blue, black = Color(255, 255, 255), Color(255, 0, 0), Color(0, 0, 255), Color(0, 0, 0)
local hg_show_hitbox = ConVarExists("hg_show_hitbox") and GetConVar("hg_show_hitbox") or CreateClientConVar("hg_show_hitbox", "0", false, false, "shows custom players hitboxes, work only for admins or with sv_cheats 1 enabled")
local hg_show_hitboxes = ConVarExists("hg_show_hitboxes") and GetConVar("hg_show_hitboxes") or CreateClientConVar("hg_show_hitboxes", "0", false, false, "alias for hg_show_hitbox")
local hg_show_hitbox_dir = ConVarExists("hg_show_hitbox_dir") and GetConVar("hg_show_hitbox_dir") or CreateClientConVar("hg_show_hitbox_dir", "0", false, false, "work only for admins or with sv_cheats 1 enabled")
render_DrawWireframeBox = render.DrawWireframeBox
hook.Add("PostDrawTranslucentRenderables", "homigrad-organism", function()
	if not (hg_show_hitbox:GetBool() or hg_show_hitboxes:GetBool()) then return end
	if not LocalPlayer():IsAdmin() then return end
	for i, ply in player.Iterator() do
		ply = hg.GetCurrentCharacter(ply)
		local organs = hg.organism.GetHitBoxOrgans(ply:GetModel(), ply)
		if not organs then return end
		local boxs, pos, sphere = hg.organism.ShootMatrix(ply, organs)
		if hg_show_hitbox_dir:GetFloat() > 0 and hg.organism.Trace then
			local dir = Vector(hg_show_hitbox_dir:GetFloat(), 0, 0)
			dir:Rotate(LocalPlayer():EyeAngles())
			local distance = math_ceil(dir:Length())
			local start = hg.eyeTrace(lply).HitPos
			local endPos, hitBoxs, inputHole, outputHole = hg.organism.Trace(start, dir, 1, 0, boxs, pos, sphere, organs, false, hg.organism.Trace_Bullet, organs)

			render.DrawWireframeBox(start, LocalPlayer():EyeAngles(), -Vector(0,distance / 50,distance / 50),Vector(distance / 1,distance / 50,distance / 50))
			for i = 1, #boxs do
				local box = boxs[i]
				local organ = box[6] and organs[box[6]][box[7]]
				render_DrawWireframeBox(box[1], box[2], box[3], box[4], (hitBoxs[i] and white) or (organ and organ[6]) or black)
			end

			for i = 1, #inputHole do
				render.DrawWireframeSphere(inputHole[i], 1, 16, 16, red)
			end

			for i = 1, #outputHole do
				render.DrawWireframeSphere(outputHole[i], 0.5, 16, 16, blue)
			end
		else
			for i = 1, #boxs do
				local box = boxs[i]
				local organ = box[6] and organs[box[6]][box[7]]
				render_DrawWireframeBox(box[1], box[2], box[3], box[4], (organ and organ[6]) or black)
			end
		end
	end
end)

local hg_armorhitboxes = CreateClientConVar("hg_armorhitboxes", "0", false, false, "1 = show only armor hitboxes. Yellow = plates, purple = fabric / rest of the armor", 0, 1)
local color_plate, color_fabric, color_damaged = Color(255, 220, 0), Color(160, 60, 255), Color(100, 100, 100)
local function lerpColor(t, from, to)
	return Color(Lerp(t, from.r, to.r), Lerp(t, from.g, to.g), Lerp(t, from.b, to.b))
end
hook.Add("PostDrawTranslucentRenderables", "homigrad-organism-armorhitboxes", function()
	if not hg_armorhitboxes:GetBool() then return end
	for _, ply in player.Iterator() do
		ply = hg.GetCurrentCharacter(ply)
		if not IsValid(ply) then continue end
		local organs = hg.organism.GetHitBoxOrgans(ply:GetModel(), ply)
		if not organs then continue end
		local boxs = hg.organism.ShootMatrix(ply, organs)
		if not boxs then continue end
		local wearer = (ply:IsRagdoll() and IsValid(hg.RagdollOwner(ply)) and hg.RagdollOwner(ply)) or ply
		for i = 1, #boxs do
			local box = boxs[i]
			local organ = box[8] or (box[6] and organs[box[6]] and organs[box[6]][box[7]])
			if not organ or not organ[7] then continue end
			local armor = wearer.GetEquipmentByHitBoxSet and wearer:GetEquipmentByHitBoxSet(organ[1])
			local link = IsValid(armor) and armor.PlatesLinks and armor.PlatesLinks[organ[9]]
			local isPlate = link and string.find(link, "Plate", 1, true) and not organ[10]
			local condition = IsValid(armor) and armor:GetNetVar("ZCityArmorCondition", nil) or nil
			local health = 1
			if condition and link then
				health = (not isPlate and string.find(link, "Plate", 1, true) and condition[link .. "Fabric"]) or condition[link] or 1
			end
			render_DrawWireframeBox(box[1], box[2], box[3], box[4], lerpColor(1 - health, isPlate and color_plate or color_fabric, color_damaged))
		end
	end
end)
