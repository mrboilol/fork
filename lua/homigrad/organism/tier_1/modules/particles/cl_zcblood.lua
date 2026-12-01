ZCBlood = ZCBlood or {}

local util_TraceLine = util.TraceLine
local table_remove = table.remove

local hg_supercheapblood = ConVarExists("hg_supercheapblood") and GetConVar("hg_supercheapblood") or CreateClientConVar("hg_supercheapblood", 0, true, false, "0 = advanced blood, 1 = cheapest old Z-City blood, 2 = ZCici blood (1 and 2 turn AdvancedBlood off)", 0, 2)

local function isActive()
	return hg_supercheapblood:GetInt() == 2
end

local function poolsActive()
	return hg_supercheapblood:GetInt() >= 1
end

local dropFit = {0.1289, 0.1875, 0.1836, 0.2305, nil, 0.1289, 0.3203, 0.1406, 0.1211, 0.1016, 0.1875}
local arterialDropFit = {[12] = 0.1992, [13] = 0.2773}
local dropTierScale = 0.07
local arterialDropScale = 1.35

local function scaleDrop(name, tier, fit)
	Material("zcblood/drops/" .. name .. "_" .. tier):SetFloat("$decalscale", tier * dropTierScale * fit)
end

local function scaleDrops()
	for tier = 1, 5 do
		for shape, fit in pairs(dropFit) do
			scaleDrop("drop" .. shape, tier, fit)
			scaleDrop("adrop" .. shape, tier, fit * arterialDropScale)
		end
		for shape, fit in pairs(arterialDropFit) do
			scaleDrop("adrop" .. shape, tier, fit * arterialDropScale)
		end
	end
end

scaleDrops()
hook.Add("InitPostEntity", "zcblood_dropscale", scaleDrops)

local landFloorZ = 0.7
local landMemory = 4
local landings = {}

local stainCell = 32
local stainCap = 4000
local stains, stainCount = {}, 0

