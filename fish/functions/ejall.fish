function ejall --description 'Eject all external drives'
    argparse --max-args 0 h/help -- $argv; or return
    if set -ql _flag_help
        printf 'Usage: %s\nEject all external drives in parallel and wait for completion.\n' "$(status function)"
        return 0
    end

    diskutil list external physical |
        string match -r '^/dev/disk[0-9]+' |
        xargs -n 1 -P 0 diskutil eject
end
