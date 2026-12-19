hg = hg or {}
hg.ChatLog = hg.ChatLog or {}

local ChatLog = hg.ChatLog

ChatLog.RANGE_NEAR = 450
ChatLog.RANGE_TALK = 900
ChatLog.RANGE_YELL = 1800
ChatLog.RANGE_SCREAM = 3000
ChatLog.RANGE_GUNSHOT = 6000
ChatLog.RANGE_SWING = 170
ChatLog.NET_ID_BITS = 6
ChatLog.NET_ARG_BITS = 5

local NEAR = ChatLog.RANGE_NEAR
local TALK = ChatLog.RANGE_TALK
local YELL = ChatLog.RANGE_YELL
local SCREAM = ChatLog.RANGE_SCREAM
local GUNSHOT = ChatLog.RANGE_GUNSHOT
local SWING = ChatLog.RANGE_SWING

ChatLog.Events = {
	{key = "scream", obvious = true, range = SCREAM, cooldown = 1.5, seen = {"{a} screams in pain!", "{a} lets out a scream of pain!", "{a} shrieks in agony!", "{a} howls in pain!"}, heard = {"You hear a scream {dir}.", "You hear someone shriek {dir}.", "A pained scream rings out {dir}.", "Someone howls in pain {dir}."}},
	{key = "painyell", obvious = true, range = YELL, cooldown = 1.5, seen = {"{a} yells in pain!", "{a} cries out in pain!", "{a} bellows in pain!", "{a} lets out a pained shout!"}, heard = {"You hear someone yelling in pain {dir}.", "Someone cries out in pain {dir}.", "You hear a pained shout {dir}."}},
	{key = "gasp", obvious = true, range = TALK, cooldown = 2.5, repeatEvery = 10, seen = {"{a} gasps for air!", "{a} sucks in a ragged breath!", "{a} gulps down air!", "{a} chokes in a desperate breath!"}, heard = {"You hear someone gasping {dir}.", "You hear a ragged gasp {dir}.", "Someone gulps for air {dir}."}},
	{key = "agonal", range = NEAR, cooldown = 6, repeatEvery = 45, seen = {"{a} wheezes, struggling to breathe.", "{a} rasps, barely managing a breath.", "{a} labors for every breath.", "{a} breathes in weak, shallow rattles."}, heard = {"You hear ragged breathing {dir}.", "You hear a wet rasp {dir}.", "Someone wheezes {dir}."}},
	{key = "shout", obvious = true, range = YELL, cooldown = 1, seen = {"{a} shouts!", "{a} calls out!", "{a} hollers!", "{a} bellows!"}, heard = {"You hear someone shouting {dir}.", "Someone calls out {dir}.", "A voice hollers {dir}."}},
	{key = "fallscream", obvious = true, range = SCREAM, cooldown = 3, seen = {"{a} screams as they fall!", "{a} yelps as they tumble!", "{a} cries out as they go down!", "{a} shrieks as they topple!"}, heard = {"You hear a scream {dir}.", "You hear a cry cut short {dir}.", "Someone yelps {dir}."}},
	{key = "punch", obvious = true, range = TALK, cooldown = 0.4, targeted = true, located = {"{a} punches you in the {part}!", "{a} slugs you in the {part}!", "{a} drives a fist into your {part}!"}, seen = {"{a} punches {t}!", "{a} slugs {t}!", "{a} socks {t}!", "{a} lands a punch on {t}!", "{a} drives a fist into {t}!"}, heard = {"You hear scuffling {dir}.", "You hear fists land {dir}.", "You hear a scuffle {dir}."}},
	{key = "strike", obvious = true, range = TALK, cooldown = 0.4, targeted = true, located = {"{a} strikes you in the {part}!", "{a} lands a blow on your {part}!", "{a} hits you hard in the {part}!"}, seen = {"{a} strikes {t}!", "{a} lashes out at {t}!", "{a} hits {t} hard!", "{a} lands a blow on {t}!"}, heard = {"You hear scuffling {dir}.", "You hear a blow land {dir}.", "You hear a scuffle {dir}."}},
	{key = "melee", obvious = true, range = TALK, cooldown = 0.4, targeted = true, located = {"{a} hits you in the {part} with {w}!", "{a} smashes {w} into your {part}!", "{a} cracks you across the {part} with {w}!"}, seen = {"{a} hits {t} with {w}!", "{a} bashes {t} with {w}!", "{a} clubs {t} with {w}!", "{a} smashes {w} into {t}!", "{a} swings {w} into {t}!"}, heard = {"You hear scuffling {dir}.", "You hear a dull impact {dir}.", "You hear something heavy land {dir}."}},
	{key = "slash", obvious = true, range = TALK, cooldown = 0.4, targeted = true, located = {"{a} cuts your {part} with {w}!", "{a} slashes you across the {part} with {w}!", "{a} stabs {w} into your {part}!"}, seen = {"{a} slashes {t} with {w}!", "{a} cuts {t} with {w}!", "{a} hacks at {t} with {w}!", "{a} drags {w} across {t}!", "{a} carves into {t} with {w}!", "{a} stabs {t} with {w}!", "{a} stabs {w} into {t}!"}, heard = {"You hear scuffling {dir}.", "You hear a wet slash {dir}.", "You hear a blade bite {dir}."}},
	{key = "shoot", obvious = true, range = GUNSHOT, cooldown = 0.6, targeted = true, seen = {"{a} shoots {t}!", "{a} fires on {t}!", "{a} puts a round into {t}!", "{a} opens fire on {t}!", "{a} hits {t} with a shot!"}},
	{key = "gunshot", obvious = true, range = GUNSHOT, cooldown = 1.5, noOverhead = true, seen = {"{a} fires {w}!", "{a} squeezes off a shot from {w}!", "{a} lets off a round from {w}!", "{a} discharges {w}!"}, heard = {"You hear gunshots {dir}.", "A gunshot cracks out {dir}.", "Gunfire rings out {dir}.", "You hear shots fired {dir}."}},
	{key = "shove", obvious = true, range = TALK, cooldown = 0.6, targeted = true, seen = {"{a} shoves {t}!", "{a} pushes {t} hard!", "{a} slams a shoulder into {t}!", "{a} barges into {t}!"}, heard = {"You hear scuffling {dir}.", "You hear a rough shove {dir}.", "You hear a scuffle {dir}."}},
	{key = "grab", obvious = true, range = TALK, cooldown = 1, targeted = true, seen = {"{a} grabs {t}!", "{a} seizes {t}!", "{a} grapples {t}!", "{a} catches hold of {t}!"}},
	{key = "disarm", obvious = true, range = TALK, cooldown = 0.5, targeted = true, article = "the", seen = {"{a} knocks {w} out of {tp} hands!", "{a} sends {w} flying from {tp} hands!", "{a} rips {w} out of {tp} grip!", "{a} strikes {w} from {tp} hands!"}, heard = {"You hear something clatter {dir}.", "Something skitters across the floor {dir}.", "You hear something hit the ground {dir}."}},
	{key = "stunned", obvious = true, range = TALK, cooldown = 3, seen = {"{a} reels, stunned!", "{a} staggers, dazed and stunned!", "{a} is stunned!", "{a} sways, struggling to stay upright!"}, heard = {"You hear someone grunt and stagger {dir}.", "Someone staggers {dir}."}},
	{key = "fall", obvious = true, range = TALK, cooldown = 1, seen = {"{a} falls over!", "{a} topples over!", "{a} goes down hard!", "{a} loses their footing and falls!"}, heard = {"You hear a thud {dir}.", "You hear someone fall {dir}.", "Something heavy thumps down {dir}."}},
	{key = "drop", obvious = true, range = TALK, cooldown = 1, seen = {"{a} drops to the ground.", "{a} sinks to the ground.", "{a} lowers themselves to the ground."}},
	{key = "collapse", range = TALK, cooldown = 2, witness = "wentlimp", seen = {"{a} collapses and goes limp!", "{a} crumples and goes limp!", "{a} drops like a puppet with cut strings!", "{a} falls and goes limp!"}, heard = {"You hear a body hit the floor {dir}.", "You hear someone collapse {dir}.", "A body thumps to the floor {dir}."}},
	{key = "death", range = TALK, cooldown = 2, witness = "wentstill", seen = {"{a} goes completely still.", "{a} stops moving.", "{a} lies utterly still.", "{a} falls silent and still."}, heard = {"You hear a body slump to the floor {dir}.", "Something heavy slumps to the floor {dir}.", "You hear a body fall {dir}."}},
	{key = "gesture", obvious = true, range = TALK, cooldown = 1, seen = "{a} {g}."},
	{key = "surrender", obvious = true, range = TALK, cooldown = 1.5, seen = {"{a} raises their hands.", "{a} throws their hands up.", "{a} lifts their hands in surrender."}},
	{key = "kneel", obvious = true, range = TALK, cooldown = 1.5, seen = {"{a} kneels down.", "{a} drops to their knees.", "{a} sinks down onto their knees."}},
	{key = "softcrit", range = TALK, cooldown = 3, witness = "wentlimp", seen = {"{a} collapses!", "{a} gives out and collapses!", "{a} crumples to the ground!", "{a} buckles and falls!"}, heard = {"You hear a body hit the floor {dir}.", "You hear someone collapse {dir}.", "A body thumps to the floor {dir}."}},
	{key = "hardcrit", range = TALK, cooldown = 3, witness = "wentlimp", seen = {"{a} goes limp!", "{a} slumps, motionless!", "{a} sags and goes limp!", "{a} stops responding and goes limp!"}, heard = {"You hear a body slump to the floor {dir}.", "Something heavy slumps down {dir}.", "You hear a body fall {dir}."}},
	{key = "stopbreathing", range = NEAR, cooldown = 10, repeatEvery = 120, witness = "notbreathing", seen = {"{a} stops breathing!", "{a} is no longer breathing!", "{ap} breathing stops!"}},
	{key = "airgasp", obvious = true, range = TALK, cooldown = 15, repeatEvery = 45, seen = {"{a} is gasping for air!", "{a} is fighting for air!", "{a} heaves in air desperately!", "{a} gulps at the air!"}, heard = {"You hear someone gasping {dir}.", "You hear a desperate gasp {dir}.", "Someone fights for air {dir}."}},
	{key = "coughblood", obvious = true, range = TALK, cooldown = 10, repeatEvery = 30, seen = {"{a} coughs up blood!", "{a} hacks up a mouthful of blood!", "{a} spits up blood!", "{a} retches blood!"}, heard = {"You hear wet coughing {dir}.", "You hear someone choke on something wet {dir}.", "A wet, rattling cough sounds {dir}."}},
	{key = "laugh", obvious = true, range = YELL, cooldown = 4, repeatEvery = 20, seen = {"{a} laughs maniacally!", "{a} cackles wildly!", "{a} breaks into mad laughter!", "{a} giggles, unhinged!"}, heard = {"You hear someone laughing {dir}.", "Manic laughter rings out {dir}.", "You hear a wild cackle {dir}."}},
	{key = "getup", obvious = true, range = TALK, cooldown = 2, recovers = true, seen = {"{a} gets back up.", "{a} pulls themselves back up.", "{a} struggles back to their feet."}},
	{key = "wake", obvious = true, range = TALK, cooldown = 3, recovers = true, seen = {"{a} stirs and wakes up.", "{a} groans and comes to.", "{a} stirs and opens their eyes.", "{a} slowly comes around."}},
	{key = "blooddrip", obvious = true, range = NEAR, cooldown = 6, repeatEvery = 120, repeatGroup = "blood", noOverhead = true, seen = {"{ap} blood drips onto the floor.", "{ap} blood patters onto the floor.", "Blood drips from {a}.", "{ap} blood falls in slow drops."}, heard = {"You hear blood dripping {dir}.", "You hear a slow patter of drops {dir}.", "Something drips steadily {dir}."}},
	{key = "bloodpool", obvious = true, range = TALK, cooldown = 8, repeatEvery = 120, repeatGroup = "blood", noOverhead = true, seen = {"{a} is leaving a puddle of blood!", "{a} is bleeding out onto the floor!", "A pool of blood spreads beneath {a}!", "{a} is leaving a trail of blood!"}, heard = {"You hear blood splattering on the floor {dir}.", "You hear blood pooling on the floor {dir}.", "You hear a wet splatter {dir}."}},
	{key = "propimpact", range = TALK, cooldown = 0.5, world = true, heard = {"You hear something heavy crash {dir}.", "Something heavy slams down {dir}.", "You hear a loud crash {dir}.", "Something clatters violently {dir}."}},
	{key = "propflyby", range = NEAR, cooldown = 1.5, world = true, heard = {"Something whips past {dir}.", "Something flies past {dir}.", "Something rushes by {dir}.", "Something whistles past {dir}."}},
	{key = "bulletimpact", range = GUNSHOT, cooldown = 1.5, world = true, heard = {"A bullet smacks into something {dir}!", "A bullet jams into the surface {dir}!", "A bullet lands {dir}!", "A round chews into the wall {dir}!", "A bullet thuds into something {dir}!", "A bullet kicks up debris {dir}!", "A round buries itself in something {dir}!"}},
	{key = "bulletflyby", range = GUNSHOT, cooldown = 1, world = true, heard = {"A bullet cracks past {dir}!", "A bullet whizzes past {dir}!", "A round snaps past {dir}!", "A bullet zips by {dir}!", "A bullet whistles past {dir}!"}},
	{key = "swingnear", obvious = true, range = SWING, cooldown = 1.2, noOverhead = true, seen = {"{a} swings {w} right beside you!", "{a} whips {w} past you!", "{a} sweeps {w} right next to you!", "{a} slashes the air beside you with {w}!"}, heard = {"Something swishes through the air {dir}.", "Something whooshes past {dir}.", "You hear the air cut {dir}."}},
	{key = "swingfist", obvious = true, range = SWING, cooldown = 1.2, noOverhead = true, seen = {"{a} throws a punch right beside you!", "{a} swings a fist past you!", "{a} throws a wild punch beside you!", "{a} whips a fist through the air next to you!"}, heard = {"You hear a fist cut the air {dir}.", "Something swishes through the air {dir}.", "You hear a punch miss {dir}."}},
	{key = "grenaderoll", range = NEAR, cooldown = 3, world = true, heard = {"You hear something metallic rolling {dir}.", "Something metallic skitters across the floor {dir}.", "You hear metal clinking along the ground {dir}.", "Something heavy and metallic rolls {dir}."}},
	{key = "medbandage", obvious = true, range = TALK, cooldown = 2, interaction = true, seen = {"{a} bandages {tp} wounds.", "{a} wraps {tp} wounds.", "{a} binds {tp} wounds."}, self = {"{a} bandages their wounds.", "{a} wraps their wounds.", "{a} binds their wounds."}},
	{key = "medsplint", obvious = true, range = TALK, cooldown = 2, interaction = true, seen = {"{a} splints {tp} limb.", "{a} sets a splint on {tp} limb.", "{a} braces {tp} limb with a splint."}, self = {"{a} splints their limb.", "{a} sets a splint on their limb.", "{a} braces their limb with a splint."}},
	{key = "medtourniquet", obvious = true, range = TALK, cooldown = 2, interaction = true, seen = {"{a} ties a tourniquet around {tp} limb.", "{a} cinches a tourniquet onto {tp} limb.", "{a} winds a tourniquet tight around {tp} limb."}, self = {"{a} ties a tourniquet around their limb.", "{a} cinches a tourniquet onto their limb.", "{a} winds a tourniquet tight around their limb."}},
	{key = "medsuture", obvious = true, range = TALK, cooldown = 2, interaction = true, seen = {"{a} stitches {tp} wounds shut.", "{a} sutures {tp} wounds closed.", "{a} sews {tp} wounds shut."}, self = {"{a} stitches their wounds shut.", "{a} sutures their wounds closed.", "{a} sews their wounds shut."}},
	{key = "medamputate", obvious = true, range = TALK, cooldown = 2, interaction = true, seen = {"{a} cuts off {tp} limb!", "{a} severs {tp} limb!", "{a} amputates {tp} limb!"}, self = {"{a} cuts off their own limb!", "{a} severs their own limb!", "{a} amputates their own limb!"}},
	{key = "medinject", range = TALK, cooldown = 2, interaction = true, article = "a", seen = {"{a} injects {t} with {w}.", "{a} jabs {t} with {w}.", "{a} pushes {w} into {t}."}, self = {"{a} injects themselves with {w}.", "{a} jabs themselves with {w}.", "{a} pushes {w} into themselves."}},
	{key = "medpills", range = TALK, cooldown = 2, interaction = true, seen = {"{a} gives {t} some pills.", "{a} feeds {t} some pills.", "{a} slips some pills to {t}."}, self = {"{a} swallows some pills.", "{a} dry-swallows some pills.", "{a} downs some pills."}},
	{key = "medneedle", obvious = true, range = TALK, cooldown = 2, interaction = true, seen = {"{a} jabs a needle into {tp} chest!", "{a} drives a needle into {tp} chest!", "{a} plunges a needle into {tp} chest!"}, self = {"{a} jabs a needle into their chest!", "{a} drives a needle into their chest!", "{a} plunges a needle into their chest!"}},
	{key = "medfixdisloc", obvious = true, range = TALK, cooldown = 2, interaction = true, seen = {"{a} sets {tp} dislocated joint back into place.", "{a} pops {tp} dislocated joint back in.", "{a} wrenches {tp} dislocated joint back into place."}, self = {"{a} pops their joint back into place.", "{a} wrenches their joint back into place.", "{a} sets their own joint back in."}, heard = {"You hear a sickening pop {dir}.", "You hear a wet pop {dir}.", "You hear a joint snap into place {dir}."}},
	{key = "critblow", range = TALK, cooldown = 0.5, targeted = true, toActor = true, crit = true, seen = {"{a} badly mauls {tp} flesh!", "{a} pulps the flesh on {t}!", "{a} leaves {tp} flesh badly torn!"}, mine = {"You badly maul {tp} flesh!", "You pulp the flesh on {t}!", "You leave {tp} flesh badly torn!"}, heard = {"You hear a sickening thud {dir}.", "You hear a heavy, wet impact {dir}.", "You hear a bone-deep thud {dir}."}},
	{key = "critshot", range = TALK, cooldown = 0.5, targeted = true, toActor = true, crit = true, seen = {"{a} rips {tp} flesh wide open with a shot!", "{a} tears a chunk of flesh out of {t}!", "{a} blows a ragged hole in {tp} flesh!"}, mine = {"You rip {tp} flesh wide open with your shot!", "You tear a chunk of flesh out of {t}!", "You blow a ragged hole in {tp} flesh!"}},
	{key = "painhit", range = TALK, cooldown = 4, targeted = true, toActor = true, crit = true, seen = {"{ap} hit leaves {t} writhing in pain!", "{a} hits {t} and leaves {t} doubled over in agony!", "{a} lands a blow that has {t} writhing in pain!"}, mine = {"{t} writhes in pain!", "{t} doubles over in agony!", "{t} cries out and writhes in pain!"}},
	{key = "organhit", range = TALK, cooldown = 0.5, targeted = true, toActor = true, crit = true, victimOrgan = true, seen = {"{a} tears into {vague}{tp} {organ}!", "{a} ruptures {vague}{tp} {organ}!", "{a} badly damages {vague}{tp} {organ}!"}, mine = {"You tear into {vague}{tp} {organ}!", "You rupture {vague}{tp} {organ}!", "You badly damage {vague}{tp} {organ}!"}},
	{key = "bonebreak", range = TALK, cooldown = 0.3, targeted = true, toActor = true, crit = true, seen = {"{a} breaks {vague}{tp} {bone}!", "{a} snaps {vague}{tp} {bone}!", "{a} cracks {vague}{tp} {bone}!", "{a} shatters {vague}{tp} {bone}!"}, mine = {"You break {vague}{tp} {bone}!", "You snap {vague}{tp} {bone}!", "You crack {vague}{tp} {bone}!", "You shatter {vague}{tp} {bone}!"}, heard = {"You hear a sickening crack {dir}.", "You hear bone snap {dir}.", "You hear a wet crunch {dir}."}},
	{key = "knockout", range = TALK, cooldown = 1, targeted = true, toActor = true, crit = true, witness = "wentlimp", witnessTarget = true, seen = {"{a} knocks {t} out!", "{a} knocks {t} unconscious!", "{a} knocks {t} out cold!"}, mine = {"You knock {t} out!", "You knock {t} unconscious!", "You knock {t} out cold!"}},
}

