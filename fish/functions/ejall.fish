function ejall --description 'Eject all external drives'
    argparse --max-args 0 h/help -- $argv; or return
    if set -ql _flag_help
        printf 'Usage: %s\nEject all external drives in parallel and show APFS mount paths.\n' "$(status function)"
        return 0
    end

    set -l labels "$(__ejall_volume_labels)"
    diskutil list external physical |
        string match -r '^/dev/disk[0-9]+' |
        xargs -r -n 1 -P 0 diskutil eject |
        sed -E "$labels"
    return "$pipestatus[3]"
end

# Build the sed substitutions while the volumes are still attached.
function __ejall_volume_labels
    diskutil list -plist external | plutil -convert json -o - - |
        jq -r '.AllDisksAndPartitions[]
            | [.APFSVolumes[]?.MountPoint // empty] as $paths
            | .APFSPhysicalStores[]?
            | .DeviceIdentifier, ($paths | join(", "))' |
        while read --line -l store paths
            test -n "$paths"; or continue
            set -l disk "$(string match -r '^disk[0-9]+' -- "$store")"; or continue
            set -l label "$(string replace -ra '[&|\\\\]' '\\\\$0' -- "$paths")"
            printf 's|(/dev/)?%s |%s |;t\n' "$disk" "$label"
        end
end
