-- The normal Homigrad moodle renderer. The legacy/alternate moodles in
-- zb_health_hud.lua are intentionally bypassed while this file is loaded.
if SERVER then
	AddCSLuaFile()

	local moodle3Files = file.Find("materials/vgui/hud/moodles 3/*.png", "GAME")
	for _, name in ipairs(moodle3Files) do
		resource.AddFile("materials/vgui/hud/moodles 3/" .. name)
	end
	local standaloneMoodle3Files = file.Find("materials/vgui/moodles 3/*.png", "GAME")
	for _, name in ipairs(standaloneMoodle3Files) do
		resource.AddFile("materials/vgui/moodles 3/" .. name)
	end

	local moodleType = CreateConVar("hg_moodletype", "2", {FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY}, "if you touch this convar i will break your neck", 2, 2)
	if moodleType:GetInt() ~= 2 then moodleType:SetInt(2) end

	return
end

HGCustomMoodlesActive = true

local enabled = {GetBool = function() return not hg.MoodlesEnabled or hg.MoodlesEnabled() end}
local moodle3Icons, appearances, lastLevels = {}, {}, {}
local moodlePositions = {}
local hover = {index = nil, scale = 1}

local function uiScale()
	return hg and hg.UIScale and hg.UIScale() or math.Clamp(math.min(ScrW() / 1920, ScrH() / 1080), 0.65, 1.5)
end

local function ui(value)
	return value * uiScale()
end

local createUIFont = hg and hg.RegisterUIFont or function(name, definition)
	definition = table.Copy(definition)
	definition.size = math.max(1, math.floor((definition.referenceSize or definition.size) * uiScale() + 0.5))
	definition.referenceSize = nil
	surface.CreateFont(name, definition)
end

createUIFont("HG_MoodleRageText", {
	font = "VCR OSD Mono",
	referenceSize = 18,
	weight = 500,
	antialias = true,
	extended = true,
})

createUIFont("HG_MoodleTitle", {
	font = "VCR OSD Mono",
	referenceSize = 20,
	weight = 700,
	antialias = true,
	extended = true,
})

createUIFont("HG_MoodleText", {
	font = "VCR OSD Mono",
	referenceSize = 16,
	weight = 500,
	antialias = true,
	extended = true,
})

