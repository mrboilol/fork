local Thoughts = hg.Thoughts
local T = hg.ThoughtText

local ACCIDENT_WINDOW = 60
local ACCIDENT_MIN_DAMAGE = 15
local ACCIDENT_TYPES = bit.bor(DMG_FALL, DMG_CRUSH, DMG_VEHICLE, DMG_SLASH, DMG_BLAST)

local function num(org, key, default)
	return tonumber(org[key]) or default or 0
end

function Thoughts.IsAccident(org)
	return org and org.accidentAt and CurTime() - org.accidentAt < ACCIDENT_WINDOW or false
end

Thoughts.RegisterDemeanor("resigned", 100, function(ply, org)
	return Thoughts.IsAccident(org)
end, {
	pools = {
		near_death_light = T.near_death_resigned,
		near_death_moderate = T.near_death_resigned,
		near_death_severe = T.near_death_resigned,
		near_death_positive = T.near_death_resigned,
		dying_depression = T.dying_resigned,
		despair = {hopelessness = T.dying_resigned, desolation = T.dying_resigned, givingUp = T.dying_resigned},
	},
})

Thoughts.RegisterDemeanor("despairing", 80, function(ply, org)
	return num(org, "depression") >= 0.25 or math.max(num(org, "hopelessness"), num(org, "desolation"), num(org, "resignation")) >= 0.55
end, {
	pools = {
		near_death_light = T.dying_depression[1],
		near_death_moderate = T.dying_depression[2],
		near_death_severe = T.dying_depression[3],
		near_death_positive = T.dying_depression[2],
		fear_ironic = T.fear,
	},
})

Thoughts.RegisterDemeanor("hopeful", 60, function(ply, org)
	local fear, goodmood = num(org, "fear"), num(org, "goodmood")
	return goodmood > 0.5 and fear < 1 or num(org, "adrenaline") > 1.3 and fear < 0.5
end, {
	pools = {
		near_death_moderate = T.near_death_positive,
	},
	extra = {
		near_death_severe = T.near_death_positive,
		fear = T.near_death_positive,
	},
})

Thoughts.RegisterDemeanor("poetic", 40, function(ply, org)
	return num(org, "fear") > 0.75
end, {
	pools = {
		near_death_moderate = T.near_death_poetic,
		near_death_severe = T.near_death_poetic,
		near_death_positive = T.near_death_poetic,
	},
})

Thoughts.RegisterDemeanor("ironic", 20, function(ply, org)
	return num(org, "goodmood") >= 0.25 and num(org, "fear") <= 0.5
end, {
	extra = {
		fear = T.fear_ironic,
		near_death_light = T.fear_ironic,
	},
})

if SERVER then
	hook.Add("EntityTakeDamage", "HG_ThoughtAccident", function(target, dmginfo)
		if dmginfo:GetDamage() < ACCIDENT_MIN_DAMAGE or bit.band(dmginfo:GetDamageType(), ACCIDENT_TYPES) == 0 then return end

		local ply = target:IsPlayer() and target or hg.RagdollOwner and hg.RagdollOwner(target)
		if not IsValid(ply) or not ply:IsPlayer() then return end

		local org = ply.organism
		if org then org.accidentAt = CurTime() end
	end)

	hook.Add("Player Spawn", "HG_ThoughtAccident", function(ply)
		if ply.organism then ply.organism.accidentAt = nil end
	end)
end