ChatLog.COLOR_CRIT = Color(255, 90, 90)

ChatLog.HitParts = {"face", "back of the head", "chest", "back", "stomach", "left arm", "right arm", "left leg", "right leg"}

ChatLog.CritBones = {"ribs", "skull", "jaw", "neck", "spine", "pelvis", "left upper arm", "left forearm", "right upper arm", "right forearm", "left thigh", "left shin", "right thigh", "right shin"}

ChatLog.CritBonesBroad = {"chest", "head", "head", "neck", "back", "hips", "left arm", "left arm", "right arm", "right arm", "left leg", "left leg", "right leg", "right leg"}

ChatLog.CritOrgans = {
	{key = "heart", part = "heart", region = "thorax", chipped = "Your heart has been destroyed."},
	{key = "liver", part = "liver", region = "abdomen", chipped = "Your liver has been destroyed."},
	{key = "flank", part = "kidney", region = "abdomen", chipped = "Your kidney has been destroyed."},
	{key = "gut", part = "guts", region = "abdomen", chipped = "Your guts have been destroyed."},
	{key = "trachea", part = "windpipe", region = "neck", chipped = "Your windpipe has been destroyed."},
	{key = "lungsL", part = "left lung", region = "thorax", chipped = "Your left lung has been destroyed.", lung = true},
	{key = "lungsR", part = "right lung", region = "thorax", chipped = "Your right lung has been destroyed.", lung = true},
	{key = "brainFrontal", part = "brain", region = "head", chipped = "Your frontal lobe has been destroyed."},
	{key = "brainParietal", part = "brain", region = "head", chipped = "Your parietal lobe has been destroyed."},
	{key = "brainTemporal", part = "brain", region = "head", chipped = "Your temporal lobe has been destroyed."},
	{key = "brainOccipital", part = "brain", region = "head", chipped = "Your occipital lobe has been destroyed."},
}

