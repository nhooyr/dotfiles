function rgr --description 'Replace text in files found by ripgrep' --argument-names pattern replacement
    set -l usage "Usage: $(status function) PATTERN REPLACEMENT [PATH ...]
Replace extended regular expression matches using sed replacement syntax.
Lowercase patterns ignore case. Files are edited in place."
    if contains -- "$pattern" -h --help
        printf '%s\n' "$usage"
        return 0
    end
    if not set -q argv[2]
        printf '%s\n' "$usage" >&2
        return 2
    end
    # Skip literal backslashes before looking for Perl regex escapes.
    set -l unpaired "$(string replace -a '\\\\' '' -- "$pattern")"
    if set -l escape "$(string match -r '\\\\[AbBdDsSwWz]' -- "$unpaired")"
        printf 'rgr: use rgrp for the %s regex escape\n' "$escape" >&2
        return 2
    end

    set -l case_flag -s
    set -l flags g
    if not string match -qr '\[:\^?(upper|lower):\]|\p{Uppercase}' -- "$pattern"
        set case_flag -i
        set flags gi
    end
    set -l paths $argv[3..]
    set -q paths[1]; or set paths .
    rg -l0 $case_flag -e "$pattern" -- $paths |
        path resolve -zZ | path sort -uzZ |
        xargs -0 -r sedi -Ee 's'\x1F"$pattern"\x1F"$replacement"\x1F"$flags" --
end
