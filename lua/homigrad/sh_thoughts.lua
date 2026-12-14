hg.Thoughts = hg.Thoughts or {}
local Thoughts = hg.Thoughts

Thoughts.Personalities = Thoughts.Personalities or {}
Thoughts.Demeanors = Thoughts.Demeanors or {}
Thoughts.DemeanorOrder = Thoughts.DemeanorOrder or {}

local function prepareLayer(id, def)
	def = def or {}
	def.id = id
	def.pools = def.pools or {}
	def.extra = def.extra or {}
	def.conditions = def.conditions or {}

	return def
end

function Thoughts.RegisterPersonality(id, def)
	def = prepareLayer(id, def)
	Thoughts.Personalities[id] = def

	return def
end

function Thoughts.GetPersonality(ply)
	if not IsValid(ply) or not ply.GetNWString then return end

	return Thoughts.Personalities[ply:GetNWString("hg_personality", "")]
end

if SERVER then
	function Thoughts.SetPersonality(ply, id)
		if not IsValid(ply) then return end
		ply:SetNWString("hg_personality", id or "")
	end
end

function Thoughts.RegisterDemeanor(id, priority, test, def)
	def = prepareLayer(id, def)
	def.priority = priority
	def.test = test
	Thoughts.Demeanors[id] = def

	local order = {}
	for _, demeanor in pairs(Thoughts.Demeanors) do order[#order + 1] = demeanor end
	table.sort(order, function(a, b) return a.priority > b.priority end)
	Thoughts.DemeanorOrder = order

	return def
end

function Thoughts.GetDemeanor(ply)
	if not IsValid(ply) then return end
	local org = ply.organism
	if not org then return end

	for _, demeanor in ipairs(Thoughts.DemeanorOrder) do
		if demeanor.test(ply, org) then return demeanor end
	end
end

function Thoughts.UsesNewThoughts(ply)
	return IsValid(ply) and ply.GetInfoNum and ply:GetInfoNum("hg_newthoughts", 0) > 0 or false
end

local function resolveVariant(pool, variant)
	if not istable(pool) or pool[1] ~= nil then return pool end
	if variant == nil then return pool end

	return pool[variant] or pool.default
end

local mergeCache = setmetatable({}, {__mode = "k"})

local function mergedPool(pool, extra)
	local byExtra = mergeCache[pool]
	if not byExtra then
		byExtra = setmetatable({}, {__mode = "k"})
		mergeCache[pool] = byExtra
	end

	local merged = byExtra[extra]
	if merged then return merged end

	merged = {}
	for _, line in ipairs(pool) do merged[#merged + 1] = line end
	for _, line in ipairs(extra) do merged[#merged + 1] = line end
	byExtra[extra] = merged

	return merged
end

local function applyLayer(layer, id, pool, variant)
	if not layer then return pool end

	local override = layer.pools[id]
	if override == false then return end
	if override ~= nil then pool = resolveVariant(override, variant) end

	local extra = resolveVariant(layer.extra[id], variant)
	if istable(pool) and pool[1] ~= nil and istable(extra) and extra[1] ~= nil then
		pool = mergedPool(pool, extra)
	end

	return pool
end

local function basePool(ply, id)
	local text = hg.ThoughtText
	local mode = Thoughts.UsesNewThoughts(ply) and text.new or text.legacy
	local pool = mode and mode[id]
	if pool == nil then pool = text[id] end

	return pool
end

function Thoughts.Pool(ply, id, variant)
	local pool = resolveVariant(basePool(ply, id), variant)
	pool = applyLayer(Thoughts.GetDemeanor(ply), id, pool, variant)

	return applyLayer(Thoughts.GetPersonality(ply), id, pool, variant)
end

function Thoughts.Pick(ply, id, variant)
	local pool = Thoughts.Pool(ply, id, variant)
	if not istable(pool) then return end

	local count = #pool
	if count == 0 then return end

	local index = math.random(count)
	local last = IsValid(ply) and ply.hgLastThoughtPick
	if last and count > 1 and pool[index] == last[id] then index = index % count + 1 end

	if IsValid(ply) then
		ply.hgLastThoughtPick = last or {}
		ply.hgLastThoughtPick[id] = pool[index]
	end

	return pool[index]
end

local function layerCondition(layer, key)
	if not layer then return end

	return layer.conditions[key]
end

function Thoughts.Condition(ply, key, exact)
	local options = layerCondition(Thoughts.GetPersonality(ply), key)
	if options == nil then options = layerCondition(Thoughts.GetDemeanor(ply), key) end
	if options == false then return false end
	if options ~= nil then return options end

	local text = hg.ThoughtText.new
	options = text.conditions[key]
	if options ~= nil or exact or not isstring(key) then return options end

	for prefix, prefixOptions in pairs(text.condition_prefixes) do
		if string.StartWith(key, prefix) then return prefixOptions end
	end
end
