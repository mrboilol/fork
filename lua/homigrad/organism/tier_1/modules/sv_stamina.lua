

local hg_infstamina = CreateConVar("hg_infstamina", "0", {FCVAR_REPLICATED, FCVAR_HIDDEN})
local hg_angry = GetConVar("hg_angry") or CreateConVar("hg_angry", "1", FCVAR_ARCHIVE + FCVAR_REPLICATED + FCVAR_NOTIFY, "Enable anger (adrenaline mechanics stay)", 0, 1)



local min, max, Round = math.min, math.max, Round

local hg_organism_stamina_sprint_mul = CreateConVar("hg_organism_stamina_sprint_mul","1",{FCVAR_ARCHIVE,FCVAR_NOTIFY,FCVAR_NEVER_AS_STRING},"Multiply stamina drain when sprinting",0,10)
local low_stamina_drain_max_mul = 1.2
local untraited_sprint_stamina_cost = 1.25
local jog_stamina_cost = 0.3
local sprint_stamina_cost = 0.85
local low_stamina_recovery_min_mul = 0.5
local recent_stamina_loss_recovery_min_mul = 0.65
local recent_stamina_loss_hold_time = 1
local recent_stamina_loss_fade_time = 4
local ledge_hang_recovery_bonus = 3
local stamina_recovery_per_second = 6.5

local function adrenalineRegenMul(org)
	local blood = math.Clamp(((org.blood or 5000) - 3000) / 1800, 0, 1)
	local comfort = 1 - math.Clamp((org.pain or 0) / 60, 0, 1)
	local state = hg.SimpleHealth and hg.SimpleHealth.GetState(org)
	local body = state and math.Clamp(hg.SimpleHealth.GetHealth(state) / 100, 0, 1) or 1 - math.Clamp(org.infection or 0, 0, 1)
	local healthy = math.min(blood, comfort, body)
	local fed = math.Clamp((org.satiety or 0) / 100, 0, 1)
	local vitamins = (org.thiamine or 0) > 0 and 2 or 1

	return (1 + fed) * (1 + healthy * 0.5) * vitamins
end
local anger_combat_hold_time = 45
local anger_decay_per_second = 0.015
local anger_opponent_range = 3000
local function angerOpponentStanding(org, now)
	local opp = org.angerOpponent
	if not IsValid(opp) or now > (org.angerOpponentUntil or 0) then return false end
	if opp:IsPlayer() then
		local oorg = opp.organism
		if not opp:Alive() or not oorg or not oorg.alive or oorg.otrub or oorg.incapacitated then return false end
	elseif not opp:IsNPC() or opp:Health() <= 0 then
		return false
	end
	local owner = org.owner
	if not IsValid(owner) then return false end
	return owner:GetPos():DistToSqr(opp:GetPos()) < anger_opponent_range * anger_opponent_range
end
local limb_stamina_recovery_per_second = 8.25
local limb_stamina_rest_time = 1
local leg_sprint_drain_per_second = 2
local leg_jog_drain_per_second = 0.7
local effort_core_shield = 0.12
local leg_recovery_mul = 1.5
local leg_jog_recovery_mul = 0.6
local leg_jump_cost = 3
local arm_aim_drain_per_second = 0.35
local arm_aim_drain_per_weight = 0.12
local arm_aim_fatigue_scale = 6
local fatigued_limb_cost_mul = 0.4
local fatigued_limb_core_share = 2
local limb_core_borrow_share = 0.12
local empty_limb_core_share = 2.5
local core_fatigue_limb_recovery_min_mul = 0.4
local leg_fatigue_o2_debt = 3
local arm_fatigue_o2_debt = 2
local core_fatigue_o2_debt = 8
local LIMB_REST_KEYS = {legs = "legsRestUntil", arms = "armsRestUntil"}
local CIRCULATION_COST_BONUS = 0.35
local CIRCULATION_REGEN_LOSS = 0.35
local SHOCK_STAMINA_MAX_LOSS = 0.25
--local Organism = hg.organism

