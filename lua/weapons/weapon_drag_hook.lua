if SERVER then
	AddCSLuaFile()
elseif CLIENT then
	SWEP.DrawAmmo = false
	SWEP.DrawCrosshair = false
	SWEP.Slot = 1
	SWEP.SlotPos = 1

	function SWEP:DrawViewModel()
		return false
	end
end


SWEP.PrintName = "Drag Hook"
SWEP.Instructions = "LMB - attach to body.\nRMB - detach hook.\n"
SWEP.Category = "IEM Medicine - Devices"
SWEP.Spawnable = true

if CLIENT then
	SWEP.WepSelectIcon = Material("draghook.png")
	SWEP.IconOverride = "entities/weapon_draghook.png"
	SWEP.BounceWeaponIcon = false
end

SWEP.ViewModel = "models/phobias/general/snaphook/snap_hook.mdl"
SWEP.WorldModel = "models/phobias/general/snaphook/snap_hook.mdl"

SWEP.Primary.ClipSize = -1
SWEP.Primary.DefaultClip = -1
SWEP.Primary.Automatic = false
SWEP.Primary.Ammo = "none"

SWEP.Secondary.ClipSize = -1
SWEP.Secondary.DefaultClip = -1
SWEP.Secondary.Automatic = false
SWEP.Secondary.Ammo = "none"

SWEP.ENT = "ent_drag_hook"

SWEP.DefaultRopeLength = 90

-- ==================== 多语言系统 ====================

SWEP.Languages = {
	["cn"] = {
		PRINT_NAME = "拖拽钩",
		INSTRUCTIONS = "左键 - 附着到身体。\n右键 - 释放钩子。\n",
	},
	["en"] = {
		PRINT_NAME = "Drag Hook",
		INSTRUCTIONS = "LMB - attach to body.\nRMB - detach hook.\n",
	},
	["ru"] = {
		PRINT_NAME = "Тяговой крюк",
		INSTRUCTIONS = [[используеться для перетаскивания тела, когда нужны свободные руки.
левая кнопка мыши (LMB) чтобы прицепить.
правая кнопка мыши (RMB) чтобы отцепить.]],
	}
}

function SWEP:GetLang(ply)
	if hg_iem and hg_iem.Lang then return hg_iem.Lang(ply) end
	local lang = "en"
	if CLIENT then
		lang = GetConVarString("hg_iem_language") or "en"
	elseif IsValid(ply) then
		lang = ply:GetInfo("hg_iem_language") or "en"
	end
	if lang == "zh" or lang == "cn" or lang == "chinese" or lang == "中文" then
		return "cn"
	end
	return "en"
end

function SWEP:Tr(ply, key)
	local lang = self:GetLang(ply)
	local dict = self.Languages[lang] or self.Languages["en"]
	return dict[key] or key
end

function SWEP:UpdateLang(ply)
	if not IsValid(ply) then return end
	local lang = self:GetLang(ply)
	if self.CurrentLang == lang then return end
	self.CurrentLang = lang

	local L = function(key) return self:Tr(ply, key) end
	self.PrintName = L("PRINT_NAME")
	self.Instructions = L("INSTRUCTIONS")
end

function SWEP:SetupDataTables()
	self:NetworkVar("Entity", 0, "ActiveHook")
end

function SWEP:Initialize()
	self:SetHoldType("normal")
	self:SetNW2Bool("HideWM", false)
	self.CurrentLang = ""
	local owner = self:GetOwner()
	if IsValid(owner) then
		self:UpdateLang(owner)
	end
end

function SWEP:Deploy()
	self:SetNextPrimaryFire(CurTime() + 0.5)
	self:SetNextSecondaryFire(CurTime() + 0.5)
	self:SetNW2Bool("HideWM", false)

	local owner = self:GetOwner()
	if IsValid(owner) then
		self:UpdateLang(owner)
	end
	return true
end

function SWEP:Think()
	local owner = self:GetOwner()
	if IsValid(owner) and (self.NextLangCheck or 0) < CurTime() then
		self.NextLangCheck = CurTime() + 0.5
		self:UpdateLang(owner)
	end
end

function SWEP:Holster()
	return true
end

function SWEP:OnRemove()
	local hook = self:GetActiveHook()
	if IsValid(hook) then
		hook:Detach()
	end
	self:SetNW2Bool("HideWM", false)
end

function SWEP:OnDrop()
	local hook = self:GetActiveHook()
	if IsValid(hook) then
		hook:Detach()
		self:SetActiveHook(NULL)
	end
	self:SetNW2Bool("HideWM", false)

	if SERVER then
		self:SetNoDraw(false)
		self:PhysicsInit(SOLID_VPHYSICS)
		self:SetMoveType(MOVETYPE_VPHYSICS)
		self:SetSolid(SOLID_VPHYSICS)
		local phys = self:GetPhysicsObject()
		if IsValid(phys) then
			phys:Wake()
		end
	end
end

