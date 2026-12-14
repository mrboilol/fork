--\\ SLOTS... i think too many for armor, but this is cool!
ZC_CLOTHES_SLOT_TORSO = 0
ZC_CLOTHES_SLOT_PANTS = 1
ZC_CLOTHES_SLOT_BOOTS = 2
ZC_CLOTHES_SLOT_BACKPACK = 3

ZC_ARMOR_SLOT_HEAD = 4
    ZC_ARMOR_SLOT_FACE = 5
        ZC_ARMOR_SLOT_EYES = 6
    ZC_ARMOR_SLOT_EARS = 7

ZC_ARMOR_SLOT_TORSO = 8
    ZC_ARMOR_SLOT_UPPERARM_L = 9
        ZC_ARMOR_SLOT_FOREARM_L = 10
    ZC_ARMOR_SLOT_UPPERARM_R = 11
        ZC_ARMOR_SLOT_FOREARM_R = 12  

ZC_ARMOR_SLOT_BELLY = 13

ZC_ARMOR_SLOT_PELVIS = 14
    ZC_ARMOR_SLOT_THIGH_L = 15
        ZC_ARMOR_SLOT_SHIN_L = 16
    ZC_ARMOR_SLOT_THIGH_R = 17
        ZC_ARMOR_SLOT_SHIN_R = 18
--//

--\\ Balistic materials
    ZC_ARMOR_MATERIAL_CERAMIC = 3
    ZC_ARMOR_MATERIAL_TITAN = 1.8
    ZC_ARMOR_MATERIAL_ARSTEEL = 1.4

    ZC_ARMOR_MATERIAL_UHMWPE = 1.2
    ZC_ARMOR_MATERIAL_UHMWPE_CERAMIC = 0.85
    ZC_ARMOR_MATERIAL_UHMWPE_ARSTEEL = 0.7
    ZC_ARMOR_MATERIAL_KEVLAR_TITAN = 0.55

    ZC_ARMOR_MATERIAL_KEVLAR = 0.9
    ZC_ARMOR_MATERIAL_KEVLAR_CERAMIC = 0.75
    ZC_ARMOR_MATERIAL_KEVLAR_ARSTEEL = 0.6
    ZC_ARMOR_MATERIAL_KEVLAR_TITAN = 0.45

    ZC_ARMOR_MATERIAL_FIBERGLASS = 5
    ZC_ARMOR_MATERIAL_POLYCARBONATE = 4.5
--//
--\\ Protection classes
--I - 8.5 protection, II - 11.5 protection, IIIA - 15.5 protection, III - 20.5 protection, III+ - 24.5 protection, IV - 28.5 protection
    ZC_ARMOR_PROTCLASS_I = 8.5
    ZC_ARMOR_PROTCLASS_II = 11.5
    ZC_ARMOR_PROTCLASS_IIIA = 15.5
    ZC_ARMOR_PROTCLASS_III = 20.5
    ZC_ARMOR_PROTCLASS_III_PLUS = 24.5
    ZC_ARMOR_PROTCLASS_IV = 28.5
--//

hg.EquipmentAppearanceSlots = {
    ["face"] = ZC_ARMOR_SLOT_FACE,
    ["head"] = ZC_ARMOR_SLOT_HEAD,
    ["spine"] = ZC_ARMOR_SLOT_PELVIS,
    ["torso"] = ZC_ARMOR_SLOT_TORSO
}

hg = hg or {}
hg.organism = hg.organism or {}

