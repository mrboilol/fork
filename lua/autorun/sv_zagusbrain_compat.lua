--[[--------------------------------------------------------------------------
	Better Medical - Zagustin / REMORSE brain-hemorrhage compatibility

	REMORSE owns brainHemorrhage and brainBleedRate. This file does not edit
	REMORSE's source; it keeps its own onset/effect state and adjusts those
	fields at runtime.

	Within 60 seconds of hemorrhage onset, Zagustin stops the bleed and clears
	the residual hemorrhage. After 60 seconds it only halves the bleeding rate
	and cannot stop it.
--------------------------------------------------------------------------]]

hg = hg or {}
hg.zagusBrainCompat = hg.zagusBrainCompat or {}
local Compat = hg.zagusBrainCompat

local states = setmetatable({}, { __mode = "k" })
local wrapped = false

local function GetState(org)
	local state = states[org]
	if not state then
		state = {}
		states[org] = state
	end
	return state
end

local function InstallOnsetHook()
	if wrapped then return end
	if not (hg.organism and type(hg.organism.AddBrainHemorrhage) == "function") then return end
	wrapped = true

	local oldAdd = hg.organism.AddBrainHemorrhage
	hg.organism.AddBrainHemorrhage = function(org, amount, rate)
		local before = org and (tonumber(org.brainHemorrhage) or 0) or 0
		local ret = oldAdd(org, amount, rate)
		if org and before <= 0 and (tonumber(org.brainHemorrhage) or 0) > 0 then
			GetState(org).onset = CurTime()
		end
		return ret
	end
end

timer.Simple(0, InstallOnsetHook)
timer.Create("zc_bm_zagusbrain_install", 1, 10, function()
	InstallOnsetHook()
	if wrapped then timer.Remove("zc_bm_zagusbrain_install") end
end)

function Compat.Apply(org)
	if not org then return false end

	local hemorrhage = tonumber(org.brainHemorrhage) or 0
	if hemorrhage <= 0 then return false end

	local now = CurTime()
	local state = GetState(org)
	state.onset = tonumber(state.onset) or now

	local early = (now - state.onset) <= 60
	state.active = true
	state.mode = early and "stop" or "relief"
	state.startTime = now
	state.untilTime = now + (early and 60 or 120)
	state.baseline = hemorrhage
	state.rate = tonumber(org.brainBleedRate) or 0

	if early then
		-- Stop the active bleed immediately, then let the hematoma resolve
		-- gradually over the 60-second course.
		org.brainBleedRate = 0
	end

	return early
end

timer.Create("zc_bm_zagusbrain_tick", 0.1, 0, function()
	local now = CurTime()

	for _, ply in ipairs(player.GetAll()) do
		local org = IsValid(ply) and ply.organism or nil
		if org then
			local hemorrhage = tonumber(org.brainHemorrhage) or 0
			local state = states[org]

			if not state and hemorrhage > 0 then
				state = GetState(org)
				state.onset = now
			end

			if state then
				if state.active then
					if now >= (tonumber(state.untilTime) or 0) then
						if state.mode == "stop" then
							org.brainHemorrhage = 0
							org.brainBleedRate = 0
							state.onset = nil
						end
						state.active = nil
						state.mode = nil
						state.untilTime = nil
						state.baseline = nil
						state.rate = nil
					elseif state.mode == "stop" then
						local startTime = tonumber(state.startTime) or now
						local untilTime = tonumber(state.untilTime) or now
						local duration = math.max(untilTime - startTime, 1)
						local progress = math.Clamp((now - startTime) / duration, 0, 1)
						local baseline = tonumber(state.baseline) or 0
						local target = baseline * (1 - progress)
						local current = tonumber(org.brainHemorrhage) or 0
						org.brainHemorrhage = math.min(current, target)
						org.brainBleedRate = 0
					elseif state.mode == "relief" then
						local rate = tonumber(org.brainBleedRate) or 0
						local baseRate = tonumber(state.rate) or 0
						if baseRate <= 0 and rate > 0 then
							baseRate = rate
							state.rate = rate
						end
						if baseRate > 0 then
							local reduced = baseRate * 0.5
							if rate > reduced then org.brainBleedRate = reduced end
						end
					end
				else
					if hemorrhage <= 0 then
						state.onset = nil
					elseif not state.onset then
						state.onset = now
					end
				end
			end
		end
	end
end)

hook.Add("Org Clear", "zc_bm_zagusbrain_clear", function(org)
	if type(org) ~= "table" then return end
	states[org] = nil
end)
