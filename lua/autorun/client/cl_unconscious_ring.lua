local function DrawArc(x, y, radius, thickness, startAng, endAng, segments, color)
    surface.SetDrawColor(color.r, color.g, color.b, color.a)
    draw.NoTexture()

    local step = (endAng - startAng) / segments
    for i = 0, segments - 1 do
        local a1 = math.rad(startAng + i * step)
        local a2 = math.rad(startAng + (i + 1) * step)
        local cos1, sin1 = math.cos(a1), math.sin(a1)
        local cos2, sin2 = math.cos(a2), math.sin(a2)

        surface.DrawPoly({
            { x = x + cos1 * (radius - thickness), y = y - sin1 * (radius - thickness) },
            { x = x + cos1 * radius, y = y - sin1 * radius },
            { x = x + cos2 * radius, y = y - sin2 * radius },
            { x = x + cos2 * (radius - thickness), y = y - sin2 * (radius - thickness) }
        })
    end
end

surface.CreateFont("UnconsciousDots", {
    font = "Bahnschrift",
    size = 120,
    weight = 800,
    antialias = true
})

surface.CreateFont("HomigradCriticalWarning", {
    font = "Bahnschrift",
    size = ScreenScaleH(14),
    weight = 800,
    antialias = true,
    shadow = true
})

surface.CreateFont("HomigradFontTypewriterSmall", {
    font = "Veteran Typewriter",
    size = ScreenScaleH(12),
    weight = 800,
    antialias = true,
    shadow = true
})

surface.CreateFont("HomigradECGVitals", {
    font = "Bahnschrift",
    size = 13,
    weight = 700,
    antialias = true,
    shadow = true
})

local ringAlpha = 0
local ecgRingAlpha = 0
local ecgMemoryFade = 1
local compactBorderInset = 0
local compactBoxX
local compactBoxY

local ecgAlphaPulseCheck = 0
local awakeECGAlpha = 0
local lastECGState
local ecgStateAlertUntil = 0
local ecgStateAlertDuration = 1
local heartPhase = 0

local awakeECGSeverityByState = {
    normal_sinus = 0,
    sinus_bradycardia = 0.15,
    sinus_tachycardia = 0.15,
    hypothermia_bradycardia = 0.3,
    atrial_fibrillation = 0.65,
    ventricular_ectopy = 0.75,
    ventricular_bigeminy = 0.8,
    ventricular_fibrillation = 0.95,
    sinus_pause = 0.4,
    junctional_escape = 0.5,
    cerebral_bradycardia = 0.55,
    cerebral_irregular = 0.6,
    compressed_tachycardia = 0.6,
    av_block_partial = 0.65,
    ventricular_escape = 0.7,
    extreme_tachycardia = 0.75,
    av_block_complete = 0.8,
    terminal_tachycardia = 0.9,
    ventricular_tachycardia = 0.9,
    torsades_de_pointes = 0.95,
    pea = 0.95,
    asystole = 1,
}

local function GetAwakeECGSeverity(ecgState)
    return awakeECGSeverityByState[ecgState] or 0.5
end

local function SmoothAlpha(current, target, speed)
    return Lerp(1 - math.exp(-FrameTime() * speed), current, target)
end

local function UpdateECGStateAlert(ecgState)
    if not lastECGState then
        lastECGState = ecgState
        return 0
    end

    if ecgState ~= lastECGState then
        if ecgState == "normal_sinus" then
            local previousSeverity = GetAwakeECGSeverity(lastECGState)
            ecgStateAlertDuration = Lerp(previousSeverity, 3, 7)
            ecgStateAlertUntil = CurTime() + ecgStateAlertDuration
        else
            ecgStateAlertUntil = 0
        end
        lastECGState = ecgState
    end

    if ecgState ~= "normal_sinus" then return 0 end
    return math.Clamp((ecgStateAlertUntil - CurTime()) / math.max(ecgStateAlertDuration, 0.01), 0, 1)
end

local SOUND_HEART = "heartbeat/heartbeat_single.ogg"
local SOUND_CRITICAL_HEART = "health/critbeat.mp3"
local SOUND_FLATLINE = "health/gg.mp3"
local SOUND_OHSHIT = "ohshit.mp3"
local SOUND_CRITLOOP = "health/critloop.ogg"
local SOUND_CRITLOOP_OTRUB = "health/critloopotrub.ogg"
local CRITLOOP_VOLUME = 0.7
local suitClasses = {
    ["Gordon"] = true,
    ["Combine"] = true,
}
local critLoops = {}
local critLoopVolume = {}

local lastPhaseMod = 0
local wasUnconsciousState = false
local unconsciousStartTime
local UNCONSCIOUS_RING_DELAY = 1
local AWAKE_GIVEUP_DELAY = 4
local awakeGiveUpStart
local awakeGiveUpAlpha = 0

local function GetGiveUpBinding()
    local binding = input.LookupBinding and input.LookupBinding("giveup") or nil
    return binding and binding ~= "" and string.upper(binding) or "K"
end

local flatlinePlayedThisLife = false
local wasHeartbeatZero = false
local soundGen = 0
local beatPools = {}
local heartTierLatch = 0
local heartTierHoldUntil = 0
local flatlineStation = nil
local flatlineLoading = false
local nearDeathClasses = {
    ["furry"] = true,
    ["Gordon"] = true,
    ["Combine"] = true,
}

local hg_unconsciousring = CreateClientConVar("hg_unconsciousring", "1", true, false, "Enable unconscious ring", 0, 1)
local hg_casualtiesknown = CreateClientConVar("hg_casualtiesknown", "1", true, false, "Show the consciousness circle when unconscious or nearly so", 0, 1)

local PLAYER_ECG_ENABLED = false
local dyingSpan = 0
local dyingSeen = 0
local DEATH_STATE_TIME = 45
local LOW_CONSCIOUSNESS = 0.4
local OTRUB_CONSCIOUSNESS = 0.2
local WAKE_CONSCIOUSNESS = 0.3
local WAKE_SHOCK_LIMIT = 50

local ringProgress = 0
local ringStatus = 0
local dotBeat = 0

local function GetMechanicalPulseStrength(org)
    if not org then return 0 end

    local palpable = math.Clamp((tonumber(org.pulse) or 0) / 70, 0, 1.25)
    local output = math.Clamp(tonumber(org.cardiacOutput) or palpable, 0, 1.25)
    local stroke = math.Clamp(tonumber(org.strokeVolume) or output, 0, 1.25)
    local pressure = math.Clamp((tonumber(org.bloodPressure) or (palpable * 92)) / 92, 0, 1.25)

    -- The weakest mechanical value owns the audible thump. Electrical activity
    -- can remain visible during PEA or VF without manufacturing a heartbeat.
    return math.Clamp(math.min(palpable, output, stroke, pressure), 0, 1)
end

local function IsVentricularFibrillation(org)
    return org and (org.ecgState == "ventricular_fibrillation" or org.fibrillation == true)
end

local function IsCirculationCritical(org)
    if not org then return false end
    if org.heartstop or org.ecgState == "asystole" or org.ecgState == "pea" then return true end

    local systolic = tonumber(org.systolic)
    local output = tonumber(org.cardiacOutput)
    local stroke = tonumber(org.strokeVolume)
    local pressure = tonumber(org.bloodPressure)

    return (systolic and systolic < 75)
        or (pressure and pressure < 50)
        or (output and output < 0.3)
        or (stroke and stroke < 0.25)
        or (tonumber(org.cardiacTamponade) or 0) > 0.55
end

local sinusRhythms = {
    normal_sinus = true,
    sinus_bradycardia = true,
    sinus_tachycardia = true,
}

local lethalRhythms = {
    ventricular_fibrillation = true,
    ventricular_tachycardia = true,
    torsades_de_pointes = true,
    terminal_tachycardia = true,
    pea = true,
    asystole = true,
}

local function IsArrhythmic(org)
    local rhythm = org.ecgState
    local rate = tonumber(org.heartbeat) or 0
    return (rhythm and not sinusRhythms[rhythm])
        or IsVentricularFibrillation(org)
        or (tonumber(org.arrhythmia) or 0) >= 0.15
        or (tonumber(org.palpitations) or 0) >= 0.6
        or rate >= 200 or (rate > 0 and rate <= 35)
end

local function IsOxygenImpaired(org)
    local o2 = org.o2 and tonumber(org.o2[1])
    return (o2 and o2 < 20)
        or (tonumber(org.hypoxia) or 0) >= 0.25
        or (tonumber(org.myocardialOxygen) or 1) < 0.7
end

