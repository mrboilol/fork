hg = hg or {}
hg.FreezeGuard = hg.FreezeGuard or {}

local FG = hg.FreezeGuard

local LOST_TIME = 5
local CONNECTION_GRACE = 3
local HEARTBEAT_INTERVAL = 2
local NET_WRAP_INTERVAL = 10
local HELLO_DELAY = 2
local MAX_CAUSE = 200
local MESSAGE_HOLD = 3
local MESSAGE_FADE = 2
local MESSAGE_RISE = 40
local MESSAGE_ALPHA = 200
local FROZE_MESSAGE = "you froze give console log to host"
local CRASHED_MESSAGE = "you crashed give console log to host"
local PREVIOUS_MESSAGES = {
	running = CRASHED_MESSAGE,
	frozen = FROZE_MESSAGE,
}

local loaded = false
local lastThink = SysTime()
local lastFreezeAt = 0
local lostSince
local message
local fps, fpsFrames, fpsWindowStart = 0, 0, SysTime()

local function ShowMessage(text)
	message = {text = text}
end

hook.Add("HUDPaint", "hg_freezeguard", function()
	if not message then return end

	message.born = message.born or RealTime()
	local age = RealTime() - message.born
	if age > MESSAGE_HOLD + MESSAGE_FADE then
		message = nil

		return
	end

	local progress = math.max(age - MESSAGE_HOLD, 0) / MESSAGE_FADE
	local alpha = (1 - progress) * MESSAGE_ALPHA
	local scale = hg.UIScale and hg.UIScale() or 1
	local x, y = ScrW() * 0.5, ScrH() * 0.5 - progress * MESSAGE_RISE * scale
	local center = TEXT_ALIGN_CENTER

	draw.SimpleText(message.text, "zChatFont", x + 1, y + 1, Color(0, 0, 0, alpha), center, center)
	draw.SimpleText(message.text, "zChatFont", x, y, Color(255, 255, 255, alpha), center, center)
end)

function FG.ExtraState(lines)
	local timedOut, sinceReceived = GetTimeoutInfo()
	lines[#lines + 1] = "fps: " .. fps
	local status = timedOut and "timing out" or "ok"
	lines[#lines + 1] = string.format("connection: %s, last packet %.1fs ago", status, sinceReceived)
	FG.PlayerLines(LocalPlayer(), lines)
end

local function CheckConnection(now)
	local timedOut, since = GetTimeoutInfo()
	local lost = timedOut and since >= LOST_TIME and now - lastFreezeAt > CONNECTION_GRACE

	if lost then
		if lostSince then return end

		lostSince = now
		FG.Event("host stopped responding")
		FG.Dump(FG.Report("host stopped responding"))

		return
	end

	if not lostSince then return end

	FG.Event(string.format("server came back after %.1fs", now - lostSince))
	lostSince = nil
end

local function OnFreeze(gap, now)
	lastFreezeAt = now

	local suspect = FG.Suspect(gap, now)
	local extra = {string.format("your game froze for %.1fs", gap), "suspect: " .. suspect}
	FG.Dump(FG.Report("your game froze", extra))

	net.Start("hg_freezeguard")
	net.WriteUInt(FG.MSG_FREEZE, 2)
	net.WriteFloat(gap)
	net.WriteString(string.sub(suspect, 1, MAX_CAUSE))
	net.SendToServer()

	ShowMessage(FROZE_MESSAGE)
end

local function ShowPrevious(state, body)
	FG.Dump("=== your last session ended without shutting down (" .. state .. ") ===\n" .. body)
	ShowMessage(PREVIOUS_MESSAGES[state] or CRASHED_MESSAGE)
end

local function CountFps(now)
	fpsFrames = fpsFrames + 1
	if now - fpsWindowStart < 1 then return end

	fps = fpsFrames
	fpsFrames, fpsWindowStart = 0, now
end

local function OnFrame()
	local now = SysTime()
	local gap = now - lastThink
	lastThink = now
	CountFps(now)
	if not loaded then return end

	if not FG.FreezeEnabled() then
		lostSince = nil

		return
	end

	if gap >= FG.HITCH_TIME then FG.Event(string.format("hitch %.2fs", gap)) end
	if gap >= FG.FREEZE_TIME then OnFreeze(gap, now) end
	CheckConnection(now)
end

local function Start()
	if loaded then return end

	local state, body = FG.ReadPreviousSession()

	FG.sessionState = "running"
	FG.WriteSession()
	FG.WrapNet()
	timer.Create("hg_freezeguard_net", NET_WRAP_INTERVAL, 0, FG.WrapNet)
	timer.Create("hg_freezeguard_heartbeat", HEARTBEAT_INTERVAL, 0, FG.WriteSession)
	hook.Add("Think", "hg_freezeguard", OnFrame, HOOK_MONITOR_HIGH)
	lastThink = SysTime()
	loaded = true

	timer.Simple(HELLO_DELAY, function()
		net.Start("hg_freezeguard")
		net.WriteUInt(FG.MSG_HELLO, 2)
		net.WriteString(state or "")
		net.SendToServer()

		if state then ShowPrevious(state, body) end
	end)
end

hook.Add("InitPostEntity", "hg_freezeguard", Start)
timer.Simple(0, Start)

hook.Add("ShutDown", "hg_freezeguard", function()
	if not loaded then return end

	if FG.sessionState == "running" then
		FG.sessionState = SysTime() - lastThink >= FG.FREEZE_TIME and "frozen" or "clean"
	end
	FG.WriteSession()
end)
