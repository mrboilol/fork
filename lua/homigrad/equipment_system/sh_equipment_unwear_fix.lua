--[[----------------------------------------------------------------------------
    zc_equipment_unwear_fix.lua   (v3 · 不再包任何核心函数)
    退出服务器时 ent_zcity_equipment_base.lua:227: attempt to index a nil value

    报错:
      [Z-City] lua/entities/ent_zcity_equipment_base.lua:227: attempt to index a nil value
        1. Unwear - ...:227
        2. unknown - ...:251     -- OnRemove -> Unwear(WearOwner)

    根因:
      Unwear() 里 :221 / :227 直接点 hg.eyeTrace() 的返回值：
          self:SetPos(entUser:IsPlayer() and hg.eyeTrace(entUser).StartPos or ...)
          phys:AddVelocity(entUser:IsPlayer() and hg.eyeTrace(entUser).Normal * 65 or ...)
      而 hg.eye() 在「玩家实体已经失效 / 模型没有 ValveBiped.Bip01_Neck1 骨骼」时
      会直接 return、不给 start，hg.eyeTrace() 于是返回 nil -> nil.Normal 崩。
      退出服务器时 Z-City 先删玩家、再删挂在玩家身上的装备：
      OnRemove -> Unwear(WearOwner)，正好命中。

    重要（v3 为什么改成现在这样）:
      v1/v2 是「包一层 hg.eye + 包一层 Unwear」来兜底。
      这两个都在 Z-City 的核心路径上（hg.eye 被 HUD/武器/菜单绘制大量调用），
      换到新版 Z-City 之后这种打补丁的方式反而会让客户端出错、菜单打不开。
      所以 v3 改成**只做一件事**：

        在 PlayerDisconnected 时，把该玩家身上所有装备的 WearOwner 清空。
        OnRemove() 第一行就是 `if !IsValid(self.WearOwner) then return end`，
        WearOwner 为空 -> 根本不会调用 Unwear -> :227 永远不会执行到。

      不包 hg.eye、不包 Unwear、不碰任何 hook 返回值，纯被动清理。

    安装:
      lua/autorun/zc_equipment_unwear_fix.lua   （只有服务端生效）
---------------------------------------------------------------------------]]

if not SERVER then return end

-- 防止被多次 include（Z-City 的 loader 可能重复加载）
if _G.ZC_UNWEAR_FIX_LOADED then return end
_G.ZC_UNWEAR_FIX_LOADED = true

local function ClearWearOwner(ply)
    if not IsValid(ply) or not ply.GetNetVar then return end

    local list = ply:GetNetVar("zc_equipment")
    if not istable(list) then return end

    for i = 1, #list do
        local ent = Entity(list[i])
        if IsValid(ent) then
            -- OnRemove 里就是靠这个判断要不要调 Unwear
            ent.WearOwner = nil
        end
    end
end

hook.Add("PlayerDisconnected", "ZC_EquipmentWearOwnerClear", function(ply)
    ClearWearOwner(ply)
end)
