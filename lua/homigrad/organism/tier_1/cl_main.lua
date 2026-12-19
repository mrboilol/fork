EXHAUSTED_THRESHOLD = 89

hg.bonetohitgroup = {
	["ValveBiped.Bip01_Head1"] = HITGROUP_HEAD,
	["ValveBiped.Bip01_L_UpperArm"] = HITGROUP_LEFTARM,
	["ValveBiped.Bip01_L_Forearm"] = HITGROUP_LEFTARM,
	["ValveBiped.Bip01_L_Hand"] = HITGROUP_LEFTARM,
	["ValveBiped.Bip01_R_UpperArm"] = HITGROUP_RIGHTARM,
	["ValveBiped.Bip01_R_Forearm"] = HITGROUP_RIGHTARM,
	["ValveBiped.Bip01_R_Hand"] = HITGROUP_RIGHTARM,
	["ValveBiped.Bip01_Pelvis"] = HITGROUP_CHEST,
	["ValveBiped.Bip01_Spine2"] = HITGROUP_CHEST,
	["ValveBiped.Bip01_Spine1"] = HITGROUP_STOMACH,
	["ValveBiped.Bip01_Spine4"] = HITGROUP_CHEST,
	["ValveBiped.Bip01_Spine"] = HITGROUP_STOMACH,
	["ValveBiped.Bip01_L_Thigh"] = HITGROUP_LEFTLEG,
	["ValveBiped.Bip01_L_Calf"] = HITGROUP_LEFTLEG,
	["ValveBiped.Bip01_L_Foot"] = HITGROUP_LEFTLEG,
	["ValveBiped.Bip01_R_Thigh"] = HITGROUP_RIGHTLEG,
	["ValveBiped.Bip01_R_Calf"] = HITGROUP_RIGHTLEG,
	["ValveBiped.Bip01_R_Foot"] = HITGROUP_RIGHTLEG
}

hg.amputeetable = {
	["ValveBiped.Bip01_L_UpperArm"] = "larmup",
	["ValveBiped.Bip01_L_Forearm"] = "larm",
	["ValveBiped.Bip01_L_Hand"] = "lhand",
	["ValveBiped.Bip01_R_UpperArm"] = "rarmup",
	["ValveBiped.Bip01_R_Forearm"] = "rarm",
	["ValveBiped.Bip01_R_Hand"] = "rhand",
	["ValveBiped.Bip01_L_Thigh"] = "llegup",
	["ValveBiped.Bip01_L_Calf"] = "lleg",
	["ValveBiped.Bip01_L_Foot"] = "lleg",
	["ValveBiped.Bip01_R_Thigh"] = "rlegup",
	["ValveBiped.Bip01_R_Calf"] = "rleg",
	["ValveBiped.Bip01_R_Foot"] = "rleg"
}

--[[hg.amputeetable = {
	[HITGROUP_LEFTLEG] = "lleg",
	[HITGROUP_RIGHTLEG] = "rleg",
	[HITGROUP_LEFTARM] = "larm",
	[HITGROUP_RIGHTARM] = "rarm",
	//[HITGROUP_HEAD] = 0.5
}--]]

hook.Add("ScalePlayerDamage", "remove-effects", function(ent, hitgroup, dmgInfo)
	if dmgInfo:IsDamageType(DMG_BUCKSHOT + DMG_BULLET + DMG_SLASH) then
		return true
	end
end)

local min = math.min
local pain_mat = Material("sprites/mat_jack_hmcd_narrow")

local tab = {
	["$pp_colour_addr"] = 0,
	["$pp_colour_addg"] = 0,
	["$pp_colour_addb"] = 0,
	["$pp_colour_brightness"] = 0,
	["$pp_colour_contrast"] = 1,
	["$pp_colour_colour"] = 1,
	["$pp_colour_mulr"] = 0,
	["$pp_colour_mulg"] = 0,
	["$pp_colour_mulb"] = 0,
}

local tabblood = {
	["$pp_colour_addr"] = 0,
	["$pp_colour_addg"] = 0,
	["$pp_colour_addb"] = 0,
	["$pp_colour_brightness"] = 0,
	["$pp_colour_contrast"] = 1,
	["$pp_colour_colour"] = 1,
	["$pp_colour_mulr"] = 0,
	["$pp_colour_mulg"] = 0,
	["$pp_colour_mulb"] = 0,
}

surface.CreateFont("RemDeathStateFont", {font = "Lora", size = ScreenScale(22), weight = 1100, outline = true})

local remDeathStateStation
local remDeathStateLoading
local remDeathStateGeneration = 0
local remDeathStateActive = false
local remDeathStateSound = "rem_deathstatefull.mp3"
local brainRotStation
local brainRotLoading
local nextBrainRotRoll = 0
local brainRotEnd = 0
local remHeartStopped = false
local remHeartStopLoading
local seizureStation
local seizureLoading
local seizureStopping

local MUSIC_VOLUME = 0.75
local BRAINROT_VOLUME = 0.45
local INCAPACITATION_DEATH_TIME = 25

local function GetLocalDeathState()
	local ply = LocalPlayer()
	if not IsValid(ply) or not ply:Alive() then return end

	local org = ply.new_organism or ply.organism
	if not org or not (org.otrub or ply.organism and ply.organism.otrub) or not org.incapacitated then return end
	if org.simpleMode or hg.SimpleHealth and hg.SimpleHealth.ConVar and hg.SimpleHealth.ConVar:GetInt() > 0 then return end

	local deathStateEnd = tonumber(org.deathStateEnd)
	if not deathStateEnd or deathStateEnd <= 0 then return end

	local remaining = math.max(deathStateEnd - CurTime(), 0)
	local progress = math.Clamp((INCAPACITATION_DEATH_TIME - remaining) / INCAPACITATION_DEATH_TIME, 0, 1)
	return org, deathStateEnd, progress
end

local function StopRemDeathStateSound()
	remDeathStateGeneration = remDeathStateGeneration + 1
	remDeathStateActive = false
	if IsValid(remDeathStateStation) then remDeathStateStation:Stop() end
	remDeathStateStation = nil
end
local lastConcussionStage = 0

local function PlayLocalImpactSound(path, volume)
	sound.PlayFile("sound/" .. path, "noblock noplay", function(station)
		if not IsValid(station) then return end
		station:SetVolume(volume or 1)
		station:Play()
	end)
end

local function PlayStationRandom(station, volume)
	station:SetVolume(volume or 1)
	local startTime = 0
	local length
	if station.GetLength and station.SetTime then
		length = station:GetLength()
		if isnumber(length) and length > 3 then
			startTime = math.Rand(0, math.max(length - 1, 0))
			station:SetTime(startTime)
		end
	end
	station:Play()
	return startTime, length
end

local function PlayRemHeartStopSound(uncon)
	if remHeartStopLoading then return end
	remHeartStopLoading = true
	sound.PlayFile("sound/" .. (uncon and "rem_heartstopuncon.wav" or "rem_heartstop.wav"), "noblock noplay", function(station)
		remHeartStopLoading = nil
		if not IsValid(station) then return end
		station:SetVolume(1)
		station:Play()
	end)
end

local function PlayRemDeathStateSound()
	if IsValid(remDeathStateStation) then return end
	if remDeathStateLoading then return end

	local generation = remDeathStateGeneration
	remDeathStateLoading = true
	sound.PlayFile("sound/" .. remDeathStateSound, "noplay", function(station)
		remDeathStateLoading = nil
		if not IsValid(station) then return end
		local _, _, progress = GetLocalDeathState()
		if generation ~= remDeathStateGeneration or not remDeathStateActive or progress == nil then station:Stop() return end
		remDeathStateStation = station
		station:EnableLooping(true)
		PlayStationRandom(station, Lerp(progress, 0.28, MUSIC_VOLUME))
	end)
end

net.Receive("rem_deathstate_sound", PlayRemDeathStateSound)

hook.Add("Think", "RemDeathStateSound", function()
	local _, _, progress = GetLocalDeathState()
	if progress == nil then
		if remDeathStateActive or remDeathStateLoading or IsValid(remDeathStateStation) then StopRemDeathStateSound() end
		return
	end

	remDeathStateActive = true
	PlayRemDeathStateSound()
	if IsValid(remDeathStateStation) then
		remDeathStateStation:SetVolume(Lerp(progress, 0.28, MUSIC_VOLUME))
	end
end)

local function GetBrainLobeDamage(org)
	return (org.brainFrontal or 0) + (org.brainParietal or 0) + (org.brainTemporal or 0) + (org.brainOccipital or 0)
end

local function TryPlayBrainRotSound(org)
	if not org or GetBrainLobeDamage(org) <= 0 then return end
	if brainRotLoading or IsValid(brainRotStation) then return end
	if CurTime() < nextBrainRotRoll then return end

	nextBrainRotRoll = CurTime() + 30
	if math.random(4) ~= 1 then return end

	brainRotLoading = true
	sound.PlayFile("sound/brainrot.mp3", "noplay", function(station)
		brainRotLoading = nil
		if not IsValid(station) then return end
		local ply = LocalPlayer()
		local currentOrg = IsValid(ply) and ply:Alive() and (ply.new_organism or ply.organism)
		if not currentOrg or GetBrainLobeDamage(currentOrg) <= 0 then station:Stop() return end
		brainRotStation = station
		local startTime, length = PlayStationRandom(station, BRAINROT_VOLUME)
		brainRotEnd = isnumber(length) and CurTime() + math.max(length - startTime, 0) or CurTime() + 180
	end)
end

local function UpdateBrainRotSound(org)
	if not IsValid(brainRotStation) then return end
	if not org or GetBrainLobeDamage(org) <= 0 then
		brainRotStation:Stop()
		brainRotStation = nil
		brainRotEnd = 0
		return
	end
	if brainRotStation.GetState and brainRotStation:GetState() == GMOD_CHANNEL_STOPPED then brainRotStation = nil brainRotEnd = 0 return end
	if brainRotEnd > 0 and CurTime() >= brainRotEnd then brainRotStation = nil brainRotEnd = 0 end
end

local function StartSeizureSound(org)
	if not org or not org.seizureActive then return end
	if IsValid(seizureStation) then
		seizureStopping = nil
		seizureStation:Play()
		if seizureStation.ChangeVolume then seizureStation:ChangeVolume(MUSIC_VOLUME, 0.4) else seizureStation:SetVolume(MUSIC_VOLUME) end
		return
	end
	if seizureLoading then return end

	seizureLoading = true
	sound.PlayFile("sound/seizure.mp3", "noplay", function(station)
		seizureLoading = nil
		if not IsValid(station) then return end
		local ply = LocalPlayer()
		local currentOrg = IsValid(ply) and ply:Alive() and (ply.new_organism or ply.organism)
		if not currentOrg or not currentOrg.seizureActive then station:Stop() return end
		seizureStation = station
		seizureStopping = nil
		station:EnableLooping(true)
		PlayStationRandom(station, MUSIC_VOLUME)
	end)
end

local function StopSeizureSound()
	if not IsValid(seizureStation) or seizureStopping then return end
	seizureStopping = true
	if seizureStation.ChangeVolume then
		seizureStation:ChangeVolume(0, 1)
		timer.Simple(1.05, function()
			if not seizureStopping or not IsValid(seizureStation) then return end
			seizureStation:Stop()
			seizureStation = nil
			seizureStopping = nil
		end)
	else
		seizureStation:Stop()
		seizureStation = nil
		seizureStopping = nil
	end
