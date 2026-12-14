local view = render.GetViewSetup()
local whitelist = {
	weapon_physgun = true,
	gmod_tool = true,
	gmod_camera = true,
	weapon_crowbar = true,
	weapon_pistol = true,
	weapon_crossbow = true,
	gmod_smoothcamera = true,
	none = true
}

local vecZero, vecFull = Vector(0.001, 0.001, 0.001), Vector(1, 1, 1)
 
local CameraTransformApply
local hook_Run = hook.Run
local result
local util_TraceLine, util_TraceHull = util.TraceLine, util.TraceHull
local math_Clamp = math.Clamp
local Round, Max, abs = math.Round, math.max, math.abs
local compression = 12
local traceBuilder = {
	filter = lply,
	mins = -Vector(5, 5, 5),
	maxs = Vector(5, 5, 5),
	mask = MASK_SOLID,
	collisiongroup = COLLISION_GROUP_DEBRIS
}

local anglesYaw = Angle(0, 0, 0)
local vecVel = Vector(0, 0, 0)
local angVel = Angle(0, 0, 0)
local limit = 4
local sideMul = 5
local eyeAngL = Angle(0, 0, 0)
local IsValid = IsValid

local hg_fov = ConVarExists("hg_fov") and GetConVar("hg_fov") or CreateClientConVar("hg_fov", "70", true, false, "Change first-person field of view", 75, 100)
local hg_realismcam = ConVarExists("hg_realismcam") and GetConVar("hg_realismcam") or CreateClientConVar("hg_realismcam", "0", true, false, "Toggle realism first-person camera view", 0, 1)
local hg_gopro = ConVarExists("hg_gopro") and GetConVar("hg_gopro") or CreateClientConVar("hg_gopro", "0", true, false, "Toggle GoPro-like first-person camera view", 0, 1)
local hg_gopro_x = CreateClientConVar("hg_gopro_x", "0", true, false, "GoPro camera X setting", -10, 10)
local hg_gopro_y = CreateClientConVar("hg_gopro_y", "0", true, false, "GoPro camera Y setting", -10, 10)
local hg_gopro_z = CreateClientConVar("hg_gopro_z", "0", true, false, "GoPro camera Z setting", -10, 10)

local oldview = render.GetViewSetup()
local breathing_amount = 0
local walk_amount = 0
local curTime = CurTime()
local curTime2 = CurTime()
local angfuk23 = Angle(0,0,0)
local vecdiff = Vector(0, 0, 0)
angle_difference_localvec = Vector(0, 0, 0)
angle_difference_localvec2 = Vector(0, 0, 0)
angle_difference = Angle(0, 0, 0)
angle_difference2 = Angle(0, 0, 0)
position_difference = Vector(0, 0, 0)
position_difference2 = Vector(0, 0, 0)
position_difference23 = Vector(0, 0, 0)
position_difference3 = Vector(0, 0, 0)

offsetView = offsetView or Angle(0, 0, 0)

camera_position_addition = Vector(0,0,0)

local swayAng = Angle(0, 0, 0)
hook.Add("Camera", "Weapon", function(ply, ...)
	local ply = ply or lply
	wep = ply:GetActiveWeapon()
	if wep.Camera then return wep:Camera(...) end
end)

hook.Add("MotionBlur", "Weapon", function(x,y,w,z)
	wep = lply:GetActiveWeapon()
	if wep.Blur then return wep:Blur(x,y,w,z) end
end)

hook.Add("GetMotionBlurValues", "MotionBlurEffect", function( x, y, w, z)
	local blur = hook_Run("MotionBlur",x,y,w,z)
	if blur then
		x, y, w, z = blur[1], blur[2], blur[3], blur[4]
	end

	local explosionBlur = hg.GetExplosionMotionBlur and hg.GetExplosionMotionBlur() or 0
	if explosionBlur > 0 then
		return x, y, w - explosionBlur, z
	end

	if blur then return x, y, w, z end
end)

local TickInterval = engine.TickInterval

-- local hg.clamp = hg.hg.clamp

local lerpholdbreath = 1

local velocityAdd = Vector()
local velocityAddVel = Vector()
local walkLerped = 0
local walkTime = 0

local function cachedCameraBone(ent, boneName)
	if not IsValid(ent) then return nil end

	local model = ent:GetModel()
	if ent.ZCCameraBoneCacheModel ~= model then
		ent.ZCCameraBoneCacheModel = model
		ent.ZCCameraBoneCache = {}
	end

	local cache = ent.ZCCameraBoneCache
	local bone = cache[boneName]
	if bone == nil then
		bone = ent:LookupBone(boneName) or false
		cache[boneName] = bone
	end

	return bone ~= false and bone or nil
end

local function cachedCameraAttachment(ent, attachmentName)
	if not IsValid(ent) then return nil end

	local model = ent:GetModel()
	if ent.ZCCameraAttachmentCacheModel ~= model then
		ent.ZCCameraAttachmentCacheModel = model
		ent.ZCCameraAttachmentCache = {}
	end

	local cache = ent.ZCCameraAttachmentCache
	local attachment = cache[attachmentName]
	if attachment == nil then
		attachment = ent:LookupAttachment(attachmentName) or 0
		cache[attachmentName] = attachment
	end

	return attachment > 0 and attachment or nil
end

local function getCachedAttachmentData(ent, attachmentName)
	local attachment = cachedCameraAttachment(ent, attachmentName)
	if not attachment then return nil end

	return ent:GetAttachment(attachment)
end

local function isVortigauntModel(ent)
	return IsValid(ent) and string.lower(ent:GetModel() or "") == "models/player/vortigaunt.mdl"
end

local function getPreferredEyeAttachment(ent)
	local eye = getCachedAttachmentData(ent, "eyes")
	if not eye or not istable(eye) then return nil end

	if not isVortigauntModel(ent) then
		return eye
	end

	return {
		Pos = eye.Pos + eye.Ang:Forward() * 3 + eye.Ang:Up() * 3 + eye.Ang:Right() * 0,
		Ang = eye.Ang
	}
end

local function SetLocalFirstPersonHeadHidden(ply, hidden)
	if not IsValid(ply) or ply ~= LocalPlayer() or not ply.LookupBone then return end

	local bone = ply:LookupBone("ValveBiped.Bip01_Head1")
	if not bone then return end

	local scale = hidden and vecZero or vecFull
	local current = ply:GetManipulateBoneScale(bone)
	if current and current:IsEqualTol(scale, 0.001) then return end

	ply:ManipulateBoneScale(bone, scale)
	ply.ZC_FirstPersonHeadHidden = hidden or nil