if CLIENT then
    local function DrawFirstPersonEquipment(self, ply)
        if ply:GetNetVar("headcrab") then return end
        if not ply:Alive() then return end
        if ply.organism and ply.organism.otrub then return end
        if not self.Overlay then return end

        local vecAdjust =   self.Overlay.PosAdjust
        local fFov =        self.Overlay.Fov
        local setMat =      self.Overlay.ModelMaterial

        if not IsValid(ply.FirstPersonHelmetModel) then
            ply.FirstPersonHelmetModel = ClientsideModel(self.Overlay.Model)
            ply.FirstPersonHelmetModel:SetNoDraw(true)
            return
        end

        if not IsValid(ply.FirstPersonHelmetModel2) then
            ply.FirstPersonHelmetModel2 = ClientsideModel(self.Overlay.Model)
            ply.FirstPersonHelmetModel2:SetNoDraw(true)
            ply.FirstPersonHelmetModel2:SetModelScale(1.05)
            return
        end

        local mdl = ply.FirstPersonHelmetModel
        local mdl2 = ply.FirstPersonHelmetModel2

        if mdl:GetModel() != self.Overlay.Model then
            mdl:SetModel(self.Overlay.Model)
        end

        if mdl2:GetModel() != self.Overlay.Model then
            mdl2:SetModel(self.Overlay.Model)
        end
        
        if setMat and !mdl.matseted1 then
            mdl:SetSubMaterial(0,setMat)
            mdl.matseted = false
            mdl.matseted1 = true
            --print('huy')
        elseif !setMat and !mdl.matseted then
            --print("huy")
            mdl:SetSubMaterial(0,nil)
            mdl.matseted = true
            mdl.matseted1 = false
        end

        local gp = false
        local view = render.GetViewSetup()
        cam.Start3D(view.origin,view.angles,view.fov + fFov,nil,nil,nil,nil,1,10)
            --cam.IgnoreZ(true)
            local viewpunching = GetViewPunchAngles() / 2
            viewpunching.r = 0
            local ang = view.angles + viewpunching
            mdl:SetRenderOrigin(view.origin + ang:Forward() * (vecAdjust.x + (gp and vecAdjust2.x or 0)) + ang:Right() * (vecAdjust.y + (gp and vecAdjust2.y or 0)) + ang:Up() * (vecAdjust.z + (gp and vecAdjust2.z or 0)))
            mdl2:SetRenderOrigin(view.origin + ang:Forward() * (vecAdjust.x + (gp and vecAdjust2.x or 0)) + ang:Right() * (vecAdjust.y + (gp and vecAdjust2.y or 0)) + ang:Up() * (vecAdjust.z + (gp and vecAdjust2.z or 0)))
            
            if self.Overlay.AngAdjust then
                ang:RotateAroundAxis(ang:Right(), self.Overlay.AngAdjust[1] )
                ang:RotateAroundAxis(ang:Forward(), self.Overlay.AngAdjust[2] )
                ang:RotateAroundAxis(ang:Up(), self.Overlay.AngAdjust[3] )
            end

            if self.RenderModifyPosAng then
                self:RenderModifyPosAng(entDrawOn, pos, ang)
            end

            mdl:SetRenderAngles(ang)
            mdl2:SetRenderAngles(ang)
            mdl:SetParent(ply, ply:LookupBone("ValveBiped.Bip01_Head1"))
            render.SetColorModulation(1,1,1)
                render.SetStencilWriteMask( 0xFF )
                render.SetStencilTestMask( 0xFF )
                render.SetStencilReferenceValue( 0 )
                render.SetStencilCompareFunction( STENCIL_ALWAYS )
                render.SetStencilPassOperation( STENCIL_KEEP )
                render.SetStencilFailOperation( STENCIL_KEEP )
                render.SetStencilZFailOperation( STENCIL_KEEP )
                render.ClearStencil()

                -- Enable stencils
                render.SetStencilEnable( true )
                -- Set everything up everything draws to the stencil buffer instead of the screen
                render.SetStencilReferenceValue( 1 )
                render.SetStencilCompareFunction( STENCIL_NOTEQUAL )
                render.SetStencilPassOperation( STENCIL_REPLACE )
                render.SetBlend(0)
                    mdl2:DrawModel()
                render.SetBlend(1)
                render.SetStencilCompareFunction( STENCIL_EQUAL )
                mdl:DrawModel()
                if not hg.ConVars.potatopc:GetBool() then
                    DrawBokehDOF(8,0.9,15)
                end
                -- Let everything render normally again
                render.SetStencilEnable( false )
            render.SetColorModulation(1,1,1)
            --cam.IgnoreZ(false)
        cam.End3D()
    end
    
    hg.DrawFirstPersonEquipment = DrawFirstPersonEquipment
    local scrw, scrh = ScrW() + 1, ScrH() + 1

    local function DrawSimpleOverlay(self, ply)
        local mat = self.OverlayMaterial
        surface.SetDrawColor( 255, 255, 255, 255 )
		surface.SetMaterial( mat )
		surface.DrawTexturedRect(-1, -1, scrw, scrh)
    end

    hg.DrawSimpleOverlay = DrawSimpleOverlay

    hook.Add("Post Pre Post Processing", "renderEquipmentOverlay", function()
        local Overlay = lply:GetEquipmentBySlot(ZC_ARMOR_SLOT_HEAD)
        
        if lply:IsLocal() then return end
        if IsValid(Overlay) then 
            Overlay:DrawOverlay(lply)
        end
        local Eyes = lply:GetEquipmentBySlot(ZC_ARMOR_SLOT_EYES)
        if IsValid(Eyes) then 
            Eyes:DrawOverlay(lply)
        end
    end)
end


local armorSpallHardness = {
	[ZC_ARMOR_MATERIAL_ARSTEEL] = 1,
	[ZC_ARMOR_MATERIAL_TITAN] = 0.6,
	[ZC_ARMOR_MATERIAL_CERAMIC] = 0.5,
}

local armorDispersion = {
	[0] = 0.7, [0.9] = 0.65,
	[0.75] = 0.4, [0.6] = 0.4, [0.45] = 0.4,
	[1.2] = 0.5, [0.85] = 0.35, [0.7] = 0.3, [0.55] = 0.35,
	[1] = 0.2, [4.5] = 0.15, [5] = 0.1,
	[3] = 0.1, [1.8] = 0.1, [1.4] = 0.05,
}
local SOFT_DISPERSION = 0.6

local function getArmorDispersion(plate)
	return armorDispersion[plate and plate.BalisticMaterial or 0] or 0.2
end

