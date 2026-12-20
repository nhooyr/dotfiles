property stepPercent : 10

-- The helper prepares and applies one adjustment at a time.
property currentMix : {}
property mixPercent : 100
property missingNames : ""
property failures : ""

on run argv
    if argv is {} or item 1 of argv is in {"-h", "--help"} then
        return "Usage: osascript lib.applescript up | down | sync-aqblu | playback [PERCENT]"
    end if
    set mode to item 1 of argv
    if mode is "playback" then
        prepareMix(speakerNames())
        if (count of argv) > 1 then set mixPercent to (item 2 of argv) as integer
        return applyLevel(mode)
    else if mode is "sync-aqblu" then
        set availableNames to waitForAqblu()
        if availableNames is {} then return
        prepareMix(availableNames)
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

on prepareMix(availableNames)
    set currentMix to {}
    set mixPercent to 100
    set missingNames to ""
    set failures to ""
    set foundHome to false
    if "aqblu" is not in availableNames then unavailable("aqblu")
    repeat with candidate in availableNames
        set outputName to contents of candidate
        set homeSpeaker to outputName is "aqhom" or outputName starts with "aqhom-"
        if homeSpeaker then set foundHome to true
        if homeSpeaker or outputName is "aqblu" then
            try
                set levelPercent to round (100 * readLevel(outputName))
                set end of currentMix to {outputName, levelPercent}
                if levelPercent < mixPercent then set mixPercent to levelPercent
            on error reason number errorNumber
                speakerError(outputName, reason, errorNumber)
            end try
        end if
    end repeat
    if not foundHome then unavailable("aqhom")
    if currentMix is {} then error "No configured Airfoil speakers found. " & warnings()
end prepareMix

on prepareLevel(mode)
    if stepPercent ≤ 0 or stepPercent > 100 then error "Invalid step size"
    if mode is "preview" then return {0, stepPercent, 0}
    prepareMix(speakerNames())
    -- Only volume keys need to try speakers in order, quietest first.
    repeat with i from 2 to count of currentMix
        set entry to item i of currentMix
        repeat with j from i to 2 by -1
            set prior to item (j - 1) of currentMix
            if (item 2 of prior) ≤ (item 2 of entry) then exit repeat
            set item j of currentMix to prior
            set item (j - 1) of currentMix to entry
        end repeat
    end repeat
    return adjustmentFor(mode)
end prepareLevel

on adjustmentFor(mode)
    set levelPercent to mixPercent
    if mode is "up" then set levelPercent to mixPercent + stepPercent
    if mode is "down" then set levelPercent to mixPercent - stepPercent
    if levelPercent > 100 then set levelPercent to 100
    if levelPercent < 0 then set levelPercent to 0
    return {levelPercent, stepPercent, mixPercent}
end adjustmentFor

on applyLevel(mode)
    set stepping to mode is in {"up", "down"}
    set checkedLink to false
    set targets to {}
    repeat with entry in currentMix
        set {outputName, previousLevel} to contents of entry
        set choosing to stepping and targets is {}
        if targets is {} then
            if choosing then set mixPercent to previousLevel
            set adjustment to adjustmentFor(mode)
            set levelPercent to item 1 of adjustment
        end if
        -- Even at 0 or 100, a volume key needs a speaker that accepts the write.
        set needsWrite to choosing or previousLevel is not levelPercent
        if needsWrite and not checkedLink then
            checkUnlinked()
            set checkedLink to true
        end if
        try
            if needsWrite then writeLevel(outputName, levelPercent / 100)
            set end of targets to outputName
        on error reason number errorNumber
            speakerError(outputName, reason, errorNumber)
        end try
    end repeat
    if targets is {} then error "No Airfoil speaker accepted the change. " & warnings()
    if mode is "playback" then return {targets, warnings()}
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
