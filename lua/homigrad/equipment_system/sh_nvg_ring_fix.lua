if SERVER then AddCSLuaFile() end

-- 防止被多次 include（Z-City 的 loader 可能重复加载）
if _G.ZC_NVG_RING_FIX_LOADED then return end
_G.ZC_NVG_RING_FIX_LOADED = true

-- ============================================================ 服务端 =========
if SERVER then
    util.AddNetworkString("ZC_ToggleNVG")

    net.Receive("ZC_ToggleNVG", function(_, ply)
        if not IsValid(ply) or not ply:Alive() then return end
        if ply.organism and ply.organism.otrub then return end

        local list = ply:GetNetVar("zc_equipment", {})
        if not istable(list) then return end

        for i = 1, #list do
            local ent = Entity(list[i])
            if IsValid(ent) and isfunction(ent.Enable) then
                ent:Enable(ply)
                return
            end
        end
    end)

    return
end

-- ============================================================ 客户端 =========
local function GetToggleable(ply)
    local list = ply:GetNetVar("zc_equipment", {})
    if not istable(list) then return nil end

    for i = 1, #list do
        local ent = Entity(list[i])
        if IsValid(ent) and isfunction(ent.Enable) then
            return ent
        end
    end
    return nil
end

local function RequestToggle()
    net.Start("ZC_ToggleNVG")
    net.SendToServer()
end

-- 轮盘菜单：CreateRadialMenu 每次刷新都会重跑所有 radialOptions hook
hook.Add("radialOptions", "zc_nvg_ring", function()
    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() then return end
    if ply.organism and ply.organism.otrub then return end

    local ent = GetToggleable(ply)
    if not IsValid(ent) then return end

    local on = isfunction(ent.GetEnabled) and ent:GetEnabled()

    hg.radialOptions = hg.radialOptions or {}
    hg.radialOptions[#hg.radialOptions + 1] = {
        function() RequestToggle() end,
        on and "Disable NVG" or "Enable NVG",
    }
end)