local function ArmorEffect(placement, armor, dmgInfo, org, hit, prot)
	local pos = hit and isvector(hit) and hit or dmgInfo:GetDamagePosition()
	local dir = -dmgInfo:GetDamageForce()
	dir:Normalize()
	local isBullet = dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT)

	if getArmorDispersion(armor) >= SOFT_DISPERSION then
		sound.Play("physics/body/body_medium_impact_hard" .. math.random(6) .. ".wav", pos, 70, math.random(90, 110), 1)
	else
		local sparks = EffectData()
		sparks:SetOrigin(pos)
		sparks:SetNormal(dir)
		sparks:SetMagnitude(2)
		sparks:SetScale(1)
		sparks:SetRadius(6)
		util.Effect("Sparks", sparks, true, true)
		util.Effect("MetalSpark", sparks, true, true)

		local effdata = EffectData()
		effdata:SetOrigin(pos - dir)
		effdata:SetNormal(dir)
		effdata:SetMagnitude(0.25)
		effdata:SetRadius(2)
		effdata:SetScale(0.1)
		effdata:SetStart(pos + dir)
		effdata:SetEntity(hg.GetCurrentCharacter(org.owner))
		effdata:SetSurfaceProp(67)
		effdata:SetDamageType(dmgInfo:GetDamageType())
		util.Effect("Impact", effdata)

		local snd = isBullet and ("physics/metal/metal_solid_impact_bullet" .. math.random(4) .. ".wav")
			or ("physics/metal/metal_solid_impact_hard" .. math.random(5) .. ".wav")
		sound.Play(snd, pos, 75, math.random(95, 108), 1)
	end

	local spallHardness = SERVER and prot >= 0 and armor and armorSpallHardness[armor.BalisticMaterial]
	if spallHardness and dir:LengthSqr() > 0.5 and hg.PhysBullet and hg.PhysBullet.ArmorSpall then
		local inflictor = dmgInfo:GetInflictor()
		local bullet = IsValid(inflictor) and inflictor.bullet
		if bullet and bullet.HG_IsBullet and not bullet.IsFragment then
			hg.PhysBullet.ArmorSpall(bullet, pos, dir, spallHardness)
		end
	end
end

local function meleeArmorEffect(placement, plate, dmgInfo, org, hit)
	if not SERVER or dmgInfo:IsDamageType(DMG_CRUSH + DMG_FALL + DMG_VEHICLE) or dmgInfo:GetDamage() < 3 then return end
	if (org.hgArmorFxTime or 0) > CurTime() then return end
	org.hgArmorFxTime = CurTime() + 0.15
	ArmorEffect(placement, plate, dmgInfo, org, hit, 0)
end

local CHEST_TRANSFER = 0.5
local bluntTransferTargets = {
	[ZC_ARMOR_SLOT_TORSO] = "chest",
	[ZC_ARMOR_SLOT_BELLY] = "chest",
	[ZC_ARMOR_SLOT_PELVIS] = "pelvis",
}

local function transferArmorBlunt(org, placement, plate, bluntDamage, stopped, dmgInfo)
	local dispersion = getArmorDispersion(plate)
	local spread = bluntDamage * (1 - dispersion * 0.5)
	if not SERVER or spread <= 0 or org.alive == false or org.godmode then return spread end

	org.shock = math.min((org.shock or 0) + spread * 0.65, math.max(org.shock or 0, 70))
	org.painadd = (org.painadd or 0) + spread * 1.15
	org.hurt = (org.hurt or 0) + spread / 35
	org.owner.fullsend = true

	local target = stopped and bluntTransferTargets[placement]
	local transferTo = target and hg.organism.input_list[target]
	if transferTo then
		local attacker, inflictor = dmgInfo:GetAttacker(), dmgInfo:GetInflictor()
		local damage, damageType = dmgInfo:GetDamage(), dmgInfo:GetDamageType()
		local position, force = Vector(dmgInfo:GetDamagePosition()), Vector(dmgInfo:GetDamageForce())
		local bluntInfo = DamageInfo()
		bluntInfo:SetAttacker(IsValid(attacker) and attacker or game.GetWorld())
		bluntInfo:SetInflictor(game.GetWorld())
		bluntInfo:SetDamage(bluntDamage)
		bluntInfo:SetDamageType(DMG_CLUB)
		bluntInfo:SetDamagePosition(position)
		transferTo(org, nil, bluntDamage * (1 - dispersion) / 25 * CHEST_TRANSFER, bluntInfo)
		dmgInfo:SetAttacker(IsValid(attacker) and attacker or game.GetWorld())
		dmgInfo:SetInflictor(IsValid(inflictor) and inflictor or game.GetWorld())
		dmgInfo:SetDamage(damage)
		dmgInfo:SetDamageType(damageType)
		dmgInfo:SetDamagePosition(position)
		dmgInfo:SetDamageForce(force)
	end

	return spread
end

