local ChatLog = hg.ChatLog

local IsValid = IsValid
local EyePos = EyePos
local EyeAngles = EyeAngles

local HEAD_BONE = "ValveBiped.Bip01_Head1"
local VIEW_DOT = -0.1
local LOS_CLEAR_FRACTION = 0.97
local NEARBY_DIST = 250
local FAR_DIST = 1800
local VERTICAL_DIST = 160
local FRONT_YAW = 50
local BACK_YAW = 130
local OVERHEAD_LIFE = 3
local OVERHEAD_FADE = 2.5
local SPEECH_LIFE = 5
local SPEECH_FADE = 2
local MIN_YELL_LETTERS = 2

local EMOTE_COLOR = ChatLog.COLOR_AROUND
local HEARD_COLOR = ChatLog.COLOR_AROUND
local SAY_COLOR = ChatLog.COLOR_STATEMENT
local HEALS_ME = {medbandage = true, medsplint = true, medtourniquet = true, medsuture = true, medfixdisloc = true, medneedle = true, medinject = true, medpills = true}

local VOICE_ROLL_CHANCE = 0.3
local VOICE_ROLL_COOLDOWN = 20

local knownSpeakers = setmetatable({}, {__mode = "k"})
local voiceOwners = {}
local voiceRollNext = {}

local traceFilter = {}
local traceData = {filter = traceFilter, mask = MASK_VISIBLE}

function ChatLog.Name(ply)
	if not IsValid(ply) then return "Someone" end

	local name = ply.GetPlayerName and ply:GetPlayerName()
	if isstring(name) and name ~= "" then return name end

	return ply:Nick()
end

local function NameColor(ply)
	if IsValid(ply) and ply.GetPlayerColor then return ply:GetPlayerColor():ToColor() end

	return EMOTE_COLOR
end

function ChatLog.SourcePos(ent, fallback)
	if not IsValid(ent) or ent:IsDormant() then return fallback end

	local character = hg.GetCurrentCharacter(ent)
	if not IsValid(character) then return fallback end

	local bone = character:LookupBone(HEAD_BONE)
	local matrix = bone and character:GetBoneMatrix(bone)

	return matrix and matrix:GetTranslation() or fallback
end

local function ClearLine(ent, from, to)
	traceFilter[1] = LocalPlayer()
	traceFilter[2] = hg.GetCurrentCharacter(LocalPlayer())
	traceFilter[3] = ent
	traceFilter[4] = IsValid(ent) and hg.GetCurrentCharacter(ent) or ent
	traceData.start = from
	traceData.endpos = to

	return util.TraceLine(traceData).Fraction >= LOS_CLEAR_FRACTION
end

function ChatLog.IsVisible(ent, pos)
	local lply = LocalPlayer()
	if ent == lply then return true end

	local eyePos = EyePos()
	local delta = pos - eyePos
	local dist = delta:Length()
	if dist < 1 then return true end
	if delta:Dot(EyeAngles():Forward()) < dist * VIEW_DOT then return false end
	if ClearLine(ent, eyePos, pos) then return true end

	local character = IsValid(ent) and hg.GetCurrentCharacter(ent)

	return IsValid(character) and ClearLine(ent, eyePos, character:WorldSpaceCenter())
end

local function ActorPresent(actor)
	if not IsValid(actor) then return false end
	if not actor:IsDormant() then return true end

	local character = hg.GetCurrentCharacter(actor)

	return IsValid(character) and not character:IsDormant()
end

function ChatLog.DirectionPhrase(pos)
	local delta = pos - EyePos()
	local dist = delta:Length()
	if dist < NEARBY_DIST then return "right next to you" end

	local height = math.abs(delta.z)
	local flatDist = math.sqrt(delta.x * delta.x + delta.y * delta.y)
	if height > VERTICAL_DIST and height > flatDist then
		return delta.z > 0 and "above you" or "below you"
	end

	local yaw = math.AngleDifference(delta:Angle().y, EyeAngles().y)
	local absYaw = math.abs(yaw)
	local far = dist > FAR_DIST
	local side
	if absYaw <= FRONT_YAW then
		side = far and "ahead" or "in front of you"
	elseif absYaw >= BACK_YAW then
		side = "behind you"
	else
		side = yaw > 0 and "to your left" or "to your right"
	end

	return far and "in the distance " .. side or side