local function circulationCostMul(org)
	return 1 + (hg.GetCirculatoryImpairment and hg.GetCirculatoryImpairment(org) or 0) * CIRCULATION_COST_BONUS
end

hg.organism.module.stamina = {}

local module = hg.organism.module.stamina

local function effortCoreMul(org, ...)
	local fatigue = 0
	for _, pool in ipairs({...}) do
		fatigue = max(fatigue, hg.GetLimbStaminaFatigue(org, pool))
	end
	return Lerp(fatigue, effort_core_shield, 1)
end

function hg.organism.ConsumeStamina(org, amount, effort)
	if not org or not org.stamina then return 0 end
	amount = math.max(tonumber(amount) or 0, 0)
	if amount <= 0 or hg_infstamina:GetBool() then return 0 end
	if effort then amount = amount * effortCoreMul(org, "arms") end
	amount = amount * circulationCostMul(org)

	local owner = org.owner
	amount = amount * (IsValid(owner) and owner.StaminaExhaustMul or 1)
	amount = amount * (IsValid(owner) and owner.GetTraitMultiplier and owner:GetTraitMultiplier("stamina_cost", 1) or 1)
	if IsValid(owner) and owner:IsPlayer() then amount = amount * (1 + math.Clamp(hg.GetCarryWeight(owner) / 100, 0, 1)) end
	amount = amount / (1 + math.max(org.berserk or 0, 0))
	local stamina = org.stamina
	local spent = math.min(stamina[1] or 0, amount)
	stamina[1] = math.max((stamina[1] or 0) - amount, 0)
	if spent > 0 then
		stamina.recoveryPenaltyUntil = CurTime() + recent_stamina_loss_hold_time
		stamina.recoveryPenaltyFadeUntil = stamina.recoveryPenaltyUntil + recent_stamina_loss_fade_time
	end
	return spent
end

function hg.organism.ConsumeLimbStamina(org, pool, amount)
	if not org or not org.stamina or not LIMB_REST_KEYS[pool] or hg_infstamina:GetBool() then return 0 end
	amount = math.max(tonumber(amount) or 0, 0)
	if amount <= 0 then return 0 end

	local stamina = org.stamina
	local owner = org.owner
	amount = amount * (IsValid(owner) and owner.StaminaExhaustMul or 1)
	amount = amount * (IsValid(owner) and owner.GetTraitMultiplier and owner:GetTraitMultiplier("stamina_cost", 1) or 1)
	if pool == "legs" then amount = amount * (1 + (stamina.weight or 0)) end
	amount = amount / (1 + math.max(org.berserk or 0, 0)) / (org.superfighter and 4 or 1)
	amount = amount * (1 + hg.GetLimbFatigue(org, pool) * fatigued_limb_cost_mul) * circulationCostMul(org)

	local current = stamina[pool] or hg.LIMB_STAMINA_MAX
	local limbFatigue = hg.GetLimbStaminaFatigue(org, pool)
	stamina[pool] = math.max(current - amount, 0)
	stamina[LIMB_REST_KEYS[pool]] = CurTime() + limb_stamina_rest_time

	local spent = current - stamina[pool]
	local coreCost = spent * (limbFatigue * fatigued_limb_core_share + limb_core_borrow_share) + (amount - spent) * empty_limb_core_share
	if coreCost > 0 then
		stamina[1] = math.max((stamina[1] or 0) - coreCost, 0)
		stamina.recoveryPenaltyUntil = CurTime() + recent_stamina_loss_hold_time
		stamina.recoveryPenaltyFadeUntil = stamina.recoveryPenaltyUntil + recent_stamina_loss_fade_time
	end

	hg.organism.StressGreenstickLimbs(org, pool, amount)
	return spent
end

local function recoverLimbStamina(stamina, pool, amount, now)
	if now < (stamina[LIMB_REST_KEYS[pool]] or 0) then return end
	stamina[pool] = min((stamina[pool] or hg.LIMB_STAMINA_MAX) + amount, hg.LIMB_STAMINA_MAX)