ChatLog.ORGAN_DESTROYED_FLAG = 16

ChatLog.OrganTornThoughts = {
	"Something tore inside me.",
	"Something gave way deep inside me.",
	"Something ruptured inside me.",
	"I felt something burst inside.",
	"Something vital just let go inside me.",
}

ChatLog.Gestures = {
	"waves",
	"nods",
	"signals to wait",
	"signals danger",
	"gestures thanks",
	"beckons",
	"signals to regroup",
	"waves for help",
	"points",
	"flips someone off",
	"gives a thumbs up",
}

ChatLog.GestureIndex = {
	hello = 1,
	acknowledge = 2,
	wait = 3,
	danger = 4,
	thanks = 5,
	omw = 6,
	regroup = 7,
	help = 8,
	point = 9,
	point_of = 9,
	fuckyou = 10,
	thumb_up = 11,
}

ChatLog.ByKey = {}

for id, event in ipairs(ChatLog.Events) do
	event.id = id
	ChatLog.ByKey[event.key] = event
end

ChatLog.COLOR_STATEMENT = Color(255, 255, 255)
ChatLog.COLOR_THOUGHT = Color(235, 70, 70)
ChatLog.COLOR_GOOD = Color(110, 170, 255)
ChatLog.COLOR_AROUND = Color(255, 160, 60)

