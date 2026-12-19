--\\
	--; TODO
	--; Для вычисления урона (энергии) Ek = (m * V^2) / 2
	--; Сопротивление воздуха F = B * v^2,
	--; Метры в сек в юниты в сек V * 52.5
	--; Дрейф

	--; Из разных пушек разная скорость пули
	--; Некоторые параметры будут считаться исходя из аммоайди

	--; У дроби высокое сопротивление воздуху (~75 метров и они падают)
--//

--\\Перевод плагиновых штук в ваши штуки
	hg.PhysBullet = hg.PhysBullet or {}
	local PLUGIN = hg.PhysBullet
	PLUGIN.ID = "PhysBullet"

	function PLUGIN:AddHook(id, func)
		hook.Add(id, "HG.Plugin.List[" .. self.ID .. "].Hooks[" .. id .. "]", func)
	end

	function PLUGIN:RunHook(id, ...)
		return hook.Run("HG.Plugin.List[" .. self.ID .. "].Hooks[" .. id .. "]", ...)
	end
--//

if SERVER then
	SetGlobalBool("PhysBullets_ReplaceDefault", true)
	hook.Remove("PlayerSpawn", "HG_PhysicalBulletsOnSpawn")
end

if CLIENT then
	hook.Add("PlayerSpawn", "HG_PhysBulletsPrintConsoleCommand", function(ply)
		if ply == LocalPlayer() then
			chat.AddText("lua_run SetGlobalBool('PhysBullets_ReplaceDefault', true)")
		end
	end)
end

PLUGIN.Name = "Physics Bullet"
PLUGIN.Description = "Creates projectiles"
PLUGIN.Version = 1
PLUGIN.MainMaterial = Material("sprites/splodesprite")
PLUGIN.BulletsTable = PLUGIN.BulletsTable or {}
PLUGIN.MaxKeyBitsFilter = 6 --; Used for filter networking
PLUGIN.MaxKeyBits = 13 --; The same as gmod max ents bits, should be more than enough
PLUGIN.MaxAmmoIDBits = 8 --; Used for AmmoID
PLUGIN.FirstPenetrationMul = 0.006	--; Что это нафиг
PLUGIN.DefaultSurfaceHardness = 0.5

PLUGIN.SurfaceHardness = {
	[MAT_METAL] = 0.9,
	[MAT_COMPUTER] = 0.9,
	[MAT_VENT] = 0.9,
	[MAT_GRATE] = 0.9,
	[MAT_FLESH] = 0.5,
	[MAT_ALIENFLESH] = 0.3,
	[MAT_SAND] = 0.1,
	[MAT_DIRT] = 0.9,
	[74] = 0.1,
	[85] = 0.2,
	[MAT_WOOD] = 0.5,
	[MAT_FOLIAGE] = 0.5,
	[MAT_CONCRETE] = 0.9,
	[MAT_TILE] = 0.8,
	[MAT_SLOSH] = 0.05,
	[MAT_PLASTIC] = 0.3,
	[MAT_GLASS] = 0.6,
}

PLUGIN.Bullet_StandartMask = MASK_SHOT
PLUGIN.RicochetDamageMul = 0.85
PLUGIN.DefaultPenetrationDamageMul = 0.5

PLUGIN.PenetrationDamageMul = {
	[MAT_METAL] = 0.3,
	[MAT_DIRT] = 0.3,
	[MAT_CONCRETE] = 0.25,
	[MAT_GRATE] = 0.99,
	[MAT_VENT] = 0.45,
	[MAT_TILE] = 0.3,
	[MAT_COMPUTER] = 0.45,
	[MAT_WOOD] = 0.6,
	[MAT_GLASS] = 0.99,
}

--\\Misc
	local function define_if_not_defined(tbl, key, value)
		if(tbl[key] == nil)then
			tbl[key] = value
		end
	end

	local function translate_default_bullet_to_phys(bullet)
		if bullet.NoHiddenSpread then
			bullet.Spread = vector_origin
		elseif isnumber(bullet.Spread) then
			bullet.Spread = Vector(bullet.Spread, bullet.Spread, 0)
		elseif istable(bullet.Spread) and not isvector(bullet.Spread) then
			local spread = bullet.Spread
			bullet.Spread = Vector(tonumber(spread.x or spread[1]) or 0, tonumber(spread.y or spread[2]) or 0, tonumber(spread.z or spread[3]) or 0)
		end

		bullet.Pos = bullet.Pos or bullet.Src
		bullet.Shooter = bullet.Shooter or bullet.Attacker
		bullet.Size = bullet.Size or bullet.HullSize or 0
		bullet.TraceFilter = bullet.TraceFilter or bullet.Filter or bullet.IgnoreEntity
		bullet.AmmoID = bullet.AmmoID or bullet.AmmoType
		bullet.TraceMask = bullet.TraceMask or PLUGIN.Bullet_StandartMask
		
		if(isstring(bullet.AmmoID))then
			bullet.AmmoID = game.GetAmmoID(bullet.AmmoID)
		end

		--=\\
			bullet.Force = bullet.Force or 1
			bullet.AmmoForce = bullet.AmmoForce or game.GetAmmoForce(bullet.AmmoID)	--; ????????????????????
		--=//

		local hg_ammo_table = hg.ammotypeshuy[game.GetAmmoName(bullet.AmmoID)] or game.GetAmmoData(bullet.AmmoID)
		hg_ammo_table = hg_ammo_table or {}
		hg_ammo_table.BulletSettings = hg_ammo_table.BulletSettings or {}
		hg_ammo_table.BulletFunctions = hg_ammo_table.BulletFunctions or {}
		
		--=\\???
			bullet.AirResistMul = bullet.AirResistMul or hg_ammo_table.BulletSettings.AirResistMul
			bullet.WindDriftMul = bullet.WindDriftMul or hg_ammo_table.BulletSettings.WindDriftMul
			bullet.LifeTime = bullet.LifeTime or hg_ammo_table.BulletSettings.LifeTime
			bullet.Mass = bullet.Mass or hg_ammo_table.BulletSettings.Mass or 1
			bullet.Diameter = bullet.Diameter or hg_ammo_table.BulletSettings.Diameter
			bullet.DamageType = bullet.DamageType or hg_ammo_table.dmgtype or DMG_BULLET
			bullet.PhysPenetrationMul = bullet.PhysPenetrationMul or hg_ammo_table.BulletSettings.PhysPenetrationMul or 1
			bullet.ForceMul = bullet.ForceMul or hg_ammo_table.ForceMul or 1
			bullet.TracerSetings = bullet.TracerSetings or hg_ammo_table.TracerSetings or {}
			bullet.TracerSetings.MaxPathPoints = bullet.TracerSetings.MaxPathPoints or 5
			bullet.FunctionInfo = bullet.FunctionInfo or hg_ammo_table.FunctionInfo or {}
		--=//

		--=\\Functions Overrides
			bullet.Draw = hg_ammo_table.BulletFunctions.Draw or bullet.Draw
			bullet.Remove = hg_ammo_table.BulletFunctions.Remove or bullet.Remove
			bullet.PreRemove = hg_ammo_table.BulletFunctions.PreRemove or bullet.PreRemove
			bullet.PostRemove = hg_ammo_table.BulletFunctions.PostRemove or bullet.PostRemove
			bullet.Hit = hg_ammo_table.BulletFunctions.Hit or bullet.Hit
			bullet.PostRicochet = hg_ammo_table.BulletFunctions.PostRicochet or bullet.PostRicochet
			bullet.PostPenetration = hg_ammo_table.BulletFunctions.PostPenetration or bullet.PostPenetration
			bullet.OnStopped = hg_ammo_table.BulletFunctions.OnStopped or bullet.OnStopped
			bullet.AddPathPoint = hg_ammo_table.BulletFunctions.AddPathPoint or bullet.AddPathPoint
		--=//

		if(bullet.Vel == nil)then
			bullet.StartLen = (bullet.Speed or hg_ammo_table.Speed or 320) * 52.5 * math.Rand(0.9, 1.1)
			bullet.Vel = bullet.Dir * bullet.StartLen
			bullet.Dir = nil
		end
		
		if(not bullet.StartLen)then
			bullet.StartLen = bullet.Vel:Length()
		end

		if(SERVER and bullet.Spread)then	--; OPTIMIZE ME
			local dir = bullet.DirOriginal or bullet.Dir
			local len = bullet.Vel:Length()
			
			if(not dir)then
				dir = bullet.Vel:GetNormalized()
			end
			
			bullet.DirOriginal = bullet.DirOriginal or dir
			local ang = dir:Angle()
			local vec_right = ang:Right()
			local vec_up = ang:Up()
			local spread_x = bullet.Spread[1] * 45
			local spread_y = bullet.Spread[2] * 45
			local spread_radius = math.sqrt(math.Rand(0, 1))
			local spread_angle = math.Rand(0, math.pi * 2)
			local spread_yaw = math.cos(spread_angle) * spread_radius * spread_x
			local spread_pitch = math.sin(spread_angle) * spread_radius * spread_y

			ang:RotateAroundAxis(vec_up, spread_yaw)
			ang:RotateAroundAxis(vec_right, spread_pitch)
			
			bullet.Vel = ang:Forward() * len
		end
	end

	local function copy_bullet(bullet)
		local new_bullet = table.Copy(bullet)
		if isvector(new_bullet.Pos) then new_bullet.Pos = Vector(new_bullet.Pos) end
		if isvector(new_bullet.Vel) then new_bullet.Vel = Vector(new_bullet.Vel) end
		
		if(new_bullet.DirOriginal)then
			new_bullet.DirOriginal = Vector(new_bullet.DirOriginal)
		end

		new_bullet.EquipmentHits = {}
		new_bullet.AttackedEnts = {}
		
		new_bullet.Key = nil
		
		return new_bullet
	end
