hg = hg or {}
hg.zchatConVars = hg.zchatConVars or {}

local function RegisterZChatConVar(name, default, description, min, max, valueType, decimals)
	hg.zchatConVars[name] = {
		name = name,
		default = tostring(default),
		description = description or "",
		min = min,
		max = max,
		type = valueType or "string",
		decimals = decimals or 0
	}
end

RegisterZChatConVar("zchat_maxmessagelength", 256, "Maximum message length allowed", 32, 512, "number", 0)
local maxLength = CreateConVar("zchat_maxmessagelength", "256", {FCVAR_ARCHIVE, FCVAR_NOTIFY, FCVAR_REPLICATED}, "Maximum message length allowed")
CreateConVar("sv_bigchat", "1", {FCVAR_ARCHIVE, FCVAR_NOTIFY, FCVAR_REPLICATED}, "1 - big SS13-style zchat on the right, 0 - normal zchat", 0, 1)
CreateConVar("sv_moodles", "1", {FCVAR_ARCHIVE, FCVAR_NOTIFY, FCVAR_REPLICATED}, "1 - moodles enabled for everyone", 0, 1)
CreateConVar("sv_subrosa", "1", {FCVAR_ARCHIVE, FCVAR_NOTIFY, FCVAR_REPLICATED}, "1 - sub rosa body status hud enabled for everyone", 0, 1)

if CLIENT then
	CreateClientConVar("hg_hud_moodles", "1", true, false, "Show moodles on this client", 0, 1)
	CreateClientConVar("hg_hud_subrosa", "1", true, false, "Show the sub rosa figure on this client", 0, 1)
	CreateClientConVar("hg_hud_bigchat", "1", true, false, "Show the big chat on this client", 0, 1)
	CreateClientConVar("hg_splitchat", "0", true, false, "1 - chat pop-ups get their own hud-editable position near screen center, big chat defaults bottom left", 0, 1)

	local splitChat = GetConVar("hg_splitchat")
	function hg.SplitChatEnabled() return splitChat:GetBool() end
end

local hudConVars = {}

local function HudConVarOn(name, clientName)
	local cvar = hudConVars[name] or GetConVar(name)
	if not cvar then return true end
	hudConVars[name] = cvar

	if not cvar:GetBool() then return false end
	if not CLIENT then return true end

	local clientCvar = hudConVars[clientName] or GetConVar(clientName)
	if not clientCvar then return true end
	hudConVars[clientName] = clientCvar

	return clientCvar:GetBool()
end

function hg.MoodlesEnabled() return HudConVarOn("sv_moodles", "hg_hud_moodles") end
function hg.SubRosaEnabled() return HudConVarOn("sv_subrosa", "hg_hud_subrosa") end
function hg.BigChatEnabled() return HudConVarOn("sv_bigchat", "hg_hud_bigchat") end
function hg.ChatOnLeft() return hg.BigChatEnabled() and not hg.MoodlesEnabled() and not hg.SubRosaEnabled() end

