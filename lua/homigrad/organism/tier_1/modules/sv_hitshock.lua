hg.organism = hg.organism or {}

hg.organism.HitShockConfig = {
	minPower = 8,
	fullPower = 55,
	maxSeverity = 1.5,
	minSeverity = 0.18,
	roll = {min = 0.35, max = 1.35},
	badRoll = {chance = 0.12, min = 1.5, max = 2.1},
	masked = {adrenalineStart = 0.4, adrenalineRange = 1.6, bonus = 0.6},
	zerlkersMul = 0.4,
	shockCeiling = 55,
	disorientationCeiling = 5,
	consciousnessSeverity = 0.6,
	consciousnessFloor = 0.35,
	punchSeverity = 0.75,
	sharpStoppedShare = 0.15,
	regions = {
		head = {power = 1.3, absorbed = 0.55, shock = 10, immobilization = 10, disorientation = 3.2, consciousness = 0.22, punch = 7},
		chest = {power = 1, absorbed = 0.4, shock = 17, immobilization = 12, stamina = 40, punch = 4},
		stomach = {power = 1, absorbed = 0.35, shock = 20, immobilization = 18, stamina = 28, punch = 4},
		leg = {power = 1, absorbed = 0.35, shock = 10, immobilization = 26, limb = "legs", limbStamina = 40, punch = 3},
		arm = {power = 0.9, absorbed = 0.3, shock = 8, immobilization = 4, limb = "arms", limbStamina = 45, punch = 3},
	},
}

local IMPACT_DAMAGE = DMG_BULLET + DMG_BUCKSHOT + DMG_SLASH + DMG_CLUB + DMG_CRUSH + DMG_BLAST + DMG_FALL + DMG_VEHICLE

local regionByHitgroup = {
	[HITGROUP_HEAD] = "head",
	[HITGROUP_STOMACH] = "stomach",
	[HITGROUP_LEFTLEG] = "leg",
	[HITGROUP_RIGHTLEG] = "leg",
	[HITGROUP_LEFTARM] = "arm",
	[HITGROUP_RIGHTARM] = "arm",
}

local pending = {}

local function getPainMask(org, config)
	local adrenaline = ((org.adrenaline or 0) - config.adrenalineStart) / config.adrenalineRange
	local analgesia = (org.analgesia or 0) + (org.painkiller or 0) * 0.3

	return math.Clamp(math.max(adrenaline, analgesia), 0, 1)
end

local function rollSeverity(power, config)
	local base = math.Clamp((power - config.minPower) / (config.fullPower - config.minPower), 0, config.maxSeverity)
	local roll = config.roll
	if math.random() < config.badRoll.chance then roll = config.badRoll end

	return math.min(base * math.Rand(roll.min, roll.max), config.maxSeverity)
end

local function raiseTo(current, amount, ceiling)
	return math.max(current, math.min(current + amount, ceiling))
end

local function applyRegion(org, regionName, power)
	local config = hg.organism.HitShockConfig
	local region = config.regions[regionName]
	local severity = rollSeverity(power * region.power, config)
	if severity < config.minSeverity then return end

	local strength = severity * (1 + getPainMask(org, config.masked) * config.masked.bonus)
	strength = strength / math.max(org.traumaResistanceMul or 1, 1)
	if (org.zerlkers or 0) > 0 then strength = strength * config.zerlkersMul end

	org.shock = raiseTo(org.shock or 0, region.shock * strength, config.shockCeiling)
	hg.organism.AddImmobilization(org, region.immobilization * strength)

	if region.stamina then hg.organism.ConsumeStamina(org, region.stamina * strength) end
	if region.limb then hg.organism.ConsumeLimbStamina(org, region.limb, region.limbStamina * strength) end
	if region.disorientation then
		org.disorientation = raiseTo(org.disorientation or 0, region.disorientation * strength,
			config.disorientationCeiling)
	end
	if region.consciousness and severity >= config.consciousnessSeverity then
		local consciousness = org.consciousness or 1
		org.consciousness = math.min(consciousness,
			math.max(consciousness - region.consciousness * strength, config.consciousnessFloor))
	end

	local owner = org.owner
	if severity >= config.punchSeverity and owner:IsPlayer() then
		local punch = region.punch * severity
		owner:ViewPunch(Angle(math.Rand(-punch, punch), math.Rand(-punch, punch), math.Rand(-punch, punch) * 0.5))
	end
end

local function resolve(org)
	local hits = pending[org]
	pending[org] = nil
	if not hits or not IsValid(org.owner) or not org.alive or org.otrub then return end

	for regionName, power in pairs(hits) do
		applyRegion(org, regionName, power)
	end
end

function hg.organism.QueueHitShock(org, hitgroup, rawDamage, throughDamage, damageType)
	if not org or org.superfighter or org.godmode or org.otrub then return end
	if bit.band(damageType, IMPACT_DAMAGE) == 0 then return end

	local config = hg.organism.HitShockConfig
	local regionName = regionByHitgroup[hitgroup] or "chest"
	local sharpStopped = org.lastArmorSharpStopped and bit.band(damageType, DMG_SLASH) ~= 0
	local absorbedShare = sharpStopped and config.sharpStoppedShare or config.regions[regionName].absorbed
	local power = throughDamage + math.max(rawDamage - throughDamage, 0) * absorbedShare
	if power <= 0 then return end

	local hits = pending[org]
	if not hits then
		hits = {}
		pending[org] = hits
		timer.Simple(0, function() resolve(org) end)
	end

	hits[regionName] = (hits[regionName] or 0) + power
end