--\\ Armor balistic settings
    --[[
        ENT.HitBoxSet = "TestVest"
        ENT.Protection = 10
        ENT.ProtectionDamageMul = 0.6
        ENT.PenetratedDamageMul = 0.8

        ENT.BalisticMaterial = ZC_ARMOR_MATERIAL_KEVLAR -- actually this is just a mul of degradation armor
        ENT.Durability = 100
        ENT.DurabilityMax = 100
        ENT.DurabilityWarranty = 15

        ENT.NeedPunch = false
    --]]
--//
local developer = GetConVar("developer")
local function absorbZCityImpact(armor, plate, dmgInfo, rawDamage, transmitted, healthCost)
	if armor.HGBluntDamageInfo == dmgInfo then return armor.HGBluntDamageScale end
	local durability = math.max(plate.Durability or 0, 0)
	local condition = math.Clamp(durability / math.max(plate.DurabilityMax or 1, 1), 0, 1)
	local absorption = (1 - math.Clamp(transmitted, 0, 1)) * math.sqrt(condition)
	local wear = math.max(healthCost or 1, 0.01)
	local damage = math.max(rawDamage or dmgInfo:GetDamage(), 0)
	local absorbed = math.min(damage * absorption, durability / wear)
	local scale = damage > 0 and (damage - absorbed) / damage or 1
	plate.Durability = math.max(durability - absorbed * wear, 0)
	hg.SyncZCityArmorCondition(armor)
	armor.HGBluntDamageInfo = dmgInfo
	armor.HGBluntDamageScale = scale
	dmgInfo:ScaleDamage(scale)
	dmgInfo:SetDamageForce(dmgInfo:GetDamageForce() * scale)

	return scale
end

function hg.AbsorbZCityBluntImpact(armor, plate, dmgInfo, rawDamage)
	return absorbZCityImpact(armor, plate, dmgInfo, rawDamage, plate.BluntDamageMul, plate.BluntWearMul)
end

function hg.AbsorbZCitySlashImpact(armor, plate, dmgInfo, rawDamage)
	return absorbZCityImpact(armor, plate, dmgInfo, rawDamage, plate.SlashDamageMul, plate.SlashWearMul)
end

function hg.GetZCityArmorImpactMitigation(org, placement, dmgInfo, rawDamage)
	local owner = org and org.owner
	local slot = placement == "head" and ZC_ARMOR_SLOT_HEAD or placement == "torso" and ZC_ARMOR_SLOT_TORSO
	if not slot or not IsValid(owner) or not owner.GetEquipmentBySlot then return end
	if not dmgInfo:IsDamageType(DMG_CLUB + DMG_CRUSH) then return end
	local armor = owner:GetEquipmentBySlot(slot)
	if not IsValid(armor) or not string.StartWith(armor:GetClass(), "ent_new_armor_") then return end
	if SERVER and slot == ZC_ARMOR_SLOT_HEAD and hg.TryKnockOffZCityHelmet
		and hg.TryKnockOffZCityHelmet(org, armor, dmgInfo, rawDamage or dmgInfo:GetDamage(),
			dmgInfo:GetDamageForce(), dmgInfo:GetDamagePosition(), {}) then
		dmgInfo:ScaleDamage(0)
		dmgInfo:SetDamageForce(vector_origin)
		return 0, false, true
	end
	local character = hg.GetCurrentCharacter(owner)
	if not IsValid(character) then return end
	local organs = hg.organism.GetHitBoxOrgans(character:GetModel(), character)
	local boxes = hg.organism.ShootMatrix(character, organs)
	local nearest, nearestDistance
	for _, box in ipairs(boxes or {}) do
		local organ = box[8] or (organs[box[6]] and organs[box[6]][box[7]])
		if organ and organ[1] == armor.HitBoxSet then
			local point = WorldToLocal(dmgInfo:GetDamagePosition(), angle_zero, box[1], box[2])
			local plateName = armor.PlatesLinks and armor.PlatesLinks[organ[9]]
			local plate = plateName and hg.GetZCityArmorImpactSection(armor, plateName, organ[10])
			if plate and plate.BluntDamageMul then
				if point:WithinAABox(box[3], box[4]) then
					local scale = hg.AbsorbZCityBluntImpact(armor, plate, dmgInfo, rawDamage)
					return scale, false, scale < 1
				end
				local clamped = Vector(math.Clamp(point.x, box[3].x, box[4].x), math.Clamp(point.y, box[3].y, box[4].y), math.Clamp(point.z, box[3].z, box[4].z))
				local distance = point:Distance(clamped)
				if not nearestDistance or distance < nearestDistance then nearest, nearestDistance = plate, distance end
			end
		end
	end
	if nearest and nearestDistance <= 10 then
		local scale = hg.AbsorbZCityBluntImpact(armor, nearest, dmgInfo, rawDamage)
		return scale, false, scale < 1
	end
end

function hg.GetZCityArmorPlateKey(armor, plateName)
	return "zcplate:" .. armor:EntIndex() .. ":" .. tostring(plateName)
end

