local ZW = ZCityWind
local config = ZW.Config

local debugDrawConVar = CreateClientConVar("cl_zcity_wind_debug_draw", "0", true, false, "Draw last bullet path and actual server impact point.")

local lastBulletPath = nil
local activeDebugPaths = {}
local serverHitsCache = {}
local serverHitsCacheCount = 0

local colorPath = Color(255, 255, 0, 180)
local colorClient = Color(0, 255, 0, 200)
local colorClientText = Color(0, 255, 0)
local colorServer = Color(255, 0, 0, 255)
local colorServerText = Color(255, 50, 50)
local colorDeviation = Color(0, 191, 255, 255)
local colorTextShadow = Color(0, 0, 0, 255)
local textOffset = Vector(0, 0, 15)
local SUPPRESSION_SOUND_VOLUME = 1
local SUPPRESSION_SOUND_LEVEL = 110
local SUPERSONIC_AUDIBLE_RADIUS = 1400
local SUBSONIC_AUDIBLE_RADIUS = 900
local DISTANT_CRACK_VOLUME = 0.8
local DISTANT_CRACK_SOUND_LEVEL = 96

local function GetBulletFlybySound(subsonic)
    if subsonic then
        return string.format("fx/subsonic_%02d.wav", math.random(1, 27))
    end

    return string.format("fx/supersonic_snap_%02d.wav", math.random(1, 12))
end

local function PlaySuppressionCrack(pos, subsonic, soundOnly)
    local crack = GetBulletFlybySound(subsonic)

    local level = soundOnly and DISTANT_CRACK_SOUND_LEVEL or SUPPRESSION_SOUND_LEVEL
    local volume = soundOnly and DISTANT_CRACK_VOLUME or SUPPRESSION_SOUND_VOLUME

    sound.Play(crack, pos, level, math.random(97, 103), volume)

    if not soundOnly and not subsonic then
        sound.Play(GetBulletFlybySound(true), pos, math.max(level - 8, 75), math.random(103, 116), math.min(volume * 0.82, 1))
    end
end

net.Receive("ZCity_Wind_SuppressionForce", function()
    local pos = net.ReadVector()
    local force = net.ReadFloat()
	local wasHit = net.ReadBool()
    local soundOnly = net.ReadBool()
    local subsonic = net.ReadBool()
    local damage = net.ReadFloat()
    local playSound = net.ReadBool()

    local lply = LocalPlayer()
    if not IsValid(lply) or not lply:IsPlayer() or not lply:Alive() then return end

    if not soundOnly then
        if type(Suppress) == "function" then
            Suppress(force)
        else
            SIB_suppress = SIB_suppress or {}
            SIB_suppress.Force = math.Clamp((SIB_suppress.Force or 0) + force, 0, 10)
        end
    end

    if not wasHit and playSound then
        PlaySuppressionCrack(pos, subsonic, soundOnly)
    end

	if not soundOnly and not (wasHit and hg and hg.GetPunchAwayAngle) and (not hg_suppression_viewpunch or hg_suppression_viewpunch:GetBool()) then
		local proximity = math.Clamp((force - 0.8) / 13.2, 0, 1)
		local punchScale = Lerp(proximity * proximity, 1, 10)
		local hitScale = wasHit and 1.75 or 1
		local punch = hg and hg.GetPunchAwayAngle and hg.GetPunchAwayAngle(pos) * 4.5 * punchScale or Angle(math.Rand(-5.5, 3.5), math.Rand(-4.5, 4.5), math.Rand(-1.5, 1.5)) * punchScale * hitScale

		if type(QuickViewPunch) == "function" then
			QuickViewPunch(punch)
		elseif type(ViewPunch) == "function" then
			ViewPunch(punch)
		elseif lply.ViewPunch then
			lply:ViewPunch(punch)
		end

		if hg and hg.AddWeaponHitKick and hg.GetPunchAwayAngle then
			hg.AddWeaponHitKick(hg.GetPunchAwayAngle(pos) * math.min(punchScale * 2, 6))
		end
	end

    if config.Debug then
        MsgC(ZW.Colors.Gold, string.format("[Z-City Wind] Server suppression force %.2f at %s\n", force, tostring(pos)))
    end
end)

