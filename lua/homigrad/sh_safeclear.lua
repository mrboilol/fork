hg = hg or {}
hg.SafeClear = hg.SafeClear or {}

local SC = hg.SafeClear

local function RunCleanupHooks(names)
	local hooks = hook.GetTable().PostCleanupMap
	if not hooks then return end

	for _, name in ipairs(names) do
		local fn = hooks[name]
		if fn then ProtectedCall(fn) end
	end
end

if CLIENT then
	local BLOOD_HOOKS = {
		"removeblooddroplets",
		"remove_decals",
		"zcblood",
		"zcblood_physics",
		"hg_gib_blood_reset",
		"ABL_Cleanup",
		"cleanupshells",
		"remove_this_stupid_clside_ragdolls",
	}

	net.Receive("hg_safeclear_fx", function()
		RunCleanupHooks(BLOOD_HOOKS)
		RunConsoleCommand("r_cleardecals")
	end)

	hook.Add("PopulateToolMenu", "hg_safeclear", function()
		spawnmenu.AddToolMenuOption("Utilities", "Admin", "hg_safeclear", "Safe Map Clear", "", "", function(panel)
			panel:Help("Removes dead bodies and blood and puts map props back, a few at a time, without rebuilding the map. Living players, knocked out NPCs and spawned props stay. Doors and windows need a full cleanup.")
			panel:Button("Safe clear map", "hg_safeclear")
			panel:Help("Clears every blood decal and pool without touching bodies or props.")
			panel:Button("Clear blood decals", "hg_clearblooddecals")
		end)
	end)

	return
end

util.AddNetworkString("hg_safeclear_fx")

local SERVER_HOOKS = {
	"cleanupholes",
	"CleanupBullets",
	"ABL_PersistReset",
	"SandboxContainers",
}

local PROP_CLASSES = {
	prop_physics = true,
	prop_physics_multiplayer = true,
	prop_physics_override = true,
	prop_physics_respawnable = true,
	prop_ragdoll = true,
}

local STEP_BUDGET = 12
local COST_RAGDOLL = 4
local COST_REMOVE = 1
local COST_RESTORE = 1
local MOVED_SQR = 4
local ROTATED_DEGREES = 2
local TIMER_NAME = "hg_safeclear"

SC.props = SC.props or {}

local function Record(ent)
	local record = {
		ent = ent,
		class = ent:GetClass(),
		model = ent:GetModel(),
		name = ent:GetName(),
		pos = ent:GetPos(),
		ang = ent:GetAngles(),
		skin = ent:GetSkin(),
		color = ent:GetColor(),
		material = ent:GetMaterial(),
		rendermode = ent:GetRenderMode(),
		group = ent:GetCollisionGroup(),
		flags = ent:GetSpawnFlags(),
		health = ent:Health(),
		bodygroups = {},
		bones = {},
	}

	for i = 0, ent:GetNumBodyGroups() - 1 do
		record.bodygroups[i] = ent:GetBodygroup(i)
	end

	for i = 0, ent:GetPhysicsObjectCount() - 1 do
		local phys = ent:GetPhysicsObjectNum(i)
		if IsValid(phys) then
			record.bones[i] = {pos = phys:GetPos(), ang = phys:GetAngles(), motion = phys:IsMotionEnabled()}
		end
	end

	return record
end