end

local function drainAimingArms(owner, org, timeValue)
	local wep = owner:GetActiveWeapon()
	if not IsValid(wep) or not wep.ishgwep or not wep.GetWeaponWeight then return end
	if wep.IsResting and wep:IsResting() then return end

	local aiming = owner:KeyDown(IN_ATTACK2) or (wep.IsZoom and wep:IsZoom())
	if not aiming then return end

	local drain = arm_aim_drain_per_second + wep:GetWeaponWeight() * arm_aim_drain_per_weight
	hg.organism.ConsumeLimbStamina(org, "arms", drain * timeValue)
end

function hg.organism.RecordMeleeExertion(org, amount)
	if not org or not org.stamina or hg_infstamina:GetBool() then return end
	local stamina = org.stamina
	local now = CurTime()
	local elapsed = math.max(now - (stamina.meleeExertionTime or now), 0)
	stamina.meleeExertion = math.max((stamina.meleeExertion or 0) - elapsed * 0.45, 0)
	stamina.meleeExertion = math.min(stamina.meleeExertion + math.max(tonumber(amount) or 0, 0) / 18, 8)
	stamina.meleeExertionTime = now
end

module[1] = function(org)

	org.adrenaline = 0

	org.adrenalineAdd = 0
	org._adrenalineHoldUntil = 0
	org.anger = 0
	org.angerCombatUntil = 0

	org.adrenalineStorage = 5



	org.stamina = {

		range = 60 * 4,

		regen = 1,

		regenMul = 1,

		sub = 0,

		subadd = 0,

		weight = 0,

		recoveryPenaltyUntil = 0,

		recoveryPenaltyFadeUntil = 0,

		meleeExertion = 0,

		meleeExertionTime = 0,

		max = 60 * 4,

		legs = hg.LIMB_STAMINA_MAX,

		arms = hg.LIMB_STAMINA_MAX,

		legsRestUntil = 0,

		armsRestUntil = 0,

	}

	-- The HUD receives these fields through the organism table and uses them
	-- for the encumbered moodle.
	org.weight = 0
	org.maxweight = 60



	org.energy = 0



	org.hemotransfusionshock = 0



	org.stamina[1] = org.stamina.range

	local owner = org.owner

	org.moveMaxSpeed = IsValid(owner) and owner:IsPlayer() and owner:GetMaxSpeed() or 250

end