local GOOD_BLUE_MARGIN = 30

local BAD_GROUPS = {status = true}

local function ThoughtStrain(org)
	if not org then return 0, 0 end
	local pain = math.Clamp((tonumber(org.pain) or 0) / 90, 0, 1)
	local instability = hg.GetThoughtInstability and hg.GetThoughtInstability(org) or 0
	return pain, math.max(instability, pain)
end

function ChatLog.ThoughtColor(clr, group)
	local bluish = clr and clr.b > clr.r + GOOD_BLUE_MARGIN
	if group == "good" or bluish then return ChatLog.COLOR_GOOD, 0 end
	if hg.ThoughtEffectsEnabled and not hg.ThoughtEffectsEnabled() then
		return BAD_GROUPS[group] and ChatLog.COLOR_THOUGHT or ChatLog.COLOR_STATEMENT, 0
	end

	local org = CLIENT and LocalPlayer().organism
	local pain, strain = ThoughtStrain(org)
	local shake = hg.GetThoughtShake and hg.GetThoughtShake(strain) or 0
	if BAD_GROUPS[group] then return ChatLog.COLOR_THOUGHT, shake end

	local fade = (1 - pain) * 255
	local redness = math.Clamp(strain, 0, 1) ^ 0.75 * 0.85
	return Color(255, Lerp(redness, fade, 25), Lerp(redness, fade, 25)), shake