-- Every moodle has four named stages. Analgesia and maximum stamina have
-- separate good/bad ladders because the same numeric level can mean either.
local moodleTexts = {
	fracture = {levels = {
		[1] = {title = "Single Fracture", description = "One limb is fractured and painful to use."},
		[2] = {title = "Multiple Fractures", description = "Two limbs are fractured and movement is becoming difficult."},
		[3] = {title = "Fractures", description = "Three fractured limbs leave you barely mobile."},
		[4] = {title = "Four-Limb Fractures", description = "All four limbs are fractured and nearly unusable."},
	}},
	dislocated = {levels = {
		[1] = {title = "Single Dislocation", description = "One limb joint has been forced out of place."},
		[2] = {title = "Multiple Dislocations", description = "Two limb joints are dislocated and difficult to control."},
		[3] = {title = "Dislocations", description = "Three dislocated limbs leave movement impaired."},
		[4] = {title = "Four-Limb Dislocation", description = "Every limb is dislocated and effectively unusable."},
	}},
	analgesia = {
		good = {
			[1] = {title = "Numbed", description = "Pain is being dulled by an analgesic effect."},
			[2] = {title = "Analgesia", description = "Medication is providing noticeable pain relief."},
			[3] = {title = "Analgesia", description = "Most pain is suppressed by medication."},
			[4] = {title = "Analgesia", description = "Pain is almost completely suppressed for now."},
		},
		bad = {
			[1] = {title = "Medication Load", description = "Medication is beginning to burden your body."},
			[2] = {title = "Excessive Dose", description = "You have taken more pain medication than is safe."},
			[3] = {title = "Overdose", description = "The drug load is suppressing vital bodily functions."},
			[4] = {title = "Overdose", description = "Respiratory and circulatory failure are becoming imminent."},
		},
	},
	stamina = {
		good = {
			[1] = {title = "Fit", description = "Your maximum stamina is above normal."},
			[2] = {title = "Conditioned", description = "Your endurance is clearly better than average."},
			[3] = {title = "Athletic", description = "Your body can sustain prolonged physical effort."},
			[4] = {title = "Peak Endurance", description = "Your maximum stamina is exceptionally high."},
		},
		bad = {
			[1] = {title = "Poor Endurance", description = "Your maximum stamina is below normal."},
			[2] = {title = "Low Endurance", description = "You tire quickly because your stamina capacity is reduced."},
			[3] = {title = "Low Endurance", description = "Even modest activity rapidly exhausts you."},
			[4] = {title = "Endurance Loss", description = "Your stamina capacity is limited."},
		},
	},
	exertion = {levels = {
		[1] = {title = "Winded", description = "Your current stamina is beginning to run low."},
		[2] = {title = "Exerted", description = "Low stamina is slowing your recovery and movement."},
		[3] = {title = "Exhausted", description = "You need to rest before your body can perform normally."},
		[4] = {title = "No Stamina", description = "You are completely spent and need immediate rest."},
	}},
	tired_legs = {levels = {
		[1] = {title = "Heavy Legs", description = "Your legs are starting to tire."},
		[2] = {title = "Tired Legs", description = "Your legs are slowing you down and your kicks are weaker."},
		[3] = {title = "Burning Legs", description = "Your legs are close to giving out."},
		[4] = {title = "Dead Legs", description = "Your legs have nothing left. Rest them."},
	}},
	tired_arms = {levels = {
		[1] = {title = "Heavy Arms", description = "Your arms are starting to tire."},
		[2] = {title = "Tired Arms", description = "Your swings are weaker and your aim is less steady."},
		[3] = {title = "Burning Arms", description = "Recoil is harder to control and your grip is slipping."},
		[4] = {title = "Dead Arms", description = "Your arms have nothing left. Rest them."},
	}},
	tired = {levels = {
		[1] = {title = "Tired", description = "Activity has strained you, but you can keep going."},
		[2] = {title = "Tired", description = "You should slow down and catch your breath."},
		[3] = {title = "Exhausted", description = "Movement is difficult and your breathing is labored."},
		[4] = {title = "Exhausted", description = "You can barely breathe or continue moving."},
	}},
	happy = {levels = {
		[1] = {title = "Content", description = "A lift in mood is helping recovery and resolve."},
		[2] = {title = "Cheerful", description = "Your good mood is improving stamina recovery and strength."},
		[3] = {title = "Happy", description = "Morale is improving recovery, damage, and resilience."},
		[4] = {title = "Euphoric", description = "Peak morale is boosting stamina recovery, damage, and resilience."},
	}},
	depression = {levels = {
		[1] = {title = "Shaken", description = "What you saw or how the fight is going is getting to you. Your hands are starting to shake."},
		[2] = {title = "Losing Hope", description = "You think you are losing. Shaky aim, weaker hits and slower movement. Beta blockers, painkillers or getting away from the fight will help."},
		[3] = {title = "Miserable", description = "You have given up on winning. Your wounds take you down more easily and you fight badly."},
		[4] = {title = "Broken", description = "You have stopped fighting for your life. If your wounds keep winning, you will black out and die faster."},
	}},
	hopelessness = {levels = {
		[1] = {title = "Alone", description = "You are hurt and nobody is around to help you."},
		[2] = {title = "Hopeless", description = "Nobody is coming. Your heart is slowing and stumbling."},
		[3] = {title = "Hopeless", description = "You are dying alone. Your heart is failing and fibrillation hits harder."},
		[4] = {title = "Hopeless", description = "There is no one left to save you. Your heart is giving out."},
	}},
	desolation = {levels = {
		[1] = {title = "Uneasy", description = "The fight is turning against you."},
		[2] = {title = "Desolate", description = "You are losing. Your hands shake and adrenaline barely comes."},
		[3] = {title = "Desolate", description = "Your side is falling apart. Severe shaking and a dread that you will die here."},
		[4] = {title = "Desolate", description = "It is over and you know it. You can barely hold your weapon still."},
	}},
	suicidal = {levels = {
		[1] = {title = "Accepting", description = "Part of you has stopped caring if you live."},
		[2] = {title = "Suicidal", description = "You have accepted death. Your body gives up more easily."},
		[3] = {title = "Suicidal", description = "You just want it to be over faster."},
		[4] = {title = "Suicidal", description = "You have stopped fighting entirely. You want it to end now."},
	}},
	cotard = {levels = {
		[1] = {title = "Nihilistic Delusion", description = "Your sense of being alive is beginning to feel unreal."},
		[2] = {title = "Cotard Syndrome", description = "You believe that parts of you are missing, dead, or no longer real."},
		[3] = {title = "Cotard Syndrome", description = "The conviction that you are dead is taking over your perception."},
		[4] = {title = "Cotard Syndrome", description = "You cannot accept that you or the world around you still exist."},
	}},
	bleeding = {levels = {
		[1] = {title = "Bleed", description = "A wound is releasing blood at a rate."},
		[2] = {title = "Bleeding", description = "Blood loss is noticeable and should be treated soon."},
		[3] = {title = "Bleeding", description = "Blood is pouring from a wound."},
		[4] = {title = "Bleeding", description = "You are rapidly bleeding out and need immediate treatment."},
	}},
	pain = {levels = {
		[1] = {title = "Pain", description = "A manageable ache is warning you of injury."},
		[2] = {title = "Pain", description = "Persistent pain is beginning to affect your actions."},
		[3] = {title = "Pain", description = "Intense pain is disrupting movement and concentration."},
		[4] = {title = "Agony", description = "Pain is pushing you toward unconsciousness."},
	}},
	burning = {levels = {
		[1] = {title = "Burning", description = "Fire has caught on your clothing or body."},
		[2] = {title = "Burning", description = "The flames are spreading and causing burns."},
		[3] = {title = "Engulfed", description = "Much of your body is engulfed in flames."},
		[4] = {title = "Consumed by Fire", description = "You are fully ablaze and need to extinguish yourself immediately."},
	}},
	carbon_monoxide = {levels = {
		[1] = {title = "Toxic Gas Exposure", description = "A headache and air hunger signal bad air."},
		[2] = {title = "Gas Poisoning", description = "Dizziness and confusion are developing from poor oxygen delivery."},
		[3] = {title = "Gas Poisoning", description = "Toxic gas is impairing your brain and movement."},
		[4] = {title = "Gas Poisoning", description = "You are close to blacking out and cannot get enough oxygen to survive."},
	}},
	self_harm = {levels = {
		[1] = {title = "Self-Harm Urges", description = "You are desolate and the urge to hurt yourself is surfacing."},
		[2] = {title = "Self-Harm Risk", description = "You are close to harming yourself."},
		[3] = {title = "Self-Harm Risk", description = "You are on the verge of hurting yourself."},
		[4] = {title = "Self-Harm Risk", description = "Despair has you ready to end it."},
	}},
	arrhythmia = {levels = {
		[1] = {title = "Arrhythmia", description = "Your heartbeat is becoming irregular."},
		[2] = {title = "Arrhythmia", description = "An abnormal rhythm or conduction problem is affecting circulation."},
		[3] = {title = "Arrhythmia", description = "Your heart rhythm is unstable."},
		[4] = {title = "Arrhythmia", description = "A rhythm disorder is preventing your heart from maintaining effective circulation."},
	}},
	palpitations = {levels = {
		[1] = {title = "Palpitations", description = "Your heart rate is outside its normal range."},
		[2] = {title = "Palpitations", description = "Your heart rate is becoming slow or fast."},
		[3] = {title = "Palpitations", description = "Your abnormal heart rate is straining circulation."},
		[4] = {title = "Palpitations", description = "Your heart rate may no longer sustain effective circulation."},
	}},
	hypoxemia = {levels = {
		[1] = {title = "Hypoxemia", description = "Your blood oxygen level is mildly reduced."},
		[2] = {title = "Hypoxemia", description = "Low oxygen is causing dizziness and numbness."},
		[3] = {title = "Asphyxia", description = "Your tissues are starved of oxygen and consciousness is fading."},
		[4] = {title = "Anoxemia", description = "Oxygen deprivation is causing widespread organ failure."},
	}},
	brain_hypoxia = {levels = {
		[1] = {title = "Hypoxic", description = "Your brain is not getting enough oxygen."},
		[2] = {title = "Cerebral Hypoxia", description = "Oxygen starvation is clouding your thinking and slowing your reactions."},
		[3] = {title = "Cerebral Hypoxia", description = "Your brain is starved of oxygen and consciousness is slipping."},
		[4] = {title = "Cerebral Hypoxia", description = "Brain cells are dying from lack of oxygen."},
	}},
	brain_dying = {levels = {
		[1] = {title = "Failing Brain", description = "Brain damage is becoming life-threatening."},
		[2] = {title = "Failing Brain", description = "Brain damage is becoming life-threatening."},
		[3] = {title = "Failing Brain", description = "Brain damage is becoming life-threatening."},
		[4] = {title = "Dying Brain", description = "Your brain is failing and death is close."},
	}},
	hunger = {levels = {
		[1] = {title = "Peckish", description = "You could use something to eat."},
		[2] = {title = "Hungry", description = "Your stomach is empty and food is on your mind."},
		[3] = {title = "Hungry", description = "Hunger is sapping your strength."},
		[4] = {title = "Starving", description = "You are starving and need food immediately."},
	}},
	thirst = {levels = {
		[1] = {title = "Dry Mouth", description = "Your mouth is dry and a drink would help."},
		[2] = {title = "Thirsty", description = "You are thirsty and need something to drink."},
		[3] = {title = "Dehydrated", description = "Dehydration is thinning your blood pressure and sapping your strength."},
		[4] = {title = "Severe Dehydration", description = "You are critically dehydrated and need water immediately."},
	}},
	full = {levels = {
		[1] = {title = "Full", description = "You have eaten well."},
		[2] = {title = "Stuffed", description = "You cannot fit any more food."},
	}},
	asystole = {levels = {
		[1] = {title = "Failing Rhythm", description = "Your heart rhythm is losing effective output."},
		[2] = {title = "Arrhythmia", description = "Circulation is failing as your heart loses rhythm."},
		[3] = {title = "Agonal Rhythm", description = "Only weak, ineffective cardiac activity remains."},
		[4] = {title = "Cardiac Arrest", description = "Your heart has stopped producing effective circulation."},
	}},
	low_blood = {levels = {
		[1] = {title = "Slow Pulse", description = "Your pulse is below normal."},
		[2] = {title = "Bradycardia", description = "A slow pulse is causing weakness and lightheadedness."},
		[3] = {title = "Bradycardia", description = "Your pulse is low."},
		[4] = {title = "Bradycardia", description = "Your heart rate may no longer sustain your vital organs."},
	}},
	high_blood = {levels = {
		[1] = {title = "Elevated Pulse", description = "Your pulse is above normal."},
		[2] = {title = "Fast Pulse", description = "A fast pulse is straining your cardiovascular system."},
		[3] = {title = "Tachycardia", description = "Your pulse is high."},
		[4] = {title = "Tachycardia", description = "A racing pulse threatens immediate organ and vessel damage."},
	}},
	hypovolemia = {levels = {
		[1] = {title = "Blood Loss", description = "Your circulating blood volume is below normal."},
		[2] = {title = "Hypovolemia", description = "Blood loss is reducing the volume available to your circulation."},
		[3] = {title = "Hypovolemia", description = "Your blood volume is low and requires urgent replacement."},
		[4] = {title = "Hypovolemia", description = "Blood loss is no longer compatible with stable circulation."},
	}},
	no_eye = {levels = {
		[1] = {title = "Dazzled", description = "Bright light has temporarily impaired your vision."},
		[2] = {title = "Blindness", description = "Eye damage or flashing has removed much of your sight."},
		[3] = {title = "Blindness", description = "Only limited vision remains available to you."},
		[4] = {title = "Blind", description = "You cannot see through your remaining vision."},
	}},
	blinded = {levels = {
		[1] = {title = "Blurred Vision", description = "Your sight is unfocused and unstable."},
		[2] = {title = "Impaired Vision", description = "Disorientation is disturbing your sight."},
		[3] = {title = "Visual Distortion", description = "Your surroundings are difficult to perceive or track."},
		[4] = {title = "Visual Overload", description = "Active interference has made useful vision nearly impossible."},
	}},
	brain_bleed = {levels = {
		[1] = {title = "Intracranial Bleeding", description = "A headache and disorientation are developing."},
		[2] = {title = "Brain Hemorrhage", description = "Blood is accumulating inside your skull."},
		[3] = {title = "Brain Hemorrhage", description = "Confusion and neurological function are rapidly worsening."},
		[4] = {title = "Brain Hemorrhage", description = "Bleeding is crushing the brain inside your skull."},
	}},
	intracranial_pressure = {levels = {
		[1] = {title = "Raised Intracranial Pressure", description = "Swelling inside your skull is beginning to cause discomfort."},
		[2] = {title = "Intracranial Hypertension", description = "Increasing pressure is impairing normal brain function."},
		[3] = {title = "Cranial Pressure", description = "Brain compression is causing neurological deterioration."},
		[4] = {title = "Brain Compression", description = "Pressure threatens herniation and immediate death."},
	}},
	weakness = {levels = {
		[1] = {title = "Weakness", description = "Your limbs feel heavy and unresponsive."},
		[2] = {title = "Reduced Mobility", description = "Poor control and perfusion are limiting your movement."},
		[3] = {title = "Weakness", description = "Your limbs can barely support or obey you."},
		[4] = {title = "Paralysis", description = "Almost no useful limb strength or control remains."},
	}},
	bradypnea = {levels = {
		[1] = {title = "Shortness of Breath", description = "Your breathing is behind your oxygen demand."},
		[2] = {title = "Shallow Breathing", description = "Each breath is failing to restore enough oxygen."},
		[3] = {title = "Bradypnea", description = "Your breathing is slow and ineffective."},
		[4] = {title = "Bradypnea", description = "You can barely draw enough breath to remain conscious."},
	}},
	thorax = {levels = {
		[1] = {title = "Lung Discomfort", description = "Air or blood is beginning to collect around a lung."},
		[2] = {title = "Pleural Pressure", description = "Pressure around the lungs is making breathing difficult."},
		[3] = {title = "Thoracic Injury", description = "A pneumothorax or hemothorax is restricting breathing."},
		[4] = {title = "Thoracic Collapse", description = "Your chest injury is preventing effective respiration."},
	}},
	respiratory_arrest = {levels = {
		[1] = {title = "Respiratory Distress", description = "Your breathing is becoming ineffective."},
		[2] = {title = "Respiratory Failure", description = "Your lungs can no longer meet your oxygen needs."},
		[3] = {title = "Agonal Breathing", description = "Only occasional ineffective breaths remain."},
		[4] = {title = "Respiratory Arrest", description = "Effective breathing has completely stopped."},
	}},
	skull = {levels = {
		[1] = {title = "Skull Trauma", description = "Your skull has sustained a concerning impact."},
		[2] = {title = "Skull Fissure", description = "A developing crack is weakening your skull."},
		[3] = {title = "Skull Fracture", description = "Your skull is fractured and no longer fully protecting the brain."},
		[4] = {title = "Broken Skull", description = "Your skull is completely fractured around vulnerable brain tissue."},
	}},
	dislocated_jaw = {levels = {
		[1] = {title = "Jaw Strain", description = "Your jaw joint is damaged and painful to move."},
		[2] = {title = "Dislocated Jaw", description = "Your jaw has been forced out of its normal socket."},
		[3] = {title = "Jaw Dislocation", description = "Your displaced jaw is causing facial dysfunction."},
		[4] = {title = "Broken Jaw", description = "Your jaw is fractured and painful to move or speak with."},
	}},
	organ_damage = {levels = {
		[1] = {title = "Organ Distress", description = "A damaged organ is starting to threaten your life."},
		[2] = {title = "Organ Failure", description = "An organ is failing and the body can barely compensate."},
		[3] = {title = "Organ Failure", description = "Vital organs or blood chemistry are collapsing. Treat this now."},
		[4] = {title = "Organ Failure", description = "Essential organs can no longer sustain life."},
	}},
	spine_break = {levels = {
		[1] = {title = "Back Injury", description = "Trauma has weakened part of your spinal column."},
		[2] = {title = "Spinal Injury", description = "Your spine is damaged and neurological function is threatened."},
		[3] = {title = "Spine Fracture", description = "A spinal segment is broken and movement is impaired."},
		[4] = {title = "Spine Fracture", description = "A spinal segment is broken with devastating consequences."},
	}},
	temperature = {levels = {
		[1] = {title = "Abnormal Temperature", description = "Your body is warmer or colder than normal."},
		[2] = {title = "Temperature Stress", description = "Heat or cold is beginning to impair your body."},
		[3] = {title = "Temperature Exposure", description = "Heat or cold is beyond normal regulation."},
		[4] = {title = "Temperature", description = "Heat or cold is rapidly killing you."},
	}},
	consciousness = {levels = {
		[1] = {title = "Disoriented", description = "You feel sleepy and confused."},
		[2] = {title = "Confused", description = "You are drowsy and struggling to understand your surroundings."},
		[3] = {title = "Fainting", description = "You are barely conscious and may collapse at any moment."},
		[4] = {title = "Unconscious", description = "You are unresponsive to the world around you."},
	}},
	shock = {levels = {
		[1] = {title = "Vasovagal Response", description = "Your body is beginning to react to trauma."},
		[2] = {title = "Developing Shock", description = "Sweating, dizziness, and drowsiness are setting in."},
		[3] = {title = "Traumatic Shock", description = "Tunnel vision and faintness are setting in."},
		[4] = {title = "Shock", description = "Your body can no longer compensate for the trauma."},
	}},
	seizure = {levels = {
		[1] = {title = "Neurological Instability", description = "Abnormal activity is beginning to disturb your nervous system."},
		[2] = {title = "Seizure Warning", description = "Muscle control and awareness are becoming unreliable."},
		[3] = {title = "Imminent Seizure", description = "A seizure may begin at any moment."},
		[4] = {title = "Seizing", description = "You are actively suffering an uncontrolled seizure."},
	}},
	internal_bleed = {levels = {
		[1] = {title = "Internal Bleeding", description = "Some blood is collecting inside your body."},
		[2] = {title = "Internal Bleeding", description = "Hidden blood loss is becoming medically significant."},
		[3] = {title = "Internal Bleeding", description = "Internal blood loss or chest complications require urgent treatment."},
		[4] = {title = "Internal Bleeding", description = "Internal loss or hemothorax is immediately life-threatening."},
	}},
	panic = {levels = {
		[1] = {title = "Uneasy", description = "Fear is beginning to interfere with your focus."},
		[2] = {title = "Anxious", description = "Your breathing and attention are becoming difficult to control."},
		[3] = {title = "Panicking", description = "Fear is disrupting perception and movement."},
		[4] = {title = "Panic Attack", description = "You have lost control to an acute panic response."},
	}},
	tinnitus = {levels = {
		[1] = {title = "Faint Ringing", description = "A quiet ringing is lingering in your ears."},
		[2] = {title = "Tinnitus", description = "Persistent ringing is interfering with normal hearing."},
		[3] = {title = "Tinnitus", description = "Loud auditory distortion is drowning out your surroundings."},
		[4] = {title = "Deafening Tinnitus", description = "Ringing has made useful hearing nearly impossible."},
	}},
	deaf = {levels = {
		[1] = {title = "Muffled Hearing", description = "Sounds around you have become dull and unclear."},
		[2] = {title = "Hearing Loss", description = "You are missing much of the sound around you."},
		[3] = {title = "Hearing Loss", description = "Only loud or nearby sounds remain audible."},
		[4] = {title = "Deaf", description = "You can no longer hear your surroundings."},
	}},
	encumbered = {levels = {
		[1] = {title = "Weighted", description = "Your equipment adds strain without greatly limiting movement."},
		[2] = {title = "Encumbered", description = "Carried weight is noticeably slowing you down."},
		[3] = {title = "Encumbered", description = "Excessive equipment is limiting your mobility."},
		[4] = {title = "Overburdened", description = "Your load makes even basic movement difficult."},
	}},
	acidbase = {levels = {
		[1] = {title = "Acid-Base Imbalance", description = "Your blood chemistry is drifting out of range."},
		[2] = {title = "Acid-Base Imbalance", description = "Your blood chemistry is clearly off balance."},
		[3] = {title = "Acid-Base Imbalance", description = "Your blood chemistry is dangerously off balance."},
		[4] = {title = "Acid-Base Imbalance", description = "Your blood chemistry is failing."},
	}},
	amputated = {levels = {
		[1] = {title = "Severed Limb", description = "A limb has suffered devastating traumatic separation."},
		[2] = {title = "Amputation", description = "A limb is missing and requires immediate stump care."},
		[3] = {title = "Controlled Amputation", description = "A missing limb has been tourniqueted, limiting immediate blood loss."},
		[4] = {title = "Uncontrolled Amputation", description = "An untreated amputated limb is causing blood loss."},
	}},
	concussion = {levels = {
		[1] = {title = "Headache", description = "A brain injury is causing pain and dizziness."},
		[2] = {title = "Concussion", description = "Your balance, focus, and vision are becoming unreliable."},
		[3] = {title = "Concussion", description = "Dizziness and confusion are disrupting your actions."},
		[4] = {title = "Cerebral Bruising", description = "Brain trauma threatens memory and consciousness."},
	}},
	brain_damage = {levels = {
		[1] = {title = "Cognitive Impairment", description = "Brain damage is causing a mental deficit."},
		[2] = {title = "Neurocognitive Damage", description = "Speech, memory, and balance are noticeably impaired."},
		[3] = {title = "Brain Damage", description = "Coherent thought and bodily control are rapidly deteriorating."},
		[4] = {title = "Brain Damage", description = "Brain trauma is shutting down essential functions."},
	}},
	sepsis = {levels = {
		[1] = {title = "Infection", description = "A wound is infected or your white blood cells are running low. It will spread if your body can't fight it."},
		[2] = {title = "Sepsis", description = "An infection is spreading through the blood. Fever, aches and a racing heart."},
		[3] = {title = "Sepsis", description = "The body is turning on itself. Strength drains away and organs suffer."},
		[4] = {title = "Septic Shock", description = "Blood vessels are failing. Pressure is crashing and organs are starving."},
	}},
	adrenaline = {levels = {
		[1] = {title = "Tense", description = "An adrenaline surge is improving alertness."},
		[2] = {title = "Alert", description = "Adrenaline is dulling pain and increasing readiness."},
		[3] = {title = "Fight or Flight", description = "A surge is greatly improving stamina and pain tolerance."},
		[4] = {title = "Focused", description = "Adrenaline is driving your body at its limit."},
	}},
	zerlked = {levels = {
		[1] = {title = "Zerlked", description = "Zerlkers are helping you shrug off pain, shock, weakness, and unconsciousness."},
		[2] = {title = "Zerlked", description = "Zerlkers are helping you shrug off pain, shock, weakness, and unconsciousness."},
		[3] = {title = "Zerlked", description = "Zerlkers are helping you shrug off pain, shock, weakness, and unconsciousness."},
		[4] = {title = "Zerlked", description = "Zerlkers are helping you shrug off pain, shock, weakness, and unconsciousness."},
	}},
	anger = {levels = {
		[1] = {title = "Irritated", description = "Angered at something."},
		[2] = {title = "Angry", description = "Anger due to combat is affecting your resolve and resilience."},
		[3] = {title = "Furious", description = "Pain and fear are being replaced by rage."},
		[4] = {title = "Enraged", description = "Your anger is consuming your mind and body, making you a danger to yourself and others."},
	}},
	rage = {fixed = {
		title = "UNDETERRABLE RAGE",
		description = "YOUR HANDS ARE BRUSHES, ALL ELSE IS A CANVAS. SO USE YOUR INSPIRATION AND paint your magnum opus.",
		descriptionLines = {"YOUR HANDS ARE BRUSHES, ALL ELSE IS A CANVAS.", "SO USE YOUR INSPIRATION AND paint", "your magnum opus."},
	}},
	armored = {levels = {
		[1] = {title = "Armored", description = "Some armor protects part of your body."},
		[2] = {title = "Armored", description = "One substantial armor piece is protecting you."},
		[3] = {title = "Armored", description = "Multiple protected areas give defensive coverage."},
		[4] = {title = "Fully Armored", description = "Two or more armor pieces provide excellent protection."},
	}},
	poisoning = {levels = {
		[1] = {title = "Sedated", description = "A sedative is slowing your body and clouding your mind."},
		[2] = {title = "Poisoned", description = "Something toxic is working through your body."},
		[3] = {title = "Poisoning", description = "Toxins or heavy sedation are affecting your body."},
		[4] = {title = "Poisoning", description = "Toxins or sedatives are shutting your body down."},
	}},
}
local function getMoodle3Material(name)
	if moodle3Icons[name] == nil then
		local mat
		local function firstValidMaterial(paths)
			for _, path in ipairs(paths) do
				local candidate = Material(path, "smooth")
				if candidate and not candidate:IsError() then return candidate end
			end
		end
		-- Zerlked lives in the dedicated Moodle 3 asset folder used by the
		-- content pack. Keep the legacy path as a fallback for older installs.
		if name == "zerlked" then
			mat = Material("vgui/moodles3/zerlked.png", "smooth")
			if not mat or mat:IsError() then
				mat = Material("vgui/hud/moodles 3/zerlked.png", "smooth")
			end
		elseif name == "panic" then
			mat = Material("vgui/moodles 3/panic.png", "smooth")
			if not mat or mat:IsError() then
				mat = Material("vgui/hud/moodles 3/panic.png", "smooth")
			end
		else
			local alternateName = name
			if string.StartWith(name, "blood-loss") then
				alternateName = "blod-loss" .. string.sub(name, #"blood-loss" + 1)
			elseif name == "brain-hemorrhage" then
				alternateName = "terror"
			elseif name == "arrhythmia" then
				alternateName = "arrythmia"
			elseif name == "fibrilation" then
				alternateName = "fibrillation"
			end
			local fallbackName = name == "fibrilation" and "arrythmia" or alternateName
			mat = firstValidMaterial({
				"vgui/moodles 3/" .. name .. ".png",
				"vgui/moodles 3/" .. alternateName .. ".png",
				"vgui/hud/moodles 3/" .. name .. ".png",
				"vgui/hud/moodles 3/" .. alternateName .. ".png",
				"vgui/moodles3/" .. name .. ".png",
				"vgui/moodles3/" .. alternateName .. ".png",
				"vgui/moodles 3/" .. fallbackName .. ".png",
				"vgui/hud/moodles 3/" .. fallbackName .. ".png",
				"vgui/moodles3/" .. fallbackName .. ".png",
			})
		end
		moodle3Icons[name] = mat and not mat:IsError() and mat or false
	end
	return moodle3Icons[name] or nil
end

-- Moodle 3 has purpose-made medical symbols. The effects themselves remain
-- shared with the existing renderer, which keeps every threshold in one place.
local function getMoodle3IconName(effect)
	if effect.moodle3Icon then return effect.moodle3Icon end
	if effect.name == "depression" then return effect.icon end
	local level = effect.level or 1
	local names = {
		fracture = "fractured", dislocated = "dislocated", analgesia = "drugged",
		stamina = "exertion", exertion = "exertion", tired_legs = "exertion", tired_arms = "exertion", bleeding = level == 1 and "bleeding" or "bleeding" .. level,
		carbon_monoxide = "hypercapnia", hypercapnia = "hypercapnia", arrhythmia = "arrhythmia", palpitations = "fibrilation", self_harm = "self-harm", fibrillation = "fibrilation",
		hypoxemia = "hypoxemia", brain_hypoxia = "brain-hypoxia", brain_dying = "brain-dying", asystole = "heart-failure",
		low_blood = "hypotension", high_blood = "hypertension", hypovolemia = level == 1 and "blood-loss" or "blood-loss" .. level, no_eye = "last-stand", blinded = "confused",
		brain_bleed = "brain-hemorrhage", intracranial_pressure = "terror",
		weakness = "encumbered", bradypnea = "dyspnea", thorax = "hemothorax",
		respiratory_arrest = "respiratory-arrest", skull = "intercranial-hypertension",
		dislocated_jaw = "dejawed", organ_damage = effect.icon, spine_break = "fractured",
		shock = "shock", seizure = "seizure", internal_bleed = "internal-bleeding",
		panic = "panic", fear = "trauma", tinnitus = "tinnitus", deaf = "deafness", encumbered = "encumbered",
		acidbase = "sick", amputated = "amputation", concussion = "stress", sepsis = "sepsis",
		adrenaline = "adrenaline", zerlked = "zerlked", poisoning = "radiation",
		cotard = "suicide", hopelessness = "hopeless", desolation = "desolate", suicidal = "suicide",
		rage = "anger5",
		hunger = level == 1 and "hunger" or "hunger" .. level, full = level == 1 and "full" or "full2",
		thirst = level == 1 and "thirst" or "thirst" .. level,
	}
	local name = names[effect.name]
	if effect.name == "burning" then
		return getMoodle3Material("burning") and "burning" or "hyperthermia"
	end
	if effect.name == "pain" then name = level == 4 and "agony" or level == 3 and "extreme-pain" or "pain" end
	if effect.name == "tired" then name = level >= 3 and "very-tired" or "tired" end
	if effect.name == "consciousness" then name = level == 4 and "unconscious" or level >= 2 and "very-tired" or "tired" end
	if effect.name == "happy" then name = level == 1 and "happy" or "happy" .. level end
	if effect.name == "anger" then name = "anger" .. level end
	if effect.name == "blinded" then name = "confused" end
	if effect.name == "brain_damage" then name = level == 1 and "brain-damage" or "brain-damage" .. level end
	if effect.name == "temperature" then
		name = effect.icon == "veryhot" and "hyperthermia" or effect.icon == "heated" and "hot" or level >= 3 and "hypothermia" or "cold"
	end
	return name
end

local moodle3IconFallbacks = {
	["brain-hypoxia"] = "hypoxemia",
	thirst = "hunger", thirst2 = "hunger2", thirst3 = "hunger3", thirst4 = "hunger4",
}

local function getMoodle3Icon(effect)
	local name = getMoodle3IconName(effect)
	if not name then return nil end
	return getMoodle3Material(name) or (moodle3IconFallbacks[name] and getMoodle3Material(moodle3IconFallbacks[name])) or nil
end

local sharedMoodle3Texts = {
	terror = {levels = {
		[1] = {title = "Neurological Distress", description = "Something is wrong with your brain, but the cause is unclear."},
		[2] = {title = "Brain Dysfunction", description = "A problem inside your skull is affecting normal brain function."},
		[3] = {title = "Brain Dysfunction", description = "Your brain is under strain and your condition is worsening."},
		[4] = {title = "Brain Dysfunction", description = "Your brain is failing and vital functions are in danger."},
	}},
	trauma = {levels = {
		[1] = {title = "Distress", description = "Your body is under strain and something is affecting your welfare."},
		[2] = {title = "Distress", description = "Your body is struggling with a condition."},
		[3] = {title = "Distress", description = "A condition is rapidly worsening your overall state."},
		[4] = {title = "Distress", description = "Your body is in danger and vital functions are failing."},
	}},
	default = {levels = {
		[1] = {title = "Multiple Conditions", description = "More than one condition is affecting your welfare."},
		[2] = {title = "Worsening Condition", description = "Several conditions are beginning to impair your body."},
		[3] = {title = "Condition", description = "Multiple conditions are impairing your body."},
		[4] = {title = "Condition", description = "Multiple conditions are threatening your life."},
	}},
}

local function mergeMoodle3Effects(effects)
	local result, byIcon = {}, {}
	for _, effect in ipairs(effects) do
		local iconName = getMoodle3IconName(effect)
		local current = iconName and byIcon[iconName] or nil
		if not current then
			effect.moodle3Icon = iconName
			if iconName then byIcon[iconName] = effect end
			result[#result + 1] = effect
		else
			current.name = "moodle3_shared_" .. string.gsub(iconName, "[^%w_]", "_")
			current.level = math.max(current.level, effect.level)
			current.priority = math.min(current.priority, effect.priority)
			if current.mood == "bad" or effect.mood == "bad" then current.mood = "bad" end
			current.value = nil
			current.sharedMoodle3Text = sharedMoodle3Texts[iconName] or sharedMoodle3Texts.default
		end
	end
	return result
end

local function number(value, fallback) return isnumber(value) and value or (fallback or 0) end
local function orgNumber(org, key, fallback) return number(org[key], fallback) end
local function tableNumber(org, key, index, fallback)
	local value = org[key]
	return istable(value) and number(value[index], fallback) or (fallback or 0)
end
local function o2Value(org) return istable(org.o2) and number(org.o2[1], 30) or number(org.o2, 30) end
local function o2Maximum(org) return istable(org.o2) and number(org.o2.range, 30) or 30 end

local function highRank(value, thresholds)
	local rank = 0
	for level = 1, 4 do if value >= thresholds[level] then rank = level end end
	return rank
end

local function lowRank(value, thresholds)
	local rank = 0
	for level = 1, 4 do if value <= thresholds[level] then rank = level end end
	return rank
end

local function add(effects, name, icon, level, mood, priority, value, title, description)
	effects[#effects + 1] = {
		name = name, icon = icon, level = math.Clamp(math.floor(number(level, 1)), 1, 4),
		mood = mood or "bad", priority = priority or 100, value = value, title = title, description = description,
	}
end

local function burningFireCount(ent)
	if not IsValid(ent) or not ent:IsOnFire() then return 0 end
	return math.max(istable(ent.fires) and table.Count(ent.fires) or 0, 1)
end

local limbKeys = {"larm", "rarm", "lleg", "rleg"}
local function countFractures(org)
	local count = 0
	for _, limb in ipairs(limbKeys) do
		if hg.IsLimbFractured(org, limb) and org[limb .. "amputated"] ~= true then count = count + 1 end
	end
	return count
end
local function countDislocations(org)
	local count = 0
	for _, limb in ipairs(limbKeys) do
		if org[limb .. "dislocation"] == true or org[limb .. "dislocated"] == true then count = count + 1 end
	end
	return count
end
local function countEntries(tbl)
	if not istable(tbl) then return 0 end
	local count = 0
	for _, value in pairs(tbl) do if value ~= nil and value ~= false and value ~= "" then count = count + 1 end end
	return count
end
local function tourniquetLimb(bone)
	if not isstring(bone) then return nil end
	local side = string.find(bone, "_L_", 1, true) and "l" or string.find(bone, "_R_", 1, true) and "r" or nil
	if not side then return nil end
	if string.find(bone, "Arm", 1, true) or string.find(bone, "Hand", 1, true) then return side .. "arm" end
	if string.find(bone, "Thigh", 1, true) or string.find(bone, "Calf", 1, true) or string.find(bone, "Foot", 1, true) then return side .. "leg" end
end
local function getTourniquetedLimbs(ply)
	local result = {}
	for _, data in pairs(ply:GetNetVar("Tourniquets", {}) or {}) do
		local limb = tourniquetLimb(istable(data) and data[3] or nil)
		if limb then result[limb] = true end
	end
	return result
end

local irregularECGSeverity = {
	ventricular_ectopy = 0.35,
	ventricular_bigeminy = 0.65,
	atrial_fibrillation = 0.65,
	hypothermia_bradycardia = 0.45,
	av_block_partial = 0.45,
	av_block_complete = 0.75,
	ventricular_escape = 0.75,
	junctional_escape = 0.55,
	sinus_pause = 0.55,
	cerebral_irregular = 0.55,
	ventricular_tachycardia = 0.9,
	torsades_de_pointes = 0.95,
}

hg = hg or {}
hg.MoodleAcidosisTexts = {
	[1] = {title = "Mild Acidosis", description = "Your blood is turning acidic; you feel sick and sluggish."},
	[2] = {title = "Acidosis", description = "Acid is building in your blood, weakening your heart and nerves."},
	[3] = {title = "Severe Acidosis", description = "Your blood is dangerously acidic and your body is failing to respond."},
	[4] = {title = "Critical Acidosis", description = "Blood acidity is near fatal; coma and cardiac collapse are close."},
}

hg.MoodleAlkalosisTexts = {
	[1] = {title = "Mild Alkalosis", description = "Your blood is turning alkaline; you feel light-headed and tingly."},
	[2] = {title = "Alkalosis", description = "Alkaline blood is causing dizziness, pain and cramping."},
	[3] = {title = "Severe Alkalosis", description = "Your blood is dangerously alkaline; your heart and brain are strained."},
	[4] = {title = "Critical Alkalosis", description = "Blood alkalinity is near fatal; seizures and collapse are close."},
}

hg.MoodlePleuralTexts = {
	pneumothorax = {thresholds = {0.01, 0.1, 0.3, 0.5},
		[1] = {title = "Chest Tightness", description = "Some air is leaking into the space around a lung."},
		[2] = {title = "Pneumothorax", description = "Air trapped around a lung is partially collapsing it."},
		[3] = {title = "Collapsed Lung", description = "Trapped air has collapsed a lung and breathing is restricted."},
		[4] = {title = "Tension Pneumothorax", description = "Trapped air is crushing your lung and heart. It needs a needle decompression."},
	},
	hemothorax = {thresholds = {0.01, 0.1, 0.3, 0.7},
		[1] = {title = "Pleural Blood", description = "Blood is beginning to pool around a lung."},
		[2] = {title = "Hemothorax", description = "Blood in the chest is compressing a lung."},
		[3] = {title = "Hemothorax", description = "Blood is filling your chest and restricting breathing."},
		[4] = {title = "Exsanguinating Hemothorax", description = "Your chest is filling with blood. It needs to be drained."},
	},
	hemopneumothorax = {thresholds = {0.01, 0.1, 0.3, 0.7},
		[1] = {title = "Pleural Air and Blood", description = "Air and blood are beginning to collect around a lung."},
		[2] = {title = "Hemopneumothorax", description = "Air and blood in the chest are compressing a lung."},
		[3] = {title = "Hemopneumothorax", description = "Trapped air and blood are collapsing your lung and restricting breathing."},
		[4] = {title = "Hemopneumothorax", description = "Your chest is full of air and blood. It needs decompression and drainage."},
	},
	lungwater = {thresholds = {0.01, 0.1, 0.3, 0.7},
		[1] = {title = "Water in Lungs", description = "You inhaled some water. Coughing will bring it up."},
		[2] = {title = "Aspirated Water", description = "Water in your lungs is making every breath gurgle."},
		[3] = {title = "Flooded Lungs", description = "Your lungs are filling with water and barely exchange air."},
		[4] = {title = "Drowning", description = "Your lungs are full of water. You cannot breathe."},
	},
	pneumonia = {thresholds = {0.01, 0.15, 0.4, 0.7},
		[1] = {title = "Chest Cold", description = "Your lungs feel heavy and you keep coughing."},
		[2] = {title = "Pneumonia", description = "An infection in your lungs is causing fever and shortness of breath."},
		[3] = {title = "Severe Pneumonia", description = "The infection is damaging your lungs. You need antibiotics."},
		[4] = {title = "Septic Pneumonia", description = "The lung infection is destroying tissue and spreading into your blood."},
	},
	tamponade = {thresholds = {0.01, 0.15, 0.3, 0.5},
		[1] = {title = "Pericardial Pressure", description = "Fluid is beginning to collect around your heart."},
		[2] = {title = "Cardiac Tamponade", description = "Fluid around the heart is limiting how well it can fill."},
		[3] = {title = "Cardiac Tamponade", description = "Pressure on your heart is collapsing your circulation."},
		[4] = {title = "Obstructive Shock", description = "Your heart can barely fill. The fluid around it needs to be drained."},
	},
}

local function buildEffects(ply, org)
	local effects = {}

	local fractures = countFractures(org)
	if fractures > 0 then
		local level = math.ceil(fractures / 2)
		if orgNumber(org, "pelvis", 0) >= 0.95 or orgNumber(org, "chest", 0) >= 0.95 then level = 4 end
		add(effects, "fracture", "fracture", level, "bad", 50, fractures)
	elseif orgNumber(org, "pelvis", 0) >= 0.95 or orgNumber(org, "chest", 0) >= 0.95 then
		add(effects, "fracture", "fracture", 4, "bad", 50, 1)
	end
	local dislocations = countDislocations(org)
	if dislocations > 0 then add(effects, "dislocated", "dislocated", dislocations, "bad", 51, dislocations) end

	local analgesia, painkiller = orgNumber(org, "analgesia", 0), orgNumber(org, "painkiller", 0)
	if analgesia > 0 or painkiller > 0 then
		local level, mood, icon = 1, "good", "analgesia"
		if analgesia > 2 or painkiller > 5 then level, mood, icon = 4, "bad", "analgesia2"
		elseif analgesia > 1.5 or painkiller > 4 then level, mood, icon = 3, "bad", "analgesia2"
		elseif analgesia > 1 or painkiller > 3 then level, mood, icon = 2, "bad", "analgesia2"
		elseif analgesia >= 0.75 then level, icon = 4, "analgesia2"
		elseif analgesia >= 0.5 then level, icon = 3, "analgesia2"
		elseif analgesia >= 0.25 or painkiller >= 1.5 then level = 2 end
		add(effects, "analgesia", icon, level, mood, 10, math.Round(math.max(analgesia, painkiller), 1))
	end

	local tranquilizer, poisonLoad = orgNumber(org, "tranquilizer", 0), orgNumber(org, "poisonLoad", 0)
	if tranquilizer > 0 or poisonLoad > 0 then
		local level = math.max(tranquilizer > 0 and highRank(tranquilizer, {0.01, 3, 10, 25}) or 0, poisonLoad > 0 and poisonLoad + 1 or 0)
		if tranquilizer > 0 and poisonLoad > 0 then level = level + 1 end
		add(effects, "poisoning", "poisoning", level, "bad", 12)
	end

	local stamina = istable(org.stamina) and org.stamina or nil
	if stamina then
		local staminaMax = number(stamina.max, number(stamina.range, 180))
		local staminaFraction = math.Clamp(number(stamina[1], staminaMax) / math.max(staminaMax, 1), 0, 1)
		if staminaFraction < 0.75 then
			local level = lowRank(staminaFraction, {0.75, 0.5, 0.25, 0.1})
			-- Moodle 3 reserves tired/very-tired for consciousness. Exertion shows
			-- actual stamina depletion in place of the fitness moodle.
			add(effects, "exertion", "exertion", level, "bad", 13, math.floor(staminaFraction * 100) .. "%")
		end

		local legsFraction = hg.GetLimbStaminaFraction(org, "legs")
		if legsFraction < 0.75 then
			add(effects, "tired_legs", "exertion", lowRank(legsFraction, {0.75, 0.5, 0.25, 0.1}), "bad", 13, math.floor(legsFraction * 100) .. "%")
		end

		local armsFraction = hg.GetLimbStaminaFraction(org, "arms")
		if armsFraction < 0.75 then
			add(effects, "tired_arms", "exertion", lowRank(armsFraction, {0.75, 0.5, 0.25, 0.1}), "bad", 13, math.floor(armsFraction * 100) .. "%")
		end
	end

	local goodmood = math.Clamp(orgNumber(org, "goodmood", 0), 0, 1)
	if goodmood > 0.1 then
		add(effects, "happy", "happy", math.ceil(goodmood * 4), "good", 15, math.floor(goodmood * 100) .. "%")
	end
	local depression = math.Clamp(orgNumber(org, "depression", 0), 0, 1)
	if depression >= 0.03 then
		local icon, level = "unhappy", 1
		if depression >= 0.85 then
			icon, level = "miserable", 4
		elseif depression >= 0.6 then
			icon, level = "miserable", 3
		elseif depression >= 0.25 then
			icon, level = "dreary", 2
		end
		add(effects, "depression", icon, level, "bad", -64, math.floor(depression * 100) .. "%")
	end
	local selfHarmCvar = GetConVar("hg_selfharm") or CreateConVar("hg_selfharm", "1", FCVAR_ARCHIVE + FCVAR_REPLICATED + FCVAR_NOTIFY, "Depression can push you into self harm", 0, 1)
	if depression >= 0.6 and selfHarmCvar:GetBool() then
		add(effects, "self_harm", "self-harm", highRank(depression, {0.6, 0.7, 0.8, 0.9}), "bad", -66, math.floor(depression * 100) .. "%")
	end
	local hopelessness = math.Clamp(orgNumber(org, "hopelessness", 0), 0, 1)
	if hopelessness >= 0.5 then
		add(effects, "hopelessness", "hopeless", highRank(hopelessness, {0.5, 0.625, 0.75, 0.875}), "bad", -67, math.floor(hopelessness * 100) .. "%")
	end
	local desolation = math.Clamp(orgNumber(org, "desolation", 0), 0, 1)
	if desolation >= 0.5 then
		add(effects, "desolation", "desolate", highRank(desolation, {0.5, 0.625, 0.75, 0.875}), "bad", -68, math.floor(desolation * 100) .. "%")
	end
	local suicidal = math.Clamp(orgNumber(org, "suicidal", 0), 0, 1)
	if suicidal >= 0.5 then
		add(effects, "suicidal", "suicide", highRank(suicidal, {0.5, 0.625, 0.75, 0.875}), "bad", -69, math.floor(suicidal * 100) .. "%")
	end
	local cotard = math.Clamp(orgNumber(org, "cotard", 0), 0, 1)
	if cotard > 0 then
		add(effects, "cotard", "suicide", highRank(cotard, {0.01, 0.5, 0.75, 0.95}), "bad", -65, math.floor(cotard * 100) .. "%")
	end

	if org.berserkActive2 == true then add(effects, "rage", "rage", 4, "bad", -90) end
	local hungry = math.Clamp(orgNumber(org, "hungry", 0), 0, 100)
	local satiety = math.Clamp(orgNumber(org, "satiety", 0), 0, 100)
	local hungerSystem = GetConVar("hg_hungersystem")
	if hungerSystem and hungerSystem:GetBool() and hungry > 10 then
		add(effects, "hunger", "hunger", highRank(hungry, {10, 30, 55, 75}), "bad", 17, math.floor(hungry) .. "%")
	elseif hungerSystem and hungerSystem:GetBool() and satiety >= 80 then
		add(effects, "full", "full", satiety >= 95 and 2 or 1, "good", 17, math.floor(satiety) .. "%")
	end

	local thirstSystem = GetConVar("hg_thirstsystem")
	local thirst = math.Clamp(orgNumber(org, "thirst", 0), 0, 100)
	if thirstSystem and thirstSystem:GetBool() and thirst > 10 then
		add(effects, "thirst", "thirst", highRank(thirst, {10, 30, 55, 75}), "bad", 18, math.floor(thirst) .. "%")
	end

	local bleed = orgNumber(org, "bleed", 0)
	if bleed > 0.2 then
		local level = bleed >= 12 and 4 or bleed >= 5 and 3 or bleed >= 1.5 and 2 or 1
		add(effects, "bleeding", ({"lowbleed", "bleeding", "bigbleed", "bigbadbleed"})[level], level, "bad", 20, math.Round(bleed, 2))
	end
	local pain = orgNumber(org, "pain", 0)
	if pain > 20 and org.berserkActive2 ~= true then
		local level = pain >= 85 and 4 or pain >= 60 and 3 or pain > 45 and 2 or 1
		add(effects, "pain", ({"smallpain", "pain", "superpain", "agony"})[level], level, "bad", 21, math.floor(pain))
	end
	-- vFire is attached to the fake ragdoll while the player is unconscious.
	-- Read both entities so the moodle survives fake/downed state transitions.
	local character = hg and hg.GetCurrentCharacter and hg.GetCurrentCharacter(ply) or ply
	local fireCount = math.max(burningFireCount(ply), burningFireCount(character))
	if fireCount > 0 then
		add(effects, "burning", "burning", math.Clamp(fireCount, 1, 4), "bad", -75, fireCount)
	end
	local co = orgNumber(org, "CO", 0)
	local coLevel = co > 5 and (co >= 25 and 4 or co >= 20 and 3 or co >= 10 and 2 or 1) or 0
	local co2 = orgNumber(org, "co2", 0)
	local co2Level = co2 >= 8 and (co2 >= 24 and 4 or co2 >= 18 and 3 or co2 >= 12 and 2 or 1) or 0
	if coLevel > 0 or co2Level > 0 then
		local fraction = math.max(coLevel > 0 and co / 30 or 0, co2Level > 0 and co2 / 30 or 0)
		add(effects, "carbon_monoxide", "crabon", math.max(coLevel, co2Level), "bad", 22, math.floor(math.Clamp(fraction, 0, 1) * 100) .. "%")
	end

	local heartRate = orgNumber(org, "heartbeat", orgNumber(org, "pulse", 70))
	local arrhythmia = math.Clamp(orgNumber(org, "arrhythmia", 0), 0, 1)
	local unstableRhythm = org.unstableRhythm
	local ecgState = org.ecgState
	local irregularSeverity = irregularECGSeverity[ecgState] or 0
	local irregular = irregularSeverity > 0 or unstableRhythm ~= nil
	local fibrillating = org.fibrillation == true or ecgState == "atrial_fibrillation" or ecgState == "ventricular_fibrillation"
		or (not ecgState and unstableRhythm == "atrial_fibrillation")
	local heartStrain = math.Clamp(orgNumber(org, "heartStrain", 0), 0, 1)
	local palpitationDrive = math.Clamp(orgNumber(org, "palpitations", 0), 0, 1)
	local outputDeficit = istable(org) and isnumber(org.cardiacOutput) and math.Clamp(1 - org.cardiacOutput, 0, 1) or 0
	local rhythmSeverity = math.max(arrhythmia, irregularSeverity, fibrillating and 1 or 0)
	local rhythmAbnormal = irregular or arrhythmia >= 0.1 or fibrillating
	local conditionSeverity = math.max(rhythmSeverity, palpitationDrive, heartStrain, outputDeficit >= 0.3 and outputDeficit or 0)
	if not org.heartstop and (rhythmAbnormal or conditionSeverity >= 0.1) then
		local level = highRank(math.max(conditionSeverity, 0.1), {0.1, 0.3, 0.6, 0.85})
		if rhythmAbnormal then
			add(effects, "arrhythmia", "arrhythmia", level, "bad", 24.5, math.floor(conditionSeverity * 100) .. "%")
		else
			add(effects, "arrhythmia", "arrhythmia", level, "bad", 24.5, math.floor(conditionSeverity * 100) .. "%",
				"Heart Strain", "Your heart is under heavy strain and may start to lose rhythm.")
		end
	end
	if not org.heartstop and (heartRate >= 100 or (heartRate > 0 and heartRate <= 45)) then
		local rateSeverity = heartRate >= 100
			and math.Clamp((heartRate - 100) / 150, 0, 1)
			or math.Clamp((45 - heartRate) / 30, 0, 1)
		local level = highRank(math.max(rateSeverity, 0.1), {0.1, 0.3, 0.6, 0.85})
		local rateName = heartRate >= 100 and "Tachycardia" or "Bradycardia"
		local rateDescription = heartRate >= 100
			and "Your heart is beating too fast."
			or "Your heart is beating too slowly."
		add(effects, "palpitations", "palpitations", level, "bad", 24.4, math.floor(heartRate) .. " bpm", rateName .. " Palpitations", rateDescription)
	end

	local oxygen, oxygenMax = o2Value(org), o2Maximum(org)
	local simpleState = hg.SimpleHealth and hg.SimpleHealth.GetLocalState and hg.SimpleHealth.GetLocalState()
	if simpleState and simpleState.oxy then
		oxygen = math.min(oxygen, oxygenMax * (1 - math.Clamp(simpleState.oxy / hg.SimpleHealth.Config.oxy.countdownStart, 0, 1)))
	end
	if oxygen < math.min(28, oxygenMax) then
		local level = oxygen < 8 and 4 or oxygen < 14 and 3 or oxygen < 23 and 2 or 1
		add(effects, "hypoxemia", "hypoxemia", level, "bad", 26, math.floor(oxygen))
	end
	local brainOxygen = math.Clamp(orgNumber(org, "brainoxygen", 1), 0, 1)
	local hypoxiaTime = orgNumber(org, "hypoxiaTime", 0)
	if brainOxygen < 0.55 and hypoxiaTime > 2 then
		add(effects, "brain_hypoxia", "hypoxemia", lowRank(brainOxygen, {0.55, 0.42, 0.28, 0.15}), "bad", 26.5, math.floor(brainOxygen * 100) .. "%")
	end
	if org.heartstop == true then add(effects, "asystole", "asystole", 4, "bad", -100) end

	local pulse = math.max(orgNumber(org, "pulse", 70), 0)
	local pressure = math.max(tonumber(org.bloodPressure) or 0, 0)
	local lowCirculationSeverity = math.Clamp((70 - pulse) / 40, 0, 1)
	local highPulseSeverity = math.Clamp((pulse - 100) / 80, 0, 1)
	local adrenalineSurge = orgNumber(org, "adrenaline", 0) > 4
	local highCirculationSeverity = math.max(highPulseSeverity, adrenalineSurge and 0.6 or 0)
	local lowCirculationActive = pulse > 0 and pulse < 70
	local highCirculationActive = pulse > 100 or adrenalineSurge
	if not org.heartstop and lowCirculationActive and not adrenalineSurge and (not highCirculationActive or lowCirculationSeverity >= highCirculationSeverity) then
		local level = highRank(math.max(lowCirculationSeverity, 0.1), {0.1, 0.3, 0.6, 0.85})
		add(effects, "low_blood", level >= 3 and "superlowblood" or "lowblood", level, "bad", 27, math.floor(pulse) .. " bpm / " .. math.floor(pressure) .. " MAP")
	elseif not org.heartstop and highCirculationActive then
		local level = highRank(math.max(highCirculationSeverity, 0.1), {0.1, 0.3, 0.6, 0.85})
		add(effects, "high_blood", "highblood", level, "bad", 28, math.floor(pulse) .. " bpm / " .. math.floor(pressure) .. " MAP")
	end

	local normalBloodVolume = math.max(tonumber(hg and hg.organism and hg.organism.config and hg.organism.config.NORMAL_BLOOD_VOLUME_ML) or tonumber(hg and hg.organism and hg.organism.normalBloodVolume) or 5000, 1)
	local bloodVolume = math.Clamp(orgNumber(org, "blood", normalBloodVolume), 0, normalBloodVolume)
	local bloodLossSeverity = 1 - bloodVolume / normalBloodVolume
	if bloodLossSeverity >= 0.1 then
		local level = highRank(bloodLossSeverity, {0.1, 0.25, 0.4, 0.55})
		add(effects, "hypovolemia", "blood-loss", level, "bad", 26, math.floor(bloodVolume) .. " ml")
	end

	local flash = number(amtflashed, 0)
	if org.blindness ~= nil or flash >= 0.2 then
		local level = org.blindness == 0 and 4 or org.blindness ~= nil and 2 or highRank(flash, {0.2, 0.5, 0.8, 1.2})
		add(effects, "no_eye", "noeye", level, "bad", 29)
	end
	local disorientation = orgNumber(org, "disorientation", 0)
	local pepperBlind = ply:GetNWFloat("PS_BlindEndTime", 0) > CurTime()
	if disorientation > 0.2 or pepperBlind then
		local level = highRank(disorientation, {0.2, 1, 2.5, 3.5})
		if pepperBlind then level = math.max(level, 2) end
		add(effects, "blinded", "blinded", level, "bad", 30)
	end

	local hemorrhage = orgNumber(org, "brainHemorrhage", 0)
	local skull = orgNumber(org, "skull", 0)
	local hemorrhageLevel = highRank(hemorrhage, {0.0001, 0.25, 0.5, 0.75})
	if hemorrhageLevel > 0 then add(effects, "brain_bleed", "brainbleed", hemorrhageLevel, "bad", 31, math.floor(hemorrhage * 100) .. "%") end
	if skull >= 0.6 then add(effects, "skull", "brainbleed", skull >= 1 and 4 or 2, "bad", 31, math.floor(skull * 100) .. "%") end
	local intracranialPressure = orgNumber(org, "intracranialPressure", 0)
	if intracranialPressure >= 0.15 then add(effects, "intracranial_pressure", "intrapressure", highRank(intracranialPressure, {0.15, 0.35, 0.6, 0.85}), "bad", 32, math.floor(intracranialPressure * 100) .. "%") end

	-- Match the pain and shock penalties used by movement's effective speed
	-- multiplier so weakness reflects impaired control even when limb strength
	-- and perfusion are otherwise normal. Zerlkers suppress those two functional
	-- penalties, but not weakness from damaged limbs or poor circulation.
	local zerlkersWeaknessResistance = math.Clamp(orgNumber(org, "zerlkers", 0), 0, 1)
	local painControl = math.Clamp(60 / (pain + 1), 0.35, 1)
	local shockControl = math.Clamp(10 / (orgNumber(org, "shock", 0) + 1), 0.45, 1)
	painControl = Lerp(zerlkersWeaknessResistance, painControl, 1)
	shockControl = Lerp(zerlkersWeaknessResistance, shockControl, 1)
	local control = math.min(orgNumber(org, "peripheralperfusion", 1), orgNumber(org, "perfusionMoveMul", 1), orgNumber(org, "legstrength", 1), orgNumber(org, "armstrength", 1))
	control = control * painControl * shockControl
	if control < 0.75 then add(effects, "weakness", "weakness", lowRank(control, {0.75, 0.55, 0.35, 0.2}), "bad", 33, math.floor(control * 100) .. "%") end

	local o2Regen = istable(org.o2) and number(org.o2.curregen, 0) or 0
	local o2Demand = orgNumber(org, "losing_oxy", 0)
	if o2Demand > 0 and org.lungsfunction ~= false and org.respiratoryArrest ~= true and o2Regen < o2Demand and not org.holdingbreath then
		local deficit = math.Clamp(1 - o2Regen / o2Demand, 0, 1)
		add(effects, "bradypnea", "bradyapnea", highRank(deficit, {0.1, 0.3, 0.55, 0.8}), "bad", 34, math.floor(deficit * 100) .. "%")
	end
	local slowBreathing = math.Clamp(orgNumber(org, "bradyapnea", 0), 0, 1)
	if slowBreathing > 0.05 and org.respiratoryArrest ~= true and org.lungsfunction ~= false then
		local slowLevel = highRank(slowBreathing, {0.05, 0.3, 0.6, 0.85})
		local existing
		for _, effect in ipairs(effects) do if effect.name == "bradypnea" then existing = effect break end end
		if existing then
			existing.level = math.max(existing.level, slowLevel)
		else
			add(effects, "bradypnea", "bradyapnea", slowLevel, "bad", 34, math.floor(slowBreathing * 100) .. "%")
		end
	end
	local pneumothorax, hemothorax = orgNumber(org, "pneumothorax", 0), orgNumber(org, "hemothorax", 0)
	local tamponade = orgNumber(org, "cardiacTamponade", 0)
	local lungWater, pneumonia = orgNumber(org, "lungWater", 0), orgNumber(org, "pneumonia", 0)
	local thorax = math.max(pneumothorax, hemothorax, tamponade, lungWater, pneumonia)
	if thorax > 0.01 then
		local kind
		if pneumonia >= thorax then
			kind = "pneumonia"
		elseif lungWater >= thorax then
			kind = "lungwater"
		elseif pneumothorax > 0.05 and hemothorax > 0.05 then
			kind = "hemopneumothorax"
		elseif tamponade >= pneumothorax and tamponade >= hemothorax then
			kind = "tamponade"
		elseif hemothorax > pneumothorax then
			kind = "hemothorax"
		else
			kind = "pneumothorax"
		end
		local pleural = hg.MoodlePleuralTexts[kind]
		local severity = kind == "tamponade" and tamponade or kind == "pneumothorax" and pneumothorax or kind == "pneumonia" and pneumonia or kind == "lungwater" and lungWater or thorax
		local level = highRank(severity, pleural.thresholds)
		local text = pleural[math.max(level, 1)]
		add(effects, "thorax", "superthorax", level, "bad", 35, math.floor(severity * 100) .. "%", text.title, text.description)
	end
	if org.lungsfunction == false or org.respiratoryArrest == true then add(effects, "respiratory_arrest", "nolungs", 4, "bad", -90) end

	local jawBroken = orgNumber(org, "jaw", 0) >= 1
	local jawDislocated = org.jawdislocation == true or org.jawdislocated == true
	if jawBroken or jawDislocated then
		add(effects, "dislocated_jaw", "dislocatedjaw", jawBroken and 4 or 2, "bad", 54)
	end

	local heart, trachea = orgNumber(org, "heart", 0), orgNumber(org, "trachea", 0)
	local liver, gut = orgNumber(org, "liver", 0), orgNumber(org, "gut", 0)
	local lungL, lungR = tableNumber(org, "lungsL", 1, 0), tableNumber(org, "lungsR", 1, 0)
	local flank = orgNumber(org, "flank", 0)
	local organThreat = math.max(
		math.Clamp((heart - 0.5) / 0.5, 0, 1),
		math.Clamp((trachea - 0.5) / 0.5, 0, 1),
		math.Clamp((math.max(lungL, lungR) - 0.7) / 0.3, 0, 1) * 0.75,
		(lungL >= 0.8 and lungR >= 0.8) and 1 or 0,
		math.Clamp((liver - 0.7) / 0.3, 0, 1) * 0.75,
		math.Clamp((flank - 0.7) / 0.3, 0, 1) * 0.6,
		math.Clamp((gut - 0.8) / 0.2, 0, 1) * 0.5,
		orgNumber(org, "hepaticFailure", 0),
		orgNumber(org, "acidosis", 0),
		orgNumber(org, "alkalosis", 0),
		orgNumber(org, "rhabdo", 0) * 0.8,
		orgNumber(org, "hyperkalemia", 0),
		orgNumber(org, "renalFailure", 0) * 0.8,
		orgNumber(org, "peritonitis", 0) * 0.8,
		orgNumber(org, "uremia", 0) * 0.8
	)
	if organThreat >= 0.25 then
		local level = highRank(organThreat, {0.25, 0.5, 0.75, 0.95})
		local combatLevel = (heart >= 1 or trachea >= 1 or (lungL >= 1 and lungR >= 1)) and 5 or level
		add(effects, "organ_damage", "combat" .. combatLevel, level, "bad", 55)
	end

	local spine1, spine2, spine3 = orgNumber(org, "spine1", 0), orgNumber(org, "spine2", 0), orgNumber(org, "spine3", 0)
	if spine1 >= 0.95 or spine2 >= 0.95 or spine3 >= 0.95 then
		add(effects, "spine_break", "spinebreak", (spine2 >= 0.95 or spine3 >= 0.95) and 4 or 3, "bad", 56)
	end

	local temperature = orgNumber(org, "temperature", 36.7)
	if temperature >= 40 then
		add(effects, "temperature", "veryhot", 4, "bad", 36, math.Round(temperature, 1) .. " C")
	elseif temperature > 37.5 then
		add(effects, "temperature", "heated", temperature >= 39.3 and 3 or temperature >= 38.4 and 2 or 1, "bad", 36, math.Round(temperature, 1) .. " C")
	elseif temperature < 36 then
		local level = temperature < 31 and 4 or temperature < 33 and 3 or temperature < 35 and 2 or 1
		add(effects, "temperature", level >= 3 and "cold2" or "cold1", level, "bad", 36, math.Round(temperature, 1) .. " C")
	end

	local consciousness = orgNumber(org, "consciousness", 1)
	if consciousness < 0.9 then
		local level = lowRank(consciousness, {0.9, 0.75, 0.5, 0.25})
		if org.otrub == true then level = 4 end
		add(effects, "consciousness", level == 4 and "otrub" or "sleepy" .. level, level, "bad", 37, math.floor(consciousness * 100) .. "%")
	end
	local shock = orgNumber(org, "shock", 0)
	if shock > 10 then add(effects, "shock", "shock", highRank(shock, {10, 20, 30, 40}), "bad", 38, math.floor(shock)) end
	if org.seizureActive == true then add(effects, "seizure", "seizureing", 4, "bad", -80) end
	local internalBleed = orgNumber(org, "internalBleed", 0)
	local complication = orgNumber(org, "internalBleedComplication", 0)
	if internalBleed > 0.05 then
		local level = highRank(internalBleed, {0.05, 1.5, 5, 10})
		if thorax > 0.01 or complication > 0.01 then level = math.max(level, 3) end
		if hemothorax >= 0.5 or complication >= 0.65 then level = 4 end
		add(effects, "internal_bleed", "internalbleed", level, "bad", 39, math.Round(internalBleed, 2))
	end

	local tinnitusTime = math.max(number(ply.tinnitus, 0) - CurTime(), 0)
	local temporalDamage = orgNumber(org, "brainTemporal", 0)
	if tinnitusTime > 0 or temporalDamage > 0.1 then
		local tinnitusSeverity = math.max(math.Clamp(tinnitusTime / 40, 0, 1), math.Clamp(temporalDamage, 0, 1))
		add(effects, "tinnitus", "tinitus", highRank(tinnitusSeverity, {0.01, 0.25, 0.5, 0.75}), "bad", 41)
		if tinnitusTime >= 20 or temporalDamage >= 0.75 then
			add(effects, "deaf", "deaf", (tinnitusTime >= 40 or temporalDamage >= 1) and 4 or 3, "bad", 42)
		end
	end

	local weight = orgNumber(org, "weight", 0)
	if ply == LocalPlayer() and ply:Alive() and hg.GetCarryWeight then weight = hg.GetCarryWeight(ply) end
	local maxWeight = math.max(orgNumber(org, "maxweight", 60), 1)
	local weightFraction = weight / maxWeight
	if weightFraction > 0.5 then add(effects, "encumbered", "encumbered", highRank(weightFraction, {0.5, 0.7, 0.85, 0.95}), "bad", 60, math.floor(weightFraction * 100) .. "%") end
	local acidosis, alkalosis = orgNumber(org, "acidosis", 0), orgNumber(org, "alkalosis", 0)
	local acidBase = math.max(acidosis, alkalosis)
	if acidBase > 0.05 then
		local texts = alkalosis > acidosis and hg.MoodleAlkalosisTexts or hg.MoodleAcidosisTexts
		local level = highRank(acidBase, {0.05, 0.3, 0.6, 0.85})
		local text = texts[level]
		add(effects, "acidbase", "nausea", level, "bad", 43, string.format("pH %.2f", orgNumber(org, "bloodph", 7.4)), text.title, text.description)
	end

	local tourniqueted = getTourniquetedLimbs(ply)
	local amputations, untreatedAmputation = 0, false
	for _, limb in ipairs(limbKeys) do
		if org[limb .. "amputated"] == true then
			amputations = amputations + 1
			if not tourniqueted[limb] then untreatedAmputation = true end
		end
	end
	if amputations > 0 then add(effects, "amputated", "amputated", untreatedAmputation and 4 or 3, "bad", -70, amputations) end

	local concussion = orgNumber(org, "concussion", 0)
	if concussion > 0.1 then add(effects, "concussion", "concussion", highRank(concussion, {0.1, 0.25, 0.5, 0.75}), "bad", 44, math.floor(concussion * 100) .. "%") end
	local brain = orgNumber(org, "brain", 0)
	if brain > 0.01 then
		if brain >= hg.organism.BRAIN_COMA then
			add(effects, "brain_dying", "dranbamage", 4, "bad", -85, math.floor(brain * 100) .. "%")
		else
			local level = highRank(brain, {0.01, 0.1, 0.18, 0.25})
			add(effects, "brain_damage", "dranbamage", level, "bad", 45, math.floor(brain * 100) .. "%")
		end
	end
	local ischemia, transfusionShock = orgNumber(org, "ischemia", 0), orgNumber(org, "hemotransfusionshock", 0)
	local infection = orgNumber(org, "infection", 0)
	local leukopenia = orgNumber(org, "leukopenia", 0)
	if ischemia > 0.1 or transfusionShock > 0.1 or infection > 0.15 or leukopenia > 0.3 then
		local level = math.max(math.min(highRank(ischemia, {0.1, 0.5, 1, 1.5}), 3), (infection > 0.15 or leukopenia > 0.3) and 1 or 0)
		if transfusionShock > 0.1 then level = math.max(level, transfusionShock >= 0.6 and 3 or 2) end
		if orgNumber(org, "septicShock", 0) > 0 then level = 4 end
		local severity = math.max(ischemia, transfusionShock, infection, leukopenia)
		add(effects, "sepsis", "sepsis", level, "bad", 46, math.floor(severity * 100) .. "%")
	end

	local adrenaline = orgNumber(org, "adrenaline", 0)
	if adrenaline > 0.3 then add(effects, "adrenaline", "adrenaline", highRank(adrenaline, {0.3, 0.8, 1.5, 2.1}), "good", 11, math.Round(adrenaline, 1)) end
	local panic = orgNumber(org, "panicattack", 0)
	if panic > 0.03 then add(effects, "panic", "panic", highRank(panic, {0.03, 0.35, 0.6, 0.85}), "bad", 12, math.floor(panic * 100) .. "%") end
	local anger = math.Clamp(orgNumber(org, "anger", 0), 0, 1)
	if anger > 0.01 then
		add(effects, "anger", "anger", math.ceil(anger * 4), "good", 14, math.floor(anger * 100) .. "%")
	end
	local zerlkers = orgNumber(org, "zerlkers", 0)
	if zerlkers > 0 then
		-- A second concurrent dose is the Zerlkers overdose threshold. Keep the
		-- dedicated icon, but immediately swap it onto the bad moodle backing.
		local zerlkersOverdose = orgNumber(org, "zerlkersOverdose", 0)
		local mood = (zerlkers >= 2 or zerlkersOverdose > 0) and "bad" or "good"
		add(effects, "zerlked", "zerlked", math.Clamp(math.ceil(zerlkers * 4), 1, 4), mood, 10.5, math.ceil(zerlkers * 120) .. "s")
	end
	local armorCount = countEntries(ply:GetNetVar("Armor", {}) or {})
	if armorCount > 0 then add(effects, "armored", "armored", armorCount >= 2 and 4 or 2, "good", 16, armorCount) end

	table.sort(effects, function(a, b)
		if a.priority == b.priority then return a.name < b.name end
		return a.priority < b.priority
	end)
	return effects
end

local nilguyLevels = {healthy = 1, hurt = 1, wounded = 2, critical = 3, softcrit = 4, hardcrit = 4}
local nilguyStatus = {
	healthy = "You feel alright.",
	hurt = "You are hurt, but still on your feet.",
	wounded = "You are badly wounded.",
	critical = "Your body is failing. You need help soon.",
	softcrit = "You are dying and can barely stay conscious.",
	hardcrit = "You are one breath from death.",
}
local nilguyPoolLabels = {brute = "Brute", burn = "Burn", toxin = "Toxin", oxy = "Oxygen"}

local function nilguyLimbReasons(org, kind)
	local SoftTissue = hg.SoftTissue
	if not SoftTissue then return {} end

	local found = {}
	for _, limb in ipairs(SoftTissue.LIMBS) do
		local value = SoftTissue.Get(org, kind, limb)
		local key = SoftTissue.GetSeverityKey(value)
		if key then
			found[#found + 1] = {value = value, text = string.lower(SoftTissue.LIMB_NAMES[limb]) .. " " .. SoftTissue.Config.wording[kind][key]}
		end
	end
	table.sort(found, function(a, b) return a.value > b.value end)

	local reasons = {}
	for index = 1, math.min(#found, 3) do reasons[index] = found[index].text end

	return reasons
end

local function nilguyPoolReasons(ply, org, state, pool)
	if pool == "brute" or pool == "burn" then
		local reasons = nilguyLimbReasons(org, pool)
		if pool == "burn" then
			if ply:IsOnFire() then table.insert(reasons, 1, "you are on fire") end
			local temperature = orgNumber(org, "temperature", 36.7)
			local config = hg.SimpleHealth.Config.temperature
			if temperature < config.coldStart then reasons[#reasons + 1] = "freezing cold" end
			if temperature > config.heatStart then reasons[#reasons + 1] = "overheating" end
		end

		return reasons
	end

	local config = hg.SimpleHealth.Config
	local reasons = {}
	if pool == "toxin" then
		local toxinConfig = config.toxin
		if orgNumber(org, "analgesia") > toxinConfig.opioidSafeDose or orgNumber(org, "painkiller") > toxinConfig.painkillerSafeDose
			or orgNumber(org, "tranquilizer") > toxinConfig.tranquilizerSafeDose then
			reasons[#reasons + 1] = "drug overdose"
		end
		if orgNumber(org, "poison2") > 0 or orgNumber(org, "poison4") > 0 then reasons[#reasons + 1] = "poison in your blood" end
		if #reasons == 0 and state.toxin > 0 then reasons[1] = "toxins in your blood" end
	else
		if state.countdownEnd > CurTime() then reasons[#reasons + 1] = "death countdown running" end
		if orgNumber(org, "blood", 5000) < config.effects.bloodStart then reasons[#reasons + 1] = "low blood volume" end
		if o2Value(org) < o2Maximum(org) * 0.7 then reasons[#reasons + 1] = "not enough air" end
		if #reasons == 0 and state.oxy > 0 then reasons[1] = "oxygen starvation" end
	end

	return reasons
end

local function buildNilguyEffect(ply, org, force)
	local SimpleHealth = hg.SimpleHealth
	if not SimpleHealth then return end
	if not force and (not SimpleHealth.NilguyMoodle or not SimpleHealth.NilguyMoodle:GetBool() or SimpleHealth.IsFurryFace(ply)) then return end
	if not force and org and org.otrub then return end

	local state = SimpleHealth.GetLocalState()
	if not state then return end

	local key = SimpleHealth.GetFaceKey(state, true)
	local pale = SimpleHealth.IsFacePale()
	local bad = key ~= "healthy" or pale
	local description = nilguyStatus[key]
	if pale then description = description .. " You look pale from blood loss." end

	local dominant = SimpleHealth.GetDominantPool(state)
	if dominant then description = description .. " Mostly " .. string.lower(nilguyPoolLabels[dominant]) .. " damage." end

	local lines = {description, "", "Health " .. math.floor(SimpleHealth.GetHealth(state)) .. " / " .. SimpleHealth.Config.maxHealth}
	for _, pool in ipairs(SimpleHealth.POOLS) do
		local value = state[pool] or 0
		lines[#lines + 1] = nilguyPoolLabels[pool] .. " " .. math.floor(value)
		if value > 0 then
			local reasons = nilguyPoolReasons(ply, org, state, pool)
			if #reasons > 0 then lines[#lines + 1] = "  " .. table.concat(reasons, ", ") end
		end
	end

	return {
		name = "nilguy",
		level = nilguyLevels[key],
		mood = bad and "bad" or "good",
		priority = 0,
		title = SimpleHealth.FaceTitles[key],
		description = description,
		tooltipLines = lines,
		faceMaterial = SimpleHealth.GetFaceMaterial(pale and key .. "_pale" or key) or SimpleHealth.GetFaceMaterial(key),
	}
end

local function drawGlowingRageText(text, font, x, y)
	local glowPulse = 0.75 + math.abs(math.sin(CurTime() * 4)) * 0.25
	local maxRadius = math.max(1, math.floor(ui(4)))
	for radius = maxRadius, 1, -1 do
		local glow = Color(255, 0, 0, (maxRadius - radius + 1) * 14 * glowPulse)
		draw.SimpleText(text, font, x - radius, y, glow, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
		draw.SimpleText(text, font, x + radius, y, glow, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
		draw.SimpleText(text, font, x, y - radius, glow, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
		draw.SimpleText(text, font, x, y + radius, glow, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
	end
	draw.SimpleText(text, font, x, y, Color(255, 70, 70), TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
end

local pendingTooltip

local function drawTooltip(effect, pos, mx, my, berserkActive, ox, oy)
	if not effect or not pos or not mx or (mx == 0 and my == 0) then return end
	ox, oy = ox or 0, oy or 0

	local rageActive = effect.name == "rage"
	local tooltipMood = effect.mood
	local tooltipLevel = effect.level
	local textData = effect.sharedMoodle3Text or moodleTexts[effect.name] or {}
	local textLevels = textData[tooltipMood] or textData.levels
	local levelText = rageActive and textData.fixed or textLevels and textLevels[tooltipLevel] or nil
	local title = effect.title or levelText and levelText.title or effect.name
	local description = effect.description or levelText and levelText.description or "An active condition is affecting you."
	local descriptionLines = effect.tooltipLines or rageActive and levelText and levelText.descriptionLines or {description}
	local details = not rageActive and not effect.tooltipLines and "Severity " .. tooltipLevel .. " of 4" or nil
	if details and effect.value ~= nil then details = details .. " - " .. tostring(effect.value) end

	local titleFont = "HG_MoodleTitle"
	local descriptionFont = rageActive and "HG_MoodleRageText" or "HG_MoodleText"
	local descriptionLineSpacing = rageActive and ui(1) or 0
	surface.SetFont(titleFont)
	local titleWidth, titleHeight = surface.GetTextSize(title)
	surface.SetFont(descriptionFont)
	local descriptionWidth, descriptionHeight = 0, 0
	local descriptionHeights = {}
	for index, line in ipairs(descriptionLines) do
		local width, height = surface.GetTextSize(line)
		descriptionWidth = math.max(descriptionWidth, width)
		descriptionHeight = descriptionHeight + height
		descriptionHeights[index] = height
	end
	descriptionHeight = descriptionHeight + math.max(#descriptionLines - 1, 0) * descriptionLineSpacing
	local detailsWidth, detailsHeight = 0, 0
	if details then
		surface.SetFont("HG_MoodleText")
		detailsWidth, detailsHeight = surface.GetTextSize(details)
	end

	local padding, lineSpacing = ui(10), ui(4)
	local totalWidth = math.max(titleWidth, descriptionWidth, detailsWidth) + padding * 2
	local totalHeight = titleHeight + lineSpacing + descriptionHeight + (details and lineSpacing + detailsHeight or 0) + padding * 2
	local baseX = pos.x + pos.size * 0.5 - totalWidth * 0.5
	local baseY = pos.y - totalHeight - ui(12)
	local centerX, centerY = pos.x + pos.size * 0.5, pos.y - totalHeight * 0.5 - ui(12)
	local parallaxX = math.Clamp((mx - centerX) * 0.1, -ui(15), ui(15))
	local parallaxY = math.Clamp((my - centerY) * 0.1, -ui(15), ui(15))
	local tooltipX = math.Clamp(baseX + parallaxX, ui(10) - ox, ScrW() - totalWidth - ui(10) - ox)
	local tooltipY = math.Clamp(baseY + parallaxY, ui(10) - oy, ScrH() - totalHeight - ui(10) - oy)
	if tooltipY + totalHeight > pos.y and tooltipY < pos.y + pos.size then
		tooltipY = math.Clamp(pos.y + pos.size + ui(12), ui(10) - oy, ScrH() - totalHeight - ui(10) - oy)
	end

	surface.SetDrawColor(25, 25, 35, 240)
	surface.DrawRect(tooltipX, tooltipY, totalWidth, totalHeight)
	local outline = tooltipMood == "good" and Color(90, 220, 120, 255) or Color(255, 50, 50, 255)
	surface.SetDrawColor(outline.r, outline.g, outline.b, outline.a)
	surface.DrawOutlinedRect(tooltipX, tooltipY, totalWidth, totalHeight)
	local textX, textY = tooltipX + padding, tooltipY + padding
	draw.SimpleText(title, titleFont, textX, textY, color_white, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
	textY = textY + titleHeight + lineSpacing
	for index, line in ipairs(descriptionLines) do
		if rageActive then
			drawGlowingRageText(line, descriptionFont, textX, textY)
		else
			draw.SimpleText(line, descriptionFont, textX, textY, Color(200, 200, 200), TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
		end
		textY = textY + descriptionHeights[index] + descriptionLineSpacing
	end
	textY = textY - descriptionLineSpacing
	if details then
		textY = textY + lineSpacing
		draw.SimpleText(details, "HG_MoodleText", textX, textY, outline, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
	end
end

local function drawMoodle3Severity(x, y, size, effect, age)
	local nilguy = effect.name == "nilguy"
	local exempt = effect.name == "full" or effect.name == "happy" or nilguy and effect.mood == "good"
	local severe = not exempt and effect.level >= 3
	local severity = not exempt and (nilguy and math.Clamp(effect.level / 4, 0.25, 1) or math.Clamp((effect.level - 1) / 3, 0, 1)) or 0
	local fadeIn = math.Clamp((age or 0) * 0.8, 0, 1)
	local pulse = 0.85 + math.sin(CurTime() * 2.5) * 0.15
	local gradient = getMoodle3Material("SeverityGradient")
	if gradient and severity > 0 then
		surface.SetMaterial(gradient)
		surface.SetDrawColor(255, 45, 35, math.floor((25 + 155 * severity) * fadeIn * pulse))
		local inset = ui(1)
		surface.DrawTexturedRect(x + inset, y + inset, size - inset * 2, size - inset * 2)
	end

	local border = Color(255, math.floor(255 - 205 * severity), math.floor(255 - 215 * severity), 255)
	surface.SetDrawColor(border.r, border.g, border.b, border.a)
	hg.DrawOutline(x, y, size, size, math.max(1, ui(1.5)))
	if severe then
		local alert = getMoodle3Material("moodlealert")
		if alert then
			surface.SetMaterial(alert)
			surface.SetDrawColor(255, 255, 255, math.floor(220 * fadeIn * pulse))
			surface.DrawTexturedRect(x, y - size, size, size)
		end
	end
end

local function clearMoodleDrawState()
	moodlePositions = {}
	hover.index = nil
end

-- cl_berserk.lua derives this intensity from the music station time and its
-- configured BPM. Normalize it so the HUD follows that beat without keeping a
-- second clock that could drift away from the rest of the berserk effects.
local function getBerserkBeatPulse()
	if not hg then return 0 end

	local intensity = number(hg.berserkIntensity, 0)
	local maximum = number(hg.berserkClamped, 0) * 2
	if intensity ~= intensity or maximum ~= maximum or maximum <= 0.001 then return 0 end

	return math.Clamp((intensity / maximum - 0.15) / 0.85, 0, 1)
end

local function drawMoodles()
	if not enabled:GetBool() or (HUD and HUD.enabled == false) then
		clearMoodleDrawState()
		return
	end

	local ply = LocalPlayer()
	if not IsValid(ply) then
		clearMoodleDrawState()
		return
	end
	if not ply:Alive() then
		clearMoodleDrawState()
		local simple = GetConVar("hg_simplehealth")
		if simple and simple:GetInt() > 0 then return end
		local hudScale = hg.HudEdit and hg.HudEdit.Scale("moodles") or 1
		local size = (HUD and HUD.status_effects_size or 62) * uiScale() * hudScale
		local edgeMargin = ui(16)
		local x, y = edgeMargin, ScrH() - edgeMargin - size
		local deceased = {name = "deceased", level = 4, mood = "bad"}
		drawMoodle3Severity(x, y, size, deceased, 1)
		local icon = getMoodle3Material("deceased")
		if icon then
			surface.SetMaterial(icon)
			surface.SetDrawColor(255, 255, 255, 255)
			local inset = ui(2)
			surface.DrawTexturedRect(x + inset, y + inset, size - inset * 2, size - inset * 2)
		end
		return
	end

	local org = ply.new_organism or ply.organism
	if not istable(org) or org.alive == false then
		clearMoodleDrawState()
		return
	end

	local berserkActive = org.berserkActive2 == true
	local effects, now = buildEffects(ply, org), CurTime()
	local supported = {}
	for _, effect in ipairs(effects) do
		if effect.name == "rage" or getMoodle3Icon(effect) then supported[#supported + 1] = effect end
	end
	effects = mergeMoodle3Effects(supported)
	table.sort(effects, function(a, b)
		local aScore = (a.mood == "bad" and 100 or 0) + (a.level or 0) * 10
		local bScore = (b.mood == "bad" and 100 or 0) + (b.level or 0) * 10
		if aScore == bScore then
			if a.priority == b.priority then return a.name < b.name end
			return a.priority < b.priority
		end
		return aScore > bScore
	end)
	local nilguy = buildNilguyEffect(ply, org)
	if nilguy then table.insert(effects, 1, nilguy) end
	local active = {}
	for _, effect in ipairs(effects) do
		active[effect.name] = true
		if not appearances[effect.name] or lastLevels[effect.name] ~= effect.level then appearances[effect.name] = now end
		lastLevels[effect.name] = effect.level
	end
	for name in pairs(appearances) do
		if not active[name] then appearances[name], lastLevels[name] = nil, nil end
	end

	local hudScale = hg.HudEdit and hg.HudEdit.Scale("moodles") or 1
	local baseSize = (HUD and HUD.status_effects_size or 62) * uiScale() * hudScale
	local spacing = math.max((HUD and HUD.status_effects_spacing or 59) * uiScale() * hudScale, baseSize + ui(4))
	local gap = spacing - baseSize
	local edgeMargin = ui(16)
	local rowMargin = edgeMargin
	local rawPositions = {}
	local nextX = edgeMargin
	local rightEdge = ScrW() - edgeMargin
	for index, effect in ipairs(effects) do
		local effectSize = baseSize
		if nextX + effectSize > rightEdge and #rawPositions > 0 then
			nextX = edgeMargin
			rowMargin = rowMargin + effectSize + gap
		end
		rawPositions[#rawPositions + 1] = {
			x = nextX,
			y = ScrH() - rowMargin - effectSize,
			size = effectSize,
			effect = effect,
		}
		nextX = nextX + effectSize + gap
	end
	effects = {}
	for index, pos in ipairs(rawPositions) do effects[index] = pos.effect end

	local editX, editY = 0, 0
	if hg.HudEdit then
		if hg.HudEdit.Limit and #rawPositions > 0 then
			local left, top, right, bottom = math.huge, math.huge, -math.huge, -math.huge
			for _, pos in ipairs(rawPositions) do
				left, top = math.min(left, pos.x), math.min(top, pos.y)
				right, bottom = math.max(right, pos.x + pos.size), math.max(bottom, pos.y + pos.size)
			end
			hg.HudEdit.Limit("moodles", ui(10) - left, ui(10) - top, ScrW() - ui(10) - right, ScrH() - bottom)
		end
		editX, editY = hg.HudEdit.Offset("moodles")
	end
	local mx, my = gui.MousePos()
	local hoveredIndex = nil
	if mx and my and not (mx == 0 and my == 0) then
		mx, my = mx - editX, my - editY
		for index, pos in ipairs(rawPositions) do
			if mx >= pos.x and mx <= pos.x + pos.size and my >= pos.y and my <= pos.y + pos.size then
				hoveredIndex = index
				break
			end
		end
	end
	hover.index = hoveredIndex
	hover.scale = Lerp(0.2, hover.scale, hoveredIndex and 1.35 or 1)

	local mouseOffsetX, mouseOffsetY = 0, 0
	if hoveredIndex then
		local hovered = rawPositions[hoveredIndex]
		mouseOffsetX = math.Clamp((mx - hovered.x - hovered.size * 0.5) * 0.15, -ui(30), ui(30))
		mouseOffsetY = math.Clamp((my - hovered.y - hovered.size * 0.5) * 0.15, -ui(30), ui(30))
	end

	local pain = orgNumber(org, "pain", 0)
	local painShakeX, painShakeY = 0, 0
	if pain > 20 then
		local intensity = math.min((pain - 20) / 80, 1) * ui(5)
		painShakeX = math.sin(now * 120) * intensity * 0.8 + math.sin(now * 70) * intensity * 0.4
		painShakeY = math.cos(now * 2) * intensity * 0.8 + math.cos(now * 2.4) * intensity * 0.4
	end

	local berserkBeat = berserkActive and getBerserkBeatPulse() or 0
	local berserkKick = berserkBeat * berserkBeat

	moodlePositions = {}
	for index, pos in ipairs(rawPositions) do
		local effect = pos.effect
		local size = pos.size
		-- Rage is also a moodle: let it receive the berserk crack/distortion
		-- treatment so the effect remains visible even when it is the only one.
		local distortThis = berserkActive
		local scale, offsetX, offsetY = 1, 0, 0
		local repelX, repelY = 0, 0

		if hoveredIndex then
			local distanceIndex = index - hoveredIndex
			if distanceIndex == 0 then
				scale, offsetX, offsetY = hover.scale, mouseOffsetX, mouseOffsetY
			else
				local hovered = rawPositions[hoveredIndex]
				local dx, dy = pos.x - hovered.x, pos.y - hovered.y
				local distance = math.sqrt(dx * dx + dy * dy)
				if distance > 0 then
					local strength = (hover.scale - 1) * size * 0.8 / (1 + math.abs(distanceIndex) * 0.3)
					repelX, repelY = dx / distance * strength, dy / distance * strength * 0.5
				end
			end
		end

		local age = now - (appearances[effect.name] or now)
		local appearanceShake = 0
		if age < 1.5 then
			local easeOut = (1 - age / 1.5) ^ 3
			appearanceShake = math.sin(age * 18) * easeOut * ui(30)
		end

		local beatShakeX, beatShakeY = 0, 0
		if distortThis then
			beatShakeX = math.sin(now * 75 + index * 2.3) * berserkKick * ui(6)
			beatShakeY = -berserkKick * ui(5) + math.cos(now * 63 + index * 1.7) * berserkKick * ui(3)
		end

		local finalX = pos.x + repelX + appearanceShake + painShakeX + beatShakeX
		local finalY = pos.y + repelY + painShakeY + beatShakeY
		local drawSize = size * scale * (1 + berserkKick * 0.1)
		local drawX = math.Clamp(finalX - (drawSize - size) * 0.5, ui(10), ScrW() - drawSize - ui(10))
		local drawY = math.Clamp(finalY - (drawSize - size) * 0.5, ui(10), ScrH() - drawSize - ui(10))
		drawMoodle3Severity(drawX, drawY, drawSize, effect, age)
		-- Berserk is Moodle 3's anger level 5: retain each moodle's frame and
		-- severity, but replace every active symbol except its own rage moodle
		-- with the break marker.
		local icon = effect.faceMaterial or effect.name == "zerlked" and getMoodle3Material("zerlked") or (berserkActive and effect.name ~= "rage" and getMoodle3Material("moodlebreak") or getMoodle3Icon(effect))
		if effect.faceMaterial then offsetX = offsetX + (hg.SimpleHealth.GetFaceShake(drawSize)) end
		if icon then
			surface.SetMaterial(icon)
			local inset = ui(2)
			local iconSize = drawSize - inset * 2
			surface.SetDrawColor(255, 255, 255, 255)
			surface.DrawTexturedRect(drawX + inset + offsetX, drawY + inset + offsetY, iconSize, iconSize)
		end

		moodlePositions[index] = {x = drawX, y = drawY, size = drawSize, effect = effect}
	end

	if hg.HudEdit and #moodlePositions > 0 then
		local ox, oy = editX, editY
		local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
		for _, pos in ipairs(moodlePositions) do
			minX, minY = math.min(minX, pos.x), math.min(minY, pos.y)
			maxX, maxY = math.max(maxX, pos.x + pos.size), math.max(maxY, pos.y + pos.size)
		end
		hg.HudEdit.Rect("moodles", minX + ox, minY + oy, maxX - minX, maxY - minY)
	end

	if hoveredIndex then
		local pos = moodlePositions[hoveredIndex]
		pendingTooltip = {effect = effects[hoveredIndex], pos = {x = pos.x + editX, y = pos.y + editY, size = pos.size}, mx = mx + editX, my = my + editY, berserk = berserkActive}
	end
end

function hg.DrawNilguyTooltip(x, y, size)
	local ply = LocalPlayer()
	if not IsValid(ply) or not ply:Alive() then return end

	local mx, my = gui.MousePos()
	if not mx or (mx == 0 and my == 0) then return end
	if mx < x or mx > x + size or my < y or my > y + size then return end

	local org = ply.new_organism or ply.organism
	if not istable(org) then return end

	local effect = buildNilguyEffect(ply, org, true)
	if effect then drawTooltip(effect, {x = x, y = y, size = size}, mx, my, false) end
end

local function drawMoodlesFaded()
	if hg.MoodleBase and hg.MoodleBase.Enabled() then
		if hg.HudEdit and hg.HudEdit.limits then hg.HudEdit.limits.moodles = nil end
		clearMoodleDrawState()
		return
	end

	if not enabled.GetBool() then
		clearMoodleDrawState()
		return
	end

	local alpha = hg.DeathHUDAlpha and hg.DeathHUDAlpha() or 1
	if alpha <= 0 then return end

	surface.SetAlphaMultiplier(alpha)
	pendingTooltip = nil
	local pushed = hg.HudEdit and hg.HudEdit.PushOffset("moodles")
	local ok, err = pcall(drawMoodles)
	if pushed then hg.HudEdit.PopOffset(pushed) end
	local tip = pendingTooltip
	pendingTooltip = nil
	if ok and tip then ok, err = pcall(drawTooltip, tip.effect, tip.pos, tip.mx, tip.my, tip.berserk) end
	surface.SetAlphaMultiplier(1)
	if not ok then ErrorNoHalt(err, "\n") end
end

hook.Add("HUDPaint", "HG_NormalMoodles", drawMoodlesFaded)

hook.Add("HG_DeathOverlayHUD", "HG_NormalMoodles", function()
	local ply = LocalPlayer()
	if IsValid(ply) and not ply:Alive() then drawMoodlesFaded() end
end)
