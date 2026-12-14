if not CLIENT then return end

local CLICK_SOUND         = "player/dfujiclick.wav"
local STAGE_1_DURATION    = 0
local STAGE_1_MIN_DIST    = 60
local STAGE_1_MAX_DIST    = 120
local STAGE_1_MIN_HEIGHT  = -20
local STAGE_1_MAX_HEIGHT  = 0
local STAGE_1_LOOK_HEIGHT = 15
local BLACK_FADE_DURATION = 7
local BLACK_FADE_OUT_DURATION = 2
local REALISH_BLACK_FADE_DURATION = 0.35
local REALISH_BLACK_FADE_OUT_DURATION = 0.45
local DEATH_TEXT_FADE_IN  = 1
local OPTIONS_FADE_IN     = 1.0
local TRANSITION_DURATION = 0.6
local DOUBLE_CLICK_WINDOW = 0.5

local DEATH_MESSAGES = {
    { title = "Deceased.", desc = "You are no longer a witness to the world." },
    { title = "No Response.", desc = "Your body remains. You do not." },
    { title = "Gone.", desc = "The world continues without your testimony." },
    { title = "Expired.", desc = "All signs of breath has left you." },
    { title = "Terminated.", desc = "Your perspective has been permanently interrupted." },
    { title = "Silenced.", desc = "Nothing answers from inside the body." },
    { title = "Deathed.", desc = "lol ez ez gg ez no re nub ez" },
    { title = "Scammed.", desc = "redeem code bet for a prize" },
    { title = "i cant say this", desc = "or else steam will take the mod down" },
    { title = "ez", desc = "noob" },
    { title = "FUCK", desc = "FUCK THIS SHITTY GAME NOT FAIR GRR NIG" },
    { title = "back to the lobby", desc = "wait i didnt see what happened" },
    { title = "john is better than you", desc = "you fucking noob" },
    { title = "yo who said that", desc = "i didnt even say anything" },
}

local SILENT_DEATH_MESSAGES = {
    "gg ez",
    "You are dead.",
    "lmao",
    "you make me sick sick sick (get it)",
    "You didn't make it.",
    "Everything went quiet.",
    "You never woke up.",
    "it's wraps",
    "The end.",
    "This is how you died.",
    "That's all folks!",
    "nice one",
    "you died lol",
    "how did you die",
    "you suck ngl",
    "end of the line pal",
    "all begginings come to an end",
    "its just a part of life",
    "have you tried turning it on and off",
    "sometimes it does not go your way",
    "your story ends here",
    "and then it all went dark",
    "you've yeed your last haw",
    "yea u died gg ez",
    "wait I didnt see that",
    "that could have gone better",
    "uh oh! bad decision mark!",
    "i have a gift for you",
    "it's throwing a party, cesar",
    "yo bro put on that losercore",
    "you are alone now",
    "no one came for you",
    "was it worth it",
    "easy way out",
    "its all black?",
    "there is nothing left",
    "cup of tea?",
    "2 people die a second. you were one of them.",
    "they took the light away from you.",
    "i forgot to put a message here",
    "Your story ends here.",
    "Sometimes it does not go your way.",
    "if huy then show this message",
    "did you just try blocking that",
    "good chirp bro",
    "uhh... you died",
    "kek",
    "ayo diddy sus",
    "siri put on that harvey phonk",
    "how did you die",
    "umm uhh ugg..h idamn nigg,g,,fdma",
    "you kinda suck",
    "huytown: guppy slaughter",
    "and then i walk in",
    "mogged",
    "ah poo",
    "wait get it cuz dead doys dont tan",
    "english or spanishg..gf.. he.hfd.",
    "nooo - willie",
    "youre the reason why... uhh... nvm",
    "oy vey",
}

local SILENT_BLACK_DURATION = 5
local SILENT_FADE_OUT_DURATION = 1.5
local SILENT_TEXT_DELAY = 1
local SILENT_TEXT_FADE_IN = 1.5

local DEATH_SOUNDS = {
    [0] = "niceone.ogg",
}

local DEATH_COLORS = {
    Color(255, 0, 0),
    Color(255, 70, 0),
    Color(255, 170, 0),
    Color(185, 220, 0),
    Color(0, 210, 90),
    Color(0, 190, 190),
    Color(0, 115, 255),
    Color(95, 65, 255),
    Color(175, 45, 255),
    Color(255, 35, 160), --pight tussy
}


local cfg_spectator     = true
local cfg_compat        = false
local cfg_options_delay = 4
local cfg_can_respawn   = false

net.Receive("DeathEffect_Config", function()
	cfg_spectator     = net.ReadBool()
	cfg_compat        = net.ReadBool()
	cfg_options_delay = net.ReadFloat()
	cfg_can_respawn   = net.ReadBool()
end)


CreateClientConVar(
    "deatheffect_cam_max_dist", "150",
    true, false,
    "maximum camera follow distance in stage 2",
    40, 2000
)
CreateClientConVar(
    "deatheffect_cam_min_dist", "60",
    true, false,
    "minimum camera follow distance in stage 2",
    0, 2000
)
CreateClientConVar(
    "deatheffect_alt_sound", "0",
    true, false,
    "use the quieter death sound",
    0, 1
)

local cv_cam_max_dist = GetConVar("deatheffect_cam_max_dist")
local cv_cam_min_dist = GetConVar("deatheffect_cam_min_dist")
local cv_alt_sound    = GetConVar("deatheffect_alt_sound")

local cv_enabled = CreateClientConVar("deatheffect_enabled", "1", true, true, "Toggle the cinematic death screen", 0, 1)

