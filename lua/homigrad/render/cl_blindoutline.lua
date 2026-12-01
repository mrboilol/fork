local shaderMat = Material("effects/shaders/zb_blind")
local sceneRT, edgeRT, solidMat, addMat
local rtWidth, rtHeight
local wantedFrame = -10
local sceneFrame = -10
local edgeFrame = -10

local DARKNESS_START = 0.5
local DARKNESS_FULL = 0.85
local RAMP_SLICES = 16

local function createTarget(name, w, h)
	return GetRenderTargetEx(name .. w .. "x" .. h, w, h, RT_SIZE_LITERAL, MATERIAL_RT_DEPTH_NONE, bit.bor(4, 8), 0, IMAGE_FORMAT_BGRA8888)
end

local function createDisplayMaterial(name, additive)
	local mat = CreateMaterial(name, "UnlitGeneric", {
		["$basetexture"] = "color/white",
		["$vertexcolor"] = 1,
		["$vertexalpha"] = 1,
		["$translucent"] = 1,
		["$additive"] = additive and 1 or 0,
		["$ignorez"] = 1,
	})
	mat:SetTexture("$basetexture", edgeRT)
	return mat
end

local function ensureTargets()
	local w, h = ScrW(), ScrH()
	if w == rtWidth and h == rtHeight then return end
	rtWidth, rtHeight = w, h
	sceneRT = createTarget("hg_blind_scene", w, h)
	edgeRT = createTarget("hg_blind_edges", w, h)
	solidMat = createDisplayMaterial("hg_blind_solid" .. w .. "x" .. h, false)
	addMat = createDisplayMaterial("hg_blind_add" .. w .. "x" .. h, true)
	sceneFrame, edgeFrame = -10, -10
end

hook.Add("PreDrawTranslucentRenderables", "HG_BlindSceneCapture", function(drawingDepth, drawingSkybox, drawing3DSkybox)
	if drawingDepth or drawingSkybox or drawing3DSkybox or RENDERING_SCOPE then return end
	if FrameNumber() - wantedFrame > 2 or render.GetRenderTarget() ~= nil then return end
	ensureTargets()
	render.CopyRenderTargetToTexture(sceneRT)
	sceneFrame = FrameNumber()
end)

local function updateEdges()
	local frame = FrameNumber()
	wantedFrame = frame
	ensureTargets()
	if sceneFrame ~= frame then return false end
	if edgeFrame == frame then return true end
	edgeFrame = frame

	shaderMat:SetTexture("$basetexture", sceneRT)
	shaderMat:SetFloat("$c0_x", 5)
	shaderMat:SetFloat("$c0_y", CurTime())
	shaderMat:SetFloat("$c0_z", 0)

	render.PushRenderTarget(edgeRT)
	render.SetMaterial(shaderMat)
	render.DrawScreenQuad()
	render.PopRenderTarget()
	return true
end

local function drawColumn(from, to, alpha)
	local left, right = math.floor(rtWidth * from), math.floor(rtWidth * to)
	surface.SetDrawColor(255, 255, 255, alpha)
	surface.DrawTexturedRectUV(left, 0, right - left, rtHeight, left / rtWidth, 0, right / rtWidth, 1)
end

local function drawRamp(from, to, fromAlpha, toAlpha)
	local step = (to - from) / RAMP_SLICES
	for i = 0, RAMP_SLICES - 1 do
		drawColumn(from + step * i, from + step * (i + 1), Lerp((i + 0.5) / RAMP_SLICES, fromAlpha, toAlpha))
	end
end

function hg.DrawBlindEyes(eyesmode)
	local ready = updateEdges()
	if ready then
		surface.SetMaterial(solidMat)
	elseif eyesmode == 0 then
		surface.SetDrawColor(0, 0, 0, 255)
		surface.DrawRect(0, 0, ScrW(), ScrH())
		surface.SetDrawColor(255, 255, 255, 255)
		return
	else
		return
	end

	if eyesmode == 1 then
		drawRamp(0.4, 0.55, 0, 255)
		drawColumn(0.55, 1, 255)
	elseif eyesmode == 2 then
		drawColumn(0, 0.45, 255)
		drawRamp(0.45, 0.6, 255, 0)
	else
		drawColumn(0, 1, 255)
	end
	surface.SetDrawColor(255, 255, 255, 255)
end

function hg.DrawBlindOutlines(darkness)
	local strength = math.Clamp((darkness - DARKNESS_START) / (DARKNESS_FULL - DARKNESS_START), 0, 1)
	if strength <= 0 or not updateEdges() then return end
	surface.SetMaterial(addMat)
	drawColumn(0, 1, strength * 255)
	surface.SetDrawColor(255, 255, 255, 255)
end
