AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

ENT.Model = "models/phobias/general/snaphook/snap_hook.mdl"
ENT.RopeMat = "cable/cable2"
ENT.MaxLength = 1500
ENT.DetachCD = 0.5

function ENT:Initialize()
	self:SetModel(self.Model)
	self:SetMaterial("models/shiny")
	self:SetColor(Color(10, 10, 10))
	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_VPHYSICS)
	self:SetSolid(SOLID_VPHYSICS)
	self:DrawShadow(true)
	self:SetCollisionGroup(COLLISION_GROUP_DEBRIS)

	local phys = self:GetPhysicsObject()
	if IsValid(phys) then
		phys:SetMass(20)
		phys:SetMaterial("metal")
		phys:SetDragCoefficient(0)
		phys:Wake()
	end

	self.RopeLength = 90
	self.NextDetach = 0
	self.IsCorpse = false
	self.DraggedPlayer = nil
	self.WeldBone = 0
	self.WeldLocalPos = vector_origin
	self.WeldLocalAng = angle_zero
end

function ENT:AttachTo(dragger, targetRagdoll, len, isCorpse, draggedPlayer)
	self.Dragger = dragger
	self.TargetRagdoll = targetRagdoll
	self.IsCorpse = isCorpse or false
	self.DraggedPlayer = draggedPlayer or nil
	self.RopeLength = math.Clamp(len or 90, 40, self.MaxLength)
	self.NextDetach = CurTime() + self.DetachCD
	self:MakeRope()

	local hphys = self:GetPhysicsObject()
	if IsValid(hphys) then
		hphys:EnableMotion(false)
		hphys:Sleep()
	end
end

function ENT:GetDraggerEntity()
	if IsValid(self.Dragger) and IsValid(self.Dragger.FakeRagdoll) then
		return self.Dragger.FakeRagdoll
	end
	return self.Dragger
end

function ENT:MakeRope()
	if IsValid(self.Rope) then self.Rope:Remove() end

	local draggerEnt = self:GetDraggerEntity()
	if not IsValid(self.Dragger) or not IsValid(self.TargetRagdoll) or not IsValid(draggerEnt) then return end

	local rope = ents.Create("keyframe_rope")
	if not IsValid(rope) then return end

	rope:SetPos(self:GetPos())
	rope:SetKeyValue("Width", 3)
	rope:SetKeyValue("RopeMaterial", self.RopeMat)
	rope:SetEntity("StartEntity", self)
	rope:SetKeyValue("StartOffset", "0 0 0")
	rope:SetKeyValue("StartBone", 0)
	rope:SetEntity("EndEntity", draggerEnt)
	rope:SetKeyValue("EndOffset", draggerEnt:IsPlayer() and "0 0 35" or "0 0 -100")
	rope:SetKeyValue("EndBone", 0)
	rope:SetKeyValue("Length", tostring(math.max(self.RopeLength, 20)))
	rope:SetKeyValue("Collide", "0")
	rope:Spawn()
	rope:Activate()

	self:DeleteOnRemove(rope)
	draggerEnt:DeleteOnRemove(rope)
	self.Rope = rope
end

