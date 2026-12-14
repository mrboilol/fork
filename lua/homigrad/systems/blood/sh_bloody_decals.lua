
if SERVER then
    util.AddNetworkString("bloody_decal_1")
    util.AddNetworkString("bruise_decal")
    util.AddNetworkString("hg_clear_blood_decals")

    local bodyDecalCap = 40
    local bodyDecalTrace = {mask = MASK_SHOT}
    local replayingBodyDecals = false

    local function bodyDecalOwner(ent)
        if not IsValid(ent) then return end
        if ent:IsPlayer() then return ent end
        if ent:IsRagdoll() then
            local owner = hg.RagdollOwner(ent)
            if IsValid(owner) and owner:IsPlayer() and owner:Alive() then return owner end
        end
    end

    local function recordBodyDecal(name, start, finish, filter)
        bodyDecalTrace.start = start
        bodyDecalTrace.endpos = finish
        bodyDecalTrace.filter = filter
        local tr = util.TraceLine(bodyDecalTrace)
        local body = tr.Entity
        local owner = bodyDecalOwner(body)
        if not owner then return end

        local bone = tr.HitBoxBone or 0
        if bone == 0 and body:IsRagdoll() and tr.PhysicsBone then bone = body:TranslatePhysBoneToBone(tr.PhysicsBone) or 0 end
        local boneName = body:GetBoneName(bone)
        local matrix = boneName and body:GetBoneMatrix(bone)
        if not matrix then return end

        local localPos, localAng = WorldToLocal(tr.HitPos, tr.HitNormal:Angle(), matrix:GetTranslation(), matrix:GetAngles())
        local list = owner.hgBodyDecals or {}
        owner.hgBodyDecals = list
        if #list >= bodyDecalCap then table.remove(list, 1) end
        list[#list + 1] = {name = name, bone = boneName, pos = localPos, ang = localAng}
    end

    local engineDecal = util.HGBodyDecalEngine or util.Decal
    util.HGBodyDecalEngine = engineDecal

    function util.Decal(name, start, finish, filter, ...)
        local result = engineDecal(name, start, finish, filter, ...)
        if not replayingBodyDecals and isstring(name) and isvector(start) and isvector(finish) then
            recordBodyDecal(name, start, finish, filter)
        end
        return result
    end

    function hg.ReplayBodyDecals(ply, body, ignore)
        local list = IsValid(ply) and ply.hgBodyDecals
        if not list or #list == 0 or not IsValid(body) then return end

        replayingBodyDecals = true
        for _, decal in ipairs(list) do
            local bone = body:LookupBone(decal.bone)
            local matrix = bone and body:GetBoneMatrix(bone)
            if matrix then
                local pos, ang = LocalToWorld(decal.pos, decal.ang, matrix:GetTranslation(), matrix:GetAngles())
                local normal = ang:Forward()
                engineDecal(decal.name, pos + normal * 3, pos - normal * 3, ignore)
            end
        end
        replayingBodyDecals = false
    end

    hook.Add("Fake", "hg_body_decals_keep", function(ply, ragdoll)
        timer.Simple(0.1, function()
            if IsValid(ply) and IsValid(ragdoll) and ply.FakeRagdoll == ragdoll then hg.ReplayBodyDecals(ply, ragdoll, ply) end
        end)
    end)

    hook.Add("Fake Up", "hg_body_decals_keep", function(ply, ragdoll)
        timer.Simple(0.2, function()
            if IsValid(ply) and ply:Alive() and not IsValid(ply.FakeRagdoll) then hg.ReplayBodyDecals(ply, ply, ragdoll) end
        end)
    end)

    hook.Add("PlayerSpawn", "hg_body_decals_keep", function(ply)
        ply.hgBodyDecals = nil
    end)

    function hg.WashBloodDecals(ent, strength)
        if not IsValid(ent) then return end
        local owner = ent:IsRagdoll() and hg.RagdollOwner(ent) or ent
        if IsValid(owner) then owner.hgBodyDecals = nil end
        local org = IsValid(owner) and owner.organism
        local body = IsValid(owner) and owner:IsPlayer() and hg.GetCurrentCharacter(owner) or nil
        for _, target in ipairs({ent, owner, body}) do
            if IsValid(target) then target:RemoveAllDecals() end
        end
        net.Start("hg_clear_blood_decals")
        net.WriteEntity(ent)
        net.WriteFloat(strength or 1)
        net.Broadcast()
    end

    local bruiseDecalCount = 4

    function hg.ApplyBruiseTo(ent, victim, hitPos, hitNormal)
        if not IsValid(ent) then return end
        if not IsValid(victim) or not victim:IsPlayer() then return end
        if math.random() > math.Rand(0.65, 0.75) then return end

        local idx = math.random(bruiseDecalCount)
        net.Start("bruise_decal")
        net.WriteEntity(ent)
        net.WriteEntity(victim)
        net.WriteUInt(idx, 4)
        net.WriteVector(hitPos)
        net.WriteVector(hitNormal)
        net.SendPVS(hitPos)
    end

    return
end


function ClearDecalToEnt(ent)
	if ent.decalshuy then
		for id, material in pairs(ent.decalshuy) do
			ent:SetSubMaterial(id - 1, material)
		end
		ent.decalshuy = nil
	end
end

local function getBloodDecalModel(ent)
	local mdl = ent.worldModel2
	mdl = IsValid(mdl) and mdl or ent.worldModel
	mdl = IsValid(mdl) and mdl or ent.NPCworldModel
	return IsValid(mdl) and mdl or ent
end

local matRepl = Material("decals/decalsplash")
local createdMats = {}
local curmat
local curmat2
function AddDecalToEnt(ent, id, --[[optional]] entIndex, tex, clear, x, y, rot, size, alpha)
	local subm = ent:GetSubMaterial(id - 1) != "" and ent:GetSubMaterial(id - 1) or ent:GetMaterials()[id]
	if !subm then
		print("Invalid submaterial entered for weapon "..tostring(Entity(entIndex)).."; change SWEP.bloodID to something else or remove it completely if you don't wanna bother.")
			
		return
	end

	local mata = Material(subm)
	if !IsValid(ent) then return end
	if !mata then return end
	
	ent.decalshuy = ent.decalshuy or {}
	local firstime = !ent.decalshuy[id]

	local tabla = mata:GetKeyValues()
	
	-- you should set up entIndex for CSModels since their entIndex is -1
	local matname = mata:GetName()..(entIndex or ent:EntIndex()).."228"
	local mat = createdMats[matname]
	if !mat then
		mat = CreateMaterial(matname, mata:GetShader(), {})
		createdMats[matname] = mat
	end
	
	--[[for i, val in pairs(tabla) do
		if type(val) == "ITexture" then
			mat:SetTexture(i, val)
		end
	end--]]
	
	local basetexture = mata:GetTexture("$basetexture")
	if !basetexture then return end

	local oldbasetex = basetexture:GetName()
	
	mat:SetTexture("$basetexture", basetexture)

	local name = mat:GetName()
	local olddetail = mata:GetTexture("$detail")
	local sizew = basetexture:Width()
	local sizeh = basetexture:Height()
	local rtSize = 256
	local size = math.min(size or rtSize, rtSize)
	local scale = 1

	local tex = tex or matRepl
	
	local rt = GetRenderTargetEx("vms_rt_"..util.CRC(name), rtSize, rtSize, RT_SIZE_OFFSCREEN, MATERIAL_RT_DEPTH_SHARED, 0, CREATERENDERTARGETFLAGS_HDR, IMAGE_FORMAT_ARGB8888)

	render.PushRenderTarget(rt)

	--if olddetail and olddetail != rt and olddetail:GetName() != rt:GetName() then
	if clear or firstime then
		render.Clear(0, 0, 0, 0, true)
	end
	--end

	local x, y = x or math.random(0, size), y or math.random(0, size)
	local rot = rot or math.Rand(-180, 180)
	
	cam.Start2D()
		--if (clear or firstime) and olddetail:GetName() != "error" then
			--[[render.SuppressEngineLighting(true)
			render.ResetModelLighting( 1, 1, 1 )
			surface.SetDrawColor( 255, 255, 255, 1 )
			surface.SetMaterial( mata )
			--surface.SetTexture(surface.GetTextureID(mata:GetTexture("$basetexture"):GetName()))
			surface.DrawTexturedRect( 0, 0, sizew, sizeh)
			render.SuppressEngineLighting(false)--]]
		--end

		surface.SetDrawColor( 255, 255, 255, alpha or math.random(100, 255) )
		surface.SetMaterial( tex )
		--surface.SetTexture(surface.GetTextureID("zbattle/blood"))
		local rand = math.Clamp(math.random(), 0.045, 1)
		surface.DrawTexturedRectRotated(x, y, size * rand, size * rand, rot)
	cam.End2D()

	render.PopRenderTarget()

	mat:SetTexture("$detail", rt)
	mat:SetFloat("$detailscale", 1)
	mat:SetFloat("$detailblendfactor", 1)
	mat:SetInt("$detailblendmode", 2)

	curmat = mat
	curmat2 = mata

	ent.decalshuy[id] = ent:GetSubMaterial(id - 1)
	ent:SetSubMaterial(id - 1, "!"..mat:GetName())
	--print(ent:GetSubMaterial(id - 1), 1, "!"..mat:GetName(), 2)
end

function AddDecalToEnt2(ent, entIndex, tex, clear, x, y, rot, size, alpha) -- adds to all submats
	for id, val in ipairs(ent:GetMaterials()) do
		AddDecalToEnt(ent, id, entIndex, tex, clear, x, y, rot, size, alpha)
	end
end

local matBlood = Material("zbattle/blood")
local oldMatBlood = Material("decals/z_blood1")
local hg_oldblood = ConVarExists("hg_oldblood") and GetConVar("hg_oldblood") or CreateClientConVar("hg_oldblood", 0, true, false, "Use old Z-City blood decals", 0, 1)
net.Receive("bloody_decal_1", function()
	local self = net.ReadEntity()

	if IsValid(self) then
		local mdl = getBloodDecalModel(self)
		local tex = hg_oldblood:GetBool() and oldMatBlood or matBlood

		if self.bloodID then
			AddDecalToEnt(mdl, self.bloodID, self:EntIndex(), tex, false, nil, nil, nil, nil, self.DamageType != DMG_SLASH and 100)
		else
			AddDecalToEnt2(mdl, self:EntIndex(), tex, false, nil, nil, nil, nil, self.DamageType != DMG_SLASH and 100)
		end
	end
end)

net.Receive("hg_clear_blood_decals", function()
	local ent = net.ReadEntity()
	local strength = net.ReadFloat()
	if not IsValid(ent) then return end
	hook.Run("HGBodyBloodWashed", ent, strength)
	local owner = ent:IsRagdoll() and hg.RagdollOwner(ent) or ent
	local body = IsValid(owner) and owner:IsPlayer() and hg.GetCurrentCharacter(owner) or nil
	for _, target in ipairs({ent, owner, body}) do
		if IsValid(target) then
			ClearDecalToEnt(target)
			local mdl = getBloodDecalModel(target)
			if mdl ~= target then ClearDecalToEnt(mdl) end
		end
	end
end)

local bruiseSizeCvar = CreateClientConVar("hg_bruise_size", "0.04", true, false, "Bruise decal size (world units)", 0.01, 5)
net.Receive("bruise_decal", function()
	local ent = net.ReadEntity()
	local victim = net.ReadEntity()
	local idx = net.ReadUInt(4)
	local pos = net.ReadVector()
	local normal = net.ReadVector()
	if not IsValid(ent) or not pos or not normal then return end

	local mat = Material(util.DecalMaterial("Bruise.Add" .. idx))
	if not mat then return end

	local s = bruiseSizeCvar:GetFloat()
	local alpha = math.random(80, 180)
	local col = Color(255, 255, 255, alpha)
	util.DecalEx(mat, ent, pos + normal, normal, col, s, s)
	if IsValid(victim) and victim ~= ent then
		util.DecalEx(mat, victim, pos + normal, normal, col, s, s)
	end
end)

--[[
local wep = Entity(1):GetActiveWeapon()
local wm = wep.worldModel2--wep:GetWM()
--"effects/droplets/drop3_1"
AddDecalToEnt2(wm, wep:EntIndex(), Material("zbattle/blood"), false)--"decals/blood1", true)
--]]
--AddDecalToEnt2(Entity(1), Entity(1):EntIndex(), Material("zbattle/blood"), false)

