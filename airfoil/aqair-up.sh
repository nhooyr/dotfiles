#!/bin/sh
set -eu

usage() {
	printf 'Usage: aqair-up.sh [--mic-only]\nListen on aqair with the Studio Display XDR or MacBook Pro microphone.\n  --mic-only  Select the microphone without changing Bluetooth or audio output.\n'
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
	if [ "$(blueutil --is-connected aqair)" != 1 ]; then
		blueutil --connect aqair
	fi
	if ! wait_for_audio_output -a aqair; then
		printf 'aqair did not appear as an audio output.\n' >&2
		exit 1
	fi
	if [ "$(SwitchAudioSource -t output -c)" != aqair ]; then
		SwitchAudioSource -t output -s aqair
	fi
elif [ "$#" -ne 1 ] || [ "$1" != '--mic-only' ]; then
	usage >&2
	exit 2
fi

select_audio_device input Microphone
