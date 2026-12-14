util.AddNetworkString("hg_add_equipment")
util.AddNetworkString("hg_drop_equipment")
util.AddNetworkString("hg_toggle_visor")

local syncLinkedArmor

local armorBreakShotRanges = {
	head = {40, 80},
	face = {40, 80},
	visor = {40, 80},
	helmet_jaw = {40, 80},
	helmet_ears = {40, 80},
	default = {20, 50}
}

local armorBrokenProtectionRange = {0.1, 0.2}
local BROKEN_ARMOR_LIFE_MUL = 0.18
local BROKEN_ARMOR_WORLD_HITS = {2, 5}
local armorBreakSound = "rem_armorbreak.mp3"
local armorBreakSoundLevel = 160
local armorBreakSoundVolume = 2

local DEFAULT_HELMET_DURABILITY = 27
local DEFAULT_HELMET_BREAK_THRESHOLD = 65
local DEFAULT_HELMET_ABSORB_MULTIPLIER = 0.2
local DEFAULT_HELMET_DURABILITY_DAMAGE_MUL = 5
local RAGDOLL_HEAD_IMPACT_SPEED_THRESHOLD = 170
local DEFAULT_VEST_HEALTH = 1.5
local DEFAULT_VEST_HEALTH_DAMAGE_MUL = 0.01
local DEFAULT_VEST_WORN_THRESHOLD = 0.25
local ARMOR_WEAR_STAGES = 3

local ARMOR_DAMAGE_TAKEN_MUL = 0.5
local MIN_KNOCKOFF_DAMAGE = 25
local MIN_RANDOM_KNOCKOFF_DAMAGE = 4
local HELMET_RANDOM_KNOCKOFF_CHANCE = 0.03

local function IsDurabilityArmor(placement, armorData)
	if armorData and armorData.durabilityArmor ~= nil then return armorData.durabilityArmor end
	return placement == "head" or placement == "face"
end

local function DamageArmorRegion(owner, armor, placement, armorData, hitPos, rawDmg, character)
	owner.armors_regions = owner.armors_regions or {}
	owner.armors_regions[armor] = owner.armors_regions[armor] or {}

	character = IsValid(character) and character or owner
	local localPos = WorldToLocal(hitPos, angle_zero, character:GetPos(), character:GetAngles())
	local region
	if placement == "torso" then
		region = localPos.x >= 0 and "front" or "back"
		if math.abs(localPos.y) > 7 then region = localPos.y >= 0 and "left" or "right" end
	else
		region = localPos.x >= 0 and "front" or "back"
		if math.abs(localPos.y) > 3 then region = localPos.y >= 0 and "left" or "right" end
	end

	local maxDurability = (armorData and armorData.regionDurability) or (placement == "torso" and 100 or 70)
	local durability = owner.armors_regions[armor][region] or maxDurability
	durability = math.max(durability - rawDmg * (armorData and armorData.regionDamageMul or ARMOR_DAMAGE_TAKEN_MUL), 0)
	owner.armors_regions[armor][region] = durability

	return region, durability / maxDurability
end

local function getArmorShotRange(equipment)
	local placement = hg.GetArmorPlacement(equipment)
	local range = armorBreakShotRanges[placement] or armorBreakShotRanges.default
	local armorData = placement and hg.armor[placement] and hg.armor[placement][equipment]
	if armorData and armorData.breakShotRange then return armorData.breakShotRange[1], armorData.breakShotRange[2] end

	return range[1], range[2]
end

function hg.GetArmorBreakShotCount(equipment)
	local minShots, maxShots = getArmorShotRange(equipment)

	return math.random(minShots, maxShots)
end

local function getBrokenArmorProtectionMul()
	return math.Rand(armorBrokenProtectionRange[1], armorBrokenProtectionRange[2])
end

function hg.GetBrokenArmorProtectionMul()
	return getBrokenArmorProtectionMul()
end

local function GetArmorWear(owner, armor, placement)
	if owner.armors_broken and owner.armors_broken[armor] then return 1 end
	local armorData = hg.armor[placement] and hg.armor[placement][armor]
	if IsDurabilityArmor(placement, armorData) then
		local baseDurability = hg.GetArmorMaxCondition(owner, placement, armor)
		local current = (owner.armors_durability and owner.armors_durability[armor]) or baseDurability
		return 1 - math.Clamp(current / baseDurability, 0, 1)
	else
		local maxHealth = hg.GetArmorMaxCondition(owner, placement, armor)
		local current = (owner.armors_health and owner.armors_health[armor]) or maxHealth
		return 1 - math.Clamp(current / maxHealth, 0, 1)
	end
end

local function SyncArmorWear(owner, armor, placement)
	if not IsValid(owner) then return end
	local ply = owner:IsPlayer() and owner or (hg.RagdollOwner and hg.RagdollOwner(owner)) or owner
	if not IsValid(ply) then return end

	local wear = GetArmorWear(owner, armor, placement)
	ply:SetNWFloat("ArmorWear" .. armor, wear)

	local rag = hg.GetCurrentCharacter(owner)
	if IsValid(rag) and rag:IsRagdoll() and rag ~= ply then
		rag:SetNWFloat("ArmorWear" .. armor, wear)
	end
end
hg.SyncArmorWear = SyncArmorWear

local function PlayArmorWearStageSound(owner, armor, placement)
	if not IsValid(owner) then return end
	local wear = GetArmorWear(owner, armor, placement)
	local stage = math.Clamp(math.ceil(wear * ARMOR_WEAR_STAGES), 0, ARMOR_WEAR_STAGES)
	owner.armors_wear_stage = owner.armors_wear_stage or {}
	local lastStage = owner.armors_wear_stage[armor] or 0
	if stage > lastStage and stage < ARMOR_WEAR_STAGES then
		hg.PlayArmorBreakSound(owner)
	end
	owner.armors_wear_stage[armor] = stage
end

local function markArmorBroken(owner, equipment, mul)
	if not IsValid(owner) then return end

	owner.armors_broken = owner.armors_broken or {}
	owner.armors_broken_mul = owner.armors_broken_mul or {}
	owner.armors_broken[equipment] = true
	owner.armors_broken_mul[equipment] = mul or owner.armors_broken_mul[equipment] or getBrokenArmorProtectionMul()
end

local function ResetBrokenArmorLife(owner, equipment, placement, armorData)
	if IsDurabilityArmor(placement, armorData) then
		owner.armors_durability = owner.armors_durability or {}
		owner.armors_durability[equipment] = math.max(hg.GetArmorMaxCondition(owner, placement, equipment) * BROKEN_ARMOR_LIFE_MUL, 1)
	else
		owner.armors_health = owner.armors_health or {}
		owner.armors_health[equipment] = math.max(hg.GetArmorMaxCondition(owner, placement, equipment) * BROKEN_ARMOR_LIFE_MUL, 0.05)
	end
	owner.armors_shots = owner.armors_shots or {}
	owner.armors_shots[equipment] = nil
end

function hg.SetArmorBrokenEntity(ent)
	if not IsValid(ent) then return end
	local wasBroken = ent.broken or ent:GetNWBool("ArmorBroken", false)

	ent.broken = true
	ent:SetNWBool("ArmorBroken", true)
	ent:SetNWFloat("ArmorWear", 1)
	ent.brokenProtectionMul = ent.brokenProtectionMul or getBrokenArmorProtectionMul()
	if wasBroken then return end

	local equipment = ent.name or string.Replace(ent:GetClass(), "ent_armor_", "")
	local placement = hg.GetArmorPlacement(equipment)
	local armorData = placement and hg.armor[placement] and hg.armor[placement][equipment]
	if armorData then
		if IsDurabilityArmor(placement, armorData) then
			ent.armorDurability = math.max(hg.GetArmorMaxCondition(ent, placement, equipment) * BROKEN_ARMOR_LIFE_MUL, 1)
		else
			ent.armorHealth = math.max(hg.GetArmorMaxCondition(ent, placement, equipment) * BROKEN_ARMOR_LIFE_MUL, 0.05)
		end
	end
	ent.brokenHitsLeft = math.random(BROKEN_ARMOR_WORLD_HITS[1], BROKEN_ARMOR_WORLD_HITS[2])
end

function hg.SetArmorUnusableEntity(ent)
	if not IsValid(ent) or ent:GetNWBool("ArmorUnusable", false) then return false end

	hg.SetArmorBrokenEntity(ent)
	ent.unusable = true
	ent.brokenHitsLeft = nil
	ent.armorHealth = 0
	ent.armorDurability = 0
	ent:SetNWBool("ArmorUnusable", true)
	ent:SetNWFloat("ArmorWear", 1)
	return true
end

function hg.PlayArmorBreakSound(ent)
	if not IsValid(ent) then return end

	sound.Play(armorBreakSound, ent:GetPos(), armorBreakSoundLevel, 100, armorBreakSoundVolume)
end

local function getArmorDropTransform(ent, equipment, pos)
	if not IsValid(ent) then return pos or vector_origin, angle_zero end

	local placement = hg.GetArmorPlacement(equipment)
	local armorData = placement and hg.armor[placement] and hg.armor[placement][equipment]
	if not armorData then return pos or ent:GetPos(), ent:GetAngles() end

	local bone = ent:LookupBone(armorData.bone or "")
	local matrix = bone and (hg.GetIKBoneMatrix and hg.GetIKBoneMatrix(ent, bone) or ent:GetBoneMatrix(bone))
	if not matrix then return pos or ent:GetPos(), ent:GetAngles() end

	local bonePos = matrix:GetTranslation()
	local boneAng = matrix:GetAngles()
	local dropPos, dropAng = LocalToWorld(armorData[3] or vector_origin, armorData[4] or angle_zero, bonePos, boneAng)

	return pos or dropPos, dropAng
end

local function getArmorDropVelocity(dmgInfo, ent)
	local force = dmgInfo and dmgInfo:GetDamageForce()
	if force and force:LengthSqr() > 0 then
		force = force:GetNormalized() * math.Clamp(force:Length() * 0.02, 100, 250)
		force.z = force.z + 35
		return force
	end

	local direction = VectorRand()
	local attacker = dmgInfo and dmgInfo:GetAttacker()
	if IsValid(attacker) and IsValid(ent) then
		direction = ent:WorldSpaceCenter() - attacker:WorldSpaceCenter()
	end
	direction.z = math.abs(direction.z) + 0.35

	return direction:GetNormalized() * math.random(125, 225)
end

function hg.ArmorRequirementSatisfied(ent, req)
	if not req then return true end
	if not IsValid(ent) or not istable(ent.armors) then return false end

	if isstring(req) then
		local placement = hg.GetArmorPlacement(req)
		return placement and ent.armors[placement] == req or false
	end
	if not istable(req) or not isstring(req.placement) then return false end

	local equipped = ent.armors[req.placement]
	if not equipped then return false end
	if req.armor then return equipped == req.armor end
	if req.anyOf then return req.anyOf[equipped] == true or table.HasValue(req.anyOf, equipped) end
	return true
end

local function DropDependentArmorRecursive(ply, basePlacement, baseArmor, visited)
	visited = visited or {}
	if visited[baseArmor] then return end
	visited[baseArmor] = true

	if not istable(ply.armors) then return end

	for depPlacement, depArmor in pairs(ply.armors) do
		if depArmor == baseArmor then continue end
		local depData = hg.armor[depPlacement] and hg.armor[depPlacement][depArmor]
		if not depData then continue end

		local req = depData.requireEquipped or depData.requiresArmor or depData.requiredArmor
		if not req then continue end

		if not hg.ArmorRequirementSatisfied(ply, req) then
			hg.DropArmorForce(ply, depArmor)
			DropDependentArmorRecursive(ply, depPlacement, depArmor, visited)
		end
	end
end

local function IsArmorBreakProtected(ent, equipment)
	if not IsValid(ent) then return false end
	if ent:IsNPC() and ent:GetClass() == "npc_combine_s" then return true end

	local ply = ent:IsPlayer() and ent or (ent:IsRagdoll() and hg.RagdollOwner(ent))
	if not IsValid(ply) then return false end
	if ply.PlayerClassName == "Gordon" then return equipment ~= "gordon_helmet" end
	if ply.PlayerClassName == "Combine" or ply.PlayerClassName == "Metrocop" or ply.PlayerClassName == "furry" then return true end
	return false
end

function hg.EmitArmorDestroyEffects(ent, pos)
	if not IsValid(ent) and not isvector(pos) then return end
	pos = pos or ent:WorldSpaceCenter()

	local effect = EffectData()
	effect:SetOrigin(pos)
	effect:SetMagnitude(3)
	effect:SetScale(1.5)
	effect:SetRadius(28)
	util.Effect("Sparks", effect, true, true)
	util.Effect("GlassImpact", effect, true, true)
	if IsValid(ent) then hg.PlayArmorBreakSound(ent) end
