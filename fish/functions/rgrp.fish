function rgrp --description 'Replace Perl regex matches in files found by ripgrep' --argument-names pattern replacement
    set -l usage 'Usage: rgrp PATTERN REPLACEMENT [PATH ...]
Select matching files with ripgrep PCRE2 and apply Perl regex replacements with sedp.
Lowercase patterns ignore case. Original files are saved with a .bak suffix.'
    if contains -- "$pattern" -h --help
        printf '%s\n' "$usage"
        return 0
    end
    if not set -q argv[2]
        printf '%s\n' "$usage" >&2
        return 2
    end

    set -l paths $argv[3..]
    set -q paths[1]; or set paths .
    rg -l0 -P -e "$pattern" -- $paths |
        path resolve -zZ | path sort -uzZ |
        xargs -0 -r sedp -i.bak -e 's'\x1F"$pattern"\x1F"$replacement"\x1Fg --
end
