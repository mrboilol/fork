function hg.GetCurrentArmor(ply)
	return ply:GetNetVar("Armor",{})
end

if CLIENT then
	net.Receive("hg_configure_armor", function()
		local ent = net.ReadEntity()
		if not IsValid(ent) then return end
		local state = table.Copy(ent:GetNetVar("ArmorItemState", {}))
		for key, value in pairs(hg.GetArmorDefaultState(ent.name) or {}) do
			if state[key] == nil then state[key] = value end
		end
		local frame = vgui.Create("DFrame")
		frame:SetSize(350, math.min(ScrH() - 80, ent.placement == "torso" and 730 or 360))
		frame:Center()
		frame:SetTitle("Configure " .. (hg.armorNames[ent.name] or ent.name or "armor"))
		frame:MakePopup()
		local controls = vgui.Create("DScrollPanel", frame)
		controls:Dock(FILL)
		local function describeOptions(row, describe)
			row.OnMenuOpened = function(_, menu)
				for _, option in ipairs(menu:GetCanvas():GetChildren()) do
					local description = option.GetText and describe(option:GetText())
					if description then option:SetTooltip(description) end
				end
			end
		end

		local quality = state.quality or 1
		local protection = state.protectionMultiplier or 1
		local health = state.healthMultiplier or 1
		local protectionLevel = state.protectionLevel or 3
		local protectionChoices = vgui.Create("DComboBox", controls)
		protectionChoices:Dock(TOP)
		protectionChoices:DockMargin(8, 6, 8, 0)
		protectionChoices:SetValue((ent.placement == "torso" and "Fabric protection class: " or "Protection class: ") .. (protectionLevel == "stab" and "Stab focused" or protectionLevel))
		for level = 1, 6 do protectionChoices:AddChoice(tostring(level)) end
		protectionChoices:AddChoice("Stab focused", "stab")
		protectionChoices:SetTooltip("Numeric classes scale fabric/base protection. Stab class gives fabric ballistic x0.08, blunt x0.8 and slash/stab x8. Plates have their own class.")
		describeOptions(protectionChoices, function(value)
			if value == "Stab focused" then return "Fabric/base armor: ballistic x0.08, blunt x0.8, slash/stab x8. Very weak against bullets. Plate class is independent." end
			local rating = hg.ArmorPlateLevels[tonumber(value)]
			if not rating then return end
			local scale = rating / hg.ArmorPlateLevels[3]
			return string.format("Base protection: ballistic, blunt, and stab x%.1f (level %s). Plate bonuses stay unchanged.", scale, value)
		end)
		protectionChoices.OnSelect = function(_, _, value, data) protectionLevel = data or tonumber(value) or value end

		local material, level, sides = "ceramic", 3, "none"
		if ent.placement == "torso" then
			local function choice(label, options, initial, changed, tooltip, optionTips)
				local row = vgui.Create("DComboBox", controls)
				row:Dock(TOP)
				row:DockMargin(8, 6, 8, 0)
				row:SetValue(label .. ": " .. tostring(initial))
				for _, option in ipairs(options) do row:AddChoice(option) end
				row:SetTooltip(tooltip)
				if optionTips then describeOptions(row, optionTips) end
				row.OnSelect = function(_, _, value) changed(value) end
			end
			material = state.plateMaterial or material
			level = state.plateLevel or level
			sides = state.plateSides or sides
			local function plateMass(materialKey, levelKey)
				local selected = table.Copy(state)
				selected.plateMaterial = materialKey
				selected.plateLevel = levelKey
				return hg.GetArmorPlateMass(ent, ent.name, selected)
			end
			choice("Plate material", {"ceramic", "steel", "polyethylene", "titan", "arsteel", "uhmwpe", "uhmwpe_ceramic", "uhmwpe_arsteel", "kevlar", "kevlar_ceramic", "kevlar_arsteel", "kevlar_titan", "riot"}, material, function(value) material = value end,
				"Changes each plate's weight and its ballistic, blunt, and stab protection on covered hits.", function(value)
					local plate = hg.ArmorPlateMaterials[value]
					if not plate then return end
					local rating = hg.ArmorPlateLevels[level]
				local profile = hg.ArmorProtectionLevels[level] or {}
					return string.format("Per plate: %.1f kg, %.1f maximum health; +%.2f bullet, +%.1f blunt, +%.1f slash/stab resistance. Covered carrier bullet resistance x%.2f. Spall chance %.0f%%. Front/back/side health is independent.", plateMass(value, level), plate.durability * rating / hg.ArmorPlateLevels[3], rating * plate.protection * 0.4 * (profile.ballistic or 1), rating * (plate.melee or 1) * 0.2 * (profile.melee or 1), rating * (plate.stab or 1) * 0.35 * (profile.stab or 1), plate.ballisticBaseMul or 1, (plate.spall or 0) * 100)
				end)
			choice("Plate protection class", {"1", "2", "3", "4", "5", "6", "stab"}, level, function(value) level = tonumber(value) or value end,
				"Changes plate ballistic, blunt, and stab protection on covered hits; weight follows class, material and coverage.", function(value)
				local rating = hg.ArmorPlateLevels[tonumber(value) or value]
					if not rating then return end
					local plate = hg.ArmorPlateMaterials[material]
				local profile = hg.ArmorProtectionLevels[tonumber(value) or value] or {}
					return string.format("Per plate: %.1f kg, %.1f maximum health; +%.2f bullet, +%.1f blunt, +%.1f slash/stab resistance. Covered carrier bullet resistance x%.2f. Spall chance %.0f%%. Front/back/side health is independent.", plateMass(material, tonumber(value) or value), plate.durability * rating / hg.ArmorPlateLevels[3], rating * plate.protection * 0.4 * (profile.ballistic or 1), rating * (plate.melee or 1) * 0.2 * (profile.melee or 1), rating * (plate.stab or 1) * 0.35 * (profile.stab or 1), plate.ballisticBaseMul or 1, (plate.spall or 0) * 100)
				end)
			choice("Plate coverage", {"none", "front", "back", "both", "all"}, sides, function(value) sides = value end,
				"Chooses which torso directions receive plate bonuses. Each covered direction adds one plate's weight.", function(value)
					local count = value == "all" and 4 or value == "both" and 2 or value == "none" and 0 or 1
					local covered = {none = "No plate coverage", front = "Front only", back = "Back only", both = "Front and back", all = "Front, back, left, and right"}
					if not covered[value] then return end
					return string.format("%s: %d plate%s, +%.1f weight with %s. Uncovered hits use carrier protection only.",
						covered[value], count, count == 1 and "" or "s", count * plateMass(material, level), material)
				end)
			for _, setting in ipairs(hg.ArmorPlateGeometry) do
				state[setting.field] = state[setting.field] or setting.default
				local row = vgui.Create("DNumSlider", controls)
				row:Dock(TOP)
				row:SetText(setting.label)
				row:SetMin(setting.min)
				row:SetMax(setting.max)
				row:SetDecimals(1)
				row:SetValue(state[setting.field])
				row:SetTooltip("Actual coverage in torso-bone local Source units. Size changes installed weight; offset changes contact position. Native fabric remains outside the plates.")
				row.OnValueChanged = function(_, value) state[setting.field] = value end
			end
		end

		local apply = vgui.Create("DButton", frame)
		apply:Dock(BOTTOM)
		apply:SetTall(32)
		apply:SetText("Apply armor configuration")
		apply.DoClick = function()
			net.Start("hg_configure_armor")
				net.WriteEntity(ent)
				net.WriteFloat(quality)
				net.WriteString(material)
				net.WriteString(tostring(level))
				net.WriteString(sides)
				net.WriteFloat(protection)
				net.WriteUInt(math.Round(health), 3)
				net.WriteString(tostring(protectionLevel))
				for _, setting in ipairs(hg.ArmorPlateGeometry) do net.WriteFloat(state[setting.field] or setting.default) end
			net.SendToServer()
			frame:Close()
		end
	end)

	local ARMOR_RUST_WEAR_THRESHOLD = 0.75

	local whitelist = {
		weapon_physgun = true,
		gmod_tool = true,
		gmod_camera = true,
		weapon_crowbar = true,
		weapon_pistol = true,
		weapon_crossbow = true
	}
	
	local models_female = {
		["models/player/group01/female_01.mdl"] = true,
		["models/player/group01/female_02.mdl"] = true,
		["models/player/group01/female_03.mdl"] = true,
		["models/player/group01/female_04.mdl"] = true,
		["models/player/group01/female_05.mdl"] = true,
		["models/player/group01/female_06.mdl"] = true,
		["models/player/group03/female_01.mdl"] = true,
		["models/player/group03/female_02.mdl"] = true,
		["models/player/group03/female_03.mdl"] = true,
		["models/player/group03/female_04.mdl"] = true,
		["models/player/group03/female_05.mdl"] = true,
		["models/player/group03/police_fem.mdl"] = true
	}
	
	local PixVis
	hook.Add("Initialize", "SetupPixVis", function() PixVis = util.GetPixelVisibleHandle() end)
	local islply

	local blmodels = {
		["models/monolithservers/kerry/swat_male_02.mdl"] = true,
		["models/monolithservers/kerry/swat_male_04.mdl"] = true,
		["models/monolithservers/kerry/swat_male_07.mdl"] = true,
		["models/monolithservers/kerry/swat_male_08.mdl"] = true,
		["models/monolithservers/kerry/swat_male_09.mdl"] = true,
		["models/dejtriyev/smo/ukr_soldier.mdl"] = true,
		["models/dejtriyev/smo/zuperzoldat.mdl"] = true,
		["models/pms/quantum_break/characters/operators/monarchoperator01playermodel.mdl"] = true,
	}

	local blVestmodels = {
		["models/player/group03m/male_01.mdl"] = true,
    	["models/player/group03m/male_02.mdl"] = true,
    	["models/player/group03m/male_03.mdl"] = true,
    	["models/player/group03m/male_04.mdl"] = true,
    	["models/player/group03m/male_05.mdl"] = true,
    	["models/player/group03m/male_06.mdl"] = true,
    	["models/player/group03m/male_07.mdl"] = true,
    	["models/player/group03m/male_08.mdl"] = true,
    	["models/player/group03m/male_09.mdl"] = true,
    	["models/player/group03m/female_01.mdl"] = true,
    	["models/player/group03m/female_02.mdl"] = true,
    	["models/player/group03m/female_03.mdl"] = true,
    	["models/player/group03m/female_04.mdl"] = true,
    	["models/player/group03m/female_05.mdl"] = true,
    	["models/player/group03m/female_06.mdl"] = true,
		["models/player/group03/male_01.mdl"] = true,
    	["models/player/group03/male_02.mdl"] = true,
    	["models/player/group03/male_03.mdl"] = true,
    	["models/player/group03/male_04.mdl"] = true,
    	["models/player/group03/male_05.mdl"] = true,
    	["models/player/group03/male_06.mdl"] = true,
    	["models/player/group03/male_07.mdl"] = true,
    	["models/player/group03/male_08.mdl"] = true,
    	["models/player/group03/male_09.mdl"] = true,
    	["models/player/group03/female_01.mdl"] = true,
    	["models/player/group03/female_02.mdl"] = true,
    	["models/player/group03/female_03.mdl"] = true,
    	["models/player/group03/female_04.mdl"] = true,
    	["models/player/group03/female_05.mdl"] = true,
    	["models/player/group03/female_06.mdl"] = true,

        ["models/1000shells/hl2rp/rebels/rebels_standart/van.mdl"] = true,
        ["models/1000shells/hl2rp/rebels/rebels_standart/ted.mdl"] = true,
        ["models/1000shells/hl2rp/rebels/rebels_standart/joe.mdl"] = true,
        ["models/1000shells/hl2rp/rebels/rebels_standart/eric.mdl"] = true,
        ["models/1000shells/hl2rp/rebels/rebels_standart/art.mdl"] = true,
        ["models/1000shells/hl2rp/rebels/rebels_standart/sandro.mdl"] = true,
        ["models/1000shells/hl2rp/rebels/rebels_standart/mike.mdl"] = true,
        ["models/1000shells/hl2rp/rebels/rebels_standart/vance.mdl"] = true,
        ["models/1000shells/hl2rp/rebels/rebels_standart/erdim.mdl"] = true,

		["models/romka/player/combine_super_soldier.mdl"] = true,
		["models/romka/player/combine_soldier.mdl"] = true
	}

	function RenderArmors(ply, armors, ent)

		if not IsValid(ply) or not armors then return end
	
		--if armors and #armors < 1 then return end
		
		local wep = ply:IsPlayer() and ply:GetActiveWeapon()
		
		islply = ((ply:IsRagdoll() and hg.RagdollOwner(ply)) or ply) == (LocalPlayer():Alive() and LocalPlayer() or LocalPlayer():GetNWEntity("spect",LocalPlayer())) and GetViewEntity() == (LocalPlayer():Alive() and LocalPlayer() or LocalPlayer():GetNWEntity("spect",LocalPlayer()))
	
		if islply and IsValid(wep) and whitelist[wep:GetClass()] then
			if not ent.modelArmor then return end
			for k,v in ipairs(ent.modelArmor) do
				if IsValid(v) then
					v:Remove()
					v = nil
				end
			end
			return
		end
		
	
		if not ent.shouldTransmit or ent.NotSeen then
			if not ent.modelArmor then return end
			for k,v in ipairs(ent.modelArmor) do
				if IsValid(v) then
					v:Remove()
					v = nil
				end
			end
			return
		end
		
		DrawArmors(ply,armors,ent)

	end	

	local swatTorsoArmorScale = 1.08
	local swatHelmetOffset = Vector(0, 0, 1)
	local swatHelmetPlacements = {
		["helmet"] = true,
		["visor"] = true,
		["helmet_jaw"] = true,
		["helmet_ears"] = true
	}

	function DrawArmors(ply, armors, ent)
		if not IsValid(ply) or not armors then return end
		if blmodels[ply:GetModel()] then return end
		local lply = LocalPlayer():Alive() and LocalPlayer() or LocalPlayer():GetNWEntity("spect")
		islply = ((ply:IsRagdoll() and hg.RagdollOwner(ply)) or ply) == lply and (LocalPlayer():Alive() and (GetViewEntity() == lply) or (viewmode == 1))
		
		for placement, armor in pairs(armors) do
			if placement == "torso" and blVestmodels[ply:GetModel()] then continue end
			local armorGroup = hg.armor[placement]
			if not armorGroup or not armor then continue end
			local armorData = armorGroup[armor]
			if not armorData then continue end

			if armorData["model"] == "" then continue end

			ply.modelArmor = ply.modelArmor or {}
			local fem = ThatPlyIsFemale(ent)
			local wearerScale = placement == "torso" and ply.PlayerClassName == "swat" and swatTorsoArmorScale or 1
			local armorScale = ((fem and armorData.femscale) or armorData.scale or 1) * wearerScale
			local armorModel = ply:GetNWString("ArmorModel" .. armor, "")
			if armorModel == "" then armorModel = armorData["model"] end
			if not armorModel or armorModel == "" then continue end

			if not IsValid(ply.modelArmor[armor]) then
				local model = ClientsideModel(armorModel)
				if not IsValid(model) then model = ClientsideModel(armorData["model"]) end
				if not IsValid(model) then continue end
				ply.modelArmor[armor] = model
				model:SetNoDraw(true)
				model:SetModelScale(armorScale)
				local fallback_mat = istable(armorData.material) and armorData.material[1] or armorData.material
				if model.materialset != ply:GetNWString("ArmorMaterials" .. armor, fallback_mat) then
					model.materialset = ply:GetNWString("ArmorMaterials" .. armor, fallback_mat)
					model:SetSubMaterial(0, ply:GetNWString("ArmorMaterials" .. armor, fallback_mat))
				end

				if ent:GetNWInt("ArmorSkins" .. armor, 0) and not model.skinset then
					model.skinset = true
					model:SetSkin(ply:GetNWInt("ArmorSkins" .. armor, 0))
				end
				if not armorData.nobonemerge then
					model:AddEffects(EF_BONEMERGE)
				end
				ply:CallOnRemove("removearmors"..placement,function()
					if ply.modelArmor and IsValid(model) then
						model:Remove()
						model = nil
					end
				end)
				ent:CallOnRemove("removearmors"..placement,function()
					if ent.modelArmor and IsValid(model) then
						model:Remove()
						model = nil
					end
				end)

				ply.modelArmorBroken = ply.modelArmorBroken or {}
				if not IsValid(ply.modelArmorBroken[armor]) then
					local omodel = ClientsideModel(armorModel)
					if not IsValid(omodel) then omodel = ClientsideModel(armorData["model"]) end
					if IsValid(omodel) then
						omodel:SetNoDraw(true)
						omodel:SetModelScale(armorScale * 1.01)
						omodel:SetMaterial("models/props_wasteland/metal_tram001a")
						omodel:SetRenderMode(RENDERMODE_TRANSALPHA)
						omodel:SetColor(Color(255, 255, 255, 0))
						if not armorData.nobonemerge then
							omodel:AddEffects(EF_BONEMERGE)
						end
						ply.modelArmorBroken[armor] = omodel
					end
				end
			end

			local extraModelsData = armorData.extraModels or (armorData.extraModel and {armorData.extraModel})
			if extraModelsData then
				ply.modelArmorExtra = ply.modelArmorExtra or {}
				if not istable(ply.modelArmorExtra[armor]) then
					if IsValid(ply.modelArmorExtra[armor]) then ply.modelArmorExtra[armor]:Remove() end
					ply.modelArmorExtra[armor] = {}
				end
				for index, extraData in ipairs(extraModelsData) do
					if not IsValid(ply.modelArmorExtra[armor][index]) then
						local extraModel = ClientsideModel(extraData.model)
						extraModel:SetNoDraw(true)
						extraModel:SetModelScale(((fem and extraData.femscale) or extraData.scale or 1) * wearerScale)
						if extraData.material then extraModel:SetMaterial(extraData.material) end
						if extraData.skin ~= nil then extraModel:SetSkin(extraData.skin) end
						if not extraData.nobonemerge then extraModel:AddEffects(EF_BONEMERGE) end
						ply.modelArmorExtra[armor][index] = extraModel
						ply:CallOnRemove("removearmorextra" .. placement .. index, function()
							if IsValid(extraModel) then extraModel:Remove() end
						end)
						ent:CallOnRemove("removearmorextra" .. placement .. index, function()
							if IsValid(extraModel) then extraModel:Remove() end
						end)
					end
				end
			end
			
			local ent = hg.GetCurrentCharacter(ply)
	
			if not IsValid(ent) then return end
	
			local model = ply.modelArmor[armor]
			
			if not IsValid(model) then return end
			model:SetModelScale(armorScale)
			if armorData.toggleableVisor then
				model:SetBodygroup(0, hg.IsVisorLowered(ent, armor, armorData) and 0 or 1)
			end
			
			if ent.NotSeen or not ent.shouldTransmit then
				return
			end

			local mdl = string.Split(string.sub(ent:GetModel(),1,-5),"/")[#string.Split(string.sub(ent:GetModel(),1,-5),"/")]
			if mdl and model:GetFlexIDByName(mdl) then
				model:SetFlexWeight(model:GetFlexIDByName(mdl),1)
			end
			
			local armorAng = (fem and armorData.femAng) or armorData[4]
			local bone = ent:LookupBone(armorData["bone"])
			local matrix = bone and ent:GetBoneMatrix(bone)
			if not matrix then return end

			local bonePos, boneAng = matrix:GetTranslation(), matrix:GetAngles()
			local femPos = armorData.femPos or vector_origin
			bonePos:Add(boneAng:Forward() * (fem and femPos[1] or 0) + boneAng:Up() * (fem and femPos[2] or 0) + boneAng:Right() * (fem and femPos[3] or 0))
			local pos, ang = LocalToWorld(armorData[3], armorAng, bonePos, boneAng)
			if swatHelmetPlacements[placement] and ply.PlayerClassName == "swat" then
				pos:Add(swatHelmetOffset)
			end
			model:SetRenderOrigin(pos)
			model:SetRenderAngles(ang)
			model:SetParent(ent, bone)
			
			--model:SetupBones()
			
			if not (islply and armorData.norender) then
				model:DrawModel()
			end

			for index, extraData in ipairs(extraModelsData or {}) do
				local extraModel = ply.modelArmorExtra and ply.modelArmorExtra[armor] and ply.modelArmorExtra[armor][index]
				if IsValid(extraModel) and not (islply and (extraData.norender or armorData.norender)) then
					extraModel:SetModelScale(((fem and extraData.femscale) or extraData.scale or 1) * wearerScale)
					local extraLocalAng = (fem and extraData.femAng) or extraData.ang or angle_zero
					local extraBone = ent:LookupBone(extraData.bone or armorData.bone)
					local extraMatrix = extraBone and ent:GetBoneMatrix(extraBone)
					if not extraMatrix then continue end
					local extraBonePos, extraBoneAng = extraMatrix:GetTranslation(), extraMatrix:GetAngles()
					local extraFemPos = extraData.femPos or vector_origin
					extraBonePos:Add(extraBoneAng:Forward() * (fem and extraFemPos[1] or 0) + extraBoneAng:Up() * (fem and extraFemPos[2] or 0) + extraBoneAng:Right() * (fem and extraFemPos[3] or 0))
					local extraPos, extraAng = LocalToWorld(extraData.pos or vector_origin, extraLocalAng, extraBonePos, extraBoneAng)
					if swatHelmetPlacements[placement] and ply.PlayerClassName == "swat" then
						extraPos:Add(swatHelmetOffset)
					end
					extraModel:SetRenderOrigin(extraPos)
					extraModel:SetRenderAngles(extraAng)
					extraModel:SetParent(ent, extraBone)
					extraModel:DrawModel()
				end
			end

			local omodel = ply.modelArmorBroken and ply.modelArmorBroken[armor]
			if IsValid(omodel) then
				omodel:SetModelScale(armorScale * 1.01)
				if armorData.toggleableVisor then
					omodel:SetBodygroup(0, hg.IsVisorLowered(ent, armor, armorData) and 0 or 1)
				end
				-- Prefer the ragdoll/corpse's own wear value so it doesn't "heal"
				-- when the player respawns and hg.AddArmor resets the player's NWVar.
				local wear = (ent ~= ply and ent:GetNWFloat("ArmorWear" .. armor, -1) or -1)
				if wear < 0 then wear = ply:GetNWFloat("ArmorWear" .. armor, 0) end
				if wear >= ARMOR_RUST_WEAR_THRESHOLD and not (islply and armorData.norender) then
					omodel:SetRenderOrigin(pos)
					omodel:SetRenderAngles(ang)
					omodel:SetParent(ent, bone)
					local a = math.Clamp((wear - ARMOR_RUST_WEAR_THRESHOLD) / (1 - ARMOR_RUST_WEAR_THRESHOLD), 0, 1)
					a = a * a * (3 - 2 * a)
					omodel:SetColor(Color(255, 255, 255, a * 255))
					omodel:DrawModel()
				end
			end
		end
	end

	local defibModel = "models/weapons/defib/w_eq_defibrillator.mdl"
	local defibBone = "ValveBiped.Bip01_Spine2"
	local defibPos = Vector(1.5, 7.5, 0)
	local defibAng = Angle(85, 180, 90)
	local defibFemPos = Vector(-2.4, 0, 1.1)

	function hg.RenderDefibs(ent, ply)
		if not IsValid(ent) or not IsValid(ply) then return end

		if not (ply:GetNetVar("DefibAttached", false) or ent:GetNetVar("DefibAttached", false)) then
			if IsValid(ply.modelDefib) then
				ply.modelDefib:Remove()
				ply.modelDefib = nil
			end
			return
		end

		local bone = ent:LookupBone(defibBone)
		if not bone then return end

		if not IsValid(ply.modelDefib) then
			ply.modelDefib = ClientsideModel(defibModel)
			ply.modelDefib:SetNoDraw(true)

			ply:CallOnRemove("removedefib", function()
				if IsValid(ply.modelDefib) then
					ply.modelDefib:Remove()
					ply.modelDefib = nil
				end
			end)
		end

		local model = ply.modelDefib
		if not IsValid(model) then return end

		local matrix = ent:GetBoneMatrix(bone)
		if not matrix then return end

		local fem = ThatPlyIsFemale(ent)
		local bonePos, boneAng = matrix:GetTranslation(), matrix:GetAngles()
		bonePos:Add(boneAng:Forward() * (fem and defibFemPos[1] or 0) + boneAng:Up() * (fem and defibFemPos[2] or 0) + boneAng:Right() * (fem and defibFemPos[3] or 0))

		local pos, ang = LocalToWorld(defibPos, defibAng, bonePos, boneAng)
		model:SetRenderOrigin(pos)
		model:SetRenderAngles(ang)
		model:SetParent(ent, bone)
		model:DrawModel()
	end
	
	local unitModel = "models/w_models/weapons/w_eq_medkit.mdl"
	local unitBone = "ValveBiped.Bip01_Spine2"
	local unitPos = Vector(2, 5, 0)
	local unitAng = Angle(0, 90, 90)
	local unitFemPos = Vector(-1.5, 0, 0.75)

	function hg.RenderAutosurgeons(ent, ply)
		if not IsValid(ent) or not IsValid(ply) then return end

		if not (ply:GetNetVar("AutosurgeonAttached", false) or ent:GetNetVar("AutosurgeonAttached", false)) then
			if IsValid(ply.modelAutosurgeon) then
				ply.modelAutosurgeon:Remove()
				ply.modelAutosurgeon = nil
			end
			return
		end

		local bone = ent:LookupBone(unitBone)
		if not bone then return end

		if not IsValid(ply.modelAutosurgeon) then
			ply.modelAutosurgeon = ClientsideModel(unitModel)
			ply.modelAutosurgeon:SetNoDraw(true)

			ply:CallOnRemove("removeautosurgeon", function()
				if IsValid(ply.modelAutosurgeon) then
					ply.modelAutosurgeon:Remove()
					ply.modelAutosurgeon = nil
				end
			end)
		end

		local model = ply.modelAutosurgeon
		if not IsValid(model) then return end

		local matrix = ent:GetBoneMatrix(bone)
		if not matrix then return end

		local fem = ThatPlyIsFemale(ent)
		local bonePos, boneAng = matrix:GetTranslation(), matrix:GetAngles()
		bonePos:Add(boneAng:Forward() * (fem and unitFemPos[1] or 0) + boneAng:Up() * (fem and unitFemPos[2] or 0) + boneAng:Right() * (fem and unitFemPos[3] or 0))

		local pos, ang = LocalToWorld(unitPos, unitAng, bonePos, boneAng)
		model:SetRenderOrigin(pos)
		model:SetRenderAngles(ang)
		model:SetParent(ent, bone)
		model:DrawModel()
	end

	hook.Add("OnNetVarSet","ArmorVarSet",function(index, key, var)
		if key == "Armor" then
			local ent = Entity(index)
			if not IsValid(ent) then return end

			for k,v in pairs(ent.modelArmor or {}) do
				if IsValid(ent.modelArmor[k]) then
					ent.modelArmor[k]:Remove()
				end
				ent.modelArmor[k] = nil
			end

			for k,models in pairs(ent.modelArmorExtra or {}) do
				if istable(models) then
					for _, model in pairs(models) do
						if IsValid(model) then model:Remove() end
					end
				elseif IsValid(models) then
					models:Remove()
				end
				ent.modelArmorExtra[k] = nil
			end

			if ent.modelArmorBroken then
				for k,v in pairs(ent.modelArmorBroken) do
					if IsValid(ent.modelArmorBroken[k]) then
						ent.modelArmorBroken[k]:Remove()
					end
					ent.modelArmorBroken[k] = nil
				end
			end

			ent.armors = var
		elseif key == "ArmorStates" then
			local ent = Entity(index)
			if IsValid(ent) then ent.armor_states = var end
		end
	end)

	local droppedWearOverlays = {}

	local function EnsureDroppedWearOverlay(ent)
		if not IsValid(ent) then return end
		local idx = ent:EntIndex()
		if droppedWearOverlays[idx] then return end
		local mdl = ent:GetModel()
		if not mdl or mdl == "" or mdl == "models/error.mdl" then return end
		local omodel = ClientsideModel(mdl)
		if not IsValid(omodel) then return end
		omodel:SetNoDraw(true)
		omodel:SetModelScale(1.01)
		omodel:SetMaterial("models/props_wasteland/metal_tram001a")
		omodel:SetRenderMode(RENDERMODE_TRANSALPHA)
		omodel:SetColor(Color(255, 255, 255, 0))
		droppedWearOverlays[idx] = omodel
	end

	hook.Add("OnNetVarSet", "DroppedArmorWearOverlay", function(index, key, var)
		if key ~= "ArmorBroken" or not var then return end
		EnsureDroppedWearOverlay(Entity(index))
	end)

	hook.Add("OnEntityCreated", "DroppedArmorWearCheck", function(ent)
		if not IsValid(ent) then return end
		local cls = ent:GetClass()
		if not (cls and (cls:find("ent_armor") or cls == "armor_base")) then return end
		timer.Simple(0.1, function()
			if IsValid(ent) then EnsureDroppedWearOverlay(ent) end
		end)
	end)

	hook.Add("PostDrawTranslucentRenderables", "DroppedArmorWearOverlayDraw", function()
		for idx, omodel in pairs(droppedWearOverlays) do
			local parent = Entity(idx)
			if not IsValid(parent) or not IsValid(omodel) then
				if IsValid(omodel) then omodel:Remove() end
				droppedWearOverlays[idx] = nil
			else
				omodel:SetRenderOrigin(parent:GetPos())
				omodel:SetRenderAngles(parent:GetAngles())
				local wear = parent:GetNWFloat("ArmorWear", parent:GetNWBool("ArmorBroken", false) and 1 or 0)
				if wear >= ARMOR_RUST_WEAR_THRESHOLD and not parent:GetNWBool("ArmorUnusable", false) then
					local a = math.Clamp((wear - ARMOR_RUST_WEAR_THRESHOLD) / (1 - ARMOR_RUST_WEAR_THRESHOLD), 0, 1)
					a = a * a * (3 - 2 * a)
					omodel:SetColor(Color(255, 255, 255, a * 255))
					omodel:DrawModel()
				end
			end
		end
	end)
	
	local mat = Material("sprites/mat_jack_hmcd_helmover")
	loopingsound = nil

	local blurMat2, Dynamic2 = Material("pp/blurscreen"), 0

	local function BlurScreen(density,alpha)
		local layers, density, alpha = 1, density or .4, alpha or 255
		surface.SetDrawColor(255, 255, 255, alpha)
		surface.SetMaterial(blurMat2)
		local FrameRate, Num, Dark = 1 / FrameTime(), 3, 150

		for i = 1, Num do
			blurMat2:SetFloat("$blur", (i / layers) * density * Dynamic2)
			blurMat2:Recompute()
			render.UpdateScreenEffectTexture()
			surface.DrawTexturedRect(0, 0, ScrW(), ScrH())
		end

		Dynamic2 = math.Clamp(Dynamic2 + (1 / FrameRate) * 7, 0, 1)
	end

	local BlurAfterNVG = 5
	local CustomSndPlayed = false
	local NVGEnabled = false
	local cd = 0

	hook.Add( "Think", "NVGEnabling", function( )
		--print(lply:GetNWBool("NVG_Enabled", false))
		if lply:GetNWBool("NVG_Enabled", false) != NVGEnabled then
			--if cd > CurTime() then return end
			--cd = CurTime() + 1
			local armors = LocalPlayer().armors
			if armors and armors["face"] and hg.armor.face[armors["face"]].NVGRender then
				BlurAfterNVG = 5
				NVGEnabled = lply:GetNWBool("NVG_Enabled", false)
			end
		end
	end )

	local white = Material("color/white")
	local brainhemorrhage = Material( "overlays/brainhemorrhageoverlay.png" )

	local hg_gopro = ConVarExists("hg_gopro") and GetConVar("hg_gopro") or CreateClientConVar("hg_gopro", "0", true, false, "Toggle GoPro-like first-person camera view", 0, 1)
	hook.Add("Post Pre Post Processing", "renderHelmetThingy", function()
		cam.IgnoreZ(true)
		//cam.Start2D()
		local armors = lply.armors or {}

		if lply.soundhuy and not (armors["face"] and hg.armor.face[armors["face"]].loopsound) then
			lply:StopSound(lply.soundhuy)
			lply.soundhuy = nil
		end

		if GetViewEntity() != lply then
			return
		end
	
		lply.NVGEnabled = NVGEnabled

		if armors and armors["face"] then

			if hg.armor.face[armors["face"]].NVGRender and NVGEnabled then
				hg.armor.face[armors["face"]].NVGRender()

				if BlurAfterNVG > 0.01 then
					BlurScreen(BlurAfterNVG,BlurAfterNVG*125)
					local color = color_black
					color.a = BlurAfterNVG*75
					draw.RoundedBox(0,-1,-1,ScrW()+2, ScrH()+2,color)
					BlurAfterNVG = Lerp(0.5*FrameTime(),BlurAfterNVG,0)
				end
			end
			if hg.armor.face[armors["face"]].CustomSnd and not CustomSndPlayed and NVGEnabled then
				surface.PlaySound("snds_jack_gmod/equip2.ogg")
				timer.Simple(0.6,function()
					surface.PlaySound(hg.armor.face[armors["face"]].CustomSnd)
					ViewPunch2(Angle(1,1,-2))
				end)
				CustomSndPlayed = true
			end

			if hg.armor.face[armors["face"]].viewmaterial and !hg_gopro:GetBool() then
				local custommat = hg.armor.face[armors["face"]].viewmaterial

				surface.SetDrawColor(255,255,255,255)
				surface.SetMaterial(custommat or mat)
				surface.DrawTexturedRect(-1, -1, ScrW()+1, ScrH()+1)
				
				if lply:GetNetVar("zableval_masku", false) and lply.organism and not lply.organism.otrub then
					draw.NoTexture()
					surface.SetDrawColor(100,0,0,240)
					surface.DrawTexturedRect(0, 0, ScrW(), ScrH())
					surface.SetDrawColor(255,255,255,255)
					surface.SetMaterial(brainhemorrhage)
					surface.DrawTexturedRect(0, 0, ScrW(), ScrH())
				end
			end

			if hg.armor.face[armors["face"]].loopsound and (lply.organism and lply.organism.pulse <= 85) then
				if not lply.soundhuy then
					//lply.soundhuy = lply.organism and lply.organism.pulse > 80 and "scp cb/breath1gas.ogg" or hg.armor.face[armors["face"]].loopsound
					lply.soundhuy = hg.armor.face[armors["face"]].loopsound
					lply:StartLoopingSound(lply.soundhuy)
				end
			end
		end
		
		//local shouldplaysnd = lply.organism and lply.organism.pulse > 80 and "scp cb/breath1gas.ogg" or hg.armor.face[armors["face"]].loopsound
		if lply.soundhuy and ((not (armors["face"] and hg.armor.face[armors["face"]].loopsound)) or (lply.organism and lply.organism.pulse > 85)) then// or shouldplaysnd != lply.soundhuy) then
			lply:StopSound(lply.soundhuy)
			lply.soundhuy = nil
		end

		if armors and armors["head"] then
			local custommat = hg.armor.head[armors["head"]].viewmaterial
			
			if custommat != false then
				surface.SetDrawColor(255,255,255,255)
				surface.SetMaterial(custommat or mat)
				surface.DrawTexturedRect(-1, -1, ScrW()+1, ScrH()+1)
			end
			
			local customviewfunc = armors["head"] and hg.armor.head[armors["head"]].customviewrender
			if customviewfunc then
				customviewfunc(lply)
			end
		end

		if armors and armors["visor"] then
			local visor = armors["visor"]
			local visorData = hg.armor.visor and hg.armor.visor[visor]
			if visorData and visorData.viewmaterial and hg.IsVisorLowered(lply, visor, visorData) and not hg_gopro:GetBool() then
				surface.SetDrawColor(255,255,255,255)
				surface.SetMaterial(visorData.viewmaterial)
				surface.DrawTexturedRect(-1, -1, ScrW()+1, ScrH()+1)
			end
		end

		if IsValid(lply.EZNVGlamp) and armors and ((not armors["face"]) or (armors["face"] and !NVGEnabled)) then
			CustomSndPlayed = false
			lply.EZNVGlamp:Remove()
			surface.PlaySound("snds_jack_gmod/equip1.ogg")
			BlurAfterNVG = 5
			NVGEnabled = false
			ViewPunch2(Angle(-2,-1,2))
			hook.Add("RenderScreenspaceEffects","renderblur",function()
				BlurScreen(BlurAfterNVG,BlurAfterNVG*55)
				local color = color_black
				color.a = BlurAfterNVG*55
				draw.RoundedBox(0,-1,-1,ScrW()+2, ScrH()+2,color)
				BlurAfterNVG = Lerp(0.5*FrameTime(),BlurAfterNVG,0)
				if BlurAfterNVG <= 0.01 or IsValid(lply.EZNVGlamp) then
					hook.Remove("RenderScreenspaceEffects","renderblur")
					BlurAfterNVG = 5
				end
			end)
		end
		cam.IgnoreZ(false)
		//cam.End2D()
	end)

	hook.Add("Player_Death", "stopgasmasksound", function(ply)
		if ply == lply and lply.soundhuy then
			lply:StopSound(lply.soundhuy)
			lply.soundhuy = nil
		end
	end)
	
	local function equipmentMenu()
		RunConsoleCommand("hg_get_equipment")

		return 0
	end
	
	hook.Add("radialOptions", "equipment", function()
		local armors = LocalPlayer().armors or {}
		local inventory = LocalPlayer():GetNetVar("Inventory",{})
		inventory["Weapons"] = inventory["Weapons"] or {}
		local organism = LocalPlayer().organism or {}
	
		local tbl = table.Copy(armors)
		if inventory["Weapons"]["hg_flashlight"] then
			tbl["hg_flashlight"] = inventory["Weapons"]["hg_flashlight"]
		end

		if inventory["Weapons"]["hg_sling"] then
			tbl["hg_sling"] = inventory["Weapons"]["hg_sling"]
		end

		if inventory["Weapons"]["hg_brassknuckles"] then
			tbl["hg_brassknuckles"] = inventory["Weapons"]["hg_brassknuckles"]
		end

		local accessories = LocalPlayer():GetNetVar("Accessories", {})
		if istable(accessories) then
			for _, accessoryID in pairs(accessories) do
				local accessory = hg.Accessories and hg.Accessories[accessoryID]
				if accessory and accessory.model and accessory.placement and accessory.placement != "none" then
					tbl["accessory:" .. accessoryID] = accessoryID
				end
			end
		end
	
		local newEquipment = LocalPlayer():GetNetVar("zc_equipment", {})
		if not organism.otrub and (table.Count(tbl) > 0 or #newEquipment > 0) then
			hg.radialOptions = hg.radialOptions or {}
			local newEntry = {equipmentMenu, "Drop Equipment"}
			hg.radialOptions[#hg.radialOptions + 1] = newEntry
		end
	end)
	
	
	concommand.Add("hg_add_equipment", function(ply, cmd, args)
		local att = args[1]
		net.Start("hg_add_equipment")
		net.WriteString(att)
		net.SendToServer()
	end)
	
	concommand.Add("hg_drop_equipment", function(ply, cmd, args)
		local att = args[1]
		net.Start("hg_drop_equipment")
		net.WriteString(att)
		net.SendToServer()
	end)

	local CreateMenu
	local function dropArmor(arm)
		RunConsoleCommand("hg_drop_equipment", arm)
	end

	local plyEquipment = plyEquipment or {}
	local armors = plyEquipment or {}
	local drop = true
	local gray = Color(200, 200, 200)
	local blue = Color(200, 200, 255)
	local red = Color(75,25,25)
	local redselected = Color(150,0,0)
	local whitey = Color(255, 255, 255)
	local menuPanel
	local chosen2

	local blurMat = Material("pp/blurscreen")
    local Dynamic = 0
	BlurBackground = BlurBackground or hg.DrawBlur

	local function refreshtbl()
		local tblcpy = {}

		local tbl = lply:GetNetVar("Armor", {})
		local inventory = lply:GetNetVar("Inventory", {})

		inventory["Weapons"] = inventory["Weapons"] or {}

		for i, att in pairs(tbl) do
			if !att then continue end
			table.insert(tblcpy, att)
		end

		if inventory["Weapons"]["hg_flashlight"] then
			tblcpy["hg_flashlight"] = inventory["Weapons"]["hg_flashlight"]
		end

		if inventory["Weapons"]["hg_sling"] then
			tblcpy["hg_sling"] = inventory["Weapons"]["hg_sling"]
		end

		if inventory["Weapons"]["hg_brassknuckles"] then
			tblcpy["hg_brassknuckles"] = inventory["Weapons"]["hg_brassknuckles"]
		end

		local accessories = lply:GetNetVar("Accessories", {})
		if istable(accessories) then
			for _, accessoryID in pairs(accessories) do
				local accessory = hg.Accessories and hg.Accessories[accessoryID]
				if accessory and accessory.model and accessory.placement and accessory.placement != "none" then
					tblcpy["accessory:" .. accessoryID] = accessoryID
				end
			end
		end

		return tblcpy
	end

	hook.Add("OnNetVarSet", "equipmentPanelRefresh", function(index, key, var)
		if not IsValid(hg.armorMenuPanel) or not hg.armorMenuPanel.RefreshTbl then return end
		if (key == "Armor" or key == "Inventory" or key == "Accessories" or key == "zc_equipment") and Entity(index) == lply
			or key == "ZCityArmorCondition" then
			hg.armorMenuPanel:RefreshTbl()
		end
	end)

	local mat = Material("homigrad/vgui/gradient_left.png")
	local equipmentMenuGradient = Material("vgui/gradient-d")
	local equipmentMenuOutline = Color(255, 255, 255, 255)
	local equipmentMenuFill = Color(0, 0, 0, 245)
	local equipmentMenuGradientColor = Color(40, 40, 40, 55)
	local equipmentMenuButtonIdle = Color(20, 20, 20, 235)
	local equipmentMenuButtonHover = Color(34, 34, 34, 235)

	local function PaintEquipmentFrame(self, w, h)
		hg.DrawBlur(self, 2)
		surface.SetDrawColor(equipmentMenuFill)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(equipmentMenuGradientColor)
		surface.SetMaterial(equipmentMenuGradient)
		surface.DrawTexturedRect(0, 0, w, h)
		surface.SetDrawColor(equipmentMenuOutline)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
	end

	local function PaintEquipmentButton(self, w, h)
		surface.SetDrawColor(self:IsHovered() and equipmentMenuButtonHover or equipmentMenuButtonIdle)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(equipmentMenuGradientColor)
		surface.SetMaterial(mat)
		surface.DrawTexturedRect(0, 0, w, h)
		surface.SetDrawColor(equipmentMenuOutline)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
	end

	local function PaintEquipmentClose(self, w, h)
		surface.SetDrawColor(self:IsHovered() and equipmentMenuButtonHover or equipmentMenuButtonIdle)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(equipmentMenuOutline)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
		draw.SimpleText(self:GetText(), "ZCity_Menu_Settings_Small", w * 0.5, h * 0.5, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end

	local function StyleEquipmentScroll(scroll)
		scroll.Paint = PaintEquipmentFrame

		local sbar = scroll:GetVBar()
		sbar:SetHideButtons(true)

		function sbar:Paint(w, h)
			surface.SetDrawColor(18, 18, 18, 220)
			surface.DrawRect(0, 0, w, h)
			surface.SetDrawColor(equipmentMenuOutline)
			surface.DrawOutlinedRect(0, 0, w, h, 1)
		end

		function sbar.btnGrip:Paint(w, h)
			self.lerpcolor = Lerp(FrameTime() * 10, self.lerpcolor or 0.35, self:IsHovered() and 0.65 or 0.35)
			local col = 255 * self.lerpcolor
			surface.SetDrawColor(col, col, col, 255)
			surface.DrawRect(0, 0, w, h)
		end
	end

	local function describeNewArmor(armor)
		local condition = armor:GetNetVar("ZCityArmorCondition", {})
		local shape = armor:GetNetVar("ZCityArmorShape", {})
		local names, listed = {}, {}
		for _, name in pairs(armor.PlatesLinks or {}) do
			if not listed[name] then
				listed[name] = true
				names[#names + 1] = name
			end
		end
		table.sort(names)
		local lines = {string.format("%s | Weight %.1f", armor.PrintName or armor:GetClass(), armor:GetNetVar("ZCityArmorMass", armor.CarryMass or 0))}
		for _, name in ipairs(names) do
			local part = istable(shape[name]) and shape[name] or armor[name]
			if not istable(part) then continue end
			local isPlate = string.find(name, "Plate", 1, true) ~= nil
			local ratio = condition[name] or 1
			local text = string.format("%s %s: %d%%", string.gsub(name, "(%l)(%u)", "%1 %2"), isPlate and "plate" or "fabric", math.Round(ratio * 100))
			if part.DurabilityMax then text = text .. string.format(" (%.0f/%.0f)", ratio * part.DurabilityMax, part.DurabilityMax) end
			text = text .. string.format(" | %s %s", hg.ZCityArmorClasses[part.ProtectionClass or part.Protection] or "?", hg.ZCityArmorMaterials[part.BalisticMaterial] or "")
			if condition[name .. "Fabric"] then text = text .. string.format(" | fabric %d%%", math.Round(condition[name .. "Fabric"] * 100)) end
			lines[#lines + 1] = text
		end
		return table.concat(lines, "\n")
	end

	local function addNewEquipmentButtons(scroll)
		local equipment = lply:GetNetVar("zc_equipment", {})
		for i = 1, #equipment do
			local armor = Entity(equipment[i])
			if not IsValid(armor) then continue end
			local but = vgui.Create("DButton")
			but:SetText(armor.PrintName or armor:GetClass())
			if string.StartWith(armor:GetClass(), "ent_new_armor_") then but:SetTooltip(describeNewArmor(armor)) end
			but:SetFont("ZCity_Tiny")
			but:Dock(TOP)
			but:DockMargin(6, 6, 6, 0)
			but:SetSize(0, ScreenScaleH(24))
			but.Paint = function(self, w, h)
				PaintEquipmentButton(self, w, h)
			end

			if isstring(armor.IconOverride) and #armor.IconOverride > 0 then
				local img = vgui.Create("DImage", but)
				img:SetSize(ScreenScaleH(22), ScreenScaleH(22))
				img:Dock(LEFT)
				img:DockMargin(8, 1, 0, 1)
				img:SetImage(armor.IconOverride)
			end

			but.DoClick = function()
				RunConsoleCommand("hg_drop_new_equipment", i)
			end

			scroll:AddItem(but)
		end
	end

	CreateMenu = function()
		if IsValid(hg.armorMenuPanel) then
			hg.armorMenuPanel:Remove()
			hg.armorMenuPanel = nil
		end
	
		local tblcpy = refreshtbl()

		local frame = vgui.Create( "ZFrame" )
		hg.armorMenuPanel = frame
		frame:SetTitle("")
		frame:SetSize( math.min(ScrW() * 0.38, 560), math.min(ScrH() * 0.58, 520) )
		frame:SetPos( ScrW() * 0.5 - frame:GetWide() * 0.5,ScrH() + 500 )
		frame:MakePopup()
		frame:SetKeyboardInputEnabled(false)
		frame:SetColorBG(equipmentMenuFill)
		frame:SetColorBR(equipmentMenuOutline)
		frame.Paint = PaintEquipmentFrame
		if IsValid(frame.btnClose) then
			frame.btnClose:SetVisible(false)
			frame.btnClose:SetMouseInputEnabled(false)
		end

		local close = frame:Add("DButton")
		close:SetPos(frame:GetWide() - 38, 10)
		close:SetSize(28, 28)
		close:SetText("X")
		close.Paint = PaintEquipmentClose
		close.DoClick = function()
			frame:Close()
		end

		local title = vgui.Create("DLabel", frame)
		title:SetPos(14, 12)
		title:SetTextColor(color_white)
		title:SetText("equipment")
		title:SetFont("ZCity_Menu_Settings_Small")
		title:SizeToContents()

		frame:SetAlpha(0)
	
		frame:MoveTo(frame:GetX(), ScrH() / 2 - frame:GetTall() / 2, 0.5, 0, 0.3, function() end)
		frame:AlphaTo( 255, 0.2, 0.1, nil )

		function frame:First()
		end

		local lbl = vgui.Create("DLabel", frame)
		lbl:SetText( "" )
		lbl:SetFont("ZCity_Tiny")
		lbl:SetSize(0, ScreenScaleH(18))
		lbl:Dock(BOTTOM)
		lbl:DockMargin(10,0,10,10)

		lbl.Paint = function(self, w, h)
			draw.SimpleText("LMB - Drop equipment", "ZCity_Tiny", w * 0.5, h * 0.5, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		end

		local scroll = vgui.Create("DScrollPanel",frame)
		scroll:Dock(FILL)
		scroll:DockMargin(10, 44, 10, 8)
		frame.scroll = scroll
		StyleEquipmentScroll(scroll)

		function frame:RefreshTbl()
			tblcpy = refreshtbl()

			if IsValid(scroll) then
				scroll:Remove()
			end

			scroll = vgui.Create("DScrollPanel", frame)
			scroll:Dock(FILL)
			scroll:DockMargin(10, 44, 10, 8)
			frame.scroll = scroll
			StyleEquipmentScroll(scroll)
			addNewEquipmentButtons(scroll)
			
			for k, v in pairs(tblcpy) do
				if !hg.armorNames[v] and isnumber(k) then continue end
				//if hg.armor[v][k].nodrop then continue end
				local but = vgui.Create("DButton")
				local accessory = isstring(k) and string.StartWith(k, "accessory:") and hg.Accessories and hg.Accessories[v]
				local equipment = accessory and v or (isnumber(k) and v or k)
				local dropID = accessory and k or equipment
				local displayKey = k
				if !accessory and isstring(displayKey) then
					local prefix = string.find(displayKey, "_")
					if prefix then
						displayKey = string.sub(displayKey, prefix + 1)
					end
				end

				local displayName = accessory and (accessory.name or string.NiceName(equipment)) or hg.armorNames[equipment] or string.NiceName(displayKey)
				if not accessory and lply:GetNWFloat("ArmorWear" .. equipment, 0) >= 1 then
					displayName = displayName .. " [Damaged]"
				end
				but:SetText(displayName)
				if accessory then
					but:SetTooltip("Accessory protection: light ballistic and melee contact absorption where the model is hit; material and wear affect it.")
				else
					local placement = hg.GetArmorPlacement(equipment)
					if placement then
						local bullet, melee, stab = hg.GetArmorProtection(lply, placement, equipment)
						local state = lply:GetNetVar("ArmorStates", {})[equipment] or {}
						local info = string.format("Base ballistic %.1f | Blunt %.1f | Stab %.1f\nWeight %.1f | Quality %.0f%% | Wear %.0f%%", bullet, melee, stab, hg.GetArmorMass(lply, placement, equipment), (state.quality or 1) * 100, lply:GetNWFloat("ArmorWear" .. equipment, 0) * 100)
						if placement == "torso" then
							info = info .. string.format("\nPlates: %s, level %s %s", state.plateSides or "none", state.plateLevel or "-", state.plateMaterial or "")
							if state.plateSides and state.plateSides ~= "none" then
								local level = hg.ArmorPlateLevels[state.plateLevel] or 10
								local material = hg.ArmorPlateMaterials[state.plateMaterial] or hg.ArmorPlateMaterials.ceramic
								local profile = hg.ArmorProtectionLevels[state.plateLevel] or {}
								local condition = hg.GetArmorPlateCondition(lply, equipment)
								info = info .. string.format("\nAverage covered area: bullet %.2f | Blunt %.1f | Slash/stab %.1f", bullet * (material.ballisticBaseMul or 1) + level * material.protection * 0.4 * condition * (profile.ballistic or 1), melee + level * (material.melee or 1) * 0.2 * condition * (profile.melee or 1), stab + level * (material.stab or 1) * 0.35 * condition * (profile.stab or 1))
								local maximum = hg.GetArmorPlateMaxHealth(lply, equipment)
								for _, side in ipairs(hg.GetArmorPlateSides(lply, equipment)) do
									local health = (state.plateHealthBySide or {})[side] or state.plateHealth or maximum
									info = info .. string.format("\n%s plate: %.1f / %.1f health, %.2f kg", side, health, maximum, hg.GetArmorPlateMass(lply, equipment))
								end
							end
						end
						but:SetTooltip(info)
					end
				end
				but:SetFont("ZCity_Tiny")
				but:Dock( TOP )
				but:DockMargin( 6, 6, 6, 0 )
				but:SetSize(0, ScreenScaleH(24))

				but.Paint = function(self, w, h)
					PaintEquipmentButton(self, w, h)
				end
	
				local img = vgui.Create("DImage", but)
				img:SetSize(ScreenScaleH(22), ScreenScaleH(22))
				img:Dock(LEFT)
				img:DockMargin( 8, 1, 0, 1 )
				if hg.armorIcons[equipment] then img:SetImage( hg.armorIcons[equipment] ) end
	
				but.DoClick = function()
					dropArmor(dropID)
				end
	
				scroll:AddItem(but)
			end
		end

		frame:RefreshTbl()
	end

	concommand.Add("hg_get_equipment", function(ply, cmd, args)
		if ply == LocalPlayer() then
			CreateMenu()
		end
	end)

	hook.Add("radialOptions", "9NVG", function()
		local ply = LocalPlayer()
		local organism = ply.organism or {}
		local armors = ply.armors
		if !armors or !armors["face"] or !hg.armor.face[armors["face"]].NVGRender then return end
		if ply:Alive() and not organism.otrub then
			local tbl = {function(mouseClick)
				RunConsoleCommand("hg_enable_nvg")
			end, ply:GetNWBool("NVG_Enabled", false) and "Disable NVG" or "Enable NVG"}
			hg.radialOptions[#hg.radialOptions + 1] = tbl
		end
	end)

	hook.Add("radialOptions", "ArmorVisorToggle", function()
		local ply = LocalPlayer()
		local organism = ply.organism or {}
		local armor = ply.armors and ply.armors.visor
		local armorData = armor and hg.armor.visor and hg.armor.visor[armor]
		if not armorData or not armorData.toggleableVisor or not ply:Alive() or organism.otrub then return end

		local lowered = hg.IsVisorLowered(ply, armor, armorData)
		hg.radialOptions[#hg.radialOptions + 1] = {
			function()
				net.Start("hg_toggle_visor")
				net.SendToServer()
			end,
			lowered and "Raise Visor" or "Lower Visor"
		}
	end)
end

if SERVER then
	concommand.Add("hg_enable_nvg", function( ply, cmd, args )
		if ply.NVG_CD and ply.NVG_CD > CurTime() then return end
		local armors = ply.armors
		if !armors or !armors["face"] or !hg.armor.face[armors["face"]].NVGRender then return end

		ply.NVG_CD = CurTime() + 1
		hg.RunZManipAnim( ply, "visordown", ply:GetNWBool("NVG_Enabled", false), ply:GetNWBool("NVG_Enabled", false) and 1 or 1.5 )
		timer.Simple(0.5,function()
			if not IsValid(ply) then return end
			ply:SetNWBool("NVG_Enabled", !ply:GetNWBool("NVG_Enabled", false))
		end)
	end)

	hook.Add("PlayerDeath","NVG_DisableAfterDeath",function(ply)
		if ply:GetNWBool("NVG_Enabled", false) then
			ply:SetNWBool("NVG_Enabled", false)
		end
	end)
end
