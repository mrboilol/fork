if SERVER then
	AddCSLuaFile()
	return
end

hg = hg or {}
hg.MoodleBase = hg.MoodleBase or {}

local MB = hg.MoodleBase

MB.Variants = {"chipped", "unchipped", "simplehealth"}
MB.ShowValue = {chipped = true}
MB.MaxSensations = 3

local enabledConVar = CreateClientConVar("hg_newmoodles", "0", true, false, "1 = use the new moodle base and disable the normal moodle renderer", 0, 1)

local definitions = {}
local sorted = {}

local levelColors = {
	bad = {Color(255, 205, 70), Color(255, 140, 40), Color(255, 70, 50), Color(190, 20, 45)},
	good = {Color(120, 220, 120), Color(90, 230, 130), Color(70, 235, 170), Color(70, 215, 255)},
}

local wrapCache = {}
local iconCache = {}

MB.IconFolder = "moodles 4/moodles/"

local function iconMaterial(name)
	if not name then return end

	local cached = iconCache[name]
	if cached == nil then
		local material = Material(MB.IconFolder .. name .. ".png", "smooth")
		cached = material and not material:IsError() and material or false
		iconCache[name] = cached
	end

	return cached or nil
end

function MB.Enabled()
	return enabledConVar:GetBool()
end