local function CacheServerHit(creationTime, pos)
    if serverHitsCache[creationTime] == nil then
        serverHitsCacheCount = serverHitsCacheCount + 1
    end

    serverHitsCache[creationTime] = pos
end

local function PopServerHit(creationTime)
    local pos = serverHitsCache[creationTime]
    if pos ~= nil then
        serverHitsCache[creationTime] = nil
        serverHitsCacheCount = math.max(serverHitsCacheCount - 1, 0)
    end

    return pos
end

net.Receive("ZCity_WindDebug_Hit", function()
    local serverPos = net.ReadVector()
    local creationTime = net.ReadFloat()

    if config.Debug then
        MsgC(ZW.Colors.Orange, "[Z-City Wind] Client received server hit: CreationTime=" .. creationTime .. " Pos=" .. tostring(serverPos) .. "\n")
    end

    if not debugDrawConVar:GetBool() then return end

    local debugPath = activeDebugPaths[creationTime]
    if debugPath then
        debugPath.serverHitPos = serverPos
    else
        CacheServerHit(creationTime, serverPos)
    end
end)

local function Draw3DText(pos, text, col)
    local ang = EyeAngles()
    ang:RotateAroundAxis(ang:Up(), -90)
    ang:RotateAroundAxis(ang:Forward(), 90)

    cam.Start3D2D(pos + textOffset, ang, 0.25)
        draw.SimpleTextOutlined(text, "DermaDefault", 0, 0, col, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER, 1, colorTextShadow)
    cam.End3D2D()
end

hook.Add("PostDrawTranslucentRenderables", "ZCity_WindDebug_DrawLastBullet", function(_, bSkybox)
    if bSkybox then return end
    if not debugDrawConVar:GetBool() then return end
    if not lastBulletPath then return end

    local points = lastBulletPath.points
    render.SetColorMaterial()

    if points and #points > 1 then
        for i = 1, #points - 1 do
            render.DrawBeam(points[i], points[i + 1], 2, 0, 1, colorPath)
        end
    end

    if lastBulletPath.clientHitPos then
        render.DrawWireframeSphere(lastBulletPath.clientHitPos, 6, 8, 8, colorClient, false)
        Draw3DText(lastBulletPath.clientHitPos, "Client Tracer End", colorClientText)
    end

    if lastBulletPath.serverHitPos and lastBulletPath.clientHitPos then
        local alignedServerPos = hg.PhysBullet.UnwrapPosition(lastBulletPath.serverHitPos, lastBulletPath.clientHitPos)

        render.DrawWireframeSphere(alignedServerPos, 8, 10, 10, colorServer, false)
        Draw3DText(alignedServerPos, "Server Actual Hit", colorServerText)

        render.DrawBeam(lastBulletPath.clientHitPos, alignedServerPos, 1.5, 0, 1, colorDeviation)

        local distSource = lastBulletPath.clientHitPos:Distance(alignedServerPos)
        local distMeters = distSource * 0.01905
        local midPoint = (lastBulletPath.clientHitPos + alignedServerPos) * 0.5

        Draw3DText(midPoint + Vector(0, 0, -8), string.format("Deviation: %.2fm (%.1fu)", distMeters, distSource), colorDeviation)
    end
end)