end

local function RestoreLocalFirstPersonHead()
	local ply = LocalPlayer()
	if not IsValid(ply) or not ply.ZC_FirstPersonHeadHidden then return end

	SetLocalFirstPersonHeadHidden(ply, false)
end

hook.Add("Think", "ZC_RestoreLocalFirstPersonHead", function()
	local ply = LocalPlayer()
	if not IsValid(ply) or not ply.ZC_FirstPersonHeadHidden then return end
	if ply:Alive() and GetViewEntity() == ply then return end

	RestoreLocalFirstPersonHead()
end)

local lerped_ang = Angle(0,0,0)
function HGAddView(ply, origin, angles, velLen)
	if ply:Alive() then
		local ent = hg.GetCurrentCharacter(ply)
		local org = ply.organism or {}
		local pulse = org.pulse or 70
		local adrenaline = org.adrenaline or 0
		local temp = org.temperature or 36.6
		local o2 = org.o2 and org.o2[1] or 30
		local analgesia = org.analgesia or 0

		local wep = ply:GetActiveWeapon()
		local inSight = IsValid(wep) and wep.IsZoom and wep:IsZoom()

		--breathing_amount = breathing_amount + math.max((math.Clamp(pulse, 0, 80) / 120 / 30 + velLen / 100 - (30 - o2) / 3000), 0)
		local breathing_amount = math.sin((org.pulsethink or 0) + 0.8) * (math.max(((org.heartbeat or 0) / 120 - 1) * 0.05, 0) + math.Clamp((org.stamina and org.stamina[1] and (1 - math.min(1, org.stamina[1] / (org.stamina.max * 0.75))) or 1), 0, 0.5))
		--walk_amount = walk_amount + velLen / 100

		--[[camera_position_addition[1] = 0
		camera_position_addition[2] = 0
		camera_position_addition[3] = 0]]
		
		camera_position_addition[1] = 0
		camera_position_addition[2] = 0
		camera_position_addition[3] = (math.sin(breathing_amount + math.pi)) * 0.5

		local spineBone = ply.ZCSpineBoneCamera
		if spineBone == nil then
			spineBone = ply:LookupBone("ValveBiped.Bip01_Spine")
			ply.ZCSpineBoneCamera = spineBone or false
		end

		if spineBone and spineBone ~= false then
			local spineMatrix = ply:GetBoneMatrix(spineBone)
			if spineMatrix then
				local anga2 = spineMatrix:GetAngles()
				anga2:RotateAroundAxis(anga2:Right(), 90)
				camera_position_addition:Rotate(anga2)
			end
		end

		origin:Add(camera_position_addition)

		local ang = AngleRand(-0.1, 0.1) * math.Rand(0, math.min(adrenaline, 1)) / 1
		ang[1] = ang[1] + breathing_amount
		ang[3] = 0

		lerped_ang = LerpFT(0.2, lerped_ang, ang * (inSight and 1 or 1) * math.max(org.recoilmul or 1, 0.1))
		--local tmpmul = math.max(36.6 - temp, 0)
		--ang[1] = math.Rand(-tmpmul, tmpmul) / 155
		--ang[2] = math.Rand(-tmpmul, tmpmul) / 155
		--ang[3] = math.Rand(-adrenaline, adrenaline) / 15
		--angles:Add(ang)
		//ViewPunch2(ang * -0.05)
		--ply:SetEyeAngles(ply:EyeAngles() + lerped_ang * 0.1)
		//angles:Add(ang)
		//ViewPunch2(lerped_ang * 0.1)

		--[[if hg_realismcam:GetBool() then
			origin = origin + angle_difference_localvec2 * 100
		end]]

		local vel = ent:GetVelocity()
		local vellen = vel:Length()
	
		local vellenlerp = velocityAdd and velocityAdd:Length() or vellen
		
		walkLerped = LerpFT(0.1, walkLerped, ply:InVehicle() and 0 or vellenlerp * 100)
		
		local walk = math.Clamp(walkLerped / 100, 0, 1)
		
		walkTime = walkTime + walk * FrameTime() * 2 * game.GetTimeScale() * (ply:OnGround() and 1 or 0)
		
		velocityAddVel = LerpFT(0.9, velocityAddVel * 0.9, -vel * 0.1)
	
		velocityAdd = LerpFT(0.1, velocityAdd, velocityAddVel)
	
		if ply:IsSprinting() then
			walk = walk * 1
		end
	
		local huy = walkTime
		
		local x, y = math.cos(huy) * math.sin(huy) * walk * 1, math.sin(huy) * walk * 1
		local x2, y2 = math.cos(huy) * math.sin(huy) * walk + math.sin(huy + 0.25) * 0.25 * walk, math.sin(huy) * walk + math.cos(huy) * 0.25 * walk

		//angles[1] = angles[1] + x * 1
		//angles[2] = angles[2] + y * 1
		ViewPunch4(Angle(y2, x2, x2 * 50) * 0.0005 * (ishgweapon(wep) and 1.5 or 1))

		local music = hg.DynamicMusicV2.Player.GetTrack()

		if music then
			local layer = hg.DynamicMusicV2.Player.Layers[1] and hg.DynamicMusicV2.Player.Layers[1][2] or false

			if layer then
				local offset = music.Offset or 0
				local bpm = music.BPM or 140
				local intensity = 1 - ((layer:GetTime() - offset) / 60 * bpm)
				intensity = (intensity - math.Round(intensity)) % 1
				intensity = math.Clamp((intensity * 0.25 + 0.75), 0, 1)
				intensity = math.ease.InExpo(intensity) * 1
			
			--angles[1] = angles[1] + intensity * 1
			end
		end

		ply.xMove = x

		if(ply.MovementInertiaAddView)then
			angles = angles + ply.MovementInertiaAddView
			ply.MovementInertiaAddView.r = Lerp(FrameTime() * 5, ply.MovementInertiaAddView.r, 0)
			ply.MovementInertiaAddView.p = Lerp(FrameTime() * 5, ply.MovementInertiaAddView.p, 0)
		end
	else
		if(ply.MovementInertiaAddView)then
			ply.MovementInertiaAddView.r = 0
			ply.MovementInertiaAddView.p = 0
		end
	end

	local ply_override, origin_override, angles_override = hook.Run("HGAddView", ply, origin, angles)
	if origin_override ~= nil then
		origin, angles = origin_override, angles_override
	end
	
	return origin, angles