--//

--\\Misc Network
	function PLUGIN.net_writekey(value)
		net.WriteUInt(value, PLUGIN.MaxKeyBits)
	end

	function PLUGIN.net_readkey()
		return net.ReadUInt(PLUGIN.MaxKeyBits)
	end

	function PLUGIN.net_writeammoid(value)
		net.WriteUInt(value, PLUGIN.MaxAmmoIDBits)
	end

	function PLUGIN.net_readammoid()
		return net.ReadUInt(PLUGIN.MaxAmmoIDBits)
	end

	function PLUGIN.net_writevelocity(value)
		net.WriteFloat(value.x)
		net.WriteFloat(value.y)
		net.WriteFloat(value.z)
	end

	function PLUGIN.net_readvelocity()
		return Vector(net.ReadFloat(), net.ReadFloat(), net.ReadFloat())
	end

	function PLUGIN.net_writetracefilter(filter)
		if(not istable(filter))then
			filter = {filter}
		end

		local len = #filter
		
		net.WriteUInt(len, PLUGIN.MaxKeyBitsFilter)	--; OPTIMIZE ME Optimizable
		
		for key = 1, len do
			local value = filter[key]
			
			if(isstring(value))then
				net.WriteBool(true)
				net.WriteString(value)
			elseif(isentity(value))then
				net.WriteBool(false)
				net.WriteEntity(value)
			else
				ErrorNoHaltWithStack("Expected value at key " .. key .. " to be string or Entity, but got " .. type(value) .. "\n")
				return false
			end
		end
	end

	function PLUGIN.net_readtracefilter()
		local len = net.ReadUInt(PLUGIN.MaxKeyBitsFilter)
		local filter = {}
		
		for key = 1, len do
			local is_str = net.ReadBool()
			
			if(is_str)then
				filter[key] = net.ReadString()
			else
				filter[key] = net.ReadEntity()
			end
		end
		
		return filter
	end
--//

--\\Network
	PLUGIN.NetworkTableFull = {
		{"Key", PLUGIN.net_writekey, PLUGIN.net_readkey},
		{"AmmoID", PLUGIN.net_writeammoid, PLUGIN.net_readammoid},
		{"CreationTime", net.WriteFloat, net.ReadFloat},
		{"LifeTime", net.WriteFloat, net.ReadFloat},
		{"DieOnHit", net.WriteBool, net.ReadBool},
		{"NoGravity", net.WriteBool, net.ReadBool},
		{"Pos", net.WriteVector, net.ReadVector},
		{"Vel", PLUGIN.net_writevelocity, PLUGIN.net_readvelocity},
		{"Size", net.WriteFloat, net.ReadFloat},
		{"AirResistMul", net.WriteFloat, net.ReadFloat}, --; WARNING
		{"Penetration", net.WriteFloat, net.ReadFloat},
		-- {"LoseVelocity", net.WriteFloat, net.ReadFloat},
		-- {"Color", net.WriteColor, net.ReadColor},
		{"TraceFilter", PLUGIN.net_writetracefilter, PLUGIN.net_readtracefilter},
	}

	PLUGIN.NetworkTableUpdate = {
		{"Key", PLUGIN.net_writekey, PLUGIN.net_readkey},	--; Always first
		{"Pos", net.WriteVector, net.ReadVector},
		{"Vel", PLUGIN.net_writevelocity, PLUGIN.net_readvelocity},
	}
--//

--; Пульки которые пиф паф взиу пиу
--; Написано будет все на анлийском потомучто я так уже начал и менять лень

--\\
	--; Bullet structure:
	--; Size - (number) Hull trace's size
	--; Color - Color of the bullet
	--; Pos	- Position

	--; Vel = bullet.Dir * (number) - Velocity
	--; AmmoID = 0 - Default game library's AmmoID
	--; AirResistMul = 0.0001 - Air resistance mul
	--; Mass = 1 - Mass
	--; PhysPenetrationMul = 1 - DEPRECATED Penetration trace length mul
	--; Damage = 0 - Damage dealt to the thing receiving shot
	--; NoNetwork = false - Disable networking?
	--; NoNetworkUpdate = false - Disable update networking?
	--; LoseVelocity = 1 - Velocity lost per second (scaled to engine.TickInterval)
	--; NoGravity = nil - Disable gravity? no gravity does not mean no air friction:troll:
	--; TraceFilter = bullet.Shooter - Trace filter. Functions are not supported for networking
	--; LifeTime = 5 - Time for this thing to live

	--; DieOnHit = false - Die on hit?

	--; Key = auto - Bullet's key in global table
	--; SizeMins = auto - Calculated automatically
	--; SizeMaxs = auto - Calculated automatically
	--; CreationTime = CurTime() - Time of creation
	--; LastThinkTime = CurTime() - Time of last think
	--; LastUpdateTime = auto - NetCDUpdateBullet
	--; AttackedEnts = auto - Calculated automatically

	--; Removed = auto - Set then removed
