hg = hg or {}
hg.Antidoys = hg.Antidoys or {}

local Antidoys = hg.Antidoys

local MAX_NAME = 128
local MAX_VALUE = 256
local MAX_ENTRIES = 3000
local MAX_PACKED = 60000
local MAX_UNPACKED = 524288
local REQUEST_COOLDOWN = 1
local PULL_TIMEOUT = 15

local PRIVATE_EXACT = {
	hg_appearance_selected = true,
}

local PRIVATE_PARTS = {"password", "token", "secret", "webhook", "apikey", "api_key"}

local function isShareableName(name)
	if not isstring(name) or #name > MAX_NAME or not string.match(name, "^[%w_]+$") then return false end

	local lower = string.lower(name)
	if PRIVATE_EXACT[lower] then return false end

	for _, part in ipairs(PRIVATE_PARTS) do
		if string.find(lower, part, 1, true) then return false end
	end

	return true
end

local function isShareableValue(value)
	return isstring(value) and #value <= MAX_VALUE and not string.find(value, "[%c\";]")
end

local function cleanValues(raw)
	local values = {}
	if not istable(raw) then return values end

	local count = 0

	for name, value in pairs(raw) do
		if count >= MAX_ENTRIES then break end

		if isShareableName(name) and isShareableValue(value) then
			values[name] = value
			count = count + 1
		end
	end

	return values
end

local function pack(data)
	return util.Compress(util.TableToJSON(data))
end

