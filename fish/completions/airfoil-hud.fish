complete -c airfoil-hud -f
complete -c airfoil-hud -s h -l help -d 'Show help'
complete -c airfoil-hud -n __fish_is_first_arg -a up -d 'Raise Airfoil volume'
complete -c airfoil-hud -n __fish_is_first_arg -a down -d 'Lower Airfoil volume'
complete -c airfoil-hud -n __fish_is_first_arg -a start -d 'Warm up the overlay'
complete -c airfoil-hud -n __fish_is_first_arg -a quit -d 'Quit the background overlay'
