local ChatLog = hg.ChatLog

local CurTime = CurTime
local IsValid = IsValid

local CHECK_INTERVAL = 0.5
local MESSAGE_COOLDOWN = 6
local BAD_COLOR = Color(255, 80, 80)
local GOOD_COLOR = Color(120, 175, 255)

local function OxygenLevel(org)
	return istable(org.o2) and tonumber(org.o2[1]) or 30
end

local function Above(value, enter, exit, current, level)
	return value >= (current >= level and exit or enter)
end

local function Below(value, enter, exit, current, level)
	return value <= (current >= level and exit or enter)
end

local function LimbLevel(org, limb)
	if hg.IsLimbIncapacitated(org, limb) then return 2 end

	local dislocated = org[limb .. "dislocation"] or org[limb .. "dislocated"] or org[limb .. "_up_disl"] or org[limb .. "_down_disl"]
	if dislocated or hg.IsLimbFractured(org, limb) then return 1 end

	return 0
end

local function LimbStatus(limb, name, failLine)
	return {
		key = limb,
		level = function(org) return LimbLevel(org, limb) end,
		lines = {"Your " .. name .. " is badly hurt.", failLine},
		recover = "Your " .. name .. " feels better.",
	}
end

local CANT_STAND_TEXT = {
	standup_pain = "It hurts too much to stand.",
	standup_spine = "You can't feel your legs.",
	standup_leg = "Your leg won't hold your weight.",
	standup_dislocated = "Your leg is out of place, it won't hold you.",
	standup_dazed = "You are too dizzy to stand up.",
}

local STATUSES = {
	{
		key = "bleed",
		level = function(org, _, current)
			local bleed = tonumber(org.bleed) or 0
			if Above(bleed, 5, 3, current, 2) then return 2 end
			if Above(bleed, 1, 0.3, current, 1) then return 1 end

			return 0
		end,
		lines = {"You are bleeding.", "You are bleeding out!"},
		recover = "Your bleeding has stopped.",
	},
	{
		key = "blood",
		level = function(org, _, current)
			if hg.SimpleHealth and hg.SimpleHealth.GetState(org) then return 0 end

			local blood = tonumber(org.blood) or 5000
			if Below(blood, 2600, 2750, current, 3) then return 3 end
			if Below(blood, 3300, 3450, current, 2) then return 2 end
			if Below(blood, 4000, 4150, current, 1) then return 1 end

			return 0
		end,
		lines = {"I feel lightheaded.", "I feel very weak.", "I'M ABOUT TO PASS OUT FROM BLOOD LOSS!"},
		recover = "You feel less faint.",
	},
	{
		key = "pain",
		level = function(org, _, current)
			local pain = tonumber(org.pain) or 0
			if org.nearpainlimit or Above(pain, 85, 75, current, 3) then return 3 end
			if Above(pain, 60, 50, current, 2) then return 2 end
			if Above(pain, 30, 20, current, 1) then return 1 end

			return 0
		end,
		voice = true,
		text = function(ply, level)
			if level < 2 then return end

			return hg.Thoughts.Pick(ply, level >= 3 and "pain_sharp" or "pain_audible")
		end,
		recover = "The pain fades.",
	},
	{
		key = "shock",
		level = function(org, _, current)
			return Above(tonumber(org.shock) or 0, 40, 30, current, 1) and 1 or 0
		end,
		lines = {"I'm going into shock!"},
		recover = "You feel steadier.",
	},
	{
		key = "breath",
		level = function(org, _, current)
			local o2 = OxygenLevel(org)
			if Below(o2, 8, 11, current, 2) then return 2 end
			if Below(o2, 15, 18, current, 1) then return 1 end

			return 0
		end,
		lines = {"You can't breathe!", "YOU ARE SUFFOCATING!"},
		recover = "You can breathe again.",
	},
	{
		key = "stun",
		level = function(org, ply)
			local now = CurTime()
			local forced = org.needfake or org.canmove == false or org.paralyzed or (tonumber(org.stun) or 0) > now
			if forced and IsValid(ply.FakeRagdoll) and not org.otrub then org.hgMoveHold = now + 1.5 end
			if (org.hgMoveHold or 0) <= now then return 0 end
			if ChatLog.StandUpBlockReason(ply) then return 0 end

			return 1
		end,
		quietClear = function(ply) return not IsValid(ply.FakeRagdoll) or ChatLog.StandUpBlockReason(ply) ~= nil end,
		lines = {"You can't move!"},
		recover = "You can move again.",
	},
	{
		key = "drowsy",
		level = function(org, _, current)
			return Below(tonumber(org.consciousness) or 1, 0.75, 0.85, current, 1) and 1 or 0
		end,
		lines = {"You feel drowsy."},
		recover = "You no longer feel drowsy.",
	},
	{
		key = "cold",
		level = function(org, _, current)
			local temperature = tonumber(org.temperature) or 36.6
			if Below(temperature, 33, 33.5, current, 2) then return 2 end
			if Below(temperature, 35, 35.5, current, 1) then return 1 end

			return 0
		end,
		lines = {"You are freezing.", "You are shivering uncontrollably!"},
		recover = "You feel warmer.",
	},
	{
		key = "heat",
		level = function(org, _, current)
			return Above(tonumber(org.temperature) or 36.6, 38.5, 38, current, 1) and 1 or 0
		end,
		lines = {"You are burning up."},
		recover = "You cool down.",
	},
	{
		key = "cantstand",
		level = function(_, ply)
			return IsValid(ply.FakeRagdoll) and ChatLog.StandUpBlockReason(ply) and 1 or 0
		end,
		quietClear = function(ply) return not IsValid(ply.FakeRagdoll) end,
		text = function(ply) return CANT_STAND_TEXT[ChatLog.StandUpBlockReason(ply)] or "You can't stand up." end,
		lines = {"You can't stand up."},
		recover = "You feel strong enough to stand.",
	},
	LimbStatus("lleg", "left leg", "Your left leg won't hold your weight!"),
	LimbStatus("rleg", "right leg", "Your right leg won't hold your weight!"),
	LimbStatus("larm", "left arm", "Your left arm won't move!"),
	LimbStatus("rarm", "right arm", "Your right arm won't move!"),
}