end

function hg.DestroyArmor(ent, equipment, pos)
	if not IsValid(ent) or not ent.armors then return false end
	local placement = hg.GetArmorPlacement(equipment)
	if not placement or ent.armors[placement] ~= equipment then return false end

	if not isvector(pos) or pos:LengthSqr() <= 0 then pos = nil end
	local effectPos = getArmorDropTransform(ent, equipment, pos)
	hg.EmitArmorDestroyEffects(ent, effectPos)
	ent.armors[placement] = nil

	local stateTables = {
		ent.armors_shots,
		ent.armors_health,
		ent.armors_durability,
		ent.armors_regions,
		ent.armors_broken,
		ent.armors_broken_mul,
		ent.armors_wear_stage,
		ent.armor_states
	}
	for _, states in pairs(stateTables) do
		if states then states[equipment] = nil end
	end
	ent:SetNWFloat("ArmorWear" .. equipment, 0)

	local armorData = hg.armor[placement] and hg.armor[placement][equipment]
	if armorData and armorData.voice_change and eightbit and eightbit.EnableEffect and ent.UserID then
		eightbit.EnableEffect(ent:UserID(), ent.PlayerClassName == "furry" and eightbit.EFF_PROOT or 0)
	end

	local ply = ent:IsPlayer() and ent or (ent:IsRagdoll() and hg.RagdollOwner(ent))
	syncLinkedArmor(ent)
	if IsValid(ply) then DropDependentArmorRecursive(ply, placement, equipment) end
	return true
end

local function ApplyHelmetKnockoffTrauma(owner, dmgInfo, ballistic, rawDamage, transfer)
	if not IsValid(owner) then return end

	local target
	if owner:IsPlayer() then
		target = owner
	elseif hg.RagdollOwner then
		target = hg.RagdollOwner(owner)
	end
	local org = owner.organism
	if IsValid(target) then org = target.organism or org end
	if not org or org.godmode or org.alive == false then return end

	local damage = math.max(tonumber(rawDamage) or 0, dmgInfo and dmgInfo:GetDamage() or 0)
	local force = dmgInfo and dmgInfo:GetDamageForce()
	local impactSeverity = math.Clamp(damage / 35, 0, 1.25)
	if isvector(force) then
		impactSeverity = math.max(impactSeverity, math.Clamp(force:Length() / 3200, 0, 1.1))
	end

	local isBullet = dmgInfo and dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT)
	local bullet = ballistic and ballistic.bullet or ballistic
	local inflictor = dmgInfo and dmgInfo:GetInflictor()
	if not bullet and IsValid(inflictor) then bullet = inflictor.bullet end
	if isBullet then
		local energy = math.max(
			tonumber(ballistic and ballistic.energyBefore) or 0,
			tonumber(ballistic and ballistic.KineticEnergy) or 0,
			tonumber(bullet and bullet.KineticEnergy) or 0
		)
		if energy > 0 then
			impactSeverity = math.max(impactSeverity, math.Clamp(math.sqrt(energy / 2000) * 0.85, 0, 1.35))
		end
	end
	local traumaTransfer = transfer or 1
	impactSeverity = math.Clamp(impactSeverity, 0, 1.35) * traumaTransfer

	if IsValid(target) and target:IsPlayer() and target:Alive() and target.ViewPunch then
		local punchScale = math.Clamp(0.95 + impactSeverity * 0.18, 0.95, 1.2) * traumaTransfer
		target:ViewPunch(Angle(math.Rand(-8.5, -5.5), math.Rand(-5.5, 5.5), math.Rand(-2.5, 2.5)) * punchScale)
	end

	local disorientation = math.Clamp(0.18 + impactSeverity * 0.12, 0.18, 0.38) * traumaTransfer
	org.disorientation = math.min((org.disorientation or 0) + disorientation, 1.5)
	if isBullet and hg.organism and hg.organism.module and hg.organism.module.concussion and hg.organism.module.concussion.AddConcussion then
		local concussion = math.Clamp(0.12 + impactSeverity * 0.65, 0.12, 1.2) * traumaTransfer
		hg.organism.module.concussion.AddConcussion(org, concussion, math.Clamp(5 + concussion * 12, 5, 25))
	end

	if IsValid(org.owner) then org.owner.fullsend = true end
end

local HELMET_FLYOFF_REF_SPEED = 400
local HELMET_FLYOFF_NECK_INPUT = 0.0126

function hg.ApplyHelmetFlyoffWhip(owner, dmgInfo, ballistic, rawDamage, speed, pos, dir)
	if not IsValid(owner) then return end

	local whip = math.Clamp((tonumber(speed) or 0) / HELMET_FLYOFF_REF_SPEED, 0.1, 1.6)
	ApplyHelmetKnockoffTrauma(owner, dmgInfo, ballistic, rawDamage, math.min(whip, 1.2))

	local target = owner:IsPlayer() and owner or hg.RagdollOwner and hg.RagdollOwner(owner)
	local org = IsValid(target) and target.organism or owner.organism
	if not org or org.godmode or org.alive == false then return end

	local damage = math.Clamp(tonumber(rawDamage) or 0, 0, 120) * whip
	org.painadd = (org.painadd or 0) + damage * 0.25
	org.hurt = (org.hurt or 0) + damage * 0.006
	if IsValid(org.owner) then org.owner.fullsend = true end

	local neck = hg.organism and hg.organism.input_list and hg.organism.input_list.spine3
	if not neck then return end
	local attacker = dmgInfo and dmgInfo:GetAttacker()
	local source = IsValid(attacker) and attacker or game.GetWorld()
	local info = DamageInfo()
	info:SetAttacker(source)
	info:SetInflictor(source)
	info:SetDamage(damage)
	info:SetDamageType(DMG_CLUB)
	info:SetDamagePosition(isvector(pos) and pos or owner:GetPos())
	info:SetDamageForce(isvector(dir) and dir * damage or vector_origin)
	neck(org, 0, damage * HELMET_FLYOFF_NECK_INPUT, info)
end

function hg.BreakArmor(ent, equipment, pos, dmgInfo)
	if not IsValid(ent) then return false end
	if IsArmorBreakProtected(ent, equipment) then return false end
	if not ent.armors or not table.HasValue(ent.armors, equipment) then return false end
	local placement = hg.GetArmorPlacement(equipment)
	if ent.armors_broken and ent.armors_broken[equipment] then
		local brokenMul = ent.armors_broken_mul and ent.armors_broken_mul[equipment] or getBrokenArmorProtectionMul()
		local equipmentEnt = hg.DropArmorForce(ent, equipment, pos, nil, getArmorDropVelocity(dmgInfo, ent), brokenMul)
		if placement == "head" then ApplyHelmetKnockoffTrauma(ent, dmgInfo, nil, dmgInfo and dmgInfo:GetDamage()) end
		if not IsValid(equipmentEnt) then return hg.DestroyArmor(ent, equipment, pos) end
		hg.SetArmorUnusableEntity(equipmentEnt)
		hg.EmitArmorDestroyEffects(equipmentEnt)
		return true
	end

	local brokenMul = ent.armors_broken_mul and ent.armors_broken_mul[equipment] or getBrokenArmorProtectionMul()
	ent.armors_shots = ent.armors_shots or {}
	ent.armors_health = ent.armors_health or {}
	markArmorBroken(ent, equipment, brokenMul)
	local armorData = placement and hg.armor[placement] and hg.armor[placement][equipment]
	if armorData then ResetBrokenArmorLife(ent, equipment, placement, armorData) end
	SyncArmorWear(ent, equipment, placement)

	hg.PlayArmorBreakSound(ent)

	local equipmentEnt = hg.DropArmorForce(ent, equipment, pos, nil, getArmorDropVelocity(dmgInfo, ent), brokenMul)

	if placement == "head" or placement == "face" then
		sound.Play("physics/glass/glass_sheet_break1.wav", isvector(pos) and pos or ent:GetPos(), 120, 100)
		local target = ent:IsPlayer() and ent or hg.RagdollOwner and hg.RagdollOwner(ent)
		if IsValid(target) and target:IsPlayer() and target:Alive() then
			if placement == "face" then target:ViewPunch(AngleRand(-6, 6)) end
			target:AddTinnitus(0.5, true)
		end
	end

	ent.armors_shots[equipment] = nil
	ent.armors_health[equipment] = nil
	if ent.armors_broken then
		ent.armors_broken[equipment] = nil
	end
	if ent.armors_broken_mul then
		ent.armors_broken_mul[equipment] = nil
	end

	if placement == "head" then ApplyHelmetKnockoffTrauma(ent, dmgInfo, nil, dmgInfo and dmgInfo:GetDamage()) end
	if not IsValid(equipmentEnt) then return true end

	hg.SetArmorBrokenEntity(equipmentEnt)
	hg.PlayArmorBreakSound(equipmentEnt)

	return true
end

syncLinkedArmor = function(ent)
	if not IsValid(ent) then return end

	ent:SyncArmor()

	if not ent:IsRagdoll() then return end

	local owner = hg.RagdollOwner(ent)
	if not IsValid(owner) and IsValid(ent.zcnpc_npc) and ent.zcnpc_npc.zcnpc_rag == ent then
		owner = ent.zcnpc_npc
	end
	if not IsValid(owner) then return end

	owner.armors = table.Copy(ent.armors or owner.armors or {})
	owner.armors_shots = table.Copy(ent.armors_shots or owner.armors_shots or {})
	owner.armors_health = table.Copy(ent.armors_health or owner.armors_health or {})
	owner.armors_durability = table.Copy(ent.armors_durability or owner.armors_durability or {})
	owner.armors_regions = table.Copy(ent.armors_regions or owner.armors_regions or {})
	owner.armors_broken = table.Copy(ent.armors_broken or owner.armors_broken or {})
	owner.armors_broken_mul = table.Copy(ent.armors_broken_mul or owner.armors_broken_mul or {})
	owner.armors_wear_stage = table.Copy(ent.armors_wear_stage or owner.armors_wear_stage or {})
	owner.armor_states = table.Copy(ent.armor_states or owner.armor_states or {})
	owner:SyncArmor()
end

function hg.HandleArmorShot(org, placement, armor, dmgInfo, hit, ricochet)
	local owner = org and org.owner

	if not IsValid(owner) then return end
	if ricochet then return end
	if IsArmorBreakProtected(owner, armor) then return end
	if not owner.armors or owner.armors[placement] ~= armor then return end
	if not dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT) then return end
	if owner.armors_broken and owner.armors_broken[armor] then return end

	owner.armors_shots = owner.armors_shots or {}
	owner.armors_shots[armor] = owner.armors_shots[armor] or hg.GetArmorBreakShotCount(armor)
	owner.armors_shots[armor] = owner.armors_shots[armor] - 1

	if owner.armors_shots[armor] <= 0 then
		hg.BreakArmor(owner, armor, hit, dmgInfo)
	end
end

function hg.SetArmorRestrictions(ply, restrictions)
	if not IsValid(ply) then return end
	ply.ArmorRestrictions = restrictions
end

function hg.ClearArmorRestrictions(ply)
	if not IsValid(ply) then return end
	ply.ArmorRestrictions = nil
end


function hg.CanEquipArmorPiece(ply, equipment)
	if IsValid(ply) and isstring(equipment) and hg.GetNewArmorOnPlacement then
		local placement = hg.GetArmorPlacement(string.Replace(equipment, "ent_armor_", ""))
		if placement and IsValid(hg.GetNewArmorOnPlacement(ply, placement)) then
			if ply:IsPlayer() then ply:Notify("Take your other armor off first.", true, "armor_conflict", 3) end
			return false
		end
	end
	if not IsValid(ply) or not ply.ArmorRestrictions or not istable(ply.ArmorRestrictions) then
		return true
	end
	
	local equipName = string.Replace(equipment, "ent_armor_", "")
	local placement = hg.GetArmorPlacement(equipName)
	
	local isRestricted = ply.ArmorRestrictions[equipName] or ply.ArmorRestrictions[placement] or ply.ArmorRestrictions["all"]
	
	return not isRestricted
end

