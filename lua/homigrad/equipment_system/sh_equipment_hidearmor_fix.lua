if not CLIENT then return end

-- 防止被多次 include（Z-City 的 loader 可能重复加载）
if _G.ZC_HIDEARMOR_FIX_LOADED then return end
_G.ZC_HIDEARMOR_FIX_LOADED = true

local HOOK = "CoolPostDrawAppearance"
local ORIG_ID = "zc_equipmentDraw"
local OUR_ID = "zc_equipmentRender_hidefix"

local lastError

local function SafeCall(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and lastError ~= err then
        lastError = err
        print("[zc_hidearmor] error: " .. tostring(err))
    end
    return ok
end

local function ResolveOwner(holder)
    if not IsValid(holder) then return nil end
    if holder:IsPlayer() then return holder end
    -- 假尸体(FakeRagdoll) -> 找到操作它的玩家；真正的死亡 ragdoll 没有 owner
    if hg and hg.RagdollOwner then
        local owner = hg.RagdollOwner(holder)
        if IsValid(owner) then return owner end
    end
    return nil
end

-- 隐藏规则(和旧版一致):
--   活着的玩家 -> 看 HideArmorRender
--   死了 / 尸体(ragdoll) -> 一律显示
local function IsArmorHidden(ply, ent)
    local owner = ResolveOwner(ply) or ResolveOwner(ent)
    if not IsValid(owner) then return false end
    if not owner:Alive() then return false end
    return owner:GetNetVar("HideArmorRender", false)
end

-- 只隐藏护甲，别把衣服(ZC_CLOTHES_SLOT_*=0..3)一起藏了
local ARMOR_SLOT_MIN = ZC_ARMOR_SLOT_HEAD or 4

local function IsArmor(ent)
    local slots = ent.SlotOccupation
    if not istable(slots) then return false end
    for slot in pairs(slots) do
        if isnumber(slot) and slot >= ARMOR_SLOT_MIN then
            return true
        end
    end
    return false
end

-- 和 ent_zcity_equipment_base.lua:262 的 zc_equipmentDraw 一样的绘制逻辑，
-- 只多了「隐藏护甲」这一层判断
local function DrawEquipmentUnsafe(ent, ply)
    if not IsValid(ply) then return end

    local Equipment = ply:GetNetVar("zc_equipment", {})
    if not istable(Equipment) or #Equipment < 1 then return end

    local hidden = IsArmorHidden(ply, ent)

    for i = 1, #Equipment do
        local Equip = Entity(Equipment[i])
        if IsValid(Equip) and Equip.RenderOnBody then
            if not (hidden and IsArmor(Equip)) then
                Equip:RenderOnBody(ent)
            end
        end
    end
end

local function DrawEquipment(ent, ply)
    SafeCall(DrawEquipmentUnsafe, ent, ply)
end

local function Install()
    local tbl = hook.GetTable()[HOOK]
    if tbl and tbl[ORIG_ID] then
        hook.Remove(HOOK, ORIG_ID)
    end

    tbl = hook.GetTable()[HOOK]
    if not (tbl and tbl[OUR_ID]) then
        hook.Add(HOOK, OUR_ID, DrawEquipment)
    end
end

hook.Add("InitPostEntity", "ZC_HideArmorRender_Install", function()
    SafeCall(Install)
end)

-- 每 2 秒巡检一次，防止 Z-City 自己的 hook 在加载顺序更晚时又加回来
local nextCheck = 0
hook.Add("Think", "ZC_HideArmorRender_Ensure", function()
    local now = CurTime()
    if now < nextCheck then return end
    nextCheck = now + 2
    SafeCall(Install)
end)