end

hook.Add("ShouldDrawLocalPlayer","drawlocalplayeralways",function(ply)
	--return true
end)
local materialsWheelDirve = {
	["dirt"] = true, ["sand"] = true, ["grass"] = true
}

LookX, LookY = 0, 0
local altlook = false

lerpfovadd = 0
local CalcView
local oldVechicleAng = Angle(0,0,0)
local viewOverride

local hg_thirdperson = ConVarExists("hg_thirdperson") and GetConVar("hg_thirdperson") or CreateConVar("hg_thirdperson", 0, FCVAR_REPLICATED, "Toggle third-person camera view", 0, 1)
local hg_legacycam = ConVarExists("hg_legacycam") and GetConVar("hg_legacycam") or CreateConVar("hg_legacycam", 0, FCVAR_REPLICATED, "Toggle legacy first-person camera view if hg_thirdperson is enabled", 0, 1)
local lerpasad = 0

hook.Remove("CalcView", "wac_air_calcview")
hook.Remove("CreateMove", "wac_cl_seatswitch_centerview")
//PrintTable(wac)

local lerpaim = 1
local hg_leancam_mul = ConVarExists("hg_leancam_mul") and GetConVar("hg_leancam_mul") or CreateClientConVar("hg_leancam_mul", "7", true, false, "Multiply first-person camera view leaning angle", -10, 10)
zooming = false
lerpfovadd2 = 0
local depFovPulseLerp = 0

concommand.Add("+hg_zoom",function()
	zooming = true
end)

concommand.Add("-hg_zoom",function()
	zooming = false
end)

concommand.Add("hg_zoom",function()
	zooming = not zooming
end)

surface.CreateFont(
	"BODYCAMFONT",
	{
		font = "VCR OSD Mono",
		size = ScreenScale(16),
		italic = true,
		weight = 1500
	}
)

local goProText = ""
local goProNameText = ""
hook.Add("HUDPaint", "HUDPaint_DrawABox", function() -- этот код старше вас, не судите строго
	local lply = LocalPlayer()
	if lply:Alive() and hg_gopro:GetBool() then
		local specPly = lply
		if not specPly:IsValid() then return end
		goProText = "GoPro #" .. math.Round(util.SharedRandom(specPly:SteamID(),1000,9999,1),0)
		goProNameText = specPly:GetName()
		local Text = goProText
		draw.DrawText(Text, "BODYCAMFONT", ScrW() * 0.905 + 2, ScrH() * 0.035 + 2, Color(0, 0, 0), TEXT_ALIGN_CENTER)
		draw.DrawText(Text, "BODYCAMFONT", ScrW() * 0.905, ScrH() * 0.035, Color(255, 255, 255), TEXT_ALIGN_CENTER)
		draw.RoundedBox(0, ScrW() * 0.85, ScrH() * 0.085, 50, 28, Color(0, 173, 255))
		draw.RoundedBox(0, ScrW() * 0.85 + 58, ScrH() * 0.085, 50, 28, Color(0, 173, 255))
		draw.RoundedBox(0, ScrW() * 0.85 + 58 * 2, ScrH() * 0.085, 50, 28, Color(0, 70, 103))
		draw.RoundedBox(0, ScrW() * 0.85 + 58 * 3, ScrH() * 0.085, 50, 28, color_white)
		Text = goProNameText
		draw.DrawText(Text, "BODYCAMFONT", ScrW() * 0.905 + 2, ScrH() * 0.11 + 2, Color(0, 0, 0), TEXT_ALIGN_CENTER)
		draw.DrawText(Text, "BODYCAMFONT", ScrW() * 0.905, ScrH() * 0.11, Color(255, 255, 255), TEXT_ALIGN_CENTER)
		DrawBloom(0.8, 1, 9, 9, 1, 1.2, 0.8, 0.8, 1.2)
		DrawSharpen(0.2, 1.2)
	end
end)

function GoProCam(ply, vec, ang, fov, znear, zfar)
	if not ply:Alive() then return end
	local allowGoPro = GetConVar("hg_allow_gopro")
	if allowGoPro and not allowGoPro:GetBool() then
		RunConsoleCommand("hg_gopro", "0")
		return
	end

	hg.cameraAtHead = true
	local eye = getPreferredEyeAttachment(hg.GetCurrentCharacter(ply))
	if not eye then return end
	local ang1 = eye.Ang + Angle(5, 2, 0)

	local x = hg_gopro_x:GetFloat()
	local y = hg_gopro_y:GetFloat()
	local z = hg_gopro_z:GetFloat()
	local org1 = eye.Pos + (eye.Ang:Up() * 6) + (eye.Ang:Forward() * -3) + (eye.Ang:Right() * 6.5)
	local allowGoProPos = GetConVar("hg_allow_gopro_pos")
	if allowGoProPos and allowGoProPos:GetBool() then
		org1 = org1 + Vector(x, y, z)
	end

	local view = {
		origin = org1,
		angles = ang1,
		fov = 110,
		drawviewer = true,
		znear = 0.7,
		zfar = zfar
	}

	return view
end

local hg_coolcamera = ConVarExists("hg_coolcamera") and GetConVar("hg_coolcamera") or CreateConVar("hg_coolcamera", 0, FCVAR_ARCHIVE + FCVAR_REPLICATED, "Cool camera movement", 0, 5)

local tpMode, tpTime, tpStart, tpFading = nil, 0, 0, false
local tpOrigin, tpAngles, tpFov = Vector(), Angle(), 90
local tpOffOrigin, tpOffAngles, tpOffFov = Vector(), Angle(), 0
local TP_FADE_TIME = 0.6
local TP_FADE_TIME_AIM = 0.25
local tpFadeTime = TP_FADE_TIME
local tpForceFirst = false

function hg.ThirdPersonActive()
	return hg_thirdperson:GetBool() and not tpForceFirst
end

local function updateForceFirst(ply)
	local wep = IsValid(ply) and ply:GetActiveWeapon()
	tpForceFirst = hg_thirdperson:GetBool()
		and IsValid(wep) and ishgweapon(wep) and wep.GetTrace ~= nil
		and input.IsMouseDown(MOUSE_MIDDLE)
		and not vgui.CursorVisible() and not gui.IsGameUIVisible()
end

hook.Add("CreateMove", "hg_tp_forceaim", function(cmd)
	if tpForceFirst then
		cmd:SetButtons(bit.bor(cmd:GetButtons(), IN_ATTACK2))
	end
end)

