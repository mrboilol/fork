AddCSLuaFile()

if ZCityConVarList then return end

ZCityConVarList = {}

local function track(functionName)
	local original = _G[functionName]

	_G[functionName] = function(name, ...)
		if isstring(name) then ZCityConVarList[name] = true end

		return original(name, ...)
	end
end

track("CreateConVar")

if CLIENT then track("CreateClientConVar") end
