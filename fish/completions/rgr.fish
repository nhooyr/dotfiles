complete -c rgr -f
complete -c rgr -n 'test "$(count $(commandline -xpc))" -eq 1' -s h -l help -d 'Show help'
complete -c rgr -n 'test "$(count $(commandline -xpc))" -ge 3' -F
