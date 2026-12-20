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
	if ! wait_for_audio_device output -a aqair; then
		printf 'aqair did not appear as an audio output.\n' >&2
		exit 1
	fi
	if [ "$(SwitchAudioSource -t output -c)" != aqair ]; then
		SwitchAudioSource -t output -s aqair
	fi
elif [ "$#" -eq 1 ] && [ "$1" = '--mic-only' ]; then
	restore_microphone aqair
else
	usage >&2
	exit 2
fi