net.Receive("hg_drop_equipment", function(len, ply)
    local equipment = net.ReadString()

    local slot = tonumber(equipment)
    if slot then
        if not ply:Alive() or not ply.organism or ply.organism.otrub then return end

        for _, index in ipairs(ply:GetNetVar("zc_equipment", {})) do
            local equipped = Entity(index)
            if IsValid(equipped) and equipped.SlotOccupation and equipped.SlotOccupation[slot] then
                equipped:Unwear(ply)
                return
            end
        end

        return
    end

    if string.StartWith(equipment, "accessory:") then
        if not ply.organism or not ply.organism.canmove then return end
        local accessoryID = string.sub(equipment, #"accessory:" + 1)
        if hg.Appearance and hg.Appearance.DropAccessory then
            hg.Appearance.DropAccessory(ply, accessoryID)
        end
        return
    end

    if equipment == "hg_flashlight" then
        ply:ConCommand("hg_dropflashlight")
    end

    if equipment == "hg_sling" then
        ply:ConCommand("hg_dropsling")
    end

    if equipment == "hg_brassknuckles" then
        ply:ConCommand("hg_dropkastet")
    end

    if not ply.organism.canmove then return end

    hg.DropArmor(ply, equipment)
end)

net.Receive("hg_toggle_visor", function(_, ply)
	if not IsValid(ply) or not ply:Alive() then return end
	if ply.VisorToggleCD and ply.VisorToggleCD > CurTime() then return end
	if ply.organism and (ply.organism.otrub or not ply.organism.canmove) then return end

	local armor = ply.armors and ply.armors.visor
	local armorData = armor and hg.armor.visor and hg.armor.visor[armor]
	if not armorData or not armorData.toggleableVisor then return end
	if not hg.ArmorRequirementSatisfied(ply, armorData.requireEquipped) then return end

	local lowered = hg.IsVisorLowered(ply, armor, armorData)
	ply.VisorToggleCD = CurTime() + 1
	hg.RunZManipAnim(ply, "visordown", lowered, lowered and 1 or 1.5)

	timer.Simple(0.5, function()
		if not IsValid(ply) or not ply.armors or ply.armors.visor ~= armor then return end
		if not hg.ArmorRequirementSatisfied(ply, armorData.requireEquipped) then return end
		ply.armor_states = ply.armor_states or {}
		ply.armor_states[armor] = ply.armor_states[armor] or {}
		ply.armor_states[armor].lowered = not lowered
		ply:EmitSound(lowered and "glassshield_off.wav" or "glassshield_on.wav", 65, 100, 1, CHAN_ITEM)
		ply:SyncArmor()
	end)
end)

hook.Add("Fake", "SyncArmorToFakeRagdoll", function(ply)
	if not IsValid(ply) or not ply.armors then return end
	ply:SyncArmor()
end)

function hg.GetLegacyNewArmorClass(equipment)
	local key = string.Replace(tostring(equipment), "ent_armor_", "")
	local data = (hg.armor.torso or {})[key] or (hg.armor.head or {})[key]
	local handmade = data and hg.NewArmorByModel and hg.NewArmorByModel[data[2]]
	if handmade and scripted_ents.GetStored(handmade) then return handmade end
	local class = "ent_new_armor_legacy_" .. string.Replace(tostring(equipment), "ent_armor_", "")
	return scripted_ents.GetStored(class) and class or nil
end

function hg.CreateLegacyNewArmor(equipment)
	local class = hg.GetLegacyNewArmorClass(equipment)
	local armor = class and ents.Create(class)
	if not IsValid(armor) then return end
	armor:Spawn()
	return armor
end

hook.Add("OnEntityCreated", "hg/armor/override-old-armor", function(ent)
	if not string.StartWith(ent:GetClass(), "ent_armor_") then return end
	timer.Simple(0, function()
		if not IsValid(ent) or ent.HGKeepOld or ent.broken or ent.unusable then return end
		if ent:GetNWBool("ArmorBroken", false) or ent:GetNWBool("ArmorUnusable", false) then return end
		if ent.placement ~= "torso" and ent.placement ~= "head" then return end
		local armor = hg.CreateLegacyNewArmor(ent.name)
		if not IsValid(armor) then return end
		armor:SetPos(ent:GetPos())
		armor:SetAngles(ent:GetAngles())
		SafeRemoveEntity(ent)
	end)
end)

function hg.RemoveClassArmor(ply, equipment)
	local class = hg.GetLegacyNewArmorClass(equipment)
	local placement = class and hg.GetArmorPlacement(equipment)
	local worn = placement and hg.GetNewArmorOnPlacement(ply, placement)
	if not IsValid(worn) or worn:GetClass() ~= class then return end
	worn:Unwear(ply)
	SafeRemoveEntity(worn)
end

function hg.EquipClassArmor(ply, equipment)
	local class = hg.GetLegacyNewArmorClass(equipment)
	local placement = class and hg.GetArmorPlacement(equipment)
	if not placement then return false end
	local worn = hg.GetNewArmorOnPlacement(ply, placement)
	if IsValid(worn) then
		if worn:GetClass() == class then return true end
		worn:Unwear(ply)
		SafeRemoveEntity(worn)
	end
	local armor = hg.CreateLegacyNewArmor(equipment)
	if not IsValid(armor) then return false end
	if armor:CanWear(ply) then
		armor:Wear(ply)
		return true
	end
	armor:Remove()
	return false
end

local cmbSet = {torso = "cmb_armor", head = "cmb_helmet"}
local metrocopSet = {torso = "metrocop_armor", head = "metrocop_helmet"}
local modelArmorSets = {
	["models/player/combine_soldier.mdl"] = cmbSet,
	["models/player/combine_soldier_prisonguard.mdl"] = cmbSet,
	["models/player/combine_super_soldier.mdl"] = cmbSet,
	["models/player/police.mdl"] = metrocopSet,
	["models/player/police_fem.mdl"] = metrocopSet,
}
local classArmorOwners = {Combine = true, Metrocop = true}

local function removeModelArmor(ply)
	local set = ply.hgModelArmorSet
	ply.hgModelArmorSet = nil
	if not set or not ply.armors then return end
	if ply.armors.torso == set.torso then ply.armors.torso = nil end
	if ply.armors.head == set.head then ply.armors.head = nil end
	hg.RemoveClassArmor(ply, set.head)
	ply:SyncArmor()
end

local function applyModelArmor(ply, set)
	ply.armors = ply.armors or {}
	ply.armors.torso = set.torso
	if set.torso == "cmb_armor" then
		ply.armor_states = ply.armor_states or {}
		ply.armor_states.cmb_armor = {plateMaterial = "titan", plateLevel = 5, plateSides = "all"}
	end
	if not hg.EquipClassArmor(ply, set.head) then ply.armors.head = set.head end
	ply.hgModelArmorSet = set
	ply:SyncArmor()
end

local function modelKey(ply)
	return string.lower(ply:GetModel() or "") .. "#" .. ply:GetSkin()
end

local function revertModelClass(ply)
	ply.hgModelClass = nil
	removeModelArmor(ply)
	if classArmorOwners[ply.PlayerClassName] then ply:SetPlayerClass() end
	if ply.hgModelClassColor then ply:SetPlayerColor(ply.hgModelClassColor) end
	ply.hgModelClassColor = nil
end

local function updateModelArmor(ply)
	local key = modelKey(ply)
	if ply.hgModelArmorModel == key then return end
	ply.hgModelArmorModel = key
	local model = string.lower(ply:GetModel() or "")

	if ply.hgModelClass then revertModelClass(ply) end

	if classArmorOwners[ply.PlayerClassName] then
		ply.hgModelArmorSet = nil
		return
	end

	local set = modelArmorSets[model]
	if ply.hgModelArmorSet == set then return end
	removeModelArmor(ply)
	if set then applyModelArmor(ply, set) end
end

hook.Add("PlayerSpawn", "HG_ModelArmorReset", function(ply)
	ply.hgModelArmorModel = nil
	ply.hgModelArmorSet = nil
	ply.hgModelClass = nil
	ply.hgModelClassColor = nil
end)

local armorClasses = {cmb_armor = "Combine", metrocop_armor = "Metrocop"}

local function wornClassArmor(ply)
	local name = ply.armors and ply.armors.torso
	if armorClasses[name] then return name end

	local worn = hg.GetNewArmorOnPlacement(ply, "torso")
	if not IsValid(worn) then return end
	for armor in pairs(armorClasses) do
		if worn:GetClass() == hg.GetLegacyNewArmorClass(armor) then return armor end
	end
end

local function updateArmorClass(ply)
	local armor = wornClassArmor(ply)
	local class = armor and armorClasses[armor]
	if not class or ply.PlayerClassName == class then return end

	local model = ply:GetModel()
	local skin = ply:GetSkin()
	local fromModel = modelArmorSets[string.lower(model or "")] ~= nil
	if class == "Combine" and fromModel then ply.subClass = hg.CombineModelSubclass(ply) end
	ply.hgModelClassColor = ply:GetPlayerColor()
	ply:SetPlayerClass(class, {bNoEquipment = true})
	if fromModel then
		if string.lower(ply:GetModel() or "") ~= string.lower(model) then ply:SetModel(model) end
		ply:SetSkin(skin)
	end
	ply.hgModelClass = true
	ply.hgModelArmorModel = modelKey(ply)
end

timer.Create("HG_ModelArmor", 0.5, 0, function()
	for _, ply in player.Iterator() do
		if ply:Alive() then
			updateModelArmor(ply)
			updateArmorClass(ply)
		end
	end
end)

function hg.AddArmor(ply, equipment, ent)
    if not IsValid(ply) then return end
	if IsValid(ent) and (ent.unusable or ent:GetNWBool("ArmorUnusable", false)) then
		if ply:IsPlayer() then ply:Notify("This armor is too damaged to wear.", true, "armor_unusable", 3) end
		return false
	end

	if not hg.CanEquipArmorPiece(ply, equipment) then
		if ply:IsPlayer() then
			--ply:ChatPrint("huy")
		end
		return false
	end
	
	local can = hook.Run("CanEquipArmor", ply, equipment)
	
	if(can == false)then
		return nil
	end
	
    if equipment and istable(equipment) then
        for i,equipment1 in pairs(equipment) do
            hg.AddArmor(ply, equipment1)
        end
        return
    end
    equipment = string.Replace(equipment,"ent_armor_","")
    local placement
    for plc, tbl in pairs(hg.armor) do
        placement = tbl[equipment] and tbl[equipment][1] or placement
    end
    
    if not placement then
        print("sh_equipment.lua: no such equipment as: " .. equipment)
        return false
    end
    
    if hg.armor[placement][equipment].whitelistClasses and !hg.armor[placement][equipment].whitelistClasses[ply.PlayerClassName] then return false end

	local itemData = hg.armor[placement][equipment]
	local dep = itemData.requireEquipped or itemData.requiresArmor or itemData.requiredArmor
	if dep and not hg.ArmorRequirementSatisfied(ply, dep) then
		if ply:IsPlayer() then
			ply:Notify("You need a compatible helmet equipped to wear this.", true, "armor_dependency_" .. equipment, 3)
		end
		return false
	end

	if ply:IsPlayer() and (placement == "torso" or placement == "head") and (not ent or ent.Base == "armor_base" and ent.name == equipment and not (ent.broken or ent:GetNWBool("ArmorBroken", false))) then
		local newArmor = hg.CreateLegacyNewArmor(equipment)
		if IsValid(newArmor) then
			local wornNew = not ply.armors[placement] and hg.GetNewArmorOnPlacement(ply, placement)
			if IsValid(wornNew) then wornNew:Unwear(ply) end
			if newArmor:CanWear(ply) then
				newArmor:Wear(ply)
				return true
			end
			newArmor:Remove()
		end
	end

	if placement == "ears" then
		for equippedPlacement, equippedArmor in pairs(ply.armors) do
			local equippedData = hg.armor[equippedPlacement] and hg.armor[equippedPlacement][equippedArmor]
			if equippedData and equippedData.blocksHeadphones then
				if ply:IsPlayer() then
					ply:Notify("This helmet equipment is incompatible with headphones.", true, "armor_headphones_blocked", 3)
				end
				return false
			end
		end
	end

	local swapDropped = false
	local function dropForSwap(equipped)
		if not equipped then return true end
		if swapDropped then ply.DropCD = nil end
		if not hg.DropArmor(ply, equipped) then return false end
		swapDropped = true
		return true
	end

    for plc, arm in pairs(ply.armors) do
        if hg.armor[plc][arm].restricted and table.HasValue(hg.armor[plc][arm].restricted, placement) then
            if not dropForSwap(ply.armors[plc]) then return false end
        end

        if hg.armor[placement][equipment].restricted and table.HasValue(hg.armor[placement][equipment].restricted, plc) then
            if not dropForSwap(ply.armors[plc]) then return false end
        end
    end

    if ply.armors[placement] and ply:IsPlayer() then
        if not dropForSwap(ply.armors[placement]) then return false end
    end
    
    if hg.armor[placement][equipment].AfterPickup then
        hg.armor[placement][equipment].AfterPickup(ply)
    end

    if hg.armor[placement][equipment].voice_change then
        if eightbit and eightbit.EnableEffect and ply.UserID then
            eightbit.EnableEffect(ply:UserID(), eightbit.EFF_MASKVOICE)
        end
    end

	local item = hg.armor[placement][equipment]
	ply:SetNWString("ArmorModel" .. equipment, istable(item.models) and table.Random(item.models) or item.model)

	if ent then
		ent:ApplyData(ply,equipment)
	else
		local mat = istable(item.material) and item.material[1] or item.material
		ply:SetNWString("ArmorMaterials" .. equipment, mat)

		local skin = istable(item.material) and table.Random(item.material) or nil
		if item.skins then
			ply:SetNWInt("ArmorSkins" .. equipment, skin)
		end
	end

	ply.armors_shots = ply.armors_shots or {}
	ply.armor_states = ply.armor_states or {}
	if not ent then
		ply.armor_states[equipment] = itemData.toggleableVisor and {lowered = itemData.defaultLowered ~= false} or nil
	end
	if not (ply.armors_broken and ply.armors_broken[equipment]) then
		ply.armors_shots[equipment] = ply.armors_shots[equipment] or hg.GetArmorBreakShotCount(equipment)
	else
		ply.armors_shots[equipment] = nil
	end

    ply.armors[placement] = equipment
	ply.armors_regions = ply.armors_regions or {}
	if not ent then ply.armors_regions[equipment] = nil end
	ply.armors_wear_stage = ply.armors_wear_stage or {}
	ply.armors_wear_stage[equipment] = ply.armors_broken and ply.armors_broken[equipment] and ARMOR_WEAR_STAGES or 0
	SyncArmorWear(ply, equipment, placement)

    ply:SyncArmor()
    return true
end

function hg.DropArmorForce(ent, equipment, pos, ang, vel, brokenMul)
    if not IsValid(ent) or not ent.armors or not table.HasValue(ent.armors, equipment) then return false end
    local placement
    for plc, tbl in pairs(hg.armor) do
        placement = tbl[equipment] and tbl[equipment][1] or placement
    end

    if not placement then
        print("sh_equipment.lua: no such equipment as: " .. equipment)
        return false
    end
    
    if hg.armor[placement][equipment] then
        local equipmentEnt = ents.Create("ent_armor_" .. equipment)
        if not IsValid(equipmentEnt) then return false end
		equipmentEnt.HGKeepOld = true
        local dropPos, dropAng = getArmorDropTransform(ent, equipment, pos)
        equipmentEnt:Spawn()
        equipmentEnt:SetPos(dropPos)
        equipmentEnt:SetAngles(ang or dropAng)
		equipmentEnt:ReciveData(ent,equipment)
		equipmentEnt.armorState = ent.armor_states and table.Copy(ent.armor_states[equipment] or {}) or nil
		equipmentEnt.shotsLeft = ent.armors_shots and ent.armors_shots[equipment] or nil
		equipmentEnt.armorHealth = ent.armors_health and ent.armors_health[equipment]
		equipmentEnt.armorDurability = ent.armors_durability and ent.armors_durability[equipment]
		equipmentEnt.armorRegions = ent.armors_regions and table.Copy(ent.armors_regions[equipment] or {})
		if brokenMul or ent.armors_broken and ent.armors_broken[equipment] then
			equipmentEnt.brokenProtectionMul = brokenMul or ent.armors_broken_mul and ent.armors_broken_mul[equipment]
			hg.SetArmorBrokenEntity(equipmentEnt)
		end

        if ent:GetNetVar("zableval_masku", false) then
            equipmentEnt.zablevano = true
            ent:SetNetVar("zableval_masku", false)
        end

        local phys = equipmentEnt:GetPhysicsObject()
		if IsValid(phys) and vel then
			phys:SetVelocity(vel)
		end

		if not IsValid(equipmentEnt) then return false end
		ent.armors[placement] = nil
		if ent.armors_shots then
			ent.armors_shots[equipment] = nil
		end
		if ent.armors_broken then
			ent.armors_broken[equipment] = nil
		end
		if ent.armors_broken_mul then
			ent.armors_broken_mul[equipment] = nil
		end
		if ent.armors_durability then
			ent.armors_durability[equipment] = nil
		end
		if ent.armors_health then
			ent.armors_health[equipment] = nil
		end
		if ent.armors_regions then ent.armors_regions[equipment] = nil end
		if ent.armors_wear_stage then ent.armors_wear_stage[equipment] = nil end
		ent:SetNWFloat("ArmorWear" .. equipment, 0)
		if ent.armor_states then ent.armor_states[equipment] = nil end
        
        if hg.armor[placement][equipment].voice_change then
            if eightbit and eightbit.EnableEffect and ent.UserID then
                eightbit.EnableEffect(ent:UserID(), ent.PlayerClassName == "furry" and eightbit.EFF_PROOT or 0)
            end
        end

        syncLinkedArmor(ent)

		if ent:IsPlayer() then
			DropDependentArmorRecursive(ent, placement, equipment)
		end
        
        return equipmentEnt
    end
end

function hg.DropArmor(ply, equipment)
    if not table.HasValue(ply.armors, equipment) then return false end
    
    local placement
    for plc, tbl in pairs(hg.armor) do
        placement = tbl[equipment] and tbl[equipment][1] or placement
    end
    
    if hg.armor[placement][equipment].nodrop then return false end

    if not placement then
        print("sh_equipment.lua: no such equipment as: " .. equipment)
        return false
    end

    if IsValid(ply) and ply.DropCD and ply.DropCD > CurTime() then return false end

	ply:DoAnimationEvent((placement == "head" or placement == "ears" or placement == "face" or placement == "visor" or placement == "helmet_jaw" or placement == "helmet_ears") and ACT_GMOD_GESTURE_MELEE_SHOVE_1HAND or ACT_GMOD_GESTURE_MELEE_SHOVE_2HAND)
	ply:ViewPunch(Angle(1, -2, 1))
	ply.DropCD = CurTime() + 0.35

	local equipmentEnt = hg.DropArmorForce(ply, equipment, ply:EyePos(), ply:EyeAngles(), ply:EyeAngles():Forward() * 150)
	return IsValid(equipmentEnt)
end

-- armorstuff
util.AddNetworkString("AddFlash")
util.AddNetworkString("hg_configure_armor")

local function ConfigureSpawnedArmor(ply, ent)
	if not IsValid(ply) or not ply:IsPlayer() or not IsValid(ent) or ent.HGArmorConfigurator then return end
	if not ent.name or ent:GetClass() ~= "ent_armor_" .. ent.name or not ent.placement or not hg.armor[ent.placement] or not hg.armor[ent.placement][ent.name] then return end
	ent.armorState = ent.armorState or {}
	ent.armorState.quality = ent.armorState.quality or 1
	ent:SetNetVar("ArmorItemState", ent.armorState)
	local maximum = hg.GetArmorMaxCondition(ent, ent.placement, ent.name)
	local data = hg.armor[ent.placement][ent.name]
	if IsDurabilityArmor(ent.placement, data) then ent.armorDurability = maximum else ent.armorHealth = maximum end
	ent.shotsLeft = hg.GetArmorBreakShotCount(ent.name)
	ent:SetNWFloat("ArmorWear", 0)
	ent.HGArmorConfigurator = ply
	ent.HGArmorConfigureUntil = CurTime() + 120
	timer.Simple(0.1, function()
		if not IsValid(ent) or not IsValid(ply) then return end
		net.Start("hg_configure_armor")
			net.WriteEntity(ent)
		net.Send(ply)
	end)
end

hook.Add("PlayerSpawnedSENT", "HGConfigureSpawnedArmor", ConfigureSpawnedArmor)
hook.Add("OnEntityCreated", "HGConfigureCreatedArmor", function(ent)
	if not string.StartWith(ent:GetClass(), "ent_armor_") then return end
	timer.Simple(0.1, function()
		if not IsValid(ent) or not ent.GetCreator then return end
		ConfigureSpawnedArmor(ent:GetCreator(), ent)
	end)
end)

net.Receive("hg_configure_armor", function(_, ply)
	local ent = net.ReadEntity()
	if not IsValid(ent) or ent.HGArmorConfigurator ~= ply or CurTime() > (ent.HGArmorConfigureUntil or 0) then return end
	if ply:GetPos():DistToSqr(ent:GetPos()) > 512 * 512 then return end
	local quality = math.Clamp(net.ReadFloat(), 0.8, 1.2)
	local material = net.ReadString()
	local level = net.ReadString()
	level = tonumber(level) or level
	local sides = net.ReadString()
	local protection = net.ReadFloat()
	local healthMultiplier = net.ReadUInt(3)
	local protectionLevel = net.ReadString()
	protectionLevel = tonumber(protectionLevel) or protectionLevel
	local geometry = {}
	for _, setting in ipairs(hg.ArmorPlateGeometry) do
		local value = net.ReadFloat()
		if value ~= value or value < setting.min or value > setting.max then return end
		geometry[setting.field] = value
	end
	if not hg.ArmorPlateMaterials[material] or not hg.ArmorPlateLevels[level] then return end
	if not hg.ArmorPlateLevels[protectionLevel] and not hg.ArmorProtectionLevels[protectionLevel] then return end
	if sides ~= "none" and sides ~= "front" and sides ~= "back" and sides ~= "both" and sides ~= "all" then return end
	if protection < 0.5 or protection > 2 or healthMultiplier < 1 or healthMultiplier > 5 then return end
	ent.armorState = ent.armorState or {}
	ent.armorState.quality = quality
	ent.armorState.healthMultiplier = healthMultiplier
	ent.armorState.protectionMultiplier = protection
	ent.armorState.protectionLevel = protectionLevel
	if ent.placement == "torso" then
		ent.armorState.plateMaterial = material
		ent.armorState.plateLevel = level
		ent.armorState.plateSides = sides
		for field, value in pairs(geometry) do ent.armorState[field] = value end
		ent.armorState.plateHealth = nil
		ent.armorState.plateHealthBySide = nil
	end
	ent:SetNetVar("ArmorItemState", ent.armorState)
	local maximum = hg.GetArmorMaxCondition(ent, ent.placement, ent.name)
	local data = hg.armor[ent.placement][ent.name]
	if IsDurabilityArmor(ent.placement, data) then ent.armorDurability = maximum else ent.armorHealth = maximum end
	ent.shotsLeft = hg.GetArmorBreakShotCount(ent.name)
	ent:SetNWFloat("ArmorWear", 0)
	local phys = ent:GetPhysicsObject()
	if IsValid(phys) then phys:SetMass(hg.GetArmorMass(ent, ent.placement, ent.name)) end
	ent.HGArmorConfigurator = nil
end)

local ArmorEffect
local function EmitMetalArmorHit(pos, dir, isBullet)
	local sparks = EffectData()
	sparks:SetOrigin(pos)
	sparks:SetNormal(dir)
	sparks:SetMagnitude(2)
	sparks:SetScale(1)
	sparks:SetRadius(6)
	util.Effect("Sparks", sparks, true, true)
	util.Effect("MetalSpark", sparks, true, true)
	local snd = isBullet and ("physics/metal/metal_solid_impact_bullet" .. math.random(4) .. ".wav")
		or ("physics/metal/metal_solid_impact_hard" .. math.random(5) .. ".wav")
	sound.Play(snd, pos, 75, math.random(95, 108), 1)
end

local DamageArmorPlate
local force

local function IsImpactDamage(dmgInfo)
	local dmgType = dmgInfo:GetDamageType()
	return bit.band(dmgType, DMG_CLUB) ~= 0
		or bit.band(dmgType, DMG_CRUSH) ~= 0
		or bit.band(dmgType, DMG_FALL) ~= 0
		or bit.band(dmgType, DMG_SLASH) ~= 0
end

local function DamageArmor(org, placement, armor, dmgInfo, rawDmg)
	local owner = org.owner
	if not IsValid(owner) then return false end
	if IsArmorBreakProtected(owner, armor) then return false end
	if not owner.armors or owner.armors[placement] ~= armor then return false end
	local wasBroken = owner.armors_broken and owner.armors_broken[armor] or false

	local armorData = placement and hg.armor[placement] and hg.armor[placement][armor]
	if not armorData then return false end

	if IsDurabilityArmor(placement, armorData) then
		owner.armors_durability = owner.armors_durability or {}
		local baseDurability = hg.GetArmorMaxCondition(owner, placement, armor)
		local currentDurability = owner.armors_durability[armor] or baseDurability

		local absorbMultiplier = armorData.absorbMultiplier or DEFAULT_HELMET_ABSORB_MULTIPLIER
		local durabilityDamageMul = armorData.durabilityDamageMul or DEFAULT_HELMET_DURABILITY_DAMAGE_MUL
		local damageToArmor = rawDmg * absorbMultiplier * durabilityDamageMul * ARMOR_DAMAGE_TAKEN_MUL

		currentDurability = math.max(0, currentDurability - damageToArmor)
		owner.armors_durability[armor] = currentDurability
		SyncArmorWear(owner, armor, placement)
		PlayArmorWearStageSound(owner, armor, placement)

		local breakThreshold = armorData.breakThreshold or DEFAULT_HELMET_BREAK_THRESHOLD
		if currentDurability <= 0 or rawDmg >= breakThreshold * 1.5 then
			hg.BreakArmor(owner, armor, dmgInfo and dmgInfo:GetDamagePosition(), dmgInfo)
			return true, wasBroken
		end
		return false
	end

	owner.armors_health = owner.armors_health or {}
	local currentHealth = owner.armors_health[armor] or hg.GetArmorMaxCondition(owner, placement, armor)

	local healthDamageMul = armorData.healthDamageMul or DEFAULT_VEST_HEALTH_DAMAGE_MUL
		currentHealth = math.max(0, currentHealth - rawDmg * healthDamageMul * ARMOR_DAMAGE_TAKEN_MUL)
		owner.armors_health[armor] = currentHealth
		SyncArmorWear(owner, armor, placement)
		PlayArmorWearStageSound(owner, armor, placement)

	local wornThreshold = wasBroken and 0 or (armorData.wornThreshold or DEFAULT_VEST_WORN_THRESHOLD)
	if currentHealth <= wornThreshold then
		hg.BreakArmor(owner, armor, dmgInfo and dmgInfo:GetDamagePosition(), dmgInfo)
		return true, wasBroken
	end

	return false
end

local function GetArmorImpactDamageScale(owner, armor, armorData, dmgType, placement, hitPos)
	local ballistic, melee, stab = hg.GetArmorProtection(owner, placement, armor, hitPos)
	local isSharp = bit.band(dmgType, DMG_SLASH) ~= 0
	local isClub = bit.band(dmgType, DMG_CLUB) ~= 0 or bit.band(dmgType, DMG_GENERIC) ~= 0
	local isPhysics = bit.band(dmgType, DMG_CRUSH) ~= 0 or bit.band(dmgType, DMG_FALL) ~= 0
	local protection = math.max(isSharp and stab or (isClub or isPhysics) and melee or ballistic, 0)
	local damageScale

	if isSharp then
		damageScale = armorData.sharpDamageScale or math.Clamp(0.9 - protection / 3.3, 0.015, 0.9)
	elseif isPhysics then
		damageScale = armorData.crushFallDamageScale or armorData.impactDamageScale or math.Clamp(0.78 - protection / 24, 0.06, 0.78)
	elseif isClub then
		damageScale = armorData.impactDamageScale or math.Clamp(0.78 - protection / 26, 0.1, 0.78)
	else
		damageScale = 1
	end

	local brokenMul = owner.armors_broken_mul and owner.armors_broken_mul[armor] or 1
	local broken = owner.armors_broken and owner.armors_broken[armor]
	if broken then
		damageScale = 1 - (1 - damageScale) * math.Clamp(brokenMul, 0, 1)
	else
		local maximum = hg.GetArmorMaxCondition(owner, placement, armor)
		local condition
		if IsDurabilityArmor(placement, armorData) then
			condition = (owner.armors_durability and owner.armors_durability[armor] or maximum) / maximum
		else
			condition = (owner.armors_health and owner.armors_health[armor] or maximum) / maximum
		end
		damageScale = 1 - (1 - damageScale) * math.Clamp(condition, 0, 1)
	end

	return damageScale, protection, isSharp
end

local function GetEquippedArmorCondition(owner, armor, placement, armorData)
	if owner.armors_broken and owner.armors_broken[armor] then
		return math.Clamp(owner.armors_broken_mul and owner.armors_broken_mul[armor] or getBrokenArmorProtectionMul(), 0.05, 1)
	end
	if IsDurabilityArmor(placement, armorData) then
		local maximum = hg.GetArmorMaxCondition(owner, placement, armor)
		return math.Clamp((owner.armors_durability and owner.armors_durability[armor] or maximum) / maximum, 0, 1)
	end
	local maximum = hg.GetArmorMaxCondition(owner, placement, armor)
	return math.Clamp((owner.armors_health and owner.armors_health[armor] or maximum) / maximum, 0, 1)
end

local function GetArmorBallisticResistance(owner, placement, armor, armorData, protection, direction, normal)
	local incidence = isvector(normal) and math.abs(direction:Dot(normal)) or 1
	local condition = GetEquippedArmorCondition(owner, armor, placement, armorData)

	return math.max(protection, 0) * condition * math.Clamp(1 / math.max(incidence, 0.4), 1, 2.5)
end

local function ApplyArmorBluntTrauma(org, placement, armor, armorData, rawDamage, absorbedDamage)
	if org.alive == false or org.godmode then return 0 end
	local owner = org.owner
	local quality = math.Clamp(tonumber(hg.GetArmorItemState(owner, armor, "quality", 1)) or 1, 0.8, 1.2)
	local mass = math.max(hg.GetArmorMass(owner, placement, armor), 0.1)
	local condition = GetEquippedArmorCondition(owner, armor, placement, armorData)
	local transfer = (armorData.bluntTransfer or (placement == "head" and 0.22 or 0.18))
		* math.Clamp(3 / (mass * quality), 0.5, 1.5) * (1 + rawDamage / 100) * (2 - condition)
	local bluntDamage = math.max(absorbedDamage, 0) * math.Clamp(transfer, 0, 1)
	org.shock = math.min((org.shock or 0) + bluntDamage * 0.65, math.max(org.shock or 0, 70))
	org.painadd = (org.painadd or 0) + bluntDamage * 1.15
	org.immobilization = math.min((org.immobilization or 0) + bluntDamage * 0.2,
		math.max(org.immobilization or 0, 30))
	org.hurt = (org.hurt or 0) + bluntDamage / 35
	if bluntDamage > 0 then owner.fullsend = true end

	return bluntDamage
end

function hg.TryKnockOffArmor(owner, placement, armor, armorData, dmgInfo, hitPos, ballistic, direction, modelHit)
	if (placement ~= "head" and placement ~= "torso") or not IsValid(owner)
		or not armorData or armorData.nodrop then return false end
	if IsArmorBreakProtected(owner, armor) or not owner.armors or owner.armors[placement] ~= armor then return false end

	local rawDamage = math.max(dmgInfo and dmgInfo:GetDamage() or 0, 0)
	local randomChance = placement == "head" and HELMET_RANDOM_KNOCKOFF_CHANCE or 0
	if rawDamage < (randomChance > 0 and MIN_RANDOM_KNOCKOFF_DAMAGE or MIN_KNOCKOFF_DAMAGE) then return false end
	local isBullet = dmgInfo and dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT)
	local bullet = ballistic and ballistic.bullet or nil
	local inflictor = dmgInfo and dmgInfo:GetInflictor()
	if not bullet and IsValid(inflictor) then bullet = inflictor.bullet end
	local diameter = math.max(tonumber(ballistic and ballistic.Diameter) or tonumber(bullet and bullet.Diameter) or 0, 0)
	local penetration = math.max(tonumber(ballistic and ballistic.Penetration)
		or tonumber(ballistic and ballistic.penetrationBefore)
		or tonumber(bullet and bullet.Penetration) or 0, 0)
	local condition = GetEquippedArmorCondition(owner, armor, placement, armorData)
	local quality = math.Clamp(tonumber(hg.GetArmorItemState(owner, armor, "quality", 1)) or 1, 0.5, 1.5)
	local protection = math.Clamp(tonumber(hg.GetArmorItemState(owner, armor, "protectionMultiplier", 1)) or 1, 0.5, 2)
	local severity = math.Clamp((rawDamage - MIN_KNOCKOFF_DAMAGE) / 100, 0, 1.5)
	local chance = severity * (placement == "head" and 0.42 or 0.3)
	if isBullet then
		chance = chance * (1 + math.Clamp((diameter - 4) / 18, 0, 0.5)
			+ math.Clamp(penetration / 100, 0, 0.25))
	end
	chance = tonumber(armorData.knockoffChance) or chance
	chance = chance * (1 + (1 - condition) * 0.5) / (quality * protection)
	local massScale = placement == "head" and 3 or 8
	chance = chance / math.Clamp((tonumber(armorData.mass) or 2) / massScale, 0.8, 2)
	if modelHit then chance = chance * 1.35 end
	chance = math.Clamp(math.max(chance, randomChance), 0, 0.72)
	if math.Rand(0, 1) > chance then return false end

	local launchDir = isvector(direction) and direction:GetNormalized()
		or dmgInfo and dmgInfo:GetDamageForce():GetNormalized() or VectorRand():GetNormalized()
	local caliberSpeed = isBullet and math.Clamp(diameter * 18, 0, 260) or 0
	local speed = math.Clamp(135 + caliberSpeed + rawDamage * 1.7, 135, 650)
	local inherited = owner.GetVelocity and owner:GetVelocity() or vector_origin
	local wearDamage = rawDamage * ARMOR_DAMAGE_TAKEN_MUL * 0.2
	local wearState, oldWear
	if IsDurabilityArmor(placement, armorData) then
		owner.armors_durability = owner.armors_durability or {}
		wearState = owner.armors_durability
		oldWear = wearState[armor]
		local current = oldWear or hg.GetArmorMaxCondition(owner, placement, armor)
		local wearMultiplier = (armorData.absorbMultiplier or DEFAULT_HELMET_ABSORB_MULTIPLIER)
			* (armorData.durabilityDamageMul or DEFAULT_HELMET_DURABILITY_DAMAGE_MUL)
		wearState[armor] = math.max(0.05, current - wearDamage * wearMultiplier)
	else
		owner.armors_health = owner.armors_health or {}
		wearState = owner.armors_health
		oldWear = wearState[armor]
		local current = oldWear or hg.GetArmorMaxCondition(owner, placement, armor)
		local wearMultiplier = armorData.healthDamageMul or DEFAULT_VEST_HEALTH_DAMAGE_MUL
		wearState[armor] = math.max(0.05, current - wearDamage * wearMultiplier)
	end
	local launchVelocity = inherited + launchDir * speed
		+ vector_up * math.Clamp(45 + caliberSpeed * 0.2, 45, 100)
	local dropped = hg.DropArmorForce(owner, armor, hitPos, nil, launchVelocity)
	if not IsValid(dropped) then
		wearState[armor] = oldWear
		return false
	end

	if placement == "head" then
		hg.ApplyHelmetFlyoffWhip(owner, dmgInfo, ballistic, rawDamage, speed, hitPos, launchDir)
	else
		local target = owner:IsPlayer() and owner or hg.RagdollOwner and hg.RagdollOwner(owner)
		local org = IsValid(target) and target.organism or owner.organism
		if org and not org.godmode and org.alive ~= false then
			org.painadd = (org.painadd or 0) + rawDamage * 0.12
			org.hurt = (org.hurt or 0) + rawDamage * 0.003
			if IsValid(org.owner) then org.owner.fullsend = true end
		end
	end
	local knockPos = hitPos or dropped:GetPos()
	local knockDir = -dmgInfo:GetDamageForce()
	knockDir:Normalize()
	EmitMetalArmorHit(knockPos, knockDir, false)
	return true
