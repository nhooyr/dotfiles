#!/bin/sh
set -eu

usage() {
	printf 'Usage: aqair-up.sh [--mic-only]\nListen on aqair with the Studio Display XDR or MacBook Pro microphone.\n  --mic-only  Wait up to 10 seconds for aqair to take over, then restore only the microphone.\n'
}

case "${1-}" in
-h | --help)
	usage
	exit 0
	;;
esac

script=$(realpath "$0")
. "${script%/*}/audio.sh"

if [ "$#" -eq 0 ]; then
	airpods_id='74-3f-8e-e9-b8-5b'
	if [ "$(blueutil --is-connected "$airpods_id")" != 1 ]; then
		blueutil --connect "$airpods_id"
	fi
	if ! wait_for_audio_device output -a aqair; then
		printf 'aqair did not appear as an audio output.\n' >&2
		exit 1
	fi
	if [ "$(SwitchAudioSource -t output -c)" != aqair ]; then
		SwitchAudioSource -t output -s aqair
	fi
elif [ "$#" -eq 1 ] && [ "$1" = '--mic-only' ]; then
	wait_for_audio_device input -c aqair || exit 0
else
	usage >&2
	exit 2
fi

select_audio_device input Microphone
