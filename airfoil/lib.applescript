-- Edit percentages here. Run without arguments to restore this mix.
property bluPercent : 70
property homePercent : 30
property stepPercent : 10

on run argv
    set mode to "set"
    if (count of argv) > 0 then set mode to item 1 of argv
    if mode is not in {"set", "up", "down"} then error "Expected set, up or down"
    set peak to bluPercent
    if homePercent > peak then set peak to homePercent
    if peak > 100 or peak ≤ 0 or bluPercent < 0 or homePercent < 0 then error "Use percentages from 0 to 100 with at least one positive value."
    if stepPercent ≤ 0 or stepPercent > 100 then error "Invalid step size"
    tell application "Airfoil"
        if linked volume then error "Disable linked volume in Airfoil first."
        set aqblu to first speaker whose name is "aqblu"
        set aqhomLiving to first speaker whose name starts with "aqhom-living"
        set aqhomOffice to first speaker whose name starts with "aqhom-office"
        set levelPercent to peak
        if mode is not "set" then
            set anchorSpeaker to aqblu
            if homePercent > bluPercent then set anchorSpeaker to aqhomLiving
            set levelPercent to 100 * (volume of anchorSpeaker)
            if mode is "up" then
                set levelPercent to levelPercent + stepPercent
            else
                set levelPercent to levelPercent - stepPercent
            end if
            if levelPercent > 100 then set levelPercent to 100
            if levelPercent < 0 then set levelPercent to 0
        end if
        set factorValue to levelPercent / (100 * peak)
		set (volume of aqblu) to (bluPercent * factorValue)
		set (volume of aqhomLiving) to (homePercent * factorValue)
		set (volume of aqhomOffice) to (homePercent * factorValue)
    end tell
end run
