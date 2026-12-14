if SERVER then AddCSLuaFile() end

-- 防止被多次 include（Z-City 的 loader 可能重复加载）
if _G.ZC_WEIGHT_FIX_LOADED then return end
_G.ZC_WEIGHT_FIX_LOADED = true

-- 槽位 -> 重量（参考旧系统 sh_armorstuff 里的 mass 值）
local SLOT_WEIGHT = {
    [4]  = 2,    -- HEAD        头盔
    [5]  = 1,    -- FACE        面罩
    [6]  = 0.5,  -- EYES        NVG
    [7]  = 1,    -- EARS

    [8]  = 8,    -- TORSO       胸挂
    [9]  = 1,    -- UPPERARM_L
    [10] = 0.5,  -- FOREARM_L
    [11] = 1,    -- UPPERARM_R
    [12] = 0.5,  -- FOREARM_R

    [13] = 3,    -- BELLY

    [14] = 5,    -- PELVIS
    [15] = 1.5,  -- THIGH_L
    [16] = 1,    -- SHIN_L
    [17] = 1.5,  -- THIGH_R
    [18] = 1,    -- SHIN_R
}

local DEFAULT_WEIGHT = 1.5
local ARMOR_SLOT_MIN = ZC_ARMOR_SLOT_HEAD or 4

-- 只算护甲槽(>=4)；衣服(ZC_CLOTHES_SLOT_* = 0..3)和没有槽位的杂物不算重量。
-- 一件装备可能占多个槽（比如头盔同时占 head/face/ears），取最大值而不是累加。
local function EquipmentWeight(ent)
    if not IsValid(ent) then return 0 end

    if isnumber(ent.Weight) then return ent.Weight end
    if isnumber(ent.ArmorWeight) then return ent.ArmorWeight end

    local slots = ent.SlotOccupation
    if not istable(slots) then return 0 end

    local best = 0
    for slot in pairs(slots) do
        if isnumber(slot) and slot >= ARMOR_SLOT_MIN then
            local w = SLOT_WEIGHT[slot] or DEFAULT_WEIGHT
            if w > best then best = w end
        end
    end
    return best
end

local installed = false

local function Install()
    if installed then return true end
    if not hg or not isfunction(hg.CalculateWeight) then return false end

    local oldCalculate = hg.CalculateWeight

    hg.CalculateWeight = function(ply, maxweight)
        local mul = oldCalculate(ply, maxweight)

        if not IsValid(ply) or not ply.GetNetVar then return mul end
        if not isnumber(mul) or mul <= 0 then return mul end

        maxweight = tonumber(maxweight) or 140
        if maxweight <= 0 then return mul end

        local list = ply:GetNetVar("zc_equipment")
        if not istable(list) or #list < 1 then return mul end

        local extra = 0
        for i = 1, #list do
            extra = extra + EquipmentWeight(Entity(list[i]))
        end
        if extra <= 0 then return mul end

        -- 从旧结果反推基础重量，加上新装备后再用同样的公式算一遍
        local weight = (1 / mul - 1) * maxweight
        return 1 / ((weight + extra) / maxweight + 1)
    end

    installed = true
    return true
end

hook.Add("InitPostEntity", "ZC_WeightFix_Install", Install)

-- hg.CalculateWeight 是 Z-City loader 之后才有的，多试几次
timer.Simple(2, Install)
timer.Simple(8, Install)

if SERVER then
    hook.Add("HG_PlayerFootstep_Notify", "ZC_EquipFootstepRattle", function(ply, pos, foot, sound, volume, rf)
        if not IsValid(ply) then return end

        -- 旧护甲系统已经在 sh_footsteps.lua:54 放过了，别重复
        if ply:GetNetVar("Armor", {})["torso"] then return end

        local torso = ply.GetEquipmentBySlot and ply:GetEquipmentBySlot(ZC_ARMOR_SLOT_TORSO or 8)
        if not IsValid(torso) then return end

        local len = ply:GetVelocity():Length()
        local vol = math.min(len / 100, 0.89)
        if isfunction(changePitch) then vol = changePitch(vol) end

        EmitSound("arc9_eft_shared/weapon_generic_rifle_spin" .. math.random(9) .. ".ogg",
            pos, ply:EntIndex(), CHAN_AUTO, vol, 80)
    end)
end
