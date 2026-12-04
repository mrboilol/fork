if SERVER then AddCSLuaFile() end

hg = hg or {}
hg.Sensations = hg.Sensations or {}

local S = hg.Sensations

S.Stops = {0.12, 0.35, 0.6, 0.85}
S.ThoughtStops = {0.15, 0.35, 0.6, 0.85}

local function num(org, key, fallback)
	local value = org[key]
	return isnumber(value) and value or fallback or 0
end

local function ramp(value, from, to)
	return math.Clamp((value - from) / (to - from), 0, 1)
end

local function cause(key, from, to, hint, cap, fallback)
	return {function(org) return ramp(num(org, key, fallback), from, to) * (cap or 1) end, hint}
end

local function bloodLoss(from, to, hint)
	return {function(org)
		local config = hg.organism and hg.organism.config
		local volume = math.max(tonumber(config and config.NORMAL_BLOOD_VOLUME_ML) or tonumber(hg.organism and hg.organism.normalBloodVolume) or 5000, 1)
		return ramp(1 - math.Clamp(num(org, "blood", volume), 0, volume) / volume, from, to)
	end, hint}
end

local function lungInjury(org)
	local left = istable(org.lungsL) and num(org.lungsL, 1) or 0
	local right = istable(org.lungsR) and num(org.lungsR, 1) or 0
	return ramp(math.max(left, right), 0.3, 1)
end

function S.Strongest(sensation, ply, org)
	local best, hint = 0, nil
	for _, entry in ipairs(sensation.causes) do
		local score = entry[1](org, ply)
		if score > best then best, hint = score, entry[2] end
	end

	return math.min(best, 1), hint
end

