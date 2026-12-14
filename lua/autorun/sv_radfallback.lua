--[[--------------------------------------------------------------------------
	Better Medical - anti-radiation fallback

	Without Hardcore Medical there is no radiation dose/window system. In that
	case the anti-radiation tablets provide a short window of reduced radiation
	organ damage. If Hardcore is present, Hardcore's radiation module owns the
	effect and this wrapper steps aside to avoid double reduction.
--------------------------------------------------------------------------]]

local installed = false

local function HardcoreActive()
	return hg
		and hg.hardcoreMedical
		and type(hg.hardcoreMedical.GetRadiationDose) == "function"
end

local function Install()
	if installed then return end
	if not (hg and hg.organism and type(hg.organism.RadDamage) == "function") then return end
	installed = true

	local oldRadDamage = hg.organism.RadDamage
	hg.organism.RadDamage = function(org, dmg, dmgInfo)
		if not org or not dmg or dmg <= 0 then
			return oldRadDamage(org, dmg, dmgInfo)
		end

		-- Hardcore handles dose, window and necrosis itself.
		if HardcoreActive() then
			return oldRadDamage(org, dmg, dmgInfo)
		end

		if (tonumber(org.zc_radProtectionUntil) or 0) > CurTime() then
			local mul = math.Clamp(tonumber(org.zc_radProtectionMul) or 1, 0.05, 1)
			dmg = dmg * mul
		end

		return oldRadDamage(org, dmg, dmgInfo)
	end
end

timer.Simple(0, Install)
timer.Create("zc_bm_radiation_fallback_install", 1, 10, function()
	Install()
	if installed then timer.Remove("zc_bm_radiation_fallback_install") end
end)
