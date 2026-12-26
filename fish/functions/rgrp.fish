function rgrp --description 'Replace Perl regex matches in files found by ripgrep' --argument-names pattern replacement
    set -l usage "Usage: $(status function) PATTERN REPLACEMENT [PATH ...]
Select matching files with ripgrep PCRE2 and apply Perl regex replacements with sedp.
Lowercase patterns ignore case. Files are edited in place."
    if contains -- "$pattern" -h --help
        printf '%s\n' "$usage"
        return 0
    end
    if not set -q argv[2]
        printf '%s\n' "$usage" >&2
        return 2
    end

    set -l case_flag -s
    set -l perl_case '(?-i)'
    set -l literals "$(string replace -ra '\\\\.' '' -- "$pattern")"
    if not string match -qr '\[:\^?(upper|lower):\]|\p{Uppercase}' -- "$literals"
        set case_flag -i
        set perl_case '(?i)'
    end
    set -l paths $argv[3..]
    set -q paths[1]; or set paths .
    rg -l0 -P $case_flag -e "$pattern" -- $paths |
        path resolve -zZ | path sort -uzZ |
        xargs -0 -r sedp -i -e 's'\x1F"$perl_case$pattern"\x1F"$replacement"\x1Fg --
end
