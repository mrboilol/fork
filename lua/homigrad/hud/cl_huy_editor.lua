hg = hg or {}
hg.HudEdit = hg.HudEdit or {}

local HudEdit = hg.HudEdit
local SAVE_FILE = "hg_hud_layout.txt"
local RECT_MAX_AGE = 0.25
local SNAP_DIST = 14
local WIGGLE_LIMIT = 45
local MIN_SCALE, MAX_SCALE = 0.5, 2
local SCALE_STEP = 0.05

HudEdit.offsets = HudEdit.offsets or {}
HudEdit.rects = HudEdit.rects or {}
HudEdit.clientRules = HudEdit.clientRules or {}

local ELEMENTS = {
	{id = "subrosa", label = "your doy"},
	{id = "face", label = "health"},
	{id = "chat", label = "chat"},
	{id = "popups", label = "thoughts/pop ups"},
}

local TOGGLES = {
	{label = "doy", cvar = "hg_hud_subrosa", element = "subrosa"},
	{label = "chat", cvar = "hg_hud_bigchat", element = "chat"},
	{label = "change pop up location", cvar = "hg_splitchat", element = "popups"},
	{label = "health guy", cvar = "hg_hidenilguy", invert = true, element = "face"},
	{label = "health guy as a moodle", cvar = "hg_nilguyisamoodle"},
	{label = "hide big chat", cvar = "zchat_hidebig"},
	{label = "clark", cvar = "hg_clark"},
	{label = "simple subrosa", cvar = "hg_simplesubrosa"},
	{label = "idle doy", cvar = "hg_subrosa_tpidle"},
	{label = "doy on left shoulder (thirdperson)", cvar = "hg_subrosa_shoulder"},
	{label = "thought behaviour (color + shake)", cvar = "hg_thought_effects"},
	{label = "split thoughts", cvar = "hg_thought_split"},
	{label = "thought type in + sound", cvar = "hg_thought_typein"},
	{label = "simpler thoughts", cvar = "hg_thought_simple"},
	{label = "screen effects on hud", cvar = "hg_hud_screenfx"},
}

local HUD_CHOICES = {
	{label = "Default"},
	{label = "HEV suit (Gordon)", suit = "Gordon"},
	{label = "Combine", suit = "Combine"},
	{label = "Chipped", suit = "Chipped"},
}

local PREVIEW_COLOR = Color(255, 190, 80)

local function drawPreviewLayout()
	if not (HudEdit.previewHud or HudEdit.previewFx) then return end

	local choice = HUD_CHOICES[HudEdit.hudChoice]
	local layout = choice and choice.suit and hg.HudLayouts and hg.HudLayouts[choice.suit]
	if not layout then return end

	for _, rect in ipairs(layout()) do
		surface.SetDrawColor(255, 190, 80, 200)
		surface.DrawOutlinedRect(rect.x - 2, rect.y - 2, rect.w + 4, rect.h + 4, 1)
		draw.SimpleText(rect.label, "HomigradFontSmall", rect.x, rect.y - 4, PREVIEW_COLOR, TEXT_ALIGN_LEFT, TEXT_ALIGN_BOTTOM)
	end
end

CreateClientConVar("hg_hidenilguy", "0", true, false, "Hide the face HUD box", 0, 1)

local function load()
	local raw = file.Read(SAVE_FILE, "DATA")
	local data = raw and util.JSONToTable(raw)
	if istable(data) then HudEdit.offsets = data end
end

local function save()
	file.Write(SAVE_FILE, util.TableToJSON(HudEdit.offsets))
end

load()

local function forcedOffsets()
	return HudEdit.forced and HudEdit.forced.offsets
end

local function forcedToggle(name)
	return HudEdit.forced ~= nil and HudEdit.forced.toggles[name] ~= nil
end

local function isHost()
	local ply = LocalPlayer()

	return IsValid(ply) and ply:GetNWBool("hg_hud_host", false)
end

local function showingRules()
	return HudEdit.hostServerside == true and isHost()
end

local function cvarValue(toggle, shown)
	if toggle.invert then return not shown end

	return shown and true or false
