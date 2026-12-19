-- Edit percentages here. Run without arguments to restore this mix.
property bluPercent : 70
property homePercent : 30
property stepPercent : 10

on run argv
    set mode to "set"
    if (count of argv) > 0 then set mode to item 1 of argv
    if mode is not in {"set", "up", "down"} then error "Expected set, up or down"
    set adjustment to prepareLevel(mode)
    applyLevel(item 1 of adjustment)
    if mode is not "set" then return adjustment
end run

on peakPercent()
    set peak to bluPercent
    if homePercent > peak then set peak to homePercent
    if peak > 100 or peak ≤ 0 or bluPercent < 0 or homePercent < 0 then error "Use percentages from 0 to 100 with at least one positive value."
    return peak
end peakPercent

on prepareLevel(mode)
    if stepPercent ≤ 0 or stepPercent > 100 then error "Invalid step size"
    if mode is "preview" then return {0, stepPercent, 0}
    set peak to peakPercent()
    if mode is "set" then return {peak, stepPercent, peak}
    tell application "Airfoil"
        if homePercent > bluPercent then
            set anchorSpeaker to first speaker whose name starts with "aqhom-living"
        else
            set anchorSpeaker to first speaker whose name is "aqblu"
        end if
        set previousLevel to 100 * (volume of anchorSpeaker)
    end tell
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
    set factorValue to levelPercent / (100 * peakPercent())
    tell application "Airfoil"
        if linked volume then error "Disable linked volume in Airfoil first."
        set aqblu to first speaker whose name is "aqblu"
        set aqhomLiving to first speaker whose name starts with "aqhom-living"
        set aqhomOffice to first speaker whose name starts with "aqhom-office"

        -- Write the anchor last so a failed mix doesn't advance the next step.
        if homePercent > bluPercent then
            set outputs to {aqhomOffice, aqblu, aqhomLiving}
            set levels to {homePercent, bluPercent, homePercent}
        else
            set outputs to {aqhomOffice, aqhomLiving, aqblu}
            set levels to {homePercent, homePercent, bluPercent}
        end if
        set savedLevels to {}
        set written to 0
        try
            repeat with i from 1 to 3
                set outputSpeaker to item i of outputs
                if i < 3 then set end of savedLevels to (volume of outputSpeaker) as real
                set (volume of outputSpeaker) to (item i of levels) * factorValue
                set written to i
            end repeat
        on error reason number errorNumber
            repeat with i from written to 1 by -1
                try
                    set outputSpeaker to item i of outputs
                    set (volume of outputSpeaker) to item i of savedLevels
                end try
            end repeat
            error reason number errorNumber
        end try
    end tell
end applyLevel
