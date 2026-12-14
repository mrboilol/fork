util.AddNetworkString("HGNotificate")
util.AddNetworkString("HGNotificateBerserk")
util.AddNetworkString("HGThought")

--local hg_old_notificate = ConVarExists("hg_old_notificate") and GetConVar("hg_old_notificate") or CreateConVar("hg_old_notificate",0,FCVAR_SERVER_CAN_EXECUTE,"enable old notifications (chatprints)",0,1)
local hev_color = Color(255,125,0)
local CreateThought
local THOUGHT_GLOBAL_GAP = 1.2
local UNTHROTTLED_GROUPS = {
    blocked = true,
    status = true,
    good = true,
}

local function InDespair(ply)
    return (ply.despairUntil or 0) > CurTime()
end

local function SCPCBThoughtDamageType(dmginfo, target)
    if dmginfo:IsBulletDamage() or dmginfo:IsDamageType(DMG_BUCKSHOT) then return "bullet" end
    if dmginfo:IsDamageType(DMG_SLASH) then return "slash" end
    if dmginfo:IsDamageType(DMG_CLUB) or dmginfo:IsDamageType(DMG_CRUSH) then return "blunt" end

    local inflictor = dmginfo:GetInflictor()
    local attacker = dmginfo:GetAttacker()
    local wep = IsValid(inflictor) and inflictor or (IsValid(attacker) and attacker.GetActiveWeapon and attacker:GetActiveWeapon())

    if IsValid(wep) then
        if wep:GetClass() == "weapon_melee" or wep.Base == "weapon_melee" or wep.DamageType then
            return wep.DamageType == DMG_SLASH and "slash" or "blunt"
        end

        if wep.Base == "homigrad_base" or wep.Primary and wep.Primary.Ammo then
            return "bullet"
        end
    end

    if dmginfo:GetDamage() >= target:Health() then return "generic" end
end

local function SCPCBThoughtHitgroup(target, dmgType, dmginfo, hitPos)
    if dmgType == "generic" then return HITGROUP_GENERIC end

    hitPos = hitPos or dmginfo:GetDamagePosition()
    local plyPos = target:GetPos() + Vector(0, 0, target:OBBMins().z)
    local height = target:OBBMaxs().z - target:OBBMins().z
    local hitHeight = hitPos.z - plyPos.z

    if hitHeight > height * 0.85 then return HITGROUP_HEAD end

    local right = target:GetRight()
    local toHit = hitPos - plyPos
    toHit.z = 0
    toHit:Normalize()

    if hitHeight > height * 0.4 then
        local rightDot = right:Dot(toHit)

        if math.abs(rightDot) > 0.7 and hitHeight > height * 0.5 then
            return rightDot > 0 and HITGROUP_RIGHTARM or HITGROUP_LEFTARM
        end

        if hitHeight > height * 0.6 then return HITGROUP_CHEST end
        if hitHeight > height * 0.5 then return HITGROUP_STOMACH end
        return 8
    end

    return right:Dot(toHit) > 0 and HITGROUP_RIGHTLEG or HITGROUP_LEFTLEG
end

local function SCPCBArmorProtection(ent, ply, hitgroup)
    local placement

    if hitgroup == HITGROUP_CHEST or hitgroup == HITGROUP_STOMACH or hitgroup == HITGROUP_GENERIC or hitgroup == 8 then
        placement = "torso"
    else
        return 0
    end

    local armors = (IsValid(ent) and ent.armors) or ply.armors
    if not armors then return 0 end

    local armor = armors[placement]
    local armorData = armor and hg.armor and hg.armor[placement] and hg.armor[placement][armor]
    if not armorData then return 0 end

    local broken = ((IsValid(ent) and ent.armors_broken) or ply.armors_broken or {})[armor]
    return broken and 0 or (armorData.protection or 0)
end

local SCPCBCreateThought

local conditionThoughtCooldowns = {
    internalbleed = 30,
    nosebleed = 30,
}

local function GetConditionThought(ply, msgKey, msg)
    local options = hg.Thoughts.Condition(ply, msgKey)
    if options == true then return msg end
    if not istable(options) then return options end

    local optionCount = #options
    if optionCount <= 0 then return end

    ply.lastConditionThought = ply.lastConditionThought or {}
    local index = math.random(optionCount)
    local lastIndex = ply.lastConditionThought[msgKey]
    if optionCount > 1 and index == lastIndex then
        index = index % optionCount + 1
    end

    ply.lastConditionThought[msgKey] = index
    return options[index]
end

local multiBulletPools = {multi_pass = true, multi_hit = true, multi_mixed = true}