end

local function clientRule(name)
	local rule = HudEdit.clientRules[name]
	if not rule then
		rule = {allow = true, force = false}
		HudEdit.clientRules[name] = rule
	end

	return rule
end

local function applyClientRules(toggles)
	for _, toggle in ipairs(TOGGLES) do
		local rule = clientRule(toggle.cvar)
		if not rule.allow or rule.force then
			toggles[toggle.cvar] = cvarValue(toggle, rule.allow)
		end
	end
end

local function addPreset(state)
	for _, toggle in ipairs(TOGGLES) do
		local cvar = GetConVar(toggle.cvar)
		if cvar then state.toggles[toggle.cvar] = cvar:GetBool() end
	end

	state.offsets = {}
	for id, offset in pairs(HudEdit.offsets) do
		state.offsets[id] = {x = (offset.x or 0) / ScrW(), y = (offset.y or 0) / ScrH(), s = offset.s}
	end

	if IsValid(hg.chat) and hg.BigChatEnabled() then
		local x, y = hg.chat:GetPos()
		state.chat = {x = x / ScrW(), y = y / ScrH()}
	end
end

local function hostState()
	local state = {toggles = {}}
	if HudEdit.hostPreset then addPreset(state) end
	applyClientRules(state.toggles)

	return state
end

local function sendHostState()
	if not isHost() then return end

	net.Start("hg_hud_host_set")
	net.WriteString(util.TableToJSON(hostState()))
	net.SendToServer()
end

local function queueHostState()
	timer.Create("homigrad/hud-host/push", 0.2, 1, sendHostState)
end

local function syncHostLayout()
	if HudEdit.hostPreset then queueHostState() end
end

HudEdit.limits = HudEdit.limits or {}

function HudEdit.Limit(id, minX, minY, maxX, maxY)
	local limit = HudEdit.limits[id]
	if not limit then
		limit = {}
		HudEdit.limits[id] = limit
	end
	limit.minX, limit.minY, limit.maxX, limit.maxY = minX, minY, math.max(minX, maxX), math.max(minY, maxY)
end

local function savedOffset(id)
	local forced = forcedOffsets()
	if forced then
		local point = forced[id]
		if not point then return 0, 0 end

		return point.x * ScrW(), point.y * ScrH()
	end

	local offset = HudEdit.offsets[id]
	if not offset then return 0, 0 end

	return offset.x or 0, offset.y or 0
end

function HudEdit.Offset(id)
	local x, y = savedOffset(id)
	local limit = HudEdit.limits[id]
	if not limit then return x, y end

	return math.Clamp(x, limit.minX, limit.maxX), math.Clamp(y, limit.minY, limit.maxY)
end

function HudEdit.Scale(id)
	local source = forcedOffsets() or HudEdit.offsets
	local entry = source[id]

	return math.Clamp(entry and tonumber(entry.s) or 1, MIN_SCALE, MAX_SCALE)
end

function HudEdit.PushScale(id, anchorX, anchorY)
	local scale = HudEdit.Scale(id)
	if scale == 1 then return false end

	local anchor = Vector(anchorX, anchorY, 0)
	local matrix = Matrix()
	matrix:Translate(anchor)
	matrix:Scale(Vector(scale, scale, 1))
	matrix:Translate(-anchor)
	cam.PushModelMatrix(matrix, true)

	return true
end

function HudEdit.Rect(id, x, y, w, h)
	local rect = HudEdit.rects[id]
	if not rect then
		rect = {}
		HudEdit.rects[id] = rect
	end
	rect.x, rect.y, rect.w, rect.h, rect.time = x, y, w, h, SysTime()
end

function HudEdit.PushOffset(id)
	local ox, oy = HudEdit.Offset(id)
	if ox == 0 and oy == 0 then return false end

	local matrix = Matrix()
	matrix:Translate(Vector(ox, oy, 0))
	cam.PushModelMatrix(matrix, true)

	return true
end

function HudEdit.PopOffset(pushed)
	if pushed then cam.PopModelMatrix() end
end