local function IsHeartLifeThreatening(org)
    local rate = tonumber(org.heartbeat) or 0
    return org.heartstop == true or lethalRhythms[org.ecgState] == true
        or IsVentricularFibrillation(org)
        or (rate > 0 and rate < 30)
        or (tonumber(org.bloodPressure) or 92) < 35
end

local HEART_TIER_HOLD = 2.5

local function GetRawHeartSoundTier(org)
    local simple = hg.SimpleHealth and hg.SimpleHealth.GetLocalState and hg.SimpleHealth.GetLocalState()
    if IsHeartLifeThreatening(org) or (simple and (simple.oxy or 0) > 15) then return 3 end

    local rate = tonumber(org.heartbeat) or 0
    local arrhythmic = IsArrhythmic(org)
    if (simple and (simple.crit or 0) >= hg.SimpleHealth.CRIT_SOFT)
        or org.critical == true or org.incapacitated == true
        or IsCirculationCritical(org) or IsOxygenImpaired(org)
        or (tonumber(org.arrhythmia) or 0) >= 0.4
        or (arrhythmic and (rate >= 170 or (rate > 0 and rate <= 40))) then
        return 2
    end

    local o2 = org.o2 and tonumber(org.o2[1])
    if arrhythmic or (rate > 0 and rate <= 45)
        or (tonumber(org.blood) or 5000) < 3800
        or (o2 and o2 < 25) then
        return 1
    end
    return 0
end

local function GetHeartSoundTier(org)
    if not org then return 0 end
    local tier = GetRawHeartSoundTier(org)
    local now = CurTime()
    if tier >= heartTierLatch then
        heartTierLatch = tier
        heartTierHoldUntil = now + HEART_TIER_HOLD
    elseif now >= heartTierHoldUntil then
        heartTierLatch = tier
        heartTierHoldUntil = now + HEART_TIER_HOLD
    end
    return heartTierLatch
end

hg = hg or {}
hg.GetHeartSoundTier = GetHeartSoundTier

local ecgReaderRoles = {
    doctor = true,
    surgeon = true,
    medic = true,
    paramedic = true,
}

local function CanReadFullECG(ply)
    if not IsValid(ply) then return false end
    if hg.IsHudChipped and hg.IsHudChipped(ply) or ply:GetNWBool("hg_chipped") then return true end
    if ecgReaderRoles[string.lower(tostring(ply.Profession or ""))] then return true end
    if string.lower(tostring(ply.subClass or "")) == "medic" then return true end
    return string.lower(ply:GetNWString("PlayerRole", "")) == "medic"
end

local function GetCardiacSeverity(org)
    if not org then return 0 end

    local rate = tonumber(org.heartbeat) or 0
    local rhythm = org.ecgState
    local severity = math.Clamp((rate - 120) / 70, 0, 1)

    if rate > 0 then
        severity = math.max(severity, math.Clamp((55 - rate) / 25, 0, 1))
    end

    if IsVentricularFibrillation(org) then
        severity = 1
    elseif rhythm and rhythm ~= "normal_sinus" and rhythm ~= "sinus_bradycardia" and rhythm ~= "sinus_tachycardia" then
        severity = math.max(severity, 0.8)
    end

    severity = math.max(severity,
        math.Clamp((tonumber(org.arrhythmia) or 0) / 0.6, 0, 1),
        math.Clamp((tonumber(org.palpitations) or 0) / 0.9, 0, 1))

    if IsCirculationCritical(org) then severity = 1 end
    if org.critical == true or org.incapacitated == true then severity = math.max(severity, 0.7) end

    return severity
end

hg = hg or {}
hg.GetCardiacSeverity = GetCardiacSeverity

local function GetHeartbeatVolume(org)
    if not org then return 0.2 end
    local hurt = math.Clamp((5000 - (org.blood or 5000)) / 5000, 0, 1) * 0.4
         + math.Clamp((org.pain or 0) / 100, 0, 1) * 0.4
         + math.Clamp(org.brain or 0, 0, 1) * 0.2
         + math.Clamp(org.brainHemorrhage or 0, 0, 1) * 0.2

    if not org.critical and not IsCirculationCritical(org) and not IsVentricularFibrillation(org) then
        hurt = math.min(hurt, 0.2)
    end

    return math.Clamp(math.max(0.2 + hurt, 0.2 + GetCardiacSeverity(org) * 0.8), 0.2, 1.0)
end

-- Phase crossing detection from oldring
local function PhaseCrossed(prev, curr, threshold)
    if prev <= curr then
        return prev < threshold and curr >= threshold
    end
    return prev < threshold or curr >= threshold
end

-- Audio reset function from oldring
local function ResetRingAudio()
    soundGen = soundGen + 1
    wasUnconsciousState = false
    wasHeartbeatZero = false

    for _, pool in pairs(beatPools) do
        for _, st in ipairs(pool.stations) do
            if IsValid(st) then st:Stop() end
        end
    end

    beatPools = {}
    heartTierLatch = 0
    heartTierHoldUntil = 0

    if IsValid(flatlineStation) then
        flatlineStation:Stop()
    end
    flatlineStation = nil
    flatlineLoading = false

    for _, st in pairs(critLoops) do
        if IsValid(st) then st:Stop() end
    end
    critLoops = {}
    critLoopVolume = {}
end

