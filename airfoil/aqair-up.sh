#!/bin/sh
set -eu

usage() {
	printf '%s\n' \
		'Usage: aqair-up.sh [--mic-only]' \
		'Connect aqair and select it as the audio output.' \
		'  --mic-only  For about 10 seconds, restore the preferred mic whenever aqair takes over.'
}

case "${1-}" in
-h | --help)
	usage
	exit 0
	;;
esac

script=$(realpath "$0")
. "${script%/*}/lib.sh"

if [ "$#" -eq 0 ]; then
	if [ "$(blueutil --is-connected "$aqair_id")" != 1 ]; then
		blueutil --connect "$aqair_id"
	fi
	attempts=0
	until SwitchAudioSource -t output -a | grep -Fxq aqair; do
		if [ "$attempts" -ge 100 ]; then
			printf 'aqair did not appear as an audio output.\n' >&2
			exit 1
		fi
		sleep 0.1
		attempts=$((attempts + 1))
	done
	if [ "$(SwitchAudioSource -t output -c)" != aqair ]; then
		SwitchAudioSource -t output -s aqair
	fi
elif [ "$#" -eq 1 ] && [ "$1" = '--mic-only' ]; then
	# Bluetooth can take the mic back several times during one connection.
	attempts=0
	while [ "$attempts" -lt 100 ]; do
		if [ "$(SwitchAudioSource -t input -c)" = aqair ]; then
			select_audio_device input Microphone
		fi
		sleep 0.1
		attempts=$((attempts + 1))
	done
else
	usage >&2
	exit 2
fi
