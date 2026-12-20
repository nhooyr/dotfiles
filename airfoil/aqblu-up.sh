#!/bin/sh
set -eu

usage() {
	printf 'Usage: aqblu-up.sh [--devices-only | --mic-only]\nConnect aqblu and restore the Studio Display XDR or MacBook Pro audio devices.\n  --devices-only  Set input and output without connecting Bluetooth.\n  --mic-only      Wait up to 10 seconds for aqblu to take over, then restore only the microphone.\n'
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
	blueutil --connect 2c-81-bf-21-ef-8f
	if wait_for_audio_device output -c aqblu; then
		select_audio_device output Speakers
	fi
elif [ "$#" -eq 1 ] && [ "$1" = '--devices-only' ]; then
	select_audio_device output Speakers
elif [ "$#" -eq 1 ] && [ "$1" = '--mic-only' ]; then
	wait_for_audio_device input -c aqblu || exit 0
else
	usage >&2
	exit 2
fi

select_audio_device input Microphone