end

function hg.GetArmorImpactMitigation(org, placement, dmgInfo, rawDmg)
	if hg.GetZCityArmorImpactMitigation then
		local scale, sharp, applied = hg.GetZCityArmorImpactMitigation(org, placement, dmgInfo, rawDmg)
		if applied then return scale, sharp, applied end
	end
	local owner = org and org.owner
	if not IsValid(owner) or not owner.armors then return 1, false, false end

	local armor = owner.armors[placement]
	local armorData = armor and hg.armor[placement] and hg.armor[placement][armor]
	if not armorData then return 1, false, false end
	local processed = hg.EquipmentImpact and hg.EquipmentImpact.ProcessedDamage[dmgInfo]
	local armorHitKey = "armor:" .. tostring(owner:EntIndex()) .. ":" .. tostring(armor)
	if processed and processed.armorHits and processed.armorHits[armorHitKey] then return 1, false, false end
	if hg.TryKnockOffArmor(owner, placement, armor, armorData, dmgInfo,
		dmgInfo:GetDamagePosition(), nil, dmgInfo:GetDamageForce()) then
		dmgInfo:ScaleDamage(0)
		dmgInfo:SetDamageForce(vector_origin)
		return 0, false, true
	end

	local damageScale, protection, isSharp = GetArmorImpactDamageScale(owner, armor, armorData, dmgInfo:GetDamageType(), placement, dmgInfo:GetDamagePosition())
	local vestScale = DamageArmorPlate(org, placement, armor, dmgInfo, dmgInfo:GetDamagePosition(), rawDmg or dmgInfo:GetDamage())
	local broken, destroyed = DamageArmor(org, placement, armor, dmgInfo, (rawDmg or dmgInfo:GetDamage()) * vestScale)
	if destroyed then return 1, false, false end

	return damageScale, isSharp and protection >= 2.5 and damageScale <= 0.15, true
