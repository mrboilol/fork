hg = hg or {}
hg.FreezeGuard = hg.FreezeGuard or {}

local FG = hg.FreezeGuard

util.AddNetworkString("hg_freezeguard")

local WATCH_INTERVAL = 0.5
local HEARTBEAT_INTERVAL = 5
local NET_WRAP_INTERVAL = 10
local MSG_COOLDOWN = 2
local MAX_CAUSE = 200
local MAX_STATE = 16

local timingOut = {}
local nextMsg = {}
local loaded = false
local lastThink = SysTime()
local hadPlayers = false

local function StartTimeout(ply, now)
	if timingOut[ply] then return end

	local lines = {}
	FG.PlayerLines(ply, lines)
	timingOut[ply] = {since = now, lines = lines}
	FG.Event(ply:Nick() .. " stopped responding")
end

local function EndTimeout(ply, now)
	local info = timingOut[ply]
	if not info then return end

	timingOut[ply] = nil
	local duration = now - info.since
	FG.Event(string.format("%s responding again after %.1fs", ply:Nick(), duration))

	local extra = {
		string.format("%s timed out for %.1fs and came back", ply:Nick(), duration),
		"",
		"--- player when the timeout started ---",
	}
	table.Add(extra, info.lines)
	FG.Dump(FG.Report("player timed out", extra))
end

local function Watch()
	if not FG.FreezeEnabled() then
		table.Empty(timingOut)

		return
	end

	local now = SysTime()
	for _, ply in ipairs(player.GetHumans()) do
		if ply:IsTimingOut() then
			StartTimeout(ply, now)
		else
			EndTimeout(ply, now)
		end
	end
end

local function OnFreeze(ply)
	local gap = net.ReadFloat()
	local cause = string.sub(net.ReadString(), 1, MAX_CAUSE)
	if gap ~= gap or gap < 0 then return end

	local lines = {
		string.format("%s reported their game froze for %.1fs", ply:Nick(), gap),
		"client suspect: " .. cause,
		"",
		"--- player now ---",
	}
	FG.PlayerLines(ply, lines)
	FG.Dump(FG.Report("player froze", lines))
end

local function OnHello(ply)
	local state = string.sub(net.ReadString(), 1, MAX_STATE)
	if state ~= "" then FG.Event(ply:Nick() .. " joined, their last session ended as: " .. state) end
end

local function OnServerHitch(gap, now)
	FG.Event(string.format("server hitch %.2fs", gap))
	if gap < FG.FREEZE_TIME then return end

	local lines = {
		string.format("the server froze for %.1fs", gap),
		"suspect: " .. FG.Suspect(gap, now),
	}
	FG.Dump(FG.Report("server froze", lines))
end

net.Receive("hg_freezeguard", function(_, ply)
	local kind = net.ReadUInt(2)
	local now = SysTime()
	nextMsg[ply] = nextMsg[ply] or {}
	if (nextMsg[ply][kind] or 0) > now then return end
	nextMsg[ply][kind] = now + MSG_COOLDOWN

	if kind == FG.MSG_FREEZE and FG.FreezeEnabled() then
		OnFreeze(ply)
	elseif kind == FG.MSG_HELLO and FG.CrashEnabled() then
		OnHello(ply)
	end
end)

hook.Add("PlayerDisconnected", "hg_freezeguard", function(ply)
	local info = timingOut[ply]
	if FG.FreezeEnabled() and (info or ply:IsTimingOut()) then
		local lines = {ply:Nick() .. " dropped while not responding", "", "--- player when the timeout started ---"}
		table.Add(lines, info and info.lines or {})
		FG.Dump(FG.Report("player dropped while frozen", lines))
	end

	timingOut[ply] = nil
	nextMsg[ply] = nil
end)

local function OnFrame()
	local now = SysTime()
	local gap = now - lastThink
	lastThink = now

	if loaded and hadPlayers and gap >= FG.HITCH_TIME and FG.FreezeEnabled() then OnServerHitch(gap, now) end
	hadPlayers = player.GetCount() > 0
end

local function Start()
	if loaded then return end

	local state, body = FG.ReadPreviousSession()
	if state then
		FG.Dump("=== the server's last session ended without shutting down (" .. state .. ") ===\n" .. body)
	end

	FG.sessionState = "running"
	FG.WriteSession()
	FG.WrapNet()
	timer.Create("hg_freezeguard_watch", WATCH_INTERVAL, 0, Watch)
	timer.Create("hg_freezeguard_net", NET_WRAP_INTERVAL, 0, FG.WrapNet)
	timer.Create("hg_freezeguard_heartbeat", HEARTBEAT_INTERVAL, 0, FG.WriteSession)
	hook.Add("Think", "hg_freezeguard", OnFrame, HOOK_MONITOR_HIGH)
	lastThink = SysTime()
	loaded = true
end

hook.Add("InitPostEntity", "hg_freezeguard", Start)
timer.Simple(0, Start)

hook.Add("ShutDown", "hg_freezeguard", function()
	if not loaded then return end

	FG.sessionState = "clean"
	FG.WriteSession()
end)