module[2] = function(owner, org, timeValue)

	local stamina = org.stamina

	local now = CurTime()
	local K = hg.PsycheCombat
	if not hg_angry:GetBool() and (org.anger or 0) ~= 0 then
		org.anger = 0
		if org.psycheAnger ~= nil then org.psycheAnger = 0 end
	end
	local standing = (org.anger or 0) > 0 and angerOpponentStanding(org, now)
	if standing then
		org.angerOpponentWasUp = true
	elseif org.angerOpponentWasUp then
		org.angerOpponentWasUp = nil
		local opp = org.angerOpponent
		local oorg = IsValid(opp) and opp.organism
		local down = not IsValid(opp)
		if not down then
			if opp:IsPlayer() then
				down = not opp:Alive() or (oorg and (oorg.otrub or oorg.alive == false))
			else
				down = opp:Health() <= 0 or (oorg and (oorg.otrub or oorg.alive == false))
			end
		end
		if down then
			org.anger = math.max((org.anger or 0) - K.angerDownRelief, 0)
			org.angerCombatUntil = 0
			org.angerOpponent = nil
			if org.psycheAnger ~= nil then org.psycheAnger = org.anger end
			if hg.organism.AddHappiness then hg.organism.AddHappiness(org, K.angerDownHappiness) end
		end
	end
	if now > (org.angerCombatUntil or 0) then
		local rate = anger_decay_per_second * (standing and K.angerOpponentDecayMul or 1)
		org.anger = math.max((org.anger or 0) - timeValue * rate, 0)
	end
	if (org.anger or 0) >= 0.5 then
		org.angerLongFor = (org.angerLongFor or 0) + timeValue
		if org.angerLongFor > K.angerDepressionAfter and hg.organism.AddDepression then
			hg.organism.AddDepression(org, timeValue * K.angerDepressionRate * org.anger, "fight")
		end
	else
		org.angerLongFor = math.max((org.angerLongFor or 0) - timeValue * 2, 0)
	end

	local ragdolled = org.fake or (IsValid(owner) and IsValid(owner.FakeRagdoll))
	if ragdolled and not org.otrub and not org.needfake and not org.needotrub then
		org.angerFakeFor = (org.angerFakeFor or 0) + timeValue
	elseif not ragdolled then
		org.angerFakeFor = 0
	end
	local downFast = org.otrub or org.needfake or org.needotrub
	local downSlow = (org.angerFakeFor or 0) > K.angerFakeAfter
	if (downFast or downSlow) and (org.anger or 0) > 0 then
		local mul = downFast and K.angerDownFadeMul or K.angerFakeFadeMul
		local drop = math.min(org.anger, timeValue * anger_decay_per_second * mul)
		org.anger = org.anger - drop
		if org.psycheAnger ~= nil then org.psycheAnger = org.anger end
		if hg.organism.AddDepression then
			hg.organism.AddDepression(org, drop * K.angerDownDepression, "fight")
		end
	end

	

	local painfrommoving = (stamina.sub * (org.chest))//(stamina.sub * ((org.jaw == 1 and 1 or 0) + org.chest + (org.jawdislocation and 1 or 0)))

	//org.painadd = org.painadd + painfrommoving * timeValue * 5



	if painfrommoving > 0 then

		//org.owner:Notify("I should stop moving so much...", 30, "painfrommoving", 0, nil, Color(255, 0, 0))

	

		if (org.jaw == 1) or org.jawdislocation then

			//org.owner:Notify("My jaw is really hurting every move I make.", 60, "painfromjaw", 0, nil, Color(255, 210, 210))

		end



		if (org.chest > 0.25) then

			//org.owner:Notify("Breathing is painful. Something is wrong with my ribs.", 60, "painfromribs", 0, nil, Color(255, 210, 210))

		end

	end



	stamina.sub = 0

	local velLen = 0

	if owner:IsPlayer() then

		local wep = owner:GetActiveWeapon()

		local walk = owner:KeyDown(IN_FORWARD) or owner:KeyDown(IN_BACK) or owner:KeyDown(IN_MOVELEFT) or owner:KeyDown(IN_MOVERIGHT)

		velLen = max(min(owner:GetVelocity():Length(), org.moveMaxSpeed), 0) / (owner:GetRunSpeed() / hg_organism_stamina_sprint_mul:GetFloat())-- / ((IsValid(wep) and wep ~= NULL and wep:GetClass() == "weapon_hands_sh" and owner:KeyDown(IN_WALK)) and 1.3 or 0.58))

		--print(velLen)
		if (owner:OnGround() or owner:WaterLevel() >= 2) and walk and not owner:InVehicle() and owner.hg_isJogging and org.stamina[1] > 20 then
			stamina.sub = (owner:WaterLevel() >= 2 and 2 or 1) * (velLen ^ 0.5) * jog_stamina_cost
			hg.organism.ConsumeLimbStamina(org, "legs", leg_jog_drain_per_second * (velLen ^ 0.5) * timeValue)
		elseif (owner:OnGround() or owner:WaterLevel() >= 2) and walk and not owner:InVehicle() and owner.hg_isSprinting and org.stamina[1] > 20 then
			stamina.sub = (owner:WaterLevel() >= 2 and 2 or 1) * (velLen ^ 0.5) * sprint_stamina_cost
			hg.organism.ConsumeLimbStamina(org, "legs", leg_sprint_drain_per_second * (velLen ^ 0.5) * timeValue)
		end

		drainAimingArms(owner, org, timeValue)

		if owner.GetTraitMultiplier and (owner.hg_isJogging or owner.hg_isSprinting) then
			stamina.sub = stamina.sub * owner:GetTraitMultiplier("sprint_stamina_cost", 1)
		end
		if owner.hg_isSprinting and not owner:HasTrait("sprinter") and not owner:HasTrait("endurant") then
			stamina.sub = stamina.sub * untraited_sprint_stamina_cost
		end
		if owner.hg_isJogging or owner.hg_isSprinting then
			local combat = hg.GetCombatCondition and hg.GetCombatCondition(owner) or nil
			stamina.sub = stamina.sub * (combat and combat.sprintCost or 1)
		end

	end



	if org.superfighter then

		org.stamina.subadd = org.stamina.subadd / 4

	end



	if org.chest > 0.3 then

		org.lungsL[2] = math.min(org.lungsL[2] + stamina.sub / 200 * org.chest, 1)

		org.lungsR[2] = math.min(org.lungsR[2] + stamina.sub / 200 * org.chest, 1)

	end





	stamina.sub = stamina.sub + stamina.subadd
	local meleeElapsed = math.max(now - (stamina.meleeExertionTime or now), 0)
	stamina.meleeExertion = math.max((stamina.meleeExertion or 0) - meleeElapsed * 0.45, 0)
	stamina.meleeExertionTime = now
	stamina.sub = stamina.sub + math.max(stamina.meleeExertion - 1.25, 0) * 0.4

	local illnessSub = org.stamina_damage or 0
	stamina.sub = stamina.sub + illnessSub

	org.stamina_damage = 0
	stamina.activitySub = math.max(stamina.sub - illnessSub, 0)

	stamina.sub = stamina.sub * (owner.StaminaExhaustMul or 1)
	stamina.sub = stamina.sub * (owner.GetTraitMultiplier and owner:GetTraitMultiplier("stamina_cost", 1) or 1)

	stamina.sub = stamina.sub / (1 + org.berserk) * circulationCostMul(org)

	stamina.subadd = 0

	if owner:IsPlayer() then
		org.weight = hg.GetCarryWeight(owner)
		org.maxweight = 60
		stamina.weight = math.Clamp(org.weight / 100, 0, 1)
	else
		stamina.weight = 0
	end

	local muffed = owner.armors and owner.armors["face"] == "mask2"

	stamina.sub = stamina.sub + stamina.sub * stamina.weight * (muffed and 2 or 1)
	org.hungry = org.hungry or 0

	local perfusionMoveMul = math.Clamp(org.perfusionMoveMul or 1, 0.25, 1)
	local perfusionRegenMul = math.Clamp(org.perfusion or 1, 0.18, 1)
	local hypotensionStaminaMul = 1 - math.Clamp(org.hypotension or 0, 0, 1) * 0.45
	local heatWeakness = math.Clamp(math.Remap(org.temperature or 36.7, 38, 41, 0, 0.65), 0, 0.65)
	local heatStaminaMul = 1 - heatWeakness * 0.55
	org.heatWeakness = heatWeakness
	local traitStaminaMax = owner.GetTraitMultiplier and owner:GetTraitMultiplier("stamina_max", 1) or 1
	stamina.max = ((org.superfighter and 2 or 1) * ((stamina.range * (1 - (org.pneumothorax) / 2) + org.adrenaline * 20 ) * (org.metabolicStaminaMul or math.max(1 - org.hemotransfusionshock, 0.2))) * math.max(1 - (org.hungry/100),0.65) * math.Clamp(0.55 + perfusionMoveMul * 0.45, 0.55, 1) * hypotensionStaminaMul) * heatStaminaMul * traitStaminaMax
	stamina.max = stamina.max * (1 - (hg.GetShockImpairment and hg.GetShockImpairment(org) or 0) * SHOCK_STAMINA_MAX_LOSS)
	stamina[1] = math.min(stamina[1], stamina.max)
	local staminaFraction = math.Clamp(stamina[1] / math.max(stamina.max, 1), 0, 1)
	local lowStamina = 1 - staminaFraction
	local staminaDrainMul = Lerp(lowStamina, 1, low_stamina_drain_max_mul)
	local staminaRecoveryMul = Lerp(lowStamina, 1, low_stamina_recovery_min_mul)
	local staminaBeforeDrain = stamina[1]
	local effortSub = max(stamina.sub - illnessSub, 0) * effortCoreMul(org, "legs", "arms") + min(illnessSub, stamina.sub)
	stamina[1] = max(stamina[1] - effortSub * staminaDrainMul * timeValue * 12 * (2 - (org.o2[1] / org.o2.range)), 0)
	if staminaBeforeDrain - stamina[1] > 0.01 then
		stamina.recoveryPenaltyUntil = CurTime() + recent_stamina_loss_hold_time
		stamina.recoveryPenaltyFadeUntil = stamina.recoveryPenaltyUntil + recent_stamina_loss_fade_time
	end
	if stamina.max > 100 then

	end

	
	
	//local old = stamina[1]

	local pulseMultiplier = math.Clamp((org.heartbeat or 70) / 70, 0.8, 1.5)

	-- Slower stamina recovery with damaged lungs
	local lungDamage = (org.lungsL[1] + org.lungsR[1]) / 2
	local lungRecoveryMultiplier = math.max(1 - lungDamage, 0.3)
	-- Apply breathing penalty from spine3 damage
	local breathingMul = org.breathing or 1
	local recentLossRecoveryMul = 1
	local ledgeHang = now < (stamina.ledgeUntil or 0) and stamina.ledge or 0
	if now < (stamina.recoveryPenaltyUntil or 0) then
		recentLossRecoveryMul = recent_stamina_loss_recovery_min_mul
	elseif now < (stamina.recoveryPenaltyFadeUntil or 0) then
		local fadeProgress = math.Clamp((now - stamina.recoveryPenaltyUntil) / recent_stamina_loss_fade_time, 0, 1)
		recentLossRecoveryMul = Lerp(fadeProgress, recent_stamina_loss_recovery_min_mul, 1)
	end
	recentLossRecoveryMul = Lerp(ledgeHang, recentLossRecoveryMul, 1)

	local postureRecoveryMul = 1
	if owner:IsPlayer() then
		local character = hg.GetCurrentCharacter(owner)
		local ragdolled = IsValid(owner.FakeRagdoll) or org.fake or (character and character:IsRagdoll())
		local climbing = IsValid(character) and character:IsRagdoll() and ((IsValid(character.ConsLH) and character.ConsLH.ZCClimbGrip) or (IsValid(character.ConsRH) and character.ConsRH.ZCClimbGrip))
		if ragdolled and not climbing then
			postureRecoveryMul = 1.55
		elseif owner:Crouching() then
			postureRecoveryMul = 1.25
		end
	end
	local physiologyRecoveryMul = hg.organism.GetLimitingReserve(
		(org.o2[1] or 0) / math.max(org.o2.range or 30, 1),
		perfusionRegenMul,
		lungRecoveryMultiplier,
		breathingMul,
		org.holdingbreath and 0 or 1,
		org.lungsfunction and 1 or 0
	)

	local limbsExerting = now < (stamina.legsRestUntil or 0) or now < (stamina.armsRestUntil or 0)
	stamina[1] = min(stamina[1] + (limbsExerting and 0 or 1) * stamina.regen * (stamina.regenMul or 1) * staminaRecoveryMul * recentLossRecoveryMul * timeValue * stamina_recovery_per_second * (org.noradrenaline / 2 + 1) * (org.adrenaline / 16 + 1) * (org.satiety/700 + 1) * pulseMultiplier * postureRecoveryMul * (1 + ledgeHang * ledge_hang_recovery_bonus) * physiologyRecoveryMul * (1 - heatWeakness * 0.65) * (owner.GetTraitMultiplier and owner:GetTraitMultiplier("stamina_recovery", 1) or 1) * (1 - (hg.GetCirculatoryImpairment and hg.GetCirculatoryImpairment(org) or 0) * CIRCULATION_REGEN_LOSS), stamina.max)
	stamina.regenMul = math.Approach(stamina.regenMul or 1, 1, timeValue * (org.BlockRegenRecoverRate or 0.25))

	local coreFatigue = hg.GetCoreFatigue(org)
	local limbRecovery = limb_stamina_recovery_per_second * timeValue * postureRecoveryMul * physiologyRecoveryMul * (1 - heatWeakness * 0.65) * (owner.GetTraitMultiplier and owner:GetTraitMultiplier("stamina_recovery", 1) or 1) * Lerp(coreFatigue, 1, core_fatigue_limb_recovery_min_mul)
	local jogging = owner:IsPlayer() and owner.hg_isJogging and owner:GetVelocity():LengthSqr() > 1
	recoverLimbStamina(stamina, "legs", limbRecovery * leg_recovery_mul * (jogging and leg_jog_recovery_mul or 1), now)
	recoverLimbStamina(stamina, "arms", limbRecovery, now)
	org.aiming_fatigue = hg.GetLimbFatigue(org, "arms") * arm_aim_fatigue_scale

	local legsWorking = now < (stamina.legsRestUntil or 0)
	local armsWorking = now < (stamina.armsRestUntil or 0)
	stamina.o2Strain = (legsWorking and hg.GetLimbStaminaFatigue(org, "legs") * leg_fatigue_o2_debt or 0)
		+ (armsWorking and hg.GetLimbStaminaFatigue(org, "arms") * arm_fatigue_o2_debt or 0)
		+ ((legsWorking or armsWorking or stamina.sub > 0.05) and coreFatigue * core_fatigue_o2_debt or 0)



	-- local painfrommoving = (stamina[1] < 150 and 1 or 0) * (stamina[1] - old) * (org.chest)

	-- org.painadd = org.painadd + painfrommoving * timeValue * 5



	if org.nextAdrenalineRegen and org.nextAdrenalineRegen < CurTime() then
		org.adrenalineStorage = math.Approach(org.adrenalineStorage, 5, timeValue / 90 * adrenalineRegenMul(org))
	end



	-- if painfrommoving > 0 then

	-- 	if (org.chest > 0.25) then

	-- 		org.owner:Notify("Breathing is painful. Something is wrong with my ribs.", 60, "painfromribs", 0, nil, Color(255, 210, 210))

	-- 	end

	-- end

		if hg_infstamina:GetBool() then

		stamina.sub = 0

		stamina[1] = stamina.max

		stamina.legs = hg.LIMB_STAMINA_MAX

		stamina.arms = hg.LIMB_STAMINA_MAX

		org.aiming_fatigue = 0

		stamina.o2Strain = 0

	end

