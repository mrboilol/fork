if SERVER then AddCSLuaFile() end

-- 防止被多次 include（Z-City 的 loader 可能重复加载）
if _G.ZC_WORN_FIX_LOADED then return end
_G.ZC_WORN_FIX_LOADED = true

if SERVER then return end

local lastError

local function ForceNonSolid(ent)
    ent:SetSolid(SOLID_NONE)
    ent:AddSolidFlags(FSOLID_NOT_SOLID)
    ent:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
    ent:SetMoveType(MOVETYPE_NONE)
end

local function ScanWorn()
    local holders = player.GetAll()
    for _, rag in ipairs(ents.FindByClass("prop_ragdoll")) do
        holders[#holders + 1] = rag
    end

    for _, holder in ipairs(holders) do
        if IsValid(holder) and holder.GetNetVar then
            local list = holder:GetNetVar("zc_equipment")
            if istable(list) then
                for i = 1, #list do
                    local ent = Entity(list[i])
                    if IsValid(ent) and ent.GetEquiped and ent:GetEquiped() and ent:GetSolid() ~= SOLID_NONE then
                        ForceNonSolid(ent)
                    end
                end
            end
        end
    end
end

local nextScan = 0
hook.Add("Think", "ZC_WornArmorNoSolid", function()
    local now = CurTime()
    if now < nextScan then return end
    nextScan = now + 0.1

    local ok, err = pcall(ScanWorn)
    if not ok and lastError ~= err then
        lastError = err
        print("[zc_worn] scan error: " .. tostring(err))
    end
end)

-- 空手准星：不再对「穿在身上的装备」亮起拾取状态
timer.Simple(1, function()
    local ok, err = pcall(function()
        for class, swep in pairs(weapons.GetList()) do
            if istable(swep) and isfunction(swep.CanPickup) and string.find(class, "hands", 1, true) then
                local old = swep.CanPickup
                swep.CanPickup = function(self, ent)
                    if IsValid(ent) and ent.GetEquiped and ent:GetEquiped() then return false end
                    return old(self, ent)
                end
            end
        end
    end)
    if not ok then print("[zc_worn] CanPickup patch failed: " .. tostring(err)) end
end)