hook.Add("HUDPaint", "hg_tp_aimcircle", function()
	if not hg.ThirdPersonActive() then return end

	local lply = LocalPlayer()
	if not IsValid(lply) or not lply:Alive() then return end

	local wep = lply:GetActiveWeapon()
	if not IsValid(wep) or not ishgweapon(wep) or not wep.GetTrace then return end
	if not IsAimingNoScope(lply) then return end

	local tr = wep:GetTrace(true)
	if not tr or not tr.HitPos then return end

	local p = tr.HitPos:ToScreen()
	if not p.visible then return end

	surface.DrawCircle(p.x, p.y, 7, 0, 0, 0, 200)
	surface.DrawCircle(p.x, p.y, 6, 255, 255, 255, 255)
end)

local TP_AIM_RANGE = 8000
local TP_AIM_MAX_ANGLE = 30
local TP_AIM_SPEED = 14
local tpAimPitch, tpAimYaw = 0, 0

local function getTPAimPoint(ply)
	local wep = ply:GetActiveWeapon()
	local char = hg.GetCurrentCharacter(ply)
	local start, dir, filter

	if IsValid(wep) and wep.ishgwep and wep.GetTrace and not wep.ismelee and not (wep.IsSprinting and wep:IsSprinting()) then
		local pos, ang = wep:GetTrace(true, nil, nil, true)
		if isvector(pos) and isangle(ang) then
			if wep.GetShotAng then ang = wep:GetShotAng(ang) or ang end
			start, dir = pos, ang:Forward()
			filter = wep.GetTraceFilter and wep:GetTraceFilter(ply, wep:GetWeaponEntity()) or {wep, ply}
		end
	end

	if not start then
		start = hg.eye(ply, 10, char)
		if not isvector(start) then start = ply:EyePos() end
		dir = ply:GetAimVector()
		filter = {ply, char, ply.OldRagdoll}
	end

	return util.TraceLine({start = start, endpos = start + dir * TP_AIM_RANGE, filter = filter}).HitPos
end

function hg.TPAimView(ply, view)
	local rel = WorldToLocal(getTPAimPoint(ply), angle_zero, view.origin, view.angles)
	local yaw = math.deg(math.atan2(rel.y, rel.x))
	local pitch = math.deg(math.atan2(rel.z, math.sqrt(rel.x * rel.x + rel.y * rel.y)))
	local frac = 1 - math.exp(-TP_AIM_SPEED * FrameTime())

	tpAimYaw = Lerp(frac, tpAimYaw, math.Clamp(yaw, -TP_AIM_MAX_ANGLE, TP_AIM_MAX_ANGLE))
	tpAimPitch = Lerp(frac, tpAimPitch, math.Clamp(pitch, -TP_AIM_MAX_ANGLE, TP_AIM_MAX_ANGLE))

	local angles = Angle(view.angles.p, view.angles.y, view.angles.r)
	angles:RotateAroundAxis(angles:Up(), tpAimYaw)
	angles:RotateAroundAxis(angles:Right(), tpAimPitch)
	view.angles = angles
end

function hg.TPSmooth(mode, view)
	local now = RealTime()

	if tpMode ~= mode and now - tpTime < 0.25 then
		tpFadeTime = (mode == "fp" or tpMode == "fp") and TP_FADE_TIME_AIM or TP_FADE_TIME
		tpOffOrigin:Set(tpOrigin)
		tpOffOrigin:Sub(view.origin)
		tpOffAngles.p = math.AngleDifference(tpAngles.p, view.angles.p)
		tpOffAngles.y = math.AngleDifference(tpAngles.y, view.angles.y)
		tpOffAngles.r = math.AngleDifference(tpAngles.r, view.angles.r)
		tpOffFov = tpFov - view.fov
		tpStart = now
		tpFading = true
	end

	tpMode = mode
	tpTime = now

	if tpFading then
		local frac = math.Clamp((now - tpStart) / tpFadeTime, 0, 1)

		if frac >= 1 then
			tpFading = false
		else
			local w = 1 - frac * frac * (3 - 2 * frac)
			view.origin = view.origin + tpOffOrigin * w
			view.angles = Angle(
				view.angles.p + tpOffAngles.p * w,
				view.angles.y + tpOffAngles.y * w,
				view.angles.r + tpOffAngles.r * w
			)
			view.fov = view.fov + tpOffFov * w
		end
	end

	tpOrigin:Set(view.origin)
	tpAngles:Set(view.angles)
	tpFov = view.fov

	return view