end

hook.Add("Think", "RemCardiacSounds", function()
	local ply = LocalPlayer()
	if not IsValid(ply) then
		hg.criticalBeatsActive = false
		return
	end
	local org = ply:Alive() and (ply.new_organism or ply.organism)
	local concussion = org and org.concussion or 0
	local concussionStage = concussion >= 2.5 and 3 or concussion >= 1 and 2 or concussion >= 0.5 and 1 or 0
	if concussionStage > lastConcussionStage and not org.otrub and hg.PlayConcussionSound then
		hg.PlayConcussionSound(0.8 + concussionStage * 0.15)
	end
	lastConcussionStage = concussionStage
	local heartstop = org and org.heartstop or false
	hg.criticalBeatsActive = org and org.fibrillation or false
	if heartstop and not remHeartStopped then PlayRemHeartStopSound(org.otrub) end
	remHeartStopped = heartstop
	TryPlayBrainRotSound(org)
	UpdateBrainRotSound(org)
	if org and org.seizureActive then StartSeizureSound(org) else StopSeizureSound() end
end)

local k1, k2, k3

local upDir = Vector(0, 0, 1)
local fwdDir = Vector(0, 2.5, 0)
local rightDir = Vector(2.5, 0, 0)

local function plyCommand(ply,cmd,keepChat)
	local time = CurTime()
	ply.cmdtimer = ply.cmdtimer or time

	if cmd == "soundfade 100 99999" and not keepChat then
		if IsValid(hg.chat) then
			hg.chat:SetRealAlpha(0)

			timer.Create("otrubhuy", 1, 1, function()
				if lply.organism and not lply.organism.otrub then lply:ConCommand("soundfade 0 1") end
				hg.chat:AnimateRealAlpha(255)
			end)
		end
	end

	if ply.cmdtimer < time then
		ply.cmdtimer = time + 0.1

		ply:ConCommand(cmd)
	end
end

local clr_black1 = Color( 0, 0, 0, 255)
local clr_black2 = Color( 0, 0, 0, 255)

local mat1 = Material("vgui/gradient-u")
local mat2 = Material("vgui/gradient-d")

local ang1 = Angle()
local ang2 = Angle()

hook.Add("HUDShouldDraw", "hg.HUDShouldDraw", function(id)
	if (fakeTimer and fakeTimer - 2 > CurTime()) then
		return false
	end
end)

hook.Add("HG_OnOtrub", "adsadsadhuy!!", function(ply)	
	if ply == LocalPlayer() then
		lply:SetDSP(17)
		plyCommand(lply,"soundfade 100 99999")
	end
end)

hook.Add("Player_Death", "adsadsadhuy!!", function(ply)
	if ply == LocalPlayer() then
		lply:SetDSP(17)
		plyCommand(lply,"soundfade 100 99999",true)
	end
end)

local alivestart = CurTime()
hg.screens = hg.screens or {}
local screens = hg.screens
local screened = 0
local curscreen = 1
local switch = false
local file_Delete = file.Delete
hg.alivecntr = hg.alivecntr or 0
local nextSeizureMemory = 0
local seizureMemory
local seizureMemoryEnd = 0
local wasSeizureActive = false
local earlyMemoryTaken = false
local lastMemoryHealth

local function remove_imgs()
	if file.Exists("dreams", "DATA") then
		local files, _ = file.Find("dreams/*", "DATA")

		for i, file in pairs(files) do
			file_Delete("dreams/"..file)
		end
	end
end

local disorientationLerp = 0
local disorientationVignetteMat = Material("effects/shaders/zb_vignette")
local shockVignetteMat = Material("effects/shaders/zb_vignette")
local concLerp = 0
local nauseaLerp = 0
local tinnitusConcLerp = 0

hook.Add("Player Spawn", "screenshot_game", function(ply)
	if OverrideSpawn then return end

	if ply == lply then
		disorientationLerp = 0
		concLerp = 0
		nauseaLerp = 0
		tinnitusConcLerp = 0
		lply:SetDSP(0)
		lply:ConCommand("soundfade 0 1")

		alivestart = CurTime()
		lply.tried_fixing_limb = nil

		hg.alivecntr = hg.alivecntr + 1
		curscreen = 1
		switch = false
		screened = 0
		earlyMemoryTaken = false
		lastMemoryHealth = nil

		for i, screen in ipairs(hg.screens) do
			hg.screens[i] = nil
		end

		remove_imgs()
	end
end)

hook.Add("InitPostEntity", "removeshits", function()
	remove_imgs()
end)

hook.Add("Player Disconnected", "removeshits", function()
	remove_imgs()
end)

hook.Remove("radialOptions", "DislocatedJoint")
hook.Remove("radialOptions", "DislocatedJoint2")
hook.Remove("radialOptions", "DislocatedJaw")

hg.MEMORY_BRAIN_THRESHOLD = 0.01
local blackoutLerp = 0
local otrubFadeLerp = 0
local pendingMemoryCapture = false
local lastMemoryCapture = 0

local function QueueMemoryCapture()
	pendingMemoryCapture = true
end

