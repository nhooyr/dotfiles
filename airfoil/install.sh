#!/bin/sh
set -eu
case "${1-}" in
-h | --help)
	printf 'Usage: ./install.sh\nRebuild the Airfoil overlay when its inputs change and link the volume commands.\n'
	exit 0
	;;
esac
cd -- "$(dirname "$0")"
PATH="$PWD/../bin:$PATH"

swift build -qc release
# The running helper watches this file and exits when it is replaced.
install -C -m 755 .build/release/airfoil-hud .build/airfoil-hud

dotln .build/airfoil-hud ~/.local/bin/airfoil-hud
dotln ./airfoil-play.sh ~/.local/bin/airfoil-play.sh
dotln ./airfoil-up.sh ~/.local/bin/airfoil-up.sh
dotln ./airfoil-down.sh ~/.local/bin/airfoil-down.sh
dotln ./aqair-up.sh ~/.local/bin/aqair-up.sh
dotln ./aqblu-up.sh ~/.local/bin/aqblu-up.sh
dotln ./aqblu-down.sh ~/.local/bin/aqblu-down.sh