end
-- Сделайте чтобы локальный игрок рендерился всегда, у меня не вышло
CalcView = function(ply, origin, angles, fov, znear, zfar)
	hg.cameraAtHead = false
	if g_VR and g_VR.active then return end
	if GetViewEntity() ~= (ply or LocalPlayer()) then return end

	local view = {
		["origin"] = origin,
		["angles"] = angles,
		["fov"] = fov,
		["znear"] = znear,
		["zfar"] = zfar,
		["drawviewer"] = false,
	}

	if drive.CalcView(ply, view) then return view end

	local rlEnt = hg.GetCurrentCharacter(ply)
	lerpfovadd = LerpFT(0.01, lerpfovadd, (ply:IsSprinting() and rlEnt == ply and rlEnt:GetVelocity():LengthSqr() > 1500 and 10 or 0) - ( ply.organism and (ply.organism and (((ply.organism.immobilization or 0) / 4) - (ply.organism.adrenaline or 0) * 5 - (ply.organism.noradrenaline or 0) * 15)) or 0) / 2 - (ply.hgFovPinch or 0))
	lerpfovadd2 = LerpFT(0.1, lerpfovadd2, zooming and -25 or 0)

	fov = hg_fov:GetInt()
	
	if not IsValid(ply) then return end
	updateForceFirst(ply)
	//do return end

	--print(ply, ply.FakeRagdoll, ply:GetNWEntity("FakeRagdoll"))
	
	if LocalPlayer().lean and math.abs(LocalPlayer().lean) < 0.01 then
		oldlean = 0
		lean_lerp = 0
	end

	--angles.roll = (turned and 180 or 0) + lean_lerp * 10

	local vpang = GetViewPunchAngles2() + GetViewPunchAngles3()
	vpang[3] = 0



	if IsValid(follow) then
		return hg.CalcViewFake(ply, origin, angles, fov, znear, zfar)
	end
	if ply:InVehicle() then
		ply.lockcamera = false//true
	else
		ply.lockcamera = false
	end

	lply = IsValid(lply) and lply or LocalPlayer()
	if not ply:Alive() and not follow then
		if lply:GetNWInt("viewmode",0) == 1 then
			local spectView = hook.Run("HG_CalcView", lply, origin, angles, fov, znear, zfar)
			if spectView then return spectView end

			ply = lply:GetNWEntity("spect",NULL)
			
			if IsValid(ply) then
				origin = ply:EyePos()
				angles = ply:EyeAngles()
				--lply:SetEyeAngles(ply:EyeAngles())
			end
		else
			return hook.Run("HG_CalcView", lply, origin, angles, fov, znear, zfar)
		end
	end

	if not IsValid(ply) or not ply.LookupBone then return end
	
	if not ply.GetAimVector then return end

	local firstPerson = GetViewEntity() == lply
	local hideLocalHead = firstPerson and ply == lply and ply:Alive() and (not hg.ThirdPersonActive() or hg_legacycam:GetBool())
	SetLocalFirstPersonHeadHidden(lply, hideLocalHead)

	local fova = {0}
	hook.Run("HG_CalcView", ply, origin, angles, fova, znear, zfar)
	
	if not firstPerson then return end
	
	att = getPreferredEyeAttachment(ply)
	if not att or not istable(att) then return end

	local ikHeadOffset = hg.GetIKHeadOffset and hg.GetIKHeadOffset(ply)
	if ikHeadOffset then att.Pos = att.Pos + ikHeadOffset end

	--ply:SetupBones()
	--selfdraw = true
	--ply:DrawModel()
	--selfdraw = nil
	//hg.DoTPIK(lply, lply)
	local tr, hullcheck, headm = hg.eyeTrace(ply, 10, ply, att.Ang, att.Pos)
	
	--[[if hg_realismcam:GetBool() and ishgweapon(ply:GetActiveWeapon()) then
		tr = hg.torsoTrace(ply)
		local huy = angles[3]
		angles = tr.Normal:Angle()
		angles[3] = huy
		local att = ply:GetAttachment(ply:LookupAttachment("eyes"))
		angles = LerpAngle(0.5, angles, att.Ang)
	end]]

	local eyePos = tr.StartPos
	local vehicle = ply:GetVehicle()
	local vehiclebase = ply.GetSimfphys and ply:GetSimfphys() or nil
	local BadSurfaceDrive = false
	local vel = ply:GetMoveType() ~= MOVETYPE_NOCLIP and ( ( ply:InVehicle() and -vehicle:GetVelocity() or -ply:GetVelocity()) / (ply:InVehicle() and (BadSurfaceDrive and 150 or 550) or 200)) or vector_origin

	//local ent = tr.Entity
	//if IsValid(ent) then
	//	debugoverlay.Line(ent:GetPos(), ent:GetPos() + ent:GetAngles():Forward() * 102, 1, color_white, false)
	//end

	if IsValid(vehicle) then
		if IsValid(vehiclebase) then
			vehicle = vehiclebase
		end
		local tr = util.TraceLine( {
			start = vehicle:GetPos(),
			endpos = vehicle:GetPos() + vector_up * -75,
			mask = MASK_SOLID_BRUSHONLY,
		} )
		local surfaces = util.GetSurfacePropName( tr.SurfaceProps )
		if materialsWheelDirve[surfaces] then
			BadSurfaceDrive = true
		end
		local angPunch = vehicle:GetAngles()
		--oldVechicleAng = angPunch
		angPunch:Sub(oldVechicleAng)
		angPunch:Normalize()
		angPunch:Div(5) -- Ставьте это на 1 чтобы врубить блевота мод
		
		--print(angPunch)
		local PunchFinal = -angPunch
		--print(PunchFinal)
		ViewPunch2(PunchFinal)
		ViewPunch(PunchFinal)
		oldVechicleAng = vehicle:GetAngles()
		--oldVechicleAng:Normalize()
		vel = vehicle:GetVelocity() / (BadSurfaceDrive and 350 or 550)
	end

	local velLen = vel:Length()
	--print()
	ViewPunch(AngleRand(-1,1) * velLen / (BadSurfaceDrive and 5 or 50))

	eyePos:Add(VectorRand() * ( (ply:InVehicle() or velLen > 2) and (velLen +( ply:InVehicle() and 0 or - 2)) / (ply:InVehicle() and 50 or 10) or 0))
	hg.clamp(vel, limit)
	angles = ply:InVehicle() and ply:GetAimVector():AngleEx(vehicle:GetUp()) or angles

	--angles = angles + Angle(LookY,-LookX,0)
	
	hg.cam_things(ply,view,angles)
	--print(ply:EyeAngles())
	if not RENDERSCENE then
		--[[local CamControl = hook.Run("HG_CalcView",ply, origin, angles, fov, znear, zfar)
		if CamControl ~= nil then
			return CamControl
		end]]

		local HuyControl = (zb and zb.OverrideCalcView) and zb.OverrideCalcView(ply, origin, angles, fov, znear, zfar)
		if HuyControl ~= nil then
			return HuyControl
		end
	end

	--local angle = tr.Normal:Angle()
	--angle[3] = angles[3]

	if hg.ThirdPersonActive() then
		if not ply.lean then ply.lean = 0 end
		lerpaim = 1
		leanmul1 = ((ply.lean < 0 and ply.lean * 2.2 or 0) + 1)
		leanmul2 = ((ply.lean > 0 and ply.lean * 1.2 or 0) + 1)
		origin = origin + (angles:Forward() * -50 + angles:Right() * 18 * leanmul1 * leanmul2 + angles:Up() * 4) * ply:GetModelScale()
		view = hook.Run("Camera", ply, view.origin, view.angles, view, vector_origin) or view
		lerpasad = Lerp(0.1, lerpasad, ((IsAimingNoScope(ply) or hg_legacycam:GetBool()) and 0.001 or 1))

		local trace = util.TraceLine({
			start = ply:GetShootPos(),
			endpos = origin,
			filter = ply,
			mask = MASK_SOLID_BRUSHONLY
		})
		
		if trace.Hit then
			origin = trace.HitPos - (origin - ply:GetShootPos()):GetNormalized() * 5
		end

		view.origin = origin
		view.angles = angles
		view.drawviewer = true
		view.fov = 50 + lerpfovadd + lerpfovadd2 + (lerpaim * 30)
		view.znear = 0.7
		if ply == lply and ply:Alive() and not ply:InVehicle() then hg.TPAimView(ply, view) end
		return hg.TPSmooth("stand", view)
	end

	view.znear = 1
	view.zfar = zfar
	view.fov = math.Clamp(hg_fov:GetFloat(),75,100) + fova[1] + lerpfovadd + lerpfovadd2
	view.drawviewer = true--not hullcheck.Hit
	view.origin = origin
	view.angles = angles

	--local fixVal = math.min(math.max(angles[1] -30,0),40)/40
	--fixLerp = LerpFT(.4,fixLerp, fixVal)
	--local fixBlinkingModel = angles:Forward() * (-8 * fixLerp) + angles:Up()* (2 * fixLerp)
	--eyePos:Add( fixBlinkingModel )

	--view.fov = view.fov - 10 * fixVal
	
	if !(ply:InVehicle() and hg.NoCameraInCar(ply:GetVehicle())) then
		result = hook_Run("Camera", ply, eyePos, angles, view, velLen * 200)
	end

	--if not RENDERSCENE then
	view.origin, view.angles = HGAddView(ply, view.origin, view.angles, velLen)
	--end
	
	realangle = realangle or lply:EyeAngles()

	if GetCoolCameraBool() then
		view.angles = realangle + GetViewPunchAngles() * 0.4 + vpang
		view.angles[3] = view.angles[3] - GetViewPunchAngles4()[3]
		angles = view.angles
	end

	view.angles:RotateAroundAxis(view.angles:Up(),-LookX)
	view.angles:RotateAroundAxis(view.angles:Right(),-LookY)
	--[[if lply:InVehicle() then
		local FPersPos =  lply:GetAttachment(lply:LookupAttachment( "eyes" ))
		view.origin = FPersPos.Pos
		view.angles = FPersPos.Ang
		return view
	end--]]
	if hg_gopro:GetBool() then
		local vpangs = GetAllViewPunchAngles()
		local anglegopro = Angle(0, vpangs[1], -vpangs[2]) * 1--Angle(vpangs[2], -vpangs[1], vpangs[3])
		anglegopro[2] = anglegopro[2] + math.sin(CurTime() * 2) * math.cos(CurTime() * 1) * 2
		anglegopro[1] = anglegopro[1] + math.cos(CurTime() * 1) * math.sin(CurTime() * 1.25) * 3
		
		hg.bone.Set(ply, "head", vector_origin, anglegopro, "gopro")
		return GoProCam(ply, origin, angles, fov, znear, zfar) or view
	end

	if result == view then
		hg.cameraAtHead = true
		traceBuilder.start = origin
		traceBuilder.endpos = view.origin
		local trace = hg.hullCheck(ply:EyePos() - vector_up * 10,view.origin,ply)
		view.origin = trace.HitPos
		
		view.angles:Add(-vpang)
		view.angles[3] = view.angles[3] + GetViewPunchAngles4()[3]
		if hg_thirdperson:GetBool() then hg.TPSmooth("fp", view) end
		hook_Run("PostHGCalcView", ply, view)
		return view
	end

	view.origin = eyePos
	view.angles = angles

	hg.cameraAtHead = true

	view.angles:Add(-vpang)
	view.angles[3] = view.angles[3] + GetViewPunchAngles4()[3]

	if hg_thirdperson:GetBool() then hg.TPSmooth("fp", view) end

	wep = ply:GetActiveWeapon()
	if IsValid(wep) and whitelist[wep:GetClass()] then return end
	result = hook_Run("PostPostHGCalcView", ply, view)
	if result then
		return result
	end

	return view