end



function hg.organism.SpendAdrenaline(org, amount, cap)
	local storage = org.adrenalineStorage or 0
	local spent = math.min(amount, storage, (cap or 5) - (org.adrenaline or 0))
	if spent <= 0 then return 0 end

	org.adrenaline = (org.adrenaline or 0) + spent
	org.adrenalineStorage = storage - spent
	org.nextAdrenalineRegen = CurTime() + 30

	return spent
end

function hg.organism.AddNaturalAdrenaline(org, fAmount)

	if org.otrub and not org.heartstop then return end

	if fAmount < 0 then return end
	local owner = org.owner
	if IsValid(owner) and owner.GetTraitMultiplier then
		fAmount = fAmount * owner:GetTraitMultiplier(fAmount <= 0.5 and "trivial_adrenaline" or "combat_adrenaline", 1)
	end

	fAmount = fAmount * 0.45 * hg.organism.GetAdrenalineGainMul(org)
	if org.heartstop then fAmount = fAmount * 0.75 end

	org.adrenalineReserveEffectiveness = math.Clamp((org.adrenalineStorage or 0) / 5, 0, 1)

	local amt = hg.organism.SpendAdrenaline(org, fAmount)
	if amt <= 0 then return end

	org._adrenalineHoldUntil = math.max(org._adrenalineHoldUntil or 0, CurTime() + math.Clamp(amt * 2, 1, 8))