function ENT:Think()
	local Time = CurTime()

	if IsValid(self.Dragger.FakeRagdoll) then
		self:Detach()
		return
	end

	if not IsValid(self.Dragger) or not self.Dragger:Alive() then
		self:Remove()
		return
	end

	if not IsValid(self.TargetRagdoll) then
		self:Remove()
		return
	end

	if not self.IsCorpse then
		if not IsValid(self.DraggedPlayer) then
			self:Remove()
			return
		end
		if not IsValid(self.DraggedPlayer.FakeRagdoll) or self.DraggedPlayer.FakeRagdoll ~= self.TargetRagdoll then
			self:Remove()
			return
		end
	end

	-- 每帧将钩子精确同步到 ragdoll 骨骼
	local boneid = self.WeldBone or 0
	local tphys = self.TargetRagdoll:GetPhysicsObjectNum(boneid)

	if not IsValid(tphys) then
		boneid = 0
		tphys = self.TargetRagdoll:GetPhysicsObjectNum(boneid)
	end

	if IsValid(tphys) then
		local worldPos, worldAng = LocalToWorld(self.WeldLocalPos or vector_origin, self.WeldLocalAng or angle_zero, tphys:GetPos(), tphys:GetAngles())
		self:SetPos(worldPos)
		self:SetAngles(worldAng)
	end

	local draggerEnt = self:GetDraggerEntity()
	if not IsValid(draggerEnt) then
		self:Remove()
		return
	end

	local draggerPos = draggerEnt:GetPos() + Vector(0, 0, draggerEnt:IsPlayer() and 40 or 10)
	local targetPos = self.TargetRagdoll:GetPos() + Vector(0, 0, 5)
	local dist = draggerPos:Distance(targetPos)

	if dist > self.RopeLength then
		local over = dist - self.RopeLength
		local dir = (draggerPos - targetPos):GetNormalized()

		-- ========== 力度过大自动断钩 ==========
		-- over = 当前超距量（绳子被拉长的程度）
		-- 阈值 150 表示：绳长 90 时，距离超过 240 就会绷断
		-- 可根据需要调高（更难断）或调低（更容易断）
		local breakThreshold = 150
		if over > breakThreshold then
			if IsValid(self.Dragger) then
				self.Dragger:EmitSound("physics/metal/metal_computer_impact_bullet3.wav", 65, math.random(80, 100), 0.6)
			end
			self:Detach()
			return
		end
		-- =====================================

		-- 完全水平拖拽，防止浮空
		dir.z = 0
		dir:Normalize()
		if dir:LengthSqr() < 0.01 then dir = Vector(1, 0, 0) end

		local totalMass = 0
		local boneCount = self.TargetRagdoll:GetPhysicsObjectCount()
		for i = 0, boneCount - 1 do
			local phys = self.TargetRagdoll:GetPhysicsObjectNum(i)
			if IsValid(phys) then
				phys:Wake()
				totalMass = totalMass + phys:GetMass()
			end
		end
		totalMass = math.max(totalMass, 1)

		-- 体力消耗
		if self.Dragger.organism and self.Dragger.organism.stamina then
			local cost = FrameTime() * (2 + over * 0.05) * math.Clamp(totalMass / 60, 0.5, 3) * 8
			self.Dragger.organism.stamina.subadd = (self.Dragger.organism.stamina.subadd or 0) + cost
		end

		-- 基础加速度
		local baseAccel = math.min(over * 12, 250)

		-- ========== 核心修复：pelvis 主导，其他跟随，防止翻身 ==========
		for i = 0, boneCount - 1 do
			local phys = self.TargetRagdoll:GetPhysicsObjectNum(i)
			if IsValid(phys) then
				local vel = phys:GetVelocity()
				local velToward = vel:Dot(dir)

				local speedFactor = 1
				if velToward > 80 then
					speedFactor = math.max(0.3, 1 - (velToward - 80) / 300)
				end

				-- pelvis (physbone 0) 给 100% 力，其他骨骼只给 30%
				-- 这样 ragdoll 被拖时像被腰带拴住重心，四肢自然甩动，不会整个人翻转
				local frac = (i == 0) and 1.0 or 0.3
				local effectiveAccel = baseAccel * speedFactor * frac
				local force = dir * phys:GetMass() * effectiveAccel

				-- 阻尼：抑制垂直于拖拽方向的甩动，保留朝向运动
				local perpVel = vel - dir * velToward
				force = force - perpVel * phys:GetMass() * 1.2

				phys:ApplyForceCenter(force)
			end
		end
		-- ================================================================

		-- ========== 阻力感：与尸体质量挂钩，拖重尸明显走不动 ==========
		if self.Dragger:IsPlayer() and not IsValid(self.Dragger.FakeRagdoll) then
			-- 反作用力 = 尸体质量 * 0.8，上限 80
			-- 85kg 尸体约 68 反冲，拖起来像拽沙袋；150kg 尸体上限 80，几乎拖不动
			local dragBack = math.min(totalMass * 0.15, 18)
			self.Dragger:SetVelocity(-dir * dragBack)
		end
		-- ================================================================
	end

	self:NextThink(Time + 0.05)
	return true
end

function ENT:Detach()
	local pos = self:GetPos()
	sound.Play("snds_jack_hmcd_grapple/soft.wav", pos, 70, 110)
	self:Remove()
end

function ENT:OnRemove()
	if IsValid(self.Rope) then self.Rope:Remove() end
end