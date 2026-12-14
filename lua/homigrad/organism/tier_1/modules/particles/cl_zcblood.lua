ZCBlood = ZCBlood or {}

local util_TraceLine = util.TraceLine
local table_remove = table.remove

local hg_supercheapblood = ConVarExists("hg_supercheapblood") and GetConVar("hg_supercheapblood") or CreateClientConVar("hg_supercheapblood", 0, true, true, "0 = advanced blood, 1 = cheapest old Z-City blood, 2 = ZCici blood (1 and 2 turn AdvancedBlood off)", 0, 2)

local function isActive()
	return hg_supercheapblood:GetInt() == 2
end

local function poolsActive()
	return hg_supercheapblood:GetInt() >= 1
end

local dropFit = {0.1289, 0.1875, 0.1836, 0.2305, nil, 0.1289, 0.3203, 0.1406, 0.1211, 0.1016, 0.1875}
local arterialDropFit = {[12] = 0.1992, [13] = 0.2773}
local dropTierScale = 0.07
local arterialDropScale = 0.9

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
local floorStains = {}

local stainDefaultSize = 4
local stainCoverShare = 0.15

local function insertStain(stain)
	local pos = stain.pos
	local key = math.floor(pos.x / stainCell) .. " " .. math.floor(pos.y / stainCell)
	local list = stains[key]
	if not list then
		list = {}
		stains[key] = list
	end

	list[#list + 1] = stain
	stainCount = stainCount + 1
end

local function addStain(pos, artery, size)
	if stainCount >= stainCap then
		stains, stainCount = {}, 0
		for _, kept in ipairs(floorStains) do
			if not kept.gone and not kept.fadeAt then insertStain(kept) end
		end
	end

	local stain = {pos = pos, artery = artery and true or false, size = size or stainDefaultSize, hits = 1}
	insertStain(stain)
	return stain
end

function ZCBlood.AddStain(pos, normal, artery, size)
	if normal.z > landFloorZ then addStain(pos, artery, size) end
end

local floorShapes = {1, 2, 3, 4, 6, 7, 8, 9, 10, 11}
local floorArterialShapes = {1, 2, 3, 4, 6, 7, 8, 9, 10, 11, 12, 13}
local floorQuadScale = 1.35
local floorLift = 0.12
local floorCap = 1500
local floorFade = 3
local floorDrawDist = 1500
local floorMats = {}
local floorFading = 0

local function floorMat(name)
	local mat = floorMats[name]
	if not mat then
		mat = CreateMaterial("zcb_floor_" .. name, "UnlitGeneric", {
			["$basetexture"] = "zcblood/drops/" .. name,
			["$translucent"] = 1,
			["$vertexcolor"] = 1,
			["$vertexalpha"] = 1,
		})
		floorMats[name] = mat
	end
	return mat
end

local floorStartShare = 0.6
local floorGrowShare = 0.5
local floorGrowMax = 40
local floorGrowDiameter = 16
local floorGrowHeight = 2
local floorGrowReach = 0.4

local function stainUnder(pos, artery)
	local cx, cy = math.floor(pos.x / stainCell), math.floor(pos.y / stainCell)
	local best, bestDist

	for x = cx - 1, cx + 1 do
		for y = cy - 1, cy + 1 do
			local list = stains[x .. " " .. y]
			for i = 1, list and #list or 0 do
				local stain = list[i]
				if stain.quad and not stain.gone and not stain.fadeAt and stain.artery == artery and math.abs(stain.pos.z - pos.z) < floorGrowHeight then
					local reach = stain.quad * floorGrowReach
					local dist = stain.pos:DistToSqr(pos)
					if dist < reach * reach and (not bestDist or dist < bestDist) then best, bestDist = stain, dist end
				end
			end
		end
	end

	return best
end

function ZCBlood.FloorStain(pos, normal, artery, diameter)
	if normal.z <= landFloorZ then return false end

	artery = artery and true or false
	local quad = diameter * floorQuadScale

	if diameter <= floorGrowDiameter then
		local under = stainUnder(pos, artery)
		if under then
			under.quad = math.min(math.sqrt(under.quad * under.quad + quad * quad * floorGrowShare), floorGrowMax)
			under.size = under.quad / floorQuadScale
			under.hits = under.hits + 1
			return true
		end
		quad = quad * floorStartShare
	end

	local shapes = artery and floorArterialShapes or floorShapes
	local stain = addStain(pos, artery, quad / floorQuadScale)
	local light = render.GetLightColor(pos + normal * 2)
	stain.mat = floorMat((artery and "adrop" or "drop") .. shapes[math.random(#shapes)])
	stain.drawPos = pos + normal * floorLift
	stain.normal = normal
	stain.quad = quad
	stain.yaw = math.random(0, 359)
	stain.color = Color(math.Clamp(light.x * 2, 0.15, 1) * 255, math.Clamp(light.y * 2, 0.15, 1) * 255, math.Clamp(light.z * 2, 0.15, 1) * 255, 255)
	floorStains[#floorStains + 1] = stain

	local over = #floorStains - floorFading - floorCap
	for i = 1, over do
		local old = floorStains[floorFading + i]
		if old and not old.fadeAt then old.fadeAt = CurTime() end
	end
	if over > 0 then floorFading = floorFading + over end
	return true
end

hook.Add("PreDrawTranslucentRenderables", "zcblood_floorstains", function(depth, skybox, skybox3d)
	if skybox or skybox3d or #floorStains == 0 then return end

	local time = CurTime()
	local eyePos = EyePos()
	local distSqr = floorDrawDist * floorDrawDist

	for i = #floorStains, 1, -1 do
		local stain = floorStains[i]
		local fade = stain.fadeAt and 1 - (time - stain.fadeAt) / floorFade or 1
		if stain.gone or fade <= 0 then
			table_remove(floorStains, i)
			if stain.fadeAt then floorFading = math.max(floorFading - 1, 0) end
			stain.gone = true
		elseif stain.drawPos:DistToSqr(eyePos) < distSqr then
			local color = stain.color
			color.a = 255 * fade
			render.SetMaterial(stain.mat)
			render.DrawQuadEasy(stain.drawPos, stain.normal, stain.quad, stain.quad, color, stain.yaw)
		end
	end
end)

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
local poolEatStep = 0.5
local poolEatVolume = 3
local poolLife, poolFade = 300, 10
local poolCap = 160
local poolFallbackBone = "ValveBiped.Bip01_Spine"
local arterialWeight = 3
local landFallback = 5
local poolJoinDist = 16
local dropSpotSize = 8
local dropSpotDrops = 8
ZCBlood.SpotDecalLayers = 18
local dropStreakGap = 2
local poolSustain = 8
local poolStainRadius = 16
local poolStainNeed = 18
local poolArterialChance = 0.003
local poolArterialBodyChance = 0.15
local poolSpotVolume = 20
local poolLivingFeed = 80
local poolCorpseFeed = 15
local poolArterialMax = 10
local poolRetry = 0.5
local dropSpotMemory = 60
local dropSpotCap = 4000
local dropPoolReach = 6
local dropPoolHeight = 4
local bodyFeedMemory = 1
local poolVenousColor = Color(121, 104, 128)
local poolArterialColor = Color(255, 255, 255)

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

local function rateSum(rates)
	local total = 0
	for _, rate in pairs(rates or {}) do
		total = total + math.max(tonumber(rate) or 0, 0)
	end
	return total
end

local function arterialShare(org, wounds, arterial)
	if org then
		local venousRate, arterialRate = rateSum(org.woundBleedRates), rateSum(org.arterialWoundBleedRates)
		if venousRate + arterialRate > 0 then return arterialRate / (venousRate + arterialRate) end
	end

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

local function stainsNear(pos, radius)
	local count = 0
	local radiusSqr = radius * radius

	for x = math.floor((pos.x - radius) / stainCell), math.floor((pos.x + radius) / stainCell) do
		for y = math.floor((pos.y - radius) / stainCell), math.floor((pos.y + radius) / stainCell) do
			local list = stains[x .. " " .. y]
			for i = 1, list and #list or 0 do
				local stain = list[i]
				if not stain.artery and math.abs(stain.pos.z - pos.z) < dropPoolHeight and stain.pos:DistToSqr(pos) < radiusSqr then
					count = count + stain.hits
				end
			end
		end
	end

	return count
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
	local center = pool.pos
	local eaten, weight = 0, 0

	for x = math.floor((center.x - radius) / stainCell), math.floor((center.x + radius) / stainCell) do
		for y = math.floor((center.y - radius) / stainCell), math.floor((center.y + radius) / stainCell) do
			local list = stains[x .. " " .. y]
			for i = list and #list or 0, 1, -1 do
				local stain = list[i]
				local pos = stain.pos
				local reach = radius - stain.size * stainCoverShare
				if math.abs(pos.z - center.z) < dropPoolHeight and reach > 0 and pos:DistToSqr(center) < reach * reach then
					table_remove(list, i)
					stain.gone = true
					eaten = eaten + 1
					weight = weight + stain.hits
				end
			end
		end
	end

	stainCount = stainCount - eaten
	if eaten > 0 then pool.volume = pool.volume + weight * poolEatVolume end
end

local function poolAt(pos)
	for _, pool in ipairs(pools) do
		if not pool.dead then
			local reach = poolRadius(pool) + poolJoinDist
			if pos:DistToSqr(pool.pos) < reach * reach then return pool end
		end
	end
end

local function spotKey(x, y, z)
	return x .. " " .. y .. " " .. z
end

local function spotSustained(spot, time)
	return spot and time - spot.time <= dropStreakGap and spot.time - spot.first >= poolSustain and spot.streak >= dropSpotDrops
end

local function sustainedNear(pos)
	local time = CurTime()
	local cx, cy, cz = math.Round(pos[1] / dropSpotSize), math.Round(pos[2] / dropSpotSize), math.Round(pos[3] / dropSpotSize)
	for x = cx - 1, cx + 1 do
		for y = cy - 1, cy + 1 do
			for z = cz - 1, cz + 1 do
				if spotSustained(spots[spotKey(x, y, z)], time) then return true end
			end
		end
	end
	return false
end

local function startPool(ent, from, artery, corpse)
	local trace = util_TraceLine({start = from + vector_up * 16, endpos = from - vector_up * 128, mask = MASK_DEADSOLID, filter = ent})
	if not trace.Hit then return end
	if not corpse and (stainsNear(trace.HitPos, poolStainRadius) < poolStainNeed or not sustainedNear(trace.HitPos)) then return nil, true end

	local size = maxPoolSize(trace.HitPos, artery and poolArterialMax or poolMaxSize)
	if size < poolMinSize then return end

	local ang = trace.HitNormal:Angle()
	ang.roll = math.random(0, 360)

	local emitter = ParticleEmitter(trace.HitPos, true)
	local shape = math.random(poolShapes)
	local particle = addLayer(emitter, poolBaseMat .. shape, trace.HitPos + trace.HitNormal * poolLift, ang, size, poolAlpha)
	emitter:Finish()

	local color = artery and poolArterialColor or poolVenousColor
	particle:SetColor(color.r, color.g, color.b)

	if #pools >= poolCap then removePool(table_remove(pools, 1)) end

	local pool = {particle = particle, pos = trace.HitPos, size = size, volume = 0, shown = 0, grown = CurTime(), ate = 0}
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
	local key = spotKey(math.Round(pos[1] / dropSpotSize), math.Round(pos[2] / dropSpotSize), math.Round(pos[3] / dropSpotSize))
	local spot = spots[key]
	if spot and CurTime() - spot.time <= dropSpotMemory then return spot end

	if spotCount >= dropSpotCap then spots, spotCount = {}, 0 end
	spotCount = spotCount + 1
	spot = {drops = 0, volume = 0, time = CurTime(), first = CurTime(), streak = 0}
	spots[key] = spot
	return spot
end

function ZCBlood.LandDrop(pos, volume, owner, artery)
	local time = CurTime()
	if IsValid(owner) then landings[owner] = {pos = pos, time = time} end

	local spot = dropSpot(pos)
	if time - spot.time > dropStreakGap then
		spot.first = time
		spot.streak = 0
	end
	spot.time = time
	spot.drops = spot.drops + 1
	spot.streak = spot.streak + 1
	local stacked = spot.drops >= dropSpotDrops

	local pool = poolUnder(pos)
	if not pool then
		spot.volume = spot.volume + volume
		local wanted = spotSustained(spot, time) and spot.volume >= poolSpotVolume and (not artery or math.random() < poolArterialChance)
		if wanted and not spot.failed and time >= (spot.retry or 0) then
			local gated
			pool, gated = startPool(nil, pos, artery)
			if gated then spot.retry = time + poolRetry elseif not pool then spot.failed = true end
		end
		if not pool then return false, spot.drops end

		pool.volume = spot.volume
		spot.volume = 0
	elseif not pool.bodyFed or time - pool.bodyFed > bodyFeedMemory then
		pool.volume = pool.volume + volume
	end
	pool.grown = time

	local radius = poolRadius(pool)
	return stacked or pos:DistToSqr(pool.pos) < radius * radius, spot.drops
end

local function recentLanding(ent, owner)
	local best
	for _, key in ipairs({ent, owner}) do
		local land = landings[key]
		if land and CurTime() - land.time < landMemory and (not best or land.time > best.time) then best = land end
	end

	if best and best.pos:DistToSqr(ent:GetPos()) < poolMoveBreak * poolMoveBreak then return best.pos end
end

local function feedPool(ent, bleed, wounds, arterial, dt, owner, corpse)
	local state = tracking[ent]
	if not state then
		state = {}
		tracking[ent] = state
	end

	if ent:GetVelocity():Length() > poolStillSpeed then
		state.stillSince = nil
		state.fed = 0
		return
	end

	state.stillSince = state.stillSince or CurTime()
	if bleed <= 0 or CurTime() - state.stillSince < poolStillTime then return end
	state.fed = (state.fed or 0) + bleed * dt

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
		pool = poolAt(from)
		if not pool and CurTime() >= (state.retry or 0) and state.fed >= (corpse and poolCorpseFeed or poolLivingFeed) then
			state.retry = CurTime() + poolRetry
			local artery = arterialShare(IsValid(owner) and owner.organism or ent.organism, wounds, arterial) > 0.5
			if corpse or not artery or math.random() < poolArterialBodyChance then pool = startPool(ent, from, artery, corpse) end
		end
		state.pool = pool
		if not pool then return end
	end

	pool.volume = pool.volume + bleed * dt
	pool.grown = CurTime()
	pool.bodyFed = pool.grown
end

local function mergePools()
	for i = #pools, 1, -1 do
		local small = pools[i]
		if not small.dead then
			local smallRadius = poolRadius(small)
			for _, big in ipairs(pools) do
				if big ~= small and not big.dead and math.abs(big.pos.z - small.pos.z) < dropPoolHeight then
					local bigRadius = poolRadius(big)
					local larger = bigRadius > smallRadius or bigRadius == smallRadius and big.shown >= small.shown
					if larger and small.pos:DistToSqr(big.pos) < bigRadius * bigRadius then
						big.volume = big.volume + small.volume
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
			feedPool(rag, bleed, rag.wounds, rag.arterialwounds, dt, nil, true)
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
	floorStains = {}
	floorFading = 0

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