end

-- Tarkov-style plate fragmentation: a fully shattered plate carrier still
-- throws fragments into the wearer's chest on every hit that reaches it.
local function ApplyArmorShrapnel(org, dmgInfo, dmg, bone, boneindex)
	if not IsValid(org) or not org.owner then return end
	if not (dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT)) then return end

	local frag = dmg * 0.5

	-- Fragments tear into the lungs -> internal bleeding.
	org.lungsL = org.lungsL or {0, 0}
	org.lungsR = org.lungsR or {0, 0}
	org.lungsL[1] = math.min(org.lungsL[1] + frag / 10, 1)
	org.lungsR[1] = math.min(org.lungsR[1] + frag / 10, 1)
	org.internalBleed = (org.internalBleed or 0) + frag * 0.5

	-- Blunt trauma / pain from the impact.
	org.shock = (org.shock or 0) + frag * 15
	org.painadd = (org.painadd or 0) + frag * 20

	-- Visible fragment wounds on the chest.
	local ent = hg.GetCurrentCharacter(org.owner)
	if IsValid(ent) then
		hg.organism.AddWoundManual(ent, frag * 6, vector_origin, angle_zero, boneindex or 0, CurTime() + math.Rand(0, 1))
	end
end

local function ApplyPlateSpall(org, dmg, boneindex)
	local frag = dmg * math.Rand(0.04, 0.1)
	org.painadd = (org.painadd or 0) + frag * 12
	org.shock = (org.shock or 0) + frag * 4
	if math.random() < 0.35 then
		org.chest = math.min((org.chest or 0) + frag * 0.02, 0.9)
	end
	if math.random() < 0.2 then
		local lung = math.random(2) == 1 and "lungsL" or "lungsR"
		org[lung] = org[lung] or {0, 0}
		org[lung][1] = math.min(org[lung][1] + frag * 0.01, 1)
		org.internalBleed = (org.internalBleed or 0) + frag * 0.1
	end
	local ent = IsValid(org.owner) and hg.GetCurrentCharacter(org.owner)
	if IsValid(ent) and math.random() < 0.5 then
		hg.organism.AddWoundManual(ent, frag * 2, vector_origin, angle_zero, boneindex or 0, CurTime() + math.Rand(0, 0.5))
	end
