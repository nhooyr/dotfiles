property stepPercent : 10
property playbackPercent : 30

-- The helper prepares and applies one adjustment at a time.
property currentMix : {}
property missingNames : ""
property failures : ""

on run argv
    if argv is {} or item 1 of argv is in {"-h", "--help"} then return "Usage: osascript lib.applescript up | down | sync-aqblu | playback"
    set mode to item 1 of argv
    if mode is "playback" then return preparePlayback(item 2 of argv)
    if mode is "sync-aqblu" then
        set availableNames to waitForAqblu()
        if availableNames is {} then return
        prepareMix(availableNames)
        if (count of currentMix) < 2 then return
    else if mode is in {"up", "down"} then
        prepareLevel(mode)
    else
        error "Expected up, down, playback or sync-aqblu"
    end if
    set adjustment to applyLevel(mode)
    set warningText to item 4 of adjustment
    if warningText is not "" then log warningText
    if mode is not "sync-aqblu" then return items 1 thru 3 of adjustment
end run

on waitForAqblu()
    repeat 100 times
        if not airfoilRunning() then return {}
        set availableNames to speakerNames()
        if "aqblu" is in availableNames then return availableNames
        delay 0.1
    end repeat
    return {}
end waitForAqblu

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

-- Try the quietest speaker first, preserving discovery order on ties.
on prepareOutput(outputName)
    try
        set levelPercent to 100 * readLevel(outputName)
    on error reason number errorNumber
        speakerError(outputName, reason, errorNumber)
        return
    end try
    set entry to {outputName, levelPercent}
    set end of currentMix to entry
    repeat with i from (count of currentMix) to 2 by -1
        set prior to item (i - 1) of currentMix
        if (item 2 of prior) ≤ levelPercent then exit repeat
        set item i of currentMix to prior
        set item (i - 1) of currentMix to entry
    end repeat
end prepareOutput

on isOutput(outputName)
    return outputName is "aqblu" or outputName is "aqhom" or outputName starts with "aqhom-"
end isOutput

on preparePlayback(active)
    checkUnlinked()
    set targets to {}
    repeat with candidate in speakerNames()
        set outputName to contents of candidate
        if isOutput(outputName) then
            try
                writeLevel(outputName, playbackPercent / 100)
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

on prepareMix(availableNames)
    set currentMix to {}
    set missingNames to ""
    set failures to ""
    set foundHome to false
    if "aqblu" is not in availableNames then unavailable("aqblu")
    repeat with candidate in availableNames
        set outputName to contents of candidate
        if isOutput(outputName) then
            if outputName is not "aqblu" then set foundHome to true
            prepareOutput(outputName)
        end if
    end repeat
    if not foundHome then unavailable("aqhom")
    if currentMix is {} then error "No configured Airfoil speakers found. " & warnings()
end prepareMix

on prepareLevel(mode)
    if stepPercent ≤ 0 or stepPercent > 100 then error "Invalid step size"
    if mode is "preview" then return {0, stepPercent, 0}
    prepareMix(speakerNames())
    return adjustmentFor(mode, item 2 of first item of currentMix)
end prepareLevel

on adjustmentFor(mode, previousLevel)
    set levelPercent to previousLevel
    if mode is "up" then
        set levelPercent to previousLevel + stepPercent
    else if mode is "down" then
        set levelPercent to previousLevel - stepPercent
    end if
    if levelPercent > 100 then set levelPercent to 100
    if levelPercent < 0 then set levelPercent to 0
    return {levelPercent, stepPercent, previousLevel}
end adjustmentFor

on applyLevel(mode)
    checkUnlinked()
    set accepted to false
    repeat with entry in currentMix
        set {outputName, previousLevel} to contents of entry
        -- The first speaker that accepts a write sets the level for the rest.
        if not accepted then set adjustment to adjustmentFor(mode, previousLevel)
        try
            writeLevel(outputName, (item 1 of adjustment) / 100)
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
