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

mkdir -p .build
set -- main.swift hud.swift meter.swift
source_hash=$(shasum -a 256 install.sh "$@")
if [ ! -x .build/airfoil-hud ] || [ "$source_hash" != "$(cat .build/airfoil-hud.sha256 2>/dev/null)" ]; then
	build=$(mktemp -d .build/hud.XXXXXXXX)
	trap 'rm -f "$build/airfoil-hud"; rmdir "$build"' EXIT
	swiftc -swift-version 6 -O "$@" -o "$build/airfoil-hud"
	mv "$build/airfoil-hud" .build/airfoil-hud
	printf '%s\n' "$source_hash" >.build/airfoil-hud.sha256
fi

dotln .build/airfoil-hud ~/.local/bin/airfoil-hud
dotln ./airfoil-up.sh ~/.local/bin/airfoil-up.sh
dotln ./airfoil-down.sh ~/.local/bin/airfoil-down.sh
dotln ./aqblu-up.sh ~/.local/bin/aqblu-up.sh
dotln ./aqblu-down.sh ~/.local/bin/aqblu-down.sh