hook.Add("Player Spawn", "ResetUnconsciousRingFlatline", function(ply)
    if ply == LocalPlayer() then
        flatlinePlayedThisLife = false
        wasHeartbeatZero = false
    end
end)
local function EnsureBeatPool(path)
    local pool = beatPools[path]
    if pool then return pool end
    pool = { stations = {}, next = 1 }
    beatPools[path] = pool

    local gen = soundGen
    for _ = 1, 4 do
        sound.PlayFile("sound/" .. path, "noblock noplay", function(station)
            if not IsValid(station) then return end
            if gen ~= soundGen or beatPools[path] ~= pool then
                station:Stop()
                return
            end
            station:SetVolume(0)
            pool.stations[#pool.stations + 1] = station
        end)
    end
    return pool
end

-- Ensure flatline sound station is loaded
local function EnsureFlatlineStation()
    if flatlineLoading or IsValid(flatlineStation) then return end
    flatlineLoading = true

    local gen = soundGen
    local filePath = "sound/" .. SOUND_FLATLINE

    sound.PlayFile(filePath, "noblock noplay", function(station)
        flatlineLoading = false
        if gen ~= soundGen then
            if IsValid(station) then station:Stop() end
            return
        end
        if IsValid(station) then
            station:SetVolume(0)
            flatlineStation = station
        end
    end)
end

-- Play a sound station with volume
local function PlayStation(station, volume)
    if not IsValid(station) then return end
    station:SetTime(0)
    station:SetVolume(math.Clamp(volume or 1, 0, 1))
    station:Play()
end

-- Emit ring sound with station pooling from oldring
local function EmitRingSound(soundPath, volume)
    if hg and hg.SuddenBlackoutActive and hg.SuddenBlackoutActive() then return end

    if soundPath == SOUND_HEART or soundPath == SOUND_CRITICAL_HEART or soundPath == SOUND_OHSHIT then
        local pool = EnsureBeatPool(soundPath)
        local count = #pool.stations
        local st
        for _ = 1, count do
            st = pool.stations[(pool.next - 1) % count + 1]
            pool.next = pool.next % count + 1
            if IsValid(st) then break end
            st = nil
        end

        if st then
            PlayStation(st, volume)
        elseif soundPath == SOUND_HEART then
            sound.Play(SOUND_HEART, LocalPlayer():EyePos(), 65, 100, math.Clamp(volume or 1, 0, 1))
        else
            sound.PlayFile("sound/" .. soundPath, "noblock noplay", function(station)
                if IsValid(station) then PlayStation(station, volume) end
            end)
        end
    elseif soundPath == SOUND_FLATLINE then
        EnsureFlatlineStation()

        if IsValid(flatlineStation) then
            PlayStation(flatlineStation, volume)
        else
            sound.PlayFile("sound/" .. soundPath, "noblock noplay", function(station)
                if IsValid(station) then
                    PlayStation(station, volume)
                end
            end)
        end
    else
        sound.PlayFile("sound/" .. soundPath, "noblock noplay", function(station)
            if IsValid(station) then
                PlayStation(station, volume)
            end
        end)
    end
end

-- Update ring audio with phase-based triggering from oldring
local function UpdateRingAudio(heartRate, ringAlpha, org)
    if heartRate < 1 or ringAlpha <= 0 then return end

    local prev = lastPhaseMod
    local curr = heartPhase % 1
    lastPhaseMod = curr

    local tier = GetHeartSoundTier(org)
    if tier <= 0 then return end

    local mechanicalStrength = GetMechanicalPulseStrength(org)
    if not org.heartstop and (tonumber(org.pulse) or 0) > 0 then
        mechanicalStrength = math.max(mechanicalStrength, tier >= 2 and 0.35 or 0.2)
    end
    local beatVolume = GetHeartbeatVolume(org) * ringAlpha * mechanicalStrength
    if PhaseCrossed(prev, curr, 0.239) then
        if mechanicalStrength > 0.02 and not (org.ecgState == "sinus_pause" and math.floor(heartPhase) % 4 == 3) then
            local beatSound = SOUND_HEART
            if tier >= 3 then
                local lply = LocalPlayer()
                beatSound = (suitClasses[lply.PlayerClassName] or lply:GetNWBool("hg_chipped")) and SOUND_OHSHIT or SOUND_CRITICAL_HEART
            elseif tier >= 2 then
                beatSound = SOUND_CRITICAL_HEART
            end
            EmitRingSound(beatSound, beatVolume)
        end
    end
end

local function FadeCritLoop(path, target)
    if hg and hg.SuddenBlackoutActive and hg.SuddenBlackoutActive() then target = 0 end

    local vol = SmoothAlpha(critLoopVolume[path] or 0, target, target > 0 and 1.5 or 3)
    critLoopVolume[path] = vol
    local st = critLoops[path]

    if target > 0 and st == nil then
        critLoops[path] = false
        local gen = soundGen
        sound.PlayFile("sound/" .. path, "noblock noplay", function(station)
            if not IsValid(station) then
                if critLoops[path] == false then critLoops[path] = nil end
                return
            end
            if gen ~= soundGen or critLoops[path] ~= false then
                station:Stop()
                return
            end
            station:EnableLooping(true)
            station:SetVolume(0)
            station:Play()
            critLoops[path] = station
        end)
        return
    end

    if not IsValid(st) then return end
    if target <= 0 and vol <= 0.005 then
        st:Stop()
        critLoops[path] = nil
        critLoopVolume[path] = 0
        return
    end
    st:SetVolume(vol * CRITLOOP_VOLUME)
end

local function UpdateCritLoop(org)
    local rhythm = org.ecgState
    local rate = tonumber(org.heartbeat) or 0
    local active = GetHeartSoundTier(org) >= 3
    local nearFlatline = org.heartstop == true or rhythm == "asystole" or rhythm == "pea"
        or IsVentricularFibrillation(org)
        or (rate > 0 and rate < 30)
        or (tonumber(org.bloodPressure) or 92) < 35
    local otrubLoop = nearFlatline or org.otrub == true
    if rhythm == "asystole" then active = false end
    FadeCritLoop(SOUND_CRITLOOP, (active and not otrubLoop) and 1 or 0)
    FadeCritLoop(SOUND_CRITLOOP_OTRUB, (active and otrubLoop) and 1 or 0)
end

local alertPlayed = false
local alertSound = nil

local g_PulseCheckTarget = nil
local g_PulseCheckAt = 0
local ecgAlphaSelfCheck = 0

usermessage.Hook("hg_StartPulseCheckECG", function(msg)
    g_PulseCheckTarget = msg:ReadEntity()
    g_PulseCheckAt = CurTime()
end)

local PULSE_FIGURE_SCALE = 0.55
local PULSE_FIGURE_GAP = 12
local PULSE_SCREEN_MARGIN = 0.04

local function GetPulseCheckAnchor(ply, target)
    local leftHand = ply:GetNetVar("carryent2") == target and ply:GetNetVar("carryent") ~= target
    if not leftHand and ply:GetNetVar("carryent") == target then
        leftHand = hg.IsArmUsable(ply.organism, "larm")
    end
    if ply:GetNWString("hg_ia_mode", "") == "check" and ply:GetNWEntity("hg_ia_target") == target then
        leftHand = ply:GetNWInt("hg_ia_hand", 1) == 1
    end
    local handWorld
    if ply:GetNWString("hg_ia_mode", "") == "check" and (ply.hgIATPIKAt or 0) > CurTime() - 0.25 then
        handWorld = ply.hgIACheckHandPos
    end
    if not handWorld then
        local body = hg.GetCurrentCharacter and hg.GetCurrentCharacter(ply) or ply
        local bone = IsValid(body) and body:LookupBone(leftHand and "ValveBiped.Bip01_L_Hand" or "ValveBiped.Bip01_R_Hand")
        local matrix = bone and body:GetBoneMatrix(bone)
        handWorld = matrix and matrix:GetTranslation()
    end
    if handWorld then
        local screen = handWorld:ToScreen()
        local marginX, marginY = ScrW() * PULSE_SCREEN_MARGIN, ScrH() * PULSE_SCREEN_MARGIN
        if screen.visible and screen.x >= marginX and screen.x <= ScrW() - marginX and screen.y >= marginY and screen.y <= ScrH() - marginY then
            return screen.x, screen.y
        end
    end

    return ScrW() * 0.5, ScrH() * 0.5
end
-- Local variables for faster access
local math = math
local surface = surface
local draw = draw
local Color = Color

local centerEKGState = { points = {}, sweepPos = 0, lastUpdate = 0, phase = 0 }
local pulseCheckEKGState = { points = {}, sweepPos = 0, lastUpdate = 0, phase = 0 }
local suitEKGState = { points = {}, sweepPos = 0, lastUpdate = 0, phase = 0 }

local function DrawEKG(state, centerX, centerY, width, height, org, color, ringAlpha)
    org = org or {}
    local heartbeat = math.Clamp(tonumber(org.heartbeat) or 0, 0, 300)
    local ecgState = org.ecgState or "normal_sinus"
    local palpitations = tonumber(org.palpitations) or 0
    local arrhythmia = math.Clamp(tonumber(org.arrhythmia) or 0, 0, 1)
    local ischemia = math.max(
        math.Clamp(1 - (tonumber(org.myocardialOxygen) or 1), 0, 1),
        math.Clamp(tonumber(org.ischemia) or 0, 0, 1)
    )
    local hypoxia = math.max(
        math.Clamp(tonumber(org.hypoxia) or 0, 0, 1),
        math.Clamp((12 - ((org.o2 and tonumber(org.o2[1])) or 30)) / 12, 0, 1)
    )
    local tamponade = math.Clamp(tonumber(org.cardiacTamponade) or 0, 0, 1)
    local temperature = tonumber(org.temperature) or 36.7
    local simpleTrace = state ~= suitEKGState and not CanReadFullECG(LocalPlayer())
    local time = CurTime()
    if state.lastUpdate == 0 then state.lastUpdate = time end
    local dt = time - state.lastUpdate
    state.lastUpdate = time
    if state.rhythm ~= ecgState then
        state.rhythm = ecgState
        state.rhythmStartedAt = time
    end

    local fibrillationFine = math.Clamp(math.max(
        (tonumber(org.severeHypoxiaTime) or 0) / 35,
        ecgState == "ventricular_fibrillation" and (time - (state.rhythmStartedAt or time)) / 90 or 0
    ), 0, 1)

    -- Increment heart phase based on heartbeat (BPM to beats per second)
    state.phase = (state == centerEKGState or state == suitEKGState) and heartPhase or state.phase + dt * (heartbeat / 60)

    local sweepSpeed = width / 4
    local oldSweepPos = state.sweepPos
    state.sweepPos = (state.sweepPos + dt * sweepSpeed) % width

    local function getSinusH(phase)
        phase = phase % 1
        local h = 0

        -- P wave: small bump
        if phase > 0.05 and phase < 0.15 then
            h = h + math.sin((phase - 0.05) / 0.1 * math.pi) * 0.12
        -- QRS complex: the main spike
        elseif phase > 0.2 and phase < 0.32 then
            local p = (phase - 0.2) / 0.12
            if p < 0.15 then -- Q
                h = h - math.sin(p / 0.15 * math.pi) * 0.15
            elseif p < 0.5 then -- R
                h = h + math.sin((p - 0.15) / 0.35 * math.pi) * 1.0
            else -- S
                h = h - math.sin((p - 0.5) / 0.5 * math.pi) * 0.25
            end
        -- T wave: medium bump
        elseif phase > 0.45 and phase < 0.65 then
            h = h + math.sin((phase - 0.45) / 0.2 * math.pi) * 0.22
        end

        return h
    end

    local function getWideComplexH(phase)
        phase = phase % 1
        if phase < 0.08 or phase > 0.58 then return 0 end

        local p = (phase - 0.08) / 0.5
        if p < 0.58 then
            return math.sin(p / 0.58 * math.pi) * 0.85
        end
        return -math.sin((p - 0.58) / 0.42 * math.pi) * 0.45
    end

    local function getJunctionalH(phase)
        local h = getSinusH(phase)
        -- The sinus P wave is absent; occasional retrograde P waves appear
        -- just after the narrow escape complex.
        if phase > 0.05 and phase < 0.15 then
            h = h - math.sin((phase - 0.05) / 0.1 * math.pi) * 0.12
        elseif phase > 0.36 and phase < 0.44 then
            h = h - math.sin((phase - 0.36) / 0.08 * math.pi) * 0.1
        end
        return h
    end

    local function getHypothermiaH(phase)
        local h = 0
        -- Hypothermia lengthens PR, widens QRS, and prolongs QT. The positive
        -- notch after the QRS is an Osborn/J wave.
        if phase > 0.06 and phase < 0.16 then
            h = math.sin((phase - 0.06) / 0.1 * math.pi) * 0.12
        elseif phase > 0.29 and phase < 0.51 then
            h = getWideComplexH((phase - 0.21) * 2.25)
        elseif phase > 0.51 and phase < 0.59 then
            h = math.sin((phase - 0.51) / 0.08 * math.pi) * 0.18
        elseif phase > 0.64 and phase < 0.9 then
            h = math.sin((phase - 0.64) / 0.26 * math.pi) * 0.2
        end
        return h
    end

    local function rhythmNoise(index, lane)
        local value = math.sin(index * 12.9898 + lane * 78.233) * 43758.5453
        return value - math.floor(value)
    end

    local function getAtrialBeat(rawPhase)
        local block = math.floor(rawPhase / 16)
        local offset = rawPhase - block * 16
        local weights, total = {}, 0
        for i = 0, 15 do
            local weight = 0.58 + rhythmNoise(block * 16 + i, 1) * 0.9
            weights[i] = weight
            total = total + weight
        end

        local elapsed = 0
        local scale = 16 / total
        for i = 0, 15 do
            local duration = weights[i] * scale
            if offset < elapsed + duration then
                return block * 16 + i, (offset - elapsed) / duration, duration
            end
            elapsed = elapsed + duration
        end

        return block * 16 + 15, 1, weights[15] * scale
    end

    local function getAtrialFibrillationH(rawPhase)
        local beatIndex, phase, duration = getAtrialBeat(rawPhase)
        local h = math.sin(rawPhase * math.pi * 2 * 5.4 + math.sin(rawPhase * math.pi * 2 * 0.37) * 0.8) * 0.052
        h = h + math.sin(rawPhase * math.pi * 2 * 7.1 + beatIndex * 0.31) * 0.022

        local qrsStart = 0.16
        local qrsWidth = math.Clamp(0.095 / duration, 0.06, 0.17)
        if phase >= qrsStart and phase < qrsStart + qrsWidth then
            local qrsPhase = (phase - qrsStart) / qrsWidth
            local amplitude = 0.84 + rhythmNoise(beatIndex, 2) * 0.24
            if qrsPhase < 0.16 then
                h = h - math.sin(qrsPhase / 0.16 * math.pi) * 0.13 * amplitude
            elseif qrsPhase < 0.52 then
                h = h + math.sin((qrsPhase - 0.16) / 0.36 * math.pi) * amplitude
            else
                h = h - math.sin((qrsPhase - 0.52) / 0.48 * math.pi) * 0.22 * amplitude
            end
        end

        local tStart = qrsStart + qrsWidth + 0.075 / duration
        local tWidth = math.Clamp(0.19 / duration, 0.12, 0.34)
        if phase >= tStart and phase < tStart + tWidth then
            h = h + math.sin((phase - tStart) / tWidth * math.pi) * 0.2
        end

        return h
    end

    local function getVentricularFibrillationH(rawPhase)
        local irregularity = math.sin(rawPhase * math.pi * 2 * 0.16) * 0.72
        local h = math.sin(rawPhase * math.pi * 2 * 1.14 + irregularity)
        h = h + math.sin(rawPhase * math.pi * 2 * 2.47 + math.sin(rawPhase * math.pi * 2 * 0.29)) * 0.34
        h = h + math.sin(rawPhase * math.pi * 2 * 3.81 + 1.1) * 0.16
        local envelope = math.Clamp(0.7 + math.sin(rawPhase * math.pi * 2 * 0.22) * 0.16 + math.sin(rawPhase * math.pi * 2 * 0.51 + 0.8) * 0.1, 0.36, 1)
        local amplitude = Lerp(fibrillationFine, 0.54, 0.20)
        return math.Clamp(h * envelope * amplitude, -0.75, 0.75)
    end

    local function getVTH(phase)
        if phase < 0.55 then return math.sin(phase / 0.55 * math.pi) * 0.9 end
        return -math.sin((phase - 0.55) / 0.45 * math.pi) * 0.5
    end

    local function getTorsadesH(rawPhase)
        local twist = math.sin(rawPhase * math.pi * 2 / 10)
        twist = twist + (twist >= 0 and 0.15 or -0.15)
        return math.Clamp(getVTH(rawPhase % 1) * twist, -0.95, 0.95)
    end

    local seizureArtifact = org.seizureActive and math.Clamp((time - (tonumber(org.seizureStart) or time)) / 1.5, 0, 1) or 0

    local function getSeizureArtifactH(tracePos)
        local elapsed = time - (tonumber(org.seizureStart) or time)
        local tonic = math.Clamp(1 - (elapsed - 8) / 4, 0, 1)
        local clonic = math.max(math.sin(time * math.pi * 2 * 3.2 + (tracePos or 0) * 4), 0) ^ 8
        return (math.Rand(-1, 1) * Lerp(tonic, 0.12, 0.3)
            + clonic * math.Rand(-0.9, 0.9) * (1 - tonic)
            + math.sin(time * 1.7) * 0.15) * seizureArtifact
    end

    local function getPVCH(phase)
        if phase < 0.12 or phase > 0.7 then return 0 end
        local p = (phase - 0.12) / 0.58
        if p < 0.64 then return math.sin(p / 0.64 * math.pi) * 1.15 end
        return math.sin((p - 0.64) / 0.36 * math.pi) * 0.42
    end

    local function getPalpitationH(phase)
        -- Sustained tachycardia progressively merges QRS and T waves into the
        -- broad sine-like ventricular-tachycardia morphology.
        return math.sin(phase * math.pi * 2) * 0.62
    end

    local function getAVBlockH(phase, complete)
        local h = getSinusH(phase)
        -- Extra atrial activity makes the P-to-QRS relationship visibly
        -- prolonged (partial block) or dissociated (complete block).
        if phase > 0.58 and phase < 0.68 then
            h = h + math.sin((phase - 0.58) / 0.1 * math.pi) * 0.12
        end
        if complete and phase > 0.78 and phase < 0.88 then
            h = h + math.sin((phase - 0.78) / 0.1 * math.pi) * 0.12
        end
        return h
    end

    local function getCerebralH(phase, beatIndex)
        if beatIndex % 5 == 0 and phase > 0.1 and phase < 0.7 then
            return getWideComplexH(phase)
        end

        local h = getSinusH(phase)
        -- Intracranial hemorrhage can lengthen QT and invert/warp T waves.
        if phase > 0.45 and phase < 0.65 then
            h = h - math.sin((phase - 0.45) / 0.2 * math.pi) * 0.48
        elseif phase > 0.68 and phase < 0.9 then
            h = h - math.sin((phase - 0.68) / 0.22 * math.pi) * 0.16
        end
        return h
    end

    local function getH(rawPhase, tracePos)
        local rhythm = ecgState or "normal_sinus"
        if rhythm == "asystole" or heartbeat < 1 then
            return math.sin((tracePos or 0) * math.pi * 15 + time * 0.7) * 0.007
                + math.sin((tracePos or 0) * math.pi * 33 + time * 0.19) * 0.003
        end

        if simpleTrace then
            local h = 0
            if rhythm == "ventricular_fibrillation" then
                h = getVentricularFibrillationH(rawPhase) * 0.4
            else
                local beatPhase = rawPhase % 1
                if rhythm == "atrial_fibrillation" then
                    local _, atrialPhase = getAtrialBeat(rawPhase)
                    beatPhase = atrialPhase
                end
                local skipped = rhythm == "sinus_pause" and math.floor(rawPhase) % 4 == 3
                if not skipped and beatPhase > 0.16 and beatPhase < 0.36 then
                    h = math.sin((beatPhase - 0.16) / 0.2 * math.pi) * 0.5
                end
            end
            if seizureArtifact > 0 then
                h = h + getSeizureArtifactH(tracePos)
            end
            return h
        end

        local phase = rawPhase % 1
        local beatIndex = math.floor(rawPhase)
        local h
        local pvcStrength = math.max(arrhythmia * 0.9, palpitations * 0.8, ischemia * 0.55, hypoxia * 0.45)
        local pvcPeriod = math.max(3, math.floor(Lerp(math.Clamp(pvcStrength, 0, 1), 14, 4)))
        local pvcBeat = rhythm ~= "normal_sinus" and rhythm ~= "ventricular_ectopy" and rhythm ~= "ventricular_bigeminy"
            and pvcStrength >= 0.1 and beatIndex % pvcPeriod == pvcPeriod - 1

        local ventricularRun = rhythm == "ventricular_tachycardia" or rhythm == "torsades_de_pointes"

        if rhythm == "ventricular_fibrillation" then
            h = getVentricularFibrillationH(rawPhase)
        elseif rhythm == "torsades_de_pointes" then
            h = getTorsadesH(rawPhase)
        elseif rhythm == "ventricular_tachycardia" then
            h = getVTH(phase)
        elseif rhythm == "atrial_fibrillation" then
            h = getAtrialFibrillationH(rawPhase)
        elseif rhythm == "ventricular_escape" or rhythm == "terminal_tachycardia" then
            h = getWideComplexH(phase)
        elseif (rhythm == "ventricular_bigeminy" and beatIndex % 2 == 1)
            or (rhythm == "ventricular_ectopy" and beatIndex % 5 == 4) then
            h = getPVCH(phase)
        elseif rhythm == "junctional_escape" then
            h = getJunctionalH(phase)
        elseif rhythm == "hypothermia_bradycardia" then
            h = getHypothermiaH(phase)
        elseif rhythm == "av_block_partial" then
            h = getAVBlockH(phase, false)
        elseif rhythm == "av_block_complete" then
            h = getAVBlockH(phase, true)
        elseif rhythm == "cerebral_bradycardia" or rhythm == "cerebral_irregular" then
            h = getCerebralH(phase, beatIndex)
        elseif rhythm == "sinus_pause" and beatIndex % 4 == 3 then
            -- Suppressed sinus-node output: a full missed cycle creates the
            -- temporary electrical gap before escape activity takes over.
            h = 0
        elseif rhythm == "extreme_tachycardia" and beatIndex % 5 == 0 then
            h = getWideComplexH(phase)
        else
			h = getSinusH(phase)
            if rhythm == "compressed_tachycardia" then
                -- At this rate the next P wave starts before the prior T wave
                -- has fully settled, visually compressing the P-QRS-T complex.
                if phase > 0.7 and phase < 0.92 then
                    h = h + math.sin((phase - 0.7) / 0.22 * math.pi) * 0.1
                end
            end
        end

        if pvcBeat and not ventricularRun and rhythm ~= "ventricular_fibrillation" and rhythm ~= "atrial_fibrillation" and rhythm ~= "terminal_tachycardia" then
            h = getPVCH(phase)
        end

        local palpitationK = math.Clamp(tonumber(palpitations) or 0, 0, 1)
		palpitationK = palpitationK * math.Clamp((heartbeat - 120) / 100, 0, 1)
        if not ventricularRun and rhythm ~= "asystole" and rhythm ~= "pea" and rhythm ~= "ventricular_fibrillation" and rhythm ~= "atrial_fibrillation" and palpitationK > 0 then
            h = Lerp(palpitationK, h, getPalpitationH(phase))
        end

        if rhythm == "pea" then
            h = getSinusH(phase) * 0.72
        end

        if not ventricularRun and rhythm ~= "ventricular_fibrillation" and rhythm ~= "atrial_fibrillation" and rhythm ~= "asystole" then
            if phase > 0.33 and phase < 0.44 then
                h = h - ischemia * 0.12
            elseif phase > 0.45 and phase < 0.65 then
                h = h - math.sin((phase - 0.45) / 0.2 * math.pi) * ischemia * 0.52
            end

            local cold = math.Clamp((35 - temperature) / 6, 0, 1)
            if cold > 0 and phase > 0.33 and phase < 0.42 then
                h = h + math.sin((phase - 0.33) / 0.09 * math.pi) * cold * 0.23
            end

            if tamponade >= 0.55 then
                local qrs = (phase > 0.2 and phase < 0.32)
                    or ((rhythm == "ventricular_escape" or rhythm == "terminal_tachycardia") and phase > 0.08 and phase < 0.58)
                    or (rhythm == "hypothermia_bradycardia" and phase > 0.29 and phase < 0.59)
                if qrs then h = h * (beatIndex % 2 == 0 and 1 or Lerp(tamponade, 1, 0.45)) end
            end
        end

        if seizureArtifact > 0 then
            h = h + getSeizureArtifactH(tracePos)
        end

        return h
    end

    -- Fill all indices between oldSweepPos and newSweepPos to ensure no gaps
    local steps = math.max(1, math.floor(math.abs(state.sweepPos - oldSweepPos)))
    if state.sweepPos < oldSweepPos then steps = math.max(1, math.floor(width - oldSweepPos + state.sweepPos)) end

    for i = 0, steps do
        local p = (oldSweepPos + i) % width
        -- Interpolate heartPhase for this specific pixel
        local p_phase = state.phase - (dt * (heartbeat / 60) * (1 - i/steps))
        state.points[math.floor(p)] = getH(p_phase, p / width)
    end

    -- Clear a small gap ahead of the sweepPos
    local gap = 12
    for i = 1, gap do
        state.points[math.floor((state.sweepPos + i) % width)] = nil
    end

    -- Draw the buffered points
    local startX = centerX - width / 2
    local lastX, lastY

    local function drawSegment(sx, sy, slastX, slastY, thickness)
        if not slastX then return end

        -- Native lines preserve diagonal strokes instead of building a QRS
        -- complex from vertical rectangles. Add parallel passes for the soft
        -- shadow without relying on polygon rendering in HUDPaint.
        if thickness > 2 then
            surface.DrawLine(slastX, slastY - 1, sx, sy - 1)
            surface.DrawLine(slastX - 1, slastY, sx - 1, sy)
            surface.DrawLine(slastX + 1, slastY, sx + 1, sy)
            surface.DrawLine(slastX, slastY + 1, sx, sy + 1)
        end
        surface.DrawLine(slastX, slastY, sx, sy)
    end

    for i = 0, width - 1 do
        local h_val = state.points[i]
        if h_val == nil then
            lastX, lastY = nil, nil
            continue
        end

        local x = startX + i
        local y = centerY - (h_val * height / 2)

        local dist = state.sweepPos - i
        if dist < 0 then dist = dist + width end

        -- Matching the reference image: bright leading edge with a long, dim persistent tail
        local alphaMult = math.exp(-dist / (width * 0.08)) -- Sharp initial drop
        alphaMult = math.max(alphaMult, math.Clamp(0.18 * (1 - dist / width), 0, 0.18)) -- Long dim tail

        local currentAlpha = color.a * alphaMult
        local shadowAlpha = 180 * alphaMult * ringAlpha

        draw.NoTexture()
        local thick = 2

        -- Draw Shadow first
        surface.SetDrawColor(0, 0, 0, shadowAlpha)
        drawSegment(x, y, lastX, lastY, thick + 2)

        -- Draw Main Line
        surface.SetDrawColor(color.r, color.g, color.b, currentAlpha)
        drawSegment(x, y, lastX, lastY, thick)

        lastX, lastY = x, y
    end
end

-- Spectator and other medical HUDs use the same rhythm renderer so new server
-- ECG states cannot silently fall back to the old high-rate/low-pulse sinewave.
hg = hg or {}
hg.DrawOrganismECG = DrawEKG
hg.IsOrganismCirculationCritical = IsCirculationCritical

local suitECGColor = Color(255, 255, 255, 230)
local suitECGCombine = Color(25, 190, 190)
local suitECGCombineRed = Color(255, 60, 40)
local suitECGGordon = Color(255, 155, 0)
local suitECGCritical = Color(255, 0, 0)
local suitECGRedRoles = { Leader = true, Shotgunner = true, Elite = true }

local suitECGChipped = Color(235, 235, 235)

local function PreviewSuit(ply)
    local suit = ply == LocalPlayer() and hg.HudEdit and hg.HudEdit.PreviewSuit
    return suitClasses[suit] and suit or nil
end

local function HasSuitECG(ply)
    if PreviewSuit(ply) then return true end
    local className = ply.PlayerClassName
    if not suitClasses[className] then return false end
    return not (className == "Gordon" and hg.HasHEVHelmet and not hg.HasHEVHelmet(ply))
end

local function DrawSuitECG(ply, org, critical, suit)
    local className = PreviewSuit(ply) or ply.PlayerClassName
    local base = suitECGChipped
    if suit then
        base = suitECGGordon
        if className == "Combine" then
            base = (hg.CombineHUDRed and hg.CombineHUDRed(ply) or suitECGRedRoles[ply:GetNWString("PlayerRole")]) and suitECGCombineRed or suitECGCombine
        end
    end
    if critical then
        base = base:Lerp(suitECGCritical, math.abs(math.sin(CurTime() * 3)))
    end
    suitECGColor.r, suitECGColor.g, suitECGColor.b = base.r, base.g, base.b

    DrawEKG(suitEKGState, ScrW() * 0.5, ScrH() * 0.055, math.floor(ScrW() * 0.19), ScrH() * 0.075, org, suitECGColor, 1)
end

function hg.SuitECGRect()
    local width, height = math.floor(ScrW() * 0.19), ScrH() * 0.075
    return {label = "ECG", x = ScrW() * 0.5 - width * 0.5, y = ScrH() * 0.055 - height * 0.5, w = width, h = height}
end

hg.HudLayouts = hg.HudLayouts or {}
hg.HudLayouts.Chipped = function()
    return {hg.SuitECGRect()}
end

function hg.DrawSuitECG(ply)
    local org = IsValid(ply) and ply:Alive() and ply.organism
    if not org or not HasSuitECG(ply) then return end

    DrawSuitECG(ply, org, org.critical == true or IsCirculationCritical(org), true)
end

hook.Add("HUDPaint", "HG_ChippedECG", function()
    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() or not (hg.IsHudChipped and hg.IsHudChipped(ply) or ply:GetNWBool("hg_chipped")) or HasSuitECG(ply) then return end
    local org = ply.organism
    if not org or org.otrub then return end

    DrawSuitECG(ply, org, org.critical == true or IsCirculationCritical(org), false)
end)

local ringColorStable = Color(220, 220, 220)
local ringColorCritical = Color(210, 35, 30)
local ringColorDying = Color(255, 70, 55)
local ringDots = {
    { ".", "..", "..." },
    { ".!", "..!", "...!" },
    { "!", "!!", "!!!" },
}

local function DrawCasualtiesRing(org, alpha, isUnconscious, isCritical, dying, deathStateEnd)
    local scrW, scrH = ScrW(), ScrH()
    local centerX, centerY = scrW * 0.5, scrH * 0.5
    local consciousness = tonumber(org.consciousness) or 0
    local simpleHealth = hg.SimpleHealth
    local simple = org.simpleMode or simpleHealth and simpleHealth.ConVar and simpleHealth.ConVar:GetInt() > 0
    local wakeConsciousness = simple and simpleHealth.Config and simpleHealth.Config.consciousness.wakeAt or WAKE_CONSCIOUSNESS
    local now = CurTime()
    local localSimple = simple and simpleHealth.GetLocalState and simpleHealth.GetLocalState()
    local countdownEnd = localSimple and tonumber(localSimple.countdownEnd) or 0
    local countdownSpan = localSimple and tonumber(localSimple.countdownDuration) or 0
    local counting = countdownEnd > now
    local incapConVar = GetConVar("hg_incapacitation")
    local incapOn = not incapConVar or incapConVar:GetBool()
    local brainDeath = hg.organism and hg.organism.BRAIN_DEATH or 1
    local brainHealth = math.Clamp(1 - (tonumber(org.brain) or 0) / brainDeath, 0, 1)
    local softTime = hg.organism and hg.organism.INCAP_SOFT_TIME or 25
    local trackTime = hg.organism and hg.organism.INCAP_TRACK_TIME or 20
    local softLeft = not simple and tonumber(org.incapSoft) or 0
    local target, dotStatus
    if isUnconscious and simple and not incapOn and localSimple then
        local health = simpleHealth.GetHealth(localSimple)
        local deathHealth = simpleHealth.Config.deathHealth
        target = math.Clamp((health - deathHealth) / -deathHealth, 0, 1)
        dotStatus = health <= deathHealth * 0.5 and 3 or health < 0 and 2 or 1
    elseif isUnconscious and not simple then
        if not incapOn then
            target = brainHealth
            dotStatus = ((tonumber(org.brainoxygen) or 1) < 0.6 or isCritical) and 3 or 2
        elseif dying then
            local remaining = deathStateEnd - now
            if now - dyingSeen > 1 then dyingSpan = 0 end
            dyingSeen = now
            dyingSpan = math.max(dyingSpan, remaining, trackTime)
            target = math.Clamp(remaining / dyingSpan, 0, 1)
            dotStatus = 3
        elseif softLeft > 0 then
            target = math.min(math.Clamp(softLeft / softTime, 0, 1), brainHealth)
            dotStatus = 2
        else
            target = brainHealth
            dotStatus = (isCritical or brainHealth < 0.95) and 2 or 1
        end
    end
    dotStatus = dotStatus or dying and 3 or (isCritical or counting) and 2 or 1
    ringStatus = SmoothAlpha(ringStatus, dotStatus - 1, 4)
    if not target then
        if counting and countdownSpan > 0 then
            local track = simpleHealth.Config.oxy.countdownTrackRemaining
            local remaining = countdownEnd - now
            if remaining > track then
                target = math.Clamp((remaining - track) / math.max(countdownSpan - track, 1), 0, 1)
            else
                target = math.Clamp(remaining / track, 0, 1)
            end
        elseif dying then
            local remaining = deathStateEnd - now
            if now - dyingSeen > 1 then dyingSpan = 0 end
            dyingSeen = now
            dyingSpan = math.max(dyingSpan, remaining, DEATH_STATE_TIME)
            target = math.Clamp(remaining / dyingSpan, 0, 1)
        elseif isCritical then
            target = math.Clamp((0.70 - (tonumber(org.brain) or 0)) / 0.68, 0, 1)
        elseif isUnconscious then
            local shockProgress = math.Clamp(1 - (tonumber(org.shock) or 0) / WAKE_SHOCK_LIMIT, 0, 1)
            target = math.min(shockProgress, math.Clamp(consciousness / wakeConsciousness, 0, 1))
        else
            target = math.Clamp((consciousness - OTRUB_CONSCIOUSNESS) / (LOW_CONSCIOUSNESS - OTRUB_CONSCIOUSNESS), 0, 1)
        end
    end
    ringProgress = SmoothAlpha(ringProgress, target, 3)

    local base = ringStatus <= 1 and ringColorStable or ringColorCritical
    local nextColor = ringStatus <= 1 and ringColorCritical or ringColorDying
    local blend = ringStatus <= 1 and ringStatus or ringStatus - 1
    local pulse = 1
    if ringStatus > 1 then
        pulse = 0.78 + 0.22 * math.abs(math.sin(CurTime() * 5)) * (ringStatus - 1)
    elseif ringStatus > 0 then
        pulse = 1 - 0.12 * ringStatus * (0.5 + 0.5 * math.sin(CurTime() * 3))
    end
    local r = Lerp(blend, base.r, nextColor.r)
    local g = Lerp(blend, base.g, nextColor.g)
    local b = Lerp(blend, base.b, nextColor.b)
    local a = 255 * alpha * pulse

    surface.SetDrawColor(Lerp(ringStatus / 2, 0, 25), 0, 0, Lerp(ringStatus / 2, 90, 200) * alpha)
    surface.DrawRect(0, 0, scrW, scrH)

    local radius = math.min(180, scrH * 0.2)
    local thickness = 9 + math.floor(ringStatus * 2)
    DrawArc(centerX, centerY, radius, thickness, 0, 360, 90, Color(Lerp(ringStatus / 2, 40, 70), 40 - ringStatus * 15, 40 - ringStatus * 15, 100 * alpha))
    if ringProgress > 0.002 then
        DrawArc(centerX, centerY, radius, thickness, 90, 90 - ringProgress * 360, 120, Color(r, g, b, a))
    end

    dotBeat = math.floor(CurTime() * (dotStatus == 3 and 2 or 1)) % 3
    draw.SimpleText(ringDots[dotStatus][dotBeat + 1], "UnconsciousDots", centerX, centerY, Color(r, g, b, a), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
end

hook.Add("HUDPaint", "DrawUnconsciousRing", function()
    if not hg_unconsciousring:GetBool() then
        if hg then hg.healthAlarmActive = false end
        ringAlpha = 0
        ecgRingAlpha = 0
        ecgMemoryFade = 1
        local lply = LocalPlayer()
        local lorg = IsValid(lply) and lply:Alive() and lply.organism
        if lorg then
            local rate = tonumber(lorg.heartbeat) or 75
            heartPhase = heartPhase + FrameTime() * (rate / 60)
            UpdateRingAudio(rate, 1, lorg)
            UpdateCritLoop(lorg)
            return
        end
        lastPhaseMod = 0
        ResetRingAudio()
        return
    end

    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() then
        if hg then hg.healthAlarmActive = false end
        ringAlpha = 0
        ecgRingAlpha = 0
        ecgMemoryFade = 1
        unconsciousStartTime = nil
        lastPhaseMod = 0
        ResetRingAudio()
        return
    end
    
    local org = ply.organism
    if not org then 
        if hg then hg.healthAlarmActive = false end
        ringAlpha = 0
        ecgRingAlpha = 0
        ecgMemoryFade = 1
        unconsciousStartTime = nil
        lastPhaseMod = 0
        ResetRingAudio()
        return 
    end
    
	local isUnconscious = org.otrub
	if isUnconscious and not wasUnconsciousState then
		unconsciousStartTime = CurTime()
		ringAlpha = 0
		ecgRingAlpha = 0
	elseif not isUnconscious and wasUnconsciousState then
		unconsciousStartTime = nil
    end

    local heartbeat = org.heartbeat or 75
    local ecgState = org.ecgState or "normal_sinus"
    local brain = org.brain or 0
    local brainHemorrhage = org.brainHemorrhage or 0
    local consciousness = org.consciousness or 0
    local replicatedOrg = ply.new_organism or org
    local incapacitated = replicatedOrg.incapacitated or org.incapacitated or false
    local deathStateEnd = tonumber(replicatedOrg.deathStateEnd or org.deathStateEnd)
    local isCritical = (org.critical == true)
        or (ecgState == "asystole" and brain >= 0.02)
        or IsCirculationCritical(org)
        or IsVentricularFibrillation(org)
        or (brain > 0.55)
        or (brainHemorrhage >= 0.4)
        or (tonumber(org.brainSwelling) or 0) >= 0.45
    local admiring = ply:GetNWBool("mcd_admiring", false) and not ply.mcd_admire_local_cancel
    -- Allow a new flatline only after the heart has actually recovered.
    if ecgState ~= "asystole" and wasHeartbeatZero then
        flatlinePlayedThisLife = false
        if IsValid(flatlineStation) then flatlineStation:Stop() end
    end
    wasHeartbeatZero = ecgState == "asystole"

    -- Asystole can happen while awake. Play its cue once, independent of
    -- whether the unconscious-ring UI is currently visible.
    if ecgState == "asystole" and not flatlinePlayedThisLife then
        EmitRingSound(SOUND_FLATLINE, 1.0)
        flatlinePlayedThisLife = true
    end
    
    local className = ply.PlayerClassName
    local isNearDeathClass = nearDeathClasses[className] == true or ply:GetNWBool("hg_chipped")

    local healthAlarmActive = ply:Alive() and not isUnconscious and isNearDeathClass
        and (isCritical or GetHeartSoundTier(org) >= 3)
    if hg then hg.healthAlarmActive = healthAlarmActive end

    if not healthAlarmActive then
        if alertPlayed then
            if IsValid(alertSound) then alertSound:Stop() end
            alertPlayed = false
            alertSound = nil
        end
    elseif not alertPlayed then
        sound.PlayFile("sound/health/alert.mp3", "noblock noplay", function(s)
            if IsValid(s) then
                s:EnableLooping(true)
                s:SetVolume(1.0)
                s:Play()
                alertSound = s
            end
        end)
        alertPlayed = true
    end
    
    heartPhase = heartPhase + FrameTime() * (heartbeat / 60)

    local lowConsciousness = (org.consciousness or 1) < 0.4 and not isUnconscious
    local pulse = math.max(tonumber(org.pulse) or heartbeat, 0)
    local severeMechanicalPulse = (pulse > 0 and pulse < 45) or pulse > 125
    local abnormalECG = ecgState ~= "normal_sinus"
    local sinusECGTail = UpdateECGStateAlert(ecgState)
    local showAwakeECG = PLAYER_ECG_ENABLED and not isUnconscious and not lowConsciousness
        and (abnormalECG or sinusECGTail > 0 or (isCritical and (severeMechanicalPulse or admiring)))
    
	local unconsciousElapsed = isUnconscious and (CurTime() - (unconsciousStartTime or CurTime())) or 0
	local simpleLocal = hg.SimpleHealth and hg.SimpleHealth.GetLocalState and hg.SimpleHealth.GetLocalState()
	local countdownRunning = simpleLocal and (tonumber(simpleLocal.countdownEnd) or 0) > CurTime() or false
	if countdownRunning or isUnconscious and incapacitated then
		ringAlpha = SmoothAlpha(ringAlpha, 1, 1.5)
	elseif isUnconscious and unconsciousElapsed >= UNCONSCIOUS_RING_DELAY then
        ringAlpha = SmoothAlpha(ringAlpha, 1, 1.5)
	elseif isUnconscious then
		ringAlpha = SmoothAlpha(ringAlpha, 0, 8)
    elseif lowConsciousness then
        ringAlpha = SmoothAlpha(ringAlpha, 0.4, 3)
    else
        ringAlpha = SmoothAlpha(ringAlpha, 0, 4)
        if ringAlpha <= 0.01 and not showAwakeECG and ecgAlphaSelfCheck <= 0.01 then
            ringAlpha = 0
                centerEKGState = { points = {}, sweepPos = 0, lastUpdate = 0, phase = 0 }
        end
    end
    wasUnconsciousState = isUnconscious

    if isUnconscious and unconsciousElapsed >= UNCONSCIOUS_RING_DELAY then
        ecgRingAlpha = SmoothAlpha(ecgRingAlpha, 1, 1.5)
    elseif isUnconscious then
        ecgRingAlpha = SmoothAlpha(ecgRingAlpha, 0, 8)
    elseif lowConsciousness then
        ecgRingAlpha = SmoothAlpha(ecgRingAlpha, 0.4, 3)
    else
        ecgRingAlpha = SmoothAlpha(ecgRingAlpha, 0, 4)
    end

    local memoriesActive = isUnconscious and brain > (hg.MEMORY_BRAIN_THRESHOLD or 0.01)
    ecgMemoryFade = SmoothAlpha(ecgMemoryFade, memoriesActive and 0 or 1, memoriesActive and 6 or 1.5)

    -- Active non-sinus rhythms remain visible. Severity now increases opacity;
    -- a recovered sinus trace gets a short tail and then fades away.
    if showAwakeECG then
        local severity = abnormalECG and GetAwakeECGSeverity(ecgState) or 0
        local awakeECGTargetAlpha = abnormalECG and Lerp(severity, 0.28, 0.92) or (severeMechanicalPulse and 0.45 or (0.22 * sinusECGTail))

        if admiring then awakeECGTargetAlpha = math.max(awakeECGTargetAlpha, 0.24) end
        if ply:KeyDown(IN_ATTACK2) then awakeECGTargetAlpha = awakeECGTargetAlpha * 0.65 end
        awakeECGAlpha = SmoothAlpha(awakeECGAlpha, awakeECGTargetAlpha, 5)
    else
        awakeECGAlpha = SmoothAlpha(awakeECGAlpha, 0, 3)
    end
    
    local showPulseCheckECG = false

    local isCheckingPulse = false
    if IsValid(g_PulseCheckTarget) then
        local wep = ply:GetActiveWeapon()
        local isHandsWeapon = IsValid(wep) and (wep:GetClass() == "weapon_hands_sh" or wep:GetClass() == "weapon_hg_coolhands")
        local standCheck = ply:GetNWString("hg_ia_mode", "") == "check" and ply:GetNWEntity("hg_ia_target") == g_PulseCheckTarget
        if standCheck or (isHandsWeapon and wep.GetCarrying and IsValid(wep:GetCarrying()) and wep:GetCarrying() == g_PulseCheckTarget) then
            isCheckingPulse = true
        elseif CurTime() - g_PulseCheckAt > 1 then
            g_PulseCheckTarget = nil
        end
    end

    if isCheckingPulse then
        showPulseCheckECG = true
    end

    local selfCheckWep = ply:GetActiveWeapon()
    local selfChecking = not showPulseCheckECG and IsValid(selfCheckWep)
        and (selfCheckWep:GetClass() == "weapon_hands_sh" or selfCheckWep:GetClass() == "weapon_hg_coolhands")
        and selfCheckWep.GetCheckingAfflictions and selfCheckWep:GetCheckingAfflictions() and true or false
    if selfChecking and (ply:KeyDown(IN_ATTACK2) or ringAlpha > 0.01 or isUnconscious
        or IsValid(ply:GetNWEntity("FakeRagdoll")) or IsValid(ply.FakeRagdoll)
        or (org.larmamputated and org.rarmamputated)) then
        selfChecking = false
    end
    ecgAlphaSelfCheck = Lerp(FrameTime() * (selfChecking and 6 or 8), ecgAlphaSelfCheck, selfChecking and 1 or 0)

    local orgCfg = hg and hg.organism or {}
    local isParalyzed = (tonumber(org.spine1) or 0) >= (orgCfg.fake_spine1 or 1)
        or (tonumber(org.spine2) or 0) >= (orgCfg.fake_spine2 or 1)
        or (tonumber(org.spine3) or 0) >= (orgCfg.fake_spine3 or 0.75)
    local awakeGiveUp = not isUnconscious and not (incapacitated and deathStateEnd)
        and (isParalyzed or isCritical or incapacitated)
        and ply:GetNWBool("hg_can_giveup", false)
    if awakeGiveUp then
        awakeGiveUpStart = awakeGiveUpStart or CurTime()
    else
        awakeGiveUpStart = nil
    end
    local showAwakeGiveUp = awakeGiveUpStart and CurTime() - awakeGiveUpStart >= AWAKE_GIVEUP_DELAY
    awakeGiveUpAlpha = SmoothAlpha(awakeGiveUpAlpha, showAwakeGiveUp and 1 or 0, showAwakeGiveUp and 1.5 or 6)
    if awakeGiveUpAlpha > 0.01 then
        draw.SimpleTextOutlined(
            "Press " .. GetGiveUpBinding() .. " to give up.",
            "HomigradFontTypewriterSmall",
            ScrW() * 0.5,
            math.max(ScrH() * 0.1, ScreenScaleH(20)) + ScreenScaleH(4),
            Color(225, 225, 225, 170 * awakeGiveUpAlpha),
            TEXT_ALIGN_CENTER,
            TEXT_ALIGN_TOP,
            1,
            Color(0, 0, 0, 255 * awakeGiveUpAlpha)
        )
    end

    UpdateRingAudio(heartbeat, 1, org)
    UpdateCritLoop(org)

    if healthAlarmActive then
        local flashCycle = math.floor(CurTime() / 0.65)
        if flashCycle % 2 == 0 then
            local msg = math.floor((flashCycle % 8) / 4) == 0 and "VITALS CRITICAL" or "SEEK MEDICAL ATTENTION"
            local font = "HomigradFontLarge"
            if className == "Combine" then
                font = "CMBFontSmall"
            elseif className == "Gordon" then
                font = "HEVFontSmall"
            elseif className == "furry" then
                font = "ZB_ProotOSMedium"
            end
            draw.SimpleText(msg, font, ScrW() / 2, ScrH() * 0.2, Color(255, 0, 0, 255), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end
    end

    if ringAlpha <= 0 and awakeECGAlpha <= 0.01 and ecgAlphaSelfCheck <= 0.01 and not showPulseCheckECG then
        return
    end
    local otrubECGAlpha = (isUnconscious or lowConsciousness) and ecgRingAlpha * ecgMemoryFade or awakeECGAlpha
    otrubECGAlpha = PLAYER_ECG_ENABLED and math.max(otrubECGAlpha, ecgAlphaSelfCheck) or ecgAlphaSelfCheck
    local incapPromptX, incapPromptY = ScrW() * 0.5, math.max(ScrH() * 0.1, ScreenScaleH(20))

    if ringAlpha > 0.01 and not showPulseCheckECG and hg_casualtiesknown:GetBool() then
        local dying = incapacitated and deathStateEnd and deathStateEnd > CurTime()
        DrawCasualtiesRing(org, ringAlpha, isUnconscious, isCritical, dying, deathStateEnd)
    end

    if otrubECGAlpha > 0.01 and not showPulseCheckECG then
        local scrW, scrH = ScrW(), ScrH()
        local centerX, centerY = scrW * 0.5, scrH * 0.5
        local ecgCenterY = centerY
        local showLegacyECG = ecgAlphaSelfCheck > 0.01 or isUnconscious or lowConsciousness or abnormalECG
            or (not isUnconscious and not lowConsciousness and (sinusECGTail > 0 or admiring))

        if showLegacyECG then
            local severity = GetAwakeECGSeverity(ecgState)
            local ecgR = abnormalECG and Lerp(severity, 220, 255) or 230
            local ecgG = abnormalECG and Lerp(severity, 220, 50) or 230
            local ecgB = abnormalECG and Lerp(severity, 220, 40) or 230
            local ecgColor = Color(ecgR, ecgG, ecgB, 255 * otrubECGAlpha)
            DrawEKG(centerEKGState, centerX, ecgCenterY, 540, 140, org, ecgColor, otrubECGAlpha)
        end
    end

    if isUnconscious and not (incapacitated and deathStateEnd) and ply:GetNWBool("hg_can_giveup", false) then
        local fade = ringAlpha
        local promptColor = Color(225, 225, 225, 170 * fade)

        draw.SimpleTextOutlined(
            "Press " .. GetGiveUpBinding() .. " to give up.",
            "HomigradFontTypewriterSmall",
            incapPromptX,
            incapPromptY + ScreenScaleH(4),
            promptColor,
            TEXT_ALIGN_CENTER,
            TEXT_ALIGN_TOP,
            1,
            Color(0, 0, 0, 255 * fade)
        )
    end

    if showPulseCheckECG then
        ecgAlphaPulseCheck = Lerp(FrameTime() * 4, ecgAlphaPulseCheck, 1)
    else
        ecgAlphaPulseCheck = Lerp(FrameTime() * 6, ecgAlphaPulseCheck, 0)
    end

    if ecgAlphaPulseCheck > 0.01 then
        if not IsValid(g_PulseCheckTarget) then
            g_PulseCheckTarget = nil
            pulseCheckEKGState = { points = {}, sweepPos = 0, lastUpdate = 0, phase = 0 }
            ecgAlphaPulseCheck = 0
        else
            local boxW, boxH = 300, 150
            local figureSize = ScrH() * 0.36 * PULSE_FIGURE_SCALE
            local totalW = figureSize + PULSE_FIGURE_GAP + boxW
            local anchorX, anchorY = GetPulseCheckAnchor(ply, g_PulseCheckTarget)
            anchorX = math.Clamp(anchorX, totalW * 0.5, ScrW() - totalW * 0.5)
            anchorY = math.Clamp(anchorY, math.max(figureSize, boxH) * 0.5, ScrH() - math.max(figureSize, boxH) * 0.5)
            local boxX, boxY = anchorX - totalW * 0.5 + figureSize + PULSE_FIGURE_GAP, anchorY - boxH / 2

            surface.SetDrawColor(0, 0, 0, 150 * ecgAlphaPulseCheck)
            surface.DrawRect(boxX, boxY, boxW, boxH)
            surface.SetDrawColor(255, 255, 255, 200 * ecgAlphaPulseCheck)
            surface.DrawOutlinedRect(boxX, boxY, boxW, boxH)

            local target_org = g_PulseCheckTarget.organism or {}
            local target_brain = target_org.brain or 0
            local target_hemorrhage = target_org.brainHemorrhage or 0
            local target_isCritical = (target_org.critical == true)
                or IsCirculationCritical(target_org)
                or IsVentricularFibrillation(target_org)
                or (target_brain > 0.55)
                or (target_hemorrhage >= 0.4)
                or (tonumber(target_org.brainSwelling) or 0) >= 0.45
            local targetECGColor = target_isCritical and Color(200, 0, 0, 255) or Color(255, 255, 255, 255)
            DrawEKG(pulseCheckEKGState, boxX + boxW / 2, boxY + boxH * 0.52, boxW - 20, boxH - 28, target_org, targetECGColor, ecgAlphaPulseCheck)
            if hg.BodyStatus and hg.BodyStatus.DrawOther then
                hg.BodyStatus.DrawOther(g_PulseCheckTarget, boxX - PULSE_FIGURE_GAP - figureSize * 0.5, anchorY, PULSE_FIGURE_SCALE, ecgAlphaPulseCheck)
            end
        end
    else
        pulseCheckEKGState = { points = {}, sweepPos = 0, lastUpdate = 0, phase = 0 }
    end
end)