end

function DamageArmorPlate(org, placement, armor, dmgInfo, hitPos, rawDmg, boneindex, ballisticWear)
	local owner = org.owner
	local isStab = dmgInfo:IsDamageType(DMG_SLASH)
	if placement ~= "torso" or not IsValid(owner) or IsArmorBreakProtected(owner, armor) then return 1 end
	if not hg.IsArmorPlateHit(owner, armor, hitPos) or hg.GetArmorPlateCondition(owner, armor, hitPos) <= 0 then
		return isStab and 1.6 or 1
	end
	local isBullet = dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT)
	local isClub = dmgInfo:IsDamageType(DMG_CLUB + DMG_CRUSH + DMG_GENERIC)
	local material = hg.GetArmorPlateMaterial(owner, armor)
	local maximum = hg.GetArmorPlateMaxHealth(owner, armor)
	owner.armor_states = owner.armor_states or {}
	owner.armor_states[armor] = owner.armor_states[armor] or {}
	local state = owner.armor_states[armor]
	local health = tonumber(state.plateHealth) or maximum
	local side = hg.GetArmorPlateSide(owner, armor, hitPos)
	if side then
		state.plateHealthBySide = state.plateHealthBySide or {}
		for _, covered in ipairs(hg.GetArmorPlateSides(owner, armor)) do
			if state.plateHealthBySide[covered] == nil then state.plateHealthBySide[covered] = health end
		end
		health = state.plateHealthBySide[side]
	end
	local wear = isBullet and (ballisticWear or 1) or isStab and 0.15 or isClub and 0.4 or 0.6
	health = math.max(health - rawDmg * wear, 0)
	state.plateHealth = health
	if side then
		state.plateHealthBySide[side] = health
		state.plateHealth = hg.GetArmorPlateCondition(owner, armor) * maximum
	end
	owner:SyncArmor()
	if health <= 0 then
		sound.Play("physics/concrete/concrete_break" .. math.random(2, 3) .. ".wav", hitPos, 75, math.random(95, 110))
	end
	if isBullet and org.alive ~= false and not org.godmode and math.random() < (material.spall or 0) then
		ApplyPlateSpall(org, rawDmg, boneindex)
	end
	if isBullet then return 0.2 end
	if isStab then return 0.8 end
	return 0.5
end