local function StatusMessage(ply, msgKey, text, clr)
	ply:Thought(text, MESSAGE_COOLDOWN, msgKey, 0, clr)
end

local function UpdateStatus(ply, org, status, levels)
	local current = levels[status.key] or 0
	local level = status.level(org, ply, current)
	if level == current then return end

	levels[status.key] = level

	if level > current then
		local text
		if status.text then text = status.text(ply, level) else text = status.lines[math.min(level, #status.lines)] end
		local msgKey = (status.voice and "voice_" or "hgstatus_") .. status.key .. level
		if hg.SevereThoughtKeys and status.lines and #status.lines >= 2 and level >= #status.lines then hg.SevereThoughtKeys[msgKey] = true end
		if text then StatusMessage(ply, msgKey, text, BAD_COLOR) end
		return
	end

	if level > 0 or not status.recover then return end
	if status.quietClear and status.quietClear(ply) then return end

	StatusMessage(ply, "hggood_" .. status.key, status.recover, GOOD_COLOR)
end

local SENSE_COOLDOWN = 10

local function AnnounceSensation(ply, key, text, clr)
	ply:Thought(text, MESSAGE_COOLDOWN, key, 0, clr)
end

local function SensationLine(ply, sensation, level)
	local lines = sensation.newthoughts or sensation.thoughts

	return lines[math.min(level, #lines)]
end

local function UpdateSensations(ply, org)
	if not hg.Sensations then return end

	local now = CurTime()
	local levels = org.hgSenseLevels or {}
	org.hgSenseLevels = levels

	local chipped = ply:GetNWBool("hg_chipped")
	local canAnnounce = now >= (org.hgSenseNext or 0)
	local stops = hg.Sensations.ThoughtStops
	local rise, riseLevel, relief

	for _, sensation in ipairs(hg.Sensations.List) do
		local current = levels[sensation.id] or 0
		local level = 0

		if not chipped then
			local score = hg.Sensations.Strongest(sensation, ply, org)
			for step = #stops, 1, -1 do
				if Above(score, stops[step], stops[step] - 0.05, current, step) then
					level = step
					break
				end
			end
		end

		if level > current then
			if canAnnounce and (not rise or level > riseLevel) then rise, riseLevel = sensation, level end
		elseif level < current then
			levels[sensation.id] = level
			if level == 0 and not chipped then relief = relief or sensation end
		end
	end

	if rise then
		levels[rise.id] = riseLevel
		org.hgSenseNext = now + SENSE_COOLDOWN
		AnnounceSensation(ply, "hgsense_" .. rise.id .. riseLevel, SensationLine(ply, rise, riseLevel), BAD_COLOR)
	elseif relief and canAnnounce and relief.recover then
		org.hgSenseNext = now + SENSE_COOLDOWN
		AnnounceSensation(ply, "hgsensegood_" .. relief.id, relief.recover, GOOD_COLOR)
	end
end

local OTRUB_LINES = {
	{key = "hgOtrubBreath", text = "You stopped breathing.", clr = Color(255, 120, 120), active = function(org)
		return org.respiratoryArrest or not org.lungsfunction
	end},
	{key = "hgOtrubFlat", text = "You are flatlining.", clr = Color(255, 70, 70), active = function(org)
		return org.heartstop or org.ecgState == "asystole"
	end},
}

hook.Add("Org Think", "hg/chatlog/otrub-thoughts", function(ply, org)
	if not IsValid(ply) or not ply:IsPlayer() then return end

	if not ply:Alive() or not org.otrub then
		org.hgOtrubSeen = nil
		return
	end

	local now = CurTime()
	org.hgOtrubSeen = org.hgOtrubSeen or {}
	for _, line in ipairs(OTRUB_LINES) do
		if line.active(org) then
			if (org.hgOtrubSeen[line.key] or 0) <= now then
				if hg.OtrubThought(ply, line.text, line.clr) then
					org.hgOtrubSeen[line.key] = math.huge
				end
			end
		else
			org.hgOtrubSeen[line.key] = nil
		end
	end
end)

hook.Add("Org Think", "hg/chatlog/status-effects", function(ply, org)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return end
	if org.otrub or not ply.Thought then return end

	local now = CurTime()
	if (org.hgStatusNext or 0) > now then return end
	org.hgStatusNext = now + CHECK_INTERVAL

	org.hgStatusLevels = org.hgStatusLevels or {}
	for _, status in ipairs(STATUSES) do
		UpdateStatus(ply, org, status, org.hgStatusLevels)
	end

	UpdateSensations(ply, org)
end)

local WAKE_DELAY = 1.5

hook.Add("HG_OnWakeOtrub", "hg/chatlog/wake-good", function(ply)
	if not IsValid(ply) or not ply:IsPlayer() then return end

	timer.Simple(WAKE_DELAY, function()
		if not IsValid(ply) or not ply:Alive() then return end

		local org = ply.organism
		if not org or org.otrub or not ply.Thought then return end

		local bleed = tonumber(org.bleed) or 0
		if bleed > 5 then
			ply:InterruptThought("There is a pool of blood below you.", BAD_COLOR)
		elseif (tonumber(org.pain) or 0) < 15 and bleed < 0.3 then
			ply:InterruptThought("You woke up. You are not in much pain.", GOOD_COLOR)
		end
	end)
end)

local INSPECT_DURATION = 2
local INSPECT_COLOR = Color(225, 225, 225)
local INSPECT_GOOD = Color(120, 175, 255)

local BODY_FEELINGS = {
	brute = {"You are scraped and bruised.", "You are badly beaten up.", "Your body is battered and broken."},
	burn = {"Your skin is red and sore.", "Your skin is blistered and raw.", "Your skin is charred and weeping."},
	toxin = {"You feel a little off.", "You feel sick and poisoned.", "Your body feels like it is shutting down."},
	oxy = {"Your skin looks a little blue.", "Your skin looks blue and your lips are pale.", "Your lips and fingertips have turned blue."},
}

local function InspectLines(ply, org)
	local lines = {}
	local function add(text) lines[#lines + 1] = text end

	local bleed = tonumber(org.bleed) or 0
	if bleed > 5 then add("You are bleeding heavily.") elseif bleed > 1 then add("You are bleeding.") elseif bleed > 0.3 then add("You are bleeding a little.") end

	local arterial = istable(ply.arterialwounds) and #ply.arterialwounds or 0
	if arterial > 0 then add("Blood is pulsing out of you.") end

	local blood = tonumber(org.blood) or 5000
	if blood < 2600 then add("You are about to pass out from blood loss.")
	elseif blood < 3300 then add("You feel very weak.")
	elseif blood < 4000 then add("You feel lightheaded.") end

	local pain = tonumber(org.pain) or 0
	if org.nearpainlimit or pain > 85 then add("The pain is unbearable.")
	elseif pain > 60 then add("You are in severe pain.")
	elseif pain > 30 then add("You are in pain.")
	elseif pain > 10 then add("You ache.") end

	if (tonumber(org.shock) or 0) > 40 then add("You feel cold and clammy, like you are going into shock.") end

	local o2 = OxygenLevel(org)
	local airHunger = hg.organism.GetAirHunger and hg.organism.GetAirHunger(org) or 0
	if airHunger >= 0.7 then add("You are suffocating.")
	elseif airHunger >= 0.2 then add("You are short of breath.")
	elseif o2 < 15 then add("You feel light-headed and your vision is dimming.") end

	local co2 = tonumber(org.co2) or 0
	if co2 > 22 then add("Your head pounds and you can barely stay awake from the stale air in your lungs.")
	elseif co2 > 14 then add("Your head pounds and you feel dizzy.") end

	if (tonumber(org.consciousness) or 1) < 0.65 then add("Your vision swims and you struggle to stay conscious.") end

	local temperature = tonumber(org.temperature) or 36.6
	if temperature < 33 then add("You are shivering uncontrollably.") elseif temperature < 35 then add("You are freezing.") elseif temperature > 38.5 then add("You are burning up.") end

	local state = hg.SimpleHealth and hg.SimpleHealth.GetState(org)
	if state then
		for _, pool in ipairs(hg.SimpleHealth.POOLS) do
			local value = state[pool] or 0
			local tier = value >= 60 and 3 or value >= 30 and 2 or value >= 8 and 1
			if tier then add(BODY_FEELINGS[pool][tier]) end
		end
	end

	return lines
end

util.AddNetworkString("hg_chip_scan")

local function ReportInspect(ply, org, chipped)
	if chipped then
		ply:zChatPrint(INSPECT_COLOR, "Your chip scans your body.")

		net.Start("hg_chip_scan")
		net.Send(ply)

		return
	end

	local lines = InspectLines(ply, org)
	ply:zChatPrint(INSPECT_COLOR, "You check yourself over.")
	if #lines == 0 then
		ply:zChatPrint(INSPECT_GOOD, "You seem fine.")

		return
	end

	for _, line in ipairs(lines) do
		ply:zChatPrint(INSPECT_COLOR, line)
	end
end

concommand.Add("hg_inspect_self", function(ply)
	if not IsValid(ply) or not ply:Alive() then return end

	local org = ply.organism
	if not org or org.otrub then return end
	if (ply.hgInspectUntil or 0) > CurTime() then return end

	if ply:GetNWBool("hg_chipped") then
		ply.hgInspectUntil = CurTime() + 1
		ReportInspect(ply, org, true)

		return
	end

	local wep = ply:GetActiveWeapon()
	if not IsValid(wep) or not wep.GetBlocking then return end

	ply.hgInspectUntil = CurTime() + INSPECT_DURATION
	wep.ForceBlockUntil = CurTime() + INSPECT_DURATION

	timer.Simple(INSPECT_DURATION, function()
		if not IsValid(ply) or not ply:Alive() then return end

		local current = ply.organism
		if not current or current.otrub then return end

		ReportInspect(ply, current, false)
	end)
end)
