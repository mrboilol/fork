hg = hg or {}
hg.Antidoys = hg.Antidoys or {}

local Antidoys = hg.Antidoys

local ALL = "All"
local FORCED = "Forced"
local OTHER = "Other"
local MAX_ROWS = 200
local ROW_HEIGHT = 28
local SIDEBAR_WIDTH = 170
local ENTRY_WIDTH = 150
local BUTTON_WIDTH = 70

local ROW_COLOR = Color(46, 46, 50, 255)
local ENTRY_COLOR = Color(70, 70, 76, 255)
local TEXT_COLOR = Color(240, 240, 240, 255)
local DIM_COLOR = Color(170, 170, 176, 255)
local CURSOR_COLOR = Color(120, 170, 255, 255)
local HIGHLIGHT_COLOR = Color(60, 110, 200, 255)

local function paintRow(self, w, h)
	surface.SetDrawColor(ROW_COLOR)
	surface.DrawRect(0, 0, w, h)
end

local function paintEntry(self, w, h)
	surface.SetDrawColor(ENTRY_COLOR)
	surface.DrawRect(0, 0, w, h)
	self:DrawTextEntryText(self:IsEnabled() and TEXT_COLOR or DIM_COLOR, HIGHLIGHT_COLOR, CURSOR_COLOR)

	local placeholder = self:GetPlaceholderText()
	if self:GetValue() == "" and placeholder and placeholder ~= "" then
		draw.SimpleText(placeholder, self:GetFont(), 4, h * 0.5, DIM_COLOR, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
	end
end

local function styleEntry(entry)
	entry:SetPaintBackground(false)
	entry.Paint = paintEntry
end

local CATEGORIES = {
	{"Controls", {"sens", "bind", "_key", "key_", "toggle", "_hold$", "mouse", "freelook", "_lean", "leancam", "input"}},
	{"Phone", {"^stts_", "^zhphone", "phone"}},
	{"Vehicles", {"^glide", "vehicle"}},
	{"NPCs", {"^cai_", "^zcnpc", "^swarm", "^kies", "npc", "nextbot"}},
	{"Gore & Blood", {"^abl_", "blood", "gore", "gib", "wound", "decal"}},
	{"HUD & Chat", {"hud", "chat", "moodle", "crosshair", "notif", "font", "menu"}},
	{"Camera & View", {"cam", "fov", "view", "zoom", "scope", "optic", "blur", "shake", "bob"}},
	{"Sound & Music", {"sound", "music", "volume", "voice", "audio"}},
	{"Performance", {"potato", "optimi", "distance", "perf", "quality", "fps", "max_", "_max"}},
	{"Health & Organism", {"organism", "health", "pain", "bleed", "adrenaline", "stamina", "panic", "depress"}},
	{"Weapons & Combat", {"weapon", "wep", "gun", "bullet", "ammo", "melee", "aim", "recoil", "armor", "bomb"}},
	{"Movement & Ragdoll", {"^ar_", "movement", "speed", "ragdoll", "stumble", "fall", "kick", "ik"}},
	{"Weather & World", {"^stormfox", "^sf_", "^vfire", "weather", "wind", "fire", "door", "prop"}},
}

local function categorize(name)
	local lower = string.lower(name)

	for _, category in ipairs(CATEGORIES) do
		for _, pattern in ipairs(category[2]) do
			if string.find(lower, pattern) then return category[1] end
		end
	end

	return OTHER
end

local function collectNames()
	local seen = {}

	for name in pairs(ZCityConVarList or {}) do
		seen[name] = true
	end

	for _, name in ipairs(Antidoys.serverNames or {}) do
		if isstring(name) then seen[name] = true end
	end

	local names = {}

	for name in pairs(seen) do
		if GetConVar(name) then names[#names + 1] = name end
	end

	table.sort(names, function(a, b) return string.lower(a) < string.lower(b) end)

	return names
end

local function addRow(list, name)
	local row = list:Add("DPanel")
	row:Dock(TOP)
	row:DockMargin(0, 0, 4, 2)
	row:SetTall(ROW_HEIGHT)
	row.Paint = paintRow

	local label = vgui.Create("DLabel", row)
	label:Dock(FILL)
	label:DockMargin(8, 0, 4, 0)
	label:SetText(name)
	label:SetTextColor(TEXT_COLOR)
	label:SetMouseInputEnabled(true)

	local cvar = GetConVar(name)
	local help = cvar:GetHelpText() or ""
	label:SetTooltip((help ~= "" and help .. "\n" or "") .. "Default: " .. cvar:GetDefault())

	return row, label, cvar
end

local function addEntry(row, text)
	local entry = vgui.Create("DTextEntry", row)
	entry:Dock(RIGHT)
	entry:DockMargin(2, 3, 4, 3)
	entry:SetWide(ENTRY_WIDTH)
	entry:SetText(text)
	styleEntry(entry)

	return entry
end

local function addButton(row, text, onClick)
	local button = vgui.Create("DButton", row)
	button:Dock(RIGHT)
	button:DockMargin(2, 3, 2, 3)
	button:SetWide(BUTTON_WIDTH)
	button:SetText(text)
	button.DoClick = onClick

	return button
end

local function buildBrowseRow(list, name)
	local row, label, cvar = addRow(list, name)
	local entry = addEntry(row, cvar:GetString())

	local forced = Antidoys.applied and Antidoys.applied[name] ~= nil
	local serverOnly = cvar:IsFlagSet(FCVAR_REPLICATED) and not Antidoys.IsHost()

	if forced or serverOnly then
		label:SetText(name .. (forced and "  (forced by host)" or "  (server setting)"))
		entry:SetEnabled(false)
		return
	end

	local lastValue = cvar:GetString()

	local function commit(value)
		if value == lastValue then return end

		lastValue = value
		entry:SetText(value)
		RunConsoleCommand(name, value)
	end

	function entry:OnEnter()
		commit(self:GetValue())
	end

	function entry:OnLoseFocus()
		commit(self:GetValue())
		hook.Run("OnTextEntryLoseFocus", self)
	end

	local isSwitch = (lastValue == "0" or lastValue == "1") and (cvar:GetDefault() == "0" or cvar:GetDefault() == "1")
	if not isSwitch then return end

	addButton(row, "0 / 1", function()
		commit(lastValue == "1" and "0" or "1")
	end)
end

local function buildForceRow(list, name, refresh)
	local row, label, cvar = addRow(list, name)
	local forcedValue = Antidoys.hostForced[name]
	local entry = addEntry(row, forcedValue or cvar:GetString())

	local function force()
		Antidoys.hostForced[name] = entry:GetValue()
		Antidoys.PushForced()
		refresh()
	end

	entry.OnEnter = force

	if forcedValue == nil then
		addButton(row, "Force", force)
		return
	end

	label:SetText(name .. "  (forcing " .. forcedValue .. ")")

	addButton(row, "Release", function()
		Antidoys.hostForced[name] = nil
		Antidoys.PushForced()
		refresh()
	end)

	addButton(row, "Update", force)
end

local function addBarButton(bar, text, width, onClick)
	local button = vgui.Create("DButton", bar)
	button:Dock(LEFT)
	button:DockMargin(0, 0, 6, 0)
	button:SetWide(width)
	button:SetText(text)
	button.DoClick = onClick

	return button
end

local function buildForceBar(frame, refresh)
	local bar = vgui.Create("DPanel", frame)
	bar:Dock(BOTTOM)
	bar:DockMargin(0, 6, 0, 0)
	bar:SetTall(26)
	bar:SetPaintBackground(false)

	addBarButton(bar, "Force all my values", 140, function()
		Derma_Query(
			"Force every one of your convars on everyone else? This is saved for future games.",
			"Force all",
			"Force all",
			function()
				table.Merge(Antidoys.hostForced, Antidoys.CollectValues())
				Antidoys.PushForced()
				refresh()
			end,
			"Cancel"
		)
	end)

	addBarButton(bar, "Release all", 90, function()
		Derma_Query("Release every forced convar?", "Release all", "Release all", function()
			Antidoys.hostForced = {}
			Antidoys.PushForced()
			refresh()
		end, "Cancel")
	end)

	local players = vgui.Create("DComboBox", bar)
	players:Dock(LEFT)
	players:DockMargin(10, 0, 6, 0)
	players:SetWide(150)
	players:SetValue("Pick a player")

	for _, ply in player.Iterator() do
		if ply ~= LocalPlayer() and not ply:IsBot() then players:AddChoice(ply:Nick(), ply) end
	end

	addBarButton(bar, "Copy theirs to me", 130, function()
		local _, target = players:GetSelected()
		if IsValid(target) then Antidoys.Pull(target) end
	end)

	addBarButton(bar, "Undo copy", 90, Antidoys.UndoCopy)
end

local function openWindow(forceMode)
	local key = forceMode and "forceFrame" or "browseFrame"
	if IsValid(Antidoys[key]) then Antidoys[key]:Remove() end

	local frame = vgui.Create("ZFrame")
	frame:SetSize(math.max(ScrW() * 0.55, 800), math.max(ScrH() * 0.7, 500))
	frame:Center()
	frame:SetTitle(forceMode and "Force convars on others" or "ConVars")
	frame:DockPadding(8, 32, 8, 8)
	frame:MakePopup()
	Antidoys[key] = frame

	local search = vgui.Create("DTextEntry", frame)
	search:Dock(TOP)
	search:DockMargin(0, 0, 0, 6)
	search:SetTall(24)
	search:SetPlaceholderText("Search all convars")
	search:SetUpdateOnType(true)
	styleEntry(search)

	local names = {}

	for _, name in ipairs(collectNames()) do
		if not forceMode or Antidoys.GetForcible(name) then names[#names + 1] = name end
	end

	local selected = forceMode and FORCED or CATEGORIES[1][1]
	local list

	local function matches(name, query)
		if query ~= "" then return string.find(string.lower(name), query, 1, true) ~= nil end
		if selected == ALL then return true end
		if selected == FORCED then return Antidoys.hostForced[name] ~= nil end

		return categorize(name) == selected
	end

	local function populate()
		if not IsValid(list) then return end

		list:Clear()

		local query = string.lower(string.Trim(search:GetValue()))
		local count = 0

		for _, name in ipairs(names) do
			if matches(name, query) then
				count = count + 1

				if count <= MAX_ROWS then
					if forceMode then
						buildForceRow(list, name, populate)
					else
						buildBrowseRow(list, name)
					end
				end
			end
		end

		if count > 0 and count <= MAX_ROWS then return end

		local note = list:Add("DLabel")
		note:Dock(TOP)
		note:DockMargin(8, 4, 0, 4)
		note:SetTextColor(TEXT_COLOR)
		note:SetText(count == 0 and "Nothing here" or (count - MAX_ROWS) .. " more, use search to find them")
	end

	if forceMode then
		buildForceBar(frame, populate)
	elseif Antidoys.IsHost() then
		local open = vgui.Create("DButton", frame)
		open:Dock(BOTTOM)
		open:DockMargin(0, 6, 0, 0)
		open:SetTall(26)
		open:SetText("Force convars on others")

		function open:DoClick()
			openWindow(true)
		end
	end

	local sidebar = vgui.Create("DScrollPanel", frame)
	sidebar:Dock(LEFT)
	sidebar:DockMargin(0, 0, 8, 0)
	sidebar:SetWide(SIDEBAR_WIDTH)

	list = vgui.Create("DScrollPanel", frame)
	list:Dock(FILL)

	local function addCategory(category)
		local button = sidebar:Add("DButton")
		button:Dock(TOP)
		button:DockMargin(0, 0, 0, 2)
		button:SetTall(26)
		button:SetText(category)

		function button:DoClick()
			selected = category
			search:SetText("")
			populate()
		end
	end

	if forceMode then addCategory(FORCED) end

	for _, category in ipairs(CATEGORIES) do
		addCategory(category[1])
	end

	addCategory(OTHER)
	addCategory(ALL)

	search.OnValueChange = populate

	populate()
end

function Antidoys.OpenBrowser()
	openWindow(false)
end

function Antidoys.OpenForcer()
	if not Antidoys.IsHost() then
		chat.AddText("[antidoys] only the host can open this")
		return
	end

	openWindow(true)
end

concommand.Add("hg_antidoys", Antidoys.OpenForcer)

hook.Add("OnShowZCityPause", "homigrad/antidoys/close", function()
	if IsValid(Antidoys.forceFrame) then Antidoys.forceFrame:Remove() end
	if IsValid(Antidoys.browseFrame) then Antidoys.browseFrame:Remove() end
end)

list.Set("DesktopWindows", "HomigradConVars", {
	title = "ConVars",
	icon = "icon64/tool.png",
	init = function()
		RunConsoleCommand("-menu_context")
		timer.Simple(0.1, Antidoys.OpenBrowser)
	end
})