end

local LIMB_WORDS = {"SHOULDER", "ELBOW", "HIP", "KNEE", "ANKLE", "SHIN", "THIGH", "WRIST", "ARM", "LEG", "FOOT", "HAND"}
local DISLOCATION_PHRASES = {"DISLOCATED", "POPPED OUT", "OUT OF THE SOCKET", "OUT OF PLACE", "HANGING LOOSE"}
local BREAK_PHRASES = {"BROKEN", "SNAP"}

local function ContainsAny(msg, phrases)
	for _, phrase in ipairs(phrases) do
		if string.find(msg, phrase, 1, true) then return true end
	end

	return false
end

local function LimbCondition(msg)
	local condition = ContainsAny(msg, DISLOCATION_PHRASES) and "dislocated" or ContainsAny(msg, BREAK_PHRASES) and "broken"
	if not condition then return end

	for _, limb in ipairs(LIMB_WORDS) do
		if string.find(msg, "%f[%a]" .. limb .. "%f[%A]") then
			return "Your " .. string.lower(limb) .. " is " .. condition .. "."
		end
	end
end

function ChatLog.Narrate(msg)
	if not isstring(msg) or msg == "" then return msg end
	if msg ~= string.upper(msg) or msg == string.lower(msg) then return msg end

	return LimbCondition(msg) or msg