local function Snapshot()
	SC.props = {}

	for _, ent in ents.Iterator() do
		if PROP_CLASSES[ent:GetClass()] and ent:CreatedByMap() and not IsValid(ent:GetParent()) then
			SC.props[#SC.props + 1] = Record(ent)
		end
	end
end

local function Changed(ent, record)
	if ent:Health() ~= record.health or ent:IsOnFire() then return true end

	if table.IsEmpty(record.bones) then
		return ent:GetPos():DistToSqr(record.pos) > MOVED_SQR
	end

	for i, bone in pairs(record.bones) do
		local phys = ent:GetPhysicsObjectNum(i)
		if not IsValid(phys) then continue end
		if phys:IsMotionEnabled() ~= bone.motion then return true end
		if phys:GetPos():DistToSqr(bone.pos) > MOVED_SQR then return true end

		local ang = phys:GetAngles()
		if math.abs(math.AngleDifference(ang.p, bone.ang.p)) > ROTATED_DEGREES then return true end
		if math.abs(math.AngleDifference(ang.y, bone.ang.y)) > ROTATED_DEGREES then return true end
		if math.abs(math.AngleDifference(ang.r, bone.ang.r)) > ROTATED_DEGREES then return true end
	end

	return false
end

local function PlaceBones(ent, record)
	for i, bone in pairs(record.bones) do
		local phys = ent:GetPhysicsObjectNum(i)
		if not IsValid(phys) then continue end

		phys:EnableMotion(false)
		phys:SetPos(bone.pos, true)
		phys:SetAngles(bone.ang)
		phys:EnableMotion(bone.motion)

		if bone.motion then
			phys:SetVelocityInstantaneous(vector_origin)
			phys:SetAngleVelocityInstantaneous(vector_origin)
		end

		phys:Sleep()
	end
end

local function Respawn(record)
	if not util.IsValidModel(record.model) then return end

	local ent = ents.Create(record.class)
	if not IsValid(ent) then return end

	ent:SetModel(record.model)
	ent:SetPos(record.pos)
	ent:SetAngles(record.ang)
	ent:SetKeyValue("spawnflags", tostring(record.flags))
	if record.name ~= "" then ent:SetName(record.name) end
	ent:Spawn()
	ent:Activate()

	ent:SetSkin(record.skin)
	ent:SetColor(record.color)
	ent:SetMaterial(record.material)
	ent:SetRenderMode(record.rendermode)
	ent:SetCollisionGroup(record.group)

	for i, value in pairs(record.bodygroups) do
		ent:SetBodygroup(i, value)
	end

	PlaceBones(ent, record)
	record.ent = ent

	return true
end

local function Restore(record)
	local ent = record.ent
	if not IsValid(ent) then return Respawn(record) end
	if not Changed(ent, record) then return end

	if constraint then constraint.RemoveAll(ent) end
	ent:SetParent(nil)
	ent:Extinguish()
	ent:SetHealth(record.health)
	ent:SetCollisionGroup(record.group)
	ent:SetPos(record.pos)
	ent:SetAngles(record.ang)
	PlaceBones(ent, record)

	return true
end

local function ProtectedBodies()
	local protected = {}

	local function Protect(ent)
		if IsValid(ent) then protected[ent] = true end
	end

	for _, ply in player.Iterator() do
		if not ply:Alive() then continue end

		Protect(ply.FakeRagdoll)
		Protect(ply:GetNWEntity("FakeRagdoll"))
		Protect(ply.ragdoll)
		Protect(ply.GlideRagdoll)
	end

	return protected
end

local function IsLivingNPCBody(rag)
	if rag.zcnpc_corpse then return false end

	local org = rag.organism
	if istable(org) and org.alive == false then return false end
	if ZCNPC and ZCNPC.Downed and ZCNPC.Downed[rag] then return true end

	local npc = rag.zcnpc_npc

	return IsValid(npc) and npc:IsNPC() and npc:Health() > 0
end

local function RemovableBodies()
	local protected = ProtectedBodies()
	local list = {}

	for _, rag in ipairs(ents.FindByClass("prop_ragdoll")) do
		if rag:CreatedByMap() or rag:GetPersistent() then continue end
		if protected[rag] or IsLivingNPCBody(rag) then continue end

		list[#list + 1] = rag
	end

	return list
end

local function RemoveBody(rag)
	if not IsValid(rag) then return end

	local npc = rag.zcnpc_npc
	if IsValid(npc) and npc ~= rag and npc:IsNPC() and npc.zcnpc_rag == rag then
		npc.zcnpc_rag = nil
		npc:Remove()
	end

	if ZCNPC and ZCNPC.Downed then ZCNPC.Downed[rag] = nil end

	rag:Remove()
end

local function Stop()
	timer.Remove(TIMER_NAME)
	SC.busy = nil
end

local function RunQueue(jobs, done)
	SC.busy = true
	local index = 1

	timer.Create(TIMER_NAME, 0, 0, function()
		local spent = 0

		while spent < STEP_BUDGET do
			local job = jobs[index]
			if not job then
				Stop()
				done()
				return
			end

			index = index + 1

			local ok, cost = pcall(job)
			if not ok then ErrorNoHalt("[Safe Clear] " .. tostring(cost) .. "\n") end

			spent = spent + (ok and cost or 0)
		end
	end)
end

local function AddBodyJobs(jobs, stats)
	for _, rag in ipairs(RemovableBodies()) do
		jobs[#jobs + 1] = function()
			if not IsValid(rag) or ProtectedBodies()[rag] or IsLivingNPCBody(rag) then return end

			RemoveBody(rag)
			stats.bodies = stats.bodies + 1

			return COST_RAGDOLL
		end
	end
end

local function Tell(ply, text)
	if IsValid(ply) then
		ply:ChatPrint(text)
	else
		print(text)
	end
end

concommand.Add("hg_safeclear", function(ply)
	if IsValid(ply) and not ply:IsAdmin() then return end
	if SC.busy then return Tell(ply, "[Safe Clear] A clear is already running.") end

	local jobs = {}
	local stats = {bodies = 0, props = 0}

	AddBodyJobs(jobs, stats)

	for _, record in ipairs(SC.props) do
		jobs[#jobs + 1] = function()
			if not Restore(record) then return end

			stats.props = stats.props + 1

			return COST_RESTORE
		end
	end

	RunQueue(jobs, function()
		RunCleanupHooks(SERVER_HOOKS)
		net.Start("hg_safeclear_fx")
		net.Broadcast()
		Tell(ply, string.format("[Safe Clear] Removed %d bodies, reset %d map props, cleared blood.", stats.bodies, stats.props))
	end)
end)

concommand.Add("hg_clearblooddecals", function(ply)
	if IsValid(ply) and not ply:IsAdmin() then return end

	RunCleanupHooks({"ABL_PersistReset"})
	net.Start("hg_safeclear_fx")
	net.Broadcast()
	Tell(ply, "[Safe Clear] Cleared blood decals.")
end)

local function StagedAdminCleanup(ply, cmd, args, argStr)
	local original = SC.adminCleanup

	if IsValid(ply) and not ply:IsAdmin() or args and args[1] then
		return original(ply, cmd, args, argStr)
	end

	if SC.busy then return Tell(ply, "[Safe Clear] A clear is already running.") end

	local fromPlayer = IsValid(ply)
	local jobs = {}
	local stats = {bodies = 0}

	AddBodyJobs(jobs, stats)

	for _, ent in ipairs(ents.FindByClass("prop_physics*")) do
		if ent:CreatedByMap() or ent:GetPersistent() then continue end

		jobs[#jobs + 1] = function()
			if not IsValid(ent) then return end

			ent:Remove()

			return COST_REMOVE
		end
	end

	RunQueue(jobs, function()
		if fromPlayer and not IsValid(ply) then return end

		original(ply, cmd, args, argStr)
	end)
end

local function WrapAdminCleanup()
	local current = concommand.GetTable().gmod_admin_cleanup
	if not current or current == SC.wrapper then return end

	SC.adminCleanup = current
	SC.wrapper = StagedAdminCleanup
	concommand.Add("gmod_admin_cleanup", StagedAdminCleanup)
end

hook.Add("InitPostEntity", "hg_safeclear", function()
	timer.Simple(0, function()
		Snapshot()
		WrapAdminCleanup()
	end)
end)

hook.Add("PreCleanupMap", "hg_safeclear", function()
	Stop()
	SC.props = {}
end)

hook.Add("PostCleanupMap", "hg_safeclear", function()
	timer.Simple(0, Snapshot)
end)