local function writePacked(packed)
	net.WriteUInt(#packed, 16)
	net.WriteData(packed, #packed)
end

local function readPacked()
	local length = net.ReadUInt(16)
	if length == 0 or length > MAX_PACKED then return end

	local json = util.Decompress(net.ReadData(length), MAX_UNPACKED)
	if not json then return end

	return util.JSONToTable(json, false, true)
end

if SERVER then
	util.AddNetworkString("hg_antidoys_request")
	util.AddNetworkString("hg_antidoys_state")
	util.AddNetworkString("hg_antidoys_set")
	util.AddNetworkString("hg_antidoys_pull")
	util.AddNetworkString("hg_antidoys_values")

	local SAVE_FILE = "hg_antidoys_forced.json"

	local saved = file.Read(SAVE_FILE, "DATA")
	local forced = cleanValues(saved and util.JSONToTable(saved, false, true))
	local nextRequest = setmetatable({}, {__mode = "k"})
	local pendingPulls = setmetatable({}, {__mode = "k"})

	local function sendState(ply)
		local isHost = ply:IsListenServerHost()

		local packed = pack({
			host = isHost,
			forced = forced,
			serverNames = table.GetKeys(ZCityConVarList or {}),
		})

		if #packed > MAX_PACKED then
			ErrorNoHalt("[antidoys] state is too large to send\n")
			return
		end

		net.Start("hg_antidoys_state")
		writePacked(packed)
		net.Send(ply)
	end

	net.Receive("hg_antidoys_request", function(_, ply)
		if (nextRequest[ply] or 0) > CurTime() then return end
		nextRequest[ply] = CurTime() + REQUEST_COOLDOWN

		sendState(ply)
	end)

	net.Receive("hg_antidoys_set", function(_, ply)
		if not ply:IsListenServerHost() then return end

		local raw = readPacked()
		if not raw then return end

		forced = cleanValues(raw)
		file.Write(SAVE_FILE, util.TableToJSON(forced, true))

		for _, other in player.Iterator() do
			if not other:IsBot() then sendState(other) end
		end
	end)

	net.Receive("hg_antidoys_pull", function(_, ply)
		if not ply:IsListenServerHost() then return end

		local target = net.ReadEntity()
		if not IsValid(target) or not target:IsPlayer() or target:IsBot() or target == ply then return end

		pendingPulls[target] = {host = ply, expires = CurTime() + PULL_TIMEOUT}

		net.Start("hg_antidoys_pull")
		net.Send(target)
	end)

	net.Receive("hg_antidoys_values", function(_, ply)
		local pending = pendingPulls[ply]
		pendingPulls[ply] = nil

		if not pending or pending.expires < CurTime() or not IsValid(pending.host) then return end

		local raw = readPacked()
		if not raw then return end

		local packed = pack(cleanValues(raw))
		if #packed > MAX_PACKED then return end

		net.Start("hg_antidoys_values")
		net.WriteString(ply:Nick())
		writePacked(packed)
		net.Send(pending.host)
	end)

	return
end

local BACKUP_FILE = "hg_antidoys_backup.json"
local UNDO_FILE = "hg_antidoys_undo.json"
local ENFORCE_INTERVAL = 1
local JOIN_DELAY = 2

Antidoys.applied = Antidoys.applied or {}
Antidoys.hostForced = Antidoys.hostForced or {}
Antidoys.serverNames = Antidoys.serverNames or {}

local function readData(path)
	local raw = file.Read(path, "DATA")

	return cleanValues(raw and util.JSONToTable(raw, false, true))
end

local function writeData(path, values)
	if next(values) then
		file.Write(path, util.TableToJSON(values, true))
	else
		file.Delete(path)
	end
end

function Antidoys.IsHost()
	local ply = LocalPlayer()

	return IsValid(ply) and ply:GetNWBool("hg_hud_host", false)
end

function Antidoys.GetForcible(name)
	if not isShareableName(name) or not ZCityConVarList or not ZCityConVarList[name] then return end

	local cvar = GetConVar(name)
	if not cvar or cvar:IsFlagSet(FCVAR_REPLICATED) then return end

	return cvar
end

function Antidoys.CollectValues()
	local values = {}

	for name in pairs(ZCityConVarList or {}) do
		local cvar = Antidoys.GetForcible(name)
		if cvar and isShareableValue(cvar:GetString()) then values[name] = cvar:GetString() end
	end

	return values
end

local function getHudForced()
	local hudForced = hg.HudEdit and hg.HudEdit.forced

	return hudForced and hudForced.toggles or {}
end

local function enforce()
	if not Antidoys.received then return end

	local backup = Antidoys.backup
	local hudForced = getHudForced()
	local changed = false

	for name, original in pairs(backup) do
		if Antidoys.applied[name] == nil and hudForced[name] == nil and Antidoys.GetForcible(name) then
			RunConsoleCommand(name, original)
			backup[name] = nil
			changed = true
		end
	end

	for name, value in pairs(Antidoys.applied) do
		local cvar = hudForced[name] == nil and Antidoys.GetForcible(name)

		if cvar and cvar:GetString() ~= value then
			if backup[name] == nil and isShareableValue(cvar:GetString()) then
				backup[name] = cvar:GetString()
				changed = true
			end

			if backup[name] ~= nil then RunConsoleCommand(name, value) end
		end
	end

	if changed then writeData(BACKUP_FILE, backup) end
end

timer.Create("hg_antidoys_enforce", ENFORCE_INTERVAL, 0, enforce)

function Antidoys.PushForced()
	local packed = pack(Antidoys.hostForced)

	if #packed > MAX_PACKED then
		chat.AddText("[antidoys] too many forced convars to send")
		return
	end

	net.Start("hg_antidoys_set")
	writePacked(packed)
	net.SendToServer()
end

function Antidoys.Pull(target)
	net.Start("hg_antidoys_pull")
	net.WriteEntity(target)
	net.SendToServer()
end

local function applyCopy(values)
	local undo = {}

	for name, value in pairs(values) do
		local cvar = Antidoys.GetForcible(name)

		if cvar and cvar:GetString() ~= value and isShareableValue(cvar:GetString()) then
			undo[name] = cvar:GetString()
			RunConsoleCommand(name, value)
		end
	end

	if next(undo) then writeData(UNDO_FILE, undo) end

	chat.AddText("[antidoys] changed " .. table.Count(undo) .. " convars")
end

function Antidoys.UndoCopy()
	local undo = readData(UNDO_FILE)

	for name, value in pairs(undo) do
		if Antidoys.GetForcible(name) then RunConsoleCommand(name, value) end
	end

	file.Delete(UNDO_FILE)
	chat.AddText("[antidoys] restored " .. table.Count(undo) .. " convars")
end

net.Receive("hg_antidoys_state", function()
	local state = readPacked()
	if not state then return end

	local forced = cleanValues(state.forced)

	Antidoys.backup = Antidoys.backup or readData(BACKUP_FILE)
	Antidoys.hostForced = state.host and forced or {}
	Antidoys.applied = state.host and {} or forced
	Antidoys.serverNames = istable(state.serverNames) and state.serverNames or {}
	Antidoys.received = true

	enforce()
	hook.Run("hg_antidoys_updated")
end)

net.Receive("hg_antidoys_pull", function()
	local packed = pack(Antidoys.CollectValues())
	if #packed > MAX_PACKED then return end

	net.Start("hg_antidoys_values")
	writePacked(packed)
	net.SendToServer()
end)

net.Receive("hg_antidoys_values", function()
	local nick = net.ReadString()
	local values = cleanValues(readPacked())
	local differences = 0

	for name, value in pairs(values) do
		local cvar = Antidoys.GetForcible(name)
		if cvar and cvar:GetString() ~= value then differences = differences + 1 end
	end

	if differences == 0 then
		chat.AddText("[antidoys] your convars already match " .. nick)
		return
	end

	Derma_Query(
		"Change " .. differences .. " of your convars to match " .. nick .. "?",
		"Copy convars",
		"Copy",
		function() applyCopy(values) end,
		"Cancel"
	)
end)

hook.Add("InitPostEntity", "homigrad/antidoys/request", function()
	timer.Simple(JOIN_DELAY, function()
		net.Start("hg_antidoys_request")
		net.SendToServer()
	end)
end)
