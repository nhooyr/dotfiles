-- Edit percentages here. Run without arguments to restore this mix.
property bluPercent : 70
property homPercent : 30
property stepPercent : 10

-- The helper prepares and applies one adjustment at a time.
property currentMix : {}
property missingNames : ""

on run argv
    set mode to "set"
    if (count of argv) > 0 then set mode to item 1 of argv
    if mode is not in {"set", "up", "down"} then error "Expected set, up or down"
    set adjustment to prepareLevel(mode)
    set warningText to applyLevel(item 1 of adjustment)
    if warningText is not "" then log warningText
    if mode is not "set" then return adjustment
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

on findOutput(availableNames, labelText, prefixMatch)
    repeat with candidate in availableNames
        set outputName to contents of candidate
        if outputName is labelText or (prefixMatch and outputName starts with labelText) then return outputName
    end repeat
    return missing value
end findOutput

-- A speaker can disappear between listing, reading and writing. Airfoil
-- reports an invalid index for a missing first match, or a missing object.
on speakerError(outputName, reason, errorNumber)
    if errorNumber is not in {-1719, -1728} then error reason number errorNumber
    unavailable(outputName)
end speakerError

on prepareMix()
    set currentMix to {}
    set missingNames to ""
    set availableNames to speakerNames()
    set highestWeight to -1
    set speakersToMix to {{"aqblu", bluPercent, false}, {"aqhom-coffee", homPercent, true}, ¬
        {"aqhom-night", homPercent, false}, {"aqhom-guest", homPercent, false}}
    repeat with spec in speakersToMix
        set {labelText, weight, prefixMatch} to contents of spec
        set outputName to findOutput(availableNames, labelText, prefixMatch)
        if outputName is missing value then
            unavailable(labelText)
        else
            try
                set entry to {outputName, weight, readLevel(outputName)}
                -- Use the highest-weight speaker as the reference and write it last.
                if weight > highestWeight then
                    set highestWeight to weight
                    set end of currentMix to entry
                else
                    set beginning of currentMix to entry
                end if
            on error reason number errorNumber
                speakerError(outputName, reason, errorNumber)
            end try
        end if
    end repeat
    if currentMix is {} then error "No configured Airfoil speakers found. Missing: " & missingNames
end prepareMix

on prepareLevel(mode)
    if stepPercent ≤ 0 or stepPercent > 100 then error "Invalid step size"
    if mode is "preview" then return {0, stepPercent, 0}
    set peak to peakPercent()
    prepareMix()
    if mode is "set" then return {peak, stepPercent, peak}
    -- Convert a quieter speaker back to the same 0–100 scale as the full mix.
    set {anchorName, anchorWeight, anchorLevel} to last item of currentMix
    if anchorWeight is 0 then return {0, stepPercent, 0}
    set previousLevel to 100 * anchorLevel * peak / anchorWeight
    if previousLevel > 100 then set previousLevel to 100
    if mode is "up" then
        set levelPercent to previousLevel + stepPercent
    else
        set levelPercent to previousLevel - stepPercent
    end if
    if levelPercent > 100 then set levelPercent to 100
    if levelPercent < 0 then set levelPercent to 0
    return {levelPercent, stepPercent, previousLevel}
end prepareLevel

on applyLevel(levelPercent)
    checkUnlinked()
    set factorValue to levelPercent / (100 * peakPercent())
    set written to {}
    try
        repeat with entry in currentMix
            set {outputName, weight, oldLevel} to contents of entry
            try
                writeLevel(outputName, weight * factorValue)
                set beginning of written to {outputName, oldLevel}
            on error reason number errorNumber
                speakerError(outputName, reason, errorNumber)
            end try
        end repeat
    on error reason number errorNumber
        repeat with saved in written
            try
                writeLevel(item 1 of saved, item 2 of saved)
            on error restoreReason
                set reason to reason & " Could not restore " & (item 1 of saved) & ": " & restoreReason
            end try
        end repeat
        error reason number errorNumber
    end try
    if written is {} then error "No configured Airfoil speakers found. Missing: " & missingNames
    if missingNames is not "" then return "Missing speakers: " & missingNames
    return ""
end applyLevel

on speakerNames()
    tell application "Airfoil" to return name of every speaker
end speakerNames

on checkUnlinked()
    tell application "Airfoil" to if linked volume then error "Disable linked volume in Airfoil first."
end checkUnlinked

on readLevel(outputName)
    tell application "Airfoil" to return (volume of first speaker whose name is outputName) as real
end readLevel

on writeLevel(outputName, newLevel)
    tell application "Airfoil" to set (volume of first speaker whose name is outputName) to newLevel
end writeLevel
