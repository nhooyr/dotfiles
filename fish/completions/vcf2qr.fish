complete -c vcf2qr -s h -l help -d 'Show usage'
complete -c vcf2qr -f
complete -c vcf2qr -n 'test "$(count $(commandline -xpc))" -le 2' -F