S.List = {
	{
		id = "dread", position = 9,
		name = {"Uneasy", "Something Is Wrong", "Sense of Doom", "You Are Dying"},
		thoughts = {"Something feels wrong.", "I have a bad feeling about this.", "I think I'm dying.", "I'M DYING!"},
		newthoughts = {"Something feels off.", "A bad feeling settles over you.", "You are sure something is badly wrong.", "YOU FEEL LIKE YOU ARE DYING!"},
		recover = "The feeling passes.",
		causes = {
			cause("hyperkalemia", 0.45, 1, "Your heart feels strange and you cannot say why."),
			cause("cardiacTamponade", 0.25, 0.9, "You are sure your heart cannot keep going like this."),
			cause("pulmonaryEmbolism", 0.25, 0.9, "A sudden terror comes with every short breath."),
			cause("septicShock", 0, 1, "You are cold, confused and certain this is bad."),
			cause("internalBleedComplication", 0.2, 0.9, "Something inside has gone very wrong."),
		},
	},
	{
		id = "chest_discomfort", position = 23.5,
		name = {"Tight Chest", "Chest Pain", "Crushing Chest", "Chest Caving In"},
		thoughts = {"My chest feels tight.", "My chest hurts.", "It feels like something is crushing my chest!", "I CAN'T BREATHE THROUGH THE CHEST PAIN!"},
		newthoughts = {"Your chest feels tight.", "Your chest aches when you breathe.", "Something is crushing your chest.", "YOUR CHEST FEELS LIKE IT IS CAVING IN!"},
		recover = "Your chest eases.",
		causes = {
			cause("pneumothorax", 0.02, 0.8, "One side will not fill when you breathe in."),
			cause("hemothorax", 0.02, 0.8, "One side feels heavy, like something is pooling in it."),
			cause("cardiacTamponade", 0.02, 0.8, "Something is squeezing your heart."),
			cause("pulmonaryEmbolism", 0.02, 0.8, "A sharp pain catches you every time you breathe in."),
			cause("chest", 0.25, 1, "Your ribs stab at you with every breath."),
			cause("heartStrain", 0.2, 1, "A heavy weight sits behind your breastbone."),
			cause("heart", 0.25, 1, "A deep pain sits over your heart."),
			{lungInjury, "It hurts deep in your chest to take a breath."},
		},
	},
	{
		id = "cough", position = 23.6,
		name = {"Coughing", "Wet Cough", "Hacking Cough", "Coughing Fit"},
		thoughts = {"I need to cough.", "I can't stop coughing.", "I'm coughing up something wet.", "I'M HACKING UP MY LUNGS!"},
		newthoughts = {"You clear your throat.", "You cannot stop coughing.", "You cough up something wet.", "YOU CANNOT STOP HACKING!"},
		recover = "The coughing stops.",
		causes = {
			cause("lungWater", 0.01, 0.8, "Your chest feels wet and full and you keep trying to clear it."),
			cause("pneumonia", 0.01, 0.8, "A rattling cough that brings up thick phlegm."),
			cause("hemothorax", 0.2, 1, "You can taste blood when you cough.", 0.75),
			cause("trachea", 0.2, 1, "Your throat is raw and every breath scrapes."),
			cause("CO", 5, 28, "The air scratches your throat.", 0.5),
		},
	},
	{
		id = "headache", position = 30.5,
		name = {"Headache", "Throbbing Headache", "Splitting Headache", "Blinding Headache"},
		thoughts = {"My head hurts.", "My head is pounding.", "My head is splitting!", "I CAN'T SEE THROUGH THIS HEADACHE!"},
		newthoughts = {"Your head aches.", "Your head is pounding.", "Your skull feels like it is splitting.", "THE HEADACHE IS BLINDING!"},
		recover = "Your head clears.",
		causes = {
			cause("brainHemorrhage", 0, 0.6, "It came on hard and keeps getting worse."),
			cause("intracranialPressure", 0.1, 0.85, "It feels like your skull is too small."),
			cause("strokeRisk", 0.35, 0.95, "Your temples throb with every heartbeat."),
			cause("skull", 0.2, 1, "The bone itself is tender."),
			cause("concussion", 0.05, 1, "Light and noise make it worse."),
			cause("CO", 5, 28, "A dull ache that came on with the bad air."),
			cause("temperature", 38, 40.5, "It burns behind your eyes along with the heat.", 0.6, 36.7),
			cause("thirst", 30, 90, "Your mouth is dry and your head is tight.", 0.6),
			cause("adrenalineCrash", 0.15, 1, "The rush is gone and left a heavy ache behind.", 0.5),
			cause("hungry", 40, 90, "You have not eaten and your head knows it.", 0.35),
		},
	},
	{
		id = "dizziness", position = 30.6,
		name = {"Light Headed", "Dizzy", "Very Dizzy", "About to Faint"},
		thoughts = {"I feel a little woozy.", "I'm dizzy.", "The room is spinning.", "I'M ABOUT TO FAINT!"},
		newthoughts = {"You feel light headed.", "You feel dizzy.", "The room spins around you.", "YOU ARE ABOUT TO FAINT!"},
		recover = "The dizziness passes.",
		causes = {
			cause("bloodPressure", 70, 35, "Your sight greys out at the edges when you move.", 1, 90),
			bloodLoss(0.12, 0.5, "You feel light and drained."),
			cause("pulse", 60, 30, "Your pulse drags and the room drifts.", 1, 70),
			cause("brainFog", 0.05, 0.9, "Your head feels starved and slow."),
			cause("concussion", 0.15, 1, "The floor keeps tilting."),
			cause("CO", 5, 28, "The air makes your head swim."),
			cause("hungry", 40, 90, "You are shaky from not eating.", 0.5),
			cause("thirst", 40, 90, "Standing up too fast makes you sway.", 0.5),
		},
	},
	{
		id = "numbness", position = 45.7,
		name = {"Tingling", "Pins and Needles", "Going Numb", "No Feeling"},
		thoughts = {"My fingers are tingling.", "I've got pins and needles.", "I'm going numb.", "I CAN'T FEEL ANYTHING!"},
		newthoughts = {"Your fingers tingle.", "Pins and needles crawl over your skin.", "You are going numb.", "YOU CANNOT FEEL ANYTHING!"},
		recover = "Feeling comes back.",
		causes = {
			cause("hyperkalemia", 0.1, 0.9, "Your lips and hands tingle and feel weak."),
			cause("alkalosis", 0.1, 0.9, "Pins and needles spread through your fingers."),
			cause("spine1", 0.4, 1, "Feeling is fading below your lower back."),
			cause("spine2", 0.4, 1, "Feeling is fading below your chest."),
			cause("spine3", 0.4, 1, "Feeling is fading below your neck."),
			{function(_, ply) return IsValid(ply) and next(ply:GetNetVar("Tourniquets", {}) or {}) and 0.35 or 0 end, "The tied off limb has gone numb."},
		},
	},
	{
		id = "stomach_pain", position = 48.1,
		name = {"Stomach Ache", "Stomach Pain", "Severe Stomach Pain", "Gut Wrenching"},
		thoughts = {"My stomach aches.", "My stomach really hurts.", "My gut is twisting in pain!", "MY GUT IS TEARING APART!"},
		newthoughts = {"Your stomach aches.", "Your stomach hurts badly.", "Your gut twists in pain.", "YOUR GUT IS TEARING APART!"},
		recover = "Your stomach settles.",
		causes = {
			cause("gut", 0.15, 1, "A twisting pain deep in your belly."),
			cause("peritonitis", 0.02, 0.8, "Your belly is rigid and any touch is agony."),
			cause("gutPerforation", 0.02, 1, "Something tore and it burns through your gut."),
			cause("hungry", 30, 90, "Your empty stomach is cramping.", 0.35),
		},
	},
	{
		id = "side_pain", position = 48.2,
		name = {"Side Ache", "Side Pain", "Severe Side Pain", "Unbearable Side Pain"},
		thoughts = {"My side aches.", "There's a deep pain in my side.", "The pain in my side is awful!", "THE PAIN IN MY SIDE IS UNBEARABLE!"},
		newthoughts = {"Your side aches.", "A deep pain sits in your side.", "The pain in your side is awful.", "THE PAIN IN YOUR SIDE IS UNBEARABLE!"},
		recover = "The ache in your side fades.",
		causes = {
			cause("liver", 0.15, 1, "It sits under your right ribs."),
			cause("hepaticFailure", 0.1, 0.9, "A swollen ache under your right ribs, and your skin itches."),
		},
	},
	{
		id = "back_pain", position = 48.3,
		name = {"Sore Back", "Back Pain", "Severe Back Pain", "Unbearable Back Pain"},
		thoughts = {"My lower back is sore.", "My back really hurts.", "The pain in my back is terrible!", "MY BACK IS ON FIRE!"},
		newthoughts = {"Your lower back is sore.", "Your back hurts.", "Your back is in terrible pain.", "YOUR BACK IS ON FIRE!"},
		recover = "Your back eases.",
		causes = {
			cause("flank", 0.15, 1, "A deep ache low in your back, off to one side."),
			cause("renalFailure", 0.1, 0.9, "Your lower back aches and you barely need to pee."),
		},
	},
	{
		id = "body_ache", position = 48.4, thoughtOnly = true,
		name = {"Achy", "Aching All Over", "Burning Ache", "Whole Body Agony"},
		thoughts = {"I feel achy.", "I ache all over.", "My muscles are burning.", "EVERY MUSCLE IN MY BODY HURTS!"},
		newthoughts = {"You feel achy.", "You ache all over.", "Your muscles are burning.", "EVERY MUSCLE IN YOUR BODY HURTS!"},
		recover = "The aching fades.",
		causes = {
			cause("rhabdo", 0.1, 0.9, "Your muscles feel swollen, weak and tender."),
			cause("lactaid", 2, 12, "Your muscles burn even at rest.", 1, 1),
			cause("temperature", 38, 40.5, "Your whole body aches with the fever.", 0.6, 36.7),
			cause("clotBurden", 0.1, 0.8, "One calf is swollen, warm and tender."),
		},
	},
	{
		id = "fatigue", position = 59.5,
		name = {"Tired", "Worn Out", "Drained", "Barely Keeping Up"},
		thoughts = {"I'm tired.", "I feel worn out.", "I'm completely drained.", "I CAN BARELY STAY AWAKE!"},
		newthoughts = {"You feel tired.", "You feel worn out.", "You are completely drained.", "YOU CAN BARELY STAY AWAKE!"},
		recover = "You feel less tired.",
		causes = {
			bloodLoss(0.1, 0.45, "Even small movements take effort."),
			cause("uremia", 0.05, 0.8, "You feel sluggish and taste metal."),
			cause("hepaticFailure", 0.1, 0.9, "You cannot shake the exhaustion.", 0.8),
			cause("adrenalineCrash", 0.1, 1, "The rush wore off and took everything with it."),
			cause("infection", 0.15, 1, "You feel run down, like you are getting sick.", 0.7),
			cause("chronicStrain", 0.3, 1, "Constant strain has worn you down.", 0.75),
			cause("hungry", 30, 90, "You are running on empty.", 0.6),
		},
	},
}