end

local trauma_adrenaline_chance = 0.8
local trauma_adrenaline_chance_dry = 0.55
local trauma_adrenaline_floor = 1
local trauma_adrenaline_roll_window = 0.6
local trauma_adrenaline_skip_roll = 1.5

function hg.organism.AddTraumaAdrenaline(org, fAmount)
	if org.otrub and not org.heartstop then return end

	local now = CurTime()
	if (org.adrenaline or 0) < trauma_adrenaline_skip_roll then
		if now >= (org._traumaAdrenalineRollUntil or 0) then
			local reserveK = math.Clamp((org.adrenalineStorage or 0) / 5, 0, 1)
			local chance = Lerp(reserveK, trauma_adrenaline_chance_dry, trauma_adrenaline_chance)
			org._traumaAdrenalineRollPass = math.random() < chance
			org._traumaAdrenalineRollUntil = now + trauma_adrenaline_roll_window
		end
		if not org._traumaAdrenalineRollPass then return end
	end

	hg.organism.AddNaturalAdrenaline(org, fAmount)

	if now < (org.betaBlockerUntil or 0) then return end
	if hg.organism.SpendAdrenaline(org, trauma_adrenaline_floor - (org.adrenaline or 0), trauma_adrenaline_floor) <= 0 then return end
	org._adrenalineHoldUntil = math.max(org._adrenalineHoldUntil or 0, now + 3)