function hg.CombatThought(ply, pool)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return false end
    if ply.HasTrait and ply:HasTrait("gurajchaka_child") then return false end
    if ply.PlayerClassName == "Gordon" then return false end
    if ply:GetInfoNum("hg_showthoughts", 1) == 0 then return false end
    if InDespair(ply) then return false end

    local org = ply.organism
    if org and org.otrub then return false end

    local options = hg.Thoughts.Pool(ply, "combat", pool)
    if not istable(options) or #options == 0 then return false end

    local isMulti = multiBulletPools[pool] == true
    local isNear = pool == "near_shot"
    local useNew = ply:GetInfoNum("hg_newthoughts", 0) > 0
    if useNew and not isNear and not isMulti then return false end
    if not useNew and pool ~= "multi_hit" then return false end

    local now = CurTime()
    local cdKey = isMulti and "nextMultiBulletThought" or isNear and "nextNearShotThought" or "nextCombatThought"
    if (ply[cdKey] or 0) > now then return false end
    ply[cdKey] = now + (not useNew and 20 or isMulti and 4 or isNear and 5 or 8)

    local msg = options[math.random(#options)]
    if ply.lastCombatThoughtText == msg then msg = options[math.random(#options)] end
    ply.lastCombatThoughtText = msg

    if org then org.nextStatusThought = math.max(org.nextStatusThought or 0, now + 6) end

    if useNew then
        ply.nextThoughtGlobal = now + THOUGHT_GLOBAL_GAP
        net.Start("HGThought")
        net.WriteString(msg)
        net.WriteColor(Color(255, 90, 90, 255))
        net.WriteString("combat")
        net.Send(ply)
    else
        net.Start("HGNotificate")
        net.WriteString(msg)
        net.WriteColor(Color(255, 90, 90, 255))
        net.WriteUInt(110, 7)
        net.Send(ply)
    end

    return true
end

local function SCPCBHitThought(ply, target, dmgType, dmg, hitPos, dmginfo)
    if not dmg or dmg <= 0 then return end

    local isLethal = dmg >= ply:Health()

    if not isLethal and (dmgType == "bullet" or dmgType == "slash" or dmgType == "blunt") then
        local now = CurTime()
        local hits = ply.despairHits or {}
        for i = #hits, 1, -1 do
            if now - hits[i] > 2.5 then table.remove(hits, i) end
        end
        hits[#hits + 1] = now
        ply.despairHits = hits

        if #hits >= 4 then
            ply.despairHits = {}
            hg.DespairThought(ply, true)
        end
    end

    local hitgroup = SCPCBThoughtHitgroup(target, dmgType, dmginfo, hitPos)
    ply.scpcbThoughtHitTime = CurTime() + 0.25

    local protection = not isLethal and SCPCBArmorProtection(target, ply, hitgroup) or 0
    if protection > 0 then
        SCPCBCreateThought(ply, dmg > protection and "armor_partial" or "armor_full", dmgType)
    end
end

SCPCBCreateThought = function(ply, category, dmgType)
    if not CreateThought or not IsValid(ply) or not ply:IsPlayer() then return end
    if ply:GetInfoNum("hg_newthoughts", 0) <= 0 then return end

    local curTime = CurTime()
    if (ply.scpcbThoughtNext or 0) > curTime then return end

    local line = hg.Thoughts.Pick(ply, "hit_armor", category)
    if not line then return end
    local weaponStr = dmgType == "blunt" and "blunt object" or dmgType == "slash" and "sharp object" or "bullet"
    local msg = string.gsub(line, "{weapon}", weaponStr)

    if CreateThought(ply, msg, 8, "scpcb_damage_" .. category, 0, color_white) then
        ply.scpcbThoughtNext = curTime + 4
        return true
    end
end

local function SCPCBThoughtOwner(ent)
    if not IsValid(ent) then return end
    if ent:IsPlayer() then return ent end

    if hg and hg.RagdollOwner then
        local ply = hg.RagdollOwner(ent)
        if IsValid(ply) then return ply end
    end

    local ply = ent.ply
    if IsValid(ply) and ply:IsPlayer() then return ply end

    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply.FakeRagdoll) and ply.FakeRagdoll == ent then return ply end
        if hg and hg.GetCurrentCharacter and hg.GetCurrentCharacter(ply) == ent then return ply end
    end
end

local notificationPriorities = {
    hypoxia_critical_air = 100,
    hypoxia_critical_dying = 100,
    spine3_oxygen_loss = 90,
    cervical_paralysis = 80,
    pain_scream = 110,
    ribs = 10,
}

local FIRST_PERSON_WORDS = {
    ["your"] = "my", ["yours"] = "mine", ["yourself"] = "myself",
    ["you're"] = "I'm", ["you've"] = "I've", ["you'll"] = "I'll", ["you'd"] = "I'd",
}
local SUBJECT_LEADS = {
    ["and"] = true, ["but"] = true, ["as"] = true, ["if"] = true, ["when"] = true, ["that"] = true, ["like"] = true,
    ["while"] = true, ["because"] = true, ["so"] = true, ["before"] = true, ["until"] = true, ["how"] = true,
}
local SUBJECT_FOLLOWERS = {
    ["can"] = true, ["can't"] = true, ["cannot"] = true, ["could"] = true, ["couldn't"] = true, ["don't"] = true,
    ["have"] = true, ["haven't"] = true, ["should"] = true, ["will"] = true, ["won't"] = true,
}

local function FirstPerson(msg)
    if not string.find(string.lower(msg), "you", 1, true) then return msg end

    local shout = msg == string.upper(msg)
    local text = shout and string.lower(msg) or msg
    text = string.gsub(text, "%f[%a][Yy]ou aren't%f[%A]", "I'm not")
    text = string.gsub(text, "%f[%a][Yy]ou are%f[%A]", "I'm")
    text = string.gsub(text, "%f[%a][Yy]ou were%f[%A]", "I was")

    local previous
    local result = string.gsub(text, "()([%a']+)()", function(from, word, to)
        local lead = previous
        local lower = string.lower(word)
        previous = lower

        local replacement = FIRST_PERSON_WORDS[lower]
        if lower == "you" then
            local follower = string.match(text, "^%s+([%a']+)", to)
            local subject = not lead or SUBJECT_LEADS[lead] or SUBJECT_FOLLOWERS[follower or ""] or string.find(string.sub(text, 1, from - 1), "[%.!%?,;:%-]%s*$")
            replacement = subject and "I" or "me"
        end
        if not replacement then return end
        if string.find(word, "^%u") then replacement = string.upper(string.sub(replacement, 1, 1)) .. string.sub(replacement, 2) end

        return replacement
    end)

    return shout and string.upper(result) or result
end

local function CreateNotification(ply, msg, delay, msgKey, showTime, func, clr)
    if not IsValid(ply) or not ply:IsPlayer() then error("player is not valid!") return false end
    if not msg or not isstring(msg) then error("no message or message is invalid!") return false end
    if ply.organism and ply.organism.otrub then return end
    if InDespair(ply) then return false end
    if ply.PlayerClassName and ply.PlayerClassName == "Gordon" and clr != hev_color then return end
    msgKey = msgKey or msg

    if ply:GetInfoNum("hg_newthoughts", 0) > 0 and CreateThought then
        local thought = GetConditionThought(ply, msgKey, msg)
        if not thought then return false end

        local conditionCooldown = conditionThoughtCooldowns[msgKey]
        if conditionCooldown and (delay == nil or isnumber(delay)) then
            delay = math.max(tonumber(delay) or 0, conditionCooldown)
        end

        return CreateThought(ply, thought, delay, "thought_" .. msgKey, showTime, clr, func)
    end

    if msgKey ~= "admin_notify" then msg = FirstPerson(msg) end

    if msg == "" then return end

    ply.msgs = ply.msgs or {}
    if msgKey and ply.msgs[msgKey] then
        if isnumber(ply.msgs[msgKey]) then
            if ply.msgs[msgKey] > CurTime() then
                return false
            end
        else
            return false
        end
    end

    delay = delay or 5

    if msgKey then ply.msgs[msgKey] = delay and (not isnumber(delay) or CurTime() + delay) or nil end
    --показывать один раз за промежуток времени
    --(если delay не номерок то оно пинганет в следующей жизни)

    if ply.organism and ply.organism.brain > 0.1 then
        for i = 1, utf8.len(msg) do
            if math.random(3) == 1 and msg[i] != "?" and msg[i] != "." then
                msg = hg.replace_by_index(msg, i, (math.random(1,2) > 1 and "m" or "b") )
            end
        end
    end
    
    showTime = showTime or 0

    local clr = clr or color_white
    local clr2 = Color(clr.r, clr.g, clr.b, 255)

    timer.Simple(showTime, function()
        if !IsValid(ply) then return end
        if !ply.msgs[msgKey] then return end

        if (ply.organism and ply.organism.otrub) or !ply:Alive() or InDespair(ply) then
            return
        end

        if ply.organism and ply.organism.pain > 60 and (!clr or clr.g > 250) then
            return
        end

        if func and isfunction(func) then
            if func(ply) then return end
        end

        net.Start("HGNotificate")
        net.WriteString(msg)
        //net.WriteFloat(showTime or 3)
        net.WriteColor(clr2)
        net.WriteUInt(notificationPriorities[msgKey] or 0, 7)
        net.Send(ply)
    end)

    return true
end

//erm it's ass but i don't care enough
local function CreateNotificationBerserk(ply, msg, delay, msgKey, showTime, func, clr)
    if ply.organism and ply.organism.otrub then return end
    if ply.PlayerClassName and ply.PlayerClassName == "Gordon" and clr != hev_color then return end
    if msg == "" then return end
    if not IsValid(ply) or not ply:IsPlayer() then error("player is not valid!") return false end
    if not msg or not isstring(msg) then error("no message or message is invalid!") return false end
    msgKey = msgKey or msg
    ply.msgs = ply.msgs or {}
    if msgKey and ply.msgs[msgKey] then
        if isnumber(ply.msgs[msgKey]) then
            if ply.msgs[msgKey] > CurTime() then
                return false
            end
        else
            return false
        end
    end

    delay = delay or 0

    if msgKey then ply.msgs[msgKey] = delay and (not isnumber(delay) or CurTime() + delay) or nil end
    --показывать один раз за промежуток времени
    --(если delay не номерок то оно пинганет в следующей жизни)
    if func and isfunction(func) then
        func(ply)
    end

    if ply.organism and ply.organism.brain > 0.1 then
        for i = 1, utf8.len(msg) do
            if math.random(3) == 1 and msg[i] != "?" and msg[i] != "." then
                msg = hg.replace_by_index(msg, i, (math.random(1,2) > 1 and "m" or "b") )
            end
        end
    end
    
    showTime = showTime or 0

    local clr = clr or color_white
    local clr2 = Color(clr.r, clr.g, clr.b, 255)

    timer.Simple(showTime, function()
        if !IsValid(ply) then return end
        if !ply.msgs[msgKey] then return end

        if (ply.organism and ply.organism.otrub) or !ply:Alive() then
            return
        end

        if ply.organism and ply.organism.pain > 60 and (!clr or clr.g > 250) then
            return
        end

        net.Start("HGNotificateBerserk")
        net.WriteString(msg)
        //net.WriteFloat(showTime or 3)
        net.WriteColor(clr2)
        net.Send(ply)
    end)

    return true
end

local function ResetNotification(ply, key)
	if ply.msgs then ply.msgs[key] = nil end
	if ply.thoughtmsgs then
		ply.thoughtmsgs[key] = nil
		ply.thoughtmsgs["thought_" .. key] = nil
	end
end

local thoughtGroupPatterns = {
    {"blocked_", "blocked"},
    {"hgstatus_", "status"},
    {"hggood_", "good"},
    {"emotion_", "emotion"}, {"witness_", "emotion"}, {"psyche_", "emotion"}, {"depression_", "emotion"}, {"wound_", "emotion"},
    {"oxygen", "respiration"}, {"hypox", "respiration"}, {"lowoxy", "respiration"}, {"breath", "respiration"}, {"lung", "respiration"}, {"pneumo", "respiration"}, {"hemothorax", "respiration"},
    {"blood", "circulation"}, {"bleed", "circulation"}, {"arter", "circulation"}, {"perfusion", "circulation"},
    {"heart", "cardiac"}, {"pulse", "cardiac"}, {"arrhythm", "cardiac"}, {"tachy", "cardiac"}, {"brady", "cardiac"},
    {"bone", "skeletal"}, {"limb", "skeletal"}, {"fract", "skeletal"}, {"disloc", "skeletal"},
    {"pain", "pain"}, {"hurt", "pain"}, {"concussion", "neuro"}, {"brain", "neuro"}, {"dizz", "neuro"},
    {"panic", "panic"}, {"fear", "panic"},
    {"temperature", "temperature"}, {"hypotherm", "temperature"}, {"heat", "temperature"}, {"cold", "temperature"},
    {"hunger", "metabolic"}, {"starv", "metabolic"}, {"thirst", "metabolic"}, {"dehyd", "metabolic"},
}

local function GetThoughtGroup(msgKey, msg)
    local haystack = string.lower(tostring(msgKey or ""))
    for _, rule in ipairs(thoughtGroupPatterns) do
        if string.find(haystack, rule[1], 1, true) then return rule[2] end
    end

    haystack = string.lower(tostring(msg or ""))
    for _, rule in ipairs(thoughtGroupPatterns) do
        if string.find(haystack, rule[1], 1, true) then return rule[2] end
    end

    return "misc"
end

CreateThought = function(ply, msg, delay, msgKey, showTime, clr, func)
    if not IsValid(ply) or not ply:IsPlayer() then error("player is not valid!") return false end
    if not msg or not isstring(msg) then error("no message or message is invalid!") return false end
    if ply.organism and ply.organism.otrub then return end
    if msg == "" then return end
    if InDespair(ply) then return false end
    if ply:GetInfoNum("hg_newthoughts", 0) <= 0 then return false end

    msgKey = msgKey or msg
    ply.thoughtmsgs = ply.thoughtmsgs or {}
    ply.thoughtGroupCooldowns = ply.thoughtGroupCooldowns or {}
    ply.recentThoughtText = ply.recentThoughtText or {}
    local now = CurTime()
    local group = GetThoughtGroup(msgKey, msg)

    local blocked = UNTHROTTLED_GROUPS[group] == true
    if not blocked and (ply.nextThoughtGlobal or 0) > now then return false end
    if (ply.thoughtGroupCooldowns[group] or 0) > now then return false end
    if not blocked and (ply.recentThoughtText[msg] or 0) > now then return false end

    if msgKey and ply.thoughtmsgs[msgKey] then
        if isnumber(ply.thoughtmsgs[msgKey]) then
            if ply.thoughtmsgs[msgKey] > CurTime() then
                return false
            end
        else
            return false
        end
    end

    delay = delay or 0

    if msgKey then ply.thoughtmsgs[msgKey] = delay and (not isnumber(delay) or now + delay) or nil end
    if not blocked then
        ply.nextThoughtGlobal = now + THOUGHT_GLOBAL_GAP
        ply.recentThoughtText[msg] = now + 25
    end
    ply.thoughtGroupCooldowns[group] = now + (blocked and 0 or (group == "misc" or group == "emotion") and 3 or 6)

    showTime = showTime or 0
    local clr = clr or color_white
    local clr2 = Color(clr.r, clr.g, clr.b, 255)

    timer.Simple(showTime, function()
        if !IsValid(ply) then return end
        if !ply.thoughtmsgs[msgKey] then return end
        if ply:GetInfoNum("hg_newthoughts", 0) <= 0 then return end
        if (ply.organism and ply.organism.otrub) or !ply:Alive() or InDespair(ply) then return end
        if func and isfunction(func) and func(ply) then return end

        net.Start("HGThought")
        net.WriteString(msg)
        net.WriteColor(clr2)
        net.WriteString(group)
        net.Send(ply)
    end)

    return true
end

function hg.OtrubThought(ply, msg, clr)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return false end
    if not ply.organism or not ply.organism.otrub then return false end

    clr = clr or color_white
    net.Start("HGThought")
    net.WriteString(msg)
    net.WriteColor(Color(clr.r, clr.g, clr.b, 255))
    net.WriteString(GetThoughtGroup(msg, msg))
    net.Send(ply)

    return true
end

local function CreateModeThought(ply, msg, delay, msgKey, showTime, clr, func)
    if ply:GetInfoNum("hg_newthoughts", 0) > 0 then
        local thought = msgKey and GetConditionThought(ply, msgKey, msg)
        if thought then msg = thought end
        return CreateThought(ply, msg, delay, msgKey, showTime, clr, func)
    end

    return CreateNotification(ply, msg, delay, msgKey, showTime, func, clr)
end

local function SendThoughtClear(ply)
    net.Start("HGThought")
    net.WriteString("")
    net.WriteColor(color_white)
    net.WriteString("clear")
    net.Send(ply)
end

local function SendDespairLine(ply, msg, clr, group)
    if ply:GetInfoNum("hg_newthoughts", 0) > 0 then
        net.Start("HGThought")
        net.WriteString(msg)
        net.WriteColor(clr)
        net.WriteString(group)
    else
        net.Start("HGNotificate")
        net.WriteString(FirstPerson(msg))
        net.WriteColor(clr)
        net.WriteUInt(110, 7)
    end
    net.Send(ply)
end

local function DespairActive(ply, id)
    if not IsValid(ply) or ply.despairId ~= id or not ply:Alive() then return false end
    return not (ply.organism and ply.organism.otrub)
end

local DESPAIR_DAMAGE_CHANCE = 0.25
local DESPAIR_ROLL_COOLDOWN = 45
local DESPAIR_BROKEN_REGIONS = 5
local despairLimbs = {"larm", "rarm", "lleg", "rleg"}

local function IsEverythingBroken(org)
    if not org then return false end

    local broken = 0
    for _, limb in ipairs(despairLimbs) do
        if org[limb .. "amputated"] or (hg.IsLimbFractured and hg.IsLimbFractured(org, limb)) then broken = broken + 1 end
    end

    if (org.chest or 0) >= 1 then broken = broken + 1 end
    if (org.pelvis or 0) >= 1 then broken = broken + 1 end
    if (org.skull or 0) >= 1 then broken = broken + 1 end

    local orgLib = hg.organism
    if (org.spine1 or 0) >= (orgLib.fake_spine1 or 1) or (org.spine2 or 0) >= (orgLib.fake_spine2 or 1) or (org.spine3 or 0) >= (orgLib.fake_spine3 or 1) then
        broken = broken + 1
    end

    return broken >= DESPAIR_BROKEN_REGIONS
end

function hg.DespairThought(ply, fromDamage)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return false end

    local org = ply.organism
    if org and org.otrub then return false end

    local now = CurTime()
    if (ply.despairNext or 0) > now then return false end

    if fromDamage and not IsEverythingBroken(org) then
        if (ply.despairRollNext or 0) > now then return false end
        ply.despairRollNext = now + DESPAIR_ROLL_COOLDOWN
        if math.Rand(0, 1) > DESPAIR_DAMAGE_CHANCE then return false end
    end

    ply.despairNext = now + 45

    if ply.HasTrait and ply:HasTrait("gurajchaka_child") then return false end
    if ply.PlayerClassName == "Gordon" then return false end
    if ply:GetInfoNum("hg_showthoughts", 1) == 0 then return false end

    ply.despairUntil = now + 14
    ply.despairId = (ply.despairId or 0) + 1
    local id = ply.despairId

    ply.msgs = {}
    ply.thoughtmsgs = {}
    if org then org.nextStatusThought = math.max(org.nextStatusThought or 0, now + 14) end

    SendThoughtClear(ply)
    SendDespairLine(ply, hg.Thoughts.Pick(ply, "despair_scream") or "", Color(255, 40, 40, 255), "despair")

    timer.Simple(5.2, function()
        if not DespairActive(ply, id) then return end
        SendDespairLine(ply, hg.Thoughts.Pick(ply, "despair_dying") or "", Color(215, 150, 150, 255), "dying")
    end)

    return true
end

function hg.TraumaThought(ply, followMsg, followClr)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return false end
    if ply.organism and ply.organism.otrub then return false end
    if InDespair(ply) then return false end
    if ply.HasTrait and ply:HasTrait("gurajchaka_child") then return false end
    if ply.PlayerClassName == "Gordon" then return false end
    if ply:GetInfoNum("hg_showthoughts", 1) == 0 then return false end

    local now = CurTime()
    if (ply.traumaNext or 0) > now then return false end
    ply.traumaNext = now + 20
    ply.traumaThoughtUntil = now + 8
    ply.nextThoughtGlobal = now + 3.5
    ply.traumaId = (ply.traumaId or 0) + 1
    local id = ply.traumaId

    SendDespairLine(ply, hg.Thoughts.Pick(ply, "trauma_scream") or "", Color(255, 60, 40, 255), "trauma")

    if followMsg then
        timer.Simple(3.5, function()
            if not IsValid(ply) or ply.traumaId ~= id or not ply:Alive() then return end
            if (ply.organism and ply.organism.otrub) or InDespair(ply) then return end
            ply.nextThoughtGlobal = CurTime() + 3
            SendDespairLine(ply, followMsg, followClr or Color(255, 210, 210), "skeletal")
        end)
    end

    return true
end

hg.CreateNotification = CreateNotification

hook.Add("Player Spawn","removeNotifications",function(ply)
    ply.despairUntil = nil
    ply.despairNext = nil
    ply.hgHeartstopThought = nil
    ply.msgs = {}
    ply.thoughtmsgs = {}
    ply.lastConditionThought = {}
    ply.thoughtGroupCooldowns = {}
    ply.recentThoughtText = {}
    ply.nextThoughtGlobal = 0
end)

hook.Add("HG_OnOtrub","removeNotifications",function(ply)
    ply.despairUntil = nil
    ply.msgs = {}
    ply.thoughtmsgs = {}
    ply.lastConditionThought = {}
    ply.thoughtGroupCooldowns = {}
    ply.recentThoughtText = {}
    ply.nextThoughtGlobal = 0
end)

hook.Add("Player_Death","removeNotifications",function(ply)
    ply.despairUntil = nil
    ply.msgs = {}
    ply.thoughtmsgs = {}
    ply.lastConditionThought = {}
    ply.thoughtGroupCooldowns = {}
    ply.recentThoughtText = {}
    ply.nextThoughtGlobal = 0
end)

local PLAYER = FindMetaTable("Player")

function PLAYER:Notify(...)
    if self.HasTrait and self:HasTrait("gurajchaka_child") then return end
    local msg, delay, msgKey, showTime, func, clr = ...
    if self:GetInfoNum("hg_newthoughts", 0) > 0 and msgKey and hg.Thoughts.Condition(self, msgKey, true) then
        return CreateModeThought(self, msg, delay, msgKey, showTime, clr, func)
    end
    return CreateNotification(self, ...)
end

function PLAYER:NotifyBerserk(...)
    return CreateNotificationBerserk(self, ...)
end

function PLAYER:Thought(...)
    if self.HasTrait and self:HasTrait("gurajchaka_child") then return end
    return CreateModeThought(self, ...)
end

function PLAYER:InterruptThought(msg, clr)
    if self.HasTrait and self:HasTrait("gurajchaka_child") then return end
    if self.organism and self.organism.otrub then return end
    if InDespair(self) then return end
    clr = clr or color_white
    self.nextThoughtGlobal = CurTime() + 4
    if self:GetInfoNum("hg_newthoughts", 0) > 0 then
        net.Start("HGThought")
        net.WriteString(msg)
        net.WriteColor(Color(clr.r, clr.g, clr.b, 255))
        net.WriteString("faint")
        net.Send(self)
    else
        net.Start("HGNotificate")
        net.WriteString(FirstPerson(msg))
        net.WriteColor(Color(clr.r, clr.g, clr.b, 255))
        net.WriteUInt(110, 7)
        net.Send(self)
    end
end

function PLAYER:ResetNotification(key)
    ResetNotification(self,key)
end

hook.Add("EntityTakeDamage", "SCPCB_HGThoughtDamage", function(target, dmginfo)
    if not dmginfo or dmginfo:GetDamage() <= 0 then return end

    local ply = SCPCBThoughtOwner(target)
    if not IsValid(ply) then return end
    if dmginfo:IsDamageType(DMG_FALL) or dmginfo:IsDamageType(DMG_CRUSH) then return end

    local dmgType = SCPCBThoughtDamageType(dmginfo, ply)
    if not dmgType then return end

    SCPCBHitThought(ply, target, dmgType, dmginfo:GetDamage(), nil, dmginfo)
end)

local BODY_SEGMENTS = {
	{"ValveBiped.Bip01_Head1", nil, "head"},
	{"ValveBiped.Bip01_Neck1", "ValveBiped.Bip01_Head1", "neck"},
	{"ValveBiped.Bip01_Spine2", "ValveBiped.Bip01_Spine4", "chest"},
	{"ValveBiped.Bip01_Spine", "ValveBiped.Bip01_Spine2", "stomach"},
	{"ValveBiped.Bip01_Pelvis", nil, "pelvis"},
	{"ValveBiped.Bip01_L_UpperArm", "ValveBiped.Bip01_L_Forearm", "left upper arm"},
	{"ValveBiped.Bip01_L_Forearm", "ValveBiped.Bip01_L_Hand", "left forearm"},
	{"ValveBiped.Bip01_L_Hand", nil, "left hand"},
	{"ValveBiped.Bip01_R_UpperArm", "ValveBiped.Bip01_R_Forearm", "right upper arm"},
	{"ValveBiped.Bip01_R_Forearm", "ValveBiped.Bip01_R_Hand", "right forearm"},
	{"ValveBiped.Bip01_R_Hand", nil, "right hand"},
	{"ValveBiped.Bip01_L_Thigh", "ValveBiped.Bip01_L_Calf", "left thigh"},
	{"ValveBiped.Bip01_L_Calf", "ValveBiped.Bip01_L_Foot", "left shin"},
	{"ValveBiped.Bip01_L_Foot", "ValveBiped.Bip01_L_Toe0", "left foot"},
	{"ValveBiped.Bip01_R_Thigh", "ValveBiped.Bip01_R_Calf", "right thigh"},
	{"ValveBiped.Bip01_R_Calf", "ValveBiped.Bip01_R_Foot", "right shin"},
	{"ValveBiped.Bip01_R_Foot", "ValveBiped.Bip01_R_Toe0", "right foot"},
}
local NEAR_MISS_PARTS = {head = {"head", "forehead", "face"}, neck = {"neck", "throat"}}
local HIT_ORGAN_KEYS = {"heart", "liver", "flank", "gut", "trachea", "eyeL", "eyeR", "brainFrontal", "brainParietal", "brainTemporal", "brainOccipital"}
local HIT_LUNG_KEYS = {"lungsL", "lungsR"}
local HIT_ORGAN_INFO = {
	heart = {"heart", "thorax"}, lungsL = {"left lung", "thorax"}, lungsR = {"right lung", "thorax"},
	liver = {"liver", "abdomen"}, flank = {"kidney", "abdomen"}, gut = {"guts", "abdomen"},
	trachea = {"windpipe", "neck"}, eyeL = {"left eye", "head"}, eyeR = {"right eye", "head"},
	brainFrontal = {"brain", "head"}, brainParietal = {"brain", "head"}, brainTemporal = {"brain", "head"}, brainOccipital = {"brain", "head"},
}
local BROAD_PARTS = {
	["left upper arm"] = "left arm", ["left forearm"] = "left arm", ["left hand"] = "left arm",
	["right upper arm"] = "right arm", ["right forearm"] = "right arm", ["right hand"] = "right arm",
	["left thigh"] = "left leg", ["left shin"] = "left leg", ["left foot"] = "left leg",
	["right thigh"] = "right leg", ["right shin"] = "right leg", ["right foot"] = "right leg",
	stomach = "abdomen", pelvis = "hips", skull = "head", jaw = "head", ribs = "chest", spine = "back",
}
local HIT_BONES = {
	lleg_up = "left thigh", lleg_down = "left shin", rleg_up = "right thigh", rleg_down = "right shin",
	larm_up = "left upper arm", larm_down = "left forearm", rarm_up = "right upper arm", rarm_down = "right forearm",
	chest = "ribs", pelvis = "pelvis", spine1 = "spine", spine2 = "spine", spine3 = "neck", skull = "skull", jaw = "jaw",
}
local HIT_REPORT_COLOR = Color(255, 110, 110)
local HIT_REPORT_COOLDOWN = 0.5
local HIT_REPORT_DELAY = 0.05
local ORGAN_REPORT_DELTA = 0.05
local DAZE_DELTA = 0.15
local DAZE_FADE = 0.05
local SPIN_DISORIENTATION = 0.9
local SPIN_FADE = 0.2
local SPIN_COOLDOWN = 30
local NEAR_MISS_REACTION_CHANCE = 0.5
local function segmentDistanceSqr(point, a, b)
	if not b then return point:DistToSqr(a) end

	local ab = b - a
	local lengthSqr = ab:LengthSqr()
	if lengthSqr <= 0 then return point:DistToSqr(a) end

	local t = math.Clamp((point - a):Dot(ab) / lengthSqr, 0, 1)

	return point:DistToSqr(a + ab * t)
end

local function boneSegment(body, segment)
	local bone = body:LookupBone(segment[1])
	if not bone then return end

	local startPos = body:GetBonePosition(bone)
	local child = segment[2] and body:LookupBone(segment[2])
	local endPos = child and body:GetBonePosition(child) or nil

	return startPos, endPos
end

local function nearestBodyPart(body, point)
	local best, bestDist

	for _, segment in ipairs(BODY_SEGMENTS) do
		local startPos, endPos = boneSegment(body, segment)
		if startPos then
			local dist = segmentDistanceSqr(point, startPos, endPos)
			if not bestDist or dist < bestDist then best, bestDist = segment[3], dist end
		end
	end

	return best
end

local function nearestBodyPartToLine(body, src, dir, length)
	local best, bestDist

	for _, segment in ipairs(BODY_SEGMENTS) do
		local startPos, endPos = boneSegment(body, segment)
		if startPos then
			local samples = endPos and {startPos, (startPos + endPos) * 0.5, endPos} or {startPos}
			for _, sample in ipairs(samples) do
				local closest = src + dir * math.Clamp((sample - src):Dot(dir), 0, length)
				local dist = sample:DistToSqr(closest)
				if not bestDist or dist < bestDist then best, bestDist = segment[3], dist end
			end
		end
	end

	return best
end

local function snapshotOrganism(org)
	local snapshot = {time = CurTime(), organs = 0, bones = {}, organValues = {}}

	for _, key in ipairs(HIT_ORGAN_KEYS) do
		local value = tonumber(org[key]) or 0
		snapshot.organValues[key] = value
		snapshot.organs = snapshot.organs + value
	end
	for _, key in ipairs(HIT_LUNG_KEYS) do
		local lung = org[key]
		local value = istable(lung) and tonumber(lung[1]) or 0
		snapshot.organValues[key] = value
		snapshot.organs = snapshot.organs + value
	end
	for key in pairs(HIT_BONES) do
		snapshot.bones[key] = tonumber(org[key]) or 0
	end

	snapshot.wounds = istable(org.wounds) and #org.wounds or 0
	snapshot.arterial = istable(org.arterialwounds) and #org.arterialwounds or 0
	snapshot.disorientation = tonumber(org.disorientation) or 0
	snapshot.consciousness = tonumber(org.consciousness) or 1
	snapshot.stun = math.max(tonumber(org.stun) or 0, tonumber(org.lightstun) or 0)

	return snapshot
end

local function sendHitReport(ply, key, msg)
	CreateThought(ply, msg, HIT_REPORT_COOLDOWN, "hgstatus_hit_" .. key, 0, HIT_REPORT_COLOR)
end

local function hurtOrganInfo(before, after)
	local bestKey, bestDelta = nil, 0

	for key, value in pairs(after.organValues) do
		local delta = value - (before.organValues[key] or 0)
		if delta > bestDelta then bestKey, bestDelta = key, delta end
	end

	return bestKey and HIT_ORGAN_INFO[bestKey]
end

local function reportHit(ply, org, before, hit)
	if not IsValid(ply) or not ply:Alive() or org.otrub then return end

	local after = snapshotOrganism(org)
	local daze = after.disorientation - before.disorientation
	local faded = before.consciousness - after.consciousness
	local headHit = hit.head or after.bones.skull > before.bones.skull

	if ply:GetInfoNum("hg_newthoughts", 0) <= 0 then
		if headHit and (faded >= SPIN_FADE or daze >= DAZE_DELTA and after.disorientation >= SPIN_DISORIENTATION) then
			CreateNotification(ply, hg.Thoughts.Pick(ply, "head_spinning") or "", SPIN_COOLDOWN, "head_spinning", 0, nil, HIT_REPORT_COLOR)
		end

		return
	end

	local newArteries = after.arterial > before.arterial
	local organHit = after.organs - before.organs >= ORGAN_REPORT_DELTA
	local fractures = {}

	for key, label in pairs(HIT_BONES) do
		if before.bones[key] < 1 and after.bones[key] >= 1 then fractures[#fractures + 1] = label end
	end

	local chipped = ply:GetNWBool("hg_chipped")
	local part = hit.part
	if part and not chipped then part = BROAD_PARTS[part] or part end

	if hit.bullet then
		if newArteries or after.wounds > before.wounds or organHit or #fractures > 0 then
			sendHitReport(ply, "location", part and "A bullet hit your " .. part .. "." or "A bullet hit you.")
		end
	elseif not hit.byPlayer and part then
		sendHitReport(ply, "location", (hit.slash and "Something cuts your " or "A blow lands on your ") .. part .. ".")
	end

	for _, label in ipairs(fractures) do
		local text
		if chipped then
			text = label == "ribs" and "Your ribs are broken." or "Your " .. label .. " is broken."
		else
			text = "Something hard in your " .. (BROAD_PARTS[label] or label) .. " is broken."
		end

		sendHitReport(ply, "fracture_" .. label, text)
	end

	if organHit then
		local info = hurtOrganInfo(before, after)
		local text = "Something vital inside you is hurt."
		if info then text = chipped and "Your " .. info[1] .. " is damaged." or "Something vital inside your " .. info[2] .. " is hurt." end

		sendHitReport(ply, "organ", text)
	end

	if newArteries then
		local wound = org.arterialwounds[#org.arterialwounds]
		local name = istable(wound) and wound[7]
		sendHitReport(ply, "artery", isstring(name) and hg.Thoughts.Pool(ply, "hit_artery", name) or "You are bleeding from an artery.")
	elseif after.wounds > before.wounds then
		sendHitReport(ply, "bleed", "You are bleeding.")
	end

	if headHit and (daze >= DAZE_DELTA or faded >= DAZE_FADE) then
		local source = hit.bullet and "shot" or hit.slash and "cut" or "blunt hit"
		sendHitReport(ply, "daze", "The " .. source .. " to your head left you dazed.")
	elseif not hit.bullet and after.stun > before.stun and after.stun > CurTime() then
		sendHitReport(ply, "stagger", "The blow leaves you reeling.")
	end
end

hook.Add("PreHomigradDamage", "HGThoughtHitReport", function(victim, dmgInfo, hitgroup, ent)
	local bullet = dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT)
	if not bullet and not dmgInfo:IsDamageType(DMG_SLASH + DMG_CLUB + DMG_CRUSH) then return end

	local ply = SCPCBThoughtOwner(victim)
	if not IsValid(ply) then return end

	local org = (IsValid(ent) and ent.organism) or ply.organism
	if not org or (org.hgHitPendingUntil or 0) > CurTime() then return end

	local attacker = dmgInfo:GetAttacker()
	if not bullet and (not IsValid(attacker) or attacker == ply or not (attacker:IsPlayer() or attacker:IsNPC() or attacker:IsNextBot())) then return end

	local body = IsValid(ent) and ent or hg.GetCurrentCharacter(ply)
	local part = IsValid(body) and nearestBodyPart(body, dmgInfo:GetDamagePosition()) or nil
	local hit = {
		bullet = bullet,
		slash = dmgInfo:IsDamageType(DMG_SLASH),
		byPlayer = IsValid(attacker) and attacker:IsPlayer(),
		part = part,
		head = hitgroup == HITGROUP_HEAD or part == "head",
	}
	local before = snapshotOrganism(org)
	org.hgHitPendingUntil = CurTime() + HIT_REPORT_DELAY

	timer.Simple(HIT_REPORT_DELAY, function() reportHit(ply, org, before, hit) end)
end)

local BULLET_BURST_WINDOW = 0.75

local function flushBulletBurst(ply)
	local burst = ply.hgBulletBurst
	ply.hgBulletBurst = nil
	if not burst or not IsValid(ply) or not ply:Alive() then return end

	local passes, hits = burst.passes, burst.hits
	if passes + hits >= 2 then
		local pool = hits == 0 and "multi_pass" or passes == 0 and "multi_hit" or "multi_mixed"
		hg.CombatThought(ply, pool)

		return
	end

	if passes ~= 1 or ply:GetInfoNum("hg_newthoughts", 0) <= 0 then return end

	local now = CurTime()
	if (ply.hgNearMissNext or 0) > now then return end

	local part = burst.part or "head"
	local variants = NEAR_MISS_PARTS[part]
	if variants then part = variants[math.random(#variants)] end

	if not CreateThought(ply, "A bullet almost hit your " .. part .. ".", 6, "near_miss_report", 0, color_white) then return end

	if math.Rand(0, 1) < NEAR_MISS_REACTION_CHANCE then
		CreateThought(ply, hg.Thoughts.Pick(ply, "near_miss_reaction") or "", 10, "hgstatus_near_miss_reaction", 0.6, color_white)
	end

	ply.hgNearMissNext = now + 6
end

local function registerBulletEvent(ply, kind, part)
	local burst = ply.hgBulletBurst
	if not burst then
		burst = {passes = 0, hits = 0}
		ply.hgBulletBurst = burst

		timer.Simple(BULLET_BURST_WINDOW, function()
			if IsValid(ply) then flushBulletBurst(ply) end
		end)
	end

	local now = CurTime()
	if kind == "hits" then
		if now - (burst.lastHit or -1) < 0.05 then return end
		burst.lastHit = now
	end

	burst[kind] = burst[kind] + 1
	if kind == "passes" and not burst.part then burst.part = part end
end

local function NearMissThought(ply, body, src, dir, length)
	registerBulletEvent(ply, "passes", nearestBodyPartToLine(body, src, dir, length))

	return true
end

hook.Add("PreHomigradDamage", "HGThoughtBulletBurst", function(victim, dmgInfo)
	if not dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT) then return end

	local ply = SCPCBThoughtOwner(victim)
	if IsValid(ply) and ply:Alive() then registerBulletEvent(ply, "hits") end
end)

local function SCPCBCheckBulletNearMiss(entity, shooter, src, hitPos, hitEntity, reported)
	if hg.ChatLog and hg.ChatLog.BulletPath then hg.ChatLog.BulletPath(shooter, src, hitPos, hitEntity) end

	local dir = hitPos - src
	local length = dir:Length()
	if length <= 0 then return end
	dir:Normalize()
	local hitPly = SCPCBThoughtOwner(hitEntity)
	local now = CurTime()

	for _, ply in player.Iterator() do
		if not ply:Alive() or ply == shooter or ply == entity or ply == hitPly then continue end
		if (ply.scpcbThoughtHitTime or 0) >= now or (reported and reported[ply]) then continue end
		local body = hg.GetCurrentCharacter(ply)
		if not IsValid(body) then continue end
		local plyPos = body:IsPlayer() and body:GetPos() + Vector(0, 0, 50) or body:WorldSpaceCenter()
		local projection = math.Clamp((plyPos - src):Dot(dir), 0, length)
		local closestPoint = src + dir * projection

		if plyPos:DistToSqr(closestPoint) < 125 * 125 then
			if NearMissThought(ply, body, src, dir, length) and reported then
				reported[ply] = true
			end
		end
	end
end

hook.Add("HG.Plugin.List[PhysBullet].Hooks[BulletNearMiss]", "SCPCB_HGThoughtNearMiss", function(bullet, src, hitPos, hitEntity)
	bullet.scpcbNearMissPlayers = bullet.scpcbNearMissPlayers or {}
	SCPCBCheckBulletNearMiss(bullet.Inflictor, bullet.Shooter, src, hitPos, hitEntity, bullet.scpcbNearMissPlayers)
end)

hook.Add("EntityFireBullets", "SCPCB_HGThoughtNearMiss", function(entity, data)
    if not IsValid(entity) then return end
    if (data.limit_ricochet or 0) > 0 or (data.penetrated or 0) > 0 then return end

    local oldCallback = data.Callback
    local shooter = IsValid(data.Attacker) and data.Attacker or (entity.GetOwner and entity:GetOwner() or entity)

    data.Callback = function(attacker, tr, dmginfo)
        shooter = IsValid(attacker) and attacker or shooter
        local hitPly = SCPCBThoughtOwner(tr.Entity)
        local blocked = false

        if IsValid(hitPly) and hitPly != shooter then
            blocked = hg.TryExtinguisherBulletBlock and hg.TryExtinguisherBulletBlock(tr.Entity, dmginfo)
            SCPCBHitThought(hitPly, tr.Entity, "bullet", dmginfo:GetDamage(), tr.HitPos, dmginfo)
        end

        if not blocked then
            SCPCBCheckBulletNearMiss(entity, shooter, data.Src, tr.HitPos, tr.Entity)
        end

        if oldCallback then return oldCallback(attacker, tr, dmginfo) end
    end

end)
