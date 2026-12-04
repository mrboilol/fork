if SERVER then
    local function isParalyzedOrDying(org)
        if not org then return false end
        local cfg = hg.organism or {}
        local ecg = org.ecgState
        return org.paralyzed or org.cervicalParalysis
            or (tonumber(org.spine1) or 0) >= (cfg.fake_spine1 or 1)
            or (tonumber(org.spine2) or 0) >= (cfg.fake_spine2 or 1)
            or (tonumber(org.spine3) or 0) >= (cfg.fake_spine3 or 0.75)
            or org.critical == true or org.heartstop
            or ecg == "asystole" or ecg == "pea" or ecg == "ventricular_fibrillation" or org.fibrillation == true
            or (tonumber(org.systolic) or 999) < 75
            or (tonumber(org.bloodPressure) or 999) < 50
            or (tonumber(org.cardiacOutput) or 999) < 0.3
            or (tonumber(org.strokeVolume) or 999) < 0.25
            or (tonumber(org.cardiacTamponade) or 0) > 0.55
            or (tonumber(org.brain) or 0) > 0.4
            or (tonumber(org.brainHemorrhage) or 0) >= 0.4
            or (tonumber(org.brainSwelling) or 0) >= 0.45
    end

    local function canGiveUp(ply)
        local org = ply.organism
        if not org then return false end
        return org.incapacitated or (not hg.organism.IncapacitationEnabled() and org.otrub) or isParalyzedOrDying(org) or false
    end

    hg.CanGiveUp = canGiveUp

    hook.Add("Player Think", "HG_GiveUpAvailable", function(ply)
        local can = ply:Alive() and canGiveUp(ply) and true or false
        if ply:GetNWBool("hg_can_giveup", false) ~= can then
            ply:SetNWBool("hg_can_giveup", can)
        end
    end)

    concommand.Add("giveup", function(ply)
        if not IsValid(ply) or not ply:Alive() then return end
        if not canGiveUp(ply) then return end
        ply.organism.deathStateKilled = true
        ply:Kill()
    end)

    return
end

hook.Add("PlayerButtonDown", "HG_GiveUpKey", function(ply, key)
    if not IsFirstTimePredicted() or key ~= KEY_K then return end
    if not ply:GetNWBool("hg_can_giveup", false) then return end
    if input.LookupBinding("giveup") then return end
    RunConsoleCommand("giveup")
end)
