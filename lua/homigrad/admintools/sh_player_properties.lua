local function check(self, ent, ply)
	if not IsValid(ply) or not ply:ZCTools_GetAccess() then return false end
	if ( !IsValid( ent ) ) then return false end
	if ( ent:IsPlayer() ) then return true end
    local pEnt = hg.RagdollOwner( ent )
    if ( ent:IsRagdoll() ) and pEnt and pEnt:IsPlayer() and pEnt:Alive() then return true end
end

local function getOrganismTarget(ent)
	if not IsValid(ent) then return end

	ent = hg.RagdollOwner(ent) or hg.GetCurrentCharacter(ent) or ent
	if not IsValid(ent) then return end

	return ent, istable(ent.organism) and ent.organism or nil
end

local function sendOrganismToPlayer(org)
	if not istable(org) or not hg.send_organism or not IsValid(org.owner) then return end

	local owner = org.owner
	if not owner:IsPlayer() then
		owner = hg.RagdollOwner(owner) or owner:GetNWEntity("ply")
	end

	if IsValid(owner) and owner:IsPlayer() then
		hg.send_organism(org, owner)
	end
end
properties.Add( "notify", {
	MenuLabel = "Notify", -- Name to display on the context menu
	Order = 1, -- The order to display this property relative to other properties
	MenuIcon = "icon16/note_add.png", -- The icon to display next to the property

	Filter = check,
	Action = function( self, ent ) -- The action to perform upon using the property ( Clientside )
        Derma_StringRequest(
            "Notify ".. ent:GetPlayerName(), 
            "Write a message",
            "",
            function(text) 
                self:MsgStart()
                    net.WriteEntity( ent )
                    net.WriteString( text )
                self:MsgEnd()
            end
        )

	end,
	Receive = function( self, length, ply ) -- The action to perform upon using the property ( Serverside )
		local ent = net.ReadEntity()
        local text = net.ReadString()

		--if ( !properties.CanBeTargeted( ent, ply ) ) then return end
		if ( !self:Filter( ent, ply ) ) then return end
        ent = hg.RagdollOwner( ent ) or ent

		ent:Notify( text, 0, "admin_notify" )
		print(tostring(ply:Nick() or ply) .." has notfied ".. tostring(ent:Nick() or ent) .." with the following message; "..text)
	end 
} )

properties.Add( "givegun", {
	MenuLabel = "Give", -- Name to display on the context menu
	Order = 2, -- The order to display this property relative to other properties
	MenuIcon = "icon16/gun.png", -- The icon to display next to the property

	Filter = check,
	Action = function( self, ent ) -- The action to perform upon using the property ( Clientside )
        Derma_StringRequest(
            "Give ".. ent:GetPlayerName(), 
            "Write a entity class name",
            "",
            function(text) 
                self:MsgStart()
                    net.WriteEntity( ent )
                    net.WriteString( text )
                self:MsgEnd()
            end
        )

	end,
	Receive = function( self, length, ply ) -- The action to perform upon using the property ( Serverside )
		local ent = net.ReadEntity()
        local text = net.ReadString()
		--if ( !properties.CanBeTargeted( ent, ply ) ) then return end
		if ( !self:Filter( ent, ply ) ) then return end
        ent = hg.RagdollOwner( ent ) or ent

		local spawned = ent:Give( text )
        if not IsValid(spawned) then return end
        spawned:Use(ent)
		print(tostring(ply:Nick() or ply) .." has given ".. tostring(ent:Nick() or ent) .." a SWEP; "..text)
	end 
} )

properties.Add( "strip", {
	MenuLabel = "Strip", -- Name to display on the context menu
	Order = 3, -- The order to display this property relative to other properties
	MenuIcon = "icon16/basket_delete.png", -- The icon to display next to the property

	Filter = check,
	Action = function( self, ent ) -- The action to perform upon using the property ( Clientside )
        Derma_Query(
            "The player will be stripped down to only their fists.",
            "Are you sure?",
            "Yes",
            function()
                self:MsgStart()
                    net.WriteEntity( ent )
                self:MsgEnd()
            end,
        	"No"
        )

	end,
	Receive = function( self, length, ply ) -- The action to perform upon using the property ( Serverside )
		local ent = net.ReadEntity()

		--if ( !properties.CanBeTargeted( ent, ply ) ) then return end
		if ( !self:Filter( ent, ply ) ) then return end
        ent = hg.RagdollOwner( ent ) or ent
		ent:StripWeapons( )
        ent:Give("weapon_hands_sh")
		print(tostring(ply:Nick() or ply) .." has stripped ".. tostring(ent:Nick() or ent) .." of their weapons.")
	end 
} )

properties.Add( "fullstrip", {
	MenuLabel = "Full Strip", -- Name to display on the context menu
	Order = 4, -- The order to display this property relative to other properties
	MenuIcon = "icon16/lorry_delete.png", -- The icon to display next to the property

	Filter = check,
	Action = function( self, ent ) -- The action to perform upon using the property ( Clientside )
        Derma_Query(
            "All weapons, including fists, will be stripped.",
            "Are you sure?",
            "Yes",
            function()
                self:MsgStart()
                    net.WriteEntity( ent )
                self:MsgEnd()
            end,
        	"No"
        )

	end,
	Receive = function( self, length, ply ) -- The action to perform upon using the property ( Serverside )
		local ent = net.ReadEntity()

		--if ( !properties.CanBeTargeted( ent, ply ) ) then return end
		if ( !self:Filter( ent, ply ) ) then return end
        ent = hg.RagdollOwner( ent ) or ent

		ent:StripWeapons( )
		print(tostring(ply:Nick() or ply) .." has full stripped ".. tostring(ent:Nick() or ent) .." of their weapons and fist.")
	end 
} )

properties.Add( "reset_org", {
	MenuLabel = "Reset organism", -- Name to display on the context menu
	Order = 5, -- The order to display this property relative to other properties
	MenuIcon = "icon16/heart_add.png", -- The icon to display next to the property

	Filter = check,
	Action = function( self, ent ) -- The action to perform upon using the property ( Clientside )
        Derma_Query(
            "Organism will be new like a respawn",
            "Are you sure?",
            "Yes",
            function()
                self:MsgStart()
                    net.WriteEntity( ent )
                self:MsgEnd()
            end,
        	"No"
        )

	end,
	Receive = function( self, length, ply ) -- The action to perform upon using the property ( Serverside )
		local ent = net.ReadEntity()

		--if ( !properties.CanBeTargeted( ent, ply ) ) then return end
		if ( !self:Filter( ent, ply ) ) then return end
		ent = hg.RagdollOwner( ent ) or ent
		if not istable(ent.organism) then return end

		hg.organism.Clear(ent.organism)
		sendOrganismToPlayer(ent.organism)
		print(tostring(ply:Nick() or ply) .." reset the health of ".. tostring(ent:Nick() or ent))
	end 
} )

