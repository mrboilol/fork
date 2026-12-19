hg = hg or {}

local HOST_CVARS = {
	hg_hud_subrosa = true,
	hg_hud_moodles = true,
	hg_hud_bigchat = true,
	hg_splitchat = true,
	hg_hidenilguy = true,
	hg_nilguyisamoodle = true,
	zchat_hidebig = true,
	hg_clark = true,
	hg_simplesubrosa = true,
	hg_subrosa_tpidle = true,
	hg_subrosa_shoulder = true,
	hg_hud_screenfx = true,
	hg_thought_effects = true,
	hg_thought_split = true,
	hg_thought_typein = true,
	hg_thought_simple = true,
}

local OFFSET_IDS = {"subrosa", "face", "moodles", "popups"}
local MAX_FRACTION = 2
local MIN_SCALE, MAX_SCALE = 0.5, 2
local MAX_PAYLOAD = 4096
local REQUEST_COOLDOWN = 1

local function cleanPoint(point)
	if not istable(point) then return end

	local x, y = tonumber(point.x), tonumber(point.y)
	if not x or not y or x ~= x or y ~= y then return end

	local s = tonumber(point.s)
	if s and s == s then
		s = math.Clamp(s, MIN_SCALE, MAX_SCALE)
	else
		s = nil
	end

	return {x = math.Clamp(x, -MAX_FRACTION, MAX_FRACTION), y = math.Clamp(y, -MAX_FRACTION, MAX_FRACTION), s = s}
end

local function cleanState(raw)
	local state = {toggles = {}}
	if not istable(raw) then return state end

	if istable(raw.toggles) then
		for name, value in pairs(raw.toggles) do
			if HOST_CVARS[name] and isbool(value) then state.toggles[name] = value end
		end
	end

	if istable(raw.offsets) then
		state.offsets = {}
		for _, id in ipairs(OFFSET_IDS) do
			state.offsets[id] = cleanPoint(raw.offsets[id])
		end
	end

	state.chat = cleanPoint(raw.chat)

	return state
end

if SERVER then
	util.AddNetworkString("hg_hud_host_set")
	util.AddNetworkString("hg_hud_host_state")
	util.AddNetworkString("hg_hud_host_request")

	local current = util.TableToJSON({toggles = {}})
	local nextRequest = setmetatable({}, {__mode = "k"})

	local function markHost(ply)
		ply:SetNWBool("hg_hud_host", ply:IsListenServerHost())
	end

	local function sendState(ply, payload)
		net.Start("hg_hud_host_state")
		net.WriteString(payload)
		net.Send(ply)
	end

	hook.Add("PlayerInitialSpawn", "homigrad/hud-host/mark", markHost)

	net.Receive("hg_hud_host_request", function(_, ply)
		if (nextRequest[ply] or 0) > CurTime() then return end
		nextRequest[ply] = CurTime() + REQUEST_COOLDOWN

		markHost(ply)
		sendState(ply, ply:IsListenServerHost() and util.TableToJSON({toggles = {}}) or current)
	end)

	net.Receive("hg_hud_host_set", function(_, ply)
		if not ply:IsListenServerHost() then return end

		local payload = net.ReadString()
		if #payload > MAX_PAYLOAD then return end

		current = util.TableToJSON(cleanState(util.JSONToTable(payload)))

		for _, other in player.Iterator() do
			if other ~= ply and not other:IsBot() then sendState(other, current) end
		end
	end)

	return
end

local BACKUP_FILE = "hg_hud_forced_backup.txt"

local function loadBackup()
	local raw = file.Read(BACKUP_FILE, "DATA")

	return raw and util.JSONToTable(raw) or {}
end

local function saveBackup(backup)
	if next(backup) then
		file.Write(BACKUP_FILE, util.TableToJSON(backup))
	else
		file.Delete(BACKUP_FILE)
	end
end

local function applyToggles(toggles)
	local backup = loadBackup()

	for name, original in pairs(backup) do
		if toggles[name] == nil then
			if HOST_CVARS[name] then RunConsoleCommand(name, tostring(original)) end
			backup[name] = nil
		end
	end

	for name, value in pairs(toggles) do
		local cvar = GetConVar(name)
		if cvar then
			if backup[name] == nil then backup[name] = cvar:GetString() end
			RunConsoleCommand(name, value and "1" or "0")
		end
	end

	saveBackup(backup)
end

for name in pairs(HOST_CVARS) do
	cvars.AddChangeCallback(name, function(_, _, newValue)
		local forced = hg.HudEdit and hg.HudEdit.forced
		if not forced then return end

		local value = forced.toggles[name]
		if value == nil or tobool(newValue) == value then return end

		RunConsoleCommand(name, value and "1" or "0")
	end, "homigrad/hud-host/enforce")
end

net.Receive("hg_hud_host_state", function()
	local state = cleanState(util.JSONToTable(net.ReadString()))
	hg.HudEdit.forced = state
	applyToggles(state.toggles)

	timer.Simple(0.2, function()
		if IsValid(hg.chat) and hg.chat.ApplySavedBounds then hg.chat:ApplySavedBounds() end
	end)
end)

hook.Add("InitPostEntity", "homigrad/hud-host/request", function()
	net.Start("hg_hud_host_request")
	net.SendToServer()
end)