end

local angleZero = Angle(0,0,0)
local torsoOld

function hg.cam_things(ply, view, angles)
	local wep = ply:GetActiveWeapon()
	local eyeAngs = ply:EyeAngles()
	eyeAngs[3] = 0
	local oldviewa = oldview or view
	local ent = hg.GetCurrentCharacter(ply)
	if not IsValid(ent) then return end
	local spineBone = cachedCameraBone(ent, "ValveBiped.Bip01_Spine")
	if not spineBone then return end
	local spineMatrix = ent:GetBoneMatrix(spineBone)
	if not spineMatrix then return end
	local torso = spineMatrix:GetAngles()
	--local oldorigin = originnew or ply:EyePos()
	oldviewa = not ply:Alive() and view or oldviewa
	
	local different, _ = WorldToLocal(eyeAngs:Forward(), angle_zero, (eyeAnglesOld or eyeAngs):Forward(), angle_zero)
	local different2, _ = WorldToLocal(torso:Forward(), angle_zero, (torsoOld or torso):Forward(), angle_zero)
	local _, localAng = WorldToLocal(vector_origin, eyeAngs, vector_origin, eyeAnglesOld or eyeAngs)

	torsoOld = torso

	local fthuy = ftlerped * 150 * game.GetTimeScale()--hg.FrameTimeClamped() * 300
	fthuy = math.max(0.0001, fthuy) -- WHAT IF...
	
	angle_difference_localvec = LerpVectorFT(0.08, angle_difference_localvec, -different / (fthuy))
	angle_difference_localvec2 = LerpVectorFT(0.08, angle_difference_localvec2, -different2 / (fthuy))
	angle_difference = LerpAngleFT(0.08, angle_difference, localAng * 2 / (fthuy))
	angle_difference2 = LerpAngleFT(0.1, angle_difference2, localAng * 2 / (fthuy))
	local vela = -(hg.GetCurrentCharacter(ply):GetVelocity() / 50)
	position_difference = LerpVectorFT(0.15, position_difference, vela)
	position_difference2 = LerpVectorFT(0.05, position_difference2, vela)
	position_difference23 = ply:EyeAngles():Right() * math.Clamp(position_difference2:Dot(ply:EyeAngles():Right()), -4, 4) + ply:EyeAngles():Up() * math.Clamp(position_difference2:Dot(ply:EyeAngles():Up()), -4, 4)
	--if hg.GetCurrentCharacter(ply) ~= ply then position_difference:Zero() end

	table.CopyFromTo(view, oldview)
	--originnew = ply:GetPos()

	position_difference3[1] = 0
	position_difference3[3] = 0
	position_difference3[2] = position_difference:Dot(eyeAngs:Right())-- * (fthuy)
	
	hg.clamp(position_difference, 2)
	hg.clamp(position_difference3, 5)
	hg.clamp(angle_difference_localvec, 10)
	hg.clamp(angle_difference, 10)
	hg.clamp(angle_difference2, 10)
	
	if not hg.KeyDown(ply, IN_SPEED) then
		offsetView[1] = math_Clamp(offsetView[1] - angle_difference2[1] / 18, -2, 2)
		offsetView[2] = math_Clamp(offsetView[2] - angle_difference2[2] / 18, -4, 4)
	end

	offsetView = LerpFT(0.001,offsetView,angleZero)

	eyeAnglesOld = eyeAngs
	local position_differencedot = position_difference:Dot(angles:Right()) * 2
	angles[3] = angles[3] - angle_difference[2] * 0.5
	--angles[3] = angles[3] - position_differencedot
	angles[3] = angles[3] - (lean_lerp or 0) * hg_leancam_mul:GetInt()
