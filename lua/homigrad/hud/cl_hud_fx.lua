hg = hg or {}
hg.HudFx = hg.HudFx or {}

local HudFx = hg.HudFx
local enabledCvar = CreateClientConVar("hg_hud_screenfx", "1", true, false, "Screen effects also distort HUD elements", 0, 1)

local layer = GetRenderTargetEx("hg_hudfx_layer", ScrW(), ScrH(), RT_SIZE_FULL_FRAME_BUFFER, MATERIAL_RT_DEPTH_SEPARATE, bit.bor(1, 4, 8, 256, 512), 0, IMAGE_FORMAT_RGBA8888)
local layerMat = CreateMaterial("hg_hudfx_layer_mat", "UnlitGeneric", {
	["$basetexture"] = layer:GetName(),
	["$translucent"] = "1",
	["$vertexalpha"] = "1",
	["$vertexcolor"] = "1",
	["$ignorez"] = "1",
})

local capturing = false
local capturedFrame = -10
local drawnFrame = -10

function HudFx.Enabled()
	return enabledCvar:GetBool()
end

hg.HudLayouts = hg.HudLayouts or {}

local function textSize(font, text)
	surface.SetFont(font)

	return surface.GetTextSize(text)
end

function HudFx.PanelRect(label, px, py, bigFont, smallFont, caption)
	local sizeW, sizeH = ScrW() * 0.12, ScrH() * 0.075
	local x, y = ScrW() * px, ScrH() * py - sizeH
	local captionW, captionH = textSize(smallFont, caption)

	if not bigFont then
		local left = x - sizeW * 0.09

		return {label = label, x = left, y = y + sizeH * 0.5, w = x + sizeW * 0.085 + captionW - left, h = captionH}
	end

	local digitsW, digitsH = textSize(bigFont, "000")
	local left = x + sizeW * 0.08 - digitsW

	return {label = label, x = left, y = y + sizeH * 0.5 - digitsH * 0.5, w = x + sizeW * 0.085 + captionW - left, h = digitsH}
end

function hg.IsHudChipped(ply)
	if not IsValid(ply) then return false end
	if ply:GetNWBool("hg_chipped") then return true end

	return ply == LocalPlayer() and hg.HudEdit ~= nil and hg.HudEdit.PreviewSuit == "Chipped"
end

local function composite()
	render.OverrideBlend(true, BLEND_ONE, BLEND_ONE_MINUS_SRC_ALPHA, BLENDFUNC_ADD)
	surface.SetDrawColor(255, 255, 255, 255)
	surface.SetMaterial(layerMat)
	surface.DrawTexturedRect(0, 0, ScrW(), ScrH())
	render.OverrideBlend(false)
end

function HudFx.Begin()
	if capturing or RENDERING_SCOPE or not enabledCvar:GetBool() then return end

	capturing = true
	render.PushRenderTarget(layer)
	render.OverrideAlphaWriteEnable(true, true)
	render.Clear(0, 0, 0, 0, true, true)
	render.SetWriteDepthToDestAlpha(false)
	render.OverrideBlend(true, BLEND_SRC_ALPHA, BLEND_ONE_MINUS_SRC_ALPHA, BLENDFUNC_ADD, BLEND_ONE, BLEND_ONE_MINUS_SRC_ALPHA, BLENDFUNC_ADD)
end

local manualPanels = setmetatable({}, {__mode = "k"})

local function chatPanels()
	local chat = hg.chat
	if not IsValid(chat) then return {} end

	return {chat.hatPanel, chat}
end

hook.Add("Think", "HG_HudFxChat", function()
	local ply = LocalPlayer()
	local want = enabledCvar:GetBool() and IsValid(ply) and ply:Alive() and FrameNumber() - capturedFrame <= 2

	for _, pnl in ipairs(chatPanels()) do
		if IsValid(pnl) and (manualPanels[pnl] or false) ~= want then
			pnl:SetPaintedManually(want)
			manualPanels[pnl] = want or nil
		end
	end
end)