local function protec(org, bone, dmg, dmgInfo, placement, armor, scale, scaleprot, punch, boneindex, dir, hit, ricochet, impact, ballisticProtOverride)
	if not force and org.owner.armors[placement] ~= armor then return 0 end
	force = nil

	if impact and impact.pierceSoftArmor
		and not hg.IsArmorPlateStopping(org.owner, placement, armor, isvector(hit) and hit or dmgInfo:GetDamagePosition()) then
		return {penetrationCost = 0, energyCost = 0}
	end

	local armorData = hg.armor[placement] and hg.armor[placement][armor]
	local ballisticProt, meleeProt, stabProt = hg.GetArmorProtection(org.owner, placement, armor, isvector(hit) and hit or dmgInfo:GetDamagePosition())
	if isnumber(ballisticProtOverride) then ballisticProt = ballisticProtOverride end

	local isBullet = dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT)
	local isStab = dmgInfo:IsDamageType(DMG_SLASH)
	local isClub = dmgInfo:IsDamageType(DMG_CLUB + DMG_GENERIC)
	local originalDamageType = dmgInfo:GetDamageType()
	local ballisticResistance = 0
	if isBullet and impact and impact.ballisticVersion then
		local shotDir = (isvector(dir) and dir:GetNormalized()) or dmgInfo:GetDamageForce():GetNormalized()
		ballisticResistance = GetArmorBallisticResistance(org.owner, placement, armor, armorData,
			ballisticProt, shotDir, impact.normal)
	end
	local penetratesArmor = isBullet and impact and impact.ballisticVersion
		and impact.penetrationBefore > ballisticResistance
	local armorHitKey = "armor:" .. tostring(org.owner:EntIndex()) .. ":" .. tostring(armor)
	if impact and impact.modelArmorHits and impact.modelArmorHits[armorHitKey] then return 0 end
	if not penetratesArmor and hg.TryKnockOffArmor(org.owner, placement, armor, armorData, dmgInfo, hit, impact, dir) then
		dmgInfo:ScaleDamage(0)
		dmgInfo:SetDamageForce(vector_origin)
		org.lastArmorMitigation = 0
		org.lastHeadArmorMitigation = 0
		if isBullet and impact and impact.ballisticVersion then
			return {penetrationCost = impact.penetrationBefore, energyCost = impact.energyBefore, stopped = true, armorStopped = true}
		end
		return 1
	end

	local baseProt = ballisticProt
	if isStab then baseProt = stabProt elseif isClub then baseProt = meleeProt end

	local inf = dmgInfo:GetInflictor()
	local pen = math.max(tonumber(impact and impact.penetrationBefore)
		or tonumber(IsValid(inf) and inf.bullet and inf.bullet.Penetration) or 0, 0)
	local ballisticWear = isBullet and (1 + pen / math.max(ballisticProt, 1)) or 1
	local regionWear = 1
	if isBullet and impact and impact.ballisticVersion and armorData then
		local hitPos = impact.hitPos or dmgInfo:GetDamagePosition()
		local _, regionHealth = DamageArmorRegion(org.owner, armor, placement, armorData,
			hitPos, impact.energyBefore * ballisticWear, impact.entity)
		regionWear = math.Clamp(0.35 + regionHealth * 0.65, 0.35, 1)
	end

	local ricochetHit = false
	local armorWasBroken = org.owner.armors_broken and org.owner.armors_broken[armor]
	if isBullet and impact and impact.ballisticVersion and not penetratesArmor
		and IsDurabilityArmor(placement, armorData) and not armorWasBroken then
		local shotDir = (isvector(dir) and dir:GetNormalized()) or dmgInfo:GetDamageForce():GetNormalized()
		local normal = impact.normal
		local incidence = isvector(normal) and math.abs(shotDir:Dot(normal)) or 1
		local angleFactor = math.Clamp((1 - incidence) / 0.5, 0, 1)
		local bulletFactor = math.Clamp(1 - pen / math.max(baseProt * 1.5, 1), 0, 1)
		local wearFactor = math.Clamp(0.4 + regionWear * 0.6, 0.4, 1)
		local baseChance = armorData.ricochetChance or 0.3
		local chance = math.Clamp(baseChance * (0.18 + 0.82 * angleFactor) * (0.42 + 0.58 * bulletFactor) * wearFactor, 0, 0.85)
		ricochetHit = math.Rand(0, 1) < chance
	end

	local prot = baseProt - pen
	prot = math.max(prot, 0)

	org.owner.armors_health = org.owner.armors_health or {}
	org.owner.armors_broken_mul = org.owner.armors_broken_mul or {}

	local maxHealth = hg.GetArmorMaxCondition(org.owner, placement, armor)
	if armorWasBroken then
		prot = prot * (org.owner.armors_broken_mul[armor] or 1)
	else
		prot = prot * ((org.owner.armors_health[armor] or maxHealth) / maxHealth)
	end

	if punch then
		if org.alive and org.organism and org.owner:IsPlayer() and dmgInfo:IsDamageType(DMG_BUCKSHOT + DMG_BULLET) then
			org.owner:ViewPunch(AngleRand(-5, 5))

			org.owner:EmitSound("homigrad/physics/shield/bullet_hit_shield_0"..math.random(7)..".ogg", 80, math.random(95,105))

			org.owner:AddTinnitus(0.8, true)
			net.Start("AddFlash")
				net.WriteVector(hg.eye(org.owner) + org.owner:GetForward() * 3)
				net.WriteFloat(0.8)
				net.WriteInt(25, 20)
			net.Send(org.owner)

			hg.ExplosionDisorientation(org.owner, 1.5, 1.5)

			org.organism.input_list.spine3(org, bone, (dmg/100) * math.Rand(0,0.1), dmgInfo)
			--org.spine3 = org.spine3 + math.Rand(0.05,1) * dmg / 5
		end
	end
	
	ArmorEffect(placement, armor, dmgInfo, org, hit, prot)
	if isBullet and armor == "pot" and prot > 0 and IsValid(org.owner) and org.owner:IsPlayer() then
		hook.Run("HGEquipmentBulletBlocked", org.owner, "pot", armor, hit)
	end
	if IsDurabilityArmor(placement, armorData) then
		hg.HandleArmorShot(org, placement, armor, dmgInfo, hit, ricochetHit)
	end

	local isBullet = dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT)
	local isImpact = IsImpactDamage(dmgInfo)
	local armorData = placement and hg.armor[placement] and hg.armor[placement][armor]

	-- Impact protection multipliers
	if isImpact and armorData then
		if dmgInfo:IsDamageType(DMG_CRUSH + DMG_FALL) then
			prot = prot * (armorData.crushFallProtectionMul or armorData.impactProtectionMul or 1)
		else
			prot = prot * (armorData.impactProtectionMul or 1)
		end
	end

	-- Helmets break and drop, vests wear out and protect less
	if armorData then
		local rawDmg = dmgInfo:GetDamage()
		local vestScale = DamageArmorPlate(org, placement, armor, dmgInfo,
			isvector(hit) and hit or dmgInfo:GetDamagePosition(), rawDmg, boneindex, ballisticWear)
		local broken, destroyed = DamageArmor(org, placement, armor, dmgInfo,
			(ricochetHit and rawDmg * 0.15 or rawDmg) * vestScale * ballisticWear)
		if broken and placement == "head" and not destroyed and not penetratesArmor then
			if isBullet then
				local absorbedDamage = impact and impact.energyBefore or rawDmg
				dmgInfo:SetDamageType(DMG_CLUB)
				dmgInfo:SetDamage(ApplyArmorBluntTrauma(org, placement, armor, armorData, rawDmg, absorbedDamage))
			else
				dmgInfo:ScaleDamage(0)
			end
			dmgInfo:SetDamageForce(dmgInfo:GetDamageForce() * 0.4)
			org.lastArmorMitigation = 1
			org.lastHeadArmorMitigation = 1
			if impact and impact.ballisticVersion then
				return {penetrationCost = impact.penetrationBefore, energyCost = impact.energyBefore, stopped = true, armorStopped = true}
			end
			return 1
		end

		if placement == "torso" and org.owner.armors_broken and org.owner.armors_broken[armor] then
			ApplyArmorShrapnel(org, dmgInfo, dmg, bone, boneindex)
		end
		if destroyed then return 0 end

		-- Disorientation on strong impact to head
		if not broken and isImpact and placement == "head" and org.organism and org.owner:IsPlayer() then
			local meleeConcMul = 1
			if isClub and meleeProt > 0 then
				meleeConcMul = math.Clamp(1 - meleeProt / 22, 0.1, 1)
			end
			org.owner:ViewPunch(AngleRand(-4, 4) * meleeConcMul)
			org.owner:AddTinnitus(0.5 * meleeConcMul, true)
			hg.ExplosionDisorientation(org.owner, 1 * meleeConcMul, 1 * meleeConcMul)
		end

		-- Ricochet: a deflected bullet pings off the helmet/visor
		if ricochetHit and isBullet and not broken then
			local hitPos = (isvector(hit) and hit) or dmgInfo:GetDamagePosition()
			local bdir = (isvector(dir) and dir:GetNormalized()) or dmgInfo:GetDamageForce():GetNormalized()
			local headBone = org.owner:LookupBone("ValveBiped.Bip01_Head1")
			local headPos = headBone and org.owner:GetBonePosition(headBone) or hitPos
			local normal = hitPos - headPos
			if normal:LengthSqr() < 0.01 then normal = bdir:Angle():Up() end
			normal:Normalize()

			local reflect = bdir - 2 * bdir:Dot(normal) * normal
			reflect:Normalize()

			local effdata = EffectData()
			effdata:SetOrigin(hitPos)
			effdata:SetNormal(reflect)
			effdata:SetStart(hitPos - bdir * 8)
			util.Effect("Ricochet", effdata)

			local trdata = EffectData()
			trdata:SetStart(hitPos)
			trdata:SetOrigin(hitPos + reflect * 160)
			util.Effect("Tracer", trdata)

			if not HG_BulletImpactSounds or not HG_BulletImpactSounds.PlayRicochet(hitPos) then
				EmitSound("physics/metal/metal_solid_impact_bullet" .. math.random(4) .. ".ogg", hitPos, 0, CHAN_AUTO, 1, 80, nil, 100)
			end
		end
	end

	local dmgScale
	if isBullet then
		dmgScale = math.Clamp(0.2 - (0.2 - 0.05) * (ballisticProt / 22), 0.05, 0.2)
	elseif isStab then
		dmgScale = math.Clamp(0.9 - (0.9 - 0.15) * (stabProt / 22), 0.15, 0.9)
	elseif isClub then
		dmgScale = math.Clamp(0.9 - (0.9 - 0.15) * (meleeProt / 22), 0.15, 0.9)
	else
		dmgScale = scale
	end

	-- Impact-specific damage scaling
	if isImpact and not isBullet and not isStab and armorData then
		if dmgInfo:IsDamageType(DMG_CRUSH + DMG_FALL) then
			dmgScale = armorData.crushFallDamageScale or armorData.impactDamageScale or dmgScale
		else
			dmgScale = armorData.impactDamageScale or dmgScale
		end
	end

	dmgInfo:SetDamageType(DMG_CLUB)
	local originalDamageForce = dmgInfo:GetDamageForce()
	dmgInfo:SetDamageForce(originalDamageForce * 0.4)

	local wearMul = org.owner.armors_broken_mul[armor] or 1
	local armorIsBroken = org.owner.armors_broken and org.owner.armors_broken[armor]
	if not armorIsBroken and not IsDurabilityArmor(placement, armorData) then
		local conditionMaxHealth = hg.GetArmorMaxCondition(org.owner, placement, armor)
		local health = org.owner.armors_health[armor] or conditionMaxHealth
		wearMul = wearMul * math.Clamp(health / conditionMaxHealth, 0, 1)
	end
	if wearMul < 1 then
		dmgScale = 1 - (1 - dmgScale) * math.Clamp(wearMul, 0, 1)
	end
	if isStab then
		local sharpScale, sharpProtection = GetArmorImpactDamageScale(org.owner, armor, armorData, originalDamageType, placement, isvector(hit) and hit or dmgInfo:GetDamagePosition())
		dmgScale = sharpScale
		org.lastArmorSharpStopped = not armorIsBroken and sharpProtection >= 2.5 and dmgScale <= 0.15
	end

	org.lastArmorMitigation = dmgScale
	if placement == "head" then org.lastHeadArmorMitigation = dmgScale end

	dmgInfo:ScaleDamage(dmgScale)

	if isBullet and impact and impact.ballisticVersion then
		if ricochetHit then
			dmgInfo:ScaleDamage(0)
			dmgInfo:SetDamageForce(dmgInfo:GetDamageForce() * 0.4)
			org.lastArmorMitigation = 1
			org.lastHeadArmorMitigation = 1
			return {
				penetrationCost = impact.penetrationBefore,
				energyCost = impact.energyBefore,
				stopped = true,
				armorStopped = true
			}
		end

		local resistance = ballisticResistance * regionWear
		local stopped = impact.penetrationBefore <= resistance
		local penetrationCost = math.min(resistance, impact.penetrationBefore)
		local overmatch = math.max(impact.penetrationBefore - resistance, 0) / math.max(impact.penetrationBefore, 1)
		local penetrationDamageScale = resistance <= 0 and 1 or math.Clamp(overmatch, 0.04, 0.95)
		local energyCost = stopped and impact.energyBefore or impact.energyBefore * (1 - penetrationDamageScale)
		local bluntDamage = ApplyArmorBluntTrauma(org, placement, armor, armorData, impact.energyBefore, energyCost)
		dmgInfo:SetDamage(bluntDamage)

		if placement == "torso" then
			if stopped then
				dmgInfo:SetDamageForce(originalDamageForce * 0.65)
				if org.owner:IsPlayer() and (org.owner.hgArmorTorsoPunch or 0) <= CurTime() then
					org.owner.hgArmorTorsoPunch = CurTime() + 0.35
					org.owner:ViewPunch(Angle(math.Rand(-1.5, -0.7), math.Rand(-0.8, 0.8), math.Rand(-0.5, 0.5)))
				end
			else
				org.lastArmorMitigation = penetrationDamageScale
			end
		end
		if placement == "head" and not stopped then
			org.lastHeadArmorMitigation = penetrationDamageScale
		end

		return {
			penetrationCost = penetrationCost,
			energyCost = energyCost,
			stopped = stopped,
			armorStopped = stopped
		}
	end

	return dmgScale
end

function hg.ProcessArmorModelHit(hit, damage, forceAmount, direction, shot)
	if not hit or not IsValid(hit.body) then return end
	if hit.zcityArmor then return hg.ProcessZCityArmorModelHit(hit, damage, forceAmount, direction, shot) end
	local owner = hit.body
	local armor, placement, armorData = hit.armor, hit.placement, hit.data
	if not armorData or not owner.armors or owner.armors[placement] ~= armor then return end
	if shot and hg.BulletPiercesSoftArmor(nil, shot) and not hg.IsArmorPlateStopping(owner, placement, armor, hit.position) then
		return {scale = 1, penetration = shot.Penetration, material = MAT_METAL}
	end

	local dir = isvector(direction) and direction:GetNormalized() or vector_origin
	local dmgInfo = DamageInfo()
	dmgInfo:SetAttacker(game.GetWorld())
	dmgInfo:SetInflictor(game.GetWorld())
	dmgInfo:SetDamage(math.max(tonumber(damage) or 0, 0))
	dmgInfo:SetDamageType(shot and shot.DamageType or DMG_BULLET)
	dmgInfo:SetDamagePosition(hit.position)
	local forceVector = isvector(forceAmount) and forceAmount or dir * math.max(tonumber(forceAmount) or damage or 0, 0)
	dmgInfo:SetDamageForce(forceVector)

	local isBullet = dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT)
	local penetration = math.max(tonumber(shot and shot.Penetration) or dmgInfo:GetDamage() / 2, 0.01)
	local protection = math.max(hg.GetArmorProtection(owner, placement, armor, hit.position), 0)
	local resistance = GetArmorBallisticResistance(owner, placement, armor, armorData, protection, dir, hit.normal)
	local ballisticWear = isBullet and (1 + penetration / math.max(protection, 1)) or 1
	local penetratesArmor = isBullet and penetration > resistance
	if not penetratesArmor and hg.TryKnockOffArmor(owner, placement, armor, armorData, dmgInfo, hit.position, shot, dir, true) then
		return {scale = 0, penetration = 0, stopped = true, dropped = true, material = MAT_METAL}
	end

	local org = owner.organism or {owner = owner}
	if not org.owner then org.owner = owner end
	local regionWear = 1
	if isBullet then
		local _, regionHealth = DamageArmorRegion(owner, armor, placement, armorData,
			hit.position, dmgInfo:GetDamage() * ballisticWear, owner)
		regionWear = math.Clamp(0.35 + regionHealth * 0.65, 0.35, 1)
	end
	local vestScale = DamageArmorPlate(org, placement, armor, dmgInfo,
		hit.position, dmgInfo:GetDamage() * 1.1, nil, ballisticWear)
	local broken, destroyed = DamageArmor(org, placement, armor, dmgInfo,
		dmgInfo:GetDamage() * 1.1 * vestScale * ballisticWear)
	if isBullet and owner.armors and owner.armors[placement] == armor and IsDurabilityArmor(placement, armorData) then
		hg.HandleArmorShot(org, placement, armor, dmgInfo, hit.position, false)
	end
	ArmorEffect(placement, armor, dmgInfo, org, hit.position, math.max(hg.GetArmorProtection(owner, placement, armor, hit.position), 0))

	if not penetratesArmor and owner.armors and owner.armors[placement] ~= armor then
		return {scale = 0, penetration = 0, stopped = true, dropped = placement == "head" or placement == "face", material = MAT_METAL}
	end
	if destroyed then return {scale = 1, penetration = shot and shot.Penetration, material = MAT_METAL} end

	if not isBullet then
		local damageScale = GetArmorImpactDamageScale(owner, armor, armorData, dmgInfo:GetDamageType(), placement, hit.position)
		damageScale = math.Clamp(damageScale * 1.2 + 0.05, 0.08, 0.95)
		return {scale = damageScale, stopped = false, material = MAT_METAL, broken = broken}
	end

	resistance = resistance * regionWear
	local remainingPenetration = math.max(penetration - resistance, 0)
	if remainingPenetration <= 0 then
		ApplyArmorBluntTrauma(org, placement, armor, armorData, dmgInfo:GetDamage(), dmgInfo:GetDamage())
		return {scale = 0, penetration = 0, stopped = true, material = MAT_METAL, broken = broken}
	end

	local overmatch = remainingPenetration / penetration
	local scale = resistance <= 0 and 1 or math.Clamp(overmatch, 0.08, 0.95)
	ApplyArmorBluntTrauma(org, placement, armor, armorData, dmgInfo:GetDamage(), dmgInfo:GetDamage() * (1 - scale))
	return {
		scale = scale,
		penetration = remainingPenetration,
		penetrationCost = resistance,
		stopped = false,
		material = MAT_METAL,
		broken = broken
	}
end