local function toggleFor(id)
	for _, toggle in ipairs(TOGGLES) do
		if toggle.element == id then return toggle end
	end
end

local function setToggle(toggle, shown)
	if forcedToggle(toggle.cvar) then return end

	RunConsoleCommand(toggle.cvar, cvarValue(toggle, shown) and "1" or "0")
	syncHostLayout()
end

local function toggleShown(toggle)
	local cvar = GetConVar(toggle.cvar)
	if not cvar then return not toggle.invert end
	local value = cvar:GetBool()

	return toggle.invert and not value or (not toggle.invert and value)
end

local function elementRect(id)
	if id == "chat" then
		local chat = hg.chat
		if IsValid(chat) and hg.BigChatEnabled() then
			local x, y = chat:GetPos()
			local w, h = chat:GetSize()

			return x, y, w, h
		end

		return
	end

	local rect = HudEdit.rects[id]
	if rect and SysTime() - rect.time < RECT_MAX_AGE then return rect.x, rect.y, rect.w, rect.h end
end

local function hitTest(mx, my)
	for index = #ELEMENTS, 1, -1 do
		local id = ELEMENTS[index].id
		local x, y, w, h = elementRect(id)
		if x and mx >= x and mx <= x + w and my >= y and my <= y + h then return id end
	end
end

local function offsetEntry(id)
	local offset = HudEdit.offsets[id]
	if not offset then
		offset = {x = 0, y = 0}
		HudEdit.offsets[id] = offset
	end

	return offset
end

local function resizeElement(id, steps)
	if id == "chat" then
		if hg.ScaleChat then hg.ScaleChat(1 + steps * SCALE_STEP) end

		return
	end

	local scale = HudEdit.Scale(id) + steps * SCALE_STEP
	offsetEntry(id).s = math.Clamp(math.Round(scale, 2), MIN_SCALE, MAX_SCALE)
end

local function moveElement(id, dx, dy)
	if id == "chat" then
		if hg.MoveChat then hg.MoveChat(dx, dy) end

		return
	end

	local offset = offsetEntry(id)
	offset.x, offset.y = offset.x + dx, offset.y + dy
end

local function labelFor(id)
	for _, element in ipairs(ELEMENTS) do
		if element.id == id then return element.label end
	end
end