local function tryHelmetFlyoff(org, armor, placement, dmgInfo, hit, dir, ctx)
	if not SERVER or not hg.TryKnockOffZCityHelmet or not (armor.SlotOccupation and armor.SlotOccupation[ZC_ARMOR_SLOT_HEAD]) then return false end
	local flew = hg.TryKnockOffZCityHelmet(org, armor, dmgInfo, ctx.rawDamage or dmgInfo:GetDamage(),
		dir, isvector(hit) and hit or dmgInfo:GetDamagePosition(), ctx)
	if not flew then return false end
	dmgInfo:ScaleDamage(0)
	dmgInfo:SetDamageForce(vector_origin)
	return true
end

local function protec(org, bone, dmg, dmgInfo, placement, boneindex, dir, hit, ricochet, impact, hitbox)
    local armor = org.owner:GetEquipmentBySlot(placement)
	if !IsValid(armor) then return end

    local HitBoxName = hitbox and hitbox[9]
    local plates = armor.PlatesLinks
    local plateName = plates and plates[HitBoxName]
	local isBullet = dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT)
    local plate = isBullet and hg.GetZCityArmorContactSection(armor, plateName, hitbox and hitbox[10])
		or hg.GetZCityArmorImpactSection(armor, plateName, hitbox and hitbox[10])
    if not plate then return end
	if isBullet and impact and impact.modelArmorHits and impact.modelArmorHits[hg.GetZCityArmorPlateKey(armor, plateName)] then
		return {penetrationCost = 0, energyCost = 0}
	end
    local plateKey = plate
	if not isBullet and plate.BluntDamageMul and dmgInfo:IsDamageType(DMG_CLUB + DMG_CRUSH) and not dmgInfo:IsDamageType(DMG_SLASH) then
		if armor.HGBluntDamageInfo ~= dmgInfo and tryHelmetFlyoff(org, armor, placement, dmgInfo, hit, dmgInfo:GetDamageForce(), {}) then
			return 1
		end
		if armor.HGBluntDamageInfo ~= dmgInfo then meleeArmorEffect(placement, plate, dmgInfo, org, hit) end
		local scale = hg.AbsorbZCityBluntImpact(armor, plate, dmgInfo)
		if placement == ZC_ARMOR_SLOT_HEAD then org.lastHelmetImpactScale = scale end
		if scale < 1 then return 1 end
		return
	end
	if not isBullet and plate.SlashDamageMul and dmgInfo:IsDamageType(DMG_SLASH) then
		if armor.HGBluntDamageInfo ~= dmgInfo and tryHelmetFlyoff(org, armor, placement, dmgInfo, hit, dmgInfo:GetDamageForce(), {}) then
			return 1
		end
		if armor.HGBluntDamageInfo ~= dmgInfo then meleeArmorEffect(placement, plate, dmgInfo, org, hit) end
		local scale = hg.AbsorbZCitySlashImpact(armor, plate, dmgInfo)
		if placement == ZC_ARMOR_SLOT_HEAD then org.lastHelmetImpactScale = scale end
		if scale < 1 then return 1 end
		return
	end
	if impact and impact.pierceSoftArmor and (plate.BalisticMaterial == 0.9 or not (plateName and placement >= ZC_ARMOR_SLOT_TORSO)) then
		return {penetrationCost = 0, energyCost = 0}
	end
	if isBullet and impact and impact.ballisticVersion then
		impact.zcityArmorHits = impact.zcityArmorHits or {}
		if impact.zcityArmorHits[plate] then return {penetrationCost = 0, energyCost = 0} end
		impact.zcityArmorHits[plate] = true
	end

    local durablityMul = math.min(plate.Durability / (plate.DurabilityMax - plate.DurabilityWarranty), 1)
    local protectionDamageMul = math.min(plate.ProtectionDamageMul * (1 + (1 - durablityMul)), 1)
    local penetratedDamageMul = math.min(plate.PenetratedDamageMul * (1 + (1 - durablityMul)), 1)

	local inflictor = dmgInfo:GetInflictor()
	local bullet = IsValid(inflictor) and inflictor.bullet
	local bulletPenetration = 1
	if bullet then bulletPenetration = tonumber(bullet.Penetration) or 1 end
	local rawDamage = math.max(tonumber(impact and impact.energyBefore) or dmgInfo:GetDamage(), 0)
	local penetration = math.max(tonumber(impact and impact.penetrationBefore)
		or bulletPenetration, 0)
	local resistance = math.max(plate.Protection * durablityMul, 0)
	if isBullet then
		resistance = resistance * (plate.BalisticMaterial == 1 and 0.12 or 1)
	end
	local prot = resistance

	prot = prot - penetration

	if plate.NeedPunch then
		if org.owner:IsPlayer() and org.alive and dmgInfo:IsDamageType(DMG_BUCKSHOT + DMG_BULLET) then
			org.owner:ViewPunch(AngleRand(-30, 30))
			
			org.owner:EmitSound("homigrad/physics/shield/bullet_hit_shield_0"..math.random(7)..".wav", 80, math.random(95, 105))

			org.owner:AddTinnitus(3, true)
			net.Start("AddFlash")
				net.WriteVector(hg.eye(org.owner) + org.owner:GetForward() * 3)
				net.WriteFloat(3)
				net.WriteInt(100, 20)
			net.Send(org.owner)

			hg.ExplosionDisorientation(org.owner, 6, 6)

			hg.organism.input_list.spine3(org, bone, (dmg/100) * math.Rand(0,0.1), dmgInfo)
			--org.spine3 = org.spine3 + math.Rand(0.05,1) * dmg / 5
		end
	end
	
	ArmorEffect(placement, plate, dmgInfo, org, hit, prot)

    local oldDurability = plate.Durability
    if (isBullet or dmgInfo:IsDamageType(DMG_SLASH))
		and (org.oldPlateDamageInfo != dmgInfo or org.oldPlate != plateKey) then
        org.oldPlateDamageInfo = dmgInfo
        org.oldPlate = plateKey
		local wear = penetration + (isBullet and rawDamage * 0.25 or 0)
		plate.Durability = math.max(plate.Durability - wear * (plate.BalisticMaterial or 1), 0)
		hg.SyncZCityArmorCondition(armor)
    end

	local plateBroken = oldDurability > 0 and plate.Durability <= 0
	if isBullet and (penetration <= resistance or plateBroken) and tryHelmetFlyoff(org, armor, placement, dmgInfo, hit, dir, {
		rawDamage = dmgInfo:GetDamage(),
		modelHit = impact and impact.zcityModelHit,
		plateBroken = plateBroken,
		isBullet = true,
		diameter = bullet and bullet.Diameter,
		ballistic = impact,
	}) then
		if impact and impact.ballisticVersion then
			return {penetrationCost = impact.penetrationBefore, energyCost = impact.energyBefore, stopped = true, armorStopped = true}
		end
		return 1
	end

    if developer:GetBool() and SERVER then
        local attacker = dmgInfo:GetAttacker()
        if IsValid(attacker) and attacker:IsPlayer() and attacker:IsAdmin() then
            attacker:PrintMessage(HUD_PRINTCONSOLE, "\n--// Damage to armor on " .. org.owner:Nick())
			attacker:PrintMessage(HUD_PRINTCONSOLE, "--|| Armor: " .. armor.PrintName .. " | HitBox: " .. tostring(HitBoxName) .. " | Plate: " .. tostring(plateName or "base"))
            attacker:PrintMessage(HUD_PRINTCONSOLE, "--|| OldDur ".. oldDurability ..", Dur ".. plate.Durability ..", Prot ".. prot ..", Dmg ".. dmg ..", Pentr ".. penetration)
            attacker:PrintMessage(HUD_PRINTCONSOLE, "--\\\\ Penetrated? " .. (prot < 1 and "Yes." or "No.") .. "\n\n" )
        end
    end

    if not org.oldDmgInfo or org.oldDmgInfo != dmgInfo then
        org.oldSideLink = armor.SideLinks and armor.SideLinks[HitBoxName] or nil
        armor.nodamagetypeChange = false
    end

    if armor.SideLinks and armor.SideLinks[HitBoxName] != org.oldSideLink then
        armor.nodamagetypeChange = true
    end

	if isBullet and impact and impact.ballisticVersion then
		local stopped = penetration <= resistance
		local remaining = math.max(penetration - resistance, 0)
		local scale = resistance <= 0 and 1 or stopped and 0 or math.Clamp(math.max(penetratedDamageMul,
			remaining / math.max(penetration, 0.01)), 0, 0.95)
		local energyCost = rawDamage * (1 - scale)
		local transfer = math.Clamp(protectionDamageMul * (1 + rawDamage / 100), 0, 1)
		local bluntDamage = transferArmorBlunt(org, placement, plate, energyCost * transfer, stopped, dmgInfo)
		org.oldSideLink = armor.SideLinks and armor.SideLinks[HitBoxName] or nil
		org.oldDmgInfo = dmgInfo
		dmgInfo:SetDamageType(DMG_CLUB)
		dmgInfo:SetDamage(bluntDamage)
		dmgInfo:SetDamageForce(dmgInfo:GetDamageForce() * transfer)

		return {
			penetrationCost = math.min(resistance, penetration),
			energyCost = energyCost,
			stopped = stopped,
			armorStopped = stopped
		}
	end

	if prot < 0 then
        org.oldSideLink = armor.SideLinks and armor.SideLinks[HitBoxName] or nil
        org.oldDmgInfo = dmgInfo
		if isBullet then
			penetratedDamageMul = math.Clamp(math.max(penetratedDamageMul,
				1 - resistance / math.max(penetration, 0.01)), 0, 0.95)
		end
		dmgInfo:ScaleDamage(penetratedDamageMul)
		dmgInfo:SetDamageForce(dmgInfo:GetDamageForce() * penetratedDamageMul )
        if dmgInfo:GetInflictor().bullet then
            dmgInfo:GetInflictor().bullet.Penetration = math.max(dmgInfo:GetInflictor().bullet.Penetration * penetratedDamageMul, 0)
        end
		return
	end
    
    if not org.oldDmgInfo or (org.oldDmgInfo != dmgInfo) or armor.SideLinks and !armor.nodamagetypeChange then
        dmgInfo:SetDamageType(DMG_CLUB)
        dmgInfo:SetDamageForce(dmgInfo:GetDamageForce() * protectionDamageMul)
        dmgInfo:ScaleDamage(protectionDamageMul)
        org.oldDmgInfo = dmgInfo
    end

	return 1