function HudFx.Finish()
	if not capturing then return end

	for _, pnl in ipairs(chatPanels()) do
		if IsValid(pnl) and manualPanels[pnl] then pnl:PaintManual() end
	end

	capturing = false
	render.OverrideBlend(false)
	render.SetWriteDepthToDestAlpha(true)
	render.OverrideAlphaWriteEnable(false)
	render.PopRenderTarget()

	local frame = FrameNumber()
	capturedFrame = frame
	if frame - drawnFrame > 2 then composite() end
end

function HudFx.Draw()
	if capturing or not enabledCvar:GetBool() then return end

	local frame = FrameNumber()
	if frame - capturedFrame > 1 then return end

	drawnFrame = frame
	composite()
end

local function wrapHudPaint()
	local gm = GAMEMODE
	if not gm or gm.HGHudFxWrapped then return end

	local original = gm.HUDPaint
	gm.HGHudFxWrapped = true
	function gm:HUDPaint(...)
		if original then original(self, ...) end
		HudFx.Finish()
	end
end

hook.Add("Initialize", "HG_HudFxWrap", wrapHudPaint)
hook.Add("PostDrawHUD", "HG_HudFxFinish", HudFx.Finish)
wrapHudPaint()

local NORMAL_TEMP = 36.6

HudFx.Effects = {
	{id = "pain", label = "pain", key = "pain", value = function(k) return k * 120 end},
	{id = "o2", label = "o2", key = "o2", sub = 1, value = function(k, tbl) return (tbl.range or 30) * (1 - k) end},
	{id = "adrenaline", label = "adrenaline", key = "adrenaline", value = function(k) return k * 5 end},
	{id = "exertion", label = "exertion", key = "stamina", sub = 1, value = function(k) return 100 * (1 - k) end},
	{id = "hypovolemia", label = "hypovolemia", key = "blood", value = function(k) return 5000 - k * 3000 end},
	{id = "shock", label = "shock", key = "shock", value = function(k) return k * 85 end},
	{id = "concussion", label = "concussion", key = "concussion", value = function(k) return k * 10 end},
	{id = "disorientation", label = "disorientation", key = "disorientation", value = function(k) return k * 10 end},
	{id = "cold", label = "hypothermia", key = "temperature", value = function(k) return NORMAL_TEMP - k * 8 end},
	{id = "heat", label = "hyperthermia", key = "temperature", value = function(k) return NORMAL_TEMP + k * 5 end},
	{id = "painkillers", label = "painkillers", key = "analgesia", value = function(k) return k * 2.75 end},
}

local effectById = {}
for _, fx in ipairs(HudFx.Effects) do
	effectById[fx.id] = fx
end

local saved = {}

local function savedEntry(tbl, key)
	for _, entry in ipairs(saved) do
		if entry.tbl == tbl and entry.key == key then return entry end
	end

	local entry = {tbl = tbl, key = key, original = tbl[key]}
	saved[#saved + 1] = entry

	return entry
end

local function restore()
	for _, entry in ipairs(saved) do
		if entry.tbl[entry.key] == entry.applied then entry.tbl[entry.key] = entry.original end
	end
	saved = {}
end

local function holder(org, fx)
	if not fx.sub then return org, fx.key end

	local tbl = org[fx.key]
	if istable(tbl) then return tbl, fx.sub end
end

function HudFx.SetPreview(id, amount)
	local preview = HudFx.preview
	if preview and preview.id ~= id then restore() end

	if not effectById[id] then
		HudFx.preview = nil

		return
	end

	HudFx.preview = {id = id, amount = math.Clamp(amount or 0, 0, 1)}
end

function HudFx.StopPreview()
	HudFx.preview = nil
	restore()
end

hook.Add("PreRender", "HG_HudFxPreview", function()
	local preview = HudFx.preview
	if not preview then return end

	local ply = LocalPlayer()
	if not IsValid(ply) or not ply:Alive() then return end

	local fx = effectById[preview.id]
	local orgs = {ply.organism}
	if istable(ply.new_organism) and ply.new_organism ~= ply.organism then orgs[2] = ply.new_organism end

	for _, org in ipairs(orgs) do
		if istable(org) then
			local tbl, key = holder(org, fx)
			if tbl then
				local entry = savedEntry(tbl, key)
				if tbl[key] ~= entry.applied then entry.original = tbl[key] end

				local value = fx.value(preview.amount, tbl)
				tbl[key] = value
				entry.applied = value
			end
		end
	end
end)
