hg = hg or {}
hg.ZCityInventoryAddonEnabled = true
hg.ZCityInventoryAddonFileGuards = hg.ZCityInventoryAddonFileGuards or {}
if hg.ZCityInventoryAddonFileGuards["new_inventory_sv"] then return end
hg.ZCityInventoryAddonFileGuards["new_inventory_sv"] = true

util.AddNetworkString("NI_SelectWeapon")

net.Receive("NI_SelectWeapon", function(len, ply)
	local wep = net.ReadEntity()
	if IsValid(wep) and ply:HasWeapon(wep:GetClass()) and wep:GetOwner() == ply and ply:GetActiveWeapon() ~= wep then
		ply:SelectWeapon(wep)
	end
end)