-- local matat = Material("models/weapons/m4a1/weapon_m4a1_dm")
-- local white = Material("vgui/white")
-- hook.Add("HUDPaint", "testBlood", function()
-- 	do return end
-- 	if !curmat then return end
-- 	--render.SuppressEngineLighting(true)
-- 	--render.SetLightingMode(2)
-- 	--render.SetAmbientLight( 255, 255, 255 )
-- 	--render.ResetModelLighting( 1, 0, 0 )
-- 	print(surface.GetTextureID(curmat:GetTexture("$detail"):GetName()))
-- 	render.SetLightmapTexture(white:GetTexture("$basetexture"))
-- 	surface.SetTexture(surface.GetTextureID(curmat2:GetName()))
-- 	surface.SetDrawColor(255,255,255,255)
-- 	surface.DrawTexturedRect(0,0,255,255)
-- 	surface.SetMaterial(curmat)
-- 	surface.SetDrawColor(255,255,255,255)
-- 	surface.DrawTexturedRect(255,0,255,255)
-- 	surface.SetTexture(surface.GetTextureID(matat:GetName()))
-- 	surface.SetDrawColor(255,255,255,255)
-- 	surface.DrawTexturedRect(255+255,0,255,255)
-- 	surface.SetMaterial(matat)
-- 	surface.SetDrawColor(255,255,255,255)
-- 	surface.DrawTexturedRect(255+255+255,0,255,255)
-- 	--[[surface.SetTexture(surface.GetTextureID(curmat:GetTexture("$detail"):GetName()))
-- 	surface.SetDrawColor(255,255,255,255)
-- 	surface.DrawTexturedRect(255+255+255+255,0,255,255)--]]
-- 	--render.SetLightingMode(0)
-- 	--render.SuppressEngineLighting(false)
-- end)
