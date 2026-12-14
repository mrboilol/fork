if not SERVER then return end

-- 防止被多次 include（Z-City 的 loader 可能重复加载）
if _G.ZC_HEADCRAB_FIX_LOADED then return end
_G.ZC_HEADCRAB_FIX_LOADED = true

local SLOT_HEAD = ZC_ARMOR_SLOT_HEAD or 4
local SLOT_FACE = ZC_ARMOR_SLOT_FACE or 5

-- 和 sv_input.lua:298 的 headcrabs 表保持一致（多写一个 poison 当保险）
local HEADCRABS = {
    ["npc_headcrab"] = true,
    ["npc_headcrab_fast"] = true,
    ["npc_headcrab_black"] = true,
    ["npc_headcrab_poison"] = true,
}

local function GetHeadGear(ply)
    if not ply.GetEquipmentBySlot then return nil end
    for _, slot in ipairs({ SLOT_HEAD, SLOT_FACE }) do
        local ent = ply:GetEquipmentBySlot(slot)
        if IsValid(ent) and isfunction(ent.Unwear) then
            return ent
        end
    end
    return nil
end

-- 优先级要比默认 0 高，保证在 sv_input.lua 的 "homigrad-damage" 之前跑
hook.Add("EntityTakeDamage", "ZC_HeadcrabHelmetBlock", function(ent, dmgInfo)
    if not IsValid(ent) or not ent:IsPlayer() then return end
    if not dmgInfo then return end
    if ent:GetNetVar("headcrab") then return end
    if ent.PlayerClassName == "headcrabzombie" then return end

    local attacker = dmgInfo:GetAttacker()
    if not IsValid(attacker) or not attacker:IsNPC() then return end

    local class = attacker:GetClass()
    if not HEADCRABS[class] then return end

    -- 和旧版 CanEquipArmor 的 5 秒冷却对齐：冷却期间就算又戴上也不挡
    if (ent.ArmorCD or 0) > CurTime() then return end

    local gear = GetHeadGear(ent)
    if not IsValid(gear) then return end

    ent.ArmorCD = CurTime() + 5
    ent.PreZombClass = nil

    hook.Run("ZC_HeadcrabBlocked", ent, gear, attacker)

    -- 脱掉并丢出去（Unwear 会把实体变回物理体、扔到视线前方）
    gear:Unwear(ent)

    -- 关键：把攻击者换成 world，让 sv_input.lua 的附身分支跳过。
    -- 这样猎头蟹不会被后面那句 dmgInfo:GetAttacker():Remove() 删掉。
    dmgInfo:SetAttacker(game.GetWorld())

    -- 头盔挡住了就不该再吃这次伤害
    -- （sv_input.lua:1060 还会 ScaleDamage(0.15)，所以两边都归零才稳）
    dmgInfo:SetDamage(0)
    dmgInfo:ScaleDamage(0)
    dmgInfo:SetDamageForce(vector_origin)
end, 1000)