surface.CreateFont("DeathEffect_Key", { font = "Roboto", size = 52, weight = 700 })
surface.CreateFont("DeathEffect_Label", { font = "Roboto", size = 22, weight = 400 })
surface.CreateFont("DeathEffect_Hint", { font = "Roboto", size = 17, weight = 300 })

local hg_font = ConVarExists("hg_font") and GetConVar("hg_font") or nil
surface.CreateFont("DeathEffect_HG", { font = (hg_font and hg_font:GetString() ~= "" and hg_font:GetString()) or "Lora", size = 52, weight = 400, antialias = true })
surface.CreateFont("DeathEffect_HG_Large", { font = (hg_font and hg_font:GetString() ~= "" and hg_font:GetString()) or "Lora", size = 120, weight = 400, antialias = true })
surface.CreateFont("DeathEffect_HG_Desc", { font = (hg_font and hg_font:GetString() ~= "" and hg_font:GetString()) or "Lora", size = 28, weight = 400, antialias = true })


local function LookupKey(binding)
    local key = input.LookupBinding("+" .. binding) or input.LookupBinding(binding)
    if not key or key == "" then return KEY_UNKNOWN, "?" end
    return input.GetKeyCode(key), string.upper(key)
end

local reloadKeyCode, reloadKeyName = LookupKey("reload")
local jumpKeyCode,   jumpKeyName   = LookupKey("jump")
local crouchKeyCode, crouchKeyName = LookupKey("duck")
local sprintKeyCode, sprintKeyName = LookupKey("speed")

local function SafeKeyDown(code)
    if not code or code == KEY_UNKNOWN then return false end
    return input.IsButtonDown(code)
end

local m_pitch = GetConVar("m_pitch")
local m_yaw   = GetConVar("m_yaw")

local CDeath = {}

CDeath.hasSpawned    = false
CDeath.isDead        = false
CDeath.stage2Started = false
CDeath.deathTime     = 0
CDeath.stage2Time    = 0
CDeath.autoCompatTriggered = false
CDeath.deathCamPos   = Vector(0, 0, 0)
CDeath.deathCamAng   = Angle(0, 0, 0)
CDeath.deathPos      = Vector(0, 0, 0)
CDeath.ragdollEnt    = nil
CDeath.deathMessage  = DEATH_MESSAGES[1]
CDeath.deathColor    = DEATH_COLORS[1]

local matWhite      = Material("models/debug/debugwhite")

CDeath.deathSoundChannels = {}
CDeath.keepSoundAlive    = false
CDeath.deathSoundGeneration = 0

CDeath.inTransition        = false
CDeath.transitionStartTime = 0
CDeath.transitionCallback  = nil
CDeath.transitionFired     = false

CDeath.prevReloadDown = false
CDeath.prevJumpDown   = false
CDeath.prevSkipDown   = false

CDeath.compatActive     = false
CDeath.compatActiveTime = 0
CDeath.compatTriggered  = false

CDeath.inSpectator         = false
CDeath.freecamPos          = Vector(0, 0, 0)
CDeath.freecamAng          = Angle(0, 0, 0)
CDeath.lastReloadPressTime = 0
CDeath.prevSpecReloadDown  = false
CDeath.nextCamSync         = 0
CDeath.nextSoundfade       = 0
CDeath.nextRagdollSearch   = 0
CDeath.disabledUnblocked   = false
CDeath.silent              = false
CDeath.silentUnmuted       = false
CDeath.silentMessage       = SILENT_DEATH_MESSAGES[1]
CDeath.incapTimerDeath     = false
CDeath.incapDeadline       = nil

local function SilentDeathEnabled()
    local cv = GetConVar("hg_silentdeath")
    return cv and cv:GetBool() or false
end

local function IncapTimerExpiring(ply)
    local org = ply.new_organism or ply.organism
    local deathStateEnd = org and org.incapacitated and tonumber(org.deathStateEnd)
    if deathStateEnd and deathStateEnd > 0 then
        CDeath.incapDeadline = deathStateEnd
    elseif ply:Alive() then
        CDeath.incapDeadline = nil
    end
    local deadline = CDeath.incapDeadline
    return deadline ~= nil and deadline - CurTime() <= 2
end

local function RealishDeathEffect()
    return zb and zb.CROUND == "realish"
end

local function DeathFadeDurations()
    if CDeath.silent then return SILENT_BLACK_DURATION, SILENT_FADE_OUT_DURATION end
    if RealishDeathEffect() then return REALISH_BLACK_FADE_DURATION, REALISH_BLACK_FADE_OUT_DURATION end
    return BLACK_FADE_DURATION, BLACK_FADE_OUT_DURATION
end


local zcity_RenderScene = nil
local zcity_CalcView = nil

local function TakeAuthority()
    local hooks = hook.GetTable()
    if hooks["RenderScene"] and hooks["RenderScene"]["jopa"] then
        zcity_RenderScene = hooks["RenderScene"]["jopa"]
        hook.Remove("RenderScene", "jopa")
    end
    if hooks["CalcView"] and hooks["CalcView"]["homigrad-view"] then
        zcity_CalcView = hooks["CalcView"]["homigrad-view"]
        hook.Remove("CalcView", "homigrad-view")
    end
end

local function ReleaseAuthority()
    local hooks = hook.GetTable()
    if zcity_RenderScene and not (hooks.RenderScene and hooks.RenderScene.jopa) then
        hook.Add("RenderScene", "jopa", zcity_RenderScene)
    end
    if zcity_CalcView and not (hooks.CalcView and hooks.CalcView["homigrad-view"]) then
        hook.Add("CalcView", "homigrad-view", zcity_CalcView)
    end
    zcity_RenderScene = nil
    zcity_CalcView = nil
