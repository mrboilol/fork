hg = hg or {}
hg.Version = "i forgot"
hg.GitHub_ReposOwner = "mrboilol"
hg.GitHub_ReposName = "fork" -- please add your real git fork!

local sides = {
	["sv_"] = "sv_",
	["sh_"] = "sh_",
	["cl_"] = "cl_",
	["_sv"] = "sv_",
	["_sh"] = "sh_",
	["_cl"] = "cl_",
}

if CLIENT then
	local function CacheLocalPlayer()
		lply = LocalPlayer()
	end

	CacheLocalPlayer()
	hook.Add("InitPostEntity", "hg.CacheLocalPlayer", CacheLocalPlayer)
end

if CLIENT and not surface.__zcity_vcr_osd_mono_font_override then
	surface.__zcity_vcr_osd_mono_font_override = true

	hg.UIFontDefault = "VCR OSD Mono"
	hg.UIFonts = {"VCR OSD Mono", "I pixel u", "Lora", "Courier Prime", "Bahnschrift", "x14y24pxHeadUpDaisy", "Arial"}

	local uiFont = CreateClientConVar("hg_uifont", hg.UIFontDefault, true, false, "Typeface used for every UI text")
	local createFont = surface.CreateFont
	local uiFontDefs = {}

	local function uiFace()
		local face = uiFont:GetString()
		return face ~= "" and face or hg.UIFontDefault
	end

	function surface.CreateFont(name, data)
		if istable(data) and data.font ~= "fontello" then
			uiFontDefs[name] = table.Copy(data)
			data = table.Copy(data)
			data.font = uiFace()
		end

		return createFont(name, data)
	end

	cvars.AddChangeCallback("hg_uifont", function()
		local face = uiFace()
		for name, def in pairs(uiFontDefs) do
			local data = table.Copy(def)
			data.font = face
			createFont(name, data)
		end
	end, "hg_uifont_refresh")
end

local function AddFile(File, dir)
	local fileSide = string.lower(string.Left(File, 3))
	local fileSide2 = string.lower(string.Right(string.sub(File, 1, -5), 3))
	local side = sides[fileSide] or sides[fileSide2]
	if SERVER and side == "sv_" then
		include(dir .. File)
	elseif side == "sh_" then
		if SERVER then AddCSLuaFile(dir .. File) end
		include(dir .. File)
	elseif side == "cl_" then
		if SERVER then
			AddCSLuaFile(dir .. File)
		else
			include(dir .. File)
		end
	else
		if SERVER then AddCSLuaFile(dir .. File) end
		include(dir .. File)
	end
end

local function IncludeDir(dir)
	dir = dir .. "/"
	local files, directories = file.Find(dir .. "*", "LUA")
	if files then
		for k, v in ipairs(files) do
			if string.EndsWith(v, ".lua") then AddFile(v, dir) end
		end
	end

	if directories then
		for k, v in ipairs(directories) do
			IncludeDir(dir .. v)
		end
	end
end

local function Run()
	local time = SysTime()
	print("Loading zcity...") -- Loading homigrad :]
	hg.loaded = false
	if engine.ActiveGamemode() == "ixhl2rp" then return end
	IncludeDir("homigrad")
	hg.loaded = true
	print("Loaded zcity, " .. tostring(math.Round(SysTime() - time, 5)) .. " seconds needed")
	hook.Run("HomigradRun")
end

local function SendDirToClients(dir)
	dir = dir .. "/"
	local files, directories = file.Find(dir .. "*", "LUA")
	for _, v in ipairs(files or {}) do
		if string.EndsWith(v, ".lua") and string.lower(string.Left(v, 3)) ~= "sv_" then
			AddCSLuaFile(dir .. v)
		end
	end
	for _, v in ipairs(directories or {}) do
		SendDirToClients(dir .. v)
	end
end

if SERVER then SendDirToClients("initpost") end

local initpost
hook.Add("InitPostEntity", "zcity", function()
	initpost = true
	IncludeDir("initpost")
	print("Loading initpost...")
end)
Run()

timer.Simple(5, function()
	if not istable(ulx) then
		for i = 1, 6 do
			MsgC(Color(255, 0, 0), "WARNING: Server doesn't have ULX & ULib installed! Z-City will not work properly without it!\n")
		end
	end
	if game.SinglePlayer() then
		for i = 1, 3 do
			MsgC(Color(255, 0, 0), "WARNING: Game started in singleplayer! Z-City may not work properly until you start multiplayer game!\n")
		end
	end
end)