end

local function Amount(org, key)
	return tonumber(org[key]) or 0
end

local function LungCollapsed(lung)
	return istable(lung) and (tonumber(lung[1]) or 0) >= 1
end

ChatLog.Injuries = {
	{text = "neck looks horribly caved in", check = function(org) return Amount(org, "trachea") >= 1 end},
	{text = "neck is bent at a sickening angle", check = function(org) return Amount(org, "spine3") >= 1 end},
	{text = "chest looks caved in", covered = true, check = function(org) return Amount(org, "chest") >= 1 end},
	{text = "skull looks caved in", check = function(org) return Amount(org, "skull") >= 1 end},
	{text = "jaw hangs crooked and loose", check = function(org) return Amount(org, "jaw") >= 1 end},
	{text = "back looks horribly twisted", covered = true, check = function(org) return Amount(org, "spine1") >= 1 or Amount(org, "spine2") >= 1 end},
	{text = "hips look crooked and wrong", covered = true, check = function(org) return Amount(org, "pelvis") >= 1 end},
	{text = "chest rises unevenly", covered = true, check = function(org) return LungCollapsed(org.lungsL) or LungCollapsed(org.lungsR) end},
	{text = "stomach looks swollen and bruised", covered = true, check = function(org) return Amount(org, "gut") >= 1 or Amount(org, "liver") >= 1 end},
	{text = "left eye is a bloody mess", check = function(org) return Amount(org, "eyeL") >= 1 end},
	{text = "right eye is a bloody mess", check = function(org) return Amount(org, "eyeR") >= 1 end},
}

