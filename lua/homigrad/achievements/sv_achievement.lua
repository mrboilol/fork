hg.achievements = hg.achievements or {}
hg.achievements.achievements_data = hg.achievements.achievements_data or {}
hg.achievements.achievements_data.player_achievements = hg.achievements.achievements_data.player_achievements or {}
hg.achievements.achievements_data.created_achevements = {}
hg.achievements.achievements_data.rarity = hg.achievements.achievements_data.rarity or {}

local function getRarityName(percent, owners)
    owners = tonumber(owners) or 0
    if owners == 0 then return "Exotic" end
    if owners == 1 or percent < 5 then return "Mythic" end
    if percent < 10 then return "Legendary" end
    if percent < 25 then return "Epic" end
    if percent < 50 then return "Rare" end
    return "Uncommon"
end

function hg.achievements.RefreshRarity()
    if not hg.achievements.SqlActive or hg.achievements.RarityRefreshing then return end

    hg.achievements.RarityRefreshing = true
    local query = mysql:Select("hg_achievements")
        query:Select("achievements")
        query:Callback(function(result)
            hg.achievements.RarityRefreshing = false
            if not istable(result) then return end

            local total = #result
            local owners = {}
            for _, row in ipairs(result) do
                local playerAchievements = util.JSONToTable(row.achievements or "") or {}
                for key, achievement in pairs(playerAchievements) do
                    local info = hg.achievements.GetAchievementInfo(key)
                    if info and istable(achievement) and (tonumber(achievement.value) or info.start_value) >= info.needed_value then
                        owners[key] = (owners[key] or 0) + 1
                    end
                end
            end

            local rarity = {}
            for key in pairs(hg.achievements.GetAchievements()) do
                local count = owners[key] or 0
                local percent = total > 0 and count / total * 100 or 0
                rarity[key] = {
                    name = getRarityName(percent, count),
                    owners = count,
                    total = total,
                    percent = math.Round(percent, 2)
                }
            end

            hg.achievements.achievements_data.rarity = rarity
            hg.achievements.RarityUpdatedAt = CurTime()
        end)
    query:Execute()
end

local function syncPlayerHeadshotAchievements(ply)
    if not IsValid(ply) or not hg.achievements.GetAchievementInfo("gollavo") then return end

    local steamID64 = ply:SteamID64()
    local achievements = hg.achievements.achievements_data.player_achievements[steamID64] or {}
    local headshots = math.max(tonumber(ply:GetPData("Headshots", 0)) or 0, tonumber(achievements.gollavo and achievements.gollavo.value) or 0)

    ply:SetPData("Headshots", headshots)
    ply:SetNWInt("Headshots", headshots)
    hg.achievements.SetPlayerAchievement(ply, "gollavo", headshots)
end

