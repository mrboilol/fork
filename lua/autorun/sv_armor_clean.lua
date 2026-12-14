--[[-------------------------------------------------------------------------
    Z-City Better Medical · 护甲脏数据清理

    Z-City 的 hg.armor 是「各 addon 各自注册」的共享表，玩家身上只存护甲 id。
    一旦注册方没加载 / id 改名 / 旧档残留，hg.armor[slot][id] 就是 nil，
    sh_equiprender 的 DrawArmors 会直接索引报错。

    这里定期把玩家（和尸体）身上「在 hg.armor 里不存在」的 id 清掉，
    并把结果写回 NetVar("Armor")，客户端也就不会再读到脏数据。
---------------------------------------------------------------------------]]

if SERVER then
    local cvEnable = CreateConVar("hg_iem_clean_armor", "1", FCVAR_ARCHIVE,
        "清理玩家身上 hg.armor 里已不存在的护甲 id（0 关闭）", 0, 1)
    local cvLog = CreateConVar("hg_iem_clean_armor_log", "1", FCVAR_ARCHIVE,
        "清理护甲时是否在服务端打印日志（0 关闭）", 0, 1)

    local function GetArmorTable(ent)
        if istable(ent.armors) then return ent.armors end
        if ent.GetNetVar then
            local nv = ent:GetNetVar("Armor")
            if istable(nv) then return nv end
        end
        return nil
    end

    local function Sanitize(ent)
        if not IsValid(ent) then return 0, nil end
        if not hg or not istable(hg.armor) then return 0, nil end

        local armors = GetArmorTable(ent)
        if not armors then return 0, nil end

        local removed = {}
        for placement, id in pairs(armors) do
            local slot = hg.armor[placement]
            local bad = false
            if not slot then
                bad = true
            elseif id ~= nil and not slot[id] then
                bad = true
            end
            if bad then
                armors[placement] = nil
                removed[#removed + 1] = placement .. "=" .. tostring(id)
            end
        end

        if #removed > 0 then
            if ent.SetNetVar then ent:SetNetVar("Armor", armors) end
            ent.modelArmor = nil
            if cvLog:GetBool() then
                print("[ZCity Medical] 清理无效护甲: " .. table.concat(removed, ", ")
                    .. (ent:IsPlayer() and (" | " .. ent:Nick()) or (" | " .. ent:GetClass())))
            end
        end
        return #removed, removed
    end

    -- 玩家出生后延迟清理：给职业/护甲注册留出时间
    hook.Add("PlayerSpawn", "HG_IEM_CleanArmor", function(ply)
        if not cvEnable:GetBool() then return end
        timer.Simple(3, function()
            if IsValid(ply) then Sanitize(ply) end
        end)
        timer.Simple(12, function()
            if IsValid(ply) then Sanitize(ply) end
        end)
    end)

    hook.Add("PlayerInitialSpawn", "HG_IEM_CleanArmorInit", function(ply)
        if not cvEnable:GetBool() then return end
        timer.Simple(8, function()
            if IsValid(ply) then Sanitize(ply) end
        end)
    end)

    -- 尸体同理：尸体的 Armor 是从玩家身上拷过去的
    hook.Add("OnEntityCreated", "HG_IEM_CleanArmorRagdoll", function(ent)
        if not cvEnable:GetBool() then return end
        timer.Simple(1, function()
            if not IsValid(ent) then return end
            if ent:GetClass() ~= "prop_ragdoll" then return end
            if GetArmorTable(ent) then Sanitize(ent) end
        end)
    end)

    -- 兜底轮询：处理运行中才出现的脏数据（每 20 秒，开销很小）
    timer.Create("HG_IEM_CleanArmorSweep", 20, 0, function()
        if not cvEnable:GetBool() then return end
        for _, ply in ipairs(player.GetAll()) do
            Sanitize(ply)
        end
    end)

    concommand.Add("hg_iem_clean_armor_now", function(ply)
        local total = 0
        for _, p in ipairs(player.GetAll()) do
            local n = Sanitize(p)
            total = total + n
        end
        local msg = "[ZCity Medical] 立即清理完成，移除条目: " .. total
        if IsValid(ply) then ply:PrintMessage(HUD_PRINTCONSOLE, msg) end
        print(msg)
    end, nil, "立刻清理所有玩家身上的无效护甲 id")
end