local LIMB_SEGMENTS = {
	{"larm", "up", "left upper arm", "left shoulder", "weirdly bent"},
	{"larm", "down", "left forearm", "left elbow", "weirdly bent"},
	{"rarm", "up", "right upper arm", "right shoulder", "weirdly bent"},
	{"rarm", "down", "right forearm", "right elbow", "weirdly bent"},
	{"lleg", "up", "left thigh", "left hip", "bent at the wrong angle"},
	{"lleg", "down", "left shin", "left knee", "bent at the wrong angle"},
	{"rleg", "up", "right thigh", "right hip", "bent at the wrong angle"},
	{"rleg", "down", "right shin", "right knee", "bent at the wrong angle"},
}

for _, segment in ipairs(LIMB_SEGMENTS) do
	local healthKey = segment[1] .. "_" .. segment[2]
	ChatLog.Injuries[#ChatLog.Injuries + 1] = {
		text = segment[3] .. " looks " .. segment[5],
		check = function(org) return Amount(org, healthKey) >= 1 end,
	}
end

for _, segment in ipairs(LIMB_SEGMENTS) do
	local dislocationKey = segment[1] .. "_" .. segment[2] .. "_disl"
	ChatLog.Injuries[#ChatLog.Injuries + 1] = {
		text = segment[4] .. " looks out of place",
		check = function(org) return org[dislocationKey] and true or false end,
	}
end