end

function hg.organism.RileAnger(org, amount, adrenalineAmount, opponent)
	if not org or not org.alive or org.otrub then return end
	if not hg_angry:GetBool() then return end
	if IsValid(opponent) and (opponent:IsPlayer() or opponent:IsNPC()) then
		org.angerOpponent = opponent
		org.angerOpponentUntil = CurTime() + 45
	end
	amount = math.max(amount or 0, 0)
	if CurTime() < (org.betaBlockerUntil or 0) then amount = amount * hg.PsycheCombat.betaBlockMul end
	adrenalineAmount = math.max(adrenalineAmount == nil and amount * 2 or adrenalineAmount, 0)
	if amount > 0 and hg.GetPsycheTraining then amount = amount * Lerp(hg.GetPsycheTraining(org.owner), 1, hg.PsycheCombat.trainedAngerMul) end
	if amount > 0 then
		org.anger = math.Clamp((org.anger or 0) + amount, 0, 1)
		org.angerCombatUntil = math.max(org.angerCombatUntil or 0, CurTime() + anger_combat_hold_time)
		if org.psycheAnger ~= nil then
			org.psycheAnger = org.anger
			org.psycheAngerLastHit = CurTime()
		end
	end
end


local entMeta = FindMetaTable("Entity")



function entMeta:AddNaturalAdrenaline(fAmount)

	local org = self.organism



	if !org then return end



	hg.organism.AddNaturalAdrenaline(org, fAmount)

end

function entMeta:AddTraumaAdrenaline(fAmount)
	local org = self.organism
	if !org then return end
	hg.organism.AddTraumaAdrenaline(org, fAmount)
end



local vecZero = Vector(0, 0, 0)

hook.Add("FinishMove", "!homigrad-organism", function(ply, move)

	local vel = move:GetFinalJumpVelocity()



	if !ply.organism then return end



	if vel ~= vecZero then
		ply.organism.stamina[1] = max(ply.organism.stamina[1] - ply:GetJumpPower() / 10,0)
		hg.organism.ConsumeLimbStamina(ply.organism, "legs", leg_jump_cost)
	end
	ply.organism.moveMaxSpeed = move:GetMaxSpeed()

end)