local function SaveMemoryScreen(tag)
	if gui.IsGameUIVisible() or gui.IsConsoleVisible() or IsValid(vgui.GetHoveredPanel()) then return end

	local data = render.Capture({
		format = "jpeg",
		x = 0,
		y = 0,
		w = ScrW(),
		h = ScrH(),
		quality = 1
	})
	if not data then return end

	local name = "dreams/dream"..hg.alivecntr.."_"..tag..(#screens + 1)..".jpg"
	if not file.Exists("dreams", "DATA") then file.CreateDir("dreams") end
	file.Write(name, data)
	lastMemoryCapture = CurTime()

	timer.Simple(1, function()
		screens[#screens + 1] = Material("data/"..name)
	end)
end

hook.Add("PostRender", "screenshot_think", function()
	local org = lply.organism

	if not org or not org.brain or !lply:Alive() then return end

	local health = lply:Health()
	if lastMemoryHealth and health < lastMemoryHealth then QueueMemoryCapture() end
	lastMemoryHealth = health

	if pendingMemoryCapture then
		pendingMemoryCapture = false
		if not org.otrub and blackoutLerp < 0.2 and CurTime() - lastMemoryCapture > 2 then SaveMemoryScreen("event_") end
	end

	if org.otrub then return end

	local part = CurTime() - alivestart
	if not earlyMemoryTaken and part > 3 then
		earlyMemoryTaken = true
		SaveMemoryScreen("")
	elseif part % 20 > 19 and (screened != math.Round(part / 20, 0)) then
		screened = math.Round(part / 20, 0)
		SaveMemoryScreen("")
	end
end)

local braindeathstart = CurTime() + 4
local lerpedpart = 0
local lerpedbrain = 0

local blindoverlay = Material("zcity/neurotrauma/blindoverlay.png")

local hg_potatopc
local old = false
local tinnitusSoundFactor
local hg_gopro = ConVarExists("hg_gopro") and GetConVar("hg_gopro") or CreateClientConVar("hg_gopro", "0", true, false, "Toggle GoPro-like first-person camera view", 0, 1)
local hg_epilepsy = ConVarExists("hg_epilepsy") and GetConVar("hg_epilepsy") or CreateClientConVar("hg_epilepsy", "1", true, false, "Epilepsy-safe seizures: no color flashes, only shock, low consciousness and shaking", 0, 1)

local function DrawSeizureMemory(org)
	if not org or not org.seizureActive or #screens == 0 or hg_epilepsy:GetBool() then
		seizureMemory = nil
		seizureMemoryEnd = 0
		return
	end

	local time = CurTime()
	if (not seizureMemory or time > seizureMemoryEnd) and time >= nextSeizureMemory then
		nextSeizureMemory = time + math.Rand(2.5, 6)
		seizureMemory = screens[math.random(#screens)]
		seizureMemoryEnd = time + math.Rand(0.45, 1.15)
	end

	if not seizureMemory or time > seizureMemoryEnd then return end
	if seizureMemory.IsError and seizureMemory:IsError() then return end

	local life = math.Clamp((seizureMemoryEnd - time) / 1.15, 0, 1)
	local flicker = 0.55 + math.abs(math.sin(time * 34)) * 0.45
	local alpha = math.Clamp(life * 155 * flicker, 0, 180)
	local jitter = 8 * (1 - life)

	surface.SetDrawColor(255, 255, 255, alpha)
	surface.SetMaterial(seizureMemory)
	surface.DrawTexturedRect(-jitter, -jitter, ScrW() + jitter * 2, ScrH() + jitter * 2)
end

local remDeathStateColor = Color(255, 255, 255, 0)
local wasMemoryDamaged = false
local wasMemoryOtrub = false

hook.Add("Post Post Processing", "organism-otrub-overlay", function()
	if not IsValid(lply) or not lply:Alive() then
		blackoutLerp = 0
		otrubFadeLerp = 0
		wasMemoryDamaged = false
		wasMemoryOtrub = false
		return
	end

	local org = lply.organism
	local replicated = lply.new_organism or {}
	if not org or not org.brain then return end

	local otrub = org.otrub or replicated.otrub or false
	local incapacitated = otrub and (org.incapacitated or replicated.incapacitated) or false
	local brain = org.brain or 0
	local damaged = brain > hg.MEMORY_BRAIN_THRESHOLD

	if (damaged and not wasMemoryDamaged) or (otrub and not wasMemoryOtrub) then QueueMemoryCapture() end
	wasMemoryDamaged = damaged
	wasMemoryOtrub = otrub

	blackoutLerp = LerpFT(0.1, blackoutLerp, incapacitated and 1 or 0)
	if blackoutLerp > 0.99 then blackoutLerp = 1 elseif blackoutLerp < 0.01 then blackoutLerp = 0 end
	if blackoutLerp > 0 then
		surface.SetDrawColor(0, 0, 0, blackoutLerp * 255)
		surface.DrawRect(-1, -1, ScrW() + 2, ScrH() + 2)
	end

	otrubFadeLerp = LerpFT(0.04, otrubFadeLerp, otrub and 1 or 0)
	if otrubFadeLerp > 0.01 and blackoutLerp < 1 then
		surface.SetDrawColor(0, 0, 0, otrubFadeLerp * 250)
		surface.DrawRect(-1, -1, ScrW() + 2, ScrH() + 2)
	end

	if hg.DrawConvulsionWhiteout then hg.DrawConvulsionWhiteout(org) end

	DrawSeizureMemory(org)

	if otrub then
		lerpedbrain = LerpFT(0.05, lerpedbrain, brain)
		local part = CurTime() - braindeathstart
		local time = 6 - math.min(math.max(lerpedbrain - 0.1, 0) * 4, 3)
		if curscreen > #screens then curscreen = 1 end
		if part % time > time / 3 and curscreen <= #screens and screens[curscreen] and !screens[curscreen]:IsError() then
			switch = true
			local part2 = math.ease.InOutSine(math.sin(((part % time) - time / 3) / (time / 3 * 2) * math.pi))
			lerpedpart = LerpFT(0.1, lerpedpart, part2)

			surface.SetDrawColor(255, 255, 255, math.Clamp(lerpedpart * 110, 0, 255))
			surface.SetMaterial(screens[curscreen])
			surface.DrawTexturedRect(0, 0, ScrW(), ScrH())

			DrawToyTown(4, ScrH())
		elseif switch then
			curscreen = curscreen >= #screens and 1 or curscreen + 1
			switch = false
		end
	else
		braindeathstart = CurTime() - 2
	end
end)

function hg.DrawIncapacitatedText()
	local _, deathStateEnd = GetLocalDeathState()
	if not deathStateEnd then return end
	if not lply:GetNWBool("hg_can_giveup", false) then return end

	local remaining = math.max(deathStateEnd - CurTime(), 0)
	remDeathStateColor.a = math.Clamp((INCAPACITATION_DEATH_TIME - remaining) / 2, 0, 1) * 255
	local binding = input.LookupBinding("giveup")
	binding = binding and binding ~= "" and string.upper(binding) or "K"
	draw.SimpleText("Press " .. binding .. " to give up.", "HomigradFontTypewriterSmall", ScrW() / 2, ScrH() * 0.62 + ScreenScale(18), Color(225, 225, 225, remDeathStateColor.a * (170 / 255)), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
end

hook.Add("Post Post Pre Post Processing", "organism-effects", function()
	local spect = IsValid(lply:GetNWEntity("spect")) and lply:GetNWEntity("spect")
	local organism = lply:Alive() and lply.organism or (viewmode == 1 and IsValid(spect) and spect.organism) or {}
	local new_organism = lply:Alive() and lply.new_organism or (viewmode == 1 and IsValid(spect) and spect.new_organism) or {}

	//hg.DrawAffliction(0, 0, 100, 100, 1, "pale")

	if organism.owner == LocalPlayer() then
		if new_organism.otrub and !old then
			if not (hg.SuddenBlackoutActive and hg.SuddenBlackoutActive()) then PlayLocalImpactSound("harmsting.ogg", 1) end
			hook.Run("HG_OnOtrub", new_organism.owner)
		end
		
		old = new_organism.otrub
	end

	--LerpVariables(FrameTime(),organism,new_organism)

	if not organism then return end
	local alive = lply:Alive() or (spect and spect:Alive())

	local health = (lply:Alive() and lply:Health()) or 100

	if not alive or follow then end

	local org = organism
	
	if not org.brain then return end
	
	local adrenaline = org.adrenaline or 0
	local pain = org.pain or 0
	local hurt = org.hurt or 0
	local blood = org.blood or 5000
	local bleed = org.bleed or 0
	local o2 = org.o2 and org.o2[1] or 30
	local brain = math.max(org.brain or 0, (tonumber(org.brainFog) or 0) * 0.04)
	local otrub = lply:Alive() and org.otrub or false
	local consciousness = math.Clamp(org.consciousness or 1, 0, 1)
	local analgesia = organism.analgesia or 0
	local analgesiaVisual = org.seizureActive and not hg_epilepsy:GetBool() and math.max(analgesia * 3, 3) or analgesia
	local health = health
	local disorientation = org.disorientation or 0
	local immobilization = org.immobilization or 0
	local incapacitated = org.incapacitated or new_organism.incapacitated or false
	local critical = org.critical or false
	local concussion = org.concussion or 0
	local concussionNausea = org.nausea or 0
	local concussionTinnitus = org.concussion_tinnitus or 0
	local cotard = org.cotard or new_organism.cotard or 0
	local deathStateEnd = new_organism.deathStateEnd or org.deathStateEnd
	local seizureActive = org.seizureActive or new_organism.seizureActive or false
	if deathStateEnd and deathStateEnd <= 0 then deathStateEnd = nil end
	if seizureActive and not wasSeizureActive then QueueMemoryCapture() end
	wasSeizureActive = seizureActive
	tinnitusSoundFactor = Lerp(FrameTime()*2.5,tinnitusSoundFactor or 0, math.min(math.max( lply.tinnitus and (lply.tinnitus - CurTime()) or 0, 0)*7.5,120))
	local tinnitusSoundFactor2 = tinnitusSoundFactor + (hook.Run("ModifyTinnitusFactor", tinnitusSoundFactor) or 0)

	--print(lply.tinnitus)
	if org.otrub then
		//DrawMotionBlur(0.1, 1., 0.1)
		//lply:ScreenFade( SCREENFADE.IN, clr_black2, 2, 0.5 )
	end
	
	--maybe 56, 30?
	local normaldsp = hg_gopro:GetBool() and 55 or 0
	lply:SetDSP(normaldsp)

	if otrub or ((fakeTimer and fakeTimer - 2 > CurTime()) and GetConVar("hg_deathfadeout"):GetBool()) then
		--if otrub or (fakeTimer and fakeTimer - 2 > CurTime()) then
		clr_black1.a = math.Clamp(pain / 50 * 255, 250, 255)
		//lply:ScreenFade( SCREENFADE.IN, clr_black2, 2, 0.5 )
		--lply:ScreenFade( SCREENFADE.IN, Color(0,0,0,255), 2, 0.5 )
		
		if isnumber(zb.ROUND_STATE) and (zb.ROUND_STATE ~= 1) then
			lply:SetDSP(normaldsp)
			plyCommand(lply,"soundfade "..tinnitusSoundFactor2.." 25")
		elseif lply:Alive() then
			lply:SetDSP(17)
			plyCommand(lply,"soundfade 100 25")
		end
	else
		plyCommand(lply,"soundfade "..tinnitusSoundFactor2.." 25")

		if ((disorientation and disorientation > 3) or (brain and brain > 0.2) or lply.PlayerClassName == "headcrabzombie" or lply:GetNetVar("headcrab")) and lply:Alive() then
			lply:SetDSP(130)
		else
			lply:SetDSP((lply.hgExtraDSP and lply:Alive()) and 130 or normaldsp)
		end
	end

	if not alive then
		return false
	end
	
	local traitScreenEffects = lply:GetTraitMultiplier("screen_effects", 1)
	local lowConsciousnessVisual = math.Clamp((0.5 - consciousness) / 0.2, 0, 1) * traitScreenEffects
	local shockVisual = math.Clamp(((org.shock or 0) - 18) / 62, 0, 1) * traitScreenEffects
	local lowBloodVisual = math.Clamp((4300 - blood) / 1300, 0, 1) * traitScreenEffects
	local lowO2Visual = math.Clamp((18 - o2) / 18, 0, 1) * traitScreenEffects
	local hypoxicVignette = math.max(lowBloodVisual ^ 1.6 * 0.4, lowO2Visual ^ 1.5 * 0.5)
	local shockVignette = math.max(lowConsciousnessVisual ^ 1.35, shockVisual ^ 2.5 * 0.8, hypoxicVignette)
	local consciousnessBlackout = lowConsciousnessVisual ^ 2.6 * 0.58
	k1 = Lerp(FrameTime() * 15, k1 or 0, math.Clamp((adrenaline - 3) / 0.5, 0, 1.5))
	k2 = (30 - (o2 or 30)) / 30 + consciousnessBlackout
	k3 = ((5000 / math.max(blood, 1000)) - 1) * 1.5

	local stamina = org.stamina and org.stamina[1] or 180
	local k4 = math.Clamp((EXHAUSTED_THRESHOLD - stamina) / EXHAUSTED_THRESHOLD, 0, 1)

	DrawSharpen(k1 * 2, k1 * 1)
	disorientation = hg.GetVisualDisorientation(org)
	if (lply.PlayerClassName == "headcrabzombie" or lply:GetNetVar("headcrab")) and lply:Alive() then
		disorientation = disorientation + 100
	end

	disorientation = disorientation + amtflashed * 5

	disorientationLerp = LerpFT(disorientation > disorientationLerp and 1 or 0.15, disorientationLerp, math.max(lply.hgExtraDisorientation or 0, disorientation))

	local disVig = math.Clamp((disorientationLerp - 0.4) / 3.6, 0, 1)
	if disVig > 0.01 and lply:Alive() then
		disVig = disVig * disVig * (3 - 2 * disVig)
		render.UpdateScreenEffectTexture()
		disorientationVignetteMat:SetFloat("$c2_x", CurTime() + 10000)
		disorientationVignetteMat:SetFloat("$c0_z", disVig * 0.45)
		disorientationVignetteMat:SetFloat("$c1_y", disVig * 1.0)
		render.SetMaterial(disorientationVignetteMat)
		render.DrawScreenQuad()
	end

	if shockVignette > 0.01 and lply:Alive() then
		local shockCoverage = math.Clamp(shockVignette * 2.6, 0, 2.6)
		local shockBorder = math.Clamp((shockCoverage / 2.4) ^ 0.9 * 0.62, 0, 0.62)
		render.UpdateScreenEffectTexture()
		shockVignetteMat:SetFloat("$c2_x", CurTime() + 10000)
		shockVignetteMat:SetFloat("$c0_z", shockBorder)
		shockVignetteMat:SetFloat("$c1_y", shockCoverage)
		render.SetMaterial(shockVignetteMat)
		render.DrawScreenQuad()
	end

	if (disorientationLerp > 1 and lply:Alive()) or brain > 0 then
		local add2 = math.max(disorientationLerp - 1, 0)
		if not brain_motionblur and lply.PlayerClassName ~= "headcrabzombie" then hg.DrawWorldMotionBlur(0.15 - math.Clamp(add2 / 1, 0, 0.1), add2 * 2, 0.001) end
		if disorientationLerp > 2 then
			local add = (disorientationLerp - 2) * 2
			local time = CurTime() * 3
			local mul = math.Clamp(add / 16, 0, 0.2)

			ang1[1] = math.cos(time) + math.sin(time * 0.5) + math.sin((time - 5) * 1.1)
			ang1[2] = math.sin(time) + math.cos(time * 0.5) + math.sin((time + 1) * 1.1)
			ViewPunch(ang1 * mul * 0.125)
			//ViewPunch2(ang1 * mul * 1 * 0.25)

			//local ang = lply:EyeAngles()
			//lply:SetEyeAngles(ang - ang1 * 0.01)

			ang2[3] = math.Rand(-15,15) * mul
			//SetViewPunchAngles(ang2)
			//ViewPunch(ang1 * mul * 1)
		end
	end


	//pain = math.abs(math.cos(CurTime())) * 40
	if cotard <= 0 and ((pain > 0) or (hurt > 0) or (immobilization > 0) or (brain > 0)) then
		local k = ((hurt + immobilization / 15) / 2)
		--DrawToyTown(1, k * ScrH())
		local newpain = pain - 10
		if newpain > 0 then
			//surface.SetDrawColor(0, 0, 0, (newpain / 20) * 255 - math.ease.InOutCirc(math.abs(math.cos(CurTime()))) * 50)
			//surface.SetMaterial(pain_mat)
			//surface.DrawTexturedRect(-1, -1, ScrW()+1, ScrH()+1)
			local blur = math.max((newpain / 30 + brain * 10),0) / 30
			if blur > 0 then
				DrawMaterialOverlay( "sprites/mat_jack_hmcd_scope_aberration", blur )
			end
		end
	end
	hg_potatopc = hg_potatopc or hg.ConVars.potatopc
	local potato = hg_potatopc:GetBool()
	if (k1 > 0) or (k2 > 0) or (k3 > 0) or (k4 > 0) or brain > 0 then
		if !potato then
			DrawToyTown(2, (k3 * 3 + k2 * 1 + k4 * 1.5 + brain * 10) * ScrH() / 2)
		else

		end
	end

	--DrawMaterialOverlay( "homigrad/vgui/bloodblur.png", 0)
	local view = render.GetViewSetup()
	--RenderSuperDoF(view.origin,view.angles,0)
	if analgesiaVisual > 1 then
		DrawMaterialOverlay( "particle/warp4_warp_noz", -(analgesiaVisual - 0.5) * math.sin(CurTime()) * 5 / 150 )
	end

	/*

	local amt = (math.cos(addtime) + math.sin(addtime * 3) + math.sin(addtime * 2)) / 90
	local amt2 = (math.sin(addtime) + math.cos(addtime * 5) + math.sin(addtime * 6)) / 90
	surface.SetDrawColor(255,255,255,math.abs(amt * 255 * 30))
	surface.SetMaterial(blindoverlay)

	local mat = Matrix({
		{1 - amt, amt, 0, -amt2 / 2},
		{amt2, 1 - amt2, 0, -amt / 2},
		{0, 0, 1, 0},
		{0, 0, 0, 1},
	})
	blindoverlay:SetMatrix("$basetexturetransform", mat)
	surface.DrawTexturedRect(0, 0, ScrW(), ScrH())

	*/

	tabblood["$pp_colour_colour"] = Lerp(FrameTime() * 30, tabblood["$pp_colour_colour"], math.max(0, (blood / 5000) * (potato and (blood / 5000) or 1) * (1 - lowBloodVisual ^ 1.3 * 0.6) - (!org.otrub and potato and k2 or 0) - k4 * 0.5 - (potato and consciousnessBlackout * 0.05 or consciousnessBlackout * 0.32) + (math.max(analgesiaVisual - 1, 0) * math.sin(CurTime()) * 5)))
	//tabblood["$pp_colour_contrast"] = Lerp(FrameTime() * 30, tabblood["$pp_colour_contrast"], health < 80 and math.max(1.5 * ( 1 - math.min(health / 50, 1) ), 1 ) or 1)
	tabblood["$pp_colour_brightness"] = Lerp(FrameTime() * 30, tabblood["$pp_colour_brightness"], (potato and ((blood / 5000 - 1) / 2 - (!org.otrub and k2 / 10 or 0) - k4 / 12) or 0) - consciousnessBlackout * 0.09 )
	tabblood["$pp_colour_addb"] = 0
	//tabblood["$pp_colour_addg"] = k2 / 15
	//tabblood["$pp_colour_addr"] = k2 / 15
	--tab["$pp_colour_brightness"] = k1 > 1 and -(k1 - 1) / 20 or 0
	--tab["$pp_colour_contrast"] = k1 > 1 and -(k1 - 1) / 10 + 1 or 1
	--DrawBloom( 0.80, 2, 9, 9, 1, 1, 1, 1, 1 )
	//DrawColorModify(tab)
	
	DrawColorModify(tabblood)

	if concussion > 0 and lply:Alive() then
		concLerp = LerpFT(0.03, concLerp, concussion)
		if concLerp > 1.0 then
			local wobbleTime = CurTime() * 2.5
			local wobbleAmt = math.Clamp((concLerp - 1.0) / 3, 0, 0.4)
			local wobbleAng = Angle(
				math.sin(wobbleTime) * wobbleAmt * 3,
				math.cos(wobbleTime * 0.7) * wobbleAmt * 4,
				math.sin(wobbleTime * 1.3) * wobbleAmt * 2
			)
			ViewPunch(wobbleAng)
		end
		if concLerp > 2.0 then
			local blurAmt = math.Clamp((concLerp - 2.0) / 3, 0, 0.15)
			DrawToyTown(2, blurAmt * ScrH())
		end
	else
		concLerp = LerpFT(0.15, concLerp, 0)
		if concLerp < 0.05 then concLerp = 0 end
	end

	if concussionNausea > 0 and lply:Alive() then
		nauseaLerp = LerpFT(0.02, nauseaLerp, concussionNausea)
		if nauseaLerp > 1.0 then
			local swayTime = CurTime() * 1.8
			local swayAmt = math.Clamp((nauseaLerp - 1.0) / 4, 0, 0.3)
			local swayAng = Angle(
				math.sin(swayTime) * swayAmt * 2,
				math.cos(swayTime * 0.6) * swayAmt * 3,
				0
			)
			ViewPunch(swayAng)
		end
	else
		nauseaLerp = LerpFT(0.15, nauseaLerp, 0)
		if nauseaLerp < 0.05 then nauseaLerp = 0 end
	end

	if concussionTinnitus > 0.1 and lply:Alive() then
		tinnitusConcLerp = LerpFT(0.02, tinnitusConcLerp, concussionTinnitus)
	else
		tinnitusConcLerp = LerpFT(0.15, tinnitusConcLerp, 0)
		if tinnitusConcLerp < 0.05 then tinnitusConcLerp = 0 end
	end

	local ent = IsValid(lply.FakeRagdoll) and lply.FakeRagdoll or lply

	if otrub then
		--[[render.PushFilterMag( TEXFILTER.ANISOTROPIC )
		render.PushFilterMin( TEXFILTER.ANISOTROPIC )

		local textOtrub = "You are unconscious. "
		local textOtrub2 =  
			( critical and "You can't be saved." ) or 
			( incapacitated and "You will not get up without someone's help." ) or 
			( 
				"You will probably wake up in "
				..( 	
					( pain < 50 and "about a minute." ) or 
					( pain < 100 and "about two minutes." ) or 
					"a few minutes."
				) 
			)

		local parsed = markup.Parse( 
			"<font=HomigradFontMedium>"..
			( critical and "You're criticaly injured." or textOtrub )..
			"\n<colour=255,"..( critical and 25 or 255 )..","..( critical and 25 or 255 ) ..",255>"..
			( textOtrub2 ).."</colour></font>" 
		)
		--((critical and "You can not be saved.") or 
		--(incapacitated and "You will not get up without someone's help.") or 
		--( "You will probably wake up in " .. (pain < 50 and "about a minute.") ) or 
		--((pain < 100 and "about two minutes.") or "a few minutes.")) -- WTF???
		
		--surface.SetTextColor(255,255,255,255)
		--surface.SetFont("HomigradFontMedium")
		--local txtSizeX, txtSizeY = surface.GetTextSize(textOtrub)
		--surface.SetTextPos(ScrW()/2 - (txtSizeX/2),ScrH()/1.1 - (txtSizeY/2))
		--surface.DrawText(textOtrub)

		parsed:Draw( ScrW()/2, ScrH()/1.1, TEXT_ALIGN_CENTER, nil, nil, TEXT_ALIGN_CENTER )
		
		render.PopFilterMag()
			render.PopFilterMin()--]]
	end

	if IsValid(ent) and ent.Blinking and lply:Alive() then
		surface.SetDrawColor(0,0,0,255)
		if amtflashed and amtflashed > 0.1 and amtflashed < 0.8 and ent.Blinking > 0.1 then
			surface.DrawRect(-1, -1,ScrW() + 1,ScrH() + 1)
			//surface.DrawRect(-1,-1,ScrW()+1,ent.Blinking * ScrH())
			//surface.DrawRect(-1,ScrH() + 1,ScrW()+1,-ent.Blinking * ScrH())
		end
	end

end)

hook.Add("OnNetVarSet","wounds_netvar",function(index, key, var)
	if key == "wounds" then
		local ent = Entity(index)
		--local ent = hg.RagdollOwner(ent) or ent
		
		if IsValid(ent) then
			var = istable(var) and var or {}
			if ent.wounds then
				for i = 1, #ent.wounds do
					if !var or !var[i] then continue end
					var[i][5] = ent.wounds[i][5]
					var[i].visualReadyAt = ent.wounds[i].visualReadyAt
				end
			end
			for _, wound in ipairs(var) do
				wound.visualReadyAt = wound.visualReadyAt or (CurTime() + 0.2)
			end

			ent.wounds = var
			--PrintTable(ent.wounds)
			local rag = IsValid(ent:GetNWEntity("FakeRagdoll")) and ent:GetNWEntity("FakeRagdoll")-- or IsValid(ent:GetNWEntity("RagdollDeath")) and ent:GetNWEntity("RagdollDeath")
			if IsValid(rag) then
				rag.wounds = var
			end
			local deathRag = IsValid(ent:GetNWEntity("RagdollDeath")) and ent:GetNWEntity("RagdollDeath")
			if IsValid(deathRag) and deathRag != rag then
				deathRag.wounds = var
			end
		end
	end
end)

hook.Add("OnNetVarSet","wounds_netvar2",function(index, key, var)
	if key == "arterialwounds" then
		local ent = Entity(index)
		--local ent = hg.RagdollOwner(ent) or ent
		
		if IsValid(ent) then
			var = istable(var) and var or {}
			if ent.arterialwounds then
				for i = 1, #ent.arterialwounds do
					if not var[i] then continue end
					var[i][5] = ent.arterialwounds[i][5]
					var[i].visualReadyAt = ent.arterialwounds[i].visualReadyAt
				end
			end
			for _, wound in ipairs(var) do
				wound.visualReadyAt = wound.visualReadyAt or (CurTime() + 0.2)
			end

			ent.arterialwounds = var
			local rag = IsValid(ent:GetNWEntity("FakeRagdoll")) and ent:GetNWEntity("FakeRagdoll")-- or IsValid(ent:GetNWEntity("RagdollDeath")) and ent:GetNWEntity("RagdollDeath")
			
			if IsValid(rag) then
				rag.arterialwounds = var
			end
			local deathRag = IsValid(ent:GetNWEntity("RagdollDeath")) and ent:GetNWEntity("RagdollDeath")
			if IsValid(deathRag) and deathRag != rag then
				deathRag.arterialwounds = var
			end
		end
	end
end)

hook.Add("Player Spawn", "removewounds", function(ply)
	if OverrideSpawn then return end

	ply.wounds = {}
	ply.arterialwounds = {}

	local rag = ply:GetNWEntity("FakeRagdoll")
	if IsValid(rag) then
		rag.wounds = {}
		rag.arterialwounds = {}
	end
end)

hook.Add("Fake", "huyhuyhuy235", function(ply,ragdoll)
	if not IsValid(ragdoll) then return end

	ragdoll.wounds = ply.wounds
	ragdoll.arterialwounds = ply.arterialwounds
	ragdoll.hgBloodVisualReadyAt = CurTime() + 0.2
end)

function hg.applyFountain(pos, ang, mul, mul2, forward, ent)
	if bit.band(util.PointContents(pos), CONTENTS_WATER) == CONTENTS_WATER then
		if math.random(2) == 1 then return end
		hg.addBloodPart2(pos, ang:Forward() * forward * 0.5 + VectorRand(-25,25) * mul2, nil, nil, nil, nil, true, ent)
		hg.addBloodPart2(pos + VectorRand(-1,1), ang:Forward() * forward * 0.25 + VectorRand(-10,10) * mul2, nil, nil, nil, nil, true, ent)
		//hg.addBloodPart2(pos + VectorRand(-1,1), ang:Forward() * forward * 0.25 + VectorRand(-10,10) * mul2, nil, nil, nil, nil, true, nil, ent)
	else
		local fountainSpeed = math.Clamp(forward * 0.28, 105, 230)
		local pulseWave = 0.72 + math.abs(math.sin(CurTime() * 3) + math.cos(CurTime() * 5)) * 0.14
		hg.addBloodPart(pos, ang:Forward() * fountainSpeed * pulseWave + ang:Right() * (math.sin(CurTime()) + math.sin(CurTime() * 2)) * 10 + VectorRand(-3, 3), nil, nil, nil, true, nil, ent, nil, nil, 0.75, 5)
		hg.addBloodPart(pos + VectorRand(-1,1), ang:Forward() * 48 + VectorRand(-18,18) * mul2, nil, nil, nil, nil, nil, ent, nil, nil, 0.9, 5)
		//hg.addBloodPart(pos + VectorRand(-1,1), ang:Forward() * 55 + VectorRand(-25,25) * mul2,nil,nil,nil,nil, nil, ent)
	end
end

local vecTorso = Vector(1, 1, 1)
local checkpulsebones = {
	["ValveBiped.Bip01_Head1"] = true,
	["ValveBiped.Bip01_R_Hand"] = true,
	["ValveBiped.Bip01_L_Hand"] = true,
}
local hg_blood_fps = ConVarExists("hg_blood_fps") and GetConVar("hg_blood_fps") or CreateClientConVar("hg_blood_fps", 24, true, nil, "fps to draw blood", 12, 165)
local hg_blood_draw_distance = ConVarExists("hg_blood_draw_distance") and GetConVar("hg_blood_draw_distance") or CreateClientConVar("hg_blood_draw_distance", 1024, true, nil, "distance to draw blood", 0, 4096)
local arterySizeMul = 1.35
local bleedDown = Vector(0, 0, -1)
local arteryBurstCount = 2

local function getBleedPressureDrive(org)
	local pressure = math.max(tonumber(org.bloodPressure) or 92, 0)
	local hypotension = math.Clamp(tonumber(org.hypotension) or 0, 0, 1)
	return pressure, math.Clamp(pressure / 92, 0, 1.4) ^ 1.5 * (1 - hypotension * 0.2)
end

local function getBleedDirection(ang)
	local dir = ang and ang:Forward() or vector_origin
	if dir:LengthSqr() <= 0.001 then return bleedDown end
	return dir:GetNormalized()
end

local function getWoundVisualRate(org, wound, index, arterial)
	if (tonumber(wound[1]) or 0) <= 0 then return 0 end
	local rates = arterial and org.arterialWoundBleedRates or org.woundBleedRates
	local liveRate = rates and tonumber(rates[index])
	if liveRate then return math.max(liveRate, 0) end
	local woundRate = tonumber(wound.visualBleedRate)
	if woundRate then return math.max(woundRate, 0) end
	local severity = math.max(tonumber(wound[1]) or 0, 0)
	local totalRate = arterial and tonumber(org.arterialBleed) or tonumber(org.venousBleed)
	return math.max(totalRate or severity * (arterial and 2.25 or 0.24), 0)
end

local function getWoundSizeK(wound, maxSize)
	return math.Clamp(math.sqrt(math.max(tonumber(wound[1]) or 0, 0) / maxSize), 0, 1)
end

local arteryStreamFlow = 0.7
local arteryStreamLift = 0.3

local function getHeartbeatLift(org, index)
	local bpm = tonumber(org.heartbeat) or tonumber(org.pulse) or 70
	if bpm <= 1 then return -1 end
	local phase = (CurTime() * bpm / 60 + index * 0.17) % 1
	if phase >= 0.32 then return -1 end
	return math.sin(phase / 0.32 * math.pi) * 2 - 1
end

local hg_supercheapblood = ConVarExists("hg_supercheapblood") and GetConVar("hg_supercheapblood") or CreateClientConVar("hg_supercheapblood", 0, true, true, "0 = advanced blood, 1 = cheapest old Z-City blood, 2 = ZCici blood (1 and 2 turn AdvancedBlood off)", 0, 2)

local defaultArteryBore = 0.35

local function getWoundBore(wound)
	return math.Clamp(tonumber(wound.bore) or defaultArteryBore, 0, 1)
end

local function emitCheapBleeding(ent, org, pos, ang, visualRate, interval, kind, bore)
	local volume = math.min(visualRate * interval, 12)
	bore = bore or 0
	local vel, size
	local artery = kind ~= nil
	if kind == "jet" then
		local _, pressureDrive = getBleedPressureDrive(org)
		local push = math.Clamp(45 + math.sqrt(visualRate) * 20, 45, 230) * Lerp(bore, 1.3, 0.4) * math.min(pressureDrive, 1.1)
		vel = getBleedDirection(ang) * push + bleedDown * bore * 45 + VectorRand(-8, 8) * (0.5 + bore)
		size = math.Clamp((0.5 + math.sqrt(visualRate) * 0.24) * Lerp(bore, 0.7, 1.9), 0.45, 6) * arterySizeMul
	elseif kind == "pour" then
		local _, pressureDrive = getBleedPressureDrive(org)
		vel = getBleedDirection(ang) * math.Rand(8, 20) * Lerp(bore, 1, 0.5) * math.min(pressureDrive, 1.1) + bleedDown * math.Rand(30, 60) + VectorRand(-5, 5)
		size = math.Clamp((0.6 + math.sqrt(visualRate) * 0.28) * Lerp(bore, 0.9, 1.9), 0.6, 7) * arterySizeMul
	else
		vel = VectorRand(-15, 15)
		size = math.Clamp((0.35 + math.sqrt(visualRate) * 0.2) * Lerp(bore, 1, 1.6), 0.35, 4.5) * 1.5
	end
	local part = hg.addBloodPart(pos, vel, nil, size, size, artery, nil, ent, not artery and volume < 0.25)
	if part then
		part.volume = volume
		part.pour = kind == "pour" or nil
	end
end

local function emitJugularBleeding(ent, wound, pos, ang, visualRate, interval)
	local outward = getBleedDirection(ang)
	local count = math.Clamp(math.ceil(visualRate / 4), 2, 5)
	local volume = math.min(visualRate * interval, 8) / count
	local size = math.Clamp(0.6 + math.sqrt(visualRate) * 0.25, 0.6, 2.4) * 1.5
	local speed = 10 + math.sqrt(visualRate) * 5
	local phase = CurTime() * 3 + ent:EntIndex() * 0.37
	local sway = ang:Right() * math.sin(phase) * 3 + ang:Up() * math.cos(phase * 0.7) * 2
	for _ = 1, count do
		local vel = outward * speed * math.Rand(0.8, 1.1) + bleedDown * math.Rand(20, 40) + sway + VectorRand(-3, 3)
		local part = hg.addBloodPart(pos + VectorRand(-0.4, 0.4), vel, nil, size, size, false, nil, ent, volume < 0.25)
		if part then part.volume = volume end
	end
end

local function emitOrdinaryBleeding(ent, org, wound, pos, ang, visualRate, interval)
	if wound.vessel == "jugular" then return emitJugularBleeding(ent, wound, pos, ang, visualRate, interval) end
	local sizeK = getWoundSizeK(wound, 18)
	local slash = tonumber(wound[6]) == 2 or wound.woundType == "slash"
	local bullet = wound.woundType == "bullet"
	local _, pressureDrive = getBleedPressureDrive(org)
	local outward = getBleedDirection(ang)
	local dropVolume = math.min(visualRate * interval, 8)
	local concentration = math.Clamp((tonumber(wound[1]) or 0) / math.max(dropVolume, 0.2) / 12, 0, 1)
	local phase = CurTime() * 4.5 + ent:EntIndex() * 0.37
	local opening = math.Clamp(((tonumber(wound[1]) or 0) - 6) / 12, 0, 1)
	local jetK = opening * opening * math.Clamp(visualRate / 4, 0, 1)
	local spread = (1 - concentration * 0.6) * (1 - jetK * pressureDrive * 0.75)
	local lateral = ang:Right() * math.sin(phase) * (2 + sizeK * 9) * spread
		+ ang:Up() * math.cos(phase * 0.73) * (1 + sizeK * 6) * spread
	local flick = 6 + sizeK * 14
	local speed = (flick + jetK * (bullet and 60 or (slash and 40 or 25))) * pressureDrive
	local vel = outward * speed * math.Rand(0.6, 1.1) + bleedDown * math.Rand(10, 30)
		+ lateral + VectorRand(-(2 + sizeK * 10) * spread, (2 + sizeK * 10) * spread)
	local count = math.Clamp(math.ceil(dropVolume / 2 + jetK * pressureDrive * 2), 1, 4)
	local volume = dropVolume / count
	local size = math.Clamp(0.35 + math.sqrt(visualRate) * 0.18, 0.35, 2) * 1.5
	for _ = 1, count do
		local part = hg.addBloodPart(pos + VectorRand(-0.3, 0.3), vel * math.Rand(0.7, 1.2) + VectorRand(-5, 5), nil, size, size, false, nil, ent, volume < 0.25)
		if part then part.volume = volume end
	end
end

local function emitPouringBleeding(ent, org, wound, index, pos, ang, water, visualRate, interval, forceMul)
	if water then
		hg.addBloodPart2(pos, VectorRand(-5, 5), nil, nil, nil, nil, true, ent)
		return true
	end

	local compression = math.Clamp(tonumber((org.arterialWoundPressureMultipliers or {})[index]) or 1, 0, 1)
	local _, pressureDrive = getBleedPressureDrive(org)
	local bore = getWoundBore(wound)
	local flow = math.min(pressureDrive, 1.1) * compression * (forceMul or 1) * Lerp(bore, 1, 0.6)
	local volume = math.min(visualRate * interval, 12)
	local count = math.Clamp(math.ceil(volume / Lerp(bore, 1.5, 3)), 1, 4)
	local dropVolume = volume / count
	local size = math.Clamp((0.5 + math.sqrt(visualRate) * 0.24) * Lerp(bore, 0.85, 1.8), 0.5, 6) * arterySizeMul * 1.3
	local outward = getBleedDirection(ang)
	for _ = 1, count do
		local vel = outward * math.Rand(8, 22) * flow + bleedDown * math.Rand(40, 80) + VectorRand(-6, 6) * (0.6 + bore * 0.6)
		local part = hg.addBloodPart(pos + VectorRand(-0.4, 0.4) * (1 + bore), vel, nil, size, size, true, nil, ent, false)
		if part then
			part.volume = dropVolume
			part.pour = true
		end
	end
	return false
end

local function emitArterialBleeding(ent, org, wound, index, pos, ang, boneAng, water, visualRate, interval, forceMul)
	if wound.pour then return emitPouringBleeding(ent, org, wound, index, pos, ang, water, visualRate, interval, forceMul) end
	local compression = math.Clamp(tonumber((org.arterialWoundPressureMultipliers or {})[index]) or 1, 0, 1)
	if water then
		for _ = 1, math.max(math.ceil(arteryBurstCount * compression), 1) do
			hg.addBloodPart2(pos, VectorRand(-5, 5), nil, nil, nil, nil, true, ent)
		end
		return true
	end

	local sizeK = math.Clamp((tonumber(wound[1]) or 0) / 18, 0, 1)
	local opening = math.Clamp((tonumber(wound[1]) or 0) / 10, 0, 1)
	local jetK = Lerp(math.Clamp(visualRate / 25, 0, 1), 0.35, 1) * math.Clamp(opening * 2, 0.3, 1)
	local _, pressureDrive = getBleedPressureDrive(org)
	local lift = getHeartbeatLift(org, index)
	local liftK = (lift + 1) * 0.5
	local meanPressure = math.max(tonumber(org.bloodPressure) or 92, 0)
	local systolic = math.max(tonumber(org.systolic) or meanPressure * 1.3, 0)
	local diastolic = math.Clamp(tonumber(org.diastolic) or meanPressure * 0.87, 0, systolic)
	local pulseAmplitude = math.Clamp((systolic - diastolic) / 40, 0, 1)
	local beat = Lerp(pulseAmplitude, 0.6, liftK)
	local jetReach = math.sqrt(math.Clamp(Lerp(liftK, diastolic, systolic) / 120, 0, 1.6))
	pressureDrive = math.min(pressureDrive, 1.1) * compression
	local count = math.Clamp(math.ceil((1 + jetK * (arteryBurstCount - 1 + 3 * arteryStreamFlow)) * compression * Lerp(beat, 0.35, 1)), 1, 5)
	local volume = math.min(visualRate * interval / count, 8)
	local time = CurTime()
	local localDir = wound[6]
	local sprayDir = getBleedDirection(ang)
	if boneAng and isvector(localDir) and localDir:LengthSqr() > 0.001 then
		local _, sprayAng = LocalToWorld(vector_origin, localDir:Angle(), vector_origin, boneAng)
		sprayDir = -sprayAng:Forward()
	end
	local reach = wound[7] == "aorta" and 1.05 or (wound[7] == "arteria" and 1.03 or 1)
	local bore = getWoundBore(wound)
	local pouring = bore > 0.65 or (ent:EntIndex() * 17 + index * 7) % 5 < 2
	count = math.max(math.ceil(count * Lerp(bore, 1, 0.5)), 1)
	volume = math.min(visualRate * interval / count, 12)
	local phase = time + ent:EntIndex() * 0.37 + index * 0.7
	local sprayAng = sprayDir:Angle()
	local flowWave = 0.85 + (math.abs(math.sin(phase * 2) + math.cos(phase * (5 + index * 2))
		+ math.sin(phase * (1 + index))) * 0.6 + math.sin(phase * 2)) * 0.05
	local sway = jetK * pressureDrive * arteryStreamFlow * (forceMul or 1)
	local streamSpeed = math.Clamp((isvector(localDir) and localDir:Length() or 100) * 3.3, 120, 390)
		* reach * jetReach * compression * arteryStreamFlow * flowWave * jetK * (forceMul or 1) * Lerp(beat, 0.25, 1.2)
		* Lerp(bore, 1.25, 0.5)
	local velocity = sprayDir * streamSpeed
		+ vector_up * streamSpeed * arteryStreamLift * lift
		+ sprayAng:Right() * (pouring and 30 or 25) * sway * math.sin(phase * 2) * math.cos(phase * 4)
		+ sprayAng:Up() * (pouring and 25 or 20) * sway * math.sin(phase * 3) * math.cos(phase)

	for _ = 1, count do
		local dropVolume = volume
		local size = math.Clamp((0.45 + math.sqrt(visualRate) * 0.22) * Lerp(bore, 0.7, 1.9), 0.45, 6) * arterySizeMul * 1.2
		local spread = (pouring and 4 + sizeK * 8 or 1 + sizeK) * pressureDrive * arteryStreamFlow * 0.5 * (0.7 + bore * 0.6)
		local vel = velocity * math.Rand(pouring and 0.85 or 0.95, pouring and 1.05 or 1.02)
			+ VectorRand(-spread, spread)
		vel = vel + bleedDown * math.Rand(15, 35) * (1 - math.min(jetK * pressureDrive, 1))
		if pouring and pressureDrive > 0.05 then vel = vel + bleedDown * math.Rand(15, 35) * arteryStreamFlow * (1 + bore) end
		local part = hg.addBloodPart(pos, vel, nil, size, size, true, nil, ent, dropVolume < 0.25 and bore < 0.5)
		if part then
			part.volume = dropVolume
			part.pour = pouring or nil
		end
	end
	return false
end

local pitchAddClasses = {
	["furry"] = 20,
	["headcrabzombie"] = -60
}
local muffedClasses = {
	["headcrabzombie"] = true
}

local function getArterySoundEnt(ent)
	if not IsValid(ent) then return end

	local rag = ent.GetNWEntity and ent:GetNWEntity("FakeRagdoll")
	if IsValid(rag) then return rag end

	rag = ent.GetNWEntity and ent:GetNWEntity("RagdollDeath")
	if IsValid(rag) and (not ent:IsPlayer() or not ent:Alive()) then return rag end

	return ent
end

local hg_heartbeat_volume = ConVarExists("hg_heartbeat_volume") and GetConVar("hg_heartbeat_volume") or CreateClientConVar("hg_heartbeat_volume", 1, true, nil, "heartbeat loudness", 0, 4)

-- Returns a valid bone index or nil. Handles both bone names (string) and
-- bone indices (number) stored in wound data, and protects against invalid
-- bone ids (-1) which would crash the engine via GetBonePosition/GetBoneMatrix.
local function GetValidBone(ent, bone)
	if not IsValid(ent) then return nil end
	local id
	if type(bone) == "number" then
		id = bone
	else
		id = ent:LookupBone(bone or "")
	end
	if not id or id < 0 then return nil end
	return id
end

local function GetWoundBoneMatrix(ent, bone)
	local id = GetValidBone(ent, bone)
	if not id then return end
	return ent:GetBoneMatrix(id), id
end

local function GetWoundTransform(ent, wound, mat, boneID)
	return hg.organism.GetWoundTransform(ent, wound)
end

hook.Add("Player-Ragdoll think", "organism-think-client-blood", function(ply, ent, time)
	if ent:IsPlayer() then
		local body = getArterySoundEnt(ent)
		if IsValid(body) and body ~= ent then return end
		if not ent:Alive() then return end
	end
	--local ent = IsValid(ply.FakeRagdoll) and ply.FakeRagdoll or ply
	--print(ply,ent,ply.organism.owner,ply.new_organism.owner)
	local organism = ply.organism or ply.new_organism or ent.organism or ent.new_organism
	local new_organism = ply.new_organism or ent.new_organism or organism
	
	local seen = ent.shouldTransmit-- and not ent.NotSeen
	local wounds = ent.wounds
	if not istable(wounds) or #wounds == 0 then wounds = ply.wounds end
	local arterialwounds = ent.arterialwounds
	if not istable(arterialwounds) or #arterialwounds == 0 then arterialwounds = ply.arterialwounds end

	local org = ent.organism or ent.new_organism or organism

	if !org then return end

	if org and org.pulse and org.o2 and org.o2[1] then
		local pulse = org.heartbeat
		org.pulsethink = org.pulsethink or 0
		local speed = math.Clamp(org.heartbeat / 60, 1, 3.3) * 0.5 * (org.o2[1] < 8 and 0 or 1)
		org.pulsethink = org.pulsethink + (org.heartbeat > 1 and 1 or 0) * (org.holdingbreath and 0 or 1) * FrameTime() * 5.6 * (speed) * (org.lungsfunction and 1 or 0) * ((org.alive and !ent.headexploded) and 1 or 0)
		
		local torso = ent:LookupBone("ValveBiped.Bip01_Spine2")
		--local chest = ent:LookupBone("ValveBiped.Bip01_Spine1")
		
		if torso then
			if ent:GetPos():DistToSqr(lply:GetPos()) > 450 * 450 then return end
			local sin = (math.sin(org.pulsethink) + 1) * 0.5
			local amt = 0.05 * sin * math.max(org.pulse / 70, 0.5)
			
			local size = 1 + amt
			vecTorso[1] = size
			vecTorso[2] = size
			vecTorso[3] = size
			
			ent:ManipulateBoneScale(torso, vecTorso)
			//ent:ManipulateBoneAngles(torso, Angle(0, amt, 0))

			vecTorso[1] = 0
			vecTorso[2] = amt * 2
			vecTorso[3] = 0
			
			if sin < 0.1 and org.analgesia <= 1.5 and not org.breathed and org.alive ~= false then
				org.lastbreathed = CurTime()
				org.breathed = true
				local heartbeat = org.heartbeat or 0
				local muffed
				local pitch = math.Clamp(heartbeat / 200 * 100, 100, 100) * math.Clamp((org.stamina and org.stamina[1] and (1 + (1 - org.stamina[1] / org.stamina.max) * 0.2) or 1), 1, 1.2)
				local vol = math.Remap(heartbeat, 70, 300, 0, 0.25) + (org.stamina and org.stamina[1] and 1 - org.stamina[1] / org.stamina.max or 0)

				if ent.armors then
					muffed = ent.armors["face"] == "mask2" or ent.PlayerClassName == "Combine"
				end

				if ply.PlayerClassName and muffedClasses[ply.PlayerClassName] then
					muffed = muffedClasses[ply.PlayerClassName]
				end

				local pitchadd = 0
				if ply.PlayerClassName and pitchAddClasses[ply.PlayerClassName] then
					pitchadd = pitchAddClasses[ply.PlayerClassName]
				end

				if vol > 1.5 and ply == lply then
					local amta = (vol - 1.5)
					local ang1 = Angle(amta * -0.5, 0, 0)
					local ang2 = Angle(amta * 5, 0, 0)

					--[[ViewPunch4(ang1)
					--ViewPunch(ang1)

					timer.Simple(speed, function()
						ViewPunch4(-ang1)
						--ViewPunch(-ang2)
					end)--]]

				end

				ply:EmitSound("snds_jack_hmcd_breathing/" .. (ThatPlyIsFemale(ent) and "f" or "m") .. math.random(4) .. ".wav", min(heartbeat * 1.0 / ( muffed and 2.5 or 4), 45), pitch + pitchadd + math.Rand(-2, 2), vol, CHAN_AUTO, 0, muffed and 16 or 0)
			elseif org.breathed and sin >= 0.1 then
				org.breathed = false
			end

			--ent:ManipulateBonePosition(torso, vecTorso)

			--local size = 1 - 0.02 * math.sin(org.pulsethink)
			--vecTorso[1] = size
			--vecTorso[2] = size
			--vecTorso[3] = size

			--ent:ManipulateBoneScale(chest, vecTorso)
		end
	end

	ply.pulse_breathe = ply.pulse_breathe or {}
	ent.pulse_breathe = ply.pulse_breathe
	
	hg.LerpVariables(FrameTime() * 10, organism, new_organism)
	
	local org = ent.new_organism
	if not org or org.blood == nil then org = ent.organism end
	if not org or org.blood == nil then org = ply.new_organism end
	if not org or org.blood == nil then org = ply.organism end
	org = org or {}
	local owner = ent
	
	
	if org.pulse and org.heartbeat > 30 and (org.lastpulse or 0) + (1 / math.Clamp(org.heartbeat, 1, 600)) * 60 < CurTime() then
		org.lastpulse = CurTime()
		local dist = owner:GetPos():DistToSqr(lply:GetPos())
		local carryent = lply:GetNetVar("carryent")
		local carrybone = lply:GetNetVar("carrybone")
		local cantcheck = org.CantCheckPulse
		local checkingplayer = (IsValid(carryent) and carryent.organism == ply.organism and !cantcheck and checkpulsebones[carryent:GetBoneName(carryent:TranslateBoneToPhysBone(carrybone))])
		
		if dist < 64 * 64 and checkingplayer then
			local rate = org.heartbeat or 0
			local rhythm = org.ecgState
			local criticalBeat = org.critical or org.incapacitated or org.heartstop
				or (rhythm and rhythm ~= "normal_sinus" and rhythm ~= "sinus_bradycardia" and rhythm ~= "sinus_tachycardia")
				or (org.arrhythmia or 0) >= 0.3 or (org.palpitations or 0) >= 0.6
				or rate >= 200 or rate <= 35 or (org.bloodPressure or 92) < 50
			local beatSound = criticalBeat and "health/critbeat.mp3" or "heartbeat/heartbeat_single.ogg"
			local vol = math.Clamp(hg_heartbeat_volume:GetFloat(), 0, 1)

			if ent:GetVelocity():LengthSqr() < 10 then
				sound.Play(beatSound, ply:EyePos(), 55, 60, vol)
			else
				EmitSound(beatSound, ply:EyePos(), ply:EntIndex(), CHAN_AUTO, vol, 55, nil, 60)
			end
		end
	end

	--why? because
	if org.pulse and (ent.pulse_breathe.lastbreathe or 0) < CurTime() and org.lastbreathed and org.lastbreathed + 5 < CurTime() then
		local heartbeat = org.heartbeat or 0
		ent.pulse_breathe.lastbreathe = CurTime() + (1 / math.Clamp(org.heartbeat + (org.o2[1] - 30) * 1, 1, 120)) * 90 + ( org.o2[1] < 20 and 5 or 0)
		
		if org.analgesia <= 1.5 and org.heartbeat > 1 and org.alive ~= false then
			if (ent:WaterLevel() < 3) then
				local muffed

				if ent.armors then
					muffed = ent.armors["face"] == "mask2" or ent.PlayerClassName == "Combine"
				end
				
				if (org.breathLabored or 0) >= 0.5 or org.timeValue and org.o2.curregen <= org.timeValue * 0.5 and org.o2[1] < 20 then
					ply:EmitSound("zcitysnd/real_sonar/"..(ThatPlyIsFemale(ent) and "fe" or "").."male_wheeze"..math.random(5)..".mp3", 40, nil, nil, nil, nil, 1)
				end
			else
				if org.o2[1] < 15 then
					ply:EmitSound("zcitysnd/real_sonar/"..(ThatPlyIsFemale(ent) and "fe" or "").."male_drown"..math.random(5)..".mp3", 60)
				end
			end
		end
	end

	local bloodDrawDistance = hg_blood_draw_distance:GetInt()
	local entDistSqr = ent:GetPos():DistToSqr(LocalPlayer():EyePos())

	if seen and entDistSqr <= bloodDrawDistance * bloodDrawDistance and ent:GetNW2Bool("hg_fountain", false) then
		ent.hgFountainNextParticle = ent.hgFountainNextParticle or 0
		ent.hgFountainStart = ent.hgFountainStart or CurTime()
		local fountainPulse = math.max(org.pulse or 0, 70 * (1 - (CurTime() - ent.hgFountainStart) / 8))
		if ent.hgFountainNextParticle < CurTime() and fountainPulse > 0 then
			local mul = 1 / math.max(fountainPulse / 40 * 25, 2) * 0.75
			local mul2 = math.max(fountainPulse, 1) / 15
			local forward = mul2 * 150
			ent.hgFountainNextParticle = CurTime() + math.max(mul * 0.5, 1 / math.max(hg_blood_fps:GetInt(), 1))
			
			local model = ent:GetModel()
			if ent.hgFountainBoneModel != model then
				ent.hgFountainBoneModel = model
				ent.hgFountainBone = ent:LookupBone("ValveBiped.Bip01_Neck1")
				ent.hgFountainLocalPos = ThatPlyIsFemale(ent) and Vector(4,0,0) or Vector(5,0,0)
			end
			local mat = ent.hgFountainBone and ent:GetBoneMatrix(ent.hgFountainBone)

			if mat then
				local pos, ang = LocalToWorld(ent.hgFountainLocalPos, angle_zero, mat:GetTranslation(), mat:GetAngles())
				hg.applyFountain(pos, ang, mul, mul2, forward, ent)
			end
		end
	end
	
	if hg.BloodTakenOver and hg.BloodTakenOver() then return end

	local bloodDistSqr = 1.5 * bloodDrawDistance
	bloodDistSqr = bloodDistSqr * bloodDistSqr

	if seen and (ent.hgBloodVisualReadyAt or 0) <= CurTime() and org and org.blood and org.blood > 10 and wounds and #wounds > 0 and entDistSqr <= bloodDistSqr then
		if (owner:IsPlayer() and owner:Alive()) or not owner:IsPlayer() then
			ent:SetupBones()
			for i, wound in pairs(wounds) do
				local visualRate = getWoundVisualRate(org, wound, i, false)
				if visualRate > 0.01 and (wound.visualReadyAt or 0) <= CurTime() and (wound.nextVisualBleed or 0) <= time then
					local mat, boneID = GetWoundBoneMatrix(ent, wound[4])
					if boneID then
						local bone = wound[4]
						local should = !(hg.amputatedlimbs2[bone] and org[hg.amputatedlimbs2[bone].."amputated"])

						if !should then continue end

						if not mat then continue end
						local pos, ang = GetWoundTransform(ent, wound, mat, boneID)
						if not pos then continue end

						local water = bit.band(util.PointContents(pos), CONTENTS_WATER) == CONTENTS_WATER
						if water then
							hg.addBloodPart2(pos, VectorRand(-5, 5), nil, nil, nil, nil, true, ent)
						else
							local bleeding = math.max(tonumber(wound[1]) or 0, 0.5)
							local interval = wound.vessel == "jugular" and math.Rand(0.05, 0.08) or math.Clamp(15 / bleeding * math.Rand(0.5, 1), 0.05, 12)
							if hg_supercheapblood:GetInt() == 1 then interval = math.max(interval, 0.15) end
							if not (hg.BandageAbsorbBlood and hg.BandageAbsorbBlood(ent, bone, visualRate * interval)) then
								if hg_supercheapblood:GetInt() == 1 then
									emitCheapBleeding(ent, org, pos, ang, visualRate, interval, nil, getWoundSizeK(wound, 18))
								else
									emitOrdinaryBleeding(ent, org, wound, pos, ang, visualRate, interval)
								end
							end
							wound.nextVisualBleed = time + interval
						end

						if water then wound.nextVisualBleed = time + 1.5 * math.Rand(0.78, 1.28) end
					end
				end
			end
		end
	end
	
	if seen and (ent.hgBloodVisualReadyAt or 0) <= CurTime() and org and org.blood and org.blood > 10 and arterialwounds and #arterialwounds > 0 and entDistSqr <= bloodDistSqr then
		ent:SetupBones()
		for i, wound in pairs(arterialwounds) do
			local visualRate = getWoundVisualRate(org, wound, i, true)
			local mat, boneID = GetWoundBoneMatrix(ent, wound[4])
			if visualRate > 0.01 and (wound.visualReadyAt or 0) <= CurTime() and (wound.nextVisualBleed or 0) <= time and boneID then
				if (owner:IsPlayer() and owner:Alive()) or not owner:IsPlayer() then
					if boneID then
						local bone = wound[4]

						local should = !(hg.amputatedlimbs2[bone] and org[hg.amputatedlimbs2[bone].."amputated"])

						if !should then continue end
						
						if not mat then continue end
						local pos, ang = GetWoundTransform(ent, wound, mat, boneID)
						if not pos then continue end

						local water = bit.band(util.PointContents(pos), CONTENTS_WATER) == CONTENTS_WATER
						local interval = math.Clamp(0.25 / math.Clamp(org.pulse or 70, 1, 15),
							1 / math.max(hg_blood_fps:GetInt(), 1), 0.12)
						local cheapBlood = hg_supercheapblood:GetInt() == 1
						local bore = getWoundBore(wound)
						if cheapBlood and wound.pour then
							interval = math.max(interval, Lerp(bore, 0.1, 0.16))
						elseif cheapBlood then
							interval = math.max(interval, Lerp(bore, 0, 0.1))
						end
						if not water and hg.BandageAbsorbBlood and hg.BandageAbsorbBlood(ent, bone, visualRate * interval) then
							wound.nextVisualBleed = time + interval
							continue
						end
						if cheapBlood then
							if water then
								hg.addBloodPart2(pos, VectorRand(-5, 5), nil, nil, nil, nil, true, ent)
								wound.nextVisualBleed = time + 2
							else
								emitCheapBleeding(ent, org, pos, ang, visualRate, interval, wound.pour and "pour" or "jet", bore)
								wound.nextVisualBleed = time + interval
							end
							continue
						end
						local exitWound = wound.exitWound
						local exitPos, exitAng = exitWound and hg.organism.GetWoundTransform(ent, exitWound)
						local underwater = emitArterialBleeding(ent, org, wound, i, pos, ang, mat:GetAngles(), water, visualRate * (exitPos and exitAng and 0.4 or 1), interval, exitPos and exitAng and 0.4 or 1)
						if exitPos and exitAng then
							local exitWater = bit.band(util.PointContents(exitPos), CONTENTS_WATER) == CONTENTS_WATER
							emitArterialBleeding(ent, org, wound, i, exitPos, exitAng, nil, exitWater, visualRate * 0.6, interval, 0.6)
						end
						wound.nextVisualBleed = time + (underwater and 2 or interval)
					end
				end
			end
		end
	end
end)

local grubModels = {
	["lleg"]   = Model("models/limbspartial/thighleft.mdl"),
	["rleg"]   = Model("models/limbspartial/thighright.mdl"),
	["larm"]   = Model("models/limbspartial/elbowleft.mdl"),
	["rarm"]   = Model("models/limbspartial/elbowright.mdl"),
	["lhand"]  = Model("models/limbspartial/kneeleft.mdl"),
	["rhand"]  = Model("models/limbspartial/kneeright.mdl"),
	["llegup"] = Model("models/limbspartial/kneeleft.mdl"),
	["rlegup"] = Model("models/limbspartial/kneeright.mdl"),
	["larmup"] = Model("models/limbspartial/shoulderpartial1.mdl"),
	["rarmup"] = Model("models/limbspartial/shoulderpartial2.mdl"),
	["head"]   = Model("models/limbspartial/elbowleft.mdl"),
}

local grubScale = {
	["lleg"]   = 0.8,
	["rleg"]   = 0.8,
	["larm"]   = 1.0,
	["rarm"]   = 1.2,
	["lhand"]  = 0.8,
	["rhand"]  = 0.7,
	["llegup"] = 1.2,
	["rlegup"] = 1.2,
	["larmup"] = 1,
	["rarmup"] = 1,
	["head"]   = 1.0,
}

local grubPool = {}
local vecalmostzero = Vector(0.01, 0.01, 0.01)

local modelPlacements = {
	[1] = {
		["ValveBiped.Bip01_L_Calf"] = {Vector(17.7, -0.5, -0.2), Angle(-90, 0, 0)},
		["ValveBiped.Bip01_R_Calf"] = {Vector(17.7, -0.5, -0.2), Angle(-90, 0, 0)},
		["ValveBiped.Bip01_R_Forearm"] = {Vector(12, 0.2, 1), Angle(-90, 0, -0.3)},
		["ValveBiped.Bip01_L_Forearm"] = {Vector(12, 0.2, -1), Angle(-90, 0, -0.3)},
		["ValveBiped.Bip01_R_Hand"] = {Vector(11, 0.4, 0.1), Angle(-93, 0, 0.3)},
		["ValveBiped.Bip01_L_Hand"] = {Vector(11, 0.3, -0.1), Angle(-93, 0, 0.3)},
		["ValveBiped.Bip01_L_UpperArm"] = {Vector(4.6, -8.5, 0), Angle(-90, -70, -10)},
		["ValveBiped.Bip01_R_UpperArm"] = {Vector(5.6, -8, 0), Angle(90, 120, 10)},
		["ValveBiped.Bip01_L_Thigh"] = {Vector(0.8, -9, -1), Angle(0, 10, -90)},
		["ValveBiped.Bip01_R_Thigh"] = {Vector(-5, -8, -3), Angle(0, -10, -90)},
	},
	[0] = {
		["ValveBiped.Bip01_L_Calf"] = {Vector(20, -0.5, 0.6), Angle(-90, 0, 0)},
		["ValveBiped.Bip01_R_Calf"] = {Vector(20, -0.5, 0.6), Angle(-90, 0, 0)},
		["ValveBiped.Bip01_R_Forearm"] = {Vector(13, -0.2, 1), Angle(-90, 0, -0.3)},
		["ValveBiped.Bip01_L_Forearm"] = {Vector(13, -0.2, -1), Angle(-90, 0, -0.3)},
		["ValveBiped.Bip01_R_Hand"] = {Vector(13.3, 0, 0.5), Angle(-93, 0, 0.3)},
		["ValveBiped.Bip01_L_Hand"] = {Vector(13.3, 0, -0.6), Angle(-93, 0, 0.3)},
		["ValveBiped.Bip01_L_UpperArm"] = {Vector(4.6, -6, 1), Angle(-90, -70, -10)},
		["ValveBiped.Bip01_R_UpperArm"] = {Vector(5.3, -6, -1), Angle(90, 120, 10)},
		["ValveBiped.Bip01_L_Thigh"] = {Vector(2, -9, -1), Angle(0, 10, -90)},
		["ValveBiped.Bip01_R_Thigh"] = {Vector(-5, -9, -1), Angle(0, -10, -90)},
	}
}

local limbs = {
	["lleg"] = "ValveBiped.Bip01_L_Calf",
	["rleg"] = "ValveBiped.Bip01_R_Calf",
	["larm"] = "ValveBiped.Bip01_L_Forearm",
	["rarm"] = "ValveBiped.Bip01_R_Forearm",
	["lhand"] = "ValveBiped.Bip01_L_Hand",
	["rhand"] = "ValveBiped.Bip01_R_Hand",
	["llegup"] = "ValveBiped.Bip01_L_Thigh",
	["rlegup"] = "ValveBiped.Bip01_R_Thigh",
	["larmup"] = "ValveBiped.Bip01_L_UpperArm",
	["rarmup"] = "ValveBiped.Bip01_R_UpperArm",
	["head"] = "ValveBiped.Bip01_Head1"
}

function hg.amputatedbone(ent, bone)
	if ent.organism and hg.amputatedlimbs2[bone] then
		if ent.organism[hg.amputatedlimbs2[bone].."amputated"] then
			return true
		end
	end
end

hg.amputatedlimbs = limbs

hg.amputatedlimbs2 = {}
for k, v in pairs(limbs) do
	hg.amputatedlimbs2[v] = k
end

local vecFull = Vector(1, 1, 1)

local limbParent = {
	["lleg"] = "llegup",
	["rleg"] = "rlegup",
	["larm"] = "larmup",
	["rarm"] = "rarmup",
	["lhand"] = "larm",
	["rhand"] = "rarm",
}

function hg.GoreCalc(ent, ply)
	if ent:GetNWBool("hgTorsoLower", false) then return end
	local torsoSevered = ent:GetNWBool("hgTorsoSevered", false)
	local org = ent.new_organism or ent.organism
	if !org and !torsoSevered then return end

	for bone, nam in pairs(limbs) do
		if torsoSevered and (bone == "lleg" or bone == "rleg" or bone == "llegup" or bone == "rlegup") then
			local bon = ent:LookupBone(nam)
			if bon and bon >= 0 then ent:ManipulateBoneScale(bon, vecalmostzero) end
			continue
		end
		if !org then continue end

		local amputated = org[bone.."amputated"] or (bone == "head" and ent.headexploded)
		if !amputated then
			local bon = ent:LookupBone(nam)
			if not bon or bon < 0 then continue end

			if !ent:GetManipulateBoneScale(bon):IsEqualTol(vecFull, 0.01) then
				ent:ManipulateBoneScale(bon, vecFull)
			end

			continue
		end
		
		local bon = ent:LookupBone(nam)
		if not bon or bon < 0 then continue end
		local mat = ent:GetBoneMatrix(bon)
		local parentBon = ent:GetBoneParent(bon)
		if not parentBon or parentBon < 0 then continue end
		local mat2 = ent:GetBoneMatrix(parentBon)
		if not mat or not mat2 then continue end
		mat:SetScale(vecalmostzero)
		mat:SetTranslation(mat2:GetTranslation())
		
		hg.bone_apply_matrix(ent, bon, mat)
		
		if IsValid(ply.OldFakeRagdoll) then
			hg.bone_apply_matrix(ply, bon, mat)
		end

		local parent = limbParent[bone]
		if parent and org[parent.."amputated"] then continue end

		local fem = ThatPlyIsFemale(ent) and 1 or 0
		
		if !modelPlacements[fem][nam] then continue end

		local pos, ang = LocalToWorld(modelPlacements[fem][nam][1], modelPlacements[fem][nam][2], mat2:GetTranslation(), mat2:GetAngles())
		
		local mdlPath = grubModels[bone] or grubModels["larm"]
		
		if !IsValid(grubPool[bone]) then
			grubPool[bone] = ClientsideModel(mdlPath)
			grubPool[bone]:SetNoDraw(true)
			grubPool[bone]:SetModelScale(grubScale[bone] or 1.0)
		end
		
		local stub = grubPool[bone]
		stub:SetRenderOrigin(pos)
		stub:SetRenderAngles(ang)
		stub:SetupBones()
		stub:DrawModel()
	end
end

local prank = {}
local time_troll = 100

local DontCallMe = false
hook.Add("HG.InputMouseApply","zzzzzzzzzzzzbrain_death",function(tbl)
	 

	if lply:Alive() and lply.organism and (lply.organism.brain or 0) > 0.1 then
		if #prank < time_troll then table.insert(prank,1,{tbl.x,tbl.y}) end
		if #prank >= time_troll then table.remove(prank,#prank) end
		
		local amt = lply.organism.brain / 0.3

		local xa = Lerp(1 * amt,tbl.x,prank[#prank][1])// + math.sin(CurTime() / 5) * amt * 10
		local ya = Lerp(1 * amt,tbl.y,prank[#prank][2])// + math.cos(CurTime() / 5) * math.sin(CurTime() / 2) * amt * 10

		tbl.angle.pitch = math.Clamp(tbl.angle.pitch + tbl.y / 100 + ya / 100, -89, 89)
		tbl.angle.yaw = tbl.angle.yaw - tbl.x / 100 - xa / 100
		tbl.override_angle = true
	end

	--[[local actwep = LocalPlayer():GetActiveWeapon()
	if not actwep or not actwep.GetTrace then return end
	local hitpos,pos,ang = actwep:GetTrace()

	local ply = hg.GetCurrentCharacter(Entity(2))
	local dist = ply:EyePos():Distance(LocalPlayer():EyePos())
	ply:SetupBones()
	scr = ply:GetBoneMatrix(ply:LookupBone("ValveBiped.Bip01_Head1")):GetTranslation():ToScreen()

	angle.pitch = math.Clamp(angle.pitch + (scr.y - (pos+ang:Forward() * dist):ToScreen().y) / 50, -89, 89)
	angle.yaw = angle.yaw - (scr.x - (pos+ang:Forward() * dist):ToScreen().x) / 50
	cmd:SetViewAngles(angle)

	return true--]]
end)

local EXHAUSTED_SOUND = "exhaustedloop.ogg"

local exhaustedSoundPatch

local function StopExhaustedSound()
	if exhaustedSoundPatch then
		exhaustedSoundPatch:Stop()
		exhaustedSoundPatch = nil
	end
end

hook.Add("Think", "hg_exhausted_sound", function()
	if not IsValid(lply) or not lply:Alive() or not lply.organism or not lply.organism.stamina then
		StopExhaustedSound()
		return
	end

	local stamina = lply.organism.stamina[1] or 0

	if stamina >= EXHAUSTED_THRESHOLD then
		StopExhaustedSound()
		return
	end

	local vol = math.Clamp((EXHAUSTED_THRESHOLD - stamina) / EXHAUSTED_THRESHOLD, 0, 1)

	if not exhaustedSoundPatch then
		exhaustedSoundPatch = CreateSound(lply, EXHAUSTED_SOUND)
		if not exhaustedSoundPatch then return end
		exhaustedSoundPatch:Play()
	end

	exhaustedSoundPatch:ChangeVolume(vol, 0.25)
end)

hook.Add("LocalPlayerDeath", "hg_exhausted_sound_death", StopExhaustedSound)
hook.Add("ShutDown", "hg_exhausted_sound_shutdown", StopExhaustedSound)

net.Receive("headtrauma_concussion_update", function()
	local severity = net.ReadFloat()
	local concussionLevel = net.ReadFloat()
	local freshImpact = net.ReadFloat()
	if not lply or not lply:Alive() then return end

	if freshImpact > 0 and not (lply.organism and lply.organism.otrub) then
		if hg.PlayHeadImpactSound then hg.PlayHeadImpactSound(math.Clamp(freshImpact / 2, 0.2, 1)) end
		if freshImpact >= 1.5 and hg.PlayConcussionSound then hg.PlayConcussionSound(1) end
	end

	local flashAlpha = math.Clamp(severity * 32, 18, 180)
	if flashAlpha > 1 then
		lply:ScreenFade(SCREENFADE.IN, Color(235, 210, 210, flashAlpha), 0.2, 0.28)
	end

	if severity > 0.4 then
		local punch = math.Clamp(severity * 3.5, 1, 22)
		lply:ViewPunch(AngleRand(-punch, punch))
		lply:ViewPunch(Angle(math.Rand(-1, 1) * punch * 0.4, math.Rand(-1, 1) * punch * 0.4, math.Rand(-1, 1) * punch * 0.5))
	end

	if severity > 1.2 then
		local shake = math.Clamp(severity * 2, 2, 16)
		util.ScreenShake(lply:EyePos(), shake, 6, 0.4, 120)
	end
end)
