complete -c spotify-backup -f
complete -c spotify-backup -s h -l help -d 'Show help'
complete -c spotify-backup -n '__fish_is_first_arg; or __fish_prev_arg_in --gallery' -l gallery -r -F -d 'Build an offline gallery from a Spotify CSV'
complete -c spotify-backup -n '__fish_is_first_arg; or __fish_prev_arg_in --import' -l import -r -F -d 'Import a Spotify CSV'
complete -c spotify-backup -n '__fish_seen_argument -l import; and not __fish_seen_argument -l name' -l name -x -d 'New private playlist name'
complete -c spotify-backup -n __fish_is_first_arg -a '$(__fish_complete_directories)' -d 'Export directory'
complete -c spotify-backup -n '__fish_seen_argument -l gallery; and not __fish_prev_arg_in --gallery' -a '$(__fish_complete_directories)' -d 'Gallery directory'