end

if SERVER then
	local HELMET_FLYOFF_MIN_DAMAGE = 4
	local HELMET_FLYOFF_RANDOM_CHANCE = 0.03
	local HELMET_FLYOFF_HEAVY_DAMAGE = 20
	local HELMET_FLYOFF_BREAK_CHANCE = 0.7
	local HELMET_FLYOFF_MODEL_MUL = 1.35
	local HELMET_FLYOFF_MAX_CHANCE = 0.8

	function hg.TryKnockOffZCityHelmet(org, armor, dmgInfo, rawDamage, dir, hitPos, ctx)
		local wearer = org and org.owner
		local holder = IsValid(armor) and armor.WearOwner
		if not IsValid(wearer) or not IsValid(holder) or armor.NoKnockOff then return false end
		if not armor.SlotOccupation or not armor.SlotOccupation[ZC_ARMOR_SLOT_HEAD] or not armor:GetEquiped() then return false end
		if armor.HGKnockOffRoll == dmgInfo then return false end
		armor.HGKnockOffRoll = dmgInfo

		rawDamage = math.max(tonumber(rawDamage) or 0, 0)
		if rawDamage < HELMET_FLYOFF_MIN_DAMAGE and not ctx.plateBroken then return false end

		local mass = math.Clamp(tonumber(armor.CarryMass) or 3, 0.5, 12)
		local severity = math.Clamp((rawDamage - HELMET_FLYOFF_HEAVY_DAMAGE) / 90, 0, 1.5)
		local chance = (HELMET_FLYOFF_RANDOM_CHANCE + severity * 0.4) / math.Clamp(mass / 3, 0.8, 2)
		if ctx.modelHit then chance = chance * HELMET_FLYOFF_MODEL_MUL end
		if ctx.plateBroken then chance = math.max(chance, HELMET_FLYOFF_BREAK_CHANCE) end
		if math.Rand(0, 1) > math.Clamp(chance, 0, HELMET_FLYOFF_MAX_CHANCE) then return false end

		local launchDir = isvector(dir) and dir:GetNormalized() or vector_origin
		if launchDir:LengthSqr() < 0.5 then launchDir = dmgInfo:GetDamageForce():GetNormalized() end
		if launchDir:LengthSqr() < 0.5 then launchDir = VectorRand():GetNormalized() end

		local caliberSpeed = ctx.isBullet and math.Clamp(math.max(tonumber(ctx.diameter) or 0, 0) * 18, 0, 260) or 0
		local speed = math.Clamp((135 + caliberSpeed + rawDamage * 1.7) * math.Clamp(3 / mass, 0.7, 1.4), 120, 650)

		local character = hg.GetCurrentCharacter(wearer)
		local headPos = isvector(hitPos) and hitPos or wearer:GetPos()
		if IsValid(character) then
			local bone = character:LookupBone("ValveBiped.Bip01_Head1")
			local matrix = bone and character:GetBoneMatrix(bone)
			if matrix then headPos = matrix:GetTranslation() end
		end

		local inherited = wearer.GetVelocity and wearer:GetVelocity() or vector_origin
		local velocity = inherited + launchDir * speed + vector_up * math.Clamp(45 + caliberSpeed * 0.2, 45, 100)
		local startPos = headPos + launchDir * 6

		armor:Unwear(holder)
		timer.Simple(0.02, function()
			if not IsValid(armor) or armor:GetEquiped() then return end
			armor:SetPos(startPos)
			local phys = armor:GetPhysicsObject()
			if not IsValid(phys) then return end
			phys:Wake()
			phys:SetVelocity(velocity)
			phys:AddAngleVelocity(VectorRand() * speed * 0.6)
		end)

		local sparks = EffectData()
		sparks:SetOrigin(headPos)
		sparks:SetNormal(-launchDir)
		sparks:SetMagnitude(2)
		sparks:SetScale(1)
		sparks:SetRadius(6)
		util.Effect("Sparks", sparks, true, true)

		if hg.ApplyHelmetFlyoffWhip then
			hg.ApplyHelmetFlyoffWhip(wearer, dmgInfo, ctx.ballistic, rawDamage, speed, headPos, launchDir)
		end

		return true, speed
	end

	function hg.ProcessZCityArmorModelHit(hit, damage, forceAmount, direction, shot)
		local armor, wearer, organ = hit.zcityArmor, hit.wearer, hit.organ
		if not IsValid(armor) or not IsValid(wearer) or not organ then return end
		local org = wearer.organism or IsValid(hit.body) and hit.body.organism
		if not org then return end
		if not org.owner then org.owner = wearer end
		if istable(shot) and istable(shot.EquipmentHits) then shot.EquipmentHits[hit.armorKey] = true end
		local damageType = shot and shot.DamageType or DMG_BULLET
		local isBulletType = bit.band(damageType, DMG_BULLET + DMG_BUCKSHOT) ~= 0
		if not isBulletType and not (armor.SlotOccupation and armor.SlotOccupation[ZC_ARMOR_SLOT_HEAD]) then return end

		local dir = isvector(direction) and direction:GetNormalized() or vector_origin
		local energy = math.max(tonumber(damage) or 0, 0.01)
		local penetration = math.max(tonumber(shot and shot.Penetration) or energy / 2, 0.01)
		local source = istable(shot) and (shot.HG_IsBullet and shot or shot.bullet) or nil
		local inflictor = istable(source) and (IsValid(source.Inflictor) and source.Inflictor or IsValid(source.Shooter) and source.Shooter)
			or istable(shot) and IsValid(shot.Inflictor) and shot.Inflictor or nil

		local dmgInfo = DamageInfo()
		dmgInfo:SetAttacker(istable(source) and IsValid(source.Shooter) and source.Shooter or game.GetWorld())
		dmgInfo:SetInflictor(inflictor or game.GetWorld())
		dmgInfo:SetDamage(energy)
		dmgInfo:SetDamageType(damageType)
		dmgInfo:SetDamagePosition(hit.position)
		dmgInfo:SetDamageForce(isvector(forceAmount) and forceAmount or dir * math.max(tonumber(forceAmount) or energy, 0.01))

		if not isBulletType then
			if not tryHelmetFlyoff(org, armor, hit.placement, dmgInfo, hit.position, dir, {rawDamage = energy, modelHit = true}) then return end
			return {scale = 0, penetration = 0, stopped = true, material = MAT_METAL}
		end

		local impact = {
			zcityModelHit = true,
			ballisticVersion = 1,
			pierceSoftArmor = hg.BulletPiercesSoftArmor and hg.BulletPiercesSoftArmor(nil, shot) or nil,
			entity = hit.body,
			bullet = source,
			rawDamage = energy,
			rawDamageType = damageType,
			initialEnergy = energy,
			energy = energy,
			energyBefore = energy,
			initialPenetration = penetration,
			penetrationBefore = penetration,
			hitPos = hit.position,
			normal = hit.normal,
			layerIndex = 1,
		}

		local previousBullet = inflictor and inflictor.bullet
		if inflictor and istable(source) and source.HG_IsBullet then inflictor.bullet = source end
		local result = protec(org, organ[2] or 0, energy / 25, dmgInfo, hit.placement, hit.box[6], dir * penetration, hit.position, false, impact, organ)
		if inflictor and inflictor.bullet == source then inflictor.bullet = previousBullet end

		if not istable(result) then return end
		if result.stopped then
			return {scale = 0, penetration = 0, penetrationCost = result.penetrationCost, stopped = true, material = MAT_METAL}
		end
		return {
			scale = math.Clamp((energy - (result.energyCost or 0)) / energy, 0, 1),
			penetration = math.max(penetration - (result.penetrationCost or 0), 0),
			penetrationCost = result.penetrationCost,
			stopped = false,
			material = MAT_METAL,
		}
	end