-- 客户端专用函数
if CLIENT then
	local clr = Color(10, 10, 10, 255)

	function SWEP:DrawWorldModel()
		if self:GetNW2Bool("HideWM", false) then return end
	
		local owner = self:GetOwner()
		if not IsValid(owner) then
			self:DrawModel()
			return
		end
	
		if not IsValid(self.DatWorldModel) then
			self.DatWorldModel = ClientsideModel(self.WorldModel)
			if not IsValid(self.DatWorldModel) then return end
			self.DatWorldModel:SetMaterial("models/shiny")
			self.DatWorldModel:SetColor(clr)
			self.DatWorldModel:SetModelScale(0.8, 0)
			self.DatWorldModel:SetNoDraw(true)
		end
	
		local Pos, Ang = owner:GetBonePosition(owner:LookupBone("ValveBiped.Bip01_R_Hand") or 0)
		if not Pos or not Ang then return end
	
		local ThePos = Pos + Ang:Forward() * 4 + Ang:Right()
		Ang:RotateAroundAxis(Ang:Forward(), 90)
		Ang:RotateAroundAxis(Ang:Forward(), 90)
	
		self.DatWorldModel:SetRenderOrigin(ThePos)
		self.DatWorldModel:SetRenderAngles(Ang)
		local R, G, B = render.GetColorModulation()
		render.SetColorModulation(0.1, 0.1, 0.1)
		self.DatWorldModel:DrawModel()
		render.SetColorModulation(R, G, B)
	end
end

-- 服务器端逻辑（PrimaryAttack, SecondaryAttack 等保持不变，因为不包含用户可见文本）
if SERVER then
	function SWEP:PrimaryAttack()
		if CLIENT then return end
		if IsValid(self:GetActiveHook()) then return end

		local owner = self:GetOwner()
		if not IsValid(owner) or not owner:IsPlayer() then return end
		if IsValid(owner.FakeRagdoll) then return end

		self:SetNextPrimaryFire(CurTime() + 0.8)

		local pos = owner:GetShootPos()
		local aim = owner:GetAimVector()

		local tr = util.TraceHull({
			start = pos,
			endpos = pos + aim * 150,
			filter = owner,
			mins = Vector(-6, -6, -6),
			maxs = Vector(6, 6, 6),
			mask = MASK_SHOT_HULL
		})

		if not tr.Hit or tr.HitSky then
			owner:EmitSound("buttons/lightswitch2.wav", 50, 90, .4)
			return
		end

		if tr.HitPos:DistToSqr(pos) > 150 * 150 then
			owner:EmitSound("buttons/lightswitch2.wav", 50, 90, .4)
			return
		end

		local target = tr.Entity

		if IsValid(target) and target:IsPlayer() and IsValid(target.FakeRagdoll) then
			target = target.FakeRagdoll
		end

		if not IsValid(target) or not target:IsRagdoll() then
			owner:EmitSound("buttons/lightswitch2.wav", 50, 90, .4)
			return
		end

		local draggedPlayer = nil
		local isCorpse = false
		if hg and hg.RagdollOwner then
			draggedPlayer = hg.RagdollOwner(target)
		end
		if IsValid(draggedPlayer) and draggedPlayer.FakeRagdoll == target and draggedPlayer:Alive() then
			isCorpse = false
		else
			isCorpse = true
			draggedPlayer = nil
		end

		local spine2 = target:LookupBone("ValveBiped.Bip01_Pelvis")
		local boneid = 0

		if spine2 then
			local physbone = target:TranslateBoneToPhysBone(spine2)
			if physbone and physbone >= 0 then
				boneid = physbone
			end
		end

		local tphys = target:GetPhysicsObjectNum(boneid)
		if not IsValid(tphys) then
			boneid = 0
			tphys = target:GetPhysicsObjectNum(boneid)
		end

		local hookPos = tphys:GetPos() + tphys:GetAngles():Forward() * 4
		local hookAng = tphys:GetAngles()

		local hook = ents.Create(self.ENT)
		hook:SetPos(hookPos)
		hook:SetAngles(hookAng)
		hook:SetOwner(owner)
		hook:Spawn()
		hook:Activate()

		local localPos, localAng = WorldToLocal(hookPos, hookAng, tphys:GetPos(), tphys:GetAngles())
		hook.WeldBone = boneid
		hook.WeldLocalPos = localPos
		hook.WeldLocalAng = localAng

		hook:AttachTo(owner, target, self.DefaultRopeLength, isCorpse, draggedPlayer)

		self:SetActiveHook(hook)

		hook:CallOnRemove("DragHookCleanup", function()
			if IsValid(self) then
				self:SetActiveHook(NULL)
			end
		end)

		self:SetNW2Bool("HideWM", true)

		sound.Play("snds_jack_hmcd_grapple/lock.wav", hook:GetPos(), 70, 100)
		owner:DoAnimationEvent(ACT_GMOD_GESTURE_MELEE_SHOVE_1HAND)
	end

	function SWEP:SecondaryAttack()
		if CLIENT then return end

		local hook = self:GetActiveHook()
		if IsValid(hook) then
			hook:Detach()
			self:SetActiveHook(NULL)
			self:SetNW2Bool("HideWM", false)
		end

		self:SetNextSecondaryFire(CurTime() + 0.5)
	end
end