end

local function CompileOne(template)
	local parts = {}
	local last = 1
	for startPos, token, endPos in string.gmatch(template, "(){(%w+)}()") do
		if startPos > last then parts[#parts + 1] = string.sub(template, last, startPos - 1) end
		parts[#parts + 1] = {token}
		last = endPos
	end
	if last <= #template then parts[#parts + 1] = string.sub(template, last) end

	return parts
end

local function Compile(templates, prefix)
	if not templates then return end

	local list = {}
	for index, template in ipairs(istable(templates) and templates or {templates}) do
		list[index] = CompileOne(prefix and string.gsub(template, prefix, "") or template)
	end

	return list
end

local function Pick(list, index)
	return list[index or math.random(#list)]
end

for _, event in ipairs(ChatLog.Events) do
	event.seenParts = Compile(event.seen)
	event.heardParts = Compile(event.heard)
	event.selfParts = Compile(event.self)
	event.mineParts = Compile(event.mine)
	event.locatedParts = Compile(event.located)
	event.selfOverheadParts = Compile(event.self, "^{a} ")
	event.overheadParts = Compile(event.seen, "^{ap?} ")
end

local function TokenValue(token, ctx)
	if token == "a" then return ctx.actorName, ctx.actorColor end
	if token == "ap" then return ctx.actorName .. "'s", ctx.actorColor end
	if token == "t" then return ctx.targetSelf and "you" or ctx.targetName, not ctx.targetSelf and ctx.targetColor end
	if token == "tp" then return ctx.targetSelf and "your" or ctx.targetName .. "'s", not ctx.targetSelf and ctx.targetColor end
	if token == "w" then return ctx.weapon end
	if token == "g" then return ctx.gesture end
	if token == "part" then return ctx.part end
	if token == "bone" then return ctx.bone end
	if token == "organ" then return ctx.organ end
	if token == "vague" then return ctx.vague or "" end
	if token == "dir" then return ctx.dir end

	return ""
end

local function BuildElements(parts, ctx, textColor)
	local elements = {}
	local current

	local function Append(text, clr)
		clr = clr or textColor
		if clr ~= current then
			elements[#elements + 1] = clr
			current = clr
		end
		elements[#elements + 1] = text
	end

	for _, part in ipairs(parts) do
		if isstring(part) then
			Append(part)
		else
			Append(TokenValue(part[1], ctx))
		end
	end

	return elements
end

local function BuildText(parts, ctx)
	local buffer = {}
	for _, part in ipairs(parts) do
		buffer[#buffer + 1] = isstring(part) and part or (TokenValue(part[1], ctx))
	end

	return table.concat(buffer)
end

local function WeaponText(event, wep)
	local article = event.article or "their"
	if not IsValid(wep) or not wep.GetPrintName then return article .. " weapon" end

	return article .. " " .. string.lower(wep:GetPrintName())
end

local function WitnessCues(event, actor, target)
	if event.recovers and hg.WitnessRecovery then hg.WitnessRecovery(actor) end
	if event.witness and hg.WitnessCue then hg.WitnessCue(event.witnessTarget and target or actor, event.witness) end
end

local function AddChatLine(elements, noPopup, italic)
	if IsValid(hg.chat) and hg.chat.AddLine then hg.chat:AddLine(elements, false, noPopup, italic) end
end

local OVERHEAD_MAX = 3
local OVERHEAD_DIST = 1800
local OVERHEAD_CHECK = 0.2
local OVERHEAD_HEAD_LIFT = 12
local OVERHEAD_GAP = 10
local OVERHEAD_STEP = 4
local OVERHEAD_WRAP = 360
local OVERHEAD_LINES = 3
local OVERHEAD_OUTLINE_ALPHA = 0.85
local OVERHEAD_DARK = 50
local OVERHEAD_DARK_OUTLINE = 100
local OVERHEAD_FONT = "HomigradFontMedium"
local OVERHEAD_FONT_ITALIC = "HGOverheadItalic"

local speechEnabled = CreateClientConVar("hg_overheadchat", "1", true, false, "Toggle overhead chat messages above players heads", 0, 1)
local speechDistance = CreateClientConVar("hg_overheadchat_distance", "512", true, false, "The distance (in hammer units) at which overhead chat messages are visible, 0 = max", 0, 2048)

local overheads = {}
local overheadText = Color(255, 255, 255)
local overheadOutline = Color(0, 0, 0)

local function CreateOverheadFont()
	surface.CreateFont(OVERHEAD_FONT_ITALIC, {
		font = "Lora",
		size = math.floor(18 * math.Clamp(math.min(ScrW() / 1920, ScrH() / 1080), 0.65, 1.5) + 0.5),
		weight = 1100,
		italic = true,
		extended = true,
	})
end

CreateOverheadFont()
hook.Add("OnScreenSizeChanged", "HGOverheadFont", CreateOverheadFont)

local function WrapText(text, font, maxWidth)
	surface.SetFont(font)

	local lines = {}
	local current
	for word in string.gmatch(text, "%S+") do
		local test = current and current .. " " .. word or word
		if not current or surface.GetTextSize(test) <= maxWidth then
			current = test
		else
			lines[#lines + 1] = current
			current = word

			if #lines >= OVERHEAD_LINES then
				lines[#lines] = lines[#lines] .. "..."
				return lines
			end
		end
	end

	lines[#lines + 1] = current

	return lines
end

function hg.AddOverheadMessage(actor, text, color, life, fade, italic)
	if not IsValid(actor) or not isstring(text) or text == "" then return end

	local now = CurTime()
	local data = overheads[actor]
	if not data then
		data = {list = {}, nextCheck = 0, visible = true}
		overheads[actor] = data
	end

	local list = data.list
	local last = list[#list]
	if last and last.text == text then
		last.born = now
		return
	end

	list[#list + 1] = {text = text, color = color or color_white, born = now, life = life or OVERHEAD_LIFE, fade = fade or OVERHEAD_FADE, font = italic and OVERHEAD_FONT_ITALIC or OVERHEAD_FONT}
	while #list > OVERHEAD_MAX do table.remove(list, 1) end
end

function ChatLog.ShowSpeech(ply, text)
	if ply == LocalPlayer() then return true end
	if not speechEnabled:GetBool() then return false end

	local limit = speechDistance:GetInt()
	if limit <= 0 or limit > OVERHEAD_DIST then limit = OVERHEAD_DIST end
	if EyePos():DistToSqr(ChatLog.SourcePos(ply, ply:EyePos())) > limit * limit then return false end

	hg.AddOverheadMessage(ply, text, NameColor(ply), SPEECH_LIFE, SPEECH_FADE)

	return true
end

local function DrawOverheads()
	if next(overheads) == nil then return end

	local lply = LocalPlayer()
	if not IsValid(lply) then return end

	local now = CurTime()
	local eye = EyePos()
	local scale = hg.UIScale and hg.UIScale() or 1
	local alphaMul = hg.DeathHUDAlpha and hg.DeathHUDAlpha() or 1

	for actor, data in pairs(overheads) do
		local list = data.list
		for i = #list, 1, -1 do
			if now - list[i].born > list[i].life + list[i].fade then table.remove(list, i) end
		end

		if not IsValid(actor) or #list == 0 then
			overheads[actor] = nil
			continue
		end

		local character = hg.GetCurrentCharacter(actor)
		if not IsValid(character) or character:IsDormant() then continue end

		local top, raise
		if hg.GetTagOverhead then top, raise = hg.GetTagOverhead(actor) end
		top = top or ChatLog.SourcePos(actor, character:WorldSpaceCenter()) + Vector(0, 0, OVERHEAD_HEAD_LIFT)
		raise = raise or 0

		if data.nextCheck < now then
			data.nextCheck = now + OVERHEAD_CHECK
			data.visible = eye:DistToSqr(top) <= OVERHEAD_DIST * OVERHEAD_DIST and ChatLog.IsVisible(actor, top)
		end
		if not data.visible then continue end

		local screen = top:ToScreen()
		if not screen.visible then continue end

		local y = screen.y - (OVERHEAD_GAP + raise) * scale

		for i = #list, 1, -1 do
			local item = list[i]
			local age = now - item.born
			local alpha = (age <= item.life and 1 or 1 - (age - item.life) / item.fade) * 255 * alphaMul
			if alpha <= 0 then continue end

			item.lines = item.lines or WrapText(item.text, item.font, OVERHEAD_WRAP * scale)

			local clr = item.color
			local dark = clr.r < OVERHEAD_DARK and clr.g < OVERHEAD_DARK and clr.b < OVERHEAD_DARK
			local edge = dark and OVERHEAD_DARK_OUTLINE or 0
			overheadText.r, overheadText.g, overheadText.b, overheadText.a = clr.r, clr.g, clr.b, alpha
			overheadOutline.r, overheadOutline.g, overheadOutline.b, overheadOutline.a = edge, edge, edge, alpha * OVERHEAD_OUTLINE_ALPHA

			surface.SetFont(item.font)
			local _, lineH = surface.GetTextSize("Hg")
			y = y - lineH * #item.lines

			for line = 1, #item.lines do
				draw.SimpleTextOutlined(item.lines[line], item.font, screen.x, y + lineH * (line - 1), overheadText, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, overheadOutline)
			end

			y = y - OVERHEAD_STEP * scale
		end
	end
end

hook.Add("HUDPaint", "HGOverheadMessages", function()
	local lply = LocalPlayer()
	if not IsValid(lply) or not lply:Alive() then return end

	DrawOverheads()
end)

local function VictimOrganText(index)
	local organ = ChatLog.CritOrgans[index]
	if organ and LocalPlayer():GetNWBool("hg_chipped") then return organ.chipped end

	return table.Random(ChatLog.OrganTornThoughts)
end

local function IsChipped()
	return LocalPlayer():GetNWBool("hg_chipped")
end

local function OrganPart(event, arg)
	if not event.victimOrgan then return end

	local organ = ChatLog.CritOrgans[arg % ChatLog.ORGAN_DESTROYED_FLAG]
	if not organ then return "insides" end

	return IsChipped() and organ.part or organ.region
end

local function BonePart(arg)
	return (IsChipped() and ChatLog.CritBones[arg] or ChatLog.CritBonesBroad[arg]) or "bones"
end

local function VaguePrefix(event, arg)
	if IsChipped() then return "" end
	if event.victimOrgan then return ChatLog.CritOrgans[arg % ChatLog.ORGAN_DESTROYED_FLAG] and "something vital in " or "" end
	if event.key == "bonebreak" then return "something hard in " end

	return ""
end

net.Receive("hg_chatlog_event", function()
	local event = ChatLog.Events[net.ReadUInt(ChatLog.NET_ID_BITS)]
	local actor = net.ReadEntity()
	local target = net.ReadEntity()
	local extra = net.ReadEntity()
	local arg = net.ReadUInt(ChatLog.NET_ARG_BITS)
	local netPos = net.ReadVector()
	if not event then return end

	local lply = LocalPlayer()
	if not IsValid(lply) then return end

	local textColor = event.crit and ChatLog.COLOR_CRIT or HEALS_ME[event.key] and target == lply and ChatLog.COLOR_GOOD or EMOTE_COLOR
	if actor == lply then
		if event.mineParts then
			WitnessCues(event, actor, target)
			AddChatLine(BuildElements(Pick(event.mineParts), {targetName = ChatLog.Name(target), targetColor = NameColor(target), bone = BonePart(arg), organ = OrganPart(event, arg), vague = VaguePrefix(event, arg)}, textColor), false, true)
		end

		return
	end

	local pos = ChatLog.SourcePos(actor, netPos)
	local seen = ActorPresent(actor) and event.seenParts ~= nil and ChatLog.IsVisible(actor, pos)
	local targetSelf = target == lply
	if targetSelf and event.victimOrgan then
		if arg >= ChatLog.ORGAN_DESTROYED_FLAG then AddChatLine({ChatLog.COLOR_THOUGHT, VictimOrganText(arg - ChatLog.ORGAN_DESTROYED_FLAG)}) end

		return
	end

	if seen and event.obvious then return end

	if not seen and not (targetSelf and event.seenParts) and not event.heardParts then return end

	local ctx = {
		actorName = seen and ChatLog.Name(actor) or "Someone",
		actorColor = seen and NameColor(actor) or EMOTE_COLOR,
		targetSelf = targetSelf,
		targetName = ChatLog.Name(target),
		targetColor = NameColor(target),
		weapon = WeaponText(event, extra),
		gesture = ChatLog.Gestures[arg] or "gestures",
		bone = BonePart(arg),
		organ = OrganPart(event, arg),
		vague = VaguePrefix(event, arg),
		part = ChatLog.HitParts[arg],
	}

	if seen or (targetSelf and event.seenParts) then
		if seen then WitnessCues(event, actor, target) end

		local selfAct = event.selfParts and IsValid(target) and target == actor
		local lines = selfAct and event.selfParts or targetSelf and ctx.part and event.locatedParts or event.seenParts
		local overheadLines = selfAct and event.selfOverheadParts or event.overheadParts
		local index = math.random(#lines)
		AddChatLine(BuildElements(Pick(lines, index), ctx, textColor), seen and not targetSelf, true)
		local overhead = not event.noOverhead and (selfAct or not (event.targeted or event.interaction))
		if seen and overhead then
			hg.AddOverheadMessage(actor, BuildText(Pick(overheadLines, index), ctx), NameColor(actor), OVERHEAD_LIFE, OVERHEAD_FADE, true)
		end
		return
	end

	ctx.dir = ChatLog.DirectionPhrase(pos)
	AddChatLine(BuildElements(Pick(event.heardParts), ctx, HEARD_COLOR), false, true)
end)

local SAY_VERBS = {"says", "says", "states", "remarks", "speaks", "utters", "babbles"}
local WHISPER_VERBS = {"whispers", "whispers", "murmurs", "mutters", "breathes"}
local YELL_VERBS = {"yells", "yells", "shouts", "hollers", "bellows", "barks"}
local EXCLAIM_VERBS = {"exclaims", "exclaims", "cries", "blurts", "declares"}
local ASK_VERBS = {"asks", "asks", "inquires", "queries", "wonders aloud"}

local function SayVerb(text, whisper)
	if whisper then return table.Random(WHISPER_VERBS) end

	local letters = string.gsub(text, "[^%a]", "")
	if #letters >= MIN_YELL_LETTERS and letters == string.upper(letters) then return table.Random(YELL_VERBS) end
	if string.find(text, "!%s*$") then return table.Random(EXCLAIM_VERBS) end
	if string.find(text, "%?%s*$") then return table.Random(ASK_VERBS) end

	return table.Random(SAY_VERBS)
end

local function VoiceMismatch(ply, name)
	local owner = voiceOwners[name]
	if not IsValid(owner) then
		voiceOwners[name] = ply

		return
	end

	if owner == ply then return end

	local now = CurTime()
	if (voiceRollNext[ply] or 0) > now then return end
	voiceRollNext[ply] = now + VOICE_ROLL_COOLDOWN
	if math.random() > VOICE_ROLL_CHANCE then return end

	timer.Simple(0, function()
		AddChatLine({ChatLog.COLOR_THOUGHT, "That doesn't sound like " .. name .. "."})
	end)
end

function ChatLog.SayElements(ply, text, whisper)
	local verb = SayVerb(text, whisper)
	local quoted = " " .. verb .. ", \"" .. text .. "\""
	local pos = ChatLog.SourcePos(ply, ply:EyePos())
	local seen = ply == LocalPlayer() or ActorPresent(ply) and ChatLog.IsVisible(ply, pos)
	if seen then knownSpeakers[ply] = true end

	if seen or knownSpeakers[ply] then
		if ply ~= LocalPlayer() then VoiceMismatch(ply, ChatLog.Name(ply)) end
		if seen then return {NameColor(ply), ChatLog.Name(ply), SAY_COLOR, quoted}, true end

		return {NameColor(ply), ChatLog.Name(ply), SAY_COLOR, " " .. ChatLog.DirectionPhrase(pos) .. quoted}
	end

	return {SAY_COLOR, "Someone " .. ChatLog.DirectionPhrase(pos) .. quoted}
end