end

hg.organism = hg.organism or {}
hg.organism.input_list = hg.organism.input_list or {}

function hg.organism:AddArmorInputList(strName, nPlacement)
    hg.organism.armor_hitbox_sets = hg.organism.armor_hitbox_sets or {}
    hg.organism.armor_hitbox_sets[strName] = true
    hg.organism.input_list[strName] = function(org, bone, dmg, dmgInfo, ...)
        local protect = protec(org, bone, dmg, dmgInfo, nPlacement, ...)
        return protect
    end
end

load_from_armor_file = false
local function loadArmor() 
    local path = "homigrad/equipment_system/entities/"
    local files = file.Find(path.."*.lua", "LUA")
    for k,v in ipairs(files) do
        load_from_armor_file = true
        AddCSLuaFile(path .. v)
        include(path .. v)
    end
    hook.Run("hg/armor/registered")
end

hook.Add("HG_BaseHitBoxSetLoaded","LoadArmor",function() 
    load_from_armor_file = true 
    loadArmor() 
end)

hook.Add("Initialize", "init-atts", loadArmor)

hook.Add("InitPostEntity","RemoveMeLoadArmor",function()
    hook.Remove("Think","RemoveMeLoadArmor")
    if !HG_BaseHitBoxSetLoaded then return end 
    loadArmor()
end)

--\\ concommands

    concommand.Add("hg_eqipment_enable", function(ply, cmd, args)
        if !IsValid(ply) then return end
        if !ply:Alive() or !ply.organism or ply.organism.otrub then return end
        if !args[1] or !tonumber(args[1]) then return end
        local Equipment = ply:GetNetVar("zc_equipment", {})
        if not Equipment[tonumber(args[1])] then return end
        local Equip = Entity(Equipment[tonumber(args[1])])
        if !IsValid(Equip) then return end

        if Equip.Enable then
            Equip:Enable(ply)
        end
    end)

--//