if CLIENT then
	RegisterZChatConVar("zchat_fontsize", 9, "Font scale", 3, 60, "number", 0)
	RegisterZChatConVar("zchat_font", "Lora", "Font name", nil, nil, "string", 0)
	RegisterZChatConVar("zchat_fontaa", 1, "Font anti-aliasing", 0, 1, "bool", 0)
	RegisterZChatConVar("zchat_fontweight", 1000, "Font weight", 0, 1000, "number", 0)
	RegisterZChatConVar("zchat_hidebig", 0, "Hide the big chat box, new thoughts and actions pop up on screen instead", 0, 1, "bool", 0)

	local fontSize = CreateClientConVar("zchat_fontsize", 9, true, false, "Self explanatory", 3, 60)
	local fontName = CreateClientConVar("zchat_font", "Lora", true, false, "Self explanatory, should be available to GMod")
	local fontAA = CreateClientConVar("zchat_fontaa", 1, true, false, "Font anti-aliasing", 0, 1)
	local fontWeight = CreateClientConVar("zchat_fontweight", 1000, true, false, "Font weight", 0, 1000)
	local hideBig = CreateClientConVar("zchat_hidebig", 0, true, false, "Hide the big chat box, new thoughts and actions pop up on screen instead", 0, 1)

	function hg.BigChatHidden()
		if not hg.BigChatEnabled() then return false end
		if hideBig:GetBool() then return true end

		local ply = LocalPlayer()
		if not IsValid(ply) or not ply:Alive() then return false end

		local simple = GetConVar("hg_simplehealth")
		if not simple or simple:GetInt() <= 0 then return false end

		local org = ply.new_organism or ply.organism

		return istable(org) and org.ecgState == "asystole"
	end

	if fontName:GetString() == "VCR OSD Mono" then
		RunConsoleCommand("zchat_font", "Lora")
	end

	local function CreateChat()
		if (IsValid(hg.chat)) then
			hg.chat:Remove()
		end

		hg.chat = vgui.Create("zChatbox")
	end

	local function RefreshChatFonts()
		if IsValid(hg.chat) and hg.chat.RefreshFonts then
			hg.chat:RefreshFonts()
		end
	end

	hook.Add("InitPostEntity", "ZChat", function()
		CreateChat()
	end)

	local adminShow = ConVarExists("zb_admin_show_voicechat") and GetConVar("zb_admin_show_voicechat") or CreateClientConVar("zb_admin_show_voicechat","0",false,false,"Show voicechat panels for admins",0,1)
	hook.Add("PlayerStartVoice","RemoveVoicePanles",function(ply)
		if !IsValid(ply) then return end
		local lply = LocalPlayer()
		if IsValid(lply) and lply:IsAdmin() and adminShow:GetBool() then return end

		local other_alive = (ply:Alive() and LocalPlayer() != ply) or (ply.organism and (ply.organism.otrub or (ply.organism.brain and ply.organism.brain > 0.05)))

		return other_alive or nil
	end)

	-- CreateChat()

	hook.Add("PlayerBindPress", "ZChat", function(client, bind, pressed)
		bind = bind:lower()

		if (bind:find("messagemode") and pressed) then
			if not IsValid(hg.chat) then
				CreateChat()
			end

			if IsValid(hg.chat) then
				hg.chat:SetActive(true)
			end

			return true
		end
	end)

	hook.Add("OnShowZCityPause", "ZChat", function()
		if !IsValid(hg.chat) or !hg.chat:GetActive() then return end
		hg.chat:SetActive(false)

		return false
	end)

	hook.Add("HUDShouldDraw", "ZChat", function(name)
		if (name == "CHudChat") then
			return false
		end
	end)

	net.Receive("zChatMessage", function(len)
		local speaker = net.ReadEntity()
		local text = net.ReadString()
		local bWhisper = net.ReadBool()

		speaker.ChatWhisper = bWhisper

		CHAT_SPEAKER = speaker

		local supressed = hook.Run("OnPlayerChat", speaker, text, false, speaker:Alive(), bWhisper)
		if !supressed then
			chat.AddText(speaker, ": ", text)
		end

		CHAT_SPEAKER = nil
	end)

	net.Receive("zChatGlobalMessage", function(len)
		local buffer = net.ReadTable()

		chat.AddText(unpack(buffer))
	end)

	hook.Add("ChatText", "ZChat", function(index, name, text, messageType)
		if (IsValid(hg.chat)) then
			hg.chat:AddMessage(color_white, text)
		end
	end)

	function chat.AddText(...)
		if (IsValid(hg.chat)) then
			hg.chat:AddMessage(...)
		end

		-- log chat message to console
		local text = {}

		for _, v in ipairs({...}) do
			if (istable(v) or isstring(v)) then
				text[#text + 1] = v
			elseif (isentity(v) and v:IsPlayer()) then
				text[#text + 1] = team.GetColor(v:Team())
				text[#text + 1] = v:Name()
			elseif (type(v) != "IMaterial") then
				text[#text + 1] = tostring(v)
			end
		end

		text[#text + 1] = "\n"
		MsgC(unpack(text))
	end

	local function LoadFonts()
		local size = fontSize:GetFloat()
		local font = fontName:GetString()
		local fontAntiAliasing = fontAA:GetBool()
		local fontW = fontWeight:GetFloat()

		surface.CreateFont("zChatFont", {
			font = font,
			size = ScreenScale(size),
			extended = true,
			weight = fontW,
			antialias = fontAntiAliasing
		})

		surface.CreateFont("zChatFontItalic", {
			font = font,
			size = ScreenScale(size),
			extended = true,
			weight = fontW,
			italic = true,
			antialias = fontAntiAliasing
		})

		surface.CreateFont("zChatFontSmall", {
			font = font,
			size = ScreenScale(4),
			extended = true,
			weight = fontW,
			antialias = fontAntiAliasing
		})

		surface.CreateFont("zChatFontHat", {
			font = font,
			size = ScreenScale(5),
			extended = true,
			weight = fontW,
			antialias = fontAntiAliasing
		})

		surface.CreateFont("ZB_ProotOSChat", {
			font = "Ari-W9500",
			size = ScreenScale(size),
			extended = true,
			weight = fontW,
			antialias = fontAntiAliasing
		})

		surface.CreateFont("BerserkChatFont", {
			font = "Who asks Satan",
			size = ScreenScale(size + 3),
			extended = true,
			weight = 0,
			antialias = fontAntiAliasing
		})
	end

	cvars.AddChangeCallback("zchat_fontsize", function()
		LoadFonts()
		RefreshChatFonts()
	end)

	cvars.AddChangeCallback("zchat_font", function()
		LoadFonts()
		RefreshChatFonts()
	end)

	cvars.AddChangeCallback("zchat_fontaa", function()
		LoadFonts()
		RefreshChatFonts()
	end)

	cvars.AddChangeCallback("zchat_fontweight", function()
		LoadFonts()
		RefreshChatFonts()
	end)

	concommand.Add("zchat_reload", function()
		LoadFonts()
		RefreshChatFonts()
	end)

	hook.Add("OnScreenSizeChanged", "ZChat", function()
		LoadFonts()
		if IsValid(hg.chat) and hg.chat.ApplySavedBounds then hg.chat:ApplySavedBounds() end
		RefreshChatFonts()
	end)

	LoadFonts()

	hook.Add("ModifyMessageBuffer", "ChatFont", function(buffer, speaker)
		if !IsValid(speaker) or !speaker:IsPlayer() then return end

		if speaker.PlayerClassName == "furry" then
			buffer[#buffer + 1] = "<font=ZB_ProotOSChat>"
		elseif speaker:IsBerserk() then
			buffer[#buffer + 1] = "<font=BerserkChatFont>"
		end
	end)

	hook.Add("StartChat", "TypingBool", function()
		net.Start("zChatTyping")
			net.WriteBool(true)
		net.SendToServer()
	end)

	hook.Add("FinishChat", "TypingBool", function()
		net.Start("zChatTyping")
			net.WriteBool(false)
		net.SendToServer()
	end)

	local META = FindMetaTable("Player")

	function META:IsTyping()
		return self:GetNetVar("bIsTyping")
	end

	local ghost = Color(118, 159, 255)
	local dead = Color(255, 0, 0)
	hook.Add("OnPlayerChat", "ZChatDead", function(ply, text, bTeam, bDead, bWhisper)
		if ( ply:IsPlayer() and !ply:Alive() ) then
			chat.AddText( dead, "*DEAD* ", ghost, ply:Nick(), ghost, ": "..text )
			return true
		end
	end)
else
	util.AddNetworkString("zChatMessage")
	util.AddNetworkString("zChatGlobalMessage")
	util.AddNetworkString("zChatTyping")

	net.Receive("zChatMessage", function(len, ply)
		local text = net.ReadString()

		if ply.organism and ply.organism.muteChat then return end

		local maxLen = maxLength:GetInt()

		if (text:utf8len() > maxLen) then
			text = text:utf8sub(0, maxLen)
		end


		-- ZChat's PlayerSay hook returns an empty string, so later PlayerSay hooks
		-- can miss this message. Run A-Z speech directly on this server path.
		if HG_CHAT_SPEECH and HG_CHAT_SPEECH.Speak then
			ply.HGChatSpeechText = text
			ply.HGChatSpeechAt = CurTime() + 0.1
			HG_CHAT_SPEECH:Speak(ply, text)
		end

		hook.Run("PlayerSay", ply, text)
	end)

	hook.Add("PlayerSay", "ZChat", function(ply, text)
		if not IsValid(ply) then return "" end
		if ply.organism and ply.organism.muteChat then return "" end
		if ply:GetNWBool("ulx_muted", false) then
			if ULib and ULib.tsayError then
				ULib.tsayError(ply, "You are muted, and therefore cannot speak! Use asay for admin chat if urgent.", true)
			end
			return ""
		end

 		local txtTbl = {text}
		hook.Run("HG_PlayerSay", ply, txtTbl, text) // our shit gets called later
		text = isstring(txtTbl[1]) and txtTbl[1] or text // checks to see if shit hits the ceiling

		if ply:Alive() and ply.organism and ply.organism.otrub then return end

		ply.ChatWhisper = ply:Alive() and ply.ChatWhisper or false

		local rf = RecipientFilter()
		local rfCipher = RecipientFilter()
		local cipher = hg.Dialect and hg.Dialect.Encrypt and hg.Dialect.Active(ply) == "combine" and hg.Dialect.Encrypt(text)
		-- local checkdist = ply.ChatWhisper and 128 * 128 or 1024 * 1024
		for i, plya in player.Iterator() do
			if plya:Alive() and plya.organism and plya.organism.otrub then continue end
			if plya:Alive() and !ply:Alive() then continue end

			if (hook.Run("PlayerCanSeePlayersChat", text, false, plya, ply)) then
				if cipher and not hg.Dialect.Knows(plya) then
					rfCipher:AddPlayer(plya)
				else
					rf:AddPlayer(plya)
				end
			end
		end

		net.Start("zChatMessage")
			net.WriteEntity(ply)
			net.WriteString(text)
			net.WriteBool(ply.ChatWhisper)
		net.Send(rf)

		if cipher then
			net.Start("zChatMessage")
				net.WriteEntity(ply)
				net.WriteString(cipher)
				net.WriteBool(ply.ChatWhisper)
			net.Send(rfCipher)
		end

		-- log chat message to console
		local textConsole = {}

		textConsole[#textConsole + 1] = ply:GetPlayerColor():ToColor()
		textConsole[#textConsole + 1] = ply:GetNWString("PlayerName", ply:Nick())
		textConsole[#textConsole + 1] = color_white
		textConsole[#textConsole + 1] = ": " .. text

		textConsole[#textConsole + 1] = "\n"

		MsgC(unpack(textConsole))

		hook.Run("PostPlayerSay", client, chatType, text)
		return ""
	end)

	net.Receive("zChatTyping", function(len, ply)
		ply:SetNetVar("bIsTyping", net.ReadBool())
	end)

	local META = FindMetaTable("Player")

	function META:IsTyping()
		return self:GetNetVar("bIsTyping")
	end

	function META:zChatPrint(...)
		net.Start("zChatGlobalMessage")
			net.WriteTable({...})
		net.Send(self)
	end

	function zChatPrint(...)
		net.Start("zChatGlobalMessage")
			net.WriteTable({...})
		net.Broadcast()
	end
end