end

concommand.Add("+altlook",function()
	altlook = true
end)
concommand.Add("-altlook",function()
	altlook = false
end)

local MaxLookX,MinLookX = 55,-55 
local MaxLookY,MinLookY = 45,-45

hook.Add( "HG.InputMouseApply", "FreezeTurning", function( tbl )

	MaxLookX,MinLookX = hg.MaxLookX or MaxLookX, hg.MinLookX or MinLookX
	MaxLookY,MinLookY = hg.MaxLookY or MaxLookY, hg.MinLookY or MinLookY

	if not altlook then
		LookY = LerpFT(0.1, LookY, 0)
		LookY = math.abs(LookY) > 0.01 and LookY or 0
		LookX = LerpFT(0.1, LookX, 0)
		LookX = math.abs(LookX) > 0.01 and LookX or 0
	end
	
	if altlook and LocalPlayer():Alive() then
		LookX = math.Clamp(LookX + tbl.x * 0.015, MinLookX, MaxLookX)
    	LookY = math.Clamp(LookY + tbl.y * 0.015, MinLookY, MaxLookY)
		
		tbl.x = 0
		tbl.y = 0
	end

end )

local hg_norenderoverride = ConVarExists("hg_norenderoverride") and GetConVar("hg_norenderoverride") or CreateClientConVar("hg_norenderoverride", 0, true, false, "if you have lags you can try turning that on", 0, 1)

hg.CalcView = CalcView
hook.Add("CalcView", "homigrad-view", function(ply, origin, angles, fov, znear, zfar)
	local viewa = viewOverride
	viewOverride = nil
	if viewa then return viewa end

	if not hg_norenderoverride:GetBool() or ply ~= LocalPlayer() then
		return CalcView(ply, origin, angles, fov, znear, zfar)
	end

	local view = CalcView(ply, ply:EyePos(), ply:EyeAngles(), fov, znear, zfar)
	if view and hg.ApplyScreenShakes then hg.ApplyScreenShakes(view, ply, IsValid(follow)) end

	return view
end)

local hook_Run = hook.Run
local render_RenderView = render.RenderView
local renderView = {
	x = 0,
	y = 0,
	drawhud = true,
	drawviewmodel = true,
	dopostprocess = true,
	drawmonitors = false,
	fov = 100
}
local fliprt = GetRenderTarget( "fb_flipped", ScrW(), ScrH(), false )
local fliprtmat = CreateMaterial(
    "fliprtmat",
    "UnlitGeneric",
    {
        [ '$basetexture' ] = fliprt,
        [ '$basetexturetransform' ] = "center .5 .5 scale -1 1 rotate 0 translate 0 0",
    }
)

local mapswithfog = { -- Надо от сервер сайда сделать...
	--["gm_freespace_09_super_extended_night"] = 5500,
	--["gm_white_forest_countryside"] = 6000,
	--["gm_york_remaster"] = 9500,
	--["gm_city_of_silence"] = 1500,
	----["gm_construct"] = 8000,
	--["gm_fork"] = 9500,
	--["rp_zapolye_v2"] = 7500
}
--GlobalRenderOverideTickOFF = true
local zfar = mapswithfog[game.GetMap()] or 0
local map = game.GetMap()
local entmeta = FindMetaTable("Entity")
local eyepos = entmeta.EyePos
local eyeangles = entmeta.EyeAngles
local fLPly = LocalPlayer
local IsValid = IsValid
local renderingScene = false

local function renderscene(pos, angle, fov)
	if renderSceneActive or RENDERSCENE then return end
	lply = IsValid(lply) and lply or fLPly()
	if not IsValid(lply) then return end
	
	pos = eyepos(lply)
	angle = eyeangles(lply)
	local view = CalcView(lply, pos, angle, fov)
	viewOverride = view
	
	if not view then return end
	if not isvector(view.origin) or not isangle(view.angles) then return end
	if hg.ApplyScreenShakes then hg.ApplyScreenShakes(view, lply, IsValid(follow)) end

	--hook.Run("HG_RenderScene", pos, angle, fov)

	local scrw, scrh = ScrW(), ScrH()
	renderView.w = scrw
	renderView.h = scrh
	local aspect = scrh > 0 and (scrw / scrh) or 1
	local viewFov = math.Clamp(tonumber(view.fov) or tonumber(fov) or 90, 20, 150)
	renderView.fov = math.Clamp(math.deg(2 * math.atan(math.tan(math.rad(viewFov) * 0.5) * aspect * 0.75)), 20, 150)
	renderView.aspectratio = aspect
	renderView.origin = view.origin
	renderView.angles = view.angles
	if isvector(renderView.origin) and isangle(renderView.angles) then
		hg.LastMainRenderView = {
			x = renderView.x or 0,
			y = renderView.y or 0,
			w = renderView.w,
			h = renderView.h,
			fov = renderView.fov,
			aspectratio = renderView.w / renderView.h,
			origin = Vector(renderView.origin.x, renderView.origin.y, renderView.origin.z),
			angles = Angle(renderView.angles.p, renderView.angles.y, renderView.angles.r),
		}
	end
	if mapswithfog[map] then
		renderView.zfar = zfar
	end
	//local cur = hg.GetCurrentCharacter(lply)
	//if cur == lply then hg.renderOverride(cur, lply) end

	lply.norender = true
	local ok, result = pcall(render_RenderView, renderView)
	lply.norender = nil
	
	if not ok then
		ErrorNoHaltWithStack(tostring(result))
		return
	end

	return true
end


local function updateRenderSceneHook()
	if hg_norenderoverride:GetBool() then
		hook.Remove("RenderScene", "jopa")
		viewOverride = nil
		hg.LastMainRenderView = nil
	else
		hook.Add("RenderScene", "jopa", renderscene)
	end
end
cvars.AddChangeCallback("hg_norenderoverride", function() updateRenderSceneHook() end, "cl_camera_norenderoverride")
updateRenderSceneHook()

