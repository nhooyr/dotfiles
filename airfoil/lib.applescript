-- Edit percentages here. Run without arguments to restore this mix.
property bluPercent : 50
property homPercent : 35
property stepPercent : 10
property playbackPercent : 30

-- The helper prepares and applies one adjustment at a time.
property currentMix : {}
property missingNames : ""
property failures : ""

on run argv
    set mode to "set"
    if (count of argv) > 0 then set mode to item 1 of argv
    if mode is "playback" then return preparePlayback(item 2 of argv)
    if mode is "sync-aqblu" then return syncAqblu()
    if mode is not in {"set", "up", "down"} then error "Expected set, up or down"
    prepareLevel(mode)
    set adjustment to applyLevel(mode)
    set warningText to item 4 of adjustment
    if warningText is not "" then log warningText
    if mode is not "set" then return items 1 thru 3 of adjustment
end run

on peakPercent()
    set peak to bluPercent
    if homPercent > peak then set peak to homPercent
    if peak > 100 or peak ≤ 0 or bluPercent < 0 or homPercent < 0 then error "Use percentages from 0 to 100 with at least one positive value."
    return peak
end peakPercent

on unavailable(labelText)
    if missingNames is not "" then set missingNames to missingNames & ", "
    set missingNames to missingNames & labelText
end unavailable

-- A speaker can disappear between listing, reading and writing. Airfoil
-- reports an invalid index for a missing first match, or a missing object.
on speakerError(outputName, reason, errorNumber)
    if errorNumber is in {-1719, -1728} then
        unavailable(outputName)
    else
        if failures is not "" then set failures to failures & return
        set failures to failures & outputName & ": " & reason
    end if
end speakerError

on warnings()
    if missingNames is "" then return failures
    set warningText to "Missing speakers: " & missingNames
    if failures is not "" then set warningText to warningText & return & failures
    return warningText
end warnings

-- Compare speakers on the HUD scale. Preserve discovery order on ties.
-- Muted outputs can follow a level but cannot supply one.
on insertOutput(outputName, weight, hudLevel)
    set entry to {outputName, weight, hudLevel}
    set end of currentMix to entry
    if weight is 0 then return
    repeat with i from (count of currentMix) to 2 by -1
        set prior to item (i - 1) of currentMix
        if (item 2 of prior) > 0 and (item 3 of prior) ≤ hudLevel then exit repeat
        set item i of currentMix to prior
        set item (i - 1) of currentMix to entry
    end repeat
end insertOutput

on prepareOutput(outputName, weight, peak)
    if weight is 0 then return insertOutput(outputName, weight, 0)
    try
        set hudLevel to 100 * readLevel(outputName) * peak / weight
    on error reason number errorNumber
        speakerError(outputName, reason, errorNumber)
        return
    end try
    insertOutput(outputName, weight, hudLevel)
end prepareOutput

on isHome(outputName)
    return outputName is "aqhom" or outputName starts with "aqhom-"
end isHome

on outputWeight(outputName)
    if outputName is "aqblu" then return bluPercent
    if isHome(outputName) then return homPercent
    return missing value
end outputWeight

on syncAqblu()
    set peak to peakPercent()
    if homPercent is 0 then return
    repeat 100 times
        if not airfoilRunning() then return
        set availableNames to speakerNames()
        if "aqblu" is in availableNames then exit repeat
        delay 0.1
    end repeat
    if "aqblu" is not in availableNames then return

    -- The returning speaker's stale level must not influence the mix.
    set currentMix to {}
    repeat with candidate in availableNames
        set outputName to contents of candidate
        if isHome(outputName) then prepareOutput(outputName, homPercent, peak)
    end repeat
    if currentMix is {} then return
    set hudLevel to item 3 of first item of currentMix
    if hudLevel > 100 then set hudLevel to 100
    checkUnlinked()
    writeLevel("aqblu", bluPercent * hudLevel / (100 * peak))
    return
end syncAqblu

on preparePlayback(active)
    checkUnlinked()
    set factorValue to playbackPercent / (100 * peakPercent())
    set targets to {}
    repeat with candidate in speakerNames()
        set outputName to contents of candidate
        set weight to outputWeight(outputName)
        if weight is not missing value then
            try
                writeLevel(outputName, weight * factorValue)
                set end of targets to outputName
            on error reason number errorNumber
                -- An active speaker would still play at its previous level.
                if outputName is in active then error (outputName & ": " & reason) number errorNumber
                speakerError(outputName, reason, errorNumber)
            end try
        end if
    end repeat
    return {targets, warnings()}
end preparePlayback

on prepareMix(peak)
    set currentMix to {}
    set missingNames to ""
    set failures to ""
    set availableNames to speakerNames()
    set foundHome to false
    if "aqblu" is not in availableNames then unavailable("aqblu")
    repeat with candidate in availableNames
        set outputName to contents of candidate
        set weight to outputWeight(outputName)
        if weight is not missing value then
            if outputName is not "aqblu" then set foundHome to true
            prepareOutput(outputName, weight, peak)
        end if
    end repeat
    if not foundHome then unavailable("aqhom")
    if currentMix is {} then error "No configured Airfoil speakers found. " & warnings()
end prepareMix

on prepareLevel(mode)
    if stepPercent ≤ 0 or stepPercent > 100 then error "Invalid step size"
    if mode is "preview" then return {0, stepPercent, 0}
    set peak to peakPercent()
    prepareMix(peak)
    return adjustmentFor(mode, first item of currentMix)
end prepareLevel

on adjustmentFor(mode, entry)
    set peak to peakPercent()
    if mode is "set" then return {peak, stepPercent, peak}
    set {outputName, weight, previousLevel} to entry
    if weight is 0 then return {0, stepPercent, 0}
    if previousLevel > 100 then set previousLevel to 100
    if mode is "up" then
        set levelPercent to previousLevel + stepPercent
    else
        set levelPercent to previousLevel - stepPercent
    end if
    if levelPercent > 100 then set levelPercent to 100
    if levelPercent < 0 then set levelPercent to 0
    return {levelPercent, stepPercent, previousLevel}
end adjustmentFor

on applyLevel(mode)
    checkUnlinked()
    set peak to peakPercent()
    set accepted to false
    repeat with entry in currentMix
        set {outputName, weight, hudLevel} to contents of entry
        -- Each candidate gets one step from its own level until a write succeeds.
        if not accepted then
            set adjustment to adjustmentFor(mode, contents of entry)
            set factorValue to (item 1 of adjustment) / (100 * peak)
        end if
        try
            writeLevel(outputName, weight * factorValue)
            set accepted to true
        on error reason number errorNumber
            speakerError(outputName, reason, errorNumber)
        end try
    end repeat
    if not accepted then error "No Airfoil speaker accepted the change. " & warnings()
    return adjustment & {warnings()}
end applyLevel

on speakerNames()
    tell application "Airfoil" to return name of every speaker
end speakerNames

on airfoilRunning()
    return application "Airfoil" is running
end airfoilRunning

on checkUnlinked()
    tell application "Airfoil" to if linked volume then error "Disable linked volume in Airfoil first."
end checkUnlinked

on readLevel(outputName)
    tell application "Airfoil" to return (volume of first speaker whose name is outputName) as real
end readLevel

on writeLevel(outputName, newLevel)
    tell application "Airfoil" to set (volume of first speaker whose name is outputName) to newLevel
end writeLevel