local function limbFields()
	local out = {}
	for _, limb in ipairs({"lleg", "rleg", "larm", "rarm"}) do
		for _, suffix in ipairs({"", "_up", "_down", "dislocation", "_up_disl", "_down_disl", "amputated", "upamputated"}) do
			out[#out + 1] = limb .. suffix
		end
	end
	out[#out + 1] = "lhandamputated"
	out[#out + 1] = "rhandamputated"
	return out
end

local bonesAndLimbs = limbFields()
for _, field in ipairs({"chest", "pelvis", "jaw", "jawdislocation", "teethLost", "legstrength", "armstrength"}) do bonesAndLimbs[#bonesAndLimbs + 1] = field end

local organismEditorTabs = {
	{name = "Vitals", icon = "icon16/heart.png", fields = {
		"alive", "otrub", "consciousness", "incapacitated", "health", "temperature", "uncon_timer", "canmove", "canmovehead",
		"paralyzed", "cervicalParalysis", "superfighter", "vitalHealthCeiling", "immobilization", "handcuffed",
	}},
	{name = "Cardiovascular", icon = "icon16/heart_add.png", fields = {
		"heart", "heartbeat", "pulse", "pulseDeficit", "heartstop", "fibrillation", "arrhythmia", "arrhythmiaComplication", "palpitations",
		"heartStrain", "cardiacTamponade", "cardiacStressExposure", "hypotensionExposure", "bloodPressure", "systolic", "diastolic",
		"cardiacOutput", "strokeVolume", "myocardialOxygen", "perfusion", "peripheralperfusion", "cerebralPerfusion",
		"hypertension", "hypotension", "ischemia", "clotBurden", "pulmonaryEmbolism", "streptokinase",
	}},
	{name = "Blood & Wounds", icon = "icon16/drink_empty.png", fields = {
		"blood", "bleed", "bleedingmul", "coagulation_multiplier", "blood_regeneration_multiplier", "internalBleed",
		"internalBleedComplication", "internalBleedHeal", "arteria", "aorta", "rarmartery", "larmartery", "rlegartery", "llegartery",
		"bulletwounds", "slashwounds", "explosionwounds", "bruises", "burns", "hemotransfusionshock",
	}},
	{name = "Respiratory", icon = "icon16/weather_clouds.png", fields = {
		"o2.current", "o2.range", "o2.regen", "o2.curregen", "co2", "paco2", "etco2", "CO", "lactaid", "respiratoryRate",
		"respiratoryArrest", "bradyapnea", "drugRespiratoryDepression", "exertionO2Debt", "circulatoryO2Reserve", "lungsfunction",
		"lungsL.1", "lungsR.1", "trachea", "pneumothorax", "hemothorax", "hemothoraxL", "hemothoraxR", "lungWater", "pneumonia",
		"needle", "holdingbreath", "hypoxiaTime",
	}},
	{name = "Brain & Nerves", icon = "icon16/lightning.png", fields = {
		"brain", "brainFrontal", "brainParietal", "brainTemporal", "brainOccipital", "brainHemorrhage", "brainBleedRate",
		"brainSwelling", "intracranialPressure", "brainoxygen", "concussion", "concussion_tinnitus", "disorientation", "seizure",
		"seizureActive", "skull", "eyeL", "eyeR", "noHead", "spine1", "spine2", "spine3", "spinalBradypnea", "spinalBradycardia",
	}},
	{name = "Bones & Limbs", icon = "icon16/user.png", fields = bonesAndLimbs},
	{name = "Organs & Immune", icon = "icon16/bug.png", fields = {
		"liver", "flank", "gut", "infection", "wbc", "antibiotics", "sepsisSource", "septicShock", "bloodph", "bicarb",
		"hepaticFailure", "hepaticToxin", "citrate", "myoglobin", "thiamine", "tranexamic_acid", "medical_infection",
	}},
	{name = "Pain & Drugs", icon = "icon16/pill.png", fields = {
		"pain", "painadd", "avgpain", "shock", "analgesia", "analgesiaAdd", "painkiller", "naloxone", "adrenaline", "adrenalineAdd",
		"noradrenaline", "tranquilizer", "zerlkers", "zerlkersOverdose", "berserk", "assimilated",
	}},
	{name = "Mind", icon = "icon16/emoticon_unhappy.png", fields = {
		"fear", "fearadd", "panicattack", "panicattackadd", "panicattackActive", "goodmood", "depression", "anger", "chronicStrain",
		"hopelessness", "desolation", "resignation", "cotard",
	}},
	{name = "Body", icon = "icon16/user_gray.png", fields = {
		"stamina.current", "stamina.max", "stamina.range", "stamina.regen", "stamina.sub", "stamina.subadd", "satiety", "hydration", "thirst",
		"regeneratehp", "bodyoxygen",
		"nausea", "wantToVomit", "weight", "maxweight", "meleespeed",
	}},
	{name = "Simple Health", icon = "icon16/heart_delete.png", simple = true, fields = {
		"simple.health", "simple.brute", "simple.burn", "simple.toxin", "simple.oxy", "simple.crit", "simple.contamination",
		"simple.heartEfficiency", "simple.heartRate", "simple.rhythm", "simple.consciousnessCap", "simple.oxyGain",
		"simple.oxyGainBonus", "simple.lungOxyRate", "simple.toxinRegenMul", "simple.airwayBlocked", "simple.gasping",
		"simple.flatline", "simple.fibrillating", "simple.thiamineActive", "simple.critImmune",
	}},
}

local organismEditorFieldSet = {}
for _, tab in ipairs(organismEditorTabs) do
	for _, field in ipairs(tab.fields) do organismEditorFieldSet[field] = true end
end

local organismEditorUnitFields = {
	adrenaline = true, analgesia = true, anger = true, arrhythmia = true, assimilated = true, brain = true, brainFrontal = true,
	brainHemorrhage = true, brainOccipital = true, brainParietal = true, brainTemporal = true, brainSwelling = true, chest = true,
	consciousness = true, disorientation = true, eyeL = true, eyeR = true, fear = true, flank = true, gut = true, heart = true,
	hemothorax = true, jaw = true, larm = true, lleg = true, liver = true, myocardialOxygen = true, rarm = true, rleg = true,
	pelvis = true, perfusion = true, peripheralperfusion = true, pneumothorax = true, skull = true, spine1 = true, spine2 = true,
	spine3 = true, trachea = true, infection = true, pneumonia = true, lungWater = true, hepaticFailure = true, hepaticToxin = true,
	goodmood = true, depression = true, panicattack = true, hopelessness = true, desolation = true, resignation = true,
	chronicStrain = true, cotard = true, septicShock = true, ["lungsL.1"] = true, ["lungsR.1"] = true,
	["simple.heartEfficiency"] = true, ["simple.consciousnessCap"] = true,
}

local organismEditorBounds = {
	blood = {0, 6000}, temperature = {20, 45}, heartbeat = {0, 300}, pulse = {0, 300}, systolic = {0, 300}, diastolic = {0, 300},
	bloodPressure = {0, 200}, bloodph = {6.6, 7.9}, bicarb = {4, 45}, paco2 = {10, 150}, etco2 = {0, 150}, wbc = {0.2, 22},
	lactaid = {0, 20}, hemotransfusionshock = {0, 2}, sepsisSource = {0, 1}, respiratoryRate = {0, 60},
	["simple.brute"] = {0, 400}, ["simple.burn"] = {0, 400}, ["simple.toxin"] = {0, 400}, ["simple.oxy"] = {0, 400},
}

local function getOrganismEditorValue(org, field)
	if not istable(org) then return end
	if field == "stamina.current" then return org.stamina and org.stamina[1], org.stamina, 1 end
	if field == "o2.current" then return org.o2 and org.o2[1], org.o2, 1 end
	local group, key = string.match(field, "^([%a%d_]+)%.([%a%d_]+)$")
	if group then
		local container = org[group]
		if not istable(container) then return end
		key = tonumber(key) or key
		return container[key], container, key
	end
	return org[field], org, field
end

local function getOrganismEditorBounds(org, field)
	if organismEditorUnitFields[field] then return 0, 1 end
	local bounds = organismEditorBounds[field]
	if bounds then return bounds[1], bounds[2] end
	if field == "health" or field == "simple.health" then return 0, IsValid(org.owner) and org.owner:GetMaxHealth() or 100 end
	if field == "o2.current" then return 0, (org.o2 and org.o2.range) or 30 end
	if field == "stamina.current" then return 0, (org.stamina and (org.stamina.max or org.stamina.range)) or 180 end
	if field == "stamina.max" or field == "stamina.range" then return 0, 1000 end
	return 0, 1000000
end

local function formatOrganismEditorValue(value)
	if isnumber(value) then return (string.gsub(string.format("%.3f", value), "%.?0+$", "")) end
	if value == nil then return "-" end
	return tostring(value)
end

properties.Add("change_organism_value", {
	MenuLabel = "Change organism value",
	Order = 5.5,
	MenuIcon = "icon16/heart_edit.png",
	Filter = check,
	Action = function(self, ent)
		if not CLIENT then return end
		local _, clientOrg = getOrganismTarget(ent)
		local frame = vgui.Create("DFrame")
		frame:SetSize(680, 560)
		frame:Center()
		frame:SetTitle("Change organism value: " .. ent:GetPlayerName())
		frame:MakePopup()

		local search = vgui.Create("DTextEntry", frame)
		search:Dock(TOP)
		search:SetTall(26)
		search:SetPlaceholderText("Search all organism values")

		local selected
		local value = vgui.Create("DTextEntry", frame)
		value:Dock(BOTTOM)
		value:SetTall(28)
		value:SetText("0")

		local controls = vgui.Create("DPanel", frame)
		controls:Dock(BOTTOM)
		controls:SetTall(32)
		controls.Paint = nil
		local function send(mode, numberValue, boolValue)
			local field = string.Trim(search:GetValue())
			if organismEditorFieldSet[field] then selected = field else field = selected end
			if not field or field == "" then return end
			self:MsgStart()
				net.WriteEntity(ent)
				net.WriteString(field)
				net.WriteBool(mode == "bool")
				if mode == "bool" then net.WriteBool(boolValue) else net.WriteFloat(numberValue) end
			self:MsgEnd()
		end
		local function addButton(label, x, width, callback)
			local button = vgui.Create("DButton", controls)
			button:SetPos(x, 4)
			button:SetSize(width, 24)
			button:SetText(label)
			button.DoClick = callback
		end
		for index, preset in ipairs({0, 0.25, 0.5, 0.75, 1}) do
			addButton(tostring(preset), (index - 1) * 58, 54, function() value:SetText(tostring(preset)) end)
		end
		addButton("Minimum", 292, 76, function() value:SetText("0") end)
		addButton("Maximum", 372, 76, function() value:SetText("1000000") end)
		addButton("True", 452, 54, function() send("bool", nil, true) end)
		addButton("False", 510, 54, function() send("bool", nil, false) end)
		addButton("Set", 568, 100, function()
			local amount = tonumber(value:GetValue())
			if amount then send("number", amount) end
		end)

		local sheet = vgui.Create("DPropertySheet", frame)
		sheet:Dock(FILL)
		local lists = {}
		for _, tab in ipairs(organismEditorTabs) do
			if tab.simple and not (clientOrg and clientOrg.simpleMode) then continue end
			local list = vgui.Create("DListView", sheet)
			list:SetMultiSelect(false)
			list:AddColumn("Organism value")
			list:AddColumn("Current"):SetFixedWidth(110)
			list.OnRowSelected = function(_, _, line)
				selected = line:GetColumnText(1)
				search:SetText(selected)
				local current = line:GetColumnText(2)
				value:SetText(tonumber(current) and current or "0")
			end
			lists[#lists + 1] = {list = list, fields = tab.fields}
			sheet:AddSheet(tab.name, list, tab.icon)
		end

		local function populate(filter)
			filter = string.lower(filter or "")
			for _, entry in ipairs(lists) do
				entry.list:Clear()
				for _, field in ipairs(entry.fields) do
					if filter == "" or string.find(string.lower(field), filter, 1, true) then
						entry.list:AddLine(field, formatOrganismEditorValue((getOrganismEditorValue(clientOrg, field))))
					end
				end
			end
		end
		local nextRefresh = 0
		frame.Think = function()
			if CurTime() < nextRefresh then return end
			nextRefresh = CurTime() + 0.5
			_, clientOrg = getOrganismTarget(ent)
			for _, entry in ipairs(lists) do
				for _, line in ipairs(entry.list:GetLines()) do
					line:SetColumnText(2, formatOrganismEditorValue((getOrganismEditorValue(clientOrg, line:GetColumnText(1)))))
				end
			end
		end
		search.OnValueChange = function(_, text) populate(text) end
		search.OnEnter = function(input)
			if organismEditorFieldSet[input:GetValue()] then selected = input:GetValue() end
		end
		populate()
	end,
	Receive = function(self, length, ply)
		local ent = net.ReadEntity()
		local field = net.ReadString()
		local isBoolean = net.ReadBool()
		local boolValue, numberValue
		if isBoolean then boolValue = net.ReadBool() else numberValue = net.ReadFloat() end
		if not self:Filter(ent, ply) or not organismEditorFieldSet[field] then return end
		ent = hg.RagdollOwner(ent) or ent
		if not IsValid(ent) or not ent.organism then return end
		local current, container, key = getOrganismEditorValue(ent.organism, field)
		if not container then return end
		if isBoolean then
			if current ~= nil and not isbool(current) then return end
			container[key] = boolValue
		else
			if (current ~= nil and not isnumber(current)) or not isnumber(numberValue) then return end
			local minimum, maximum = getOrganismEditorBounds(ent.organism, field)
			container[key] = math.Clamp(numberValue, minimum, maximum)
		end
		ent.fullsend = true
		if hg.send_organism then hg.send_organism(ent.organism, ent, true, true) end
	end
})

properties.Add( "freeze", {
	MenuLabel = "Freeze", -- Name to display on the context menu
	Order = 6, -- The order to display this property relative to other properties
	MenuIcon = "icon16/control_pause_blue.png", -- The icon to display next to the property

	Filter = function( self, ent, ply )
        if not ply:ZCTools_GetAccess() then return false end 
	    if ( !IsValid( ent ) ) then return false end
        local pEnt = hg.RagdollOwner( ent ) or ent
        self.MenuLabel = pEnt:IsPlayer() and pEnt:IsFrozen() and "Unfreeze" or "Freeze"
        self.MenuIcon = pEnt:IsPlayer() and pEnt:IsFrozen() and "icon16/control_pause.png" or "icon16/control_pause_blue.png"
	    if ( ent:IsPlayer() ) then return true end
        if ( ent:IsRagdoll() ) and pEnt and pEnt:IsPlayer() and pEnt:Alive() then return true end
    end,
	Action = function( self, ent ) -- The action to perform upon using the property ( Clientside )
        self:MsgStart()
            net.WriteEntity( ent )
        self:MsgEnd()
	end,
	Receive = function( self, length, ply ) -- The action to perform upon using the property ( Serverside )
		local ent = net.ReadEntity()

		--if ( !properties.CanBeTargeted( ent, ply ) ) then return end
		if ( !self:Filter( ent, ply ) ) then return end
        ent = hg.RagdollOwner( ent ) or ent
        
		ent:Freeze(not ent:IsFrozen())
		print(tostring(ply:Nick() or ply) .. (not ent:IsFrozen() and " has frozen " or " has unfrozen ").. tostring(ent:Nick() or ent))
	end 
} )

properties.Add( "snatch", {
	MenuLabel = "Snatch", -- Name to display on the context menu
	Order = 7, -- The order to display this property relative to other properties
	MenuIcon = "icon16/cross.png", -- The icon to display next to the property

	Filter = function(self, ent, ply)
        if !CurrentRound then return false end
        
        return check(self, ent, ply)
    end,
	Action = function( self, ent ) -- The action to perform upon using the property ( Clientside )
        Derma_Query(
            "If no players are around, he will simply disappear.",
            "Are you sure?",
            "Yes",
            function()
                self:MsgStart()
                    net.WriteEntity( ent )
                self:MsgEnd()
            end,
        	"No"
        )

	end,
	Receive = function( self, length, ply ) -- The action to perform upon using the property ( Serverside )
		local ent = net.ReadEntity()

		--if ( !properties.CanBeTargeted( ent, ply ) ) then return end
		if ( !self:Filter( ent, ply ) ) then return end
        ent = hg.RagdollOwner( ent ) or ent

		local bot = ents.Create("bot_fear")
        bot.Victim = ent
        bot:Spawn()
		print(tostring(ply:Nick() or ply) .." has snatched ".. tostring(ent:Nick() or ent))
	end 
} )

properties.Add( "ragdollize", {
	MenuLabel = "Stun/Get up", -- Name to display on the context menu
	Order = 8, -- The order to display this property relative to other properties
	MenuIcon = "icon16/anchor.png", -- The icon to display next to the property

	Filter = check,
	Action = function( self, ent ) -- The action to perform upon using the property ( Clientside )
		self:MsgStart()
			net.WriteEntity( ent )
		self:MsgEnd()
	end,
	Receive = function( self, length, ply ) -- The action to perform upon using the property ( Serverside )
		local ent = net.ReadEntity()

		if not self:Filter(ent, ply) then return end
        ent = hg.RagdollOwner(ent) or ent

		if not IsValid(ent.FakeRagdoll) then
			print(tostring(ply:Nick() or ply) .." has stunned ".. tostring(ent:Nick() or ent))
			hg.LightStunPlayer(ent, 5)
		else
			print(tostring(ply:Nick() or ply) .." has unstunned ".. tostring(ent:Nick() or ent))
			hg.FakeUp(ent)
		end
	end 
} )

properties.Add( "vomit", {
	MenuLabel = "Make vomit", -- Name to display on the context menu
	Order = 9, -- The order to display this property relative to other properties
	MenuIcon = "pluv/pluv51.png", -- The icon to display next to the property

	Filter = check,
	Action = function( self, ent ) -- The action to perform upon using the property ( Clientside )
		self:MsgStart()
			net.WriteEntity( ent )
		self:MsgEnd()
	end,
	Receive = function( self, length, ply ) -- The action to perform upon using the property ( Serverside )
		local ent = net.ReadEntity()

		if not self:Filter(ent, ply) then return end
        ent = hg.RagdollOwner(ent) or ent
		if not istable(ent.organism) or not hg.organism or not hg.organism.Vomit then return end

		hg.organism.Vomit(ent)
		print(tostring(ply:Nick() or ply) .." forced ".. tostring(ent:Nick() or ent) .." to vomit.")
	end 
} )

properties.Add( "lobotomize", {
	MenuLabel = "Lobotomize", -- Name to display on the context menu
	Order = 10, -- The order to display this property relative to other properties
	MenuIcon = "pluv/pluv51.png", -- The icon to display next to the property

	Filter = check,
	Action = function( self, ent ) -- The action to perform upon using the property ( Clientside )
		self:MsgStart()
			net.WriteEntity( ent )
		self:MsgEnd()
	end,
	Receive = function( self, length, ply ) -- The action to perform upon using the property ( Serverside )
		local ent = net.ReadEntity()
        
		if not self:Filter(ent, ply) then return end
        ent = hg.RagdollOwner(ent) or ent
		if not istable(ent.organism) then return end

		ent.organism.brain = math.min((ent.organism.brain or 0) + 0.05, 1)
		sendOrganismToPlayer(ent.organism)
        ply:ChatPrint("Lobotomized brain to "..math.Round(ent.organism.brain * 100).."%")
        print(tostring(ply:Nick() or ply) .." has lobotomized ".. tostring(ent:Nick() or ent))

        if ent.organism.brain >= hg.organism.BRAIN_COMA - 0.05 and ent.organism.brain < hg.organism.BRAIN_COMA then
            ply:ChatPrint("Consciousness loss on the next lobotomization!")
        end
    end 
} )

properties.Add("killsilent", {
	MenuLabel = "Kill (Silent)",
	Order = 11,
	MenuIcon = "icon16/cross.png",

	Filter = check,
	Action = function( self, ent )
		self:MsgStart()
			net.WriteEntity( ent )
		self:MsgEnd()
	end,
	Receive = function( self, length, ply )
		local ent = net.ReadEntity()

		if ( !self:Filter( ent, ply ) ) then return end
        ent = hg.RagdollOwner( ent ) or ent
		print(tostring(ply:Nick() or ply) .." has silently killed ".. tostring(ent:Nick() or ent))
		ent:Kill()
	end 
})

properties.Add("removeply", {
	MenuLabel = "Remove",
	Order = 12,
	MenuIcon = "icon16/cross.png",

	Filter = check,
	Action = function( self, ent )
		self:MsgStart()
			net.WriteEntity( ent )
		self:MsgEnd()
	end,
	Receive = function( self, length, ply )
		local ent = net.ReadEntity()

		if ( !self:Filter( ent, ply ) ) then return end
        ent = hg.RagdollOwner( ent ) or ent
		print(tostring(ply:Nick() or ply) .." has removed ".. tostring(ent:Nick() or ent))
		ent:KillSilent()
		ent:Remove()
	end 
})

properties.Add( "setplayerclass", {
	MenuLabel = "Set player class", -- Name to display on the context menu
	Order = 15, -- The order to display this property relative to other properties
	MenuIcon = "vgui/entities/npc_nukude_proto_h", -- The icon to display next to the property

	Filter = check,
	Action = function( self, ent ) -- The action to perform upon using the property ( Clientside )
		self:MsgStart()
			net.WriteEntity( ent )
		self:MsgEnd()
	end,
	PlayerClass = function( self, ent, name )
		self:MsgStart()
			net.WriteEntity( ent )
			net.WriteString( name )
		self:MsgEnd()
	end,
	Receive = function( self, length, ply )
		local ent = net.ReadEntity()
		if not self:Filter(ent, ply) then return end -- this line was not here before
		local class = net.ReadString( )

		ent = hg.RagdollOwner(ent) or hg.GetCurrentCharacter(ent) or ent
		if IsValid(ent) and ent:IsPlayer() and player.classList[class] then
			ent:SetPlayerClass(class)
		end
	end,
	MenuOpen = function( self, option, ent, tr )
		local submenu = option:AddSubMenu()

		for name, tbl in pairs(player.classList) do
			local opt = submenu:AddOption(name)
			opt:SetRadio(true)
			opt:SetChecked(ent.PlayerClassName == name)
			opt:SetIsCheckable(true)
			opt.OnChecked = function(s, checked)
				self:PlayerClass(ent, name)
			end	
		end
	end
} )

local function hiddenBodyDamageCheck(self, ent, ply)
	if CLIENT then return false end
	return check(self, ent, ply)
end

local function withBodyDamageRagdoll(ent, callback)
	local owner = ent:IsPlayer() and ent or hg.RagdollOwner(ent)
	if not IsValid(owner) or not owner:IsPlayer() or not owner:Alive() then return end

	local function apply(attempt)
		if not IsValid(owner) or not owner:Alive() or not owner.organism then return end

		local character = owner.FakeRagdoll
		if IsValid(character) then
			callback(owner, character, owner.organism)
			return
		end

		local moveType = owner:GetMoveType()
		local godFakeBypass = owner._godFakeBypass
		if moveType == MOVETYPE_NONE then owner:SetMoveType(MOVETYPE_WALK) end
		owner._godFakeBypass = true
		hg.Fake(owner, nil, true, true)
		owner._godFakeBypass = godFakeBypass
		if IsValid(owner) and moveType == MOVETYPE_NONE then owner:SetMoveType(moveType) end

		if attempt < 10 then timer.Simple(0.05, function() apply(attempt + 1) end) end
	end

	apply(0)
end

local function addLimbSubmenu(parent, ent, breakProperty, amputateProperty, includeBreaks, includeAmputations)
	local handsOption = parent:AddOption("Hands")
	local hands = handsOption:AddSubMenu()
	if includeBreaks then
		hands:AddOption("Break Left Forearm", function() breakProperty:BreakLimb(ent, 1) end)
		hands:AddOption("Break Right Forearm", function() breakProperty:BreakLimb(ent, 2) end)
		hands:AddOption("Break Left Upper Arm", function() breakProperty:BreakLimb(ent, 8) end)
		hands:AddOption("Break Right Upper Arm", function() breakProperty:BreakLimb(ent, 9) end)
	end
	if includeBreaks and includeAmputations then hands:AddSpacer() end
	if includeAmputations then
		hands:AddOption("Amputate Left Hand", function() amputateProperty:AmputateLimb(ent, 5) end)
		hands:AddOption("Amputate Right Hand", function() amputateProperty:AmputateLimb(ent, 6) end)
		hands:AddOption("Amputate Left Forearm", function() amputateProperty:AmputateLimb(ent, 1) end)
		hands:AddOption("Amputate Right Forearm", function() amputateProperty:AmputateLimb(ent, 2) end)
		hands:AddOption("Amputate Left Upper Arm", function() amputateProperty:AmputateLimb(ent, 7) end)
		hands:AddOption("Amputate Right Upper Arm", function() amputateProperty:AmputateLimb(ent, 8) end)
	end

	local legsOption = parent:AddOption("Legs")
	local legs = legsOption:AddSubMenu()
	if includeBreaks then
		legs:AddOption("Break Left Lower Leg", function() breakProperty:BreakLimb(ent, 3) end)
		legs:AddOption("Break Right Lower Leg", function() breakProperty:BreakLimb(ent, 4) end)
		legs:AddOption("Break Left Upper Leg", function() breakProperty:BreakLimb(ent, 10) end)
		legs:AddOption("Break Right Upper Leg", function() breakProperty:BreakLimb(ent, 11) end)
	end
	if includeBreaks and includeAmputations then legs:AddSpacer() end
	if includeAmputations then
		legs:AddOption("Amputate Left Lower Leg", function() amputateProperty:AmputateLimb(ent, 3) end)
		legs:AddOption("Amputate Right Lower Leg", function() amputateProperty:AmputateLimb(ent, 4) end)
		legs:AddOption("Amputate Left Upper Leg", function() amputateProperty:AmputateLimb(ent, 9) end)
		legs:AddOption("Amputate Right Upper Leg", function() amputateProperty:AmputateLimb(ent, 10) end)
	end
end

properties.Add("break_bones", {
	MenuLabel = "Break Bones",
	Order = 13,
	MenuIcon = "pluv/pluv51.png",
	Filter = check,
	Action = function() end,
	MenuOpen = function(self, option, ent)
		local submenu = option:AddSubMenu()
		local breakProperty = properties.List.break_limb
		local amputateProperty = properties.List.amputate_limb
		local neck = submenu:AddOption("Break Neck", function() breakProperty:BreakLimb(ent, 0) end)
		neck:SetIcon("icon16/user_delete.png")
		local spine = submenu:AddOption("Spine")
		local spineMenu = spine:AddSubMenu()
		spineMenu:AddOption("Spine 1", function() breakProperty:BreakLimb(ent, 5) end)
		spineMenu:AddOption("Spine 2", function() breakProperty:BreakLimb(ent, 6) end)
		spineMenu:AddOption("Spine 3", function() breakProperty:BreakLimb(ent, 7) end)
		addLimbSubmenu(submenu, ent, breakProperty, amputateProperty, true, false)
	end,
	Receive = function(self, length, ply)
		local ent = net.ReadEntity()
		if not self:Filter(ent, ply) then return end
	end
})

properties.Add("dismemberment", {
	MenuLabel = "Dismemberment",
	Order = 14,
	MenuIcon = "effects/arc9_eft/evil.png",
	Filter = check,
	Action = function() end,
	MenuOpen = function(self, option, ent)
		local submenu = option:AddSubMenu()
		local breakProperty = properties.List.break_limb
		local amputateProperty = properties.List.amputate_limb
		local head = submenu:AddOption("Head", function() amputateProperty:AmputateLimb(ent, 0) end)
		head:SetIcon("icon16/user_delete.png")
		local gib = submenu:AddOption("Gib", function()
			self:MsgStart()
				net.WriteEntity(ent)
			self:MsgEnd()
		end)
		gib:SetIcon("icon16/bomb.png")
		submenu:AddSpacer()
		addLimbSubmenu(submenu, ent, breakProperty, amputateProperty, false, true)
	end,
	Receive = function(self, length, ply)
		local ent = net.ReadEntity()
		if not self:Filter(ent, ply) or not hg.FullBodyExplode then return end
		hg.FullBodyExplode(ent, vector_origin)
	end
})

properties.Add( "break_limb", {
	MenuLabel = "Break Limb",
	Order = 13,
	MenuIcon = "pluv/pluv51.png",

	Filter = hiddenBodyDamageCheck,
	MenuOpen = function( self, option, ent, tr )
		local org
		ent, org = getOrganismTarget(ent)
		if not org then return end

		local submenu = option:AddSubMenu()

		local neck = submenu:AddOption("Neck")
		neck:SetRadio(true)
		neck:SetChecked((org.spine3 or 0) >= 1)
		neck:SetIsCheckable(true)
		neck.OnChecked = function(s, checked) self:BreakLimb(ent, 0) end

		local larm = submenu:AddOption("Left Arm")
		larm:SetRadio(true)
		larm:SetChecked((org.larm or 0) > 0)
		larm:SetIsCheckable(true)
		larm.OnChecked = function(s, checked) self:BreakLimb(ent, 1) end

		local rarm = submenu:AddOption("Right Arm")
		rarm:SetRadio(true)
		rarm:SetChecked((org.rarm or 0) > 0)
		rarm:SetIsCheckable(true)
		rarm.OnChecked = function(s, checked) self:BreakLimb(ent, 2) end

		local lleg = submenu:AddOption("Left Leg")
		lleg:SetRadio(true)
		lleg:SetChecked((org.lleg or 0) > 0)
		lleg:SetIsCheckable(true)
		lleg.OnChecked = function(s, checked) self:BreakLimb(ent, 3) end

		local rleg = submenu:AddOption("Right Leg")
		rleg:SetRadio(true)
		rleg:SetChecked((org.rleg or 0) > 0)
		rleg:SetIsCheckable(true)
		rleg.OnChecked = function(s, checked) self:BreakLimb(ent, 4) end

		local spine1 = submenu:AddOption("Spine 1")
		spine1:SetRadio(true)
		spine1:SetChecked((org.spine1 or 0) > 0)
		spine1:SetIsCheckable(true)
		spine1.OnChecked = function(s, checked) self:BreakLimb(ent, 5) end

		local spine2 = submenu:AddOption("Spine 2")
		spine2:SetRadio(true)
		spine2:SetChecked((org.spine2 or 0) > 0)
		spine2:SetIsCheckable(true)
		spine2.OnChecked = function(s, checked) self:BreakLimb(ent, 6) end

		local spine3 = submenu:AddOption("Spine 3")
		spine3:SetRadio(true)
		spine3:SetChecked((org.spine3 or 0) > 0)
		spine3:SetIsCheckable(true)
		spine3.OnChecked = function(s, checked) self:BreakLimb(ent, 7) end

		local larmup = submenu:AddOption("Left Upper Arm")
		larmup:SetRadio(true)
		larmup:SetChecked(ent.organism.larm > 0)
		larmup:SetIsCheckable(true)
		larmup.OnChecked = function(s, checked) self:BreakLimb(ent, 8) end

		local rarmup = submenu:AddOption("Right Upper Arm")
		rarmup:SetRadio(true)
		rarmup:SetChecked(ent.organism.rarm > 0)
		rarmup:SetIsCheckable(true)
		rarmup.OnChecked = function(s, checked) self:BreakLimb(ent, 9) end

		local llegup = submenu:AddOption("Left Upper Leg")
		llegup:SetRadio(true)
		llegup:SetChecked(ent.organism.lleg > 0)
		llegup:SetIsCheckable(true)
		llegup.OnChecked = function(s, checked) self:BreakLimb(ent, 10) end

		local rlegup = submenu:AddOption("Right Upper Leg")
		rlegup:SetRadio(true)
		rlegup:SetChecked(ent.organism.rleg > 0)
		rlegup:SetIsCheckable(true)
		rlegup.OnChecked = function(s, checked) self:BreakLimb(ent, 11) end
	end,

	BreakLimb = function( self, ent, id )
		self:MsgStart()
			net.WriteEntity( ent )
			net.WriteUInt( id, 8 )
		self:MsgEnd()
	end,

	Receive = function( self, length, ply )
		local ent = net.ReadEntity()
		local limb = net.ReadUInt( 8 )
		if limb > 11 or not self:Filter(ent, ply) then return end
		withBodyDamageRagdoll(ent, function(owner, character, organism)
			if limb == 0 then
				hg.BreakNeck(owner, ply, character)
				return
			end

			local handlers = {
				[1] = "larmdown",
				[2] = "rarmdown",
				[3] = "llegdown",
				[4] = "rlegdown",
				[5] = "spine1",
				[6] = "spine2",
				[7] = "spine3",
				[8] = "larmup",
				[9] = "rarmup",
				[10] = "llegup",
				[11] = "rlegup",
			}
			local handler = hg.organism.input_list[handlers[limb]]
			if not handler then return end

			local dmgInfo = DamageInfo()
			dmgInfo:SetDamageType(DMG_BULLET)
			dmgInfo:SetAttacker(game.GetWorld())
			dmgInfo:SetInflictor(character)
			local limbKeys = {
				[1] = "larm",
				[2] = "rarm",
				[3] = "lleg",
				[4] = "rleg",
				[8] = "larm",
				[9] = "rarm",
				[10] = "lleg",
				[11] = "rleg",
			}
			local limbKey = limbKeys[limb]
			if limbKey then
				organism[limbKey] = math.min(organism[limbKey] or 0, 0.99)
				organism[limbKey .. "dislocation"] = false
			end

			local oldRecipient = organism.forcedBoneBreakRecipient
			local oldSoundEnt = organism.forcedBoneBreakSoundEnt
			organism.forcedBoneBreakRecipient = ply
			organism.forcedBoneBreakSoundEnt = character
			local ok, err = xpcall(function()
				handler(organism, 0, 3, dmgInfo)
			end, debug.traceback)
			organism.forcedBoneBreakRecipient = oldRecipient
			organism.forcedBoneBreakSoundEnt = oldSoundEnt
			if not ok then ErrorNoHalt(err .. "\n") end
		end)
	end
} )

properties.Add( "amputate_limb", {
	MenuLabel = "Amputate Limb",
	Order = 14,
	MenuIcon = "effects/arc9_eft/evil.png",

	Filter = hiddenBodyDamageCheck,
	MenuOpen = function( self, option, ent, tr )
		local org
		ent, org = getOrganismTarget(ent)
		if not org then return end

		local submenu = option:AddSubMenu()

		submenu:AddOption("Head", function()
			self:AmputateLimb(ent, 0)
		end)

		local larm = submenu:AddOption("Left Arm")
		larm:SetRadio(true)
		larm:SetChecked(org.larmamputated == true)
		larm:SetIsCheckable(true)
		larm.OnChecked = function(s, checked) if checked then self:AmputateLimb(ent, 1) end end

		local rarm = submenu:AddOption("Right Arm")
		rarm:SetRadio(true)
		rarm:SetChecked(org.rarmamputated == true)
		rarm:SetIsCheckable(true)
		rarm.OnChecked = function(s, checked) if checked then self:AmputateLimb(ent, 2) end end

		local lleg = submenu:AddOption("Left Leg")
		lleg:SetRadio(true)
		lleg:SetChecked(org.llegamputated == true)
		lleg:SetIsCheckable(true)
		lleg.OnChecked = function(s, checked) if checked then self:AmputateLimb(ent, 3) end end

		local rleg = submenu:AddOption("Right Leg")
		rleg:SetRadio(true)
		rleg:SetChecked(org.rlegamputated == true)
		rleg:SetIsCheckable(true)
		rleg.OnChecked = function(s, checked) if checked then self:AmputateLimb(ent, 4) end end

		local lhand = submenu:AddOption("Left Hand")
		lhand:SetRadio(true)
		lhand:SetChecked(ent.organism.lhandamputated)
		lhand:SetIsCheckable(true)
		lhand.OnChecked = function(s, checked) if checked then self:AmputateLimb(ent, 5) end end

		local rhand = submenu:AddOption("Right Hand")
		rhand:SetRadio(true)
		rhand:SetChecked(ent.organism.rhandamputated)
		rhand:SetIsCheckable(true)
		rhand.OnChecked = function(s, checked) if checked then self:AmputateLimb(ent, 6) end end

		local larmup = submenu:AddOption("Left Upper Arm")
		larmup:SetRadio(true)
		larmup:SetChecked(ent.organism.larmupamputated)
		larmup:SetIsCheckable(true)
		larmup.OnChecked = function(s, checked) if checked then self:AmputateLimb(ent, 7) end end

		local rarmup = submenu:AddOption("Right Upper Arm")
		rarmup:SetRadio(true)
		rarmup:SetChecked(ent.organism.rarmupamputated)
		rarmup:SetIsCheckable(true)
		rarmup.OnChecked = function(s, checked) if checked then self:AmputateLimb(ent, 8) end end

		local llegup = submenu:AddOption("Left Upper Leg")
		llegup:SetRadio(true)
		llegup:SetChecked(ent.organism.llegupamputated)
		llegup:SetIsCheckable(true)
		llegup.OnChecked = function(s, checked) if checked then self:AmputateLimb(ent, 9) end end

		local rlegup = submenu:AddOption("Right Upper Leg")
		rlegup:SetRadio(true)
		rlegup:SetChecked(ent.organism.rlegupamputated)
		rlegup:SetIsCheckable(true)
		rlegup.OnChecked = function(s, checked) if checked then self:AmputateLimb(ent, 10) end end

		local torso = submenu:AddOption("Amputate Torso")
		torso:SetRadio(true)
		torso:SetIsCheckable(true)
		torso.OnChecked = function(s, checked) if checked then self:AmputateLimb(ent, 11) end end
	end,

	AmputateLimb = function( self, ent, id )
		self:MsgStart()
			net.WriteEntity( ent )
			net.WriteUInt( id, 8 )
		self:MsgEnd()
	end,

	Receive = function( self, length, ply )
		local ent = net.ReadEntity()
		local limb = net.ReadUInt( 8 )
        
		if not self:Filter(ent, ply) then return end
		if limb == 0 then
			local target = ent
			if ent:IsPlayer() then
				local fake = IsValid(ent.FakeRagdoll) and ent.FakeRagdoll or ent:GetNWEntity("FakeRagdoll")
				local death = ent:GetNWEntity("RagdollDeath")
				target = IsValid(fake) and fake or (IsValid(death) and death or ent)
			end
			if not target.noHead then hg.ExplodeHead(target) end
			return
		elseif limb == 11 then
			hg.AmputateTorso(ent, VectorRand(-250, 250), false)
			return
		end
		withBodyDamageRagdoll(ent, function(owner, character, organism)
			if limb == 1 then
				hg.organism.AmputateLimb(organism, "larm")
			elseif limb == 2 then
				hg.organism.AmputateLimb(organism, "rarm")
			elseif limb == 3 then
				hg.organism.AmputateLimb(organism, "lleg")
			elseif limb == 4 then
				hg.organism.AmputateLimb(organism, "rleg")
			elseif limb == 5 then
				hg.organism.AmputateLimb(organism, "lhand")
			elseif limb == 6 then
				hg.organism.AmputateLimb(organism, "rhand")
			elseif limb == 7 then
				hg.organism.AmputateLimb(organism, "larmup")
			elseif limb == 8 then
				hg.organism.AmputateLimb(organism, "rarmup")
			elseif limb == 9 then
				hg.organism.AmputateLimb(organism, "llegup")
			elseif limb == 10 then
				hg.organism.AmputateLimb(organism, "rlegup")
			end
		end)
	end
} )

local function doorCheck(self, ent, ply)
    if not ply:IsAdmin() then return false end
    if not IsValid(ent) then return false end
    if not ent:GetClass():lower():find("door") then return false end
    return true
end

properties.Add( "door_toggle", {
    MenuLabel = "Toggle Door",
    Order = 7,
    MenuIcon = "icon16/door.png",
    Filter = doorCheck,
    Action = function(self, ent)
        self:MsgStart()
            net.WriteEntity(ent)
        self:MsgEnd()
    end,
    Receive = function(self, length, ply)
        local ent = net.ReadEntity()
        if not self:Filter(ent, ply) then return end
        ent:Fire("toggle")
    end
})

properties.Add( "door_lock", {
    MenuLabel = "Lock Door",
    Order = 8,
    MenuIcon = "icon16/lock.png",
    Filter = doorCheck,
    Action = function(self, ent)
        self:MsgStart()
            net.WriteEntity(ent)
        self:MsgEnd()
    end,
    Receive = function(self, length, ply)
        local ent = net.ReadEntity()
        if not self:Filter(ent, ply) then return end
        ent:Fire("lock")
    end
})

properties.Add( "door_unlock", {
    MenuLabel = "Unlock Door",
    Order = 9,
    MenuIcon = "icon16/lock_open.png",
    Filter = doorCheck,
    Action = function(self, ent)
        self:MsgStart()
            net.WriteEntity(ent)
        self:MsgEnd()
    end,
    Receive = function(self, length, ply)
        local ent = net.ReadEntity()
        if not self:Filter(ent, ply) then return end
        ent:Fire("unlock")
    end
})

local defaultinv = {
    Weapons = {},
    Ammo = {},
    Attachments = {}
}
local function Respawn(ply,body)
    if ply:Alive() then
        ply:Kill()
    end
    ply.gottarespawn = true
    //OverrideSpawn = true
    timer.Simple(0.1, function()
        ply:Spawn()
        //OverrideSpawn = false
        timer.Simple(0.1, function()
            ply.inventory = table.Copy(body.inventory or defaultinv)
            --PrintTable(ply.inventory)
            
            ply:SetNetVar("Inventory", ply.inventory)
            ply:SetNetVar("Armor",body:GetNetVar( "Armor", {} ))
            ply:SetNetVar("HideArmorRender", body:GetNetVar("HideArmorRender", false))
            body:SetNetVar( "Armor", {} )
            body:SetNetVar("HideArmorRender", false)

            for k,v in pairs( ply.inventory["Weapons"] ) do
                --print(k,v)
                if v == true or not IsValid(v) then continue end
                v:SetParent( ply )
                v:SetOwner( ply )
                v:Use( ply )
            end
            for k,v in pairs( ply.inventory["Ammo"] ) do
                --print(k,v)
                ply:SetAmmo( v, k )
            end
            ply:Give( "weapon_hands_sh" )
            hg.Fake( ply, body )
            hg.LightStunPlayer( ply )

            timer.Simple(0.1,function()
                if body.CurAppearance then
                    local color = body:GetNWVector("PlayerColor", vector_origin)
                    body.CurAppearance.AColor = Color( color[1] * 255,color[2] * 255,color[3] * 255 )
                    ply:SetPlayerColor(color)
                    hg.Appearance.ForceApplyAppearance( ply, body.CurAppearance )
                    ply:SetModel(body:GetModel())
                else
                    -- prevent funny submaterial glitch
                    local Appearance = ply.CurAppearance or hg.Appearance.GetRandomAppearance()
                    Appearance.AColthes = ""
                    ply:SetNetVar("Accessories", "")
                    ply:SetModel(body:GetModel())
                    ply:SetSubMaterial()
                    ply:SetPlayerColor(ply:GetNWVector("PlayerColor", vector_origin))
                end
                ply:Give( "weapon_hands_sh" )
            end)
        end)
    end)
end

hg.RespawnIntoBody = Respawn

properties.Add( "respawn_ply_in_rag", {
	MenuLabel = "Respawn Player", -- Name to display on the context menu
	Order = 1, -- The order to display this property relative to other properties
	MenuIcon = "icon16/heart.png", -- The icon to display next to the property

	Filter = function( self, ent, ply )
        if not ply:ZCTools_GetAccess() then return false end 
	    if ( !IsValid( ent ) ) then return false end
        local pEnt = hg.RagdollOwner( ent ) or ent
        if ( pEnt:IsRagdoll() ) then return true end
    end,
	Action = function( self, ent ) -- The action to perform upon using the property ( Clientside )

        hg.DermaPlayerQuery(
            function( ply )
                self:MsgStart()
                    net.WriteEntity( ent )
                    net.WriteEntity( ply )
                self:MsgEnd()
        end)
        
	end,
	Receive = function( self, length, ply ) -- The action to perform upon using the property ( Serverside )
		local ent = net.ReadEntity()
        local sPly = net.ReadEntity()
		--if ( !properties.CanBeTargeted( ent, ply ) ) then return end
		if ( !self:Filter( ent, ply ) ) then return end
        --ent = hg.RagdollOwner( ent ) or ent
        
		Respawn(sPly,ent)
	end 
} )

properties.Add( "respawn_lply_in_rag", {
	MenuLabel = "Spawn Self", -- Name to display on the context menu
	Order = 2, -- The order to display this property relative to other properties
	MenuIcon = "icon16/heart.png", -- The icon to display next to the property

	Filter = function( self, ent, ply )
        if not ply:ZCTools_GetAccess() then return false end 
	    if ( !IsValid( ent ) ) then return false end
        local pEnt = hg.RagdollOwner( ent ) or ent
        if ( pEnt:IsRagdoll() ) then return true end
    end,
	Action = function( self, ent ) -- The action to perform upon using the property ( Clientside )

        Derma_Query(
            "You will take over this body, and respawn as this character.",
            "Are you sure?",
            "Yes",
            function()
                self:MsgStart()
                    net.WriteEntity( ent )
                    net.WriteEntity( LocalPlayer() )
                self:MsgEnd()
            end,
        	"No"
        )    
	end,
	Receive = function( self, length, ply ) -- The action to perform upon using the property ( Serverside )
		local ent = net.ReadEntity()
        local sPly = net.ReadEntity()
		--if ( !properties.CanBeTargeted( ent, ply ) ) then return end
		if ( !self:Filter( ent, ply ) ) then return end
        --ent = hg.RagdollOwner( ent ) or ent
        
		Respawn(sPly,ent)
	end 
} )

properties.Add( "respawn_ragply_in_rag", {
	MenuLabel = "Spawn RagOwner", -- Name to display on the context menu
	Order = 3, -- The order to display this property relative to other properties
	MenuIcon = "icon16/heart.png", -- The icon to display next to the property

	Filter = function( self, ent, ply )
        if not ply:ZCTools_GetAccess() then return false end 
	    if ( !IsValid( ent ) ) then return false end
        local pEnt = hg.RagdollOwner( ent ) or ent
        if ( pEnt:IsRagdoll() ) then return true end
    end,
	Action = function( self, ent ) -- The action to perform upon using the property ( Clientside )

        Derma_Query(
            "The Player of this ragdoll will be respawned into his body",
            "Are you sure?",
            "Yes",
            function()
                self:MsgStart()
                    net.WriteEntity( ent )
                self:MsgEnd()
            end,
        	"No"
        )    
	end,
	Receive = function( self, length, ply ) -- The action to perform upon using the property ( Serverside )
		local ent = net.ReadEntity()
        local sPly = ent.ply
		--if ( !properties.CanBeTargeted( ent, ply ) ) then return end
		if ( !self:Filter( ent, ply ) ) then return end
        if not sPly then return end
        --ent = hg.RagdollOwner( ent ) or ent
        
		Respawn(sPly,ent)
	end 
} )


--hg.Fake(owner, body)
