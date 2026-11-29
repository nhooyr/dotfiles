function _note_template
    date '+%Y/%m/%d.md%n# %B %d, %Y%n* %A *%n%n'
end

function note --description 'editor $notes/YYYY/MM/DD.md'
    if contains -- "$argv" -h --help
        printf 'Usage: note\nOpen $notes/YYYY/MM/DD.md with editor, creating a dated heading if needed.\n'
        return 0
    end
    set -l template $(_note_template); or return
    set -l note "$notes/$template[1]"
    if test -e "$note"
        command editor "$note"
        return
    end
    printf '%s\n' $template[2..] | note="$note" command editor - \
        '+execute "file " . fnameescape($note)' \
        '+filetype detect' \
        '+normal! G' \
        '+setlocal nomodified'
end
