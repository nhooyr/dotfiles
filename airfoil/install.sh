#!/bin/sh
set -eu
case "${1-}" in
-h | --help)
	printf 'Usage: ./install.sh\nBuild the Airfoil overlay and link the volume commands.\n'
	exit 0
	;;
esac
cd -- "$(dirname "$0")"
PATH="$PWD/../bin:$PATH"

mkdir -p .build
swiftc -swift-version 6 -O main.swift hud.swift meter.swift -o .build/airfoil-hud
dotln .build/airfoil-hud ~/.local/bin/airfoil-hud
dotln ./airfoil-up.sh ~/.local/bin/airfoil-up.sh
dotln ./airfoil-down.sh ~/.local/bin/airfoil-down.sh
dotln ./aqblu-up.sh ~/.local/bin/aqblu-up.sh
dotln ./aqblu-down.sh ~/.local/bin/aqblu-down.sh
