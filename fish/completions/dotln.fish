complete -c dotln -f
complete -c dotln -n 'test "$(count $(commandline -xpc))" -le 2' -F
complete -c dotln -s h -l help -d 'Show usage'