hook.Add("HG.Plugin.List[PhysBullet].Hooks[BulletRemoved]", "ZCity_Wind_BulletRemoved_Client", function(bullet)
    if config.Debug then
        MsgC(ZW.Colors.Green, "[Z-City Wind] Client bullet removed! Key=" .. tostring(bullet.Key) .. " Points=" .. (bullet.PathPoints and #bullet.PathPoints or 0) .. " CreationTime=" .. tostring(bullet.CreationTime) .. "\n")
    end

    if debugDrawConVar:GetBool() and bullet.PathPoints and #bullet.PathPoints > 0 then
        lastBulletPath = {
            points = table.Copy(bullet.PathPoints),
            clientHitPos = bullet.Pos,
            serverHitPos = PopServerHit(bullet.CreationTime),
            time = CurTime()
        }

        activeDebugPaths[bullet.CreationTime] = lastBulletPath
    end

    local speed = bullet.Vel and (bullet.Vel:Length() / 52.5) or 0
    if not bullet.DistanceTraveled or bullet.DistanceTraveled <= 5000 or speed < 340 then return end

    local lply = LocalPlayer()
    if not IsValid(lply) or not lply:Alive() then return end

    local startPos = bullet.StartPos or bullet.Pos
    local travel = bullet.Pos - startPos
    local time = render.GetViewSetup(true).origin:Distance(startPos + travel * 0.5) / 17836
    local soundPos = startPos + travel * 0.35
    timer.Simple(time, function()
        EmitSound(GetBulletFlybySound(false), soundPos, 0, CHAN_AUTO, DISTANT_CRACK_VOLUME, DISTANT_CRACK_SOUND_LEVEL)
    end)
end)

hook.Add("HG.Plugin.List[PhysBullet].Hooks[BulletPreThink]", "ZCity_Wind_BulletPreThink_Client", function(bullet)
    if not bullet.StartPos then
        bullet.StartPos = bullet.Pos and Vector(bullet.Pos)
    end
    bullet._lastPos = bullet.Pos and Vector(bullet.Pos)
end)

hook.Add("HG.Plugin.List[PhysBullet].Hooks[BulletPostThink]", "ZCity_Wind_BulletPostThink_Client", function(bullet)
    if not bullet._lastPos or not bullet.Pos then return end
    if bullet._ZCityCrackPlayed then return end
    if config.Suppression and GetGlobalBool("ZCity_Wind_ServerSuppressionAudio", false) then return end

    local lply = LocalPlayer()
    if not IsValid(lply) or not lply:Alive() then return end
    if lply.organism and lply.organism.otrub then return end

    if bullet.Shooter == lply or bullet.Shooter == lply:GetViewEntity() then return end

    local eyePos = lply:EyePos()
    local dist, closestPos = util.DistanceToLine(bullet._lastPos, bullet.Pos, eyePos)
    if not dist then return end

    local segmentVec = bullet.Pos - bullet._lastPos
    local segmentLen = segmentVec:Length()
    if segmentLen <= 0.01 then return end

    local proj = (closestPos - bullet._lastPos):Dot(segmentVec) / (segmentLen * segmentLen)
    if proj < 0 or proj > 1 then return end

    local isVisible = not util.TraceLine({
        start = closestPos,
        endpos = eyePos,
        filter = {lply, lply:GetViewEntity(), bullet.Shooter},
        mask = MASK_SHOT
    }).Hit

    if not isVisible then return end

    local velocity = bullet.Vel
    local speed = velocity and (velocity:Length() / 52.5) or 343
    local subsonic = speed < 340
    local audibleRadius = subsonic and SUBSONIC_AUDIBLE_RADIUS or SUPERSONIC_AUDIBLE_RADIUS
    if dist >= audibleRadius then return end
    local playPos = velocity and closestPos - velocity:GetNormalized() * 25 or closestPos
    bullet._ZCityCrackPlayed = true

    local crack = GetBulletFlybySound(subsonic)

    if HG_BulletImpactSounds and HG_BulletImpactSounds.PlayNearMiss(playPos, subsonic, SUPPRESSION_SOUND_LEVEL, SUPPRESSION_SOUND_VOLUME, crack) then return end
    EmitSound(crack, playPos, 0, CHAN_ITEM, SUPPRESSION_SOUND_VOLUME, SUPPRESSION_SOUND_LEVEL)
end)

timer.Create("ZCity_WindDebug_Cleanup", 15, 0, function()
    if not lastBulletPath and serverHitsCacheCount <= 0 and next(activeDebugPaths) == nil then return end

    local now = CurTime()

    for key, path in pairs(activeDebugPaths) do
        if now - path.time > 30 then
            activeDebugPaths[key] = nil
        end
    end

    if serverHitsCacheCount > 100 then
        for key in pairs(serverHitsCache) do
            serverHitsCache[key] = nil
            serverHitsCacheCount = serverHitsCacheCount - 1

            if serverHitsCacheCount <= 50 then
                break
            end
        end
    end
end)