local vector_zero = Vector(0,0,0)
net.Receive("LookAway",function()
	local ply = net.ReadEntity()
	local LookX = net.ReadFloat()
	local LookY = net.ReadFloat()
	-- THE MOST TERRRRIBLE EXPPPLOIT EVERRR IS FFFRIXED!!!!!!!!!! :3 -w-
	ply.LookX1 = math.Clamp(LookX,MinLookX,MaxLookX)
	ply.LookY1 = math.Clamp(LookY,MinLookY,MaxLookY)
	ply.LastLookSend = CurTime()
end)

local angle_use = Angle(0,0,0)
hook.Add("Bones","HeadTurnAway",function(ply)
	if (ply.head_netsendtime or 0) < CurTime() and ply == LocalPlayer() and (hg.IsChanged(LookX, "LookX") or hg.IsChanged(LookY, "LookY")) then
		ply.head_netsendtime = CurTime() + 0.1
		
		net.Start("LookAway", true)
			net.WriteFloat(LookX)
			net.WriteFloat(LookY)
		net.SendToServer()
	end

	local lply = ply == LocalPlayer()

	if not lply and ((ply.LastLookSend or 0) + 1) < CurTime() then
		ply.LookX = nil
		ply.LookY = nil
	end

	ply.LookX = Lerp(0.1, ply.LookX or 0, lply and LookX or ply.LookX1 or 0)
	ply.LookY = Lerp(0.1, ply.LookY or 0, lply and LookY or ply.LookY1 or 0)

	local angle = angle_use
	angle[2] = -(ply.LookY or 0) * 0.6
	angle[3] = -(ply.LookX or 0) * 0.6

	if !angle:IsEqualTol(angle_zero, 0.01) then
		hg.bone.Set(ply, "head", vector_origin, angle, "headturn")
	end
end)

local n = 35
local color = Color(render.GetFogColor())
local fogcolor = Color(render.GetFogColor())
local tbl = {}
local function DrawFog(bDepth, bSkybox)
	if not mapswithfog[map] then return end
	--if ( bSkybox ) then return end

	render.SetColorMaterial()

	local view = render.GetViewSetup()
	local pos = view.origin
	local ang = view.angles

	zfar = LerpFT(0.005, zfar, not util.IsSkyboxVisibleFromPoint( pos ) and 15000 or mapswithfog[map])

	local zfar = zfar-(mapswithfog[map]/2.5)
	for i = 1, n do
		tbl[i] = tbl[i] or ColorAlpha(color, (i/n) * 110 )
		--tbl[i]["r"] = fogcolor["r"]
		--tbl[i]["g"] = fogcolor["g"]
		--tbl[i]["b"] = fogcolor["b"]
		render.DrawSphere( pos, -(zfar+((i-1)*(n))), 15, 15, tbl[i] )
	end
	--local clr1, clr2, clr3 = render.GetFogColor()
	--fogcolor["r"] = clr1
	--fogcolor["g"] = clr2
	--fogcolor["b"] = clr3
end
hook.Add( "PreDrawTranslucentRenderables", "FPS_Fog", function( bDepth, bSkybox )
	DrawFog(bDepth, bSkybox)
end )

--hook.Add( "PreDrawOpaqueRenderables", "FPS_Fog", function( bDepth, bSkybox )
--	--DrawFog(bDepth, bSkybox)
--end )

local hg_aimbeam = ConVarExists("hg_aimbeam") and GetConVar("hg_aimbeam") or CreateClientConVar("hg_aimbeam", "0", true, false, "Draw debug aim beams (eye aim vs camera view)", 0, 1)
local hg_aimbeam_len = ConVarExists("hg_aimbeam_len") and GetConVar("hg_aimbeam_len") or CreateClientConVar("hg_aimbeam_len", "20000", true, false, "Aim beam length", 100, 100000)

local aimbeam_eye = Color(0, 220, 0)
local aimbeam_cam = Color(255, 40, 40)
local aimbeam_mark = Color(255, 255, 0)

local function DrawAimBeams()
	local view = render.GetViewSetup()
	if not view or not view.angles then return end

	local len = hg_aimbeam_len:GetInt()
	local eyeStart = LocalPlayer():EyePos()
	local eyeEnd = eyeStart + LocalPlayer():GetAimVector() * len
	local camStart = view.origin or eyeStart
	local camEnd = camStart + view.angles:Forward() * len

	render.DrawLine(eyeStart, eyeEnd, aimbeam_eye, true)
	render.DrawLine(camStart, camEnd, aimbeam_cam, true)
	render.DrawLine(eyeEnd, camEnd, aimbeam_mark, true)

	local mark = 20
	render.DrawLine(eyeEnd - Vector(mark, mark, mark), eyeEnd + Vector(mark, mark, mark), aimbeam_eye, true)
	render.DrawLine(camEnd - Vector(mark, mark, mark), camEnd + Vector(mark, mark, mark), aimbeam_cam, true)
end

hook.Add("PostDrawTranslucentRenderables", "hg_aimbeam", function(bDepth, bSkybox)
	if bSkybox or not hg_aimbeam:GetBool() then return end
	DrawAimBeams()
end)

hook.Add("PostDrawOpaqueRenderables", "hg_aimbeam_opaque", function(bDepth, bSkybox)
	if bSkybox or not hg_aimbeam:GetBool() then return end
	DrawAimBeams()
end)

cvars.AddChangeCallback("hg_aimbeam", function(name, old, new)
	if tonumber(new) == 1 then
		LocalPlayer():PrintMessage(HUD_PRINTTALK, "[aimbeam] enabled, len " .. hg_aimbeam_len:GetInt() .. " | green=GetAimVector red=view.angles")
	end
end, "hg_aimbeam_cb")

hook.Add("HUDPaint", "hg_aimbeam_measure", function()
	if not hg_aimbeam:GetBool() then return end

	local view = render.GetViewSetup()
	if not view or not view.angles then return end

	local diff = LocalPlayer():GetAimVector():Angle() - view.angles
	diff.p = math.NormalizeAngle(diff.p)
	diff.y = math.NormalizeAngle(diff.y)
	diff.r = 0

	draw.SimpleText(
		"aim off: pitch " .. string.format("%.2f", diff.p) .. "  yaw " .. string.format("%.2f", diff.y) .. " deg   (green=GetAimVector, red=view.angles)",
		"Default",
		10,
		ScrH() - 26,
		Color(255, 255, 255)
	)
end)