ArmorEffect = function(placement, armor, dmgInfo, org, hit, prot)
	local armdata = placement and hg.armor[placement] and hg.armor[placement][armor] or {}
	local eff = prot < 0 and "Impact" or armdata.effect or "Impact"
	local dir = -dmgInfo:GetDamageForce()
	dir:Normalize()
	local effdata = EffectData()
	
	effdata:SetOrigin((hit and isvector(hit) and hit or dmgInfo:GetDamagePosition()) - dir)
	effdata:SetNormal(dir)
	effdata:SetMagnitude(placement == "torso" and 0.6 or 0.25)
	effdata:SetRadius(placement == "torso" and 7 or 4)
	effdata:SetNormal(dir)
	effdata:SetStart((hit and isvector(hit) and hit or dmgInfo:GetDamagePosition()) + dir)
	effdata:SetEntity(org.owner)
	effdata:SetSurfaceProp(prot < 0 and 67 or armdata.surfaceprop or 67)
	effdata:SetDamageType(dmgInfo:GetDamageType())

	local hitPos = hit and isvector(hit) and hit or dmgInfo:GetDamagePosition()
	if placement == "head" or placement == "face" then
		EmitMetalArmorHit(hitPos, dir, dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT))
	else
		EmitSound("physics/metal/metal_solid_impact_bullet"..math.random(4)..".wav", hitPos, 0, CHAN_AUTO, 1, placement == "torso" and 75 or 55, nil, math.random(95, 105))
	end
	util.Effect(eff,effdata)
end

local ArmorEffectEx = function(ent,dmgInfo,eff,surfaceprop)
	local dir = -dmgInfo:GetDamageForce()
	dir:Normalize()
	local effdata = EffectData()
	
	effdata:SetOrigin( dmgInfo:GetDamagePosition() - dir )
	effdata:SetNormal( dir )
	effdata:SetMagnitude(0.25)
	effdata:SetRadius(4)
	effdata:SetNormal(dir)
	effdata:SetStart(dmgInfo:GetDamagePosition() + dir)
	effdata:SetEntity(ent)
	effdata:SetSurfaceProp(surfaceprop or 67)
	effdata:SetDamageType(dmgInfo:GetDamageType())

	EmitSound("physics/metal/metal_solid_impact_bullet"..math.random(4)..".ogg",dmgInfo:GetDamagePosition(),0,CHAN_AUTO,1,55,nil,100)
	util.Effect(eff,effdata)
end

hg.ArmorEffect = ArmorEffect
hg.ArmorEffectEx = ArmorEffectEx

hg.organism = hg.organism or {}
hg.organism.input_list = hg.organism.input_list or {}
-- Scale overrides preserving original per-armor balance for non-bullet melee
local torsoDmgScale = {
	vest1 = 0.6, vest2 = 1.0, vest3 = 0.8, vest4 = 0.8,
	vest5 = 0.8, vest6 = 0.8, vest7 = 0.8, vest8 = 0.7,
}
local headDmgScale = {
	helmet2 = 1.0, helmet3 = 1.0,
	helmet5 = 1.0, helmet6 = 1.0, helmet7 = 1.0,
}
local faceDmgScale = {
	mask1 = 1.0,
}

local function makeArmorFunc(placement, punch, scaleTbl)
	return function(org, bone, dmg, dmgInfo, ...)
		local armor = org.owner.armors[placement]
		if not armor or not hg.armor[placement] or not hg.armor[placement][armor] then return 0 end
		local scale = scaleTbl[armor] or 0.6
		return protec(org, bone, dmg, dmgInfo, placement, armor, scale, 0, punch, ...)
	end
end

hg.organism.input_list.torso_armor = makeArmorFunc("torso", false, torsoDmgScale)
for i = 1, 8 do hg.organism.input_list["vest" .. i] = hg.organism.input_list.torso_armor end
hg.organism.input_list.head_armor = makeArmorFunc("head", true, headDmgScale)
hg.organism.input_list.face_armor = makeArmorFunc("face", true, faceDmgScale)
for _, armor in ipairs({"helmet2", "helmet3", "helmet_riot", "helmet5", "helmet6", "helmet7"}) do hg.organism.input_list[armor] = hg.organism.input_list.head_armor end
hg.organism.input_list.mask1 = hg.organism.input_list.face_armor

local function helmetAccessoryArmor(placement, coverage)
	return function(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet, impact)
		if not dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT) then return 0 end
		local armor = org.owner.armors and org.owner.armors[placement]
		local armorData = armor and hg.armor[placement] and hg.armor[placement][armor]
		if not armorData or not armorData.coverage or not armorData.coverage[coverage] then return 0 end
		if armorData.toggleableVisor and not hg.IsVisorLowered(org.owner, armor, armorData) then return 0 end

		return protec(org, bone, dmg, dmgInfo, placement, armor, 0.6, 0, true, boneindex, dir, hit, ricochet, impact)
	end
end

hg.organism.input_list.visor_eyes_armor = helmetAccessoryArmor("visor", "eyes")
hg.organism.input_list.visor_mouth_armor = helmetAccessoryArmor("visor", "mouth")
hg.organism.input_list.jaw_mouth_armor = helmetAccessoryArmor("helmet_jaw", "mouth")
hg.organism.input_list.jaw_ears_armor = helmetAccessoryArmor("helmet_jaw", "ears")
hg.organism.input_list.helmet_ears_armor = helmetAccessoryArmor("helmet_ears", "ears")

local function shoulderArmor(org, bone, dmg, dmgInfo, boneindex, dir, hit, ricochet, impact)
	if not dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT) then return 0 end
	local armor = org.owner.armors and org.owner.armors.torso
	local armorData = armor and hg.armor.torso[armor]
	if not armorData or not armorData.shoulderProtection then return 0 end

	return protec(org, bone, dmg, dmgInfo, "torso", armor, 0.6, 0, false, boneindex, dir, hit, ricochet, impact, armorData.shoulderProtection)
end

hg.organism.input_list.lshoulder_armor = shoulderArmor
hg.organism.input_list.rshoulder_armor = shoulderArmor
-------------------------------------------------------------------

-- Gordon's armor
hg.organism.input_list.gordon_helmet = function(org, bone, dmg, dmgInfo, ...)
	local owner = hg.GetCurrentCharacter(org.owner) or org.owner
	--if owner:GetBodygroup(2) ~= 2 then return 0 end
	--owner:SetBodygroup(2,0)
	force = true
	local protect = protec(org, bone, dmg, dmgInfo, "head", "gordon_helmet", 0.5, 0.3, false, ...)
	return protect
end

hg.organism.input_list.gordon_armor = function(org, bone, dmg, dmgInfo, ...)
	force = true
	local protect = protec(org, bone, dmg, dmgInfo, "torso", "gordon_armor", 0.5, 0.3, false, ...)
	return protect
end

hg.organism.input_list.gordon_arm_armor_left = function(org, bone, dmg, dmgInfo, ...)
	force = true
	local protect = protec(org, bone, dmg, dmgInfo, "arm", "gordon_arm_armor_left", 0.5, 0.3, false, ...)
	return protect
end


hg.organism.input_list.gordon_arm_armor_right = function(org, bone, dmg, dmgInfo, ...)
	force = true
	local protect = protec(org, bone, dmg, dmgInfo, "arm", "gordon_arm_armor_right", 0.5, 0.3, false, ...)
	return protect
end


hg.organism.input_list.gordon_leg_armor_left = function(org, bone, dmg, dmgInfo, ...)
	force = true
	local protect = protec(org, bone, dmg, dmgInfo, "leg", "gordon_leg_armor_left", 0.5, 0.3, false, ...)
	return protect
end

hg.organism.input_list.gordon_leg_armor_right = function(org, bone, dmg, dmgInfo, ...)
	force = true
	local protect = protec(org, bone, dmg, dmgInfo, "leg", "gordon_leg_armor_right", 0.5, 0.3, false, ...)
	return protect
end


hg.organism.input_list.gordon_calf_armor_left = function(org, bone, dmg, dmgInfo, ...)
	force = true
	local protect = protec(org, bone, dmg, dmgInfo, "leg", "gordon_calf_armor_left", 0.5, 0.3, false, ...)
	return protect
end


hg.organism.input_list.gordon_calf_armor_right = function(org, bone, dmg, dmgInfo, ...)
	force = true
	local protect = protec(org, bone, dmg, dmgInfo, "leg", "gordon_calf_armor_right", 0.5, 0.3, false, ...)
	return protect
end

-------------------------------------------------------------------

-- Combine armor
hg.organism.input_list.cmb_helmet = function(org, bone, dmg, dmgInfo, ...)
	force = true
	local protect = protec(org, bone, dmg, dmgInfo, "head", "cmb_helmet", 0.8, 0.7, true, ...)
	return protect
end

hg.organism.input_list.cmb_armor = function(org, bone, dmg, dmgInfo, ...)
	force = true
	local protect = protec(org, bone, dmg, dmgInfo, "torso", "cmb_armor", 0.9, 0.7, false, ...)
	return protect
end

hg.organism.input_list.cmb_arm_armor_left = function(org, bone, dmg, dmgInfo, ...)
	force = true
	local protect = protec(org, bone, dmg, dmgInfo, "arm", "cmb_arm_armor_left", 0.9, 0.7, false, ...)
	return protect
end


hg.organism.input_list.cmb_arm_armor_right = function(org, bone, dmg, dmgInfo, ...)
	force = true
	local protect = protec(org, bone, dmg, dmgInfo, "arm", "cmb_arm_armor_right", 0.9, 0.7, false, ...)
	return protect
end


hg.organism.input_list.cmb_leg_armor_left = function(org, bone, dmg, dmgInfo, ...)
	force = true
	local protect = protec(org, bone, dmg, dmgInfo, "leg", "cmb_leg_armor_left", 0.9, 0.7, false, ...)
	return protect
end

hg.organism.input_list.cmb_leg_armor_right = function(org, bone, dmg, dmgInfo, ...)
	force = true
	local protect = protec(org, bone, dmg, dmgInfo, "leg", "cmb_leg_armor_right", 0.9, 0.7, false, ...)
	return protect
end
-- metrocop armor
hg.organism.input_list.metrocop_helmet = function(org, bone, dmg, dmgInfo, ...)
	force = true
	local protect = protec(org, bone, dmg, dmgInfo, "head", "metrocop_helmet", 0.9, 0.7, true, ...)
	return protect
end

hg.organism.input_list.metrocop_armor = function(org, bone, dmg, dmgInfo, ...)
	force = true
	local protect = protec(org, bone, dmg, dmgInfo, "torso", "metrocop_armor", 0.9, 0.7, false, ...)
	return protect
end

-- protogen visor

hg.organism.input_list.protovisor = function(org, bone, dmg, dmgInfo, ...)
	force = true

	org.owner.armors_health = org.owner.armors_health or {}

	local protect = protec(org, bone, dmg, dmgInfo, "head", "protovisor", 0.8, 0.7, true, ...)
	
	org.owner.armors_health["protovisor"] = org.owner.armors_health["protovisor"] or 1
	org.owner.armors_health["protovisor"] = org.owner.armors_health["protovisor"] * math.max((1 - dmg * 10), 0)
	
	if org.owner.armors_health["protovisor"] == 0 then
		org.owner.armors["head"] = nil
	end
	//dmgInfo:GetAttacker():ChatPrint(tostring(org.owner.armors_health["protovisor"]))
	return protect
end

hook.Add("HG_ReplacePhrase", "MaskMuffed", function(ply, phrase, muffed, pitch)
	if IsValid(ply) and ply.armors and ply.armors["face"] == "mask2" then
		return ply, phrase, true, pitch
	end
end)

-- Ragdoll head impact detection for helmet breaking
hook.Add("Think", "HG_HelmetRagdollHeadImpact", function()
	for _, ply in player.Iterator() do
		if not IsValid(ply) or not ply:Alive() then continue end
		local rag = ply.FakeRagdoll
		if not IsValid(rag) then continue end
		if not istable(ply.armors) then continue end

		local headArmor = ply.armors["head"]
		if not headArmor then continue end
		local armorData = hg.armor and hg.armor.head and hg.armor.head[headArmor]
		if not armorData then continue end

		local headBone = rag:LookupBone("ValveBiped.Bip01_Head1")
		if not headBone then continue end
		local phys = rag:GetPhysicsObjectNum(headBone)
		if not IsValid(phys) then continue end

		local vel = phys:GetVelocity()
		local speed = vel:Length()
		if speed < RAGDOLL_HEAD_IMPACT_SPEED_THRESHOLD then continue end

		local headPos = phys:GetPos()
		local tr = util.TraceLine({
			start = headPos,
			endpos = headPos - vel:GetNormalized() * 10,
			filter = {rag, ply}
		})
		if not tr.Hit then continue end

		local damageLike = math.Clamp(speed / 8, 0, 120)

		local fakeOrg = { owner = ply }
		DamageArmor(fakeOrg, "head", headArmor, nil, damageLike)

		if damageLike >= 20 then
			sound.Play("physics/metal/metal_solid_impact_bullet" .. math.random(4) .. ".ogg", headPos, 80, 100, 1)
		end
	end
end)