function HudEdit.Open()
	if IsValid(HudEdit.panel) then HudEdit.panel:Remove() end

	local panel = vgui.Create("DPanel")
	HudEdit.panel = panel
	panel:SetSize(ScrW(), ScrH())
	panel:SetPos(0, 0)
	panel:MakePopup()
	panel:SetKeyboardInputEnabled(true)

	local drag
	local hovered

	function panel:Paint(w, h)
		surface.SetDrawColor(0, 0, 0, (HudEdit.previewHud or HudEdit.previewFx) and 20 or 90)
		surface.DrawRect(0, 0, w, h)

		for _, element in ipairs(ELEMENTS) do
			local x, y, rw, rh = elementRect(element.id)
			if x then
				local active = hovered == element.id or (drag and drag.id == element.id)
				surface.SetDrawColor(255, 255, 255, active and 255 or 140)
				surface.DrawOutlinedRect(x, y, rw, rh, active and 2 or 1)
				local label = element.label
				if element.id ~= "chat" then
					label = label .. " " .. math.Round(HudEdit.Scale(element.id) * 100) .. "%"
				end
				draw.SimpleText(label, "HomigradFontSmall", x + 4, y - 2, color_white, TEXT_ALIGN_LEFT, TEXT_ALIGN_BOTTOM)
			end
		end

		drawPreviewLayout()

		if drag then
			surface.SetDrawColor(255, 255, 255, 40)
			surface.DrawRect(math.floor(w * 0.5), 0, 1, h)
			surface.DrawRect(0, math.floor(h * 0.5), w, 1)

			surface.SetDrawColor(80, 220, 255, 230)
			if drag.lineX then surface.DrawRect(math.Clamp(math.floor(drag.lineX), 0, w - 1), 0, 1, h) end
			if drag.lineY then surface.DrawRect(0, math.Clamp(math.floor(drag.lineY), 0, h - 1), w, 1) end
		end

		draw.SimpleText("Hud editor: left drag to move, mouse wheel to resize, right click to erase, Esc to finish", "HomigradFontMedium", w * 0.5, 14, color_white, TEXT_ALIGN_CENTER)
	end

	local function snapAxis(pos, size, screen)
		local best, bestDist, line
		local anchors = {{0, 0}, {size * 0.5, screen * 0.5}, {size, screen}}
		for _, anchor in ipairs(anchors) do
			local dist = math.abs(pos + anchor[1] - anchor[2])
			if dist <= SNAP_DIST and (not bestDist or dist < bestDist) then
				best, bestDist, line = anchor[2] - anchor[1], dist, anchor[2]
			end
		end

		if best then return best, line end

		return pos
	end

	local function wiggleSnap(state, axis, delta, raw, size, screen)
		local snapped, line = snapAxis(raw, size, screen)
		local freeKey, wiggleKey = "free" .. axis, "wiggle" .. axis

		if not line then
			state[freeKey], state[wiggleKey] = false, 0

			return raw
		end

		if state[freeKey] then return raw end

		state[wiggleKey] = (state[wiggleKey] or 0) + math.abs(delta)
		if state[wiggleKey] > WIGGLE_LIMIT then
			state[freeKey] = true

			return raw
		end

		return snapped, line
	end

	function panel:OnMousePressed(code)
		local x, y = self:CursorPos()
		local id = hitTest(x, y)
		if not id then return end

		if code == MOUSE_LEFT then
			if forcedOffsets() then return end

			local rx, ry, rw, rh = elementRect(id)
			drag = {id = id, x = x, y = y, rawX = rx, rawY = ry, curX = rx, curY = ry, w = rw, h = rh}
		elseif code == MOUSE_RIGHT then
			local toggle = toggleFor(id)
			if toggle then setToggle(toggle, false) end
		end
	end

	function panel:OnMouseWheeled(delta)
		if drag or forcedOffsets() then return end

		local id = hitTest(self:CursorPos())
		if not id then return end

		resizeElement(id, delta)
		save()
		syncHostLayout()

		return true
	end

	function panel:OnMouseReleased()
		if drag then
			save()
			syncHostLayout()
		end
		drag = nil
	end

	function panel:Think()
		local x, y = self:CursorPos()
		hovered = hitTest(x, y)

		if drag then
			local dx, dy = x - drag.x, y - drag.y
			drag.rawX, drag.rawY = drag.rawX + dx, drag.rawY + dy
			drag.x, drag.y = x, y

			if drag.id == "chat" then
				local cx, cy = elementRect("chat")
				if cx then drag.curX, drag.curY = cx, cy end
			end

			local snapX, lineX = wiggleSnap(drag, "X", dx, drag.rawX, drag.w, ScrW())
			local snapY, lineY = wiggleSnap(drag, "Y", dy, drag.rawY, drag.h, ScrH())
			drag.lineX, drag.lineY = lineX, lineY

			moveElement(drag.id, snapX - drag.curX, snapY - drag.curY)
			drag.curX, drag.curY = snapX, snapY
		end

		for _, check in ipairs(self.checks or {}) do
			check:SetEnabled(not forcedToggle(check.toggle.cvar))

			local shown = toggleShown(check.toggle)
			if check:GetChecked() ~= shown then
				check.updating = true
				check:SetChecked(shown)
				check.updating = false
			end
		end
	end

	function panel:OnKeyCodePressed(key)
		if key ~= KEY_ESCAPE then return end

		self:Remove()
		timer.Simple(0, function()
			if IsValid(MainMenu) then return end
			hook.Run("OnPauseMenuShow")
		end)
	end

	local list = vgui.Create("DPanel", panel)
	local rows = #TOGGLES + 2
	if isHost() then rows = rows + 2 end
	list:SetSize(math.max(ScrW() * 0.2, 300), 40 + rows * 26)
	list:SetPos(16, 40)
	function list:Paint(w, h)
		surface.SetDrawColor(0, 0, 0, 220)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(255, 255, 255, 255)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
		local title = showingRules() and "Client elements (on = allowed)" or "Elements"
		draw.SimpleText(title, "HomigradFontMedium", 8, 6, color_white)
	end

	local function addCheck(label, x, row, checked, onChange)
		local check = vgui.Create("DCheckBoxLabel", list)
		check:SetPos(x, 14 + row * 26)
		check:SetText(label)
		check:SetTextColor(color_white)
		check:SizeToContents()
		check:SetChecked(checked)
		function check:OnChange(value)
			if self.updating then return end
			onChange(value)
		end

		return check
	end

	local ownPanels = {}
	local rulePanels = {}

	panel.checks = {}
	for index, toggle in ipairs(TOGGLES) do
		local check = addCheck(toggle.label, 10, index, toggleShown(toggle), function(value)
			setToggle(toggle, value)
		end)
		check.toggle = toggle
		panel.checks[#panel.checks + 1] = check
		ownPanels[#ownPanels + 1] = check

		local rule = clientRule(toggle.cvar)
		local function addRuleCheck(label, x, key)
			local ruleCheck = addCheck(label, x, index, rule[key], function(value)
				clientRule(toggle.cvar)[key] = value
				queueHostState()
			end)
			ruleCheck.refresh = function()
				ruleCheck.updating = true
				ruleCheck:SetChecked(clientRule(toggle.cvar)[key])
				ruleCheck.updating = false
			end
			rulePanels[#rulePanels + 1] = ruleCheck
		end
		addRuleCheck(toggle.label, 10, "allow")
		addRuleCheck("force", list:GetWide() - 70, "force")
	end

	local reset = vgui.Create("DButton", list)
	reset:SetPos(10, 14 + (#TOGGLES + 1) * 26)
	reset:SetSize(130, 22)
	function reset:DoClick()
		if showingRules() then
			table.Empty(HudEdit.clientRules)
			for _, ruleCheck in ipairs(rulePanels) do
				ruleCheck.refresh()
			end
			queueHostState()

			return
		end

		HudEdit.offsets = {}
		save()
		if hg.ResetChat then hg.ResetChat() end
		syncHostLayout()
	end

	local function showTab()
		local rules = showingRules()
		for _, child in ipairs(ownPanels) do
			child:SetVisible(not rules)
		end
		for _, child in ipairs(rulePanels) do
			child:SetVisible(rules)
		end
		reset:SetText(rules and "Allow all" or "Reset layout")
	end

	showTab()

	local done = vgui.Create("DButton", list)
	done:SetText("Done")
	done:SetPos(150, 14 + (#TOGGLES + 1) * 26)
	done:SetSize(80, 22)
	function done:DoClick()
		panel:Remove()
	end

	HudEdit.hudChoice = HudEdit.hudChoice or 1
	HudEdit.fxAmount = HudEdit.fxAmount or 0.5
	HudEdit.previewHud, HudEdit.previewFx = false, false

	local effects = hg.HudFx and hg.HudFx.Effects or {}
	if not HudEdit.fxChoice and effects[1] then HudEdit.fxChoice = effects[1].id end

	local function effectLabel()
		for _, fx in ipairs(effects) do
			if fx.id == HudEdit.fxChoice then return fx.label end
		end

		return "none"
	end

	local side = vgui.Create("DPanel", panel)
	local sideW = math.max(ScrW() * 0.16, 260)
	side:SetSize(sideW, 40 + 5 * 26)
	side:SetPos(16 + list:GetWide() + 8, 40)
	function side:Paint(w, h)
		surface.SetDrawColor(0, 0, 0, 220)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(255, 255, 255, 255)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
		draw.SimpleText("HUD", "HomigradFontMedium", 8, 6, color_white)
	end

	local previewButton, fxButton

	local function applyPreview()
		local choice = HUD_CHOICES[HudEdit.hudChoice] or HUD_CHOICES[1]
		HudEdit.PreviewSuit = (HudEdit.previewHud or HudEdit.previewFx) and choice.suit or nil

		if hg.HudFx then
			if HudEdit.previewFx and HudEdit.fxChoice then
				hg.HudFx.SetPreview(HudEdit.fxChoice, HudEdit.fxAmount)
			else
				hg.HudFx.StopPreview()
			end
		end

		previewButton:SetText(HudEdit.previewHud and "Stop preview" or "Preview")
		fxButton:SetText((HudEdit.previewFx and "Stop: " or "Preview with effect: ") .. effectLabel() .. " " .. math.Round(HudEdit.fxAmount * 100) .. "%")
	end

	local hudBox = vgui.Create("DComboBox", side)
	hudBox:SetPos(10, 14 + 26)
	hudBox:SetSize(sideW - 20, 22)
	for index, choice in ipairs(HUD_CHOICES) do
		hudBox:AddChoice(choice.label, index, index == HudEdit.hudChoice)
	end
	function hudBox:OnSelect(_, _, index)
		HudEdit.hudChoice = index
		applyPreview()
	end

	previewButton = vgui.Create("DButton", side)
	previewButton:SetPos(10, 14 + 2 * 26)
	previewButton:SetSize(sideW - 20, 22)
	function previewButton:DoClick()
		HudEdit.previewHud = not HudEdit.previewHud
		applyPreview()
	end

	local fxBox = vgui.Create("DComboBox", side)
	fxBox:SetPos(10, 14 + 3 * 26)
	fxBox:SetSize(math.floor((sideW - 20) * 0.5) - 4, 22)
	for _, fx in ipairs(effects) do
		fxBox:AddChoice(fx.label, fx.id, fx.id == HudEdit.fxChoice)
	end
	function fxBox:OnSelect(_, _, id)
		HudEdit.fxChoice = id
		applyPreview()
	end

	local amount = vgui.Create("DNumSlider", side)
	amount:SetPos(10 + math.floor((sideW - 20) * 0.5), 14 + 3 * 26)
	amount:SetSize(math.floor((sideW - 20) * 0.5), 22)
	amount:SetText("%")
	amount:SetMin(0)
	amount:SetMax(100)
	amount:SetDecimals(0)
	amount:SetValue(HudEdit.fxAmount * 100)
	amount.Label:SetTextColor(color_white)
	function amount:PerformLayout()
		self.Label:SetWide(14)
	end
	function amount:OnValueChanged(value)
		HudEdit.fxAmount = math.Clamp(value / 100, 0, 1)
		applyPreview()
	end

	fxButton = vgui.Create("DButton", side)
	fxButton:SetPos(10, 14 + 4 * 26)
	fxButton:SetSize(sideW - 20, 22)
	fxButton:SetEnabled(#effects > 0)
	function fxButton:DoClick()
		HudEdit.previewFx = not HudEdit.previewFx
		applyPreview()
	end

	applyPreview()

	function panel:OnRemove()
		HudEdit.previewHud, HudEdit.previewFx = false, false
		HudEdit.PreviewSuit = nil
		if hg.HudFx then hg.HudFx.StopPreview() end
	end

	if not isHost() then return end

	local function addHostButton(row, label, key)
		local button = vgui.Create("DButton", list)
		button:SetPos(10, 14 + (#TOGGLES + row) * 26)
		button:SetSize(list:GetWide() - 20, 22)

		local function refresh()
			button:SetText(label .. (HudEdit[key] and ": ON" or ": OFF"))
		end

		function button:DoClick()
			HudEdit[key] = not HudEdit[key]
			refresh()
			showTab()
			queueHostState()
		end

		refresh()
	end

	addHostButton(2, "Force preset on others", "hostPreset")
	addHostButton(3, "Serverside changes", "hostServerside")
end

concommand.Add("hg_hud_edit", function()
	HudEdit.Open()
end)

hook.Add("OnShowZCityPause", "HudEditEsc", function()
	if IsValid(HudEdit.panel) then HudEdit.panel:Remove() end
end)

list.Set("DesktopWindows", "HomigradHudEditor", {
	title = "Edit HUD",
	icon = "icon64/tool.png",
	init = function()
		RunConsoleCommand("-menu_context")
		timer.Simple(0.1, HudEdit.Open)
	end
})
