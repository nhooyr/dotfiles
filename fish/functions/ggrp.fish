function ggrp --description 'Replace Perl regex matches in Git worktree files' --argument-names pattern replacement
    set -l usage 'Usage: ggrp PATTERN REPLACEMENT [PATHSPEC ...]
Replace Perl regex matches in tracked and untracked text files with sedp.
Lowercase patterns ignore case. Original files are saved with a .bak suffix.'
    if contains -- "$pattern" -h --help
        printf '%s\n' "$usage"
        return 0
    end
    if not set -q argv[2]
        printf '%s\n' "$usage" >&2
        return 2
    end

    git ls-files --cached --others --exclude-standard -z -- $argv[3..] ':(exclude)*.bak' |
        xargs -0 -r sedp -i.bak -e 's'\x1F"$pattern"\x1F"$replacement"\x1Fg --
end