function MB.Define(id, definition)
	definition.id = id
	definition.position = definition.position or 100
	definitions[id] = definition

	sorted = {}
	for _, entry in pairs(definitions) do sorted[#sorted + 1] = entry end
	table.sort(sorted, function(a, b)
		if a.position == b.position then return a.id < b.id end
		return a.position < b.position
	end)
end

function MB.Get(id)
	return definitions[id]
end

function MB.Sensation(id, definition)
	local stops = definition.stops or hg.Sensations.Stops

	MB.Define(id, {
		position = definition.position,
		mood = definition.mood,
		sensation = true,
		active = function(ply, org)
			if org.otrub then return end
			local score = hg.Sensations.Strongest(definition, ply, org)
			for level = 4, 1, -1 do
				if score >= stops[level] then return level, score end
			end
		end,
		name = {unchipped = definition.name, chipped = false, simplehealth = false},
		description = {
			unchipped = function(_, _, ply, org)
				local _, hint = hg.Sensations.Strongest(definition, ply, org)
				return hint
			end,
		},
	})
end

function MB.GetVariant(ply, org)
	if org.simpleMode or hg.SimpleHealth and hg.SimpleHealth.ConVar and hg.SimpleHealth.ConVar:GetInt() > 0 then return "simplehealth" end
	if hg.IsHudChipped and hg.IsHudChipped(ply) or ply:GetNWBool("hg_chipped") then return "chipped" end
	return "unchipped"
end

local function resolve(field, variant, level, value, ply, org)
	if field == nil then return end
	if isstring(field) then return field end
	if isfunction(field) then return field(level, value, ply, org, variant) end

	local entry = field[variant]
	if entry == nil then entry = field.all end
	if entry == nil then entry = field[level] or field[#field] end
	if not entry then return end
	if isfunction(entry) then return entry(level, value, ply, org, variant) end
	if istable(entry) then return entry[level] or entry[#entry] end

	return entry
end

function MB.Evaluate(definition, ply, org, variant)
	local level, value = definition.active(ply, org, variant)
	if not level then return end
	if level == true then level = 1 end
	level = math.Clamp(math.floor(level), 1, 4)

	local name = resolve(definition.name, variant, level, value, ply, org)
	if (not name or name == "") and variant == "simplehealth" and not definition.sensation then
		variant = (hg.IsHudChipped and hg.IsHudChipped(ply) or ply:GetNWBool("hg_chipped")) and "chipped" or "unchipped"
		name = resolve(definition.name, variant, level, value, ply, org)
	end
	if not name or name == "" then return end

	local mood = definition.mood or "bad"
	if isfunction(mood) then mood = mood(level, value, ply, org) end

	return {
		id = definition.id,
		name = name,
		description = resolve(definition.description, variant, level, value, ply, org) or "",
		icon = resolve(definition.icon, variant, level, value, ply, org),
		breaksOthers = definition.breaksOthers,
		sensation = definition.sensation,
		score = definition.sensation and tonumber(value) or nil,
		level = level,
		mood = mood,
		value = MB.ShowValue[variant] and value ~= nil and tostring(value) or nil,
		scan = definition.scan and definition.scan(level, value, ply, org) or nil,
	}
end

function MB.Collect(ply, org, forcedVariant)
	local variant = forcedVariant or MB.GetVariant(ply, org)
	local list = {}
	local ranked = {}

	for _, definition in ipairs(sorted) do
		local entry = MB.Evaluate(definition, ply, org, variant)
		if entry then
			list[#list + 1] = entry
			if entry.sensation then ranked[#ranked + 1] = entry end
		end
	end

	if #ranked > MB.MaxSensations then
		table.sort(ranked, function(a, b) return (a.score or 0) > (b.score or 0) end)
		local dropped = {}
		for i = MB.MaxSensations + 1, #ranked do dropped[ranked[i]] = true end
		local kept = {}
		for _, entry in ipairs(list) do
			if not dropped[entry] then kept[#kept + 1] = entry end
		end
		list = kept
	end

	local breaking = false
	for _, entry in ipairs(list) do
		if entry.breaksOthers then breaking = true break end
	end
	if breaking then
		for _, entry in ipairs(list) do
			if not entry.breaksOthers then entry.broken = true end
		end
	end

	return list, variant
end

local function uiScale()
	return hg.UIScale and hg.UIScale() or math.Clamp(math.min(ScrW() / 1920, ScrH() / 1080), 0.65, 1.5)
end

local function ui(value)
	return value * uiScale()
end

local frameCache = {}

local function frameMaterial(name)
	local cached = frameCache[name]
	if cached == nil then
		cached = false
		for _, folder in ipairs({"vgui/moodles 3/", "vgui/hud/moodles 3/", "vgui/moodles3/"}) do
			local material = Material(folder .. name .. ".png", "smooth")
			if material and not material:IsError() then
				cached = material
				break
			end
		end
		frameCache[name] = cached
	end

	return cached or nil
end

local hover = {index = nil, scale = 1}
local appearances, lastLevels = {}, {}
local pendingTooltip

local function wrap(text, font, maxWidth)
	local key = font .. maxWidth .. text
	if wrapCache[key] then return wrapCache[key] end

	surface.SetFont(font)
	local lines, line = {}, ""
	for word in string.gmatch(text, "%S+") do
		local attempt = line == "" and word or line .. " " .. word
		if line ~= "" and surface.GetTextSize(attempt) > maxWidth then
			lines[#lines + 1] = line
			line = word
		else
			line = attempt
		end
	end
	if line ~= "" then lines[#lines + 1] = line end

	wrapCache[key] = lines
	return lines
end

local function drawFrame(x, y, size, entry, age)
	local bad = entry.mood == "bad"
	local good = entry.mood == "good"
	local severity = bad and math.Clamp((entry.level - 1) / 3, 0, 1) or 0
	local benefit = good and math.Clamp((entry.level - 1) / 3, 0, 1) or 0
	local fadeIn = math.Clamp(age * 0.8, 0, 1)
	local pulse = 0.85 + math.sin(CurTime() * 2.5) * 0.15

	if good then
		surface.SetDrawColor(176, 192, 180, 235)
	else
		surface.SetDrawColor(184, 184, 190, 235)
	end
	surface.DrawRect(x, y, size, size)

	local gradient = frameMaterial("SeverityGradient")
	if gradient and (severity > 0 or good) then
		local inset = ui(1)
		surface.SetMaterial(gradient)
		if good then
			surface.SetDrawColor(70, 235, 120, math.floor((25 + 155 * benefit) * fadeIn * pulse))
		else
			surface.SetDrawColor(255, 45, 35, math.floor((25 + 155 * severity) * fadeIn * pulse))
		end
		surface.DrawTexturedRect(x + inset, y + inset, size - inset * 2, size - inset * 2)
	end

	surface.SetDrawColor(255, math.floor(255 - 205 * severity), math.floor(255 - 215 * severity), 255)
	hg.DrawOutline(x, y, size, size, math.max(1, ui(1.5)))

	local alert = bad and entry.level >= 3 and frameMaterial("moodlealert")
	if alert then
		surface.SetMaterial(alert)
		surface.SetDrawColor(255, 255, 255, math.floor(220 * fadeIn * pulse))
		surface.DrawTexturedRect(x, y - size, size, size)
	end
end

local function drawIcon(x, y, size, entry)
	local inset = ui(2)
	local iconSize = size - inset * 2
	local material = entry.broken and frameMaterial("moodlebreak") or iconMaterial(entry.icon)

	if material then
		surface.SetMaterial(material)
		surface.SetDrawColor(255, 255, 255, 255)
		surface.DrawTexturedRect(x + inset, y + inset, iconSize, iconSize)
	elseif entry.broken then
		local own = iconMaterial(entry.icon)
		if own then
			local half = iconSize / 2
			surface.SetMaterial(own)
			surface.SetDrawColor(255, 255, 255, 255)
			surface.DrawTexturedRectUV(x + inset, y + inset - ui(3), half, iconSize, 0, 0, 0.5, 1)
			surface.DrawTexturedRectUV(x + inset + half + ui(2), y + inset + ui(3), half, iconSize, 0.5, 0, 1, 1)
		end
	else
		draw.SimpleText(string.upper(string.sub(entry.name, 1, 1)), "HG_MoodleTitle", x + size / 2, y + size / 2, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end
end

local function drawTooltip(entry, pos, mx, my)
	local color = entry.mood == "good" and Color(90, 220, 120) or Color(255, 50, 50)
	local padding, lineSpacing = ui(10), ui(4)
	local lines = wrap(entry.description, "HG_MoodleText", ui(320))
	local details = "Severity " .. entry.level .. " of 4"
	if entry.value then details = details .. " - " .. entry.value end

	surface.SetFont("HG_MoodleTitle")
	local titleW, titleH = surface.GetTextSize(entry.name)
	surface.SetFont("HG_MoodleText")
	local detailsW, detailsH = surface.GetTextSize(details)
	local lineH = select(2, surface.GetTextSize("A"))
	local textW = math.max(titleW, detailsW)
	for _, line in ipairs(lines) do textW = math.max(textW, (surface.GetTextSize(line))) end

	local totalW = textW + padding * 2
	local totalH = titleH + lineSpacing + #lines * lineH + lineSpacing + detailsH + padding * 2
	local centerX, centerY = pos.x + pos.size * 0.5, pos.y - totalH * 0.5 - ui(12)
	local parallaxX = math.Clamp((mx - centerX) * 0.1, -ui(15), ui(15))
	local parallaxY = math.Clamp((my - centerY) * 0.1, -ui(15), ui(15))
	local x = math.Clamp(centerX - totalW * 0.5 + parallaxX, ui(10), ScrW() - totalW - ui(10))
	local y = math.Clamp(pos.y - totalH - ui(12) + parallaxY, ui(10), ScrH() - totalH - ui(10))
	if y + totalH > pos.y and y < pos.y + pos.size then
		y = math.Clamp(pos.y + pos.size + ui(12), ui(10), ScrH() - totalH - ui(10))
	end

	surface.SetDrawColor(25, 25, 35, 240)
	surface.DrawRect(x, y, totalW, totalH)
	surface.SetDrawColor(color.r, color.g, color.b, 255)
	surface.DrawOutlinedRect(x, y, totalW, totalH)

	local textX, textY = x + padding, y + padding
	draw.SimpleText(entry.name, "HG_MoodleTitle", textX, textY, color_white, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
	textY = textY + titleH + lineSpacing
	for _, line in ipairs(lines) do
		draw.SimpleText(line, "HG_MoodleText", textX, textY, Color(200, 200, 200), TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
		textY = textY + lineH
	end
	draw.SimpleText(details, "HG_MoodleText", textX, textY + lineSpacing, color, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
end

local function drawBar(list)
	local now = CurTime()
	local active = {}
	for _, entry in ipairs(list) do
		active[entry.id] = true
		if not appearances[entry.id] or lastLevels[entry.id] ~= entry.level then appearances[entry.id] = now end
		lastLevels[entry.id] = entry.level
	end
	for id in pairs(appearances) do
		if not active[id] then appearances[id], lastLevels[id] = nil, nil end
	end

	local hudScale = hg.HudEdit and hg.HudEdit.Scale("moodles") or 1
	local baseSize = (HUD and HUD.status_effects_size or 62) * uiScale() * hudScale
	local spacing = math.max((HUD and HUD.status_effects_spacing or 59) * uiScale() * hudScale, baseSize + ui(4))
	local gap = spacing - baseSize
	local edgeMargin = ui(16)
	local rowMargin = edgeMargin
	local nextX = edgeMargin
	local rightEdge = ScrW() - edgeMargin
	local raw = {}
	for _, entry in ipairs(list) do
		if nextX + baseSize > rightEdge and #raw > 0 then
			nextX = edgeMargin
			rowMargin = rowMargin + baseSize + gap
		end
		raw[#raw + 1] = {x = nextX, y = ScrH() - rowMargin - baseSize, size = baseSize, entry = entry}
		nextX = nextX + baseSize + gap
	end

	local editX, editY = 0, 0
	if hg.HudEdit then
		local left, top, right, bottom = math.huge, math.huge, -math.huge, -math.huge
		for _, pos in ipairs(raw) do
			left, top = math.min(left, pos.x), math.min(top, pos.y)
			right, bottom = math.max(right, pos.x + pos.size), math.max(bottom, pos.y + pos.size)
		end
		hg.HudEdit.Limit("moodles", ui(10) - left, ui(10) - top, ScrW() - ui(10) - right, ScrH() - bottom)
		editX, editY = hg.HudEdit.Offset("moodles")
	end

	local mx, my = gui.MousePos()
	local hoveredIndex
	if mx and my and not (mx == 0 and my == 0) then
		mx, my = mx - editX, my - editY
		for index, pos in ipairs(raw) do
			if mx >= pos.x and mx <= pos.x + pos.size and my >= pos.y and my <= pos.y + pos.size then
				hoveredIndex = index
				break
			end
		end
	end
	hover.scale = Lerp(0.2, hover.scale, hoveredIndex and 1.35 or 1)

	local mouseOffsetX, mouseOffsetY = 0, 0
	if hoveredIndex then
		local hovered = raw[hoveredIndex]
		mouseOffsetX = math.Clamp((mx - hovered.x - hovered.size * 0.5) * 0.15, -ui(30), ui(30))
		mouseOffsetY = math.Clamp((my - hovered.y - hovered.size * 0.5) * 0.15, -ui(30), ui(30))
	end

	local org = LocalPlayer().new_organism or LocalPlayer().organism
	local pain = istable(org) and tonumber(org.pain) or 0
	local painX, painY = 0, 0
	if pain > 20 then
		local intensity = math.min((pain - 20) / 80, 1) * ui(5)
		painX = math.sin(now * 120) * intensity * 0.8 + math.sin(now * 70) * intensity * 0.4
		painY = math.cos(now * 2) * intensity * 0.8 + math.cos(now * 2.4) * intensity * 0.4
	end

	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	for index, pos in ipairs(raw) do
		local entry, size = pos.entry, pos.size
		local scale, iconShiftX, iconShiftY, repelX, repelY = 1, 0, 0, 0, 0

		if hoveredIndex then
			if index == hoveredIndex then
				scale, iconShiftX, iconShiftY = hover.scale, mouseOffsetX, mouseOffsetY
			else
				local hovered = raw[hoveredIndex]
				local dx, dy = pos.x - hovered.x, pos.y - hovered.y
				local distance = math.sqrt(dx * dx + dy * dy)
				if distance > 0 then
					local strength = (hover.scale - 1) * size * 0.8 / (1 + math.abs(index - hoveredIndex) * 0.3)
					repelX, repelY = dx / distance * strength, dy / distance * strength * 0.5
				end
			end
		end

		local age = now - (appearances[entry.id] or now)
		local shake = 0
		if age < 1.5 then shake = math.sin(age * 18) * (1 - age / 1.5) ^ 3 * ui(30) end

		local drawSize = size * scale
		local drawX = math.Clamp(pos.x + repelX + shake + painX - (drawSize - size) * 0.5, ui(10), ScrW() - drawSize - ui(10))
		local drawY = math.Clamp(pos.y + repelY + painY - (drawSize - size) * 0.5, ui(10), ScrH() - drawSize - ui(10))

		drawFrame(drawX, drawY, drawSize, entry, age)
		drawIcon(drawX + iconShiftX, drawY + iconShiftY, drawSize, entry)

		pos.drawX, pos.drawY, pos.drawSize = drawX, drawY, drawSize
		minX, minY = math.min(minX, drawX), math.min(minY, drawY)
		maxX, maxY = math.max(maxX, drawX + drawSize), math.max(maxY, drawY + drawSize)
	end

	if hg.HudEdit and #raw > 0 then
		hg.HudEdit.Rect("moodles", minX + editX, minY + editY, maxX - minX, maxY - minY)
	end

	if hoveredIndex then
		local pos = raw[hoveredIndex]
		pendingTooltip = {
			entry = pos.entry,
			pos = {x = pos.drawX + editX, y = pos.drawY + editY, size = pos.drawSize},
			mx = mx + editX,
			my = my + editY,
		}
	end
end

hook.Add("HUDPaint", "HG_MoodleBase", function()
	if hg.MoodlesHidden or not MB.Enabled() then return end
	if hg.MoodlesEnabled and not hg.MoodlesEnabled() then return end
	if HUD and HUD.enabled == false then return end

	local ply = LocalPlayer()
	if not IsValid(ply) or not ply:Alive() then return end

	local org = ply.new_organism or ply.organism
	if not istable(org) or org.alive == false then return end

	local list = MB.Collect(ply, org)
	if #list == 0 then
		if hg.HudEdit and hg.HudEdit.limits then hg.HudEdit.limits.moodles = nil end

		return
	end

	local alpha = hg.DeathHUDAlpha and hg.DeathHUDAlpha() or 1
	if alpha <= 0 then return end

	surface.SetAlphaMultiplier(alpha)
	pendingTooltip = nil
	local pushed = hg.HudEdit and hg.HudEdit.PushOffset("moodles")
	local ok, err = pcall(drawBar, list)
	if pushed then hg.HudEdit.PopOffset(pushed) end
	local tip = pendingTooltip
	pendingTooltip = nil
	if ok and tip then ok, err = pcall(drawTooltip, tip.entry, tip.pos, tip.mx, tip.my) end
	surface.SetAlphaMultiplier(1)
	if not ok then ErrorNoHalt(err, "\n") end
end)

MB.ChipThreats = {
	asystole = true, respiratory_arrest = true, seizure = true, consciousness = true, simple_countdown = true,
	bleeding = true, arterial_bleed = true, internal_bleed = true, hypovolemia = true, shock = true, low_blood = true,
	tissue_perfusion = true, arrhythmia = true, myocardial_perfusion = true, cardiac_output = true,
	hypoxemia = true, hypoxia = true, bradypnea = true, respiratory_depression = true, capnia = true,
	choking = true, airway_blocked = true, pneumothorax = true, hemothorax = true, hemopneumothorax = true,
	tamponade = true, pneumonia = true, spinal_cord_failure = true,
	brain_bleed = true, intracranial_pressure = true, brain_damage = true, brain_hypoxia = true, stroke_risk = true,
	organ_damage = true, organ_trauma = true, peritonitis = true, sepsis = true, acidbase = true, vascular_clot = true,
	temperature = true, poisoning = true, uremia = true, rhabdo = true, hyperkalemia = true, citrate_load = true,
}

net.Receive("hg_chip_scan", function()
	local ply = LocalPlayer()
	local org = IsValid(ply) and (ply.new_organism or ply.organism)
	if not istable(org) then return end

	local list = MB.Collect(ply, org, "chipped")
	local deadly, affecting = {}, {}

	local function addFindings(into, entry)
		if entry.scan then
			for _, line in ipairs(entry.scan) do into[#into + 1] = line end
		else
			into[#into + 1] = entry.value and (entry.name .. " - " .. entry.value) or entry.name
		end
	end

	for _, entry in ipairs(list) do
		if entry.mood == "bad" and MB.ChipThreats[entry.id] then
			if entry.level >= 3 or (MB.Get(entry.id).position or 100) < 10 then
				addFindings(deadly, entry)
			else
				addFindings(affecting, entry)
			end
		end
	end

	local body = hg.NilguyScanLines and hg.NilguyScanLines(ply, org)
	if body then
		chat.AddText(levelColors.bad[2], "Body:")
		for _, line in ipairs(body) do chat.AddText(Color(225, 225, 225), "  " .. line) end
	end

	if #deadly == 0 and #affecting == 0 then
		if not body then chat.AddText(Color(120, 175, 255), "No conditions detected.") end

		return
	end

	if #deadly > 0 then
		chat.AddText(levelColors.bad[4], "Life-threatening:")
		for _, line in ipairs(deadly) do chat.AddText(levelColors.bad[3], "  " .. line) end
	end

	if #affecting > 0 then
		chat.AddText(levelColors.bad[2], "Affecting you:")
		for _, line in ipairs(affecting) do chat.AddText(Color(225, 225, 225), "  " .. line) end
	end
end)
