hg = hg or {}
hg.DecalGuard = hg.DecalGuard or {guarded = {}, sources = {}}

local G = hg.DecalGuard
local ENGINE_DECALS = 2048

local trace = CreateConVar("hg_decalguard_trace", "0", FCVAR_ARCHIVE, "Record which file:line places decals, print with hg_decalguard_report", 0, 1)

local function counted(original)
	if G.guarded[original] then return original end

	local function guard(...)
		if trace:GetBool() then
			local info = debug.getinfo(2, "Sl")
			local key = info and (info.short_src .. ":" .. info.currentline) or "?"
			G.sources[key] = (G.sources[key] or 0) + 1
		end

		return original(...)
	end

	G.guarded[guard] = true

	return guard
end

local function wrapAll()
	util.Decal = counted(util.Decal)

	if CLIENT then
		util.DecalEx = counted(util.DecalEx)
	end
end

wrapAll()

hook.Add("InitPostEntity", "hg_decalguard_wrap", wrapAll)

concommand.Add("hg_decalguard_report", function()
	local rows = {}

	for key, n in pairs(G.sources) do
		rows[#rows + 1] = {key, n}
	end

	table.sort(rows, function(a, b) return a[2] > b[2] end)

	print(string.format("[DecalGuard] %s", SERVER and "SERVER" or "CLIENT"))

	for i = 1, math.min(#rows, 15) do
		print(string.format("  %6d  %s", rows[i][2], rows[i][1]))
	end
end)

if CLIENT then
	RunConsoleCommand("r_decals", tostring(ENGINE_DECALS))
end

hook.Add("PostCleanupMap", "hg_decalguard", function()
	if not CLIENT then return end

	RunConsoleCommand("r_cleardecals")

	for _, ent in ents.Iterator() do
		if IsValid(ent) and not ent:IsWorld() then
			ent:RemoveAllDecals()
		end
	end
end)
