if SERVER then
    util.AddNetworkString("cl_camera_lean_npc_alert")

    local ALERT_RADIUS   = 3000
    local SEND_COOLDOWN  = 0.25
    local MIN_LEAN       = 0.12
    local LEAN_TO_WORLD  = 16
    local FOV_COS        = 0.5
    -- 视野锥：FOV_COS 越大越"集中"
    --  cos(90) = 0      => 180° 全向
    --  cos(75) ≈ 0.258  => 150° 总视野
    --  cos(60) = 0.5    => 120° 总视野
    --  cos(50) ≈ 0.643  => 100° 总视野
    --  cos(45) ≈ 0.707  => 90°  总视野
    local NPC_REALERT_COOLDOWN = 2.0   -- 惊动过后多久内不重复

    -- ==== 反应时间参数 ====
    local REACT_MIN        = 0.1  -- 最短反应时间
    local REACT_MAX        = 0.6   -- 最长反应时间
    local REACT_DIST_SCALE = 0.0004 -- 每单位距离增加的反应时间（越远越慢）
    local PLAYER_LEAN_KEEP = 0.12  -- 玩家lean低于这个就算缩回去了

    local lastAlert  = {}
    local npcLastAlert = setmetatable({}, {__mode = "k"})

    -- 待惊动表：npc -> { reactAt, ply, lastSeen }
    local npcPending = setmetatable({}, {__mode = "k"})

    local BLOCK_STATES = {
        [NPC_STATE_NONE]     = true,
        [NPC_STATE_PLAYDEAD] = true,
        [NPC_STATE_PRONE]    = true,
        [NPC_STATE_DEAD]     = true,
    }

    local function canSee(npc, ply, targetPos)
        local tr = util.TraceLine({
            start  = npc:EyePos(),
            endpos = targetPos,
            filter = npc,
            mask   = MASK_BLOCKLOS
        })
        return tr.Fraction >= 0.99 or tr.Entity == ply
    end

    local SF_NPC_WAIT_TILL_SEEN   = 65536
    local SF_NPC_START_EFFICIENT  = 512
    
    local function wakeNPC(npc)
        if not IsValid(npc) then return end
    
        -- 1) 解除休眠 / efficient
        if npc.SetSaveValue then
            npc:SetSaveValue("m_bDormant",       false)
            npc:SetSaveValue("m_bForceAwake",    true)
            npc:SetSaveValue("m_bInASquad",      0)   -- 从编队脱离，避免被队长覆盖
            npc:SetSaveValue("m_bWakeSquad",     0)
        end
    
        -- 2) 处理地图 spawnflag
        if npc.GetSpawnFlags then
            local flags = npc:GetSpawnFlags()
            if bit.band(flags, SF_NPC_START_EFFICIENT) ~= 0
            or bit.band(flags, SF_NPC_WAIT_TILL_SEEN) ~= 0 then
                -- 直接清掉这两位，让 AI 常规运转
                npc:SetSpawnFlags(bit.band(flags, bit.bnot(SF_NPC_START_EFFICIENT + SF_NPC_WAIT_TILL_SEEN)))
            end
        end
    
        -- 3) 尝试通过 input 唤醒（部分 NPC 认这个）
        if npc.Fire then
            npc:Fire("Wake")
        end
    
        -- 4) 状态重置：先 NONE 强制 AI 重新评估，避免 COMBAT -> COMBAT 被忽略
        if npc.SetNPCState then
            local st = npc:GetNPCState()
            if st == NPC_STATE_NONE or st == NPC_STATE_IDLE or st == NPC_STATE_ALERT
            or st == NPC_STATE_SCRIPTED then
                npc:SetNPCState(NPC_STATE_NONE)
            end
        end
    end
    
    local function doAlert(npc, ply, leanEyePos)
        wakeNPC(npc)
    
        if npc.AddEntityRelationship then
            npc:AddEntityRelationship(ply, D_HT, 99)
        end
    
        if npc.UpdateEnemyMemory then npc:UpdateEnemyMemory(ply, leanEyePos) end
        if npc.SetEnemy         then npc:SetEnemy(ply) end
    
        if npc.SetNPCState then
            npc:SetNPCState(NPC_STATE_COMBAT)
        end
    
        if npc.ClearSchedule then npc:ClearSchedule() end
        if npc.SetSchedule  then npc:SetSchedule(SCHED_TARGET_FACE) end
        if npc.SetTarget    then npc:SetTarget(ply) end
        if npc.SetLastPosition then npc:SetLastPosition(leanEyePos) end
    end

    net.Receive("cl_camera_lean_npc_alert", function(len, ply)
        if not IsValid(ply) or not ply:Alive() then return end

        local lean = net.ReadFloat()
        if not lean then return end
        lean = math.Clamp(lean, -1, 1)
        if math.abs(lean) < MIN_LEAN then return end

        local now = CurTime()
        if (lastAlert[ply] or 0) > now then return end
        lastAlert[ply] = now + SEND_COOLDOWN

        local ang = ply:EyeAngles()
        ang.x = 0
        ang.z = 0
        local offset = Vector(0, -lean * LEAN_TO_WORLD, 0)
        offset:Rotate(ang)
        local leanEyePos = ply:EyePos() + offset

        local plyPos = ply:GetPos()

        for _, npc in ipairs(ents.FindInSphere(plyPos, ALERT_RADIUS)) do
            if not IsValid(npc) or not npc:IsNPC() or npc:Health() <= 0 then continue end

            if npc.GetNPCState then
                if BLOCK_STATES[npc:GetNPCState()] then continue end
            end

            local disp = npc.Disposition and npc:Disposition(ply) or D_HT
            if disp ~= D_HT and disp ~= D_FR then continue end

            if (npcLastAlert[npc] or 0) > now then continue end

            -- 已经有待惊动条目就不重复挂
            if npcPending[npc] then continue end

            local npcEye = npc:EyePos()
            local curEnemy = npc.GetEnemy and npc:GetEnemy() or nil
            local alreadyFighting = IsValid(curEnemy)

            -- FOV
            if not alreadyFighting then
                local toTarget = leanEyePos - npcEye
                if toTarget:LengthSqr() < 1 then continue end
                toTarget:Normalize()
                if npc:GetForward():Dot(toTarget) < FOV_COS then continue end
            end

            -- LOS
            if not canSee(npc, ply, leanEyePos) then continue end

            -- ==== 通过检测，但不立即惊动，加入待处理 ====
            local dist = npcEye:Distance(leanEyePos)
            local reactDelay = math.Rand(REACT_MIN, REACT_MAX) + dist * REACT_DIST_SCALE

            npcPending[npc] = {
                reactAt   = now + reactDelay,
                ply       = ply,
                targetPos = leanEyePos,
            }
        end
    end)

    -- 每帧处理待惊动列表
    hook.Add("Think", "cl_camera_lean_npc_pending", function()
        local now = CurTime()

        for npc, data in pairs(npcPending) do
            local ply = data.ply

            -- 条件失效 → 取消
            if not IsValid(npc) or npc:Health() <= 0 then
                npcPending[npc] = nil
                continue
            end

            if not IsValid(ply) or not ply:Alive() then
                npcPending[npc] = nil
                continue
            end

            -- 玩家必须还在侧身
            -- 用一个粗略判断：距离上次上报太久了就当收回了
            local leanFresh = (lastAlert[ply] or 0) > now - 0.4

            -- 重新计算当前侧身位置（用最新的视角）
            local ang = ply:EyeAngles()
            ang.x = 0
            ang.z = 0
            -- 因为服务端拿不到 lerp 后的 lean，这里只要玩家还在刷新信号就当作继续
            local leanEyePos = data.targetPos

            -- 玩家继续在 lean 且 NPC 还能看到 → 可以真正惊动
            local timeUp   = now >= data.reactAt
            local stillSee = canSee(npc, ply, leanEyePos)

            if not leanFresh or not stillSee then
                -- 玩家缩回去了 / 看不见了 → 取消，不给反应
                npcPending[npc] = nil
                continue
            end

            if timeUp then
                npcPending[npc] = nil
                npcLastAlert[npc] = now + NPC_REALERT_COOLDOWN
                doAlert(npc, ply, leanEyePos)
            end
        end
    end)

    hook.Add("PlayerDisconnected", "cl_camera_lean_npc_alert_cleanup", function(ply)
        lastAlert[ply] = nil
        for npc, data in pairs(npcPending) do
            if data.ply == ply then
                npcPending[npc] = nil
            end
        end
    end)

    return
end