local function addStain(pos, artery)
	if stainCount >= stainCap then stains, stainCount = {}, 0 end

	local key = math.floor(pos.x / stainCell) .. " " .. math.floor(pos.y / stainCell)
	local list = stains[key]
	if not list then
		list = {}
		stains[key] = list
	end

	list[#list + 1] = {pos = pos, artery = artery and true or false}
	stainCount = stainCount + 1
end

function ZCBlood.AddStain(pos, normal, artery)
	if normal.z > landFloorZ then addStain(pos, artery) end
end

local engineDecal = util.ZCBloodEngineDecal or util.Decal
util.ZCBloodEngineDecal = engineDecal

function util.Decal(name, start, finish, filter)
	local mapped = isActive() and ZCBlood.DecalMap[name]
	if mapped then
		name = mapped

		local normal = (start - finish):GetNormalized()
		if normal.z > landFloorZ then
			local pos = (start + finish) * 0.5
			addStain(pos, string.find(name, "Arterial", 1, true) ~= nil)
			if IsValid(filter) then landings[filter] = {pos = pos, time = CurTime()} end
		end
	end

	return engineDecal(name, start, finish, filter)
end

local poolShapes = 6
local poolBaseMat = "zcblood/pools/blood"
local poolMinSize, poolMaxSize = 5, 80
local poolSizePerMl = 0.6
local poolSpreadRate, poolSpreadShare = 25, 0.5
local poolStillSpeed, poolStillTime = 5, 3
local poolMoveBreak = 64
local poolDieScale = 100
local poolAlpha = 255
local poolLift = 0.2
local poolEatReach = 0.8
local poolEatStep = 0.5
local poolEatVolume = 3
local poolLife, poolFade = 300, 10
local poolCap = 160
local poolFallbackBone = "ValveBiped.Bip01_Spine"
local arterialWeight = 3
local landFallback = 5
local poolJoinDist = 16
local dropSpotSize = 8
local dropSpotDrops = 5
local dropSpotMemory = 60
local dropSpotCap = 4000
local dropPoolReach = 6
local dropPoolHeight = 4
local bodyFeedMemory = 1
local poolVenousColor = Color(121, 104, 128)
local poolArterialColor = Color(255, 255, 255)
local poolTintRate = 0.35

local pools = {}
local tracking = {}
local spots, spotCount = {}, 0

local function isSolid(pos)
	return bit.band(util.PointContents(pos), CONTENTS_SOLID) == CONTENTS_SOLID
end

local function maxPoolSize(pos, limit)
	for size = 1, limit do
		for x = -1, 1 do
			for y = -1, 1 do
				if x ~= 0 or y ~= 0 then
					local spot = pos + Vector(x * size, y * size, 0)
					local start = spot + vector_up
					if not isSolid(start) and not util_TraceLine({start = start, endpos = spot - vector_up * 4, mask = MASK_DEADSOLID}).Hit then
						return size - 1
					end
				end
			end
		end
	end

	return limit
end

local function bleedingPos(ent, wounds, arterial)
	local best, bestFlow

	for _, wound in pairs(wounds or {}) do
		local flow = wound[1] or 0
		if flow > 0 and (not bestFlow or flow > bestFlow) then best, bestFlow = wound, flow end
	end
	for _, wound in pairs(arterial or {}) do
		local flow = (wound[1] or 0) * arterialWeight
		if flow > 0 and (not bestFlow or flow > bestFlow) then best, bestFlow = wound, flow end
	end

	local pos = best and hg.organism.GetWoundTransform(ent, best)
	if pos then return pos end

	local bone = ent:LookupBone(poolFallbackBone)
	return bone and ent:GetBonePosition(bone) or ent:GetPos()
end

local function arterialShare(wounds, arterial)
	local venousFlow, arterialFlow = 0, 0

	for _, wound in pairs(wounds or {}) do
		venousFlow = venousFlow + math.max(wound[1] or 0, 0)
	end
	for _, wound in pairs(arterial or {}) do
		arterialFlow = arterialFlow + math.max(wound[1] or 0, 0) * arterialWeight
	end

	local total = venousFlow + arterialFlow
	return total > 0 and arterialFlow / total or 0
end

local function addBlood(pool, volume, share)
	pool.volume = pool.volume + volume
	pool.arterial = pool.arterial + volume * share
end

local function tintPool(pool, dt)
	local target = pool.volume > 0 and math.Clamp(pool.arterial / pool.volume, 0, 1) or 0
	local mix = pool.mix and math.Approach(pool.mix, target, poolTintRate * dt) or target
	if mix == pool.mix then return end
	pool.mix = mix

	pool.particle:SetColor(
		Lerp(mix, poolVenousColor.r, poolArterialColor.r),
		Lerp(mix, poolVenousColor.g, poolArterialColor.g),
		Lerp(mix, poolVenousColor.b, poolArterialColor.b)
	)
end

local function removePool(pool)
	local particle = pool.particle
	particle:SetLifeTime(0)
	particle:SetDieTime(0.05)
	particle:SetStartSize(0)
	particle:SetEndSize(0)
	pool.dead = true
end

local function addLayer(emitter, mat, pos, ang, size, alpha)
	local particle = emitter:Add(mat, pos)
	particle:SetStartSize(0)
	particle:SetEndSize(size)
	particle:SetDieTime(poolDieScale)
	particle:SetLifeTime(0)
	particle:SetStartAlpha(alpha)
	particle:SetEndAlpha(alpha)
	particle:SetAngles(ang)
	particle:SetLighting(true)
	return particle
end

local function poolRadius(pool)
	return math.min(math.sqrt(pool.shown) * poolSizePerMl, pool.size)
end

local function eatStains(pool, radius)
	local reach = radius * poolEatReach
	local reachSqr = reach * reach
	local center = pool.pos
	local eaten, eatenArterial = 0, 0

	for x = math.floor((center.x - reach) / stainCell), math.floor((center.x + reach) / stainCell) do
		for y = math.floor((center.y - reach) / stainCell), math.floor((center.y + reach) / stainCell) do
			local list = stains[x .. " " .. y]
			for i = list and #list or 0, 1, -1 do
				local stain = list[i]
				local pos = stain.pos
				if math.abs(pos.z - center.z) < dropPoolHeight and pos:DistToSqr(center) < reachSqr then
					table_remove(list, i)
					eaten = eaten + 1
					if stain.artery then eatenArterial = eatenArterial + 1 end
				end
			end
		end
	end

	stainCount = stainCount - eaten
	if eaten > 0 then addBlood(pool, eaten * poolEatVolume, eatenArterial / eaten) end
end

local function poolAt(pos)
	for _, pool in ipairs(pools) do
		if not pool.dead then
			local reach = poolRadius(pool) + poolJoinDist
			if pos:DistToSqr(pool.pos) < reach * reach then return pool end
		end
	end
end

local function startPool(ent, from)
	local trace = util_TraceLine({start = from + vector_up * 16, endpos = from - vector_up * 128, mask = MASK_DEADSOLID, filter = ent})
	if not trace.Hit then return end

	local size = maxPoolSize(trace.HitPos, poolMaxSize)
	if size < poolMinSize then return end

	local ang = trace.HitNormal:Angle()
	ang.roll = math.random(0, 360)

	local emitter = ParticleEmitter(trace.HitPos, true)
	local shape = math.random(poolShapes)
	local particle = addLayer(emitter, poolBaseMat .. shape, trace.HitPos + trace.HitNormal * poolLift, ang, size, poolAlpha)
	emitter:Finish()

	if #pools >= poolCap then removePool(table_remove(pools, 1)) end

	local pool = {particle = particle, pos = trace.HitPos, size = size, volume = 0, arterial = 0, shown = 0, grown = CurTime(), ate = 0}
	pools[#pools + 1] = pool
	return pool
end

local function poolUnder(pos)
	for _, pool in ipairs(pools) do
		if not pool.dead and math.abs(pool.pos.z - pos.z) < dropPoolHeight then
			local reach = poolRadius(pool) + dropPoolReach
			if pos:DistToSqr(pool.pos) < reach * reach then return pool end
		end
	end
end

local function dropSpot(pos)
	local key = math.Round(pos[1] / dropSpotSize) .. " " .. math.Round(pos[2] / dropSpotSize) .. " " .. math.Round(pos[3] / dropSpotSize)
	local spot = spots[key]
	if spot and CurTime() - spot.time <= dropSpotMemory then return spot end

	if spotCount >= dropSpotCap then spots, spotCount = {}, 0 end
	spotCount = spotCount + 1
	spot = {drops = 0, volume = 0, arterial = 0, time = CurTime()}
	spots[key] = spot
	return spot
end

function ZCBlood.LandDrop(pos, volume, owner, artery)
	local share = artery and 1 or 0
	local time = CurTime()
	if IsValid(owner) then landings[owner] = {pos = pos, time = time} end

	local spot = dropSpot(pos)
	spot.time = time
	spot.drops = spot.drops + 1
	local stacked = spot.drops >= dropSpotDrops

	local pool = poolUnder(pos)
	if not pool then
		spot.volume = spot.volume + volume
		spot.arterial = spot.arterial + volume * share
		if not stacked or spot.failed then return stacked end

		pool = startPool(nil, pos)
		if not pool then
			spot.failed = true
			return true
		end
		pool.volume = spot.volume
		pool.arterial = spot.arterial
		spot.volume, spot.arterial = 0, 0
	elseif not pool.bodyFed or time - pool.bodyFed > bodyFeedMemory then
		addBlood(pool, volume, share)
	end
	pool.grown = time

	local radius = poolRadius(pool)
	return stacked or pos:DistToSqr(pool.pos) < radius * radius
end

local function recentLanding(ent, owner)
	local best
	for _, key in ipairs({ent, owner}) do
		local land = landings[key]
		if land and CurTime() - land.time < landMemory and (not best or land.time > best.time) then best = land end
	end

	if best and best.pos:DistToSqr(ent:GetPos()) < poolMoveBreak * poolMoveBreak then return best.pos end
end

local function feedPool(ent, bleed, wounds, arterial, dt, owner)
	local state = tracking[ent]
	if not state then
		state = {}
		tracking[ent] = state
	end

	if ent:GetVelocity():Length() > poolStillSpeed then
		state.stillSince = nil
		return
	end

	state.stillSince = state.stillSince or CurTime()
	if bleed <= 0 or CurTime() - state.stillSince < poolStillTime then return end

	local landed = recentLanding(ent, owner)
	local pool = state.pool
	while pool and pool.mergedInto do pool = pool.mergedInto end
	if pool and (pool.dead or ent:GetPos():DistToSqr(pool.pos) > poolMoveBreak * poolMoveBreak) then pool = nil end
	if pool and landed then
		local reach = poolRadius(pool) + poolJoinDist
		if landed:DistToSqr(pool.pos) > reach * reach then pool = nil end
	end
	if not pool then
		local from = landed or CurTime() - state.stillSince > poolStillTime + landFallback and bleedingPos(ent, wounds, arterial)
		if not from then return end
		pool = poolAt(from) or startPool(ent, from)
		state.pool = pool
		if not pool then return end
	end

	addBlood(pool, bleed * dt, arterialShare(wounds, arterial))
	pool.grown = CurTime()
	pool.bodyFed = pool.grown
end

local function mergePools()
	for i = #pools, 1, -1 do
		local small = pools[i]
		if not small.dead then
			for _, big in ipairs(pools) do
				if big ~= small and not big.dead then
					local reach = math.max(poolRadius(big), poolRadius(small))
					if big.shown >= small.shown and small.pos:DistToSqr(big.pos) < reach * reach then
						big.volume = big.volume + small.volume
						big.arterial = big.arterial + small.arterial
						big.shown = big.shown + small.shown
						big.grown = math.max(big.grown, small.grown)
						small.mergedInto = big
						removePool(small)
						break
					end
				end
			end
		end
	end
end

local function holdPools(dt)
	local time = CurTime()
	mergePools()

	for i = #pools, 1, -1 do
		local pool = pools[i]
		local age = time - pool.grown

		if pool.dead or age > poolLife + poolFade then
			if not pool.dead then removePool(pool) end
			table_remove(pools, i)
		else
			pool.shown = math.Approach(pool.shown, pool.volume, math.max(poolSpreadRate, (pool.volume - pool.shown) * poolSpreadShare) * dt)
			local frac = math.min(math.sqrt(pool.shown) * poolSizePerMl / pool.size, 0.999)
			local fade = age > poolLife and 1 - (age - poolLife) / poolFade or 1

			tintPool(pool, dt)

			local particle = pool.particle
			particle:SetLifeTime(frac * poolDieScale)
			if fade < 1 then
				particle:SetStartAlpha(poolAlpha * fade)
				particle:SetEndAlpha(poolAlpha * fade)
			end

			local radius = poolRadius(pool)
			if radius - pool.ate >= poolEatStep then
				pool.ate = radius
				eatStains(pool, radius)
			end
		end
	end
end

local lastPoolThink = CurTime()

hook.Add("Think", "zcblood_pools", function()
	local time = CurTime()
	local dt = time - lastPoolThink
	lastPoolThink = time
	if not poolsActive() then return end

	local fakes = {}

	for _, ply in player.Iterator() do
		if ply:Alive() then
			local rag = ply:GetNWEntity("FakeRagdoll")
			local ent = IsValid(rag) and rag or ply
			fakes[ent] = true
			feedPool(ent, ply:GetNW2Float("zcbBleed", 0), ent.wounds or ply.wounds, ent.arterialwounds or ply.arterialwounds, dt, ply)
		end
	end

	for _, rag in ipairs(ents.FindByClass("prop_ragdoll")) do
		local bleed = rag:GetNW2Float("zcbBleed", 0)
		if bleed > 0 and not fakes[rag] then
			feedPool(rag, bleed, rag.wounds, rag.arterialwounds, dt)
		end
	end

	for ent in pairs(tracking) do
		if not IsValid(ent) then tracking[ent] = nil end
	end

	for ent, land in pairs(landings) do
		if not IsValid(ent) or time - land.time > landMemory then landings[ent] = nil end
	end

	holdPools(dt)
end)

local printMats = {[0] = Material("zcblood/footprints/left"), [1] = Material("zcblood/footprints/right")}
local printSize = {[0] = {12, 28}, [1] = {9.5, 28}}
local printColor = Color(90, 7, 6)
local printSteps = 12
local printLife, printFade = 60, 5
local printStance = 6
local printPoolReach = 0.8
local printCap = 1200

local floorPrints = {}

local function inPool(pos)
	for _, pool in ipairs(pools) do
		if not pool.dead then
			local radius = poolRadius(pool) * printPoolReach
			if radius > 0 and pos:DistToSqr(pool.pos) < radius * radius then return true end
		end
	end
	return false
end

local function stepYaw(ply)
	local eyeYaw = ply:EyeAngles().y
	local vel = ply:GetVelocity()
	if vel:Length2D() <= 10 then return eyeYaw end

	local diff = math.NormalizeAngle(vel:Angle().y - eyeYaw)
	if diff > 90 then diff = 180 - diff elseif diff < -90 then diff = -180 - diff end

	return eyeYaw + diff / 2
end

hook.Add("HG_PlayerFootstep_Notify", "zcblood_prints", function(ply, pos, foot)
	if not isActive() or not IsValid(ply) then return end

	if inPool(pos) then ply.zcbBloodySteps = printSteps end

	local steps = ply.zcbBloodySteps or 0
	if steps <= 0 then return end
	ply.zcbBloodySteps = steps - 1

	local yaw = stepYaw(ply)
	local right = Angle(0, yaw, 0):Right()
	local footPos = pos + (foot == 0 and -right or right) * printStance
	local start, finish = footPos + vector_up * 10, footPos - vector_up * 50
	local trace = util_TraceLine({start = start, endpos = finish, filter = ply})
	if not trace.Hit then return end

	if not trace.Entity:IsWorld() then
		engineDecal(foot == 0 and "ZCBlood.PrintLeft" or "ZCBlood.PrintRight", start, finish, ply)
		return
	end

	if #floorPrints >= printCap then table_remove(floorPrints, 1) end
	floorPrints[#floorPrints + 1] = {
		pos = trace.HitPos + trace.HitNormal * 0.1,
		normal = trace.HitNormal,
		yaw = yaw,
		foot = foot == 0 and 0 or 1,
		strength = steps / printSteps,
		die = CurTime() + printLife,
	}
end)

local printDrawColor = Color(0, 0, 0)

hook.Add("PostDrawTranslucentRenderables", "zcblood_prints", function(depth, skybox)
	if skybox then return end

	local time = CurTime()

	for i = #floorPrints, 1, -1 do
		local step = floorPrints[i]
		local left = step.die - time

		if left <= 0 then
			table_remove(floorPrints, i)
		else
			local light = render.GetLightColor(step.pos)
			local bright = math.Clamp((light.x + light.y + light.z) / 3 * 2, 0.15, 1)

			printDrawColor.r = printColor.r * bright
			printDrawColor.g = printColor.g * bright
			printDrawColor.b = printColor.b * bright
			printDrawColor.a = 255 * step.strength * math.min(left / printFade, 1)

			local size = printSize[step.foot]
			render.SetMaterial(printMats[step.foot])
			render.DrawQuadEasy(step.pos, step.normal, size[1], size[2], printDrawColor, step.yaw)
		end
	end
end)

local function clearBlood()
	for _, pool in ipairs(pools) do removePool(pool) end
	pools = {}
	tracking = {}
	landings = {}
	spots, spotCount = {}, 0
	stains, stainCount = {}, 0
	floorPrints = {}

	for _, ply in player.Iterator() do
		ply.zcbBloodySteps = nil
	end
end

ZCBlood.Clear = clearBlood

hook.Add("PostCleanupMap", "zcblood", clearBlood)

cvars.RemoveChangeCallback("hg_supercheapblood", "zcblood_mode")
cvars.AddChangeCallback("hg_supercheapblood", clearBlood, "zcblood_mode")

concommand.Add("zcblood_debug", function()
	local ply = LocalPlayer()
	local rag = ply:GetNWEntity("FakeRagdoll")
	local ent = IsValid(rag) and rag or ply
	local state = tracking[ent]
	local land = landings[ent] or landings[ply]

	print("[zcblood] bleed", ply:GetNW2Float("zcbBleed", -1), "speed", math.Round(ent:GetVelocity():Length(), 1), "ragdoll", IsValid(rag))
	print("[zcblood] still for", state and state.stillSince and math.Round(CurTime() - state.stillSince, 1) or "-", "has pool", state and state.pool and true or false)
	print("[zcblood] last landing", land and math.Round(CurTime() - land.time, 1) .. "s ago" or "none", "particles", hg and hg.bloodparticles1 and #hg.bloodparticles1 or "?")
	print("[zcblood] active", isActive(), "pools", #pools)
	for i, pool in ipairs(pools) do
		print("  pool", i, "size", pool.size, "volume", math.Round(pool.volume, 1), "shown", math.Round(pool.shown, 1), "radius", math.Round(poolRadius(pool), 1), "dead", pool.dead or false)
	end
end)