local function updatePlayer(ply)
    local name = ply:Name()
	local steamID64 = ply:SteamID64()

    if not hg.achievements.SqlActive then
        hg.achievements.achievements_data.player_achievements[steamID64] = hg.achievements.achievements_data.player_achievements[steamID64] or {}
        return
    end 

	local query = mysql:Select("hg_achievements")
		query:Select("achievements")
		query:Where("steamid", steamID64)
		query:Callback(function(result)
            --print(result)
            --PrintTable(result)
			if (IsValid(ply) and istable(result) and #result > 0 and result[1].achievements) then
				local updateQuery = mysql:Update("hg_achievements")
					updateQuery:Update("steam_name", name)
					updateQuery:Where("steamid", steamID64)
				updateQuery:Execute()

                hg.achievements.achievements_data.player_achievements[steamID64] = util.JSONToTable(result[1].achievements) or {}
                syncPlayerHeadshotAchievements(ply)

                --PrintTable(hg.achievements.achievements_data.player_achievements[steamID64])
			else
				local insertQuery = mysql:Insert("hg_achievements")
					insertQuery:Insert("steamid", steamID64)
					insertQuery:Insert("steam_name", name)
					insertQuery:Insert("achievements", util.TableToJSON({}))
				insertQuery:Execute()

				hg.achievements.achievements_data.player_achievements[steamID64] = {}
				syncPlayerHeadshotAchievements(ply)
			end
		end)
	query:Execute()
end

hook.Add("DatabaseConnected", "AchievementsCreateData", function()
	local query

	query = mysql:Create("hg_achievements")
		query:Create("steamid", "VARCHAR(20) NOT NULL")
		query:Create("steam_name", "VARCHAR(32) NOT NULL")
        query:Create("achievements", "TEXT NOT NULL")
		query:PrimaryKey("steamid")
	query:Execute()

    hg.achievements.SqlActive = true

    print("Achievements SQL database connected.")

    for i, ply in player.Iterator() do
        updatePlayer(ply)
    end
end)

hook.Add( "PlayerInitialSpawn","hg_Exp_OnInitSpawn", updatePlayer)
hook.Add("PlayerDisconnected", "savevalues", function(ply)
    if !hg.achievements.SqlActive then print("Tried to save achievement data to SQL, but it is not active.") return end

    timer.Remove("hg_achievement_save_" .. ply:SteamID64())
    hg.achievements.SaveToSQL(ply)
end)

function hg.achievements.SaveToSQL(ply, data)
    if not hg.achievements.SqlActive then return end

    local name = ply:Name()
    local steamID64 = ply:SteamID64()
    local filteredData = hg.achievements.FilterPlayerAchievements(data or hg.achievements.GetPlayerAchievements(ply) or {})
    local updateQuery = mysql:Update("hg_achievements")
        updateQuery:Update("achievements", util.TableToJSON(filteredData))
        updateQuery:Update("steam_name", name)
        updateQuery:Where("steamid", steamID64)
    updateQuery:Execute()
end

function hg.achievements.SavePlayerAchievements()
    if !hg.achievements.SqlActive then print("Tried to save achievement data to SQL, but it is not active.") return end

    for k, ply in player.Iterator() do
        hg.achievements.SaveToSQL(ply)
    end
end

function hg.achievements.FilterPlayerAchievements(data)
    if not istable(data) then return {} end

    local created = hg.achievements.achievements_data.created_achevements or {}
    if not next(created) then return {} end

    local filtered = {}

    for key, value in pairs(data) do
        if created[key] then
            filtered[key] = value
        end
    end

    return filtered
end

local replacement_img = "homigrad/vgui/models/star.png"

function hg.achievements.CreateAchievementType(key, needed_value, start_value, description, name, img, showpercent)
    img = img or replacement_img
    hg.achievements.achievements_data.created_achevements[key] = {
        start_value = start_value,
        needed_value = needed_value,
        description = description,
        name = name,
        img = img,
        key = key,
        showpercent = showpercent,
    }
end

hg.achievements.CreateAchievementType("gollavo", 3333, 0, "Get 3333 headshots.", "Gollavo")


function hg.achievements.GetAchievements()
    return hg.achievements.achievements_data.created_achevements
end


function hg.achievements.GetAchievementInfo(key)
    return hg.achievements.achievements_data.created_achevements[key]
end


function hg.achievements.GetPlayerAchievements(ply)
    local steamID = ply:SteamID64()
    hg.achievements.achievements_data.player_achievements[steamID] = hg.achievements.FilterPlayerAchievements(hg.achievements.achievements_data.player_achievements[steamID])
    return hg.achievements.achievements_data.player_achievements[steamID]
end


function hg.achievements.GetPlayerAchievement(ply, key)
    local steamID = ply:SteamID64()
    hg.achievements.achievements_data.player_achievements[steamID] = hg.achievements.achievements_data.player_achievements[steamID] or {}
    return hg.achievements.achievements_data.player_achievements[steamID][key] or {}
end


local function isAchievementCompleted(ply, key, val)
    local ach = hg.achievements.achievements_data.created_achevements[key]
    if not ach then return false end

    local playerAchievements = hg.achievements.achievements_data.player_achievements[ply:SteamID64()] or {}
    local playerAchievement = playerAchievements[key] or {}

    return val >= ach.needed_value and (playerAchievement.value or 0) < ach.needed_value
end

util.AddNetworkString("hg_NewAchievement")

function hg.achievements.SetPlayerAchievement(ply, key, val)
    if not IsValid(ply) or not ply:IsPlayer() then return false end

    local ach = hg.achievements.GetAchievementInfo(key)
    if not ach then return false end

    val = tonumber(val)
    if not val then return false end

    local steamID = ply:SteamID64()
    hg.achievements.achievements_data.player_achievements[steamID] = hg.achievements.achievements_data.player_achievements[steamID] or {}
    local playerAchievements = hg.achievements.achievements_data.player_achievements[steamID]
    playerAchievements[key] = playerAchievements[key] or {}

    local completedNow = isAchievementCompleted(ply, key, val)
    playerAchievements[key].value = val

    if completedNow then
        print(string.format("[Achievement] %s (%s) unlocked \"%s\" [%s]", ply:Nick(), ply:SteamID(), ach.name, key))

        local wasObtainedBefore = playerAchievements[key].obtained_at ~= nil
        playerAchievements[key].obtained_at = playerAchievements[key].obtained_at or os.time()

        local rarity = hg.achievements.achievements_data.rarity[key] or {owners = 0, total = 0, percent = 0}
        rarity.total = math.max(tonumber(rarity.total) or 0, 1)
        rarity.owners = math.min((tonumber(rarity.owners) or 0) + (wasObtainedBefore and 0 or 1), rarity.total)
        rarity.percent = math.Round(rarity.owners / rarity.total * 100, 2)
        rarity.name = getRarityName(rarity.percent, rarity.owners)
        hg.achievements.achievements_data.rarity[key] = rarity

        net.Start("hg_NewAchievement")
            net.WriteString(ach.name)
            net.WriteString(ach.img)
            net.WriteString(rarity.name)
        net.Send(ply)

        timer.Remove("hg_achievement_save_" .. steamID)
        hg.achievements.SaveToSQL(ply, playerAchievements)
        timer.Simple(3, hg.achievements.RefreshRarity)
    elseif hg.achievements.SqlActive then
        timer.Create("hg_achievement_save_" .. steamID, 10, 1, function()
            if IsValid(ply) then hg.achievements.SaveToSQL(ply) end
        end)
    end

    return true
end

function hg.achievements.AddPlayerAchievement(ply, key, val)
    local ach = hg.achievements.GetPlayerAchievement(ply, key)
    local ach_info = hg.achievements.GetAchievementInfo(key)
    if not ach_info then return end

    hg.achievements.SetPlayerAchievement(ply, key, math.Approach(ach.value or ach_info.start_value, ach_info.needed_value, val))
end

util.AddNetworkString("req_ach")

net.Receive("req_ach", function(len, ply)
    if (ply.ach_cooldown or 0) > CurTime() then return end
    ply.ach_cooldown = CurTime() + 2
    net.Start("req_ach")
        net.WriteTable(hg.achievements.GetAchievements())
        net.WriteTable(hg.achievements.GetPlayerAchievements(ply))
        net.WriteTable(hg.achievements.achievements_data.rarity)
    net.Send(ply)

    if (hg.achievements.RarityUpdatedAt or 0) + 300 < CurTime() then
        hg.achievements.RefreshRarity()
    end
end)

//if !hg.init_ach then
    hg.achievements.CreateAchievementType("brain",1,0,"die of hypoxia","TYPE KILL IN CONSOLE YOU FUCKING NIG", nil, false)
    hg.achievements.CreateAchievementType("drugs",1,0,"die with a painkiller overdose in your system","horse tranq", nil, false)
    hg.achievements.CreateAchievementType("illbeback",3,0,"get shot in the head and live, may come with brain damage","and then i walk in", nil, true)
    hg.achievements.CreateAchievementType("killemall",1,0,"kill every innocent as a traitor and win the round, 10+ players needed","Violent person", nil, false)
    hg.achievements.CreateAchievementType("deadlygambling",10,0,"pull the trigger of a revolver on an empty chamber 10 times in one life","Gambling but better", nil, true)
    hg.achievements.CreateAchievementType("lobotomygaming",1,0,"kill the traitor while having brain damage","Hydrogen bomb vs Lobotomized doy", nil, false)
    hg.achievements.CreateAchievementType("hotpotato",1,0,"kill a traitor with his own grenade","Hot Potato", nil, false)
    hg.achievements.CreateAchievementType("bking", 1, 0, "something terrible happened on that plane...", "Sir please calm down", nil, false)
    hg.achievements.CreateAchievementType("potty_mouth", 1, 0, "wow you kiss your mother with that mouth?", "Potty Mouth", nil, false)
    hg.achievements.CreateAchievementType("worse_than_hitler", 1, 0, "youre actually horrible", "Worse than Hitler", nil, false)
    hg.achievements.CreateAchievementType("deadinside", 100, 0, "die 100 times", "you suck", nil, true)
    hg.achievements.CreateAchievementType("socialite", 250, 0, "send 250 chat messages", "Socialite", nil, true)
    hg.achievements.CreateAchievementType("wakeupcall", 25, 0, "wake up from unconscious state 25 times", "Slightly concussed", nil, true)
    hg.achievements.CreateAchievementType("headmagnet", 50, 0, "Take 50 hits to the head and survive long enough to count them.", "Head Magnet", nil, true)
    hg.achievements.CreateAchievementType("veteran", 100, 0, "Finish 100 rounds.", "Veteran", nil, true)
    hg.achievements.CreateAchievementType("meet_wiley", 1, 0, "someone joined the server", "and then gael walks in", nil, false)
    hg.achievements.CreateAchievementType("meet_lazzy", 1, 0, "someone joined the server", "and then john walks in", nil, false)
    hg.achievements.CreateAchievementType("meet_santiago", 1, 0, "someone joined the server", "and then santiago walks in", nil, false)
    hg.achievements.CreateAchievementType("meet_zack", 1, 0, "someone joined the server", "and then zack walks in", nil, false)
    hg.achievements.CreateAchievementType("whole_team_is_here", 1, 0, "yayayyayay", "the perfect world", nil, false)
    hg.achievements.CreateAchievementType("hooray", 1, 0, "join gomigrad shitsmearer edition", "Hooray!", nil, false)
    hg.achievements.CreateAchievementType("butterfingers", 4, 0, "lose 4 limbs, according to cagsualties unknown it will probably be ok", "average SAW-01", nil, true)
    hg.achievements.CreateAchievementType("human_bowling", 10, 0, "knock 10 people down with a flying ragdoll", "Human Bowling", nil, true)
    hg.achievements.CreateAchievementType("professional_looter", 50, 0, "look at 50 inventories that arent yours, whatcha looking for?", "project zomboid", nil, true)
    hg.achievements.CreateAchievementType("this_is_fine", 10, 0, "catch fire 10 times.. you noob..", "This is fine.", nil, true)
    hg.achievements.CreateAchievementType("dying_light", 25, 0, "dropkick 25 doys, hoyaa!", "Dying Light", nil, true)
    hg.achievements.CreateAchievementType("git_gud", 1, 0, "die to your own grenade", "are we serious", nil, false)
    hg.achievements.CreateAchievementType("london", 28, 0, "get 28 STAB WOUNDS in one life. YOU REALLY WOULDNT GIVE HIM A CHANCE HUH?", "London", nil, true)
    hg.achievements.CreateAchievementType("john_wicks_heir", 439, 0, "kill 439 people with pistol headshots, wow what a chad", "John Wick's Heir", nil, true)
    hg.achievements.CreateAchievementType("pan_shot", 1, 0, "stop a bullet with a frying pan or a pot helmet", "Pan Shot!", nil, false)
    hg.achievements.CreateAchievementType("samfisher", 10, 0, "kill 10 doys with a silenced weapon", "Splinter Cell", "entities/sam.png", true)
    hg.achievements.CreateAchievementType("brawler", 1, 0, "win a brawl round", "Brawler", nil, false)
    hg.achievements.CreateAchievementType("tooth_fairy", 1, 0, "knock out all of someone's teeth in a blow", "Hunter: Call of the wild", nil, false)
    hg.achievements.CreateAchievementType("charlie_kirk", 1, 0, "we carry the flame", "Charlie Kirk", nil, false)
    hg.achievements.CreateAchievementType("kinky", 1, 0, "im scared to get in a fight because what if they choke me out and i ???", "Kinky", nil, false)
    hg.achievements.CreateAchievementType("why", 1, 0, "put that away", "Why?", nil, false)
    hg.achievements.CreateAchievementType("ungrateful", 1, 0, "end yourself", "Ungrateful", nil, false)
    hg.achievements.CreateAchievementType("scurvy", 1, 0, "die to a secondary condition", "Scurvy", nil, false)
    hg.achievements.CreateAchievementType("death_by_1000_cuts", 1, 0, "die a slow, peaceful death", "Death by 1000 Cuts", nil, false)
    hg.achievements.CreateAchievementType("unwilling", 1, 0, "get depressed", "Unwilling", nil, false)
    hg.achievements.CreateAchievementType("pepper_spray_10s", 1, 0, "pick a number from 1 to 10..", "10 seconds.. of pepper spray!", nil, false)
    hg.achievements.CreateAchievementType("marcus_weaver", 1, 0, "AAGGH AAAGH AAHAWEHAGHHHGHAAAAA", "Marcus Weaver", nil, false)
    hg.achievements.CreateAchievementType("wait_what_how", 1, 0, "shock asystole back to a rhythm, you cant do that in real life btw", "wait what how did you do that", nil, false)

    local function giveOnce(ply, key)
        if not IsValid(ply) or not ply:IsPlayer() then return false end

        local info = hg.achievements.GetAchievementInfo(key)
        if not info then return false end
        if (hg.achievements.GetPlayerAchievement(ply, key).value or 0) >= info.needed_value then return false end

        return hg.achievements.SetPlayerAchievement(ply, key, info.needed_value)
    end

    //hg.init_ach = true
//end

hook.Add("HGEquipmentBulletBlocked", "hg_pan_shot_achievement", function(ply, equipment)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    if equipment ~= "pan" and equipment ~= "pot" then return end
    hg.achievements.SetPlayerAchievement(ply, "pan_shot", 1)
end)

local roundply = 0
local roundInnocents = 0

hook.Add("ZB_StartRound","hg_killemall_Acchivment",function()
    roundply = 0
	roundInnocents = 0
	for _, ply in player.Iterator() do
		ply.TraitorKills = 0
		if ply:Alive() then
			roundply = roundply + 1
			if not ply.isTraitor then roundInnocents = roundInnocents + 1 end
		end
	end
end)

hook.Add("ZB_TraitorWinOrNot","hg_killemall_Acchivment",function(ply,winner)
    --if gmod.GetGamemode() ~= "zcity" then return end

    if IsValid(ply) and winner == 1 and (ply.TraitorKills or 0) >= roundInnocents and roundply >= 10 then
        hg.achievements.SetPlayerAchievement(ply,"killemall",1)
    end
end)

hook.Add("PlayerDeath", "hg_killemall_Acchivment", function(ply, inflictor, attacker)
    hg.achievements.AddPlayerAchievement(ply, "deadinside", 1)

    local london = hg.achievements.GetPlayerAchievement(ply, "london")
    if (london.value or 0) < 28 then
        hg.achievements.SetPlayerAchievement(ply, "london", 0)
    end

    if IsValid(inflictor) and inflictor.ishggrenade then
        if inflictor.owner2 == ply then
            hg.achievements.SetPlayerAchievement(ply, "git_gud", 1)
        end
    end

    local ach = hg.achievements.GetPlayerAchievement(ply,"deadlygambling")
    if ach["value"] ~= 10 and ach["value"] ~= 0 then
        hg.achievements.SetPlayerAchievement(ply, "deadlygambling", 0)
    end

    if ply.isTraitor then
        if IsValid(inflictor) and inflictor.ishggrenade and inflictor.owner2 == ply and IsValid(inflictor.owner) and inflictor.owner:IsPlayer() and inflictor.owner ~= ply then
            hg.achievements.SetPlayerAchievement(inflictor.owner, "hotpotato", 1)
        end

        if IsValid(attacker) and attacker:IsPlayer() and ply ~= attacker then
            if attacker:Alive() and attacker.organism and attacker.organism.brain >= 0.1 then
                hg.achievements.SetPlayerAchievement(attacker, "lobotomygaming", 1)
            end
        end

        ply.TraitorKills = 0

        return
    end

    if IsValid(attacker) and attacker:IsPlayer() and attacker ~= ply and attacker.isTraitor then
        attacker.TraitorKills = (attacker.TraitorKills or 0) + 1
    end
end)

hook.Add("HomigradDamage", "hg_grenade_achievements_track", function(victim, dmgInfo)
    if not IsValid(victim) or not victim:IsPlayer() then return end
    if (tonumber(dmgInfo:GetDamage()) or 0) <= 0 then return end

    local grenade = dmgInfo:GetInflictor()
    if IsValid(grenade) and grenade.ishggrenade then
        victim.GitGudLastHit = grenade.owner2 == victim and CurTime() or nil

        local returner = grenade.owner
        if victim.isTraitor and grenade.owner2 == victim and IsValid(returner) and returner:IsPlayer() and returner ~= victim then
            victim.HotPotatoLastHit = {attacker = returner, time = CurTime()}
        else
            victim.HotPotatoLastHit = nil
        end

        return
    end

    victim.GitGudLastHit = nil
    victim.HotPotatoLastHit = nil
end)

hook.Add("Player_Death", "hg_git_gud_achievement", function(victim)
    local hitTime = victim.GitGudLastHit
    victim.GitGudLastHit = nil
    if hitTime and CurTime() - hitTime <= 30 then
        hg.achievements.SetPlayerAchievement(victim, "git_gud", 1)
    end
end)

hook.Add("Player_Death", "hg_hotpotato_achievement", function(victim)
    local hit = victim.HotPotatoLastHit
    victim.HotPotatoLastHit = nil
    if not hit or CurTime() - hit.time > 30 or not IsValid(hit.attacker) or not hit.attacker:IsPlayer() then return end

    hg.achievements.SetPlayerAchievement(hit.attacker, "hotpotato", 1)
end)

hook.Add("PlayerSilentDeath","hg_killemall_Acchivment",function(ply)
    local london = hg.achievements.GetPlayerAchievement(ply, "london")
    if (london.value or 0) < 28 then hg.achievements.SetPlayerAchievement(ply, "london", 0) end
    if ply.isTraitor then ply.TraitorKills = 0 return end
end)

hook.Add("PlayerSpawn", "hg_london_reset", function(ply)
    ply.LondonLastKnifeHits = nil
    ply.JohnWickLastHit = nil
    ply.GitGudLastHit = nil
    ply.HotPotatoLastHit = nil
    ply.SamFisherLastHit = nil
    local london = hg.achievements.GetPlayerAchievement(ply, "london")
    if (london.value or 0) < 28 then hg.achievements.SetPlayerAchievement(ply, "london", 0) end
end)

hook.Add("HomigradDamage","hg_illbeback_Acchivment",function(ply, dmgInfo, hitgroup, ent, harm, hitBoxs)
    --if gmod.GetGamemode() ~= "zcity" then return end
    if not IsValid(ply) or not ply:IsPlayer() then return end
    if not dmgInfo:IsDamageType(DMG_BULLET) or hitgroup ~= HITGROUP_HEAD then return end

    timer.Simple(2, function()
        if IsValid(ply) and ply:Alive() and (not ply.organism or ply.organism.alive) then
            hg.achievements.AddPlayerAchievement(ply, "headmagnet", 1)
        end
    end)

    local value = hg.achievements.GetPlayerAchievement(ply, "illbeback").value or 0
    if value == 0 or (value == 1 and (ply.illbeback or 0) <= CurTime()) then
        hg.achievements.SetPlayerAchievement(ply, "illbeback", 1)
        ply.illbeback = CurTime() + 10
    end
end)

local function getDamageWeapon(dmgInfo)
    local inflictor = dmgInfo:GetInflictor()
    if IsValid(inflictor) and IsValid(inflictor.weapon) then inflictor = inflictor.weapon end
    if IsValid(inflictor) and inflictor:IsWeapon() then return inflictor end

    local attacker = dmgInfo:GetAttacker()
    local activeWeapon = IsValid(attacker) and attacker:IsPlayer() and attacker:GetActiveWeapon()
    return IsValid(activeWeapon) and activeWeapon or nil
end

local function isKnifeWeapon(wep)
    if not IsValid(wep) or not (wep.ismelee2 or wep.Base == "weapon_melee") then return false end
    if wep.IsKnifeWeapon then return wep:IsKnifeWeapon() end

    local class = string.lower(wep:GetClass())
    return class:find("knife", 1, true) ~= nil or class:find("bayonet", 1, true) ~= nil
end

local function isPistolWeapon(wep)
    if not IsValid(wep) or wep.ismelee2 or wep.Base == "weapon_melee" then return false end
    if wep.IsPistol ~= nil then return wep.IsPistol == true end
    if wep.IsPistolHoldType and wep:IsPistolHoldType() and (wep:GetMaxClip1() or 0) <= 20 then return true end

    local info = string.lower(wep:GetClass() .. " " .. tostring(wep.Category or "") .. " " .. tostring(wep.PrintName or ""))
    return info:find("pistol", 1, true) ~= nil or info:find("revolver", 1, true) ~= nil or info:find("glock", 1, true) ~= nil or info:find("deagle", 1, true) ~= nil or info:find("usp", 1, true) ~= nil
end

hook.Add("HomigradDamage", "hg_london_achievement", function(ply, dmgInfo)
    if not IsValid(ply) or not ply:IsPlayer() or not dmgInfo:IsDamageType(DMG_SLASH) then return end

    local wep = getDamageWeapon(dmgInfo)
    if not isKnifeWeapon(wep) or (tonumber(dmgInfo:GetDamage()) or 0) <= 0 then return end
    if wep.ShouldAttackOnce and wep.attackedOnce then return end

    local attacker = dmgInfo:GetAttacker()
    local hitKey = tostring(IsValid(attacker) and attacker:EntIndex() or 0) .. ":" .. tostring(wep:EntIndex())
    ply.LondonLastKnifeHits = ply.LondonLastKnifeHits or {}
    if ply.LondonLastKnifeHits[hitKey] == engine.TickCount() then return end
    ply.LondonLastKnifeHits[hitKey] = engine.TickCount()

    hg.achievements.AddPlayerAchievement(ply, "london", 1)
end)

hook.Add("HomigradDamage", "hg_john_wicks_heir_track", function(victim, dmgInfo, hitgroup)
    if not IsValid(victim) or not victim:IsPlayer() then return end

    victim.JohnWickLastHit = nil

    local attacker = dmgInfo:GetAttacker()
    if not IsValid(attacker) or not attacker:IsPlayer() or attacker == victim then return end

    local wep = getDamageWeapon(dmgInfo)
    if hitgroup == HITGROUP_HEAD and dmgInfo:IsDamageType(DMG_BULLET + DMG_BUCKSHOT) and isPistolWeapon(wep) then
        victim.JohnWickLastHit = {attacker = attacker, time = CurTime()}
    else
        victim.JohnWickLastHit = nil
    end
end)

hook.Add("Player_Death", "hg_john_wicks_heir_achievement", function(victim)
    local hit = victim.JohnWickLastHit
    victim.JohnWickLastHit = nil
    if not hit or CurTime() - hit.time > 30 or not IsValid(hit.attacker) then return end

    hg.achievements.AddPlayerAchievement(hit.attacker, "john_wicks_heir", 1)
end)

hook.Add("HG_OnOtrub","hg_illbeback_Acchivment",function(ply)
    if ply:IsRagdoll() then
        ply = hg.RagdollOwner(ply)
    end
    if not IsValid(ply) then return end
    if hg.achievements.GetPlayerAchievement(ply,"illbeback")["value"] == 1 and (ply.illbeback or 0) > CurTime() then
        hg.achievements.SetPlayerAchievement(ply,"illbeback",2)
    end
end)

hook.Add("PlayerDeath","hg_illbeback_Acchivment",function(ply)
    local val = hg.achievements.GetPlayerAchievement(ply,"illbeback")["value"]
    if val ~= 3 and val ~= 0 then
        hg.achievements.SetPlayerAchievement(ply,"illbeback", 0)
    end
end)

hook.Add("PlayerSilentDeath","hg_illbeback_Acchivment",function(ply)
    if hg.achievements.GetPlayerAchievement(ply,"illbeback")["value"] ~= 3 then
        hg.achievements.SetPlayerAchievement(ply,"illbeback",0)
    end
end)

hook.Add("HG_OnWakeOtrub","hg_illbeback_Acchivment",function(ply)
    if ply:IsRagdoll() then
        ply = hg.RagdollOwner(ply)
    end
    if not IsValid(ply) then return end
    hg.achievements.AddPlayerAchievement(ply, "wakeupcall", 1)
    if hg.achievements.GetPlayerAchievement(ply,"illbeback")["value"] == 2 then
        hg.achievements.SetPlayerAchievement(ply,"illbeback",3)
    end
end)

local BKING_SWEAR_WORDS = {
    "nigger",
    "huy",
    "bitch",
    "blackie",
    "cotton picker",
}

local POTTY_MOUTH_WORDS = {
    "shit",
    "fuck",
    "asshole",
    "dickhead",
    "bullshit",
}

local WORSE_THAN_HITLER_WORDS = {
    "doodle face",
    "booger nose",
    "poopy head",
    "stinky butt",
    "dummy head",
    "dang",
    "heck",
    "gosh",
    "jeez",
    "jerk",
    "darn",
    "fudge",
    "shoot",
    "crap",
    "golly",
    "gee",
    "geez",
    "drat",
    "fiddlesticks",
    "blimey",
    "egad",
    "poo",
    "poop",
    "fart",
    "butt",
    "booty",
    "dork",
    "dweeb",
    "meanie",
    "stupid",
    "idiot",
    "dummy",
    "silly goose",
    "stinky",
    "booger",
    "snot",
    "yucky",
    "icky",
    "poopy",
    "wedgie",
    "nincompoop",
    "numbskull",
    "doofus",
    "goofball",
    "butthead",
    "jeepers",
    "holy moly",
    "son of a gun",
    "sugar",
    "shucks",
    "oh my gosh",
    "freaking",
    "frickin",
    "flipping",
}

local function buildWordPatterns(words)
    local patterns = {}
    for _, word in ipairs(words) do
        local normalized = string.Trim((string.gsub(string.lower(word), "[%p%s]+", " ")))
        if normalized ~= "" then patterns[#patterns + 1] = " " .. normalized .. " " end
    end
    return patterns
end

local bkingPatterns = buildWordPatterns(BKING_SWEAR_WORDS)
local pottyMouthPatterns = buildWordPatterns(POTTY_MOUTH_WORDS)
local worseThanHitlerPatterns = buildWordPatterns(WORSE_THAN_HITLER_WORDS)

local function chatContains(padded, patterns)
    for _, pattern in ipairs(patterns) do
        if string.find(padded, pattern, 1, true) then return true end
    end
    return false
end

hook.Add("HG_PlayerSay", "hg_chat_achievements", function(ply, _, text)
    if not IsValid(ply) or not isstring(text) then return end

    hg.achievements.AddPlayerAchievement(ply, "socialite", 1)

    local padded = " " .. (string.gsub(string.lower(text), "[%p%s]+", " ")) .. " "

    if chatContains(padded, bkingPatterns) and giveOnce(ply, "bking") and ply.PS_AddItem then
        ply:PS_AddItem("burger king crown")
    end
    if chatContains(padded, pottyMouthPatterns) then giveOnce(ply, "potty_mouth") end
    if chatContains(padded, worseThanHitlerPatterns) then giveOnce(ply, "worse_than_hitler") end
end)

hook.Add("HG_RoundFinished", "hg_roundsplayed_achievement", function()
    for _, target in player.Iterator() do
        if IsValid(target) then
            hg.achievements.AddPlayerAchievement(target, "veteran", 1)
        end
    end
end)

local MEET_PLAYERS = {
    {key = "meet_wiley", steamID64 = "76561199131432021"},
    {key = "meet_lazzy", steamID64 = "76561199218713005"},
    {key = "meet_santiago", steamID64 = ""},
    {key = "meet_zack", steamID64 = "76561199185826849"},
}

local function findOnlineBySteamID64(steamID64)
    for _, target in player.Iterator() do
        if IsValid(target) and target:SteamID64() == steamID64 then return target end
    end
end

local function giveMeetAchievements(ply)
    local joinedID = ply:SteamID64()
    local configured = 0
    local present = 0

    for _, person in ipairs(MEET_PLAYERS) do
        if person.steamID64 == "" then continue end

        configured = configured + 1
        local online = findOnlineBySteamID64(person.steamID64)

        if joinedID == person.steamID64 then
            giveOnce(ply, "hooray")
            for _, other in player.Iterator() do
                if other ~= ply then giveOnce(other, person.key) end
            end
        elseif online then
            giveOnce(ply, person.key)
        end

        if online then present = present + 1 end
    end

    if configured == 0 or present < configured then return end

    for _, target in player.Iterator() do
        giveOnce(target, "whole_team_is_here")
    end
end

hook.Add("PlayerInitialSpawn", "hg_meet_achievements", function(ply)
    timer.Simple(2, function()
        if IsValid(ply) then giveMeetAchievements(ply) end
    end)
end)

hook.Add("HG_RussianRouletteSurvived", "hg_deadlygambling_achievement", function(ply)
    hg.achievements.AddPlayerAchievement(ply, "deadlygambling", 1)
end)

hook.Add("OnAmputateLimb", "hg_butterfingers_achievement", function(org)
    local ply = org and org.owner
    if IsValid(ply) and ply:IsPlayer() then
        hg.achievements.AddPlayerAchievement(ply, "butterfingers", 1)
    end
end)

hook.Add("ZC_SomeoneGetFallBy", "hg_human_bowling_achievement", function(attacker, victim)
    if IsValid(attacker) and attacker:IsPlayer() and IsValid(victim) and attacker ~= victim and (victim.achievementBowledAt or 0) < CurTime() then
        victim.achievementBowledAt = CurTime() + 2
        hg.achievements.AddPlayerAchievement(attacker, "human_bowling", 1)
    end
end)

hook.Add("ZB_InventoryChecked", "hg_professional_looter_achievement", function(ply, ent)
    if IsValid(ply) and ply:IsPlayer() and IsValid(ent) and ent:IsPlayer() and ent ~= ply and not ply.keypressed and ent:GetNetVar("Inventory") then
        hg.achievements.AddPlayerAchievement(ply, "professional_looter", 1)
    end
end)

hook.Add("HG_PlayerDropkicked", "hg_dying_light_achievement", function(attacker, victim)
    if IsValid(attacker) and attacker:IsPlayer() and IsValid(victim) and victim:IsPlayer() and attacker ~= victim then
        hg.achievements.AddPlayerAchievement(attacker, "dying_light", 1)
    end
end)

hook.Add("HG_AllTeethKnockedOut", "hg_tooth_fairy_achievement", function(attacker, victim)
    if IsValid(attacker) and attacker:IsPlayer() and attacker ~= victim then
        hg.achievements.SetPlayerAchievement(attacker, "tooth_fairy", 1)
    end
end)

hook.Add("vFireEntityStartedBurning", "hg_this_is_fine_achievement", function(ent)
    local ply = IsValid(ent) and ent:IsRagdoll() and hg.RagdollOwner(ent) or ent
    if IsValid(ply) and ply:IsPlayer() then
        hg.achievements.AddPlayerAchievement(ply, "this_is_fine", 1)
    end
end)

-- Splinter Cell: kill 10 enemies with a silenced weapon to unlock weapon_sam_fisher_glock.
local function isSilencedWeapon(wep)
    if not IsValid(wep) or not wep.HasAttachment or not wep.attachments then return false end
    if not wep:HasAttachment("barrel", "supressor") then return false end

    local id = wep.attachments.barrel and wep.attachments.barrel[1]
    if not isstring(id) or id == "supressor0" or id == "empty" then return false end

    return true
end

hook.Add("HomigradDamage", "hg_splinter_cell_track", function(victim, dmgInfo)
    if not IsValid(victim) or not victim:IsPlayer() then return end

    victim.SamFisherLastHit = nil
    if not (dmgInfo:IsDamageType(DMG_BULLET) or dmgInfo:IsDamageType(DMG_BUCKSHOT)) then return end

    local attacker = dmgInfo:GetAttacker()
    if not IsValid(attacker) or not attacker:IsPlayer() or attacker == victim then return end
    if (tonumber(dmgInfo:GetDamage()) or 0) <= 0 then return end

    local wep = getDamageWeapon(dmgInfo)
    if isSilencedWeapon(wep) then
        victim.SamFisherLastHit = {attacker = attacker, time = CurTime()}
    end
end)

hook.Add("Player_Death", "hg_splinter_cell_achievement", function(victim)
    local hit = victim.SamFisherLastHit
    victim.SamFisherLastHit = nil
    if not hit or CurTime() - hit.time > 30 or not IsValid(hit.attacker) then return end

    hg.achievements.AddPlayerAchievement(hit.attacker, "samfisher", 1)
end)

hook.Add("HomigradDamage", "hg_death_cause_track", function(victim, dmgInfo)
    if not IsValid(victim) or not victim:IsPlayer() then return end
    if (tonumber(dmgInfo:GetDamage()) or 0) <= 0 then return end

    victim.AchLastDamage = {attacker = dmgInfo:GetAttacker(), time = CurTime(), type = dmgInfo:GetDamageType()}
end)

hook.Add("PlayerSpawn", "hg_death_cause_reset", function(ply)
    ply.AchLastDamage = nil
    ply.AchArtery = nil
    ply.AchChoke = nil
    ply.AchPepperTime = nil
end)

hook.Add("HG_ArteryPunctured", "hg_artery_achievements", function(org, artery, dmgInfo)
    local victim = org.owner
    if IsValid(victim) and victim:IsPlayer() then victim.AchArtery = true end

    if artery ~= "arteria" or not dmgInfo then return end
    if not (dmgInfo:IsDamageType(DMG_BULLET) or dmgInfo:IsDamageType(DMG_BUCKSHOT)) then return end

    local attacker = dmgInfo:GetAttacker()
    if IsValid(attacker) and attacker:IsPlayer() and attacker ~= victim then
        giveOnce(attacker, "charlie_kirk")
    end
end)

hook.Add("HG_AsystoleShocked", "hg_wait_what_how_achievement", function(ply)
    giveOnce(ply, "wait_what_how")
end)

hook.Add("WeaponEquip", "hg_why_achievement", function(wep)
    if not IsValid(wep) then return end

    local class = wep:GetClass()
    if class ~= "weapon_slugcat" and class ~= "weapon_ags_30_handheld" then return end

    timer.Simple(0, function()
        if IsValid(wep) then giveOnce(wep:GetOwner(), "why") end
    end)
end)

local SELF_EXCLUDED_DAMAGE = bit.bor(DMG_BLAST, DMG_BURN, DMG_FALL, DMG_DROWN, DMG_POISON)

local function wasSelfInflicted(ply, org)
    if org.simpleDeathCause == "suicide" then return true end

    local last = ply.AchLastDamage
    if not last or last.attacker ~= ply or CurTime() - last.time > 30 then return false end

    return bit.band(last.type, SELF_EXCLUDED_DAMAGE) == 0
end

local function hadArterialBleed(ply, org)
    return ply.AchArtery or org.neckslit or (istable(org.arterialwounds) and #org.arterialwounds > 0)
end

local function hasChronicCondition(org)
    local ph = tonumber(org.bloodph)
    return (tonumber(org.hepaticFailure) or 0) >= 0.5
        or (tonumber(org.renalFailure) or 0) >= 0.5
        or (tonumber(org.uremia) or 0) >= 0.5
        or (tonumber(org.septicShock) or 0) >= 0.3
        or (ph ~= nil and (ph < 6.9 or ph > 7.8))
end

hook.Add("PlayerDeath", "hg_death_cause_achievements", function(ply)
    local org = ply.organism
    if not istable(org) then return end

    local choke = ply.AchChoke
    if choke and CurTime() - choke.time <= 20 then giveOnce(choke.choker, "kinky") end

    if wasSelfInflicted(ply, org) then
        giveOnce(ply, "ungrateful")
        return
    end

    local simple = org.simpleDeathCause
    local last = ply.AchLastDamage
    local recentDamage = last and CurTime() - last.time <= 30
    local brainDead = (tonumber(org.brain) or 0) >= (hg.organism.BRAIN_DEATH or 1)
    local lowBlood = (tonumber(org.blood) or 5000) <= (hg.organism.BLEEDOUT_DEATH_BLOOD or 2000)

    if simple == "bleed" or (not simple and lowBlood and not brainDead) then
        if not hadArterialBleed(ply, org) then giveOnce(ply, "death_by_1000_cuts") end
        return
    end

    if simple == "toxin" or (not simple and not recentDamage and hasChronicCondition(org)) then
        giveOnce(ply, "scurvy")
        return
    end

    if simple == "suffocate" or (not simple and not brainDead and (tonumber(org.brainoxygen) or 1) < 0.16) then
        giveOnce(ply, "brain")
    end
end)

local function noteChoke(choker, victim)
    if not IsValid(choker) or not choker:IsPlayer() or not IsValid(victim) or not victim:IsPlayer() or choker == victim then return end

    victim.AchChoke = {choker = choker, time = CurTime()}
end

timer.Create("hg_achievement_status_scan", 0.5, 0, function()
    local now = CurTime()

    for _, ply in player.Iterator() do
        if not ply:Alive() then continue end

        local rag = ply.FakeRagdoll
        if IsValid(rag) then
            if IsValid(rag.Strangler) then noteChoke(rag.Strangler, ply) end

            local leftHand, rightHand = rag.ConsLH, rag.ConsRH
            if IsValid(leftHand) and IsValid(rightHand) and IsValid(leftHand.choking) and leftHand.choking == rightHand.choking then
                noteChoke(ply, hg.RagdollOwner(leftHand.choking))
            end
        end

        local ability = ply.Ability_Choke
        if ability then noteChoke(ply, ability.Victim) end

        local org = ply.organism
        if istable(org) then
            local choke = ply.AchChoke
            if choke and org.incapacitated and now - choke.time <= 20 then giveOnce(choke.choker, "kinky") end
            if (tonumber(org.tasered) or 0) > now then giveOnce(ply, "marcus_weaver") end
            if (tonumber(org.depression) or 0) >= 0.6 then giveOnce(ply, "unwilling") end
        end

        local lastSpray = ply:GetNWFloat("PS_LastHitTime", 0)
        if lastSpray > 0 and now - lastSpray <= 0.6 then
            ply.AchPepperTime = (ply.AchPepperTime or 0) + 0.5
            if ply.AchPepperTime >= 10 then giveOnce(ply, "pepper_spray_10s") end
        end
    end
end)