--//

--\\MetaTable
	PLUGIN.Class_Bullet = {}
	PLUGIN.Class_Bullet.__index = PLUGIN.Class_Bullet
	PLUGIN.Class_Bullet.__tostring = function(self)
		return "Bullet [" .. self.Key .. "]"
	end

	function PLUGIN.Class_Bullet:Think()
		if(not PLUGIN:RunHook("BulletPreThink", self))then
			if(self.LastThinkTime == CurTime())then
				self.LastThinkTime = CurTime()
				return
			end
			
			self.LastThinkTime = CurTime()
		end

		if(PLUGIN:RunHook("BulletThink", self) == false)then
			return
		end

		if(self.CreationTime + self.LifeTime <= CurTime())then
			if(self.OnStopped)then
				self:OnStopped(nil, "time")
			end
		
			self:Die()
			return
		end
		
		--[[if self.DistanceTraveled > 100 then
			print(self.Vel:Length()/52)
		end--]]
		--; на 100 ~~метров~~ юнитов какая скорость узнать бесплатно
		
		if(self.DistanceTraveled >= self.Distance)then
			if(self.OnStopped)then
				self:OnStopped(nil, "distance")
			end
		
			self:Die()
			return
		end

		local interval = FrameTime()
		local physenv_gravity = physenv.GetGravity()
		
		--=\\Изменения self.Vel
			--==\\Gravity
				if(!self.NoGravity)then
					self.Vel = self.Vel + physenv_gravity * interval
				end
			--==//
			
			--==\\Drift
				-- local drift = 50
				-- local drift_vec = Vector(util.SharedRandom("x" .. self.Key, -drift, drift, CurTime()), util.SharedRandom("y" .. self.Key, -drift, drift, CurTime()), util.SharedRandom("z" .. self.Key, -drift, drift, CurTime()))
				-- self:ApplyForceCenter(drift_vec)
			--==//
		--=//
		
		local len = self.Vel:Length()
		self.DistanceTraveled = self.DistanceTraveled + len * interval
		
		if(len == 0)then
			len = 1
		end
		
		local dir = self.Vel / len
		
		--=\\Изменения длины скорости
		
		--[[
		local tbl = hg.ammotypeshuy[game.GetAmmoName(self.AmmoID)].BulletSettings
		
		local Cd = tbl.AirResistanceCoef
		local p = 1.2255--; в воздухе
		local V = len / 52.5
		local S = len / 52.5 * interval
		--; E = P / t
		--; (t = interval)
		local energy = tbl.Mass / 1000 * (V^2) / 2
		local energy_loss = (Cd * p * (V^2)) / 2 * S * S--; неверно...
		local newenergy = energy - energy_loss
		local newspeed = newenergy
		--]]
		
		--==\\AirResist
			local resist_mul = self.AirResistMul
			
			if(self.PenetratingMaterial)then
				resist_mul = PLUGIN.CalcMaterialResist(self.PenetratingMaterial)
				-- Entity(1):ChatPrint(tostring(resist_mul))
			end
			
			len = len - math.min(resist_mul * interval * len * len, len)
		--==//
		
		--=//
		
		if(hg.IsChanged(self.Size, "Size", self))then
			local size = self.Size / 2
			self.SizeMins = Vector(-size, -size, -size)
			self.SizeMaxs = Vector(size, size, size)
		end
		
		local trace_hit = true
		local vel_vector = self.Vel
		local vel_normal = dir
		local len_before = len
		local iteration = 0
		
		while trace_hit and vel_vector do
			local hull_trace = {}
			local move_vector = vel_vector * interval
			hull_trace.start = self.Pos
			hull_trace.endpos = self.Pos + move_vector
			hull_trace.mins = self.SizeMins
			hull_trace.maxs = self.SizeMaxs
			hull_trace.filter = self.TraceFilter
			hull_trace.mask = self.TraceMask
			
			local trace = nil
			
			if(self.Size == 0)then
				trace = util.TraceLine(hull_trace)
			else
				trace = util.TraceHull(hull_trace)
				if IsValid(trace.Entity) and (trace.Entity:IsPlayer() or trace.Entity:IsNPC()) then
					local hitboxTrace = util.TraceLine(hull_trace)
					if hitboxTrace.Hit and hitboxTrace.Entity == trace.Entity then trace = hitboxTrace end
				end
			end

			if(SERVER and hg.SkipOwnGripHit and not self.PenetratingMaterial and not self.IsFragment)then
				trace = hg.SkipOwnGripHit(trace, hull_trace.start, hull_trace.endpos, self.Shooter, self.TraceFilter, self.TraceMask)
			end

			if(SERVER and hg.TraceHeldWeaponShot and not self.PenetratingMaterial and not self.IsFragment)then
				local speedmul = math.max(len_before / self.StartLen, 0)
				self.EquipmentRadius = self.Size * 0.5
				self.ImpactImpulse = math.max(self.Mass or 0, 0) / 1000 * len_before / 52.5
				trace = hg.TraceHeldWeaponShot(hull_trace.start, hull_trace.endpos, self.Shooter, self.Damage * math.sqrt(speedmul), self.Force * speedmul, trace, self) or trace
				if trace.HGEquipmentBlocked then
					self.Pos = trace.HitPos
					if self.OnStopped then self:OnStopped(trace.HitPos, "equipment", trace) end
					self:Die()
					return
				end
				local equipmentScale = trace.HGEquipmentScale or 1
				if equipmentScale < 1 then
					self.Damage = self.Damage * equipmentScale ^ 0.75
					len_before = len_before * math.sqrt(equipmentScale)
					len = len * math.sqrt(equipmentScale)
					self.Vel = dir * len_before
				end
			end
			
			if SERVER and not self.PenetratingMaterial and not self.IsFragment then
				PLUGIN:RunHook("BulletNearMiss", self, hull_trace.start, trace.HitPos, trace.Entity)
			end

			trace_hit = trace.Hit
			
			if(self.PenetratingMaterial)then
				if(!trace.AllSolid)then
					local max_penetrate_iterations = 10
					local one_penetrate_chunk = move_vector / max_penetrate_iterations * self.Penetration / 50
					local penetration_pos = nil
					local last_unsure_penetration_pos = nil
					
					for penetrate_iteration = 1, max_penetrate_iterations do
						hull_trace.start = self.PenetratingStartPos + one_penetrate_chunk * penetrate_iteration
						hull_trace.endpos = hull_trace.start - one_penetrate_chunk * penetrate_iteration
						hull_trace.mins = self.SizeMins
						hull_trace.maxs = self.SizeMaxs
						hull_trace.filter = self.TraceFilter
						hull_trace.mask = self.TraceMask
						local penetration_trace = nil
						
						if(self.Size == 0)then
							penetration_trace = util.TraceLine(hull_trace)
						else
							penetration_trace = util.TraceHull(hull_trace)
						end
						
						if(!penetration_trace.StartSolid and penetration_trace.Hit)then
							penetration_pos = penetration_trace.HitPos
							
							break
						elseif(!penetration_trace.AllSolid)then
							last_unsure_penetration_pos = hull_trace.start
						end
					end
				
					if(penetration_pos)then
						self.Pos = penetration_pos
						len_before = PLUGIN.CalcVelocityLostInMaterial(self.PenetratingMaterial, self.PenetratingStartPos:DistToSqr(penetration_pos), len_before)
						len = math.min(len, len_before)
						
						if(SERVER)then
							local back_dir = move_vector:GetNormalized()
							local tr_back = {}
							tr_back.start = penetration_pos + back_dir * 2
							tr_back.endpos = penetration_pos - back_dir * 2
							tr_back.mask = self.TraceMask
							local trace_backwards = util.TraceLine(tr_back)
							
							if(!trace_backwards.StartSolid and not self.IsFragment)then
								local effectdata = EffectData()

								effectdata:SetOrigin(trace_backwards.HitPos)
								effectdata:SetEntity(trace_backwards.Entity)
								effectdata:SetStart(trace_backwards.StartPos)
								effectdata:SetSurfaceProp(trace_backwards.SurfaceProps)
								effectdata:SetDamageType(DMG_BULLET)
								effectdata:SetHitBox(trace_backwards.HitBox)

								local exitDir = move_vector:GetNormalized()
								local exitEnergy = PLUGIN.BulletEnergy(self, len_before)
								PLUGIN.SetImpactEffect(effectdata, trace_backwards)

								if(hg.AddSeeThroughHole and trace_backwards.Hit and self.PenetratingTrace)then
									hg.AddSeeThroughHole(self.PenetratingTrace, trace_backwards, self.Diameter)
								end

								PLUGIN.ExitSpall(self, penetration_pos, exitDir, self.PenetratingMaterial, (self.PenetratingEnergy or 0) - exitEnergy)
							end
						end

						PLUGIN.ApplyPenetrationLoss(self, self.PenetratingMaterial, self.PenetratingStartPos, penetration_pos)
						
						self.PenetratingMaterial = nil
						self.PenetratingStartPos = nil
						self.PenetratingSky = false
					else
						last_unsure_penetration_pos = last_unsure_penetration_pos or (self.Pos + move_vector)
						self.PenetratingStartPos = last_unsure_penetration_pos	--; WARNING
						
						-- if(self.PenetratingSky)then
							-- self.Pos = self.Pos + move_vector
						-- else
							if(SERVER and self.PenetratingTrace and not self.IsFragment)then
								PLUGIN.BackSpall(self, self.PenetratingTrace, self.PenetratingTrace.Normal, self.PenetratingEnergy or 0)
							end

							if(self.OnStopped)then
								self:OnStopped(last_unsure_penetration_pos, "penetration", self.PenetratingTrace)
							end
							
							self:Die()
						-- end
						
						return
					end
					
					--=\\PLUG
						if(CLIENT)then
							self:AddPathPoint(self.Pos)
						end
					--=//
					
					goto phys_bullets_continue
				end
			end
			
			if(self.PenetratingMaterial)then
				self.Pos = self.Pos + move_vector
			else
				self.Pos = trace.HitPos
			end
			
			--=\\PLUG
				if(CLIENT)then
					self:AddPathPoint(self.Pos)
				end
			--=//
			
			--=\\Damage Trace
				if(SERVER and IsValid(trace.Entity))then
					self.AttackedEnts = self.AttackedEnts or {}
					
					if(!self.AttackedEnts[trace.Entity])then
						self.AttackedEnts[trace.Entity] = true
						local speedmul = (len_before / self.StartLen)
						local dmg = DamageInfo()
						
						dmg:SetDamage(self.Damage * math.sqrt(speedmul))--; скорость слишком быстро теряется... поэтому квадрат
						dmg:SetDamageType(self.DamageType or DMG_BULLET)
						dmg:SetAmmoType(self.AmmoID or -1)
						dmg:SetDamagePosition(trace.HitPos)
						dmg:SetDamageForce(self.AmmoForce * dir * (speedmul * self.Force * self.ForceMul))
						hg.ClampNPCGunForce(dmg, trace.Entity, self.Shooter)

						local ballisticInflictor = IsValid(self.Inflictor) and self.Inflictor or self.Shooter
						if(IsValid(self.Shooter))then
							dmg:SetAttacker(self.Shooter)
							dmg:SetInflictor(IsValid(ballisticInflictor) and ballisticInflictor or self.Shooter)
						else
							dmg:SetAttacker(Entity(0))
							dmg:SetInflictor(Entity(0))
						end

						if trace.HGEquipmentProcessed and hg.EquipmentImpact then hg.EquipmentImpact.ProcessedDamage[dmg] = {penetration = trace.HGEquipmentPenetration, armorHits = trace.HGArmorModelHits} end
						self.ImpactSpeed = len_before / 52.5
						self.ImpactPenetration = math.max(self.Penetration or 0, 0) * speedmul
						self.KineticEnergy = math.max(self.Mass or 0, 0) / 2000 * self.ImpactSpeed * self.ImpactSpeed
						local previousBullet = IsValid(ballisticInflictor) and ballisticInflictor.bullet or nil
						if IsValid(ballisticInflictor) then ballisticInflictor.bullet = self end
						hg.BallisticDamageInfo = hg.BallisticDamageInfo or {}
						hg.BallisticDamageInfo[dmg] = self
						hg.BallisticDamageTrace = hg.BallisticDamageTrace or setmetatable({}, {__mode = "k"})
						hg.BallisticDamageTrace[dmg] = table.Copy(trace)
						local previousHit = hg.ActiveBallisticHit
						hg.ActiveBallisticHit = {trace = hg.BallisticDamageTrace[dmg], processed = hg.EquipmentImpact and hg.EquipmentImpact.ProcessedDamage[dmg], bullet = self}
						local shieldOwner = hg.PulseShieldOwner and hg.PulseShieldOwner(trace.Entity)
						if shieldOwner then
							hg.PulseShieldBlock(shieldOwner, trace.Entity, dmg)
						elseif not (trace.Entity:IsWeapon() and not IsValid(trace.Entity:GetOwner())) then
							trace.Entity:DispatchTraceAttack(dmg, trace, dir)
						end
						hg.ActiveBallisticHit = previousHit
						hg.BallisticDamageTrace[dmg] = nil
						hg.BallisticDamageInfo[dmg] = nil
						if IsValid(ballisticInflictor) and ballisticInflictor.bullet == self then ballisticInflictor.bullet = previousBullet end

						local rebound = self.HGShieldRebound
						if(rebound)then
							self.HGShieldRebound = nil
							len_before = len_before * 0.85
							len = len_before
							vel_normal = rebound
							vel_vector = rebound * len
							self.Vel = vel_vector
							self.Pos = trace.HitPos + rebound * 4
							self.Damage = (self.Damage or 0) * 0.8
							self.TraceFilter = trace.Entity
							PLUGIN.PlayImpactSound(trace, true)

							goto phys_bullets_continue
						end

						if(trace.Entity.organism)then
							if(HG_BulletImpactSounds)then
								HG_BulletImpactSounds.PlayMaterialImpact(trace)
							end

							if(self.OnStopped)then
								self:OnStopped(nil, "organism", trace)
							end
							
							self:Die()

							return
						end
					end
				end
			--=//
			
			if(trace_hit)then
				local impactFX = SERVER and not trace.StartSolid and not self.IsFragment

				if(impactFX)then
					local effectdata = EffectData()
					effectdata:SetOrigin(trace.HitPos)
					effectdata:SetEntity(trace.Entity)
					effectdata:SetStart(trace.StartPos)
					effectdata:SetSurfaceProp(trace.SurfaceProps or 0)
					effectdata:SetDamageType(DMG_BULLET)
					effectdata:SetHitBox(trace.HitBox or 0)
					PLUGIN.SetImpactEffect(effectdata, trace)
				end

				if(self.PenetratingMaterial)then

				else
					local impactEnergy = impactFX and PLUGIN.BulletEnergy(self, len_before)
					self.LastHitRicochet = nil
					vel_normal, len, len_before = self:Hit(trace, len, len_before)

					if(impactFX)then
						if(self.PenetratingMaterial)then
							self.PenetratingEnergy = impactEnergy
						end

						PLUGIN.ImpactAftermath(self, trace, impactEnergy)
					end
				end
			end
			
			if(self.Removed)then
				return
			end
			
			vel_normal = vel_normal or dir
			len = len or len_before
			vel_vector = vel_normal * len
			
			if(len < 0.001)then
				if(self.OnStopped)then
					self:OnStopped(nil, "len", self.PenetratingTrace)
				end
			
				self:Die()
				
				return
			end
			
			::phys_bullets_continue::	--; Extreme sin
			
			iteration = iteration + 1
			
			if(iteration > 4)then
				break
			end
		end
		
		self.Vel = vel_normal * len_before
		
		if(SERVER and not self.NoNetworkUpdate)then
			if(not self.LastUpdateTime or (self.LastUpdateTime + PLUGIN.NetCDUpdateBullet <= CurTime()))then
				self.LastUpdateTime = CurTime()
				
				PLUGIN.NetworkBulletUpdate(self)
			end
		end

		PLUGIN:RunHook("BulletPostThink", self)
	end

	local traces_materials = traces_materials or {}

	if(CLIENT)then
		function PLUGIN.Class_Bullet:Draw()
			local tracer_body = self.TracerSetings.TracerBody
			
			if(tracer_body)then
				local color = self.TracerSetings.TracerColor or color_white
				local size = math.max(self.Size, self.TracerSetings.TracerHeadSize or 5)
				
				render.SetMaterial(tracer_body)
				render.DrawSprite(self.Pos, size, size, color)
			end
			
			--=\\PLUG
				if(self.PathPoints)then
					local color = self.TracerSetings.TracerColor or color_white
				
					if(self.TracerSetings.TracerTail)then
						local material_name = self.TracerSetings.TracerTail:GetName()
						
						if(!traces_materials[material_name])then
							traces_materials[material_name] = CreateMaterial(material_name .. "_albedo", "UnlitGeneric", {
								["$basetexture"] = self.TracerSetings.TracerTail:GetTexture("$basetexture"),
								["$additive"] = 1,
								["$vertexalpha"] = 1,
								["$vertexcolor"] = 1
							})
						end
						
						render.SetMaterial(traces_materials[material_name])
						-- render.SetMaterial(self.TracerSetings.TracerTail)
					else
						render.SetColorMaterial()
					end
					
					render.StartBeam(math.min(#self.PathPoints, self.TracerSetings.MaxPathPoints))
					
					for i = math.max(#self.PathPoints - self.TracerSetings.MaxPathPoints, 1), #self.PathPoints do
						render.AddBeam(self.PathPoints[i], (self.TracerSetings.TracerWidth or 2) / 5, 1, color)
					end
					
					render.EndBeam()
				end
			--=//
		end
		
		function PLUGIN.Class_Bullet:AddPathPoint(pos)
			self.PathPoints = self.PathPoints or {}
			self.PathPoints[#self.PathPoints + 1] = pos
		
			if(#self.PathPoints >= self.TracerSetings.MaxPathPoints * 2)then
				self.PathPoints_Swap = self.PathPoints_Swap or {}
				self.PathPoints = self.PathPoints_Swap
				self.PathPoints_Swap = {}
			elseif(#self.PathPoints >= self.TracerSetings.MaxPathPoints)then
				self.PathPoints_Swap = self.PathPoints_Swap or {}
				self.PathPoints_Swap[#self.PathPoints_Swap + 1] = pos
			end
		end
	end

	function PLUGIN.Class_Bullet:GetPos()
		return self.Pos
	end

	function PLUGIN.Class_Bullet:SetPos(pos)
		self.Pos = pos
	end

	function PLUGIN.Class_Bullet:GetVelocity()
		return self.Vel
	end

	function PLUGIN.Class_Bullet:SetVelocity(vel)
		self.Vel = vel
	end

	function PLUGIN.Class_Bullet:ApplyForceCenter(vel)
		self.Vel = self.Vel + vel
	end

	function PLUGIN.Class_Bullet:Hit(trace, len, len_before)
		if(self.DieOnHit)then
			-- if(SERVER)then	--; WARNING
				self:Die()
				return
			-- end
		end

		if(trace.StartSolid or trace.AllSolid)then
			if(self.OnStopped)then
				self:OnStopped(trace.HitPos, "solid", trace)
			end

			self:Die()
			return
		end
		
		local new_vel_normal, len, ricochet, ang_diff, stopped = PLUGIN.CalcHit(trace, len, len_before, self.TraceMask, self.Penetration, self.SizeMins, self.SizeMaxs)
		self.LastHitRicochet = ricochet

		--[[if(stopped)then
			self:Die()

			return
		end--]]

		if(ricochet)then
			local len_subtract_frac = (90 - ang_diff) / 90
			local resist_mul = PLUGIN.CalcMaterialResist(self.PenetratingMaterial)
			len_before = len_before - math.min(resist_mul * self.AirResistMul * 140 * len_subtract_frac * len_before * len_before, len_before)	--; Не подтверждено ни чем
			len = math.min(len, len_before)
			
			self.Damage = (self.Damage or 0) * PLUGIN.RicochetDamageMul

			PLUGIN.PlayImpactSound(trace, true)
			
			if(self.PostRicochet)then
				self:PostRicochet(new_vel_normal, len, ricochet, ang_diff, len_before, trace)
			end
		else
			self.Pos = self.Pos + new_vel_normal * 1
			self.PenetratingMaterial = trace.MatType
			self.PenetratingStartPos = trace.HitPos
			self.PenetratingTrace = trace
			
			if(trace.HitSky)then
				self.PenetratingSky = true
			else
				local resist_mul = PLUGIN.CalcMaterialResist(self.PenetratingMaterial, 1)
				local resist = math.min(resist_mul * self.AirResistMul / self.PhysPenetrationMul * 200000000 / self.Mass, len_before)	--; Не подтверждено ни чем
				len_before = len_before - resist
				len = math.min(len, len_before)
				-- self.AirResistMul = self.AirResistMul * 2
			end
			
			if(self.PostPenetration)then
				self:PostPenetration(new_vel_normal, len, ricochet, ang_diff, len_before, trace)
			end
			
			if(stopped)then
				if(self.OnStopped) then
					self:OnStopped(nil, "hit", trace)
				end

				self:Die()
			end
		end
		
		return new_vel_normal, len, len_before
	end

	function PLUGIN.Class_Bullet:Die()
		self:Remove()
	end

	function PLUGIN.Class_Bullet:Remove()
		if(self.PreRemove)then
			if(self:PreRemove() == false)then
				return
			end
		end

		PLUGIN:RunHook("BulletRemoved", self)

		self.Removed = true
		PLUGIN.BulletsTable[self.Key] = nil
		
		if(SERVER and not self.NoNetwork)then
			if(self.CreationTime ~= CurTime())then
				PLUGIN.NetworkBulletRemove(self)
			end
		end
		
		if(self.PostRemove)then
			self:PostRemove()
		end
	end
--//

--\\Creation
	local default_scope_click_mil = 0.1

	local function is_weapon(ent)
		return IsValid(ent) and ent.IsWeapon and ent:IsWeapon()
	end

	local function get_zeroing_weapon(bullet)
		if is_weapon(bullet.Inflictor) then return bullet.Inflictor end
		if is_weapon(bullet.Weapon) then return bullet.Weapon end

		local shooter = bullet.Shooter or bullet.Attacker or bullet.Owner
		if IsValid(shooter) and shooter.GetActiveWeapon then
			local active = shooter:GetActiveWeapon()
			if is_weapon(active) then return active end
		end
	end

	local function usable_vector(vec)
		if isvector(vec) and vec:LengthSqr() > 0 then return vec:GetNormalized() end
	end

	function PLUGIN.ApplyScopeZeroing(bullet)
		if bullet.IsFragment or bullet._ZCityScopeZeroingApplied then return end

		local wep = get_zeroing_weapon(bullet)
		if not wep or not wep.sizeperekrestie then return end

		local clicks_x = math.Round(tonumber(wep.ReticleClicksX) or wep:GetNWInt("ZCityScopeClicksX", 0))
		local clicks_y = math.Round(tonumber(wep.ReticleClicksY) or wep:GetNWInt("ZCityScopeClicksY", 0))
		if clicks_x == 0 and clicks_y == 0 then return end

		local click_mil = math.max(0, tonumber(wep.scope_click_mil) or default_scope_click_mil)
		if click_mil <= 0 then return end

		local dir = usable_vector(bullet.DirOriginal) or usable_vector(bullet.Dir) or usable_vector(bullet.Vel)
		if not dir then return end

		local ang = dir:Angle()
		local corrected = dir + ang:Right() * math.tan(clicks_x * click_mil / 1000) + ang:Up() * math.tan(clicks_y * click_mil / 1000)
		if corrected:LengthSqr() <= 0 then return end
		corrected:Normalize()

		local speed = isvector(bullet.Vel) and bullet.Vel:Length() or 0
		if speed > 0 then
			bullet.Vel = corrected * speed
			bullet.StartLen = speed
			bullet.Dir = nil
		else
			bullet.Dir = corrected
		end

		bullet.DirOriginal = nil
		bullet._ZCityScopeZeroingApplied = true
	end

	local function unwrap_axis(value, reference)
		return value - math.floor((value - reference) / 16384 + 0.5) * 16384
	end

	function PLUGIN.UnwrapPosition(pos, reference)
		return Vector(unwrap_axis(pos.x, reference.x), unwrap_axis(pos.y, reference.y), unwrap_axis(pos.z, reference.z))
	end

	function PLUGIN.ThinkBulletLagCompensated(bullet)
		local shooter = bullet.Shooter
		local lag_compensate = SERVER and not bullet.IsFragment and IsValid(shooter) and shooter:IsPlayer() and (bullet.CreationTime + 1 >= CurTime())

		if(lag_compensate)then
			shooter:LagCompensation(true)
		end

		if(lag_compensate)then
			local ok, err = xpcall(function() bullet:Think() end, debug.traceback)
			shooter:LagCompensation(false)
			if not ok then error(err, 0) end
		else
			bullet:Think()
		end
	end

	function PLUGIN.CreateBullet(bullet)
		if SERVER then
			PLUGIN.ApplyScopeZeroing(bullet)
		elseif bullet.Pos and IsValid(bullet.Owner) then
			bullet.Pos = PLUGIN.UnwrapPosition(bullet.Pos, bullet.Owner:GetShootPos())
		end

		local drag_already_scaled = CLIENT and bullet.AirResistMul ~= nil
		local nextBullet
		if bullet.Num and bullet.Num > 1 then
			nextBullet = copy_bullet(bullet)
			nextBullet.Num = bullet.Num - 1
			bullet.Num = 1
		end
		setmetatable(bullet, PLUGIN.Class_Bullet)
		translate_default_bullet_to_phys(bullet)
		
		bullet.AmmoID = bullet.AmmoID or 0
		bullet.Damage = bullet.Damage or 1
		bullet.AirResistMul = bullet.AirResistMul or 0.0001	--; AMMOID
		if not drag_already_scaled then
			bullet.AirResistMul = bullet.AirResistMul / 5	--; Подтвердить вычислением
		end
		bullet.Distance = bullet.Distance or 56756
		bullet.DistanceTraveled = 0
		bullet.LifeTime = bullet.LifeTime or 5
		bullet.LoseVelocity = bullet.LoseVelocity or 1	--; REDO
		bullet.Penetration = bullet.Penetration or 10
		define_if_not_defined(bullet, "DieOnHit", false)
		define_if_not_defined(bullet, "NoNetwork", false)
		define_if_not_defined(bullet, "NoNetworkUpdate", false)
		bullet.CreationTime = bullet.CreationTime or CurTime()
		bullet.LastUpdateTime = bullet.LastUpdateTime or bullet.CreationTime
		bullet.TraceFilter = bullet.TraceFilter or bullet.Shooter
		bullet.Key = bullet.Key or #PLUGIN.BulletsTable + 1
		bullet.HG_IsBullet = true
		PLUGIN.BulletsTable[bullet.Key] = bullet
		
		if(bullet.Damage == 0)then
			bullet.Damage = game.GetAmmoPlayerDamage(bullet.AmmoID) or 0
		end
		
		PLUGIN:RunHook("BulletPostSetup", bullet)
		if SERVER and not bullet.IsFragment and CAI and CAI.Target and CAI.Target.ApplyBulletAim then
			CAI.Target.ApplyBulletAim(bullet.Shooter, bullet, true)
			if CAI.Target.ApplyBulletRecoil then CAI.Target.ApplyBulletRecoil(bullet.Shooter, bullet, true) end
		end

		if(SERVER and not bullet.IsFragment and IsValid(bullet.Shooter) and bullet.Shooter:IsPlayer())then
			bullet.Vel = bullet.Vel + bullet.Shooter:GetVelocity()
		end
		
		PLUGIN.ThinkBulletLagCompensated(bullet)
		
		if nextBullet then PLUGIN.CreateBullet(nextBullet) end

		if(SERVER and not bullet.Removed and not bullet.NoNetwork)then
			PLUGIN.NetworkBulletFull(bullet, nil)
		end
		
		PLUGIN:RunHook("BulletPostCreationNetwork", bullet)

		return bullet
	end
--//

--\\Calculations
	function PLUGIN.CalcMaterialResist(material, mul)
		return (PLUGIN.SurfaceHardness[material] or PLUGIN.DefaultSurfaceHardness) * (mul or 0.01)
	end

	function PLUGIN.PlayImpactSound(trace, is_ricochet)
		if(SERVER)then
			if(is_ricochet)then
				if(not HG_BulletImpactSounds or not HG_BulletImpactSounds.PlayRicochet(trace.HitPos))then
					local rnd = math.random(12)
					if(rnd >= 8)then rnd = rnd + 1 end
					sound.Play("arc9_eft_shared/ricochet/ricochet" .. rnd .. ".wav", trace.HitPos, 75, math.random(90, 110))
				end

				return true
			else
				return HG_BulletImpactSounds and HG_BulletImpactSounds.PlayMaterialImpact(trace) or false
			end
		end
		
		return false
	end

	PLUGIN.FragmentHardness = {
		[MAT_METAL] = 1,
		[MAT_VENT] = 0.9,
		[MAT_GRATE] = 0.8,
		[MAT_CONCRETE] = 0.8,
		[MAT_TILE] = 0.7,
		[MAT_COMPUTER] = 0.6,
		[MAT_GLASS] = 0.6,
		[MAT_PLASTIC] = 0.25,
		[MAT_WOOD] = 0.2,
	}

	PLUGIN.SpallDepth = {
		[MAT_METAL] = 0.8,
		[MAT_VENT] = 0.8,
		[MAT_GRATE] = 0.8,
		[MAT_COMPUTER] = 0.5,
		[MAT_CONCRETE] = 0.45,
		[MAT_TILE] = 0.4,
		[MAT_GLASS] = 0.6,
	}

	PLUGIN.MetalMats = {
		[MAT_METAL] = true,
		[MAT_VENT] = true,
		[MAT_GRATE] = true,
		[MAT_COMPUTER] = true,
	}

	PLUGIN.MaxFragmentsPerTick = 16

	local fragment_budget, fragment_budget_tick = 0, -1

	function PLUGIN.BulletEnergy(bullet, len)
		local speed = (len or 0) / 52.5

		return math.max(bullet.Mass or 0, 0) / 2000 * speed * speed
	end

	function PLUGIN.SetImpactEffect(effectdata, trace)
		if hg.SuppressFleshImpact(trace) then return end
		local replacedSound = HG_BulletImpactSounds and HG_BulletImpactSounds.PlayMaterialImpact(trace)

		if(replacedSound)then
			HG_BulletImpactSounds.MakeEffectSilent(effectdata)
			util.Effect("Impact_GMOD", effectdata, true, true)
		else
			util.Effect("Impact", effectdata, true, true)
		end
	end

	function PLUGIN.FragmentCount(energy, hardness, mul)
		if(not energy or energy <= 0)then return 0 end

		local expected = hardness * (energy / 2000) ^ 0.75 * (mul or 1)
		local count = math.floor(expected)

		if(math.random() < expected - count)then
			count = count + 1
		end

		return math.min(count, 8)
	end

	function PLUGIN.SpawnFragments(parent, pos, dir, spread, count, energy, metal)
		if(not SERVER or count <= 0)then return end

		local tick = engine.TickCount()
		if(fragment_budget_tick ~= tick)then
			fragment_budget_tick, fragment_budget = tick, 0
		end

		count = math.min(count, PLUGIN.MaxFragmentsPerTick - fragment_budget)
		if(count <= 0)then return end
		fragment_budget = fragment_budget + count

		local effectdata = EffectData()
		effectdata:SetOrigin(pos)
		effectdata:SetNormal(dir)
		effectdata:SetMagnitude(count)
		effectdata:SetScale(spread)
		effectdata:SetFlags(metal and 1 or 0)
		util.Effect("hg_bulletfrags", effectdata, true, true)

		local shooter, inflictor = parent.Shooter, parent.Inflictor
		local damage = math.Clamp(1.5 + math.sqrt(math.max(energy, 0)) * 0.05, 1.5, 10)

		timer.Simple(0, function()
			for i = 1, count do
				PLUGIN.CreateBullet({
					IsFragment = true,
					Pos = Vector(pos),
					Vel = (dir + VectorRand() * spread):GetNormalized() * math.Rand(140, 300) * 52.5,
					Shooter = IsValid(shooter) and shooter or nil,
					Inflictor = IsValid(inflictor) and inflictor or nil,
					AmmoID = -1,
					AmmoForce = 10,
					Damage = damage * math.Rand(0.6, 1.2),
					Force = 0.2,
					Mass = 0.6,
					Diameter = 2,
					Penetration = 1,
					Size = 0,
					DieOnHit = true,
					NoNetwork = true,
					LifeTime = 0.4,
					Distance = 700,
					AirResistMul = 0.002,
					TraceFilter = {},
					TracerSetings = {MaxPathPoints = 1},
				})
			end
		end)
	end

	function PLUGIN.ImpactAftermath(bullet, trace, energy)
		local ricochet = bullet.LastHitRicochet
		local in_dir = trace.Normal

		local hardness = PLUGIN.FragmentHardness[trace.MatType]
		if(not hardness or trace.HitSky)then return end

		local normal = trace.HitNormal
		local reflect = in_dir - normal * (2 * in_dir:Dot(normal))
		local count = PLUGIN.FragmentCount(energy, hardness, ricochet and 0.5 or 1)
		PLUGIN.SpawnFragments(bullet, trace.HitPos + normal, (normal + reflect):GetNormalized(), 0.6, count, energy * 0.4, PLUGIN.MetalMats[trace.MatType])

		if(bullet.Removed and not ricochet)then
			PLUGIN.BackSpall(bullet, trace, in_dir, energy)
		end
	end

	function PLUGIN.ExitSpall(bullet, pos, dir, mat_type, energy)
		local hardness = PLUGIN.FragmentHardness[mat_type]
		if(not hardness or hardness < 0.7 or energy <= 0)then return end

		PLUGIN.SpawnFragments(bullet, pos + dir, dir, 0.35, PLUGIN.FragmentCount(energy, hardness, 0.6), energy * 0.5, PLUGIN.MetalMats[mat_type])
	end

	function PLUGIN.BackSpall(bullet, trace, dir, energy)
		local mat_type = trace.MatType
		local hardness = PLUGIN.FragmentHardness[mat_type]
		local depth_mul = PLUGIN.SpallDepth[mat_type]
		if(not hardness or not depth_mul or energy <= 0)then return end

		local depth = math.sqrt(energy / 1000) * depth_mul
		if(depth < 0.5)then return end

		local back = util.TraceLine({
			start = trace.HitPos + dir * depth,
			endpos = trace.HitPos + dir * 0.25,
			mask = bullet.TraceMask or MASK_SHOT,
		})
		if(back.StartSolid or not back.Hit)then return end

		local metal = PLUGIN.MetalMats[mat_type]

		PLUGIN.SpawnFragments(bullet, back.HitPos + dir, dir, 0.45, PLUGIN.FragmentCount(energy, hardness, 0.8), energy * 0.5, metal)
	end

	function PLUGIN.ArmorSpall(bullet, pos, out_dir, hardness)
		local energy = bullet.KineticEnergy or 0

		PLUGIN.SpawnFragments(bullet, pos + out_dir * 2, out_dir, 0.9, PLUGIN.FragmentCount(energy, hardness, 0.8), energy * 0.4, true)
	end

	function PLUGIN.ApplyPenetrationLoss(bullet, material, entry_pos, exit_pos)
		local penetration = tonumber(bullet.Penetration) or 10
		local hardness = PLUGIN.SurfaceHardness[material] or PLUGIN.DefaultSurfaceHardness
		local max_depth = math.Clamp(penetration * 3 / hardness * 0.4, 1, 128)

		bullet.Penetration = math.max(penetration * (1 - entry_pos:Distance(exit_pos) / max_depth), 0)

		local is_grate = bit.band(util.PointContents(entry_pos), CONTENTS_GRATE) ~= 0
		local damage_mul = is_grate and PLUGIN.PenetrationDamageMul[MAT_GRATE] or PLUGIN.PenetrationDamageMul[material] or PLUGIN.DefaultPenetrationDamageMul
		bullet.Damage = (bullet.Damage or 0) * damage_mul
	end

	function PLUGIN.CalcVelocityLostInMaterial(material, dist, len_before)
		local resist_mul = PLUGIN.CalcMaterialResist(material, 2)
		
		return math.max(len_before - resist_mul * dist, 0)
	end

	function PLUGIN.CalcHit(trace, len, len_before, trace_mask, penetration, size_mins, size_maxs)
		local trace_len = trace.Fraction * len
		local len_left = len - trace_len
		local trace_normal = trace.Normal
		local trace_hit_normal = trace.HitNormal
		local trace_angle = trace_normal:Angle()
		local surface_normal = trace.HitNormal
		
		--=\\
			local ricochet = true
			local stopped = false
			local ang_diff = -(math.deg(math.acos(trace_hit_normal:DotProduct(trace_normal))) - 180)	--; TODO
			local mat_hardness = PLUGIN.SurfaceHardness[trace.MatType] or PLUGIN.DefaultSurfaceHardness
			local penetration_mul = 1 - mat_hardness

			if(true)then	--; Доп вычисление REDO
				if(len_before < 2500)then
					ricochet = false
					stopped = true
				else
					--; Даже при большом угле считать пробитие поверхности для проверки на истинный рикошет
					local penetration_dist = len_before * penetration_mul * PLUGIN.FirstPenetrationMul
					local hull_trace = {}
					local move_vector = trace_normal * penetration_dist
					hull_trace.start = trace.HitPos + trace_normal * 1.0
					hull_trace.endpos = hull_trace.start + move_vector
					hull_trace.mask = trace_mask
					local trace_new = util.TraceLine(hull_trace)
					
					if(trace_new.HitTexture == "**studio**")then
						local max_penetrate_iterations = 5
						local one_penetrate_chunk = (move_vector) / max_penetrate_iterations
						
						for penetrate_iteration = 1, max_penetrate_iterations do
							hull_trace.start = trace.HitPos + one_penetrate_chunk * penetrate_iteration + trace_normal
							hull_trace.endpos = hull_trace.start - one_penetrate_chunk * penetrate_iteration - trace_normal
							hull_trace.mask = trace_mask
							hull_trace.mins = size_mins
							hull_trace.maxs = size_maxs
							local trace_penetrating = nil
							
							if(size_mins and size_maxs)then
								trace_penetrating = util.TraceHull(hull_trace)
							else
								trace_penetrating = util.TraceLine(hull_trace)
							end
							
							if(!trace_penetrating.StartSolid)then
								ricochet = false

								break
							else
								if penetrate_iteration == max_penetrate_iterations then
									stopped = true
								end
							end
						end
					else
						if(trace.HitSky)then
							ricochet = false
						elseif(!trace_new.AllSolid and trace.HitTexture != "**displacement**")then
							if(size_mins and size_maxs)then	--; DEPRECATED
								--
							else
								ricochet = false
							end
						end
					end
					
					if((90 - ang_diff + util.SharedRandom("Ricochet", -15, 15, CurTime() * 100)) > (60 * mat_hardness * 0.6))then
						ricochet = false
					end
				end
			end
		--=//
		
		local ricochet_frac = (90 - ang_diff) / 90
		local new_vel_normal = nil
		
		if(ricochet)then
			trace_angle:RotateAroundAxis(surface_normal, 180)
			
			new_vel_normal = -trace_angle:Forward()
			new_vel_normal = new_vel_normal + Vector(util.SharedRandom("Ricochet", -1, 1, CurTime() + 1) * 0.3, util.SharedRandom("Ricochet", -1, 1, CurTime() + 2) * 0.3, util.SharedRandom("Ricochet", -1, 1, CurTime() + 3) * 0.3) * ricochet_frac
			new_vel_normal:Normalize()
		else
			new_vel_normal = trace_normal
		end
		
		return new_vel_normal, len_left, ricochet, ang_diff, stopped
	end
--//

--\\Hooks
	PLUGIN:AddHook("Think", function()
		for key, bullet in pairs(PLUGIN.BulletsTable) do
			PLUGIN.ThinkBulletLagCompensated(bullet)
		end
	end)

	if(CLIENT)then
		PLUGIN:AddHook("PostDrawTranslucentRenderables", function(bDepth, bSkybox)
			if(not bSkybox)then
				for key, bullet in pairs(PLUGIN.BulletsTable) do
					bullet:Draw()	--; I wasn't able to do the think part and render part at the same time cause then it'll bounce even with game paused
				end
			end
		end)
	end
--//

hook.Add("PostCleanupMap", "PhysBullets", function()
	for key, bullet in pairs(PLUGIN.BulletsTable) do
		bullet:Die()
	end
end)

hook.Add("EntityFireBullets", "あPhysBullets", function(ent, bullet)
	if not bullet.DontUsePhysBullets and not bullet.ZCityWindDisablePhysBullets then
		if(SERVER)then
			local attacker = IsValid(bullet.Attacker) and bullet.Attacker or ent
			if IsValid(attacker) and attacker:IsWeapon() and IsValid(attacker:GetOwner()) then attacker = attacker:GetOwner() end
			bullet.Attacker = attacker
			bullet.Shooter = IsValid(bullet.Shooter) and bullet.Shooter or attacker
			bullet.Inflictor = IsValid(bullet.Inflictor) and bullet.Inflictor or ent

			if(!IsValid(bullet.IgnoreEntity))then
				bullet.IgnoreEntity = attacker
			end

			bullet.Spread = bullet.Spread or vector_origin

			if isnumber(bullet.Spread) then
				bullet.Spread = Vector(bullet.Spread, bullet.Spread, 0)
			end

			PLUGIN.CreateBullet(bullet)
		end
		
		return false
	end
	if SERVER and CAI and CAI.Target and CAI.Target.ApplyBulletAim then
		local adjusted = CAI.Target.ApplyBulletAim(ent, bullet)
		local recoiled = CAI.Target.ApplyBulletRecoil and CAI.Target.ApplyBulletRecoil(ent, bullet)
		return adjusted or recoiled
	end
end)

--\\Includes
	-- PLUGIN:Include("sv_plugin.lua")
	-- PLUGIN:Include("cl_plugin.lua")
--//