end

local function DeathEffectRoundActive()
    if zb and zb.ROUND_STATE ~= nil then
        return zb.ROUND_STATE == 1
    end

    return true
end

local function PlayClick()
    local generation = CDeath.deathSoundGeneration
    sound.PlayFile("sound/" .. CLICK_SOUND, "noplay", function(ch)
        if not IsValid(ch) then return end
        if generation ~= CDeath.deathSoundGeneration then
            ch:Stop()
            return
        end
        ch:Play()
    end)
end

local function DoRespawn()
    net.Start("DeathEffect_Respawn")
    net.SendToServer()
end

local function StopDeathSounds()
    CDeath.deathSoundGeneration = CDeath.deathSoundGeneration + 1
    for _, station in ipairs(CDeath.deathSoundChannels) do
        if IsValid(station) then
            station:Stop()
        end
    end
    CDeath.deathSoundChannels = {}
    CDeath.keepSoundAlive = false
end

local function PlayDeathSound(deathSound, generation)
    local soundPath = "sound/" .. deathSound

    sound.PlayFile(soundPath, "noplay", function(station)
        if not IsValid(station) then
            if generation == CDeath.deathSoundGeneration and CDeath.isDead then
                surface.PlaySound(deathSound)
                CDeath.keepSoundAlive = false
            end
            return
        end

        if generation ~= CDeath.deathSoundGeneration or not CDeath.isDead then
            station:Stop()
            return
        end

        CDeath.deathSoundChannels[#CDeath.deathSoundChannels + 1] = station
        station:SetVolume(0.8)
        station:Play()

        timer.Simple(6, function()
            if not IsValid(station) then return end
            if generation ~= CDeath.deathSoundGeneration or not CDeath.isDead then return end

            local fadeDuration = 2
            local startTime = CurTime()
            local timerName = "CDeathFade_" .. tostring(station)

            timer.Create(timerName, 0.05, 0, function()
                if not IsValid(station) then
                    timer.Remove(timerName)
                    return
                end

                local frac = (CurTime() - startTime) / fadeDuration
                if frac >= 1 then
                    station:SetVolume(0)
                    station:Stop()
                    timer.Remove(timerName)
                    return
                end

                station:SetVolume(0.8 * (1 - frac))
            end)
        end)
    end)
end

local function RestoreRagdoll()
    if IsValid(CDeath.ragdollEnt) then
        CDeath.ragdollEnt:SetNoDraw(false)
        local headBone = CDeath.ragdollEnt:LookupBone("ValveBiped.Bip01_Head1")
        if headBone then
            CDeath.ragdollEnt:ManipulateBoneScale(headBone, Vector(1, 1, 1))
        end
    end
end

local function GetRagdollHeadPos(ent)
    if not IsValid(ent) then return CDeath.deathPos + Vector(0, 0, STAGE_1_LOOK_HEIGHT) end

    local headBone = ent:LookupBone("ValveBiped.Bip01_Head1")
    if headBone then
        local matrix = ent:GetBoneMatrix(headBone)
        if matrix then
            return matrix:GetTranslation()
        end
    end

    return ent:GetPos() + Vector(0, 0, 45)
end

local function MakeRagdollHeadVisible(ent)
    if not IsValid(ent) then return end

    local headBone = ent:LookupBone("ValveBiped.Bip01_Head1")
    if headBone then
        ent:ManipulateBoneScale(headBone, Vector(1, 1, 1))
    end
end

local FACE_DEATH_DURATION = 1.5
local FACE_DEATH_DISTANCE = 22

local function FaceCameraPose(ent, distance, fallbackForward)
    local headPos = GetRagdollHeadPos(ent)
    local eyes = IsValid(ent) and ent:GetAttachment(ent:LookupAttachment("eyes"))
    local forward = eyes and eyes.Ang:Forward() or fallbackForward

    local trace = { start = headPos, endpos = headPos + forward * distance, mask = MASK_SOLID_BRUSHONLY }
    local tr = util.TraceLine(trace)
    if tr.Fraction < 0.5 then
        trace.endpos = headPos + (forward + Vector(0, 0, 1.5)):GetNormalized() * distance
        tr = util.TraceLine(trace)
    end

    local origin = tr.HitPos + tr.HitNormal * 2
    return origin, (headPos - origin):Angle()
end

local function FindDeathRagdoll(ply)
    if not IsValid(ply) then return nil end

    if IsValid(ply.FakeRagdoll) then
        return ply.FakeRagdoll
    end

    local nwRagdoll = ply.GetNWEntity and ply:GetNWEntity("RagdollDeath") or nil
    if IsValid(nwRagdoll) then
        return nwRagdoll
    end

    local deathRagdoll = ply:GetRagdollEntity()
    if IsValid(deathRagdoll) then
        return deathRagdoll
    end

    local bestRagdoll = nil
    local bestDist = math.huge
    for _, ent in ipairs(ents.FindByClass("prop_ragdoll")) do
        if ent:GetModel() == ply:GetModel() then
            local dist = ent:GetPos():DistToSqr(CDeath.deathPos)
            if dist < 100000 and dist < bestDist then
                bestRagdoll = ent
                bestDist = dist
            end
        end
    end

    return bestRagdoll
end

local function SkipDeathScene()
    local ply = LocalPlayer()
    if not IsValid(ply) then return end

    CDeath.isDead = false
    CDeath.hasSpawned = false
    CDeath.stage2Started = false
    CDeath.inTransition = false
    CDeath.inSpectator = false
    CDeath.autoCompatTriggered = false
    CDeath.compatActive = false
    CDeath.compatTriggered = false
    RestoreRagdoll()
    CDeath.ragdollEnt = nil
    ply:SetDSP(0)
    ply:ConCommand("soundfade 0 1")
    StopDeathSounds()
    ReleaseAuthority()
    net.Start("DeathEffect_CompatUnblock")
    net.SendToServer()
end

local function EnterSpectator()
    CDeath.inSpectator  = true
    CDeath.freecamPos   = Vector(CDeath.deathCamPos.x, CDeath.deathCamPos.y, CDeath.deathCamPos.z)
    CDeath.freecamAng   = Angle(CDeath.deathCamAng.pitch, CDeath.deathCamAng.yaw, CDeath.deathCamAng.roll)
    CDeath.nextCamSync  = 0
    CDeath.inTransition = false
    LocalPlayer():SetDSP(0)
    LocalPlayer():ConCommand("soundfade 0 1")
    net.Start("DeathEffect_EnterSpectator")
    net.SendToServer()
end

local function ActivateCompatMode()
    CDeath.compatActive     = true
    CDeath.compatActiveTime = CurTime()
    CDeath.inTransition     = false
    LocalPlayer():SetDSP(0)
    LocalPlayer():ConCommand("soundfade 0 1")
    ReleaseAuthority()
    net.Start("DeathEffect_CompatUnblock")
    net.SendToServer()
end

local function BeginTransition(callback)
    CDeath.inTransition        = true
    CDeath.transitionStartTime = CurTime()
    CDeath.transitionCallback  = callback
    CDeath.transitionFired     = false
    PlayClick()
end

local function CinematicDeathTracker()
    local ply = LocalPlayer()
    if not IsValid(ply) then return end

    if not cv_enabled:GetBool() then
        if not ply:Alive() then
            if not CDeath.disabledUnblocked then
                CDeath.disabledUnblocked = true
                net.Start("DeathEffect_CompatUnblock")
                net.SendToServer()
            end
        else
            CDeath.disabledUnblocked = false
        end

        if CDeath.isDead or CDeath.inTransition or CDeath.inSpectator or CDeath.compatActive then
            CDeath.isDead           = false
            CDeath.stage2Started    = false
            CDeath.inTransition     = false
            CDeath.inSpectator      = false
            CDeath.autoCompatTriggered = false
            CDeath.compatActive     = false
            CDeath.keepSoundAlive   = false
            RestoreRagdoll()
            CDeath.ragdollEnt = nil
            ply:SetDSP(0)
            ply:ConCommand("soundfade 0 1")
            StopDeathSounds()
            ReleaseAuthority()
        end
        CDeath.hasSpawned = ply:Alive()
        CDeath.prevSkipDown = false
        return
    end

    CDeath.disabledUnblocked = false

    if not DeathEffectRoundActive() then
        CDeath.hasSpawned = ply:Alive()

        if CDeath.isDead then
            CDeath.isDead = false
            CDeath.stage2Started = false
            CDeath.keepSoundAlive = false
            CDeath.inTransition = false
            CDeath.inSpectator = false
            CDeath.autoCompatTriggered = false
            CDeath.compatActive = false
            ReleaseAuthority()

            RestoreRagdoll()
            CDeath.ragdollEnt = nil

			ply:SetDSP(0)
			ply:ConCommand("soundfade 0 1")
			StopDeathSounds()
			net.Start("DeathEffect_CompatUnblock")
			net.SendToServer()
        end

        return
    end

	local skipDown = input.IsButtonDown(KEY_BACKSPACE) or SafeKeyDown(jumpKeyCode)
    if CDeath.isDead and skipDown and not CDeath.prevSkipDown then
        SkipDeathScene()
		CDeath.prevSkipDown = true
        return
    end
    CDeath.prevSkipDown = skipDown

    if ply:Alive() and not CDeath.hasSpawned then
        CDeath.hasSpawned = true
    end

    local incapExpiring = IncapTimerExpiring(ply)
    if ply:Alive() then
        CDeath.incapTimerDeath = incapExpiring
    end

	if hg and hg.SimpleHealth and hg.SimpleHealth.HoldsDeathScreen() then return end

	if not ply:Alive() and not CDeath.isDead and CDeath.hasSpawned then
		CDeath.isDead           = true
		if not RealishDeathEffect() then TakeAuthority() end
        CDeath.stage2Started    = false
        CDeath.keepSoundAlive   = true
        CDeath.inTransition     = false
        CDeath.inSpectator      = false
        CDeath.autoCompatTriggered = false
        CDeath.compatActive     = false
        CDeath.compatActiveTime = 0
        CDeath.compatTriggered  = false
        local faceIntro = hg.ThirdPersonActive and hg.ThirdPersonActive() and not RealishDeathEffect()
        CDeath.deathTime        = CurTime() + (faceIntro and FACE_DEATH_DURATION or 0)
        CDeath.faceForward      = ply:EyeAngles():Forward()
        CDeath.nextRagdollSearch = 0
        CDeath.ragdollEnt       = ply:GetRagdollEntity()
        CDeath.prevReloadDown   = false
        CDeath.prevJumpDown     = false
        CDeath.prevSkipDown     = input.IsButtonDown(KEY_BACKSPACE) or SafeKeyDown(jumpKeyCode)
        CDeath.prevSpecReloadDown = false
        CDeath.deathMessage     = DEATH_MESSAGES[math.random(#DEATH_MESSAGES)]
        CDeath.deathColor       = DEATH_COLORS[math.random(#DEATH_COLORS)]
        CDeath.incapTimerDeath  = CDeath.incapTimerDeath or incapExpiring
        CDeath.silent           = SilentDeathEnabled()
        CDeath.silentUnmuted    = false
        if CDeath.silent and not faceIntro then ply:ConCommand("soundfade 100 99999") end
        CDeath.silentMessage    = SILENT_DEATH_MESSAGES[math.random(#SILENT_DEATH_MESSAGES)]
        MakeRagdollHeadVisible(CDeath.ragdollEnt)

        local plyPos = ply:GetPos()
        CDeath.deathPos     = plyPos

        local randYaw  = math.random(0, 360)
        local randDist = math.random(STAGE_1_MIN_DIST, STAGE_1_MAX_DIST)
        local offset   = Vector(
            math.cos(math.rad(randYaw)) * randDist,
            math.sin(math.rad(randYaw)) * randDist,
            math.random(STAGE_1_MIN_HEIGHT, STAGE_1_MAX_HEIGHT)
        )

        local traceStart = plyPos + Vector(0, 0, 40)

        local tr = util.TraceLine({
            start  = traceStart,
            endpos = traceStart + offset,
            mask   = MASK_SOLID_BRUSHONLY
        })

        CDeath.deathCamPos = tr.HitPos + tr.HitNormal * 5
        CDeath.deathCamAng = (plyPos + Vector(0, 0, STAGE_1_LOOK_HEIGHT) - CDeath.deathCamPos):Angle()

        StopDeathSounds()
CDeath.keepSoundAlive = true
local soundGeneration = CDeath.deathSoundGeneration

if CDeath.incapTimerDeath and not CDeath.silent then
    for _, deathSound in pairs(DEATH_SOUNDS) do
        PlayDeathSound(deathSound, soundGeneration)
    end
else
    CDeath.keepSoundAlive = false
end

    elseif ply:Alive() and CDeath.isDead then
        CDeath.isDead         = false
        CDeath.stage2Started  = false
        CDeath.keepSoundAlive = false
        CDeath.inTransition   = false
        CDeath.inSpectator    = false
        CDeath.autoCompatTriggered = false
        CDeath.compatActive   = false
        ReleaseAuthority()

        RestoreRagdoll()
		CDeath.ragdollEnt = nil

        ply:SetDSP(0)
        ply:ConCommand("soundfade 0 1")
        StopDeathSounds()
    end

	if CDeath.isDead and not CDeath.stage2Started then
        if (CurTime() - CDeath.deathTime) >= STAGE_1_DURATION then
            CDeath.stage2Started = true
            CDeath.stage2Time    = CurTime()
			if not RealishDeathEffect() and not CDeath.silent then
				LocalPlayer():SetDSP(17)
				LocalPlayer():ConCommand("soundfade 100 99999")
			end
		end
	end

	-- bypass loop
	if CDeath.isDead and not CDeath.compatActive and not RealishDeathEffect() then
        ply:SetViewPunchAngles(Angle(0,0,0))
        ply:ScreenFade(SCREENFADE.IN, Color(0,0,0,0), 0.1, 0)

		if CDeath.stage2Started and not CDeath.inSpectator and not CDeath.silent then
			ply:SetDSP(17)
			-- keep re-applying the sound muting so it can't be bypassed
			if CurTime() >= CDeath.nextSoundfade then
				CDeath.nextSoundfade = CurTime() + 0.5
                ply:ConCommand("soundfade 100 99999")
            end
        end
    end

    if CDeath.isDead and CDeath.silent and not CDeath.compatActive and not CDeath.silentUnmuted then
        if CurTime() - CDeath.deathTime < SILENT_BLACK_DURATION then
            if CurTime() >= CDeath.deathTime and CurTime() >= CDeath.nextSoundfade then
                CDeath.nextSoundfade = CurTime() + 0.5
                ply:ConCommand("soundfade 100 99999")
            end
        else
            CDeath.silentUnmuted = true
            ply:ConCommand("soundfade 0 " .. SILENT_FADE_OUT_DURATION)
        end
    end

    if CDeath.isDead and CDeath.keepSoundAlive then
        local t = math.max(CurTime() - CDeath.deathTime, 0)
        local anyPlaying = false
        for _, station in ipairs(CDeath.deathSoundChannels) do
            if IsValid(station) and t < station:GetLength() then
                anyPlaying = true
                if station:GetState() ~= 1 then
                    station:Play()
                    station:SetTime(t, false)
                end
            end
        end
        if #CDeath.deathSoundChannels > 0 and not anyPlaying then
            CDeath.keepSoundAlive = false
        end
    end

    if CDeath.isDead and not IsValid(CDeath.ragdollEnt) and CurTime() >= (CDeath.nextRagdollSearch or 0) then
        CDeath.nextRagdollSearch = CurTime() + 0.2
        CDeath.ragdollEnt = FindDeathRagdoll(ply)
        MakeRagdollHeadVisible(CDeath.ragdollEnt)
    end

    if CDeath.inTransition and not CDeath.transitionFired then
        if (CurTime() - CDeath.transitionStartTime) >= TRANSITION_DURATION then
            CDeath.transitionFired = true
            PlayClick()
            if CDeath.transitionCallback then
                CDeath.transitionCallback()
                CDeath.transitionCallback = nil
            end
        end
    end

	if CDeath.isDead and CDeath.stage2Started and not CDeath.autoCompatTriggered then
		local fadeDuration, fadeOutDuration = DeathFadeDurations()
		if (CurTime() - CDeath.stage2Time) >= (fadeDuration + fadeOutDuration) then
			CDeath.autoCompatTriggered = true
            ActivateCompatMode()
        end
    end

	if CDeath.inSpectator and not CDeath.inTransition then
        local reloadDown = SafeKeyDown(reloadKeyCode)

        if reloadDown and not CDeath.prevSpecReloadDown and cfg_can_respawn then
            local now = CurTime()
            if (now - CDeath.lastReloadPressTime) <= DOUBLE_CLICK_WINDOW then
                BeginTransition(DoRespawn)
            else
                CDeath.lastReloadPressTime = now
            end
        end

        CDeath.prevSpecReloadDown = reloadDown

        local timeNow = CurTime()
        if timeNow >= CDeath.nextCamSync then
            CDeath.nextCamSync = timeNow + 0.05
            net.Start("DeathEffect_UpdateCam")
                net.WriteVector(CDeath.freecamPos)
                net.WriteAngle(CDeath.freecamAng)
            net.SendToServer()
        end
    end
end
hook.Add("Think", "CinematicDeathTracker", CinematicDeathTracker)


local function CinematicDeathFreecamLook(cmd)
    if not CDeath.inSpectator then return end
    local mX = cmd:GetMouseX()
    local mY = cmd:GetMouseY()
    CDeath.freecamAng.pitch = math.Clamp(CDeath.freecamAng.pitch + mY * m_pitch:GetFloat(), -89, 89)
    CDeath.freecamAng.yaw   = CDeath.freecamAng.yaw - mX * m_yaw:GetFloat()
    CDeath.freecamAng.roll  = 0
    cmd:SetViewAngles(CDeath.freecamAng)
end
hook.Add("CreateMove", "CinematicDeathFreecamLook", CinematicDeathFreecamLook)


local function BuildDeathView(fov)
	if RealishDeathEffect() then return end
	if CDeath.compatActive then
        return {
            origin     = LocalPlayer():EyePos(),
            angles     = LocalPlayer():EyeAngles(),
            fov        = fov,
            drawviewer = false,
        }
    end

    if CDeath.inSpectator then
        local dt        = FrameTime()
        local speedMult = SafeKeyDown(sprintKeyCode) and 3 or 1
        local speed     = 200 * dt * speedMult
        local fwd       = CDeath.freecamAng:Forward()
        local right     = CDeath.freecamAng:Right()
        local up        = Vector(0, 0, 1)

        if input.IsButtonDown(KEY_W) then CDeath.freecamPos = CDeath.freecamPos + fwd   * speed end
        if input.IsButtonDown(KEY_S) then CDeath.freecamPos = CDeath.freecamPos - fwd   * speed end
        if input.IsButtonDown(KEY_A) then CDeath.freecamPos = CDeath.freecamPos - right * speed end
        if input.IsButtonDown(KEY_D) then CDeath.freecamPos = CDeath.freecamPos + right * speed end
        if SafeKeyDown(jumpKeyCode)   then CDeath.freecamPos = CDeath.freecamPos + up   * speed end
        if SafeKeyDown(crouchKeyCode) then CDeath.freecamPos = CDeath.freecamPos - up   * speed end

        return { origin = CDeath.freecamPos, angles = CDeath.freecamAng, fov = fov, drawviewer = false }
    end

    local elapsed = CurTime() - CDeath.deathTime
    local view = { origin = CDeath.deathCamPos, fov = fov, drawviewer = false }

    if elapsed < 0 then
        if not IsValid(CDeath.ragdollEnt) then CDeath.ragdollEnt = FindDeathRagdoll(LocalPlayer()) end
        MakeRagdollHeadVisible(CDeath.ragdollEnt)
        view.origin, view.angles = FaceCameraPose(CDeath.ragdollEnt, FACE_DEATH_DISTANCE, CDeath.faceForward)
    elseif elapsed < STAGE_1_DURATION then
        local intensity = (1 - (elapsed / STAGE_1_DURATION)) * 15
        view.angles = CDeath.deathCamAng + Angle(
            math.sin(CurTime() * 30) * intensity,
            math.cos(CurTime() * 35) * intensity,
            math.sin(CurTime() * 40) * intensity
        )
    else
        if IsValid(CDeath.ragdollEnt) then
            local targetPos = GetRagdollHeadPos(CDeath.ragdollEnt)
            local targetAng = (targetPos - CDeath.deathCamPos):Angle()
            CDeath.deathCamAng = LerpAngle(FrameTime() * 4, CDeath.deathCamAng, targetAng)

            local dist = CDeath.deathCamPos:Distance(targetPos)
            if dist > 0 then
                local dir    = (targetPos - CDeath.deathCamPos):GetNormalized()
                local maxDist = cv_cam_max_dist and cv_cam_max_dist:GetFloat() or 150
                local minDist = cv_cam_min_dist and cv_cam_min_dist:GetFloat() or 40
                if dist > maxDist then
                    CDeath.deathCamPos = LerpVector(FrameTime() * 2, CDeath.deathCamPos, targetPos - dir * maxDist)
                elseif dist < minDist then
                    CDeath.deathCamPos = LerpVector(FrameTime() * 2, CDeath.deathCamPos, targetPos - dir * minDist)
                end
            end
        end
        view.origin = CDeath.deathCamPos
        view.angles = CDeath.deathCamAng
    end

    return view
end


local function CinematicDeathCamera(ply, pos, angles, fov)
    if not CDeath.isDead then return end
    return BuildDeathView(fov)
end
hook.Add("CalcView", "CinematicDeathCamera", CinematicDeathCamera)

local function CinematicDeathHGCalcView(ply, origin, angles, fov, znear, zfar)
    if not CDeath.isDead then return end
    return BuildDeathView(fov)
end
hook.Add("HG_CalcView", "CinematicDeathHGOverride", CinematicDeathHGCalcView)


local function CinematicDeathMute()
	local ply = LocalPlayer()
	if not IsValid(ply) or ply:Alive() or not CDeath.isDead or CDeath.inSpectator or CDeath.compatActive then return end
	if CurTime() < CDeath.deathTime then return end
	if CDeath.silent then
		if not CDeath.silentUnmuted then return false end
	elseif CDeath.stage2Started and not RealishDeathEffect() then
		return false
	end
end
hook.Add("EntityEmitSound", "CinematicDeathMute", CinematicDeathMute)

local function CinematicDeathHideRagdoll()
	if not CDeath.isDead or not IsValid(CDeath.ragdollEnt) or CDeath.compatActive or RealishDeathEffect() then return end

	local elapsed = CurTime() - CDeath.deathTime
	if elapsed >= 0 and elapsed < STAGE_1_DURATION then
		CDeath.ragdollEnt:SetNoDraw(true)
    else
        CDeath.ragdollEnt:SetNoDraw(false)
    end
end
hook.Add("PreDrawOpaqueRenderables", "CinematicDeathHideRagdoll", CinematicDeathHideRagdoll)

function hg.DeathHUDAlpha()
    if not CDeath.isDead or CDeath.compatActive or CDeath.inSpectator then return 1 end
    if CDeath.inTransition then return 0 end

    local stageElapsed = CurTime() - CDeath.deathTime - STAGE_1_DURATION
    if stageElapsed < 0 then return 1 end

    local fadeDuration, fadeOutDuration = DeathFadeDurations()
    if stageElapsed < fadeDuration then
        return 1 - math.Clamp((stageElapsed - 1) / 1.5, 0, 1)
    end

    return math.Clamp((stageElapsed - fadeDuration) / fadeOutDuration, 0, 1)
end

local function CinematicDeathBackground()
    if not CDeath.isDead or CDeath.compatActive then return end

    local sw, sh  = ScrW(), ScrH()
    local elapsed = CurTime() - CDeath.deathTime

    if CDeath.inTransition then
        surface.SetDrawColor(0, 0, 0, 255)
        surface.DrawRect(0, 0, sw, sh)
        return
    end

    if CDeath.inSpectator then
        local hint = cfg_can_respawn
            and ("double click [" .. reloadKeyName .. "] to respawn")
            or "respawn unavailable until the round allows it"
        surface.SetFont("DeathEffect_Hint")
        local hw = surface.GetTextSize(hint)
        surface.SetTextColor(Color(180, 180, 180, 140))
        surface.SetTextPos(sw / 2 - hw / 2, 20)
        surface.DrawText(hint)
        return
    end

	if elapsed >= STAGE_1_DURATION then
		local stageElapsed = elapsed - STAGE_1_DURATION
		local realish = RealishDeathEffect()
		local fadeDuration, fadeOutDuration = DeathFadeDurations()
		local fadeProgress = math.Clamp(stageElapsed / fadeDuration, 0, 1)
		local fadeOutProgress = math.Clamp((stageElapsed - fadeDuration) / fadeOutDuration, 0, 1)
		if CDeath.silent then
			local alpha = math.floor((1 - fadeOutProgress) * 255)
			surface.SetDrawColor(0, 0, 0, alpha)
			surface.DrawRect(0, 0, sw, sh)
			local textAlpha = math.floor(math.Clamp((stageElapsed - SILENT_TEXT_DELAY) / SILENT_TEXT_FADE_IN, 0, 1) * alpha)
			draw.SimpleText(CDeath.silentMessage, "DeathEffect_HG", sw / 2, sh / 2, Color(200, 200, 200, textAlpha), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
			local causeText = hg and hg.SimpleHealth and hg.SimpleHealth.GetDeathCauseText and hg.SimpleHealth.GetDeathCauseText()
			if causeText then
				draw.SimpleText(causeText, "DeathEffect_HG_Desc", sw / 2, sh / 2 + 55, Color(200, 200, 200, textAlpha), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
			end
			return
		end
		if realish then
			local alpha = math.floor((fadeOutProgress > 0 and 1 - fadeOutProgress or fadeProgress) * 255)
			surface.SetDrawColor(0, 0, 0, alpha)
			surface.DrawRect(0, 0, sw, sh)
			return
		end

		local overlayAlpha = math.floor((1 - fadeOutProgress) * 255)
        local colorFade = 1 - fadeProgress
        local deathColor = CDeath.deathColor
        surface.SetDrawColor(
            math.floor(deathColor.r * colorFade),
            math.floor(deathColor.g * colorFade),
            math.floor(deathColor.b * colorFade),
            overlayAlpha
        )
        surface.DrawRect(0, 0, sw, sh)

        if fadeProgress < 1 and IsValid(CDeath.ragdollEnt) then
            cam.Start3D(CDeath.deathCamPos, CDeath.deathCamAng)
            cam.IgnoreZ(true)
            render.SuppressEngineLighting(true)
            render.MaterialOverride(matWhite)
			render.SetColorModulation(0, 0, 0)
			render.SetBlend(1)

            local ok, err = pcall(CDeath.ragdollEnt.DrawModel, CDeath.ragdollEnt)

            render.SetBlend(1)
            render.SetColorModulation(1, 1, 1)
            render.MaterialOverride(nil)
            render.SuppressEngineLighting(false)
            cam.IgnoreZ(false)
            cam.End3D()

            if not ok then ErrorNoHaltWithStack(tostring(err)) end
        end

        local textFadeIn = math.Clamp(stageElapsed / DEATH_TEXT_FADE_IN, 0, 1)
        local textAlpha = math.floor(textFadeIn * overlayAlpha * (1 - fadeProgress))
        local shake = 5 * (1 - textFadeIn)
        local text = CDeath.deathMessage.title
        local desc = CDeath.deathMessage.desc
        local slide = 1 - ((1 - textFadeIn) ^ 3)
        local textX = Lerp(slide, -650, 70) + math.sin(CurTime() * 95) * shake
        local textY = sh / 2 - 60 + math.cos(CurTime() * 110) * shake
        draw.SimpleText(text, "DeathEffect_HG_Large", textX, textY, Color(0, 0, 0, textAlpha), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        draw.SimpleText(desc, "DeathEffect_HG_Desc", textX + 6, textY + 85, Color(0, 0, 0, textAlpha), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        local causeText = hg and hg.SimpleHealth and hg.SimpleHealth.GetDeathCauseText and hg.SimpleHealth.GetDeathCauseText()
        if causeText then
            draw.SimpleText(causeText, "DeathEffect_HG_Desc", textX + 6, textY + 125, Color(0, 0, 0, textAlpha), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end

        local hint = "press [SPACE] or [BACKSPACE] to skip"
        local hintAlpha = math.floor(textFadeIn * overlayAlpha * 0.45)
        draw.SimpleText(hint, "DeathEffect_Hint", sw / 2, sh - 36, Color(0, 0, 0, hintAlpha), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end

end
local function CinematicDeathOverlay()
    CinematicDeathBackground()
    if CDeath.isDead and not CDeath.compatActive and not CDeath.inSpectator and not CDeath.inTransition then
        hook.Run("HG_DeathOverlayHUD")
    elseif CDeath.isDead and not CDeath.compatActive and CDeath.inTransition then
        hook.Run("HG_DeathTransitionHUD")
    end
end
hook.Add("DrawOverlay", "CinematicDeathBackground", CinematicDeathOverlay)

local function HideDefaultDamage(name)
    if CDeath.isDead and name == "CHudDamageIndicator" then return false end
end
hook.Add("HUDShouldDraw", "HideDefaultDamage", HideDefaultDamage)

local BLACKOUT_ZOOM_DURATION = 0.7
local BLACKOUT_FACE_DISTANCE = 14
local blackoutStart
local blackoutZoom = 0

local function BlackoutElapsed()
    if not blackoutStart then return end

    local ply = LocalPlayer()
    local elapsed = CurTime() - blackoutStart
    local blackEnd = blackoutZoom + SILENT_BLACK_DURATION
    if not IsValid(ply) or not ply:Alive() or elapsed >= blackEnd + SILENT_FADE_OUT_DURATION then
        blackoutStart = nil
        return
    end

    local org = ply.organism
    if elapsed > 1 and elapsed < blackEnd and org and not org.otrub then
        blackoutStart = CurTime() - blackEnd
        return blackEnd
    end

    return elapsed
end

local function SuddenBlackoutActive()
    local elapsed = BlackoutElapsed()
    return elapsed ~= nil and elapsed < blackoutZoom + SILENT_BLACK_DURATION
end

hg = hg or {}
hg.SuddenBlackoutActive = SuddenBlackoutActive

net.Receive("hg_sudden_blackout", function()
    if not cv_enabled:GetBool() then return end

    blackoutStart = CurTime()
    blackoutZoom = hg.ThirdPersonActive and hg.ThirdPersonActive() and BLACKOUT_ZOOM_DURATION or 0
    if hg.StopHeadImpactSounds then hg.StopHeadImpactSounds() end
end)

hook.Add("PostHGCalcView", "hg/blackout/face-camera", function(ply, view)
    local elapsed = BlackoutElapsed()
    if not elapsed or blackoutZoom <= 0 or ply ~= LocalPlayer() then return end

    local ent = IsValid(ply.FakeRagdoll) and ply.FakeRagdoll or ply
    local origin, angles = FaceCameraPose(ent, BLACKOUT_FACE_DISTANCE, view.angles:Forward())
    local frac = math.ease.InOutSine(math.Clamp(elapsed / blackoutZoom, 0, 1))

    view.origin = LerpVector(frac, view.origin, origin)
    view.angles = LerpAngle(frac, view.angles, angles)
end)

hook.Add("DrawOverlay", "hg/blackout/black-screen", function()
    local elapsed = BlackoutElapsed()
    if not elapsed or gui.IsGameUIVisible() then return end

    local alpha = 1
    if elapsed < blackoutZoom then
        alpha = (elapsed / blackoutZoom) ^ 2
    elseif elapsed > blackoutZoom + SILENT_BLACK_DURATION then
        alpha = 1 - (elapsed - blackoutZoom - SILENT_BLACK_DURATION) / SILENT_FADE_OUT_DURATION
    end

    surface.SetDrawColor(0, 0, 0, math.Clamp(alpha, 0, 1) * 255)
    surface.DrawRect(0, 0, ScrW(), ScrH())
end)

hook.Add("EntityEmitSound", "hg/blackout/mute", function()
    if SuddenBlackoutActive() then return false end
end)
