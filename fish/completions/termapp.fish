complete -c termapp -f
complete -c termapp -n 'test "$(count $(commandline -xpc))" -eq 1' -s h -l help -d 'Show help'
complete -c termapp -x -a '(__fish_complete_subcommand)'
